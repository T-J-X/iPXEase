import Foundation
@testable import PXEServiceKit

/// Standards-shaped ISO9660/El Torito bytes for parser tests. All referenced
/// metadata extents deliberately live beyond the extractor's 128 KiB header
/// window so tests exercise validated random reads rather than header aliases.
enum ISO9660FixtureBuilder {
    static let sectorSize = ISOEvidenceBundleExtractor.sectorSize
    static let pvdSector = 16
    static let bootRecordSector = 17
    static let terminatorSector = 18
    static let typeLPathTableSector: UInt32 = 80
    static let typeMPathTableSector: UInt32 = 84
    static let bootCatalogueSector: UInt32 = 90
    static let rootDirectorySector: UInt32 = 100
    static let efiDirectorySector: UInt32 = 110
    static let bootDirectorySector: UInt32 = 120
    static let windowsBootDirectorySector: UInt32 = 125
    static let casperDirectorySector: UInt32 = 130
    static let sourcesDirectorySector: UInt32 = 135
    static let treeInfoSector: UInt32 = 140
    static let grubConfigSector: UInt32 = 141
    static let kernelSector: UInt32 = 150
    static let initrdSector: UInt32 = 151
    static let efiImageSector: UInt32 = 160
    static let biosImageSector: UInt32 = 161
    static let bootWIMSector: UInt32 = 162
    static let bcdSector: UInt32 = 163
    static let bootSDISector: UInt32 = 164
    static let bootManagerSector: UInt32 = 165

    struct Fixture {
        var image: Data
        let pathTableByteCount: Int
        let directorySectors: [UInt32]
        let treeInfoByteCount: Int
        let grubConfigByteCount: Int

        var expectedReadByteCount: Int {
            ISOEvidenceBundleExtractor.maximumHeaderBytes
                + pathTableByteCount
                + sectorSize
                + directorySectors.count * sectorSize
                + treeInfoByteCount
                + min(
                    grubConfigByteCount,
                    ISOEvidenceBundleExtractor.maximumInterestingFilePrefix
                )
        }
    }

    static func makeStandardsShapedISO(volumeSectorCount: UInt32 = 256) -> Fixture {
        precondition(volumeSectorCount > bootManagerSector)

        let treeInfo = Data("""
        [treeinfo]
        family = Ubuntu
        variant = Server
        version = 24.04.4
        """.utf8)
        var grubConfig = Data("""
        set timeout=5
        menuentry 'Ubuntu' { linux /CASPER/VMLINUZ initrd=/CASPER/INITRD.IMG }
        """.utf8)
        grubConfig.append(Data(repeating: 0x41, count: 5_000))

        let typeLPathTable = makePathTable(littleEndian: true)
        let typeMPathTable = makePathTable(littleEndian: false)
        precondition(typeLPathTable.count == typeMPathTable.count)

        var image = Data(count: Int(volumeSectorCount) * sectorSize)
        var pvd = volumeDescriptor(type: 1)
        replace(
            &pvd,
            range: 8..<40,
            with: Data(repeating: 0x20, count: 32)
        )
        replace(
            &pvd,
            range: 40..<72,
            with: paddedASCII("PXE STANDARDS FIXTURE", count: 32)
        )
        replace(&pvd, range: 80..<88, with: bothEndianUInt32(volumeSectorCount))
        replace(&pvd, range: 120..<124, with: bothEndianUInt16(1))
        replace(&pvd, range: 124..<128, with: bothEndianUInt16(1))
        replace(&pvd, range: 128..<132, with: bothEndianUInt16(UInt16(sectorSize)))
        replace(
            &pvd,
            range: 132..<140,
            with: bothEndianUInt32(UInt32(typeLPathTable.count))
        )
        replace(
            &pvd,
            range: 140..<144,
            with: littleEndianUInt32(typeLPathTableSector)
        )
        replace(
            &pvd,
            range: 148..<152,
            with: bigEndianUInt32(typeMPathTableSector)
        )
        let pvdRoot = directoryRecord(
            identifier: Data([0]),
            extent: rootDirectorySector,
            dataLength: UInt32(sectorSize),
            isDirectory: true
        )
        precondition(pvdRoot.count == 34)
        replace(&pvd, range: 156..<190, with: pvdRoot)
        writeSector(pvd, sector: UInt32(pvdSector), to: &image)

        var bootRecord = volumeDescriptor(type: 0)
        replace(
            &bootRecord,
            range: 7..<39,
            with: paddedASCII("EL TORITO SPECIFICATION", count: 32, padding: 0)
        )
        replace(
            &bootRecord,
            range: 71..<75,
            with: littleEndianUInt32(bootCatalogueSector)
        )
        writeSector(bootRecord, sector: UInt32(bootRecordSector), to: &image)
        writeSector(volumeDescriptor(type: 255), sector: UInt32(terminatorSector), to: &image)

        write(typeLPathTable, at: typeLPathTableSector, to: &image)
        write(typeMPathTable, at: typeMPathTableSector, to: &image)
        writeSector(bootCatalogue(), sector: bootCatalogueSector, to: &image)

        let rootDirectory = directorySector([
            directoryRecord(
                identifier: Data([0]),
                extent: rootDirectorySector,
                dataLength: UInt32(sectorSize),
                isDirectory: true
            ),
            directoryRecord(
                identifier: Data([1]),
                extent: rootDirectorySector,
                dataLength: UInt32(sectorSize),
                isDirectory: true
            ),
            directoryRecord(
                identifier: Data("EFI".utf8),
                extent: efiDirectorySector,
                dataLength: UInt32(sectorSize),
                isDirectory: true
            ),
            directoryRecord(
                identifier: Data("CASPER".utf8),
                extent: casperDirectorySector,
                dataLength: UInt32(sectorSize),
                isDirectory: true
            ),
            directoryRecord(
                identifier: Data("BOOT".utf8),
                extent: windowsBootDirectorySector,
                dataLength: UInt32(sectorSize),
                isDirectory: true
            ),
            directoryRecord(
                identifier: Data("SOURCES".utf8),
                extent: sourcesDirectorySector,
                dataLength: UInt32(sectorSize),
                isDirectory: true
            ),
            directoryRecord(
                identifier: Data("BOOTMGR;1".utf8),
                extent: bootManagerSector,
                dataLength: 1,
                isDirectory: false
            ),
            directoryRecord(
                identifier: Data(".TREEINFO;1".utf8),
                extent: treeInfoSector,
                dataLength: UInt32(treeInfo.count),
                isDirectory: false
            ),
            directoryRecord(
                identifier: Data("GRUB.CFG;1".utf8),
                extent: grubConfigSector,
                dataLength: UInt32(grubConfig.count),
                isDirectory: false
            ),
        ])
        writeSector(rootDirectory, sector: rootDirectorySector, to: &image)

        let efiDirectory = directorySector([
            directoryRecord(
                identifier: Data([0]),
                extent: efiDirectorySector,
                dataLength: UInt32(sectorSize),
                isDirectory: true
            ),
            directoryRecord(
                identifier: Data([1]),
                extent: rootDirectorySector,
                dataLength: UInt32(sectorSize),
                isDirectory: true
            ),
            directoryRecord(
                identifier: Data("BOOT".utf8),
                extent: bootDirectorySector,
                dataLength: UInt32(sectorSize),
                isDirectory: true
            ),
        ])
        writeSector(efiDirectory, sector: efiDirectorySector, to: &image)

        let bootDirectory = directorySector([
            directoryRecord(
                identifier: Data([0]),
                extent: bootDirectorySector,
                dataLength: UInt32(sectorSize),
                isDirectory: true
            ),
            directoryRecord(
                identifier: Data([1]),
                extent: efiDirectorySector,
                dataLength: UInt32(sectorSize),
                isDirectory: true
            ),
            directoryRecord(
                identifier: Data("BOOTX64.EFI;1".utf8),
                extent: efiImageSector,
                dataLength: 2,
                isDirectory: false
            ),
        ])
        writeSector(bootDirectory, sector: bootDirectorySector, to: &image)

        let windowsBootDirectory = directorySector([
            directoryRecord(
                identifier: Data([0]),
                extent: windowsBootDirectorySector,
                dataLength: UInt32(sectorSize),
                isDirectory: true
            ),
            directoryRecord(
                identifier: Data([1]),
                extent: rootDirectorySector,
                dataLength: UInt32(sectorSize),
                isDirectory: true
            ),
            directoryRecord(
                identifier: Data("BCD;1".utf8),
                extent: bcdSector,
                dataLength: 1,
                isDirectory: false
            ),
            directoryRecord(
                identifier: Data("BOOT.SDI;1".utf8),
                extent: bootSDISector,
                dataLength: 1,
                isDirectory: false
            ),
        ])
        writeSector(
            windowsBootDirectory,
            sector: windowsBootDirectorySector,
            to: &image
        )

        let casperDirectory = directorySector([
            directoryRecord(
                identifier: Data([0]),
                extent: casperDirectorySector,
                dataLength: UInt32(sectorSize),
                isDirectory: true
            ),
            directoryRecord(
                identifier: Data([1]),
                extent: rootDirectorySector,
                dataLength: UInt32(sectorSize),
                isDirectory: true
            ),
            directoryRecord(
                identifier: Data("VMLINUZ;1".utf8),
                extent: kernelSector,
                dataLength: 1,
                isDirectory: false
            ),
            directoryRecord(
                identifier: Data("INITRD.IMG;1".utf8),
                extent: initrdSector,
                dataLength: 1,
                isDirectory: false
            ),
        ])
        writeSector(casperDirectory, sector: casperDirectorySector, to: &image)

        let sourcesDirectory = directorySector([
            directoryRecord(
                identifier: Data([0]),
                extent: sourcesDirectorySector,
                dataLength: UInt32(sectorSize),
                isDirectory: true
            ),
            directoryRecord(
                identifier: Data([1]),
                extent: rootDirectorySector,
                dataLength: UInt32(sectorSize),
                isDirectory: true
            ),
            directoryRecord(
                identifier: Data("BOOT.WIM;1".utf8),
                extent: bootWIMSector,
                dataLength: 1,
                isDirectory: false
            ),
        ])
        writeSector(sourcesDirectory, sector: sourcesDirectorySector, to: &image)

        write(treeInfo, at: treeInfoSector, to: &image)
        write(grubConfig, at: grubConfigSector, to: &image)
        write(Data([0x7F]), at: kernelSector, to: &image)
        write(Data([0x1F]), at: initrdSector, to: &image)
        write(Data([0x4D, 0x5A]), at: efiImageSector, to: &image)
        write(Data([0xEB, 0x00]), at: biosImageSector, to: &image)
        write(Data([0x57]), at: bootWIMSector, to: &image)
        write(Data([0x42]), at: bcdSector, to: &image)
        write(Data([0x53]), at: bootSDISector, to: &image)
        write(Data([0x4D]), at: bootManagerSector, to: &image)

        return Fixture(
            image: image,
            pathTableByteCount: typeLPathTable.count,
            directorySectors: [
                rootDirectorySector,
                efiDirectorySector,
                casperDirectorySector,
                bootDirectorySector,
                windowsBootDirectorySector,
                sourcesDirectorySector,
            ],
            treeInfoByteCount: treeInfo.count,
            grubConfigByteCount: grubConfig.count
        )
    }

    static func makeDeepPathTable(depth: Int) -> Data {
        precondition(depth > 0)
        var result = pathTableRecord(
            identifier: Data([0]),
            extent: rootDirectorySector,
            parentNumber: 1,
            littleEndian: true
        )
        for level in 1...depth {
            result.append(pathTableRecord(
                identifier: Data(String(format: "D%02d", level).utf8),
                extent: rootDirectorySector + UInt32(level),
                parentNumber: UInt16(level),
                littleEndian: true
            ))
        }
        return result
    }

    static func makeWidePathTable(directoryCount: Int) -> Data {
        precondition(directoryCount > 1)
        var result = pathTableRecord(
            identifier: Data([0]),
            extent: rootDirectorySector,
            parentNumber: 1,
            littleEndian: true
        )
        for index in 1..<directoryCount {
            result.append(pathTableRecord(
                identifier: Data(String(format: "D%03d", index).utf8),
                extent: 200 + UInt32(index),
                parentNumber: 1,
                littleEndian: true
            ))
        }
        return result
    }

    static func replaceTypeLPathTable(_ table: Data, in image: inout Data) {
        let tableOffset = absoluteOffset(sector: typeLPathTableSector)
        let clearByteCount = max(sectorSize * 2, table.count)
        image.replaceSubrange(
            tableOffset..<(tableOffset + clearByteCount),
            with: Data(count: clearByteCount)
        )
        image.replaceSubrange(tableOffset..<(tableOffset + table.count), with: table)
        replaceBothEndianUInt32(
            UInt32(table.count),
            at: absoluteOffset(sector: UInt32(pvdSector), byte: 132),
            in: &image
        )
    }

    static func replaceBothEndianUInt32(_ value: UInt32, at offset: Int, in data: inout Data) {
        data.replaceSubrange(offset..<(offset + 8), with: bothEndianUInt32(value))
    }

    static func replaceBothEndianUInt16(_ value: UInt16, at offset: Int, in data: inout Data) {
        data.replaceSubrange(offset..<(offset + 4), with: bothEndianUInt16(value))
    }

    static func replaceLittleEndianUInt32(_ value: UInt32, at offset: Int, in data: inout Data) {
        data.replaceSubrange(offset..<(offset + 4), with: littleEndianUInt32(value))
    }

    static func replaceIdentifier(
        _ identifier: String,
        with replacement: String,
        inSector sector: UInt32,
        image: inout Data
    ) {
        let identifierBytes = Data(identifier.utf8)
        let replacementBytes = Data(replacement.utf8)
        precondition(identifierBytes.count == replacementBytes.count)
        let sectorOffset = absoluteOffset(sector: sector)
        let searchRange = sectorOffset..<(sectorOffset + sectorSize)
        guard let identifierRange = image.range(
            of: identifierBytes,
            options: [],
            in: searchRange
        ) else {
            preconditionFailure("identifier not present in fixture sector")
        }
        image.replaceSubrange(identifierRange, with: replacementBytes)
    }

    static func replaceVolumeLabel(_ label: String, in image: inout Data) {
        let labelBytes = Data(label.utf8)
        precondition(labelBytes.count <= 32)
        var field = labelBytes
        field.append(Data(repeating: 0x20, count: 32 - labelBytes.count))
        let offset = absoluteOffset(sector: UInt32(pvdSector), byte: 40)
        image.replaceSubrange(offset..<(offset + 32), with: field)
    }

    static func absoluteOffset(sector: UInt32, byte: Int = 0) -> Int {
        Int(sector) * sectorSize + byte
    }

    private static func makePathTable(littleEndian: Bool) -> Data {
        var result = Data()
        result.append(pathTableRecord(
            identifier: Data([0]),
            extent: rootDirectorySector,
            parentNumber: 1,
            littleEndian: littleEndian
        ))
        result.append(pathTableRecord(
            identifier: Data("EFI".utf8),
            extent: efiDirectorySector,
            parentNumber: 1,
            littleEndian: littleEndian
        ))
        result.append(pathTableRecord(
            identifier: Data("CASPER".utf8),
            extent: casperDirectorySector,
            parentNumber: 1,
            littleEndian: littleEndian
        ))
        result.append(pathTableRecord(
            identifier: Data("BOOT".utf8),
            extent: windowsBootDirectorySector,
            parentNumber: 1,
            littleEndian: littleEndian
        ))
        result.append(pathTableRecord(
            identifier: Data("SOURCES".utf8),
            extent: sourcesDirectorySector,
            parentNumber: 1,
            littleEndian: littleEndian
        ))
        result.append(pathTableRecord(
            identifier: Data("BOOT".utf8),
            extent: bootDirectorySector,
            parentNumber: 2,
            littleEndian: littleEndian
        ))
        return result
    }

    private static func pathTableRecord(
        identifier: Data,
        extent: UInt32,
        parentNumber: UInt16,
        littleEndian: Bool
    ) -> Data {
        precondition(identifier.isEmpty == false && identifier.count <= 255)
        var result = Data([UInt8(identifier.count), 0])
        result.append(littleEndian ? littleEndianUInt32(extent) : bigEndianUInt32(extent))
        result.append(
            littleEndian
                ? littleEndianUInt16(parentNumber)
                : bigEndianUInt16(parentNumber)
        )
        result.append(identifier)
        if identifier.count % 2 == 1 { result.append(0) }
        return result
    }

    private static func directoryRecord(
        identifier: Data,
        extent: UInt32,
        dataLength: UInt32,
        isDirectory: Bool
    ) -> Data {
        precondition(identifier.isEmpty == false && identifier.count <= 222)
        let paddingByteCount = identifier.count % 2 == 0 ? 1 : 0
        let recordLength = 33 + identifier.count + paddingByteCount
        var result = Data([UInt8(recordLength), 0])
        result.append(bothEndianUInt32(extent))
        result.append(bothEndianUInt32(dataLength))
        result.append(contentsOf: [126, 8, 31, 22, 0, 0, 0])
        result.append(isDirectory ? 0x02 : 0x00)
        result.append(0)
        result.append(0)
        result.append(bothEndianUInt16(1))
        result.append(UInt8(identifier.count))
        result.append(identifier)
        if paddingByteCount == 1 { result.append(0) }
        precondition(result.count == recordLength)
        return result
    }

    private static func directorySector(_ records: [Data]) -> Data {
        var result = Data()
        for record in records { result.append(record) }
        precondition(result.count <= sectorSize)
        result.append(Data(count: sectorSize - result.count))
        return result
    }

    private static func bootCatalogue() -> Data {
        var result = Data(count: sectorSize)
        result[0] = 0x01
        result[1] = 0x00
        result[30] = 0x55
        result[31] = 0xAA

        result[32] = 0x88
        result[33] = 0x00
        replace(&result, range: 38..<40, with: littleEndianUInt16(4))
        replace(&result, range: 40..<44, with: littleEndianUInt32(biosImageSector))

        result[64] = 0x91
        result[65] = 0xEF
        replace(&result, range: 66..<68, with: littleEndianUInt16(1))
        result[96] = 0x88
        result[97] = 0x00
        replace(&result, range: 102..<104, with: littleEndianUInt16(4))
        replace(&result, range: 104..<108, with: littleEndianUInt32(efiImageSector))

        var checksum: UInt16 = 0
        for offset in stride(from: 0, to: 32, by: 2) {
            checksum = checksum &+ UInt16(result[offset])
                &+ (UInt16(result[offset + 1]) << 8)
        }
        let correction = UInt16(0) &- checksum
        replace(&result, range: 28..<30, with: littleEndianUInt16(correction))
        return result
    }

    private static func volumeDescriptor(type: UInt8) -> Data {
        var result = Data(count: sectorSize)
        result[0] = type
        replace(&result, range: 1..<6, with: Data("CD001".utf8))
        result[6] = 1
        return result
    }

    private static func paddedASCII(
        _ value: String,
        count: Int,
        padding: UInt8 = 0x20
    ) -> Data {
        let bytes = Data(value.utf8)
        precondition(bytes.count <= count)
        var result = bytes
        result.append(Data(repeating: padding, count: count - bytes.count))
        return result
    }

    private static func writeSector(_ sectorData: Data, sector: UInt32, to image: inout Data) {
        precondition(sectorData.count == sectorSize)
        write(sectorData, at: sector, to: &image)
    }

    private static func write(_ data: Data, at sector: UInt32, to image: inout Data) {
        let offset = absoluteOffset(sector: sector)
        precondition(offset + data.count <= image.count)
        image.replaceSubrange(offset..<(offset + data.count), with: data)
    }

    private static func replace(_ data: inout Data, range: Range<Int>, with replacement: Data) {
        precondition(range.count == replacement.count)
        data.replaceSubrange(range, with: replacement)
    }

    private static func bothEndianUInt16(_ value: UInt16) -> Data {
        littleEndianUInt16(value) + bigEndianUInt16(value)
    }

    private static func bothEndianUInt32(_ value: UInt32) -> Data {
        littleEndianUInt32(value) + bigEndianUInt32(value)
    }

    private static func littleEndianUInt16(_ value: UInt16) -> Data {
        Data([UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF)])
    }

    private static func bigEndianUInt16(_ value: UInt16) -> Data {
        Data([UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)])
    }

    private static func littleEndianUInt32(_ value: UInt32) -> Data {
        Data([
            UInt8(value & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 24) & 0xFF),
        ])
    }

    private static func bigEndianUInt32(_ value: UInt32) -> Data {
        Data([
            UInt8((value >> 24) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8(value & 0xFF),
        ])
    }
}
