import Foundation
import PXECore
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Private local storage only. Registering a bundle does not publish an HTTP route.
public final class UnattendedSessionManager: @unchecked Sendable {
    private let lock = NSLock()
    private var sessions: [UUID: (files: SessionFiles, deadline: ContinuousClock.Instant)] = [:]

    public init() {}

    public func registerSession(_ bundle: UnattendedInstallBundle, libraryRoot: URL) throws {
        guard Self.isLocalDirectoryURL(libraryRoot), bundle.expirySeconds > 0,
              let ticks = UInt64(exactly: (bundle.expirySeconds * 1_000_000_000).rounded(.up)) else {
            throw POSIXError(.EINVAL)
        }
        let id = bundle.id
        try lock.withLock {
            if let deadline = sessions[id]?.deadline, deadline <= .now { sessions[id] = nil }
            guard sessions[id] == nil else { throw POSIXError(.EEXIST) }
            let session = try SessionFiles(bundle: bundle, root: libraryRoot)
            try session.writePayload()
            let generation = session.generation
            // The configured lifetime starts only after all writes succeeded.
            let deadline = ContinuousClock.now.advanced(by: .nanoseconds(ticks))
            session.expiration = Task { [weak self] in
                do { try await Task.sleep(until: deadline, clock: .continuous) }
                catch { return }
                self?.expire(id: id, generation: generation)
            }
            sessions[id] = (session, deadline)
        }
    }

    private func expire(id: UUID, generation: UUID) {
        lock.withLock {
            if sessions[id]?.files.generation == generation { sessions[id] = nil }
        }
    }

    public func revokeSession(id: UUID, libraryRoot: URL) {
        guard Self.isLocalDirectoryURL(libraryRoot) else { return }
        lock.withLock {
            if let root = sessions[id]?.files.rootPath,
               root.utf8.elementsEqual(libraryRoot.standardizedFileURL.path.utf8) {
                sessions[id] = nil
            }
        }
    }

    public func retrievePayload(id: UUID) -> UnattendedInstallPayload? {
        lock.withLock {
            guard let deadline = sessions[id]?.deadline else { return nil }
            guard deadline > .now else {
                sessions[id] = nil
                return nil
            }
            return sessions[id]?.files.bundle.payload
        }
    }

    private static func isLocalDirectoryURL(_ root: URL) -> Bool {
        // Foundation's path property can leave a NUL encoded as the literal text %00.
        guard root.isFileURL, root.path.hasPrefix("/"),
              !root.path(percentEncoded: false).utf8.contains(0) else { return false }
        let host = root.host(percentEncoded: false) ?? ""
        return host.isEmpty || host.lowercased() == "localhost"
    }

    // Hold the directory and file identities for exactly one registration.
    // Rollback, revocation, expiry and manager teardown share the same cleanup.
    private final class SessionFiles {
        let rootPath: String
        let bundle: UnattendedInstallBundle
        let generation = UUID()
        var expiration: Task<Void, Never>?
        private let parent: FileHandle
        private let directory: FileHandle
        private var files: [String: FileHandle] = [:]

        init(bundle: UnattendedInstallBundle, root: URL) throws {
            rootPath = root.standardizedFileURL.path
            self.bundle = bundle
            let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
            let library: FileHandle
            do {
                library = try Self.handle(open(root.path, flags))
            } catch let error as POSIXError where error.code == .ENOENT {
                try FileManager.default.createDirectory(
                    at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
                )
                library = try Self.handle(open(root.path, flags))
            }
            guard mkdirat(library.fileDescriptor, "Unattended", 0o700) == 0 || errno == EEXIST else {
                throw Self.systemError()
            }
            parent = try Self.handle(openat(library.fileDescriptor, "Unattended", flags))
            var info = stat()
            guard fstat(parent.fileDescriptor, &info) == 0,
                  info.st_uid == geteuid(), info.st_mode & 0o022 == 0 else {
                throw POSIXError(.EACCES)
            }
            let name = bundle.id.uuidString
            guard mkdirat(parent.fileDescriptor, name, 0o700) == 0 else { throw Self.systemError() }
            // Do not remove a name if we could not open the directory to establish its identity.
            directory = try Self.handle(openat(parent.fileDescriptor, name, flags))
        }

        func writePayload() throws {
            let names = switch bundle.payload {
            case .ubuntuNoCloud: ["meta-data", "user-data"]
            case .windowsUnattend: ["unattend.xml"]
            }
            for name in names {
                guard let bytes = UnattendedPayloadSerializer.serialize(payload: bundle.payload, file: name) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                let descriptor = openat(
                    directory.fileDescriptor, name,
                    O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600
                )
                let file = try Self.handle(descriptor)
                files[name] = file
                try file.write(contentsOf: bytes)
            }
        }

        deinit {
            expiration?.cancel()
            for (name, file) in files {
                Self.unlink(file, from: directory, name: name, flags: 0)
            }
            Self.unlink(directory, from: parent, name: bundle.id.uuidString, flags: AT_REMOVEDIR)
        }

        private static func handle(_ descriptor: Int32) throws -> FileHandle {
            guard descriptor >= 0 else { throw systemError() }
            return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        }

        private static func systemError() -> POSIXError {
            POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }

        private static func unlink(_ file: FileHandle, from parent: FileHandle, name: String, flags: Int32) {
            var opened = stat()
            var named = stat()
            guard fstat(file.fileDescriptor, &opened) == 0,
                  fstatat(parent.fileDescriptor, name, &named, AT_SYMLINK_NOFOLLOW) == 0,
                  opened.st_dev == named.st_dev, opened.st_ino == named.st_ino else { return }
            _ = unlinkat(parent.fileDescriptor, name, flags)
        }
    }
}
