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
        #expect(sqlite3_exec(database, "PRAGMA user_version = 2", nil, nil, nil) == SQLITE_OK)
        sqlite3_close_v2(database)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: futureURL.path)

        let future = ServiceEventJournal(databaseURL: futureURL)
        await #expect(throws: ServiceError.self) {
            _ = try await future.page(.init())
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
