import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Inspector presentation", .serialized)
@MainActor
struct InspectorPresentationTests {
    @Test("layout policy has explicit sidebar-aware boundaries")
    func layoutPolicyBoundaries() {
        #expect(!StudioWorkspaceLayoutPolicy.inspectorFits(width: 1_119, sidebarVisible: true))
        #expect(StudioWorkspaceLayoutPolicy.inspectorFits(width: 1_120, sidebarVisible: true))
        #expect(!StudioWorkspaceLayoutPolicy.inspectorFits(width: 859, sidebarVisible: false))
        #expect(StudioWorkspaceLayoutPolicy.inspectorFits(width: 860, sidebarVisible: false))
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
