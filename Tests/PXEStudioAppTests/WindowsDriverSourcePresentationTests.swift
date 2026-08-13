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
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxease-driver-ui-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try """
        [Version]
        Provider = Example
        Class = Net
        [Manufacturer]
        Example = Example,NTamd64
        [Example.NTamd64]
        %Device% = Install, PCI\\VEN_1234&DEV_5678
        """.write(to: root.appendingPathComponent("example.inf"), atomically: true, encoding: .utf8)

        let service = StudioServiceStub()
        let model = StudioAppModel(service: service)
        model.helperStatus = .enabled
        model.hasManagementOwner = true
        model.snapshot.connectionState = .available
        model.snapshot.generatedAt = Date()
        model.snapshot.staleAfter = 60

        model.inspectAndAddWindowsDriverSource(from: root)
        try await waitUntil { !service.upsertedWindowsDriverSources.isEmpty }

        let record = try #require(service.upsertedWindowsDriverSources.first)
        #expect(record.sourceName == root.lastPathComponent)
        #expect(record.infRecordCount == 1)
        #expect(record.sourceSHA256.count == 64)
        #expect(model.windowsDriverSources.isEmpty)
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
