import CryptoKit
import Darwin
import Foundation
import PXECore

public struct LocalTestResourceIdentity: Sendable, Equatable {
    let device: UInt64
    let inode: UInt64
    let user: UInt32
}

/// Only the unique directory created here is eligible for later cleanup.
public final class LocalTestClientResources: @unchecked Sendable {
    /// Home paths can exceed Darwin's UNIX socket budget. This short base
    /// remains a physical private directory owned by the operator, followed
    /// by an exclusive session directory with exact per-file receipts.
    public static var defaultBaseRoot: URL {
        URL(fileURLWithPath: "/private/tmp/IPXease-LocalTest-\(geteuid())", isDirectory: true)
    }

    public let root: URL
    public let qmpSocketURL: URL
    public let serialPipeBaseURL: URL
    public let serialLogURL: URL
    public let variablesURL: URL?
    public let diskURL: URL?
    private let identity: LocalTestResourceIdentity
    private let receiptLock = NSLock()
    private var fileReceipts: [String: LocalTestResourceIdentity] = [:]

    public init(baseRoot: URL, sessionID: UUID, provider: ValidatedLocalTestClientProvider,
                firmware: FirmwareMode, diskMegabytes: Int,
                availableBytes: Int64? = nil) throws {
        guard geteuid() != 0, baseRoot.isFileURL, (0...262_144).contains(diskMegabytes) else {
            throw ServiceError.invalidConfiguration("Test Boot resource ownership or disk size is invalid.")
        }
        // Foundation can rewrite an existing physical /private path to the
        // symlink alias /tmp or /var. Preserve the exact lexical spelling;
        // each actual directory component is verified through its descriptor.
        let base = baseRoot
        let baseFD = try Self.openPhysicalDirectory(base, create: true)
        defer { close(baseFD) }
        var baseStat = stat()
        guard fstat(baseFD, &baseStat) == 0, baseStat.st_uid == geteuid(),
              baseStat.st_mode & 0o077 == 0 else { throw Self.filesystemError() }
        let capacity = try availableBytes ?? base.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage ?? -1
        let required = Int64(10) * 1_024 * 1_024 * 1_024 + Int64(diskMegabytes) * 1_024 * 1_024
        guard capacity >= required else {
            throw ServiceError.invalidConfiguration("Test Boot needs the requested empty-disk capacity plus 10 GiB reserved free space.")
        }
        let name = sessionID.uuidString
        guard mkdirat(baseFD, name, 0o700) == 0 else { throw Self.filesystemError() }
        root = base.appendingPathComponent(name, isDirectory: true)
        var created = stat()
        guard fstatat(baseFD, name, &created, AT_SYMLINK_NOFOLLOW) == 0,
              created.st_uid == geteuid(), created.st_mode & S_IFMT == S_IFDIR else { throw Self.filesystemError() }
        let fd = openat(baseFD, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else {
            var observed = stat()
            if fstatat(baseFD, name, &observed, AT_SYMLINK_NOFOLLOW) == 0,
               observed.st_dev == created.st_dev, observed.st_ino == created.st_ino,
               observed.st_uid == created.st_uid { _ = unlinkat(baseFD, name, AT_REMOVEDIR) }
            throw Self.filesystemError()
        }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o077 == 0 else {
            throw Self.filesystemError()
        }
        identity = LocalTestResourceIdentity(device: UInt64(info.st_dev), inode: info.st_ino, user: info.st_uid)
        qmpSocketURL = root.appendingPathComponent("qmp.sock")
        serialPipeBaseURL = root.appendingPathComponent("serial")
        serialLogURL = root.appendingPathComponent("serial.log")
        variablesURL = firmware == .uefiX64 ? root.appendingPathComponent("vars.fd") : nil
        diskURL = diskMegabytes > 0 ? root.appendingPathComponent("disk.raw") : nil
        do {
            for name in ["serial.in", "serial.out"] {
                guard mkfifoat(fd, name, 0o600) == 0 else { throw Self.filesystemError() }
                try recordExistingResource(name: name)
            }
            if let variablesURL {
                guard let source = provider.uefiVariablesTemplateURL,
                      let digest = provider.uefiVariablesTemplateSHA256 else { throw Self.filesystemError() }
                let sourceFD = open(source.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
                guard sourceFD >= 0 else { throw Self.filesystemError() }
                defer { close(sourceFD) }
                var observed = stat()
                guard fstat(sourceFD, &observed) == 0, observed.st_mode & S_IFMT == S_IFREG,
                      observed.st_size > 0, observed.st_size <= 16 * 1_024 * 1_024 else { throw Self.filesystemError() }
                var bytes = Data(count: Int(observed.st_size))
                let count = bytes.withUnsafeMutableBytes { Darwin.read(sourceFD, $0.baseAddress, $0.count) }
                guard count == bytes.count, SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == digest else {
                    throw ServiceError.invalidConfiguration("The reviewed UEFI variable template changed before its private copy.")
                }
                let target = openat(fd, variablesURL.lastPathComponent, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
                guard target >= 0 else { throw Self.filesystemError() }
                defer { close(target) }
                try recordExistingResource(name: variablesURL.lastPathComponent)
                guard bytes.withUnsafeBytes({ Darwin.write(target, $0.baseAddress, $0.count) }) == bytes.count,
                      fsync(target) == 0 else { throw Self.filesystemError() }
                try recordExistingResource(name: variablesURL.lastPathComponent)
            }
            if let diskURL {
                let target = openat(fd, diskURL.lastPathComponent, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
                guard target >= 0 else { throw Self.filesystemError() }
                defer { close(target) }
                try recordExistingResource(name: diskURL.lastPathComponent)
                guard ftruncate(target, off_t(diskMegabytes) * 1_024 * 1_024) == 0,
                      fsync(target) == 0 else { throw Self.filesystemError() }
                try recordExistingResource(name: diskURL.lastPathComponent)
            }
        } catch {
            // No child exists yet; only this freshly created directory is removed.
            try? removeDisposableResources(retainSerialLog: false)
            throw error
        }
    }

    public func recordExistingResource(name: String, expectedSocketIdentity: LocalTestQMPSocketIdentity? = nil) throws {
        guard ["qmp.sock", "serial.in", "serial.out", "serial.log", "vars.fd", "disk.raw"].contains(name) else {
            throw Self.filesystemError()
        }
        let fd = try Self.openPhysicalDirectory(root)
        defer { Darwin.close(fd) }
        var directory = stat(), file = stat()
        guard fstat(fd, &directory) == 0, UInt64(directory.st_dev) == identity.device,
              directory.st_ino == identity.inode, directory.st_uid == identity.user,
              fstatat(fd, name, &file, AT_SYMLINK_NOFOLLOW) == 0, file.st_uid == identity.user,
              file.st_nlink == 1, file.st_mode & 0o077 == 0,
              [S_IFREG, S_IFSOCK, S_IFIFO].contains(file.st_mode & S_IFMT) else { throw Self.filesystemError() }
        if let expectedSocketIdentity {
            guard name == "qmp.sock", file.st_mode & S_IFMT == S_IFSOCK,
                  UInt64(file.st_dev) == expectedSocketIdentity.device,
                  file.st_ino == expectedSocketIdentity.inode,
                  file.st_uid == expectedSocketIdentity.userIdentifier else { throw Self.filesystemError() }
        }
        let receipt = LocalTestResourceIdentity(device: UInt64(file.st_dev), inode: file.st_ino, user: file.st_uid)
        try receiptLock.withLock {
            if let original = fileReceipts[name], original != receipt { throw Self.filesystemError() }
            fileReceipts[name] = receipt
        }
    }

    public func removeDisposableResources(retainSerialLog: Bool = true) throws {
        let fd = try Self.openPhysicalDirectory(root)
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, UInt64(info.st_dev) == identity.device,
              info.st_ino == identity.inode, info.st_uid == identity.user,
              info.st_mode & 0o077 == 0 else { throw Self.filesystemError() }
        let allowed = Set(["qmp.sock", "serial.in", "serial.out", "vars.fd", "disk.raw", "serial.log"])
        guard let listing = fdopendir(dup(fd)) else { throw Self.filesystemError() }
        var names: [String] = []
        while let entry = readdir(listing) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) }
            }
            if name != "." && name != ".." { names.append(name) }
        }
        closedir(listing)
        guard names.allSatisfy(allowed.contains) else { throw Self.filesystemError() }
        for name in names where !(retainSerialLog && name == "serial.log") {
            var child = stat()
            guard fstatat(fd, name, &child, AT_SYMLINK_NOFOLLOW) == 0,
                  child.st_uid == identity.user, child.st_nlink == 1,
                  receiptLock.withLock({ fileReceipts[name] }) == LocalTestResourceIdentity(
                    device: UInt64(child.st_dev), inode: child.st_ino, user: child.st_uid),
                  [S_IFREG, S_IFSOCK, S_IFIFO].contains(child.st_mode & S_IFMT),
                  unlinkat(fd, name, 0) == 0 else { throw Self.filesystemError() }
        }
        if !retainSerialLog {
            let parent = try Self.openPhysicalDirectory(root.deletingLastPathComponent())
            defer { Darwin.close(parent) }
            var child = stat()
            guard fstatat(parent, root.lastPathComponent, &child, AT_SYMLINK_NOFOLLOW) == 0,
                  UInt64(child.st_dev) == identity.device, child.st_ino == identity.inode,
                  unlinkat(parent, root.lastPathComponent, AT_REMOVEDIR) == 0 else { throw Self.filesystemError() }
        }
    }

    /// Opens or creates only lexical, physical components. A symlink is never
    /// followed while locating, creating, recording or cleaning owned resources.
    private static func openPhysicalDirectory(_ url: URL, create: Bool = false) throws -> Int32 {
        guard url.isFileURL, LocalTestClientPathValidation.absolute(url.path) else {
            throw filesystemError()
        }
        var descriptor = Darwin.open("/", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw filesystemError() }
        do {
            for component in url.path.split(separator: "/").map(String.init) {
                var next = openat(descriptor, component, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                if next < 0, create, errno == ENOENT {
                    guard mkdirat(descriptor, component, 0o700) == 0 || errno == EEXIST else {
                        throw filesystemError()
                    }
                    next = openat(descriptor, component, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                }
                guard next >= 0 else { throw filesystemError() }
                Darwin.close(descriptor)
                descriptor = next
            }
            return descriptor
        } catch {
            Darwin.close(descriptor)
            throw error
        }
    }

    private static func filesystemError() -> ServiceError {
        .invalidConfiguration("Test Boot's private resource identity could not be verified. Resources were retained for review.")
    }
}

/// Drains the guest FIFO while persisting at most 8 MiB. Closing is joined with
/// the dispatch source before descriptors can be reused or resources deleted.
public actor LocalTestClientSerialCapture {
    private var source: DispatchSourceRead?
    private var descriptors: [Int32] = []
    private let sink = LocalTestSerialSink()
    public init() {}
    public func start(resources: LocalTestClientResources) throws {
        guard source == nil else { throw ServiceError.busy(retryAfterMilliseconds: 250) }
        let input = open(resources.serialPipeBaseURL.path + ".in", O_RDWR | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        let output = open(resources.serialPipeBaseURL.path + ".out", O_RDWR | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        let log = open(resources.serialLogURL.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard input >= 0, output >= 0, log >= 0 else {
            for fd in [input, output, log] where fd >= 0 { Darwin.close(fd) }
            throw ServiceError.invalidConfiguration("The bounded guest serial capture could not start.")
        }
        do { try resources.recordExistingResource(name: "serial.log") }
        catch { for fd in [input, output, log] { Darwin.close(fd) }; throw error }
        sink.reset()
        descriptors = [input, output, log]
        let source = DispatchSource.makeReadSource(fileDescriptor: output, queue: DispatchQueue(label: "dev.pxestudio.test-serial"))
        let sink = self.sink
        source.setEventHandler {
            var bytes = [UInt8](repeating: 0, count: 16 * 1_024)
            for _ in 0..<16 {
                let count = Darwin.read(output, &bytes, bytes.count)
                if count <= 0 { break }
                sink.append(Data(bytes.prefix(count)), logFD: log)
            }
        }
        self.source = source; source.resume()
    }
    public func tail() -> String { sink.tail() }
    public func close() async {
        if let source {
            await withCheckedContinuation { continuation in
                source.setCancelHandler { continuation.resume() }
                source.cancel()
            }
            self.source = nil
        }
        for fd in descriptors { Darwin.close(fd) }
        descriptors.removeAll()
    }
}

private final class LocalTestSerialSink: @unchecked Sendable {
    private let lock = NSLock()
    private var persistedBytes = 0
    private var recent = Data()
    func reset() { lock.withLock { persistedBytes = 0; recent.removeAll(keepingCapacity: true) } }
    func append(_ data: Data, logFD: Int32) {
        lock.withLock {
            let writeCount = min(data.count, max(0, 8 * 1_024 * 1_024 - persistedBytes))
            if writeCount > 0 {
                let count = data.withUnsafeBytes { Darwin.write(logFD, $0.baseAddress, writeCount) }
                if count > 0 { persistedBytes += count }
            }
            recent.append(data)
            if recent.count > 32_768 { recent = Data(recent.suffix(32_768)) }
        }
    }
    func tail() -> String { lock.withLock { String(decoding: recent, as: UTF8.self) } }
}
