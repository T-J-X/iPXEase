import CryptoKit
import Foundation

public enum NativeAccountError: Error, Sendable, Equatable, LocalizedError {
    case unavailable, invalidConfiguration, invalidContract, invalidCallback
    case cancelled, expired, busy, superseded, storageUnavailable
    case redirectRejected, responseTooLarge, invalidResponse
    case httpStatus(Int)

    public var errorDescription: String? {
        switch self {
        case .unavailable: "Account access needs an approved service configuration."
        case .invalidConfiguration: "The account service configuration is invalid."
        case .invalidContract: "The account service returned an unsupported contract."
        case .invalidCallback: "The sign-in callback does not match this request."
        case .cancelled: "The account request was cancelled."
        case .expired: "The account session expired. Sign in again."
        case .busy: "An account request is already in progress."
        case .superseded: "The account request is no longer current."
        case .storageUnavailable: "Account credentials could not be saved securely."
        case .redirectRejected: "The account request was redirected unexpectedly."
        case .responseTooLarge: "The account response exceeded its size limit."
        case .invalidResponse: "The account service returned an invalid response."
        case .httpStatus(let status): "The account service returned HTTP \(status)."
        }
    }
}

/// Public, reviewed deployment inputs. Never derived from branding, environment
/// variables, discovery, credentials or a user-supplied URL. No default is shipped.
public struct NativeAccountConfiguration: Sendable, Equatable {
    public let origin: URL
    public let issuer: URL
    public let resource: URL
    public let authorizationEndpoint: URL
    public let tokenEndpoint: URL
    public let revocationEndpoint: URL?
    public let redirectURI: URL
    public let clientID: String
    public let environmentID: String
    public let scopes: Set<String>
    public let maximumAccessLifetime: TimeInterval
    public let maximumRefreshLifetime: TimeInterval
    public let authorizationLifetime: TimeInterval
    public let requestTimeout: TimeInterval
    public let credentialService: String
    public let credentialAccount: String
    public let credentialAccessGroup: String?

    public init(origin: URL, issuer: URL, resource: URL,
        authorizationEndpoint: URL, tokenEndpoint: URL, revocationEndpoint: URL?,
        redirectURI: URL, clientID: String, environmentID: String, scopes: Set<String>,
        maximumAccessLifetime: TimeInterval, maximumRefreshLifetime: TimeInterval,
        authorizationLifetime: TimeInterval, requestTimeout: TimeInterval,
        credentialService: String, credentialAccount: String,
        credentialAccessGroup: String? = nil) throws {
        let approvedScopes: Set<String> = ["account:read", "licence:read", "licence:validate",
            "licence:activate", "device:manage", "offline_access"]
        guard Self.https(origin), origin.path.isEmpty || origin.path == "/",
              Self.https(issuer), Self.https(resource), Self.https(redirectURI),
              Self.https(authorizationEndpoint), Self.https(tokenEndpoint),
              revocationEndpoint.map(Self.https) ?? true,
              [authorizationEndpoint, tokenEndpoint].allSatisfy({ Self.sameOrigin($0, origin) }),
              revocationEndpoint.map({ Self.sameOrigin($0, origin) }) ?? true,
              Self.sameOrigin(issuer, origin), Self.sameOrigin(resource, origin),
              !scopes.isEmpty, scopes.isSubset(of: approvedScopes), scopes.contains("licence:read"),
              Self.publicText(clientID, maximum: 255), Self.publicText(environmentID, maximum: 128),
              Self.publicText(credentialService, maximum: 255), Self.publicText(credentialAccount, maximum: 255),
              credentialAccessGroup.map({ Self.publicText($0, maximum: 255) }) ?? true,
              maximumAccessLifetime.isFinite, (1...86_400).contains(maximumAccessLifetime),
              maximumRefreshLifetime.isFinite, (1...7_776_000).contains(maximumRefreshLifetime),
              maximumRefreshLifetime >= maximumAccessLifetime,
              authorizationLifetime.isFinite, (1...600).contains(authorizationLifetime),
              requestTimeout.isFinite, (1...60).contains(requestTimeout) else {
            throw NativeAccountError.invalidConfiguration
        }
        self.origin = origin; self.issuer = issuer; self.resource = resource
        self.authorizationEndpoint = authorizationEndpoint; self.tokenEndpoint = tokenEndpoint
        self.revocationEndpoint = revocationEndpoint; self.redirectURI = redirectURI
        self.clientID = clientID; self.environmentID = environmentID; self.scopes = scopes
        self.maximumAccessLifetime = maximumAccessLifetime
        self.maximumRefreshLifetime = maximumRefreshLifetime
        self.authorizationLifetime = authorizationLifetime; self.requestTimeout = requestTimeout
        self.credentialService = credentialService; self.credentialAccount = credentialAccount
        self.credentialAccessGroup = credentialAccessGroup
    }

    /// Pins all reviewed public inputs, including the storage namespace. Not a
    /// token signature, account identity, entitlement or offline authority.
    public var identity: String {
        let fields = [origin.absoluteString, issuer.absoluteString, resource.absoluteString,
            authorizationEndpoint.absoluteString, tokenEndpoint.absoluteString,
            revocationEndpoint?.absoluteString ?? "", redirectURI.absoluteString, clientID,
            environmentID, scopes.sorted().joined(separator: " "), String(maximumAccessLifetime),
            String(maximumRefreshLifetime), String(authorizationLifetime), String(requestTimeout),
            credentialService, credentialAccount, credentialAccessGroup ?? ""]
        let bytes = fields.map { "\($0.utf8.count):\($0)" }.joined()
        return SHA256.hash(data: Data(bytes.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    public func permitsRequest(_ url: URL) -> Bool {
        Self.https(url) && Self.sameOrigin(url, origin)
    }

    public static func sameOrigin(_ a: URL, _ b: URL) -> Bool {
        a.scheme == b.scheme && a.host == b.host && (a.port ?? 443) == (b.port ?? 443)
    }

    private static func https(_ url: URL) -> Bool {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              c.scheme == "https", let host = c.host, !host.isEmpty,
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
              url.absoluteString.utf8.count <= 4_096,
              !url.absoluteString.contains("\\"), !url.absoluteString.contains("\0") else { return false }
        return true
    }

    public static func publicText(_ value: String, maximum: Int) -> Bool {
        !value.isEmpty && value.utf8.count <= maximum && !value.unicodeScalars.contains { $0.value < 32 || $0.value == 127 }
    }
}
