import AppKit
import SwiftUI

enum StudioWindowIdentity {
    static let main = NSUserInterfaceItemIdentifier("dev.pxestudio.main")
}

@main
@MainActor
struct PXEaseApp: App {
    @NSApplicationDelegateAdaptor(StudioAppDelegate.self) private var appDelegate
    @State private var model: StudioAppModel

    init() {
        NSWindow.allowsAutomaticWindowTabbing = false
        PXEaseLegacyIdentity.migrateUserDefaults()
        _model = State(initialValue: StudioAppModel())
    }

    var body: some Scene {
        WindowGroup(StudioBrand.displayName, id: "main") {
            StudioRootView()
                .environment(model)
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
                Button("Import ISO…") { model.isShowingImporter = true }
                    .keyboardShortcut("o", modifiers: .command)
                    .disabled(!model.canImportImage)
            }
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { model.checkForUpdates() }
                    .disabled(!model.canCheckForUpdates)
            }
            CommandMenu("Server") {
                Button(model.serverToggleTitle) {
                    model.toggleServer()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!model.canToggleServer)

                Divider()

                Button("Run Diagnostics") {
                    model.destination = .diagnostics
                    model.runDiagnostics()
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(!model.canRunDiagnostics)

                Divider()

                Button("Show Operations") {
                    model.isShowingOperations = true
                }
                .keyboardShortcut("0", modifiers: [.command, .shift])
            }

            CommandMenu("Navigate") {
                ForEach(Array(StudioDestination.allCases.enumerated()), id: \.element.id) { index, destination in
                    Button(destination.title) { model.destination = destination }
                        .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
                }
            }

            CommandGroup(after: .sidebar) {
                Button(model.isRightPanelVisibleInWorkspace ? "Hide Right Panel" : "Show Right Panel") {
                    model.toggleRightPanel()
                }
                .disabled(!model.canPresentRightPanel)
                .keyboardShortcut("i", modifiers: [.command, .option])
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
                .onAppear { appDelegate.model = model }
        } label: {
            StudioMenuBarItemLabel(status: model.shellStatus)
                .background {
                    StudioQualificationCaptureWindowOpener(model: model)
                }
                .onAppear { appDelegate.model = model }
        }
        .menuBarExtraStyle(.window)

        Settings {
            StudioSettingsView()
                .environment(model)
                .frame(minWidth: 720, minHeight: 520)
                .windowDismissBehavior(.enabled)
                .windowMinimizeBehavior(.disabled)
                .windowResizeBehavior(.disabled)
                .windowFullScreenBehavior(.disabled)
        }
        .windowToolbarStyle(.unified(showsTitle: false))
    }
}

private struct StudioQualificationCaptureWindowOpener: View {
    let model: StudioAppModel
    @Environment(\.openWindow) private var openWindow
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
                // MenuBarExtra's label is the earliest reliable appearance
                // path for marker launches. Start the owner-authorized
                // qualification session here so the daemon publishes the
                // capture generation before the main window finishes
                // appearing. StudioRootView repeats this call defensively;
                // StudioAppModel de-duplicates it by launch.
                model.startQualificationCaptureIfRequested()
                DispatchQueue.main.async {
                    openWindow(id: "main")
                }
            }
    }
}

private final class StudioWindowConfigurationView: NSView {
    private var didApplyUITestWindowSize = false
    private var isApplyingUITestWindowSize = false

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
        applyUITestWindowSizeIfRequested(to: window)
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
