import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@MainActor
@Suite("Catalog operation refresh")
struct CatalogOperationsRefreshTests {
    @Test("local profile actions wait for a current replacement of the cached catalog")
    func cachedProfilesWaitForRefresh() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = StudioCatalogPresentationCache(fileURL: root.appendingPathComponent("catalog.plist"))
        let image = StudioBootImage(
            id: UUID(), name: "Fixture", release: "24H2", family: .windows, architecture: "x86_64",
            sizeBytes: 1024, readiness: .ready, secureBoot: false,
            checksum: String(repeating: "a", count: 64), importedAt: Date()
        )
        let source = WindowsDriverSourceRecord(
            sourceKind: .extractedDirectory, sourceName: "Fixture", displayHint: "Fixture folder",
            sourceSHA256: String(repeating: "a", count: 64), sourceByteCount: 1_024,
            disposition: .inventoryReady, infRecordCount: 1, architectureCount: 1,
            hardwareIDCount: 1, revision: 1
        )
        var draft = StudioBootProfile(
            id: UUID(), name: "Private draft", subtitle: "Windows", imageID: image.id,
            isEnabled: false, isDefault: false, timeoutSeconds: 8, firmware: "UEFI x86-64"
        )
        draft.installMode = .automated
        draft.customization = .init(driverSourceID: source.id)
        draft.unattendedPayload = .windowsUnattend(.init(
            imageName: "Fixture", productKey: "fixture-product", localAccountUsername: "fixture-user",
            localAccountPassword: "fixture-value", autoLogon: false
        ))
        let now = Date()
        await cache.save(images: [image], profiles: [draft], at: now.addingTimeInterval(-60))
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.supportsProfileEditing = true
        service.windowsDriverSourceResults = [.success([source])]
        let model = StudioAppModel(
            service: service, uiTestAllowsOnboardingInLocalAdHocLane: true,
            interfaceDiscovery: { [] }, currentDate: { now },
            launchArguments: [], catalogPresentationCache: cache
        )
        let workflow = model.makeWindowsServicingWorkflow()
        #expect(model.snapshot.connectionState == .stale)
        #expect(model.isPresentingCachedCatalog)
        #expect(!model.canManageImages && !model.canManageImageLocations)
        #expect(model.canManageLibraryTaxonomy)
        #expect(!model.managedWindowsRecheckAvailability(for: image.id).isEnabled)
        model.prepareImageRemoval(for: image.id)
        #expect(model.presentedError == model.cachedCatalogHelp)
        model.presentedError = nil
        service.refreshSnapshotResults = [.failure(CocoaError(.fileReadCorruptFile))]
        model.reconcileServiceState()
        #expect(model.isRefreshingCachedCatalog)
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while model.isRefreshingCachedCatalog {
            guard ContinuousClock.now < deadline else {
                Issue.record("Catalog retry did not finish")
                return
            }
            await Task.yield()
        }
        #expect(model.isPresentingCachedCatalog)
        #expect(model.cachedCatalogHelp.contains("try again"))
        #expect(model.snapshot.profiles.first?.unattendedPayload == nil)
        #expect(!model.canEditProfiles && !model.canReorderProfiles)
        #expect(workflow.profileAttachmentChoices.isEmpty)
        var saved: Bool?
        model.saveProfile(.init(id: draft.id, name: draft.name, imageID: image.id)) { saved = $0 }
        #expect(saved == false)
        #expect(service.upsertProfileCalls.isEmpty)
        await model.refreshWindowsDriverSources()
        #expect(model.windowsDriverSources == [source])
        #expect(model.canManageWindowsDriverSources)
        #expect(model.bootProfilePlan == nil)
        #expect(model.driverProfileLinks(for: source.id) == nil)
        await model.removeWindowsDriverSource(source)
        #expect(service.removedWindowsDriverSources.isEmpty)
        #expect(model.presentedError == StudioAppModel.driverProfileLinksPending)

        var replacement = model.snapshot
        replacement.revision = 1
        replacement.generatedAt = now
        replacement.connectionState = .unavailable
        #expect(model.applySnapshot(replacement))
        #expect(!model.canEditProfiles)
        replacement.connectionState = .available
        replacement.revision = 0
        #expect(!model.applySnapshot(replacement))
        #expect(!model.canEditProfiles)

        replacement.revision = 2
        replacement.generatedAt = now.addingTimeInterval(-45)
        #expect(model.applySnapshot(replacement))
        #expect(!model.canEditProfiles)
        #expect(workflow.profileAttachmentChoices.isEmpty)

        #expect(model.bootProfilePlan == nil)
        #expect(model.driverProfileLinks(for: source.id) == nil)
        replacement.revision = 3
        replacement.generatedAt = now
        replacement.profiles = [draft]
        #expect(model.applySnapshot(replacement))
        #expect(model.canEditProfiles && model.canReorderProfiles)
        #expect(!model.isPresentingCachedCatalog)
        #expect(model.canManageImages && model.canManageImageLocations)
        #expect(model.snapshot.profiles == [draft])
        #expect(workflow.profileAttachmentChoices == [draft])
        // Once settings are available, show real links and the actual missing adapter.
        #expect(model.driverProfileLinks(for: source.id)?.first?.id == draft.id)
        let actualIssue = try #require(StudioProfileEditorPolicy.automationUnavailableReason(for: draft))
        #expect(model.bootProfilePlan?.configurationUnavailableReason(for: draft.id) == actualIssue)
    }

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
