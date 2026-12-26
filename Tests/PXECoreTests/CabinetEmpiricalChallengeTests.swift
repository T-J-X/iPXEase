import CryptoKit
import Foundation
@testable import PXECore
import Testing
import zlib

// MARK: - Empirical Challenge 1: Deep 32 KB Sliding Window LZ77 Back-References

@Suite("Empirical Challenge 1: Deep 32 KB Sliding Window LZ77")
struct DeepSlidingWindowLZ77ChallengeTests {

    @Test("LZ77 back-references spanning across 3 sequential CFDATA blocks")
    func lz77BackReferenceAcross3Blocks() throws {
        let builder = SyntheticCabinetBuilder()
        builder.customBlockSize = 10000 // 10 KB blocks

        // Construct 3 blocks (total 30,000 bytes <= 32 KB sliding window)
        // Block 0: Anchor pattern (256 bytes) + 9,744 bytes of unique pseudorandom data
        // Block 1: 10,000 bytes of unique pseudorandom data
        // Block 2: 7,000 bytes of unique data + Anchor pattern (256 bytes) + 2,744 bytes of unique data
        let anchor = Data((0..<256).map { UInt8(($0 * 37 + 13) & 0xFF) })

        var b0 = anchor
        for i in 0..<9744 {
            b0.append(UInt8((i * 17 + 5) & 0xFF))
        }

        var b1 = Data()
        for i in 0..<10000 {
            b1.append(UInt8((i * 23 + 11) & 0xFF))
        }

        var b2 = Data()
        for i in 0..<7000 {
            b2.append(UInt8((i * 31 + 19) & 0xFF))
        }
        b2.append(anchor)
        for i in 0..<2744 {
            b2.append(UInt8((i * 41 + 29) & 0xFF))
        }

        let groundTruth = b0 + b1 + b2
        #expect(groundTruth.count == 30000)

        builder.addFile(path: "deep3.bin", content: groundTruth, compression: .mszip)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        #expect(reader.folders[0].cCFData == 3)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 1)
        #expect(extracted[0].byteCount == 30000)

        let extractedData = try Data(contentsOf: tempDir.appendingPathComponent("deep3.bin"))
        #expect(extractedData == groundTruth)

        let expectedSHA = SHA256.hash(data: groundTruth).map { String(format: "%02x", $0) }.joined()
        #expect(extracted[0].sha256 == expectedSHA)
    }

    @Test("LZ77 back-references spanning across 5 sequential CFDATA blocks")
    func lz77BackReferenceAcross5Blocks() throws {
        let builder = SyntheticCabinetBuilder()
        builder.customBlockSize = 6000 // 6 KB blocks (total 30,000 bytes <= 32 KB)

        let anchor0 = Data((0..<128).map { UInt8(($0 * 43 + 7) & 0xFF) })
        let anchor1 = Data((0..<128).map { UInt8(($0 * 53 + 17) & 0xFF) })
        let anchor2 = Data((0..<128).map { UInt8(($0 * 61 + 23) & 0xFF) })
        let anchor3 = Data((0..<128).map { UInt8(($0 * 71 + 31) & 0xFF) })

        var b0 = anchor0
        for i in 0..<(6000 - 128) { b0.append(UInt8((i * 13 + 3) & 0xFF)) }

        var b1 = anchor1
        for i in 0..<(6000 - 128) { b1.append(UInt8((i * 19 + 7) & 0xFF)) }

        var b2 = anchor2
        for i in 0..<(6000 - 128) { b2.append(UInt8((i * 29 + 11) & 0xFF)) }

        var b3 = anchor3
        for i in 0..<(6000 - 128) { b3.append(UInt8((i * 37 + 13) & 0xFF)) }

        // Block 4 references anchors from blocks 0, 1, 2, 3
        var b4 = Data()
        b4.append(anchor0) // ~24 KB distance back to Block 0
        for i in 0..<1000 { b4.append(UInt8((i * 47 + 5) & 0xFF)) }
        b4.append(anchor1) // ~18 KB distance back to Block 1
        for i in 0..<1000 { b4.append(UInt8((i * 59 + 9) & 0xFF)) }
        b4.append(anchor2) // ~12 KB distance back to Block 2
        for i in 0..<1000 { b4.append(UInt8((i * 67 + 15) & 0xFF)) }
        b4.append(anchor3) // ~6 KB distance back to Block 3
        let remaining = 6000 - b4.count
        for i in 0..<remaining { b4.append(UInt8((i * 73 + 21) & 0xFF)) }

        let groundTruth = b0 + b1 + b2 + b3 + b4
        #expect(groundTruth.count == 30000)

        builder.addFile(path: "deep5.bin", content: groundTruth, compression: .mszip)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        #expect(reader.folders[0].cCFData == 5)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 1)
        #expect(extracted[0].byteCount == 30000)

        let extractedData = try Data(contentsOf: tempDir.appendingPathComponent("deep5.bin"))
        #expect(extractedData == groundTruth)
    }

    @Test("LZ77 back-references spanning across 10 sequential CFDATA blocks")
    func lz77BackReferenceAcross10Blocks() throws {
        let builder = SyntheticCabinetBuilder()
        builder.customBlockSize = 3000 // 3 KB blocks (total 30,000 bytes <= 32 KB)

        let anchorA = Data("---IPXEASE_LZ77_DEEP_ANCHOR_A_VERIFICATION_STRING---".utf8)
        let anchorB = Data("---IPXEASE_LZ77_DEEP_ANCHOR_B_VERIFICATION_STRING---".utf8)

        var blocks: [Data] = []
        for bIdx in 0..<10 {
            var block = Data()
            if bIdx == 0 {
                block.append(anchorA)
            } else if bIdx == 1 {
                block.append(anchorB)
            } else if bIdx == 9 {
                // Block 9 references Anchor A (distance ~27 KB) and Anchor B (distance ~24 KB)
                block.append(anchorA)
                for i in 0..<500 { block.append(UInt8((i * 11 + 3) & 0xFF)) }
                block.append(anchorB)
            }
            let fillCount = 3000 - block.count
            for i in 0..<fillCount {
                block.append(UInt8(((bIdx * 31 + i * 17 + 7) & 0xFF)))
            }
            blocks.append(block)
        }

        var groundTruth = Data()
        for b in blocks { groundTruth.append(b) }
        #expect(groundTruth.count == 30000)

        builder.addFile(path: "deep10.bin", content: groundTruth, compression: .mszip)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        #expect(reader.folders[0].cCFData == 10)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 1)
        #expect(extracted[0].byteCount == 30000)

        let extractedData = try Data(contentsOf: tempDir.appendingPathComponent("deep10.bin"))
        #expect(extractedData == groundTruth)
    }

    @Test("Sliding window history roll beyond 32 KB across 15 blocks")
    func slidingWindowRollBeyond32KBAcross15Blocks() throws {
        let builder = SyntheticCabinetBuilder()
        builder.customBlockSize = 4000 // 15 blocks * 4000 = 60,000 bytes (> 32 KB)

        let anchorNear = Data("RECENT_CANARY_FOR_ROLLING_WINDOW_TEST".utf8)

        var blocks: [Data] = []
        for bIdx in 0..<15 {
            var block = Data()
            if bIdx == 10 {
                // Insert anchor at ~40,000 byte mark
                block.append(anchorNear)
            } else if bIdx == 14 {
                // Reference anchor at ~56,000 byte mark (distance ~16,000 bytes, well within 32 KB window)
                block.append(anchorNear)
            }
            let rem = 4000 - block.count
            for i in 0..<rem {
                block.append(UInt8(((bIdx * 19 + i * 23 + 13) & 0xFF)))
            }
            blocks.append(block)
        }

        var groundTruth = Data()
        for b in blocks { groundTruth.append(b) }
        #expect(groundTruth.count == 60000)

        builder.addFile(path: "rolling15.bin", content: groundTruth, compression: .mszip)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        #expect(reader.folders[0].cCFData == 15)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 1)
        #expect(extracted[0].byteCount == 60000)

        let extractedData = try Data(contentsOf: tempDir.appendingPathComponent("rolling15.bin"))
        #expect(extractedData == groundTruth)
    }
}

// MARK: - Empirical Challenge 2: Slicing of Multi-Megabyte Files Across 50+ Blocks

@Suite("Empirical Challenge 2: Multi-Megabyte Slicing Across 50+ Blocks")
struct LargeFileMultiBlockSlicingChallengeTests {

    @Test("Single 2.5 MB file spanning 80 sequential CFDATA blocks")
    func singleLargeFileSpanning80Blocks() throws {
        let builder = SyntheticCabinetBuilder()
        builder.customBlockSize = 32768 // Max block size

        // 80 blocks * 32768 = 2,621,440 bytes (~2.5 MB)
        let targetSize = 80 * 32768
        var groundTruth = Data(count: targetSize)
        groundTruth.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            var state: UInt32 = 0x87654321
            for i in 0..<targetSize {
                state = state &* 1664525 &+ 1013904223
                base[i] = UInt8(state >> 24)
            }
        }

        builder.addFile(path: "drivers/network/e1000e.sys", content: groundTruth, compression: .mszip)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        #expect(reader.folders[0].cCFData == 80)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 1)
        #expect(extracted[0].byteCount == Int64(targetSize))

        let diskFile = tempDir.appendingPathComponent("drivers/network/e1000e.sys")
        let diskData = try Data(contentsOf: diskFile)
        #expect(diskData.count == targetSize)
        #expect(diskData == groundTruth)

        let expectedSHA = SHA256.hash(data: groundTruth).map { String(format: "%02x", $0) }.joined()
        #expect(extracted[0].sha256 == expectedSHA)
    }

    @Test("Multiple files with mid-block split spanning 60 CFDATA blocks")
    func multipleFilesWithMidBlockSplitAcross60Blocks() throws {
        let builder = SyntheticCabinetBuilder()
        builder.customBlockSize = 32768

        // File 1: 800,000 bytes (~24.4 blocks)
        // File 2: 700,000 bytes (~21.3 blocks)
        // File 3: 466,080 bytes (~14.2 blocks)
        // Total = 1,966,080 bytes = exactly 60 blocks of 32,768 bytes
        let size1 = 800000
        let size2 = 700000
        let size3 = 466080
        #expect(size1 + size2 + size3 == 60 * 32768)

        var f1 = Data(count: size1)
        f1.withUnsafeMutableBytes { ptr in
            guard let b = ptr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            for i in 0..<size1 { b[i] = UInt8((i ^ (i >> 5)) & 0xFF) }
        }

        var f2 = Data(count: size2)
        f2.withUnsafeMutableBytes { ptr in
            guard let b = ptr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            for i in 0..<size2 { b[i] = UInt8(((i * 3) ^ (i >> 4)) & 0xFF) }
        }

        var f3 = Data(count: size3)
        f3.withUnsafeMutableBytes { ptr in
            guard let b = ptr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            for i in 0..<size3 { b[i] = UInt8(((i * 7) ^ (i >> 3)) & 0xFF) }
        }

        builder.addFile(path: "x64/driver1.sys", content: f1, compression: .mszip)
        builder.addFile(path: "x64/driver2.sys", content: f2, compression: .mszip)
        builder.addFile(path: "x64/driver3.sys", content: f3, compression: .mszip)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        #expect(reader.folders[0].cCFData == 60)
        #expect(reader.files.count == 3)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 3)

        let disk1 = try Data(contentsOf: tempDir.appendingPathComponent("x64/driver1.sys"))
        let disk2 = try Data(contentsOf: tempDir.appendingPathComponent("x64/driver2.sys"))
        let disk3 = try Data(contentsOf: tempDir.appendingPathComponent("x64/driver3.sys"))

        #expect(disk1 == f1)
        #expect(disk2 == f2)
        #expect(disk3 == f3)
    }

    @Test("50 tiny files followed by large 1.5 MB file spanning 52 blocks")
    func fiftyTinyFilesAndOneLargeFile() throws {
        let builder = SyntheticCabinetBuilder()
        builder.customBlockSize = 32768

        var tinyFiles: [String: Data] = [:]
        for i in 1...50 {
            let path = String(format: "meta/config_%02d.ini", i)
            let content = Data("Configuration directive index = \(i)\nKey = Value\(i)\n".utf8)
            tinyFiles[path] = content
            builder.addFile(path: path, content: content, compression: .mszip)
        }

        let largeSize = 50 * 32768 // ~1.6 MB
        var largeContent = Data(count: largeSize)
        largeContent.withUnsafeMutableBytes { ptr in
            guard let b = ptr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            var state: UInt32 = 0x54321098
            for i in 0..<largeSize {
                state = state &* 1664525 &+ 1013904223
                b[i] = UInt8(state >> 24)
            }
        }
        builder.addFile(path: "payload/firmware.bin", content: largeContent, compression: .mszip)

        let cabData = try builder.build()
        let reader = try CabinetArchiveReader(data: cabData)
        #expect(reader.files.count == 51)
        #expect(reader.folders[0].cCFData >= 50)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 51)

        for (path, content) in tinyFiles {
            let diskData = try Data(contentsOf: tempDir.appendingPathComponent(path))
            #expect(diskData == content)
        }
        let diskLarge = try Data(contentsOf: tempDir.appendingPathComponent("payload/firmware.bin"))
        #expect(diskLarge == largeContent)
    }
}

// MARK: - Empirical Challenge 3: Longitudinal Parity Checksum Edge Cases

@Suite("Empirical Challenge 3: Longitudinal Parity Checksum Edge Cases")
struct LongitudinalChecksumChallengeTests {

    @Test("Mathematical verification of 1-byte, 2-byte, 3-byte, and 4-byte remainders")
    func checksumRemainderFormulas() {
        // Direct word XOR math tests
        let empty = Data()
        #expect(CabinetChecksum.compute(data: empty, seed: 0x12345678) == 0x12345678)

        // 1-byte remainder: word is (b[0])
        let d1 = Data([0x42])
        #expect(CabinetChecksum.compute(data: d1) == 0x00000042)

        // 2-byte remainder: word is (b[0] << 8) | b[1]
        let d2 = Data([0x12, 0x34])
        #expect(CabinetChecksum.compute(data: d2) == 0x00001234)

        // 3-byte remainder: word is (b[0] << 16) | (b[1] << 8) | b[2]
        let d3 = Data([0x12, 0x34, 0x56])
        #expect(CabinetChecksum.compute(data: d3) == 0x00123456)

        // 4-byte full word (Little Endian): b[0] | (b[1] << 8) | (b[2] << 16) | (b[3] << 24)
        let d4 = Data([0x12, 0x34, 0x56, 0x78])
        #expect(CabinetChecksum.compute(data: d4) == 0x78563412)

        // 5-byte (4 + 1 rem): LE word XORed with 1-byte remainder
        let d5 = Data([0x12, 0x34, 0x56, 0x78, 0x9A])
        let expectedD5: UInt32 = 0x78563412 ^ 0x0000009A
        #expect(CabinetChecksum.compute(data: d5) == expectedD5)

        // 6-byte (4 + 2 rem): LE word XORed with 2-byte remainder
        let d6 = Data([0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC])
        let expectedD6: UInt32 = 0x78563412 ^ 0x00009ABC
        #expect(CabinetChecksum.compute(data: d6) == expectedD6)

        // 7-byte (4 + 3 rem): LE word XORed with 3-byte remainder
        let d7 = Data([0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC, 0xDE])
        let expectedD7: UInt32 = 0x78563412 ^ 0x009ABCDE
        #expect(CabinetChecksum.compute(data: d7) == expectedD7)
    }

    @Test("CFDATA block checksum with 1-byte, 2-byte, 3-byte remainders in valid cabinets")
    func cfdataBlockChecksumRemainders() throws {
        // cbData is 101, 102, 103, 104 bytes in uncompressed mode
        // Total checksummed length is 4 + cbData, producing remainders 1, 2, 3, 0
        for size in [101, 102, 103, 104] {
            let builder = SyntheticCabinetBuilder()
            builder.bypassChecksumCalculation = false
            let content = Data((0..<size).map { UInt8(($0 * 13 + 7) & 0xFF) })
            builder.addFile(path: "rem_\(size).bin", content: content, compression: .none)
            let cabData = try builder.build()

            let reader = try CabinetArchiveReader(data: cabData)
            let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let extracted = try reader.extract(to: tempDir)
            #expect(extracted.count == 1)
            #expect(extracted[0].byteCount == Int64(size))
            let diskData = try Data(contentsOf: tempDir.appendingPathComponent("rem_\(size).bin"))
            #expect(diskData == content)
        }
    }

    @Test("CFDATA block checksum corruption in remainder bytes triggers checksumMismatch")
    func cfdataBlockChecksumCorruptionInRemainderBytes() throws {
        // For size = 103, remainder is 3 bytes. We corrupt the last byte in the archive data.
        let builder = SyntheticCabinetBuilder()
        builder.bypassChecksumCalculation = false
        let content = Data((0..<103).map { UInt8(($0 * 13 + 7) & 0xFF) })
        builder.addFile(path: "rem103.bin", content: content, compression: .none)
        var cabData = try builder.build()

        // Flip bit in the very last byte of the payload
        let lastIdx = cabData.endIndex - 1
        cabData[lastIdx] ^= 0x01

        let reader = try CabinetArchiveReader(data: cabData)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        #expect(throws: CabinetError.checksumMismatch) {
            _ = try reader.extract(to: tempDir)
        }
    }

    @Test("CFDATA max-size 32 KB block checksum validation and rejection")
    func cfdataMaxSize32KBBlockChecksum() throws {
        let builder = SyntheticCabinetBuilder()
        builder.bypassChecksumCalculation = false
        let content = Data((0..<32768).map { UInt8(($0 &* 19 &+ 5) & 0xFF) })
        builder.addFile(path: "max32k.bin", content: content, compression: .none)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 1)
        #expect(extracted[0].byteCount == 32768)

        // Now test corrupted checksum in 32 KB block
        let corruptBuilder = SyntheticCabinetBuilder()
        corruptBuilder.corruptChecksum = true
        corruptBuilder.addFile(path: "max32k_bad.bin", content: content, compression: .none)
        let corruptCab = try corruptBuilder.build()

        let corruptReader = try CabinetArchiveReader(data: corruptCab)
        #expect(throws: CabinetError.checksumMismatch) {
            _ = try corruptReader.extract(to: tempDir)
        }
    }

    @Test("Zero checksum skip rule preserves data extraction")
    func zeroChecksumSkipPreservesData() throws {
        let builder = SyntheticCabinetBuilder()
        builder.bypassChecksumCalculation = true // forces csum = 0
        let content = Data("Arbitrary payload with csum == 0 skip verified.".utf8)
        builder.addFile(path: "skip.txt", content: content, compression: .none)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 1)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("skip.txt")) == content)
    }
}

// MARK: - Empirical Challenge 4: Mixed Multi-Folder Archives (NONE + MSZIP)

@Suite("Empirical Challenge 4: Mixed Multi-Folder Archives")
struct MixedMultiFolderChallengeTests {

    @Test("4-folder alternating compression modes (MSZIP, NONE, MSZIP, NONE)")
    func fourFolderAlternatingCompressionModes() throws {
        let builder = SyntheticCabinetBuilder()

        let f1 = Data("[Version]\nSignature=\"$Windows NT$\"\nClass=Net\n".utf8)
        let f2 = Data(repeating: 0x90, count: 2048)
        let f3 = Data("Uncompressed Readme documentation text.".utf8)
        let f4 = Data("Uncompressed License Agreement.\nAll rights reserved.\n".utf8)
        let f5 = Data(repeating: 0x30, count: 4096) // catalog
        let f6 = Data((0..<8000).map { UInt8(($0 * 7 + 3) & 0xFF) }) // driver payload
        let f7 = Data("sha256_checksum_manifest_listing".utf8)

        // Folder 0: MSZIP
        builder.addFile(path: "net/net.inf", content: f1, folderIndex: 0, compression: .mszip)
        builder.addFile(path: "net/net.sys", content: f2, folderIndex: 0, compression: .mszip)

        // Folder 1: NONE
        builder.addFile(path: "docs/readme.txt", content: f3, folderIndex: 1, compression: .none)
        builder.addFile(path: "docs/license.txt", content: f4, folderIndex: 1, compression: .none)

        // Folder 2: MSZIP
        builder.addFile(path: "sec/catalog.cat", content: f5, folderIndex: 2, compression: .mszip)
        builder.addFile(path: "sec/payload.bin", content: f6, folderIndex: 2, compression: .mszip)

        // Folder 3: NONE
        builder.addFile(path: "meta/manifest.sha", content: f7, folderIndex: 3, compression: .none)

        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        #expect(reader.folders.count == 4)
        #expect(reader.folders[0].compressionMethod == CabinetCompressionMethod.mszip)
        #expect(reader.folders[1].compressionMethod == CabinetCompressionMethod.none)
        #expect(reader.folders[2].compressionMethod == CabinetCompressionMethod.mszip)
        #expect(reader.folders[3].compressionMethod == CabinetCompressionMethod.none)
        #expect(reader.files.count == 7)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 7)

        #expect(try Data(contentsOf: tempDir.appendingPathComponent("net/net.inf")) == f1)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("net/net.sys")) == f2)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("docs/readme.txt")) == f3)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("docs/license.txt")) == f4)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("sec/catalog.cat")) == f5)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("sec/payload.bin")) == f6)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("meta/manifest.sha")) == f7)
    }

    @Test("Folder decompressor dictionary isolation across consecutive MSZIP folders")
    func folderDecompressorDictionaryIsolation() throws {
        let builder = SyntheticCabinetBuilder()

        // If Folder 1 inherited dictionary from Folder 0, decompression could produce corrupted state or desync
        let patternA = Data("PATTERN_A_IN_FOLDER_0_ONLY".utf8)
        let patternB = Data("PATTERN_B_IN_FOLDER_1_ONLY".utf8)

        builder.addFile(path: "f0/a.txt", content: patternA, folderIndex: 0, compression: .mszip)
        builder.addFile(path: "f1/b.txt", content: patternB, folderIndex: 1, compression: .mszip)

        let cabData = try builder.build()
        let reader = try CabinetArchiveReader(data: cabData)
        #expect(reader.folders.count == 2)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 2)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("f0/a.txt")) == patternA)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("f1/b.txt")) == patternB)
    }
}

// MARK: - Empirical Challenge 5: Exact File Metadata (DOS Timestamps & Attributes)

@Suite("Empirical Challenge 5: File Metadata Integrity")
struct FileMetadataChallengeTests {

    @Test("Exact DOS timestamp boundary parsing")
    func exactDOSTimestampBoundaries() throws {
        let builder = SyntheticCabinetBuilder()

        // 1. Current Target Date: 2026-10-20 14:30:28
        // Year offset = 2026 - 1980 = 46. Month = 10. Day = 20.
        // date = (46 << 9) | (10 << 5) | 20 = 23892 = 0x5D54
        // Hours = 14. Minutes = 30. Seconds/2 = 14.
        // time = (14 << 11) | (30 << 5) | 14 = 29646 = 0x73CE
        let content1 = Data("File 1 timestamp test".utf8)
        builder.folders.append(SyntheticFolderDefinition(compression: .none, files: [
            SyntheticTestFile(relativePath: "current.txt", data: content1, attributes: 0x0020, date: 0x5D54, time: 0x73CE)
        ]))

        // 2. Epoch Boundary: 1980-01-01 00:00:00
        // Year offset = 0. Month = 1. Day = 1. date = (0 << 9) | (1 << 5) | 1 = 33 = 0x0021
        // Hours = 0. Minutes = 0. Seconds = 0. time = 0x0000
        let content2 = Data("Epoch file timestamp test".utf8)
        builder.folders[0].files.append(
            SyntheticTestFile(relativePath: "epoch.txt", data: content2, attributes: 0x0020, date: 0x0021, time: 0x0000)
        )

        // 3. Upper Boundary: 2107-12-31 23:59:58
        // Year offset = 127. Month = 12. Day = 31. date = (127 << 9) | (12 << 5) | 31 = 65439 = 0xFFDF
        // Hours = 23. Minutes = 59. Seconds/2 = 29. time = (23 << 11) | (59 << 5) | 29 = 49021 = 0xBF7D
        let content3 = Data("Upper boundary timestamp test".utf8)
        builder.folders[0].files.append(
            SyntheticTestFile(relativePath: "upper.txt", data: content3, attributes: 0x0020, date: 0xFFDF, time: 0xBF7D)
        )

        let cabData = try builder.build()
        let reader = try CabinetArchiveReader(data: cabData)

        #expect(reader.files.count == 3)

        let fCurrent = try #require(reader.files.first { $0.fileName == "current.txt" })
        #expect(fCurrent.date == 0x5D54)
        #expect(fCurrent.time == 0x73CE)

        let fEpoch = try #require(reader.files.first { $0.fileName == "epoch.txt" })
        #expect(fEpoch.date == 0x0021)
        #expect(fEpoch.time == 0x0000)

        let fUpper = try #require(reader.files.first { $0.fileName == "upper.txt" })
        #expect(fUpper.date == 0xFFDF)
        #expect(fUpper.time == 0xBF7D)
    }

    @Test("Exact DOS file attributes bitfield preservation")
    func exactDOSFileAttributesPreservation() throws {
        let builder = SyntheticCabinetBuilder()

        // Test combination of standard attributes: ReadOnly (0x01) | Hidden (0x02) | System (0x04) | Archive (0x20)
        let compositeAttribs: UInt16 = 0x0001 | 0x0002 | 0x0004 | 0x0020 // 0x0027
        builder.folders.append(SyntheticFolderDefinition(compression: .none, files: [
            SyntheticTestFile(relativePath: "system_driver.sys", data: Data("driver".utf8), attributes: compositeAttribs)
        ]))

        // Test Execute attribute: 0x0040
        builder.folders[0].files.append(
            SyntheticTestFile(relativePath: "setup.exe", data: Data("executable".utf8), attributes: 0x0040)
        )

        let cabData = try builder.build()
        let reader = try CabinetArchiveReader(data: cabData)

        let fDriver = try #require(reader.files.first { $0.fileName == "system_driver.sys" })
        #expect(fDriver.attributes == compositeAttribs)
        let driverOpts = CabinetFileAttributes(rawValue: fDriver.attributes)
        #expect(driverOpts.contains(.readOnly))
        #expect(driverOpts.contains(.hidden))
        #expect(driverOpts.contains(.system))
        #expect(driverOpts.contains(.archive))
        #expect(!driverOpts.contains(.execute))

        let fExe = try #require(reader.files.first { $0.fileName == "setup.exe" })
        #expect(fExe.attributes == 0x0040)
        let exeOpts = CabinetFileAttributes(rawValue: fExe.attributes)
        #expect(exeOpts.contains(.execute))
    }

    @Test("UTF-8 filename attribute (0x0080) decodes international path")
    func utf8FilenameAttributeDecodesPath() throws {
        let builder = SyntheticCabinetBuilder()
        let unicodePath = "drivers/réseau/pilote_intégré.inf"
        let content = Data("[Version]\nSignature=\"$Windows NT$\"\n".utf8)

        builder.folders.append(SyntheticFolderDefinition(compression: .none, files: [
            SyntheticTestFile(relativePath: unicodePath, data: content, attributes: 0x0080 | 0x0020)
        ]))

        let cabData = try builder.build()
        let reader = try CabinetArchiveReader(data: cabData)

        #expect(reader.files.count == 1)
        #expect(reader.files[0].fileName == unicodePath)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 1)
        #expect(extracted[0].fileName == unicodePath)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent(unicodePath)) == content)
    }

    @Test("Reparse point attribute (0x0400) is strictly rejected")
    func reparsePointAttributeIsStrictlyRejected() throws {
        let builder = SyntheticCabinetBuilder()
        builder.folders.append(SyntheticFolderDefinition(compression: .none, files: [
            SyntheticTestFile(relativePath: "symlink.txt", data: Data("link".utf8), attributes: 0x0400)
        ]))

        let cabData = try builder.build()

        #expect(throws: CabinetError.pathTraversalDetected("Reparse point or symbolic link attribute 0x0400 is forbidden: symlink.txt")) {
            _ = try CabinetArchiveReader(data: cabData)
        }
    }
}

// MARK: - Empirical Challenge 6: Boundary Slicing, Reserve Checksums & Quotas

@Suite("Empirical Challenge 6: Boundary Slicing, Reserve Checksums & Quotas")
struct BoundarySlicingAndQuotaChallengeTests {

    @Test("Exact 2-byte file straddling CFDATA block boundary (1 byte in Block 0, 1 byte in Block 1)")
    func exactTwoByteFileStraddlingBlockBoundary() throws {
        let builder = SyntheticCabinetBuilder()
        builder.customBlockSize = 32768

        // File 1: 32,767 bytes filling block 0 up to the last byte with varying bytes
        let f1Data = Data((0..<32767).map { UInt8(($0 &* 17 &+ 5) & 0xFF) })
        // File 2: 2 bytes — byte 0 in Block 0 (offset 32767), byte 1 in Block 1 (offset 0)
        let f2Data = Data([0xDE, 0xAD])
        // File 3: 100 bytes in Block 1
        let f3Data = Data(repeating: 0x42, count: 100)

        builder.addFile(path: "fill.bin", content: f1Data, compression: .mszip)
        builder.addFile(path: "straddle.bin", content: f2Data, compression: .mszip)
        builder.addFile(path: "tail.bin", content: f3Data, compression: .mszip)

        let cabData = try builder.build()
        let reader = try CabinetArchiveReader(data: cabData)
        #expect(reader.folders[0].cCFData == 2)
        #expect(reader.files.count == 3)
        #expect(reader.files[1].uoffFolderStart == 32767)
        #expect(reader.files[1].uncompressedSize == 2)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 3)

        let diskStraddle = try Data(contentsOf: tempDir.appendingPathComponent("straddle.bin"))
        #expect(diskStraddle == f2Data)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("fill.bin")) == f1Data)
        #expect(try Data(contentsOf: tempDir.appendingPathComponent("tail.bin")) == f3Data)
    }

    @Test("Longitudinal checksum with variable data reserve sizes (cbCFData = 1, 2, 3, 7)")
    func longitudinalChecksumWithVariableDataReserve() throws {
        for resSize in [UInt8(1), UInt8(2), UInt8(3), UInt8(7)] {
            let builder = SyntheticCabinetBuilder()
            builder.reserveLengths = (header: 8, folder: 2, data: resSize)
            builder.bypassChecksumCalculation = false

            let payload = Data("Cabinet data block with cbCFData=\(resSize) reserve padding.".utf8)
            builder.addFile(path: "res_\(resSize).txt", content: payload, compression: .none)

            let cabData = try builder.build()
            let reader = try CabinetArchiveReader(data: cabData)
            #expect(reader.header.cbCFData == resSize)

            let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let extracted = try reader.extract(to: tempDir)
            #expect(extracted.count == 1)
            #expect(try Data(contentsOf: tempDir.appendingPathComponent("res_\(resSize).txt")) == payload)
        }
    }

    @Test("Decompression ratio boundary: exact quota boundary rejection")
    func decompressionRatioBoundaryRejection() throws {
        let builder = SyntheticCabinetBuilder()
        let content = Data("Normal payload text string.".utf8)
        builder.addFile(path: "text.txt", content: content, compression: .none)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 1)

        let zeroRatioQuota = CabinetExtractionQuota(maxCompressionRatio: 0)
        #expect(throws: CabinetError.quotaExceeded("Decompression ratio exceeds quota ratio 0:1")) {
            _ = try reader.extract(to: tempDir, quota: zeroRatioQuota)
        }
    }

    @Test("100 distinct files extracted in a single multi-block archive")
    func oneHundredDistinctFilesExtraction() throws {
        let builder = SyntheticCabinetBuilder()
        builder.customBlockSize = 8192

        var fileMap: [String: Data] = [:]
        for i in 1...100 {
            let path = String(format: "drivers/pack_%03d/item_%03d.dat", i / 10, i)
            let data = Data((0..<(50 + i * 5)).map { UInt8(($0 * 17 + i) & 0xFF) })
            fileMap[path] = data
            builder.addFile(path: path, content: data, compression: .mszip)
        }

        let cabData = try builder.build()
        let reader = try CabinetArchiveReader(data: cabData)
        #expect(reader.files.count == 100)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == 100)

        for (path, expectedData) in fileMap {
            let diskData = try Data(contentsOf: tempDir.appendingPathComponent(path))
            #expect(diskData == expectedData)
        }
    }
}
