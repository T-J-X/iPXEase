import Foundation
import PXECore
@testable import PXEStudioApp

@MainActor
final class StudioServiceStub: StudioServiceFacade {
    enum StubError: Error {
        case unimplemented
    }

    var modeDescription = "Test service"
    var initialSnapshot = StudioSnapshot.empty
    var requiresEnabledHelper = true
    var supportsProfileEditing = false
    var librarySourceListingResults: [Result<StudioLibrarySourceListing, any Error>] = []

    func start(configuration _: StudioServerConfiguration) async throws -> StudioSnapshot { initialSnapshot }
    func stop() async throws -> StudioSnapshot { initialSnapshot }
    func refreshSnapshot() async throws -> StudioSnapshot { initialSnapshot }
    func importImage(from _: URL) async throws -> StudioSnapshot { throw StubError.unimplemented }
    func removeImage(id _: UUID) async throws -> StudioSnapshot { throw StubError.unimplemented }
    func claimManagementOwner(proof _: Data) async throws {}

    func listLibrarySources() async throws -> StudioLibrarySourceListing {
        guard !librarySourceListingResults.isEmpty else {
            return StudioLibrarySourceListing(sources: [], discoveredImages: [])
        }
        return try librarySourceListingResults.removeFirst().get()
    }

    func preflightImageRemoval(imageID _: UUID) async throws -> StudioImageRemovalPreflight {
        throw StubError.unimplemented
    }

    func executeImageRemoval(_: StudioImageRemovalPreflight) async throws -> StudioSnapshot {
        throw StubError.unimplemented
    }

    func upsertLibrarySource(_: StudioLibrarySource) async throws -> StudioLibrarySourceListing {
        throw StubError.unimplemented
    }

    func removeLibrarySource(_: UUID) async throws -> StudioLibrarySourceListing {
        throw StubError.unimplemented
    }

    func commitLibrarySourceScan(_: LibrarySourceScanResult) async throws -> StudioLibrarySourceListing {
        throw StubError.unimplemented
    }

    func runDiagnostics(configuration _: StudioServerConfiguration) async throws -> StudioSnapshot { initialSnapshot }
    func heartbeat() async throws -> StudioSnapshot { initialSnapshot }
    func prepareForApplicationTermination() {}
}
