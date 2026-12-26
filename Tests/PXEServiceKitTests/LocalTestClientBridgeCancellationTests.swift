import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Local Test Boot cancellation fence")
struct LocalTestClientBridgeCancellationTests {
    @Test("revoke before prepare blocks that exact owner session without creating resources")
    func revokeBeforePrepare() async throws {
        let fixture = CancellationFixture()
        let bridge = fixture.makeBridge()
        let request = fixture.request()
        _ = try await bridge.revoke(.init(sessionID: request.sessionID), client: fixture.owner,
            runnerInstanceID: fixture.instanceID, lifecycleGeneration: 1)
        await #expect(throws: (any Error).self) {
            _ = try await bridge.prepare(request, authority: fixture.authority()) { fixture.authority() }
        }
        #expect(fixture.snapshot().nativeStarts == 0)
        #expect(fixture.snapshot().relayStarts == 0)

        // A session UUID is scoped to an exact authenticated connection. A
        // different connection cannot cancel the current owner's next session.
        let next = fixture.request()
        let foreign = DaemonXPCClientIdentity(processIdentifier: fixture.owner.processIdentifier,
            effectiveUserIdentifier: fixture.owner.effectiveUserIdentifier)
        _ = try await bridge.revoke(.init(sessionID: next.sessionID), client: foreign,
            runnerInstanceID: fixture.instanceID, lifecycleGeneration: 1)
        _ = try await bridge.prepare(next, authority: fixture.authority()) { fixture.authority() }
        #expect(fixture.snapshot().nativeStarts == 1)
        try await bridge.stopOwned(reason: "inert cleanup")
    }

    @Test("revoke while authority is suspended prevents a late prepare grant")
    func revokeDuringPendingAdmission() async throws {
        let fixture = CancellationFixture()
        let bridge = fixture.makeBridge()
        let gate = CancellationAuthorityGate()
        let request = fixture.request()
        let authority = fixture.authority()
        let completed = CancellationCompletion()
        let launch = Task {
            defer { completed.finish() }
            return try await bridge.prepare(request, authority: authority) {
                await gate.wait()
                return fixture.authority()
            }
        }
        defer { launch.cancel(); gate.release() }
        let entered = await waitUntil { gate.hasEntered }
        guard entered else {
            Issue.record("The inert authority lookup did not enter within two seconds.")
            gate.release(); launch.cancel()
            _ = try? await launch.value
            return
        }
        _ = try await bridge.revoke(.init(sessionID: request.sessionID), client: fixture.owner,
            runnerInstanceID: fixture.instanceID, lifecycleGeneration: 1)
        gate.release()
        let finished = await waitUntil { completed.isFinished }
        guard finished else {
            Issue.record("The cancelled admission did not return within two seconds.")
            launch.cancel(); gate.release()
            _ = try? await launch.value
            return
        }
        await #expect(throws: (any Error).self) { _ = try await launch.value }
        #expect(fixture.snapshot().nativeStarts == 0)
        #expect(fixture.snapshot().relayStarts == 0)
    }

    @Test("bounded cancellation storage seals admission instead of evicting older sessions")
    func boundedStorageAndJoinedLifecycleReset() async throws {
        let fixture = CancellationFixture()
        let bridge = fixture.makeBridge()
        let oldest = fixture.request()
        _ = try await bridge.revoke(.init(sessionID: oldest.sessionID), client: fixture.owner,
            runnerInstanceID: fixture.instanceID, lifecycleGeneration: 1)
        for _ in 0..<256 {
            _ = try await bridge.revoke(.init(sessionID: UUID()), client: fixture.owner,
                runnerInstanceID: fixture.instanceID, lifecycleGeneration: 1)
        }
        await #expect(throws: (any Error).self) {
            _ = try await bridge.prepare(oldest, authority: fixture.authority()) { fixture.authority() }
        }
        await #expect(throws: (any Error).self) {
            _ = try await bridge.prepare(fixture.request(), authority: fixture.authority()) { fixture.authority() }
        }
        #expect(fixture.snapshot().nativeStarts == 0)
        let oldAuthority = fixture.authority()
        try await bridge.stopForRunnerLifecycle(reason: "joined inert whole runner Stop",
            runnerInstanceID: fixture.instanceID, invalidatingGeneration: 2)
        fixture.setGeneration(3)
        // Clearing older records never makes an old captured lifetime valid.
        await #expect(throws: (any Error).self) {
            _ = try await bridge.prepare(oldest, authority: oldAuthority) { oldAuthority }
        }
        _ = try await bridge.prepare(fixture.request(), authority: fixture.authority()) { fixture.authority() }
        #expect(fixture.snapshot().nativeStarts == 1)
        try await bridge.stopOwned(reason: "inert cleanup")
    }

    @Test("a stale bridge cleanup result cannot stop a replacement client")
    func staleCleanupDoesNotStopReplacement() async throws {
        let fixture = CancellationFixture()
        let bridge = fixture.makeBridge()
        let oldRequest = fixture.request()
        let oldGrant = try await bridge.prepare(oldRequest, authority: fixture.authority()) { fixture.authority() }
        _ = try await bridge.revoke(.init(sessionID: oldRequest.sessionID, bridgeID: oldGrant.bridgeID),
            client: fixture.owner, runnerInstanceID: fixture.instanceID, lifecycleGeneration: 1)
        let newRequest = fixture.request()
        let newGrant = try await bridge.prepare(newRequest, authority: fixture.authority()) { fixture.authority() }
        try await bridge.stopOwned(reason: "delayed old prepare failure", expectedBridgeID: oldGrant.bridgeID)
        _ = try await bridge.revoke(.init(sessionID: oldRequest.sessionID), client: fixture.owner,
            runnerInstanceID: fixture.instanceID, lifecycleGeneration: 1)
        let status = try await bridge.status(.init(sessionID: newRequest.sessionID, bridgeID: newGrant.bridgeID),
            client: fixture.owner)
        #expect(status.state == .awaitingClient)
        #expect(fixture.snapshot().nativeStops == 1)
        #expect(fixture.snapshot().relayStops == 1)
        try await bridge.stopOwned(reason: "inert cleanup")
    }

    @Test("failed physical Stop retains the generation fence and owned resources until retry")
    func failedStopKeepsGenerationFence() async throws {
        let fixture = CancellationFixture()
        let bridge = fixture.makeBridge()
        let oldRequest = fixture.request()
        _ = try await bridge.prepare(oldRequest, authority: fixture.authority()) { fixture.authority() }
        let oldAuthority = fixture.authority()
        fixture.setStopFailure(true)
        await #expect(throws: (any Error).self) {
            try await bridge.stopForRunnerLifecycle(reason: "injected physical cleanup failure",
                runnerInstanceID: fixture.instanceID, invalidatingGeneration: 2)
        }
        fixture.setGeneration(3)
        await #expect(throws: (any Error).self) {
            _ = try await bridge.prepare(fixture.request(), authority: fixture.authority()) { fixture.authority() }
        }
        #expect(fixture.snapshot().nativeStarts == 1)
        fixture.setStopFailure(false)
        try await bridge.stopForRunnerLifecycle(reason: "joined retry", runnerInstanceID: fixture.instanceID,
            invalidatingGeneration: 2)
        await #expect(throws: (any Error).self) {
            _ = try await bridge.prepare(oldRequest, authority: oldAuthority) { oldAuthority }
        }
        _ = try await bridge.prepare(fixture.request(), authority: fixture.authority()) { fixture.authority() }
        #expect(fixture.snapshot().nativeStarts == 2)
        try await bridge.stopOwned(reason: "inert cleanup")
    }

    private func waitUntil(_ predicate: @escaping @Sendable () -> Bool) async -> Bool {
        for _ in 0..<200 {
            if predicate() { return true }
            if Task.isCancelled { return false }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return predicate()
    }
}

private final class CancellationAuthorityGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?
    private var entered = false
    private var released = false
    var hasEntered: Bool { lock.withLock { entered } }
    func wait() async {
        await withCheckedContinuation { next in
            let resume = lock.withLock {
                entered = true
                if released { return true }
                continuation = next
                return false
            }
            if resume { next.resume() }
        }
    }
    func release() {
        let next = lock.withLock {
            released = true
            let next = continuation
            continuation = nil
            return next
        }
        next?.resume()
    }
}

private final class CancellationCompletion: @unchecked Sendable {
    private let lock = NSLock()
    private var finished = false
    var isFinished: Bool { lock.withLock { finished } }
    func finish() { lock.withLock { finished = true } }
}

private final class CancellationFixture: @unchecked Sendable {
    struct Snapshot {
        var nativeStarts = 0
        var relayStarts = 0
        var nativeStops = 0
        var relayStops = 0
        var stopFailure = false
    }
    let owner = DaemonXPCClientIdentity(processIdentifier: 200, effectiveUserIdentifier: 501)
    let instanceID = UUID()
    private let leaseID = UUID(), publicationID = UUID()
    private let lock = NSLock()
    private var generation: UInt64 = 1
    private var values = Snapshot()
    let network = LocalTestClientNetworkBinding(interfaceName: "en0", address: "192.0.2.2",
        network: "192.0.2.0", netmask: "255.255.255.0", prefixLength: 24, httpPort: 8_080)

    func request() -> LocalTestClientBridgePrepareRequest {
        .init(sessionID: UUID(), deploymentRun: DeploymentRunIdentity(serviceInstanceID: instanceID,
            publicationGenerationID: publicationID, catalogRevision: 1), network: network, firmware: .uefiX64,
            maximumRuntimeSeconds: 30, providerID: String(repeating: "a", count: 64),
            expectedQEMUExecutablePath: "/opt/reviewed/qemu", expectedQEMUCodeDirectoryHashHex: String(repeating: "b", count: 40),
            expectedQEMUArchitecture: "arm64")
    }
    func authority() -> LocalTestClientBridgeRunnerAuthority {
        lock.withLock { .init(owner: owner, groupIdentifier: 20, instanceID: instanceID, leaseID: leaseID,
            leaseExpiresAt: Date().addingTimeInterval(60), leaseTimeToLiveSeconds: 30,
            lifecycleGeneration: generation, network: network) }
    }
    func snapshot() -> Snapshot { lock.withLock { values } }
    func setGeneration(_ next: UInt64) { lock.withLock { generation = next } }
    func setStopFailure(_ failure: Bool) { lock.withLock { values.stopFailure = failure } }
    func nativeStarted() { lock.withLock { values.nativeStarts += 1 } }
    func relayStarted() { lock.withLock { values.relayStarts += 1 } }
    func nativeStopped() throws {
        try lock.withLock {
            if values.stopFailure { throw ServiceError.leaseRejected }
            values.nativeStops += 1
        }
    }
    func relayStopped() { lock.withLock { values.relayStops += 1 } }
    func makeBridge() -> PrivilegedLocalTestClientBridge {
        PrivilegedLocalTestClientBridge(dependencies: .init(
            makeNative: { CancellationNative(fixture: self) },
            makeRelay: { CancellationRelay(fixture: self) }, interfaces: { ["en0"] },
            inspect: { [owner] pid in
                guard pid == owner.processIdentifier else { return nil }
                return .init(processIdentifier: pid, parentProcessIdentifier: 1,
                    effectiveUserIdentifier: owner.effectiveUserIdentifier,
                    startTimeSeconds: 100, startTimeMicroseconds: 10,
                    executablePath: "/Applications/IPXease.app/Contents/MacOS/IPXease")
            }, verifyGuardian: { _, _ in throw ServiceError.leaseRejected },
            verifyProvider: { _, _ in throw ServiceError.leaseRejected },
            persistPrepared: { _ in }, persist: { _ in }, removeReceipt: { _ in }, terminate: { _ in }))
    }
}

private actor CancellationNative: LocalTestClientNativeInterfaceDriving {
    let fixture: CancellationFixture
    private var stopped = true
    init(fixture: CancellationFixture) { self.fixture = fixture }
    func start(interfaceName: String) async throws -> LocalTestClientNativeInterfaceParameters {
        stopped = false; fixture.nativeStarted()
        return .init(canonicalMAC: "02:03:04:05:06:07", maximumFrameBytes: 1_514)
    }
    func installFrameReceiver(_ receive: @escaping @Sendable (Data) async -> Void) async throws {}
    func write(_ frame: Data) async throws {}
    func stop() async throws { try fixture.nativeStopped(); stopped = true }
    func isPhysicallyStopped() async -> Bool { stopped }
    func isHealthy() async -> Bool { !stopped }
}

private actor CancellationRelay: LocalTestClientEthernetRelaying {
    let fixture: CancellationFixture
    private var stopped = true
    private var bridgeID = UUID()
    init(fixture: CancellationFixture) { self.fixture = fixture }
    func open(bridgeID: UUID, userID: UInt32, groupID: UInt32, mac: String, maximumFrameBytes: Int,
              receive: @escaping @Sendable (Data) async -> Void) async throws -> String {
        self.bridgeID = bridgeID; stopped = false; fixture.relayStarted()
        return "/private/tmp/IPXease-LocalTestBridge-\(bridgeID.uuidString)/ethernet.sock"
    }
    func endpointReceipt() async throws -> LocalTestClientBridgeEndpointReceipt {
        .init(directoryDevice: 1, directoryInode: 2, socketDevice: 1, socketInode: 3)
    }
    func peerIdentity() async throws -> (pid: Int32, uid: UInt32)? { nil }
    func enableForwarding(expectedPID: Int32, expectedUID: UInt32) async throws { throw ServiceError.leaseRejected }
    func send(_ frame: Data) async throws {}
    func stop() async throws { fixture.relayStopped(); stopped = true }
    func isPhysicallyStopped() async -> Bool { stopped }
}
