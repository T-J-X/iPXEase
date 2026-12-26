import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Windows driver-source presentation", .serialized)
@MainActor
struct WindowsDriverSourcePresentationTests {
    @Test("refresh loads bounded review records without authorizing publication")
    func refreshLoadsReviewRecords() async {
        let timestamp = Date(timeIntervalSince1970: 1_900_000_000)
        let record = WindowsDriverSourceRecord(
            sourceKind: .extractedDirectory,
            sourceName: "Intel RST",
            displayHint: "~/Downloads/Intel-RST",
            sourceSHA256: String(repeating: "a", count: 64),
            sourceByteCount: 4_096,
            disposition: .inventoryReady,
            infRecordCount: 2,
            architectureCount: 1,
            hardwareIDCount: 2,
            inspectedAt: timestamp,
            createdAt: timestamp,
            updatedAt: timestamp
        )
        let service = StudioServiceStub()
        service.windowsDriverSourceResults = [.success([record])]
        let model = StudioAppModel(service: service)

        await model.refreshWindowsDriverSources()

        #expect(model.windowsDriverSources == [record])
        #expect(!model.isRefreshingWindowsDriverSources)
        #expect(model.windowsDriverSourceFailure == nil)
    }

    @Test("failed refresh exposes a bounded error without inventing records")
    func failedRefreshIsTruthful() async {
        let service = StudioServiceStub()
        service.windowsDriverSourceResults = [.failure(StudioServiceError.helperUnavailable)]
        let model = StudioAppModel(service: service)

        await model.refreshWindowsDriverSources()

        #expect(model.windowsDriverSources.isEmpty)
        #expect(model.windowsDriverSourceFailure?.contains("could not reach its privileged helper") == true)
        #expect(!model.isRefreshingWindowsDriverSources)
    }

    @Test("a failed refresh retains the last-known inventory as stale")
    func failedRefreshRetainsLastKnownInventory() async {
        let timestamp = Date(timeIntervalSince1970: 1_900_000_000)
        let record = WindowsDriverSourceRecord(
            sourceKind: .extractedDirectory,
            sourceName: "VMD",
            displayHint: "~/Downloads/VMD",
            sourceSHA256: String(repeating: "b", count: 64),
            sourceByteCount: 8_192,
            disposition: .inventoryReady,
            infRecordCount: 1,
            architectureCount: 1,
            hardwareIDCount: 1,
            inspectedAt: timestamp,
            createdAt: timestamp,
            updatedAt: timestamp
        )
        let service = StudioServiceStub()
        service.windowsDriverSourceResults = [.success([record]), .failure(StudioServiceError.helperUnavailable)]
        let model = StudioAppModel(service: service)

        await model.refreshWindowsDriverSources()
        await model.refreshWindowsDriverSources()

        #expect(model.windowsDriverSources == [record])
        #expect(model.windowsDriverSourcesAreStale)
        #expect(model.windowsDriverSourceFailure != nil)
    }

    @Test("driver source ingestion persists bounded review metadata only")
    func ingestsSelectedSourceWithoutPublishing() async throws {
        let root = try makeDriverFolder()
        defer { try? FileManager.default.removeItem(at: root) }

        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.windowsDriverSourceListingHandler = { service.upsertedWindowsDriverSources }
        let model = StudioAppModel(service: service)

        model.inspectAndAddWindowsDriverSource(from: root)
        #expect(model.isAddingWindowsDriverSource)
        #expect(!model.canManageWindowsDriverSources)
        try await waitUntil { !model.isAddingWindowsDriverSource }

        let record = try #require(service.upsertedWindowsDriverSources.first)
        #expect(record.sourceName == root.lastPathComponent)
        #expect(record.infRecordCount == 1)
        #expect(record.sourceSHA256.count == 64)
        #expect(model.windowsDriverSources == [record])
        #expect(service.listWindowsDriverSourcesCalls == 1)
        #expect(model.canManageWindowsDriverSources)
        #expect(model.operations.history.first?.outcome == .succeeded)
    }

    @Test("driver ingestion rejects duplicate submission and owns its committed inventory refresh")
    func ingestionIsSingleFlight() async throws {
        let root = try makeDriverFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        var mayCompleteMutation = false
        service.windowsDriverSourceUpsertHandler = { _ in
            while !mayCompleteMutation {
                try await Task.sleep(for: .milliseconds(5))
            }
        }
        service.windowsDriverSourceListingHandler = { service.upsertedWindowsDriverSources }
        let model = StudioAppModel(service: service)

        model.inspectAndAddWindowsDriverSource(from: root)
        try await waitUntil { service.upsertedWindowsDriverSources.count == 1 }
        #expect(model.isPerformingCommand)

        model.inspectAndAddWindowsDriverSource(from: root)
        await model.refreshWindowsDriverSources()
        #expect(service.upsertedWindowsDriverSources.count == 1)
        #expect(service.listWindowsDriverSourcesCalls == 0)

        mayCompleteMutation = true
        try await waitUntil { !model.isAddingWindowsDriverSource }
        #expect(service.upsertedWindowsDriverSources.count == 1)
        #expect(service.listWindowsDriverSourcesCalls == 1)
        #expect(model.windowsDriverSources == service.upsertedWindowsDriverSources)
    }

    @Test("failed post-commit refresh retains the existing inventory and offers retry")
    func ingestionRefreshFailureRetainsInventory() async throws {
        let root = try makeDriverFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        let prior = WindowsDriverSourceRecord(
            sourceKind: .extractedDirectory,
            sourceName: "Existing driver source",
            displayHint: "Existing folder",
            sourceSHA256: String(repeating: "a", count: 64),
            sourceByteCount: 4_096,
            disposition: .inventoryReady,
            infRecordCount: 1,
            architectureCount: 1,
            hardwareIDCount: 1
        )
        service.windowsDriverSourceResults = [
            .success([prior]),
            .failure(StudioServiceError.helperUnavailable),
        ]
        let model = StudioAppModel(service: service)
        await model.refreshWindowsDriverSources()

        model.inspectAndAddWindowsDriverSource(from: root)
        try await waitUntil { !model.isAddingWindowsDriverSource }

        #expect(service.upsertedWindowsDriverSources.count == 1)
        #expect(model.windowsDriverSources == [prior])
        #expect(model.windowsDriverSourcesAreStale)
        #expect(model.windowsDriverSourceFailure != nil)
        #expect(model.presentedError != nil)
        #expect(model.canManageWindowsDriverSources)
        if case .failed = model.operations.history.first?.outcome {
            // Expected: committing metadata alone does not confirm its presentation.
        } else {
            Issue.record("The failed inventory confirmation was reported as a successful operation.")
        }
    }

    @Test("driver metadata is never committed after helper authority disappears during inspection")
    func ingestionRevalidatesHelperAuthority() async throws {
        let root = try makeDriverFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let service = StudioServiceStub()
        service.initialSnapshot.connectionState = .available
        service.initialSnapshot.generatedAt = Date()
        service.initialSnapshot.staleAfter = 60
        service.refreshSnapshotResults = [.failure(StudioServiceError.helperUnavailable)]
        let model = StudioAppModel(service: service)
        model.helperStatus = .enabled
        model.hasManagementOwner = true

        model.inspectAndAddWindowsDriverSource(from: root)
        try await waitUntil { !model.isAddingWindowsDriverSource }

        #expect(service.refreshSnapshotCalls == 1)
        #expect(service.upsertedWindowsDriverSources.isEmpty)
        #expect(model.presentedError != nil)
        #expect(!model.isPerformingCommand)
    }

    @Test("a driver picker that outlives its evidence lease refreshes authority before saving")
    func ingestionRefreshesExpiredPickerAuthority() async throws {
        let root = try makeDriverFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let observedAt = Date(timeIntervalSince1970: 40_000)
        let now = observedAt.addingTimeInterval(20)
        let service = StudioServiceStub()
        service.initialSnapshot.connectionState = .available
        service.initialSnapshot.generatedAt = observedAt
        service.initialSnapshot.staleAfter = 15
        var refreshed = service.initialSnapshot
        refreshed.generatedAt = now
        refreshed.revision = 1
        service.refreshSnapshotResults = [.success(refreshed)]
        service.windowsDriverSourceListingHandler = { service.upsertedWindowsDriverSources }
        let model = StudioAppModel(service: service, currentDate: { now })
        model.helperStatus = .enabled
        model.hasManagementOwner = true
        #expect(!model.canManageWindowsDriverSources)

        model.inspectAndAddWindowsDriverSource(from: root)
        try await waitUntil { !model.isAddingWindowsDriverSource }

        #expect(service.refreshSnapshotCalls == 1)
        #expect(service.upsertedWindowsDriverSources.count == 1)
        #expect(model.windowsDriverSources == service.upsertedWindowsDriverSources)
        #expect(model.presentedError == nil)
        #expect(model.canManageWindowsDriverSources)
    }

    private func makeDriverFolder() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxease-driver-ui-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try """
        [Version]
        Provider = Example
        Class = Net
        [Manufacturer]
        Example = Example,NTamd64
        [Example.NTamd64]
        %Device% = Install, PCI\\VEN_1234&DEV_5678
        """.write(to: root.appendingPathComponent("example.inf"), atomically: true, encoding: .utf8)

        return root
    }

    private func waitUntil(
        timeout: Duration = .seconds(2),
        condition: @escaping @MainActor () -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while !condition() {
            if clock.now >= deadline { throw TestTimeout() }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}

private struct TestTimeout: Error {}
