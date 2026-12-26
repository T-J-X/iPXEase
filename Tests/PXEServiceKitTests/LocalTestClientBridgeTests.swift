import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Local Test Boot authenticated bridge")
struct LocalTestClientBridgeTests {
    @Test("frame decoding is bounded, incremental and source-MAC bound")
    func frameDecoding() throws {
        let mac: [UInt8] = [2, 3, 4, 5, 6, 7]
        var frame = Data(repeating: 0, count: 100)
        frame.replaceSubrange(6..<12, with: mac)
        let encoded = try LocalTestClientEthernetFrameDecoder.encode(frame, maximumFrameBytes: 1_514)
        var decoder = LocalTestClientEthernetFrameDecoder(maximumFrameBytes: 1_514, sourceMAC: mac)
        #expect(try decoder.append(Data(encoded.prefix(3))).isEmpty)
        #expect(try decoder.append(Data(encoded.dropFirst(3))) == [frame])
        var spoofed = frame; spoofed[6] = 4
        #expect(throws: (any Error).self) {
            _ = try decoder.append(LocalTestClientEthernetFrameDecoder.encode(spoofed, maximumFrameBytes: 1_514))
        }
        var oversized = LocalTestClientEthernetFrameDecoder(maximumFrameBytes: 1_514, sourceMAC: mac)
        #expect(throws: (any Error).self) { _ = try oversized.append(Data([0, 1, 0, 0])) }
    }

    @Test("invalid or incomplete authority cannot become a bridge request")
    func requestValidation() throws {
        let fixture = BridgeFixture()
        try fixture.request.validate()
        let incomplete = LocalTestClientBridgePrepareRequest(sessionID: UUID(),
            deploymentRun: DeploymentRunIdentity(serviceInstanceID: UUID()), network: fixture.network,
            firmware: .uefiX64, maximumRuntimeSeconds: 30, providerID: String(repeating: "a", count: 64),
            expectedQEMUExecutablePath: "/opt/reviewed/qemu", expectedQEMUCodeDirectoryHashHex: String(repeating: "b", count: 40),
            expectedQEMUArchitecture: "arm64")
        #expect(throws: (any Error).self) { try incomplete.validate() }
        let noncanonical = LocalTestClientNetworkBinding(interfaceName: "en0", address: "192.0.2.2",
            network: "192.0.2.0", netmask: "255.255.255.0", prefixLength: 25, httpPort: 8_080)
        #expect(throws: (any Error).self) { try noncanonical.validate() }
        #expect(LocalTestBridgeValidation.comparisonPath("/tmp/../qemu") == false)
    }

    @Test("durable gate ACK precedes loaded-provider peer and forwarding admission")
    func registrationOrder() async throws {
        let fixture = BridgeFixture()
        // makeBridge(state:) keeps every native/socket operation inert.
        let owned = fixture.bridge
        let grant = try await fixture.prepare(owned)
        #expect(fixture.state.snapshot().forwarded == false)
        #expect(fixture.state.snapshot().preparedReceipt)
        let early = fixture.registration(grant, stage: .activePeer)
        await #expect(throws: (any Error).self) { _ = try await owned.register(early, client: fixture.client) }
        let gated = try await owned.register(fixture.registration(grant, stage: .gatedChild), client: fixture.client)
        #expect(gated.state == .gatedChild)
        #expect(fixture.state.snapshot().persisted?.stage == .gatedChild)
        #expect(fixture.state.snapshot().forwarded == false)
        await #expect(throws: (any Error).self) {
            _ = try await owned.register(fixture.registration(grant, stage: .gatedChild), client: fixture.client)
        }
        fixture.state.becomeQEMU()
        let active = try await owned.register(fixture.registration(grant, stage: .activePeer), client: fixture.client)
        #expect(active.state == .active)
        #expect(active.physicalClientIdentity?.executablePath == fixture.request.expectedQEMUExecutablePath)
        #expect(fixture.state.snapshot().persisted?.stage == .activePeer)
        #expect(fixture.state.snapshot().forwarded)
        let stale = try await owned.revoke(.init(sessionID: UUID()), client: fixture.client, runnerInstanceID: fixture.state.authority().instanceID, lifecycleGeneration: fixture.state.authority().lifecycleGeneration)
        #expect(stale.state == .stopped)
        #expect(fixture.state.snapshot().forwarded)
        _ = try await owned.revoke(.init(sessionID: grant.sessionID, bridgeID: grant.bridgeID), client: fixture.client, runnerInstanceID: fixture.state.authority().instanceID, lifecycleGeneration: fixture.state.authority().lifecycleGeneration)
        #expect(fixture.state.snapshot().removed)
        #expect(fixture.state.snapshot().terminated)
    }

    @Test("foreign connection, nonce replay, PID reuse and wrong loaded code are denied")
    func exactIdentityAdmission() async throws {
        let fixture = BridgeFixture(), bridge = fixture.bridge
        let grant = try await fixture.prepare(bridge)
        let foreign = DaemonXPCClientIdentity(processIdentifier: fixture.client.processIdentifier,
            effectiveUserIdentifier: fixture.client.effectiveUserIdentifier)
        await #expect(throws: (any Error).self) {
            _ = try await bridge.register(fixture.registration(grant, stage: .gatedChild), client: foreign)
        }
        let replay = LocalTestClientBridgeRegisterRequest(sessionID: grant.sessionID, bridgeID: grant.bridgeID,
            launchNonce: UUID(), stage: .gatedChild, guardianPID: 201, qemuPID: 202)
        await #expect(throws: (any Error).self) { _ = try await bridge.register(replay, client: fixture.client) }
        _ = try await bridge.register(fixture.registration(grant, stage: .gatedChild), client: fixture.client)
        fixture.state.becomeQEMU(reusedBirth: true)
        await #expect(throws: (any Error).self) {
            _ = try await bridge.register(fixture.registration(grant, stage: .activePeer), client: fixture.client)
        }
        #expect(!fixture.state.snapshot().forwarded)
        fixture.state.becomeQEMU(reusedBirth: false)
        fixture.state.setProviderFailure(true)
        await #expect(throws: (any Error).self) {
            _ = try await bridge.register(fixture.registration(grant, stage: .activePeer), client: fixture.client)
        }
        #expect(!fixture.state.snapshot().forwarded)
        try await bridge.stopOwned(reason: "inert test cleanup")
    }

    @Test("heartbeat expiry extension preserves semantic authority and is reported live")
    func leaseRenewal() async throws {
        let fixture = BridgeFixture(), bridge = fixture.bridge
        let grant = try await fixture.prepare(bridge)
        let initialDeadline = grant.expiresAt
        let renewal = Date().addingTimeInterval(90)
        fixture.state.renewLease(to: renewal)
        _ = try await bridge.register(fixture.registration(grant, stage: .gatedChild), client: fixture.client)
        let status = try await bridge.status(.init(sessionID: grant.sessionID), client: fixture.client)
        #expect(status.runnerLeaseExpiresAt == renewal)
        #expect(grant.expiresAt == initialDeadline)
        try await bridge.stopOwned(reason: "inert test cleanup")
    }

    @Test("failed physical cleanup retains launch admission until the same resources stop")
    func failedCleanupRetainsOwnership() async throws {
        let fixture = BridgeFixture(), bridge = fixture.bridge
        let grant = try await fixture.prepare(bridge)
        fixture.state.setStopFailure(true)
        await #expect(throws: (any Error).self) { try await bridge.stopOwned(reason: "injected failure") }
        let retained = try await bridge.status(.init(sessionID: grant.sessionID), client: fixture.client)
        #expect(retained.state == .cleanupFailed)
        await #expect(throws: (any Error).self) { _ = try await fixture.prepare(bridge) }
        fixture.state.setStopFailure(false)
        try await bridge.stopOwned(reason: "retry")
        let stopped = try await bridge.status(.init(sessionID: grant.sessionID), client: fixture.client)
        #expect(stopped.state == .stopped)
    }

    @Test("Stop cancels a pending native start and never permits a late grant")
    func stopDuringPrepare() async throws {
        let fixture = BridgeFixture(), bridge = fixture.bridge
        fixture.state.pauseNativeStart()
        let launch = Task { try await fixture.prepare(bridge) }
        defer { launch.cancel(); fixture.state.cancelPendingStart() }
        var entered = false
        for _ in 0..<100 {
            if fixture.state.hasPendingStart() { entered = true; break }
            try await Task.sleep(for: .milliseconds(10))
        }
        guard entered else { Issue.record("The inert native start did not enter within one second."); return }
        try await bridge.stopOwned(reason: "cancel pending start")
        await #expect(throws: (any Error).self) { _ = try await launch.value }
        #expect(fixture.state.snapshot().nativeStopped)
        let stopped = try await bridge.status(.init(sessionID: fixture.request.sessionID), client: fixture.client)
        #expect(stopped.state == .stopped)
    }

    @Test("client cleanup and whole-server Stop have independent permits under saturation")
    func cleanupPermits() throws {
        let admission = XPCWorkAdmissionController(limits: .init(globalTotal: 1, globalGeneral: 1,
            perConnectionTotal: 1, perConnectionGeneral: 1))
        let connection = UUID()
        let ordinary = try #require(admission.acquire(connectionID: connection, workClass: .regular))
        defer { ordinary.release() }
        #expect(admission.acquire(connectionID: connection, workClass: .control) == nil)
        let clientCleanup = try #require(admission.acquire(connectionID: connection, workClass: .clientCleanup))
        defer { clientCleanup.release() }
        #expect(admission.acquire(connectionID: UUID(), workClass: .clientCleanup) == nil)
        let shutdown = try #require(admission.acquire(connectionID: connection, workClass: .shutdown))
        defer { shutdown.release() }
        #expect(admission.acquire(connectionID: UUID(), workClass: .shutdown) == nil)
        #expect(admission.snapshot().general == 1)
    }
}

private struct BridgeFixture {
    let state = InertBridgeState()
    var client: DaemonXPCClientIdentity { state.client }
    var network: LocalTestClientNetworkBinding { state.network }
    var request: LocalTestClientBridgePrepareRequest { state.request }
    var bridge: PrivilegedLocalTestClientBridge { Self.makeBridge(state: state) }

    func prepare(_ bridge: PrivilegedLocalTestClientBridge) async throws -> LocalTestClientBridgeGrant {
        try await bridge.prepare(request, authority: state.authority()) { state.authority() }
    }
    func registration(_ grant: LocalTestClientBridgeGrant, stage: LocalTestClientBridgeRegistrationStage)
        -> LocalTestClientBridgeRegisterRequest {
        .init(sessionID: grant.sessionID, bridgeID: grant.bridgeID, launchNonce: grant.launchNonce,
              stage: stage, guardianPID: 201, qemuPID: 202)
    }

    static func makeBridge(state: InertBridgeState = InertBridgeState()) -> PrivilegedLocalTestClientBridge {
        PrivilegedLocalTestClientBridge(dependencies: .init(
            makeNative: { InertBridgeNative(state: state) }, makeRelay: { InertBridgeRelay(state: state) },
            interfaces: { ["en0"] }, inspect: { state.inspect($0) },
            verifyGuardian: { identity, _ in
                guard identity.executablePath == "/Applications/IPXease.app/Contents/MacOS/IPXeaseLocalTestSupervisor" else { throw ServiceError.leaseRejected }
                return String(repeating: "a", count: 40)
            }, verifyProvider: { identity, request in
                guard identity.executablePath == request.expectedQEMUExecutablePath,
                      !state.snapshot().providerFailure else { throw ServiceError.leaseRejected }
            }, persistPrepared: { _ in state.persistPrepared() }, persist: { state.persist($0) }, removeReceipt: { _ in state.remove() },
            terminate: { _ in state.terminate() }))
    }
}

private final class InertBridgeState: @unchecked Sendable {
    struct Snapshot {
        var forwarded = false
        var preparedReceipt = false
        var persisted: LocalTestClientBridgeRecoveryRecord?
        var removed = false
        var terminated = false
        var providerFailure = false
        var stopFailure = false
        var nativeStopped = true
        var relayStopped = true
    }
    let client = DaemonXPCClientIdentity(processIdentifier: 200, effectiveUserIdentifier: 501)
    let network = LocalTestClientNetworkBinding(interfaceName: "en0", address: "192.0.2.2",
        network: "192.0.2.0", netmask: "255.255.255.0", prefixLength: 24, httpPort: 8_080)
    private let lock = NSLock()
    private var values = Snapshot()
    private var leaseExpiry = Date().addingTimeInterval(60)
    private let leaseID = UUID(), instanceID = UUID(), sessionID = UUID(), publicationID = UUID()
    private var qemu = false, reused = false
    private var pauseStart = false
    private var pendingStart: CheckedContinuation<LocalTestClientNativeInterfaceParameters, any Error>?
    var request: LocalTestClientBridgePrepareRequest {
        .init(sessionID: sessionID, deploymentRun: DeploymentRunIdentity(serviceInstanceID: instanceID,
            publicationGenerationID: publicationID, catalogRevision: 1), network: network, firmware: .uefiX64,
            maximumRuntimeSeconds: 30, providerID: String(repeating: "a", count: 64),
            expectedQEMUExecutablePath: "/opt/reviewed/qemu", expectedQEMUCodeDirectoryHashHex: String(repeating: "b", count: 40),
            expectedQEMUArchitecture: "arm64")
    }
    func authority() -> LocalTestClientBridgeRunnerAuthority {
        lock.withLock { .init(owner: client, groupIdentifier: 20, instanceID: instanceID, leaseID: leaseID,
            leaseExpiresAt: leaseExpiry, leaseTimeToLiveSeconds: 30, lifecycleGeneration: 1, network: network) }
    }
    func inspect(_ pid: Int32) -> LocalTestClientProcessIdentity? {
        lock.withLock {
            if values.terminated, pid != 200 { return nil }
            let path: String, parent: Int32
            switch pid {
            case 200: path = "/Applications/IPXease.app/Contents/MacOS/IPXease"; parent = 1
            case 201: path = "/Applications/IPXease.app/Contents/MacOS/IPXeaseLocalTestSupervisor"; parent = 200
            case 202: path = qemu ? "/opt/reviewed/qemu" : "/Applications/IPXease.app/Contents/MacOS/IPXeaseLocalTestSupervisor"; parent = 201
            default: return nil
            }
            return .init(processIdentifier: pid, parentProcessIdentifier: parent, effectiveUserIdentifier: 501,
                startTimeSeconds: 100, startTimeMicroseconds: pid == 202 && reused ? 11 : 10, executablePath: path)
        }
    }
    func snapshot() -> Snapshot { lock.withLock { values } }
    func persistPrepared() { lock.withLock { values.preparedReceipt = true } }
    func persist(_ record: LocalTestClientBridgeRecoveryRecord) { lock.withLock { values.persisted = record } }
    func remove() { lock.withLock { values.removed = true } }
    func terminate() { lock.withLock { values.terminated = true } }
    func becomeQEMU(reusedBirth: Bool = false) { lock.withLock { qemu = true; reused = reusedBirth } }
    func setProviderFailure(_ flag: Bool) { lock.withLock { values.providerFailure = flag } }
    func setStopFailure(_ flag: Bool) { lock.withLock { values.stopFailure = flag } }
    func renewLease(to date: Date) { lock.withLock { leaseExpiry = date } }
    func pauseNativeStart() { lock.withLock { pauseStart = true } }
    func hasPendingStart() -> Bool { lock.withLock { pendingStart != nil } }
    func cancelPendingStart() {
        let continuation = lock.withLock { let continuation = pendingStart; pendingStart = nil; return continuation }
        continuation?.resume(throwing: CancellationError())
    }
    func nativeStart() async throws -> LocalTestClientNativeInterfaceParameters {
        try Task.checkCancellation()
        return try await withCheckedThrowingContinuation { continuation in
            let paused = lock.withLock {
                values.nativeStopped = false
                if pauseStart { pendingStart = continuation; return true }
                return false
            }
            if !paused { continuation.resume(returning: .init(canonicalMAC: "02:03:04:05:06:07", maximumFrameBytes: 1514)) }
        }
    }
    func nativeStop() throws {
        try lock.withLock { if values.stopFailure { throw ServiceError.leaseRejected }; values.nativeStopped = true }
        cancelPendingStart()
    }
    func relayStart() { lock.withLock { values.relayStopped = false } }
    func relayStop() { lock.withLock { values.forwarded = false; values.relayStopped = true } }
    func forward() { lock.withLock { values.forwarded = true } }
}

private final class InertBridgeNative: LocalTestClientNativeInterfaceDriving, Sendable {
    let state: InertBridgeState
    init(state: InertBridgeState) { self.state = state }
    func start(interfaceName: String) async throws -> LocalTestClientNativeInterfaceParameters {
        try await state.nativeStart()
    }
    func installFrameReceiver(_ receive: @escaping @Sendable (Data) async -> Void) async throws {}
    func write(_ frame: Data) async throws {}
    func stop() async throws { try state.nativeStop() }
    func isPhysicallyStopped() async -> Bool { state.snapshot().nativeStopped }
    func isHealthy() async -> Bool { !state.snapshot().nativeStopped }
}
private final class InertBridgeRelay: LocalTestClientEthernetRelaying, Sendable {
    let state: InertBridgeState
    init(state: InertBridgeState) { self.state = state }
    func open(bridgeID: UUID, userID: UInt32, groupID: UInt32, mac: String, maximumFrameBytes: Int,
              receive: @escaping @Sendable (Data) async -> Void) async throws -> String {
        state.relayStart(); return "/private/tmp/IPXease-LocalTestBridge-\(bridgeID.uuidString)/ethernet.sock"
    }
    func endpointReceipt() async throws -> LocalTestClientBridgeEndpointReceipt {
        .init(directoryDevice: 1, directoryInode: 2, socketDevice: 1, socketInode: 3)
    }
    func peerIdentity() async throws -> (pid: Int32, uid: UInt32)? { (202, 501) }
    func enableForwarding(expectedPID: Int32, expectedUID: UInt32) async throws { state.forward() }
    func send(_ frame: Data) async throws {}
    func stop() async throws { state.relayStop() }
    func isPhysicallyStopped() async -> Bool { state.snapshot().relayStopped }
}
