import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Referenced-image preparation presentation", .serialized)
@MainActor
struct ImagePreparationPresentationTests {
    @Test("preparation is offered only for an exact available attached referenced primary")
    func exactCandidateGating() async throws {
        let fixture = makeFixture()
        fixture.service.imageLocationListingResults = [.success(fixture.listing)]
        await fixture.model.refreshImageLocations(for: fixture.imageID)

        let candidate = try #require(fixture.model.imagePreparationCandidate(for: fixture.imageID))
        #expect(candidate.referencedLocationID == fixture.locationID)
        #expect(candidate.sourceID == fixture.source.id)
        #expect(candidate.observationID == fixture.observation.id)
        #expect(candidate.expectedCatalogRevision == fixture.listing.revision)
        #expect(fixture.model.canPrepareReferencedImage(fixture.imageID))

        fixture.model.discoveredLibraryImages[0].availability = .changed
        #expect(fixture.model.imagePreparationCandidate(for: fixture.imageID) == nil)

        fixture.model.discoveredLibraryImages[0] = fixture.observation
        fixture.model.discoveredLibraryImages[0].identity?.imageLocationID = UUID()
        #expect(fixture.model.imagePreparationCandidate(for: fixture.imageID) == nil)

        fixture.model.discoveredLibraryImages[0] = fixture.observation
        fixture.model.discoveredLibraryImages[0].identity?.contentSHA256 = String(repeating: "b", count: 64)
        #expect(fixture.model.imagePreparationCandidate(for: fixture.imageID) == nil)

        fixture.model.discoveredLibraryImages[0] = fixture.observation
        fixture.model.snapshot.images[0].readiness = .ready
        #expect(fixture.model.imagePreparationCandidate(for: fixture.imageID) == nil)

        fixture.model.snapshot.images[0].readiness = .actionRequired
        fixture.model.librarySources[0].availability = .unavailable
        #expect(fixture.model.imagePreparationCandidate(for: fixture.imageID) == nil)
    }

    @Test("preparation candidate derivation is stable across repeated reads of an unchanged snapshot")
    func candidateStabilityAcrossRepeatedReads() async throws {
        let fixture = makeFixture()
        fixture.service.imageLocationListingResults = [.success(fixture.listing)]
        await fixture.model.refreshImageLocations(for: fixture.imageID)

        let first = try #require(fixture.model.imagePreparationCandidate(for: fixture.imageID))
        for _ in 0..<5 {
            let again = fixture.model.imagePreparationCandidate(for: fixture.imageID)
            #expect(again == first)
        }
    }

    @Test("opening the location manager anchors the sheet synchronously and refreshes exactly once")
    func openImageLocationManagerAnchorsThenRefreshes() async throws {
        let fixture = makeFixture()
        fixture.model.openImageLocationManager(for: fixture.imageID)
        #expect(fixture.model.imageLocationManagerImageID == fixture.imageID)
        await waitUntil {
            fixture.service.imageLocationListingCalls.count == 1
        }
        #expect(fixture.service.imageLocationListingCalls == [fixture.imageID])
    }

    @Test("an unavailable referenced primary never exposes preparation")
    func unavailablePrimaryIsNotCandidate() async {
        let fixture = makeFixture(primaryAvailability: .offline)
        fixture.service.imageLocationListingResults = [.success(fixture.listing)]
        await fixture.model.refreshImageLocations(for: fixture.imageID)

        #expect(fixture.model.imagePreparationCandidate(for: fixture.imageID) == nil)
        #expect(!fixture.model.canPrepareReferencedImage(fixture.imageID))
    }

    @Test("Ready is shown only after the refreshed authoritative snapshot reports Ready")
    func readyRequiresAuthoritativeSnapshot() async throws {
        let fixture = makeFixture()
        let managedListing = makeManagedListing(from: fixture)
        fixture.service.imageLocationListingResults = [
            .success(fixture.listing),
            .success(managedListing),
        ]
        await fixture.model.refreshImageLocations(for: fixture.imageID)
        fixture.service.referencedImagePreparationResults = [
            .success(makeResult(from: fixture, status: .ready)),
        ]
        fixture.service.refreshSnapshotResults = [
            .success(makeSnapshot(from: fixture, readiness: .ready)),
        ]
        fixture.service.librarySourceListingResults = [
            .success(.init(
                sources: [fixture.source],
                discoveredImages: [fixture.observation]
            )),
        ]

        fixture.model.prepareReferencedImage(for: fixture.imageID)
        await waitUntil {
            fixture.service.referencedImagePreparationCalls.count == 1
                && fixture.model.imagePreparationState(for: fixture.imageID) != .running
        }

        #expect(fixture.model.imagePreparationState(for: fixture.imageID) == .ready)
        #expect(fixture.model.snapshot.images.first?.readiness == .ready)
        #expect(fixture.model.imagePreparationCandidate(for: fixture.imageID) == nil)
        #expect(fixture.model.presentedError == nil)
        #expect(fixture.model.operations.history.first?.outcome == .succeeded)
        let call = try #require(fixture.service.referencedImagePreparationCalls.first)
        #expect(call.imageID == fixture.imageID)
        #expect(call.referencedLocationID == fixture.locationID)
        #expect(call.expectedCatalogRevision == fixture.listing.revision)
    }

    @Test("a committed non-Ready result remains an amber blocked presentation state")
    func nonReadySnapshotRemainsBlocked() async throws {
        let fixture = makeFixture()
        fixture.service.imageLocationListingResults = [
            .success(fixture.listing),
            .success(makeManagedListing(from: fixture)),
        ]
        await fixture.model.refreshImageLocations(for: fixture.imageID)
        fixture.service.referencedImagePreparationResults = [
            .success(makeResult(from: fixture, status: .ready)),
        ]
        fixture.service.refreshSnapshotResults = [
            .success(makeSnapshot(
                from: fixture,
                readiness: .actionRequired,
                note: "No validated boot recipe matched these exact bytes."
            )),
        ]
        fixture.service.librarySourceListingResults = [
            .success(.init(
                sources: [fixture.source],
                discoveredImages: [fixture.observation]
            )),
        ]

        fixture.model.prepareReferencedImage(for: fixture.imageID)
        await waitUntil {
            fixture.model.imagePreparationState(for: fixture.imageID) != .running
        }

        guard case .blocked(let detail) = fixture.model.imagePreparationState(for: fixture.imageID) else {
            Issue.record("Expected a blocked preparation result")
            return
        }
        #expect(detail == "No validated boot recipe matched these exact bytes.")
        #expect(fixture.model.snapshot.images.first?.readiness == .actionRequired)
        #expect(fixture.model.operations.history.first?.outcome == .succeeded)
    }

    @Test("a committed response with an unavailable snapshot converges to managed non-Ready truth")
    func unavailableRefreshConvergesToManagedTruth() async {
        let fixture = makeFixture()
        fixture.service.imageLocationListingResults = [
            .success(fixture.listing),
            .success(makeManagedListing(from: fixture)),
        ]
        await fixture.model.refreshImageLocations(for: fixture.imageID)
        fixture.service.referencedImagePreparationResults = [
            .success(makeResult(from: fixture, status: .ready)),
        ]
        var unavailable = makeSnapshot(from: fixture, readiness: .ready)
        unavailable.connectionState = .unavailable
        fixture.service.refreshSnapshotResults = [.success(unavailable)]

        fixture.model.prepareReferencedImage(for: fixture.imageID)
        await waitUntil {
            if case .blocked = fixture.model.imagePreparationState(for: fixture.imageID) {
                return true
            }
            return false
        }

        guard case .blocked = fixture.model.imagePreparationState(for: fixture.imageID) else {
            Issue.record("Expected the visible managed copy to replace the transient refresh failure")
            return
        }
        #expect(fixture.model.snapshot.images.first?.readiness == .actionRequired)
        #expect(fixture.model.presentedError == nil)
        #expect(fixture.service.imageLocationListingCalls.count == 2)
        guard case .failed = fixture.model.operations.history.first?.outcome else {
            Issue.record("Expected the local operation to record a failed outcome")
            return
        }
    }

    @Test("cancelling preparation cancels the in-flight descriptor request without an alert")
    func cancellation() async {
        let fixture = makeFixture()
        fixture.service.imageLocationListingResults = [.success(fixture.listing)]
        await fixture.model.refreshImageLocations(for: fixture.imageID)
        let preparedResult = makeResult(from: fixture, status: .ready)
        fixture.service.referencedImagePreparationHandler = { _, _, _, _, _ in
            try await Task.sleep(for: .seconds(60))
            return preparedResult
        }

        fixture.model.prepareReferencedImage(for: fixture.imageID)
        await waitUntil {
            fixture.service.referencedImagePreparationCalls.count == 1
                && fixture.model.imagePreparationState(for: fixture.imageID) == .running
        }
        #expect(!fixture.model.canBeginPrivilegedOperation)
        fixture.model.cancelImagePreparation(for: fixture.imageID)
        await waitUntil {
            fixture.model.imagePreparationState(for: fixture.imageID) == .cancelled
        }

        #expect(fixture.model.presentedError == nil)
        #expect(fixture.model.canBeginPrivilegedOperation)
        #expect(fixture.service.refreshSnapshotCalls == 0)
        #expect(fixture.model.operations.history.first?.outcome == .cancelled)
    }

    @Test("a failed preparation can retry from the still-exact candidate")
    func failureCanRetry() async {
        let fixture = makeFixture()
        fixture.service.imageLocationListingResults = [
            .success(fixture.listing),
            .success(makeManagedListing(from: fixture)),
        ]
        await fixture.model.refreshImageLocations(for: fixture.imageID)
        fixture.service.referencedImagePreparationResults = [
            .failure(PreparationTestError.copyFailed),
        ]

        fixture.model.prepareReferencedImage(for: fixture.imageID)
        await waitUntil {
            fixture.model.imagePreparationState(for: fixture.imageID) != .running
        }
        guard case .failed(let detail) = fixture.model.imagePreparationState(for: fixture.imageID) else {
            Issue.record("Expected an inline failure state")
            return
        }
        #expect(detail.contains("copy failed"))
        #expect(fixture.model.imagePreparationCandidate(for: fixture.imageID) != nil)

        fixture.service.referencedImagePreparationResults = [
            .success(makeResult(from: fixture, status: .ready)),
        ]
        fixture.service.refreshSnapshotResults = [
            .success(makeSnapshot(from: fixture, readiness: .ready)),
        ]
        fixture.service.librarySourceListingResults = [
            .success(.init(
                sources: [fixture.source],
                discoveredImages: [fixture.observation]
            )),
        ]

        fixture.model.prepareReferencedImage(for: fixture.imageID)
        await waitUntil {
            fixture.service.referencedImagePreparationCalls.count == 2
                && fixture.model.imagePreparationState(for: fixture.imageID) != .running
        }

        #expect(fixture.model.imagePreparationState(for: fixture.imageID) == .ready)
    }

    private func makeFixture(
        primaryAvailability: ImageLocationAvailability = .available
    ) -> Fixture {
        let now = Date(timeIntervalSince1970: 60_000)
        let imageID = UUID(uuidString: "A1000000-0000-0000-0000-000000000001")!
        let locationID = UUID(uuidString: "A1000000-0000-0000-0000-000000000002")!
        let digest = String(repeating: "a", count: 64)
        let bookmark = Data("source-bookmark".utf8)
        let source = StudioLibrarySource(
            id: UUID(uuidString: "A1000000-0000-0000-0000-000000000003")!,
            name: "Install Media",
            isEnabled: true,
            bookmarkData: bookmark,
            bookmarkSHA256: LibrarySource.digest(bookmark),
            folderDisplayHint: "Install Media",
            availability: .available,
            revision: 7
        )
        let coreObservation = DiscoveredLibraryImage(
            id: UUID(uuidString: "A1000000-0000-0000-0000-000000000004")!,
            sourceID: source.id,
            relativePath: "linux/ubuntu-server.iso",
            filename: "ubuntu-server.iso",
            byteCount: 4_096,
            modificationDate: now.addingTimeInterval(-20),
            discoveredAt: now.addingTimeInterval(-10),
            availability: .available,
            lastSeenAt: now.addingTimeInterval(-5)
        )
        var observation = StudioDiscoveredLibraryImage(
            core: coreObservation,
            sourceName: source.name
        )
        observation.identity = LibrarySourceObservationIdentity(
            state: .attached,
            observationFingerprintSHA256: coreObservation.observationFingerprintSHA256,
            contentSHA256: digest,
            verifiedByteCount: coreObservation.byteCount,
            verifiedAt: now,
            canonicalImageID: imageID,
            imageLocationID: locationID
        )
        let listing = ImageLocationDisclosureListing(
            revision: 11,
            canonicalImageID: imageID,
            canonicalDisplayName: "Ubuntu Server",
            locations: [
                ImageLocationDisclosure(
                    id: locationID,
                    canonicalImageID: imageID,
                    ownership: .referenced,
                    volumeIdentifierHint: "Install Media",
                    availability: primaryAvailability,
                    isPrimary: true,
                    verifiedAt: now,
                    createdAt: now.addingTimeInterval(-30)
                ),
            ]
        )
        var snapshot = StudioSnapshot.empty
        snapshot.connectionState = .available
        snapshot.phase = .offline
        snapshot.authoritativeActiveWorkCount = 0
        snapshot.generatedAt = now
        snapshot.staleAfter = 30
        snapshot.revision = 10
        snapshot.images = [
            StudioBootImage(
                id: imageID,
                name: "Ubuntu Server",
                release: "Unknown release",
                family: .custom,
                architecture: "unknown",
                sizeBytes: coreObservation.byteCount,
                readiness: .actionRequired,
                secureBoot: false,
                checksum: digest,
                importedAt: now
            ),
        ]
        let service = StudioServiceStub()
        service.initialSnapshot = snapshot
        let model = StudioAppModel(service: service, currentDate: { now })
        model.helperStatus = .enabled
        model.hasManagementOwner = true
        model.librarySources = [source]
        model.discoveredLibraryImages = [observation]
        return Fixture(
            model: model,
            service: service,
            imageID: imageID,
            locationID: locationID,
            source: source,
            observation: observation,
            listing: listing
        )
    }

    private func makeResult(
        from fixture: Fixture,
        status: BootImageStatus
    ) -> ReferencedImagePreparationResult {
        let identity = fixture.observation.identity!
        return ReferencedImagePreparationResult(
            commandID: UUID(),
            imageID: fixture.imageID,
            referencedLocationID: fixture.locationID,
            managedLocationID: UUID(),
            sourceID: fixture.source.id,
            observationID: fixture.observation.id,
            sourceRevision: fixture.source.revision,
            observationFingerprintSHA256: identity.observationFingerprintSHA256,
            contentSHA256: identity.contentSHA256,
            verifiedByteCount: identity.verifiedByteCount,
            storedFilename: "ubuntu-server-managed.iso",
            catalogRevision: fixture.listing.revision + 1,
            status: status,
            profileID: status == .ready ? UUID() : nil
        )
    }

    private func makeSnapshot(
        from fixture: Fixture,
        readiness: StudioImageReadiness,
        note: String? = nil
    ) -> StudioSnapshot {
        var snapshot = fixture.model.snapshot
        snapshot.revision += 1
        snapshot.generatedAt = snapshot.generatedAt.addingTimeInterval(1)
        snapshot.images[0].readiness = readiness
        snapshot.images[0].note = note
        return snapshot
    }

    private func makeManagedListing(
        from fixture: Fixture
    ) -> ImageLocationDisclosureListing {
        ImageLocationDisclosureListing(
            revision: fixture.listing.revision + 1,
            canonicalImageID: fixture.imageID,
            canonicalDisplayName: "Ubuntu Server",
            locations: [
                ImageLocationDisclosure(
                    id: UUID(),
                    canonicalImageID: fixture.imageID,
                    ownership: .managed,
                    storedFilename: "ubuntu-server-managed.iso",
                    availability: .available,
                    isPrimary: true,
                    verifiedAt: fixture.observation.identity?.verifiedAt,
                    createdAt: fixture.observation.identity?.verifiedAt ?? .now
                ),
                ImageLocationDisclosure(
                    id: fixture.locationID,
                    canonicalImageID: fixture.imageID,
                    ownership: .referenced,
                    volumeIdentifierHint: "Install Media",
                    availability: .available,
                    isPrimary: false,
                    verifiedAt: fixture.observation.identity?.verifiedAt,
                    createdAt: fixture.observation.identity?.verifiedAt ?? .now
                ),
            ]
        )
    }

    private func waitUntil(
        timeout: Duration = .seconds(2),
        condition: @escaping @MainActor () -> Bool
    ) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while !condition() {
            guard clock.now < deadline else {
                Issue.record("Timed out waiting for referenced-image preparation state")
                return
            }
            await Task.yield()
        }
    }
}

@MainActor
private struct Fixture {
    let model: StudioAppModel
    let service: StudioServiceStub
    let imageID: UUID
    let locationID: UUID
    let source: StudioLibrarySource
    let observation: StudioDiscoveredLibraryImage
    let listing: ImageLocationDisclosureListing
}

private enum PreparationTestError: LocalizedError {
    case copyFailed

    var errorDescription: String? {
        switch self {
        case .copyFailed: "The managed copy failed."
        }
    }
}
