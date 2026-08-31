import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Privileged Windows SMB directory authority", .serialized)
struct PrivilegedWindowsSMBDirectoryAuthorityTests {
    @Test("session ownership distinguishes replacement connections with the same UID and PID")
    func sessionOwnershipIncludesConnectionGeneration() throws {
        let firstGeneration = UUID()
        let replacementGeneration = UUID()
        let first = DaemonXPCClientIdentity(
            processIdentifier: 42,
            effectiveUserIdentifier: 501,
            connectionGeneration: firstGeneration
        )
        let replacement = DaemonXPCClientIdentity(
            processIdentifier: 42,
            effectiveUserIdentifier: 501,
            connectionGeneration: replacementGeneration
        )
        let owner = try #require(PrivilegedWindowsSMBSessionOwner(first))

        #expect(owner.matches(first))
        #expect(!owner.matches(replacement))
        #expect(PrivilegedWindowsSMBSessionOwner(.init(
            processIdentifier: 42,
            effectiveUserIdentifier: 501,
            connectionGeneration: PXECoreContractIdentifiers.zeroUUID
        )) == nil)
    }

    @Test("a clean trusted root creates exact runtime ownership and modes")
    func cleanRootCreatesExactRuntimeTree() throws {
        let fixture = try makeTrustedAnchor("clean")
        defer { try? FileManager.default.removeItem(at: fixture.url) }
        let sessionID = UUID()
        let paths = try PrivilegedWindowsSMBDirectoryAuthority.prepareRuntimeDirectories(
            in: fixture.handle,
            sessionID: sessionID,
            ownerUserID: UInt32(geteuid()),
            privilegedOwnerID: geteuid(),
            privilegedGroupID: getegid()
        )

        try paths.validatePathAuthority()
        #expect(paths.sessionRoot == fixture.url
            .appendingPathComponent("WindowsSMB", isDirectory: true)
            .appendingPathComponent(String(geteuid()), isDirectory: true)
            .appendingPathComponent(sessionID.uuidString, isDirectory: true))
        #expect(try ownerAndMode(at: fixture.url.appendingPathComponent("WindowsSMB"))
            == OwnerAndMode(owner: geteuid(), group: getegid(), mode: 0o711))
        #expect(try ownerAndMode(at: fixture.url
            .appendingPathComponent("WindowsSMB")
            .appendingPathComponent(String(geteuid())))
            == OwnerAndMode(owner: geteuid(), group: getegid(), mode: 0o711))
        #expect(try ownerAndMode(at: fixture.url
            .appendingPathComponent("WindowsSMB")
            .appendingPathComponent(".state"))
            == OwnerAndMode(owner: geteuid(), group: getegid(), mode: 0o700))
        #expect(try ownerAndMode(at: paths.sessionRoot)
            == OwnerAndMode(owner: geteuid(), group: getegid(), mode: 0o700))

        let nested = paths.sessionRoot.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: false)
        try Data("snapshot".utf8).write(to: nested.appendingPathComponent("setup.exe"))
        try Data("ledger".utf8).write(to: paths.ledgerURL)
        #expect(chmod(paths.ledgerURL.path, mode_t(0o600)) == 0)
        try paths.clean()

        #expect(!FileManager.default.fileExists(atPath: paths.sessionRoot.path))
        #expect(!FileManager.default.fileExists(atPath: paths.ledgerURL.path))
    }

    @Test("a preplanted symlink PXEase ancestor is rejected without touching its target")
    func preplantedSymlinkAncestorIsRejected() throws {
        let fixture = try makeTrustedAnchor("symlink")
        defer { try? FileManager.default.removeItem(at: fixture.url) }
        let target = fixture.url.appendingPathComponent("attacker-target", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
        let planted = fixture.url.appendingPathComponent("PXEase", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: planted, withDestinationURL: target)

        #expect(throws: PrivilegedWindowsSMBDirectoryFailure.self) {
            _ = try fixture.handle.openOrCreateSecureDirectory(
                named: "PXEase",
                ownerID: geteuid(),
                groupID: getegid(),
                permissions: mode_t(0o711)
            )
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: target.path).isEmpty)
    }

    @Test("bounded descriptor cleanup validates the complete tree before deleting")
    func boundedCleanupDoesNotPartiallyDelete() throws {
        let fixture = try makeTrustedAnchor("bounded-cleanup")
        defer { try? FileManager.default.removeItem(at: fixture.url) }
        let session = try fixture.handle.createExclusiveSecureDirectory(
            named: UUID().uuidString,
            ownerID: geteuid(),
            groupID: getegid(),
            permissions: mode_t(0o700)
        )
        let first = session.url.appendingPathComponent("first")
        let second = session.url.appendingPathComponent("second")
        try Data("1".utf8).write(to: first)
        try Data("2".utf8).write(to: second)

        #expect(throws: PrivilegedWindowsSMBDirectoryFailure.unsafeComponent) {
            try session.removeRecursively(maximumEntryCount: 1, maximumDepth: 1)
        }

        #expect(try Data(contentsOf: first) == Data("1".utf8))
        #expect(try Data(contentsOf: second) == Data("2".utf8))
    }

    @Test("regular-file removal retries parent durability through a fresh handle")
    func regularFileRemovalRetriesDirectorySyncAfterReopen() throws {
        let synchronizer = SMBFailFirstDirectorySync()
        let rootURL = try makeTrustedRootURL("file-durability")
        defer { try? FileManager.default.removeItem(at: rootURL) }
        let directorySync: PrivilegedWindowsSMBDirectoryHandle.DirectorySyncOperation = {
            descriptor in try synchronizer.synchronize(descriptor)
        }
        var firstHandle: PrivilegedWindowsSMBDirectoryHandle? = try openTrustedAnchor(
            at: rootURL,
            directorySync: directorySync
        )
        let name = "\(UUID().uuidString).json"
        let file = rootURL.appendingPathComponent(name)
        try Data("ledger".utf8).write(to: file)
        #expect(chmod(file.path, mode_t(0o600)) == 0)

        #expect(throws: PrivilegedWindowsSMBDirectoryFailure.operationFailed(EIO)) {
            try #require(firstHandle).removeRegularFileIfPresent(
                named: name,
                expectedOwnerID: geteuid(),
                expectedPermissions: mode_t(0o600)
            )
        }
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(synchronizer.invocationCount == 1)

        firstHandle = nil
        let reopenedHandle = try openTrustedAnchor(
            at: rootURL,
            directorySync: directorySync
        )
        try reopenedHandle.removeRegularFileIfPresent(
            named: name,
            expectedOwnerID: geteuid(),
            expectedPermissions: mode_t(0o600)
        )
        #expect(synchronizer.invocationCount == 2)
    }

    @Test("directory removal retries parent durability through a fresh handle")
    func directoryRemovalRetriesParentSyncAfterReopen() throws {
        let synchronizer = SMBFailFirstDirectorySync()
        let rootURL = try makeTrustedRootURL("directory-durability")
        defer { try? FileManager.default.removeItem(at: rootURL) }
        let directorySync: PrivilegedWindowsSMBDirectoryHandle.DirectorySyncOperation = {
            descriptor in try synchronizer.synchronize(descriptor)
        }
        var firstParent: PrivilegedWindowsSMBDirectoryHandle? = try openTrustedAnchor(
            at: rootURL,
            directorySync: directorySync
        )
        var child: PrivilegedWindowsSMBDirectoryHandle? = try #require(firstParent)
            .createExclusiveSecureDirectory(
            named: UUID().uuidString,
            ownerID: geteuid(),
            groupID: getegid(),
            permissions: mode_t(0o700)
        )
        let childURL = try #require(child).url

        #expect(throws: PrivilegedWindowsSMBDirectoryFailure.operationFailed(EIO)) {
            try #require(child).removeEmptyDirectory()
        }
        #expect(!FileManager.default.fileExists(atPath: childURL.path))
        #expect(synchronizer.invocationCount == 1)

        child = nil
        firstParent = nil
        let reopenedParent = try openTrustedAnchor(
            at: rootURL,
            directorySync: directorySync
        )
        try reopenedParent.synchronizeForDurability()
        #expect(synchronizer.invocationCount == 2)
    }

    @Test("a user-owned PXEase ancestor is rejected before its mode is normalized")
    func userOwnedAncestorIsRejected() throws {
        let fixture = try makeTrustedAnchor("user-owned")
        defer { try? FileManager.default.removeItem(at: fixture.url) }
        let planted = fixture.url.appendingPathComponent("PXEase", isDirectory: true)
        try FileManager.default.createDirectory(at: planted, withIntermediateDirectories: false)
        if geteuid() == 0 {
            #expect(chown(planted.path, 501, 20) == 0)
        }
        let plantedMetadata = try ownerAndMode(at: planted)
        #expect(plantedMetadata.owner != 0)

        #expect(throws: PrivilegedWindowsSMBDirectoryFailure.self) {
            _ = try fixture.handle.openOrCreateSecureDirectory(
                named: "PXEase",
                ownerID: 0,
                groupID: 0,
                permissions: mode_t(0o711)
            )
        }
        #expect(try ownerAndMode(at: planted) == plantedMetadata)
    }

    @Test("ancestor replacement cannot redirect later work or anchored cleanup")
    func replacementCannotRedirectWorkOrCleanup() throws {
        let fixture = try makeTrustedAnchor("replacement")
        defer { try? FileManager.default.removeItem(at: fixture.url) }
        let pxeRoot = try fixture.handle.openOrCreateSecureDirectory(
            named: "PXEase",
            ownerID: geteuid(),
            groupID: getegid(),
            permissions: mode_t(0o711)
        )
        let sessionID = UUID()
        let paths = try PrivilegedWindowsSMBDirectoryAuthority.prepareRuntimeDirectories(
            in: pxeRoot,
            sessionID: sessionID,
            ownerUserID: UInt32(geteuid()),
            privilegedOwnerID: geteuid(),
            privilegedGroupID: getegid()
        )
        try Data("owned".utf8).write(
            to: paths.sessionRoot.appendingPathComponent("owned.bin")
        )
        try Data("ledger".utf8).write(to: paths.ledgerURL)

        let movedRoot = fixture.url.appendingPathComponent("PXEase-moved", isDirectory: true)
        try FileManager.default.moveItem(at: pxeRoot.url, to: movedRoot)
        let replacement = fixture.url.appendingPathComponent("PXEase", isDirectory: true)
        try FileManager.default.createDirectory(at: replacement, withIntermediateDirectories: false)
        let sentinel = replacement.appendingPathComponent("attacker-sentinel")
        try Data("keep".utf8).write(to: sentinel)

        #expect(throws: PrivilegedWindowsSMBDirectoryFailure.pathReplaced) {
            try paths.validatePathAuthority()
        }
        #expect(throws: PrivilegedWindowsSMBDirectoryFailure.pathReplaced) {
            _ = try pxeRoot.openOrCreateSecureDirectory(
                named: "WindowsSMB-Verify",
                ownerID: geteuid(),
                groupID: getegid(),
                permissions: mode_t(0o711)
            )
        }

        #expect(throws: PrivilegedWindowsSMBDirectoryFailure.pathReplaced) {
            try paths.clean()
        }
        #expect(FileManager.default.fileExists(atPath: sentinel.path))
        #expect(!FileManager.default.fileExists(atPath: replacement
            .appendingPathComponent("WindowsSMB", isDirectory: true).path))
        #expect(FileManager.default.fileExists(atPath: movedRoot
            .appendingPathComponent("WindowsSMB", isDirectory: true)
            .appendingPathComponent(String(geteuid()), isDirectory: true)
            .appendingPathComponent(sessionID.uuidString, isDirectory: true).path))
        #expect(try Data(contentsOf: movedRoot
            .appendingPathComponent("WindowsSMB", isDirectory: true)
            .appendingPathComponent(String(geteuid()), isDirectory: true)
            .appendingPathComponent(sessionID.uuidString, isDirectory: true)
            .appendingPathComponent("owned.bin")) == Data("owned".utf8))
        #expect(FileManager.default.fileExists(atPath: movedRoot
            .appendingPathComponent("WindowsSMB", isDirectory: true)
            .appendingPathComponent(".state", isDirectory: true)
            .appendingPathComponent("\(sessionID.uuidString).json").path))
    }

    private struct Fixture {
        let url: URL
        let handle: PrivilegedWindowsSMBDirectoryHandle
    }

    private struct OwnerAndMode: Equatable {
        let owner: uid_t
        let group: gid_t
        let mode: mode_t
    }

    private func makeTrustedAnchor(
        _ name: String,
        directorySync: PrivilegedWindowsSMBDirectoryHandle.DirectorySyncOperation? = nil
    ) throws -> Fixture {
        let url = try makeTrustedRootURL(name)
        return Fixture(
            url: url,
            handle: try openTrustedAnchor(at: url, directorySync: directorySync)
        )
    }

    private func makeTrustedRootURL(_ name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .resolvingSymlinksInPath()
            .appendingPathComponent(
                "pxease-smb-root-\(name)-\(UUID().uuidString)",
                isDirectory: true
            )
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        #expect(chmod(url.path, mode_t(0o700)) == 0)
        return url
    }

    private func openTrustedAnchor(
        at url: URL,
        directorySync: PrivilegedWindowsSMBDirectoryHandle.DirectorySyncOperation? = nil
    ) throws -> PrivilegedWindowsSMBDirectoryHandle {
        let handle: PrivilegedWindowsSMBDirectoryHandle
        if let directorySync {
            handle = try PrivilegedWindowsSMBDirectoryHandle.openTrustedAnchor(
                at: url,
                expectedOwnerID: geteuid(),
                expectedGroupID: getegid(),
                directorySync: directorySync
            )
        } else {
            handle = try PrivilegedWindowsSMBDirectoryHandle.openTrustedAnchor(
                at: url,
                expectedOwnerID: geteuid(),
                expectedGroupID: getegid()
            )
        }
        return handle
    }

    private func ownerAndMode(at url: URL) throws -> OwnerAndMode {
        var metadata = stat()
        let status = lstat(url.path, &metadata)
        #expect(status == 0)
        if status != 0 {
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
        }
        return OwnerAndMode(
            owner: metadata.st_uid,
            group: metadata.st_gid,
            mode: metadata.st_mode & mode_t(0o7777)
        )
    }
}

private final class SMBFailFirstDirectorySync: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var invocationCount: Int {
        lock.withLock { count }
    }

    func synchronize(_ descriptor: Int32) throws {
        let shouldFail = lock.withLock {
            count += 1
            return count == 1
        }
        if shouldFail {
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(EIO)
        }
        guard Darwin.fsync(descriptor) == 0 else {
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
        }
    }
}
