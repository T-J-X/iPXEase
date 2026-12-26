import Foundation
import PXECore
import SQLite3
import Testing
@testable import PXEServiceKit

@Suite("Batched catalog operation reconciliation")
struct CatalogOperationBatchTests {
    @Test("a batch matches scalar lookups, deduplicates identifiers, and omits missing records")
    func selectedOperationsMatchScalarReads() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        let first = operation(kind: .scanSource)
        let second = operation(kind: .downloadMedia)
        let unrelated = operation(kind: .verifyCompatibility)
        for record in [first, second, unrelated] {
            _ = try await store.applyCatalogMetadataMutation(.upsertOperation(record))
        }

        let values = try await store.catalogOperations(ids: [second.id, first.id, second.id, UUID()])
        #expect(values == [first.id: first, second.id: second])
        #expect(values[first.id] == (try await store.catalogOperation(id: first.id)))
        #expect(values[second.id] == (try await store.catalogOperation(id: second.id)))
        #expect(values[unrelated.id] == nil)
    }

    @Test("an empty or missing-catalog batch does not create a database")
    func missingCatalogRemainsReadOnly() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let databaseURL = root.appendingPathComponent("catalog.sqlite3")
        let store = CatalogStore(catalogURL: databaseURL)

        #expect(try await store.catalogOperations(ids: []).isEmpty)
        #expect(try await store.catalogOperations(ids: [UUID()]).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: databaseURL.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }

    @Test("a new batch observes a separate writer's latest operation state")
    func separateWriterChangesAreNotCached() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let databaseURL = root.appendingPathComponent("catalog.sqlite3")
        let reader = CatalogStore(catalogURL: databaseURL)
        let writer = CatalogStore(catalogURL: databaseURL)
        var record = operation(kind: .scanSource)
        _ = try await writer.applyCatalogMetadataMutation(.upsertOperation(record))
        #expect(try await reader.catalogOperations(ids: [record.id])[record.id] == record)

        record.phase = .complete
        record.updatedAt = record.updatedAt.addingTimeInterval(1)
        record.completedAt = record.updatedAt
        record.progressCompleted = 1
        record.progressTotal = 1
        _ = try await writer.applyCatalogMetadataMutation(.upsertOperation(record))
        #expect(try await reader.catalogOperations(ids: [record.id])[record.id] == record)
    }

    @Test("a batch rejects changed schema authority on every connection")
    func changedSchemaIsRejected() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let databaseURL = root.appendingPathComponent("catalog.sqlite3")
        let store = CatalogStore(catalogURL: databaseURL)
        let record = operation(kind: .scanSource)
        _ = try await store.applyCatalogMetadataMutation(.upsertOperation(record))
        #expect(try await store.catalogOperations(ids: [record.id])[record.id] == record)
        try execute("CREATE TABLE unexpected_operation_authority(value TEXT)", at: databaseURL)

        await expectCatalogCorrupt {
            _ = try await store.catalogOperations(ids: [record.id])
        }
    }

    @Test("a batch rejects invalid stored operation metadata")
    func malformedOperationIsRejected() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let databaseURL = root.appendingPathComponent("catalog.sqlite3")
        let store = CatalogStore(catalogURL: databaseURL)
        let record = operation(kind: .scanSource)
        _ = try await store.applyCatalogMetadataMutation(.upsertOperation(record))
        try execute("""
            PRAGMA ignore_check_constraints = ON;
            UPDATE catalog_operation SET progress_completed = -1 WHERE id = '\(record.id.uuidString)';
            PRAGMA ignore_check_constraints = OFF;
            """, at: databaseURL)

        await expectCatalogCorrupt {
            _ = try await store.catalogOperations(ids: [record.id])
        }
    }

    @Test("a batch preserves metadata record limits even when requesting only one record")
    func metadataBoundsAreNotBypassed() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let databaseURL = root.appendingPathComponent("catalog.sqlite3")
        let writer = CatalogStore(catalogURL: databaseURL)
        let first = operation(kind: .scanSource)
        let second = operation(kind: .downloadMedia)
        for record in [first, second] {
            _ = try await writer.applyCatalogMetadataMutation(.upsertOperation(record))
        }
        let boundedReader = CatalogStore(catalogURL: databaseURL, metadataRecordLimit: 1)

        await expectCatalogCorrupt {
            _ = try await boundedReader.catalogOperations(ids: [first.id])
        }
    }

    @Test("a symlink catalog is rejected before changing the target permissions")
    func symlinkDoesNotGrantCatalogAuthority() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let targetURL = root.appendingPathComponent("foreign.sqlite3")
        let record = operation(kind: .scanSource)
        _ = try await CatalogStore(catalogURL: targetURL).applyCatalogMetadataMutation(.upsertOperation(record))
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: targetURL.path)
        let linkURL = root.appendingPathComponent("catalog.sqlite3")
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: targetURL)

        await expectCatalogCorrupt {
            _ = try await CatalogStore(catalogURL: linkURL).catalogOperations(ids: [record.id])
        }
        let permissions = try FileManager.default.attributesOfItem(atPath: targetURL.path)[.posixPermissions] as? NSNumber
        #expect(permissions?.intValue == 0o644)
    }

    @Test("reconciliation retains terminal history and unrelated operations without repeat revision changes")
    func reconciliationIsCompleteAndIdempotent() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = try DeterministicManagedLibraryStorage(root: root.appendingPathComponent("Library"))
        let initialLibrary = try storage.makeLibrary()
        let journalURL = await initialLibrary.operationJournalURL
        let journal = try LibraryOperationJournal(journalURL: journalURL)
        let operationIDs = [UUID(), UUID()]
        let requestedAt = Date(timeIntervalSince1970: 1_800_000_000)
        for (index, id) in operationIDs.enumerated() {
            try await journal.begin(LibraryOperationRecord(
                id: id,
                kind: index == 0 ? .importImage : .removeImage,
                imageID: UUID(),
                sourceFilename: index == 0 ? "history.iso" : nil,
                requestedAt: requestedAt
            ))
            _ = try await journal.recordFailure(id, message: "Media was not committed", at: requestedAt.addingTimeInterval(1))
        }
        let store = CatalogStore(catalogURL: storage.root.appendingPathComponent("catalog.sqlite3"))
        let unrelated = operation(kind: .scanSource)
        _ = try await store.applyCatalogMetadataMutation(.upsertOperation(unrelated))
        _ = try await store.applyCatalogMetadataMutation(.upsertOperation(.init(
            id: operationIDs[0], kind: .importImage, requestedAt: requestedAt, updatedAt: requestedAt
        )))
        let beforeRevision = try await store.load().revision

        let library = try storage.makeLibrary()
        let first = try await library.catalogMetadataSnapshot()
        #expect(Set(first.operations.map(\.id)) == Set(operationIDs + [unrelated.id]))
        #expect(first.operations.first(where: { $0.id == unrelated.id }) == unrelated)
        for id in operationIDs {
            let summary = try #require(first.operations.first(where: { $0.id == id }))
            #expect(summary.phase == .failed)
            #expect(summary.imageID == nil)
            #expect(summary.completedAt == requestedAt.addingTimeInterval(1))
            #expect(summary.message == "Media was not committed")
        }
        let afterRevision = try await store.load().revision
        #expect(afterRevision == beforeRevision + 2)
        #expect(try await library.catalogMetadataSnapshot().operations == first.operations)
        let page = try await library.catalogMetadataPage(.init(kind: .operations, limit: 4))
        #expect(page.values == .operations(first.operations))
        #expect(try await library.catalogOperation(id: operationIDs[0]) == first.operations.first(where: { $0.id == operationIDs[0] }))
        #expect(try await store.load().revision == afterRevision)
        let reopened = try storage.makeLibrary()
        #expect(try await reopened.catalogMetadataSnapshot().operations == first.operations)
        #expect(try await store.load().revision == afterRevision)
    }

    private func temporaryDirectory() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PXECatalogOperationBatch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        return root
    }

    private func operation(kind: CatalogOperationKind) -> CatalogOperation {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        return .init(kind: kind, requestedAt: date, updatedAt: date)
    }

    private func execute(_ sql: String, at url: URL) throws {
        var database: OpaquePointer?
        let status = sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil)
        guard status == SQLITE_OK, let database else {
            if let database { sqlite3_close_v2(database) }
            throw ProbeError.sqlite("Open failed with status \(status)")
        }
        defer { sqlite3_close_v2(database) }
        guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else {
            throw ProbeError.sqlite(String(cString: sqlite3_errmsg(database)))
        }
    }

    private func expectCatalogCorrupt(_ operation: () async throws -> Void) async {
        do {
            try await operation()
            Issue.record("Expected ServiceError.catalogCorrupt")
        } catch let error as ServiceError {
            guard case .catalogCorrupt = error else {
                Issue.record("Expected catalogCorrupt, received \(error)")
                return
            }
        } catch {
            Issue.record("Expected catalogCorrupt, received \(error)")
        }
    }

    private enum ProbeError: Error {
        case sqlite(String)
    }
}
