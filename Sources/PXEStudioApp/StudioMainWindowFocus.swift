import AppKit

/// Tracks the actual workspace windows independently of SwiftUI's scene
/// identifiers, which can replace an identifier assigned during attachment.
@MainActor
enum StudioMainWindowFocus {
    private static let workspaceWindows = NSHashTable<NSWindow>.weakObjects()
    private static let closeObserver = NotificationCenter.default.addObserver(
        forName: NSWindow.willCloseNotification,
        object: nil,
        queue: .main
    ) { notification in
        guard let window = notification.object as? NSWindow else { return }
        MainActor.assumeIsolated {
            workspaceWindows.remove(window)
        }
    }

    static func register(_ window: NSWindow) {
        _ = closeObserver
        workspaceWindows.add(window)
    }

    static func isRegisteredWorkspace(_ window: NSWindow) -> Bool {
        workspaceWindows.contains(window)
    }

    static func existingWorkspace(preferredWindows: [NSWindow]) -> NSWindow? {
        preferredWindows.first(where: { workspaceWindows.contains($0) })
            ?? workspaceWindows.allObjects.first
    }

    @discardableResult
    static func activateExistingWorkspace() -> Bool {
        guard let application = NSApp else { return false }
        let preferred = [application.keyWindow, application.mainWindow].compactMap { $0 }
            + application.orderedWindows
        guard let window = existingWorkspace(preferredWindows: preferred) else { return false }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        application.activate()
        return true
    }
}
