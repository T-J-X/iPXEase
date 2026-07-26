import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Library source discovery")
struct LibrarySourceTests {
    @Test("source CRUD and scan replacement are transactional and cascading")
    func sourcePersistenceAndScanReplacement() async throws {
        let root = try makeSourceTestDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        let source = sourceFixture(name: "Install media")
        try await store.upsertLibrarySource(source)
        #expect(try await store.listLibrarySources() == [source])

        let first = discoveredFixture(sourceID: source.id, filename: "Ubuntu.iso", byteCount: 1_024)
        let second = discoveredFixture(sourceID: source.id, filename: "Debian.iso", byteCount: 2_048)
        let started = Date(timeIntervalSince1970: 1_800_000_000)
        try await store.commitLibrarySourceScan(LibrarySourceScanResult(
            sourceID: source.id,
            startedAt: started,
            completedAt: started.addingTimeInterval(2),
            outcome: .completed,
            availability: .available,
            images: [first, second],
            visitedEntryCount: 3,
            skippedEntryCount: 1
        ))
        #expect(try await store.listDiscoveredLibraryImages(sourceID: source.id) == [second, first])
        let scanned = try #require(try await store.listLibrarySources().first)
        #expect(scanned.lastScanAttemptedAt == started)
        #expect(scanned.lastScanSucceededAt == started.addingTimeInterval(2))
        #expect(scanned.availability == .available)

        let failureStarted = started.addingTimeInterval(10)
        try await store.commitLibrarySourceScan(LibrarySourceScanResult(
            sourceID: source.id,
            startedAt: failureStarted,
            completedAt: failureStarted.addingTimeInterval(1),
            outcome: .failed,
            availability: .volumeMissing,
            errorCode: "volumeMissing",
            errorMessage: "External disk removed"
        ))
        #expect(try await store.listDiscoveredLibraryImages(sourceID: source.id).count == 2)
        let unavailable = try #require(try await store.listLibrarySources().first)
        #expect(unavailable.lastScanAttemptedAt == failureStarted)
        #expect(unavailable.lastScanSucceededAt == started.addingTimeInterval(2))
        #expect(unavailable.availability == .volumeMissing)

        #expect(try await store.removeLibrarySource(id: source.id))
        #expect(try await store.listLibrarySources().isEmpty)
        #expect(try await store.listDiscoveredLibraryImages().isEmpty)
    }

    @Test("manual scanning is non-recursive, filtered, and ignores unsafe candidates")
    func boundedManualScan() async throws {
        let root = try makeSourceTestDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let fixedDate = Date(timeIntervalSince1970: 1_810_000_000)
        try Data("ubuntu".utf8).write(to: root.appendingPathComponent("Ubuntu.iso"))
        try Data("excluded".utf8).write(to: root.appendingPathComponent("excluded.iso"))
        try Data().write(to: root.appendingPathComponent("empty.iso"))
        try Data("notes".utf8).write(to: root.appendingPathComponent("notes.txt"))
        let nested = root.appendingPathComponent("Nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try Data("nested".utf8).write(to: nested.appendingPathComponent("nested.iso"))
        let outside = root.deletingLastPathComponent().appendingPathComponent("outside-\(UUID().uuidString).iso")
        defer { try? FileManager.default.removeItem(at: outside) }
        try Data("outside".utf8).write(to: outside)
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("linked.iso"),
            withDestinationURL: outside
        )
        let counter = AccessCounter()
        let scanner = LibrarySourceScanner(
            resolver: FixedSourceResolver(root: root, counter: counter),
            now: { fixedDate }
        )
        var source = sourceFixture(name: "Manual")
        source.excludePatterns = ["excluded*"]

        let result = try await scanner.scan(source)
        #expect(result.outcome == .completed)
        #expect(result.availability == .available)
        #expect(result.images.map(\.filename) == ["Ubuntu.iso"])
        #expect(result.images[0].byteCount == 6)
        #expect(!result.images[0].relativePath.contains("/"))
        #expect(counter.closeCount == 1)

        let repeated = try await scanner.scan(source)
        #expect(repeated.images.map(\.id) == result.images.map(\.id))
        #expect(counter.closeCount == 2)
    }

    @Test("stale bookmarks become explicit failed availability without enumeration")
    func staleBookmarkState() async throws {
        let scanner = LibrarySourceScanner(resolver: FailingSourceResolver(error: .staleBookmark))
        let result = try await scanner.scan(sourceFixture(name: "Stale"))
        #expect(result.outcome == .failed)
        #expect(result.availability == .staleBookmark)
        #expect(result.bookmarkWasStale)
        #expect(result.images.isEmpty)
        #expect(result.errorCode == "staleBookmark")
    }

    @Test("manual scanning observes task cancellation and balances folder access")
    func scanCancellation() async throws {
        let root = try makeSourceTestDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("iso".utf8).write(to: root.appendingPathComponent("cancel.iso"))
        let counter = AccessCounter()
        let scanner = LibrarySourceScanner(resolver: FixedSourceResolver(root: root, counter: counter))
        let source = sourceFixture(name: "Cancelled")

        let task = Task { try await scanner.scan(source) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(counter.closeCount == 1)
    }
}

private struct FixedSourceResolver: LibrarySourceAccessResolving {
    let root: URL
    let counter: AccessCounter

    func resolve(_ source: LibrarySource) throws -> ResolvedLibrarySourceAccess {
        ResolvedLibrarySourceAccess(rootURL: root, endAccess: { counter.closed() })
    }
}

private struct FailingSourceResolver: LibrarySourceAccessResolving {
    let error: LibrarySourceAccessError
    func resolve(_ source: LibrarySource) throws -> ResolvedLibrarySourceAccess { throw error }
}

private final class AccessCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    var closeCount: Int { lock.withLock { value } }
    func closed() { lock.withLock { value += 1 } }
}

private func sourceFixture(name: String) -> LibrarySource {
    LibrarySource(
        id: UUID(uuidString: "4CE5F567-167A-43E8-898A-91F217E205E0")!,
        name: name,
        bookmarkData: Data("opaque-bookmark".utf8),
        folderDisplayHint: "/Volumes/Install Media",
        createdAt: Date(timeIntervalSince1970: 1_700_000_000),
        updatedAt: Date(timeIntervalSince1970: 1_700_000_100)
    )
}

private func discoveredFixture(sourceID: UUID, filename: String, byteCount: Int64) -> DiscoveredLibraryImage {
    DiscoveredLibraryImage(
        id: UUID(),
        sourceID: sourceID,
        relativePath: filename,
        filename: filename,
        byteCount: byteCount,
        modificationDate: Date(timeIntervalSince1970: 1_750_000_000),
        discoveredAt: Date(timeIntervalSince1970: 1_750_000_010)
    )
}

private func makeSourceTestDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("PXELibrarySourceTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}
