import CryptoKit
import Darwin
import Foundation
import PXECore

public struct BootPublication: Sendable, Equatable {
    public let generationID: UUID
    public let previousGenerationID: UUID?
    public let catalogRevision: UInt64
    public let endpoint: PXECore.HTTPServerEndpoint
    public let generationURL: URL

    init(
        generationID: UUID,
        previousGenerationID: UUID?,
        catalogRevision: UInt64,
        endpoint: PXECore.HTTPServerEndpoint,
        generationURL: URL
    ) {
        self.generationID = generationID
        self.previousGenerationID = previousGenerationID
        self.catalogRevision = catalogRevision
        self.endpoint = endpoint
        self.generationURL = generationURL
    }
}

enum BootPublicationFaultPoint: String, CaseIterable, Sendable {
    case afterStaging
    case beforeValidation
    case afterValidation
    case beforeActivation
    case afterPreviousPointer
    case afterActivation
    case beforeCleanup
}

struct BootGenerationScript: Codable, Sendable, Equatable {
    let route: String
    let relativePath: String
    let byteCount: Int
    let sha256: String
}

struct BootGenerationAsset: Codable, Sendable, Equatable {
    let route: String
    let relativePath: String
    let byteCount: Int64
    let sha256: String
}

struct BootGenerationManifest: Codable, Sendable, Equatable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let generationID: UUID
    let createdAt: Date
    let catalogSchemaVersion: Int
    let catalogRevision: UInt64
    let endpoint: PXECore.HTTPServerEndpoint
    let imageIDs: [UUID]
    let scripts: [BootGenerationScript]
    let assets: [BootGenerationAsset]
}

struct BootPublicationPointerState: Sendable, Equatable {
    var active: UUID?
    var previous: UUID?
}

struct BootPublicationSnapshot: Sendable {
    let manifest: BootGenerationManifest
    let generationURL: URL
}

struct BootPublicationStore: Sendable {
    static let bootDirectoryName = "Boot"
    static let generationsDirectoryName = "Generations"
    static let activePointerName = "Active"
    static let previousPointerName = "Previous"
    static let manifestFilename = "manifest.json"

    let libraryRoot: URL
    let bootRoot: URL
    let generationsRoot: URL

    init(libraryRoot: URL) throws {
        guard libraryRoot.isFileURL, libraryRoot.path.hasPrefix("/") else {
            throw ServiceError.invalidConfiguration("Boot publication requires an absolute local library root.")
        }
        self.libraryRoot = libraryRoot.standardizedFileURL
        self.bootRoot = self.libraryRoot.appendingPathComponent(Self.bootDirectoryName, isDirectory: true)
        self.generationsRoot = self.bootRoot.appendingPathComponent(Self.generationsDirectoryName, isDirectory: true)
    }

    func prepareRoots() throws {
        try FileManager.default.createDirectory(at: libraryRoot, withIntermediateDirectories: true)
        try createOrValidateManagedDirectory(bootRoot, permissions: 0o755)
        try createOrValidateManagedDirectory(generationsRoot, permissions: 0o755)
    }

    func createStagingDirectory(generationID: UUID) throws -> URL {
        let stagingURL = generationsRoot.appendingPathComponent(
            ".staging-\(generationID.uuidString.lowercased())",
            isDirectory: true
        )
        guard mkdir(stagingURL.path, 0o700) == 0 else {
            throw posixFailure("create the boot-generation staging directory", code: errno)
        }
        return stagingURL
    }

    func generationURL(for generationID: UUID) -> URL {
        generationsRoot.appendingPathComponent(generationID.uuidString.lowercased(), isDirectory: true)
    }

    func commit(stagingURL: URL, generationID: UUID) throws -> URL {
        let destination = generationURL(for: generationID)
        guard rename(stagingURL.path, destination.path) == 0 else {
            throw posixFailure("commit the immutable boot generation", code: errno)
        }
        try synchronizeDirectory(at: generationsRoot)
        return destination
    }

    func pointerState() throws -> BootPublicationPointerState {
        BootPublicationPointerState(
            active: try pointerGenerationID(named: Self.activePointerName),
            previous: try pointerGenerationID(named: Self.previousPointerName)
        )
    }

    func pointerGenerationID(named name: String) throws -> UUID? {
        let pointerURL = bootRoot.appendingPathComponent(name)
        var metadata = stat()
        if lstat(pointerURL.path, &metadata) != 0 {
            if errno == ENOENT { return nil }
            throw posixFailure("inspect the \(name) boot-generation pointer", code: errno)
        }
        guard metadata.st_mode & S_IFMT == S_IFLNK else {
            throw ServiceError.invalidConfiguration("The \(name) boot-generation pointer is not a symbolic link.")
        }
        let destination = try FileManager.default.destinationOfSymbolicLink(atPath: pointerURL.path)
        let components = destination.split(separator: "/").map(String.init)
        guard components.count == 2,
              components[0] == Self.generationsDirectoryName,
              let generationID = UUID(uuidString: components[1]),
              try isManagedGenerationDirectory(generationURL(for: generationID)) else {
            throw ServiceError.invalidConfiguration("The \(name) boot-generation pointer has an invalid target.")
        }
        return generationID
    }

    func replacePointer(named name: String, with generationID: UUID?) throws {
        let bootDescriptor = open(bootRoot.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard bootDescriptor >= 0 else {
            throw posixFailure("open the boot publication directory", code: errno)
        }
        defer { close(bootDescriptor) }

        if let generationID {
            guard try isManagedGenerationDirectory(generationURL(for: generationID)) else {
                throw ServiceError.invalidConfiguration("The requested boot generation does not exist.")
            }
            let temporaryName = ".\(name).\(UUID().uuidString).tmp"
            let target = "\(Self.generationsDirectoryName)/\(generationID.uuidString.lowercased())"
            guard symlinkat(target, bootDescriptor, temporaryName) == 0 else {
                throw posixFailure("create the temporary \(name) boot-generation pointer", code: errno)
            }
            var temporaryExists = true
            defer {
                if temporaryExists { unlinkat(bootDescriptor, temporaryName, 0) }
            }
            guard renameat(bootDescriptor, temporaryName, bootDescriptor, name) == 0 else {
                throw posixFailure("atomically replace the \(name) boot-generation pointer", code: errno)
            }
            temporaryExists = false
        } else if unlinkat(bootDescriptor, name, 0) != 0, errno != ENOENT {
            throw posixFailure("remove the \(name) boot-generation pointer", code: errno)
        }
        try synchronizeDescriptor(bootDescriptor, full: false)
    }

    func restorePointers(_ state: BootPublicationPointerState) throws {
        try replacePointer(named: Self.activePointerName, with: state.active)
        try replacePointer(named: Self.previousPointerName, with: state.previous)
    }

    func activeSnapshot() throws -> BootPublicationSnapshot {
        guard let generationID = try pointerGenerationID(named: Self.activePointerName) else {
            throw ServiceError.invalidConfiguration("No active boot generation has been published.")
        }
        let generationURL = generationURL(for: generationID)
        let manifest = try loadManifest(from: generationURL)
        guard manifest.generationID == generationID else {
            throw ServiceError.invalidConfiguration("The active boot-generation manifest has the wrong identity.")
        }
        return BootPublicationSnapshot(manifest: manifest, generationURL: generationURL)
    }

    func snapshot(for generationID: UUID) throws -> BootPublicationSnapshot {
        let generationURL = generationURL(for: generationID)
        let manifest = try loadManifest(from: generationURL)
        guard manifest.generationID == generationID else {
            throw ServiceError.invalidConfiguration("The boot-generation manifest has the wrong identity.")
        }
        return BootPublicationSnapshot(manifest: manifest, generationURL: generationURL)
    }

    func resolveActiveRoute(_ route: String) throws -> URL {
        let snapshot = try activeSnapshot()
        if let script = snapshot.manifest.scripts.first(where: { $0.route == route }) {
            let scriptURL = try SafeAssetResolver(root: snapshot.generationURL)
                .resolve(relativePath: script.relativePath)
            try validateRegularFile(
                scriptURL,
                expectedPermissions: 0o444,
                expectedByteCount: Int64(script.byteCount),
                expectedOwner: geteuid()
            )
            return scriptURL.standardizedFileURL
        }
        if let asset = snapshot.manifest.assets.first(where: { $0.route == route }) {
            let resolved = try SafeAssetResolver(root: libraryRoot).resolve(relativePath: asset.relativePath)
            try validateRegularFile(
                resolved,
                expectedPermissions: nil,
                expectedByteCount: asset.byteCount,
                expectedOwner: geteuid()
            )
            return resolved.standardizedFileURL
        }
        throw ServiceError.unsafePath("The requested route is not present in the active boot generation.")
    }

    func loadManifest(from generationURL: URL) throws -> BootGenerationManifest {
        let manifestURL = generationURL.appendingPathComponent(Self.manifestFilename)
        try validateRegularFile(
            manifestURL,
            expectedPermissions: 0o444,
            expectedByteCount: nil,
            expectedOwner: geteuid()
        )
        let attributes = try FileManager.default.attributesOfItem(atPath: manifestURL.path)
        guard let size = attributes[.size] as? NSNumber, size.intValue <= 4 * 1_024 * 1_024 else {
            throw ServiceError.invalidConfiguration("The boot-generation manifest is unexpectedly large.")
        }
        let manifest = try JSONDecoder().decode(BootGenerationManifest.self, from: Data(contentsOf: manifestURL))
        guard manifest.schemaVersion == BootGenerationManifest.currentSchemaVersion else {
            throw ServiceError.invalidConfiguration("The boot-generation manifest schema is unsupported.")
        }
        return manifest
    }

    func removeGeneration(at generationURL: URL) throws {
        guard generationURL.deletingLastPathComponent().standardizedFileURL == generationsRoot.standardizedFileURL else {
            throw ServiceError.unsafePath("Refusing to remove a boot generation outside the managed generation root.")
        }
        guard FileManager.default.fileExists(atPath: generationURL.path) else { return }
        try makeTreeRemovable(generationURL)
        try FileManager.default.removeItem(at: generationURL)
        try synchronizeDirectory(at: generationsRoot)
    }

    func removeStagingDirectory(at stagingURL: URL) throws {
        guard stagingURL.deletingLastPathComponent().standardizedFileURL == generationsRoot.standardizedFileURL,
              stagingURL.lastPathComponent.hasPrefix(".staging-") else {
            throw ServiceError.unsafePath("Refusing to remove an unknown publication staging directory.")
        }
        guard FileManager.default.fileExists(atPath: stagingURL.path) else { return }
        try makeTreeRemovable(stagingURL)
        try FileManager.default.removeItem(at: stagingURL)
        try synchronizeDirectory(at: generationsRoot)
    }

    func cleanupGenerations(keeping generationIDs: Set<UUID>) throws {
        let contents = try FileManager.default.contentsOfDirectory(
            at: generationsRoot,
            includingPropertiesForKeys: nil,
            options: []
        )
        for url in contents {
            guard let generationID = UUID(uuidString: url.lastPathComponent),
                  !generationIDs.contains(generationID) else { continue }
            try removeGeneration(at: url)
        }
    }

    func synchronizeGeneration(at generationURL: URL) throws {
        let enumerator = FileManager.default.enumerator(
            at: generationURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey],
            options: []
        )
        var directories = [generationURL]
        while let url = enumerator?.nextObject() as? URL {
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0 else {
                throw posixFailure("inspect the staged boot generation", code: errno)
            }
            switch metadata.st_mode & S_IFMT {
            case S_IFREG:
                let descriptor = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
                guard descriptor >= 0 else {
                    throw posixFailure("open a staged boot-generation file", code: errno)
                }
                do {
                    try synchronizeDescriptor(descriptor, full: true)
                    guard close(descriptor) == 0 else {
                        throw posixFailure("close a staged boot-generation file", code: errno)
                    }
                } catch {
                    close(descriptor)
                    throw error
                }
            case S_IFDIR:
                directories.append(url)
            default:
                throw ServiceError.invalidConfiguration("The staged boot generation contains a non-regular entry.")
            }
        }
        for directory in directories.sorted(by: { $0.pathComponents.count > $1.pathComponents.count }) {
            try synchronizeDirectory(at: directory)
        }
    }

    private func createOrValidateManagedDirectory(_ url: URL, permissions: mode_t) throws {
        var metadata = stat()
        if lstat(url.path, &metadata) != 0 {
            guard errno == ENOENT else {
                throw posixFailure("inspect a boot publication directory", code: errno)
            }
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            guard chmod(url.path, permissions) == 0 else {
                throw posixFailure("set boot publication directory permissions", code: errno)
            }
            try synchronizeDirectory(at: url.deletingLastPathComponent())
            guard lstat(url.path, &metadata) == 0 else {
                throw posixFailure("inspect a created boot publication directory", code: errno)
            }
        }
        guard metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == geteuid(),
              metadata.st_mode & mode_t(0o7777) == permissions else {
            throw ServiceError.invalidConfiguration(
                "Boot publication directories must be owner-controlled directories with \(String(permissions, radix: 8)) permissions."
            )
        }
    }

    private func isManagedGenerationDirectory(_ url: URL) throws -> Bool {
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0 else {
            if errno == ENOENT { return false }
            throw posixFailure("inspect a boot generation", code: errno)
        }
        return metadata.st_mode & S_IFMT == S_IFDIR
            && metadata.st_uid == geteuid()
            && metadata.st_mode & mode_t(0o7777) == 0o555
    }

    private func makeTreeRemovable(_ root: URL) throws {
        let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: []
        )
        var directories = [root]
        while let url = enumerator?.nextObject() as? URL {
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0 else { continue }
            if metadata.st_mode & S_IFMT == S_IFDIR {
                directories.append(url)
            } else if metadata.st_mode & S_IFMT == S_IFREG {
                guard chmod(url.path, 0o600) == 0 else {
                    throw posixFailure("make a boot-generation file removable", code: errno)
                }
            }
        }
        for directory in directories.sorted(by: { $0.pathComponents.count > $1.pathComponents.count }) {
            guard chmod(directory.path, 0o700) == 0 else {
                throw posixFailure("make a boot-generation directory removable", code: errno)
            }
        }
    }
}

func bootPublicationSHA256(of url: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var hasher = SHA256()
    while let data = try handle.read(upToCount: 4 * 1_024 * 1_024), !data.isEmpty {
        hasher.update(data: data)
    }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
}

func validateRegularFile(
    _ url: URL,
    expectedPermissions: mode_t?,
    expectedByteCount: Int64?,
    expectedOwner: uid_t
) throws {
    var metadata = stat()
    guard lstat(url.path, &metadata) == 0 else {
        throw posixFailure("inspect a published boot file", code: errno)
    }
    guard metadata.st_mode & S_IFMT == S_IFREG,
          metadata.st_uid == expectedOwner,
          metadata.st_nlink == 1,
          metadata.st_mode & mode_t(0o022) == 0 else {
        throw ServiceError.invalidConfiguration(
            "Published boot files must be single owner-controlled regular files that are not group- or world-writable."
        )
    }
    if let expectedPermissions,
       metadata.st_mode & mode_t(0o7777) != expectedPermissions {
        throw ServiceError.invalidConfiguration(
            "Published boot-generation files do not have the required immutable permissions."
        )
    }
    if let expectedByteCount, metadata.st_size != expectedByteCount {
        throw ServiceError.invalidConfiguration("A published boot file has changed size.")
    }
}

func synchronizeDirectory(at url: URL) throws {
    let descriptor = open(url.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
    guard descriptor >= 0 else {
        throw posixFailure("open a boot publication directory for synchronization", code: errno)
    }
    defer { close(descriptor) }
    try synchronizeDescriptor(descriptor, full: false)
}

func synchronizeDescriptor(_ descriptor: Int32, full: Bool) throws {
    if full {
        if fcntl(descriptor, F_FULLFSYNC) == 0 { return }
        let fullSyncError = errno
        if fullSyncError != ENOTSUP && fullSyncError != EINVAL {
            throw posixFailure("fully synchronize boot publication state", code: fullSyncError)
        }
    }
    guard fsync(descriptor) == 0 else {
        throw posixFailure("synchronize boot publication state", code: errno)
    }
}

func posixFailure(_ action: String, code: Int32) -> ServiceError {
    ServiceError.invalidConfiguration("Could not \(action): \(String(cString: strerror(code))).")
}
