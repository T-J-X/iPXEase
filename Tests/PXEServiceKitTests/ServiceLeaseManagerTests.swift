import Foundation
import Testing
@testable import PXEServiceKit

@Test("lease heartbeat extends only a matching live lease")
func leaseHeartbeat() throws {
    let start = Date(timeIntervalSince1970: 1_000)
    var machine = ServiceLeaseStateMachine(timeToLive: 30)
    let lease = machine.acquire(ownerPID: 42, now: start)
    let extended = try machine.heartbeat(leaseID: lease.id, ownerPID: 42, now: start.addingTimeInterval(10))
    #expect(extended.expiresAt == start.addingTimeInterval(40))
    #expect(machine.isExpired(at: start.addingTimeInterval(41)))
    #expect(throws: ServiceError.self) {
        try machine.heartbeat(leaseID: UUID(), ownerPID: 42, now: start)
    }
}

@Test("expired leases are rejected for heartbeat and reclaim")
func expiredLeaseTransitions() throws {
    let start = Date(timeIntervalSince1970: 1_000)
    var machine = ServiceLeaseStateMachine(timeToLive: 30)
    let lease = machine.acquire(ownerPID: 42, now: start)

    #expect(machine.isExpired(at: start.addingTimeInterval(29)) == false)
    #expect(throws: ServiceError.self) {
        try machine.heartbeat(leaseID: lease.id, ownerPID: 42, now: start.addingTimeInterval(30))
    }

    #expect(throws: ServiceError.self) {
        try machine.reclaim(leaseID: lease.id, ownerPID: 99, now: start.addingTimeInterval(30))
    }
}

@Test("runner renewal survives a forward jump and expires exactly on the elapsed deadline after rollback")
func runnerElapsedLease() throws {
    let start = Date(timeIntervalSince1970: 10_000)
    let tick = ContinuousClock.now
    let forward = start.addingTimeInterval(3_600)
    let backward = start.addingTimeInterval(-3_600)
    var machine = ServiceLeaseStateMachine(timeToLive: 30)
    let lease = machine.acquire(ownerPID: 42, now: start, elapsedNow: tick)
    #expect(!machine.isExpired(at: forward, elapsedNow: tick.advanced(by: .seconds(10))))
    #expect(machine.current == lease)
    let renewed = try machine.heartbeat(
        leaseID: lease.id, ownerPID: 42, now: forward, elapsedNow: tick.advanced(by: .seconds(10))
    )
    #expect(renewed.id == lease.id)
    #expect(renewed.ownerPID == 42)
    #expect(renewed.expiresAt == forward.addingTimeInterval(30))
    let deadline = tick.advanced(by: .seconds(40))
    #expect(!machine.isExpired(at: backward, elapsedNow: deadline.advanced(by: .nanoseconds(-1))))
    #expect(machine.current == renewed)
    #expect(machine.isExpired(at: backward, elapsedNow: deadline))
    #expect(throws: ServiceError.leaseRejected) {
        try machine.heartbeat(leaseID: lease.id, ownerPID: 42, now: backward, elapsedNow: deadline)
    }
    #expect(machine.current == renewed)
}

@Test("bridge admission requires the original wall expiry and the live elapsed lease")
func runnerBridgeExpiry() throws {
    let start = Date(timeIntervalSince1970: 10_000)
    let tick = ContinuousClock.now
    let forward = start.addingTimeInterval(3_600)
    let backward = start.addingTimeInterval(-3_600)
    var machine = ServiceLeaseStateMachine(timeToLive: 30)
    let lease = machine.acquire(ownerPID: 42, now: start, elapsedNow: tick)
    let later = tick.advanced(by: .seconds(10))
    #expect(machine.currentForBridge(at: start, elapsedNow: later) == lease)
    #expect(machine.currentForBridge(at: lease.expiresAt, elapsedNow: later) == nil)
    #expect(machine.currentForBridge(at: forward, elapsedNow: later) == nil)
    let renewed = try machine.heartbeat(leaseID: lease.id, ownerPID: 42, now: forward, elapsedNow: later)
    #expect(machine.currentForBridge(at: forward, elapsedNow: later) == renewed)
    #expect(machine.currentForBridge(at: backward, elapsedNow: later) == renewed)
    let deadline = later.advanced(by: .seconds(30))
    #expect(machine.currentForBridge(at: backward, elapsedNow: deadline) == nil)
    machine.clear()
    #expect(machine.currentForBridge(at: backward, elapsedNow: later) == nil)
}

@Test("runner elapsed leases preserve owner identity and cannot fall back to wall time")
func runnerLeaseIdentity() throws {
    let now = Date(timeIntervalSince1970: 10_000)
    let tick = ContinuousClock.now
    var machine = ServiceLeaseStateMachine(timeToLive: 5)
    let lease = machine.acquire(ownerPID: 42, now: now, elapsedNow: tick)
    let later = tick.advanced(by: .seconds(4))
    #expect(throws: ServiceError.leaseRejected) {
        try machine.heartbeat(leaseID: lease.id, ownerPID: 99, now: now, elapsedNow: later)
    }
    #expect(throws: ServiceError.leaseRejected) {
        try machine.heartbeat(leaseID: UUID(), ownerPID: 42, now: now, elapsedNow: later)
    }
    #expect(throws: ServiceError.leaseRejected) {
        try machine.heartbeat(leaseID: lease.id, ownerPID: 42, now: now)
    }
    #expect(throws: ServiceError.leaseRejected) {
        try machine.reclaim(leaseID: lease.id, ownerPID: 99, now: now)
    }
    #expect(machine.current == lease)
    #expect(machine.isExpired(at: now, elapsedNow: tick.advanced(by: .seconds(5))))
    let rejected = machine.release(leaseID: UUID())
    let released = machine.release(leaseID: lease.id)
    #expect(!rejected)
    #expect(released)
    #expect(machine.current == nil)
    let replacement = machine.acquire(ownerPID: 99, now: now, elapsedNow: later)
    #expect(replacement.id != lease.id)
    #expect(!machine.isExpired(at: now, elapsedNow: tick.advanced(by: .seconds(5))))
    machine.clear()
    #expect(machine.current == nil)
    #expect(!machine.isExpired(at: now, elapsedNow: tick.advanced(by: .seconds(100))))
}

@Test("lease enforcement uses monotonic elapsed time across wall-clock changes")
func monotonicLeaseEnforcement() async throws {
    let clock = TestMonotonicClock()
    let manager = ServiceLeaseManager(timeToLive: 30, monotonicNow: { clock.read() })
    let wallStart = Date(timeIntervalSince1970: 10_000)
    let lease = await manager.acquire(ownerPID: 42, now: wallStart)

    clock.advance(seconds: 10)
    _ = try await manager.heartbeat(
        leaseID: lease.id,
        ownerPID: 42,
        now: wallStart.addingTimeInterval(-3_600)
    )
    clock.advance(seconds: 29)
    #expect(!(await manager.isExpired()))
    clock.advance(seconds: 1)
    #expect(await manager.isExpired())
}

@Test("live lease can be reclaimed by a replacement process")
func leaseReclaim() async throws {
    let clock = TestMonotonicClock()
    let manager = ServiceLeaseManager(timeToLive: 30, monotonicNow: { clock.read() })
    let start = Date(timeIntervalSince1970: 10_000)
    let lease = await manager.acquire(ownerPID: 42, now: start)

    clock.advance(seconds: 10)
    let reclaimed = try await manager.reclaim(
        leaseID: lease.id,
        ownerPID: 84,
        now: start.addingTimeInterval(10)
    )
    #expect(reclaimed.id == lease.id)
    #expect(reclaimed.ownerPID == 84)
    await #expect(throws: ServiceError.self) {
        _ = try await manager.heartbeat(leaseID: lease.id, ownerPID: 42)
    }
    _ = try await manager.heartbeat(leaseID: lease.id, ownerPID: 84)
}

@Test("actor lease state clears on release")
func actorLeaseReleaseAndClear() async throws {
    let manager = ServiceLeaseManager(timeToLive: 30, monotonicNow: TestMonotonicClock().read)
    let lease = await manager.acquire(ownerPID: 99, now: Date(timeIntervalSince1970: 10_000))
    #expect(await manager.current() != nil)

    let released = await manager.release(leaseID: lease.id)
    #expect(released)
    #expect(await manager.current() == nil)

    await #expect(throws: ServiceError.self) {
        _ = try await manager.heartbeat(leaseID: lease.id, ownerPID: 99)
    }

    await manager.clear()
    #expect(await manager.current() == nil)
}

private final class TestMonotonicClock: @unchecked Sendable {
    private let lock = NSLock()
    private var nanoseconds: UInt64 = 0

    func read() -> UInt64 { lock.withLock { nanoseconds } }

    func advance(seconds: UInt64) {
        lock.withLock { nanoseconds += seconds * 1_000_000_000 }
    }
}
