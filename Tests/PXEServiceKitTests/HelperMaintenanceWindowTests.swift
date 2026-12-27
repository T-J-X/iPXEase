import Foundation
import Testing
@testable import PXEServiceKit

@Suite("Privileged maintenance deadline")
struct HelperMaintenanceWindowTests {
    @Test("Both sides reject elapsed time at or beyond the 30-second reservation")
    func elapsedDeadline() {
        let start = ContinuousClock.now
        let app = HelperMaintenanceWindow(startedAt: start)
        var helper = HelperMaintenanceBarrier()
        let reserve = helper.reserve(at: start.advanced(by: .seconds(2)))
        #expect(!app.isCurrent(at: start.advanced(by: .nanoseconds(-1))))
        #expect(app.isCurrent(at: start))
        let last = start.advanced(by: .seconds(30)).advanced(by: .nanoseconds(-1))
        #expect(app.isCurrent(at: last))
        #expect(helper.owns(reserve, at: last))
        // The app must reject a delayed composite Stop even while the
        // later service reservation is still live.
        #expect(!app.isCurrent(at: start.advanced(by: .seconds(30))))
        #expect(helper.owns(reserve, at: start.advanced(by: .seconds(31))))
        #expect(!helper.isReserved(at: start.advanced(by: .seconds(32))))
    }

    @Test("Retry failure preserves the original reservation and its deadline")
    func rollback() {
        let start = ContinuousClock.now
        var barrier = HelperMaintenanceBarrier()
        let first = barrier.reserve(at: start)
        let retry = barrier.reserve(at: start.advanced(by: .seconds(20)))
        let check = start.advanced(by: .seconds(21))
        #expect(barrier.owns(retry, at: check))
        #expect(!barrier.owns(first, at: check))
        barrier.rollback(retry)
        #expect(barrier.owns(first, at: check))
        #expect(!barrier.isReserved(at: start.advanced(by: .seconds(30))))
    }

    @Test("An older rollback cannot clear a reservation issued in the same clock tick")
    func staleRollback() {
        let start = ContinuousClock.now
        var barrier = HelperMaintenanceBarrier()
        #expect(!barrier.isReserved(at: start))
        let first = barrier.reserve(at: start)
        let replacement = barrier.reserve(at: start)
        barrier.rollback(first)
        #expect(barrier.owns(replacement, at: start))
        #expect(!barrier.owns(first, at: start))
        var fresh = HelperMaintenanceBarrier()
        let cancelled = fresh.reserve(at: start)
        fresh.rollback(cancelled)
        #expect(!fresh.isReserved(at: start))
    }
}
