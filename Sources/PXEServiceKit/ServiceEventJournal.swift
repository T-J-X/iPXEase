import Darwin
import Foundation
import PXECore
import SQLite3

/// Root-owned, append-only replay history for service, operation, session, and
/// telemetry observations. The journal has its own generation identifier so a
/// client can distinguish retention loss from replacement of durable state.
public actor ServiceEventJournal {
    public static let maximumRetainedEvents = 4_096
    private static let schemaVersion: Int32 = 1
    private static let maximumDatabaseBytes: Int64 = 128 * 1_024 * 1_024

    public let databaseURL: URL
    private let retentionLimit: Int
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init(
        databaseURL: URL,
        retentionLimit: Int = ServiceEventJournal.maximumRetainedEvents
    ) {
        self.databaseURL = databaseURL.standardizedFileURL
        self.retentionLimit = max(1, min(retentionLimit, Self.maximumRetainedEvents))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        self.encoder = encoder
        self.decoder = JSONDecoder()
    }

    @discardableResult
    public func append(
        _ payload: PXECore.ServiceEventPayload,
        timestamp: Date = Date()
    ) throws -> PXECore.ServiceEvent {
        // SQLite persists the Foundation date as a UNIX-epoch Double. Return
        // that same representation so an appended event is byte-for-byte
        // comparable with its replayed form.
        let persistedTimestamp = Date(timeIntervalSince1970: timestamp.timeIntervalSince1970)
        let placeholder = PXECore.ServiceEvent(sequence: 1, timestamp: persistedTimestamp, payload: payload)
        try placeholder.validate()
        let encoded = try encoder.encode(payload)
        return try withDatabase { database in
            var committed = false
            try execute("BEGIN IMMEDIATE", database: database)
            defer { if !committed { try? execute("ROLLBACK", database: database) } }

            let sql = "INSERT INTO service_event(timestamp, payload) VALUES(?, ?)"
            try withStatement(sql, database: database, context: "append a service event") { statement in
                guard sqlite3_bind_double(statement, 1, persistedTimestamp.timeIntervalSince1970) == SQLITE_OK,
                      encoded.withUnsafeBytes({ bytes in
                          sqlite3_bind_blob(statement, 2, bytes.baseAddress, Int32(bytes.count), sqliteTransient)
                      }) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_DONE else {
                    throw databaseError(database, context: "append a service event")
                }
            }
            let rawSequence = sqlite3_last_insert_rowid(database)
            guard rawSequence > 0 else {
                throw ServiceError.catalogCorrupt("The service-event journal returned an invalid sequence.")
            }
            try execute(
                "DELETE FROM service_event WHERE sequence NOT IN (SELECT sequence FROM service_event ORDER BY sequence DESC LIMIT \(retentionLimit))",
                database: database
            )
            try withStatement(
                "UPDATE journal_metadata SET updated_at = ? WHERE singleton = 1",
                database: database,
                context: "update service-event journal metadata"
            ) { statement in
                guard sqlite3_bind_double(statement, 1, persistedTimestamp.timeIntervalSince1970) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_DONE,
                      sqlite3_changes(database) == 1 else {
                    throw databaseError(database, context: "update service-event journal metadata")
                }
            }
            try execute("COMMIT", database: database)
            committed = true

            let event = PXECore.ServiceEvent(
                sequence: UInt64(rawSequence),
                timestamp: persistedTimestamp,
                payload: payload
            )
            try event.validate()
            return event
        }
    }

    public func page(
        _ request: PXECore.ServiceEventListingRequest
    ) throws -> PXECore.ServiceEventPage {
        try request.validate()
        return try withDatabase { database in
            let journalID = try readJournalID(database)
            let bounds = try sequenceBounds(database)
            let discontinuity: PXECore.ServiceEventReplayDiscontinuity
            let effectiveAfter: UInt64
            if let cursor = request.cursor, cursor.journalID != journalID {
                discontinuity = .journalReset
                effectiveAfter = bounds.oldest.map { $0 - 1 } ?? 0
            } else if let cursor = request.cursor,
                      let oldest = bounds.oldest,
                      cursor.afterSequence < oldest - 1 {
                discontinuity = .retentionGap
                effectiveAfter = oldest - 1
            } else {
                discontinuity = .none
                effectiveAfter = request.cursor?.afterSequence ?? 0
            }
            if discontinuity == .none,
               (bounds.latest.map { effectiveAfter > $0 } ?? (effectiveAfter > 0)) {
                throw ServiceEventContractError.invalid("The service-event cursor is ahead of the durable journal.")
            }

            let fetched = try readEvents(
                after: effectiveAfter,
                limit: request.limit + 1,
                database: database
            )
            let hasMore = fetched.count > request.limit
            let events = Array(fetched.prefix(request.limit))
            let cursorSequence: UInt64
            if let last = events.last {
                cursorSequence = last.sequence
            } else if discontinuity == .none {
                cursorSequence = effectiveAfter
            } else {
                cursorSequence = bounds.latest ?? 0
            }
            let page = PXECore.ServiceEventPage(
                journalID: journalID,
                events: events,
                cursor: .init(journalID: journalID, afterSequence: cursorSequence),
                oldestAvailableSequence: bounds.oldest,
                latestSequence: bounds.latest,
                hasMore: hasMore,
                discontinuity: discontinuity
            )
            try page.validate(for: request)
            return page
        }
    }

    private func readEvents(
        after sequence: UInt64,
        limit: Int,
        database: OpaquePointer
    ) throws -> [PXECore.ServiceEvent] {
        guard sequence <= UInt64(Int64.max) else {
            throw ServiceEventContractError.invalid("The service-event cursor exceeds the supported sequence range.")
        }
        let sql = "SELECT sequence, timestamp, payload FROM service_event WHERE sequence > ? ORDER BY sequence LIMIT \(limit)"
        var result: [PXECore.ServiceEvent] = []
        try withStatement(sql, database: database, context: "read service events") { statement in
            guard sqlite3_bind_int64(statement, 1, Int64(sequence)) == SQLITE_OK else {
                throw databaseError(database, context: "bind the service-event cursor")
            }
            while true {
                switch sqlite3_step(statement) {
                case SQLITE_DONE:
                    return
                case SQLITE_ROW:
                    let rawSequence = sqlite3_column_int64(statement, 0)
                    let timestamp = Date(timeIntervalSince1970: sqlite3_column_double(statement, 1))
                    let byteCount = Int(sqlite3_column_bytes(statement, 2))
                    guard rawSequence > 0,
                          byteCount > 0,
                          byteCount <= PXECore.ServiceEvent.maximumEncodedPayloadBytes,
                          let bytes = sqlite3_column_blob(statement, 2) else {
                        throw ServiceError.catalogCorrupt("A service-event journal row is invalid.")
                    }
                    let payload = try decoder.decode(
                        PXECore.ServiceEventPayload.self,
                        from: Data(bytes: bytes, count: byteCount)
                    )
                    let event = PXECore.ServiceEvent(
                        sequence: UInt64(rawSequence),
                        timestamp: timestamp,
                        payload: payload
                    )
                    try event.validate()
                    result.append(event)
                default:
                    throw databaseError(database, context: "read service events")
                }
            }
        }
        return result
    }

    private func sequenceBounds(_ database: OpaquePointer) throws -> (oldest: UInt64?, latest: UInt64?) {
        try withStatement(
            "SELECT min(sequence), max(sequence) FROM service_event",
            database: database,
            context: "read service-event bounds"
        ) { statement in
            guard sqlite3_step(statement) == SQLITE_ROW else {
                throw databaseError(database, context: "read service-event bounds")
            }
            let rawOldest = sqlite3_column_type(statement, 0) == SQLITE_NULL
                ? nil
                : sqlite3_column_int64(statement, 0)
            let rawLatest = sqlite3_column_type(statement, 1) == SQLITE_NULL
                ? nil
                : sqlite3_column_int64(statement, 1)
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw databaseError(database, context: "finish service-event bounds")
            }
            guard rawOldest.map({ $0 > 0 }) ?? true,
                  rawLatest.map({ $0 > 0 }) ?? true else {
                throw ServiceError.catalogCorrupt("The service-event journal has invalid sequence bounds.")
            }
            return (rawOldest.map(UInt64.init), rawLatest.map(UInt64.init))
        }
    }

    private func readJournalID(_ database: OpaquePointer) throws -> UUID {
        try withStatement(
            "SELECT journal_id FROM journal_metadata WHERE singleton = 1",
            database: database,
            context: "read the service-event journal identity"
        ) { statement in
            guard sqlite3_step(statement) == SQLITE_ROW,
                  let bytes = sqlite3_column_text(statement, 0),
                  let identifier = UUID(uuidString: String(cString: bytes)),
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw ServiceError.catalogCorrupt("The service-event journal identity is invalid.")
            }
            return identifier
        }
    }

    private func withDatabase<Result>(_ body: (OpaquePointer) throws -> Result) throws -> Result {
        try prepareDatabaseFile()
        var database: OpaquePointer?
        let status = sqlite3_open_v2(
            databaseURL.path,
            &database,
            SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX,
            nil
        )
        guard status == SQLITE_OK, let database else {
            let message = database.map { String(cString: sqlite3_errmsg($0)) } ?? "SQLite could not open the file."
            if let database { sqlite3_close_v2(database) }
            throw ServiceError.catalogCorrupt("Could not open the service-event journal: \(message)")
        }
        defer { sqlite3_close_v2(database) }
        sqlite3_extended_result_codes(database, 1)
        sqlite3_busy_timeout(database, 5_000)
        try configureAndMigrate(database)
        return try body(database)
    }

    private func configureAndMigrate(_ database: OpaquePointer) throws {
        try execute("PRAGMA trusted_schema = OFF", database: database)
        try execute("PRAGMA journal_mode = DELETE", database: database)
        try execute("PRAGMA synchronous = FULL", database: database)
        try execute("PRAGMA foreign_keys = ON", database: database)
        guard try scalarText("PRAGMA quick_check", database: database) == "ok" else {
            throw ServiceError.catalogCorrupt("The service-event journal failed its integrity check.")
        }
        let version = try scalarInt32("PRAGMA user_version", database: database)
        guard version >= 0, version <= Self.schemaVersion else {
            throw ServiceError.catalogCorrupt(
                "Unsupported service-event journal schema version \(version); this build supports \(Self.schemaVersion)."
            )
        }
        if version == 0 {
            guard try scalarInt32(
                "SELECT count(*) FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
                database: database
            ) == 0 else {
                throw ServiceError.catalogCorrupt("The service-event journal contains an unknown unversioned schema.")
            }
            var committed = false
            try execute("BEGIN EXCLUSIVE", database: database)
            defer { if !committed { try? execute("ROLLBACK", database: database) } }
            try execute(
                """
                CREATE TABLE journal_metadata(
                    singleton INTEGER PRIMARY KEY CHECK(singleton = 1),
                    schema_version INTEGER NOT NULL CHECK(schema_version = 1),
                    journal_id TEXT NOT NULL,
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL
                )
                """,
                database: database
            )
            try execute(
                """
                CREATE TABLE service_event(
                    sequence INTEGER PRIMARY KEY AUTOINCREMENT CHECK(sequence > 0),
                    timestamp REAL NOT NULL,
                    payload BLOB NOT NULL CHECK(length(payload) > 0 AND length(payload) <= \(PXECore.ServiceEvent.maximumEncodedPayloadBytes))
                )
                """,
                database: database
            )
            let now = Date().timeIntervalSince1970
            let journalID = UUID().uuidString
            let insert = "INSERT INTO journal_metadata(singleton, schema_version, journal_id, created_at, updated_at) VALUES(1, 1, ?, ?, ?)"
            try withStatement(insert, database: database, context: "create service-event journal metadata") { statement in
                guard sqlite3_bind_text(statement, 1, journalID, -1, sqliteTransient) == SQLITE_OK,
                      sqlite3_bind_double(statement, 2, now) == SQLITE_OK,
                      sqlite3_bind_double(statement, 3, now) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_DONE else {
                    throw databaseError(database, context: "create service-event journal metadata")
                }
            }
            try execute("PRAGMA user_version = 1", database: database)
            try execute("COMMIT", database: database)
            committed = true
        }
        guard try scalarInt32("SELECT count(*) FROM journal_metadata", database: database) == 1,
              try scalarInt32("SELECT count(*) FROM pragma_table_info('service_event')", database: database) == 3 else {
            throw ServiceError.catalogCorrupt("The service-event journal schema is incomplete.")
        }
        _ = try readJournalID(database)
    }

    private func prepareDatabaseFile() throws {
        guard databaseURL.isFileURL,
              databaseURL.path.hasPrefix("/"),
              !databaseURL.lastPathComponent.isEmpty else {
            throw ServiceError.invalidConfiguration("The service-event journal requires an absolute local path.")
        }
        let directory = databaseURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var directoryMetadata = stat()
        guard lstat(directory.path, &directoryMetadata) == 0,
              directoryMetadata.st_mode & S_IFMT == S_IFDIR,
              directoryMetadata.st_uid == geteuid() else {
            throw ServiceError.catalogCorrupt("The service-event journal directory is not owner-controlled.")
        }
        guard chmod(directory.path, 0o700) == 0 else {
            throw ServiceError.catalogCorrupt("Could not secure the service-event journal directory.")
        }
        guard lstat(directory.path, &directoryMetadata) == 0,
              directoryMetadata.st_mode & S_IFMT == S_IFDIR,
              directoryMetadata.st_uid == geteuid(),
              directoryMetadata.st_mode & mode_t(0o7777) == 0o700 else {
            throw ServiceError.catalogCorrupt("The service-event journal directory is not private and owner-controlled.")
        }
        var metadata = stat()
        if lstat(databaseURL.path, &metadata) != 0 {
            guard errno == ENOENT else {
                throw ServiceError.catalogCorrupt("The service-event journal could not be inspected.")
            }
            let descriptor = open(
                databaseURL.path,
                O_CREAT | O_EXCL | O_RDWR | O_CLOEXEC | O_NOFOLLOW,
                mode_t(0o600)
            )
            guard descriptor >= 0 else {
                throw ServiceError.catalogCorrupt("The service-event journal could not be created safely.")
            }
            close(descriptor)
            guard lstat(databaseURL.path, &metadata) == 0 else {
                throw ServiceError.catalogCorrupt("The service-event journal could not be reinspected.")
            }
        }
        guard metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == geteuid(),
              metadata.st_nlink == 1,
              metadata.st_mode & mode_t(0o7777) == 0o600,
              metadata.st_size >= 0,
              metadata.st_size <= Self.maximumDatabaseBytes else {
            throw ServiceError.catalogCorrupt("The service-event journal file is unsafe or exceeds its size bound.")
        }
    }

    private func withStatement<Result>(
        _ sql: String,
        database: OpaquePointer,
        context: String,
        _ body: (OpaquePointer) throws -> Result
    ) throws -> Result {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw databaseError(database, context: context)
        }
        defer { sqlite3_finalize(statement) }
        return try body(statement)
    }

    private func execute(_ sql: String, database: OpaquePointer) throws {
        var errorMessage: UnsafeMutablePointer<CChar>?
        let status = sqlite3_exec(database, sql, nil, nil, &errorMessage)
        guard status == SQLITE_OK else {
            let message = errorMessage.map { String(cString: $0) }
            sqlite3_free(errorMessage)
            throw ServiceError.catalogCorrupt(
                "Could not update the service-event journal: \(message ?? String(cString: sqlite3_errmsg(database)))"
            )
        }
    }

    private func scalarInt32(_ sql: String, database: OpaquePointer) throws -> Int32 {
        try withStatement(sql, database: database, context: "read service-event journal metadata") { statement in
            guard sqlite3_step(statement) == SQLITE_ROW else {
                throw databaseError(database, context: "read service-event journal metadata")
            }
            let value = sqlite3_column_int(statement, 0)
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw databaseError(database, context: "finish service-event journal metadata")
            }
            return value
        }
    }

    private func scalarText(_ sql: String, database: OpaquePointer) throws -> String {
        try withStatement(sql, database: database, context: "read service-event journal integrity") { statement in
            guard sqlite3_step(statement) == SQLITE_ROW,
                  let bytes = sqlite3_column_text(statement, 0) else {
                throw databaseError(database, context: "read service-event journal integrity")
            }
            let value = String(cString: bytes)
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw databaseError(database, context: "finish service-event journal integrity")
            }
            return value
        }
    }

    private func databaseError(_ database: OpaquePointer, context: String) -> ServiceError {
        .catalogCorrupt("Could not \(context): \(String(cString: sqlite3_errmsg(database)))")
    }
}
