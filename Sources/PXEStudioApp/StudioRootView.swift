import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct StudioRootView: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @AppStorage("PXEStudio.hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @AppStorage("PXEStudio.sidebarVisible") private var sidebarVisible = true
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var didOpenFixtureSettings = false

    var body: some View {
        @Bindable var model = model

        ZStack {
            StudioWorkspaceBackground()

            NavigationSplitView(columnVisibility: $columnVisibility) {
                StudioSidebar(selection: $model.destination)
                    .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 252)
            } detail: {
                destinationView
                    .background(Color.clear)
            }
            .navigationSplitViewStyle(.balanced)
            .inspector(isPresented: $model.isInspectorPresented) {
                StudioInspectorView()
                    .inspectorColumnWidth(min: 260, ideal: 310, max: 420)
            }
        }
        .toolbar {
            ToolbarItem(placement: .automatic) {
                StudioStatusPill(
                    text: model.snapshot.phase.title,
                    symbol: model.snapshot.phase.symbol,
                    color: StudioPalette.phaseColor(model.snapshot.phase)
                )
                .help("Server status: \(model.snapshot.phase.title)")
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    model.isShowingImporter = true
                } label: {
                    Label("Import ISO", systemImage: "square.and.arrow.down")
                }
                .disabled(model.isImporting)
                .help(model.isImporting ? "Wait for the current import to finish" : "Add an ISO to the managed library")

                StudioServerToggle()

                Button {
                    model.isInspectorPresented.toggle()
                } label: {
                    Label(
                        model.isInspectorPresented ? "Hide Inspector" : "Show Inspector",
                        systemImage: "sidebar.trailing"
                    )
                }
                .disabled(!model.canPresentInspector)
                .help(model.isInspectorPresented ? "Hide Inspector (⌥⌘I)" : "Show Inspector (⌥⌘I)")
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
            columnVisibility = ProcessInfo.processInfo.environment["PXE_STUDIO_DEMO_MODE"] == "1"
                ? .all
                : sidebarVisible ? .all : .detailOnly
            if let width = ProcessInfo.processInfo.environment["PXE_STUDIO_FIXTURE_WIDTH"].flatMap(Double.init),
               let height = ProcessInfo.processInfo.environment["PXE_STUDIO_FIXTURE_HEIGHT"].flatMap(Double.init) {
                if width < 1_100 {
                    model.isInspectorPresented = false
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    guard let window = NSApp.mainWindow ?? NSApp.windows.first(where: { $0.canBecomeMain }) else { return }
                    window.setContentSize(NSSize(width: width, height: height))
                    window.center()
                }
            }
            model.refreshHelperStatus()
            model.refreshNetworkInterfaces()
            model.startHeartbeatLoop()
            model.reconcileServiceState()
            model.refreshLibrarySources()
            if ProcessInfo.processInfo.environment["PXE_STUDIO_IMAGE_SELECTION"] == "multiple" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    model.selectedImageIDs = Set(model.snapshot.images.prefix(2).map(\.id))
                }
            }
            if ProcessInfo.processInfo.environment["PXE_STUDIO_OPEN_SETTINGS"] == "1", !didOpenFixtureSettings {
                didOpenFixtureSettings = true
                DispatchQueue.main.async { openSettings() }
            }
            if ProcessInfo.processInfo.environment["PXE_STUDIO_SHOW_ONBOARDING"] == "1" {
                model.isShowingOnboarding = true
            } else if !hasCompletedOnboarding && ProcessInfo.processInfo.environment["PXE_STUDIO_SKIP_ONBOARDING"] != "1" {
                model.isShowingOnboarding = true
            }
        }
        .onChange(of: columnVisibility) { _, visibility in
            sidebarVisible = visibility != .detailOnly
        }
    }

    @ViewBuilder
    private var destinationView: some View {
        VStack(spacing: 0) {
            if model.isLocalPreview {
                StudioLocalPreviewIndicator()
                    .padding(.horizontal, StudioSpacing.xLarge)
                    .padding(.top, StudioSpacing.large)
                    .padding(.bottom, StudioSpacing.medium)
            }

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
}

private struct StudioSidebar: View {
    @Environment(StudioAppModel.self) private var model
    @Binding var selection: StudioDestination

    var body: some View {
        List(selection: $selection) {
            Section("Prepare") {
                sidebarRow(.overview)
                sidebarRow(.images, badge: model.snapshot.images.count)
                sidebarRow(.profiles, badge: model.snapshot.profiles.filter(\.isEnabled).count)
            }

            Section("Operate") {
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
            VStack(spacing: StudioSpacing.small) {
                Divider()
                HStack(spacing: StudioSpacing.small) {
                    StudioLiveDot(isLive: model.isOnline)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.snapshot.phase.title).font(StudioTypography.status)
                        Text("\(model.snapshot.serverAddress) · \(model.snapshot.selectedInterface)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)

                SettingsLink {
                    Label("Settings", systemImage: "gearshape")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .font(.callout)
                .help("Open PXE Studio Settings")
            }
            .padding(.horizontal, StudioSpacing.medium)
            .padding(.bottom, StudioSpacing.small)
            .background(.bar)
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
            Image(systemName: destination.symbol).symbolRenderingMode(.hierarchical)
        }
        .tag(destination)
        .help(destination.title)
        .accessibilityLabel(destination.title + (badge.map { ", \($0) items" } ?? ""))
    }
}

struct StudioInspectorView: View {
    @Environment(StudioAppModel.self) private var model

    var body: some View {
        ZStack {
            Color(nsColor: .underPageBackgroundColor).ignoresSafeArea()
            Group {
                switch model.destination {
                case .images:
                    if model.selectedImages.count > 1 {
                        StudioImageSelectionInspector(images: model.selectedImages)
                    } else if let image = model.selectedImage {
                        StudioImageInspector(image: image)
                    } else {
                        inspectorEmpty("Select an image", detail: "Choose one image for details or several for a bulk summary.", symbol: "square.stack.3d.up")
                    }
                case .profiles:
                    if let profile = model.selectedProfile {
                        StudioProfileInspector(profile: profile)
                    } else {
                        inspectorEmpty("Select a profile", detail: "Inspect firmware, timeout, readiness, and menu position.", symbol: "list.bullet.rectangle")
                    }
                case .devices:
                    if let session = model.selectedSession {
                        StudioSessionInspector(session: session)
                    } else {
                        StudioServerInspector()
                    }
                default:
                    StudioServerInspector()
                }
            }
        }
    }

    private func inspectorEmpty(_ title: String, detail: String, symbol: String) -> some View {
        ContentUnavailableView(
            title,
            systemImage: symbol,
            description: Text(detail)
        )
        .padding(StudioSpacing.large)
    }
}

private struct StudioServerInspector: View {
    @Environment(StudioAppModel.self) private var model

    private var blockers: [StudioDiagnosticCheck] {
        model.snapshot.diagnostics.filter { $0.status == .failed || $0.status == .warning }
    }

    private var unhealthyServices: [StudioServiceState] {
        model.snapshot.services.filter { !$0.isHealthy && $0.detail != "Stopped" }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                inspectorHeader
                Divider()
                phaseContent
                Divider()
                StudioServerToggle()
                Text("PXE Studio uses ProxyDHCP only. Your router remains the sole DHCP address authority.")
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(StudioSpacing.xLarge)
        }
        .navigationTitle("Server Inspector")
    }

    private var inspectorHeader: some View {
        HStack(spacing: StudioSpacing.medium) {
            Image(systemName: model.snapshot.phase.symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(StudioPalette.phaseColor(model.snapshot.phase))
                .frame(width: 38, height: 38)
                .background(StudioPalette.phaseColor(model.snapshot.phase).opacity(0.11), in: RoundedRectangle(cornerRadius: StudioRadius.group))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Server").font(StudioTypography.sectionTitle)
                Text(model.snapshot.phase.title).font(StudioTypography.status)
                Text(model.serviceModeDescription).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var phaseContent: some View {
        switch model.snapshot.phase {
        case .offline:
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                Text("Offline configuration").font(StudioTypography.groupTitle)
                commonProperties
                StudioPropertyRow(
                    title: "Preflight",
                    value: model.snapshot.diagnostics.isEmpty ? "Not run" : blockers.isEmpty ? "Passed" : "\(blockers.count) item\(blockers.count == 1 ? "" : "s") need attention",
                    symbol: blockers.isEmpty && !model.snapshot.diagnostics.isEmpty ? "checkmark.circle" : "stethoscope"
                )
                if let blocker = blockers.first {
                    StudioNotice(
                        title: blocker.title,
                        detail: blocker.remediation ?? blocker.detail,
                        symbol: blocker.status == .failed ? "xmark.octagon.fill" : "exclamationmark.triangle.fill",
                        tint: StudioPalette.diagnosticColor(blocker.status),
                        actionTitle: "Diagnostics"
                    ) { model.destination = .diagnostics }
                } else {
                    Button("Run Preflight") {
                        model.destination = .diagnostics
                        model.runDiagnostics()
                    }
                    .disabled(model.isPerformingCommand)
                }
            }
        case .starting:
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                Text("Starting services").font(StudioTypography.groupTitle)
                ProgressView().controlSize(.small)
                Text(model.lastCommandLabel ?? "Validating the interface, ports, and service dependencies…")
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                ForEach(model.snapshot.services) { service in
                    StudioPropertyRow(title: service.kind.rawValue, value: service.detail, symbol: service.kind.symbol)
                }
            }
        case .online:
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                Text("Live service").font(StudioTypography.groupTitle)
                commonProperties
                StudioPropertyRow(title: "Ready images", value: "\(model.readyImageCount)", symbol: "checkmark.seal")
                StudioPropertyRow(title: "Active clients", value: "\(model.snapshot.activeSessions.count)", symbol: "laptopcomputer")
                StudioPropertyRow(title: "Throughput", value: currentThroughput, symbol: "arrow.up.arrow.down", monospaced: true)
                Text("Service health").font(StudioTypography.groupTitle).padding(.top, StudioSpacing.xSmall)
                ForEach(model.snapshot.services) { service in
                    StudioPropertyRow(
                        title: service.kind.rawValue,
                        value: service.detail,
                        symbol: service.isHealthy ? "checkmark.circle.fill" : "circle"
                    )
                }
            }
        case .degraded:
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                StudioNotice(
                    title: "Service degraded",
                    detail: degradedEvidence,
                    symbol: "exclamationmark.octagon.fill",
                    tint: StudioPalette.amber,
                    actionTitle: "Open Diagnostics"
                ) { model.destination = .diagnostics }
                commonProperties
                Button("Retry Diagnostics") { model.runDiagnostics() }
                    .disabled(model.isPerformingCommand)
            }
        case .stopping:
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                Text("Stopping safely").font(StudioTypography.groupTitle)
                ProgressView().controlSize(.small)
                Text("PXE Studio is closing listeners and temporary shares. Keep the app open until Offline is confirmed.")
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var commonProperties: some View {
        Group {
            StudioPropertyRow(title: "Address", value: model.snapshot.serverAddress, symbol: "number", monospaced: true)
            StudioPropertyRow(title: "Interface", value: model.snapshot.interfaceLabel, symbol: "cable.connector")
            StudioPropertyRow(title: "Mode", value: "ProxyDHCP only", symbol: "shield.lefthalf.filled")
        }
    }

    private var currentThroughput: String {
        let value = model.snapshot.throughput.last?.megabytesPerSecond ?? 0
        return value < 0.1 ? "No active transfer" : String(format: "%.1f MB/s", value)
    }

    private var degradedEvidence: String {
        if let diagnostic = blockers.first { return diagnostic.detail }
        if let service = unhealthyServices.first { return "\(service.kind.rawValue): \(service.detail)" }
        return model.presentedError ?? "The helper reported a degraded state without service-level evidence. Run Diagnostics before retrying."
    }
}

struct StudioMenuBarView: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.medium) {
            HStack(spacing: StudioSpacing.medium) {
                Image(systemName: model.snapshot.phase.symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(StudioPalette.phaseColor(model.snapshot.phase))
                    .frame(width: 36, height: 36)
                    .background(StudioPalette.phaseColor(model.snapshot.phase).opacity(0.11), in: RoundedRectangle(cornerRadius: StudioRadius.group))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("PXE Studio").font(.headline)
                    Text(model.isOnline ? "Live on \(model.snapshot.serverAddress)" : "Server \(model.snapshot.phase.title.lowercased())")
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

            StudioServerToggle().frame(maxWidth: .infinity)

            if model.snapshot.phase == .degraded {
                Button("Open Diagnostics", systemImage: "stethoscope") {
                    model.destination = .diagnostics
                    openMainWindow()
                }
            }

            Divider()

            HStack {
                Button("Open PXE Studio") { openMainWindow() }.buttonStyle(.borderless)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.borderless)
            }
        }
        .padding(StudioSpacing.large)
        .frame(width: 320)
    }

    private func openMainWindow() {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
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
