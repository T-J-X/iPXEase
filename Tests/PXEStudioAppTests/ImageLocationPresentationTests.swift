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

    @Test("detach forwards the current revision and installs the returned listing")
    func detachUsesCurrentRevisionAndAuthoritativeResult() async {
        let imageID = UUID(uuidString: "83000000-0000-0000-0000-000000000001")!
        let referencedID = UUID(uuidString: "83000000-0000-0000-0000-000000000002")!
        let retainedReferenceID = UUID(uuidString: "83000000-0000-0000-0000-000000000003")!
        let initial = makeListing(
            imageID: imageID,
            revision: 17,
            displayName: "Fedora Workstation",
            secondaryLocations: [
                makeReferencedLocation(id: referencedID, imageID: imageID, hint: "Installer SSD"),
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
        model.detachImageLocation(referencedID, from: imageID)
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

    private func makeAuthorizedModel(
        service: StudioServiceStub,
        imageIDs: [UUID]
    ) -> StudioAppModel {
        let observedAt = Date(timeIntervalSince1970: 50_000)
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
