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

    /// Catalog history is read before downloads. An empty catalog alone
    /// cannot establish that there are no operations to display.
    func includingDownloads(hasUsableSnapshot: Bool, failure: String?) -> Self {
        guard self == .ready, !hasUsableSnapshot else { return self }
        return failure == nil ? .initialLoading : .unavailable
    }
}
