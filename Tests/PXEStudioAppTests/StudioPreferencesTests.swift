import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Versioned Studio preferences", .serialized)
@MainActor
struct StudioPreferencesTests {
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

        let unsupported = StudioPreferences(schemaVersion: 99, httpPort: 1)
        store.save(unsupported)
        #expect(store.load() == StudioPreferences())
    }

    @Test("legacy inspector preference migrates once")
    func legacyMigration() {
        let suiteName = "StudioPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(false, forKey: UserDefaultsStudioPreferencesStore.legacyInspectorKey)
        let store = UserDefaultsStudioPreferencesStore(defaults: defaults)

        let migrated = store.load()

        #expect(!migrated.inspectorVisible)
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
                {"schemaVersion":1,"showMenuBarItem":false,"preferredInterfaceName":"en9","httpPort":9090,"inspectorVisible":false}
                """.utf8
            ),
            forKey: UserDefaultsStudioPreferencesStore.payloadKey
        )

        let migrated = UserDefaultsStudioPreferencesStore(defaults: defaults).load()

        #expect(migrated.showMenuBarItem == false)
        #expect(migrated.preferredInterfaceName == "en9")
        #expect(migrated.httpPort == 9_090)
        #expect(migrated.inspectorVisible == false)
    }
}
