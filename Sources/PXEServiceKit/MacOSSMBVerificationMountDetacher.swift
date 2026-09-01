import Darwin
import Foundation
import OSLog
import PXECore

/// `diskutil unmount <path>` opens a network mount through StorageKit and
/// `/sbin/umount <source>` attempts to resolve the SMB source string as a path.
/// Both can block on macOS 27. The signed owner-session worker instead issues
/// one normal `unmount(2)` call against the exact validated mountpoint.
enum MacOSSMBVerificationCommandBudget {
    static let directDetach: Duration = .seconds(15)
    static let directDetachAttempts = 2
}

enum MacOSSMBVerificationMountObservation: Equatable, Sendable {
    case absent
    case mounted(fileSystemType: String, source: String)
    case unavailable
}

/// The active transaction knows the complete expected SMB source. Crash
/// recovery has the durable, random share identity but may run after the
/// interface address changes; in that case it still requires the fixed role
/// account, a canonical IPv4 address, and the exact sealed share name.
struct MacOSSMBVerificationMountSourceExpectation: Equatable, Sendable {
    private enum AddressExpectation: Equatable, Sendable {
        case exact(String)
        case canonicalIPv4
    }

    private let address: AddressExpectation
    private let shareName: String

    static func active(
        principal: String,
        serverAddress: IPv4Address,
        shareName: String
    ) throws -> Self {
        guard principal == MacOSWindowsSMBRoleAccountStore.stablePrincipal,
              isSafeShareName(shareName) else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        return Self(address: .exact(serverAddress.rawValue), shareName: shareName)
    }

    static func recovery(shareName: String) throws -> Self {
        guard isSafeShareName(shareName) else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        return Self(address: .canonicalIPv4, shareName: shareName)
    }

    func accepts(_ source: String) -> Bool {
        let prefix = "//\(MacOSWindowsSMBRoleAccountStore.stablePrincipal)@"
        guard source.hasPrefix(prefix) else { return false }
        let endpoint = source.dropFirst(prefix.count)
        let components = endpoint.split(separator: "/", omittingEmptySubsequences: false)
        guard components.count == 2,
              String(components[1]) == shareName,
              let observedAddress = try? IPv4Address(rawValue: String(components[0])) else {
            return false
        }
        switch address {
        case .exact(let expected):
            return observedAddress.rawValue == expected
        case .canonicalIPv4:
            return observedAddress.rawValue == components[0]
        }
    }

    private static func isSafeShareName(_ value: String) -> Bool {
        let prefix = "PXEStudio-"
        guard value.hasPrefix(prefix),
              value.utf8.count == prefix.utf8.count + 32 else {
            return false
        }
        return value.dropFirst(prefix.count).allSatisfy {
            $0.isHexDigit && !$0.isUppercase
        }
    }
}

/// Runs the signed verification worker either directly or in the login/audit
/// session that owns a user-mounted network volume.
struct MacOSUserAuditSessionCommand: Equatable, Sendable {
    let executable: URL
    let arguments: [String]

    init(
        executable targetExecutable: URL,
        arguments targetArguments: [String],
        ownerUserID: UInt32?
    ) throws {
        guard targetExecutable.isFileURL,
              targetExecutable.path.hasPrefix("/"),
              !targetExecutable.path.contains("\0"),
              targetArguments.allSatisfy({ !$0.contains("\0") }) else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        guard let ownerUserID else {
            executable = targetExecutable
            arguments = targetArguments
            return
        }
        guard ownerUserID > 0 else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        executable = URL(fileURLWithPath: "/bin/launchctl")
        arguments = [
            "asuser", String(ownerUserID),
            "/usr/bin/sudo", "-n", "-H", "-u", "#\(ownerUserID)", "--",
            targetExecutable.path,
        ] + targetArguments
    }
}

/// Detaches only the helper-owned SMB loopback verification mount.
///
/// The worker never force-unmounts. It receives the exact source identity
/// returned by `statfs`, repeats that check in the mount owner's audit session,
/// and calls `unmount(2)` on the fixed UUID mountpoint with flags zero. Every
/// observation is revalidated before success is accepted.
struct MacOSSMBVerificationMountDetacher: Sendable {
    typealias MountInspector = @Sendable (String) -> MacOSSMBVerificationMountObservation

    private static let verificationRoot = URL(
        fileURLWithPath: "/Users/Shared/PXEase/WindowsSMB-Verify",
        isDirectory: true
    ).standardizedFileURL
    private static let logger = Logger(
        subsystem: "dev.pxestudio.smb",
        category: "verification-mount"
    )

    private let runner: any CommandRunning
    private let unmountExecutableURL: URL
    private let mountInspector: MountInspector
    private let confirmationAttempts: Int
    private let confirmationDelay: Duration

    init(
        runner: any CommandRunning,
        unmountExecutableURL: URL,
        mountInspector: @escaping MountInspector = Self.inspectExactMountPoint,
        confirmationAttempts: Int = 50,
        confirmationDelay: Duration = .milliseconds(100)
    ) {
        self.runner = runner
        self.unmountExecutableURL = unmountExecutableURL.standardizedFileURL
        self.mountInspector = mountInspector
        self.confirmationAttempts = max(1, confirmationAttempts)
        self.confirmationDelay = confirmationDelay
    }

    func detach(
        _ mountPoint: URL,
        sourceExpectation: MacOSSMBVerificationMountSourceExpectation,
        ownerUserID: UInt32? = nil
    ) async throws {
        let exactPath = try validatedVerificationPath(mountPoint)
        let source: String
        switch mountInspector(exactPath) {
        case .absent:
            Self.logger.notice("authenticated SMB verification mount was already detached")
            return
        case .unavailable:
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        case .mounted(let fileSystemType, let observedSource):
            guard fileSystemType == "smbfs",
                  sourceExpectation.accepts(observedSource) else {
                Self.logger.error("authenticated SMB verification mount identity did not match")
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            source = observedSource
        }

        guard let sessionID = UUID(uuidString: mountPoint.lastPathComponent) else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        let request = try WindowsSMBVerificationUnmountRequest(
            sessionID: sessionID,
            mountPoint: mountPoint,
            expectedSource: source,
            expectedEffectiveUserID: ownerUserID ?? UInt32(geteuid())
        )
        let encodedRequest = try JSONEncoder().encode(request).base64EncodedString()
        let command = try MacOSUserAuditSessionCommand(
            executable: unmountExecutableURL,
            arguments: ["--windows-smb-verification-unmount", encodedRequest],
            ownerUserID: ownerUserID
        )

        var directStatuses: [Int32?] = []
        for directAttempt in 1...MacOSSMBVerificationCommandBudget.directDetachAttempts {
            var directStatus: Int32?
            do {
                let result = try await runner.run(
                    executable: command.executable,
                    arguments: command.arguments,
                    timeout: MacOSSMBVerificationCommandBudget.directDetach
                )
                directStatus = result.status
                guard result.status == 0 else {
                    throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
                }
                let decoded = try JSONDecoder().decode(
                    WindowsSMBVerificationUnmountResult.self,
                    from: result.standardOutput
                )
                try decoded.validate(for: request)
            } catch {
                Self.logger.error(
                    "direct SMB verification unmount did not complete attempt=\(directAttempt, privacy: .public)"
                )
            }
            directStatuses.append(directStatus)
            if let confirmationAttempt = try await confirmDetached(
                exactPath,
                expectedSource: source,
                sourceExpectation: sourceExpectation
            ) {
                Self.logger.notice(
                    "authenticated SMB verification mount detached by direct attempt=\(directAttempt, privacy: .public) commandStatus=\(directStatus ?? -1, privacy: .public) confirmationAttempts=\(confirmationAttempt, privacy: .public)"
                )
                return
            }
            if directAttempt < MacOSSMBVerificationCommandBudget.directDetachAttempts {
                // A freshly accessed macOS SMB mount can leave the first normal
                // unmount syscall blocked until that worker is reaped. The
                // confirmation loop above proves the same exact mount/source
                // remained throughout the bounded wait before one retry of the
                // identical signed, never-forced syscall.
                Self.logger.notice(
                    "authenticated SMB verification mount remained exact; retrying direct unmount"
                )
            }
        }
        let firstStatus = directStatuses.first ?? nil
        let finalStatus = directStatuses.last ?? nil
        Self.logger.error(
            "authenticated SMB verification detach was not confirmed attempts=\(directStatuses.count, privacy: .public) firstStatus=\(firstStatus ?? -1, privacy: .public) finalStatus=\(finalStatus ?? -1, privacy: .public)"
        )
        throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
    }

    /// Proves that a retained verification directory is no longer a mount.
    ///
    /// A crash can leave the empty, owner-attributed directory after the share
    /// ledger has already been cleared. Without that ledger there is no source
    /// identity with which to authorize an unmount, so recovery must never
    /// issue one. It may only continue when `statfs` proves the exact path is
    /// an ordinary directory on its parent filesystem. The recovery layout
    /// then revalidates ownership and removes the empty directory by descriptor;
    /// a mount raced into the path makes that removal fail closed.
    func requireAlreadyDetached(_ mountPoint: URL) throws {
        let exactPath = try validatedVerificationPath(mountPoint)
        switch mountInspector(exactPath) {
        case .absent:
            Self.logger.notice(
                "retained SMB verification directory is proven detached"
            )
        case .unavailable, .mounted:
            Self.logger.error(
                "retained SMB verification directory could not be proven detached"
            )
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
    }

    private func validatedVerificationPath(_ mountPoint: URL) throws -> String {
        let exactURL = mountPoint.standardizedFileURL
        guard exactURL.isFileURL,
              exactURL.deletingLastPathComponent() == Self.verificationRoot,
              UUID(uuidString: exactURL.lastPathComponent) != nil else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        return exactURL.path
    }

    private func confirmDetached(
        _ exactPath: String,
        expectedSource: String,
        sourceExpectation: MacOSSMBVerificationMountSourceExpectation
    ) async throws -> Int? {
        for attempt in 1...confirmationAttempts {
            switch mountInspector(exactPath) {
            case .absent:
                return attempt
            case .unavailable:
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            case .mounted(let fileSystemType, let source):
                guard fileSystemType == "smbfs",
                      source == expectedSource,
                      sourceExpectation.accepts(source) else {
                    throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
                }
            }
            if attempt < confirmationAttempts {
                try await Task.sleep(for: confirmationDelay)
            }
        }
        return nil
    }

    /// `statfs` resolves an ordinary directory to its parent filesystem. The
    /// path is mounted only when it is the exact filesystem mount root. The
    /// filesystem type and source are retained for command selection and
    /// fail-closed identity checks.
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
