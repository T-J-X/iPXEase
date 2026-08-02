import Foundation
import Testing
@testable import PXECore

@Suite("Image-location control contracts")
struct ImageLocationModelTests {
    private let imageID = UUID(uuidString: "67D5D997-82B8-4BC0-87EB-E2E5B9B68A23")!

    @Test("disclosure listings redact reusable bookmark authority")
    func disclosureRedactsBookmarkAuthority() throws {
        let bookmark = Data("secret-security-scoped-bookmark".utf8)
        let managed = ImageLocation(
            id: imageID,
            canonicalImageID: imageID,
            ownership: .managed,
            storedFilename: "canonical.iso",
            isPrimary: true
        )
        let referenced = ImageLocation(
            id: UUID(uuidString: "2825C7D8-E87D-45B9-91BE-C8336A9B2A7F")!,
            canonicalImageID: imageID,
            ownership: .referenced,
            bookmarkData: bookmark,
            volumeIdentifierHint: "canonical.iso — External",
            verifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let disclosure = ImageLocationListing(
            revision: 4,
            canonicalImageID: imageID,
            canonicalDisplayName: "Canonical Linux",
            locations: [managed, referenced]
        ).disclosure()

        try disclosure.validate()
        #expect(disclosure.storageMode == .hybrid)
        let encoded = try JSONEncoder().encode(disclosure)
        let json = String(decoding: encoded, as: UTF8.self)
        #expect(!json.contains(bookmark.base64EncodedString()))
        #expect(!json.contains(OpaqueBookmarkGrant.digest(bookmark)))
        #expect(json.contains("canonical.iso — External"))
    }

    @Test("disclosure validation rejects duplicated, mismatched, and oversized location sets")
    func disclosureBoundsAndIdentity() throws {
        let primary = disclosedManaged(id: imageID, imageID: imageID, isPrimary: true)
        var duplicated = validListing(locations: [primary, primary])
        #expect(throws: ImageLocationContractError.self) { try duplicated.validate() }

        duplicated.locations = [
            primary,
            disclosedManaged(id: UUID(), imageID: UUID(), isPrimary: false),
        ]
        #expect(throws: ImageLocationContractError.self) { try duplicated.validate() }

        let oversized = validListing(locations: [primary] + (0..<256).map { _ in
            disclosedManaged(id: UUID(), imageID: imageID, isPrimary: false)
        })
        #expect(throws: ImageLocationContractError.self) { try oversized.validate() }
    }

    @Test("disclosure validation preserves one ordered primary and isolates referenced-only authority")
    func disclosurePrimaryInvariant() throws {
        let secondary = disclosedManaged(id: UUID(), imageID: imageID, isPrimary: false)
        let primary = disclosedManaged(id: imageID, imageID: imageID, isPrimary: true)
        let unordered = validListing(locations: [secondary, primary])
        #expect(throws: ImageLocationContractError.self) { try unordered.validate() }

        let referencedPrimary = ImageLocationDisclosure(
            id: UUID(),
            canonicalImageID: imageID,
            ownership: .referenced,
            availability: .available,
            isPrimary: true,
            createdAt: Date()
        )
        try referencedPrimary.validateForTransport()
        try validListing(locations: [referencedPrimary]).validate()
        let mixedAuthority = validListing(locations: [referencedPrimary, secondary])
        #expect(throws: ImageLocationContractError.self) { try mixedAuthority.validate() }
    }

    @Test("location mutation requests bind safe filenames, bookmarks, and incrementable revisions")
    func mutationRequestValidation() throws {
        let bookmark = Data("bookmark".utf8)
        let valid = ImageLocationAttachmentRequest(
            imageID: imageID,
            expectedRevision: 9,
            originalFilename: "ubuntu.iso",
            bookmarkData: bookmark,
            volumeIdentifierHint: "ubuntu.iso — External"
        )
        try valid.validate()

        var invalid = valid
        invalid.originalFilename = "../ubuntu.iso"
        #expect(throws: ImageLocationContractError.self) { try invalid.validate() }
        invalid = valid
        invalid.bookmarkSHA256 = String(repeating: "0", count: 64)
        #expect(throws: ImageLocationContractError.self) { try invalid.validate() }
        invalid = valid
        invalid.originalFilename = "ubuntu\nspoof.iso"
        #expect(throws: ImageLocationContractError.self) { try invalid.validate() }
        invalid = valid
        invalid.expectedRevision = UInt64(Int64.max)
        #expect(throws: ImageLocationContractError.self) { try invalid.validate() }

        #expect(throws: ImageLocationContractError.self) {
            try ImageLocationDetachmentRequest(
                imageID: imageID,
                locationID: UUID(),
                expectedRevision: 0
            ).validate()
        }
        #expect(throws: ImageLocationContractError.self) {
            try ImageLocationPrimarySelectionRequest(
                imageID: imageID,
                locationID: UUID(),
                expectedRevision: UInt64(Int64.max)
            ).validate()
        }
    }

    @Test("mutation results remain command and canonical-image bound")
    func mutationResultBinding() throws {
        let commandID = UUID()
        let result = ImageLocationMutationResult(
            commandID: commandID,
            affectedLocationID: UUID(),
            listing: validListing(locations: [
                disclosedManaged(id: imageID, imageID: imageID, isPrimary: true),
            ])
        )
        try result.validate(commandID: commandID, imageID: imageID)
        #expect(throws: ImageLocationContractError.self) {
            try result.validate(commandID: UUID(), imageID: imageID)
        }
        #expect(throws: ImageLocationContractError.self) {
            try result.validate(commandID: commandID, imageID: UUID())
        }
    }

    private func validListing(
        locations: [ImageLocationDisclosure]
    ) -> ImageLocationDisclosureListing {
        ImageLocationDisclosureListing(
            revision: 3,
            canonicalImageID: imageID,
            canonicalDisplayName: "Canonical Linux",
            locations: locations
        )
    }

    private func disclosedManaged(
        id: UUID,
        imageID: UUID,
        isPrimary: Bool
    ) -> ImageLocationDisclosure {
        ImageLocationDisclosure(
            id: id,
            canonicalImageID: imageID,
            ownership: .managed,
            storedFilename: "\(id.uuidString.lowercased()).iso",
            availability: .available,
            isPrimary: isPrimary,
            verifiedAt: Date(timeIntervalSince1970: 1_700_000_000),
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
    }
}
