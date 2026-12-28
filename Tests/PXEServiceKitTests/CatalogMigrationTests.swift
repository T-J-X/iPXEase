import Foundation
import PXECore
import SQLite3
import Testing
@testable import PXEServiceKit

@Suite("SQLite catalog migration boundaries")
struct CatalogMigrationTests {
    @Test("Download path text preserves NULL but rejects ambiguous SQLite values")
    func strictDownloadPaths() throws {
        var database: OpaquePointer?
        let opened = sqlite3_open_v2(":memory:", &database, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
        defer { sqlite3_close_v2(database) }
        try #require(opened == SQLITE_OK)
        let sql = """
            SELECT NULL, 'Résumé.iso', 'image.iso' || char(0) || 'suffix',
                   CAST('image.iso' AS BLOB), CAST(X'80' AS TEXT)
            """
        var result: OpaquePointer?
        let prepared = sqlite3_prepare_v2(database, sql, -1, &result, nil)
        defer { sqlite3_finalize(result) }
        try #require(prepared == SQLITE_OK)
        let row = try #require(result)
        try #require(sqlite3_step(row) == SQLITE_ROW)
        #expect(try CatalogStore.downloadPathText(at: 0, from: row) == nil)
        #expect(try CatalogStore.downloadPathText(at: 1, from: row) == "Résumé.iso")
        for index in Int32(2)...4 {
            #expect(throws: ServiceError.self) {
                _ = try CatalogStore.downloadPathText(at: index, from: row)
            }
        }
    }

    @Test("schema 19 preserves attached observations through rollback, retry and parent deletion")
    func attachmentRollbackAndRetry() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("catalog.sqlite3")
        let before = CatalogStore(catalogURL: url, failMigrationToVersion: 19)
        try await before.stopMigration(after: 18)
        try await before.insertAttachedObservation()
        try await before.stopMigration(after: 18)
        try await before.checkObservationDeletion()

        // Stop at the next migration to inspect the committed schema 19 in isolation.
        let after = CatalogStore(catalogURL: url, failMigrationToVersion: 20)
        try await after.stopMigration(after: 19)
        try await after.checkObservationDeletion()
    }

    @Test("an orphaned observation prevents committing the schema 19 table swaps")
    func orphanedObservation() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("catalog.sqlite3")
        let before = CatalogStore(catalogURL: url, failMigrationToVersion: 19)
        try await before.stopMigration(after: 18)
        try await before.insertAttachedObservation()
        try await CatalogStore(catalogURL: url).checkOrphanRollback()
    }

    @Test("a changed schema 24 inventory is refused on migration and before a retry backup")
    func unsupportedInventory() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("catalog.sqlite3")
        let store = CatalogStore(catalogURL: url, failMigrationToVersion: 24)
        try await store.stopMigration(after: 23)
        // Some SQLite builds already refuse the unmodified inventory. Each
        // unreviewed variant must fail consistently with its own fingerprint.
        let refusal = #/SQLite catalog schema v24 inventory digest is invalid \(observed ([a-f0-9]{64})\)\./#
        var fingerprints = Set<String>()
        for collation in ["BINARY", "NOCASE"] {
            try await store.setUnexpectedIndex(collation: collation)
            var attempts = Set<String>()
            for _ in 0..<2 {
                let reopened = CatalogStore(catalogURL: url)
                do {
                    _ = try await reopened.load()
                    Issue.record("An unreviewed schema was accepted")
                    return
                } catch ServiceError.catalogCorrupt(let message) {
                    let digest = try #require(message.wholeMatch(of: refusal)?.1, "\(message)")
                    attempts.insert(String(digest))
                }
                try await reopened.checkRefusedInventory(collation: collation)
            }
            #expect(attempts.count == 1)
            fingerprints.formUnion(attempts)
        }
        try await store.recordTagCollations()
        #expect(fingerprints.count == 2)
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(files.contains { $0.hasPrefix("catalog.sqlite3.pre-migration-v23-to-") })
        #expect(!files.contains { $0.hasPrefix("catalog.sqlite3.pre-migration-v24-to-") })
    }

    @Test("a mismatched source digest or creation instant cannot create a catalog")
    func unverifiedProvider() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("catalog.sqlite3")
        let store = CatalogStore(catalogURL: url)
        let request = UserTrustedDownloadSourceInstallRequest(
            displayName: "Fixture", sourceURL: try #require(URL(string: "https://downloads.example/test.iso")),
            provenanceURL: try #require(URL(string: "https://downloads.example/releases")), exactByteCount: 2048,
            sha256: String(repeating: "a", count: 64), allowedRedirectHosts: ["downloads.example"],
            architecture: .x86_64, family: .custom, trustedAt: Date(timeIntervalSince1970: 1_800_000_000.25),
            confirmsLocalUserTrust: true, expectedRevision: 0
        )
        let provider = try request.verifiedProvider()
        var wrongDigest = provider
        wrongDigest.manifestSHA256 = String(repeating: "0", count: 64)
        var wrongDate = provider
        wrongDate.manifest.createdAt = request.trustedAt
        try #require(provider.manifest.createdAt != request.trustedAt)
        for invalid in [wrongDigest, wrongDate] {
            await #expect(throws: ServiceError.invalidConfiguration("Only an exact verified download provider can be installed.")) {
                _ = try await store.installDownloadProvider(
                    invalid, activate: true, expectedRevision: 0, installedAt: request.trustedAt
                )
            }
            #expect(!FileManager.default.fileExists(atPath: url.path))
        }
    }

    @Test("Stop checks the complete session table and reads only committed WAL records")
    func unendedSessionInWAL() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("catalog.sqlite3")
        let store = CatalogStore(catalogURL: url)
        #expect(try await store.hasUnendedClientSessions() == false)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        try await store.probeSessionRead()
        let limited = CatalogStore(catalogURL: url, metadataRecordLimit: 256)
        await #expect(throws: ServiceError.self) { try await limited.hasUnendedClientSessions() }
    }

    @Test("A canonical parent works through a temporary-directory alias but a database symlink is refused")
    func sessionCatalogPaths() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = directory.appendingPathComponent("files", isDirectory: true)
        let alias = directory.appendingPathComponent("alias", isDirectory: true)
        try FileManager.default.createDirectory(at: files, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: files)
        let real = files.appendingPathComponent("catalog.sqlite3")
        try await CatalogStore(catalogURL: real).probeSessionRead()
        let leaf = files.appendingPathComponent("alias.sqlite3")
        try FileManager.default.createSymbolicLink(at: leaf, withDestinationURL: real)
        let linked = CatalogStore(catalogURL: leaf)
        await #expect(throws: ServiceError.self) { try await linked.hasUnendedClientSessions() }
        let parentAlias = CatalogStore(catalogURL: alias.appendingPathComponent("catalog.sqlite3"))
        #expect(try await parentAlias.hasUnendedClientSessions() == false)
    }

    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: url, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        return url
    }
}

private extension CatalogStore {
    // An isolated SQL fixture for the read-only existence query. Full
    // migrations and the complete client_session schema have separate tests.
    func probeSessionRead() throws {
        try withDatabase(allowCreate: true) { db in
            try execute("""
                PRAGMA journal_mode = WAL;
                CREATE TABLE client_session(id INTEGER PRIMARY KEY, started_at REAL NOT NULL, ended_at REAL);
                WITH RECURSIVE records(n) AS (VALUES(0) UNION ALL SELECT n + 1 FROM records WHERE n < 256)
                INSERT INTO client_session SELECT n, 1000+n, CASE WHEN n > 0 THEN 1001+n END FROM records;
                """, on: db, operation: .write)
            #expect(throws: ServiceError.self) { try hasUnendedClientSessions() }
            try execute("PRAGMA user_version = \(Self.databaseSchemaVersion)", on: db, operation: .write)
            #expect(try scalarInt64("""
                SELECT count(*) FROM (SELECT ended_at FROM client_session ORDER BY started_at DESC, id LIMIT 256)
                WHERE ended_at IS NULL
                """, on: db, operation: .read) == 0)
            #expect(try hasUnendedClientSessions())
            try execute("BEGIN IMMEDIATE; UPDATE client_session SET ended_at=1001 WHERE id=0", on: db, operation: .write)
            #expect(try hasUnendedClientSessions())
            try execute("COMMIT", on: db, operation: .write)
            #expect(try !hasUnendedClientSessions())
        }
    }

    func stopMigration(after expectedVersion: Int64) throws {
        try withDatabase(allowCreate: true) { db in
            do {
                try configureAndMigrate(db, operation: .write)
                Issue.record("Expected the injected migration failure")
            } catch let error as ServiceError {
                guard error == .importFailed("Injected catalog migration failure.") else { throw error }
            }
            // Inspect the failing connection itself. Reopening it would hide leaked transaction state.
            try #require(try scalarInt64("PRAGMA user_version", on: db, operation: .read) == expectedVersion)
            #expect(sqlite3_get_autocommit(db) != 0)
            #expect(try scalarInt64("PRAGMA foreign_keys", on: db, operation: .read) == 1)
            #expect(try scalarInt64("SELECT count(*) FROM pragma_foreign_key_check", on: db, operation: .read) == 0)
            #expect(try scalarInt64("""
                SELECT count(*) FROM sqlite_schema WHERE type='trigger' AND name IN (
                    'source_observation_identity_location_delete', 'source_observation_identity_canonical_delete')
                """, on: db, operation: .read) == 2)
            #expect(try scalarInt64("""
                SELECT count(*) FROM sqlite_schema WHERE type='index' AND name IN (
                    'source_observation_identity_content_match', 'source_observation_identity_canonical',
                    'canonical_image_content_sha256', 'canonical_image_display_name')
                """, on: db, operation: .read) == 4)
            #expect(try scalarInt64("""
                SELECT count(*) FROM sqlite_schema WHERE name IN ('source_observation_identity_v19', 'canonical_image_v19')
                """, on: db, operation: .read) == 0)
            let pending = try scalarInt64("""
                SELECT count(*) FROM sqlite_schema
                WHERE name='source_observation_identity' AND sql LIKE '%pendingVerification%'
                """, on: db, operation: .read)
            #expect(pending == (expectedVersion >= 19 ? 1 : 0))
        }
    }

    func checkOrphanRollback() throws {
        try withDatabase(allowCreate: false) { db in
            // Simulate a broken predecessor on this disposable connection only.
            try execute("PRAGMA foreign_keys = OFF", on: db, operation: .write)
            try execute("""
                UPDATE source_observation_identity SET image_location_id = '\(UUID().uuidString)'
                """, on: db, operation: .write)
            do {
                try configureAndMigrate(db, operation: .write)
                Issue.record("The migration accepted an orphaned attachment")
            } catch let error as ServiceError {
                #expect(error == .catalogCorrupt("SQLite schema 19 migration found an invalid relationship."))
            }
            #expect(sqlite3_get_autocommit(db) != 0)
            #expect(try scalarInt64("PRAGMA foreign_keys", on: db, operation: .read) == 1)
            #expect(try scalarInt64("PRAGMA user_version", on: db, operation: .read) == 18)
            #expect(try scalarInt64("SELECT count(*) FROM pragma_foreign_key_check", on: db, operation: .read) == 1)
        }
    }

    func setUnexpectedIndex(collation: String) throws {
        try withDatabase(allowCreate: false) { db in
            try execute("""
                DROP INDEX IF EXISTS unexpected_fixture;
                CREATE INDEX unexpected_fixture ON canonical_image(sort_order, display_name COLLATE \(collation))
                """, on: db, operation: .write)
        }
    }

    func checkRefusedInventory(collation: String) throws {
        try withDatabase(allowCreate: false) { db in
            let version = try scalarInt64("PRAGMA user_version", on: db, operation: .read)
            try #require(version == 24)
            #expect(try scalarInt64("""
                SELECT count(*) FROM sqlite_schema WHERE type='index' AND name='unexpected_fixture'
                """, on: db, operation: .read) == 1)
            #expect(try scalarInt64("""
                SELECT count(*) FROM pragma_index_xinfo('unexpected_fixture')
                WHERE name='display_name' AND key=1 AND coll='\(collation)'
                """, on: db, operation: .read) == 1)
            #expect(try scalarInt64("""
                SELECT count(*) FROM sqlite_schema WHERE name='library_source_reconciler'
                """, on: db, operation: .read) == 0)
        }
    }

    // Record the SQLite build linked into the test process.
    // Report auxiliary collations without treating them as an admission rule.
    func recordTagCollations() throws {
        try withDatabase(allowCreate: false) { db in
            let sql = """
                SELECT sqlite_version(), sqlite_source_id(), i.name, i.origin,
                       x.seqno, x.cid, x.name, x."desc", x.coll, x.key
                FROM pragma_index_list('image_tag') AS i, pragma_index_xinfo(i.name) AS x
                WHERE x.name = 'name' ORDER BY i.name, x.seqno
                """
            var statement: OpaquePointer?
            let prepared = sqlite3_prepare_v2(db, sql, -1, &statement, nil)
            defer { sqlite3_finalize(statement) }
            try #require(prepared == SQLITE_OK)
            let row = try #require(statement)
            var report = ["version\tsource_id\tindex\torigin\tseqno\tcid\tname\tdesc\tcoll\tkey"]
            try readRows(from: row, database: db, context: "inspect image_tag collations") {
                let fields = (0..<sqlite3_column_count(row)).map { text(at: $0, from: row) ?? "NULL" }
                report.append(fields.joined(separator: "\t"))
            }
            let evidence = report.joined(separator: "\n")
            print("SQLite schema 24 image_tag\n\(evidence)")
            Attachment.record(evidence, named: "schema-24-image-tag.tsv")
            #expect(try scalarInt64("""
                SELECT count(*) FROM pragma_index_list('image_tag') AS i, pragma_index_xinfo(i.name) AS x
                WHERE i.origin='u' AND i."unique"=1 AND x.name='name' AND x.key=1 AND x.coll='NOCASE'
                """, on: db, operation: .read) == 1)
        }
    }

    func insertAttachedObservation() throws {
        try withDatabase(allowCreate: false) { db in
            let digest = String(repeating: "a", count: 64)
            let source = UUID().uuidString
            let observation = UUID().uuidString
            let image = UUID().uuidString
            let location = UUID().uuidString
            // Only synthetic metadata. No mounted media, bookmarks or network services are opened.
            try execute("""
                PRAGMA foreign_keys = ON;
                BEGIN IMMEDIATE;
                INSERT INTO library_source(
                    id, name, enabled, bookmark, bookmark_sha256, folder_display_hint, recursive,
                    include_patterns, exclude_patterns, created_at, updated_at, availability, bookmark_is_stale
                ) VALUES ('\(source)', 'Fixture', 1, X'41', '\(digest)', 'Test', 0, X'5b5d', X'5b5d', 100, 100, 'available', 0);
                INSERT INTO discovered_library_image(
                    id, source_id, relative_path, filename, byte_count, modification_date, discovered_at
                ) VALUES ('\(observation)', '\(source)', 'test.iso', 'test.iso', 42, 100, 100);
                INSERT INTO canonical_image(
                    id, content_sha256, original_filename, byte_count, sort_order, imported_at, updated_at,
                    os_family, display_name, architecture, state, extracted_integrity_present, kernel_arguments_present
                ) VALUES ('\(image)', '\(digest)', 'test.iso', 42, 0, 100, 100, 'custom', 'Test', 'x86_64', 'ready', 0, 0);
                INSERT INTO image_location(
                    id, canonical_image_id, ownership, bookmark, bookmark_sha256, availability, is_primary, verified_at, created_at
                ) VALUES ('\(location)', '\(image)', 'referenced', X'41', '\(digest)', 'available', 1, 100, 100);
                INSERT INTO source_observation_identity(
                    observation_id, observation_fingerprint_sha256, state, content_sha256, verified_byte_count,
                    verified_at, matched_canonical_image_id, image_location_id
                ) VALUES ('\(observation)', '\(digest)', 'attached', '\(digest)', 42, 100, '\(image)', '\(location)');
                COMMIT;
                """, on: db, operation: .write)
        }
    }

    func checkObservationDeletion() throws {
        try withDatabase(allowCreate: false) { db in
            try execute("PRAGMA foreign_keys = ON", on: db, operation: .write)
            for parent in ["image_location", "canonical_image"] {
                let attached = try scalarInt64("""
                    SELECT count(*) FROM source_observation_identity AS s
                    JOIN canonical_image AS c ON s.matched_canonical_image_id = c.id
                    JOIN image_location AS l ON s.image_location_id = l.id
                    WHERE s.state = 'attached' AND s.verified_byte_count = 42 AND s.content_sha256 = c.content_sha256
                    """, on: db, operation: .read)
                try #require(attached == 1)
                try execute("BEGIN IMMEDIATE; DELETE FROM \(parent);", on: db, operation: .write)
                let stale = try scalarInt64("""
                    SELECT count(*) FROM source_observation_identity
                    WHERE state = 'stale' AND matched_canonical_image_id IS NULL
                        AND image_location_id IS NULL AND verified_byte_count = 42 AND verified_at = 100
                    """, on: db, operation: .read)
                #expect(stale == 1)
                try execute("ROLLBACK", on: db, operation: .write)
            }
        }
    }
}
