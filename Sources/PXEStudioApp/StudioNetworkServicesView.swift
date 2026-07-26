import SwiftUI

struct StudioNetworkServicesView: View {
    @Environment(StudioAppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.xLarge) {
                StudioPageHeader(
                    title: "Network & Services",
                    subtitle: "The ordered path from router discovery to client boot assets.",
                    symbol: StudioDestination.network.symbol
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
        .navigationTitle("Network & Services")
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
                Toggle("Require safe proxy mode", isOn: binding(\.proxyModeOnly))
                    .disabled(true)
                    .help("Full DHCP mode is outside the supported product scope")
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
        HStack(alignment: .top, spacing: StudioSpacing.medium) {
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
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: StudioSpacing.small) {
                    Text(dependency.name).font(StudioTypography.groupTitle)
                    StudioStatusPill(text: dependency.status, symbol: dependency.statusSymbol, color: dependency.tint)
                }
                Text(dependency.endpoint).font(StudioTypography.log).foregroundStyle(.secondary)
                Text(dependency.evidence).font(StudioTypography.caption).foregroundStyle(.secondary)
                if let impact = dependency.impact {
                    Text("Impact: \(impact)").font(.caption2).foregroundStyle(dependency.tint)
                }
            }
            Spacer(minLength: StudioSpacing.small)
            VStack(alignment: .trailing, spacing: 2) {
                Text("Last check").font(.caption2).foregroundStyle(.tertiary)
                Text("Not reported").font(.caption2)
                if dependency.name == "HTTP" {
                    Text(currentTraffic).font(.caption2.monospacedDigit()).foregroundStyle(StudioPalette.cyan)
                }
            }
        }
        .padding(.horizontal, StudioSpacing.large)
        .padding(.top, StudioSpacing.medium)
        .accessibilityElement(children: .combine)
    }

    private var preflightGroup: some View {
        StudioCard {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                HStack {
                    StudioSectionHeader("Start preflight", subtitle: "Read-only host checks before any listener is opened")
                    Spacer()
                    Button("Run Checks", systemImage: "stethoscope") { model.runDiagnostics() }
                        .disabled(model.isPerformingCommand)
                }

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
                HStack {
                    Text(preflightSummary).font(StudioTypography.caption).foregroundStyle(.secondary)
                    Spacer()
                    StudioServerToggle()
                }
            }
        }
    }

    private var dependencies: [ServiceDependency] {
        let serviceByKind = Dictionary(uniqueKeysWithValues: model.snapshot.services.map { ($0.kind, $0) })
        let proxy = dependency(for: serviceByKind[.proxyDHCP], name: "ProxyDHCP", symbol: StudioServiceKind.proxyDHCP.symbol, endpoint: StudioServiceKind.proxyDHCP.endpoint(), impact: "Clients do not learn that PXE Studio exists.")
        let tftp = dependency(for: serviceByKind[.tftp], name: "TFTP", symbol: StudioServiceKind.tftp.symbol, endpoint: StudioServiceKind.tftp.endpoint(), impact: "Firmware cannot chainload iPXE.")
        let httpState = serviceByKind[.http]
        let ipxe = ServiceDependency(
            id: "ipxe",
            name: "iPXE script",
            symbol: "terminal",
            endpoint: "Delivered through HTTP",
            status: httpState?.isHealthy == true ? "Available" : model.snapshot.phase == .offline ? "Stopped" : "Not reported",
            statusSymbol: httpState?.isHealthy == true ? "checkmark.circle.fill" : "circle",
            tint: httpState?.isHealthy == true ? StudioPalette.mint : Color.secondary,
            evidence: httpState?.isHealthy == true ? "The current snapshot reports HTTP healthy; script-level validation is not separately reported." : "No iPXE-specific health field exists in the current service snapshot.",
            impact: "Clients cannot load a validated boot menu."
        )
        let http = dependency(for: httpState, name: "HTTP", symbol: StudioServiceKind.http.symbol, endpoint: StudioServiceKind.http.endpoint(httpPort: model.httpPort), impact: "Clients cannot download boot assets.")
        let smb = dependency(for: serviceByKind[.smb], name: "Windows SMB", symbol: StudioServiceKind.smb.symbol, endpoint: StudioServiceKind.smb.endpoint(), impact: "Interactive Windows source access is unavailable.")
        let clientCount = model.snapshot.activeSessions.count
        let client = ServiceDependency(
            id: "client",
            name: "Client",
            symbol: "laptopcomputer",
            endpoint: "Same layer-2 wired network",
            status: clientCount > 0 ? "\(clientCount) active" : model.isOnline ? "Awaiting" : "Offline",
            statusSymbol: clientCount > 0 ? "dot.radiowaves.left.and.right" : "circle",
            tint: clientCount > 0 ? StudioPalette.mint : Color.secondary,
            evidence: clientCount > 0 ? "Session telemetry is available." : "No active client session is currently reported.",
            impact: nil
        )
        return [proxy, tftp, ipxe, http, smb, client]
    }

    private func dependency(
        for state: StudioServiceState?,
        name: String,
        symbol: String,
        endpoint: String,
        impact: String
    ) -> ServiceDependency {
        let isHealthy = state?.isHealthy == true
        let isStopped = state?.detail == "Stopped" || model.snapshot.phase == .offline
        return ServiceDependency(
            id: name,
            name: name,
            symbol: symbol,
            endpoint: endpoint,
            status: isHealthy ? "Healthy" : isStopped ? "Stopped" : "Degraded",
            statusSymbol: isHealthy ? "checkmark.circle.fill" : isStopped ? "circle" : "exclamationmark.triangle.fill",
            tint: isHealthy ? StudioPalette.mint : isStopped ? Color.secondary : StudioPalette.amber,
            evidence: state?.detail ?? "Not reported by the current service snapshot.",
            impact: !isHealthy && !isStopped ? impact : nil
        )
    }

    private var sortedDiagnostics: [StudioDiagnosticCheck] {
        model.snapshot.diagnostics.sorted { $0.status.priority < $1.status.priority }
    }

    private var preflightSummary: String {
        let failed = model.snapshot.diagnostics.filter { $0.status == .failed }.count
        let warning = model.snapshot.diagnostics.filter { $0.status == .warning }.count
        if failed > 0 { return "\(failed) blocking check\(failed == 1 ? "" : "s") must be resolved." }
        if warning > 0 { return "\(warning) advisory item\(warning == 1 ? "" : "s") need review." }
        if model.snapshot.diagnostics.isEmpty { return "Run checks before starting services." }
        return "All reported checks passed for this configuration."
    }

    private var currentTraffic: String {
        let rate = model.snapshot.throughput.last?.megabytesPerSecond ?? 0
        return rate > 0 ? String(format: "%.1f MB/s", rate) : "No traffic"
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
    let impact: String?
}
