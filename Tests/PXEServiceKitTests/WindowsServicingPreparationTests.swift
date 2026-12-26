import CryptoKit
import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Windows servicing descriptor preparation proposal")
struct WindowsServicingPreparationTests {
    @Test("Preparation binds actual WIM metadata and only the selected file closure")
    func preparesExactClosure() async throws {
        let fixture = try WindowsServicingFixture()
        defer { fixture.close() }
        let prepared = try await fixture.prepare()
        #expect(prepared.manifest.target.index == 2)
        #expect(prepared.manifest.target.build == 26_100)
        #expect(prepared.manifest.target.architecture == .x86_64)
        #expect(prepared.manifest.packages.map(\.id) == [fixture.package.id])
        #expect(Set(prepared.driverFiles.keys) == ["driver.inf", "driver.cat", "driver.sys"])
        #expect(prepared.manifestSHA256 == (try WindowsServicingEncoding.digest(prepared.manifest)))
        // A caller-supplied package trust value has not become a signer receipt.
        #expect(fixture.package.trust == .notEvaluated)
        try await prepared.reverify(deadline: Date().addingTimeInterval(5))
        #expect(try Data(contentsOf: fixture.parent.appendingPathComponent("input.wim")) == fixture.sourceBytes)
        #expect(try fixture.input.offset() == 0)
        #expect(prepared.inputWIM.fileDescriptor != fixture.input.fileDescriptor)
    }

    @Test("Wrong OS, hardware, source digest, catalog and payload closure fail closed",
          arguments: ["os", "hardware", "input", "catalog", "payload", "collision", "unsigned"])
    func rejectsWrongSelection(reason: String) async throws {
        let fixture = try WindowsServicingFixture()
        defer { fixture.close() }
        var selected = fixture.package
        var digest = fixture.inputSHA256
        switch reason {
        case "os": selected.decoratedOSConstraints = ["*"]
        case "hardware": selected.hardwareIDs = ["PCI\\VEN_FFFF&DEV_FFFF"]
        case "input": digest = String(repeating: "f", count: 64)
        case "catalog": selected.catalogRelativePath = nil
        case "payload": selected.payloadSHA256["driver.sys"] = String(repeating: "f", count: 64)
        case "collision": selected.payloadRelativePaths += ["DRIVER.sys"]; selected.payloadSHA256["DRIVER.sys"] = selected.payloadSHA256["driver.sys"]
        case "unsigned": selected.trust = .unsigned
        default: break
        }
        await #expect(throws: (any Error).self) {
            try await WindowsServicingPreparation.prepare(
                inputWIM: fixture.input, expectedInputSHA256: digest, expectedInputBytes: Int64(fixture.sourceBytes.count),
                imageIndex: 2, driverDirectory: fixture.driverDirectory,
                selected: [selected], scope: fixture.scope, deadline: Date().addingTimeInterval(5)
            )
        }
        #expect(try Data(contentsOf: fixture.parent.appendingPathComponent("input.wim")) == fixture.sourceBytes)
    }

    @Test("A linked selected file and changes after preparation cannot become servicing input")
    func rejectsSymlinksAndLateMutation() async throws {
        let fixture = try WindowsServicingFixture()
        defer { fixture.close() }
        let prepared = try await fixture.prepare()
        let payload = fixture.parent.appendingPathComponent("drivers/driver.sys")
        try Data("changed".utf8).write(to: payload)
        await #expect(throws: (any Error).self) {
            try await prepared.reverify(deadline: Date().addingTimeInterval(5))
        }
        try FileManager.default.removeItem(at: payload)
        try FileManager.default.createSymbolicLink(at: payload,
            withDestinationURL: fixture.parent.appendingPathComponent("input.wim"))
        await #expect(throws: (any Error).self) { try await fixture.prepare() }
    }
}

/// Entirely synthetic metadata/files. These fixtures establish no real CAT
/// signature, vendor package, Windows worker, DISM execution or hardware support.
struct WindowsServicingFixture: Sendable {
    let parent: URL
    let input: FileHandle
    let driverDirectory: FileHandle
    let sourceBytes: Data
    let scope: WindowsServicingScope
    let package: WindowsDriverPackageRecord
    var inputSHA256: String { WindowsServicingEncoding.sha256(sourceBytes) }

    init() throws {
        // Foundation can standardize physical /private/var temporary paths
        // back to the /var symlink. Keep the production no-follow checks and
        // use the established physical user-cache fixture root instead.
        let cache = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask,
                                                appropriateFor: nil, create: true)
        guard let physicalPath = realpath(cache.path, nil) else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        let physicalCache = URL(fileURLWithPath: String(cString: physicalPath), isDirectory: true)
        free(physicalPath)
        parent = physicalCache.appendingPathComponent("IPXeaseSyntheticServicing-\(UUID().uuidString)", isDirectory: true)
        let drivers = parent.appendingPathComponent("drivers", isDirectory: true)
        try FileManager.default.createDirectory(at: drivers, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        sourceBytes = try Self.wim()
        let inputURL = parent.appendingPathComponent("input.wim")
        try sourceBytes.write(to: inputURL)
        input = try FileHandle(forReadingFrom: inputURL)
        let directory = open(drivers.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directory >= 0 else { throw WindowsServicingError.unsafeSource }
        driverDirectory = FileHandle(fileDescriptor: directory, closeOnDealloc: true)
        let inf = Data("synthetic-INF-no-real-signer".utf8)
        let cat = Data("synthetic-CAT-no-real-signer".utf8)
        let sys = Data("synthetic-payload-no-real-driver".utf8)
        try inf.write(to: drivers.appendingPathComponent("driver.inf"))
        try cat.write(to: drivers.appendingPathComponent("driver.cat"))
        try sys.write(to: drivers.appendingPathComponent("driver.sys"))
        try Data("unselected data".utf8).write(to: drivers.appendingPathComponent("other.sys"))
        let hardwareID = "PCI\\VEN_ABCD&DEV_1234"
        let operatingSystem = "Synthetic Windows x64 target"
        scope = .init(imageID: UUID(), profileID: UUID(), catalogRevision: 17, generationID: UUID(),
            hardwareEvidenceSHA256: String(repeating: "a", count: 64),
            sourceImageSHA256: WindowsServicingEncoding.sha256(sourceBytes), sourceImageByteCount: Int64(sourceBytes.count), sourceProfileRevision: 1,
            target: .init(architecture: .x86_64, operatingSystem: operatingSystem, hardwareIDs: [hardwareID]))
        package = .init(sourceID: UUID(), infRelativePath: "driver.inf", catalogRelativePath: "driver.cat",
            payloadRelativePaths: ["driver.sys"], infSHA256: WindowsServicingEncoding.sha256(inf),
            catalogSHA256: WindowsServicingEncoding.sha256(cat), payloadSHA256: ["driver.sys": WindowsServicingEncoding.sha256(sys)],
            provider: "Synthetic fixture", className: "SCSIAdapter", architecture: .x86_64,
            decoratedOSConstraints: [operatingSystem], hardwareIDs: [hardwareID], trust: .notEvaluated,
            installPhases: [.offlineServicing], provenance: "owned test fixture", license: "not redistributable")
    }

    func prepare() async throws -> PreparedWindowsServicingJob {
        try await WindowsServicingPreparation.prepare(inputWIM: input, expectedInputSHA256: inputSHA256,
            expectedInputBytes: Int64(sourceBytes.count), imageIndex: 2, driverDirectory: driverDirectory,
            selected: [package], scope: scope, deadline: Date().addingTimeInterval(5))
    }
    func derivedInput() throws -> FileHandle {
        var derived = sourceBytes
        derived[24] ^= 1
        let url = parent.appendingPathComponent("derived.wim")
        try derived.write(to: url)
        return try FileHandle(forReadingFrom: url)
    }
    func close() {
        try? input.close(); try? driverDirectory.close()
        try? FileManager.default.removeItem(at: parent)
    }
    private static func wim() throws -> Data {
        let xmlText = """
        <WIM><IMAGE INDEX="1"><NAME>Windows PE</NAME><WINDOWS><ARCH>9</ARCH><EDITIONID>WindowsPE</EDITIONID><INSTALLATIONTYPE>WindowsPE</INSTALLATIONTYPE><VERSION><MAJOR>10</MAJOR><MINOR>0</MINOR><BUILD>26100</BUILD><SPBUILD>9457</SPBUILD></VERSION></WINDOWS></IMAGE><IMAGE INDEX="2"><NAME>Windows Setup</NAME><WINDOWS><ARCH>9</ARCH><EDITIONID>WindowsPE</EDITIONID><INSTALLATIONTYPE>WindowsPE</INSTALLATIONTYPE><VERSION><MAJOR>10</MAJOR><MINOR>0</MINOR><BUILD>26100</BUILD><SPBUILD>9457</SPBUILD></VERSION></WINDOWS></IMAGE></WIM>
        """
        var xml = Data([0xFF, 0xFE])
        guard let encoded = xmlText.data(using: .utf16LittleEndian) else { throw WindowsServicingError.invalidSelection }
        xml.append(encoded)
        var data = Data(repeating: 0, count: 208)
        data.replaceSubrange(0..<8, with: [0x4D, 0x53, 0x57, 0x49, 0x4D, 0, 0, 0])
        func put(_ value: UInt64, _ offset: Int, _ size: Int) {
            for index in 0..<size { data[offset + index] = UInt8(truncatingIfNeeded: value >> (index * 8)) }
        }
        put(208, 8, 4); put(0x10D00, 12, 4); put(1, 40, 2); put(1, 42, 2); put(2, 44, 4); put(2, 120, 4)
        put(UInt64(xml.count), 72, 7); data[79] = 2; put(208, 80, 8); put(UInt64(xml.count), 88, 8)
        data.append(xml)
        return data
    }
}
