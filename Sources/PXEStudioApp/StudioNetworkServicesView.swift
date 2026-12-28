import SwiftUI

enum StudioNetworkWorkspaceLayoutPolicy {
    static let railWidth: CGFloat = 360
    static let columnSpacing = StudioSpacing.large
    static let horizontalPageInsets = StudioSpacing.xLarge * 2

    // The candidate's natural child width is the held (hysteresis) width.
    // While fit is false, an extra 24 points makes the workspace require the
    // strict 1,020-point detail threshold. Hiding the rail never shrinks this
    // footprint, so rendered layout and toolbar availability cannot disagree.
    static let primaryColumnWidth = StudioWorkspaceLayoutPolicy.minimumInspectorDetailWidth
        - StudioWorkspaceLayoutPolicy.inspectorHysteresisMargin
        - horizontalPageInsets
        - columnSpacing
        - railWidth

    static func wideContentMinimumWidth(inspectorFits: Bool) -> CGFloat {
        let detailThreshold = StudioWorkspaceLayoutPolicy.minimumInspectorDetailWidth
            - (inspectorFits ? StudioWorkspaceLayoutPolicy.inspectorHysteresisMargin : 0)
        return detailThreshold - horizontalPageInsets
    }
}

struct StudioNetworkServicesView: View {
    @Environment(StudioAppModel.self) private var model
    @State private var selectedDependencyID = "ProxyDHCP"

    var body: some View {
        let dependencySnapshot = dependencies

        GeometryReader { geometry in
            let availableWidth = max(0, geometry.size.width - StudioNetworkWorkspaceLayoutPolicy.horizontalPageInsets)
            let isWide = availableWidth >= StudioNetworkWorkspaceLayoutPolicy.wideContentMinimumWidth(
                inspectorFits: model.inspectorFitsCurrentWindow
            )
            ScrollViewReader { scrollProxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: StudioSpacing.large) {
                        StudioPageHeader(
                            title: "Network & Services",
                            subtitle: "Configure Ethernet, check readiness, and inspect each boot stage.",
                            symbol: StudioDestination.network.symbol,
                            accessibilityIdentifier: "screen.network"
                        )
                        workspace(dependencies: dependencySnapshot, availableWidth: availableWidth, isWide: isWide) {
                            scrollProxy.scrollTo("network.selectedDetails", anchor: .top)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(StudioSpacing.xLarge)
                }
            }
        }
    }

    private func workspace(
        dependencies: [ServiceDependency],
        availableWidth: CGFloat,
        isWide: Bool,
        onSelect: @escaping () -> Void
    ) -> some View {
        let presentsDetails = !isWide || model.isRightPanelVisibleInWorkspace
        let primaryWidth = availableWidth - (isWide && presentsDetails
            ? StudioNetworkWorkspaceLayoutPolicy.railWidth + StudioNetworkWorkspaceLayoutPolicy.columnSpacing
            : 0)
        let arrangement = isWide
            ? AnyLayout(HStackLayout(alignment: .top, spacing: StudioSpacing.large))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: StudioSpacing.large))

        // Both arrangements share this connection form and preflight card.
        // The native field editors retain identity when crossing the workspace
        // breakpoint; width continues to control only presentation.
        return arrangement {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                StudioNetworkConnectionCard(availableWidth: max(0, primaryWidth))
                StudioNetworkPreflightCard()
                if !isWide { StudioNetworkProxySafetyCard() }
                StudioNetworkDependencyList(
                    dependencies: dependencies,
                    selection: $selectedDependencyID,
                    onSelect: { if !isWide { onSelect() } }
                )
            }
            .frame(
                minWidth: isWide ? StudioNetworkWorkspaceLayoutPolicy.primaryColumnWidth : nil,
                maxWidth: .infinity,
                alignment: .topLeading
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(isWide ? "network.primary" : "network.primary.compact")

            if presentsDetails {
                VStack(alignment: .leading, spacing: StudioSpacing.large) {
                    StudioNetworkDependencyDetail(dependency: selectedDependency(in: dependencies))
                        .id("network.selectedDetails")
                    if isWide { StudioNetworkProxySafetyCard() }
                }
                .frame(width: isWide ? StudioNetworkWorkspaceLayoutPolicy.railWidth : nil, alignment: .leading)
                .frame(maxWidth: isWide ? nil : .infinity, alignment: .leading)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier(isWide ? "network.rail" : "network.details.compact")
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(isWide ? "network.layout.wide" : "network.layout.compact")
    }

    private func selectedDependency(in dependencies: [ServiceDependency]) -> ServiceDependency {
        dependencies.first(where: { $0.id == selectedDependencyID }) ?? dependencies[0]
    }

    private var dependencies: [ServiceDependency] {
        let serviceByKind = StudioServiceRows.presented(model.snapshot.services)
        let proxy = dependency(for: serviceByKind[.proxyDHCP], name: "ProxyDHCP", symbol: StudioServiceKind.proxyDHCP.symbol, impact: "Clients do not learn that IPXease exists.")
        let tftp = dependency(for: serviceByKind[.tftp], name: "TFTP", symbol: StudioServiceKind.tftp.symbol, impact: "Firmware cannot chainload iPXE.")
        let httpState = serviceByKind[.http]
        let ipxe = scriptDependency(for: httpState)
        let http = dependency(for: httpState, name: "HTTP", symbol: StudioServiceKind.http.symbol, impact: "Clients cannot download boot assets.")
        let smb = dependency(for: serviceByKind[.smb], name: "Windows SMB", symbol: StudioServiceKind.smb.symbol, impact: "Windows Setup media access may be interrupted.")
        return [proxy, tftp, ipxe, http, smb, clientDependency]
    }

    private func scriptDependency(for httpState: StudioServiceState?) -> ServiceDependency {
        let availability = model.presentedServiceAvailability(for: httpState)
        let scriptObserved = availability == .available
            && httpState?.isHealthy == true
            && httpState?.activeGeneration != nil

        let presentation: (status: String, symbol: String, tint: Color, evidence: String)
        switch availability {
        case .stale:
            presentation = (
                "Stale",
                "clock.badge.exclamationmark",
                StudioPalette.amber,
                "The retained publication-generation observation is stale. Refresh before relying on it."
            )
        case .unavailable:
            presentation = (
                "Unavailable",
                "questionmark.circle",
                .secondary,
                "Current publication-generation evidence is unavailable."
            )
        case .available:
            presentation = scriptObserved
                ? (
                    "Generation observed",
                    "checkmark.circle.fill",
                    StudioPalette.mint,
                    "HTTP is running with an explicitly reported active publication generation."
                )
                : (
                    "Not observed",
                    "questionmark.circle",
                    .secondary,
                    "Process health alone does not prove that a complete iPXE generation is active."
                )
        }

        return ServiceDependency(
            id: "ipxe",
            name: "iPXE script",
            symbol: "terminal",
            endpoint: "Delivered through HTTP",
            status: presentation.status,
            statusSymbol: presentation.symbol,
            tint: presentation.tint,
            evidence: presentation.evidence,
            metadata: availability == .available
                ? httpState?.activeGeneration.map { "Generation \($0)" }
                : nil,
            lastCheck: httpState?.observedAt?.formatted(date: .omitted, time: .standard) ?? "Unavailable",
            impact: scriptObserved ? nil : "Clients may not receive a complete validated boot menu."
        )
    }

    private var clientDependency: ServiceDependency {
        let availability = model.presentedSessionTelemetryAvailability
        let clientCount = availability == .available ? model.snapshot.activeSessionCount : nil

        let presentation: (status: String, symbol: String, tint: Color, evidence: String, impact: String?)
        switch availability {
        case .stale:
            presentation = (
                "Stale",
                "clock.badge.exclamationmark",
                StudioPalette.amber,
                "The retained client-session observation is stale. Refresh before relying on it.",
                "Current client activity cannot be confirmed."
            )
        case .unavailable:
            presentation = (
                "Unavailable",
                "questionmark.circle",
                .secondary,
                model.snapshot.sessionTelemetryMessage
                    ?? "Client-session telemetry is not available from the daemon.",
                "Current client activity cannot be confirmed."
            )
        case .available:
            if let clientCount {
                presentation = (
                    clientCount > 0 ? "\(clientCount) active" : "None observed",
                    clientCount > 0 ? "dot.radiowaves.left.and.right" : "circle",
                    clientCount > 0 ? StudioPalette.mint : .secondary,
                    clientCount > 0
                        ? "The authoritative session snapshot reports active clients."
                        : "The authoritative session snapshot reports no active clients.",
                    nil
                )
            } else {
                presentation = (
                    "Unavailable",
                    "questionmark.circle",
                    .secondary,
                    "Client-session telemetry is not available from the daemon.",
                    "Current client activity cannot be confirmed."
                )
            }
        }

        return ServiceDependency(
            id: "client",
            name: "Client",
            symbol: "laptopcomputer",
            endpoint: "Same layer-2 wired network",
            status: presentation.status,
            statusSymbol: presentation.symbol,
            tint: presentation.tint,
            evidence: presentation.evidence,
            metadata: nil,
            lastCheck: availability == .unavailable
                ? "Unavailable"
                : model.snapshot.generatedAt.formatted(date: .omitted, time: .standard),
            impact: presentation.impact
        )
    }

    private func dependency(
        for state: StudioServiceState?,
        name: String,
        symbol: String,
        impact: String
    ) -> ServiceDependency {
        let availability = model.presentedServiceAvailability(for: state)
        let health = state.map { model.presentedServiceHealth(for: $0) }
        let pendingSMB = health?.needsSMBRefresh == true
        let presentation = servicePresentation(state, availability: availability, health: health)
        let metadata: String? = availability == .available ? state.map { service in
            let pid = service.processIdentifier.map { "PID \($0)" } ?? "PID —"
            let generation = service.activeGeneration.map { "generation \($0)" } ?? "generation unavailable"
            let transition = service.lastTransitionAt.map { "transition \($0.formatted(date: .omitted, time: .standard))" }
            return [pid, generation, transition].compactMap { $0 }.joined(separator: " · ")
        } : nil
        let isCurrentHealthy = availability == .available && state?.isHealthy == true && !pendingSMB
        let isCurrentStopped = availability == .available && state?.lifecycle == .stopped
        return ServiceDependency(
            id: name,
            name: name,
            symbol: symbol,
            endpoint: state?.endpointSummary ?? "Bind endpoint unavailable",
            status: presentation.status,
            statusSymbol: presentation.symbol,
            tint: presentation.tint,
            evidence: serviceEvidenceDetail(state, availability: availability, health: health),
            metadata: metadata,
            lastCheck: state?.observedAt?.formatted(date: .omitted, time: .standard) ?? "Unavailable",
            impact: isCurrentHealthy || isCurrentStopped ? nil : impact
        )
    }

    private func servicePresentation(
        _ state: StudioServiceState?,
        availability: StudioObservationAvailability,
        health: StudioServiceHealthPresentation?
    ) -> (status: String, symbol: String, tint: Color) {
        guard let state else { return ("Unavailable", "questionmark.circle", .secondary) }
        if let health, health.needsSMBRefresh {
            return ("Check status", health.symbol, StudioPalette.amber)
        }
        switch availability {
        case .stale: return ("Stale", "clock.badge.exclamationmark", StudioPalette.amber)
        case .unavailable: return ("Unavailable", "questionmark.circle", .secondary)
        case .available:
            switch state.lifecycle {
            case .running: return ("Running", "checkmark.circle.fill", StudioPalette.mint)
            case .starting: return ("Starting", "ellipsis.circle.fill", StudioPalette.cyan)
            case .stopping: return ("Stopping", "stop.circle", StudioPalette.amber)
            case .failed: return ("Failed", "xmark.octagon.fill", StudioPalette.rose)
            case .stopped: return ("Stopped", "circle", .secondary)
            case .unavailable: return ("Unavailable", "questionmark.circle", .secondary)
            }
        }
    }

    private func serviceEvidenceDetail(
        _ state: StudioServiceState?,
        availability: StudioObservationAvailability,
        health: StudioServiceHealthPresentation?
    ) -> String {
        guard let state else { return "Not reported by the current service snapshot." }
        switch availability {
        case .available:
            return health?.value ?? "Refresh service status."
        case .stale:
            return "Stale — last observed \(state.observedAt?.formatted(date: .omitted, time: .standard) ?? "at an unknown time")"
        case .unavailable:
            return state.lastError ?? "Current service evidence is unavailable."
        }
    }

}

private struct ServiceDependency: Identifiable {
    let id: String
    let name: String
    let symbol: String
    let endpoint: String
    let status: String
    let statusSymbol: String
    let tint: Color
    let evidence: String
    let metadata: String?
    let lastCheck: String
    let impact: String?

    var purpose: String {
        switch id {
        case "ProxyDHCP": "Advertises network boot on this connection"
        case "TFTP": "Loads the first bootloader into client firmware"
        case "ipxe": "Provides the verified client boot menu"
        case "HTTP": "Delivers boot assets and image content"
        case "Windows SMB": "Provides Windows installer media access"
        case "Client": "Observes client boot progress on this network"
        default: endpoint
        }
    }

}


private struct StudioNetworkConnectionCard: View {
    @Environment(StudioAppModel.self) private var model
    let availableWidth: CGFloat

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                HStack(spacing: StudioSpacing.small) {
                    Image(systemName: "cable.connector")
                        .foregroundStyle(StudioPalette.cyan)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Wired connection").font(StudioTypography.groupTitle)
                        Text(selectedConnection)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer(minLength: StudioSpacing.small)
                    Button("Refresh", systemImage: "arrow.clockwise") {
                        model.refreshNetworkInterfaces()
                        model.reconcileServiceState()
                    }
                    .buttonStyle(.glass)
                    .help("Refresh local Ethernet interfaces and current service observations.")
                    .accessibilityIdentifier(StudioControlID.Network.refreshInterfaces)
                }

                if model.availableInterfaces.isEmpty {
                    Label("Connect Ethernet, then refresh to choose a wired interface.", systemImage: "cable.connector.slash")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    connectionFields
                }

                if model.shouldOfferServerStop {
                    Label(bindingLockDetail, systemImage: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("network.bindingLockReason")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("network.interface")
    }

    private var connectionFields: some View {
        // Match the connection card's actual inner proposal. One interface
        // picker and one address/port row remain hosted in either layout.
        let isHorizontal = availableWidth - 2 * StudioSpacing.large
            >= 180 + 140 + 84 + 2 * StudioSpacing.medium
        let arrangement = isHorizontal
            ? AnyLayout(HStackLayout(alignment: .top, spacing: StudioSpacing.medium))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: StudioSpacing.small))

        return arrangement {
            interfacePicker
                .frame(minWidth: isHorizontal ? 180 : nil, maxWidth: .infinity)
            HStack(alignment: .top, spacing: StudioSpacing.medium) {
                addressField.frame(width: isHorizontal ? 140 : nil)
                portField.frame(width: isHorizontal ? 84 : 100)
            }
            .frame(maxWidth: isHorizontal ? nil : .infinity, alignment: .leading)
        }
    }

    private var selectedConnection: String {
        let interface = model.interfaceName.isEmpty ? "No interface selected" : model.interfaceName
        let address = model.serverAddress.isEmpty ? "Address not configured" : model.serverAddress
        return "\(interface) · \(address) · \(model.isConfirmedOnline ? "Running binding" : "Selected locally")"
    }

    private var bindingLockDetail: String {
        let hasObservedRunningService = model.snapshot.services.contains {
            model.presentedServiceAvailability(for: $0) == .available
                && [.running, .starting, .stopping].contains($0.lifecycle)
        }
        if hasObservedRunningService {
            return "Stop PXE services before changing this connection."
        }
        return "Service status is unconfirmed. Refresh observations before changing this connection."
    }

    private var configurationAvailability: StudioControlAvailability {
        model.shouldOfferServerStop
            ? .disabled(bindingLockDetail)
            : .enabled("Change the wired connection and invalidate previous preflight checks.")
    }

    private var interfacePicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Interface").font(.caption).foregroundStyle(.secondary)
            Picker("Interface", selection: Binding(
                get: { model.interfaceName },
                set: { model.selectNetworkInterface($0) }
            )) {
                ForEach(model.availableInterfaces) { interface in
                    Text(interface.menuTitle).tag(interface.name)
                }
            }
            .labelsHidden()
            .studioControlAvailability(configurationAvailability)
            .accessibilityIdentifier(StudioControlID.Network.interface)
        }
    }

    private var addressField: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Server address").font(.caption).foregroundStyle(.secondary)
            TextField("IPv4 address", text: Binding(
                get: { model.serverAddress }, set: { model.serverAddress = $0 }
            ))
            .font(StudioTypography.networkData)
            .studioControlAvailability(configurationAvailability)
            .accessibilityIdentifier(StudioControlID.Network.address)
        }
    }

    private var portField: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("HTTP port").font(.caption).foregroundStyle(.secondary)
            TextField("Port", value: Binding(
                get: { model.httpPort }, set: { model.httpPort = $0 }
            ), format: .number.grouping(.never))
            .font(StudioTypography.networkData)
            .studioControlAvailability(configurationAvailability)
            .accessibilityIdentifier(StudioControlID.Network.httpPort)
        }
    }
}

private struct StudioNetworkPreflightCard: View {
    @Environment(StudioAppModel.self) private var model

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.small) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: StudioSpacing.small) {
                        title
                        Spacer(minLength: StudioSpacing.small)
                        actions
                    }
                    VStack(alignment: .leading, spacing: StudioSpacing.small) {
                        title
                        actions
                    }
                }
                Text(model.preflightState == .notRun
                     ? "Run checks for the selected connection before starting services."
                     : presentation.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !model.canRunDiagnostics, !model.isDiagnosticsRunning {
                    Text(model.diagnosticsActionHelp)
                        .font(.caption)
                        .foregroundStyle(StudioPalette.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !model.snapshot.diagnostics.isEmpty {
                    DisclosureGroup("Results · \(model.snapshot.diagnostics.count) checks") {
                        VStack(alignment: .leading, spacing: StudioSpacing.small) {
                            ForEach(model.snapshot.diagnostics.sorted { $0.status.priority < $1.status.priority }) { check in
                                HStack(spacing: StudioSpacing.small) {
                                    Image(systemName: check.status.symbol)
                                        .foregroundStyle(StudioPalette.diagnosticColor(check.status))
                                    Text(check.title).font(.caption)
                                    Spacer(minLength: StudioSpacing.small)
                                    Text(check.status.rawValue).font(.caption).foregroundStyle(.secondary)
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                        .padding(.top, StudioSpacing.small)
                    }
                    .font(.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("network.preflight")
    }

    private var presentation: (detail: String, symbol: String, tint: Color) {
        switch model.preflightState {
        case .notRun:
            ("Run checks for the selected connection before starting services.", "circle", .secondary)
        case .running:
            ("Checking the selected connection and service prerequisites…", "clock", StudioPalette.cyan)
        case .passed:
            ("All required checks passed for this configuration.", "checkmark.circle", StudioPalette.mint)
        case .stale:
            ("The connection or service state changed. Run checks again.", "clock.badge.exclamationmark", StudioPalette.amber)
        case .unavailable:
            ("Current preflight evidence is unavailable. Refresh service observations.", "questionmark.circle", .secondary)
        case .needsAttention:
            ("Review the reported blockers in Diagnostics before starting services.", "exclamationmark.triangle", StudioPalette.amber)
        }
    }

    private var title: some View {
        HStack(spacing: StudioSpacing.small) {
            Text("Preflight").font(StudioTypography.groupTitle)
            StudioStatusPill(text: model.preflightState.title, symbol: presentation.symbol, color: presentation.tint)
        }
    }

    private var actions: some View {
        HStack(spacing: StudioSpacing.small) {
            StudioRunChecksButton(accessibilityIdentifier: StudioControlID.Network.runPreflight)
            Button("Diagnostics", systemImage: "stethoscope") { model.navigate(to: .diagnostics) }
                .buttonStyle(.glass)
                .accessibilityIdentifier("network.preflight.openDiagnostics")
        }
    }
}

private struct StudioNetworkDependencyList: View {
    @Environment(StudioAppModel.self) private var model
    let dependencies: [ServiceDependency]
    @Binding var selection: String
    var onSelect: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            StudioSectionHeader("Boot path", subtitle: "Select a stage for its current evidence and next action.")
            GroupBox {
                VStack(spacing: 0) {
                    ForEach(Array(dependencies.enumerated()), id: \.element.id) { index, dependency in
                        Button {
                            selection = dependency.id
                            if model.inspectorFitsCurrentWindow { model.presentInspector() }
                            onSelect()
                        } label: {
                            StudioNetworkDependencyRow(dependency: dependency, isSelected: selection == dependency.id)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selection == dependency.id ? .isSelected : [])
                        .accessibilityIdentifier(StudioControlID.Network.dependency(dependency.id))
                        if index < dependencies.count - 1 { Divider().padding(.leading, 52) }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("network.dependencies")
    }
}

private struct StudioNetworkDependencyRow: View {
    let dependency: ServiceDependency
    let isSelected: Bool

    var body: some View {
        HStack(spacing: StudioSpacing.medium) {
            Image(systemName: dependency.symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(dependency.tint)
                .frame(width: 30, height: 30)
                .background(dependency.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: StudioRadius.control))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(dependency.name).font(StudioTypography.groupTitle)
                Text(dependency.purpose).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: StudioSpacing.small)
            StudioStatusPill(text: dependency.status, symbol: dependency.statusSymbol, color: dependency.tint)
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, StudioSpacing.small)
        .frame(minHeight: 64)
        .background {
            RoundedRectangle(cornerRadius: StudioRadius.control)
                .fill(isSelected ? StudioPalette.activeBlue.opacity(0.10) : Color.clear)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct StudioNetworkDependencyDetail: View {
    @Environment(StudioAppModel.self) private var model
    let dependency: ServiceDependency

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                HStack(spacing: StudioSpacing.small) {
                    Label(dependency.name, systemImage: dependency.symbol)
                        .font(StudioTypography.groupTitle)
                    Spacer(minLength: 0)
                    StudioStatusPill(text: dependency.status, symbol: dependency.statusSymbol, color: dependency.tint)
                }
                Text(dependency.purpose).font(.caption).foregroundStyle(.secondary)
                Divider()
                VStack(alignment: .leading, spacing: StudioSpacing.small) {
                    Text("Current evidence").font(.callout.weight(.medium))
                    Text(dependency.evidence)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    Text("Last checked · \(dependency.lastCheck)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                VStack(alignment: .leading, spacing: StudioSpacing.small) {
                    Text("Next step").font(.callout.weight(.medium))
                    Text(guidance)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: StudioSpacing.small) {
                    Button("Refresh", systemImage: "arrow.clockwise", action: model.reconcileServiceState)
                        .buttonStyle(.glass)
                        .accessibilityIdentifier("network.dependency.refresh")
                    Button("Diagnostics", systemImage: "stethoscope") { model.navigate(to: .diagnostics) }
                        .buttonStyle(.glass)
                        .accessibilityIdentifier(StudioControlID.Network.openDiagnostics)
                }
                if let metadata = dependency.metadata {
                    DisclosureGroup("Technical details") {
                        Text("\(dependency.endpoint)\n\(metadata)")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .padding(.top, StudioSpacing.small)
                    }
                    .font(.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("network.dependency.detail")
    }

    private var guidance: String {
        switch dependency.status {
        case "Check status" where dependency.id == StudioServiceKind.smb.rawValue:
            return "Refresh service status. If the message persists, review Diagnostics before starting another Windows installation."
        case "Unavailable", "Stale":
            return "Refresh service observations. If access is still unavailable, open Diagnostics to review the helper connection and its recovery steps."
        case "Stopping" where dependency.id == StudioServiceKind.smb.rawValue:
            return "Wait for Windows cleanup to finish, then refresh the service status."
        case "Stopped" where dependency.id == StudioServiceKind.smb.rawValue && model.shouldOfferServerStop:
            return "No Windows share is currently reported. Windows Setup uses temporary shares on demand."
        case "Stopped":
            return "Run preflight for this connection, then use Start Server when the required checks pass."
        case "Failed":
            if dependency.id == StudioServiceKind.smb.rawValue, model.snapshot.windowsRecoveryMessage != nil {
                return "Follow the Windows recovery instructions above. Stop Server can interrupt other installations."
            }
            return "Open Diagnostics to resolve this service's reported failure, then run checks again."
        default:
            if dependency.id == "Client" {
                return model.isConfirmedOnline
                    ? "Choose IPv4 network boot on a client connected to this wired network. Its observed session will appear in Deployments & Clients."
                    : "Check the selected wired connection and start the server before booting a client."
            }
            if dependency.id == "ipxe", dependency.status == "Not observed" {
                return "Review Boot Profiles and preflight. A client menu is available only after the server reports a verified publication generation."
            }
            return "Review the remaining boot stages before booting a client. Open Diagnostics for the complete preflight result."
        }
    }
}

private struct StudioNetworkProxySafetyCard: View {
    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.small) {
                Label("Router provides addresses", systemImage: "checkmark.shield")
                    .font(.callout.weight(.medium))
                Text("IPXease uses proxyDHCP to provide boot information. Your router remains the only DHCP address authority.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("network.proxySafety")
    }
}
