import CryptoKit
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("User-trusted download sources")
struct UserTrustedDownloadSourceTests {
    @Test("an inactive source preserves the reviewed bytes through reopen and activation")
    func inactiveProviderRoundTrip() async throws {
        let fixture = try UserSourceFixture()
        defer { fixture.cleanup() }
        let file = fixture.root.appendingPathComponent("provider.sqlite3")
        let request = fixture.installRequest
        let provider = try request.verifiedProvider()
        let installed = try await CatalogStore(catalogURL: file).installDownloadProvider(
            provider, activate: false, expectedRevision: 0, installedAt: request.trustedAt
        )
        #expect(installed.providers.isEmpty)

        let reopened = CatalogStore(catalogURL: file)
        let stored = try await reopened.installedDownloadProvider(
            providerID: provider.manifest.providerID,
            version: provider.manifest.version,
            manifestSHA256: provider.manifestSHA256
        )
        let manifest = try #require(stored)
        #expect(manifest == provider.manifest)
        #expect(try DownloadProviderCanonicalizer.encode(manifest) == provider.canonicalManifest)

        let active = try await reopened.installDownloadProvider(
            provider, activate: true, expectedRevision: installed.revision, installedAt: request.trustedAt
        )
        #expect(active.providers == [provider.manifest])
        #expect(try await CatalogStore(catalogURL: file).downloadListing() == active)
    }

    @Test("verified user source downloads exact bytes, survives restart, and removes after history")
    func lifecycleAndRestart() async throws {
        let fixture = try UserSourceFixture()
        defer { fixture.cleanup() }
        let manager = try fixture.manager()
        let initial = try await manager.listing()
        #expect(initial.providers.count == 3)

        var request = fixture.installRequest
        // The in-process editor supplies Date() directly, without a wire round trip.
        request.trustedAt = request.trustedAt.addingTimeInterval(0.25)
        request.expectedRevision = initial.revision
        let installed = try await manager.installUserTrustedSource(request)
        let provider = try #require(installed.providers.first(where: { $0.providerID == request.providerID }))
        let artifact = try #require(provider.artifacts.first)
        #expect(provider.createdAt == fixture.installRequest.trustedAt)
        let expected = try request.verifiedProvider()
        #expect(provider == expected.manifest)
        #expect(provider.trustTier == .userTrusted)
        #expect(artifact.publisherVerification.kind == .explicitLocalUserTrustDigest)
        #expect(artifact.publisherVerification.checksumSignatureURL == nil)
        #expect(artifact.publisherVerification.signingKeyFingerprint == nil)

        let jobID = UUID(uuidString: "77000000-0000-0000-0000-000000000002")!
        _ = try await manager.createJob(.init(
            providerID: provider.providerID,
            providerVersion: provider.version,
            artifactID: artifact.id,
            destinationMode: .downloadOnly,
            automaticallyImport: false,
            expectedRevision: installed.revision
        ), commandID: jobID)
        let completed = try await fixture.waitForJob(manager, id: jobID, state: .completed)
        #expect(completed.expectedByteCount == Int64(fixture.bytes.count))
        #expect(completed.expectedSHA256 == fixture.digest)
        #expect(completed.actualSHA256 == fixture.digest)

        let reopenedManager = try fixture.manager()
        let reopened = try await reopenedManager.listing()
        #expect(reopened.providers.contains(where: { $0.providerID == request.providerID }))
        #expect(reopened.jobs.first(where: { $0.id == jobID })?.state == .completed)
        let replayedInstall = try await reopenedManager.installUserTrustedSource(request)
        #expect(replayedInstall == reopened)

        await #expect(throws: ServiceError.self) {
            _ = try await reopenedManager.removeUserTrustedSource(.init(
                sourceID: request.sourceID,
                expectedRevision: reopened.revision
            ))
        }

        let withoutHistory = try await reopenedManager.controlJob(.init(
            jobID: jobID,
            action: .removeHistory,
            expectedRevision: reopened.revision
        ))
        let removed = try await reopenedManager.removeUserTrustedSource(.init(
            sourceID: request.sourceID,
            expectedRevision: withoutHistory.revision
        ))
        #expect(!removed.providers.contains(where: { $0.providerID == request.providerID }))

        let finalManager = try fixture.manager()
        let final = try await finalManager.listing()
        #expect(!final.providers.contains(where: { $0.providerID == request.providerID }))
        #expect(final.providers.contains(where: { $0.trustTier == .officialBuiltIn }))
        let replayedRemoval = try await finalManager.removeUserTrustedSource(.init(
            sourceID: request.sourceID,
            expectedRevision: withoutHistory.revision
        ))
        #expect(replayedRemoval == final)
    }

    @Test("manager fails closed before persistence for an unconfirmed or stale user source")
    func invalidAndStaleRequests() async throws {
        let fixture = try UserSourceFixture()
        defer { fixture.cleanup() }
        let manager = try fixture.manager()
        let initial = try await manager.listing()

        var unconfirmed = fixture.installRequest
        unconfirmed.confirmsLocalUserTrust = false
        unconfirmed.expectedRevision = initial.revision
        await #expect(throws: ServiceError.self) {
            _ = try await manager.installUserTrustedSource(unconfirmed)
        }

        var stale = fixture.installRequest
        stale.expectedRevision = initial.revision - 1
        await #expect(throws: ServiceError.self) {
            _ = try await manager.installUserTrustedSource(stale)
        }

        let listing = try await manager.listing()
        #expect(listing.providers.allSatisfy { $0.trustTier != .userTrusted })
    }

    @Test("catalog rejects publisher-looking or malformed local-trust records")
    func catalogRejectsTrustShapeBypass() async throws {
        let fixture = try UserSourceFixture()
        defer { fixture.cleanup() }
        let store = CatalogStore(catalogURL: fixture.root.appendingPathComponent("forged-catalog.sqlite3"))
        let accepted = try fixture.installRequest.verifiedProvider()

        var publisherLookingEnvelope = accepted
        publisherLookingEnvelope.keyID = "publisher-release-key"
        await #expect(throws: ServiceError.self) {
            _ = try await store.installDownloadProvider(
                publisherLookingEnvelope,
                activate: true,
                expectedRevision: 0
            )
        }

        var malformedManifest = accepted.manifest
        malformedManifest.publisher = "Unverified publisher claim"
        let malformedCanonical = try DownloadProviderCanonicalizer.encode(malformedManifest)
        let malformed = VerifiedDownloadProvider(
            manifest: malformedManifest,
            canonicalManifest: malformedCanonical,
            manifestSHA256: DownloadProviderVerifier.sha256(malformedCanonical),
            signatureAlgorithm: .none,
            keyID: DownloadProviderVerifier.explicitLocalUserTrustKeyID
        )
        await #expect(throws: ServiceError.self) {
            _ = try await store.installDownloadProvider(
                malformed,
                activate: true,
                expectedRevision: 0
            )
        }

        var misleadingManifest = accepted.manifest
        misleadingManifest.releaseNotes = "Publisher verified and guaranteed authentic."
        misleadingManifest.artifacts[0].releaseNotes = "Publisher signature verified."
        misleadingManifest.artifacts[0].publisherVerification.checksumDocumentURL = URL(
            string: "https://unrelated.example/checksums"
        )!
        let misleadingCanonical = try DownloadProviderCanonicalizer.encode(misleadingManifest)
        let misleading = VerifiedDownloadProvider(
            manifest: misleadingManifest,
            canonicalManifest: misleadingCanonical,
            manifestSHA256: DownloadProviderVerifier.sha256(misleadingCanonical),
            signatureAlgorithm: .none,
            keyID: DownloadProviderVerifier.explicitLocalUserTrustKeyID
        )
        await #expect(throws: ServiceError.self) {
            _ = try await store.installDownloadProvider(
                misleading,
                activate: true,
                expectedRevision: 0
            )
        }
    }

    @Test("user source rejects bytes that do not match the trusted exact size")
    func rejectsWrongDownloadedBytes() async throws {
        let fixture = try UserSourceFixture()
        defer { fixture.cleanup() }
        var wrongBytes = fixture.bytes
        wrongBytes.append(0xff)
        let manager = try fixture.manager(transferBytes: wrongBytes)
        let initial = try await manager.listing()

        var request = fixture.installRequest
        request.expectedRevision = initial.revision
        let installed = try await manager.installUserTrustedSource(request)
        let provider = try #require(installed.providers.first(where: { $0.providerID == request.providerID }))
        let artifact = try #require(provider.artifacts.first)
        let jobID = UUID(uuidString: "77000000-0000-0000-0000-000000000003")!
        _ = try await manager.createJob(.init(
            providerID: provider.providerID,
            providerVersion: provider.version,
            artifactID: artifact.id,
            destinationMode: .downloadOnly,
            automaticallyImport: false,
            expectedRevision: installed.revision
        ), commandID: jobID)

        let failed = try await fixture.waitForJob(manager, id: jobID, state: .failed)
        #expect(failed.verificationState != .verified)
        #expect(failed.completedRelativePath == nil)
        #expect(failed.actualSHA256 == nil)
    }
}

private struct UserSourceFixture {
    let root: URL
    let libraryRoot: URL
    let library: ManagedLibrary
    let bytes: Data
    let digest: String
    let installRequest: UserTrustedDownloadSourceInstallRequest

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PXEStudioUserSourceTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        libraryRoot = root.appendingPathComponent("Library", isDirectory: true)
        library = try ManagedLibrary(root: libraryRoot, mounter: nil)
        bytes = Data((0..<65_537).map { UInt8($0 % 251) })
        digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        installRequest = UserTrustedDownloadSourceInstallRequest(
            sourceID: UUID(uuidString: "77000000-0000-0000-0000-000000000001")!,
            displayName: "User Linux fixture",
            sourceURL: URL(string: "https://downloads.example/user-linux.iso")!,
            provenanceURL: URL(string: "https://downloads.example/releases/user-linux")!,
            exactByteCount: Int64(bytes.count),
            sha256: digest,
            allowedRedirectHosts: ["downloads.example"],
            architecture: .x86_64,
            family: .custom,
            trustedAt: Date(timeIntervalSince1970: 1_800_000_000),
            confirmsLocalUserTrust: true,
            expectedRevision: 0
        )
    }

    func manager(transferBytes: Data? = nil) throws -> DownloadManager {
        try DownloadManager(
            libraryRoot: libraryRoot,
            library: library,
            transport: StaticUserSourceTransport(bytes: transferBytes ?? bytes),
            minimumFreeSpaceReserve: 0,
            availableCapacity: { _ in .max }
        )
    }

    func waitForJob(
        _ manager: DownloadManager,
        id: UUID,
        state: DownloadJobState
    ) async throws -> DownloadJob {
        for _ in 0..<500 {
            if let job = try await manager.listing().jobs.first(where: { $0.id == id }), job.state == state {
                return job
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw ServiceError.importFailed("Timed out waiting for user-source download state \(state.rawValue).")
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: root)
    }
}

private struct StaticUserSourceTransport: DownloadTransport {
    let bytes: Data

    func transfer(
        _ request: DownloadTransferRequest,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> DownloadTransferResult {
        try request.validate()
        try bytes.write(to: request.destinationURL)
        progress(Int64(bytes.count))
        return DownloadTransferResult(
            finalURL: request.sourceURL,
            totalByteCount: Int64(bytes.count),
            strongETag: "\"user-source-v1\"",
            lastModified: "Sun, 02 Aug 2026 12:00:00 GMT"
        )
    }
}
