import AppKit
import SwiftUI

struct StudioActivityView: View {
    @Environment(StudioAppModel.self) private var model
    @State private var filter: ActivityFilter = .all
    @State private var searchQuery = ""
    @State private var isPaused = false
    @State private var followsNewest = true
    @State private var pausedEvents: [StudioActivityEvent] = []

    private enum ActivityFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case info = "Info"
        case success = "Success"
        case notable = "Warnings & errors"
        case transfers = "Transfers"

        var id: String { rawValue }
    }

    private var sourceEvents: [StudioActivityEvent] {
        isPaused ? pausedEvents : model.snapshot.activity
    }

    private var events: [StudioActivityEvent] {
        sourceEvents.filter { event in
            let searchMatch = searchQuery.isEmpty
                || event.title.localizedCaseInsensitiveContains(searchQuery)
                || event.detail.localizedCaseInsensitiveContains(searchQuery)
            let filterMatch: Bool
            switch filter {
            case .all: filterMatch = true
            case .info: filterMatch = event.level == .info
            case .success: filterMatch = event.level == .success
            case .notable: filterMatch = event.level == .warning || event.level == .error
            case .transfers:
                filterMatch = event.title.localizedCaseInsensitiveContains("transfer")
                    || event.detail.localizedCaseInsensitiveContains("image")
                    || event.title.localizedCaseInsensitiveContains("import")
            }
            return searchMatch && filterMatch
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                StudioPageHeader(
                    title: "Activity",
                    subtitle: "A searchable record of server, library, and diagnostic events.",
                    symbol: StudioDestination.activity.symbol,
                    accessibilityIdentifier: "screen.activity"
                )

                HStack(spacing: StudioSpacing.small) {
                    Picker("Activity filter", selection: $filter) {
                        ForEach(ActivityFilter.allCases) { option in Text(option.rawValue).tag(option) }
                    }
                    .frame(width: 190)

                    Toggle("Pause updates", isOn: $isPaused)
                        .toggleStyle(.button)
                        .onChange(of: isPaused) { _, paused in
                            if paused { pausedEvents = model.snapshot.activity }
                        }

                    Toggle("Follow newest", isOn: $followsNewest)
                        .toggleStyle(.button)

                    Spacer()

                    StudioStatusPill(
                        text: isPaused ? "Paused" : "Durable replay",
                        symbol: isPaused ? "pause.circle.fill" : "list.bullet.rectangle",
                        color: isPaused ? StudioPalette.amber : StudioPalette.cyan
                    )

                    Button("Copy Report", systemImage: "doc.on.doc") { copyReport() }
                        .disabled(sourceEvents.isEmpty)
                }

                Text(followsNewest ? "Newest events remain visible when the snapshot changes." : "Scroll position is preserved when new events arrive.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding(StudioSpacing.xLarge)

            if events.isEmpty {
                StudioEmptyState(
                    symbol: "waveform.path.ecg.rectangle",
                    title: sourceEvents.isEmpty ? "No activity yet" : "No matching activity",
                    detail: sourceEvents.isEmpty
                        ? "Image imports, service lifecycle, sessions, and diagnostics will appear here."
                        : "Clear the search or choose another severity filter."
                )
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(events) { event in
                                activityRow(event)
                                    .id(event.id)
                                Divider().padding(.leading, 52)
                            }
                        }
                        .background(StudioSurfaceBackground(surface: .grouped))
                        .clipShape(RoundedRectangle(cornerRadius: StudioRadius.elevated, style: .continuous))
                        .padding(.horizontal, StudioSpacing.xLarge)
                        .padding(.bottom, StudioSpacing.xLarge)
                    }
                    .onChange(of: model.snapshot.revision) { _, _ in
                        guard followsNewest, !isPaused, let first = events.first else { return }
                        proxy.scrollTo(first.id, anchor: .top)
                    }
                }
            }
        }
        .searchable(text: $searchQuery, placement: .toolbar, prompt: "Search activity")
        .navigationTitle("Activity")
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
        .padding(.horizontal, StudioSpacing.large)
        .padding(.vertical, StudioSpacing.medium)
        .accessibilityElement(children: .combine)
        .contextMenu {
            Button("Copy Event", systemImage: "doc.on.doc") { copy(event) }
            Button("Copy Full Report", systemImage: "doc.on.doc.fill") { copyReport() }
        }
    }

    private func copy(_ event: StudioActivityEvent) {
        writeToPasteboard("[\(event.date.formatted(date: .numeric, time: .standard))] [\(event.level.rawValue)] \(event.title) — \(event.detail)")
    }

    private func copyReport() {
        let report = sourceEvents.map { event in
            "[\(event.date.formatted(date: .numeric, time: .standard))] [\(event.level.rawValue)] \(event.title) — \(event.detail)"
        }.joined(separator: "\n")
        writeToPasteboard(report)
    }

    private func writeToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

struct StudioDiagnosticsView: View {
    @Environment(StudioAppModel.self) private var model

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

    private var passedCount: Int {
        model.snapshot.diagnostics.filter { $0.status == .passed }.count
    }

    private var diagnosticsAreReady: Bool {
        model.preflightState == .passed
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.xLarge) {
                HStack(alignment: .top, spacing: StudioSpacing.large) {
                    StudioPageHeader(
                        title: "Diagnostics",
                        subtitle: "Resolve blockers before a client reaches them.",
                        symbol: StudioDestination.diagnostics.symbol,
                        accessibilityIdentifier: "screen.diagnostics"
                    )
                    Spacer()
                    Button("Copy Report", systemImage: "doc.on.doc") { copyReport() }
                        .disabled(model.snapshot.diagnostics.isEmpty)
                    Button {
                        model.runDiagnostics()
                    } label: {
                        if model.isDiagnosticsRunning {
                            Label("Running Checks…", systemImage: "clock.fill")
                        } else {
                            Label("Run All Checks", systemImage: "play.fill")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(StudioPalette.primaryAction)
                    .disabled(model.isDiagnosticsRunning)
                }

                summary

                if model.snapshot.diagnostics.isEmpty {
                    StudioCard {
                        StudioEmptyState(
                            symbol: "stethoscope",
                            title: "Preflight has not run",
                            detail: "Run all checks to inspect the selected interface, router DHCP, service ports, helper, firewall, and managed storage.",
                            actionTitle: "Run All Checks"
                        ) { model.runDiagnostics() }
                    }
                } else {
                    ForEach(DiagnosticGroup.allCases) { group in
                        let checks = model.snapshot.diagnostics.filter { $0.status == group.status }
                        if !checks.isEmpty {
                            diagnosticSection(group, checks: checks)
                        }
                    }
                }

                StudioNotice(
                    title: "Privacy by design",
                    detail: "Reports contain interface names, local addresses, port availability, and PXE Studio logs. They never include ISO contents or unrelated files.",
                    symbol: "lock.doc.fill",
                    tint: StudioPalette.cyan
                )
            }
            .studioContentWidth()
            .padding(StudioSpacing.xLarge)
        }
        .navigationTitle("Diagnostics")
    }

    private var summary: some View {
        StudioCard {
            HStack(spacing: StudioSpacing.large) {
                ZStack {
                    Circle().stroke(Color.primary.opacity(0.08), lineWidth: 7)
                    Circle()
                        .trim(from: 0, to: model.snapshot.diagnostics.isEmpty ? 0 : Double(passedCount) / Double(model.snapshot.diagnostics.count))
                        .stroke(summaryColor, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text(model.snapshot.diagnostics.isEmpty ? "—" : "\(passedCount)/\(model.snapshot.diagnostics.count)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                }
                .frame(width: 62, height: 62)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(passedCount) of \(model.snapshot.diagnostics.count) checks passed")

                VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                    Text(summaryTitle).font(StudioTypography.sectionTitle)
                    Text(summaryDetail).font(StudioTypography.body).foregroundStyle(.secondary)
                }
                Spacer()
                StudioStatusPill(text: summaryPill, symbol: summarySymbol, color: summaryColor)
            }
        }
    }

    private func diagnosticSection(_ group: DiagnosticGroup, checks: [StudioDiagnosticCheck]) -> some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            HStack {
                Text(group.rawValue).font(StudioTypography.sectionTitle)
                Text("\(checks.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
            }
            StudioCard(padding: 0) {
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
                if (check.id == "helper" || check.title.localizedCaseInsensitiveContains("privileged helper")),
                   check.status != .passed {
                    StudioHelperApprovalControl()
                }
            }
            Spacer(minLength: StudioSpacing.medium)
            Button("Copy", systemImage: "doc.on.doc") { copy(check) }
                .labelStyle(.iconOnly)
                .help("Copy this diagnostic result")
        }
        .padding(StudioSpacing.large)
        .accessibilityElement(children: .contain)
        .contextMenu { Button("Copy Diagnostic", systemImage: "doc.on.doc") { copy(check) } }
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
        return "Everything reported is ready"
    }

    private var summaryDetail: String {
        if model.preflightState == .unavailable {
            return "Reconnect the privileged helper before treating any retained check as current."
        }
        if model.preflightState == .stale {
            return "The helper or network configuration changed after these checks. Run them again."
        }
        if model.preflightState == .notRun { return "Run checks for the selected network configuration." }
        if diagnosticsAreReady { return "Every reported preflight check passed for the selected configuration." }
        return "Blocking and advisory results are ordered first with available evidence and remediation."
    }

    private var summaryPill: String {
        switch model.preflightState {
        case .unavailable: return "Unavailable"
        case .stale: return "Stale"
        case .notRun: return "Not checked"
        case .running: return "Checking"
        case .passed: return "Ready"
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
        let text = "[\(check.status.rawValue)] \(check.title): \(check.detail)" + (check.remediation.map { "\nRemediation: \($0)" } ?? "")
        writeToPasteboard(text)
    }

    private func copyReport() {
        writeToPasteboard(model.snapshot.diagnostics.sorted { $0.status.priority < $1.status.priority }.map { check in
            "[\(check.status.rawValue)] \(check.title): \(check.detail)" + (check.remediation.map { " | Remediation: \($0)" } ?? "")
        }.joined(separator: "\n"))
    }

    private func writeToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
