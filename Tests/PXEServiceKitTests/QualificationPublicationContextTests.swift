import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Qualification publication context")
struct QualificationPublicationContextTests {
    @Test("context expands declared firmware and keeps Secure Boot distinct")
    func expandsExactFirmwareDimensions() throws {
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
            toolchainSHA256: String(repeating: "c", count: 64),
            machineIdentifier: "MacBookPro",
            topologySHA256: String(repeating: "d", count: 64)
        )
        let generationID = UUID()
        let dimensions = context.dimensions(for: image, generationID: generationID)

        #expect(dimensions.count == 3)
        #expect(dimensions.map(\.firmware) == [.legacyBIOS, .uefiX64, .uefiX64])
        #expect(dimensions.map(\.secureBoot) == [false, false, true])
        #expect(dimensions.allSatisfy { $0.imageSHA256 == image.sha256 })
        #expect(dimensions.allSatisfy { $0.generationID == generationID })
        #expect(dimensions.allSatisfy { $0.recipeManifestSHA256 == String(repeating: "b", count: 64) })
    }
}
