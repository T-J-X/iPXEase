import Darwin
import Foundation

private struct DiskImageAttachmentAssociation: Sendable {
    let canonicalImagePath: String
    let wholeDevice: String
    let devices: Set<String>
}

private enum DiskImageDeviceIdentity {
    static func normalized(_ rawValue: String) -> String? {
        let value = rawValue.hasPrefix("/dev/") ? String(rawValue.dropFirst(5)) : rawValue
        guard value.utf8.count <= 64,
              value.range(of: #"^disk[0-9]+(?:s[0-9]+)?$"#, options: .regularExpression) != nil else {
            return nil
        }
        return "/dev/\(value)"
    }

    static func isWhole(_ device: String) -> Bool {
        guard let normalized = normalized(device) else { return false }
        return !normalized.dropFirst("/dev/disk".count).contains("s")
    }

    static func belongsToWhole(_ device: String, wholeDevice: String) -> Bool {
        guard normalized(device) == device,
              normalized(wholeDevice) == wholeDevice,
              isWhole(wholeDevice) else { return false }
        let suffix = device.dropFirst(wholeDevice.count)
        guard suffix.first == "s", suffix.count > 1 else { return false }
        return suffix.dropFirst().allSatisfy(\.isNumber)
    }
}

private struct MountedFilesystemSnapshot {
    let source: String
    let mountPoint: String
    let filesystem: String
    let flags: UInt32

    init?(path: String) {
        var information = statfs()
        guard statfs(path, &information) == 0 else { return nil }
        var sourceBuffer = information.f_mntfromname
        var mountPointBuffer = information.f_mntonname
        var filesystemBuffer = information.f_fstypename
        let sourceCapacity = MemoryLayout.size(ofValue: sourceBuffer)
        let mountPointCapacity = MemoryLayout.size(ofValue: mountPointBuffer)
        let filesystemCapacity = MemoryLayout.size(ofValue: filesystemBuffer)
        source = withUnsafePointer(to: &sourceBuffer) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: sourceCapacity) { String(cString: $0) }
        }
        mountPoint = withUnsafePointer(to: &mountPointBuffer) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: mountPointCapacity) { String(cString: $0) }
        }
        filesystem = withUnsafePointer(to: &filesystemBuffer) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: filesystemCapacity) { String(cString: $0) }
        }
        flags = information.f_flags
    }

    func isMounted(at expectedMountPoint: URL, fromWholeDevice wholeDevice: String) -> Bool {
        let expectedPath = expectedMountPoint.standardizedFileURL.resolvingSymlinksInPath().path
        let actualPath = URL(fileURLWithPath: mountPoint)
            .standardizedFileURL
            .resolvingSymlinksInPath()
            .path
        return actualPath == expectedPath
            && (source == wholeDevice || DiskImageDeviceIdentity.belongsToWhole(source, wholeDevice: wholeDevice))
    }
}

private func parseHDIUtilAssociations(
    _ data: Data,
    matching imagePath: String? = nil
) throws -> [DiskImageAttachmentAssociation] {
    let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
    guard let dictionary = plist as? [String: Any],
          let images = dictionary["images"] as? [[String: Any]],
          images.count <= 256 else {
        throw ServiceError.importFailed("hdiutil returned malformed attachment state.")
    }

    var associations: [DiskImageAttachmentAssociation] = []
    associations.reserveCapacity(images.count)
    for image in images {
        guard let rawPath = image["image-path"] as? String,
              rawPath.hasPrefix("/"),
              rawPath.utf8.count <= Int(PATH_MAX),
              let entities = image["system-entities"] as? [[String: Any]],
              (1...64).contains(entities.count) else {
            throw ServiceError.importFailed("hdiutil returned a malformed image attachment.")
        }
        let canonicalImagePath = URL(fileURLWithPath: rawPath)
            .standardizedFileURL
            .resolvingSymlinksInPath()
            .path
        if let imagePath, canonicalImagePath != imagePath {
            continue
        }
        var devices = Set<String>()
        for entity in entities {
            guard let rawDevice = entity["dev-entry"] as? String,
                  let device = DiskImageDeviceIdentity.normalized(rawDevice),
                  devices.insert(device).inserted else {
                throw ServiceError.importFailed("hdiutil returned a malformed attachment device identity.")
            }
        }
        let wholeDevices = devices.filter(DiskImageDeviceIdentity.isWhole)
        guard wholeDevices.count == 1,
              let wholeDevice = wholeDevices.first,
              devices.allSatisfy({
                  $0 == wholeDevice || DiskImageDeviceIdentity.belongsToWhole($0, wholeDevice: wholeDevice)
              }) else {
            throw ServiceError.importFailed("hdiutil returned an ambiguous disk-image attachment.")
        }
        associations.append(DiskImageAttachmentAssociation(
            canonicalImagePath: canonicalImagePath,
            wholeDevice: wholeDevice,
            devices: devices
        ))
    }
    return associations
}

private func runCancellationResistantCommand(
    runner: any CommandRunning,
    executable: URL,
    arguments: [String],
    timeout: Duration
) async throws -> CommandResult {
    try await Task.detached(priority: .utility) {
        try await runner.run(executable: executable, arguments: arguments, timeout: timeout)
    }.value
}

public struct MountedDiskImage: Sendable, Equatable {
    public let deviceIdentifier: String
    public let mountPoint: URL
    public let sourceImageURL: URL?

    public init(deviceIdentifier: String, mountPoint: URL, sourceImageURL: URL? = nil) {
        self.deviceIdentifier = deviceIdentifier
        self.mountPoint = mountPoint
        self.sourceImageURL = sourceImageURL
    }
}

public protocol DiskImageMounting: Sendable {
    func mountReadOnly(imageURL: URL) async throws -> MountedDiskImage
    func unmount(_ image: MountedDiskImage) async throws
}

public struct DiskImageMountRecord: Codable, Sendable, Equatable {
    public let imagePath: String
    public var deviceIdentifier: String?
    public var mountPoint: String?
    public let createdAt: Date
}

/// Durable crash-recovery state for read-only ISO inspection. A provisional
/// image-path record is written before `diskutil image attach`; startup then
/// consults hdiutil's exact image association before ejecting any device.
public struct DiskImageMountLedger: Sendable {
    public let ledgerURL: URL
    public let allowedImagesRoot: URL
    private let ownerUserID: uid_t
    private let mountedFileSystemInspector: @Sendable (URL, String) -> Bool
    private static let maximumLedgerByteCount = 64 * 1_024
    /// When true, read-only inspection mounts of user-owned source ISOs
    /// outside the managed library (folder-source observations) are also
    /// ledgerable. Such records still require a local `.iso` path and are
    /// written only by callers that resolved a registered source
    /// observation; the managed-root rule stays strict.
    private let allowExternalSourceISOs: Bool

    public init(ledgerURL: URL, allowedImagesRoot: URL, allowExternalSourceISOs: Bool = false) throws {
        try self.init(
            ledgerURL: ledgerURL,
            allowedImagesRoot: allowedImagesRoot,
            ownerUserID: geteuid(),
            mountedFileSystemInspector: Self.isExpectedMountedFileSystem,
            allowExternalSourceISOs: allowExternalSourceISOs
        )
    }

    init(
        ledgerURL: URL,
        allowedImagesRoot: URL,
        ownerUserID: uid_t,
        mountedFileSystemInspector: @escaping @Sendable (URL, String) -> Bool = Self.isExpectedMountedFileSystem,
        allowExternalSourceISOs: Bool = false
    ) throws {
        guard ledgerURL.isFileURL, allowedImagesRoot.isFileURL else {
            throw ServiceError.invalidConfiguration("The disk-image ledger requires local paths.")
        }
        self.ledgerURL = ledgerURL.standardizedFileURL
        self.allowedImagesRoot = allowedImagesRoot.standardizedFileURL.resolvingSymlinksInPath()
        self.ownerUserID = ownerUserID
        self.mountedFileSystemInspector = mountedFileSystemInspector
        self.allowExternalSourceISOs = allowExternalSourceISOs
        try validateExistingLedgerIfPresent()
    }

    public func recordProvisional(imageURL: URL) throws {
        let image = try validatedImageURL(imageURL.path)
        try persist(DiskImageMountRecord(
            imagePath: image.path,
            deviceIdentifier: nil,
            mountPoint: nil,
            createdAt: Date()
        ))
    }

    public func recordAttached(imageURL: URL, mounted: MountedDiskImage) throws {
        let image = try validatedImageURL(imageURL.path)
        guard Self.isWholeDevice(mounted.deviceIdentifier), mounted.mountPoint.isFileURL else {
            throw ServiceError.invalidConfiguration("The mounted disk-image identity is invalid.")
        }
        if let mountedSource = mounted.sourceImageURL {
            let canonicalMountedSource = mountedSource.standardizedFileURL.resolvingSymlinksInPath()
            guard mountedSource.isFileURL, canonicalMountedSource.path == image.path else {
                throw ServiceError.invalidConfiguration(
                    "The mounted disk-image source does not match the ledgered managed ISO."
                )
            }
        }
        try persist(DiskImageMountRecord(
            imagePath: image.path,
            deviceIdentifier: mounted.deviceIdentifier,
            mountPoint: mounted.mountPoint.standardizedFileURL.path,
            createdAt: Date()
        ))
    }

    public func clear() throws {
        guard let directoryDescriptor = try openLedgerDirectory(createIfMissing: false) else { return }
        defer { close(directoryDescriptor) }
        guard let ledgerDescriptor = try openValidatedLedger(in: directoryDescriptor) else { return }
        guard close(ledgerDescriptor) == 0 else {
            throw posixFailure("close", code: errno)
        }
        guard unlinkat(directoryDescriptor, ledgerURL.lastPathComponent, 0) == 0 else {
            throw posixFailure("remove", code: errno)
        }
        try synchronizeDirectory(directoryDescriptor)
    }

    public func cleanOrphan(
        runner: any CommandRunning = FoundationCommandRunner(),
        executableURL: URL = URL(fileURLWithPath: "/usr/bin/hdiutil"),
        ejectURL: URL = URL(fileURLWithPath: "/usr/sbin/diskutil"),
        unmountURL: URL = URL(fileURLWithPath: "/sbin/umount"),
        awaitProvisionalAttachment: Bool = true
    ) async throws {
        guard let record = try loadRecord() else { return }
        let imageURL = try validatedImageURL(record.imagePath)
        var attachments = try await attachedAssociations(
            for: imageURL,
            runner: runner,
            executableURL: executableURL
        )
        if attachments.isEmpty, record.deviceIdentifier == nil, awaitProvisionalAttachment {
            // A daemon can be killed while diskutil is still attaching. Keep the
            // provisional record alive through the attach timeout and poll for
            // the exact image association instead of clearing it too early.
            let deadline = min(record.createdAt.addingTimeInterval(65), Date().addingTimeInterval(65))
            while attachments.isEmpty, Date() < deadline {
                await Task.detached(priority: .utility) {
                    try? await Task.sleep(for: .milliseconds(500))
                }.value
                attachments = try await attachedAssociations(
                    for: imageURL,
                    runner: runner,
                    executableURL: executableURL
                )
            }
        }
        guard !attachments.isEmpty else {
            try clear()
            return
        }
        let target: String
        if let recorded = record.deviceIdentifier {
            guard let normalized = Self.normalizedDeviceIdentifier(recorded) else {
                throw ServiceError.invalidConfiguration("The disk-image ledger contains a malformed device identity.")
            }
            let matching = attachments.filter { $0.devices.contains(normalized) }
            guard matching.count == 1, let wholeDevice = matching.first?.wholeDevice else {
                throw ServiceError.invalidConfiguration("The mounted device no longer matches IPXease's ledger.")
            }
            target = wholeDevice
        } else {
            guard attachments.count == 1, let wholeDevice = attachments.first?.wholeDevice else {
                throw ServiceError.invalidConfiguration(
                    "The provisional disk-image ledger matches more than one attachment; cleanup requires review."
                )
            }
            target = wholeDevice
        }
        let recordedMountPoint = record.mountPoint.flatMap { path -> URL? in
            guard path.hasPrefix("/"), path.utf8.count <= Int(PATH_MAX) else { return nil }
            return URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        }
        var unmountFailure = ""
        if let recordedMountPoint,
           mountedFileSystemInspector(recordedMountPoint, target) {
            do {
                let unmount = try await runCancellationResistantCommand(
                    runner: runner,
                    executable: unmountURL,
                    arguments: [recordedMountPoint.path],
                    timeout: .seconds(30)
                )
                if unmount.status != 0 {
                    unmountFailure = unmount.errorString
                }
            } catch {
                unmountFailure = error.localizedDescription
            }
        }

        let eject: CommandResult
        do {
            eject = try await runCancellationResistantCommand(
                runner: runner,
                executable: ejectURL,
                arguments: ["eject", target],
                timeout: .seconds(30)
            )
        } catch {
            throw ServiceError.commandFailed(
                executable: ejectURL.path,
                status: -1,
                message: [unmountFailure, error.localizedDescription]
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
            )
        }
        guard eject.status == 0 else {
            throw ServiceError.commandFailed(
                executable: ejectURL.path,
                status: eject.status,
                message: [unmountFailure, eject.errorString]
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
            )
        }
        let remaining = try await attachedAssociations(
            for: imageURL,
            runner: runner,
            executableURL: executableURL
        )
        guard !remaining.contains(where: { $0.wholeDevice == target }) else {
            throw ServiceError.commandFailed(
                executable: ejectURL.path,
                status: -1,
                message: "The ledgered IPXease inspection device remains attached after eject."
            )
        }
        if let recordedMountPoint,
           mountedFileSystemInspector(recordedMountPoint, target) {
            throw ServiceError.commandFailed(
                executable: unmountURL.path,
                status: -1,
                message: "The ledgered manual ISO filesystem remains mounted after detaching its attachment."
            )
        }
        try clear()
    }

    private func attachedAssociations(
        for imageURL: URL,
        runner: any CommandRunning,
        executableURL: URL
    ) async throws -> [DiskImageAttachmentAssociation] {
        let result = try await runCancellationResistantCommand(
            runner: runner,
            executable: executableURL,
            arguments: ["info", "-plist"],
            timeout: .seconds(15)
        )
        guard result.status == 0 else {
            throw ServiceError.commandFailed(
                executable: executableURL.path,
                status: result.status,
                message: result.errorString
            )
        }
        let expectedPath = imageURL.standardizedFileURL.resolvingSymlinksInPath().path
        return try parseHDIUtilAssociations(result.standardOutput, matching: expectedPath)
    }

    private static func normalizedDeviceIdentifier(_ rawValue: String) -> String? {
        DiskImageDeviceIdentity.normalized(rawValue)
    }

    private static func isWholeDevice(_ device: String) -> Bool {
        DiskImageDeviceIdentity.isWhole(device)
    }

    private static func belongsToWholeDevice(_ device: String, wholeDevice: String) -> Bool {
        DiskImageDeviceIdentity.belongsToWhole(device, wholeDevice: wholeDevice)
    }

    private static func isExpectedMountedFileSystem(_ mountPoint: URL, wholeDevice: String) -> Bool {
        guard mountPoint.isFileURL,
              mountPoint.path.hasPrefix("/"),
              mountPoint.path.utf8.count <= Int(PATH_MAX),
              let snapshot = MountedFilesystemSnapshot(path: mountPoint.path) else { return false }
        let requiredFlags = UInt32(MNT_RDONLY | MNT_NODEV | MNT_NOEXEC | MNT_NOSUID)
        return (snapshot.flags & requiredFlags) == requiredFlags
            && ["cd9660", "udf"].contains(snapshot.filesystem.lowercased())
            && snapshot.isMounted(at: mountPoint, fromWholeDevice: wholeDevice)
    }

    private func validatedImageURL(_ path: String) throws -> URL {
        let image = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
        let rootPath = allowedImagesRoot.path.hasSuffix("/") ? allowedImagesRoot.path : allowedImagesRoot.path + "/"
        if image.path.hasPrefix(rootPath) {
            guard image.pathExtension.lowercased() == "iso",
                  UUID(uuidString: image.deletingPathExtension().lastPathComponent) != nil else {
                throw ServiceError.unsafePath("The disk-image ledger refers outside the managed ISO library.")
            }
            return image
        }
        guard allowExternalSourceISOs, image.pathExtension.lowercased() == "iso" else {
            throw ServiceError.unsafePath(
                "The disk-image ledger refers outside the managed ISO library and source-inspection mounts are not ledgerable here."
            )
        }
        return image
    }

    private func persist(_ record: DiskImageMountRecord) throws {
        let data = try JSONEncoder().encode(record)
        guard data.count <= Self.maximumLedgerByteCount else {
            throw ServiceError.invalidConfiguration("The disk-image mount ledger is unexpectedly large.")
        }
        guard let directoryDescriptor = try openLedgerDirectory(createIfMissing: true) else {
            throw ServiceError.invalidConfiguration("The disk-image mount ledger directory is unavailable.")
        }
        defer { close(directoryDescriptor) }

        if let existingDescriptor = try openValidatedLedger(in: directoryDescriptor) {
            guard close(existingDescriptor) == 0 else {
                throw posixFailure("close", code: errno)
            }
        }

        // Foundation's complete-unless-open protection makes a closed ledger
        // unreadable while the Mac is locked. Create a private inode using the
        // volume's normal protection class, sync it, then replace in-directory.
        let temporaryName = ".\(ledgerURL.lastPathComponent).\(UUID().uuidString).tmp"
        var temporaryDescriptor = openat(
            directoryDescriptor,
            temporaryName,
            O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW,
            S_IRUSR | S_IWUSR
        )
        guard temporaryDescriptor >= 0 else {
            throw posixFailure("create temporary state", code: errno)
        }
        var temporaryExists = true
        defer {
            if temporaryDescriptor >= 0 { close(temporaryDescriptor) }
            if temporaryExists { unlinkat(directoryDescriptor, temporaryName, 0) }
        }

        guard fchmod(temporaryDescriptor, S_IRUSR | S_IWUSR) == 0 else {
            throw posixFailure("set private permissions on", code: errno)
        }
        try validateLedgerMetadata(descriptor: temporaryDescriptor)
        try write(data, to: temporaryDescriptor)
        try synchronizeFile(temporaryDescriptor)
        guard close(temporaryDescriptor) == 0 else {
            let code = errno
            temporaryDescriptor = -1
            throw posixFailure("close", code: code)
        }
        temporaryDescriptor = -1

        guard renameat(
            directoryDescriptor,
            temporaryName,
            directoryDescriptor,
            ledgerURL.lastPathComponent
        ) == 0 else {
            throw posixFailure("atomically replace", code: errno)
        }
        temporaryExists = false
        try synchronizeDirectory(directoryDescriptor)

        guard let persistedDescriptor = try openValidatedLedger(in: directoryDescriptor) else {
            throw ServiceError.invalidConfiguration("The disk-image mount ledger disappeared after replacement.")
        }
        guard close(persistedDescriptor) == 0 else {
            throw posixFailure("close", code: errno)
        }
    }

    private func validateExistingLedgerIfPresent() throws {
        guard let directoryDescriptor = try openLedgerDirectory(createIfMissing: false) else { return }
        defer { close(directoryDescriptor) }
        guard let ledgerDescriptor = try openValidatedLedger(in: directoryDescriptor) else { return }
        guard close(ledgerDescriptor) == 0 else {
            throw posixFailure("close", code: errno)
        }
    }

    private func loadRecord() throws -> DiskImageMountRecord? {
        guard let directoryDescriptor = try openLedgerDirectory(createIfMissing: false) else { return nil }
        defer { close(directoryDescriptor) }
        guard let ledgerDescriptor = try openValidatedLedger(in: directoryDescriptor) else { return nil }
        defer { close(ledgerDescriptor) }
        let data = try readLedgerData(from: ledgerDescriptor)
        return try JSONDecoder().decode(DiskImageMountRecord.self, from: data)
    }

    private func openLedgerDirectory(createIfMissing: Bool) throws -> Int32? {
        let directory = ledgerURL.deletingLastPathComponent()
        if createIfMissing {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let descriptor = open(
            directory.path,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        if descriptor < 0, !createIfMissing, errno == ENOENT { return nil }
        guard descriptor >= 0 else {
            throw posixFailure("open the state directory for", code: errno)
        }
        return descriptor
    }

    private func openValidatedLedger(in directoryDescriptor: Int32) throws -> Int32? {
        let descriptor = openat(
            directoryDescriptor,
            ledgerURL.lastPathComponent,
            O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW
        )
        if descriptor < 0, errno == ENOENT { return nil }
        guard descriptor >= 0 else {
            throw posixFailure("open", code: errno)
        }
        do {
            try validateLedgerMetadata(descriptor: descriptor)
            return descriptor
        } catch {
            close(descriptor)
            throw error
        }
    }

    private func validateLedgerMetadata(descriptor: Int32) throws {
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0 else {
            throw posixFailure("inspect", code: errno)
        }
        guard metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == ownerUserID,
              metadata.st_mode & mode_t(0o7777) == mode_t(S_IRUSR | S_IWUSR),
              metadata.st_nlink == 1 else {
            throw ServiceError.invalidConfiguration(
                "The disk-image mount ledger must be a single owner-controlled regular file with 0600 permissions."
            )
        }

        errno = 0
        if let accessControlList = acl_get_fd_np(descriptor, ACL_TYPE_EXTENDED) {
            acl_free(UnsafeMutableRawPointer(accessControlList))
            throw ServiceError.invalidConfiguration(
                "The disk-image mount ledger must not contain an extended access-control list."
            )
        }
        guard errno == ENOENT || errno == ENOTSUP else {
            throw posixFailure("inspect the access-control list on", code: errno)
        }
    }

    private func readLedgerData(from descriptor: Int32) throws -> Data {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while true {
            let count = buffer.withUnsafeMutableBytes { bytes in
                Darwin.read(descriptor, bytes.baseAddress, bytes.count)
            }
            if count == 0 { return data }
            if count < 0 {
                if errno == EINTR { continue }
                throw posixFailure("read", code: errno)
            }
            guard data.count + count <= Self.maximumLedgerByteCount else {
                throw ServiceError.invalidConfiguration("The disk-image mount ledger is unexpectedly large.")
            }
            data.append(contentsOf: buffer.prefix(count))
        }
    }

    private func write(_ data: Data, to descriptor: Int32) throws {
        try data.withUnsafeBytes { bytes in
            guard let baseAddress = bytes.baseAddress else { return }
            var offset = 0
            while offset < bytes.count {
                let count = Darwin.write(
                    descriptor,
                    baseAddress.advanced(by: offset),
                    bytes.count - offset
                )
                if count < 0 {
                    if errno == EINTR { continue }
                    throw posixFailure("write", code: errno)
                }
                guard count > 0 else {
                    throw ServiceError.invalidConfiguration("The disk-image mount ledger write made no progress.")
                }
                offset += count
            }
        }
    }

    private func synchronizeFile(_ descriptor: Int32) throws {
        guard fcntl(descriptor, F_FULLFSYNC) == 0 else {
            throw posixFailure("synchronize", code: errno)
        }
    }

    private func synchronizeDirectory(_ descriptor: Int32) throws {
        guard fsync(descriptor) == 0 else {
            throw posixFailure("synchronize the directory containing", code: errno)
        }
    }

    private func posixFailure(_ action: String, code: Int32) -> ServiceError {
        ServiceError.invalidConfiguration(
            "Could not \(action) the disk-image mount ledger: \(String(cString: strerror(code)))."
        )
    }
}

public actor SystemDiskImageMounter: DiskImageMounting {
    private enum PostEjectConfirmationBudget {
        static let maximumObservations = 50
        static let observationWindow: Duration = .seconds(5)
        static let pollInterval: Duration = .milliseconds(100)
    }

    private enum FilesystemHint: Sendable, Equatable {
        case cd9660
        case udf
    }

    private struct AttachmentEntity: Sendable {
        let deviceIdentifier: String
        let byteCount: Int64
    }

    private let runner: any CommandRunning
    private let diskutilURL: URL
    private let hdiutilURL: URL
    private let cd9660MountURL: URL
    private let udfMountURL: URL
    private let unmountURL: URL
    private let stagingRoot: URL
    private let mountStateValidator: @Sendable (URL, String) throws -> Void
    private var capabilitiesVerified = false

    public init(
        runner: any CommandRunning = FoundationCommandRunner(),
        diskutilURL: URL = URL(fileURLWithPath: "/usr/sbin/diskutil"),
        hdiutilURL: URL = URL(fileURLWithPath: "/usr/bin/hdiutil"),
        cd9660MountURL: URL = URL(fileURLWithPath: "/sbin/mount_cd9660"),
        udfMountURL: URL = URL(fileURLWithPath: "/sbin/mount_udf"),
        unmountURL: URL = URL(fileURLWithPath: "/sbin/umount"),
        // The mount staging root must be writable by the calling lane. The
        // sandboxed in-process lane cannot write to the historical
        // /private/var/run/PXEStudio/ISOInspection path (root-owned), which
        // made every mounted ISO classification fail with a sandbox write
        // denial and left imports permanently "unsupported". FileManager's
        // temporary directory resolves inside the app container (writable)
        // and to a root-writable location for the privileged runner.
        stagingRoot: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("PXEase/ISOInspection", isDirectory: true)
    ) {
        self.runner = runner
        self.diskutilURL = diskutilURL
        self.hdiutilURL = hdiutilURL
        self.cd9660MountURL = cd9660MountURL
        self.udfMountURL = udfMountURL
        self.unmountURL = unmountURL
        self.stagingRoot = stagingRoot.standardizedFileURL
        self.mountStateValidator = Self.validateMountedFileSystem
    }

    init(
        runner: any CommandRunning,
        diskutilURL: URL,
        hdiutilURL: URL = URL(fileURLWithPath: "/usr/bin/hdiutil"),
        cd9660MountURL: URL,
        udfMountURL: URL,
        unmountURL: URL,
        stagingRoot: URL,
        mountStateValidator: @escaping @Sendable (URL, String) throws -> Void
    ) {
        self.runner = runner
        self.diskutilURL = diskutilURL
        self.hdiutilURL = hdiutilURL
        self.cd9660MountURL = cd9660MountURL
        self.udfMountURL = udfMountURL
        self.unmountURL = unmountURL
        self.stagingRoot = stagingRoot.standardizedFileURL
        self.mountStateValidator = mountStateValidator
    }

    public func mountReadOnly(imageURL: URL) async throws -> MountedDiskImage {
        guard imageURL.isFileURL else {
            throw ServiceError.invalidConfiguration("Only local disk images can be mounted.")
        }
        let canonicalImageURL = imageURL.standardizedFileURL.resolvingSymlinksInPath()
        try preparePrivateStagingRoot()
        try await verifyAttachCapabilities()
        let mountPoint = stagingRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: mountPoint,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        var removeMountPointOnExit = true
        defer {
            if removeMountPointOnExit {
                Self.removeEmptyDirectory(mountPoint)
            }
        }
        try validateEmptyPrivateMountDirectory(mountPoint)

        let result: CommandResult
        do {
            result = try await runner.run(
                executable: diskutilURL,
                arguments: [
                    "image", "attach", "--readOnly", "--noMount", "--plist", canonicalImageURL.path,
                ],
                timeout: .seconds(60)
            )
        } catch {
            _ = await cleanUniqueAssociation(
                for: canonicalImageURL,
                mountPoint: mountPoint
            )
            throw error
        }
        guard result.status == 0 else {
            _ = await cleanUniqueAssociation(
                for: canonicalImageURL,
                mountPoint: mountPoint
            )
            throw ServiceError.commandFailed(
                executable: diskutilURL.path,
                status: result.status,
                message: result.errorString
            )
        }

        let attachment: (wholeDevice: String, candidates: [AttachmentEntity])
        do {
            attachment = try parseAttachment(result.standardOutput, imageURL: canonicalImageURL)
        } catch {
            if let association = try? await exactAssociations(for: canonicalImageURL),
               association.count == 1 {
                _ = await cleanAttachment(
                    wholeDevice: association[0].wholeDevice,
                    mountPoint: mountPoint,
                    imageURL: canonicalImageURL
                )
            }
            throw error
        }
        let filesystemHint: FilesystemHint?
        do {
            filesystemHint = try await validateReadOnlyAttachment(
                attachment.wholeDevice,
                expectedByteCount: Int64(try canonicalImageURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? -1)
            )
            try await validateExactAssociation(
                imageURL: canonicalImageURL,
                wholeDevice: attachment.wholeDevice
            )
        } catch {
            _ = await cleanAttachment(
                wholeDevice: attachment.wholeDevice,
                mountPoint: mountPoint,
                imageURL: canonicalImageURL
            )
            throw error
        }

        var failures: [String] = []
        for filesystem in mountExecutables(preferred: filesystemHint) {
            for candidate in attachment.candidates {
                do {
                    try validateExistingPrivateStagingRoot()
                    try validateEmptyPrivateMountDirectory(mountPoint)
                } catch {
                    _ = await cleanAttachment(
                        wholeDevice: attachment.wholeDevice,
                        mountPoint: mountPoint,
                        imageURL: canonicalImageURL
                    )
                    throw error
                }
                let mount: CommandResult
                do {
                    mount = try await runner.run(
                        executable: filesystem,
                        arguments: [
                            "-o", "rdonly,nobrowse,nodev,noexec,nosuid,noowners,quarantine",
                            candidate.deviceIdentifier,
                            mountPoint.path,
                        ],
                        timeout: .seconds(30)
                    )
                } catch {
                    _ = await cleanAttachment(
                        wholeDevice: attachment.wholeDevice,
                        mountPoint: mountPoint,
                        imageURL: canonicalImageURL
                    )
                    throw error
                }
                guard mount.status == 0 else {
                    failures.append(Self.conciseMountFailure(
                        executable: filesystem,
                        device: candidate.deviceIdentifier,
                        result: mount
                    ))
                    _ = try? await runCancellationResistantCommand(
                        runner: runner,
                        executable: unmountURL,
                        arguments: [mountPoint.path],
                        timeout: .seconds(30)
                    )
                    if Self.isMountedFromWholeDevice(mountPoint, wholeDevice: attachment.wholeDevice) {
                        let cleanup = await cleanAttachment(
                            wholeDevice: attachment.wholeDevice,
                            mountPoint: mountPoint,
                            imageURL: canonicalImageURL
                        )
                        throw ServiceError.importFailed(
                            "A failed filesystem command left the ISO mounted. \(cleanup.detail)"
                        )
                    }
                    continue
                }

                do {
                    try mountStateValidator(mountPoint, attachment.wholeDevice)
                    removeMountPointOnExit = false
                    return MountedDiskImage(
                        deviceIdentifier: attachment.wholeDevice,
                        mountPoint: mountPoint,
                        sourceImageURL: canonicalImageURL
                    )
                } catch {
                    let cleanup = await cleanAttachment(
                        wholeDevice: attachment.wholeDevice,
                        mountPoint: mountPoint,
                        imageURL: canonicalImageURL
                    )
                    let cleanupDetail = cleanup.confirmed
                        ? "The unsafe attachment was removed."
                        : "Cleanup could not be confirmed. \(cleanup.detail)"
                    throw ServiceError.importFailed(
                        "The disk image mount did not satisfy IPXease's read-only isolation policy. "
                            + "\(cleanupDetail) \(error.localizedDescription)"
                    )
                }
            }
        }

        let cleanup = await cleanAttachment(
            wholeDevice: attachment.wholeDevice,
            mountPoint: mountPoint,
            imageURL: canonicalImageURL
        )
        let cleanupDetail = cleanup.confirmed
            ? "The read-only attachment was ejected."
            : "Eject could not be confirmed; startup recovery will retry the exact image association. \(cleanup.detail)"
        throw ServiceError.importFailed(
            "The disk image did not expose a supported ISO9660 or UDF filesystem. "
                + "\(cleanupDetail) \(failures.prefix(6).joined(separator: " "))"
        )
    }

    public func unmount(_ image: MountedDiskImage) async throws {
        guard Self.normalizedDeviceIdentifier(image.deviceIdentifier) == image.deviceIdentifier,
              Self.isWholeDevice(image.deviceIdentifier),
              let sourceImageURL = image.sourceImageURL,
              sourceImageURL.isFileURL else {
            throw ServiceError.invalidConfiguration("Refusing to detach an unexpected device identifier.")
        }
        try validateExistingPrivateStagingRoot()
        try validatePrivateMountPoint(image.mountPoint)
        try mountStateValidator(image.mountPoint, image.deviceIdentifier)

        let cleanup = await cleanAttachment(
            wholeDevice: image.deviceIdentifier,
            mountPoint: image.mountPoint,
            imageURL: sourceImageURL
        )
        guard cleanup.confirmed else {
            throw ServiceError.commandFailed(
                executable: diskutilURL.path,
                status: -1,
                message: cleanup.detail
            )
        }
        if (try? validatePrivateMountPoint(image.mountPoint)) != nil {
            Self.removeEmptyDirectory(image.mountPoint)
        }
    }

    private func preparePrivateStagingRoot() throws {
        guard stagingRoot.isFileURL,
              stagingRoot.path.hasPrefix("/"),
              stagingRoot.path != "/",
              stagingRoot.deletingLastPathComponent().path != "/" else {
            throw ServiceError.invalidConfiguration("The ISO staging root must be an absolute local path.")
        }

        var initialMetadata = stat()
        let existed = lstat(stagingRoot.path, &initialMetadata) == 0
        if !existed, errno != ENOENT {
            throw ServiceError.invalidConfiguration(
                "The private ISO staging root could not be inspected: \(String(cString: strerror(errno)))."
            )
        }
        if existed, initialMetadata.st_mode & S_IFMT == S_IFLNK {
            throw ServiceError.unsafePath("The private ISO staging root must not be a symbolic link.")
        }

        if !existed {
            try FileManager.default.createDirectory(
                at: stagingRoot,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        let descriptor = open(stagingRoot.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            throw ServiceError.unsafePath(
                "The private ISO staging root could not be opened safely: \(String(cString: strerror(errno)))."
            )
        }
        defer { close(descriptor) }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == geteuid() else {
            throw ServiceError.unsafePath("The private ISO staging root is not owner-controlled.")
        }
        if !existed {
            guard fchmod(descriptor, S_IRWXU) == 0 else {
                throw ServiceError.invalidConfiguration(
                    "The private ISO staging root could not be made private: \(String(cString: strerror(errno)))."
                )
            }
            guard fstat(descriptor, &metadata) == 0 else {
                throw ServiceError.invalidConfiguration("The private ISO staging root could not be revalidated.")
            }
        }
        guard metadata.st_mode & mode_t(0o7777) == mode_t(S_IRWXU) else {
            throw ServiceError.unsafePath("The private ISO staging root must have exact 0700 permissions.")
        }
        try Self.validateNoExtendedACL(descriptor, role: "staging root")
    }

    private func validateExistingPrivateStagingRoot() throws {
        let descriptor = open(stagingRoot.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            throw ServiceError.unsafePath("The private ISO staging root changed during attachment.")
        }
        defer { close(descriptor) }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == geteuid(),
              metadata.st_mode & mode_t(0o7777) == mode_t(S_IRWXU) else {
            throw ServiceError.unsafePath("The private ISO staging root is no longer owner-controlled.")
        }
        try Self.validateNoExtendedACL(descriptor, role: "staging root")
    }

    private func verifyAttachCapabilities() async throws {
        guard !capabilitiesVerified else { return }
        let result = try await runner.run(
            executable: diskutilURL,
            arguments: ["image", "attach", "-help"],
            timeout: .seconds(10)
        )
        let output = result.outputString + result.errorString
        for option in ["--readOnly", "--noMount", "--plist"] {
            guard output.contains(option) else {
                throw ServiceError.invalidConfiguration(
                    "This macOS diskutil build lacks required safe-attach option \(option)."
                )
            }
        }
        capabilitiesVerified = true
    }

    private func parseAttachment(
        _ data: Data,
        imageURL: URL
    ) throws -> (wholeDevice: String, candidates: [AttachmentEntity]) {
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        guard let dictionary = plist as? [String: Any],
              let rawEntities = dictionary["system-entities"] as? [[String: Any]],
              (1...64).contains(rawEntities.count) else {
            throw ServiceError.importFailed("diskutil returned an unexpected attachment response.")
        }

        var entitiesByDevice: [String: AttachmentEntity] = [:]
        for rawEntity in rawEntities {
            guard let rawDevice = rawEntity["dev-entry"] as? String,
                  let device = Self.normalizedDeviceIdentifier(rawDevice) else {
                throw ServiceError.importFailed("diskutil returned a malformed attachment device identity.")
            }
            let byteCount: Int64
            if let rawSize = rawEntity["size"] {
                guard let number = rawSize as? NSNumber, number.int64Value >= 0 else {
                    throw ServiceError.importFailed("diskutil returned a malformed attachment size.")
                }
                byteCount = number.int64Value
            } else {
                byteCount = 0
            }
            let entity = AttachmentEntity(deviceIdentifier: device, byteCount: byteCount)
            if let existing = entitiesByDevice[device], existing.byteCount != entity.byteCount {
                throw ServiceError.importFailed("diskutil returned conflicting attachment metadata.")
            }
            entitiesByDevice[device] = entity
        }
        let unique = Array(entitiesByDevice.values)
        let wholeDevices = unique.filter { Self.isWholeDevice($0.deviceIdentifier) }
        guard wholeDevices.count == 1, let whole = wholeDevices.first else {
            throw ServiceError.importFailed("diskutil did not identify the attached whole device.")
        }
        let wholeDevice = whole.deviceIdentifier
        let imageValues = try imageURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard imageValues.isRegularFile == true,
              let imageByteCount = imageValues.fileSize,
              imageByteCount >= 0,
              whole.byteCount == Int64(imageByteCount) else {
            throw ServiceError.importFailed("The attached device size does not match the managed ISO.")
        }

        let slices = unique
            .filter { $0.deviceIdentifier != wholeDevice }
            .sorted {
                if $0.byteCount != $1.byteCount { return $0.byteCount > $1.byteCount }
                return $0.deviceIdentifier < $1.deviceIdentifier
            }
        guard slices.allSatisfy({ Self.belongsToWholeDevice($0.deviceIdentifier, wholeDevice: wholeDevice) }) else {
            throw ServiceError.importFailed("diskutil returned a partition outside the attached whole device.")
        }
        return (wholeDevice, slices + [whole])
    }

    private func mountExecutables(preferred filesystem: FilesystemHint?) -> [URL] {
        switch filesystem {
        case .udf:
            [udfMountURL, cd9660MountURL]
        case .cd9660, nil:
            [cd9660MountURL, udfMountURL]
        }
    }

    private func validateReadOnlyAttachment(
        _ wholeDevice: String,
        expectedByteCount: Int64
    ) async throws -> FilesystemHint? {
        let result = try await runner.run(
            executable: diskutilURL,
            arguments: ["info", "-plist", wholeDevice],
            timeout: .seconds(15)
        )
        guard result.status == 0 else {
            throw ServiceError.commandFailed(
                executable: diskutilURL.path,
                status: result.status,
                message: result.errorString
            )
        }
        let plist = try PropertyListSerialization.propertyList(from: result.standardOutput, format: nil)
        guard let dictionary = plist as? [String: Any],
              let rawDeviceNode = dictionary["DeviceNode"] as? String,
              Self.normalizedDeviceIdentifier(rawDeviceNode) == wholeDevice,
              dictionary["WholeDisk"] as? Bool == true,
              dictionary["Writable"] as? Bool == false,
              dictionary["WritableMedia"] as? Bool == false,
              dictionary["VirtualOrPhysical"] as? String == "Virtual",
              expectedByteCount >= 0,
              let attachedByteCount = (dictionary["Size"] as? NSNumber)?.int64Value,
              attachedByteCount == expectedByteCount else {
            throw ServiceError.importFailed("diskutil did not confirm the exact read-only whole-image device.")
        }
        guard dictionary["FilesystemType"] == nil || dictionary["FilesystemType"] is String else {
            throw ServiceError.importFailed("diskutil returned malformed filesystem metadata.")
        }
        switch (dictionary["FilesystemType"] as? String)?.lowercased() {
        case "udf":
            return .udf
        case "cd9660", "iso9660":
            return .cd9660
        default:
            return nil
        }
    }

    private func hdiutilAssociationSample(timeout: Duration) async throws -> Data {
        let result = try await runCancellationResistantCommand(
            runner: runner,
            executable: hdiutilURL,
            arguments: ["info", "-plist"],
            timeout: timeout
        )
        guard result.status == 0 else {
            throw ServiceError.commandFailed(
                executable: hdiutilURL.path,
                status: result.status,
                message: result.errorString
            )
        }
        return result.standardOutput
    }

    private func exactAssociations(for imageURL: URL) async throws -> [DiskImageAttachmentAssociation] {
        let expectedPath = imageURL.standardizedFileURL.resolvingSymlinksInPath().path
        var lastParseError: Error?
        // `hdiutil info -plist` is process-global and can briefly expose an
        // incomplete image row while another trusted mount transaction is
        // attaching or detaching. Retry only malformed snapshots, then apply
        // the same exact canonical-image/device parser. Persistent ambiguity
        // still fails closed and command failures are never hidden.
        for attempt in 1...20 {
            let sample = try await hdiutilAssociationSample(timeout: .seconds(15))
            do {
                return try parseHDIUtilAssociations(
                    sample,
                    matching: expectedPath
                )
            } catch {
                lastParseError = error
                if attempt < 20 {
                    await Task.detached(priority: .utility) {
                        try? await Task.sleep(for: .milliseconds(50))
                    }.value
                }
            }
        }
        throw lastParseError ?? ServiceError.importFailed(
            "hdiutil did not return a stable exact attachment snapshot."
        )
    }

    private func validateExactAssociation(imageURL: URL, wholeDevice: String) async throws {
        let associations = try await exactAssociations(for: imageURL)
        guard associations.count == 1,
              associations[0].wholeDevice == wholeDevice else {
            throw ServiceError.importFailed(
                "The mounted device is not the exact attachment for IPXease's managed ISO."
            )
        }
    }

    private func cleanUniqueAssociation(
        for imageURL: URL,
        mountPoint: URL
    ) async -> (confirmed: Bool, detail: String)? {
        guard let associations = try? await exactAssociations(for: imageURL),
              associations.count == 1,
              let wholeDevice = associations.first?.wholeDevice else { return nil }
        return await cleanAttachment(
            wholeDevice: wholeDevice,
            mountPoint: mountPoint,
            imageURL: imageURL
        )
    }

    private func deviceIsAbsent(
        _ wholeDevice: String,
        timeout: Duration = .seconds(15)
    ) async -> Bool {
        do {
            let result = try await runCancellationResistantCommand(
                runner: runner,
                executable: diskutilURL,
                arguments: ["info", "-plist", wholeDevice],
                timeout: timeout
            )
            return result.status != 0
        } catch {
            return false
        }
    }

    private func attachmentIsAbsent(
        _ wholeDevice: String,
        imageURL: URL?,
        timeout: Duration
    ) async -> Bool {
        guard let imageURL else {
            return await deviceIsAbsent(wholeDevice, timeout: timeout)
        }
        do {
            let expectedPath = imageURL.standardizedFileURL.resolvingSymlinksInPath().path
            let sample = try await hdiutilAssociationSample(timeout: timeout)
            return try parseHDIUtilAssociations(sample, matching: expectedPath)
                .allSatisfy { $0.wholeDevice != wholeDevice }
        } catch {
            return false
        }
    }

    private func confirmAttachmentIsAbsent(
        _ wholeDevice: String,
        imageURL: URL?
    ) async -> Bool {
        // Disk Arbitration can acknowledge `diskutil eject` before hdiutil's
        // exact image association disappears. Every exact sample, including a
        // malformed or ambiguous snapshot, consumes this single bounded
        // confirmation budget. Persistent uncertainty therefore fails closed
        // without multiplying the ordinary malformed-snapshot retry budget.
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(
            by: PostEjectConfirmationBudget.observationWindow
        )
        for attempt in 1...PostEjectConfirmationBudget.maximumObservations {
            let observedAt = clock.now
            guard observedAt < deadline else { break }
            let remaining = observedAt.duration(to: deadline)
            if await attachmentIsAbsent(
                wholeDevice,
                imageURL: imageURL,
                timeout: min(.seconds(15), remaining)
            ) {
                return true
            }
            guard attempt < PostEjectConfirmationBudget.maximumObservations else { break }
            let nextPollAt = clock.now
            guard nextPollAt < deadline else { break }
            let delay = min(
                PostEjectConfirmationBudget.pollInterval,
                nextPollAt.duration(to: deadline)
            )
            await Task.detached(priority: .utility) {
                try? await Task.sleep(for: delay)
            }.value
        }
        return false
    }

    private func cleanAttachment(
        wholeDevice: String,
        mountPoint: URL,
        imageURL: URL?
    ) async -> (confirmed: Bool, detail: String) {
        var details: [String] = []
        do {
            let unmount = try await runCancellationResistantCommand(
                runner: runner,
                executable: unmountURL,
                arguments: [mountPoint.path],
                timeout: .seconds(30)
            )
            if unmount.status != 0, !unmount.errorString.isEmpty {
                details.append(unmount.errorString)
            }
        } catch {
            details.append(error.localizedDescription)
        }

        if let imageURL {
            do {
                let associations = try await exactAssociations(for: imageURL)
                guard associations.contains(where: { $0.wholeDevice == wholeDevice }) else {
                    return (true, details.filter { !$0.isEmpty }.joined(separator: " "))
                }
            } catch {
                details.append("Exact image association could not be confirmed: \(error.localizedDescription)")
                return (false, details.joined(separator: " "))
            }
        } else if await deviceIsAbsent(wholeDevice) {
            return (true, details.filter { !$0.isEmpty }.joined(separator: " "))
        }

        do {
            let eject = try await runCancellationResistantCommand(
                runner: runner,
                executable: diskutilURL,
                arguments: ["eject", wholeDevice],
                timeout: .seconds(30)
            )
            if eject.status != 0 {
                details.append(eject.errorString)
                return (false, details.filter { !$0.isEmpty }.joined(separator: " "))
            }
        } catch {
            details.append(error.localizedDescription)
            return (false, details.filter { !$0.isEmpty }.joined(separator: " "))
        }

        let absent = await confirmAttachmentIsAbsent(wholeDevice, imageURL: imageURL)
        if !absent {
            details.append("The whole-image device remains present after eject.")
        }
        return (absent, details.filter { !$0.isEmpty }.joined(separator: " "))
    }

    private nonisolated static func conciseMountFailure(
        executable: URL,
        device: String,
        result: CommandResult
    ) -> String {
        let detail = (result.errorString.isEmpty ? result.outputString : result.errorString)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = String(detail.prefix(240))
        return "\(executable.lastPathComponent) rejected \(device) (\(result.status)): \(prefix)"
    }

    private nonisolated static func normalizedDeviceIdentifier(_ rawValue: String) -> String? {
        DiskImageDeviceIdentity.normalized(rawValue)
    }

    private nonisolated static func isWholeDevice(_ device: String) -> Bool {
        DiskImageDeviceIdentity.isWhole(device)
    }

    private nonisolated static func belongsToWholeDevice(_ device: String, wholeDevice: String) -> Bool {
        DiskImageDeviceIdentity.belongsToWhole(device, wholeDevice: wholeDevice)
    }

    private nonisolated static func isMountedFromWholeDevice(
        _ mountPoint: URL,
        wholeDevice: String
    ) -> Bool {
        MountedFilesystemSnapshot(path: mountPoint.path)?
            .isMounted(at: mountPoint, fromWholeDevice: wholeDevice) == true
    }

    private nonisolated static func validateMountedFileSystem(
        mountPoint: URL,
        wholeDevice: String
    ) throws {
        guard let snapshot = MountedFilesystemSnapshot(path: mountPoint.path) else {
            throw ServiceError.importFailed("The private ISO mount state could not be inspected.")
        }
        let requiredFlags = UInt32(
            MNT_RDONLY | MNT_NODEV | MNT_NOEXEC | MNT_NOSUID | MNT_DONTBROWSE | MNT_QUARANTINE
        )
        guard (snapshot.flags & requiredFlags) == requiredFlags,
              ["cd9660", "udf"].contains(snapshot.filesystem.lowercased()),
              snapshot.isMounted(at: mountPoint, fromWholeDevice: wholeDevice) else {
            throw ServiceError.importFailed("The private ISO mount is not the expected hardened read-only filesystem.")
        }
    }

    private func validatePrivateMountPoint(_ mountPoint: URL) throws {
        let root = stagingRoot.standardizedFileURL.resolvingSymlinksInPath()
        let mounted = mountPoint.standardizedFileURL.resolvingSymlinksInPath()
        let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        guard mounted.path.hasPrefix(prefix), mounted.path != root.path else {
            throw ServiceError.unsafePath("The ISO mount point escaped its private staging root.")
        }
    }

    private func validateEmptyPrivateMountDirectory(_ mountPoint: URL) throws {
        try validatePrivateMountPoint(mountPoint)
        let descriptor = open(mountPoint.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            throw ServiceError.unsafePath("The private ISO mount directory could not be opened safely.")
        }
        defer { close(descriptor) }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == geteuid(),
              metadata.st_mode & mode_t(0o7777) == mode_t(S_IRWXU) else {
            throw ServiceError.unsafePath(
                "The private ISO mount directory must be an owner-controlled 0700 directory."
            )
        }
        try Self.validateNoExtendedACL(descriptor, role: "mount directory")
    }

    private nonisolated static func validateNoExtendedACL(_ descriptor: Int32, role: String) throws {
        errno = 0
        guard let accessControlList = acl_get_fd_np(descriptor, ACL_TYPE_EXTENDED) else {
            guard errno == ENOENT || errno == ENOTSUP else {
                throw ServiceError.invalidConfiguration(
                    "The private ISO \(role) access-control list could not be inspected: "
                        + "\(String(cString: strerror(errno)))."
                )
            }
            return
        }
        defer { acl_free(UnsafeMutableRawPointer(accessControlList)) }
        throw ServiceError.unsafePath("The private ISO \(role) must not have an extended access-control list.")
    }

    private nonisolated static func removeEmptyDirectory(_ directory: URL) {
        guard directory.isFileURL, directory.path.hasPrefix("/"), directory.path != "/" else { return }
        _ = Darwin.rmdir(directory.path)
    }
}

@available(*, deprecated, renamed: "SystemDiskImageMounter")
public typealias HDIUtilDiskImageMounter = SystemDiskImageMounter
