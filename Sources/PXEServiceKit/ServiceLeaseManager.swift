import Darwin
import Foundation
import Synchronization

public struct ServiceLeaseStateMachine: Sendable, Equatable {
    public private(set) var current: ServiceLease?
    public let timeToLive: TimeInterval
    // The runner keeps an in-memory deadline across sleep. The wall date is a
    // stable projection for the Test Boot bridge, changed only on renewal.
    private var elapsedDeadline: ContinuousClock.Instant?

    public init(timeToLive: TimeInterval = 30, current: ServiceLease? = nil) {
        self.timeToLive = max(5, timeToLive)
        self.current = current
    }

    @discardableResult
    public mutating func acquire(ownerPID: Int32, now: Date = Date()) -> ServiceLease {
        acquire(ownerPID: ownerPID, now: now, elapsedNow: nil)
    }

    @discardableResult
    mutating func acquire(ownerPID: Int32, now: Date, elapsedNow: ContinuousClock.Instant?) -> ServiceLease {
        let lease = ServiceLease(ownerPID: ownerPID, expiresAt: now.addingTimeInterval(timeToLive))
        elapsedDeadline = deadline(after: elapsedNow)
        current = lease
        return lease
    }

    @discardableResult
    public mutating func heartbeat(leaseID: UUID, ownerPID: Int32, now: Date = Date()) throws -> ServiceLease {
        try heartbeat(leaseID: leaseID, ownerPID: ownerPID, now: now, elapsedNow: nil)
    }

    @discardableResult
    mutating func heartbeat(
        leaseID: UUID, ownerPID: Int32, now: Date, elapsedNow: ContinuousClock.Instant?
    ) throws -> ServiceLease {
        guard var lease = current,
              lease.id == leaseID,
              lease.ownerPID == ownerPID,
              !isExpired(at: now, elapsedNow: elapsedNow) else {
            throw ServiceError.leaseRejected
        }
        lease.expiresAt = now.addingTimeInterval(timeToLive)
        elapsedDeadline = deadline(after: elapsedNow)
        current = lease
        return lease
    }

    /// Moves a still-live lease to a newly launched process while preserving
    /// the lease identity. Authorization of the new process belongs to the
    /// caller; the lease layer only enforces identity and liveness.
    @discardableResult
    public mutating func reclaim(leaseID: UUID, ownerPID: Int32, now: Date = Date()) throws -> ServiceLease {
        guard let lease = current,
              lease.id == leaseID,
              !isExpired(at: now) else {
            throw ServiceError.leaseRejected
        }
        let reclaimed = ServiceLease(
            id: lease.id,
            ownerPID: ownerPID,
            expiresAt: now.addingTimeInterval(timeToLive)
        )
        current = reclaimed
        return reclaimed
    }

    public func isExpired(at date: Date = Date()) -> Bool {
        isExpired(at: date, elapsedNow: nil)
    }

    func isExpired(at date: Date, elapsedNow: ContinuousClock.Instant?) -> Bool {
        guard let current else { return false }
        switch (elapsedDeadline, elapsedNow) {
        case (let deadline?, let now?): return now >= deadline
        case (nil, nil): return !(current.expiresAt > date)
        default: return true // A live lease cannot switch clock domains.
        }
    }

    /// The bridge also enforces the original wall expiry before and after its awaits.
    func currentForBridge(at date: Date, elapsedNow: ContinuousClock.Instant) -> ServiceLease? {
        guard let current, current.expiresAt > date,
              !isExpired(at: date, elapsedNow: elapsedNow) else { return nil }
        return current
    }

    private func deadline(after instant: ContinuousClock.Instant?) -> ContinuousClock.Instant? {
        guard let instant else { return nil }
        // An unrepresentable duration must expire immediately, never trap or renew indefinitely.
        guard timeToLive < Double(Int64.max) else { return instant }
        return instant.advanced(by: .seconds(timeToLive))
    }

    @discardableResult
    public mutating func release(leaseID: UUID) -> Bool {
        guard current?.id == leaseID else { return false }
        clear()
        return true
    }

    public mutating func clear() {
        current = nil
        elapsedDeadline = nil
    }
}

public actor ServiceLeaseManager {
    private let timeToLive: TimeInterval
    private let timeToLiveNanoseconds: UInt64
    private let monotonicNow: @Sendable () -> UInt64
    // Keep a single value. Only the lease actor mutates it. The coordinator
    // can read the committed identity without suspending its snapshot assembly.
    private let leaseValue = Mutex<ServiceLease?>(nil)
    nonisolated var observedLease: ServiceLease? { leaseValue.withLock { $0 } }
    private var currentLease: ServiceLease? {
        get { observedLease }
        set { leaseValue.withLock { $0 = newValue } }
    }
    private var monotonicDeadline: UInt64?

    public init(
        timeToLive: TimeInterval = 30,
        monotonicNow: @escaping @Sendable () -> UInt64 = ServiceLeaseManager.systemMonotonicNanoseconds
    ) {
        let boundedTTL = max(5, timeToLive)
        self.timeToLive = boundedTTL
        self.timeToLiveNanoseconds = UInt64(min(boundedTTL, 86_400) * 1_000_000_000)
        self.monotonicNow = monotonicNow
    }

    public func acquire(ownerPID: Int32, now: Date = Date()) -> ServiceLease {
        let lease = ServiceLease(ownerPID: ownerPID, expiresAt: now.addingTimeInterval(timeToLive))
        currentLease = lease
        monotonicDeadline = deadline(after: monotonicNow())
        return lease
    }

    public func heartbeat(leaseID: UUID, ownerPID: Int32, now: Date = Date()) throws -> ServiceLease {
        let elapsedNow = monotonicNow()
        guard var lease = currentLease,
              lease.id == leaseID,
              lease.ownerPID == ownerPID,
              let deadline = monotonicDeadline,
              elapsedNow < deadline else {
            throw ServiceError.leaseRejected
        }
        lease.expiresAt = now.addingTimeInterval(timeToLive)
        currentLease = lease
        monotonicDeadline = self.deadline(after: elapsedNow)
        return lease
    }

    /// Rebinds a live lease to a replacement process after the caller has
    /// authenticated that process as the same approved local account.
    public func reclaim(leaseID: UUID, ownerPID: Int32, now: Date = Date()) throws -> ServiceLease {
        let elapsedNow = monotonicNow()
        guard let lease = currentLease,
              lease.id == leaseID,
              let deadline = monotonicDeadline,
              elapsedNow < deadline else {
            throw ServiceError.leaseRejected
        }
        let reclaimed = ServiceLease(
            id: lease.id,
            ownerPID: ownerPID,
            expiresAt: now.addingTimeInterval(timeToLive)
        )
        currentLease = reclaimed
        monotonicDeadline = self.deadline(after: elapsedNow)
        return reclaimed
    }

    public func current() -> ServiceLease? { currentLease }

    public func isExpired() -> Bool {
        guard let monotonicDeadline else { return false }
        return monotonicNow() >= monotonicDeadline
    }

    public func release(leaseID: UUID) -> Bool {
        guard currentLease?.id == leaseID else { return false }
        currentLease = nil
        monotonicDeadline = nil
        return true
    }

    public func clear() {
        currentLease = nil
        monotonicDeadline = nil
    }

    private func deadline(after value: UInt64) -> UInt64 {
        let (result, overflow) = value.addingReportingOverflow(timeToLiveNanoseconds)
        return overflow ? UInt64.max : result
    }

    public nonisolated static func systemMonotonicNanoseconds() -> UInt64 {
        var value = timespec()
        guard clock_gettime(CLOCK_MONOTONIC_RAW, &value) == 0 else { return 0 }
        let seconds = UInt64(max(value.tv_sec, 0))
        let nanoseconds = UInt64(max(value.tv_nsec, 0))
        let (scaled, overflow) = seconds.multipliedReportingOverflow(by: 1_000_000_000)
        if overflow { return UInt64.max }
        let (combined, addOverflow) = scaled.addingReportingOverflow(nanoseconds)
        return addOverflow ? UInt64.max : combined
    }
}
