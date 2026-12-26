import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Bounded folder traversal pages", .timeLimit(.minutes(1)))
struct LibrarySourcePagedScannerTests {
    @Test("10k entries and more than 2048 ISOs converge with one bounded parser budget")
    func largeTree() async throws {
        let root = try pagedScannerDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        for index in 0..<10_010 {
            let suffix = index < 2_305 ? ".iso" : ".txt"
            try Data([0]).write(to: root.appendingPathComponent("file-\(index)\(suffix)"))
        }
        let scopes = PagedScannerCounters()
        let pages = PagedScannerPageCollector()
        let inspector = PagedScannerInspectionRecorder()
        let source = pagedScannerSource()
        let scanner = LibrarySourcePagedScanner(resolver: PagedScannerResolver(root: root, counters: scopes),
            discoveryInspector: inspector)
        let result = try await scanner.scan(source,
            onBegin: { authority, _ in try authority.requireMatches(source) },
            onPage: { page in try await pages.record(page) })
        #expect(result.progress.visitedEntries == 10_010)
        #expect(result.progress.discoveredImages == 2_305)
        #expect(result.progress.skippedEntries == 7_705)
        let snapshot = await pages.snapshot()
        #expect(snapshot.count > 1)
        #expect(snapshot.images == 2_305)
        #expect(snapshot.finalMarkers == 1)
        #expect(snapshot.maxImages <= FolderScanPage.maximumImages)
        #expect(snapshot.maxVisitedDelta <= Int64(LibrarySourcePagedScanner.maximumVisitedEntriesPerPage))
        #expect(await inspector.count() == BoundedLibrarySourceDiscoveryInspector.maximumInspectedImages)
        #expect(scopes.snapshot() == (resolved: 1, closed: 1))
    }

    @Test("a cancelled page callback closes scope and never fabricates a final marker")
    func cancellationCleanup() async throws {
        let root = try pagedScannerDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        for index in 0..<600 { try Data([0]).write(to: root.appendingPathComponent("\(index).txt")) }
        let scopes = PagedScannerCounters()
        let pages = PagedScannerPageCollector()
        let scanner = LibrarySourcePagedScanner(resolver: PagedScannerResolver(root: root, counters: scopes))
        await #expect(throws: CancellationError.self) {
            try await scanner.scan(pagedScannerSource(), onBegin: { _, _ in }, onPage: { page in
                try await pages.record(page)
                throw CancellationError()
            })
        }
        #expect(scopes.snapshot() == (resolved: 1, closed: 1))
        #expect(await pages.snapshot().finalMarkers == 0)
    }

    @Test("a regular ISO swapped for a FIFO fails within a bounded wait and releases the physical grant")
    func fifoSwapDoesNotBlock() async throws {
        let parent = try pagedScannerDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let root = parent.appendingPathComponent("source", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let iso = root.appendingPathComponent("swap.iso")
        let retained = parent.appendingPathComponent("original.iso")
        let bytes = Data([11, 22, 33])
        try bytes.write(to: iso)
        let scopes = PagedScannerCounters()
        let completion = PagedScannerPhysicalCompletion()
        let scanner = LibrarySourcePagedScanner(resolver: PagedScannerResolver(root: root, counters: scopes),
            discoveryInspector: PagedScannerInspectionRecorder(), beforeOpeningISO: { path in
                guard path == "swap.iso" else { throw LibrarySourceAccessError.unavailable("Unexpected fixture path.") }
                try FileManager.default.moveItem(at: iso, to: retained)
                guard mkfifo(iso.path, mode_t(0o600)) == 0 else {
                    throw LibrarySourceAccessError.unavailable("The FIFO fixture could not be created.")
                }
            })
        let task = Task {
            defer { completion.finish() }
            do {
                _ = try await scanner.scan(pagedScannerSource(), onBegin: { _, _ in }, onPage: { _ in })
                return false
            } catch is LibrarySourceAccessError { return true }
            catch { return false }
        }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(5))
        while !completion.isFinished(), clock.now < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(10))
        }
        let finishedWithinBound = completion.isFinished()
        // If O_NONBLOCK regresses, an owned writer releases the blocked open
        // before we cancel/drain the scan. Failure cleanup must never await a
        // FIFO reader that has no writer, or release admission on cancel alone.
        let cleanupWriter = finishedWithinBound ? -1 : open(iso.path, O_RDWR | O_NONBLOCK | O_CLOEXEC)
        if !finishedWithinBound { task.cancel() }
        let refused = await task.value
        if cleanupWriter >= 0 { Darwin.close(cleanupWriter) }
        #expect(finishedWithinBound)
        #expect(refused)
        #expect(scopes.snapshot() == (resolved: 1, closed: 1))
        #expect(try Data(contentsOf: retained) == bytes)
    }

    @Test("ask-every-time and released folders never acquire automatic access")
    func explicitGrantOnly() async throws {
        let root = try pagedScannerDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let scopes = PagedScannerCounters()
        let scanner = LibrarySourcePagedScanner(resolver: PagedScannerResolver(root: root, counters: scopes))
        var source = pagedScannerSource()
        source.accessPolicy = .askEveryTime
        await #expect(throws: LibrarySourceAccessError.self) {
            try await scanner.scan(source, onBegin: { _, _ in }, onPage: { _ in })
        }
        #expect(scopes.snapshot() == (resolved: 0, closed: 0))
        _ = try await scanner.scan(source, permitOneTimeAuthorization: true, onBegin: { _, _ in }, onPage: { _ in })
        #expect(scopes.snapshot() == (resolved: 1, closed: 1))
        source.isAccessReleased = true
        source.availability = .permissionDenied
        await #expect(throws: LibrarySourceAccessError.self) {
            try await scanner.scan(source, permitOneTimeAuthorization: true, onBegin: { _, _ in }, onPage: { _ in })
        }
        #expect(scopes.snapshot() == (resolved: 1, closed: 1))
    }

    @Test("a root swap between page acknowledgements fails and retains original bytes")
    func rootSwap() async throws {
        let parent = try pagedScannerDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let root = parent.appendingPathComponent("source", isDirectory: true)
        let moved = parent.appendingPathComponent("original", isDirectory: true)
        let replacement = parent.appendingPathComponent("replacement", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: replacement, withIntermediateDirectories: true)
        for index in 0..<600 { try Data([0]).write(to: root.appendingPathComponent("\(index).txt")) }
        let originalBytes = Data([11, 22, 33])
        try originalBytes.write(to: root.appendingPathComponent("marker.txt"))
        let scopes = PagedScannerCounters()
        let scanner = LibrarySourcePagedScanner(resolver: PagedScannerResolver(root: root, counters: scopes))
        await #expect(throws: LibrarySourceAccessError.self) {
            try await scanner.scan(pagedScannerSource(), onBegin: { _, _ in }, onPage: { _ in
                try FileManager.default.moveItem(at: root, to: moved)
                try FileManager.default.createSymbolicLink(at: root, withDestinationURL: replacement)
            })
        }
        #expect(try Data(contentsOf: moved.appendingPathComponent("marker.txt")) == originalBytes)
        #expect(scopes.snapshot() == (resolved: 1, closed: 1))
    }

    @Test("recursive discovery skips symlinks and nonrecursive discovery does not enter child directories")
    func safeRecursion() async throws {
        let parent = try pagedScannerDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let root = parent.appendingPathComponent("source", isDirectory: true)
        let child = root.appendingPathComponent("child", isDirectory: true)
        let external = parent.appendingPathComponent("external", isDirectory: true)
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: external, withIntermediateDirectories: true)
        try Data([1]).write(to: child.appendingPathComponent("inside.iso"))
        let externalBytes = Data([2, 3])
        try externalBytes.write(to: external.appendingPathComponent("outside.iso"))
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("linked"), withDestinationURL: external)
        let scopes = PagedScannerCounters()
        let scanner = LibrarySourcePagedScanner(resolver: PagedScannerResolver(root: root, counters: scopes),
            discoveryInspector: PagedScannerInspectionRecorder())
        let flatPages = PagedScannerPageCollector()
        let flat = try await scanner.scan(pagedScannerSource(), onBegin: { _, _ in }, onPage: { try await flatPages.record($0) })
        #expect(flat.progress.discoveredImages == 0)
        var recursive = pagedScannerSource()
        recursive.isRecursive = true
        let recursivePages = PagedScannerPageCollector()
        let result = try await scanner.scan(recursive, onBegin: { _, _ in }, onPage: { try await recursivePages.record($0) })
        #expect(result.progress.discoveredImages == 1)
        #expect(try Data(contentsOf: external.appendingPathComponent("outside.iso")) == externalBytes)
        #expect(scopes.snapshot() == (resolved: 2, closed: 2))
    }
}

private func pagedScannerSource() -> LibrarySource {
    .init(name: "Read-only media", bookmarkData: Data("fixture-grant".utf8), folderDisplayHint: "Selected folder")
}

private func pagedScannerDirectory() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("IPXeasePagedScanner-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

private struct PagedScannerResolver: LibrarySourceAccessResolving {
    let root: URL
    let counters: PagedScannerCounters
    func resolve(_ source: LibrarySource) throws -> ResolvedLibrarySourceAccess {
        counters.didResolve()
        return .init(rootURL: root, endAccess: { counters.didClose() })
    }
}

/// A synchronous fixture grant callback can arrive on any executor; both
/// counters are protected by this lock and never escape as mutable references.
private final class PagedScannerCounters: @unchecked Sendable {
    private let lock = NSLock()
    private var resolved = 0
    private var closed = 0
    func didResolve() { lock.withLock { resolved += 1 } }
    func didClose() { lock.withLock { closed += 1 } }
    func snapshot() -> (resolved: Int, closed: Int) { lock.withLock { (resolved, closed) } }
}

/// The completion flag is synchronous so the timeout can clean up a blocked
/// POSIX call without waiting on that call's executor or actor.
private final class PagedScannerPhysicalCompletion: @unchecked Sendable {
    private let lock = NSLock()
    private var finished = false
    func finish() { lock.withLock { finished = true } }
    func isFinished() -> Bool { lock.withLock { finished } }
}

private actor PagedScannerPageCollector {
    private var count = 0
    private var images: Int64 = 0
    private var finalMarkers = 0
    private var maxImages = 0
    private var maxVisitedDelta: Int64 = 0
    private var progress = FolderScanProgress()

    func record(_ page: FolderScanPage) throws {
        #expect(page.sequence == UInt64(count))
        try page.progress.requireAdvances(progress, pageImageCount: page.images.count)
        maxVisitedDelta = max(maxVisitedDelta, page.progress.visitedEntries - progress.visitedEntries)
        progress = page.progress
        count += 1
        images += Int64(page.images.count)
        maxImages = max(maxImages, page.images.count)
        if page.isLast { finalMarkers += 1 }
    }

    func snapshot() -> (count: Int, images: Int64, finalMarkers: Int, maxImages: Int, maxVisitedDelta: Int64) {
        (count, images, finalMarkers, maxImages, maxVisitedDelta)
    }
}

private actor PagedScannerInspectionRecorder: LibrarySourceDiscoveryInspecting {
    private var inspected = 0
    func inspect(_ images: [DiscoveredLibraryImage], sourceRevision: UInt64,
                 rootURL: URL, rootDescriptor: Int32) async throws -> [DiscoveredLibraryImage] {
        inspected += images.count
        return images
    }
    func count() -> Int { inspected }
}
