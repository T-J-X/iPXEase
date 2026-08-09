import SwiftUI

enum StudioWorkspaceLayoutPolicy {
    static let minimumInspectorWidthWithSidebar: CGFloat = 1_270
    static let minimumInspectorWidthWithoutSidebar: CGFloat = 1_020

    static func inspectorFits(width: CGFloat, sidebarVisible: Bool) -> Bool {
        width >= (sidebarVisible
            ? minimumInspectorWidthWithSidebar
            : minimumInspectorWidthWithoutSidebar)
    }

    static func shouldRecordGeometryUpdate(
        from currentWidth: CGFloat,
        to proposedWidth: CGFloat,
        sidebarVisible: Bool
    ) -> Bool {
        abs(currentWidth - proposedWidth) >= 0.5
            || inspectorFits(width: currentWidth, sidebarVisible: sidebarVisible)
                != inspectorFits(width: proposedWidth, sidebarVisible: sidebarVisible)
            || inspectorFits(width: currentWidth, sidebarVisible: !sidebarVisible)
                != inspectorFits(width: proposedWidth, sidebarVisible: !sidebarVisible)
    }
}

struct StudioRootView: View {
    @Environment(StudioAppModel.self) private var model
    @AppStorage("PXEStudio.hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @AppStorage("PXEStudio.sidebarVisible") private var sidebarVisible = true
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var workspaceWidth: CGFloat = 0

    var body: some View {
        @Bindable var model = model
        let inspectorPresentation = Binding(
            get: { model.isInspectorVisibleInWorkspace },
            set: { isPresented in
                guard model.canPresentInspector else { return }
                model.isInspectorPresented = isPresented
            }
        )

        ZStack {
            StudioWorkspaceBackground()

            NavigationSplitView(columnVisibility: $columnVisibility) {
                StudioSidebar(selection: $model.destination)
                    .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 252)
            } detail: {
                destinationView
                    .background(Color.clear)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .navigationSplitViewStyle(.balanced)
            .inspector(isPresented: inspectorPresentation) {
                if let inspectorContent = model.inspectorContent {
                    StudioInspectorView(content: inspectorContent)
                        .inspectorColumnWidth(min: 260, ideal: 310, max: 420)
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .secondaryAction) {
                Button {
                    model.isShowingOperations = true
                } label: {
                    Label(
                        model.activeOperations.isEmpty
                            ? "Operations"
                            : "Operations (\(model.activeOperations.count))",
                        systemImage: model.activeOperations.isEmpty
                            ? "clock.arrow.circlepath"
                            : "clock.badge.exclamationmark"
                    )
                }
                .help("Show active work, items requiring attention, and recent outcomes")
                .accessibilityIdentifier("toolbar.operations")

                Button {
                    model.isInspectorPresented.toggle()
                } label: {
                    Label(
                        model.isInspectorVisibleInWorkspace ? "Hide Inspector" : "Show Inspector",
                        systemImage: "sidebar.trailing"
                    )
                }
                .disabled(!model.canPresentInspector)
                .help(inspectorHelp)
                .accessibilityIdentifier("toolbar.inspector")
            }

            ToolbarItem(placement: .primaryAction) {
                StudioServerToggle()
                    .accessibilityIdentifier("toolbar.server")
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
            StudioOnboardingView(
                completion: {
                    hasCompletedOnboarding = true
                    model.isShowingOnboarding = false
                },
                postpone: {
                    model.isShowingOnboarding = false
                }
            )
            .environment(model)
        }
        .sheet(isPresented: $model.isShowingOperations) {
            StudioOperationsView()
                .environment(model)
        }
        .onAppear {
            columnVisibility = sidebarVisible ? .all : .detailOnly
            model.refreshHelperStatus()
            model.refreshNetworkInterfaces()
            model.startHeartbeatLoop()
            model.reconcileServiceState()
            model.refreshLibrarySources()
            if !hasCompletedOnboarding {
                model.isShowingOnboarding = true
            }
        }
        .onChange(of: columnVisibility) { _, visibility in
            sidebarVisible = visibility != .detailOnly
            updateInspectorFit()
        }
        .onGeometryChange(for: CGFloat.self) { geometry in
            geometry.size.width
        } action: { width in
            guard StudioWorkspaceLayoutPolicy.shouldRecordGeometryUpdate(
                from: workspaceWidth,
                to: width,
                sidebarVisible: sidebarVisible
            ) else { return }
            workspaceWidth = width
            updateInspectorFit()
        }
    }

    private var inspectorHelp: String {
        if !StudioWorkspaceLayoutPolicy.inspectorFits(
            width: workspaceWidth,
            sidebarVisible: sidebarVisible
        ) {
            return "Widen the window to show the inspector"
        }
        return model.isInspectorVisibleInWorkspace
            ? "Hide Inspector (⌥⌘I)"
            : "Show Inspector (⌥⌘I)"
    }

    private func updateInspectorFit() {
        let fits = StudioWorkspaceLayoutPolicy.inspectorFits(
            width: workspaceWidth,
            sidebarVisible: sidebarVisible
        )
        guard model.inspectorFitsCurrentWindow != fits else { return }
        model.inspectorFitsCurrentWindow = fits
    }

    @ViewBuilder
    private var destinationView: some View {
        switch model.destination {
        case .overview: StudioOverviewView()
        case .images: StudioImageLibraryView()
        case .downloads: StudioDownloadsView()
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
            Section("Prepare") {
                sidebarRow(.overview)
                sidebarRow(.images, badge: model.snapshot.images.count)
                sidebarRow(.downloads, badge: activeDownloadCount)
                sidebarRow(.profiles, badge: model.snapshot.profiles.filter(\.isEnabled).count)
            }

            Section("Operate") {
                sidebarRow(.devices, badge: model.snapshot.activeSessionCount)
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
                    StudioLiveDot(isLive: model.isConfirmedOnline)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.snapshot.shellStatusTitle).font(StudioTypography.status)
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
                .accessibilityIdentifier("sidebar.settings")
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
        .accessibilityIdentifier("sidebar.\(destination.id)")
    }

    private var activeDownloadCount: Int {
        model.downloadListing.jobs.filter { job in
            switch job.state {
            case .queued, .preflighting, .downloading, .verifying, .importing:
                true
            case .paused, .completed, .failed, .cancelled, .interrupted:
                false
            }
        }.count
    }
}

struct StudioInspectorView: View {
    let content: StudioInspectorContent

    var body: some View {
        ZStack {
            Color(nsColor: .underPageBackgroundColor).ignoresSafeArea()
            Group {
                switch content {
                case .server:
                    StudioServerInspector()
                case let .image(image):
                    StudioImageInspector(image: image)
                case let .imageSelection(images):
                    StudioImageSelectionInspector(images: images)
                case let .profile(profile):
                    StudioProfileInspector(profile: profile)
                case let .session(session):
                    StudioSessionInspector(session: session)
                }
            }
        }
        .accessibilityIdentifier("workspace.inspector")
    }
}

private struct StudioServerInspector: View {
    @Environment(StudioAppModel.self) private var model

    private var blockers: [StudioDiagnosticCheck] {
        model.snapshot.diagnostics.filter { $0.status == .failed || $0.status == .warning }
    }

    private var unhealthyServices: [StudioServiceState] {
        model.snapshot.services.filter {
            !$0.isHealthy && $0.lifecycle != .stopped && $0.lifecycle != .unavailable
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                inspectorHeader
                Divider()
                phaseContent
                Divider()
                Text("PXE Studio uses ProxyDHCP only. Your router remains the sole DHCP address authority.")
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(StudioSpacing.xLarge)
        }
    }

    private var inspectorHeader: some View {
        HStack(spacing: StudioSpacing.medium) {
            Image(systemName: model.snapshot.shellStatusSymbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(StudioPalette.shellStatusColor(model.snapshot))
                .frame(width: 38, height: 38)
                .background(StudioPalette.shellStatusColor(model.snapshot).opacity(0.11), in: RoundedRectangle(cornerRadius: StudioRadius.group))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Server").font(StudioTypography.sectionTitle)
                Text(model.snapshot.shellStatusTitle).font(StudioTypography.status)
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
                    value: model.preflightState.title,
                    symbol: model.preflightState == .passed ? "checkmark.circle" : "stethoscope"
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
                    .disabled(!model.canRunDiagnostics)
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
                StudioPropertyRow(title: "Active clients", value: model.snapshot.activeSessionCountText, symbol: "laptopcomputer")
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
                    .disabled(!model.canRunDiagnostics)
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
        model.snapshot.currentThroughputText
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
                Image(systemName: model.snapshot.shellStatusSymbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(StudioPalette.shellStatusColor(model.snapshot))
                    .frame(width: 36, height: 36)
                    .background(StudioPalette.shellStatusColor(model.snapshot).opacity(0.11), in: RoundedRectangle(cornerRadius: StudioRadius.group))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("PXE Studio").font(.headline)
                    Text(model.isConfirmedOnline ? "Live on \(model.snapshot.serverAddress)" : model.snapshot.shellStatusTitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                StudioLiveDot(isLive: model.isConfirmedOnline)
            }

            if model.isConfirmedOnline {
                HStack {
                    menuMetric("Clients", model.snapshot.activeSessionCountText)
                    Divider().frame(height: 28)
                    menuMetric("Active work", model.activeWorkCountText)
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

            Button("Operations", systemImage: "clock.arrow.circlepath") {
                model.isShowingOperations = true
                openMainWindow()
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
        if let window = NSApp.windows.first(where: { $0.identifier == StudioWindowIdentity.main }) {
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "main")
        }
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
