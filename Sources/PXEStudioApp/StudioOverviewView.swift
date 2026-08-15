import Charts
import Foundation
import SwiftUI
import PXECore

struct StudioOverviewView: View {
    static let offlineStatusDetail = "Review preflight, then advertise only boot entries backed by current readiness evidence without replacing router DHCP."

    @Environment(StudioAppModel.self) private var model

    private let metricColumns = [GridItem(.adaptive(minimum: 160, maximum: 260), spacing: StudioSpacing.medium)]

    private var blockers: [StudioDiagnosticCheck] {
        model.snapshot.diagnostics.filter { $0.status == .failed || $0.status == .warning }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.xLarge) {
                StudioPageHeader(
                    title: "Overview",
                    subtitle: "Server readiness, active work, and recent network boots.",
                    symbol: StudioDestination.overview.symbol,
                    accessibilityIdentifier: "screen.overview"
                )

                operationalStatus

                testBootPanel

                if let blocker = blockers.first {
                    StudioNotice(
                        title: blocker.title,
                        detail: blocker.remediation ?? blocker.detail,
                        symbol: blocker.status == .failed ? "xmark.octagon.fill" : "exclamationmark.triangle.fill",
                        tint: StudioPalette.diagnosticColor(blocker.status),
                        actionTitle: "Open Diagnostics"
                    ) { model.destination = .diagnostics }
                }

                LazyVGrid(columns: metricColumns, alignment: .leading, spacing: StudioSpacing.medium) {
                    StudioMetricCard(
                        title: "Ready images",
                        value: "\(model.readyImageCount)",
                        detail: "\(model.snapshot.images.count) total in library",
                        symbol: "square.stack.3d.up.fill",
                        tint: StudioPalette.indigo
                    )
                    StudioMetricCard(
                        title: "Active clients",
                        value: model.presentedActiveSessionCountText,
                        detail: sessionMetricDetail,
                        symbol: "laptopcomputer.and.arrow.down",
                        tint: evidenceTint(
                            model.presentedSessionTelemetryAvailability,
                            current: StudioPalette.cyan
                        )
                    )
                    StudioMetricCard(
                        title: model.presentedThroughputTelemetryAvailability == .available
                            ? "Current throughput"
                            : "Throughput",
                        value: currentThroughput,
                        detail: activeWorkDetail,
                        symbol: "arrow.up.arrow.down.circle.fill",
                        tint: evidenceTint(
                            model.presentedThroughputTelemetryAvailability,
                            current: StudioPalette.mint
                        )
                    )
                    StudioMetricCard(
                        title: "Managed storage",
                        value: ByteCountFormatter.string(fromByteCount: model.snapshot.libraryBytes, countStyle: .file),
                        detail: "Original media + boot assets",
                        symbol: "externaldrive.fill",
                        tint: StudioPalette.amber
                    )
                }

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: StudioSpacing.large) {
                        throughputGroup.frame(minWidth: 420, maxWidth: .infinity)
                        activeSessionsGroup.frame(width: 340)
                    }
                    VStack(alignment: .leading, spacing: StudioSpacing.large) {
                        throughputGroup
                        activeSessionsGroup
                    }
                }

                recentBoots
                recentActivity
            }
            .studioContentWidth()
            .padding(StudioSpacing.xLarge)
        }
    }

    private var currentThroughput: String {
        model.presentedCurrentThroughputText
    }

    private var sessionMetricDetail: String {
        switch model.presentedSessionTelemetryAvailability {
        case .available: return model.isConfirmedOnline ? "Live PXE sessions" : "Last authoritative session snapshot"
        case .stale: return "Last session observation is stale"
        case .unavailable: return "Client-session evidence unavailable"
        }
    }

    private var activeWorkDetail: String {
        switch model.presentedActiveTransferTelemetryAvailability {
        case .stale:
            return "Last active-work observation is stale"
        case .unavailable:
            return model.snapshot.activeTransferTelemetryMessage ?? "Active operations unavailable"
        case .available:
            guard let activeWorkCount = model.presentedActiveWorkCount else {
                return model.snapshot.activeTransferTelemetryMessage ?? "Active operations unavailable"
            }
            return activeWorkCount == 1 ? "1 active operation" : "\(activeWorkCount) active operations"
        }
    }

    private func evidenceTint(
        _ availability: StudioObservationAvailability,
        current: Color
    ) -> Color {
        switch availability {
        case .available: current
        case .stale: StudioPalette.amber
        case .unavailable: .secondary
        }
    }

    private var operationalStatus: some View {
        StudioCard(padding: StudioSpacing.xLarge) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: StudioSpacing.xLarge) {
                    serverSummary
                    Spacer(minLength: StudioSpacing.large)
                    if model.isConfirmedOnline, model.presentedSessionTelemetryAvailability == .available {
                        StudioNetworkConstellation(sessions: model.snapshot.activeSessions)
                            .frame(width: 260, height: 128)
                    } else if model.isConfirmedOnline {
                        unavailableSessionSummary.frame(width: 260)
                    } else {
                        preflightSummary.frame(width: 260)
                    }
                }

                VStack(alignment: .leading, spacing: StudioSpacing.large) {
                    serverSummary
                    Divider()
                    if model.isConfirmedOnline, model.presentedSessionTelemetryAvailability == .available {
                        StudioNetworkConstellation(sessions: model.snapshot.activeSessions).frame(height: 128)
                    } else if model.isConfirmedOnline {
                        unavailableSessionSummary
                    } else {
                        preflightSummary
                    }
                }
            }
        }
    }

    /// App-native PXE test client: one click boots a QEMU client against the
    /// published menu - no terminal commands. The window opens on screen and
    /// the serial stream is shown live.
    @State private var testBootFirmware: PXECore.FirmwareMode = .uefiX64
    @State private var testBootDiskMB: Int = 65_536
    @State private var testBootSheetPresented = false

    private var testBootPanel: some View {
        StudioCard(padding: StudioSpacing.xLarge) {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                HStack {
                    Label("Test boot", systemImage: "laptopcomputer.and.arrow.down")
                        .font(StudioTypography.groupTitle)
                    Spacer()
                    if let status = model.testClientStatus, status.running {
                        Button("Stop") {
                            Task { await model.stopTestBoot() }
                        }
                        .buttonStyle(.bordered)
                    } else {
                        Button("Test Boot…") {
                            testBootSheetPresented = true
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.readyImageCount == 0)
                    }
                }
                if let status = model.testClientStatus, status.running {
                    Label("QEMU client running\(status.evidenceRoot.map { " - \($0)" } ?? "")", systemImage: "play.circle.fill")
                        .font(StudioTypography.caption)
                    if !status.serialTail.isEmpty {
                        ScrollView {
                            Text(status.serialTail)
                                .font(.system(.caption, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                        .frame(maxHeight: 220)
                        .background(StudioPalette.workspacePanel.opacity(0.6))
                        .clipShape(RoundedRectangle(cornerRadius: StudioSpacing.medium))
                    }
                } else {
                    Text("Boot a QEMU PXE client against the published menu. The client window opens on screen; firmware, disk, and presentation are configurable.")
                        .font(StudioTypography.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .sheet(isPresented: $testBootSheetPresented) {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                Text("Test boot").font(.title2.bold())
                Picker("Firmware", selection: $testBootFirmware) {
                    Text("UEFI (OVMF)").tag(PXECore.FirmwareMode.uefiX64)
                    Text("Legacy BIOS (SeaBIOS)").tag(PXECore.FirmwareMode.legacyBIOS)
                }
                .pickerStyle(.segmented)
                Toggle("64 GB install disk", isOn: Binding(
                    get: { testBootDiskMB > 0 },
                    set: { testBootDiskMB = $0 ? 65_536 : 0 }
                ))
                HStack {
                    Button("Cancel") { testBootSheetPresented = false }
                        .buttonStyle(.bordered)
                    Spacer()
                    Button("Launch") {
                        testBootSheetPresented = false
                        let firmware = testBootFirmware
                        let disk = testBootDiskMB
                        Task { await model.launchTestBoot(firmware: firmware, diskMegabytes: disk, displayCocoa: true) }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(StudioSpacing.xLarge)
            .frame(minWidth: 420)
        }
    }

    private var unavailableSessionSummary: some View {
        let isStale = model.presentedSessionTelemetryAvailability == .stale
        return VStack(alignment: .leading, spacing: StudioSpacing.small) {
            Label(
                isStale ? "Session telemetry stale" : "Session telemetry unavailable",
                systemImage: isStale ? "clock.badge.exclamationmark" : "questionmark.circle"
            )
                .font(StudioTypography.groupTitle)
            Text(isStale
                ? "Refresh the service state before relying on retained client-session evidence."
                : "PXEase does not report zero clients until the daemon has an authoritative session event pipeline.")
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var serverSummary: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.medium) {
            StudioStatusPill(
                text: model.shellStatus.title,
                symbol: model.shellStatus.symbol,
                color: StudioPalette.shellStatusColor(model.shellStatus)
            )
            VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                Text(statusHeadline).font(.title3.weight(.semibold))
                Text(statusDetail)
                    .font(StudioTypography.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 560, alignment: .leading)
            }
            Label(model.snapshot.interfaceLabel, systemImage: "cable.connector")
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var preflightSummary: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            Text("Preflight").font(StudioTypography.groupTitle)
            StudioPropertyRow(title: "Interface", value: model.snapshot.interfaceLabel)
            StudioPropertyRow(title: "Ready media", value: "\(model.readyImageCount)")
            StudioPropertyRow(
                title: "Checks",
                value: model.preflightState == .needsAttention
                    ? "\(blockers.count) need attention"
                    : model.preflightState.title
            )
            Button("Run Diagnostics") {
                model.destination = .diagnostics
                model.runDiagnostics()
            }
            .disabled(!model.canRunDiagnostics)
        }
    }

    private var statusHeadline: String {
        switch model.shellStatus {
        case .disconnected: "Privileged service disconnected"
        case .stale: "Server evidence is stale"
        case .offline: "Ready when the wired network is"
        case .starting: "Validating and starting services"
        case .online: "The boot network is online"
        case .stopping: "Closing services safely"
        case .attention: "A service needs attention"
        }
    }

    private var statusDetail: String {
        switch model.shellStatus {
        case .disconnected:
            "PXEase cannot confirm listener, work, or cleanup state. Reconnect the helper before starting services."
        case .stale:
            "Last-known values remain visible for context, but commands that require current state stay unavailable until refresh succeeds."
        case .offline: Self.offlineStatusDetail
        case .starting: model.lastCommandLabel ?? "PXEase is checking the interface, ports, and service dependencies."
        case .online: "Serving validated boot assets on \(model.snapshot.serverAddress) through \(model.snapshot.interfaceLabel)."
        case .stopping: "Listeners and temporary shares are being closed."
        case .attention: "Open Diagnostics for evidence and safe remediation before retrying."
        }
    }

    private var throughputGroup: some View {
        StudioCard {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                StudioSectionHeader("Network throughput", subtitle: throughputSubtitle)
                if model.presentedThroughputTelemetryAvailability != .unavailable,
                   !model.snapshot.throughput.isEmpty {
                    if model.presentedThroughputTelemetryAvailability == .stale {
                        Label("Last rate observation is stale", systemImage: "clock.badge.exclamationmark")
                            .font(StudioTypography.caption)
                            .foregroundStyle(StudioPalette.amber)
                    }
                    Chart(model.snapshot.throughput) { point in
                        AreaMark(
                            x: .value("Time", point.date),
                            y: .value("Megabytes per second", point.megabytesPerSecond)
                        )
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(
                            .linearGradient(
                                colors: [StudioPalette.cyan.opacity(0.24), StudioPalette.indigo.opacity(0.015)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        LineMark(
                            x: .value("Time", point.date),
                            y: .value("Megabytes per second", point.megabytesPerSecond)
                        )
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(StudioPalette.cyan)
                    }
                    .chartXAxis(.hidden)
                    .chartYAxis {
                        AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                            AxisGridLine().foregroundStyle(Color.primary.opacity(0.06))
                            AxisValueLabel {
                                if let rate = value.as(Double.self) {
                                    Text("\(rate, specifier: "%.0f")").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .frame(height: 130)
                    .accessibilityLabel("Network throughput chart")
                    .accessibilityValue(
                        model.presentedThroughputTelemetryAvailability == .stale
                            ? "Stale retained transfer-rate history"
                            : currentThroughput
                    )
                } else {
                    Text(throughputUnavailableDetail)
                        .font(StudioTypography.body)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 130, alignment: .center)
                }
            }
        }
    }

    private var throughputSubtitle: String {
        switch model.presentedThroughputTelemetryAvailability {
        case .available: "Last three minutes · HTTP boot assets"
        case .stale: "Retained HTTP boot-asset history"
        case .unavailable: "Current transfer-rate evidence unavailable"
        }
    }

    private var throughputUnavailableDetail: String {
        switch model.presentedThroughputTelemetryAvailability {
        case .available, .unavailable:
            model.snapshot.throughputTelemetryMessage
                ?? "No authoritative transfer-rate observation is available."
        case .stale:
            "The last transfer-rate observation is stale. Refresh before relying on it."
        }
    }

    private var activeSessionsGroup: some View {
        StudioCard {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                StudioSectionHeader("Active clients", subtitle: model.isConfirmedOnline ? "Current network boot sessions" : model.shellStatus.title)
                if model.presentedSessionTelemetryAvailability == .unavailable {
                    StudioEmptyState(
                        symbol: "questionmark.circle",
                        title: "Session telemetry unavailable",
                        detail: model.snapshot.sessionTelemetryMessage
                            ?? "No authoritative client-session observation is available."
                    )
                    .frame(minHeight: 130)
                } else if model.presentedSessionTelemetryAvailability == .stale {
                    StudioEmptyState(
                        symbol: "clock.badge.exclamationmark",
                        title: "Session telemetry is stale",
                        detail: "Reconnect to the helper before relying on cached client-session evidence."
                    )
                    .frame(minHeight: 130)
                } else if model.snapshot.activeSessions.isEmpty {
                    StudioEmptyState(
                        symbol: "laptopcomputer.slash",
                        title: "No active clients",
                        detail: model.isConfirmedOnline ? "Waiting for a device to request network boot." : "Start the server to discover clients."
                    )
                    .frame(minHeight: 130)
                } else {
                    ForEach(model.snapshot.activeSessions.prefix(4)) { session in
                        Button {
                            model.selectedSessionID = session.id
                            model.destination = .devices
                            model.isInspectorPresented = true
                        } label: {
                            HStack(spacing: StudioSpacing.small) {
                                Image(systemName: session.stage.symbol)
                                    .foregroundStyle(StudioPalette.sessionColor(session.stage))
                                    .frame(width: 18)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(session.deviceName).font(StudioTypography.groupTitle)
                                    Text(session.stage.rawValue).font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let bytesPerSecond = session.bytesPerSecond, bytesPerSecond > 0 {
                                    Text(session.formattedRate).font(.caption2.monospacedDigit()).foregroundStyle(StudioPalette.cyan)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var recentBoots: some View {
        StudioCard {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                StudioSectionHeader("Recent boots", subtitle: "Latest completed or failed client sessions", actionTitle: "View sessions") {
                    model.destination = .devices
                }
                let completed = model.snapshot.sessions.filter { $0.stage == .complete || $0.stage == .failed }
                if model.presentedSessionTelemetryAvailability == .unavailable {
                    Text(model.snapshot.sessionTelemetryMessage
                        ?? "No authoritative client-session history is available.")
                        .font(StudioTypography.body)
                        .foregroundStyle(.secondary)
                } else if model.presentedSessionTelemetryAvailability == .stale {
                    Text("Boot history is stale. Reconnect to the helper before relying on cached session evidence.")
                        .font(StudioTypography.body)
                        .foregroundStyle(.secondary)
                } else if completed.isEmpty {
                    Text("No completed boots have been reported in this session.")
                        .font(StudioTypography.body)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(completed.prefix(4)) { session in
                        HStack(spacing: StudioSpacing.medium) {
                            Label(session.deviceName, systemImage: session.stage.symbol)
                                .font(StudioTypography.groupTitle)
                                .foregroundStyle(StudioPalette.sessionColor(session.stage))
                            Text(session.imageName).font(StudioTypography.caption).foregroundStyle(.secondary)
                            Spacer()
                            Text(session.lastSeen.formatted(date: .omitted, time: .shortened))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private var recentActivity: some View {
        StudioCard {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                StudioSectionHeader("Recent activity", subtitle: "Important server and library events", actionTitle: "View all") {
                    model.destination = .activity
                }
                if model.snapshot.activity.isEmpty {
                    Text("No activity has been reported in this session.")
                        .font(StudioTypography.body)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.snapshot.activity.prefix(4)) { event in
                        HStack(spacing: StudioSpacing.medium) {
                            Image(systemName: event.symbol)
                                .foregroundStyle(StudioPalette.activityColor(event.level))
                                .frame(width: 20)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(event.title).font(StudioTypography.groupTitle)
                                Text(event.detail).font(StudioTypography.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Text(event.date.formatted(date: .omitted, time: .shortened))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}

private struct StudioNetworkConstellation: View {
    let sessions: [StudioClientSession]

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let radius = min(size.width, size.height) * 0.38
            let visibleSessions = Array(sessions.prefix(6))

            for (index, session) in visibleSessions.enumerated() {
                let angle = (Double(index) / Double(max(1, visibleSessions.count))) * Double.pi * 2 - Double.pi / 2
                let node = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
                var path = Path()
                path.move(to: center)
                path.addLine(to: node)
                context.stroke(path, with: .color(StudioPalette.cyan.opacity(0.25)), lineWidth: 1)
                let color = StudioPalette.sessionColor(session.stage)
                context.fill(Path(ellipseIn: CGRect(x: node.x - 7, y: node.y - 7, width: 14, height: 14)), with: .color(color.opacity(0.16)))
                context.stroke(Path(ellipseIn: CGRect(x: node.x - 4, y: node.y - 4, width: 8, height: 8)), with: .color(color), lineWidth: 1.5)
            }

            context.fill(Path(ellipseIn: CGRect(x: center.x - 24, y: center.y - 24, width: 48, height: 48)), with: .color(StudioPalette.indigo.opacity(0.13)))
            context.stroke(Path(ellipseIn: CGRect(x: center.x - 19, y: center.y - 19, width: 38, height: 38)), with: .color(StudioPalette.cyan.opacity(0.72)), lineWidth: 1.5)
            context.draw(Text("PXE").font(.caption.bold()).foregroundStyle(StudioPalette.cyan), at: center)
        }
        .overlay(alignment: .bottomTrailing) {
            Text(sessions.isEmpty ? "AWAITING CLIENTS" : "\(sessions.count) ACTIVE")
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .tracking(1)
                .foregroundStyle(.tertiary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Network topology")
        .accessibilityValue(sessions.isEmpty ? "Server online, awaiting clients" : "Server connected to \(sessions.count) active clients")
    }
}
