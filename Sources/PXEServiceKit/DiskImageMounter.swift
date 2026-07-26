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

    public init(ledgerURL: URL, allowedImagesRoot: URL) throws {
        guard ledgerURL.isFileURL, allowedImagesRoot.isFileURL else {
            throw ServiceError.invalidConfiguration("The disk-image ledger requires local paths.")
        }
        self.ledgerURL = ledgerURL.standardizedFileURL
        self.allowedImagesRoot = allowedImagesRoot.standardizedFileURL.resolvingSymlinksInPath()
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
        guard FileManager.default.fileExists(atPath: ledgerURL.path) else { return }
        try FileManager.default.removeItem(at: ledgerURL)
    }

    public func cleanOrphan(
        runner: any CommandRunning = FoundationCommandRunner(),
        executableURL: URL = URL(fileURLWithPath: "/usr/bin/hdiutil")
    ) async throws {
        guard FileManager.default.fileExists(atPath: ledgerURL.path) else { return }
        let record = try JSONDecoder().decode(DiskImageMountRecord.self, from: Data(contentsOf: ledgerURL))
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
        try FileManager.default.createDirectory(
            at: ledgerURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try JSONEncoder().encode(record).write(
            to: ledgerURL,
            options: [.atomic, .completeFileProtectionUnlessOpen]
        )
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: ledgerURL.path)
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
        for option in ["-readonly", "-noautofsck", "-noautoopen", "-mountrandom"] {
            guard output.contains(option) else {
                throw ServiceError.invalidConfiguration("This macOS hdiutil build lacks required safe-attach option \(option).")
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
