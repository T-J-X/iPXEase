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

    var body: some Scene {
        WindowGroup("PXE Studio", id: "main") {
            StudioRootView()
                .environment(model)
                .frame(minWidth: 900, minHeight: 620)
                .onAppear { appDelegate.model = model }
        }
        .defaultSize(width: 1_420, height: 880)
        .defaultPosition(.center)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Import ISO…") { model.isShowingImporter = true }
                    .keyboardShortcut("o", modifiers: .command)
                    .disabled(!model.canBeginPrivilegedOperation)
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
                .disabled(model.isDiagnosticsRunning || !model.canBeginPrivilegedOperation)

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
                Button(model.isInspectorPresented ? "Hide Inspector" : "Show Inspector") {
                    model.isInspectorPresented.toggle()
                }
                .disabled(!model.canPresentInspector)
                .keyboardShortcut("i", modifiers: [.command, .option])
            }
        }

        MenuBarExtra(
            "PXE Studio",
            systemImage: model.isConfirmedOnline ? "dot.radiowaves.left.and.right" : "network",
            isInserted: Binding(
                get: { model.showMenuBarItem },
                set: { model.showMenuBarItem = $0 }
            )
        ) {
            StudioMenuBarView()
                .environment(model)
        }
        .menuBarExtraStyle(.window)

        Settings {
            StudioSettingsView()
                .environment(model)
                .frame(minWidth: 720, minHeight: 520)
        }
    }
}
