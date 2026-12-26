import AppKit
import SwiftUI

/// SwiftUI's onDismiss can precede AppKit's sheet detachment. A request belongs
/// only to the palette and workspace that produced it, and is consumed once.
@MainActor
final class StudioCommandPaletteHandoff {
    enum AttachmentState: Equatable {
        case waiting, ready, invalidated
    }

    enum Outcome: Equatable {
        case performed, cancelled, timedOut, alreadyStarted
    }

    static let timeoutRecoveryMessage =
        "The command palette did not finish closing. Close it, then press ⌘K and choose the action again."

    private let attachmentState: @MainActor () -> AttachmentState
    private let currentTime: @MainActor () -> ContinuousClock.Instant
    private let waitForAttachmentChange: @MainActor () async throws -> Void
    private var hasStarted = false

    init(
        attachmentState: @escaping @MainActor () -> AttachmentState,
        currentTime: @escaping @MainActor () -> ContinuousClock.Instant = { ContinuousClock().now },
        waitForAttachmentChange: @escaping @MainActor () async throws -> Void = {
            try await Task.sleep(for: .milliseconds(10))
        }
    ) {
        self.attachmentState = attachmentState
        self.currentTime = currentTime
        self.waitForAttachmentChange = waitForAttachmentChange
    }

    convenience init?(paletteWindow: NSWindow?) {
        guard let paletteWindow,
              let origin = paletteWindow.sheetParent,
              StudioMainWindowFocus.isRegisteredWorkspace(origin),
              origin.attachedSheet === paletteWindow else { return nil }
        self.init(attachmentState: { [weak origin, weak paletteWindow] in
            let attachment = Self.attachmentState(
                originatingWindow: origin, paletteWindow: paletteWindow
            )
            guard attachment != .invalidated,
                  let origin,
                  let application = NSApp,
                  application.isActive else { return .invalidated }

            // A transient nil key window or the outgoing palette can occur
            // while AppKit restores workspace focus. A different window is
            // a new user flow, so it cancels rather than stealing focus back.
            guard let keyWindow = application.keyWindow else { return .waiting }
            if keyWindow === paletteWindow { return .waiting }
            guard keyWindow === origin else { return .invalidated }
            if let mainWindow = application.mainWindow, mainWindow !== origin {
                return .invalidated
            }
            return attachment
        })
    }

    static func attachmentState(
        originatingWindow: NSWindow?, paletteWindow: NSWindow?
    ) -> AttachmentState {
        guard let origin = originatingWindow,
              StudioMainWindowFocus.isRegisteredWorkspace(origin) else { return .invalidated }
        if let attached = origin.attachedSheet {
            guard let paletteWindow, attached === paletteWindow else { return .invalidated }
            if let parent = paletteWindow.sheetParent, parent !== origin { return .invalidated }
            return .waiting
        }
        if let parent = paletteWindow?.sheetParent {
            return parent === origin ? .waiting : .invalidated
        }
        return .ready
    }

    func performWhenDetached(
        timeout: Duration = .seconds(2),
        isCurrent: @MainActor () -> Bool,
        perform: @MainActor () -> Void
    ) async -> Outcome {
        guard !hasStarted else { return .alreadyStarted }
        hasStarted = true
        let deadline = currentTime().advanced(by: timeout)
        while true {
            guard !Task.isCancelled, isCurrent() else { return .cancelled }
            switch attachmentState() {
            case .invalidated:
                return .cancelled
            case .ready:
                // No suspension between final invalidation checks and action.
                guard !Task.isCancelled, isCurrent() else { return .cancelled }
                guard currentTime() < deadline else { return .timedOut }
                perform()
                return .performed
            case .waiting:
                guard currentTime() < deadline else { return .timedOut }
                do { try await waitForAttachmentChange() }
                catch { return .cancelled }
            }
        }
    }
}

/// Updated by AppKit attachment, without mutating SwiftUI state during layout.
@MainActor
final class StudioCommandPaletteWindowReference {
    weak var window: NSWindow?
}

struct StudioCommandPaletteWindowReader: NSViewRepresentable {
    let reference: StudioCommandPaletteWindowReference

    func makeNSView(context: Context) -> NSView {
        StudioCommandPaletteWindowCaptureView(reference: reference)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        reference.window = nsView.window
    }
}

private final class StudioCommandPaletteWindowCaptureView: NSView {
    private let reference: StudioCommandPaletteWindowReference

    init(reference: StudioCommandPaletteWindowReference) {
        self.reference = reference
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { return nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        reference.window = window
    }
}
