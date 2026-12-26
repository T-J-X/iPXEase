import Foundation
import PXECore
import PXEServiceKit

struct StudioLocalTestClientBridge: Sendable {
    let prepare: @MainActor @Sendable (LocalTestClientBridgePrepareRequest) async throws -> LocalTestClientBridgeGrant
    let register: @MainActor @Sendable (LocalTestClientBridgeRegisterRequest) async throws -> LocalTestClientBridgeStatus
    let revoke: @MainActor @Sendable (LocalTestClientBridgeReference) async throws -> LocalTestClientBridgeStatus
    let status: @MainActor @Sendable (LocalTestClientBridgeReference) async throws -> LocalTestClientBridgeStatus
}

/// App-owned, unprivileged QEMU lifetime. All networking is granted by the
/// authenticated runner; Start/publication authority stays in the local runtime.
actor StudioLocalTestClientSession: LocalTestClientLaunching {
    enum Phase: Sendable, Equatable { case idle, preparing, running, stopping, cleanupFailed }
    private struct Session {
        let id: UUID
        let authority: ValidatedLocalTestClientAuthority
        let checks: LocalTestClientAuthorityChecks
        let startedAt: Date
        var resources: LocalTestClientResources?
        var grant: LocalTestClientBridgeGrant?
        var ready: LocalTestGuardianReady?
        var executed = false
        var physicalExitConfirmed = false
        var monitor: Task<Void, Never>?
    }
    private let provider: @Sendable () throws -> LocalTestClientProvider
    private let providerValidationOverride: (@Sendable (FirmwareMode) async throws -> ValidatedLocalTestClientProvider)?
    private let bridge: StudioLocalTestClientBridge
    private let guardian: any LocalTestClientGuardianDriving
    private let qmp: any LocalTestClientQMPDriving
    private let serial = LocalTestClientSerialCapture()
    private let resourcesRoot: URL
    private let resourcesFactoryOverride: (@Sendable (UUID, ValidatedLocalTestClientProvider, FirmwareMode, Int) throws -> LocalTestClientResources)?
    private var phase: Phase = .idle
    private var session: Session?
    private var teardown: Task<TestClientStatus, Error>?
    private var teardownID: UUID?
    private var completedTeardowns: [UUID: Result<TestClientStatus, Error>] = [:]
    private var completedTeardownOrder: [UUID] = []
    private var lastStatus = TestClientStatus(evidenceRoot: nil, running: false, qemuPID: nil, serialTail: "", startedAt: nil)
    private var launchTask: Task<TestClientStatus, Error>?
    private var lastFailure: String?
    private var capabilityWork: (id: UUID, task: Task<LocalTestBootCapabilities, Never>)?

    init(provider: @escaping @Sendable () throws -> LocalTestClientProvider,
         bridge: StudioLocalTestClientBridge, resourcesRoot: URL,
         guardian: any LocalTestClientGuardianDriving = LocalTestClientGuardian(),
         qmp: any LocalTestClientQMPDriving = LocalTestClientQMP(),
         providerValidationOverride: (@Sendable (FirmwareMode) async throws -> ValidatedLocalTestClientProvider)? = nil,
         resourcesFactoryOverride: (@Sendable (UUID, ValidatedLocalTestClientProvider, FirmwareMode, Int) throws -> LocalTestClientResources)? = nil) {
        self.provider = provider; self.bridge = bridge; self.resourcesRoot = resourcesRoot
        self.providerValidationOverride = providerValidationOverride
        self.resourcesFactoryOverride = resourcesFactoryOverride
        self.guardian = guardian; self.qmp = qmp
    }

    var phaseForTesting: Phase { phase }

    func capabilities() async -> LocalTestBootCapabilities {
        if let work = capabilityWork { return await work.task.value }
        let id = UUID(), factory = provider
        let task = Task.detached {
            do {
                let provider = try factory()
                var available: Set<FirmwareMode> = [], reasons: [FirmwareMode: String] = [:]
                for firmware in [FirmwareMode.uefiX64, .legacyBIOS] {
                    try Task.checkCancellation()
                    do { _ = try provider.validate(firmware: firmware); available.insert(firmware) }
                    catch { reasons[firmware] = error.localizedDescription }
                }
                try Task.checkCancellation()
                return LocalTestBootCapabilities(availableFirmware: available, reasonsByFirmware: reasons)
            } catch { return .unavailable(error.localizedDescription) }
        }
        capabilityWork = (id, task)
        let result = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        if capabilityWork?.id == id { capabilityWork = nil }
        return result
    }

    func launch(payload: DaemonTestClientLaunchPayload, authority: ValidatedLocalTestClientAuthority,
                checks: LocalTestClientAuthorityChecks) async throws -> TestClientStatus {
        guard phase == .idle, session == nil, teardown == nil else {
            throw ServiceError.busy(retryAfterMilliseconds: 250)
        }
        guard payload.captureImageID == nil, payload.firmware == authority.firmware,
              payload.interfaceName == authority.interfaceBinding.interfaceName else {
            throw ServiceError.invalidConfiguration("Local Test Boot cannot substitute for Qualification Capture.")
        }
        phase = .preparing
        session = Session(id: authority.sessionID, authority: authority, checks: checks, startedAt: Date())
        lastFailure = nil
        let id = authority.sessionID
        let task = Task { try await self.performLaunch(payload: payload, authority: authority, checks: checks) }
        launchTask = task
        do {
            let result = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: { task.cancel() }
            if session?.id == id { launchTask = nil }
            try Task.checkCancellation()
            return result
        } catch {
            let primary = error
            if session?.id == id {
                launchTask = nil
                lastFailure = primary.localizedDescription
                do { _ = try await stop(reason: "Launch failed or was cancelled") }
                catch {
                    throw ServiceError.invalidConfiguration("Test Boot failed: \(primary.localizedDescription). Cleanup remains owned: \(error.localizedDescription)")
                }
            }
            throw primary
        }
    }

    private func performLaunch(payload: DaemonTestClientLaunchPayload,
        authority: ValidatedLocalTestClientAuthority, checks: LocalTestClientAuthorityChecks) async throws -> TestClientStatus {
        let id = authority.sessionID
        try await checks.validate(); try requirePreparing(id)
            // The worker remains owned until verification physically returns.
            // A late result never advances a cancelled/stopped launch.
            let providerFactory = self.provider
            let firmware = payload.firmware
            let validationOverride = providerValidationOverride
            let verification = Task.detached {
                if let validationOverride { return try await validationOverride(firmware) }
                return try providerFactory().validate(firmware: firmware)
            }
            let began = ContinuousClock.now
            let provider = try await withTaskCancellationHandler {
                try await verification.value
            } onCancel: { verification.cancel() }
            try Task.checkCancellation(); try requirePreparing(id)
            guard ContinuousClock.now - began <= .seconds(30) else {
                throw ServiceError.commandTimedOut(executable: "IPXease Test Boot provider verification")
            }
            try await checks.validate(); try requirePreparing(id)
            let resources = try resourcesFactoryOverride?(id, provider, payload.firmware, payload.diskMegabytes)
                ?? LocalTestClientResources(baseRoot: resourcesRoot, sessionID: id,
                    provider: provider, firmware: payload.firmware, diskMegabytes: payload.diskMegabytes)
            session?.resources = resources
            try await serial.start(resources: resources); try requirePreparing(id)
            let request = LocalTestClientBridgePrepareRequest(sessionID: id,
                deploymentRun: authority.deploymentRun,
                network: LocalTestClientNetworkBinding(binding: authority.interfaceBinding, httpPort: authority.httpPort),
                firmware: payload.firmware, maximumRuntimeSeconds: authority.maximumRuntimeSeconds,
                providerID: provider.providerIdentitySHA256, expectedQEMUExecutablePath: provider.executableURL.path,
                expectedQEMUCodeDirectoryHashHex: provider.codeDirectoryHashHex,
                expectedQEMUArchitecture: provider.hostArchitecture)
            let grant = try await bridge.prepare(request)
            session?.grant = grant
            try requirePreparing(id); try grant.validate()
            guard grant.sessionID == id, grant.deploymentRun == authority.deploymentRun,
                  grant.network == request.network, grant.expiresAt > Date() else { throw ServiceError.leaseRejected }
            try await checks.validate(); try requirePreparing(id)
            let arguments = try LocalTestClientArguments.build(provider: provider, firmware: payload.firmware,
                network: LocalTestClientNetworkArguments(macAddress: grant.canonicalMAC,
                    endpointURL: URL(fileURLWithPath: grant.endpointPath)),
                resources: LocalTestClientResourceArguments(qmpSocketURL: resources.qmpSocketURL,
                    serialLogURL: resources.serialLogURL, serialPipeBaseURL: resources.serialPipeBaseURL,
                    variablesURL: resources.variablesURL, diskURL: resources.diskURL),
                memoryMiB: 20_480, display: payload.displayCocoa)
            let ready = try await guardian.prepare(LocalTestGuardianLaunch(provider: provider,
                nonce: grant.launchNonce, maximumRuntimeSeconds: authority.maximumRuntimeSeconds,
                arguments: arguments, workingDirectory: resources.root))
            session?.ready = ready
            try requirePreparing(id)
            let gated = try await register(.gatedChild, grant: grant, ready: ready)
            try requirePreparing(id)
            try validateAcknowledgement(gated, grant: grant, ready: ready, stage: .gatedChild)
            try await checks.validate(); try requirePreparing(id)
            // Repeat all dependency/asset pins after the asynchronous admission.
            let bindingVerification = Task.detached { try provider.revalidateBindings() }
            try await withTaskCancellationHandler { try await bindingVerification.value }
                onCancel: { bindingVerification.cancel() }
            try requirePreparing(id)
            // Heavy QEMU is loaded only after the helper durably owns this birth.
            try await guardian.execute(nonce: grant.launchNonce)
            session?.executed = true
            try requirePreparing(id)
            try await qmp.connect(socketURL: resources.qmpSocketURL,
                expectedProcessIdentifier: ready.gatedChild.processIdentifier,
                onVerifiedSocket: { identity in
                    try resources.recordExistingResource(name: "qmp.sock", expectedSocketIdentity: identity)
                })
            try resources.recordExistingResource(name: "qmp.sock")
            try requirePreparing(id)
            let active = try await register(.activePeer, grant: grant, ready: ready)
            try requirePreparing(id)
            try validateAcknowledgement(active, grant: grant, ready: ready, stage: .activePeer)
            try await checks.validate(); try requirePreparing(id)
            try await checks.activateScope(grant, active); try requirePreparing(id)
            try await qmp.resumeAndVerifyRunning(); try requirePreparing(id)
            try await checks.validate(); try requirePreparing(id)
            phase = .running
            session?.monitor = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(2)) } catch { return }
                    guard let self else { return }
                    guard await self.monitorIsValid(id) else {
                        await self.monitorFailed(id)
                        return
                    }
                }
            }
            return await status()
    }

    func stop(reason: String) async throws -> TestClientStatus {
        if teardown == nil {
            guard let session else { return lastStatus }
            beginTeardown(session.id, reason: reason)
        }
        guard let admittedID = teardownID else { throw ServiceError.serviceNotRunning }
        let deadline = ContinuousClock.now.advanced(by: .seconds(20))
        while completedTeardowns[admittedID] == nil {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else {
                throw ServiceError.commandTimedOut(executable: "IPXease Local Test Boot cleanup; owned cleanup remains active")
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        return try completedTeardowns[admittedID]!.get()
    }

    func status() async -> TestClientStatus {
        guard let session else { return lastStatus }
        return TestClientStatus(evidenceRoot: session.resources?.root.path,
            running: session.executed && !session.physicalExitConfirmed,
            qemuPID: session.ready?.gatedChild.processIdentifier,
            serialTail: await serial.tail(), startedAt: session.startedAt,
            cleanupDetail: phase == .cleanupFailed ? String((lastFailure ?? "Cleanup could not be confirmed.").prefix(512))
                : phase == .stopping ? "Owned cleanup remains in progress." : nil)
    }

    private func beginTeardown(_ id: UUID, reason: String) {
        guard session?.id == id, teardown == nil else { return }
        phase = .stopping
        let attempt = UUID()
        teardownID = attempt
        capabilityWork?.task.cancel()
        teardown = Task {
            do {
                let result = try await self.cleanup(id, reason: reason)
                self.finishTeardown(.success(result), attempt: attempt)
                return result
            } catch {
                self.finishTeardown(.failure(error), attempt: attempt)
                throw error
            }
        }
    }

    private func finishTeardown(_ result: Result<TestClientStatus, Error>, attempt: UUID) {
        completedTeardowns[attempt] = result
        completedTeardownOrder.append(attempt)
        while completedTeardownOrder.count > 8 { completedTeardowns.removeValue(forKey: completedTeardownOrder.removeFirst()) }
        if teardownID == attempt { teardown = nil }
        if case .failure(let error) = result { phase = .cleanupFailed; lastFailure = error.localizedDescription }
    }

    private func register(_ stage: LocalTestClientBridgeRegistrationStage,
                          grant: LocalTestClientBridgeGrant, ready: LocalTestGuardianReady) async throws -> LocalTestClientBridgeStatus {
        try await bridge.register(LocalTestClientBridgeRegisterRequest(sessionID: grant.sessionID,
            bridgeID: grant.bridgeID, launchNonce: grant.launchNonce, stage: stage,
            guardianPID: ready.guardian.processIdentifier, qemuPID: ready.gatedChild.processIdentifier))
    }

    private func validateAcknowledgement(_ status: LocalTestClientBridgeStatus,
        grant: LocalTestClientBridgeGrant, ready: LocalTestGuardianReady,
        stage: LocalTestClientBridgeRegistrationStage) throws {
        try status.validate()
        guard status.sessionID == grant.sessionID, status.bridgeID == grant.bridgeID,
              status.launchNonce == grant.launchNonce,
              status.state == (stage == .gatedChild ? .gatedChild : .active),
              status.supervisorIdentity == ready.guardian,
              status.physicalClientIdentity?.hasSameBirth(as: ready.gatedChild) == true,
              status.physicalClientIdentity?.parentProcessIdentifier == ready.guardian.processIdentifier,
              status.runnerLeaseExpiresAt.map({ $0 > Date() }) == true else { throw ServiceError.leaseRejected }
    }

    private func requirePreparing(_ id: UUID) throws {
        try Task.checkCancellation()
        guard session?.id == id, phase == .preparing else { throw ServiceError.serviceNotRunning }
    }

    private func monitorIsValid(_ id: UUID) async -> Bool {
        guard let current = session, current.id == id, phase == .running,
              let grant = current.grant, let ready = current.ready, grant.expiresAt > Date() else { return false }
        do {
            try await current.checks.validate()
            guard session?.id == id, phase == .running, await guardian.isRunning() else { return false }
            let status = try await bridge.status(LocalTestClientBridgeReference(sessionID: id, bridgeID: grant.bridgeID))
            guard session?.id == id, phase == .running else { return false }
            try validateAcknowledgement(status, grant: grant, ready: ready, stage: .activePeer)
            return true
        } catch { return false }
    }

    private func monitorFailed(_ id: UUID) {
        guard session?.id == id, phase == .running else { return }
        // Do not await cleanup from its own monitor: cleanup cancels and joins it.
        beginTeardown(id, reason: "Client or publication authority ended")
    }

    private func cleanup(_ id: UUID, reason: String) async throws -> TestClientStatus {
        guard let current = session, current.id == id else { return await status() }
        current.monitor?.cancel()
        let ownedLaunch = launchTask
        ownedLaunch?.cancel()
        await current.checks.revokeScope(id)
        await qmp.close()
        let reference = LocalTestClientBridgeReference(sessionID: id, bridgeID: current.grant?.bridgeID)
        let bridge = self.bridge
        let guardian = self.guardian
        async let networkCleanup: Result<LocalTestClientBridgeStatus, Error> = {
            do { return .success(try await bridge.revoke(reference)) } catch { return .failure(error) }
        }()
        async let guardianCleanup: Result<Void, Error> = {
            do { try await guardian.stop(); return .success(()) } catch { return .failure(error) }
        }()
        var failures: [String] = []
        do {
            let result = try await networkCleanup.get()
            try result.validate()
            guard result.sessionID == id, result.state == .stopped,
                  result.physicalClientIdentity == nil else { throw ServiceError.leaseRejected }
            session?.physicalExitConfirmed = true
        } catch { failures.append("network/physical-client cleanup: \(error.localizedDescription)") }
        do { try await guardianCleanup.get() }
        catch { failures.append("supervisor cleanup: \(error.localizedDescription)") }
        _ = await ownedLaunch?.result
        // A request queued before Stop can physically begin after the first
        // cleanup observed no child. Drain its worker, then fence the exact
        // session again before releasing admission or removing its resources.
        if ownedLaunch != nil {
            let finalReference = LocalTestClientBridgeReference(sessionID: id, bridgeID: session?.grant?.bridgeID)
            async let finalNetwork: Result<LocalTestClientBridgeStatus, Error> = {
                do { return .success(try await bridge.revoke(finalReference)) } catch { return .failure(error) }
            }()
            async let finalGuardian: Result<Void, Error> = {
                do { try await guardian.stop(); return .success(()) } catch { return .failure(error) }
            }()
            // The final physical observation supersedes an early stop response.
            failures.removeAll()
            do {
                let result = try await finalNetwork.get()
                try result.validate()
                guard result.sessionID == id, result.state == .stopped,
                      result.physicalClientIdentity == nil else { throw ServiceError.leaseRejected }
                session?.physicalExitConfirmed = true
            } catch { failures.append("final network/physical-client cleanup: \(error.localizedDescription)") }
            do { try await finalGuardian.get() }
            catch { failures.append("final supervisor cleanup: \(error.localizedDescription)") }
        }
        await current.monitor?.value
        guard failures.isEmpty else {
            throw ServiceError.invalidConfiguration(failures.joined(separator: "; "))
        }
        await serial.close()
        try current.resources?.removeDisposableResources()
        let final = TestClientStatus(evidenceRoot: current.resources?.root.path, running: false,
            qemuPID: nil, serialTail: await serial.tail(), startedAt: current.startedAt)
        session = nil; launchTask = nil; phase = .idle; lastStatus = final
        return final
    }
}
