import Darwin
import Foundation
import PXECore
import SQLite3
import Testing
@testable import PXEServiceKit

@Suite("Durable bounded service-event journal")
struct ServiceEventJournalTests {
    @Test("replay is monotonic across restart and reports retention gaps")
    func monotonicReplayAndRetentionGap() async throws {
        let root = try eventJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let databaseURL = root.appendingPathComponent("State/service-events.sqlite3")
        let journal = ServiceEventJournal(databaseURL: databaseURL, retentionLimit: 3)

        let first = try await journal.append(
            .stateChanged(.starting),
            timestamp: Date(timeIntervalSince1970: 1_900_000_000)
        )
        let firstRequest = ServiceEventListingRequest(limit: 1)
        let firstPage = try await journal.page(firstRequest)
        try firstPage.validate(for: firstRequest)
        #expect(first.sequence == 1)
        #expect(firstPage.events == [first])
        #expect(firstPage.discontinuity == .none)

        for index in 2...5 {
            _ = try await journal.append(
                .log(level: .information, message: "Event \(index)"),
                timestamp: Date(timeIntervalSince1970: 1_900_000_000 + Double(index))
            )
        }

        let gapRequest = ServiceEventListingRequest(cursor: firstPage.cursor, limit: 2)
        let gapPage = try await journal.page(gapRequest)
        try gapPage.validate(for: gapRequest)
        #expect(gapPage.discontinuity == .retentionGap)
        #expect(gapPage.oldestAvailableSequence == 3)
        #expect(gapPage.latestSequence == 5)
        #expect(gapPage.events.map(\.sequence) == [3, 4])
        #expect(gapPage.hasMore)

        let finalRequest = ServiceEventListingRequest(cursor: gapPage.cursor, limit: 2)
        let finalPage = try await journal.page(finalRequest)
        try finalPage.validate(for: finalRequest)
        #expect(finalPage.discontinuity == .none)
        #expect(finalPage.events.map(\.sequence) == [5])
        #expect(!finalPage.hasMore)

        let reopened = ServiceEventJournal(databaseURL: databaseURL, retentionLimit: 3)
        let sixth = try await reopened.append(
            .stateChanged(.running),
            timestamp: Date(timeIntervalSince1970: 1_900_000_006)
        )
        #expect(sixth.sequence == 6)
        #expect(try await reopened.page(.init()).events.map(\.sequence) == [4, 5, 6])
    }

    @Test("a cursor from another journal produces an explicit reset")
    func journalReplacementIsExplicit() async throws {
        let root = try eventJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let first = ServiceEventJournal(databaseURL: root.appendingPathComponent("First/events.sqlite3"))
        _ = try await first.append(.stateChanged(.starting))
        let oldCursor = try await first.page(.init()).cursor

        let replacement = ServiceEventJournal(databaseURL: root.appendingPathComponent("Second/events.sqlite3"))
        let event = try await replacement.append(.stateChanged(.running))
        let request = ServiceEventListingRequest(cursor: oldCursor)
        let page = try await replacement.page(request)

        try page.validate(for: request)
        #expect(page.discontinuity == .journalReset)
        #expect(page.events == [event])
        #expect(page.journalID != oldCursor.journalID)
    }

    @Test("oversized payloads and unsupported journal schemas fail closed")
    func invalidPayloadAndFutureSchemaFailClosed() async throws {
        let root = try eventJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let journal = ServiceEventJournal(databaseURL: root.appendingPathComponent("Valid/events.sqlite3"))
        await #expect(throws: ServiceEventContractError.self) {
            _ = try await journal.append(.log(level: .information, message: String(repeating: "x", count: 4_097)))
        }

        let futureDirectory = root.appendingPathComponent("Future", isDirectory: true)
        try FileManager.default.createDirectory(at: futureDirectory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: futureDirectory.path)
        let futureURL = futureDirectory.appendingPathComponent("events.sqlite3")
        var database: OpaquePointer?
        #expect(sqlite3_open(futureURL.path, &database) == SQLITE_OK)
        guard let database else {
            Issue.record("Expected a future-schema SQLite fixture")
            return
        }
        #expect(sqlite3_exec(database, "PRAGMA user_version = 3", nil, nil, nil) == SQLITE_OK)
        sqlite3_close_v2(database)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: futureURL.path)

        let futureDirectoryIdentity = try eventJournalFilesystemIdentity(at: futureDirectory)
        let futureFileIdentity = try eventJournalFilesystemIdentity(at: futureURL)
        let future = ServiceEventJournal(databaseURL: futureURL)
        await #expect(throws: ServiceError.self) {
            _ = try await future.advisoryAuditDiscontinuityIfPresent()
        }
        #expect(try eventJournalFilesystemIdentity(at: futureDirectory) == futureDirectoryIdentity)
        #expect(try eventJournalFilesystemIdentity(at: futureURL) == futureFileIdentity)
        await #expect(throws: ServiceError.self) {
            _ = try await future.page(.init())
        }
    }

    @Test("schema v1 migrates without losing history and retains a typed advisory gap")
    func legacyMigrationAndAdvisoryDiscontinuityRoundTrip() async throws {
        let root = try eventJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let databaseURL = root.appendingPathComponent("State/service-events.sqlite3")
        let originalPayload = ServiceEventPayload.stateChanged(.starting)
        let originalTimestamp = Date(timeIntervalSince1970: 1_910_000_000)
        let originalJournalID = UUID()
        try createLegacyServiceEventJournalV1(
            at: databaseURL,
            journalID: originalJournalID,
            payload: originalPayload,
            timestamp: originalTimestamp
        )

        let legacyDirectoryIdentity = try eventJournalFilesystemIdentity(
            at: databaseURL.deletingLastPathComponent()
        )
        let legacyFileIdentity = try eventJournalFilesystemIdentity(at: databaseURL)
        let readOnlyLegacy = ServiceEventJournal(databaseURL: databaseURL)
        #expect(try await readOnlyLegacy.advisoryAuditDiscontinuityIfPresent() == nil)
        #expect(try eventJournalScalarInt32("PRAGMA user_version", at: databaseURL) == 1)
        #expect(
            try eventJournalFilesystemIdentity(at: databaseURL.deletingLastPathComponent())
                == legacyDirectoryIdentity
        )
        #expect(try eventJournalFilesystemIdentity(at: databaseURL) == legacyFileIdentity)

        let journal = ServiceEventJournal(databaseURL: databaseURL, retentionLimit: 2)
        let migratedPage = try await journal.page(.init())
        #expect(migratedPage.journalID == originalJournalID)
        #expect(migratedPage.events.count == 1)
        #expect(migratedPage.events.first?.sequence == 1)
        #expect(migratedPage.events.first?.payload == originalPayload)
        #expect(migratedPage.events.first?.timestamp == originalTimestamp)
        #expect(try await journal.advisoryAuditDiscontinuity() == nil)
        #expect(try eventJournalScalarInt32("PRAGMA user_version", at: databaseURL) == 2)
        #expect(try eventJournalScalarInt32(
            "SELECT schema_version FROM journal_metadata WHERE singleton = 1",
            at: databaseURL
        ) == 2)

        let observedAt = Date(timeIntervalSince1970: 1_910_000_100)
        let marker = try await journal.markAdvisoryAuditDiscontinuity(
            cause: .queueCapacityExceeded,
            observedAt: observedAt
        )
        #expect(marker == .init(cause: .queueCapacityExceeded, observedAt: observedAt))
        let unchanged = try await journal.markAdvisoryAuditDiscontinuity(
            cause: .terminalAppendUnconfirmed,
            observedAt: observedAt.addingTimeInterval(1)
        )
        #expect(unchanged == marker)

        _ = try await journal.append(
            .stateChanged(.running),
            timestamp: observedAt.addingTimeInterval(2)
        )
        _ = try await journal.append(
            .stateChanged(.stopping),
            timestamp: observedAt.addingTimeInterval(3)
        )
        let reopened = ServiceEventJournal(databaseURL: databaseURL, retentionLimit: 2)
        #expect(try await reopened.advisoryAuditDiscontinuity() == marker)
        let retained = try await reopened.page(.init())
        #expect(retained.journalID == originalJournalID)
        #expect(retained.events.map(\.sequence) == [2, 3])
        #expect(retained.oldestAvailableSequence == 2)
    }

    @Test("a corrupt typed advisory marker fails closed")
    func corruptAdvisoryDiscontinuityFailsClosed() async throws {
        let root = try eventJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let databaseURL = root.appendingPathComponent("State/service-events.sqlite3")
        let journal = ServiceEventJournal(databaseURL: databaseURL)
        _ = try await journal.page(.init())

        var database: OpaquePointer?
        #expect(sqlite3_open(databaseURL.path, &database) == SQLITE_OK)
        guard let database else {
            Issue.record("Expected a service-event corruption fixture")
            return
        }
        #expect(sqlite3_exec(
            database,
            "PRAGMA ignore_check_constraints = ON",
            nil,
            nil,
            nil
        ) == SQLITE_OK)
        #expect(sqlite3_exec(
            database,
            """
            UPDATE journal_metadata
            SET advisory_audit_discontinuity_kind = 'unsupported_kind',
                advisory_audit_discontinuity_observed_at = 1910000200.0
            WHERE singleton = 1
            """,
            nil,
            nil,
            nil
        ) == SQLITE_OK)
        sqlite3_close_v2(database)

        let corruptDirectoryIdentity = try eventJournalFilesystemIdentity(
            at: databaseURL.deletingLastPathComponent()
        )
        let corruptFileIdentity = try eventJournalFilesystemIdentity(at: databaseURL)
        let readOnlyReopened = ServiceEventJournal(databaseURL: databaseURL)
        await #expect(throws: ServiceError.self) {
            _ = try await readOnlyReopened.advisoryAuditDiscontinuityIfPresent()
        }
        #expect(
            try eventJournalFilesystemIdentity(at: databaseURL.deletingLastPathComponent())
                == corruptDirectoryIdentity
        )
        #expect(try eventJournalFilesystemIdentity(at: databaseURL) == corruptFileIdentity)
        let reopened = ServiceEventJournal(databaseURL: databaseURL)
        await #expect(throws: ServiceError.self) {
            _ = try await reopened.advisoryAuditDiscontinuity()
        }
    }

    @Test("read-only marker hydration preserves an absent root until a real mutation")
    func readOnlyMarkerHydrationDoesNotCreateStorage() async throws {
        let parent = try eventJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let base = parent.appendingPathComponent("not-created", isDirectory: true)
        let databaseURL = base.appendingPathComponent("State/service-events.sqlite3")
        let journal = ServiceEventJournal(databaseURL: databaseURL)

        #expect(try await journal.advisoryAuditDiscontinuityIfPresent() == nil)
        #expect(!FileManager.default.fileExists(atPath: base.path))

        let observedAt = Date(timeIntervalSince1970: 1_910_000_300)
        let persisted = try await journal.markAdvisoryAuditDiscontinuity(
            cause: .queueCapacityExceeded,
            observedAt: observedAt
        )
        #expect(persisted.observedAt == observedAt)
        #expect(FileManager.default.fileExists(atPath: databaseURL.path))

        let v2DirectoryIdentity = try eventJournalFilesystemIdentity(
            at: databaseURL.deletingLastPathComponent()
        )
        let v2FileIdentity = try eventJournalFilesystemIdentity(at: databaseURL)
        let reopened = ServiceEventJournal(databaseURL: databaseURL)
        #expect(try await reopened.advisoryAuditDiscontinuityIfPresent() == persisted)
        #expect(
            try eventJournalFilesystemIdentity(at: databaseURL.deletingLastPathComponent())
                == v2DirectoryIdentity
        )
        #expect(try eventJournalFilesystemIdentity(at: databaseURL) == v2FileIdentity)
    }

    @Test("read-only marker hydration never chmods an unreadable journal")
    func readOnlyMarkerHydrationRejectsUnreadableAuthorityWithoutMutation() async throws {
        let root = try eventJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let databaseURL = root.appendingPathComponent("State/service-events.sqlite3")
        let journal = ServiceEventJournal(databaseURL: databaseURL)
        _ = try await journal.page(.init())
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o000],
            ofItemAtPath: databaseURL.path
        )
        let directoryIdentity = try eventJournalFilesystemIdentity(
            at: databaseURL.deletingLastPathComponent()
        )
        let fileIdentity = try eventJournalFilesystemIdentity(at: databaseURL)

        let readOnly = ServiceEventJournal(databaseURL: databaseURL)
        await #expect(throws: ServiceError.self) {
            _ = try await readOnly.advisoryAuditDiscontinuityIfPresent()
        }
        #expect(
            try eventJournalFilesystemIdentity(at: databaseURL.deletingLastPathComponent())
                == directoryIdentity
        )
        #expect(try eventJournalFilesystemIdentity(at: databaseURL) == fileIdentity)
    }

    @Test("a validated actor rejects a later malformed journal inode")
    func validatedActorRejectsDatabaseReplacement() async throws {
        let root = try eventJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let databaseURL = root.appendingPathComponent("State/service-events.sqlite3")
        let replacementURL = root.appendingPathComponent("State/replacement.sqlite3")
        let retainedURL = root.appendingPathComponent("State/retained.sqlite3")
        let journal = ServiceEventJournal(databaseURL: databaseURL)
        _ = try await journal.page(.init())

        try createConstraintFreeServiceEventLookalike(at: replacementURL)
        try FileManager.default.moveItem(at: databaseURL, to: retainedURL)
        try FileManager.default.moveItem(at: replacementURL, to: databaseURL)

        await #expect(throws: ServiceError.self) {
            _ = try await journal.page(.init())
        }
    }

    @Test("a symlinked journal directory is rejected without changing its target")
    func symlinkedDirectoryFailsClosed() async throws {
        let root = try eventJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let target = root.appendingPathComponent("External", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("State"),
            withDestinationURL: target
        )

        let journal = ServiceEventJournal(
            databaseURL: root.appendingPathComponent("State/service-events.sqlite3")
        )
        await #expect(throws: ServiceError.self) {
            _ = try await journal.page(.init())
        }
        let attributes = try FileManager.default.attributesOfItem(atPath: target.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o755)
    }
}

private func eventJournalTemporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("pxe-service-event-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private struct EventJournalFilesystemIdentity: Equatable {
    let device: Int64
    let inode: UInt64
    let fileType: UInt32
    let userIdentifier: UInt32
    let groupIdentifier: UInt32
    let permissions: UInt32
    let linkCount: UInt64
    let byteCount: Int64
    let modifiedSeconds: Int64
    let modifiedNanoseconds: Int64
    let changedSeconds: Int64
    let changedNanoseconds: Int64

    init(_ metadata: stat) {
        device = Int64(metadata.st_dev)
        inode = UInt64(metadata.st_ino)
        fileType = UInt32(metadata.st_mode & S_IFMT)
        userIdentifier = UInt32(metadata.st_uid)
        groupIdentifier = UInt32(metadata.st_gid)
        permissions = UInt32(metadata.st_mode & mode_t(0o7777))
        linkCount = UInt64(metadata.st_nlink)
        byteCount = Int64(metadata.st_size)
        #if os(Linux)
        let modified = metadata.st_mtim
        let changed = metadata.st_ctim
        #else
        let modified = metadata.st_mtimespec
        let changed = metadata.st_ctimespec
        #endif
        modifiedSeconds = Int64(modified.tv_sec)
        modifiedNanoseconds = Int64(modified.tv_nsec)
        changedSeconds = Int64(changed.tv_sec)
        changedNanoseconds = Int64(changed.tv_nsec)
    }
}

private func eventJournalFilesystemIdentity(
    at url: URL
) throws -> EventJournalFilesystemIdentity {
    var metadata = stat()
    guard lstat(url.path, &metadata) == 0 else {
        throw ServiceError.catalogCorrupt(
            "Could not inspect the service-event filesystem identity."
        )
    }
    return EventJournalFilesystemIdentity(metadata)
}

private func createLegacyServiceEventJournalV1(
    at databaseURL: URL,
    journalID: UUID,
    payload: ServiceEventPayload,
    timestamp: Date
) throws {
    let directory = databaseURL.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try FileManager.default.setAttributes(
        [.posixPermissions: 0o700],
        ofItemAtPath: directory.path
    )
    var database: OpaquePointer?
    guard sqlite3_open(databaseURL.path, &database) == SQLITE_OK, let database else {
        throw ServiceError.catalogCorrupt("Could not create the legacy service-event fixture.")
    }
    defer { sqlite3_close_v2(database) }
    let schema = """
        CREATE TABLE journal_metadata(
            singleton INTEGER PRIMARY KEY CHECK(singleton = 1),
            schema_version INTEGER NOT NULL CHECK(schema_version = 1),
            journal_id TEXT NOT NULL,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL
        );
        CREATE TABLE service_event(
            sequence INTEGER PRIMARY KEY AUTOINCREMENT CHECK(sequence > 0),
            timestamp REAL NOT NULL,
            payload BLOB NOT NULL CHECK(
                length(payload) > 0
                AND length(payload) <= \(ServiceEvent.maximumEncodedPayloadBytes)
            )
        );
        INSERT INTO journal_metadata(
            singleton, schema_version, journal_id, created_at, updated_at
        ) VALUES(
            1,
            1,
            '\(journalID.uuidString)',
            \(timestamp.timeIntervalSince1970),
            \(timestamp.timeIntervalSince1970)
        );
        PRAGMA user_version = 1;
        """
    guard sqlite3_exec(database, schema, nil, nil, nil) == SQLITE_OK else {
        throw ServiceError.catalogCorrupt("Could not initialize the legacy service-event fixture.")
    }

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let encoded = try encoder.encode(payload)
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(
        database,
        "INSERT INTO service_event(timestamp, payload) VALUES(?, ?)",
        -1,
        &statement,
        nil
    ) == SQLITE_OK,
    let statement else {
        throw ServiceError.catalogCorrupt("Could not prepare the legacy service-event fixture.")
    }
    defer { sqlite3_finalize(statement) }
    let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    guard sqlite3_bind_double(statement, 1, timestamp.timeIntervalSince1970) == SQLITE_OK,
          encoded.withUnsafeBytes({ bytes in
              sqlite3_bind_blob(
                  statement,
                  2,
                  bytes.baseAddress,
                  Int32(bytes.count),
                  sqliteTransient
              )
          }) == SQLITE_OK,
          sqlite3_step(statement) == SQLITE_DONE else {
        throw ServiceError.catalogCorrupt("Could not seed the legacy service-event fixture.")
    }
    try FileManager.default.setAttributes(
        [.posixPermissions: 0o600],
        ofItemAtPath: databaseURL.path
    )
}

private func createConstraintFreeServiceEventLookalike(at databaseURL: URL) throws {
    var database: OpaquePointer?
    guard sqlite3_open(databaseURL.path, &database) == SQLITE_OK, let database else {
        throw ServiceError.catalogCorrupt(
            "Could not create the replacement service-event fixture."
        )
    }
    defer { sqlite3_close_v2(database) }
    let schema = """
        CREATE TABLE journal_metadata(
            singleton INTEGER PRIMARY KEY,
            schema_version INTEGER NOT NULL,
            journal_id TEXT NOT NULL,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL,
            advisory_audit_discontinuity_kind TEXT,
            advisory_audit_discontinuity_observed_at REAL
        );
        CREATE TABLE service_event(
            sequence INTEGER PRIMARY KEY AUTOINCREMENT,
            timestamp REAL NOT NULL,
            payload BLOB NOT NULL
        );
        INSERT INTO journal_metadata(
            singleton, schema_version, journal_id, created_at, updated_at
        ) VALUES(1, 2, '\(UUID().uuidString)', 1910000400.0, 1910000400.0);
        PRAGMA user_version = 2;
        """
    guard sqlite3_exec(database, schema, nil, nil, nil) == SQLITE_OK else {
        throw ServiceError.catalogCorrupt(
            "Could not initialize the replacement service-event fixture."
        )
    }
    try FileManager.default.setAttributes(
        [.posixPermissions: 0o600],
        ofItemAtPath: databaseURL.path
    )
}

private func eventJournalScalarInt32(_ sql: String, at databaseURL: URL) throws -> Int32 {
    var database: OpaquePointer?
    guard sqlite3_open_v2(databaseURL.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
          let database else {
        throw ServiceError.catalogCorrupt("Could not inspect the service-event fixture.")
    }
    defer { sqlite3_close_v2(database) }
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
          let statement else {
        throw ServiceError.catalogCorrupt("Could not prepare service-event fixture inspection.")
    }
    defer { sqlite3_finalize(statement) }
    guard sqlite3_step(statement) == SQLITE_ROW else {
        throw ServiceError.catalogCorrupt("Could not read service-event fixture metadata.")
    }
    let value = sqlite3_column_int(statement, 0)
    guard sqlite3_step(statement) == SQLITE_DONE else {
        throw ServiceError.catalogCorrupt("Service-event fixture metadata returned extra rows.")
    }
    return value
}
