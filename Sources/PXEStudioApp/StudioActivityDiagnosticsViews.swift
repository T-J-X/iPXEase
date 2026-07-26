import AppKit
import SwiftUI

struct StudioActivityView: View {
    @Environment(StudioAppModel.self) private var model
    @State private var filter: ActivityFilter = .all
    @State private var searchQuery = ""

    private enum ActivityFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case notable = "Warnings & errors"
        case transfers = "Transfers"
        var id: String { rawValue }
    }

    private var events: [StudioActivityEvent] {
        model.snapshot.activity.filter { event in
            let searchMatch = searchQuery.isEmpty
                || event.title.localizedCaseInsensitiveContains(searchQuery)
                || event.detail.localizedCaseInsensitiveContains(searchQuery)
            let filterMatch: Bool
            switch filter {
            case .all: filterMatch = true
            case .notable: filterMatch = event.level == .warning || event.level == .error
            case .transfers: filterMatch = event.title.localizedCaseInsensitiveContains("transfer") || event.detail.localizedCaseInsensitiveContains("image")
            }
            return searchMatch && filterMatch
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                StudioPageHeader(
                    title: "Activity",
                    subtitle: "A searchable, human-readable record of server and library events.",
                    symbol: StudioDestination.activity.symbol
                )

                HStack(spacing: 12) {
                    TextField("Search activity", text: $searchQuery)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 300)
                    Picker("Activity filter", selection: $filter) {
                        ForEach(ActivityFilter.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    .frame(width: 190)
                    Spacer()
                    Button("Copy Report", systemImage: "doc.on.doc") { copyReport() }
                        .disabled(model.snapshot.activity.isEmpty)
                }
            }
            .padding(24)

            if events.isEmpty {
                StudioEmptyState(
                    symbol: "waveform.path.ecg.rectangle",
                    title: "No matching activity",
                    detail: "Events from image imports, service lifecycle, client sessions, and diagnostics will appear here."
                )
            } else {
                ScrollView {
                    StudioCard(padding: 0) {
                        LazyVStack(spacing: 0) {
                            ForEach(events) { event in
                                HStack(alignment: .top, spacing: 14) {
                                    ZStack {
                                        Circle().fill(StudioPalette.activityColor(event.level).opacity(0.12))
                                        Image(systemName: event.symbol)
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(StudioPalette.activityColor(event.level))
                                    }
                                    .frame(width: 34, height: 34)
                                    .accessibilityHidden(true)

                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(spacing: 8) {
                                            Text(event.title).font(.callout.weight(.semibold))
                                            Text(event.level.rawValue.uppercased())
                                                .font(.system(size: 8, weight: .bold))
                                                .tracking(0.8)
                                                .foregroundStyle(StudioPalette.activityColor(event.level))
                                        }
                                        Text(event.detail)
                                            .font(.callout)
                                            .foregroundStyle(.secondary)
                                            .textSelection(.enabled)
                                    }

                                    Spacer()

                                    Text(event.date, format: .dateTime.hour().minute().second())
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 17)
                                .padding(.vertical, 14)
                                .accessibilityElement(children: .combine)
                                Divider().padding(.leading, 65)
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                }
            }
        }
        .navigationTitle("Activity")
    }

    private func copyReport() {
        let report = model.snapshot.activity.map { event in
            "[\(event.date.formatted(date: .numeric, time: .standard))] [\(event.level.rawValue)] \(event.title) — \(event.detail)"
        }.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
    }
}

struct StudioDiagnosticsView: View {
    @Environment(StudioAppModel.self) private var model

    private var passedCount: Int {
        model.snapshot.diagnostics.filter { $0.status == .passed }.count
    }

    private var diagnosticsAreReady: Bool {
        !model.snapshot.diagnostics.isEmpty
            && model.snapshot.diagnostics.allSatisfy { $0.status == .passed }
    }

    private var diagnosticsAreRunning: Bool {
        model.snapshot.diagnostics.contains { $0.status == .running }
    }

    private var diagnosticsSummary: (title: String, detail: String, pill: String, symbol: String, color: Color) {
        if model.snapshot.diagnostics.isEmpty {
            return (
                "Preflight has not run",
                "Run all checks to inspect the selected interface, router DHCP, service ports, helper, firewall, and managed storage.",
                "Not checked", "questionmark.circle.fill", StudioPalette.amber
            )
        }
        if diagnosticsAreRunning {
            return ("Checking this Mac…", "PXE Studio is collecting read-only preflight results.", "Checking", "clock.fill", StudioPalette.cyan)
        }
        if diagnosticsAreReady {
            return ("Everything looks ready", "Every reported preflight check passed for the selected configuration.", "Ready", "checkmark.seal.fill", StudioPalette.mint)
        }
        let failed = model.snapshot.diagnostics.filter { $0.status == .failed }.count
        let warnings = model.snapshot.diagnostics.filter { $0.status == .warning }.count
        let title = failed > 0 ? "\(failed) check\(failed == 1 ? "" : "s") failed" : "\(warnings) item\(warnings == 1 ? "" : "s") need review"
        return (title, "Open the affected check below for its exact remediation before starting PXE services.", "Review", "exclamationmark.triangle.fill", StudioPalette.amber)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .top) {
                    StudioPageHeader(
                        title: "Diagnostics",
                        subtitle: "Find a network or permission problem before a client ever sees it.",
                        symbol: StudioDestination.diagnostics.symbol
                    )
                    Spacer()
                    Button {
                        model.runDiagnostics()
                    } label: {
                        if model.isPerformingCommand {
                            Label("Running Checks…", systemImage: "arrow.trianglehead.2.clockwise.rotate.90")
                        } else {
                            Label("Run All Checks", systemImage: "play.fill")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(StudioPalette.indigo)
                    .disabled(model.isPerformingCommand)
                }

                summaryCard

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 15)], spacing: 15) {
                    ForEach(model.snapshot.diagnostics) { check in
                        diagnosticCard(check)
                    }
                }

                StudioCard {
                    HStack(alignment: .top, spacing: 13) {
                        Image(systemName: "lock.doc.fill")
                            .font(.title2)
                            .foregroundStyle(StudioPalette.cyan)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Privacy by design").font(.headline)
                            Text("Diagnostic reports contain interface names, local addresses, port availability, and PXE Studio logs. They never include ISO contents or unrelated files from your Mac.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                    }
                }
            }
            .padding(24)
        }
        .navigationTitle("Diagnostics")
    }

    private var summaryCard: some View {
        let summary = diagnosticsSummary
        return StudioCard {
            HStack(spacing: 18) {
                ZStack {
                    Circle()
                        .stroke(Color.secondary.opacity(0.12), lineWidth: 7)
                    Circle()
                        .trim(from: 0, to: model.snapshot.diagnostics.isEmpty ? 0 : Double(passedCount) / Double(model.snapshot.diagnostics.count))
                        .stroke(StudioPalette.mint, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(passedCount)/\(model.snapshot.diagnostics.count)")
                        .font(.headline.monospacedDigit())
                }
                .frame(width: 72, height: 72)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(passedCount) of \(model.snapshot.diagnostics.count) checks passed")

                VStack(alignment: .leading, spacing: 5) {
                    Text(summary.title)
                        .font(.title3.weight(.semibold))
                    Text(summary.detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                StudioStatusPill(
                    text: summary.pill,
                    symbol: summary.symbol,
                    color: summary.color
                )
            }
        }
    }

    private func diagnosticCard(_ check: StudioDiagnosticCheck) -> some View {
        StudioCard {
            VStack(alignment: .leading, spacing: 13) {
                HStack(alignment: .top) {
                    Image(systemName: check.symbol)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(StudioPalette.diagnosticColor(check.status))
                        .frame(width: 42, height: 42)
                        .background(StudioPalette.diagnosticColor(check.status).opacity(0.11), in: RoundedRectangle(cornerRadius: 12))
                        .symbolEffect(.rotate, options: .repeat(.continuous), isActive: check.status == .running)
                        .accessibilityHidden(true)
                    Spacer()
                    StudioStatusPill(
                        text: check.status.rawValue,
                        symbol: statusSymbol(check.status),
                        color: StudioPalette.diagnosticColor(check.status)
                    )
                }

                Text(check.title).font(.headline)
                Text(check.detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let remediation = check.remediation {
                    Label(remediation, systemImage: "arrow.turn.down.right")
                        .font(.caption)
                        .foregroundStyle(StudioPalette.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func statusSymbol(_ status: StudioDiagnosticStatus) -> String {
        switch status {
        case .passed: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .failed: "xmark.octagon.fill"
        case .running: "arrow.trianglehead.2.clockwise.rotate.90"
        }
    }
}
