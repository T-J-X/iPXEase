import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@MainActor
@Suite("Catalog operation refresh")
struct CatalogOperationsRefreshTests {
    @Test("operation polling retrieves operation records without loading image taxonomy")
    func refreshDoesNotLoadTaxonomy() async {
        let operation = CatalogOperation(kind: .importImage, phase: .running)
        let service = StudioServiceStub()
        service.catalogOperationsResults = [.success([operation]), .success([operation])]
        let model = StudioAppModel(service: service)

        await model.refreshCatalogOperations()
        await model.refreshCatalogOperations()

        #expect(service.listCatalogOperationsCalls == 2)
        #expect(service.listLibraryTaxonomyCalls == 0)
        #expect(model.catalogOperations == [operation])
        #expect(model.catalogOperationsHaveUsableSnapshot)
        #expect(!model.catalogOperationsAreStale)
        #expect(model.catalogOperationsFailure == nil)
    }

    @Test("failed operation refresh retains history as stale without disturbing image taxonomy")
    func reloadFailureRetainsHistory() async {
        let operation = CatalogOperation(kind: .importImage, phase: .complete)
        let category = ImageCategory(name: "Installation media")
        let service = StudioServiceStub()
        service.libraryTaxonomyResults = [.success(StudioLibraryTaxonomy(
            categories: [category], tags: [], categoryMemberships: [], tagMemberships: []
        ))]
        service.catalogOperationsResults = [
            .success([operation]), .failure(StudioServiceError.helperUnavailable),
        ]
        let model = StudioAppModel(service: service)
        await model.refreshLibraryTaxonomy()
        await model.refreshCatalogOperations()
        await model.refreshCatalogOperations()

        #expect(model.catalogOperations == [operation])
        #expect(model.catalogOperationsAreStale)
        #expect(model.catalogOperationsHaveUsableSnapshot)
        #expect(model.catalogOperationsFailure != nil)
        #expect(model.libraryTaxonomy.categories == [category])
        #expect(model.libraryTaxonomyFailure == nil)
        #expect(service.listLibraryTaxonomyCalls == 1)
        #expect(model.presentedError == nil)
    }

    @Test("first-load failure remains unavailable and a later refresh recovers")
    func firstFailureAndRecovery() async {
        let operation = CatalogOperation(kind: .scanSource, phase: .running)
        let service = StudioServiceStub()
        service.catalogOperationsResults = [
            .failure(StudioServiceError.helperUnavailable), .success([operation]),
        ]
        let model = StudioAppModel(service: service)

        await model.refreshCatalogOperations()
        #expect(model.catalogOperations.isEmpty)
        #expect(!model.catalogOperationsHaveUsableSnapshot)
        #expect(model.catalogOperationsFailure != nil)

        await model.refreshCatalogOperations()
        #expect(model.catalogOperations == [operation])
        #expect(model.catalogOperationsFailure == nil)
        #expect(!model.catalogOperationsAreStale)
        #expect(service.listLibraryTaxonomyCalls == 0)
    }

    @Test("leaving a polling view cancels its refresh without turning saved history into an error")
    func cancellationRetainsHistory() async throws {
        let operation = CatalogOperation(kind: .importImage, phase: .complete)
        let service = StudioServiceStub()
        service.catalogOperationsResults = [.success([operation])]
        let model = StudioAppModel(service: service)
        await model.refreshCatalogOperations()
        service.catalogOperationsHandler = {
            try await Task.sleep(for: .seconds(30))
            return []
        }
        let refresh = Task { await model.refreshCatalogOperations() }
        for _ in 0..<100 where !model.isRefreshingCatalogOperations {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(model.isRefreshingCatalogOperations)
        refresh.cancel()
        await refresh.value
        #expect(!model.isRefreshingCatalogOperations)
        #expect(model.catalogOperations == [operation])
        #expect(model.catalogOperationsHaveUsableSnapshot)
        #expect(!model.catalogOperationsAreStale)
        #expect(model.catalogOperationsFailure == nil)
        service.catalogOperationsHandler = nil
        service.catalogOperationsResults = [.success([operation])]
        await model.refreshCatalogOperations()
        #expect(service.listCatalogOperationsCalls == 3)
    }

    @Test("cancelled download polling retains the prior result and its error state")
    func cancelledDownloadRefreshPreservesState() async {
        let service = StudioServiceStub()
        service.downloadListingResults = [.success(.init()), .failure(CancellationError())]
        let model = StudioAppModel(service: service)
        await model.refreshDownloads()
        await model.refreshDownloads()
        #expect(!model.isRefreshingDownloads)
        #expect(model.downloadFailure == nil)
        #expect(model.presentedError == nil)
    }

    @Test("overlapping operation refreshes share one in-flight request")
    func overlappingRefreshesAreSingleFlight() async throws {
        let service = StudioServiceStub()
        var mayComplete = false
        defer { mayComplete = true }
        service.catalogOperationsHandler = {
            while !mayComplete { try await Task.sleep(for: .milliseconds(5)) }
            return []
        }
        let model = StudioAppModel(service: service)
        let firstRefresh = Task { await model.refreshCatalogOperations() }
        for _ in 0..<100 where !model.isRefreshingCatalogOperations {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(model.isRefreshingCatalogOperations)

        await model.refreshCatalogOperations()
        #expect(service.listCatalogOperationsCalls == 1)
        #expect(service.listLibraryTaxonomyCalls == 0)

        mayComplete = true
        await firstRefresh.value
        #expect(!model.isRefreshingCatalogOperations)
    }
}
