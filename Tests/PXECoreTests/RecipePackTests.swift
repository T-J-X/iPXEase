import CryptoKit
import Foundation
import Testing
@testable import PXECore

@Suite("Trusted recipe packs")
struct RecipePackTests {
    @Test("bundled core pack is canonical, hash pinned, and keeps derivatives non-Ready")
    func verifiesBundledCorePack() throws {
        let archive = try RecipePackArchive.bundled(.builtInCore)
        let verified = try RecipePackVerifier.verify(
            archive,
            trustStore: .init(),
            context: .init(
                appVersion: try #require(SemanticVersion("0.1.0")),
                bundledManifestDigests: [RecipePackManifest.builtInCore.packID: archive.manifestSHA256]
            )
        )

        #expect(verified.manifest.packID == "org.pxestudio.core")
        #expect(verified.manifest.version == SemanticVersion("1.4.0"))
        #expect(verified.manifest.supersedes?.version == SemanticVersion("1.3.0"))
        #expect(verified.assets.count == 2)
        let ubuntuAsset = try #require(verified.assets.first)
        #expect(ubuntuAsset.relativePath == RecipePackManifest.builtInUbuntuAutoinstallAssetPath)
        let ubuntuText = String(decoding: ubuntuAsset.data, as: UTF8.self)
        #expect(ubuntuText.contains("name: direct"))
        #expect(ubuntuText.contains("username: ubuntu"))
        #expect(ubuntuText.contains("install-server: false"))
        #expect(ubuntuText.contains("allow-pw: false"))
        #expect(ubuntuText.contains("disable_root: true"))
        #expect(ubuntuText.contains("PXE_INSTALL_SUCCESS"))
        #expect(ubuntuText.contains("PXE_FIRST_BOOT_SUCCESS"))
        #expect(!ubuntuText.contains("allow-pw: true"))
        let windowsAsset = try #require(verified.assets.first { $0.relativePath == RecipePackManifest.builtInWindowsUnattendQualificationAssetPath })
        let windowsText = String(decoding: windowsAsset.data, as: UTF8.self)
        #expect(windowsText.contains("Windows unattended qualification template"))
        #expect(windowsText.contains("BypassTPMCheck"))
        #expect(windowsText.contains("BypassStorageCheck"))
        #expect(windowsText.contains("<Name>Admin</Name>"))
        #expect(windowsText.contains("<Value></Value>"))
        #expect(windowsText.contains("PXE_WINDOWS_UNATTENDED_COMPLETE"))
        #expect(!windowsText.contains("PXEase lab draft"))
        #expect(!windowsText.localizedCaseInsensitiveContains("password2026"))
        #expect(verified.manifest.recipes.filter { $0.readinessTier == .ready }.map(\.id) == [
            "org.pxestudio.windows11.ltsc2024",
            "org.pxestudio.ubuntu.lts",
        ])
        let inspectedWindows = try #require(verified.manifest.recipes.first {
            $0.id == BootRecipeManifest.inspectedWindowsRecipeID
        })
        #expect(inspectedWindows.readinessTier == .experimental)
        #expect(inspectedWindows.validatedReleasePatterns.isEmpty)
        #expect(inspectedWindows.secureBootPolicy == .unsupported)
        #expect(inspectedWindows.installationSourceStrategy == .sessionReadOnlySMB)
        #expect(!inspectedWindows.limitations.isEmpty)
        let inspectedFixtures = verified.manifest.fixtures.filter {
            $0.expectedRecipeID == BootRecipeManifest.inspectedWindowsRecipeID
        }
        #expect(inspectedFixtures.count == 2)
        #expect(inspectedFixtures.allSatisfy { $0.expectedReadiness == .experimental })
        for derivative in ["bazzite", "cachyos", "pop-os", "nobara"] {
            let recipe = try #require(verified.manifest.recipes.first { $0.id == "org.pxestudio.\(derivative)" })
            #expect(recipe.family == .custom)
            #expect(recipe.readinessTier == .actionRequired)
            #expect(!recipe.limitations.isEmpty)
        }
    }

    @Test("The retained 1.3 predecessor keeps its exact manifest and unattended asset identities")
    func retainedPredecessorIsByteExact() throws {
        let archive = try RecipePackArchive.bundled(.builtInCoreV13)
        #expect(archive.manifestSHA256 == RecipePackManifest.builtInCoreV13ManifestSHA256)
        let verified = try RecipePackVerifier.verify(
            archive,
            trustStore: .init(),
            context: .init(
                appVersion: try #require(SemanticVersion("0.1.0")),
                bundledManifestDigests: [RecipePackManifest.builtInCoreV13.packID: RecipePackManifest.builtInCoreV13ManifestSHA256]
            )
        )
        #expect(verified.manifest.version == SemanticVersion("1.3.0"))
        #expect(verified.manifest.supersedes?.version == SemanticVersion("1.2.0"))
        #expect(!verified.manifest.recipes.contains { $0.id == BootRecipeManifest.inspectedWindowsRecipeID })
        #expect(verified.manifest.supportAssets == RecipePackManifest.builtInCore.supportAssets)
        let current = try RecipePackArchive.bundled(.builtInCore)
        #expect(verified.assets.map(\.data) == current.assets.map(\.data))
    }

    @Test("pinned Ed25519 pack verifies canonical bytes and every support asset")
    func verifiesSignedPackAndSupportAssets() throws {
        let privateKey = Curve25519.Signing.PrivateKey()
        let assetData = Data("fixture support data".utf8)
        let assetPath = try ManagedRelativePath("configs/ubuntu.cfg")
        var manifest = RecipePackManifest.builtInCore
        manifest.packID = "org.example.recipes"
        manifest.supersedes = nil
        manifest.publisherID = "org.example"
        manifest.version = try #require(SemanticVersion("1.2.3"))
        manifest.trustPolicy = .pinnedPublisherKey
        manifest.supportAssets = [.init(
            relativePath: assetPath,
            byteCount: Int64(assetData.count),
            sha256: RecipePackVerifier.sha256(assetData)
        )]
        let archive = try signedArchive(manifest, assetPath: assetPath, assetData: assetData, privateKey: privateKey)
        let verified = try RecipePackVerifier.verify(
            archive,
            trustStore: .init(keys: [.init(
                publisherID: manifest.publisherID,
                keyID: "release-2026",
                rawRepresentation: privateKey.publicKey.rawRepresentation
            )]),
            context: .init(appVersion: try #require(SemanticVersion("0.1.0")))
        )

        #expect(verified.manifest == manifest)
        #expect(verified.assets == [.init(relativePath: assetPath, data: assetData)])
    }

    @Test("digest, canonicalization, signature, support asset, and compatibility failures fail closed")
    func rejectsInvalidPackInputs() throws {
        let privateKey = Curve25519.Signing.PrivateKey()
        var manifest = RecipePackManifest.builtInCore
        manifest.packID = "org.example.rejections"
        manifest.supersedes = nil
        manifest.publisherID = "org.example"
        manifest.trustPolicy = .pinnedPublisherKey
        let trust = RecipePackTrustStore(keys: [.init(
            publisherID: manifest.publisherID,
            keyID: "release-2026",
            rawRepresentation: privateKey.publicKey.rawRepresentation
        )])
        let context = RecipePackVerificationContext(appVersion: try #require(SemanticVersion("0.1.0")))
        let valid = try signedArchive(manifest, privateKey: privateKey)

        var badDigest = valid
        badDigest.manifestSHA256 = String(repeating: "0", count: 64)
        #expect(throws: RecipePackError.digestMismatch) {
            _ = try RecipePackVerifier.verify(badDigest, trustStore: trust, context: context)
        }

        var badSignature = valid
        badSignature.signature[0] ^= 0xff
        #expect(throws: RecipePackError.signatureInvalid) {
            _ = try RecipePackVerifier.verify(badSignature, trustStore: trust, context: context)
        }

        let prettyEncoder = JSONEncoder()
        prettyEncoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        prettyEncoder.dateEncodingStrategy = .iso8601
        var noncanonical = valid
        noncanonical.canonicalManifest = try prettyEncoder.encode(manifest)
        noncanonical.manifestSHA256 = RecipePackVerifier.sha256(noncanonical.canonicalManifest)
        noncanonical.signature = try privateKey.signature(for: noncanonical.canonicalManifest)
        #expect(throws: RecipePackError.manifestNotCanonical) {
            _ = try RecipePackVerifier.verify(noncanonical, trustStore: trust, context: context)
        }

        let assetPath = try ManagedRelativePath("configs/changed.cfg")
        let expected = Data("expected".utf8)
        manifest.supportAssets = [.init(
            relativePath: assetPath,
            byteCount: Int64(expected.count),
            sha256: RecipePackVerifier.sha256(expected)
        )]
        let changed = try signedArchive(
            manifest,
            assetPath: assetPath,
            assetData: Data("modified".utf8),
            privateKey: privateKey
        )
        #expect(throws: RecipePackError.supportAssetInvalid(assetPath.rawValue)) {
            _ = try RecipePackVerifier.verify(changed, trustStore: trust, context: context)
        }

        manifest.supportAssets = []
        manifest.minimumAppVersion = try #require(SemanticVersion("2.0.0"))
        let future = try signedArchive(manifest, privateKey: privateKey)
        #expect(throws: RecipePackError.incompatibleApplication) {
            _ = try RecipePackVerifier.verify(future, trustStore: trust, context: context)
        }
    }

    @Test("ready recipes require exact releases, complete source strategy, and matching fixtures")
    func validatesReadyPolicyAndFixtures() throws {
        let archive = try RecipePackArchive.bundled(.builtInCore)
        let context = RecipePackVerificationContext(
            appVersion: try #require(SemanticVersion("0.1.0")),
            bundledManifestDigests: [RecipePackManifest.builtInCore.packID: archive.manifestSHA256]
        )

        var wildcard = RecipePackManifest.builtInCore
        wildcard.recipes[0].validatedReleasePatterns = ["24.04*"]
        let wildcardArchive = try RecipePackArchive.bundled(wildcard)
        let wildcardContext = RecipePackVerificationContext(
            appVersion: context.appVersion,
            bundledManifestDigests: [wildcard.packID: wildcardArchive.manifestSHA256]
        )
        #expect(throws: RecipePackError.self) {
            _ = try RecipePackVerifier.verify(wildcardArchive, trustStore: .init(), context: wildcardContext)
        }

        var mismatched = RecipePackManifest.builtInCore
        mismatched.fixtures[0].expectedRecipeID = "org.pxestudio.debian.stable"
        let mismatchedArchive = try RecipePackArchive.bundled(mismatched)
        let mismatchedContext = RecipePackVerificationContext(
            appVersion: context.appVersion,
            bundledManifestDigests: [mismatched.packID: mismatchedArchive.manifestSHA256]
        )
        #expect(throws: RecipePackError.fixtureFailed(mismatched.fixtures[0].id)) {
            _ = try RecipePackVerifier.verify(mismatchedArchive, trustStore: .init(), context: mismatchedContext)
        }
    }

    @Test("Inspected Windows layout fixtures cannot turn an unqualified generic recipe into Ready")
    func inspectedRecipeCannotClaimReady() throws {
        var promoted = RecipePackManifest.builtInCore
        let index = try #require(promoted.recipes.firstIndex { $0.id == BootRecipeManifest.inspectedWindowsRecipeID })
        promoted.recipes[index].readinessTier = .ready
        let archive = try RecipePackArchive.bundled(promoted)
        let context = RecipePackVerificationContext(
            appVersion: try #require(SemanticVersion("0.1.0")),
            bundledManifestDigests: [promoted.packID: archive.manifestSHA256]
        )
        #expect(throws: RecipePackError.self) {
            _ = try RecipePackVerifier.verify(archive, trustStore: .init(), context: context)
        }
    }

    @Test("semantic versions follow precedence and reject ambiguous core identifiers")
    func semanticVersionContract() throws {
        let versions = ["1.0.0-alpha", "1.0.0-alpha.1", "1.0.0-beta", "1.0.0", "1.0.1"]
            .compactMap(SemanticVersion.init)
        #expect(versions == versions.sorted())
        #expect(SemanticVersion("01.0.0") == nil)
        #expect(SemanticVersion("1.0") == nil)
        #expect(SemanticVersion("1.0.0-01") == nil)
        #expect(SemanticVersion("1.0.0+build.7")?.description == "1.0.0+build.7")
    }

    private func signedArchive(
        _ manifest: RecipePackManifest,
        assetPath: ManagedRelativePath? = nil,
        assetData: Data? = nil,
        privateKey: Curve25519.Signing.PrivateKey
    ) throws -> RecipePackArchive {
        let manifestData = try RecipePackCanonicalizer.encode(manifest)
        let assets: [RecipePackEmbeddedAsset]
        if let assetPath, let assetData {
            assets = [.init(relativePath: assetPath, data: assetData)]
        } else {
            assets = try manifest.supportAssets.map { descriptor in
                guard let data = RecipePackManifest.bundledSupportAssetData(for: descriptor.relativePath) else {
                    throw RecipePackError.supportAssetInvalid(descriptor.relativePath.rawValue)
                }
                return .init(relativePath: descriptor.relativePath, data: data)
            }
        }
        return RecipePackArchive(
            canonicalManifest: manifestData,
            manifestSHA256: RecipePackVerifier.sha256(manifestData),
            signatureAlgorithm: .ed25519,
            keyID: "release-2026",
            signature: try privateKey.signature(for: manifestData),
            assets: assets
        )
    }
}
