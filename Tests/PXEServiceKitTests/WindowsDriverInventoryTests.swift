import Foundation
import Testing
@testable import PXEServiceKit

@Suite("Windows driver inventory")
struct WindowsDriverInventoryTests {
    @Test("bounded INF inventory extracts provider, architecture, and hardware IDs")
    func inventoriesExtractedDrivers() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxease-driver-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let inf = root.appendingPathComponent("f6vmd.inf")
        try """
        [Version]
        Provider = Intel
        Class = SCSIAdapter
        DriverVer = 06/01/2026,20.0.0.1

        [Manufacturer]
        Intel = Intel,NTamd64

        [Intel.NTamd64]
        %Device% = Install, PCI\\VEN_8086&DEV_9A0B
        """.write(to: inf, atomically: true, encoding: .utf8)

        let inspection = try WindowsDriverInventory.inspect(url: root)
        #expect(inspection.sourceKind == .extractedDirectory)
        #expect(inspection.disposition == .inventoryReady)
        let record = try #require(inspection.records.first)
        #expect(record.provider == "Intel")
        #expect(record.className == "SCSIAdapter")
        #expect(record.driverVersion?.contains("20.0.0.1") == true)
        #expect(record.architectures.contains(.x86_64))
        #expect(record.hardwareIDs == ["PCI\\VEN_8086&DEV_9A0B"])
        #expect(inspection.sourceSHA256.count == 64)
    }

    @Test("INF catalog and payload closure is retained only when every file exists")
    func retainsCompletePayloadClosure() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxease-driver-closure-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("sys".utf8).write(to: root.appendingPathComponent("driver.sys"), options: .atomic)
        try Data("cat".utf8).write(to: root.appendingPathComponent("driver.cat"), options: .atomic)
        try """
        [Version]
        Provider = Example
        Class = Net
        CatalogFile = driver.cat
        [Manufacturer]
        Example = Example,NTamd64
        [Example.NTamd64]
        %Device% = Install, PCI\\VEN_1234&DEV_5678
        [Install]
        CopyFiles = Payload
        [Payload]
        driver.sys
        """.write(to: root.appendingPathComponent("driver.inf"), atomically: true, encoding: .utf8)

        let inspection = try WindowsDriverInventory.inspect(url: root)
        let record = try #require(inspection.records.first)
        #expect(record.payloadRelativePaths == ["driver.sys"])
        #expect(record.catalogRelativePath == "driver.cat")
    }

    @Test("CopyFiles verifies the source of a rename and direct files in either section order",
          arguments: [false, true])
    func verifiesCopySources(listFirst: Bool) throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ipxease-driver-copy-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let declarations = """
        [Version]
        Provider="Example; Labs" ; vendor
        [Manufacturer]
        Example=Models,NTamd64
        [Models.NTamd64]
        %Device%=Install,PCI\\VEN_1234&DEV_5678
        [Install]
        CopyFiles=Payload
        CopyFiles=@direct.dll ; installation files
        """
        let list = """
        [Payload]
        installed.sys,source.sys,,2
        companion.sys,,,2
        """
        let pieces = listFirst ? [list, declarations] : [declarations, list]
        try pieces.joined(separator: "\n").write(
            to: root.appendingPathComponent("driver.inf"), atomically: true, encoding: .utf8
        )
        let filenames = ["companion.sys", "direct.dll", "source.sys"]
        for name in filenames {
            try Data("fixture".utf8).write(to: root.appendingPathComponent(name))
        }
        let inspection = try WindowsDriverInventory.inspect(url: root)
        let record = try #require(inspection.records.first)
        #expect(record.provider == #""Example; Labs""#)
        #expect(record.payloadRelativePaths == filenames)
        try Data("destination".utf8).write(to: root.appendingPathComponent("installed.sys"))
        for name in filenames {
            let file = root.appendingPathComponent(name)
            try FileManager.default.removeItem(at: file)
            #expect(throws: WindowsDriverInventoryError.missingPayload(name)) {
                try WindowsDriverInventory.inspect(url: root)
            }
            try Data("fixture".utf8).write(to: file)
        }
    }

    @Test("Inventory preserves quoted copy names in a nested package")
    func quotedCopyNames() throws {
        let names = ["direct,variant.dll", "source,part.sys", "source;log.sys"]
        let inspection = try inspectCopies(#"""
        CopyFiles=@"direct,variant.dll"
        CopyFiles=Payload
        [Payload]
        "installed,stage.sys","source,part.sys",,2
        "installed=log.sys","source;log.sys",,2 ; trailing comment
        """#, names: names)
        #expect(inspection.records.first?.payloadRelativePaths == names.map { "bundle/\($0)" })
        #expect(throws: WindowsDriverInventoryError.missingPayload("bundle/source,part.sys")) {
            try inspectCopies("CopyFiles=List\n[List]\ninstalled.sys,\"source,part.sys\"", names: ["source"])
        }
    }

    @Test("An empty or unfinished copy reference is malformed",
          arguments: ["", " ; no value", ",List", "List,", "List,,List", "@", "\"\"", "@\"sample.sys"])
    func malformedCopyReference(_ declaration: String) throws {
        #expect(throws: WindowsDriverInventoryError.malformedINF) {
            try inspectCopies("CopyFiles=\(declaration)\n[List]\nsample.sys", names: ["sample.sys"])
        }
    }

    private func inspectCopies(_ declarations: String, names: [String]) throws -> WindowsDriverSourceInspection {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ipxease-copy-fields-\(UUID())", isDirectory: true)
        let folder = root.appendingPathComponent("bundle", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try """
        [Version]
        Provider=Example
        [Manufacturer]
        Example=Models,NTamd64
        [Models.NTamd64]
        %Device%=Install,PCI\\VEN_1234&DEV_5678
        [Install]
        \(declarations)
        """.write(to: folder.appendingPathComponent("sample.inf"), atomically: true, encoding: .utf8)
        for name in names {
            try Data("fixture".utf8).write(to: folder.appendingPathComponent(name))
        }
        return try WindowsDriverInventory.inspect(url: root)
    }

    @Test("RST executables are recognized but never executed or treated as injected")
    func recognizesSelfExtractingExecutableWithoutExecution() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Intel-RST-\(UUID().uuidString).exe")
        defer { try? FileManager.default.removeItem(at: url) }
        var data = Data(repeating: 0, count: 512)
        data[0] = 0x4D
        data[1] = 0x5A
        data[0x3C] = 0x80
        data[0x80] = 0x50
        data[0x81] = 0x45
        try data.write(to: url, options: .atomic)

        let inspection = try WindowsDriverInventory.inspect(url: url)
        #expect(inspection.sourceKind == .selfExtractingExecutable)
        #expect(inspection.disposition == .requiresExtraction)
        #expect(inspection.records.isEmpty)
        #expect(inspection.sourceSHA256.count == 64)
    }

    @Test("selection matches architecture and hardware IDs without authorizing injection")
    func plansReviewSelection() {
        let inspection = WindowsDriverSourceInspection(
            sourceKind: .extractedDirectory,
            sourceName: "Intel RST",
            sourceSHA256: String(repeating: "a", count: 64),
            sourceByteCount: 100,
            disposition: .inventoryReady,
            records: [
                .init(
                    relativePath: "iaStor.inf",
                    provider: "Intel",
                    className: "SCSIAdapter",
                    architectures: [.x86_64],
                    hardwareIDs: ["PCI\\VEN_8086&DEV_9A0B"]
                ),
                .init(
                    relativePath: "arm.inf",
                    provider: "Intel",
                    className: "SCSIAdapter",
                    architectures: [.arm64],
                    hardwareIDs: ["PCI\\VEN_8086&DEV_F1A8"]
                ),
            ]
        )

        let plan = WindowsDriverInventory.planSelection(
            from: inspection,
            targetArchitecture: .x86_64,
            hardwareIDs: ["pci\\ven_8086&dev_9a0b"]
        )
        #expect(plan.isReadyForReview)
        #expect(plan.blockReason == nil)
        #expect(plan.matchingRecords.map(\.relativePath) == ["iaStor.inf"])
        #expect(plan.unmatchedHardwareIDs.isEmpty)
    }

    @Test("an RST executable remains blocked until a safe extraction step exists")
    func blocksExecutableSelection() {
        let inspection = WindowsDriverSourceInspection(
            sourceKind: .selfExtractingExecutable,
            sourceName: "Intel-RST.exe",
            sourceSHA256: String(repeating: "b", count: 64),
            sourceByteCount: 100,
            disposition: .requiresExtraction
        )
        let plan = WindowsDriverInventory.planSelection(
            from: inspection,
            targetArchitecture: .x86_64,
            hardwareIDs: ["PCI\\VEN_8086&DEV_9A0B"]
        )
        #expect(!plan.isReadyForReview)
        #expect(plan.blockReason == .sourceRequiresExtraction)
        #expect(plan.matchingRecords.isEmpty)
    }

    @Test("partially covered hardware requests remain blocked")
    func blocksPartialHardwareCoverage() {
        let inspection = WindowsDriverSourceInspection(
            sourceKind: .extractedDirectory,
            sourceName: "Intel RST",
            sourceSHA256: String(repeating: "c", count: 64),
            sourceByteCount: 100,
            disposition: .inventoryReady,
            records: [
                .init(
                    relativePath: "iaStor.inf",
                    architectures: [.x86_64],
                    hardwareIDs: ["PCI\\VEN_8086&DEV_9A0B"]
                ),
            ]
        )
        let plan = WindowsDriverInventory.planSelection(
            from: inspection,
            targetArchitecture: .x86_64,
            hardwareIDs: [
                "PCI\\VEN_8086&DEV_9A0B",
                "PCI\\VEN_8086&DEV_FFFF",
            ]
        )
        #expect(!plan.isReadyForReview)
        #expect(plan.blockReason == .noMatchingHardwareID)
        #expect(plan.unmatchedHardwareIDs == ["PCI\\VEN_8086&DEV_FFFF"])
    }

    @Test("symlinked driver sources fail closed")
    func rejectsSymlinkSource() throws {
        let target = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxease-driver-target-\(UUID().uuidString)")
        let link = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxease-driver-link-\(UUID().uuidString)")
        try Data("not a driver".utf8).write(to: target, options: .atomic)
        defer {
            try? FileManager.default.removeItem(at: target)
            try? FileManager.default.removeItem(at: link)
        }
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        #expect(throws: WindowsDriverInventoryError.invalidSource) {
            try WindowsDriverInventory.inspect(url: link)
        }
    }

    @Test("malformed INF and missing payload closure fail closed")
    func rejectsMalformedAndIncompleteINF() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxease-driver-malformed-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let malformed = root.appendingPathComponent("malformed.inf")
        try "[Version]\nProvider=Example\n".write(to: malformed, atomically: true, encoding: .utf8)
        #expect(throws: WindowsDriverInventoryError.malformedINF) {
            try WindowsDriverInventory.inspect(url: root)
        }

        try? FileManager.default.removeItem(at: malformed)
        try """
        [Version]
        Provider = Example
        Class = Net
        DriverVer = 06/01/2026,1.0.0.0
        [Manufacturer]
        Example = Example,NTamd64
        [Example.NTamd64]
        %Device% = Install, PCI\\VEN_1234&DEV_5678
        [Install]
        CopyFiles = Payload
        [Payload]
        missing.sys
        """.write(to: malformed, atomically: true, encoding: .utf8)
        #expect(throws: WindowsDriverInventoryError.missingPayload("missing.sys")) {
            try WindowsDriverInventory.inspect(url: root)
        }
    }
}
