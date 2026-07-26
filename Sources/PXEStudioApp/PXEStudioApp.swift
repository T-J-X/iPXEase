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
                .frame(minWidth: 1_080, minHeight: 700)
                .onAppear { appDelegate.model = model }
        }
        .defaultSize(width: 1_420, height: 880)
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
        }
        .menuBarExtraStyle(.window)

        Settings {
            StudioSettingsView()
                .environment(model)
                .frame(width: 620, height: 510)
        }
    }
}
