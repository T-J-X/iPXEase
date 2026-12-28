import Foundation
import PXECore

enum StudioBrand {
    static let displayName = "IPXease"
    static let githubUsername = "T-J-X"
    static let githubProfileURL = URL(string: "https://github.com/T-J-X")!
    static let creationYear = 2026

    /// The built-in catalog and generated local-source notice use app prose.
    /// Keep publisher notes, including names and paths, as supplied.
    static func displayDownloadNotes(_ notes: String, from tier: DownloadProviderTrustTier) -> String {
        guard tier == .officialBuiltIn
                || (tier == .userTrusted && notes == UserTrustedDownloadSourceInstallRequest.artifactReleaseNotes)
        else { return notes }
        return notes.replacing(#/\bPXEase\b/#, with: displayName)
    }
}

struct StudioBuildInfo: Equatable, Sendable {
    static let buildNumberKey = "CFBundleVersion"
    static let releaseChannelKey = "PXEaseReleaseChannel"
    static let legacyReleaseChannelKey = "PXEStudioReleaseChannel"

    let version: String
    let build: String
    let declaredReleaseChannel: String?
    let hasInvalidReleaseChannelType: Bool
    var releaseChannel: String {
        hasInvalidReleaseChannelType ? "Invalid" : (declaredReleaseChannel ?? "Unspecified")
    }
    var updateChannelLabel: String {
        hasInvalidReleaseChannelType ? "Invalid" : (declaredReleaseChannel ?? "Stable")
    }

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
        // Only absent or blank text may fall back. A malformed current key
        // must not silently switch the updater to a legacy channel.
        let current = infoDictionary[Self.releaseChannelKey]
        let useLegacy = current == nil || (current is String && Self.nonemptyString(current) == nil)
        let selected = useLegacy ? infoDictionary[Self.legacyReleaseChannelKey] : current
        hasInvalidReleaseChannelType = selected != nil && !(selected is String)
        declaredReleaseChannel = Self.nonemptyString(selected)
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
