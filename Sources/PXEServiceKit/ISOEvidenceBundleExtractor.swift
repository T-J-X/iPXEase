import Foundation
import PXECore

/// Deterministic ISO9660 and El Torito evidence extraction (design 13c).
///
/// The volume-descriptor window is capped at 128 KiB. Descriptor-referenced
/// metadata is fetched with validated random reads: at most one 64 KiB Type-L
/// path table, one El Torito catalogue sector, bounded directory extents, and
/// a 4 KiB prefix from each bounded interesting-file candidate. The extractor
/// never copies or hashes the complete image.
public enum ISOEvidenceBundleExtractor {
    public static let sectorSize = 2_048
    public static let primaryVolumeDescriptorSector = 16
    public static let maximumHeaderBytes = 128 * 1_024
    public static let maximumPathTableBytes = 64 * 1_024
    public static let maximumInterestingFilePrefix = 4 * 1_024
    public static let maximumObservedStrings = 64
    // Every path-table record needs at least 8 fixed + 1 identifier + 1 pad byte.
    public static let maximumDirectoryCount = maximumPathTableBytes / 10
    public static let maximumDirectoryDepth = 16
    public static let maximumDirectoryBytes = 64 * 1_024
    public static let maximumInterestingFiles = 32
    public static let maximumKernelCandidates = 8
    public static let maximumInitrdCandidates = 8
    public static let maximumTotalReadBytes = maximumHeaderBytes
        + maximumPathTableBytes
        + sectorSize
        + 512 * 1_024
        + maximumInterestingFiles * maximumInterestingFilePrefix
    // Directory scans share the unchanged aggregate I/O allowance with prefixes;
    // also charge cached bytes so repeated metadata traversal stays bounded.
    public static let maximumTotalDirectoryBytes = maximumTotalReadBytes

    public enum ExtractionError: Error, LocalizedError, Equatable {
        case unreadable
        case truncatedHeader
        case notISO9660
        case malformedVolumeDescriptor
        case malformedBootCatalogue
        case malformedPathTable
        case malformedDirectoryRecord
        case resourceLimitExceeded

        public var errorDescription: String? {
            switch self {
            case .unreadable:
                "IPXease could not read the metadata needed for optional AI identification. Check that the image is still accessible, or continue with Image Details or Setup Assistant."
            case .truncatedHeader:
                "IPXease could not read a complete ISO metadata header for optional AI identification. Continue reviewing the image in Image Details or Setup Assistant."
            case .notISO9660:
                "Optional AI identification reads ISO9660 metadata, and this image does not expose that supported metadata view. Continue with Image Details or Setup Assistant."
            case .malformedVolumeDescriptor:
                "Optional AI identification could not safely interpret this image’s ISO volume metadata. Continue reviewing the image in Image Details or Setup Assistant."
            case .malformedBootCatalogue:
                "Optional AI identification could not safely interpret this image’s boot catalogue metadata. Continue reviewing the image in Image Details or Setup Assistant."
            case .malformedPathTable:
                "Optional AI identification could not safely interpret this image’s directory index metadata. Continue reviewing the image in Image Details or Setup Assistant."
            case .malformedDirectoryRecord:
                "Optional AI identification could not safely interpret this image’s directory metadata. Continue reviewing the image in Image Details or Setup Assistant."
            case .resourceLimitExceeded:
                "This image’s metadata exceeds the safe inspection limits for optional AI identification. Continue with Image Details or Setup Assistant."
            }
        }
    }

    enum ReadPurpose: Equatable, Sendable {
        case header
        case pathTable
        case bootCatalogue
        case directory
        case interestingFile
    }

    struct ReadEvent: Equatable, Sendable {
        let purpose: ReadPurpose
        let offset: UInt64
        let requestedByteCount: Int
        let actualByteCount: Int
    }

    private static let standardIdentifier = Data("CD001".utf8)
    private static let elToritoSystemIdentifier = "EL TORITO SPECIFICATION"
    private static let maximumDirectoryRecords = 4_096
    private static let maximumPathComponentBytes = 255
    private static let maximumRelativePathBytes = 1_024

    private static let interestingFilenames: Set<String> = [
        ".treeinfo", ".discinfo", ".disk/info", "grub.cfg", "loader.conf",
        "isolinux.cfg", "isolinux/isolinux.cfg", "syslinux.cfg", "live.cfg",
        "ks.cfg", "preseed.cfg", "autoinstall.yaml", "user-data",
    ]

    // MARK: - Entry point

    public static func extract(
        from handle: FileHandle,
        filename: String,
        byteCount: Int64
    ) throws -> ISOEvidenceBundle {
        try extract(
            from: handle,
            filename: filename,
            byteCount: byteCount,
            readObserver: nil
        )
    }

    /// Bounded UDF volume-recognition check used only after the service has
    /// verified source-bound Windows inspection facts. This does not parse
    /// UDF files or grant media readiness; a random non-ISO file is not a UDF
    /// fallback. BEA01, NSR02/NSR03 and TEA01 must occur in that order.
    static func hasUDFVolumeRecognitionSequence(
        from handle: FileHandle, byteCount: Int64,
        readObserver: ((ReadEvent) -> Void)? = nil
    ) throws -> Bool {
        let offset = sectorSize * primaryVolumeDescriptorSector
        guard byteCount >= Int64(offset + sectorSize) else { return false }
        let count = Int(min(Int64(maximumHeaderBytes - offset), byteCount - Int64(offset)))
        let reader = BoundedReader(handle: handle, fileByteCount: UInt64(byteCount), observer: readObserver)
        let bytes = try reader.readFromFile(
            offset: UInt64(offset), count: count, purpose: .header, shortReadError: .truncatedHeader
        )
        var began = false
        var recognized = false
        for start in stride(from: 0, through: bytes.count - sectorSize, by: sectorSize) {
            let identifier = String(decoding: bytes[(start + 1)..<(start + 6)], as: UTF8.self)
            // UDF Volume Structure Descriptors have structure type zero and
            // version one. ISO9660 descriptors in a hybrid may precede them.
            guard bytes[start] == 0, bytes[start + 6] == 1 else { continue }
            switch identifier {
            case "BEA01":
                guard !began else { return false }
                began = true
            case "NSR02", "NSR03":
                guard began, !recognized else { return false }
                recognized = true
            case "TEA01":
                return began && recognized
            default:
                continue
            }
        }
        return false
    }

    static func extract(
        from handle: FileHandle,
        filename: String,
        byteCount: Int64,
        readObserver: ((ReadEvent) -> Void)?
    ) throws -> ISOEvidenceBundle {
        guard byteCount >= Int64(sectorSize * 17) else {
            throw ExtractionError.unreadable
        }
        let fileByteCount = UInt64(byteCount)
        let reader = BoundedReader(
            handle: handle,
            fileByteCount: fileByteCount,
            observer: readObserver
        )
        let headerByteCount = Int(min(fileByteCount, UInt64(maximumHeaderBytes)))
        let header = try reader.readFromFile(
            offset: 0,
            count: headerByteCount,
            purpose: .header,
            shortReadError: .truncatedHeader
        )
        guard header.count >= sectorSize * 17 else {
            throw ExtractionError.truncatedHeader
        }

        let descriptors = try volumeDescriptors(in: header)
        let volume = try volumeMetadata(
            from: descriptors.primary,
            fileByteCount: fileByteCount
        )
        let bounds = VolumeBounds(
            blockSize: UInt64(volume.logicalBlockSize),
            volumeByteCount: volume.volumeByteCount,
            fileByteCount: fileByteCount
        )
        try validatePathTableLocations(volume, bounds: bounds)

        let pathTable = try pathTable(
            volume: volume,
            bounds: bounds,
            reader: reader,
            header: header
        )
        let elTorito = try elToritoEvidence(
            bootRecord: descriptors.elToritoBootRecord,
            bounds: bounds,
            reader: reader,
            header: header
        )

        var evidence = EvidenceAccumulator(
            observedStrings: observedTokens(
                in: header,
                maximumCount: maximumObservedStrings
            )
        )
        try scanDirectoryTree(
            pathTable: pathTable,
            rootDirectory: volume.rootDirectory,
            volumeSequenceNumber: volume.volumeSequenceNumber,
            bounds: bounds,
            reader: reader,
            header: header,
            evidence: &evidence
        )

        return ISOEvidenceBundle(
            filename: filename,
            volumeLabel: volume.volumeIdentifier,
            iso9660: true,
            elTorito: elTorito,
            efiFiles: evidence.efiFiles.sorted(),
            interestingFiles: evidence.interestingFiles,
            observedStrings: evidence.observedStrings,
            kernelCandidates: evidence.kernelCandidates.sorted(),
            initrdCandidates: evidence.initrdCandidates.sorted(),
            windowsMedia: evidence.windowsMedia
        )
    }

    // MARK: - Bounded reads

    private final class BoundedReader {
        private let handle: FileHandle
        private let fileByteCount: UInt64
        private let observer: ((ReadEvent) -> Void)?
        private var totalReadBytes = 0

        init(
            handle: FileHandle,
            fileByteCount: UInt64,
            observer: ((ReadEvent) -> Void)?
        ) {
            self.handle = handle
            self.fileByteCount = fileByteCount
            self.observer = observer
        }

        func readFromFile(
            offset: UInt64,
            count: Int,
            purpose: ReadPurpose,
            shortReadError: ExtractionError
        ) throws -> Data {
            guard count >= 0 else { throw shortReadError }
            let (end, overflow) = offset.addingReportingOverflow(UInt64(count))
            guard overflow == false, end <= fileByteCount else {
                throw shortReadError
            }
            guard count <= ISOEvidenceBundleExtractor.maximumTotalReadBytes - totalReadBytes else {
                throw ExtractionError.resourceLimitExceeded
            }

            do {
                try handle.seek(toOffset: offset)
            } catch {
                throw ExtractionError.unreadable
            }

            var result = Data()
            result.reserveCapacity(count)
            while result.count < count {
                let remaining = count - result.count
                let chunk: Data
                do {
                    chunk = try handle.read(upToCount: remaining) ?? Data()
                } catch {
                    throw ExtractionError.unreadable
                }
                guard chunk.isEmpty == false, chunk.count <= remaining else { break }
                result.append(chunk)
            }

            totalReadBytes += result.count
            observer?(ReadEvent(
                purpose: purpose,
                offset: offset,
                requestedByteCount: count,
                actualByteCount: result.count
            ))
            guard result.count == count else { throw shortReadError }
            return result
        }

        func read(
            offset: UInt64,
            count: Int,
            purpose: ReadPurpose,
            header: Data,
            shortReadError: ExtractionError
        ) throws -> Data {
            guard count >= 0 else { throw shortReadError }
            let (end, overflow) = offset.addingReportingOverflow(UInt64(count))
            guard overflow == false, end <= fileByteCount else {
                throw shortReadError
            }
            guard count > 0 else { return Data() }

            let cachedEnd = UInt64(header.count)
            guard offset < cachedEnd else {
                return try readFromFile(
                    offset: offset,
                    count: count,
                    purpose: purpose,
                    shortReadError: shortReadError
                )
            }

            let prefixEnd = min(end, cachedEnd)
            var result = Data(header[Int(offset)..<Int(prefixEnd)])
            if prefixEnd < end {
                result.append(try readFromFile(
                    offset: prefixEnd,
                    count: Int(end - prefixEnd),
                    purpose: purpose,
                    shortReadError: shortReadError
                ))
            }
            return result
        }
    }

    private struct VolumeBounds {
        let blockSize: UInt64
        let volumeByteCount: UInt64
        let fileByteCount: UInt64

        func byteRange(
            extentLBA: UInt32,
            extendedAttributeBlocks: UInt8 = 0,
            byteCount: UInt64,
            error: ExtractionError
        ) throws -> (offset: UInt64, count: Int) {
            let (effectiveLBA, lbaOverflow) = UInt64(extentLBA).addingReportingOverflow(
                UInt64(extendedAttributeBlocks)
            )
            let (offset, offsetOverflow) = effectiveLBA.multipliedReportingOverflow(
                by: blockSize
            )
            let (end, endOverflow) = offset.addingReportingOverflow(byteCount)
            guard lbaOverflow == false,
                  offsetOverflow == false,
                  endOverflow == false,
                  end <= volumeByteCount,
                  end <= fileByteCount,
                  byteCount <= UInt64(Int.max) else {
                throw error
            }
            return (offset, Int(byteCount))
        }

        func effectiveLBA(
            extentLBA: UInt32,
            extendedAttributeBlocks: UInt8,
            error: ExtractionError
        ) throws -> UInt64 {
            let (result, overflow) = UInt64(extentLBA).addingReportingOverflow(
                UInt64(extendedAttributeBlocks)
            )
            guard overflow == false else { throw error }
            return result
        }
    }

    // MARK: - Volume descriptors

    private struct VolumeDescriptorSet {
        let primary: Data
        let elToritoBootRecord: Data?
    }

    private static func volumeDescriptors(in header: Data) throws -> VolumeDescriptorSet {
        var primary: Data?
        var elToritoBootRecord: Data?
        var foundTerminator = false

        descriptorLoop: for sector in primaryVolumeDescriptorSector..<(header.count / sectorSize) {
            let offset = sector * sectorSize
            let descriptor = Data(header[offset..<(offset + sectorSize)])
            let type = descriptor[0]
            let identifier = Data(descriptor[1..<6])
            guard identifier == standardIdentifier else {
                if sector == primaryVolumeDescriptorSector {
                    throw ExtractionError.notISO9660
                }
                throw ExtractionError.malformedVolumeDescriptor
            }
            guard descriptor[6] == 1 else {
                throw ExtractionError.malformedVolumeDescriptor
            }

            switch type {
            case 0:
                let systemIdentifier = try trimmedASCII(
                    descriptor[7..<39],
                    error: .malformedVolumeDescriptor
                )
                if systemIdentifier == elToritoSystemIdentifier {
                    guard elToritoBootRecord == nil else {
                        throw ExtractionError.malformedVolumeDescriptor
                    }
                    elToritoBootRecord = descriptor
                }
            case 1:
                guard primary == nil else {
                    throw ExtractionError.malformedVolumeDescriptor
                }
                primary = descriptor
            case 2, 3:
                continue
            case 255:
                foundTerminator = true
                break descriptorLoop
            default:
                throw ExtractionError.malformedVolumeDescriptor
            }
        }

        guard foundTerminator else {
            throw ExtractionError.malformedVolumeDescriptor
        }
        guard let primary else { throw ExtractionError.notISO9660 }
        return VolumeDescriptorSet(
            primary: primary,
            elToritoBootRecord: elToritoBootRecord
        )
    }

    private struct VolumeMetadata {
        let volumeIdentifier: String
        let volumeBlockCount: UInt32
        let volumeByteCount: UInt64
        let logicalBlockSize: Int
        let volumeSequenceNumber: UInt16
        let pathTableByteCount: Int
        let typeLPathTableLBA: UInt32
        let optionalTypeLPathTableLBA: UInt32
        let typeMPathTableLBA: UInt32
        let optionalTypeMPathTableLBA: UInt32
        let rootDirectory: DirectoryRecord
    }

    private static func volumeMetadata(
        from pvd: Data,
        fileByteCount: UInt64
    ) throws -> VolumeMetadata {
        let volumeIdentifier = try trimmedASCII(
            pvd[40..<72],
            error: .malformedVolumeDescriptor
        )
        let volumeBlockCount = try bothEndianUInt32(
            pvd,
            offset: 80,
            error: .malformedVolumeDescriptor
        )
        let volumeSetSize = try bothEndianUInt16(
            pvd,
            offset: 120,
            error: .malformedVolumeDescriptor
        )
        let volumeSequenceNumber = try bothEndianUInt16(
            pvd,
            offset: 124,
            error: .malformedVolumeDescriptor
        )
        let logicalBlockSize = try bothEndianUInt16(
            pvd,
            offset: 128,
            error: .malformedVolumeDescriptor
        )
        let pathTableByteCount = try bothEndianUInt32(
            pvd,
            offset: 132,
            error: .malformedVolumeDescriptor
        )
        guard volumeBlockCount > 0,
              volumeSetSize == 1,
              volumeSequenceNumber == 1,
              logicalBlockSize == UInt16(sectorSize),
              pathTableByteCount > 0 else {
            throw ExtractionError.malformedVolumeDescriptor
        }
        guard pathTableByteCount <= UInt32(maximumPathTableBytes) else {
            throw ExtractionError.resourceLimitExceeded
        }

        let (volumeByteCount, volumeSizeOverflow) = UInt64(volumeBlockCount)
            .multipliedReportingOverflow(by: UInt64(logicalBlockSize))
        guard volumeSizeOverflow == false,
              volumeByteCount <= fileByteCount,
              volumeByteCount >= UInt64(sectorSize * 18) else {
            throw ExtractionError.malformedVolumeDescriptor
        }

        let rootDirectory = try directoryRecord(
            in: pvd,
            offset: 156,
            logicalBlockSize: Int(logicalBlockSize),
            expectedVolumeSequenceNumber: volumeSequenceNumber,
            error: .malformedVolumeDescriptor
        )
        guard rootDirectory.recordLength == 34,
              rootDirectory.identifier == .current,
              rootDirectory.isDirectory,
              rootDirectory.isMultiExtent == false,
              rootDirectory.dataLength > 0 else {
            throw ExtractionError.malformedVolumeDescriptor
        }

        // Some Microsoft ISO/UDF bridges advertise only the used directory bytes
        // (for example 112), excluding sector padding. Keep the exact declared
        // span; the bounds and record parser still reject truncated/escaping data.
        let metadata = VolumeMetadata(
            volumeIdentifier: volumeIdentifier,
            volumeBlockCount: volumeBlockCount,
            volumeByteCount: volumeByteCount,
            logicalBlockSize: Int(logicalBlockSize),
            volumeSequenceNumber: volumeSequenceNumber,
            pathTableByteCount: Int(pathTableByteCount),
            typeLPathTableLBA: littleEndianUInt32(pvd, offset: 140),
            optionalTypeLPathTableLBA: littleEndianUInt32(pvd, offset: 144),
            typeMPathTableLBA: bigEndianUInt32(pvd, offset: 148),
            optionalTypeMPathTableLBA: bigEndianUInt32(pvd, offset: 152),
            rootDirectory: rootDirectory
        )
        let bounds = VolumeBounds(
            blockSize: UInt64(logicalBlockSize),
            volumeByteCount: volumeByteCount,
            fileByteCount: fileByteCount
        )
        _ = try bounds.byteRange(
            extentLBA: rootDirectory.extentLBA,
            extendedAttributeBlocks: rootDirectory.extendedAttributeBlocks,
            byteCount: rootDirectory.dataLength,
            error: .malformedVolumeDescriptor
        )
        return metadata
    }

    private static func validatePathTableLocations(
        _ volume: VolumeMetadata,
        bounds: VolumeBounds
    ) throws {
        guard volume.typeLPathTableLBA > 0,
              volume.typeMPathTableLBA > 0 else {
            throw ExtractionError.malformedPathTable
        }
        _ = try bounds.byteRange(
            extentLBA: volume.typeLPathTableLBA,
            byteCount: UInt64(volume.pathTableByteCount),
            error: .malformedPathTable
        )
        for location in [
            volume.optionalTypeLPathTableLBA,
            volume.typeMPathTableLBA,
            volume.optionalTypeMPathTableLBA,
        ] where location != 0 {
            _ = try bounds.byteRange(
                extentLBA: location,
                byteCount: UInt64(volume.pathTableByteCount),
                error: .malformedPathTable
            )
        }
    }

    private static func trimmedASCII(
        _ data: Data,
        error: ExtractionError
    ) throws -> String {
        var bytes = Array(data)
        while let last = bytes.last, last == 0x20 || last == 0x00 {
            bytes.removeLast()
        }
        guard bytes.allSatisfy({ (0x20...0x7E).contains($0) }),
              let result = String(bytes: bytes, encoding: .ascii) else {
            throw error
        }
        return result
    }

    // MARK: - El Torito

    private static func elToritoEvidence(
        bootRecord: Data?,
        bounds: VolumeBounds,
        reader: BoundedReader,
        header: Data
    ) throws -> ISOEvidenceBundle.ElToritoEvidence {
        guard let bootRecord else {
            return ISOEvidenceBundle.ElToritoEvidence(bios: false, uefi: false)
        }
        let catalogueLBA = littleEndianUInt32(bootRecord, offset: 71)
        guard catalogueLBA > 0 else {
            throw ExtractionError.malformedBootCatalogue
        }
        let range = try bounds.byteRange(
            extentLBA: catalogueLBA,
            byteCount: UInt64(sectorSize),
            error: .malformedBootCatalogue
        )
        let catalogue = try reader.read(
            offset: range.offset,
            count: range.count,
            purpose: .bootCatalogue,
            header: header,
            shortReadError: .malformedBootCatalogue
        )
        return try parseBootCatalogue(catalogue, bounds: bounds)
    }

    private static func parseBootCatalogue(
        _ catalogue: Data,
        bounds: VolumeBounds
    ) throws -> ISOEvidenceBundle.ElToritoEvidence {
        guard catalogue.count == sectorSize,
              catalogue[0] == 0x01,
              catalogue[30] == 0x55,
              catalogue[31] == 0xAA else {
            throw ExtractionError.malformedBootCatalogue
        }
        var checksum: UInt16 = 0
        for offset in stride(from: 0, to: 32, by: 2) {
            checksum = checksum &+ littleEndianUInt16(catalogue, offset: offset)
        }
        guard checksum == 0 else {
            throw ExtractionError.malformedBootCatalogue
        }

        var bios = false
        var uefi = false
        try parseBootEntry(
            catalogue,
            offset: 32,
            platform: catalogue[1],
            bounds: bounds,
            bios: &bios,
            uefi: &uefi
        )

        var cursor = 64
        var requiresAnotherSection = false
        while cursor < catalogue.count {
            if catalogue[cursor..<catalogue.count].allSatisfy({ $0 == 0 }) {
                guard requiresAnotherSection == false else {
                    throw ExtractionError.malformedBootCatalogue
                }
                break
            }
            guard cursor + 32 <= catalogue.count else {
                throw ExtractionError.malformedBootCatalogue
            }
            let indicator = catalogue[cursor]
            guard indicator == 0x90 || indicator == 0x91 else {
                throw ExtractionError.malformedBootCatalogue
            }
            let entryCount = Int(littleEndianUInt16(catalogue, offset: cursor + 2))
            guard entryCount > 0 else {
                throw ExtractionError.malformedBootCatalogue
            }
            let (entriesByteCount, entriesOverflow) = entryCount.multipliedReportingOverflow(by: 32)
            let (entriesEnd, endOverflow) = (cursor + 32).addingReportingOverflow(entriesByteCount)
            guard entriesOverflow == false,
                  endOverflow == false,
                  entriesEnd <= catalogue.count else {
                throw ExtractionError.malformedBootCatalogue
            }

            let platform = catalogue[cursor + 1]
            cursor += 32
            for _ in 0..<entryCount {
                try parseBootEntry(
                    catalogue,
                    offset: cursor,
                    platform: platform,
                    bounds: bounds,
                    bios: &bios,
                    uefi: &uefi
                )
                cursor += 32
            }
            requiresAnotherSection = indicator == 0x90
            if indicator == 0x91 {
                guard catalogue[cursor..<catalogue.count].allSatisfy({ $0 == 0 }) else {
                    throw ExtractionError.malformedBootCatalogue
                }
                break
            }
        }
        return ISOEvidenceBundle.ElToritoEvidence(bios: bios, uefi: uefi)
    }

    private static func parseBootEntry(
        _ catalogue: Data,
        offset: Int,
        platform: UInt8,
        bounds: VolumeBounds,
        bios: inout Bool,
        uefi: inout Bool
    ) throws {
        guard offset >= 0, offset + 32 <= catalogue.count else {
            throw ExtractionError.malformedBootCatalogue
        }
        let bootIndicator = catalogue[offset]
        guard bootIndicator == 0x00 || bootIndicator == 0x88,
              catalogue[offset + 1] <= 0x04 else {
            throw ExtractionError.malformedBootCatalogue
        }
        guard bootIndicator == 0x88 else { return }

        let bootImageLBA = littleEndianUInt32(catalogue, offset: offset + 8)
        guard bootImageLBA > 0 else {
            throw ExtractionError.malformedBootCatalogue
        }
        _ = try bounds.byteRange(
            extentLBA: bootImageLBA,
            byteCount: 1,
            error: .malformedBootCatalogue
        )
        if platform == 0x00 { bios = true }
        if platform == 0xEF { uefi = true }
    }

    // MARK: - Path table

    private struct PathTableRecord {
        let number: Int
        let identifier: String
        let path: String
        let extentLBA: UInt32
        let extendedAttributeBlocks: UInt8
        let parentNumber: UInt16
        let depth: Int
    }

    private struct PathTableChildKey: Hashable {
        let parentNumber: Int
        let identifier: String
    }

    private static func pathTable(
        volume: VolumeMetadata,
        bounds: VolumeBounds,
        reader: BoundedReader,
        header: Data
    ) throws -> [PathTableRecord] {
        let range = try bounds.byteRange(
            extentLBA: volume.typeLPathTableLBA,
            byteCount: UInt64(volume.pathTableByteCount),
            error: .malformedPathTable
        )
        let data = try reader.read(
            offset: range.offset,
            count: range.count,
            purpose: .pathTable,
            header: header,
            shortReadError: .malformedPathTable
        )

        var records: [PathTableRecord] = []
        var childKeys: Set<PathTableChildKey> = []
        var effectiveExtents: Set<UInt64> = []
        var cursor = 0
        while cursor < data.count {
            guard data.count - cursor >= 8 else {
                throw ExtractionError.malformedPathTable
            }
            guard records.count < maximumDirectoryCount else {
                throw ExtractionError.resourceLimitExceeded
            }
            let identifierLength = Int(data[cursor])
            guard identifierLength > 0 else {
                throw ExtractionError.malformedPathTable
            }
            let recordLength = 8 + identifierLength + (identifierLength % 2)
            guard cursor + recordLength <= data.count else {
                throw ExtractionError.malformedPathTable
            }
            if identifierLength % 2 == 1 {
                guard data[cursor + 8 + identifierLength] == 0 else {
                    throw ExtractionError.malformedPathTable
                }
            }

            let identifierBytes = Data(data[(cursor + 8)..<(cursor + 8 + identifierLength)])
            let number = records.count + 1
            let parentNumber = littleEndianUInt16(data, offset: cursor + 6)
            let identifier: String
            let path: String
            let depth: Int
            if number == 1 {
                guard identifierBytes == Data([0]), parentNumber == 1 else {
                    throw ExtractionError.malformedPathTable
                }
                identifier = ""
                path = ""
                depth = 0
            } else {
                guard parentNumber > 0, Int(parentNumber) < number else {
                    throw ExtractionError.malformedPathTable
                }
                identifier = try namedIdentifier(
                    identifierBytes,
                    allowVersion: false,
                    error: .malformedPathTable
                )
                let parent = records[Int(parentNumber) - 1]
                depth = parent.depth + 1
                guard depth <= maximumDirectoryDepth else {
                    throw ExtractionError.resourceLimitExceeded
                }
                path = parent.path.isEmpty ? identifier : "\(parent.path)/\(identifier)"
                guard path.utf8.count <= maximumRelativePathBytes else {
                    throw ExtractionError.resourceLimitExceeded
                }
                guard childKeys.insert(PathTableChildKey(
                    parentNumber: Int(parentNumber),
                    identifier: identifier
                )).inserted else {
                    throw ExtractionError.malformedPathTable
                }
            }

            let extentLBA = littleEndianUInt32(data, offset: cursor + 2)
            let extendedAttributeBlocks = data[cursor + 1]
            let effectiveExtent = try bounds.effectiveLBA(
                extentLBA: extentLBA,
                extendedAttributeBlocks: extendedAttributeBlocks,
                error: .malformedPathTable
            )
            _ = try bounds.byteRange(
                extentLBA: extentLBA,
                extendedAttributeBlocks: extendedAttributeBlocks,
                byteCount: 1,
                error: .malformedPathTable
            )
            guard effectiveExtents.insert(effectiveExtent).inserted else {
                throw ExtractionError.malformedPathTable
            }

            records.append(PathTableRecord(
                number: number,
                identifier: identifier,
                path: path,
                extentLBA: extentLBA,
                extendedAttributeBlocks: extendedAttributeBlocks,
                parentNumber: parentNumber,
                depth: depth
            ))
            cursor += recordLength
        }

        guard let root = records.first else {
            throw ExtractionError.malformedPathTable
        }
        let rootEffectiveExtent = try bounds.effectiveLBA(
            extentLBA: root.extentLBA,
            extendedAttributeBlocks: root.extendedAttributeBlocks,
            error: .malformedPathTable
        )
        let pvdRootEffectiveExtent = try bounds.effectiveLBA(
            extentLBA: volume.rootDirectory.extentLBA,
            extendedAttributeBlocks: volume.rootDirectory.extendedAttributeBlocks,
            error: .malformedVolumeDescriptor
        )
        guard rootEffectiveExtent == pvdRootEffectiveExtent else {
            throw ExtractionError.malformedPathTable
        }
        return records
    }

    // MARK: - Directory records

    private enum DirectoryIdentifier: Equatable {
        case current
        case parent
        case named(String)
    }

    private struct DirectoryRecord {
        let recordLength: Int
        let identifier: DirectoryIdentifier
        let extentLBA: UInt32
        let extendedAttributeBlocks: UInt8
        let dataLength: UInt64
        let isDirectory: Bool
        let isMultiExtent: Bool
    }

    private static func directoryRecord(
        in data: Data,
        offset: Int,
        logicalBlockSize: Int,
        expectedVolumeSequenceNumber: UInt16,
        error: ExtractionError
    ) throws -> DirectoryRecord {
        guard offset >= 0, offset + 34 <= data.count else { throw error }
        let recordLength = Int(data[offset])
        let bytesRemainingInBlock = logicalBlockSize - (offset % logicalBlockSize)
        guard recordLength >= 34,
              recordLength <= bytesRemainingInBlock,
              offset + recordLength <= data.count else {
            throw error
        }

        let identifierLength = Int(data[offset + 32])
        guard identifierLength > 0 else { throw error }
        let identifierStart = offset + 33
        let identifierEnd = identifierStart + identifierLength
        let minimumLength = 33 + identifierLength + (identifierLength % 2 == 0 ? 1 : 0)
        guard minimumLength <= recordLength, identifierEnd <= offset + recordLength else {
            throw error
        }
        if identifierLength % 2 == 0 {
            guard data[identifierEnd] == 0 else { throw error }
        }

        let identifierBytes = Data(data[identifierStart..<identifierEnd])
        let identifier: DirectoryIdentifier
        if identifierBytes == Data([0]) {
            identifier = .current
        } else if identifierBytes == Data([1]) {
            identifier = .parent
        } else {
            identifier = .named(try namedIdentifier(
                identifierBytes,
                allowVersion: true,
                error: error
            ))
        }

        let extentLBA = try bothEndianUInt32(
            data,
            offset: offset + 2,
            error: error
        )
        let dataLength = try bothEndianUInt32(
            data,
            offset: offset + 10,
            error: error
        )
        let volumeSequenceNumber = try bothEndianUInt16(
            data,
            offset: offset + 28,
            error: error
        )
        let flags = data[offset + 25]
        guard volumeSequenceNumber == expectedVolumeSequenceNumber,
              flags & 0x60 == 0,
              data[offset + 26] == 0,
              data[offset + 27] == 0 else {
            throw error
        }

        return DirectoryRecord(
            recordLength: recordLength,
            identifier: identifier,
            extentLBA: extentLBA,
            extendedAttributeBlocks: data[offset + 1],
            dataLength: UInt64(dataLength),
            isDirectory: flags & 0x02 != 0,
            isMultiExtent: flags & 0x80 != 0
        )
    }

    private static func directoryRecords(
        in data: Data,
        logicalBlockSize: Int,
        volumeSequenceNumber: UInt16,
        totalRecordCount: inout Int
    ) throws -> [DirectoryRecord] {
        var records: [DirectoryRecord] = []
        var cursor = 0
        while cursor < data.count {
            if data[cursor] == 0 {
                let bytesRemainingInBlock = logicalBlockSize - (cursor % logicalBlockSize)
                let paddingEnd = min(data.count, cursor + bytesRemainingInBlock)
                guard data[cursor..<paddingEnd].allSatisfy({ $0 == 0 }) else {
                    throw ExtractionError.malformedDirectoryRecord
                }
                cursor = paddingEnd
                continue
            }
            guard totalRecordCount < maximumDirectoryRecords else {
                throw ExtractionError.resourceLimitExceeded
            }
            let record = try directoryRecord(
                in: data,
                offset: cursor,
                logicalBlockSize: logicalBlockSize,
                expectedVolumeSequenceNumber: volumeSequenceNumber,
                error: .malformedDirectoryRecord
            )
            records.append(record)
            totalRecordCount += 1
            cursor += record.recordLength
        }
        return records
    }

    private static func namedIdentifier(
        _ bytes: Data,
        allowVersion: Bool,
        error: ExtractionError
    ) throws -> String {
        guard bytes.isEmpty == false,
              bytes.count <= maximumPathComponentBytes,
              bytes.allSatisfy({
                  (0x20...0x7E).contains($0) && $0 != 0x2F && $0 != 0x5C
              }),
              var identifier = String(bytes: bytes, encoding: .ascii) else {
            throw error
        }

        if let separator = identifier.lastIndex(of: ";") {
            guard allowVersion else { throw error }
            let suffix = identifier[identifier.index(after: separator)...]
            guard suffix.isEmpty == false, suffix.allSatisfy({ $0.isNumber }) else {
                throw error
            }
            identifier = String(identifier[..<separator])
        }
        if identifier.hasSuffix(".") {
            identifier.removeLast()
        }
        guard identifier.isEmpty == false else { throw error }
        return identifier
    }

    struct DirectoryScanBudget {
        private(set) var remainingByteCount = maximumTotalDirectoryBytes

        mutating func consume(_ byteCount: Int) throws {
            guard byteCount >= 0, byteCount <= remainingByteCount else {
                throw ExtractionError.resourceLimitExceeded
            }
            remainingByteCount -= byteCount
        }
    }

    // MARK: - Tree scan

    private static func scanDirectoryTree(
        pathTable: [PathTableRecord],
        rootDirectory: DirectoryRecord,
        volumeSequenceNumber: UInt16,
        bounds: VolumeBounds,
        reader: BoundedReader,
        header: Data,
        evidence: inout EvidenceAccumulator
    ) throws {
        var childNumberByKey: [PathTableChildKey: Int] = [:]
        for record in pathTable.dropFirst() {
            childNumberByKey[PathTableChildKey(
                parentNumber: Int(record.parentNumber),
                identifier: record.identifier
            )] = record.number
        }

        var directoryMetadataByNumber: [Int: DirectoryRecord] = [1: rootDirectory]
        var directoryScanBudget = DirectoryScanBudget()
        var totalRecordCount = 0
        for pathRecord in pathTable {
            guard let directory = directoryMetadataByNumber[pathRecord.number] else {
                throw ExtractionError.malformedPathTable
            }
            guard directory.isDirectory,
                  directory.isMultiExtent == false,
                  directory.dataLength > 0 else {
                throw ExtractionError.malformedDirectoryRecord
            }
            guard directory.dataLength <= UInt64(maximumDirectoryBytes) else {
                throw ExtractionError.resourceLimitExceeded
            }
            let directoryByteCount = Int(directory.dataLength)
            try directoryScanBudget.consume(directoryByteCount)

            let pathEffectiveExtent = try bounds.effectiveLBA(
                extentLBA: pathRecord.extentLBA,
                extendedAttributeBlocks: pathRecord.extendedAttributeBlocks,
                error: .malformedPathTable
            )
            let directoryEffectiveExtent = try bounds.effectiveLBA(
                extentLBA: directory.extentLBA,
                extendedAttributeBlocks: directory.extendedAttributeBlocks,
                error: .malformedDirectoryRecord
            )
            guard pathEffectiveExtent == directoryEffectiveExtent else {
                throw ExtractionError.malformedPathTable
            }

            let range = try bounds.byteRange(
                extentLBA: directory.extentLBA,
                extendedAttributeBlocks: directory.extendedAttributeBlocks,
                byteCount: directory.dataLength,
                error: .malformedDirectoryRecord
            )
            let directoryData = try reader.read(
                offset: range.offset,
                count: range.count,
                purpose: .directory,
                header: header,
                shortReadError: .malformedDirectoryRecord
            )
            let records = try directoryRecords(
                in: directoryData,
                logicalBlockSize: Int(bounds.blockSize),
                volumeSequenceNumber: volumeSequenceNumber,
                totalRecordCount: &totalRecordCount
            )
            guard records.count >= 2,
                  records[0].identifier == .current,
                  records[1].identifier == .parent else {
                throw ExtractionError.malformedDirectoryRecord
            }

            var sawCurrent = false
            var sawParent = false
            var namedDirectories: Set<String> = []
            for record in records {
                switch record.identifier {
                case .current:
                    guard sawCurrent == false,
                          directoryLocationsMatch(record, directory, bounds: bounds) else {
                        throw ExtractionError.malformedDirectoryRecord
                    }
                    sawCurrent = true
                case .parent:
                    let parentNumber = pathRecord.number == 1
                        ? 1
                        : Int(pathRecord.parentNumber)
                    guard sawParent == false,
                          let parent = directoryMetadataByNumber[parentNumber],
                          directoryLocationsMatch(record, parent, bounds: bounds) else {
                        throw ExtractionError.malformedDirectoryRecord
                    }
                    sawParent = true
                case .named(let identifier):
                    if record.isDirectory {
                        guard record.isMultiExtent == false,
                              namedDirectories.insert(identifier).inserted,
                              let childNumber = childNumberByKey[PathTableChildKey(
                                  parentNumber: pathRecord.number,
                                  identifier: identifier
                              )],
                              directoryMetadataByNumber[childNumber] == nil else {
                            throw ExtractionError.malformedPathTable
                        }
                        let childPathRecord = pathTable[childNumber - 1]
                        let childPathExtent = try bounds.effectiveLBA(
                            extentLBA: childPathRecord.extentLBA,
                            extendedAttributeBlocks: childPathRecord.extendedAttributeBlocks,
                            error: .malformedPathTable
                        )
                        let childDirectoryExtent = try bounds.effectiveLBA(
                            extentLBA: record.extentLBA,
                            extendedAttributeBlocks: record.extendedAttributeBlocks,
                            error: .malformedDirectoryRecord
                        )
                        guard childPathExtent == childDirectoryExtent else {
                            throw ExtractionError.malformedPathTable
                        }
                        directoryMetadataByNumber[childNumber] = record
                    } else {
                        let relativePath = pathRecord.path.isEmpty
                            ? identifier
                            : "\(pathRecord.path)/\(identifier)"
                        guard relativePath.utf8.count <= maximumRelativePathBytes else {
                            throw ExtractionError.resourceLimitExceeded
                        }
                        try evidence.observeFile(
                            record,
                            relativePath: relativePath,
                            bounds: bounds,
                            reader: reader,
                            header: header
                        )
                    }
                }
            }
            guard sawCurrent, sawParent else {
                throw ExtractionError.malformedDirectoryRecord
            }
        }

        guard directoryMetadataByNumber.count == pathTable.count else {
            throw ExtractionError.malformedPathTable
        }
    }

    private static func directoryLocationsMatch(
        _ lhs: DirectoryRecord,
        _ rhs: DirectoryRecord,
        bounds: VolumeBounds
    ) -> Bool {
        guard lhs.isDirectory,
              lhs.isMultiExtent == false,
              lhs.dataLength == rhs.dataLength,
              let lhsExtent = try? bounds.effectiveLBA(
                  extentLBA: lhs.extentLBA,
                  extendedAttributeBlocks: lhs.extendedAttributeBlocks,
                  error: .malformedDirectoryRecord
              ),
              let rhsExtent = try? bounds.effectiveLBA(
                  extentLBA: rhs.extentLBA,
                  extendedAttributeBlocks: rhs.extendedAttributeBlocks,
                  error: .malformedDirectoryRecord
              ) else {
            return false
        }
        return lhsExtent == rhsExtent
    }

    private struct EvidenceAccumulator {
        var efiFiles: Set<String> = []
        var interestingFiles: [String: String] = [:]
        var observedStrings: [String]
        var kernelCandidates: [String] = []
        var initrdCandidates: [String] = []
        var windowsMedia = ISOEvidenceBundle.WindowsMediaEvidence.none

        mutating func observeFile(
            _ record: DirectoryRecord,
            relativePath: String,
            bounds: VolumeBounds,
            reader: BoundedReader,
            header: Data
        ) throws {
            if record.dataLength > 0 {
                _ = try bounds.byteRange(
                    extentLBA: record.extentLBA,
                    extendedAttributeBlocks: record.extendedAttributeBlocks,
                    byteCount: record.dataLength,
                    error: .malformedDirectoryRecord
                )
            }

            let uppercased = relativePath.uppercased()
            let lowered = relativePath.lowercased()
            observeWindowsMediaPath(lowered)
            let isEFIFile = uppercased == "EFI/BOOT/BOOTX64.EFI"
                || uppercased == "EFI/BOOT/BOOTAA64.EFI"
            let isKernel = isKernelFilename(lowered)
            let isInitrd = isInitrdFilename(lowered)
            let components = lowered.split(separator: "/", omittingEmptySubsequences: false)
            let isInteresting = interestingFilenames.contains(lowered)
                || (lowered.hasSuffix("/.treeinfo") && components.count == 2)

            if record.isMultiExtent, isEFIFile || isKernel || isInitrd || isInteresting {
                throw ExtractionError.malformedDirectoryRecord
            }
            guard record.dataLength > 0 else { return }

            if isEFIFile {
                efiFiles.insert(relativePath)
            }
            if isKernel,
               kernelCandidates.count < maximumKernelCandidates,
               kernelCandidates.contains(relativePath) == false {
                kernelCandidates.append(relativePath)
            } else if isInitrd,
                      initrdCandidates.count < maximumInitrdCandidates,
                      initrdCandidates.contains(relativePath) == false {
                initrdCandidates.append(relativePath)
            }

            guard isInteresting else { return }
            guard interestingFiles[relativePath] == nil else {
                throw ExtractionError.malformedDirectoryRecord
            }
            guard interestingFiles.count < maximumInterestingFiles else {
                throw ExtractionError.resourceLimitExceeded
            }
            let prefixByteCount = min(record.dataLength, UInt64(maximumInterestingFilePrefix))
            let range = try bounds.byteRange(
                extentLBA: record.extentLBA,
                extendedAttributeBlocks: record.extendedAttributeBlocks,
                byteCount: prefixByteCount,
                error: .malformedDirectoryRecord
            )
            let prefix = try reader.read(
                offset: range.offset,
                count: range.count,
                purpose: .interestingFile,
                header: header,
                shortReadError: .malformedDirectoryRecord
            )
            interestingFiles[relativePath] = String(decoding: prefix, as: UTF8.self)

            let remainingTokenSlots = maximumObservedStrings - observedStrings.count
            if remainingTokenSlots > 0 {
                observedStrings.append(contentsOf: observedTokens(
                    in: prefix,
                    maximumCount: remainingTokenSlots
                ))
            }
        }

        private mutating func observeWindowsMediaPath(_ normalizedPath: String) {
            switch normalizedPath {
            case "sources/boot.wim":
                windowsMedia.sourcesBootWIM = true
            case "boot/bcd":
                windowsMedia.bootBCD = true
            case "boot/boot.sdi":
                windowsMedia.bootSDI = true
            case "bootmgr":
                windowsMedia.bootManager = true
            default:
                break
            }
        }
    }

    private static func isKernelFilename(_ loweredName: String) -> Bool {
        let last = loweredName.split(separator: "/").last.map(String.init) ?? loweredName
        return last.hasPrefix("vmlinuz")
            || last.hasPrefix("kernel")
            || last.hasPrefix("bzimage")
    }

    private static func isInitrdFilename(_ loweredName: String) -> Bool {
        let last = loweredName.split(separator: "/").last.map(String.init) ?? loweredName
        return last.hasPrefix("initrd")
            || last.hasPrefix("initramfs")
    }

    // MARK: - Tokens

    private static func observedTokens(
        in data: Data,
        maximumCount: Int
    ) -> [String] {
        guard maximumCount > 0 else { return [] }
        var tokens: [String] = []
        var currentBytes: [UInt8] = []
        currentBytes.reserveCapacity(65)
        var currentOverflowed = false

        func appendCurrentToken() {
            defer {
                currentBytes.removeAll(keepingCapacity: true)
                currentOverflowed = false
            }
            guard currentOverflowed == false, currentBytes.count >= 3 else { return }
            let token = String(decoding: currentBytes, as: UTF8.self)
            if isInterestingToken(token) {
                tokens.append(token)
            }
        }

        for byte in data {
            let isTokenByte = (0x30...0x39).contains(byte)
                || (0x41...0x5A).contains(byte)
                || (0x61...0x7A).contains(byte)
                || byte == 0x5F || byte == 0x2D || byte == 0x2E
                || byte == 0x2F || byte == 0x3D
            if isTokenByte {
                if currentBytes.count < 65 {
                    currentBytes.append(byte)
                } else {
                    currentOverflowed = true
                }
            } else {
                appendCurrentToken()
                if tokens.count >= maximumCount { return tokens }
            }
        }
        appendCurrentToken()
        return Array(tokens.prefix(maximumCount))
    }

    private static func isInterestingToken(_ token: String) -> Bool {
        guard token.count <= 64 else { return false }
        let lower = token.lowercased()
        return lower.contains { $0.isLetter } && lower.allSatisfy {
            $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-"
                || $0 == "." || $0 == "/" || $0 == "="
        }
    }

    // MARK: - Endianness

    private static func bothEndianUInt16(
        _ data: Data,
        offset: Int,
        error: ExtractionError
    ) throws -> UInt16 {
        guard offset >= 0, offset + 4 <= data.count else { throw error }
        let little = littleEndianUInt16(data, offset: offset)
        let big = bigEndianUInt16(data, offset: offset + 2)
        guard little == big else { throw error }
        return little
    }

    private static func bothEndianUInt32(
        _ data: Data,
        offset: Int,
        error: ExtractionError
    ) throws -> UInt32 {
        guard offset >= 0, offset + 8 <= data.count else { throw error }
        let little = littleEndianUInt32(data, offset: offset)
        let big = bigEndianUInt32(data, offset: offset + 4)
        guard little == big else { throw error }
        return little
    }

    private static func littleEndianUInt16(_ data: Data, offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= data.count else { return 0 }
        return UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func bigEndianUInt16(_ data: Data, offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= data.count else { return 0 }
        return (UInt16(data[offset]) << 8) | UInt16(data[offset + 1])
    }

    private static func littleEndianUInt32(_ data: Data, offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { return 0 }
        return UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private static func bigEndianUInt32(_ data: Data, offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { return 0 }
        return (UInt32(data[offset]) << 24)
            | (UInt32(data[offset + 1]) << 16)
            | (UInt32(data[offset + 2]) << 8)
            | UInt32(data[offset + 3])
    }
}
