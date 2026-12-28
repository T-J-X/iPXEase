import Foundation
import PXECore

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

/// Pause captures the unfiltered snapshot in a single state change.
/// Search affects the list and its scroll target, never the captured rows.
struct StudioActivityUpdates<Event: Identifiable & Sendable>: Sendable {
    enum Status: String, Sendable {
        case paused = "Paused"
        case updating = "Updating"
        case lastKnown = "Last known"
    }

    private var pausedEvents: [Event]?
    var followsNewest = true

    var isPaused: Bool { pausedEvents != nil }

    mutating func setPaused(_ paused: Bool, live: [Event]) {
        guard paused != isPaused else { return }
        if paused && live.isEmpty { return }
        pausedEvents = paused ? live : nil
    }

    func source(live: @autoclosure () -> [Event]) -> [Event] {
        pausedEvents ?? live()
    }

    func followTarget(in matching: [Event]) -> Event.ID? {
        followsNewest && !isPaused ? matching.first?.id : nil
    }

    func status(isCurrent: Bool) -> Status {
        if isPaused { return .paused }
        return isCurrent ? .updating : .lastKnown
    }
}

/// A validator describes a source representation. Only a matching digest
/// verifies the downloaded content. Resume also checks the file on disk.
enum StudioDownloadEvidence: String, Sendable {
    case verified = "SHA-256 verified"
    case failed = "Verification failed"
    case partial = "Resume will check the partial file"
    case pending = "Verification pending"

    init(_ job: DownloadJob) {
        switch job.verificationState {
        case .verified:
            if job.expectedByteCount <= 0 || job.receivedByteCount != job.expectedByteCount {
                self = .pending
            } else {
                self = job.actualSHA256 == job.expectedSHA256 ? .verified : .failed
            }
        case .failed:
            self = .failed
        case .pending:
            let canResume = job.state == .paused || job.state == .interrupted
            let hasPartialProgress = job.receivedByteCount > 0 && job.receivedByteCount < job.expectedByteCount
            self = canResume && hasPartialProgress ? .partial : .pending
        }
    }
}

extension DownloadJob {
    /// Offer an operator a location to inspect, never a command to open
    /// an unrecognized file or a path supplied by an unrelated job.
    var stagingRecoveryPath: String? {
        guard state == .failed, failureCode == "stagingChanged", hasExpectedStagingPath else { return nil }
        return "Support/Downloads/" + stagingRelativePath
    }

    var progressAccessibilityValue: String {
        guard expectedByteCount > 0, (0...expectedByteCount).contains(receivedByteCount) else {
            return "Progress unavailable"
        }
        // Keep the last byte significant even when both counts round to the
        // same Double. A complete count still needs separate verification.
        let percent = UInt128(receivedByteCount) * 100 / UInt128(expectedByteCount)
        if receivedByteCount > 0 && percent == 0 { return "Less than 1 percent" }
        return "\(percent) percent"
    }
}

extension StudioLoadableState where Value == DownloadListing {
    mutating func finishDownloadRefresh(_ listing: DownloadListing) {
        // Downloads are serialized. A rejected response leaves no newer read in flight.
        if !succeed(with: listing, revision: listing.revision) {
            fail("The download catalog returned older information. Refresh to check for changes.")
        }
    }
}
