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

private struct RunnerStartupRecoveryState: Sendable {
    let stateRoot: URL
    let dnsmasqLedger: URL
}

private struct RunnerStartupAdmission: Sendable {
    let listener: PXEDaemonXPCListener
    let runner: PrivilegedRunnerLifecycle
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
            if arguments.count == 2,
               arguments[0] == "--windows-smb-verification-unmount" {
                try runWindowsSMBVerificationUnmount(encodedRequest: arguments[1])
                return
            }
            // The privileged daemon is permanently a data-plane runner. The
            // embedded SMAppService form has no arguments; the local package
            // uses the explicit --runner-only spelling. Both expose exactly
            // the same restricted XPC surface.
            if RunnerSurface.acceptsXPCLaunch(arguments: arguments) {
                guard let thirdPartyRoot = bundledThirdPartyRoot() else {
                    throw ServiceError.invalidConfiguration(
                        "The installed runner could not locate its sealed application resources."
                    )
                }
                let windowsSMBCoordinator = PrivilegedWindowsSMBSessionCoordinator(
                    thirdPartyRoot: thirdPartyRoot,
                    verificationMounterExecutable: URL(
                        fileURLWithPath: CommandLine.arguments[0]
                    )
                )
                let legacyBundledDNSMasqExecutable = thirdPartyRoot.appendingPathComponent(
                    BundledComponentLocator.runnerDNSMasqRelativePath
                ).standardizedFileURL
                let componentLocator = try BundledComponentLocator(
                    thirdPartyRoot: thirdPartyRoot
                )
                let startup = try await RunnerStartupOrchestrator.start(
                    recoverProtectedSMB: {
                        try await windowsSMBCoordinator.reconcileOrphanedSessions()
                    },
                    recoverProxyDHCP: {
                        // This recovery is independent of protected SMB. The
                        // orchestrator always attempts both before validating
                        // bundle resources or opening XPC admission.
                        let preparedRoot = try RunnerPrivilegedFilesystem
                            .prepareStateRoot()
                        try RunnerBootstrapExecutableInstallation
                            .validatePrivilegedStateRoot(preparedRoot)
                        try await LocalTestClientCrashRecovery.recoverBeforeAdmission(stateRoot: preparedRoot)
                        let dnsmasqLedger = preparedRoot.appendingPathComponent(
                            "dnsmasq-process.json"
                        )
                        let expectedRecoveryExecutable = try
                            RunnerBootstrapExecutableInstallation
                                .expectedExecutableForOrphanRecovery(
                                    ledgerURL: dnsmasqLedger,
                                    legacyBundledExecutable:
                                        legacyBundledDNSMasqExecutable,
                                    stateRoot: preparedRoot
                                )
                        try await OwnedProcessLedger.cleanOrphan(
                            at: dnsmasqLedger,
                            expectedRole: "dnsmasq",
                            expectedExecutable: expectedRecoveryExecutable
                        )
                        return RunnerStartupRecoveryState(
                            stateRoot: preparedRoot,
                            dnsmasqLedger: dnsmasqLedger
                        )
                    },
                    validateBundle: { recovery in
                        try await componentLocator.installValidatedDNSMasq(
                            in: recovery.stateRoot
                        )
                    },
                    openAdmission: { recovery, dnsmasqExecutable in
                        let runner = PrivilegedRunnerLifecycle(
                            dnsmasqSupervisor: DNSMasqSupervisor(
                                executableURL: dnsmasqExecutable,
                                configurationURL: recovery.stateRoot
                                    .appendingPathComponent("dnsmasq.conf"),
                                leaseFileURL: recovery.stateRoot
                                    .appendingPathComponent(
                                        "Runtime",
                                        isDirectory: true
                                    )
                                    .appendingPathComponent("dnsmasq.leases"),
                                ownershipLedgerURL: recovery.dnsmasqLedger,
                                logSink: try PrivateBoundedLogSink(
                                    fileURL: recovery.stateRoot
                                        .appendingPathComponent("dnsmasq.log")
                                )
                            ),
                            localTestClientStateRoot: recovery.stateRoot
                        )
                        // This actor is retained only for the one direct
                        // legacy-root migration method. No lifecycle request
                        // is routed through its generic control-plane handler.
                        let migrationRuntime = DaemonServiceRuntime()
                        let requirement = try XPCClientCodeSigningValidator
                            .siblingApplicationRequirement()
                        let listener = PXEDaemonXPCListener(
                            clientRequirement: requirement,
                            onConnectionInvalidated: { identity in
                                // Service ownership is connection-bound: when
                                // the owning app's XPC connection dies, stop
                                // both privileged data-plane lanes.
                                Task {
                                    await runner.stopIfOwnerDisconnected(identity)
                                    await windowsSMBCoordinator.stopAll(
                                        ownerClient: identity
                                    )
                                }
                            },
                            handler: { request, client in
                                if !RunnerSurface.admits(request, client: client) {
                                    return RunnerSurface.runnerOnlyResponse(for: request)
                                }
                                if PrivilegedRunnerLifecycle.handledKinds.contains(
                                    request.kind
                                ) {
                                    return await runner.handle(request, client: client)
                                }
                                switch request.payload {
                                case .prepareWindowsSMBSession(let payload):
                                    guard let ownerRoot = RunnerSurface.canonicalDataRoot(
                                              forAuthenticatedUserIdentifier:
                                                  client.effectiveUserIdentifier
                                          ) else {
                                        return .failure(
                                            for: request,
                                            error: windowsSMBError(
                                                WindowsSMBSessionAdmissionFailure
                                                    .providerUnavailable
                                            )
                                        )
                                    }
                                    do {
                                        let result = try await windowsSMBCoordinator
                                            .beginPreparation(
                                                payload,
                                                client: client,
                                                ownerDataRoot: ownerRoot
                                            )
                                        return .success(
                                            for: request,
                                            payload: .windowsSMBSessionVerificationRequired(
                                                result
                                            )
                                        )
                                    } catch {
                                        return .failure(
                                            for: request,
                                            error: windowsSMBError(error)
                                        )
                                    }
                                case .completeWindowsSMBSession(let payload):
                                    do {
                                        let result = try await windowsSMBCoordinator
                                            .completePreparation(
                                                payload,
                                                client: client
                                            )
                                        return .success(
                                            for: request,
                                            payload: .windowsSMBSessionPrepared(result)
                                        )
                                    } catch {
                                        return .failure(
                                            for: request,
                                            error: windowsSMBError(error)
                                        )
                                    }
                                case .revokeWindowsSMBSession(let payload):
                                    do {
                                        try await windowsSMBCoordinator.revoke(
                                            payload,
                                            client: client
                                        )
                                        return .success(
                                            for: request,
                                            payload: .windowsSMBSessionRevoked
                                        )
                                    } catch {
                                        return .failure(
                                            for: request,
                                            error: windowsSMBError(error)
                                        )
                                    }
                                case .migrateDataRoot(let payload):
                                    do {
                                        try request.validate()
                                        let result = try await migrationRuntime
                                            .migrateDataRoot(
                                                payload,
                                                client: client
                                            )
                                        return .success(
                                            for: request,
                                            payload: .dataRootMigrated(result)
                                        )
                                    } catch {
                                        return .failure(
                                            for: request,
                                            error: runnerError(error)
                                        )
                                    }
                                default:
                                    return RunnerSurface.runnerOnlyResponse(for: request)
                                }
                            },
                            importHandler: { request, _, _ in
                                guard !RunnerSurface.supportsReadOnlyFileHandleRoute(
                                    request.kind
                                ) else {
                                    // A future policy edit cannot grant a
                                    // file-handle route without an explicit
                                    // reviewed adapter.
                                    return RunnerSurface.runnerOnlyResponse(for: request)
                                }
                                return RunnerSurface.runnerOnlyResponse(for: request)
                            }
                        )
                        listener.resume()
                        return RunnerStartupAdmission(
                            listener: listener,
                            runner: runner
                        )
                    }
                )
                await waitForTerminationSignal()
                // Close admission first so cleanup cannot race a newly accepted
                // request. The listener also cancels work owned by connections.
                _ = await startup.listener.invalidateAndDrain(timeout: 5)
                await windowsSMBCoordinator.stopAll()
                try await startup.runner.shutdown()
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
        Usage: PXEStudioDaemon [--runner-only]
        Usage: PXEStudioDaemon --preflight CONFIG.json

        With no explicit mode, or with --runner-only, the helper hosts its authenticated privileged runner and starts no network listeners until requested.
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
        let worker = try WindowsSMBVerificationWorkerIdentity.captureCurrent()
        let outcome: WindowsSMBVerificationMountWorkerOutcome
        do {
            let result = try WindowsSMBVerificationMountProcess.mount(
                request: request,
                passwordData: &passwordData
            )
            outcome = WindowsSMBVerificationMountWorkerOutcome(
                request: request, worker: worker, result: result, nativeStatus: nil
            )
        } catch let failure as WindowsSMBVerificationNativeMountFailure {
            outcome = WindowsSMBVerificationMountWorkerOutcome(
                request: request, worker: worker, result: nil, nativeStatus: failure.status
            )
        }
        // This is not an exit receipt. The privileged parent must confirm this
        // exact PID/birth identity has exited before accepting it or retrying.
        FileHandle.standardOutput.write(try JSONEncoder().encode(outcome))
    }

    private static func runWindowsSMBVerificationUnmount(
        encodedRequest: String
    ) throws {
        guard let requestData = Data(base64Encoded: encodedRequest),
              requestData.count <= 16 * 1_024 else {
            throw ServiceError.invalidConfiguration(
                "The Windows SMB verification unmount request encoding is invalid."
            )
        }
        let request = try JSONDecoder().decode(
            WindowsSMBVerificationUnmountRequest.self,
            from: requestData
        )
        let result = try WindowsSMBVerificationUnmountProcess.unmount(
            request: request
        )
        FileHandle.standardOutput.write(try JSONEncoder().encode(result))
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

    private static func runnerError(_ error: Error) -> PXECore.ServiceErrorDTO {
        if error is CancellationError {
            return PXECore.ServiceErrorDTO(
                code: "cancelled",
                message: "The operation was cancelled."
            )
        }
        if let contract = error as? DaemonXPCContractError {
            let code = switch contract {
            case .unsupportedVersion: "unsupportedVersion"
            case .invalidDeadline: "invalidDeadline"
            case .deadlineExceeded: "deadlineExceeded"
            case .correlationMismatch: "correlationMismatch"
            case .commandMismatch: "commandMismatch"
            case .kindMismatch: "kindMismatch"
            case .embeddedCommandMismatch: "embeddedCommandMismatch"
            case .sourceLeaseRequired: "sourceLeaseRequired"
            }
            return PXECore.ServiceErrorDTO(
                code: code,
                message: contract.localizedDescription
            )
        }
        if let service = error as? ServiceError {
            let code = switch service {
            case .busy: "busy"
            case .leaseRejected: "leaseRejected"
            case .serviceAlreadyRunning: "alreadyRunning"
            case .serviceNotRunning: "notRunning"
            case .commandTimedOut: "deadlineExceeded"
            case .invalidConfiguration: "invalidRequest"
            case .unsafePath: "unsafePath"
            case .commandFailed: "commandFailed"
            case .managementOwnerMismatch: "managementOwnerMismatch"
            case .importFailed: "importFailed"
            case .catalogCorrupt: "catalogCorrupt"
            }
            return PXECore.ServiceErrorDTO(
                code: code,
                message: service.localizedDescription
            )
        }
        return PXECore.ServiceErrorDTO(
            code: "internalError",
            message: error.localizedDescription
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
