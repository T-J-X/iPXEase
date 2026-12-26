import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Native account URLSession transport with isolated protocol fixtures")
struct NativeAccountHTTPSTests {
    @Test("JSON success returns bounded bytes without cookies or cached request policy")
    func success() async throws {
        try await withAccountHTTPFixture(.response(status: 200, mime: "application/json", length: nil, body: Data("{}".utf8))) { fixture in
            let response = try await fixture.result()
            #expect(response.status == 200)
            #expect(response.body == Data("{}".utf8))
            let request = try #require(fixture.state.request)
            #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
            #expect(request.value(forHTTPHeaderField: "Accept-Encoding") == "identity")
            #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
        }
    }

    @Test("announced and streamed oversized responses are rejected", arguments: [true, false])
    func responseBound(announced: Bool) async throws {
        try await withAccountHTTPFixture(.response(status: 200, mime: "application/json", length: announced ? 33 : nil, body: Data(repeating: 65, count: 33))) { fixture in
            await #expect(throws: NativeAccountError.responseTooLarge) { try await fixture.result() }
        }
    }

    @Test("successful non-JSON replies cannot become account data")
    func rejectsHTML() async throws {
        try await withAccountHTTPFixture(.response(status: 200, mime: "text/html", length: nil, body: Data("<html>login</html>".utf8))) { fixture in
            await #expect(throws: NativeAccountError.invalidResponse) { try await fixture.result() }
        }
    }

    @Test("error status remains a bounded transport result regardless of body MIME")
    func errorStatus() async throws {
        try await withAccountHTTPFixture(.response(status: 404, mime: "text/html", length: nil, body: Data("disabled".utf8))) { fixture in
            let response = try await fixture.result()
            #expect(response.status == 404)
            #expect(response.body == Data("disabled".utf8))
        }
    }

    @Test("redirect responses are rejected by the URLSession delegate")
    func redirect() async throws {
        try await withAccountHTTPFixture(.redirect) { fixture in
            await #expect(throws: NativeAccountError.redirectRejected) { try await fixture.result() }
        }
    }

    @Test("cancellation stops the owned URLSession task and completes within a bound")
    func cancellation() async throws {
        try await withAccountHTTPFixture(.held) { fixture in
            try await accountHTTPWait { fixture.state.request != nil }
            fixture.cancel()
            await #expect(throws: NativeAccountError.cancelled) { try await fixture.result() }
            try await accountHTTPWait { fixture.state.stopped }
        }
    }
}

private enum AccountHTTPBehaviour: Sendable {
    case response(status: Int, mime: String, length: Int?, body: Data)
    case redirect
    case held
}

private func withAccountHTTPFixture(
    _ behaviour: AccountHTTPBehaviour,
    body: (AccountHTTPFixture) async throws -> Void
) async throws {
    let fixture = try AccountHTTPFixture(behaviour)
    do {
        try await body(fixture)
        try await fixture.cleanup()
    } catch {
        try? await fixture.cleanup()
        throw error
    }
}

private final class AccountHTTPFixture: Sendable {
    let state: AccountHTTPState
    private let url: URL
    private let task: Task<Void, Never>

    init(_ behaviour: AccountHTTPBehaviour) throws {
        let origin = URL(string: "https://native-account-transport.example.test")!
        let configuration = try NativeAccountConfiguration(
            origin: origin, issuer: origin, resource: origin.appendingPathComponent("api/native/v1"),
            authorizationEndpoint: origin.appendingPathComponent("authorize"), tokenEndpoint: origin.appendingPathComponent("token"),
            revocationEndpoint: nil, redirectURI: URL(string: "https://callback.example.test/native")!,
            clientID: "fixture-client", environmentID: "fixture", scopes: ["licence:read"],
            maximumAccessLifetime: 60, maximumRefreshLifetime: 120, authorizationLifetime: 60, requestTimeout: 2,
            credentialService: "fixture-only.account.transport", credentialAccount: "fixture"
        )
        let url = origin.appendingPathComponent(UUID().uuidString)
        let request = try NativeAccountHTTPRequest(configuration: configuration, url: url, method: "GET",
            headers: ["Accept": "application/json"], body: nil, maximumResponseBytes: 32)
        let state = AccountHTTPState(behaviour)
        self.state = state
        self.url = url
        AccountHTTPProtocol.registry.insert(state, for: url)
        let transport = NativeAccountURLSessionTransport {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [AccountHTTPProtocol.self]
            return configuration
        }
        task = Task {
            do { state.complete(.success(try await transport.send(request))) }
            catch { state.complete(.failure(error)) }
        }
    }

    func cancel() { task.cancel() }

    func result() async throws -> NativeAccountHTTPResponse {
        try await accountHTTPWait { state.result != nil }
        return try #require(state.result).get()
    }

    func cleanup() async throws {
        task.cancel()
        defer { AccountHTTPProtocol.registry.remove(url) }
        try await accountHTTPWait { state.result != nil }
    }
}

private final class AccountHTTPState: @unchecked Sendable {
    let behaviour: AccountHTTPBehaviour
    private let lock = NSLock()
    private var observedRequest: URLRequest?
    private var didStop = false
    private var completion: Result<NativeAccountHTTPResponse, Error>?
    init(_ behaviour: AccountHTTPBehaviour) { self.behaviour = behaviour }
    var request: URLRequest? { lock.withLock { observedRequest } }
    var stopped: Bool { lock.withLock { didStop } }
    var result: Result<NativeAccountHTTPResponse, Error>? { lock.withLock { completion } }
    func started(_ request: URLRequest) { lock.withLock { observedRequest = request } }
    func stop() { lock.withLock { didStop = true } }
    func complete(_ result: Result<NativeAccountHTTPResponse, Error>) { lock.withLock { completion = result } }
}

private final class AccountHTTPRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var states: [URL: AccountHTTPState] = [:]
    func insert(_ state: AccountHTTPState, for url: URL) { lock.withLock { states[url] = state } }
    func state(for url: URL?) -> AccountHTTPState? {
        guard let url else { return nil }
        return lock.withLock { states[url] }
    }
    func remove(_ url: URL) { _ = lock.withLock { states.removeValue(forKey: url) } }
}

private final class AccountHTTPProtocol: URLProtocol, @unchecked Sendable {
    static let registry = AccountHTTPRegistry()
    override class func canInit(with request: URLRequest) -> Bool {
        // Intercept the entire fixture host, including a missing registry entry:
        // no failed assertion may accidentally fall through to the network.
        request.url?.host == "native-account-transport.example.test"
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let state = Self.registry.state(for: request.url), let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.resourceUnavailable))
            return
        }
        state.started(request)
        switch state.behaviour {
        case .held: return
        case .redirect:
            let target = url.deletingLastPathComponent().appendingPathComponent("redirect-target")
            let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: "HTTP/1.1",
                headerFields: ["Location": target.absoluteString])!
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
        case .response(let status, let mime, let length, let body):
            var headers = ["Content-Type": mime]
            if let length { headers["Content-Length"] = String(length) }
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() { Self.registry.state(for: request.url)?.stop() }
}

private func accountHTTPWait(_ predicate: @Sendable () -> Bool) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(3))
    while clock.now < deadline {
        if predicate() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
    throw AccountHTTPFixtureTimeout()
}
private struct AccountHTTPFixtureTimeout: Error {}
