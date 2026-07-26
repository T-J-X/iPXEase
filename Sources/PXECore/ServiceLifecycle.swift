import Foundation

public struct ServiceLease: Codable, Hashable, Sendable {
    public var id: UUID
    public var ownerProcessIdentifier: Int32
    public var createdAt: Date
    public var lastHeartbeatAt: Date
    public var timeout: TimeInterval

    public init(
        id: UUID = UUID(),
        ownerProcessIdentifier: Int32,
        createdAt: Date,
        lastHeartbeatAt: Date? = nil,
        timeout: TimeInterval = 30
    ) {
        self.id = id
        self.ownerProcessIdentifier = ownerProcessIdentifier
        self.createdAt = createdAt
        self.lastHeartbeatAt = lastHeartbeatAt ?? createdAt
        self.timeout = max(timeout, 1)
    }

    public func isExpired(at date: Date) -> Bool {
        date.timeIntervalSince(lastHeartbeatAt) >= timeout
    }

    private enum CodingKeys: String, CodingKey {
        case id, ownerProcessIdentifier, createdAt, lastHeartbeatAt, timeout
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try values.decode(UUID.self, forKey: .id),
            ownerProcessIdentifier: try values.decode(Int32.self, forKey: .ownerProcessIdentifier),
            createdAt: try values.decode(Date.self, forKey: .createdAt),
            lastHeartbeatAt: try values.decode(Date.self, forKey: .lastHeartbeatAt),
            timeout: try values.decode(TimeInterval.self, forKey: .timeout)
        )
    }
}

public enum ServiceStopReason: String, Codable, CaseIterable, Hashable, Sendable {
    case userRequested
    case applicationQuit
    case leaseExpired
    case serviceFailure
    case systemShutdown
}

public enum ServiceLifecycleEvent: Codable, Hashable, Sendable {
    case requestStart(lease: ServiceLease, configurationRevision: UInt64)
    case servicesStarted
    case heartbeat(leaseID: UUID)
    case requestStop(reason: ServiceStopReason, gracePeriod: TimeInterval)
    case servicesStopped
    case servicesFailed(message: String)
    case timerFired
    case resetFailure
}

public enum ServiceLifecycleEffect: Codable, Hashable, Sendable {
    case launchServices(configurationRevision: UInt64)
    case stopServices(reason: ServiceStopReason, gracePeriod: TimeInterval)
    case removeTemporaryShares
    case publishState(ServiceState)
}

public enum ServiceLifecycleError: Error, Equatable, Sendable, CustomStringConvertible {
    case invalidTransition(state: ServiceState, event: String)
    case staleLease(expected: UUID?, received: UUID)

    public var description: String {
        switch self {
        case .invalidTransition(let state, let event):
            "Cannot apply \(event) while service is \(state.rawValue)"
        case .staleLease(let expected, let received):
            "Heartbeat for stale lease \(received); active lease is \(expected?.uuidString ?? "none")"
        }
    }
}

public struct ServiceLifecycleMachine: Codable, Hashable, Sendable {
    public private(set) var state: ServiceState
    public private(set) var activeLease: ServiceLease?
    public private(set) var stopReason: ServiceStopReason?
    public private(set) var failureMessage: String?
    public private(set) var lastTransitionAt: Date

    public init(state: ServiceState = .stopped, at date: Date = Date()) {
        self.state = state
        self.activeLease = nil
        self.stopReason = nil
        self.failureMessage = nil
        self.lastTransitionAt = date
    }

    @discardableResult
    public mutating func apply(
        _ event: ServiceLifecycleEvent,
        at date: Date = Date()
    ) throws -> [ServiceLifecycleEffect] {
        switch event {
        case .requestStart(let lease, let configurationRevision):
            guard state == .stopped || state == .failed else {
                throw invalid(event)
            }
            state = .starting
            activeLease = lease
            stopReason = nil
            failureMessage = nil
            lastTransitionAt = date
            return [.launchServices(configurationRevision: configurationRevision), .publishState(.starting)]

        case .servicesStarted:
            guard state == .starting, activeLease != nil else { throw invalid(event) }
            state = .running
            lastTransitionAt = date
            return [.publishState(.running)]

        case .heartbeat(let leaseID):
            guard state == .starting || state == .running || state == .degraded else {
                throw invalid(event)
            }
            guard activeLease?.id == leaseID else {
                throw ServiceLifecycleError.staleLease(expected: activeLease?.id, received: leaseID)
            }
            activeLease?.lastHeartbeatAt = date
            return []

        case .requestStop(let reason, let gracePeriod):
            if state == .stopped { return [] }
            if state == .stopping { return [] }
            state = .stopping
            stopReason = reason
            lastTransitionAt = date
            return [
                .stopServices(reason: reason, gracePeriod: max(gracePeriod, 0)),
                .publishState(.stopping),
            ]

        case .servicesStopped:
            guard state == .stopping || state == .failed else { throw invalid(event) }
            state = .stopped
            activeLease = nil
            stopReason = nil
            failureMessage = nil
            lastTransitionAt = date
            return [.removeTemporaryShares, .publishState(.stopped)]

        case .servicesFailed(let message):
            guard state != .stopped else { throw invalid(event) }
            state = .failed
            activeLease = nil
            stopReason = .serviceFailure
            failureMessage = message
            lastTransitionAt = date
            return [
                .stopServices(reason: .serviceFailure, gracePeriod: 0),
                .removeTemporaryShares,
                .publishState(.failed),
            ]

        case .timerFired:
            guard state == .starting || state == .running || state == .degraded,
                  let lease = activeLease,
                  lease.isExpired(at: date) else { return [] }
            state = .stopping
            stopReason = .leaseExpired
            lastTransitionAt = date
            return [
                .stopServices(reason: .leaseExpired, gracePeriod: 0),
                .publishState(.stopping),
            ]

        case .resetFailure:
            guard state == .failed else { throw invalid(event) }
            state = .stopped
            activeLease = nil
            stopReason = nil
            failureMessage = nil
            lastTransitionAt = date
            return [.publishState(.stopped)]
        }
    }

    private func invalid(_ event: ServiceLifecycleEvent) -> ServiceLifecycleError {
        .invalidTransition(state: state, event: String(describing: event))
    }
}
