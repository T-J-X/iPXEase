import CryptoKit
import Foundation

/// Holds secrets in memory only; diagnostics deliberately do not expose them.
public struct NativeAccountAuthorization: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let id: UUID
    public let configurationIdentity: String
    public let authorizationURL: URL
    public let createdAt: Date
    public let expiresAt: Date
    private let state: String
    private let verifier: String
    private let redirectURI: URL
    public var description: String { "NativeAccountAuthorization(redacted)" }
    public var debugDescription: String { description }

    public init(configuration: NativeAccountConfiguration, randomBytes: Data, now: Date) throws {
        // Two independent 256-bit values from one cryptographic 64-byte draw.
        guard randomBytes.count == 64, now.timeIntervalSince1970.isFinite else { throw NativeAccountError.invalidContract }
        id = UUID(); configurationIdentity = configuration.identity
        state = Self.base64url(randomBytes.prefix(32)); verifier = Self.base64url(randomBytes.suffix(32))
        redirectURI = configuration.redirectURI; createdAt = now
        expiresAt = now.addingTimeInterval(configuration.authorizationLifetime)
        let challenge = Self.base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
        var components = URLComponents(url: configuration.authorizationEndpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            .init(name: "response_type", value: "code"), .init(name: "client_id", value: configuration.clientID),
            .init(name: "redirect_uri", value: redirectURI.absoluteString),
            .init(name: "scope", value: configuration.scopes.sorted().joined(separator: " ")),
            .init(name: "state", value: state), .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "resource", value: configuration.resource.absoluteString)
        ]
        guard let url = components.url else { throw NativeAccountError.invalidConfiguration }
        authorizationURL = url
    }

    /// Caller consumes the generation before exchange. No permissive host/path
    /// matching, duplicate parameters, fragment response or unsolicited callback.
    public func code(from callback: URL, configuration: NativeAccountConfiguration, now: Date) throws -> String {
        guard configuration.identity == configurationIdentity, now >= createdAt, now < expiresAt,
              callback.absoluteString.utf8.count <= 8_192,
              var components = URLComponents(url: callback, resolvingAgainstBaseURL: false),
              components.fragment == nil, components.user == nil, components.password == nil else {
            throw NativeAccountError.invalidCallback
        }
        let items = components.queryItems ?? []
        components.query = nil
        guard components.url?.absoluteString == redirectURI.absoluteString,
              Set(items.map(\.name)).count == items.count,
              items.allSatisfy({ ["code", "state", "error", "error_description", "error_uri", "iss"].contains($0.name) }),
              let returnedState = items.first(where: { $0.name == "state" })?.value,
              Self.constantTimeEqual(returnedState, state),
              items.first(where: { $0.name == "iss" }).map({ $0.value == configuration.issuer.absoluteString }) ?? true else {
            throw NativeAccountError.invalidCallback
        }
        if items.contains(where: { $0.name == "error" }) {
            guard !items.contains(where: { $0.name == "code" }) else { throw NativeAccountError.invalidCallback }
            throw NativeAccountError.cancelled
        }
        guard let code = items.first(where: { $0.name == "code" })?.value,
              NativeAccountConfiguration.publicText(code, maximum: 4_096) else { throw NativeAccountError.invalidCallback }
        return code
    }

    public func exchangeBody(code: String, configuration: NativeAccountConfiguration) throws -> Data {
        guard configuration.identity == configurationIdentity,
              NativeAccountConfiguration.publicText(code, maximum: 4_096) else { throw NativeAccountError.invalidContract }
        return Self.form([("grant_type", "authorization_code"), ("client_id", configuration.clientID),
            ("redirect_uri", redirectURI.absoluteString), ("code", code), ("code_verifier", verifier),
            ("resource", configuration.resource.absoluteString)])
    }

    public static func form(_ fields: [(String, String)]) -> Data {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return Data(fields.map { key, value in
            key.addingPercentEncoding(withAllowedCharacters: allowed)! + "=" + value.addingPercentEncoding(withAllowedCharacters: allowed)!
        }.joined(separator: "&").utf8)
    }

    private static func base64url<T: DataProtocol>(_ bytes: T) -> String {
        Data(bytes).base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    private static func constantTimeEqual(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8), b = Array(rhs.utf8)
        guard a.count == b.count else { return false }
        return zip(a, b).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }
}

/// A scoped OAuth credential receipt, not a signed identity or licence lease.
public struct NativeAccountSession: Codable, Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible {
    public let version: Int
    public let revision: UUID
    public let configurationIdentity: String
    public let accessToken: String
    public let refreshToken: String?
    public let scopes: Set<String>
    public let receivedAt: Date
    public let accessExpiresAt: Date
    public let refreshExpiresAt: Date
    /// Persisted before a refresh RPC. A crash/lost response must not make the
    /// predecessor refresh token replayable on relaunch.
    public let rotationPending: Bool
    public var description: String { "NativeAccountSession(redacted)" }
    public var debugDescription: String { description }

    public init(configuration: NativeAccountConfiguration, accessToken: String, refreshToken: String?,
        scopes: Set<String>, receivedAt: Date, expiresIn: TimeInterval, refreshExpiresAt: Date? = nil) throws {
        let ceiling = refreshExpiresAt ?? receivedAt.addingTimeInterval(configuration.maximumRefreshLifetime)
        guard Self.token(accessToken), refreshToken.map(Self.token) ?? true,
              !scopes.isEmpty, scopes.isSubset(of: configuration.scopes),
              scopes.contains("licence:read"), refreshToken == nil || scopes.contains("offline_access"),
              receivedAt.timeIntervalSince1970.isFinite,
              expiresIn.isFinite, (1...configuration.maximumAccessLifetime).contains(expiresIn),
              ceiling.timeIntervalSince1970.isFinite, ceiling > receivedAt,
              ceiling <= receivedAt.addingTimeInterval(configuration.maximumRefreshLifetime) else {
            throw NativeAccountError.invalidContract
        }
        version = 1; revision = UUID(); configurationIdentity = configuration.identity
        self.accessToken = accessToken; self.refreshToken = refreshToken; self.scopes = scopes
        self.receivedAt = receivedAt; accessExpiresAt = receivedAt.addingTimeInterval(expiresIn)
        self.refreshExpiresAt = ceiling
        rotationPending = false
    }

    private init(markingRotation session: NativeAccountSession) {
        version = session.version; revision = UUID(); configurationIdentity = session.configurationIdentity
        accessToken = session.accessToken; refreshToken = session.refreshToken; scopes = session.scopes
        receivedAt = session.receivedAt; accessExpiresAt = session.accessExpiresAt
        refreshExpiresAt = session.refreshExpiresAt; rotationPending = true
    }
    public func markingRotationPending() -> NativeAccountSession { Self(markingRotation: self) }

    public func validate(configuration: NativeAccountConfiguration) throws {
        guard version == 1, configurationIdentity == configuration.identity,
              Self.token(accessToken), refreshToken.map(Self.token) ?? true,
              !scopes.isEmpty, scopes.isSubset(of: configuration.scopes), scopes.contains("licence:read"),
              refreshToken == nil || scopes.contains("offline_access"),
              receivedAt.timeIntervalSince1970.isFinite, accessExpiresAt.timeIntervalSince1970.isFinite,
              refreshExpiresAt.timeIntervalSince1970.isFinite,
              accessExpiresAt > receivedAt,
              accessExpiresAt <= receivedAt.addingTimeInterval(configuration.maximumAccessLifetime),
              refreshExpiresAt > receivedAt,
              refreshExpiresAt <= receivedAt.addingTimeInterval(configuration.maximumRefreshLifetime) else {
            throw NativeAccountError.invalidContract
        }
    }
    public func permitsAccess(at now: Date) -> Bool { !rotationPending && now >= receivedAt && now < accessExpiresAt }
    public func permitsRefresh(at now: Date) -> Bool { !rotationPending && refreshToken != nil && now >= receivedAt && now < refreshExpiresAt }
    public static func token(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 16_384 && value.utf8.allSatisfy { (33...126).contains($0) }
    }
}
