import Accessibility
import AppKit
import SwiftUI

@MainActor
enum StudioReportClipboard {
    static let failureMessage = "Couldn’t copy the report. Try copying it again."

    /// Announce only the action. Report contents can include local identifiers.
    enum Confirmation: String {
        case event = "Activity event copied."
        case activity = "Activity report copied."
        case diagnostic = "Diagnostic result copied."
        case diagnostics = "Diagnostics report copied."
        case summary = "Support summary copied."
        case detailed = "Diagnostics and activity copied."
    }

    static func write(_ text: String, to pasteboard: NSPasteboard = .general) -> Bool {
        guard !text.isEmpty else { return false }
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }

    static func copy(
        _ text: String,
        confirming action: Confirmation,
        to pasteboard: NSPasteboard = .general,
        announce: @MainActor (String) -> Void = { AccessibilityNotification.Announcement($0).post() }
    ) -> Bool {
        let copied = write(text, to: pasteboard)
        announce(copied ? action.rawValue : failureMessage)
        return copied
    }
}

struct StudioActivityView: View {
    @Environment(StudioAppModel.self) private var model
    @State private var filter: StudioActivityFilter = .all
    @State private var searchQuery = ""
    @State private var updates = StudioActivityUpdates<StudioActivityEvent>()

    private var sourceEvents: [StudioActivityEvent] {
        updates.source(live: model.snapshot.activity)
    }

    private let reportHint = "Includes events hidden by search or filters. Review device and network details before sharing."

    var body: some View {
        let source = sourceEvents
        let events = StudioActivityQuery.events(from: source, filter: filter, searchQuery: searchQuery)
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                StudioPageHeader(
                    title: "Activity",
                    subtitle: "Search recent activity, including on-device assistance.",
                    symbol: StudioDestination.activity.symbol,
                    accessibilityIdentifier: "screen.activity"
                )

                if !source.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: StudioSpacing.small) {
                            activityFilter
                            pauseToggle
                            followToggle
                            Spacer(minLength: StudioSpacing.small)
                            replayStatus
                            copyReportButton
                        }
                        VStack(alignment: .leading, spacing: StudioSpacing.small) {
                            activityFilter
                            HStack(spacing: StudioSpacing.small) {
                                pauseToggle
                                followToggle
                            }
                            HStack(spacing: StudioSpacing.small) {
                                replayStatus
                                copyReportButton
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                        Text("\(events.count) matching · \(source.count) recorded events")
                            .font(.caption.monospacedDigit())
                        Text("Copy Report includes events hidden by search or filters. Review device and network details before sharing.")
                            .font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(.secondary)
                }
            }
            .padding(StudioSpacing.xLarge)

            if events.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                        StudioEmptyState(
                            symbol: "waveform.path.ecg.rectangle",
                            title: source.isEmpty ? "No recent activity to show" : "No matching activity",
                            detail: source.isEmpty
                                ? "On-device assistance events appear here. Open Operations for imports and downloads."
                                : "Clear the search or choose another severity filter."
                        )
                        if source.isEmpty {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: StudioSpacing.small) { emptyActions }
                                VStack(alignment: .leading, spacing: StudioSpacing.small) { emptyActions }
                            }
                        } else {
                            Button("Reset Filters", systemImage: "line.3.horizontal.decrease") {
                                filter = .all
                                searchQuery = ""
                            }
                            .buttonStyle(.glass)
                            .accessibilityIdentifier("activity.resetFilters")
                        }
                    }
                    .padding(.horizontal, StudioSpacing.xLarge)
                    .padding(.bottom, StudioSpacing.xLarge)
                }
                .scrollBounceBehavior(.basedOnSize)
            } else {
                ScrollViewReader { proxy in
                    List {
                        ForEach(events) { event in
                            activityRow(event)
                                .id(event.id)
                                .listRowSeparator(.visible)
                        }
                    }
                    .listStyle(.inset)
                    .padding(.horizontal, StudioSpacing.small)
                    .padding(.bottom, StudioSpacing.small)
                    .onChange(of: updates.followTarget(in: events)) { _, target in
                        guard let target else { return }
                        proxy.scrollTo(target, anchor: .top)
                    }
                }
            }
        }
        // Keep the searchable toolbar wrapper from merging the visible page
        // header into the ancestor detail-host AX element on macOS 27.
        .accessibilityElement(children: .contain)
        .searchable(text: $searchQuery, placement: .toolbar, prompt: "Search activity")
        .accessibilityIdentifier(StudioControlID.Activity.search)
    }

    @ViewBuilder private var emptyActions: some View {
        Button("Open Operations", systemImage: "clock.arrow.circlepath") { model.presentOperations() }
            .buttonStyle(.glass)
            .accessibilityIdentifier(StudioControlID.Activity.openOperations)
        Button("Open Network Setup", systemImage: "network") { model.navigate(to: .network) }
            .buttonStyle(.glass)
            .accessibilityIdentifier("activity.openNetwork")
        Button("Refresh", systemImage: "arrow.clockwise", action: model.reconcileServiceState)
            .buttonStyle(.glass)
            .accessibilityIdentifier("activity.refresh")
    }

    private var activityFilter: some View {
        Picker("Activity filter", selection: $filter) {
            ForEach(StudioActivityFilter.allCases) { option in Text(option.rawValue).tag(option) }
        }
        .frame(maxWidth: 220)
        .accessibilityIdentifier(StudioControlID.Activity.severityFilter)
    }

    private var pauseToggle: some View {
        Toggle("Pause updates", isOn: Binding(
            get: { updates.isPaused },
            set: { updates.setPaused($0, live: model.snapshot.activity) }
        ))
        .toggleStyle(.button)
        .help("Pause the activity list while the service continues recording events.")
        .accessibilityIdentifier(StudioControlID.Activity.pause)
    }

    private var followToggle: some View {
        Toggle("Follow newest", isOn: $updates.followsNewest)
            .toggleStyle(.button)
            .help("Keep the newest matching event visible as live snapshots arrive.")
            .accessibilityIdentifier(StudioControlID.Activity.followNewest)
    }

    private var replayStatus: some View {
        let status = updates.status(isCurrent: model.serviceEvidencePresentation.connectionAvailability == .available)
        let symbol: String = switch status {
        case .paused: "pause.circle.fill"
        case .updating: "list.bullet.rectangle"
        case .lastKnown: "clock.badge.exclamationmark"
        }
        return StudioStatusPill(
            text: status.rawValue,
            symbol: symbol,
            color: status == .updating ? StudioPalette.cyan : StudioPalette.amber
        )
    }

    private var copyReportButton: some View {
        Button("Copy Report", systemImage: "doc.on.doc") { copyReport() }
            .buttonStyle(.glass)
            .help("Copy every event in the live or paused snapshot, including events hidden by search or filters.")
            .accessibilityHint(reportHint)
            .accessibilityIdentifier(StudioControlID.Activity.copyReport)
    }

    private func activityRow(_ event: StudioActivityEvent) -> some View {
        HStack(alignment: .top, spacing: StudioSpacing.medium) {
            Image(systemName: event.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(StudioPalette.activityColor(event.level))
                .frame(width: 28, height: 28)
                .background(StudioPalette.activityColor(event.level).opacity(0.1), in: RoundedRectangle(cornerRadius: StudioRadius.control))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: StudioSpacing.small) {
                    Text(event.title).font(StudioTypography.groupTitle)
                    Text(event.level.rawValue.uppercased())
                        .font(.system(size: 8, weight: .bold))
                        .tracking(0.7)
                        .foregroundStyle(StudioPalette.activityColor(event.level))
                }
                Text(event.detail).font(StudioTypography.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }

            Spacer(minLength: StudioSpacing.medium)
            Text(event.date.formatted(date: .abbreviated, time: .standard))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, StudioSpacing.xSmall)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(event.accessibilityLabel)
        .accessibilityValue(event.accessibilityValue)
        .accessibilityHint(event.accessibilityHint)
        .accessibilityIdentifier(event.accessibilityIdentifier)
        .contextMenu {
            Button("Copy Event", systemImage: "doc.on.doc") { copy(event) }
                .help("Copy this event only. Review device and network details before sharing.")
                .accessibilityHint("Copies only this event. Review device and network details before sharing.")
                .accessibilityIdentifier(StudioControlID.Activity.event("copy", id: event.id))
            Button("Copy Full Report", systemImage: "doc.on.doc.fill") { copyReport() }
                .help(reportHint)
                .accessibilityHint(reportHint)
                .accessibilityIdentifier(StudioControlID.Activity.event("copyFullReport", id: event.id))
        }
    }

    private func copy(_ event: StudioActivityEvent) {
        if !StudioReportClipboard.copy(event.reportLine, confirming: .event) {
            model.presentedError = StudioReportClipboard.failureMessage
        }
    }

    private func copyReport() {
        let report = sourceEvents.map(\.reportLine).joined(separator: "\n")
        if !StudioReportClipboard.copy(report, confirming: .activity) {
            model.presentedError = StudioReportClipboard.failureMessage
        }
    }
}

private struct StudioDiagnosticPreparationView: View {
    @Environment(StudioAppModel.self) private var model
    let title: String
    let detail: String
    let onOpenNetwork: () -> Void

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                Label(title, systemImage: "stethoscope")
                    .font(StudioTypography.sectionTitle)
                Text(detail)
                    .font(StudioTypography.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !model.canRunDiagnostics, !model.isDiagnosticsRunning {
                    Text(model.diagnosticsActionHelp)
                        .font(.caption)
                        .foregroundStyle(StudioPalette.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: StudioSpacing.small) { actions }
                    VStack(alignment: .leading, spacing: StudioSpacing.small) { actions }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var actions: some View {
        if !model.canRunDiagnostics, !model.isDiagnosticsRunning {
            Button("Refresh Status", systemImage: "arrow.clockwise", action: model.reconcileServiceState)
                .buttonStyle(.glass)
                .accessibilityIdentifier("diagnostics.refreshStatus")
        }
        Button("Review Network Setup", systemImage: "network", action: onOpenNetwork)
            .buttonStyle(.glass)
            .accessibilityIdentifier("diagnostics.openNetwork")
    }
}

struct StudioDiagnosticCountPresentation {
    let count: String
    let caption: String
    let accessibilityLabel: String

    init(checks: [StudioDiagnosticCheck], state: StudioPreflightState) {
        // Helper readiness can populate a row before any preflight has run.
        // Refreshing can also leave old results visible while the check runs.
        if state == .notRun || state == .running || checks.isEmpty {
            count = "—"
            switch state {
            case .notRun: caption = "Preflight not run"
            case .running: caption = "Checking diagnostics"
            default: caption = "No diagnostic results"
            }
            accessibilityLabel = caption
            return
        }
        let passed = checks.count { $0.status == .passed }
        count = "\(passed) of \(checks.count)"
        caption = state == .stale || state == .unavailable ? "passed in last results" : "checks passed"
        accessibilityLabel = "\(count) \(caption)"
    }
}

extension StudioDiagnosticCheck {
    var copyActionLabel: String { "Copy diagnostic result for \(title)" }

    func report(in currentChecks: [Self], preflight: StudioPreflightState) -> String {
        // A menu can retain a row after a refresh replaced its result under the same ID.
        let state = currentChecks.contains(self) ? preflight : .stale
        let text = "[\(status.rawValue)] \(title): \(detail)" + (remediation.map { "\nRemediation: \($0)" } ?? "")
        return StudioDetailedReport.text(preflight: state, diagnostics: [text])
    }
}

struct StudioDiagnosticsView: View {
    @Environment(StudioAppModel.self) private var model
    private let copyHint = "Includes recovery steps. Review addresses, device names and paths before sharing."

    private enum DiagnosticGroup: String, CaseIterable, Identifiable {
        case blocking = "Blocking"
        case advisory = "Advisory"
        case checking = "Checking"
        case passed = "Passed"

        var id: String { rawValue }

        var status: StudioDiagnosticStatus {
            switch self {
            case .blocking: .failed
            case .advisory: .warning
            case .checking: .running
            case .passed: .passed
            }
        }
    }

    private var diagnosticsAreReady: Bool {
        model.preflightState == .passed
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.xLarge) {
                diagnosticsHeader

                if model.shellStatus == .attention, let recovery = model.snapshot.windowsRecoveryGuidance {
                    VStack(alignment: .leading, spacing: StudioSpacing.small) {
                        Label("Windows cleanup needs attention", systemImage: "exclamationmark.triangle")
                            .font(StudioTypography.groupTitle)
                            .accessibilityAddTraits(.isHeader)
                        Text(recovery)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }

                if model.snapshot.diagnostics.isEmpty {
                    StudioDiagnosticPreparationView(
                        title: summaryTitle,
                        detail: model.preflightState == .notRun
                            ? "Check the selected interface, router DHCP, service ports, helper, firewall, and managed storage before starting the server."
                            : summaryDetail,
                        onOpenNetwork: { model.navigate(to: .network) }
                    )
                } else {
                    summary
                    Text("Copied results can include addresses, device names, paths and recovery steps. Review them before sharing.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(DiagnosticGroup.allCases) { group in
                        let checks = model.snapshot.diagnostics.filter { $0.status == group.status }
                        if !checks.isEmpty {
                            diagnosticSection(group, checks: checks)
                        }
                    }
                }

                DisclosureGroup("Technical details") {
                    LabeledContent("Service composition", value: model.serviceModeDescription)
                        .font(StudioTypography.caption)
                        .textSelection(.enabled)
                        .padding(.top, StudioSpacing.small)
                }
                .font(StudioTypography.caption)
                .accessibilityIdentifier(StudioControlID.Diagnostics.technicalDetails)
            }
            .studioContentWidth()
            .padding(StudioSpacing.xLarge)
        }
    }

    private var diagnosticsHeader: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: StudioSpacing.large) {
                diagnosticsPageHeader
                Spacer(minLength: StudioSpacing.medium)
                diagnosticsHeaderActions
            }
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                diagnosticsPageHeader
                diagnosticsHeaderActions
            }
        }
    }

    private var diagnosticsPageHeader: some View {
        StudioPageHeader(
            title: "Diagnostics",
            subtitle: "Resolve blockers before a client reaches them.",
            symbol: StudioDestination.diagnostics.symbol,
            accessibilityIdentifier: "screen.diagnostics"
        )
    }

    private var diagnosticsHeaderActions: some View {
        HStack(spacing: StudioSpacing.small) {
            if !model.snapshot.diagnostics.isEmpty {
                Button("Copy Report", systemImage: "doc.on.doc") { copyReport() }
                    .buttonStyle(.glass)
                    .help("Copy every reported diagnostic and remediation in priority order.")
                    .accessibilityHint(copyHint)
                    .accessibilityIdentifier(StudioControlID.Diagnostics.copyReport)
            }
            StudioRunChecksButton(
                accessibilityIdentifier: StudioControlID.Diagnostics.runAll
            )
        }
    }

    private var summary: some View {
        GroupBox {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: StudioSpacing.large) {
                    summaryCount
                    summaryText
                    Spacer(minLength: StudioSpacing.medium)
                    summaryStatus
                }
                VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                    HStack(alignment: .top, spacing: StudioSpacing.medium) {
                        summaryCount
                        summaryText
                    }
                    summaryStatus
                }
            }
            .padding(.vertical, StudioSpacing.xSmall)
        }
    }

    private var summaryCount: some View {
        let presentation = StudioDiagnosticCountPresentation(
            checks: model.snapshot.diagnostics, state: model.preflightState
        )
        return VStack(alignment: .leading, spacing: 1) {
            Text(presentation.count)
                .font(.title3.weight(.semibold).monospacedDigit())
            Text(presentation.caption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.accessibilityLabel)
    }

    private var summaryText: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
            Text(summaryTitle).font(StudioTypography.sectionTitle)
            Text(summaryDetail)
                .font(StudioTypography.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var summaryStatus: some View {
        StudioStatusPill(text: summaryPill, symbol: summarySymbol, color: summaryColor)
    }

    private func diagnosticSection(_ group: DiagnosticGroup, checks: [StudioDiagnosticCheck]) -> some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            HStack {
                Text(group.rawValue).font(StudioTypography.sectionTitle)
                Text("\(checks.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
            }
            GroupBox {
                VStack(spacing: 0) {
                    ForEach(Array(checks.enumerated()), id: \.element.id) { index, check in
                        diagnosticRow(check)
                        if index < checks.count - 1 { Divider().padding(.leading, 52) }
                    }
                }
            }
        }
    }

    private func diagnosticRow(_ check: StudioDiagnosticCheck) -> some View {
        HStack(alignment: .top, spacing: StudioSpacing.medium) {
            Image(systemName: check.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(StudioPalette.diagnosticColor(check.status))
                .frame(width: 28, height: 28)
                .background(StudioPalette.diagnosticColor(check.status).opacity(0.1), in: RoundedRectangle(cornerRadius: StudioRadius.control))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                HStack(spacing: StudioSpacing.small) {
                    Text(check.title).font(StudioTypography.groupTitle)
                    StudioStatusPill(text: check.status.rawValue, symbol: check.status.symbol, color: StudioPalette.diagnosticColor(check.status))
                }
                Text(check.detail).font(StudioTypography.caption).foregroundStyle(.secondary).textSelection(.enabled)
                if let remediation = check.remediation {
                    Label(remediation, systemImage: "arrow.turn.down.right")
                        .font(StudioTypography.caption)
                        .foregroundStyle(StudioPalette.diagnosticColor(check.status))
                        .textSelection(.enabled)
                }
                if (check.id == "helper" || check.title.localizedCaseInsensitiveContains("privileged helper")), check.status != .passed {
                    StudioHelperApprovalControl()
                }
            }
            Spacer(minLength: StudioSpacing.medium)
            Button("Copy", systemImage: "doc.on.doc") { copy(check) }
                .labelStyle(.iconOnly)
                .help("Copy this result and any recovery steps. Review local details before sharing.")
                .accessibilityLabel(check.copyActionLabel)
                .accessibilityHint(copyHint)
                .accessibilityIdentifier(StudioControlID.Diagnostics.copy(check.id))
        }
        .padding(StudioSpacing.medium)
        .accessibilityElement(children: .contain)
        .contextMenu {
            Button("Copy Diagnostic", systemImage: "doc.on.doc") { copy(check) }
                .help(copyHint)
                .accessibilityLabel(check.copyActionLabel)
                .accessibilityHint(copyHint)
                .accessibilityIdentifier(StudioControlID.Diagnostics.contextCopy(check.id))
        }
    }

    private var summaryTitle: String {
        if model.preflightState == .unavailable { return "Diagnostics unavailable" }
        if model.preflightState == .stale { return "Preflight evidence is stale" }
        if model.preflightState == .notRun { return "Preflight has not run" }
        if model.preflightState == .running { return "Checking this Mac…" }
        let failed = model.snapshot.diagnostics.filter { $0.status == .failed }.count
        if failed > 0 { return "\(failed) blocking check\(failed == 1 ? "" : "s")" }
        let warnings = model.snapshot.diagnostics.filter { $0.status == .warning }.count
        if warnings > 0 { return "\(warnings) advisory item\(warnings == 1 ? "" : "s")" }
        return "Preflight checks passed"
    }

    private var summaryDetail: String {
        if model.preflightState == .running {
            return "Inspecting the selected network configuration. Results will appear as checks finish."
        }
        if model.preflightState == .unavailable {
            return "Current checks cannot be confirmed. Refresh service status and review Network & Services before relying on retained results."
        }
        if model.preflightState == .stale {
            return "The last results are out of date. Run checks again for the selected configuration."
        }
        if model.preflightState == .notRun { return "Run checks for the selected network configuration." }
        if diagnosticsAreReady, model.snapshot.diagnostics.contains(where: { $0.status == .warning }) {
            return "No blocking issues were found. Review the advisory results below."
        }
        if diagnosticsAreReady { return "Every reported preflight check passed for the selected configuration." }
        return "Blocking and advisory results are ordered first with available evidence and remediation."
    }

    private var summaryPill: String {
        switch model.preflightState {
        case .unavailable: return "Unavailable"
        case .stale: return "Stale"
        case .notRun: return "Not checked"
        case .running: return "Checking"
        case .passed: return "Passed"
        case .needsAttention: break
        }
        return model.snapshot.diagnostics.contains(where: { $0.status == .failed }) ? "Blocked" : "Review"
    }

    private var summarySymbol: String {
        if model.preflightState == .unavailable { return "cable.connector.slash" }
        if model.preflightState == .stale { return "clock.badge.exclamationmark" }
        if diagnosticsAreReady { return "checkmark.seal.fill" }
        if model.snapshot.diagnostics.contains(where: { $0.status == .failed }) { return "xmark.octagon.fill" }
        if model.snapshot.diagnostics.contains(where: { $0.status == .running }) { return "clock.fill" }
        return "exclamationmark.triangle.fill"
    }

    private var summaryColor: Color {
        if model.preflightState == .unavailable { return StudioPalette.rose }
        if model.preflightState == .stale { return StudioPalette.amber }
        if diagnosticsAreReady { return StudioPalette.mint }
        if model.snapshot.diagnostics.contains(where: { $0.status == .failed }) { return StudioPalette.rose }
        if model.snapshot.diagnostics.contains(where: { $0.status == .running }) { return StudioPalette.cyan }
        return StudioPalette.amber
    }

    private func copy(_ check: StudioDiagnosticCheck) {
        let report = check.report(in: model.snapshot.diagnostics, preflight: model.preflightState)
        if !StudioReportClipboard.copy(report, confirming: .diagnostic) {
            model.presentedError = StudioReportClipboard.failureMessage
        }
    }

    private func copyReport() {
        let checks = model.snapshot.diagnostics.sorted { $0.status.priority < $1.status.priority }.map { check in
            "[\(check.status.rawValue)] \(check.title): \(check.detail)" + (check.remediation.map { " | Remediation: \($0)" } ?? "")
        }
        let report = StudioDetailedReport.text(preflight: model.preflightState, diagnostics: checks)
        if !StudioReportClipboard.copy(report, confirming: .diagnostics) {
            model.presentedError = StudioReportClipboard.failureMessage
        }
    }
}
