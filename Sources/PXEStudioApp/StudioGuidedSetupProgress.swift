import Foundation

/// Guided setup completion describes the walkthrough, not a running server.
/// Network Start continues to own its independent readiness and authorization.
enum StudioGuidedSetupProgress {
    static let titles = [
        "Welcome", "Helper", "Wired network", "Router safety",
        "Storage & privacy", "First image", "Boot profile", "Diagnostics",
        "Ready to explore",
    ]

    static var finalStep: Int { titles.count - 1 }

    static func normalizedStep(_ savedStep: Int) -> Int {
        min(max(savedStep, 0), finalStep)
    }

    static func canAdvance(from step: Int, prerequisitePassed: Bool) -> Bool {
        normalizedStep(step) == finalStep || prerequisitePassed
    }
}
