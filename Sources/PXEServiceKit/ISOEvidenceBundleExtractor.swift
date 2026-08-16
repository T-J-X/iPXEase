import Darwin
import Foundation
import PXECore

/// Deterministic, bounded ISO evidence extraction (design 13c). Reads only
/// the ISO9660 header region - the volume descriptors, the El Torito boot
/// catalogue, the path table, the root directory records, and a bounded
/// prefix of the interesting files - and never hashes or copies the ISO
/// payload. The output is the evidence bundle handed to the on-device model;
/// the parser stays the fact boundary (firmware detection is deterministic).
public enum ISOEvidenceBundleExtractor {
    public static let sectorSize = 2_048
    public static let primaryVolumeDescriptorSector = 16
    public static let maximumHeaderBytes = 128 * 1_024
    public static let maximumPathTableBytes = 64 * 1_024
    public static let maximumInterestingFilePrefix = 4 * 1_024
    public static let maximumObservedStrings = 64

    public enum ExtractionError: Error, Equatable {
        case unreadable
        case truncatedHeader
        case notISO9660
        case malformedVolumeDescriptor
        case malformedBootCatalogue
        case malformedPathTable
        case malformedDirectoryRecord
    }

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
        guard byteCount >= sectorSize * 17 else { throw ExtractionError.unreadable }
        let header = try read(handle, offset: 0, count: min(Int(byteCount), maximumHeaderBytes))
        guard header.count >= sectorSize * 17 else { throw ExtractionError.truncatedHeader }

        let pvd = try primaryVolumeDescriptor(in: header)
        let volumeLabel = volumeIdentifier(from: pvd)
        let pathTable = try pathTable(in: header, pvd: pvd)
        let rootExtent = pathTable.first?.extentLBA ?? 0
        print("PROBE-EXTRACTOR pathTableCount=\(pathTable.count) rootExtent=\(rootExtent)")
        let rootDirectory = try directoryRecords(in: header, at: rootExtent)
        print("PROBE-EXTRACTOR rootRecords=\(rootDirectory.map { $0.identifier + (":dir" + ($0.isDirectory ? "y":"n")) })")

        var efiFiles: [String] = []
        var interestingFiles: [String: String] = [:]
        var observedStrings = observedTokens(in: header)
        var kernelCandidates: [String] = []
        var initrdCandidates: [String] = []
        try scanDirectoryTree(
            header: header,
            pathTable: pathTable,
            rootDirectory: rootDirectory,
            handle: handle,
            byteCount: byteCount,
            efiFiles: &efiFiles,
            interestingFiles: &interestingFiles,
            observedStrings: &observedStrings,
            kernelCandidates: &kernelCandidates,
            initrdCandidates: &initrdCandidates
        )
        observedStrings = Array(observedStrings.prefix(maximumObservedStrings))

        return ISOEvidenceBundle(
            filename: filename,
            volumeLabel: volumeLabel,
            iso9660: true,
            elTorito: elToritoEvidence(in: header),
            efiFiles: efiFiles.sorted(),
            interestingFiles: interestingFiles,
            observedStrings: observedStrings,
            kernelCandidates: kernelCandidates,
            initrdCandidates: initrdCandidates
        )
    }

    // MARK: - Bounded reads

    private static func read(
        _ handle: FileHandle,
        offset: UInt64,
        count: Int
    ) throws -> Data {
        try handle.seek(toOffset: offset)
        let data = try handle.read(upToCount: count) ?? Data()
        return data
    }

    private static func read(
        _ handle: FileHandle,
        atExtent sector: UInt32,
        byteCount: Int64,
        fileByteCount: Int64
    ) throws -> Data {
        let offset = UInt64(sector) * UInt64(sectorSize)
        guard offset < UInt64(fileByteCount) else { return Data() }
        let remaining = Int(min(Int64(byteCount), fileByteCount - Int64(offset)))
        guard remaining > 0 else { return Data() }
        return try read(handle, offset: offset, count: remaining)
    }

    // MARK: - Volume descriptors

    private static func primaryVolumeDescriptor(in header: Data) throws -> Data {
        guard header.count >= sectorSize * 17 else { throw ExtractionError.truncatedHeader }
        for sector in 16...40 {
            let offset = sector * sectorSize
            guard offset + sectorSize <= header.count else { break }
            let descriptor = header[offset..<(offset + sectorSize)]
            let type = descriptor[descriptor.startIndex]
            let identifier = descriptor[
                (descriptor.startIndex + 1)..<(descriptor.startIndex + 6)
            ]
            if type == 1, identifier == Data("CD001".utf8) {
                return Data(descriptor)
            }
            if type == 255 { break }
        }
        throw ExtractionError.notISO9660
    }

    private static func trimmedASCII(_ data: Data) -> String {
        // ISO9660 text fields are space- or NUL-padded; trim the trailing
        // padding while preserving internal spaces and the volume semantics.
        var bytes = Array(data)
        while let last = bytes.last, last == 0x20 || last == 0x00 {
            bytes.removeLast()
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func volumeIdentifier(from pvd: Data) -> String {
        let start = 40
        return trimmedASCII(pvd[start..<(start + 32)])
    }

    // MARK: - El Torito

    private static func bootRecordDescriptor(in header: Data) -> Data? {
        guard header.count >= sectorSize * 17 else { return nil }
        for sector in 16...40 {
            let offset = sector * sectorSize
            guard offset + sectorSize <= header.count else { break }
            let descriptor = header[offset..<(offset + sectorSize)]
            let type = descriptor[descriptor.startIndex]
            let identifier = descriptor[
                (descriptor.startIndex + 1)..<(descriptor.startIndex + 6)
            ]
            let systemIdentifierText = trimmedASCII(
                descriptor[(descriptor.startIndex + 7)..<(descriptor.startIndex + 39)]
            )
            if type == 0,
               identifier == Data("CD001".utf8),
               systemIdentifierText == "EL TORITO SPECIFICATION" {
                return Data(descriptor)
            }
        }
        return nil
    }

    private static func elToritoEvidence(in header: Data) -> ISOEvidenceBundle.ElToritoEvidence {
        guard let bootRecord = bootRecordDescriptor(in: header) else {
            return ISOEvidenceBundle.ElToritoEvidence(bios: false, uefi: false)
        }
        // Boot catalogue pointer: bytes 71..<74, little endian LBA.
        let catalogueLBA = UInt32(bootRecord[71])
            | (UInt32(bootRecord[72]) << 8)
            | (UInt32(bootRecord[73]) << 16)
        let catalogueOffset = Int(catalogueLBA) * sectorSize
        guard catalogueOffset + sectorSize <= header.count else {
            return ISOEvidenceBundle.ElToritoEvidence(bios: false, uefi: false)
        }
        let catalogue = header[catalogueOffset..<(catalogueOffset + sectorSize)]
        guard catalogue[catalogue.startIndex] == 0x01 else {
            return ISOEvidenceBundle.ElToritoEvidence(bios: false, uefi: false)
        }
        var bios = false
        var uefi = false
        var offset = catalogue.startIndex + 32
        while offset + 32 <= catalogue.endIndex {
            let headerByte = catalogue[offset]
            let platform = catalogue[offset + 1]
            guard headerByte == 0x90 || headerByte == 0x91 else { break }
            if platform == 0x00 || platform == 0x88 { bios = true }
            if platform == 0xEF { uefi = true }
            let entries = Int(catalogue[offset + 2]) | (Int(catalogue[offset + 3]) << 8)
            guard entries > 0 else { break }
            offset += 32 * max(entries, 1)
        }
        return ISOEvidenceBundle.ElToritoEvidence(bios: bios, uefi: uefi)
    }

    // MARK: - Path table

    private struct PathTableRecord {
        let name: String
        let extentLBA: UInt32
        let parentNumber: UInt16
    }

    private static func pathTable(in header: Data, pvd: Data) throws -> [PathTableRecord] {
        let sizeBytes = littleEndianUInt16(pvd, offset: 156)
        let location = littleEndianUInt32(pvd, offset: 158)
        guard sizeBytes > 0 else { return [] }
        let offset = Int(location) * sectorSize
        let available = header.count - offset
        guard available > 0 else { throw ExtractionError.malformedPathTable }
        let length = min(Int(sizeBytes), available, maximumPathTableBytes)
        var records: [PathTableRecord] = []
        var cursor = offset
        let end = offset + length
        while cursor + 10 <= end {
            let nameLength = Int(header[cursor])
            guard nameLength > 0 else { break }
            let nameStart = cursor + 6
            let nameEnd = nameStart + nameLength
            guard nameEnd <= end else { break }
            let name = String(decoding: header[nameStart..<nameEnd], as: UTF8.self)
            let extent = littleEndianUInt32(header, offset: cursor + 2)
            let parent = littleEndianUInt16(header, offset: cursor + 4)
            records.append(PathTableRecord(name: name, extentLBA: extent, parentNumber: parent))
            cursor = nameEnd + ((nameLength + 1) % 2)
        }
        return records
    }

    // MARK: - Directory records

    private struct DirectoryRecord {
        let identifier: String
        let extentLBA: UInt32
        let dataLength: Int64
        let isDirectory: Bool
    }

    private static func directoryRecords(
        in header: Data,
        at extent: UInt32
    ) throws -> [DirectoryRecord] {
        let offset = Int(extent) * sectorSize
        guard offset + sectorSize <= header.count else { return [] }
        var records: [DirectoryRecord] = []
        var cursor = offset
        while cursor + 33 <= header.count {
            let recordLength = Int(header[cursor])
            guard recordLength > 0 else { break }
            guard recordLength >= 33 else { throw ExtractionError.malformedDirectoryRecord }
            let identifierLength = Int(header[cursor + 32])
            let identifierStart = cursor + 33
            let identifierEnd = identifierStart + identifierLength
            guard identifierEnd <= header.count else { break }
            var identifier = String(decoding: header[identifierStart..<identifierEnd], as: UTF8.self)
            if let separator = identifier.firstIndex(of: ";") {
                identifier = String(identifier[..<separator])
            }
            let extent = littleEndianUInt32(header, offset: cursor + 2)
            let dataLength = littleEndianUInt32(header, offset: cursor + 10)
            let flags = header[cursor + 25]
            records.append(DirectoryRecord(
                identifier: identifier,
                extentLBA: extent,
                dataLength: Int64(dataLength),
                isDirectory: flags & 0x02 != 0
            ))
            cursor += recordLength
        }
        return records
    }

    // MARK: - Tree scan

    private static func scanDirectoryTree(
        header: Data,
        pathTable: [PathTableRecord],
        rootDirectory: [DirectoryRecord],
        handle: FileHandle,
        byteCount: Int64,
        efiFiles: inout [String],
        interestingFiles: inout [String: String],
        observedStrings: inout [String],
        kernelCandidates: inout [String],
        initrdCandidates: inout [String]
    ) throws {
        // Directory records in the root's first sector carry the root children;
        // deeper directories resolve through the path table's extents.
        var visitedDirectories: Set<UInt32> = []
        var queue: [(UInt32, String)] = []
        for record in rootDirectory where record.isDirectory {
            let name = record.identifier == "\u{1}" ? "" : record.identifier
            queue.append((record.extentLBA, name))
        }
        while let (extent, path) = queue.popLast() {
            guard visitedDirectories.insert(extent).inserted else { continue }
            let records = try directoryRecords(in: header, at: extent)
            for record in records {
                if record.isDirectory {
                    queue.append((record.extentLBA, path.isEmpty ? record.identifier : "\(path)/\(record.identifier)"))
                    continue
                }
                let relative = path.isEmpty ? record.identifier : "\(path)/\(record.identifier)"
                if relative.uppercased() == "EFI/BOOT/BOOTX64.EFI"
                    || relative.uppercased() == "EFI/BOOT/BOOTAA64.EFI" {
                    efiFiles.append(relative)
                }
                let lowered = relative.lowercased()
                if kernelCandidates.count < 8, isKernelFilename(lowered) {
                    kernelCandidates.append(relative)
                } else if initrdCandidates.count < 8, isInitrdFilename(lowered) {
                    initrdCandidates.append(relative)
                }
                if interestingFilenames.contains(relative)
                    || interestingFilenames.contains(lowered)
                    || (relative.hasSuffix(".treeinfo") && relative.split(separator: "/").count == 2) {
                    let prefix = try read(
                        handle,
                        atExtent: record.extentLBA,
                        byteCount: Int64(maximumInterestingFilePrefix),
                        fileByteCount: byteCount
                    )
                    if !prefix.isEmpty {
                        interestingFiles[relative] = String(decoding: prefix, as: UTF8.self)
                        observedStrings.append(contentsOf: observedTokens(in: prefix))
                    }
                }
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

    private static func observedTokens(in data: Data) -> [String] {
        var tokens: [String] = []
        var current = ""
        for byte in data {
            let isTokenByte = (0x30...0x39).contains(byte) // 0-9
                || (0x41...0x5A).contains(byte) // A-Z
                || (0x61...0x7A).contains(byte) // a-z
                || byte == 0x5F || byte == 0x2D || byte == 0x2E || byte == 0x2F || byte == 0x3D // _ - . / =
            if isTokenByte {
                current.append(Character(UnicodeScalar(byte)))
            } else {
                if current.count >= 3, isInterestingToken(current) {
                    tokens.append(current)
                }
                current = ""
            }
        }
        if current.count >= 3, isInterestingToken(current) {
            tokens.append(current)
        }
        return tokens
    }

    private static func isInterestingToken(_ token: String) -> Bool {
        // Keep compact alphanumeric tokens (paths, labels, markers) and drop
        // long prose runs that are not useful classification evidence.
        guard token.count <= 64 else { return false }
        let lower = token.lowercased()
        return lower.contains { $0.isLetter } && lower.allSatisfy {
            $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" || $0 == "." || $0 == "/" || $0 == "="
        }
    }

    // MARK: - Endianness

    private static func littleEndianUInt16(_ data: Data, offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= data.count else { return 0 }
        return UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func littleEndianUInt32(_ data: Data, offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { return 0 }
        return UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }
}
