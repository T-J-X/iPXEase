import Darwin
import Foundation
import PXECore

struct LocalTestClientBridgeRunnerAuthority: Sendable, Equatable {
    let owner: DaemonXPCClientIdentity
    let groupIdentifier: UInt32
    let instanceID: UUID
    let leaseID: UUID
    let leaseExpiresAt: Date
    let leaseTimeToLiveSeconds: TimeInterval
    let lifecycleGeneration: UInt64
    let network: LocalTestClientNetworkBinding

    func hasSameAuthority(as other: Self) -> Bool {
        owner == other.owner && groupIdentifier == other.groupIdentifier && instanceID == other.instanceID
            && leaseID == other.leaseID && leaseTimeToLiveSeconds == other.leaseTimeToLiveSeconds && lifecycleGeneration == other.lifecycleGeneration && network == other.network
    }
}

struct LocalTestClientNativeInterfaceParameters: Sendable, Equatable {
    let canonicalMAC: String
    let maximumFrameBytes: Int
}

protocol LocalTestClientNativeInterfaceDriving: AnyObject, Sendable {
    func start(interfaceName: String) async throws -> LocalTestClientNativeInterfaceParameters
    func installFrameReceiver(_ receive: @escaping @Sendable (Data) async -> Void) async throws
    func write(_ frame: Data) async throws
    func stop() async throws
    func isPhysicallyStopped() async -> Bool
    func isHealthy() async -> Bool
}

protocol LocalTestClientEthernetRelaying: AnyObject, Sendable {
    func open(bridgeID: UUID, userID: UInt32, groupID: UInt32, mac: String, maximumFrameBytes: Int,
              receive: @escaping @Sendable (Data) async -> Void) async throws -> String
    func endpointReceipt() async throws -> LocalTestClientBridgeEndpointReceipt
    func peerIdentity() async throws -> (pid: Int32, uid: UInt32)?
    func enableForwarding(expectedPID: Int32, expectedUID: UInt32) async throws
    func send(_ frame: Data) async throws
    func stop() async throws
    func isPhysicallyStopped() async -> Bool
}

struct LocalTestClientBridgePreparedRecoveryRecord: Codable, Sendable, Equatable {
    let schemaVersion: Int
    let sessionID: UUID
    let bridgeID: UUID
    let launchNonce: UUID
    let ownerUserID: UInt32
    let originalGUI: LocalTestClientProcessIdentity
    let endpointReceipt: LocalTestClientBridgeEndpointReceipt
}

enum LocalTestClientBridgeRecoveryEnvelope: Codable, Sendable, Equatable {
    case prepared(LocalTestClientBridgePreparedRecoveryRecord)
    case registered(LocalTestClientBridgeRecoveryRecord)
}

/// Root-owned receipt records the pre-exec birth and the only permitted
/// executable transition. It is written before the gate registration ACK.
struct LocalTestClientBridgeRecoveryRecord: Codable, Sendable, Equatable {
    let schemaVersion: Int
    let sessionID: UUID
    let bridgeID: UUID
    let launchNonce: UUID
    let ownerUserID: UInt32
    let originalGUI: LocalTestClientProcessIdentity
    let guardian: LocalTestClientProcessIdentity
    let gatedChild: LocalTestClientProcessIdentity
    let expectedQEMUExecutablePath: String
    let expectedQEMUCodeDirectoryHashHex: String
    let expectedQEMUArchitecture: String
    let providerID: String
    let supervisorCodeDirectoryHashHex: String
    let endpointReceipt: LocalTestClientBridgeEndpointReceipt
    var stage: LocalTestClientBridgeRegistrationStage
}

struct LocalTestClientBridgeDependencies: Sendable {
    let makeNative: @Sendable () -> any LocalTestClientNativeInterfaceDriving
    let makeRelay: @Sendable () -> any LocalTestClientEthernetRelaying
    let interfaces: @Sendable () throws -> [String]
    let inspect: @Sendable (Int32) throws -> LocalTestClientProcessIdentity?
    let verifyGuardian: @Sendable (LocalTestClientProcessIdentity, LocalTestClientProcessIdentity) throws -> String
    let verifyProvider: @Sendable (LocalTestClientProcessIdentity, LocalTestClientBridgePrepareRequest) throws -> Void
    let persistPrepared: @Sendable (LocalTestClientBridgePreparedRecoveryRecord) throws -> Void
    let persist: @Sendable (LocalTestClientBridgeRecoveryRecord) throws -> Void
    let removeReceipt: @Sendable (UUID) throws -> Void
    let terminate: @Sendable (LocalTestClientBridgeRecoveryRecord) async throws -> Void
}

/// Owns one native interface and one app-user child chain. Teardown admission
/// remains occupied until both native callbacks and physical children exit.
actor PrivilegedLocalTestClientBridge {
    private struct Operation {
        let request: LocalTestClientBridgePrepareRequest
        let authority: LocalTestClientBridgeRunnerAuthority
        let bridgeID: UUID
        let nonce: UUID
        let gui: LocalTestClientProcessIdentity
        let hardDeadline: ContinuousClock.Instant
        let admissionDeadline: ContinuousClock.Instant
        let wallHardDeadline: Date
        let native: any LocalTestClientNativeInterfaceDriving
        let relay: any LocalTestClientEthernetRelaying
        let validateAuthority: @Sendable () async throws -> LocalTestClientBridgeRunnerAuthority
        var state: LocalTestClientBridgeState = .preparing
        var grant: LocalTestClientBridgeGrant?
        var recovery: LocalTestClientBridgeRecoveryRecord?
        var lastLeaseExpiry: Date
        var leaseDeadline: ContinuousClock.Instant
        var lastError: String?
    }

    /// Cancels are bound to the daemon's exact authenticated connection and
    /// runner lifetime. A missing operation is still a real cancellation.
    private struct CancellationKey: Hashable {
        let owner: DaemonXPCClientIdentity
        let runnerInstanceID: UUID
        let lifecycleGeneration: UInt64
        let sessionID: UUID
    }

    private struct CancellationRecord {
        // Nil is the conservative pre-prepare fence for this exact session.
        let deploymentRun: DeploymentRunIdentity?
    }

    private static let maximumRetainedCancellations = 256
    private var cancelledSessions: [CancellationKey: CancellationRecord] = [:]
    private var runnerInstanceID: UUID?
    private var minimumLifecycleGeneration: UInt64 = 0
    // Saturation seals new preparation instead of forgetting an older cancel.
    // A joined runner Stop is the only event allowed to release this fence.
    private var sealedThroughGeneration: UInt64?

    private let dependencies: LocalTestClientBridgeDependencies
    private var operation: Operation?
    private var watchdog: Task<Void, Never>?
    private var teardown: (id: UUID, task: Task<Void, any Error>)?
    private let clock = ContinuousClock()

    init(dependencies: LocalTestClientBridgeDependencies) { self.dependencies = dependencies }

    static func production(stateRoot: URL) -> PrivilegedLocalTestClientBridge {
        let store = LocalTestClientBridgeRecoveryStore(stateRoot: stateRoot)
        return PrivilegedLocalTestClientBridge(dependencies: LocalTestClientBridgeDependencies(
            makeNative: { LocalTestClientVMNetDriver() }, makeRelay: { LocalTestClientEthernetRelay() },
            interfaces: { try LocalTestClientVMNetDriver.availableBridgedInterfaces() },
            inspect: LocalTestClientProcessInspection.identity,
            verifyGuardian: LocalTestClientProcessInspection.verifyGuardian,
            verifyProvider: LocalTestClientProcessInspection.verifyProvider,
            persistPrepared: { try store.persistPrepared($0) }, persist: { try store.persist($0) }, removeReceipt: { try store.remove($0) },
            terminate: LocalTestClientProcessInspection.terminate))
    }

    func capabilities(_ request: LocalTestClientBridgeCapabilitiesRequest,
                      resolver: IPv4InterfaceResolver) throws -> LocalTestClientBridgeCapabilities {
        try request.validate()
        _ = try resolver.resolve(interfaceName: request.interfaceName, address: request.address)
        let interfaces = try dependencies.interfaces().sorted()
        let supported = interfaces.contains(request.interfaceName)
        return LocalTestClientBridgeCapabilities(supported: supported, availableInterfaces: interfaces,
            reason: supported ? nil : "The selected wired interface cannot host a local Test Boot bridge.")
    }

    func prepare(_ request: LocalTestClientBridgePrepareRequest,
                 authority: LocalTestClientBridgeRunnerAuthority,
                 validateAuthority: @escaping @Sendable () async throws -> LocalTestClientBridgeRunnerAuthority)
        async throws -> LocalTestClientBridgeGrant {
        try request.validate()
        try Task.checkCancellation()
        try requirePreparationAdmission(request, authority: authority)
        // This await closes the interval between the runner's first authority
        // capture and bridge admission. Stop/disconnect may win that interval.
        let currentAuthority = try await validateAuthority()
        try Task.checkCancellation()
        guard currentAuthority.hasSameAuthority(as: authority), currentAuthority.leaseExpiresAt > Date() else {
            throw ServiceError.leaseRejected
        }
        try requirePreparationAdmission(request, authority: authority)
        guard operation == nil, teardown == nil else {
            throw ServiceError.invalidConfiguration("The previous Test Boot client still owns resources. Stop it first.")
        }
        guard request.network == authority.network, authority.owner.effectiveUserIdentifier > 0,
              authority.leaseExpiresAt > Date(),
              try dependencies.interfaces().contains(request.network.interfaceName),
              let gui = try dependencies.inspect(authority.owner.processIdentifier),
              gui.effectiveUserIdentifier == authority.owner.effectiveUserIdentifier else {
            throw ServiceError.leaseRejected
        }
        try gui.validate()
        let supervisorPath = URL(fileURLWithPath: gui.executablePath).deletingLastPathComponent()
            .appendingPathComponent("IPXeaseLocalTestSupervisor").path
        guard request.expectedQEMUExecutablePath != supervisorPath else {
            throw ServiceError.invalidConfiguration("The QEMU provider assertion cannot name the trusted supervisor.")
        }
        let bridgeID = UUID(), nonce = UUID()
        operation = Operation(request: request, authority: authority, bridgeID: bridgeID, nonce: nonce,
            gui: gui, hardDeadline: clock.now.advanced(by: .seconds(request.maximumRuntimeSeconds)),
            admissionDeadline: clock.now.advanced(by: .seconds(30)),
            wallHardDeadline: Date().addingTimeInterval(TimeInterval(request.maximumRuntimeSeconds)),
            native: dependencies.makeNative(), relay: dependencies.makeRelay(), validateAuthority: validateAuthority,
            lastLeaseExpiry: authority.leaseExpiresAt,
            leaseDeadline: clock.now.advanced(by: .seconds(max(0, min(30, authority.leaseTimeToLiveSeconds,
                authority.leaseExpiresAt.timeIntervalSinceNow)))))
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                if await self.watchdogCheck(bridgeID: bridgeID) { return }
            }
        }
        do {
            guard let owned = operation else { throw CancellationError() }
            let parameters = try await owned.native.start(interfaceName: request.network.interfaceName)
            try await checkCurrent(bridgeID: bridgeID)
            guard LocalTestBridgeValidation.mac(parameters.canonicalMAC) != nil,
                  (14...65_536).contains(parameters.maximumFrameBytes) else {
                throw ServiceError.invalidConfiguration("The native bridge returned invalid frame parameters.")
            }
            let endpoint = try await owned.relay.open(bridgeID: bridgeID,
                userID: authority.owner.effectiveUserIdentifier, groupID: authority.groupIdentifier,
                mac: parameters.canonicalMAC, maximumFrameBytes: parameters.maximumFrameBytes,
                receive: { [weak self] frame in await self?.writeToNative(frame, bridgeID: bridgeID) })
            try await checkCurrent(bridgeID: bridgeID)
            let endpointReceipt = try await owned.relay.endpointReceipt()
            try await checkCurrent(bridgeID: bridgeID)
            try dependencies.persistPrepared(LocalTestClientBridgePreparedRecoveryRecord(schemaVersion: 1,
                sessionID: request.sessionID, bridgeID: bridgeID, launchNonce: nonce,
                ownerUserID: authority.owner.effectiveUserIdentifier, originalGUI: owned.gui, endpointReceipt: endpointReceipt))
            try await owned.native.installFrameReceiver { [weak self] frame in
                await self?.writeToPeer(frame, bridgeID: bridgeID)
            }
            try await checkCurrent(bridgeID: bridgeID)
            guard let current = operation, current.bridgeID == bridgeID, current.state == .preparing else {
                throw CancellationError()
            }
            let grant = LocalTestClientBridgeGrant(sessionID: request.sessionID, bridgeID: bridgeID,
                launchNonce: nonce, deploymentRun: request.deploymentRun, network: request.network,
                runnerInstanceID: authority.instanceID, runnerLeaseID: authority.leaseID,
                lifecycleGeneration: authority.lifecycleGeneration, canonicalMAC: parameters.canonicalMAC,
                endpointPath: endpoint, maximumFrameBytes: parameters.maximumFrameBytes,
                expiresAt: current.wallHardDeadline)
            try grant.validate()
            operation?.grant = grant; operation?.state = .awaitingClient
            return grant
        } catch {
            let original = error
            do { try await stopOwned(reason: "Test Boot preparation failed.", expectedBridgeID: bridgeID) }
            catch { throw ServiceError.invalidConfiguration("Test Boot preparation failed; cleanup retained: \(error.localizedDescription)") }
            throw original
        }
    }

    func register(_ request: LocalTestClientBridgeRegisterRequest, client: DaemonXPCClientIdentity)
        async throws -> LocalTestClientBridgeStatus {
        try request.validate()
        let owned = try require(request.sessionID, bridgeID: request.bridgeID, client: client)
        guard owned.nonce == request.launchNonce else { throw ServiceError.leaseRejected }
        try await checkCurrent(bridgeID: owned.bridgeID)
        guard let gui = try dependencies.inspect(owned.gui.processIdentifier), gui == owned.gui,
              let guardian = try dependencies.inspect(request.guardianPID),
              let child = try dependencies.inspect(request.qemuPID),
              guardian.parentProcessIdentifier == gui.processIdentifier,
              child.parentProcessIdentifier == guardian.processIdentifier,
              guardian.effectiveUserIdentifier == client.effectiveUserIdentifier,
              child.effectiveUserIdentifier == client.effectiveUserIdentifier else {
            throw ServiceError.leaseRejected
        }
        let guardianCodeHash = try dependencies.verifyGuardian(guardian, gui)
        switch request.stage {
        case .gatedChild:
            guard owned.state == .awaitingClient, owned.recovery == nil else {
                throw ServiceError.invalidConfiguration("The Test Boot gate registration was late or replayed.")
            }
            // Both are the fixed signed sibling while the child is still tiny.
            guard try dependencies.verifyGuardian(child, gui) == guardianCodeHash else { throw ServiceError.leaseRejected }
            let endpointReceipt = try await owned.relay.endpointReceipt()
            try await checkCurrent(bridgeID: owned.bridgeID)
            guard let current = operation, current.bridgeID == owned.bridgeID,
                  current.state == .awaitingClient, current.recovery == nil else { throw ServiceError.leaseRejected }
            let record = LocalTestClientBridgeRecoveryRecord(schemaVersion: 1,
                sessionID: request.sessionID, bridgeID: owned.bridgeID, launchNonce: owned.nonce,
                ownerUserID: client.effectiveUserIdentifier, originalGUI: gui, guardian: guardian,
                gatedChild: child, expectedQEMUExecutablePath: owned.request.expectedQEMUExecutablePath,
                expectedQEMUCodeDirectoryHashHex: owned.request.expectedQEMUCodeDirectoryHashHex,
                expectedQEMUArchitecture: owned.request.expectedQEMUArchitecture,
                providerID: owned.request.providerID, supervisorCodeDirectoryHashHex: guardianCodeHash, endpointReceipt: endpointReceipt, stage: .gatedChild)
            // Store in-memory authority before fsync; a failed fsync still owns
            // this exact small child and cannot release it for QEMU execution.
            operation?.recovery = record
            try dependencies.persist(record)
            try await checkCurrent(bridgeID: owned.bridgeID)
            guard let observedGuardian = try dependencies.inspect(guardian.processIdentifier),
                  observedGuardian == guardian,
                  let observedChild = try dependencies.inspect(child.processIdentifier), observedChild == child else {
                throw ServiceError.leaseRejected
            }
            operation?.state = .gatedChild
        case .activePeer:
            guard owned.state == .gatedChild, var record = owned.recovery,
                  guardian == record.guardian, child.hasSameBirth(as: record.gatedChild),
                  child.parentProcessIdentifier == record.guardian.processIdentifier else {
                throw ServiceError.invalidConfiguration("The Test Boot peer registration was late, replayed or changed process birth.")
            }
            try dependencies.verifyProvider(child, owned.request)
            guard let peer = try await owned.relay.peerIdentity(), peer.pid == child.processIdentifier,
                  peer.uid == child.effectiveUserIdentifier else { throw ServiceError.leaseRejected }
            try await checkCurrent(bridgeID: owned.bridgeID)
            // Loaded dynamic code and the kernel birth must still match after
            // the socket await. No packet is forwarded before this ACK.
            guard let reobserved = try dependencies.inspect(child.processIdentifier), reobserved == child else {
                throw ServiceError.leaseRejected
            }
            try dependencies.verifyProvider(reobserved, owned.request)
            guard let current = operation, current.bridgeID == owned.bridgeID,
                  current.state == .gatedChild, current.recovery == owned.recovery else { throw ServiceError.leaseRejected }
            record.stage = .activePeer
            try dependencies.persist(record)
            operation?.recovery = record
            try await owned.relay.enableForwarding(expectedPID: child.processIdentifier,
                                                    expectedUID: child.effectiveUserIdentifier)
            try await checkCurrent(bridgeID: owned.bridgeID)
            operation?.state = .active
        }
        return try await status(LocalTestClientBridgeReference(sessionID: request.sessionID,
                                                               bridgeID: request.bridgeID), client: client)
    }

    func status(_ reference: LocalTestClientBridgeReference, client: DaemonXPCClientIdentity)
        async throws -> LocalTestClientBridgeStatus {
        try reference.validate()
        guard let current = operation else {
            return LocalTestClientBridgeStatus(sessionID: reference.sessionID, bridgeID: reference.bridgeID, state: .stopped)
        }
        guard current.authority.owner == client else { throw ServiceError.leaseRejected }
        if current.request.sessionID != reference.sessionID {
            return LocalTestClientBridgeStatus(sessionID: reference.sessionID, bridgeID: reference.bridgeID, state: .stopped)
        }
        _ = try require(reference.sessionID, bridgeID: reference.bridgeID, client: client)
        let child: LocalTestClientProcessIdentity?
        if let record = current.recovery, let observed = try dependencies.inspect(record.gatedChild.processIdentifier),
           observed.hasSameBirth(as: record.gatedChild) { child = observed } else { child = nil }
        if (current.state == .active || current.state == .gatedChild), child == nil {
            try await stopOwned(reason: "The Test Boot client physically exited.")
            return LocalTestClientBridgeStatus(sessionID: reference.sessionID, bridgeID: reference.bridgeID, state: .stopped)
        }
        return LocalTestClientBridgeStatus(sessionID: current.request.sessionID, bridgeID: current.bridgeID,
            launchNonce: current.nonce, state: current.state, originalGUIIdentity: current.gui,
            supervisorIdentity: current.recovery?.guardian, physicalClientIdentity: child,
            runnerLeaseExpiresAt: current.lastLeaseExpiry, lastError: current.lastError)
    }

    func revoke(_ reference: LocalTestClientBridgeReference, client: DaemonXPCClientIdentity,
                runnerInstanceID: UUID, lifecycleGeneration: UInt64)
        async throws -> LocalTestClientBridgeStatus {
        try reference.validate()
        try requireRunnerInstance(runnerInstanceID)
        if let current = operation {
            guard current.authority.owner == client else { throw ServiceError.leaseRejected }
            if current.request.sessionID == reference.sessionID {
                _ = try require(reference.sessionID, bridgeID: reference.bridgeID, client: client)
            }
        }
        // Record before any await, including when prepare has not entered yet.
        // A stale bridge UUID must not cancel the currently owned session.
        retainCancellation(sessionID: reference.sessionID, client: client,
            runnerInstanceID: runnerInstanceID, lifecycleGeneration: lifecycleGeneration,
            deploymentRun: nil)
        guard let current = operation, current.request.sessionID == reference.sessionID else {
            return LocalTestClientBridgeStatus(sessionID: reference.sessionID, bridgeID: reference.bridgeID, state: .stopped)
        }
        retainCancellation(sessionID: reference.sessionID, client: client,
            runnerInstanceID: current.authority.instanceID,
            lifecycleGeneration: current.authority.lifecycleGeneration,
            deploymentRun: current.request.deploymentRun)
        try await stopOwned(reason: "The operator stopped Test Boot.", expectedBridgeID: current.bridgeID)
        return LocalTestClientBridgeStatus(sessionID: reference.sessionID, bridgeID: reference.bridgeID, state: .stopped)
    }

    /// The runner has already invalidated its lease and entered Stop. Raise the
    /// generation barrier before joining callbacks, then release only older
    /// cancellation records after every owned resource has physically stopped.
    func stopForRunnerLifecycle(reason: String, runnerInstanceID: UUID,
                                invalidatingGeneration: UInt64) async throws {
        try requireRunnerInstance(runnerInstanceID)
        guard invalidatingGeneration < UInt64.max else { throw ServiceError.leaseRejected }
        minimumLifecycleGeneration = max(minimumLifecycleGeneration, invalidatingGeneration + 1)
        try await stopOwned(reason: reason)
        guard operation == nil, teardown == nil else { throw ServiceError.leaseRejected }
        cancelledSessions = cancelledSessions.filter {
            $0.key.runnerInstanceID != runnerInstanceID
                || $0.key.lifecycleGeneration >= minimumLifecycleGeneration
        }
        if let sealedThroughGeneration, sealedThroughGeneration < minimumLifecycleGeneration {
            self.sealedThroughGeneration = nil
        }
    }

    func stopOwned(reason: String, expectedBridgeID: UUID? = nil) async throws {
        // Delayed failure from an older prepare/watchdog/forwarding task cannot
        // tear down a replacement client after the old physical join finished.
        if let expectedBridgeID, operation?.bridgeID != expectedBridgeID { return }
        if let teardown { return try await finishTeardown(id: teardown.id, task: teardown.task) }
        guard let owned = operation else { return }
        operation?.state = .stopping
        operation?.lastError = nil
        watchdog?.cancel() // Do not await the watchdog from its own teardown.
        watchdog = nil
        let id = UUID(), dependencies = dependencies
        let task = Task {
            // Revoke the socket first. Attempt every owned lane even when one
            // fails, retaining the operation and receipt on any uncertainty.
            var failures: [String] = []
            do { try await owned.relay.stop() } catch { failures.append(error.localizedDescription) }
            let nativeStop = Task { try await owned.native.stop() }
            let processStop = Task {
                if let record = owned.recovery { try await dependencies.terminate(record) }
            }
            do { try await processStop.value } catch { failures.append(error.localizedDescription) }
            do { try await nativeStop.value } catch { failures.append(error.localizedDescription) }
            let relayStopped = await owned.relay.isPhysicallyStopped()
            let nativeStopped = await owned.native.isPhysicallyStopped()
            guard failures.isEmpty, relayStopped, nativeStopped else {
                throw ServiceError.invalidConfiguration("\(reason) Cleanup is retained: \(failures.joined(separator: "; "))")
            }
            try dependencies.removeReceipt(owned.bridgeID)
        }
        teardown = (id, task)
        try await finishTeardown(id: id, task: task)
    }

    private func finishTeardown(id: UUID, task: Task<Void, any Error>) async throws {
        do {
            try await task.value
            if teardown?.id == id { teardown = nil; operation = nil }
        } catch {
            if teardown?.id == id {
                teardown = nil; operation?.state = .cleanupFailed
                operation?.lastError = String(decoding: error.localizedDescription.utf8.prefix(500), as: UTF8.self)
            }
            throw error
        }
    }

    private func require(_ sessionID: UUID, bridgeID: UUID?, client: DaemonXPCClientIdentity) throws -> Operation {
        guard let operation, operation.request.sessionID == sessionID, operation.authority.owner == client,
              bridgeID == nil || bridgeID == operation.bridgeID else { throw ServiceError.leaseRejected }
        return operation
    }

    private func requireRunnerInstance(_ instanceID: UUID) throws {
        if let runnerInstanceID {
            guard runnerInstanceID == instanceID else { throw ServiceError.leaseRejected }
        } else {
            runnerInstanceID = instanceID
        }
    }

    private func requirePreparationAdmission(_ request: LocalTestClientBridgePrepareRequest,
                                             authority: LocalTestClientBridgeRunnerAuthority, enforceCapacitySeal: Bool = true) throws {
        try requireRunnerInstance(authority.instanceID)
        let key = CancellationKey(owner: authority.owner, runnerInstanceID: authority.instanceID,
            lifecycleGeneration: authority.lifecycleGeneration, sessionID: request.sessionID)
        guard authority.lifecycleGeneration >= minimumLifecycleGeneration,
              (!enforceCapacitySeal || sealedThroughGeneration == nil), cancelledSessions[key] == nil else {
            throw ServiceError.invalidConfiguration("This Test Boot session was cancelled. Start a new client after cleanup.")
        }
    }

    private func retainCancellation(sessionID: UUID, client: DaemonXPCClientIdentity,
                                    runnerInstanceID: UUID, lifecycleGeneration: UInt64,
                                    deploymentRun: DeploymentRunIdentity?) {
        // The monotonic runner barrier already denies requests from this scope.
        guard lifecycleGeneration >= minimumLifecycleGeneration else { return }
        let key = CancellationKey(owner: client, runnerInstanceID: runnerInstanceID,
            lifecycleGeneration: lifecycleGeneration, sessionID: sessionID)
        guard cancelledSessions[key] == nil else { return }
        guard cancelledSessions.count < Self.maximumRetainedCancellations,
              sealedThroughGeneration == nil else {
            sealedThroughGeneration = max(sealedThroughGeneration ?? lifecycleGeneration, lifecycleGeneration)
            return
        }
        cancelledSessions[key] = CancellationRecord(deploymentRun: deploymentRun)
    }

    private func checkCurrent(bridgeID: UUID) async throws {
        try Task.checkCancellation()
        guard let owned = operation, owned.bridgeID == bridgeID,
              owned.state != .stopping, owned.state != .cleanupFailed, clock.now < owned.hardDeadline else {
            throw CancellationError()
        }
        try requirePreparationAdmission(owned.request, authority: owned.authority, enforceCapacitySeal: false)
        let current = try await owned.validateAuthority()
        try requirePreparationAdmission(owned.request, authority: owned.authority, enforceCapacitySeal: false)
        guard let rechecked = operation, rechecked.bridgeID == bridgeID,
              rechecked.state != .stopping, rechecked.state != .cleanupFailed,
              current.hasSameAuthority(as: owned.authority), current.leaseExpiresAt > Date(),
              let gui = try dependencies.inspect(owned.gui.processIdentifier), gui == owned.gui else {
            throw ServiceError.leaseRejected
        }
        if current.leaseExpiresAt != rechecked.lastLeaseExpiry {
            // Only an observed helper heartbeat renewal extends this independent
            // monotonic lease deadline. Wall-clock rollback alone cannot do so.
            operation?.lastLeaseExpiry = current.leaseExpiresAt
            operation?.leaseDeadline = clock.now.advanced(by: .seconds(max(0,
                min(30, current.leaseTimeToLiveSeconds, current.leaseExpiresAt.timeIntervalSinceNow))))
        }
        guard let observed = operation, clock.now < observed.leaseDeadline,
              clock.now < observed.hardDeadline else { throw ServiceError.leaseRejected }
    }

    private func watchdogCheck(bridgeID: UUID) async -> Bool {
        guard let owned = operation, owned.bridgeID == bridgeID else { return true }
        do {
            try await checkCurrent(bridgeID: bridgeID)
            if owned.state != .active, clock.now >= owned.admissionDeadline { throw CancellationError() }
            if let record = owned.recovery {
                guard let guardian = try dependencies.inspect(record.guardian.processIdentifier), guardian == record.guardian,
                      let child = try dependencies.inspect(record.gatedChild.processIdentifier),
                      child.hasSameBirth(as: record.gatedChild),
                      child.parentProcessIdentifier == guardian.processIdentifier else { throw ServiceError.leaseRejected }
                _ = try dependencies.verifyGuardian(guardian, owned.gui)
                if owned.state == .active {
                    guard await owned.native.isHealthy() else { throw ServiceError.leaseRejected }
                    try dependencies.verifyProvider(child, owned.request)
                    guard let peer = try await owned.relay.peerIdentity(), peer.pid == child.processIdentifier,
                          peer.uid == child.effectiveUserIdentifier else { throw ServiceError.leaseRejected }
                }
            }
            return false
        } catch {
            try? await stopOwned(reason: "Test Boot lost its process, lease or runtime authority.", expectedBridgeID: bridgeID)
            return true
        }
    }

    private func writeToNative(_ frame: Data, bridgeID: UUID) async {
        guard let owned = operation, owned.bridgeID == bridgeID, owned.state == .active else { return }
        do { try await owned.native.write(frame) }
        catch { try? await stopOwned(reason: "Test Boot packet forwarding failed.", expectedBridgeID: bridgeID) }
    }
    private func writeToPeer(_ frame: Data, bridgeID: UUID) async {
        guard let owned = operation, owned.bridgeID == bridgeID, owned.state == .active else { return }
        do { try await owned.relay.send(frame) }
        catch { try? await stopOwned(reason: "Test Boot packet forwarding failed.", expectedBridgeID: bridgeID) }
    }
}

/// Decoder keeps incomplete stream bytes bounded and rejects spoofed source
/// MACs before they reach the physical LAN. No partial/oversize frame is emitted.
struct LocalTestClientEthernetFrameDecoder {
    let maximumFrameBytes: Int
    let sourceMAC: [UInt8]
    private(set) var bytes = Data()
    mutating func append(_ chunk: Data) throws -> [Data] {
        guard chunk.count <= 1_048_576, bytes.count + chunk.count <= 1_048_576 else {
            throw ServiceError.invalidConfiguration("The Test Boot packet buffer exceeded its limit.")
        }
        bytes.append(chunk)
        var frames: [Data] = []
        while bytes.count >= 4 {
            let size = bytes.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
            guard (14...maximumFrameBytes).contains(size) else {
                throw ServiceError.invalidConfiguration("The Test Boot stream frame length is invalid.")
            }
            guard bytes.count >= size + 4 else { break }
            guard frames.count < 64 else {
                throw ServiceError.invalidConfiguration("The Test Boot packet batch exceeded its limit.")
            }
            let frame = Data(bytes.dropFirst(4).prefix(size))
            guard Array(frame[6..<12]) == sourceMAC else {
                throw ServiceError.invalidConfiguration("The Test Boot client attempted to use a different source MAC.")
            }
            frames.append(frame); bytes.removeFirst(size + 4)
        }
        return frames
    }
    static func encode(_ frame: Data, maximumFrameBytes: Int) throws -> Data {
        guard (14...maximumFrameBytes).contains(frame.count) else {
            throw ServiceError.invalidConfiguration("The native Test Boot frame length is invalid.")
        }
        var size = UInt32(frame.count).bigEndian
        var data = withUnsafeBytes(of: &size) { Data($0) }
        data.append(frame); return data
    }
}
