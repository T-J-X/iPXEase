import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Versioned Studio preferences", .serialized)
@MainActor
struct StudioPreferencesTests {
    @Test("a fresh store keeps the inspector closed by default")
    func freshStoreDefaults() {
        let suiteName = "StudioPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = UserDefaultsStudioPreferencesStore(defaults: defaults)

        let loaded = store.load()

        #expect(!loaded.inspectorVisible)
        #expect(defaults.data(forKey: UserDefaultsStudioPreferencesStore.payloadKey) != nil)
    }

    @Test("preferences round trip through one typed payload")
    func roundTrip() {
        let suiteName = "StudioPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = UserDefaultsStudioPreferencesStore(defaults: defaults)
        let expected = StudioPreferences(
            showMenuBarItem: false,
            preferredInterfaceName: "en7",
            httpPort: 9_090,
            inspectorVisible: false
        )

        store.save(expected)

        #expect(store.load() == expected)
    }

    @Test("corrupt or unsupported payloads return safe defaults")
    func corruptPayload() throws {
        let suiteName = "StudioPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(Data("not json".utf8), forKey: UserDefaultsStudioPreferencesStore.payloadKey)
        let store = UserDefaultsStudioPreferencesStore(defaults: defaults)

        #expect(store.load() == StudioPreferences())

        defaults.set(
            Data(#"{"schemaVersion":99}"#.utf8),
            forKey: UserDefaultsStudioPreferencesStore.payloadKey
        )
        #expect(store.load() == StudioPreferences())
    }

    @Test("legacy inspector preference migrates once", arguments: [true, false])
    func legacyMigration(inspectorVisible: Bool) {
        let suiteName = "StudioPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(inspectorVisible, forKey: UserDefaultsStudioPreferencesStore.legacyInspectorKey)
        let store = UserDefaultsStudioPreferencesStore(defaults: defaults)

        let migrated = store.load()

        #expect(migrated.inspectorVisible == inspectorVisible)
        #expect(defaults.object(forKey: UserDefaultsStudioPreferencesStore.legacyInspectorKey) == nil)
        #expect(defaults.data(forKey: UserDefaultsStudioPreferencesStore.payloadKey) != nil)
    }

    @Test("validation trims interfaces and resets unsafe ports")
    func supportedValues() {
        let preferences = StudioPreferences(
            preferredInterfaceName: "  en5  ",
            httpPort: 80
        ).validated

        #expect(preferences.preferredInterfaceName == "en5")
        #expect(preferences.httpPort == StudioPreferences.defaultHTTPPort)
    }

    @Test("version one decodes through its frozen migration DTO")
    func versionOneMigration() {
        let suiteName = "StudioPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(
            Data(
                """
                {"schemaVersion":1,"showMenuBarItem":false,"preferredInterfaceName":"en9","httpPort":9090,"inspectorVisible":true}
                """.utf8
            ),
            forKey: UserDefaultsStudioPreferencesStore.payloadKey
        )

        let migrated = UserDefaultsStudioPreferencesStore(defaults: defaults).load()

        #expect(migrated.showMenuBarItem == false)
        #expect(migrated.preferredInterfaceName == "en9")
        #expect(migrated.httpPort == 9_090)
        #expect(migrated.inspectorVisible)
    }
}
