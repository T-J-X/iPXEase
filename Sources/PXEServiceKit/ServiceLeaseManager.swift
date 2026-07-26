import Foundation

public struct ServiceLeaseStateMachine: Sendable, Equatable {
    public private(set) var current: ServiceLease?
    public let timeToLive: TimeInterval

    public init(timeToLive: TimeInterval = 30, current: ServiceLease? = nil) {
        self.timeToLive = max(5, timeToLive)
        self.current = current
    }

    @discardableResult
    public mutating func acquire(ownerPID: Int32, now: Date = Date()) -> ServiceLease {
        let lease = ServiceLease(ownerPID: ownerPID, expiresAt: now.addingTimeInterval(timeToLive))
        current = lease
        return lease
    }

    @discardableResult
    public mutating func heartbeat(leaseID: UUID, ownerPID: Int32, now: Date = Date()) throws -> ServiceLease {
        guard var lease = current,
              lease.id == leaseID,
              lease.ownerPID == ownerPID,
              lease.expiresAt > now else {
            throw ServiceError.leaseRejected
        }
        lease.expiresAt = now.addingTimeInterval(timeToLive)
        current = lease
        return lease
    }

    public func isExpired(at date: Date = Date()) -> Bool {
        guard let current else { return false }
        return current.expiresAt <= date
    }

    @discardableResult
    public mutating func release(leaseID: UUID) -> Bool {
        guard current?.id == leaseID else { return false }
        current = nil
        return true
    }

    public mutating func clear() { current = nil }
}

public actor ServiceLeaseManager {
    private var machine: ServiceLeaseStateMachine

    public init(timeToLive: TimeInterval = 30) {
        machine = ServiceLeaseStateMachine(timeToLive: timeToLive)
    }

    public func acquire(ownerPID: Int32, now: Date = Date()) -> ServiceLease {
        machine.acquire(ownerPID: ownerPID, now: now)
    }

    public func heartbeat(leaseID: UUID, ownerPID: Int32, now: Date = Date()) throws -> ServiceLease {
        try machine.heartbeat(leaseID: leaseID, ownerPID: ownerPID, now: now)
    }

    public func current() -> ServiceLease? { machine.current }
    public func isExpired(at date: Date = Date()) -> Bool { machine.isExpired(at: date) }
    public func release(leaseID: UUID) -> Bool { machine.release(leaseID: leaseID) }
    public func clear() { machine.clear() }
}
