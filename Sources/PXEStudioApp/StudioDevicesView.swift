import AppKit
import PXECore
import SwiftUI

struct StudioDevicesView: View {
    @Environment(StudioAppModel.self) private var model
    @State private var searchQuery = ""
    @State private var filter: SessionFilter = .all

    private enum SessionFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case active = "Active"
        case completed = "Completed"
        case failed = "Failed"

        var id: String { rawValue }
    }

    private var sessions: [StudioClientSession] {
        model.snapshot.sessions.filter { session in
            let matchesSearch = searchQuery.isEmpty
                || session.deviceName.localizedCaseInsensitiveContains(searchQuery)
                || session.macAddress.localizedCaseInsensitiveContains(searchQuery)
                || session.ipAddress.localizedCaseInsensitiveContains(searchQuery)
                || session.imageName.localizedCaseInsensitiveContains(searchQuery)
            let matchesFilter: Bool
            switch filter {
            case .all: matchesFilter = true
            case .active: matchesFilter = session.isActive
            case .completed: matchesFilter = session.stage == .complete
            case .failed: matchesFilter = session.stage == .failed
            }
            return matchesSearch && matchesFilter
        }
    }

    var body: some View {
        @Bindable var model = model

        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                StudioPageHeader(
                    title: "Devices & Sessions",
                    subtitle: "Follow every client from firmware discovery to installer handoff.",
                    symbol: StudioDestination.devices.symbol,
                    accessibilityIdentifier: "screen.devices"
                )

                if model.snapshot.sessions.isEmpty {
                    sessionStatusPill
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: StudioSpacing.small) {
                            segmentedFilter
                            Spacer(minLength: StudioSpacing.medium)
                            sessionStatusPill
                        }
                        HStack(spacing: StudioSpacing.small) {
                            compactFilter
                            Spacer(minLength: StudioSpacing.small)
                            sessionStatusPill
                        }
                    }
                }

                if !model.isConfirmedOnline {
                    StudioNotice(
                        title: model.shellStatus.title,
                        detail: model.presentedSessionTelemetryAvailability == .unavailable
                            ? (model.snapshot.sessionTelemetryMessage ?? "No authoritative client-session history is available.")
                            : "The last authoritative session observation remains available as stale history.",
                        symbol: model.shellStatus.symbol,
                        tint: model.shellStatus == .disconnected
                            ? StudioPalette.rose
                            : StudioPalette.indigo
                    )
                }
            }
            .padding(StudioSpacing.xLarge)

            if model.snapshot.sessions.isEmpty {
                ScrollView {
                    StudioEmptyState(
                        symbol: "laptopcomputer.slash",
                        title: emptyStateTitle,
                        detail: emptyStateDetail
                    )
                    .frame(maxWidth: .infinity, alignment: .top)
                    .accessibilityIdentifier("devices.emptyState")
                    .padding(.horizontal, StudioSpacing.xLarge)
                    .padding(.bottom, StudioSpacing.xLarge)
                }
                .accessibilityIdentifier("devices.emptyStateScroller")
            } else {
                Table(sessions, selection: $model.selectedSessionID) {
                    TableColumn("Device") { session in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(session.deviceName).font(StudioTypography.groupTitle)
                            Text("\(session.macAddress) · \(session.ipAddress)")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                            Text("\(session.firmware) · \(session.architecture)")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .width(min: 170, ideal: 220)

                    TableColumn("Profile / Image") { session in
                        Text(session.imageName).font(StudioTypography.caption).lineLimit(2)
                    }
                    .width(min: 125, ideal: 170)

                    TableColumn("Stage") { session in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(session.stage.rawValue)
                                .font(StudioTypography.caption)
                                .foregroundStyle(StudioPalette.sessionColor(session.stage))
                            Text(resultText(session)).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .width(min: 90, ideal: 110)

                    TableColumn("Transfer") { session in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(session.bytesPerSecond.map { $0 > 0 ? session.formattedRate : "No transfer" } ?? "Unavailable")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle((session.bytesPerSecond ?? 0) > 0 ? StudioPalette.cyan : Color.secondary)
                            Text(formatElapsed(from: session.startedAt, to: session.lastSeen))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .width(min: 90, ideal: 105)

                    TableColumn("Last seen") { session in
                        Text(session.lastSeen.formatted(date: .omitted, time: .shortened))
                            .font(.caption.monospacedDigit())
                    }
                    .width(min: 72, ideal: 85)
                }
                .overlay(alignment: .top) {
                    if sessions.isEmpty {
                        StudioEmptyState(
                            symbol: "line.3.horizontal.decrease.circle",
                            title: emptyStateTitle,
                            detail: emptyStateDetail
                        )
                        .padding(.top, StudioSpacing.section)
                    }
                }
                .contextMenu {
                    if let session = model.selectedSession {
                        Button("Copy Session Summary", systemImage: "doc.on.doc") { copySummary(session) }
                        Button("Show in Inspector", systemImage: "sidebar.trailing") {
                            model.isInspectorPresented = true
                        }
                        .disabled(!model.canPresentInspector)
                    }
                }
                .padding(.horizontal, StudioSpacing.xLarge)
                .padding(.bottom, StudioSpacing.xLarge)
            }
        }
        .searchable(text: $searchQuery, placement: .toolbar, prompt: "Search device, MAC, IP, or image")
    }

    private var segmentedFilter: some View {
        Picker("Session filter", selection: $filter) {
            ForEach(SessionFilter.allCases) { option in Text(option.rawValue).tag(option) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: 300)
        .accessibilityLabel("Session filter")
    }

    private var compactFilter: some View {
        Picker("Session filter", selection: $filter) {
            ForEach(SessionFilter.allCases) { option in Text(option.rawValue).tag(option) }
        }
        .pickerStyle(.menu)
        .accessibilityLabel("Session filter")
    }

    private var sessionStatusPill: some View {
        StudioStatusPill(
            text: sessionStatusText,
            symbol: model.presentedSessionTelemetryAvailability == .available
                ? "dot.radiowaves.left.and.right"
                : "questionmark.circle",
            color: model.presentedSessionTelemetryAvailability == .available
                ? StudioPalette.mint
                : .secondary
        )
    }

    private var emptyStateDetail: String {
        if model.presentedSessionTelemetryAvailability == .unavailable {
            return model.snapshot.sessionTelemetryMessage
                ?? "Missing session evidence is not presented as a zero count."
        }
        if model.presentedSessionTelemetryAvailability == .stale {
            return "The cached session observation is stale. Reconnect to the helper before relying on it."
        }
        if !searchQuery.isEmpty || filter != .all {
            return "Clear the search or choose another session state."
        }
        return model.isConfirmedOnline
            ? "A client appears here as soon as its firmware requests network boot."
            : "Start the server, then choose Network Boot from a device on the same wired network."
    }

    private var emptyStateTitle: String {
        switch model.presentedSessionTelemetryAvailability {
        case .unavailable: "Session telemetry unavailable"
        case .stale: "Session telemetry stale"
        case .available: filter == .all ? "No sessions to show" : "No matching sessions"
        }
    }

    private var sessionStatusText: String {
        switch model.presentedSessionTelemetryAvailability {
        case .available: model.isConfirmedOnline ? "Observed" : "Last observed"
        case .stale: "Stale"
        case .unavailable: "Unavailable"
        }
    }

    private func resultText(_ session: StudioClientSession) -> String {
        if !session.isActive, ![.complete, .failed].contains(session.stage) {
            return "Ended"
        }
        return switch session.stage {
        case .complete: "Succeeded"
        case .failed: "Failed"
        default: "In progress"
        }
    }

    private func formatElapsed(from start: Date, to end: Date) -> String {
        let seconds = max(0, Int(end.timeIntervalSince(start)))
        return seconds >= 60 ? "\(seconds / 60)m \(seconds % 60)s" : "\(seconds)s"
    }

    private func copySummary(_ session: StudioClientSession) {
        let summary = [
            "Device: \(session.deviceName)",
            "Address: \(session.ipAddress)",
            "MAC: \(session.macAddress)",
            "Firmware: \(session.firmware) · \(session.architecture)",
            "Image: \(session.imageName)",
            "Stage: \(session.stage.rawValue)",
            "Last seen: \(session.lastSeen.formatted(date: .numeric, time: .standard))"
        ].joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(summary, forType: .string)
    }
}

struct StudioSessionInspector: View {
    @Environment(StudioAppModel.self) private var model
    let session: StudioClientSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                HStack(spacing: StudioSpacing.medium) {
                    Image(systemName: "laptopcomputer")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(StudioPalette.sessionColor(session.stage))
                        .frame(width: 40, height: 40)
                        .background(StudioPalette.sessionColor(session.stage).opacity(0.11), in: RoundedRectangle(cornerRadius: StudioRadius.group))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.deviceName).font(StudioTypography.sectionTitle)
                        Text(session.manufacturer).font(StudioTypography.caption).foregroundStyle(.secondary)
                    }
                }

                StudioStatusPill(
                    text: session.stage.rawValue,
                    symbol: session.stage.symbol,
                    color: StudioPalette.sessionColor(session.stage)
                )

                if session.stage == .failed {
                    StudioNotice(
                        title: "Boot failed",
                        detail: session.events.last?.message ?? "The service did not report failure evidence for this session.",
                        symbol: "xmark.octagon.fill",
                        tint: StudioPalette.rose,
                        actionTitle: "Diagnostics"
                    ) { model.destination = .diagnostics }
                }

                if let insight = session.failureInsight {
                    VStack(alignment: .leading, spacing: StudioSpacing.small) {
                        HStack(spacing: StudioSpacing.small) {
                            Image(systemName: "brain.head.profile")
                                .foregroundStyle(StudioPalette.interactiveTiffany)
                                .accessibilityHidden(true)
                            Text("Gemma diagnosis")
                                .font(StudioTypography.groupTitle)
                            Spacer()
                            Text("AI-suggested")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(StudioPalette.interactiveTiffany)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(StudioPalette.interactiveTiffany.opacity(0.12), in: Capsule())
                        }
                        Text("The on-device Gemma tier interpreted this session's failure evidence. It never changes session authority.")
                            .font(StudioTypography.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        StudioPropertyRow(
                            title: "Boot stage",
                            value: StudioSessionInsightPresentation.stageTitle(insight.stage)
                        )
                        if let failureClass = insight.failureClass, !failureClass.isEmpty {
                            StudioPropertyRow(title: "Failure class", value: failureClass)
                        }
                        if let probableCause = insight.probableCause, !probableCause.isEmpty {
                            StudioPropertyRow(title: "Likely cause", value: probableCause)
                        }
                        if let suggestion = insight.suggestion, !suggestion.isEmpty {
                            StudioPropertyRow(title: "Suggestion", value: suggestion)
                        }
                        if !insight.remediations.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Remediation").font(StudioTypography.caption).foregroundStyle(.secondary)
                                ForEach(Array(insight.remediations.enumerated()), id: \.offset) { _, remediation in
                                    Label(
                                        StudioSessionInsightPresentation.remediationTitle(remediation),
                                        systemImage: "wrench.and.screwdriver"
                                    )
                                    .font(StudioTypography.caption)
                                }
                            }
                        }
                        if let explanation = insight.explanation, !explanation.isEmpty {
                            StudioPropertyRow(title: "Explanation", value: explanation)
                        }
                    }
                    .padding(StudioSpacing.medium)
                    .background(
                        StudioPalette.interactiveTiffany.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: StudioRadius.group, style: .continuous)
                    )
                }

                if session.stage == .transferring {
                    VStack(alignment: .leading, spacing: StudioSpacing.small) {
                        HStack {
                            Text("Transfer progress").font(StudioTypography.caption).foregroundStyle(.secondary)
                            Spacer()
                            if session.bytesTransferred > 0 {
                                Text(ByteCountFormatter.string(fromByteCount: session.bytesTransferred, countStyle: .file))
                                    .font(.caption.monospacedDigit())
                            }
                        }
                        if let bytesPerSecond = session.bytesPerSecond, bytesPerSecond > 0 {
                            ProgressView(value: session.progress).tint(StudioPalette.cyan)
                        } else {
                            ProgressView().tint(StudioPalette.cyan)
                        }
                        Text(session.bytesPerSecond.map { $0 > 0 ? session.formattedRate : "No active transfer" } ?? "Per-device rate unavailable")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(StudioPalette.cyan)
                    }
                }

                Divider()
                StudioPropertyRow(title: "IP address", value: session.ipAddress, monospaced: true)
                StudioPropertyRow(title: "MAC address", value: session.macAddress, monospaced: true)
                StudioPropertyRow(title: "Firmware", value: session.firmware)
                StudioPropertyRow(title: "Architecture", value: session.architecture)
                StudioPropertyRow(title: "Boot image", value: session.imageName)
                StudioPropertyRow(title: "Started", value: session.startedAt.formatted(date: .omitted, time: .standard), monospaced: true)
                StudioPropertyRow(title: "Last seen", value: session.lastSeen.formatted(date: .omitted, time: .standard), monospaced: true)

                Divider()
                Text("Session timeline").font(StudioTypography.sectionTitle)
                if session.events.isEmpty {
                    Text("No detailed events have been reported for this session.")
                        .font(StudioTypography.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(session.events.enumerated()), id: \.element.id) { index, event in
                    HStack(alignment: .top, spacing: StudioSpacing.small) {
                        VStack(spacing: 0) {
                            Image(systemName: event.stage.symbol).foregroundStyle(StudioPalette.sessionColor(event.stage))
                            if index < session.events.count - 1 {
                                Rectangle().fill(StudioPalette.sessionColor(event.stage).opacity(0.25)).frame(width: 1, height: 24)
                            }
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.message).font(StudioTypography.caption)
                            Text(event.date.formatted(date: .omitted, time: .standard))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .accessibilityElement(children: .combine)
                }

                Button("Copy Session Summary", systemImage: "doc.on.doc") { copySummary() }
            }
            .padding(StudioSpacing.xLarge)
        }
    }

    private func copySummary() {
        let events = session.events.map { "[\($0.date.formatted(date: .omitted, time: .standard))] \($0.stage.rawValue): \($0.message)" }
        let summary = ([
            "Device: \(session.deviceName)",
            "IP: \(session.ipAddress)",
            "MAC: \(session.macAddress)",
            "Firmware: \(session.firmware) · \(session.architecture)",
            "Image: \(session.imageName)",
            "Stage: \(session.stage.rawValue)"
        ] + events).joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(summary, forType: .string)
    }
}

/// Presentation mapping for the structured Gemma boot-failure diagnosis.
/// AI-suggested; the deterministic session record stays authoritative.
enum StudioSessionInsightPresentation {
    static func stageTitle(_ stage: PXECore.GemmaBootStage) -> String {
        switch stage {
        case .unknown: "Unknown stage"
        case .dhcp: "DHCP"
        case .tftp: "TFTP"
        case .http: "HTTP"
        case .ipxeScript: "iPXE script"
        case .kernelFetch: "Kernel fetch"
        case .initrdFetch: "Initrd fetch"
        case .kernelHandoff: "Kernel handoff"
        case .initramfs: "Initramfs"
        case .rootfsDiscovery: "Rootfs discovery"
        case .installerStage: "Installer stage"
        case .postInstallReboot: "Post-install reboot"
        }
    }

    static func remediationTitle(_ remediation: PXECore.GemmaRankedRemediation) -> String {
        let confidence = remediation.confidence.formatted(.percent.precision(.fractionLength(0)))
        return "\(remediation.description) · \(confidence)"
    }
}
