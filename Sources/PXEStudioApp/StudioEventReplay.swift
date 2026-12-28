import Foundation
import PXECore

/// Owns a single consumer's cursor. A newer refresh can start while the main
/// actor is awaiting a page. Each cursor advance supersedes other requests
/// based on the previous position. Only the newest request can clear it.
@MainActor
final class StudioEventReplay {
    private var cursor: ServiceEventCursor?
    private var activeRefresh: UUID?
    private var projectionVersion = UUID()

    func synchronize(
        fetchPage: @MainActor (ServiceEventListingRequest) async throws -> ServiceEventPage,
        resetOnFailure: (@MainActor () -> Void)? = nil,
        consume: @MainActor (ServiceEventPage, ServiceEventListingRequest) throws -> Void
    ) async throws {
        let refresh = UUID()
        activeRefresh = refresh
        defer {
            if activeRefresh == refresh { activeRefresh = nil }
        }

        do {
            // The journal retains at most 4,096 events in pages of 32.
            var initialTail: UInt64?
            var restartedWindow = false
            var pages = 0
            while pages < 128 {
                let base = projectionVersion
                let request = ServiceEventListingRequest(cursor: cursor)
                let page: ServiceEventPage
                do {
                    page = try await fetchPage(request)
                } catch where request.cursor != cursor {
                    // Another poll committed a page during this fetch. A
                    // failure at the retired cursor cannot erase that progress.
                    return
                }
                // An overlapping request has already advanced the projection.
                // Only the newest pending fetch may retry with the new cursor.
                if base != projectionVersion {
                    guard activeRefresh == refresh else { return }
                    if page.cursor == cursor && !page.hasMore { return }
                    continue
                }
                // A superseded fetch can contribute one valid page while the
                // newer request is still pending and the cursor has not moved.
                guard activeRefresh != nil else { return }
                pages += 1
                try page.validate(for: request)
                try consume(page, request)
                cursor = page.cursor
                projectionVersion = UUID()
                guard activeRefresh == refresh else { return }
                // A live journal can grow while we read it. Finish the window
                // we started and pick up later appends on the next refresh.
                if initialTail == nil || page.discontinuity == .journalReset {
                    restartedWindow = pages > 1
                    initialTail = page.latestSequence
                }
                if !page.hasMore || page.cursor.afterSequence >= (initialTail ?? 0) { return }
            }
            // Pages from a retired journal used part of this poll's budget.
            // Continue the replacement from its committed cursor next time.
            if restartedWindow { return }
            throw ServiceEventContractError.invalid("The bounded service-event replay did not terminate.")
        } catch {
            guard activeRefresh == refresh else { return }
            projectionVersion = UUID()
            if let resetOnFailure {
                cursor = nil
                resetOnFailure()
            }
            throw error
        }
    }
}
