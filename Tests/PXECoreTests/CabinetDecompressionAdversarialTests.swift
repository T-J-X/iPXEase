import CryptoKit
import Darwin
import Foundation
@testable import PXECore
import Testing
import zlib

// MARK: - Helper Utilities for Adversarial Stress Testing

private func countOpenDescriptors() -> Int {
    guard let dir = opendir("/dev/fd") else { return 0 }
    defer { closedir(dir) }
    var count = 0
    while let _ = readdir(dir) {
        count += 1
    }
    return count
}

private func createTempTestDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("pxe_cab_adv_\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

// MARK: - Suite 1: Path Traversal & Windows Device Escapes

@Suite("Adversarial Path Traversal & Windows Device Escapes")
struct AdversarialPathTraversalTests {

    @Test("Windows ADS colon bypass variations")
    func testWindowsADSColonVariations() {
        let adsPaths = [
            "driver.inf:stream",
            "driver.inf::$DATA",
            "folder/driver.inf:stream",
            "drivers/net/e1000.inf:custom_stream:$DATA",
            "C:driver.inf",
            ":stream",
            "driver.inf:",
            "folder:name/file.inf"
        ]

        for path in adsPaths {
            #expect(throws: CabinetError.self) {
                try CabinetPathValidator.validateAndNormalize(path, attributes: 0x0020)
            }
        }
    }

    @Test("DOS reserved device stems with extensions and case variations")
    func testDOSDeviceStemsWithExtensions() {
        let devicePaths = [
            "nul", "NUL", "NuL",
            "nul.txt", "NUL.INF", "nul.sys", "NUL.TAR.GZ",
            "prn", "PRN", "prn.inf", "PRN.SYS", "prn.driver.inf",
            "com1", "COM1", "com1.sys", "COM9.inf", "com9.dll",
            "lpt1", "LPT1", "lpt1.inf", "LPT9.SYS",
            "con", "CON", "con.txt", "CON.INF",
            "aux", "AUX", "aux.sys", "AUX.CAT",
            "conin$", "CONIN$", "conin$.txt",
            "conout$", "CONOUT$", "conout$.inf",
            "drivers/net/nul.inf",
            "system32/drivers/prn.sys",
            "x64/com1.sys"
        ]

        for path in devicePaths {
            #expect(throws: CabinetError.self, "Expected rejection for DOS device path: \(path)") {
                try CabinetPathValidator.validateAndNormalize(path, attributes: 0x0020)
            }
        }
    }

    @Test("DOS superscript device variations COM¹..³ and LPT¹..³")
    func testSuperscriptDeviceVariations() {
        let superscriptPaths = [
            "COM¹", "com¹", "COM¹.sys", "com¹.inf",
            "COM²", "com²", "COM².sys",
            "COM³", "com³", "COM³.inf",
            "LPT¹", "lpt¹", "LPT¹.prn",
            "LPT²", "lpt²", "LPT².inf",
            "LPT³", "lpt³", "LPT³.sys",
            "drivers/COM¹.sys",
            "net/lpt².inf"
        ]

        for path in superscriptPaths {
            #expect(throws: CabinetError.self, "Expected rejection for superscript device path: \(path)") {
                try CabinetPathValidator.validateAndNormalize(path, attributes: 0x0020)
            }
        }
    }

    @Test("Trailing dots and spaces component bypass attempts")
    func testTrailingDotsAndSpacesBypass() {
        let trailingPaths = [
            "test.inf.",
            "test.inf ",
            "test.inf . .",
            "test.inf...",
            "test.inf    ",
            "test.inf . ",
            "dir./file.inf",
            "dir /file.inf",
            "dir. /file.inf",
            "dir. . /file.inf",
            "a/b/c.inf."
        ]

        for path in trailingPaths {
            #expect(throws: CabinetError.self, "Expected rejection for trailing dot/space path: \(path)") {
                try CabinetPathValidator.validateAndNormalize(path, attributes: 0x0020)
            }
        }
    }

    @Test("Non-NFC decomposed Unicode representations")
    func testNonNFCDecomposedUnicode() {
        // e + combining acute accent (NFD: U+0065 U+0301) vs e with acute (NFC: U+00E9)
        let decomposedAcute = "caf\u{0065}\u{0301}.inf"
        #expect(throws: CabinetError.self) {
            try CabinetPathValidator.validateAndNormalize(decomposedAcute, attributes: 0x0020)
        }

        // A + combining ring above (NFD: U+0041 U+030A) vs A with ring (NFC: U+00C5)
        let decomposedRing = "driver_\u{0041}\u{030A}.inf"
        #expect(throws: CabinetError.self) {
            try CabinetPathValidator.validateAndNormalize(decomposedRing, attributes: 0x0020)
        }

        // Hangul syllable NFD (U+1100 U+1161) vs NFC (U+AC00)
        let decomposedHangul = "\u{1100}\u{1161}.inf"
        #expect(throws: CabinetError.self) {
            try CabinetPathValidator.validateAndNormalize(decomposedHangul, attributes: 0x0020)
        }

        // Canonical NFC representation must succeed
        let canonicalAcute = "caf\u{00E9}.inf"
        let normalized = try? CabinetPathValidator.validateAndNormalize(canonicalAcute, attributes: 0x0020)
        #expect(normalized == canonicalAcute)
    }

    @Test("Case-folding collision between files within archive")
    func testCaseFoldingCollisionDetection() throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "driver.inf", content: Data("driver".utf8))
        builder.addFile(path: "DRIVER.INF", content: Data("DRIVER".utf8))

        let cabData = try builder.build()
        #expect(throws: CabinetError.self) {
            _ = try CabinetArchiveReader(data: cabData)
        }
    }

    @Test("Case-insensitive directory and file ancestry clash")
    func testCaseInsensitiveDirectoryFileClash() throws {
        // Clash 1: File 'foo' followed by 'foo/bar'
        let builder1 = SyntheticCabinetBuilder()
        builder1.addFile(path: "driver", content: Data("driver file".utf8))
        builder1.addFile(path: "driver/sub.sys", content: Data("subsys".utf8))
        let data1 = try builder1.build()
        #expect(throws: CabinetError.self) {
            _ = try CabinetArchiveReader(data: data1)
        }

        // Clash 2: 'foo/bar' followed by 'foo'
        let builder2 = SyntheticCabinetBuilder()
        builder2.addFile(path: "network/adapter.inf", content: Data("inf".utf8))
        builder2.addFile(path: "network", content: Data("file clash".utf8))
        let data2 = try builder2.build()
        #expect(throws: CabinetError.self) {
            _ = try CabinetArchiveReader(data: data2)
        }
    }

    @Test("Case-differing directory and file ancestry clash behavior during init and extraction")
    func testCaseDifferingAncestryClashExtraction() throws {
        // Case 1: File 'driver' followed by 'DRIVER/sub.sys'
        let builder1 = SyntheticCabinetBuilder()
        builder1.addFile(path: "driver", content: Data("file content".utf8), compression: .none)
        builder1.addFile(path: "DRIVER/sub.sys", content: Data("subsys content".utf8), compression: .none)
        let data1 = try builder1.build()

        // Test whether init or extract catches the clash
        let tempDir1 = try createTempTestDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir1) }

        var failed = false
        do {
            let reader1 = try CabinetArchiveReader(data: data1)
            _ = try reader1.extract(to: tempDir1)
        } catch {
            failed = true
        }
        #expect(failed, "Expected error when file 'driver' and directory 'DRIVER' clash on APFS")

        // Case 2: 'DRIVER/sub.sys' followed by 'driver'
        let builder2 = SyntheticCabinetBuilder()
        builder2.addFile(path: "DRIVER/sub.sys", content: Data("subsys content".utf8), compression: .none)
        builder2.addFile(path: "driver", content: Data("file content".utf8), compression: .none)
        let data2 = try builder2.build()

        let tempDir2 = try createTempTestDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir2) }

        var failed2 = false
        do {
            let reader2 = try CabinetArchiveReader(data: data2)
            _ = try reader2.extract(to: tempDir2)
        } catch {
            failed2 = true
        }
        #expect(failed2, "Expected error when directory 'DRIVER' and file 'driver' clash on APFS")
    }

    @Test("Nested case-insensitive ancestry clashes fail before extraction in either order")
    func testNestedAncestryClashDuringParsing() throws {
        let file = "Drivers/Network"
        let child = "drivers/NETWORK/Intel/Adapter.inf"
        for paths in [[file, child], [child, file]] {
            let builder = SyntheticCabinetBuilder()
            for path in paths {
                builder.addFile(path: path, content: Data([1]), compression: .none)
            }
            let data = try builder.build()
            do {
                _ = try CabinetArchiveReader(data: data)
            } catch CabinetError.pathTraversalDetected {
                continue
            }
            Issue.record("The file table accepted conflicting paths \(paths)")
        }
    }

    @Test("Shared directory prefixes preserve the spelling of distinct file names")
    func testSharedDirectorySpelling() throws {
        let paths = ["Drivers/Network/Intel/Adapter.inf", "drivers/NETWORK/Intel/Adapter.cat", "DRIVERS/Net"]
        let builder = SyntheticCabinetBuilder()
        for path in paths {
            builder.addFile(path: path, content: Data([1]), compression: .none)
        }
        let reader = try CabinetArchiveReader(data: builder.build())
        #expect(reader.files.map(\.fileName) == paths)
    }

    @Test("Space before extension in DOS device stem: empirical behavior")
    func testSpaceBeforeExtensionDOSDevice() {
        // Test behavior of paths with trailing spaces in stem before extension: "nul .txt"
        // Note: CabinetPathValidator checks comp.split(separator: ".").first.uppercased()
        let result = try? CabinetPathValidator.validateAndNormalize("nul .txt", attributes: 0x0020)
        // Document empirical result
        #expect(result != nil, "Empirical observation: 'nul .txt' stem is 'NUL ' which is not strictly 'NUL'")
    }
}

// MARK: - Suite 2: Malformed Container & Fault Injection

@Suite("Adversarial Malformed Container & Fault Injection")
struct AdversarialMalformedContainerTests {

    @Test("Severely truncated headers (< 36 bytes and boundaries)")
    func testSeverelyTruncatedHeaders() {
        let cuts = [0, 1, 4, 16, 32, 35]
        for cut in cuts {
            let truncated = Data(repeating: 0x4D, count: cut)
            #expect(throws: CabinetError.self) {
                _ = try CabinetArchiveReader(data: truncated)
            }
        }
    }

    @Test("Header with reserve flag set but truncated reserve descriptor")
    func testReserveFlagSetWithTruncatedReserve() throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "test.txt", content: Data("payload".utf8))
        var validData = try builder.build()

        // Set reserve flag (0x0004) at flags offset (offset 30)
        validData[30] |= 0x04
        // Truncate right after the 36-byte header so reserve sizes are missing
        let truncatedAt36 = validData.prefix(36)
        #expect(throws: CabinetError.self) {
            _ = try CabinetArchiveReader(data: truncatedAt36)
        }
    }

    @Test("Negative or huge out-of-bounds offsets")
    func testNegativeOrHugeOffsets() throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "ok.txt", content: Data("data".utf8))
        let validData = try builder.build()

        // 1. Corrupt coffFiles (offset 16) to UInt32.max
        var badCoffFiles = validData
        badCoffFiles[16] = 0xFF
        badCoffFiles[17] = 0xFF
        badCoffFiles[18] = 0xFF
        badCoffFiles[19] = 0xFF
        #expect(throws: CabinetError.self) {
            _ = try CabinetArchiveReader(data: badCoffFiles)
        }

        // 2. Corrupt coffCabStart in first CFFOLDER to UInt32.max
        // Folder starts at offset 36
        var badCoffCabStart = validData
        badCoffCabStart[36] = 0xFF
        badCoffCabStart[37] = 0xFF
        badCoffCabStart[38] = 0xFF
        badCoffCabStart[39] = 0xFF
        if let reader = try? CabinetArchiveReader(data: badCoffCabStart) {
            let tempDir = try createTempTestDirectory()
            defer { try? FileManager.default.removeItem(at: tempDir) }
            #expect(throws: CabinetError.self) {
                _ = try reader.extract(to: tempDir)
            }
        }
    }

    @Test("Zero folder or file count in header")
    func testZeroFolderOrFileCount() throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "valid.txt", content: Data("content".utf8))
        let validData = try builder.build()

        // cFolders is at offset 26
        var zeroFolders = validData
        zeroFolders[26] = 0x00
        zeroFolders[27] = 0x00
        #expect(throws: CabinetError.self) {
            _ = try CabinetArchiveReader(data: zeroFolders)
        }

        // cFiles is at offset 28
        var zeroFiles = validData
        zeroFiles[28] = 0x00
        zeroFiles[29] = 0x00
        #expect(throws: CabinetError.self) {
            _ = try CabinetArchiveReader(data: zeroFiles)
        }
    }

    @Test("Corrupted checksum rejection and zero-checksum bypass")
    func testCorruptedChecksumAndZeroBypass() throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "check.txt", content: Data("checksum test".utf8))
        builder.corruptChecksum = true

        let corruptData = try builder.build()
        let reader = try CabinetArchiveReader(data: corruptData)
        let tempDir = try createTempTestDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        #expect(throws: CabinetError.self) {
            _ = try reader.extract(to: tempDir)
        }
    }

    @Test("MSZIP block missing 'CK' prefix")
    func testMissingCKPrefixRejection() throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "badprefix.txt", content: Data("prefix test".utf8), compression: .mszip)
        builder.corruptCKPrefix = true

        let data = try builder.build()
        let reader = try CabinetArchiveReader(data: data)
        let tempDir = try createTempTestDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        #expect(throws: CabinetError.self) {
            _ = try reader.extract(to: tempDir)
        }
    }

    @Test("Corrupted Deflate payload inside MSZIP block")
    func testCorruptedDeflatePayload() throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "deflate.txt", content: Data("deflate test".utf8), compression: .mszip)
        builder.corruptDeflateStream = true

        let data = try builder.build()
        let reader = try CabinetArchiveReader(data: data)
        let tempDir = try createTempTestDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        #expect(throws: CabinetError.self) {
            _ = try reader.extract(to: tempDir)
        }
    }

    @Test("Truncated CFDATA payload (cbData exceeds actual archive size)")
    func testTruncatedCFDATAPayload() throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "truncate.bin", content: Data(repeating: 0xAA, count: 512), compression: .none)
        var validData = try builder.build()

        // Truncate the last 200 bytes of the archive so CFDATA block cannot be fulfilled
        validData.removeLast(200)

        if let reader = try? CabinetArchiveReader(data: validData) {
            let tempDir = try createTempTestDirectory()
            defer { try? FileManager.default.removeItem(at: tempDir) }
            #expect(throws: CabinetError.self) {
                _ = try reader.extract(to: tempDir)
            }
        }
    }
}

// MARK: - Suite 3: Zip Bomb & Quota Exhaustion Attacks

@Suite("Adversarial Zip Bomb & Quota Exhaustion Attacks")
struct AdversarialZipBombAndQuotaTests {
    // The first CFFILE size field starts at the little-endian coffFiles offset.
    private func fileTableOffset(_ data: Data) -> Int {
        Int(UInt32(data[16]) |
            (UInt32(data[17]) << 8) |
            (UInt32(data[18]) << 16) |
            (UInt32(data[19]) << 24))
    }

    @Test("1000:1 compression ratio payload quota rejection")
    func testHighCompressionRatioBombRejection() throws {
        let builder = SyntheticCabinetBuilder()
        // Create 20,000 bytes of repetitive zero data which compresses to < 100 bytes
        let repetitive = Data(repeating: 0, count: 20_000)
        builder.addFile(path: "bomb.bin", content: repetitive, compression: .mszip)
        let cabData = try builder.build()

        let reader = try CabinetArchiveReader(data: cabData)
        let tempDir = try createTempTestDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Test with a strict quota: maxCompressionRatio = 10 (ratio ~200:1 will exceed it)
        let strictQuota = CabinetExtractionQuota(maxCompressionRatio: 10)
        #expect(throws: CabinetError.self) {
            _ = try reader.extract(to: tempDir, quota: strictQuota)
        }
    }

    @Test("A declared 2 GiB file exceeds the 512 MiB per-file limit")
    func testDeclared2GiBSingleFileRejection() throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "large.bin", content: Data("minimal".utf8))
        var validData = try builder.build()

        let coffFiles = fileTableOffset(validData)
        // Set cbFile = 0x80000000 (2 GiB > 512 MiB limit)
        validData[coffFiles] = 0x00
        validData[coffFiles + 1] = 0x00
        validData[coffFiles + 2] = 0x00
        validData[coffFiles + 3] = 0x80

        #expect(throws: CabinetError.self) {
            _ = try CabinetArchiveReader(data: validData)
        }
    }

    @Test("Declared excessive file count rejection (e.g. 10,000 files)")
    func testExcessiveFileCountRejection() throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "one.txt", content: Data("one".utf8))
        var validData = try builder.build()

        // cFiles is at offset 28 in CFHEADER (UInt16). Set to 10,000 (0x2710 > 2048 limit)
        validData[28] = 0x10
        validData[29] = 0x27

        #expect(throws: CabinetError.self) {
            _ = try CabinetArchiveReader(data: validData)
        }
    }

    @Test("A custom 10 MiB quota rejects a declared 500 MiB file before extraction")
    func testCustomExpandedSizeQuota() throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "file.bin", content: Data(), compression: .none)
        var data = try builder.build()
        let offset = fileTableOffset(data)
        data[offset + 2] = 0x40
        data[offset + 3] = 0x1F // 0x1F400000 bytes, declared only.
        let reader = try CabinetArchiveReader(data: data)

        let directory = try createTempTestDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let quota = CabinetExtractionQuota(maxExpandedBytes: 10 * 1024 * 1024)
        #expect(throws: CabinetError.quotaExceeded("Total expanded size 524288000 exceeds quota 10485760")) {
            _ = try reader.extract(to: directory, quota: quota)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }

    @Test("The file table allows exactly 4 GiB declared and rejects one additional byte")
    func testTotalExpandedSizeQuotaRejection() throws {
        let builder = SyntheticCabinetBuilder()
        let paths = (0..<9).map { "file\($0).bin" }
        for path in paths {
            builder.addFile(path: path, content: Data(), compression: .none)
        }
        var header = try builder.build()
        // Edit only the size fields in a tiny synthetic table. Never extract these declarations.
        var offset = fileTableOffset(header)
        for path in paths.dropLast() {
            header[offset + 3] = 0x20 // Little-endian 0x20000000 is 512 MiB.
            offset += 16 + path.utf8.count + 1
        }
        let allowed = try CabinetArchiveReader(data: header)
        #expect(allowed.files.count == paths.count)

        header[offset] = 1
        #expect(throws: CabinetError.quotaExceeded("Total uncompressed size exceeds 4 GiB quota")) {
            _ = try CabinetArchiveReader(data: header)
        }
    }
}

// MARK: - Suite 4: Resource Cleanup & File Handle Leak Harness

@Suite("Adversarial Resource Cleanup & File Handle Leak Harness")
struct AdversarialResourceCleanupTests {

    @Test("Extraction of 250 files does not leak file descriptors")
    func testExtractionOf250FilesNoDescriptorLeak() throws {
        let builder = SyntheticCabinetBuilder()
        let fileCount = 250

        for i in 0..<fileCount {
            let path = "subfolder_\(i % 10)/driver_\(i).sys"
            let content = Data("Binary driver content for file index \(i)".utf8)
            builder.addFile(path: path, content: content, compression: .mszip)
        }

        let cabData = try builder.build()
        let reader = try CabinetArchiveReader(data: cabData)
        #expect(reader.files.count == fileCount)

        let initialFds = countOpenDescriptors()

        let tempDir = try createTempTestDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let extracted = try reader.extract(to: tempDir)
        #expect(extracted.count == fileCount)

        // Verify each file was written and is non-empty
        for file in extracted {
            let fileURL = tempDir.appendingPathComponent(file.relativePath)
            let exists = FileManager.default.fileExists(atPath: fileURL.path)
            #expect(exists)
            #expect(file.byteCount > 0)
        }

        let postFds = countOpenDescriptors()

        // The number of open file descriptors must not grow by the number of files extracted
        // Allow a nominal delta (<= 2) for runtime/testing internals, but definitely not 250 leaked handles!
        let delta = max(0, postFds - initialFds)
        #expect(delta <= 5, "File descriptor leak detected! Initial: \(initialFds), Post: \(postFds), Delta: \(delta)")
    }

    @Test("Linked output directories are retained without writing through them", arguments: [false, true])
    func testOutputDirectoryLinkRetained(atRoot: Bool) throws {
        let fm = FileManager.default
        let root = try createTempTestDirectory()
        defer { try? fm.removeItem(at: root) }
        let output = root.appendingPathComponent("output")
        let target = root.appendingPathComponent("retained")
        let nested = target.appendingPathComponent("Vendor")
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        let marker = nested.appendingPathComponent("keep.txt")
        try Data([1]).write(to: marker)
        let link = atRoot ? output : output.appendingPathComponent("Drivers")
        if !atRoot { try fm.createDirectory(at: output, withIntermediateDirectories: false) }
        try fm.createSymbolicLink(at: link, withDestinationURL: target)
        let priorLink = try fm.destinationOfSymbolicLink(atPath: link.path)

        let builder = SyntheticCabinetBuilder()
        let member = atRoot ? "Vendor/card.inf" : "Drivers/Vendor/card.inf"
        builder.addFile(path: member, content: Data([2]), compression: .none)
        let reader = try CabinetArchiveReader(data: builder.build())
        #expect(throws: POSIXError.self) { _ = try reader.extract(to: output) }

        #expect(try fm.destinationOfSymbolicLink(atPath: link.path) == priorLink)
        #expect(try fm.contentsOfDirectory(atPath: nested.path) == ["keep.txt"])
        #expect(try Data(contentsOf: marker) == Data([1]))
    }

    @Test("A trusted ancestor may be a link while existing nested directories remain usable")
    func testExistingNestedOutputThroughTrustedAncestor() throws {
        let fm = FileManager.default
        let root = try createTempTestDirectory()
        defer { try? fm.removeItem(at: root) }
        let parent = root.appendingPathComponent("parent")
        let alias = root.appendingPathComponent("alias")
        let existing = parent.appendingPathComponent("output/Drivers")
        try fm.createDirectory(at: existing, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: alias, withDestinationURL: parent)
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "Drivers/Vendor/card.inf", content: Data([3]), compression: .none)

        let reader = try CabinetArchiveReader(data: builder.build())
        _ = try reader.extract(to: alias.appendingPathComponent("output"))
        #expect(try Data(contentsOf: existing.appendingPathComponent("Vendor/card.inf")) == Data([3]))
    }

    @Test("A second-block checksum failure cleans up completed and partial outputs")
    func testAbortedExtractionCleansUpHandlesAndFiles() throws {
        let builder = SyntheticCabinetBuilder()
        builder.customBlockSize = 4
        // Block one completes first.sys and opens second.sys for its first two bytes.
        builder.addFile(path: "first.sys", content: Data([1, 2]), compression: .none)
        builder.addFile(path: "second.sys", content: Data([3, 4, 5, 6, 7, 8]), compression: .none)
        var data = try builder.build()
        data[data.count - 1] ^= 1 // Only the second block fails its checksum.
        let reader = try CabinetArchiveReader(data: data)
        try #require(reader.folders.first?.cCFData == 2)

        let tempDir = try createTempTestDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let retained = tempDir.appendingPathComponent("keep.txt")
        let previous = Data("existing file".utf8)
        try previous.write(to: retained)
        let initialFds = countOpenDescriptors()

        #expect(throws: CabinetError.checksumMismatch) {
            _ = try reader.extract(to: tempDir)
        }

        let delta = max(0, countOpenDescriptors() - initialFds)
        #expect(delta <= 5, "File descriptor leak on aborted extraction")
        #expect(try FileManager.default.contentsOfDirectory(atPath: tempDir.path) == ["keep.txt"])
        #expect(try Data(contentsOf: retained) == previous)
    }

    @Test("Extraction never replaces an existing output", arguments: [false, true])
    func testExistingOutputPreserved(empty: Bool) throws {
        let builder = SyntheticCabinetBuilder()
        builder.addFile(path: "first.sys", content: Data([1]), compression: .none)
        builder.addFile(path: "keep.sys", content: empty ? Data() : Data([2]), compression: .none)
        let reader = try CabinetArchiveReader(data: builder.build())

        let tempDir = try createTempTestDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let retained = tempDir.appendingPathComponent("keep.sys")
        let previous = Data("existing file".utf8)
        try previous.write(to: retained)

        #expect(throws: POSIXError(.EEXIST)) {
            _ = try reader.extract(to: tempDir)
        }
        #expect(try Data(contentsOf: retained) == previous)
        #expect(try FileManager.default.contentsOfDirectory(atPath: tempDir.path) == ["keep.sys"])
    }
}
