import SwiftUI

enum StudioNetworkWorkspaceLayoutPolicy {
    static let railWidth: CGFloat = 360
    static let columnSpacing = StudioSpacing.large
    static let horizontalPageInsets = StudioSpacing.xLarge * 2

    // The candidate's natural child width is the held (hysteresis) width.
    // While fit is false, an extra 24 points makes ViewThatFits require the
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

        ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.xLarge) {
                StudioPageHeader(
                    title: "Network & Services",
                    subtitle: "The ordered path from router discovery to client boot assets.",
                    symbol: StudioDestination.network.symbol,
                    accessibilityIdentifier: "screen.network"
                )

                ViewThatFits(in: .horizontal) {
                    wideWorkspace(dependencies: dependencySnapshot)
                    compactWorkspace(dependencies: dependencySnapshot)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(StudioSpacing.xLarge)
        }
    }

    private func wideWorkspace(dependencies: [ServiceDependency]) -> some View {
        HStack(alignment: .top, spacing: StudioSpacing.large) {
            LazyVStack(alignment: .leading, spacing: StudioSpacing.xLarge) {
                interfaceGroup
                serviceDependencyGroup(dependencies: dependencies)
                preflightGroup
            }
            // Keep the primary column's ideal width bounded so the rail can
            // fit at the policy's wide breakpoint. ViewThatFits still needs
            // to be able to select compactWorkspace while the window is
            // resized through the compact breakpoint.
            .frame(
                minWidth: StudioNetworkWorkspaceLayoutPolicy.primaryColumnWidth,
                maxWidth: model.isRightPanelVisibleInWorkspace
                    ? StudioNetworkWorkspaceLayoutPolicy.primaryColumnWidth
                    : .infinity,
                alignment: .topLeading
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("network.primary")

            if model.isRightPanelVisibleInWorkspace {
                VStack(alignment: .leading, spacing: StudioSpacing.large) {
                    proxySafety
                    dependencyDetail(dependencies: dependencies)
                        .frame(minHeight: 500, alignment: .topLeading)
                }
                .frame(
                    width: StudioNetworkWorkspaceLayoutPolicy.railWidth,
                    alignment: .topLeading
                )
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("network.rail")
            }
        }
        .frame(
            minWidth: StudioNetworkWorkspaceLayoutPolicy.wideContentMinimumWidth(
                inspectorFits: model.inspectorFitsCurrentWindow
            ),
            alignment: .topLeading
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("network.layout.wide")
    }

    private func compactWorkspace(dependencies: [ServiceDependency]) -> some View {
        // This branch has only five finite sections. Keep it eager so the
        // below-the-fold dependency detail remains present in the macOS
        // accessibility tree at the 900 x 620 minimum window size.
        VStack(alignment: .leading, spacing: StudioSpacing.xLarge) {
            interfaceGroup
            proxySafety
            serviceDependencyGroup(dependencies: dependencies)
            dependencyDetail(dependencies: dependencies)
            preflightGroup
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("network.layout.compact")
    }

    private var interfaceGroup: some View {
        GroupBox {
            if model.availableInterfaces.isEmpty {
                VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                    interfaceIdentity
                    StudioNotice(
                        title: "No active wired IPv4 interface",
                        detail: "Connect Ethernet, then refresh before running preflight.",
                        symbol: "cable.connector.slash",
                        tint: StudioPalette.amber,
                        actionTitle: "Refresh",
                        action: { model.refreshNetworkInterfaces() },
                        actionAccessibilityIdentifier: StudioControlID.Network.refreshInterfaces,
                        actionAvailability: .enabled("Rescan local interfaces for an active switch-facing wired IPv4 endpoint.")
                    )
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: StudioSpacing.medium) {
                        interfaceIdentity
                            .frame(width: 195, alignment: .leading)
                        Divider().frame(height: 64)
                        interfacePicker.frame(minWidth: 190, maxWidth: .infinity)
                        networkField(
                            title: "Server address",
                            width: 140,
                            content: TextField("IPv4 address", text: binding(\.serverAddress))
                                .font(StudioTypography.networkData)
                                .studioControlAvailability(networkConfigurationAvailability)
                                .accessibilityIdentifier(StudioControlID.Network.address)
                        )
                        networkField(
                            title: "HTTP port",
                            width: 80,
                            content: TextField("Port", value: binding(\.httpPort), format: .number)
                                .font(StudioTypography.networkData)
                                .studioControlAvailability(networkConfigurationAvailability)
                                .accessibilityIdentifier(StudioControlID.Network.httpPort)
                        )
                    }

                    VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                        interfaceIdentity
                        interfacePicker
                        Grid(
                            alignment: .leading,
                            horizontalSpacing: StudioSpacing.medium,
                            verticalSpacing: StudioSpacing.small
                        ) {
                            GridRow {
                                Text("Server address")
                                    .font(StudioTypography.caption)
                                    .foregroundStyle(.secondary)
                                TextField("IPv4 address", text: binding(\.serverAddress))
                                    .font(StudioTypography.networkData)
                                    .studioControlAvailability(networkConfigurationAvailability)
                                    .accessibilityIdentifier(StudioControlID.Network.address)
                            }
                            GridRow {
                                Text("HTTP port")
                                    .font(StudioTypography.caption)
                                    .foregroundStyle(.secondary)
                                TextField("Port", value: binding(\.httpPort), format: .number)
                                    .font(StudioTypography.networkData)
                                    .frame(maxWidth: 120)
                                    .studioControlAvailability(networkConfigurationAvailability)
                                    .accessibilityIdentifier(StudioControlID.Network.httpPort)
                            }
                        }
                    }
                }

                if model.shouldOfferServerStop {
                    Label("Binding is locked until every service is offline.", systemImage: "lock.fill")
                        .font(StudioTypography.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, StudioSpacing.small)
                }
            }
        }
        .accessibilityIdentifier("network.interface")
    }

    private var interfaceIdentity: some View {
        HStack(spacing: StudioSpacing.medium) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 42, height: 42)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: StudioRadius.group))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("Wired interface")
                    .font(StudioTypography.sectionTitle)
                Text("PXE clients must share this layer-2 network")
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var interfacePicker: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
            Text("Interface")
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
            Picker("Interface", selection: interfaceSelection) {
                ForEach(model.availableInterfaces) { interface in
                    Text(interface.menuTitle).tag(interface.name)
                }
            }
            .labelsHidden()
            .studioControlAvailability(networkConfigurationAvailability)
            .accessibilityIdentifier(StudioControlID.Network.interface)
        }
    }

    private func networkField<Content: View>(
        title: String,
        width: CGFloat,
        content: Content
    ) -> some View {
        VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
            Text(title)
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
            content
        }
        .frame(width: width, alignment: .leading)
    }

    private var proxySafety: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                Label("ProxyDHCP only", systemImage: "checkmark.shield.fill")
                    .font(StudioTypography.sectionTitle)
                    .foregroundStyle(StudioPalette.mint)
                Text("The router remains the only DHCP address authority. PXEase supplies boot metadata but never leases a client address.")
                    .font(StudioTypography.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                LabeledContent("Address allocation", value: "Router only")
            }
        }
        .accessibilityIdentifier("network.proxySafety")
    }

    private func dependencyDetail(dependencies: [ServiceDependency]) -> some View {
        let dependency = selectedDependency(in: dependencies)
        let index = dependencies.firstIndex(where: { $0.id == dependency.id }) ?? 0
        let tint = dependencyTint(dependency, index: index)

        return GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                HStack(alignment: .center, spacing: StudioSpacing.medium) {
                    Image(systemName: dependency.symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(tint)
                        .frame(width: 34, height: 34)
                        .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: StudioRadius.group))
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(dependency.name)
                            .font(StudioTypography.sectionTitle)
                        Text(dependency.endpoint)
                            .font(StudioTypography.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 0)
                    StudioStatusPill(
                        text: dependency.status,
                        symbol: dependency.statusSymbol,
                        color: dependencyStatusTint(dependency, index: index)
                    )
                }

                detailSection("Impact") {
                    Text(dependency.impact ?? "This dependency is ready for the next stage in the boot path.")
                }

                detailSection("Evidence") {
                    VStack(alignment: .leading, spacing: StudioSpacing.small) {
                        Text(dependency.evidence)
                        if let metadata = dependency.metadata {
                            Text(metadata)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                                .padding(StudioSpacing.medium)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    Color.primary.opacity(0.04),
                                    in: RoundedRectangle(cornerRadius: StudioRadius.control, style: .continuous)
                                )
                        }
                        Text("Last checked \(dependency.lastCheck)")
                            .font(StudioTypography.caption)
                            .foregroundStyle(.primary)
                    }
                }

                detailSection("Guidance") {
                    Text(dependencyGuidance(dependency))
                }

                Spacer(minLength: StudioSpacing.medium)

                if dependency.impact != nil {
                    Button {
                        model.navigate(to: .diagnostics)
                    } label: {
                        HStack {
                            Text("Open Diagnostics")
                            Spacer(minLength: StudioSpacing.small)
                            Image(systemName: "chevron.right")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.roundedRectangle(radius: StudioRadius.button))
                    .controlSize(.large)
                    .tint(StudioPalette.interactiveTiffany)
                    .foregroundStyle(StudioPalette.brandInk)
                    .accessibilityIdentifier(StudioControlID.Network.openDiagnostics)
                }
            }
        }
        .accessibilityIdentifier("network.dependency.detail")
    }

    private func detailSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            Text(title)
                .font(StudioTypography.groupTitle)
            content()
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func selectedDependency(in dependencies: [ServiceDependency]) -> ServiceDependency {
        dependencies.first(where: { $0.id == selectedDependencyID }) ?? dependencies[0]
    }

    private func dependencyGuidance(_ dependency: ServiceDependency) -> String {
        if dependency.impact != nil {
            return preflightSummary
        }
        if dependency.name == "Client" {
            return "Boot a client from IPv4 PXE on the same wired subnet to observe its session here."
        }
        return "This stage is ready. Select the next dependency to inspect its current evidence."
    }

    private func serviceDependencyGroup(dependencies: [ServiceDependency]) -> some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            StudioSectionHeader("Boot dependency chain", subtitle: "A client can progress only when every earlier dependency is available")
            GroupBox {
                ZStack(alignment: .topLeading) {
                    VStack(spacing: 0) {
                        Capsule()
                            .fill(StudioPalette.amber.opacity(0.62))
                            .frame(height: 62)
                        Capsule()
                            .fill(Color.secondary.opacity(0.28))
                            .frame(maxHeight: .infinity)
                    }
                    .frame(width: 3)
                    .padding(.leading, 29)
                    .padding(.vertical, 48)
                    .accessibilityHidden(true)

                    VStack(spacing: 0) {
                        ForEach(Array(dependencies.enumerated()), id: \.element.id) { index, dependency in
                            Button {
                                selectedDependencyID = dependency.id
                            } label: {
                                dependencyRow(dependency, index: index)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier(StudioControlID.Network.dependency(dependency.id))

                            if index < dependencies.count - 1 {
                                Divider().padding(.leading, 76)
                            }
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("network.dependencies")
    }

    private func dependencyRow(_ dependency: ServiceDependency, index: Int) -> some View {
        let isSelected = selectedDependencyID == dependency.id
        let tint = dependencyTint(dependency, index: index)

        return HStack(alignment: .top, spacing: StudioSpacing.medium) {
            dependencyIcon(dependency, tint: tint)
            dependencyContent(
                dependency,
                statusTint: dependencyStatusTint(dependency, index: index)
            )
            Spacer(minLength: StudioSpacing.small)
            VStack(alignment: .trailing, spacing: StudioSpacing.small) {
                Text(dependencyRole(dependency, index: index))
                    .font(StudioTypography.status)
                    .foregroundStyle(tint)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.top, StudioSpacing.xSmall)
        }
        .padding(.horizontal, StudioSpacing.medium)
        .padding(.vertical, StudioSpacing.small)
        .frame(minHeight: 94, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: StudioRadius.elevated, style: .continuous)
                .fill(isSelected ? tint.opacity(0.095) : Color.clear)
        }
        .overlay {
            RoundedRectangle(cornerRadius: StudioRadius.elevated, style: .continuous)
                .strokeBorder(isSelected ? tint.opacity(0.78) : Color.clear, lineWidth: 1.25)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .contentShape(RoundedRectangle(cornerRadius: StudioRadius.elevated, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func dependencyIcon(_ dependency: ServiceDependency, tint: Color) -> some View {
        Image(systemName: dependency.symbol)
            .font(.system(size: 19, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: 42, height: 42)
            .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: StudioRadius.dependencyNode))
            .accessibilityHidden(true)
    }

    private func dependencyContent(_ dependency: ServiceDependency, statusTint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: StudioSpacing.small) {
                Text(dependency.name)
                    .font(StudioTypography.groupTitle)
                    .layoutPriority(1)
                Spacer(minLength: StudioSpacing.xSmall)
                StudioStatusPill(
                    text: dependency.status,
                    symbol: dependency.statusSymbol,
                    color: statusTint
                )
            }
            Text(dependency.endpoint).font(StudioTypography.log).foregroundStyle(.secondary)
            Text(dependency.evidence).font(StudioTypography.caption).foregroundStyle(.secondary)
            if let impact = dependency.impact {
                Text("Impact: \(impact)").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func dependencyTint(_ dependency: ServiceDependency, index: Int) -> Color {
        if dependency.status == "Running" || dependency.status.contains("active") {
            return StudioPalette.mint
        }
        if index == 0, dependency.impact != nil {
            return StudioPalette.amber
        }
        return dependency.tint
    }

    private func dependencyStatusTint(_ dependency: ServiceDependency, index: Int) -> Color {
        if dependency.status == "Failed" || dependency.status == "Stale" {
            return dependency.tint
        }
        if index == 0, dependency.impact != nil {
            return StudioPalette.rose
        }
        return dependency.tint
    }

    private func dependencyRole(_ dependency: ServiceDependency, index: Int) -> String {
        if dependency.status == "Running" || dependency.status.contains("active") {
            return "Ready"
        }
        return index == 0 && dependency.impact != nil ? "Blocking" : "Dependent"
    }

    private var preflightGroup: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                StudioSectionHeader(
                    "Start preflight",
                    subtitle: "Read-only host checks before any listener is opened"
                )

                if model.snapshot.diagnostics.isEmpty {
                    Text("Preflight has not run for the selected configuration.")
                        .font(StudioTypography.body)
                        .foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: StudioSpacing.small)], spacing: StudioSpacing.small) {
                        ForEach(sortedDiagnostics.prefix(8)) { check in
                            HStack(spacing: StudioSpacing.small) {
                                Image(systemName: check.status.symbol)
                                    .foregroundStyle(StudioPalette.diagnosticColor(check.status))
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(check.title).font(StudioTypography.caption)
                                    Text(check.status.rawValue).font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(StudioSpacing.small)
                            .background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: StudioRadius.control))
                            .accessibilityElement(children: .combine)
                        }
                    }
                }

                Divider()
                Text(preflightSummary)
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)

                StudioRunChecksButton(
                    accessibilityIdentifier: StudioControlID.Network.runPreflight
                )
            }
        }
    }

    private var dependencies: [ServiceDependency] {
        let serviceByKind = Dictionary(uniqueKeysWithValues: model.snapshot.services.map { ($0.kind, $0) })
        let proxy = dependency(for: serviceByKind[.proxyDHCP], name: "ProxyDHCP", symbol: StudioServiceKind.proxyDHCP.symbol, impact: "Clients do not learn that PXEase exists.")
        let tftp = dependency(for: serviceByKind[.tftp], name: "TFTP", symbol: StudioServiceKind.tftp.symbol, impact: "Firmware cannot chainload iPXE.")
        let httpState = serviceByKind[.http]
        let ipxe = scriptDependency(for: httpState)
        let http = dependency(for: httpState, name: "HTTP", symbol: StudioServiceKind.http.symbol, impact: "Clients cannot download boot assets.")
        let smb = dependency(for: serviceByKind[.smb], name: "Windows SMB", symbol: StudioServiceKind.smb.symbol, impact: "Interactive Windows source access is unavailable.")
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
        let presentation = servicePresentation(state, availability: availability)
        let metadata: String? = availability == .available ? state.map { service in
            let pid = service.processIdentifier.map { "PID \($0)" } ?? "PID —"
            let generation = service.activeGeneration.map { "generation \($0)" } ?? "generation unavailable"
            let transition = service.lastTransitionAt.map { "transition \($0.formatted(date: .omitted, time: .standard))" }
            return [pid, generation, transition].compactMap { $0 }.joined(separator: " · ")
        } : nil
        let isCurrentHealthy = availability == .available && state?.isHealthy == true
        let isCurrentStopped = availability == .available && state?.lifecycle == .stopped
        return ServiceDependency(
            id: name,
            name: name,
            symbol: symbol,
            endpoint: state?.endpointSummary ?? "Bind endpoint unavailable",
            status: presentation.status,
            statusSymbol: presentation.symbol,
            tint: presentation.tint,
            evidence: serviceEvidenceDetail(state, availability: availability),
            metadata: metadata,
            lastCheck: state?.observedAt?.formatted(date: .omitted, time: .standard) ?? "Unavailable",
            impact: isCurrentHealthy || isCurrentStopped ? nil : impact
        )
    }

    private func servicePresentation(
        _ state: StudioServiceState?,
        availability: StudioObservationAvailability
    ) -> (status: String, symbol: String, tint: Color) {
        guard let state else { return ("Unavailable", "questionmark.circle", .secondary) }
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
        availability: StudioObservationAvailability
    ) -> String {
        guard let state else { return "Not reported by the current service snapshot." }
        switch availability {
        case .available:
            return state.detail
        case .stale:
            return "Stale — last observed \(state.observedAt?.formatted(date: .omitted, time: .standard) ?? "at an unknown time")"
        case .unavailable:
            return state.lastError ?? "Current service evidence is unavailable."
        }
    }

    private var sortedDiagnostics: [StudioDiagnosticCheck] {
        model.snapshot.diagnostics.sorted { $0.status.priority < $1.status.priority }
    }

    private var preflightSummary: String {
        switch model.preflightState {
        case .unavailable:
            return "Reconnect the privileged helper before relying on retained checks."
        case .stale:
            return "The helper or selected configuration changed; run all checks again."
        case .notRun:
            return "Run checks before starting services."
        case .running:
            return "Preflight checks are running for the selected configuration."
        case .passed:
            return "All required checks passed for this configuration."
        case .needsAttention:
            let failed = model.snapshot.diagnostics.filter { $0.status == .failed }.count
            let warning = model.snapshot.diagnostics.filter { $0.status == .warning }.count
            if failed > 0 { return "\(failed) blocking check\(failed == 1 ? "" : "s") must be resolved." }
            return "\(warning) advisory item\(warning == 1 ? "" : "s") need review."
        }
    }

    private func binding<Value>(_ keyPath: ReferenceWritableKeyPath<StudioAppModel, Value>) -> Binding<Value> {
        Binding(get: { model[keyPath: keyPath] }, set: { model[keyPath: keyPath] = $0 })
    }

    private var interfaceSelection: Binding<String> {
        Binding(get: { model.interfaceName }, set: { model.selectNetworkInterface($0) })
    }

    private var networkConfigurationAvailability: StudioControlAvailability {
        model.shouldOfferServerStop
            ? .disabled("Stop PXE services and wait for the daemon to report Offline before changing its binding.")
            : .enabled("Change the wired interface or local bind endpoint and invalidate prior preflight evidence.")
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
}
