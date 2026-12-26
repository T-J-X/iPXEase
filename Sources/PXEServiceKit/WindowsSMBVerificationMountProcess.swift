import CryptoKit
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
    public let attemptID: UUID

    public init(
        admission: WindowsSMBSessionAdmission,
        serverAddress: PXECore.IPv4Address,
        mountPoint: URL,
        ownerUserID: UInt32,
        attemptID: UUID = UUID()
    ) throws {
        self.admission = admission
        self.serverAddress = serverAddress
        self.mountPoint = mountPoint
        self.ownerUserID = ownerUserID
        self.attemptID = attemptID
        try validate()
    }

    public func validate() throws {
        try admission.validate()
        let expected = WindowsSMBAppVerificationContract.verificationRoot
            .appendingPathComponent(admission.sessionID.uuidString, isDirectory: true)
            .standardizedFileURL
        guard admission.principal == MacOSWindowsSMBRoleAccountStore.stablePrincipal,
              ownerUserID > 0,
              attemptID != PXECoreContractIdentifiers.zeroUUID,
              mountPoint.isFileURL,
              mountPoint.standardizedFileURL.path == expected.path else {
            throw ServiceError.invalidConfiguration(
                "The Windows SMB verification mount request is invalid."
            )
        }
    }
}

/// Non-secret proof of the exact documented macOS SMB client policy that was
/// active when the authenticated verification mount succeeded. `nsmb.conf(5)`
/// defines these controls; forcing them before negotiation means mount success
/// itself is fail-closed evidence, without opening a second SMB client session.
public struct WindowsSMBVerificationMountSecurityEvidence:
    Codable,
    Sendable,
    Equatable
{
    public let protocolVersionMap: UInt32
    public let signingRequired: Bool
    public let signingRequiredVersions: UInt32
    public let sessionEncryptionRequired: Bool
    public let shareEncryptionRequired: Bool
    public let systemConfigurationOverrideAbsent: Bool
    public let policySHA256: String

    public init(
        protocolVersionMap: UInt32,
        signingRequired: Bool,
        signingRequiredVersions: UInt32,
        sessionEncryptionRequired: Bool,
        shareEncryptionRequired: Bool,
        systemConfigurationOverrideAbsent: Bool,
        policySHA256: String
    ) {
        self.protocolVersionMap = protocolVersionMap
        self.signingRequired = signingRequired
        self.signingRequiredVersions = signingRequiredVersions
        self.sessionEncryptionRequired = sessionEncryptionRequired
        self.shareEncryptionRequired = shareEncryptionRequired
        self.systemConfigurationOverrideAbsent = systemConfigurationOverrideAbsent
        self.policySHA256 = policySHA256
    }

    public static var required: Self {
        Self(
            protocolVersionMap: 4,
            signingRequired: true,
            signingRequiredVersions: 4,
            sessionEncryptionRequired: true,
            shareEncryptionRequired: true,
            systemConfigurationOverrideAbsent: true,
            policySHA256: MacOSWindowsSMBClientSecurityPolicy.canonicalSHA256
        )
    }

    public func validate() throws {
        guard self == Self.required else {
            throw WindowsSMBPreparationFailure(stage: .negotiatedSecurity)
        }
    }
}

public struct WindowsSMBVerificationMountResult: Codable, Sendable, Equatable {
    public let sessionID: UUID
    public let mountPoint: URL
    public let securityEvidence: WindowsSMBVerificationMountSecurityEvidence

    public init(
        sessionID: UUID,
        mountPoint: URL,
        securityEvidence: WindowsSMBVerificationMountSecurityEvidence
    ) {
        self.sessionID = sessionID
        self.mountPoint = mountPoint
        self.securityEvidence = securityEvidence
    }

    public func validate(for request: WindowsSMBVerificationMountRequest) throws {
        guard sessionID == request.admission.sessionID,
              mountPoint.standardizedFileURL.path
                == request.mountPoint.standardizedFileURL.path else {
            throw ServiceError.invalidConfiguration(
                "The Windows SMB verification mount result is not bound to its request."
            )
        }
        try securityEvidence.validate()
    }
}

/// Only the native NetFS return site emits this value, after policy cleanup.
/// Positive values are documented errno; negative values are OSStatus.
public struct WindowsSMBVerificationNativeMountFailure: Error, Sendable {
    public let status: Int32

    public init(status: Int32) {
        self.status = status
    }
}

/// Bind an explicit signed mounter to its kernel birth identity. The wrapper's
/// termination event and a JSON response are not evidence of this child's exit.
public struct WindowsSMBVerificationWorkerIdentity: Codable, Sendable, Equatable {
    public let processIdentifier: Int32
    public let startTimeSeconds: UInt64
    public let startTimeMicroseconds: UInt64
    public let ownerUserID: UInt32

    public static func captureCurrent() throws -> Self {
        guard let identity = try inspect(processIdentifier: getpid()),
              identity.ownerUserID == getuid(),
              getuid() == geteuid() else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        return identity
    }

    func validate(ownerUserID: UInt32) throws {
        guard processIdentifier > 1,
              startTimeSeconds > 0,
              startTimeMicroseconds < 1_000_000,
              self.ownerUserID == ownerUserID,
              ownerUserID > 0 else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
    }

    func requireExited(
        inspect: (Int32) throws -> Self? = Self.inspect(processIdentifier:)
    ) throws {
        guard try hasExited(inspect: inspect) else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
    }

    /// Valid stdout can arrive just before main returns. Allow that final exit
    /// briefly within the caller's remaining deadline; uncertain inspection is
    /// terminal and timeout retains durable ownership instead of retrying.
    func waitForExit(
        timeout: Duration,
        clock: any WindowsSMBReadinessClock = WindowsSMBContinuousReadinessClock(),
        inspect: @Sendable (Int32) throws -> Self? = Self.inspect(processIdentifier:)
    ) async throws {
        guard timeout >= .zero, timeout <= .seconds(2) else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        let deadline = (await clock.now()) + timeout
        while true {
            try Task.checkCancellation()
            if try hasExited(inspect: inspect) { return }
            let now = await clock.now()
            try Task.checkCancellation()
            guard now < deadline else {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            try await clock.sleep(for: min(.milliseconds(25), deadline - now))
        }
    }

    private func hasExited(inspect: (Int32) throws -> Self?) throws -> Bool {
        guard let current = try inspect(processIdentifier) else { return true }
        guard current.processIdentifier == processIdentifier else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        // A reused PID proves this earlier birth exited. Never signal it.
        return current.startTimeSeconds != startTimeSeconds
            || current.startTimeMicroseconds != startTimeMicroseconds
    }

    private static func inspect(processIdentifier: Int32) throws -> Self? {
        guard processIdentifier > 1 else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        let count = proc_pidinfo(processIdentifier, PROC_PIDTBSDINFO, 0, &info, size)
        if count == size {
            return Self(
                processIdentifier: processIdentifier,
                startTimeSeconds: info.pbi_start_tvsec,
                startTimeMicroseconds: info.pbi_start_tvusec,
                ownerUserID: info.pbi_uid
            )
        }
        // Failure to inspect is not absence. Only an explicit ESRCH establishes
        // disappearance; denied/partial/unknown observations remain blocked.
        errno = 0
        if kill(processIdentifier, 0) == -1, errno == ESRCH { return nil }
        throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
    }
}

/// Bounded, non-secret response of the private signed-worker protocol. It is
/// bound to one fresh attempt; a status error never contains success evidence.
public struct WindowsSMBVerificationMountWorkerOutcome: Codable, Sendable, Equatable {
    public let attemptID: UUID
    public let sessionID: UUID
    public let mountPoint: URL
    public let ownerUserID: UInt32
    public let worker: WindowsSMBVerificationWorkerIdentity
    public let result: WindowsSMBVerificationMountResult?
    public let nativeStatus: Int32?

    static func decodeCompletedCommand(
        _ command: CommandResult,
        for request: WindowsSMBVerificationMountRequest
    ) throws -> Self {
        guard command.status == 0, command.standardOutput.count <= 16 * 1_024,
              let outcome = try? JSONDecoder().decode(Self.self, from: command.standardOutput) else {
            throw WindowsSMBPreparationFailure(stage: .loopbackAuthentication)
        }
        try outcome.validate(for: request)
        return outcome
    }

    public init(
        request: WindowsSMBVerificationMountRequest,
        worker: WindowsSMBVerificationWorkerIdentity,
        result: WindowsSMBVerificationMountResult?,
        nativeStatus: Int32?
    ) {
        attemptID = request.attemptID
        sessionID = request.admission.sessionID
        mountPoint = request.mountPoint
        ownerUserID = request.ownerUserID
        self.worker = worker
        self.result = result
        self.nativeStatus = nativeStatus
    }

    public func validate(for request: WindowsSMBVerificationMountRequest) throws {
        try request.validate()
        guard attemptID == request.attemptID,
              sessionID == request.admission.sessionID,
              mountPoint == request.mountPoint,
              ownerUserID == request.ownerUserID,
              (result == nil) != (nativeStatus == nil),
              nativeStatus != 0 else {
            throw WindowsSMBPreparationFailure(stage: .loopbackAuthentication)
        }
        try worker.validate(ownerUserID: request.ownerUserID)
        if let result { try result.validate(for: request) }
    }
}

/// Non-secret input for the signed helper's exact verification-unmount mode.
/// The privileged parent first binds this request to the kernel-reported SMB
/// source. The child then repeats that identity check in the mount owner's
/// audit session before issuing one normal `unmount(2)` call with flags zero.
public struct WindowsSMBVerificationUnmountRequest: Codable, Sendable, Equatable {
    public let sessionID: UUID
    public let mountPoint: URL
    public let expectedSource: String
    public let expectedEffectiveUserID: UInt32

    public init(
        sessionID: UUID,
        mountPoint: URL,
        expectedSource: String,
        expectedEffectiveUserID: UInt32
    ) throws {
        self.sessionID = sessionID
        self.mountPoint = mountPoint
        self.expectedSource = expectedSource
        self.expectedEffectiveUserID = expectedEffectiveUserID
        try validate()
    }

    public func validate() throws {
        let expectedMountPoint = WindowsSMBAppVerificationContract.verificationRoot
            .appendingPathComponent(sessionID.uuidString, isDirectory: true)
            .standardizedFileURL
        let prefix = "//\(MacOSWindowsSMBRoleAccountStore.stablePrincipal)@"
        guard sessionID != PXECoreContractIdentifiers.zeroUUID,
              mountPoint.isFileURL,
              mountPoint.standardizedFileURL.path == expectedMountPoint.path,
              expectedSource.hasPrefix(prefix) else {
            throw ServiceError.invalidConfiguration(
                "The Windows SMB verification unmount request is invalid."
            )
        }
        let endpoint = expectedSource.dropFirst(prefix.count)
            .split(separator: "/", omittingEmptySubsequences: false)
        guard endpoint.count == 2,
              let expectation = try? MacOSSMBVerificationMountSourceExpectation.recovery(
                  shareName: String(endpoint[1])
              ),
              expectation.accepts(expectedSource) else {
            throw ServiceError.invalidConfiguration(
                "The Windows SMB verification unmount source is invalid."
            )
        }
    }
}

public struct WindowsSMBVerificationUnmountResult: Codable, Sendable, Equatable {
    public let sessionID: UUID
    public let mountPoint: URL
    public let detachedSource: String

    public init(sessionID: UUID, mountPoint: URL, detachedSource: String) {
        self.sessionID = sessionID
        self.mountPoint = mountPoint
        self.detachedSource = detachedSource
    }

    public func validate(for request: WindowsSMBVerificationUnmountRequest) throws {
        guard sessionID == request.sessionID,
              mountPoint.standardizedFileURL.path
                == request.mountPoint.standardizedFileURL.path,
              detachedSource == request.expectedSource else {
            throw ServiceError.invalidConfiguration(
                "The Windows SMB verification unmount result is not bound to its request."
            )
        }
    }
}

/// Installs a deterministic policy in a process-private temporary HOME. The
/// production caller is a signed, single-purpose mount subprocess; the legacy
/// provider invokes this synchronously without an actor suspension. The policy
/// contains no credential and is removed as soon as NetFS returns.
enum MacOSWindowsSMBClientSecurityPolicy {
    static let systemConfiguration = URL(fileURLWithPath: "/etc/nsmb.conf")
    static let canonicalText = """
    [default]
    minauth=ntlmv2
    port445=no_netbios
    protocol_vers_map=4
    signing_required=yes
    signing_alg_map=3
    signing_req_vers=4
    validate_neg_off=no
    force_sess_encrypt=yes
    force_share_encrypt=yes
    encrypt_cipher_map=15
    mc_on=no

    """
    static let canonicalData = Data(canonicalText.utf8)
    static let canonicalSHA256 = SHA256.hash(data: canonicalData)
        .map { String(format: "%02x", $0) }
        .joined()

    static func makeIsolatedHome(
        fileManager: FileManager = .default,
        temporaryDirectory: URL? = nil
    ) throws -> URL {
        let parent = (temporaryDirectory ?? fileManager.temporaryDirectory)
            .standardizedFileURL
        guard parent.isFileURL else {
            throw WindowsSMBPreparationFailure(stage: .negotiatedSecurity)
        }
        let root = parent.appendingPathComponent(
            "PXEStudio-SMBPolicy-\(UUID().uuidString)",
            isDirectory: true
        )
        let library = root.appendingPathComponent("Library", isDirectory: true)
        let preferences = library.appendingPathComponent("Preferences", isDirectory: true)
        let configuration = preferences.appendingPathComponent("nsmb.conf")

        do {
            try fileManager.createDirectory(
                at: root,
                withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700]
            )
            try fileManager.createDirectory(
                at: preferences,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            guard chmod(root.path, 0o700) == 0,
                  chmod(library.path, 0o700) == 0,
                  chmod(preferences.path, 0o700) == 0 else {
                throw WindowsSMBPreparationFailure(stage: .negotiatedSecurity)
            }
            try canonicalData.write(to: configuration, options: .atomic)
            guard chmod(configuration.path, 0o600) == 0 else {
                throw WindowsSMBPreparationFailure(stage: .negotiatedSecurity)
            }
            try validatePolicyHome(root, configuration: configuration)
            return root
        } catch {
            try? fileManager.removeItem(at: root)
            if let preparation = error as? WindowsSMBPreparationFailure {
                throw preparation
            }
            throw WindowsSMBPreparationFailure(stage: .negotiatedSecurity)
        }
    }

    static func withInstalledPolicy<T>(
        fileManager: FileManager = .default,
        systemConfiguration: URL = MacOSWindowsSMBClientSecurityPolicy.systemConfiguration,
        operation: () throws -> T
    ) throws -> T {
        try validateSystemConfigurationAbsent(at: systemConfiguration)
        let root = try makeIsolatedHome(fileManager: fileManager)
        let originalHome = getenv("HOME").map { String(cString: $0) }
        guard setenv("HOME", root.path, 1) == 0 else {
            try? fileManager.removeItem(at: root)
            throw WindowsSMBPreparationFailure(stage: .negotiatedSecurity)
        }

        let result: Result<T, Error>
        do {
            result = .success(try operation())
        } catch {
            result = .failure(error)
        }

        let restoreStatus: Int32
        if let originalHome {
            restoreStatus = setenv("HOME", originalHome, 1)
        } else {
            restoreStatus = unsetenv("HOME")
        }
        let cleanupSucceeded: Bool
        do {
            try fileManager.removeItem(at: root)
            cleanupSucceeded = true
        } catch {
            cleanupSucceeded = false
        }

        let systemConfigurationStillAbsent: Bool
        do {
            try validateSystemConfigurationAbsent(at: systemConfiguration)
            systemConfigurationStillAbsent = true
        } catch {
            systemConfigurationStillAbsent = false
        }

        guard restoreStatus == 0,
              cleanupSucceeded,
              systemConfigurationStillAbsent else {
            throw WindowsSMBPreparationFailure(stage: .negotiatedSecurity)
        }

        switch result {
        case .failure(let error):
            throw error
        case .success(let value):
            return value
        }
    }

    /// Apple merges `/etc/nsmb.conf` after the per-user file, so any global
    /// file could override this transaction's exact fail-closed controls. A
    /// protected mount therefore rejects its presence before and after NetFS.
    static func validateSystemConfigurationAbsent(at configuration: URL) throws {
        guard configuration.isFileURL, configuration.path.hasPrefix("/") else {
            throw WindowsSMBPreparationFailure(stage: .negotiatedSecurity)
        }
        var metadata = stat()
        errno = 0
        guard lstat(configuration.path, &metadata) != 0,
              errno == ENOENT else {
            throw WindowsSMBPreparationFailure(stage: .negotiatedSecurity)
        }
    }

    private static func validatePolicyHome(
        _ root: URL,
        configuration: URL
    ) throws {
        let library = root.appendingPathComponent("Library", isDirectory: true)
        let preferences = library.appendingPathComponent("Preferences", isDirectory: true)
        try validateNode(root, type: S_IFDIR, permissions: 0o700)
        try validateNode(library, type: S_IFDIR, permissions: 0o700)
        try validateNode(preferences, type: S_IFDIR, permissions: 0o700)
        try validateNode(configuration, type: S_IFREG, permissions: 0o600)
        guard try Data(contentsOf: configuration) == canonicalData else {
            throw WindowsSMBPreparationFailure(stage: .negotiatedSecurity)
        }
    }

    private static func validateNode(
        _ url: URL,
        type: mode_t,
        permissions: mode_t
    ) throws {
        var metadata = stat()
        let accessPermissions = mode_t(S_IRWXU | S_IRWXG | S_IRWXO)
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == type,
              metadata.st_uid == geteuid(),
              metadata.st_mode & accessPermissions == permissions else {
            throw WindowsSMBPreparationFailure(stage: .negotiatedSecurity)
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
        ])
        let mountOptions = NSMutableDictionary(dictionary: [
            kNetFSMountFlagsKey as String: NSNumber(
                value: UInt32(MNT_RDONLY | MNT_DONTBROWSE)
            ),
            kNetFSMountAtMountDirKey as String: true,
            kNetFSSoftMountKey as String: true,
        ])
        let status = try MacOSWindowsSMBClientSecurityPolicy.withInstalledPolicy {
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
            return status
        }
        guard status == 0 else {
            // The installed policy has already been restored and removed.
            // Only this exact native return site may produce retry probation;
            // policy, request, topology and permission errors stay terminal.
            throw WindowsSMBVerificationNativeMountFailure(status: status)
        }
        try validateMountedNamespace(request.mountPoint)
        return WindowsSMBVerificationMountResult(
            sessionID: request.admission.sessionID,
            mountPoint: request.mountPoint,
            securityEvidence: .required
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

public enum WindowsSMBVerificationUnmountProcess {
    typealias MountInspector = @Sendable (String) -> MacOSSMBVerificationMountObservation
    typealias UnmountOperation = @Sendable (String, Int32) -> Int32

    /// Runs only in the signed helper's explicit user-session subprocess mode.
    /// It accepts no credential, performs no force-unmount, and cannot target
    /// anything outside the fixed per-session verification root.
    public static func unmount(
        request: WindowsSMBVerificationUnmountRequest
    ) throws -> WindowsSMBVerificationUnmountResult {
        try unmount(
            request: request,
            mountInspector: inspectExactMountPoint,
            unmountOperation: { path, flags in
                path.withCString { Darwin.unmount($0, flags) }
            }
        )
    }

    static func unmount(
        request: WindowsSMBVerificationUnmountRequest,
        mountInspector: @escaping MountInspector,
        unmountOperation: @escaping UnmountOperation
    ) throws -> WindowsSMBVerificationUnmountResult {
        try request.validate()
        guard getuid() == uid_t(request.expectedEffectiveUserID),
              geteuid() == uid_t(request.expectedEffectiveUserID) else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        let exactPath = request.mountPoint.standardizedFileURL.path
        switch mountInspector(exactPath) {
        case .mounted(let fileSystemType, let source):
            guard fileSystemType == "smbfs",
                  source == request.expectedSource else {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
        case .absent, .unavailable:
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }

        errno = 0
        guard unmountOperation(exactPath, 0) == 0 else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        guard mountInspector(exactPath) == .absent else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        return WindowsSMBVerificationUnmountResult(
            sessionID: request.sessionID,
            mountPoint: request.mountPoint,
            detachedSource: request.expectedSource
        )
    }

    private static func inspectExactMountPoint(
        _ path: String
    ) -> MacOSSMBVerificationMountObservation {
        var filesystem = statfs()
        guard statfs(path, &filesystem) == 0 else {
            return errno == ENOENT ? .absent : .unavailable
        }
        var mountPointBuffer = filesystem.f_mntonname
        var sourceBuffer = filesystem.f_mntfromname
        var fileSystemTypeBuffer = filesystem.f_fstypename
        guard let observedMountPoint = fixedCString(&mountPointBuffer),
              let source = fixedCString(&sourceBuffer),
              let fileSystemType = fixedCString(&fileSystemTypeBuffer) else {
            return .unavailable
        }
        guard URL(fileURLWithPath: observedMountPoint).standardizedFileURL.path == path else {
            return .absent
        }
        guard !source.isEmpty, !fileSystemType.isEmpty else { return .unavailable }
        return .mounted(fileSystemType: fileSystemType, source: source)
    }

    private static func fixedCString<T>(_ value: inout T) -> String? {
        let capacity = MemoryLayout<T>.size
        return withUnsafePointer(to: &value) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: capacity) { characters in
                let length = strnlen(characters, capacity)
                guard length < capacity else { return nil }
                let bytes = UnsafeRawPointer(characters)
                    .assumingMemoryBound(to: UInt8.self)
                return String(
                    decoding: UnsafeBufferPointer(start: bytes, count: length),
                    as: UTF8.self
                )
            }
        }
    }
}
