import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Inspector presentation", .serialized)
@MainActor
struct InspectorPresentationTests {
    @Test("layout policy has explicit sidebar-aware boundaries")
    func layoutPolicyBoundaries() {
        #expect(!StudioWorkspaceLayoutPolicy.inspectorFits(width: 1_019, sidebarVisible: true))
        #expect(StudioWorkspaceLayoutPolicy.inspectorFits(width: 1_020, sidebarVisible: true))
        #expect(!StudioWorkspaceLayoutPolicy.inspectorFits(width: 1_019, sidebarVisible: false))
        #expect(StudioWorkspaceLayoutPolicy.inspectorFits(width: 1_020, sidebarVisible: false))
        #expect(!StudioWorkspaceLayoutPolicy.inspectorFits(width: 900, sidebarVisible: true))
        #expect(!StudioWorkspaceLayoutPolicy.inspectorFits(width: 900, sidebarVisible: false))
    }

    @Test("compact workspaces reserve a dedicated toolbar dock band")
    func compactWorkspaceDockReservation() {
        #expect(StudioWorkspaceLayoutPolicy.reservesTopDockBand(width: 0, sidebarVisible: true))
        #expect(StudioWorkspaceLayoutPolicy.reservesTopDockBand(width: 900, sidebarVisible: true))
        #expect(StudioWorkspaceLayoutPolicy.reservesTopDockBand(width: 900, sidebarVisible: false))
        #expect(StudioWorkspaceLayoutPolicy.reservesTopDockBand(width: 1_019, sidebarVisible: true))
        #expect(!StudioWorkspaceLayoutPolicy.reservesTopDockBand(width: 1_020, sidebarVisible: true))
        #expect(StudioWorkspaceLayoutPolicy.reservesTopDockBand(width: 1_019, sidebarVisible: false))
        #expect(!StudioWorkspaceLayoutPolicy.reservesTopDockBand(width: 1_020, sidebarVisible: false))
        #expect(!StudioWorkspaceLayoutPolicy.reservesTopDockBand(width: 1_420, sidebarVisible: true))
        #expect(StudioWorkspaceLayoutPolicy.compactDockTopReservation >= 56)
    }

    @Test("wide page controls reserve a trailing toolbar dock band")
    func widePageControlReservation() {
        #expect(StudioWorkspaceLayoutPolicy.pageControlTrailingReservation(inspectorFits: false) == 0)
        #expect(
            StudioWorkspaceLayoutPolicy.pageControlTrailingReservation(inspectorFits: true)
                == StudioWorkspaceLayoutPolicy.toolbarDockTrailingReservation
        )
        #expect(StudioWorkspaceLayoutPolicy.toolbarDockTrailingReservation >= 360)
        #expect(StudioWorkspaceLayoutPolicy.toolbarDockTrailingReservation < 520)
    }

    @Test("toolbar dock reserves one inline row for every action")
    func toolbarDockInlineWidth() {
        let iconOnlyDock = StudioWorkspaceLayoutPolicy.toolbarDockMinimumWidth(
            includingRunChecks: false
        )
        let networkDock = StudioWorkspaceLayoutPolicy.toolbarDockMinimumWidth(
            includingRunChecks: true
        )

        #expect(networkDock > iconOnlyDock)
        #expect(
            StudioWorkspaceLayoutPolicy.toolbarDockTrailingReservation
                >= networkDock + StudioWorkspaceLayoutPolicy.toolbarDockTrailingMargin
        )
        #expect(StudioWorkspaceLayoutPolicy.toolbarDockTrailingReservation < 520)
    }

    @Test("fractional geometry noise is ignored without losing inspector boundary changes")
    func geometryUpdatePolicyPreservesBoundaries() {
        #expect(!StudioWorkspaceLayoutPolicy.shouldRecordGeometryUpdate(
            from: 1_200.1,
            to: 1_200.4,
            sidebarVisible: true
        ))
        #expect(StudioWorkspaceLayoutPolicy.shouldRecordGeometryUpdate(
            from: 1_019.8,
            to: 1_020.1,
            sidebarVisible: true
        ))
        #expect(StudioWorkspaceLayoutPolicy.shouldRecordGeometryUpdate(
            from: 1_020.1,
            to: 1_019.8,
            sidebarVisible: false
        ))
        #expect(StudioWorkspaceLayoutPolicy.shouldRecordGeometryUpdate(
            from: 1_019.8,
            to: 1_020.1,
            sidebarVisible: true
        ))
        #expect(StudioWorkspaceLayoutPolicy.shouldRecordGeometryUpdate(
            from: 1_019.8,
            to: 1_020.1,
            sidebarVisible: false
        ))
    }

    @Test("image library keeps its wide row topology stable")
    func imageLibraryColumnPolicy() {
        #expect(StudioWorkspaceLayoutPolicy.imageLibraryColumnCount(inspectorFits: true) == 4)
        #expect(StudioWorkspaceLayoutPolicy.imageLibraryColumnCount(inspectorFits: false) == 3)
    }

    @Test("temporary workspace constraints preserve the user's inspector preference")
    func effectiveVisibilityPreservesPreference() {
        let store = InspectorPreferencesStore(
            preferences: StudioPreferences(inspectorVisible: true)
        )
        let model = StudioAppModel(
            service: StudioServiceStub(),
            preferencesStore: store
        )

        #expect(!model.isInspectorVisibleInWorkspace)
        #expect(model.isInspectorPresented)

        model.inspectorFitsCurrentWindow = false
        #expect(!model.isInspectorVisibleInWorkspace)
        #expect(model.isInspectorPresented)

        model.inspectorFitsCurrentWindow = true
        #expect(model.isInspectorVisibleInWorkspace)

        model.destination = .devices
        #expect(!model.isInspectorVisibleInWorkspace)
        #expect(model.isInspectorPresented)

        model.destination = .overview
        #expect(model.isInspectorVisibleInWorkspace)

        model.isInspectorPresented = false
        #expect(!model.isInspectorVisibleInWorkspace)
        #expect(store.preferences.inspectorVisible == false)
    }

    @Test("selection-oriented inspectors only reserve space for meaningful content")
    func contentAvailabilityFollowsSelection() {
        let store = InspectorPreferencesStore(
            preferences: StudioPreferences(inspectorVisible: true)
        )
        let model = StudioAppModel(
            service: StudioServiceStub(),
            preferencesStore: store
        )
        model.inspectorFitsCurrentWindow = true

        for destination in [
            StudioDestination.overview,
            .downloads,
            .activity,
            .diagnostics,
        ] {
            model.destination = destination
            #expect(model.canPresentInspector)
        }

        model.destination = .network
        #expect(!model.canPresentInspector)
        #expect(model.canPresentRightPanel)
        #expect(model.isRightPanelVisibleInWorkspace)
        model.toggleRightPanel()
        #expect(!model.isRightPanelVisibleInWorkspace)
        model.toggleRightPanel()
        #expect(model.isRightPanelVisibleInWorkspace)

        model.destination = .images
        #expect(!model.canPresentInspector)
        let firstImage = inspectorTestImage(id: UUID(), name: "Ubuntu")
        let secondImage = inspectorTestImage(id: UUID(), name: "Debian")
        model.snapshot.images = [firstImage, secondImage]
        model.selectedImageIDs = [firstImage.id]
        #expect(model.canPresentInspector)
        model.selectedImageIDs = [firstImage.id, secondImage.id]
        #expect(model.canPresentInspector)
        model.selectedImageIDs = []
        #expect(!model.canPresentInspector)

        model.destination = .profiles
        #expect(!model.canPresentInspector)
        let profile = inspectorTestProfile(id: UUID())
        model.snapshot.profiles = [profile]
        model.selectedProfileID = profile.id
        #expect(model.canPresentInspector)
        model.selectedProfileID = nil
        #expect(!model.canPresentInspector)

        model.destination = .devices
        #expect(!model.canPresentInspector)
        let session = inspectorTestSession(id: UUID())
        model.snapshot.sessions = [session]
        #expect(!model.canPresentInspector)
        model.selectedSessionID = session.id
        #expect(model.canPresentInspector)
    }
}

@MainActor
private final class InspectorPreferencesStore: StudioPreferencesStoring {
    var preferences: StudioPreferences

    init(preferences: StudioPreferences) {
        self.preferences = preferences
    }

    func load() -> StudioPreferences { preferences }
    func save(_ preferences: StudioPreferences) { self.preferences = preferences }
}

private func inspectorTestImage(id: UUID, name: String) -> StudioBootImage {
    StudioBootImage(
        id: id,
        name: name,
        release: "26.04",
        family: .ubuntu,
        architecture: "x86_64",
        sizeBytes: 1_024,
        readiness: .ready,
        secureBoot: false,
        checksum: String(repeating: "a", count: 64),
        importedAt: Date(timeIntervalSince1970: 1_700_000_000)
    )
}

private func inspectorTestProfile(id: UUID) -> StudioBootProfile {
    StudioBootProfile(
        id: id,
        name: "Ubuntu",
        subtitle: "Manual installer",
        imageID: nil,
        isEnabled: true,
        isDefault: true,
        timeoutSeconds: 8,
        firmware: "UEFI"
    )
}

private func inspectorTestSession(id: UUID) -> StudioClientSession {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    return StudioClientSession(
        id: id,
        deviceName: "Test laptop",
        manufacturer: "Test",
        macAddress: "00:11:22:33:44:55",
        ipAddress: "192.0.2.10",
        firmware: "UEFI",
        architecture: "x86_64",
        imageName: "Ubuntu",
        stage: .menu,
        progress: 0,
        startedAt: now,
        lastSeen: now
    )
}
