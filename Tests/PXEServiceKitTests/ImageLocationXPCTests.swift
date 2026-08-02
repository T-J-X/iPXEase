import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Image-location XPC v14 contract")
struct ImageLocationXPCTests {
    private let timestamp = Date(timeIntervalSince1970: 2_000_100_000)
    private let imageID = UUID(uuidString: "A1000000-0000-0000-0000-000000000001")!
    private let managedLocationID = UUID(uuidString: "A1000000-0000-0000-0000-000000000002")!
    private let referencedLocationID = UUID(uuidString: "A1000000-0000-0000-0000-000000000003")!
    private let alternateManagedLocationID = UUID(uuidString: "A1000000-0000-0000-0000-000000000004")!

    @Test("all image-location request and response payloads round-trip")
    func payloadRoundTrips() throws {
        let listRequest = request(
            commandID: UUID(uuidString: "A1100000-0000-0000-0000-000000000001")!,
            payload: .listImageLocations(.init(imageID: imageID))
        )
        try assertRoundTrip(
            request: listRequest,
            responsePayload: .imageLocationsListed(listing(revision: 7))
        )

        let attachRequest = request(
            commandID: UUID(uuidString: "A1100000-0000-0000-0000-000000000002")!,
            payload: .attachImageLocation(.init(
                imageID: imageID,
                expectedRevision: 7,
                originalFilename: "ubuntu-24.04.iso",
                bookmarkData: Data([0x01, 0x02, 0x03]),
                volumeIdentifierHint: "Ubuntu media on External SSD"
            ))
        )
        try assertRoundTrip(
            request: attachRequest,
            responsePayload: .imageLocationAttached(.init(
                commandID: attachRequest.commandID,
                affectedLocationID: attachRequest.commandID,
                listing: listing(
                    revision: 8,
                    extraLocations: [referencedLocation(id: attachRequest.commandID)]
                )
            ))
        )

        let detachRequest = request(
            commandID: UUID(uuidString: "A1100000-0000-0000-0000-000000000003")!,
            payload: .detachImageLocation(.init(
                imageID: imageID,
                locationID: referencedLocationID,
                expectedRevision: 8
            ))
        )
        try assertRoundTrip(
            request: detachRequest,
            responsePayload: .imageLocationDetached(.init(
                commandID: detachRequest.commandID,
                affectedLocationID: referencedLocationID,
                listing: listing(revision: 9)
            ))
        )

        let primaryRequest = request(
            commandID: UUID(uuidString: "A1100000-0000-0000-0000-000000000004")!,
            payload: .setPrimaryImageLocation(.init(
                imageID: imageID,
                locationID: alternateManagedLocationID,
                expectedRevision: 9
            ))
        )
        let selectedPrimary = managedLocation(
            id: alternateManagedLocationID,
            storedFilename: "ubuntu-alternate.iso",
            isPrimary: true
        )
        let formerPrimary = managedLocation(
            id: managedLocationID,
            storedFilename: "ubuntu.iso",
            isPrimary: false
        )
        try assertRoundTrip(
            request: primaryRequest,
            responsePayload: .primaryImageLocationSet(.init(
                commandID: primaryRequest.commandID,
                affectedLocationID: alternateManagedLocationID,
                listing: listing(
                    revision: 10,
                    primary: selectedPrimary,
                    extraLocations: [formerPrimary]
                )
            ))
        )
    }

    @Test("image-location operations use their bounded admission classes")
    func workClassClassification() {
        #expect(DaemonXPCRequestKind.listImageLocations.workClass == .control)
        #expect(DaemonXPCRequestKind.attachImageLocation.workClass == .importDescriptor)
        #expect(DaemonXPCRequestKind.detachImageLocation.workClass == .mutation)
        #expect(DaemonXPCRequestKind.setPrimaryImageLocation.workClass == .mutation)

        let list = request(payload: .listImageLocations(.init(imageID: imageID)))
        let attach = request(payload: .attachImageLocation(.init(
            imageID: imageID,
            expectedRevision: 1,
            originalFilename: "ubuntu.iso",
            bookmarkData: Data([0x01])
        )))
        let detach = request(payload: .detachImageLocation(.init(
            imageID: imageID,
            locationID: referencedLocationID,
            expectedRevision: 1
        )))
        let selectPrimary = request(payload: .setPrimaryImageLocation(.init(
            imageID: imageID,
            locationID: managedLocationID,
            expectedRevision: 1
        )))

        #expect(list.deadline.timeIntervalSince(list.issuedAt) == 30)
        #expect(attach.deadline.timeIntervalSince(attach.issuedAt) == 7_200)
        #expect(detach.deadline.timeIntervalSince(detach.issuedAt) == 30)
        #expect(selectPrimary.deadline.timeIntervalSince(selectPrimary.issuedAt) == 30)
    }

    @Test("listing responses remain bound to the requested canonical image")
    func listingResponseBinding() throws {
        let request = request(payload: .listImageLocations(.init(imageID: imageID)))
        let otherImageID = UUID(uuidString: "A1200000-0000-0000-0000-000000000001")!
        let otherListing = ImageLocationDisclosureListing(
            revision: 4,
            canonicalImageID: otherImageID,
            canonicalDisplayName: "Other image",
            locations: [ImageLocationDisclosure(
                id: UUID(uuidString: "A1200000-0000-0000-0000-000000000002")!,
                canonicalImageID: otherImageID,
                ownership: .managed,
                storedFilename: "other.iso",
                availability: .available,
                isPrimary: true,
                createdAt: timestamp
            )]
        )
        try otherListing.validate()

        #expect(throws: ServiceError.self) {
            try response(for: request, payload: .imageLocationsListed(otherListing))
                .validate(for: request)
        }
    }

    @Test("attachment responses prove command identity, exact revision, and referenced location")
    func attachmentResponseBinding() throws {
        let request = request(
            commandID: UUID(uuidString: "A1300000-0000-0000-0000-000000000001")!,
            payload: .attachImageLocation(.init(
                imageID: imageID,
                expectedRevision: 10,
                originalFilename: "ubuntu.iso",
                bookmarkData: Data([0x10, 0x11])
            ))
        )
        let validResult = ImageLocationMutationResult(
            commandID: request.commandID,
            affectedLocationID: request.commandID,
            listing: listing(
                revision: 11,
                extraLocations: [referencedLocation(id: request.commandID)]
            )
        )
        try response(for: request, payload: .imageLocationAttached(validResult))
            .validate(for: request)

        var wrongCommand = validResult
        wrongCommand.commandID = UUID()
        #expect(throws: ImageLocationContractError.self) {
            try response(for: request, payload: .imageLocationAttached(wrongCommand))
                .validate(for: request)
        }

        var wrongAffectedLocation = validResult
        wrongAffectedLocation.affectedLocationID = UUID()
        #expect(throws: ServiceError.self) {
            try response(for: request, payload: .imageLocationAttached(wrongAffectedLocation))
                .validate(for: request)
        }

        var wrongRevision = validResult
        wrongRevision.listing.revision = 10
        #expect(throws: ServiceError.self) {
            try response(for: request, payload: .imageLocationAttached(wrongRevision))
                .validate(for: request)
        }

        var missingAttachment = validResult
        missingAttachment.listing = listing(revision: 11)
        #expect(throws: ServiceError.self) {
            try response(for: request, payload: .imageLocationAttached(missingAttachment))
                .validate(for: request)
        }
    }

    @Test("detachment responses prove exact revision and absence of the target")
    func detachmentResponseBinding() throws {
        let request = request(
            commandID: UUID(uuidString: "A1400000-0000-0000-0000-000000000001")!,
            payload: .detachImageLocation(.init(
                imageID: imageID,
                locationID: referencedLocationID,
                expectedRevision: 20
            ))
        )
        let validResult = ImageLocationMutationResult(
            commandID: request.commandID,
            affectedLocationID: referencedLocationID,
            listing: listing(revision: 21)
        )
        try response(for: request, payload: .imageLocationDetached(validResult))
            .validate(for: request)

        var wrongAffectedLocation = validResult
        wrongAffectedLocation.affectedLocationID = UUID()
        #expect(throws: ServiceError.self) {
            try response(for: request, payload: .imageLocationDetached(wrongAffectedLocation))
                .validate(for: request)
        }

        var wrongRevision = validResult
        wrongRevision.listing.revision = 20
        #expect(throws: ServiceError.self) {
            try response(for: request, payload: .imageLocationDetached(wrongRevision))
                .validate(for: request)
        }

        var targetStillPresent = validResult
        targetStillPresent.listing = listing(
            revision: 21,
            extraLocations: [referencedLocation(id: referencedLocationID)]
        )
        #expect(throws: ServiceError.self) {
            try response(for: request, payload: .imageLocationDetached(targetStillPresent))
                .validate(for: request)
        }
    }

    @Test("primary-selection responses prove exact revision and a managed primary target")
    func primarySelectionResponseBinding() throws {
        let request = request(
            commandID: UUID(uuidString: "A1500000-0000-0000-0000-000000000001")!,
            payload: .setPrimaryImageLocation(.init(
                imageID: imageID,
                locationID: alternateManagedLocationID,
                expectedRevision: 30
            ))
        )
        let selectedPrimary = managedLocation(
            id: alternateManagedLocationID,
            storedFilename: "selected.iso",
            isPrimary: true
        )
        let validResult = ImageLocationMutationResult(
            commandID: request.commandID,
            affectedLocationID: alternateManagedLocationID,
            listing: listing(revision: 31, primary: selectedPrimary)
        )
        try response(for: request, payload: .primaryImageLocationSet(validResult))
            .validate(for: request)

        var wrongAffectedLocation = validResult
        wrongAffectedLocation.affectedLocationID = UUID()
        #expect(throws: ServiceError.self) {
            try response(for: request, payload: .primaryImageLocationSet(wrongAffectedLocation))
                .validate(for: request)
        }

        var wrongRevision = validResult
        wrongRevision.listing.revision = 30
        #expect(throws: ServiceError.self) {
            try response(for: request, payload: .primaryImageLocationSet(wrongRevision))
                .validate(for: request)
        }

        var referencedTarget = validResult
        referencedTarget.listing = listing(
            revision: 31,
            extraLocations: [referencedLocation(id: alternateManagedLocationID)]
        )
        #expect(throws: ServiceError.self) {
            try response(for: request, payload: .primaryImageLocationSet(referencedTarget))
                .validate(for: request)
        }
    }

    @Test("malformed image-location mutation requests are rejected before dispatch")
    func malformedMutationRequests() {
        let badDigest = request(payload: .attachImageLocation(.init(
            imageID: imageID,
            expectedRevision: 1,
            originalFilename: "ubuntu.iso",
            bookmarkData: Data([0x01, 0x02]),
            bookmarkSHA256: String(repeating: "0", count: 64)
        )))
        #expect(throws: ImageLocationContractError.self) {
            try badDigest.validate(at: timestamp)
        }

        let unsafeFilename = request(payload: .attachImageLocation(.init(
            imageID: imageID,
            expectedRevision: 1,
            originalFilename: "../ubuntu.iso",
            bookmarkData: Data([0x01])
        )))
        #expect(throws: ImageLocationContractError.self) {
            try unsafeFilename.validate(at: timestamp)
        }

        let zeroRevisionDetach = request(payload: .detachImageLocation(.init(
            imageID: imageID,
            locationID: referencedLocationID,
            expectedRevision: 0
        )))
        #expect(throws: ImageLocationContractError.self) {
            try zeroRevisionDetach.validate(at: timestamp)
        }

        let exhaustedRevisionSelection = request(payload: .setPrimaryImageLocation(.init(
            imageID: imageID,
            locationID: managedLocationID,
            expectedRevision: UInt64(Int64.max)
        )))
        #expect(throws: ImageLocationContractError.self) {
            try exhaustedRevisionSelection.validate(at: timestamp)
        }
    }

    @Test("maximum redacted listing remains below the XPC envelope")
    func maximumRedactedListingIsTransportBounded() throws {
        let maximumFilename = String(repeating: "i", count: 251) + ".iso"
        let maximumVolumeHint = String(repeating: "v", count: 512)
        let locations = (0..<ImageLocationDisclosureListing.maximumLocations).map { index in
            ImageLocationDisclosure(
                id: deterministicUUID(index),
                canonicalImageID: imageID,
                ownership: .legacyHybrid,
                storedFilename: maximumFilename,
                volumeIdentifierHint: maximumVolumeHint,
                availability: .available,
                isPrimary: index == 0,
                verifiedAt: timestamp,
                createdAt: timestamp
            )
        }
        let listing = ImageLocationDisclosureListing(
            revision: UInt64(Int64.max),
            canonicalImageID: imageID,
            canonicalDisplayName: String(repeating: "n", count: 512),
            locations: locations
        )
        try listing.validate()

        let request = request(payload: .listImageLocations(.init(imageID: imageID)))
        let response = response(for: request, payload: .imageLocationsListed(listing))
        try response.validate(for: request)
        let encoded = try JSONEncoder().encode(response)
        let json = String(decoding: encoded, as: UTF8.self)

        #expect(locations.count == ImageLocationDisclosureListing.maximumLocations)
        #expect(encoded.count < 2 * 1_024 * 1_024)
        #expect(!json.contains("bookmarkData"))
        #expect(!json.contains("bookmarkSHA256"))
    }

    private func request(
        commandID: UUID = UUID(),
        payload: DaemonXPCRequestPayload
    ) -> DaemonXPCRequest {
        DaemonXPCRequest(
            commandID: commandID,
            issuedAt: timestamp,
            payload: payload
        )
    }

    private func response(
        for request: DaemonXPCRequest,
        payload: DaemonXPCResponsePayload
    ) -> DaemonXPCResponse {
        .success(
            for: request,
            payload: payload,
            completedAt: timestamp.addingTimeInterval(1)
        )
    }

    private func assertRoundTrip(
        request: DaemonXPCRequest,
        responsePayload: DaemonXPCResponsePayload
    ) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let decoder = JSONDecoder()
        let encodedRequest = try encoder.encode(request)
        let decodedRequest = try decoder.decode(DaemonXPCRequest.self, from: encodedRequest)
        let response = response(for: request, payload: responsePayload)
        let encodedResponse = try encoder.encode(response)
        let decodedResponse = try decoder.decode(DaemonXPCResponse.self, from: encodedResponse)

        #expect(decodedRequest == request)
        #expect(decodedResponse == response)
        try decodedRequest.validate(at: timestamp)
        try decodedResponse.validate(for: decodedRequest)
    }

    private func listing(
        revision: UInt64,
        primary: ImageLocationDisclosure? = nil,
        extraLocations: [ImageLocationDisclosure] = []
    ) -> ImageLocationDisclosureListing {
        ImageLocationDisclosureListing(
            revision: revision,
            canonicalImageID: imageID,
            canonicalDisplayName: "Ubuntu 24.04 LTS",
            locations: [primary ?? managedLocation()] + extraLocations
        )
    }

    private func managedLocation(
        id: UUID? = nil,
        storedFilename: String = "ubuntu.iso",
        isPrimary: Bool = true
    ) -> ImageLocationDisclosure {
        ImageLocationDisclosure(
            id: id ?? managedLocationID,
            canonicalImageID: imageID,
            ownership: .managed,
            storedFilename: storedFilename,
            availability: .available,
            isPrimary: isPrimary,
            verifiedAt: timestamp,
            createdAt: timestamp
        )
    }

    private func referencedLocation(id: UUID) -> ImageLocationDisclosure {
        ImageLocationDisclosure(
            id: id,
            canonicalImageID: imageID,
            ownership: .referenced,
            volumeIdentifierHint: "Ubuntu media on External SSD",
            availability: .available,
            isPrimary: false,
            verifiedAt: timestamp,
            createdAt: timestamp
        )
    }

    private func deterministicUUID(_ index: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012x", index + 1))!
    }
}
