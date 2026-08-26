import Darwin
import Foundation
import Testing
@testable import PXEServiceKit

@Suite("Privileged Windows SMB source validation")
struct PrivilegedWindowsSMBSourceValidationTests {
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

    @Test("Windows clients receive the qualified ISO tree directly")
    func publishesDirectClientVisibleSource() throws {
        let media = try makeClientVisibleMedia()
        defer { try? FileManager.default.removeItem(at: media) }

        let published = try PrivilegedWindowsSMBPublicationSource.directSource(media)

        #expect(published == media.standardizedFileURL)
        try WindowsSMBClientVisibleSourceValidation.validate(at: published)
    }

    @Test("a symlink staging view is rejected before SMB activation")
    func rejectsClientVisibleReparsePoints() throws {
        let media = try makeClientVisibleMedia()
        defer { try? FileManager.default.removeItem(at: media) }
        let realSetup = media.appendingPathComponent("real-setup.exe")
        try Data("real setup".utf8).write(to: realSetup)
        let setup = media.appendingPathComponent("setup.exe")
        try FileManager.default.removeItem(at: setup)
        try FileManager.default.createSymbolicLink(at: setup, withDestinationURL: realSetup)

        #expect(throws: ServiceError.self) {
            try WindowsSMBClientVisibleSourceValidation.validate(at: media)
        }
        #expect(throws: ServiceError.self) {
            _ = try PrivilegedWindowsSMBPublicationSource.directSource(media)
        }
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
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("boot", isDirectory: true),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("sources", isDirectory: true),
            withIntermediateDirectories: true
        )
        try Data("setup".utf8).write(to: root.appendingPathComponent("setup.exe"))
        try Data("bcd".utf8).write(to: root.appendingPathComponent("boot/bcd"))
        try Data("install".utf8).write(to: root.appendingPathComponent("sources/install.wim"))
        return root
    }
}
