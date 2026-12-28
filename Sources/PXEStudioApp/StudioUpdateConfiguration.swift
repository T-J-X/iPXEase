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
        let rawFeed = infoDictionary[Self.feedURLKey] as? String
        let rawKey = Self.nonemptyString(infoDictionary[Self.publicKeyKey])
        let rawBuild = Self.nonemptyString(infoDictionary[StudioBuildInfo.buildNumberKey])
        // Read the same current or legacy channel as About. A missing key
        // still selects the default channel, never the UI's fallback label.
        let buildInfo = StudioBuildInfo(infoDictionary: infoDictionary)

        guard let rawFeed, !rawFeed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            if let value = infoDictionary[Self.feedURLKey], !(value is String) {
                validation = .invalid("The update feed setting must be a URL string. Check the installed build.")
            } else {
                validation = .invalid("No signed update channel is configured for this build. Use the matching installer to update.")
            }
            return
        }

        guard let parsedFeed = Self.secureFeedURL(rawFeed) else {
            validation = .invalid(
                "The update feed must be a valid HTTPS URL without whitespace, credentials, query parameters, or a fragment."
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

        guard !buildInfo.hasInvalidReleaseChannelType else {
            validation = .invalid("The update channel must be a string. Check the installed build.")
            return
        }
        // Match the builder's ASCII alphabet before lowercasing can change it.
        let rawChannel = buildInfo.declaredReleaseChannel
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")
        if let rawChannel, !rawChannel.unicodeScalars.allSatisfy(allowed.contains) {
            validation = .invalid("The update channel contains unsupported characters.")
            return
        }

        let normalizedChannel = rawChannel?.lowercased()
        validation = .configured(
            feedURL: parsedFeed,
            publicKey: decodedKey,
            currentBuild: parsedBuild,
            channel: normalizedChannel == "stable" ? nil : normalizedChannel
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
        // URLComponents may silently escape whitespace in a malformed feed.
        let whitespaceOrControl = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
        let invalidHost = whitespaceOrControl.union(CharacterSet(charactersIn: "/\\@?#"))
        guard value.rangeOfCharacter(from: whitespaceOrControl) == nil,
              let components = URLComponents(string: value),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty, host != "[]",
              host.rangeOfCharacter(from: invalidHost) == nil,
              components.rangeOfPort == nil || (1...65535).contains(components.port ?? 0),
              components.user == nil,
              components.password == nil,
              components.query == nil,
              components.fragment == nil,
              let url = components.url else {
            return nil
        }
        return url
    }

    private static func nonemptyString(_ value: Any?) -> String? {
        guard let value = value as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
