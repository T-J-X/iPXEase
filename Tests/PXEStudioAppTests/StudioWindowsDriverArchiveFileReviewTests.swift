import CryptoKit
import Darwin
import Foundation
import PXEServiceKit
import Testing
@testable import PXEStudioApp

@Suite("Windows driver archive selected-file review")
struct StudioWindowsDriverArchiveFileReviewTests {
    private static let formats: [WindowsDriverArchiveFormat] = [.zip, .cab]

    @Test("opaque review retains exact source bytes without asserting archive validity", arguments: StudioWindowsDriverArchiveFileReviewTests.formats)
    func exactOpaqueReview(_ format: WindowsDriverArchiveFormat) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        // Intentionally not a valid ZIP or CAB. Parsing belongs to the service
        // and independently authenticated worker, not this selected-file review.
        let bytes = Data("INERT SYNTHETIC SOURCE; NOT A DRIVER ARCHIVE".utf8)
        let url = try fixture.write(bytes)
        try FileManager.default.setAttributes([.posixPermissions: 0o400], ofItemAtPath: url.path)
        var grant: StudioWindowsServicingSourceGrant? = .init(url: url)
        weak var retainedGrant = grant
        let review = try await StudioWindowsServicingReviewFiles.readArchive(
            grant: try #require(grant), format: format
        )
        grant = nil
        defer { review.grant.close() }

        #expect(retainedGrant != nil)
        #expect(review.grant === retainedGrant)
        #expect(review.url == url)
        #expect(review.format == format)
        #expect(review.byteCount == Int64(bytes.count))
        #expect(review.sha256 == Self.digest(bytes))
        #expect(review.summary.first == "Selected \(format.rawValue.uppercased()) source: \(bytes.count) bytes.")
        #expect(review.summary.contains("SHA-256 binds the selected bytes; archive structure and extraction remain unchecked."))
        #expect(review.summary.contains("Driver trust and hardware compatibility require independent checks."))
        #expect(!review.grant.isClosed)
        #expect(try Data(contentsOf: url) == bytes)
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o400)
    }

    @Test("streamed digest covers every chunk and the final partial chunk", arguments: StudioWindowsDriverArchiveFileReviewTests.formats)
    func completeStreamedDigest(_ format: WindowsDriverArchiveFormat) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let bytes = Data((0..<(3 * 64 * 1_024 + 17)).map { UInt8(truncatingIfNeeded: $0) })
        let url = try fixture.write(bytes)
        let grant = StudioWindowsServicingSourceGrant(url: url)
        defer { grant.close() }
        let observed = ReadObservation()
        let review = try await StudioWindowsServicingReviewFiles.readArchiveForTesting(
            grant: grant, format: format,
            afterChunk: { count in observed.record(count) }
        )

        #expect(review.sha256 == Self.digest(bytes))
        #expect(review.byteCount == Int64(bytes.count))
        #expect(observed.counts == [65_536, 131_072, 196_608, 196_625])
        #expect(try Data(contentsOf: url) == bytes)
    }

    @Test("one-byte opaque input is within the positive source bound", arguments: StudioWindowsDriverArchiveFileReviewTests.formats)
    func minimumPositiveSize(_ format: WindowsDriverArchiveFormat) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let bytes = Data([0x00])
        let grant = StudioWindowsServicingSourceGrant(url: try fixture.write(bytes))
        defer { grant.close() }
        let review = try await StudioWindowsServicingReviewFiles.readArchive(grant: grant, format: format)
        #expect(review.byteCount == 1)
        #expect(review.sha256 == Self.digest(bytes))
    }

    @Test("empty and sparse oversized sources reject before any chunk", arguments: StudioWindowsDriverArchiveFileReviewTests.formats)
    func rejectedSizeBounds(_ format: WindowsDriverArchiveFormat) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let maximum = StudioWindowsServicingReviewFiles.maximumArchiveByteCount
        for count in [Int64(0), maximum + 1] {
            let url = try fixture.writeSparse(byteCount: count)
            let grant = StudioWindowsServicingSourceGrant(url: url)
            defer { grant.close() }
            let observed = ReadObservation()
            await #expect(throws: StudioWindowsServicingFileReviewError.invalidSize(maximum: Int(maximum))) {
                try await StudioWindowsServicingReviewFiles.readArchiveForTesting(
                    grant: grant, format: format,
                    afterChunk: { read in observed.record(read) }
                )
            }
            #expect(observed.counts.isEmpty)
            #expect(try fixture.byteCount(at: url) == count)
        }
    }

    @Test("exactly 1 GiB is admitted, then cancellation stops after its first chunk", arguments: StudioWindowsDriverArchiveFileReviewTests.formats)
    func inclusiveMaximumWithoutFullTransfer(_ format: WindowsDriverArchiveFormat) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let maximum = StudioWindowsServicingReviewFiles.maximumArchiveByteCount
        let url = try fixture.writeSparse(byteCount: maximum)
        let grant = StudioWindowsServicingSourceGrant(url: url)
        defer { grant.close() }
        let observed = ReadObservation()
        let read = Task {
            try await StudioWindowsServicingReviewFiles.readArchiveForTesting(
                grant: grant, format: format,
                afterChunk: { count in
                    observed.record(count)
                    withUnsafeCurrentTask { $0?.cancel() }
                }
            )
        }
        defer { read.cancel() }
        await #expect(throws: CancellationError.self) { try await read.value }
        #expect(observed.counts == [65_536])
        #expect(try fixture.byteCount(at: url) == maximum)
        #expect(!grant.isClosed)
    }

    enum UnsafeSource: CaseIterable, Sendable { case missing, directory, leafSymlink, parentSymlink, fifo }

    @Test("nonblocking no-follow admission rejects unsafe source paths", arguments: UnsafeSource.allCases)
    func unsafeSource(_ change: UnsafeSource) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let bytes = Data("INERT ARCHIVE FIXTURE".utf8)
        let actual = try fixture.write(bytes)
        var selected = fixture.root.appendingPathComponent("selected")
        switch change {
        case .missing: break
        case .directory:
            try FileManager.default.createDirectory(at: selected, withIntermediateDirectories: false)
        case .leafSymlink:
            try FileManager.default.createSymbolicLink(at: selected, withDestinationURL: actual)
        case .parentSymlink:
            let alias = fixture.root.appendingPathComponent("alias", isDirectory: true)
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: fixture.root)
            selected = alias.appendingPathComponent(actual.lastPathComponent)
        case .fifo:
            let created = mkfifo(selected.path, 0o600)
            try #require(created == 0)
        }
        let grant = StudioWindowsServicingSourceGrant(url: selected)
        defer { grant.close() }
        await #expect(throws: StudioWindowsServicingFileReviewError.unsafeSource) {
            try await StudioWindowsServicingReviewFiles.readArchive(grant: grant, format: .zip)
        }
        #expect(try Data(contentsOf: actual) == bytes)
    }

    enum SourceChange: CaseIterable, Sendable { case sameSizeEdit, sameBytesReplacement, permissionChange }

    @Test("full source seal rejects mutation, replacement or permission changes", arguments: SourceChange.allCases)
    func changedSource(_ change: SourceChange) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let bytes = Data("INERT ARCHIVE FIXTURE".utf8)
        let url = try fixture.write(bytes)
        let grant = StudioWindowsServicingSourceGrant(url: url)
        defer { grant.close() }
        await #expect(throws: StudioWindowsServicingFileReviewError.sourceChanged) {
            try await StudioWindowsServicingReviewFiles.readArchiveForTesting(
                grant: grant, format: .cab,
                afterRead: {
                    switch change {
                    case .sameSizeEdit:
                        var changed = bytes
                        changed[0] = UInt8(ascii: "i")
                        try changed.write(to: url)
                    case .sameBytesReplacement:
                        try FileManager.default.removeItem(at: url)
                        try bytes.write(to: url, options: [.withoutOverwriting])
                    case .permissionChange:
                        try FileManager.default.setAttributes([.posixPermissions: 0o400], ofItemAtPath: url.path)
                    }
                }
            )
        }
    }

    @Test("replacing an ancestor rejects even while the exact leaf inode remains selected")
    func changedAncestorWithSameLeaf() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let original = fixture.root.appendingPathComponent("source", isDirectory: true)
        let nested = original.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let url = nested.appendingPathComponent("archive")
        let bytes = Data("INERT ARCHIVE FIXTURE".utf8)
        try bytes.write(to: url, options: [.withoutOverwriting])
        let inode = try fixture.inode(at: url)
        let grant = StudioWindowsServicingSourceGrant(url: url)
        defer { grant.close() }
        await #expect(throws: StudioWindowsServicingFileReviewError.sourceChanged) {
            try await StudioWindowsServicingReviewFiles.readArchiveForTesting(
                grant: grant, format: .zip,
                afterRead: {
                    let moved = fixture.root.appendingPathComponent("moved", isDirectory: true)
                    try FileManager.default.moveItem(at: original, to: moved)
                    try FileManager.default.createDirectory(at: original, withIntermediateDirectories: false)
                    // Moving its parent directory retains the leaf inode and
                    // content while the earlier source ancestor is replaced.
                    try FileManager.default.moveItem(at: moved.appendingPathComponent("nested"), to: nested)
                }
            )
        }
        #expect(try fixture.inode(at: url) == inode)
        #expect(try Data(contentsOf: url) == bytes)
    }

    enum StreamChange: CaseIterable, Sendable { case growth, truncation, futureChunkEdit }

    @Test("midstream changes cannot extend hashing beyond the originally sealed size", arguments: StreamChange.allCases)
    func changedStream(_ change: StreamChange) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let bytes = Data(repeating: 0x61, count: 3 * 64 * 1_024 + 17)
        let url = try fixture.write(bytes)
        let grant = StudioWindowsServicingSourceGrant(url: url)
        defer { grant.close() }
        let observed = ReadObservation()
        await #expect(throws: StudioWindowsServicingFileReviewError.sourceChanged) {
            try await StudioWindowsServicingReviewFiles.readArchiveForTesting(
                grant: grant, format: .cab,
                afterChunk: { count in
                    observed.record(count)
                    guard count == 65_536 else { return }
                    let handle = try FileHandle(forWritingTo: url)
                    defer { try? handle.close() }
                    switch change {
                    case .growth:
                        try handle.seekToEnd()
                        try handle.write(contentsOf: Data(repeating: 0x62, count: 128 * 1_024))
                    case .truncation:
                        try handle.truncate(atOffset: 1)
                    case .futureChunkEdit:
                        try handle.seek(toOffset: 65_536)
                        try handle.write(contentsOf: Data([0x62]))
                    }
                }
            )
        }
        #expect(observed.counts.first == 65_536)
        #expect(observed.counts.allSatisfy { $0 <= Int64(bytes.count) + 1 })
    }

    @Test("closing before admission rejects and is idempotent")
    func closedBeforeRead() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let grant = StudioWindowsServicingSourceGrant(url: try fixture.write(Data([0x41])))
        grant.close()
        grant.close()
        await #expect(throws: StudioWindowsServicingFileReviewError.closedGrant) {
            try await StudioWindowsServicingReviewFiles.readArchive(grant: grant, format: .zip)
        }
    }

    @Test("closing after hashing prevents a reviewed result")
    func closedDuringRead() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let grant = StudioWindowsServicingSourceGrant(url: try fixture.write(Data([0x41])))
        defer { grant.close() }
        await #expect(throws: StudioWindowsServicingFileReviewError.closedGrant) {
            try await StudioWindowsServicingReviewFiles.readArchiveForTesting(
                grant: grant, format: .cab, afterRead: { grant.close() }
            )
        }
        #expect(grant.isClosed)
    }

    @Test("already cancelled review never reads a chunk")
    func cancelledBeforeRead() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let grant = StudioWindowsServicingSourceGrant(url: try fixture.write(Data([0x41])))
        defer { grant.close() }
        let observed = ReadObservation()
        let read = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await StudioWindowsServicingReviewFiles.readArchiveForTesting(
                grant: grant, format: .cab,
                afterChunk: { count in observed.record(count) }
            )
        }
        defer { read.cancel() }
        await #expect(throws: CancellationError.self) { try await read.value }
        #expect(observed.counts.isEmpty)
    }

    @Test("cancel and close retain physical reader ownership until its descriptor work returns")
    func physicalCancellationDrain() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let url = try fixture.write(Data(repeating: 0x41, count: 2 * 64 * 1_024))
        let grant = StudioWindowsServicingSourceGrant(url: url)
        let gate = ReaderGate()
        let read = Task {
            defer { gate.markCompleted() }
            return try await StudioWindowsServicingReviewFiles.readArchiveForTesting(
                grant: grant, format: .zip,
                afterChunk: { _ in try gate.pause() }
            )
        }
        // These execute on assertion failure too; the bounded gate cannot retain
        // a descriptor or strand a reader when the expected admission is absent.
        defer { read.cancel(); gate.release(); grant.close() }
        let entered: Bool
        do {
            entered = try await Self.waitUntil { gate.hasEntered }
        } catch {
            read.cancel(); gate.release()
            _ = try? await read.value
            throw error
        }
        guard entered else {
            read.cancel(); gate.release()
            _ = try? await read.value
            throw FixtureFailure.readerDidNotBegin
        }
        grant.close()
        read.cancel()
        #expect(grant.isClosed)
        #expect(!gate.hasCompleted)
        await #expect(throws: StudioWindowsServicingFileReviewError.closedGrant) {
            try await StudioWindowsServicingReviewFiles.readArchive(grant: grant, format: .zip)
        }
        #expect(!gate.hasCompleted)
        gate.release()
        await #expect(throws: CancellationError.self) { try await read.value }
        #expect(gate.hasCompleted)
        #expect(try fixture.byteCount(at: url) == 2 * 64 * 1_024)
    }

    private static func waitUntil(_ predicate: @escaping @Sendable () -> Bool) async throws -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(2))
        while !predicate(), clock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        return predicate()
    }

    private static func digest(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    private enum FixtureFailure: Error { case readerDidNotBegin, readerWasNotReleased }

    private final class ReadObservation: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [Int64] = []
        var counts: [Int64] { lock.withLock { values } }
        func record(_ value: Int64) { lock.withLock { values.append(value) } }
    }

    private final class ReaderGate: @unchecked Sendable {
        private let condition = NSCondition()
        private var entered = false
        private var released = false
        private var completed = false

        var hasEntered: Bool {
            condition.lock()
            defer { condition.unlock() }
            return entered
        }

        var hasCompleted: Bool {
            condition.lock()
            defer { condition.unlock() }
            return completed
        }

        func pause() throws {
            condition.lock()
            defer { condition.unlock() }
            entered = true
            condition.broadcast()
            let deadline = Date().addingTimeInterval(4)
            while !released {
                guard condition.wait(until: deadline) else { throw FixtureFailure.readerWasNotReleased }
            }
        }

        func release() {
            condition.lock()
            released = true
            condition.broadcast()
            condition.unlock()
        }

        func markCompleted() {
            condition.lock()
            completed = true
            condition.broadcast()
            condition.unlock()
        }
    }

    private struct Fixture: Sendable {
        let root: URL

        init() throws {
            // Cocoa may normalize /private/var back to the /var alias.
            // Preserve the libc physical spelling in our owned fixture only.
            let temporaryPath = FileManager.default.temporaryDirectory.path
            guard let physicalPath = Darwin.realpath(temporaryPath, nil) else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            defer { Darwin.free(physicalPath) }
            root = URL(fileURLWithPath: String(cString: physicalPath), isDirectory: true)
                .appendingPathComponent("IPXease-archive-review-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
        }

        func write(_ bytes: Data) throws -> URL {
            let url = root.appendingPathComponent(UUID().uuidString)
            try bytes.write(to: url, options: [.withoutOverwriting])
            return url
        }

        func writeSparse(byteCount: Int64) throws -> URL {
            let url = root.appendingPathComponent(UUID().uuidString)
            let descriptor = Darwin.open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
            guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            defer { Darwin.close(descriptor) }
            guard ftruncate(descriptor, byteCount) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            return url
        }

        func byteCount(at url: URL) throws -> Int64 { try metadata(at: url).st_size }
        func inode(at url: URL) throws -> UInt64 { try metadata(at: url).st_ino }

        private func metadata(at url: URL) throws -> stat {
            var result = stat()
            guard lstat(url.path, &result) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            return result
        }

        func cleanup() { try? FileManager.default.removeItem(at: root) }
    }
}
