import Foundation
import PXECore
import SQLite3
import Testing
@testable import PXEServiceKit

@Suite("Catalog schema rejection releases SQLite readers", .timeLimit(.minutes(1)))
struct CatalogSchemaStatementLifetimeTests {
    @Test("malformed persisted SQL releases its read lock before an exclusive repair")
    func malformedSQLDoesNotRetainStatementOrConnection() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("IPXease-schema-statement-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("catalog.sqlite3")
        let expected = ImageCatalog(revision: 7)
        try await CatalogStore(catalogURL: url).save(expected)

        try withStatementLifetimeDatabase(url) { database in
            // Preserve the complete old projection. Version24 is verified before
            // the production WAL PRAGMA, so a leaked schema cursor would retain
            // a rollback-journal SHARED lock and block the next exclusive writer.
            try statementLifetimeSQL(database, """
                DROP TABLE local_recipe_trust_approval;
                DROP TABLE local_recipe_trust_state;
                DROP TABLE library_source_scan_item;
                DROP TABLE library_source_scan_generation;
                DROP TABLE library_source_reconciler;
                PRAGMA user_version = 24;
                PRAGMA journal_mode = DELETE;
                """)
            try requireStatementLifetimeDeleteJournal(database)
        }
        try await editStatementLifetimeFixtureSchema(url, sql: """
            UPDATE sqlite_schema SET sql = sql || ' /*x'
              WHERE type = 'table' AND name = 'boot_profile';
            """)

        // SQLite accepts this trailing comment to end-of-input; the body byte
        // is required because bare /* is an illegal token in Apple SQLite.
        // The stricter catalog tokenizer rejects it with the schema SELECT live.
        let error = await #expect(throws: ServiceError.self) {
            _ = try await CatalogStore(catalogURL: url).load()
        }
        #expect(error == .catalogCorrupt("SQLite catalog schema v24 contains an unterminated comment."))

        try withStatementLifetimeDatabase(url) { database in
            // Recheck after rejection too: this test must not accidentally
            // exercise WAL, where an orphaned reader permits another writer.
            try requireStatementLifetimeDeleteJournal(database)
            let timeoutStatus = sqlite3_busy_timeout(database, 100)
            try #require(timeoutStatus == SQLITE_OK)
            let lockStatus = sqlite3_exec(database, "BEGIN EXCLUSIVE", nil, nil, nil)
            try #require(lockStatus == SQLITE_OK,
                "A rejected catalog must release its schema statement and connection; an orphaned reader blocks this exclusive writer.")
            var committed = false
            defer { if !committed { sqlite3_exec(database, "ROLLBACK", nil, nil, nil) } }
            try statementLifetimeSQL(database, "PRAGMA user_version = 24; COMMIT;")
            committed = true
        }
        try await editStatementLifetimeFixtureSchema(url, sql: """
            UPDATE sqlite_schema SET sql = substr(sql, 1, length(sql) - 4)
              WHERE type = 'table' AND name = 'boot_profile' AND substr(sql, -4) = ' /*x';
            """)
        #expect(try await CatalogStore(catalogURL: url).load() == expected)
    }
}

private func withStatementLifetimeDatabase<T>(_ url: URL, _ body: (OpaquePointer) throws -> T) throws -> T {
    var pointer: OpaquePointer?
    let status = sqlite3_open_v2(url.path, &pointer, SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil)
    guard status == SQLITE_OK, let database = pointer else {
        if let pointer { sqlite3_close(pointer) }
        throw ServiceError.catalogCorrupt("Could not open the owned statement-lifetime fixture.")
    }
    defer { sqlite3_close(database) }
    return try body(database)
}

private func statementLifetimeSQL(_ database: OpaquePointer, _ sql: String) throws {
    guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else {
        throw ServiceError.catalogCorrupt("Statement-lifetime fixture SQL failed: \(String(cString: sqlite3_errmsg(database)))")
    }
}

private func requireStatementLifetimeDeleteJournal(_ database: OpaquePointer) throws {
    var pointer: OpaquePointer?
    let status = sqlite3_prepare_v2(database, "PRAGMA journal_mode", -1, &pointer, nil)
    guard status == SQLITE_OK, let statement = pointer else {
        if let pointer { sqlite3_finalize(pointer) }
        throw ServiceError.catalogCorrupt("Could not inspect the fixture's journal mode.")
    }
    defer { sqlite3_finalize(statement) }
    let firstStep = sqlite3_step(statement)
    try #require(firstStep == SQLITE_ROW)
    let text = try #require(sqlite3_column_text(statement, 0))
    let journalMode = String(cString: text).lowercased()
    try #require(journalMode == "delete", "The lock-lifetime regression requires rollback-journal mode.")
    let finalStep = sqlite3_step(statement)
    try #require(finalStep == SQLITE_DONE)
}

/// Apple SQLite enables defensive mode, so creating this intentionally
/// malformed schema requires an explicit fixture-only connection setting.
/// The shipped shell supplies the real variadic sqlite3_db_config bridge;
/// neither CatalogStore nor the connection testing exclusive admission changes
/// its defensive setting. The existing runner bounds and physically reaps the
/// exact child, and no shell expansion or operator catalog path is involved.
private func editStatementLifetimeFixtureSchema(_ url: URL, sql: String) async throws {
    let fixtureRoot = url.deletingLastPathComponent()
    let prefix = "IPXease-schema-statement-"
    let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
    guard url.lastPathComponent == "catalog.sqlite3",
          fixtureRoot.lastPathComponent.hasPrefix(prefix),
          UUID(uuidString: String(fixtureRoot.lastPathComponent.dropFirst(prefix.count))) != nil,
          fixtureRoot.deletingLastPathComponent().standardizedFileURL == FileManager.default.temporaryDirectory.standardizedFileURL,
          values.isRegularFile == true, values.isSymbolicLink != true else {
        throw ServiceError.invalidConfiguration("Schema edits are confined to the owned statement-lifetime fixture.")
    }
    let runner = FoundationCommandRunner(maximumCapturedBytes: 16_384)
    let executable = URL(fileURLWithPath: "/usr/bin/sqlite3")
    let help = try await runner.run(executable: executable, arguments: ["-help"], timeout: .seconds(3))
    var arguments = ["-batch", "-bail", "-init", "/dev/null"]
    // Recent SQLite shells protect dangerous fixture commands behind this
    // flag; older supported shells expose dbconfig without it.
    if (help.outputString + help.errorString).contains("-unsafe-testing") {
        arguments.append("-unsafe-testing")
    }
    arguments += ["-cmd", ".dbconfig defensive off", "-cmd", ".timeout 100", url.path, """
        BEGIN EXCLUSIVE;
        PRAGMA writable_schema = ON;
        \(sql)
        PRAGMA writable_schema = OFF;
        COMMIT;
        """]
    let result = try await runner.run(executable: executable, arguments: arguments, timeout: .seconds(3))
    try #require(result.status == 0, "Owned malformed-schema fixture preparation failed: \(result.errorString)")
    let disabled = result.outputString.split(whereSeparator: \.isNewline).contains { line in
        line.split(whereSeparator: \.isWhitespace).map(String.init) == ["defensive", "off"]
    }
    try #require(disabled, "The fixture child must explicitly confirm its connection's defensive flag is off.")
}
