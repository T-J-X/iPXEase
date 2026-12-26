import CryptoKit
import Darwin
import Foundation
import zlib

// MARK: - Compression Methods & File Attributes

public enum CabinetCompressionMethod: UInt16, Sendable, Equatable {
    case none = 0x0000
    case mszip = 0x0001
    case quantum = 0x0002
    case lzx = 0x0003
}

public struct CabinetFileAttributes: OptionSet, Sendable, Equatable {
    public let rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }

    public static let readOnly     = CabinetFileAttributes(rawValue: 0x0001)
    public static let hidden       = CabinetFileAttributes(rawValue: 0x0002)
    public static let system       = CabinetFileAttributes(rawValue: 0x0004)
    public static let archive      = CabinetFileAttributes(rawValue: 0x0020)
    public static let execute      = CabinetFileAttributes(rawValue: 0x0040)
    public static let utfName      = CabinetFileAttributes(rawValue: 0x0080)
    public static let reparsePoint = CabinetFileAttributes(rawValue: 0x0400)
}

// MARK: - Core Header & Record Models (PROJECT.md Conformance)

public struct CabinetHeader: Sendable, Equatable {
    public let signature: UInt32 // 0x4D534346 ("MSCF")
    public let cbCabinet: UInt32
    public let cFolders: UInt16
    public let cFiles: UInt16
    public let flags: UInt16
    public let setID: UInt16
    public let iCabinet: UInt16
    public let cbCFHeader: UInt16
    public let cbCFFolder: UInt8
    public let cbCFData: UInt8

    public init(
        signature: UInt32 = 0x4D534346,
        cbCabinet: UInt32,
        cFolders: UInt16,
        cFiles: UInt16,
        flags: UInt16 = 0,
        setID: UInt16 = 0,
        iCabinet: UInt16 = 0,
        cbCFHeader: UInt16 = 0,
        cbCFFolder: UInt8 = 0,
        cbCFData: UInt8 = 0
    ) {
        self.signature = signature
        self.cbCabinet = cbCabinet
        self.cFolders = cFolders
        self.cFiles = cFiles
        self.flags = flags
        self.setID = setID
        self.iCabinet = iCabinet
        self.cbCFHeader = cbCFHeader
        self.cbCFFolder = cbCFFolder
        self.cbCFData = cbCFData
    }
}

public struct CabinetFolderRecord: Sendable, Equatable {
    public let index: Int
    public let coffCabStart: UInt32
    public let cCFData: UInt16
    public let typeCompress: UInt16

    public init(index: Int, coffCabStart: UInt32, cCFData: UInt16, typeCompress: UInt16) {
        self.index = index
        self.coffCabStart = coffCabStart
        self.cCFData = cCFData
        self.typeCompress = typeCompress
    }

    public var compressionMethod: CabinetCompressionMethod? {
        CabinetCompressionMethod(rawValue: typeCompress & 0x000F)
    }
}

public struct CabinetFileRecord: Sendable, Equatable {
    public let fileName: String
    public let uncompressedSize: UInt32
    public let uoffFolderStart: UInt32
    public let iFolder: UInt16
    public let date: UInt16
    public let time: UInt16
    public let attributes: UInt16

    public init(
        fileName: String,
        uncompressedSize: UInt32,
        uoffFolderStart: UInt32,
        iFolder: UInt16,
        date: UInt16 = 0,
        time: UInt16 = 0,
        attributes: UInt16 = 0x0020
    ) {
        self.fileName = fileName
        self.uncompressedSize = uncompressedSize
        self.uoffFolderStart = uoffFolderStart
        self.iFolder = iFolder
        self.date = date
        self.time = time
        self.attributes = attributes
    }
}

public struct CabinetDataBlock: Sendable, Equatable {
    public let csum: UInt32
    public let cbData: UInt16
    public let cbUncomp: UInt16
    public let fileOffset: UInt32

    public init(csum: UInt32, cbData: UInt16, cbUncomp: UInt16, fileOffset: UInt32 = 0) {
        self.csum = csum
        self.cbData = cbData
        self.cbUncomp = cbUncomp
        self.fileOffset = fileOffset
    }
}

public struct ExtractedCabinetFile: Sendable, Equatable {
    public let fileName: String
    public let relativePath: String
    public let byteCount: Int64
    public let sha256: String

    public init(fileName: String, relativePath: String, byteCount: Int64, sha256: String) {
        self.fileName = fileName
        self.relativePath = relativePath
        self.byteCount = byteCount
        self.sha256 = sha256
    }
}

public struct CabinetExtractionQuota: Sendable, Equatable {
    public let maxSourceBytes: Int64
    public let maxExpandedBytes: Int64
    public let maxFileBytes: Int64
    public let maxFileCount: Int
    public let maxCompressionRatio: Int

    public init(
        maxSourceBytes: Int64 = 1 * 1024 * 1024 * 1024,
        maxExpandedBytes: Int64 = 4 * 1024 * 1024 * 1024,
        maxFileBytes: Int64 = 512 * 1024 * 1024,
        maxFileCount: Int = 2048,
        maxCompressionRatio: Int = 100
    ) {
        self.maxSourceBytes = maxSourceBytes
        self.maxExpandedBytes = maxExpandedBytes
        self.maxFileBytes = maxFileBytes
        self.maxFileCount = maxFileCount
        self.maxCompressionRatio = maxCompressionRatio
    }

    public static let standard = CabinetExtractionQuota()
}

// MARK: - Cabinet Errors (PROJECT.md Exact Conformance)

public enum CabinetError: Error, LocalizedError, Sendable, Equatable {
    case invalidSignature
    case unsupportedSpannedCabinet
    case unsupportedCompressionMethod(UInt16)
    case corruptHeader
    case corruptFolderRecord
    case corruptFileRecord
    case corruptDataBlock
    case checksumMismatch
    case decompressionFailed(Int32)
    case pathTraversalDetected(String)
    case quotaExceeded(String)

    public var errorDescription: String? {
        switch self {
        case .invalidSignature:
            return "Invalid cabinet signature; expected MSCF."
        case .unsupportedSpannedCabinet:
            return "Spanned multi-cabinet files are unsupported."
        case .unsupportedCompressionMethod(let m):
            return "Unsupported compression method: 0x\(String(m, radix: 16))."
        case .corruptHeader:
            return "Corrupt cabinet header."
        case .corruptFolderRecord:
            return "Corrupt folder record."
        case .corruptFileRecord:
            return "Corrupt file record."
        case .corruptDataBlock:
            return "Corrupt data block."
        case .checksumMismatch:
            return "Cabinet block checksum mismatch."
        case .decompressionFailed(let code):
            return "Decompression failed with code: \(code)."
        case .pathTraversalDetected(let path):
            return "Path traversal detected: \(path)."
        case .quotaExceeded(let reason):
            return "Decompression quota exceeded: \(reason)."
        }
    }
}

// MARK: - Longitudinal Checksum (32-bit XOR Little-Endian Reverse Remainder)

public enum CabinetChecksum {
    /// Computes the 32-bit longitudinal XOR parity check for Microsoft Cabinet structures.
    /// Follows [MS-CAB] §3.1 with little-endian reverse remainder word packing.
    public static func compute(_ data: UnsafeRawBufferPointer, seed: UInt32 = 0) -> UInt32 {
        var csum = seed
        let count = data.count
        guard count > 0, let base = data.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
            return csum
        }

        let fullWords = count / 4
        for i in 0..<fullWords {
            let offset = i * 4
            let word = UInt32(base[offset]) |
                       (UInt32(base[offset + 1]) << 8) |
                       (UInt32(base[offset + 2]) << 16) |
                       (UInt32(base[offset + 3]) << 24)
            csum ^= word
        }

        let rem = count % 4
        let remOff = fullWords * 4
        if rem == 3 {
            let word = (UInt32(base[remOff]) << 16) |
                       (UInt32(base[remOff + 1]) << 8) |
                       UInt32(base[remOff + 2])
            csum ^= word
        } else if rem == 2 {
            let word = (UInt32(base[remOff]) << 8) |
                       UInt32(base[remOff + 1])
            csum ^= word
        } else if rem == 1 {
            let word = UInt32(base[remOff])
            csum ^= word
        }

        return csum
    }

    public static func compute(data: Data, seed: UInt32 = 0) -> UInt32 {
        data.withUnsafeBytes { compute($0, seed: seed) }
    }
}

// MARK: - Path Validation & Security Hardening

public enum CabinetPathValidator {
    private static let forbiddenCharacters = CharacterSet(charactersIn: "<>\"|?*:")
    private static let dosDeviceStems: Set<String> = [
        "CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$",
        "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9",
        "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9"
    ]

    /// Normalizes and rigorously validates a relative path from a cabinet member.
    /// Throws `CabinetError.pathTraversalDetected` on any safety or format violation.
    public static func validateAndNormalize(_ rawPath: String, attributes: UInt16) throws -> String {
        // 1. Reparse point / Symlink check
        guard (attributes & 0x0400) == 0 else {
            throw CabinetError.pathTraversalDetected("Reparse point or symbolic link attribute 0x0400 is forbidden: \(rawPath)")
        }

        // 2. Replace Windows backslashes with forward slashes
        let path = rawPath.replacingOccurrences(of: "\\", with: "/")

        // 3. Non-empty check
        guard !path.isEmpty else {
            throw CabinetError.pathTraversalDetected("Path is empty")
        }

        // 4. Maximum path length constraint (<= 512 bytes UTF-8)
        guard path.utf8.count <= 512 else {
            throw CabinetError.pathTraversalDetected("Path exceeds maximum length of 512 bytes: \(path)")
        }

        // 5. Unicode Canonical Form C check
        guard path.utf8.elementsEqual(path.precomposedStringWithCanonicalMapping.utf8) else {
            throw CabinetError.pathTraversalDetected("Path is not canonical Unicode NFC: \(path)")
        }

        // 6. Absolute path, tilde, and drive letter checks
        guard !path.hasPrefix("/"), !path.hasPrefix("~") else {
            throw CabinetError.pathTraversalDetected("Absolute paths and tilde escapes are forbidden: \(path)")
        }
        guard !path.contains(":") else {
            throw CabinetError.pathTraversalDetected("Colons, NTFS alternate streams, and drive letters are forbidden: \(path)")
        }

        // 7. No control characters or null bytes
        guard !path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || $0.value == 0 }) else {
            throw CabinetError.pathTraversalDetected("Path contains control characters or null bytes: \(path)")
        }

        // 8. Component-level validation
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !components.isEmpty else {
            throw CabinetError.pathTraversalDetected("Path has no valid components: \(path)")
        }

        for compSlice in components {
            let comp = String(compSlice)

            guard !comp.isEmpty else {
                throw CabinetError.pathTraversalDetected("Empty component or consecutive slashes in path: \(path)")
            }

            guard comp.utf8.count <= 255 else {
                throw CabinetError.pathTraversalDetected("Path component exceeds 255 bytes: \(comp)")
            }

            guard comp != "." && comp != ".." else {
                throw CabinetError.pathTraversalDetected("Path traversal sequence '\(comp)' is forbidden: \(path)")
            }

            guard !comp.hasPrefix(".") else {
                throw CabinetError.pathTraversalDetected("Hidden component starting with '.' is forbidden: \(comp)")
            }

            if comp.caseInsensitiveCompare("__MACOSX") == .orderedSame ||
               comp.caseInsensitiveCompare(".DS_Store") == .orderedSame {
                throw CabinetError.pathTraversalDetected("Metadata directory forbidden: \(comp)")
            }

            guard !comp.hasSuffix(".") else {
                throw CabinetError.pathTraversalDetected("Trailing dot forbidden in component: \(comp)")
            }
            guard !comp.hasSuffix(" ") else {
                throw CabinetError.pathTraversalDetected("Trailing space forbidden in component: \(comp)")
            }

            guard !comp.unicodeScalars.contains(where: { forbiddenCharacters.contains($0) }) else {
                throw CabinetError.pathTraversalDetected("Illegal character in component: \(comp)")
            }

            let stem = (comp.split(separator: ".").first.map(String.init) ?? comp).uppercased()
            if dosDeviceStems.contains(stem) {
                throw CabinetError.pathTraversalDetected("Reserved Windows device name forbidden: \(comp)")
            }

            if stem.hasPrefix("COM") || stem.hasPrefix("LPT") {
                let suffix = stem.dropFirst(3)
                if ["¹", "²", "³"].contains(suffix) {
                    throw CabinetError.pathTraversalDetected("Reserved Windows device name variant forbidden: \(comp)")
                }
            }
        }

        return path
    }
}

// MARK: - Binary Stream Reader Helper

struct CabinetBinaryReader {
    let data: Data
    private(set) var offset: Int = 0

    init(data: Data) {
        self.data = data
    }

    var remaining: Int {
        data.count - offset
    }

    mutating func seek(to newOffset: Int) throws {
        guard newOffset >= 0, newOffset <= data.count else {
            throw CabinetError.corruptHeader
        }
        offset = newOffset
    }

    mutating func readUInt8() throws -> UInt8 {
        guard offset < data.count else { throw CabinetError.corruptHeader }
        defer { offset += 1 }
        return data[data.startIndex + offset]
    }

    mutating func readUInt16LE() throws -> UInt16 {
        guard offset + 2 <= data.count else { throw CabinetError.corruptHeader }
        let idx = data.startIndex + offset
        offset += 2
        return UInt16(data[idx]) | (UInt16(data[idx + 1]) << 8)
    }

    mutating func readUInt32LE() throws -> UInt32 {
        guard offset + 4 <= data.count else { throw CabinetError.corruptHeader }
        let idx = data.startIndex + offset
        offset += 4
        return UInt32(data[idx]) |
               (UInt32(data[idx + 1]) << 8) |
               (UInt32(data[idx + 2]) << 16) |
               (UInt32(data[idx + 3]) << 24)
    }

    mutating func readBytes(count: Int) throws -> Data {
        guard offset + count <= data.count else { throw CabinetError.corruptHeader }
        let start = data.startIndex + offset
        offset += count
        return data.subdata(in: start..<(start + count))
    }

    mutating func readNullTerminatedString(isUTF8: Bool, maxLength: Int = 4096) throws -> String {
        let start = data.startIndex + offset
        let maxEnd = min(start + maxLength, data.endIndex)
        guard let nullIndex = data[start..<maxEnd].firstIndex(of: 0) else {
            throw CabinetError.corruptFileRecord
        }
        let rawBytes = data[start..<nullIndex]
        offset += (nullIndex - start) + 1

        if isUTF8, let utf8String = String(data: rawBytes, encoding: .utf8) {
            return utf8String
        }
        if let cp1252 = String(data: rawBytes, encoding: .windowsCP1252) {
            return cp1252
        }
        if let latin1 = String(data: rawBytes, encoding: .isoLatin1) {
            return latin1
        }
        return String(decoding: rawBytes, as: UTF8.self)
    }
}

// MARK: - MSZIP Block Decompressor (Raw Deflate with Sliding Window History)

final class MSZIPBlockDecompressor {
    private var stream: z_stream
    private var historyWindow: Data
    private var isInitialized: Bool = false

    init() throws {
        self.stream = z_stream()
        self.historyWindow = Data()
        self.historyWindow.reserveCapacity(32768)

        let ret = inflateInit2_(
            &self.stream,
            -15,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard ret == Z_OK else {
            throw CabinetError.decompressionFailed(ret)
        }
        self.isInitialized = true
    }

    deinit {
        if isInitialized {
            inflateEnd(&stream)
        }
    }

    func resetFolder() {
        historyWindow.removeAll(keepingCapacity: true)
        inflateReset(&stream)
    }

    func decompressBlock(payload: Data, uncompressedSize: Int) throws -> Data {
        guard uncompressedSize <= 32768 else {
            throw CabinetError.corruptDataBlock
        }
        guard payload.count >= 2 else {
            throw CabinetError.corruptDataBlock
        }

        guard payload[payload.startIndex] == 0x43, payload[payload.startIndex + 1] == 0x4B else {
            throw CabinetError.corruptDataBlock
        }
        let deflateData = payload.dropFirst(2)

        let resetRet = inflateReset(&stream)
        guard resetRet == Z_OK else {
            throw CabinetError.decompressionFailed(resetRet)
        }

        if !historyWindow.isEmpty {
            let dict = historyWindow.suffix(32768)
            dict.withUnsafeBytes { dPtr in
                guard let base = dPtr.baseAddress?.assumingMemoryBound(to: Bytef.self) else { return }
                inflateSetDictionary(&stream, base, uInt(dPtr.count))
            }
        }

        var output = Data(count: uncompressedSize)
        var inflateRet: Int32 = Z_OK
        deflateData.withUnsafeBytes { inPtr in
            guard let inBase = inPtr.baseAddress?.assumingMemoryBound(to: Bytef.self) else { return }
            stream.next_in = UnsafeMutablePointer(mutating: inBase)
            stream.avail_in = uInt(inPtr.count)

            output.withUnsafeMutableBytes { outPtr in
                guard let outBase = outPtr.baseAddress?.assumingMemoryBound(to: Bytef.self) else { return }
                stream.next_out = outBase
                stream.avail_out = uInt(outPtr.count)
                inflateRet = inflate(&stream, Z_SYNC_FLUSH)
            }
        }

        guard inflateRet == Z_OK || inflateRet == Z_STREAM_END else {
            throw CabinetError.decompressionFailed(inflateRet)
        }

        let bytesProduced = uncompressedSize - Int(stream.avail_out)
        guard bytesProduced == uncompressedSize else {
            throw CabinetError.corruptDataBlock
        }

        historyWindow.append(output)
        if historyWindow.count > 32768 {
            historyWindow = historyWindow.suffix(32768)
        }

        return output
    }
}

// MARK: - Cabinet extraction destination

/// The caller chooses the destination. Archive members are already validated relative paths.
private final class CabinetExtractionDestination {
    private static let directoryFlags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
    private let root: Int32
    private var created: [(path: String, device: dev_t, inode: ino_t)] = []

    init(_ directory: URL) throws {
        guard directory.isFileURL else { throw POSIXError(.EINVAL) }
        // Resolve caller-selected ancestors normally (including macOS /tmp), then pin the
        // destination itself. A link at the destination or inside it must never be followed.
        var descriptor = open(directory.path, Self.directoryFlags)
        if descriptor < 0, errno == ENOENT {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            descriptor = open(directory.path, Self.directoryFlags)
        }
        guard descriptor >= 0 else { throw Self.failure() }
        root = descriptor
    }

    deinit { _ = close(root) }

    private static func failure() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    private func withParent<Result>(
        of path: String, create: Bool, _ body: (Int32, String) throws -> Result
    ) throws -> Result {
        let parts = path.split(separator: "/")
        guard let leaf = parts.last else { throw CabinetError.corruptFileRecord }
        var parent = root
        defer { if parent != root { _ = close(parent) } }
        for part in parts.dropLast() {
            let name = String(part)
            var child = openat(parent, name, Self.directoryFlags)
            if child < 0, create, errno == ENOENT {
                guard mkdirat(parent, name, 0o700) == 0 || errno == EEXIST else { throw Self.failure() }
                child = openat(parent, name, Self.directoryFlags)
            }
            guard child >= 0 else { throw Self.failure() }
            if parent != root { _ = close(parent) }
            parent = child
        }
        return try body(parent, String(leaf))
    }

    func createOutput(_ path: String) throws -> FileHandle {
        try withParent(of: path, create: true) { parent, leaf in
            let fd = openat(parent, leaf, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard fd >= 0 else { throw Self.failure() }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            var info = stat()
            guard fstat(fd, &info) == 0 else { throw Self.failure() }
            guard info.st_mode & S_IFMT == S_IFREG else { throw POSIXError(.EINVAL) }
            created.append((path, info.st_dev, info.st_ino))
            return handle
        }
    }

    func removeCreatedFiles() {
        for file in created {
            try? withParent(of: file.path, create: false) { parent, leaf in
                var info = stat()
                guard fstatat(parent, leaf, &info, AT_SYMLINK_NOFOLLOW) == 0,
                      info.st_mode & S_IFMT == S_IFREG,
                      info.st_dev == file.device, info.st_ino == file.inode else { return }
                _ = unlinkat(parent, leaf, 0)
            }
        }
    }
}

// MARK: - CabinetArchiveReader (Public Interface)

public final class CabinetArchiveReader: Sendable {
    public let header: CabinetHeader
    public let folders: [CabinetFolderRecord]
    public let files: [CabinetFileRecord]
    private let data: Data

    public init(data: Data) throws {
        self.data = data

        // Preflight archive size quota
        guard data.count <= 1 * 1024 * 1024 * 1024 else {
            throw CabinetError.quotaExceeded("Cabinet file size \(data.count) exceeds 1 GiB limit")
        }
        guard data.count >= 36 else {
            throw CabinetError.corruptHeader
        }

        // Verify MSCF signature
        guard data[data.startIndex] == 0x4D,
              data[data.startIndex + 1] == 0x53,
              data[data.startIndex + 2] == 0x43,
              data[data.startIndex + 3] == 0x46 else {
            throw CabinetError.invalidSignature
        }

        var reader = CabinetBinaryReader(data: data)
        _ = try reader.readBytes(count: 4) // Skip signature (verified)
        _ = try reader.readUInt32LE() // reserved1
        let cbCabinet = try reader.readUInt32LE()
        _ = try reader.readUInt32LE() // reserved2
        let coffFiles = try reader.readUInt32LE()
        _ = try reader.readUInt32LE() // reserved3
        _ = try reader.readUInt8() // versionMinor
        _ = try reader.readUInt8() // versionMajor
        let cFolders = try reader.readUInt16LE()
        let cFiles = try reader.readUInt16LE()
        let flags = try reader.readUInt16LE()
        let setID = try reader.readUInt16LE()
        let iCabinet = try reader.readUInt16LE()

        // Check spanned cabinet prohibition
        if (flags & 0x0001) != 0 || (flags & 0x0002) != 0 || iCabinet != 0 {
            throw CabinetError.unsupportedSpannedCabinet
        }
        guard cFolders > 0, cFiles > 0 else {
            throw CabinetError.corruptHeader
        }
        guard cFiles <= 2048 else {
            throw CabinetError.quotaExceeded("Cabinet file count \(cFiles) exceeds quota limit 2048")
        }

        // Optional reserve sizes
        var cbCFHeader: UInt16 = 0
        var cbCFFolder: UInt8 = 0
        var cbCFData: UInt8 = 0
        if (flags & 0x0004) != 0 {
            cbCFHeader = try reader.readUInt16LE()
            cbCFFolder = try reader.readUInt8()
            cbCFData = try reader.readUInt8()
            if cbCFHeader > 0 {
                _ = try reader.readBytes(count: Int(cbCFHeader))
            }
        }

        self.header = CabinetHeader(
            signature: 0x4D534346,
            cbCabinet: cbCabinet,
            cFolders: cFolders,
            cFiles: cFiles,
            flags: flags,
            setID: setID,
            iCabinet: iCabinet,
            cbCFHeader: cbCFHeader,
            cbCFFolder: cbCFFolder,
            cbCFData: cbCFData
        )

        // Parse CFFOLDER records
        var parsedFolders: [CabinetFolderRecord] = []
        for fIdx in 0..<Int(cFolders) {
            let coffCabStart = try reader.readUInt32LE()
            let cCFData = try reader.readUInt16LE()
            let typeCompress = try reader.readUInt16LE()
            if cbCFFolder > 0 {
                _ = try reader.readBytes(count: Int(cbCFFolder))
            }

            let compType = typeCompress & 0x000F
            if compType != 0x0000 && compType != 0x0001 {
                throw CabinetError.unsupportedCompressionMethod(typeCompress)
            }

            parsedFolders.append(CabinetFolderRecord(
                index: fIdx,
                coffCabStart: coffCabStart,
                cCFData: cCFData,
                typeCompress: typeCompress
            ))
        }
        self.folders = parsedFolders

        // Parse CFFILE records
        try reader.seek(to: Int(coffFiles))
        var parsedFiles: [CabinetFileRecord] = []
        var seenLowerPaths = Set<String>()
        var lowerDirectoryPaths = Set<String>()
        var totalExpandedBytes: Int64 = 0

        for _ in 0..<Int(cFiles) {
            let cbFile = try reader.readUInt32LE()
            let uoffFolderStart = try reader.readUInt32LE()
            let iFolder = try reader.readUInt16LE()
            let date = try reader.readUInt16LE()
            let time = try reader.readUInt16LE()
            let attribs = try reader.readUInt16LE()

            if iFolder >= 0xFFFD {
                throw CabinetError.unsupportedSpannedCabinet
            }
            guard Int(iFolder) < Int(cFolders) else {
                throw CabinetError.corruptFileRecord
            }

            let isUTF8 = (attribs & 0x0080) != 0
            let rawFileName = try reader.readNullTerminatedString(isUTF8: isUTF8)
            let normalizedPath = try CabinetPathValidator.validateAndNormalize(rawFileName, attributes: attribs)

            // Quota preflight checks per file
            guard cbFile <= 512 * 1024 * 1024 else {
                throw CabinetError.quotaExceeded("Single file \(normalizedPath) size \(cbFile) exceeds 512 MiB")
            }
            totalExpandedBytes += Int64(cbFile)
            guard totalExpandedBytes <= 4 * 1024 * 1024 * 1024 else {
                throw CabinetError.quotaExceeded("Total uncompressed size exceeds 4 GiB quota")
            }

            // Case-folding collision check
            let lowerPath = normalizedPath.lowercased()
            guard seenLowerPaths.insert(lowerPath).inserted else {
                throw CabinetError.pathTraversalDetected("Case-folding collision: \(normalizedPath)")
            }

            // Compare directory prefixes using the same case-insensitive keys as file names.
            if lowerDirectoryPaths.contains(lowerPath) {
                throw CabinetError.pathTraversalDetected("File name collides with directory: \(normalizedPath)")
            }

            // Split path components and ensure ancestors are directories, not files
            let parts = normalizedPath.split(separator: "/")
            if parts.count > 1 {
                var prefix = ""
                for part in parts.dropLast() {
                    if !prefix.isEmpty { prefix += "/" }
                    prefix += part
                    let lowerPrefix = prefix.lowercased()
                    if seenLowerPaths.contains(lowerPrefix) {
                        throw CabinetError.pathTraversalDetected("Directory collides with existing file: \(prefix)")
                    }
                    lowerDirectoryPaths.insert(lowerPrefix)
                }
            }

            parsedFiles.append(CabinetFileRecord(
                fileName: normalizedPath,
                uncompressedSize: cbFile,
                uoffFolderStart: uoffFolderStart,
                iFolder: iFolder,
                date: date,
                time: time,
                attributes: attribs
            ))
        }
        self.files = parsedFiles
    }

    public convenience init(contentsOf url: URL) throws {
        let mappedData = try Data(contentsOf: url, options: .mappedIfSafe)
        try self.init(data: mappedData)
    }

    /// Streams one data block at a time, retaining per-file metadata and the MSZIP window.
    public func extract(
        to destinationDirectory: URL,
        quota: CabinetExtractionQuota = .standard
    ) throws -> [ExtractedCabinetFile] {
        guard Int64(data.count) <= quota.maxSourceBytes else {
            throw CabinetError.quotaExceeded("Cabinet size \(data.count) exceeds maximum source quota \(quota.maxSourceBytes)")
        }
        guard files.count <= quota.maxFileCount else {
            throw CabinetError.quotaExceeded("File count \(files.count) exceeds maximum files quota \(quota.maxFileCount)")
        }

        var totalExpanded: Int64 = 0
        for f in files {
            guard Int64(f.uncompressedSize) <= quota.maxFileBytes else {
                throw CabinetError.quotaExceeded("File \(f.fileName) size \(f.uncompressedSize) exceeds max file quota \(quota.maxFileBytes)")
            }
            totalExpanded += Int64(f.uncompressedSize)
        }
        guard totalExpanded <= quota.maxExpandedBytes else {
            throw CabinetError.quotaExceeded("Total expanded size \(totalExpanded) exceeds quota \(quota.maxExpandedBytes)")
        }
        // Compare the exact ratio without multiplying a caller-supplied Int
        // by the archive size. The validated header guarantees a nonempty input.
        let (whole, remainder) = totalExpanded.quotientAndRemainder(dividingBy: Int64(data.count))
        let minimumRatio = whole + (remainder == 0 ? 0 : 1)
        guard minimumRatio <= Int64(quota.maxCompressionRatio) else {
            throw CabinetError.quotaExceeded("Decompression ratio exceeds quota ratio \(quota.maxCompressionRatio):1")
        }

        let destination = try CabinetExtractionDestination(destinationDirectory)
        var openHandles: [String: FileHandle] = [:]
        var fileHashers: [String: SHA256] = [:]
        var fileBytesWritten: [String: Int64] = [:]
        var completedFiles: [String: ExtractedCabinetFile] = [:]

        func cleanupOnError() {
            for (_, handle) in openHandles {
                try? handle.close()
            }
            openHandles.removeAll()
            destination.removeCreatedFiles()
        }

        do {
            let filesByFolder = Dictionary(grouping: files, by: \.iFolder)
            for folder in folders {
                let folderFiles = filesByFolder[UInt16(folder.index)] ?? []

                // Zero-byte files handled up front
                for file in folderFiles where file.uncompressedSize == 0 {
                    try destination.createOutput(file.fileName).close()
                    let emptySHA = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
                    completedFiles[file.fileName] = ExtractedCabinetFile(
                        fileName: file.fileName,
                        relativePath: file.fileName,
                        byteCount: 0,
                        sha256: emptySHA
                    )
                }

                var decompressor: MSZIPBlockDecompressor?
                if folder.compressionMethod == .mszip {
                    decompressor = try MSZIPBlockDecompressor()
                }

                // Process each record when its first block arrives. Several records
                // can share a block, and a long file can outlive shorter ones.
                // Results below still follow the original file table order.
                var pending = folderFiles.filter { $0.uncompressedSize > 0 }
                    .sorted { $0.uoffFolderStart < $1.uoffFolderStart }[...]
                var active: [CabinetFileRecord] = []
                var blockOffset = Int(folder.coffCabStart)
                var folderCursor: UInt64 = 0

                for _ in 0..<Int(folder.cCFData) {
                    guard blockOffset + 8 + Int(header.cbCFData) <= data.count else {
                        throw CabinetError.corruptDataBlock
                    }
                    let csum = UInt32(data[data.startIndex + blockOffset]) |
                               (UInt32(data[data.startIndex + blockOffset + 1]) << 8) |
                               (UInt32(data[data.startIndex + blockOffset + 2]) << 16) |
                               (UInt32(data[data.startIndex + blockOffset + 3]) << 24)
                    let cbData = UInt16(data[data.startIndex + blockOffset + 4]) |
                                 (UInt16(data[data.startIndex + blockOffset + 5]) << 8)
                    let cbUncomp = UInt16(data[data.startIndex + blockOffset + 6]) |
                                   (UInt16(data[data.startIndex + blockOffset + 7]) << 8)
                    guard cbUncomp <= 32768 else {
                        throw CabinetError.corruptDataBlock
                    }

                    let payloadOffset = blockOffset + 8 + Int(header.cbCFData)
                    guard payloadOffset + Int(cbData) <= data.count else {
                        throw CabinetError.corruptDataBlock
                    }

                    // Checksum verification
                    if csum != 0 {
                        let csumDataStart = blockOffset + 4
                        let csumDataEnd = payloadOffset + Int(cbData)
                        let checkData = data.subdata(in: (data.startIndex + csumDataStart)..<(data.startIndex + csumDataEnd))
                        let computed = checkData.withUnsafeBytes { CabinetChecksum.compute($0) }
                        guard computed == csum else {
                            throw CabinetError.checksumMismatch
                        }
                    }

                    let payload = data.subdata(in: (data.startIndex + payloadOffset)..<(data.startIndex + payloadOffset + Int(cbData)))

                    let uncompressedBlock: Data
                    switch folder.compressionMethod {
                    case .some(.none):
                        guard cbData == cbUncomp else { throw CabinetError.corruptDataBlock }
                        uncompressedBlock = payload
                    case .some(.mszip):
                        guard let decomp = decompressor else { throw CabinetError.corruptDataBlock }
                        uncompressedBlock = try decomp.decompressBlock(payload: payload, uncompressedSize: Int(cbUncomp))
                    case .some(.quantum), .some(.lzx), nil:
                        throw CabinetError.unsupportedCompressionMethod(folder.typeCompress)
                    }

                    let blockStart = folderCursor
                    let blockEnd = folderCursor + UInt64(cbUncomp)

                    active.removeAll { UInt64($0.uoffFolderStart) + UInt64($0.uncompressedSize) <= blockStart }
                    while let next = pending.first, UInt64(next.uoffFolderStart) < blockEnd {
                        active.append(pending.removeFirst())
                    }
                    for file in active {
                        let fileStart = UInt64(file.uoffFolderStart)
                        let fileEnd = fileStart + UInt64(file.uncompressedSize)

                        if fileStart < blockEnd && fileEnd > blockStart {
                            let sliceStart = max(fileStart, blockStart)
                            let sliceEnd = min(fileEnd, blockEnd)
                            let localOffset = Int(sliceStart - blockStart)
                            let sliceLength = Int(sliceEnd - sliceStart)

                            let slice = uncompressedBlock.subdata(in: localOffset..<(localOffset + sliceLength))

                            let handle: FileHandle
                            if let h = openHandles[file.fileName] {
                                handle = h
                            } else {
                                let newHandle = try destination.createOutput(file.fileName)
                                openHandles[file.fileName] = newHandle
                                fileHashers[file.fileName] = SHA256()
                                fileBytesWritten[file.fileName] = 0
                                handle = newHandle
                            }

                            try handle.write(contentsOf: slice)
                            fileHashers[file.fileName]?.update(data: slice)
                            let currentWritten = (fileBytesWritten[file.fileName] ?? 0) + Int64(sliceLength)
                            fileBytesWritten[file.fileName] = currentWritten

                            guard currentWritten <= Int64(file.uncompressedSize) else {
                                throw CabinetError.corruptFileRecord
                            }

                            if currentWritten == Int64(file.uncompressedSize) {
                                try handle.close()
                                openHandles.removeValue(forKey: file.fileName)
                                let hashString = (fileHashers.removeValue(forKey: file.fileName) ?? SHA256())
                                    .finalize()
                                    .map { String(format: "%02x", $0) }
                                    .joined()
                                completedFiles[file.fileName] = ExtractedCabinetFile(
                                    fileName: file.fileName,
                                    relativePath: file.fileName,
                                    byteCount: currentWritten,
                                    sha256: hashString
                                )
                            }
                        }
                    }

                    folderCursor += UInt64(cbUncomp)
                    blockOffset = payloadOffset + Int(cbData)
                }
            }

            var result: [ExtractedCabinetFile] = []
            for file in files {
                guard let completed = completedFiles[file.fileName], completed.byteCount == Int64(file.uncompressedSize) else {
                    throw CabinetError.corruptFileRecord
                }
                result.append(completed)
            }
            return result
        } catch {
            cleanupOnError()
            throw error
        }
    }
}
