import AppKit
import SwiftUI

struct StudioMenuBarPresentation: Equatable {
    struct Metric: Equatable, Identifiable {
        let title: String
        let value: String

        var id: String { title }
    }

    let status: StudioShellStatus
    let subtitle: String
    let metrics: [Metric]

    static func make(
        status: StudioShellStatus,
        serverAddress: String,
        activeClients: String,
        activeWork: String,
        readyImages: Int
    ) -> Self {
        let subtitle = switch status {
        case .disconnected: "Privileged helper unavailable"
        case .stale: "Refresh before relying on retained state"
        case .offline: "Services are safely stopped"
        case .starting: "Opening the verified service path"
        case .online: "Live on \(serverAddress)"
        case .stopping: "Closing listeners and temporary shares"
        case .attention: "Open Diagnostics before relying on service"
        }

        let metrics: [Metric] = status == .online
            ? [
                Metric(title: "Clients", value: activeClients),
                Metric(title: "Active work", value: activeWork),
                Metric(title: "Ready images", value: "\(readyImages)"),
            ]
            : []

        return Self(status: status, subtitle: subtitle, metrics: metrics)
    }
}

struct StudioMenuBarItemLabel: View {
    let status: StudioShellStatus

    var body: some View {
        Image(systemName: "point.3.connected.trianglepath.dotted")
            .accessibilityLabel(StudioBrand.displayName)
            .accessibilityValue(status.title)
            .accessibilityIdentifier("menubar.statusItem")
    }
}

struct StudioMenuBarView: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    private var presentation: StudioMenuBarPresentation {
        .make(
            status: model.shellStatus,
            serverAddress: model.snapshot.serverAddress,
            activeClients: model.presentedActiveSessionCountText,
            activeWork: model.presentedActiveWorkCount.map(String.init) ?? "Unavailable",
            readyImages: model.readyImageCount
        )
    }

    private var statusTint: Color {
        StudioPalette.shellStatusColor(presentation.status)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.medium) {
            header

            if !presentation.metrics.isEmpty {
                Divider()
                metrics
            }

            Divider()

            VStack(spacing: StudioSpacing.small) {
                StudioServerToggle(fillsWidth: true)
                    .accessibilityIdentifier(StudioControlID.MenuBar.server)

                StudioRunChecksButton(
                    fillsWidth: true,
                    accessibilityIdentifier: StudioControlID.MenuBar.runDiagnostics
                )
            }

            HStack(spacing: StudioSpacing.small) {
                destinationButton(
                    "Diagnostics",
                    symbol: "stethoscope",
                    accessibilityIdentifier: StudioControlID.MenuBar.diagnostics
                ) {
                    model.navigate(to: .diagnostics)
                    openMainWindow()
                }

                destinationButton(
                    "Operations",
                    symbol: "clock.arrow.circlepath",
                    accessibilityIdentifier: StudioControlID.MenuBar.operations
                ) {
                    model.presentOperations()
                    openMainWindow()
                }
            }

            Divider()

            HStack(spacing: StudioSpacing.medium) {
                Button("Open \(StudioBrand.displayName)", systemImage: "macwindow") {
                    openMainWindow()
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier(StudioControlID.MenuBar.open)

                SettingsLink {
                    Label("Settings", systemImage: "gearshape")
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier(StudioControlID.MenuBar.settings)

                Spacer(minLength: 0)

                Button("Quit") { NSApp.terminate(nil) }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier(StudioControlID.MenuBar.quit)
            }
            .font(StudioTypography.caption)
        }
        .padding(StudioSpacing.large)
        .frame(width: 336)
        .onAppear {
            model.refreshHelperStatus()
            model.reconcileServiceState()
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: StudioSpacing.medium) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 42, height: 42)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(StudioBrand.displayName)
                    .font(StudioTypography.sectionTitle)
                Text(presentation.subtitle)
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 0)

            StudioStatusPill(
                text: presentation.status.title,
                symbol: presentation.status.symbol,
                color: statusTint
            )
            .accessibilityIdentifier("menubar.status")
        }
    }

    private var metrics: some View {
        Grid(alignment: .leading, horizontalSpacing: StudioSpacing.large, verticalSpacing: StudioSpacing.xSmall) {
            ForEach(presentation.metrics) { metric in
                GridRow {
                    Text(metric.title)
                        .foregroundStyle(.secondary)
                    Text(metric.value)
                        .font(.callout.weight(.medium).monospacedDigit())
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(metric.title)
                .accessibilityValue(metric.value)
            }
        }
        .font(StudioTypography.caption)
    }

    private func destinationButton(
        _ title: String,
        symbol: String,
        accessibilityIdentifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier(accessibilityIdentifier)
    }

    private func openMainWindow() {
        if let window = NSApp.windows.first(where: { $0.identifier == StudioWindowIdentity.main }) {
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "main")
        }
        NSApp.activate()
    }
}
