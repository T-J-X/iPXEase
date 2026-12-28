import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Official download presentation", .serialized)
@MainActor
struct DownloadPresentationTests {
    @Test("listing failures remain inline in Settings")
    func inlineListingFailure() async {
        let service = StudioServiceStub()
        service.downloadListingResults = [.failure(StudioServiceError.helperUnavailable)]
        let model = StudioAppModel(service: service)

        await model.refreshDownloads()

        #expect(model.downloadFailure?.contains("helper") == true)
        #expect(model.presentedError == nil)
    }

    @Test("workspace presents every current and historical artifact supplied by a provider")
    func catalogVersionsAndSearch() throws {
        var provider = DownloadProviderManifest.builtInUbuntu
        let current = try #require(provider.artifacts.first)
        var historical = current
        historical.id = "ubuntu-22.04.5-desktop-amd64"
        historical.displayName = "Ubuntu 22.04.5 LTS Desktop"
        historical.version = "22.04.5"
        historical.filename = "ubuntu-22.04.5-desktop-amd64.iso"
        provider.artifacts = [historical, current]

        let allItems = StudioDownloadCatalogPresentation.items(
            in: [provider],
            matching: ""
        )
        let historicalItems = StudioDownloadCatalogPresentation.items(
            in: [provider],
            matching: "22.04"
        )

        #expect(allItems.map(\.artifact.id) == [current.id, historical.id])
        #expect(historicalItems.map(\.artifact.id) == [historical.id])
        #expect(StudioDownloadCatalogPresentation.itemCount(in: [provider]) == 2)
    }

    @Test("creation and controls preserve the authoritative optimistic revision")
    func creationAndControl() async throws {
        let provider = DownloadProviderManifest.builtInUbuntu
        let verified = try DownloadProviderManifest.verifiedBuiltInUbuntu()
        let artifact = try #require(provider.artifacts.first)
        let initial = DownloadListing(
            revision: 7,
            providers: [provider],
            providerManifestSHA256: [provider.providerID: verified.manifestSHA256]
        )
        let jobID = UUID()
        let job = DownloadJob(
            id: jobID,
            providerID: provider.providerID,
            providerVersion: provider.version,
            providerManifestSHA256: verified.manifestSHA256,
            artifactID: artifact.id,
            artifactDisplayName: artifact.displayName,
            filename: artifact.filename,
            destinationMode: .managedLibrary,
            automaticallyImport: true,
            state: .paused,
            expectedByteCount: artifact.byteCount,
            expectedSHA256: artifact.sha256,
            stagingRelativePath: "jobs/\(jobID.uuidString).part",
            events: [.init(sequence: 0, kind: .queued, message: "Queued.")]
        )
        let created = DownloadListing(
            revision: 8,
            providers: [provider],
            providerManifestSHA256: initial.providerManifestSHA256,
            jobs: [job]
        )
        let resumed = DownloadListing(
            revision: 9,
            providers: [provider],
            providerManifestSHA256: initial.providerManifestSHA256,
            jobs: [job]
        )
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.downloadListingResults = [.success(initial)]
        service.downloadMutationResults = [
            .success(.init(commandID: UUID(), listing: created)),
            .success(.init(commandID: UUID(), listing: resumed)),
        ]
        let model = StudioAppModel(service: service)

        await model.refreshDownloads()
        model.createDownload(provider: provider, artifact: artifact, automaticallyImport: true)
        try await waitUntil { service.downloadCreationCalls.count == 1 && !model.isPerformingCommand }

        #expect(service.downloadCreationCalls[0].expectedRevision == 7)
        #expect(service.downloadCreationCalls[0].automaticallyImport)
        #expect(service.downloadCreationCalls[0].destinationMode == .managedLibrary)
        #expect(model.downloadListing.revision == 8)

        model.controlDownload(job, action: .resume)
        try await waitUntil { service.downloadControlCalls.count == 1 && !model.isPerformingCommand }

        #expect(service.downloadControlCalls[0].expectedRevision == 8)
        #expect(service.downloadControlCalls[0].action == .resume)
        #expect(model.downloadListing.revision == 9)
    }

    @Test("user source install and removal preserve authority revisions")
    func userSourceLifecycle() async throws {
        let builtIn = DownloadProviderManifest.builtInUbuntu
        let builtInDigest = try DownloadProviderManifest.verifiedBuiltInUbuntu().manifestSHA256
        let request = trustedSource()
        let userProvider = try request.verifiedProvider()
        let initial = DownloadListing(
            revision: 11,
            providers: [builtIn],
            providerManifestSHA256: [builtIn.providerID: builtInDigest]
        )
        let installed = DownloadListing(
            revision: 12,
            providers: [builtIn, userProvider.manifest],
            providerManifestSHA256: [
                builtIn.providerID: builtInDigest,
                userProvider.manifest.providerID: userProvider.manifestSHA256,
            ]
        )
        let removed = DownloadListing(
            revision: 13,
            providers: [builtIn],
            providerManifestSHA256: [builtIn.providerID: builtInDigest]
        )
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.downloadListingResults = [.success(initial)]
        service.downloadSourceMutationResults = [
            .success(.init(commandID: UUID(), listing: installed)),
            .success(.init(commandID: UUID(), listing: removed)),
        ]
        let model = StudioAppModel(service: service)

        await model.refreshDownloads()
        #expect(await model.installUserTrustedDownloadSource(request))
        #expect(service.downloadSourceInstallCalls.count == 1)
        #expect(service.downloadSourceInstallCalls[0].expectedRevision == 11)
        #expect(model.downloadListing.revision == 12)

        #expect(await model.removeUserTrustedDownloadSource(providerID: request.providerID))
        #expect(service.downloadSourceRemovalCalls.count == 1)
        #expect(service.downloadSourceRemovalCalls[0].expectedRevision == 12)
        #expect(model.downloadListing.revision == 13)
    }

    @Test("two custom ISO rows have independent controls without changing built-in identifiers")
    func customSourceControls() throws {
        var request = trustedSource()
        let first = try request.verifiedProvider().manifest
        request.sourceID = UUID(uuidString: "7a000000-0000-0000-0000-000000000002")!
        let second = try request.verifiedProvider().manifest
        let builtIn = DownloadProviderManifest.builtInUbuntu
        let originalID = try #require(builtIn.artifacts.first?.id)
        let firstID = try #require(first.artifacts.first?.id)
        let secondID = try #require(second.artifacts.first?.id)
        #expect(firstID == secondID)

        for operation in ["details", "provenance", "downloadOnly", "downloadAndImport"] {
            let a = StudioControlID.Downloads.artifact(operation, id: firstID, provider: first)
            let b = StudioControlID.Downloads.artifact(operation, id: secondID, provider: second)
            #expect(a != b)
            #expect(a == "downloads.artifact.\(first.providerID)/\(firstID).\(operation)")
            #expect(b == "downloads.artifact.\(second.providerID)/\(secondID).\(operation)")
            let existing = StudioControlID.Downloads.artifact(operation, id: originalID, provider: builtIn)
            #expect(existing == "downloads.artifact.\(originalID).\(operation)")
        }
    }

    private func trustedSource() -> UserTrustedDownloadSourceInstallRequest {
        let sourceID = UUID(uuidString: "7a000000-0000-0000-0000-000000000001")!
        return UserTrustedDownloadSourceInstallRequest(
            sourceID: sourceID,
            displayName: "Trusted recovery image",
            sourceURL: URL(string: "https://downloads.example/recovery.iso")!,
            provenanceURL: URL(string: "https://downloads.example/releases/recovery")!,
            exactByteCount: 4_294_967_296,
            sha256: String(repeating: "d", count: 64),
            allowedRedirectHosts: ["downloads.example"],
            architecture: .x86_64,
            family: .custom,
            confirmsLocalUserTrust: true,
            expectedRevision: 0
        )
    }

    @Test("destructive history copy distinguishes retained ISO deletion")
    func destructiveHistoryCopy() {
        let jobID = UUID()
        let now = Date()
        var retained = DownloadJob(
            id: jobID,
            providerID: "org.example.provider",
            providerVersion: SemanticVersion("1.0.0")!,
            providerManifestSHA256: String(repeating: "a", count: 64),
            artifactID: "installer",
            artifactDisplayName: "Recovery installer",
            filename: "recovery.iso",
            destinationMode: .downloadOnly,
            automaticallyImport: false,
            state: .completed,
            verificationState: .verified,
            expectedByteCount: 1,
            receivedByteCount: 1,
            expectedSHA256: String(repeating: "b", count: 64),
            actualSHA256: String(repeating: "b", count: 64),
            stagingRelativePath: "jobs/\(jobID.uuidString).part",
            completedRelativePath: "completed/\(jobID.uuidString)/recovery.iso",
            createdAt: now, updatedAt: now, completedAt: now
        )
        #expect(StudioDownloadDestructiveCopy.historyRemovalTitle(for: retained).contains("Delete ISO"))
        #expect(StudioDownloadDestructiveCopy.historyRemovalMessage(for: retained).contains("permanently deletes"))

        retained.completedRelativePath = nil
        #expect(StudioDownloadDestructiveCopy.historyRemovalTitle(for: retained) == "Remove History")
        #expect(StudioDownloadDestructiveCopy.historyRemovalMessage(for: retained).contains("partial file"))
    }

    private func waitUntil(
        timeout: Duration = .seconds(2),
        condition: @escaping @MainActor () -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while !condition() {
            guard clock.now < deadline else {
                Issue.record("Timed out waiting for the download model action")
                return
            }
            await Task.yield()
        }
    }
}
