import sys

def insert_after(file_path, marker, insertion):
    with open(file_path, 'r') as f:
        content = f.read()
    
    idx = content.find(marker)
    if idx == -1:
        print(f"Marker not found: {marker}")
        return False
        
    idx += len(marker)
    
    new_content = content[:idx] + "\n" + insertion + content[idx:]
    
    with open(file_path, 'w') as f:
        f.write(new_content)
    return True

insertion = """
    // MARK: - Telemetry & Events (Phase 3)

    public func insertAuditEvent(_ event: PXECore.AuditEvent) throws {
        try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(
                database,
                \"\"\"
                INSERT INTO audit_events (
                    id, sequence, timestamp, action, identity, outcome, resource_id, context
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                \"\"\",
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

    public func insertClientSession(_ session: PXECore.ClientSession) throws {
        try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(
                database,
                \"\"\"
                INSERT INTO client_sessions (
                    id, mac_address, ip_address, architecture, first_seen, last_seen, state
                ) VALUES (?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    ip_address = excluded.ip_address,
                    architecture = excluded.architecture,
                    last_seen = excluded.last_seen,
                    state = excluded.state
                \"\"\",
                -1, &statement, nil
            ) == SQLITE_OK, let statement else {
                throw currentSQLiteError(database, context: "prepare client session insert", operation: .write)
            }
            defer { sqlite3_finalize(statement) }

            let macStr = session.client.macAddress.data.map { String(format: "%02x", $0) }.joined(separator: ":")
            guard sqlite3_bind_text(statement, 1, session.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 2, macStr, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_double(statement, 5, session.startedAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_double(statement, 6, (session.endedAt ?? session.startedAt).timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_text(statement, 7, session.stage.rawValue, -1, sqliteTransient) == SQLITE_OK else {
                throw currentSQLiteError(database, context: "bind client session basic values", operation: .write)
            }

            if let ip = session.client.ipAddress {
                guard sqlite3_bind_text(statement, 3, ip.string, -1, sqliteTransient) == SQLITE_OK else {
                    throw currentSQLiteError(database, context: "bind client session ip", operation: .write)
                }
            } else {
                sqlite3_bind_null(statement, 3)
            }

            if let arch = session.client.architecture {
                guard sqlite3_bind_text(statement, 4, arch.rawValue, -1, sqliteTransient) == SQLITE_OK else {
                    throw currentSQLiteError(database, context: "bind client session arch", operation: .write)
                }
            } else {
                sqlite3_bind_null(statement, 4)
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
                \"\"\"
                INSERT INTO session_events (
                    id, session_id, timestamp, kind, message
                ) VALUES (?, ?, ?, ?, ?)
                \"\"\",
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

    public func insertTransferSample(_ sample: PXECore.TransferSample) throws {
        try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(
                database,
                \"\"\"
                INSERT INTO transfer_samples (
                    id, session_id, timestamp, bytes_transferred, role
                ) VALUES (?, ?, ?, ?, ?)
                \"\"\",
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
"""

success = insert_after("Sources/PXEServiceKit/CatalogStore.swift", "    // MARK: - Internal Database Helpers", insertion)
if not success:
    sys.exit(1)
