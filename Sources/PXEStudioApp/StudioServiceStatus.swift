import Foundation

enum StudioServerPhase: String, Sendable {
    case offline
    case starting
    case online
    case stopping
    case degraded

    var title: String {
        switch self {
        case .offline: "Offline"
        case .starting: "Starting"
        case .online: "Online"
        case .stopping: "Stopping"
        case .degraded: "Needs attention"
        }
    }

    var symbol: String {
        switch self {
        case .offline: "circle"
        case .starting: "ellipsis.circle.fill"
        case .online: "dot.radiowaves.left.and.right"
        case .stopping: "stop.circle.fill"
        case .degraded: "exclamationmark.octagon.fill"
        }
    }
}

enum StudioObservationAvailability: String, Sendable {
    case available
    case stale
    case unavailable
}

enum StudioEvidenceTime {
    static func isCurrent(_ timestamp: Date, at now: Date, lifetime: TimeInterval) -> Bool {
        let age = now.timeIntervalSince(timestamp)
        return age.isFinite && lifetime.isFinite && age >= 0 && age <= lifetime
    }

    /// Only a current observation can repair a future timestamp after a clock rollback.
    /// The caller checks instance retirement and revision ordering separately.
    static func canReplace(_ previous: Date, with timestamp: Date, at now: Date, lifetime: TimeInterval) -> Bool {
        if previous > now {
            return isCurrent(timestamp, at: now, lifetime: lifetime)
        }
        return timestamp >= previous && timestamp <= now
    }
}

enum StudioShellStatus: Equatable, Sendable {
    case disconnected
    case stale
    case offline
    case starting
    case online
    case stopping
    case attention

    static func resolve(
        connectionState: StudioObservationAvailability,
        phase: StudioServerPhase,
        hasCurrentEvidence: Bool
    ) -> Self {
        if connectionState == .unavailable { return .disconnected }
        if connectionState == .stale || !hasCurrentEvidence { return .stale }

        return switch phase {
        case .offline: .offline
        case .starting: .starting
        case .online: .online
        case .stopping: .stopping
        case .degraded: .attention
        }
    }

    var title: String {
        switch self {
        case .disconnected: "Disconnected"
        case .stale: "Status stale"
        case .offline: "Offline"
        case .starting: "Starting"
        case .online: "Online"
        case .stopping: "Stopping"
        case .attention: "Needs attention"
        }
    }

    var symbol: String {
        switch self {
        case .disconnected: "cable.connector.slash"
        case .stale: "clock.badge.exclamationmark"
        case .offline: "circle"
        case .starting: "arrow.trianglehead.2.clockwise"
        case .online: "checkmark.circle"
        case .stopping: "stop.circle"
        case .attention: "exclamationmark.triangle"
        }
    }
}

struct StudioServiceEvidencePresentation: Equatable, Sendable {
    let shellStatus: StudioShellStatus

    var connectionAvailability: StudioObservationAvailability {
        switch shellStatus {
        case .disconnected: .unavailable
        case .stale: .stale
        case .offline, .starting, .online, .stopping, .attention: .available
        }
    }

    func availability(
        for observationAvailability: StudioObservationAvailability
    ) -> StudioObservationAvailability {
        switch connectionAvailability {
        case .unavailable:
            .unavailable
        case .stale:
            observationAvailability == .unavailable ? .unavailable : .stale
        case .available:
            observationAvailability
        }
    }

    func value(
        for observationAvailability: StudioObservationAvailability,
        current: @autoclosure () -> String,
        stale: String = "Stale",
        unavailable: String = "Unavailable"
    ) -> String {
        switch availability(for: observationAvailability) {
        case .available: current()
        case .stale: stale
        case .unavailable: unavailable
        }
    }
}

enum StudioPreflightState: Equatable {
    case notRun
    case running
    case passed
    case needsAttention
    case stale
    case unavailable

    var title: String {
        switch self {
        case .notRun: "Not run"
        case .running: "Checking"
        case .passed: "Passed"
        case .needsAttention: "Needs attention"
        case .stale: "Stale — run again"
        case .unavailable: "Unavailable"
        }
    }
}

enum StudioDiagnosticStatus: String, Sendable {
    case passed = "Passed"
    case warning = "Review"
    case failed = "Failed"
    case running = "Checking"

    var symbol: String {
        switch self {
        case .passed: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .failed: "xmark.octagon.fill"
        case .running: "clock.fill"
        }
    }

    var priority: Int {
        switch self {
        case .failed: 0
        case .warning: 1
        case .running: 2
        case .passed: 3
        }
    }
}

enum StudioActivityLevel: String, Sendable {
    case info = "Info"
    case success = "Success"
    case warning = "Warning"
    case error = "Error"
}

/// Preserve the context of retained checks when detailed results leave the view.
/// Free-text diagnostics and activity are never part of StudioSupportSummary.
enum StudioDetailedReport {
    static func text(
        preflight: StudioPreflightState,
        diagnostics: [String],
        activity: [String] = []
    ) -> String {
        let notice: String? = switch preflight {
        case .stale: "These results are stale. Run checks again before relying on them."
        case .unavailable: "Current checks are unavailable. These are the last reported results."
        case .running: "Checks are still running. Results may be incomplete."
        case .notRun: "No completed preflight is available for this configuration."
        case .passed, .needsAttention: nil
        }
        var lines: [String] = []
        if !diagnostics.isEmpty, let notice { lines.append("[Preflight] \(notice)") }
        lines.append(contentsOf: diagnostics)
        lines.append(contentsOf: activity)
        return lines.joined(separator: "\n")
    }
}

/// Only typed states and counts cross the support boundary. Detailed reports
/// are a separate, explicit action and can contain operator or device data.
enum StudioSupportSummary {
    static func text(
        build: StudioBuildInfo,
        server: StudioShellStatus,
        preflight: StudioPreflightState,
        diagnostics: [StudioDiagnosticStatus],
        activity: [StudioActivityLevel]
    ) -> String {
        let state: StudioPreflightState = switch server {
        case .disconnected: .unavailable
        case .stale: .stale
        default: preflight
        }
        var lines = [
            "[\(StudioBrand.displayName)] Version \(version(build.version)), build \(number(build.build))",
            "Server: \(server.title)",
            "Preflight: \(state.title)"
        ]
        // Old checks can remain visible during a refresh or after a disconnect.
        if (state == .passed || state == .needsAttention), !diagnostics.isEmpty {
            let passed = diagnostics.count { $0 == .passed }
            let review = diagnostics.count { $0 == .warning }
            let failed = diagnostics.count { $0 == .failed }
            lines.append("Checks: \(passed) passed, \(review) for review, \(failed) failed")
        }
        let warnings = activity.count { $0 == .warning }
        let errors = activity.count { $0 == .error }
        let eventsLabel = activity.count == 1 ? "event" : "events"
        let warningsLabel = warnings == 1 ? "warning" : "warnings"
        let errorsLabel = errors == 1 ? "error" : "errors"
        lines.append("Recorded activity: \(activity.count) \(eventsLabel), \(warnings) \(warningsLabel), \(errors) \(errorsLabel)")
        return lines.joined(separator: "\n")
    }

    // Do not copy arbitrary bundle metadata or a custom release channel.
    private static func version(_ value: String) -> String {
        guard value.utf8.count <= 64,
              value.wholeMatch(of: #/[0-9]+(?:\.[0-9]+){1,2}(?:-(?:alpha|beta|rc)(?:[.-]?[0-9]+)?)?/#) != nil
        else { return "Unknown" }
        return value
    }

    private static func number(_ value: String) -> String {
        guard value.utf8.count <= 20, value.wholeMatch(of: #/[1-9][0-9]*/#) != nil,
              StudioBuildNumber(value) != nil else { return "Unknown" }
        return value
    }
}
