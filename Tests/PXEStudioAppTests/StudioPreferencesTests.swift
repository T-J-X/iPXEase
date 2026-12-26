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
        #expect(loaded.appIcon == .defaultVariant)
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
            appIcon: .midnight,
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

    @Test("current preferences persist an explicit off preference")
    func gemmaPolicyRoundTrip() {
        let suiteName = "StudioPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = UserDefaultsStudioPreferencesStore(defaults: defaults)

        store.save(StudioPreferences(gemmaAssistancePolicy: .disabled))

        #expect(store.load().gemmaAssistancePolicy == .disabled)
    }

    @Test("schema three without an icon preserves existing choices and payload bytes")
    func versionThreeMigration() {
        let suiteName = "StudioPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(
            Data(
                """
                {"schemaVersion":3,"showMenuBarItem":false,"preferredInterfaceName":"en8","httpPort":8808,"inspectorVisible":true,"appearance":"dark","gemmaAssistancePolicy":"disabled"}
                """.utf8
            ),
            forKey: UserDefaultsStudioPreferencesStore.payloadKey
        )
        let originalPayload = defaults.data(forKey: UserDefaultsStudioPreferencesStore.payloadKey)
        let store = UserDefaultsStudioPreferencesStore(defaults: defaults)

        let migrated = store.load()

        #expect(migrated == StudioPreferences(
            showMenuBarItem: false,
            preferredInterfaceName: "en8",
            httpPort: 8_808,
            inspectorVisible: true,
            appearance: .dark,
            gemmaAssistancePolicy: .disabled
        ))
        #expect(migrated.schemaVersion == StudioPreferences.currentSchemaVersion)
        #expect(migrated.appIcon == .defaultVariant)
        #expect(store.load() == migrated)
        #expect(defaults.data(forKey: UserDefaultsStudioPreferencesStore.payloadKey) == originalPayload)
    }

    @Test("schema-three icon extensions retain the exact Build117 payload contract", arguments: StudioAppIconVariant.allCases)
    func iconRoundTrip(variant: StudioAppIconVariant) throws {
        let suiteName = "StudioPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = UserDefaultsStudioPreferencesStore(defaults: defaults)
        let expected = StudioPreferences(
            showMenuBarItem: false,
            preferredInterfaceName: "en8",
            httpPort: 8_808,
            inspectorVisible: true,
            appearance: .dark,
            appIcon: variant,
            gemmaAssistancePolicy: .disabled
        )

        store.save(expected)

        let payload = try #require(defaults.data(forKey: UserDefaultsStudioPreferencesStore.payloadKey))
        let previousReader = try JSONDecoder().decode(Build117StudioPreferences.self, from: payload)
        #expect(previousReader == Build117StudioPreferences(
            showMenuBarItem: false,
            preferredInterfaceName: "en8",
            httpPort: 8_808,
            inspectorVisible: true,
            appearance: .dark,
            gemmaAssistancePolicy: .disabled
        ))
        #expect(previousReader.schemaVersion == 3)
        #expect(previousReader.validated == previousReader)
        #expect(UserDefaultsStudioPreferencesStore(defaults: defaults).load() == expected)
    }

    @Test("schema-four development preferences rewrite to backward-readable schema three", arguments: StudioAppIconVariant.allCases)
    func versionFourMigration(variant: StudioAppIconVariant) throws {
        let suiteName = "StudioPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(
            Data(
                """
                {"schemaVersion":4,"showMenuBarItem":false,"preferredInterfaceName":"en8","httpPort":8808,"inspectorVisible":true,"appearance":"dark","appIcon":"\(variant.rawValue)","gemmaAssistancePolicy":"disabled"}
                """.utf8
            ),
            forKey: UserDefaultsStudioPreferencesStore.payloadKey
        )
        let store = UserDefaultsStudioPreferencesStore(defaults: defaults)

        let migrated = store.load()

        #expect(migrated == StudioPreferences(
            showMenuBarItem: false,
            preferredInterfaceName: "en8",
            httpPort: 8_808,
            inspectorVisible: true,
            appearance: .dark,
            appIcon: variant,
            gemmaAssistancePolicy: .disabled
        ))
        let payload = try #require(defaults.data(forKey: UserDefaultsStudioPreferencesStore.payloadKey))
        let previousReader = try JSONDecoder().decode(Build117StudioPreferences.self, from: payload)
        #expect(previousReader.schemaVersion == 3)
        #expect(previousReader.validated == previousReader)
        #expect(previousReader.gemmaAssistancePolicy == .disabled)
        #expect(store.load() == migrated)
    }

    @Test("an unknown icon falls back without resetting unrelated preferences", arguments: [3, 4])
    func unknownIconFallback(schemaVersion: Int) {
        let suiteName = "StudioPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(
            Data(
                """
                {"schemaVersion":\(schemaVersion),"showMenuBarItem":false,"preferredInterfaceName":"en8","httpPort":8808,"inspectorVisible":true,"appearance":"dark","appIcon":"futureVariant","gemmaAssistancePolicy":"disabled"}
                """.utf8
            ),
            forKey: UserDefaultsStudioPreferencesStore.payloadKey
        )

        let loaded = UserDefaultsStudioPreferencesStore(defaults: defaults).load()

        #expect(loaded == StudioPreferences(
            showMenuBarItem: false,
            preferredInterfaceName: "en8",
            httpPort: 8_808,
            inspectorVisible: true,
            appearance: .dark,
            gemmaAssistancePolicy: .disabled
        ))
    }

    private func payload(interface: String, port: Int, inspectorVisible: Bool) -> Data {
        Data(
            """
            {"schemaVersion":1,"showMenuBarItem":true,"preferredInterfaceName":"\(interface)","httpPort":\(port),"inspectorVisible":\(inspectorVisible)}
            """.utf8
        )
    }
}

// Frozen Build117 payload, enums and validation from 76e52ec4fdc5a9aaaa3bd7cd1213dc3287ffa72f.
// Only type names and access levels change; the current decoder is not reused.
private enum Build117StudioAppearancePreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

private enum Build117GemmaAssistancePolicy: String, Codable, CaseIterable, Hashable, Sendable {
    case enabled
    case disabled
}

private struct Build117StudioPreferences: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 3
    static let defaultHTTPPort = 8_080

    var schemaVersion: Int
    var showMenuBarItem: Bool
    var preferredInterfaceName: String?
    var httpPort: Int
    var inspectorVisible: Bool
    var appearance: Build117StudioAppearancePreference
    var gemmaAssistancePolicy: Build117GemmaAssistancePolicy

    init(
        schemaVersion: Int = currentSchemaVersion,
        showMenuBarItem: Bool = true,
        preferredInterfaceName: String? = nil,
        httpPort: Int = defaultHTTPPort,
        inspectorVisible: Bool = false,
        appearance: Build117StudioAppearancePreference = .system,
        gemmaAssistancePolicy: Build117GemmaAssistancePolicy = .enabled
    ) {
        self.schemaVersion = schemaVersion
        self.showMenuBarItem = showMenuBarItem
        self.preferredInterfaceName = preferredInterfaceName
        self.httpPort = httpPort
        self.inspectorVisible = inspectorVisible
        self.appearance = appearance
        self.gemmaAssistancePolicy = gemmaAssistancePolicy
    }

    var validated: Build117StudioPreferences {
        guard schemaVersion == Self.currentSchemaVersion else { return Build117StudioPreferences() }
        var result = self
        result.preferredInterfaceName = preferredInterfaceName?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty
        if !(1_024...65_535).contains(httpPort) {
            result.httpPort = Self.defaultHTTPPort
        }
        return result
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
