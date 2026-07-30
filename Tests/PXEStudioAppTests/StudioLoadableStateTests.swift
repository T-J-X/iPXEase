import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Typed feature loading state")
struct StudioLoadableStateTests {
    @Test("reload failures retain last-known truth and mark it stale")
    func retainsValueAcrossReloadFailure() {
        var state = StudioLoadableState(value: [String]())
        let observedAt = Date(timeIntervalSince1970: 100)

        state.beginLoading()
        #expect(state.phase == .loading)
        state.succeed(with: ["verified"], revision: 7, observedAt: observedAt)
        #expect(state.freshness == .current)
        #expect(state.revision == 7)

        state.beginLoading()
        #expect(state.phase == .reloading)
        state.fail("helper disconnected", at: Date(timeIntervalSince1970: 110))

        #expect(state.value == ["verified"])
        #expect(state.phase == .idle)
        #expect(state.freshness == .stale)
        #expect(state.observedAt == observedAt)
        #expect(state.failure?.message == "helper disconnected")
    }

    @Test("a first-load failure remains explicitly unavailable")
    func firstFailureIsUnavailable() {
        var state = StudioLoadableState(value: 0)
        state.beginLoading()
        state.fail("not connected")

        #expect(state.value == 0)
        #expect(state.freshness == .unavailable)
        #expect(state.observedAt == nil)
    }

    @Test("lower revisions and older same-revision observations cannot roll state back")
    func rejectsSupersededSuccess() {
        var state = StudioLoadableState(value: ["initial"])
        let currentDate = Date(timeIntervalSince1970: 200)
        let acceptedCurrent = state.succeed(
            with: ["current"],
            revision: 8,
            observedAt: currentDate
        )
        #expect(acceptedCurrent)

        let acceptedLowerRevision = state.succeed(
            with: ["lower revision"],
            revision: 7,
            observedAt: Date(timeIntervalSince1970: 300)
        )
        let acceptedOlderObservation = state.succeed(
            with: ["older observation"],
            revision: 8,
            observedAt: Date(timeIntervalSince1970: 199)
        )
        #expect(!acceptedLowerRevision)
        #expect(!acceptedOlderObservation)
        #expect(state.value == ["current"])
        #expect(state.revision == 8)
        #expect(state.observedAt == currentDate)
    }

    @Test("aggregate revision domains serialize unrelated target requests")
    func aggregateDomainsAreSingleFlight() {
        var tracker = StudioOperationTracker()
        let firstDownload = tracker.begin(.download("first"), label: "First")
        #expect(firstDownload != nil)
        #expect(tracker.begin(.download("second"), label: "Second") == nil)
        #expect(tracker.begin(.diagnostics, label: "Diagnostics") != nil)

        let firstProfile = tracker.begin(.profile(UUID()), label: "Profile one")
        #expect(firstProfile != nil)
        #expect(tracker.begin(.profile(UUID()), label: "Profile two") != nil)
    }
}
