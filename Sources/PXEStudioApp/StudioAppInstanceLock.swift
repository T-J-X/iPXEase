import Darwin
import Foundation

enum StudioAppInstanceLockError: Error, Equatable {
    case defaultPathUnavailable
    case alreadyRunning
    case openFailed(path: String, code: Int32)
    case restrictFailed(path: String, code: Int32)
    case lockFailed(path: String, code: Int32)
}

/// A process-wide cooperative lock for the normal IPXease GUI.
///
/// Qualification authority is still enforced by the helper's XPC identity and
/// the transaction-owned process checks. This lock prevents a second
/// LaunchServices-launched GUI from creating a second app model and connecting
/// to a stale or different helper while the first app is active.
final class StudioAppInstanceLock: @unchecked Sendable {
    private let descriptor: Int32

    convenience init() throws {
        guard let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            throw StudioAppInstanceLockError.defaultPathUnavailable
        }
        // Share the existing lock with older installed versions during upgrades.
        try self.init(
            path: applicationSupport
                .appendingPathComponent("PXE Studio", isDirectory: true)
                .appendingPathComponent("app-instance.lock")
        )
    }

    init(path: URL) throws {
        let parent = path.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: parent,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: NSNumber(value: 0o700)]
        )
        let descriptor = Darwin.open(
            path.path,
            O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW,
            mode_t(0o600)
        )
        guard descriptor >= 0 else {
            throw StudioAppInstanceLockError.openFailed(path: path.path, code: errno)
        }
        guard fchmod(descriptor, mode_t(0o600)) == 0 else {
            let code = errno
            Darwin.close(descriptor)
            throw StudioAppInstanceLockError.restrictFailed(path: path.path, code: code)
        }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            let code = errno
            Darwin.close(descriptor)
            if code == EWOULDBLOCK || code == EAGAIN {
                throw StudioAppInstanceLockError.alreadyRunning
            }
            throw StudioAppInstanceLockError.lockFailed(path: path.path, code: code)
        }
        self.descriptor = descriptor
    }

    deinit {
        _ = flock(descriptor, LOCK_UN)
        Darwin.close(descriptor)
    }
}
