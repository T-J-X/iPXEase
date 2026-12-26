import Foundation

enum StudioLoadPhase: Equatable, Sendable {
    case idle
    case loading
    case reloading

    var isLoading: Bool {
        self == .loading || self == .reloading
    }
}

enum StudioFreshness: Equatable, Sendable {
    case unavailable
    case current
    case stale
}

struct StudioLoadFailure: Equatable, Sendable {
    let message: String
    let occurredAt: Date
}

struct StudioLoadableState<Value: Sendable>: Sendable {
    var value: Value
    private(set) var phase: StudioLoadPhase = .idle
    private(set) var failure: StudioLoadFailure?
    private(set) var observedAt: Date?
    private(set) var revision: UInt64?
    private(set) var freshness: StudioFreshness = .unavailable

    init(value: Value) {
        self.value = value
    }

    mutating func beginLoading() {
        phase = observedAt == nil ? .loading : .reloading
    }

    mutating func cancelLoading() {
        phase = .idle
    }

    @discardableResult
    mutating func succeed(
        with value: Value,
        revision: UInt64? = nil,
        observedAt: Date = Date()
    ) -> Bool {
        if let revision, let currentRevision = self.revision {
            guard revision > currentRevision
                || (revision == currentRevision
                    && observedAt >= (self.observedAt ?? .distantPast)) else {
                phase = .idle
                return false
            }
        }
        self.value = value
        self.revision = revision
        self.observedAt = observedAt
        phase = .idle
        failure = nil
        freshness = .current
        return true
    }

    mutating func fail(_ message: String, at date: Date = Date()) {
        phase = .idle
        failure = StudioLoadFailure(message: message, occurredAt: date)
        freshness = observedAt == nil ? .unavailable : .stale
    }

    mutating func markStale() {
        if observedAt != nil {
            freshness = .stale
        }
    }
}
