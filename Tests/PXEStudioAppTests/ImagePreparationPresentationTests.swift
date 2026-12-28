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

        prepareCurrentImage(fixture)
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

        prepareCurrentImage(fixture)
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

    @Test("a newer heartbeat can supersede the status read after preparation commits", arguments: [true, false])
    func supersededPreparationStatus(ready: Bool) async {
        let fixture = makeFixture()
        fixture.service.imageLocationListingResults = [.success(fixture.listing), .success(fixture.listing)]
        await fixture.model.refreshImageLocations(for: fixture.imageID)
        fixture.service.referencedImagePreparationResults = [.success(makeResult(from: fixture, status: .ready))]
        let order = StudioStatusReadOrder()
        let earlier = makeSnapshot(from: fixture, readiness: .actionRequired, note: "Earlier status")
        var observed = makeSnapshot(
            from: fixture,
            readiness: ready ? .ready : .actionRequired,
            note: "Review the boot recipe."
        )
        observed.revision += 1
        let model = fixture.model
        fixture.service.refreshSnapshotHandler = {
            try await order.perform { _ in
                _ = model.applySnapshot(earlier)
                let heartbeat = try await order.perform { _ in observed }
                _ = model.applySnapshot(heartbeat)
                return observed
            }
        }
        defer { fixture.service.refreshSnapshotHandler = nil }

        prepareCurrentImage(fixture)
        await waitUntil { model.imagePreparationState(for: fixture.imageID) != .running }

        let expected: StudioImagePreparationState = ready ? .ready : .blocked("Review the boot recipe.")
        #expect(model.imagePreparationState(for: fixture.imageID) == expected)
        #expect(model.operations.history.first?.outcome == .succeeded)
        #expect(model.presentedError == nil)
        #expect(fixture.service.imageLocationListingCalls.count == 2)
    }

    @Test("an interrupted status read waits for current evidence without repeating preparation", arguments: [true, false])
    func committedPreparationNeedsStatus(ready: Bool) async {
        let fixture = makeFixture()
        let model = fixture.model
        fixture.service.imageLocationListingResults = [
            .success(fixture.listing),
            .success(ready ? makeManagedListing(from: fixture) : fixture.listing),
        ]
        await model.refreshImageLocations(for: fixture.imageID)
        fixture.service.referencedImagePreparationResults = [.success(makeResult(from: fixture, status: .ready))]
        fixture.service.refreshSnapshotResults = [.failure(CancellationError())]

        prepareCurrentImage(fixture)
        await waitUntil { model.imagePreparationState(for: fixture.imageID) != .running }

        #expect(model.imagePreparationState(for: fixture.imageID) == .awaitingRefresh)
        #expect(model.snapshot.images.first?.readiness == .actionRequired)
        #expect(!model.canPrepareReferencedImage(fixture.imageID))
        #expect(model.operations.history.first?.outcome == .succeeded)
        #expect(model.presentedError == nil)
        var stale = makeSnapshot(from: fixture, readiness: .ready)
        stale.generatedAt = stale.generatedAt.addingTimeInterval(-stale.staleAfter - 1)
        #expect(model.applySnapshot(stale))
        #expect(model.imagePreparationState(for: fixture.imageID) == .awaitingRefresh)

        var current = makeSnapshot(
            from: fixture,
            readiness: ready ? .ready : .actionRequired,
            note: "Verify the source."
        )
        current.generatedAt = fixture.service.initialSnapshot.generatedAt
        fixture.service.refreshSnapshotResults = [.success(current)]
        model.reconcileServiceState()
        await waitUntil { fixture.service.refreshSnapshotCalls == 2 }

        let expected: StudioImagePreparationState = ready ? .ready : .blocked("Verify the source.")
        #expect(model.imagePreparationState(for: fixture.imageID) == expected)
        #expect(model.canPrepareReferencedImage(fixture.imageID) == !ready)
        #expect(model.operations.history.first?.outcome == .succeeded)
        #expect(fixture.service.referencedImagePreparationCalls.count == 1)
    }

    @Test("cancelling queued preparation never asks the helper to open the image")
    func cancelBeforeDispatch() async {
        let fixture = makeFixture()
        let model = fixture.model
        fixture.service.imageLocationListingResults = [.success(fixture.listing)]
        await model.refreshImageLocations(for: fixture.imageID)
        prepareCurrentImage(fixture)
        model.cancelImagePreparation(for: fixture.imageID)
        await waitUntil { model.imagePreparationState(for: fixture.imageID) != .running }

        #expect(fixture.service.referencedImagePreparationCalls.isEmpty)
        #expect(fixture.service.refreshSnapshotCalls == 0)
        #expect(model.operations.history.first?.outcome == .cancelled)
        #expect(model.presentedError == nil)
    }

    @Test("in-process preparation checks status again just before opening the ISO")
    func staleBeforeDispatch() async {
        let fixture = makeFixture()
        let model = fixture.model
        fixture.service.requiresEnabledHelper = false
        fixture.service.imageLocationListingResults = [.success(fixture.listing)]
        await model.refreshImageLocations(for: fixture.imageID)
        #expect(model.canPrepareReferencedImage(fixture.imageID))

        prepareCurrentImage(fixture)
        var stale = makeSnapshot(from: fixture, readiness: .actionRequired)
        stale.generatedAt = stale.generatedAt.addingTimeInterval(-stale.staleAfter - 1)
        #expect(model.applySnapshot(stale))
        await waitUntil { model.imagePreparationState(for: fixture.imageID) != .running }

        #expect(fixture.service.referencedImagePreparationCalls.isEmpty)
        #expect(model.operations.history.first?.outcome == .cancelled)
        #expect(!model.canStartReferencedImagePreparation)
        #expect(model.imagePreparationHelp(candidateIsAvailable: true).contains("Refresh service status"))
    }

    enum Interruption: CaseIterable, Sendable { case sleep, failedWake, currentWake }

    @Test("a retired preparation status read cannot replace sleep or wake evidence",
          arguments: Interruption.allCases, [false, true])
    func retiredPreparationRead(interruption: Interruption, lateFailure: Bool) async {
        let fixture = makeFixture()
        let model = fixture.model
        let service = fixture.service
        defer {
            service.refreshSnapshotHandler = nil
            model.prepareForApplicationTermination()
        }
        service.imageLocationListingResults = [.success(fixture.listing), .success(fixture.listing)]
        await model.refreshImageLocations(for: fixture.imageID)
        service.referencedImagePreparationResults = [
            .success(makeResult(from: fixture, status: .ready, referenceInPlace: true)),
        ]
        let current = makeSnapshot(from: fixture, readiness: .actionRequired, note: "Review this ISO.")
        var retired = makeSnapshot(from: fixture, readiness: .ready)
        retired.revision = current.revision + 1
        service.refreshSnapshotHandler = {
            if service.refreshSnapshotCalls > 1 {
                if interruption == .failedWake { throw StudioServiceError.helperUnavailable }
                return current
            }
            model.handleSystemSleep()
            if interruption != .sleep {
                // Offline wake can issue both an idle read and reconciliation.
                model.handleSystemWake()
                await waitUntil {
                    interruption == .currentWake
                        ? model.snapshot.revision == current.revision
                        : service.refreshSnapshotCalls >= 2 && model.snapshot.connectionState == .unavailable
                }
            }
            if lateFailure { throw StudioServiceError.helperUnavailable }
            return retired
        }
        prepareCurrentImage(fixture)
        await waitUntil { model.imagePreparationState(for: fixture.imageID) != .running }

        let expected: StudioImagePreparationState = interruption == .currentWake
            ? .blocked("Review this ISO.") : .awaitingRefresh
        #expect(model.imagePreparationState(for: fixture.imageID) == expected)
        #expect(model.operations.history.first?.outcome == .succeeded)
        #expect(model.snapshot.images.first?.readiness == .actionRequired)
        #expect(model.snapshot.revision < retired.revision)
        #expect(service.referencedImagePreparationCalls.count == 1)
        #expect(model.presentedError == nil)
    }

    @Test("stale rows cannot remove a pending check or promote a blocked image to Ready")
    func stalePreparationEvidence() async {
        let fixture = makeFixture()
        let model = fixture.model
        fixture.service.imageLocationListingResults = [.success(fixture.listing), .success(fixture.listing)]
        await model.refreshImageLocations(for: fixture.imageID)
        fixture.service.referencedImagePreparationResults = [
            .success(makeResult(from: fixture, status: .ready, referenceInPlace: true)),
        ]
        fixture.service.refreshSnapshotResults = [.failure(CancellationError())]
        prepareCurrentImage(fixture)
        await waitUntil { model.imagePreparationState(for: fixture.imageID) != .running }

        var current = makeSnapshot(from: fixture, readiness: .actionRequired, note: "Check the recipe.")
        var absent = current
        absent.connectionState = .unavailable
        absent.images = []
        #expect(model.applySnapshot(absent))
        #expect(model.imagePreparationState(for: fixture.imageID) == .awaitingRefresh)
        current.revision += 1
        #expect(model.applySnapshot(current))
        #expect(model.imagePreparationState(for: fixture.imageID) == .blocked("Check the recipe."))

        var old = makeSnapshot(from: fixture, readiness: .ready)
        old.generatedAt = old.generatedAt.addingTimeInterval(-old.staleAfter - 1)
        #expect(model.applySnapshot(old))
        #expect(model.imagePreparationState(for: fixture.imageID) == .blocked("Check the recipe."))
        old.revision += 1
        old.generatedAt = current.generatedAt
        #expect(model.applySnapshot(old))
        #expect(model.imagePreparationState(for: fixture.imageID) == .ready)
        old.revision += 1
        old.connectionState = .unavailable
        #expect(model.applySnapshot(old))
        #expect(model.imagePreparationState(for: fixture.imageID) == .awaitingRefresh)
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

        prepareCurrentImage(fixture)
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

        prepareCurrentImage(fixture)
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

        prepareCurrentImage(fixture)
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

        prepareCurrentImage(fixture)
        await waitUntil {
            fixture.service.referencedImagePreparationCalls.count == 2
                && fixture.model.imagePreparationState(for: fixture.imageID) != .running
        }

        #expect(fixture.model.imagePreparationState(for: fixture.imageID) == .ready)
    }

    enum ChangedPreparation: CaseIterable, Sendable { case folder, access, catalog, observation }

    @Test("review covers the exact folder access, observation and image locations",
          arguments: ChangedPreparation.allCases)
    func reviewChangedBeforeApproval(_ change: ChangedPreparation) async throws {
        let fixture = makeFixture()
        let model = fixture.model
        fixture.service.imageLocationListingResults = [.success(fixture.listing)]
        await model.refreshImageLocations(for: fixture.imageID)
        let reviewed = try #require(model.imagePreparationCandidate(for: fixture.imageID))
        switch change {
        case .folder:
            model.librarySources[0].revision += 1
        case .access:
            model.librarySources[0].bookmarkSHA256 = String(repeating: "d", count: 64)
        case .observation:
            model.discoveredLibraryImages[0].identity?.observationFingerprintSHA256 = String(repeating: "e", count: 64)
        case .catalog:
            fixture.service.imageLocationListingResults = [.success(.init(
                revision: fixture.listing.revision + 1,
                canonicalImageID: fixture.imageID,
                canonicalDisplayName: fixture.listing.canonicalDisplayName,
                locations: fixture.listing.locations
            ))]
            await model.refreshImageLocations(for: fixture.imageID)
        }
        #expect(model.imagePreparationCandidate(for: fixture.imageID) != reviewed)

        model.prepareReferencedImage(reviewed)
        await waitUntil { model.imagePreparationState(for: fixture.imageID) != .running }
        #expect(fixture.service.referencedImagePreparationCalls.isEmpty)
        #expect(fixture.service.refreshSnapshotCalls == 0)
        #expect(model.operations.history.isEmpty)
        #expect(model.presentedError?.contains("review") == true)
    }

    private func prepareCurrentImage(_ fixture: Fixture) {
        guard let candidate = fixture.model.imagePreparationCandidate(for: fixture.imageID) else {
            Issue.record("Expected a current referenced image to review")
            return
        }
        fixture.model.prepareReferencedImage(candidate)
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
        let model = StudioAppModel(service: service, interfaceDiscovery: { [] }, currentDate: { now })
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
        status: BootImageStatus,
        referenceInPlace: Bool = false
    ) -> ReferencedImagePreparationResult {
        let identity = fixture.observation.identity!
        return ReferencedImagePreparationResult(
            commandID: UUID(),
            imageID: fixture.imageID,
            referencedLocationID: fixture.locationID,
            managedLocationID: referenceInPlace ? ReferencedImagePreparationResult.referenceOnlyManagedLocationID : UUID(),
            sourceID: fixture.source.id,
            observationID: fixture.observation.id,
            sourceRevision: fixture.source.revision,
            observationFingerprintSHA256: identity.observationFingerprintSHA256,
            contentSHA256: identity.contentSHA256,
            verifiedByteCount: identity.verifiedByteCount,
            storedFilename: referenceInPlace ? "" : "ubuntu-server-managed.iso",
            catalogRevision: referenceInPlace ? fixture.listing.revision : fixture.listing.revision + 1,
            status: status,
            profileID: !referenceInPlace && status == .ready ? UUID() : nil,
            storageMode: referenceInPlace ? .referenceInPlace : .managedCopy
        )
    }

    private func makeSnapshot(
        from fixture: Fixture,
        readiness: StudioImageReadiness,
        note: String? = nil
    ) -> StudioSnapshot {
        var snapshot = fixture.model.snapshot
        snapshot.revision += 1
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
