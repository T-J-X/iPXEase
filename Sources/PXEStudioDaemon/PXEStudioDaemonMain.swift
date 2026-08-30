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
            if arguments.count == 2,
               arguments[0] == "--windows-smb-verification-mount" {
                try runWindowsSMBVerificationMount(encodedRequest: arguments[1])
                return
            }
            // Phase A step 3: the privileged daemon becomes a data-plane
            // runner. Activation is gated on the --runner-only launch argument
            // so the default XPC lane keeps the full control plane until the
            // in-process lane flips (Phase A/B completion commit).
            let runnerOnly = arguments.contains("--runner-only")
            let launchArguments = arguments.filter { $0 != "--runner-only" }
            if launchArguments.isEmpty {
                let thirdPartyRoot = bundledThirdPartyRoot()
                let runtime = DaemonServiceRuntime(
                    thirdPartyRoot: thirdPartyRoot,
                    failureInsightSource: CoreMLGemmaEvidenceClassifier(
                        locator: GemmaModelLocator(bundle: Bundle.main)
                    )
                )
                let windowsSMBCoordinator = thirdPartyRoot.map {
                    PrivilegedWindowsSMBSessionCoordinator(
                        thirdPartyRoot: $0,
                        verificationMounterExecutable: URL(
                            fileURLWithPath: CommandLine.arguments[0]
                        )
                    )
                }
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
                            await windowsSMBCoordinator?.stopAll(
                                ownerUserID: identity.effectiveUserIdentifier
                            )
                        }
                    },
                    handler: { request, client in
                        if runnerOnly, !RunnerSurface.supports(request.kind) {
                            return RunnerSurface.runnerOnlyResponse(for: request)
                        }
                        switch request.payload {
                        case .prepareWindowsSMBSession(let payload):
                            guard let windowsSMBCoordinator,
                                  let ownerRoot = operatorDataRoot(
                                      userIdentifier: client.effectiveUserIdentifier
                                  ) else {
                                return .failure(
                                    for: request,
                                    error: windowsSMBError(
                                        WindowsSMBSessionAdmissionFailure.providerUnavailable
                                    )
                                )
                            }
                            do {
                                let result = try await windowsSMBCoordinator.beginPreparation(
                                    payload,
                                    ownerUserID: client.effectiveUserIdentifier,
                                    ownerDataRoot: ownerRoot
                                )
                                return .success(
                                    for: request,
                                    payload: .windowsSMBSessionVerificationRequired(result)
                                )
                            } catch {
                                return .failure(for: request, error: windowsSMBError(error))
                            }
                        case .completeWindowsSMBSession(let payload):
                            guard let windowsSMBCoordinator else {
                                return .failure(
                                    for: request,
                                    error: windowsSMBError(
                                        WindowsSMBSessionAdmissionFailure.providerUnavailable
                                    )
                                )
                            }
                            do {
                                let result = try await windowsSMBCoordinator.completePreparation(
                                    payload,
                                    ownerUserID: client.effectiveUserIdentifier
                                )
                                return .success(
                                    for: request,
                                    payload: .windowsSMBSessionPrepared(result)
                                )
                            } catch {
                                return .failure(for: request, error: windowsSMBError(error))
                            }
                        case .revokeWindowsSMBSession(let payload):
                            guard let windowsSMBCoordinator else {
                                return .failure(
                                    for: request,
                                    error: windowsSMBError(
                                        WindowsSMBSessionAdmissionFailure.providerUnavailable
                                    )
                                )
                            }
                            do {
                                try await windowsSMBCoordinator.revoke(
                                    payload,
                                    ownerUserID: client.effectiveUserIdentifier
                                )
                                return .success(
                                    for: request,
                                    payload: .windowsSMBSessionRevoked
                                )
                            } catch {
                                return .failure(for: request, error: windowsSMBError(error))
                            }
                        default:
                            break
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
                             .controlDownloadJob, .listQualificationAuthority,
                             .acceptQualificationEvidence, .revokeQualificationEvidence,
                             .acceptQualificationCampaign, .revokeQualificationCampaign,
                             .launchTestClient,
                             .stopTestClient, .testClientStatus, .listServiceEvents,
                             .migrateDataRoot, .installMiniTFTPPayload,
                             .clearMiniTFTPPayload, .prepareWindowsSMBSession,
                             .completeWindowsSMBSession,
                             .revokeWindowsSMBSession:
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
                await windowsSMBCoordinator?.stopAll()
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

    private static func runWindowsSMBVerificationMount(
        encodedRequest: String
    ) throws {
        guard let requestData = Data(base64Encoded: encodedRequest),
              requestData.count <= 16 * 1_024 else {
            throw ServiceError.invalidConfiguration(
                "The Windows SMB verification mount request encoding is invalid."
            )
        }
        let request = try JSONDecoder().decode(
            WindowsSMBVerificationMountRequest.self,
            from: requestData
        )
        var passwordData = Data()
        defer {
            if !passwordData.isEmpty {
                passwordData.resetBytes(in: passwordData.startIndex..<passwordData.endIndex)
            }
        }
        while passwordData.count < 257 {
            var chunk = try FileHandle.standardInput.read(
                upToCount: 257 - passwordData.count
            ) ?? Data()
            guard !chunk.isEmpty else { break }
            passwordData.append(chunk)
            chunk.resetBytes(in: chunk.startIndex..<chunk.endIndex)
        }
        let result = try WindowsSMBVerificationMountProcess.mount(
            request: request,
            passwordData: &passwordData
        )
        FileHandle.standardOutput.write(try JSONEncoder().encode(result))
    }

    private static func operatorDataRoot(userIdentifier: UInt32) -> URL? {
        guard userIdentifier > 0,
              let account = getpwuid(uid_t(userIdentifier)) else { return nil }
        let home = URL(fileURLWithPath: String(cString: account.pointee.pw_dir), isDirectory: true)
        guard home.path.hasPrefix("/Users/"), home.path != "/Users" else { return nil }
        return home.appendingPathComponent(
            "Library/Application Support/PXEase",
            isDirectory: true
        )
    }

    private static func windowsSMBError(_ error: Error) -> PXECore.ServiceErrorDTO {
        if let failure = error as? WindowsSMBPreparationFailure {
            return PXECore.ServiceErrorDTO(
                code: failure.serviceErrorCode,
                message: failure.localizedDescription,
                details: ["stage": failure.stage.rawValue]
            )
        }
        if let failure = error as? WindowsSMBSessionAdmissionFailure {
            let code: String
            switch failure {
            case .providerUnavailable: code = "windowsSMBProviderUnavailable"
            case .clientConflict: code = "windowsSMBClientConflict"
            case .requirementsRejected: code = "windowsSMBRequirementsRejected"
            case .cleanupIncomplete: code = "windowsSMBCleanupIncomplete"
            }
            return PXECore.ServiceErrorDTO(code: code, message: failure.localizedDescription)
        }
        if let service = error as? ServiceError {
            return PXECore.ServiceErrorDTO(code: "windowsSMBInvalidRequest", message: service.localizedDescription)
        }
        return PXECore.ServiceErrorDTO(
            code: "windowsSMBProviderUnavailable",
            message: WindowsSMBSessionAdmissionFailure.providerUnavailable.localizedDescription
        )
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
