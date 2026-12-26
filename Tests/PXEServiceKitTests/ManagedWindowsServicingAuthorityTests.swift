import CryptoKit
import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Managed Windows servicing package closure")
struct ManagedWindowsServicingAuthorityTests {
    @Test("imported Windows references resolve without changing sealed names or bytes", arguments: [false, true])
    func preservesImportedClosure(_ differentReferenceCase: Bool) throws {
        let fixture = try ServicingPackageClosureFixture(differentReferenceCase: differentReferenceCase)
        defer { fixture.remove() }
        let sourceBefore = try fixture.sourceBytes()
        let (manifest, inspection) = try fixture.importAndInspect()
        let closure = try ManagedWindowsServicingAuthority.resolvePackageClosure(in: manifest, inspection: inspection)

        #expect(closure.inf.relativePath == "Example.inf")
        #expect(closure.inf.catalogRelativePath == (differentReferenceCase ? "EXAMPLE.cat" : "Example.CAT"))
        #expect(closure.inf.payloadRelativePaths == [differentReferenceCase ? "example.SYS" : "Example.sys"])
        #expect(closure.infFile.filename == "Example.inf")
        #expect(closure.catalogFile.filename == "Example.CAT")
        #expect(closure.payloadFiles.map(\.filename) == ["Example.sys"])
        let selected = [closure.infFile, closure.catalogFile] + closure.payloadFiles
        #expect(selected.sorted { $0.filename < $1.filename } == manifest.files.sorted { $0.filename < $1.filename })
        for file in selected {
            let bytes = try #require(sourceBefore[file.filename])
            #expect(file.byteCount == Int64(bytes.count))
            #expect(file.sha256 == ServicingPackageClosureFixture.hash(bytes))
        }
        #expect(try fixture.sourceBytes() == sourceBefore)
    }

    @Test("case differences do not authorize another basename or path", arguments: ["catalog", "payload", "catalog-path", "payload-path"])
    func rejectsUnresolvedReference(_ mutation: String) throws {
        let fixture = try ServicingPackageClosureFixture(differentReferenceCase: true)
        defer { fixture.remove() }
        let (manifest, originalInspection) = try fixture.importAndInspect()
        _ = try ManagedWindowsServicingAuthority.resolvePackageClosure(in: manifest, inspection: originalInspection)
        var inspection = originalInspection
        switch mutation {
        case "catalog": inspection.records[0].catalogRelativePath = "Other.cat"
        case "payload": inspection.records[0].payloadRelativePaths = ["Other.sys"]
        case "catalog-path": inspection.records[0].catalogRelativePath = "./EXAMPLE.cat"
        default: inspection.records[0].payloadRelativePaths = ["../example.SYS"]
        }
        #expect(throws: WindowsServicingError.invalidSelection) {
            try ManagedWindowsServicingAuthority.resolvePackageClosure(in: manifest, inspection: inspection)
        }
    }

    @Test("ambiguous case-folded sealed names remain invalid", arguments: ["Example.CAT", "Example.sys"])
    func rejectsCaseCollision(_ filename: String) throws {
        let fixture = try ServicingPackageClosureFixture(differentReferenceCase: true)
        defer { fixture.remove() }
        let (originalManifest, inspection) = try fixture.importAndInspect()
        _ = try ManagedWindowsServicingAuthority.resolvePackageClosure(in: originalManifest, inspection: inspection)
        var manifest = originalManifest
        var duplicate = try #require(manifest.files.first { $0.filename == filename })
        duplicate.filename = filename.uppercased()
        manifest.files.append(duplicate)
        #expect(throws: WindowsServicingError.invalidSelection) {
            try ManagedWindowsServicingAuthority.resolvePackageClosure(in: manifest, inspection: inspection)
        }
    }
}

private struct ServicingPackageClosureFixture {
    let root: URL
    let source: URL
    let library: URL
    let sourceID = UUID()

    init(differentReferenceCase: Bool) throws {
        // Foundation can standardize physical /private/var paths back to the
        // /var symlink. Use the established physical user-cache fixture pattern
        // so the production no-follow ancestor checks remain fully exercised.
        let cache = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask,
                                                appropriateFor: nil, create: true)
        guard let physicalPath = realpath(cache.path, nil) else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        let physicalCache = URL(fileURLWithPath: String(cString: physicalPath), isDirectory: true)
        free(physicalPath)
        root = physicalCache.appendingPathComponent("ipxease-servicing-case-\(UUID().uuidString)", isDirectory: true)
        source = root.appendingPathComponent("source", isDirectory: true)
        library = root.appendingPathComponent("library", isDirectory: true)
        do {
            for directory in [root, source, library] {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                        attributes: [.posixPermissions: 0o700])
            }
            // Synthetic unsigned bytes prove closure persistence, not Windows
            // package-signature acceptance or DISM execution.
            try Data([0x11, 0x22, 0x33]).write(to: source.appendingPathComponent("Example.CAT"))
            try Data([0x44, 0x55, 0x66, 0x77]).write(to: source.appendingPathComponent("Example.sys"))
            let catalog = differentReferenceCase ? "EXAMPLE.cat" : "Example.CAT"
            let payload = differentReferenceCase ? "example.SYS" : "Example.sys"
            let inf = """
            [Version]
            Signature="$Windows NT$"
            Provider=Example
            Class=SCSIAdapter
            CatalogFile=\(catalog)
            [Manufacturer]
            Example=Example,NTamd64
            [Example.NTamd64]
            %Device%=Install,PCI\\VEN_8086&DEV_467F
            [Install]
            CopyFiles=Payload
            [Payload]
            \(payload)
            """
            try Data(inf.utf8).write(to: source.appendingPathComponent("Example.inf"))
        } catch {
            try? FileManager.default.removeItem(at: root)
            throw error
        }
    }

    func importAndInspect() throws -> (WindowsDriverPayloadManifest, WindowsDriverSourceInspection) {
        let reference = try WindowsDriverPayloadImporter.importDirectory(source, sourceID: sourceID, libraryRoot: library)
        let manifest = try WindowsDriverPayloadImporter.resolveAndValidate(reference, libraryRoot: library)
        let directory = library.appendingPathComponent("DriverPayloads/\(sourceID.uuidString)", isDirectory: true)
        return (manifest, try WindowsDriverInventory.inspect(url: directory))
    }

    func sourceBytes() throws -> [String: Data] {
        let entries = try FileManager.default.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
        return try Dictionary(uniqueKeysWithValues: entries.map { ($0.lastPathComponent, try Data(contentsOf: $0)) })
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
