import AppKit
import SwiftUI

struct StudioNetworkServicesView: View {
    @Environment(StudioAppModel.self) private var model

    private let serviceColumns = [GridItem(.adaptive(minimum: 220), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                StudioPageHeader(
                    title: "Network & Services",
                    subtitle: "A safe, explicit view of every listener PXE Studio manages.",
                    symbol: StudioDestination.network.symbol
                )

                HStack(alignment: .top, spacing: 16) {
                    interfaceCard.frame(maxWidth: .infinity)
                    safetyCard.frame(width: 330)
                }

                VStack(alignment: .leading, spacing: 14) {
                    StudioSectionHeader("Service plane", subtitle: "Only these application-managed endpoints are exposed on the selected interface")
                    LazyVGrid(columns: serviceColumns, spacing: 14) {
                        ForEach(model.snapshot.services) { service in
                            serviceCard(service)
                        }
                    }
                }

                preflightCard
            }
            .padding(24)
        }
        .navigationTitle("Network & Services")
    }

    private var interfaceCard: some View {
        return StudioCard {
            VStack(alignment: .leading, spacing: 17) {
                StudioSectionHeader("Wired interface", subtitle: "PXE requires clients on the same layer-2 network")

                HStack(spacing: 13) {
                    Image(systemName: "cable.connector.horizontal")
                        .font(.system(size: 23, weight: .medium))
                        .foregroundStyle(StudioPalette.cyan)
                        .frame(width: 50, height: 50)
                        .background(StudioPalette.cyan.opacity(0.11), in: RoundedRectangle(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(selectedInterface?.menuTitle ?? "No wired interface").font(.headline)
                        Text(selectedInterface.map { "IPv4 \($0.address) · Link active" } ?? "Connect an active Ethernet adapter")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    StudioStatusPill(
                        text: selectedInterface == nil ? "Disconnected" : "Connected",
                        symbol: selectedInterface == nil ? "xmark.circle.fill" : "checkmark.circle.fill",
                        color: selectedInterface == nil ? StudioPalette.amber : StudioPalette.mint
                    )
                }

                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                    GridRow {
                        Text("Interface").foregroundStyle(.secondary)
                        Picker("Interface", selection: interfaceSelection) {
                            if model.availableInterfaces.isEmpty {
                                Text("No active wired IPv4 interface").tag("")
                            }
                            ForEach(model.availableInterfaces) { interface in
                                Text(interface.menuTitle).tag(interface.name)
                            }
                        }
                        .labelsHidden()
                        .disabled(model.isOnline)
                    }
                    GridRow {
                        Text("Server address").foregroundStyle(.secondary)
                        TextField("IPv4 address", text: binding(\.serverAddress))
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 220)
                            .disabled(model.isOnline)
                    }
                    GridRow {
                        Text("HTTP port").foregroundStyle(.secondary)
                        TextField("Port", value: binding(\.httpPort), format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 90)
                            .disabled(model.isOnline)
                    }
                }
                .font(.callout)
            }
        }
    }

    private var safetyCard: some View {
        StudioCard {
            VStack(alignment: .leading, spacing: 14) {
                Label("Proxy mode only", systemImage: "shield.checkered")
                    .font(.headline)
                    .foregroundStyle(StudioPalette.mint)

                Text("Your router remains the only DHCP authority. PXE Studio supplies boot metadata but never assigns an address or changes router settings.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Toggle("Require safe proxy mode", isOn: binding(\.proxyModeOnly))
                    .toggleStyle(.switch)
                    .disabled(true)

                Divider()

                Label("Same wired subnet required", systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func serviceCard(_ service: StudioServiceState) -> some View {
        StudioCard(padding: 16) {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Image(systemName: serviceSymbol(service.kind))
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(service.isHealthy ? StudioPalette.mint : Color.secondary)
                        .frame(width: 36, height: 36)
                        .background((service.isHealthy ? StudioPalette.mint : Color.secondary).opacity(0.11), in: RoundedRectangle(cornerRadius: 10))
                    Spacer()
                    StudioLiveDot(isLive: service.isHealthy)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(service.kind.rawValue).font(.headline)
                    Text(service.kind.endpoint(httpPort: model.httpPort))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Text(service.detail)
                        .font(.caption2)
                        .foregroundStyle(service.isHealthy ? StudioPalette.mint : Color.secondary.opacity(0.55))
                        .lineLimit(1)
                    Spacer()
                    if service.kind == .http {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString("http://\(model.serverAddress):\(model.httpPort)", forType: .string)
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }
                        .buttonStyle(.borderless)
                        .help("Copy HTTP endpoint")
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var preflightCard: some View {
        let interface = preflightPresentation(
            model.snapshot.diagnostics.first { $0.title.localizedCaseInsensitiveContains("wired interface") }
        )
        let router = preflightPresentation(
            model.snapshot.diagnostics.first { $0.title.localizedCaseInsensitiveContains("router dhcp") }
        )
        let ports = portPreflightPresentation()
        return StudioCard {
            VStack(alignment: .leading, spacing: 15) {
                StudioSectionHeader("Start preflight", subtitle: "PXE Studio checks the host before opening any listener")

                HStack(alignment: .top, spacing: 22) {
                    preflightItem("Interface", interface.detail, interface.symbol, interface.tint)
                    preflightItem("Router DHCP", router.detail, router.symbol, router.tint)
                    preflightItem("Service ports", ports.detail, ports.symbol, ports.tint)
                    preflightItem(
                        "Privileged helper",
                        model.helperStatusTitle,
                        model.helperStatus == .enabled ? "checkmark.circle.fill" : "exclamationmark.circle.fill",
                        model.helperStatus == .enabled ? StudioPalette.mint : StudioPalette.amber
                    )
                }

                if model.helperStatus != .enabled {
                    Divider()
                    StudioHelperApprovalControl()
                }
            }
        }
    }

    private struct PreflightPresentation {
        let detail: String
        let symbol: String
        let tint: Color
    }

    private func preflightPresentation(_ check: StudioDiagnosticCheck?) -> PreflightPresentation {
        guard let check else {
            return PreflightPresentation(
                detail: "Run diagnostics before starting.",
                symbol: "questionmark.circle.fill",
                tint: StudioPalette.amber
            )
        }
        switch check.status {
        case .passed:
            return PreflightPresentation(detail: check.detail, symbol: "checkmark.circle.fill", tint: StudioPalette.mint)
        case .warning:
            return PreflightPresentation(detail: check.detail, symbol: "exclamationmark.circle.fill", tint: StudioPalette.amber)
        case .failed:
            return PreflightPresentation(detail: check.detail, symbol: "xmark.circle.fill", tint: StudioPalette.rose)
        case .running:
            return PreflightPresentation(detail: "Checking…", symbol: "clock.fill", tint: StudioPalette.cyan)
        }
    }

    private func portPreflightPresentation() -> PreflightPresentation {
        if let aggregate = model.snapshot.diagnostics.first(where: {
            $0.title.localizedCaseInsensitiveContains("service ports")
        }) {
            return preflightPresentation(aggregate)
        }
        let ports = model.snapshot.diagnostics.filter {
            $0.title.hasPrefix("UDP ") || $0.title.hasPrefix("TCP ")
        }
        guard !ports.isEmpty else { return preflightPresentation(nil) }
        if let failed = ports.first(where: { $0.status == .failed }) { return preflightPresentation(failed) }
        if let warning = ports.first(where: { $0.status == .warning }) { return preflightPresentation(warning) }
        if ports.contains(where: { $0.status == .running }) {
            return PreflightPresentation(detail: "Checking service ports…", symbol: "clock.fill", tint: StudioPalette.cyan)
        }
        return PreflightPresentation(
            detail: "UDP 67, 69, 4011 and TCP \(model.httpPort) are available.",
            symbol: "checkmark.circle.fill",
            tint: StudioPalette.mint
        )
    }

    private func preflightItem(_ title: String, _ detail: String, _ symbol: String, _ tint: Color) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.caption.weight(.semibold))
                Text(detail).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func serviceSymbol(_ kind: StudioServiceKind) -> String {
        switch kind {
        case .proxyDHCP: "arrow.triangle.branch"
        case .tftp: "arrow.down.to.line.compact"
        case .http: "globe"
        case .smb: "folder.badge.gearshape"
        }
    }

    private var selectedInterface: StudioNetworkInterface? {
        model.availableInterfaces.first { $0.name == model.interfaceName }
    }

    private var interfaceSelection: Binding<String> {
        Binding(
            get: { model.interfaceName },
            set: { model.selectNetworkInterface($0) }
        )
    }

    private func binding<Value>(_ keyPath: ReferenceWritableKeyPath<StudioAppModel, Value>) -> Binding<Value> {
        Binding(
            get: { model[keyPath: keyPath] },
            set: { model[keyPath: keyPath] = $0 }
        )
    }
}
