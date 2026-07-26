import CryptoKit
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Safe image removal")
struct RemovalTests {
    @Test("preflight resolves exact managed targets and confirmed removal commits")
    func removesOnlyConfirmedManagedTargets() async throws {
        let fixture = try await makeRemovalFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root.deletingLastPathComponent()) }
        let library = try ManagedLibrary(root: fixture.root, mounter: nil)
        let preflight = try await library.preflightRemoval(
            ImageRemovalPreflightRequest(
                imageID: fixture.image.id,
                targets: [.catalogRecord, .managedISOCopy, .extractedAssets]
            ),
            activeWorkCount: 0
        )
        #expect(preflight.canExecute)
        #expect(preflight.resolvedTargets.count == 3)
        #expect(preflight.resolvedTargets.filter { $0.ownership == .pxeStudioManaged }.allSatisfy {
            $0.exactPath?.hasPrefix(fixture.root.path) == true
        })

        let result = try await library.executeRemoval(
            confirmationToken: try #require(preflight.confirmationToken),
            operationID: UUID(),
            activeWorkCount: 0
        )
        #expect(!result.cleanupPending)
        #expect(result.removedTargets.count == 3)
        #expect(try await library.catalogSnapshot().images.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: fixture.iso.path))
        #expect(!FileManager.default.fileExists(atPath: fixture.assets.path))
        #expect(FileManager.default.fileExists(atPath: fixture.userSource.path))
    }

    @Test("dependency, active-work, source-location, and user-file blockers are explicit")
    func preflightBlockers() async throws {
        let fixture = try await makeRemovalFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root.deletingLastPathComponent()) }
        let library = try ManagedLibrary(root: fixture.root, mounter: nil)

        let catalogOnly = try await library.preflightRemoval(
            .init(imageID: fixture.image.id, targets: [.catalogRecord]),
            activeWorkCount: 0
        )
        #expect(!catalogOnly.canExecute)
        #expect(catalogOnly.blockers.contains { $0.contains("managed ISO") })
        #expect(catalogOnly.blockers.contains { $0.contains("extracted assets") })

        let locationID = UUID()
        let unsafe = try await library.preflightRemoval(
            .init(
                imageID: fixture.image.id,
                targets: [.sourceLocation(locationID), .userOwnedReferencedFile(locationID)]
            ),
            activeWorkCount: 2
        )
        #expect(!unsafe.canExecute)
        #expect(unsafe.blockers.contains { $0.contains("Active imports") })
        #expect(unsafe.blockers.contains { $0.contains("never deleted") })
        #expect(unsafe.resolvedTargets.contains { $0.ownership == .userOwned && !$0.exists })
    }

    @Test("deleting only extracted assets preserves the ISO and demotes readiness")
    func removesAssetsWithoutDeletingSource() async throws {
        let fixture = try await makeRemovalFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root.deletingLastPathComponent()) }
        let library = try ManagedLibrary(root: fixture.root, mounter: nil)
        let preflight = try await library.preflightRemoval(
            .init(imageID: fixture.image.id, targets: [.extractedAssets]),
            activeWorkCount: 0
        )
        _ = try await library.executeRemoval(
            confirmationToken: try #require(preflight.confirmationToken),
            operationID: UUID(),
            activeWorkCount: 0
        )

        let retained = try #require(try await library.catalogSnapshot().images.first)
        #expect(retained.state == .actionRequired)
        #expect(retained.extractedAssetIntegrityState == .failed)
        #expect(FileManager.default.fileExists(atPath: fixture.iso.path))
        #expect(!FileManager.default.fileExists(atPath: fixture.assets.path))
        #expect(FileManager.default.fileExists(atPath: fixture.userSource.path))
    }

    @Test("a catalog commit failure restores staged managed bytes")
    func restoresFilesWhenCatalogCommitFails() async throws {
        let fixture = try await makeRemovalFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root.deletingLastPathComponent()) }
        let library = try ManagedLibrary(root: fixture.root, mounter: nil)
        let preflight = try await library.preflightRemoval(
            .init(imageID: fixture.image.id, targets: [.catalogRecord, .managedISOCopy, .extractedAssets]),
            activeWorkCount: 0
        )
        let database = fixture.root.appendingPathComponent("catalog.sqlite3")
        let backup = fixture.root.appendingPathComponent("catalog.sqlite3.test-backup")
        try FileManager.default.moveItem(at: database, to: backup)
        try FileManager.default.createDirectory(at: database, withIntermediateDirectories: false)

        await #expect(throws: ServiceError.self) {
            try await library.executeRemoval(
                confirmationToken: try #require(preflight.confirmationToken),
                operationID: UUID(),
                activeWorkCount: 0
            )
        }
        #expect(FileManager.default.fileExists(atPath: fixture.iso.path))
        #expect(FileManager.default.fileExists(atPath: fixture.assets.path))
        #expect(FileManager.default.fileExists(atPath: fixture.userSource.path))
    }
}

private func makeRemovalFixture() async throws -> (
    root: URL,
    image: ManagedBootImage,
    iso: URL,
    assets: URL,
    userSource: URL
) {
    let parent = FileManager.default.temporaryDirectory
        .appendingPathComponent("PXERemovalTests-\(UUID().uuidString)", isDirectory: true)
    let root = parent.appendingPathComponent("Library", isDirectory: true)
    let imageID = UUID()
    let isoData = Data("iso".utf8)
    let kernelData = Data("kernel".utf8)
    let initrdData = Data("initrd".utf8)
    let iso = root.appendingPathComponent("Images/\(imageID.uuidString).iso")
    let assets = root.appendingPathComponent("Assets/\(imageID.uuidString)", isDirectory: true)
    let kernel = assets.appendingPathComponent("casper/vmlinuz")
    let initrd = assets.appendingPathComponent("casper/initrd")
    let userSource = parent.appendingPathComponent("user-owned.iso")
    try FileManager.default.createDirectory(at: iso.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: kernel.deletingLastPathComponent(), withIntermediateDirectories: true)
    try isoData.write(to: iso)
    try kernelData.write(to: kernel)
    try initrdData.write(to: initrd)
    try Data("user-owned".utf8).write(to: userSource)
    let image = ManagedBootImage(
        id: imageID,
        originalFilename: "ubuntu.iso",
        storedFilename: iso.lastPathComponent,
        byteCount: Int64(isoData.count),
        sha256: removalSHA256(isoData),
        importedAt: Date(),
        classification: ISOClassification(
            family: .ubuntu,
            displayName: "Ubuntu",
            version: "24.04.2",
            architecture: .x86_64,
            supportedFirmware: [.bios, .uefiX64],
            requiredRelativePaths: ["casper/vmlinuz", "casper/initrd"],
            recipeID: "org.pxestudio.ubuntu.lts",
            kernelArguments: ["ip=dhcp", "boot=casper"]
        ),
        state: .ready,
        sourceIntegrityState: .verified,
        sourceIntegrity: .init(byteCount: Int64(isoData.count), sha256: removalSHA256(isoData)),
        extractedAssetIntegrityState: .verified,
        extractedAssetIntegrity: [
            .init(relativePath: "casper/vmlinuz", byteCount: Int64(kernelData.count), sha256: removalSHA256(kernelData)),
            .init(relativePath: "casper/initrd", byteCount: Int64(initrdData.count), sha256: removalSHA256(initrdData)),
        ]
    )
    try await CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        .save(ImageCatalog(revision: 10, images: [image]))
    return (root, image, iso, assets, userSource)
}

private func removalSHA256(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}
