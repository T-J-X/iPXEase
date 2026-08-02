import Foundation
import Testing
@testable import PXECore

@Suite("Selective managed-copy removal contracts")
struct RemovalModelTests {
    private let imageID = UUID(uuidString: "5A100000-0000-0000-0000-000000000001")!
    private let primaryID = UUID(uuidString: "5A100000-0000-0000-0000-000000000002")!
    private let affectedID = UUID(uuidString: "5A100000-0000-0000-0000-000000000003")!
    private let timestamp = Date(timeIntervalSince1970: 2_000_200_000)

    @Test("selective consequence and preflight round-trip without bookmark authority")
    func validConsequenceRoundTrip() throws {
        let consequence = validConsequence()
        try consequence.validate()

        let preflight = ImageRemovalPreflight(
            imageID: imageID,
            catalogRevision: 17,
            resolvedTargets: [.init(
                target: .managedImageLocation(affectedID),
                ownership: .pxeStudioManaged,
                exactPath: "/Library/Images/secondary.iso",
                exists: true
            )],
            blockers: [],
            managedCopyConsequence: consequence,
            confirmationToken: UUID(uuidString: "5A100000-0000-0000-0000-000000000004")!,
            expiresAt: timestamp.addingTimeInterval(60)
        )
        let encoded = try JSONEncoder().encode(preflight)
        let decoded = try JSONDecoder().decode(ImageRemovalPreflight.self, from: encoded)
        let json = String(decoding: encoded, as: UTF8.self)

        #expect(decoded == preflight)
        #expect(decoded.managedCopyConsequence == consequence)
        #expect(!json.contains("bookmarkData"))
        #expect(!json.contains("bookmarkSHA256"))
    }

    @Test("affected copy must be an available nonprimary managed location with positive bytes")
    func affectedLocationInvariant() {
        var consequence = validConsequence()
        consequence.affectedLocation.isPrimary = true
        #expect(throws: ImageLocationContractError.self) { try consequence.validate() }

        consequence = validConsequence()
        consequence.affectedLocation.ownership = .referenced
        consequence.affectedLocation.storedFilename = nil
        #expect(throws: ImageLocationContractError.self) { try consequence.validate() }

        consequence = validConsequence()
        consequence.affectedLocation.availability = .changed
        #expect(throws: ImageLocationContractError.self) { try consequence.validate() }

        consequence = validConsequence()
        consequence.reclaimedByteCount = 0
        #expect(throws: ImageLocationContractError.self) { try consequence.validate() }

        consequence = validConsequence()
        consequence.canonicalDisplayName = "Spoofed\nimage"
        #expect(throws: ImageLocationContractError.self) { try consequence.validate() }
    }

    @Test("remaining locations exclude the target and preserve unique canonical identities")
    func remainingLocationIdentityInvariant() {
        var consequence = validConsequence()
        consequence.remainingLocations = []
        #expect(throws: ImageLocationContractError.self) { try consequence.validate() }

        consequence = validConsequence()
        consequence.remainingLocations.append(consequence.remainingLocations[0])
        #expect(throws: ImageLocationContractError.self) { try consequence.validate() }

        consequence = validConsequence()
        consequence.remainingLocations[0].id = affectedID
        #expect(throws: ImageLocationContractError.self) { try consequence.validate() }

        consequence = validConsequence()
        consequence.remainingLocations.append(managed(
            id: UUID(),
            canonicalImageID: UUID(),
            filename: "other-image.iso"
        ))
        #expect(throws: ImageLocationContractError.self) { try consequence.validate() }
    }

    @Test("remaining locations require one first, available, managed primary")
    func remainingPrimaryInvariant() {
        let secondary = managed(id: UUID(), filename: "third.iso")
        var consequence = validConsequence(remaining: [secondary, primary()])
        #expect(throws: ImageLocationContractError.self) { try consequence.validate() }

        consequence = validConsequence()
        consequence.remainingLocations[0].availability = .missing
        #expect(throws: ImageLocationContractError.self) { try consequence.validate() }

        consequence = validConsequence()
        consequence.remainingLocations[0].ownership = .legacyHybrid
        #expect(throws: ImageLocationContractError.self) { try consequence.validate() }

        var secondPrimary = secondary
        secondPrimary.isPrimary = true
        consequence = validConsequence(remaining: [primary(), secondPrimary])
        #expect(throws: ImageLocationContractError.self) { try consequence.validate() }
    }

    @Test("remaining location payload is bounded with the affected copy")
    func remainingLocationBound() throws {
        let maximumRemaining = (0..<(ImageLocationDisclosureListing.maximumLocations - 1)).map { index in
            managed(
                id: deterministicUUID(index),
                filename: "copy-\(index).iso",
                isPrimary: index == 0
            )
        }
        let maximum = validConsequence(remaining: maximumRemaining)
        try maximum.validate()

        var oversized = maximum
        oversized.remainingLocations.append(managed(
            id: deterministicUUID(ImageLocationDisclosureListing.maximumLocations),
            filename: "overflow.iso"
        ))
        #expect(throws: ImageLocationContractError.self) { try oversized.validate() }
    }

    private func validConsequence(
        remaining: [ImageLocationDisclosure]? = nil
    ) -> ManagedCopyRemovalConsequence {
        ManagedCopyRemovalConsequence(
            canonicalDisplayName: "Ubuntu 24.04 LTS",
            affectedLocation: managed(id: affectedID, filename: "secondary.iso"),
            remainingLocations: remaining ?? [primary(), referenced()],
            reclaimedByteCount: 4_294_967_296
        )
    }

    private func primary() -> ImageLocationDisclosure {
        managed(id: primaryID, filename: "primary.iso", isPrimary: true)
    }

    private func managed(
        id: UUID,
        canonicalImageID: UUID? = nil,
        filename: String,
        isPrimary: Bool = false
    ) -> ImageLocationDisclosure {
        ImageLocationDisclosure(
            id: id,
            canonicalImageID: canonicalImageID ?? imageID,
            ownership: .managed,
            storedFilename: filename,
            availability: .available,
            isPrimary: isPrimary,
            verifiedAt: timestamp,
            createdAt: timestamp
        )
    }

    private func referenced() -> ImageLocationDisclosure {
        ImageLocationDisclosure(
            id: UUID(uuidString: "5A100000-0000-0000-0000-000000000005")!,
            canonicalImageID: imageID,
            ownership: .referenced,
            volumeIdentifierHint: "External Ubuntu ISO",
            availability: .available,
            isPrimary: false,
            verifiedAt: timestamp,
            createdAt: timestamp
        )
    }

    private func deterministicUUID(_ index: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0001-%012x", index + 1))!
    }
}
