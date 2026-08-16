import Darwin
import Foundation
import PXECore
import PXEServiceKit

private struct DaemonLaunchConfiguration: Codable {
    var dnsmasqExecutable: URL
    var dnsmasqConfiguration: URL
    var proxyDHCP: ProxyDHCPConfiguration
    var httpExecutable: URL
    var contentRoot: URL
    var smbAllowedRoot: URL
    var smbLedger: URL
    var maximumHTTPConnections: Int
}

@main
struct PXEStudioDaemonMain {
    /// LaunchServices runs the daemon as a nested executable, so `Bundle.main`
    /// points at the daemon rather than the enclosing app bundle. Resolve the
    /// sealed app resource directory explicitly; returning nil keeps the
    /// existing fail-closed Unavailable path for standalone test launches.
    private static func bundledThirdPartyRoot() -> URL? {
        var candidate = URL(fileURLWithPath: CommandLine.arguments.first ?? "")
            .standardizedFileURL
            .deletingLastPathComponent()
        for _ in 0..<8 {
            if candidate.pathExtension == "app" {
                return candidate
                    .appendingPathComponent("Contents", isDirectory: true)
                    .appendingPathComponent("Resources", isDirectory: true)
                    .appendingPathComponent("ThirdParty", isDirectory: true)
            }
            let parent = candidate.deletingLastPathComponent()
            guard parent.path != candidate.path else { break }
            candidate = parent
        }
        return nil
    }

    static func main() async {
        do {
            let arguments = Array(CommandLine.arguments.dropFirst())
            // Phase A step 3: the privileged daemon becomes a data-plane
            // runner. Activation is gated on the --runner-only launch argument
            // so the default XPC lane keeps the full control plane until the
            // in-process lane flips (Phase A/B completion commit).
            let runnerOnly = arguments.contains("--runner-only")
            let launchArguments = arguments.filter { $0 != "--runner-only" }
            if launchArguments.isEmpty {
                let runtime = DaemonServiceRuntime(
                    thirdPartyRoot: bundledThirdPartyRoot(),
                    failureInsightSource: CoreMLGemmaEvidenceClassifier(
                        locator: GemmaModelLocator(bundle: Bundle.main)
                    )
                )
                try await runtime.cleanUpOrphanedShares()
                let requirement = try XPCClientCodeSigningValidator.siblingApplicationRequirement()
                let listener = PXEDaemonXPCListener(
                    clientRequirement: requirement,
                    onConnectionInvalidated: { identity in
                        // Service ownership is connection-bound: when the
                        // owning app's XPC connection dies, the daemon fails
                        // closed and stops the data plane instead of waiting
                        // for a lease to expire.
                        Task {
                            await runtime.stopServiceIfOwnerDisconnected(client: identity)
                        }
                    },
                    handler: { request, client in
                        if runnerOnly, !RunnerSurface.supports(request.kind) {
                            return RunnerSurface.runnerOnlyResponse(for: request)
                        }
                        return await runtime.handle(request, client: client)
                    },
                    importHandler: { request, handle, client in
                        switch request.kind {
                        case .importImage:
                            await runtime.importImage(
                                request,
                                readOnlyFileHandle: handle,
                                client: client
                            )
                        case .prepareReferencedImage:
                            await runtime.prepareReferencedImage(
                                request,
                                readOnlyFileHandle: handle,
                                client: client
                            )
                        case .attachImageLocation:
                            await runtime.attachImageLocation(
                                request,
                                readOnlyFileHandle: handle,
                                client: client
                            )
                        case .reconcileLibrarySourceObservation:
                            await runtime.reconcileLibrarySourceObservation(
                                request,
                                readOnlyFileHandle: handle,
                                client: client
                            )
                        case .claimManagementOwner, .snapshot, .start, .stop, .heartbeat,
                             .preflightImageRemoval, .removeImage, .diagnostics,
                             .mutateCatalogMetadata, .bulkMutateImageMetadata,
                             .detachImageLocation, .setPrimaryImageLocation,
                             .listImageLocations, .listCatalogMetadata,
                             .listLibrarySources, .upsertLibrarySource, .removeLibrarySource,
                             .commitLibrarySourceScan,
                             .pruneLibrarySourceDerivedCache,
                             .listRecipePacks, .installRecipePack, .activateRecipePack,
                             .rollbackRecipePack, .removeRecipePack,
                             .listDownloads, .installUserTrustedDownloadSource,
                             .removeUserTrustedDownloadSource, .createDownloadJob,
                             .controlDownloadJob, .acceptQualificationEvidence,
                             .revokeQualificationEvidence, .launchTestClient,
                             .stopTestClient, .testClientStatus, .listServiceEvents,
                             .migrateDataRoot, .installMiniTFTPPayload,
                             .clearMiniTFTPPayload:
                            .failure(
                                for: request,
                                error: PXECore.ServiceErrorDTO(
                                    code: "invalidRequestKind",
                                    message: "This request kind is not valid on a read-only file-handle route."
                                )
                            )
                        }
                    }
                )
                listener.resume()
                await waitForTerminationSignal()
                // Close admission first so cleanup cannot race a newly accepted
                // request. The listener also cancels work owned by connections.
                _ = await listener.invalidateAndDrain(timeout: 5)
                try await runtime.shutdown()
                return
            }
            guard arguments.count == 2, arguments[0] == "--preflight" else {
                print(usage)
                return
            }
            let launchURL = URL(fileURLWithPath: arguments[1])
            let launch = try JSONDecoder().decode(DaemonLaunchConfiguration.self, from: Data(contentsOf: launchURL))
            let dnsmasq = DNSMasqSupervisor(
                executableURL: launch.dnsmasqExecutable,
                configurationURL: launch.dnsmasqConfiguration
            )
            let result = try await dnsmasq.preflight(launch.proxyDHCP)
            print("dnsmasq preflight passed: \(result.versionOutput.split(separator: "\n").first ?? "version available")")
        } catch {
            FileHandle.standardError.write(Data("PXEStudioDaemon: \(error.localizedDescription)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    private static var usage: String {
        """
        Usage: PXEStudioDaemon --preflight CONFIG.json

        With no explicit mode the helper hosts its authenticated XPC control service but starts no network listeners.
        """
    }

    private static func waitForTerminationSignal() async {
        signal(SIGINT, SIG_IGN)
        signal(SIGTERM, SIG_IGN)
        await withCheckedContinuation { continuation in
            let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global())
            let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
            let state = SignalContinuationState()
            let handler = {
                state.resumeOnce {
                    source.cancel()
                    interrupt.cancel()
                    continuation.resume()
                }
            }
            source.setEventHandler(handler: handler)
            interrupt.setEventHandler(handler: handler)
            source.resume()
            interrupt.resume()
        }
    }
}

private final class SignalContinuationState: @unchecked Sendable {
    private let lock = NSLock()
    private var resumed = false

    func resumeOnce(_ body: () -> Void) {
        lock.withLock {
            guard !resumed else { return }
            resumed = true
            body()
        }
    }
}
