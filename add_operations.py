import sys

content = open("Sources/PXEServiceKit/CatalogStore.swift", "r").read()

code_to_insert = """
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

            let sql = \"\"\"
                INSERT INTO operations(
                    id, image_id, kind, stage, requested_at, updated_at, reserved_capacity_bytes, payload
                ) VALUES(?, ?, ?, ?, ?, ?, ?, ?)
                \"\"\"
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
"""

# Insert before MARK: - Library sources
target = "    // MARK: - Library sources"
if target in content:
    content = content.replace(target, code_to_insert + "\n" + target)
    open("Sources/PXEServiceKit/CatalogStore.swift", "w").write(content)
    print("Success")
else:
    print("Could not find target")
