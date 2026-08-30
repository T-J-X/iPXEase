import AppKit
import SwiftUI

enum StudioWindowIdentity {
    static let main = NSUserInterfaceItemIdentifier("dev.pxestudio.main")
}

enum StudioUITestWindowCommandPolicy {
    static let tokenArgument = "-PXEaseUITestWindowCommandToken"
    private static let notificationPrefix = "dev.pxestudio.ui-test.set-window-size."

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
}

@main
@MainActor
struct PXEaseApp: App {
    @NSApplicationDelegateAdaptor(StudioAppDelegate.self) private var appDelegate
    @State private var model: StudioAppModel

    init() {
        NSWindow.allowsAutomaticWindowTabbing = false
        PXEaseLegacyIdentity.migrateUserDefaults()
        _model = State(initialValue: StudioAppModel(
            catalogPresentationCache: StudioCatalogPresentationCache()
        ))
    }

    var body: some Scene {
        WindowGroup(StudioBrand.displayName, id: "main") {
            StudioRootView()
                .environment(model)
                .preferredColorScheme(model.appearancePreference.colorScheme)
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
                .preferredColorScheme(model.appearancePreference.colorScheme)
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
                .preferredColorScheme(model.appearancePreference.colorScheme)
        }

        Settings {
            StudioSettingsView()
                .environment(model)
                .preferredColorScheme(model.appearancePreference.colorScheme)
                .frame(minWidth: 720, minHeight: 520)
                .windowDismissBehavior(.enabled)
                .windowMinimizeBehavior(.disabled)
                .windowResizeBehavior(.disabled)
                .windowFullScreenBehavior(.disabled)
        }
        .windowToolbarStyle(.unified(showsTitle: false))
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
    private var didApplyUITestWindowSize = false
    private var isApplyingUITestWindowSize = false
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
        registerUITestWindowCommandIfRequested()
        applyUITestWindowSizeIfRequested(to: window)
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
              let window,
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

    private func applyUITestWindowSizeIfRequested(to window: NSWindow) {
        guard !didApplyUITestWindowSize,
              let argumentIndex = ProcessInfo.processInfo.arguments.firstIndex(
                of: "-PXEaseUITestWindowSize"
              ),
              argumentIndex + 1 < ProcessInfo.processInfo.arguments.count else {
            return
        }

        let sizeText = ProcessInfo.processInfo.arguments[argumentIndex + 1]
        let components = sizeText.split(separator: "x", omittingEmptySubsequences: true)
        guard components.count == 2,
              let width = Double(components[0]),
              let height = Double(components[1]),
              width >= 900,
              height >= 620 else {
            return
        }

        guard !isApplyingUITestWindowSize else { return }
        isApplyingUITestWindowSize = true

        // WindowGroup applies its default size after the content view first
        // attaches. Defer the test-only override one main-queue turn so it
        // wins that initial sizing pass instead of being immediately
        // replaced by the default window frame.
        DispatchQueue.main.async { [weak self, weak window] in
            guard let self, let window else { return }
            var frame = window.frame
            frame.size = NSSize(width: width, height: height)
            window.setFrame(frame, display: true, animate: false)
            self.didApplyUITestWindowSize = true
            self.isApplyingUITestWindowSize = false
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
