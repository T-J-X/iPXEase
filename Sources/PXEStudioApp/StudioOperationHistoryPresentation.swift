import Foundation

/// A missing first snapshot must not be presented as an empty history, and
/// retained records remain visible while the operator retries a stale read.
enum StudioOperationHistoryPresentation: Equatable, Sendable {
    case initialLoading
    case refreshNeeded
    case ready
    case unavailable

    static func resolve(
        hasUsableSnapshot: Bool,
        isStale: Bool,
        failure: String?
    ) -> Self {
        guard hasUsableSnapshot else {
            return failure == nil ? .initialLoading : .unavailable
        }
        return isStale || failure != nil ? .refreshNeeded : .ready
    }
}
