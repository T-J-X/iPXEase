import Darwin
import Foundation
import OSLog

/// macOS 27 can retain a fresh SMB mount in the per-user NetAuth session for
/// roughly one minute. Keep the primary Disk Arbitration request above that
/// cold-path boundary while leaving room in the separate 120-second session
/// completion request for the normal, never-forced exact-path fallback.
enum MacOSSMBVerificationCommandBudget {
    static let detach: Duration = .seconds(90)
    static let detachFallback: Duration = .seconds(10)
}

/// Runs a fixed tool either directly or in the login/audit session that owns
/// a user-mounted network volume. A root helper has a different audit session
/// from the GUI user; macOS 27 can otherwise stall Disk Arbitration teardown
/// for that user's SMB mount.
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
/// macOS can reject a direct `unmount(2)` call for an SMB volume with EPERM
/// even in the root helper. Apple recommends routing volume detach through
/// Disk Arbitration via `diskutil unmount`. This adapter keeps that command
/// bounded, never force-unmounts, and confirms that the exact mount has left
/// the filesystem namespace before publication can continue.
struct MacOSSMBVerificationMountDetacher: Sendable {
    typealias MountInspector = @Sendable (String) -> Bool?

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
    private let confirmationAttempts: Int
    private let confirmationDelay: Duration

    init(
        runner: any CommandRunning,
        diskutilURL: URL = URL(fileURLWithPath: "/usr/sbin/diskutil"),
        unmountURL: URL = URL(fileURLWithPath: "/sbin/umount"),
        mountInspector: @escaping MountInspector = Self.isExactMountPoint,
        confirmationAttempts: Int = 50,
        confirmationDelay: Duration = .milliseconds(100)
    ) {
        self.runner = runner
        self.diskutilURL = diskutilURL
        self.unmountURL = unmountURL
        self.mountInspector = mountInspector
        self.confirmationAttempts = max(1, confirmationAttempts)
        self.confirmationDelay = confirmationDelay
    }

    func detach(_ mountPoint: URL, ownerUserID: UInt32? = nil) async throws {
        let exactURL = mountPoint.standardizedFileURL
        guard exactURL.isFileURL,
              exactURL.deletingLastPathComponent() == Self.verificationRoot,
              UUID(uuidString: exactURL.lastPathComponent) != nil else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        let exactPath = exactURL.path

        switch mountInspector(exactPath) {
        case false:
            Self.logger.notice("authenticated SMB verification mount was already detached")
            return
        case nil:
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        case true:
            break
        }

        var commandStatus: Int32?
        var useFallback = false
        do {
            let command = try MacOSUserAuditSessionCommand(
                executable: diskutilURL,
                arguments: ["unmount", exactPath],
                ownerUserID: ownerUserID
            )
            let result = try await runner.run(
                executable: command.executable,
                arguments: command.arguments,
                timeout: MacOSSMBVerificationCommandBudget.detach
            )
            commandStatus = result.status
            useFallback = result.status != 0
        } catch {
            Self.logger.error("diskutil SMB verification detach command did not complete")
            useFallback = true
        }

        if !useFallback,
           let confirmationAttempt = try await confirmDetached(exactPath) {
            Self.logger.notice(
                "authenticated SMB verification mount detached commandStatus=\(commandStatus ?? -1, privacy: .public) confirmationAttempts=\(confirmationAttempt, privacy: .public)"
            )
            return
        }

        // Disk Arbitration can itself wedge behind a macOS NetAuth session. A
        // normal (never forced) umount of this exact, UUID-shaped,
        // helper-owned path is the bounded secondary route.
        var fallbackStatus: Int32?
        do {
            let result = try await runner.run(
                executable: unmountURL,
                arguments: [exactPath],
                timeout: MacOSSMBVerificationCommandBudget.detachFallback
            )
            fallbackStatus = result.status
        } catch {
            Self.logger.error("normal SMB verification unmount fallback did not complete")
        }
        if let confirmationAttempt = try await confirmDetached(exactPath) {
            Self.logger.notice(
                "authenticated SMB verification mount detached by normal fallback diskutilStatus=\(commandStatus ?? -1, privacy: .public) fallbackStatus=\(fallbackStatus ?? -1, privacy: .public) confirmationAttempts=\(confirmationAttempt, privacy: .public)"
            )
            return
        }
        Self.logger.error(
            "authenticated SMB verification detach was not confirmed diskutilStatus=\(commandStatus ?? -1, privacy: .public) fallbackStatus=\(fallbackStatus ?? -1, privacy: .public)"
        )
        throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
    }

    private func confirmDetached(_ exactPath: String) async throws -> Int? {
        for attempt in 1...confirmationAttempts {
            switch mountInspector(exactPath) {
            case false:
                return attempt
            case nil:
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            case true:
                break
            }
            if attempt < confirmationAttempts {
                try await Task.sleep(for: confirmationDelay)
            }
        }
        return nil
    }

    /// `statfs` resolves an ordinary directory to its parent filesystem. The
    /// path is mounted only when it is the exact filesystem mount root.
    private static func isExactMountPoint(_ path: String) -> Bool? {
        var filesystem = statfs()
        guard statfs(path, &filesystem) == 0 else {
            return errno == ENOENT ? false : nil
        }
        var mountPointBuffer = filesystem.f_mntonname
        let capacity = MemoryLayout.size(ofValue: mountPointBuffer)
        let observed = withUnsafePointer(to: &mountPointBuffer) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: capacity) {
                String(cString: $0)
            }
        }
        return URL(fileURLWithPath: observed).standardizedFileURL.path == path
    }
}
