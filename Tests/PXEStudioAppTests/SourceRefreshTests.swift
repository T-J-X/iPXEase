import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Library source refresh", .serialized)
@MainActor
struct SourceRefreshTests {
    @Test("passive helper-enabled failures retain the last listing without interrupting the user")
    func passiveEnabledHelperFailureIsNonmodal() async {
        let source = makeSource()
        let service = StudioServiceStub()
        service.librarySourceListingResults = [
            .success(StudioLibrarySourceListing(sources: [source], discoveredImages: [])),
            .failure(StudioServiceError.helperUnavailable),
        ]
        let model = StudioAppModel(service: service)
        model.helperStatus = .enabled

        await model.refreshLibrarySources()
        await model.refreshLibrarySources()

        #expect(model.librarySources.map(\.id) == [source.id])
        #expect(model.librarySourcesAreStale)
        #expect(model.librarySourceFailure?.phase == .listing)
        #expect(model.librarySourceFailure?.isRetryable == true)
        #expect(model.presentedError == nil)
    }

    @Test("passive helper-disabled failures retain actionable approval recovery")
    func passiveDisabledHelperFailureExplainsRecovery() async {
        let service = StudioServiceStub()
        service.librarySourceListingResults = [.failure(StudioServiceError.helperUnavailable)]
        let model = StudioAppModel(service: service)
        model.helperStatus = .notRegistered

        await model.refreshLibrarySources()

        #expect(model.librarySourcesAreStale)
        #expect(model.librarySourceFailure?.recoverySuggestion.contains("approve") == true)
        #expect(model.presentedError == nil)
    }

    @Test("an explicit source refresh presents its failure")
    func explicitRefreshPresentsFailure() async {
        let service = StudioServiceStub()
        service.librarySourceListingResults = [.failure(StudioServiceError.helperUnavailable)]
        let model = StudioAppModel(service: service)
        model.helperStatus = .enabled

        await model.refreshLibrarySources(presentsError: true)

        #expect(model.librarySourcesAreStale)
        #expect(model.librarySourceFailure?.phase == .listing)
        #expect(model.presentedError?.contains("load library sources") == true)
    }

    @Test(
        "source scan failures retain source identity and specific recovery",
        arguments: [
            (LibrarySourceAvailability.staleBookmark, "Repair"),
            (LibrarySourceAvailability.permissionDenied, "read access"),
            (LibrarySourceAvailability.volumeMissing, "Reconnect"),
        ]
    )
    func scanFailureRecovery(availability: LibrarySourceAvailability, expectedRecovery: String) {
        let sourceID = UUID()
        let model = StudioAppModel(service: StudioServiceStub())
        model.recordLibrarySourceScanFailure(
            LibrarySourceScanResult(
                sourceID: sourceID,
                startedAt: .now,
                outcome: .failed,
                availability: availability,
                bookmarkWasStale: availability == .staleBookmark,
                errorCode: availability.rawValue,
                errorMessage: "Source scan failed"
            )
        )

        #expect(model.librarySourceFailure?.sourceID == sourceID)
        #expect(model.librarySourceFailure?.phase == .scanning)
        #expect(model.librarySourceFailure?.recoverySuggestion.contains(expectedRecovery) == true)
        #expect(model.librarySourcesAreStale)
        #expect(model.presentedError?.contains("Source scan failed") == true)
    }

    @Test("replacing a disabled source preserves its enabled state")
    func replacementPreservesEnabledState() async throws {
        var prior = makeSource()
        prior.isEnabled = false
        let service = StudioServiceStub()
        service.librarySourceUpsertResults = [
            .success(.init(sources: [prior], discoveredImages: [])),
        ]
        let model = authorizedModel(service: service)
        model.librarySources = [prior]
        let folder = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        model.upsertLibrarySource(from: folder, replacing: prior.id)
        await waitUntil { service.upsertedLibrarySources.count == 1 && !model.isScanningLibrarySource }

        #expect(service.upsertedLibrarySources.first?.id == prior.id)
        #expect(service.upsertedLibrarySources.first?.isEnabled == false)
        #expect(service.committedLibrarySourceScans.isEmpty)
    }

    @Test("adding an enabled source saves then scans it before completing")
    func addSourceScansSequentially() async throws {
        let service = StudioServiceStub()
        service.librarySourceUpsertResults = [
            .success(.init(sources: [], discoveredImages: [])),
        ]
        service.librarySourceScanCommitResults = [
            .success(.init(sources: [], discoveredImages: [])),
        ]
        let model = authorizedModel(service: service)
        let folder = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        model.upsertLibrarySource(from: folder)
        await waitUntil {
            service.upsertedLibrarySources.count == 1
                && service.committedLibrarySourceScans.count == 1
                && !model.isScanningLibrarySource
        }

        #expect(service.upsertedLibrarySources.first?.isEnabled == true)
        #expect(service.committedLibrarySourceScans.first?.sourceID == service.upsertedLibrarySources.first?.id)
    }

    private func makeSource() -> StudioLibrarySource {
        let bookmark = Data("bookmark".utf8)
        return StudioLibrarySource(
            name: "Install Media",
            isEnabled: true,
            bookmarkData: bookmark,
            bookmarkSHA256: LibrarySource.digest(bookmark),
            folderDisplayHint: "Install Media"
        )
    }

    private func authorizedModel(service: StudioServiceStub) -> StudioAppModel {
        var snapshot = StudioSnapshot.empty
        snapshot.connectionState = .available
        snapshot.generatedAt = Date()
        service.initialSnapshot = snapshot
        let model = StudioAppModel(service: service)
        model.helperStatus = .enabled
        model.hasManagementOwner = true
        return model
    }

    private func makeTemporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-source-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        return folder
    }

    private func waitUntil(
        timeout: Duration = .seconds(3),
        condition: @escaping @MainActor () -> Bool
    ) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while !condition() {
            guard clock.now < deadline else {
                Issue.record("Timed out waiting for library-source operation")
                return
            }
            await Task.yield()
        }
    }
}
