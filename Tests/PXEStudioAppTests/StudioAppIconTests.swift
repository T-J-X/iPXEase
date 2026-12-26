import Testing
import PXECore
@testable import PXEStudioApp

@Suite("Selectable IPXease app icons", .serialized)
@MainActor
struct StudioAppIconTests {
    @Test("icon changes persist and survive later settings changes", arguments: StudioAppIconVariant.allCases)
    func selectionPersists(variant: StudioAppIconVariant) {
        let initialIcon: StudioAppIconVariant = variant == .aurora ? .midnight : .aurora
        let store = VolatileStudioPreferencesStore(StudioPreferences(
            showMenuBarItem: false,
            appearance: .dark,
            appIcon: initialIcon,
            gemmaAssistancePolicy: .disabled
        ))
        let model = StudioAppModel(
            service: StudioServiceStub(),
            preferencesStore: store,
            interfaceDiscovery: { [] }
        )
        #expect(model.appIconPreference == initialIcon)

        model.appIconPreference = variant
        #expect(store.load().appIcon == variant)
        model.showMenuBarItem = true

        let saved = store.load()
        #expect(saved.appIcon == variant)
        #expect(saved.showMenuBarItem)
        #expect(saved.appearance == .dark)
        #expect(saved.gemmaAssistancePolicy == .disabled)

        let reopened = StudioAppModel(
            service: StudioServiceStub(),
            preferencesStore: store,
            interfaceDiscovery: { [] }
        )
        #expect(reopened.appIconPreference == variant)
    }
}
