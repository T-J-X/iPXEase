import CryptoKit
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Managed Windows same-ID reinspection")
struct ManagedLibraryWindowsReinspectionTests {
    @Test("Reinspection prepares an existing image and preserves its source, identity and profile links")
    func preparesExistingIdentity() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let seeded = try await seed(fixture)
        let operationID = UUID()
        let prepared = try await seeded.library.reinspectManagedWindowsImage(
            imageID: seeded.image.id, expectedCatalogRevision: seeded.revision, operationID: operationID
        )
        #expect(prepared.id == seeded.image.id)
        #expect(prepared.importedAt == seeded.image.importedAt)
        #expect(prepared.originalFilename == seeded.image.originalFilename)
        #expect(prepared.storedFilename == seeded.image.storedFilename)
        #expect(prepared.sha256 == seeded.image.sha256)
        #expect(prepared.byteCount == seeded.image.byteCount)
        #expect(prepared.state == .ready)
        #expect(prepared.classification.windowsMedia?.build == 26_300)
        #expect(prepared.classification.windowsMedia?.servicingBuild == 9_457)
        #expect(prepared.classification.recipeID == "org.pxestudio.windows.x64")
        #expect(prepared.extractedAssetIntegrity?.count == 3)
        #expect(try Data(contentsOf: fixture.managedSource(seeded.image)) == fixture.sourceBytes)
        #expect(try Data(contentsOf: fixture.source) == fixture.sourceBytes)
        #expect(await fixture.mounter.mountCount == 1)
        #expect(await fixture.mounter.unmountCount == 1)
        let metadata = try await seeded.library.catalogMetadataSnapshot()
        #expect(metadata.profiles == [seeded.profile])
        let record = try #require(await seeded.library.operationRecords().first(where: { $0.id == operationID }))
        #expect(record.stage == .complete)
        #expect(record.targets.count == 1)
        #expect(record.targets.allSatisfy { $0.role == .extractedAssets })
        #expect(record.managedWindowsReinspection?.source.originalPath == fixture.managedSource(seeded.image).path)
        #expect(record.managedWindowsReinspection?.inspectionSHA256?.count == 64)
        #expect(record.managedWindowsReinspection?.assetIntegritySHA256?.count == 64)
        #expect(record.reservedCapacityBytes >= 10 * 1_024 * 1_024 * 1_024)
        let reopened = try fixture.makeLibrary()
        let persistent = try #require(try await reopened.catalogSnapshot().images.first)
        #expect(persistent.id == prepared.id)
        #expect(persistent.state == .ready)
        #expect(persistent.classification == prepared.classification)
        let recoveredMetadata = try await reopened.catalogMetadataSnapshot()
        #expect(recoveredMetadata.profiles == [seeded.profile])
        let operation = try #require(recoveredMetadata.operations.first(where: { $0.id == operationID }))
        #expect(operation.phase == .complete)
        #expect(!operation.isRetryable)
        try operation.validateForPersistence()
        let replay = try await reopened.reinspectManagedWindowsImage(
            imageID: seeded.image.id, expectedCatalogRevision: seeded.revision, operationID: operationID
        )
        #expect(replay.id == prepared.id)
        #expect(await fixture.mounter.mountCount == 1)
    }

    @Test("A stale revision is rejected before inspection or journal mutation")
    func rejectsStaleRevision() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let seeded = try await seed(fixture)
        await #expect(throws: (any Error).self) {
            try await seeded.library.reinspectManagedWindowsImage(
                imageID: seeded.image.id, expectedCatalogRevision: seeded.revision - 1
            )
        }
        #expect(await fixture.mounter.mountCount == 0)
        #expect(await seeded.library.operationRecords().isEmpty)
        let persistedImages = try await CatalogStore(catalogURL: fixture.catalogURL).load().images
        #expect(persistedImages == [seeded.image])
    }

    @Test("Unsupported media keeps the original catalog record and source, without partial boot files")
    func missingSetupPreservesOriginal() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let seeded = try await seed(fixture)
        try FileManager.default.removeItem(at: fixture.media("sources/setuphost.exe"))
        await #expect(throws: (any Error).self) {
            try await seeded.library.reinspectManagedWindowsImage(
                imageID: seeded.image.id, expectedCatalogRevision: seeded.revision
            )
        }
        let persistedImages = try await CatalogStore(catalogURL: fixture.catalogURL).load().images
        #expect(persistedImages == [seeded.image])
        #expect(try Data(contentsOf: fixture.managedSource(seeded.image)) == fixture.sourceBytes)
        #expect(!FileManager.default.fileExists(atPath: fixture.assets(seeded.image.id).path))
        #expect(await fixture.mounter.unmountCount == 1)
        #expect(await seeded.library.operationRecords().first?.stage == .failed)
    }

    @Test("Changed source bytes and existing extraction destinations fail without inspection",
          arguments: [RejectedSource.changedBytes, .symbolicLink, .existingAssets])
    func refusesUnsafeOrAlreadyPreparedSource(reason: RejectedSource) async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let seeded = try await seed(fixture)
        let managedSource = fixture.managedSource(seeded.image)
        switch reason {
        case .changedBytes:
            try Data(repeating: 0x55, count: fixture.sourceBytes.count).write(to: managedSource)
        case .symbolicLink:
            try FileManager.default.removeItem(at: managedSource)
            try FileManager.default.createSymbolicLink(at: managedSource, withDestinationURL: fixture.source)
        case .existingAssets:
            try FileManager.default.createDirectory(at: fixture.assets(seeded.image.id), withIntermediateDirectories: false,
                                                   attributes: [.posixPermissions: 0o700])
            try Data("existing boot files".utf8).write(to: fixture.assets(seeded.image.id).appendingPathComponent("retained"))
        }
        await #expect(throws: (any Error).self) {
            try await seeded.library.reinspectManagedWindowsImage(imageID: seeded.image.id, expectedCatalogRevision: seeded.revision)
        }
        #expect(await fixture.mounter.mountCount == 0)
        #expect(await seeded.library.operationRecords().isEmpty)
        #expect(try Data(contentsOf: fixture.source) == fixture.sourceBytes)
        let persistedImages = try await CatalogStore(catalogURL: fixture.catalogURL).load().images
        #expect(persistedImages == [seeded.image])
        if reason == .existingAssets {
            #expect(try Data(contentsOf: fixture.assets(seeded.image.id).appendingPathComponent("retained")) == Data("existing boot files".utf8))
        }
    }

    @Test("Preparation retains the production ten-GiB reserve even with default import options")
    func rejectsInsufficientReserve() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let seeded = try await seed(fixture)
        let lowCapacityLibrary = try fixture.makeLibrary(capacity: 9 * 1_024 * 1_024 * 1_024)
        await #expect(throws: (any Error).self) {
            try await lowCapacityLibrary.reinspectManagedWindowsImage(imageID: seeded.image.id, expectedCatalogRevision: seeded.revision)
        }
        #expect(await fixture.mounter.mountCount == 0)
        #expect(await lowCapacityLibrary.operationRecords().isEmpty)
        #expect(try Data(contentsOf: fixture.managedSource(seeded.image)) == fixture.sourceBytes)
    }

    @Test("A concurrent profile edit wins the revision conflict and only uncommitted boot files are removed")
    func retainsConcurrentCatalogEdit() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let seeded = try await seed(fixture)
        let store = CatalogStore(catalogURL: fixture.catalogURL)
        let added = BootProfile(name: "Concurrent draft", imageID: seeded.image.id, isEnabled: false, allowedFirmware: [.uefiX64])
        await #expect(throws: (any Error).self) {
            try await seeded.library.reinspectManagedWindowsImage(
                imageID: seeded.image.id, expectedCatalogRevision: seeded.revision,
                progress: { update in
                    if update.phase == .cataloging { _ = try? await store.applyCatalogMetadataMutation(.upsertProfile(added)) }
                }
            )
        }
        let persistedImages = try await store.load().images
        #expect(persistedImages == [seeded.image])
        let profiles = try await store.catalogMetadataSnapshot().profiles
        #expect(Set(profiles.map(\.id)) == Set([seeded.profile.id, added.id]))
        #expect(!FileManager.default.fileExists(atPath: fixture.assets(seeded.image.id).path))
        #expect(try Data(contentsOf: fixture.managedSource(seeded.image)) == fixture.sourceBytes)
        #expect(await seeded.library.operationRecords().first?.stage == .failed)
    }

    @Test("Cancellation after moving boot files rolls back only those files")
    func cancellationPreservesISOAndLinks() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let seeded = try await seed(fixture, faultInjector: { point in
            if point == .importAssetsMoved { throw CancellationError() }
        })
        let operationID = UUID()
        await #expect(throws: CancellationError.self) {
            try await seeded.library.reinspectManagedWindowsImage(
                imageID: seeded.image.id, expectedCatalogRevision: seeded.revision, operationID: operationID
            )
        }
        let persistedImages = try await CatalogStore(catalogURL: fixture.catalogURL).load().images
        #expect(persistedImages == [seeded.image])
        let retainedProfiles = try await seeded.library.catalogMetadataSnapshot().profiles
        #expect(retainedProfiles == [seeded.profile])
        #expect(try Data(contentsOf: fixture.managedSource(seeded.image)) == fixture.sourceBytes)
        #expect(!FileManager.default.fileExists(atPath: fixture.assets(seeded.image.id).path))
        let receipt = try #require(await seeded.library.operationRecords().first)
        #expect(receipt.stage == .failed)
        #expect(receipt.terminalDisposition == .cancelled)
        #expect(receipt.catalogRevision == nil)
    }

    @Test("An interrupted durable catalog save is adopted, and restart preserves committed boot files",
          arguments: [ManagedLibraryFaultPoint.catalogSaved, .catalogCommittedPersisted])
    func adoptsCommittedResult(point: ManagedLibraryFaultPoint) async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let seeded = try await seed(fixture, faultInjector: { current in
            if current == point { throw TestFault.interrupted }
        })
        let result = try await seeded.library.reinspectManagedWindowsImage(
            imageID: seeded.image.id, expectedCatalogRevision: seeded.revision
        )
        #expect(result.id == seeded.image.id)
        #expect(result.state == .ready)
        #expect(await seeded.library.operationRecords(includeTerminal: false).count == 1)
        let reopened = try fixture.makeLibrary()
        _ = try await reopened.catalogSnapshot()
        #expect(await reopened.operationRecords(includeTerminal: false).isEmpty)
        #expect(FileManager.default.fileExists(atPath: fixture.assets(result.id).path))
        #expect(try Data(contentsOf: fixture.managedSource(result)) == fixture.sourceBytes)
        let retainedProfiles = try await reopened.catalogMetadataSnapshot().profiles
        #expect(retainedProfiles == [seeded.profile])
    }

    @Test("Existing image presence cannot prove commit, and conflicting preparation evidence pauses recovery",
          arguments: [false, true])
    func existingRecordDoesNotProveCommit(conflictingPreparation: Bool) async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let seeded = try await seed(fixture)
        let operationID = UUID()
        let staging = fixture.libraryRoot.appendingPathComponent(".ImportStaging/\(operationID.uuidString)/assets", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        try Data("uncommitted boot files".utf8).write(to: staging.appendingPathComponent("boot.wim"))
        let source = try LibraryOperationTarget.capture(
            role: .managedISO, originalURL: fixture.managedSource(seeded.image), stagedURL: fixture.managedSource(seeded.image)
        )
        let assetTarget = try LibraryOperationTarget.capture(
            role: .extractedAssets, originalURL: staging, stagedURL: fixture.assets(seeded.image.id)
        )
        let journal = try LibraryOperationJournal(journalURL: fixture.parent.appendingPathComponent("State/library-operations.json"))
        try await journal.begin(LibraryOperationRecord(
            id: operationID, kind: .reinspectManagedWindowsImage, imageID: seeded.image.id,
            managedWindowsReinspection: ManagedWindowsReinspectionJournalBinding(source: source, requestedCatalogRevision: seeded.revision),
            workingPaths: [staging.deletingLastPathComponent().path],
            expectedCatalogRevision: seeded.revision + 1
        ))
        _ = try await journal.transition(operationID, to: .staged)
        _ = try await journal.setPreparedTargets(operationID, targets: [assetTarget])
        try FileManager.default.moveItem(at: staging, to: fixture.assets(seeded.image.id))
        _ = try await journal.recordManagedWindowsReinspectionEvidence(
            operationID, inspectionSHA256: String(repeating: "a", count: 64),
            assetIntegritySHA256: String(repeating: "b", count: 64)
        )
        _ = try await journal.transition(operationID, to: .validated)
        let store = CatalogStore(catalogURL: fixture.catalogURL)
        var unchanged = try await store.load()
        unchanged.revision += 1
        if conflictingPreparation { unchanged.images[0].classification.recipeID = "operator.selected.recipe" }
        try await store.save(unchanged)
        let reopened = try fixture.makeLibrary()
        _ = try await reopened.reconcileOperations()
        #expect(try await store.load().images == unchanged.images)
        #expect(FileManager.default.fileExists(atPath: fixture.assets(seeded.image.id).path) == conflictingPreparation)
        #expect(try Data(contentsOf: fixture.managedSource(seeded.image)) == fixture.sourceBytes)
        #expect(await reopened.operationRecords().first?.stage == (conflictingPreparation ? .validated : .failed))
        let recoveredMetadata = try await reopened.catalogMetadataSnapshot()
        #expect(recoveredMetadata.profiles == [seeded.profile])
        let operation = try #require(recoveredMetadata.operations.first(where: { $0.id == operationID }))
        #expect(operation.phase == (conflictingPreparation ? .awaitingAction : .failed))
        #expect(operation.isRetryable == conflictingPreparation)
        try operation.validateForPersistence()
    }

    @Test("Ready legacy metadata gains boot-version facts without replacing source, assets or profile links")
    func refreshesReadyMetadataWithoutCopyingFiles() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let seeded = try await seedReadyWithLegacyBootMetadata(fixture)
        let operationID = UUID()
        let sourceIdentity = try captureIdentity(at: fixture.managedSource(seeded.image))
        let assetIdentity = try captureIdentity(at: fixture.assets(seeded.image.id))
        let result = try await seeded.library.reinspectManagedWindowsImage(
            imageID: seeded.image.id, expectedCatalogRevision: seeded.revision, operationID: operationID
        )
        #expect(result.id == seeded.image.id)
        #expect(result.originalFilename == seeded.image.originalFilename)
        #expect(result.storedFilename == seeded.image.storedFilename)
        #expect(result.importedAt == seeded.image.importedAt)
        #expect(result.sourceIntegrity == seeded.image.sourceIntegrity)
        #expect(result.extractedAssetIntegrity == seeded.image.extractedAssetIntegrity)
        #expect(result.classification.displayName == seeded.image.classification.displayName)
        #expect(result.classification.windowsMedia?.build == 26_300)
        #expect(result.classification.windowsMedia?.bootBuild == 26_100)
        #expect(result.classification.windowsMedia?.bootServicingBuild == 9_457)
        #expect(result.state == .ready)
        #expect(WindowsMediaQualificationResolver.resolve(image: result) != nil)
        #expect(try captureIdentity(at: fixture.managedSource(result)) == sourceIdentity)
        #expect(try captureIdentity(at: fixture.assets(result.id)) == assetIdentity)
        let record = try #require(await seeded.library.operationRecords().first(where: { $0.id == operationID }))
        #expect(record.stage == .complete)
        #expect(record.targets.isEmpty)
        #expect(record.workingPaths.isEmpty)
        #expect(record.managedWindowsReinspection?.metadataRefresh == true)
        #expect(record.managedWindowsReinspection?.preservedAssets?.identity == assetIdentity)
        #expect(record.managedWindowsReinspection?.originalInspectionSHA256 != record.managedWindowsReinspection?.inspectionSHA256)
        #expect(record.managedWindowsReinspection?.originalAssetIntegritySHA256 == record.managedWindowsReinspection?.assetIntegritySHA256)
        let reopened = try fixture.makeLibrary()
        let persistent = try #require(try await reopened.catalogSnapshot().images.first)
        #expect(persistent == result)
        #expect(try await reopened.catalogMetadataSnapshot().profiles == [seeded.profile])
        let replay = try await reopened.reinspectManagedWindowsImage(
            imageID: seeded.image.id, expectedCatalogRevision: seeded.revision, operationID: operationID
        )
        #expect(replay == result)
        #expect(await fixture.mounter.mountCount == 2)
        #expect(await fixture.mounter.unmountCount == 2)
        #expect(!FileManager.default.fileExists(atPath: fixture.libraryRoot.appendingPathComponent(".ImportStaging/\(operationID.uuidString)").path))
    }

    @Test("Ready refresh cancellation and unsupported source preserve the original Ready record and existing files",
          arguments: [ReadyRefreshFailure.cancel, .missingSetup, .damagedPreparedAsset, .changedMountedBootStream])
    func readyRefreshFailurePreservesOriginal(reason: ReadyRefreshFailure) async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let seeded = try await seedReadyWithLegacyBootMetadata(fixture)
        if reason == .missingSetup { try FileManager.default.removeItem(at: fixture.media("sources/setuphost.exe")) }
        if reason == .damagedPreparedAsset {
            try Data("operator boot file retained".utf8).write(to: fixture.assets(seeded.image.id).appendingPathComponent("boot/bcd"))
        }
        if reason == .changedMountedBootStream {
            var bootBytes = try Data(contentsOf: fixture.media("sources/boot.wim"))
            // An unused GUID byte changes the actual WIM stream without
            // changing the parsed architecture, build or XML metadata.
            bootBytes[24] ^= 1
            try bootBytes.write(to: fixture.media("sources/boot.wim"))
        }
        let sourceIdentity = try captureIdentity(at: fixture.managedSource(seeded.image))
        let assetIdentity = try captureIdentity(at: fixture.assets(seeded.image.id))
        let library = try fixture.makeLibrary(faultInjector: { point in
            if reason == .cancel, point == .validatedPersisted { throw CancellationError() }
        })
        let operationID = UUID()
        await #expect(throws: (any Error).self) {
            try await library.reinspectManagedWindowsImage(
                imageID: seeded.image.id, expectedCatalogRevision: seeded.revision, operationID: operationID
            )
        }
        let store = CatalogStore(catalogURL: fixture.catalogURL)
        #expect(try await store.load().images == [seeded.image])
        #expect(try await store.catalogMetadataSnapshot().profiles == [seeded.profile])
        #expect(try captureIdentity(at: fixture.managedSource(seeded.image)) == sourceIdentity)
        #expect(try captureIdentity(at: fixture.assets(seeded.image.id)) == assetIdentity)
        if reason == .damagedPreparedAsset {
            #expect(await library.operationRecords().first(where: { $0.id == operationID }) == nil)
            #expect(await fixture.mounter.mountCount == 1)
        } else {
            let receipt = try #require(await library.operationRecords().first(where: { $0.id == operationID }))
            #expect(receipt.stage == .failed)
            #expect(receipt.targets.isEmpty)
            #expect(receipt.workingPaths.isEmpty)
            #expect(receipt.terminalDisposition == (reason == .cancel ? .cancelled : nil))
            #expect(await fixture.mounter.mountCount == 2)
            #expect(await fixture.mounter.unmountCount == 2)
        }
    }

    @Test("Interrupted Ready metadata commit is adopted and reload keeps the exact original prepared files",
          arguments: [ManagedLibraryFaultPoint.catalogSaved, .catalogCommittedPersisted])
    func adoptsReadyRefreshCommit(point: ManagedLibraryFaultPoint) async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let seeded = try await seedReadyWithLegacyBootMetadata(fixture)
        let assets = try captureIdentity(at: fixture.assets(seeded.image.id))
        let source = try captureIdentity(at: fixture.managedSource(seeded.image))
        let library = try fixture.makeLibrary(faultInjector: { current in
            if current == point { throw TestFault.interrupted }
        })
        let operationID = UUID()
        let result = try await library.reinspectManagedWindowsImage(
            imageID: seeded.image.id, expectedCatalogRevision: seeded.revision, operationID: operationID
        )
        #expect(result.classification.windowsMedia?.bootBuild == 26_100)
        let reopened = try fixture.makeLibrary()
        #expect(try await reopened.catalogSnapshot().images == [result])
        #expect(try await reopened.catalogMetadataSnapshot().profiles == [seeded.profile])
        #expect(try captureIdentity(at: fixture.assets(result.id)) == assets)
        #expect(try captureIdentity(at: fixture.managedSource(result)) == source)
        let record = try #require(await reopened.operationRecords().first(where: { $0.id == operationID }))
        #expect(record.stage == .complete)
        #expect(record.targets.isEmpty)
        #expect(record.workingPaths.isEmpty)
    }

    @Test("An old Ready record and unrelated catalog edits cannot prove metadata refresh commit",
          arguments: [false, true])
    func originalReadyDoesNotProveMetadataCommit(conflictingMetadata: Bool) async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let seeded = try await seedReadyWithLegacyBootMetadata(fixture)
        let operationID = UUID()
        let binding = try readyRefreshBinding(fixture, seeded: seeded)
        let journal = try LibraryOperationJournal(journalURL: fixture.parent.appendingPathComponent("State/library-operations.json"))
        try await journal.begin(LibraryOperationRecord(
            id: operationID, kind: .reinspectManagedWindowsImage, imageID: seeded.image.id,
            managedWindowsReinspection: binding, expectedCatalogRevision: seeded.revision + 1
        ))
        _ = try await journal.transition(operationID, to: .staged)
        _ = try await journal.recordManagedWindowsReinspectionEvidence(
            operationID, inspectionSHA256: String(repeating: "a", count: 64),
            assetIntegritySHA256: try #require(binding.originalAssetIntegritySHA256)
        )
        _ = try await journal.transition(operationID, to: .validated)
        let store = CatalogStore(catalogURL: fixture.catalogURL)
        var catalog = try await store.load()
        catalog.revision += 1
        if conflictingMetadata { catalog.images[0].classification.windowsMedia?.build += 1 }
        try await store.save(catalog)
        let assets = try captureIdentity(at: fixture.assets(seeded.image.id))
        let reopened = try fixture.makeLibrary()
        _ = try await reopened.reconcileOperations()
        #expect(try await store.load().images == catalog.images)
        #expect(try captureIdentity(at: fixture.assets(seeded.image.id)) == assets)
        #expect(try Data(contentsOf: fixture.managedSource(seeded.image)) == fixture.sourceBytes)
        let record = try #require(await reopened.operationRecords().first(where: { $0.id == operationID }))
        #expect(record.stage == (conflictingMetadata ? .validated : .failed))
        #expect(record.catalogRevision == nil)
        #expect(record.targets.isEmpty)
    }

    @Test("Metadata refresh journal rejects an existing asset directory as a cleanup target")
    func rejectsMetadataRefreshCleanupTarget() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let seeded = try await seedReadyWithLegacyBootMetadata(fixture)
        let binding = try readyRefreshBinding(fixture, seeded: seeded)
        let target = try #require(binding.preservedAssets)
        let journal = try LibraryOperationJournal(journalURL: fixture.parent.appendingPathComponent("State/library-operations.json"))
        await #expect(throws: LibraryOperationJournalError.self) {
            try await journal.begin(LibraryOperationRecord(
                id: UUID(), kind: .reinspectManagedWindowsImage, imageID: seeded.image.id,
                managedWindowsReinspection: binding, targets: [target],
                expectedCatalogRevision: seeded.revision + 1
            ))
        }
        try target.verifyCurrentTarget(at: fixture.assets(seeded.image.id))
    }

    private func captureIdentity(at url: URL) throws -> LibraryOperationTargetIdentity {
        let role: LibraryOperationTargetRole = url.pathExtension == "iso" ? .managedISO : .extractedAssets
        return try LibraryOperationTarget.capture(role: role, originalURL: url, stagedURL: url).identity
    }

    private enum TestFault: Error { case interrupted }
    enum ReadyRefreshFailure: Sendable, Equatable { case cancel, missingSetup, damagedPreparedAsset, changedMountedBootStream }
    enum RejectedSource: Sendable, Equatable { case changedBytes, symbolicLink, existingAssets }

    private struct Seeded {
        let library: ManagedLibrary
        let image: ManagedBootImage
        let revision: UInt64
        let profile: BootProfile
    }

    private func seedReadyWithLegacyBootMetadata(_ fixture: Fixture) async throws -> Seeded {
        let seeded = try await seed(fixture)
        _ = try await seeded.library.reinspectManagedWindowsImage(
            imageID: seeded.image.id, expectedCatalogRevision: seeded.revision
        )
        let store = CatalogStore(catalogURL: fixture.catalogURL)
        var catalog = try await store.load()
        let index = try #require(catalog.images.firstIndex(where: { $0.id == seeded.image.id }))
        var metadata = try #require(catalog.images[index].classification.windowsMedia)
        let evidence = try #require(metadata.inspectedSource)
        metadata.bootBuild = nil
        metadata.bootServicingBuild = nil
        metadata.inspectedSource = try WindowsMediaQualificationResolver.recordInspection(
            metadata: metadata, isoSHA256: evidence.isoSHA256, isoByteCount: evidence.isoByteCount,
            requiredFiles: evidence.requiredFiles, supportedFirmware: evidence.supportedFirmware
        )
        catalog.images[index].classification.windowsMedia = metadata
        catalog.images[index].classification.displayName = "Operator's Windows 26H2"
        catalog.revision += 1
        try await store.save(catalog)
        let persistent = try await store.load()
        let image = try #require(persistent.images.first(where: { $0.id == seeded.image.id }))
        #expect(image.state == .ready)
        #expect(WindowsMediaQualificationResolver.resolve(image: image) != nil)
        return Seeded(library: seeded.library, image: image, revision: persistent.revision, profile: seeded.profile)
    }

    private func readyRefreshBinding(_ fixture: Fixture, seeded: Seeded) throws -> ManagedWindowsReinspectionJournalBinding {
        let source = try LibraryOperationTarget.capture(
            role: .managedISO, originalURL: fixture.managedSource(seeded.image), stagedURL: fixture.managedSource(seeded.image)
        )
        let assets = try LibraryOperationTarget.capture(
            role: .extractedAssets, originalURL: fixture.assets(seeded.image.id), stagedURL: fixture.assets(seeded.image.id)
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let integrity = try #require(seeded.image.extractedAssetIntegrity)
        let assetDigest = SHA256.hash(data: try encoder.encode(integrity.sorted { $0.relativePath < $1.relativePath }))
            .map { String(format: "%02x", $0) }.joined()
        return ManagedWindowsReinspectionJournalBinding(
            source: source, requestedCatalogRevision: seeded.revision, metadataRefresh: true,
            originalInspectionSHA256: seeded.image.classification.windowsMedia?.inspectedSource?.inspectionSHA256,
            originalAssetIntegritySHA256: assetDigest, preservedAssets: assets
        )
    }

    private func seed(
        _ fixture: Fixture,
        faultInjector: @escaping @Sendable (ManagedLibraryFaultPoint) throws -> Void = { _ in }
    ) async throws -> Seeded {
        let library = try fixture.makeLibrary(faultInjector: faultInjector)
        _ = try await library.catalogSnapshot()
        let store = CatalogStore(catalogURL: fixture.catalogURL)
        var catalog = try await store.load()
        let id = UUID()
        let digest = SHA256.hash(data: fixture.sourceBytes).map { String(format: "%02x", $0) }.joined()
        let image = ManagedBootImage(
            id: id, originalFilename: "en-us_windows_11_iot_enterprise_version_26h2_x64_dvd_7788c4bc.iso",
            storedFilename: id.uuidString + ".iso", byteCount: Int64(fixture.sourceBytes.count),
            sha256: digest, importedAt: Date(timeIntervalSince1970: 1_790_000_000),
            classification: ISOClassification(family: .windows11, displayName: "Windows 11 IoT Enterprise", recommendation: "Legacy image needs preparation."),
            state: .actionRequired, sourceIntegrityState: .verified,
            sourceIntegrity: SourceIntegrityRecord(byteCount: Int64(fixture.sourceBytes.count), sha256: digest,
                                                   verifiedAt: Date(timeIntervalSince1970: 1_790_000_001)),
            extractedAssetIntegrityState: .failed
        )
        try fixture.sourceBytes.write(to: fixture.managedSource(image))
        catalog.revision += 1
        catalog.images.append(image)
        try await store.save(catalog)
        let profile = BootProfile(name: "Existing ASUS setup", imageID: id, isEnabled: false,
                                  allowedFirmware: [.uefiX64], kernelArguments: ["existing=preserved"],
                                  createdAt: Date(timeIntervalSince1970: 1_790_000_002),
                                  updatedAt: Date(timeIntervalSince1970: 1_790_000_002))
        _ = try await library.applyCatalogMetadataMutation(.upsertProfile(profile))
        // Preserve the operator's already persisted authority, including the
        // catalog's established timestamp wire precision, as the exact baseline.
        let fresh = try await store.load()
        let persistedImage = try #require(fresh.images.first(where: { $0.id == id }))
        let profiles = try await store.catalogMetadataSnapshot().profiles
        let persistedProfile = try #require(profiles.first(where: { $0.id == profile.id }))
        #expect(persistedImage == image)
        #expect(persistedProfile == profile)
        return Seeded(library: library, image: persistedImage, revision: fresh.revision, profile: persistedProfile)
    }

    /// The mounter is the sole fixture seam. This exercises the production
    /// catalog, classifier, inspector, extraction, readiness and recipe binding;
    /// its synthetic files do not establish a real ISO or client boot result.
    private struct Fixture {
        let parent: URL
        let libraryRoot: URL
        let mountedRoot: URL
        let source: URL
        let sourceBytes = Data(repeating: 0x49, count: 512 * 1_024)
        let mounter: FixtureMounter

        init() throws {
            parent = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
                .appendingPathComponent("ManagedWindowsReinspection-\(UUID().uuidString)", isDirectory: true)
            libraryRoot = parent.appendingPathComponent("Library", isDirectory: true)
            mountedRoot = parent.appendingPathComponent("MountedWindows", isDirectory: true)
            source = parent.appendingPathComponent("windows10-arm64-misleading-name.iso")
            mounter = FixtureMounter(root: mountedRoot)
            for path in ["sources", "boot", "efi/boot"] {
                try FileManager.default.createDirectory(at: mountedRoot.appendingPathComponent(path),
                                                        withIntermediateDirectories: true)
            }
            try sourceBytes.write(to: source)
            try Data("fixture-bcd".utf8).write(to: media("boot/bcd"))
            try Data("fixture-sdi".utf8).write(to: media("boot/boot.sdi"))
            try executable(subsystem: 2).write(to: media("setup.exe"))
            try executable(subsystem: 2).write(to: media("sources/setuphost.exe"))
            try executable(subsystem: 10).write(to: media("efi/boot/bootx64.efi"))
            try wim(entries: [image(1, name: "Windows PE", type: "WindowsPE", build: 26_100),
                              image(2, name: "Windows Setup", type: "WindowsPE", build: 26_100)],
                    bootIndex: 2).write(to: media("sources/boot.wim"))
            try wim(entries: [image(1, name: "Windows 11 IoT Enterprise", type: "Client", build: 26_300)])
                .write(to: media("sources/install.wim"))
        }

        var catalogURL: URL { libraryRoot.appendingPathComponent("catalog.sqlite3") }
        func managedSource(_ image: ManagedBootImage) -> URL { libraryRoot.appendingPathComponent("Images/\(image.id.uuidString).iso") }
        func assets(_ imageID: UUID) -> URL { libraryRoot.appendingPathComponent("Assets/\(imageID.uuidString)", isDirectory: true) }

        func media(_ path: String) -> URL { mountedRoot.appendingPathComponent(path) }

        func makeLibrary(capacity: Int64 = 32 * 1_024 * 1_024 * 1_024,
                         faultInjector: @escaping @Sendable (ManagedLibraryFaultPoint) throws -> Void = { _ in }) throws -> ManagedLibrary {
            try ManagedLibrary(root: libraryRoot, mounter: mounter, gemmaClassifier: nil, faultInjector: faultInjector,
                               availableCapacity: { _ in capacity })
        }

        private func image(_ index: Int, name: String, type: String, build: UInt32) -> String {
            """
            <IMAGE INDEX="\(index)"><NAME>\(name)</NAME><WINDOWS><ARCH>9</ARCH>
            <EDITIONID>\(type == "Client" ? "IoTEnterprise" : "WindowsPE")</EDITIONID><INSTALLATIONTYPE>\(type)</INSTALLATIONTYPE>
            <LANGUAGES><LANGUAGE>en-US</LANGUAGE><DEFAULT>en-US</DEFAULT></LANGUAGES>
            <VERSION><MAJOR>10</MAJOR><MINOR>0</MINOR><BUILD>\(build)</BUILD><SPBUILD>9457</SPBUILD></VERSION></WINDOWS></IMAGE>
            """
        }

        private func wim(entries: [String], bootIndex: Int = 0) throws -> Data {
            var xml = Data([0xFF, 0xFE])
            xml.append(try #require(("<WIM>" + entries.joined() + "</WIM>").data(using: .utf16LittleEndian)))
            var header = Data(repeating: 0, count: 208)
            header.replaceSubrange(0..<8, with: [0x4D, 0x53, 0x57, 0x49, 0x4D, 0, 0, 0])
            put(208, at: 8, size: 4, in: &header)
            put(0x10D00, at: 12, size: 4, in: &header)
            put(1, at: 40, size: 2, in: &header)
            put(1, at: 42, size: 2, in: &header)
            put(UInt64(entries.count), at: 44, size: 4, in: &header)
            put(UInt64(bootIndex), at: 120, size: 4, in: &header)
            put(UInt64(xml.count), at: 72, size: 7, in: &header)
            header[79] = 2
            put(208, at: 80, size: 8, in: &header)
            put(UInt64(xml.count), at: 88, size: 8, in: &header)
            header.append(xml)
            return header
        }

        private func executable(subsystem: UInt16) -> Data {
            var data = Data(repeating: 0, count: 1_024)
            data[0] = 0x4D; data[1] = 0x5A
            put(0x80, at: 0x3C, size: 4, in: &data)
            data.replaceSubrange(0x80..<0x84, with: [0x50, 0x45, 0, 0])
            put(0x8664, at: 0x84, size: 2, in: &data)
            put(1, at: 0x86, size: 2, in: &data)
            put(240, at: 0x94, size: 2, in: &data)
            put(0x22, at: 0x96, size: 2, in: &data)
            put(0x20B, at: 0x98, size: 2, in: &data)
            put(0x1000, at: 0x98 + 16, size: 4, in: &data)
            put(0x1000, at: 0x98 + 32, size: 4, in: &data)
            put(0x200, at: 0x98 + 36, size: 4, in: &data)
            put(0x2000, at: 0x98 + 56, size: 4, in: &data)
            put(0x200, at: 0x98 + 60, size: 4, in: &data)
            put(UInt64(subsystem), at: 0x98 + 68, size: 2, in: &data)
            put(16, at: 0x98 + 108, size: 4, in: &data)
            put(0x200, at: 0x188 + 8, size: 4, in: &data)
            put(0x1000, at: 0x188 + 12, size: 4, in: &data)
            put(0x200, at: 0x188 + 16, size: 4, in: &data)
            put(0x200, at: 0x188 + 20, size: 4, in: &data)
            put(0x6000_0020, at: 0x188 + 36, size: 4, in: &data)
            data[512] = 0xC3
            return data
        }

        private func put(_ value: UInt64, at offset: Int, size: Int, in data: inout Data) {
            for index in 0..<size { data[offset + index] = UInt8(truncatingIfNeeded: value >> (index * 8)) }
        }
    }

    private actor FixtureMounter: DiskImageMounting {
        let root: URL
        private(set) var unmountCount = 0
        private(set) var mountCount = 0
        init(root: URL) { self.root = root }
        func mountReadOnly(imageURL: URL) async throws -> MountedDiskImage {
            mountCount += 1
            return MountedDiskImage(deviceIdentifier: "disk99", mountPoint: root, sourceImageURL: imageURL)
        }
        func unmount(_ image: MountedDiskImage) async throws { unmountCount += 1 }
    }
}
