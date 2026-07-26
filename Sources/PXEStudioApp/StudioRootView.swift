import SwiftUI
import UniformTypeIdentifiers

struct StudioRootView: View {
    @Environment(StudioAppModel.self) private var model
    @AppStorage("PXEStudio.hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    var body: some View {
        @Bindable var model = model

        ZStack {
            StudioWorkspaceBackground()

            NavigationSplitView(columnVisibility: $columnVisibility) {
                StudioSidebar(selection: $model.destination)
                    .navigationSplitViewColumnWidth(min: 210, ideal: 238, max: 270)
            } content: {
                destinationView
                    .navigationSplitViewColumnWidth(min: 620, ideal: 850)
                    .background(Color.clear)
            } detail: {
                StudioInspectorView()
                    .navigationSplitViewColumnWidth(min: 270, ideal: 310, max: 370)
            }
            .navigationSplitViewStyle(.balanced)
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                StudioStatusPill(
                    text: model.snapshot.phase.title,
                    symbol: model.isOnline ? "dot.radiowaves.left.and.right" : "circle",
                    color: StudioPalette.phaseColor(model.snapshot.phase)
                )

                Button {
                    model.isShowingImporter = true
                } label: {
                    Label("Import ISO", systemImage: "square.and.arrow.down")
                }
                .disabled(model.isImporting)
                .help("Add a Linux or Windows ISO to the managed library")

                StudioServerToggle()
            }
        }
        .fileImporter(
            isPresented: $model.isShowingImporter,
            allowedContentTypes: [.pxeISOImage],
            allowsMultipleSelection: false,
            onCompletion: model.handleImportResult
        )
        .alert(
            "PXE Studio couldn’t complete that action",
            isPresented: Binding(
                get: { model.presentedError != nil },
                set: { if !$0 { model.presentedError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { model.presentedError = nil }
        } message: {
            Text(model.presentedError ?? "Unknown error")
        }
        .sheet(isPresented: $model.isShowingOnboarding) {
            StudioOnboardingView {
                hasCompletedOnboarding = true
                model.isShowingOnboarding = false
            }
            .environment(model)
        }
        .onAppear {
            model.refreshHelperStatus()
            model.refreshNetworkInterfaces()
            model.startHeartbeatLoop()
            model.reconcileServiceState()
            if !hasCompletedOnboarding {
                model.isShowingOnboarding = true
            }
        }
    }

    @ViewBuilder
    private var destinationView: some View {
        switch model.destination {
        case .overview: StudioOverviewView()
        case .images: StudioImageLibraryView()
        case .profiles: StudioBootProfilesView()
        case .devices: StudioDevicesView()
        case .network: StudioNetworkServicesView()
        case .activity: StudioActivityView()
        case .diagnostics: StudioDiagnosticsView()
        }
    }
}

private struct StudioSidebar: View {
    @Environment(StudioAppModel.self) private var model
    @Binding var selection: StudioDestination

    var body: some View {
        List(selection: $selection) {
            Section("Studio") {
                sidebarRow(.overview)
                sidebarRow(.images, badge: model.snapshot.images.count)
                sidebarRow(.profiles, badge: model.snapshot.profiles.filter(\.isEnabled).count)
            }

            Section("Observe") {
                sidebarRow(.devices, badge: model.snapshot.activeSessions.count)
                sidebarRow(.network)
                sidebarRow(.activity)
                sidebarRow(
                    .diagnostics,
                    badge: model.snapshot.diagnostics.filter { $0.status == .warning || $0.status == .failed }.count
                )
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                Divider()
                HStack(spacing: 10) {
                    StudioLiveDot(isLive: model.isOnline)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.snapshot.phase.title)
                            .font(.caption.weight(.semibold))
                        Text("\(model.snapshot.serverAddress) · \(model.snapshot.selectedInterface)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                SettingsLink {
                    Label("Settings", systemImage: "gearshape")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .font(.callout)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
            .background(.ultraThinMaterial)
        }
        .navigationTitle("PXE Studio")
    }

    private func sidebarRow(_ destination: StudioDestination, badge: Int? = nil) -> some View {
        Label {
            HStack {
                Text(destination.title)
                Spacer()
                if let badge, badge > 0 {
                    Text("\(badge)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                }
            }
        } icon: {
            Image(systemName: destination.symbol)
                .symbolRenderingMode(.hierarchical)
        }
        .tag(destination)
        .accessibilityLabel(destination.title + (badge.map { ", \($0) items" } ?? ""))
    }
}

struct StudioInspectorView: View {
    @Environment(StudioAppModel.self) private var model

    var body: some View {
        ZStack {
            StudioWorkspaceBackground()
            Group {
                switch model.destination {
                case .images:
                    if let image = model.selectedImage {
                        StudioImageInspector(image: image)
                    } else {
                        inspectorEmpty("Select an image", symbol: "square.stack.3d.up")
                    }
                case .devices:
                    if let session = model.selectedSession {
                        StudioSessionInspector(session: session)
                    } else {
                        inspectorEmpty("Select a device", symbol: "laptopcomputer")
                    }
                default:
                    StudioServerInspector()
                }
            }
        }
    }

    private func inspectorEmpty(_ title: String, symbol: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 28))
                .foregroundStyle(.tertiary)
            Text(title)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct StudioServerInspector: View {
    @Environment(StudioAppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Server")
                    .font(.title2.weight(.semibold))

                HStack(spacing: 12) {
                    ZStack {
                        Circle().fill(StudioPalette.phaseColor(model.snapshot.phase).opacity(0.13))
                        Image(systemName: "server.rack")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(StudioPalette.phaseColor(model.snapshot.phase))
                    }
                    .frame(width: 50, height: 50)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.snapshot.phase.title)
                            .font(.headline)
                        Text(model.serviceModeDescription)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Divider()

                inspectorRow("Address", model.snapshot.serverAddress, symbol: "number")
                inspectorRow("Interface", model.snapshot.interfaceLabel, symbol: "cable.connector")
                inspectorRow("Mode", "ProxyDHCP only", symbol: "shield.lefthalf.filled")
                inspectorRow("Ready images", "\(model.readyImageCount)", symbol: "checkmark.seal")
                inspectorRow("Active clients", "\(model.snapshot.activeSessions.count)", symbol: "laptopcomputer")

                Divider()

                StudioServerToggle()
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text("PXE Studio never assigns client IP addresses. Your router remains the only DHCP authority.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(22)
        }
    }

    private func inspectorRow(_ title: String, _ value: String, symbol: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(StudioPalette.cyan)
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.callout.weight(.medium)).textSelection(.enabled)
            }
            Spacer()
        }
        .accessibilityElement(children: .combine)
    }
}

struct StudioMenuBarView: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(StudioPalette.phaseColor(model.snapshot.phase).opacity(0.14))
                    Image(systemName: model.isOnline ? "dot.radiowaves.left.and.right" : "network")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(StudioPalette.phaseColor(model.snapshot.phase))
                }
                .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("PXE Studio").font(.headline)
                    Text(model.isOnline ? "Live on \(model.snapshot.serverAddress)" : "Server offline")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                StudioLiveDot(isLive: model.isOnline)
            }

            if model.isOnline {
                HStack {
                    menuMetric("Clients", "\(model.snapshot.activeSessions.count)")
                    Divider().frame(height: 28)
                    menuMetric("Active work", "\(model.activeWorkCount)")
                    Divider().frame(height: 28)
                    menuMetric("Images", "\(model.readyImageCount)")
                }
            }

            StudioServerToggle()
                .frame(maxWidth: .infinity)

            Divider()

            HStack {
                Button("Open PXE Studio") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                .buttonStyle(.borderless)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .buttonStyle(.borderless)
            }
        }
        .padding(16)
        .frame(width: 330)
    }

    private func menuMetric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.headline.monospacedDigit())
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
