import Foundation
import SQLite3
import Testing
@testable import PXEServiceKit

@Test("SQLite catalog round-trips metadata with a durable versioned schema")
func SQLiteCatalogRoundTrip() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let store = CatalogStore(catalogURL: databaseURL)
    let expected = ImageCatalog(revision: 7, images: [catalogTestImage()])

    try await store.save(expected)
    #expect(try await store.load() == expected)

    let header = try Data(contentsOf: databaseURL).prefix(16)
    #expect(header == Data("SQLite format 3\0".utf8))
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 3)
    #expect(try SQLiteCatalogProbe.text(at: databaseURL, sql: "PRAGMA journal_mode")?.lowercased() == "wal")
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'catalog_state'"
    ) == 0)
    for table in [
        "catalog_metadata", "canonical_image", "image_location", "image_observation",
        "library_source", "catalog_operation", "boot_profile", "client_session",
        "boot_recipe", "media_provider", "compatibility_evidence", "image_category", "image_tag",
    ] {
        #expect(try SQLiteCatalogProbe.int(
            at: databaseURL,
            sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = '\(table)'"
        ) == 1)
    }
    let permissions = try FileManager.default.attributesOfItem(atPath: databaseURL.path)[.posixPermissions] as? NSNumber
    #expect(permissions?.intValue == 0o600)
}

@Test("catalog schema 1 migrates through schema 3 with a retained pre-migration backup")
func catalogSchemaOneMigratesToThree() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    try createExactCatalogSchemaOne(at: databaseURL)

    let store = CatalogStore(catalogURL: databaseURL)
    #expect(try await store.listLibrarySources().isEmpty)
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 3)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'catalog_state'"
    ) == 0)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'library_source'"
    ) == 1)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'index' AND name = 'discovered_library_image_source_path'"
    ) == 1)
    let backupURL = preMigrationBackupURL(for: databaseURL, fromVersion: 1)
    #expect(FileManager.default.fileExists(atPath: backupURL.path))
    #expect(try SQLiteCatalogProbe.int(at: backupURL, sql: "PRAGMA user_version") == 1)
    let backupPermissions = try FileManager.default.attributesOfItem(atPath: backupURL.path)[.posixPermissions] as? NSNumber
    #expect(backupPermissions?.intValue == 0o600)
}

@Test("a failed schema 2 migration rolls back its tables and version")
func catalogSchemaTwoMigrationRollback() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    try createExactCatalogSchemaOne(at: databaseURL)

    let failingStore = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 2)
    await #expect(throws: ServiceError.self) { _ = try await failingStore.listLibrarySources() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 1)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'library_source'"
    ) == 0)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'discovered_library_image'"
    ) == 0)

    let recoveryStore = CatalogStore(catalogURL: databaseURL)
    #expect(try await recoveryStore.listLibrarySources().isEmpty)
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 3)
}

@Test("catalog schema 2 upgrades byte-preserving metadata into normalized rows")
func catalogSchemaTwoMigratesToThree() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 29, images: [catalogTestImage()])
    try createExactCatalogSchemaTwo(at: databaseURL, catalog: expected)
    let originalPayload = try SQLiteCatalogProbe.data(
        at: databaseURL,
        sql: "SELECT payload FROM catalog_state WHERE singleton = 1"
    )

    let store = CatalogStore(catalogURL: databaseURL)
    #expect(try await store.load() == expected)
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 3)
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "SELECT count(*) FROM canonical_image") == 1)
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "SELECT count(*) FROM image_observation") == 1)

    let backupURL = preMigrationBackupURL(for: databaseURL, fromVersion: 2)
    #expect(FileManager.default.fileExists(atPath: backupURL.path))
    #expect(try SQLiteCatalogProbe.int(at: backupURL, sql: "PRAGMA user_version") == 2)
    #expect(try SQLiteCatalogProbe.data(
        at: backupURL,
        sql: "SELECT payload FROM catalog_state WHERE singleton = 1"
    ) == originalPayload)
}

@Test("a failed schema 3 migration rolls back every normalized table and keeps its backup")
func catalogSchemaThreeMigrationRollback() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 3, images: [catalogTestImage()])
    try createExactCatalogSchemaTwo(at: databaseURL, catalog: expected)

    let failingStore = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 3)
    await #expect(throws: ServiceError.self) { _ = try await failingStore.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 2)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'catalog_state'"
    ) == 1)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'canonical_image'"
    ) == 0)
    #expect(FileManager.default.fileExists(atPath: preMigrationBackupURL(for: databaseURL, fromVersion: 2).path))

    let recoveredStore = CatalogStore(catalogURL: databaseURL)
    #expect(try await recoveredStore.load() == expected)
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 3)
}

@Test("a symbolic-link migration backup is rejected before schema mutation")
func symbolicLinkMigrationBackupIsRejected() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    try createExactCatalogSchemaTwo(
        at: databaseURL,
        catalog: ImageCatalog(revision: 3, images: [catalogTestImage()])
    )
    let targetURL = root.appendingPathComponent("untrusted-backup-target")
    let sentinel = Data("do-not-overwrite".utf8)
    try sentinel.write(to: targetURL)
    try FileManager.default.createSymbolicLink(
        at: preMigrationBackupURL(for: databaseURL, fromVersion: 2),
        withDestinationURL: targetURL
    )

    let store = CatalogStore(catalogURL: databaseURL)
    await expectCatalogCorrupt { _ = try await store.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 2)
    #expect(try Data(contentsOf: targetURL) == sentinel)
}

@Test("schema 3 reconciles duplicate content without losing managed locations")
func catalogSchemaThreeDuplicateReconciliation() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let first = catalogTestImage()
    let second = catalogTestImage(
        id: UUID(uuidString: "2DA14B02-E6D6-45E4-B580-16187C1566B4")!,
        storedFilename: "duplicate.iso"
    )
    try createExactCatalogSchemaTwo(
        at: databaseURL,
        catalog: ImageCatalog(revision: 8, images: [first, second])
    )

    let store = CatalogStore(catalogURL: databaseURL)
    let migrated = try await store.load()
    #expect(migrated.revision == 8)
    #expect(migrated.images == [first])
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "SELECT count(*) FROM canonical_image") == 1)
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "SELECT count(*) FROM image_location") == 2)
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "SELECT count(*) FROM image_observation") == 2)
}

@Test("legacy JSON catalog migrates once without discarding its backup")
func legacyJSONCatalogMigration() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let legacyURL = root.appendingPathComponent("catalog.json")
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 12, images: [catalogTestImage()])
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    try encoder.encode(expected).write(to: legacyURL, options: .atomic)

    let store = CatalogStore(catalogURL: databaseURL)
    #expect(try await store.load() == expected)
    #expect(FileManager.default.fileExists(atPath: databaseURL.path))
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("catalog.json.migrated-backup").path))
    #expect(!FileManager.default.fileExists(atPath: legacyURL.path))

    // A later write/read uses SQLite, not the archived snapshot.
    var updated = expected
    updated.revision = 13
    try await store.save(updated)
    #expect(try await store.load() == updated)
}

@Test("corrupt legacy JSON is not hidden behind a new empty database")
func corruptLegacyCatalogDoesNotCreateSQLite() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let legacyURL = root.appendingPathComponent("catalog.json")
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    try Data("not-json".utf8).write(to: legacyURL)
    let store = CatalogStore(catalogURL: databaseURL)

    await expectCatalogCorrupt { _ = try await store.load() }
    #expect(!FileManager.default.fileExists(atPath: databaseURL.path))
    #expect(try Data(contentsOf: legacyURL) == Data("not-json".utf8))
}

@Test("invalid SQLite bytes and unsupported schema versions are rejected")
func corruptAndFutureSQLiteCatalogsAreRejected() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }

    let corruptURL = root.appendingPathComponent("corrupt.sqlite3")
    try Data("not-a-sqlite-database".utf8).write(to: corruptURL)
    let corruptStore = CatalogStore(catalogURL: corruptURL)
    await expectCatalogCorrupt { _ = try await corruptStore.load() }

    let futureURL = root.appendingPathComponent("future.sqlite3")
    try SQLiteCatalogProbe.execute(at: futureURL, sql: "PRAGMA user_version = 99")
    let futureStore = CatalogStore(catalogURL: futureURL)
    await expectCatalogCorrupt { _ = try await futureStore.load() }
    #expect(try SQLiteCatalogProbe.int(at: futureURL, sql: "PRAGMA user_version") == 99)
}

@Test("tampered normalized SQLite rows are reported as catalog corruption")
func tamperedNormalizedSQLiteRowIsRejected() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let store = CatalogStore(catalogURL: databaseURL)
    try await store.save(ImageCatalog(revision: 1, images: [catalogTestImage()]))

    try SQLiteCatalogProbe.execute(
        at: databaseURL,
        sql: "UPDATE canonical_image SET os_family = 'tampered'"
    )
    await expectCatalogCorrupt { _ = try await store.load() }
}

@Test("missing normalized metadata and primary locations fail closed")
func missingNormalizedAuthoritativeRowsAreRejected() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }

    let metadataURL = root.appendingPathComponent("metadata.sqlite3")
    let metadataStore = CatalogStore(catalogURL: metadataURL)
    try await metadataStore.save(ImageCatalog(revision: 1, images: [catalogTestImage()]))
    try SQLiteCatalogProbe.execute(at: metadataURL, sql: "DELETE FROM catalog_metadata")
    await expectCatalogCorrupt { _ = try await metadataStore.load() }
    #expect(try SQLiteCatalogProbe.int(at: metadataURL, sql: "SELECT count(*) FROM canonical_image") == 1)

    let locationURL = root.appendingPathComponent("location.sqlite3")
    let locationStore = CatalogStore(catalogURL: locationURL)
    try await locationStore.save(ImageCatalog(revision: 2, images: [catalogTestImage()]))
    try SQLiteCatalogProbe.execute(at: locationURL, sql: "UPDATE image_location SET is_primary = 0")
    await expectCatalogCorrupt { _ = try await locationStore.load() }
    #expect(try SQLiteCatalogProbe.int(at: locationURL, sql: "SELECT count(*) FROM canonical_image") == 1)
}

@Test("a mid-stream normalized read failure cannot become a destructive partial snapshot")
func normalizedReadFailureDoesNotReturnPartialCatalog() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 9, images: [
        catalogTestImage(),
        catalogTestImage(
            id: UUID(uuidString: "2DA14B02-E6D6-45E4-B580-16187C1566B4")!,
            storedFilename: "second.iso",
            sha256: String(repeating: "b", count: 64)
        ),
    ])
    let writer = CatalogStore(catalogURL: databaseURL)
    try await writer.save(expected)

    let failingReader = CatalogStore(catalogURL: databaseURL, failCatalogReadAfterRows: 1)
    await expectCatalogCorrupt { _ = try await failingReader.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "SELECT count(*) FROM canonical_image") == 2)
    #expect(try await writer.load() == expected)
}

@Test("catalog record bounds reject pathological fan-out without changing committed state")
func catalogRecordBoundsPreserveCommittedState() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let store = CatalogStore(catalogURL: databaseURL)
    let committed = ImageCatalog(revision: 41, images: [catalogTestImage()])
    try await store.save(committed)

    var oversizedImage = catalogTestImage()
    oversizedImage.classification.requiredRelativePaths = (0...4_096).map { "assets/\($0)" }
    let oversized = ImageCatalog(revision: 42, images: [oversizedImage])
    await #expect(throws: ServiceError.self) { try await store.save(oversized) }
    #expect(try await store.load() == committed)
}

@Test("a rejected document schema leaves the last committed catalog intact")
func rejectedCatalogSavePreservesCommittedState() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let store = CatalogStore(catalogURL: databaseURL)
    let committed = ImageCatalog(revision: 41, images: [catalogTestImage()])
    try await store.save(committed)

    let unsupported = ImageCatalog(schemaVersion: 999, revision: 42, images: [])
    await expectCatalogCorrupt { try await store.save(unsupported) }
    #expect(try await store.load() == committed)
}

@Test("an empty catalog snapshot remains a read-only operation")
func emptyCatalogLoadDoesNotCreateDatabase() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let store = CatalogStore(catalogURL: databaseURL)

    #expect(try await store.load() == ImageCatalog())
    #expect(!FileManager.default.fileExists(atPath: databaseURL.path))
}

@Test("managed library stores ISO bytes as files and metadata in SQLite")
func managedLibraryKeepsISOBytesOutOfDatabase() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let sourceURL = root.appendingPathComponent("custom-linux.iso")
    let payload = Data(repeating: 0xA5, count: 1_024 * 1_024)
    try payload.write(to: sourceURL)
    let libraryRoot = root.appendingPathComponent("Library", isDirectory: true)
    let library = try ManagedLibrary(root: libraryRoot, mounter: nil)

    let image = try await library.importISO(
        from: sourceURL,
        options: ImportOptions(inspectMountedContents: false, minimumFreeSpaceReserve: 0)
    )
    let storedISO = libraryRoot.appendingPathComponent("Images/\(image.storedFilename)")
    let databaseURL = libraryRoot.appendingPathComponent("catalog.sqlite3")
    #expect(try Data(contentsOf: storedISO) == payload)
    #expect(FileManager.default.fileExists(atPath: databaseURL.path))
    #expect(!FileManager.default.fileExists(atPath: libraryRoot.appendingPathComponent("catalog.json").path))
    let databaseSize = try databaseURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? .max
    #expect(databaseSize < payload.count / 4)
}

private func catalogTestImage(
    id: UUID = UUID(uuidString: "7B8FDC52-08D9-4F0B-8F92-2CC57DAED48D")!,
    storedFilename: String? = nil,
    sha256: String = String(repeating: "a", count: 64)
) -> ManagedBootImage {
    return ManagedBootImage(
        id: id,
        originalFilename: "ubuntu-24.04.2.iso",
        storedFilename: storedFilename ?? "\(id.uuidString).iso",
        byteCount: 1_024,
        sha256: sha256,
        importedAt: Date(timeIntervalSince1970: 1_700_000_000),
        classification: ISOClassification(
            family: .ubuntu,
            displayName: "Ubuntu 24.04.2 LTS",
            version: "24.04.2",
            architecture: .x86_64,
            supportedFirmware: [.bios, .uefiX64, .secureBootX64],
            requiredRelativePaths: ["casper/vmlinuz", "casper/initrd"],
            recipeID: "org.pxestudio.ubuntu.lts",
            kernelArguments: ["ip=dhcp", "boot=casper"]
        ),
        state: .ready
    )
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
        Issue.record("Expected ServiceError.catalogCorrupt, received \(error)")
    }
}

private enum SQLiteCatalogProbe {
    static func execute(at url: URL, sql: String) throws {
        let database = try open(url)
        defer { sqlite3_close_v2(database) }
        guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else {
            throw ProbeError.sqlite(String(cString: sqlite3_errmsg(database)))
        }
    }

    static func int(at url: URL, sql: String) throws -> Int32 {
        let database = try open(url)
        defer { sqlite3_close_v2(database) }
        let statement = try prepare(sql, database: database)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { throw ProbeError.noRow }
        return sqlite3_column_int(statement, 0)
    }

    static func text(at url: URL, sql: String) throws -> String? {
        let database = try open(url)
        defer { sqlite3_close_v2(database) }
        let statement = try prepare(sql, database: database)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { throw ProbeError.noRow }
        guard let value = sqlite3_column_text(statement, 0) else { return nil }
        return String(cString: value)
    }

    static func data(at url: URL, sql: String) throws -> Data? {
        let database = try open(url)
        defer { sqlite3_close_v2(database) }
        let statement = try prepare(sql, database: database)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { throw ProbeError.noRow }
        guard sqlite3_column_type(statement, 0) != SQLITE_NULL else { return nil }
        let count = Int(sqlite3_column_bytes(statement, 0))
        guard count > 0, let bytes = sqlite3_column_blob(statement, 0) else { return Data() }
        return Data(bytes: bytes, count: count)
    }

    static func insertCatalogState(at url: URL, catalog: ImageCatalog) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        let payload = try encoder.encode(catalog)
        let database = try open(url)
        defer { sqlite3_close_v2(database) }
        let statement = try prepare(
            "INSERT INTO catalog_state(singleton, catalog_schema_version, revision, payload, updated_at) VALUES(1, ?, ?, ?, ?)",
            database: database
        )
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_int(statement, 1, Int32(catalog.schemaVersion)) == SQLITE_OK,
              sqlite3_bind_text(statement, 2, String(catalog.revision), -1, sqliteTransientForCatalogTests) == SQLITE_OK else {
            throw ProbeError.sqlite(String(cString: sqlite3_errmsg(database)))
        }
        let bindStatus = payload.withUnsafeBytes {
            sqlite3_bind_blob(statement, 3, $0.baseAddress, Int32($0.count), sqliteTransientForCatalogTests)
        }
        guard bindStatus == SQLITE_OK,
              sqlite3_bind_double(statement, 4, Date(timeIntervalSince1970: 1_700_000_001).timeIntervalSince1970) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw ProbeError.sqlite(String(cString: sqlite3_errmsg(database)))
        }
    }

    private static func open(_ url: URL) throws -> OpaquePointer {
        var database: OpaquePointer?
        let status = sqlite3_open_v2(
            url.path,
            &database,
            SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX,
            nil
        )
        guard status == SQLITE_OK, let database else {
            if let database { sqlite3_close_v2(database) }
            throw ProbeError.sqlite("open failed with SQLite status \(status)")
        }
        return database
    }

    private static func prepare(_ sql: String, database: OpaquePointer) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw ProbeError.sqlite(String(cString: sqlite3_errmsg(database)))
        }
        return statement
    }

    private enum ProbeError: Error {
        case sqlite(String)
        case noRow
    }
}

private func makeCatalogTestDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("PXECatalogStoreTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func createExactCatalogSchemaOne(at url: URL) throws {
    try SQLiteCatalogProbe.execute(
        at: url,
        sql: """
            CREATE TABLE catalog_state (
                singleton INTEGER PRIMARY KEY NOT NULL CHECK (singleton = 1),
                catalog_schema_version INTEGER NOT NULL CHECK (catalog_schema_version > 0),
                revision TEXT NOT NULL CHECK (length(revision) > 0),
                payload BLOB NOT NULL,
                updated_at REAL NOT NULL
            ) WITHOUT ROWID;
            PRAGMA user_version = 1;
            """
    )
}

private func createExactCatalogSchemaTwo(at url: URL, catalog: ImageCatalog) throws {
    try createExactCatalogSchemaOne(at: url)
    try SQLiteCatalogProbe.execute(
        at: url,
        sql: """
            CREATE TABLE library_source (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                name TEXT NOT NULL CHECK (length(name) BETWEEN 1 AND 120),
                enabled INTEGER NOT NULL CHECK (enabled IN (0, 1)),
                bookmark BLOB NOT NULL CHECK (length(bookmark) BETWEEN 1 AND 65536),
                bookmark_sha256 TEXT NOT NULL CHECK (length(bookmark_sha256) = 64),
                folder_display_hint TEXT NOT NULL CHECK (length(folder_display_hint) BETWEEN 1 AND 512),
                recursive INTEGER NOT NULL CHECK (recursive IN (0, 1)),
                include_patterns BLOB NOT NULL CHECK (length(include_patterns) BETWEEN 2 AND 8192),
                exclude_patterns BLOB NOT NULL CHECK (length(exclude_patterns) BETWEEN 2 AND 8192),
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                last_scan_attempted_at REAL,
                last_scan_succeeded_at REAL,
                availability TEXT NOT NULL,
                error_code TEXT,
                error_message TEXT,
                volume_identifier_hint TEXT,
                bookmark_is_stale INTEGER NOT NULL CHECK (bookmark_is_stale IN (0, 1))
            ) WITHOUT ROWID;
            CREATE UNIQUE INDEX library_source_bookmark_digest ON library_source(bookmark_sha256);
            CREATE TABLE discovered_library_image (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                source_id TEXT NOT NULL,
                relative_path TEXT NOT NULL CHECK (length(relative_path) BETWEEN 1 AND 255),
                filename TEXT NOT NULL CHECK (length(filename) BETWEEN 1 AND 255),
                byte_count INTEGER NOT NULL CHECK (byte_count > 0),
                modification_date REAL NOT NULL,
                file_resource_identifier BLOB,
                volume_identifier BLOB,
                discovered_at REAL NOT NULL,
                FOREIGN KEY(source_id) REFERENCES library_source(id) ON DELETE CASCADE
            ) WITHOUT ROWID;
            CREATE UNIQUE INDEX discovered_library_image_source_path
                ON discovered_library_image(source_id, relative_path COLLATE NOCASE);
            CREATE INDEX discovered_library_image_filename
                ON discovered_library_image(filename COLLATE NOCASE);
            PRAGMA user_version = 2;
            """
    )
    try SQLiteCatalogProbe.insertCatalogState(at: url, catalog: catalog)
}

private func preMigrationBackupURL(for databaseURL: URL, fromVersion: Int32) -> URL {
    databaseURL.deletingLastPathComponent().appendingPathComponent(
        "\(databaseURL.lastPathComponent).pre-migration-v\(fromVersion)-to-v3"
    )
}

private let sqliteTransientForCatalogTests = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
