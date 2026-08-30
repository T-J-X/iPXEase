import SwiftUI

enum StudioWorkspaceLayoutPolicy {
    // The value is compared with the detail-column geometry, not the full
    // window width. The sidebar has already been removed from that proposal.
    static let minimumInspectorWidthWithSidebar: CGFloat = 1_020
    static let minimumInspectorWidthWithoutSidebar: CGFloat = 1_020
    /// Width margin below the inspector breakpoint before a presented
    /// inspector is dismissed. Prevents the presentation from flipping while
    /// NavigationSplitView negotiates widths around the breakpoint: on
    /// macOS 27 beta, toggling the inspector column during a layout pass can
    /// re-enter AppKit constraint updates until the window throws
    /// NSGenericException ("more Update Constraints in Window passes than
    /// there are views in the window").
    static let inspectorHysteresisMargin: CGFloat = 24
    static func inspectorFits(width: CGFloat, sidebarVisible: Bool) -> Bool {
        width >= (sidebarVisible
            ? minimumInspectorWidthWithSidebar
            : minimumInspectorWidthWithoutSidebar)
    }

    /// Hysteresis-guarded inspector fit. Once presented, the inspector stays
    /// until the width falls a margin below the breakpoint; once dismissed,
    /// the breakpoint applies strictly. A monotonic decision around the
    /// boundary keeps the inspector column from being added/removed during a
    /// layout pass.
    static func stableInspectorFit(width: CGFloat, currentlyFits: Bool) -> Bool {
        if currentlyFits {
            return width >= minimumInspectorWidthWithoutSidebar - inspectorHysteresisMargin
        }
        return width >= minimumInspectorWidthWithoutSidebar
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

    /// Keep the Image Library's row topology stable while a wide workspace
    /// opens or closes its inspector. A responsive count is still used at the
    /// compact breakpoint, where four columns would make cards too narrow.
    static func imageLibraryColumnCount(inspectorFits: Bool) -> Int {
        inspectorFits ? 4 : 3
    }
}

struct StudioRootView: View {
    @Environment(StudioAppModel.self) private var model
    @AppStorage(PXEasePreferenceKeys.hasCompletedOnboarding) private var hasCompletedOnboarding = false
    @AppStorage(PXEasePreferenceKeys.sidebarVisible) private var sidebarVisible = true
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var workspaceWidth: CGFloat = 0
    @State private var hasPresentedOnboardingThisLaunch = false
    /// Deferred mirror of the inspector presentation. macOS 27 beta aborts
    /// with NSGenericException ("more Update Constraints in Window passes
    /// than there are views in the window") when the inspector column is
    /// presented or dismissed while NavigationSplitView is inside a layout
    /// pass. The mirror is only updated on a deferred MainActor tick, so the
    /// presentation never changes synchronously with the layout that
    /// triggered it; the model's live `isInspectorVisibleInWorkspace` stays
    /// authoritative for buttons and help text.
    @State private var inspectorPresentedInWorkspace = false
    /// Latch the hosted inspector content for the lifetime of the column.
    /// Replacing an image/profile/session view while AppKit is resizing the
    /// split view can trigger a second constraint pass from inside the first,
    /// especially while server heartbeats publish snapshots. The next open
    /// captures the latest selection without mutating the live column.
    @State private var inspectorContentInWorkspace: StudioInspectorContent?
    @State private var layoutReconcileScheduled = false

    var body: some View {
        @Bindable var model = model
        let inspectorPresentation = Binding(
            get: { inspectorPresentedInWorkspace },
            set: { isPresented in
                guard model.canPresentInspector else { return }
                if model.isInspectorPresented != isPresented {
                    model.isInspectorPresented = isPresented
                }
                scheduleLayoutReconcile()
            }
        )

        ZStack {
            StudioWorkspaceBackground()

            NavigationSplitView(columnVisibility: $columnVisibility) {
                StudioSidebar(selection: $model.destination)
                    .navigationSplitViewColumnWidth(min: 210, ideal: 236, max: 260)
            } detail: {
                destinationView
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .toolbar {
                        StudioPrimaryToolbar()
                    }
            }
            .navigationSplitViewStyle(.balanced)
            .groupBoxStyle(StudioControlRoomGroupBoxStyle())
            .inspector(isPresented: inspectorPresentation) {
                // Keep the inspector child topology stable while the model
                // refreshes helper/library state during launch and server
                // start. On macOS 27 beta 5, adding/removing the child from
                // this builder while NavigationSplitView is negotiating its
                // minimum sizes can re-enter AppKit constraint updates until
                // the window throws NSGenericException. The presentation
                // binding still controls whether the column is shown; the
                // fallback only keeps the hosted view's type/size stable.
                // The inspector column uses a FIXED width: a min/ideal/max
                // range makes SplitViewChildController update the child's
                // min/max size constraints whenever the inspector content
                // changes on a snapshot tick, and that size update re-enters
                // the window constraint cycle until AppKit aborts with
                // NSGenericException ('more Update Constraints in Window
                // passes than there are views in the window') on macOS 27
                // beta 5. A fixed width removes the per-tick size re-negotiation.
                StudioInspectorView(content: inspectorContentInWorkspace ?? .server)
                    .inspectorColumnWidth(310)
            }

            if let profileID = model.pendingWindowsSMBTokenRegenerationProfileID {
                StudioWindowsSMBTokenRenewalBanner(profileID: profileID)
                    .padding(StudioSpacing.xLarge)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(20)
            }
        }
        .animation(
            .snappy(duration: 0.24, extraBounce: 0.04),
            value: model.pendingWindowsSMBTokenRegenerationProfileID
        )
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .fileImporter(
            isPresented: $model.isShowingImporter,
            allowedContentTypes: [.pxeISOImage],
            allowsMultipleSelection: true,
            onCompletion: model.handleImportResult
        )
        .alert(
            "PXEase couldn’t complete that action",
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
            model.startQualificationCaptureIfRequested()
            if model.suppressesOnboarding {
                // Local dev lane / capture launch: onboarding and its
                // permission gates are bypassed for now.
                hasCompletedOnboarding = true
            } else if !hasCompletedOnboarding && !hasPresentedOnboardingThisLaunch {
                hasPresentedOnboardingThisLaunch = true
                model.isShowingOnboarding = true
            }
            scheduleLayoutReconcile()
        }
        .onChange(of: columnVisibility) { _, visibility in
            sidebarVisible = visibility != .detailOnly
            scheduleLayoutReconcile()
        }
        .onChange(of: model.destination) { _, _ in
            scheduleLayoutReconcile()
        }
        .onChange(of: model.isInspectorPresented) { _, _ in
            scheduleLayoutReconcile()
        }
        .onChange(of: model.inspectorContentAvailable) { _, _ in
            scheduleLayoutReconcile()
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
            scheduleLayoutReconcile()
        }
    }

    /// Coalesced, deferred workspace reconciliation. Layout-affecting state
    /// (inspector fit) and the inspector presentation must never change
    /// synchronously from inside a layout pass: on macOS 27 beta the
    /// resulting constraint re-entry loops until AppKit aborts the process
    /// with NSGenericException. Every mutation therefore lands on the next
    /// MainActor tick, after the transaction that triggered it has committed.
    private func scheduleLayoutReconcile() {
        guard !layoutReconcileScheduled else { return }
        layoutReconcileScheduled = true
        Task { @MainActor in
            await Task.yield()
            layoutReconcileScheduled = false
            reconcileInspectorLayout()
        }
    }

    private func reconcileInspectorLayout() {
        updateInspectorFit()
        let canShow = model.canPresentInspector
        let shouldShow = model.isInspectorPresented && canShow
        if shouldShow {
            if !inspectorPresentedInWorkspace {
                inspectorContentInWorkspace = model.inspectorContent ?? .server
                inspectorPresentedInWorkspace = true
            }
        } else if inspectorPresentedInWorkspace {
            inspectorPresentedInWorkspace = false
            inspectorContentInWorkspace = nil
        }
        if model.isInspectorPresented, !model.inspectorFitsCurrentWindow {
            // The inspector was forced closed because the detail column no
            // longer fits it. Latch the dismissal by clearing the persisted
            // intent; otherwise the freed width would immediately re-present
            // and the two states would oscillate across transactions until
            // the window aborts (the pre-fix crash on ~1280pt windows).
            model.isInspectorPresented = false
        }
    }

    private func updateInspectorFit() {
        let effectiveFits = StudioWorkspaceLayoutPolicy.stableInspectorFit(
            width: workspaceWidth,
            currentlyFits: model.inspectorFitsCurrentWindow
        )
        guard model.inspectorFitsCurrentWindow != effectiveFits else { return }
        model.inspectorFitsCurrentWindow = effectiveFits
    }

    @ViewBuilder
    private var destinationView: some View {
        switch model.destination {
        case .overview: StudioOverviewView()
        case .images: StudioImageLibraryView()
        case .drivers: StudioDriverSourcesView()
        case .downloads: StudioDownloadsView()
        case .profiles: StudioBootProfilesView()
        case .devices: StudioDevicesView()
        case .network: StudioNetworkServicesView()
        case .activity: StudioActivityView()
        case .diagnostics: StudioDiagnosticsView()
        }
    }
}

private struct StudioPrimaryToolbar: ToolbarContent {
    @ToolbarContentBuilder
    var body: some ToolbarContent {
        if #available(macOS 26.1, *) {
            StudioPrioritizedPrimaryToolbar()
        } else {
            StudioFallbackPrimaryToolbar()
        }
    }
}

@available(macOS 26.1, *)
private struct StudioPrioritizedPrimaryToolbar: ToolbarContent {
    @ToolbarContentBuilder
    var body: some ToolbarContent {
        ToolbarSpacer(.flexible)

        ToolbarItem {
            StudioOperationsToolbarButton()
        }
        .visibilityPriority(.low)

        ToolbarSpacer(.fixed)

        ToolbarItem {
            StudioServerToggle(minimumWidth: 104)
                .accessibilityIdentifier(StudioControlID.Toolbar.server)
        }
        .visibilityPriority(.high)

        ToolbarItem {
            StudioInspectorToolbarButton()
        }
        .visibilityPriority(.high)
    }
}

private struct StudioFallbackPrimaryToolbar: ToolbarContent {
    @ToolbarContentBuilder
    var body: some ToolbarContent {
        ToolbarSpacer(.flexible)

        ToolbarItem {
            StudioOperationsToolbarButton()
        }

        ToolbarSpacer(.fixed)

        ToolbarItem {
            StudioServerToggle(minimumWidth: 104)
                .accessibilityIdentifier(StudioControlID.Toolbar.server)
        }

        ToolbarItem {
            StudioInspectorToolbarButton()
        }
    }
}

private struct StudioOperationsToolbarButton: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button {
            model.presentOperations()
        } label: {
            Label(
                "Operations",
                systemImage: model.activeOperations.isEmpty
                    ? "clock.arrow.circlepath"
                    : "clock.badge.exclamationmark"
            )
        }
        .help("Show active work and recent history (⇧⌘0)")
        .foregroundStyle(colorScheme == .dark ? Color.white : Color.primary)
        .accessibilityLabel(
            model.activeOperations.isEmpty
                ? "Operations"
                : "Operations, \(model.activeOperations.count) active"
        )
        .accessibilityIdentifier(StudioControlID.Toolbar.operations)
    }
}

private struct StudioInspectorToolbarButton: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button {
            model.toggleRightPanel()
        } label: {
            Label(
                model.isRightPanelVisibleInWorkspace ? "Hide Inspector" : "Show Inspector",
                systemImage: "sidebar.trailing"
            )
        }
        .studioControlAvailability(model.inspectorControlAvailability)
        .foregroundStyle(colorScheme == .dark ? Color.white : Color.primary)
        .accessibilityLabel(
            model.isRightPanelVisibleInWorkspace ? "Hide Right Panel" : "Show Right Panel"
        )
        .accessibilityIdentifier(StudioControlID.Toolbar.inspector)
        .accessibilityValue(model.isRightPanelVisibleInWorkspace ? "Expanded" : "Collapsed")
    }
}

private struct StudioSidebar: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Binding var selection: StudioDestination
    @FocusState private var focusedDestination: StudioDestination?
    @State private var hoveredDestination: StudioDestination?
    @State private var isSettingsHovered = false

    var body: some View {
        List {
            StudioSidebarBrandMark()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, StudioSpacing.small)
                .padding(.vertical, StudioSpacing.xSmall)
                .listRowInsets(.init())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

            Section {
                sidebarRow(.overview)
            } header: {
                StudioSidebarSectionHeader("Home")
            }

            Section {
                sidebarRow(.images, badge: model.snapshot.images.count)
                sidebarRow(.drivers, badge: model.windowsDriverSources.count)
                sidebarRow(.downloads, badge: activeDownloadCount)
                sidebarRow(.profiles, badge: model.snapshot.profiles.filter(\.isEnabled).count)
            } header: {
                StudioSidebarSectionHeader("Prepare")
            }

            Section {
                sidebarRow(.devices, badge: model.snapshot.activeSessionCount)
                sidebarRow(.network)
            } header: {
                StudioSidebarSectionHeader("Deploy")
            }

            Section {
                sidebarRow(.activity)
                sidebarRow(
                    .diagnostics,
                    badge: model.snapshot.diagnostics.filter { $0.status == .warning || $0.status == .failed }.count
                )
            } header: {
                StudioSidebarSectionHeader("Observe")
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background {
            StudioSidebarChromeSurface(tintOpacity: 0.82)
                .ignoresSafeArea()
        }
        .tint(StudioPalette.activeBlue)
        .onMoveCommand(perform: moveSelection)
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: StudioSpacing.small) {
                HStack(spacing: StudioSpacing.small) {
                    StudioLiveDot(isLive: model.isConfirmedOnline)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.shellStatus.title).font(StudioTypography.status)
                        Text(serviceLocation)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)

                if let observationNotice = model.serviceObservationNotice {
                    Text(observationNotice)
                        .font(.caption2)
                        .foregroundStyle(StudioPalette.amber)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .help(observationNotice)
                        .accessibilityIdentifier("sidebar.serviceObservationNotice")
                }

                SettingsLink {
                    Label("Settings", systemImage: "gearshape")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(isSettingsHovered ? StudioPalette.interactiveTiffany : Color.primary)
                        .padding(.horizontal, StudioSpacing.medium)
                        .padding(.vertical, StudioSpacing.small)
                        .background {
                            StudioSidebarRowBackground(
                                state: isSettingsHovered ? .hovered : .inactive
                            )
                        }
                        .contentShape(RoundedRectangle(
                            cornerRadius: StudioRadius.button,
                            style: .continuous
                        ))
                }
                .accessibilityIdentifier("sidebar.settings")
                .buttonStyle(.plain)
                .font(.callout)
                .help("Open PXEase Settings")
                .onHover { isSettingsHovered = $0 }
            }
            .padding(.horizontal, StudioSpacing.medium)
            .padding(.vertical, StudioSpacing.small)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { StudioSidebarChromeSurface(tintOpacity: 0.68) }
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(StudioPalette.interactiveTiffany.opacity(0.18))
                    .frame(height: 1)
            }
        }
        .navigationTitle(StudioBrand.displayName)
    }

    private func sidebarRow(_ destination: StudioDestination, badge: Int? = nil) -> some View {
        let isSelected = selection == destination
        let isHovered = hoveredDestination == destination
        let selectedForeground = colorScheme == .dark ? Color.white : StudioPalette.activeBlue
        let inactiveIcon = colorScheme == .dark
            ? Color.white.opacity(0.78)
            : StudioPalette.activeBlue.opacity(0.86)
        let visualState: StudioSidebarRowVisualState = isSelected
            ? .selected
            : isHovered ? .hovered : .inactive

        return Button {
            selection = destination
            focusedDestination = destination
        } label: {
            Label {
                HStack {
                    Text(destination.title)
                    Spacer(minLength: StudioSpacing.small)
                    if let badge, badge > 0 {
                        Text("\(badge)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(isSelected ? selectedForeground : Color.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                isSelected ? StudioPalette.activeBlue.opacity(0.14) : Color.secondary.opacity(0.12),
                                in: Capsule()
                            )
                    }
                }
            } icon: {
                Image(systemName: destination.symbol)
                    .symbolRenderingMode(.monochrome)
                    .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(
                        isSelected
                            ? selectedForeground
                            : isHovered ? StudioPalette.interactiveTiffany : inactiveIcon
                    )
                    .frame(width: 18)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(
                isSelected
                    ? selectedForeground
                    : isHovered ? StudioPalette.interactiveTiffany : Color.primary
            )
            .padding(.horizontal, StudioSpacing.medium)
            .padding(.vertical, 7)
            .background { StudioSidebarRowBackground(state: visualState) }
            .contentShape(RoundedRectangle(cornerRadius: StudioRadius.button, style: .continuous))
        }
        .buttonStyle(.plain)
        .focused($focusedDestination, equals: destination)
        .listRowInsets(.init(
            top: 2,
            leading: StudioSpacing.small,
            bottom: 2,
            trailing: StudioSpacing.small
        ))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .help(destination.title)
        .accessibilityLabel(destination.title + (badge.map { ", \($0) items" } ?? ""))
        .accessibilityValue(selection == destination ? "Selected" : "Not selected")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("sidebar.\(destination.id)")
        .onHover { isHovering in
            hoveredDestination = isHovering ? destination : nil
        }
    }

    private func moveSelection(_ direction: MoveCommandDirection) {
        let destinations = StudioDestination.allCases
        guard let currentIndex = destinations.firstIndex(of: selection) else { return }

        let nextIndex: Int
        switch direction {
        case .up:
            nextIndex = max(destinations.startIndex, currentIndex - 1)
        case .down:
            nextIndex = min(destinations.index(before: destinations.endIndex), currentIndex + 1)
        default:
            return
        }

        let nextDestination = destinations[nextIndex]
        guard nextDestination != selection else { return }
        selection = nextDestination
        focusedDestination = nextDestination
    }

    private var serviceLocation: String {
        let address = model.snapshot.serverAddress.isEmpty
            ? "Address unavailable"
            : model.snapshot.serverAddress
        let interface = model.snapshot.selectedInterface.isEmpty
            ? "Interface not selected"
            : model.snapshot.selectedInterface
        return "\(address) · \(interface)"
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
    @Environment(StudioAppModel.self) private var model
    let content: StudioInspectorContent

    var body: some View {
        ZStack {
            StudioPalette.inspectorSurface
                .ignoresSafeArea()
                .accessibilityHidden(true)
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
                case let .session(sessionID):
                    if let session = model.snapshot.sessions.first(where: { $0.id == sessionID }) {
                        StudioSessionInspector(session: session)
                    } else {
                        ContentUnavailableView(
                            "Session unavailable",
                            systemImage: "laptopcomputer.slash",
                            description: Text("The selected session is no longer present in the bounded retained history.")
                        )
                    }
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
                Text("PXEase uses ProxyDHCP only. Your router remains the sole DHCP address authority.")
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(StudioSpacing.xLarge)
        }
    }

    private var inspectorHeader: some View {
        HStack(spacing: StudioSpacing.medium) {
            Image(systemName: model.shellStatus.symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(StudioPalette.shellStatusColor(model.shellStatus))
                .frame(width: 38, height: 38)
                .background(StudioPalette.shellStatusColor(model.shellStatus).opacity(0.11), in: RoundedRectangle(cornerRadius: StudioRadius.group))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Server").font(StudioTypography.sectionTitle)
                Text(model.shellStatus.title).font(StudioTypography.status)
                Text(model.serviceModeDescription).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var phaseContent: some View {
        switch model.shellStatus {
        case .disconnected:
            StudioNotice(
                title: "Server evidence unavailable",
                detail: "Reconnect the privileged helper before relying on retained service state, health checks, client counts, or throughput.",
                symbol: model.shellStatus.symbol,
                tint: StudioPalette.rose
            )
        case .stale:
            StudioNotice(
                title: "Server evidence is stale",
                detail: "Refresh the privileged helper before relying on retained service state, health checks, client counts, or throughput.",
                symbol: model.shellStatus.symbol,
                tint: StudioPalette.amber
            )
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
                    .studioControlAvailability(model.diagnosticsControlAvailability)
                    .accessibilityIdentifier(StudioControlID.Shell.runPreflight)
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
                StudioPropertyRow(title: "Active clients", value: model.presentedActiveSessionCountText, symbol: "laptopcomputer")
                StudioPropertyRow(
                    title: model.presentedTransferMetricTitle,
                    value: model.presentedTransferMetricValue,
                    symbol: model.protectedWindowsSMBIsReady ? "lock.shield.fill" : "arrow.up.arrow.down",
                    monospaced: !model.protectedWindowsSMBIsReady
                )
                Text("Service health").font(StudioTypography.groupTitle).padding(.top, StudioSpacing.xSmall)
                ForEach(model.snapshot.services) { service in
                    let presentation = StudioServiceHealthPresentation.resolve(
                        service: service,
                        availability: model.presentedServiceAvailability(for: service)
                    )
                    StudioPropertyRow(
                        title: service.kind.rawValue,
                        value: presentation.value,
                        symbol: presentation.symbol
                    )
                }
            }
        case .attention:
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
                    .studioControlAvailability(model.diagnosticsControlAvailability)
                    .accessibilityIdentifier(StudioControlID.Shell.retryDiagnostics)
            }
        case .stopping:
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                Text("Stopping safely").font(StudioTypography.groupTitle)
                ProgressView().controlSize(.small)
                Text("PXEase is closing listeners and temporary shares. Keep the app open until Offline is confirmed.")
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

    private var degradedEvidence: String {
        if let diagnostic = blockers.first { return diagnostic.detail }
        if let service = unhealthyServices.first { return "\(service.kind.rawValue): \(service.detail)" }
        return model.presentedError ?? "The helper reported a degraded state without service-level evidence. Run Diagnostics before retrying."
    }
}
