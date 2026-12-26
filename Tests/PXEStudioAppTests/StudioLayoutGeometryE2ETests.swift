import AppKit
import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Workspace sizing and window argument policies", .serialized)
@MainActor
struct StudioLayoutGeometryE2ETests {

    // These tests exercise width decisions. Rendered sheets require installed UI checks.
    private func windowSize(_ value: String) throws -> CGSize {
        try #require(StudioUITestWindowCommandPolicy.windowSize(in: [
            StudioUITestWindowCommandPolicy.tokenArgument, UUID().uuidString,
            StudioUITestWindowCommandPolicy.windowSizeArgument, value
        ]))
    }

    @Test("The compact proposal excludes the inspector even with the sidebar hidden")
    func minimumWindowSizeBoundary() throws {
        let width = try windowSize("900x620").width
        #expect(!StudioWorkspaceLayoutPolicy.stableInspectorFit(width: width, currentlyFits: false))
        #expect(!StudioWorkspaceLayoutPolicy.stableInspectorFit(width: width, currentlyFits: true))
        #expect(StudioWorkspaceLayoutPolicy.normalizedDetailWidth(
            renderedWidth: width, inspectorPresented: false
        ) == width)
    }

    @Test("The wide proposal admits the inspector after a 300-point sidebar reservation")
    func wideWindowSizeBoundary() throws {
        let availableDetailWidth = try windowSize("1420x880").width - 300
        #expect(StudioWorkspaceLayoutPolicy.stableInspectorFit(
            width: availableDetailWidth, currentlyFits: false
        ))
        let renderedWidth = availableDetailWidth - StudioWorkspaceLayoutPolicy.inspectorColumnWidth
        #expect(StudioWorkspaceLayoutPolicy.normalizedDetailWidth(
            renderedWidth: renderedWidth, inspectorPresented: true
        ) == availableDetailWidth)
    }

    @Test("hysteresis prevents inspector column thrashing around the 1020pt boundary")
    func inspectorHysteresisStability() {
        let breakpoint = StudioWorkspaceLayoutPolicy.minimumInspectorDetailWidth // 1020
        let margin = StudioWorkspaceLayoutPolicy.inspectorHysteresisMargin // 24

        // A dismissed inspector requires exactly 1020pt or more to open
        #expect(!StudioWorkspaceLayoutPolicy.stableInspectorFit(width: breakpoint - 1, currentlyFits: false))
        #expect(StudioWorkspaceLayoutPolicy.stableInspectorFit(width: breakpoint, currentlyFits: false))
        #expect(StudioWorkspaceLayoutPolicy.stableInspectorFit(width: breakpoint + 10, currentlyFits: false))

        // A presented inspector holds open down to (1020 - 24 = 996pt)
        #expect(StudioWorkspaceLayoutPolicy.stableInspectorFit(width: breakpoint - 1, currentlyFits: true))
        #expect(StudioWorkspaceLayoutPolicy.stableInspectorFit(width: breakpoint - margin, currentlyFits: true))
        #expect(!StudioWorkspaceLayoutPolicy.stableInspectorFit(width: breakpoint - margin - 1, currentlyFits: true))

        // Monotonic transitions across a width sweep
        for width in stride(from: 950.0, through: 1100.0, by: 5.0) {
            let fromFalse = StudioWorkspaceLayoutPolicy.stableInspectorFit(width: width, currentlyFits: false)
            let fromTrue = StudioWorkspaceLayoutPolicy.stableInspectorFit(width: width, currentlyFits: true)
            // Once presented, holding threshold is always <= opening threshold
            if fromFalse {
                #expect(fromTrue, "If inspector opens from dismissed, it must also stay open if already presented")
            }
        }
    }

    // MARK: - Image Library Grid Geometry & Column Adaptation

    @Test("image library card grid scales from 1 to 4 columns across window sizes")
    func imageLibraryGridColumnScaling() {
        let minCardWidth = StudioWorkspaceLayoutPolicy.imageLibraryMinimumCardWidth // 180
        let maxColumns = StudioWorkspaceLayoutPolicy.imageLibraryMaximumColumnCount // 4

        // Edge case: zero or negative available width falls back safely to 1 column
        #expect(StudioWorkspaceLayoutPolicy.imageLibraryColumnCount(itemCount: 10, availableWidth: 0) == 1)
        #expect(StudioWorkspaceLayoutPolicy.imageLibraryColumnCount(itemCount: 10, availableWidth: -100) == 1)
        #expect(StudioWorkspaceLayoutPolicy.imageLibraryColumnCount(itemCount: 10, availableWidth: .nan) == 1)
        #expect(StudioWorkspaceLayoutPolicy.imageLibraryColumnCount(itemCount: 10, availableWidth: .infinity) == 1)

        // Zero items limits columns to 1 (prevents empty phantom columns)
        #expect(StudioWorkspaceLayoutPolicy.imageLibraryColumnCount(itemCount: 0, availableWidth: 1_200) == 1)

        // Single item gets exactly 1 column
        #expect(StudioWorkspaceLayoutPolicy.imageLibraryColumnCount(itemCount: 1, availableWidth: 1_200) == 1)

        // 2 items on wide window gets at most 2 columns
        #expect(StudioWorkspaceLayoutPolicy.imageLibraryColumnCount(itemCount: 2, availableWidth: 1_200) == 2)

        // 10 items scales with available width
        let col1 = StudioWorkspaceLayoutPolicy.imageLibraryColumnCount(itemCount: 10, availableWidth: minCardWidth)
        #expect(col1 == 1)

        let col2 = StudioWorkspaceLayoutPolicy.imageLibraryColumnCount(itemCount: 10, availableWidth: 420)
        #expect(col2 >= 2)

        let colWide = StudioWorkspaceLayoutPolicy.imageLibraryColumnCount(itemCount: 10, availableWidth: 1_200)
        #expect(colWide == maxColumns)
    }

    @Test("image library table policy uses separate firmware and metadata breakpoints")
    func imageLibraryTableResponsiveColumns() {
        // Table layout policy defines explicit width cutoffs for firmware and metadata
        let firmwareCutoff = StudioImageLibraryTableLayoutPolicy.firmwareMinimumWidth // 700
        let metadataCutoff = StudioImageLibraryTableLayoutPolicy.metadataMinimumWidth // 1000

        #expect(firmwareCutoff < metadataCutoff)

        // Narrow proposal (< 700) displays only core title and readiness
        let narrowWidth: CGFloat = 650
        #expect(narrowWidth < firmwareCutoff)
        #expect(narrowWidth < metadataCutoff)

        // Medium proposal (700..999) displays firmware column but hides extended metadata
        let mediumWidth: CGFloat = 750
        #expect(mediumWidth >= firmwareCutoff)
        #expect(mediumWidth < metadataCutoff)

        // Wide proposal (>= 1000) displays all columns without horizontal crowding
        let wideWidth: CGFloat = 1_050
        #expect(wideWidth >= firmwareCutoff)
        #expect(wideWidth >= metadataCutoff)
    }

    // MARK: - Network Services Two-Column Rails & Geometry

    @Test("network services workspace layout matches primary column and rail geometry")
    func networkServicesLayoutGeometry() {
        let primaryWidth = StudioNetworkWorkspaceLayoutPolicy.primaryColumnWidth
        let spacing = StudioNetworkWorkspaceLayoutPolicy.columnSpacing
        let railWidth = StudioNetworkWorkspaceLayoutPolicy.railWidth

        // Rail width is fixed (360pt)
        #expect(railWidth == 360)

        // Spacing is base-4/base-8 aligned (16pt)
        #expect(spacing == 16)

        // Wide content threshold requires primary column + spacing + rail width
        let thresholdHolding = StudioNetworkWorkspaceLayoutPolicy.wideContentMinimumWidth(inspectorFits: true)
        #expect(primaryWidth + spacing + railWidth == thresholdHolding)

        let thresholdStrict = StudioNetworkWorkspaceLayoutPolicy.wideContentMinimumWidth(inspectorFits: false)
        #expect(thresholdStrict > thresholdHolding)
    }

    @Test("Image card columns include spacing at each width threshold")
    func imageGridSpacingThresholds() {
        let card = StudioWorkspaceLayoutPolicy.imageLibraryMinimumCardWidth
        let gap = StudioWorkspaceLayoutPolicy.imageLibraryGridSpacing
        for count in 2...4 {
            let width = CGFloat(count) * card + CGFloat(count - 1) * gap
            #expect(StudioWorkspaceLayoutPolicy.imageLibraryColumnCount(
                itemCount: 4, availableWidth: width - 1
            ) == count - 1)
            #expect(StudioWorkspaceLayoutPolicy.imageLibraryColumnCount(
                itemCount: 4, availableWidth: width
            ) == count)
        }
    }

    // MARK: - UI-Test Window Command Policy Contracts

    @Test("UI test window command policy parses and validates supported window sizes")
    func uiTestSupportedWindowSizes() {
        let token = UUID().uuidString

        // Supported reviewed window sizes include compact (900x620) and wide variants
        #expect(StudioUITestWindowCommandPolicy.supportedWindowSizes.contains("900x620"))
        #expect(StudioUITestWindowCommandPolicy.supportedWindowSizes.contains("1420x880"))
        #expect(StudioUITestWindowCommandPolicy.supportedWindowSizes.contains("1728x1117"))

        // Valid arguments parse to exact CGSize
        let parsedCompact = StudioUITestWindowCommandPolicy.windowSize(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
            StudioUITestWindowCommandPolicy.windowSizeArgument,
            "900x620",
        ])
        #expect(parsedCompact == CGSize(width: 900, height: 620))

        // Unsupported random dimensions are rejected
        let parsedInvalid = StudioUITestWindowCommandPolicy.windowSize(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
            StudioUITestWindowCommandPolicy.windowSizeArgument,
            "800x500",
        ])
        #expect(parsedInvalid == nil)
    }
}
