import AppKit
import SwiftUI

enum StudioWindowIdentity {
    static let main = NSUserInterfaceItemIdentifier("dev.pxestudio.main")
}

enum StudioUITestWindowCommandPolicy {
    static let tokenArgument = "-PXEaseUITestWindowCommandToken"
    static let displayNameArgument = "-PXEaseUITestDisplayName"
    private static let notificationPrefix = "dev.pxestudio.ui-test.set-window-size."
    private static let detailWidthKey = "detailWidth"
    private static let sidebarVisibleKey = "sidebarVisible"
    private static let fullScreenKey = "fullScreen"
    static let supportedDetailWidths: Set<Int> = [995, 996, 1_019, 1_020]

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

    static func displayName(in arguments: [String]) -> String? {
        guard token(in: arguments) != nil else { return nil }
        let argumentIndices = arguments.indices.filter {
            arguments[$0] == displayNameArgument
        }
        guard argumentIndices.count == 1,
              let argumentIndex = argumentIndices.first,
              argumentIndex + 1 < arguments.count else {
            return nil
        }
        let name = arguments[argumentIndex + 1]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    static func notificationName(for token: String) -> Notification.Name {
        Notification.Name(notificationPrefix + token)
    }

    static func requestWindowSize(_ size: CGSize, token: String) {
        NotificationCenter.default.post(
            name: notificationName(for: token),
            object: nil,
            userInfo: [
                "width": NSNumber(value: Double(size.width)),
                "height": NSNumber(value: Double(size.height)),
            ]
        )
    }

    static func requestDetailWidth(_ width: Int, token: String) {
        guard supportedDetailWidths.contains(width) else { return }
        NotificationCenter.default.post(
            name: notificationName(for: token),
            object: nil,
            userInfo: [detailWidthKey: NSNumber(value: width)]
        )
    }

    static func requestSidebarVisibility(_ isVisible: Bool, token: String) {
        NotificationCenter.default.post(
            name: notificationName(for: token),
            object: nil,
            userInfo: [sidebarVisibleKey: isVisible]
        )
    }

    static func requestFullScreen(_ isFullScreen: Bool, token: String) {
        NotificationCenter.default.post(
            name: notificationName(for: token),
            object: nil,
            userInfo: [fullScreenKey: isFullScreen]
        )
    }

    static func detailWidthTarget(from notification: Notification) -> CGFloat? {
        guard let number = notification.userInfo?[detailWidthKey] as? NSNumber else {
            return nil
        }
        let width = number.intValue
        guard supportedDetailWidths.contains(width) else { return nil }
        return CGFloat(width)
    }

    static func sidebarVisibilityTarget(from notification: Notification) -> Bool? {
        notification.userInfo?[sidebarVisibleKey] as? Bool
    }

    static func fullScreenTarget(from notification: Notification) -> Bool? {
        notification.userInfo?[fullScreenKey] as? Bool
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
}

enum StudioUITestPresentationPolicy {
    static let appearanceArgument = "-PXEaseUITestAppearance"
    static let accessibilityArgument = "-PXEaseUITestAccessibility"
    static let inspectorPresentedArgument = "-PXEaseUITestInspectorPresented"
    static let performanceScenarioArgument = "-PXEaseUITestPerformanceScenario"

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
}

@main
@MainActor
struct PXEaseApp: App {
    @NSApplicationDelegateAdaptor(StudioAppDelegate.self) private var appDelegate
    @State private var model: StudioAppModel
    private let uiTestPresentationConfiguration: StudioUITestPresentationConfiguration

    init() {
        NSWindow.allowsAutomaticWindowTabbing = false
        PXEaseLegacyIdentity.migrateUserDefaults()
        let presentationConfiguration = StudioUITestPresentationPolicy.configuration(
            in: ProcessInfo.processInfo.arguments
        )
        uiTestPresentationConfiguration = presentationConfiguration
        let persistentPreferences = UserDefaultsStudioPreferencesStore()
        let preferencesStore: any StudioPreferencesStoring
        if StudioUITestWindowCommandPolicy.token(
            in: ProcessInfo.processInfo.arguments
        ) != nil {
            var testPreferences = persistentPreferences.load()
            if let inspectorPresented = presentationConfiguration.inspectorPresented {
                testPreferences.inspectorVisible = inspectorPresented
            }
            // UI automation must begin from explicit launch authority without
            // rewriting the user's durable Settings choices while it toggles
            // presentation state during a test.
            preferencesStore = VolatileStudioPreferencesStore(testPreferences)
        } else {
            preferencesStore = persistentPreferences
        }
        _model = State(initialValue: StudioAppModel(
            preferencesStore: preferencesStore,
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
                    model.destination = .diagnostics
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
                Button(model.isRightPanelVisibleInWorkspace ? "Hide Right Panel" : "Show Right Panel") {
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
                .frame(minWidth: 720, minHeight: 520)
                .windowDismissBehavior(.enabled)
                .windowMinimizeBehavior(.disabled)
                .windowResizeBehavior(.disabled)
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
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        configureWindow()
    }

    func configureWindow() {
        guard let window else { return }
        if window.tabbingMode != .disallowed {
            window.tabbingMode = .disallowed
        }
        if window.identifier != StudioWindowIdentity.main {
            window.identifier = StudioWindowIdentity.main
        }
        if let contentView = window.contentView {
            contentView.setAccessibilityLabel("PXEase workspace")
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
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(applyUITestWindowSizeCommand(_:)),
            name: name,
            object: nil
        )
    }

    @objc private func applyUITestWindowSizeCommand(_ notification: Notification) {
        guard notification.name == uiTestWindowCommandName,
              let window else {
            return
        }

        if let fullScreenTarget = StudioUITestWindowCommandPolicy.fullScreenTarget(
            from: notification
        ) {
            let isFullScreen = window.styleMask.contains(.fullScreen)
            if isFullScreen != fullScreenTarget {
                window.toggleFullScreen(nil)
            }
            return
        }

        guard
              let width = (notification.userInfo?["width"] as? NSNumber)?.doubleValue,
              let height = (notification.userInfo?["height"] as? NSNumber)?.doubleValue,
              width >= 900,
              height >= 620 else {
            return
        }

        var frame = window.frame
        frame.size = NSSize(width: width, height: height)
        window.setFrame(frame, display: true, animate: false)
    }

    private func applyUITestWindowConfigurationIfRequested(to window: NSWindow) {
        guard !didApplyUITestWindowConfiguration,
              !isApplyingUITestWindowConfiguration else { return }
        let arguments = ProcessInfo.processInfo.arguments
        let requestedSize: NSSize? = {
            guard let argumentIndex = arguments.firstIndex(of: "-PXEaseUITestWindowSize"),
                  argumentIndex + 1 < arguments.count else { return nil }
            let components = arguments[argumentIndex + 1]
                .split(separator: "x", omittingEmptySubsequences: true)
            guard components.count == 2,
                  let width = Double(components[0]),
                  let height = Double(components[1]),
                  width >= 900,
                  height >= 620 else { return nil }
            return NSSize(width: width, height: height)
        }()
        let requestedDisplayName = StudioUITestWindowCommandPolicy.displayName(in: arguments)
        guard requestedSize != nil || requestedDisplayName != nil else { return }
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
            if let requestedDisplayName {
                let matchingScreens = NSScreen.screens.filter {
                    $0.localizedName == requestedDisplayName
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
