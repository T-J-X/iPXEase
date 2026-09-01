import AppKit
import SwiftUI

enum StudioWorkspaceLayoutPolicy {
    // Compared with normalized detail-column geometry, never the outer window.
    // When the inspector is visible, its fixed reservation is added back
    // so the same underlying proposal is compared before and after presentation.
    static let minimumInspectorDetailWidth: CGFloat = 1_020
    static let inspectorColumnWidth: CGFloat = 310
    /// Width margin below the inspector breakpoint before a presented
    /// inspector is dismissed. Prevents the presentation from flipping while
    /// NavigationSplitView negotiates widths around the breakpoint: on
    /// macOS 27 beta, toggling the inspector column during a layout pass can
    /// re-enter AppKit constraint updates until the window throws
    /// NSGenericException ("more Update Constraints in Window passes than
    /// there are views in the window").
    static let inspectorHysteresisMargin: CGFloat = 24
    static func inspectorFits(detailWidth: CGFloat) -> Bool {
        detailWidth >= minimumInspectorDetailWidth
    }

    static func normalizedDetailWidth(
        renderedWidth: CGFloat,
        inspectorPresented: Bool
    ) -> CGFloat {
        max(0, renderedWidth) + (inspectorPresented ? inspectorColumnWidth : 0)
    }

    /// Hysteresis-guarded inspector fit. Once presented, the inspector stays
    /// until the width falls a margin below the breakpoint; once dismissed,
    /// the breakpoint applies strictly. A monotonic decision around the
    /// boundary keeps the inspector column from being added/removed during a
    /// layout pass.
    static func stableInspectorFit(width: CGFloat, currentlyFits: Bool) -> Bool {
        if currentlyFits {
            return width >= minimumInspectorDetailWidth - inspectorHysteresisMargin
        }
        return width >= minimumInspectorDetailWidth
    }

    static func shouldRecordGeometryUpdate(
        from currentWidth: CGFloat,
        to proposedWidth: CGFloat
    ) -> Bool {
        abs(currentWidth - proposedWidth) >= 0.5
            || stableInspectorFit(width: currentWidth, currentlyFits: false)
                != stableInspectorFit(width: proposedWidth, currentlyFits: false)
            || stableInspectorFit(width: currentWidth, currentlyFits: true)
                != stableInspectorFit(width: proposedWidth, currentlyFits: true)
    }

    static let imageLibraryMinimumCardWidth: CGFloat = 180
    static let imageLibraryGridSpacing: CGFloat = 12
    static let imageLibraryMaximumColumnCount = 4

    /// Give each sparse Image Library card one real column without inventing
    /// empty cards. The count is derived from the grid's actual post-padding
    /// proposal, so the fixed inspector reservation cannot leave an
    /// over-constrained row at the 1,020-point boundary.
    static func imageLibraryColumnCount(
        itemCount: Int,
        availableWidth: CGFloat
    ) -> Int {
        let populatedColumnLimit = max(
            1,
            min(max(0, itemCount), imageLibraryMaximumColumnCount)
        )
        guard availableWidth.isFinite,
              availableWidth >= imageLibraryMinimumCardWidth else {
            return 1
        }
        let fittingColumnCount = Int(
            floor(
                (availableWidth + imageLibraryGridSpacing)
                    / (imageLibraryMinimumCardWidth + imageLibraryGridSpacing)
            )
        )
        return max(1, min(populatedColumnLimit, fittingColumnCount))
    }
}

struct StudioDetailGeometrySample: Equatable, Sendable {
    let renderedWidth: CGFloat
    let inspectorPresented: Bool

    var normalizedWidth: CGFloat {
        StudioWorkspaceLayoutPolicy.normalizedDetailWidth(
            renderedWidth: renderedWidth,
            inspectorPresented: inspectorPresented
        )
    }
}

enum StudioMotionPolicy {
    static func usesSpatialMotion(reduceMotion: Bool) -> Bool {
        !reduceMotion
    }
}

struct StudioRootView: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.studioAccessibilityOverrides) private var accessibilityOverrides
    @AppStorage(PXEasePreferenceKeys.hasCompletedOnboarding) private var hasCompletedOnboarding = false
    @AppStorage(PXEasePreferenceKeys.sidebarVisible) private var sidebarVisible = true
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var detailColumnWidth: CGFloat = 0
    @State private var hasPresentedOnboardingThisLaunch = false
    /// Deferred mirror of effective inspector presentation. The column is a
    /// permanently hosted SwiftUI child whose outer reservation changes
    /// between zero and a fixed 310 points. Xcode 27 beta's native `.inspector`
    /// modifier repeatedly crashes in `NSWindow._postWindowNeedsUpdateConstraints`
    /// during route/presentation cycles; keeping this child in one HStack
    /// removes that AppKit safe-area topology churn while preserving native
    /// toolbar commands, inspector semantics, and accessibility visibility.
    @State private var inspectorPresentedInWorkspace = false
    /// Latch the hosted inspector content for the lifetime of the column.
    /// Replacing an image/profile/session view while AppKit is resizing the
    /// split view can trigger a second constraint pass from inside the first,
    /// especially while server heartbeats publish snapshots. The next open
    /// captures the latest selection without mutating the live column.
    @State private var inspectorContentInWorkspace: StudioInspectorContent = .server
    @State private var layoutReconcileScheduled = false
    @State private var didStartUITestPerformanceScenario = false
    @FocusState private var detailHostFocused: Bool
    private let uiTestWindowCommandToken = StudioUITestWindowCommandPolicy.token(
        in: ProcessInfo.processInfo.arguments
    )
    private let uiTestPerformanceScenario = StudioUITestPresentationPolicy.performanceScenario(
        in: ProcessInfo.processInfo.arguments
    )

    private var effectiveReduceMotion: Bool {
        accessibilityOverrides.reduceMotion ?? reduceMotion
    }

    var body: some View {
        @Bindable var model = model
        let inspectorPresentedForGeometry = inspectorPresentedInWorkspace

        ZStack {
            StudioWorkspaceBackground()

            HStack(spacing: 0) {
                NavigationSplitView(columnVisibility: $columnVisibility) {
                    StudioSidebar(selection: $model.destination)
                        .navigationSplitViewColumnWidth(min: 280, ideal: 280, max: 300)
                } detail: {
                    GeometryReader { geometry in
                        StudioDestinationHost(destination: model.destination)
                            // Long native Tables and ScrollViews must consume
                            // this detail proposal, never enlarge the enclosing
                            // NavigationSplitView with a stale route's ideal
                            // height during destination replacement.
                            .frame(
                                width: geometry.size.width,
                                height: geometry.size.height,
                                alignment: .topLeading
                            )
                    }
                    .accessibilityIdentifier("workspace.detailHost")
                    .accessibilityValue(
                        uiTestWindowCommandToken == nil
                            ? ""
                            : (detailHostFocused ? "keyboardFocused" : "keyboardNotFocused")
                    )
                    .focusable()
                    .focused($detailHostFocused)
                    .focusEffectDisabled()
                    .toolbar {
                        StudioPrimaryToolbar()
                    }
                    .onGeometryChange(for: StudioDetailGeometrySample.self) { geometry in
                        StudioDetailGeometrySample(
                            renderedWidth: geometry.size.width,
                            inspectorPresented: inspectorPresentedForGeometry
                        )
                    } action: { sample in
                        let normalizedWidth = sample.normalizedWidth
                        if StudioWorkspaceLayoutPolicy.shouldRecordGeometryUpdate(
                            from: detailColumnWidth,
                            to: normalizedWidth
                        ) {
                            detailColumnWidth = normalizedWidth
                            scheduleLayoutReconcile()
                        }
                    }
                }
                .navigationSplitViewStyle(.balanced)

                StudioStableInspectorColumn(
                    isPresented: inspectorPresentedInWorkspace,
                    content: inspectorContentInWorkspace
                )
            }
            .groupBoxStyle(StudioControlRoomGroupBoxStyle())

            if let profileID = model.pendingWindowsSMBTokenRegenerationProfileID {
                StudioWindowsSMBTokenRenewalBanner(profileID: profileID)
                    .padding(StudioSpacing.xLarge)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .transition(
                        StudioMotionPolicy.usesSpatialMotion(reduceMotion: effectiveReduceMotion)
                            ? .move(edge: .bottom).combined(with: .opacity)
                            : .opacity
                    )
                    .zIndex(20)
            }
        }
        .animation(
            StudioMotionPolicy.usesSpatialMotion(reduceMotion: effectiveReduceMotion)
                ? .snappy(duration: 0.24, extraBounce: 0.04)
                : nil,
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
                .accessibilityIdentifier(StudioControlID.Shell.alertOK)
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
            startUITestPerformanceScenarioIfRequested()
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
        .onChange(of: model.inspectorContent) { _, _ in
            scheduleLayoutReconcile()
        }
        .onReceive(uiTestWindowCommandPublisher) { notification in
            applyUITestWindowCommand(notification)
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
        let shouldShow = model.isInspectorPresented && model.canPresentInspector
        let desiredContent = model.inspectorContent ?? .server
        if inspectorContentInWorkspace != desiredContent {
            inspectorContentInWorkspace = desiredContent
            if !inspectorPresentedInWorkspace, shouldShow {
                // Prepare the stable child while hidden, then present it on a
                // separate MainActor turn. Selection changes while presented
                // update only the fixed-width child, never the outer HStack.
                scheduleLayoutReconcile()
                return
            }
        }
        if shouldShow {
            if !inspectorPresentedInWorkspace {
                inspectorPresentedInWorkspace = true
            }
        } else if inspectorPresentedInWorkspace {
            transferInspectorKeyboardFocusToDetail()
            inspectorPresentedInWorkspace = false
        }
        // Width only controls effective presentation. The user's persisted
        // preference remains intact while the detail column is compact and is
        // restored when the strict breakpoint is crossed again. Normalizing
        // the fixed inspector reservation above prevents the old self-induced
        // present/dismiss width oscillation without erasing that preference.
    }

    private func updateInspectorFit() {
        let effectiveFits = StudioWorkspaceLayoutPolicy.stableInspectorFit(
            width: detailColumnWidth,
            currentlyFits: model.inspectorFitsCurrentWindow
        )
        guard model.inspectorFitsCurrentWindow != effectiveFits else { return }
        model.inspectorFitsCurrentWindow = effectiveFits
    }

    /// AppKit can retain the first responder inside a SwiftUI subtree after
    /// that subtree becomes clipped, disabled, and AX-hidden. Explicitly
    /// resign it from the one identified main window before collapsing the
    /// hosted inspector, then focus visible detail after SwiftUI commits the
    /// new hierarchy. This prevents Space or Return from reaching a hidden
    /// operational control on macOS 27.
    private func transferInspectorKeyboardFocusToDetail() {
        detailHostFocused = false
        let mainWindows = NSApp.windows.filter {
            $0.identifier == StudioWindowIdentity.main && $0.isVisible
        }
        if mainWindows.count == 1 {
            _ = mainWindows[0].makeFirstResponder(nil)
        }
        Task { @MainActor in
            await Task.yield()
            guard !inspectorPresentedInWorkspace else { return }
            detailHostFocused = true
        }
    }

    private var uiTestWindowCommandPublisher: NotificationCenter.Publisher {
        let name = uiTestWindowCommandToken.map(
            StudioUITestWindowCommandPolicy.notificationName(for:)
        ) ?? Notification.Name("dev.pxestudio.ui-test.disabled")
        return DistributedNotificationCenter.default().publisher(for: name)
    }

    private func applyUITestWindowCommand(_ notification: Notification) {
        guard let token = uiTestWindowCommandToken,
              notification.name == StudioUITestWindowCommandPolicy.notificationName(for: token)
        else {
            return
        }

        let matchingWindows = NSApp.windows.filter {
            $0.identifier == StudioWindowIdentity.main && $0.isVisible
        }
        guard matchingWindows.count == 1, let window = matchingWindows.first else { return }

        if let sidebarIsVisible = StudioUITestWindowCommandPolicy.sidebarVisibilityTarget(
            from: notification
        ) {
            columnVisibility = sidebarIsVisible ? .all : .detailOnly
            return
        }

        guard let targetWidth = StudioUITestWindowCommandPolicy.detailWidthTarget(
            from: notification
        ), detailColumnWidth > 0 else {
            return
        }

        let widthDelta = targetWidth - detailColumnWidth
        guard abs(widthDelta) >= 0.5 else { return }
        var frame = window.frame
        frame.size.width = max(900, frame.width + widthDelta)
        window.setFrame(frame, display: true, animate: false)
    }

    private func startUITestPerformanceScenarioIfRequested() {
        guard !didStartUITestPerformanceScenario,
              uiTestPerformanceScenario == .navigationAndLayout,
              let token = uiTestWindowCommandToken else {
            return
        }
        didStartUITestPerformanceScenario = true

        Task { @MainActor in
            // Give a process-scoped Instruments attachment time to bind and
            // finish its own SwiftUI tracing registration before the
            // deterministic, read-only presentation workload begins.
            try? await Task.sleep(for: .seconds(20))
            for _ in 0..<2 {
                for destination in StudioDestination.allCases {
                    model.navigate(to: destination)
                    try? await Task.sleep(for: .milliseconds(300))
                }

                StudioUITestWindowCommandPolicy.requestSidebarVisibility(false, token: token)
                try? await Task.sleep(for: .milliseconds(250))
                StudioUITestWindowCommandPolicy.requestSidebarVisibility(true, token: token)
                try? await Task.sleep(for: .milliseconds(250))

                model.navigate(to: .overview)
                model.isInspectorPresented = true
                for width in [996, 995, 1_019, 1_020] {
                    StudioUITestWindowCommandPolicy.requestDetailWidth(width, token: token)
                    try? await Task.sleep(for: .milliseconds(250))
                }

                model.presentOperations()
                try? await Task.sleep(for: .milliseconds(300))
                model.isShowingOperations = false
                try? await Task.sleep(for: .milliseconds(200))
            }
            model.navigate(to: .overview)
        }
    }

}

private struct StudioStableInspectorColumn: View {
    let isPresented: Bool
    let content: StudioInspectorContent

    var body: some View {
        StudioInspectorView(content: content)
            .frame(width: StudioWorkspaceLayoutPolicy.inspectorColumnWidth)
            .overlay(alignment: .leading) {
                Divider()
                    .accessibilityHidden(true)
            }
            .frame(
                width: isPresented ? StudioWorkspaceLayoutPolicy.inspectorColumnWidth : 0,
                alignment: .trailing
            )
            .clipped()
            .opacity(isPresented ? 1 : 0)
            .disabled(!isPresented)
            .allowsHitTesting(isPresented)
            .accessibilityHidden(!isPresented)
    }
}

struct StudioDestinationHost: View {
    let destination: StudioDestination

    /// Keep the replaceable route behind one bounded runtime type. Instruments
    /// showed the former nine-way `_ConditionalContent` graph touching dynamic
    /// properties from routes that were not presented during the first
    /// Overview-to-Images transition. At this single-screen boundary, erasure
    /// prevents that cross-route metadata fan-out without changing the stable
    /// split-view or inspector identity.
    var body: AnyView {
        switch destination {
        case .overview: return AnyView(StudioOverviewView())
        case .images: return AnyView(StudioImageLibraryView())
        case .drivers: return AnyView(StudioDriverSourcesView())
        case .downloads: return AnyView(StudioDownloadsView())
        case .profiles: return AnyView(StudioBootProfilesView())
        case .devices: return AnyView(StudioDevicesView())
        case .network: return AnyView(StudioNetworkServicesView())
        case .activity: return AnyView(StudioActivityView())
        case .diagnostics: return AnyView(StudioDiagnosticsView())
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
            StudioServerToggle(
                minimumWidth: 104,
                usesSystemToolbarStyle: true
            )
                .accessibilityIdentifier(StudioControlID.Toolbar.server)
        }
        .visibilityPriority(.high)

        ToolbarSpacer(.fixed)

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
            StudioServerToggle(
                minimumWidth: 104,
                usesSystemToolbarStyle: true
            )
                .accessibilityIdentifier(StudioControlID.Toolbar.server)
        }

        ToolbarSpacer(.fixed)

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
        .accessibilityIdentifier(StudioControlID.Sidebar.navigation)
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
                            .font(StudioTypography.caption.monospaced())
                            // This text sits over the translucent sidebar
                            // chrome. `secondary` and caption2 fall below the
                            // macOS audit threshold in Dark appearance.
                            // Typography already supplies the hierarchy, so
                            // retain full semantic label contrast here.
                            .foregroundStyle(.primary)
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
                .accessibilityIdentifier(StudioControlID.Shell.settings)
                .buttonStyle(.plain)
                .font(.callout)
                .help("Open PXEase Settings")
                .onHover { isSettingsHovered = $0 }
            }
            .padding(.horizontal, StudioSpacing.medium)
            .padding(.vertical, StudioSpacing.small)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Keep status evidence on an opaque semantic surface. The body of
            // the sidebar remains material-backed, while this small footer
            // needs a deterministic background for caption-size contrast in
            // Light, Dark, Reduce Transparency, and Increased Contrast.
            .background { StudioPalette.sidebarSurface }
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
            .font(StudioTypography.body)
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
                case let .image(imageID):
                    if let image = model.snapshot.images.first(where: { $0.id == imageID }) {
                        StudioImageInspector(image: image)
                    } else {
                        missingSelection("Image unavailable", symbol: "opticaldisc.slash")
                    }
                case let .imageSelection(imageIDs):
                    let selectedIDs = Set(imageIDs)
                    let images = model.snapshot.images.filter { selectedIDs.contains($0.id) }
                    if images.count == imageIDs.count {
                        StudioImageSelectionInspector(images: images)
                    } else {
                        missingSelection("Image selection unavailable", symbol: "opticaldisc.slash")
                    }
                case let .profile(profileID):
                    if let profile = model.snapshot.profiles.first(where: { $0.id == profileID }) {
                        StudioProfileInspector(profile: profile)
                    } else {
                        missingSelection("Profile unavailable", symbol: "doc.badge.ellipsis")
                    }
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
            // Identify the inspector's actual safe-area-respecting content,
            // rather than the transparent column reservation that extends
            // beneath native window chrome. This keeps toolbar controls and
            // inspector content disjoint in both the visual and AX topology.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("workspace.inspector")
        }
    }

    private func missingSelection(_ title: String, symbol: String) -> some View {
        ContentUnavailableView(
            title,
            systemImage: symbol,
            description: Text("The selected item is no longer present in the authoritative application snapshot.")
        )
    }
}

private struct StudioServerInspector: View {
    @Environment(StudioAppModel.self) private var model
    @FocusState private var openDiagnosticsFocused: Bool

    private let reportsUITestFocus = StudioUITestWindowCommandPolicy.token(
        in: ProcessInfo.processInfo.arguments
    ) != nil

    private var blockers: [StudioDiagnosticCheck] {
        model.snapshot.diagnostics.filter { $0.status == .failed || $0.status == .warning }
    }

    private var unhealthyServices: [StudioServiceState] {
        model.snapshot.services.filter {
            !$0.isHealthy && $0.lifecycle != .stopped && $0.lifecycle != .unavailable
        }
    }

    private var inspectorStatusColor: Color {
        model.shellStatus == .offline
            ? .primary
            : StudioPalette.shellStatusColor(model.shellStatus)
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
                .foregroundStyle(inspectorStatusColor)
                .frame(width: 38, height: 38)
                .background(inspectorStatusColor.opacity(0.11), in: RoundedRectangle(cornerRadius: StudioRadius.group))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Server").font(StudioTypography.sectionTitle)
                Text(model.shellStatus.title).font(StudioTypography.status)
                Text(model.serviceModeDescription)
                    .font(.caption2)
                    .foregroundStyle(.primary)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
        }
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
                        actionTitle: "Diagnostics",
                        action: { model.destination = .diagnostics },
                        actionAccessibilityIdentifier: StudioControlID.Shell.openDiagnostics
                    )
                } else {
                    GlassEffectContainer(spacing: 0) {
                        VStack(alignment: .leading, spacing: StudioSpacing.small) {
                            Button("Open Diagnostics", systemImage: "stethoscope") {
                                model.destination = .diagnostics
                            }
                            .focused($openDiagnosticsFocused)
                            .accessibilityIdentifier(StudioControlID.Shell.openDiagnostics)
                            .accessibilityValue(
                                reportsUITestFocus
                                    ? (openDiagnosticsFocused ? "keyboardFocused" : "keyboardNotFocused")
                                    : ""
                            )
                            .buttonStyle(.glass)
                            .tint(StudioPalette.interactiveTiffany)

                            Button("Run Preflight") {
                                model.destination = .diagnostics
                                model.runDiagnostics()
                            }
                            .buttonStyle(.glass)
                            .tint(StudioPalette.interactiveTiffany)
                            .studioControlAvailability(model.diagnosticsControlAvailability)
                            .accessibilityIdentifier(StudioControlID.Shell.runPreflight)
                        }
                    }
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
                    actionTitle: "Open Diagnostics",
                    action: { model.destination = .diagnostics },
                    actionAccessibilityIdentifier: StudioControlID.Shell.openDiagnostics
                )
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
