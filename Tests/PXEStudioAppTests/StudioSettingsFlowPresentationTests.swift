import Testing
@testable import PXEStudioApp

@Suite("Guided app setup usability")
struct StudioGuidedSetupProgressTests {
    @Test("saved steps outside the current walkthrough are safe before first render")
    func boundsRestoredStep() {
        for saved in [Int.min, -1, 0, 4, StudioGuidedSetupProgress.finalStep, 99, Int.max] {
            let step = StudioGuidedSetupProgress.normalizedStep(saved)
            #expect(StudioGuidedSetupProgress.titles.indices.contains(step))
            #expect(!StudioGuidedSetupProgress.titles[step].isEmpty)
        }
        #expect(StudioGuidedSetupProgress.normalizedStep(Int.min) == 0)
        #expect(StudioGuidedSetupProgress.normalizedStep(Int.max) == StudioGuidedSetupProgress.finalStep)
    }

    @Test("finishing the walkthrough does not require starting the network")
    func finishesOffline() {
        #expect(StudioGuidedSetupProgress.canAdvance(
            from: StudioGuidedSetupProgress.finalStep, prerequisitePassed: false
        ))
    }

    @Test("earlier guided checks retain their prerequisites")
    func keepsPrerequisites() {
        for step in 0..<StudioGuidedSetupProgress.finalStep {
            #expect(!StudioGuidedSetupProgress.canAdvance(from: step, prerequisitePassed: false))
            #expect(StudioGuidedSetupProgress.canAdvance(from: step, prerequisitePassed: true))
        }
    }
}

@Suite("Operation history presentation")
struct StudioOperationHistoryPresentationTests {
    @Test("a first read has a loading state rather than a false empty history")
    func waitsForFirstSnapshot() {
        #expect(StudioOperationHistoryPresentation.resolve(
            hasUsableSnapshot: false, isStale: false, failure: nil
        ) == .initialLoading)
        #expect(StudioOperationHistoryPresentation.resolve(
            hasUsableSnapshot: true, isStale: false, failure: nil
        ) == .ready)
    }

    @Test("stale or failed reads keep previous records visible with refresh guidance")
    func preservesStaleHistory() {
        #expect(StudioOperationHistoryPresentation.resolve(
            hasUsableSnapshot: true, isStale: true, failure: nil
        ) == .refreshNeeded)
        #expect(StudioOperationHistoryPresentation.resolve(
            hasUsableSnapshot: true, isStale: false, failure: "Read failed"
        ) == .refreshNeeded)
    }

    @Test("an unsuccessful initial read remains an error rather than an empty result")
    func firstReadFailureIsUnavailable() {
        #expect(StudioOperationHistoryPresentation.resolve(
            hasUsableSnapshot: false, isStale: false, failure: "Read failed"
        ) == .unavailable)
    }
}
