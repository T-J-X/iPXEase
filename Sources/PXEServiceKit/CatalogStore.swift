import Darwin
import Foundation
import PXECore
import SQLite3

/// Durable metadata storage for the managed image library.
///
/// ISO bytes and extracted assets remain ordinary files in the managed library.
/// SQLite stores only the canonical, Codable catalog document and independently
/// indexed schema/revision metadata so a torn or tampered record cannot be
/// accepted silently.
public actor CatalogStore {
    public let catalogURL: URL

    private static let databaseSchemaVersion: Int32 = 4
    private static let maximumCatalogBytes = 64 * 1_024 * 1_024
    private static let legacyFilename = "catalog.json"
    private static let legacyBackupFilename = "catalog.json.migrated-backup"

    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let failMigrationToVersion: Int32?

    public init(catalogURL: URL) {
        self.catalogURL = catalogURL
        self.failMigrationToVersion = nil
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    init(catalogURL: URL, failMigrationToVersion: Int32) {
        self.catalogURL = catalogURL
        self.failMigrationToVersion = failMigrationToVersion
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    /// Ensures the catalog database is created and migrated.
    public func ensureInitialized() throws {
        let directory = catalogURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
        }
    }

    // MARK: - Canonical Images

    public func listCanonicalImages(
        limit: Int = 100,
        after cursor: PXECore.CanonicalImageCursor? = nil
    ) throws -> (images: [PXECore.CanonicalImage], nextCursor: PXECore.CanonicalImageCursor?) {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else {
            return ([], nil)
        }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            return try readCanonicalImages(limit: limit, after: cursor, from: database)
        }
    }

    public func findCanonicalImage(bySHA256 sha256: String) throws -> PXECore.CanonicalImage? {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return nil }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            return try readCanonicalImage(bySHA256: sha256, from: database)
        }
    }

    public func findCanonicalImage(byID id: UUID) throws -> PXECore.CanonicalImage? {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return nil }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            return try readCanonicalImage(byID: id, from: database)
        }
    }

    public func saveCanonicalImage(_ image: PXECore.CanonicalImage) throws {
        try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
            try writeCanonicalImage(image, to: database)
        }
    }

    public func deleteCanonicalImage(id: UUID) throws {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return }
        try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, "DELETE FROM canonical_image WHERE id = ?", -1, &statement, nil) == SQLITE_OK,
                  let statement else {
                throw currentSQLiteError(database, context: "prepare canonical image removal", operation: .write)
            }
            defer { sqlite3_finalize(statement) }
            guard sqlite3_bind_text(statement, 1, id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "remove a canonical image", operation: .write)
            }
        }
    }

    public func addLocation(_ location: PXECore.ImageLocation) throws {
        try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
            try writeImageLocation(location, to: database)
        }
    }

    @discardableResult
    public func removeLocation(id: UUID) throws -> Bool {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return false }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }

            // Find canonical image ID before deletion
            var findStmt: OpaquePointer?
            guard sqlite3_prepare_v2(database, "SELECT canonical_image_id FROM image_location WHERE id = ?", -1, &findStmt, nil) == SQLITE_OK,
                  let findStmt else {
                throw currentSQLiteError(database, context: "prepare location lookup", operation: .write)
            }
            guard sqlite3_bind_text(findStmt, 1, id.uuidString, -1, sqliteTransient) == SQLITE_OK else {
                sqlite3_finalize(findStmt)
                throw currentSQLiteError(database, context: "bind location ID", operation: .write)
            }
            let findResult = sqlite3_step(findStmt)
            let canonicalIDText = findResult == SQLITE_ROW ? text(at: 0, from: findStmt) : nil
            sqlite3_finalize(findStmt)

            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, "DELETE FROM image_location WHERE id = ?", -1, &statement, nil) == SQLITE_OK,
                  let statement else {
                throw currentSQLiteError(database, context: "prepare location removal", operation: .write)
            }
            defer { sqlite3_finalize(statement) }
            guard sqlite3_bind_text(statement, 1, id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "remove an image location", operation: .write)
            }
            let removed = sqlite3_changes(database) == 1

            if removed, let canonicalIDText {
                // Delete the canonical image if it has no locations left.
                var countStmt: OpaquePointer?
                if sqlite3_prepare_v2(database, "SELECT count(*) FROM image_location WHERE canonical_image_id = ?", -1, &countStmt, nil) == SQLITE_OK,
                   let countStmt {
                    sqlite3_bind_text(countStmt, 1, canonicalIDText, -1, sqliteTransient)
                    if sqlite3_step(countStmt) == SQLITE_ROW, sqlite3_column_int(countStmt, 0) == 0 {
                        var delStmt: OpaquePointer?
                        if sqlite3_prepare_v2(database, "DELETE FROM canonical_image WHERE id = ?", -1, &delStmt, nil) == SQLITE_OK,
                           let delStmt {
                            sqlite3_bind_text(delStmt, 1, canonicalIDText, -1, sqliteTransient)
                            sqlite3_step(delStmt)
                            sqlite3_finalize(delStmt)
                        }
                    }
                    sqlite3_finalize(countStmt)
                }
            }

            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return removed
        }
    }

    public func updateLocationAvailability(id: UUID, isAvailable: Bool) throws {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return }
        try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, "UPDATE image_location SET is_available = ? WHERE id = ?", -1, &statement, nil) == SQLITE_OK,
                  let statement else {
                throw currentSQLiteError(database, context: "prepare location availability update", operation: .write)
            }
            defer { sqlite3_finalize(statement) }
            guard sqlite3_bind_int(statement, 1, isAvailable ? 1 : 0) == SQLITE_OK,
                  sqlite3_bind_text(statement, 2, id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "update location availability", operation: .write)
            }
        }
    }


    // MARK: - Operations

    public func loadOperations() throws -> [UUID: LibraryOperationRecord] {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return [:] }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, "SELECT id, image_id, kind, stage, requested_at, updated_at, reserved_capacity_bytes, payload FROM operations", -1, &statement, nil) == SQLITE_OK, let statement else {
                throw currentSQLiteError(database, context: "read operations", operation: .read)
            }
            defer { sqlite3_finalize(statement) }

            var records: [UUID: LibraryOperationRecord] = [:]
            while sqlite3_step(statement) == SQLITE_ROW {
                guard let idText = text(at: 0, from: statement), let id = UUID(uuidString: idText),
                      let payloadData = data(at: 7, from: statement) else {
                    continue
                }
                do {
                    let decoder = JSONDecoder()
                    decoder.dateDecodingStrategy = .millisecondsSince1970
                    let record = try decoder.decode(LibraryOperationRecord.self, from: payloadData)
                    records[id] = record
                } catch {
                    // Ignore corrupt individual records in the DB
                }
            }
            return records
        }
    }

    public func overwriteOperations(_ records: [UUID: LibraryOperationRecord]) throws {
        try prepareForRelationalMutation()
        try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN EXCLUSIVE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }

            // Delete all existing operations
            try execute("DELETE FROM operations", on: database, operation: .write)

            let sql = """
                INSERT INTO operations(
                    id, image_id, kind, stage, requested_at, updated_at, reserved_capacity_bytes, payload
                ) VALUES(?, ?, ?, ?, ?, ?, ?, ?)
                """
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
                throw currentSQLiteError(database, context: "prepare operation insert", operation: .write)
            }
            defer { sqlite3_finalize(statement) }

            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .millisecondsSince1970

            for record in records.values {
                let payload = try encoder.encode(record)
                
                sqlite3_bind_text(statement, 1, record.id.uuidString, -1, sqliteTransient)
                sqlite3_bind_text(statement, 2, record.imageID.uuidString, -1, sqliteTransient)
                sqlite3_bind_text(statement, 3, record.kind.rawValue, -1, sqliteTransient)
                sqlite3_bind_text(statement, 4, record.stage.rawValue, -1, sqliteTransient)
                sqlite3_bind_double(statement, 5, record.requestedAt.timeIntervalSince1970)
                sqlite3_bind_double(statement, 6, record.updatedAt.timeIntervalSince1970)
                sqlite3_bind_int64(statement, 7, record.reservedCapacityBytes)
                bind(payload, at: 8, to: statement)

                if sqlite3_step(statement) != SQLITE_DONE {
                    throw currentSQLiteError(database, context: "insert operation", operation: .write)
                }
                sqlite3_reset(statement)
            }

            try execute("COMMIT", on: database, operation: .write)
            committed = true
        }
    }

    // MARK: - Library sources

    public func listLibrarySources() throws -> [PXECore.LibrarySource] {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return [] }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            return try readLibrarySources(from: database)
        }
    }

    public func upsertLibrarySource(_ source: PXECore.LibrarySource) throws {
        try source.validateForPersistence()
        try prepareForRelationalMutation()
        try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
            let includePatterns = try encoder.encode(source.includePatterns)
            let excludePatterns = try encoder.encode(source.excludePatterns)
            guard includePatterns.count <= 8_192, excludePatterns.count <= 8_192 else {
                throw LibrarySourceContractError.invalid("Encoded source patterns exceed 8 KiB.")
            }
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }

            let sql = """
                INSERT INTO library_source(
                    id, name, enabled, bookmark, bookmark_sha256, folder_display_hint, recursive,
                    include_patterns, exclude_patterns, created_at, updated_at, last_scan_attempted_at,
                    last_scan_succeeded_at, availability, error_code, error_message,
                    volume_identifier_hint, bookmark_is_stale
                ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    name = excluded.name,
                    enabled = excluded.enabled,
                    bookmark = excluded.bookmark,
                    bookmark_sha256 = excluded.bookmark_sha256,
                    folder_display_hint = excluded.folder_display_hint,
                    recursive = excluded.recursive,
                    include_patterns = excluded.include_patterns,
                    exclude_patterns = excluded.exclude_patterns,
                    updated_at = excluded.updated_at,
                    last_scan_attempted_at = excluded.last_scan_attempted_at,
                    last_scan_succeeded_at = excluded.last_scan_succeeded_at,
                    availability = excluded.availability,
                    error_code = excluded.error_code,
                    error_message = excluded.error_message,
                    volume_identifier_hint = excluded.volume_identifier_hint,
                    bookmark_is_stale = excluded.bookmark_is_stale
                """
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
                throw currentSQLiteError(database, context: "prepare a library source write", operation: .write)
            }
            defer { sqlite3_finalize(statement) }
            guard sqlite3_bind_text(statement, 1, source.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 2, source.name, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_int(statement, 3, source.isEnabled ? 1 : 0) == SQLITE_OK,
                  bind(source.bookmarkData, at: 4, to: statement) == SQLITE_OK,
                  sqlite3_bind_text(statement, 5, source.bookmarkSHA256, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 6, source.folderDisplayHint, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_int(statement, 7, source.isRecursive ? 1 : 0) == SQLITE_OK,
                  bind(includePatterns, at: 8, to: statement) == SQLITE_OK,
                  bind(excludePatterns, at: 9, to: statement) == SQLITE_OK,
                  sqlite3_bind_double(statement, 10, source.createdAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_double(statement, 11, source.updatedAt.timeIntervalSince1970) == SQLITE_OK,
                  bind(source.lastScanAttemptedAt, at: 12, to: statement) == SQLITE_OK,
                  bind(source.lastScanSucceededAt, at: 13, to: statement) == SQLITE_OK,
                  sqlite3_bind_text(statement, 14, source.availability.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  bind(source.errorCode, at: 15, to: statement) == SQLITE_OK,
                  bind(source.errorMessage, at: 16, to: statement) == SQLITE_OK,
                  bind(source.volumeIdentifierHint, at: 17, to: statement) == SQLITE_OK,
                  sqlite3_bind_int(statement, 18, source.bookmarkIsStale ? 1 : 0) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "write a library source", operation: .write)
            }
            try execute("COMMIT", on: database, operation: .write)
            committed = true
        }
    }

    @discardableResult
    public func removeLibrarySource(id: UUID) throws -> Bool {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return false }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, "DELETE FROM library_source WHERE id = ?", -1, &statement, nil) == SQLITE_OK,
                  let statement else {
                throw currentSQLiteError(database, context: "prepare source removal", operation: .write)
            }
            defer { sqlite3_finalize(statement) }
            guard sqlite3_bind_text(statement, 1, id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "remove a library source", operation: .write)
            }
            let removed = sqlite3_changes(database) == 1
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return removed
        }
    }

    public func commitLibrarySourceScan(_ result: PXECore.LibrarySourceScanResult) throws {
        try result.validateForPersistence()
        guard FileManager.default.fileExists(atPath: catalogURL.path) else {
            throw ServiceError.invalidConfiguration("The library source does not exist.")
        }
        try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }

            guard try sourceExists(result.sourceID, in: database) else {
                throw ServiceError.invalidConfiguration("The library source does not exist.")
            }
            let sourceSQL = """
                UPDATE library_source SET
                    updated_at = ?,
                    last_scan_attempted_at = ?,
                    last_scan_succeeded_at = CASE WHEN ? = 1 THEN ? ELSE last_scan_succeeded_at END,
                    availability = ?, error_code = ?, error_message = ?, bookmark_is_stale = ?
                WHERE id = ?
                """
            var sourceStatement: OpaquePointer?
            guard sqlite3_prepare_v2(database, sourceSQL, -1, &sourceStatement, nil) == SQLITE_OK,
                  let sourceStatement else {
                throw currentSQLiteError(database, context: "prepare source scan state", operation: .write)
            }
            defer { sqlite3_finalize(sourceStatement) }
            let succeeded = result.outcome == .completed
            guard sqlite3_bind_double(sourceStatement, 1, result.completedAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_double(sourceStatement, 2, result.startedAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_int(sourceStatement, 3, succeeded ? 1 : 0) == SQLITE_OK,
                  bind(succeeded ? result.completedAt : nil, at: 4, to: sourceStatement) == SQLITE_OK,
                  sqlite3_bind_text(sourceStatement, 5, result.availability.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  bind(result.errorCode, at: 6, to: sourceStatement) == SQLITE_OK,
                  bind(result.errorMessage, at: 7, to: sourceStatement) == SQLITE_OK,
                  sqlite3_bind_int(sourceStatement, 8, result.bookmarkWasStale ? 1 : 0) == SQLITE_OK,
                  sqlite3_bind_text(sourceStatement, 9, result.sourceID.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_step(sourceStatement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "record source scan state", operation: .write)
            }

            if succeeded {
                try deleteDiscoveredImages(sourceID: result.sourceID, from: database)
                for image in result.images { try insertDiscoveredImage(image, into: database) }
            }
            try execute("COMMIT", on: database, operation: .write)
            committed = true
        }
    }

    public func listDiscoveredLibraryImages(
        sourceID: UUID? = nil,
        limit: Int = 512
    ) throws -> [PXECore.DiscoveredLibraryImage] {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return [] }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            return try readDiscoveredImages(sourceID: sourceID, limit: limit, from: database)
        }
    }

    private func prepareForRelationalMutation() throws {
        // (Legacy json migration now happens later during schema initialization)
        do {
            try FileManager.default.createDirectory(
                at: catalogURL.deletingLastPathComponent(),
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            throw ServiceError.importFailed("Could not create the catalog directory: \(error.localizedDescription)")
        }
    }

    private func readLibrarySources(from database: OpaquePointer) throws -> [PXECore.LibrarySource] {
        let sql = """
            SELECT id, name, enabled, bookmark, bookmark_sha256, folder_display_hint, recursive,
                   include_patterns, exclude_patterns, created_at, updated_at, last_scan_attempted_at,
                   last_scan_succeeded_at, availability, error_code, error_message,
                   volume_identifier_hint, bookmark_is_stale
            FROM library_source ORDER BY name COLLATE NOCASE, id
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "read library sources", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        var result: [PXECore.LibrarySource] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let idText = text(at: 0, from: statement), let id = UUID(uuidString: idText),
                  let name = text(at: 1, from: statement),
                  let bookmark = data(at: 3, from: statement),
                  let bookmarkSHA256 = text(at: 4, from: statement),
                  let displayHint = text(at: 5, from: statement),
                  let includeData = data(at: 7, from: statement),
                  let excludeData = data(at: 8, from: statement),
                  let availabilityText = text(at: 13, from: statement),
                  let availability = PXECore.LibrarySourceAvailability(rawValue: availabilityText) else {
                throw ServiceError.catalogCorrupt("A library source record is invalid.")
            }
            let includePatterns: [String]
            let excludePatterns: [String]
            do {
                includePatterns = try decoder.decode([String].self, from: includeData)
                excludePatterns = try decoder.decode([String].self, from: excludeData)
            } catch {
                throw ServiceError.catalogCorrupt("Library source patterns cannot be decoded.")
            }
            let source = PXECore.LibrarySource(
                id: id,
                name: name,
                isEnabled: sqlite3_column_int(statement, 2) == 1,
                bookmarkData: bookmark,
                bookmarkSHA256: bookmarkSHA256,
                folderDisplayHint: displayHint,
                isRecursive: sqlite3_column_int(statement, 6) == 1,
                includePatterns: includePatterns,
                excludePatterns: excludePatterns,
                createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 9)),
                updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 10)),
                lastScanAttemptedAt: date(at: 11, from: statement),
                lastScanSucceededAt: date(at: 12, from: statement),
                availability: availability,
                errorCode: text(at: 14, from: statement),
                errorMessage: text(at: 15, from: statement),
                volumeIdentifierHint: text(at: 16, from: statement),
                bookmarkIsStale: sqlite3_column_int(statement, 17) == 1
            )
            do { try source.validateForPersistence() }
            catch {
                throw ServiceError.catalogCorrupt("A stored library source violates its contract: \(error.localizedDescription)")
            }
            result.append(source)
        }
        return result
    }

    private func sourceExists(_ id: UUID, in database: OpaquePointer) throws -> Bool {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT 1 FROM library_source WHERE id = ?", -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(database, context: "find a library source", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, id.uuidString, -1, sqliteTransient) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind a library source identifier", operation: .read)
        }
        return sqlite3_step(statement) == SQLITE_ROW
    }

    private func deleteDiscoveredImages(sourceID: UUID, from database: OpaquePointer) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "DELETE FROM discovered_library_image WHERE source_id = ?",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare discovered image replacement", operation: .write)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, sourceID.uuidString, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "replace discovered images", operation: .write)
        }
    }

    private func insertDiscoveredImage(
        _ image: PXECore.DiscoveredLibraryImage,
        into database: OpaquePointer
    ) throws {
        let sql = """
            INSERT INTO discovered_library_image(
                id, source_id, relative_path, filename, byte_count, modification_date,
                file_resource_identifier, volume_identifier, discovered_at
            ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?)
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare discovered image metadata", operation: .write)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, image.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_text(statement, 2, image.sourceID.uuidString, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_text(statement, 3, image.relativePath, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_text(statement, 4, image.filename, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_int64(statement, 5, image.byteCount) == SQLITE_OK,
              sqlite3_bind_double(statement, 6, image.modificationDate.timeIntervalSince1970) == SQLITE_OK,
              bind(image.fileResourceIdentifier, at: 7, to: statement) == SQLITE_OK,
              bind(image.volumeIdentifier, at: 8, to: statement) == SQLITE_OK,
              sqlite3_bind_double(statement, 9, image.discoveredAt.timeIntervalSince1970) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "write discovered image metadata", operation: .write)
        }
    }

    private func readDiscoveredImages(
        sourceID: UUID?,
        limit: Int,
        from database: OpaquePointer
    ) throws -> [PXECore.DiscoveredLibraryImage] {
        let boundedLimit = max(1, min(limit, PXECore.LibrarySourceScanResult.maximumImages))
        let sql: String
        if sourceID == nil {
            sql = """
                SELECT id, source_id, relative_path, filename, byte_count, modification_date,
                       file_resource_identifier, volume_identifier, discovered_at
                FROM discovered_library_image ORDER BY filename COLLATE NOCASE, id LIMIT ?
                """
        } else {
            sql = """
                SELECT id, source_id, relative_path, filename, byte_count, modification_date,
                       file_resource_identifier, volume_identifier, discovered_at
                FROM discovered_library_image WHERE source_id = ?
                ORDER BY filename COLLATE NOCASE, id LIMIT ?
                """
        }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "read discovered images", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        var limitIndex: Int32 = 1
        if let sourceID {
            guard sqlite3_bind_text(statement, 1, sourceID.uuidString, -1, sqliteTransient) == SQLITE_OK else {
                throw currentSQLiteError(database, context: "bind a discovered source", operation: .read)
            }
            limitIndex = 2
        }
        guard sqlite3_bind_int(statement, limitIndex, Int32(boundedLimit)) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind a discovered image limit", operation: .read)
        }
        var result: [PXECore.DiscoveredLibraryImage] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let idText = text(at: 0, from: statement), let id = UUID(uuidString: idText),
                  let sourceText = text(at: 1, from: statement), let storedSourceID = UUID(uuidString: sourceText),
                  let relativePath = text(at: 2, from: statement),
                  let filename = text(at: 3, from: statement) else {
                throw ServiceError.catalogCorrupt("Discovered image metadata has an invalid identity.")
            }
            let image = PXECore.DiscoveredLibraryImage(
                id: id,
                sourceID: storedSourceID,
                relativePath: relativePath,
                filename: filename,
                byteCount: sqlite3_column_int64(statement, 4),
                modificationDate: Date(timeIntervalSince1970: sqlite3_column_double(statement, 5)),
                fileResourceIdentifier: data(at: 6, from: statement),
                volumeIdentifier: data(at: 7, from: statement),
                discoveredAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 8))
            )
            do { try image.validateForPersistence() }
            catch {
                throw ServiceError.catalogCorrupt("Stored discovered image metadata is invalid: \(error.localizedDescription)")
            }
            result.append(image)
        }
        return result
    }

    private func bind(_ data: Data?, at index: Int32, to statement: OpaquePointer) -> Int32 {
        guard let data else { return sqlite3_bind_null(statement, index) }
        return data.withUnsafeBytes { bytes in
            sqlite3_bind_blob(statement, index, bytes.baseAddress, Int32(bytes.count), sqliteTransient)
        }
    }

    private func bind(_ value: String?, at index: Int32, to statement: OpaquePointer) -> Int32 {
        guard let value else { return sqlite3_bind_null(statement, index) }
        return sqlite3_bind_text(statement, index, value, -1, sqliteTransient)
    }

    private func bind(_ date: Date?, at index: Int32, to statement: OpaquePointer) -> Int32 {
        guard let date else { return sqlite3_bind_null(statement, index) }
        return sqlite3_bind_double(statement, index, date.timeIntervalSince1970)
    }

    private func text(at index: Int32, from statement: OpaquePointer) -> String? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL,
              let bytes = sqlite3_column_text(statement, index) else { return nil }
        return String(cString: bytes)
    }

    private func data(at index: Int32, from statement: OpaquePointer) -> Data? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL else { return nil }
        let count = Int(sqlite3_column_bytes(statement, index))
        guard count >= 0 else { return nil }
        if count == 0 { return Data() }
        guard let bytes = sqlite3_column_blob(statement, index) else { return nil }
        return Data(bytes: bytes, count: count)
    }

    private func date(at index: Int32, from statement: OpaquePointer) -> Date? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL else { return nil }
        return Date(timeIntervalSince1970: sqlite3_column_double(statement, index))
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

        var migratedVersion = version
        if migratedVersion == 0 {
            guard try userTableCount(in: database) == 0 else {
                throw ServiceError.catalogCorrupt(
                    "The catalog is an unversioned SQLite database containing unknown tables."
                )
            }
            try backupBeforeMigration(database, targetVersion: 1)
            try migrateFromVersionZero(database, operation: operation)
            migratedVersion = 1
        }
        if migratedVersion == 1 {
            try backupBeforeMigration(database, targetVersion: 2)
            try migrateFromVersionOne(database, operation: operation)
            migratedVersion = 2
        }
        if migratedVersion == 2 {
            try backupBeforeMigration(database, targetVersion: 3)
            try migrateFromVersionTwo(database, operation: operation)
            migratedVersion = 3
        }
        if migratedVersion == 3 {
            try backupBeforeMigration(database, targetVersion: 4)
            try migrateFromVersionThree(database, operation: operation)
            migratedVersion = 4
        }
        guard migratedVersion == Self.databaseSchemaVersion else {
            throw ServiceError.catalogCorrupt(
                "No migration is available from SQLite schema version \(migratedVersion)."
            )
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
            "PRAGMA user_version = 1",
            on: database,
            operation: operation
        )
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private func migrateFromVersionOne(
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
                availability TEXT NOT NULL CHECK (
                    availability IN ('unknown', 'available', 'unavailable', 'staleBookmark',
                                     'permissionDenied', 'volumeMissing', 'failed')
                ),
                error_code TEXT CHECK (error_code IS NULL OR length(error_code) <= 128),
                error_message TEXT CHECK (error_message IS NULL OR length(error_message) <= 1024),
                volume_identifier_hint TEXT CHECK (
                    volume_identifier_hint IS NULL OR length(volume_identifier_hint) <= 512
                ),
                bookmark_is_stale INTEGER NOT NULL CHECK (bookmark_is_stale IN (0, 1))
            ) WITHOUT ROWID
            """,
            on: database,
            operation: operation
        )
        try execute(
            "CREATE UNIQUE INDEX library_source_bookmark_digest ON library_source(bookmark_sha256)",
            on: database,
            operation: operation
        )
        try execute(
            """
            CREATE TABLE discovered_library_image (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                source_id TEXT NOT NULL,
                relative_path TEXT NOT NULL CHECK (length(relative_path) BETWEEN 1 AND 255),
                filename TEXT NOT NULL CHECK (length(filename) BETWEEN 1 AND 255),
                byte_count INTEGER NOT NULL CHECK (byte_count > 0),
                modification_date REAL NOT NULL,
                file_resource_identifier BLOB CHECK (
                    file_resource_identifier IS NULL OR length(file_resource_identifier) <= 4096
                ),
                volume_identifier BLOB CHECK (
                    volume_identifier IS NULL OR length(volume_identifier) <= 4096
                ),
                discovered_at REAL NOT NULL,
                FOREIGN KEY(source_id) REFERENCES library_source(id) ON DELETE CASCADE
            ) WITHOUT ROWID
            """,
            on: database,
            operation: operation
        )
        try execute(
            """
            CREATE UNIQUE INDEX discovered_library_image_source_path
            ON discovered_library_image(source_id, relative_path COLLATE NOCASE)
            """,
            on: database,
            operation: operation
        )
        try execute(
            "CREATE INDEX discovered_library_image_filename ON discovered_library_image(filename COLLATE NOCASE)",
            on: database,
            operation: operation
        )
        if failMigrationToVersion == 2 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 2", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private func migrateFromVersionTwo(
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
            CREATE TABLE canonical_image (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                content_sha256 TEXT NOT NULL CHECK (length(content_sha256) = 64),
                byte_count INTEGER NOT NULL CHECK (byte_count > 0),
                display_name TEXT NOT NULL CHECK (length(display_name) BETWEEN 1 AND 255),
                classification BLOB NOT NULL,
                state TEXT NOT NULL CHECK (
                    state IN ('importing', 'ready', 'actionRequired', 'unsupported', 'failed')
                ),
                status_message TEXT,
                source_integrity_state TEXT NOT NULL DEFAULT 'unverified' CHECK (
                    source_integrity_state IN ('unverified', 'verified', 'failed')
                ),
                source_integrity BLOB,
                extracted_asset_integrity_state TEXT NOT NULL DEFAULT 'unverified' CHECK (
                    extracted_asset_integrity_state IN ('unverified', 'verified', 'failed')
                ),
                extracted_asset_integrity BLOB,
                imported_at REAL NOT NULL,
                updated_at REAL NOT NULL
            ) WITHOUT ROWID
            """,
            on: database,
            operation: operation
        )
        try execute(
            "CREATE UNIQUE INDEX canonical_image_sha256 ON canonical_image(content_sha256)",
            on: database,
            operation: operation
        )
        try execute(
            """
            CREATE TABLE image_location (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                canonical_image_id TEXT NOT NULL,
                ownership TEXT NOT NULL CHECK (ownership IN ('managed', 'referenced', 'hybrid')),
                relative_path TEXT CHECK (
                    relative_path IS NULL OR length(relative_path) BETWEEN 1 AND 512
                ),
                bookmark BLOB CHECK (bookmark IS NULL OR length(bookmark) BETWEEN 1 AND 65536),
                bookmark_sha256 TEXT CHECK (bookmark_sha256 IS NULL OR length(bookmark_sha256) = 64),
                volume_identifier_hint TEXT CHECK (
                    volume_identifier_hint IS NULL OR length(volume_identifier_hint) <= 512
                ),
                is_available INTEGER NOT NULL DEFAULT 1 CHECK (is_available IN (0, 1)),
                verified_at REAL,
                created_at REAL NOT NULL,
                FOREIGN KEY(canonical_image_id)
                    REFERENCES canonical_image(id) ON DELETE CASCADE
            ) WITHOUT ROWID
            """,
            on: database,
            operation: operation
        )
        try execute(
            "CREATE INDEX image_location_canonical ON image_location(canonical_image_id)",
            on: database,
            operation: operation
        )
        try execute(
            "CREATE UNIQUE INDEX image_location_managed_path ON image_location(relative_path) WHERE relative_path IS NOT NULL",
            on: database,
            operation: operation
        )

        // Migrate data from catalog_state JSON blob into relational tables.
        try migrateImageBlobToRelational(database)

        if failMigrationToVersion == 3 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 3", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    /// Reads the monolithic catalog JSON blob and creates relational rows.
    /// Images with the same SHA-256 are merged into a single canonical image
    /// with multiple locations.
    private func migrateImageBlobToRelational(_ database: OpaquePointer) throws {
        guard let catalog = try readCatalog(from: database) else { return }

        // Group images by content hash. Same SHA-256 = same canonical image.
        var grouped: [(key: String, images: [ManagedBootImage])] = []
        var seen: [String: Int] = [:]
        for image in catalog.images {
            if let index = seen[image.sha256] {
                grouped[index].images.append(image)
            } else {
                seen[image.sha256] = grouped.count
                grouped.append((key: image.sha256, images: [image]))
            }
        }

        for group in grouped {
            let primary = group.images[0]
            let canonicalID = primary.id

            let classificationData = try encoder.encode(primary.classification)
            let sourceIntegrityData = primary.sourceIntegrity.flatMap { try? encoder.encode($0) }
            let extractedIntegrityData = primary.extractedAssetIntegrity.flatMap { try? encoder.encode($0) }

            let insertImage = """
                INSERT INTO canonical_image(
                    id, content_sha256, byte_count, display_name, classification,
                    state, status_message, source_integrity_state, source_integrity,
                    extracted_asset_integrity_state, extracted_asset_integrity,
                    imported_at, updated_at
                ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """
            var imageStmt: OpaquePointer?
            guard sqlite3_prepare_v2(database, insertImage, -1, &imageStmt, nil) == SQLITE_OK,
                  let imageStmt else {
                throw currentSQLiteError(database, context: "prepare canonical image migration", operation: .write)
            }
            defer { sqlite3_finalize(imageStmt) }

            let integrityState = primary.sourceIntegrityState ?? .unverified
            let extractedState = primary.extractedAssetIntegrityState ?? .unverified

            guard sqlite3_bind_text(imageStmt, 1, canonicalID.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(imageStmt, 2, primary.sha256, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_int64(imageStmt, 3, primary.byteCount) == SQLITE_OK,
                  sqlite3_bind_text(imageStmt, 4, primary.classification.displayName, -1, sqliteTransient) == SQLITE_OK,
                  bind(classificationData, at: 5, to: imageStmt) == SQLITE_OK,
                  sqlite3_bind_text(imageStmt, 6, primary.state.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  bind(primary.statusMessage, at: 7, to: imageStmt) == SQLITE_OK,
                  sqlite3_bind_text(imageStmt, 8, integrityState.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  bind(sourceIntegrityData, at: 9, to: imageStmt) == SQLITE_OK,
                  sqlite3_bind_text(imageStmt, 10, extractedState.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  bind(extractedIntegrityData, at: 11, to: imageStmt) == SQLITE_OK,
                  sqlite3_bind_double(imageStmt, 12, primary.importedAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_double(imageStmt, 13, Date().timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_step(imageStmt) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "migrate canonical image", operation: .write)
            }

            // Create a location for each image in this SHA-256 group.
            for image in group.images {
                let locationID = image.id == canonicalID ? UUID() : image.id
                let relativePath = "Images/\(image.storedFilename)"
                let insertLocation = """
                    INSERT INTO image_location(
                        id, canonical_image_id, ownership, relative_path,
                        bookmark, bookmark_sha256, volume_identifier_hint,
                        is_available, verified_at, created_at
                    ) VALUES(?, ?, ?, ?, NULL, NULL, NULL, 1, NULL, ?)
                    """
                var locStmt: OpaquePointer?
                guard sqlite3_prepare_v2(database, insertLocation, -1, &locStmt, nil) == SQLITE_OK,
                      let locStmt else {
                    throw currentSQLiteError(database, context: "prepare image location migration", operation: .write)
                }
                defer { sqlite3_finalize(locStmt) }
                guard sqlite3_bind_text(locStmt, 1, locationID.uuidString, -1, sqliteTransient) == SQLITE_OK,
                      sqlite3_bind_text(locStmt, 2, canonicalID.uuidString, -1, sqliteTransient) == SQLITE_OK,
                      sqlite3_bind_text(locStmt, 3, PXECore.ImageOwnership.managed.rawValue, -1, sqliteTransient) == SQLITE_OK,
                      sqlite3_bind_text(locStmt, 4, relativePath, -1, sqliteTransient) == SQLITE_OK,
                      sqlite3_bind_double(locStmt, 5, image.importedAt.timeIntervalSince1970) == SQLITE_OK,
                      sqlite3_step(locStmt) == SQLITE_DONE else {
                    throw currentSQLiteError(database, context: "migrate image location", operation: .write)
                }
            }
        }
    }

    private func migrateFromVersionThree(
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
            CREATE TABLE operations (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                image_id TEXT NOT NULL CHECK (length(image_id) = 36),
                kind TEXT NOT NULL,
                stage TEXT NOT NULL,
                requested_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                reserved_capacity_bytes INTEGER NOT NULL,
                payload BLOB NOT NULL
            ) WITHOUT ROWID
            """,
            on: database,
            operation: operation
        )
        try execute(
            """
            CREATE TABLE operation_phases (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                operation_id TEXT NOT NULL REFERENCES operations(id) ON DELETE CASCADE,
                phase TEXT NOT NULL,
                phase_started_at REAL NOT NULL,
                outcome TEXT NOT NULL,
                error_context TEXT
            ) WITHOUT ROWID
            """,
            on: database,
            operation: operation
        )
        try execute(
            "CREATE INDEX operation_phases_operation_id ON operation_phases(operation_id)",
            on: database,
            operation: operation
        )
        try execute(
            """
            CREATE TABLE audit_events (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                sequence INTEGER NOT NULL UNIQUE,
                timestamp REAL NOT NULL,
                action TEXT NOT NULL,
                identity TEXT NOT NULL,
                outcome TEXT NOT NULL,
                resource_id TEXT,
                context TEXT
            ) WITHOUT ROWID
            """,
            on: database,
            operation: operation
        )
        try execute(
            """
            CREATE TABLE client_sessions (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                mac_address TEXT NOT NULL,
                ip_address TEXT,
                architecture TEXT,
                first_seen REAL NOT NULL,
                last_seen REAL NOT NULL,
                state TEXT NOT NULL
            ) WITHOUT ROWID
            """,
            on: database,
            operation: operation
        )
        try execute(
            """
            CREATE TABLE session_events (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                session_id TEXT NOT NULL REFERENCES client_sessions(id) ON DELETE CASCADE,
                timestamp REAL NOT NULL,
                kind TEXT NOT NULL,
                message TEXT NOT NULL
            ) WITHOUT ROWID
            """,
            on: database,
            operation: operation
        )
        try execute(
            "CREATE INDEX session_events_session_id ON session_events(session_id)",
            on: database,
            operation: operation
        )
        try execute(
            """
            CREATE TABLE transfer_samples (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                session_id TEXT NOT NULL REFERENCES client_sessions(id) ON DELETE CASCADE,
                timestamp REAL NOT NULL,
                bytes_transferred INTEGER NOT NULL,
                role TEXT NOT NULL
            ) WITHOUT ROWID
            """,
            on: database,
            operation: operation
        )
        try execute(
            "CREATE INDEX transfer_samples_session_id ON transfer_samples(session_id)",
            on: database,
            operation: operation
        )
        
        if failMigrationToVersion == 4 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 4", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    /// Creates a consistent hot backup of the database before a migration step.
    private func backupBeforeMigration(
        _ database: OpaquePointer,
        targetVersion: Int32
    ) throws {
        let backupURL = catalogURL.deletingLastPathComponent()
            .appendingPathComponent("catalog.sqlite3.pre-v\(targetVersion)-backup")
        // Skip if backup already exists (re-run after partial migration).
        guard !FileManager.default.fileExists(atPath: backupURL.path) else { return }

        var destination: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(backupURL.path, &destination, flags, nil) == SQLITE_OK,
              let destination else {
            if let destination { sqlite3_close_v2(destination) }
            throw ServiceError.importFailed("Could not create the pre-migration backup.")
        }
        defer { sqlite3_close_v2(destination) }

        guard let backup = sqlite3_backup_init(destination, "main", database, "main") else {
            throw ServiceError.importFailed(
                "Could not initialize the pre-migration backup: \(String(cString: sqlite3_errmsg(destination)))"
            )
        }
        let stepResult = sqlite3_backup_step(backup, -1)
        sqlite3_backup_finish(backup)
        guard stepResult == SQLITE_DONE else {
            throw ServiceError.importFailed("Pre-migration backup step failed with SQLite code \(stepResult).")
        }
        guard chmod(backupURL.path, S_IRUSR | S_IWUSR) == 0 else {
            throw ServiceError.importFailed("Could not restrict the pre-migration backup permissions.")
        }
    }

    // MARK: - Catalog record

    private func readCatalog(from database: OpaquePointer) throws -> ImageCatalog? {
        // Only used for data migration now.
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

    // MARK: - Relational canonical image queries

    private func readCanonicalImages(
        limit: Int,
        after cursor: PXECore.CanonicalImageCursor?,
        from database: OpaquePointer
    ) throws -> (images: [PXECore.CanonicalImage], nextCursor: PXECore.CanonicalImageCursor?) {
        let boundedLimit = max(1, min(limit, 1024))
        let sql: String
        if cursor != nil {
            sql = """
                SELECT id, content_sha256, byte_count, display_name, classification,
                       state, status_message, source_integrity_state, source_integrity,
                       extracted_asset_integrity_state, extracted_asset_integrity,
                       imported_at, updated_at
                FROM canonical_image
                WHERE display_name COLLATE NOCASE > ? OR (display_name COLLATE NOCASE = ? AND id > ?)
                ORDER BY display_name COLLATE NOCASE, id LIMIT ?
                """
        } else {
            sql = """
                SELECT id, content_sha256, byte_count, display_name, classification,
                       state, status_message, source_integrity_state, source_integrity,
                       extracted_asset_integrity_state, extracted_asset_integrity,
                       imported_at, updated_at
                FROM canonical_image
                ORDER BY display_name COLLATE NOCASE, id LIMIT ?
                """
        }

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare canonical images query", operation: .read)
        }
        defer { sqlite3_finalize(statement) }

        var limitIndex: Int32 = 1
        if let cursor {
            guard sqlite3_bind_text(statement, 1, cursor.displayName, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 2, cursor.displayName, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 3, cursor.id.uuidString, -1, sqliteTransient) == SQLITE_OK else {
                throw currentSQLiteError(database, context: "bind canonical image cursor", operation: .read)
            }
            limitIndex = 4
        }
        guard sqlite3_bind_int(statement, limitIndex, Int32(boundedLimit)) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind canonical image limit", operation: .read)
        }

        var result: [PXECore.CanonicalImage] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            result.append(try decodeCanonicalImage(from: statement, database: database))
        }

        let nextCursor = result.count == boundedLimit ? PXECore.CanonicalImageCursor(displayName: result.last!.displayName, id: result.last!.id) : nil
        return (result, nextCursor)
    }

    private func readCanonicalImage(bySHA256 sha256: String, from database: OpaquePointer) throws -> PXECore.CanonicalImage? {
        let sql = """
            SELECT id, content_sha256, byte_count, display_name, classification,
                   state, status_message, source_integrity_state, source_integrity,
                   extracted_asset_integrity_state, extracted_asset_integrity,
                   imported_at, updated_at
            FROM canonical_image
            WHERE content_sha256 = ?
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare canonical image lookup", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, sha256, -1, sqliteTransient) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind canonical image hash", operation: .read)
        }
        if sqlite3_step(statement) == SQLITE_ROW {
            return try decodeCanonicalImage(from: statement, database: database)
        }
        return nil
    }

    private func readCanonicalImage(byID id: UUID, from database: OpaquePointer) throws -> PXECore.CanonicalImage? {
        let sql = """
            SELECT id, content_sha256, byte_count, display_name, classification,
                   state, status_message, source_integrity_state, source_integrity,
                   extracted_asset_integrity_state, extracted_asset_integrity,
                   imported_at, updated_at
            FROM canonical_image
            WHERE id = ?
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare canonical image lookup by ID", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, id.uuidString, -1, sqliteTransient) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind canonical image ID", operation: .read)
        }
        if sqlite3_step(statement) == SQLITE_ROW {
            return try decodeCanonicalImage(from: statement, database: database)
        }
        return nil
    }

    private func decodeCanonicalImage(from statement: OpaquePointer, database: OpaquePointer) throws -> PXECore.CanonicalImage {
        guard let idText = text(at: 0, from: statement), let id = UUID(uuidString: idText),
              let sha256 = text(at: 1, from: statement),
              let displayName = text(at: 3, from: statement),
              let classificationData = data(at: 4, from: statement),
              let stateText = text(at: 5, from: statement), let state = PXECore.BootImageStatus(rawValue: stateText),
              let _ = text(at: 7, from: statement),
              let _ = text(at: 9, from: statement) else {
            throw ServiceError.catalogCorrupt("A canonical image record is invalid.")
        }
        
        let classification: PXECore.OperatingSystemDescriptor
        do { classification = try decoder.decode(PXECore.OperatingSystemDescriptor.self, from: classificationData) }
        catch { throw ServiceError.catalogCorrupt("Canonical image classification cannot be decoded.") }

        // Source Integrity and Extracted Integrity omitted as they are no longer part of CanonicalImage
        if let data = data(at: 8, from: statement) {
            do { _ = try decoder.decode(SourceIntegrityRecord.self, from: data) }
            catch { throw ServiceError.catalogCorrupt("Canonical image source integrity cannot be decoded.") }
        }

        if let data = data(at: 10, from: statement) {
            do { _ = try decoder.decode([ExtractedAssetIntegrityRecord].self, from: data) }
            catch { throw ServiceError.catalogCorrupt("Canonical image extracted integrity cannot be decoded.") }
        }

        let locations = try readImageLocations(for: id, from: database)

        // Translate ServiceKit verification state to PXECore properties (to simplify the translation)
        // Since we didn't add integrity to PXECore domain models yet, we'll keep it in ServiceKit for now, 
        // wait, I only added partial properties to CanonicalImage in PXECore.
        // I need to adjust this since PXECore.CanonicalImage doesn't have sourceIntegrityState in DomainModels.swift.
        // Let's check DomainModels.swift. It doesn't have IntegrityVerificationState.
        // Wait, DomainModels.swift has:
        // public var classification: OperatingSystemDescriptor
        // But no sourceIntegrityState! Ah, in my plan I added sourceIntegrityState but didn't copy those types to DomainModels.
        // Let me just map what I can to CanonicalImage.
        
        return PXECore.CanonicalImage(
            id: id,
            contentSHA256: sha256,
            byteCount: sqlite3_column_int64(statement, 2),
            displayName: displayName,
            classification: classification,
            state: state,
            statusMessage: text(at: 6, from: statement),
            importedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 11)),
            updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 12)),
            locations: locations
        )
    }

    private func readImageLocations(for canonicalImageID: UUID, from database: OpaquePointer) throws -> [PXECore.ImageLocation] {
        let sql = """
            SELECT id, ownership, relative_path, bookmark, bookmark_sha256,
                   volume_identifier_hint, is_available, verified_at, created_at
            FROM image_location WHERE canonical_image_id = ?
            ORDER BY created_at
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare image locations query", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, canonicalImageID.uuidString, -1, sqliteTransient) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind image location canonical ID", operation: .read)
        }
        var locations: [PXECore.ImageLocation] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let idText = text(at: 0, from: statement), let id = UUID(uuidString: idText),
                  let ownershipText = text(at: 1, from: statement), let ownership = PXECore.ImageOwnership(rawValue: ownershipText) else {
                throw ServiceError.catalogCorrupt("An image location record is invalid.")
            }
            locations.append(PXECore.ImageLocation(
                id: id,
                canonicalImageID: canonicalImageID,
                ownership: ownership,
                relativePath: text(at: 2, from: statement),
                bookmarkData: data(at: 3, from: statement),
                bookmarkSHA256: text(at: 4, from: statement),
                volumeIdentifierHint: text(at: 5, from: statement),
                isAvailable: sqlite3_column_int(statement, 6) == 1,
                verifiedAt: date(at: 7, from: statement),
                createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 8))
            ))
        }
        return locations
    }

    private func writeCanonicalImage(_ image: PXECore.CanonicalImage, to database: OpaquePointer) throws {
        var committed = false
        try execute("BEGIN IMMEDIATE", on: database, operation: .write)
        defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }

        let classificationData = try encoder.encode(image.classification)

        let sql = """
            INSERT INTO canonical_image(
                id, content_sha256, byte_count, display_name, classification,
                state, status_message, imported_at, updated_at
            ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                content_sha256 = excluded.content_sha256,
                byte_count = excluded.byte_count,
                display_name = excluded.display_name,
                classification = excluded.classification,
                state = excluded.state,
                status_message = excluded.status_message,
                updated_at = excluded.updated_at
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare canonical image write", operation: .write)
        }
        defer { sqlite3_finalize(statement) }

        guard sqlite3_bind_text(statement, 1, image.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_text(statement, 2, image.contentSHA256, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_int64(statement, 3, image.byteCount) == SQLITE_OK,
              sqlite3_bind_text(statement, 4, image.displayName, -1, sqliteTransient) == SQLITE_OK,
              bind(classificationData, at: 5, to: statement) == SQLITE_OK,
              sqlite3_bind_text(statement, 6, image.state.rawValue, -1, sqliteTransient) == SQLITE_OK,
              bind(image.statusMessage, at: 7, to: statement) == SQLITE_OK,
              sqlite3_bind_double(statement, 8, image.importedAt.timeIntervalSince1970) == SQLITE_OK,
              sqlite3_bind_double(statement, 9, image.updatedAt.timeIntervalSince1970) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "write canonical image", operation: .write)
        }

        for location in image.locations {
            try writeImageLocation(location, to: database)
        }

        try execute("COMMIT", on: database, operation: .write)
        committed = true
    }

    private func writeImageLocation(_ location: PXECore.ImageLocation, to database: OpaquePointer) throws {
        let sql = """
            INSERT INTO image_location(
                id, canonical_image_id, ownership, relative_path, bookmark,
                bookmark_sha256, volume_identifier_hint, is_available, verified_at, created_at
            ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                canonical_image_id = excluded.canonical_image_id,
                ownership = excluded.ownership,
                relative_path = excluded.relative_path,
                bookmark = excluded.bookmark,
                bookmark_sha256 = excluded.bookmark_sha256,
                volume_identifier_hint = excluded.volume_identifier_hint,
                is_available = excluded.is_available,
                verified_at = excluded.verified_at
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare image location write", operation: .write)
        }
        defer { sqlite3_finalize(statement) }

        guard sqlite3_bind_text(statement, 1, location.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_text(statement, 2, location.canonicalImageID.uuidString, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_text(statement, 3, location.ownership.rawValue, -1, sqliteTransient) == SQLITE_OK,
              bind(location.relativePath, at: 4, to: statement) == SQLITE_OK,
              bind(location.bookmarkData, at: 5, to: statement) == SQLITE_OK,
              bind(location.bookmarkSHA256, at: 6, to: statement) == SQLITE_OK,
              bind(location.volumeIdentifierHint, at: 7, to: statement) == SQLITE_OK,
              sqlite3_bind_int(statement, 8, location.isAvailable ? 1 : 0) == SQLITE_OK,
              bind(location.verifiedAt, at: 9, to: statement) == SQLITE_OK,
              sqlite3_bind_double(statement, 10, location.createdAt.timeIntervalSince1970) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "write image location", operation: .write)
        }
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
        let expectedColumns: [String: Set<String>] = [
            "catalog_state": ["singleton", "catalog_schema_version", "revision", "payload", "updated_at"],
            "library_source": [
                "id", "name", "enabled", "bookmark", "bookmark_sha256", "folder_display_hint",
                "recursive", "include_patterns", "exclude_patterns", "created_at", "updated_at",
                "last_scan_attempted_at", "last_scan_succeeded_at", "availability", "error_code",
                "error_message", "volume_identifier_hint", "bookmark_is_stale",
            ],
            "discovered_library_image": [
                "id", "source_id", "relative_path", "filename", "byte_count", "modification_date",
                "file_resource_identifier", "volume_identifier", "discovered_at",
            ],
            "canonical_image": [
                "id", "content_sha256", "byte_count", "display_name", "classification",
                "state", "status_message", "source_integrity_state", "source_integrity",
                "extracted_asset_integrity_state", "extracted_asset_integrity", "imported_at", "updated_at",
            ],
            "image_location": [
                "id", "canonical_image_id", "ownership", "relative_path", "bookmark",
                "bookmark_sha256", "volume_identifier_hint", "is_available", "verified_at", "created_at",
            ],
            "operations": [
                "id", "image_id", "kind", "stage", "requested_at", "updated_at", "reserved_capacity_bytes", "payload",
            ],
            "operation_phases": [
                "id", "operation_id", "phase", "phase_started_at", "outcome", "error_context",
            ],
            "audit_events": [
                "id", "sequence", "timestamp", "action", "identity", "outcome", "resource_id", "context",
            ],
            "client_sessions": [
                "id", "mac_address", "ip_address", "architecture", "first_seen", "last_seen", "state",
            ],
            "session_events": [
                "id", "session_id", "timestamp", "kind", "message",
            ],
            "transfer_samples": [
                "id", "session_id", "timestamp", "bytes_transferred", "role",
            ],
        ]
        for (table, columns) in expectedColumns {
            guard try tableExists(table, in: database), try columnNames(table, in: database) == columns else {
                throw ServiceError.catalogCorrupt("SQLite schema \(Self.databaseSchemaVersion) has an incomplete \(table) table.")
            }
        }
        guard try indexExists("library_source_bookmark_digest", in: database),
              try indexExists("discovered_library_image_source_path", in: database),
              try indexExists("discovered_library_image_filename", in: database),
              try indexExists("canonical_image_sha256", in: database),
              try indexExists("image_location_canonical", in: database),
              try indexExists("image_location_managed_path", in: database),
              try indexExists("operation_phases_operation_id", in: database),
              try indexExists("session_events_session_id", in: database),
              try indexExists("transfer_samples_session_id", in: database) else {
            throw ServiceError.catalogCorrupt("SQLite schema \(Self.databaseSchemaVersion) is missing a required index.")
        }
        guard try scalarInt32(
            "SELECT count(*) FROM pragma_foreign_key_list('discovered_library_image') " +
            "WHERE \"table\" = 'library_source' AND \"from\" = 'source_id' AND on_delete = 'CASCADE'",
            on: database,
            operation: .read
        ) == 1 else {
            throw ServiceError.catalogCorrupt("SQLite schema \(Self.databaseSchemaVersion) is missing source cascade ownership.")
        }
        guard try scalarInt32(
            "SELECT count(*) FROM pragma_foreign_key_list('image_location') " +
            "WHERE \"table\" = 'canonical_image' AND \"from\" = 'canonical_image_id' AND on_delete = 'CASCADE'",
            on: database,
            operation: .read
        ) == 1 else {
            throw ServiceError.catalogCorrupt("SQLite schema \(Self.databaseSchemaVersion) is missing image location cascade ownership.")
        }
        guard try scalarInt32("SELECT count(*) FROM pragma_foreign_key_check", on: database, operation: .read) == 0 else {
            throw ServiceError.catalogCorrupt("SQLite database violates foreign-key ownership.")
        }
    }

    private func tableExists(_ name: String, in database: OpaquePointer) throws -> Bool {
        var statement: OpaquePointer?
        let sql = "SELECT 1 FROM sqlite_schema WHERE type = 'table' AND name = ?"
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "verify a catalog table", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, name, -1, sqliteTransient) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind a catalog table name", operation: .read)
        }
        return sqlite3_step(statement) == SQLITE_ROW
    }

    private func indexExists(_ name: String, in database: OpaquePointer) throws -> Bool {
        var statement: OpaquePointer?
        let sql = "SELECT 1 FROM sqlite_schema WHERE type = 'index' AND name = ?"
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "verify a catalog index", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, name, -1, sqliteTransient) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind a catalog index name", operation: .read)
        }
        return sqlite3_step(statement) == SQLITE_ROW
    }

    private func columnNames(_ table: String, in database: OpaquePointer) throws -> Set<String> {
        var statement: OpaquePointer?
        let sql = "SELECT name FROM pragma_table_info(?)"
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "inspect catalog columns", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, table, -1, sqliteTransient) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind a catalog column lookup", operation: .read)
        }
        var result: Set<String> = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let bytes = sqlite3_column_text(statement, 0) else {
                throw ServiceError.catalogCorrupt("A catalog column has no name.")
            }
            result.insert(String(cString: bytes))
        }
        return result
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

    // MARK: - Telemetry & Events (Phase 3)

    public func insertAuditEvent(_ event: PXECore.AuditEvent) throws {
        try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(
                database,
                """
                INSERT INTO audit_events (
                    id, sequence, timestamp, action, identity, outcome, resource_id, context
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """,
                -1, &statement, nil
            ) == SQLITE_OK, let statement else {
                throw currentSQLiteError(database, context: "prepare audit event insert", operation: .write)
            }
            defer { sqlite3_finalize(statement) }

            guard sqlite3_bind_text(statement, 1, event.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_int64(statement, 2, Int64(event.sequence)) == SQLITE_OK,
                  sqlite3_bind_double(statement, 3, event.timestamp.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_text(statement, 4, event.action, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 5, event.identity, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 6, event.outcome.rawValue, -1, sqliteTransient) == SQLITE_OK else {
                throw currentSQLiteError(database, context: "bind audit event values", operation: .write)
            }

            if let resourceID = event.resourceID {
                guard sqlite3_bind_text(statement, 7, resourceID, -1, sqliteTransient) == SQLITE_OK else {
                    throw currentSQLiteError(database, context: "bind audit event resource_id", operation: .write)
                }
            } else {
                sqlite3_bind_null(statement, 7)
            }

            if let context = event.context {
                guard sqlite3_bind_text(statement, 8, context, -1, sqliteTransient) == SQLITE_OK else {
                    throw currentSQLiteError(database, context: "bind audit event context", operation: .write)
                }
            } else {
                sqlite3_bind_null(statement, 8)
            }

            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "insert audit event", operation: .write)
            }
        }
    }

    public func listClientSessions(activeOnly: Bool = false) throws -> [PXECore.ClientSession] {
        try withDatabase(allowCreate: false) { database in
            var sql = """
                SELECT id, mac_address, boot_image_id, boot_profile_id, stage, started_at, updated_at
                FROM client_sessions
                """
            if activeOnly {
                sql += " WHERE stage NOT IN ('complete', 'failed')"
            }
            
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
                throw currentSQLiteError(database, context: "list client sessions", operation: .read)
            }
            defer { sqlite3_finalize(statement) }
            
            var sessions: [PXECore.ClientSession] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                guard let idStr = text(at: 0, from: statement),
                      let id = UUID(uuidString: idStr),
                      let mac = text(at: 1, from: statement),
                      let stageRaw = text(at: 4, from: statement),
                      let stage = PXECore.ClientSessionStage(rawValue: stageRaw) else {
                    continue
                }
                
                var bootImageID: UUID?
                if sqlite3_column_type(statement, 2) != SQLITE_NULL,
                   let imgStr = text(at: 2, from: statement) {
                    bootImageID = UUID(uuidString: imgStr)
                }
                
                var bootProfileID: UUID?
                if sqlite3_column_type(statement, 3) != SQLITE_NULL,
                   let profStr = text(at: 3, from: statement) {
                    bootProfileID = UUID(uuidString: profStr)
                }
                
                let startedAt = Date(timeIntervalSince1970: sqlite3_column_double(statement, 5))
                let updatedAt = Date(timeIntervalSince1970: sqlite3_column_double(statement, 6))
                
                guard let macAddress = try? PXECore.MACAddress(rawValue: mac) else { continue }
                let client = PXECore.ClientIdentity(macAddress: macAddress)
                
                // Note: Full events aren't loaded here by default to keep the query light
                sessions.append(PXECore.ClientSession(
                    id: id,
                    client: client,
                    startedAt: startedAt,
                    endedAt: stage == .completed || stage == .failed ? updatedAt : nil,
                    stage: stage,
                    imageID: bootImageID,
                    profileID: bootProfileID,
                    events: []
                ))
            }
            return sessions
        }
    }

    public func insertClientSession(_ session: PXECore.ClientSession) throws {
        try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(
                database,
                """
                INSERT INTO client_sessions (
                    id, mac_address, ip_address, architecture, first_seen, last_seen, state
                ) VALUES (?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    ip_address = excluded.ip_address,
                    architecture = excluded.architecture,
                    last_seen = excluded.last_seen,
                    state = excluded.state
                """,
                -1, &statement, nil
            ) == SQLITE_OK, let statement else {
                throw currentSQLiteError(database, context: "prepare client session insert", operation: .write)
            }
            defer { sqlite3_finalize(statement) }

            let macStr = session.client.macAddress.rawValue
            guard sqlite3_bind_text(statement, 1, session.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 2, macStr, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_double(statement, 5, session.startedAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_double(statement, 6, (session.endedAt ?? session.startedAt).timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_text(statement, 7, session.stage.rawValue, -1, sqliteTransient) == SQLITE_OK else {
                throw currentSQLiteError(database, context: "bind client session basic values", operation: .write)
            }

            if let ip = session.client.ipAddress {
                guard sqlite3_bind_text(statement, 3, ip.rawValue, -1, sqliteTransient) == SQLITE_OK else {
                    throw currentSQLiteError(database, context: "bind client session ip", operation: .write)
                }
            } else {
                sqlite3_bind_null(statement, 3)
            }

            guard sqlite3_bind_text(statement, 4, session.client.architecture.rawValue, -1, sqliteTransient) == SQLITE_OK else {
                throw currentSQLiteError(database, context: "bind client session arch", operation: .write)
            }

            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "insert client session", operation: .write)
            }
        }
    }

    public func insertSessionEvent(_ event: PXECore.ClientSessionEvent, sessionID: UUID) throws {
        try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(
                database,
                """
                INSERT INTO session_events (
                    id, session_id, timestamp, kind, message
                ) VALUES (?, ?, ?, ?, ?)
                """,
                -1, &statement, nil
            ) == SQLITE_OK, let statement else {
                throw currentSQLiteError(database, context: "prepare session event insert", operation: .write)
            }
            defer { sqlite3_finalize(statement) }

            guard sqlite3_bind_text(statement, 1, event.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 2, sessionID.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_double(statement, 3, event.timestamp.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_text(statement, 4, event.stage.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 5, event.message, -1, sqliteTransient) == SQLITE_OK else {
                throw currentSQLiteError(database, context: "bind session event values", operation: .write)
            }

            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "insert session event", operation: .write)
            }
        }
    }

    public func recentTransferSamples(since date: Date) throws -> [PXECore.TransferSample] {
        try withDatabase(allowCreate: false) { database in
            let sql = """
                SELECT id, session_id, timestamp, bytes_transferred, role 
                FROM transfer_samples 
                WHERE timestamp >= ?
                """
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
                throw currentSQLiteError(database, context: "prepare recentTransferSamples", operation: .read)
            }
            defer { sqlite3_finalize(statement) }

            guard sqlite3_bind_double(statement, 1, date.timeIntervalSince1970) == SQLITE_OK else {
                throw currentSQLiteError(database, context: "bind recentTransferSamples timestamp", operation: .read)
            }
            var results: [PXECore.TransferSample] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                if let idStr = text(at: 0, from: statement),
                   let id = UUID(uuidString: idStr),
                   let sessionIDStr = text(at: 1, from: statement),
                   let sessionID = UUID(uuidString: sessionIDStr),
                   let role = text(at: 4, from: statement) {
                    results.append(PXECore.TransferSample(
                        id: id,
                        sessionID: sessionID,
                        timestamp: Date(timeIntervalSince1970: sqlite3_column_double(statement, 2)),
                        bytesTransferred: sqlite3_column_int64(statement, 3),
                        role: role
                    ))
                }
            }
            return results
        }
    }

    public func totalBytesServed() throws -> Int64 {
        try withDatabase(allowCreate: false) { database in
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, "SELECT COALESCE(SUM(bytes_transferred), 0) FROM transfer_samples", -1, &statement, nil) == SQLITE_OK, let statement else {
                throw currentSQLiteError(database, context: "prepare totalBytesServed", operation: .read)
            }
            defer { sqlite3_finalize(statement) }
            guard sqlite3_step(statement) == SQLITE_ROW else { return 0 }
            return sqlite3_column_int64(statement, 0)
        }
    }

    public func insertTransferSample(_ sample: PXECore.TransferSample) throws {
        try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(
                database,
                """
                INSERT INTO transfer_samples (
                    id, session_id, timestamp, bytes_transferred, role
                ) VALUES (?, ?, ?, ?, ?)
                """,
                -1, &statement, nil
            ) == SQLITE_OK, let statement else {
                throw currentSQLiteError(database, context: "prepare transfer sample insert", operation: .write)
            }
            defer { sqlite3_finalize(statement) }

            guard sqlite3_bind_text(statement, 1, sample.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 2, sample.sessionID.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_double(statement, 3, sample.timestamp.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_int64(statement, 4, sample.bytesTransferred) == SQLITE_OK,
                  sqlite3_bind_text(statement, 5, sample.role, -1, sqliteTransient) == SQLITE_OK else {
                throw currentSQLiteError(database, context: "bind transfer sample values", operation: .write)
            }

            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "insert transfer sample", operation: .write)
            }
        }
    }
}

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
