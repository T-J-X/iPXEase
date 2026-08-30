import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Workspace layout policy", .serialized)
struct StudioLayoutPolicyTests {
    @Test("Reduce Motion removes app-authored spatial motion")
    func reduceMotionPolicy() {
        #expect(StudioMotionPolicy.usesSpatialMotion(reduceMotion: false))
        #expect(!StudioMotionPolicy.usesSpatialMotion(reduceMotion: true))
    }

    @Test("presented inspector stays presented inside the hysteresis margin")
    func presentedInspectorHoldsInsideMargin() {
        let breakpoint = StudioWorkspaceLayoutPolicy.minimumInspectorDetailWidth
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
        let breakpoint = StudioWorkspaceLayoutPolicy.minimumInspectorDetailWidth
        #expect(
            !StudioWorkspaceLayoutPolicy.stableInspectorFit(
                width: breakpoint - StudioWorkspaceLayoutPolicy.inspectorHysteresisMargin - 1,
                currentlyFits: true
            )
        )
    }

    @Test("dismissed inspector requires the strict breakpoint")
    func dismissedInspectorUsesStrictBreakpoint() {
        let breakpoint = StudioWorkspaceLayoutPolicy.minimumInspectorDetailWidth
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
        let breakpoint = StudioWorkspaceLayoutPolicy.minimumInspectorDetailWidth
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

    @Test("fixed inspector reservation does not change detail-width authority")
    func normalizedDetailWidthIsPresentationInvariant() {
        let breakpoint = StudioWorkspaceLayoutPolicy.minimumInspectorDetailWidth
        #expect(StudioWorkspaceLayoutPolicy.normalizedDetailWidth(
            renderedWidth: breakpoint,
            inspectorPresented: false
        ) == breakpoint)
        #expect(StudioWorkspaceLayoutPolicy.normalizedDetailWidth(
            renderedWidth: breakpoint - StudioWorkspaceLayoutPolicy.inspectorColumnWidth,
            inspectorPresented: true
        ) == breakpoint)
        #expect(StudioWorkspaceLayoutPolicy.normalizedDetailWidth(
            renderedWidth: breakpoint - 1 - StudioWorkspaceLayoutPolicy.inspectorColumnWidth,
            inspectorPresented: true
        ) == breakpoint - 1)
    }

    @Test("Network wide candidate follows strict and held detail thresholds")
    func networkWideCandidateThresholds() {
        #expect(
            StudioNetworkWorkspaceLayoutPolicy.wideContentMinimumWidth(inspectorFits: false)
                + StudioNetworkWorkspaceLayoutPolicy.horizontalPageInsets
                == StudioWorkspaceLayoutPolicy.minimumInspectorDetailWidth
        )
        #expect(
            StudioNetworkWorkspaceLayoutPolicy.wideContentMinimumWidth(inspectorFits: true)
                + StudioNetworkWorkspaceLayoutPolicy.horizontalPageInsets
                == StudioWorkspaceLayoutPolicy.minimumInspectorDetailWidth
                    - StudioWorkspaceLayoutPolicy.inspectorHysteresisMargin
        )
        #expect(
            StudioNetworkWorkspaceLayoutPolicy.primaryColumnWidth
                + StudioNetworkWorkspaceLayoutPolicy.columnSpacing
                + StudioNetworkWorkspaceLayoutPolicy.railWidth
                == StudioNetworkWorkspaceLayoutPolicy.wideContentMinimumWidth(
                    inspectorFits: true
                )
        )
    }
}
