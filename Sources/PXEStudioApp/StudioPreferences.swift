import Foundation
import PXECore

enum StudioAppearancePreference: String, Codable, CaseIterable, Identifiable, Sendable {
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

enum PXEasePreferenceKeys {
    static let payload = "PXEase.preferences"
    static let hasCompletedOnboarding = "PXEase.hasCompletedOnboarding"
    static let onboardingStep = "PXEase.onboardingStep"
    static let sidebarVisible = "PXEase.sidebarVisible"
    static let inspectorPresented = "PXEase.isInspectorPresented"
}

enum PXEaseLegacyIdentity {
    static let preferencePayload = "PXEStudio.preferences"
    static let hasCompletedOnboarding = "PXEStudio.hasCompletedOnboarding"
    static let onboardingStep = "PXEStudio.onboardingStep"
    static let sidebarVisible = "PXEStudio.sidebarVisible"
    static let inspectorPresented = "PXEStudio.isInspectorPresented"

    static func migrateUserDefaults(_ defaults: UserDefaults = .standard) {
        let pairs = [
            (preferencePayload, PXEasePreferenceKeys.payload),
            (hasCompletedOnboarding, PXEasePreferenceKeys.hasCompletedOnboarding),
            (onboardingStep, PXEasePreferenceKeys.onboardingStep),
            (sidebarVisible, PXEasePreferenceKeys.sidebarVisible),
            (inspectorPresented, PXEasePreferenceKeys.inspectorPresented),
        ]

        for (legacyKey, currentKey) in pairs {
            guard defaults.object(forKey: currentKey) == nil,
                  let legacyValue = defaults.object(forKey: legacyKey) else {
                continue
            }
            defaults.set(legacyValue, forKey: currentKey)
        }
    }
}

struct StudioPreferences: Codable, Equatable, Sendable {
    // The icon is an additive wire field. Keep shared preferences readable by
    // Build117's schema-three reader; schema four remains an explicit migration.
    static let currentSchemaVersion = 3
    static let defaultHTTPPort = 8_080

    var schemaVersion: Int
    var showMenuBarItem: Bool
    var preferredInterfaceName: String?
    var httpPort: Int
    var inspectorVisible: Bool
    var appearance: StudioAppearancePreference
    var appIcon: StudioAppIconVariant
    var gemmaAssistancePolicy: GemmaAssistancePolicy

    init(
        schemaVersion: Int = currentSchemaVersion,
        showMenuBarItem: Bool = true,
        preferredInterfaceName: String? = nil,
        httpPort: Int = defaultHTTPPort,
        inspectorVisible: Bool = false,
        appearance: StudioAppearancePreference = .system,
        appIcon: StudioAppIconVariant = .defaultVariant,
        gemmaAssistancePolicy: GemmaAssistancePolicy = .enabled
    ) {
        self.schemaVersion = schemaVersion
        self.showMenuBarItem = showMenuBarItem
        self.preferredInterfaceName = preferredInterfaceName
        self.httpPort = httpPort
        self.inspectorVisible = inspectorVisible
        self.appearance = appearance
        self.appIcon = appIcon
        self.gemmaAssistancePolicy = gemmaAssistancePolicy
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, showMenuBarItem, preferredInterfaceName, httpPort
        case inspectorVisible, appearance, appIcon, gemmaAssistancePolicy
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try values.decode(Int.self, forKey: .schemaVersion)
        showMenuBarItem = try values.decode(Bool.self, forKey: .showMenuBarItem)
        preferredInterfaceName = try values.decodeIfPresent(String.self, forKey: .preferredInterfaceName)
        httpPort = try values.decode(Int.self, forKey: .httpPort)
        inspectorVisible = try values.decode(Bool.self, forKey: .inspectorVisible)
        appearance = try values.decode(StudioAppearancePreference.self, forKey: .appearance)
        appIcon = try values.decodeIfPresent(StudioAppIconVariant.self, forKey: .appIcon) ?? .defaultVariant
        gemmaAssistancePolicy = try values.decode(GemmaAssistancePolicy.self, forKey: .gemmaAssistancePolicy)
    }

    var validated: StudioPreferences {
        guard schemaVersion == Self.currentSchemaVersion else { return StudioPreferences() }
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

@MainActor
protocol StudioPreferencesStoring: AnyObject {
    func load() -> StudioPreferences
    func save(_ preferences: StudioPreferences)
}

@MainActor
final class VolatileStudioPreferencesStore: StudioPreferencesStoring {
    private var preferences: StudioPreferences

    init(_ preferences: StudioPreferences) {
        self.preferences = preferences.validated
    }

    func load() -> StudioPreferences { preferences }

    func save(_ preferences: StudioPreferences) {
        self.preferences = preferences.validated
    }
}

@MainActor
final class UserDefaultsStudioPreferencesStore: StudioPreferencesStoring {
    static let payloadKey = PXEasePreferenceKeys.payload
    static let legacyPayloadKey = PXEaseLegacyIdentity.preferencePayload
    static let legacyInspectorKey = PXEaseLegacyIdentity.inspectorPresented

    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> StudioPreferences {
        PXEaseLegacyIdentity.migrateUserDefaults(defaults)

        if let payload = defaults.data(forKey: Self.payloadKey)
            ?? defaults.data(forKey: Self.legacyPayloadKey),
           let envelope = try? decoder.decode(StudioPreferencesVersionEnvelope.self, from: payload) {
            switch envelope.schemaVersion {
            case 1:
                if let versionOne = try? decoder.decode(StudioPreferencesV1.self, from: payload) {
                    let migrated = versionOne.current.validated
                    save(migrated)
                    return migrated
                }
            case 2:
                if let versionTwo = try? decoder.decode(StudioPreferencesV2.self, from: payload) {
                    let migrated = versionTwo.current.validated
                    save(migrated)
                    return migrated
                }
            case 3:
                if let versionThree = try? decoder.decode(StudioPreferences.self, from: payload) {
                    let validated = versionThree.validated
                    if validated != versionThree { save(validated) }
                    return validated
                }
            case 4:
                if var versionFour = try? decoder.decode(StudioPreferences.self, from: payload) {
                    versionFour.schemaVersion = StudioPreferences.currentSchemaVersion
                    let migrated = versionFour.validated
                    save(migrated)
                    return migrated
                }
            default:
                return StudioPreferences()
            }
        }

        let legacyInspector = defaults.object(forKey: PXEasePreferenceKeys.inspectorPresented) as? Bool
            ?? defaults.object(forKey: Self.legacyInspectorKey) as? Bool
        let migrated = StudioPreferences(inspectorVisible: legacyInspector ?? false)
        save(migrated)
        return migrated
    }

    func save(_ preferences: StudioPreferences) {
        guard let payload = try? encoder.encode(preferences.validated) else { return }
        defaults.set(payload, forKey: Self.payloadKey)
    }
}

private struct StudioPreferencesVersionEnvelope: Decodable {
    let schemaVersion: Int
}

private struct StudioPreferencesV1: Decodable {
    let showMenuBarItem: Bool
    let preferredInterfaceName: String?
    let httpPort: Int
    let inspectorVisible: Bool

    var current: StudioPreferences {
        StudioPreferences(
            showMenuBarItem: showMenuBarItem,
            preferredInterfaceName: preferredInterfaceName,
            httpPort: httpPort,
            inspectorVisible: inspectorVisible,
            appearance: .system,
            gemmaAssistancePolicy: .enabled
        )
    }
}

private struct StudioPreferencesV2: Decodable {
    let showMenuBarItem: Bool
    let preferredInterfaceName: String?
    let httpPort: Int
    let inspectorVisible: Bool
    let appearance: StudioAppearancePreference

    var current: StudioPreferences {
        StudioPreferences(
            showMenuBarItem: showMenuBarItem,
            preferredInterfaceName: preferredInterfaceName,
            httpPort: httpPort,
            inspectorVisible: inspectorVisible,
            appearance: appearance,
            gemmaAssistancePolicy: .enabled
        )
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
