import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Qualification publication context")
struct QualificationPublicationContextTests {
    @Test("context derives one exact profile route and keeps Secure Boot distinct")
    func derivesExactProfileRoute() throws {
        let image = ManagedBootImage(
            id: UUID(),
            originalFilename: "Ubuntu.iso",
            storedFilename: "ubuntu.iso",
            byteCount: 4_096,
            sha256: String(repeating: "a", count: 64),
            importedAt: Date(timeIntervalSince1970: 100),
            classification: ISOClassification(
                family: .ubuntu,
                displayName: "Ubuntu",
                version: "24.04.4",
                architecture: .x86_64,
                supportedFirmware: [.bios, .uefiX64, .secureBootX64],
                requiredRelativePaths: ["casper/vmlinuz", "casper/initrd"],
                recipeID: "org.pxestudio.ubuntu.lts"
            ),
            state: .ready
        )
        let context = QualificationPublicationContext(
            recipeManifestSHA256: String(repeating: "b", count: 64),
            appBuild: "0.1.0+1",
            helperBuild: "0.1.0+1",
            sourceCommit: String(repeating: "1", count: 40),
            packageSHA256: String(repeating: "2", count: 64),
            appSHA256: String(repeating: "3", count: 64),
            helperSHA256: String(repeating: "4", count: 64),
            toolchainSHA256: String(repeating: "c", count: 64),
            machineIdentifier: "MacBookPro",
            topologySHA256: String(repeating: "d", count: 64)
        )
        let profile = PXECore.BootProfile(
            name: "Ubuntu Manual",
            imageID: image.id,
            allowedFirmware: [.legacyBIOS, .uefiX64],
            installMode: .manual,
            createdAt: Date(timeIntervalSince1970: 10),
            updatedAt: Date(timeIntervalSince1970: 20)
        )
        let generationID = UUID()
        let ordinary = try context.routeIdentity(
            for: image,
            profile: profile,
            firmware: .uefiX64,
            secureBoot: false,
            publicationGenerationID: generationID
        )
        let secure = try context.routeIdentity(
            for: image,
            profile: profile,
            firmware: .uefiX64,
            secureBoot: true,
            publicationGenerationID: generationID
        )
        let expectedProfileSHA256 = try QualificationPublicationContext.profileSHA256(profile)

        #expect(ordinary.profileID == profile.id)
        #expect(ordinary.profileRevision == profile.revision)
        #expect(ordinary.profileSHA256 == expectedProfileSHA256)
        #expect(ordinary.installMode == .manual)
        #expect(ordinary.unattendedBundleSHA256 == nil)
        #expect(ordinary.imageFamily == .ubuntu)
        #expect(ordinary.imageSHA256 == image.sha256)
        #expect(ordinary.recipeManifestSHA256 == String(repeating: "b", count: 64))
        #expect(!ordinary.secureBoot)
        #expect(secure.secureBoot)
        #expect(ordinary != secure)
    }
}
