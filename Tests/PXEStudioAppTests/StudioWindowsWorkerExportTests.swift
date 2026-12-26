import CryptoKit
import Darwin
import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Windows worker export")
struct StudioWindowsWorkerExportTests {
    @Test("Copies the fixed verified package and preserves every input")
    func exportsExactVerifiedFiles() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let before = try fixture.sourceBytes()
        let receipt = try fixture.export()
        #expect(receipt.directory == fixture.destination)
        #expect(receipt.fileCount == 11)
        #expect(receipt.totalBytes == before.values.reduce(Int64(0)) { $0 + Int64($1.count) })
        let actualNames = try FileManager.default.contentsOfDirectory(atPath: fixture.destination.appendingPathComponent("Scripts").path)
        #expect(Set(actualNames) == Set(before.keys))
        for (name, bytes) in before {
            let output = try Data(contentsOf: fixture.destination.appendingPathComponent("Scripts").appendingPathComponent(name))
            #expect(output == bytes)
        }
        let after = try fixture.sourceBytes()
        #expect(after == before)
    }

    @Test("An existing folder, file or symbolic link is never overwritten", arguments: ["folder", "file", "link"])
    func preservesExistingDestination(kind: String) throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let sentinel = fixture.root.appendingPathComponent("sentinel")
        let wanted = Data("keep this".utf8)
        try wanted.write(to: sentinel)
        switch kind {
        case "folder":
            try FileManager.default.createDirectory(at: fixture.destination, withIntermediateDirectories: false)
            try wanted.write(to: fixture.destination.appendingPathComponent("keep"))
        case "file": try wanted.write(to: fixture.destination)
        default: try FileManager.default.createSymbolicLink(at: fixture.destination, withDestinationURL: sentinel)
        }
        #expect(throws: StudioWindowsWorkerExportError.self) { try fixture.export() }
        #expect(try Data(contentsOf: sentinel) == wanted)
        if kind == "folder" {
            #expect(try Data(contentsOf: fixture.destination.appendingPathComponent("keep")) == wanted)
        } else {
            #expect(try Data(contentsOf: fixture.destination) == wanted)
        }
        #expect(try fixture.stagingDirectories().isEmpty)
    }

    @Test("A changed source manifest is rejected before destination creation")
    func rejectsManifestIdentityMismatch() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try Data("{}".utf8).write(to: fixture.scripts.appendingPathComponent(StudioWindowsWorkerExport.manifestName))
        #expect(throws: StudioWindowsWorkerExportError.self) { try fixture.export() }
        #expect(!FileManager.default.fileExists(atPath: fixture.destination.path))
    }

    @Test("The manifest cannot add paths, escape Scripts or omit fixed worker files", arguments: ["traversal", "absolute", "extra", "missing", "duplicate", "wrong-schema", "oversize"])
    func rejectsUnsafeManifest(kind: String) throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        var entries = fixture.entries
        var schema = 1
        switch kind {
        case "traversal": entries[0]["path"] = "Scripts/../../wanted"
        case "absolute": entries[0]["path"] = "/etc/passwd"
        case "extra": entries.append(["path": "Scripts/extra.ps1", "byteCount": 1, "sha256": String(repeating: "a", count: 64)])
        case "missing": entries.removeLast()
        case "duplicate": entries[0] = entries[1]
        case "wrong-schema": schema = 2
        default: entries[0]["byteCount"] = StudioWindowsWorkerExport.maximumFileBytes + 1
        }
        let manifest = try Fixture.manifest(entries: entries, schema: schema)
        try manifest.write(to: fixture.scripts.appendingPathComponent(StudioWindowsWorkerExport.manifestName))
        #expect(throws: StudioWindowsWorkerExportError.self) {
            try StudioWindowsWorkerExport.export(packageRoot: fixture.package, expectedManifestSHA256: Fixture.digest(manifest), to: fixture.destination)
        }
        #expect(!FileManager.default.fileExists(atPath: fixture.destination.path))
    }

    @Test("Worker byte changes reject the export without modifying inputs")
    func rejectsChangedWorker() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let worker = fixture.scripts.appendingPathComponent("WindowsServicingWorker.cs")
        let tampered = Data("changed worker".utf8)
        try tampered.write(to: worker)
        #expect(throws: StudioWindowsWorkerExportError.self) { try fixture.export() }
        #expect(!FileManager.default.fileExists(atPath: fixture.destination.path))
        #expect(try Data(contentsOf: worker) == tampered)
    }

    @Test("Symlink, FIFO and hard-linked worker files are rejected without following or waiting", arguments: ["symlink", "fifo", "hardlink"])
    func rejectsNonOwnedRegularWorker(kind: String) throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let worker = fixture.scripts.appendingPathComponent("WindowsServicingWorker.cs")
        let wanted = fixture.root.appendingPathComponent("wanted.cs")
        let wantedBytes = try Data(contentsOf: worker)
        try wantedBytes.write(to: wanted)
        try FileManager.default.removeItem(at: worker)
        switch kind {
        case "symlink": try FileManager.default.createSymbolicLink(at: worker, withDestinationURL: wanted)
        case "fifo": #expect(Darwin.mkfifo(worker.path, 0o600) == 0)
        default: #expect(Darwin.link(wanted.path, worker.path) == 0)
        }
        #expect(throws: StudioWindowsWorkerExportError.self) { try fixture.export() }
        #expect(!FileManager.default.fileExists(atPath: fixture.destination.path))
        #expect(try Data(contentsOf: wanted) == wantedBytes)
    }

    @Test("Destination ancestors and package directories cannot escape through symlinks", arguments: ["destination", "package", "scripts"])
    func rejectsLinkedDirectory(kind: String) throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let link = fixture.root.appendingPathComponent("linked")
        var source = fixture.package
        var destination = fixture.destination
        if kind == "destination" {
            let other = fixture.root.appendingPathComponent("other")
            try FileManager.default.createDirectory(at: other, withIntermediateDirectories: false)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: other)
            destination = link.appendingPathComponent("export")
        } else if kind == "package" {
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: fixture.package)
            source = link
        } else {
            let moved = fixture.root.appendingPathComponent("moved-scripts")
            try FileManager.default.moveItem(at: fixture.scripts, to: moved)
            try FileManager.default.createSymbolicLink(at: fixture.scripts, withDestinationURL: moved)
        }
        #expect(throws: StudioWindowsWorkerExportError.self) {
            try StudioWindowsWorkerExport.export(packageRoot: source, expectedManifestSHA256: fixture.manifestDigest, to: destination)
        }
        #expect(!FileManager.default.fileExists(atPath: destination.path))
    }

    private struct Fixture {
        let root: URL
        let package: URL
        let scripts: URL
        let destination: URL
        let entries: [[String: Any]]
        let manifestDigest: String

        init() throws {
            let cache = try #require(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
                .resolvingSymlinksInPath()
            let fixtureRoot = cache.appendingPathComponent("IPXease-worker-export-test-" + UUID().uuidString, isDirectory: true)
            root = fixtureRoot
            package = root.appendingPathComponent("package", isDirectory: true)
            scripts = package.appendingPathComponent("Scripts", isDirectory: true)
            destination = root.appendingPathComponent("IPXease Windows Worker", isDirectory: true)
            var completed = false
            defer { if !completed { try? FileManager.default.removeItem(at: fixtureRoot) } }
            try FileManager.default.createDirectory(at: scripts, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            var rows: [[String: Any]] = []
            for name in StudioWindowsWorkerExport.workerNames.sorted() {
                let data = Data(("synthetic own code: " + name + "\n").utf8)
                try data.write(to: scripts.appendingPathComponent(name))
                rows.append(["path": "Scripts/" + name, "byteCount": Int64(data.count), "sha256": Self.digest(data)])
            }
            entries = rows
            let manifest = try Self.manifest(entries: rows)
            manifestDigest = Self.digest(manifest)
            try manifest.write(to: scripts.appendingPathComponent(StudioWindowsWorkerExport.manifestName))
            completed = true
        }

        func export() throws -> StudioWindowsWorkerExportReceipt {
            try StudioWindowsWorkerExport.export(packageRoot: package, expectedManifestSHA256: manifestDigest, to: destination)
        }

        func sourceBytes() throws -> [String: Data] {
            var result: [String: Data] = [:]
            for name in StudioWindowsWorkerExport.workerNames.union([StudioWindowsWorkerExport.manifestName]) {
                result[name] = try Data(contentsOf: scripts.appendingPathComponent(name))
            }
            return result
        }

        func stagingDirectories() throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix(".ipxease-worker-export-") }
        }

        func remove() { try? FileManager.default.removeItem(at: root) }

        static func manifest(entries: [[String: Any]], schema: Int = 1) throws -> Data {
            try JSONSerialization.data(withJSONObject: ["schemaVersion": schema, "files": entries], options: [.sortedKeys])
        }

        static func digest(_ data: Data) -> String {
            SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }
    }
}
