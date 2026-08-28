import Darwin
import Foundation
import NetFS
import PXECore

/// Non-secret input for the helper executable's narrow user-session mount
/// mode. The password is supplied separately on stdin and never appears in an
/// argument, environment variable, log, or file.
public struct WindowsSMBVerificationMountRequest: Codable, Sendable, Equatable {
    public let admission: WindowsSMBSessionAdmission
    public let serverAddress: PXECore.IPv4Address
    public let mountPoint: URL
    public let ownerUserID: UInt32

    public init(
        admission: WindowsSMBSessionAdmission,
        serverAddress: PXECore.IPv4Address,
        mountPoint: URL,
        ownerUserID: UInt32
    ) throws {
        self.admission = admission
        self.serverAddress = serverAddress
        self.mountPoint = mountPoint
        self.ownerUserID = ownerUserID
        try validate()
    }

    public func validate() throws {
        try admission.validate()
        let expected = WindowsSMBAppVerificationContract.verificationRoot
            .appendingPathComponent(admission.sessionID.uuidString, isDirectory: true)
            .standardizedFileURL
        guard admission.principal == MacOSWindowsSMBRoleAccountStore.stablePrincipal,
              ownerUserID > 0,
              mountPoint.isFileURL,
              mountPoint.standardizedFileURL.path == expected.path else {
            throw ServiceError.invalidConfiguration(
                "The Windows SMB verification mount request is invalid."
            )
        }
    }
}

public struct WindowsSMBVerificationMountResult: Codable, Sendable, Equatable {
    public let sessionID: UUID
    public let mountPoint: URL

    public init(sessionID: UUID, mountPoint: URL) {
        self.sessionID = sessionID
        self.mountPoint = mountPoint
    }

    public func validate(for request: WindowsSMBVerificationMountRequest) throws {
        guard sessionID == request.admission.sessionID,
              mountPoint.standardizedFileURL.path
                == request.mountPoint.standardizedFileURL.path else {
            throw ServiceError.invalidConfiguration(
                "The Windows SMB verification mount result is not bound to its request."
            )
        }
    }
}

public enum WindowsSMBVerificationMountProcess {
    /// Runs only in the signed helper's explicit user-session subprocess mode.
    /// The caller must already have created the exact UID-owned 0700 mount
    /// directory beneath the root-owned 0711 verification root.
    public static func mount(
        request: WindowsSMBVerificationMountRequest,
        passwordData: inout Data
    ) throws -> WindowsSMBVerificationMountResult {
        defer {
            if !passwordData.isEmpty {
                passwordData.resetBytes(in: passwordData.startIndex..<passwordData.endIndex)
            }
        }
        try request.validate()
        guard geteuid() == uid_t(request.ownerUserID),
              getuid() == uid_t(request.ownerUserID),
              passwordData.count == 64,
              passwordData.allSatisfy({
                  ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102)
              }),
              let password = String(data: passwordData, encoding: .utf8) else {
            throw WindowsSMBPreparationFailure(stage: .loopbackAuthentication)
        }

        try validateMountDirectory(request.mountPoint, ownerUserID: request.ownerUserID)
        guard let endpoint = URL(
            string: "smb://\(request.serverAddress.rawValue)/\(request.admission.shareName)"
        ) else {
            throw WindowsSMBPreparationFailure(stage: .loopbackAuthentication)
        }

        let openOptions = NSMutableDictionary(dictionary: [
            kNAUIOptionKey as String: kNAUIOptionNoUI,
            kNetFSAllowLoopbackKey as String: true,
            kNetFSUseGuestKey as String: false,
            kNetFSForceNewSessionKey as String: true,
            kNetFSNoUserPreferencesKey as String: true,
        ])
        let mountOptions = NSMutableDictionary(dictionary: [
            kNetFSMountFlagsKey as String: NSNumber(
                value: UInt32(MNT_RDONLY | MNT_DONTBROWSE)
            ),
            kNetFSMountAtMountDirKey as String: true,
            kNetFSSoftMountKey as String: true,
        ])
        var mountedPaths: Unmanaged<CFArray>?
        let status = NetFSMountURLSync(
            endpoint as CFURL,
            request.mountPoint as CFURL,
            request.admission.principal as CFString,
            password as CFString,
            openOptions,
            mountOptions,
            &mountedPaths
        )
        mountedPaths?.release()
        guard status == 0 else {
            throw WindowsSMBPreparationFailure(stage: .loopbackAuthentication)
        }
        try validateMountedNamespace(request.mountPoint)
        return WindowsSMBVerificationMountResult(
            sessionID: request.admission.sessionID,
            mountPoint: request.mountPoint
        )
    }

    private static func validateMountDirectory(
        _ mountPoint: URL,
        ownerUserID: UInt32
    ) throws {
        var parentMetadata = stat()
        var mountMetadata = stat()
        let accessPermissions = mode_t(S_IRWXU | S_IRWXG | S_IRWXO)
        let parent = mountPoint.deletingLastPathComponent().standardizedFileURL
        guard parent.path == WindowsSMBAppVerificationContract.verificationRoot.path,
              lstat(parent.path, &parentMetadata) == 0,
              parentMetadata.st_mode & S_IFMT == S_IFDIR,
              parentMetadata.st_uid == 0,
              parentMetadata.st_mode & accessPermissions == 0o711,
              lstat(mountPoint.path, &mountMetadata) == 0,
              mountMetadata.st_mode & S_IFMT == S_IFDIR,
              mountMetadata.st_uid == uid_t(ownerUserID),
              mountMetadata.st_mode & accessPermissions == 0o700 else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }

        var filesystem = statfs()
        guard statfs(mountPoint.path, &filesystem) == 0 else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        var mountedAtBuffer = filesystem.f_mntonname
        let capacity = MemoryLayout.size(ofValue: mountedAtBuffer)
        let mountedAt = withUnsafePointer(to: &mountedAtBuffer) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: capacity) {
                String(cString: $0)
            }
        }
        guard URL(fileURLWithPath: mountedAt).standardizedFileURL.path
                != mountPoint.standardizedFileURL.path else {
            throw WindowsSMBSessionAdmissionFailure.clientConflict
        }
    }

    private static func validateMountedNamespace(_ mountPoint: URL) throws {
        var filesystem = statfs()
        guard statfs(mountPoint.path, &filesystem) == 0 else {
            throw WindowsSMBPreparationFailure(stage: .loopbackAuthentication)
        }
        var typeBuffer = filesystem.f_fstypename
        var mountBuffer = filesystem.f_mntonname
        let typeCapacity = MemoryLayout.size(ofValue: typeBuffer)
        let mountCapacity = MemoryLayout.size(ofValue: mountBuffer)
        let type = withUnsafePointer(to: &typeBuffer) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: typeCapacity) {
                String(cString: $0)
            }
        }
        let mountedAt = withUnsafePointer(to: &mountBuffer) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: mountCapacity) {
                String(cString: $0)
            }
        }
        guard type.lowercased() == "smbfs",
              URL(fileURLWithPath: mountedAt).standardizedFileURL.path
                == mountPoint.standardizedFileURL.path,
              filesystem.f_flags & UInt32(MNT_RDONLY) != 0 else {
            throw WindowsSMBPreparationFailure(stage: .loopbackAuthentication)
        }
    }
}
