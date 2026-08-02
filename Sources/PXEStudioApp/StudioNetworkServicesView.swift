import SwiftUI

struct StudioNetworkServicesView: View {
    @Environment(StudioAppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.xLarge) {
                StudioPageHeader(
                    title: "Network & Services",
                    subtitle: "The ordered path from router discovery to client boot assets.",
                    symbol: StudioDestination.network.symbol,
                    accessibilityIdentifier: "screen.network"
                )

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: StudioSpacing.large) {
                        interfaceGroup.frame(minWidth: 440, maxWidth: .infinity)
                        proxySafety.frame(width: 310)
                    }
                    VStack(alignment: .leading, spacing: StudioSpacing.large) {
                        interfaceGroup
                        proxySafety
                    }
                }

                serviceDependencyGroup
                preflightGroup
            }
            .studioContentWidth()
            .padding(StudioSpacing.xLarge)
        }
    }

    private var interfaceGroup: some View {
        StudioCard {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                StudioSectionHeader("Wired interface", subtitle: "PXE clients must share this layer-2 network")
                if model.availableInterfaces.isEmpty {
                    StudioNotice(
                        title: "No active wired IPv4 interface",
                        detail: "Connect Ethernet, then refresh before running preflight.",
                        symbol: "cable.connector.slash",
                        tint: StudioPalette.amber,
                        actionTitle: "Refresh"
                    ) { model.refreshNetworkInterfaces() }
                } else {
                    Picker("Interface", selection: interfaceSelection) {
                        ForEach(model.availableInterfaces) { interface in
                            Text(interface.menuTitle).tag(interface.name)
                        }
                    }
                    .disabled(model.isOnline)

                    Grid(alignment: .leading, horizontalSpacing: StudioSpacing.medium, verticalSpacing: StudioSpacing.small) {
                        GridRow {
                            Text("Server address").font(StudioTypography.caption).foregroundStyle(.secondary)
                            TextField("IPv4 address", text: binding(\.serverAddress))
                                .font(StudioTypography.networkData)
                                .disabled(model.isOnline)
                        }
                        GridRow {
                            Text("HTTP port").font(StudioTypography.caption).foregroundStyle(.secondary)
                            TextField("Port", value: binding(\.httpPort), format: .number)
                                .font(StudioTypography.networkData)
                                .frame(maxWidth: 120)
                                .disabled(model.isOnline)
                        }
                    }

                    if model.isOnline {
                        Label("Binding is locked while services are online.", systemImage: "lock.fill")
                            .font(StudioTypography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var proxySafety: some View {
        StudioCard {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                Label("ProxyDHCP only", systemImage: "checkmark.shield.fill")
                    .font(StudioTypography.sectionTitle)
                    .foregroundStyle(StudioPalette.mint)
                Text("The router remains the only DHCP address authority. PXE Studio supplies boot metadata but never leases a client address.")
                    .font(StudioTypography.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                LabeledContent("Address allocation", value: "Router only")
                Text("Full DHCP mode is intentionally unsupported.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Divider()
                Label("Same wired subnet required", systemImage: "info.circle")
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var serviceDependencyGroup: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            StudioSectionHeader("Boot dependency chain", subtitle: "A client can progress only when every earlier dependency is available")
            StudioCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(dependencies.enumerated()), id: \.element.id) { index, dependency in
                        dependencyRow(dependency, index: index)
                        if index < dependencies.count - 1 { Divider().padding(.leading, 50) }
                    }
                }
            }
        }
    }

    private func dependencyRow(_ dependency: ServiceDependency, index: Int) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: StudioSpacing.medium) {
                dependencyIcon(dependency, index: index)
                dependencyContent(dependency)
                Spacer(minLength: StudioSpacing.small)
                dependencyObservation(dependency)
            }

            HStack(alignment: .top, spacing: StudioSpacing.medium) {
                dependencyIcon(dependency, index: index)
                VStack(alignment: .leading, spacing: StudioSpacing.small) {
                    dependencyContent(dependency)
                    dependencyCompactObservation(dependency)
                }
            }
        }
        .padding(.horizontal, StudioSpacing.large)
        .padding(.top, StudioSpacing.medium)
        .accessibilityElement(children: .combine)
    }

    private func dependencyIcon(_ dependency: ServiceDependency, index: Int) -> some View {
        VStack(spacing: 2) {
            Image(systemName: dependency.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(dependency.tint)
                .frame(width: 28, height: 28)
                .background(dependency.tint.opacity(0.1), in: RoundedRectangle(cornerRadius: StudioRadius.control))
                .accessibilityHidden(true)
            if index < dependencies.count - 1 {
                Rectangle().fill(Color.secondary.opacity(0.18)).frame(width: 1, height: 12)
            }
        }
    }

    private func dependencyContent(_ dependency: ServiceDependency) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: StudioSpacing.small) {
                    Text(dependency.name).font(StudioTypography.groupTitle)
                    StudioStatusPill(text: dependency.status, symbol: dependency.statusSymbol, color: dependency.tint)
                }
                VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                    Text(dependency.name).font(StudioTypography.groupTitle)
                    StudioStatusPill(text: dependency.status, symbol: dependency.statusSymbol, color: dependency.tint)
                }
            }
            Text(dependency.endpoint).font(StudioTypography.log).foregroundStyle(.secondary)
            Text(dependency.evidence).font(StudioTypography.caption).foregroundStyle(.secondary)
            if let metadata = dependency.metadata {
                Text(metadata).font(.caption2.monospaced()).foregroundStyle(.tertiary)
            }
            if let impact = dependency.impact {
                Text("Impact: \(impact)").font(.caption2).foregroundStyle(dependency.tint)
            }
        }
    }

    private func dependencyObservation(_ dependency: ServiceDependency) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text("Last check").font(.caption2).foregroundStyle(.tertiary)
            Text(dependency.lastCheck).font(.caption2)
            if dependency.name == "HTTP" {
                Text(currentTraffic).font(.caption2.monospacedDigit()).foregroundStyle(StudioPalette.cyan)
            }
        }
    }

    private func dependencyCompactObservation(_ dependency: ServiceDependency) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Last check · \(dependency.lastCheck)")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            if dependency.name == "HTTP" {
                Text(currentTraffic).font(.caption2.monospacedDigit()).foregroundStyle(StudioPalette.cyan)
            }
        }
    }

    private var preflightGroup: some View {
        StudioCard {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                StudioSectionHeader(
                    "Start preflight",
                    subtitle: "Read-only host checks before any listener is opened",
                    actionTitle: "Run Checks",
                    actionDisabled: !model.canRunDiagnostics
                ) { model.runDiagnostics() }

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
            }
        }
    }

    private var dependencies: [ServiceDependency] {
        let serviceByKind = Dictionary(uniqueKeysWithValues: model.snapshot.services.map { ($0.kind, $0) })
        let proxy = dependency(for: serviceByKind[.proxyDHCP], name: "ProxyDHCP", symbol: StudioServiceKind.proxyDHCP.symbol, impact: "Clients do not learn that PXE Studio exists.")
        let tftp = dependency(for: serviceByKind[.tftp], name: "TFTP", symbol: StudioServiceKind.tftp.symbol, impact: "Firmware cannot chainload iPXE.")
        let httpState = serviceByKind[.http]
        let scriptObserved = httpState?.isHealthy == true && httpState?.activeGeneration != nil
        let ipxe = ServiceDependency(
            id: "ipxe",
            name: "iPXE script",
            symbol: "terminal",
            endpoint: "Delivered through HTTP",
            status: scriptObserved ? "Generation observed" : "Not observed",
            statusSymbol: scriptObserved ? "checkmark.circle.fill" : "questionmark.circle",
            tint: scriptObserved ? StudioPalette.mint : Color.secondary,
            evidence: scriptObserved
                ? "HTTP is running with an explicitly reported active publication generation."
                : "Process health alone does not prove that a complete iPXE generation is active.",
            metadata: httpState?.activeGeneration.map { "Generation \($0)" },
            lastCheck: httpState?.observedAt?.formatted(date: .omitted, time: .standard) ?? "Unavailable",
            impact: scriptObserved ? nil : "Clients may not receive a complete validated boot menu."
        )
        let http = dependency(for: httpState, name: "HTTP", symbol: StudioServiceKind.http.symbol, impact: "Clients cannot download boot assets.")
        let smb = dependency(for: serviceByKind[.smb], name: "Windows SMB", symbol: StudioServiceKind.smb.symbol, impact: "Interactive Windows source access is unavailable.")
        let clientCount = model.snapshot.activeSessionCount
        let client = ServiceDependency(
            id: "client",
            name: "Client",
            symbol: "laptopcomputer",
            endpoint: "Same layer-2 wired network",
            status: clientCount.map { $0 > 0 ? "\($0) active" : "None observed" } ?? "Unavailable",
            statusSymbol: clientCount.map { $0 > 0 ? "dot.radiowaves.left.and.right" : "circle" } ?? "questionmark.circle",
            tint: clientCount.map { $0 > 0 ? StudioPalette.mint : Color.secondary } ?? Color.secondary,
            evidence: clientCount.map { $0 > 0 ? "The authoritative session snapshot reports active clients." : "The authoritative session snapshot reports no active clients." }
                ?? "Client-session telemetry is not available from the daemon.",
            metadata: nil,
            lastCheck: model.snapshot.sessionTelemetryAvailability == .available
                ? model.snapshot.generatedAt.formatted(date: .omitted, time: .standard)
                : "Unavailable",
            impact: nil
        )
        return [proxy, tftp, ipxe, http, smb, client]
    }

    private func dependency(
        for state: StudioServiceState?,
        name: String,
        symbol: String,
        impact: String
    ) -> ServiceDependency {
        let presentation = servicePresentation(state)
        let metadata: String? = state.map { service in
            let pid = service.processIdentifier.map { "PID \($0)" } ?? "PID —"
            let generation = service.activeGeneration.map { "generation \($0)" } ?? "generation unavailable"
            let transition = service.lastTransitionAt.map { "transition \($0.formatted(date: .omitted, time: .standard))" }
            return [pid, generation, transition].compactMap { $0 }.joined(separator: " · ")
        }
        return ServiceDependency(
            id: name,
            name: name,
            symbol: symbol,
            endpoint: state?.endpointSummary ?? "Bind endpoint unavailable",
            status: presentation.status,
            statusSymbol: presentation.symbol,
            tint: presentation.tint,
            evidence: state?.detail ?? "Not reported by the current service snapshot.",
            metadata: metadata,
            lastCheck: state?.observedAt?.formatted(date: .omitted, time: .standard) ?? "Unavailable",
            impact: state?.isHealthy == true || state?.lifecycle == .stopped ? nil : impact
        )
    }

    private func servicePresentation(_ state: StudioServiceState?) -> (status: String, symbol: String, tint: Color) {
        guard let state else { return ("Unavailable", "questionmark.circle", .secondary) }
        switch state.observationAvailability {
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

    private var currentTraffic: String {
        model.snapshot.currentThroughputText
    }

    private func binding<Value>(_ keyPath: ReferenceWritableKeyPath<StudioAppModel, Value>) -> Binding<Value> {
        Binding(get: { model[keyPath: keyPath] }, set: { model[keyPath: keyPath] = $0 })
    }

    private var interfaceSelection: Binding<String> {
        Binding(get: { model.interfaceName }, set: { model.selectNetworkInterface($0) })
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
