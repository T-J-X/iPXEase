import Darwin
import Foundation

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
        guard mounted.deviceIdentifier.hasPrefix("/dev/disk"), mounted.mountPoint.isFileURL else {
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
        var attachments = try await attachedDevices(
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
                try? await Task.sleep(for: .milliseconds(500))
                attachments = try await attachedDevices(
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
            guard attachments.contains(recorded) else {
                throw ServiceError.invalidConfiguration("The mounted device no longer matches PXE Studio's ledger.")
            }
            target = recorded
        } else {
            target = attachments.min(by: { $0.count < $1.count })!
        }
        let detach = try await runner.run(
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
        let remaining = try await attachedDevices(for: imageURL, runner: runner, executableURL: executableURL)
        guard remaining.isEmpty else {
            throw ServiceError.commandFailed(
                executable: executableURL.path,
                status: -1,
                message: "The PXE Studio inspection image remains attached after detach."
            )
        }
        try clear()
    }

    private func attachedDevices(
        for imageURL: URL,
        runner: any CommandRunning,
        executableURL: URL
    ) async throws -> Set<String> {
        let result = try await runner.run(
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
        var devices = Set<String>()
        for image in images {
            guard let rawPath = image["image-path"] as? String else { continue }
            let actualPath = URL(fileURLWithPath: rawPath).standardizedFileURL.resolvingSymlinksInPath().path
            guard actualPath == expectedPath,
                  let entities = image["system-entities"] as? [[String: Any]] else { continue }
            for entity in entities {
                if let device = entity["dev-entry"] as? String, device.hasPrefix("/dev/disk") {
                    devices.insert(device)
                }
            }
        }
        return devices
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
    private let runner: any CommandRunning
    private let executableURL: URL
    private let stagingRoot: URL
    private var capabilitiesVerified = false

    public init(
        runner: any CommandRunning = FoundationCommandRunner(),
        executableURL: URL = URL(fileURLWithPath: "/usr/bin/hdiutil"),
        stagingRoot: URL = URL(fileURLWithPath: "/private/var/run/PXEStudio/ISOInspection", isDirectory: true)
    ) {
        self.runner = runner
        self.executableURL = executableURL
        self.stagingRoot = stagingRoot.standardizedFileURL
    }

    public func mountReadOnly(imageURL: URL) async throws -> MountedDiskImage {
        guard imageURL.isFileURL else {
            throw ServiceError.invalidConfiguration("Only local disk images can be mounted.")
        }
        try preparePrivateStagingRoot()
        try await verifyAttachCapabilities()
        let result = try await runner.run(
            executable: executableURL,
            arguments: [
                "attach", "-readonly", "-nobrowse", "-noautofsck", "-noautoopen",
                "-mountrandom", stagingRoot.path, "-plist", imageURL.path,
            ],
            timeout: .seconds(60)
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
              let entities = dictionary["system-entities"] as? [[String: Any]] else {
            throw ServiceError.importFailed("hdiutil returned an unexpected attachment response.")
        }
        let mountedEntity = entities.first { $0["mount-point"] is String }
        guard let mountPoint = mountedEntity?["mount-point"] as? String,
              let device = (mountedEntity?["dev-entry"] as? String)
                ?? (entities.first?["dev-entry"] as? String) else {
            throw ServiceError.importFailed("The disk image did not expose a mountable filesystem.")
        }
        let mounted = MountedDiskImage(
            deviceIdentifier: device,
            mountPoint: URL(fileURLWithPath: mountPoint, isDirectory: true)
        )
        do {
            try validatePrivateMountPoint(mounted.mountPoint)
        } catch {
            let detach = try? await runner.run(
                executable: executableURL,
                arguments: ["detach", mounted.deviceIdentifier],
                timeout: .seconds(30)
            )
            let cleanupDetail = detach?.status == 0 ? "The unexpected mount was detached." : "Detach could not be confirmed."
            throw ServiceError.importFailed("hdiutil mounted outside PXE Studio's private staging root. \(cleanupDetail) \(error.localizedDescription)")
        }
        return mounted
    }

    public func unmount(_ image: MountedDiskImage) async throws {
        guard image.deviceIdentifier.hasPrefix("/dev/disk") else {
            throw ServiceError.invalidConfiguration("Refusing to detach an unexpected device identifier.")
        }
        let result = try await runner.run(
            executable: executableURL,
            arguments: ["detach", image.deviceIdentifier],
            timeout: .seconds(30)
        )
        guard result.status == 0 else {
            throw ServiceError.commandFailed(
                executable: executableURL.path,
                status: result.status,
                message: result.errorString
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
            executable: executableURL,
            arguments: ["attach", "-help"],
            timeout: .seconds(10)
        )
        let output = result.outputString + result.errorString
        let requiredOptions: [(argument: String, helpSpellings: [String])] = [
            ("-readonly", ["-readonly"]),
            ("-noautofsck", ["-noautofsck", "-[no]autofsck"]),
            ("-noautoopen", ["-noautoopen", "-[no]autoopen"]),
            ("-mountrandom", ["-mountrandom"]),
        ]
        for requirement in requiredOptions {
            guard requirement.helpSpellings.contains(where: output.contains) else {
                throw ServiceError.invalidConfiguration(
                    "This macOS hdiutil build lacks required safe-attach option \(requirement.argument)."
                )
            }
        }
        capabilitiesVerified = true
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
