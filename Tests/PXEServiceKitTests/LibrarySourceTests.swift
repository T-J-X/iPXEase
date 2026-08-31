import Foundation
import PXECore
import SQLite3
import Testing
@testable import PXEServiceKit

@Suite("Library source discovery")
struct LibrarySourceTests {
    @Test("source CRUD and scan replacement are transactional and cascading")
    func sourcePersistenceAndScanReplacement() async throws {
        let root = try makeSourceTestDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        let source = sourceFixture(name: "Install media")
        try await store.upsertLibrarySource(source)
        var persistedSource = source
        persistedSource.sortOrder = 0
        #expect(try await store.listLibrarySources() == [persistedSource])

        let first = discoveredFixture(sourceID: source.id, filename: "Ubuntu.iso", byteCount: 1_024)
        let second = discoveredFixture(sourceID: source.id, filename: "Debian.iso", byteCount: 2_048)
        let started = Date(timeIntervalSince1970: 1_800_000_000)
        try await store.commitLibrarySourceScan(LibrarySourceScanResult(
            sourceID: source.id,
            startedAt: started,
            completedAt: started.addingTimeInterval(2),
            outcome: .completed,
            availability: .available,
            images: [first, second],
            visitedEntryCount: 3,
            skippedEntryCount: 1
        ))
        let firstListing = try await store.listDiscoveredLibraryImages(sourceID: source.id)
        #expect(firstListing.map(\.id) == [second.id, first.id])
        #expect(firstListing.allSatisfy { $0.availability == .available })
        let scanned = try #require(try await store.listLibrarySources().first)
        #expect(scanned.lastScanAttemptedAt == started)
        #expect(scanned.lastScanSucceededAt == started.addingTimeInterval(2))
        #expect(scanned.availability == .available)
        var staleEdit = source
        staleEdit.name = "Stale rename"
        await #expect(throws: ServiceError.self) {
            try await store.upsertLibrarySource(staleEdit)
        }
        #expect(try await store.listLibrarySources().first?.name == source.name)

        let failureStarted = started.addingTimeInterval(10)
        try await store.commitLibrarySourceScan(LibrarySourceScanResult(
            sourceID: source.id,
            expectedSourceRevision: 2,
            startedAt: failureStarted,
            completedAt: failureStarted.addingTimeInterval(1),
            outcome: .failed,
            availability: .volumeMissing,
            errorCode: "volumeMissing",
            errorMessage: "External disk removed"
        ))
        #expect(try await store.listDiscoveredLibraryImages(sourceID: source.id).count == 2)
        let unavailable = try #require(try await store.listLibrarySources().first)
        #expect(unavailable.lastScanAttemptedAt == failureStarted)
        #expect(unavailable.lastScanSucceededAt == started.addingTimeInterval(2))
        #expect(unavailable.availability == .volumeMissing)
        #expect(unavailable.revision == 3)
        let retainedOffline = try await store.listDiscoveredLibraryImages(sourceID: source.id)
        #expect(retainedOffline.count == 2)
        #expect(retainedOffline.allSatisfy { $0.availability == .offline })

        #expect(try await store.removeLibrarySource(id: source.id, expectedRevision: unavailable.revision))
        #expect(try await store.listLibrarySources().isEmpty)
        #expect(try await store.listDiscoveredLibraryImages().isEmpty)
    }

    @Test("discovery inspection follows committed revisions and clears on change or offline scans")
    func discoveryInspectionRevisionAndInvalidation() async throws {
        let root = try makeSourceTestDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        let source = sourceFixture(name: "Inspection")
        try await store.upsertLibrarySource(source)

        var observation = discoveredFixture(
            id: UUID(uuidString: "24000000-0000-0000-0000-000000000001")!,
            sourceID: source.id,
            filename: "opaque.iso",
            byteCount: 8_192
        )
        let fingerprint = observation.observationFingerprintSHA256
        observation.discoveryInspection = .inspected(
            family: .linux,
            sourceRevision: 2,
            observationFingerprintSHA256: fingerprint
        )
        let firstScanAt = Date(timeIntervalSince1970: 2_400_000_000)
        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            expectedSourceRevision: 1,
            startedAt: firstScanAt,
            completedAt: firstScanAt,
            outcome: .completed,
            availability: .available,
            images: [observation]
        ))
        let first = try #require(try await store.listDiscoveredLibraryImages(sourceID: source.id).first)
        #expect(try await store.listLibrarySources().first?.revision == 2)
        #expect(first.discoveryInspection.family == .linux)
        #expect(first.discoveryInspection.sourceRevision == 2)
        #expect(first.discoveryInspection.observationFingerprintSHA256 == fingerprint)

        observation.discoveryInspection = .inspected(
            family: .linux,
            sourceRevision: 3,
            observationFingerprintSHA256: fingerprint
        )
        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            expectedSourceRevision: 2,
            startedAt: firstScanAt.addingTimeInterval(1),
            completedAt: firstScanAt.addingTimeInterval(1),
            outcome: .completed,
            availability: .available,
            images: [observation]
        ))
        let rescanned = try await store.listDiscoveredLibraryImages(sourceID: source.id)
        #expect(rescanned.count == 1)
        #expect(rescanned[0].id == observation.id)
        #expect(rescanned[0].observationFingerprintSHA256 == fingerprint)
        #expect(rescanned[0].discoveryInspection.sourceRevision == 3)

        var replaced = observation
        replaced.byteCount += 1
        replaced.discoveryInspection = .inspected(
            family: .windows,
            sourceRevision: 4,
            observationFingerprintSHA256: replaced.observationFingerprintSHA256
        )
        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            expectedSourceRevision: 3,
            startedAt: firstScanAt.addingTimeInterval(2),
            completedAt: firstScanAt.addingTimeInterval(2),
            outcome: .completed,
            availability: .available,
            images: [replaced]
        ))
        let changed = try #require(try await store.listDiscoveredLibraryImages(sourceID: source.id).first)
        #expect(changed.availability == .changed)
        #expect(changed.discoveryInspection == .unavailable)

        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            expectedSourceRevision: 4,
            startedAt: firstScanAt.addingTimeInterval(3),
            completedAt: firstScanAt.addingTimeInterval(3),
            outcome: .failed,
            availability: .volumeMissing,
            errorCode: "volumeMissing"
        ))
        let offline = try #require(try await store.listDiscoveredLibraryImages(sourceID: source.id).first)
        #expect(try await store.listLibrarySources().first?.revision == 5)
        #expect(offline.availability == .offline)
        #expect(offline.discoveryInspection == .unavailable)
    }

    @Test("source order persists atomically and middle removal renormalizes revisions")
    func sourceOrderPersistenceAndRemoval() async throws {
        let root = try makeSourceTestDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let catalogURL = root.appendingPathComponent("catalog.sqlite3")
        let store = CatalogStore(catalogURL: catalogURL)

        func makeSource(_ name: String, id: UUID) -> LibrarySource {
            LibrarySource(
                id: id,
                name: name,
                bookmarkData: Data("bookmark-\(id.uuidString)".utf8),
                folderDisplayHint: name,
                createdAt: Date(timeIntervalSince1970: 1_900_000_000),
                updatedAt: Date(timeIntervalSince1970: 1_900_000_000)
            )
        }

        let first = makeSource("Zulu", id: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!)
        let second = makeSource("Alpha", id: UUID(uuidString: "10000000-0000-0000-0000-000000000002")!)
        let third = makeSource("Mike", id: UUID(uuidString: "10000000-0000-0000-0000-000000000003")!)
        try await store.upsertLibrarySource(first)
        try await store.upsertLibrarySource(second)
        try await store.upsertLibrarySource(third)

        let added = try await store.listLibrarySources()
        #expect(added.map(\.id) == [first.id, second.id, third.id])
        #expect(added.map(\.sortOrder) == [0, 1, 2])

        var moved = try #require(added.last)
        moved.sortOrder = 0
        moved.updatedAt = moved.updatedAt.addingTimeInterval(1)
        try await store.upsertLibrarySource(moved)

        let reordered = try await store.listLibrarySources()
        #expect(reordered.map(\.id) == [third.id, first.id, second.id])
        #expect(reordered.map(\.sortOrder) == [0, 1, 2])
        #expect(reordered.map(\.revision) == [2, 2, 2])
        await #expect(throws: ServiceError.self) {
            var stale = first
            stale.name = "Stale edit"
            try await store.upsertLibrarySource(stale)
        }

        let middle = try #require(reordered.first(where: { $0.id == first.id }))
        #expect(try await store.removeLibrarySource(id: middle.id, expectedRevision: middle.revision))
        let afterRemoval = try await store.listLibrarySources()
        #expect(afterRemoval.map(\.id) == [third.id, second.id])
        #expect(afterRemoval.map(\.sortOrder) == [0, 1])
        #expect(afterRemoval.map(\.revision) == [2, 3])

        let reopened = CatalogStore(catalogURL: catalogURL)
        #expect(try await reopened.listLibrarySources() == afterRemoval)
    }

    @Test("manual scanning supports bounded recursion, filtering, and ignores unsafe candidates")
    func boundedManualScan() async throws {
        let root = try makeSourceTestDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let fixedDate = Date(timeIntervalSince1970: 1_810_000_000)
        try Data("ubuntu".utf8).write(to: root.appendingPathComponent("Ubuntu.iso"))
        try Data("excluded".utf8).write(to: root.appendingPathComponent("excluded.iso"))
        try Data().write(to: root.appendingPathComponent("empty.iso"))
        try Data("notes".utf8).write(to: root.appendingPathComponent("notes.txt"))
        let nested = root.appendingPathComponent("Nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try Data("nested".utf8).write(to: nested.appendingPathComponent("nested.iso"))
        let outside = root.deletingLastPathComponent().appendingPathComponent("outside-\(UUID().uuidString).iso")
        defer { try? FileManager.default.removeItem(at: outside) }
        try Data("outside".utf8).write(to: outside)
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("linked.iso"),
            withDestinationURL: outside
        )
        let counter = AccessCounter()
        let scanner = LibrarySourceScanner(
            resolver: FixedSourceResolver(root: root, counter: counter),
            now: { fixedDate }
        )
        var source = sourceFixture(name: "Manual")
        source.excludePatterns = ["excluded*"]

        let result = try await scanner.scan(source)
        #expect(result.outcome == .completed)
        #expect(result.availability == .available)
        #expect(result.images.map(\.filename) == ["Ubuntu.iso"])
        #expect(result.images[0].byteCount == 6)
        #expect(!result.images[0].relativePath.contains("/"))
        #expect(counter.closeCount == 1)

        source.isRecursive = true
        let repeated = try await scanner.scan(source)
        #expect(repeated.images.map(\.relativePath) == ["Nested/nested.iso", "Ubuntu.iso"])
        #expect(repeated.images.first(where: { $0.relativePath == "Ubuntu.iso" })?.id == result.images.first?.id)
        #expect(counter.closeCount == 2)
    }

    @Test("successful scans reconcile changed and missing rows and reject stale scan commits")
    func sourceReconciliationStates() async throws {
        let root = try makeSourceTestDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        let source = sourceFixture(name: "Reconcile")
        try await store.upsertLibrarySource(source)
        let firstSeen = Date(timeIntervalSince1970: 1_820_000_000)
        let retainedID = UUID()
        let missingID = UUID()
        let retained = discoveredFixture(
            id: retainedID,
            sourceID: source.id,
            filename: "Ubuntu.iso",
            byteCount: 1_024,
            modificationDate: firstSeen
        )
        let missing = discoveredFixture(
            id: missingID,
            sourceID: source.id,
            filename: "Debian.iso",
            byteCount: 2_048,
            modificationDate: firstSeen
        )
        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            expectedSourceRevision: 1,
            startedAt: firstSeen,
            completedAt: firstSeen,
            outcome: .completed,
            availability: .available,
            images: [retained, missing]
        ))

        let secondSeen = firstSeen.addingTimeInterval(60)
        let changed = discoveredFixture(
            id: retainedID,
            sourceID: source.id,
            filename: "Ubuntu.iso",
            byteCount: 4_096,
            modificationDate: secondSeen
        )
        let added = discoveredFixture(
            sourceID: source.id,
            filename: "Fedora.iso",
            byteCount: 8_192,
            modificationDate: secondSeen
        )
        let secondResult = LibrarySourceScanResult(
            sourceID: source.id,
            expectedSourceRevision: 2,
            startedAt: secondSeen,
            completedAt: secondSeen,
            outcome: .completed,
            availability: .available,
            images: [changed, added]
        )
        try await store.commitLibrarySourceScan(secondResult)
        let reconciled = try await store.listDiscoveredLibraryImages(sourceID: source.id)
        #expect(reconciled.count == 3)
        #expect(reconciled.first(where: { $0.id == retainedID })?.availability == .changed)
        #expect(reconciled.first(where: { $0.id == missingID })?.availability == .missing)
        #expect(reconciled.first(where: { $0.id == missingID })?.missingSince == secondSeen)
        #expect(reconciled.first(where: { $0.id == added.id })?.availability == .available)

        await #expect(throws: ServiceError.self) {
            try await store.commitLibrarySourceScan(secondResult)
        }
        #expect(try await store.listDiscoveredLibraryImages(sourceID: source.id) == reconciled)

        var thirdResult = secondResult
        thirdResult.expectedSourceRevision = 3
        thirdResult.startedAt = secondSeen.addingTimeInterval(60)
        thirdResult.completedAt = thirdResult.startedAt
        try await store.commitLibrarySourceScan(thirdResult)
        let stabilized = try await store.listDiscoveredLibraryImages(sourceID: source.id)
        #expect(stabilized.first(where: { $0.id == retainedID })?.availability == .available)
        #expect(stabilized.first(where: { $0.id == missingID })?.availability == .missing)
    }

    @Test("verified unmatched observations persist identity and replay without another revision")
    func verifiedUnmatchedObservationAndReplay() async throws {
        let root = try makeSourceTestDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        let source = sourceFixture(name: "Unmatched")
        let observation = discoveredFixture(
            sourceID: source.id,
            filename: "Unknown.iso",
            byteCount: 4_096
        )
        let scannedAt = Date(timeIntervalSince1970: 1_830_000_000)
        try await store.upsertLibrarySource(source)
        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            startedAt: scannedAt,
            completedAt: scannedAt,
            outcome: .completed,
            availability: .available,
            images: [observation]
        ))

        let request = LibrarySourceObservationReconciliationRequest(
            sourceID: source.id,
            observationID: observation.id,
            expectedSourceRevision: 2,
            bookmarkData: Data("unknown-file-bookmark".utf8)
        )
        let commandID = UUID()
        let preflight = try await store.librarySourceObservationReconciliationPreflight(
            request,
            commandID: commandID
        )
        guard case .verify(let verifiedSource, let verifiedObservation, let fingerprint) = preflight else {
            Issue.record("A new command unexpectedly returned a replay receipt")
            return
        }
        #expect(verifiedSource.revision == 2)
        #expect(verifiedObservation.id == observation.id)
        #expect(fingerprint == observation.observationFingerprintSHA256)

        let verifiedAt = scannedAt.addingTimeInterval(5.123_456_7)
        let commitDecidedAt = Date(timeIntervalSinceReferenceDate: 807_348_403.653_138)
        let digest = String(repeating: "b", count: 64)
        let committed = try await store.commitLibrarySourceObservationReconciliation(
            request,
            commandID: commandID,
            observationFingerprintSHA256: fingerprint,
            contentSHA256: digest,
            verifiedByteCount: observation.byteCount,
            verifiedAt: verifiedAt,
            commitDecisionClock: { commitDecidedAt }
        )
        let committedResult = committed.result
        #expect(committedResult.disposition == .verifiedUnmatched)
        #expect(committedResult.sourceRevision == 3)
        #expect(committedResult.catalogRevision == 1)
        #expect(committedResult.canonicalImageID == nil)
        #expect(committedResult.imageLocationID == nil)
        #expect(committedResult.verifiedAt == verifiedAt)
        #expect(committed.commitDecidedAt == commitDecidedAt)
        #expect((try await store.load()).images.isEmpty)

        let listed = try #require(
            (try await store.listDiscoveredLibraryImages(sourceID: source.id)).first
        )
        #expect(listed.identity == committedResult.identity)
        #expect(try await store.listLibrarySources().first?.revision == 3)

        let replay = try await store.commitLibrarySourceObservationReconciliation(
            request,
            commandID: commandID,
            observationFingerprintSHA256: fingerprint,
            contentSHA256: digest,
            verifiedByteCount: observation.byteCount,
            verifiedAt: verifiedAt.addingTimeInterval(300)
        )
        #expect(replay.result == committedResult)
        #expect(replay.commitDecidedAt == committed.commitDecidedAt)
        #expect(try await store.listLibrarySources().first?.revision == 3)
        let replayPreflight = try await store.librarySourceObservationReconciliationPreflight(
            request,
            commandID: commandID
        )
        #expect(replayPreflight == .replay(committed))
        let restartedStore = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        let restartedPreflight = try await restartedStore.librarySourceObservationReconciliationPreflight(
            request,
            commandID: commandID
        )
        #expect(restartedPreflight == .replay(committed))
        await #expect(throws: ServiceError.self) {
            _ = try await store.librarySourceObservationReconciliationPreflight(
                request,
                commandID: UUID()
            )
        }
        try executeLibrarySourceSQL(
            at: root.appendingPathComponent("catalog.sqlite3"),
            sql: """
                UPDATE source_observation_reconciliation_receipt
                SET commit_decided_at = commit_decided_at + 1
                WHERE command_id = '\(commandID.uuidString)'
                """
        )
        await #expect(throws: ServiceError.self) {
            _ = try await restartedStore.librarySourceObservationReconciliationPreflight(
                request,
                commandID: commandID
            )
        }
    }

    @Test("schema 11 result-only receipts remain replayable after the envelope upgrade")
    func legacyReconciliationReceiptRemainsReplayable() async throws {
        let root = try makeSourceTestDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let databaseURL = root.appendingPathComponent("catalog.sqlite3")
        let store = CatalogStore(catalogURL: databaseURL)
        let source = sourceFixture(name: "Legacy receipt")
        let observation = discoveredFixture(
            sourceID: source.id,
            filename: "Legacy.iso",
            byteCount: 4_096
        )
        let scannedAt = Date(timeIntervalSince1970: 1_832_000_000)
        try await store.upsertLibrarySource(source)
        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            startedAt: scannedAt,
            completedAt: scannedAt,
            outcome: .completed,
            availability: .available,
            images: [observation]
        ))
        let request = LibrarySourceObservationReconciliationRequest(
            sourceID: source.id,
            observationID: observation.id,
            expectedSourceRevision: 2,
            bookmarkData: Data("legacy-file-bookmark".utf8)
        )
        let commandID = UUID()
        let preflight = try await store.librarySourceObservationReconciliationPreflight(
            request,
            commandID: commandID
        )
        guard case .verify(_, _, let fingerprint) = preflight else {
            Issue.record("A new command unexpectedly returned a replay receipt")
            return
        }
        let decisionTime = Date(timeIntervalSince1970: 1_900_000_000)
        let committed = try await store.commitLibrarySourceObservationReconciliation(
            request,
            commandID: commandID,
            observationFingerprintSHA256: fingerprint,
            contentSHA256: String(repeating: "c", count: 64),
            verifiedByteCount: observation.byteCount,
            verifiedAt: scannedAt.addingTimeInterval(5),
            commitDecisionClock: { decisionTime }
        )

        let legacyEncoder = JSONEncoder()
        legacyEncoder.dateEncodingStrategy = .millisecondsSince1970
        let legacyResultData = try legacyEncoder.encode(committed.result)
        try executeLibrarySourceSQL(
            at: databaseURL,
            sql: """
                UPDATE source_observation_reconciliation_receipt
                SET result_json = \(sqliteBlobLiteral(legacyResultData))
                WHERE command_id = '\(commandID.uuidString)'
                """
        )

        let restartedStore = CatalogStore(catalogURL: databaseURL)
        let replay = try await restartedStore.librarySourceObservationReconciliationPreflight(
            request,
            commandID: commandID
        )
        guard case .replay(let legacyReceipt) = replay else {
            Issue.record("A legacy result-only receipt was not replayed")
            return
        }
        #expect(legacyReceipt.result == committed.result)
        #expect(
            abs(
                legacyReceipt.commitDecidedAt.timeIntervalSinceReferenceDate
                    - committed.commitDecidedAt.timeIntervalSinceReferenceDate
            ) < 0.000_001
        )
    }

    @Test("a deadline expiring at the final commit gate rolls back identity and receipt")
    func reconciliationDeadlineGateRollsBackAtomically() async throws {
        let root = try makeSourceTestDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        let source = sourceFixture(name: "Deadline")
        let observation = discoveredFixture(
            sourceID: source.id,
            filename: "Deadline.iso",
            byteCount: 8_192
        )
        let scannedAt = Date(timeIntervalSince1970: 1_835_000_000)
        try await store.upsertLibrarySource(source)
        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            startedAt: scannedAt,
            completedAt: scannedAt,
            outcome: .completed,
            availability: .available,
            images: [observation]
        ))
        let request = LibrarySourceObservationReconciliationRequest(
            sourceID: source.id,
            observationID: observation.id,
            expectedSourceRevision: 2,
            bookmarkData: Data("deadline-file-bookmark".utf8)
        )
        let commandID = UUID()
        let preflight = try await store.librarySourceObservationReconciliationPreflight(
            request,
            commandID: commandID
        )
        guard case .verify(_, _, let fingerprint) = preflight else {
            Issue.record("A new command unexpectedly returned a replay receipt")
            return
        }

        let deadline = Date().addingTimeInterval(60)
        await #expect(throws: DaemonXPCContractError.deadlineExceeded) {
            _ = try await store.commitLibrarySourceObservationReconciliation(
                request,
                commandID: commandID,
                observationFingerprintSHA256: fingerprint,
                contentSHA256: String(repeating: "d", count: 64),
                verifiedByteCount: observation.byteCount,
                verifiedAt: scannedAt.addingTimeInterval(1),
                deadline: deadline,
                commitDecisionClock: { deadline.addingTimeInterval(1) }
            )
        }
        #expect(try await store.listLibrarySources().first?.revision == 2)
        #expect((try await store.listDiscoveredLibraryImages(sourceID: source.id)).first?.identity == nil)
        #expect((try await store.load()).revision == 0)
        let after = try await store.librarySourceObservationReconciliationPreflight(
            request,
            commandID: commandID
        )
        guard case .verify = after else {
            Issue.record("A rolled-back command left a durable replay receipt")
            return
        }
    }

    @Test("receipt insertion failure rolls back the entire reconciliation transaction")
    func reconciliationReceiptFailureRollsBackAtomically() async throws {
        let root = try makeSourceTestDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let databaseURL = root.appendingPathComponent("catalog.sqlite3")
        let store = CatalogStore(
            catalogURL: databaseURL,
            failSourceObservationReceiptInsertion: true
        )
        let source = sourceFixture(name: "Receipt rollback")
        let observation = discoveredFixture(
            sourceID: source.id,
            filename: "Receipt.iso",
            byteCount: 16_384
        )
        let scannedAt = Date(timeIntervalSince1970: 1_836_000_000)
        try await store.upsertLibrarySource(source)
        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            startedAt: scannedAt,
            completedAt: scannedAt,
            outcome: .completed,
            availability: .available,
            images: [observation]
        ))
        let request = LibrarySourceObservationReconciliationRequest(
            sourceID: source.id,
            observationID: observation.id,
            expectedSourceRevision: 2,
            bookmarkData: Data("receipt-file-bookmark".utf8)
        )
        let commandID = UUID()
        let preflight = try await store.librarySourceObservationReconciliationPreflight(
            request,
            commandID: commandID
        )
        guard case .verify(_, _, let fingerprint) = preflight else {
            Issue.record("A new command unexpectedly returned a replay receipt")
            return
        }
        await #expect(throws: ServiceError.self) {
            _ = try await store.commitLibrarySourceObservationReconciliation(
                request,
                commandID: commandID,
                observationFingerprintSHA256: fingerprint,
                contentSHA256: String(repeating: "e", count: 64),
                verifiedByteCount: observation.byteCount,
                verifiedAt: scannedAt.addingTimeInterval(1)
            )
        }
        #expect(try await store.listLibrarySources().first?.revision == 2)
        #expect((try await store.listDiscoveredLibraryImages(sourceID: source.id)).first?.identity == nil)
        #expect((try await store.load()).revision == 0)
        let after = try await store.librarySourceObservationReconciliationPreflight(
            request,
            commandID: commandID
        )
        guard case .verify = after else {
            Issue.record("A failed receipt insert left a durable replay receipt")
            return
        }
    }

    @Test("matched observations attach once and scan state propagates without deleting the location")
    func matchedObservationScanPropagationAndSourceRemoval() async throws {
        let root = try makeSourceTestDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        let canonical = sourceCanonicalFixture()
        try await store.save(ImageCatalog(revision: 1, images: [canonical]))

        let source = sourceFixture(name: "Matched")
        let initial = discoveredFixture(
            sourceID: source.id,
            filename: "Ubuntu.iso",
            byteCount: canonical.byteCount
        )
        let firstScan = Date(timeIntervalSince1970: 1_840_000_000)
        try await store.upsertLibrarySource(source)
        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            startedAt: firstScan,
            completedAt: firstScan,
            outcome: .completed,
            availability: .available,
            images: [initial]
        ))
        let request = LibrarySourceObservationReconciliationRequest(
            sourceID: source.id,
            observationID: initial.id,
            expectedSourceRevision: 2,
            bookmarkData: Data("matched-file-bookmark".utf8)
        )
        let commandID = UUID()
        let preflight = try await store.librarySourceObservationReconciliationPreflight(
            request,
            commandID: commandID
        )
        guard case .verify(_, _, let fingerprint) = preflight else {
            Issue.record("A new command unexpectedly returned a replay receipt")
            return
        }
        let attached = try await store.commitLibrarySourceObservationReconciliation(
            request,
            commandID: commandID,
            observationFingerprintSHA256: fingerprint,
            contentSHA256: canonical.sha256,
            verifiedByteCount: canonical.byteCount,
            verifiedAt: firstScan.addingTimeInterval(1)
        )
        let attachedResult = attached.result
        let linkedLocationID = try #require(attachedResult.imageLocationID)
        #expect(attachedResult.disposition == .attached)
        #expect(attachedResult.canonicalImageID == canonical.id)
        var locations = try await store.listImageLocations(for: canonical.id)
        #expect(locations.locations.count == 2)
        #expect(locations.locations.first(where: { $0.id == linkedLocationID })?.ownership == .referenced)
        #expect(locations.locations.first(where: { $0.id == linkedLocationID })?.isPrimary == false)

        let failedAt = firstScan.addingTimeInterval(10)
        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            expectedSourceRevision: 3,
            startedAt: failedAt,
            completedAt: failedAt,
            outcome: .failed,
            availability: .permissionDenied,
            errorCode: "permissionDenied",
            errorMessage: "Permission was revoked"
        ))
        #expect(
            (try await store.listDiscoveredLibraryImages(sourceID: source.id)).first?.availability
                == .permissionBlocked
        )
        locations = try await store.listImageLocations(for: canonical.id)
        #expect(locations.locations.first(where: { $0.id == linkedLocationID })?.availability == .permissionBlocked)

        let restoredAt = failedAt.addingTimeInterval(10)
        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            expectedSourceRevision: 4,
            startedAt: restoredAt,
            completedAt: restoredAt,
            outcome: .completed,
            availability: .available,
            images: [initial]
        ))
        var listed = try #require(
            (try await store.listDiscoveredLibraryImages(sourceID: source.id)).first
        )
        #expect(listed.availability == .available)
        #expect(listed.identity?.state == .attached)
        locations = try await store.listImageLocations(for: canonical.id)
        #expect(locations.locations.first(where: { $0.id == linkedLocationID })?.availability == .available)

        let changedAt = restoredAt.addingTimeInterval(10)
        let changed = discoveredFixture(
            id: initial.id,
            sourceID: source.id,
            filename: initial.filename,
            byteCount: initial.byteCount + 1,
            modificationDate: initial.modificationDate.addingTimeInterval(60)
        )
        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            expectedSourceRevision: 5,
            startedAt: changedAt,
            completedAt: changedAt,
            outcome: .completed,
            availability: .available,
            images: [changed]
        ))
        listed = try #require(
            (try await store.listDiscoveredLibraryImages(sourceID: source.id)).first
        )
        #expect(listed.availability == .changed)
        #expect(listed.identity?.state == .stale)
        locations = try await store.listImageLocations(for: canonical.id)
        #expect(locations.locations.first(where: { $0.id == linkedLocationID })?.availability == .changed)

        // The authoritative scan starts by marking all prior rows missing. A
        // second unchanged scan of the changed file must restore stale linkage
        // to `changed`, not leave the extant file falsely marked missing.
        let stableChangedAt = changedAt.addingTimeInterval(10)
        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            expectedSourceRevision: 6,
            startedAt: stableChangedAt,
            completedAt: stableChangedAt,
            outcome: .completed,
            availability: .available,
            images: [changed]
        ))
        listed = try #require(
            (try await store.listDiscoveredLibraryImages(sourceID: source.id)).first
        )
        #expect(listed.availability == .available)
        #expect(listed.identity?.state == .stale)
        locations = try await store.listImageLocations(for: canonical.id)
        #expect(locations.locations.first(where: { $0.id == linkedLocationID })?.availability == .changed)

        let missingAt = stableChangedAt.addingTimeInterval(10)
        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            expectedSourceRevision: 7,
            startedAt: missingAt,
            completedAt: missingAt,
            outcome: .completed,
            availability: .available,
            images: []
        ))
        #expect(
            (try await store.listDiscoveredLibraryImages(sourceID: source.id)).first?.availability == .missing
        )
        locations = try await store.listImageLocations(for: canonical.id)
        #expect(locations.locations.first(where: { $0.id == linkedLocationID })?.availability == .missing)

        // Source ownership cascades observation identity only; catalog and user
        // location metadata survive removal for explicit later management.
        #expect(try await store.removeLibrarySource(id: source.id, expectedRevision: 8))
        #expect(try await store.listDiscoveredLibraryImages().isEmpty)
        locations = try await store.listImageLocations(for: canonical.id)
        #expect(locations.locations.map(\.id).contains(linkedLocationID))
    }

    @Test("reconciliation honors the canonical location cap without partial identity state")
    func reconciliationLocationCap() async throws {
        let root = try makeSourceTestDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        let canonical = sourceCanonicalFixture()
        try await store.save(ImageCatalog(revision: 1, images: [canonical]))

        var catalogRevision: UInt64 = 1
        for index in 1..<ImageLocationDisclosureListing.maximumLocations {
            let createdAt = Date(timeIntervalSince1970: 1_845_000_000 + Double(index))
            let listing = try await store.attachImageLocation(
                ImageLocation(
                    canonicalImageID: canonical.id,
                    ownership: .referenced,
                    bookmarkData: Data("cap-location-\(index)".utf8),
                    verifiedAt: createdAt,
                    createdAt: createdAt
                ),
                expectedRevision: catalogRevision
            )
            catalogRevision = listing.revision
        }
        #expect(
            try await store.listImageLocations(for: canonical.id).locations.count
                == ImageLocationDisclosureListing.maximumLocations
        )

        let source = sourceFixture(name: "At location cap")
        let observation = discoveredFixture(
            sourceID: source.id,
            filename: "AtCap.iso",
            byteCount: canonical.byteCount
        )
        let scannedAt = Date(timeIntervalSince1970: 1_846_000_000)
        try await store.upsertLibrarySource(source)
        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            startedAt: scannedAt,
            completedAt: scannedAt,
            outcome: .completed,
            availability: .available,
            images: [observation]
        ))
        let request = LibrarySourceObservationReconciliationRequest(
            sourceID: source.id,
            observationID: observation.id,
            expectedSourceRevision: 2,
            bookmarkData: Data("overflow-location".utf8)
        )
        let commandID = UUID()
        let preflight = try await store.librarySourceObservationReconciliationPreflight(
            request,
            commandID: commandID
        )
        guard case .verify(_, _, let fingerprint) = preflight else {
            Issue.record("A new command unexpectedly returned a replay receipt")
            return
        }
        await #expect(throws: ServiceError.self) {
            _ = try await store.commitLibrarySourceObservationReconciliation(
                request,
                commandID: commandID,
                observationFingerprintSHA256: fingerprint,
                contentSHA256: canonical.sha256,
                verifiedByteCount: canonical.byteCount,
                verifiedAt: scannedAt.addingTimeInterval(1)
            )
        }
        #expect(try await store.listLibrarySources().first?.revision == 2)
        #expect(
            (try await store.listDiscoveredLibraryImages(sourceID: source.id)).first?.identity == nil
        )
        #expect(try await store.listImageLocations(for: canonical.id).revision == catalogRevision)
    }

    @Test("reconciliation rejects stale source revisions and observation fingerprints atomically")
    func reconciliationStaleRace() async throws {
        let root = try makeSourceTestDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        let source = sourceFixture(name: "Race")
        let observation = discoveredFixture(
            sourceID: source.id,
            filename: "Race.iso",
            byteCount: 2_048
        )
        let firstScan = Date(timeIntervalSince1970: 1_850_000_000)
        try await store.upsertLibrarySource(source)
        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            startedAt: firstScan,
            completedAt: firstScan,
            outcome: .completed,
            availability: .available,
            images: [observation]
        ))
        let request = LibrarySourceObservationReconciliationRequest(
            sourceID: source.id,
            observationID: observation.id,
            expectedSourceRevision: 2,
            bookmarkData: Data("race-file-bookmark".utf8)
        )
        let commandID = UUID()
        let preflight = try await store.librarySourceObservationReconciliationPreflight(
            request,
            commandID: commandID
        )
        guard case .verify(_, _, let fingerprint) = preflight else {
            Issue.record("A new command unexpectedly returned a replay receipt")
            return
        }
        await #expect(throws: ServiceError.self) {
            _ = try await store.commitLibrarySourceObservationReconciliation(
                request,
                commandID: commandID,
                observationFingerprintSHA256: String(repeating: "f", count: 64),
                contentSHA256: String(repeating: "c", count: 64),
                verifiedByteCount: observation.byteCount,
                verifiedAt: firstScan.addingTimeInterval(1)
            )
        }
        #expect(try await store.listLibrarySources().first?.revision == 2)
        #expect(
            (try await store.listDiscoveredLibraryImages(sourceID: source.id)).first?.identity == nil
        )

        let racingScan = firstScan.addingTimeInterval(5)
        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            expectedSourceRevision: 2,
            startedAt: racingScan,
            completedAt: racingScan,
            outcome: .completed,
            availability: .available,
            images: [observation]
        ))
        await #expect(throws: ServiceError.self) {
            _ = try await store.commitLibrarySourceObservationReconciliation(
                request,
                commandID: UUID(),
                observationFingerprintSHA256: fingerprint,
                contentSHA256: String(repeating: "c", count: 64),
                verifiedByteCount: observation.byteCount,
                verifiedAt: racingScan.addingTimeInterval(1)
            )
        }
        #expect(try await store.listLibrarySources().first?.revision == 3)
        #expect((try await store.load()).revision == 0)
        #expect(
            (try await store.listDiscoveredLibraryImages(sourceID: source.id)).first?.identity == nil
        )
    }

    @Test("stale bookmarks become explicit failed availability without enumeration")
    func staleBookmarkState() async throws {
        let scanner = LibrarySourceScanner(resolver: FailingSourceResolver(error: .staleBookmark))
        let result = try await scanner.scan(sourceFixture(name: "Stale"))
        #expect(result.outcome == .failed)
        #expect(result.availability == .staleBookmark)
        #expect(result.bookmarkWasStale)
        #expect(result.images.isEmpty)
        #expect(result.errorCode == "staleBookmark")
    }

    @Test("Ask Every Time and released sources fail closed before resolver access")
    func sourceAuthorizationPoliciesFailClosed() async throws {
        let root = try makeSourceTestDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let counter = AccessCounter()
        let scanner = LibrarySourceScanner(
            resolver: FixedSourceResolver(
                root: root,
                counter: counter
            )
        )
        var ask = sourceFixture(name: "Ask")
        ask.accessPolicy = .askEveryTime
        let automatic = try await scanner.scan(ask)
        #expect(automatic.errorCode == "authorizationRequired")
        #expect(counter.closeCount == 0)

        let oneTime = try await scanner.scan(ask, permitOneTimeAuthorization: true)
        #expect(oneTime.outcome == .completed)
        #expect(counter.closeCount == 1)

        var released = sourceFixture(name: "Released")
        released.isAccessReleased = true
        released.isEnabled = false
        released.availability = .permissionDenied
        let releasedResult = try await scanner.scan(released)
        #expect(releasedResult.errorCode == "accessReleased")
        #expect(counter.closeCount == 1)
    }

    @Test("a resolved folder on a different volume fails closed before enumeration")
    func mismatchedResolvedVolumeFailsClosed() async throws {
        let root = try makeSourceTestDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("must not be enumerated".utf8).write(to: root.appendingPathComponent("blocked.iso"))

        var source = sourceFixture(name: "Moved")
        source.volumeIdentifierHint = "authorized-volume"
        let counter = AccessCounter()
        let scanner = LibrarySourceScanner(
            resolver: FixedSourceResolver(
                root: root,
                counter: counter,
                resolvedVolumeIdentifier: "different-volume"
            )
        )

        let result = try await scanner.scan(source)
        #expect(result.outcome == .failed)
        #expect(result.availability == .volumeMissing)
        #expect(result.errorCode == "volumeIdentityMismatch")
        #expect(result.images.isEmpty)
        #expect(counter.closeCount == 1)
    }

    @Test("the production bookmark resolver reopens a real folder for a read-only scan")
    func foundationResolverReopensRealFolder() async throws {
        let root = try makeSourceTestDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let iso = root.appendingPathComponent("Reference.iso")
        let originalBytes = Data("security-scoped-reference".utf8)
        try originalBytes.write(to: iso)
        let bookmark = try root.bookmarkData(
            options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
            includingResourceValuesForKeys: [.volumeIdentifierKey],
            relativeTo: nil
        )
        let volumeHint = try root.resourceValues(forKeys: [.volumeIdentifierKey])
            .volumeIdentifier
            .map { String(describing: $0) }
        let source = LibrarySource(
            name: "Reference",
            bookmarkData: bookmark,
            folderDisplayHint: "Reference",
            volumeIdentifierHint: volumeHint
        )

        let result = try await LibrarySourceScanner(
            resolver: FoundationLibrarySourceAccessResolver()
        ).scan(source)

        #expect(result.outcome == .completed)
        #expect(result.availability == .available)
        #expect(result.images.map(\.relativePath) == ["Reference.iso"])
        #expect(try Data(contentsOf: iso) == originalBytes)
    }

    @Test("derived source cache is helper-owned, rebuildable, and safely prunable")
    func derivedSourceCacheCreationAndPrune() async throws {
        let parent = try makeSourceTestDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let libraryRoot = parent.appendingPathComponent("Library", isDirectory: true)
        let sourceRoot = parent.appendingPathComponent("Reference", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceRoot, withIntermediateDirectories: true)
        let sourceBytes = Data("user-owned-source-bytes".utf8)
        let sourceFile = sourceRoot.appendingPathComponent("Ubuntu.iso")
        try sourceBytes.write(to: sourceFile)

        let source = sourceFixture(name: "Reference")
        let library = try ManagedLibrary(root: libraryRoot, mounter: nil)
        try await library.upsertLibrarySource(source)
        let scan = LibrarySourceScanResult(
            sourceID: source.id,
            expectedSourceRevision: source.revision,
            startedAt: Date(timeIntervalSince1970: 1_900_000_000),
            completedAt: Date(timeIntervalSince1970: 1_900_000_001),
            outcome: .completed,
            availability: .available,
            images: [discoveredFixture(sourceID: source.id, filename: "Ubuntu.iso", byteCount: Int64(sourceBytes.count))]
        )
        try await library.commitLibrarySourceScan(scan)

        let manifest = library.sourceCacheDirectory
            .appendingPathComponent(source.id.uuidString, isDirectory: true)
            .appendingPathComponent("manifest.json")
        #expect(FileManager.default.fileExists(atPath: manifest.path))
        let manifestText = String(data: try Data(contentsOf: manifest), encoding: .utf8) ?? ""
        #expect(!manifestText.contains(sourceRoot.path))
        #expect(try Data(contentsOf: sourceFile) == sourceBytes)

        let prune = try await library.pruneLibrarySourceDerivedCache(
            .init(sourceID: source.id, expectedSourceRevision: source.revision),
            commandID: UUID()
        )
        #expect(prune.cacheWasPresent)
        #expect(prune.prunedFileCount == 1)
        #expect(prune.prunedByteCount > 0)
        #expect(!FileManager.default.fileExists(atPath: manifest.path))
        #expect(try Data(contentsOf: sourceFile) == sourceBytes)

        let secondPrune = try await library.pruneLibrarySourceDerivedCache(
            .init(sourceID: source.id, expectedSourceRevision: source.revision),
            commandID: UUID()
        )
        #expect(!secondPrune.cacheWasPresent)
        #expect(secondPrune.prunedFileCount == 0)
    }

    @Test("manual scanning observes task cancellation and balances folder access")
    func scanCancellation() async throws {
        let root = try makeSourceTestDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("iso".utf8).write(to: root.appendingPathComponent("cancel.iso"))
        let counter = AccessCounter()
        let scanner = LibrarySourceScanner(resolver: FixedSourceResolver(root: root, counter: counter))
        let source = sourceFixture(name: "Cancelled")

        let task = Task { try await scanner.scan(source) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(counter.closeCount == 1)
    }
}

private struct FixedSourceResolver: LibrarySourceAccessResolving {
    let root: URL
    let counter: AccessCounter
    let resolvedVolumeIdentifier: String?

    init(root: URL, counter: AccessCounter, resolvedVolumeIdentifier: String? = nil) {
        self.root = root
        self.counter = counter
        self.resolvedVolumeIdentifier = resolvedVolumeIdentifier
    }

    func resolve(_ source: LibrarySource) throws -> ResolvedLibrarySourceAccess {
        ResolvedLibrarySourceAccess(
            rootURL: root,
            volumeIdentifierHint: resolvedVolumeIdentifier,
            endAccess: { counter.closed() }
        )
    }
}

private struct FailingSourceResolver: LibrarySourceAccessResolving {
    let error: LibrarySourceAccessError
    func resolve(_ source: LibrarySource) throws -> ResolvedLibrarySourceAccess { throw error }
}

private final class AccessCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    var closeCount: Int { lock.withLock { value } }
    func closed() { lock.withLock { value += 1 } }
}

private func sourceFixture(name: String) -> LibrarySource {
    LibrarySource(
        id: UUID(uuidString: "4CE5F567-167A-43E8-898A-91F217E205E0")!,
        name: name,
        bookmarkData: Data("opaque-bookmark".utf8),
        folderDisplayHint: "/Volumes/Install Media",
        createdAt: Date(timeIntervalSince1970: 1_700_000_000),
        updatedAt: Date(timeIntervalSince1970: 1_700_000_100)
    )
}

private func discoveredFixture(
    id: UUID = UUID(),
    sourceID: UUID,
    filename: String,
    byteCount: Int64,
    modificationDate: Date = Date(timeIntervalSince1970: 1_750_000_000)
) -> DiscoveredLibraryImage {
    DiscoveredLibraryImage(
        id: id,
        sourceID: sourceID,
        relativePath: filename,
        filename: filename,
        byteCount: byteCount,
        modificationDate: modificationDate,
        discoveredAt: Date(timeIntervalSince1970: 1_750_000_010)
    )
}

private func sourceCanonicalFixture() -> ManagedBootImage {
    let id = UUID(uuidString: "D106F6BB-B5CB-4DB3-8DF4-58DAEA6D96C5")!
    return ManagedBootImage(
        id: id,
        originalFilename: "Ubuntu.iso",
        storedFilename: "\(id.uuidString).iso",
        byteCount: 1_024,
        sha256: String(repeating: "a", count: 64),
        importedAt: Date(timeIntervalSince1970: 1_700_000_000),
        classification: ISOClassification(
            family: .ubuntu,
            displayName: "Ubuntu",
            architecture: .x86_64,
            supportedFirmware: [.bios, .uefiX64],
            requiredRelativePaths: ["casper/vmlinuz", "casper/initrd"],
            recipeID: "org.pxestudio.ubuntu.test",
            kernelArguments: ["ip=dhcp"]
        ),
        state: .ready
    )
}

private func makeSourceTestDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("PXELibrarySourceTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func executeLibrarySourceSQL(at url: URL, sql: String) throws {
    var database: OpaquePointer?
    guard sqlite3_open_v2(
        url.path,
        &database,
        SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX,
        nil
    ) == SQLITE_OK, let database else {
        if let database { sqlite3_close_v2(database) }
        throw LibrarySourceSQLTestError.openFailed
    }
    defer { sqlite3_close_v2(database) }
    guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else {
        throw LibrarySourceSQLTestError.statementFailed(String(cString: sqlite3_errmsg(database)))
    }
}

private func sqliteBlobLiteral(_ data: Data) -> String {
    "X'\(data.map { String(format: "%02x", $0) }.joined())'"
}

private enum LibrarySourceSQLTestError: Error {
    case openFailed
    case statementFailed(String)
}
