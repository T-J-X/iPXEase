import CryptoKit
import Foundation
import Testing
@testable import PXECore

@Suite("Official download providers")
struct DownloadProviderTests {
    @Test("bundled Ubuntu provider is canonical, exact, and publisher-provenanced")
    func bundledUbuntuProvider() throws {
        let archive = try DownloadProviderManifest.builtInUbuntuArchive()
        let verified = try DownloadProviderManifest.verifiedBuiltInUbuntu()
        let artifact = try verified.manifest.artifact(id: "ubuntu-24.04.4-desktop-amd64")

        #expect(verified.canonicalManifest == archive.canonicalManifest)
        #expect(verified.manifestSHA256 == archive.manifestSHA256)
        #expect(artifact.byteCount == 6_655_619_072)
        #expect(artifact.sha256 == "3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e")
        #expect(artifact.publisherVerification.signingKeyFingerprint == "843938DF228D22F7B3742BC0D94AA3F0EFE21092")
        #expect(artifact.compatibleRecipeID == "org.pxestudio.ubuntu.lts")
        #expect(artifact.sources.allSatisfy { $0.url.scheme == "https" })
    }

    @Test("pinned Ed25519 provider verifies exact bytes and rejects altered manifests")
    func signedProvider() throws {
        let privateKey = Curve25519.Signing.PrivateKey()
        var manifest = DownloadProviderManifest.builtInUbuntu
        manifest.providerID = "org.example.official-images"
        manifest.publisher = "Example Distribution"
        manifest.trustTier = .officialUserConfigured
        let canonical = try DownloadProviderCanonicalizer.encode(manifest)
        let archive = DownloadProviderArchive(
            canonicalManifest: canonical,
            manifestSHA256: DownloadProviderVerifier.sha256(canonical),
            signatureAlgorithm: .ed25519,
            keyID: "example-release",
            signature: try privateKey.signature(for: canonical)
        )
        let trust = RecipePackTrustStore(keys: [.init(
            publisherID: manifest.publisher,
            keyID: "example-release",
            rawRepresentation: privateKey.publicKey.rawRepresentation
        )])
        let verified = try DownloadProviderVerifier.verify(
            archive,
            trustStore: trust,
            context: .init()
        )
        #expect(verified.manifest == manifest)

        var altered = archive
        altered.canonicalManifest.append(0x20)
        #expect(throws: DownloadProviderError.canonicalBytesMismatch) {
            _ = try DownloadProviderVerifier.verify(altered, trustStore: trust, context: .init())
        }
    }

    @Test("provider and job validation reject unsafe mirrors and inconsistent completion")
    func providerAndJobBounds() throws {
        var manifest = DownloadProviderManifest.builtInUbuntu
        manifest.artifacts[0].sources[0].url = URL(string: "http://releases.ubuntu.com/unsafe.iso")!
        #expect(throws: DownloadProviderError.self) {
            try manifest.validate(appVersion: SemanticVersion("0.1.0")!)
        }

        let provider = try DownloadProviderManifest.verifiedBuiltInUbuntu()
        let artifact = try provider.manifest.artifact(id: "ubuntu-24.04.4-desktop-amd64")
        let job = DownloadJob(
            id: UUID(),
            providerID: provider.manifest.providerID,
            providerVersion: provider.manifest.version,
            providerManifestSHA256: provider.manifestSHA256,
            artifactID: artifact.id,
            artifactDisplayName: artifact.displayName,
            filename: artifact.filename,
            destinationMode: .managedLibrary,
            automaticallyImport: true,
            state: .completed,
            verificationState: .pending,
            expectedByteCount: artifact.byteCount,
            receivedByteCount: artifact.byteCount,
            expectedSHA256: artifact.sha256,
            stagingRelativePath: "jobs/test.part",
            completedAt: Date(),
            events: [.init(sequence: 0, kind: .completed, message: "not actually verified")]
        )
        #expect(throws: DownloadProviderError.self) { try job.validate() }
    }
}
