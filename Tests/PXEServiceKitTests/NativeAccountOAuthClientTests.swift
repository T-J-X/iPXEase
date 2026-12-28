import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Optional native account lane with injected transport and credential storage")
struct NativeAccountOAuthClientTests {
    @Test("production composition stays unavailable without reviewed deployment inputs")
    func productionComposition() async throws {
        let unavailable = NativeAccountOAuthClient.makeProduction()
        #expect(await unavailable.status() == .unavailable)
        await #expect(throws: NativeAccountError.unavailable) {
            try await unavailable.beginSignIn()
        }
        // Status intentionally does not restore or contact the fixture host.
        let configured = NativeAccountOAuthClient.makeProduction(configuration: try fixtureConfiguration())
        #expect(await configured.status() == .signedOut)
        #expect(await configured.requestsAreDrained())
    }

    @Test("default and passive status perform no credential or network work")
    func unavailableDefaultAndPassiveStatus() async throws {
        try await withAccountFixture { fixture in
            let unavailable = NativeAccountOAuthClient(transport: fixture.transport)
            let status = try await fixture.run { await unavailable.status() }
            #expect(status == .unavailable)
            await #expect(throws: NativeAccountError.unavailable) {
                try await fixture.run { try await unavailable.beginSignIn() }
            }
            let configuredStatus = try await fixture.run { await fixture.client.status() }
            #expect(configuredStatus == .signedOut)
            #expect(fixture.repository.loadCount == 0); #expect(fixture.transport.count == 0)
        }
    }

    @Test("code exchange persists credentials before exposing saved state and is single use")
    func signInPersistenceAndSingleUse() async throws {
        try await withAccountFixture { fixture in
            let intent = try await fixture.run { try await fixture.client.beginSignIn() }
            let callback = try fixture.callback(intent)
            try await fixture.run { try await fixture.client.completeSignIn(authorizationID: intent.id, callback: callback) }
            let status = try await fixture.run { await fixture.client.status() }
            #expect(status == .credentialsSaved)
            #expect(try fixture.repository.load()?.configurationIdentity == fixture.configuration.identity)
            #expect(fixture.transport.count == 1)
            await #expect(throws: NativeAccountError.superseded) {
                try await fixture.run { try await fixture.client.completeSignIn(authorizationID: intent.id, callback: callback) }
            }
            #expect(fixture.transport.count == 1)
        }
    }

    @Test("cancelled credential restoration preserves saved state without claiming storage failure")
    func cancelledRestoration() async throws {
        try await withAccountFixture { fixture in
            let original = try fixture.seed()
            try await fixture.run { try await fixture.client.restoreCredentials() }
            fixture.repository.cancelTaskOnNextLoad()
            await #expect(throws: CancellationError.self) {
                try await fixture.run { try await fixture.client.restoreCredentials() }
            }
            #expect(await fixture.client.status() == .credentialsSaved)
            #expect(try fixture.repository.load()?.revision == original.revision)
            #expect(fixture.transport.count == 0)
        }
    }

    @Test("rejected callback is consumed without contacting the service")
    func invalidCallbackNoExchange() async throws {
        try await withAccountFixture { fixture in
            let intent = try await fixture.run { try await fixture.client.beginSignIn() }
            let invalid = URL(string: "https://callback.example.test/approved/native?state=wrong&code=forged")!
            await #expect(throws: NativeAccountError.invalidCallback) {
                try await fixture.run { try await fixture.client.completeSignIn(authorizationID: intent.id, callback: invalid) }
            }
            await #expect(throws: NativeAccountError.superseded) {
                try await fixture.run { try await fixture.client.completeSignIn(authorizationID: intent.id, callback: invalid) }
            }
            #expect(fixture.transport.count == 0)
        }
    }

    @Test("a failed credential read during sign-in blocks stale saved authority without sending a request")
    func signInCredentialReadFailure() async throws {
        try await withAccountFixture { fixture in
            let original = try fixture.seed()
            try await fixture.run { try await fixture.client.restoreCredentials() }
            let intent = try await fixture.run { try await fixture.client.beginSignIn() }
            let callback = try fixture.callback(intent)
            fixture.repository.failNextCredentialLoad()
            await #expect(throws: NativeAccountError.storageUnavailable) {
                try await fixture.run { try await fixture.client.completeSignIn(authorizationID: intent.id, callback: callback) }
            }
            #expect(await fixture.client.status() == .storageBlocked)
            #expect(await fixture.client.requestsAreDrained())
            #expect(fixture.transport.count == 0)
            #expect(try fixture.repository.load()?.revision == original.revision)
            await #expect(throws: NativeAccountError.busy) {
                try await fixture.run { try await fixture.client.currentLicence() }
            }
            await #expect(throws: NativeAccountError.superseded) {
                try await fixture.run { try await fixture.client.completeSignIn(authorizationID: intent.id, callback: callback) }
            }
            #expect(fixture.transport.count == 0)
            try await fixture.run { try await fixture.client.restoreCredentials() }
            #expect(await fixture.client.status() == .credentialsSaved)
        }
    }

    @Test("cancellation while rereading credentials for sign-in preserves the last committed session")
    func cancelledReplacementSignInCredentialRead() async throws {
        try await withAccountFixture { fixture in
            let original = try fixture.seed()
            try await fixture.run { try await fixture.client.restoreCredentials() }
            let intent = try await fixture.run { try await fixture.client.beginSignIn() }
            let callback = try fixture.callback(intent)
            fixture.repository.cancelTaskOnNextLoad()
            await #expect(throws: CancellationError.self) {
                try await fixture.run { try await fixture.client.completeSignIn(authorizationID: intent.id, callback: callback) }
            }
            #expect(await fixture.client.status() == .credentialsSaved)
            #expect(await fixture.client.requestsAreDrained())
            #expect(try fixture.repository.load()?.revision == original.revision)
            #expect(fixture.transport.count == 0)
        }
    }

    @Test("cancellation during request preparation does not enter the transport")
    func cancellationBeforeTransportAdmission() async throws {
        try await withAccountFixture { fixture in
            let intent = try await fixture.run { try await fixture.client.beginSignIn() }
            let callback = try fixture.callback(intent)
            // The synchronous repository read occurs after the operation's
            // first cancellation check and before send takes physical ownership.
            fixture.repository.cancelTaskOnNextLoad()
            await #expect(throws: CancellationError.self) {
                try await fixture.run { try await fixture.client.completeSignIn(authorizationID: intent.id, callback: callback) }
            }
            #expect(fixture.repository.loadCount == 1)
            #expect(fixture.transport.count == 0)
            #expect(try fixture.repository.load() == nil)
            let drained = try await fixture.run { await fixture.client.requestsAreDrained() }
            #expect(drained)
            await #expect(throws: NativeAccountError.superseded) {
                try await fixture.run { try await fixture.client.completeSignIn(authorizationID: intent.id, callback: callback) }
            }
            #expect(fixture.transport.count == 0)
        }
    }

    @Test("sign-out during a held exchange cannot repersist a late token")
    func signOutDuringExchange() async throws {
        try await withAccountFixture { fixture in
            fixture.transport.holdResponses()
            let intent = try await fixture.run { try await fixture.client.beginSignIn() }
            let callback = try fixture.callback(intent)
            let exchange = fixture.start { try await fixture.client.completeSignIn(authorizationID: intent.id, callback: callback) }
            try await accountWait { fixture.transport.count == 1 }
            try await fixture.run { try await fixture.client.signOutLocally() }
            fixture.transport.releaseAll()
            await #expect(throws: NativeAccountError.superseded) { try await exchange.valueWithinBound() }
            #expect(try fixture.repository.load() == nil)
            let status = try await fixture.run { await fixture.client.status() }
            #expect(status == .signedOut)
        }
    }

    @Test("exact cancellation fences a consumed callback while physical admission remains held")
    func cancellationDuringExchangeRetainsAdmission() async throws {
        try await withAccountFixture { fixture in
            fixture.transport.holdResponses()
            let intent = try await fixture.run { try await fixture.client.beginSignIn() }
            let callback = try fixture.callback(intent)
            let exchange = fixture.start { try await fixture.client.completeSignIn(authorizationID: intent.id, callback: callback) }
            try await accountWait { fixture.transport.count == 1 }
            try await fixture.run { await fixture.client.cancelSignIn(authorizationID: intent.id) }
            await #expect(throws: NativeAccountError.busy) {
                try await fixture.run { try await fixture.client.beginSignIn() }
            }
            let drained = try await fixture.run { await fixture.client.requestsAreDrained() }
            #expect(!drained)
            fixture.transport.releaseAll()
            await #expect(throws: NativeAccountError.superseded) { try await exchange.valueWithinBound() }
            #expect(try fixture.repository.load() == nil)
        }
    }

    enum HeldReply: CaseIterable, Sendable { case success, failure, oversized }

    @Test("retired reads drain without publishing stale success or failure",
          arguments: HeldReply.allCases, [false, true])
    func terminationFence(reply: HeldReply, cancel: Bool) async throws {
        try await withAccountFixture { fixture in
            let credential = try fixture.seed()
            try await fixture.run { try await fixture.client.restoreCredentials() }
            let body = reply == .oversized
                ? Data(repeating: 0, count: NativeAccountLicenceWire.maximumLicenceBytes + 1)
                : fixtureLicence()
            fixture.transport.enqueue(.init(status: 200, body: body))
            fixture.transport.holdResponses()
            let request = fixture.start { try await fixture.client.currentLicence() }
            try await accountWait { fixture.transport.count == 1 }
            try await fixture.run { await fixture.client.invalidatePendingRequests() }
            if cancel { request.cancel() }
            let drained = try await fixture.run { await fixture.client.requestsAreDrained() }
            #expect(!drained)
            let failure: NativeAccountError? = reply == .failure ? (cancel ? .cancelled : .invalidResponse) : nil
            fixture.transport.releaseAll(throwing: failure)
            if cancel {
                await #expect(throws: CancellationError.self) { try await request.valueWithinBound() }
            } else {
                await #expect(throws: NativeAccountError.superseded) { try await request.valueWithinBound() }
            }
            #expect(await fixture.client.requestsAreDrained())
            #expect(fixture.transport.count == 1)
            #expect(try fixture.repository.load()?.revision == credential.revision)
        }
    }

    @Test("refresh is single admission and retains its original absolute ceiling")
    func serializedRefreshAndLifetime() async throws {
        try await withAccountFixture { fixture in
            let previous = try fixture.seed()
            try await fixture.run { try await fixture.client.restoreCredentials() }
            fixture.clock.advance(100)
            fixture.transport.enqueue(.init(status: 200, body: fixtureTokens(refresh: "successor-refresh")))
            fixture.transport.holdResponses()
            let refresh = fixture.start { try await fixture.client.refreshCredentials() }
            try await accountWait { fixture.transport.count == 1 }
            #expect(try fixture.repository.load()?.rotationPending == true)
            await #expect(throws: NativeAccountError.busy) {
                try await fixture.run { try await fixture.client.refreshCredentials() }
            }
            #expect(fixture.transport.count == 1)
            fixture.transport.releaseAll()
            try await refresh.valueWithinBound()
            let stored = try fixture.repository.load()
            let next = try #require(stored)
            #expect(next.refreshExpiresAt == previous.refreshExpiresAt)
            #expect(next.revision != previous.revision); #expect(!next.rotationPending)
            #expect(next.receivedAt == fixture.clock.now())
        }
    }

    @Test("task cancellation retains refresh admission until the physical fixture releases")
    func refreshCancellationDrain() async throws {
        try await withAccountFixture { fixture in
            _ = try fixture.seed(); try await fixture.run { try await fixture.client.restoreCredentials() }
            fixture.transport.holdResponses()
            let refresh = fixture.start { try await fixture.client.refreshCredentials() }
            try await accountWait { fixture.transport.count == 1 }
            refresh.cancel()
            await #expect(throws: NativeAccountError.busy) {
                try await fixture.run { try await fixture.client.refreshCredentials() }
            }
            fixture.transport.releaseAll()
            await #expect(throws: CancellationError.self) { try await refresh.valueWithinBound() }
            #expect(try fixture.repository.load() == nil)
        }
    }

    @Test("lost refresh response plus failed clear leaves a non-replayable durable marker")
    func lostRefreshRestorationFailsClosed() async throws {
        try await withAccountFixture { fixture in
            _ = try fixture.seed(); try await fixture.run { try await fixture.client.restoreCredentials() }
            fixture.repository.failClear = true
            fixture.transport.enqueue(.init(status: 503, body: Data("private provider detail".utf8)))
            await #expect(throws: NativeAccountError.httpStatus(503)) {
                try await fixture.run { try await fixture.client.refreshCredentials() }
            }
            #expect(try fixture.repository.load()?.rotationPending == true)
            let restored = fixture.makeClient()
            await #expect(throws: NativeAccountError.storageUnavailable) {
                try await fixture.run { try await restored.restoreCredentials() }
            }
            await #expect(throws: NativeAccountError.expired) {
                try await fixture.run { try await restored.refreshCredentials() }
            }
            #expect(fixture.transport.count == 1)
        }
    }

    @Test("failure to save a rotated successor never publishes it or restores predecessor")
    func rotationStorageFailure() async throws {
        try await withAccountFixture { fixture in
            _ = try fixture.seed(); try await fixture.run { try await fixture.client.restoreCredentials() }
            fixture.repository.failReplaceAt = fixture.repository.replaceCount + 2
            fixture.transport.enqueue(.init(status: 200, body: fixtureTokens(refresh: "rotated-successor")))
            await #expect(throws: NativeAccountError.storageUnavailable) {
                try await fixture.run { try await fixture.client.refreshCredentials() }
            }
            let status = try await fixture.run { await fixture.client.status() }
            #expect(status == .storageBlocked)
            #expect(try fixture.repository.load()?.rotationPending == true)
            await #expect(throws: NativeAccountError.storageUnavailable) {
                try await fixture.run { try await fixture.client.restoreCredentials() }
            }
        }
    }

    @Test("bad lifetime, scope escalation and reused refresh tokens are rejected", arguments: ["scope", "lifetime", "reuse"])
    func invalidRotation(kind: String) async throws {
        try await withAccountFixture { fixture in
            _ = try fixture.seed(); try await fixture.run { try await fixture.client.restoreCredentials() }
            let data: Data
            switch kind {
            case "scope": data = fixtureTokens(refresh: "new-refresh", scope: "licence:read device:manage offline_access")
            case "lifetime": data = fixtureTokens(refresh: "new-refresh", expiresIn: 3_601)
            default: data = fixtureTokens(refresh: "fixture-refresh")
            }
            fixture.transport.enqueue(.init(status: 200, body: data))
            await #expect(throws: NativeAccountError.invalidContract) {
                try await fixture.run { try await fixture.client.refreshCredentials() }
            }
            #expect(try fixture.repository.load() == nil)
        }
    }

    @Test("disabled 404 route is unavailable data, not a licence revocation")
    func disabledRouteAndRedactedFailure() async throws {
        try await withAccountFixture { fixture in
            _ = try fixture.seed(); try await fixture.run { try await fixture.client.restoreCredentials() }
            fixture.transport.enqueue(.init(status: 404, body: Data("private token body".utf8)))
            await #expect(throws: NativeAccountError.httpStatus(404)) {
                try await fixture.run { try await fixture.client.currentLicence() }
            }
            #expect(NativeAccountError.httpStatus(404).errorDescription?.contains("private token body") == false)
            let status = try await fixture.run { await fixture.client.status() }
            #expect(status == .credentialsSaved)
        }
    }

    @Test("activation uses authoritative route and preserves stable request key without retry")
    func activationRouteAndReceipt() async throws {
        try await withAccountFixture { fixture in
            _ = try fixture.seed(); try await fixture.run { try await fixture.client.restoreCredentials() }
            fixture.transport.enqueue(.init(status: 200, body: Data(#"{"status":"queued","retryAfterSeconds":30}"#.utf8)))
            let request = try NativeAccountActivationRequest(requestKey: "owned-request-key-123", fingerprint: "existing-fingerprint",
                label: "Mac", architecture: nil)
            let result = try await fixture.run { try await fixture.client.activate(request) }
            #expect(result == .queued(retryAfterSeconds: 30)); #expect(fixture.transport.count == 1)
            let sent = try #require(fixture.transport.requests.first)
            #expect(sent.url.path == "/api/native/v1/activations")
            let body = try #require(sent.body)
            let object = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(object["requestKey"] as? String == "owned-request-key-123")
        }
    }

    @Test("HTTP request rejects credentials in URLs, header injection and excessive bodies")
    func boundedRequestPolicy() throws {
        let configuration = try fixtureConfiguration()
        for url in ["https://user:password@accounts.example.test/api/native/v1/licence", "http://accounts.example.test/api/native/v1/licence", "https://other.example.test/api/native/v1/licence"] {
            #expect(throws: NativeAccountError.invalidConfiguration) {
                try NativeAccountHTTPRequest(configuration: configuration, url: URL(string: url)!, method: "GET", headers: [:], body: nil, maximumResponseBytes: 100)
            }
        }
        #expect(throws: NativeAccountError.invalidConfiguration) {
            try NativeAccountHTTPRequest(configuration: configuration, url: configuration.tokenEndpoint, method: "POST",
                headers: ["Authorization": "Bearer bad\r\nInjected: yes"], body: nil, maximumResponseBytes: 100)
        }
        #expect(throws: NativeAccountError.invalidConfiguration) {
            try NativeAccountHTTPRequest(configuration: configuration, url: configuration.tokenEndpoint, method: "POST",
                headers: [:], body: Data(repeating: 0, count: 65_537), maximumResponseBytes: 100)
        }
    }

    @Test("HTTP header controls are rejected as bytes including the CRLF grapheme", arguments: ["\r", "\n", "\r\n", "\0", "\u{7f}", "\t"])
    func headerControlBytes(control: String) throws {
        let configuration = try fixtureConfiguration()
        #expect(throws: NativeAccountError.invalidConfiguration) {
            try NativeAccountHTTPRequest(configuration: configuration, url: configuration.tokenEndpoint, method: "POST",
                headers: ["Authorization": "Bearer fixture" + control + "Injected: yes"], body: nil, maximumResponseBytes: 100)
        }
        let request = try NativeAccountHTTPRequest(configuration: configuration, url: configuration.tokenEndpoint, method: "POST",
            headers: ["Authorization": "Bearer fixture-valid", "Accept": "application/json", "Content-Type": "application/x-www-form-urlencoded"],
            body: nil, maximumResponseBytes: 100)
        #expect(request.headers["Authorization"] == "Bearer fixture-valid")
    }
}

private func withAccountFixture(_ body: @Sendable (AccountFixture) async throws -> Void) async throws {
    let fixture = try AccountFixture()
    do { try await body(fixture); try await fixture.cleanup() }
    catch { try? await fixture.cleanup(); throw error }
}
private final class AccountFixture: @unchecked Sendable {
    let configuration: NativeAccountConfiguration
    let repository: AccountMemoryRepository
    let transport: AccountScriptedTransport
    let clock: AccountClock
    let client: NativeAccountOAuthClient
    private let lock = NSLock()
    private var operations: [(@Sendable () -> Void, @Sendable () async throws -> Void)] = []
    init() throws {
        let configuration = try fixtureConfiguration()
        let repository = AccountMemoryRepository(), transport = AccountScriptedTransport(), clock = AccountClock()
        self.configuration = configuration; self.repository = repository
        self.transport = transport; self.clock = clock
        client = NativeAccountOAuthClient(configuration: configuration, repository: repository, transport: transport,
            now: { [clock] in clock.now() }, randomness: { Data(repeating: 42, count: 64) })
    }
    func makeClient() -> NativeAccountOAuthClient {
        NativeAccountOAuthClient(configuration: configuration, repository: repository, transport: transport,
            now: { [clock] in clock.now() }, randomness: { Data(repeating: 43, count: 64) })
    }
    func seed() throws -> NativeAccountSession {
        let value = try NativeAccountSession(configuration: configuration, accessToken: "fixture-access", refreshToken: "fixture-refresh",
            scopes: configuration.scopes, receivedAt: clock.now(), expiresIn: 300)
        try repository.replace(expectedRevision: nil, with: value); return value
    }
    func callback(_ intent: NativeAccountAuthorization) throws -> URL {
        let items = try #require(URLComponents(url: intent.authorizationURL, resolvingAgainstBaseURL: false)?.queryItems)
        let state = try #require(items.first(where: { $0.name == "state" })?.value)
        var url = URLComponents(url: configuration.redirectURI, resolvingAgainstBaseURL: false)!
        url.queryItems = [.init(name: "state", value: state), .init(name: "code", value: "one-use-code")]
        return try #require(url.url)
    }
    func start<Value: Sendable>(_ action: @escaping @Sendable () async throws -> Value) -> AccountOwnedOperation<Value> {
        let operation = AccountOwnedOperation(action)
        lock.withLock { operations.append(({ operation.cancel() }, { try await operation.waitForCompletion() })) }
        return operation
    }
    func run<Value: Sendable>(_ action: @escaping @Sendable () async throws -> Value) async throws -> Value {
        let operation = start(action); defer { operation.cancel() }
        return try await operation.valueWithinBound()
    }
    func cleanup() async throws {
        // Every failure path opens held physical-fixture gates before draining.
        transport.releaseAll()
        let owned = lock.withLock { operations }
        for operation in owned { operation.0() }
        for operation in owned { try await operation.1() }
    }
}
private final class AccountMemoryRepository: NativeAccountSessionRepository, @unchecked Sendable {
    private let lock = NSLock()
    private var session: NativeAccountSession?
    private var loads = 0, replacements = 0
    private var replacementFailure: Int?
    private var clearFailure = false
    private var cancelNextLoad = false
    private var failNextLoad = false
    var loadCount: Int { lock.withLock { loads } }
    var replaceCount: Int { lock.withLock { replacements } }
    var failReplaceAt: Int? { get { lock.withLock { replacementFailure } } set { lock.withLock { replacementFailure = newValue } } }
    var failClear: Bool { get { lock.withLock { clearFailure } } set { lock.withLock { clearFailure = newValue } } }
    func cancelTaskOnNextLoad() { lock.withLock { cancelNextLoad = true } }
    func failNextCredentialLoad() { lock.withLock { failNextLoad = true } }
    func load() throws -> NativeAccountSession? {
        let (value, cancelled, failed) = lock.withLock { () -> (NativeAccountSession?, Bool, Bool) in
            loads += 1
            let cancelled = cancelNextLoad; cancelNextLoad = false
            let failed = failNextLoad; failNextLoad = false
            return (session, cancelled, failed)
        }
        if failed { throw NativeAccountError.storageUnavailable }
        if cancelled { withUnsafeCurrentTask { $0?.cancel() } }
        return value
    }
    func replace(expectedRevision: UUID?, with session: NativeAccountSession) throws {
        try lock.withLock {
            replacements += 1
            if replacements == replacementFailure { throw NativeAccountError.storageUnavailable }
            guard self.session?.revision == expectedRevision else { throw NativeAccountError.superseded }
            self.session = session
        }
    }
    func clear(expectedRevision: UUID?) throws {
        try lock.withLock {
            guard !clearFailure else { throw NativeAccountError.storageUnavailable }
            guard session?.revision == expectedRevision else { throw NativeAccountError.superseded }
            session = nil
        }
    }
}
private final class AccountScriptedTransport: NativeAccountHTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var sent: [NativeAccountHTTPRequest] = []
    private var responses: [NativeAccountHTTPResponse] = []
    private var holding = false
    private var held: [(CheckedContinuation<NativeAccountHTTPResponse, any Error>, NativeAccountHTTPResponse)] = []
    var count: Int { lock.withLock { sent.count } }
    var requests: [NativeAccountHTTPRequest] { lock.withLock { sent } }
    func enqueue(_ response: NativeAccountHTTPResponse) { lock.withLock { responses.append(response) } }
    func holdResponses() { lock.withLock { holding = true } }
    func releaseAll(throwing failure: NativeAccountError? = nil) {
        let pending = lock.withLock { () -> [(CheckedContinuation<NativeAccountHTTPResponse, any Error>, NativeAccountHTTPResponse)] in
            holding = false; let pending = held; held.removeAll(); return pending
        }
        for (continuation, response) in pending {
            if let failure { continuation.resume(throwing: failure) }
            else { continuation.resume(returning: response) }
        }
    }
    func send(_ request: NativeAccountHTTPRequest) async throws -> NativeAccountHTTPResponse {
        // Cancellation deliberately does not end this physical fixture until
        // releaseAll, allowing the test to inspect retained client admission.
        try await withCheckedThrowingContinuation { continuation in
            let response = lock.withLock { () -> NativeAccountHTTPResponse? in
                sent.append(request)
                let response = responses.isEmpty ? .init(status: 200, body: fixtureTokens(refresh: "new-fixture-refresh")) : responses.removeFirst()
                if holding { held.append((continuation, response)); return nil }
                return response
            }
            if let response { continuation.resume(returning: response) }
        }
    }
}
private final class AccountClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date(timeIntervalSince1970: 1_790_812_800)
    func now() -> Date { lock.withLock { date } }
    func advance(_ seconds: TimeInterval) { lock.withLock { date.addTimeInterval(seconds) } }
}
private final class AccountResultBox<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Result<Value, Error>?
    func finish(_ result: Result<Value, Error>) { lock.withLock { self.result = result } }
    func current() -> Result<Value, Error>? { lock.withLock { result } }
}
private final class AccountOwnedOperation<Value: Sendable>: Sendable {
    private let result: AccountResultBox<Value>
    private let task: Task<Void, Never>
    init(_ action: @escaping @Sendable () async throws -> Value) {
        let result = AccountResultBox<Value>(); self.result = result
        task = Task {
            do { result.finish(.success(try await action())) }
            catch { result.finish(.failure(error)) }
        }
    }
    func cancel() { task.cancel() }
    func waitForCompletion() async throws { try await accountWait { self.result.current() != nil } }
    func valueWithinBound() async throws -> Value {
        try await waitForCompletion()
        guard let value = result.current() else { throw AccountFixtureFailure() }
        return try value.get()
    }
}
private func accountWait(_ predicate: @Sendable () -> Bool) async throws {
    let clock = ContinuousClock(); let deadline = clock.now.advanced(by: .seconds(3))
    while clock.now < deadline {
        if predicate() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
    throw AccountFixtureFailure()
}
private struct AccountFixtureFailure: Error {}
private func fixtureConfiguration() throws -> NativeAccountConfiguration {
    try .init(origin: URL(string: "https://accounts.example.test")!, issuer: URL(string: "https://accounts.example.test")!,
        resource: URL(string: "https://accounts.example.test/api/native/v1")!, authorizationEndpoint: URL(string: "https://accounts.example.test/oauth/authorize")!,
        tokenEndpoint: URL(string: "https://accounts.example.test/oauth/token")!, revocationEndpoint: nil,
        redirectURI: URL(string: "https://callback.example.test/approved/native")!, clientID: "fixture-public-client",
        environmentID: "fixture-sandbox", scopes: ["licence:read", "licence:activate", "offline_access"],
        maximumAccessLifetime: 3_600, maximumRefreshLifetime: 86_400, authorizationLifetime: 300, requestTimeout: 10,
        credentialService: "fixture.approved.native-account", credentialAccount: "fixture-owner")
}
private func fixtureTokens(refresh: String, scope: String = "licence:read licence:activate offline_access", expiresIn: Int = 300) -> Data {
    try! JSONSerialization.data(withJSONObject: ["access_token": "fixture-access-successor", "refresh_token": refresh,
        "token_type": "Bearer", "expires_in": expiresIn, "scope": scope])
}
private func fixtureLicence() -> Data {
    Data(#"{"version":1,"licence":{"id":"licence:1","plan":"personal","state":"active","maskedKey":null,"expiresAt":null,"maximumMajorVersion":1,"maxDevices":2,"activeDevices":1,"offlineAccess":false,"reconciledAt":"2026-10-01T00:00:00Z"}}"#.utf8)
}
