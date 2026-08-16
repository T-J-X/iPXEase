import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Workspace layout policy", .serialized)
struct StudioLayoutPolicyTests {
    @Test("presented inspector stays presented inside the hysteresis margin")
    func presentedInspectorHoldsInsideMargin() {
        let breakpoint = StudioWorkspaceLayoutPolicy.minimumInspectorWidthWithoutSidebar
        // 12pt below the breakpoint, but inside the 24pt margin: the presented
        // inspector must not flip (width jitter during NavigationSplitView
        // negotiation around the breakpoint is what re-enters the AppKit
        // constraint-update loop on macOS 27 beta).
        #expect(
            StudioWorkspaceLayoutPolicy.stableInspectorFit(
                width: breakpoint - 12,
                currentlyFits: true
            )
        )
    }

    @Test("presented inspector dismisses beyond the hysteresis margin")
    func presentedInspectorDismissesOutsideMargin() {
        let breakpoint = StudioWorkspaceLayoutPolicy.minimumInspectorWidthWithoutSidebar
        #expect(
            !StudioWorkspaceLayoutPolicy.stableInspectorFit(
                width: breakpoint - StudioWorkspaceLayoutPolicy.inspectorHysteresisMargin - 1,
                currentlyFits: true
            )
        )
    }

    @Test("dismissed inspector requires the strict breakpoint")
    func dismissedInspectorUsesStrictBreakpoint() {
        let breakpoint = StudioWorkspaceLayoutPolicy.minimumInspectorWidthWithoutSidebar
        // Inside the margin but below the strict breakpoint: stays dismissed.
        #expect(
            !StudioWorkspaceLayoutPolicy.stableInspectorFit(
                width: breakpoint - 1,
                currentlyFits: false
            )
        )
        #expect(
            StudioWorkspaceLayoutPolicy.stableInspectorFit(
                width: breakpoint,
                currentlyFits: false
            )
        )
    }

    @Test("decision is monotonic around the breakpoint")
    func decisionIsMonotonic() {
        let breakpoint = StudioWorkspaceLayoutPolicy.minimumInspectorWidthWithoutSidebar
        var currentlyFits = false
        var previous = false
        var flips = 0
        for width in stride(from: breakpoint - 40, through: breakpoint + 40, by: 1) {
            let fits = StudioWorkspaceLayoutPolicy.stableInspectorFit(
                width: width,
                currentlyFits: currentlyFits
            )
            if fits != previous { flips += 1 }
            if fits { currentlyFits = true }
            previous = fits
        }
        // Present at the breakpoint, hold through the margin, dismiss below:
        // at most two flips across the whole sweep, never a cycle.
        #expect(flips <= 2)
    }
}
