import Foundation
import Testing
import PXECore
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
        #expect(loaded.appearance == .system)
        #expect(loaded.gemmaAssistancePolicy == .enabled)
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
            inspectorVisible: false,
            appearance: .dark,
            gemmaAssistancePolicy: .disabled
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

    @Test("legacy inspector preference migrates while retaining the legacy value", arguments: [true, false])
    func legacyMigration(inspectorVisible: Bool) {
        let suiteName = "StudioPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(inspectorVisible, forKey: UserDefaultsStudioPreferencesStore.legacyInspectorKey)
        let store = UserDefaultsStudioPreferencesStore(defaults: defaults)

        let migrated = store.load()

        #expect(migrated.inspectorVisible == inspectorVisible)
        #expect(defaults.bool(forKey: UserDefaultsStudioPreferencesStore.legacyInspectorKey) == inspectorVisible)
        #expect(defaults.bool(forKey: PXEasePreferenceKeys.inspectorPresented) == inspectorVisible)
        #expect(defaults.data(forKey: UserDefaultsStudioPreferencesStore.payloadKey) != nil)
    }

    @Test("all legacy shell keys copy forward and current values win")
    func shellKeyMigration() {
        let suiteName = "StudioPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let legacyPayload = Data("legacy payload".utf8)

        defaults.set(legacyPayload, forKey: PXEaseLegacyIdentity.preferencePayload)
        defaults.set(true, forKey: PXEaseLegacyIdentity.hasCompletedOnboarding)
        defaults.set(5, forKey: PXEaseLegacyIdentity.onboardingStep)
        defaults.set(false, forKey: PXEaseLegacyIdentity.sidebarVisible)
        defaults.set(true, forKey: PXEaseLegacyIdentity.inspectorPresented)
        defaults.set(8, forKey: PXEasePreferenceKeys.onboardingStep)

        PXEaseLegacyIdentity.migrateUserDefaults(defaults)

        #expect(defaults.data(forKey: PXEasePreferenceKeys.payload) == legacyPayload)
        #expect(defaults.bool(forKey: PXEasePreferenceKeys.hasCompletedOnboarding))
        #expect(defaults.integer(forKey: PXEasePreferenceKeys.onboardingStep) == 8)
        #expect(defaults.object(forKey: PXEasePreferenceKeys.sidebarVisible) as? Bool == false)
        #expect(defaults.bool(forKey: PXEasePreferenceKeys.inspectorPresented))
        #expect(defaults.object(forKey: PXEaseLegacyIdentity.preferencePayload) != nil)
    }

    @Test("a valid legacy payload decodes and is persisted under the current key")
    func legacyPayloadDecodes() {
        let suiteName = "StudioPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(
            payload(interface: "en6", port: 8_606, inspectorVisible: true),
            forKey: PXEaseLegacyIdentity.preferencePayload
        )

        let migrated = UserDefaultsStudioPreferencesStore(defaults: defaults).load()

        #expect(migrated.preferredInterfaceName == "en6")
        #expect(migrated.httpPort == 8_606)
        #expect(migrated.inspectorVisible)
        #expect(migrated.appearance == .system)
        #expect(migrated.gemmaAssistancePolicy == .enabled)
        #expect(defaults.data(forKey: PXEasePreferenceKeys.payload) != nil)
    }

    @Test("the current payload takes precedence over a different valid legacy payload")
    func currentPayloadWins() {
        let suiteName = "StudioPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(
            payload(interface: "en1", port: 8_101, inspectorVisible: false),
            forKey: PXEaseLegacyIdentity.preferencePayload
        )
        defaults.set(
            payload(interface: "en9", port: 8_909, inspectorVisible: true),
            forKey: PXEasePreferenceKeys.payload
        )

        let loaded = UserDefaultsStudioPreferencesStore(defaults: defaults).load()

        #expect(loaded.preferredInterfaceName == "en9")
        #expect(loaded.httpPort == 8_909)
        #expect(loaded.inspectorVisible)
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
        #expect(migrated.appearance == .system)
        #expect(migrated.gemmaAssistancePolicy == .enabled)
    }

    @Test("version two migrates appearance and preserves the prior enabled behavior")
    func versionTwoMigration() {
        let suiteName = "StudioPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(
            Data(
                """
                {"schemaVersion":2,"showMenuBarItem":true,"preferredInterfaceName":"en4","httpPort":8080,"inspectorVisible":false,"appearance":"light"}
                """.utf8
            ),
            forKey: UserDefaultsStudioPreferencesStore.payloadKey
        )

        let migrated = UserDefaultsStudioPreferencesStore(defaults: defaults).load()

        #expect(migrated.appearance == .light)
        #expect(migrated.gemmaAssistancePolicy == .enabled)
        #expect(migrated.schemaVersion == StudioPreferences.currentSchemaVersion)
    }

    @Test("version three persists an explicit off preference")
    func versionThreeGemmaPolicyRoundTrip() {
        let suiteName = "StudioPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = UserDefaultsStudioPreferencesStore(defaults: defaults)

        store.save(StudioPreferences(gemmaAssistancePolicy: .disabled))

        #expect(store.load().gemmaAssistancePolicy == .disabled)
    }

    private func payload(interface: String, port: Int, inspectorVisible: Bool) -> Data {
        Data(
            """
            {"schemaVersion":1,"showMenuBarItem":true,"preferredInterfaceName":"\(interface)","httpPort":\(port),"inspectorVisible":\(inspectorVisible)}
            """.utf8
        )
    }
}
