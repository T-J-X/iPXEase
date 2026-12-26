import CoreFoundation
import Foundation
import PXECore
import SQLite3
import Testing
@testable import PXEServiceKit

/// Reader 28 protects exact-archive trust and revocation. The new SQL objects
/// are additive; fixtures compare every predecessor cell and DDL definition,
/// including binary bookmarks, profiles, operations and user media.
@Suite("Local recipe exact-archive trust catalog reader migration", .timeLimit(.minutes(1)))
struct LocalRecipeTrustCatalogMigrationTests {
    @Test("reader 28 preserves schema 27 operator rows, DDL and binary bookmarks")
    func preservesSchemaTwentySeven() async throws {
        let fixture = try await LocalRecipeTrustMigrationFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let before = try LocalRecipeTrustMigrationSQL.snapshot(fixture.url)
        try #require(before.version == 27)
        for table in ["canonical_image", "image_location", "boot_profile", "catalog_operation",
                      "client_session", "client_session_event", "library_source",
                      "discovered_library_image", "source_observation_identity",
                      "source_observation_reconciliation_receipt", "windows_driver_source",
                      "library_source_reconciler", "library_source_scan_generation", "library_source_scan_item"] {
            try #require(before.tables[table]?.isEmpty == false, "The fixture must exercise \(table).")
        }

        let store = CatalogStore(catalogURL: fixture.url)
        let catalog = try await store.load()
        let metadata = try await store.catalogMetadataSnapshot()
        let after = try LocalRecipeTrustMigrationSQL.snapshot(fixture.url)
        #expect(after.version == Int64(CatalogStore.databaseSchemaVersion))
        #expect(after.version == CatalogStore.databaseSchemaVersion)
        #expect(after.preTrustSchema == before.schema)
        #expect(after.preTrustTables == before.tables)
        #expect(after.tables["local_recipe_trust_approval"] == [])
        #expect(after.tables["local_recipe_trust_state"]?.count == 1)
        #expect(try LocalRecipeTrustMigrationSQL.scalar(fixture.url,
            "SELECT revision FROM local_recipe_trust_state WHERE singleton = 1") == 0)
        #expect(try LocalRecipeTrustMigrationSQL.scalar(fixture.url,
            "SELECT count(*) FROM sqlite_schema WHERE name = 'local_recipe_trust_live_archive' AND type = 'index'") == 1)
        #expect(catalog == fixture.catalog)
        #expect(metadata == fixture.metadata)
        #expect(try await store.listLibrarySources() == fixture.sources)
        #expect(try await store.listImageLocations(for: fixture.imageID) == fixture.locations)
        #expect(try await store.listDiscoveredLibraryImages(sourceID: fixture.sourceID) == fixture.observations)
        #expect(try await store.sourceReconciliationCheckpoint(sourceID: fixture.sourceID) == fixture.checkpoint)
        #expect(try LocalRecipeTrustMigrationSQL.snapshot(fixture.backupURL) == before)
        #expect(try Data(contentsOf: fixture.userMedia) == fixture.userMediaBytes)
        #expect(try LocalRecipeTrustMigrationSQL.scalar(fixture.url,
            "SELECT count(*) FROM pragma_foreign_key_check") == 0)
    }

    @Test("reopening preserves pending reinspection, retries and the predecessor backup")
    func reopeningIsIdempotent() async throws {
        let fixture = try await LocalRecipeTrustMigrationFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let store = CatalogStore(catalogURL: fixture.url)
        _ = try await store.load()
        let migrated = try LocalRecipeTrustMigrationSQL.snapshot(fixture.url)
        let backupBytes = try Data(contentsOf: fixture.backupURL)
        try #require(fixture.metadata.operations.contains {
            $0.kind == .reinspectManagedWindowsImage && $0.phase == .awaitingAction
        })
        try #require(fixture.metadata.operations.contains {
            $0.kind == .publishCatalog && $0.phase == .failed && $0.isRetryable
        })

        for _ in 0..<3 {
            let reopened = CatalogStore(catalogURL: fixture.url)
            #expect(try await reopened.load() == fixture.catalog)
            #expect(try await reopened.catalogMetadataSnapshot() == fixture.metadata)
            #expect(try await reopened.listLibrarySources() == fixture.sources)
            #expect(try LocalRecipeTrustMigrationSQL.snapshot(fixture.url) == migrated)
            #expect(try Data(contentsOf: fixture.backupURL) == backupBytes)
        }
        // A current CatalogStore cannot emulate reader 27's capability cap.
        // The actual old reader-27 native reader's refusal belongs to the installer gate.
    }

    @Test("failure before the reader 28 commit leaves the original schema 27 recoverable")
    func failureIsAtomicAndRecoverable() async throws {
        let fixture = try await LocalRecipeTrustMigrationFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let before = try LocalRecipeTrustMigrationSQL.snapshot(fixture.url)
        let failing = CatalogStore(catalogURL: fixture.url, failMigrationToVersion: 28)
        let error = await #expect(throws: ServiceError.self) { _ = try await failing.load() }
        #expect(error == .importFailed("Injected catalog migration failure."))
        #expect(try LocalRecipeTrustMigrationSQL.snapshot(fixture.url) == before)
        #expect(try LocalRecipeTrustMigrationSQL.snapshot(fixture.backupURL) == before)
        let backupBytes = try Data(contentsOf: fixture.backupURL)

        let recovered = CatalogStore(catalogURL: fixture.url)
        #expect(try await recovered.load() == fixture.catalog)
        #expect(try await recovered.catalogMetadataSnapshot() == fixture.metadata)
        let after = try LocalRecipeTrustMigrationSQL.snapshot(fixture.url)
        #expect(after.version == Int64(CatalogStore.databaseSchemaVersion))
        #expect(after.preTrustSchema == before.schema)
        #expect(after.preTrustTables == before.tables)
        #expect(try Data(contentsOf: fixture.backupURL) == backupBytes)
    }

    @Test("altered schema 27 is rejected before backup or persistent migration changes", arguments: [
        "CREATE TABLE unreviewed_refresh_data(value BLOB); INSERT INTO unreviewed_refresh_data VALUES(X'00ff');",
        "CREATE INDEX unreviewed_refresh_index ON catalog_operation(kind);",
        "CREATE TRIGGER unreviewed_refresh_trigger AFTER INSERT ON catalog_operation BEGIN SELECT 1; END;",
        "ALTER TABLE catalog_operation ADD COLUMN unreviewed_refresh_authority BLOB;",
        "CREATE TABLE local_recipe_trust_state(singleton INTEGER PRIMARY KEY, revision INTEGER);",
        "CREATE TABLE local_recipe_trust_approval(id TEXT);",

    ])
    func rejectsAlteredSchemaTwentySeven(_ mutation: String) async throws {
        let fixture = try await LocalRecipeTrustMigrationFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        try LocalRecipeTrustMigrationSQL.execute(fixture.url, mutation)
        try LocalRecipeTrustMigrationSQL.execute(fixture.url,
            "PRAGMA wal_checkpoint(TRUNCATE); PRAGMA journal_mode = DELETE;")
        let deleteJournalMode = "SELECT CASE WHEN journal_mode = 'delete' THEN 1 ELSE 0 END FROM pragma_journal_mode"
        try #require(try LocalRecipeTrustMigrationSQL.scalar(fixture.url, deleteJournalMode) == 1)
        let before = try LocalRecipeTrustMigrationSQL.snapshot(fixture.url)
        let error = await #expect(throws: ServiceError.self) {
            _ = try await CatalogStore(catalogURL: fixture.url).load()
        }
        guard let error, case .catalogCorrupt = error else {
            Issue.record("Changed schema 27 must fail as catalog corruption.")
            return
        }
        #expect(try LocalRecipeTrustMigrationSQL.snapshot(fixture.url) == before)
        #expect(try LocalRecipeTrustMigrationSQL.scalar(fixture.url, deleteJournalMode) == 1)
        #expect(!FileManager.default.fileExists(atPath: fixture.backupURL.path))
    }

    @Test("the incoming app advertises its integer current reader independently of document schema")
    func incomingReaderDeclarationIsCurrent() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let decoded = try PropertyListSerialization.propertyList(
            from: Data(contentsOf: root.appendingPathComponent("Resources/App/Info.plist")), format: nil)
        let plist = try #require(decoded as? [String: Any])
        let reader = try #require(plist["IPXeaseCatalogSchemaVersion"] as? NSNumber)
        #expect(CFGetTypeID(reader) != CFBooleanGetTypeID())
        #expect(reader.int32Value == 28)
        #expect(reader.int32Value == CatalogStore.databaseSchemaVersion)
        #expect(reader.intValue != ImageCatalog.currentSchemaVersion)
    }
}

private let localRecipeTrustMigrationTime = Date(timeIntervalSince1970: 1_800_000_028)

private struct LocalRecipeTrustMigrationFixture {
    let root: URL
    let url: URL
    let imageID: UUID
    let sourceID: UUID
    let catalog: ImageCatalog
    let metadata: CatalogMetadataSnapshot
    let sources: [LibrarySource]
    let locations: ImageLocationListing
    let observations: [DiscoveredLibraryImage]
    let checkpoint: FolderReconciliationCheckpoint?
    let userMedia: URL
    let userMediaBytes: Data

    var backupURL: URL { root.appendingPathComponent("catalog.sqlite3.pre-migration-v27-to-v28") }

    static func make() async throws -> Self {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "LocalRecipeTrustCatalogMigration-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        do {
            let url = root.appendingPathComponent("catalog.sqlite3")
            let time = localRecipeTrustMigrationTime
            let imageID = UUID()
            // This is persistence-only fixture state, not physical boot evidence.
            let image = ManagedBootImage(id: imageID, originalFilename: "retained.iso",
                storedFilename: "\(imageID.uuidString).iso", byteCount: 1_024,
                sha256: String(repeating: "a", count: 64), importedAt: time,
                classification: .init(family: .windows11, displayName: "Windows 11 retained Ready image", version: "10.0.26100.1",
                    architecture: .x86_64, supportedFirmware: [.uefiX64],
                    observedFirmware: [.uefiX64], requiredRelativePaths: ["boot/boot.sdi", "sources/boot.wim"],
                    recipeID: "org.pxestudio.windows.x64", kernelArguments: [], detectedBaseFamily: .windows11),
                state: .ready, sourceIntegrityState: .verified,
                sourceIntegrity: .init(byteCount: 1_024, sha256: String(repeating: "a", count: 64), verifiedAt: time),
                extractedAssetIntegrityState: .verified,
                extractedAssetIntegrity: [.init(relativePath: "sources/boot.wim", byteCount: 12,
                    sha256: String(repeating: "b", count: 64))])
            let store = CatalogStore(catalogURL: url)
            try await store.save(ImageCatalog(revision: 27, images: [image]))
            let source = LibrarySource(name: "Retained source", bookmarkData: Data([0x00, 0xff, 0x10, 0x80]),
                folderDisplayHint: "Selected original folder", createdAt: time, updatedAt: time,
                accessPolicy: .persistedBookmark)
            try await store.upsertLibrarySource(source)
            let observation = DiscoveredLibraryImage(id: UUID(), sourceID: source.id,
                relativePath: "Original.iso", filename: "Original.iso", byteCount: image.byteCount,
                modificationDate: time, fileResourceIdentifier: Data([0xff, 0x00]),
                volumeIdentifier: Data([0x80, 0x01]), discoveredAt: time)
            try await store.commitLibrarySourceScan(.init(sourceID: source.id, startedAt: time,
                completedAt: time, outcome: .completed, availability: .available, images: [observation]))
            _ = try await store.commitLibrarySourceObservationReconciliation(.init(sourceID: source.id,
                observationID: observation.id, expectedSourceRevision: 2, bookmarkData: Data([0x00, 0x01, 0xff])),
                commandID: UUID(), observationFingerprintSHA256: observation.observationFingerprintSHA256,
                contentSHA256: image.sha256, verifiedByteCount: image.byteCount, verifiedAt: time)
            let profile = BootProfile(name: "Retained disabled draft", imageID: image.id, isEnabled: false,
                allowedFirmware: [.uefiX64], kernelArguments: ["retained=reviewed"],
                customScript: "echo retained draft", createdAt: time, updatedAt: time)
            let session = ClientSession(client: .init(macAddress: try MACAddress("02:00:00:00:00:27")),
                startedAt: time, stage: .discovered, imageID: image.id, profileID: profile.id,
                events: [.init(sequence: 1, timestamp: time, stage: .discovered, message: "Retained event")])
            let driver = WindowsDriverSourceRecord(sourceKind: .extractedDirectory, sourceName: "Retained VMD source",
                displayHint: "Selected driver directory", sourceSHA256: String(repeating: "d", count: 64),
                sourceByteCount: 128, disposition: .inventoryReady, infRecordCount: 1,
                architectureCount: 1, hardwareIDCount: 1, inspectedAt: time, createdAt: time, updatedAt: time)
            let pending = CatalogOperation(kind: .reinspectManagedWindowsImage, phase: .awaitingAction,
                imageID: image.id, requestedAt: time, updatedAt: time, progressCompleted: 1, progressTotal: 3,
                message: "Retained read-only inspection awaiting operator action")
            let failed = CatalogOperation(kind: .publishCatalog, phase: .failed, imageID: image.id,
                requestedAt: time, updatedAt: time, completedAt: time, progressCompleted: 0,
                progressTotal: 1, message: "Retained publication retry", failureCode: "retained-fixture-failure",
                isRetryable: true)
            let mutations: [CatalogMetadataMutation] = [.upsertProfile(profile), .upsertSession(session),
                .upsertWindowsDriverSource(driver), .upsertOperation(pending), .upsertOperation(failed)]
            for mutation in mutations { _ = try await store.applyCatalogMetadataMutation(mutation) }

            let reconciledSources = try await store.listLibrarySources()
            let reconciled = try #require(reconciledSources.first { $0.id == source.id })
            let authority = try FolderSourceAuthority(source: reconciled, volumeIdentifier: nil,
                rootDevice: 7, rootFileID: 27)
            let generation = FolderScanGeneration(authority: authority,
                processedThrough: .init(volumeHistoryID: UUID(), eventID: 27), startedAt: time)
            _ = try await store.beginSourceGeneration(generation)
            _ = try await store.appendSourcePage(.init(generationID: generation.id, sequence: 0,
                images: [observation], progress: .init(visitedEntries: 1, discoveredImages: 1), isLast: true))
            _ = try await store.finishSourceGeneration(generation.id, currentAuthority: authority, completedAt: time)
            let completedSources = try await store.listLibrarySources()
            let completed = try #require(completedSources.first { $0.id == source.id })
            let pendingAuthority = try FolderSourceAuthority(source: completed, volumeIdentifier: nil,
                rootDevice: 7, rootFileID: 27)
            let pendingGeneration = FolderScanGeneration(authority: pendingAuthority,
                processedThrough: .init(volumeHistoryID: UUID(), eventID: 28), startedAt: time)
            _ = try await store.beginSourceGeneration(pendingGeneration)
            _ = try await store.appendSourcePage(.init(generationID: pendingGeneration.id, sequence: 0,
                images: [observation], progress: .init(visitedEntries: 1, discoveredImages: 1), isLast: false))

            let catalog = try await store.load()
            let metadata = try await store.catalogMetadataSnapshot()
            let sources = try await store.listLibrarySources()
            let locations = try await store.listImageLocations(for: image.id)
            let observations = try await store.listDiscoveredLibraryImages(sourceID: source.id)
            let checkpoint = try await store.sourceReconciliationCheckpoint(sourceID: source.id)
            // Remove the separately reviewed reader-28 trust objects before
            // constructing the genuine prior reader-27 layout.
            try LocalRecipeTrustMigrationSQL.execute(url,
                "DROP TABLE local_recipe_trust_approval; DROP TABLE local_recipe_trust_state; PRAGMA user_version = 27; PRAGMA wal_checkpoint(TRUNCATE);")
            let userMedia = root.appendingPathComponent("user-owned-original.iso")
            let userMediaBytes = Data([0xff, 0x00, 0x31, 0x7e])
            try userMediaBytes.write(to: userMedia)
            return Self(root: root, url: url, imageID: image.id, sourceID: source.id,
                catalog: catalog, metadata: metadata, sources: sources, locations: locations,
                observations: observations, checkpoint: checkpoint,
                userMedia: userMedia, userMediaBytes: userMediaBytes)
        } catch {
            try? FileManager.default.removeItem(at: root)
            throw error
        }
    }
}

private struct LocalRecipeTrustMigrationSnapshot: Equatable {
    let version: Int64
    let schema: [[LocalRecipeTrustMigrationCell]]
    let tables: [String: [Data]]

    // Reader 28 adds only reviewed exact-archive trust objects. All prior
    // DDL and cell bytes remain compared without a normalized model round trip.
    var preTrustSchema: [[LocalRecipeTrustMigrationCell]] {
        schema.filter { row in
            guard row.count > 2, case .textBytes(let table) = row[2] else { return true }
            return table != Data("local_recipe_trust_state".utf8)
                && table != Data("local_recipe_trust_approval".utf8)
        }
    }
    var preTrustTables: [String: [Data]] {
        tables.filter { $0.key != "local_recipe_trust_state" && $0.key != "local_recipe_trust_approval" }
    }
}

private enum LocalRecipeTrustMigrationCell: Codable, Equatable {
    case null
    case integer(Int64)
    case realBits(UInt64)
    case textBytes(Data)
    case blob(Data)
}

private enum LocalRecipeTrustMigrationSQL {
    static func execute(_ url: URL, _ sql: String) throws {
        try withDatabase(url, flags: SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX) { database in
            guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else { throw error(database) }
        }
    }

    static func scalar(_ url: URL, _ sql: String) throws -> Int64 {
        try withDatabase(url, flags: SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX) { database in
            guard case .integer(let value)? = try rows(sql, database: database).first?.first else {
                throw ProbeError.missingValue
            }
            return value
        }
    }

    static func snapshot(_ url: URL) throws -> LocalRecipeTrustMigrationSnapshot {
        try withDatabase(url, flags: SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX) { database in
            guard sqlite3_exec(database, "BEGIN", nil, nil, nil) == SQLITE_OK else { throw error(database) }
            defer { _ = sqlite3_exec(database, "ROLLBACK", nil, nil, nil) }
            guard case .integer(let version)? = try rows("PRAGMA user_version", database: database).first?.first else {
                throw ProbeError.missingValue
            }
            let schema = try rows("SELECT type, name, tbl_name, sql FROM sqlite_schema ORDER BY type, name", database: database)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            var tables: [String: [Data]] = [:]
            for row in schema {
                guard case .textBytes(let kind) = row[0], kind == Data("table".utf8),
                      case .textBytes(let nameBytes) = row[1],
                      let name = String(data: nameBytes, encoding: .utf8) else { continue }
                let escaped = name.replacingOccurrences(of: "\"", with: "\"\"")
                tables[name] = try rows("SELECT * FROM \"\(escaped)\"", database: database)
                    .map { try encoder.encode($0) }.sorted { $0.lexicographicallyPrecedes($1) }
            }
            return LocalRecipeTrustMigrationSnapshot(version: version, schema: schema, tables: tables)
        }
    }

    private static func withDatabase<T>(_ url: URL, flags: Int32, body: (OpaquePointer) throws -> T) throws -> T {
        var database: OpaquePointer?
        let status = sqlite3_open_v2(url.path, &database, flags, nil)
        guard status == SQLITE_OK, let database else {
            if let database { sqlite3_close_v2(database) }
            throw ProbeError.sqlite("Open failed (\(status))")
        }
        defer { sqlite3_close_v2(database) }
        sqlite3_busy_timeout(database, 1_000)
        return try body(database)
    }

    private static func rows(_ sql: String, database: OpaquePointer) throws -> [[LocalRecipeTrustMigrationCell]] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw error(database)
        }
        defer { sqlite3_finalize(statement) }
        var result: [[LocalRecipeTrustMigrationCell]] = []
        var status = sqlite3_step(statement)
        while status == SQLITE_ROW {
            var row: [LocalRecipeTrustMigrationCell] = []
            for column in 0..<sqlite3_column_count(statement) {
                switch sqlite3_column_type(statement, column) {
                case SQLITE_NULL: row.append(.null)
                case SQLITE_INTEGER: row.append(.integer(sqlite3_column_int64(statement, column)))
                case SQLITE_FLOAT: row.append(.realBits(sqlite3_column_double(statement, column).bitPattern))
                case SQLITE_TEXT: row.append(.textBytes(bytes(statement, column)))
                case SQLITE_BLOB: row.append(.blob(bytes(statement, column)))
                default: throw ProbeError.missingValue
                }
            }
            result.append(row)
            guard result.count <= 250_000 else { throw ProbeError.sqlite("Fixture row bound exceeded") }
            status = sqlite3_step(statement)
        }
        guard status == SQLITE_DONE else { throw error(database) }
        return result
    }

    private static func bytes(_ statement: OpaquePointer, _ column: Int32) -> Data {
        let size = Int(sqlite3_column_bytes(statement, column))
        guard size > 0, let pointer = sqlite3_column_blob(statement, column) else { return Data() }
        return Data(bytes: pointer, count: size)
    }

    private static func error(_ database: OpaquePointer) -> ProbeError { .sqlite(String(cString: sqlite3_errmsg(database))) }
    private enum ProbeError: Error { case sqlite(String), missingValue }
}
