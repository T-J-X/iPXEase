import Darwin
import Foundation
import OSLog
import PXECore

/// Preserve the detach sequence qualified by Build 95: first ask Disk
/// Arbitration to detach the exact path in the mount owner's audit session,
/// then use one normal, never-forced exact-path `umount` as the fallback.
enum MacOSSMBVerificationCommandBudget {
    static let ownerSessionDiskArbitration: Duration = .seconds(20)
    static let exactPathFallback: Duration = .seconds(10)
    static let credentialRotationSettlement: Duration = .seconds(2)
    static let staleReadOnlyNetworkForce: Duration = .seconds(10)
}

enum MacOSSMBVerificationMountObservation: Equatable, Sendable {
    case absent
    case mounted(fileSystemType: String, source: String)
    case unavailable
}

enum MacOSSMBVerificationMountSafetyObservation: Equatable, Sendable {
    case absent
    case mounted(fileSystemType: String, source: String, readOnly: Bool)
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

/// Runs a fixed tool either directly or in the login/audit session that owns
/// a user-mounted network volume. A root helper has a different audit session
/// from the GUI user; Build 95 proved that macOS Disk Arbitration must inherit
/// the mount owner's session to detach this SMB verification volume reliably.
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

/// Enters the mount owner's login/audit context without changing the
/// privileged helper's effective user. Unlike the normal Build 95 Disk
/// Arbitration route above, a forced kernel unmount requires root. macOS
/// `launchctl asuser` changes the bootstrap context but executes the command
/// as-is, so the root helper remains root while matching the user session that
/// owns the stale network mount.
struct MacOSRootUserAuditSessionCommand: Equatable, Sendable {
    let executable: URL
    let arguments: [String]

    init(
        executable targetExecutable: URL,
        arguments targetArguments: [String],
        ownerUserID: UInt32
    ) throws {
        guard targetExecutable.isFileURL,
              targetExecutable.path.hasPrefix("/"),
              !targetExecutable.path.contains("\0"),
              targetArguments.allSatisfy({ !$0.contains("\0") }),
              ownerUserID > 0 else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        executable = URL(fileURLWithPath: "/bin/launchctl")
        arguments = [
            "asuser", String(ownerUserID),
            targetExecutable.path,
        ] + targetArguments
    }
}

/// Detaches only the helper-owned SMB loopback verification mount.
///
/// The Build 95 command order is retained exactly. The current implementation
/// adds fail-closed checks around it: `statfs` must identify the fixed UUID
/// mountpoint as the expected `smbfs` source before either command, and every
/// later observation must remain the same source until detach is confirmed.
struct MacOSSMBVerificationMountDetacher: Sendable {
    typealias MountInspector = @Sendable (String) -> MacOSSMBVerificationMountObservation
    typealias MountSafetyInspector = @Sendable (String) ->
        MacOSSMBVerificationMountSafetyObservation

    private static let verificationRoot = URL(
        fileURLWithPath: "/Users/Shared/PXEase/WindowsSMB-Verify",
        isDirectory: true
    ).standardizedFileURL
    private static let logger = Logger(
        subsystem: "dev.pxestudio.smb",
        category: "verification-mount"
    )

    private let runner: any CommandRunning
    private let diskutilURL: URL
    private let unmountURL: URL
    private let mountInspector: MountInspector
    private let mountSafetyInspector: MountSafetyInspector
    private let confirmationAttempts: Int
    private let confirmationDelay: Duration

    init(
        runner: any CommandRunning,
        diskutilURL: URL = URL(fileURLWithPath: "/usr/sbin/diskutil"),
        unmountURL: URL = URL(fileURLWithPath: "/sbin/umount"),
        mountInspector: @escaping MountInspector = Self.inspectExactMountPoint,
        mountSafetyInspector: @escaping MountSafetyInspector = Self
            .inspectExactMountSafety,
        confirmationAttempts: Int = 50,
        confirmationDelay: Duration = .milliseconds(100)
    ) {
        self.runner = runner
        self.diskutilURL = diskutilURL.standardizedFileURL
        self.unmountURL = unmountURL.standardizedFileURL
        self.mountInspector = mountInspector
        self.mountSafetyInspector = mountSafetyInspector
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

        let diskutilCommand = try MacOSUserAuditSessionCommand(
            executable: diskutilURL,
            arguments: ["unmount", exactPath],
            ownerUserID: ownerUserID
        )
        var diskutilStatus: Int32?
        var diskutilCompletedSuccessfully = false
        do {
            let result = try await runner.run(
                executable: diskutilCommand.executable,
                arguments: diskutilCommand.arguments,
                timeout: MacOSSMBVerificationCommandBudget.ownerSessionDiskArbitration
            )
            diskutilStatus = result.status
            diskutilCompletedSuccessfully = result.status == 0
        } catch {
            Self.logger.error("owner-session diskutil SMB verification detach did not complete")
        }

        if diskutilCompletedSuccessfully {
            if let confirmationAttempt = try await confirmDetached(
                exactPath,
                expectedSource: source,
                sourceExpectation: sourceExpectation
            ) {
                Self.logger.notice(
                    "authenticated SMB verification mount detached by Build 95 owner-session diskutil commandStatus=\(diskutilStatus ?? -1, privacy: .public) confirmationAttempts=\(confirmationAttempt, privacy: .public)"
                )
                return
            }
        } else if try isDetachedOrValidateExactMount(
            exactPath,
            expectedSource: source,
            sourceExpectation: sourceExpectation
        ) {
            Self.logger.notice(
                "authenticated SMB verification mount detached despite diskutil command status=\(diskutilStatus ?? -1, privacy: .public)"
            )
            return
        }

        // Build 95's secondary route is deliberately plain `/sbin/umount` of
        // this exact, UUID-shaped path. It is never forced and runs only after
        // the source identity has remained unchanged through the primary route.
        var fallbackStatus: Int32?
        do {
            let result = try await runner.run(
                executable: unmountURL,
                arguments: [exactPath],
                timeout: MacOSSMBVerificationCommandBudget.exactPathFallback
            )
            fallbackStatus = result.status
        } catch {
            Self.logger.error("normal exact-path SMB verification unmount fallback did not complete")
        }
        if let confirmationAttempt = try await confirmDetached(
            exactPath,
            expectedSource: source,
            sourceExpectation: sourceExpectation
        ) {
            Self.logger.notice(
                "authenticated SMB verification mount detached by Build 95 normal fallback diskutilStatus=\(diskutilStatus ?? -1, privacy: .public) fallbackStatus=\(fallbackStatus ?? -1, privacy: .public) confirmationAttempts=\(confirmationAttempt, privacy: .public)"
            )
            return
        }

        Self.logger.error(
            "authenticated SMB verification detach was not confirmed diskutilStatus=\(diskutilStatus ?? -1, privacy: .public) fallbackStatus=\(fallbackStatus ?? -1, privacy: .public)"
        )
        throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
    }

    /// Revalidates the fixed mount before the provider changes any credential
    /// state to release a stalled local SMB session. Returning `false` means a
    /// late normal detach already won the race; a different source, filesystem,
    /// or unavailable observation remains fail-closed.
    func requireValidatedMountForCredentialRotation(
        _ mountPoint: URL,
        sourceExpectation: MacOSSMBVerificationMountSourceExpectation
    ) throws -> Bool {
        let exactPath = try validatedVerificationPath(mountPoint)
        switch mountSafetyInspector(exactPath) {
        case .absent:
            return false
        case .unavailable:
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        case .mounted(let fileSystemType, let source, let readOnly):
            guard fileSystemType == "smbfs",
                  sourceExpectation.accepts(source),
                  readOnly else {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            return true
        }
    }

    /// Force-detaches only the exact, read-only verification mount after its
    /// still-unpublished credential has been rotated. This is the documented
    /// stale-network-filesystem escape hatch for macOS metadata services that
    /// retain a directory handle after the SMB session itself is invalidated.
    /// Like Build 95's primary command, it inherits the mount owner's login
    /// audit session. Unlike that normal Disk Arbitration route, it preserves
    /// the helper's root EUID because a forced kernel unmount is privileged.
    /// It cannot target a different source, a writable mount, or a path
    /// outside the UUID root.
    func forceDetachInvalidatedReadOnlyMount(
        _ mountPoint: URL,
        sourceExpectation: MacOSSMBVerificationMountSourceExpectation,
        ownerUserID: UInt32
    ) async throws {
        let exactPath = try validatedVerificationPath(mountPoint)
        let source: String
        switch mountSafetyInspector(exactPath) {
        case .absent:
            Self.logger.notice(
                "invalidated authenticated SMB verification mount was already detached"
            )
            return
        case .unavailable:
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        case .mounted(let fileSystemType, let observedSource, let readOnly):
            guard fileSystemType == "smbfs",
                  sourceExpectation.accepts(observedSource),
                  readOnly else {
                Self.logger.error(
                    "invalidated SMB force-detach target was not the exact read-only verification mount"
                )
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            source = observedSource
        }

        let forceCommand = try MacOSRootUserAuditSessionCommand(
            executable: unmountURL,
            arguments: ["-f", exactPath],
            ownerUserID: ownerUserID
        )
        var forceStatus: Int32?
        do {
            let result = try await runner.run(
                executable: forceCommand.executable,
                arguments: forceCommand.arguments,
                timeout: MacOSSMBVerificationCommandBudget.staleReadOnlyNetworkForce
            )
            forceStatus = result.status
        } catch {
            Self.logger.error(
                "exact stale read-only SMB verification force-detach did not complete"
            )
        }
        if let confirmationAttempt = try await confirmDetached(
            exactPath,
            expectedSource: source,
            sourceExpectation: sourceExpectation
        ) {
            Self.logger.notice(
                "authenticated SMB verification mount force-detached after unpublished credential rotation commandStatus=\(forceStatus ?? -1, privacy: .public) confirmationAttempts=\(confirmationAttempt, privacy: .public)"
            )
            return
        }

        Self.logger.error(
            "exact stale read-only SMB verification force-detach was not confirmed commandStatus=\(forceStatus ?? -1, privacy: .public)"
        )
        throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
    }

    private func isDetachedOrValidateExactMount(
        _ exactPath: String,
        expectedSource: String,
        sourceExpectation: MacOSSMBVerificationMountSourceExpectation
    ) throws -> Bool {
        switch mountInspector(exactPath) {
        case .absent:
            return true
        case .unavailable:
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        case .mounted(let fileSystemType, let source):
            guard fileSystemType == "smbfs",
                  source == expectedSource,
                  sourceExpectation.accepts(source) else {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            return false
        }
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
            if try isDetachedOrValidateExactMount(
                exactPath,
                expectedSource: expectedSource,
                sourceExpectation: sourceExpectation
            ) {
                return attempt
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
        switch inspectExactMountSafety(path) {
        case .absent:
            return .absent
        case .unavailable:
            return .unavailable
        case .mounted(let fileSystemType, let source, _):
            return .mounted(fileSystemType: fileSystemType, source: source)
        }
    }

    /// Captures the exact mount root, filesystem, source, and read-only bit in
    /// one `statfs` result so a source/flag race cannot authorize a force-
    /// detach. The caller still confirms that the mount disappears afterward.
    private static func inspectExactMountSafety(
        _ path: String
    ) -> MacOSSMBVerificationMountSafetyObservation {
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
        return .mounted(
            fileSystemType: fileSystemType,
            source: source,
            readOnly: filesystem.f_flags & UInt32(MNT_RDONLY) != 0
        )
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

/// Keeps the Build 95 command order as the primary path. Only when both normal
/// detach commands time out, and fresh statfs checks still prove the exact
/// read-only authenticated mount, may the provider rotate its unpublished
/// local credential and force-detach that now-invalidated network mount.
enum MacOSSMBVerificationCredentialRotationFallback {
    static func detach(
        using detacher: MacOSSMBVerificationMountDetacher,
        mountPoint: URL,
        sourceExpectation: MacOSSMBVerificationMountSourceExpectation,
        ownerUserID: UInt32,
        settlementDelay: Duration = MacOSSMBVerificationCommandBudget
            .credentialRotationSettlement,
        rotateUnpublishedCredential: @escaping @Sendable () async throws -> Void
    ) async throws {
        do {
            try await detacher.detach(
                mountPoint,
                sourceExpectation: sourceExpectation,
                ownerUserID: ownerUserID
            )
            return
        } catch let failure as WindowsSMBSessionAdmissionFailure
            where failure == .cleanupIncomplete {
            guard try detacher.requireValidatedMountForCredentialRotation(
                mountPoint,
                sourceExpectation: sourceExpectation
            ) else {
                return
            }
        }

        try await rotateUnpublishedCredential()
        if settlementDelay > .zero {
            try await Task.sleep(for: settlementDelay)
        }
        try await detacher.forceDetachInvalidatedReadOnlyMount(
            mountPoint,
            sourceExpectation: sourceExpectation,
            ownerUserID: ownerUserID
        )
    }
}
