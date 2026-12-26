import Foundation
import PXECore
import SQLite3
import Testing
@testable import PXEServiceKit

@Suite("Durable paged folder generations", .timeLimit(.minutes(1)))
struct FolderScanGenerationTests {
    @Test("partial pages retain the visible snapshot until atomic completion")
    func pagesAreInvisibleUntilFinish() async throws {
        let root = try folderBackendDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        var source = folderBackendSource()
        try await store.upsertLibrarySource(source)
        let old = folderBackendImage(sourceID: source.id, index: 99)
        try await store.commitLibrarySourceScan(.init(sourceID: source.id, startedAt: folderTime,
            completedAt: folderTime, outcome: .completed, availability: .available, images: [old]))
        source.revision = 2
        let authority = try folderBackendAuthority(source)
        let cursor = FolderEventCursor(volumeHistoryID: UUID(), eventID: UInt64.max - 1)
        let generation = FolderScanGeneration(authority: authority, processedThrough: cursor, startedAt: folderTime)
        _ = try await store.beginSourceGeneration(generation)
        let first = folderBackendImage(sourceID: source.id, index: 1)
        let second = folderBackendImage(sourceID: source.id, index: 2)
        let page = FolderScanPage(generationID: generation.id, sequence: 0, images: [first],
            progress: .init(visitedEntries: 1, discoveredImages: 1), isLast: false)
        let acknowledged = try await store.appendSourcePage(page)
        #expect(acknowledged.nextPageSequence == 1)
        #expect(try await store.listDiscoveredLibraryImages(sourceID: source.id) == [old])
        #expect(try await store.sourceReconciliationCheckpoint(sourceID: source.id) == nil)
        await #expect(throws: ServiceError.self) {
            try await store.finishSourceGeneration(generation.id, currentAuthority: authority, completedAt: folderTime)
        }
        _ = try await store.appendSourcePage(.init(generationID: generation.id, sequence: 1, images: [second],
            progress: .init(visitedEntries: 2, discoveredImages: 2), isLast: true))
        let receipt = try await store.finishSourceGeneration(generation.id, currentAuthority: authority, completedAt: folderTime)
        #expect(receipt.sourceRevision == 3)
        #expect(receipt.processedThrough == cursor)
        let rows = try await store.listDiscoveredLibraryImages(sourceID: source.id)
        #expect(rows.filter { $0.availability == .available }.map(\.id) == [first.id, second.id])
        #expect(rows.first { $0.id == old.id }?.availability == .missing)
        let checkpoint = try await store.sourceReconciliationCheckpoint(sourceID: source.id)
        #expect(checkpoint?.receipt == receipt)
        #expect(checkpoint?.authority == authority)
        #expect(try await store.finishSourceGeneration(generation.id, currentAuthority: authority,
            completedAt: folderTime.addingTimeInterval(100)) == receipt)
        try await store.abortSourceGeneration(generation.id, reason: .cancelled)
        #expect(try await store.sourceReconciliationCheckpoint(sourceID: source.id)?.receipt == receipt)
    }

    @Test("page replay is exact and out-of-order or changed replay is refused")
    func pageReplayAndOrdering() async throws {
        let root = try folderBackendDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        let source = folderBackendSource()
        try await store.upsertLibrarySource(source)
        let generation = FolderScanGeneration(authority: try folderBackendAuthority(source), processedThrough: nil, startedAt: folderTime)
        _ = try await store.beginSourceGeneration(generation)
        let page = FolderScanPage(generationID: generation.id, sequence: 0,
            images: [folderBackendImage(sourceID: source.id, index: 1)],
            progress: .init(visitedEntries: 1, discoveredImages: 1), isLast: false)
        let first = try await store.appendSourcePage(page)
        #expect(try await store.appendSourcePage(page) == first)
        let changed = FolderScanPage(generationID: generation.id, sequence: 0,
            images: [folderBackendImage(sourceID: source.id, index: 2)], progress: page.progress, isLast: false)
        await #expect(throws: ServiceError.self) { try await store.appendSourcePage(changed) }
        await #expect(throws: ServiceError.self) {
            try await store.appendSourcePage(.init(generationID: generation.id, sequence: 3, images: [], progress: page.progress, isLast: true))
        }
        #expect(try await store.sourceGeneration(generation.id) == first)
        #expect(try await store.listDiscoveredLibraryImages(sourceID: source.id).isEmpty)
    }

    @Test("crash recovery restarts a generation without publishing interrupted pages")
    func interruptedRestart() async throws {
        let root = try folderBackendDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("catalog.sqlite3")
        let source = folderBackendSource()
        let store = CatalogStore(catalogURL: url)
        try await store.upsertLibrarySource(source)
        let authority = try folderBackendAuthority(source)
        let abandoned = FolderScanGeneration(authority: authority, processedThrough: nil, startedAt: folderTime)
        _ = try await store.beginSourceGeneration(abandoned)
        let partial = FolderScanPage(generationID: abandoned.id, sequence: 0,
            images: [folderBackendImage(sourceID: source.id, index: 1)],
            progress: .init(visitedEntries: 1, discoveredImages: 1), isLast: false)
        _ = try await store.appendSourcePage(partial)
        let reopened = CatalogStore(catalogURL: url)
        #expect(try await reopened.runningSourceGeneration(sourceID: source.id)?.id == abandoned.id)
        let restart = FolderScanGeneration(authority: authority, processedThrough: nil, startedAt: folderTime.addingTimeInterval(1))
        _ = try await reopened.beginSourceGeneration(restart)
        #expect(try await reopened.runningSourceGeneration(sourceID: source.id)?.id == restart.id)
        await #expect(throws: ServiceError.self) { try await reopened.appendSourcePage(partial) }
        _ = try await reopened.appendSourcePage(.init(generationID: restart.id, sequence: 0, images: [], progress: .init(), isLast: true))
        let receipt = try await reopened.finishSourceGeneration(restart.id, currentAuthority: authority, completedAt: folderTime.addingTimeInterval(2))
        #expect(receipt.progress.discoveredImages == 0)
        #expect(try await reopened.runningSourceGeneration(sourceID: source.id) == nil)
        #expect(try await reopened.listDiscoveredLibraryImages(sourceID: source.id).isEmpty)
    }

    @Test("Abort and authority conflicts retain existing observations and committed cursor")
    func abortAndAuthorityFence() async throws {
        let root = try folderBackendDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        let source = folderBackendSource()
        try await store.upsertLibrarySource(source)
        let authority = try folderBackendAuthority(source)
        let generation = FolderScanGeneration(authority: authority, processedThrough: nil, startedAt: folderTime)
        _ = try await store.beginSourceGeneration(generation)
        _ = try await store.appendSourcePage(.init(generationID: generation.id, sequence: 0,
            images: [folderBackendImage(sourceID: source.id, index: 1)],
            progress: .init(visitedEntries: 1, discoveredImages: 1), isLast: true))
        let otherRoot = try FolderSourceAuthority(source: source, volumeIdentifier: nil, rootDevice: 7, rootFileID: 999)
        await #expect(throws: ServiceError.self) {
            try await store.finishSourceGeneration(generation.id, currentAuthority: otherRoot, completedAt: folderTime)
        }
        var edited = source
        edited.excludePatterns = ["Private*.iso"]
        try await store.upsertLibrarySource(edited)
        await #expect(throws: LibrarySourceContractError.self) {
            try await store.finishSourceGeneration(generation.id, currentAuthority: authority, completedAt: folderTime)
        }
        try await store.abortSourceGeneration(generation.id, reason: .cancelled)
        #expect(try await store.listDiscoveredLibraryImages(sourceID: source.id).isEmpty)
        #expect(try await store.sourceReconciliationCheckpoint(sourceID: source.id) == nil)
        #expect(try await store.listLibrarySources().first?.revision == 2)
    }

    @Test("a failure after missing-file reconciliation rolls observations, revision and cursor back together")
    func completionRollback() async throws {
        let root = try folderBackendDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("catalog.sqlite3")
        let store = CatalogStore(catalogURL: url)
        var source = folderBackendSource()
        try await store.upsertLibrarySource(source)
        let originalAuthority = try folderBackendAuthority(source)
        let originalCursor = FolderEventCursor(volumeHistoryID: UUID(), eventID: 200)
        let original = FolderScanGeneration(authority: originalAuthority, processedThrough: originalCursor, startedAt: folderTime)
        _ = try await store.beginSourceGeneration(original)
        let old = folderBackendImage(sourceID: source.id, index: 1)
        _ = try await store.appendSourcePage(.init(generationID: original.id, sequence: 0, images: [old],
            progress: .init(visitedEntries: 1, discoveredImages: 1), isLast: true))
        let originalReceipt = try await store.finishSourceGeneration(original.id, currentAuthority: originalAuthority, completedAt: folderTime)
        source.revision = 2
        let authority = try folderBackendAuthority(source)
        let generation = FolderScanGeneration(authority: authority,
            processedThrough: .init(volumeHistoryID: originalCursor.volumeHistoryID, eventID: 300), startedAt: folderTime)
        _ = try await store.beginSourceGeneration(generation)
        _ = try await store.appendSourcePage(.init(generationID: generation.id, sequence: 0,
            images: [folderBackendImage(sourceID: source.id, index: 2)],
            progress: .init(visitedEntries: 1, discoveredImages: 1), isLast: true))
        try folderBackendSQL(url, "UPDATE library_source_scan_item SET payload = X'7b7d'")
        await #expect(throws: DecodingError.self) {
            try await store.finishSourceGeneration(generation.id, currentAuthority: authority, completedAt: folderTime)
        }
        #expect(try await store.listDiscoveredLibraryImages(sourceID: source.id) == [old])
        #expect(try await store.listLibrarySources().first?.revision == 2)
        #expect(try await store.sourceReconciliationCheckpoint(sourceID: source.id)?.receipt == originalReceipt)
    }

    @Test("valid JSON cannot substitute another image for a staged SQL identity")
    func stagedPayloadBinding() async throws {
        let root = try folderBackendDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("catalog.sqlite3")
        let store = CatalogStore(catalogURL: url)
        var source = folderBackendSource()
        try await store.upsertLibrarySource(source)
        let old = folderBackendImage(sourceID: source.id, index: 99)
        try await store.commitLibrarySourceScan(.init(sourceID: source.id, startedAt: folderTime,
            completedAt: folderTime, outcome: .completed, availability: .available, images: [old]))
        source.revision = 2
        let authority = try folderBackendAuthority(source)
        let generation = FolderScanGeneration(authority: authority, processedThrough: nil, startedAt: folderTime)
        _ = try await store.beginSourceGeneration(generation)
        _ = try await store.appendSourcePage(.init(generationID: generation.id, sequence: 0,
            images: [folderBackendImage(sourceID: source.id, index: 1)],
            progress: .init(visitedEntries: 1, discoveredImages: 1), isLast: true))
        let substituted = try JSONEncoder().encode(folderBackendImage(sourceID: source.id, index: 2))
        let hex = substituted.map { String(format: "%02x", $0) }.joined()
        try folderBackendSQL(url, "UPDATE library_source_scan_item SET payload = X'\(hex)'")
        await #expect(throws: ServiceError.self) {
            try await store.finishSourceGeneration(generation.id, currentAuthority: authority, completedAt: folderTime)
        }
        #expect(try await store.listDiscoveredLibraryImages(sourceID: source.id) == [old])
        #expect(try await store.listLibrarySources().first?.revision == 2)
        #expect(try await store.sourceReconciliationCheckpoint(sourceID: source.id) == nil)
    }

    @Test("a cross-page path collision rolls back only the rejected page")
    func duplicatePagePath() async throws {
        let root = try folderBackendDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        let source = folderBackendSource()
        try await store.upsertLibrarySource(source)
        let authority = try folderBackendAuthority(source)
        let generation = FolderScanGeneration(authority: authority, processedThrough: nil, startedAt: folderTime)
        _ = try await store.beginSourceGeneration(generation)
        let image = folderBackendImage(sourceID: source.id, index: 1)
        let acknowledged = try await store.appendSourcePage(.init(generationID: generation.id, sequence: 0, images: [image],
            progress: .init(visitedEntries: 1, discoveredImages: 1), isLast: false))
        var duplicate = image
        duplicate.id = UUID()
        await #expect(throws: ServiceError.self) {
            try await store.appendSourcePage(.init(generationID: generation.id, sequence: 1, images: [duplicate],
                progress: .init(visitedEntries: 2, discoveredImages: 2), isLast: true))
        }
        #expect(try await store.sourceGeneration(generation.id) == acknowledged)
        _ = try await store.appendSourcePage(.init(generationID: generation.id, sequence: 1, images: [],
            progress: acknowledged.progress, isLast: true))
        _ = try await store.finishSourceGeneration(generation.id, currentAuthority: authority, completedAt: folderTime)
        #expect(try await store.listDiscoveredLibraryImages(sourceID: source.id).count == 1)
    }

    @Test("every row beyond the legacy limit can be paged and literal search does not treat wildcard characters specially")
    func largeGenerationAndKeysetPages() async throws {
        let root = try folderBackendDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        let source = folderBackendSource()
        try await store.upsertLibrarySource(source)
        let authority = try folderBackendAuthority(source)
        let generation = FolderScanGeneration(authority: authority, processedThrough: nil, startedAt: folderTime)
        _ = try await store.beginSourceGeneration(generation)
        var count = 0
        var sequence: UInt64 = 0
        while count < 2_301 {
            let end = min(count + 256, 2_301)
            let images = (count..<end).map { folderBackendImage(sourceID: source.id, index: $0) }
            _ = try await store.appendSourcePage(.init(generationID: generation.id, sequence: sequence, images: images,
                progress: .init(visitedEntries: Int64(end), discoveredImages: Int64(end)), isLast: end == 2_301))
            count = end
            sequence += 1
        }
        _ = try await store.finishSourceGeneration(generation.id, currentAuthority: authority, completedAt: folderTime)
        var cursor: FolderObservationPageCursor?
        var identifiers: Set<UUID> = []
        repeat {
            let page = try await store.sourceObservationPage(sourceID: source.id, expectedSourceRevision: 2, cursor: cursor, limit: 127)
            #expect(page.totalCount == 2_301)
            #expect(page.images.count <= 127)
            for image in page.images {
                let insertion = identifiers.insert(image.id)
                #expect(insertion.inserted)
            }
            cursor = page.nextCursor
        } while cursor != nil
        #expect(identifiers.count == 2_301)
        #expect(try await store.sourceObservationPage(sourceID: source.id, expectedSourceRevision: 2, query: "%").totalCount == 0)
        let first = try await store.sourceObservationPage(sourceID: source.id, expectedSourceRevision: 2, limit: 1)
        let savedCursor = try #require(first.nextCursor)
        await #expect(throws: ServiceError.self) {
            try await store.sourceObservationPage(sourceID: source.id, expectedSourceRevision: 2, cursor: savedCursor, query: "000")
        }
        var edit = source
        edit.revision = 2
        edit.name = "Renamed source"
        try await store.upsertLibrarySource(edit)
        await #expect(throws: ServiceError.self) {
            try await store.sourceObservationPage(sourceID: source.id, expectedSourceRevision: 2, cursor: savedCursor)
        }
    }

    @Test("unique file rename retains observation identity and invalidates old path verification")
    func uniqueRename() async throws {
        let root = try folderBackendDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        var source = folderBackendSource()
        try await store.upsertLibrarySource(source)
        var old = folderBackendImage(sourceID: source.id, index: 1)
        old.fileResourceIdentifier = Data("file-identity".utf8)
        old.volumeIdentifier = Data("volume".utf8)
        try await store.commitLibrarySourceScan(.init(sourceID: source.id, startedAt: folderTime,
            completedAt: folderTime, outcome: .completed, availability: .available, images: [old]))
        source.revision = 2
        let authority = try folderBackendAuthority(source)
        var moved = old
        moved.id = UUID()
        moved.relativePath = "Moved.iso"
        moved.filename = "Moved.iso"
        let generation = FolderScanGeneration(authority: authority, processedThrough: nil, startedAt: folderTime)
        _ = try await store.beginSourceGeneration(generation)
        _ = try await store.appendSourcePage(.init(generationID: generation.id, sequence: 0, images: [moved],
            progress: .init(visitedEntries: 1, discoveredImages: 1), isLast: true))
        _ = try await store.finishSourceGeneration(generation.id, currentAuthority: authority, completedAt: folderTime)
        let rows = try await store.listDiscoveredLibraryImages(sourceID: source.id)
        #expect(rows.count == 1)
        #expect(rows.first?.id == old.id)
        #expect(rows.first?.relativePath == "Moved.iso")
        #expect(rows.first?.availability == .changed)
        #expect(rows.first?.discoveryInspection == .unavailable)
    }

    @Test("rename then reuse of the old path preserves both rows and cannot transfer attachment")
    func renamedIDCannotBeOverwrittenByReusedPath() async throws {
        let root = try folderBackendDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        let canonicalID = UUID()
        let canonical = ManagedBootImage(id: canonicalID, originalFilename: "z.iso",
            storedFilename: "\(canonicalID.uuidString).iso", byteCount: 1, sha256: String(repeating: "a", count: 64),
            importedAt: folderTime, classification: .init(family: .unknown, displayName: "Retained reference"), state: .actionRequired)
        try await store.save(ImageCatalog(revision: 1, images: [canonical]))
        var source = folderBackendSource()
        try await store.upsertLibrarySource(source)
        let originalID = LibrarySourceScanner.stableID(sourceID: source.id, relativePath: "z.iso")
        var old = DiscoveredLibraryImage(id: originalID, sourceID: source.id, relativePath: "z.iso", filename: "z.iso",
            byteCount: 1, modificationDate: folderTime, discoveredAt: folderTime)
        old.fileResourceIdentifier = Data("original-file".utf8)
        old.volumeIdentifier = Data("same-volume".utf8)
        try await store.commitLibrarySourceScan(.init(sourceID: source.id, startedAt: folderTime,
            completedAt: folderTime, outcome: .completed, availability: .available, images: [old]))
        let attached = try await store.commitLibrarySourceObservationReconciliation(
            .init(sourceID: source.id, observationID: originalID, expectedSourceRevision: 2,
                bookmarkData: Data("file-grant".utf8)), commandID: UUID(),
            observationFingerprintSHA256: old.observationFingerprintSHA256, contentSHA256: canonical.sha256,
            verifiedByteCount: 1, verifiedAt: folderTime)
        #expect(attached.result.disposition == .attached)
        let attachedLocation = try #require(attached.result.imageLocationID)
        source.revision = 3
        var moved = old
        moved.id = LibrarySourceScanner.stableID(sourceID: source.id, relativePath: "a.iso")
        moved.relativePath = "a.iso"; moved.filename = "a.iso"
        let renameAuthority = try folderBackendAuthority(source)
        let rename = FolderScanGeneration(authority: renameAuthority, processedThrough: nil, startedAt: folderTime)
        _ = try await store.beginSourceGeneration(rename)
        _ = try await store.appendSourcePage(.init(generationID: rename.id, sequence: 0, images: [moved],
            progress: .init(visitedEntries: 1, discoveredImages: 1), isLast: true))
        _ = try await store.finishSourceGeneration(rename.id, currentAuthority: renameAuthority, completedAt: folderTime)
        source.revision = 4
        var replacement = old
        replacement.fileResourceIdentifier = Data("replacement-file".utf8)
        let authority = try folderBackendAuthority(source)
        let generation = FolderScanGeneration(authority: authority, processedThrough: nil, startedAt: folderTime)
        _ = try await store.beginSourceGeneration(generation)
        _ = try await store.appendSourcePage(.init(generationID: generation.id, sequence: 0, images: [moved, replacement],
            progress: .init(visitedEntries: 2, discoveredImages: 2), isLast: true))
        _ = try await store.finishSourceGeneration(generation.id, currentAuthority: authority, completedAt: folderTime)
        let rows = try await store.listDiscoveredLibraryImages(sourceID: source.id)
        let retained = try #require(rows.first { $0.relativePath == "a.iso" })
        let reused = try #require(rows.first { $0.relativePath == "z.iso" })
        #expect(rows.count == 2)
        #expect(retained.id == originalID)
        #expect(retained.identity?.state == .stale)
        #expect(retained.identity?.canonicalImageID == canonicalID)
        #expect(retained.identity?.imageLocationID == attachedLocation)
        #expect(reused.id != originalID)
        #expect(reused.identity == nil)
        // Start's retained legacy scan adapter must preserve the same IDs too.
        try await store.commitLibrarySourceScan(.init(sourceID: source.id, expectedSourceRevision: 5,
            startedAt: folderTime, completedAt: folderTime, outcome: .completed, availability: .available,
            images: [moved, replacement]))
        let afterLegacy = try await store.listDiscoveredLibraryImages(sourceID: source.id)
        #expect(afterLegacy.count == 2)
        #expect(afterLegacy.first { $0.relativePath == "a.iso" }?.id == retained.id)
        #expect(afterLegacy.first { $0.relativePath == "z.iso" }?.id == reused.id)
        #expect(afterLegacy.first { $0.relativePath == "z.iso" }?.identity == nil)
    }

    @Test("ambiguous hard links cannot rebind a verified path implicitly")
    func ambiguousIdentity() async throws {
        let root = try folderBackendDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        var source = folderBackendSource()
        try await store.upsertLibrarySource(source)
        var old = folderBackendImage(sourceID: source.id, index: 1)
        old.fileResourceIdentifier = Data("same-file".utf8)
        old.volumeIdentifier = Data("same-volume".utf8)
        try await store.commitLibrarySourceScan(.init(sourceID: source.id, startedAt: folderTime,
            completedAt: folderTime, outcome: .completed, availability: .available, images: [old]))
        source.revision = 2
        let authority = try folderBackendAuthority(source)
        var first = old
        first.id = UUID(); first.relativePath = "A.iso"; first.filename = "A.iso"
        var second = first
        second.id = UUID(); second.relativePath = "B.iso"; second.filename = "B.iso"
        let generation = FolderScanGeneration(authority: authority, processedThrough: nil, startedAt: folderTime)
        _ = try await store.beginSourceGeneration(generation)
        _ = try await store.appendSourcePage(.init(generationID: generation.id, sequence: 0, images: [first, second],
            progress: .init(visitedEntries: 2, discoveredImages: 2), isLast: true))
        _ = try await store.finishSourceGeneration(generation.id, currentAuthority: authority, completedAt: folderTime)
        let rows = try await store.listDiscoveredLibraryImages(sourceID: source.id)
        #expect(rows.count == 3)
        #expect(rows.first { $0.id == old.id }?.availability == .missing)
        #expect(rows.filter { $0.availability == .available }.count == 2)
    }

    @Test("ask-every-time cannot begin automatically and released access cannot begin even with a stale grant flag")
    func accessPolicyFence() async throws {
        let root = try folderBackendDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        var source = folderBackendSource()
        source.accessPolicy = .askEveryTime
        try await store.upsertLibrarySource(source)
        let generation = FolderScanGeneration(authority: try folderBackendAuthority(source), processedThrough: nil, startedAt: folderTime)
        await #expect(throws: ServiceError.self) { try await store.beginSourceGeneration(generation) }
        _ = try await store.beginSourceGeneration(generation, permitOneTimeAuthorization: true)
        try await store.abortSourceGeneration(generation.id, reason: .cancelled)
        source.isAccessReleased = true
        source.availability = .permissionDenied
        try await store.upsertLibrarySource(source)
        source.revision = 2
        let released = FolderScanGeneration(authority: try folderBackendAuthority(source), processedThrough: nil, startedAt: folderTime)
        await #expect(throws: LibrarySourceContractError.self) {
            try await store.beginSourceGeneration(released, permitOneTimeAuthorization: true)
        }
    }

    @Test("schema 24 migration rolls back atomically and retains observations and backup")
    func migrationRollbackAndReopen() async throws {
        let root = try folderBackendDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("catalog.sqlite3")
        let store = CatalogStore(catalogURL: url)
        let source = folderBackendSource()
        try await store.upsertLibrarySource(source)
        let image = folderBackendImage(sourceID: source.id, index: 1)
        try await store.commitLibrarySourceScan(.init(sourceID: source.id, startedAt: folderTime,
            completedAt: folderTime, outcome: .completed, availability: .available, images: [image]))
        try folderBackendSQL(url, "DROP TABLE local_recipe_trust_approval; DROP TABLE local_recipe_trust_state; DROP TABLE library_source_scan_item; DROP TABLE library_source_scan_generation; DROP TABLE library_source_reconciler; PRAGMA user_version = 24;")
        let failing = CatalogStore(catalogURL: url, failMigrationToVersion: 25)
        await #expect(throws: ServiceError.self) { try await failing.listLibrarySources() }
        #expect(try folderBackendScalar(url, "PRAGMA user_version") == 24)
        #expect(try folderBackendScalar(url, "SELECT count(*) FROM library_source") == 1)
        #expect(try folderBackendScalar(url, "SELECT count(*) FROM discovered_library_image") == 1)
        #expect(try folderBackendScalar(url, "SELECT count(*) FROM sqlite_schema WHERE name = 'library_source_scan_generation'") == 0)
        let backup = url.deletingLastPathComponent().appendingPathComponent("catalog.sqlite3.pre-migration-v24-to-v\(CatalogStore.databaseSchemaVersion)")
        #expect(FileManager.default.fileExists(atPath: backup.path))
        let reopened = CatalogStore(catalogURL: url)
        #expect(try await reopened.listLibrarySources().first?.id == source.id)
        #expect(try await reopened.listDiscoveredLibraryImages(sourceID: source.id) == [image])
        #expect(try folderBackendScalar(url, "PRAGMA user_version") == Int64(CatalogStore.databaseSchemaVersion))
    }

    @Test("the additive schema refuses unexpected indexes rather than learning its digest")
    func strictSchemaInventory() async throws {
        let root = try folderBackendDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("catalog.sqlite3")
        let store = CatalogStore(catalogURL: url)
        try await store.upsertLibrarySource(folderBackendSource())
        try folderBackendSQL(url, "CREATE INDEX unreviewed_folder_index ON library_source_scan_generation(started_at)")
        await #expect(throws: ServiceError.self) { try await store.listLibrarySources() }
    }
}

private let folderTime = Date(timeIntervalSince1970: 2_400_000_000)

private func folderBackendSource() -> LibrarySource {
    .init(name: "Media", bookmarkData: Data("read-only-grant".utf8), folderDisplayHint: "Selected folder",
          createdAt: folderTime, updatedAt: folderTime)
}

private func folderBackendAuthority(_ source: LibrarySource) throws -> FolderSourceAuthority {
    try .init(source: source, volumeIdentifier: nil, rootDevice: 7, rootFileID: 42)
}

private func folderBackendImage(sourceID: UUID, index: Int) -> DiscoveredLibraryImage {
    let name = String(format: "image-%05d.iso", index)
    return .init(id: LibrarySourceScanner.stableID(sourceID: sourceID, relativePath: name),
                 sourceID: sourceID, relativePath: name, filename: name, byteCount: 1,
                 modificationDate: folderTime, discoveredAt: folderTime)
}

private func folderBackendDirectory() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("IPXeaseFolderBackend-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

private func folderBackendSQL(_ url: URL, _ sql: String) throws {
    var database: OpaquePointer?
    guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK,
          let database else { throw ServiceError.catalogCorrupt("Could not open fixture database.") }
    defer { sqlite3_close_v2(database) }
    guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else {
        throw ServiceError.catalogCorrupt("Fixture SQL failed.")
    }
}

private func folderBackendScalar(_ url: URL, _ sql: String) throws -> Int64 {
    var database: OpaquePointer?
    guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK,
          let database else { throw ServiceError.catalogCorrupt("Could not open fixture database.") }
    defer { sqlite3_close_v2(database) }
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
        throw ServiceError.catalogCorrupt("Fixture scalar SQL failed.")
    }
    defer { sqlite3_finalize(statement) }
    guard sqlite3_step(statement) == SQLITE_ROW else { throw ServiceError.catalogCorrupt("Fixture scalar result missing.") }
    return sqlite3_column_int64(statement, 0)
}
