import Darwin
import Foundation
import OSLog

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
        fileURLWithPath: "/private/var/run/PXEase/WindowsSMB-Verify",
        isDirectory: true
    ).standardizedFileURL
    private static let logger = Logger(
        subsystem: "dev.pxestudio.smb",
        category: "verification-mount"
    )

    private let runner: any CommandRunning
    private let diskutilURL: URL
    private let mountInspector: MountInspector
    private let confirmationAttempts: Int
    private let confirmationDelay: Duration

    init(
        runner: any CommandRunning,
        diskutilURL: URL = URL(fileURLWithPath: "/usr/sbin/diskutil"),
        mountInspector: @escaping MountInspector = Self.isExactMountPoint,
        confirmationAttempts: Int = 300,
        confirmationDelay: Duration = .milliseconds(100)
    ) {
        self.runner = runner
        self.diskutilURL = diskutilURL
        self.mountInspector = mountInspector
        self.confirmationAttempts = max(1, confirmationAttempts)
        self.confirmationDelay = confirmationDelay
    }

    func detach(_ mountPoint: URL) async throws {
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
        do {
            let result = try await runner.run(
                executable: diskutilURL,
                arguments: ["unmount", exactPath],
                timeout: .seconds(30)
            )
            commandStatus = result.status
        } catch {
            Self.logger.error("diskutil SMB verification detach command did not complete")
        }

        for attempt in 1...confirmationAttempts {
            if mountInspector(exactPath) == false {
                Self.logger.notice(
                    "authenticated SMB verification mount detached commandStatus=\(commandStatus ?? -1, privacy: .public) confirmationAttempts=\(attempt, privacy: .public)"
                )
                return
            }
            if attempt < confirmationAttempts {
                try await Task.sleep(for: confirmationDelay)
            }
        }

        Self.logger.error(
            "authenticated SMB verification detach was not confirmed commandStatus=\(commandStatus ?? -1, privacy: .public)"
        )
        throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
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
