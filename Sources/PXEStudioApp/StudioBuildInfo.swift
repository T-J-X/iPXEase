import Foundation

struct StudioBuildInfo: Equatable, Sendable {
    static let buildNumberKey = "CFBundleVersion"
    static let releaseChannelKey = "PXEaseReleaseChannel"
    static let legacyReleaseChannelKey = "PXEStudioReleaseChannel"

    let version: String
    let build: String
    let releaseChannel: String

    init(bundle: Bundle = .main) {
        self.init(infoDictionary: bundle.infoDictionary ?? [:])
    }

    init(infoDictionary: [String: Any]) {
        version = Self.nonemptyString(
            infoDictionary["CFBundleShortVersionString"]
        ) ?? "Unknown"
        build = Self.nonemptyString(
            infoDictionary[Self.buildNumberKey]
        ) ?? "Unknown"
        releaseChannel = Self.nonemptyString(
            infoDictionary[Self.releaseChannelKey]
        ) ?? Self.nonemptyString(
            infoDictionary[Self.legacyReleaseChannelKey]
        ) ?? "Unspecified"
    }

    var versionAndBuild: String {
        guard build != "Unknown" else { return version }
        return "\(version) (\(build))"
    }

    private static func nonemptyString(_ value: Any?) -> String? {
        guard let value = value as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
