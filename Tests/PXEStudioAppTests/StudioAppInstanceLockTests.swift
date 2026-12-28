import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Studio app instance lock")
struct StudioAppInstanceLockTests {
    @Test("the instance lock rejects hard links without changing their target")
    func hardLinkedLock() throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("existing")
        let path = root.appendingPathComponent("app-instance.lock")
        let original = Data("unrelated".utf8)
        try original.write(to: source)
        try setPermissions(0o640, on: source)
        try FileManager.default.linkItem(at: source, to: path)

        #expect(throws: StudioAppInstanceLockError.self) { try StudioAppInstanceLock(path: path) }
        #expect(try permissions(source) == 0o640)
        #expect(try Data(contentsOf: source) == original)
    }

    @Test("symlinked lock files and lock directories are refused")
    func symlinkedLock() throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("real", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        try setPermissions(0o700, on: folder)
        let alias = root.appendingPathComponent("alias", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: folder)
        let file = folder.appendingPathComponent("app-instance.lock")
        let throughAlias = alias.appendingPathComponent("app-instance.lock")
        #expect(throws: (any Error).self) { try StudioAppInstanceLock(path: throughAlias) }
        #expect(!FileManager.default.fileExists(atPath: file.path))

        let link = root.appendingPathComponent("app-instance.lock")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        #expect(throws: StudioAppInstanceLockError.self) { try StudioAppInstanceLock(path: link) }
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test("shared writable directories are refused before creating the lock file")
    func sharedDirectory() throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let path = root.appendingPathComponent("app-instance.lock")
        try setPermissions(0o770, on: root)
        #expect(throws: StudioAppInstanceLockError.self) { try StudioAppInstanceLock(path: path) }
        #expect(!FileManager.default.fileExists(atPath: path.path))
        #expect(try permissions(root) == 0o770)
    }

    @Test("only the instance acquiring the lock can restrict an existing file")
    func lockOwnership() throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let path = root.appendingPathComponent("app-instance.lock")
        try Data().write(to: path)
        try setPermissions(0o644, on: path)
        do {
            let first = try StudioAppInstanceLock(path: path)
            #expect(try permissions(path) == 0o600)
            try setPermissions(0o640, on: path)
            #expect(throws: StudioAppInstanceLockError.alreadyRunning) {
                try StudioAppInstanceLock(path: path)
            }
            #expect(try permissions(path) == 0o640)
            withExtendedLifetime(first) {}
        }
        _ = try StudioAppInstanceLock(path: path)
        #expect(try permissions(path) == 0o600)
    }

    private func temporaryFolder() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ipxease-lock-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: false,
            attributes: [.posixPermissions: NSNumber(value: 0o700)]
        )
        return root
    }

    private func setPermissions(_ mode: Int, on path: URL) throws {
        try FileManager.default.setAttributes(
            [.posixPermissions: NSNumber(value: mode)], ofItemAtPath: path.path
        )
    }

    private func permissions(_ path: URL) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: path.path)
        return try #require(attributes[.posixPermissions] as? NSNumber).intValue
    }

    @Test("launch diagnostics keep lock failure codes without paths or free text")
    func privateLaunchDiagnostics() {
        let path = "/fixture/operator%/app-instance.lock"
        let cases: [(any Error, String)] = [
            (StudioAppInstanceLockError.openFailed(path: path, code: 13), "open failed (errno 13)"),
            (StudioAppInstanceLockError.restrictFailed(path: path, code: 1), "permissions failed (errno 1)"),
            (StudioAppInstanceLockError.lockFailed(path: path, code: 5), "lock failed (errno 5)"),
            (NSError(domain: NSCocoaErrorDomain, code: 513, userInfo: [NSFilePathErrorKey: path]), "Cocoa error 513"),
            (NSError(domain: NSPOSIXErrorDomain, code: 2, userInfo: [NSLocalizedDescriptionKey: path]), "POSIX error 2"),
            (NSError(domain: path, code: 7, userInfo: nil), "system error 7")
        ]
        for (error, expected) in cases {
            #expect(StudioAppInstanceLockError.logSummary(for: error) == expected)
        }
    }

    @Test("a second lock on the same path is rejected until the first releases it")
    func rejectsSecondInstance() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxease-instance-lock-\(UUID().uuidString)", isDirectory: true)
        let path = root.appendingPathComponent("app-instance.lock")
        defer { try? FileManager.default.removeItem(at: root) }

        do {
            let first = try StudioAppInstanceLock(path: path)
            var rejected = false
            do {
                _ = try StudioAppInstanceLock(path: path)
            } catch StudioAppInstanceLockError.alreadyRunning {
                rejected = true
            }
            #expect(rejected)
            withExtendedLifetime(first) {}
        }

        _ = try StudioAppInstanceLock(path: path)
    }
}
