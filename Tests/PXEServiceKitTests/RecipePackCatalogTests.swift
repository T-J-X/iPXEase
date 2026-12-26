import CryptoKit
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Test("verified recipe-pack versions install idempotently, activate, roll back, and remove by revision")
func recipePackCatalogLifecycle() async throws {
    let root = try makeRecipePackCatalogDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))

    let core = try verifiedBundledPack(.builtInCore)
    let first = try await store.installRecipePack(
        core,
        activateAfterInstall: true,
        expectedRevision: 0,
        commandID: UUID(uuidString: "11000000-0000-0000-0000-000000000001")!
    )
    #expect(first.listing.revision == 1)
    #expect(first.listing.active?.id == "org.pxestudio.core@\(RecipePackManifest.builtInCore.version.description)")
    #expect(first.listing.previous == nil)

    let idempotent = try await store.installRecipePack(
        core,
        activateAfterInstall: true,
        expectedRevision: 1
    )
    #expect(idempotent.listing.revision == 1)
    #expect(idempotent.listing.records.count == 1)

    await #expect(throws: ServiceError.self) {
        _ = try await store.installRecipePack(core, activateAfterInstall: false, expectedRevision: 0)
    }

    var alteredSameVersion = RecipePackManifest.builtInCore
    alteredSameVersion.releaseNotes = "Different immutable bytes."
    let altered = try verifiedBundledPack(alteredSameVersion)
    await #expect(throws: ServiceError.self) {
        _ = try await store.installRecipePack(altered, activateAfterInstall: false, expectedRevision: 1)
    }

    var updateManifest = RecipePackManifest.builtInCore
    updateManifest.version = SemanticVersion("1.5.0")!
    updateManifest.supersedes = RecipePackVersionReference(
        packID: RecipePackManifest.builtInCore.packID,
        version: RecipePackManifest.builtInCore.version
    )
    updateManifest.releaseNotes = "Validated recipe refresh."
    let update = try verifiedBundledPack(updateManifest)
    let activated = try await store.installRecipePack(
        update,
        activateAfterInstall: true,
        expectedRevision: 1
    )
    #expect(activated.listing.revision == 2)
    #expect(activated.listing.active?.version == updateManifest.version)
    #expect(activated.listing.previous?.version == RecipePackManifest.builtInCore.version)

    let rolledBack = try await store.rollbackRecipePack(.init(expectedRevision: 2))
    #expect(rolledBack.listing.revision == 3)
    #expect(rolledBack.listing.active?.version == RecipePackManifest.builtInCore.version)
    #expect(rolledBack.listing.previous?.version == updateManifest.version)
    await #expect(throws: ServiceError.self) {
        _ = try await store.removeRecipePack(.init(
            packID: updateManifest.packID,
            version: updateManifest.version,
            expectedRevision: 3
        ))
    }

    let reactivated = try await store.activateRecipePack(.init(
        packID: updateManifest.packID,
        version: updateManifest.version,
        expectedRevision: 3
    ))
    #expect(reactivated.listing.revision == 4)
    #expect(reactivated.listing.active?.version == updateManifest.version)

    var stagedManifest = updateManifest
    stagedManifest.version = SemanticVersion("1.6.0")!
    stagedManifest.supersedes = RecipePackVersionReference(
        packID: updateManifest.packID,
        version: updateManifest.version
    )
    stagedManifest.releaseNotes = "Installed but inactive candidate."
    let staged = try verifiedBundledPack(stagedManifest)
    let installed = try await store.installRecipePack(
        staged,
        activateAfterInstall: false,
        expectedRevision: 4
    )
    #expect(installed.listing.revision == 5)
    #expect(installed.listing.records.first(where: { $0.version == stagedManifest.version })?.state == .installed)

    let removed = try await store.removeRecipePack(.init(
        packID: stagedManifest.packID,
        version: stagedManifest.version,
        expectedRevision: 5
    ))
    #expect(removed.listing.revision == 6)
    #expect(!removed.listing.records.contains(where: { $0.version == stagedManifest.version }))

    let reopened = try await CatalogStore(
        catalogURL: root.appendingPathComponent("catalog.sqlite3")
    ).listRecipePacks()
    #expect(reopened == removed.listing)
    let active = try #require(try await store.activeRecipePackManifest())
    #expect(active.manifest.version == updateManifest.version)
    #expect(active.manifestSHA256 == reopened.active?.manifestSHA256)
}

@Test("recipe-pack activation demotes Ready images invalidated by the new manifest")
func recipePackActivationDemotesInvalidatedImages() async throws {
    let root = try makeRecipePackCatalogDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let store = CatalogStore(catalogURL: databaseURL)
    let core = try verifiedBundledPack(.builtInCore)
    let imageID = UUID(uuidString: "22000000-0000-0000-0000-000000000001")!
    let image = ManagedBootImage(
        id: imageID,
        originalFilename: "ubuntu-24.04.4-desktop-amd64.iso",
        storedFilename: "\(imageID.uuidString).iso",
        byteCount: 1_024,
        sha256: String(repeating: "a", count: 64),
        importedAt: Date(timeIntervalSince1970: 1_700_000_000),
        classification: ISOClassification(
            family: .ubuntu,
            displayName: "Ubuntu 24.04.4 LTS Desktop",
            version: "24.04.4",
            architecture: .x86_64,
            supportedFirmware: [.bios, .uefiX64],
            requiredRelativePaths: ["casper/vmlinuz", "casper/initrd"],
            recipeID: "org.pxestudio.ubuntu.lts",
            kernelArguments: ["ip=dhcp", "boot=casper"],
            recipePackID: core.manifest.packID,
            recipePackVersion: core.manifest.version.description,
            recipePackManifestSHA256: core.manifestSHA256
        ),
        state: .ready
    )
    try await store.save(ImageCatalog(revision: 8, images: [image]))

    let initial = try await store.installRecipePack(core, activateAfterInstall: true, expectedRevision: 0)
    #expect(initial.demotedImageIDs.isEmpty)
    #expect(try await store.load().images.first?.state == .ready)

    var detectionOnly = RecipePackManifest.builtInCore
    detectionOnly.version = SemanticVersion("1.5.0")!
    detectionOnly.supersedes = RecipePackVersionReference(
        packID: detectionOnly.packID,
        version: RecipePackManifest.builtInCore.version
    )
    detectionOnly.releaseNotes = "Compatible recipes still require fresh validation under new signed bytes."
    let next = try verifiedBundledPack(detectionOnly)
    let result = try await store.installRecipePack(next, activateAfterInstall: true, expectedRevision: 1)
    #expect(result.demotedImageIDs == [imageID])

    let catalog = try await store.load()
    let demoted = try #require(catalog.images.first)
    #expect(catalog.revision == 9)
    #expect(demoted.state == .actionRequired)
    #expect(demoted.statusMessage == "The active recipe pack no longer validates this image.")
    #expect(demoted.classification.recommendation?.contains("Re-run validation") == true)

    var thirdManifest = detectionOnly
    thirdManifest.version = SemanticVersion("1.6.0")!
    thirdManifest.supersedes = RecipePackVersionReference(
        packID: thirdManifest.packID,
        version: detectionOnly.version
    )
    thirdManifest.releaseNotes = "Advance the rollback window while retaining image references."
    let third = try verifiedBundledPack(thirdManifest)
    _ = try await store.installRecipePack(third, activateAfterInstall: true, expectedRevision: 2)
    await #expect(throws: ServiceError.self) {
        _ = try await store.removeRecipePack(.init(
            packID: core.manifest.packID,
            version: core.manifest.version,
            expectedRevision: 3
        ))
    }
}

@Test("managed recipe-pack files are immutable, restart-stable, and cleaned up when catalog commit fails")
func managedRecipePackFilesAndFailureRecovery() async throws {
    let root = try makeRecipePackCatalogDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let privateKey = Curve25519.Signing.PrivateKey()
    let trustStore = RecipePackTrustStore(keys: [.init(
        publisherID: "org.example",
        keyID: "example-release",
        rawRepresentation: privateKey.publicKey.rawRepresentation
    )])
    let library = try ManagedLibrary(root: root, mounter: nil, recipePackTrustStore: trustStore)

    let seeded = try await library.recipePacks()
    #expect(seeded.revision == 1)
    #expect(seeded.active?.packID == "org.pxestudio.core")
    let coreRoot = root.appendingPathComponent("Support/Packs/org.pxestudio.core/\(RecipePackManifest.builtInCore.version.description)")
    #expect(FileManager.default.fileExists(atPath: coreRoot.appendingPathComponent("manifest.json").path))
    #expect(FileManager.default.fileExists(atPath: coreRoot.appendingPathComponent("trust.json").path))

    let assetData = Data("#!ipxe\necho verified support asset\n".utf8)
    let assetPath = try ManagedRelativePath("templates/example.ipxe")
    var externalManifest = RecipePackManifest.builtInCore
    externalManifest.packID = "org.example.recipes"
    externalManifest.version = SemanticVersion("1.0.0")!
    externalManifest.supersedes = nil
    externalManifest.publisherID = "org.example"
    externalManifest.provenance = "https://example.invalid/pxe-recipes/releases/1.0.0"
    externalManifest.trustPolicy = .pinnedPublisherKey
    externalManifest.releaseNotes = "Signed external test pack with one hash-bound support asset."
    externalManifest.supportAssets = [.init(
        relativePath: assetPath,
        byteCount: Int64(assetData.count),
        sha256: RecipePackVerifier.sha256(assetData)
    )]
    let canonical = try RecipePackCanonicalizer.encode(externalManifest)
    let signature = try privateKey.signature(for: canonical)
    let archive = RecipePackArchive(
        canonicalManifest: canonical,
        manifestSHA256: RecipePackVerifier.sha256(canonical),
        signatureAlgorithm: .ed25519,
        keyID: "example-release",
        signature: signature,
        assets: [.init(relativePath: assetPath, data: assetData)]
    )
    let installed = try await library.installRecipePack(
        .init(archive: archive, activateAfterInstall: false, expectedRevision: 1),
        commandID: UUID(uuidString: "33000000-0000-0000-0000-000000000001")!
    )
    #expect(installed.listing.revision == 2)
    let record = try #require(installed.listing.records.first(where: {
        $0.packID == externalManifest.packID
    }))
    #expect(record.state == .installed)
    #expect(record.signatureAlgorithm == .ed25519)
    #expect(record.supportAssetCount == 1)
    let externalRoot = root.appendingPathComponent("Support/Packs/org.example.recipes/1.0.0")
    #expect(try Data(contentsOf: externalRoot.appendingPathComponent("Assets/templates/example.ipxe")) == assetData)

    let reopened = try ManagedLibrary(root: root, mounter: nil, recipePackTrustStore: trustStore)
    #expect(try await reopened.recipePacks() == installed.listing)

    let failureRoot = try makeRecipePackCatalogDirectory()
    defer { try? FileManager.default.removeItem(at: failureRoot) }
    let failing = try ManagedLibrary(
        root: failureRoot,
        mounter: nil,
        faultInjector: { point in
            if point == .recipePackFilesCommitted { throw InjectedRecipePackFileFailure() }
        }
    )
    await #expect(throws: InjectedRecipePackFileFailure.self) {
        _ = try await failing.recipePacks()
    }
    let failedCoreRoot = failureRoot.appendingPathComponent("Support/Packs/org.pxestudio.core/\(RecipePackManifest.builtInCore.version.description)")
    #expect(!FileManager.default.fileExists(atPath: failedCoreRoot.path))
    let packsRoot = failureRoot.appendingPathComponent("Support/Packs")
    #expect(try FileManager.default.contentsOfDirectory(atPath: packsRoot.path).allSatisfy {
        !$0.hasPrefix(".staging-")
    })
    let recovered = try ManagedLibrary(root: failureRoot, mounter: nil)
    #expect(try await recovered.recipePacks().active?.packID == "org.pxestudio.core")
}

@Test("managed library upgrades 1.2 through its exact 1.3 predecessor without rewriting retained versions")
func upgradesOlderBundledCorePack() async throws {
    let root = try makeRecipePackCatalogDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    var oldCore = RecipePackManifest.builtInCoreV13
    oldCore.version = SemanticVersion("1.2.0")!
    oldCore.supersedes = nil
    oldCore.releaseNotes = "Pre-Windows bundled core fixture."
    let removedRecipeIDs = Set(oldCore.recipes.filter { $0.family == .windows }.map(\.id))
    oldCore.recipes.removeAll { removedRecipeIDs.contains($0.id) }
    oldCore.fixtures.removeAll { removedRecipeIDs.contains($0.expectedRecipeID) }
    let oldVerified = try verifiedBundledPack(oldCore)
    let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
    let imageID = UUID(uuidString: "44000000-0000-0000-0000-000000000001")!
    let isoData = Data("retained-ubuntu-iso".utf8)
    let kernelData = Data("retained-kernel".utf8)
    let initrdData = Data("retained-initrd".utf8)
    let imageURL = root.appendingPathComponent("Images/\(imageID.uuidString).iso")
    let kernelURL = root.appendingPathComponent("Assets/\(imageID.uuidString)/casper/vmlinuz")
    let initrdURL = root.appendingPathComponent("Assets/\(imageID.uuidString)/casper/initrd")
    try FileManager.default.createDirectory(
        at: imageURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    try FileManager.default.createDirectory(
        at: kernelURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    try isoData.write(to: imageURL)
    try kernelData.write(to: kernelURL)
    try initrdData.write(to: initrdURL)
    let image = ManagedBootImage(
        id: imageID,
        originalFilename: "ubuntu-24.04.4-desktop-amd64.iso",
        storedFilename: "\(imageID.uuidString).iso",
        byteCount: Int64(isoData.count),
        sha256: RecipePackVerifier.sha256(isoData),
        importedAt: Date(timeIntervalSince1970: 1_700_000_000),
        classification: ISOClassification(
            family: .ubuntu,
            displayName: "Ubuntu 24.04.4 LTS Desktop",
            version: "24.04.4",
            architecture: .x86_64,
            supportedFirmware: [.bios, .uefiX64],
            requiredRelativePaths: ["casper/vmlinuz", "casper/initrd"],
            recipeID: "org.pxestudio.ubuntu.lts",
            kernelArguments: ["ip=dhcp", "boot=casper"],
            recipePackID: oldVerified.manifest.packID,
            recipePackVersion: oldVerified.manifest.version.description,
            recipePackManifestSHA256: oldVerified.manifestSHA256
        ),
        state: .ready,
        sourceIntegrityState: .verified,
        sourceIntegrity: .init(
            byteCount: Int64(isoData.count),
            sha256: RecipePackVerifier.sha256(isoData)
        ),
        extractedAssetIntegrityState: .verified,
        extractedAssetIntegrity: [
            .init(
                relativePath: "casper/vmlinuz",
                byteCount: Int64(kernelData.count),
                sha256: RecipePackVerifier.sha256(kernelData)
            ),
            .init(
                relativePath: "casper/initrd",
                byteCount: Int64(initrdData.count),
                sha256: RecipePackVerifier.sha256(initrdData)
            ),
        ]
    )
    try await store.save(ImageCatalog(revision: 1, images: [image]))
    _ = try await store.installRecipePack(
        oldVerified,
        activateAfterInstall: true,
        expectedRevision: 0
    )

    let library = try ManagedLibrary(root: root, mounter: nil)
    let upgraded = try await library.recipePacks()
    #expect(upgraded.active?.version == RecipePackManifest.builtInCore.version)
    #expect(upgraded.previous?.version == SemanticVersion("1.3.0"))
    #expect(upgraded.records.count == 3)
    let original = try #require(upgraded.records.first { $0.version == SemanticVersion("1.2.0") })
    #expect(original.manifestSHA256 == oldVerified.manifestSHA256)
    let predecessor = try #require(upgraded.records.first { $0.version == SemanticVersion("1.3.0") })
    #expect(predecessor.manifestSHA256 == RecipePackManifest.builtInCoreV13ManifestSHA256)
    let rebound = try #require(try await library.catalogSnapshot().images.first)
    #expect(rebound.state == .ready)
    #expect(rebound.classification.recipePackVersion == RecipePackManifest.builtInCore.version.description)
    #expect(rebound.classification.recipePackManifestSHA256 == upgraded.active?.manifestSHA256)
    #expect(rebound.classification.recommendation == nil)
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent(
        "Support/Packs/org.pxestudio.core/\(RecipePackManifest.builtInCore.version.description)/manifest.json"
    ).path))
    let predecessorBytes = try Data(contentsOf: root.appendingPathComponent(
        "Support/Packs/org.pxestudio.core/1.3.0/manifest.json"
    ))
    #expect(RecipePackVerifier.sha256(predecessorBytes) == RecipePackManifest.builtInCoreV13ManifestSHA256)
}

@Test("managed library advances the retained 1.3 pack directly and preserves its manifest bytes")
func upgradesRetainedBundledCorePredecessor() async throws {
    let root = try makeRecipePackCatalogDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let predecessor = try verifiedBundledPack(.builtInCoreV13)
    #expect(predecessor.manifestSHA256 == RecipePackManifest.builtInCoreV13ManifestSHA256)
    let predecessorRoot = root.appendingPathComponent("Support/Packs/org.pxestudio.core/1.3.0", isDirectory: true)
    try FileManager.default.createDirectory(at: predecessorRoot, withIntermediateDirectories: true)
    let predecessorBytes = try RecipePackCanonicalizer.encode(predecessor.manifest)
    try predecessorBytes.write(to: predecessorRoot.appendingPathComponent("manifest.json"))
    let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
    _ = try await store.installRecipePack(predecessor, activateAfterInstall: true, expectedRevision: 0)
    let library = try ManagedLibrary(root: root, mounter: nil)
    let upgraded = try await library.recipePacks()
    #expect(upgraded.active?.version == RecipePackManifest.builtInCore.version)
    #expect(upgraded.previous?.version == predecessor.manifest.version)
    #expect(upgraded.records.count == 2)
    #expect(upgraded.previous?.manifestSHA256 == RecipePackManifest.builtInCoreV13ManifestSHA256)
    let retainedBytes = try Data(contentsOf: predecessorRoot.appendingPathComponent("manifest.json"))
    #expect(retainedBytes == predecessorBytes)
    #expect(RecipePackVerifier.sha256(retainedBytes) == RecipePackManifest.builtInCoreV13ManifestSHA256)
}

private func verifiedBundledPack(_ manifest: RecipePackManifest) throws -> VerifiedRecipePack {
    let archive = try RecipePackArchive.bundled(manifest)
    return try RecipePackVerifier.verify(
        archive,
        trustStore: .init(),
        context: .init(
            appVersion: SemanticVersion("1.0.0")!,
            bundledManifestDigests: [manifest.packID: archive.manifestSHA256]
        )
    )
}

private func makeRecipePackCatalogDirectory() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(
        "pxe-recipe-pack-catalog-tests-\(UUID().uuidString)",
        isDirectory: true
    )
    try FileManager.default.createDirectory(
        at: root,
        withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700]
    )
    return root
}

private struct InjectedRecipePackFileFailure: Error {}
