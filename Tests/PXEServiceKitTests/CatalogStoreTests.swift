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
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 2)
    #expect(try SQLiteCatalogProbe.text(at: databaseURL, sql: "PRAGMA journal_mode")?.lowercased() == "wal")
    let permissions = try FileManager.default.attributesOfItem(atPath: databaseURL.path)[.posixPermissions] as? NSNumber
    #expect(permissions?.intValue == 0o600)
}

@Test("catalog schema 1 migrates to source schema 2 without replacing catalog state")
func catalogSchemaOneMigratesToTwo() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    try createExactCatalogSchemaOne(at: databaseURL)

    let store = CatalogStore(catalogURL: databaseURL)
    #expect(try await store.listLibrarySources().isEmpty)
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 2)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'catalog_state'"
    ) == 1)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'library_source'"
    ) == 1)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'index' AND name = 'discovered_library_image_source_path'"
    ) == 1)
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
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 2)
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

@Test("tampered SQLite payloads are reported as catalog corruption")
func tamperedSQLitePayloadIsRejected() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let store = CatalogStore(catalogURL: databaseURL)
    try await store.save(ImageCatalog(revision: 1, images: [catalogTestImage()]))

    try SQLiteCatalogProbe.execute(
        at: databaseURL,
        sql: "UPDATE catalog_state SET payload = x'00' WHERE singleton = 1"
    )
    await expectCatalogCorrupt { _ = try await store.load() }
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

private func catalogTestImage() -> ManagedBootImage {
    let id = UUID(uuidString: "7B8FDC52-08D9-4F0B-8F92-2CC57DAED48D")!
    return ManagedBootImage(
        id: id,
        originalFilename: "ubuntu-24.04.2.iso",
        storedFilename: "\(id.uuidString).iso",
        byteCount: 1_024,
        sha256: String(repeating: "a", count: 64),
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
