import Foundation
import PXECore

/// Detailed stdout/stderr evidence belongs to an explicit qualification
/// launch. The ordinary GUI uses the same bounded capture services without
/// opting in. Child startup tasks inherit this value. It grants no authority.
enum StudioQualificationEvidence: Sendable {
    case silent, record

    @TaskLocal static var current: StudioQualificationEvidence = .silent

    func event(_ message: () -> String) -> Data? {
        guard self == .record else { return nil }
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let uptimeNanoseconds = DispatchTime.now().uptimeNanoseconds
        return Data(
            "qualification-capture: \(message()) event-utc=\(timestamp) uptime-ns=\(uptimeNanoseconds)\n".utf8
        )
    }
}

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

enum StudioThroughputPresentation {
    static func text(megabytesPerSecond rate: Double?, activeWorkCount: Int?) -> String {
        guard let rate, rate.isFinite, rate >= 0 else { return "Unavailable" }
        if rate < 0.1 {
            // A low measured rate cannot establish that transfers are idle.
            if activeWorkCount == 0 { return "No active transfer" }
            return rate == 0 ? "0 MB/s" : "Under 0.1 MB/s"
        }
        return String(format: "%.1f MB/s", rate)
    }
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

enum StudioServiceKind: String, CaseIterable, Sendable {
    case proxyDHCP = "ProxyDHCP"
    case tftp = "TFTP"
    case http = "HTTP"
    case smb = "Windows SMB"

    func endpoint(httpPort: Int = 8080) -> String {
        switch self {
        case .proxyDHCP: "UDP 67 / 4011"
        case .tftp: "UDP 69"
        case .http: "TCP \(httpPort)"
        case .smb: "On demand"
        }
    }

    var symbol: String {
        switch self {
        case .proxyDHCP: "point.3.connected.trianglepath.dotted"
        case .tftp: "arrow.down.to.line"
        case .http: "globe"
        case .smb: "folder.badge.gearshape"
        }
    }
}

struct StudioServiceState: Identifiable, Hashable, Sendable {
    var id: StudioServiceKind { kind }
    let kind: StudioServiceKind
    var lifecycle: PXECore.ServiceComponentLifecycle
    var processIdentifier: Int32?
    var bindEndpoints: [PXECore.ServiceBindEndpoint]
    var observedAt: Date?
    var lastTransitionAt: Date?
    var lastError: String?
    var activeGeneration: String?
    var healthEvidence: [PXECore.ServiceHealthEvidence]
    var observationAvailability: StudioObservationAvailability

    var isHealthy: Bool {
        observationAvailability == .available && lifecycle == .running
    }

    // A different Windows session can still own the reported endpoints.
    var hasUnconfirmedSMBCleanup: Bool {
        kind == .smb && lifecycle == .failed && healthEvidence.contains { $0.kind == .notObserved }
    }

    var endpointSummary: String {
        guard !bindEndpoints.isEmpty else {
            if hasUnconfirmedSMBCleanup { return "Binding unconfirmed" }
            if kind == .smb && lifecycle == .stopping { return "Cleanup in progress" }
            if kind == .smb && lifecycle == .unavailable { return "Binding status unavailable" }
            return "Not bound"
        }
        let endpoints = bindEndpoints.map { endpoint in
            let interface = endpoint.interfaceName.map { " on \($0)" } ?? ""
            return "\(endpoint.transport.rawValue.uppercased()) \(endpoint.address):\(endpoint.port)\(interface)"
        }.joined(separator: " · ")
        return "Configured · \(endpoints)"
    }

    var detail: String {
        switch observationAvailability {
        case .unavailable:
            return lastError ?? "Unavailable — helper disconnected"
        case .stale:
            return "Stale — last observed \(observedAt?.formatted(date: .omitted, time: .standard) ?? "at an unknown time")"
        case .available:
            if let lastError, !lastError.isEmpty { return lastError }
            if hasUnconfirmedSMBCleanup {
                return healthEvidence.last(where: { $0.kind == .notObserved && !$0.summary.isEmpty })?.summary
                    ?? "Windows share cleanup is unconfirmed."
            }
            if let evidence = healthEvidence.last, !evidence.summary.isEmpty,
               evidence.kind != .protectedWindowsSMBReady || (kind == .smb && lifecycle == .running) {
                return evidence.summary
            }
            switch lifecycle {
            case .unavailable: return "Unavailable"
            case .stopped: return "Stopped"
            case .starting: return "Starting"
            case .running: return "Process running"
            case .stopping: return "Stopping"
            case .failed: return "Failed without additional evidence"
            }
        }
    }
}

/// Converts a service observation into inspector-safe presentation. The
/// daemon's raw lifecycle and health evidence are retained for diagnostics,
/// but an expired/disconnected observation must never be shown as a current
/// green service.
struct StudioServiceHealthPresentation: Equatable, Sendable {
    let value: String
    let symbol: String
    private(set) var needsSMBRefresh = false

    static func resolve(
        service: StudioServiceState,
        availability: StudioObservationAvailability,
        protectedSMBReady: Bool = false
    ) -> Self {
        switch availability {
        case .available:
            let hasError = service.lastError?.isEmpty == false
            if service.kind == .smb, service.isHealthy, !hasError, !protectedSMBReady,
               service.healthEvidence.contains(where: { $0.kind == .protectedWindowsSMBReady }) {
                return Self(
                    value: "Refresh status to confirm the protected Windows source for the current boot menu.",
                    symbol: "arrow.clockwise.circle",
                    needsSMBRefresh: true
                )
            }
            return Self(
                value: service.detail,
                symbol: service.isHealthy && !hasError ? "checkmark.circle.fill" : "circle"
            )
        case .stale:
            return Self(
                value: "Stale — refresh before relying on retained evidence",
                symbol: "clock.badge.exclamationmark"
            )
        case .unavailable:
            return Self(
                value: "Unavailable — reconnect the privileged helper",
                symbol: "questionmark.circle"
            )
        }
    }
}

/// A duplicate backend observation cannot confirm a binding or a clean
/// shutdown. Keep an explicit Windows cleanup failure visible in either order.
enum StudioServiceRows {
    static func components(
        _ values: [PXECore.ServiceComponentSnapshot]
    ) -> [PXECore.ServiceComponentKind: PXECore.ServiceComponentSnapshot] {
        Dictionary(grouping: values, by: \.kind).compactMapValues { rows in
            if rows.count == 1 { return rows.first }
            return rows.first {
                $0.kind == .smb && $0.lifecycle == .failed && $0.healthEvidence.contains {
                    $0.kind == .notObserved
                }
            }
        }
    }

    static func presented(_ values: [StudioServiceState]) -> [StudioServiceKind: StudioServiceState] {
        Dictionary(grouping: values, by: \.kind).compactMapValues { rows in
            rows.count == 1 ? rows.first : rows.first(where: \.hasUnconfirmedSMBCleanup)
        }
    }
}

struct StudioServiceEvidencePresentation: Equatable, Sendable {
    let shellStatus: StudioShellStatus

    /// Presentation only. An active share can outlive its published menu.
    /// The provider still controls credentials, publication and cleanup.
    func confirmsProtectedWindowsSMB(
        services: [StudioServiceState],
        menu: PXECore.BootMenuPublicationSnapshot?,
        address: String,
        interfaceName: String,
        at now: Date,
        lifetime: TimeInterval
    ) -> Bool {
        func current(_ date: Date) -> Bool {
            StudioEvidenceTime.isCurrent(date, at: now, lifetime: lifetime)
        }

        let rows = services.filter { $0.kind == .smb }
        guard shellStatus == .online || shellStatus == .attention,
              rows.count == 1, let smb = rows.first, smb.isHealthy,
              smb.lastError?.isEmpty != false,
              let observedAt = smb.observedAt, current(observedAt),
              let generation = smb.activeGeneration.flatMap({ UUID(uuidString: $0) }),
              generation != PXECoreContractIdentifiers.zeroUUID,
              smb.healthEvidence.contains(where: {
                  $0.kind == .protectedWindowsSMBReady && $0.observedAt == observedAt
              }),
              !smb.healthEvidence.contains(where: { $0.kind == .notObserved }) else { return false }

        // Legacy replies omit the menu. A reported menu must be current
        // and agree with the service, even across a republish.
        if let menu {
            guard menu.state == .active, current(menu.observedAt),
                  menu.generationID == generation else { return false }
        }
        guard (try? PXECore.IPv4Address(address)) != nil,
              !interfaceName.isEmpty,
              interfaceName.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-._".contains($0)) })
        else { return false }
        let endpoints = smb.bindEndpoints.filter {
            $0.transport == .tcp && $0.address == address && $0.interfaceName == interfaceName
        }
        return endpoints.contains { $0.port == 445 }
            && endpoints.contains { (1_024...Int(UInt16.max)).contains($0.port) }
    }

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

enum StudioActivityCategory: String, Sendable {
    case general
    case removalNotice
    case onDeviceAssistance
}

struct StudioActivityEvent: Identifiable, Hashable, Sendable {
    let id: UUID
    let date: Date
    let level: StudioActivityLevel
    let title: String
    let detail: String
    let symbol: String
    let category: StudioActivityCategory

    init(
        id: UUID,
        date: Date,
        level: StudioActivityLevel,
        title: String,
        detail: String,
        symbol: String,
        category: StudioActivityCategory = .general
    ) {
        self.id = id
        self.date = date
        self.level = level
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.category = category
    }

    /// Keep repeated local clock hours and subsecond observations distinct in copies.
    var reportTimestamp: String {
        // Foundation can clamp extreme finite timestamps to the same calendar date.
        guard date.timeIntervalSinceReferenceDate.isFinite,
              (Date.distantPast...Date.distantFuture).contains(date) else { return "Time unavailable" }
        return date.ISO8601Format(.init(includingFractionalSeconds: true))
    }

    var reportLine: String {
        "[\(reportTimestamp)] [\(level.rawValue)] \(title) — \(detail)"
    }

    var accessibilityLabel: String {
        "\(title), \(level.rawValue)"
    }

    var accessibilityValue: String {
        "\(detail) Recorded \(date.formatted(date: .abbreviated, time: .standard))."
    }

    var accessibilityHint: String {
        switch category {
        case .general:
            "Durable activity history event."
        case .removalNotice:
            "This warning is available only during this app session. Check Operations for the latest status."
        case .onDeviceAssistance:
            "Advisory history only. No Boot Profile was created, activated, or published."
        }
    }

    var accessibilityIdentifier: String {
        "activity.event.\(id.uuidString.lowercased())"
    }
}

/// Keep local notices separate from the service journal. A journal reset
/// cannot undo a catalog change or confirm that storage was reclaimed.
struct StudioRemovalWarningHistory: Sendable {
    private(set) var warnings: [StudioActivityEvent] = []

    mutating func record(_ response: PXECore.ImageRemovalResponse, at date: Date = .now) -> Bool {
        guard response.cleanupPending,
              !warnings.contains(where: { $0.id == response.operationID }) else { return false }
        let targets = response.auditResult.removedTargets
        let title: String
        if targets.contains(where: { $0.target == .catalogRecord }) {
            title = "Image removed from the catalog"
        } else if targets.count == 1, case .managedImageLocation = targets[0].target {
            title = "Managed copy removed from the catalog"
        } else {
            title = "Removal recorded in the catalog"
        }
        // Neither the resolved path nor the audit message belongs in Copy Report.
        warnings.insert(StudioActivityEvent(
            id: response.operationID,
            date: date,
            level: .warning,
            title: title,
            detail: "Boot menu publication or file cleanup was pending at that time. Check storage before relying on reclaimed space.",
            symbol: "exclamationmark.triangle.fill",
            category: .removalNotice
        ), at: 0)
        if warnings.count > 16 { warnings.removeLast() }
        return true
    }

    /// Reserve space for notices without reordering service events when the
    /// clock changes. Never reintroduce an evicted notice from an old snapshot.
    func merging(_ activity: [StudioActivityEvent], limit: Int) -> [StudioActivityEvent] {
        guard limit > 0 else { return [] }
        let retained = warnings.prefix(limit)
        var seen = Set(retained.map(\.id))
        var events = activity.filter {
            $0.category != .removalNotice && seen.insert($0.id).inserted
        }
        if events.count > limit - retained.count {
            events.removeLast(events.count - (limit - retained.count))
        }
        for event in retained.reversed() {
            let index = events.firstIndex {
                $0.category == .removalNotice || $0.date <= event.date
            } ?? events.endIndex
            events.insert(event, at: index)
        }
        return events
    }
}

/// Presentation-only copy of the immutable Active client menu. It never
/// derives entries from the mutable profile list.
struct StudioActiveBootMenuPresentation: Hashable, Sendable {
    let currentPublication: PXECore.BootMenuPublicationSnapshot?
    let title: String
    let detail: String
    let entries: [PXECore.BootMenuPublicationEntry]

    var state: PXECore.BootMenuPublicationState { currentPublication?.state ?? .unavailable }
    var currentGenerationID: UUID? { state == .active ? currentPublication?.generationID : nil }
    var defaultEntryID: String? { state == .active ? currentPublication?.defaultEntryID : nil }
    var desiredMatchesActive: Bool? { state == .active ? currentPublication?.desiredMatchesActive : nil }

    /// The daemon observes the menu before finishing service reconciliation.
    /// A new reply can therefore carry an older publication observation.
    static func observe(
        _ menu: PXECore.BootMenuPublicationSnapshot?,
        connection: StudioObservationAvailability,
        generatedAt: Date,
        at now: Date,
        lifetime: TimeInterval
    ) -> Self {
        guard connection == .available, let menu else {
            return resolve(menu, connection: connection)
        }
        let current = StudioEvidenceTime.isCurrent(generatedAt, at: now, lifetime: lifetime)
            && StudioEvidenceTime.isCurrent(menu.observedAt, at: now, lifetime: lifetime)
        return resolve(menu, connection: current ? .available : .stale)
    }

    static func resolve(
        _ snapshot: PXECore.BootMenuPublicationSnapshot?,
        connection: StudioObservationAvailability
    ) -> Self {
        // Refresh failures retain the last snapshot. Its rows are history,
        // never evidence of the current default, generation or cache.
        if connection == .stale, let snapshot, snapshot.state == .active, !snapshot.entries.isEmpty {
            return Self(
                currentPublication: nil,
                title: "Last published menu",
                detail: "Refresh service status to confirm the current client menu.",
                entries: snapshot.entries
            )
        }
        guard connection == .available, let snapshot else {
            return Self(
                currentPublication: nil,
                title: "Active client menu unavailable",
                detail: "Refresh service status to check the published menu.",
                entries: []
            )
        }
        let detail: String
        switch snapshot.state {
        case .active:
            if snapshot.desiredMatchesActive == false {
                detail = "The published menu differs from the saved profiles. Review the changes before publishing again."
            } else {
                detail = "\(snapshot.entries.count) boot choice\(snapshot.entries.count == 1 ? "" : "s") in the published menu."
            }
        case .none:
            detail = "No client menu is published."
        case .unavailable:
            let reason = snapshot.reason?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            detail = reason.isEmpty ? "Refresh service status to check the published menu." : reason
        }
        return Self(
            currentPublication: snapshot,
            title: snapshot.state == .active ? "Active client menu" : "Active client menu unavailable",
            detail: detail,
            entries: snapshot.state == .active ? snapshot.entries : []
        )
    }

    var hasHistoricalEntries: Bool { currentPublication == nil && !entries.isEmpty }

    /// Hidden rows do not prove an empty menu. Only a current observation
    /// can report a zero count, including a confirmed absence of a generation.
    var observedEntryCount: Int? {
        switch state {
        case .active: entries.count
        case .none: 0
        case .unavailable: hasHistoricalEntries ? entries.count : nil
        }
    }

    var hasPublishedMenu: Bool {
        state == .active && desiredMatchesActive != false && !entries.isEmpty
    }

    var overviewTitle: String {
        if hasHistoricalEntries { return "Last published menu" }
        return switch state {
        case .active where hasPublishedMenu: "Menu published"
        case .active where desiredMatchesActive == false: "Changes waiting to publish"
        case .active: "No published boot entries"
        case .none: "Build your boot menu"
        case .unavailable: "Menu status unavailable"
        }
    }

    var overviewDetail: String {
        switch state {
        case .active where desiredMatchesActive == false:
            "Profile settings have changed. Review profiles and publish again."
        case .active where entries.isEmpty:
            "Enabled profiles still need to pass server verification."
        case .active:
            "\(entries.count) boot choice\(entries.count == 1 ? "" : "s") in the published menu."
        case .none:
            "Enable a profile to add a client boot choice."
        case .unavailable:
            "Refresh service status to confirm the current client menu."
        }
    }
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

// Passive reads may overlap. A newer request only retires earlier work
// once it settles. Foreground replies always retain their own result.
@MainActor
final class StudioStatusReadOrder {
    private var issued = 0
    private(set) var settled = 0

    func perform<Value>(_ read: @MainActor (Int) async throws -> Value) async throws -> Value {
        try Task.checkCancellation()
        issued += 1
        let ticket = issued
        do {
            let value = try await read(ticket)
            try check(ticket)
            settled = ticket
            return value
        } catch is CancellationError {
            // A retired client can be replaced by an earlier heartbeat's retry.
            // Its cancelled reads must not discard the retry on the new client.
            throw CancellationError()
        } catch {
            try check(ticket)
            settled = ticket
            throw error
        }
    }

    func check(_ ticket: Int) throws {
        try Task.checkCancellation()
        guard ticket > settled else { throw CancellationError() }
    }

    func retirePending() { settled = issued }

    // An old heartbeat can finish after sleep or a concurrent reconnect.
    // Only the current connection may publish its reply or initiate a retry.
    static func readCurrentStatus<Connection: AnyObject, Reply>(
        current: () -> Connection,
        reconnect: (@MainActor () async throws -> Void)? = nil,
        request: @MainActor (Connection) async throws -> Reply
    ) async throws -> (source: Connection, response: Reply) {
        var retry = reconnect
        while true {
            try Task.checkCancellation()
            let source = current()
            do {
                let response = try await request(source)
                try Task.checkCancellation()
                guard source === current() else { throw CancellationError() }
                return (source, response)
            } catch {
                try Task.checkCancellation()
                guard source === current() else { throw CancellationError() }
                guard let reconnect = retry, isRetryableXPCTransportError(error) else { throw error }
                retry = nil
                try await reconnect()
            }
        }
    }

    nonisolated static func isRetryableXPCTransportError(_ error: Error) -> Bool {
        let error = error as NSError
        guard error.domain == NSCocoaErrorDomain else { return false }
        return error.code == CocoaError.Code.xpcConnectionInterrupted.rawValue
            || error.code == CocoaError.Code.xpcConnectionInvalid.rawValue
            || error.code == CocoaError.Code.xpcConnectionReplyInvalid.rawValue
    }
}
