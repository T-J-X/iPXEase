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
}
