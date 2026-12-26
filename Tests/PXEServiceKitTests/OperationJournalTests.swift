import CryptoKit
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

private final class CatalogRebaseGate: @unchecked Sendable {
    private let condition = NSCondition()
    private var started = false
    private var finished = false

    func start() {
        condition.lock()
        started = true
        condition.broadcast()
        condition.unlock()
    }

    func waitUntilStarted() {
        condition.lock()
        while !started { condition.wait() }
        condition.unlock()
    }

    func signalFinished() {
        condition.lock()
        finished = true
        condition.broadcast()
        condition.unlock()
    }

    func waitUntilFinished() {
        condition.lock()
        while !finished { condition.wait() }
        condition.unlock()
    }
}

@Suite("Durable library operation journal")
struct OperationJournalTests {
    @Test("every required stage survives an atomic journal reopen")
    func stageHistoryPersistsAcrossRestart() async throws {
        let root = try operationJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let journalURL = root.appendingPathComponent("State/library-operations.json")
        let operationID = UUID()
        let imageID = UUID()
        let startedAt = Date(timeIntervalSince1970: 1_790_000_000)

        let journal = try LibraryOperationJournal(journalURL: journalURL)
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

        let reopened = try LibraryOperationJournal(journalURL: journalURL)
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
        let journal = try LibraryOperationJournal(
            journalURL: root.appendingPathComponent("State/library-operations.json")
        )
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

    @Test("a pre-hashed ISO target preserves its digest while an atomic rename preserves its inode")
    func prehashedRegularFileTarget() throws {
        let root = try operationJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let original = root.appendingPathComponent(".import-image.tmp")
        let staged = root.appendingPathComponent("Images/image.iso")
        try FileManager.default.createDirectory(
            at: staged.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let bytes = Data("pre-hashed managed ISO".utf8)
        try bytes.write(to: original)
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()

        let target = try LibraryOperationTarget.capturePrehashedRegularFile(
            role: .managedISO,
            originalURL: original,
            stagedURL: staged,
            byteCount: Int64(bytes.count),
            sha256: digest,
            imageLocationID: UUID()
        )
        #expect(target.identity.sha256 == digest)
        try FileManager.default.moveItem(at: original, to: staged)
        try target.verifyCurrentTargetMetadata(at: staged)

        // Keep the first inode live so the replacement cannot reuse it.
        try FileManager.default.moveItem(at: staged, to: original)
        try bytes.write(to: staged)
        #expect(throws: LibraryOperationJournalError.self) {
            try target.verifyCurrentTargetMetadata(at: staged)
        }
    }

    @Test("a preparation receipt must match its exact journalled managed target")
    func preparationReceiptTargetBinding() async throws {
        let root = try operationJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let operationID = UUID()
        let imageID = UUID()
        let referencedLocationID = UUID()
        let managedLocationID = UUID()
        let sourceID = UUID()
        let observationID = UUID()
        let digest = String(repeating: "a", count: 64)
        let request = ReferencedImagePreparationRequest(
            imageID: imageID,
            referencedLocationID: referencedLocationID,
            expectedCatalogRevision: 8,
            sourceID: sourceID,
            observationID: observationID,
            expectedSourceRevision: 4,
            observationFingerprintSHA256: String(repeating: "b", count: 64),
            expectedSHA256: digest,
            expectedByteCount: 4_096
        )
        let temporary = root.appendingPathComponent(".import-\(imageID.uuidString).tmp")
        let staged = root.appendingPathComponent("Images/\(imageID.uuidString).iso")
        try FileManager.default.createDirectory(
            at: staged.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(repeating: 0x5a, count: 4_096).write(to: temporary)
        let target = try LibraryOperationTarget.capturePrehashedRegularFile(
            role: .managedISO,
            originalURL: temporary,
            stagedURL: staged,
            byteCount: 4_096,
            sha256: digest,
            imageLocationID: managedLocationID
        )
        let journal = try LibraryOperationJournal(
            journalURL: root.appendingPathComponent("State/library-operations.json")
        )
        try await journal.begin(LibraryOperationRecord(
            id: operationID,
            kind: .prepareReferencedImage,
            imageID: imageID,
            sourceFilename: "source.iso",
            referencedLocationID: referencedLocationID,
            requestFingerprintSHA256: try LibraryOperationRecord.preparationRequestFingerprint(request),
            referencedImagePreparationRequest: request
        ))
        _ = try await journal.setPreparedTargets(
            operationID,
            targets: [target],
            expectedCatalogRevision: 9
        )
        _ = try await journal.transition(operationID, to: .staged)
        _ = try await journal.transition(operationID, to: .validated)
        let mismatched = ReferencedImagePreparationResult(
            commandID: operationID,
            imageID: imageID,
            referencedLocationID: referencedLocationID,
            managedLocationID: UUID(),
            sourceID: sourceID,
            observationID: observationID,
            sourceRevision: 4,
            observationFingerprintSHA256: request.observationFingerprintSHA256,
            contentSHA256: digest,
            verifiedByteCount: 4_096,
            storedFilename: staged.lastPathComponent,
            catalogRevision: 9,
            status: .actionRequired
        )

        await #expect(throws: LibraryOperationJournalError.self) {
            try await journal.transition(
                operationID,
                to: .catalogCommitted,
                catalogRevision: 9,
                referencedImagePreparationResult: mismatched
            )
        }
        #expect(await journal.record(operationID)?.stage == .validated)
    }

    @Test("invalid stage jumps and corrupt journals are rejected")
    func invalidStateIsRejected() async throws {
        let root = try operationJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let journalURL = root.appendingPathComponent("State/library-operations.json")
        let operationID = UUID()
        let journal = try LibraryOperationJournal(journalURL: journalURL)
        try await journal.begin(LibraryOperationRecord(id: operationID, kind: .importImage, imageID: UUID()))
        await #expect(throws: LibraryOperationJournalError.self) {
            try await journal.transition(operationID, to: .published)
        }

        try Data("not-json".utf8).write(to: journalURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: journalURL.path)
        #expect(throws: (any Error).self) {
            _ = try LibraryOperationJournal(journalURL: journalURL)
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
            _ = try LibraryOperationJournal(journalURL: state.appendingPathComponent("library-operations.json"))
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
        let firstMetadata = try await firstLibrary.catalogMetadataSnapshot()
        let firstSummary = try #require(firstMetadata.operations.first(where: { $0.id == operationID }))
        #expect(firstSummary.kind == .importImage)
        #expect(firstSummary.phase == .complete)
        #expect(firstSummary.imageID == first.id)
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
        #expect(try await restarted.catalogMetadataSnapshot().operations.first(where: { $0.id == operationID }) == firstSummary)
    }

    @Test("an import rebases once when another catalog mutation wins the revision")
    func importRebasesAfterConcurrentCatalogMutation() async throws {
        let parent = try operationJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let source = parent.appendingPathComponent("rebase.iso")
        try Data("catalog rebase fixture".utf8).write(to: source)
        let libraryRoot = parent.appendingPathComponent("Library", isDirectory: true)
        let databaseURL = libraryRoot.appendingPathComponent("catalog.sqlite3")
        let writerStore = CatalogStore(catalogURL: databaseURL)
        _ = try await writerStore.load()

        let externalImage = ManagedBootImage(
            id: UUID(),
            originalFilename: "concurrent.iso",
            storedFilename: "concurrent.iso",
            byteCount: 1_024,
            sha256: String(repeating: "f", count: 64),
            importedAt: Date(),
            classification: .unknown,
            state: .unsupported
        )
        let gate = CatalogRebaseGate()
        let writer = Task.detached {
            gate.waitUntilStarted()
            defer { gate.signalFinished() }
            try await writerStore.save(ImageCatalog(revision: 1, images: [externalImage]))
        }
        let library = try ManagedLibrary(
            root: libraryRoot,
            mounter: nil,
            faultInjector: { point in
                guard point == .validatedPersisted else { return }
                gate.start()
                gate.waitUntilFinished()
            }
        )
        let imported = try await library.importISO(
            from: source,
            options: ImportOptions(inspectMountedContents: false, minimumFreeSpaceReserve: 0)
        )
        _ = try await writer.value
        let catalog = try await library.catalogSnapshot()
        #expect(imported.originalFilename == "rebase.iso")
        #expect(catalog.images.contains(where: { $0.id == imported.id }))
        #expect(catalog.images.contains(where: { $0.id == externalImage.id }))
        #expect(catalog.revision == 2)
    }

    @Test("cancelling an import removes pre-commit effects and remains durably cancelled")
    func cancelledImportRollsBackBeforeCommit() async throws {
        let parent = try operationJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let source = parent.appendingPathComponent("cancel.iso")
        try Data(repeating: 0x5a, count: 8 * 1_024 * 1_024).write(to: source)
        let libraryRoot = parent.appendingPathComponent("Library", isDirectory: true)
        let operationID = UUID()
        let pause = ImportCancellationPause()
        let library = try ManagedLibrary(root: libraryRoot, mounter: nil)

        let task = Task {
            try await library.importISO(
                from: source,
                options: ImportOptions(inspectMountedContents: false, minimumFreeSpaceReserve: 0),
                operationID: operationID,
                progress: { progress in
                    guard progress.phase == .copying else { return }
                    await pause.pauseOnce()
                }
            )
        }
        await pause.waitUntilPaused()
        task.cancel()
        await pause.resume()
        await #expect(throws: CancellationError.self) {
            try await task.value
        }

        let cancelled = try #require(await library.operationRecord(operationID))
        #expect(cancelled.stage == .failed)
        #expect(cancelled.terminalDisposition == .cancelled)
        #expect(cancelled.history.map(\.stage) == [.requested, .cleanupPending, .failed])
        let legacyView = try JSONDecoder().decode(
            LegacyLibraryOperationRecord.self,
            from: JSONEncoder().encode(cancelled)
        )
        #expect(legacyView.stage == .failed)
        #expect(try await library.catalogSnapshot().images.isEmpty)
        let summary = try #require(
            try await library.catalogMetadataSnapshot().operations.first(where: { $0.id == operationID })
        )
        #expect(summary.phase == .cancelled)
        #expect(summary.failureCode == nil)
        #expect(!summary.isRetryable)
        #expect(try FileManager.default.contentsOfDirectory(
            at: libraryRoot.appendingPathComponent("Images", isDirectory: true),
            includingPropertiesForKeys: nil
        ).isEmpty)

        let restarted = try ManagedLibrary(root: libraryRoot, mounter: nil)
        _ = try await restarted.reconcileOperations()
        #expect(await restarted.operationRecord(operationID)?.terminalDisposition == .cancelled)
        #expect(try await restarted.catalogSnapshot().images.isEmpty)
    }

    @Test("reconciliation defers while an import owns the catalog mutation lane")
    func reconciliationDefersDuringActiveImport() async throws {
        let parent = try operationJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let source = parent.appendingPathComponent("concurrent-reconciliation.iso")
        try Data(repeating: 0x6b, count: 8 * 1_024 * 1_024).write(to: source)
        let libraryRoot = parent.appendingPathComponent("Library", isDirectory: true)
        let operationID = UUID()
        let pause = ImportCancellationPause()
        let library = try ManagedLibrary(root: libraryRoot, mounter: nil)

        let importTask = Task {
            try await library.importISO(
                from: source,
                options: ImportOptions(inspectMountedContents: false, minimumFreeSpaceReserve: 0),
                operationID: operationID,
                progress: { progress in
                    guard progress.phase == .copying else { return }
                    await pause.pauseOnce()
                }
            )
        }
        await pause.waitUntilPaused()

        let pending = try await library.reconcileOperations()
        #expect(pending.map(\.id) == [operationID])
        #expect(await library.operationRecord(operationID)?.stage == .requested)

        await pause.resume()
        let imported = try await importTask.value
        let storedFilename = try #require(imported.storedFilename)
        #expect(await library.operationRecord(operationID)?.stage == .complete)
        #expect(try await library.catalogSnapshot().images.map(\.id) == [imported.id])
        #expect(FileManager.default.fileExists(
            atPath: libraryRoot.appendingPathComponent("Images/\(storedFilename)").path
        ))
    }

    @Test("low capacity rejects an import before journalling or writing managed bytes")
    func lowCapacityFailsBeforeEffects() async throws {
        let parent = try operationJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let source = parent.appendingPathComponent("low-space.iso")
        try Data("capacity probe".utf8).write(to: source)
        let libraryRoot = parent.appendingPathComponent("Library", isDirectory: true)
        let operationID = UUID()
        let library = try ManagedLibrary(
            root: libraryRoot,
            mounter: nil,
            availableCapacity: { _ in 1 }
        )

        await #expect(throws: ServiceError.self) {
            try await library.importISO(
                from: source,
                options: ImportOptions(inspectMountedContents: false, minimumFreeSpaceReserve: 0),
                operationID: operationID
            )
        }

        #expect(await library.operationRecord(operationID) == nil)
        #expect(try await library.catalogSnapshot().images.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(
            at: libraryRoot.appendingPathComponent("Images", isDirectory: true),
            includingPropertiesForKeys: nil
        ).isEmpty)
    }

    @Test("an already cancelled import creates no durable operation or managed bytes")
    func cancellationBeforeAdmissionHasNoEffects() async throws {
        let parent = try operationJournalTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let source = parent.appendingPathComponent("cancel-before-admission.iso")
        try Data("cancel before admission".utf8).write(to: source)
        let libraryRoot = parent.appendingPathComponent("Library", isDirectory: true)
        let operationID = UUID()
        let pause = ImportCancellationPause()
        let library = try ManagedLibrary(root: libraryRoot, mounter: nil)

        let task = Task {
            await pause.pauseOnce()
            return try await library.importISO(
                from: source,
                options: ImportOptions(inspectMountedContents: false, minimumFreeSpaceReserve: 0),
                operationID: operationID
            )
        }
        await pause.waitUntilPaused()
        task.cancel()
        await pause.resume()

        await #expect(throws: CancellationError.self) {
            try await task.value
        }
        #expect(await library.operationRecord(operationID) == nil)
        #expect(try await library.catalogSnapshot().images.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(
            at: libraryRoot.appendingPathComponent("Images", isDirectory: true),
            includingPropertiesForKeys: nil
        ).isEmpty)
    }

    @Test("self-contained retained generations permit removal only after durable publication proof")
    func retainedGenerationCleanupRequiresProof() async throws {
        let fixture = try await operationRemovalFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let publisher = BootScriptPublisher(libraryRoot: fixture.libraryRoot)
        _ = try await publisher.publish(
            catalog: try await CatalogStore(
                catalogURL: fixture.libraryRoot.appendingPathComponent("catalog.sqlite3")
            ).load(),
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
            .appendingPathComponent(
                ".RemovalStaging/\(operationID.uuidString)/managed-\(fixture.image.id.uuidString).iso"
            )
        #expect(!FileManager.default.fileExists(atPath: fixture.iso.path))
        #expect(FileManager.default.fileExists(atPath: stagedISO.path))

        _ = try await library.reconcileOperations(publish: { _, _ in
            LibraryOperationPublicationReceipt(
                generationID: UUID(),
                payloadsAreSelfContained: false
            )
        })
        #expect(await library.operationRecord(operationID)?.stage == .publicationPending)
        #expect(FileManager.default.fileExists(atPath: stagedISO.path))

        _ = try await library.reconcileOperations(publish: { catalog, record in
            let publication = try await publisher.publish(
                catalog: catalog,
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
        #expect(await library.operationRecord(operationID)?.stage == .complete)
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
        let pending = try #require(await library.operationRecord(operationID))
        #expect(pending.stage == .publicationPending)
        #expect(pending.targets.isEmpty)

        _ = try await library.reconcileOperations(publish: { _, _ in
            throw OperationJournalTestError.publisherUnavailable
        })
        let retry = try #require(await library.operationRecord(operationID))
        #expect(retry.stage == .publicationPending)
        #expect(retry.lastFailure?.isRetriable == true)

        let generationID = UUID()
        let counters = OperationReconcileCounters()
        _ = try await library.reconcileOperations(publish: { _, _ in
            await counters.recordPublication()
            return LibraryOperationPublicationReceipt(generationID: generationID)
        })
        let completed = try #require(await library.operationRecord(operationID))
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
            stagedURL: staging,
            imageLocationID: fixture.image.id
        )
        let journal = try LibraryOperationJournal(
            journalURL: fixture.parent.appendingPathComponent("State/library-operations.json")
        )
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
        let failed = try #require(await restarted.operationRecord(operationID))
        #expect(failed.stage == .failed)
        #expect(failed.targets.map(\.imageLocationID) == [fixture.image.id])
        #expect(FileManager.default.fileExists(atPath: fixture.iso.path))
        #expect(!FileManager.default.fileExists(atPath: staging.path))

        _ = try await restarted.reconcileOperations()
        #expect(FileManager.default.fileExists(atPath: fixture.iso.path))
        #expect(await restarted.operationRecord(operationID)?.stage == .failed)
    }
}

private struct LegacyLibraryOperationRecord: Decodable {
    var stage: LibraryOperationStage
}

private enum OperationJournalTestError: Error {
    case publisherUnavailable
}

private actor OperationReconcileCounters {
    private(set) var publicationCount = 0

    func recordPublication() { publicationCount += 1 }
}

private actor ImportCancellationPause {
    private var didPause = false
    private var continuation: CheckedContinuation<Void, Never>?

    func pauseOnce() async {
        guard !didPause else { return }
        didPause = true
        await withCheckedContinuation { continuation = $0 }
    }

    func waitUntilPaused() async {
        while !didPause {
            await Task.yield()
        }
    }

    func resume() {
        continuation?.resume()
        continuation = nil
    }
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
    try await CatalogStore(catalogURL: libraryRoot.appendingPathComponent("catalog.sqlite3"))
        .save(ImageCatalog(revision: 1, images: [image]))
    return (parent, libraryRoot, image, iso)
}

private func operationJournalTemporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("PXEOperationJournalTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}
