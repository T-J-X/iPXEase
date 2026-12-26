import AppKit
import Testing
@testable import PXEStudioApp

@MainActor
@Suite("Workspace window reuse", .serialized)
struct StudioMainWindowFocusTests {
    @Test("registered workspaces survive a rewritten SwiftUI identifier")
    func rewrittenIdentifier() throws {
        let workspace = makeWindow()
        defer { workspace.close() }
        StudioMainWindowFocus.register(workspace)
        workspace.identifier = NSUserInterfaceItemIdentifier("main-AppWindow-1")
        let settings = makeWindow()
        defer { settings.close() }

        let found = try #require(StudioMainWindowFocus.existingWorkspace(preferredWindows: [settings, workspace]))

        #expect(found === workspace)
    }

    @Test("when multiple real workspaces exist the preferred registered window is reused")
    func preferredWorkspace() throws {
        let first = makeWindow()
        let second = makeWindow()
        defer { first.close(); second.close() }
        StudioMainWindowFocus.register(first)
        StudioMainWindowFocus.register(second)

        let found = try #require(StudioMainWindowFocus.existingWorkspace(preferredWindows: [second, first]))

        #expect(found === second)
    }

    @Test("closing a workspace removes it even when a caller still retains the window")
    func closedWorkspaceIsUnavailable() {
        let workspace = makeWindow()
        StudioMainWindowFocus.register(workspace)
        workspace.close()

        #expect(StudioMainWindowFocus.existingWorkspace(preferredWindows: [workspace]) !== workspace)
    }

    @Test("registration does not retain a released workspace window")
    func weakRegistration() {
        weak var observed: NSWindow?
        autoreleasepool {
            let workspace = makeWindow()
            observed = workspace
            StudioMainWindowFocus.register(workspace)
        }

        #expect(observed == nil)
    }

    private func makeWindow() -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: .init(x: 0, y: 0, width: 900, height: 620),
            styleMask: [.titled], backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        return window
    }
}
