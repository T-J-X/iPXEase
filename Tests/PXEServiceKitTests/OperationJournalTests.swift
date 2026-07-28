import Foundation
import Testing
@testable import PXEServiceKit
@testable import PXECore

@Suite("Durable library operation journal")
struct OperationJournalTests {
    @Test("every required stage survives an atomic journal reopen")
    func stageHistoryPersistsAcrossRestart() async throws {
        let root = try operationJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let journalURL = root.appendingPathComponent("State/library-operations.json")
        let store = CatalogStore(catalogURL: journalURL)
        let operationID = UUID()
        let imageID = UUID()
        let startedAt = Date(timeIntervalSince1970: 1_790_000_000)

        let journal = try LibraryOperationJournal(catalogStore: store)
        try await journal.begin(LibraryOperationRecord(
            id: operationID,
            kind: .importImage,
            imageID: imageID,
            sourceFilename: "ubuntu.iso",
            reservedCapacityBytes: 4_096,
            requestedAt: startedAt
        ))
        _ = try await journal.transition(operationID, to: .staged, at: startedAt.addingTimeInterval(1))
        _ = try await journal.transition(operationID, to: .validated, at: startedAt.addingTimeInterval(2))
        _ = try await journal.transition(
            operationID,
            to: .catalogCommitted,
            at: startedAt.addingTimeInterval(3),
            catalogRevision: 7
        )
        _ = try await journal.transition(operationID, to: .publicationPending, at: startedAt.addingTimeInterval(4))
        _ = try await journal.transition(operationID, to: .published, at: startedAt.addingTimeInterval(5))
        _ = try await journal.transition(operationID, to: .cleanupPending, at: startedAt.addingTimeInterval(6))
        _ = try await journal.transition(operationID, to: .complete, at: startedAt.addingTimeInterval(7))

        let failedID = UUID()
        try await journal.begin(LibraryOperationRecord(
            id: failedID,
            kind: .removeImage,
            imageID: imageID,
            requestedAt: startedAt
        ))
        _ = try await journal.recordFailure(
            failedID,
            message: "pre-commit validation failed",
            at: startedAt.addingTimeInterval(1)
        )

        let reopenedStore = CatalogStore(catalogURL: journalURL)
        let reopened = try LibraryOperationJournal(catalogStore: reopenedStore)
        let completed = try #require(await reopened.record(operationID))
        #expect(completed.stage == .complete)
        #expect(completed.catalogRevision == 7)
        #expect(completed.history.map(\.stage) == [
            .requested, .staged, .validated, .catalogCommitted,
            .publicationPending, .published, .cleanupPending, .complete,
        ])
        let failed = try #require(await reopened.record(failedID))
        #expect(failed.stage == .failed)
        #expect(failed.lastFailure?.message == "pre-commit validation failed")

        let permissions = try FileManager.default.attributesOfItem(atPath: journalURL.path)[.posixPermissions] as? NSNumber
        #expect(permissions?.intValue == 0o600)
    }

    @Test("post-commit failures remain truthful and retryable")
    func postCommitFailureDoesNotBecomeGenericFailure() async throws {
        let root = try operationJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let operationID = UUID()
        let store = CatalogStore(catalogURL: root.appendingPathComponent("State/library-operations.json"))
        let journal = try LibraryOperationJournal(catalogStore: store)
        try await journal.begin(LibraryOperationRecord(
            id: operationID,
            kind: .removeImage,
            imageID: UUID()
        ))
        _ = try await journal.transition(operationID, to: .staged)
        _ = try await journal.transition(operationID, to: .validated)
        _ = try await journal.transition(operationID, to: .catalogCommitted, catalogRevision: 12)
        _ = try await journal.transition(operationID, to: .publicationPending)

        let outcome = try await journal.recordFailure(operationID, message: "publisher unavailable")
        #expect(outcome.stage == .publicationPending)
        #expect(outcome.lastFailure?.isRetriable == true)
        #expect(outcome.catalogRevision == 12)

        await #expect(throws: LibraryOperationJournalError.self) {
            try await journal.transition(operationID, to: .failed)
        }
    }

    @Test("destructive retry verifies exact inode and digest")
    func exactDestructiveTargetIdentity() throws {
        let root = try operationJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let original = root.appendingPathComponent("Images/source.iso")
        let staged = root.appendingPathComponent(".RemovalStaging/op/managed.iso")
        try FileManager.default.createDirectory(at: original.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: staged.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("original bytes".utf8).write(to: original)

        let target = try LibraryOperationTarget.capture(
            role: .managedISO,
            originalURL: original,
            stagedURL: staged
        )
        try FileManager.default.moveItem(at: original, to: staged)
        try target.verifyCurrentTarget(at: staged)

        try Data("replacement bytes".utf8).write(to: staged)
        #expect(throws: LibraryOperationJournalError.self) {
            try target.verifyCurrentTarget(at: staged)
        }
    }

    @Test("invalid stage jumps and corrupt journals are rejected")
    func invalidStateIsRejected() async throws {
        let root = try operationJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let journalURL = root.appendingPathComponent("State/library-operations.json")
        let store = CatalogStore(catalogURL: journalURL)
        let operationID = UUID()
        let journal = try LibraryOperationJournal(catalogStore: store)
        try await journal.begin(LibraryOperationRecord(id: operationID, kind: .importImage, imageID: UUID()))
        await #expect(throws: LibraryOperationJournalError.self) {
            try await journal.transition(operationID, to: .published)
        }

        try Data("not-json".utf8).write(to: journalURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: journalURL.path)
        #expect(throws: (any Error).self) {
            _ = try LibraryOperationJournal(catalogStore: CatalogStore(catalogURL: journalURL))
        }
    }

    @Test("an owner-uncontrolled State directory is rejected before journal use")
    func hostileStateDirectoryIsRejected() throws {
        let root = try operationJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let state = root.appendingPathComponent("State", isDirectory: true)
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: state.path)

        #expect(throws: LibraryOperationJournalError.self) {
            _ = try LibraryOperationJournal(catalogStore: CatalogStore(catalogURL: state.appendingPathComponent("library-operations.json")))
        }
    }

    @Test("a restarted import command adopts its durable image identity")
    func importCommandReplayAfterRestart() async throws {
        let parent = try operationJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let source = parent.appendingPathComponent("replay.iso")
        try Data("durable replay iso".utf8).write(to: source)
        let libraryRoot = parent.appendingPathComponent("Library", isDirectory: true)
        let operationID = UUID()
        let options = ImportOptions(inspectMountedContents: false, minimumFreeSpaceReserve: 0)

        let firstLibrary = try ManagedLibrary(root: libraryRoot, mounter: nil)
        let first = try await firstLibrary.importISO(
            from: source,
            options: options,
            operationID: operationID
        )
        let firstRecord = try #require(await firstLibrary.operationRecord(operationID))
        #expect(firstRecord.lastFailure == nil)
        #expect(firstRecord.stage == .complete)
        #expect(!FileManager.default.fileExists(
            atPath: libraryRoot.appendingPathComponent(".ImportStaging/\(operationID.uuidString)").path
        ))

        let restarted = try ManagedLibrary(root: libraryRoot, mounter: nil)
        let replayed = try await restarted.importISO(
            from: source,
            options: options,
            operationID: operationID
        )
        #expect(replayed.id == first.id)
        #expect(try await restarted.catalogSnapshot().images.map(\.id) == [first.id])
    }

    @Test("self-contained retained generations permit removal only after durable publication proof")
    func retainedGenerationCleanupRequiresProof() async throws {
        let fixture = try await operationRemovalFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let publisher = BootScriptPublisher(libraryRoot: fixture.libraryRoot)
        _ = try await publisher.publish(
            catalog: try await ManagedLibrary(root: fixture.libraryRoot, mounter: nil).catalogSnapshot().legacyCatalog(),
            serverAddress: "192.0.2.1",
            httpPort: 8080
        )
        let library = try ManagedLibrary(root: fixture.libraryRoot, mounter: nil)
        let preflight = try await library.preflightRemoval(
            .init(
                imageID: fixture.image.id,
                targets: [.catalogRecord, .managedISOCopy, .extractedAssets]
            ),
            activeWorkCount: 0
        )

        #expect(preflight.canExecute)
        let operationID = UUID()
        _ = try await library.executeRemoval(
            confirmationToken: try #require(preflight.confirmationToken),
            operationID: operationID,
            activeWorkCount: 0,
            publicationRequired: true
        )
        let stagedISO = fixture.libraryRoot
            .appendingPathComponent(".RemovalStaging/\(operationID.uuidString)/managed.iso")
        #expect(!FileManager.default.fileExists(atPath: fixture.iso.path))
        #expect(FileManager.default.fileExists(atPath: stagedISO.path))

        _ = try await library.reconcileOperations(publish: { _, _ in
            LibraryOperationPublicationReceipt(
                generationID: UUID(),
                payloadsAreSelfContained: false
            )
        })
        #expect(try await library.operationRecord(operationID)?.stage == .publicationPending)
        #expect(FileManager.default.fileExists(atPath: stagedISO.path))

        _ = try await library.reconcileOperations(publish: { catalog, record in
            let publication = try await publisher.publish(
                catalog: catalog.legacyCatalog(),
                serverAddress: "192.0.2.1",
                httpPort: 8080,
                operationID: record.id
            )
            return LibraryOperationPublicationReceipt(
                generationID: publication.generationID,
                previousGenerationID: publication.previousGenerationID,
                payloadsAreSelfContained: publication.payloadsAreSelfContained
            )
        })
        #expect(try await library.operationRecord(operationID)?.stage == .complete)
        #expect(!FileManager.default.fileExists(atPath: stagedISO.path))
    }

    @Test("metadata commit resumes publication once and never becomes a generic failure")
    func metadataPublicationReconciliationIsIdempotent() async throws {
        let fixture = try await operationRemovalFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let assets = fixture.libraryRoot.appendingPathComponent("Assets/\(fixture.image.id.uuidString)")
        try FileManager.default.removeItem(at: fixture.iso)
        try FileManager.default.removeItem(at: assets)
        let operationID = UUID()
        let library = try ManagedLibrary(root: fixture.libraryRoot, mounter: nil)
        let preflight = try await library.preflightRemoval(
            .init(imageID: fixture.image.id, targets: [.catalogRecord]),
            activeWorkCount: 0
        )
        _ = try await library.executeRemoval(
            confirmationToken: try #require(preflight.confirmationToken),
            operationID: operationID,
            activeWorkCount: 0,
            publicationRequired: true
        )

        #expect(try await library.catalogSnapshot().images.isEmpty)
        let pending = try #require(try await library.operationRecord(operationID))
        #expect(pending.stage == .publicationPending)
        #expect(pending.targets.isEmpty)

        _ = try await library.reconcileOperations(publish: { _, _ in
            throw OperationJournalTestError.publisherUnavailable
        })
        let retry = try #require(try await library.operationRecord(operationID))
        #expect(retry.stage == .publicationPending)
        #expect(retry.lastFailure?.isRetriable == true)

        let generationID = UUID()
        let counters = OperationReconcileCounters()
        _ = try await library.reconcileOperations(publish: { _, _ in
            await counters.recordPublication()
            return LibraryOperationPublicationReceipt(generationID: generationID)
        })
        let completed = try #require(try await library.operationRecord(operationID))
        #expect(completed.stage == .complete)
        #expect(completed.publicationReceipt?.generationID == generationID)
        #expect(await counters.publicationCount == 1)

        let restarted = try ManagedLibrary(root: fixture.libraryRoot, mounter: nil)
        _ = try await restarted.reconcileOperations(publish: { _, _ in
            await counters.recordPublication()
            return LibraryOperationPublicationReceipt(generationID: UUID())
        })
        #expect(await counters.publicationCount == 1)
    }

    @Test("startup restores an interrupted pre-commit removal exactly once")
    func preCommitRemovalRestoresOnRestart() async throws {
        let fixture = try await operationRemovalFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let operationID = UUID()
        let staging = fixture.libraryRoot
            .appendingPathComponent(".RemovalStaging/\(operationID.uuidString)/managed.iso")
        try FileManager.default.createDirectory(at: staging.deletingLastPathComponent(), withIntermediateDirectories: true)
        let target = try LibraryOperationTarget.capture(
            role: .managedISO,
            originalURL: fixture.iso,
            stagedURL: staging
        )
        let store = CatalogStore(catalogURL: fixture.libraryRoot.appendingPathComponent("catalog.sqlite3"))
        let journal = try LibraryOperationJournal(catalogStore: store)
        try await journal.begin(LibraryOperationRecord(
            id: operationID,
            kind: .removeImage,
            imageID: fixture.image.id,
            targets: [target],
            publicationRequired: true,
            catalogRecordRemovalRequested: true,
            expectedCatalogRevision: 2
        ))
        try FileManager.default.moveItem(at: fixture.iso, to: staging)
        _ = try await journal.transition(operationID, to: .staged)

        let restarted = try ManagedLibrary(root: fixture.libraryRoot, mounter: nil)
        _ = try await restarted.reconcileOperations()
        let failed = try #require(try await restarted.operationRecord(operationID))
        #expect(failed.stage == .failed)
        #expect(FileManager.default.fileExists(atPath: fixture.iso.path))
        #expect(!FileManager.default.fileExists(atPath: staging.path))

        _ = try await restarted.reconcileOperations()
        #expect(FileManager.default.fileExists(atPath: fixture.iso.path))
        #expect(try await restarted.operationRecord(operationID)?.stage == .failed)
    }
}

private enum OperationJournalTestError: Error {
    case publisherUnavailable
}

private actor OperationReconcileCounters {
    private(set) var publicationCount = 0

    func recordPublication() { publicationCount += 1 }
}

private func operationRemovalFixture() async throws -> (
    parent: URL,
    libraryRoot: URL,
    image: ManagedBootImage,
    iso: URL
) {
    let parent = try operationJournalTemporaryDirectory()
    let libraryRoot = parent.appendingPathComponent("Library", isDirectory: true)
    let imageID = UUID()
    let isoData = Data("journalled iso".utf8)
    let iso = libraryRoot.appendingPathComponent("Images/\(imageID.uuidString).iso")
    let assets = libraryRoot.appendingPathComponent("Assets/\(imageID.uuidString)/boot/kernel")
    try FileManager.default.createDirectory(at: iso.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: assets.deletingLastPathComponent(), withIntermediateDirectories: true)
    try isoData.write(to: iso)
    try Data("kernel".utf8).write(to: assets)
    let image = ManagedBootImage(
        id: imageID,
        originalFilename: "journalled.iso",
        storedFilename: iso.lastPathComponent,
        byteCount: Int64(isoData.count),
        sha256: try LibraryOperationTarget.capture(
            role: .managedISO,
            originalURL: iso,
            stagedURL: iso
        ).identity.sha256,
        importedAt: Date(),
        classification: .unknown,
        state: .unsupported
    )
    let store = CatalogStore(catalogURL: libraryRoot.appendingPathComponent("catalog.sqlite3"))
    let canonical = CanonicalImage(
        id: image.id,
        contentSHA256: image.sha256,
        byteCount: image.byteCount,
        displayName: image.classification.displayName,
        classification: OperatingSystemDescriptor(family: .ubuntu, name: "Ubuntu", release: "24.04.2", architecture: .x86_64),
        state: BootImageStatus(rawValue: image.state.rawValue) ?? .ready,
        statusMessage: nil,
        importedAt: image.importedAt,
        updatedAt: image.importedAt,
        locations: []
    )
    try await store.saveCanonicalImage(canonical)
    let location = ImageLocation(
        id: UUID(), canonicalImageID: image.id, ownership: .managed, relativePath: "Images/\(image.storedFilename)",
        bookmarkData: nil, bookmarkSHA256: nil, volumeIdentifierHint: nil, isAvailable: true, verifiedAt: image.importedAt, createdAt: image.importedAt
    )
    try await store.addLocation(location)
    return (parent, libraryRoot, image, iso)
}

private func operationJournalTemporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("PXEOperationJournalTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}
