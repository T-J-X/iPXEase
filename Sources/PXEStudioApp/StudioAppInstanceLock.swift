#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif
import Foundation

enum StudioAppInstanceLockError: Error, Equatable {
    case defaultPathUnavailable
    case alreadyRunning
    case openFailed(path: String, code: Int32)
    case restrictFailed(path: String, code: Int32)
    case lockFailed(path: String, code: Int32)

    // Keep the failing operation and code without the user path or FileManager details.
    static func logSummary(for error: any Error) -> String {
        guard let failure = error as? Self else {
            let underlying = error as NSError
            let domain = switch underlying.domain {
            case NSCocoaErrorDomain: "Cocoa"
            case NSPOSIXErrorDomain: "POSIX"
            default: "system"
            }
            return "\(domain) error \(underlying.code)"
        }
        return switch failure {
        case .defaultPathUnavailable: "Application Support unavailable"
        case .alreadyRunning: "already running"
        case .openFailed(_, let code): "open failed (errno \(code))"
        case .restrictFailed(_, let code): "permissions failed (errno \(code))"
        case .lockFailed(_, let code): "lock failed (errno \(code))"
        }
    }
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
        let name = path.lastPathComponent
        guard path.isFileURL, !path.path.utf8.contains(0), !name.isEmpty,
              name != ".", name != "..", !name.contains("/") else {
            throw StudioAppInstanceLockError.openFailed(path: path.path, code: EINVAL)
        }
        try FileManager.default.createDirectory(
            at: parent,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: NSNumber(value: 0o700)]
        )

        // Pin the existing Application Support directory. A writable shared
        // directory can swap the name out from under a running instance.
        let directory = open(parent.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directory >= 0 else {
            throw StudioAppInstanceLockError.openFailed(path: path.path, code: errno)
        }
        defer { _ = close(directory) }
        var folder = stat()
        guard fstat(directory, &folder) == 0 else {
            throw StudioAppInstanceLockError.openFailed(path: path.path, code: errno)
        }
        guard folder.st_uid == geteuid(), folder.st_mode & 0o022 == 0 else {
            throw StudioAppInstanceLockError.restrictFailed(path: path.path, code: EPERM)
        }

        // Never change the mode of another file through a hard link. Check
        // before opening special files and again on the actual descriptor.
        let unsafeItem = StudioAppInstanceLockError.restrictFailed(path: path.path, code: EPERM)
        var existing = stat()
        if fstatat(directory, name, &existing, AT_SYMLINK_NOFOLLOW) == 0 {
            guard Self.isPrivateFile(existing) else { throw unsafeItem }
        } else if errno != ENOENT {
            throw StudioAppInstanceLockError.openFailed(path: path.path, code: errno)
        }
        let descriptor = openat(
            directory, name,
            O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK,
            mode_t(0o600)
        )
        guard descriptor >= 0 else {
            throw StudioAppInstanceLockError.openFailed(path: path.path, code: errno)
        }
        do {
            var item = stat()
            guard fstat(descriptor, &item) == 0 else {
                throw StudioAppInstanceLockError.openFailed(path: path.path, code: errno)
            }
            guard Self.isPrivateFile(item) else { throw unsafeItem }
            guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
                let code = errno
                if code == EWOULDBLOCK || code == EAGAIN {
                    throw StudioAppInstanceLockError.alreadyRunning
                }
                throw StudioAppInstanceLockError.lockFailed(path: path.path, code: code)
            }
            var current = stat()
            guard fstatat(directory, name, &current, AT_SYMLINK_NOFOLLOW) == 0,
                  Self.isPrivateFile(current), item.st_dev == current.st_dev,
                  item.st_ino == current.st_ino else { throw unsafeItem }
            guard fchmod(descriptor, mode_t(0o600)) == 0 else {
                throw StudioAppInstanceLockError.restrictFailed(path: path.path, code: errno)
            }
        } catch {
            _ = close(descriptor)
            throw error
        }
        self.descriptor = descriptor
    }

    private static func isPrivateFile(_ item: stat) -> Bool {
        item.st_mode & S_IFMT == S_IFREG && item.st_nlink == 1 && item.st_uid == geteuid()
    }

    deinit {
        _ = flock(descriptor, LOCK_UN)
        _ = close(descriptor)
    }
}
