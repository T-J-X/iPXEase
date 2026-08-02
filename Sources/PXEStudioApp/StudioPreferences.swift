import Foundation

struct StudioPreferences: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1
    static let defaultHTTPPort = 8_080

    var schemaVersion: Int
    var showMenuBarItem: Bool
    var preferredInterfaceName: String?
    var httpPort: Int
    var inspectorVisible: Bool

    init(
        schemaVersion: Int = currentSchemaVersion,
        showMenuBarItem: Bool = true,
        preferredInterfaceName: String? = nil,
        httpPort: Int = defaultHTTPPort,
        inspectorVisible: Bool = false
    ) {
        self.schemaVersion = schemaVersion
        self.showMenuBarItem = showMenuBarItem
        self.preferredInterfaceName = preferredInterfaceName
        self.httpPort = httpPort
        self.inspectorVisible = inspectorVisible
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
final class UserDefaultsStudioPreferencesStore: StudioPreferencesStoring {
    static let payloadKey = "PXEStudio.preferences"
    static let legacyInspectorKey = "PXEStudio.isInspectorPresented"

    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> StudioPreferences {
        if let payload = defaults.data(forKey: Self.payloadKey),
           let envelope = try? decoder.decode(StudioPreferencesVersionEnvelope.self, from: payload) {
            switch envelope.schemaVersion {
            case 1:
                if let versionOne = try? decoder.decode(StudioPreferencesV1.self, from: payload) {
                    let migrated = versionOne.current.validated
                    save(migrated)
                    return migrated
                }
            default:
                return StudioPreferences()
            }
        }

        let legacyInspector = defaults.object(forKey: Self.legacyInspectorKey) as? Bool
        let migrated = StudioPreferences(inspectorVisible: legacyInspector ?? false)
        save(migrated)
        defaults.removeObject(forKey: Self.legacyInspectorKey)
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
            inspectorVisible: inspectorVisible
        )
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
