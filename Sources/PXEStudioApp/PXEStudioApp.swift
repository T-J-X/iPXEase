import AppKit
import SwiftUI

@main
@MainActor
struct PXEStudioApp: App {
    @NSApplicationDelegateAdaptor(StudioAppDelegate.self) private var appDelegate
    @State private var model: StudioAppModel

    init() {
        _model = State(initialValue: StudioAppModel())
    }

    private var resolvedColorScheme: ColorScheme? {
        guard isDemoOrFixtureMode else { return nil }
        switch ProcessInfo.processInfo.environment["PXE_STUDIO_APPEARANCE"]?.lowercased() {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    private var isDemoOrFixtureMode: Bool {
        if ProcessInfo.processInfo.environment["PXE_STUDIO_DEMO_MODE"] == "1" { return true }
        if ProcessInfo.processInfo.environment["PXE_STUDIO_SERVICE_MODE"] == "local" { return true }
        #if DEBUG
        return ProcessInfo.processInfo.environment["PXE_STUDIO_SERVICE_MODE"] != "production"
        #else
        return false
        #endif
    }

    private var fixtureWidth: CGFloat {
        ProcessInfo.processInfo.environment["PXE_STUDIO_FIXTURE_WIDTH"].flatMap(Double.init).map { CGFloat($0) } ?? 1_420
    }

    private var fixtureHeight: CGFloat {
        ProcessInfo.processInfo.environment["PXE_STUDIO_FIXTURE_HEIGHT"].flatMap(Double.init).map { CGFloat($0) } ?? 880
    }

    var body: some Scene {
        WindowGroup("PXE Studio", id: "main") {
            StudioRootView()
                .environment(model)
                .frame(minWidth: 900, minHeight: 620)
                .preferredColorScheme(resolvedColorScheme)
                .onAppear { appDelegate.model = model }
        }
        .defaultSize(width: fixtureWidth, height: fixtureHeight)
        .defaultPosition(.center)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Import ISO…") { model.isShowingImporter = true }
                    .keyboardShortcut("o", modifiers: .command)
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
                .disabled(model.isPerformingCommand)
            }

            CommandMenu("Navigate") {
                ForEach(Array(StudioDestination.allCases.enumerated()), id: \.element.id) { index, destination in
                    Button(destination.title) { model.destination = destination }
                        .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
                }
            }

            CommandGroup(after: .sidebar) {
                Button(model.isInspectorPresented ? "Hide Inspector" : "Show Inspector") {
                    model.isInspectorPresented.toggle()
                }
                .disabled(!model.canPresentInspector)
                .keyboardShortcut("i", modifiers: [.command, .option])
            }
        }

        MenuBarExtra(
            "PXE Studio",
            systemImage: model.isOnline ? "dot.radiowaves.left.and.right" : "network",
            isInserted: Binding(
                get: { model.showMenuBarItem },
                set: { model.showMenuBarItem = $0 }
            )
        ) {
            StudioMenuBarView()
                .environment(model)
                .preferredColorScheme(resolvedColorScheme)
        }
        .menuBarExtraStyle(.window)

        Settings {
            StudioSettingsView()
                .environment(model)
                .frame(minWidth: 720, minHeight: 520)
                .preferredColorScheme(resolvedColorScheme)
        }
    }
}
