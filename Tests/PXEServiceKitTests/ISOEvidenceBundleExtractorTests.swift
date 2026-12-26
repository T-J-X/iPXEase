import Foundation
import Testing
@testable import PXEServiceKit
import PXECore

@Suite("ISO evidence-bundle extractor")
struct ISOEvidenceBundleExtractorTests {
    private final class FixtureBundleAnchor: NSObject {}

    private static let sectorSize = ISOEvidenceBundleExtractor.sectorSize
    private static let pvdOffset = ISO9660FixtureBuilder.absoluteOffset(
        sector: UInt32(ISO9660FixtureBuilder.pvdSector)
    )

    private static func withISO<T>(
        _ image: Data,
        expandedByteCount: UInt64? = nil,
        declaredByteCount: Int64? = nil,
        body: (FileHandle, Int64) throws -> T
    ) throws -> T {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-iso-fixture-\(UUID().uuidString).iso")
        try image.write(to: url, options: .atomic)
        defer { try? FileManager.default.removeItem(at: url) }

        if let expandedByteCount {
            let writer = try FileHandle(forWritingTo: url)
            defer { try? writer.close() }
            try writer.truncate(atOffset: expandedByteCount)
        }

        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let defaultByteCount = expandedByteCount ?? UInt64(image.count)
        return try body(handle, declaredByteCount ?? Int64(defaultByteCount))
    }

    private static func extract(
        _ image: Data,
        expandedByteCount: UInt64? = nil,
        declaredByteCount: Int64? = nil,
        filename: String = "fixture.iso"
    ) throws -> ISOEvidenceBundle {
        try withISO(
            image,
            expandedByteCount: expandedByteCount,
            declaredByteCount: declaredByteCount
        ) { handle, byteCount in
            try ISOEvidenceBundleExtractor.extract(
                from: handle,
                filename: filename,
                byteCount: byteCount
            )
        }
    }

    private static func extractionError(
        _ image: Data,
        declaredByteCount: Int64? = nil
    ) throws -> ISOEvidenceBundleExtractor.ExtractionError? {
        do {
            _ = try extract(image, declaredByteCount: declaredByteCount)
            return nil
        } catch let error as ISOEvidenceBundleExtractor.ExtractionError {
            return error
        }
    }

    private static func extractWithEvents(
        _ image: Data,
        expandedByteCount: UInt64? = nil
    ) throws -> (ISOEvidenceBundle, [ISOEvidenceBundleExtractor.ReadEvent]) {
        var events: [ISOEvidenceBundleExtractor.ReadEvent] = []
        let bundle = try withISO(image, expandedByteCount: expandedByteCount) {
            handle,
            byteCount in
            try ISOEvidenceBundleExtractor.extract(
                from: handle,
                filename: "fixture.iso",
                byteCount: byteCount,
                readObserver: { events.append($0) }
            )
        }
        return (bundle, events)
    }

    private static func makeShortDirectoryBridge() -> Data {
        var fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        let rootOffset = ISO9660FixtureBuilder.absoluteOffset(
            sector: ISO9660FixtureBuilder.rootDirectorySector
        )
        var root = Data(fixture.image[rootOffset..<(rootOffset + 68)])
        for offset in [10, 44] {
            ISO9660FixtureBuilder.replaceBothEndianUInt32(112, at: offset, in: &root)
        }
        var readme = Data(count: 44)
        readme[0] = 44
        ISO9660FixtureBuilder.replaceBothEndianUInt32(
            ISO9660FixtureBuilder.bootManagerSector, at: 2, in: &readme
        )
        ISO9660FixtureBuilder.replaceBothEndianUInt32(135, at: 10, in: &readme)
        ISO9660FixtureBuilder.replaceBothEndianUInt16(1, at: 28, in: &readme)
        readme[32] = 10
        readme.replaceSubrange(33..<43, with: Data("README.TXT".utf8))
        root.append(readme)
        root.append(Data(count: Self.sectorSize - root.count))
        fixture.image.replaceSubrange(rootOffset..<(rootOffset + Self.sectorSize), with: root)
        ISO9660FixtureBuilder.replaceBothEndianUInt32(
            112, at: Self.pvdOffset + 166, in: &fixture.image
        )
        let tableOffset = ISO9660FixtureBuilder.absoluteOffset(
            sector: ISO9660FixtureBuilder.typeLPathTableSector
        )
        let rootTable = Data(fixture.image[tableOffset..<(tableOffset + 10)])
        ISO9660FixtureBuilder.replaceTypeLPathTable(rootTable, in: &fixture.image)
        // The valid ISO terminator precedes the UDF recognition sequence.
        for (sector, identifier) in [(19, "BEA01"), (20, "NSR02"), (21, "TEA01")] {
            let offset = sector * Self.sectorSize
            fixture.image[offset] = 0
            fixture.image.replaceSubrange((offset + 1)..<(offset + 6), with: Data(identifier.utf8))
            fixture.image[offset + 6] = 1
        }
        return fixture.image
    }

    @Test("Microsoft short-directory ISO/UDF bridge yields only its actual ISO view")
    func shortDirectoryBridgeDoesNotInventWindowsFacts() throws {
        let image = Self.makeShortDirectoryBridge()
        let (bundle, events) = try Self.extractWithEvents(image)
        #expect(bundle.iso9660)
        #expect(bundle.windowsMedia == .none)
        #expect(bundle.kernelCandidates.isEmpty && bundle.initrdCandidates.isEmpty)
        #expect(bundle.efiFiles.isEmpty && bundle.interestingFiles.isEmpty)
        let directoryRead = try #require(events.first { $0.purpose == .directory })
        #expect(directoryRead.offset == UInt64(ISO9660FixtureBuilder.rootDirectorySector) * UInt64(Self.sectorSize))
        #expect(directoryRead.requestedByteCount == 112 && directoryRead.actualByteCount == 112)
        #expect(events.reduce(0) { $0 + $1.actualByteCount } <= ISOEvidenceBundleExtractor.maximumTotalReadBytes)
        let windowsNamedBundle = try Self.extract(image, filename: "windows-11-x64.iso")
        let proposed = GemmaEvidenceVerdict(family: .windows, architecture: .x86_64, confidence: 1)
        #expect(LocalModelVerdictGrounding.validate(proposed, against: windowsNamedBundle)
            == .abstained(.missingFamilyEvidence))
    }

    @Test("short declared directory spans still reject incomplete records", arguments: [UInt32(67), UInt32(111)])
    func rejectsTruncatedShortDirectoryRecords(length: UInt32) throws {
        var image = Self.makeShortDirectoryBridge()
        ISO9660FixtureBuilder.replaceBothEndianUInt32(length, at: Self.pvdOffset + 166, in: &image)
        #expect(try Self.extractionError(image) == .malformedDirectoryRecord)
    }

    @Test("short-directory compatibility preserves zero and oversized extent rejection",
          arguments: [UInt32(0), UInt32.max])
    func rejectsInvalidShortDirectoryExtents(length: UInt32) throws {
        var image = Self.makeShortDirectoryBridge()
        ISO9660FixtureBuilder.replaceBothEndianUInt32(length, at: Self.pvdOffset + 166, in: &image)
        #expect(try Self.extractionError(image) == .malformedVolumeDescriptor)
    }

    @Test("unaligned directory lengths retain the 64 KiB byte ceiling")
    func rejectsOversizedUnalignedDirectory() throws {
        var image = Self.makeShortDirectoryBridge()
        ISO9660FixtureBuilder.replaceBothEndianUInt32(
            UInt32(ISOEvidenceBundleExtractor.maximumDirectoryBytes + 1),
            at: Self.pvdOffset + 166, in: &image
        )
        #expect(try Self.extractionError(image) == .resourceLimitExceeded)
    }

    @Test("a short physical directory cannot satisfy its exact declared span")
    func rejectsShortPhysicalDirectory() throws {
        let image = Self.makeShortDirectoryBridge()
        let rootOffset = ISO9660FixtureBuilder.absoluteOffset(
            sector: ISO9660FixtureBuilder.rootDirectorySector
        )
        let truncated = Data(image.prefix(rootOffset + 111))
        #expect(try Self.extractionError(truncated, declaredByteCount: Int64(image.count))
            == .malformedDirectoryRecord)
    }

    private static func makeWideDirectoryISO(
        directoryCount: Int = 273,
        directoryByteCount: Int = sectorSize
    ) -> Data {
        var fixture = ISO9660FixtureBuilder.makeStandardsShapedISO(volumeSectorCount: 1_024)
        let rootOffset = ISO9660FixtureBuilder.absoluteOffset(
            sector: ISO9660FixtureBuilder.rootDirectorySector
        )
        let tableOffset = ISO9660FixtureBuilder.absoluteOffset(
            sector: ISO9660FixtureBuilder.typeLPathTableSector
        )
        var table = Data(fixture.image[tableOffset..<(tableOffset + fixture.pathTableByteCount)])
        var records: [Data] = []
        var cursor = rootOffset
        while fixture.image[cursor] != 0 {
            let count = Int(fixture.image[cursor])
            records.append(Data(fixture.image[cursor..<(cursor + count)]))
            cursor += count
        }
        let additionalCount = directoryCount - fixture.directorySectors.count
        let blocks = directoryByteCount / Self.sectorSize
        precondition(additionalCount > 0 && blocks > 0)
        var additional: [(UInt32, Data)] = []
        for index in 1...additionalCount {
            let name = Data(String(format: "D%03d", index).utf8)
            let extent = UInt32(200 + index * blocks)
            var pathRecord = Data(count: 8 + name.count + name.count % 2)
            pathRecord[0] = UInt8(name.count)
            ISO9660FixtureBuilder.replaceLittleEndianUInt32(extent, at: 2, in: &pathRecord)
            pathRecord[6] = 1
            pathRecord.replaceSubrange(8..<(8 + name.count), with: name)
            table.append(pathRecord)
            records.append(Self.fixtureDirectoryRecord(name, extent: extent, length: UInt32(directoryByteCount)))
            additional.append((extent, name))
        }
        var root = Data()
        for record in records {
            let remaining = Self.sectorSize - root.count % Self.sectorSize
            if record.count > remaining { root.append(Data(count: remaining)) }
            root.append(record)
        }
        if root.count % Self.sectorSize != 0 {
            root.append(Data(count: Self.sectorSize - root.count % Self.sectorSize))
        }
        let rootLength = UInt32(root.count)
        for offset in [10, 44] {
            ISO9660FixtureBuilder.replaceBothEndianUInt32(rootLength, at: offset, in: &root)
        }
        fixture.image.replaceSubrange(rootOffset..<(rootOffset + root.count), with: root)
        ISO9660FixtureBuilder.replaceBothEndianUInt32(rootLength, at: Self.pvdOffset + 166, in: &fixture.image)
        for sector in [ISO9660FixtureBuilder.efiDirectorySector,
                       ISO9660FixtureBuilder.windowsBootDirectorySector,
                       ISO9660FixtureBuilder.casperDirectorySector,
                       ISO9660FixtureBuilder.sourcesDirectorySector] {
            ISO9660FixtureBuilder.replaceBothEndianUInt32(
                rootLength, at: ISO9660FixtureBuilder.absoluteOffset(sector: sector, byte: 44),
                in: &fixture.image
            )
        }
        for (extent, _) in additional {
            var directory = Self.fixtureDirectoryRecord(Data([0]), extent: extent, length: UInt32(directoryByteCount))
            directory.append(Self.fixtureDirectoryRecord(Data([1]),
                extent: ISO9660FixtureBuilder.rootDirectorySector, length: rootLength))
            directory.append(Data(count: directoryByteCount - directory.count))
            let offset = ISO9660FixtureBuilder.absoluteOffset(sector: extent)
            fixture.image.replaceSubrange(offset..<(offset + directory.count), with: directory)
        }
        ISO9660FixtureBuilder.replaceTypeLPathTable(table, in: &fixture.image)
        // Keep the mandatory Type-M table consistent in this complete fixture.
        var typeM = table
        cursor = 0
        while cursor < typeM.count {
            typeM.replaceSubrange((cursor + 2)..<(cursor + 6), with: table[(cursor + 2)..<(cursor + 6)].reversed())
            typeM.replaceSubrange((cursor + 6)..<(cursor + 8), with: table[(cursor + 6)..<(cursor + 8)].reversed())
            let count = Int(table[cursor])
            cursor += 8 + count + count % 2
        }
        let typeMOffset = ISO9660FixtureBuilder.absoluteOffset(sector: ISO9660FixtureBuilder.typeMPathTableSector)
        fixture.image.replaceSubrange(typeMOffset..<(typeMOffset + typeM.count), with: typeM)
        return fixture.image
    }

    private static func fixtureDirectoryRecord(_ identifier: Data, extent: UInt32, length: UInt32) -> Data {
        var record = Data(count: 33 + identifier.count + (identifier.count % 2 == 0 ? 1 : 0))
        record[0] = UInt8(record.count)
        ISO9660FixtureBuilder.replaceBothEndianUInt32(extent, at: 2, in: &record)
        ISO9660FixtureBuilder.replaceBothEndianUInt32(length, at: 10, in: &record)
        record[25] = 2
        ISO9660FixtureBuilder.replaceBothEndianUInt16(1, at: 28, in: &record)
        record[32] = UInt8(identifier.count)
        record.replaceSubrange(33..<(33 + identifier.count), with: identifier)
        return record
    }

    @Test("all 273 directories are inspected within the unchanged shared I/O budget")
    func completeWideEvidenceSharesReadBudget() throws {
        let image = Self.makeWideDirectoryISO()
        let (bundle, events) = try Self.extractWithEvents(image)
        #expect(events.filter { $0.purpose == .directory }.count == 273)
        #expect(events.filter { $0.purpose == .directory }.reduce(0) { $0 + $1.actualByteCount } > 512 * 1_024)
        #expect(events.reduce(0) { $0 + $1.actualByteCount } <= 854_016)
        #expect(bundle.windowsMedia.sourcesBootWIM && bundle.windowsMedia.bootBCD)
        #expect(bundle.windowsMedia.bootSDI && bundle.windowsMedia.bootManager)
        #expect(bundle.kernelCandidates == ["CASPER/VMLINUZ"])
        #expect(bundle.initrdCandidates == ["CASPER/INITRD.IMG"])
        #expect(bundle.interestingFiles[".TREEINFO"]?.contains("family = Ubuntu") == true)
    }

    @Test("a malformed final directory beyond the previous count limit still fails closed")
    func validatesLastWideDirectory() throws {
        var image = Self.makeWideDirectoryISO()
        let additionalCount = 273 - ISO9660FixtureBuilder.makeStandardsShapedISO().directorySectors.count
        let lastOffset = ISO9660FixtureBuilder.absoluteOffset(sector: UInt32(200 + additionalCount), byte: 6)
        image[lastOffset] ^= 1
        #expect(try Self.extractionError(image) == .malformedDirectoryRecord)
    }

    @Test("shared directory/prefix reads cannot exceed the original aggregate ceiling")
    func preservesAggregateReadCeiling() throws {
        let image = Self.makeWideDirectoryISO(directoryByteCount: 4_096)
        var events: [ISOEvidenceBundleExtractor.ReadEvent] = []
        let failure = try Self.withISO(image) { handle, count -> ISOEvidenceBundleExtractor.ExtractionError? in
            do {
                _ = try ISOEvidenceBundleExtractor.extract(from: handle, filename: "fixture.iso", byteCount: count,
                    readObserver: { events.append($0) })
                return nil
            } catch let error as ISOEvidenceBundleExtractor.ExtractionError { return error }
        }
        #expect(failure == .resourceLimitExceeded)
        #expect(events.reduce(0) { $0 + $1.actualByteCount } <= 854_016)
        #expect(events.filter { $0.purpose == .directory }.reduce(0) { $0 + $1.actualByteCount } > 512 * 1_024)
    }

    @Test("cached directory spans consume scan work even when they need no physical read")
    func cachedDirectoryWorkIsBounded() throws {
        var budget = ISOEvidenceBundleExtractor.DirectoryScanBudget()
        let cachedDirectory = Data(count: 65_536)
        for _ in 0..<13 { try budget.consume(cachedDirectory.count) }
        try budget.consume(2_048)
        #expect(budget.remainingByteCount == 0)
        #expect(throws: ISOEvidenceBundleExtractor.ExtractionError.resourceLimitExceeded) {
            try budget.consume(68)
        }
        #expect(budget.remainingByteCount == 0)
    }

    @Test("standards-shaped metadata produces bounded boot evidence")
    func extractsStandardsShapedEvidence() throws {
        let fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        let bundle = try Self.extract(fixture.image)

        #expect(bundle.filename == "fixture.iso")
        #expect(bundle.volumeLabel == "PXE STANDARDS FIXTURE")
        #expect(bundle.iso9660)
        #expect(bundle.elTorito.bios)
        #expect(bundle.elTorito.uefi)
        #expect(bundle.efiFiles == ["EFI/BOOT/BOOTX64.EFI"])
        #expect(bundle.interestingFiles[".TREEINFO"]?.contains("family = Ubuntu") == true)
        #expect(bundle.interestingFiles["GRUB.CFG"]?.contains("menuentry") == true)
        #expect(bundle.interestingFiles["GRUB.CFG"]?.utf8.count == ISOEvidenceBundleExtractor.maximumInterestingFilePrefix)
        #expect(bundle.observedStrings.contains("Ubuntu"))
        #expect(bundle.kernelCandidates == ["CASPER/VMLINUZ"])
        #expect(bundle.initrdCandidates == ["CASPER/INITRD.IMG"])
        #expect(bundle.windowsMedia == ISOEvidenceBundle.WindowsMediaEvidence(
            sourcesBootWIM: true,
            bootBCD: true,
            bootSDI: true,
            bootManager: true
        ))
    }

    @Test("Windows-media facts require each exact normalized ISO path")
    func reportsOnlyExactWindowsMediaPaths() throws {
        let cases: [(
            UInt32,
            String,
            String,
            KeyPath<ISOEvidenceBundle.WindowsMediaEvidence, Bool>
        )] = [
            (
                ISO9660FixtureBuilder.sourcesDirectorySector,
                "BOOT.WIM;1",
                "BOOT.WIX;1",
                \.sourcesBootWIM
            ),
            (
                ISO9660FixtureBuilder.windowsBootDirectorySector,
                "BCD;1",
                "BCX;1",
                \.bootBCD
            ),
            (
                ISO9660FixtureBuilder.windowsBootDirectorySector,
                "BOOT.SDI;1",
                "BOOT.SDX;1",
                \.bootSDI
            ),
            (
                ISO9660FixtureBuilder.rootDirectorySector,
                "BOOTMGR;1",
                "BOOTMGX;1",
                \.bootManager
            ),
        ]

        for (sector, identifier, replacement, keyPath) in cases {
            var fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
            ISO9660FixtureBuilder.replaceIdentifier(
                identifier,
                with: replacement,
                inSector: sector,
                image: &fixture.image
            )
            let evidence = try Self.extract(fixture.image).windowsMedia
            #expect(evidence[keyPath: keyPath] == false)
            let trueCount = [
                evidence.sourcesBootWIM,
                evidence.bootBCD,
                evidence.bootSDI,
                evidence.bootManager,
            ].filter { $0 }.count
            #expect(trueCount == 3)
        }
    }

    @Test("Windows-like labels and filenames cannot create path facts")
    func doesNotGuessWindowsMediaFromStrings() throws {
        var fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        ISO9660FixtureBuilder.replaceIdentifier(
            "BOOT.WIM;1",
            with: "BOOT.WIX;1",
            inSector: ISO9660FixtureBuilder.sourcesDirectorySector,
            image: &fixture.image
        )
        ISO9660FixtureBuilder.replaceIdentifier(
            "BCD;1",
            with: "BCX;1",
            inSector: ISO9660FixtureBuilder.windowsBootDirectorySector,
            image: &fixture.image
        )
        ISO9660FixtureBuilder.replaceIdentifier(
            "BOOT.SDI;1",
            with: "BOOT.SDX;1",
            inSector: ISO9660FixtureBuilder.windowsBootDirectorySector,
            image: &fixture.image
        )
        ISO9660FixtureBuilder.replaceIdentifier(
            "BOOTMGR;1",
            with: "BOOTMGX;1",
            inSector: ISO9660FixtureBuilder.rootDirectorySector,
            image: &fixture.image
        )
        ISO9660FixtureBuilder.replaceVolumeLabel(
            "WINDOWS BOOT.WIM BOOTMGR",
            in: &fixture.image
        )

        let bundle = try Self.extract(
            fixture.image,
            filename: "windows-11-sources-boot.wim.iso"
        )
        #expect(bundle.windowsMedia == .none)
    }

    @Test("malformed Windows-like path components fail closed")
    func rejectsMalformedWindowsPathComponent() throws {
        var fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        ISO9660FixtureBuilder.replaceIdentifier(
            "BCD;1",
            with: "B\\D;1",
            inSector: ISO9660FixtureBuilder.windowsBootDirectorySector,
            image: &fixture.image
        )
        #expect(try Self.extractionError(fixture.image) == .malformedDirectoryRecord)
    }

    @Test("a non-ISO descriptor is rejected")
    func rejectsNonISO() throws {
        let image = Data(count: Self.sectorSize * 17)
        #expect(try Self.extractionError(image) == .notISO9660)
    }

    @Test("an ISO without an El Torito boot record reports no firmware evidence")
    func reportsNoElToritoEvidence() throws {
        var fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        fixture.image[ISO9660FixtureBuilder.absoluteOffset(
            sector: UInt32(ISO9660FixtureBuilder.bootRecordSector)
        )] = 2

        let bundle = try Self.extract(fixture.image)
        #expect(bundle.elTorito.bios == false)
        #expect(bundle.elTorito.uefi == false)
    }

    @Test("a short physical file cannot satisfy a larger declared header")
    func rejectsTruncatedHeader() throws {
        let fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        let prefix = Data(fixture.image.prefix(Self.sectorSize * 17))
        #expect(
            try Self.extractionError(
                prefix,
                declaredByteCount: Int64(fixture.image.count)
            ) == .truncatedHeader
        )
    }

    @Test("PVD both-endian mirrors must agree")
    func rejectsMismatchedPVDMirrors() throws {
        let mirrorOffsets = [
            Self.pvdOffset + 84,  // volume space size, big-endian half
            Self.pvdOffset + 130, // logical block size, big-endian half
            Self.pvdOffset + 136, // path-table size, big-endian half
            Self.pvdOffset + 162, // root extent, big-endian half
            Self.pvdOffset + 170, // root data length, big-endian half
        ]

        for offset in mirrorOffsets {
            var fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
            fixture.image[offset] ^= 0x01
            #expect(try Self.extractionError(fixture.image) == .malformedVolumeDescriptor)
        }
    }

    @Test("the Type-L path table location is the full little-endian field at PVD byte 140")
    func validatesStandardTypeLPathTableLocation() throws {
        var fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        ISO9660FixtureBuilder.replaceLittleEndianUInt32(
            UInt32.max,
            at: Self.pvdOffset + 140,
            in: &fixture.image
        )
        #expect(try Self.extractionError(fixture.image) == .malformedPathTable)
    }

    @Test("the mandatory Type-M path table location is the big-endian field at PVD byte 148")
    func validatesStandardTypeMPathTableLocation() throws {
        var fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        fixture.image[Self.pvdOffset + 148] = 1
        #expect(try Self.extractionError(fixture.image) == .malformedPathTable)

        fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        fixture.image.replaceSubrange(
            (Self.pvdOffset + 148)..<(Self.pvdOffset + 152),
            with: Data(repeating: 0, count: 4)
        )
        #expect(try Self.extractionError(fixture.image) == .malformedPathTable)
    }

    @Test("path-table size is exact and trailing bytes are not ignored")
    func rejectsPathTableTrailingByte() throws {
        var fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        ISO9660FixtureBuilder.replaceBothEndianUInt32(
            UInt32(fixture.pathTableByteCount + 1),
            at: Self.pvdOffset + 132,
            in: &fixture.image
        )
        #expect(try Self.extractionError(fixture.image) == .malformedPathTable)
    }

    @Test("path tables over 64 KiB fail closed before a metadata read")
    func rejectsOversizedPathTable() throws {
        var fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        ISO9660FixtureBuilder.replaceBothEndianUInt32(
            UInt32(ISOEvidenceBundleExtractor.maximumPathTableBytes + 1),
            at: Self.pvdOffset + 132,
            in: &fixture.image
        )
        #expect(try Self.extractionError(fixture.image) == .resourceLimitExceeded)
    }

    @Test("the root path-table record must name itself as parent")
    func rejectsInvalidRootParent() throws {
        var fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        let parentOffset = ISO9660FixtureBuilder.absoluteOffset(
            sector: ISO9660FixtureBuilder.typeLPathTableSector,
            byte: 6
        )
        fixture.image[parentOffset] = 0
        fixture.image[parentOffset + 1] = 0
        #expect(try Self.extractionError(fixture.image) == .malformedPathTable)
    }

    @Test("odd-length path-table identifiers require a zero padding byte")
    func rejectsNonzeroPathTablePadding() throws {
        var fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        fixture.image[ISO9660FixtureBuilder.absoluteOffset(
            sector: ISO9660FixtureBuilder.typeLPathTableSector,
            byte: 9
        )] = 1
        #expect(try Self.extractionError(fixture.image) == .malformedPathTable)
    }

    @Test("path-table depth is bounded")
    func rejectsExcessiveDirectoryDepth() throws {
        var fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        let table = ISO9660FixtureBuilder.makeDeepPathTable(
            depth: ISOEvidenceBundleExtractor.maximumDirectoryDepth + 1
        )
        ISO9660FixtureBuilder.replaceTypeLPathTable(table, in: &fixture.image)
        #expect(try Self.extractionError(fixture.image) == .resourceLimitExceeded)
    }

    @Test("path-table entry work is bounded by its 64 KiB encoded table")
    func rejectsExcessiveDirectoryCount() throws {
        var fixture = ISO9660FixtureBuilder.makeStandardsShapedISO(
            volumeSectorCount: 512
        )
        let table = ISO9660FixtureBuilder.makeWidePathTable(
            directoryCount: ISOEvidenceBundleExtractor.maximumDirectoryCount + 1
        )
        ISO9660FixtureBuilder.replaceTypeLPathTable(table, in: &fixture.image)
        #expect(try Self.extractionError(fixture.image) == .resourceLimitExceeded)
    }

    @Test("directory-record both-endian mirrors must agree")
    func rejectsMismatchedDirectoryMirror() throws {
        var fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        let bigEndianExtentOffset = ISO9660FixtureBuilder.absoluteOffset(
            sector: ISO9660FixtureBuilder.rootDirectorySector,
            byte: 6
        )
        fixture.image[bigEndianExtentOffset] ^= 0x01
        #expect(try Self.extractionError(fixture.image) == .malformedDirectoryRecord)
    }

    @Test("directory record lengths and identifiers are validated before slicing")
    func rejectsOversizedDirectoryIdentifier() throws {
        var fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        fixture.image[ISO9660FixtureBuilder.absoluteOffset(
            sector: ISO9660FixtureBuilder.rootDirectorySector,
            byte: 32
        )] = .max
        #expect(try Self.extractionError(fixture.image) == .malformedDirectoryRecord)
    }

    @Test("current and parent must be the first two directory records")
    func rejectsReorderedSpecialDirectoryRecords() throws {
        var fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        let rootOffset = ISO9660FixtureBuilder.absoluteOffset(
            sector: ISO9660FixtureBuilder.rootDirectorySector
        )
        let current = Data(fixture.image[rootOffset..<(rootOffset + 34)])
        let parent = Data(fixture.image[(rootOffset + 34)..<(rootOffset + 68)])
        fixture.image.replaceSubrange(rootOffset..<(rootOffset + 34), with: parent)
        fixture.image.replaceSubrange((rootOffset + 34)..<(rootOffset + 68), with: current)
        #expect(try Self.extractionError(fixture.image) == .malformedDirectoryRecord)
    }

    @Test("a single directory extent cannot exceed 64 KiB")
    func rejectsOversizedDirectoryExtent() throws {
        var fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        let oversizedLength = UInt32(
            ISOEvidenceBundleExtractor.maximumDirectoryBytes + Self.sectorSize
        )
        ISO9660FixtureBuilder.replaceBothEndianUInt32(
            oversizedLength,
            at: Self.pvdOffset + 166,
            in: &fixture.image
        )
        #expect(try Self.extractionError(fixture.image) == .resourceLimitExceeded)
    }

    @Test("the El Torito catalogue pointer uses all four little-endian bytes")
    func rejectsCataloguePointerHighByte() throws {
        var fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        fixture.image[ISO9660FixtureBuilder.absoluteOffset(
            sector: UInt32(ISO9660FixtureBuilder.bootRecordSector),
            byte: 74
        )] = 1
        #expect(try Self.extractionError(fixture.image) == .malformedBootCatalogue)
    }

    @Test("El Torito validation-entry checksum is mandatory")
    func rejectsCatalogueChecksumMismatch() throws {
        var fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        fixture.image[ISO9660FixtureBuilder.absoluteOffset(
            sector: ISO9660FixtureBuilder.bootCatalogueSector,
            byte: 4
        )] ^= 0x01
        #expect(try Self.extractionError(fixture.image) == .malformedBootCatalogue)
    }

    @Test("El Torito section-entry count is little-endian and bounded by one sector")
    func rejectsOversizedCatalogueSection() throws {
        var fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        let countOffset = ISO9660FixtureBuilder.absoluteOffset(
            sector: ISO9660FixtureBuilder.bootCatalogueSector,
            byte: 66
        )
        fixture.image[countOffset] = 0
        fixture.image[countOffset + 1] = 1
        #expect(try Self.extractionError(fixture.image) == .malformedBootCatalogue)
    }

    @Test("read budget is exact and independent of sparse file size")
    func provesBoundedRandomReadBudget() throws {
        let fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        let (baseBundle, baseEvents) = try Self.extractWithEvents(fixture.image)
        let (sparseBundle, sparseEvents) = try Self.extractWithEvents(
            fixture.image,
            expandedByteCount: 64 * 1_024 * 1_024
        )

        #expect(baseBundle == sparseBundle)
        #expect(baseEvents == sparseEvents)
        #expect(baseEvents.reduce(0) { $0 + $1.actualByteCount } == fixture.expectedReadByteCount)
        #expect(baseEvents.reduce(0) { $0 + $1.actualByteCount } <= ISOEvidenceBundleExtractor.maximumTotalReadBytes)
        #expect(baseEvents.allSatisfy { $0.requestedByteCount == $0.actualByteCount })

        let firstEvent = try #require(baseEvents.first)
        #expect(firstEvent.purpose == .header)
        #expect(firstEvent.offset == 0)
        #expect(firstEvent.actualByteCount == ISOEvidenceBundleExtractor.maximumHeaderBytes)
        #expect(baseEvents.dropFirst().allSatisfy {
            $0.offset >= UInt64(ISOEvidenceBundleExtractor.maximumHeaderBytes)
        })
        #expect(baseEvents.filter { $0.purpose == .interestingFile }.allSatisfy {
            $0.actualByteCount <= ISOEvidenceBundleExtractor.maximumInterestingFilePrefix
        })
        let windowsPayloadOffsets = Set([
            ISO9660FixtureBuilder.bootWIMSector,
            ISO9660FixtureBuilder.bcdSector,
            ISO9660FixtureBuilder.bootSDISector,
            ISO9660FixtureBuilder.bootManagerSector,
        ].map { UInt64($0) * UInt64(Self.sectorSize) })
        #expect(baseEvents.allSatisfy { windowsPayloadOffsets.contains($0.offset) == false })
    }

    @Test("xorriso 1.5.8 dual-boot fixture follows the same standards path")
    func extractsRealToolFixture() throws {
        let url = try #require(fixtureBundle.url(
            forResource: "xorriso-1.5.8-dual-boot",
            withExtension: "iso"
        ))
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        let byteCount = try #require(values.fileSize)
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var events: [ISOEvidenceBundleExtractor.ReadEvent] = []

        let bundle = try ISOEvidenceBundleExtractor.extract(
            from: handle,
            filename: url.lastPathComponent,
            byteCount: Int64(byteCount),
            readObserver: { events.append($0) }
        )

        #expect(bundle.volumeLabel == "PXE_STD_FIXTURE")
        #expect(bundle.elTorito.bios)
        #expect(bundle.elTorito.uefi)
        #expect(bundle.efiFiles == ["EFI/BOOT/BOOTX64.EFI"])
        #expect(bundle.interestingFiles["GRUB.CFG"]?.isEmpty == false)
        #expect(events == [ISOEvidenceBundleExtractor.ReadEvent(
            purpose: .header,
            offset: 0,
            requestedByteCount: ISOEvidenceBundleExtractor.maximumHeaderBytes,
            actualByteCount: ISOEvidenceBundleExtractor.maximumHeaderBytes
        )])
    }

    private var fixtureBundle: Bundle {
#if SWIFT_PACKAGE
        Bundle.module
#else
        Bundle(for: FixtureBundleAnchor.self)
#endif
    }
}
