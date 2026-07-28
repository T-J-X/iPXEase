import Foundation
import SQLite3
import Testing
import PXECore
@testable import PXEServiceKit

@Test("SQLite catalog round-trips metadata with a durable versioned schema")
func SQLiteCatalogRoundTrip() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let store = CatalogStore(catalogURL: databaseURL)

    let image = PXECore.CanonicalImage(
        id: UUID(),
        contentSHA256: String(repeating: "a", count: 64),
        byteCount: 1024,
        displayName: "Ubuntu Test",
        classification: PXECore.OperatingSystemDescriptor(family: .ubuntu, name: "Ubuntu Test", release: "24.04", architecture: .x86_64),
        state: .ready,
        statusMessage: nil,
        importedAt: Date(),
        updatedAt: Date(),
        locations: []
    )

    try await store.saveCanonicalImage(image)
    
    let (images, _) = try await store.listCanonicalImages()
    #expect(images.count == 1)
    #expect(images[0].id == image.id)
    #expect(images[0].displayName == "Ubuntu Test")

    let header = try Data(contentsOf: databaseURL).prefix(16)
    #expect(header == Data("SQLite format 3\0".utf8))
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 4)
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
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 4)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'catalog_state'"
    ) == 1)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'library_source'"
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

    let recoveryStore = CatalogStore(catalogURL: databaseURL)
    #expect(try await recoveryStore.listLibrarySources().isEmpty)
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 4)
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
    let (images, _) = try await store.listCanonicalImages()
    #expect(images.count == 1)
    #expect(images[0].contentSHA256 == expected.images[0].sha256)
    
    #expect(FileManager.default.fileExists(atPath: databaseURL.path))
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("catalog.json.migrated-backup").path))
    #expect(!FileManager.default.fileExists(atPath: legacyURL.path))
}

@Test("corrupt legacy JSON is not hidden behind a new empty database")
func corruptLegacyCatalogDoesNotCreateSQLite() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let legacyURL = root.appendingPathComponent("catalog.json")
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    try Data("not-json".utf8).write(to: legacyURL)
    let store = CatalogStore(catalogURL: databaseURL)

    await expectCatalogCorrupt { _ = try await store.listCanonicalImages() }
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
    await expectCatalogCorrupt { _ = try await corruptStore.listCanonicalImages() }

    let futureURL = root.appendingPathComponent("future.sqlite3")
    try SQLiteCatalogProbe.execute(at: futureURL, sql: "PRAGMA user_version = 99")
    let futureStore = CatalogStore(catalogURL: futureURL)
    await expectCatalogCorrupt { _ = try await futureStore.listCanonicalImages() }
    #expect(try SQLiteCatalogProbe.int(at: futureURL, sql: "PRAGMA user_version") == 99)
}

@Test("an empty catalog snapshot remains a read-only operation")
func emptyCatalogLoadDoesNotCreateDatabase() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let store = CatalogStore(catalogURL: databaseURL)

    let (images, _) = try await store.listCanonicalImages()
    #expect(images.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: databaseURL.path))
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
        guard let text = sqlite3_column_text(statement, 0) else { return nil }
        return String(cString: text)
    }

    private static func open(_ url: URL) throws -> OpaquePointer? {
        var database: OpaquePointer?
        guard sqlite3_open_v2(
            url.path,
            &database,
            SQLITE_OPEN_READWRITE,
            nil
        ) == SQLITE_OK else {
            let error = String(cString: sqlite3_errmsg(database))
            sqlite3_close_v2(database)
            throw ProbeError.sqlite(error)
        }
        return database
    }

    private static func prepare(_ sql: String, database: OpaquePointer?) throws -> OpaquePointer? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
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
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

private func createExactCatalogSchemaOne(at databaseURL: URL) throws {
    var database: OpaquePointer?
    guard sqlite3_open_v2(
        databaseURL.path,
        &database,
        SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE,
        nil
    ) == SQLITE_OK else {
        throw ServiceError.catalogCorrupt("Unable to create schema 1 test database")
    }
    defer { sqlite3_close_v2(database) }

    let sql = """
    PRAGMA journal_mode = WAL;
    PRAGMA user_version = 1;

    CREATE TABLE catalog_state (
        singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
        revision INTEGER NOT NULL,
        payload BLOB NOT NULL
    );
    """
    guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else {
        throw ServiceError.catalogCorrupt("Failed to initialize schema 1")
    }
}
