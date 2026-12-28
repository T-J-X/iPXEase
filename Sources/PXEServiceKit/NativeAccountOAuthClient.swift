import CoreFoundation
import Foundation
import PXECore
import Security

public enum NativeAccountClientStatus: Sendable, Equatable {
    case unavailable, signedOut, credentialsSaved, accessExpired, requestInProgress, storageBlocked
}

/// App-owned optional account lane. Init/status perform no I/O; no default
/// composition, browser, Keychain, network, inference, PXE or publication starts.
/// Opaque bearer tokens are accepted only by the configured service. They are
/// not locally interpreted as an account identity or signed offline entitlement.
public actor NativeAccountOAuthClient {
    /// Real account composition, separate from the privileged PXE runner. The
    /// caller must supply reviewed deployment inputs; no website hostname,
    /// process environment or stored preference silently enables account access.
    /// Construction and passive status do not access Keychain or the network.
    public static func makeProduction(configuration: NativeAccountConfiguration? = nil) -> NativeAccountOAuthClient {
        guard let configuration else { return NativeAccountOAuthClient() }
        return NativeAccountOAuthClient(
            configuration: configuration,
            repository: NativeAccountKeychainSessionRepository(configuration: configuration),
            transport: NativeAccountURLSessionTransport()
        )
    }

    private let configuration: NativeAccountConfiguration?
    private let repository: (any NativeAccountSessionRepository)?
    private let transport: any NativeAccountHTTPTransport
    private let now: @Sendable () -> Date
    private let randomness: @Sendable () throws -> Data
    private var session: NativeAccountSession?
    private var authorization: NativeAccountAuthorization?
    private var exchangingAuthorizationID: UUID?
    private var epoch: UInt64 = 0
    private var physicalRequestID: UUID?
    private var storageBlocked = false

    public init(configuration: NativeAccountConfiguration? = nil,
        repository: (any NativeAccountSessionRepository)? = nil,
        transport: any NativeAccountHTTPTransport = NativeAccountURLSessionTransport(),
        now: @escaping @Sendable () -> Date = { Date() },
        randomness: @escaping @Sendable () throws -> Data = NativeAccountOAuthClient.secureRandomness) {
        self.configuration = configuration; self.repository = repository
        self.transport = transport; self.now = now; self.randomness = randomness
    }

    public func status() -> NativeAccountClientStatus {
        guard configuration != nil, repository != nil else { return .unavailable }
        if storageBlocked { return .storageBlocked }
        if physicalRequestID != nil { return .requestInProgress }
        guard let session else { return .signedOut }
        return session.permitsAccess(at: now()) ? .credentialsSaved : .accessExpired
    }

    /// Explicit restoration loads only a scoped credential receipt. It proves
    /// neither current service acceptance nor model/licence/account readiness.
    public func restoreCredentials() throws {
        let (configuration, repository) = try dependencies()
        guard physicalRequestID == nil, authorization == nil else { throw NativeAccountError.busy }
        try Task.checkCancellation()
        do {
            let restored = try repository.load()
            try restored?.validate(configuration: configuration)
            guard restored?.rotationPending != true else { throw NativeAccountError.storageUnavailable }
            try Task.checkCancellation()
            session = restored; storageBlocked = false
        } catch is CancellationError {
            // An abandoned read is not evidence that the credential store is
            // broken. Preserve the last committed in-memory state and receipt.
            throw CancellationError()
        } catch { session = nil; storageBlocked = true; throw NativeAccountError.storageUnavailable }
    }

    public func beginSignIn() throws -> NativeAccountAuthorization {
        let (configuration, _) = try dependencies()
        guard physicalRequestID == nil, authorization == nil else { throw NativeAccountError.busy }
        try Task.checkCancellation()
        epoch &+= 1
        let intent = try NativeAccountAuthorization(configuration: configuration, randomBytes: randomness(), now: now())
        authorization = intent
        return intent
    }

    /// Cancellation is a generation fence. Caller also cancels its owned task /
    /// external browser; admission is retained until the transport actually ends.
    public func cancelSignIn(authorizationID: UUID) {
        guard authorization?.id == authorizationID || exchangingAuthorizationID == authorizationID else { return }
        epoch &+= 1; authorization = nil
    }

    /// Quit/account-context replacement invalidates all pending results while
    /// preserving already committed credentials. Presentation cancels and drains
    /// its owned request tasks; status alone must never initiate that work.
    public func invalidatePendingRequests() {
        epoch &+= 1; authorization = nil
    }
    public func requestsAreDrained() -> Bool { physicalRequestID == nil }

    public func completeSignIn(authorizationID: UUID, callback: URL) async throws {
        let (configuration, repository) = try dependencies()
        guard physicalRequestID == nil, let intent = authorization, intent.id == authorizationID else {
            throw NativeAccountError.superseded
        }
        try Task.checkCancellation()
        // Every terminal callback consumes this intent, including rejection.
        authorization = nil
        exchangingAuthorizationID = intent.id
        defer { if exchangingAuthorizationID == intent.id { exchangingAuthorizationID = nil } }
        let requestEpoch = epoch
        let code = try intent.code(from: callback, configuration: configuration, now: now())
        let previous: NativeAccountSession?
        do {
            previous = try repository.load()
            try Task.checkCancellation()
        } catch is CancellationError {
            // Cancelling a replacement sign-in does not revoke the last
            // committed session or establish a credential-store failure.
            throw CancellationError()
        } catch {
            session = nil; storageBlocked = true
            throw NativeAccountError.storageUnavailable
        }
        let request = try NativeAccountHTTPRequest(configuration: configuration, url: configuration.tokenEndpoint,
            method: "POST", headers: ["Accept": "application/json", "Content-Type": "application/x-www-form-urlencoded"],
            body: intent.exchangeBody(code: code, configuration: configuration), maximumResponseBytes: 65_536)
        let response = try await send(request)
        try current(requestEpoch)
        let replacement = try Self.tokens(response, configuration: configuration, now: now(), previous: nil)
        do { try repository.replace(expectedRevision: previous?.revision, with: replacement) }
        catch { session = nil; storageBlocked = true; throw NativeAccountError.storageUnavailable }
        // Synchronous storage owns the entire commit; there is no suspension
        // between the final generation fence, persistence and local publication.
        session = replacement; storageBlocked = false
    }

    /// Single rotation admission. Concurrent callers receive busy; no duplicate
    /// refresh RPC is issued. The original absolute refresh ceiling is retained.
    public func refreshCredentials() async throws {
        let (configuration, repository) = try dependencies()
        guard physicalRequestID == nil, authorization == nil else { throw NativeAccountError.busy }
        try Task.checkCancellation()
        guard let old = session, old.permitsRefresh(at: now()), let token = old.refreshToken else { throw NativeAccountError.expired }
        let requestEpoch = epoch
        let pending = old.markingRotationPending()
        let request = try NativeAccountHTTPRequest(configuration: configuration, url: configuration.tokenEndpoint,
            method: "POST", headers: ["Accept": "application/json", "Content-Type": "application/x-www-form-urlencoded"],
            body: NativeAccountAuthorization.form([("grant_type", "refresh_token"), ("client_id", configuration.clientID),
                ("refresh_token", token), ("resource", configuration.resource.absoluteString)]), maximumResponseBytes: 65_536)
        do { try repository.replace(expectedRevision: old.revision, with: pending) }
        catch { session = nil; storageBlocked = true; throw NativeAccountError.storageUnavailable }
        session = pending
        do {
            let response = try await send(request)
            try current(requestEpoch)
            let replacement = try Self.tokens(response, configuration: configuration, now: now(), previous: old)
            guard session?.revision == pending.revision else { throw NativeAccountError.superseded }
            do { try repository.replace(expectedRevision: pending.revision, with: replacement) }
            catch { session = nil; storageBlocked = true; throw NativeAccountError.storageUnavailable }
            session = replacement; storageBlocked = false
        } catch {
            // A sent rotation can succeed remotely after a lost response. Never
            // automatically replay the predecessor refresh token. Clear local
            // authority and require a new explicit sign-in; cleanup failure is
            // actionable and cannot restore the old usable credential.
            if epoch == requestEpoch, session?.revision == pending.revision {
                session = nil
                do { try repository.clear(expectedRevision: pending.revision) }
                catch { storageBlocked = true }
            }
            throw error
        }
    }

    public func currentLicence() async throws -> NativeAccountLicenceDTO {
        let (configuration, _) = try dependencies()
        let credential = try usableSession(scope: "licence:read")
        let requestEpoch = epoch
        let url = configuration.origin.appendingPathComponent("api/native/v1/licence")
        let request = try NativeAccountHTTPRequest(configuration: configuration, url: url, method: "GET",
            headers: ["Accept": "application/json", "Authorization": "Bearer " + credential.accessToken],
            body: nil, maximumResponseBytes: NativeAccountLicenceWire.maximumLicenceBytes)
        let response = try await send(request)
        try current(requestEpoch)
        guard session?.revision == credential.revision else { throw NativeAccountError.superseded }
        try Self.success(response)
        return try NativeAccountLicenceWire.decodeLicence(response.body)
    }

    /// Operator-supplied stable requestKey is preserved. No automatic retry after
    /// ambiguous activation; duplicate/queued/null lease never imply activation
    /// or offline permission. Device fingerprint generation is not invented here.
    public func activate(_ activation: NativeAccountActivationRequest) async throws -> NativeAccountActivationResult {
        let (configuration, _) = try dependencies()
        let credential = try usableSession(scope: "licence:activate")
        let requestEpoch = epoch
        let url = configuration.origin.appendingPathComponent("api/native/v1/activations")
        let request = try NativeAccountHTTPRequest(configuration: configuration, url: url, method: "POST",
            headers: ["Accept": "application/json", "Content-Type": "application/json", "Authorization": "Bearer " + credential.accessToken],
            body: activation.encoded(), maximumResponseBytes: NativeAccountLicenceWire.maximumActivationBytes)
        let response = try await send(request)
        try current(requestEpoch)
        guard session?.revision == credential.revision else { throw NativeAccountError.superseded }
        try Self.success(response)
        return try NativeAccountLicenceWire.decodeActivation(response.body)
    }

    /// Local sign-out immediately fences pending work and synchronously clears
    /// storage. It does not claim remote revocation. App presentation owns browser
    /// cancellation and task cancellation; late responses cannot save credentials.
    public func signOutLocally() throws {
        let (_, repository) = try dependencies()
        epoch &+= 1; authorization = nil; session = nil
        do {
            let stored = try repository.load()
            try repository.clear(expectedRevision: stored?.revision)
            storageBlocked = false
        } catch { storageBlocked = true; throw NativeAccountError.storageUnavailable }
    }

    private func dependencies() throws -> (NativeAccountConfiguration, any NativeAccountSessionRepository) {
        guard let configuration, let repository else { throw NativeAccountError.unavailable }
        return (configuration, repository)
    }
    private func usableSession(scope: String) throws -> NativeAccountSession {
        try Task.checkCancellation()
        guard !storageBlocked, physicalRequestID == nil, authorization == nil else { throw NativeAccountError.busy }
        guard let session, session.permitsAccess(at: now()), session.scopes.contains(scope) else { throw NativeAccountError.expired }
        return session
    }
    private func current(_ requestEpoch: UInt64) throws {
        try Task.checkCancellation()
        guard epoch == requestEpoch else { throw NativeAccountError.superseded }
    }
    private func send(_ request: NativeAccountHTTPRequest) async throws -> NativeAccountHTTPResponse {
        guard physicalRequestID == nil else { throw NativeAccountError.busy }
        try Task.checkCancellation()
        let id = UUID(); physicalRequestID = id
        defer { if physicalRequestID == id { physicalRequestID = nil } }
        // Retired responses and transport errors belong to the old account context.
        // Drain the physical request before checking either kind of completion.
        let requestEpoch = epoch
        let result: Result<NativeAccountHTTPResponse, any Error>
        do { result = .success(try await transport.send(request)) }
        catch { result = .failure(error) }
        try current(requestEpoch)
        let response = try result.get()
        guard response.body.count <= request.maximumResponseBytes else { throw NativeAccountError.responseTooLarge }
        return response
    }
    private static func success(_ response: NativeAccountHTTPResponse) throws {
        guard (200...299).contains(response.status) else { throw NativeAccountError.httpStatus(response.status) }
    }
    private static func tokens(_ response: NativeAccountHTTPResponse,
        configuration: NativeAccountConfiguration, now: Date, previous: NativeAccountSession?) throws -> NativeAccountSession {
        try success(response)
        guard !response.body.isEmpty, response.body.count <= 65_536,
              let object = try? JSONSerialization.jsonObject(with: response.body) as? [String: Any],
              let access = object["access_token"] as? String,
              let kind = object["token_type"] as? String, kind.lowercased() == "bearer",
              let expiry = object["expires_in"] as? NSNumber, CFGetTypeID(expiry) != CFBooleanGetTypeID(),
              expiry.doubleValue.rounded() == expiry.doubleValue else { throw NativeAccountError.invalidContract }
        // RFC 6749 permits unknown token response fields. ID tokens are neither
        // decoded nor retained; this checkpoint never requests OIDC scopes.
        let scope: Set<String>
        if let raw = object["scope"] {
            guard let raw = raw as? String, raw.utf8.count <= 1_024 else { throw NativeAccountError.invalidContract }
            let fields = raw.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
            guard !fields.contains(""), Set(fields).count == fields.count else { throw NativeAccountError.invalidContract }
            scope = Set(fields)
        } else { scope = previous?.scopes ?? configuration.scopes }
        let refresh: String?
        if let raw = object["refresh_token"] {
            guard let token = raw as? String else { throw NativeAccountError.invalidContract }; refresh = token
        } else { refresh = nil }
        if let previous {
            guard let refresh, refresh != previous.refreshToken, scope.isSubset(of: previous.scopes),
                  previous.permitsRefresh(at: now) else { throw NativeAccountError.invalidContract }
        }
        return try NativeAccountSession(configuration: configuration, accessToken: access, refreshToken: refresh,
            scopes: scope, receivedAt: now, expiresIn: expiry.doubleValue, refreshExpiresAt: previous?.refreshExpiresAt)
    }

    public static func secureRandomness() throws -> Data {
        var bytes = Data(count: 64)
        let status = bytes.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 64, $0.baseAddress!) }
        guard status == errSecSuccess else { throw NativeAccountError.invalidContract }
        return bytes
    }
}
