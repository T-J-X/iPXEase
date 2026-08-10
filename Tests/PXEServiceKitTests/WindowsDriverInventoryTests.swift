import Foundation
import Testing
@testable import PXEServiceKit

@Suite("Windows driver inventory")
struct WindowsDriverInventoryTests {
    @Test("bounded INF inventory extracts provider, architecture, and hardware IDs")
    func inventoriesExtractedDrivers() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxease-driver-(UUID().uuidString)", isDirectory: true)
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

    @Test("RST executables are recognized but never executed or treated as injected")
    func recognizesSelfExtractingExecutableWithoutExecution() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Intel-RST.exe")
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

    @Test("symlinked driver sources fail closed")
    func rejectsSymlinkSource() throws {
        let target = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxease-driver-target-(UUID().uuidString)")
        let link = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxease-driver-link-(UUID().uuidString)")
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
}
