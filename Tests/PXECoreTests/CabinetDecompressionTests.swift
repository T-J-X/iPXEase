import CryptoKit
import Foundation
@testable import PXECore
import Testing
import zlib

// MARK: - Synthetic Cabinet Test Utilities

enum CabinetTestCompression: Sendable {
    case none
    case mszip
}

struct SyntheticTestFile: Sendable {
    let relativePath: String
    let data: Data
    let attributes: UInt16
    let date: UInt16
    let time: UInt16
    let customFolderIndex: UInt16?

    init(
        relativePath: String,
        data: Data,
        attributes: UInt16 = 0x0020,
        date: UInt16 = 0x54AC,
        time: UInt16 = 0x6000,
        customFolderIndex: UInt16? = nil
    ) {
        self.relativePath = relativePath
        self.data = data
        self.attributes = attributes
        self.date = date
        self.time = time
        self.customFolderIndex = customFolderIndex
    }
}

struct SyntheticFolderDefinition: Sendable {
    var compression: CabinetTestCompression
    var customCompressionCode: UInt16?
    var files: [SyntheticTestFile]
}

final class SyntheticCabinetBuilder: @unchecked Sendable {
    var folders: [SyntheticFolderDefinition] = []
    var customBlockSize: Int = 32768
    var setID: UInt16 = 0x1234
    var iCabinet: UInt16 = 0
    var flags: UInt16 = 0

    // Fault injection hooks
    var corruptSignature: Bool = false
    var corruptChecksum: Bool = false
    var corruptCKPrefix: Bool = false
    var corruptDeflateStream: Bool = false
    var bypassChecksumCalculation: Bool = false
    var customFileOffsets: [String: UInt32] = [:]
    var reserveLengths: (header: UInt16, folder: UInt8, data: UInt8)? = nil

    init() {}

    func addFile(
        path: String,
        content: Data,
        attributes: UInt16 = 0x0020,
        folderIndex: Int = 0,
        compression: CabinetTestCompression = .mszip,
        customCompressionCode: UInt16? = nil,
        customFileFolderIndex: UInt16? = nil
    ) {
        while folders.count <= folderIndex {
            folders.append(SyntheticFolderDefinition(
                compression: compression,
                customCompressionCode: customCompressionCode,
                files: []
            ))
        }
        folders[folderIndex].compression = compression
        if let code = customCompressionCode {
            folders[folderIndex].customCompressionCode = code
        }
        folders[folderIndex].files.append(SyntheticTestFile(
            relativePath: path,
            data: content,
            attributes: attributes,
            customFolderIndex: customFileFolderIndex
        ))
    }

    func build() throws -> Data {
        if folders.isEmpty {
            folders.append(SyntheticFolderDefinition(compression: .mszip, customCompressionCode: nil, files: []))
        }

        var output = Data()

        // 1. Process folders & partition into CFDATA blocks
        struct EncodedBlock {
            let csum: UInt32
            let cbData: UInt16
            let cbUncomp: UInt16
            let payload: Data
        }

        struct EncodedFolder {
            let compressionCode: UInt16
            let blocks: [EncodedBlock]
            let fileRecords: [(file: SyntheticTestFile, uoff: UInt32, iFolder: UInt16)]
        }

        var encodedFolders: [EncodedFolder] = []

        for (folderIdx, folderDef) in folders.enumerated() {
            var folderPayload = Data()
            var fileRecords: [(file: SyntheticTestFile, uoff: UInt32, iFolder: UInt16)] = []

            for file in folderDef.files {
                let uoff = customFileOffsets[file.relativePath] ?? UInt32(folderPayload.count)
                let actualIFolder = file.customFolderIndex ?? UInt16(folderIdx)
                fileRecords.append((file: file, uoff: uoff, iFolder: actualIFolder))
                folderPayload.append(file.data)
            }

            // Partition into blocks
            var rawBlocks: [Data] = []
            var offset = 0
            while offset < folderPayload.count {
                let length = min(customBlockSize, folderPayload.count - offset)
                rawBlocks.append(folderPayload.subdata(in: offset..<(offset + length)))
                offset += length
            }
            if rawBlocks.isEmpty && folderDef.files.isEmpty {
                // Empty folder
            }

            var encodedBlocks: [EncodedBlock] = []
            var historyBuffer = Data()

            for (bIdx, uncompressedBlock) in rawBlocks.enumerated() {
                let cbUncomp = UInt16(uncompressedBlock.count)
                var blockPayload = Data()

                switch folderDef.compression {
                case .none:
                    blockPayload = uncompressedBlock
                case .mszip:
                    if corruptCKPrefix && bIdx == 0 {
                        blockPayload.append(contentsOf: [0x00, 0x00])
                    } else {
                        blockPayload.append(contentsOf: [0x43, 0x4B]) // 'C', 'K'
                    }

                    if corruptDeflateStream && bIdx == 0 {
                        blockPayload.append(contentsOf: [0xFF, 0xFF, 0xFF, 0xFF])
                    } else {
                        let deflated = try deflateRaw(uncompressedBlock, dictionary: historyBuffer)
                        blockPayload.append(deflated)
                    }

                    historyBuffer.append(uncompressedBlock)
                    if historyBuffer.count > 32768 {
                        historyBuffer = historyBuffer.suffix(32768)
                    }
                }

                let cbData = UInt16(blockPayload.count)

                // Compute longitudinal checksum
                var csum: UInt32 = 0
                if !bypassChecksumCalculation {
                    var csumHeader = Data()
                    csumHeader.append(contentsOf: withUnsafeBytes(of: cbData.littleEndian, Array.init))
                    csumHeader.append(contentsOf: withUnsafeBytes(of: cbUncomp.littleEndian, Array.init))
                    if let r = reserveLengths, r.data > 0 {
                        csumHeader.append(Data(repeating: 0xCC, count: Int(r.data)))
                    }
                    csum = CabinetChecksum.compute(data: csumHeader + blockPayload)
                    if corruptChecksum && bIdx == 0 {
                        csum ^= 0xDEADBEEF
                    }
                }

                encodedBlocks.append(EncodedBlock(csum: csum, cbData: cbData, cbUncomp: cbUncomp, payload: blockPayload))
            }

            let typeCompress: UInt16 = folderDef.customCompressionCode ?? ((folderDef.compression == .mszip) ? 0x0001 : 0x0000)
            encodedFolders.append(EncodedFolder(
                compressionCode: typeCompress,
                blocks: encodedBlocks,
                fileRecords: fileRecords
            ))
        }

        // 2. Compute table offsets and sizes
        var reserveFlags: UInt16 = 0
        var headerReserveBytes = 0
        var folderReserveBytes = 0
        var dataReserveBytes = 0
        if let r = reserveLengths {
            reserveFlags = 0x0004
            headerReserveBytes = Int(r.header)
            folderReserveBytes = Int(r.folder)
            dataReserveBytes = Int(r.data)
        }

        let headerSize = 36 + (reserveFlags != 0 ? (4 + headerReserveBytes) : 0)
        let cFolders = UInt16(encodedFolders.count)
        let folderRecordsSize = Int(cFolders) * (8 + folderReserveBytes)
        let coffFiles = UInt32(headerSize + folderRecordsSize)

        var totalFileRecordsSize = 0
        var allFileRecords: [(file: SyntheticTestFile, uoff: UInt32, iFolder: UInt16)] = []
        for f in encodedFolders {
            for rec in f.fileRecords {
                allFileRecords.append(rec)
                totalFileRecordsSize += 16 + rec.file.relativePath.utf8.count + 1
            }
        }
        let cFiles = UInt16(allFileRecords.count)

        var coffCabCurrent = coffFiles + UInt32(totalFileRecordsSize)
        var folderDataOffsets: [UInt32] = []
        for f in encodedFolders {
            folderDataOffsets.append(coffCabCurrent)
            for b in f.blocks {
                coffCabCurrent += 8 + UInt32(dataReserveBytes) + UInt32(b.cbData)
            }
        }
        let cbCabinet = coffCabCurrent

        // 3. Write CFHEADER
        if corruptSignature {
            output.append(contentsOf: [0x4D, 0x53, 0x43, 0x58]) // "MSCX"
        } else {
            output.append(contentsOf: [0x4D, 0x53, 0x43, 0x46]) // "MSCF"
        }
        output.append(contentsOf: withUnsafeBytes(of: UInt32(0).littleEndian, Array.init))
        output.append(contentsOf: withUnsafeBytes(of: cbCabinet.littleEndian, Array.init))
        output.append(contentsOf: withUnsafeBytes(of: UInt32(0).littleEndian, Array.init))
        output.append(contentsOf: withUnsafeBytes(of: coffFiles.littleEndian, Array.init))
        output.append(contentsOf: withUnsafeBytes(of: UInt32(0).littleEndian, Array.init))
        output.append(contentsOf: [3, 1]) // versionMinor=3, versionMajor=1
        output.append(contentsOf: withUnsafeBytes(of: cFolders.littleEndian, Array.init))
        output.append(contentsOf: withUnsafeBytes(of: cFiles.littleEndian, Array.init))
        output.append(contentsOf: withUnsafeBytes(of: (flags | reserveFlags).littleEndian, Array.init))
        output.append(contentsOf: withUnsafeBytes(of: setID.littleEndian, Array.init))
        output.append(contentsOf: withUnsafeBytes(of: iCabinet.littleEndian, Array.init))

        if let r = reserveLengths {
            output.append(contentsOf: withUnsafeBytes(of: r.header.littleEndian, Array.init))
            output.append(r.folder)
            output.append(r.data)
            output.append(Data(repeating: 0xAA, count: headerReserveBytes))
        }

        // 4. Write CFFOLDER records
        for (fIdx, f) in encodedFolders.enumerated() {
            output.append(contentsOf: withUnsafeBytes(of: folderDataOffsets[fIdx].littleEndian, Array.init))
            output.append(contentsOf: withUnsafeBytes(of: UInt16(f.blocks.count).littleEndian, Array.init))
            output.append(contentsOf: withUnsafeBytes(of: f.compressionCode.littleEndian, Array.init))
            if folderReserveBytes > 0 {
                output.append(Data(repeating: 0xBB, count: folderReserveBytes))
            }
        }

        // 5. Write CFFILE records
        for rec in allFileRecords {
            output.append(contentsOf: withUnsafeBytes(of: UInt32(rec.file.data.count).littleEndian, Array.init))
            output.append(contentsOf: withUnsafeBytes(of: rec.uoff.littleEndian, Array.init))
            output.append(contentsOf: withUnsafeBytes(of: rec.iFolder.littleEndian, Array.init))
            output.append(contentsOf: withUnsafeBytes(of: rec.file.date.littleEndian, Array.init))
            output.append(contentsOf: withUnsafeBytes(of: rec.file.time.littleEndian, Array.init))
            output.append(contentsOf: withUnsafeBytes(of: rec.file.attributes.littleEndian, Array.init))
            output.append(contentsOf: rec.file.relativePath.utf8)
            output.append(0x00) // null terminator
        }

        // 6. Write CFDATA blocks
        for f in encodedFolders {
            for b in f.blocks {
                output.append(contentsOf: withUnsafeBytes(of: b.csum.littleEndian, Array.init))
                output.append(contentsOf: withUnsafeBytes(of: b.cbData.littleEndian, Array.init))
                output.append(contentsOf: withUnsafeBytes(of: b.cbUncomp.littleEndian, Array.init))
                if dataReserveBytes > 0 {
                    output.append(Data(repeating: 0xCC, count: dataReserveBytes))
                }
                output.append(b.payload)
            }
        }

        return output
    }

    private func deflateRaw(_ data: Data, dictionary: Data) throws -> Data {
        var strm = z_stream()
        let ret = deflateInit2_(
            &strm,
            Z_DEFAULT_COMPRESSION,
            Z_DEFLATED,
            -15,
            8,
            Z_DEFAULT_STRATEGY,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard ret == Z_OK else { throw POSIXError(.EINVAL) }
        defer { deflateEnd(&strm) }

        if !dictionary.isEmpty {
            dictionary.withUnsafeBytes { dPtr in
                guard let base = dPtr.baseAddress?.assumingMemoryBound(to: Bytef.self) else { return }
                _ = deflateSetDictionary(&strm, base, uInt(dPtr.count))
            }
        }

        var compressed = Data()
        data.withUnsafeBytes { inPtr in
            guard let inBase = inPtr.baseAddress?.assumingMemoryBound(to: Bytef.self) else { return }
            strm.next_in = UnsafeMutablePointer(mutating: inBase)
            strm.avail_in = uInt(inPtr.count)

            var buffer = [UInt8](repeating: 0, count: 65536)
            while true {
                let cap = buffer.count
                let defRet = buffer.withUnsafeMutableBytes { outPtr in
                    strm.next_out = outPtr.baseAddress?.assumingMemoryBound(to: Bytef.self)
                    strm.avail_out = uInt(cap)
                    return deflate(&strm, Z_FINISH)
                }
                let produced = cap - Int(strm.avail_out)
                if produced > 0 {
                    compressed.append(buffer, count: produced)
                }
                if defRet == Z_STREAM_END { break }
            }
        }

        return compressed
    }
}

// MARK: - Test Suite 1: Valid Extraction Tests

@Suite("Valid Extraction Tests")
struct ValidExtractionTests {
    @Test("File table order survives shared blocks, gaps and an earlier file ending last")
    func streamingRangesInFileTableOrder() throws {
        let builder = SyntheticCabinetBuilder()
        builder.customBlockSize = 4
        builder.addFile(path: "long.bin", content: Data("abcdefghijkl".utf8), compression: .none)
        builder.addFile(path: "tail.bin", content: Data("mnop".utf8), compression: .none)
        builder.addFile(path: "empty.bin", content: Data(), compression: .none)
        builder.addFile(path: "short.bin", content: Data("qrst".utf8), compression: .none)
        builder.addFile(path: "end.bin", content: Data("uv".utf8), compression: .none)
        // Reuse bytes in two blocks of the first file and leave one block unreferenced.
        builder.customFileOffsets["short.bin"] = 3
        let reader = try CabinetArchiveReader(data: builder.build())
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }

        let files = try reader.extract(to: directory)
        #expect(files.map(\.fileName) == ["long.bin", "tail.bin", "empty.bin", "short.bin", "end.bin"])
        for (file, expected) in zip(files, ["abcdefghijkl", "mnop", "", "defg", "uv"]) {
            let bytes = try Data(contentsOf: directory.appendingPathComponent(file.fileName))
            #expect(bytes == Data(expected.utf8))
            #expect(file.byteCount == Int64(bytes.count))
            #expect(file.sha256 == SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined())
        }
    }

    @Test("Uncompressed single file extraction")
    func uncompressedSingleFile() throws {
        let builder = SyntheticCabinetBuilder()
        let content = Data("IPXease pure-swift uncompressed cabinet payload test string.".utf8)
        builder.addFile(path: "driver.inf", content: content, compression: .none)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        #expect(reader.header.signature == 0x4D534346)
        #expect(reader.files.count == 1)
        #expect(reader.files[0].fileName == "driver.inf")
        #expect(reader.files[0].uncompressedSize == UInt32(content.count))

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 1)
        #expect(extracted[0].fileName == "driver.inf")
        #expect(extracted[0].byteCount == Int64(content.count))

        let diskFile = tempDir.appendingPathComponent("driver.inf")
        let diskData = try Data(contentsOf: diskFile)
        #expect(diskData == content)

        let expectedSHA = SHA256.hash(data: content).map { String(format: "%02x", $0) }.joined()
        #expect(extracted[0].sha256 == expectedSHA)
    }

    @Test("Uncompressed multiple files extraction")
    func uncompressedMultipleFiles() throws {
        let builder = SyntheticCabinetBuilder()
        let contentINF = Data("[Version]\nSignature=\"$Windows NT$\"\n".utf8)
        let contentCAT = Data(repeating: 0x30, count: 1024)
        let contentSYS = Data(repeating: 0x90, count: 4096)

        builder.addFile(path: "net.inf", content: contentINF, compression: .none)
        builder.addFile(path: "net.cat", content: contentCAT, compression: .none)
        builder.addFile(path: "net.sys", content: contentSYS, compression: .none)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        #expect(reader.files.count == 3)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 3)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("net.inf")) == contentINF)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("net.cat")) == contentCAT)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("net.sys")) == contentSYS)
    }

    @Test("MSZIP single small file")
    func mszipSingleSmallFile() throws {
        let builder = SyntheticCabinetBuilder()
        let content = Data(String(repeating: "Lorem ipsum dolor sit amet, consectetur adipiscing elit. ", count: 60).utf8)
        builder.addFile(path: "sample.txt", content: content, compression: .mszip)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 1)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("sample.txt")) == content)
    }

    @Test("MSZIP multiple files in single block")
    func mszipMultipleFilesInSingleBlock() throws {
        let builder = SyntheticCabinetBuilder()
        let c1 = Data("File 1 content inside single block".utf8)
        let c2 = Data("File 2 content inside single block".utf8)
        let c3 = Data("File 3 content inside single block".utf8)

        builder.addFile(path: "f1.txt", content: c1, compression: .mszip)
        builder.addFile(path: "f2.txt", content: c2, compression: .mszip)
        builder.addFile(path: "f3.txt", content: c3, compression: .mszip)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 3)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("f1.txt")) == c1)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("f2.txt")) == c2)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("f3.txt")) == c3)
    }

    @Test("MSZIP multi-block streaming (100 KB payload)")
    func mszipMultiBlockStreaming() throws {
        let builder = SyntheticCabinetBuilder()
        builder.customBlockSize = 32768
        var largeContent = Data()
        for i in 0..<100_000 {
            largeContent.append(UInt8((i ^ (i >> 3) ^ (i >> 7)) & 0xFF))
        }

        builder.addFile(path: "large.bin", content: largeContent, compression: .mszip)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        #expect(reader.folders[0].cCFData >= 4)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 1)
        #expect(extracted[0].byteCount == 100_000)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("large.bin")) == largeContent)
    }

    @Test("MSZIP 32KB sliding window back-reference canary")
    func mszipSlidingWindowBackReferenceCanary() throws {
        let builder = SyntheticCabinetBuilder()
        builder.customBlockSize = 25000

        let canary = "IPXEASE_LZ77_CANARY_STAMP_7890123456789"
        var b1 = Data()
        for i in 0..<20000 {
            b1.append(UInt8((i ^ (i >> 4)) & 0xFF))
        }
        b1.append(contentsOf: canary.utf8)

        var b2 = Data(canary.utf8)
        for i in 0..<20000 {
            b2.append(UInt8((i ^ (i >> 4)) & 0xFF))
        }
        let combined = b1 + b2

        builder.addFile(path: "canary.bin", content: combined, compression: .mszip)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 1)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("canary.bin")) == combined)
    }

    @Test("Multi-folder cabinet with mixed compression")
    func multiFolderCabinetWithMixedCompression() throws {
        let builder = SyntheticCabinetBuilder()
        let c1 = Data("Uncompressed file 1".utf8)
        let c2 = Data("Uncompressed file 2".utf8)
        let c3 = Data("MSZIP compressed file 3".utf8)
        let c4 = Data("MSZIP compressed file 4".utf8)

        builder.addFile(path: "file1.txt", content: c1, folderIndex: 0, compression: .none)
        builder.addFile(path: "file2.txt", content: c2, folderIndex: 0, compression: .none)
        builder.addFile(path: "file3.txt", content: c3, folderIndex: 1, compression: .mszip)
        builder.addFile(path: "file4.txt", content: c4, folderIndex: 1, compression: .mszip)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        #expect(reader.folders.count == 2)
        #expect(reader.folders[0].compressionMethod == CabinetCompressionMethod.none)
        #expect(reader.folders[1].compressionMethod == CabinetCompressionMethod.mszip)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 4)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("file1.txt")) == c1)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("file2.txt")) == c2)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("file3.txt")) == c3)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("file4.txt")) == c4)
    }

    @Test("Zero-byte incidental file handling")
    func zeroByteIncidentalFile() throws {
        let builder = SyntheticCabinetBuilder()
        let c1 = Data()
        let c2 = Data("Non-empty companion file".utf8)
        builder.addFile(path: "empty.txt", content: c1, compression: .none)
        builder.addFile(path: "companion.txt", content: c2, compression: .none)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 2)
        let emptyEntry = extracted.first { $0.fileName == "empty.txt" }
        #expect(emptyEntry?.byteCount == 0)
        #expect(emptyEntry?.sha256 == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")

        let diskEmpty = tempDir.appendingPathComponent("empty.txt")
        #expect(FileManager.default.fileExists(atPath: diskEmpty.path))
        #expect((try? Data(contentsOf: diskEmpty).count) == 0)
    }

    @Test("Nested subdirectory hierarchy creation")
    func nestedSubdirectoryHierarchy() throws {
        let builder = SyntheticCabinetBuilder()
        let sysContent = Data(repeating: 0xCC, count: 512)
        let infContent = Data("[Version]\nSignature=\"$Windows NT$\"".utf8)

        builder.addFile(path: "x64/driver.sys", content: sysContent, compression: .mszip)
        builder.addFile(path: "x64/en-US/driver.inf_loc", content: infContent, compression: .mszip)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 2)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("x64/driver.sys")) == sysContent)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("x64/en-US/driver.inf_loc")) == infContent)
    }

    @Test("Reserve fields present in header, folder, and data records")
    func reserveFieldsPresent() throws {
        let builder = SyntheticCabinetBuilder()
        builder.reserveLengths = (header: 16, folder: 4, data: 4)
        let content = Data("Testing reserve fields in cab headers".utf8)
        builder.addFile(path: "reserved.txt", content: content, compression: .mszip)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        #expect(reader.header.cbCFHeader == 16)
        #expect(reader.header.cbCFFolder == 4)
        #expect(reader.header.cbCFData == 4)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 1)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("reserved.txt")) == content)
    }

    @Test("Valid non-zero checksum validation")
    func validNonZeroChecksum() throws {
        let builder = SyntheticCabinetBuilder()
        builder.bypassChecksumCalculation = false
        let content = Data("Verification of non-zero checksum validation".utf8)
        builder.addFile(path: "check.txt", content: content, compression: .none)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 1)
    }

    @Test("Zero checksum bypass rule (MS-CAB §3.1)")
    func zeroChecksumBypass() throws {
        let builder = SyntheticCabinetBuilder()
        builder.bypassChecksumCalculation = true // forces csum = 0
        let content = Data("Verification of csum == 0 bypass".utf8)
        builder.addFile(path: "zero.txt", content: content, compression: .none)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 1)
    }

    @Test("Odd length block longitudinal checksum calculation")
    func oddLengthBlockChecksumCalculation() {
        let b7 = Data([0x01, 0x02, 0x03, 0x04, 0x10, 0x20, 0x30])
        let b6 = Data([0x01, 0x02, 0x03, 0x04, 0x10, 0x20])
        let b5 = Data([0x01, 0x02, 0x03, 0x04, 0x10])

        #expect(CabinetChecksum.compute(data: b7) == 0x04132231)
        #expect(CabinetChecksum.compute(data: b6) == 0x04031221)
        #expect(CabinetChecksum.compute(data: b5) == 0x04030211)
    }
}

// MARK: - Test Suite 2: Corrupted Archive Rejection Tests

@Suite("Corrupted Archive Rejection Tests")
struct CorruptedArchiveRejectionTests {
    @Test("Corrupted signature rejection (MSCX instead of MSCF)")
    func corruptedSignature() throws {
        let builder = SyntheticCabinetBuilder()
        builder.corruptSignature = true
        builder.addFile(path: "test.txt", content: Data("hello".utf8))
        let cabData = try builder.build()

        #expect(throws: CabinetError.invalidSignature) {
            _ = try CabinetArchiveReader(data: cabData)
        }
    }

    @Test("Truncated header rejection (< 36 bytes)")
    func truncatedHeader() {
        let truncated = Data([0x4D, 0x53, 0x43, 0x46, 0x00, 0x00])
        #expect(throws: CabinetError.corruptHeader) {
            _ = try CabinetArchiveReader(data: truncated)
        }
    }

    @Test("Corrupted checksum mismatch detection")
    func corruptedChecksumMismatch() throws {
        let builder = SyntheticCabinetBuilder()
        builder.corruptChecksum = true
        builder.addFile(path: "corrupt.txt", content: Data("Checksum should fail".utf8), compression: .none)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        #expect(throws: CabinetError.checksumMismatch) {
            _ = try reader.extract(to: tempDir)
        }
    }

    @Test("Missing 'CK' magic prefix in MSZIP block")
    func missingCKMagicPrefix() throws {
        let builder = SyntheticCabinetBuilder()
        builder.corruptCKPrefix = true
        builder.addFile(path: "badck.txt", content: Data("Missing CK prefix".utf8), compression: .mszip)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        #expect(throws: CabinetError.corruptDataBlock) {
            _ = try reader.extract(to: tempDir)
        }
    }

    @Test("Corrupted Deflate bitstream")
    func corruptedDeflateBitstream() throws {
        let builder = SyntheticCabinetBuilder()
        builder.bypassChecksumCalculation = true
        builder.corruptDeflateStream = true
        builder.addFile(path: "baddeflate.txt", content: Data("Bad deflate payload".utf8), compression: .mszip)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        #expect(throws: CabinetError.decompressionFailed(Z_DATA_ERROR)) {
            _ = try reader.extract(to: tempDir)
        }
    }

    @Test("Spanned cabinet flag cfheadPREV_CABINET rejection")
    func spannedCabinetFlagPrev() throws {
        let builder = SyntheticCabinetBuilder()
        builder.flags = 0x0001
        builder.addFile(path: "spanned.txt", content: Data("spanned".utf8))
        let cabData = try builder.build()

        #expect(throws: CabinetError.unsupportedSpannedCabinet) {
            _ = try CabinetArchiveReader(data: cabData)
        }
    }

    @Test("Spanned cabinet flag cfheadNEXT_CABINET rejection")
    func spannedCabinetFlagNext() throws {
        let builder = SyntheticCabinetBuilder()
        builder.flags = 0x0002
        builder.addFile(path: "spanned.txt", content: Data("spanned".utf8))
        let cabData = try builder.build()

        #expect(throws: CabinetError.unsupportedSpannedCabinet) {
            _ = try CabinetArchiveReader(data: cabData)
        }
    }

    @Test("Spanned cabinet index non-zero rejection")
    func spannedCabinetIndexNonZero() throws {
        let builder = SyntheticCabinetBuilder()
        builder.iCabinet = 1
        builder.addFile(path: "spanned.txt", content: Data("spanned".utf8))
        let cabData = try builder.build()

        #expect(throws: CabinetError.unsupportedSpannedCabinet) {
            _ = try CabinetArchiveReader(data: cabData)
        }
    }

    @Test("Continuation folder index rejection (0xFFFD)")
    func continuationFolderIndex() throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "continued.txt", content: Data("cont".utf8), customFileFolderIndex: 0xFFFD)
        let cabData = try builder.build()

        #expect(throws: CabinetError.unsupportedSpannedCabinet) {
            _ = try CabinetArchiveReader(data: cabData)
        }
    }

    @Test("Folder index out of bounds rejection")
    func invalidFolderIndexOutOfBounds() throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "oob.txt", content: Data("oob".utf8), customFileFolderIndex: 5)
        let cabData = try builder.build()

        #expect(throws: CabinetError.corruptFileRecord) {
            _ = try CabinetArchiveReader(data: cabData)
        }
    }

    @Test("Unsupported compression method Quantum or LZX")
    func unsupportedCompressionQuantumOrLZX() throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "quantum.txt", content: Data("quantum".utf8), customCompressionCode: 0x0002)
        let cabData = try builder.build()

        #expect(throws: CabinetError.unsupportedCompressionMethod(0x0002)) {
            _ = try CabinetArchiveReader(data: cabData)
        }
    }
}

// MARK: - Test Suite 3: Path Traversal & Security Tests

@Suite("Path Traversal and Security Tests")
struct PathTraversalAndSecurityTests {
    @Test("Relative parent directory traversal rejection")
    func relativeParentTraversal() {
        let traversalPaths = ["../driver.inf", "folder/../../driver.inf", "./driver.inf", "sub/../net.sys"]
        for p in traversalPaths {
            #expect(throws: CabinetError.self) {
                _ = try CabinetPathValidator.validateAndNormalize(p, attributes: 0x0020)
            }
        }
    }

    @Test("Leading slash absolute path rejection")
    func leadingSlashAbsolutePath() {
        let paths = ["/etc/passwd", "/driver.sys", "/Windows/System32/cmd.exe"]
        for p in paths {
            #expect(throws: CabinetError.self) {
                _ = try CabinetPathValidator.validateAndNormalize(p, attributes: 0x0020)
            }
        }
    }

    @Test("Tilde escape path rejection")
    func tildePathEscape() {
        let paths = ["~/Library/payload.sys", "~root/bad.inf"]
        for p in paths {
            #expect(throws: CabinetError.self) {
                _ = try CabinetPathValidator.validateAndNormalize(p, attributes: 0x0020)
            }
        }
    }

    @Test("Windows drive letter escape rejection")
    func windowsDriveLetterEscape() {
        let paths = ["C:\\Windows\\System32\\bad.sys", "C:/driver.inf", "D:/net.inf"]
        for p in paths {
            #expect(throws: CabinetError.self) {
                _ = try CabinetPathValidator.validateAndNormalize(p, attributes: 0x0020)
            }
        }
    }

    @Test("NTFS alternate data streams rejection")
    func ntfsAlternateDataStreams() {
        let paths = ["driver.inf:hidden.exe", "net.sys::$DATA"]
        for p in paths {
            #expect(throws: CabinetError.self) {
                _ = try CabinetPathValidator.validateAndNormalize(p, attributes: 0x0020)
            }
        }
    }

    @Test("Control characters and null bytes rejection")
    func controlCharactersAndNullBytes() {
        let paths = ["driver.inf\0.sys", "bad\r\nfile.inf", "control\u{1F}.sys"]
        for p in paths {
            #expect(throws: CabinetError.self) {
                _ = try CabinetPathValidator.validateAndNormalize(p, attributes: 0x0020)
            }
        }
    }

    @Test("Illegal Windows characters rejection (<>\"|?*)")
    func illegalWindowsCharacters() {
        let paths = ["test<1>.inf", "driver>out.sys", "bar\"quote.cat", "dev|ice.sys", "wild*card.inf", "ask?quest.sys"]
        for p in paths {
            #expect(throws: CabinetError.self) {
                _ = try CabinetPathValidator.validateAndNormalize(p, attributes: 0x0020)
            }
        }
    }

    @Test("Trailing dot and space rejection")
    func trailingDotAndSpace() {
        let paths = ["driver.inf.", "driver.sys ", "sub./file.txt", "sub /file.txt"]
        for p in paths {
            #expect(throws: CabinetError.self) {
                _ = try CabinetPathValidator.validateAndNormalize(p, attributes: 0x0020)
            }
        }
    }

    @Test("DOS reserved device names rejection")
    func dosReservedDeviceNames() {
        let devices = ["CON.inf", "PRN.cat", "AUX.sys", "NUL", "COM1.sys", "COM9", "LPT1.inf", "LPT9.sys", "sub/CON.cat"]
        for d in devices {
            #expect(throws: CabinetError.self) {
                _ = try CabinetPathValidator.validateAndNormalize(d, attributes: 0x0020)
            }
        }
    }

    @Test("Non-NFC Unicode normalization rejection")
    func nonNFCUnicodeNormalization() {
        let nfdString = "e\u{0301}clair.txt" // Decomposed é
        #expect(!nfdString.utf8.elementsEqual(nfdString.precomposedStringWithCanonicalMapping.utf8))
        #expect(throws: CabinetError.self) {
            _ = try CabinetPathValidator.validateAndNormalize(nfdString, attributes: 0x0020)
        }
    }

    @Test("Case-folding collision rejection")
    func caseFoldingCollision() throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "DRIVER.INF", content: Data("content 1".utf8))
        builder.addFile(path: "driver.inf", content: Data("content 2".utf8))
        let cabData = try builder.build()

        #expect(throws: CabinetError.self) {
            _ = try CabinetArchiveReader(data: cabData)
        }
    }

    @Test("Directory and file clash rejection")
    func directoryAndFileClash() throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "drivers", content: Data("file content".utf8))
        builder.addFile(path: "drivers/net.inf", content: Data("subfile content".utf8))
        let cabData = try builder.build()

        #expect(throws: CabinetError.self) {
            _ = try CabinetArchiveReader(data: cabData)
        }
    }

    @Test("Path length limit exceeded (> 512 bytes)")
    func pathLengthLimitExceeded() {
        let longComponent = String(repeating: "a", count: 256)
        #expect(throws: CabinetError.self) {
            _ = try CabinetPathValidator.validateAndNormalize(longComponent, attributes: 0x0020)
        }

        let longPath = "dir/" + String(repeating: "sub/", count: 130) + "file.txt"
        #expect(longPath.utf8.count > 512)
        #expect(throws: CabinetError.self) {
            _ = try CabinetPathValidator.validateAndNormalize(longPath, attributes: 0x0020)
        }
    }

    @Test("Reparse point or symbolic link attribute 0x0400 rejection")
    func reparsePointSymlinkRejection() {
        #expect(throws: CabinetError.self) {
            _ = try CabinetPathValidator.validateAndNormalize("symlink.sys", attributes: 0x0400)
        }
    }
}

// MARK: - Test Suite 4: Decompression Quota & Bomb Tests

@Suite("Decompression Quota and Bomb Tests")
struct DecompressionQuotaAndBombTests {
    @Test("The largest ratio permits an ordinary file without overflowing")
    func maximumRatioAcceptsAnOrdinaryFile() throws {
        let builder = SyntheticCabinetBuilder()
        let sample = Data("sample".utf8)
        builder.addFile(path: "sample.txt", content: sample, compression: .none)
        let reader = try CabinetArchiveReader(data: builder.build())
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = try reader.extract(to: directory, quota: CabinetExtractionQuota(maxCompressionRatio: .max))
        #expect(files.map(\.byteCount) == [Int64(sample.count)])
        #expect(try Data(contentsOf: directory.appendingPathComponent("sample.txt")) == sample)
    }

    @Test("A positive fractional ratio exceeds zero and negative limits", arguments: [Int.min, -1, 0])
    func nonpositiveRatioRejectsNonemptyFile(limit: Int) throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "sample.txt", content: Data("sample".utf8), compression: .none)
        let reader = try CabinetArchiveReader(data: builder.build())
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(throws: CabinetError.quotaExceeded("Decompression ratio exceeds quota ratio \(limit):1")) {
            _ = try reader.extract(to: directory, quota: CabinetExtractionQuota(maxCompressionRatio: limit))
        }
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test("Max source archive size exceeded quota")
    func maxSourceArchiveSizeExceeded() throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "test.txt", content: Data(repeating: 0x41, count: 500))
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        let strictQuota = CabinetExtractionQuota(maxSourceBytes: 50)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        #expect(throws: CabinetError.quotaExceeded("Cabinet size \(cabData.count) exceeds maximum source quota 50")) {
            _ = try reader.extract(to: tempDir, quota: strictQuota)
        }
    }

    @Test("Max file count exceeded quota")
    func maxFileCountExceeded() throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "f1.txt", content: Data("1".utf8))
        builder.addFile(path: "f2.txt", content: Data("2".utf8))
        builder.addFile(path: "f3.txt", content: Data("3".utf8))
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        let strictQuota = CabinetExtractionQuota(maxFileCount: 2)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        #expect(throws: CabinetError.quotaExceeded("File count 3 exceeds maximum files quota 2")) {
            _ = try reader.extract(to: tempDir, quota: strictQuota)
        }
    }

    @Test("Single file size limit exceeded quota")
    func singleFileSizeLimitExceeded() throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "big.txt", content: Data(repeating: 0x41, count: 500))
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        let strictQuota = CabinetExtractionQuota(maxFileBytes: 250)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        #expect(throws: CabinetError.quotaExceeded("File big.txt size 500 exceeds max file quota 250")) {
            _ = try reader.extract(to: tempDir, quota: strictQuota)
        }
    }

    @Test("Total expanded size limit exceeded quota")
    func totalExpandedSizeLimitExceeded() throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "f1.txt", content: Data(repeating: 0x41, count: 200))
        builder.addFile(path: "f2.txt", content: Data(repeating: 0x42, count: 200))
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        let strictQuota = CabinetExtractionQuota(maxExpandedBytes: 300)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        #expect(throws: CabinetError.quotaExceeded("Total expanded size 400 exceeds quota 300")) {
            _ = try reader.extract(to: tempDir, quota: strictQuota)
        }
    }

    @Test("Decompression ratio limit exceeded quota (zip bomb protection)")
    func decompressionRatioLimitExceeded() throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "bomb.txt", content: Data(repeating: 0x00, count: 10000), compression: .mszip)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        let strictQuota = CabinetExtractionQuota(maxCompressionRatio: 2) // Ratio > 2:1
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        #expect(throws: CabinetError.quotaExceeded("Decompression ratio exceeds quota ratio 2:1")) {
            _ = try reader.extract(to: tempDir, quota: strictQuota)
        }
    }
}

// MARK: - Test Suite 5: Concurrency and API Contract Tests

@Suite("Concurrency and API Contract Tests")
struct ConcurrencyAndAPIContractTests {
    @Test("CabinetArchiveReader Sendable concurrency")
    func readerConformsToSendable() async throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "concurrent.txt", content: Data("Concurrency safe".utf8), compression: .none)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)

        // Pass across async task boundaries
        let result = try await Task.detached { () -> Int in
            let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: tempDir) }
            let files = try reader.extract(to: tempDir)
            return files.count
        }.value

        #expect(result == 1)
    }

    @Test("URL convenience initializer round-trip")
    func fileURLConvenienceInit() throws {
        let builder = SyntheticCabinetBuilder()
        let content = Data("Disk round-trip test".utf8)
        builder.addFile(path: "disk.txt", content: content, compression: .mszip)
        let cabData = try builder.build()

        let tempCabURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".cab")
        try cabData.write(to: tempCabURL)
        defer { try? FileManager.default.removeItem(at: tempCabURL) }

        let reader = try CabinetArchiveReader(contentsOf: tempCabURL)
        #expect(reader.files.count == 1)

        let tempDestDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDestDir) }

        let extracted = try reader.extract(to: tempDestDir)
        #expect(extracted.count == 1)
        #expect(try Data(contentsOf: tempDestDir.appendingPathComponent("disk.txt")) == content)
    }

    @Test("CabinetError localized descriptions are comprehensive")
    func errorDescriptions() {
        let errors: [CabinetError] = [
            .invalidSignature,
            .unsupportedSpannedCabinet,
            .unsupportedCompressionMethod(0x0002),
            .corruptHeader,
            .corruptFolderRecord,
            .corruptFileRecord,
            .corruptDataBlock,
            .checksumMismatch,
            .decompressionFailed(-3),
            .pathTraversalDetected("../test"),
            .quotaExceeded("Too large")
        ]

        for err in errors {
            let desc = err.errorDescription
            #expect(desc != nil)
            #expect(!(desc?.isEmpty ?? true))
        }
    }
}
