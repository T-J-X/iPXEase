import Darwin
import Foundation
import PXECore
import SQLite3

/// Root-owned, append-only replay history for service, operation, session, and
/// telemetry observations. The journal has its own generation identifier so a
/// client can distinguish retention loss from replacement of durable state.
public actor ServiceEventJournal {
    enum AdvisoryAuditDiscontinuityCause: String, CaseIterable, Sendable {
        case queueCapacityExceeded = "queue_capacity_exceeded"
        case terminalAppendUnconfirmed = "terminal_append_unconfirmed"
    }

    struct AdvisoryAuditDiscontinuity: Equatable, Sendable {
        let cause: AdvisoryAuditDiscontinuityCause
        let observedAt: Date
    }

    private struct MigrationSchemaColumn {
        let ordinal: Int32
        let type: String
        let isNotNull: Bool
        let defaultSQL: String?
        let primaryKeyPosition: Int32
        let hidden: Int32
    }

    private struct DatabaseFileIdentity: Equatable {
        let device: dev_t
        let inode: ino_t

        init(_ metadata: stat) {
            device = metadata.st_dev
            inode = metadata.st_ino
        }
    }

    private struct DatabaseAuthorityIdentity: Equatable {
        let directory: DatabaseFileIdentity
        let file: DatabaseFileIdentity
    }

    public static let maximumRetainedEvents = 4_096
    static let databaseSchemaVersion: Int32 = 2
    private static let maximumDatabaseBytes: Int64 = 128 * 1_024 * 1_024

    public let databaseURL: URL
    private let retentionLimit: Int
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    private var fullyValidatedDatabaseAuthority: DatabaseAuthorityIdentity?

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

    func validateDataRootMigrationAuthority(
        expectedUserVersion: Int32
    ) throws {
        guard (1...Self.databaseSchemaVersion).contains(expectedUserVersion) else {
            throw ServiceError.catalogCorrupt(
                "Unsupported service-event migration schema version \(expectedUserVersion)."
            )
        }
        try withExistingDataRootMigrationDatabase { database in
            guard try scalarInt32("PRAGMA user_version", database: database)
                    == expectedUserVersion else {
                throw ServiceError.catalogCorrupt(
                    "The private service-event migration snapshot changed schema version."
                )
            }
            try configureAndMigrate(database, databaseAuthority: nil)
            try verifyExpectedSchema(database)
        }
    }

    func advisoryAuditDiscontinuity() throws -> AdvisoryAuditDiscontinuity? {
        try withDatabase { database in
            try readAdvisoryAuditDiscontinuity(database)
        }
    }

    /// Reads an already-existing journal without creating or migrating durable
    /// state. Read-only runtime surfaces use this path so an absent data root
    /// remains absent; schema v1 cannot contain this v2 marker and therefore
    /// returns nil after its authority has been validated.
    func advisoryAuditDiscontinuityIfPresent() throws -> AdvisoryAuditDiscontinuity? {
        let loaded: AdvisoryAuditDiscontinuity?? = try withExistingReadOnlyDatabase {
            database in
            try execute("PRAGMA trusted_schema = OFF", database: database)
            try execute("PRAGMA query_only = ON", database: database)
            var committed = false
            try execute("BEGIN", database: database)
            defer { if !committed { try? execute("ROLLBACK", database: database) } }
            guard try scalarText("PRAGMA quick_check", database: database) == "ok" else {
                throw ServiceError.catalogCorrupt(
                    "The service-event journal failed its read-only integrity check."
                )
            }
            let version = try scalarInt32("PRAGMA user_version", database: database)
            guard version == 1 || version == Self.databaseSchemaVersion else {
                throw ServiceError.catalogCorrupt(
                    "Unsupported service-event journal schema version \(version); this build supports \(Self.databaseSchemaVersion)."
                )
            }
            try verifyExpectedSchema(
                database,
                schemaVersion: version,
                performConstraintWriteProbes: false
            )
            let marker = version == Self.databaseSchemaVersion
                ? try readAdvisoryAuditDiscontinuity(database)
                : nil
            try execute("COMMIT", database: database)
            committed = true
            return marker
        }
        return loaded ?? nil
    }

    @discardableResult
    func markAdvisoryAuditDiscontinuity(
        cause: AdvisoryAuditDiscontinuityCause,
        observedAt: Date = Date()
    ) throws -> AdvisoryAuditDiscontinuity {
        let persistedTimestamp = observedAt.timeIntervalSince1970
        guard persistedTimestamp.isFinite, persistedTimestamp >= 0 else {
            throw ServiceError.invalidConfiguration(
                "The advisory-audit discontinuity timestamp is invalid."
            )
        }
        let persisted = AdvisoryAuditDiscontinuity(
            cause: cause,
            observedAt: Date(timeIntervalSince1970: persistedTimestamp)
        )
        return try withDatabase { database in
            var committed = false
            try execute("BEGIN IMMEDIATE", database: database)
            defer { if !committed { try? execute("ROLLBACK", database: database) } }

            if let existing = try readAdvisoryAuditDiscontinuity(database) {
                try execute("COMMIT", database: database)
                committed = true
                return existing
            }
            try withStatement(
                """
                UPDATE journal_metadata
                SET advisory_audit_discontinuity_kind = ?,
                    advisory_audit_discontinuity_observed_at = ?,
                    updated_at = ?
                WHERE singleton = 1
                  AND advisory_audit_discontinuity_kind IS NULL
                  AND advisory_audit_discontinuity_observed_at IS NULL
                """,
                database: database,
                context: "persist the advisory-audit discontinuity"
            ) { statement in
                guard sqlite3_bind_text(
                    statement,
                    1,
                    cause.rawValue,
                    -1,
                    sqliteTransient
                ) == SQLITE_OK,
                sqlite3_bind_double(statement, 2, persistedTimestamp) == SQLITE_OK,
                sqlite3_bind_double(statement, 3, persistedTimestamp) == SQLITE_OK,
                sqlite3_step(statement) == SQLITE_DONE,
                sqlite3_changes(database) == 1 else {
                    throw databaseError(
                        database,
                        context: "persist the advisory-audit discontinuity"
                    )
                }
            }
            guard try readAdvisoryAuditDiscontinuity(database) == persisted else {
                throw ServiceError.catalogCorrupt(
                    "The advisory-audit discontinuity was not persisted exactly."
                )
            }
            try execute("COMMIT", database: database)
            committed = true
            return persisted
        }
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

    private func readAdvisoryAuditDiscontinuity(
        _ database: OpaquePointer
    ) throws -> AdvisoryAuditDiscontinuity? {
        try withStatement(
            """
            SELECT advisory_audit_discontinuity_kind,
                   advisory_audit_discontinuity_observed_at
            FROM journal_metadata
            WHERE singleton = 1
            """,
            database: database,
            context: "read the advisory-audit discontinuity"
        ) { statement in
            guard sqlite3_step(statement) == SQLITE_ROW else {
                throw databaseError(database, context: "read the advisory-audit discontinuity")
            }
            let kindType = sqlite3_column_type(statement, 0)
            let timestampType = sqlite3_column_type(statement, 1)
            let result: AdvisoryAuditDiscontinuity?
            if kindType == SQLITE_NULL, timestampType == SQLITE_NULL {
                result = nil
            } else {
                guard kindType == SQLITE_TEXT,
                      timestampType == SQLITE_FLOAT,
                      let kindBytes = sqlite3_column_text(statement, 0),
                      let cause = AdvisoryAuditDiscontinuityCause(
                          rawValue: String(cString: kindBytes)
                      ) else {
                    throw ServiceError.catalogCorrupt(
                        "The advisory-audit discontinuity metadata is invalid."
                    )
                }
                let timestamp = sqlite3_column_double(statement, 1)
                guard timestamp.isFinite, timestamp >= 0 else {
                    throw ServiceError.catalogCorrupt(
                        "The advisory-audit discontinuity timestamp is invalid."
                    )
                }
                result = AdvisoryAuditDiscontinuity(
                    cause: cause,
                    observedAt: Date(timeIntervalSince1970: timestamp)
                )
            }
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw databaseError(database, context: "finish the advisory-audit discontinuity")
            }
            return result
        }
    }

    private func withDatabase<Result>(_ body: (OpaquePointer) throws -> Result) throws -> Result {
        let expectedAuthority = try prepareDatabaseFile()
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
        try validateDatabaseAuthorityIdentity(expectedAuthority)
        try configureAndMigrate(database, databaseAuthority: expectedAuthority)
        return try body(database)
    }

    /// Migration authority must inspect the already-normalized candidate as it
    /// exists. In particular, it must not create an absent file or upgrade an
    /// empty schema before comparing the caller's observed user_version.
    private func withExistingDataRootMigrationDatabase<Result>(
        _ body: (OpaquePointer) throws -> Result
    ) throws -> Result {
        try validateExistingDataRootMigrationDatabaseFile()
        var database: OpaquePointer?
        let status = sqlite3_open_v2(
            databaseURL.path,
            &database,
            SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX,
            nil
        )
        guard status == SQLITE_OK, let database else {
            let message = database.map {
                String(cString: sqlite3_errmsg($0))
            } ?? "SQLite could not open the existing file."
            if let database { sqlite3_close_v2(database) }
            throw ServiceError.catalogCorrupt(
                "Could not open the existing service-event migration snapshot: \(message)"
            )
        }
        defer { sqlite3_close_v2(database) }
        sqlite3_extended_result_codes(database, 1)
        sqlite3_busy_timeout(database, 0)
        return try body(database)
    }

    private func withExistingReadOnlyDatabase<Result>(
        _ body: (OpaquePointer) throws -> Result
    ) throws -> Result? {
        guard databaseURL.isFileURL,
              databaseURL.path.hasPrefix("/"),
              !databaseURL.lastPathComponent.isEmpty else {
            throw ServiceError.invalidConfiguration(
                "The service-event journal requires an absolute local path."
            )
        }
        let directory = databaseURL.deletingLastPathComponent()
        var directoryMetadata = stat()
        if lstat(directory.path, &directoryMetadata) != 0 {
            guard errno == ENOENT else {
                throw ServiceError.catalogCorrupt(
                    "The service-event journal directory could not be inspected read-only."
                )
            }
            return nil
        }
        guard directoryMetadata.st_mode & S_IFMT == S_IFDIR,
              directoryMetadata.st_uid == geteuid(),
              directoryMetadata.st_mode & mode_t(0o7777) == mode_t(0o700) else {
            throw ServiceError.catalogCorrupt(
                "The service-event journal directory is not private and owner-controlled."
            )
        }

        var metadata = stat()
        if lstat(databaseURL.path, &metadata) != 0 {
            guard errno == ENOENT else {
                throw ServiceError.catalogCorrupt(
                    "The service-event journal could not be inspected read-only."
                )
            }
            return nil
        }
        try validateDatabaseFileMetadata(metadata)
        let expectedAuthority = DatabaseAuthorityIdentity(
            directory: DatabaseFileIdentity(directoryMetadata),
            file: DatabaseFileIdentity(metadata)
        )

        var database: OpaquePointer?
        let status = sqlite3_open_v2(
            databaseURL.path,
            &database,
            SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX,
            nil
        )
        guard status == SQLITE_OK, let database else {
            let message = database.map {
                String(cString: sqlite3_errmsg($0))
            } ?? "SQLite could not open the existing file."
            if let database { sqlite3_close_v2(database) }
            throw ServiceError.catalogCorrupt(
                "Could not open the existing service-event journal read-only: \(message)"
            )
        }
        defer { sqlite3_close_v2(database) }
        sqlite3_extended_result_codes(database, 1)
        sqlite3_busy_timeout(database, 5_000)
        try validateDatabaseAuthorityIdentity(expectedAuthority)
        return try body(database)
    }

    private func validateExistingDataRootMigrationDatabaseFile() throws {
        guard databaseURL.isFileURL,
              databaseURL.path.hasPrefix("/"),
              !databaseURL.lastPathComponent.isEmpty else {
            throw ServiceError.invalidConfiguration(
                "The service-event migration snapshot requires an absolute local path."
            )
        }
        let directory = databaseURL.deletingLastPathComponent()
        var directoryMetadata = stat()
        guard lstat(directory.path, &directoryMetadata) == 0,
              directoryMetadata.st_mode & S_IFMT == S_IFDIR,
              directoryMetadata.st_uid == geteuid(),
              directoryMetadata.st_mode & mode_t(0o022) == 0 else {
            throw ServiceError.catalogCorrupt(
                "The service-event migration snapshot directory is not owner-controlled."
            )
        }
        var metadata = stat()
        guard lstat(databaseURL.path, &metadata) == 0 else {
            throw ServiceError.catalogCorrupt(
                errno == ENOENT
                    ? "The service-event migration snapshot is missing."
                    : "The service-event migration snapshot could not be inspected."
            )
        }
        guard metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == geteuid(),
              metadata.st_nlink == 1,
              metadata.st_mode & mode_t(0o7777) == mode_t(0o600),
              metadata.st_size >= 0,
              metadata.st_size <= Self.maximumDatabaseBytes else {
            throw ServiceError.catalogCorrupt(
                "The service-event migration snapshot file is unsafe or exceeds its size bound."
            )
        }
    }

    private func configureAndMigrate(
        _ database: OpaquePointer,
        databaseAuthority: DatabaseAuthorityIdentity?
    ) throws {
        try execute("PRAGMA trusted_schema = OFF", database: database)
        try execute("PRAGMA journal_mode = DELETE", database: database)
        try execute("PRAGMA synchronous = FULL", database: database)
        try execute("PRAGMA foreign_keys = ON", database: database)
        guard try scalarText("PRAGMA quick_check", database: database) == "ok" else {
            throw ServiceError.catalogCorrupt("The service-event journal failed its integrity check.")
        }
        let version = try scalarInt32("PRAGMA user_version", database: database)
        guard version >= 0, version <= Self.databaseSchemaVersion else {
            throw ServiceError.catalogCorrupt(
                "Unsupported service-event journal schema version \(version); this build supports \(Self.databaseSchemaVersion)."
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
            try execute(metadataTableDefinition(schemaVersion: 2), database: database)
            try execute(serviceEventTableDefinition(), database: database)
            let now = Date().timeIntervalSince1970
            let journalID = UUID().uuidString
            let insert =
                "INSERT INTO journal_metadata(singleton, schema_version, journal_id, created_at, updated_at) "
                + "VALUES(1, 2, ?, ?, ?)"
            try withStatement(insert, database: database, context: "create service-event journal metadata") { statement in
                guard sqlite3_bind_text(statement, 1, journalID, -1, sqliteTransient) == SQLITE_OK,
                      sqlite3_bind_double(statement, 2, now) == SQLITE_OK,
                      sqlite3_bind_double(statement, 3, now) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_DONE else {
                    throw databaseError(database, context: "create service-event journal metadata")
                }
            }
            try execute("PRAGMA user_version = 2", database: database)
            try execute("COMMIT", database: database)
            committed = true
        } else if version == 1 {
            try verifyExpectedSchema(database, schemaVersion: 1)
            try migrateSchemaV1ToV2(database)
        }
        guard try scalarInt32("PRAGMA user_version", database: database)
                == Self.databaseSchemaVersion,
              try scalarInt32("SELECT count(*) FROM journal_metadata", database: database) == 1,
              try scalarInt32("SELECT count(*) FROM pragma_table_info('journal_metadata')", database: database) == 7,
              try scalarInt32("SELECT count(*) FROM pragma_table_info('service_event')", database: database) == 3 else {
            throw ServiceError.catalogCorrupt("The service-event journal schema is incomplete.")
        }
        _ = try readJournalID(database)
        _ = try readAdvisoryAuditDiscontinuity(database)
        let requiresConstraintWriteProbes = databaseAuthority.map {
            fullyValidatedDatabaseAuthority != $0
        } ?? true
        try verifyExpectedSchema(
            database,
            performConstraintWriteProbes: requiresConstraintWriteProbes
        )
        fullyValidatedDatabaseAuthority = databaseAuthority
    }

    private func migrateSchemaV1ToV2(_ database: OpaquePointer) throws {
        var committed = false
        try execute("BEGIN EXCLUSIVE", database: database)
        defer { if !committed { try? execute("ROLLBACK", database: database) } }
        try execute(
            "ALTER TABLE journal_metadata RENAME TO journal_metadata_v1",
            database: database
        )
        try execute(metadataTableDefinition(schemaVersion: 2), database: database)
        try execute(
            """
            INSERT INTO journal_metadata(
                singleton,
                schema_version,
                journal_id,
                created_at,
                updated_at,
                advisory_audit_discontinuity_kind,
                advisory_audit_discontinuity_observed_at
            )
            SELECT singleton, 2, journal_id, created_at, updated_at, NULL, NULL
            FROM journal_metadata_v1
            """,
            database: database
        )
        try execute("DROP TABLE journal_metadata_v1", database: database)
        try execute("PRAGMA user_version = 2", database: database)
        try execute("COMMIT", database: database)
        committed = true
        fullyValidatedDatabaseAuthority = nil
    }

    private func metadataTableDefinition(schemaVersion: Int32) -> String {
        if schemaVersion == 1 {
            return """
                CREATE TABLE journal_metadata(
                    singleton INTEGER PRIMARY KEY CHECK(singleton = 1),
                    schema_version INTEGER NOT NULL CHECK(schema_version = 1),
                    journal_id TEXT NOT NULL,
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL
                )
                """
        }
        return """
            CREATE TABLE journal_metadata(
                singleton INTEGER PRIMARY KEY CHECK(singleton = 1),
                schema_version INTEGER NOT NULL CHECK(schema_version = 2),
                journal_id TEXT NOT NULL,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                advisory_audit_discontinuity_kind TEXT,
                advisory_audit_discontinuity_observed_at REAL,
                CHECK(
                    (
                        advisory_audit_discontinuity_kind IS NULL
                        AND advisory_audit_discontinuity_observed_at IS NULL
                    )
                    OR (
                        advisory_audit_discontinuity_kind IS NOT NULL
                        AND advisory_audit_discontinuity_observed_at IS NOT NULL
                        AND typeof(advisory_audit_discontinuity_kind) = 'text'
                        AND advisory_audit_discontinuity_kind IN (
                            'queue_capacity_exceeded',
                            'terminal_append_unconfirmed'
                        )
                        AND typeof(advisory_audit_discontinuity_observed_at) = 'real'
                        AND advisory_audit_discontinuity_observed_at >= 0
                    )
                )
            )
            """
    }

    private func serviceEventTableDefinition() -> String {
        """
        CREATE TABLE service_event(
            sequence INTEGER PRIMARY KEY AUTOINCREMENT CHECK(sequence > 0),
            timestamp REAL NOT NULL,
            payload BLOB NOT NULL CHECK(length(payload) > 0 AND length(payload) <= \(PXECore.ServiceEvent.maximumEncodedPayloadBytes))
        )
        """
    }

    private func verifyExpectedSchema(
        _ database: OpaquePointer,
        schemaVersion: Int32 = ServiceEventJournal.databaseSchemaVersion,
        performConstraintWriteProbes: Bool = true
    ) throws {
        guard schemaVersion == 1 || schemaVersion == Self.databaseSchemaVersion,
              try scalarInt32("PRAGMA user_version", database: database) == schemaVersion else {
            throw ServiceError.catalogCorrupt(
                "The service-event journal schema version is not authoritative."
            )
        }
        let expectedTables: Set<String> = ["journal_metadata", "service_event"]
        guard try userTableNames(database) == expectedTables else {
            throw ServiceError.catalogCorrupt(
                "The service-event journal contains an unexpected table set."
            )
        }

        let metadataColumns = try migrationSchemaColumns(
            "journal_metadata",
            database: database
        )
        var metadataOrder = [
            "singleton", "schema_version", "journal_id", "created_at", "updated_at",
        ]
        var metadataAuthority: [(String, String, Bool, Int32)] = [
            ("singleton", "INTEGER", false, 1),
            ("schema_version", "INTEGER", true, 0),
            ("journal_id", "TEXT", true, 0),
            ("created_at", "REAL", true, 0),
            ("updated_at", "REAL", true, 0),
        ]
        if schemaVersion == 2 {
            metadataOrder.append(contentsOf: [
                "advisory_audit_discontinuity_kind",
                "advisory_audit_discontinuity_observed_at",
            ])
            metadataAuthority.append(contentsOf: [
                ("advisory_audit_discontinuity_kind", "TEXT", false, 0),
                ("advisory_audit_discontinuity_observed_at", "REAL", false, 0),
            ])
        }
        guard migrationSchemaColumns(
            metadataColumns,
            matchOrder: metadataOrder,
            authority: metadataAuthority
        ) else {
            throw ServiceError.catalogCorrupt(
                "The service-event journal has an invalid journal_metadata table."
            )
        }

        let eventColumns = try migrationSchemaColumns(
            "service_event",
            database: database
        )
        let eventAuthority: [(String, String, Bool, Int32)] = [
            ("sequence", "INTEGER", false, 1),
            ("timestamp", "REAL", true, 0),
            ("payload", "BLOB", true, 0),
        ]
        guard migrationSchemaColumns(
            eventColumns,
            matchOrder: ["sequence", "timestamp", "payload"],
            authority: eventAuthority
        ) else {
            throw ServiceError.catalogCorrupt(
                "The service-event journal has an invalid service_event table."
            )
        }

        try verifyCanonicalTableDefinitions(database, schemaVersion: schemaVersion)
        try verifySchemaObjectInventory(database)
        try verifyOperationalConstraints(
            database,
            schemaVersion: schemaVersion,
            performWriteProbes: performConstraintWriteProbes
        )
    }

    private func userTableNames(_ database: OpaquePointer) throws -> Set<String> {
        try stringSet(
            "SELECT name FROM sqlite_schema WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
            database: database,
            context: "inspect service-event tables"
        )
    }

    private func migrationSchemaColumns(
        _ table: String,
        database: OpaquePointer
    ) throws -> [String: MigrationSchemaColumn] {
        var result: [String: MigrationSchemaColumn] = [:]
        try withStatement(
            "SELECT cid, name, type, \"notnull\", dflt_value, pk, hidden FROM pragma_table_xinfo(?)",
            database: database,
            context: "inspect service-event columns"
        ) { statement in
            guard sqlite3_bind_text(statement, 1, table, -1, sqliteTransient) == SQLITE_OK else {
                throw databaseError(database, context: "bind service-event table inspection")
            }
            while true {
                switch sqlite3_step(statement) {
                case SQLITE_ROW:
                    guard let nameBytes = sqlite3_column_text(statement, 1),
                          let typeBytes = sqlite3_column_text(statement, 2) else {
                        throw ServiceError.catalogCorrupt(
                            "The service-event journal contains an unnamed or untyped column."
                        )
                    }
                    let name = String(cString: nameBytes)
                    let defaultSQL = sqlite3_column_text(statement, 4).map {
                        String(cString: $0)
                    }
                    guard result[name] == nil else {
                        throw ServiceError.catalogCorrupt(
                            "The service-event journal contains a duplicate column."
                        )
                    }
                    result[name] = .init(
                        ordinal: sqlite3_column_int(statement, 0),
                        type: String(cString: typeBytes).uppercased(),
                        isNotNull: sqlite3_column_int(statement, 3) != 0,
                        defaultSQL: defaultSQL,
                        primaryKeyPosition: sqlite3_column_int(statement, 5),
                        hidden: sqlite3_column_int(statement, 6)
                    )
                case SQLITE_DONE:
                    return
                default:
                    throw databaseError(database, context: "inspect service-event columns")
                }
            }
        }
        return result
    }

    private func migrationSchemaColumns(
        _ actual: [String: MigrationSchemaColumn],
        matchOrder order: [String],
        authority: [(String, String, Bool, Int32)]
    ) -> Bool {
        guard actual.count == order.count,
              Set(actual.keys) == Set(order),
              order.enumerated().allSatisfy({ actual[$0.element]?.ordinal == Int32($0.offset) }) else {
            return false
        }
        return authority.allSatisfy { name, type, isNotNull, primaryKeyPosition in
            guard let column = actual[name] else { return false }
            return column.type == type
                && column.isNotNull == isNotNull
                && column.defaultSQL == nil
                && column.primaryKeyPosition == primaryKeyPosition
                && column.hidden == 0
        }
    }

    private func migrationSchemaTokens(
        table: String,
        database: OpaquePointer
    ) throws -> [String] {
        try withStatement(
            "SELECT sql FROM sqlite_schema WHERE type = 'table' AND name = ?",
            database: database,
            context: "read service-event schema authority"
        ) { statement in
            guard sqlite3_bind_text(statement, 1, table, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_ROW,
                  let bytes = sqlite3_column_text(statement, 0) else {
                throw databaseError(database, context: "read service-event schema authority")
            }
            let tokens = try canonicalMigrationSQLTokens(String(cString: bytes))
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw databaseError(database, context: "finish service-event schema authority")
            }
            return tokens
        }
    }

    private func verifyCanonicalTableDefinitions(
        _ database: OpaquePointer,
        schemaVersion: Int32
    ) throws {
        guard try migrationSchemaTokens(table: "journal_metadata", database: database)
                == canonicalMigrationSQLTokens(
                    metadataTableDefinition(schemaVersion: schemaVersion)
                ),
              try migrationSchemaTokens(table: "service_event", database: database)
                == canonicalMigrationSQLTokens(serviceEventTableDefinition()) else {
            throw ServiceError.catalogCorrupt(
                "The service-event journal table definitions are not canonical."
            )
        }
    }

    private func verifySchemaObjectInventory(_ database: OpaquePointer) throws {
        let sequenceColumns = try migrationSchemaColumns(
            "sqlite_sequence",
            database: database
        )
        guard try stringSet(
            "SELECT name FROM sqlite_schema WHERE type = 'view'",
            database: database,
            context: "inspect service-event views"
        ).isEmpty,
        try stringSet(
            "SELECT name FROM sqlite_schema WHERE type = 'trigger'",
            database: database,
            context: "inspect service-event triggers"
        ).isEmpty,
        try stringSet(
            "SELECT name FROM sqlite_schema WHERE type = 'table' AND name LIKE 'sqlite_%'",
            database: database,
            context: "inspect service-event internal tables"
        ) == ["sqlite_sequence"],
        migrationSchemaColumns(
            sequenceColumns,
            matchOrder: ["name", "seq"],
            authority: [
                ("name", "", false, 0),
                ("seq", "", false, 0),
            ]
        ),
        try stringSet(
            "SELECT name FROM pragma_index_list('journal_metadata')",
            database: database,
            context: "inspect service-event metadata indexes"
        ).isEmpty,
        try stringSet(
            "SELECT name FROM pragma_index_list('service_event')",
            database: database,
            context: "inspect service-event indexes"
        ).isEmpty,
        try scalarInt32(
            "SELECT count(*) FROM pragma_foreign_key_list('journal_metadata')",
            database: database
        ) == 0,
        try scalarInt32(
            "SELECT count(*) FROM pragma_foreign_key_list('service_event')",
            database: database
        ) == 0,
        try scalarInt32(
            "SELECT count(*) FROM pragma_table_list WHERE schema = 'main' AND name = 'journal_metadata' AND type = 'table' AND wr = 0 AND strict = 0",
            database: database
        ) == 1,
        try scalarInt32(
            "SELECT count(*) FROM pragma_table_list WHERE schema = 'main' AND name = 'service_event' AND type = 'table' AND wr = 0 AND strict = 0",
            database: database
        ) == 1,
        try scalarInt32(
            """
            SELECT count(*) FROM sqlite_sequence
            WHERE typeof(name) <> 'text'
               OR name <> 'service_event'
               OR typeof(seq) <> 'integer'
               OR seq <= 0
            """,
            database: database
        ) == 0,
        try scalarInt32(
            "SELECT count(*) FROM sqlite_sequence WHERE name = 'service_event'",
            database: database
        ) <= 1,
        try scalarInt32(
            """
            SELECT CASE
                WHEN (SELECT count(*) FROM service_event) = 0 THEN 0
                WHEN (SELECT count(*) FROM sqlite_sequence WHERE name = 'service_event') = 1
                 AND (SELECT seq FROM sqlite_sequence WHERE name = 'service_event')
                     >= (SELECT max(sequence) FROM service_event) THEN 0
                ELSE 1
            END
            """,
            database: database
        ) == 0 else {
            throw ServiceError.catalogCorrupt(
                "The service-event schema-object inventory is not authoritative."
            )
        }
    }

    private func verifyOperationalConstraints(
        _ database: OpaquePointer,
        schemaVersion: Int32,
        performWriteProbes: Bool
    ) throws {
        guard try scalarInt32(
            "SELECT count(*) FROM journal_metadata WHERE singleton = 1 AND schema_version = \(schemaVersion)",
            database: database
        ) == 1,
        try scalarInt32(
            """
            SELECT count(*) FROM service_event
            WHERE sequence <= 0 OR length(payload) NOT BETWEEN 1 AND \(PXECore.ServiceEvent.maximumEncodedPayloadBytes)
            """,
            database: database
        ) == 0 else {
            throw ServiceError.catalogCorrupt(
                "The service-event journal contains rows outside its operational constraints."
            )
        }

        if schemaVersion == 2 {
            _ = try readAdvisoryAuditDiscontinuity(database)
        }

        guard performWriteProbes else { return }

        try withRollbackOnlySchemaProbe(database) {
            try execute("DELETE FROM journal_metadata", database: database)
            let journalID = UUID().uuidString
            try executeExpectingConstraint(
                """
                INSERT INTO journal_metadata(
                    singleton, schema_version, journal_id, created_at, updated_at
                ) VALUES(2, \(schemaVersion), '\(journalID)', 0, 0)
                """,
                database: database,
                context: "journal singleton check"
            )
            try executeExpectingConstraint(
                """
                INSERT INTO journal_metadata(
                    singleton, schema_version, journal_id, created_at, updated_at
                ) VALUES(1, \(schemaVersion == 1 ? 2 : 1), '\(journalID)', 0, 0)
                """,
                database: database,
                context: "journal schema-version check"
            )
            if schemaVersion == 2 {
                try executeExpectingConstraint(
                    """
                    INSERT INTO journal_metadata(
                        singleton,
                        schema_version,
                        journal_id,
                        created_at,
                        updated_at,
                        advisory_audit_discontinuity_kind,
                        advisory_audit_discontinuity_observed_at
                    ) VALUES(
                        1,
                        2,
                        '\(journalID)',
                        0,
                        0,
                        'queue_capacity_exceeded',
                        NULL
                    )
                    """,
                    database: database,
                    context: "advisory-audit discontinuity pair check"
                )
                try executeExpectingConstraint(
                    """
                    INSERT INTO journal_metadata(
                        singleton,
                        schema_version,
                        journal_id,
                        created_at,
                        updated_at,
                        advisory_audit_discontinuity_kind,
                        advisory_audit_discontinuity_observed_at
                    ) VALUES(1, 2, '\(journalID)', 0, 0, 'unsupported', 1.0)
                    """,
                    database: database,
                    context: "advisory-audit discontinuity cause check"
                )
                try executeExpectingConstraint(
                    """
                    INSERT INTO journal_metadata(
                        singleton,
                        schema_version,
                        journal_id,
                        created_at,
                        updated_at,
                        advisory_audit_discontinuity_kind,
                        advisory_audit_discontinuity_observed_at
                    ) VALUES(
                        1,
                        2,
                        '\(journalID)',
                        0,
                        0,
                        'terminal_append_unconfirmed',
                        -1.0
                    )
                    """,
                    database: database,
                    context: "advisory-audit discontinuity timestamp check"
                )
            }
            try executeExpectingConstraint(
                "INSERT INTO service_event(sequence, timestamp, payload) VALUES(0, 0, x'00')",
                database: database,
                context: "service-event positive sequence check"
            )
            try executeExpectingConstraint(
                "INSERT INTO service_event(timestamp, payload) VALUES(0, x'')",
                database: database,
                context: "service-event nonempty payload check"
            )
            try executeExpectingConstraint(
                "INSERT INTO service_event(timestamp, payload) VALUES(0, zeroblob(\(PXECore.ServiceEvent.maximumEncodedPayloadBytes + 1)))",
                database: database,
                context: "service-event payload bound"
            )

            try execute(
                "INSERT INTO service_event(timestamp, payload) VALUES(0, x'00')",
                database: database
            )
            let firstSequence = sqlite3_last_insert_rowid(database)
            try execute(
                "DELETE FROM service_event WHERE sequence = \(firstSequence)",
                database: database
            )
            try execute(
                "INSERT INTO service_event(timestamp, payload) VALUES(0, x'00')",
                database: database
            )
            let secondSequence = sqlite3_last_insert_rowid(database)
            guard firstSequence > 0, secondSequence > firstSequence else {
                throw ServiceError.catalogCorrupt(
                    "The service-event sequence reuses deleted identifiers."
                )
            }
            try executeExpectingConstraint(
                "INSERT INTO service_event(sequence, timestamp, payload) VALUES(\(secondSequence), 0, x'00')",
                database: database,
                context: "service-event sequence uniqueness"
            )
        }
    }

    private func withRollbackOnlySchemaProbe(
        _ database: OpaquePointer,
        _ body: () throws -> Void
    ) throws {
        let savepoint = "service_event_schema_authority_probe"
        try execute("SAVEPOINT \(savepoint)", database: database)
        do {
            try body()
            try execute("ROLLBACK TO \(savepoint)", database: database)
            try execute("RELEASE \(savepoint)", database: database)
        } catch {
            try? execute("ROLLBACK TO \(savepoint)", database: database)
            try? execute("RELEASE \(savepoint)", database: database)
            throw error
        }
    }

    private func executeExpectingConstraint(
        _ sql: String,
        database: OpaquePointer,
        context: String
    ) throws {
        var message: UnsafeMutablePointer<CChar>?
        let status = sqlite3_exec(database, sql, nil, nil, &message)
        defer { if let message { sqlite3_free(message) } }
        guard status != SQLITE_OK else {
            throw ServiceError.catalogCorrupt(
                "The service-event journal did not enforce its \(context)."
            )
        }
        guard status & 0xff == SQLITE_CONSTRAINT else {
            throw databaseError(database, context: "probe \(context)")
        }
    }

    private func canonicalMigrationSQLTokens(_ sql: String) throws -> [String] {
        let bytes = Array(sql.utf8)
        var index = 0
        var tokens: [String] = []
        func isIdentifierStart(_ byte: UInt8) -> Bool {
            byte == 95
                || (byte >= 65 && byte <= 90)
                || (byte >= 97 && byte <= 122)
        }
        func isIdentifierContinuation(_ byte: UInt8) -> Bool {
            isIdentifierStart(byte) || (byte >= 48 && byte <= 57)
        }
        while index < bytes.count {
            let byte = bytes[index]
            if byte == 32 || byte == 9 || byte == 10 || byte == 13 {
                index += 1
                continue
            }
            if byte == 45, index + 1 < bytes.count, bytes[index + 1] == 45 {
                index += 2
                while index < bytes.count, bytes[index] != 10 { index += 1 }
                continue
            }
            if byte == 47, index + 1 < bytes.count, bytes[index + 1] == 42 {
                index += 2
                var terminated = false
                while index + 1 < bytes.count {
                    if bytes[index] == 42, bytes[index + 1] == 47 {
                        index += 2
                        terminated = true
                        break
                    }
                    index += 1
                }
                guard terminated else {
                    throw ServiceError.catalogCorrupt(
                        "The service-event schema contains an unterminated comment."
                    )
                }
                continue
            }
            if byte == 39 {
                index += 1
                var value: [UInt8] = []
                var terminated = false
                while index < bytes.count {
                    if bytes[index] == 39 {
                        if index + 1 < bytes.count, bytes[index + 1] == 39 {
                            value.append(39)
                            index += 2
                            continue
                        }
                        index += 1
                        terminated = true
                        break
                    }
                    value.append(bytes[index])
                    index += 1
                }
                guard terminated else {
                    throw ServiceError.catalogCorrupt(
                        "The service-event schema contains an unterminated string."
                    )
                }
                tokens.append("string:" + String(decoding: value, as: UTF8.self))
                continue
            }
            if isIdentifierStart(byte) {
                let start = index
                index += 1
                while index < bytes.count, isIdentifierContinuation(bytes[index]) {
                    index += 1
                }
                tokens.append(
                    String(decoding: bytes[start..<index], as: UTF8.self).lowercased()
                )
                continue
            }
            if byte >= 48, byte <= 57 {
                let start = index
                index += 1
                while index < bytes.count, bytes[index] >= 48, bytes[index] <= 57 {
                    index += 1
                }
                tokens.append(String(decoding: bytes[start..<index], as: UTF8.self))
                continue
            }
            if index + 1 < bytes.count {
                let pair = String(decoding: bytes[index...index + 1], as: UTF8.self)
                if ["<=", ">=", "!=", "<>", "=="].contains(pair) {
                    tokens.append(pair)
                    index += 2
                    continue
                }
            }
            guard [40, 41, 44, 46, 61, 60, 62, 43, 45, 42, 47].contains(byte) else {
                throw ServiceError.catalogCorrupt(
                    "The service-event schema contains unsupported SQL syntax."
                )
            }
            tokens.append(String(decoding: [byte], as: UTF8.self))
            index += 1
        }
        return tokens
    }

    private func stringSet(
        _ sql: String,
        database: OpaquePointer,
        context: String
    ) throws -> Set<String> {
        var result: Set<String> = []
        try withStatement(sql, database: database, context: context) { statement in
            while true {
                switch sqlite3_step(statement) {
                case SQLITE_ROW:
                    guard let bytes = sqlite3_column_text(statement, 0) else {
                        throw ServiceError.catalogCorrupt(
                            "The service-event journal contains an unnamed schema object."
                        )
                    }
                    result.insert(String(cString: bytes))
                case SQLITE_DONE:
                    return
                default:
                    throw databaseError(database, context: context)
                }
            }
        }
        return result
    }

    private func validateDatabaseDirectoryMetadata(_ metadata: stat) throws {
        guard metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == geteuid(),
              metadata.st_mode & mode_t(0o7777) == mode_t(0o700) else {
            throw ServiceError.catalogCorrupt(
                "The service-event journal directory is not private and owner-controlled."
            )
        }
    }

    private func validateDatabaseFileMetadata(_ metadata: stat) throws {
        guard metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == geteuid(),
              metadata.st_nlink == 1,
              metadata.st_mode & mode_t(0o7777) == mode_t(0o600),
              metadata.st_size >= 0,
              metadata.st_size <= Self.maximumDatabaseBytes else {
            throw ServiceError.catalogCorrupt(
                "The service-event journal file is unsafe or exceeds its size bound."
            )
        }
    }

    private func validateDatabaseAuthorityIdentity(
        _ expected: DatabaseAuthorityIdentity
    ) throws {
        let directory = databaseURL.deletingLastPathComponent()
        var directoryMetadata = stat()
        var fileMetadata = stat()
        guard lstat(directory.path, &directoryMetadata) == 0,
              lstat(databaseURL.path, &fileMetadata) == 0 else {
            throw ServiceError.catalogCorrupt(
                "The service-event journal authority changed while it was opened."
            )
        }
        try validateDatabaseDirectoryMetadata(directoryMetadata)
        try validateDatabaseFileMetadata(fileMetadata)
        guard DatabaseFileIdentity(directoryMetadata) == expected.directory,
              DatabaseFileIdentity(fileMetadata) == expected.file else {
            throw ServiceError.catalogCorrupt(
                "The service-event journal authority changed while it was opened."
            )
        }
    }

    private func prepareDatabaseFile() throws -> DatabaseAuthorityIdentity {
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
        guard lstat(directory.path, &directoryMetadata) == 0 else {
            throw ServiceError.catalogCorrupt(
                "The service-event journal directory could not be reinspected."
            )
        }
        try validateDatabaseDirectoryMetadata(directoryMetadata)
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
        try validateDatabaseFileMetadata(metadata)
        return DatabaseAuthorityIdentity(
            directory: DatabaseFileIdentity(directoryMetadata),
            file: DatabaseFileIdentity(metadata)
        )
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
