import Foundation
import Testing
@testable import PXEServiceKit
import PXECore

@Suite("ISO evidence-bundle extractor", .serialized)
struct ISOEvidenceBundleExtractorTests {
    private static let sector = ISOEvidenceBundleExtractor.sectorSize

    private static func pad(_ data: Data, to length: Int) -> Data {
        var result = data
        while result.count < length { result.append(0) }
        return result
    }

    private static func littleEndianUInt16(_ value: UInt16) -> Data {
        Data([UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF)])
    }

    private static func littleEndianUInt32(_ value: UInt32) -> Data {
        Data([
            UInt8(value & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 24) & 0xFF),
        ])
    }

    private static func directoryRecord(
        identifier: String,
        extent: UInt32,
        dataLength: Int64,
        isDirectory: Bool
    ) -> Data {
        var record = Data()
        let nameBytes = Data(identifier.utf8)
        let length = 33 + nameBytes.count
        record.append(UInt8(length))
        record.append(0) // extended attribute length
        record.append(littleEndianUInt32(extent))
        record.append(littleEndianUInt32(extent))
        record.append(littleEndianUInt32(UInt32(dataLength)))
        record.append(littleEndianUInt32(UInt32(dataLength)))
        record.append(contentsOf: repeatElement(0, count: 7)) // recording date
        record.append(isDirectory ? 0x02 : 0x00)
        record.append(0) // file unit size
        record.append(0) // interleave gap
        record.append(littleEndianUInt16(1)) // volume sequence number (LE)
        record.append(littleEndianUInt16(1)) // volume sequence number (BE)
        record.append(UInt8(nameBytes.count))
        record.append(nameBytes)
        if length % 2 == 1 { record.append(0) }
        return record
    }

    private static func makeISO() -> Data {
        var image = Data(count: sector * 32)

        // PVD at sector 16.
        var pvd = Data(count: sector)
        pvd[0] = 1
        pvd.replaceSubrange(1..<6, with: Data("CD001".utf8))
        pvd[6] = 1
        let label = Data("UBUNTU 24.04.4 DESKTOP".utf8)
        pvd.replaceSubrange(40..<(40 + label.count), with: label)
        pvd.replaceSubrange(40 + label.count..<72, with: Data(repeating: 0x20, count: 72 - 40 - label.count))
        // Logical block size 2048 (LE at 128, BE at 130).
        pvd.replaceSubrange(128..<130, with: littleEndianUInt16(2_048))
        pvd.replaceSubrange(130..<132, with: Data([0x08, 0x00]))
        // Path table: size 10 (root record: len+extAttr+extent+parent+name+pad),
        // location 18 (LE at 158, BE at 160).
        pvd.replaceSubrange(156..<158, with: littleEndianUInt16(10))
        pvd.replaceSubrange(158..<162, with: littleEndianUInt32(18))
        pvd.replaceSubrange(162..<166, with: Data([18, 0, 0, 0]))
        image.replaceSubrange(sector * 16..<sector * 17, with: pvd)

        // El Torito boot record at sector 17; catalogue at sector 20.
        var bootRecord = Data(count: sector)
        bootRecord[0] = 0
        bootRecord.replaceSubrange(1..<6, with: Data("CD001".utf8))
        bootRecord.replaceSubrange(7..<39, with: Data("EL TORITO SPECIFICATION".utf8))
        bootRecord.replaceSubrange(71..<74, with: littleEndianUInt32(20).prefix(3))
        image.replaceSubrange(sector * 17..<sector * 18, with: bootRecord)

        // Path table at sector 18: root only (name length 1, extent 21, parent 1).
        var pathTable = Data()
        pathTable.append(1)
        pathTable.append(0)
        pathTable.append(littleEndianUInt32(21))
        pathTable.append(littleEndianUInt16(1))
        pathTable.append(0) // root name
        pathTable.append(0) // pad
        pathTable.append(0) // pad
        image.replaceSubrange(sector * 18..<sector * 19, with: pad(pathTable, to: sector))

        // Boot catalogue at sector 20: validation + BIOS initial + EFI final.
        var catalogue = Data(count: sector)
        catalogue[0] = 0x01
        catalogue[1] = 0x00
        catalogue.replaceSubrange(4..<28, with: Data("PXEASE EL TORITO TEST".utf8))
        var checksum: UInt16 = 0
        for offset in stride(from: 0, to: 32, by: 2) {
            checksum = checksum &+ UInt16(catalogue[offset]) &+ UInt16(catalogue[offset + 1]) << 8
        }
        // The validation entry checksum (LE uint16 at 28) must make the sum zero.
        let correction = UInt16(truncatingIfNeeded: 0 &- checksum)
        catalogue[28] = UInt8(correction & 0xFF)
        catalogue[29] = UInt8((correction >> 8) & 0xFF)
        catalogue.replaceSubrange(32..<64, with: [
            0x90, 0x00, 1, 0, 4, 0, 0, 0, // initial entry: BIOS x86, 1 entry, 4 sectors
            0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0,
        ])
        catalogue.replaceSubrange(64..<96, with: [
            0x91, 0xEF, 1, 0, 4, 0, 0, 0, // final entry: EFI, 1 entry
            0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0,
        ])
        image.replaceSubrange(sector * 20..<sector * 21, with: catalogue)

        // Root directory at sector 21.
        var rootDirectory = Data()
        rootDirectory.append(directoryRecord(identifier: "\u{0}", extent: 21, dataLength: Int64(sector), isDirectory: true))
        rootDirectory.append(directoryRecord(identifier: "\u{1}", extent: 21, dataLength: Int64(sector), isDirectory: true))
        rootDirectory.append(directoryRecord(identifier: "EFI", extent: 24, dataLength: Int64(sector), isDirectory: true))
        rootDirectory.append(directoryRecord(identifier: ".treeinfo", extent: 25, dataLength: 96, isDirectory: false))
        rootDirectory.append(directoryRecord(identifier: "grub.cfg", extent: 26, dataLength: 64, isDirectory: false))
        image.replaceSubrange(sector * 21..<sector * 22, with: pad(rootDirectory, to: sector))

        // EFI directory at sector 24.
        var efiDirectory = Data()
        efiDirectory.append(directoryRecord(identifier: "\u{0}", extent: 24, dataLength: Int64(sector), isDirectory: true))
        efiDirectory.append(directoryRecord(identifier: "\u{1}", extent: 24, dataLength: Int64(sector), isDirectory: true))
        efiDirectory.append(directoryRecord(identifier: "BOOT", extent: 27, dataLength: Int64(sector), isDirectory: true))
        image.replaceSubrange(sector * 24..<sector * 25, with: pad(efiDirectory, to: sector))

        // BOOT directory at sector 27.
        var bootDirectory = Data()
        bootDirectory.append(directoryRecord(identifier: "\u{0}", extent: 27, dataLength: Int64(sector), isDirectory: true))
        bootDirectory.append(directoryRecord(identifier: "\u{1}", extent: 27, dataLength: Int64(sector), isDirectory: true))
        bootDirectory.append(directoryRecord(identifier: "BOOTX64.EFI", extent: 28, dataLength: 128, isDirectory: false))
        image.replaceSubrange(sector * 27..<sector * 28, with: pad(bootDirectory, to: sector))

        // File contents.
        let treeinfo = Data("[treeinfo]\nfamily = Ubuntu\nvariant = Server\nversion = 24.04.4\n".utf8)
        image.replaceSubrange(sector * 25..<sector * 25 + treeinfo.count, with: treeinfo)
        let grub = Data("set timeout=5\nmenuentry 'Ubuntu' { linux /casper/vmlinuz }\n".utf8)
        image.replaceSubrange(sector * 26..<sector * 26 + grub.count, with: grub)
        let efi = Data([0x4D, 0x5A]) // MZ
        image.replaceSubrange(sector * 28..<sector * 28 + efi.count, with: efi)
        return image
    }

    @Test("the extractor produces the full evidence bundle from the ISO header")
    func extractsFullEvidenceBundle() async throws {
        let image = Self.makeISO()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("evidence-bundle-\(UUID().uuidString).iso")
        try image.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        let bundle = try ISOEvidenceBundleExtractor.extract(
            from: handle,
            filename: "ubuntu-24.04.4-desktop-amd64.iso",
            byteCount: Int64(image.count)
        )
        print("PROBE-BUNDLE label=\(bundle.volumeLabel) eltorito=\(bundle.elTorito.bios)/\(bundle.elTorito.uefi) efi=\(bundle.efiFiles) interesting=\(bundle.interestingFiles.keys) strings=\(bundle.observedStrings.prefix(8))")
        #expect(bundle.filename == "ubuntu-24.04.4-desktop-amd64.iso")
        #expect(bundle.volumeLabel == "UBUNTU 24.04.4 DESKTOP")
        #expect(bundle.iso9660)
        #expect(bundle.elTorito.bios)
        #expect(bundle.elTorito.uefi)
        #expect(bundle.efiFiles.contains("EFI/BOOT/BOOTX64.EFI"))
        #expect(bundle.interestingFiles[".treeinfo"]?.contains("family = Ubuntu") == true)
        #expect(bundle.interestingFiles["grub.cfg"]?.contains("menuentry") == true)
        #expect(bundle.observedStrings.contains("Ubuntu"))
        #expect(bundle.observedStrings.contains("treeinfo"))
    }

    @Test("the extractor rejects a non-ISO header")
    func rejectsNonISO() async throws {
        var image = Data(count: ISOEvidenceBundleExtractor.sectorSize * 17)
        image[0] = 0xAA
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("evidence-bundle-notiso-\(UUID().uuidString).iso")
        try image.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        await #expect(throws: ISOEvidenceBundleExtractor.ExtractionError.notISO9660) {
            _ = try ISOEvidenceBundleExtractor.extract(
                from: handle,
                filename: "not-an-iso.bin",
                byteCount: Int64(image.count)
            )
        }
    }

    @Test("an image without an El Torito catalogue reports no firmware evidence")
    func reportsNoElToritoWithoutCatalogue() async throws {
        var image = Self.makeISO()
        // Blank the boot record descriptor so the catalogue is unreachable.
        let sector = ISOEvidenceBundleExtractorTests.sector
        image.replaceSubrange(sector * 17..<sector * 18, with: Data(count: sector))
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("evidence-bundle-noeltorito-\(UUID().uuidString).iso")
        try image.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let bundle = try ISOEvidenceBundleExtractor.extract(
            from: handle,
            filename: "plain.iso",
            byteCount: Int64(image.count)
        )
        #expect(!bundle.elTorito.bios)
        #expect(!bundle.elTorito.uefi)
    }
}
