import CryptoKit
import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Source-observation runtime", .serialized)
struct SourceObservationRuntimeTests {
    @Test("generic routing rejects reconciliation without a file descriptor")
    func genericRouteRejectsMissingDescriptorWithoutMutation() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = try await fixture.authorizedRuntime()
        let request = fixture.daemonRequest()

        let response = await runtime.handle(request, client: fixture.owner)

        #expect(response.failure?.code == "invalidRequest")
        #expect(response.failure?.message.contains("dedicated read-only file-handle") == true)
        let state = try await fixture.catalogState()
        #expect(state.source.revision == fixture.reconciliation.expectedSourceRevision)
        #expect(state.observation.identity == nil)
    }

    @Test("dedicated descriptor route verifies and commits an unmatched observation")
    func dedicatedRouteCommitsVerifiedIdentity() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = try await fixture.authorizedRuntime()
        let request = fixture.daemonRequest(
            commandID: UUID(uuidString: "9A352881-1744-4010-908B-B6C2A254D29D")!
        )
        let descriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        defer { try? descriptor.close() }

        let response = await runtime.reconcileLibrarySourceObservation(
            request,
            readOnlyFileHandle: descriptor,
            client: fixture.owner
        )
        let result = try sourceObservationRuntimeResult(response, for: request)

        #expect(result.commandID == request.commandID)
        #expect(result.sourceID == fixture.source.id)
        #expect(result.observationID == fixture.observation.id)
        #expect(result.sourceRevision == fixture.reconciliation.expectedSourceRevision + 1)
        #expect(result.disposition == .verifiedUnmatched)
        #expect(result.canonicalImageID == nil)
        #expect(result.imageLocationID == nil)
        #expect(result.verifiedByteCount == Int64(fixture.observedBytes.count))
        #expect(result.contentSHA256 == sourceObservationRuntimeSHA256(fixture.observedBytes))

        let state = try await fixture.catalogState()
        #expect(state.source.revision == result.sourceRevision)
        #expect(state.observation.identity == result.identity)
    }

    @Test("explicit admission creates a referenced-only Action Required canonical without copying bytes")
    func explicitAdmissionCreatesReferencedCanonical() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = try await fixture.authorizedRuntime()
        let imagesRoot = fixture.baseRoot.appendingPathComponent("Library/Images", isDirectory: true)
        let assetsRoot = fixture.baseRoot.appendingPathComponent("Library/Assets", isDirectory: true)
        let bootRoot = fixture.baseRoot.appendingPathComponent("Library/Boot", isDirectory: true)
        let initialImages = try sourceObservationRuntimeDirectoryContents(imagesRoot)
        let initialAssets = try sourceObservationRuntimeDirectoryContents(assetsRoot)
        let initialBoot = try sourceObservationRuntimeDirectoryContents(bootRoot)
        let warmSnapshotRequest = DaemonXPCRequest(payload: .snapshot(.init()))
        let warmSnapshotResponse = await runtime.handle(warmSnapshotRequest, client: fixture.owner)
        guard case .snapshot(let warmSnapshot) = try warmSnapshotResponse.successPayload(
            for: warmSnapshotRequest
        ) else {
            Issue.record("The cache-warming snapshot returned an unexpected payload")
            return
        }
        #expect(warmSnapshot.images.isEmpty)

        let verificationRequest = fixture.daemonRequest(
            commandID: UUID(uuidString: "20A5BAE5-3480-49A0-BC4E-CFD7110B084B")!
        )
        let verificationDescriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        let verificationResponse = await runtime.reconcileLibrarySourceObservation(
            verificationRequest,
            readOnlyFileHandle: verificationDescriptor,
            client: fixture.owner
        )
        try verificationDescriptor.close()
        let verified = try sourceObservationRuntimeResult(
            verificationResponse,
            for: verificationRequest
        )
        #expect(verified.disposition == .verifiedUnmatched)

        var admissionPayload = fixture.reconciliation
        admissionPayload.expectedSourceRevision = verified.sourceRevision
        admissionPayload.intent = .addReference
        admissionPayload.admissionEvidence = .init(identity: verified.identity)
        admissionPayload.sourceLease = try sourceObservationRuntimeLease(
            for: admissionPayload,
            observationFingerprintSHA256: verified.identity.observationFingerprintSHA256,
            contentSHA256: verified.identity.contentSHA256,
            byteCount: verified.identity.verifiedByteCount
        )
        let admissionRequest = DaemonXPCRequest(
            commandID: UUID(uuidString: "B77872F8-7307-405A-B2D6-2E91998C7D4A")!,
            payload: .reconcileLibrarySourceObservation(admissionPayload)
        )
        let admissionDescriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        let admissionResponse = await runtime.reconcileLibrarySourceObservation(
            admissionRequest,
            readOnlyFileHandle: admissionDescriptor,
            client: fixture.owner
        )
        try admissionDescriptor.close()
        let admitted = try sourceObservationRuntimeResult(admissionResponse, for: admissionRequest)

        #expect(admitted.disposition == .admittedReferenced)
        #expect(admitted.sourceRevision == verified.sourceRevision + 1)
        let imageID = try #require(admitted.canonicalImageID)
        let locationID = try #require(admitted.imageLocationID)
        let store = CatalogStore(catalogURL: fixture.catalogURL)
        let image = try #require(try await store.load().images.first { $0.id == imageID })
        #expect(image.storedFilename == nil)
        #expect(image.state == .actionRequired)
        #expect(image.classification.family == .unknown)
        #expect(image.sourceIntegrity == nil)
        #expect(image.extractedAssetIntegrity == nil)

        let listing = try await store.listImageLocations(for: imageID)
        #expect(listing.storageMode == .referenced)
        #expect(listing.locations.count == 1)
        let location = try #require(listing.locations.first)
        #expect(location.id == locationID)
        #expect(location.ownership == .referenced)
        #expect(location.isPrimary)
        #expect(location.availability == .available)
        #expect(location.storedFilename == nil)
        #expect(location.bookmarkSHA256 == admissionPayload.bookmarkSHA256)

        let refreshedSnapshotRequest = DaemonXPCRequest(payload: .snapshot(.init()))
        let refreshedSnapshotResponse = await runtime.handle(
            refreshedSnapshotRequest,
            client: fixture.owner
        )
        guard case .snapshot(let refreshedSnapshot) = try refreshedSnapshotResponse.successPayload(
            for: refreshedSnapshotRequest
        ) else {
            Issue.record("The post-admission snapshot returned an unexpected payload")
            return
        }
        let projected = try #require(refreshedSnapshot.images.first { $0.id == imageID })
        #expect(projected.status == .actionRequired)
        #expect(projected.relativeISOPath == nil)
        #expect(projected.assets.isEmpty)
        #expect(refreshedSnapshot.profiles.allSatisfy { $0.imageID != imageID })

        let current = try await fixture.catalogState()
        #expect(current.observation.identity == admitted.identity)
        #expect(try sourceObservationRuntimeDirectoryContents(imagesRoot) == initialImages)
        #expect(try sourceObservationRuntimeDirectoryContents(assetsRoot) == initialAssets)
        #expect(try sourceObservationRuntimeDirectoryContents(bootRoot) == initialBoot)
        #expect(try Data(contentsOf: fixture.observedISO) == fixture.observedBytes)
    }

    @Test("metadata-fast admission attaches the card immediately with the pending note")
    func metadataFastAdmissionClassifiesAndReadies() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make(
            filename: "ubuntu-24.04.4-desktop-amd64.iso"
        )
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = try await fixture.authorizedRuntime()

        var fastPayload = fixture.reconciliation
        fastPayload.intent = .addReference
        fastPayload.admissionEvidence = .init(
            observationFingerprintSHA256: fixture.observation.observationFingerprintSHA256,
            contentSHA256: nil,
            verifiedByteCount: fixture.observation.byteCount
        )
        fastPayload.sourceLease = try sourceObservationRuntimeLease(
            for: fastPayload,
            observationFingerprintSHA256: fixture.observation.observationFingerprintSHA256,
            contentSHA256: nil,
            byteCount: fixture.observation.byteCount
        )
        fastPayload.preferMetadataVerification = true
        let request = DaemonXPCRequest(
            commandID: UUID(uuidString: "D2215C2A-9C1E-4A63-B5B2-3EF3A7B24E11")!,
            payload: .reconcileLibrarySourceObservation(fastPayload)
        )
        let descriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        let response = await runtime.reconcileLibrarySourceObservation(
            request,
            readOnlyFileHandle: descriptor,
            client: fixture.owner
        )
        try descriptor.close()
        let admitted = try sourceObservationRuntimeResult(response, for: request)
        #expect(admitted.disposition == .admittedReferenced)
        #expect(admitted.contentSHA256 == nil)
        let imageID = try #require(admitted.canonicalImageID)

        let store = CatalogStore(catalogURL: fixture.catalogURL)
        let image = try #require(try await store.load().images.first { $0.id == imageID })
        #expect(image.storedFilename == nil)
        // The deterministic classifier requires mounted-volume evidence for a
        // family verdict; the filename-only admission stays actionRequired
        // until the verification upgrade (mount evidence or the LLM tier).
        #expect(image.state == .actionRequired)
        #expect(image.statusMessage?.contains("Verification pending") == true)

        let snapshotRequest = DaemonXPCRequest(payload: .snapshot(.init()))
        let snapshotResponse = await runtime.handle(snapshotRequest, client: fixture.owner)
        guard case .snapshot(let snapshot) = try snapshotResponse.successPayload(
            for: snapshotRequest
        ) else {
            Issue.record("The snapshot returned an unexpected payload")
            return
        }
        let projected = try #require(snapshot.images.first { $0.id == imageID })
        // The card is present immediately; the family-aware profile follows
        // the classification upgrade (the pending verification).
        #expect(projected.status == .actionRequired)
        #expect(snapshot.profiles.allSatisfy { $0.imageID != imageID })

        // The observation carries the pending verification state.
        let current = try await fixture.catalogState()
        #expect(current.observation.identity?.state == .pendingVerification)
    }

    @Test("full verification upgrades the metadata-fast card in place")
    func verificationUpgradesPendingReferencedCardInPlace() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make(
            filename: "ubuntu-24.04.4-desktop-amd64.iso"
        )
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = try await fixture.authorizedRuntime()

        // 1. Metadata-fast admission attaches the pending card.
        var fastPayload = fixture.reconciliation
        fastPayload.intent = .addReference
        fastPayload.admissionEvidence = .init(
            observationFingerprintSHA256: fixture.observation.observationFingerprintSHA256,
            contentSHA256: nil,
            verifiedByteCount: fixture.observation.byteCount
        )
        fastPayload.sourceLease = try sourceObservationRuntimeLease(
            for: fastPayload,
            observationFingerprintSHA256: fixture.observation.observationFingerprintSHA256,
            contentSHA256: nil,
            byteCount: fixture.observation.byteCount
        )
        fastPayload.preferMetadataVerification = true
        let fastRequest = DaemonXPCRequest(
            commandID: UUID(uuidString: "B60B1B9B-2F40-4C39-8A93-2A9AF8E4C601")!,
            payload: .reconcileLibrarySourceObservation(fastPayload)
        )
        let fastDescriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        let fastResponse = await runtime.reconcileLibrarySourceObservation(
            fastRequest,
            readOnlyFileHandle: fastDescriptor,
            client: fixture.owner
        )
        try fastDescriptor.close()
        let fastAdmitted = try sourceObservationRuntimeResult(fastResponse, for: fastRequest)
        #expect(fastAdmitted.disposition == .admittedReferenced)
        #expect(fastAdmitted.contentSHA256 == nil)
        let pendingImageID = try #require(fastAdmitted.canonicalImageID)
        let pendingLocationID = try #require(fastAdmitted.imageLocationID)
        let pendingState = try await fixture.catalogState()
        #expect(pendingState.observation.identity?.state == .pendingVerification)

        // 2. The full verification upgrades the same card in place: the exact
        // digest binds, the observation identity becomes attached, and no
        // duplicate canonical image is created.
        var upgradePayload = fixture.reconciliation
        upgradePayload.expectedSourceRevision = fastAdmitted.sourceRevision
        upgradePayload.sourceLease = try sourceObservationRuntimeLease(
            for: upgradePayload,
            observationFingerprintSHA256: fixture.observation.observationFingerprintSHA256,
            contentSHA256: nil,
            byteCount: fixture.observation.byteCount
        )
        let upgradeRequest = DaemonXPCRequest(
            commandID: UUID(uuidString: "D123F1C2-4A55-40B6-9B04-3BAAF9D5D712")!,
            payload: .reconcileLibrarySourceObservation(upgradePayload)
        )
        let upgradeDescriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        let upgradeResponse = await runtime.reconcileLibrarySourceObservation(
            upgradeRequest,
            readOnlyFileHandle: upgradeDescriptor,
            client: fixture.owner
        )
        try upgradeDescriptor.close()
        let upgraded = try sourceObservationRuntimeResult(upgradeResponse, for: upgradeRequest)
        #expect(upgraded.disposition == .upgradedVerification)
        #expect(upgraded.canonicalImageID == pendingImageID)
        #expect(upgraded.imageLocationID == pendingLocationID)
        #expect(upgraded.contentSHA256 == sourceObservationRuntimeSHA256(fixture.observedBytes))

        let store = CatalogStore(catalogURL: fixture.catalogURL)
        let images = try await store.load().images
        #expect(images.count == 1)
        let image = try #require(images.first { $0.id == pendingImageID })
        #expect(image.sha256 == upgraded.contentSHA256)
        // This lane has no mounted-evidence classification (no mounter), so
        // the card stays honestly actionRequired with the digest bound.
        #expect(image.state == .actionRequired)
        #expect(image.statusMessage == "Added from \(fixture.source.name).")
        let listing = try await store.listImageLocations(for: pendingImageID)
        #expect(listing.locations.count == 1)

        let finalState = try await fixture.catalogState()
        #expect(finalState.observation.identity?.state == .attached)
        #expect(finalState.observation.identity?.contentSHA256 == upgraded.contentSHA256)
        #expect(finalState.observation.identity?.canonicalImageID == pendingImageID)
        #expect(finalState.observation.identity?.imageLocationID == pendingLocationID)

        let snapshotRequest = DaemonXPCRequest(payload: .snapshot(.init()))
        let snapshotResponse = await runtime.handle(snapshotRequest, client: fixture.owner)
        guard case .snapshot(let snapshot) = try snapshotResponse.successPayload(
            for: snapshotRequest
        ) else {
            Issue.record("The post-upgrade snapshot returned an unexpected payload")
            return
        }
        let projected = try #require(snapshot.images.first { $0.id == pendingImageID })
        #expect(projected.status == .actionRequired)
    }

    @Test("verification folds a pending card into an existing canonical image with the same bytes")
    func verificationFoldsPendingCardIntoMatchingCanonicalImage() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = try await fixture.authorizedRuntime()

        // A second source observes a copy of the exact same bytes; its full
        // verification and admission create the hashed canonical image the
        // pending card will later fold into.
        let secondSourceRoot = fixture.parentRoot.appendingPathComponent(
            "Mirror ISOs",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: secondSourceRoot,
            withIntermediateDirectories: true
        )
        let mirroredISO = secondSourceRoot.appendingPathComponent(fixture.observedISO.lastPathComponent)
        try fixture.observedBytes.write(to: mirroredISO)
        let secondSource = LibrarySource(
            id: UUID(uuidString: "9C4D5E6F-7A8B-4C2D-9E1F-0A2B3C4D5E6F")!,
            name: "Mirror observed ISOs",
            bookmarkData: try sourceObservationRuntimeBookmark(for: secondSourceRoot),
            folderDisplayHint: secondSourceRoot.lastPathComponent,
            availability: .available
        )
        let mirroredObservation = try sourceObservationRuntimeObservation(
            id: UUID(uuidString: "5E7F8A9B-1C2D-4E3F-8A9B-7C6D5E4F3A2B")!,
            sourceID: secondSource.id,
            fileURL: mirroredISO
        )
        let store = CatalogStore(catalogURL: fixture.catalogURL)
        try await store.upsertLibrarySource(secondSource)
        let scanAt = Date()
        try await store.commitLibrarySourceScan(.init(
            sourceID: secondSource.id,
            expectedSourceRevision: secondSource.revision,
            startedAt: scanAt,
            completedAt: scanAt,
            outcome: .completed,
            availability: .available,
            images: [mirroredObservation],
            visitedEntryCount: 1
        ))
        let persistedMirrorSource = try #require(
            try await store.listLibrarySources().first { $0.id == secondSource.id }
        )
        let persistedMirrorObservation = try #require(
            try await store.listDiscoveredLibraryImages(sourceID: secondSource.id)
                .first { $0.id == mirroredObservation.id }
        )

        // Verify + admit the mirrored observation (full path) -> hashed image.
        var mirrorVerifyPayload = LibrarySourceObservationReconciliationRequest(
            sourceID: secondSource.id,
            observationID: mirroredObservation.id,
            expectedSourceRevision: persistedMirrorSource.revision,
            bookmarkData: try sourceObservationRuntimeBookmark(for: mirroredISO)
        )
        mirrorVerifyPayload.sourceLease = try sourceObservationRuntimeLease(
            for: mirrorVerifyPayload,
            observationFingerprintSHA256: persistedMirrorObservation.observationFingerprintSHA256,
            contentSHA256: nil,
            byteCount: persistedMirrorObservation.byteCount
        )
        let mirrorVerifyRequest = DaemonXPCRequest(
            commandID: UUID(uuidString: "6F8A1B2C-3D4E-4F5A-9B8C-8D7E6F5A4B3C")!,
            payload: .reconcileLibrarySourceObservation(mirrorVerifyPayload)
        )
        let mirrorVerifyDescriptor = try FileHandle(forReadingFrom: mirroredISO)
        let mirrorVerifyResponse = await runtime.reconcileLibrarySourceObservation(
            mirrorVerifyRequest,
            readOnlyFileHandle: mirrorVerifyDescriptor,
            client: fixture.owner
        )
        try mirrorVerifyDescriptor.close()
        let mirrorVerified = try sourceObservationRuntimeResult(
            mirrorVerifyResponse,
            for: mirrorVerifyRequest
        )
        #expect(mirrorVerified.disposition == .verifiedUnmatched)
        let mirrorDigest = try #require(mirrorVerified.contentSHA256)

        var mirrorAdmitPayload = mirrorVerifyPayload
        mirrorAdmitPayload.expectedSourceRevision = mirrorVerified.sourceRevision
        mirrorAdmitPayload.intent = .addReference
        mirrorAdmitPayload.admissionEvidence = .init(identity: mirrorVerified.identity)
        mirrorAdmitPayload.sourceLease = try sourceObservationRuntimeLease(
            for: mirrorAdmitPayload,
            observationFingerprintSHA256: mirrorVerified.identity.observationFingerprintSHA256,
            contentSHA256: mirrorVerified.identity.contentSHA256,
            byteCount: mirrorVerified.identity.verifiedByteCount
        )
        let mirrorAdmitRequest = DaemonXPCRequest(
            payload: .reconcileLibrarySourceObservation(mirrorAdmitPayload)
        )
        let mirrorAdmitDescriptor = try FileHandle(forReadingFrom: mirroredISO)
        let mirrorAdmitResponse = await runtime.reconcileLibrarySourceObservation(
            mirrorAdmitRequest,
            readOnlyFileHandle: mirrorAdmitDescriptor,
            client: fixture.owner
        )
        try mirrorAdmitDescriptor.close()
        let mirrorAdmitted = try sourceObservationRuntimeResult(
            mirrorAdmitResponse,
            for: mirrorAdmitRequest
        )
        let canonicalImageID = try #require(mirrorAdmitted.canonicalImageID)

        // Metadata-fast admission of the original observation -> pending card.
        var fastPayload = fixture.reconciliation
        fastPayload.intent = .addReference
        fastPayload.admissionEvidence = .init(
            observationFingerprintSHA256: fixture.observation.observationFingerprintSHA256,
            contentSHA256: nil,
            verifiedByteCount: fixture.observation.byteCount
        )
        fastPayload.sourceLease = try sourceObservationRuntimeLease(
            for: fastPayload,
            observationFingerprintSHA256: fixture.observation.observationFingerprintSHA256,
            contentSHA256: nil,
            byteCount: fixture.observation.byteCount
        )
        fastPayload.preferMetadataVerification = true
        let fastRequest = DaemonXPCRequest(
            commandID: UUID(uuidString: "8C2D4E6F-5A6B-4C7D-8E9F-1A2B3C4D5E6F")!,
            payload: .reconcileLibrarySourceObservation(fastPayload)
        )
        let fastDescriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        let fastResponse = await runtime.reconcileLibrarySourceObservation(
            fastRequest,
            readOnlyFileHandle: fastDescriptor,
            client: fixture.owner
        )
        try fastDescriptor.close()
        let fastAdmitted = try sourceObservationRuntimeResult(fastResponse, for: fastRequest)
        let pendingImageID = try #require(fastAdmitted.canonicalImageID)
        #expect(pendingImageID != canonicalImageID)

        // Full verification of the original observation: the exact bytes match
        // the mirror's canonical image, so the pending card folds into it.
        var foldPayload = fixture.reconciliation
        foldPayload.expectedSourceRevision = fastAdmitted.sourceRevision
        foldPayload.sourceLease = try sourceObservationRuntimeLease(
            for: foldPayload,
            observationFingerprintSHA256: fixture.observation.observationFingerprintSHA256,
            contentSHA256: nil,
            byteCount: fixture.observation.byteCount
        )
        let foldRequest = DaemonXPCRequest(
            commandID: UUID(uuidString: "1A3B5C7D-9E8F-4D6C-5B4A-3C2D1E0F9A8B")!,
            payload: .reconcileLibrarySourceObservation(foldPayload)
        )
        let foldDescriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        let foldResponse = await runtime.reconcileLibrarySourceObservation(
            foldRequest,
            readOnlyFileHandle: foldDescriptor,
            client: fixture.owner
        )
        try foldDescriptor.close()
        let folded = try sourceObservationRuntimeResult(foldResponse, for: foldRequest)
        #expect(folded.disposition == .attached)
        #expect(folded.canonicalImageID == canonicalImageID)
        #expect(folded.contentSHA256 == mirrorDigest)

        // Exactly one canonical image remains; the pending card is gone and
        // the original observation now references the mirror's image.
        let images = try await store.load().images
        #expect(images.map(\.id) == [canonicalImageID])
        #expect(!images.contains { $0.id == pendingImageID })
        let finalState = try await fixture.catalogState()
        #expect(finalState.observation.identity?.state == .attached)
        #expect(finalState.observation.identity?.canonicalImageID == canonicalImageID)
        #expect(finalState.observation.identity?.contentSHA256 == mirrorDigest)
        let locationListing = try await store.listImageLocations(for: canonicalImageID)
        #expect(locationListing.locations.count == 2)
    }

    @Test("publication test injection rejects a library from a different runtime root")
    func publicationInjectionRejectsWrongRoot() async throws {
        let parent = FileManager.default.temporaryDirectory
            .appendingPathComponent("PXEPublicationInjection-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        let baseRoot = parent.appendingPathComponent("Runtime", isDirectory: true)
        let expectedRoot = baseRoot.appendingPathComponent("Library", isDirectory: true)
        let wrongStorage = try DeterministicManagedLibraryStorage(
            root: parent.appendingPathComponent("OtherLibrary", isDirectory: true)
        )
        let wrongLibrary = try wrongStorage.makeLibrary()
        let runtime = DaemonServiceRuntime(baseRoot: baseRoot)
        let publisher = BootScriptPublisher(libraryRoot: expectedRoot)

        await #expect(throws: ServiceError.self) {
            try await runtime.configurePublicationContextForTesting(
                publisher: publisher, serverAddress: "192.0.2.80", httpPort: 8080,
                managedLibrary: wrongLibrary
            )
        }
    }

    @Test("publication test injection cannot replace a library during an active mutation")
    func publicationInjectionRejectsActiveMutation() async throws {
        let parent = FileManager.default.temporaryDirectory
            .appendingPathComponent("PXEPublicationInjection-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        let baseRoot = parent.appendingPathComponent("Runtime", isDirectory: true)
        let libraryRoot = baseRoot.appendingPathComponent("Library", isDirectory: true)
        let storage = try DeterministicManagedLibraryStorage(root: libraryRoot)
        let library = try storage.makeLibrary()
        let runtime = DaemonServiceRuntime(baseRoot: baseRoot)
        let publisher = BootScriptPublisher(libraryRoot: libraryRoot)
        try await runtime.beginHeldMutationForTesting()

        let error = await #expect(throws: ServiceError.self) {
            try await runtime.configurePublicationContextForTesting(
                publisher: publisher, serverAddress: "192.0.2.80", httpPort: 8080,
                managedLibrary: library
            )
        }
        await runtime.endHeldMutationForTesting()

        #expect(error == .busy(retryAfterMilliseconds: 250))
    }

    @Test("preparation copies exact referenced bytes, preserves the source, and replays durably")
    func preparationCreatesManagedPrimaryAndPreservesReference() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make(deterministicStorage: true)
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = try await fixture.authorizedRuntime()

        let verificationRequest = fixture.daemonRequest()
        let verificationDescriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        let verificationResponse = await runtime.reconcileLibrarySourceObservation(
            verificationRequest,
            readOnlyFileHandle: verificationDescriptor,
            client: fixture.owner
        )
        try verificationDescriptor.close()
        let verified = try sourceObservationRuntimeResult(
            verificationResponse,
            for: verificationRequest
        )

        var admissionPayload = fixture.reconciliation
        admissionPayload.expectedSourceRevision = verified.sourceRevision
        admissionPayload.intent = .addReference
        admissionPayload.admissionEvidence = .init(identity: verified.identity)
        admissionPayload.sourceLease = try sourceObservationRuntimeLease(
            for: admissionPayload,
            observationFingerprintSHA256: verified.identity.observationFingerprintSHA256,
            contentSHA256: verified.identity.contentSHA256,
            byteCount: verified.identity.verifiedByteCount
        )
        let admissionRequest = DaemonXPCRequest(
            payload: .reconcileLibrarySourceObservation(admissionPayload)
        )
        let admissionDescriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        let admissionResponse = await runtime.reconcileLibrarySourceObservation(
            admissionRequest,
            readOnlyFileHandle: admissionDescriptor,
            client: fixture.owner
        )
        try admissionDescriptor.close()
        let admitted = try sourceObservationRuntimeResult(admissionResponse, for: admissionRequest)
        let imageID = try #require(admitted.canonicalImageID)
        let referencedLocationID = try #require(admitted.imageLocationID)
        let originalResourceValues = try fixture.observedISO.resourceValues(forKeys: [
            .fileSizeKey,
            .contentModificationDateKey,
            .fileResourceIdentifierKey,
        ])

        let preparation = ReferencedImagePreparationRequest(
            imageID: imageID,
            referencedLocationID: referencedLocationID,
            expectedCatalogRevision: admitted.catalogRevision,
            sourceID: admitted.sourceID,
            observationID: admitted.observationID,
            expectedSourceRevision: admitted.sourceRevision,
            observationFingerprintSHA256: admitted.observationFingerprintSHA256,
            expectedSHA256: admitted.contentSHA256,
            expectedByteCount: admitted.verifiedByteCount
        )
        let currentStore = CatalogStore(catalogURL: fixture.catalogURL)
        let currentSource = try #require(
            try await currentStore.listLibrarySources().first { $0.id == fixture.source.id }
        )
        let currentObservation = try #require(
            try await currentStore.listDiscoveredLibraryImages(sourceID: fixture.source.id)
                .first { $0.id == fixture.observation.id }
        )
        var sessionPreparation = preparation
        sessionPreparation.sourceLease = try LibrarySourceLease.issue(
            source: currentSource,
            observation: currentObservation,
            bookmarkSHA256: admissionPayload.bookmarkSHA256,
            generation: 1,
            issuedAt: Date().addingTimeInterval(-1),
            lifetime: 120
        )
        let sessionLibrary = try fixture.makeLibrary()
        let storage = try #require(fixture.storage)
        #expect(sessionLibrary.bootPayloadStorageBudget === storage.budget)
        #expect(storage.budget.minimumFreeSpaceReserveBytes == BootPayloadStorageBudget.defaultMinimumFreeSpaceReserveBytes)
        let sessionDescriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        let projectedSource = try await sessionLibrary.prepareReferencedPublicationSource(
            fromReadOnlyFileHandle: sessionDescriptor,
            request: sessionPreparation
        )
        try sessionDescriptor.close()
        #expect(try Data(contentsOf: projectedSource) == fixture.observedBytes)
        #expect(!FileManager.default.fileExists(
            atPath: fixture.baseRoot.appendingPathComponent("Library/Images").path
                + "/\(imageID.uuidString).iso"
        ))
        #expect(try Data(contentsOf: fixture.observedISO) == fixture.observedBytes)
        try await sessionLibrary.releaseSourceLease(try #require(sessionPreparation.sourceLease?.leaseID))
        _ = try await sessionLibrary.pruneLibrarySourceDerivedCache(
            .init(
                sourceID: sessionPreparation.sourceID,
                expectedSourceRevision: sessionPreparation.expectedSourceRevision
            ),
            commandID: UUID()
        )
        #expect(!FileManager.default.fileExists(atPath: projectedSource.path))

        let genericRequest = DaemonXPCRequest(
            payload: .prepareReferencedImage(preparation)
        )
        let genericResponse = await runtime.handle(genericRequest, client: fixture.owner)
        #expect(genericResponse.failure?.code == "invalidRequest")
        #expect(genericResponse.failure?.message.contains("dedicated read-only file-handle") == true)

        let unauthorizedRequest = DaemonXPCRequest(
            payload: .prepareReferencedImage(sessionPreparation)
        )
        let unauthorizedDescriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        let unauthorizedResponse = await runtime.prepareReferencedImage(
            unauthorizedRequest,
            readOnlyFileHandle: unauthorizedDescriptor,
            client: DaemonXPCClientIdentity(
                processIdentifier: 9_302,
                effectiveUserIdentifier: 502
            )
        )
        try unauthorizedDescriptor.close()
        #expect(unauthorizedResponse.failure?.code == "managementOwnerMismatch")

        let referenceOnlyRequest = DaemonXPCRequest(
            payload: .prepareReferencedImage(sessionPreparation)
        )
        let referenceOnlyDescriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        let referenceOnlyResponse = await runtime.prepareReferencedImage(
            referenceOnlyRequest,
            readOnlyFileHandle: referenceOnlyDescriptor,
            client: fixture.owner
        )
        try referenceOnlyDescriptor.close()
        guard case .referencedImagePrepared(let referenceOnlyResult) = try referenceOnlyResponse.successPayload(
            for: referenceOnlyRequest
        ) else {
            Issue.record("The current preparation route did not return a reference-only receipt")
            return
        }
        #expect(referenceOnlyResult.storageMode == .referenceInPlace)
        #expect(referenceOnlyResult.managedLocationID == ReferencedImagePreparationResult.referenceOnlyManagedLocationID)
        #expect(referenceOnlyResult.storedFilename.isEmpty)
        #expect(referenceOnlyResult.catalogRevision == admitted.catalogRevision)
        let unchangedLocations = try await currentStore.listImageLocations(for: imageID)
        #expect(unchangedLocations.storageMode == .referenced)
        #expect(unchangedLocations.locations.count == 1)
        #expect(!FileManager.default.fileExists(
            atPath: fixture.baseRoot.appendingPathComponent("Library/Images/(imageID.uuidString).iso").path
        ))

        let publicationPublisher = BootScriptPublisher(
            libraryRoot: fixture.baseRoot.appendingPathComponent("Library", isDirectory: true)
        )
        try await runtime.configurePublicationContextForTesting(
            publisher: publicationPublisher,
            serverAddress: "192.0.2.80",
            httpPort: 8080,
            managedLibrary: fixture.makeLibrary()
        )
        #expect(await publicationPublisher.hasPublicationSourceURL(for: imageID) == false)
        let handoffRequest = DaemonXPCRequest(
            commandID: UUID(uuidString: "DB82BE51-03F6-42E9-B5AE-52784A61A1C0")!,
            payload: .prepareReferencedImage(sessionPreparation)
        )
        let handoffDescriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        let handoffResponse = await runtime.prepareReferencedImage(
            handoffRequest,
            readOnlyFileHandle: handoffDescriptor,
            client: fixture.owner
        )
        try handoffDescriptor.close()
        guard case .referencedImagePrepared = try handoffResponse.successPayload(
            for: handoffRequest
        ) else {
            Issue.record("The active publication context did not accept the reference-only handoff")
            return
        }
        #expect(await publicationPublisher.hasPublicationSourceURL(for: imageID))

        let stopResponse = await runtime.handle(
            DaemonXPCRequest(payload: .stop(.init(
                reason: "end reference-only publication test",
                gracePeriod: 0
            ))),
            client: fixture.owner
        )
        #expect(stopResponse.failure == nil)
        #expect(await publicationPublisher.hasPublicationSourceURL(for: imageID) == false)
        let cleanupLibrary = try fixture.makeLibrary()
        let cleanup = try await cleanupLibrary.pruneLibrarySourceDerivedCache(
            .init(
                sourceID: sessionPreparation.sourceID,
                expectedSourceRevision: sessionPreparation.expectedSourceRevision
            ),
            commandID: UUID()
        )
        #expect(cleanup.prunedFileCount == 1)

        // A relaunched runtime must be able to establish a new publication
        // session, and shutdown must revoke that session rather than merely
        // releasing its cache pin. This exercises the authenticated producer
        // -> cache -> publication -> reconnect -> revoke path without
        // starting listeners or touching the installed service.
        var reconnectedPreparation = preparation
        reconnectedPreparation.sourceLease = try LibrarySourceLease.issue(
            source: currentSource,
            observation: currentObservation,
            bookmarkSHA256: admissionPayload.bookmarkSHA256,
            generation: 2,
            issuedAt: Date().addingTimeInterval(-1),
            lifetime: 120
        )
        let reconnectedRuntime = DaemonServiceRuntime(
            baseRoot: fixture.baseRoot,
            managementPolicy: fixture.policy
        )
        let reconnectedPublisher = BootScriptPublisher(
            libraryRoot: fixture.baseRoot.appendingPathComponent("Library", isDirectory: true)
        )
        try await reconnectedRuntime.configurePublicationContextForTesting(
            publisher: reconnectedPublisher,
            serverAddress: "192.0.2.80",
            httpPort: 8080,
            managedLibrary: fixture.makeLibrary()
        )
        let reconnectRequest = DaemonXPCRequest(
            commandID: UUID(uuidString: "F7C73DBD-55EE-4C34-BA6C-0BC0E9A5484B")!,
            payload: .prepareReferencedImage(reconnectedPreparation)
        )
        let reconnectDescriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        let reconnectResponse = await reconnectedRuntime.prepareReferencedImage(
            reconnectRequest,
            readOnlyFileHandle: reconnectDescriptor,
            client: fixture.owner
        )
        try reconnectDescriptor.close()
        guard case .referencedImagePrepared = try reconnectResponse.successPayload(
            for: reconnectRequest
        ) else {
            Issue.record("The reconnected runtime did not establish a reference-only publication session")
            return
        }
        let revokedLease = try #require(reconnectedPreparation.sourceLease)
        #expect(await reconnectedPublisher.hasPublicationSourceURL(for: imageID))
        try await reconnectedRuntime.shutdown()
        #expect(await reconnectedPublisher.hasPublicationSourceURL(for: imageID) == false)
        let reopenedAfterRevoke = try fixture.makeLibrary()
        let revokedKey = try OnDemandMediaCacheKey(
            sourceID: revokedLease.sourceID,
            generation: revokedLease.generation,
            relativePath: "publication/\(imageID.uuidString.lowercased()).iso",
            contentSHA256: preparation.expectedSHA256 ?? ""
        )
        let revokedReadError = await #expect(throws: OnDemandMediaCacheError.self) {
            try await reopenedAfterRevoke.readSourceDerivedMedia(
                key: revokedKey,
                lease: revokedLease
            )
        }
        #expect(revokedReadError == .leaseRevoked)
        let revokedCleanup = try await reopenedAfterRevoke.pruneLibrarySourceDerivedCache(
            .init(
                sourceID: reconnectedPreparation.sourceID,
                expectedSourceRevision: reconnectedPreparation.expectedSourceRevision
            ),
            commandID: UUID()
        )
        #expect(revokedCleanup.prunedFileCount == 1)

        let commandID = UUID(uuidString: "B172E5F7-98B0-448A-AE01-E6725CBE918B")!
        let library = try fixture.makeLibrary()
        let descriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        let result = try await library.prepareReferencedISO(
            fromReadOnlyFileHandle: descriptor,
            request: preparation,
            operationID: commandID,
            options: ImportOptions(
                inspectMountedContents: false,
                minimumFreeSpaceReserve: 0
            )
        )
        try descriptor.close()

        #expect(result.imageID == imageID)
        #expect(result.referencedLocationID == referencedLocationID)
        #expect(result.catalogRevision == admitted.catalogRevision + 1)
        #expect(result.contentSHA256 == admitted.contentSHA256)
        #expect(result.verifiedByteCount == admitted.verifiedByteCount)
        #expect(result.status != .importing)
        #expect(result.status != .failed)
        #expect(result.profileID == nil)

        let managedISO = fixture.baseRoot
            .appendingPathComponent("Library/Images", isDirectory: true)
            .appendingPathComponent(result.storedFilename)
        #expect(try Data(contentsOf: managedISO) == fixture.observedBytes)
        #expect(try Data(contentsOf: fixture.observedISO) == fixture.observedBytes)
        let finalResourceValues = try fixture.observedISO.resourceValues(forKeys: [
            .fileSizeKey,
            .contentModificationDateKey,
            .fileResourceIdentifierKey,
        ])
        #expect(finalResourceValues.fileSize == originalResourceValues.fileSize)
        #expect(finalResourceValues.contentModificationDate == originalResourceValues.contentModificationDate)
        #expect(
            sourceObservationRuntimeArchive(finalResourceValues.fileResourceIdentifier)
                == sourceObservationRuntimeArchive(originalResourceValues.fileResourceIdentifier)
        )

        let store = CatalogStore(catalogURL: fixture.catalogURL)
        let listing = try await store.listImageLocations(for: imageID)
        #expect(listing.storageMode == .hybrid)
        #expect(listing.locations.count == 2)
        let retainedReference = try #require(listing.locations.first {
            $0.id == referencedLocationID
        })
        #expect(retainedReference.ownership == .referenced)
        #expect(!retainedReference.isPrimary)
        #expect(retainedReference.bookmarkData == admissionPayload.bookmarkData)
        let managedLocation = try #require(listing.locations.first {
            $0.id == result.managedLocationID
        })
        #expect(managedLocation.ownership == .managed)
        #expect(managedLocation.isPrimary)
        #expect(managedLocation.storedFilename == result.storedFilename)
        let metadata = try await library.catalogMetadataSnapshot()
        let operation = try #require(metadata.operations.first { $0.id == commandID })
        #expect(operation.kind == .prepareReferencedImage)
        #expect(operation.phase == .complete)

        let restarted = try fixture.makeLibrary()
        let replayDescriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        let replayed = try await restarted.prepareReferencedISO(
            fromReadOnlyFileHandle: replayDescriptor,
            request: preparation,
            operationID: commandID,
            options: ImportOptions(
                inspectMountedContents: false,
                minimumFreeSpaceReserve: 0
            )
        )
        try replayDescriptor.close()
        #expect(replayed == result)
        #expect(try await store.load().images.count == 1)
        #expect(try await store.listImageLocations(for: imageID).locations.count == 2)
    }

    @Test("an expired queued reconciliation cannot commit hidden identity state")
    func deadlineExpiryBeforeCommitLeavesCatalogUnchanged() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = try await fixture.authorizedRuntime()
        let issuedAt = Date()
        let request = fixture.daemonRequest(
            issuedAt: issuedAt,
            deadline: issuedAt.addingTimeInterval(2)
        )
        let descriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        defer { try? descriptor.close() }

        try await runtime.beginHeldMutationForTesting()
        let operation = Task {
            await runtime.reconcileLibrarySourceObservation(
                request,
                readOnlyFileHandle: descriptor,
                client: fixture.owner
            )
        }
        guard try await sourceObservationRuntimeWaitForQueuedMutation(runtime) else {
            await runtime.endHeldMutationForTesting()
            _ = await operation.value
            Issue.record("Reconciliation did not reach the held mutation lane")
            return
        }
        while Date() <= request.deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        await runtime.endHeldMutationForTesting()

        let response = await operation.value
        #expect(response.failure?.code == "deadlineExceeded")
        let state = try await fixture.catalogState()
        #expect(state.source.revision == fixture.reconciliation.expectedSourceRevision)
        #expect(state.observation.identity == nil)
    }

    @Test("a scan changing the observation after hashing prevents reconciliation commit")
    func fingerprintChangeAfterHashingLeavesNoHiddenCommit() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = try await fixture.authorizedRuntime()
        let request = fixture.daemonRequest()
        let descriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        defer { try? descriptor.close() }

        try await runtime.beginHeldMutationForTesting()
        let operation = Task {
            await runtime.reconcileLibrarySourceObservation(
                request,
                readOnlyFileHandle: descriptor,
                client: fixture.owner
            )
        }
        guard try await sourceObservationRuntimeWaitForQueuedMutation(runtime) else {
            await runtime.endHeldMutationForTesting()
            _ = await operation.value
            Issue.record("Reconciliation did not reach the held mutation lane")
            return
        }

        var changedObservation = fixture.observation
        changedObservation.byteCount += 1
        changedObservation.modificationDate = changedObservation.modificationDate.addingTimeInterval(1)
        let changedAt = Date()
        try await CatalogStore(catalogURL: fixture.catalogURL).commitLibrarySourceScan(.init(
            sourceID: fixture.source.id,
            expectedSourceRevision: fixture.reconciliation.expectedSourceRevision,
            startedAt: changedAt,
            completedAt: changedAt,
            outcome: .completed,
            availability: .available,
            images: [changedObservation],
            visitedEntryCount: 1
        ))
        await runtime.endHeldMutationForTesting()

        let response = await operation.value
        #expect(response.failure?.code == "invalidRequest")
        #expect(response.failure?.message.contains("changed while its bytes were being verified") == true)
        let state = try await fixture.catalogState()
        #expect(state.source.revision == fixture.reconciliation.expectedSourceRevision + 1)
        #expect(state.observation.observationFingerprintSHA256 == changedObservation.observationFingerprintSHA256)
        #expect(state.observation.identity == nil)
    }

    @Test("in-place mutation after hashing is rejected before catalog commit")
    func inPlaceMutationAfterHashingLeavesNoHiddenCommit() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = try await fixture.authorizedRuntime()
        let request = fixture.daemonRequest()
        let descriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        defer { try? descriptor.close() }

        try await runtime.beginHeldMutationForTesting()
        let operation = Task {
            await runtime.reconcileLibrarySourceObservation(
                request,
                readOnlyFileHandle: descriptor,
                client: fixture.owner
            )
        }
        guard try await sourceObservationRuntimeWaitForQueuedMutation(runtime) else {
            await runtime.endHeldMutationForTesting()
            _ = await operation.value
            Issue.record("Reconciliation did not reach the held mutation lane")
            return
        }

        let mutationDescriptor = open(fixture.observedISO.path, O_WRONLY | O_CLOEXEC)
        #expect(mutationDescriptor >= 0)
        var changedByte = fixture.observedBytes[0] ^ 0xFF
        let writeCount = withUnsafeBytes(of: &changedByte) { bytes in
            pwrite(mutationDescriptor, bytes.baseAddress, 1, 0)
        }
        #expect(writeCount == 1)
        #expect(fsync(mutationDescriptor) == 0)
        if mutationDescriptor >= 0 { close(mutationDescriptor) }
        await runtime.endHeldMutationForTesting()

        let response = await operation.value
        #expect(response.failure?.code == "importFailed")
        let state = try await fixture.catalogState()
        #expect(state.source.revision == fixture.reconciliation.expectedSourceRevision)
        #expect(state.observation.identity == nil)
    }

    @Test("atomic path replacement after hashing is rejected before catalog commit")
    func atomicReplacementAfterHashingLeavesNoHiddenCommit() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = try await fixture.authorizedRuntime()
        let request = fixture.daemonRequest()
        let descriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        defer { try? descriptor.close() }

        try await runtime.beginHeldMutationForTesting()
        let operation = Task {
            await runtime.reconcileLibrarySourceObservation(
                request,
                readOnlyFileHandle: descriptor,
                client: fixture.owner
            )
        }
        guard try await sourceObservationRuntimeWaitForQueuedMutation(runtime) else {
            await runtime.endHeldMutationForTesting()
            _ = await operation.value
            Issue.record("Reconciliation did not reach the held mutation lane")
            return
        }

        let replacement = fixture.observedISO
            .deletingLastPathComponent()
            .appendingPathComponent("replacement.iso")
        try fixture.observedBytes.write(to: replacement)
        #expect(rename(replacement.path, fixture.observedISO.path) == 0)
        await runtime.endHeldMutationForTesting()

        let response = await operation.value
        #expect(response.failure?.code == "importFailed")
        let state = try await fixture.catalogState()
        #expect(state.source.revision == fixture.reconciliation.expectedSourceRevision)
        #expect(state.observation.identity == nil)
    }

    @Test("duplicate command replay returns the cached result without reading another descriptor")
    func duplicateCommandReplayDoesNotReverifyOrMutate() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = try await fixture.authorizedRuntime()
        let request = fixture.daemonRequest(
            commandID: UUID(uuidString: "1114BA40-823D-43D8-ACF4-59A8A625D326")!
        )
        let descriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        let first = await runtime.reconcileLibrarySourceObservation(
            request,
            readOnlyFileHandle: descriptor,
            client: fixture.owner
        )
        try descriptor.close()
        let firstResult = try sourceObservationRuntimeResult(first, for: request)

        let decoyURL = fixture.parentRoot.appendingPathComponent("descriptor-decoy.iso")
        try Data("not the selected source observation".utf8).write(to: decoyURL)
        let decoyDescriptor = try FileHandle(forReadingFrom: decoyURL)
        defer { try? decoyDescriptor.close() }
        let replay = await runtime.reconcileLibrarySourceObservation(
            request,
            readOnlyFileHandle: decoyDescriptor,
            client: fixture.owner
        )

        #expect(replay == first)
        #expect(try sourceObservationRuntimeResult(replay, for: request) == firstResult)
        let state = try await fixture.catalogState()
        #expect(state.source.revision == firstResult.sourceRevision)
        #expect(state.observation.identity == firstResult.identity)
    }

    @Test("durable replay survives runtime restart and mutable source deletion")
    func durableReplaySurvivesRestartAndSourceDeletion() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtimeA = try await fixture.authorizedRuntime()
        let request = fixture.daemonRequest(
            commandID: UUID(uuidString: "4411B28C-77DA-4714-8BA5-E0AABAB4C8B2")!
        )
        let descriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        let first = await runtimeA.reconcileLibrarySourceObservation(
            request,
            readOnlyFileHandle: descriptor,
            client: fixture.owner
        )
        try descriptor.close()
        let firstResult = try sourceObservationRuntimeResult(first, for: request)

        let removed = try await CatalogStore(catalogURL: fixture.catalogURL).removeLibrarySource(
            id: fixture.source.id,
            expectedRevision: firstResult.sourceRevision
        )
        #expect(removed)

        let decoyURL = fixture.parentRoot.appendingPathComponent("restart-decoy.iso")
        try Data("receipt replay must not read this descriptor".utf8).write(to: decoyURL)
        let decoyDescriptor = try FileHandle(forReadingFrom: decoyURL)
        defer { try? decoyDescriptor.close() }
        let runtimeB = DaemonServiceRuntime(
            baseRoot: fixture.baseRoot,
            managementPolicy: fixture.policy
        )
        let replay = await runtimeB.reconcileLibrarySourceObservation(
            request,
            readOnlyFileHandle: decoyDescriptor,
            client: fixture.owner
        )

        #expect(try sourceObservationRuntimeResult(replay, for: request) == firstResult)
        #expect(replay.completedAt == first.completedAt)
        #expect(try await CatalogStore(catalogURL: fixture.catalogURL).listLibrarySources().isEmpty)
        #expect(try await CatalogStore(catalogURL: fixture.catalogURL)
            .listDiscoveredLibraryImages(sourceID: fixture.source.id).isEmpty)
    }

    @Test("durable receipts reject command collisions and stale new commands")
    func durableReceiptRejectsCollisionAndDifferentCommand() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtimeA = try await fixture.authorizedRuntime()
        let commandID = UUID(uuidString: "07CEEBFA-4BCC-4597-A3D8-808FE9A5BD94")!
        let request = fixture.daemonRequest(commandID: commandID)
        let descriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        _ = await runtimeA.reconcileLibrarySourceObservation(
            request,
            readOnlyFileHandle: descriptor,
            client: fixture.owner
        )
        try descriptor.close()

        var collidingPayload = fixture.reconciliation
        collidingPayload.bookmarkData = Data("different-bookmark-authority".utf8)
        collidingPayload.bookmarkSHA256 = OpaqueBookmarkGrant.digest(collidingPayload.bookmarkData)
        collidingPayload.sourceLease = try sourceObservationRuntimeLease(
            for: collidingPayload,
            observationFingerprintSHA256: fixture.observation.observationFingerprintSHA256,
            contentSHA256: nil,
            byteCount: fixture.observation.byteCount
        )
        let collisionRequest = DaemonXPCRequest(
            commandID: commandID,
            payload: .reconcileLibrarySourceObservation(collidingPayload)
        )
        let decoyDescriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        defer { try? decoyDescriptor.close() }
        let runtimeB = DaemonServiceRuntime(
            baseRoot: fixture.baseRoot,
            managementPolicy: fixture.policy
        )
        let collision = await runtimeB.reconcileLibrarySourceObservation(
            collisionRequest,
            readOnlyFileHandle: decoyDescriptor,
            client: fixture.owner
        )
        #expect(collision.failure?.code == "duplicateCommand")

        let differentCommand = fixture.daemonRequest(commandID: UUID())
        let runtimeC = DaemonServiceRuntime(
            baseRoot: fixture.baseRoot,
            managementPolicy: fixture.policy
        )
        let stale = await runtimeC.reconcileLibrarySourceObservation(
            differentCommand,
            readOnlyFileHandle: decoyDescriptor,
            client: fixture.owner
        )
        #expect(stale.failure?.code == "invalidRequest")
        let state = try await fixture.catalogState()
        #expect(state.source.revision == fixture.reconciliation.expectedSourceRevision + 1)
    }
}

private struct SourceObservationRuntimeFixture {
    let parentRoot: URL
    let baseRoot: URL
    let catalogURL: URL
    let observedISO: URL
    let observedBytes: Data
    let source: LibrarySource
    let observation: DiscoveredLibraryImage
    let reconciliation: LibrarySourceObservationReconciliationRequest
    let policy: ManagementOwnerPolicy
    let owner: DaemonXPCClientIdentity
    let storage: DeterministicManagedLibraryStorage?

    static func make(
        filename: String = "observed.iso", deterministicStorage: Bool = false
    ) async throws -> Self {
        let parentRoot = FileManager.default.temporaryDirectory.appendingPathComponent(
            "PXESourceObservationRuntimeTests-\(UUID().uuidString)",
            isDirectory: true
        )
        let baseRoot = parentRoot.appendingPathComponent("Runtime", isDirectory: true)
        let libraryRoot = baseRoot.appendingPathComponent("Library", isDirectory: true)
        let storage = try deterministicStorage ? DeterministicManagedLibraryStorage(root: libraryRoot) : nil
        if let storage { _ = try storage.makeLibrary() }
        else { _ = try ManagedLibrary(root: libraryRoot, mounter: nil) }

        let sourceRoot = parentRoot.appendingPathComponent("User ISOs", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceRoot, withIntermediateDirectories: true)
        let observedISO = sourceRoot.appendingPathComponent(filename)
        let observedBytes = Data((0..<65_793).map { UInt8(truncatingIfNeeded: $0 &* 29) })
        try observedBytes.write(to: observedISO)
        let sourceBookmark = try sourceObservationRuntimeBookmark(for: sourceRoot)
        let source = LibrarySource(
            id: UUID(uuidString: "7B329A89-E73A-4AFD-BEED-C3B4E443BDF7")!,
            name: "Runtime observed ISOs",
            bookmarkData: sourceBookmark,
            folderDisplayHint: sourceRoot.lastPathComponent,
            availability: .available
        )
        let observation = try sourceObservationRuntimeObservation(
            id: UUID(uuidString: "40F339F8-5E31-4818-B1A9-7796C6949D97")!,
            sourceID: source.id,
            fileURL: observedISO
        )
        let catalogURL = libraryRoot.appendingPathComponent("catalog.sqlite3")
        let store = CatalogStore(catalogURL: catalogURL)
        try await store.upsertLibrarySource(source)
        let scanAt = Date()
        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            expectedSourceRevision: source.revision,
            startedAt: scanAt,
            completedAt: scanAt,
            outcome: .completed,
            availability: .available,
            images: [observation],
            visitedEntryCount: 1
        ))
        let persistedSource = try #require(
            try await store.listLibrarySources().first { $0.id == source.id }
        )
        let persistedObservation = try #require(
            try await store.listDiscoveredLibraryImages(sourceID: source.id).first { $0.id == observation.id }
        )
        let reconciliation = LibrarySourceObservationReconciliationRequest(
            sourceID: source.id,
            observationID: observation.id,
            expectedSourceRevision: persistedSource.revision,
            bookmarkData: try sourceObservationRuntimeBookmark(for: observedISO)
        )
        var leasedReconciliation = reconciliation
        leasedReconciliation.sourceLease = try sourceObservationRuntimeLease(
            for: leasedReconciliation,
            observationFingerprintSHA256: persistedObservation.observationFingerprintSHA256,
            contentSHA256: nil,
            byteCount: persistedObservation.byteCount
        )
        let policy = ManagementOwnerPolicy(
            store: ManagementPolicyStore(
                databaseURL: baseRoot.appendingPathComponent("State/management.sqlite3")
            ),
            verifier: SourceObservationRuntimeAuthorizationVerifier(),
            accountResolver: SourceObservationRuntimeAccountResolver()
        )
        return Self(
            parentRoot: parentRoot,
            baseRoot: baseRoot,
            catalogURL: catalogURL,
            observedISO: observedISO,
            observedBytes: observedBytes,
            source: persistedSource,
            observation: persistedObservation,
            reconciliation: leasedReconciliation,
            policy: policy,
            owner: DaemonXPCClientIdentity(
                processIdentifier: 9_301,
                effectiveUserIdentifier: 501
            ),
            storage: storage
        )
    }

    func makeLibrary() throws -> ManagedLibrary {
        if let storage { return try storage.makeLibrary() }
        return try ManagedLibrary(
            root: baseRoot.appendingPathComponent("Library", isDirectory: true),
            mounter: nil
        )
    }

    func authorizedRuntime() async throws -> DaemonServiceRuntime {
        _ = try await policy.claimInitialOwner(
            operationID: UUID(),
            proof: sourceObservationRuntimeAuthorizationProof,
            client: owner
        )
        return DaemonServiceRuntime(baseRoot: baseRoot, managementPolicy: policy)
    }

    func daemonRequest(
        commandID: UUID = UUID(),
        issuedAt: Date = Date(),
        deadline: Date? = nil
    ) -> DaemonXPCRequest {
        DaemonXPCRequest(
            commandID: commandID,
            issuedAt: issuedAt,
            deadline: deadline,
            payload: .reconcileLibrarySourceObservation(reconciliation)
        )
    }

    func catalogState() async throws -> (source: LibrarySource, observation: DiscoveredLibraryImage) {
        let store = CatalogStore(catalogURL: catalogURL)
        let currentSource = try #require(
            try await store.listLibrarySources().first { $0.id == source.id }
        )
        let currentObservation = try #require(
            try await store.listDiscoveredLibraryImages(sourceID: source.id).first { $0.id == observation.id }
        )
        return (currentSource, currentObservation)
    }
}

private let sourceObservationRuntimeAuthorizationProof = Data(repeating: 0xB4, count: 32)

private struct SourceObservationRuntimeAuthorizationVerifier: ManagementAuthorizationVerifying {
    func verifyInitialOwnerProof(_ proof: Data, callerUserIdentifier: UInt32) throws -> String {
        guard proof == sourceObservationRuntimeAuthorizationProof, callerUserIdentifier == 501 else {
            throw ServiceError.invalidConfiguration("Synthetic source-observation authorization rejected.")
        }
        return "test-source-observation-runtime"
    }
}

private struct SourceObservationRuntimeAccountResolver: LocalAccountIdentityResolving {
    func accountIdentifier(for userIdentifier: UInt32) throws -> UUID {
        guard userIdentifier == 501 else { throw ServiceError.managementOwnerMismatch }
        return UUID(uuidString: "FB263C22-6BE3-4C00-8A22-14DAE0772726")!
    }
}

private func sourceObservationRuntimeResult(
    _ response: DaemonXPCResponse,
    for request: DaemonXPCRequest
) throws -> LibrarySourceObservationReconciliationResult {
    guard case .librarySourceObservationReconciled(let result) = try response.successPayload(for: request) else {
        throw SourceObservationRuntimeTestError.unexpectedResponse
    }
    return result
}

private func sourceObservationRuntimeWaitForQueuedMutation(
    _ runtime: DaemonServiceRuntime
) async throws -> Bool {
    for _ in 0..<400 {
        if await runtime.mutationWaiterCountForTesting() == 1 { return true }
        try await Task.sleep(for: .milliseconds(5))
    }
    return false
}

private func sourceObservationRuntimeBookmark(for url: URL) throws -> Data {
    try url.bookmarkData(
        options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
        includingResourceValuesForKeys: nil,
        relativeTo: nil
    )
}

private func sourceObservationRuntimeLease(
    for request: LibrarySourceObservationReconciliationRequest,
    observationFingerprintSHA256: String,
    contentSHA256: String?,
    byteCount: Int64
) throws -> LibrarySourceLease {
    let issuedAt = Date().addingTimeInterval(-1)
    return LibrarySourceLease(
        sessionID: UUID(),
        sourceID: request.sourceID,
        sourceRevision: request.expectedSourceRevision,
        observationID: request.observationID,
        generation: 1,
        bookmarkSHA256: request.bookmarkSHA256,
        observationFingerprintSHA256: observationFingerprintSHA256,
        contentSHA256: contentSHA256,
        verifiedByteCount: byteCount,
        issuedAt: issuedAt,
        expiresAt: issuedAt.addingTimeInterval(120)
    )
}

private func sourceObservationRuntimeObservation(
    id: UUID,
    sourceID: UUID,
    fileURL: URL
) throws -> DiscoveredLibraryImage {
    let values = try fileURL.resourceValues(forKeys: [
        .fileSizeKey,
        .contentModificationDateKey,
        .fileResourceIdentifierKey,
        .volumeIdentifierKey,
    ])
    return DiscoveredLibraryImage(
        id: id,
        sourceID: sourceID,
        relativePath: fileURL.lastPathComponent,
        filename: fileURL.lastPathComponent,
        byteCount: Int64(try #require(values.fileSize)),
        modificationDate: try #require(values.contentModificationDate),
        fileResourceIdentifier: sourceObservationRuntimeArchive(values.fileResourceIdentifier),
        volumeIdentifier: sourceObservationRuntimeArchive(values.volumeIdentifier),
        discoveredAt: Date()
    )
}

private func sourceObservationRuntimeArchive(
    _ identifier: (any NSCopying & NSSecureCoding & NSObjectProtocol)?
) -> Data? {
    guard let identifier else { return nil }
    return try? NSKeyedArchiver.archivedData(
        withRootObject: identifier,
        requiringSecureCoding: true
    )
}

private func sourceObservationRuntimeSHA256(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

private func sourceObservationRuntimeDirectoryContents(_ directory: URL) throws -> [String] {
    guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
    return try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
}

private enum SourceObservationRuntimeTestError: Error {
    case unexpectedResponse
}
