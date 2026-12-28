import CryptoKit
import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Managed Windows driver delivery")
struct WindowsDriverPayloadImporterTests {
    @Test("VMD package bytes and original filenames survive import, including UTF-16 INF")
    func importsFaithfully() throws {
        let fixture = try DriverPayloadFixture()
        defer { fixture.remove() }
        let original = try fixture.sourceBytes()
        let reference = try fixture.importPackage()
        let manifest = try WindowsDriverPayloadImporter.resolveAndValidate(reference, libraryRoot: fixture.library)
        #expect(manifest.sourceID == fixture.sourceID)
        #expect(manifest.infFilename == "iaStorVD.inf")
        #expect(Set(manifest.files.map(\.filename)) == Set(original.keys))
        #expect(reference.manifest.relativePath.rawValue == "DriverPayloads/\(fixture.sourceID.uuidString)/manifest.json")
        for file in manifest.files {
            let url = try WindowsDriverPayloadImporter.validatedURL(file: file, reference: reference, libraryRoot: fixture.library)
            let imported = try Data(contentsOf: url)
            #expect(imported == original[file.filename])
            #expect(file.byteCount == Int64(imported.count))
            #expect(file.sha256 == DriverPayloadFixture.hash(imported))
            let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber
            #expect(permissions?.intValue == 0o400)
        }
        let sourceAfter = try fixture.sourceBytes()
        #expect(sourceAfter == original)
    }

    @Test("a different flat x64 INF package can be imported without VMD filenames")
    func importsGenericFlatPackage() throws {
        let fixture = try DriverPayloadFixture(vmd: false)
        defer { fixture.remove() }
        let reference = try fixture.importPackage()
        let manifest = try WindowsDriverPayloadImporter.resolveAndValidate(reference, libraryRoot: fixture.library)
        #expect(manifest.infFilename == "example.inf")
        #expect(Set(manifest.files.map(\.filename)) == ["example.inf", "example.cat", "example.sys"])
    }

    @Test("16-file packages remain deliverable; 17 files fail before managed storage is created", arguments: [16, 17])
    func enforcesBootLoaderFileCountBeforeManagedWrites(_ fileCount: Int) throws {
        let fixture = try DriverPayloadFixture(vmd: false)
        defer { fixture.remove() }
        let additionalPayloads = (3..<fileCount).map { "payload-\($0).sys" }
        for (index, filename) in additionalPayloads.enumerated() {
            try Data(repeating: UInt8(index + 1), count: 64).write(to: fixture.source.appendingPathComponent(filename))
        }
        let inf = fixture.source.appendingPathComponent("example.inf")
        var text = try String(contentsOf: inf, encoding: .utf8)
        text += "\n" + additionalPayloads.joined(separator: "\n") + "\n"
        try text.write(to: inf, atomically: false, encoding: .utf8)
        let sourceBefore = try fixture.sourceBytes()
        #expect(sourceBefore.count == fileCount)
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.library.path).isEmpty)

        if fileCount == 16 {
            let reference = try fixture.importPackage()
            let manifest = try WindowsDriverPayloadImporter.resolveAndValidate(reference, libraryRoot: fixture.library)
            #expect(manifest.files.count == 16)
            let bootFiles = try WindowsDriverBootPreparation.wimBootFiles(
                imageID: UUID(), profileID: UUID(), manifest: manifest
            )
            #expect(bootFiles.count == 16)
        } else {
            #expect(throws: ServiceError.self) { try fixture.importPackage() }
            let payloads = fixture.library.appendingPathComponent("DriverPayloads", isDirectory: true)
            #expect(!FileManager.default.fileExists(atPath: payloads.path))
            #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.library.path).isEmpty)
        }
        #expect(try fixture.sourceBytes() == sourceBefore)
    }

    @Test("source leaf and ancestor symlinks are rejected without copying")
    func rejectsSourceSymlinks() throws {
        let fixture = try DriverPayloadFixture()
        defer { fixture.remove() }
        let leaf = fixture.source.appendingPathComponent("iaStorVD.sys")
        let saved = fixture.root.appendingPathComponent("real.sys")
        try FileManager.default.moveItem(at: leaf, to: saved)
        try FileManager.default.createSymbolicLink(at: leaf, withDestinationURL: saved)
        #expect(throws: ServiceError.self) { try fixture.importPackage() }
        try FileManager.default.removeItem(at: leaf)
        try FileManager.default.moveItem(at: saved, to: leaf)
        let alias = fixture.root.appendingPathComponent("ancestor-alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: fixture.root)
        #expect(throws: ServiceError.self) {
            try WindowsDriverPayloadImporter.importDirectory(alias.appendingPathComponent("source"), sourceID: fixture.sourceID, libraryRoot: fixture.library)
        }
        let unpublished = fixture.library.appendingPathComponent("DriverPayloads/\(fixture.sourceID.uuidString)")
        #expect(!FileManager.default.fileExists(atPath: unpublished.path))
    }

    @Test("source hardlinks and nonregular package entries are rejected")
    func rejectsHardlinksAndDirectories() throws {
        let fixture = try DriverPayloadFixture()
        defer { fixture.remove() }
        let file = fixture.source.appendingPathComponent("iaStorVD.sys")
        let alias = fixture.root.appendingPathComponent("hardlink.sys")
        #expect(link(file.path, alias.path) == 0)
        #expect(throws: ServiceError.self) { try fixture.importPackage() }
        try FileManager.default.removeItem(at: alias)
        try FileManager.default.createDirectory(at: fixture.source.appendingPathComponent("subfolder"), withIntermediateDirectories: false)
        #expect(throws: ServiceError.self) { try fixture.importPackage() }
    }

    @Test("shell metacharacters never become delivered names")
    func rejectsUnsafeNames() throws {
        let fixture = try DriverPayloadFixture(vmd: false)
        defer { fixture.remove() }
        let unsafe = fixture.source.appendingPathComponent("payload&run.exe")
        try Data([1]).write(to: unsafe)
        #expect(throws: ServiceError.self) { try fixture.importPackage() }
    }

    @Test("Windows reserved basenames and trailing dots are rejected", arguments: ["CON.sys", "COM1.dll", "payload."])
    func rejectsWindowsReservedNames(_ filename: String) throws {
        let fixture = try DriverPayloadFixture(vmd: false)
        defer { fixture.remove() }
        try Data([1]).write(to: fixture.source.appendingPathComponent(filename))
        #expect(throws: ServiceError.self) { try fixture.importPackage() }
    }

    @Test("incomplete VMD companion closure cannot be published")
    func rejectsIncompletePackage() throws {
        let fixture = try DriverPayloadFixture()
        defer { fixture.remove() }
        try FileManager.default.removeItem(at: fixture.source.appendingPathComponent("RstMwService.exe"))
        #expect(throws: (any Error).self) { try fixture.importPackage() }
        let destination = fixture.library.appendingPathComponent("DriverPayloads/\(fixture.sourceID.uuidString)")
        #expect(!FileManager.default.fileExists(atPath: destination.path))
    }

    @Test("A renamed driver stays under its original source filename in the managed package")
    func preservesRenamedCopySource() throws {
        let fixture = try DriverPayloadFixture(vmd: false)
        defer { fixture.remove() }
        let inf = fixture.source.appendingPathComponent("example.inf")
        let text = try String(contentsOf: inf, encoding: .utf8)
            .replacingOccurrences(of: "example.sys", with: "installed.sys,example.sys,,2")
        try text.write(to: inf, atomically: false, encoding: .utf8)
        let original = try fixture.sourceBytes()
        let reference = try fixture.importPackage()
        let manifest = try WindowsDriverPayloadImporter.resolveAndValidate(reference, libraryRoot: fixture.library)
        #expect(Set(manifest.files.map(\.filename)) == Set(original.keys))
        let after = try fixture.sourceBytes()
        #expect(after == original)
    }

    @Test("Flat delivery rejects incomplete copy rows and never substitutes a truncated filename",
          arguments: ["\"example.sys;variant\",example.sys,,2", "installed.sys,\"example.sys,other\",,2",
                      "installed.sys,\"example.sys"])
    func rejectsTruncatedCopyNames(_ row: String) throws {
        let fixture = try DriverPayloadFixture(vmd: false)
        defer { fixture.remove() }
        let inf = fixture.source.appendingPathComponent("example.inf")
        let text = try String(contentsOf: inf, encoding: .utf8)
            .replacingOccurrences(of: "example.sys", with: row)
        try text.write(to: inf, atomically: false, encoding: .utf8)
        #expect(throws: ServiceError.self) { try fixture.importPackage() }
        #expect(try fixture.payloadDirectoryNames().isEmpty)
    }

    @Test("missing direct CopyFiles payloads cannot pass generic inventory alone")
    func rejectsMissingDirectCopyPayload() throws {
        let fixture = try DriverPayloadFixture(vmd: false)
        defer { fixture.remove() }
        let inf = fixture.source.appendingPathComponent("example.inf")
        var text = try String(contentsOf: inf, encoding: .utf8)
        text += "\n[DirectInstall]\nCopyFiles=@missing.sys\n"
        try text.write(to: inf, atomically: false, encoding: .utf8)
        #expect(throws: ServiceError.self) { try fixture.importPackage() }
        // This rejection occurs after the valid source files were staged.
        let remainingPayloadDirectories = try fixture.payloadDirectoryNames()
        #expect(remainingPayloadDirectories.isEmpty)
    }

    @Test("source-file declarations must resolve to flat payloads")
    func rejectsMissingSourceDeclarations() throws {
        let fixture = try DriverPayloadFixture(vmd: false)
        defer { fixture.remove() }
        let inf = fixture.source.appendingPathComponent("example.inf")
        var text = try String(contentsOf: inf, encoding: .utf8)
        text += "\n[SourceDisksFiles.amd64]\nunavailable.dll=1,,,\n"
        try text.write(to: inf, atomically: false, encoding: .utf8)
        #expect(throws: ServiceError.self) { try fixture.importPackage() }
    }

    @Test("copy sections declared before their reference are still checked")
    func rejectsMissingEarlierCopySectionPayload() throws {
        let fixture = try DriverPayloadFixture(vmd: false)
        defer { fixture.remove() }
        let inf = fixture.source.appendingPathComponent("example.inf")
        let original = try String(contentsOf: inf, encoding: .utf8)
        let text = "[EarlyPayload]\nmissing.sys\n" + original + "\n[LaterInstall]\nCopyFiles=EarlyPayload\n"
        try text.write(to: inf, atomically: false, encoding: .utf8)
        #expect(throws: ServiceError.self) { try fixture.importPackage() }
    }

    @Test("per-file bounds reject sparse oversized inputs before committing")
    func rejectsOversizedFile() throws {
        let fixture = try DriverPayloadFixture()
        defer { fixture.remove() }
        let oversized = fixture.source.appendingPathComponent("iaStorVD.sys")
        let handle = try FileHandle(forWritingTo: oversized)
        try handle.truncate(atOffset: UInt64(WindowsDriverPayloadImporter.maximumFileBytes + 1))
        try handle.close()
        #expect(throws: ServiceError.self) { try fixture.importPackage() }
        let destination = fixture.library.appendingPathComponent("DriverPayloads/\(fixture.sourceID.uuidString)")
        #expect(!FileManager.default.fileExists(atPath: destination.path))
    }

    @Test("total package bound rejects individually bounded payloads")
    func rejectsOversizedPackage() throws {
        let fixture = try DriverPayloadFixture()
        defer { fixture.remove() }
        for name in ["iaStorVD.sys", "RstMwService.exe", "RstMwEventLogMsg.dll"] {
            let handle = try FileHandle(forWritingTo: fixture.source.appendingPathComponent(name))
            try handle.truncate(atOffset: 12 * 1_024 * 1_024)
            try handle.close()
        }
        #expect(throws: ServiceError.self) { try fixture.importPackage() }
    }

    @Test("managed payload mutation, hardlinks and symlinks invalidate delivery")
    func rejectsManagedMutation() throws {
        let fixture = try DriverPayloadFixture()
        defer { fixture.remove() }
        let reference = try fixture.importPackage()
        let directory = fixture.library.appendingPathComponent("DriverPayloads/\(fixture.sourceID.uuidString)")
        let file = directory.appendingPathComponent("iaStorVD.sys")
        let original = try Data(contentsOf: file)
        #expect(chmod(file.path, 0o600) == 0)
        try Data(repeating: 0xFF, count: original.count).write(to: file)
        #expect(chmod(file.path, 0o400) == 0)
        #expect(throws: ServiceError.self) {
            try WindowsDriverPayloadImporter.resolveAndValidate(reference, libraryRoot: fixture.library)
        }
        #expect(chmod(file.path, 0o600) == 0)
        try original.write(to: file)
        #expect(chmod(file.path, 0o400) == 0)
        let alias = fixture.root.appendingPathComponent("managed-alias.sys")
        #expect(link(file.path, alias.path) == 0)
        #expect(throws: ServiceError.self) {
            try WindowsDriverPayloadImporter.resolveAndValidate(reference, libraryRoot: fixture.library)
        }
        try FileManager.default.removeItem(at: alias)
        try FileManager.default.removeItem(at: file)
        try original.write(to: alias)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: alias)
        #expect(throws: ServiceError.self) {
            try WindowsDriverPayloadImporter.resolveAndValidate(reference, libraryRoot: fixture.library)
        }
    }

    @Test("identical reimport reuses the sealed package without replacing any file")
    func reusesIdenticalPackage() throws {
        let fixture = try DriverPayloadFixture()
        defer { fixture.remove() }
        let first = try fixture.importPackage()
        let before = try fixture.managedObservations()
        let sourceBefore = try fixture.sourceBytes()
        let second = try fixture.importPackage()
        #expect(second.sourceID == first.sourceID)
        #expect(second.manifest.relativePath == first.manifest.relativePath)
        #expect(second.manifest.byteCount == first.manifest.byteCount)
        #expect(second.manifest.sha256 == first.manifest.sha256)
        #expect(try WindowsDriverPayloadImporter.resolveAndValidate(second, libraryRoot: fixture.library)
            == WindowsDriverPayloadImporter.resolveAndValidate(first, libraryRoot: fixture.library))
        #expect(try fixture.managedObservations() == before)
        #expect(try fixture.sourceBytes() == sourceBefore)
        #expect(try fixture.payloadDirectoryNames() == [fixture.sourceID.uuidString])
    }

    @Test("same-sized changed payload cannot replace an existing package despite identical INF inventory")
    func refusesOverwrite() throws {
        let fixture = try DriverPayloadFixture()
        defer { fixture.remove() }
        let reference = try fixture.importPackage()
        let first = try WindowsDriverPayloadImporter.resolveAndValidate(reference, libraryRoot: fixture.library)
        let before = try fixture.managedObservations()
        let inventoryBefore = try WindowsDriverInventory.inspect(url: fixture.source)
        let source = fixture.source.appendingPathComponent("iaStorVD.sys")
        let bytes = try Data(contentsOf: source)
        try Data(repeating: 0xFA, count: bytes.count).write(to: source)
        let inventoryAfter = try WindowsDriverInventory.inspect(url: fixture.source)
        #expect(inventoryBefore.sourceSHA256 == inventoryAfter.sourceSHA256)
        #expect(inventoryBefore.sourceByteCount == inventoryAfter.sourceByteCount)
        #expect(throws: ServiceError.self) { try fixture.importPackage() }
        let retained = try WindowsDriverPayloadImporter.resolveAndValidate(reference, libraryRoot: fixture.library)
        #expect(retained == first)
        #expect(try fixture.managedObservations() == before)
        #expect(try fixture.payloadDirectoryNames() == [fixture.sourceID.uuidString])
    }

    @Test("reimport never repairs tampered bytes, extra entries or a symbolic link", arguments: ["payload", "extra", "link"])
    func refusesRepairOfExistingPackage(_ mutation: String) throws {
        let fixture = try DriverPayloadFixture()
        defer { fixture.remove() }
        _ = try fixture.importPackage()
        let package = fixture.library.appendingPathComponent("DriverPayloads/\(fixture.sourceID.uuidString)")
        let file = package.appendingPathComponent("iaStorVD.sys")
        let original = try Data(contentsOf: file)
        switch mutation {
        case "payload":
            #expect(chmod(file.path, 0o600) == 0)
            try Data(repeating: 0xFB, count: original.count).write(to: file)
            #expect(chmod(file.path, 0o400) == 0)
        case "extra":
            try Data([0xFC]).write(to: package.appendingPathComponent("extra.sys"))
        default:
            let outside = fixture.root.appendingPathComponent("outside.sys")
            try original.write(to: outside)
            try FileManager.default.removeItem(at: file)
            try FileManager.default.createSymbolicLink(at: file, withDestinationURL: outside)
        }
        let before = try fixture.managedObservations()
        #expect(throws: ServiceError.self) { try fixture.importPackage() }
        #expect(try fixture.managedObservations() == before)
        #expect(try fixture.payloadDirectoryNames() == [fixture.sourceID.uuidString])
    }

    @Test("concurrent identical imports retain one sealed package", .timeLimit(.minutes(1)))
    func concurrentIdenticalImportsReuseOnePackage() async throws {
        let fixture = try DriverPayloadFixture()
        defer { fixture.remove() }
        let first = Task.detached { try fixture.importPackage() }
        let second = Task.detached { try fixture.importPackage() }
        defer { first.cancel(); second.cancel() }
        // Await both physical workers before an error can remove their fixture.
        async let firstResult = first.result
        async let secondResult = second.result
        let outcomes = await (firstResult, secondResult)
        let firstReference = try outcomes.0.get()
        let secondReference = try outcomes.1.get()
        #expect(firstReference.manifest.sha256 == secondReference.manifest.sha256)
        #expect(firstReference.manifest.byteCount == secondReference.manifest.byteCount)
        #expect(try WindowsDriverPayloadImporter.resolveAndValidate(firstReference, libraryRoot: fixture.library)
            == WindowsDriverPayloadImporter.resolveAndValidate(secondReference, libraryRoot: fixture.library))
        #expect(try fixture.payloadDirectoryNames() == [fixture.sourceID.uuidString])
    }

    @Test("reference identities and selected file identities remain bound")
    func rejectsForgedReferences() throws {
        let fixture = try DriverPayloadFixture()
        defer { fixture.remove() }
        let reference = try fixture.importPackage()
        var altered = reference
        altered.manifest.sha256 = String(repeating: "0", count: 64)
        #expect(throws: ServiceError.self) {
            try WindowsDriverPayloadImporter.resolveAndValidate(altered, libraryRoot: fixture.library)
        }
        let forged = WindowsDriverPayloadFile(filename: "iaStorVD.sys", byteCount: 1, sha256: String(repeating: "0", count: 64))
        #expect(throws: ServiceError.self) {
            try WindowsDriverPayloadImporter.validatedURL(file: forged, reference: reference, libraryRoot: fixture.library)
        }
    }
}

private struct DriverPayloadFixture: Sendable {
    let root: URL
    let source: URL
    let library: URL
    let sourceID = UUID()

    init(vmd: Bool = true) throws {
        // Foundation can abbreviate /private/var back to the /var symlink even
        // after resolvingSymlinksInPath(). Preserve Darwin's physical result so
        // the production O_NOFOLLOW traversal reaches the intended fixture.
        guard let physicalPath = realpath(FileManager.default.temporaryDirectory.path, nil) else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        let temporary = URL(fileURLWithPath: String(cString: physicalPath), isDirectory: true)
        free(physicalPath)
        root = temporary.appendingPathComponent("ipxease-driver-delivery-\(UUID().uuidString)", isDirectory: true)
        source = root.appendingPathComponent("source", isDirectory: true)
        library = root.appendingPathComponent("library", isDirectory: true)
        for directory in [root, source, library] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        }
        let base = vmd ? "iaStorVD" : "example"
        let payloads = vmd ? ["iaStorVD.sys", "RstMwService.exe", "RstMwEventLogMsg.dll"] : ["example.sys"]
        for (index, name) in (payloads + ["\(base).cat"]).enumerated() {
            // Synthetic bytes test persistence; they are not signed packages.
            try Data(repeating: UInt8(index + 1), count: 193 + index).write(to: source.appendingPathComponent(name))
        }
        let inf = """
        [Version]
        Signature="$Windows NT$"
        Provider=Example
        Class=SCSIAdapter
        CatalogFile=\(base).cat
        [Manufacturer]
        Example=Example,NTamd64
        [Example.NTamd64]
        %Device%=Install,PCI\\VEN_8086&DEV_467F
        [Install]
        CopyFiles=Payload
        [Payload]
        \(payloads.joined(separator: "\n"))
        """
        var bytes = vmd ? Data([0xFF, 0xFE]) : Data()
        bytes.append(try #require(inf.data(using: vmd ? .utf16LittleEndian : .utf8)))
        try bytes.write(to: source.appendingPathComponent("\(base).inf"))
        // Every negative test starts from a package that was actually admitted.
        // A broken temporary path must fail setup rather than make all rejection
        // assertions pass before they reach their deliberately invalid input.
        let probe = root.appendingPathComponent("baseline-probe", isDirectory: true)
        try FileManager.default.createDirectory(
            at: probe, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: probe) }
        _ = try WindowsDriverPayloadImporter.importDirectory(source, sourceID: UUID(), libraryRoot: probe)
    }

    func importPackage() throws -> WindowsDriverDeliveryReference {
        try WindowsDriverPayloadImporter.importDirectory(source, sourceID: sourceID, libraryRoot: library)
    }

    func sourceBytes() throws -> [String: Data] {
        let urls = try FileManager.default.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
        return try Dictionary(uniqueKeysWithValues: urls.map { ($0.lastPathComponent, try Data(contentsOf: $0)) })
    }

    func payloadDirectoryNames() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: library.appendingPathComponent("DriverPayloads").path).sorted()
    }

    func managedObservations() throws -> [String: DriverManagedObservation] {
        let package = library.appendingPathComponent("DriverPayloads/\(sourceID.uuidString)")
        let entries = try FileManager.default.contentsOfDirectory(at: package, includingPropertiesForKeys: nil)
        return try Dictionary(uniqueKeysWithValues: ([package] + entries).map {
            ($0 == package ? "." : $0.lastPathComponent, try DriverManagedObservation($0))
        })
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
    static func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
}

private struct DriverManagedObservation: Equatable {
    let device: Int64
    let inode: UInt64
    let mode: UInt16
    let owner: UInt32
    let links: UInt16
    let modificationSeconds: Int64
    let modificationNanoseconds: Int64
    let changeSeconds: Int64
    let changeNanoseconds: Int64
    let bytes: Data?
    let linkDestination: String?

    init(_ url: URL) throws {
        var info = stat()
        guard lstat(url.path, &info) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        device = Int64(info.st_dev)
        inode = UInt64(info.st_ino)
        mode = UInt16(info.st_mode)
        owner = UInt32(info.st_uid)
        links = UInt16(info.st_nlink)
        modificationSeconds = Int64(info.st_mtimespec.tv_sec)
        modificationNanoseconds = Int64(info.st_mtimespec.tv_nsec)
        changeSeconds = Int64(info.st_ctimespec.tv_sec)
        changeNanoseconds = Int64(info.st_ctimespec.tv_nsec)
        bytes = info.st_mode & S_IFMT == S_IFREG ? try Data(contentsOf: url) : nil
        linkDestination = info.st_mode & S_IFMT == S_IFLNK
            ? try FileManager.default.destinationOfSymbolicLink(atPath: url.path) : nil
    }
}
