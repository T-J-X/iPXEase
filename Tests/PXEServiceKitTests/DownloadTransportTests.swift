import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Bounded HTTPS download transport", .serialized)
struct DownloadTransportTests {
    @Test("an exact response streams to a private file and records a strong validator")
    func exactResponse() async throws {
        let fixture = try TransportFixture()
        defer { fixture.cleanup() }
        let bytes = Data("verified-transport".utf8)
        ScriptedURLProtocol.install(.response(
            status: 200,
            headers: [
                "Content-Length": "\(bytes.count)",
                "ETag": "\"fixture-v1\"",
                "Last-Modified": "Wed, 29 Jul 2026 12:00:00 GMT",
            ],
            chunks: [bytes.prefix(5), bytes.dropFirst(5)].map(Data.init)
        ))

        let result = try await fixture.transport.transfer(fixture.request(expectedByteCount: bytes.count)) { _ in }

        #expect(try Data(contentsOf: fixture.destination) == bytes)
        #expect(result.totalByteCount == Int64(bytes.count))
        #expect(result.strongETag == "\"fixture-v1\"")
        #expect(result.lastModified == "Wed, 29 Jul 2026 12:00:00 GMT")
        #expect(ScriptedURLProtocol.requests().first?.value(forHTTPHeaderField: "Accept-Encoding") == "identity")
    }

    @Test("oversized and truncated bodies fail without being reported complete")
    func bodyBounds() async throws {
        let oversized = try TransportFixture()
        defer { oversized.cleanup() }
        ScriptedURLProtocol.install(.response(
            status: 200,
            headers: ["Content-Length": "4"],
            chunks: [Data("12345".utf8)]
        ))
        await #expect(throws: DownloadTransportError.responseTooLarge) {
            try await oversized.transport.transfer(oversized.request(expectedByteCount: 4)) { _ in }
        }

        let truncated = try TransportFixture()
        defer { truncated.cleanup() }
        ScriptedURLProtocol.install(.response(
            status: 200,
            headers: ["Content-Length": "4"],
            chunks: [Data("12".utf8)]
        ))
        await #expect(throws: DownloadTransportError.incomplete(expected: 4, actual: 2)) {
            try await truncated.transport.transfer(truncated.request(expectedByteCount: 4)) { _ in }
        }
    }

    @Test("resume sends Range and If-Range and appends only a matching representation")
    func exactResume() async throws {
        let fixture = try TransportFixture()
        defer { fixture.cleanup() }
        let bytes = Data("0123456789".utf8)
        try Data(bytes.prefix(4)).write(to: fixture.destination)
        ScriptedURLProtocol.install(.response(
            status: 206,
            headers: [
                "Content-Length": "6",
                "Content-Range": "bytes 4-9/10",
                "ETag": "\"fixture-v1\"",
            ],
            chunks: [Data(bytes.dropFirst(4))]
        ))

        let result = try await fixture.transport.transfer(fixture.request(
            expectedByteCount: bytes.count,
            resumeOffset: 4,
            etag: "\"fixture-v1\""
        )) { _ in }
        let request = try #require(ScriptedURLProtocol.requests().first)

        #expect(request.value(forHTTPHeaderField: "Range") == "bytes=4-")
        #expect(request.value(forHTTPHeaderField: "If-Range") == "\"fixture-v1\"")
        #expect(result.totalByteCount == 10)
        #expect(try Data(contentsOf: fixture.destination) == bytes)
    }

    @Test("a changed resume validator requires a clean restart")
    func changedValidator() async throws {
        let fixture = try TransportFixture()
        defer { fixture.cleanup() }
        try Data("0123".utf8).write(to: fixture.destination)
        ScriptedURLProtocol.install(.response(
            status: 206,
            headers: [
                "Content-Length": "6",
                "Content-Range": "bytes 4-9/10",
                "ETag": "\"fixture-v2\"",
            ],
            chunks: []
        ))

        await #expect(throws: DownloadTransportError.restartRequired) {
            try await fixture.transport.transfer(fixture.request(
                expectedByteCount: 10,
                resumeOffset: 4,
                etag: "\"fixture-v1\""
            )) { _ in }
        }
        #expect(try Data(contentsOf: fixture.destination) == Data("0123".utf8))
    }

    @Test("TLS failure and a source outside the host policy fail closed")
    func tlsAndHostPolicy() async throws {
        let fixture = try TransportFixture()
        defer { fixture.cleanup() }
        ScriptedURLProtocol.install(.failure(URLError(.secureConnectionFailed)))
        await #expect(throws: URLError.self) {
            try await fixture.transport.transfer(fixture.request(expectedByteCount: 4)) { _ in }
        }

        var rejected = fixture.request(expectedByteCount: 4)
        rejected.allowedRedirectHosts = ["other.example"]
        await #expect(throws: DownloadTransportError.self) {
            try await fixture.transport.transfer(rejected) { _ in }
        }
    }

    @Test("transfer request validation rejects malformed and boundary-unsafe inputs")
    func transportRequestValidation() throws {
        let fixture = try TransportFixture()
        defer { fixture.cleanup() }
        let destination = fixture.destination
        #expect(throws: DownloadTransportError.self) {
            try DownloadTransferRequest(
                sourceURL: URL(string: "http://downloads.example/image.iso")!,
                allowedRedirectHosts: ["downloads.example"],
                destinationURL: destination,
                expectedByteCount: 4
            ).validate()
        }
        #expect(throws: DownloadTransportError.self) {
            try DownloadTransferRequest(
                sourceURL: URL(string: "https://downloads.example/image.iso")!,
                allowedRedirectHosts: [],
                destinationURL: destination,
                expectedByteCount: 4
            ).validate()
        }
        #expect(throws: DownloadTransportError.self) {
            try DownloadTransferRequest(
                sourceURL: try #require(URL(string: "https://bad_host.example/image.iso")),
                allowedRedirectHosts: ["downloads.example"],
                destinationURL: destination,
                expectedByteCount: 4
            ).validate()
        }
        #expect(throws: DownloadTransportError.self) {
            try DownloadTransferRequest(
                sourceURL: URL(string: "https://downloads.example/image.iso")!,
                allowedRedirectHosts: Set((0..<17).map { "host\($0).example" }),
                destinationURL: destination,
                expectedByteCount: 4
            ).validate()
        }
        #expect(throws: DownloadTransportError.self) {
            try DownloadTransferRequest(
                sourceURL: URL(string: "https://downloads.example/image.iso")!,
                allowedRedirectHosts: ["downloads.example"],
                destinationURL: destination,
                expectedByteCount: 0
            ).validate()
        }
        #expect(throws: DownloadTransportError.self) {
            try DownloadTransferRequest(
                sourceURL: URL(string: "https://downloads.example/image.iso")!,
                allowedRedirectHosts: ["downloads.example"],
                destinationURL: destination,
                expectedByteCount: 4,
                resumeOffset: 4
            ).validate()
        }
        #expect(throws: DownloadTransportError.self) {
            try DownloadTransferRequest(
                sourceURL: URL(string: "https://downloads.example/image.iso")!,
                allowedRedirectHosts: ["downloads.example"],
                destinationURL: destination,
                expectedByteCount: 4,
                resumeOffset: 2,
                strongETag: "W/\"weak\""
            ).validate()
        }
        #expect(throws: DownloadTransportError.self) {
            try DownloadTransferRequest(
                sourceURL: URL(string: "https://downloads.example/image.iso")!,
                allowedRedirectHosts: ["downloads.example"],
                destinationURL: destination,
                expectedByteCount: 4,
                resumeOffset: 0,
                maximumRedirects: 9
            ).validate()
        }
        #expect(throws: DownloadTransportError.self) {
            try DownloadTransferRequest(
                sourceURL: URL(string: "https://downloads.example/image.iso")!,
                allowedRedirectHosts: ["downloads.example"],
                destinationURL: URL(string: "/tmp/transfer.part")!,
                expectedByteCount: 4
            ).validate()
        }
        #expect(throws: DownloadTransportError.self) {
            try DownloadTransferRequest(
                sourceURL: URL(string: "https://downloads.example/image.iso?ref=1#fragment")!,
                allowedRedirectHosts: ["downloads.example"],
                destinationURL: destination,
                expectedByteCount: 4
            ).validate()
        }
    }

    @Test("strong ETag validation rejects malformed validators and accepts valid ones")
    func strongETagValidation() {
        #expect(!DownloadTransferRequest.isStrongETag("weak"))
        #expect(!DownloadTransferRequest.isStrongETag("\"weak\" "))
        #expect(!DownloadTransferRequest.isStrongETag("\"\""))
        #expect(!DownloadTransferRequest.isStrongETag("W/\"tag\""))
        #expect(!DownloadTransferRequest.isStrongETag("\"bad\"quote\""))
        #expect(!DownloadTransferRequest.isStrongETag("\"back\\slash\""))
        #expect(!DownloadTransferRequest.isStrongETag("\"control\u{0009}tab\""))
        #expect(!DownloadTransferRequest.isStrongETag("\"space inside\""))
        #expect(!DownloadTransferRequest.isStrongETag("\"\(String(repeating: "a", count: 2_000))\""))
        #expect(DownloadTransferRequest.isStrongETag("\"good-ETag-123\""))
    }

    @Test("a redirect outside the provider allowlist is rejected before follow-up")
    func redirectPolicy() async throws {
        let fixture = try TransportFixture()
        defer { fixture.cleanup() }
        ScriptedURLProtocol.install(.redirect(URL(string: "https://untrusted.example/image.iso")!))

        await #expect(throws: DownloadTransportError.redirectRejected) {
            try await fixture.transport.transfer(fixture.request(expectedByteCount: 4)) { _ in }
        }
    }

    @Test("task cancellation closes an in-flight production transfer")
    func cancellation() async throws {
        let fixture = try TransportFixture()
        defer { fixture.cleanup() }
        ScriptedURLProtocol.install(.pending)
        let transfer = Task {
            try await fixture.transport.transfer(fixture.request(expectedByteCount: 4)) { _ in }
        }
        for _ in 0..<100 where ScriptedURLProtocol.requests().isEmpty {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(!ScriptedURLProtocol.requests().isEmpty)
        transfer.cancel()

        await #expect(throws: DownloadTransportError.cancelled) {
            try await transfer.value
        }

        let cancelledBeforeStart = try TransportFixture()
        defer { cancelledBeforeStart.cleanup() }
        ScriptedURLProtocol.install(.pending)
        let immediate = Task {
            try await cancelledBeforeStart.transport.transfer(
                cancelledBeforeStart.request(expectedByteCount: 4)
            ) { _ in }
        }
        immediate.cancel()
        await #expect(throws: DownloadTransportError.cancelled) {
            try await immediate.value
        }
    }
}

private struct TransportFixture {
    let root: URL
    let destination: URL
    let transport: URLSessionDownloadTransport

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PXETransportTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        destination = root.appendingPathComponent("transfer.part")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ScriptedURLProtocol.self]
        transport = URLSessionDownloadTransport(configuration: configuration)
    }

    func request(expectedByteCount: Int, resumeOffset: Int = 0, etag: String? = nil) -> DownloadTransferRequest {
        DownloadTransferRequest(
            sourceURL: URL(string: "https://downloads.example/image.iso")!,
            allowedRedirectHosts: ["downloads.example"],
            destinationURL: destination,
            expectedByteCount: Int64(expectedByteCount),
            resumeOffset: Int64(resumeOffset),
            strongETag: etag
        )
    }

    func cleanup() { try? FileManager.default.removeItem(at: root) }
}

private final class ScriptedURLProtocol: URLProtocol, @unchecked Sendable {
    enum Outcome: @unchecked Sendable {
        case response(status: Int, headers: [String: String], chunks: [Data])
        case failure(any Error)
        case redirect(URL)
        case pending
    }

    private final class Registry: @unchecked Sendable {
        let lock = NSLock()
        var outcomes: [Outcome] = []
        var observed: [URLRequest] = []
    }

    private static let registry = Registry()

    static func install(_ outcome: Outcome) {
        registry.lock.withLock {
            registry.outcomes = [outcome]
            registry.observed = []
        }
    }

    static func requests() -> [URLRequest] {
        registry.lock.withLock { registry.observed }
    }

    override class func canInit(with _: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let outcome = Self.registry.lock.withLock { () -> Outcome? in
            Self.registry.observed.append(request)
            return Self.registry.outcomes.isEmpty ? nil : Self.registry.outcomes.removeFirst()
        }
        guard let outcome else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }
        switch outcome {
        case .pending:
            return
        case .failure(let error):
            client?.urlProtocol(self, didFailWithError: error)
        case .redirect(let destination):
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 302,
                httpVersion: "HTTP/1.1",
                headerFields: ["Location": destination.absoluteString]
            )!
            client?.urlProtocol(
                self,
                wasRedirectedTo: URLRequest(url: destination),
                redirectResponse: response
            )
        case .response(let status, let headers, let chunks):
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: status,
                httpVersion: "HTTP/1.1",
                headerFields: headers
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            for chunk in chunks { client?.urlProtocol(self, didLoad: chunk) }
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}
