import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Library source refresh", .serialized)
@MainActor
struct SourceRefreshTests {
    @Test("helper-enabled failures are visible and retain the last listing")
    func enabledHelperFailureIsNotSwallowed() async {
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
        #expect(model.presentedError?.contains("load library sources") == true)
    }

    @Test("helper-disabled failures provide approval recovery")
    func disabledHelperFailureExplainsRecovery() async {
        let service = StudioServiceStub()
        service.librarySourceListingResults = [.failure(StudioServiceError.helperUnavailable)]
        let model = StudioAppModel(service: service)
        model.helperStatus = .notRegistered

        await model.refreshLibrarySources()

        #expect(model.librarySourcesAreStale)
        #expect(model.librarySourceFailure?.recoverySuggestion.contains("approve") == true)
        #expect(model.presentedError != nil)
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
}
