import Darwin
import Foundation
import SQLite3

/// Durable metadata storage for the managed image library.
///
/// ISO bytes and extracted assets remain ordinary files in the managed library.
/// SQLite stores only the canonical, Codable catalog document and independently
/// indexed schema/revision metadata so a torn or tampered record cannot be
/// accepted silently.
public actor CatalogStore {
    public let catalogURL: URL

    private static let databaseSchemaVersion: Int32 = 1
    private static let maximumCatalogBytes = 64 * 1_024 * 1_024
    private static let legacyFilename = "catalog.json"
    private static let legacyBackupFilename = "catalog.json.migrated-backup"

    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(catalogURL: URL) {
        self.catalogURL = catalogURL
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    public func load() throws -> ImageCatalog {
        let fileManager = FileManager.default
        let legacyURL = legacyCatalogURL
        let databaseExists = fileManager.fileExists(atPath: catalogURL.path)
        let legacyExists = legacyURL.map { fileManager.fileExists(atPath: $0.path) } ?? false

        // Preserve the old read-only behavior for a brand-new library: merely
        // requesting a snapshot does not create metadata files.
        guard databaseExists || legacyExists else { return ImageCatalog() }

        // Decode before creating a database so a corrupt legacy file is never
        // hidden behind a newly-created empty SQLite catalog.
        let predecodedLegacy: ImageCatalog?
        if !databaseExists, let legacyURL, legacyExists {
            predecodedLegacy = try decodeLegacyCatalog(at: legacyURL)
        } else {
            predecodedLegacy = nil
        }

        var migratedLegacy = false
        let catalog = try withDatabase(allowCreate: legacyExists) { database in
            try configureAndMigrate(database, operation: .read)
            if let current = try readCatalog(from: database) {
                return current
            }

            let legacy: ImageCatalog?
            if let predecodedLegacy {
                legacy = predecodedLegacy
            } else if let legacyURL, legacyExists {
                // This also recovers an interrupted migration that created the
                // SQLite schema but did not commit the legacy record.
                legacy = try decodeLegacyCatalog(at: legacyURL)
            } else {
                legacy = nil
            }

            guard let legacy else { return ImageCatalog() }
            try writeCatalog(legacy, to: database)
            migratedLegacy = true
            return legacy
        }

        if migratedLegacy, let legacyURL {
            archiveMigratedLegacyCatalog(at: legacyURL)
        }
        return catalog
    }

    public func save(_ catalog: ImageCatalog) throws {
        guard catalog.schemaVersion == ImageCatalog.currentSchemaVersion else {
            throw ServiceError.catalogCorrupt(
                "Unsupported catalog document schema version \(catalog.schemaVersion)."
            )
        }

        // A direct writer must not strand or silently replace a legacy catalog.
        // ManagedLibrary normally loads before mutating, but CatalogStore's
        // public API preserves the same migration guarantee on its own.
        if !FileManager.default.fileExists(atPath: catalogURL.path),
           let legacyURL = legacyCatalogURL,
           FileManager.default.fileExists(atPath: legacyURL.path) {
            _ = try load()
        }

        let directory = catalogURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            throw ServiceError.importFailed("Could not create the catalog directory: \(error.localizedDescription)")
        }

        try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
            try writeCatalog(catalog, to: database)
        }
    }

    // MARK: - Database lifecycle

    private enum DatabaseOperation {
        case read
        case write
    }

    private func withDatabase<Result>(
        allowCreate: Bool,
        _ body: (OpaquePointer) throws -> Result
    ) throws -> Result {
        try rejectSymbolicLinkIfPresent(at: catalogURL)

        var database: OpaquePointer?
        var flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        if allowCreate { flags |= SQLITE_OPEN_CREATE }
        let status = sqlite3_open_v2(catalogURL.path, &database, flags, nil)
        guard status == SQLITE_OK, let database else {
            let message = database.map { String(cString: sqlite3_errmsg($0)) } ?? "SQLite could not open the file."
            if let database { sqlite3_close_v2(database) }
            throw sqliteError(code: status, message: message, context: "open the catalog", operation: .read)
        }
        defer { sqlite3_close_v2(database) }

        sqlite3_extended_result_codes(database, 1)
        sqlite3_busy_timeout(database, 5_000)
        guard chmod(catalogURL.path, S_IRUSR | S_IWUSR) == 0 else {
            throw ServiceError.importFailed("Could not restrict the catalog database permissions.")
        }
        return try body(database)
    }

    private func configureAndMigrate(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        try execute("PRAGMA foreign_keys = ON", on: database, operation: operation)
        try verifyIntegrity(of: database)

        let version = try scalarInt32("PRAGMA user_version", on: database, operation: .read)
        guard version >= 0, version <= Self.databaseSchemaVersion else {
            throw ServiceError.catalogCorrupt(
                "Unsupported SQLite catalog schema version \(version); this build supports \(Self.databaseSchemaVersion)."
            )
        }

        // Configure durability before the first schema/data transaction. WAL is
        // persistent; FULL sync protects both WAL commits and checkpoints.
        try execute("PRAGMA journal_mode = WAL", on: database, operation: operation)
        try execute("PRAGMA synchronous = FULL", on: database, operation: operation)
        try execute("PRAGMA wal_autocheckpoint = 1000", on: database, operation: operation)

        switch version {
        case 0:
            guard try userTableCount(in: database) == 0 else {
                throw ServiceError.catalogCorrupt(
                    "The catalog is an unversioned SQLite database containing unknown tables."
                )
            }
            try migrateFromVersionZero(database, operation: operation)
        case Self.databaseSchemaVersion:
            break
        default:
            // Future migrations are deliberately explicit and sequential. A
            // version is never bumped unless its transaction commits.
            throw ServiceError.catalogCorrupt("No migration is available from SQLite schema version \(version).")
        }

        try verifyExpectedSchema(in: database)
    }

    private func migrateFromVersionZero(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN EXCLUSIVE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        try execute(
            """
            CREATE TABLE catalog_state (
                singleton INTEGER PRIMARY KEY NOT NULL CHECK (singleton = 1),
                catalog_schema_version INTEGER NOT NULL CHECK (catalog_schema_version > 0),
                revision TEXT NOT NULL CHECK (length(revision) > 0),
                payload BLOB NOT NULL,
                updated_at REAL NOT NULL
            ) WITHOUT ROWID
            """,
            on: database,
            operation: operation
        )
        try execute(
            "PRAGMA user_version = \(Self.databaseSchemaVersion)",
            on: database,
            operation: operation
        )
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    // MARK: - Catalog record

    private func readCatalog(from database: OpaquePointer) throws -> ImageCatalog? {
        let sql = "SELECT singleton, catalog_schema_version, revision, payload FROM catalog_state ORDER BY singleton"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "read the catalog", operation: .read)
        }
        defer { sqlite3_finalize(statement) }

        let firstStep = sqlite3_step(statement)
        if firstStep == SQLITE_DONE { return nil }
        guard firstStep == SQLITE_ROW else {
            throw currentSQLiteError(database, context: "read the catalog", operation: .read)
        }

        guard sqlite3_column_int(statement, 0) == 1 else {
            throw ServiceError.catalogCorrupt("The catalog singleton key is invalid.")
        }
        let storedSchemaVersion = Int(sqlite3_column_int(statement, 1))
        guard let revisionBytes = sqlite3_column_text(statement, 2) else {
            throw ServiceError.catalogCorrupt("The catalog revision is missing.")
        }
        let storedRevisionText = String(cString: revisionBytes)
        guard let storedRevision = UInt64(storedRevisionText) else {
            throw ServiceError.catalogCorrupt("The catalog revision is invalid.")
        }

        let payloadCount = Int(sqlite3_column_bytes(statement, 3))
        guard payloadCount > 0, payloadCount <= Self.maximumCatalogBytes,
              let payloadBytes = sqlite3_column_blob(statement, 3) else {
            throw ServiceError.catalogCorrupt("The catalog payload is empty or exceeds the safety limit.")
        }
        let payload = Data(bytes: payloadBytes, count: payloadCount)

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw ServiceError.catalogCorrupt("The catalog contains more than one state record.")
        }

        let catalog: ImageCatalog
        do {
            catalog = try decoder.decode(ImageCatalog.self, from: payload)
        } catch {
            throw ServiceError.catalogCorrupt("The catalog payload cannot be decoded: \(error.localizedDescription)")
        }
        guard catalog.schemaVersion == ImageCatalog.currentSchemaVersion,
              catalog.schemaVersion == storedSchemaVersion else {
            throw ServiceError.catalogCorrupt(
                "Unsupported or inconsistent catalog document schema version \(catalog.schemaVersion)."
            )
        }
        guard catalog.revision == storedRevision else {
            throw ServiceError.catalogCorrupt("The catalog revision metadata does not match its payload.")
        }
        return catalog
    }

    private func writeCatalog(_ catalog: ImageCatalog, to database: OpaquePointer) throws {
        guard catalog.schemaVersion == ImageCatalog.currentSchemaVersion else {
            throw ServiceError.catalogCorrupt(
                "Unsupported catalog document schema version \(catalog.schemaVersion)."
            )
        }
        let payload: Data
        do {
            payload = try encoder.encode(catalog)
        } catch {
            throw ServiceError.importFailed("Could not encode the image catalog: \(error.localizedDescription)")
        }
        guard payload.count <= Self.maximumCatalogBytes else {
            throw ServiceError.importFailed("The image catalog exceeds the 64 MiB safety limit.")
        }

        var committed = false
        try execute("BEGIN IMMEDIATE", on: database, operation: .write)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }

        let sql = """
            INSERT INTO catalog_state(singleton, catalog_schema_version, revision, payload, updated_at)
            VALUES(1, ?, ?, ?, ?)
            ON CONFLICT(singleton) DO UPDATE SET
                catalog_schema_version = excluded.catalog_schema_version,
                revision = excluded.revision,
                payload = excluded.payload,
                updated_at = excluded.updated_at
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare a catalog write", operation: .write)
        }
        defer { sqlite3_finalize(statement) }

        guard sqlite3_bind_int(statement, 1, Int32(catalog.schemaVersion)) == SQLITE_OK,
              sqlite3_bind_text(statement, 2, String(catalog.revision), -1, sqliteTransient) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind catalog metadata", operation: .write)
        }
        let bindStatus = payload.withUnsafeBytes { bytes in
            sqlite3_bind_blob(statement, 3, bytes.baseAddress, Int32(bytes.count), sqliteTransient)
        }
        guard bindStatus == SQLITE_OK,
              sqlite3_bind_double(statement, 4, Date().timeIntervalSince1970) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind the catalog payload", operation: .write)
        }
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "write the catalog", operation: .write)
        }

        try execute("COMMIT", on: database, operation: .write)
        committed = true
    }

    // MARK: - Legacy JSON migration

    private var legacyCatalogURL: URL? {
        guard catalogURL.lastPathComponent != Self.legacyFilename else { return nil }
        return catalogURL.deletingLastPathComponent().appendingPathComponent(Self.legacyFilename)
    }

    private func decodeLegacyCatalog(at url: URL) throws -> ImageCatalog {
        do {
            let data = try Data(contentsOf: url, options: [.mappedIfSafe])
            let catalog = try decoder.decode(ImageCatalog.self, from: data)
            guard catalog.schemaVersion == ImageCatalog.currentSchemaVersion else {
                throw ServiceError.catalogCorrupt(
                    "Unsupported legacy catalog schema version \(catalog.schemaVersion)."
                )
            }
            return catalog
        } catch let error as ServiceError {
            throw error
        } catch {
            throw ServiceError.catalogCorrupt("The legacy JSON catalog cannot be decoded: \(error.localizedDescription)")
        }
    }

    private func archiveMigratedLegacyCatalog(at legacyURL: URL) {
        let fileManager = FileManager.default
        var backupURL = legacyURL.deletingLastPathComponent().appendingPathComponent(Self.legacyBackupFilename)
        if fileManager.fileExists(atPath: backupURL.path) {
            backupURL = legacyURL.deletingLastPathComponent()
                .appendingPathComponent("\(Self.legacyBackupFilename)-\(UUID().uuidString)")
        }
        // The SQLite transaction is already durable. A failed rename leaves the
        // original JSON in place as an additional backup; it is never preferred
        // over a populated SQLite catalog on subsequent loads.
        try? fileManager.moveItem(at: legacyURL, to: backupURL)
    }

    // MARK: - SQLite validation helpers

    private func verifyIntegrity(of database: OpaquePointer) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "PRAGMA quick_check(1)", -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(database, context: "check catalog integrity", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW,
              let resultBytes = sqlite3_column_text(statement, 0),
              String(cString: resultBytes) == "ok",
              sqlite3_step(statement) == SQLITE_DONE else {
            throw ServiceError.catalogCorrupt("SQLite integrity checking failed.")
        }
    }

    private func verifyExpectedSchema(in database: OpaquePointer) throws {
        let sql = "SELECT 1 FROM sqlite_schema WHERE type = 'table' AND name = 'catalog_state'"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "verify the catalog schema", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else {
            throw ServiceError.catalogCorrupt("SQLite schema version is set but catalog_state is missing.")
        }
    }

    private func userTableCount(in database: OpaquePointer) throws -> Int {
        let sql = "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name NOT LIKE 'sqlite_%'"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "inspect the catalog schema", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else {
            throw currentSQLiteError(database, context: "inspect the catalog schema", operation: .read)
        }
        return Int(sqlite3_column_int(statement, 0))
    }

    private func scalarInt32(
        _ sql: String,
        on database: OpaquePointer,
        operation: DatabaseOperation
    ) throws -> Int32 {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "read catalog metadata", operation: operation)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else {
            throw currentSQLiteError(database, context: "read catalog metadata", operation: operation)
        }
        return sqlite3_column_int(statement, 0)
    }

    private func execute(
        _ sql: String,
        on database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        let status = sqlite3_exec(database, sql, nil, nil, nil)
        guard status == SQLITE_OK else {
            throw currentSQLiteError(database, context: "execute catalog database operation", operation: operation)
        }
    }

    private func rejectSymbolicLinkIfPresent(at url: URL) throws {
        var info = stat()
        if lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFLNK {
            throw ServiceError.catalogCorrupt("The catalog database path is a symbolic link.")
        }
    }

    private func currentSQLiteError(
        _ database: OpaquePointer,
        context: String,
        operation: DatabaseOperation
    ) -> ServiceError {
        sqliteError(
            code: sqlite3_extended_errcode(database),
            message: String(cString: sqlite3_errmsg(database)),
            context: context,
            operation: operation
        )
    }

    private func sqliteError(
        code: Int32,
        message: String,
        context: String,
        operation: DatabaseOperation
    ) -> ServiceError {
        let primaryCode = code & 0xFF
        if operation == .read || primaryCode == SQLITE_CORRUPT || primaryCode == SQLITE_NOTADB || primaryCode == SQLITE_SCHEMA {
            return .catalogCorrupt("Could not \(context): \(message) (SQLite \(code)).")
        }
        return .importFailed("Could not \(context): \(message) (SQLite \(code)).")
    }
}

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
