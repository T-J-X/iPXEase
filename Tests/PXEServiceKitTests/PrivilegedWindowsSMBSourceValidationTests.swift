import Darwin
import Foundation
import Testing
@testable import PXEServiceKit

@Suite("Privileged Windows SMB source validation")
struct PrivilegedWindowsSMBSourceValidationTests {
    @Test("new native SMB shares settle before loopback verification")
    func nativeSharePropagationTiming() {
        #expect(PrivilegedWindowsSMBTiming.shareActivationStabilizationSeconds == 90)
    }

    private let owner: UInt32 = 501
    private let root = "/Users/operator/Library/Application Support/PXEase/Library/WindowsSessions/Mounts"
    private let source = "/Users/operator/Library/Application Support/PXEase/Library/WindowsSessions/Mounts/01234567-89AB-CDEF-0123-456789ABCDEF"

    @Test("media-owned ISO root is accepted beneath the caller-owned staging root")
    func acceptsMediaOwnedRoot() {
        #expect(permits(sourceOwnerMode: mode_t(S_IFDIR | 0o555)))
    }

    @Test("writable or misplaced mount roots remain rejected")
    func rejectsUnsafeRoots() {
        #expect(!permits(allowedRootMode: mode_t(S_IFDIR | 0o777)))
        #expect(!permits(
            sourcePath: "/private/tmp/01234567-89AB-CDEF-0123-456789ABCDEF",
            canonicalSourcePath: "/private/tmp/01234567-89AB-CDEF-0123-456789ABCDEF"
        ))
    }

    @Test("non-optical, writable, symlinked, or inexact mounts remain rejected")
    func rejectsUnqualifiedMounts() {
        #expect(!permits(filesystemFlags: UInt32(MNT_NODEV | MNT_NOEXEC)))
        #expect(!permits(filesystemType: "apfs"))
        #expect(!permits(mountedFrom: "/dev/disk-not-canonical"))
        #expect(!permits(canonicalSourcePath: source + "-resolved"))
        #expect(!permits(mountedAt: source + "-different"))
    }

    @Test("Windows clients receive an independent read-only APFS snapshot")
    func publishesAPFSClientVisibleSnapshot() async throws {
        let media = try makeClientVisibleMedia()
        let snapshotRoot = try makeSnapshotRoot()
        defer {
            try? FileManager.default.removeItem(at: media)
            removeSnapshot(at: snapshotRoot)
        }

        let snapshot = try await PrivilegedWindowsSMBPublicationSnapshot.create(
            from: media,
            at: snapshotRoot,
            limits: .init(
                maximumEntryCount: 100,
                maximumLogicalByteCount: 1_024,
                minimumFreeSpaceReserve: 0
            )
        )

        #expect(snapshot.root.path == snapshotRoot.path)
        #expect(snapshot.entryCount == 5)
        #expect(snapshot.logicalByteCount == 15)
        try WindowsSMBClientVisibleSourceValidation.validate(at: snapshot.root)
        #expect(
            try Data(contentsOf: snapshot.root.appendingPathComponent("boot/bcd"))
                == Data("bcd".utf8)
        )

        var sourceMetadata = stat()
        var snapshotMetadata = stat()
        #expect(lstat(media.appendingPathComponent("setup.exe").path, &sourceMetadata) == 0)
        #expect(lstat(snapshot.root.appendingPathComponent("setup.exe").path, &snapshotMetadata) == 0)
        #expect(snapshotMetadata.st_mode & S_IFMT == S_IFREG)
        #expect(snapshotMetadata.st_mode & mode_t(0o7777) == mode_t(0o444))
        #expect(access(snapshot.root.appendingPathComponent("setup.exe").path, X_OK) == -1)
        #expect(snapshotMetadata.st_nlink == 1)
        #expect(
            sourceMetadata.st_dev != snapshotMetadata.st_dev
                || sourceMetadata.st_ino != snapshotMetadata.st_ino
        )
        var directoryMetadata = stat()
        #expect(lstat(snapshot.root.appendingPathComponent("sources").path, &directoryMetadata) == 0)
        #expect(directoryMetadata.st_mode & mode_t(0o7777) == mode_t(0o555))
        var dataMetadata = stat()
        #expect(lstat(snapshot.root.appendingPathComponent("boot/bcd").path, &dataMetadata) == 0)
        #expect(dataMetadata.st_mode & mode_t(0o7777) == mode_t(0o444))
        #expect(dataMetadata.st_mode & mode_t(0o222) == 0)
    }

    @Test("the SMB snapshot treats a source Setup executable as read-only data")
    func acceptsSetupAsReadOnlySourceData() async throws {
        let media = try makeClientVisibleMedia()
        let snapshotRoot = try makeSnapshotRoot()
        defer {
            try? FileManager.default.removeItem(at: media)
            removeSnapshot(at: snapshotRoot)
        }
        let setup = media.appendingPathComponent("setup.exe")
        #expect(chmod(setup.path, mode_t(0o444)) == 0)

        try WindowsSMBClientVisibleSourceValidation.validate(at: media)
        let snapshot = try await PrivilegedWindowsSMBPublicationSnapshot.create(
            from: media,
            at: snapshotRoot,
            limits: .init(
                maximumEntryCount: 100,
                maximumLogicalByteCount: 1_024,
                minimumFreeSpaceReserve: 0
            )
        )
        var metadata = stat()
        #expect(lstat(snapshot.root.appendingPathComponent("setup.exe").path, &metadata) == 0)
        #expect(metadata.st_mode & mode_t(0o7777) == mode_t(0o444))
    }

    @Test("a symlink staging view is rejected before SMB activation")
    func rejectsClientVisibleReparsePoints() async throws {
        let media = try makeClientVisibleMedia()
        let snapshotRoot = try makeSnapshotRoot()
        defer {
            try? FileManager.default.removeItem(at: media)
            removeSnapshot(at: snapshotRoot)
        }
        let realSetup = media.appendingPathComponent("real-setup.exe")
        try Data("real setup".utf8).write(to: realSetup)
        let setup = media.appendingPathComponent("setup.exe")
        try FileManager.default.removeItem(at: setup)
        try FileManager.default.createSymbolicLink(at: setup, withDestinationURL: realSetup)

        #expect(throws: ServiceError.self) {
            try WindowsSMBClientVisibleSourceValidation.validate(at: media)
        }
        do {
            _ = try await PrivilegedWindowsSMBPublicationSnapshot.create(
                from: media,
                at: snapshotRoot,
                limits: .init(
                    maximumEntryCount: 100,
                    maximumLogicalByteCount: 1_024,
                    minimumFreeSpaceReserve: 0
                )
            )
            Issue.record("A symbolic source entry was copied into the SMB snapshot.")
        } catch let failure as PrivilegedWindowsSMBPublicationSnapshotFailure {
            #expect(failure.stage == .unsupportedSourceEntry)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: snapshotRoot.path).isEmpty)
    }

    @Test("snapshot bounds are enforced before destination payload creation")
    func enforcesSnapshotBoundsBeforeCopying() async throws {
        let media = try makeClientVisibleMedia()
        let snapshotRoot = try makeSnapshotRoot()
        defer {
            try? FileManager.default.removeItem(at: media)
            removeSnapshot(at: snapshotRoot)
        }

        do {
            _ = try await PrivilegedWindowsSMBPublicationSnapshot.create(
                from: media,
                at: snapshotRoot,
                limits: .init(
                    maximumEntryCount: 100,
                    maximumLogicalByteCount: 14,
                    minimumFreeSpaceReserve: 0
                )
            )
            Issue.record("A source larger than the snapshot bound was copied.")
        } catch let failure as PrivilegedWindowsSMBPublicationSnapshotFailure {
            #expect(failure.stage == .byteLimit)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: snapshotRoot.path).isEmpty)
    }

    @Test("snapshot traversal depth is bounded before destination payload creation")
    func enforcesSnapshotDepthBeforeCopying() async throws {
        let media = try makeClientVisibleMedia()
        let snapshotRoot = try makeSnapshotRoot()
        defer {
            try? FileManager.default.removeItem(at: media)
            removeSnapshot(at: snapshotRoot)
        }
        var directory = media.appendingPathComponent("bounded-depth", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        for index in 0..<65 {
            directory.appendPathComponent(String(index), isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        }

        do {
            _ = try await PrivilegedWindowsSMBPublicationSnapshot.create(
                from: media,
                at: snapshotRoot,
                limits: .init(
                    maximumEntryCount: 200,
                    maximumLogicalByteCount: 1_024,
                    minimumFreeSpaceReserve: 0
                )
            )
            Issue.record("A source deeper than the snapshot traversal bound was copied.")
        } catch let failure as PrivilegedWindowsSMBPublicationSnapshotFailure {
            #expect(failure.stage == .depthLimit)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: snapshotRoot.path).isEmpty)
    }

    @Test("the explicitly supplied Q2 LTSC mount snapshots with its exact topology")
    func snapshotsExactQualificationMediaWhenSupplied() async throws {
        guard let mountPath = ProcessInfo.processInfo.environment["PXE_TEST_WINDOWS_SMB_MOUNT"],
              !mountPath.isEmpty else { return }
        let media = URL(fileURLWithPath: mountPath, isDirectory: true)
            .standardizedFileURL
            .resolvingSymlinksInPath()
        let snapshotRoot = try makeSnapshotRoot()
        defer { removeSnapshot(at: snapshotRoot) }

        let snapshot = try await PrivilegedWindowsSMBPublicationSnapshot.create(
            from: media,
            at: snapshotRoot
        )

        #expect(snapshot.entryCount == 1_062)
        #expect(snapshot.logicalByteCount == 5_139_192_405)
        try WindowsSMBClientVisibleSourceValidation.validate(at: snapshot.root)
        var setupMetadata = stat()
        #expect(
            lstat(snapshot.root.appendingPathComponent("setup.exe").path, &setupMetadata) == 0
        )
        #expect(setupMetadata.st_mode & mode_t(0o7777) == mode_t(0o444))
        #expect(setupMetadata.st_mode & mode_t(0o222) == 0)
        #expect(access(snapshot.root.appendingPathComponent("setup.exe").path, X_OK) == -1)
        #expect(
            try Data(contentsOf: snapshot.root.appendingPathComponent("boot/bcd")).count
                == 16_384
        )
        var installMetadata = stat()
        #expect(
            lstat(
                snapshot.root.appendingPathComponent("sources/install.wim").path,
                &installMetadata
            ) == 0
        )
        #expect(installMetadata.st_mode & S_IFMT == S_IFREG)
        #expect(installMetadata.st_size == 4_332_322_774)
        #expect(installMetadata.st_mode & mode_t(0o7777) == mode_t(0o444))
        #expect(access(snapshot.root.appendingPathComponent("sources/install.wim").path, X_OK) == -1)
    }

    private func permits(
        sourcePath: String? = nil,
        canonicalSourcePath: String? = nil,
        allowedRootMode: mode_t = mode_t(S_IFDIR | 0o700),
        sourceOwnerMode: mode_t = mode_t(S_IFDIR | 0o555),
        filesystemFlags: UInt32 = PrivilegedWindowsSMBSourceValidation.requiredMountFlags,
        mountedAt: String? = nil,
        mountedFrom: String = "/dev/disk14s1",
        filesystemType: String = "udf"
    ) -> Bool {
        let selectedSource = sourcePath ?? source
        return PrivilegedWindowsSMBSourceValidation.permits(
            sourcePath: selectedSource,
            canonicalSourcePath: canonicalSourcePath ?? selectedSource,
            allowedRootPath: root,
            allowedRootOwner: uid_t(owner),
            allowedRootMode: allowedRootMode,
            sourceMode: sourceOwnerMode,
            filesystemFlags: filesystemFlags,
            mountedAt: mountedAt ?? selectedSource,
            mountedFrom: mountedFrom,
            filesystemType: filesystemType,
            ownerUserID: owner
        )
    }

    private func makeClientVisibleMedia() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PXEase-SMB-Source-\(UUID().uuidString)", isDirectory: true)
            .standardizedFileURL
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("boot", isDirectory: true),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("sources", isDirectory: true),
            withIntermediateDirectories: true
        )
        let setup = root.appendingPathComponent("setup.exe")
        try Data("setup".utf8).write(to: setup)
        guard chmod(setup.path, mode_t(0o555)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        try Data("bcd".utf8).write(to: root.appendingPathComponent("boot/bcd"))
        try Data("install".utf8).write(to: root.appendingPathComponent("sources/install.wim"))
        return root
    }

    private func makeSnapshotRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PXEase-SMB-Snapshot-\(UUID().uuidString)", isDirectory: true)
            .standardizedFileURL
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o700],
            ofItemAtPath: root.path
        )
        return root
    }

    private func removeSnapshot(at root: URL) {
        var directories = [root]
        if let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: nil
        ) {
            for case let candidate as URL in enumerator {
                var metadata = stat()
                if lstat(candidate.path, &metadata) == 0,
                   metadata.st_mode & S_IFMT == S_IFDIR {
                    directories.append(candidate)
                }
            }
        }
        for directory in directories {
            _ = chmod(directory.path, mode_t(0o700))
        }
        try? FileManager.default.removeItem(at: root)
    }

    @Test("verifyBootBCDRead succeeds when the exact topology and readable files exist")
    func verifyBootBCDReadSuccess() throws {
        let media = try makeClientVisibleMedia()
        defer { try? FileManager.default.removeItem(at: media) }

        // verifyBootBCDRead should succeed on a standard readable file layout
        try MacOSLocalWindowsSMBSessionAdmissionProvider.verifyBootBCDRead(at: media)
    }

    @Test("verifyBootBCDRead qualifies plain reads when NetFS rejects only O_NOFOLLOW")
    func verifyBootBCDReadAcceptsNetFSNoFollowEPERM() throws {
        let media = try makeClientVisibleMedia()
        defer { try? FileManager.default.removeItem(at: media) }
        var observedNoFollowFlags: [Bool] = []

        try MacOSLocalWindowsSMBSessionAdmissionProvider.verifyBootBCDRead(
            at: media,
            opener: { path, flags in
                let usesNoFollow = flags & O_NOFOLLOW != 0
                observedNoFollowFlags.append(usesNoFollow)
                if usesNoFollow {
                    errno = EPERM
                    return -1
                }
                return Darwin.open(path, flags)
            }
        )

        #expect(observedNoFollowFlags == [false, true, false, true])
    }

    @Test("verifyBootBCDRead rejects a plain-read EPERM")
    func verifyBootBCDReadRejectsPlainEPERM() throws {
        let media = try makeClientVisibleMedia()
        defer { try? FileManager.default.removeItem(at: media) }

        #expect(throws: WindowsSMBPreparationFailure.self) {
            try MacOSLocalWindowsSMBSessionAdmissionProvider.verifyBootBCDRead(
                at: media,
                opener: { _, _ in
                    errno = EPERM
                    return -1
                }
            )
        }
    }

    @Test("verifyBootBCDRead rejects an unexpected O_NOFOLLOW errno")
    func verifyBootBCDReadRejectsUnexpectedNoFollowFailure() throws {
        let media = try makeClientVisibleMedia()
        defer { try? FileManager.default.removeItem(at: media) }

        #expect(throws: WindowsSMBPreparationFailure.self) {
            try MacOSLocalWindowsSMBSessionAdmissionProvider.verifyBootBCDRead(
                at: media,
                opener: { path, flags in
                    if flags & O_NOFOLLOW != 0 {
                        errno = EACCES
                        return -1
                    }
                    return Darwin.open(path, flags)
                }
            )
        }
    }

    @Test("verifyBootBCDRead fails when boot/bcd is missing")
    func verifyBootBCDReadMissingFile() throws {
        let media = try makeClientVisibleMedia()
        defer { try? FileManager.default.removeItem(at: media) }

        try FileManager.default.removeItem(at: media.appendingPathComponent("boot/bcd"))

        #expect(throws: WindowsSMBPreparationFailure.self) {
            try MacOSLocalWindowsSMBSessionAdmissionProvider.verifyBootBCDRead(at: media)
        }
    }

    @Test("verifyBootBCDRead fails when boot/bcd is a directory")
    func verifyBootBCDReadIsDirectory() throws {
        let media = try makeClientVisibleMedia()
        defer { try? FileManager.default.removeItem(at: media) }

        try FileManager.default.removeItem(at: media.appendingPathComponent("boot/bcd"))
        try FileManager.default.createDirectory(
            at: media.appendingPathComponent("boot/bcd"),
            withIntermediateDirectories: false
        )

        #expect(throws: WindowsSMBPreparationFailure.self) {
            try MacOSLocalWindowsSMBSessionAdmissionProvider.verifyBootBCDRead(at: media)
        }
    }

    @Test("verifyBootBCDRead fails when boot/bcd is a symlink")
    func verifyBootBCDReadIsSymlink() throws {
        let media = try makeClientVisibleMedia()
        defer { try? FileManager.default.removeItem(at: media) }

        let target = media.appendingPathComponent("boot/bcd")
        let destination = media.appendingPathComponent("setup.exe")
        try FileManager.default.removeItem(at: target)
        try FileManager.default.createSymbolicLink(at: target, withDestinationURL: destination)

        #expect(throws: WindowsSMBPreparationFailure.self) {
            try MacOSLocalWindowsSMBSessionAdmissionProvider.verifyBootBCDRead(at: media)
        }
    }

    @Test("verifyBootBCDRead fails when boot/bcd is empty")
    func verifyBootBCDReadIsEmpty() throws {
        let media = try makeClientVisibleMedia()
        defer { try? FileManager.default.removeItem(at: media) }

        let target = media.appendingPathComponent("boot/bcd")
        try FileManager.default.removeItem(at: target)
        try Data().write(to: target)

        #expect(throws: WindowsSMBPreparationFailure.self) {
            try MacOSLocalWindowsSMBSessionAdmissionProvider.verifyBootBCDRead(at: media)
        }
    }
}
