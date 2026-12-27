import Foundation

struct StudioBuildNumber: Comparable, Equatable, Sendable {
    let components: [UInt64]

    init?(_ rawValue: String) {
        let fields = rawValue.split(separator: ".", omittingEmptySubsequences: false)
        var values = fields.compactMap { UInt64($0) }
        guard !fields.isEmpty,
              fields.allSatisfy({ field in
                  !field.isEmpty && field.allSatisfy { $0.isASCII && $0.isNumber }
              }),
              values.count == fields.count else {
            return nil
        }
        while values.count > 1, values.last == 0 {
            values.removeLast()
        }
        components = values
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left != right { return left < right }
        }
        return false
    }
}

/// A fresh service snapshot can restore evidence, but it cannot extend a
/// previous manual update check's callback window.
struct StudioUpdateAdmission: Sendable {
    let issuedAt: ContinuousClock.Instant

    func isCurrent(at now: ContinuousClock.Instant) -> Bool {
        let elapsed = issuedAt.duration(to: now)
        return elapsed >= .zero && elapsed <= .seconds(30)
    }
}

struct StudioUpdateConfiguration: Equatable, Sendable {
    private enum Validation: Equatable, Sendable {
        case configured(feedURL: URL, publicKey: Data, currentBuild: StudioBuildNumber, channel: String?)
        case invalid(String)
    }

    static let feedURLKey = "SUFeedURL"
    static let publicKeyKey = "SUPublicEDKey"

    private let validation: Validation

    init(bundle: Bundle = .main) {
        self.init(infoDictionary: bundle.infoDictionary ?? [:])
    }

    init(infoDictionary: [String: Any]) {
        let rawFeed = Self.nonemptyString(infoDictionary[Self.feedURLKey])
        let rawKey = Self.nonemptyString(infoDictionary[Self.publicKeyKey])
        let rawBuild = Self.nonemptyString(infoDictionary[StudioBuildInfo.buildNumberKey])
        // Read the same current or legacy channel as About. A missing key
        // still selects the default channel, never the UI's fallback label.
        let rawChannel = StudioBuildInfo(infoDictionary: infoDictionary).declaredReleaseChannel

        guard rawFeed != nil || rawKey != nil else {
            validation = .invalid("No signed update channel is configured for this build.")
            return
        }

        guard let rawFeed, let parsedFeed = Self.secureFeedURL(rawFeed) else {
            validation = .invalid(
                "The update feed must be an HTTPS URL without credentials, query parameters, or a fragment."
            )
            return
        }

        guard let rawKey,
              let decodedKey = Data(base64Encoded: rawKey),
              decodedKey.count == 32 else {
            validation = .invalid("The Sparkle Ed25519 public key is missing or malformed.")
            return
        }

        guard let rawBuild, let parsedBuild = StudioBuildNumber(rawBuild) else {
            validation = .invalid("The application build number is not a monotonic numeric version.")
            return
        }

        let normalizedChannel = Self.normalizedChannel(rawChannel)
        if let rawChannel,
           rawChannel.localizedCaseInsensitiveCompare("Stable") != .orderedSame,
           normalizedChannel == nil {
            validation = .invalid("The update channel contains unsupported characters.")
            return
        }

        validation = .configured(
            feedURL: parsedFeed,
            publicKey: decodedKey,
            currentBuild: parsedBuild,
            channel: normalizedChannel
        )
    }

    var isConfigured: Bool {
        guard case .configured = validation else { return false }
        return true
    }

    var issue: String? {
        guard case .invalid(let issue) = validation else { return nil }
        return issue
    }

    var feedURL: URL? {
        guard case .configured(let feedURL, _, _, _) = validation else { return nil }
        return feedURL
    }

    var channel: String? {
        guard case .configured(_, _, _, let channel) = validation else { return nil }
        return channel
    }

    var feedHost: String? { feedURL?.host(percentEncoded: false) }

    func permitsUpgrade(to candidate: String) -> Bool {
        guard case .configured(_, _, let currentBuild, _) = validation,
              let candidateBuild = StudioBuildNumber(candidate) else {
            return false
        }
        return currentBuild < candidateBuild
    }

    private static func secureFeedURL(_ value: String) -> URL? {
        guard let components = URLComponents(string: value),
              components.scheme?.lowercased() == "https",
              components.host?.isEmpty == false,
              components.user == nil,
              components.password == nil,
              components.query == nil,
              components.fragment == nil,
              let url = components.url else {
            return nil
        }
        return url
    }

    private static func normalizedChannel(_ value: String?) -> String? {
        guard let value else { return nil }
        if value.localizedCaseInsensitiveCompare("Stable") == .orderedSame { return nil }
        let channel = value.lowercased()
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-_.")
        guard !channel.isEmpty,
              channel.unicodeScalars.allSatisfy(allowed.contains) else {
            return nil
        }
        return channel
    }

    private static func nonemptyString(_ value: Any?) -> String? {
        guard let value = value as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
