import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@MainActor
@Suite("Usable completed downloads")
struct DownloadCompletionPresentationTests {
    enum TemporaryBlocker: CaseIterable {
        case imagePreparation, helperMaintenance, softwareUpdate

        var expectedReason: String {
            switch self {
            case .imagePreparation: "image preparation"
            case .helperMaintenance: "helper maintenance"
            case .softwareUpdate: "software update"
            }
        }
    }

    @Test("file reveal trusts only the service's fresh job lookup and requires no privileged helper")
    func finderUsesServiceAuthority() async {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        let validatedURL = URL(fileURLWithPath: "/private/tmp/validated-download.iso")
        service.completedDownloadFileURLHandler = { _ in validatedURL }
        var revealed: [URL] = []
        let model = StudioAppModel(service: service, revealDownloadInFinder: { revealed.append($0) })
        model.helperStatus = .notRegistered
        model.hasManagementOwner = false
        model.libraryLocation = "/untrusted/path/from/presentation"
        var cachedJob = makeJob()
        cachedJob.completedRelativePath = "../../untrusted.iso"
        model.downloadListing = .init(jobs: [cachedJob])

        await model.showCompletedDownloadInFinder(cachedJob.id)

        #expect(service.completedDownloadFileURLCalls == [cachedJob.id])
        #expect(revealed == [validatedURL])
        #expect(model.revealingDownloadIDs.isEmpty)
        #expect(service.downloadCreationCalls.isEmpty)
        #expect(service.downloadControlCalls.isEmpty)
        #expect(model.presentedError == nil)
    }

    @Test("a disappeared retained file reports recovery without opening a stale location")
    func missingFileDoesNotReveal() async {
        let service = StudioServiceStub()
        service.completedDownloadFileURLHandler = { _ in
            throw StudioServiceError.completedDownloadAccessUnavailable
        }
        var revealed: [URL] = []
        let model = StudioAppModel(service: service, revealDownloadInFinder: { revealed.append($0) })

        await model.showCompletedDownloadInFinder(UUID())

        #expect(revealed.isEmpty)
        #expect(model.presentedError?.contains("Could not reveal this download") == true)
        #expect(model.revealingDownloadIDs.isEmpty)
    }

    @Test("repeated clicks share one in-flight file lookup")
    func finderLookupIsSingleFlight() async throws {
        let service = StudioServiceStub()
        var continuations: [CheckedContinuation<URL, any Error>] = []
        service.completedDownloadFileURLHandler = { _ in
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuations.append($0) }
        }
        var revealed: [URL] = []
        let model = StudioAppModel(service: service, revealDownloadInFinder: { revealed.append($0) })
        let jobID = UUID()
        var firstFinished = false
        let first = Task {
            await model.showCompletedDownloadInFinder(jobID)
            firstFinished = true
        }
        defer {
            first.cancel()
            for continuation in continuations { continuation.resume(throwing: CancellationError()) }
            continuations.removeAll()
        }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(2))
        while continuations.isEmpty, !firstFinished, clock.now < deadline { await Task.yield() }
        try #require(continuations.count == 1)

        var duplicateFinished = false
        let duplicate = Task {
            await model.showCompletedDownloadInFinder(jobID)
            duplicateFinished = true
        }
        defer { duplicate.cancel() }
        let duplicateDeadline = clock.now.advanced(by: .seconds(2))
        while !duplicateFinished, continuations.count == 1, clock.now < duplicateDeadline {
            await Task.yield()
        }
        try #require(duplicateFinished)
        let pending = continuations.removeFirst()
        pending.resume(returning: URL(fileURLWithPath: "/private/tmp/validated-download.iso"))
        let completionDeadline = clock.now.advanced(by: .seconds(2))
        while !firstFinished, clock.now < completionDeadline { await Task.yield() }
        try #require(firstFinished)

        #expect(service.completedDownloadFileURLCalls == [jobID])
        #expect(revealed.count == 1)
        #expect(model.revealingDownloadIDs.isEmpty)
    }

    @Test("cancelled lookups remain silent and never open Finder")
    func cancelledReveal() async {
        let service = StudioServiceStub()
        service.completedDownloadFileURLHandler = { _ in throw CancellationError() }
        var revealed: [URL] = []
        let model = StudioAppModel(service: service, revealDownloadInFinder: { revealed.append($0) })

        await model.showCompletedDownloadInFinder(UUID())

        #expect(revealed.isEmpty)
        #expect(model.presentedError == nil)
        #expect(model.revealingDownloadIDs.isEmpty)
    }

    @Test("Show in Library follows immutable imported image identity among duplicate names")
    func importedImageIdentity() {
        let service = StudioServiceStub()
        let first = makeImage()
        let imported = makeImage()
        service.initialSnapshot.images = [first, imported]
        let model = StudioAppModel(service: service)
        let job = makeJob(imageID: imported.id)
        model.downloadListing = .init(jobs: [job])

        model.showDownloadedImageInLibrary(job.id)

        #expect(model.destination == .images)
        #expect(model.pendingImageRevealID == imported.id)
        #expect(model.pendingImageRevealID != first.id)
    }

    @Test("a removed imported image cannot redirect to a different item with the same name")
    func removedImportedImage() {
        let service = StudioServiceStub()
        service.initialSnapshot.images = [makeImage()]
        let model = StudioAppModel(service: service)
        let job = makeJob(imageID: UUID())
        model.downloadListing = .init(jobs: [job])

        #expect(!model.downloadedImageRevealAvailability(for: job.id).isEnabled)
        model.showDownloadedImageInLibrary(job.id)

        #expect(model.destination == .overview)
        #expect(model.pendingImageRevealID == nil)
        #expect(model.presentedError?.contains("no longer in the library") == true)
    }

    @Test("removal confirmed before a retry cannot delete the newly retained ISO")
    func changedConfirmation() async throws {
        let retained = makeJob()
        var original = retained
        original.state = .cancelled
        original.receivedByteCount = 0
        original.actualSHA256 = nil
        original.verificationState = .pending
        original.completedRelativePath = nil
        let first = DownloadListing(revision: 7, jobs: [original])
        let latest = DownloadListing(revision: 9, jobs: [retained])
        try first.validate()
        try latest.validate()
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.downloadListingResults = [.success(first), .success(latest)]
        let model = StudioAppModel(service: service)
        await model.refreshDownloads()
        let selected = try #require(model.downloadListing.jobs.first)
        await model.refreshDownloads()
        model.controlDownload(selected, action: .removeHistory)

        #expect(model.presentedError?.contains("download changed") == true)
        #expect(!model.isDownloadDomainBusy)
        #expect(service.downloadControlCalls.isEmpty)
        #expect(model.downloadListing == latest)
    }

    @Test("Downloads settings distinguishes a failed first read from a confirmed empty catalog")
    func downloadSettingsFirstRead() async {
        let service = StudioServiceStub()
        service.downloadListingResults = [
            .failure(StudioServiceStub.StubError.unimplemented), .success(.init())
        ]
        let model = StudioAppModel(service: service)

        #expect(model.downloadSettingsListing == nil)
        await model.refreshDownloadsForSettings()
        #expect(model.downloadSettingsListing == nil)
        #expect(model.downloadFailure != nil)
        #expect(model.downloadSettingsRefreshAvailability.isEnabled)
        #expect(service.downloadListingResults.count == 1)

        await model.refreshDownloadsForSettings()
        #expect(model.downloadSettingsListing == DownloadListing())
        #expect(model.downloadFailure == nil)
        #expect(service.downloadListingResults.isEmpty)
    }

    @Test("Downloads settings preserves the last counts on a failed refresh and respects update holds")
    func downloadSettingsRetainedCounts() async {
        let latest = DownloadListing(revision: 9, jobs: [makeJob()])
        let service = StudioServiceStub()
        service.downloadListingResults = [
            .success(latest), .failure(StudioServiceStub.StubError.unimplemented), .success(.init(revision: 10))
        ]
        let model = StudioAppModel(service: service)
        await model.refreshDownloadsForSettings()
        await model.refreshDownloadsForSettings()
        #expect(model.downloadSettingsListing == latest)
        #expect(model.downloadFailure != nil)

        model.updateState = .checking
        #expect(!model.downloadSettingsRefreshAvailability.isEnabled)
        #expect(model.downloadSettingsRefreshAvailability.help.contains("software update"))
        #expect(service.downloadListingResults.count == 1)
        model.updateState = .ready
        await model.refreshDownloadsForSettings()
        #expect(model.downloadSettingsListing?.jobs.isEmpty == true)
        #expect(model.downloadFailure == nil)
    }

    @Test("An interrupted Settings read can recover from a fresh Downloads workspace listing")
    func downloadSettingsServiceInterruption() async {
        let service = StudioServiceStub()
        let latest = DownloadListing(revision: 9, jobs: [makeJob()])
        service.downloadListingResults = [
            .failure(CancellationError()), .success(latest), .failure(CancellationError()),
            .success(.init(revision: 10)), .failure(CancellationError())
        ]
        let model = StudioAppModel(service: service)

        await model.refreshDownloadsForSettings()
        #expect(model.downloadSettingsListing == nil)
        #expect(model.downloadFailure != nil)
        await model.refreshDownloads()
        #expect(model.downloadSettingsListing == latest)
        #expect(model.downloadFailure == nil)

        await model.refreshDownloadsForSettings()
        #expect(model.downloadSettingsListing == latest)
        #expect(model.downloadFailure != nil)
        await model.refreshDownloads()
        #expect(model.downloadSettingsListing?.revision == 10)
        #expect(model.downloadFailure == nil)

        // Routine workspace cancellation remains silent.
        await model.refreshDownloads()
        #expect(model.downloadFailure == nil)
        #expect(service.downloadListingResults.isEmpty)
    }

    @Test("a catalog rollback is reported in place and clears on a current refresh")
    func downloadReadRecovery() async {
        let latest = DownloadListing(revision: 9, jobs: [makeJob()])
        let service = StudioServiceStub()
        service.downloadListingResults = [.success(latest), .success(.init()), .success(latest)]
        let model = StudioAppModel(service: service)
        await model.refreshDownloads()
        await model.refreshDownloads()
        #expect(model.downloadListing == latest)
        #expect(model.downloadFailure?.contains("older") == true)
        #expect(!model.isRefreshingDownloads)
        #expect(model.presentedError == nil)
        await model.refreshDownloads()
        #expect(model.downloadListing == latest)
        #expect(model.downloadFailure == nil)
    }

    @Test("download controls explain the real maintenance blocker", arguments: TemporaryBlocker.allCases)
    func preciseTemporaryBlocker(_ blocker: TemporaryBlocker) throws {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        let model = StudioAppModel(service: service)
        switch blocker {
        case .imagePreparation:
            try #require(model.operations.begin(.imagePreparation(UUID()), label: "Preparing image") != nil)
        case .helperMaintenance: model.helperOperationState = .removing
        case .softwareUpdate: model.updateState = .updateFound("118")
        }

        #expect(!model.downloadManagementControlAvailability.isEnabled)
        #expect(model.downloadManagementControlAvailability.help.contains(blocker.expectedReason))
    }

    private func makeJob(imageID: UUID? = nil) -> DownloadJob {
        let id = UUID()
        let now = Date(timeIntervalSince1970: 100)
        return DownloadJob(
            id: id,
            providerID: "org.example.provider",
            providerVersion: SemanticVersion("1.0.0")!,
            providerManifestSHA256: String(repeating: "a", count: 64),
            artifactID: "recovery",
            artifactDisplayName: "Recovery installer",
            filename: "recovery.iso",
            destinationMode: imageID == nil ? .downloadOnly : .managedLibrary,
            automaticallyImport: imageID != nil,
            state: .completed,
            verificationState: .verified,
            expectedByteCount: 1,
            receivedByteCount: 1,
            expectedSHA256: String(repeating: "b", count: 64),
            actualSHA256: String(repeating: "b", count: 64),
            stagingRelativePath: "jobs/\(id.uuidString).part",
            completedRelativePath: imageID == nil ? "completed/\(id.uuidString)/recovery.iso" : nil,
            imageID: imageID,
            createdAt: now, updatedAt: now, completedAt: now
        )
    }

    private func makeImage() -> StudioBootImage {
        StudioBootImage(
            id: UUID(), name: "Recovery installer", release: "Unknown release",
            family: .custom, architecture: "unknown", sizeBytes: 1,
            readiness: .actionRequired, secureBoot: false,
            checksum: String(repeating: "b", count: 64), importedAt: Date()
        )
    }
}
