import CryptoKit
import Darwin
import Foundation
import NetFS
import OSLog
import PXECore
import Security

public enum WindowsSMBProtocolFamily: String, Codable, Equatable, Sendable {
    case smb2Or3
}

/// The non-negotiable policy a provider must satisfy before a Windows Setup
/// source can be published. Keeping this in the request prevents a provider
/// from silently weakening the lane to guest SMB or a writable share.
public struct WindowsSMBSessionRequirements: Codable, Equatable, Sendable {
    public static let required: WindowsSMBSessionRequirements = try! WindowsSMBSessionRequirements()
    public let protocolFamily: WindowsSMBProtocolFamily
    public let readOnly: Bool
    public let guestAccess: Bool
    public let perSessionACL: Bool
    public let oneTimeCredential: Bool
    public let signingRequired: Bool
    public let encryptionRequired: Bool

    public init(
        protocolFamily: WindowsSMBProtocolFamily = .smb2Or3,
        readOnly: Bool = true,
        guestAccess: Bool = false,
        perSessionACL: Bool = true,
        oneTimeCredential: Bool = true,
        signingRequired: Bool = true,
        encryptionRequired: Bool = true
    ) throws {
        guard protocolFamily == .smb2Or3,
              readOnly,
              !guestAccess,
              perSessionACL,
              oneTimeCredential,
              signingRequired,
              encryptionRequired else {
            throw ServiceError.invalidConfiguration(
                "Windows Setup sources require SMB2/3, read-only access, guest access disabled, a per-session ACL, a one-time credential, signing, and encryption."
            )
        }
        self.protocolFamily = protocolFamily
        self.readOnly = readOnly
        self.guestAccess = guestAccess
        self.perSessionACL = perSessionACL
        self.oneTimeCredential = oneTimeCredential
        self.signingRequired = signingRequired
        self.encryptionRequired = encryptionRequired
        try validate()
    }

    public func validate() throws {
        guard protocolFamily == .smb2Or3,
              readOnly,
              !guestAccess,
              perSessionACL,
              oneTimeCredential,
              signingRequired,
              encryptionRequired else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            protocolFamily: container.decode(WindowsSMBProtocolFamily.self, forKey: .protocolFamily),
            readOnly: container.decode(Bool.self, forKey: .readOnly),
            guestAccess: container.decode(Bool.self, forKey: .guestAccess),
            perSessionACL: container.decode(Bool.self, forKey: .perSessionACL),
            oneTimeCredential: container.decode(Bool.self, forKey: .oneTimeCredential),
            signingRequired: container.decode(Bool.self, forKey: .signingRequired),
            encryptionRequired: container.decode(Bool.self, forKey: .encryptionRequired)
        )
    }

    private enum CodingKeys: String, CodingKey {
        case protocolFamily, readOnly, guestAccess, perSessionACL, oneTimeCredential
        case signingRequired, encryptionRequired
    }
}

public struct WindowsSMBSessionAdmissionRequest: Equatable, Sendable {
    public let sessionID: UUID
    public let shareName: String
    public let serverAddress: PXECore.IPv4Address
    public let clientBinding: String
    public let expiresAt: Date
    public let requirements: WindowsSMBSessionRequirements

    public init(
        sessionID: UUID,
        shareName: String,
        serverAddress: PXECore.IPv4Address,
        clientBinding: String,
        expiresAt: Date,
        requirements: WindowsSMBSessionRequirements = .required
    ) throws {
        guard sessionID != PXECoreContractIdentifiers.zeroUUID,
              shareName.hasPrefix("PXEStudio-"),
              clientBinding.utf8.count > 0,
              clientBinding.utf8.count <= 128,
              clientBinding.unicodeScalars.allSatisfy(Self.isSafeToken(_:)),
              expiresAt > Date(timeIntervalSince1970: 0) else {
            throw ServiceError.invalidConfiguration("The Windows SMB session admission request is missing a valid client binding or lifetime.")
        }
        self.sessionID = sessionID
        self.shareName = shareName
        self.serverAddress = serverAddress
        self.clientBinding = clientBinding
        self.expiresAt = expiresAt
        self.requirements = requirements
        try requirements.validate()
    }

    private static func isSafeToken(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x2D, 0x2E, 0x5F,
             0x30...0x39,
             0x41...0x5A,
             0x61...0x7A:
            return true
        default:
            return false
        }
    }
}

public enum WindowsSMBSessionAdmissionFailure: Error, Equatable, Sendable, LocalizedError {
    case providerUnavailable
    case clientConflict
    case requirementsRejected
    case cleanupIncomplete

    public var errorDescription: String? {
        switch self {
        case .providerUnavailable:
            return "Windows Setup is unavailable because IPXease has no qualified SMB2/3 credential and ACL provider. Ask the user to qualify the Windows worker before starting this profile."
        case .clientConflict:
            return "This Windows Setup session conflicts with another client or active session. Stop the conflicting session, confirm the intended client, and retry; no source was published."
        case .requirementsRejected:
            return "The Windows Setup provider rejected the required read-only, guest-disabled, per-session SMB policy. Review the worker configuration; IPXease will not fall back to guest SMB."
        case .cleanupIncomplete:
            return "Windows Setup session cleanup is unconfirmed. Retry Stop for a retained admission. If no matching admission is available, confirm protected SMB startup recovery before reopening IPXease. Restarting the helper alone does not prove a verification process exited."
        }
    }
}

enum PrivilegedWindowsSMBDirectoryFailure: Error, Equatable, Sendable {
    case unsafeComponent
    case conflict
    case pathReplaced
    case operationFailed(Int32)
}

/// An opened directory in the privileged SMB tree. Every child is opened or
/// created relative to its parent's descriptor with `O_NOFOLLOW`; the retained
/// descriptor chain also gives cleanup an authority that cannot be redirected
/// by replacing an absolute pathname.
final class PrivilegedWindowsSMBDirectoryHandle: @unchecked Sendable {
    typealias DirectorySyncOperation = @Sendable (Int32) throws -> Void

    struct Entry: Sendable, Equatable {
        let name: String
        let ownerID: uid_t
        let groupID: gid_t
        let permissions: mode_t
        let linkCount: nlink_t
        let fileType: mode_t

        var isDirectory: Bool { fileType == S_IFDIR }
        var isRegularFile: Bool { fileType == S_IFREG }
    }

    enum WritablePolicy: Sendable {
        case forbidden
        case rootOwnedStickyExchange
    }

    private enum RemovalState {
        case present
        case unlinkedNeedsParentSync
        case durablyRemoved
    }

    let url: URL

    private let descriptor: Int32
    private let expectedOwnerID: uid_t
    private let expectedGroupID: gid_t?
    private let expectedPermissions: mode_t?
    private let writablePolicy: WritablePolicy
    private let device: dev_t
    private let inode: ino_t
    private let parent: PrivilegedWindowsSMBDirectoryHandle?
    private let nameInParent: String?
    private let directorySync: DirectorySyncOperation
    private var removalState = RemovalState.present
    private var regularFilesAwaitingDirectorySync: Set<String> = []

    private init(
        url: URL,
        descriptor: Int32,
        expectedOwnerID: uid_t,
        expectedGroupID: gid_t?,
        expectedPermissions: mode_t?,
        writablePolicy: WritablePolicy,
        parent: PrivilegedWindowsSMBDirectoryHandle?,
        nameInParent: String?,
        directorySync: @escaping DirectorySyncOperation
    ) throws {
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0 else {
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
        }
        try Self.validate(
            metadata,
            expectedOwnerID: expectedOwnerID,
            expectedGroupID: expectedGroupID,
            expectedPermissions: expectedPermissions,
            writablePolicy: writablePolicy
        )
        self.url = url
        self.descriptor = descriptor
        self.expectedOwnerID = expectedOwnerID
        self.expectedGroupID = expectedGroupID
        self.expectedPermissions = expectedPermissions
        self.writablePolicy = writablePolicy
        self.device = metadata.st_dev
        self.inode = metadata.st_ino
        self.parent = parent
        self.nameInParent = nameInParent
        self.directorySync = directorySync
    }

    deinit {
        Darwin.close(descriptor)
    }

    static func openTrustedAnchor(
        at anchor: URL,
        expectedOwnerID: uid_t,
        expectedGroupID: gid_t? = nil,
        writablePolicy: WritablePolicy = .forbidden,
        directorySync: @escaping DirectorySyncOperation = { descriptor in
            guard Darwin.fsync(descriptor) == 0 else {
                throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
            }
        }
    ) throws -> PrivilegedWindowsSMBDirectoryHandle {
        let standardized = anchor.standardizedFileURL
        guard standardized.isFileURL, standardized.path.hasPrefix("/") else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
        let descriptor = Darwin.open(
            standardized.path,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard descriptor >= 0 else {
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
        }
        do {
            return try PrivilegedWindowsSMBDirectoryHandle(
                url: standardized,
                descriptor: descriptor,
                expectedOwnerID: expectedOwnerID,
                expectedGroupID: expectedGroupID,
                expectedPermissions: nil,
                writablePolicy: writablePolicy,
                parent: nil,
                nameInParent: nil,
                directorySync: directorySync
            )
        } catch {
            Darwin.close(descriptor)
            throw error
        }
    }

    func openExistingDirectory(
        named name: String,
        expectedOwnerID: uid_t,
        expectedGroupID: gid_t? = nil,
        expectedPermissions: mode_t? = nil,
        writablePolicy: WritablePolicy = .forbidden
    ) throws -> PrivilegedWindowsSMBDirectoryHandle {
        try validatePathIdentity()
        try Self.validateComponent(name)
        let child = Darwin.openat(
            descriptor,
            name,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard child >= 0 else {
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
        }
        do {
            return try PrivilegedWindowsSMBDirectoryHandle(
                url: url.appendingPathComponent(name, isDirectory: true),
                descriptor: child,
                expectedOwnerID: expectedOwnerID,
                expectedGroupID: expectedGroupID,
                expectedPermissions: expectedPermissions,
                writablePolicy: writablePolicy,
                parent: self,
                nameInParent: name,
                directorySync: directorySync
            )
        } catch {
            Darwin.close(child)
            throw error
        }
    }

    func openOrCreateSecureDirectory(
        named name: String,
        ownerID: uid_t,
        groupID: gid_t,
        permissions: mode_t
    ) throws -> PrivilegedWindowsSMBDirectoryHandle {
        try validatePathIdentity()
        try Self.validateComponent(name)
        let created = Darwin.mkdirat(descriptor, name, permissions) == 0
        if !created, errno != EEXIST {
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
        }
        let child = Darwin.openat(
            descriptor,
            name,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard child >= 0 else {
            let code = errno
            if created { _ = Darwin.unlinkat(descriptor, name, AT_REMOVEDIR) }
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(code)
        }
        do {
            var metadata = stat()
            guard fstat(child, &metadata) == 0 else {
                throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
            }
            if !created {
                try Self.validate(
                    metadata,
                    expectedOwnerID: ownerID,
                    expectedGroupID: groupID,
                    expectedPermissions: permissions,
                    writablePolicy: .forbidden
                )
            }
            guard fchown(child, ownerID, groupID) == 0,
                  fchmod(child, permissions) == 0 else {
                throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
            }
            return try PrivilegedWindowsSMBDirectoryHandle(
                url: url.appendingPathComponent(name, isDirectory: true),
                descriptor: child,
                expectedOwnerID: ownerID,
                expectedGroupID: groupID,
                expectedPermissions: permissions,
                writablePolicy: .forbidden,
                parent: self,
                nameInParent: name,
                directorySync: directorySync
            )
        } catch {
            Darwin.close(child)
            if created { _ = Darwin.unlinkat(descriptor, name, AT_REMOVEDIR) }
            throw error
        }
    }

    func createExclusiveSecureDirectory(
        named name: String,
        ownerID: uid_t,
        groupID: gid_t,
        permissions: mode_t
    ) throws -> PrivilegedWindowsSMBDirectoryHandle {
        try validatePathIdentity()
        try Self.validateComponent(name)
        guard Darwin.mkdirat(descriptor, name, permissions) == 0 else {
            if errno == EEXIST {
                throw PrivilegedWindowsSMBDirectoryFailure.conflict
            }
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
        }
        let child = Darwin.openat(
            descriptor,
            name,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard child >= 0 else {
            let code = errno
            _ = Darwin.unlinkat(descriptor, name, AT_REMOVEDIR)
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(code)
        }
        do {
            guard fchown(child, ownerID, groupID) == 0,
                  fchmod(child, permissions) == 0 else {
                throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
            }
            return try PrivilegedWindowsSMBDirectoryHandle(
                url: url.appendingPathComponent(name, isDirectory: true),
                descriptor: child,
                expectedOwnerID: ownerID,
                expectedGroupID: groupID,
                expectedPermissions: permissions,
                writablePolicy: .forbidden,
                parent: self,
                nameInParent: name,
                directorySync: directorySync
            )
        } catch {
            Darwin.close(child)
            _ = Darwin.unlinkat(descriptor, name, AT_REMOVEDIR)
            throw error
        }
    }

    func validatePathIdentity() throws {
        guard case .present = removalState else {
            throw PrivilegedWindowsSMBDirectoryFailure.pathReplaced
        }
        var descriptorMetadata = stat()
        guard fstat(descriptor, &descriptorMetadata) == 0 else {
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
        }
        try Self.validate(
            descriptorMetadata,
            expectedOwnerID: expectedOwnerID,
            expectedGroupID: expectedGroupID,
            expectedPermissions: expectedPermissions,
            writablePolicy: writablePolicy
        )
        guard descriptorMetadata.st_dev == device,
              descriptorMetadata.st_ino == inode else {
            throw PrivilegedWindowsSMBDirectoryFailure.pathReplaced
        }
        guard let parent, let nameInParent else { return }
        try parent.validatePathIdentity()
        var pathMetadata = stat()
        guard Darwin.fstatat(
            parent.descriptor,
            nameInParent,
            &pathMetadata,
            AT_SYMLINK_NOFOLLOW
        ) == 0,
        pathMetadata.st_dev == device,
        pathMetadata.st_ino == inode,
        pathMetadata.st_mode & S_IFMT == S_IFDIR else {
            throw PrivilegedWindowsSMBDirectoryFailure.pathReplaced
        }
    }

    func removeRecursively(
        maximumEntryCount: Int = 65_536,
        maximumDepth: Int = 64
    ) throws {
        switch removalState {
        case .durablyRemoved:
            return
        case .unlinkedNeedsParentSync:
            try removeFromParent()
            return
        case .present:
            break
        }
        guard (1...65_536).contains(maximumEntryCount),
              (1...64).contains(maximumDepth) else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
        try validatePathIdentity()
        var validationCount = 0
        try Self.validateDirectoryContents(
            descriptor,
            expectedOwnerID: expectedOwnerID,
            expectedGroupID: expectedGroupID,
            depth: 0,
            maximumDepth: maximumDepth,
            entryCount: &validationCount,
            maximumEntryCount: maximumEntryCount
        )
        var removalCount = 0
        try Self.removeDirectoryContents(
            descriptor,
            expectedOwnerID: expectedOwnerID,
            expectedGroupID: expectedGroupID,
            depth: 0,
            maximumDepth: maximumDepth,
            entryCount: &removalCount,
            maximumEntryCount: maximumEntryCount
        )
        try removeFromParent()
    }

    func removeEmptyDirectory() throws {
        switch removalState {
        case .durablyRemoved:
            return
        case .unlinkedNeedsParentSync, .present:
            try removeFromParent()
        }
    }

    /// Persists prior namespace mutations through this retained, validated
    /// descriptor. Recovery uses this even when a new scan finds no entries:
    /// an earlier unlink may have succeeded before its parent fsync failed.
    func synchronizeForDurability() throws {
        try validatePathIdentity()
        try synchronizeDirectory()
    }

    func entries(maximumCount: Int) throws -> [Entry] {
        guard (0...1_024).contains(maximumCount) else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
        try validatePathIdentity()
        let scanDescriptor = Darwin.openat(
            descriptor,
            ".",
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard scanDescriptor >= 0 else {
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
        }
        guard let stream = fdopendir(scanDescriptor) else {
            let code = errno
            Darwin.close(scanDescriptor)
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(code)
        }
        defer { closedir(stream) }

        var result: [Entry] = []
        while true {
            errno = 0
            guard let directoryEntry = readdir(stream) else {
                guard errno == 0 else {
                    throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
                }
                break
            }
            let name = try Self.name(of: directoryEntry)
            if name == "." || name == ".." { continue }
            guard result.count < maximumCount else {
                throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
            }
            try Self.validateComponent(name)
            var metadata = stat()
            guard Darwin.fstatat(
                descriptor,
                name,
                &metadata,
                AT_SYMLINK_NOFOLLOW
            ) == 0 else {
                throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
            }
            result.append(Entry(
                name: name,
                ownerID: metadata.st_uid,
                groupID: metadata.st_gid,
                permissions: metadata.st_mode & mode_t(0o7777),
                linkCount: metadata.st_nlink,
                fileType: metadata.st_mode & S_IFMT
            ))
        }
        return result.sorted {
            $0.name.utf8.lexicographicallyPrecedes($1.name.utf8)
        }
    }

    func readRegularFileIfPresent(
        named name: String,
        expectedOwnerID: uid_t,
        expectedGroupID: gid_t,
        expectedPermissions: mode_t,
        maximumByteCount: Int,
        nonBlocking: Bool = false
    ) throws -> Data? {
        guard maximumByteCount > 0 else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
        try validatePathIdentity()
        try Self.validateComponent(name)
        let file = Darwin.openat(
            descriptor, name,
            O_RDONLY | O_CLOEXEC | O_NOFOLLOW | (nonBlocking ? O_NONBLOCK : 0)
        )
        if file < 0 {
            guard errno == ENOENT else {
                throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
            }
            return nil
        }
        defer { Darwin.close(file) }

        var metadata = stat()
        guard fstat(file, &metadata) == 0 else {
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
        }
        try Self.validateRegularFile(
            metadata,
            expectedOwnerID: expectedOwnerID,
            expectedGroupID: expectedGroupID,
            expectedPermissions: expectedPermissions,
            maximumByteCount: maximumByteCount
        )

        var result = Data()
        result.reserveCapacity(Int(metadata.st_size))
        var buffer = [UInt8](repeating: 0, count: min(16_384, maximumByteCount))
        while true {
            let count = Darwin.read(file, &buffer, buffer.count)
            if count == 0 { break }
            if count < 0 {
                if errno == EINTR { continue }
                throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
            }
            guard result.count + count <= maximumByteCount else {
                throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
            }
            result.append(contentsOf: buffer.prefix(count))
        }
        var finalMetadata = stat()
        guard fstat(file, &finalMetadata) == 0,
              finalMetadata.st_dev == metadata.st_dev,
              finalMetadata.st_ino == metadata.st_ino,
              finalMetadata.st_size == off_t(result.count) else {
            throw PrivilegedWindowsSMBDirectoryFailure.pathReplaced
        }
        try Self.validateRegularFile(
            finalMetadata,
            expectedOwnerID: expectedOwnerID,
            expectedGroupID: expectedGroupID,
            expectedPermissions: expectedPermissions,
            maximumByteCount: maximumByteCount
        )
        var pathMetadata = stat()
        guard Darwin.fstatat(
            descriptor,
            name,
            &pathMetadata,
            AT_SYMLINK_NOFOLLOW
        ) == 0,
              pathMetadata.st_dev == finalMetadata.st_dev,
              pathMetadata.st_ino == finalMetadata.st_ino else {
            throw PrivilegedWindowsSMBDirectoryFailure.pathReplaced
        }
        try Self.validateRegularFile(
            pathMetadata,
            expectedOwnerID: expectedOwnerID,
            expectedGroupID: expectedGroupID,
            expectedPermissions: expectedPermissions,
            maximumByteCount: maximumByteCount
        )
        return result
    }

    func createExclusiveRegularFile(
        named name: String,
        data: Data,
        ownerID: uid_t,
        groupID: gid_t,
        permissions: mode_t,
        maximumByteCount: Int
    ) throws {
        guard !data.isEmpty, data.count <= maximumByteCount else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
        try validatePathIdentity()
        try Self.validateComponent(name)
        let file = Darwin.openat(
            descriptor,
            name,
            O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW,
            permissions
        )
        guard file >= 0 else {
            if errno == EEXIST { throw PrivilegedWindowsSMBDirectoryFailure.conflict }
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
        }
        var keepFile = false
        defer {
            Darwin.close(file)
            if !keepFile { _ = Darwin.unlinkat(descriptor, name, 0) }
        }
        guard fchown(file, ownerID, groupID) == 0,
              fchmod(file, permissions) == 0 else {
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
        }
        try data.withUnsafeBytes { bytes in
            guard let baseAddress = bytes.baseAddress else {
                throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
            }
            var written = 0
            while written < bytes.count {
                let count = Darwin.write(
                    file,
                    baseAddress.advanced(by: written),
                    bytes.count - written
                )
                if count < 0 {
                    if errno == EINTR { continue }
                    throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
                }
                guard count > 0 else {
                    throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(EIO)
                }
                written += count
            }
        }
        guard fsync(file) == 0 else {
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
        }
        var metadata = stat()
        guard fstat(file, &metadata) == 0 else {
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
        }
        try Self.validateRegularFile(
            metadata,
            expectedOwnerID: ownerID,
            expectedGroupID: groupID,
            expectedPermissions: permissions,
            maximumByteCount: maximumByteCount
        )
        guard metadata.st_size == off_t(data.count) else {
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
        }
        try synchronizeDirectory()
        keepFile = true
    }

    func removeRegularFileIfPresent(
        named name: String,
        expectedOwnerID: uid_t,
        expectedGroupID: gid_t? = nil,
        expectedPermissions: mode_t? = nil
    ) throws {
        try validatePathIdentity()
        try Self.validateComponent(name)
        let synchronizedPendingRemoval = regularFilesAwaitingDirectorySync.contains(name)
        if synchronizedPendingRemoval {
            try synchronizeDirectory()
        }
        let file = Darwin.openat(descriptor, name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        if file < 0 {
            guard errno == ENOENT else {
                throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
            }
            // A fresh handle cannot know whether this name was never present
            // or was just unlinked before a failed parent fsync. Persist the
            // retained parent before reporting the idempotent removal done.
            if !synchronizedPendingRemoval {
                try synchronizeDirectory()
            }
            return
        }
        var metadata = stat()
        let inspected = fstat(file, &metadata) == 0
        let inspectionErrno = inspected ? 0 : errno
        Darwin.close(file)
        guard inspected else {
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(inspectionErrno)
        }
        guard metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == expectedOwnerID,
              expectedGroupID == nil || metadata.st_gid == expectedGroupID,
              expectedPermissions == nil
                || metadata.st_mode & mode_t(0o7777) == expectedPermissions,
              metadata.st_nlink == 1,
              metadata.st_mode & (S_IWGRP | S_IWOTH) == 0 else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
        var pathMetadata = stat()
        guard Darwin.fstatat(
            descriptor,
            name,
            &pathMetadata,
            AT_SYMLINK_NOFOLLOW
        ) == 0,
              pathMetadata.st_dev == metadata.st_dev,
              pathMetadata.st_ino == metadata.st_ino else {
            throw PrivilegedWindowsSMBDirectoryFailure.pathReplaced
        }
        guard Darwin.unlinkat(descriptor, name, 0) == 0 || errno == ENOENT else {
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
        }
        regularFilesAwaitingDirectorySync.insert(name)
        try synchronizeDirectory()
    }

    private func removeFromParent() throws {
        guard let parent, let nameInParent else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
        switch removalState {
        case .durablyRemoved:
            return
        case .unlinkedNeedsParentSync:
            try parent.synchronizeDirectory()
            removalState = .durablyRemoved
            return
        case .present:
            break
        }
        var pathMetadata = stat()
        guard Darwin.fstatat(
            parent.descriptor,
            nameInParent,
            &pathMetadata,
            AT_SYMLINK_NOFOLLOW
        ) == 0,
        pathMetadata.st_dev == device,
        pathMetadata.st_ino == inode,
        pathMetadata.st_mode & S_IFMT == S_IFDIR else {
            throw PrivilegedWindowsSMBDirectoryFailure.pathReplaced
        }
        guard Darwin.unlinkat(parent.descriptor, nameInParent, AT_REMOVEDIR) == 0 else {
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
        }
        removalState = .unlinkedNeedsParentSync
        try parent.synchronizeDirectory()
        removalState = .durablyRemoved
    }

    private func synchronizeDirectory() throws {
        try directorySync(descriptor)
        regularFilesAwaitingDirectorySync.removeAll(keepingCapacity: true)
    }

    private static func validateDirectoryContents(
        _ directory: Int32,
        expectedOwnerID: uid_t,
        expectedGroupID: gid_t?,
        depth: Int,
        maximumDepth: Int,
        entryCount: inout Int,
        maximumEntryCount: Int
    ) throws {
        let scanDescriptor = Darwin.openat(
            directory,
            ".",
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard scanDescriptor >= 0 else {
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
        }
        guard let stream = fdopendir(scanDescriptor) else {
            let code = errno
            Darwin.close(scanDescriptor)
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(code)
        }
        defer { closedir(stream) }

        while true {
            errno = 0
            guard let entry = readdir(stream) else {
                guard errno == 0 else {
                    throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
                }
                break
            }
            let name = try Self.name(of: entry)
            if name == "." || name == ".." { continue }
            try validateComponent(name)
            entryCount += 1
            guard entryCount <= maximumEntryCount else {
                throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
            }

            var metadata = stat()
            guard Darwin.fstatat(
                directory,
                name,
                &metadata,
                AT_SYMLINK_NOFOLLOW
            ) == 0 else {
                throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
            }
            try validateRecoverableSnapshotEntry(
                metadata,
                expectedOwnerID: expectedOwnerID,
                expectedGroupID: expectedGroupID
            )
            if metadata.st_mode & S_IFMT == S_IFDIR {
                guard depth < maximumDepth else {
                    throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
                }
                let child = Darwin.openat(
                    directory,
                    name,
                    O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
                )
                guard child >= 0 else {
                    throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
                }
                do {
                    var childMetadata = stat()
                    guard fstat(child, &childMetadata) == 0,
                          childMetadata.st_dev == metadata.st_dev,
                          childMetadata.st_ino == metadata.st_ino else {
                        throw PrivilegedWindowsSMBDirectoryFailure.pathReplaced
                    }
                    try validateDirectoryContents(
                        child,
                        expectedOwnerID: expectedOwnerID,
                        expectedGroupID: expectedGroupID,
                        depth: depth + 1,
                        maximumDepth: maximumDepth,
                        entryCount: &entryCount,
                        maximumEntryCount: maximumEntryCount
                    )
                    Darwin.close(child)
                } catch {
                    Darwin.close(child)
                    throw error
                }
            }
        }
    }

    private static func removeDirectoryContents(
        _ directory: Int32,
        expectedOwnerID: uid_t,
        expectedGroupID: gid_t?,
        depth: Int,
        maximumDepth: Int,
        entryCount: inout Int,
        maximumEntryCount: Int
    ) throws {
        let scanDescriptor = Darwin.openat(
            directory,
            ".",
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard scanDescriptor >= 0 else {
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
        }
        guard let stream = fdopendir(scanDescriptor) else {
            let code = errno
            Darwin.close(scanDescriptor)
            throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(code)
        }
        defer { closedir(stream) }

        while true {
            errno = 0
            guard let entry = readdir(stream) else {
                guard errno == 0 else {
                    throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
                }
                break
            }
            let name = try Self.name(of: entry)
            if name == "." || name == ".." { continue }
            try validateComponent(name)
            entryCount += 1
            guard entryCount <= maximumEntryCount else {
                throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
            }

            var metadata = stat()
            guard Darwin.fstatat(
                directory,
                name,
                &metadata,
                AT_SYMLINK_NOFOLLOW
            ) == 0 else {
                throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
            }
            try validateRecoverableSnapshotEntry(
                metadata,
                expectedOwnerID: expectedOwnerID,
                expectedGroupID: expectedGroupID
            )
            if metadata.st_mode & S_IFMT == S_IFDIR {
                guard depth < maximumDepth else {
                    throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
                }
                let child = Darwin.openat(
                    directory,
                    name,
                    O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
                )
                guard child >= 0 else {
                    throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
                }
                do {
                    var childMetadata = stat()
                    guard fstat(child, &childMetadata) == 0,
                          childMetadata.st_dev == metadata.st_dev,
                          childMetadata.st_ino == metadata.st_ino else {
                        throw PrivilegedWindowsSMBDirectoryFailure.pathReplaced
                    }
                    try removeDirectoryContents(
                        child,
                        expectedOwnerID: expectedOwnerID,
                        expectedGroupID: expectedGroupID,
                        depth: depth + 1,
                        maximumDepth: maximumDepth,
                        entryCount: &entryCount,
                        maximumEntryCount: maximumEntryCount
                    )
                    Darwin.close(child)
                } catch {
                    Darwin.close(child)
                    throw error
                }
                guard Darwin.unlinkat(directory, name, AT_REMOVEDIR) == 0 else {
                    throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
                }
            } else {
                guard Darwin.unlinkat(directory, name, 0) == 0 else {
                    throw PrivilegedWindowsSMBDirectoryFailure.operationFailed(errno)
                }
            }
        }
    }

    private static func validateRecoverableSnapshotEntry(
        _ metadata: stat,
        expectedOwnerID: uid_t,
        expectedGroupID: gid_t?
    ) throws {
        let type = metadata.st_mode & S_IFMT
        let isDirectory = type == S_IFDIR
        let isRegularFile = type == S_IFREG
        guard (isDirectory || isRegularFile),
              metadata.st_uid == expectedOwnerID,
              expectedGroupID == nil || metadata.st_gid == expectedGroupID,
              metadata.st_mode & mode_t(S_IWGRP | S_IWOTH) == 0,
              isDirectory ? metadata.st_nlink >= 1 : metadata.st_nlink == 1 else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
    }

    private static func validateComponent(_ name: String) throws {
        guard !name.isEmpty,
              name != ".",
              name != "..",
              !name.contains("/"),
              !name.contains("\0"),
              name.utf8.count <= 255 else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
    }

    private static func name(of entry: UnsafeMutablePointer<dirent>) throws -> String {
        var nameBuffer = entry.pointee.d_name
        let capacity = MemoryLayout.size(ofValue: nameBuffer)
        let name = withUnsafePointer(to: &nameBuffer) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: capacity) {
                String(cString: $0)
            }
        }
        guard !name.isEmpty else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
        return name
    }

    private static func validateRegularFile(
        _ metadata: stat,
        expectedOwnerID: uid_t,
        expectedGroupID: gid_t,
        expectedPermissions: mode_t,
        maximumByteCount: Int
    ) throws {
        guard metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == expectedOwnerID,
              metadata.st_gid == expectedGroupID,
              metadata.st_mode & mode_t(0o7777) == expectedPermissions,
              metadata.st_nlink == 1,
              metadata.st_size >= 0,
              metadata.st_size <= off_t(maximumByteCount) else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
    }

    private static func validate(
        _ metadata: stat,
        expectedOwnerID: uid_t,
        expectedGroupID: gid_t?,
        expectedPermissions: mode_t?,
        writablePolicy: WritablePolicy
    ) throws {
        let permissions = metadata.st_mode & mode_t(0o7777)
        let hasForeignWrite = permissions & mode_t(S_IWGRP | S_IWOTH) != 0
        let writableIsSafe: Bool
        switch writablePolicy {
        case .forbidden:
            writableIsSafe = !hasForeignWrite
        case .rootOwnedStickyExchange:
            writableIsSafe = !hasForeignWrite
                || (expectedOwnerID == 0 && permissions & mode_t(0o1000) != 0)
        }
        guard metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_nlink >= 1,
              metadata.st_uid == expectedOwnerID,
              expectedGroupID == nil || metadata.st_gid == expectedGroupID,
              expectedPermissions == nil || permissions == expectedPermissions,
              writableIsSafe else {
            throw PrivilegedWindowsSMBDirectoryFailure.unsafeComponent
        }
    }
}

final class PrivilegedWindowsSMBRuntimeDirectories: @unchecked Sendable {
    let ownerDirectory: PrivilegedWindowsSMBDirectoryHandle
    let sessionDirectory: PrivilegedWindowsSMBDirectoryHandle
    let stateDirectory: PrivilegedWindowsSMBDirectoryHandle
    let ledgerName: String
    let privilegedOwnerID: uid_t
    let privilegedGroupID: gid_t

    var sessionRoot: URL { sessionDirectory.url }
    var ledgerURL: URL { stateDirectory.url.appendingPathComponent(ledgerName) }

    init(
        ownerDirectory: PrivilegedWindowsSMBDirectoryHandle,
        sessionDirectory: PrivilegedWindowsSMBDirectoryHandle,
        stateDirectory: PrivilegedWindowsSMBDirectoryHandle,
        ledgerName: String,
        privilegedOwnerID: uid_t,
        privilegedGroupID: gid_t
    ) {
        self.ownerDirectory = ownerDirectory
        self.sessionDirectory = sessionDirectory
        self.stateDirectory = stateDirectory
        self.ledgerName = ledgerName
        self.privilegedOwnerID = privilegedOwnerID
        self.privilegedGroupID = privilegedGroupID
    }

    func validatePathAuthority() throws {
        try ownerDirectory.validatePathIdentity()
        try sessionDirectory.validatePathIdentity()
        try stateDirectory.validatePathIdentity()
    }

    func clean() throws {
        let hasAttempt = try hasVerificationAttempt()
        guard !hasAttempt else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        try sessionDirectory.removeRecursively()
        try stateDirectory.removeRegularFileIfPresent(
            named: ledgerName,
            expectedOwnerID: privilegedOwnerID,
            expectedGroupID: privilegedGroupID,
            expectedPermissions: mode_t(0o600)
        )
        try ownerDirectory.removeEmptyDirectory()
    }
}

enum PrivilegedWindowsSMBDirectoryAuthority {
    static func openSystemPXEaseRoot() throws -> PrivilegedWindowsSMBDirectoryHandle {
        let filesystemRoot = try PrivilegedWindowsSMBDirectoryHandle.openTrustedAnchor(
            at: URL(fileURLWithPath: "/", isDirectory: true),
            expectedOwnerID: 0,
            expectedGroupID: 0
        )
        let users = try filesystemRoot.openExistingDirectory(
            named: "Users",
            expectedOwnerID: 0
        )
        let shared = try users.openExistingDirectory(
            named: "Shared",
            expectedOwnerID: 0,
            writablePolicy: .rootOwnedStickyExchange
        )
        return try shared.openOrCreateSecureDirectory(
            named: "PXEase",
            ownerID: 0,
            groupID: 0,
            permissions: mode_t(0o711)
        )
    }

    static func prepareRuntimeDirectories(
        sessionID: UUID,
        ownerUserID: UInt32
    ) throws -> PrivilegedWindowsSMBRuntimeDirectories {
        try prepareRuntimeDirectories(
            in: openSystemPXEaseRoot(),
            sessionID: sessionID,
            ownerUserID: ownerUserID,
            privilegedOwnerID: 0,
            privilegedGroupID: 0
        )
    }

    static func prepareRuntimeDirectories(
        in pxeRoot: PrivilegedWindowsSMBDirectoryHandle,
        sessionID: UUID,
        ownerUserID: UInt32,
        privilegedOwnerID: uid_t,
        privilegedGroupID: gid_t
    ) throws -> PrivilegedWindowsSMBRuntimeDirectories {
        let runtime = try pxeRoot.openOrCreateSecureDirectory(
            named: "WindowsSMB",
            ownerID: privilegedOwnerID,
            groupID: privilegedGroupID,
            permissions: mode_t(0o711)
        )
        let ownerRoot = try runtime.openOrCreateSecureDirectory(
            named: String(ownerUserID),
            ownerID: privilegedOwnerID,
            groupID: privilegedGroupID,
            permissions: mode_t(0o711)
        )
        let stateRoot = try runtime.openOrCreateSecureDirectory(
            named: ".state",
            ownerID: privilegedOwnerID,
            groupID: privilegedGroupID,
            permissions: mode_t(0o700)
        )
        let sessionRoot = try ownerRoot.createExclusiveSecureDirectory(
            named: sessionID.uuidString,
            ownerID: privilegedOwnerID,
            groupID: privilegedGroupID,
            permissions: mode_t(0o700)
        )
        return PrivilegedWindowsSMBRuntimeDirectories(
            ownerDirectory: ownerRoot,
            sessionDirectory: sessionRoot,
            stateDirectory: stateRoot,
            ledgerName: "\(sessionID.uuidString).json",
            privilegedOwnerID: privilegedOwnerID,
            privilegedGroupID: privilegedGroupID
        )
    }

    static func openVerificationRoot() throws -> PrivilegedWindowsSMBDirectoryHandle {
        try openSystemPXEaseRoot().openOrCreateSecureDirectory(
            named: "WindowsSMB-Verify",
            ownerID: 0,
            groupID: 0,
            permissions: mode_t(0o711)
        )
    }
}

/// Non-secret proof that a Windows installer source was admitted for one
/// bounded client session. The credential itself is deliberately owned by the
/// provider and is never represented in this value, a boot asset, or a log.
public struct WindowsSMBSessionAdmission: Codable, Equatable, Sendable {
    public let sessionID: UUID
    public let shareName: String
    public let principal: String
    public let clientBinding: String
    public let credentialReference: UUID
    public let expiresAt: Date
    public let requirements: WindowsSMBSessionRequirements

    public init(
        sessionID: UUID,
        shareName: String,
        principal: String,
        clientBinding: String,
        credentialReference: UUID,
        expiresAt: Date,
        requirements: WindowsSMBSessionRequirements = .required
    ) throws {
        guard sessionID != PXECoreContractIdentifiers.zeroUUID,
              Self.isSafeShareName(shareName),
              credentialReference != PXECoreContractIdentifiers.zeroUUID,
              Self.isSafeToken(principal),
              Self.isSafeToken(clientBinding),
              expiresAt > Date(timeIntervalSince1970: 0) else {
            throw ServiceError.invalidConfiguration("The Windows SMB session admission metadata is invalid.")
        }
        self.sessionID = sessionID
        self.shareName = shareName
        self.principal = principal
        self.clientBinding = clientBinding
        self.credentialReference = credentialReference
        self.expiresAt = expiresAt
        self.requirements = requirements
        try requirements.validate()
    }

    public func validate() throws {
        guard sessionID != PXECoreContractIdentifiers.zeroUUID,
              Self.isSafeShareName(shareName),
              credentialReference != PXECoreContractIdentifiers.zeroUUID,
              Self.isSafeToken(principal),
              Self.isSafeToken(clientBinding),
              expiresAt > Date(timeIntervalSince1970: 0) else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        try requirements.validate()
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            sessionID: container.decode(UUID.self, forKey: .sessionID),
            shareName: container.decode(String.self, forKey: .shareName),
            principal: container.decode(String.self, forKey: .principal),
            clientBinding: container.decode(String.self, forKey: .clientBinding),
            credentialReference: container.decode(UUID.self, forKey: .credentialReference),
            expiresAt: container.decode(Date.self, forKey: .expiresAt),
            requirements: container.decode(WindowsSMBSessionRequirements.self, forKey: .requirements)
        )
    }

    private enum CodingKeys: String, CodingKey {
        case sessionID, shareName, principal, clientBinding, credentialReference, expiresAt, requirements
    }

    private static func isSafeToken(_ value: String) -> Bool {
        let length = value.utf8.count
        return (1...128).contains(length)
            && value.unicodeScalars.allSatisfy { scalar in
                switch scalar.value {
                case 0x2D, 0x2E, 0x5F,
                     0x30...0x39,
                     0x41...0x5A,
                     0x61...0x7A:
                    return true
                default:
                    return false
                }
            }
    }

    private static func isSafeShareName(_ value: String) -> Bool {
        guard value.hasPrefix("PXEStudio-"),
              value.utf8.count == "PXEStudio-".utf8.count + 32 else {
            return false
        }
        return value.dropFirst("PXEStudio-".count).allSatisfy {
            $0.isHexDigit && !$0.isUppercase
        }
    }
}

/// In-process handoff when the provider has a non-secret admission but
/// cannot confirm rollback. The manager must still match the request UUID.
/// No handoff capability or provider diagnostic crosses this boundary.
public struct WindowsSMBPendingSessionCleanup: Error, Sendable, LocalizedError, CustomStringConvertible {
    let admission: WindowsSMBSessionAdmission

    public init(admission: WindowsSMBSessionAdmission) {
        self.admission = admission
    }

    public var description: String { WindowsSMBSessionAdmissionFailure.cleanupIncomplete.localizedDescription }
    public var errorDescription: String? { description }
}

/// A provider owns the platform-specific credential and ACL lifecycle. It may
/// use a Windows worker, a pre-provisioned host account, or another explicitly
/// qualified mechanism, but it must never return the credential material to
/// the publication layer.
public protocol WindowsSMBSessionAdmissionProviding: Sendable {
    /// The manager imposes a bounded admission wait. Providers must honor
    /// cancellation and return promptly so a timed-out transaction cannot
    /// outlive its reserved mount/share state.
    func admit(_ request: WindowsSMBSessionAdmissionRequest) async throws -> WindowsSMBSessionAdmission

    func revoke(_ admission: WindowsSMBSessionAdmission) async throws

    /// Reconcile a non-secret durable admission after daemon death. A
    /// qualified provider must make this idempotently revoke any matching
    /// credential/ACL, including when the worker itself restarted.
    func reconcileAndRevoke(_ admission: WindowsSMBSessionAdmission) async throws
}

/// Privileged providers need the exact read-only mount behind the opaque
/// share name. Keeping this as an optional refinement preserves the pure
/// admission contract for external providers while preventing path data from
/// entering the durable non-secret admission proof.
public protocol WindowsSMBSourceSessionAdmissionProviding: WindowsSMBSessionAdmissionProviding {
    func admit(
        _ request: WindowsSMBSessionAdmissionRequest,
        sourceDirectory: URL
    ) async throws -> WindowsSMBSessionAdmission
}

/// Optional second phase for a provider that can prove the newly activated
/// share is reachable with the admitted credential.  Admission is deliberately
/// completed before share activation; this hook closes that ordering gap
/// without returning the secret to the publication layer.
public protocol WindowsSMBSessionAdmissionVerifying: Sendable {
    func verifyActiveShare(_ admission: WindowsSMBSessionAdmission) async throws
}

/// The result of a provider that owns the complete source-side transaction.
///
/// A full-preparation provider performs admission, share activation, native
/// SMB verification, and credential-broker creation as one atomic operation.
/// The handoff is an in-memory publication capability; it is not a durable
/// credential record and must never be written to the admission ledger.
public struct WindowsSMBSessionProviderPreparation: Codable, Equatable, Sendable {
    public let admission: WindowsSMBSessionAdmission
    public let credentialHandoff: WindowsSMBCredentialHandoff

    public init(
        admission: WindowsSMBSessionAdmission,
        credentialHandoff: WindowsSMBCredentialHandoff
    ) throws {
        self.admission = admission
        self.credentialHandoff = credentialHandoff
        try admission.validate()
        try credentialHandoff.validate()
        guard admission.sessionID == credentialHandoff.sessionID,
              WindowsSMBCredentialBrokerConfiguration.isCanonicalMACBinding(
                  admission.clientBinding
              ) else {
            throw ServiceError.invalidConfiguration(
                "The Windows SMB provider preparation is not bound to one client session."
            )
        }
    }
}

/// Optional full-transaction refinement for a provider backed by a privileged
/// helper. The session manager reserves only a local, inactive identity before
/// calling this method. The provider then owns the real share, SMB service,
/// credential broker, and reverse-order cleanup. This prevents two layers from
/// registering the same share name against different directories.
public protocol WindowsSMBSessionPreparationProviding: WindowsSMBSessionAdmissionProviding {
    func prepare(
        _ request: WindowsSMBSessionAdmissionRequest,
        sourceDirectory: URL
    ) async throws -> WindowsSMBSessionProviderPreparation
}

/// Safe default until a real, target-compatible one-time credential and ACL
/// provider has been qualified. Keeping this explicit prevents a caller from
/// accidentally turning a local share primitive into a Windows capability.
public struct UnavailableWindowsSMBSessionAdmissionProvider: WindowsSMBSessionAdmissionProviding {
    public init() {}

    public func admit(_ request: WindowsSMBSessionAdmissionRequest) async throws -> WindowsSMBSessionAdmission {
        _ = request
        throw WindowsSMBSessionAdmissionFailure.providerUnavailable
    }

    public func revoke(_ admission: WindowsSMBSessionAdmission) async throws {
        _ = admission
    }

    public func reconcileAndRevoke(_ admission: WindowsSMBSessionAdmission) async throws {
        _ = admission
        throw WindowsSMBSessionAdmissionFailure.providerUnavailable
    }
}

/// A root-helper-owned macOS SMB provider for the local qualification lane.
///
/// The helper owns one hidden, shell-disabled service identity. Each admission
/// rotates that identity to a fresh random password held only in this helper;
/// cleanup rotates it again and discards the replacement, invalidating the
/// handed-off credential without relying on sandbox-prohibited account
/// deletion. `sharing` keeps the share guest-disabled, encrypted, and
/// read-only; the provider proves the authenticated path with a fresh SMB
/// mount before publication is allowed. No password enters an admission
/// record, boot asset, log, or evidence file.
public actor MacOSLocalWindowsSMBSessionAdmissionProvider:
    WindowsSMBSessionAdmissionProviding,
    WindowsSMBSessionAdmissionVerifying,
    WindowsSMBSessionCredentialHandoffProviding,
    Sendable {
    private let runner: any CommandRunning
    private let credentials: WindowsSMBCredentialVault
    private let brokerConfiguration: WindowsSMBCredentialBrokerConfiguration?
    private let verificationWorkerExecutable: URL?
    private let verificationJournal: PrivilegedWindowsSMBRuntimeDirectories?
    private let roleAccounts: MacOSWindowsSMBRoleAccountStore
    private let sessionACL = MacOSWindowsSMBSessionACL()
    private static let logger = Logger(
        subsystem: "dev.pxestudio.smb",
        category: "session-admission"
    )
    private struct PendingAppVerification: Sendable {
        let challenge: DaemonWindowsSMBVerificationChallenge
        let expectedDigests: [UUID: Data]
        let sourceExpectation: MacOSSMBVerificationMountSourceExpectation
        let ownerUserID: UInt32
        let mountDirectory: PrivilegedWindowsSMBDirectoryHandle
    }
    private var broker: WindowsSMBCredentialBroker?
    private var roleAccountIdentities: [UUID: MacOSWindowsSMBRoleAccountIdentity] = [:]
    private var roleAccountGrants: [UUID: [MacOSWindowsSMBACLGrant]] = [:]
    private var freshVerificationCredentials: [UUID: WindowsSMBFreshVerificationCredentialBinding] = [:]
    private struct PendingVerificationAttempt: Sendable {
        let record: PrivilegedWindowsSMBVerificationAttemptRecord
        var receipt: PrivilegedWindowsSMBVerificationWorkerReceipt?
        var launchInvoked = false
        let mountDirectory: PrivilegedWindowsSMBDirectoryHandle
        let sourceExpectation: MacOSSMBVerificationMountSourceExpectation
        let ownerUserID: UInt32
    }
    private var pendingVerificationAttempts: [UUID: PendingVerificationAttempt] = [:]
    private var pendingAppVerifications: [UUID: PendingAppVerification] = [:]

    public init(
        runner: any CommandRunning = FoundationCommandRunner(),
        verificationWorkerExecutable: URL? = nil
    ) {
        self.runner = runner
        self.credentials = WindowsSMBCredentialVault()
        self.brokerConfiguration = nil
        self.verificationJournal = nil
        self.verificationWorkerExecutable = verificationWorkerExecutable?.standardizedFileURL
        self.roleAccounts = MacOSWindowsSMBRoleAccountStore(runner: runner)
    }

    public init(
        configuration: WindowsSMBCredentialBrokerConfiguration,
        runner: any CommandRunning = FoundationCommandRunner(),
        verificationWorkerExecutable: URL? = nil
    ) {
        self.runner = runner
        self.credentials = WindowsSMBCredentialVault()
        self.brokerConfiguration = configuration
        self.verificationJournal = nil
        self.verificationWorkerExecutable = verificationWorkerExecutable?.standardizedFileURL
        self.roleAccounts = MacOSWindowsSMBRoleAccountStore(runner: runner)
    }

    init(
        configuration: WindowsSMBCredentialBrokerConfiguration,
        runner: any CommandRunning = FoundationCommandRunner(),
        verificationWorkerExecutable: URL,
        verificationJournal: PrivilegedWindowsSMBRuntimeDirectories
    ) {
        self.runner = runner
        self.credentials = WindowsSMBCredentialVault()
        self.brokerConfiguration = configuration
        self.verificationJournal = verificationJournal
        self.verificationWorkerExecutable = verificationWorkerExecutable.standardizedFileURL
        self.roleAccounts = MacOSWindowsSMBRoleAccountStore(runner: runner)
    }

    public func admit(_ request: WindowsSMBSessionAdmissionRequest) async throws -> WindowsSMBSessionAdmission {
        guard geteuid() == 0 else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        try request.requirements.validate()

        let principal = MacOSWindowsSMBRoleAccountStore.stablePrincipal
        let password = try Self.randomPassword()
        let credentialReference = UUID()
        guard let brokerConfiguration,
              brokerConfiguration.expectedClientBinding == request.clientBinding,
              request.expiresAt > Date() else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        let record = WindowsSMBCredentialVault.Record(
            principal: principal,
            password: password,
            serverAddress: request.serverAddress.rawValue,
            shareName: request.shareName,
            clientBinding: request.clientBinding,
            expiresAt: request.expiresAt,
            token: nil,
            claimedClientPublicKey: nil
        )

        var grants: [MacOSWindowsSMBACLGrant] = []
        var identity: MacOSWindowsSMBRoleAccountIdentity?
        do {
            let created = try await roleAccounts.activate(principal: principal, password: password)
            identity = created
            grants = try Self.aclGrants(for: brokerConfiguration)
            try sessionACL.install(identity: created, grants: grants)
            let directoryCount = grants.count {
                $0.access == .traverse || $0.access == .readDirectory
            }
            let readFileCount = grants.count { $0.access == .readFile }
            Self.logger.notice(
                "session-scoped SMB ACL verified directories=\(directoryCount, privacy: .public) readFiles=\(readFileCount, privacy: .public) executableFiles=0 rights=read-no-write"
            )
            await credentials.insert(record, for: request.sessionID)
            let admission = try WindowsSMBSessionAdmission(
                sessionID: request.sessionID,
                shareName: request.shareName,
                principal: principal,
                clientBinding: request.clientBinding,
                credentialReference: credentialReference,
                expiresAt: request.expiresAt,
                requirements: request.requirements
            )
            roleAccountIdentities[request.sessionID] = created
            roleAccountGrants[request.sessionID] = grants
            freshVerificationCredentials[request.sessionID] = WindowsSMBFreshVerificationCredentialBinding(
                admission: admission,
                serverAddress: request.serverAddress.rawValue,
                password: password,
                roleIdentity: created
            )
            return admission
        } catch {
            if let identity { try? sessionACL.remove(identity: identity, grants: grants) }
            if identity != nil, let retirementPassword = try? Self.randomPassword() {
                _ = try? await roleAccounts.retire(
                    principal: principal,
                    password: retirementPassword
                )
            }
            if let failure = error as? WindowsSMBPreparationFailure { throw failure }
            throw WindowsSMBPreparationFailure(stage: identity == nil ? .roleAccountCreate : .sessionACLInstall)
        }
    }

    public func revoke(_ admission: WindowsSMBSessionAdmission) async throws {
        try await cleanProviderState(admission)
    }

    public func reconcileAndRevoke(_ admission: WindowsSMBSessionAdmission) async throws {
        try await cleanProviderState(admission)
    }

    /// Reconciles the durable infrastructure left when the helper process dies
    /// before it can retain an in-memory admission. The share ledger is written
    /// before account activation, so a startup recovery transaction can remove
    /// every exact ACL and rotate the one fixed worker credential without ever
    /// persisting or reconstructing the transaction password.
    func reconcileOrphanedCredentialAndACL(
        publicationRoots: [URL],
        requiresRoleIdentity: Bool
    ) async throws {
        guard geteuid() == 0,
              publicationRoots.count <= 128,
              Set(publicationRoots.map(\.standardizedFileURL)).count
                == publicationRoots.count else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        var outcome = WindowsSMBCleanupOutcome()
        var identity: MacOSWindowsSMBRoleAccountIdentity?
        outcome.attempt {
            identity = try roleAccounts.identity(
                for: MacOSWindowsSMBRoleAccountStore.stablePrincipal
            )
        }
        if requiresRoleIdentity, identity == nil {
            outcome.recordFailure()
        }
        if let identity {
            for root in publicationRoots.sorted(by: { $0.path < $1.path }) {
                outcome.attempt {
                    let grants = try MacOSWindowsSMBSessionACL.publicationGrants(at: root)
                    try sessionACL.remove(identity: identity, grants: grants)
                }
            }
            do {
                let retirementPassword = try Self.randomPassword()
                let retired = try await roleAccounts.retire(
                    principal: MacOSWindowsSMBRoleAccountStore.stablePrincipal,
                    password: retirementPassword
                )
                if retired != identity { outcome.recordFailure() }
            } catch {
                outcome.recordFailure()
            }
        }
        try outcome.requireComplete()
    }

    private func cleanProviderState(_ admission: WindowsSMBSessionAdmission) async throws {
        guard Self.isProviderPrincipal(admission.principal) else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        var outcome = WindowsSMBCleanupOutcome()
        do { try await cancelAppAttributedVerification(for: admission) }
        catch { outcome.recordFailure() }
        _ = await credentials.remove(for: admission.sessionID)
        freshVerificationCredentials.removeValue(forKey: admission.sessionID)
        var identity: MacOSWindowsSMBRoleAccountIdentity?
        if let retained = roleAccountIdentities.removeValue(forKey: admission.sessionID) {
            identity = retained
        } else {
            outcome.attempt {
                identity = try roleAccounts.identity(for: admission.principal)
            }
        }
        let retainedGrants = roleAccountGrants.removeValue(forKey: admission.sessionID)
        if let brokerConfiguration, let identity {
            outcome.attempt {
                let grants: [MacOSWindowsSMBACLGrant]
                if let retainedGrants {
                    grants = retainedGrants
                } else {
                    grants = try Self.aclGrants(for: brokerConfiguration)
                }
                try sessionACL.remove(
                    identity: identity,
                    grants: grants
                )
            }
        }
        do {
            let retirementPassword = try Self.randomPassword()
            let retired = try await roleAccounts.retire(
                principal: admission.principal,
                password: retirementPassword
            )
            if let identity, retired != identity {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
        } catch {
            outcome.recordFailure()
        }
        if await credentials.isEmpty(), let broker {
            await broker.stop()
            self.broker = nil
        }
        try outcome.requireComplete()
    }

    /// Begins the macOS 27 verification split. The privileged helper retains
    /// the one-time password, launches only its own signed executable in the
    /// caller's audit session to mount SMB, verifies negotiated security and
    /// topology, then returns a non-secret content challenge for the GUI app.
    public func beginAppAttributedVerification(
        _ admission: WindowsSMBSessionAdmission,
        ownerUserID: UInt32,
        mounterExecutable: URL,
        attemptTimeout: Duration = .seconds(45)
    ) async throws -> DaemonWindowsSMBVerificationChallenge {
        let attemptDeadline = ContinuousClock().now.advanced(by: attemptTimeout)
        try Task.checkCancellation()
        guard geteuid() == 0,
              ownerUserID > 0,
              pendingAppVerifications[admission.sessionID] == nil,
              pendingVerificationAttempts[admission.sessionID] == nil,
              let verificationJournal,
              let brokerConfiguration else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        let record = try await freshVerificationRecord(for: admission)
        guard attemptTimeout >= .milliseconds(100), attemptTimeout <= .seconds(45) else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }

        let challengeID = UUID()
        let mountPoint = WindowsSMBAppVerificationContract.verificationRoot
            .appendingPathComponent(admission.sessionID.uuidString, isDirectory: true)
        let sourceExpectation = try MacOSSMBVerificationMountSourceExpectation.active(
            principal: admission.principal,
            serverAddress: brokerConfiguration.address,
            shareName: admission.shareName
        )
        let challenge: DaemonWindowsSMBVerificationChallenge
        let expectedDigests: [UUID: Data]
        do {
            let expected = try WindowsSMBAppVerificationContract.requiredRelativePaths.map {
                relativePath -> (DaemonWindowsSMBReadProbeChallenge, Data) in
                let sourceFile = brokerConfiguration.aclRoot
                    .appendingPathComponent(relativePath)
                var metadata = stat()
                guard lstat(sourceFile.path, &metadata) == 0,
                      metadata.st_mode & S_IFMT == S_IFREG,
                      (1...WindowsSMBAppVerificationContract.maximumProbeBytes)
                        .contains(metadata.st_size) else {
                    throw WindowsSMBPreparationFailure(stage: .bcdRead)
                }
                let digest = try WindowsSMBVerificationFileDigester.digest(
                    at: sourceFile,
                    expectedByteCount: metadata.st_size,
                    noFollow: true
                )
                let probe = try DaemonWindowsSMBReadProbeChallenge(
                    probeID: UUID(),
                    relativePath: relativePath,
                    byteCount: metadata.st_size
                )
                return (probe, digest)
            }
            let expiration = min(
                admission.expiresAt,
                Date().addingTimeInterval(WindowsSMBAppVerificationContract.challengeLifetime)
            )
            challenge = try DaemonWindowsSMBVerificationChallenge(
                challengeID: challengeID,
                admission: admission,
                serverAddress: brokerConfiguration.address,
                mountPoint: mountPoint,
                readProbes: expected.map { $0.0 },
                writeProbeRelativePath: WindowsSMBAppVerificationContract.writeProbePath(
                    challengeID: challengeID
                ),
                expiresAt: expiration
            )
            expectedDigests = Dictionary(
                uniqueKeysWithValues: expected.map { ($0.0.probeID, $0.1) }
            )
        } catch let failure as WindowsSMBPreparationFailure {
            throw failure
        } catch {
            throw WindowsSMBPreparationFailure(stage: .bcdRead)
        }

        var mountDirectory: PrivilegedWindowsSMBDirectoryHandle?
        do {
            let verificationRoot = try Self.prepareVerificationRoot()
            let preparedMountDirectory = try Self.prepareUserVerificationMountPoint(
                in: verificationRoot,
                sessionID: admission.sessionID,
                ownerUserID: ownerUserID
            )
            mountDirectory = preparedMountDirectory
            guard preparedMountDirectory.url == mountPoint.standardizedFileURL else {
                throw PrivilegedWindowsSMBDirectoryFailure.pathReplaced
            }
            try preparedMountDirectory.validatePathIdentity()
            try Self.validateMounterExecutable(mounterExecutable)
            guard let inputRunner = runner as? any CommandRunningWithStandardInput else {
                throw WindowsSMBSessionAdmissionFailure.providerUnavailable
            }
            let mountRequest = try WindowsSMBVerificationMountRequest(
                admission: admission,
                serverAddress: brokerConfiguration.address,
                mountPoint: mountPoint,
                ownerUserID: ownerUserID
            )
            let encodedRequest = try JSONEncoder().encode(mountRequest).base64EncodedString()
            var passwordInput = Data(record.password.utf8)
            defer {
                passwordInput.resetBytes(in: passwordInput.startIndex..<passwordInput.endIndex)
            }
            try Task.checkCancellation()
            _ = try await freshVerificationRecord(for: admission)
            try preparedMountDirectory.validatePathIdentity()
            let boundedTimeout = min(
                ContinuousClock().now.duration(to: attemptDeadline),
                Duration.seconds(admission.expiresAt.timeIntervalSinceNow)
            )
            guard boundedTimeout >= .milliseconds(100) else {
                throw WindowsSMBSessionAdmissionFailure.providerUnavailable
            }
            let attemptRecord = try PrivilegedWindowsSMBVerificationAttemptRecord(
                sessionID: admission.sessionID,
                attemptID: mountRequest.attemptID,
                ownerUserID: ownerUserID,
                bootSessionID: WindowsSMBVerificationBootSession.current()
            )
            // This durable unknown-worker marker precedes launch. Every error
            // path, including runner errors or malformed output, retains it
            // until physical exit can be independently established.
            try verificationJournal.persistVerificationAttempt(attemptRecord)
            pendingVerificationAttempts[admission.sessionID] = PendingVerificationAttempt(
                record: attemptRecord, receipt: nil,
                mountDirectory: preparedMountDirectory,
                sourceExpectation: sourceExpectation, ownerUserID: ownerUserID
            )
            try Task.checkCancellation()
            let launchTimeout = min(
                ContinuousClock().now.duration(to: attemptDeadline),
                Duration.seconds(admission.expiresAt.timeIntervalSinceNow)
            )
            guard launchTimeout >= .milliseconds(100) else {
                throw WindowsSMBSessionAdmissionFailure.providerUnavailable
            }
            pendingVerificationAttempts[admission.sessionID]?.launchInvoked = true
            let result = try await inputRunner.run(
                executable: URL(fileURLWithPath: "/bin/launchctl"),
                arguments: [
                    "asuser", String(ownerUserID),
                    "/usr/bin/sudo", "-n", "-H", "-u", "#\(ownerUserID)", "--",
                    mounterExecutable.path,
                    "--windows-smb-verification-mount", encodedRequest,
                ],
                standardInput: passwordInput,
                timeout: launchTimeout
            )
            let outcome: WindowsSMBVerificationMountWorkerOutcome
            do {
                outcome = try WindowsSMBVerificationMountWorkerOutcome.decodeCompletedCommand(result, for: mountRequest)
            } catch {
                Self.logger.error(
                    "user-session SMB verification mount subprocess did not return a bound outcome status=\(result.status, privacy: .public)"
                )
                throw error
            }
            let receipt = try PrivilegedWindowsSMBVerificationWorkerReceipt(
                attempt: attemptRecord, worker: outcome.worker
            )
            pendingVerificationAttempts[admission.sessionID]?.receipt = receipt
            try verificationJournal.persistVerificationWorkerReceipt(receipt)
            let exitAllowance = min(
                Duration.seconds(2),
                min(ContinuousClock().now.duration(to: attemptDeadline), Duration.seconds(admission.expiresAt.timeIntervalSinceNow))
            )
            try await outcome.worker.waitForExit(timeout: max(.zero, exitAllowance))
            try Task.checkCancellation()
            _ = try await freshVerificationRecord(for: admission)
            if let status = outcome.nativeStatus {
                throw WindowsSMBVerificationNativeMountFailure(status: status)
            }
            guard let mountResult = outcome.result else {
                throw WindowsSMBPreparationFailure(stage: .loopbackAuthentication)
            }
            try mountResult.validate(for: mountRequest)
            do {
                try verifyNegotiatedSessionSecurity(
                    mountResult.securityEvidence
                )
            }
            catch { throw WindowsSMBPreparationFailure(stage: .negotiatedSecurity) }
            do {
                try WindowsSMBClientVisibleSourceValidation.validate(at: mountPoint)
            } catch {
                throw WindowsSMBPreparationFailure(stage: .bcdRead)
            }

            pendingAppVerifications[admission.sessionID] = PendingAppVerification(
                challenge: challenge,
                expectedDigests: expectedDigests,
                sourceExpectation: sourceExpectation,
                ownerUserID: ownerUserID,
                mountDirectory: preparedMountDirectory
            )
            Self.logger.notice(
                "authenticated SMB app verification challenge issued probes=\(challenge.readProbes.count, privacy: .public)"
            )
            return challenge
        } catch {
            var cleanupComplete = true
            if mountDirectory != nil {
                do {
                    try await detachVerificationMount(
                        at: mountPoint,
                        sourceExpectation: sourceExpectation,
                        ownerUserID: ownerUserID
                    )
                }
                catch { cleanupComplete = false }
            }
            if cleanupComplete, let mountDirectory {
                do { try mountDirectory.removeEmptyDirectory() }
                catch { cleanupComplete = false }
            }
            if cleanupComplete {
                do { try finishVerificationAttemptCleanup(for: admission) }
                catch { cleanupComplete = false }
            }
            guard cleanupComplete else {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            // Only a completed native attempt can become probation, and only
            // after the exact worker and mount/directory cleanup are confirmed.
            if let native = error as? WindowsSMBVerificationNativeMountFailure {
                try Task.checkCancellation()
                _ = try await freshVerificationRecord(for: admission)
                if let retry = WindowsSMBReadinessRetryAfterCleanup.completedAttempt(
                    nativeStatus: native.status
                ) {
                    throw retry
                }
                Self.logger.error(
                    "protected SMB native verification failed permanently status=\(native.status, privacy: .public)"
                )
            }
            if error is CancellationError { throw error }
            if let preparation = error as? WindowsSMBPreparationFailure { throw preparation }
            if let admissionFailure = error as? WindowsSMBSessionAdmissionFailure {
                throw admissionFailure
            }
            throw WindowsSMBPreparationFailure(stage: .loopbackAuthentication)
        }
    }

    /// This binding was created by admit after account and ACL installation.
    /// No error permits guessing/rotating credentials or issuing a token.
    private func freshVerificationRecord(
        for admission: WindowsSMBSessionAdmission
    ) async throws -> WindowsSMBCredentialVault.Record {
        guard let binding = freshVerificationCredentials[admission.sessionID],
              let configuration = brokerConfiguration,
              let record = await credentials.record(for: admission.sessionID),
              freshVerificationCredentials[admission.sessionID]?.admission == admission,
              record.serverAddress == configuration.address.rawValue else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        try binding.validate(
            admission: admission,
            record: record,
            retainedRoleIdentity: roleAccountIdentities[admission.sessionID],
            observedRoleIdentity: roleAccounts.identity(for: admission.principal),
            hasRetainedGrants: roleAccountGrants[admission.sessionID] != nil
        )
        return record
    }

    /// Completes the exact challenge, compares app-observed SMB bytes against
    /// helper-only APFS snapshot digests in constant time, and always detaches
    /// the verification mount before credential publication can continue.
    public func completeAppAttributedVerification(
        _ admission: WindowsSMBSessionAdmission,
        proof: DaemonWindowsSMBVerificationProof
    ) async throws {
        guard let pending = pendingAppVerifications[admission.sessionID],
              pending.challenge.admission == admission else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }

        var verificationFailure: Error?
        do {
            try proof.validate(for: pending.challenge)
            for readProof in proof.readProofs {
                guard let expected = pending.expectedDigests[readProof.probeID],
                      let observed = Self.decodeLowercaseSHA256(readProof.sha256),
                      WindowsSMBWireContract.constantTimeEqual(expected, observed) else {
                    throw WindowsSMBPreparationFailure(stage: .bcdRead)
                }
            }
        } catch let failure as WindowsSMBPreparationFailure {
            verificationFailure = failure
        } catch {
            verificationFailure = WindowsSMBPreparationFailure(stage: .bcdRead)
        }

        do {
            try await MacOSSMBVerificationCredentialRotationFallback.detach(
                using: MacOSSMBVerificationMountDetacher(runner: runner),
                mountPoint: pending.challenge.mountPoint,
                sourceExpectation: pending.sourceExpectation,
                ownerUserID: pending.ownerUserID,
                rotateUnpublishedCredential: {
                    try await self.rotateUnpublishedCredentialForMountRelease(admission)
                }
            )
            try pending.mountDirectory.removeEmptyDirectory()
            try finishVerificationAttemptCleanup(for: admission)
            pendingAppVerifications.removeValue(forKey: admission.sessionID)
            Self.logger.notice(
                "authenticated SMB verification mount detached before credential publication"
            )
        } catch {
            Self.logger.error("app-attributed SMB verification mount cleanup failed")
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        if let verificationFailure { throw verificationFailure }
        Self.logger.notice(
            "app-attributed authenticated SMB content proof verified files=\(proof.readProofs.count, privacy: .public)"
        )
        // Preserve the qualification evidence contract on the active
        // two-phase path. Reaching this point proves more than the legacy
        // one-process checks: the fixed topology was validated through the
        // authenticated mount, the signed app's full-file digests matched the
        // helper-only snapshot, its write was rejected, and the mount was
        // cleanly detached before credential publication.
        for marker in WindowsSMBAppVerificationContract.completedVerificationEvidenceMarkers {
            Self.logger.notice("\(marker, privacy: .public)")
        }
    }

    /// The local macOS proof credential has never been published at this
    /// point. Rotating it invalidates only that stalled loopback session; the
    /// fresh replacement remains in memory for the later one-time Windows
    /// handoff and keeps the same hidden identity, ACL, share, and SMB policy.
    private func rotateUnpublishedCredentialForMountRelease(
        _ admission: WindowsSMBSessionAdmission
    ) async throws {
        guard let current = await credentials.record(for: admission.sessionID),
              current.principal == admission.principal,
              current.shareName == admission.shareName,
              current.token == nil,
              current.claimedClientPublicKey == nil,
              !current.password.isEmpty,
              let expectedIdentity = roleAccountIdentities[admission.sessionID] else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        let replacement = try Self.randomPassword()
        let observedIdentity = try await roleAccounts.activate(
            principal: admission.principal,
            password: replacement
        )
        guard observedIdentity == expectedIdentity else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        do {
            try await credentials.replaceUnissuedPassword(
                replacement,
                for: admission.sessionID,
                principal: admission.principal
            )
        } catch {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        Self.logger.notice(
            "unpublished local SMB verification credential rotated for bounded mount release"
        )
    }

    /// Idempotently removes a pending app-verification mount before the share,
    /// native SMB lease, credential, or ACL is revoked.
    public func cancelAppAttributedVerification(
        for admission: WindowsSMBSessionAdmission
    ) async throws {
        if let attempt = pendingVerificationAttempts[admission.sessionID] {
            if attempt.launchInvoked {
                try attempt.record.requireWorkerExit(
                    receipt: attempt.receipt,
                    currentBootSessionID: WindowsSMBVerificationBootSession.current()
                )
            }
            try await detachVerificationMount(
                at: attempt.mountDirectory.url,
                sourceExpectation: attempt.sourceExpectation,
                ownerUserID: attempt.ownerUserID
            )
            try attempt.mountDirectory.removeEmptyDirectory()
            try finishVerificationAttemptCleanup(for: admission)
            pendingAppVerifications.removeValue(forKey: admission.sessionID)
            return
        }
        guard let pending = pendingAppVerifications[admission.sessionID] else { return }
        try await detachVerificationMount(
            at: pending.challenge.mountPoint,
            sourceExpectation: pending.sourceExpectation,
            ownerUserID: pending.ownerUserID
        )
        try pending.mountDirectory.removeEmptyDirectory()
        pendingAppVerifications.removeValue(forKey: admission.sessionID)
    }

    /// Absence of a mount is not proof that a physical worker exited. Unknown
    /// ownership remains durable and blocks preparation across helper restart.
    private func finishVerificationAttemptCleanup(for admission: WindowsSMBSessionAdmission) throws {
        guard let attempt = pendingVerificationAttempts[admission.sessionID] else { return }
        guard let verificationJournal else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        if attempt.launchInvoked {
            try attempt.record.requireWorkerExit(
                receipt: attempt.receipt,
                currentBootSessionID: WindowsSMBVerificationBootSession.current()
            )
        }
        try verificationJournal.removeVerificationAttemptAfterCleanup(attempt.record, receipt: attempt.receipt)
        pendingVerificationAttempts.removeValue(forKey: admission.sessionID)
    }

    public func verifyActiveShare(_ admission: WindowsSMBSessionAdmission) async throws {
        guard let record = await credentials.record(for: admission.sessionID),
              verificationWorkerExecutable != nil,
              record.principal == admission.principal,
              record.shareName == admission.shareName else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        guard let serverAddress = try? IPv4Address(rawValue: record.serverAddress),
              let sourceExpectation = try? MacOSSMBVerificationMountSourceExpectation.active(
                  principal: record.principal,
                  serverAddress: serverAddress,
                  shareName: record.shareName
              ) else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }

        let verificationRoot = try Self.prepareVerificationRoot()
        let mountDirectory = try Self.prepareRootVerificationMountPoint(
            in: verificationRoot,
            sessionID: admission.sessionID
        )
        let mountPoint = mountDirectory.url
        var mounted = false
        var failure: Error?
        do {
            try mountDirectory.validatePathIdentity()
            guard let endpoint = URL(string: "smb://\(record.serverAddress)/\(record.shareName)") else {
                throw WindowsSMBPreparationFailure(stage: .loopbackAuthentication)
            }
            let openOptions = NSMutableDictionary(dictionary: [
                kNAUIOptionKey as String: kNAUIOptionNoUI,
                kNetFSAllowLoopbackKey as String: true,
                kNetFSUseGuestKey as String: false,
                kNetFSForceNewSessionKey as String: true,
            ])
            let mountOptions = NSMutableDictionary(dictionary: [
                kNetFSMountFlagsKey as String: NSNumber(value: UInt32(MNT_RDONLY | MNT_DONTBROWSE)),
                kNetFSMountAtMountDirKey as String: true,
                kNetFSSoftMountKey as String: true,
            ])
            let status = try MacOSWindowsSMBClientSecurityPolicy.withInstalledPolicy {
                var mountedPaths: Unmanaged<CFArray>?
                let status = NetFSMountURLSync(
                    endpoint as CFURL,
                    mountPoint as CFURL,
                    record.principal as CFString,
                    record.password as CFString,
                    openOptions,
                    mountOptions,
                    &mountedPaths
                )
                mountedPaths?.release()
                return status
            }
            guard status == 0 else {
                Self.logger.error(
                    "authenticated SMB loopback mount failed netfsStatus=\(status, privacy: .public)"
                )
                throw WindowsSMBPreparationFailure(stage: .loopbackAuthentication)
            }
            mounted = true

            do {
                try verifyNegotiatedSessionSecurity(.required)
            }
            catch { throw WindowsSMBPreparationFailure(stage: .negotiatedSecurity) }

            do {
                try WindowsSMBClientVisibleSourceValidation.validate(at: mountPoint)
                Self.logger.notice("authenticated SMB Setup topology verified")
            } catch {
                Self.logger.error("authenticated SMB Setup topology verification failed")
                throw WindowsSMBPreparationFailure(stage: .bcdRead)
            }

            try Self.verifyBootBCDRead(at: mountPoint)
            try Self.verifyReadOnlyMount(at: mountPoint)
        } catch {
            failure = error
        }

        var detached = !mounted
        if mounted {
            do {
                try await detachVerificationMount(
                    at: mountPoint,
                    sourceExpectation: sourceExpectation
                )
                detached = true
            } catch where failure == nil {
                failure = error
            } catch {
                Self.logger.error(
                    "authenticated SMB verification cleanup also failed after an earlier verification failure"
                )
            }
        }
        if detached { try? mountDirectory.removeEmptyDirectory() }
        if let failure {
            if let preparation = failure as? WindowsSMBPreparationFailure { throw preparation }
            Self.logger.error("authenticated SMB verification failed with an unmapped error")
            throw (failure as? WindowsSMBSessionAdmissionFailure)
                ?? WindowsSMBPreparationFailure(stage: .loopbackAuthentication)
        }
    }

    /// Preserve Build 95's owner-session Disk Arbitration route and exact-path
    /// normal fallback, with current kernel source checks before either route
    /// and before publication can continue.
    private func detachVerificationMount(
        at mountPoint: URL,
        sourceExpectation: MacOSSMBVerificationMountSourceExpectation,
        ownerUserID: UInt32? = nil
    ) async throws {
        try await MacOSSMBVerificationMountDetacher(
            runner: runner
        ).detach(
            mountPoint,
            sourceExpectation: sourceExpectation,
            ownerUserID: ownerUserID
        )
    }

    public func createCredentialHandoff(
        for admission: WindowsSMBSessionAdmission
    ) async throws -> WindowsSMBCredentialHandoff {
        guard let brokerConfiguration,
              admission.clientBinding == brokerConfiguration.expectedClientBinding,
              await credentials.record(for: admission.sessionID) != nil else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        do {
            let issued = try await credentials.issueToken(for: admission.sessionID)
            if broker == nil {
                let candidate = WindowsSMBCredentialBroker(
                    address: brokerConfiguration.address,
                    port: brokerConfiguration.port,
                    vault: credentials,
                    runner: runner
                )
                try await candidate.start()
                broker = candidate
            }
            return try WindowsSMBCredentialHandoff(
                sessionID: admission.sessionID,
                brokerAddress: brokerConfiguration.address,
                brokerPort: brokerConfiguration.port,
                oneTimeToken: issued.token,
                tokenFingerprint: issued.fingerprint,
                bootstrapExecutable: brokerConfiguration.bootstrapExecutable,
                bootstrapSHA256: brokerConfiguration.bootstrapSHA256
            )
        } catch {
            throw WindowsSMBPreparationFailure(stage: .credentialHandoff)
        }
    }

    private func verifyNegotiatedSessionSecurity(
        _ evidence: WindowsSMBVerificationMountSecurityEvidence
    ) throws {
        try evidence.validate()
        Self.logger.notice(
            "client-enforced SMB mount evidence verified policySHA256=\(evidence.policySHA256, privacy: .public) protocolVersionMap=\(evidence.protocolVersionMap, privacy: .public) signingRequired=true signingRequiredVersions=\(evidence.signingRequiredVersions, privacy: .public) sessionEncryptionRequired=true shareEncryptionRequired=true systemConfigurationOverrideAbsent=true"
        )
        Self.logger.notice("negotiated SMB security verified smb2Or3=true signing=true encryption=true")
    }

    typealias AuthenticatedSMBReadOpener = (String, Int32) -> Int32

    /// Execute the controlled NetFS A/B diagnostic required by the protected
    /// Windows source contract. The plain read is the qualifying operation;
    /// O_NOFOLLOW is then measured separately so an SMB-specific EPERM can be
    /// distinguished from a content or ACL failure. Both descriptors are
    /// checked with fstat and perform a real one-byte read.
    static func verifyBootBCDRead(
        at mountPoint: URL,
        opener: AuthenticatedSMBReadOpener = { Darwin.open($0, $1) }
    ) throws {
        let bcdNoFollowErrno = try verifyAuthenticatedSMBFileRead(
            at: mountPoint.appendingPathComponent("boot/bcd"),
            label: "boot/bcd",
            opener: opener
        )
        let setupNoFollowErrno = try verifySetupExeRead(at: mountPoint, opener: opener)
        let behavior = bcdNoFollowErrno == setupNoFollowErrno ? "consistent" : "path-specific"
        logger.notice(
            "authenticated SMB O_NOFOLLOW comparison behavior=\(behavior, privacy: .public) bootBCD_errno=\(bcdNoFollowErrno ?? 0, privacy: .public) setupExe_errno=\(setupNoFollowErrno ?? 0, privacy: .public)"
        )
        logger.notice("authenticated boot/BCD one-byte read verified")
    }

    @discardableResult
    static func verifySetupExeRead(
        at mountPoint: URL,
        opener: AuthenticatedSMBReadOpener = { Darwin.open($0, $1) }
    ) throws -> Int32? {
        try verifyAuthenticatedSMBFileRead(
            at: mountPoint.appendingPathComponent("setup.exe"),
            label: "setup.exe",
            opener: opener
        )
    }

    /// Returns EPERM when only the O_NOFOLLOW probe is rejected, or nil when
    /// both flag sets are supported. Every other result fails closed.
    private static func verifyAuthenticatedSMBFileRead(
        at file: URL,
        label: String,
        opener: AuthenticatedSMBReadOpener
    ) throws -> Int32? {
        var pathMetadata = stat()
        let lstatStatus = lstat(file.path, &pathMetadata)
        let lstatErrno = lstatStatus == 0 ? 0 : errno
        logger.notice(
            "authenticated SMB read probe file=\(label, privacy: .public) operation=lstat status=\(lstatStatus, privacy: .public) errno=\(lstatErrno, privacy: .public) mode=\(String(format: "%o", pathMetadata.st_mode), privacy: .public) size=\(pathMetadata.st_size, privacy: .public) uid=\(pathMetadata.st_uid, privacy: .public) gid=\(pathMetadata.st_gid, privacy: .public)"
        )
        guard lstatStatus == 0,
              pathMetadata.st_mode & S_IFMT == S_IFREG,
              pathMetadata.st_size > 0 else {
            throw WindowsSMBPreparationFailure(stage: .bcdRead)
        }

        let plainErrno = try performAuthenticatedSMBReadProbe(
            at: file,
            label: label,
            variant: "plain",
            flags: O_RDONLY | O_CLOEXEC,
            expectedMetadata: pathMetadata,
            opener: opener
        )
        guard plainErrno == nil else {
            throw WindowsSMBPreparationFailure(stage: .bcdRead)
        }

        let noFollowErrno = try performAuthenticatedSMBReadProbe(
            at: file,
            label: label,
            variant: "nofollow",
            flags: O_RDONLY | O_CLOEXEC | O_NOFOLLOW,
            expectedMetadata: pathMetadata,
            opener: opener
        )
        guard noFollowErrno == nil || noFollowErrno == EPERM else {
            throw WindowsSMBPreparationFailure(stage: .bcdRead)
        }
        if noFollowErrno == EPERM {
            logger.notice(
                "authenticated SMB read probe file=\(label, privacy: .public) variant=nofollow accepted-rejection errno=\(EPERM, privacy: .public) safety=lstat-fstat-read-only-snapshot"
            )
        }
        return noFollowErrno
    }

    /// A non-nil return is the exact errno from open. Once open succeeds,
    /// fstat, read, and close are all mandatory and any failure throws.
    private static func performAuthenticatedSMBReadProbe(
        at file: URL,
        label: String,
        variant: String,
        flags: Int32,
        expectedMetadata: stat,
        opener: AuthenticatedSMBReadOpener
    ) throws -> Int32? {
        let descriptor = opener(file.path, flags)
        let openErrno = descriptor >= 0 ? 0 : errno
        logger.notice(
            "authenticated SMB read probe file=\(label, privacy: .public) variant=\(variant, privacy: .public) operation=open descriptor=\(descriptor, privacy: .public) errno=\(openErrno, privacy: .public)"
        )
        guard descriptor >= 0 else { return openErrno }

        var descriptorMetadata = stat()
        let fstatStatus = fstat(descriptor, &descriptorMetadata)
        let fstatErrno = fstatStatus == 0 ? 0 : errno
        logger.notice(
            "authenticated SMB read probe file=\(label, privacy: .public) variant=\(variant, privacy: .public) operation=fstat status=\(fstatStatus, privacy: .public) errno=\(fstatErrno, privacy: .public) mode=\(String(format: "%o", descriptorMetadata.st_mode), privacy: .public) size=\(descriptorMetadata.st_size, privacy: .public)"
        )

        var byte: UInt8 = 0
        var readCount = -1
        var readErrno: Int32 = 0
        if fstatStatus == 0 {
            while true {
                readCount = withUnsafeMutableBytes(of: &byte) { buffer in
                    read(descriptor, buffer.baseAddress, buffer.count)
                }
                readErrno = readCount < 0 ? errno : 0
                if readCount < 0, readErrno == EINTR { continue }
                break
            }
            logger.notice(
                "authenticated SMB read probe file=\(label, privacy: .public) variant=\(variant, privacy: .public) operation=read result=\(readCount, privacy: .public) errno=\(readErrno, privacy: .public)"
            )
        } else {
            logger.error(
                "authenticated SMB read probe file=\(label, privacy: .public) variant=\(variant, privacy: .public) operation=read result=skipped errno=0"
            )
        }

        let closeStatus = close(descriptor)
        let closeErrno = closeStatus == 0 ? 0 : errno
        logger.notice(
            "authenticated SMB read probe file=\(label, privacy: .public) variant=\(variant, privacy: .public) operation=close status=\(closeStatus, privacy: .public) errno=\(closeErrno, privacy: .public)"
        )

        guard fstatStatus == 0,
              descriptorMetadata.st_mode & S_IFMT == S_IFREG,
              descriptorMetadata.st_size > 0,
              descriptorMetadata.st_size == expectedMetadata.st_size,
              readCount == 1,
              readErrno == 0,
              closeStatus == 0 else {
            throw WindowsSMBPreparationFailure(stage: .bcdRead)
        }
        return nil
    }

    private static func verifyReadOnlyMount(at mountPoint: URL) throws {
        let writeProbe = mountPoint.appendingPathComponent(".pxease-read-only-probe")
        let descriptor = open(
            writeProbe.path,
            O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW,
            mode_t(0o600)
        )
        if descriptor >= 0 {
            _ = close(descriptor)
            _ = unlink(writeProbe.path)
            logger.error("authenticated SMB read-only probe unexpectedly created a file")
            throw WindowsSMBPreparationFailure(stage: .readOnlyProbe)
        }
        let code = errno
        guard [EROFS, EACCES, EPERM].contains(code) else {
            logger.error(
                "authenticated SMB read-only probe failed unexpectedly errno=\(code, privacy: .public)"
            )
            throw WindowsSMBPreparationFailure(stage: .readOnlyProbe)
        }
        logger.notice(
            "authenticated SMB read-only write rejection verified errno=\(code, privacy: .public)"
        )
    }

    private static func prepareVerificationRoot() throws -> PrivilegedWindowsSMBDirectoryHandle {
        do {
            let root = try PrivilegedWindowsSMBDirectoryAuthority.openVerificationRoot()
            guard root.url == WindowsSMBAppVerificationContract.verificationRoot.standardizedFileURL else {
                throw PrivilegedWindowsSMBDirectoryFailure.pathReplaced
            }
            return root
        } catch {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
    }

    private static func prepareUserVerificationMountPoint(
        in verificationRoot: PrivilegedWindowsSMBDirectoryHandle,
        sessionID: UUID,
        ownerUserID: UInt32
    ) throws -> PrivilegedWindowsSMBDirectoryHandle {
        guard let account = getpwuid(uid_t(ownerUserID)) else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        let ownerGroupID = account.pointee.pw_gid
        do {
            return try verificationRoot.createExclusiveSecureDirectory(
                named: sessionID.uuidString,
                ownerID: uid_t(ownerUserID),
                groupID: ownerGroupID,
                permissions: mode_t(0o700)
            )
        } catch PrivilegedWindowsSMBDirectoryFailure.conflict {
            throw WindowsSMBSessionAdmissionFailure.clientConflict
        } catch {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
    }

    private static func prepareRootVerificationMountPoint(
        in verificationRoot: PrivilegedWindowsSMBDirectoryHandle,
        sessionID: UUID
    ) throws -> PrivilegedWindowsSMBDirectoryHandle {
        do {
            return try verificationRoot.createExclusiveSecureDirectory(
                named: sessionID.uuidString,
                ownerID: 0,
                groupID: 0,
                permissions: mode_t(0o700)
            )
        } catch PrivilegedWindowsSMBDirectoryFailure.conflict {
            throw WindowsSMBSessionAdmissionFailure.clientConflict
        } catch {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
    }

    private static func validateMounterExecutable(_ executable: URL) throws {
        let standardized = executable.standardizedFileURL
        let canonical = standardized.resolvingSymlinksInPath()
        let launchServices = standardized.deletingLastPathComponent()
        var metadata = stat()
        guard executable.isFileURL,
              standardized.path == canonical.path,
              standardized.lastPathComponent == "PXEStudioDaemon",
              launchServices.lastPathComponent == "LaunchServices",
              launchServices.deletingLastPathComponent().lastPathComponent == "Library",
              lstat(standardized.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == 0,
              metadata.st_mode & (S_IWGRP | S_IWOTH) == 0,
              access(standardized.path, X_OK) == 0 else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
    }

    private static func decodeLowercaseSHA256(_ value: String) -> Data? {
        guard WindowsSMBAppVerificationContract.isLowercaseSHA256(value) else { return nil }
        let characters = Array(value.utf8)
        var result = Data(capacity: 32)
        for index in stride(from: 0, to: characters.count, by: 2) {
            func nibble(_ byte: UInt8) -> UInt8? {
                switch byte {
                case 48...57: byte - 48
                case 97...102: byte - 87
                default: nil
                }
            }
            guard let high = nibble(characters[index]),
                  let low = nibble(characters[index + 1]) else { return nil }
            result.append((high << 4) | low)
        }
        return result
    }

    private static func aclGrants(
        for configuration: WindowsSMBCredentialBrokerConfiguration
    ) throws -> [MacOSWindowsSMBACLGrant] {
        configuration.sourceTraversalRoots.map {
            MacOSWindowsSMBACLGrant(item: $0, access: .traverse)
        } + (try MacOSWindowsSMBSessionACL.publicationGrants(at: configuration.aclRoot))
    }

    private static func isProviderPrincipal(_ principal: String) -> Bool {
        principal == MacOSWindowsSMBRoleAccountStore.stablePrincipal
    }

    private static func randomPassword() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = bytes.withUnsafeMutableBytes { buffer in
            guard let baseAddress = buffer.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, buffer.count, baseAddress)
        }
        guard status == errSecSuccess else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}

public struct LocalWindowsSMBSessionAdmissionProvider: WindowsSMBSessionAdmissionProviding {
    public init() {}

    public func admit(_ request: WindowsSMBSessionAdmissionRequest) async throws -> WindowsSMBSessionAdmission {
        try WindowsSMBSessionAdmission(
            sessionID: request.sessionID,
            shareName: request.shareName,
            principal: "guest",
            clientBinding: request.clientBinding,
            credentialReference: UUID(),
            expiresAt: request.expiresAt
        )
    }

    public func revoke(_ admission: WindowsSMBSessionAdmission) async throws {}

    public func reconcileAndRevoke(_ admission: WindowsSMBSessionAdmission) async throws {}
}
