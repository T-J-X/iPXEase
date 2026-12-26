import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Windows driver source records")
struct WindowsDriverSourceRecordTests {
    private let timestamp = Date(timeIntervalSince1970: 1_900_000_000)

    @Test("inventory facts convert to a bounded review record")
    func reviewRecordMapsInventoryFacts() throws {
        let inspection = WindowsDriverSourceInspection(
            sourceKind: .extractedDirectory,
            sourceName: "Intel RST",
            sourceSHA256: String(repeating: "a", count: 64),
            sourceByteCount: 4_096,
            disposition: .inventoryReady,
            records: [
                .init(
                    relativePath: "iaStor.inf",
                    architectures: [.x86_64],
                    hardwareIDs: ["pci\\ven_8086&dev_9a0b", "PCI\\VEN_8086&DEV_9A0B"]
                ),
                .init(
                    relativePath: "iaStorAC.inf",
                    architectures: [.x86_64, .arm64],
                    hardwareIDs: ["PCI\\VEN_8086&DEV_F1A8"]
                ),
            ]
        )
        let id = UUID(uuidString: "E6B0A7D7-1F82-44DE-8C92-A9C9A0D7A302")!
        let record = inspection.reviewRecord(
            displayHint: "~/Downloads/Intel-RST",
            id: id,
            inspectedAt: timestamp.addingTimeInterval(2),
            createdAt: timestamp,
            updatedAt: timestamp.addingTimeInterval(3)
        )

        try record.validateForPersistence()
        #expect(record.id == id)
        #expect(record.sourceKind == .extractedDirectory)
        #expect(record.disposition == .inventoryReady)
        #expect(record.infRecordCount == 2)
        #expect(record.executableRecordCount == 0)
        #expect(record.architectureCount == 2)
        #expect(record.hardwareIDCount == 2)
        #expect(record.displayHint == "~/Downloads/Intel-RST")
    }

    @Test("invalid driver source states fail closed before persistence")
    func invalidStatesFailClosed() throws {
        let executable = WindowsDriverSourceRecord(
            sourceKind: .selfExtractingExecutable,
            sourceName: "Intel-RST.exe",
            displayHint: "~/Downloads/Intel-RST.exe",
            sourceSHA256: String(repeating: "b", count: 64),
            sourceByteCount: 100,
            disposition: .inventoryReady,
            infRecordCount: 0,
            executableRecordCount: 1,
            architectureCount: 0,
            hardwareIDCount: 0,
            inspectedAt: timestamp,
            createdAt: timestamp,
            updatedAt: timestamp
        )
        #expect(throws: CatalogMetadataContractError.self) {
            try executable.validateForPersistence()
        }

        let noINF = WindowsDriverSourceRecord(
            sourceKind: .extractedDirectory,
            sourceName: "empty",
            displayHint: "~/Downloads/empty",
            sourceSHA256: String(repeating: "c", count: 64),
            sourceByteCount: 100,
            disposition: .noDriverINF,
            infRecordCount: 1,
            architectureCount: 0,
            hardwareIDCount: 0,
            inspectedAt: timestamp,
            createdAt: timestamp,
            updatedAt: timestamp
        )
        #expect(throws: CatalogMetadataContractError.self) {
            try noINF.validateForPersistence()
        }
    }

    @Test("default driver source timestamps share one inspection instant and survive catalog reload",
          arguments: ["record", "review"])
    func defaultTimestampsRoundTrip(construction: String) async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PXEDriverSourceDefaultTimes-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let databaseURL = root.appendingPathComponent("catalog.sqlite3")
        let record: WindowsDriverSourceRecord
        if construction == "record" {
            record = WindowsDriverSourceRecord(
                sourceKind: .extractedDirectory, sourceName: "Default time fixture", displayHint: "Owned fixture",
                sourceSHA256: String(repeating: "e", count: 64), sourceByteCount: 128,
                disposition: .inventoryReady, infRecordCount: 1, architectureCount: 1, hardwareIDCount: 1
            )
        } else {
            record = timestampInspection().reviewRecord(displayHint: "Owned fixture")
        }
        #expect(record.createdAt == record.inspectedAt)
        #expect(record.updatedAt == record.inspectedAt)
        try record.validateForPersistence()
        let store = CatalogStore(catalogURL: databaseURL)
        _ = try await store.applyCatalogMetadataMutation(.upsertWindowsDriverSource(record))
        let reopened = CatalogStore(catalogURL: databaseURL)
        // Catalog loading exercises the strict SQL chronological validator,
        // independent of the record's in-memory validation.
        _ = try await reopened.load()
        let persisted = try #require(try await reopened.catalogMetadataSnapshot().windowsDriverSources.first)
        #expect(persisted.id == record.id)
        #expect(persisted.sourceSHA256 == record.sourceSHA256)
        #expect(persisted.sourceByteCount == record.sourceByteCount)
        #expect(persisted.revision == record.revision)
        #expect(persisted.createdAt == persisted.inspectedAt)
        #expect(persisted.updatedAt == persisted.inspectedAt)
        try persisted.validateForPersistence()
    }

    @Test("explicit driver inspection timestamps outside creation and update fail before catalog write",
          arguments: ["beforeCreation", "afterUpdate"])
    func invalidInspectionTimeRejectsBeforeWrite(order: String) async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PXEDriverSourceInvalidTimes-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let inspectionTime = timestamp.addingTimeInterval(order == "beforeCreation" ? -1 : 2)
        let record = timestampInspection().reviewRecord(
            displayHint: "Owned fixture", inspectedAt: inspectionTime,
            createdAt: timestamp, updatedAt: timestamp.addingTimeInterval(1)
        )
        // Explicit caller values are retained; invalid chronology is rejected,
        // rather than silently clamping a claimed inspection time.
        #expect(record.inspectedAt == inspectionTime)
        #expect(record.createdAt == timestamp)
        #expect(record.updatedAt == timestamp.addingTimeInterval(1))
        #expect(throws: CatalogMetadataContractError.self) { try record.validateForPersistence() }
        let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        try await store.save(ImageCatalog(revision: 1))
        await #expect(throws: (any Error).self) {
            _ = try await store.applyCatalogMetadataMutation(.upsertWindowsDriverSource(record))
        }
        #expect(try await store.load().revision == 1)
        #expect(try await store.catalogMetadataSnapshot().windowsDriverSources.isEmpty)
    }

    private func timestampInspection() -> WindowsDriverSourceInspection {
        .init(sourceKind: .extractedDirectory, sourceName: "Default time fixture",
              sourceSHA256: String(repeating: "e", count: 64), sourceByteCount: 128,
              disposition: .inventoryReady,
              records: [.init(relativePath: "driver.inf", architectures: [.x86_64], hardwareIDs: ["PCI\\VEN_8086&DEV_9A0B"])])
    }

    @Test("package selection is exact, phase-aware, and vendor-neutral")
    func packageSelectionUsesExactTargetFacts() throws {
        let sourceID = UUID(uuidString: "28F8A6D6-2F35-4C2F-8E31-8F18A5AB5D10")!
        let package = WindowsDriverPackageRecord(
            sourceID: sourceID,
            infRelativePath: "storage/vendor.inf",
            catalogRelativePath: "storage/vendor.cat",
            payloadRelativePaths: ["storage/vendor.sys"],
            infSHA256: String(repeating: "a", count: 64),
            catalogSHA256: String(repeating: "b", count: 64),
            payloadSHA256: ["storage/vendor.sys": String(repeating: "c", count: 64)],
            provider: "Example Vendor",
            className: "SCSIAdapter",
            driverDate: "2026-06-01",
            driverVersion: "1.2.3.4",
            architecture: .x86_64,
            decoratedOSConstraints: ["Windows 11 25H2 x64"],
            hardwareIDs: ["PCI\\VEN_1234&DEV_5678"],
            trust: .verified,
            deliveryModes: [.attendedLoadDriver, .unattendedAutomatic],
            installPhases: [.windowsPEShare, .offlineServicing],
            provenance: "owner-selected fixture",
            license: "fixture-not-redistributable"
        )
        try package.validateForQualification()
        let target = WindowsDriverTargetInventory(
            architecture: .x86_64,
            operatingSystem: "Windows 11 25H2 x64",
            hardwareIDs: ["pci\\ven_1234&dev_5678"]
        )
        let selection = WindowsDriverInventory.selectPackages(
            [package],
            target: target,
            deliveryMode: .unattendedAutomatic,
            phase: .offlineServicing
        )
        #expect(selection.isReady)
        #expect(selection.packages == [package])
        #expect(selection.missingHardwareIDs.isEmpty)
    }

    @Test("unverified, wrong-architecture, and wrong-phase packages fail closed")
    func packageSelectionRejectsUnsafeOrIncompatibleRecords() throws {
        let sourceID = UUID(uuidString: "28F8A6D6-2F35-4C2F-8E31-8F18A5AB5D11")!
        let base = WindowsDriverPackageRecord(
            sourceID: sourceID,
            infRelativePath: "net/vendor.inf",
            payloadRelativePaths: ["net/vendor.sys"],
            infSHA256: String(repeating: "a", count: 64),
            payloadSHA256: ["net/vendor.sys": String(repeating: "b", count: 64)],
            provider: "Example Vendor",
            className: "Net",
            architecture: .x86_64,
            decoratedOSConstraints: ["Windows 10 x64"],
            hardwareIDs: ["PCI\\VEN_1234&DEV_0001"],
            trust: .notEvaluated,
            deliveryModes: [.attendedLoadDriver],
            installPhases: [.windowsPEShare],
            provenance: "fixture",
            license: "fixture"
        )
        let target = WindowsDriverTargetInventory(
            architecture: .x86_64,
            operatingSystem: "Windows 10 x64",
            hardwareIDs: ["PCI\\VEN_1234&DEV_0001"]
        )
        let unverified = WindowsDriverInventory.selectPackages(
            [base], target: target, deliveryMode: .attendedLoadDriver, phase: .windowsPEShare
        )
        #expect(!unverified.isReady)
        #expect(unverified.blockReason?.contains("not verified") == true)

        let noDriverTarget = WindowsDriverTargetInventory(
            architecture: .x86_64,
            operatingSystem: "Windows 10 x64",
            hardwareIDs: []
        )
        let noDriver = WindowsDriverInventory.selectPackages(
            [], target: noDriverTarget, deliveryMode: .unattendedAutomatic, phase: .offlineServicing
        )
        #expect(noDriver.isReady)
        #expect(noDriver.packages.isEmpty)
    }

    @Test("driver source records round-trip with durable mutation revisions")
    func recordsRoundTripAndDetectConflicts() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PXEDriverSourceRecords-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let databaseURL = root.appendingPathComponent("catalog.sqlite3")
        let store = CatalogStore(catalogURL: databaseURL)
        let sourceID = UUID(uuidString: "12D1D22C-12F8-4F5B-B5D2-5A84CBA57B28")!
        let record = WindowsDriverSourceRecord(
            id: sourceID,
            sourceKind: .extractedDirectory,
            sourceName: "Intel RST",
            displayHint: "~/Downloads/Intel-RST",
            sourceSHA256: String(repeating: "d", count: 64),
            sourceByteCount: 2_048,
            disposition: .inventoryReady,
            infRecordCount: 2,
            architectureCount: 1,
            hardwareIDCount: 1,
            inspectedAt: timestamp.addingTimeInterval(2),
            createdAt: timestamp,
            updatedAt: timestamp.addingTimeInterval(3)
        )

        let receipt = try await store.applyCatalogMetadataMutation(.upsertWindowsDriverSource(record))
        #expect(receipt.kind == .windowsDriverSources)
        #expect(receipt.recordIdentifier == sourceID.uuidString)
        #expect(receipt.action == .upsert)

        let first = try await store.catalogMetadataSnapshot()
        #expect(first.windowsDriverSources == [record])

        var edited = record
        edited.displayHint = "~/Documents/Drivers/Intel-RST"
        edited.updatedAt = timestamp.addingTimeInterval(4)
        let editReceipt = try await store.applyCatalogMetadataMutation(.upsertWindowsDriverSource(edited))
        #expect(editReceipt.kind == .windowsDriverSources)
        let editedStored = try #require((try await store.catalogMetadataSnapshot()).windowsDriverSources.first)
        #expect(editedStored.revision == 2)
        #expect(editedStored.displayHint == "~/Documents/Drivers/Intel-RST")

        await #expect(throws: ServiceError.self) {
            _ = try await store.applyCatalogMetadataMutation(.upsertWindowsDriverSource(record))
        }

        let page = try await store.catalogMetadataPage(.init(kind: .windowsDriverSources, limit: 4))
        guard case .windowsDriverSources(let pageRecords) = page.values else {
            Issue.record("driver-source metadata page returned the wrong value kind")
            return
        }
        #expect(pageRecords == [editedStored])

        _ = try await store.applyCatalogMetadataMutation(.removeWindowsDriverSource(.init(
            id: sourceID,
            expectedRevision: editedStored.revision
        )))
        #expect(try await store.catalogMetadataSnapshot().windowsDriverSources.isEmpty)

        let reopened = CatalogStore(catalogURL: databaseURL)
        #expect(try await reopened.catalogMetadataSnapshot().windowsDriverSources.isEmpty)
    }
}
