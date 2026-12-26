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
    /// True only after the active and retained Previous generation passed the
    /// supported immutable-schema validation that proves every routed payload lives under its
    /// immutable generation root.
    public let payloadsAreSelfContained: Bool

    init(
        generationID: UUID,
        previousGenerationID: UUID?,
        catalogRevision: UInt64,
        endpoint: PXECore.HTTPServerEndpoint,
        generationURL: URL,
        payloadsAreSelfContained: Bool = true
    ) {
        self.generationID = generationID
        self.previousGenerationID = previousGenerationID
        self.catalogRevision = catalogRevision
        self.endpoint = endpoint
        self.generationURL = generationURL
        self.payloadsAreSelfContained = payloadsAreSelfContained
    }
}

public struct PreparedBootSelection: Sendable, Equatable {
    public let generationID: UUID
    public let profileID: UUID
    public let imageID: UUID
    public let scriptRoute: String
    public let preparedPayloadSHA256: String
    public let reusedPreparedGeneration: Bool

    init(
        generationID: UUID,
        profileID: UUID,
        imageID: UUID,
        scriptRoute: String,
        preparedPayloadSHA256: String,
        reusedPreparedGeneration: Bool
    ) {
        self.generationID = generationID
        self.profileID = profileID
        self.imageID = imageID
        self.scriptRoute = scriptRoute
        self.preparedPayloadSHA256 = preparedPayloadSHA256
        self.reusedPreparedGeneration = reusedPreparedGeneration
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

struct BootGenerationMenuEntry: Codable, Sendable, Equatable {
    let id: String
    let profileID: UUID?
    let imageID: UUID?
    let title: String
    let allowedFirmware: [PXECore.FirmwareMode]
    let scriptPath: PXECore.ManagedRelativePath

    init(
        entry: PXECore.IPXEMenuEntry,
        profileID: UUID? = nil,
        imageID: UUID? = nil
    ) {
        id = entry.id
        self.profileID = profileID
        self.imageID = imageID
        title = entry.title
        allowedFirmware = entry.allowedFirmware
        scriptPath = entry.scriptPath
    }
}

enum BootGenerationKind: String, Codable, Sendable, Equatable {
    case normal
    case qualificationCapture
    case catalogue
    case onDemandSelection
}

struct BootGenerationManifest: Codable, Sendable, Equatable {
    static let currentSchemaVersion = 6
    static let supportedSchemaVersions: Set<Int> = [2, 3, 4, 5, 6]

    let schemaVersion: Int
    let generationID: UUID
    let operationID: UUID?
    let createdAt: Date
    let catalogSchemaVersion: Int
    let catalogRevision: UInt64
    let catalogSHA256: String
    let endpoint: PXECore.HTTPServerEndpoint
    let imageIDs: [UUID]
    /// Nil identifies a legacy image-derived generation. An empty array is a
    /// profile-authored generation with an intentionally empty client menu.
    let profileIDs: [UUID]?
    /// Immutable menu metadata generated from the exact entries rendered into
    /// `menu.ipxe`. This is present on schema-v3 and later generations;
    /// retained schema-v2 generations remain readable but intentionally report
    /// no menu metadata rather than reconstructing it from mutable catalog state.
    let menuEntries: [BootGenerationMenuEntry]?
    let menuDefaultEntryID: String?
    let menuTimeoutMilliseconds: Int?
    /// Present on schema-v4 generations. Capture and normal publication are
    /// distinct immutable artifacts; a capture menu never carries durable
    /// campaign admissions.
    let publicationKind: BootGenerationKind?
    /// Exact profile IDs for which helper campaign admission was required when
    /// this schema-v4 generation was built.
    let qualificationRequiredProfileIDs: [UUID]?
    /// Route-level helper admissions for normal publication. Nil identifies a
    /// retained schema-v2/v3 generation, not an inferred admission set.
    let qualificationAdmissions: [PXECore.QualificationPublicationAdmission]?
    /// Present on schema-v5 catalogue generations. PXECore owns the sole
    /// generation-bound selection capability and status contract.
    let catalogueSnapshot: PXECore.BootCatalogueSnapshot?
    /// Only an explicitly selected, unqualified Windows capture may carry
    /// this binding. Schema 6 prevents older readers ignoring its authority.
    var windowsServicingDerivative: WindowsServicingQualificationDerivativeBinding? = nil
    let scripts: [BootGenerationScript]
    let assets: [BootGenerationAsset]

    func requireReaderSupport(_ versions: Set<Int>) throws {
        guard versions.contains(schemaVersion),
              windowsServicingDerivative == nil || schemaVersion >= 6 else {
            throw ServiceError.invalidConfiguration("The boot-generation schema is unsupported by this reader.")
        }
    }
}

struct BootPublicationPointerState: Sendable, Equatable {
    var active: UUID?
    var previous: UUID?
}

struct BootPublicationSnapshot: Sendable {
    let manifest: BootGenerationManifest
    let generationURL: URL
}

struct BootCatalogueSelectionRoute: Sendable {
    let generationID: UUID
    let endpoint: PXECore.HTTPServerEndpoint
    let entry: PXECore.BootCatalogueEntry
    let token: String
}

struct BootPublicationStore: Sendable {
    static let bootDirectoryName = "Boot"
    static let generationsDirectoryName = "Generations"
    static let activePointerName = "Active"
    static let previousPointerName = "Previous"
    static let manifestFilename = "manifest.json"
    static let manifestDigestFilename = "manifest.sha256"
    static let publicationLockFilename = ".publication.lock"

    let libraryRoot: URL
    let bootRoot: URL
    let generationsRoot: URL
    let trustedOwnerUserID: uid_t
    let trustedReaderGroupID: gid_t

    init(
        libraryRoot: URL,
        trustedOwnerUserID: uid_t? = nil,
        trustedReaderGroupID: gid_t? = nil
    ) throws {
        guard libraryRoot.isFileURL, libraryRoot.path.hasPrefix("/") else {
            throw ServiceError.invalidConfiguration("Boot publication requires an absolute local library root.")
        }
        self.libraryRoot = libraryRoot.standardizedFileURL
        self.bootRoot = self.libraryRoot.appendingPathComponent(Self.bootDirectoryName, isDirectory: true)
        self.generationsRoot = self.bootRoot.appendingPathComponent(Self.generationsDirectoryName, isDirectory: true)
        var metadata = stat()
        let rootExists: Bool
        if lstat(self.libraryRoot.path, &metadata) == 0 {
            rootExists = true
            guard metadata.st_mode & S_IFMT == S_IFDIR,
                  metadata.st_mode & mode_t(0o022) == 0 else {
                throw ServiceError.invalidConfiguration(
                    "The managed library root must be a non-symlink owner-controlled directory."
                )
            }
        } else if errno == ENOENT {
            rootExists = false
        } else {
            throw posixFailure("inspect the managed library owner", code: errno)
        }
        if let trustedOwnerUserID {
            if rootExists, metadata.st_uid != trustedOwnerUserID {
                throw ServiceError.invalidConfiguration(
                    "The configured boot publisher UID does not own the managed library."
                )
            }
            self.trustedOwnerUserID = trustedOwnerUserID
        } else {
            if rootExists {
                self.trustedOwnerUserID = metadata.st_uid
            } else {
                self.trustedOwnerUserID = geteuid()
            }
        }
        if let trustedReaderGroupID {
            if rootExists, metadata.st_gid != trustedReaderGroupID {
                throw ServiceError.invalidConfiguration(
                    "The configured boot reader GID does not match the managed library."
                )
            }
            self.trustedReaderGroupID = trustedReaderGroupID
        } else {
            self.trustedReaderGroupID = rootExists ? metadata.st_gid : getegid()
        }
    }

    func prepareRoots() throws {
        try FileManager.default.createDirectory(at: libraryRoot, withIntermediateDirectories: true)
        // The data-plane account needs search access for the known Active path,
        // but it must not be able to enumerate publication metadata or UUIDs.
        try createOrValidateManagedDirectory(bootRoot, permissions: 0o710)
        try createOrValidateManagedDirectory(generationsRoot, permissions: 0o710)
    }

    func acquireExclusivePublicationLock() throws -> BootPublicationLock {
        let lockURL = bootRoot.appendingPathComponent(Self.publicationLockFilename)
        let descriptor = open(
            lockURL.path,
            O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW,
            mode_t(0o600)
        )
        guard descriptor >= 0 else {
            throw posixFailure("open the boot publication lock", code: errno)
        }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0 else {
            let code = errno
            close(descriptor)
            throw posixFailure("inspect the boot publication lock", code: code)
        }
        guard metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == trustedOwnerUserID,
              metadata.st_nlink == 1,
              metadata.st_mode & mode_t(0o7777) == 0o600 else {
            close(descriptor)
            throw ServiceError.invalidConfiguration("The boot publication lock is unsafe.")
        }
        do {
            try rejectExtendedAccessControlList(descriptor: descriptor, url: lockURL)
        } catch {
            close(descriptor)
            throw error
        }
        guard flock(descriptor, LOCK_EX) == 0 else {
            let code = errno
            close(descriptor)
            throw posixFailure("acquire the boot publication lock", code: code)
        }
        return BootPublicationLock(descriptor: descriptor)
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

    /// Grants path search only to Active and explicitly exposed immutable
    /// generations. Retained rollback generations are normalized but remain
    /// owner-only; opaque on-demand selections must be named in `exposing`.
    func restrictDataPlaneAccess(
        to activeGenerationID: UUID?,
        retaining retainedGenerationIDs: Set<UUID> = [],
        exposing exposedGenerationIDs: Set<UUID> = []
    ) throws {
        let contents = try FileManager.default.contentsOfDirectory(
            at: generationsRoot,
            includingPropertiesForKeys: nil,
            options: []
        )
        for url in contents {
            guard let generationID = UUID(uuidString: url.lastPathComponent) else { continue }
            let isDataPlaneReadable = generationID == activeGenerationID
                || exposedGenerationIDs.contains(generationID)
            let requiredMode: mode_t = isDataPlaneReadable ? 0o550 : 0o500
            if generationID == activeGenerationID
                || retainedGenerationIDs.contains(generationID)
                || exposedGenerationIDs.contains(generationID) {
                try normalizeGenerationTree(at: url, rootMode: requiredMode)
            } else {
                try restrictUnreferencedGenerationRoot(at: url)
            }
        }
        try synchronizeDirectory(at: generationsRoot)
    }

    /// Opens the candidate root immediately before the Active pointer swap.
    /// The subsequent restriction pass closes every other generation root.
    func grantDataPlaneAccess(to generationID: UUID) throws {
        let url = generationURL(for: generationID)
        guard try isManagedGenerationDirectory(url) else {
            throw ServiceError.invalidConfiguration("The candidate boot generation is not managed safely.")
        }
        guard chmod(url.path, 0o550) == 0 else {
            throw posixFailure("grant Active boot-generation read access", code: errno)
        }
        try synchronizeDirectory(at: generationsRoot)
    }

    func requireDataPlaneAccess(to generationID: UUID) throws {
        var metadata = stat()
        let url = generationURL(for: generationID)
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == trustedOwnerUserID,
              metadata.st_gid == trustedReaderGroupID,
              metadata.st_mode & mode_t(0o7777) == 0o550 else {
            throw ServiceError.invalidConfiguration(
                "The Active boot generation is not the data-plane read capability."
            )
        }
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
        guard let generationID = try pointerGenerationID(named: Self.activePointerName) else {
            throw ServiceError.invalidConfiguration("No active boot generation has been published.")
        }
        try requireDataPlaneAccess(to: generationID)
        let snapshot = try snapshot(for: generationID)
        if let script = snapshot.manifest.scripts.first(where: { $0.route == route }) {
            let scriptURL = try SafeAssetResolver(root: snapshot.generationURL)
                .resolve(relativePath: script.relativePath)
            try validateRegularFile(
                scriptURL,
                expectedPermissions: 0o440,
                expectedByteCount: Int64(script.byteCount),
                expectedOwner: trustedOwnerUserID,
                expectedGroup: trustedReaderGroupID
            )
            guard try bootPublicationSHA256(of: scriptURL) == script.sha256 else {
                throw ServiceError.invalidConfiguration("A published boot script failed immutable digest validation.")
            }
            return scriptURL.standardizedFileURL
        }
        if let asset = snapshot.manifest.assets.first(where: { $0.route == route }) {
            let resolved = try SafeAssetResolver(root: snapshot.generationURL)
                .resolve(relativePath: asset.relativePath)
            try validateRegularFile(
                resolved,
                expectedPermissions: 0o440,
                expectedByteCount: asset.byteCount,
                expectedOwner: trustedOwnerUserID,
                expectedGroup: trustedReaderGroupID
            )
            guard try bootPublicationSHA256(of: resolved) == asset.sha256 else {
                throw ServiceError.invalidConfiguration("A published boot payload failed immutable digest validation.")
            }
            return resolved.standardizedFileURL
        }
        throw ServiceError.unsafePath("The requested route is not present in the active boot generation.")
    }

    /// Pins the exact generation-owned file descriptor that was validated.
    /// The HTTP worker can therefore stream the descriptor without reopening a
    /// path that may have changed after route authorization.
    func openActiveRoute(
        _ route: String,
        verificationCache: BootPublicationVerificationCache
    ) throws -> BootPublicationOpenFile {
        guard let generationID = try pointerGenerationID(named: Self.activePointerName) else {
            throw ServiceError.invalidConfiguration("No active boot generation has been published.")
        }
        try requireDataPlaneAccess(to: generationID)
        let manifestStamp = try manifestFileStamp(for: generationID)
        let snapshot = try verificationCache.snapshot(
            generationID: generationID,
            manifestStamp: manifestStamp
        ) {
            try self.snapshot(for: generationID)
        }
        let relativePath: String
        let expectedByteCount: Int64
        let expectedSHA256: String
        if let script = snapshot.manifest.scripts.first(where: { $0.route == route }) {
            relativePath = script.relativePath
            expectedByteCount = Int64(script.byteCount)
            expectedSHA256 = script.sha256
        } else if let asset = snapshot.manifest.assets.first(where: { $0.route == route }) {
            relativePath = asset.relativePath
            expectedByteCount = asset.byteCount
            expectedSHA256 = asset.sha256
        } else {
            throw ServiceError.unsafePath("The requested route is not present in the active boot generation.")
        }

        let descriptor = try openRegularFile(
            relativePath: relativePath,
            beneath: snapshot.generationURL,
            expectedByteCount: expectedByteCount,
            requiresDataPlaneAccess: true
        )
        do {
            let stamp = try BootPublicationFileStamp(descriptor: descriptor)
            let key = BootPublicationVerificationCache.Key(
                generationID: snapshot.manifest.generationID,
                relativePath: relativePath,
                expectedSHA256: expectedSHA256
            )
            if !verificationCache.contains(key, stamp: stamp) {
                // Full payload digests were proved before activation. Recheck
                // small files here, but never hash a multi-gigabyte ISO on a
                // NIO event loop. The sealed tree, trusted ownership, pinned
                // descriptor, and full metadata stamp protect large streams.
                if expectedByteCount <= 16 * 1_024 * 1_024,
                   try bootPublicationSHA256(descriptor: descriptor) != expectedSHA256 {
                    throw ServiceError.invalidConfiguration(
                        "A published boot file failed immutable digest validation."
                    )
                }
                verificationCache.insert(key, stamp: stamp)
            }
            return BootPublicationOpenFile(
                url: snapshot.generationURL.appendingPathComponent(relativePath),
                byteCount: expectedByteCount,
                descriptor: descriptor
            )
        } catch {
            close(descriptor)
            throw error
        }
    }

    func openOnDemandRoute(
        generationID: UUID,
        route: String,
        verificationCache: BootPublicationVerificationCache
    ) throws -> BootPublicationOpenFile {
        try requireDataPlaneAccess(to: generationID)
        let manifestStamp = try manifestFileStamp(for: generationID)
        let snapshot = try verificationCache.snapshot(
            generationID: generationID,
            manifestStamp: manifestStamp
        ) {
            try self.snapshot(for: generationID)
        }
        guard snapshot.manifest.publicationKind == .onDemandSelection else {
            throw ServiceError.unsafePath(
                "The requested generation is not an on-demand publication."
            )
        }
        let relativePath: String
        let expectedByteCount: Int64
        let expectedSHA256: String
        if let script = snapshot.manifest.scripts.first(where: { $0.route == route }) {
            relativePath = script.relativePath
            expectedByteCount = Int64(script.byteCount)
            expectedSHA256 = script.sha256
        } else if let asset = snapshot.manifest.assets.first(where: { $0.route == route }) {
            relativePath = asset.relativePath
            expectedByteCount = asset.byteCount
            expectedSHA256 = asset.sha256
        } else {
            throw ServiceError.unsafePath(
                "The requested route is absent from the on-demand generation."
            )
        }
        let descriptor = try openRegularFile(
            relativePath: relativePath,
            beneath: snapshot.generationURL,
            expectedByteCount: expectedByteCount,
            requiresDataPlaneAccess: true
        )
        do {
            let stamp = try BootPublicationFileStamp(descriptor: descriptor)
            let key = BootPublicationVerificationCache.Key(
                generationID: generationID,
                relativePath: relativePath,
                expectedSHA256: expectedSHA256
            )
            if !verificationCache.contains(key, stamp: stamp) {
                if expectedByteCount <= 16 * 1_024 * 1_024,
                   try bootPublicationSHA256(descriptor: descriptor) != expectedSHA256 {
                    throw ServiceError.invalidConfiguration(
                        "An on-demand boot file failed immutable digest validation."
                    )
                }
                verificationCache.insert(key, stamp: stamp)
            }
            return BootPublicationOpenFile(
                url: snapshot.generationURL.appendingPathComponent(relativePath),
                byteCount: expectedByteCount,
                descriptor: descriptor
            )
        } catch {
            close(descriptor)
            throw error
        }
    }

    func prewarmActiveSnapshot(verificationCache: BootPublicationVerificationCache) throws {
        guard let generationID = try pointerGenerationID(named: Self.activePointerName) else { return }
        try requireDataPlaneAccess(to: generationID)
        let manifestStamp = try manifestFileStamp(for: generationID)
        _ = try verificationCache.snapshot(
            generationID: generationID,
            manifestStamp: manifestStamp
        ) {
            try self.snapshot(for: generationID)
        }
    }

    func activeCatalogueSelection(
        token: String,
        verificationCache: BootPublicationVerificationCache
    ) throws -> BootCatalogueSelectionRoute {
        guard token.count == 64,
              token.allSatisfy({
                  ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "f")
              }),
              let generationID = try pointerGenerationID(named: Self.activePointerName) else {
            throw ServiceError.unsafePath("The catalogue selection token is invalid.")
        }
        try requireDataPlaneAccess(to: generationID)
        let manifestStamp = try manifestFileStamp(for: generationID)
        let snapshot = try verificationCache.snapshot(
            generationID: generationID,
            manifestStamp: manifestStamp
        ) {
            try self.snapshot(for: generationID)
        }
        let expectedPath = try PXECore.ManagedRelativePath(
            "boot/catalogue/select/\(token).ipxe"
        )
        guard snapshot.manifest.publicationKind == .catalogue,
              snapshot.manifest.scripts.contains(where: {
                  $0.route == "/\(expectedPath.rawValue)"
              }),
              let entry = snapshot.manifest.catalogueSnapshot?.entries.first(where: {
                  $0.selectionCapability?.token == token
                      && $0.selectionCapability?.generationID == generationID
                      && $0.selectionPath == expectedPath
              }),
              entry.isSelectable else {
            throw ServiceError.unsafePath(
                "The catalogue selection capability is absent or unavailable."
            )
        }
        return BootCatalogueSelectionRoute(
            generationID: generationID,
            endpoint: snapshot.manifest.endpoint,
            entry: entry,
            token: token
        )
    }

    func loadManifest(from generationURL: URL) throws -> BootGenerationManifest {
        let manifestDescriptor = try openRegularFile(
            relativePath: Self.manifestFilename,
            beneath: generationURL,
            expectedByteCount: nil
        )
        defer { close(manifestDescriptor) }
        var manifestMetadata = stat()
        guard fstat(manifestDescriptor, &manifestMetadata) == 0 else {
            throw posixFailure("inspect the pinned boot-generation manifest", code: errno)
        }
        guard manifestMetadata.st_size <= 4 * 1_024 * 1_024 else {
            throw ServiceError.invalidConfiguration("The boot-generation manifest is unexpectedly large.")
        }
        let digestDescriptor = try openRegularFile(
            relativePath: Self.manifestDigestFilename,
            beneath: generationURL,
            expectedByteCount: 65
        )
        defer { close(digestDescriptor) }
        let data = try bootPublicationData(
            descriptor: manifestDescriptor,
            maximumByteCount: 4 * 1_024 * 1_024
        )
        let digestData = try bootPublicationData(descriptor: digestDescriptor, maximumByteCount: 65)
        guard let digestText = String(data: digestData, encoding: .utf8) else {
            throw ServiceError.invalidConfiguration("The boot-generation manifest digest is malformed.")
        }
        let recordedDigest = digestText.trimmingCharacters(in: .whitespacesAndNewlines)
        let actualDigest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard recordedDigest.count == 64, recordedDigest == actualDigest else {
            throw ServiceError.invalidConfiguration("The boot-generation manifest failed digest validation.")
        }
        let manifest = try JSONDecoder().decode(BootGenerationManifest.self, from: data)
        try manifest.requireReaderSupport(BootGenerationManifest.supportedSchemaVersions)
        guard (manifest.schemaVersion == 2
                  ? manifest.menuEntries == nil
                    && manifest.menuDefaultEntryID == nil
                    && manifest.menuTimeoutMilliseconds == nil
                  : manifest.menuEntries != nil
                    && manifest.menuTimeoutMilliseconds != nil) else {
            throw ServiceError.invalidConfiguration("The boot-generation manifest schema is unsupported.")
        }
        if manifest.schemaVersion < 5 {
            guard manifest.catalogueSnapshot == nil else {
                throw ServiceError.invalidConfiguration(
                    "A legacy boot-generation manifest carries selection capabilities."
                )
            }
        } else if manifest.publicationKind == .catalogue {
            guard manifest.catalogueSnapshot != nil else {
                throw ServiceError.invalidConfiguration(
                    "A catalogue generation is missing its immutable selection capabilities."
                )
            }
        } else {
            guard manifest.catalogueSnapshot == nil else {
                throw ServiceError.invalidConfiguration(
                    "A non-catalogue generation carries selection capabilities."
                )
            }
        }
        return manifest
    }

    func manifestFileStamp(for generationID: UUID) throws -> BootPublicationFileStamp {
        let descriptor = try openRegularFile(
            relativePath: Self.manifestFilename,
            beneath: generationURL(for: generationID),
            expectedByteCount: nil
        )
        defer { close(descriptor) }
        return try BootPublicationFileStamp(descriptor: descriptor)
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
              stagingGenerationID(from: stagingURL.lastPathComponent) != nil else {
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

    /// Removes only old, UUID-named staging directories after proving that the
    /// entire tree is owned by the trusted publisher and contains no links.
    func reclaimStaleStagingDirectories(olderThan minimumAge: TimeInterval) throws {
        let contents = try FileManager.default.contentsOfDirectory(
            at: generationsRoot,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: []
        )
        let now = Date()
        for url in contents {
            guard stagingGenerationID(from: url.lastPathComponent) != nil else { continue }
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0,
                  metadata.st_mode & S_IFMT == S_IFDIR,
                  metadata.st_uid == trustedOwnerUserID else {
                throw ServiceError.invalidConfiguration(
                    "A boot publication staging entry has unsafe ownership or type."
                )
            }
            let values = try url.resourceValues(forKeys: [.contentModificationDateKey])
            guard let modified = values.contentModificationDate,
                  now.timeIntervalSince(modified) >= minimumAge else { continue }
            try validateRemovableTree(url)
            try removeStagingDirectory(at: url)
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
              metadata.st_uid == trustedOwnerUserID,
              metadata.st_mode & mode_t(0o022) == 0 else {
            throw ServiceError.invalidConfiguration("A boot publication directory is not owner-controlled.")
        }
        if metadata.st_gid != trustedReaderGroupID || metadata.st_mode & mode_t(0o7777) != permissions {
            guard chown(url.path, trustedOwnerUserID, trustedReaderGroupID) == 0,
                  chmod(url.path, permissions) == 0,
                  lstat(url.path, &metadata) == 0 else {
                throw posixFailure("apply the private boot publication access policy", code: errno)
            }
        }
        guard metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == trustedOwnerUserID,
              metadata.st_gid == trustedReaderGroupID,
              metadata.st_mode & mode_t(0o7777) == permissions else {
            throw ServiceError.invalidConfiguration(
                "Boot publication directories must be owner-controlled directories with \(String(permissions, radix: 8)) permissions."
            )
        }
        try rejectExtendedAccessControlList(at: url)
    }

    private func isManagedGenerationDirectory(_ url: URL) throws -> Bool {
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0 else {
            if errno == ENOENT { return false }
            throw posixFailure("inspect a boot generation", code: errno)
        }
        let permissions = metadata.st_mode & mode_t(0o7777)
        return metadata.st_mode & S_IFMT == S_IFDIR
            && metadata.st_uid == trustedOwnerUserID
            && [mode_t(0o500), mode_t(0o550), mode_t(0o555)].contains(permissions)
    }

    private func normalizeGenerationTree(at root: URL, rootMode: mode_t) throws {
        var rootMetadata = stat()
        guard lstat(root.path, &rootMetadata) == 0,
              rootMetadata.st_mode & S_IFMT == S_IFDIR,
              rootMetadata.st_uid == trustedOwnerUserID,
              [mode_t(0o500), mode_t(0o550), mode_t(0o555)]
                .contains(rootMetadata.st_mode & mode_t(0o7777)) else {
            throw ServiceError.invalidConfiguration(
                "A retained boot-generation root is not a trusted sealed directory."
            )
        }
        try rejectExtendedAccessControlList(at: root)

        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [])
        var directories = [URL]()
        var files = [URL]()
        while let url = enumerator?.nextObject() as? URL {
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0,
                  metadata.st_uid == trustedOwnerUserID else {
                throw ServiceError.invalidConfiguration("A retained boot generation has unsafe ownership.")
            }
            try rejectExtendedAccessControlList(at: url)
            switch metadata.st_mode & S_IFMT {
            case S_IFDIR:
                guard [mode_t(0o550), mode_t(0o555)]
                    .contains(metadata.st_mode & mode_t(0o7777)) else {
                    throw ServiceError.invalidConfiguration(
                        "A retained boot-generation directory has unsafe permissions."
                    )
                }
                directories.append(url)
            case S_IFREG:
                guard metadata.st_nlink == 1,
                      [mode_t(0o440), mode_t(0o444)]
                        .contains(metadata.st_mode & mode_t(0o7777)) else {
                    throw ServiceError.invalidConfiguration(
                        "A retained boot-generation file has unsafe permissions or links."
                    )
                }
                files.append(url)
            default:
                throw ServiceError.invalidConfiguration(
                    "A retained boot generation contains an unsupported filesystem entry."
                )
            }
        }
        for file in files {
            guard chown(file.path, trustedOwnerUserID, trustedReaderGroupID) == 0,
                  chmod(file.path, 0o440) == 0 else {
                throw posixFailure("repair retained boot-generation file access", code: errno)
            }
        }
        for directory in directories.sorted(by: { $0.pathComponents.count > $1.pathComponents.count }) {
            guard chown(directory.path, trustedOwnerUserID, trustedReaderGroupID) == 0,
                  chmod(directory.path, 0o550) == 0 else {
                throw posixFailure("repair retained boot-generation directory access", code: errno)
            }
        }
        guard chown(root.path, trustedOwnerUserID, trustedReaderGroupID) == 0,
              chmod(root.path, rootMode) == 0 else {
            throw posixFailure("repair retained boot-generation root access", code: errno)
        }
    }

    private func restrictUnreferencedGenerationRoot(at root: URL) throws {
        var metadata = stat()
        guard lstat(root.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == trustedOwnerUserID,
              [mode_t(0o500), mode_t(0o550), mode_t(0o555)]
                .contains(metadata.st_mode & mode_t(0o7777)) else {
            throw ServiceError.invalidConfiguration("An unreferenced boot generation has an unsafe root.")
        }
        try rejectExtendedAccessControlList(at: root)
        guard chown(root.path, trustedOwnerUserID, trustedReaderGroupID) == 0,
              chmod(root.path, 0o500) == 0 else {
            throw posixFailure("restrict unreferenced boot-generation access", code: errno)
        }
    }

    private func stagingGenerationID(from name: String) -> UUID? {
        let prefix = ".staging-"
        guard name.hasPrefix(prefix) else { return nil }
        let value = String(name.dropFirst(prefix.count))
        guard value == value.lowercased() else { return nil }
        return UUID(uuidString: value)
    }

    private func validateRemovableTree(_ root: URL) throws {
        let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: nil,
            options: []
        )
        while let url = enumerator?.nextObject() as? URL {
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0,
                  metadata.st_uid == trustedOwnerUserID else {
                throw ServiceError.invalidConfiguration("A stale boot staging tree has unsafe ownership.")
            }
            switch metadata.st_mode & S_IFMT {
            case S_IFDIR:
                continue
            case S_IFREG where metadata.st_nlink == 1:
                continue
            default:
                throw ServiceError.invalidConfiguration("A stale boot staging tree contains an unsafe entry.")
            }
        }
    }

    private func makeTreeRemovable(_ root: URL) throws {
        var rootMetadata = stat()
        guard lstat(root.path, &rootMetadata) == 0,
              rootMetadata.st_mode & S_IFMT == S_IFDIR,
              rootMetadata.st_uid == trustedOwnerUserID else {
            throw ServiceError.invalidConfiguration("A boot-generation root has unsafe ownership or type.")
        }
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
                guard metadata.st_uid == trustedOwnerUserID else {
                    throw ServiceError.invalidConfiguration("A boot-generation directory has unsafe ownership.")
                }
                directories.append(url)
            } else if metadata.st_mode & S_IFMT == S_IFREG {
                guard metadata.st_uid == trustedOwnerUserID, metadata.st_nlink == 1 else {
                    throw ServiceError.invalidConfiguration(
                        "Refusing to mutate a boot-generation file that may share a live-library inode."
                    )
                }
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

    private func openRegularFile(
        relativePath: String,
        beneath root: URL,
        expectedByteCount: Int64?,
        requiresDataPlaneAccess: Bool = false
    ) throws -> Int32 {
        let managedPath = try PXECore.ManagedRelativePath(relativePath)
        guard let filename = managedPath.components.last else {
            throw ServiceError.unsafePath("A boot-generation path is empty.")
        }
        var directoryDescriptor = open(root.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard directoryDescriptor >= 0 else {
            throw posixFailure("open the active boot generation", code: errno)
        }
        defer { if directoryDescriptor >= 0 { close(directoryDescriptor) } }
        var rootMetadata = stat()
        guard fstat(directoryDescriptor, &rootMetadata) == 0 else {
            throw posixFailure("inspect the active boot generation", code: errno)
        }
        let rootPermissions = rootMetadata.st_mode & mode_t(0o7777)
        guard rootMetadata.st_mode & S_IFMT == S_IFDIR,
              rootMetadata.st_uid == trustedOwnerUserID,
              rootMetadata.st_gid == trustedReaderGroupID,
              (requiresDataPlaneAccess
                  ? rootPermissions == 0o550
                  : [mode_t(0o500), mode_t(0o550)].contains(rootPermissions)) else {
            throw ServiceError.invalidConfiguration(
                "The active boot-generation root failed immutable ownership validation."
            )
        }
        try rejectExtendedAccessControlList(descriptor: directoryDescriptor, url: root)

        for component in managedPath.components.dropLast() {
            let next = openat(
                directoryDescriptor,
                component,
                O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
            )
            guard next >= 0 else {
                throw posixFailure("open a boot-generation directory", code: errno)
            }
            var metadata = stat()
            guard fstat(next, &metadata) == 0 else {
                let code = errno
                close(next)
                throw posixFailure("inspect a boot-generation directory", code: code)
            }
            guard metadata.st_mode & S_IFMT == S_IFDIR,
                  metadata.st_uid == trustedOwnerUserID,
                  metadata.st_gid == trustedReaderGroupID,
                  metadata.st_mode & mode_t(0o7777) == 0o550 else {
                close(next)
                throw ServiceError.invalidConfiguration(
                    "A boot-generation directory failed immutable validation."
                )
            }
            do {
                try rejectExtendedAccessControlList(descriptor: next, url: root.appendingPathComponent(component))
            } catch {
                close(next)
                throw error
            }
            close(directoryDescriptor)
            directoryDescriptor = next
        }

        let descriptor = openat(directoryDescriptor, filename, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            throw posixFailure("open a published boot file", code: errno)
        }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0 else {
            let code = errno
            close(descriptor)
            throw posixFailure("inspect an opened boot file", code: code)
        }
        guard metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == trustedOwnerUserID,
              metadata.st_gid == trustedReaderGroupID,
              metadata.st_nlink == 1,
              metadata.st_mode & mode_t(0o7777) == 0o440 else {
            close(descriptor)
            throw ServiceError.invalidConfiguration("An opened boot file failed immutable metadata validation.")
        }
        do {
            try rejectExtendedAccessControlList(
                descriptor: descriptor,
                url: root.appendingPathComponent(relativePath)
            )
        } catch {
            close(descriptor)
            throw error
        }
        if let expectedByteCount, metadata.st_size != expectedByteCount {
            close(descriptor)
            throw ServiceError.invalidConfiguration("An opened boot file changed size.")
        }
        return descriptor
    }
}

final class BootPublicationLock: @unchecked Sendable {
    private let descriptor: Int32

    init(descriptor: Int32) {
        self.descriptor = descriptor
    }

    deinit {
        _ = flock(descriptor, LOCK_UN)
        close(descriptor)
    }
}

final class BootPublicationOpenFile: @unchecked Sendable {
    let url: URL
    let byteCount: Int64
    private let lock = NSLock()
    private var descriptor: Int32

    init(url: URL, byteCount: Int64, descriptor: Int32) {
        self.url = url
        self.byteCount = byteCount
        self.descriptor = descriptor
    }

    func takeDescriptorOwnership() throws -> Int32 {
        try lock.withLock {
            guard descriptor >= 0 else {
                throw ServiceError.invalidConfiguration(
                    "The routed boot file descriptor was already consumed."
                )
            }
            defer { descriptor = -1 }
            return descriptor
        }
    }

    deinit {
        let current = lock.withLock { () -> Int32 in
            defer { descriptor = -1 }
            return descriptor
        }
        if current >= 0 { close(current) }
    }
}

struct BootPublicationFileStamp: Sendable, Equatable {
    let device: UInt64
    let inode: UInt64
    let byteCount: Int64
    let modificationSeconds: Int
    let modificationNanoseconds: Int
    let statusChangeSeconds: Int
    let statusChangeNanoseconds: Int

    init(descriptor: Int32) throws {
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0 else {
            throw posixFailure("inspect a pinned boot file", code: errno)
        }
        device = UInt64(metadata.st_dev)
        inode = UInt64(metadata.st_ino)
        byteCount = metadata.st_size
        modificationSeconds = metadata.st_mtimespec.tv_sec
        modificationNanoseconds = metadata.st_mtimespec.tv_nsec
        statusChangeSeconds = metadata.st_ctimespec.tv_sec
        statusChangeNanoseconds = metadata.st_ctimespec.tv_nsec
    }
}

final class BootPublicationVerificationCache: @unchecked Sendable {
    struct Key: Hashable, Sendable {
        let generationID: UUID
        let relativePath: String
        let expectedSHA256: String
    }

    private let lock = NSLock()
    private var entries: [Key: BootPublicationFileStamp] = [:]
    private var cachedSnapshot: (BootPublicationSnapshot, BootPublicationFileStamp)?
    private var snapshotValidationCount = 0

    func snapshot(
        generationID: UUID,
        manifestStamp: BootPublicationFileStamp,
        loader: () throws -> BootPublicationSnapshot
    ) throws -> BootPublicationSnapshot {
        try lock.withLock {
            if let cachedSnapshot,
               cachedSnapshot.0.manifest.generationID == generationID,
               cachedSnapshot.1 == manifestStamp {
                return cachedSnapshot.0
            }
            let loaded = try loader()
            entries.removeAll(keepingCapacity: true)
            cachedSnapshot = (loaded, manifestStamp)
            snapshotValidationCount += 1
            return loaded
        }
    }

    func contains(_ key: Key, stamp: BootPublicationFileStamp) -> Bool {
        lock.withLock { entries[key] == stamp }
    }

    func insert(_ key: Key, stamp: BootPublicationFileStamp) {
        lock.withLock { entries[key] = stamp }
    }

    var manifestValidationCount: Int {
        lock.withLock { snapshotValidationCount }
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

func bootPublicationSHA256(descriptor: Int32) throws -> String {
    guard lseek(descriptor, 0, SEEK_SET) >= 0 else {
        throw posixFailure("rewind a published boot file", code: errno)
    }
    defer { _ = lseek(descriptor, 0, SEEK_SET) }
    var hasher = SHA256()
    var buffer = [UInt8](repeating: 0, count: 4 * 1_024 * 1_024)
    while true {
        let count = buffer.withUnsafeMutableBytes { rawBuffer in
            read(descriptor, rawBuffer.baseAddress, rawBuffer.count)
        }
        if count == 0 { break }
        guard count > 0 else {
            if errno == EINTR { continue }
            throw posixFailure("read a published boot file", code: errno)
        }
        hasher.update(data: Data(buffer.prefix(count)))
    }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
}

func bootPublicationData(descriptor: Int32, maximumByteCount: Int) throws -> Data {
    guard lseek(descriptor, 0, SEEK_SET) >= 0 else {
        throw posixFailure("rewind a boot publication file", code: errno)
    }
    defer { _ = lseek(descriptor, 0, SEEK_SET) }
    var result = Data()
    var buffer = [UInt8](repeating: 0, count: min(maximumByteCount + 1, 64 * 1_024))
    while true {
        let count = buffer.withUnsafeMutableBytes { rawBuffer in
            read(descriptor, rawBuffer.baseAddress, rawBuffer.count)
        }
        if count == 0 { break }
        guard count > 0 else {
            if errno == EINTR { continue }
            throw posixFailure("read a boot publication file", code: errno)
        }
        guard result.count + count <= maximumByteCount else {
            throw ServiceError.invalidConfiguration("A boot publication file exceeds its size limit.")
        }
        result.append(contentsOf: buffer.prefix(count))
    }
    return result
}

func validateRegularFile(
    _ url: URL,
    expectedPermissions: mode_t?,
    expectedByteCount: Int64?,
    expectedOwner: uid_t,
    expectedGroup: gid_t? = nil
) throws {
    var metadata = stat()
    guard lstat(url.path, &metadata) == 0 else {
        throw posixFailure("inspect a published boot file", code: errno)
    }
    guard metadata.st_mode & S_IFMT == S_IFREG,
          metadata.st_uid == expectedOwner,
          expectedGroup == nil || metadata.st_gid == expectedGroup,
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
    try rejectExtendedAccessControlList(at: url)
}

func rejectExtendedAccessControlList(at url: URL) throws {
    errno = 0
    guard let accessControlList = acl_get_file(url.path, ACL_TYPE_EXTENDED) else {
        guard errno == ENOENT || errno == ENOTSUP else {
            throw posixFailure("inspect managed content access control", code: errno)
        }
        return
    }
    defer { acl_free(UnsafeMutableRawPointer(accessControlList)) }
    throw ServiceError.invalidConfiguration(
        "Managed service content must not contain an extended access-control list: \(url.path)"
    )
}

func rejectExtendedAccessControlList(descriptor: Int32, url: URL) throws {
    errno = 0
    guard let accessControlList = acl_get_fd_np(descriptor, ACL_TYPE_EXTENDED) else {
        guard errno == ENOENT || errno == ENOTSUP else {
            throw posixFailure("inspect managed content access control", code: errno)
        }
        return
    }
    defer { acl_free(UnsafeMutableRawPointer(accessControlList)) }
    throw ServiceError.invalidConfiguration(
        "Managed service content must not contain an extended access-control list: \(url.path)"
    )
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
