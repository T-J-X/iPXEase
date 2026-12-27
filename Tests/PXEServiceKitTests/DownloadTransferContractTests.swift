import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import PXEServiceKit

@Suite("Managed download staging files")
struct DownloadDestinationTests {
    @Test("a new private destination, empty mirror retry and exact offset append all work")
    func privateCreationAndResume() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("transfer.part")
        try open(url).close()
        let mode = try permissions(url)
        #expect(mode & 0o077 == 0)
        let retry = try open(url)
        try retry.write(contentsOf: Data("test".utf8))
        try retry.close()
        let resumed = try open(url, offset: 4)
        #expect(try resumed.offset() == 4)
        try resumed.write(contentsOf: Data("done".utf8))
        try resumed.close()
        #expect(try Data(contentsOf: url) == Data("testdone".utf8))
        #expect(try permissions(url) == mode)
    }

    @Test("a missing resume target is rejected without creating an empty file")
    func missingResumeTarget() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("absent.part")
        #expect(throws: DownloadTransportError.unsafeDestination) { try open(url, offset: 4).close() }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("a stale regular file or a mismatched resume offset preserves contents and permissions")
    func staleDestinationPreserved() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("stale.part")
        let bytes = Data("safe".utf8)
        try bytes.write(to: url)
        // Use a distinct mode so a mistaken permission reset is observable.
        try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: url.path)
        let mode = try permissions(url)
        for offset: Int64 in [3, 5, 0] {
            #expect(throws: DownloadTransportError.unsafeDestination) { try open(url, offset: offset).close() }
            #expect(try Data(contentsOf: url) == bytes)
            #expect(try permissions(url) == mode)
        }
    }

    @Test("linked destinations never truncate or mutate the file they reference")
    func linkedDestinationPreserved() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let original = root.appendingPathComponent("unchanged.txt")
        let symbolic = root.appendingPathComponent("symbolic.part")
        let linked = root.appendingPathComponent("linked.part")
        let bytes = Data("safe".utf8)
        try bytes.write(to: original)
        let mode = try permissions(original)
        try FileManager.default.createSymbolicLink(at: symbolic, withDestinationURL: original)
        #expect(throws: DownloadTransportError.unsafeDestination) { try open(symbolic, offset: 4).close() }
        try FileManager.default.linkItem(at: original, to: linked)
        for offset: Int64 in [4, 0] {
            #expect(throws: DownloadTransportError.unsafeDestination) { try open(linked, offset: offset).close() }
            #expect(try Data(contentsOf: original) == bytes)
            #expect(try permissions(original) == mode)
        }
    }

    @Test("invalid requests create no destination and a directory is never a transfer target")
    func invalidBeforeCreation() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("invalid.part")
        var request = DownloadTransferRequest(
            sourceURL: URL(string: "https://downloads.example/test.iso")!,
            allowedRedirectHosts: ["downloads.example"], destinationURL: url, expectedByteCount: 0
        )
        #expect(throws: DownloadTransportError.self) {
            try URLSessionDownloadTransport.openDestination(request).close()
        }
        #expect(!FileManager.default.fileExists(atPath: url.path))
        request.expectedByteCount = 8
        request.destinationURL = root
        #expect(throws: DownloadTransportError.unsafeDestination) {
            try URLSessionDownloadTransport.openDestination(request).close()
        }
    }

    private func temporaryRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        return root
    }

    private func permissions(_ url: URL) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return try #require(attributes[.posixPermissions] as? NSNumber).intValue
    }

    private func open(_ destination: URL, offset: Int64 = 0) throws -> FileHandle {
        let request = DownloadTransferRequest(
            sourceURL: URL(string: "https://downloads.example/test.iso")!,
            allowedRedirectHosts: ["downloads.example"],
            destinationURL: destination,
            expectedByteCount: 8,
            resumeOffset: offset,
            strongETag: offset == 0 ? nil : "\"fixture-v1\""
        )
        return try URLSessionDownloadTransport.openDestination(request)
    }
}

@Suite("HTTP download validators")
struct DownloadValidatorTests {
    @Test("a range reply must describe every remaining byte using unsigned decimal offsets")
    func exactContentRange() {
        var request = DownloadTransferRequest(
            sourceURL: URL(string: "https://downloads.example/test.iso")!,
            allowedRedirectHosts: ["downloads.example"],
            destinationURL: URL(fileURLWithPath: "/metadata-only/unused.part", isDirectory: false),
            expectedByteCount: 10, resumeOffset: 4, strongETag: "\"v1\""
        )
        #expect(request.matchesContentRange("bytes 4-9/10"))
        #expect(request.matchesContentRange("bytes 04-09/010"))
        for range in [
            "bytes +4-9/10", "bytes 4-+9/10", "bytes 4-9/+10", "bytes 3-9/10",
            "bytes 4-8/10", "bytes 4-9/11", "bytes 4-9/*", "bytes -9/10", "bytes 4-/10",
            "bytes 4-9/10/2", "bytes 4-9/9223372036854775808", "bytes 4-9/10\n"
        ] {
            #expect(!request.matchesContentRange(range))
        }
        request.expectedByteCount = .max
        request.resumeOffset = .max - 1
        #expect(request.matchesContentRange("bytes 9223372036854775806-9223372036854775806/9223372036854775807"))
    }

    @Test("a strong validator is exactly one bounded opaque entity tag")
    func strongEntityTags() {
        let valid = [
            "\"\"", "\"mirror-v1\"", "\"a,b\"", "\"W/inside\"", "\"a\\b\"", "\"café\"",
            "\"" + String(repeating: "x", count: 510) + "\"",
            "\"" + String(repeating: "é", count: 255) + "\"",
        ]
        for tag in valid {
            #expect(DownloadTransferRequest.isStrongETag(tag))
        }
        let invalid = [
            "", "\"", "*", "W/\"weak\"", "w/\"weak\"", "unquoted", "\"two words\"",
            "\"left\", \"right\"", "\"embedded\"quote\"", "\"a\rb\"", "\"a\nb\"", "\"a\tb\"", "\"a\0b\"",
            "\"" + String(repeating: "x", count: 511) + "\"",
            "\"" + String(repeating: "é", count: 256) + "\"",
        ]
        for tag in invalid {
            #expect(!DownloadTransferRequest.isStrongETag(tag))
        }
        for ascii in 0...127 {
            let tag = "\"" + String(UnicodeScalar(ascii)!) + "\""
            let allowed = ascii == 0x21 || (0x23...0x7E).contains(ascii)
            #expect(DownloadTransferRequest.isStrongETag(tag) == allowed, "ASCII value \(ascii)")
        }
    }

    @Test("range requests reject ambiguous validators before any transfer")
    func resumeRequestValidation() throws {
        var request = DownloadTransferRequest(
            sourceURL: URL(string: "https://downloads.example/test.iso")!,
            allowedRedirectHosts: ["downloads.example"],
            destinationURL: URL(fileURLWithPath: "/metadata-only/test.part", isDirectory: false),
            expectedByteCount: 8,
            resumeOffset: 4,
            strongETag: "\"v1\""
        )
        try request.validate()
        for tag in [nil, "\"", "W/\"weak\"", "\"first\", \"second\"", "\"line\nbreak\""] as [String?] {
            request.strongETag = tag
            #expect(throws: DownloadTransportError.self) { try request.validate() }
        }
        request.resumeOffset = 0
        request.strongETag = nil
        try request.validate()
    }

    @Test("a resumed representation requires the same strong tag bytes")
    func exactResumeETag() {
        let composed = "\"caf\u{E9}\""
        let decomposed = "\"cafe\u{301}\""
        var request = DownloadTransferRequest(
            sourceURL: URL(string: "https://downloads.example/test.iso")!,
            allowedRedirectHosts: ["downloads.example"],
            destinationURL: URL(fileURLWithPath: "/metadata-only/test.part", isDirectory: false),
            expectedByteCount: 8,
            resumeOffset: 4,
            strongETag: composed
        )
        #expect(request.matchesResumeETag(composed))
        #expect(!request.matchesResumeETag(decomposed))
        #expect(!request.matchesResumeETag("\"other\""))
        request.strongETag = decomposed
        #expect(request.matchesResumeETag(decomposed))
        #expect(!request.matchesResumeETag(composed))
        request.strongETag = nil
        #expect(!request.matchesResumeETag("\"\""))
    }
}

@Suite("Download redirect metadata")
struct DownloadRedirectMetadataTests {
    @Test("optional response metadata stays within the catalog limits")
    func optionalLastModified() {
        var result = DownloadTransferResult(
            finalURL: URL(string: "https://downloads.example/image.iso")!,
            totalByteCount: 8, strongETag: nil, lastModified: nil
        )
        for header in [nil, "", " \t ", "line\nbreak", "a\0b", String(repeating: "é", count: 65)] as [String?] {
            result.lastModified = header
            #expect(result.lastModifiedForCatalog == nil)
        }
        for header in ["Wed, 29 Jul 2026 12:00:00 GMT", String(repeating: "x", count: 128)] {
            result.lastModified = header
            #expect(result.lastModifiedForCatalog == header)
        }
    }

    @Test("transient redirect queries stay in the transport and out of bounded catalog metadata")
    func catalogRedirectURL() {
        let path = "https://downloads.example:8443/files/image%3F1.iso"
        let final = URL(string: path + "?reference=" + String(repeating: "x", count: 2_048))!
        var result = DownloadTransferResult(
            finalURL: final, totalByteCount: 8, strongETag: nil, lastModified: nil
        )
        #expect(result.finalURL == final)
        #expect(result.resolvedURLForCatalog == URL(string: path))
        result.finalURL = URL(string: path)!
        #expect(result.resolvedURLForCatalog == result.finalURL)

        // The existing job validator must still see disallowed fields.
        result.finalURL = URL(string: "https://user@downloads.example/image.iso?test=1#section")!
        #expect(result.resolvedURLForCatalog.user == "user")
        #expect(result.resolvedURLForCatalog.fragment == "section")
    }
}

@Suite("Resumable download checkpoints")
struct DownloadCheckpointTests {
    @Test("only a resumed request sends the byte range and its validator")
    func transferHeaders() throws {
        var request = makeRequest()
        try request.validate()
        let initial = URLSessionDownloadTransport.initialRequest(for: request)
        #expect(initial.url == request.sourceURL)
        #expect(initial.httpMethod == "GET")
        #expect(initial.value(forHTTPHeaderField: "User-Agent") == "IPXease")
        #expect(initial.value(forHTTPHeaderField: "Accept-Encoding") == "identity")
        #expect(initial.value(forHTTPHeaderField: "Range") == nil)
        #expect(initial.value(forHTTPHeaderField: "If-Range") == nil)

        request.resumeOffset = 3
        request.strongETag = "\"current\""
        try request.validate()
        let resumed = URLSessionDownloadTransport.initialRequest(for: request)
        #expect(resumed.url == request.sourceURL)
        #expect(resumed.value(forHTTPHeaderField: "Accept-Encoding") == "identity")
        #expect(resumed.value(forHTTPHeaderField: "Range") == "bytes=3-")
        #expect(resumed.value(forHTTPHeaderField: "If-Range") == request.strongETag)
    }

    @Test("only a direct identity representation can establish a checkpoint")
    func directIdentity() {
        var request = makeRequest()
        let url = request.sourceURL
        #expect(request.allowsCheckpoint(finalURL: url, redirectCount: 0, contentEncoding: nil))
        #expect(request.allowsCheckpoint(finalURL: url, redirectCount: 0, contentEncoding: "Identity"))
        #expect(!request.allowsCheckpoint(finalURL: url, redirectCount: 1, contentEncoding: nil))
        #expect(!request.allowsCheckpoint(finalURL: url, redirectCount: 0, contentEncoding: "gzip"))
        #expect(!request.allowsCheckpoint(finalURL: url.appendingPathComponent("other"), redirectCount: 0, contentEncoding: nil))
        request.sourceURL = URL(string: "https://downloads.example/test.iso?temporary=1")!
        #expect(!request.allowsCheckpoint(finalURL: request.sourceURL, redirectCount: 0, contentEncoding: nil))
    }

    @Test("the first partial write establishes an attempt and only matching prefixes advance it")
    func partialCheckpoint() throws {
        let request = makeRequest()
        let eventID = UUID()
        let attempt = DownloadTransferAttempt(eventID: eventID, request: request)
        #expect(try !attempt.write(0, strongETag: "\"v1\"") {})
        #expect(try !attempt.write(1, strongETag: "W/\"v1\"") {})
        #expect(attempt.checkpoint == nil)
        #expect(try attempt.write(1, strongETag: "\"v1\"") {})
        #expect(try !attempt.write(3, strongETag: "\"v1\"") {})
        #expect(try !attempt.write(2, strongETag: "\"v1\"") {})
        #expect(try !attempt.write(4, strongETag: "\"v2\"") {})
        #expect(try !attempt.write(8, strongETag: "\"v1\"") {})
        #expect(attempt.checkpoint?.eventID == eventID)
        #expect(attempt.checkpoint?.byteCount == 3)
        #expect(attempt.checkpoint?.strongETag == "\"v1\"")

        var resumed = request
        resumed.resumeOffset = 3
        resumed.strongETag = "\"v1\""
        let next = DownloadTransferAttempt(eventID: UUID(), request: resumed)
        #expect(try !next.write(3, strongETag: "\"v1\"") {})
        #expect(try !next.write(4, strongETag: "\"v2\"") {})
        #expect(next.checkpoint == nil)
        #expect(try next.write(4, strongETag: "\"v1\"") {})
    }

    @Test("a rejected control releases the writer and a committed stop refuses late writes")
    func controlFence() throws {
        let attempt = DownloadTransferAttempt(eventID: UUID(), request: makeRequest())
        var written: [Int64] = []
        attempt.beginControl()
        attempt.endControl(committed: false)
        #expect(try attempt.write(1, strongETag: "\"v1\"") { written.append(1) })
        attempt.beginControl()
        attempt.endControl(committed: true)
        #expect(throws: DownloadTransportError.cancelled) {
            try attempt.write(2, strongETag: "\"v1\"") { written.append(2) }
        }
        #expect(written == [1])
        #expect(attempt.checkpoint?.byteCount == 1)
    }

    @Test("pending operator controls hold a later write until the catalog decides",
          arguments: [true, false])
    func controlDuringWrite(committed: Bool) throws {
        let attempt = DownloadTransferAttempt(eventID: UUID(), request: makeRequest())
        let arrived = DispatchSemaphore(value: 0)
        let wrote = DispatchSemaphore(value: 0)
        let cancelled = DispatchSemaphore(value: 0)
        let returned = DispatchSemaphore(value: 0)
        attempt.beginControl()
        DispatchQueue.global().async {
            arrived.signal()
            defer { returned.signal() }
            do {
                _ = try attempt.write(3, strongETag: "\"v1\"") { wrote.signal() }
            } catch DownloadTransportError.cancelled {
                cancelled.signal()
            } catch {
                Issue.record(error)
            }
        }
        let began = arrived.wait(timeout: .now() + 5)
        #expect(began == .success)
        #expect(wrote.wait(timeout: .now() + 0.05) == .timedOut)
        #expect(attempt.checkpoint == nil)
        attempt.endControl(committed: committed)
        try #require(returned.wait(timeout: .now() + 5) == .success)
        #expect(cancelled.wait(timeout: .now()) == (committed ? .success : .timedOut))
        #expect(wrote.wait(timeout: .now()) == (committed ? .timedOut : .success))
        #expect(attempt.checkpoint?.byteCount == (committed ? nil : 3))
    }

    @Test("an in-flight successful write finishes before control sees its checkpoint")
    func writingDuringControl() throws {
        let attempt = DownloadTransferAttempt(eventID: UUID(), request: makeRequest())
        let writing = DispatchSemaphore(value: 0)
        let canFinish = DispatchSemaphore(value: 0)
        let requested = DispatchSemaphore(value: 0)
        let observing = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            do {
                _ = try attempt.write(3, strongETag: "\"v1\"") {
                    writing.signal()
                    #expect(canFinish.wait(timeout: .now() + 10) == .success)
                }
            } catch {
                Issue.record(error)
            }
        }
        defer { canFinish.signal() }
        try #require(writing.wait(timeout: .now() + 5) == .success)
        DispatchQueue.global().async {
            requested.signal()
            attempt.beginControl()
            observing.signal()
        }
        #expect(requested.wait(timeout: .now() + 5) == .success)
        #expect(observing.wait(timeout: .now() + 0.05) == .timedOut)
        canFinish.signal()
        try #require(observing.wait(timeout: .now() + 5) == .success)
        #expect(attempt.checkpoint?.byteCount == 3)
        attempt.endControl(committed: true)
    }

    private func makeRequest() -> DownloadTransferRequest {
        DownloadTransferRequest(
            sourceURL: URL(string: "https://downloads.example/test.iso")!,
            allowedRedirectHosts: ["downloads.example"],
            destinationURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
            expectedByteCount: 8
        )
    }
}
