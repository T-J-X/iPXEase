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

        let older = try verified.manifest.artifact(id: "ubuntu-22.04.5-desktop-amd64")
        #expect(older.byteCount == 4_762_707_968)
        #expect(older.sha256 == "bfd1cee02bc4f35db939e69b934ba49a39a378797ce9aee20f6e3e3e728fefbf")
        #expect(older.variant == "LTS · older release")
        #expect(older.compatibleRecipeID == nil)
        #expect(older.publisherVerification.signingKeyFingerprint == artifact.publisherVerification.signingKeyFingerprint)
        #expect(older.sources.allSatisfy { $0.url.scheme == "https" })
    }

    @Test("bundled Debian and Arch providers are exact, official, and remain qualification-gated")
    func bundledDebianAndArchProviders() throws {
        let providers = try DownloadProviderManifest.verifiedBuiltInOfficialCatalog()
        #expect(providers.map(\.manifest.providerID) == [
            DownloadProviderManifest.builtInUbuntu.providerID,
            DownloadProviderManifest.builtInDebian.providerID,
            DownloadProviderManifest.builtInArchLinux.providerID,
        ])

        let debian = try #require(providers[1].manifest.artifacts.first)
        #expect(debian.version == "13.6.0")
        #expect(debian.byteCount == 791_674_880)
        #expect(debian.sha256 == "65273beed27b2df543b68b65630ba525cfbad8df2b12035732b2dff87d6664e7")
        #expect(debian.compatibleRecipeID == "org.pxestudio.debian.stable")
        #expect(debian.publisherVerification.signingKeyFingerprint == "10460DAD76165AD81FBC0CE9988021A964E6EA7D")
        #expect(debian.sources.first?.allowedRedirectHosts.contains("saimei.ftp.acc.umu.se") == true)

        let arch = try #require(providers[2].manifest.artifacts.first)
        #expect(arch.version == "2026.08.01")
        #expect(arch.byteCount == 1_597_014_016)
        #expect(arch.sha256 == "4e82dced1c4fd3e498b22a853f8db2a4d262d32b97e7e07d97390d9e425ffe5e")
        #expect(arch.compatibleRecipeID == "org.pxestudio.archlinux")
        #expect(arch.publisherVerification.signingKeyFingerprint == "3E80CA1A8B89F69CBA57D98A76A5EF9054449A5C")
        #expect(arch.publisherVerification.checksumSignatureURL?.lastPathComponent == "archlinux-2026.08.01-x86_64.iso.sig")
        #expect(providers.dropFirst().allSatisfy { $0.manifest.trustTier == .officialBuiltIn })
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

        var unsignedArchive = archive
        unsignedArchive.signatureAlgorithm = .none
        unsignedArchive.signature = Data()
        #expect(throws: DownloadProviderError.signatureInvalid) {
            _ = try DownloadProviderVerifier.verify(unsignedArchive, trustStore: trust, context: .init())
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
        let jobID = UUID()
        let now = Date()
        var job = DownloadJob(
            id: jobID,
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
            stagingRelativePath: "jobs/\(jobID.uuidString).part",
            createdAt: now, updatedAt: now, completedAt: now,
            events: [.init(sequence: 0, kind: .completed, message: "not actually verified")]
        )
        #expect(throws: DownloadProviderError.self) { try job.validate() }
        job.verificationState = .verified
        job.actualSHA256 = job.expectedSHA256
        try job.validate()
    }

    @Test("Download cleanup paths must identify the job and its exact retained filename")
    func downloadPathOwnership() throws {
        let id = try #require(UUID(uuidString: "ABCDEF00-1234-4567-890A-000000000001"))
        let other = UUID()
        let digest = String(repeating: "a", count: 64)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        var job = DownloadJob(
            id: id, providerID: "org.example.fixture", providerVersion: SemanticVersion("1.0.0")!,
            providerManifestSHA256: digest, artifactID: "fixture", artifactDisplayName: "Fixture",
            filename: "Résumé.iso", destinationMode: .downloadOnly, automaticallyImport: false,
            state: .completed, verificationState: .verified, expectedByteCount: 1, receivedByteCount: 1,
            expectedSHA256: digest, actualSHA256: digest, stagingRelativePath: "jobs/\(id.uuidString).part",
            completedRelativePath: "completed/\(id.uuidString)/Résumé.iso",
            createdAt: date, updatedAt: date, completedAt: date
        )
        try job.validate()
        var legacy = job
        legacy.stagingRelativePath = "downloads/\(id.uuidString.lowercased()).partial"
        try legacy.validate()
        for partial in [
            "jobs/\(other.uuidString).part", "completed/\(id.uuidString)/Résumé.iso",
            "downloads/\(other.uuidString.lowercased()).partial", "downloads/\(id.uuidString).partial",
            "jobs/\(id.uuidString.lowercased()).part", "downloads/\(id.uuidString.lowercased()).part"
        ] {
            var changed = job
            changed.stagingRelativePath = partial
            #expect(throws: DownloadProviderError.self) { try changed.validate() }
        }
        for retained in [
            "completed/\(other.uuidString)/Résumé.iso", "completed/\(id.uuidString)/another.iso",
            "completed/\(id.uuidString)/Re\u{301}sume\u{301}.iso", job.stagingRelativePath
        ] {
            var changed = job
            changed.completedRelativePath = retained
            #expect(throws: DownloadProviderError.self) { try changed.validate() }
        }
        job.completedRelativePath = nil
        job.destinationMode = .managedLibrary
        job.automaticallyImport = true
        try job.validate()
        job.filename = "old.iso\0other.iso"
        #expect(throws: DownloadProviderError.self) { try job.validate() }
    }

    @Test("explicit local trust creates a bounded user provider without publisher-authenticity claims")
    func explicitLocalUserTrustProvider() throws {
        let request = userTrustedSourceRequest()
        let verified = try request.verifiedProvider()
        let artifact = try #require(verified.manifest.artifacts.first)
        let source = try #require(artifact.sources.first)

        #expect(verified.manifest.providerID == request.providerID)
        #expect(verified.manifest.trustTier == .userTrusted)
        #expect(verified.manifest.publisher == "Local user-configured source")
        #expect(verified.manifest.releaseNotes.contains("publisher authenticity is not asserted"))
        #expect(verified.signatureAlgorithm == .none)
        #expect(verified.keyID == DownloadProviderVerifier.explicitLocalUserTrustKeyID)
        #expect(artifact.publisherVerification.kind == .explicitLocalUserTrustDigest)
        #expect(artifact.publisherVerification.checksumDocumentURL == request.provenanceURL)
        #expect(artifact.publisherVerification.checksumSignatureURL == nil)
        #expect(artifact.publisherVerification.signingKeyFingerprint == nil)
        #expect(artifact.byteCount == request.exactByteCount)
        #expect(artifact.sha256 == request.sha256)
        #expect(source.url == request.sourceURL)
        #expect(source.allowedRedirectHosts == request.allowedRedirectHosts)
    }

    @Test("custom source trust preserves exact catalog identity with a fractional approval time")
    func fractionalUserTrustTime() throws {
        var request = userTrustedSourceRequest()
        let wholeSecond = try request.verifiedProvider()
        request.trustedAt = request.trustedAt.addingTimeInterval(0.25)
        let verified = try request.verifiedProvider()
        let decoded = try DownloadProviderCanonicalizer.decode(verified.canonicalManifest)

        var approved = wholeSecond.manifest
        approved.createdAt = request.trustedAt
        let direct = try DownloadProviderVerifier.acceptExplicitLocalUserTrust(approved, confirmed: true)
        #expect(direct == verified)
        #expect(decoded == verified.manifest)
        #expect(verified == wholeSecond)
        #expect(try DownloadProviderCanonicalizer.encode(verified.manifest) == verified.canonicalManifest)
        #expect(DownloadProviderVerifier.sha256(verified.canonicalManifest) == verified.manifestSHA256)
    }

    @Test("user sources reject raw URLs, missing trust, weak metadata, and redirect-host expansion")
    func explicitLocalUserTrustBounds() {
        var missingTrust = userTrustedSourceRequest()
        missingTrust.confirmsLocalUserTrust = false
        #expect(throws: DownloadProviderError.self) { try missingTrust.validate() }

        var plaintext = userTrustedSourceRequest()
        plaintext.sourceURL = URL(string: "http://downloads.example/custom.iso")!
        #expect(throws: DownloadProviderError.self) { try plaintext.validate() }

        var credentialed = userTrustedSourceRequest()
        credentialed.sourceURL = URL(string: "https://user:secret@downloads.example/custom.iso")!
        #expect(throws: DownloadProviderError.self) { try credentialed.validate() }

        var queryBearing = userTrustedSourceRequest()
        queryBearing.sourceURL = URL(string: "https://downloads.example/custom.iso?token=secret")!
        #expect(throws: DownloadProviderError.self) { try queryBearing.validate() }

        var fragmentBearing = userTrustedSourceRequest()
        fragmentBearing.provenanceURL = URL(string: "https://downloads.example/releases/custom#untrusted-state")!
        #expect(throws: DownloadProviderError.self) { try fragmentBearing.validate() }

        var redirectExpanded = userTrustedSourceRequest()
        redirectExpanded.allowedRedirectHosts = ["mirror.example"]
        #expect(throws: DownloadProviderError.self) { try redirectExpanded.validate() }

        var unsafeFilename = userTrustedSourceRequest()
        unsafeFilename.filename = "../custom.iso"
        #expect(throws: DownloadProviderError.self) { try unsafeFilename.validate() }

        var unknownArchitecture = userTrustedSourceRequest()
        unknownArchitecture.architecture = .unknown
        #expect(throws: DownloadProviderError.self) { try unknownArchitecture.validate() }

        var unknownFamily = userTrustedSourceRequest()
        unknownFamily.family = .unknown
        #expect(throws: DownloadProviderError.self) { try unknownFamily.validate() }

        var sameProvenance = userTrustedSourceRequest()
        sameProvenance.provenanceURL = sameProvenance.sourceURL
        #expect(throws: DownloadProviderError.self) { try sameProvenance.validate() }

        var isoProvenance = userTrustedSourceRequest()
        isoProvenance.provenanceURL = URL(string: "https://downloads.example/provenance.iso")!
        #expect(throws: DownloadProviderError.self) { try isoProvenance.validate() }

        var uppercaseDigest = userTrustedSourceRequest()
        uppercaseDigest.sha256 = String(repeating: "A", count: 64)
        #expect(throws: DownloadProviderError.self) { try uppercaseDigest.validate() }

        var absentSize = userTrustedSourceRequest()
        absentSize.exactByteCount = 0
        #expect(throws: DownloadProviderError.self) { try absentSize.validate() }
    }
}

private func userTrustedSourceRequest() -> UserTrustedDownloadSourceInstallRequest {
    UserTrustedDownloadSourceInstallRequest(
        sourceID: UUID(uuidString: "66000000-0000-0000-0000-000000000001")!,
        displayName: "Custom Linux 1.0",
        sourceURL: URL(string: "https://downloads.example/custom-linux-1.0.iso")!,
        provenanceURL: URL(string: "https://downloads.example/releases/custom-linux-1.0")!,
        exactByteCount: 4_294_967_296,
        sha256: String(repeating: "a", count: 64),
        allowedRedirectHosts: ["downloads.example", "mirror.example"],
        architecture: .x86_64,
        family: .custom,
        trustedAt: Date(timeIntervalSince1970: 1_800_000_000),
        confirmsLocalUserTrust: true,
        expectedRevision: 1
    )
}
