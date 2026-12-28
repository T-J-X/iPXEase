import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Image location presentation", .serialized)
@MainActor
struct ImageLocationPresentationTests {
    @Test("location loads remain isolated by canonical image")
    func perImageLoadIsolation() async {
        let firstImageID = UUID(uuidString: "81000000-0000-0000-0000-000000000001")!
        let secondImageID = UUID(uuidString: "81000000-0000-0000-0000-000000000002")!
        let first = makeListing(imageID: firstImageID, revision: 3, displayName: "Rescue Linux")
        let second = makeListing(imageID: secondImageID, revision: 8, displayName: "Windows Setup")
        let service = StudioServiceStub()
        service.imageLocationListingResults = [.success(first), .success(second)]
        let model = makeAuthorizedModel(
            service: service,
            imageIDs: [firstImageID, secondImageID]
        )

        await model.refreshImageLocations(for: firstImageID)
        await model.refreshImageLocations(for: secondImageID)

        #expect(service.imageLocationListingCalls == [firstImageID, secondImageID])
        #expect(model.imageLocationState(for: firstImageID).value == first)
        #expect(model.imageLocationState(for: firstImageID).revision == first.revision)
        #expect(model.imageLocationState(for: secondImageID).value == second)
        #expect(model.imageLocationState(for: secondImageID).revision == second.revision)
        #expect(model.imageLocationState(for: firstImageID).freshness == .current)
        #expect(model.imageLocationState(for: secondImageID).freshness == .current)
    }

    @Test("a failed refresh retains the last authoritative listing as stale")
    func refreshFailureRetainsStaleListing() async {
        let imageID = UUID(uuidString: "82000000-0000-0000-0000-000000000001")!
        let listing = makeListing(imageID: imageID, revision: 5, displayName: "Ubuntu 26.04")
        let service = StudioServiceStub()
        service.imageLocationListingResults = [
            .success(listing),
            .failure(LocationTestError.refreshFailed),
        ]
        let model = makeAuthorizedModel(service: service, imageIDs: [imageID])

        await model.refreshImageLocations(for: imageID)
        await model.refreshImageLocations(for: imageID)

        let state = model.imageLocationState(for: imageID)
        #expect(service.imageLocationListingCalls == [imageID, imageID])
        #expect(state.value == listing)
        #expect(state.revision == listing.revision)
        #expect(state.freshness == .stale)
        #expect(state.failure?.message.contains("location refresh failed") == true)
        #expect(model.presentedError == nil)
    }

    enum ReferenceChange: CaseIterable, Sendable { case scopeChanged, replaced, removed }

    @Test("detachment cannot adopt a later location review", arguments: ReferenceChange.allCases)
    func staleDetachment(_ change: ReferenceChange) async {
        let imageID = UUID()
        let reviewed = makeReferencedLocation(id: UUID(), imageID: imageID, hint: "Reviewed")
        let other = makeReferencedLocation(id: UUID(), imageID: imageID, hint: "Other")
        let initial = makeListing(imageID: imageID, revision: 17, displayName: "Installer",
                                  secondaryLocations: [reviewed, other])
        var current = initial
        switch change {
        case .scopeChanged:
            current.revision += 1
            current.locations.removeLast()
        case .replaced:
            current.locations[1].volumeIdentifierHint = "Replacement"
        case .removed:
            current.revision += 1
            current.locations.removeAll { $0.id == reviewed.id }
        }
        let service = StudioServiceStub()
        service.imageLocationListingResults = [.success(initial), .success(current)]
        let model = makeAuthorizedModel(service: service, imageIDs: [imageID])
        await model.refreshImageLocations(for: imageID)
        await model.refreshImageLocations(for: imageID)
        model.detachImageLocation(reviewed, from: initial)
        await waitUntil { !model.isImageLocationOperationRunning(imageID) }
        #expect(service.imageLocationDetachmentCalls.isEmpty)
        #expect(model.presentedError?.contains("Review") == true)
        #expect(model.imageLocationState(for: imageID).value == current)
    }

    @Test("detach forwards the current revision and installs the returned listing")
    func detachUsesCurrentRevisionAndAuthoritativeResult() async {
        let imageID = UUID(uuidString: "83000000-0000-0000-0000-000000000001")!
        let referencedID = UUID(uuidString: "83000000-0000-0000-0000-000000000002")!
        let retainedReferenceID = UUID(uuidString: "83000000-0000-0000-0000-000000000003")!
        let reviewed = makeReferencedLocation(id: referencedID, imageID: imageID, hint: "Installer SSD")
        let initial = makeListing(
            imageID: imageID,
            revision: 17,
            displayName: "Fedora Workstation",
            secondaryLocations: [
                reviewed,
                makeReferencedLocation(id: retainedReferenceID, imageID: imageID, hint: "Archive Disk"),
            ]
        )
        let returned = makeListing(
            imageID: imageID,
            revision: 18,
            displayName: "Fedora Workstation",
            secondaryLocations: [
                makeReferencedLocation(
                    id: retainedReferenceID,
                    imageID: imageID,
                    hint: "Archive Disk",
                    availability: .offline
                ),
            ]
        )
        let service = StudioServiceStub()
        service.imageLocationListingResults = [.success(initial)]
        service.imageLocationMutationResults = [.success(returned)]
        let model = makeAuthorizedModel(service: service, imageIDs: [imageID])

        await model.refreshImageLocations(for: imageID)
        model.detachImageLocation(reviewed, from: initial)
        await waitUntil {
            service.imageLocationDetachmentCalls.count == 1
                && !model.isImageLocationOperationRunning(imageID)
        }

        let call = service.imageLocationDetachmentCalls.first
        #expect(call?.locationID == referencedID)
        #expect(call?.imageID == imageID)
        #expect(call?.expectedRevision == initial.revision)
        #expect(model.imageLocationState(for: imageID).value == returned)
        #expect(model.imageLocationState(for: imageID).revision == returned.revision)
        #expect(model.imageLocationState(for: imageID).freshness == .current)
    }

    @Test("primary selection is offline-only and forwards the current revision")
    func primarySelectionGatingAndRevision() async {
        let imageID = UUID(uuidString: "84000000-0000-0000-0000-000000000001")!
        let originalPrimaryID = UUID(uuidString: "84000000-0000-0000-0000-000000000002")!
        let replacementPrimaryID = UUID(uuidString: "84000000-0000-0000-0000-000000000003")!
        let initial = makeManagedListing(
            imageID: imageID,
            revision: 23,
            displayName: "Windows 11",
            primaryID: originalPrimaryID,
            secondaryID: replacementPrimaryID
        )
        let returned = makeManagedListing(
            imageID: imageID,
            revision: 24,
            displayName: "Windows 11 Pro",
            primaryID: replacementPrimaryID,
            secondaryID: originalPrimaryID
        )
        var unavailable = initial
        unavailable.locations[1].availability = .missing
        let service = StudioServiceStub()
        service.imageLocationListingResults = [.success(unavailable), .success(initial)]
        service.imageLocationMutationResults = [.success(returned)]
        let model = makeAuthorizedModel(service: service, imageIDs: [imageID])

        await model.refreshImageLocations(for: imageID)

        #expect(model.canSelectPrimaryImageLocation)
        model.setPrimaryImageLocation(replacementPrimaryID, for: imageID)
        #expect(service.imageLocationPrimaryCalls.isEmpty)
        #expect(model.presentedError?.contains("available secondary managed copy") == true)

        await model.refreshImageLocations(for: imageID)

        model.snapshot.phase = .online
        model.snapshot.authoritativeActiveWorkCount = 0
        #expect(!model.canSelectPrimaryImageLocation)
        model.setPrimaryImageLocation(replacementPrimaryID, for: imageID)
        #expect(service.imageLocationPrimaryCalls.isEmpty)
        #expect(model.presentedError?.contains("Stop PXE services") == true)

        model.snapshot.phase = .offline
        model.snapshot.authoritativeActiveWorkCount = 1
        #expect(!model.canSelectPrimaryImageLocation)
        model.setPrimaryImageLocation(replacementPrimaryID, for: imageID)
        #expect(service.imageLocationPrimaryCalls.isEmpty)

        model.snapshot.authoritativeActiveWorkCount = 0
        #expect(model.canSelectPrimaryImageLocation)
        model.setPrimaryImageLocation(replacementPrimaryID, for: imageID)
        await waitUntil {
            service.imageLocationPrimaryCalls.count == 1
                && !model.isImageLocationOperationRunning(imageID)
        }

        let call = service.imageLocationPrimaryCalls.first
        #expect(call?.locationID == replacementPrimaryID)
        #expect(call?.imageID == imageID)
        #expect(call?.expectedRevision == initial.revision)
        #expect(model.imageLocationState(for: imageID).value == returned)
        #expect(model.imageLocationState(for: imageID).revision == returned.revision)
    }

    @Test("managed-copy deletion is offered only for an available nonprimary managed copy")
    func managedCopyDeletionEligibilityAndExactPreflight() async {
        let imageID = UUID(uuidString: "85000000-0000-0000-0000-000000000001")!
        let primaryID = UUID(uuidString: "85000000-0000-0000-0000-000000000002")!
        let removableID = UUID(uuidString: "85000000-0000-0000-0000-000000000003")!
        let unavailableID = UUID(uuidString: "85000000-0000-0000-0000-000000000004")!
        let referencedID = UUID(uuidString: "85000000-0000-0000-0000-000000000005")!
        let legacyID = UUID(uuidString: "85000000-0000-0000-0000-000000000006")!
        var listing = makeManagedListing(
            imageID: imageID,
            revision: 31,
            displayName: "Ubuntu Rescue",
            primaryID: primaryID,
            secondaryID: removableID
        )
        var unavailable = listing.locations[1]
        unavailable.id = unavailableID
        unavailable.storedFilename = "unavailable.iso"
        unavailable.availability = .missing
        let referenced = makeReferencedLocation(
            id: referencedID,
            imageID: imageID,
            hint: "Installer SSD"
        )
        let legacy = ImageLocationDisclosure(
            id: legacyID,
            canonicalImageID: imageID,
            ownership: .legacyHybrid,
            storedFilename: "legacy.iso",
            volumeIdentifierHint: "Legacy Disk",
            availability: .available,
            isPrimary: false,
            createdAt: Date(timeIntervalSince1970: 48_002)
        )
        listing.locations.append(contentsOf: [unavailable, referenced, legacy])

        let consequence = ManagedCopyRemovalConsequence(
            canonicalDisplayName: listing.canonicalDisplayName,
            affectedLocation: listing.locations[1],
            remainingLocations: listing.locations.filter { $0.id != removableID },
            reclaimedByteCount: 8_589_934_592
        )
        let preflight = makeManagedCopyRemovalPreflight(
            listing: listing,
            consequence: consequence
        )
        let service = StudioServiceStub()
        service.imageLocationListingResults = [.success(listing)]
        service.managedCopyRemovalPreflightResults = [.success(preflight)]
        let model = makeAuthorizedModel(service: service, imageIDs: [imageID])

        await model.refreshImageLocations(for: imageID)

        #expect(!model.canDeleteManagedCopy(listing.locations[0]))
        #expect(model.canDeleteManagedCopy(listing.locations[1]))
        #expect(!model.canDeleteManagedCopy(unavailable))
        #expect(!model.canDeleteManagedCopy(referenced))
        #expect(!model.canDeleteManagedCopy(legacy))

        model.prepareManagedCopyRemoval(removableID, from: imageID)
        await waitUntil {
            service.managedCopyRemovalPreflightCalls.count == 1
                && !model.isImageLocationOperationRunning(imageID)
        }

        #expect(service.managedCopyRemovalPreflightCalls.first?.imageID == imageID)
        #expect(service.managedCopyRemovalPreflightCalls.first?.locationID == removableID)
        #expect(model.managedCopyRemovalConfirmation?.imageID == imageID)
        #expect(
            model.managedCopyRemovalConfirmation?.managedCopyConsequence?.affectedLocation.id
                == removableID
        )
    }

    @Test("blocked managed-copy preflight surfaces blockers without requiring a consequence")
    func blockedManagedCopyPreflight() async {
        let imageID = UUID(uuidString: "86000000-0000-0000-0000-000000000001")!
        let primaryID = UUID(uuidString: "86000000-0000-0000-0000-000000000002")!
        let secondaryID = UUID(uuidString: "86000000-0000-0000-0000-000000000003")!
        let listing = makeManagedListing(
            imageID: imageID,
            revision: 37,
            displayName: "Windows Installer",
            primaryID: primaryID,
            secondaryID: secondaryID
        )
        let blocked = StudioImageRemovalPreflight(
            imageID: imageID,
            catalogRevision: listing.revision,
            resolvedTargets: [],
            blockers: ["A boot session is still using this copy."],
            confirmationToken: nil,
            expiresAt: nil
        )
        let service = StudioServiceStub()
        service.imageLocationListingResults = [.success(listing)]
        service.managedCopyRemovalPreflightResults = [.success(blocked)]
        let model = makeAuthorizedModel(service: service, imageIDs: [imageID])

        await model.refreshImageLocations(for: imageID)
        model.prepareManagedCopyRemoval(secondaryID, from: imageID)
        await waitUntil {
            service.managedCopyRemovalPreflightCalls.count == 1
                && !model.isImageLocationOperationRunning(imageID)
        }

        #expect(model.managedCopyRemovalConfirmation == nil)
        #expect(model.presentedError?.contains("A boot session is still using this copy.") == true)
        #expect(model.imageLocationState(for: imageID).freshness == .current)
    }

    @Test("a changed catalog refreshes locations and requires a new selection")
    func managedCopyPreflightRevisionMismatchRefreshes() async {
        let imageID = UUID(uuidString: "87000000-0000-0000-0000-000000000001")!
        let primaryID = UUID(uuidString: "87000000-0000-0000-0000-000000000002")!
        let secondaryID = UUID(uuidString: "87000000-0000-0000-0000-000000000003")!
        let initial = makeManagedListing(
            imageID: imageID,
            revision: 40,
            displayName: "Fedora Workstation",
            primaryID: primaryID,
            secondaryID: secondaryID
        )
        let refreshed = makeManagedListing(
            imageID: imageID,
            revision: 42,
            displayName: "Fedora Workstation",
            primaryID: primaryID,
            secondaryID: secondaryID
        )
        let consequence = ManagedCopyRemovalConsequence(
            canonicalDisplayName: initial.canonicalDisplayName,
            affectedLocation: initial.locations[1],
            remainingLocations: [initial.locations[0]],
            reclaimedByteCount: 4_294_967_296
        )
        let stalePreflight = StudioImageRemovalPreflight(
            imageID: imageID,
            catalogRevision: 41,
            resolvedTargets: [
                StudioResolvedImageRemovalTarget(core: .init(
                    target: .managedImageLocation(secondaryID),
                    ownership: .pxeStudioManaged,
                    exactPath: "/Library/Images/secondary.iso",
                    exists: true
                ))
            ],
            blockers: [],
            managedCopyConsequence: consequence,
            confirmationToken: UUID(),
            expiresAt: Date(timeIntervalSince1970: 50_300)
        )
        let service = StudioServiceStub()
        service.imageLocationListingResults = [.success(initial), .success(refreshed)]
        service.managedCopyRemovalPreflightResults = [.success(stalePreflight)]
        let model = makeAuthorizedModel(service: service, imageIDs: [imageID])

        await model.refreshImageLocations(for: imageID)
        model.prepareManagedCopyRemoval(secondaryID, from: imageID)
        await waitUntil {
            service.imageLocationListingCalls.count == 2
                && !model.isImageLocationOperationRunning(imageID)
        }

        #expect(model.managedCopyRemovalConfirmation == nil)
        #expect(model.imageLocationState(for: imageID).value == refreshed)
        #expect(model.imageLocationState(for: imageID).revision == refreshed.revision)
        #expect(model.presentedError?.contains("choose the copy again") == true)
    }

    @Test("a late preparation cannot replace or reopen a newer image review",
          arguments: [false, true], [false, true])
    func lateRemovalPreparation(failed: Bool, dismissed: Bool) async {
        let earlier = removalReview(imageID: UUID(), managed: false)
        let later = removalReview(imageID: UUID(), managed: false)
        let service = StudioServiceStub()
        let model = makeAuthorizedModel(service: service, imageIDs: [earlier.imageID, later.imageID])
        let (gate, release) = AsyncStream<Void>.makeStream()
        defer { release.finish() }
        var waiting = false
        service.imageRemovalPreflightHandler = { imageID in
            guard imageID == earlier.imageID else { return later }
            waiting = true
            for await _ in gate { break }
            if failed { throw StudioServiceStub.StubError.unimplemented }
            return earlier
        }
        model.prepareImageRemoval(for: earlier.imageID)
        await waitUntil { waiting }
        model.prepareImageRemoval(for: later.imageID)
        await waitUntil { !model.isImageRemovalRunning(later.imageID) }
        #expect(model.imageRemovalPreflight == later)
        if dismissed { model.cancelImageRemoval(later) }
        release.yield(())
        await waitUntil { !model.isImageRemovalRunning(earlier.imageID) }
        #expect(model.imageRemovalPreflight == (dismissed ? nil : later))
        #expect(model.presentedError == nil)
        #expect(service.imageRemovalExecutionCalls.isEmpty)
    }

    @Test("closing Image Locations retires an outstanding managed-copy review")
    func closeDuringManagedCopyPreparation() async throws {
        let preflight = removalReview(imageID: UUID(), managed: true)
        let consequence = try #require(preflight.managedCopyConsequence)
        let service = StudioServiceStub()
        service.imageLocationListingResults = [.success(.init(
            revision: preflight.catalogRevision, canonicalImageID: preflight.imageID,
            canonicalDisplayName: consequence.canonicalDisplayName,
            locations: consequence.remainingLocations + [consequence.affectedLocation]
        ))]
        service.managedCopyRemovalPreflightResults = [.success(preflight)]
        let model = makeAuthorizedModel(service: service, imageIDs: [preflight.imageID])
        model.imageLocationManagerImageID = preflight.imageID
        await model.refreshImageLocations(for: preflight.imageID)
        model.prepareManagedCopyRemoval(consequence.affectedLocation.id, from: preflight.imageID)
        try #require(model.isImageLocationOperationRunning(preflight.imageID))
        model.closeImageLocationManager()
        await waitUntil { !model.isImageLocationOperationRunning(preflight.imageID) }
        #expect(model.imageLocationManagerImageID == nil)
        #expect(model.managedCopyRemovalConfirmation == nil)
        #expect(model.presentedError == nil)
        #expect(service.imageRemovalExecutionCalls.isEmpty)
    }

    @Test("managed-copy confirmation matches the reviewed image and remaining copies", arguments: [false, true])
    func mismatchedManagedConsequence(otherImage: Bool) async throws {
        let imageID = UUID()
        let listing = makeManagedListing(
            imageID: imageID, revision: 50, displayName: "Reviewed", primaryID: UUID(), secondaryID: UUID()
        )
        var consequence = ManagedCopyRemovalConsequence(
            canonicalDisplayName: listing.canonicalDisplayName,
            affectedLocation: listing.locations[1], remainingLocations: [listing.locations[0]],
            reclaimedByteCount: 4_096
        )
        if otherImage {
            let other = UUID()
            consequence.affectedLocation.canonicalImageID = other
            consequence.remainingLocations[0].canonicalImageID = other
        } else {
            consequence.remainingLocations[0].storedFilename = "other.iso"
        }
        try consequence.validate()
        let service = StudioServiceStub()
        service.imageLocationListingResults = [.success(listing)]
        service.managedCopyRemovalPreflightResults = [
            .success(makeManagedCopyRemovalPreflight(listing: listing, consequence: consequence))
        ]
        let model = makeAuthorizedModel(service: service, imageIDs: [imageID])
        await model.refreshImageLocations(for: imageID)
        model.prepareManagedCopyRemoval(listing.locations[1].id, from: imageID)
        await waitUntil { !model.isImageLocationOperationRunning(imageID) }
        #expect(model.managedCopyRemovalConfirmation == nil)
        #expect(model.presentedError != nil)
        #expect(service.imageRemovalExecutionCalls.isEmpty)
    }

    @Test("same-revision refresh retires a changed copy review but preserves an identical one")
    func changedCopyAfterPreparation() async throws {
        let preflight = removalReview(imageID: UUID(), managed: true)
        let c = try #require(preflight.managedCopyConsequence)
        let listing = ImageLocationDisclosureListing(
            revision: preflight.catalogRevision, canonicalImageID: preflight.imageID,
            canonicalDisplayName: c.canonicalDisplayName, locations: c.remainingLocations + [c.affectedLocation]
        )
        var changed = listing
        changed.locations[1].availability = .missing
        let service = StudioServiceStub()
        service.imageLocationListingResults = [.success(listing), .success(listing), .success(changed)]
        service.managedCopyRemovalPreflightResults = [.success(preflight)]
        let model = makeAuthorizedModel(service: service, imageIDs: [preflight.imageID])
        model.imageLocationManagerImageID = preflight.imageID
        await model.refreshImageLocations(for: preflight.imageID)
        model.prepareManagedCopyRemoval(c.affectedLocation.id, from: preflight.imageID)
        await waitUntil { !model.isImageLocationOperationRunning(preflight.imageID) }
        await model.refreshImageLocations(for: preflight.imageID)
        #expect(model.managedCopyRemovalConfirmation == preflight)
        await model.refreshImageLocations(for: preflight.imageID)
        #expect(model.managedCopyRemovalConfirmation == nil)
        model.executeManagedCopyRemoval(preflight)
        await waitUntil { !model.isImageLocationOperationRunning(preflight.imageID) }
        #expect(service.imageRemovalExecutionCalls.isEmpty)
        #expect(model.presentedError?.contains("Review") == true)
    }

    enum RemovalReply: CaseIterable, Sendable { case confirmed, stale, retained }

    @Test("image deletion keeps a newer selection and requires authoritative absence", arguments: RemovalReply.allCases)
    func fullImageRemovalReply(_ response: RemovalReply) async {
        let reviewed = removalReview(imageID: UUID(), managed: false)
        let selected = UUID()
        let service = StudioServiceStub()
        let model = makeAuthorizedModel(service: service, imageIDs: [reviewed.imageID, UUID(), selected])
        var current = model.snapshot
        current.revision += 1
        _ = model.applySnapshot(current)
        var reply = current
        if response == .stale { reply.revision -= 1 } else { reply.revision += 1 }
        if response != .retained { reply.images.removeFirst() }
        service.imageRemovalExecutionResults = [.success(reply)]
        model.imageRemovalPreflight = reviewed
        model.executeImageRemoval(reviewed)
        model.selectedImageIDs = [selected]
        await waitUntil { !model.isImageRemovalRunning(reviewed.imageID) }
        #expect(model.selectedImageIDs == [selected])
        #expect(service.imageRemovalExecutionCalls.count == 1)
        #expect((model.operations.history.first?.outcome == .succeeded) == (response == .confirmed))
        if response != .confirmed { #expect(model.presentedError?.contains("confirm") == true) }
    }

    @Test("a retained removal action cannot submit or dismiss another review", arguments: [false, true], [false, true])
    func supersededRemovalReview(managed: Bool, sameImage: Bool) async {
        let reviewed = removalReview(imageID: UUID(), managed: managed)
        let current = removalReview(imageID: sameImage ? reviewed.imageID : UUID(), managed: managed)
        let service = StudioServiceStub()
        let model = makeAuthorizedModel(
            service: service,
            imageIDs: sameImage ? [reviewed.imageID] : [reviewed.imageID, current.imageID]
        )
        if managed {
            model.imageLocationManagerImageID = current.imageID
            model.managedCopyRemovalConfirmation = current
            model.executeManagedCopyRemoval(reviewed)
            model.cancelManagedCopyRemoval(reviewed)
        } else {
            model.imageRemovalPreflight = current
            model.executeImageRemoval(reviewed)
            model.cancelImageRemoval(reviewed)
        }
        await waitUntil { model.operations.active.isEmpty }
        let retained = managed ? model.managedCopyRemovalConfirmation : model.imageRemovalPreflight
        #expect(service.imageRemovalExecutionCalls.isEmpty)
        #expect(retained?.confirmationToken == current.confirmationToken)
        #expect(model.presentedError?.contains("Review") == true)
    }

    @Test("completion clears only its own removal review", arguments: [false, true], [false, true])
    func replacementDuringRemoval(managed: Bool, cancelled: Bool) async {
        let reviewed = removalReview(imageID: UUID(), managed: managed)
        let current = removalReview(imageID: UUID(), managed: managed)
        let service = StudioServiceStub()
        let model = makeAuthorizedModel(service: service, imageIDs: [reviewed.imageID, current.imageID])
        var result = model.snapshot
        result.revision += 1
        if !managed { result.images.removeFirst() }
        service.imageRemovalExecutionResults = [cancelled ? .failure(CancellationError()) : .success(result)]
        if let consequence = reviewed.managedCopyConsequence {
            var removed = consequence.affectedLocation
            removed.availability = .missing
            service.imageLocationListingResults = [.success(.init(
                revision: reviewed.catalogRevision + 1, canonicalImageID: reviewed.imageID,
                canonicalDisplayName: consequence.canonicalDisplayName,
                locations: consequence.remainingLocations + [removed]
            ))]
            model.imageLocationManagerImageID = reviewed.imageID
            model.managedCopyRemovalConfirmation = reviewed
            model.executeManagedCopyRemoval(reviewed)
            model.imageLocationManagerImageID = current.imageID
            model.managedCopyRemovalConfirmation = current
        } else {
            model.imageRemovalPreflight = reviewed
            model.executeImageRemoval(reviewed)
            model.imageRemovalPreflight = current
        }
        await waitUntil { model.operations.active.isEmpty }
        let retained = managed ? model.managedCopyRemovalConfirmation : model.imageRemovalPreflight
        #expect(service.imageRemovalExecutionCalls.map(\.confirmationToken) == [reviewed.confirmationToken])
        #expect(retained?.confirmationToken == current.confirmationToken)
    }

    private func removalReview(imageID: UUID, managed: Bool) -> StudioImageRemovalPreflight {
        if managed {
            let listing = makeManagedListing(
                imageID: imageID, revision: 50, displayName: "Test image",
                primaryID: UUID(), secondaryID: UUID()
            )
            return makeManagedCopyRemovalPreflight(listing: listing, consequence: .init(
                canonicalDisplayName: listing.canonicalDisplayName,
                affectedLocation: listing.locations[1],
                remainingLocations: [listing.locations[0]],
                reclaimedByteCount: 4_096
            ))
        }
        return StudioImageRemovalPreflight(
            imageID: imageID, catalogRevision: 50,
            resolvedTargets: [.init(core: .init(target: .catalogRecord, ownership: .metadata, exists: true))],
            blockers: [], confirmationToken: UUID(), expiresAt: Date(timeIntervalSince1970: 50_300)
        )
    }

    @Test("successful managed-copy deletion keeps the sheet open and refreshes the missing row")
    func managedCopyExecutionRefreshesAuthoritativeLocations() async {
        let imageID = UUID(uuidString: "88000000-0000-0000-0000-000000000001")!
        let primaryID = UUID(uuidString: "88000000-0000-0000-0000-000000000002")!
        let secondaryID = UUID(uuidString: "88000000-0000-0000-0000-000000000003")!
        let referencedID = UUID(uuidString: "88000000-0000-0000-0000-000000000004")!
        var initial = makeManagedListing(
            imageID: imageID,
            revision: 50,
            displayName: "Debian Installer",
            primaryID: primaryID,
            secondaryID: secondaryID
        )
        initial.locations.append(
            makeReferencedLocation(
                id: referencedID,
                imageID: imageID,
                hint: "Archive Volume",
                availability: .offline
            )
        )
        var refreshed = initial
        refreshed.revision = 51
        refreshed.locations[1].availability = .missing
        let consequence = ManagedCopyRemovalConsequence(
            canonicalDisplayName: initial.canonicalDisplayName,
            affectedLocation: initial.locations[1],
            remainingLocations: [initial.locations[0], initial.locations[2]],
            reclaimedByteCount: 6_442_450_944
        )
        let preflight = makeManagedCopyRemovalPreflight(
            listing: initial,
            consequence: consequence
        )
        let service = StudioServiceStub()
        service.imageLocationListingResults = [.success(initial), .success(refreshed)]
        service.managedCopyRemovalPreflightResults = [.success(preflight)]
        let model = makeAuthorizedModel(service: service, imageIDs: [imageID])
        var removalSnapshot = model.snapshot
        removalSnapshot.revision += 1
        service.imageRemovalExecutionResults = [.success(removalSnapshot)]
        model.imageLocationManagerImageID = imageID

        await model.refreshImageLocations(for: imageID)
        model.prepareManagedCopyRemoval(secondaryID, from: imageID)
        await waitUntil {
            model.managedCopyRemovalConfirmation != nil
                && !model.isImageLocationOperationRunning(imageID)
        }
        model.executeManagedCopyRemoval(preflight)
        await waitUntil {
            service.imageRemovalExecutionCalls.count == 1
                && service.imageLocationListingCalls.count == 2
                && !model.isImageLocationOperationRunning(imageID)
        }

        #expect(service.imageRemovalExecutionCalls.first?.confirmationToken == preflight.confirmationToken)
        #expect(model.snapshot.revision == removalSnapshot.revision)
        #expect(model.imageLocationManagerImageID == imageID)
        #expect(model.managedCopyRemovalConfirmation == nil)
        #expect(
            model.imageLocationState(for: imageID).value?.locations
                .first(where: { $0.id == secondaryID })?.availability == .missing
        )
    }

    @Test("managed-copy deletion executes immediately before confirmation expiry")
    func managedCopyExecutionJustBeforeExpiry() async {
        let expiresAt = Date(timeIntervalSince1970: 50_300)
        await assertManagedCopyExecution(
            currentDate: expiresAt.addingTimeInterval(-0.001),
            expiresAt: expiresAt,
            shouldCallService: true
        )
    }

    @Test("managed-copy deletion executes exactly at confirmation expiry")
    func managedCopyExecutionAtExpiry() async {
        let expiresAt = Date(timeIntervalSince1970: 50_300)
        await assertManagedCopyExecution(
            currentDate: expiresAt,
            expiresAt: expiresAt,
            shouldCallService: true
        )
    }

    @Test("expired managed-copy deletion fails before the service call")
    func managedCopyExecutionAfterExpiry() async {
        let expiresAt = Date(timeIntervalSince1970: 50_300)
        await assertManagedCopyExecution(
            currentDate: expiresAt.addingTimeInterval(0.001),
            expiresAt: expiresAt,
            shouldCallService: false
        )
    }

    @Test("referenced location recovery copy matches the available detach and attach flow")
    func referencedLocationRecoveryCopy() {
        let imageID = UUID()
        var location = makeReferencedLocation(
            id: UUID(),
            imageID: imageID,
            hint: "Installer SSD",
            availability: .permissionBlocked
        )

        #expect(
            StudioImageLocationStatusPresentation.title(for: location)
                == "Permission needed — detach and reattach"
        )

        location.availability = .changed
        #expect(
            StudioImageLocationStatusPresentation.title(for: location)
                == "Changed — detach and reattach"
        )
    }

    private func assertManagedCopyExecution(
        currentDate: Date,
        expiresAt: Date,
        shouldCallService: Bool
    ) async {
        let imageID = UUID(uuidString: "8A000000-0000-0000-0000-000000000001")!
        let primaryID = UUID(uuidString: "8A000000-0000-0000-0000-000000000002")!
        let secondaryID = UUID(uuidString: "8A000000-0000-0000-0000-000000000003")!
        let listing = makeManagedListing(
            imageID: imageID,
            revision: 60,
            displayName: "Expiry Boundary",
            primaryID: primaryID,
            secondaryID: secondaryID
        )
        let consequence = ManagedCopyRemovalConsequence(
            canonicalDisplayName: listing.canonicalDisplayName,
            affectedLocation: listing.locations[1],
            remainingLocations: [listing.locations[0]],
            reclaimedByteCount: 4_294_967_296
        )
        let preflight = makeManagedCopyRemovalPreflight(
            listing: listing,
            consequence: consequence,
            expiresAt: expiresAt
        )
        let service = StudioServiceStub()
        let model = makeAuthorizedModel(
            service: service,
            imageIDs: [imageID],
            currentDate: currentDate
        )
        var removalSnapshot = model.snapshot
        removalSnapshot.revision += 1
        service.imageRemovalExecutionResults = [.success(removalSnapshot)]
        var refreshed = listing
        refreshed.revision += 1
        refreshed.locations[1].availability = .missing
        service.imageLocationListingResults = [.success(refreshed)]
        model.imageLocationManagerImageID = imageID
        model.managedCopyRemovalConfirmation = preflight

        #expect(preflight.canExecute(at: currentDate) == shouldCallService)

        model.executeManagedCopyRemoval(preflight)

        if shouldCallService {
            await waitUntil {
                service.imageRemovalExecutionCalls.count == 1
                    && service.imageLocationListingCalls.count == 1
                    && !model.isImageLocationOperationRunning(imageID)
            }
        } else {
            await Task.yield()
        }

        #expect(service.imageRemovalExecutionCalls.count == (shouldCallService ? 1 : 0))
        if !shouldCallService {
            #expect(model.managedCopyRemovalConfirmation == nil)
            #expect(model.presentedError?.contains("expired") == true)
        }
    }

    private func makeAuthorizedModel(
        service: StudioServiceStub,
        imageIDs: [UUID],
        currentDate: Date = Date(timeIntervalSince1970: 50_000)
    ) -> StudioAppModel {
        let observedAt = currentDate
        var snapshot = StudioSnapshot.empty
        snapshot.connectionState = .available
        snapshot.phase = .offline
        snapshot.authoritativeActiveWorkCount = 0
        snapshot.generatedAt = observedAt
        snapshot.staleAfter = 30
        snapshot.images = imageIDs.enumerated().map { index, imageID in
            StudioBootImage(
                id: imageID,
                name: "Test image \(index + 1)",
                release: "1.0",
                family: .ubuntu,
                architecture: "x86_64",
                sizeBytes: 4_096,
                readiness: .ready,
                secureBoot: false,
                checksum: String(repeating: "a", count: 64),
                importedAt: observedAt
            )
        }
        service.initialSnapshot = snapshot
        let model = StudioAppModel(service: service, currentDate: { observedAt })
        model.helperStatus = .enabled
        model.hasManagementOwner = true
        return model
    }

    private func makeListing(
        imageID: UUID,
        revision: UInt64,
        displayName: String,
        secondaryLocations: [ImageLocationDisclosure] = []
    ) -> ImageLocationDisclosureListing {
        ImageLocationDisclosureListing(
            revision: revision,
            canonicalImageID: imageID,
            canonicalDisplayName: displayName,
            locations: [
                ImageLocationDisclosure(
                    id: UUID(),
                    canonicalImageID: imageID,
                    ownership: .managed,
                    storedFilename: "\(imageID.uuidString).iso",
                    availability: .available,
                    isPrimary: true,
                    verifiedAt: Date(timeIntervalSince1970: 49_000),
                    createdAt: Date(timeIntervalSince1970: 48_000)
                ),
            ] + secondaryLocations
        )
    }

    private func makeManagedListing(
        imageID: UUID,
        revision: UInt64,
        displayName: String,
        primaryID: UUID,
        secondaryID: UUID
    ) -> ImageLocationDisclosureListing {
        ImageLocationDisclosureListing(
            revision: revision,
            canonicalImageID: imageID,
            canonicalDisplayName: displayName,
            locations: [
                ImageLocationDisclosure(
                    id: primaryID,
                    canonicalImageID: imageID,
                    ownership: .managed,
                    storedFilename: "primary-\(primaryID.uuidString).iso",
                    availability: .available,
                    isPrimary: true,
                    createdAt: Date(timeIntervalSince1970: 48_000)
                ),
                ImageLocationDisclosure(
                    id: secondaryID,
                    canonicalImageID: imageID,
                    ownership: .managed,
                    storedFilename: "secondary-\(secondaryID.uuidString).iso",
                    availability: .available,
                    isPrimary: false,
                    createdAt: Date(timeIntervalSince1970: 48_001)
                ),
            ]
        )
    }

    private func makeReferencedLocation(
        id: UUID,
        imageID: UUID,
        hint: String,
        availability: ImageLocationAvailability = .available
    ) -> ImageLocationDisclosure {
        ImageLocationDisclosure(
            id: id,
            canonicalImageID: imageID,
            ownership: .referenced,
            volumeIdentifierHint: hint,
            availability: availability,
            isPrimary: false,
            verifiedAt: Date(timeIntervalSince1970: 49_500),
            createdAt: Date(timeIntervalSince1970: 48_500)
        )
    }

    private func makeManagedCopyRemovalPreflight(
        listing: ImageLocationDisclosureListing,
        consequence: ManagedCopyRemovalConsequence,
        expiresAt: Date = Date(timeIntervalSince1970: 50_300)
    ) -> StudioImageRemovalPreflight {
        StudioImageRemovalPreflight(
            imageID: listing.canonicalImageID,
            catalogRevision: listing.revision,
            resolvedTargets: [
                StudioResolvedImageRemovalTarget(core: .init(
                    target: .managedImageLocation(consequence.affectedLocation.id),
                    ownership: .pxeStudioManaged,
                    exactPath: "/Library/Images/\(consequence.affectedLocation.storedFilename ?? "managed.iso")",
                    exists: true
                ))
            ],
            blockers: [],
            managedCopyConsequence: consequence,
            confirmationToken: UUID(),
            expiresAt: expiresAt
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
                Issue.record("Timed out waiting for the image-location operation")
                return
            }
            await Task.yield()
        }
    }
}

private enum LocationTestError: LocalizedError {
    case refreshFailed

    var errorDescription: String? {
        switch self {
        case .refreshFailed: "The image-location refresh failed."
        }
    }
}
