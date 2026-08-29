import Darwin
import CryptoKit
import Foundation

public struct WindowsSetupMediaBindingArtifact: Codable, Sendable, Equatable {
    public var containerURL: URL
    public var byteCount: Int64
    public var sha256: String
    public var markerByteCount: Int64
    public var markerSHA256: String

    public init(
        containerURL: URL,
        byteCount: Int64,
        sha256: String,
        markerByteCount: Int64,
        markerSHA256: String
    ) {
        self.containerURL = containerURL
        self.byteCount = byteCount
        self.sha256 = sha256
        self.markerByteCount = markerByteCount
        self.markerSHA256 = markerSHA256
    }
}

public protocol WindowsSetupMediaBindingBuilding: Sendable {
    func build(
        sourceRoot: URL,
        qualification: WindowsMediaQualification,
        identity: UUID
    ) async throws -> WindowsSetupMediaBindingArtifact

    func remove(_ artifact: WindowsSetupMediaBindingArtifact) throws
    func cleanOrphans() throws
}

/// Builds the local, path-preserving media namespace required by Windows
/// Setup while keeping the deployable install image exclusively on the
/// protected SMB capability. The resulting ISO contains the qualified media
/// layout but deliberately excludes every deployable/boot WIM. A tiny invalid
/// `install.wim` marker lets Setup bind the independent media root; if the
/// explicit protected `/InstallFrom` path is ever lost, the marker fails
/// closed instead of becoming an alternate installation image.
public struct SystemWindowsSetupMediaBindingBuilder: WindowsSetupMediaBindingBuilding {
    // Stock wimboot injects ordinary initrd files into the boot WIM at
    // `\\Windows\\System32`, but deliberately excludes names ending in
    // `.wim`. Keep the transport name as a real ISO name so WinPE exposes the
    // sealed container at `X:\\Windows\\System32\\pxease-media.iso`.
    public static let virtualFilename = "pxease-media.iso"
    public static let markerRelativePath = "sources/install.wim"
    public static let maximumContainerByteCount: Int64 = 1_024 * 1_024 * 1_024

    public static let markerData = Data(
        "PXEase Windows Setup media-root binding marker v1\r\n"
            .appending("This is intentionally not a deployable Windows image.\r\n")
            .utf8
    )

    public static var markerSHA256: String {
        SHA256.hash(data: markerData).map { String(format: "%02x", $0) }.joined()
    }

    private static let maximumEntryCount = 4_096
    // The exact retained LTSC media includes the signed NetFx3 on-demand CAB
    // at 71,321,276 bytes. Keep a bounded per-file ceiling above that known
    // component while the independent 1 GiB aggregate limit remains in force.
    private static let maximumSourceFileByteCount: Int64 = 128 * 1_024 * 1_024
    private static let includedDirectories = Set(["boot", "efi", "sources"])
    private static let excludedRelativePaths = Set([
        "sources/boot.wim",
        "sources/install.wim",
        "sources/install.esd",
    ])

    private let bindingRoot: URL
    private let runner: any CommandRunning
    private let hdiutilURL: URL

    public init(
        stateRoot: URL,
        runner: any CommandRunning = FoundationCommandRunner(),
        hdiutilURL: URL = URL(fileURLWithPath: "/usr/bin/hdiutil")
    ) {
        bindingRoot = stateRoot.standardizedFileURL
            .appendingPathComponent("windows-media-bindings", isDirectory: true)
        self.runner = runner
        self.hdiutilURL = hdiutilURL
    }

    public func build(
        sourceRoot: URL,
        qualification: WindowsMediaQualification,
        identity: UUID
    ) async throws -> WindowsSetupMediaBindingArtifact {
        try qualification.validateMountedLayout(at: sourceRoot)
        guard identity != UUID(uuidString: "00000000-0000-0000-0000-000000000000") else {
            throw ServiceError.invalidConfiguration("The Windows media binding has no session identity.")
        }
        try createPrivateDirectoryIfNeeded(bindingRoot)
        let artifactRoot = bindingRoot.appendingPathComponent(identity.uuidString, isDirectory: true)
        guard !FileManager.default.fileExists(atPath: artifactRoot.path) else {
            throw ServiceError.invalidConfiguration("The Windows media binding identity is already present.")
        }
        try FileManager.default.createDirectory(
            at: artifactRoot,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        var keepArtifact = false
        defer {
            if !keepArtifact {
                try? makeRemovableAndDelete(artifactRoot)
            }
        }

        let stage = artifactRoot.appendingPathComponent("stage", isDirectory: true)
        try FileManager.default.createDirectory(
            at: stage,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        try copyQualifiedLayout(from: sourceRoot.standardizedFileURL, to: stage)

        let marker = stage.appendingPathComponent(Self.markerRelativePath)
        guard !FileManager.default.fileExists(atPath: marker.path) else {
            throw ServiceError.invalidConfiguration("The Windows media binding retained a deployable install image.")
        }
        try Self.markerData.write(to: marker, options: .withoutOverwriting)
        guard chmod(marker.path, 0o600) == 0 else {
            throw posixFailure("seal the Windows media marker", code: errno)
        }

        try verifySetupHostIdentity(in: stage, qualification: qualification)
        let container = artifactRoot.appendingPathComponent("pxease-media.iso")
        let result = try await runner.run(
            executable: hdiutilURL,
            arguments: [
                "makehybrid",
                "-quiet",
                "-iso",
                "-joliet",
                "-default-volume-name",
                "PXEASE_BINDING",
                "-o",
                container.path,
                stage.path,
            ],
            timeout: .seconds(180)
        )
        guard result.status == 0 else {
            throw ServiceError.commandFailed(
                executable: hdiutilURL.path,
                status: result.status,
                message: result.errorString
            )
        }
        try makeRemovableAndDelete(stage)

        var metadata = stat()
        guard lstat(container.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_nlink == 1,
              metadata.st_uid == geteuid(),
              metadata.st_size >= 34 * 1_024,
              metadata.st_size <= Self.maximumContainerByteCount,
              metadata.st_size % 2_048 == 0 else {
            throw ServiceError.invalidConfiguration("The Windows media binding container is malformed or out of bounds.")
        }
        guard chmod(container.path, 0o400) == 0,
              chmod(artifactRoot.path, 0o500) == 0 else {
            throw posixFailure("seal the Windows media binding", code: errno)
        }
        let artifact = WindowsSetupMediaBindingArtifact(
            containerURL: container,
            byteCount: Int64(metadata.st_size),
            sha256: try bootPublicationSHA256(of: container),
            markerByteCount: Int64(Self.markerData.count),
            markerSHA256: Self.markerSHA256
        )
        try validate(artifact)
        keepArtifact = true
        return artifact
    }

    public func remove(_ artifact: WindowsSetupMediaBindingArtifact) throws {
        try validate(artifact)
        try makeRemovableAndDelete(artifact.containerURL.deletingLastPathComponent())
    }

    public func cleanOrphans() throws {
        guard FileManager.default.fileExists(atPath: bindingRoot.path) else { return }
        try validatePrivateDirectory(bindingRoot)
        let entries = try FileManager.default.contentsOfDirectory(
            at: bindingRoot,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        guard entries.count <= 128 else {
            throw ServiceError.invalidConfiguration("The Windows media-binding recovery set is out of bounds.")
        }
        for entry in entries {
            guard UUID(uuidString: entry.lastPathComponent)?.uuidString == entry.lastPathComponent else {
                throw ServiceError.invalidConfiguration("The Windows media-binding root contains an unknown entry.")
            }
            try makeRemovableAndDelete(entry)
        }
    }

    private func copyQualifiedLayout(from sourceRoot: URL, to stage: URL) throws {
        var rootMetadata = stat()
        guard lstat(sourceRoot.path, &rootMetadata) == 0,
              rootMetadata.st_mode & S_IFMT == S_IFDIR else {
            throw ServiceError.invalidConfiguration("The qualified Windows media root is unavailable.")
        }

        var entryCount = 0
        var byteCount: Int64 = 0
        let rootEntries = try FileManager.default.contentsOfDirectory(
            at: sourceRoot,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        for source in rootEntries.sorted(by: { $0.lastPathComponent.lowercased() < $1.lastPathComponent.lowercased() }) {
            var metadata = stat()
            guard lstat(source.path, &metadata) == 0 else {
                throw posixFailure("inspect qualified Windows media", code: errno)
            }
            let name = source.lastPathComponent
            switch metadata.st_mode & S_IFMT {
            case S_IFDIR:
                guard Self.includedDirectories.contains(name.lowercased()) else { continue }
                let destination = stage.appendingPathComponent(name, isDirectory: true)
                try createPrivateDirectoryIfNeeded(destination)
                try copyDirectory(
                    source,
                    to: destination,
                    relativeRoot: name,
                    entryCount: &entryCount,
                    byteCount: &byteCount
                )
            case S_IFREG:
                try copyRegularFile(
                    source,
                    to: stage.appendingPathComponent(name),
                    relativePath: name,
                    metadata: metadata,
                    entryCount: &entryCount,
                    byteCount: &byteCount
                )
            default:
                throw ServiceError.invalidConfiguration("Qualified Windows media contains an unsupported root entry.")
            }
        }
        guard Self.includedDirectories.allSatisfy({ required in
            rootEntries.contains(where: { $0.lastPathComponent.lowercased() == required })
        }) else {
            throw ServiceError.invalidConfiguration("The Windows media binding is missing Boot, Efi, or Sources.")
        }
    }

    private func copyDirectory(
        _ source: URL,
        to destination: URL,
        relativeRoot: String,
        entryCount: inout Int,
        byteCount: inout Int64
    ) throws {
        let entries = try FileManager.default.contentsOfDirectory(
            at: source,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        for child in entries.sorted(by: { $0.lastPathComponent.lowercased() < $1.lastPathComponent.lowercased() }) {
            var metadata = stat()
            guard lstat(child.path, &metadata) == 0 else {
                throw posixFailure("inspect a Windows media-layout entry", code: errno)
            }
            let relativePath = "\(relativeRoot)/\(child.lastPathComponent)"
            let target = destination.appendingPathComponent(child.lastPathComponent)
            switch metadata.st_mode & S_IFMT {
            case S_IFDIR:
                entryCount += 1
                guard entryCount <= Self.maximumEntryCount else {
                    throw ServiceError.invalidConfiguration("The Windows media binding exceeds its entry bound.")
                }
                try createPrivateDirectoryIfNeeded(target)
                try copyDirectory(
                    child,
                    to: target,
                    relativeRoot: relativePath,
                    entryCount: &entryCount,
                    byteCount: &byteCount
                )
            case S_IFREG:
                try copyRegularFile(
                    child,
                    to: target,
                    relativePath: relativePath,
                    metadata: metadata,
                    entryCount: &entryCount,
                    byteCount: &byteCount
                )
            default:
                throw ServiceError.invalidConfiguration("The Windows media binding rejects links and special files.")
            }
        }
    }

    private func copyRegularFile(
        _ source: URL,
        to destination: URL,
        relativePath: String,
        metadata: stat,
        entryCount: inout Int,
        byteCount: inout Int64
    ) throws {
        let normalized = relativePath.replacingOccurrences(of: "\\", with: "/").lowercased()
        if Self.excludedRelativePaths.contains(normalized)
            || (normalized.hasPrefix("sources/install") && normalized.hasSuffix(".swm")) {
            return
        }
        guard metadata.st_nlink == 1,
              metadata.st_size >= 0,
              metadata.st_size <= Self.maximumSourceFileByteCount else {
            throw ServiceError.invalidConfiguration("A Windows media-layout file is unsafe or out of bounds.")
        }
        entryCount += 1
        byteCount = try checkedAdd(byteCount, Int64(metadata.st_size))
        guard entryCount <= Self.maximumEntryCount,
              byteCount <= Self.maximumContainerByteCount else {
            throw ServiceError.invalidConfiguration("The Windows media binding exceeds its size or entry bound.")
        }
        try FileManager.default.copyItem(at: source, to: destination)
        guard chmod(destination.path, 0o600) == 0 else {
            throw posixFailure("set private Windows media-layout permissions", code: errno)
        }
        var sourceAfter = stat()
        var destinationMetadata = stat()
        guard lstat(source.path, &sourceAfter) == 0,
              lstat(destination.path, &destinationMetadata) == 0,
              sourceAfter.st_dev == metadata.st_dev,
              sourceAfter.st_ino == metadata.st_ino,
              sourceAfter.st_size == metadata.st_size,
              destinationMetadata.st_mode & S_IFMT == S_IFREG,
              destinationMetadata.st_nlink == 1,
              destinationMetadata.st_size == metadata.st_size else {
            throw ServiceError.invalidConfiguration("A Windows media-layout file changed while it was copied.")
        }
    }

    private func verifySetupHostIdentity(
        in stage: URL,
        qualification: WindowsMediaQualification
    ) throws {
        guard let requirement = qualification.requiredFiles.first(where: {
            $0.relativePath.lowercased() == "sources/setuphost.exe"
        }), let expectedSHA256 = requirement.sha256 else {
            throw ServiceError.invalidConfiguration("The Windows qualification does not bind SetupHost.exe.")
        }
        let setupHost = stage.appendingPathComponent("sources/setuphost.exe")
        var metadata = stat()
        guard lstat(setupHost.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_nlink == 1,
              metadata.st_size == requirement.byteCount,
              try bootPublicationSHA256(of: setupHost) == expectedSHA256 else {
            throw ServiceError.invalidConfiguration("The local Windows Setup host does not match its qualified identity.")
        }
    }

    private func validate(_ artifact: WindowsSetupMediaBindingArtifact) throws {
        let container = artifact.containerURL.standardizedFileURL
        let parent = container.deletingLastPathComponent()
        guard container.lastPathComponent == "pxease-media.iso",
              parent.deletingLastPathComponent() == bindingRoot,
              UUID(uuidString: parent.lastPathComponent)?.uuidString == parent.lastPathComponent,
              artifact.byteCount >= 34 * 1_024,
              artifact.byteCount <= Self.maximumContainerByteCount,
              artifact.byteCount % 2_048 == 0,
              artifact.sha256.count == 64,
              artifact.sha256.allSatisfy({ $0.isHexDigit && !$0.isUppercase }),
              artifact.markerByteCount == Int64(Self.markerData.count),
              artifact.markerSHA256 == Self.markerSHA256 else {
            throw ServiceError.invalidConfiguration("The Windows media binding artifact is not canonical.")
        }
    }

    private func createPrivateDirectoryIfNeeded(_ url: URL) throws {
        if !FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.createDirectory(
                at: url,
                withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700]
            )
        }
        try validatePrivateDirectory(url)
    }

    private func validatePrivateDirectory(_ url: URL) throws {
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == geteuid(),
              metadata.st_mode & mode_t(0o022) == 0 else {
            throw ServiceError.invalidConfiguration("The Windows media-binding directory is not owner-controlled.")
        }
    }

    private func makeRemovableAndDelete(_ url: URL) throws {
        guard url.standardizedFileURL.path.hasPrefix(bindingRoot.path + "/") else {
            throw ServiceError.unsafePath("The Windows media-binding cleanup target escaped its root.")
        }
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
            let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil)
            while let child = enumerator?.nextObject() as? URL {
                try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: child.path)
            }
            try FileManager.default.removeItem(at: url)
        }
    }

    private func checkedAdd(_ lhs: Int64, _ rhs: Int64) throws -> Int64 {
        let (value, overflow) = lhs.addingReportingOverflow(rhs)
        guard !overflow else {
            throw ServiceError.invalidConfiguration("The Windows media binding byte count overflowed.")
        }
        return value
    }
}
