import Darwin
import Foundation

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

    public init(deviceIdentifier: String, mountPoint: URL) {
        self.deviceIdentifier = deviceIdentifier
        self.mountPoint = mountPoint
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
/// image-path record is written before `hdiutil attach`; startup then consults
/// hdiutil's own exact image association before detaching any device.
public struct DiskImageMountLedger: Sendable {
    public let ledgerURL: URL
    public let allowedImagesRoot: URL
    private let ownerUserID: uid_t
    private static let maximumLedgerByteCount = 64 * 1_024

    public init(ledgerURL: URL, allowedImagesRoot: URL) throws {
        try self.init(
            ledgerURL: ledgerURL,
            allowedImagesRoot: allowedImagesRoot,
            ownerUserID: geteuid()
        )
    }

    init(ledgerURL: URL, allowedImagesRoot: URL, ownerUserID: uid_t) throws {
        guard ledgerURL.isFileURL, allowedImagesRoot.isFileURL else {
            throw ServiceError.invalidConfiguration("The disk-image ledger requires local paths.")
        }
        self.ledgerURL = ledgerURL.standardizedFileURL
        self.allowedImagesRoot = allowedImagesRoot.standardizedFileURL.resolvingSymlinksInPath()
        self.ownerUserID = ownerUserID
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
        executableURL: URL = URL(fileURLWithPath: "/usr/bin/hdiutil")
    ) async throws {
        guard let record = try loadRecord() else { return }
        let imageURL = try validatedImageURL(record.imagePath)
        var attachments = try await attachedAssociations(
            for: imageURL,
            runner: runner,
            executableURL: executableURL
        )
        if attachments.isEmpty, record.deviceIdentifier == nil {
            // A daemon can be killed while hdiutil is still attaching. Keep the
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
                throw ServiceError.invalidConfiguration("The mounted device no longer matches PXE Studio's ledger.")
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
        let detach = try await runCancellationResistantCommand(
            runner: runner,
            executable: executableURL,
            arguments: ["detach", target],
            timeout: .seconds(30)
        )
        guard detach.status == 0 else {
            throw ServiceError.commandFailed(
                executable: executableURL.path,
                status: detach.status,
                message: detach.errorString
            )
        }
        let remaining = try await attachedAssociations(
            for: imageURL,
            runner: runner,
            executableURL: executableURL
        )
        guard !remaining.contains(where: { $0.wholeDevice == target }) else {
            throw ServiceError.commandFailed(
                executable: executableURL.path,
                status: -1,
                message: "The ledgered PXE Studio inspection device remains attached after detach."
            )
        }
        try clear()
    }

    private struct AttachmentAssociation: Sendable {
        let wholeDevice: String
        let devices: Set<String>
    }

    private func attachedAssociations(
        for imageURL: URL,
        runner: any CommandRunning,
        executableURL: URL
    ) async throws -> [AttachmentAssociation] {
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
        let plist = try PropertyListSerialization.propertyList(from: result.standardOutput, format: nil)
        guard let dictionary = plist as? [String: Any],
              let images = dictionary["images"] as? [[String: Any]] else {
            throw ServiceError.importFailed("hdiutil returned malformed attachment state.")
        }
        let expectedPath = imageURL.standardizedFileURL.resolvingSymlinksInPath().path
        var associations: [AttachmentAssociation] = []
        for image in images {
            guard let rawPath = image["image-path"] as? String else { continue }
            let actualPath = URL(fileURLWithPath: rawPath).standardizedFileURL.resolvingSymlinksInPath().path
            guard actualPath == expectedPath,
                  let entities = image["system-entities"] as? [[String: Any]] else { continue }
            guard (1...64).contains(entities.count) else {
                throw ServiceError.importFailed("hdiutil returned an invalid attachment entity count.")
            }
            var devices = Set<String>()
            for entity in entities {
                guard let rawDevice = entity["dev-entry"] as? String,
                      let device = Self.normalizedDeviceIdentifier(rawDevice) else {
                    throw ServiceError.importFailed("hdiutil returned a malformed attachment device identity.")
                }
                devices.insert(device)
            }
            let wholeDevices = devices.filter(Self.isWholeDevice)
            guard wholeDevices.count == 1, let wholeDevice = wholeDevices.first,
                  devices.allSatisfy({
                      $0 == wholeDevice || Self.belongsToWholeDevice($0, wholeDevice: wholeDevice)
                  }) else {
                throw ServiceError.importFailed("hdiutil returned an ambiguous disk-image attachment.")
            }
            associations.append(AttachmentAssociation(wholeDevice: wholeDevice, devices: devices))
        }
        return associations
    }

    private static func normalizedDeviceIdentifier(_ rawValue: String) -> String? {
        let value = rawValue.hasPrefix("/dev/") ? String(rawValue.dropFirst(5)) : rawValue
        guard value.utf8.count <= 64,
              value.range(of: #"^disk[0-9]+(?:s[0-9]+)*$"#, options: .regularExpression) != nil else {
            return nil
        }
        return "/dev/\(value)"
    }

    private static func isWholeDevice(_ device: String) -> Bool {
        guard let normalized = normalizedDeviceIdentifier(device) else { return false }
        return !normalized.dropFirst("/dev/disk".count).contains("s")
    }

    private static func belongsToWholeDevice(_ device: String, wholeDevice: String) -> Bool {
        guard normalizedDeviceIdentifier(device) == device,
              normalizedDeviceIdentifier(wholeDevice) == wholeDevice,
              isWholeDevice(wholeDevice) else { return false }
        let suffix = device.dropFirst(wholeDevice.count)
        guard suffix.first == "s", suffix.count > 1 else { return false }
        return suffix.dropFirst().allSatisfy(\.isNumber)
    }

    private func validatedImageURL(_ path: String) throws -> URL {
        let image = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
        let rootPath = allowedImagesRoot.path.hasSuffix("/") ? allowedImagesRoot.path : allowedImagesRoot.path + "/"
        guard image.path.hasPrefix(rootPath),
              image.pathExtension.lowercased() == "iso",
              UUID(uuidString: image.deletingPathExtension().lastPathComponent) != nil else {
            throw ServiceError.unsafePath("The disk-image ledger refers outside the managed ISO library.")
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

public actor HDIUtilDiskImageMounter: DiskImageMounting {
    private struct AttachmentEntity: Sendable {
        let deviceIdentifier: String
        let byteCount: Int64
    }

    private let runner: any CommandRunning
    private let diskutilURL: URL
    private let cd9660MountURL: URL
    private let udfMountURL: URL
    private let unmountURL: URL
    private let stagingRoot: URL
    private let mountStateValidator: @Sendable (URL, String) throws -> Void
    private var capabilitiesVerified = false

    public init(
        runner: any CommandRunning = FoundationCommandRunner(),
        diskutilURL: URL = URL(fileURLWithPath: "/usr/sbin/diskutil"),
        cd9660MountURL: URL = URL(fileURLWithPath: "/sbin/mount_cd9660"),
        udfMountURL: URL = URL(fileURLWithPath: "/sbin/mount_udf"),
        unmountURL: URL = URL(fileURLWithPath: "/sbin/umount"),
        stagingRoot: URL = URL(fileURLWithPath: "/private/var/run/PXEStudio/ISOInspection", isDirectory: true)
    ) {
        self.runner = runner
        self.diskutilURL = diskutilURL
        self.cd9660MountURL = cd9660MountURL
        self.udfMountURL = udfMountURL
        self.unmountURL = unmountURL
        self.stagingRoot = stagingRoot.standardizedFileURL
        self.mountStateValidator = Self.validateMountedFileSystem
    }

    init(
        runner: any CommandRunning,
        diskutilURL: URL,
        cd9660MountURL: URL,
        udfMountURL: URL,
        unmountURL: URL,
        stagingRoot: URL,
        mountStateValidator: @escaping @Sendable (URL, String) throws -> Void
    ) {
        self.runner = runner
        self.diskutilURL = diskutilURL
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
        try preparePrivateStagingRoot()
        try await verifyAttachCapabilities()
        let mountPoint = stagingRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: mountPoint,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        do {
            try validatePrivateMountPoint(mountPoint)
        } catch {
            try? FileManager.default.removeItem(at: mountPoint)
            throw error
        }

        let result = try await runner.run(
            executable: diskutilURL,
            arguments: [
                "image", "attach", "--readOnly", "--noMount", "--plist", imageURL.path,
            ],
            timeout: .seconds(60)
        )
        guard result.status == 0 else {
            try? FileManager.default.removeItem(at: mountPoint)
            throw ServiceError.commandFailed(
                executable: diskutilURL.path,
                status: result.status,
                message: result.errorString
            )
        }

        let attachment: (wholeDevice: String, candidates: [AttachmentEntity])
        do {
            attachment = try parseAttachment(result.standardOutput, imageURL: imageURL)
        } catch {
            try? FileManager.default.removeItem(at: mountPoint)
            throw error
        }
        do {
            try await validateReadOnlyAttachment(
                attachment.wholeDevice,
                expectedByteCount: Int64(try imageURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? -1)
            )
        } catch {
            _ = try? await runCancellationResistantCommand(
                runner: runner,
                executable: diskutilURL,
                arguments: ["eject", attachment.wholeDevice],
                timeout: .seconds(30)
            )
            try? FileManager.default.removeItem(at: mountPoint)
            throw error
        }

        var failures: [String] = []
        for filesystem in [cd9660MountURL, udfMountURL] {
            for candidate in attachment.candidates {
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
                    _ = try? await runCancellationResistantCommand(
                        runner: runner,
                        executable: diskutilURL,
                        arguments: ["eject", attachment.wholeDevice],
                        timeout: .seconds(30)
                    )
                    try? FileManager.default.removeItem(at: mountPoint)
                    throw error
                }
                guard mount.status == 0 else {
                    failures.append(Self.conciseMountFailure(
                        executable: filesystem,
                        device: candidate.deviceIdentifier,
                        result: mount
                    ))
                    continue
                }

                do {
                    try mountStateValidator(mountPoint, attachment.wholeDevice)
                    return MountedDiskImage(
                        deviceIdentifier: attachment.wholeDevice,
                        mountPoint: mountPoint
                    )
                } catch {
                    let unmount = try? await runCancellationResistantCommand(
                        runner: runner,
                        executable: unmountURL,
                        arguments: [mountPoint.path],
                        timeout: .seconds(30)
                    )
                    let eject = try? await runCancellationResistantCommand(
                        runner: runner,
                        executable: diskutilURL,
                        arguments: ["eject", attachment.wholeDevice],
                        timeout: .seconds(30)
                    )
                    try? FileManager.default.removeItem(at: mountPoint)
                    let cleanupDetail = unmount?.status == 0 && eject?.status == 0
                        ? "The unsafe attachment was removed."
                        : "Cleanup could not be confirmed."
                    throw ServiceError.importFailed(
                        "The disk image mount did not satisfy PXE Studio's read-only isolation policy. "
                            + "\(cleanupDetail) \(error.localizedDescription)"
                    )
                }
            }
        }

        let eject = try? await runCancellationResistantCommand(
            runner: runner,
            executable: diskutilURL,
            arguments: ["eject", attachment.wholeDevice],
            timeout: .seconds(30)
        )
        try? FileManager.default.removeItem(at: mountPoint)
        let cleanupDetail = eject?.status == 0
            ? "The read-only attachment was ejected."
            : "Eject could not be confirmed; startup recovery will retry the exact image association."
        throw ServiceError.importFailed(
            "The disk image did not expose a supported ISO9660 or UDF filesystem. "
                + "\(cleanupDetail) \(failures.prefix(6).joined(separator: " "))"
        )
    }

    public func unmount(_ image: MountedDiskImage) async throws {
        guard Self.normalizedDeviceIdentifier(image.deviceIdentifier) == image.deviceIdentifier,
              Self.isWholeDevice(image.deviceIdentifier) else {
            throw ServiceError.invalidConfiguration("Refusing to detach an unexpected device identifier.")
        }
        try validatePrivateMountPoint(image.mountPoint)
        try mountStateValidator(image.mountPoint, image.deviceIdentifier)

        let unmount = try await runCancellationResistantCommand(
            runner: runner,
            executable: unmountURL,
            arguments: [image.mountPoint.path],
            timeout: .seconds(30)
        )
        let eject = try await runCancellationResistantCommand(
            runner: runner,
            executable: diskutilURL,
            arguments: ["eject", image.deviceIdentifier],
            timeout: .seconds(30)
        )
        guard eject.status == 0 else {
            throw ServiceError.commandFailed(
                executable: diskutilURL.path,
                status: eject.status,
                message: [unmount.errorString, eject.errorString]
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
            )
        }
        if (try? validatePrivateMountPoint(image.mountPoint)) != nil {
            let values = try? image.mountPoint.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if values?.isDirectory == true, values?.isSymbolicLink != true {
                try? FileManager.default.removeItem(at: image.mountPoint)
            }
        }
    }

    private func preparePrivateStagingRoot() throws {
        guard stagingRoot.isFileURL, stagingRoot.path.hasPrefix("/") else {
            throw ServiceError.invalidConfiguration("The ISO staging root must be an absolute local path.")
        }
        let values = try? stagingRoot.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
        if values?.isSymbolicLink == true {
            throw ServiceError.unsafePath("The private ISO staging root must not be a symbolic link.")
        }
        try FileManager.default.createDirectory(
            at: stagingRoot,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stagingRoot.path)
        let finalValues = try stagingRoot.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard finalValues.isDirectory == true, finalValues.isSymbolicLink != true else {
            throw ServiceError.unsafePath("The private ISO staging root is not a safe directory.")
        }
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

        var entities: [AttachmentEntity] = []
        for rawEntity in rawEntities {
            guard let rawDevice = rawEntity["dev-entry"] as? String,
                  let device = Self.normalizedDeviceIdentifier(rawDevice) else { continue }
            let byteCount = (rawEntity["size"] as? NSNumber)?.int64Value ?? 0
            entities.append(AttachmentEntity(deviceIdentifier: device, byteCount: max(0, byteCount)))
        }
        let unique = Dictionary(grouping: entities, by: \.deviceIdentifier)
            .compactMap { device, values in
                values.max(by: { $0.byteCount < $1.byteCount }).map {
                    AttachmentEntity(deviceIdentifier: device, byteCount: $0.byteCount)
                }
            }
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

    private func validateReadOnlyAttachment(
        _ wholeDevice: String,
        expectedByteCount: Int64
    ) async throws {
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
              expectedByteCount >= 0,
              let attachedByteCount = (dictionary["Size"] as? NSNumber)?.int64Value,
              attachedByteCount == expectedByteCount else {
            throw ServiceError.importFailed("diskutil did not confirm the exact read-only whole-image device.")
        }
        if let kind = dictionary["VirtualOrPhysical"] as? String, kind != "Virtual" {
            throw ServiceError.importFailed("diskutil attached the managed ISO as an unexpected physical device.")
        }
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
        let value = rawValue.hasPrefix("/dev/") ? String(rawValue.dropFirst(5)) : rawValue
        guard value.utf8.count <= 64,
              value.range(of: #"^disk[0-9]+(?:s[0-9]+)*$"#, options: .regularExpression) != nil else {
            return nil
        }
        return "/dev/\(value)"
    }

    private nonisolated static func isWholeDevice(_ device: String) -> Bool {
        guard let normalized = normalizedDeviceIdentifier(device) else { return false }
        return !normalized.dropFirst("/dev/disk".count).contains("s")
    }

    private nonisolated static func belongsToWholeDevice(_ device: String, wholeDevice: String) -> Bool {
        guard normalizedDeviceIdentifier(device) == device,
              normalizedDeviceIdentifier(wholeDevice) == wholeDevice,
              isWholeDevice(wholeDevice) else { return false }
        let suffix = device.dropFirst(wholeDevice.count)
        guard suffix.first == "s", suffix.count > 1 else { return false }
        return suffix.dropFirst().allSatisfy(\.isNumber)
    }

    private nonisolated static func validateMountedFileSystem(
        mountPoint: URL,
        wholeDevice: String
    ) throws {
        var information = statfs()
        guard statfs(mountPoint.path, &information) == 0 else {
            throw ServiceError.importFailed("The private ISO mount state could not be inspected.")
        }
        var sourceBuffer = information.f_mntfromname
        var mountPointBuffer = information.f_mntonname
        var filesystemBuffer = information.f_fstypename
        let sourceCapacity = MemoryLayout.size(ofValue: sourceBuffer)
        let mountPointCapacity = MemoryLayout.size(ofValue: mountPointBuffer)
        let filesystemCapacity = MemoryLayout.size(ofValue: filesystemBuffer)
        let source = withUnsafePointer(to: &sourceBuffer) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: sourceCapacity) {
                String(cString: $0)
            }
        }
        let mountedAt = withUnsafePointer(to: &mountPointBuffer) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: mountPointCapacity) {
                String(cString: $0)
            }
        }
        let filesystem = withUnsafePointer(to: &filesystemBuffer) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: filesystemCapacity) {
                String(cString: $0)
            }
        }
        let requiredFlags = UInt32(
            MNT_RDONLY | MNT_NODEV | MNT_NOEXEC | MNT_NOSUID | MNT_DONTBROWSE | MNT_QUARANTINE
        )
        let normalizedMountPoint = mountPoint.standardizedFileURL.resolvingSymlinksInPath().path
        guard (information.f_flags & requiredFlags) == requiredFlags,
              ["cd9660", "udf"].contains(filesystem.lowercased()),
              URL(fileURLWithPath: mountedAt).standardizedFileURL.resolvingSymlinksInPath().path == normalizedMountPoint,
              source == wholeDevice || belongsToWholeDevice(source, wholeDevice: wholeDevice) else {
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
}
