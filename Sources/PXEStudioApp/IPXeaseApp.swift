import AppKit
import Darwin
import SwiftUI

enum StudioWindowIdentity {
    static let main = NSUserInterfaceItemIdentifier("dev.pxestudio.main")
}

enum StudioUITestWindowCommand: Equatable, Sendable {
    case windowSize(width: Int, height: Int)
    case detailWidth(Int)
    case sidebarVisible(Bool)
    case fullScreen(Bool)
}

enum StudioUITestWindowCommandPolicy {
    static let tokenArgument = "-PXEaseUITestWindowCommandToken"
    static let displayIDArgument = "-PXEaseUITestDisplayID"
    static let windowSizeArgument = "-PXEaseUITestWindowSize"
    private static let notificationPrefix = "dev.pxestudio.ui-test.window-command."
    private static let widthKey = "width"
    private static let heightKey = "height"
    private static let detailWidthKey = "detailWidth"
    private static let sidebarVisibleKey = "sidebarVisible"
    private static let fullScreenKey = "fullScreen"
    static let supportedDetailWidths: Set<Int> = [995, 996, 1_019, 1_020]
    static let supportedWindowSizes: Set<String> = [
        "900x620",
        "1420x880",
        "1728x1117",
    ]

    static func token(in arguments: [String]) -> String? {
        let argumentIndices = arguments.indices.filter {
            arguments[$0] == tokenArgument
        }
        guard argumentIndices.count == 1,
              let argumentIndex = argumentIndices.first,
              argumentIndex + 1 < arguments.count else {
            return nil
        }
        let token = arguments[argumentIndex + 1]
        return UUID(uuidString: token) == nil ? nil : token
    }

    static func displayID(in arguments: [String]) -> UInt32? {
        guard token(in: arguments) != nil else { return nil }
        let argumentIndices = arguments.indices.filter {
            arguments[$0] == displayIDArgument
        }
        guard argumentIndices.count == 1,
              let argumentIndex = argumentIndices.first,
              argumentIndex + 1 < arguments.count else {
            return nil
        }
        let value = arguments[argumentIndex + 1]
        guard let displayID = UInt32(value), String(displayID) == value else { return nil }
        return displayID
    }

    static func windowSize(in arguments: [String]) -> CGSize? {
        guard token(in: arguments) != nil else { return nil }
        let argumentIndices = arguments.indices.filter {
            arguments[$0] == windowSizeArgument
        }
        guard argumentIndices.count == 1,
              let argumentIndex = argumentIndices.first,
              argumentIndex + 1 < arguments.count else {
            return nil
        }
        let value = arguments[argumentIndex + 1]
        guard supportedWindowSizes.contains(value) else { return nil }
        return switch value {
        case "900x620": CGSize(width: 900, height: 620)
        case "1420x880": CGSize(width: 1_420, height: 880)
        case "1728x1117": CGSize(width: 1_728, height: 1_117)
        default: nil
        }
    }

    static func notificationName(for token: String) -> Notification.Name {
        Notification.Name(notificationPrefix + token)
    }

    static func requestWindowSize(_ size: CGSize, token: String) {
        let dimensions: (width: Int, height: Int)
        if size == CGSize(width: 900, height: 620) {
            dimensions = (900, 620)
        } else if size == CGSize(width: 1_420, height: 880) {
            dimensions = (1_420, 880)
        } else if size == CGSize(width: 1_728, height: 1_117) {
            dimensions = (1_728, 1_117)
        } else {
            return
        }
        post(
            token: token,
            object: nil,
            userInfo: [
                widthKey: NSNumber(value: dimensions.width),
                heightKey: NSNumber(value: dimensions.height),
            ]
        )
    }

    static func requestDetailWidth(_ width: Int, token: String) {
        guard supportedDetailWidths.contains(width) else { return }
        post(
            token: token,
            object: nil,
            userInfo: [detailWidthKey: NSNumber(value: width)]
        )
    }

    static func requestSidebarVisibility(_ isVisible: Bool, token: String) {
        post(
            token: token,
            object: nil,
            userInfo: [sidebarVisibleKey: isVisible]
        )
    }

    static func requestFullScreen(_ isFullScreen: Bool, token: String) {
        post(
            token: token,
            object: nil,
            userInfo: [fullScreenKey: isFullScreen]
        )
    }

    static func command(from notification: Notification) -> StudioUITestWindowCommand? {
        guard let userInfo = notification.userInfo,
              let keys = exactStringKeys(in: userInfo) else { return nil }

        if keys == Set([widthKey, heightKey]),
           let width = exactInteger(userInfo[widthKey]),
           let height = exactInteger(userInfo[heightKey]),
           supportedWindowSizes.contains("\(width)x\(height)") {
            return .windowSize(width: width, height: height)
        }
        if keys == Set([detailWidthKey]),
           let width = exactInteger(userInfo[detailWidthKey]),
           supportedDetailWidths.contains(width) {
            return .detailWidth(width)
        }
        if keys == Set([sidebarVisibleKey]),
           let isVisible = exactBoolean(userInfo[sidebarVisibleKey]) {
            return .sidebarVisible(isVisible)
        }
        if keys == Set([fullScreenKey]),
           let isFullScreen = exactBoolean(userInfo[fullScreenKey]) {
            return .fullScreen(isFullScreen)
        }
        return nil
    }

    static func windowSizeTarget(from notification: Notification) -> CGSize? {
        guard case let .windowSize(width, height) = command(from: notification) else {
            return nil
        }
        return CGSize(width: CGFloat(width), height: CGFloat(height))
    }

    static func detailWidthTarget(from notification: Notification) -> CGFloat? {
        guard case let .detailWidth(width) = command(from: notification) else {
            return nil
        }
        return CGFloat(width)
    }

    static func sidebarVisibilityTarget(from notification: Notification) -> Bool? {
        guard case let .sidebarVisible(isVisible) = command(from: notification) else {
            return nil
        }
        return isVisible
    }

    static func fullScreenTarget(from notification: Notification) -> Bool? {
        guard case let .fullScreen(isFullScreen) = command(from: notification) else {
            return nil
        }
        return isFullScreen
    }

    private static func post(
        token: String,
        object: String?,
        userInfo: [String: Any]
    ) {
        guard UUID(uuidString: token) != nil else { return }
        DistributedNotificationCenter.default().postNotificationName(
            notificationName(for: token),
            object: object,
            userInfo: userInfo,
            deliverImmediately: true
        )
    }

    private static func exactStringKeys(
        in userInfo: [AnyHashable: Any]
    ) -> Set<String>? {
        var keys = Set<String>()
        for key in userInfo.keys {
            guard let string = key.base as? String else { return nil }
            keys.insert(string)
        }
        return keys.count == userInfo.count ? keys : nil
    }

    private static func exactInteger(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let doubleValue = number.doubleValue
        guard doubleValue.isFinite,
              doubleValue.rounded(.towardZero) == doubleValue,
              doubleValue >= Double(Int.min),
              doubleValue <= Double(Int.max) else { return nil }
        return Int(doubleValue)
    }

    private static func exactBoolean(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber,
              CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }
}

enum StudioUITestAccessibilityProfile: String, CaseIterable, Sendable {
    case reduceMotion = "reduce-motion"
    case reduceTransparency = "reduce-transparency"
    case increasedContrast = "increased-contrast"
    case differentiateWithoutColor = "differentiate-without-color"
    case voiceOver = "voice-over"
}

enum StudioUITestPerformanceScenario: String, CaseIterable, Sendable {
    case navigationAndLayout = "navigation-and-layout"
}

struct StudioUITestPresentationConfiguration: Equatable, Sendable {
    let appearance: StudioAppearancePreference?
    let accessibilityProfile: StudioUITestAccessibilityProfile?
    let inspectorPresented: Bool?

    func isolatedPreferences(basedOn persistentPreferences: StudioPreferences) -> StudioPreferences {
        var isolatedPreferences = persistentPreferences
        if let appearance {
            isolatedPreferences.appearance = appearance
        }
        if let inspectorPresented {
            isolatedPreferences.inspectorVisible = inspectorPresented
        }
        return isolatedPreferences
    }
}

enum StudioUITestPresentationPolicy {
    static let appearanceArgument = "-PXEaseUITestAppearance"
    static let accessibilityArgument = "-PXEaseUITestAccessibility"
    static let inspectorPresentedArgument = "-PXEaseUITestInspectorPresented"
    static let performanceScenarioArgument = "-PXEaseUITestPerformanceScenario"
    static let allowsOnboardingArgument = "-PXEaseUITestAllowsOnboarding"

    static func configuration(in arguments: [String]) -> StudioUITestPresentationConfiguration {
        guard StudioUITestWindowCommandPolicy.token(in: arguments) != nil else {
            return StudioUITestPresentationConfiguration(
                appearance: nil,
                accessibilityProfile: nil,
                inspectorPresented: nil
            )
        }
        return StudioUITestPresentationConfiguration(
            appearance: uniqueValue(after: appearanceArgument, in: arguments)
                .flatMap(StudioAppearancePreference.init(rawValue:)),
            accessibilityProfile: uniqueValue(after: accessibilityArgument, in: arguments)
                .flatMap(StudioUITestAccessibilityProfile.init(rawValue:)),
            inspectorPresented: uniqueValue(
                after: inspectorPresentedArgument,
                in: arguments
            ).flatMap { value in
                switch value.lowercased() {
                case "true": true
                case "false": false
                default: nil
                }
            }
        )
    }

    private static func uniqueValue(after argument: String, in arguments: [String]) -> String? {
        let indices = arguments.indices.filter { arguments[$0] == argument }
        guard indices.count == 1,
              let index = indices.first,
              index + 1 < arguments.count else {
            return nil
        }
        return arguments[index + 1]
    }

    static func performanceScenario(in arguments: [String]) -> StudioUITestPerformanceScenario? {
        guard StudioUITestWindowCommandPolicy.token(in: arguments) != nil else { return nil }
        return uniqueValue(after: performanceScenarioArgument, in: arguments)
            .flatMap(StudioUITestPerformanceScenario.init(rawValue:))
    }

    static func allowsOnboarding(in arguments: [String]) -> Bool {
        guard StudioUITestWindowCommandPolicy.token(in: arguments) != nil else { return false }
        return uniqueValue(after: allowsOnboardingArgument, in: arguments) == "true"
    }
}

@main
@MainActor
struct IPXeaseApp: App {
    @NSApplicationDelegateAdaptor(StudioAppDelegate.self) private var appDelegate
    @State private var model: StudioAppModel
    private let instanceLock: StudioAppInstanceLock
    private let uiTestPresentationConfiguration: StudioUITestPresentationConfiguration

    init() {
        let acquiredInstanceLock: StudioAppInstanceLock
        do {
            acquiredInstanceLock = try StudioAppInstanceLock()
        } catch StudioAppInstanceLockError.alreadyRunning {
            NSLog("IPXease refused a second GUI instance while another instance is active.")
            Darwin.exit(0)
        } catch {
            NSLog("IPXease could not acquire its GUI instance lock: %@",
                  StudioAppInstanceLockError.logSummary(for: error))
            Darwin.exit(1)
        }
        instanceLock = acquiredInstanceLock
        NSWindow.allowsAutomaticWindowTabbing = false
        PXEaseLegacyIdentity.migrateUserDefaults()
        let presentationConfiguration = StudioUITestPresentationPolicy.configuration(
            in: ProcessInfo.processInfo.arguments
        )
        let uiTestAllowsOnboarding = StudioUITestPresentationPolicy.allowsOnboarding(
            in: ProcessInfo.processInfo.arguments
        )
        uiTestPresentationConfiguration = presentationConfiguration
        let persistentPreferences = UserDefaultsStudioPreferencesStore()
        let preferencesStore: any StudioPreferencesStoring
        if StudioUITestWindowCommandPolicy.token(
            in: ProcessInfo.processInfo.arguments
        ) != nil {
            // UI automation must begin from explicit launch authority without
            // rewriting the user's durable Settings choices while it toggles
            // presentation state during a test.
            preferencesStore = VolatileStudioPreferencesStore(
                presentationConfiguration.isolatedPreferences(
                    basedOn: persistentPreferences.load()
                )
            )
        } else {
            preferencesStore = persistentPreferences
        }
        _model = State(initialValue: StudioAppModel(
            preferencesStore: preferencesStore,
            uiTestAllowsOnboardingInLocalAdHocLane: uiTestAllowsOnboarding,
            catalogPresentationCache: StudioCatalogPresentationCache()
        ))
    }

    var body: some Scene {
        WindowGroup(StudioBrand.displayName, id: "main") {
            StudioRootView()
                .environment(model)
                .modifier(StudioUITestAccessibilityEnvironmentModifier(
                    profile: uiTestPresentationConfiguration.accessibilityProfile
                ))
                .preferredColorScheme(
                    uiTestPresentationConfiguration.appearance?.colorScheme
                        ?? model.appearancePreference.colorScheme
                )
                // SwiftUI applies this to the content rectangle, while the
                // UI-test and user-visible window frame includes the unified
                // title/toolbar chrome (52 pt on macOS 27 beta 5). Keep the
                // outer minimum at the documented 900×620 contract.
                .frame(minWidth: 900, minHeight: 568)
                .background {
                    StudioWindowTabbingDisabler()
                }
                .windowDismissBehavior(.enabled)
                .windowMinimizeBehavior(.enabled)
                .windowResizeBehavior(.enabled)
                .windowFullScreenBehavior(.enabled)
                .onAppear { appDelegate.model = model }
        }
        .defaultSize(width: 1_420, height: 880)
        .defaultPosition(.center)
        .windowToolbarStyle(.unified(showsTitle: false))
        .onChange(of: model.appIconPreference, initial: true) { _, variant in
            StudioAppIconController.apply(variant)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Import ISO…") { model.presentImporter() }
                    .keyboardShortcut("o", modifiers: .command)
                    .studioControlAvailability(model.importImageControlAvailability)
                    .accessibilityIdentifier(StudioControlID.Menu.importImage)
            }
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { model.checkForUpdates() }
                    .studioControlAvailability(model.updateCheckControlAvailability)
                    .accessibilityIdentifier(StudioControlID.Menu.checkForUpdates)
            }
            CommandMenu("Server") {
                Button(model.serverToggleTitle) {
                    model.toggleServer()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .studioControlAvailability(model.serverControlAvailability)
                .accessibilityIdentifier(StudioControlID.Menu.server)

                Divider()

                Button("Run Diagnostics") {
                    model.navigate(to: .diagnostics)
                    model.runDiagnostics()
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .studioControlAvailability(model.diagnosticsControlAvailability)
                .accessibilityIdentifier(StudioControlID.Menu.runDiagnostics)

                Divider()

                Button("Show Operations") {
                    model.presentOperations()
                }
                .keyboardShortcut("0", modifiers: [.command, .shift])
                .accessibilityIdentifier(StudioControlID.Menu.operations)
            }

            CommandMenu("Navigate") {
                Button("Search Commands…") { model.presentCommandPalette() }
                    .keyboardShortcut("k", modifiers: .command)
                    .disabled(!model.canPresentCommandPalette)
                    .accessibilityIdentifier("menu.commandPalette")
                Button("Setup Assistant…") { model.presentSetupAssistant() }
                    .disabled(!model.canPresentCommandPalette)
                    .accessibilityIdentifier("menu.setupAssistant")
                Divider()
                ForEach(Array(StudioDestination.allCases.enumerated()), id: \.element.id) { index, destination in
                    Button(destination.title) { model.navigate(to: destination) }
                        .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
                        .accessibilityIdentifier(StudioControlID.Menu.navigate(destination))
                }
            }

            if let token = StudioUITestWindowCommandPolicy.token(
                in: ProcessInfo.processInfo.arguments
            ) {
                CommandMenu("UI Test") {
                    Button("Set Minimum Window Size") {
                        StudioUITestWindowCommandPolicy.requestWindowSize(
                            CGSize(width: 900, height: 620),
                            token: token
                        )
                    }
                    .keyboardShortcut("9", modifiers: [.command, .option, .control])

                    Button("Set Default Window Size") {
                        StudioUITestWindowCommandPolicy.requestWindowSize(
                            CGSize(width: 1_420, height: 880),
                            token: token
                        )
                    }
                    .keyboardShortcut("0", modifiers: [.command, .option, .control])

                    Button("Set Inspector Detail Width 995") {
                        StudioUITestWindowCommandPolicy.requestDetailWidth(995, token: token)
                    }
                    .keyboardShortcut("5", modifiers: [.command, .option, .control])

                    Button("Set Inspector Detail Width 996") {
                        StudioUITestWindowCommandPolicy.requestDetailWidth(996, token: token)
                    }
                    .keyboardShortcut("6", modifiers: [.command, .option, .control])

                    Button("Set Inspector Detail Width 1019") {
                        StudioUITestWindowCommandPolicy.requestDetailWidth(1_019, token: token)
                    }
                    .keyboardShortcut("7", modifiers: [.command, .option, .control])

                    Button("Set Inspector Detail Width 1020") {
                        StudioUITestWindowCommandPolicy.requestDetailWidth(1_020, token: token)
                    }
                    .keyboardShortcut("8", modifiers: [.command, .option, .control])

                    Divider()

                    Button("Set Main Sidebar Hidden") {
                        StudioUITestWindowCommandPolicy.requestSidebarVisibility(
                            false,
                            token: token
                        )
                    }
                    .keyboardShortcut("s", modifiers: [.command, .option, .control])

                    Button("Set Main Sidebar Visible") {
                        StudioUITestWindowCommandPolicy.requestSidebarVisibility(
                            true,
                            token: token
                        )
                    }
                    .keyboardShortcut(
                        "s",
                        modifiers: [.command, .option, .control, .shift]
                    )

                    Divider()

                    Button("Enter Full Screen") {
                        StudioUITestWindowCommandPolicy.requestFullScreen(true, token: token)
                    }
                    .keyboardShortcut("f", modifiers: [.command, .option, .control])

                    Button("Exit Full Screen") {
                        StudioUITestWindowCommandPolicy.requestFullScreen(false, token: token)
                    }
                    .keyboardShortcut(
                        "f",
                        modifiers: [.command, .option, .control, .shift]
                    )
                }
            }

            CommandGroup(after: .sidebar) {
                Button(model.isRightPanelVisibleInWorkspace || model.isCompactInspectorPresented ? "Hide Details" : "Show Details") {
                    model.toggleRightPanel()
                }
                .studioControlAvailability(model.inspectorControlAvailability)
                .keyboardShortcut("i", modifiers: [.command, .option])
                .accessibilityIdentifier(StudioControlID.Menu.inspector)
            }
        }

        MenuBarExtra(
            isInserted: Binding(
                get: { model.showMenuBarItem },
                set: { model.showMenuBarItem = $0 }
            )
        ) {
            StudioMenuBarView()
                .environment(model)
                .modifier(StudioUITestAccessibilityEnvironmentModifier(
                    profile: uiTestPresentationConfiguration.accessibilityProfile
                ))
                .preferredColorScheme(
                    uiTestPresentationConfiguration.appearance?.colorScheme
                        ?? model.appearancePreference.colorScheme
                )
                .onAppear { appDelegate.model = model }
        } label: {
            StudioMenuBarItemLabel(status: model.shellStatus)
                .background {
                    StudioQualificationCaptureWindowOpener(model: model)
                }
                .onAppear { appDelegate.model = model }
        }
        .menuBarExtraStyle(.window)

        // The image-location manager is presented in its own window instead of
        // an attached sheet: sheets participate in the parent window's
        // constraint display cycle, which AppKit's pass counter eventually
        // aborts (NSGenericException 'more Update Constraints in Window
        // passes than there are views in the window') on long-running
        // snapshot-tick churn. A standalone window has its own cycle.
        Window("Image Locations", id: "image-locations") {
            StudioImageLocationsWindowContent()
                .environment(model)
                .modifier(StudioUITestAccessibilityEnvironmentModifier(
                    profile: uiTestPresentationConfiguration.accessibilityProfile
                ))
                .preferredColorScheme(
                    uiTestPresentationConfiguration.appearance?.colorScheme
                        ?? model.appearancePreference.colorScheme
                )
        }

        Settings {
            StudioSettingsView()
                .environment(model)
                .modifier(StudioUITestAccessibilityEnvironmentModifier(
                    profile: uiTestPresentationConfiguration.accessibilityProfile
                ))
                .preferredColorScheme(
                    uiTestPresentationConfiguration.appearance?.colorScheme
                        ?? model.appearancePreference.colorScheme
                )
                .frame(minWidth: 720, minHeight: 468)
                .windowDismissBehavior(.enabled)
                .windowMinimizeBehavior(.disabled)
                .windowResizeBehavior(.enabled)
                .windowFullScreenBehavior(.disabled)
        }
        .windowToolbarStyle(.unified(showsTitle: false))
    }
}

private struct StudioUITestAccessibilityEnvironmentModifier: ViewModifier {
    let profile: StudioUITestAccessibilityProfile?

    func body(content: Content) -> some View {
        content.environment(
            \.studioAccessibilityOverrides,
            profile?.studioOverrides ?? .none
        )
    }
}

private extension StudioUITestAccessibilityProfile {
    var studioOverrides: StudioAccessibilityOverrides {
        switch self {
        case .reduceMotion:
            StudioAccessibilityOverrides(reduceMotion: true)
        case .reduceTransparency:
            StudioAccessibilityOverrides(reduceTransparency: true)
        case .increasedContrast:
            StudioAccessibilityOverrides(increasedContrast: true)
        case .differentiateWithoutColor:
            StudioAccessibilityOverrides(differentiateWithoutColor: true)
        case .voiceOver:
            StudioAccessibilityOverrides(voiceOver: true)
        }
    }
}

private extension StudioAppearancePreference {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

}

private struct StudioQualificationCaptureWindowOpener: View {
    let model: StudioAppModel
    @State private var didRequestMainWindow = false

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onAppear {
                guard !didRequestMainWindow,
                      QualificationCaptureLaunchPolicy.shouldOpenMainWindow(
                          arguments: ProcessInfo.processInfo.arguments
                      ) else { return }
                didRequestMainWindow = true
                model.startQualificationCaptureIfRequested()
            }
    }
}

private final class StudioWindowConfigurationView: NSView {
    private var didApplyUITestWindowConfiguration = false
    private var isApplyingUITestWindowConfiguration = false
    private var uiTestWindowCommandName: Notification.Name?

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        configureWindow()
    }

    func configureWindow() {
        guard let window else { return }
        StudioMainWindowFocus.register(window)
        if window.tabbingMode != .disallowed {
            window.tabbingMode = .disallowed
        }
        if window.identifier != StudioWindowIdentity.main {
            window.identifier = StudioWindowIdentity.main
        }
        if let contentView = window.contentView {
            contentView.setAccessibilityLabel("IPXease workspace")
            contentView.setAccessibilityIdentifier(StudioControlID.Shell.workspace)
        }
        registerUITestWindowCommandIfRequested()
        applyUITestWindowConfigurationIfRequested(to: window)
    }

    private func registerUITestWindowCommandIfRequested() {
        guard uiTestWindowCommandName == nil,
              let token = StudioUITestWindowCommandPolicy.token(
                in: ProcessInfo.processInfo.arguments
              ) else {
            return
        }

        let name = StudioUITestWindowCommandPolicy.notificationName(for: token)
        uiTestWindowCommandName = name
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(applyUITestWindowSizeCommand(_:)),
            name: name,
            object: nil,
            suspensionBehavior: .deliverImmediately
        )
    }

    @objc private func applyUITestWindowSizeCommand(_ notification: Notification) {
        guard notification.name == uiTestWindowCommandName,
              let window else {
            return
        }

        guard let command = StudioUITestWindowCommandPolicy.command(from: notification) else {
            return
        }
        if case let .fullScreen(fullScreenTarget) = command {
            let isFullScreen = window.styleMask.contains(.fullScreen)
            if isFullScreen != fullScreenTarget {
                window.toggleFullScreen(nil)
            }
            return
        }

        guard case let .windowSize(width, height) = command else {
            return
        }

        var frame = window.frame
        frame.size = NSSize(width: CGFloat(width), height: CGFloat(height))
        window.setFrame(frame, display: true, animate: false)
    }

    private func applyUITestWindowConfigurationIfRequested(to window: NSWindow) {
        guard !didApplyUITestWindowConfiguration,
              !isApplyingUITestWindowConfiguration else { return }
        let arguments = ProcessInfo.processInfo.arguments
        let requestedSize = StudioUITestWindowCommandPolicy.windowSize(in: arguments)
        let requestedDisplayID = StudioUITestWindowCommandPolicy.displayID(in: arguments)
        guard requestedSize != nil || requestedDisplayID != nil else { return }
        isApplyingUITestWindowConfiguration = true

        // WindowGroup applies its default size after the content view first
        // attaches. Defer the UUID-gated test-only size/placement override one
        // main-queue turn so it wins that initial sizing pass. Display lookup
        // must be unique and uses public NSScreen identity; ambiguous topology
        // performs no placement and the XCTest binding fails closed.
        DispatchQueue.main.async { [weak self, weak window] in
            guard let self, let window else { return }
            var frame = window.frame
            if let requestedSize {
                frame.size = requestedSize
            }
            if let requestedDisplayID {
                let matchingScreens = NSScreen.screens.filter {
                    ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?
                        .uint32Value == requestedDisplayID
                }
                if matchingScreens.count == 1, let screen = matchingScreens.first {
                    frame.origin = NSPoint(
                        x: screen.visibleFrame.midX - frame.width / 2,
                        y: screen.visibleFrame.midY - frame.height / 2
                    )
                }
            }
            window.setFrame(frame, display: true, animate: false)
            self.didApplyUITestWindowConfiguration = true
            self.isApplyingUITestWindowConfiguration = false
        }
    }
}

private struct StudioWindowTabbingDisabler: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        StudioWindowConfigurationView(frame: .zero)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? StudioWindowConfigurationView)?.configureWindow()
    }
}
