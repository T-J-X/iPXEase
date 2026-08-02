import CryptoKit
import Darwin
import Foundation
import PXECore

public enum ManagedLibraryFaultPoint: String, CaseIterable, Sendable {
    case requestedPersisted
    case importCopySynchronized
    case importISOMoved
    case importAssetsMoved
    case validatedPersisted
    case catalogSaved
    case catalogCommittedPersisted
    case publicationPendingPersisted
    case removalTargetsPrepared
    case removalTargetsStaged
    case cleanupPendingPersisted
    case cleanupCompleted
    case recipePackFilesCommitted
}

private struct ImportCapacityReservationError: Error {
    var message: String
}

public actor ManagedLibrary {
    public typealias ProgressHandler = @Sendable (ImportProgress) async -> Void
    public typealias PublicationHandler = @Sendable (
        ImageCatalog,
        LibraryOperationRecord
    ) async throws -> LibraryOperationPublicationReceipt

    public let root: URL
    public let imagesDirectory: URL
    public let assetsDirectory: URL
    public let supportDirectory: URL
    public let recipePacksDirectory: URL
    public let operationJournalURL: URL
    private let catalogStore: CatalogStore
    private let operationJournal: LibraryOperationJournal
    private let configuredClassifier: (any ISOClassifying)?
    private let recipePackTrustStore: RecipePackTrustStore
    private let recipePackVerificationContext: RecipePackVerificationContext
    private let mounter: (any DiskImageMounting)?
    private let mountLedger: DiskImageMountLedger
    private let faultInjector: @Sendable (ManagedLibraryFaultPoint) throws -> Void
    private let availableCapacity: @Sendable (URL) throws -> Int64?
    private var cachedCatalog: ImageCatalog?
    private var startupReconciled = false
    private var catalogMutationInProgress = false
    private struct ManagedRemovalLocationSnapshot: Hashable {
        var id: UUID
        var ownership: PXECore.ImageLocationOwnership
        var storedFilename: String?
        var availability: PXECore.ImageLocationAvailability
        var isPrimary: Bool

        init(_ location: PXECore.ImageLocation) {
            id = location.id
            ownership = location.ownership
            storedFilename = location.storedFilename
            availability = location.availability
            isPrimary = location.isPrimary
        }
    }
    private struct DescriptorSeal: Equatable, Sendable {
        var device: UInt64
        var inode: UInt64
        var byteCount: Int64
        var modifiedSeconds: Int64
        var modifiedNanoseconds: Int64
        var changedSeconds: Int64
        var changedNanoseconds: Int64
    }
    private struct RetainedManagedPrimarySnapshot: Equatable, Sendable {
        var id: UUID
        var storedFilename: String
        var seal: DescriptorSeal
    }
    private struct PendingRemoval {
        var preflight: PXECore.ImageRemovalPreflight
        var targets: Set<PXECore.ImageRemovalTarget>
        var managedLocations: [ManagedRemovalLocationSnapshot]
        var preparedTargets: [LibraryOperationTarget]
        var retainedPrimary: RetainedManagedPrimarySnapshot?
    }
    private var pendingRemovals: [UUID: PendingRemoval] = [:]

    public init(
        root: URL,
        classifier: (any ISOClassifying)? = nil,
        mounter: (any DiskImageMounting)? = HDIUtilDiskImageMounter(),
        faultInjector: @escaping @Sendable (ManagedLibraryFaultPoint) throws -> Void = { _ in },
        recipePackTrustStore: RecipePackTrustStore = .init(),
        appVersion: SemanticVersion = SemanticVersion("0.1.0")!
    ) throws {
        try self.init(
            root: root,
            classifier: classifier,
            mounter: mounter,
            faultInjector: faultInjector,
            availableCapacity: Self.volumeAvailableCapacity,
            recipePackTrustStore: recipePackTrustStore,
            appVersion: appVersion
        )
    }

    init(
        root: URL,
        classifier: (any ISOClassifying)? = nil,
        mounter: (any DiskImageMounting)? = HDIUtilDiskImageMounter(),
        faultInjector: @escaping @Sendable (ManagedLibraryFaultPoint) throws -> Void = { _ in },
        availableCapacity: @escaping @Sendable (URL) throws -> Int64?,
        recipePackTrustStore: RecipePackTrustStore = .init(),
        appVersion: SemanticVersion = SemanticVersion("0.1.0")!
    ) throws {
        guard root.isFileURL, root.path.hasPrefix("/") else {
            throw ServiceError.invalidConfiguration("The managed library requires an absolute local path.")
        }
        let canonicalRoot = root.standardizedFileURL
        let canonicalImages = canonicalRoot.appendingPathComponent("Images", isDirectory: true)
        let canonicalAssets = canonicalRoot.appendingPathComponent("Assets", isDirectory: true)
        let canonicalSupport = canonicalRoot.appendingPathComponent("Support", isDirectory: true)
        let canonicalRecipePacks = canonicalSupport.appendingPathComponent("Packs", isDirectory: true)
        let canonicalState = canonicalRoot.deletingLastPathComponent().appendingPathComponent("State", isDirectory: true)
        try Self.createOrValidateManagedDirectory(canonicalRoot)
        try Self.createOrValidateManagedDirectory(canonicalImages)
        try Self.createOrValidateManagedDirectory(canonicalAssets)
        try Self.createOrValidateManagedDirectory(canonicalSupport)
        try Self.createOrValidateManagedDirectory(canonicalRecipePacks)
        try Self.createOrValidateManagedDirectory(canonicalState)
        self.root = canonicalRoot
        self.imagesDirectory = canonicalImages
        self.assetsDirectory = canonicalAssets
        self.supportDirectory = canonicalSupport
        self.recipePacksDirectory = canonicalRecipePacks
        self.operationJournalURL = canonicalState.appendingPathComponent("library-operations.json")
        self.catalogStore = CatalogStore(catalogURL: canonicalRoot.appendingPathComponent("catalog.sqlite3"))
        self.operationJournal = try LibraryOperationJournal(journalURL: self.operationJournalURL)
        self.configuredClassifier = classifier
        self.recipePackTrustStore = recipePackTrustStore
        self.recipePackVerificationContext = RecipePackVerificationContext(appVersion: appVersion)
        self.mounter = mounter
        self.faultInjector = faultInjector
        self.availableCapacity = availableCapacity
        self.mountLedger = try DiskImageMountLedger(
            ledgerURL: canonicalState.appendingPathComponent("iso-mount.json"),
            allowedImagesRoot: canonicalImages
        )
    }

    private nonisolated static func volumeAvailableCapacity(at url: URL) throws -> Int64? {
        try url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
    }

    public func catalogSnapshot() async throws -> ImageCatalog {
        try await ensureBuiltInRecipePack()
        if !catalogMutationInProgress { try await reconcileLocalOperationsIfNeeded() }
        if let cachedCatalog { return cachedCatalog }
        var catalog = try await catalogStore.load()
        var changed = false
        let activePack = try await requireActiveRecipePack()
        let recipeManifest = BootRecipeManifest(recipes: activePack.manifest.recipes)
        let legacyValidator = BootReadinessValidator(manifest: recipeManifest)
        let activeValidator = BootReadinessValidator(
            manifest: recipeManifest,
            packID: activePack.manifest.packID,
            packVersion: activePack.manifest.version.description,
            manifestSHA256: activePack.manifestSHA256,
            requirePackBinding: true
        )
        let endpoint = try PXECore.HTTPServerEndpoint(address: PXECore.IPv4Address("192.0.2.1"), port: 8080)
        for index in catalog.images.indices where catalog.images[index].state == .ready {
            let assessment: BootReadinessAssessment
            if catalog.images[index].classification.recipePackID == nil {
                let legacyAssessment = legacyValidator.assess(
                    image: catalog.images[index],
                    libraryRoot: root,
                    endpoint: endpoint,
                    requireRecordedIntegrity: true
                )
                if legacyAssessment.isReady {
                    catalog.images[index].classification.recipePackID = activePack.manifest.packID
                    catalog.images[index].classification.recipePackVersion = activePack.manifest.version.description
                    catalog.images[index].classification.recipePackManifestSHA256 = activePack.manifestSHA256
                    changed = true
                    assessment = activeValidator.assess(
                        image: catalog.images[index],
                        libraryRoot: root,
                        endpoint: endpoint,
                        requireRecordedIntegrity: true
                    )
                } else {
                    assessment = legacyAssessment
                }
            } else {
                assessment = activeValidator.assess(
                    image: catalog.images[index],
                    libraryRoot: root,
                    endpoint: endpoint,
                    requireRecordedIntegrity: true
                )
            }
            guard !assessment.isReady else { continue }
            catalog.images[index].state = .actionRequired
            catalog.images[index].statusMessage = assessment.message
            if assessment.message?.contains("ISO") == true {
                catalog.images[index].sourceIntegrityState = .failed
            } else {
                catalog.images[index].extractedAssetIntegrityState = .failed
            }
            changed = true
        }
        if changed {
            catalog.revision &+= 1
            try await catalogStore.save(catalog)
        }
        cachedCatalog = catalog
        return catalog
    }

    public func recipePacks() async throws -> RecipePackListing {
        try await ensureBuiltInRecipePack()
        return try await catalogStore.listRecipePacks()
    }

    public func activeRecipePack() async throws -> (manifest: RecipePackManifest, manifestSHA256: String) {
        try await ensureBuiltInRecipePack()
        return try await requireActiveRecipePack()
    }

    @discardableResult
    public func installRecipePack(
        _ request: RecipePackInstallRequest,
        commandID: UUID
    ) async throws -> RecipePackMutationResult {
        try request.validate()
        let verified = try RecipePackVerifier.verify(
            request.archive,
            trustStore: recipePackTrustStore,
            context: recipePackVerificationContext
        )
        let result = try await persistRecipePack(
            verified,
            activateAfterInstall: request.activateAfterInstall,
            expectedRevision: request.expectedRevision,
            commandID: commandID
        )
        if !result.demotedImageIDs.isEmpty { cachedCatalog = nil }
        return result
    }

    @discardableResult
    public func activateRecipePack(
        _ request: RecipePackActivationRequest,
        commandID: UUID
    ) async throws -> RecipePackMutationResult {
        try await ensureBuiltInRecipePack()
        let result = try await catalogStore.activateRecipePack(request, commandID: commandID)
        if !result.demotedImageIDs.isEmpty { cachedCatalog = nil }
        return result
    }

    @discardableResult
    public func rollbackRecipePack(
        _ request: RecipePackRollbackRequest,
        commandID: UUID
    ) async throws -> RecipePackMutationResult {
        try await ensureBuiltInRecipePack()
        let result = try await catalogStore.rollbackRecipePack(request, commandID: commandID)
        if !result.demotedImageIDs.isEmpty { cachedCatalog = nil }
        return result
    }

    @discardableResult
    public func removeRecipePack(
        _ request: RecipePackRemovalRequest,
        commandID: UUID
    ) async throws -> RecipePackMutationResult {
        try await ensureBuiltInRecipePack()
        let listing = try await catalogStore.listRecipePacks()
        guard let record = listing.records.first(where: {
            $0.packID == request.packID && $0.version == request.version
        }) else {
            throw ServiceError.invalidConfiguration("The recipe-pack version does not exist.")
        }
        let result = try await catalogStore.removeRecipePack(request, commandID: commandID)
        try removeRecipePackFiles(for: record)
        return result
    }

    private func ensureBuiltInRecipePack() async throws {
        let listing = try await catalogStore.listRecipePacks()
        if let active = listing.active {
            guard active.packID == RecipePackManifest.builtInCore.packID,
                  active.version < RecipePackManifest.builtInCore.version else { return }
        }
        let archive = try RecipePackArchive.bundled(.builtInCore)
        var context = recipePackVerificationContext
        context.bundledManifestDigests[RecipePackManifest.builtInCore.packID] = archive.manifestSHA256
        let verified = try RecipePackVerifier.verify(
            archive,
            trustStore: recipePackTrustStore,
            context: context
        )
        let result = try await persistRecipePack(
            verified,
            activateAfterInstall: true,
            expectedRevision: listing.revision,
            commandID: UUID()
        )
        if !result.demotedImageIDs.isEmpty {
            cachedCatalog = nil
            try await revalidateImagesAfterBuiltInRecipePackUpgrade(result.demotedImageIDs)
        }
    }

    /// A bundled core-pack upgrade changes the signed manifest digest even when
    /// an existing recipe remains compatible. Catalog activation deliberately
    /// demotes every image bound to the old digest. For the app-owned automatic
    /// upgrade only, recompute the complete ISO and extracted-asset evidence
    /// before binding compatible images to the new immutable manifest.
    private func revalidateImagesAfterBuiltInRecipePackUpgrade(_ imageIDs: [UUID]) async throws {
        guard !imageIDs.isEmpty else { return }
        let active = try await requireActiveRecipePack()
        guard active.manifest.packID == RecipePackManifest.builtInCore.packID,
              active.manifest.version == RecipePackManifest.builtInCore.version else { return }
        let validator = BootReadinessValidator(
            manifest: BootRecipeManifest(recipes: active.manifest.recipes),
            packID: active.manifest.packID,
            packVersion: active.manifest.version.description,
            manifestSHA256: active.manifestSHA256,
            requirePackBinding: true
        )
        let endpoint = try PXECore.HTTPServerEndpoint(
            address: PXECore.IPv4Address("192.0.2.1"),
            port: 8080
        )
        let targets = Set(imageIDs)
        var catalog = try await catalogStore.load()
        var changed = false
        for index in catalog.images.indices where targets.contains(catalog.images[index].id) {
            let current = catalog.images[index]
            guard current.state == .actionRequired,
                  current.statusMessage == "The active recipe pack no longer validates this image.",
                  current.classification.recipePackID == active.manifest.packID,
                  let oldVersionText = current.classification.recipePackVersion,
                  let oldVersion = SemanticVersion(oldVersionText),
                  oldVersion < active.manifest.version else { continue }
            var candidate = current
            candidate.classification.recipePackVersion = active.manifest.version.description
            candidate.classification.recipePackManifestSHA256 = active.manifestSHA256
            candidate.classification.recommendation = nil
            candidate.statusMessage = nil
            let assessment = validator.assess(
                image: candidate,
                libraryRoot: root,
                endpoint: endpoint,
                requireRecordedIntegrity: true
            )
            guard assessment.isReady else { continue }
            candidate.state = .ready
            candidate.sourceIntegrityState = .verified
            candidate.sourceIntegrity = assessment.sourceIntegrity
            candidate.extractedAssetIntegrityState = .verified
            candidate.extractedAssetIntegrity = assessment.assetIntegrity
            catalog.images[index] = candidate
            changed = true
        }
        guard changed else { return }
        catalog.revision &+= 1
        try await catalogStore.save(catalog)
        cachedCatalog = nil
    }

    private func requireActiveRecipePack() async throws -> (manifest: RecipePackManifest, manifestSHA256: String) {
        guard let active = try await catalogStore.activeRecipePackManifest() else {
            throw ServiceError.invalidConfiguration("No verified recipe pack is active.")
        }
        return active
    }

    private func classifyISO(sourceFilename: String, mountedAt root: URL?) async throws -> ISOClassification {
        if let configuredClassifier {
            return try await configuredClassifier.classify(sourceFilename: sourceFilename, mountedAt: root)
        }
        try await ensureBuiltInRecipePack()
        let active = try await requireActiveRecipePack()
        return try await BundledISOClassifier(
            manifest: BootRecipeManifest(recipes: active.manifest.recipes),
            packID: active.manifest.packID,
            packVersion: active.manifest.version.description,
            manifestSHA256: active.manifestSHA256
        ).classify(sourceFilename: sourceFilename, mountedAt: root)
    }

    private func activeReadinessValidator() async throws -> BootReadinessValidator {
        if configuredClassifier != nil { return BootReadinessValidator() }
        let active = try await requireActiveRecipePack()
        return BootReadinessValidator(
            manifest: BootRecipeManifest(recipes: active.manifest.recipes),
            packID: active.manifest.packID,
            packVersion: active.manifest.version.description,
            manifestSHA256: active.manifestSHA256,
            requirePackBinding: true
        )
    }

    private struct RecipePackFileTrust: Codable {
        var publisherID: String
        var trustPolicy: RecipePackTrustPolicy
        var signatureAlgorithm: RecipePackSignatureAlgorithm
        var keyID: String
        var manifestSHA256: String
    }

    private func persistRecipePack(
        _ pack: VerifiedRecipePack,
        activateAfterInstall: Bool,
        expectedRevision: UInt64,
        commandID: UUID
    ) async throws -> RecipePackMutationResult {
        let packRoot = recipePacksDirectory.appendingPathComponent(pack.manifest.packID, isDirectory: true)
        let destination = packRoot.appendingPathComponent(pack.manifest.version.description, isDirectory: true)
        let staging = recipePacksDirectory.appendingPathComponent(
            ".staging-\(commandID.uuidString.lowercased())-\(UUID().uuidString.lowercased())",
            isDirectory: true
        )
        try Self.createOrValidateManagedDirectory(packRoot)
        var committedNewFiles = false
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try validateRecipePackFiles(pack, at: destination)
            } else {
                try writeRecipePackFiles(pack, to: staging)
                guard rename(staging.path, destination.path) == 0 else {
                    throw ServiceError.importFailed(
                        "Could not commit immutable recipe-pack files: \(String(cString: strerror(errno)))."
                    )
                }
                committedNewFiles = true
                try synchronizeDirectory(at: packRoot)
                try faultInjector(.recipePackFilesCommitted)
            }
            let result = try await catalogStore.installRecipePack(
                pack,
                activateAfterInstall: activateAfterInstall,
                expectedRevision: expectedRevision,
                commandID: commandID
            )
            return result
        } catch {
            if FileManager.default.fileExists(atPath: staging.path) {
                try? FileManager.default.removeItem(at: staging)
                try? synchronizeDirectory(at: recipePacksDirectory)
            }
            if committedNewFiles, FileManager.default.fileExists(atPath: destination.path) {
                try? FileManager.default.removeItem(at: destination)
                try? synchronizeDirectory(at: packRoot)
            }
            throw error
        }
    }

    private func writeRecipePackFiles(_ pack: VerifiedRecipePack, to staging: URL) throws {
        guard mkdir(staging.path, 0o700) == 0 else {
            throw ServiceError.importFailed(
                "Could not create recipe-pack staging: \(String(cString: strerror(errno)))."
            )
        }
        let assetsRoot = staging.appendingPathComponent("Assets", isDirectory: true)
        try Self.createOrValidateManagedDirectory(assetsRoot)
        let manifestURL = staging.appendingPathComponent("manifest.json")
        let digestURL = staging.appendingPathComponent("manifest.sha256")
        let signatureURL = staging.appendingPathComponent("signature.bin")
        let trustURL = staging.appendingPathComponent("trust.json")
        try pack.canonicalManifest.write(to: manifestURL, options: .withoutOverwriting)
        try Data((pack.manifestSHA256 + "\n").utf8).write(to: digestURL, options: .withoutOverwriting)
        try pack.signature.write(to: signatureURL, options: .withoutOverwriting)
        let trustEncoder = JSONEncoder()
        trustEncoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try trustEncoder.encode(RecipePackFileTrust(
            publisherID: pack.manifest.publisherID,
            trustPolicy: pack.manifest.trustPolicy,
            signatureAlgorithm: pack.signatureAlgorithm,
            keyID: pack.keyID,
            manifestSHA256: pack.manifestSHA256
        )).write(to: trustURL, options: .withoutOverwriting)

        for asset in pack.assets {
            let target = assetsRoot.appendingPathComponent(asset.relativePath.rawValue)
            try FileManager.default.createDirectory(
                at: target.deletingLastPathComponent(),
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            try asset.data.write(to: target, options: .withoutOverwriting)
        }
        try Self.makeTreePrivate(staging)
        for url in try recipePackRegularFiles(at: staging) { try synchronizeFile(at: url) }
        for directory in try recipePackDirectories(at: staging) { try synchronizeDirectory(at: directory) }
        try validateRecipePackFiles(pack, at: staging)
    }

    private func validateRecipePackFiles(_ pack: VerifiedRecipePack, at root: URL) throws {
        try Self.validateExistingManagedDirectory(root)
        let manifestURL = root.appendingPathComponent("manifest.json")
        let bytes = try Data(contentsOf: manifestURL, options: [.mappedIfSafe])
        guard bytes == pack.canonicalManifest,
              RecipePackVerifier.sha256(bytes) == pack.manifestSHA256,
              try String(contentsOf: root.appendingPathComponent("manifest.sha256"), encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines) == pack.manifestSHA256,
              try Data(contentsOf: root.appendingPathComponent("signature.bin")) == pack.signature else {
            throw ServiceError.invalidConfiguration(
                "The immutable recipe-pack directory does not match its verified manifest and signature."
            )
        }
        let assetsRoot = root.appendingPathComponent("Assets", isDirectory: true)
        try Self.validateExistingManagedDirectory(assetsRoot)
        let descriptors = Dictionary(uniqueKeysWithValues: pack.manifest.supportAssets.map {
            ($0.relativePath, $0)
        })
        guard descriptors.count == pack.assets.count else {
            throw ServiceError.invalidConfiguration("Recipe-pack support-asset metadata is inconsistent.")
        }
        for asset in pack.assets {
            guard let descriptor = descriptors[asset.relativePath] else {
                throw ServiceError.invalidConfiguration("A recipe-pack support asset is undeclared.")
            }
            let url = assetsRoot.appendingPathComponent(asset.relativePath.rawValue)
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0,
                  metadata.st_mode & S_IFMT == S_IFREG,
                  metadata.st_uid == geteuid(),
                  metadata.st_nlink == 1,
                  Int64(metadata.st_size) == descriptor.byteCount,
                  RecipePackVerifier.sha256(try Data(contentsOf: url, options: [.mappedIfSafe])) == descriptor.sha256 else {
                throw ServiceError.invalidConfiguration(
                    "Recipe-pack support asset \(asset.relativePath.rawValue) changed after verification."
                )
            }
        }
    }

    private func removeRecipePackFiles(for record: RecipePackRecord) throws {
        let packRoot = recipePacksDirectory.appendingPathComponent(record.packID, isDirectory: true)
        let destination = packRoot.appendingPathComponent(record.version.description, isDirectory: true)
        guard destination.deletingLastPathComponent().standardizedFileURL == packRoot.standardizedFileURL else {
            throw ServiceError.unsafePath("The recipe-pack removal target escaped its managed root.")
        }
        if FileManager.default.fileExists(atPath: destination.path) {
            let manifest = try Data(contentsOf: destination.appendingPathComponent("manifest.json"))
            guard RecipePackVerifier.sha256(manifest) == record.manifestSHA256 else {
                throw ServiceError.invalidConfiguration(
                    "Recipe-pack file cleanup stopped because the immutable manifest no longer matches the catalog."
                )
            }
            try Self.validateExistingManagedDirectory(destination)
            try FileManager.default.removeItem(at: destination)
            try synchronizeDirectory(at: packRoot)
        }
        if FileManager.default.fileExists(atPath: packRoot.path),
           try FileManager.default.contentsOfDirectory(atPath: packRoot.path).isEmpty {
            try FileManager.default.removeItem(at: packRoot)
            try synchronizeDirectory(at: recipePacksDirectory)
        }
    }

    private func recipePackRegularFiles(at root: URL) throws -> [URL] {
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [])
        var result: [URL] = []
        while let url = enumerator?.nextObject() as? URL {
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0, metadata.st_mode & S_IFMT != S_IFLNK else {
                throw ServiceError.invalidConfiguration("A staged recipe-pack path is unsafe.")
            }
            if metadata.st_mode & S_IFMT == S_IFREG { result.append(url) }
        }
        return result.sorted { $0.path < $1.path }
    }

    private func recipePackDirectories(at root: URL) throws -> [URL] {
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [])
        var result = [root]
        while let url = enumerator?.nextObject() as? URL {
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0 else {
                throw ServiceError.invalidConfiguration("A staged recipe-pack directory disappeared.")
            }
            if metadata.st_mode & S_IFMT == S_IFDIR { result.append(url) }
        }
        return result.sorted { $0.pathComponents.count > $1.pathComponents.count }
    }

    private func synchronizeFile(at url: URL) throws {
        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            throw ServiceError.importFailed("Could not open a recipe-pack file for synchronization.")
        }
        defer { close(descriptor) }
        guard fsync(descriptor) == 0 else {
            throw ServiceError.importFailed("Could not synchronize a recipe-pack file.")
        }
    }

    // MARK: - Image locations

    public func imageLocations(
        for imageID: UUID
    ) async throws -> PXECore.ImageLocationDisclosureListing {
        let listing = try await catalogStore.listImageLocationDisclosures(for: imageID)
        try listing.validate()
        return listing
    }

    /// Attaches a user-owned ISO as a referenced secondary location only after
    /// the helper proves that the supplied read-only descriptor contains the
    /// canonical image's exact byte count and SHA-256. The bookmark remains an
    /// opaque access grant in the root-owned catalog and is never returned by
    /// the disclosure API.
    public func attachReferencedImageLocation(
        fromReadOnlyFileHandle input: FileHandle,
        request: PXECore.ImageLocationAttachmentRequest,
        locationID: UUID,
        verifiedAt: Date = Date()
    ) async throws -> PXECore.ImageLocationDisclosureListing {
        try request.validate()
        let preflight = try await catalogStore.imageLocationAttachmentPreflight(
            for: request.imageID,
            bookmarkSHA256: request.bookmarkSHA256
        )
        guard preflight.revision == request.expectedRevision else {
            throw ServiceError.invalidConfiguration(
                "The image catalog changed before the referenced location was verified. Refresh and try again."
            )
        }
        guard preflight.locationCount < PXECore.ImageLocationDisclosureListing.maximumLocations else {
            throw ServiceError.invalidConfiguration(
                "This canonical image already has the maximum number of manageable locations."
            )
        }
        guard !preflight.bookmarkAlreadyAttached else {
            throw ServiceError.invalidConfiguration(
                "This security-scoped ISO location is already attached to the canonical image."
            )
        }
        try await Self.verifyReferencedDescriptor(
            input,
            bookmarkData: request.bookmarkData,
            matches: preflight.canonicalImage
        )
        try Task.checkCancellation()

        // Hashing may take minutes for large ISOs. Reserve the short mutation
        // lane only for the revision-checked transactional insert.
        guard !catalogMutationInProgress else {
            throw ServiceError.busy(retryAfterMilliseconds: 500)
        }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }

        let location = PXECore.ImageLocation(
            id: locationID,
            canonicalImageID: request.imageID,
            ownership: .referenced,
            bookmarkData: request.bookmarkData,
            bookmarkSHA256: request.bookmarkSHA256,
            volumeIdentifierHint: request.volumeIdentifierHint,
            availability: .available,
            isPrimary: false,
            verifiedAt: verifiedAt,
            createdAt: verifiedAt
        )
        let attached = try await catalogStore.attachImageLocation(
            location,
            expectedRevision: request.expectedRevision
        )
        cachedCatalog?.revision = attached.revision
        let disclosure = attached.disclosure()
        try disclosure.validate()
        return disclosure
    }

    public func detachReferencedImageLocation(
        _ request: PXECore.ImageLocationDetachmentRequest
    ) async throws -> PXECore.ImageLocationDisclosureListing {
        try request.validate()
        guard !catalogMutationInProgress else {
            throw ServiceError.busy(retryAfterMilliseconds: 500)
        }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }
        let detached = try await catalogStore.detachImageLocation(
            id: request.locationID,
            from: request.imageID,
            expectedRevision: request.expectedRevision
        )
        cachedCatalog?.revision = detached.revision
        let disclosure = detached.disclosure()
        try disclosure.validate()
        return disclosure
    }

    public func setPrimaryImageLocation(
        _ request: PXECore.ImageLocationPrimarySelectionRequest
    ) async throws -> PXECore.ImageLocationDisclosureListing {
        try request.validate()
        let candidate = try await catalogStore.imageLocationPrimaryCandidate(
            id: request.locationID,
            imageID: request.imageID
        )
        guard candidate.revision == request.expectedRevision else {
            throw ServiceError.invalidConfiguration(
                "The image catalog changed before the managed primary was verified. Refresh and try again."
            )
        }
        guard candidate.location.hasManagedCopy,
              let storedFilename = candidate.location.storedFilename,
              candidate.location.availability == .available,
              !candidate.location.isPrimary else {
            throw ServiceError.invalidConfiguration(
                "Select an available secondary managed copy as the compatibility primary."
            )
        }
        _ = try await verifyManagedPrimaryCandidate(
            storedFilename,
            matches: candidate.canonicalImage
        )
        try Task.checkCancellation()

        guard !catalogMutationInProgress else {
            throw ServiceError.busy(retryAfterMilliseconds: 500)
        }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }

        let updated = try await catalogStore.setPrimaryImageLocation(
            id: request.locationID,
            for: request.imageID,
            expectedRevision: request.expectedRevision
        )
        // The legacy image projection stores the selected managed filename, so
        // every cached projection must be rebuilt after primary selection.
        cachedCatalog = nil
        let disclosure = updated.disclosure()
        try disclosure.validate()
        return disclosure
    }

    private nonisolated static func verifyReferencedDescriptor(
        _ input: FileHandle,
        bookmarkData: Data,
        matches image: CanonicalImageContentIdentity
    ) async throws {
        var bookmarkIsStale = false
        let bookmarkedURL: URL
        do {
            bookmarkedURL = try URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withSecurityScope, .withoutUI],
                relativeTo: nil,
                bookmarkDataIsStale: &bookmarkIsStale
            )
        } catch {
            throw ServiceError.importFailed(
                "The referenced ISO bookmark could not be resolved safely."
            )
        }
        guard !bookmarkIsStale else {
            throw ServiceError.importFailed(
                "The referenced ISO bookmark is stale. Choose the ISO again."
            )
        }
        guard bookmarkedURL.startAccessingSecurityScopedResource() else {
            throw ServiceError.importFailed(
                "The referenced ISO bookmark no longer grants read access."
            )
        }
        defer { bookmarkedURL.stopAccessingSecurityScopedResource() }

        let bookmarkedDescriptor = open(
            bookmarkedURL.path,
            O_RDONLY | O_CLOEXEC | O_NOFOLLOW
        )
        guard bookmarkedDescriptor >= 0 else {
            throw ServiceError.importFailed(
                "The referenced ISO bookmark does not resolve to a safe regular file."
            )
        }
        defer { close(bookmarkedDescriptor) }
        let bookmarkedSeal = try descriptorSeal(
            bookmarkedDescriptor,
            failureMessage: "The referenced ISO bookmark does not resolve to a regular file."
        )
        let verifiedSeal = try await verifyCanonicalDescriptor(
            input,
            matches: image,
            label: "referenced ISO"
        )
        guard bookmarkedSeal == verifiedSeal,
              try descriptorSeal(
                  bookmarkedDescriptor,
                  failureMessage: "The referenced ISO bookmark target disappeared during verification."
              ) == bookmarkedSeal else {
            throw ServiceError.importFailed(
                "The referenced ISO bookmark does not identify the verified file descriptor."
            )
        }
    }

    private func verifyManagedPrimaryCandidate(
        _ storedFilename: String,
        matches image: CanonicalImageContentIdentity
    ) async throws -> DescriptorSeal {
        let candidateURL = imagesDirectory.appendingPathComponent(storedFilename)
        let descriptor = open(candidateURL.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            throw ServiceError.invalidConfiguration(
                "The selected managed copy is missing or cannot be opened safely."
            )
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        let seal = try await Self.verifyCanonicalDescriptor(
            handle,
            matches: image,
            label: "managed primary copy"
        )
        var pathMetadata = stat()
        guard lstat(candidateURL.path, &pathMetadata) == 0,
              pathMetadata.st_mode & S_IFMT == S_IFREG,
              Self.descriptorSeal(pathMetadata) == seal else {
            throw ServiceError.invalidConfiguration(
                "The selected managed copy changed before it could become primary."
            )
        }
        return seal
    }

    private func verifyRetainedManagedPrimary(
        _ retained: RetainedManagedPrimarySnapshot
    ) throws {
        let candidateURL = imagesDirectory
            .appendingPathComponent(retained.storedFilename)
            .standardizedFileURL
        try validateManagedRemovalTarget(candidateURL, root: imagesDirectory, expectedType: S_IFREG)
        let descriptor = open(candidateURL.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            throw ServiceError.invalidConfiguration(
                "The retained managed primary disappeared after removal preflight."
            )
        }
        defer { close(descriptor) }
        let descriptorIdentity = try Self.descriptorSeal(
            descriptor,
            failureMessage: "The retained managed primary is no longer a regular file."
        )
        var pathMetadata = stat()
        guard descriptorIdentity == retained.seal,
              lstat(candidateURL.path, &pathMetadata) == 0,
              pathMetadata.st_mode & S_IFMT == S_IFREG,
              Self.descriptorSeal(pathMetadata) == retained.seal else {
            throw ServiceError.invalidConfiguration(
                "The retained managed primary changed after removal preflight; run it again."
            )
        }
    }

    private nonisolated static func verifyCanonicalDescriptor(
        _ input: FileHandle,
        matches image: CanonicalImageContentIdentity,
        label: String
    ) async throws -> DescriptorSeal {
        let descriptor = input.fileDescriptor
        guard descriptor >= 0, fcntl(descriptor, F_GETFL) & O_ACCMODE == O_RDONLY else {
            throw ServiceError.importFailed(
                "The \(label) must be supplied through a read-only file handle."
            )
        }
        var initial = stat()
        guard fstat(descriptor, &initial) == 0,
              initial.st_mode & S_IFMT == S_IFREG else {
            throw ServiceError.importFailed("The \(label) is not a regular file.")
        }
        guard Int64(initial.st_size) == image.byteCount else {
            throw ServiceError.importFailed(
                "The \(label) size does not match the canonical image."
            )
        }

        let originalOffset = try input.offset()
        defer { try? input.seek(toOffset: originalOffset) }
        try input.seek(toOffset: 0)
        var hasher = SHA256()
        var consumed: Int64 = 0
        let chunkSize = 4 * 1_024 * 1_024
        while consumed < image.byteCount {
            try Task.checkCancellation()
            let requested = Int(min(Int64(chunkSize), image.byteCount - consumed))
            guard let data = try input.read(upToCount: requested), !data.isEmpty else {
                throw ServiceError.importFailed(
                    "The \(label) became shorter while it was being verified."
                )
            }
            hasher.update(data: data)
            consumed += Int64(data.count)
        }
        if let trailing = try input.read(upToCount: 1), !trailing.isEmpty {
            throw ServiceError.importFailed(
                "The \(label) grew while it was being verified."
            )
        }

        var final = stat()
        guard fstat(descriptor, &final) == 0,
              initial.st_dev == final.st_dev,
              initial.st_ino == final.st_ino,
              initial.st_size == final.st_size,
              initial.st_mtimespec.tv_sec == final.st_mtimespec.tv_sec,
              initial.st_mtimespec.tv_nsec == final.st_mtimespec.tv_nsec,
              initial.st_ctimespec.tv_sec == final.st_ctimespec.tv_sec,
              initial.st_ctimespec.tv_nsec == final.st_ctimespec.tv_nsec else {
            throw ServiceError.importFailed(
                "The \(label) changed while it was being verified."
            )
        }
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        guard consumed == image.byteCount, digest == image.sha256 else {
            throw ServiceError.importFailed(
                "The \(label) SHA-256 does not match the canonical image."
            )
        }
        return descriptorSeal(initial)
    }

    private nonisolated static func descriptorSeal(
        _ descriptor: Int32,
        failureMessage: String
    ) throws -> DescriptorSeal {
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG else {
            throw ServiceError.importFailed(failureMessage)
        }
        return descriptorSeal(metadata)
    }

    private nonisolated static func descriptorSeal(_ metadata: stat) -> DescriptorSeal {
        DescriptorSeal(
            device: UInt64(metadata.st_dev),
            inode: UInt64(metadata.st_ino),
            byteCount: Int64(metadata.st_size),
            modifiedSeconds: Int64(metadata.st_mtimespec.tv_sec),
            modifiedNanoseconds: Int64(metadata.st_mtimespec.tv_nsec),
            changedSeconds: Int64(metadata.st_ctimespec.tv_sec),
            changedNanoseconds: Int64(metadata.st_ctimespec.tv_nsec)
        )
    }

    public func librarySources() async throws -> [PXECore.LibrarySource] {
        try await catalogStore.listLibrarySources()
    }

    public func discoveredLibraryImages(
        sourceID: UUID? = nil,
        limit: Int = 512
    ) async throws -> [PXECore.DiscoveredLibraryImage] {
        try await catalogStore.listDiscoveredLibraryImages(sourceID: sourceID, limit: limit)
    }

    public func upsertLibrarySource(_ source: PXECore.LibrarySource) async throws {
        try await catalogStore.upsertLibrarySource(source)
    }

    @discardableResult
    public func removeLibrarySource(id: UUID, expectedRevision: UInt64) async throws -> Bool {
        try await catalogStore.removeLibrarySource(id: id, expectedRevision: expectedRevision)
    }

    public func commitLibrarySourceScan(_ result: PXECore.LibrarySourceScanResult) async throws {
        try await catalogStore.commitLibrarySourceScan(result)
    }

    public func applyImageMetadataBulk(
        _ request: PXECore.ImageMetadataBulkRequest,
        commandID: UUID
    ) async throws -> PXECore.ImageMetadataBulkResult {
        let result = try await catalogStore.applyImageMetadataBulk(request, commandID: commandID)
        cachedCatalog?.revision = result.catalogRevision
        return result
    }

    public func catalogMetadataSnapshot() async throws -> PXECore.CatalogMetadataSnapshot {
        try await reconcileCatalogOperationSummaries()
        return try await catalogStore.catalogMetadataSnapshot()
    }

    public func catalogMetadataPage(
        _ request: PXECore.CatalogMetadataListingRequest
    ) async throws -> PXECore.CatalogMetadataPage {
        try await reconcileCatalogOperationSummaries()
        return try await catalogStore.catalogMetadataPage(request)
    }

    private func reconcileCatalogOperationSummaries() async throws {
        let catalog = try await catalogStore.load()
        let retainedImageIDs = Set(catalog.images.map(\.id))
        let summaries = await operationJournal.records().map {
            catalogOperationSummary($0, retainedImageIDs: retainedImageIDs)
        }
        var changed = false
        for summary in summaries where try await catalogStore.catalogOperation(id: summary.id) != summary {
            _ = try await catalogStore.applyCatalogMetadataMutation(.upsertOperation(summary))
            changed = true
        }
        if changed { cachedCatalog = nil }
    }

    @discardableResult
    public func applyCatalogMetadataMutation(
        _ mutation: PXECore.CatalogMetadataMutation
    ) async throws -> PXECore.CatalogMetadataMutationReceipt {
        let receipt = try await catalogStore.applyCatalogMetadataMutation(mutation)
        cachedCatalog = nil
        return receipt
    }

    public func catalogOperation(id: UUID) async throws -> PXECore.CatalogOperation? {
        try await reconcileCatalogOperationSummaries()
        return try await catalogStore.catalogOperation(id: id)
    }

    public func recentClientSessions(limit: Int = 256) async throws -> [PXECore.ClientSession] {
        try await catalogStore.recentClientSessions(limit: limit)
    }

    private func catalogOperationSummary(
        _ record: LibraryOperationRecord,
        retainedImageIDs: Set<UUID>
    ) -> PXECore.CatalogOperation {
        // The journal's durable wire format is millisecond-based. Normalize the
        // live actor's sub-millisecond Dates before mirroring them into SQLite so
        // a daemon restart cannot manufacture a different summary and revision.
        func durableJournalDate(_ date: Date) -> Date {
            let milliseconds = (date.timeIntervalSince1970 * 1_000).rounded()
            return Date(timeIntervalSince1970: milliseconds / 1_000)
        }
        let kind: PXECore.CatalogOperationKind = switch record.kind {
        case .importImage: .importImage
        case .removeImage: .removeImage
        }
        let hasRetryFailure = record.lastFailure?.isRetriable == true
        let wasCancelled = record.terminalDisposition == .cancelled
        let phase: PXECore.CatalogOperationPhase = switch record.stage {
        case .requested: .queued
        case .publicationPending where hasRetryFailure,
             .cleanupPending where hasRetryFailure: .awaitingAction
        case .staged, .validated, .catalogCommitted, .publicationPending, .published, .cleanupPending: .running
        case .complete: .complete
        case .failed: wasCancelled ? .cancelled : .failed
        }
        let stageProgress: [LibraryOperationStage: Int64] = [
            .requested: 0,
            .staged: 1,
            .validated: 2,
            .catalogCommitted: 3,
            .publicationPending: 4,
            .published: 5,
            .cleanupPending: 6,
            .complete: 7,
            .failed: 7,
        ]
        let failureCode: String? = switch phase {
        case .failed: "libraryOperationFailed"
        case .awaitingAction: "retryPending"
        case .queued, .running, .complete, .cancelled: nil
        }
        return PXECore.CatalogOperation(
            id: record.id,
            kind: kind,
            phase: phase,
            imageID: retainedImageIDs.contains(record.imageID) ? record.imageID : nil,
            requestedAt: durableJournalDate(record.requestedAt),
            updatedAt: durableJournalDate(record.updatedAt),
            completedAt: phase.isTerminal ? durableJournalDate(record.updatedAt) : nil,
            progressCompleted: stageProgress[record.stage] ?? 0,
            progressTotal: 7,
            message: record.lastFailure?.message ?? record.history.last?.message,
            failureCode: failureCode,
            isRetryable: phase == .awaitingAction || record.lastFailure?.isRetriable == true
        )
    }

    public func operationRecord(_ operationID: UUID) async -> LibraryOperationRecord? {
        await operationJournal.record(operationID)
    }

    public func operationRecords(includeTerminal: Bool = true) async -> [LibraryOperationRecord] {
        await operationJournal.records(includeTerminal: includeTerminal)
    }

    @discardableResult
    public func reconcileOperations(
        publish: PublicationHandler? = nil
    ) async throws -> [LibraryOperationRecord] {
        guard !catalogMutationInProgress else {
            return await operationJournal.records(includeTerminal: false)
        }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }

        for record in await operationJournal.records(includeTerminal: false) {
            do {
                try await reconcileOperation(record, publish: publish)
            } catch {
                _ = try? await operationJournal.noteRetry(
                    record.id,
                    message: "Startup reconciliation remains pending: \(error.localizedDescription)"
                )
            }
        }
        return await operationJournal.records(includeTerminal: false)
    }

    private func reconcileLocalOperationsIfNeeded() async throws {
        guard !startupReconciled else { return }
        startupReconciled = true
        do {
            _ = try await reconcileOperations()
        } catch {
            startupReconciled = false
            throw error
        }
    }

    private func requireNoPendingOperation() async throws {
        guard await operationJournal.records(includeTerminal: false).isEmpty else {
            throw ServiceError.busy(retryAfterMilliseconds: 500)
        }
    }

    @discardableResult
    public func importISO(
        from sourceURL: URL,
        options: ImportOptions = ImportOptions(),
        operationID: UUID = UUID(),
        publicationRequired: Bool = false,
        progress: ProgressHandler? = nil
    ) async throws -> ManagedBootImage {
        let source = sourceURL.standardizedFileURL.resolvingSymlinksInPath()
        guard source.isFileURL else { throw ServiceError.importFailed("Only local ISO files can be imported.") }
        let values = try source.resourceValues(forKeys: [.isRegularFileKey])
        guard values.isRegularFile == true else { throw ServiceError.importFailed("The selected item is not a regular file.") }
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        return try await importISO(
            fromReadOnlyFileHandle: input,
            originalFilename: source.lastPathComponent,
            options: options,
            operationID: operationID,
            publicationRequired: publicationRequired,
            progress: progress
        )
    }

    /// Imports from an already-authorized descriptor. The helper never resolves a client-supplied source path.
    @discardableResult
    public func importISO(
        fromReadOnlyFileHandle input: FileHandle,
        originalFilename: String,
        options: ImportOptions = ImportOptions(),
        operationID: UUID = UUID(),
        publicationRequired: Bool = false,
        progress: ProgressHandler? = nil
    ) async throws -> ManagedBootImage {
        try await reconcileLocalOperationsIfNeeded()
        guard !catalogMutationInProgress else {
            throw ServiceError.importFailed("Another library change is already in progress.")
        }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }
        await progress?(ImportProgress(phase: .validating))
        let safeFilename = URL(fileURLWithPath: originalFilename).lastPathComponent
        guard safeFilename == originalFilename,
              safeFilename.utf8.count <= 255,
              safeFilename.lowercased().hasSuffix(".iso") else {
            throw ServiceError.importFailed("The selected file does not have a safe .iso filename.")
        }
        let descriptor = input.fileDescriptor
        guard descriptor >= 0, fcntl(descriptor, F_GETFL) & O_ACCMODE == O_RDONLY else {
            throw ServiceError.importFailed("The ISO must be supplied through a read-only file handle.")
        }
        var sourceStat = stat()
        guard fstat(descriptor, &sourceStat) == 0,
              sourceStat.st_mode & S_IFMT == S_IFREG else {
            throw ServiceError.importFailed("The selected file handle is not a regular file.")
        }
        let totalBytes = Int64(sourceStat.st_size)
        guard totalBytes > 0 else { throw ServiceError.importFailed("The selected ISO is empty.") }
        if let replayed = try await replayedImportResult(
            operationID: operationID,
            sourceFilename: safeFilename
        ) {
            await progress?(ImportProgress(phase: .complete, bytesCopied: totalBytes, totalBytes: totalBytes))
            return replayed
        }
        try await requireNoPendingOperation()
        try ensureCapacity(for: totalBytes, reserve: options.minimumFreeSpaceReserve)

        let imageID = UUID()
        let temporaryURL = imagesDirectory.appendingPathComponent(".import-\(imageID.uuidString).tmp")
        let destinationURL = imagesDirectory.appendingPathComponent("\(imageID.uuidString).iso")
        let importStagingRoot = root.appendingPathComponent(".ImportStaging/\(operationID.uuidString)", isDirectory: true)
        let assetStagingRoot = importStagingRoot.appendingPathComponent("assets", isDirectory: true)
        let assetDestination = assetsDirectory.appendingPathComponent(imageID.uuidString, isDirectory: true)
        let initialReservation = try capacityReservation(
            isoBytes: totalBytes,
            extractedBytes: 0,
            reserve: options.minimumFreeSpaceReserve
        )
        try Task.checkCancellation()
        try await operationJournal.begin(LibraryOperationRecord(
            id: operationID,
            kind: .importImage,
            imageID: imageID,
            sourceFilename: safeFilename,
            workingPaths: [temporaryURL.path, importStagingRoot.path],
            publicationRequired: publicationRequired,
            reservedCapacityBytes: initialReservation
        ))
        try faultInjector(.requestedPersisted)
        var catalogCommitAttempted = false
        do {
            try Task.checkCancellation()
            let digest = try await copyAndHash(
                input: input,
                destination: temporaryURL,
                totalBytes: totalBytes,
                progress: progress
            )
            try synchronizeDirectory(at: imagesDirectory)
            try faultInjector(.importCopySynchronized)
            try Task.checkCancellation()
            var exactTargets = [try LibraryOperationTarget.capture(
                role: .managedISO,
                originalURL: temporaryURL,
                stagedURL: destinationURL
            )]
            _ = try await operationJournal.setPreparedTargets(
                operationID,
                targets: exactTargets,
                reservedCapacityBytes: initialReservation
            )
            try FileManager.default.moveItem(at: temporaryURL, to: destinationURL)
            try synchronizeMove(from: imagesDirectory, to: imagesDirectory)
            try exactTargets[0].verifyCurrentTarget(at: destinationURL)
            try faultInjector(.importISOMoved)
            _ = try await operationJournal.transition(operationID, to: .staged)
            try Task.checkCancellation()

            var catalog = try await catalogSnapshot()
            if let duplicate = catalog.images.first(where: { $0.sha256 == digest && $0.byteCount == totalBytes }) {
                throw ServiceError.importFailed("This ISO is already in the library as \(duplicate.classification.displayName).")
            }
            _ = try await operationJournal.setPreparedTargets(
                operationID,
                targets: exactTargets,
                expectedCatalogRevision: catalog.revision &+ 1
            )

        await progress?(ImportProgress(phase: .inspecting, bytesCopied: totalBytes, totalBytes: totalBytes))
        var classification: ISOClassification
        var inspectionMessage: String?
        var mountedImage: MountedDiskImage?
        var extractedByteCount: Int64 = 0
        if options.inspectMountedContents, let mounter {
            do {
                try mountLedger.recordProvisional(imageURL: destinationURL)
                let mounted = try await mounter.mountReadOnly(imageURL: destinationURL)
                mountedImage = mounted
                do {
                    try mountLedger.recordAttached(imageURL: destinationURL, mounted: mounted)
                } catch {
                    do {
                        try await mounter.unmount(mounted)
                        try mountLedger.clear()
                    } catch let cleanupError {
                        throw ServiceError.commandFailed(
                            executable: "hdiutil",
                            status: -1,
                            message: "Mount ledger failed: \(error.localizedDescription). Detach failed: \(cleanupError.localizedDescription)"
                        )
                    }
                    throw error
                }
                classification = try await classifyISO(sourceFilename: safeFilename, mountedAt: mounted.mountPoint)
                if let qualification = WindowsMediaQualificationCatalog.match(
                    sha256: digest,
                    byteCount: totalBytes
                ) {
                    try qualification.validateMountedLayout(at: mounted.mountPoint)
                    if configuredClassifier == nil {
                        let active = try await requireActiveRecipePack()
                        classification = qualification.classification(
                            recipePackID: active.manifest.packID,
                            recipePackVersion: active.manifest.version.description,
                            recipePackManifestSHA256: active.manifestSHA256
                        )
                    } else {
                        classification = qualification.classification()
                    }
                }
                if classification.family != .unknown {
                    extractedByteCount = try extractRequiredAssets(
                        classification.requiredRelativePaths,
                        mountedAt: mounted.mountPoint,
                        destinationRoot: assetStagingRoot,
                        reserve: options.minimumFreeSpaceReserve
                    )
                }
            } catch is CancellationError {
                if let mountedImage {
                    if (try? await mounter.unmount(mountedImage)) != nil { try? mountLedger.clear() }
                } else {
                    try? await mountLedger.cleanOrphan()
                }
                throw CancellationError()
            } catch let capacityError as ImportCapacityReservationError {
                if let mountedImage {
                    if (try? await mounter.unmount(mountedImage)) != nil { try? mountLedger.clear() }
                }
                throw ServiceError.importFailed(capacityError.message)
            } catch {
                if mountedImage == nil { try? await mountLedger.cleanOrphan() }
                classification = try await classifyISO(sourceFilename: safeFilename, mountedAt: nil)
                inspectionMessage = "Read-only ISO inspection failed: \(error.localizedDescription)"
            }
        } else {
            classification = try await classifyISO(sourceFilename: safeFilename, mountedAt: nil)
            inspectionMessage = "Read-only mount inspection was skipped."
        }

        if let mountedImage, let mounter {
            do {
                try await mounter.unmount(mountedImage)
                try mountLedger.clear()
            }
            catch {
                inspectionMessage = [inspectionMessage, "The ISO could not be detached: \(error.localizedDescription)"]
                    .compactMap { $0 }.joined(separator: " ")
            }
        }

        if FileManager.default.fileExists(atPath: assetStagingRoot.path) {
            let assetTarget = try LibraryOperationTarget.capture(
                role: .extractedAssets,
                originalURL: assetStagingRoot,
                stagedURL: assetDestination
            )
            exactTargets.append(assetTarget)
            let fullReservation = try capacityReservation(
                isoBytes: totalBytes,
                extractedBytes: extractedByteCount,
                reserve: options.minimumFreeSpaceReserve
            )
            _ = try await operationJournal.setPreparedTargets(
                operationID,
                targets: exactTargets,
                reservedCapacityBytes: fullReservation
            )
            guard !FileManager.default.fileExists(atPath: assetDestination.path) else {
                throw ServiceError.importFailed("The managed extraction destination already exists.")
            }
            try FileManager.default.moveItem(at: assetStagingRoot, to: assetDestination)
            try synchronizeMove(
                from: assetStagingRoot.deletingLastPathComponent(),
                to: assetDestination.deletingLastPathComponent()
            )
            try assetTarget.verifyCurrentTarget(at: assetDestination)
            try faultInjector(.importAssetsMoved)
        }
        _ = try await operationJournal.transition(operationID, to: .validated, targets: exactTargets)
        try faultInjector(.validatedPersisted)
        try Task.checkCancellation()

        if let preferredName = options.preferredDisplayName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !preferredName.isEmpty {
            classification.displayName = String(preferredName.prefix(120))
        }
        if classification.family != .unknown,
           classification.recipeID == nil,
           classification.recommendation == nil {
            classification.recommendation = "No validated bundled recipe and release match was recorded for this image."
        }
        var image = ManagedBootImage(
            id: imageID,
            originalFilename: safeFilename,
            storedFilename: destinationURL.lastPathComponent,
            byteCount: totalBytes,
            sha256: digest,
            importedAt: Date(),
            classification: classification,
            state: classification.family == .unknown ? .unsupported : .actionRequired,
            statusMessage: inspectionMessage ?? classification.recommendation,
            sourceIntegrityState: .verified,
            sourceIntegrity: SourceIntegrityRecord(byteCount: totalBytes, sha256: digest),
            extractedAssetIntegrityState: classification.requiredRelativePaths.isEmpty ? .unverified : .failed
        )
        if inspectionMessage == nil, classification.family != .unknown {
            let endpoint = try PXECore.HTTPServerEndpoint(address: PXECore.IPv4Address("192.0.2.1"), port: 8080)
            let readiness = try await activeReadinessValidator().assess(
                image: image,
                libraryRoot: root,
                endpoint: endpoint,
                requireRecordedIntegrity: false
            )
            if readiness.isReady {
                image.state = .ready
                image.statusMessage = nil
                image.sourceIntegrity = readiness.sourceIntegrity
                image.sourceIntegrityState = .verified
                image.extractedAssetIntegrity = readiness.assetIntegrity
                image.extractedAssetIntegrityState = .verified
            } else {
                image.state = .actionRequired
                image.statusMessage = classification.recommendation ?? readiness.message
                image.extractedAssetIntegrityState = .failed
            }
        }

        await progress?(ImportProgress(phase: .cataloging, bytesCopied: totalBytes, totalBytes: totalBytes))
        try Task.checkCancellation()
        catalog.revision &+= 1
        catalog.images.append(image)
        if publicationRequired {
            let publicationBytes = try BootScriptPublisher.worstCaseSnapshotByteCount(for: catalog)
            try ensureAdditionalCapacity(
                for: publicationBytes,
                reserve: options.minimumFreeSpaceReserve,
                purpose: "publish the immutable boot generation"
            )
            let libraryReservation = try capacityReservation(
                isoBytes: totalBytes,
                extractedBytes: extractedByteCount,
                reserve: options.minimumFreeSpaceReserve
            )
            let (fullReservation, overflow) = libraryReservation.addingReportingOverflow(publicationBytes)
            guard !overflow else {
                throw ServiceError.importFailed("The import and publication capacity exceeds the supported range.")
            }
            _ = try await operationJournal.updateCapacityReservation(
                operationID,
                reservedCapacityBytes: fullReservation
            )
        }
        catalogCommitAttempted = true
        try await catalogStore.save(catalog)
        try faultInjector(.catalogSaved)
        cachedCatalog = catalog
        _ = try await operationJournal.transition(
            operationID,
            to: .catalogCommitted,
            catalogRevision: catalog.revision
        )
        try faultInjector(.catalogCommittedPersisted)
        _ = try await operationJournal.transition(operationID, to: .publicationPending)
        try faultInjector(.publicationPendingPersisted)
        if !publicationRequired {
            _ = try await operationJournal.transition(
                operationID,
                to: .published,
                message: "No retained boot generation required publication."
            )
            let cleanup = try await operationJournal.transition(
                operationID,
                to: .cleanupPending,
                message: "Import working-path cleanup was durably staged."
            )
            try faultInjector(.cleanupPendingPersisted)
            try removeImportWorkingPaths(cleanup)
            try faultInjector(.cleanupCompleted)
            _ = try await operationJournal.transition(operationID, to: .complete)
        }
        await progress?(ImportProgress(phase: .complete, bytesCopied: totalBytes, totalBytes: totalBytes))
        return image
        } catch {
            if catalogCommitAttempted {
                let authoritativeCatalog: ImageCatalog
                do {
                    authoritativeCatalog = try await catalogStore.load()
                } catch let reloadError {
                    _ = try? await operationJournal.noteRetry(
                        operationID,
                        message: "Catalog commit outcome is unknown; rollback is fail-stopped: \(reloadError.localizedDescription)"
                    )
                    throw ServiceError.importFailed(
                        "The catalog commit outcome could not be established. Import cleanup is paused for startup reconciliation."
                    )
                }
                let record = try requireOperationRecord(operationID, await operationJournal.record(operationID))
                if try await queryOperationCommitVisibility(record, in: authoritativeCatalog),
                   let authoritativeImage = authoritativeCatalog.images.first(where: { $0.id == record.imageID }) {
                    cachedCatalog = authoritativeCatalog
                    do {
                        _ = try await ensurePostCommitJournalState(
                            operationID: operationID,
                            catalogRevision: authoritativeCatalog.revision,
                            error: error
                        )
                    } catch let journalError {
                        _ = try? await operationJournal.noteRetry(
                            operationID,
                            message: "Catalog commit is durable; journal reconciliation remains pending: \(journalError.localizedDescription)"
                        )
                    }
                    await progress?(ImportProgress(phase: .complete, bytesCopied: totalBytes, totalBytes: totalBytes))
                    return authoritativeImage
                }
            }
            do {
                var record = try requireOperationRecord(operationID, await operationJournal.record(operationID))
                if record.stage != .cleanupPending {
                    record = try await operationJournal.transition(
                        operationID,
                        to: .cleanupPending,
                        message: "Import cleanup was durably staged before rollback."
                    )
                    try faultInjector(.cleanupPendingPersisted)
                }
                try removeImportedTargets(record.targets)
                try removeImportWorkingPaths(record)
                try faultInjector(.cleanupCompleted)
                if error is CancellationError {
                    _ = try await operationJournal.recordCancellation(operationID)
                } else {
                    _ = try await operationJournal.recordFailure(
                        operationID,
                        message: error.localizedDescription
                    )
                }
            } catch let cleanupError {
                _ = try? await operationJournal.noteRetry(
                    operationID,
                    message: "Import failed and cleanup remains pending: \(cleanupError.localizedDescription)"
                )
            }
            throw error
        }
    }

    public func removeImage(id _: UUID) async throws -> Bool {
        throw ServiceError.invalidConfiguration(
            "Image removal requires an exact-target preflight and confirmation token."
        )
    }

    public func preflightRemoval(
        _ request: PXECore.ImageRemovalPreflightRequest,
        activeWorkCount: Int,
        now: Date = Date()
    ) async throws -> PXECore.ImageRemovalPreflight {
        try await reconcileLocalOperationsIfNeeded()
        purgeExpiredRemovals(at: now)
        let targets = Set(request.targets)
        var blockers: [String] = []
        if targets.isEmpty { blockers.append("Select at least one exact removal target.") }
        if catalogMutationInProgress { blockers.append("Another library mutation is in progress.") }
        if !(await operationJournal.records(includeTerminal: false)).isEmpty {
            blockers.append("A durable library operation must finish reconciliation before another removal can begin.")
        }
        if activeWorkCount > 0 {
            blockers.append("Active imports, transfers, sessions, or shares must finish before removal.")
        }

        let catalog = try await catalogSnapshot()
        guard let image = catalog.images.first(where: { $0.id == request.imageID }) else {
            return PXECore.ImageRemovalPreflight(
                imageID: request.imageID,
                catalogRevision: catalog.revision,
                resolvedTargets: [],
                blockers: blockers + ["The catalog image no longer exists."]
            )
        }

        var locationListing = try await catalogStore.listImageLocations(for: image.id)
        if locationListing.revision != catalog.revision {
            blockers.append("The image catalog changed while removal targets were being resolved. Refresh and try again.")
        }
        let assetsURL = assetsDirectory.appendingPathComponent(image.id.uuidString, isDirectory: true).standardizedFileURL
        let assetsExist = FileManager.default.fileExists(atPath: assetsURL.path)

        let aggregateManagedRemoval = targets.contains(.managedISOCopy)
        let requestedExactManagedLocationIDs = request.targets.compactMap(\.managedImageLocationID)
        let exactManagedLocationID = requestedExactManagedLocationIDs.count == 1
            ? requestedExactManagedLocationIDs[0]
            : nil
        if requestedExactManagedLocationIDs.count > 1
            || (!requestedExactManagedLocationIDs.isEmpty
                && (aggregateManagedRemoval || targets.count != 1)) {
            blockers.append(
                "Selective managed-copy deletion requires one exact managed location and no other removal scope."
            )
        }

        var managedLocations = locationListing.locations.filter(\.hasManagedCopy)
        if aggregateManagedRemoval,
           managedLocations.contains(where: { $0.ownership == .legacyHybrid }) {
            blockers.append(
                "A legacy combined hybrid location must be normalized into separate managed and referenced "
                + "locations before its managed bytes can be removed."
            )
        }
        if let exactID = exactManagedLocationID {
            guard let exactLocation = locationListing.locations.first(where: { $0.id == exactID }) else {
                blockers.append("The selected managed image location does not belong to this canonical image.")
                return PXECore.ImageRemovalPreflight(
                    imageID: request.imageID,
                    catalogRevision: catalog.revision,
                    resolvedTargets: [],
                    blockers: Array(Set(blockers)).sorted()
                )
            }
            if exactLocation.ownership != .managed {
                blockers.append("Only a normalized PXE Studio-managed copy can be deleted selectively.")
            }
            if exactLocation.isPrimary {
                blockers.append("Select another available managed copy as primary before deleting this copy.")
            }
            if exactLocation.availability != .available {
                blockers.append("Only an available managed copy can be deleted selectively.")
            }
        }
        let selectedManagedIDs = aggregateManagedRemoval
            ? Set(managedLocations.map(\.id))
            : exactManagedLocationID.map { Set([$0]) } ?? []
        var resolvedManaged: [PXECore.ResolvedImageRemovalTarget] = []
        for location in managedLocations where selectedManagedIDs.contains(location.id) {
            guard let filename = location.storedFilename else {
                blockers.append("Managed image location \(location.id.uuidString) has no safe filename.")
                continue
            }
            let url = imagesDirectory.appendingPathComponent(filename).standardizedFileURL
            resolvedManaged.append(.init(
                target: .managedImageLocation(location.id),
                ownership: .pxeStudioManaged,
                exactPath: url.path,
                exists: FileManager.default.fileExists(atPath: url.path)
            ))
        }
        if exactManagedLocationID != nil,
           resolvedManaged.first?.exists != true {
            blockers.append("The selected managed copy is missing or cannot be opened safely.")
        }

        var retainedPrimary: RetainedManagedPrimarySnapshot?
        if exactManagedLocationID != nil, blockers.isEmpty {
            guard let primary = managedLocations.first(where: \.isPrimary),
                  primary.ownership == .managed,
                  primary.availability == .available,
                  !selectedManagedIDs.contains(primary.id),
                  let filename = primary.storedFilename else {
                blockers.append(
                    "A verified available managed primary must remain after selective deletion."
                )
                return PXECore.ImageRemovalPreflight(
                    imageID: request.imageID,
                    catalogRevision: catalog.revision,
                    resolvedTargets: resolvedManaged,
                    blockers: Array(Set(blockers)).sorted()
                )
            }
            do {
                let seal = try await verifyManagedPrimaryCandidate(
                    filename,
                    matches: CanonicalImageContentIdentity(
                        id: image.id,
                        byteCount: image.byteCount,
                        sha256: image.sha256
                    )
                )
                retainedPrimary = RetainedManagedPrimarySnapshot(
                    id: primary.id,
                    storedFilename: filename,
                    seal: seal
                )
            } catch {
                blockers.append(
                    "The retained managed primary could not be verified: \(error.localizedDescription)"
                )
            }
        }

        if blockers.isEmpty,
           resolvedManaged.contains(where: { $0.ownership == .pxeStudioManaged && $0.exists })
            || (targets.contains(.extractedAssets) && assetsExist) {
            do {
                _ = try await BootScriptPublisher(libraryRoot: root)
                    .validatedSelfContainedRetainedGenerationIDs()
            } catch {
                blockers.append(
                    "Managed-byte removal is disabled because every retained generation could not be proven self-contained."
                )
            }
        }
        var resolved: [PXECore.ResolvedImageRemovalTarget] = []
        for target in targets.sorted(by: removalTargetOrder) {
            switch target {
            case .catalogRecord:
                resolved.append(.init(target: .catalogRecord, ownership: .metadata, exists: true))
            case .managedISOCopy, .managedImageLocation:
                break
            case .extractedAssets:
                resolved.append(.init(
                    target: .extractedAssets,
                    ownership: .pxeStudioManaged,
                    exactPath: assetsURL.path,
                    exists: assetsExist
                ))
            case .sourceLocation(let id):
                let exists = locationListing.locations.contains {
                    $0.id == id && $0.hasReferencedFile
                }
                blockers.append(
                    exists
                        ? "Source-location detachment is not yet connected to the authorized removal workflow."
                        : "The selected source location does not belong to this canonical image."
                )
                resolved.append(.init(target: .sourceLocation(id), ownership: .metadata, exists: exists))
            case .userOwnedReferencedFile(let id):
                blockers.append("A user-owned referenced source file is never deleted by catalog removal.")
                resolved.append(.init(target: .userOwnedReferencedFile(id), ownership: .userOwned, exists: false))
            }
        }
        resolved.append(contentsOf: resolvedManaged.sorted {
            ($0.exactPath ?? "", $0.managedImageLocationID?.uuidString ?? "")
                < ($1.exactPath ?? "", $1.managedImageLocationID?.uuidString ?? "")
        })
        if targets.contains(.catalogRecord) {
            let unselectedExistingManaged = managedLocations.filter { location in
                guard !selectedManagedIDs.contains(location.id), let filename = location.storedFilename else {
                    return false
                }
                return FileManager.default.fileExists(
                    atPath: imagesDirectory.appendingPathComponent(filename).standardizedFileURL.path
                )
            }
            if !unselectedExistingManaged.isEmpty {
                blockers.append(
                    "Removing \(locationListing.canonicalDisplayName) also requires an explicit decision for all "
                    + "\(unselectedExistingManaged.count) remaining managed ISO copies."
                )
            }
            if assetsExist, !targets.contains(.extractedAssets) {
                blockers.append("Removing the catalog record also requires an explicit decision for extracted assets.")
            }
        }

        if blockers.isEmpty {
            let refreshedListing = try await catalogStore.listImageLocations(for: image.id)
            let refreshedManaged = refreshedListing.locations
                .filter(\.hasManagedCopy)
                .map(ManagedRemovalLocationSnapshot.init)
            guard refreshedListing.revision == locationListing.revision,
                  refreshedManaged == managedLocations.map(ManagedRemovalLocationSnapshot.init) else {
                blockers.append(
                    "The image locations changed while managed-copy deletion was being verified. Refresh and try again."
                )
                return PXECore.ImageRemovalPreflight(
                    imageID: request.imageID,
                    catalogRevision: catalog.revision,
                    resolvedTargets: resolved,
                    blockers: Array(Set(blockers)).sorted()
                )
            }
            locationListing = refreshedListing
            managedLocations = refreshedListing.locations.filter(\.hasManagedCopy)
        }

        var preflight = PXECore.ImageRemovalPreflight(
            imageID: request.imageID,
            catalogRevision: catalog.revision,
            resolvedTargets: resolved,
            blockers: Array(Set(blockers)).sorted()
        )
        if preflight.blockers.isEmpty {
            let token = UUID()
            let identityStagingRoot = root.appendingPathComponent(
                ".RemovalStaging/\(token.uuidString)",
                isDirectory: true
            )
            do {
                let preparedTargets = try prepareRemovalTargets(
                    preflight.resolvedTargets,
                    image: image,
                    stagingRoot: identityStagingRoot
                )
                if let exactID = exactManagedLocationID {
                    guard let affected = locationListing.locations.first(where: { $0.id == exactID }),
                          let prepared = preparedTargets.first(where: { $0.imageLocationID == exactID }) else {
                        throw ServiceError.invalidConfiguration(
                            "The exact managed-copy consequence could not be bound to its filesystem identity."
                        )
                    }
                    let consequence = PXECore.ManagedCopyRemovalConsequence(
                        canonicalDisplayName: locationListing.canonicalDisplayName,
                        affectedLocation: PXECore.ImageLocationDisclosure(affected),
                        remainingLocations: locationListing.locations
                            .filter { $0.id != exactID }
                            .map(PXECore.ImageLocationDisclosure.init),
                        reclaimedByteCount: prepared.identity.byteCount
                    )
                    try consequence.validate()
                    preflight.managedCopyConsequence = consequence
                }
                preflight.confirmationToken = token
                preflight.expiresAt = now.addingTimeInterval(60)
                if pendingRemovals.count >= 32, let oldest = pendingRemovals.keys.first {
                    pendingRemovals.removeValue(forKey: oldest)
                }
                pendingRemovals[token] = PendingRemoval(
                    preflight: preflight,
                    targets: targets,
                    managedLocations: managedLocations.map(ManagedRemovalLocationSnapshot.init),
                    preparedTargets: preparedTargets,
                    retainedPrimary: retainedPrimary
                )
            } catch {
                preflight.blockers = [
                    "A managed removal target could not be bound to an immutable file identity: "
                    + error.localizedDescription
                ]
            }
        }
        return preflight
    }

    public func executeRemoval(
        confirmationToken: UUID,
        operationID: UUID,
        activeWorkCount: Int,
        publicationRequired: Bool = false,
        now: Date = Date()
    ) async throws -> PXECore.ImageRemovalAuditResult {
        try await reconcileLocalOperationsIfNeeded()
        if let replayed = try await replayedRemovalResult(operationID: operationID) {
            return replayed
        }
        try await requireNoPendingOperation()
        guard !catalogMutationInProgress else {
            throw ServiceError.importFailed("Another library change is already in progress.")
        }
        guard activeWorkCount == 0 else {
            throw ServiceError.invalidConfiguration("Active work appeared after removal preflight; run preflight again.")
        }
        guard let pending = pendingRemovals.removeValue(forKey: confirmationToken),
              let expiresAt = pending.preflight.expiresAt,
              expiresAt >= now else {
            throw ServiceError.invalidConfiguration("The removal confirmation is missing or expired; run preflight again.")
        }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }
        var catalog = try await catalogSnapshot()
        guard catalog.revision == pending.preflight.catalogRevision else {
            throw ServiceError.invalidConfiguration("The catalog changed after removal preflight; run it again.")
        }
        guard let index = catalog.images.firstIndex(where: { $0.id == pending.preflight.imageID }) else {
            throw ServiceError.invalidConfiguration("The catalog image no longer exists.")
        }
        let image = catalog.images[index]
        let currentLocationListing = try await catalogStore.listImageLocations(for: image.id)
        let currentManagedLocations = currentLocationListing.locations
            .filter(\.hasManagedCopy)
            .map(ManagedRemovalLocationSnapshot.init)
        guard currentLocationListing.revision == pending.preflight.catalogRevision,
              currentManagedLocations == pending.managedLocations else {
            throw ServiceError.invalidConfiguration(
                "The image locations changed after removal preflight; run preflight again."
            )
        }
        if let retainedPrimary = pending.retainedPrimary {
            guard currentLocationListing.locations.first(where: \.isPrimary)?.id
                    == retainedPrimary.id else {
                throw ServiceError.invalidConfiguration(
                    "The retained managed primary identity changed after removal preflight; run it again."
                )
            }
            try verifyRetainedManagedPrimary(retainedPrimary)
        }
        let stagingRoot = root.appendingPathComponent(".RemovalStaging/\(operationID.uuidString)", isDirectory: true)
        let exactTargets = try prepareConfirmedRemovalTargets(
            pending.preparedTargets,
            stagingRoot: stagingRoot
        )
        try Task.checkCancellation()
        try await operationJournal.begin(LibraryOperationRecord(
            id: operationID,
            kind: .removeImage,
            imageID: image.id,
            sourceFilename: image.originalFilename,
            targets: exactTargets,
            publicationRequired: publicationRequired,
            catalogRecordRemovalRequested: pending.targets.contains(.catalogRecord),
            expectedCatalogRevision: catalog.revision &+ 1,
            requestedAt: now
        ))
        try faultInjector(.requestedPersisted)
        var catalogCommitAttempted = false
        do {
            try Task.checkCancellation()
            try faultInjector(.removalTargetsPrepared)
            try Task.checkCancellation()
            try stageRemovalTargets(exactTargets)
            _ = try await operationJournal.transition(operationID, to: .staged)
            try exactTargets.forEach { try $0.verifyCurrentTarget(at: URL(fileURLWithPath: $0.stagedPath)) }
            try faultInjector(.removalTargetsStaged)
            try Task.checkCancellation()
            _ = try await operationJournal.transition(operationID, to: .validated)
            try faultInjector(.validatedPersisted)
            try Task.checkCancellation()

            let removedManagedLocationIDs = Set(pending.preflight.resolvedTargets.compactMap { target in
                target.ownership == .pxeStudioManaged ? target.managedImageLocationID : nil
            })
            let exactRequestedManagedLocationIDs = Set(
                pending.targets.compactMap(\.managedImageLocationID)
            )
            let aggregateManagedRemoval = pending.targets.contains(.managedISOCopy)
            guard removedManagedLocationIDs.isEmpty
                    || aggregateManagedRemoval
                    || removedManagedLocationIDs == exactRequestedManagedLocationIDs else {
                throw ServiceError.invalidConfiguration(
                    "The confirmed managed image locations do not match the requested exact deletion scope."
                )
            }
            if pending.targets.contains(.catalogRecord) {
                catalog.images.remove(at: index)
            } else {
                if pending.targets.contains(.managedISOCopy), !removedManagedLocationIDs.isEmpty {
                    catalog.images[index].sourceIntegrityState = .failed
                    catalog.images[index].state = .actionRequired
                    catalog.images[index].statusMessage = "The managed ISO copy was explicitly deleted."
                }
                if pending.targets.contains(.extractedAssets) {
                    catalog.images[index].extractedAssetIntegrityState = .failed
                    catalog.images[index].state = .actionRequired
                    catalog.images[index].statusMessage = "Extracted boot assets were explicitly deleted."
                }
            }
            catalog.revision &+= 1
            let catalogMutation: ImageRemovalCatalogMutation
            if pending.targets.contains(.catalogRecord) {
                catalogMutation = .none
            } else if aggregateManagedRemoval {
                catalogMutation = .aggregateManagedCopy(
                    imageID: image.id,
                    locationIDs: removedManagedLocationIDs
                )
            } else if exactRequestedManagedLocationIDs.count == 1,
                      let exactLocationID = exactRequestedManagedLocationIDs.first {
                catalogMutation = .selectiveManagedCopy(
                    imageID: image.id,
                    locationID: exactLocationID
                )
            } else {
                catalogMutation = .none
            }
            catalogCommitAttempted = true
            try await catalogStore.saveAfterImageRemoval(
                catalog,
                mutation: catalogMutation
            )
            try faultInjector(.catalogSaved)
            cachedCatalog = catalog
            _ = try await operationJournal.transition(
                operationID,
                to: .catalogCommitted,
                catalogRevision: catalog.revision
            )
            try faultInjector(.catalogCommittedPersisted)
            _ = try await operationJournal.transition(operationID, to: .publicationPending)
            try faultInjector(.publicationPendingPersisted)
        } catch {
            if catalogCommitAttempted {
                let authoritativeCatalog: ImageCatalog
                do {
                    authoritativeCatalog = try await catalogStore.load()
                } catch let reloadError {
                    _ = try? await operationJournal.noteRetry(
                        operationID,
                        message: "Catalog removal outcome is unknown; rollback is fail-stopped: \(reloadError.localizedDescription)"
                    )
                    throw ServiceError.invalidConfiguration(
                        "The catalog removal outcome could not be established. Cleanup is paused for startup reconciliation."
                    )
                }
                let record = try requireOperationRecord(operationID, await operationJournal.record(operationID))
                if try await queryOperationCommitVisibility(record, in: authoritativeCatalog) {
                    cachedCatalog = authoritativeCatalog
                    do {
                        _ = try await ensurePostCommitJournalState(
                            operationID: operationID,
                            catalogRevision: authoritativeCatalog.revision,
                            error: error
                        )
                    } catch let journalError {
                        _ = try? await operationJournal.noteRetry(
                            operationID,
                            message: "Catalog removal is durable; journal reconciliation remains pending: \(journalError.localizedDescription)"
                        )
                    }
                    return removalAuditResult(
                        operationID: operationID,
                        imageID: image.id,
                        removedTargets: pending.preflight.resolvedTargets,
                        catalogRevision: authoritativeCatalog.revision,
                        cleanupPending: true,
                        message: "Catalog removal committed; publication remains pending: \(error.localizedDescription)"
                    )
                }
            }
            let record = await operationJournal.record(operationID)
            do {
                if let record, record.stage != .cleanupPending {
                    _ = try await operationJournal.transition(operationID, to: .cleanupPending)
                }
                if let record { try restoreRemovalTargets(record.targets) }
                if error is CancellationError {
                    _ = try await operationJournal.recordCancellation(operationID)
                } else {
                    _ = try await operationJournal.recordFailure(
                        operationID,
                        message: error.localizedDescription
                    )
                }
            } catch let recoveryError {
                _ = try? await operationJournal.noteRetry(
                    operationID,
                    message: "\(error.localizedDescription) Recovery remains pending: \(recoveryError.localizedDescription)"
                )
            }
            throw error
        }

        if !publicationRequired {
            do {
                _ = try await operationJournal.transition(
                    operationID,
                    to: .published,
                    message: "No active boot generation required publication."
                )
                _ = try await operationJournal.transition(operationID, to: .cleanupPending)
                try faultInjector(.cleanupPendingPersisted)
                let record = try requireOperationRecord(operationID, await operationJournal.record(operationID))
                try removeCommittedTargets(record.targets)
                try faultInjector(.cleanupCompleted)
                _ = try await operationJournal.transition(operationID, to: .complete)
            } catch {
                _ = try? await operationJournal.noteRetry(operationID, message: error.localizedDescription)
            }
        }
        let operation = try requireOperationRecord(operationID, await operationJournal.record(operationID))
        return removalAuditResult(
            operationID: operationID,
            imageID: image.id,
            removedTargets: pending.preflight.resolvedTargets,
            catalogRevision: catalog.revision,
            cleanupPending: operation.stage != .complete,
            message: operation.stage == .complete
                ? "The exact confirmed removal targets were committed."
                : "Catalog removal committed; publication and retained-generation cleanup remain pending."
        )
    }

    private func reconcileOperation(
        _ original: LibraryOperationRecord,
        publish: PublicationHandler?
    ) async throws {
        var record = try requireOperationRecord(original.id, await operationJournal.record(original.id))
        // Read catalog truth only after this operation has entered the shared
        // mutation lane. A snapshot captured before an in-flight commit must
        // never authorize destructive rollback of that commit's files.
        let catalog = try await catalogStore.load()
        if record.stage == .requested || record.stage == .staged || record.stage == .validated {
            if try await queryOperationCommitVisibility(record, in: catalog) {
                if record.stage == .requested {
                    record = try await operationJournal.transition(
                        record.id,
                        to: .staged,
                        message: "Startup found durable filesystem effects."
                    )
                }
                if record.stage == .staged {
                    record = try await operationJournal.transition(
                        record.id,
                        to: .validated,
                        message: "Startup verified the catalog commit evidence."
                    )
                }
                if record.stage == .validated {
                    record = try await operationJournal.transition(
                        record.id,
                        to: .catalogCommitted,
                        catalogRevision: record.expectedCatalogRevision ?? catalog.revision,
                        message: "Startup reconciled the durable catalog commit."
                    )
                }
            } else {
                if record.stage != .cleanupPending {
                    record = try await operationJournal.transition(
                        record.id,
                        to: .cleanupPending,
                        message: "Startup is rolling back pre-commit filesystem effects."
                    )
                }
                switch record.kind {
                case .removeImage:
                    try restoreRemovalTargets(record.targets)
                case .importImage:
                    try removeImportedTargets(record.targets)
                    try removeImportWorkingPaths(record)
                }
                _ = try await operationJournal.recordFailure(
                    record.id,
                    message: "The process stopped before the catalog commit; staged effects were recovered."
                )
                return
            }
        }

        record = try requireOperationRecord(record.id, await operationJournal.record(record.id))
        if record.stage == .catalogCommitted {
            record = try await operationJournal.transition(record.id, to: .publicationPending)
        }
        if record.stage == .publicationPending {
            if record.publicationRequired {
                guard let publish else { return }
                do {
                    let receipt = try await publish(catalog, record)
                    guard record.kind != .removeImage || record.targets.isEmpty
                            || receipt.payloadsAreSelfContained else {
                        _ = try await operationJournal.noteRetry(
                            record.id,
                            message: "Publication did not prove self-contained retained payloads; destructive cleanup remains pending."
                        )
                        return
                    }
                    record = try await operationJournal.recordPublication(record.id, receipt: receipt)
                } catch {
                    _ = try await operationJournal.noteRetry(
                        record.id,
                        message: "Catalog commit is durable; publication retry failed: \(error.localizedDescription)"
                    )
                    return
                }
            } else {
                record = try await operationJournal.transition(
                    record.id,
                    to: .published,
                    message: "No retained boot generation required publication."
                )
            }
        }
        if record.stage == .published {
            let message = record.kind == .removeImage
                ? "Destructive cleanup is staged before deletion."
                : "Import working-path cleanup is durably staged."
            record = try await operationJournal.transition(
                record.id,
                to: .cleanupPending,
                message: message
            )
            try faultInjector(.cleanupPendingPersisted)
        }
        if record.stage == .cleanupPending {
            if record.catalogRevision == nil {
                switch record.kind {
                case .removeImage:
                    try restoreRemovalTargets(record.targets)
                case .importImage:
                    try removeImportedTargets(record.targets)
                    try removeImportWorkingPaths(record)
                }
                _ = try await operationJournal.recordFailure(
                    record.id,
                    message: "Pre-commit cleanup completed during startup reconciliation."
                )
                return
            }
            switch record.kind {
            case .importImage:
                try removeImportWorkingPaths(record)
            case .removeImage:
                if record.publicationRequired, !record.targets.isEmpty,
                   record.publicationReceipt?.payloadsAreSelfContained != true {
                    _ = try await operationJournal.noteRetry(
                        record.id,
                        message: "Cleanup is fail-closed: retained generations have no authoritative self-contained-payload proof."
                    )
                    return
                }
                try removeCommittedTargets(record.targets)
            }
            try faultInjector(.cleanupCompleted)
            _ = try await operationJournal.transition(record.id, to: .complete)
        }
    }

    private func queryOperationCommitVisibility(
        _ operation: LibraryOperationRecord,
        in catalog: ImageCatalog
    ) async throws -> Bool {
        if let expected = operation.expectedCatalogRevision, catalog.revision < expected { return false }
        switch operation.kind {
        case .importImage:
            guard let image = catalog.images.first(where: { $0.id == operation.imageID }) else { return false }
            guard let iso = operation.targets.first(where: { $0.role == .managedISO }) else { return true }
            return image.sha256 == iso.identity.sha256 && image.byteCount == iso.identity.byteCount
        case .removeImage:
            if operation.catalogRecordRemovalRequested {
                return !catalog.images.contains(where: { $0.id == operation.imageID })
            }
            guard let image = catalog.images.first(where: { $0.id == operation.imageID }) else { return false }
            let managedTargets = operation.targets.filter { $0.role == .managedISO }
            let managedLocationIDs = Set(managedTargets.compactMap(\.imageLocationID))
            let sourceMatches: Bool
            if !managedTargets.isEmpty, managedLocationIDs.count == managedTargets.count {
                sourceMatches = try await catalogStore.managedRemovalCommitIsVisible(
                    imageID: operation.imageID,
                    expectedCatalogRevision: operation.expectedCatalogRevision,
                    locationIDs: managedLocationIDs,
                    requireAvailableManagedPrimary: image.sourceIntegrityState != .failed
                )
            } else {
                sourceMatches = managedTargets.isEmpty || image.sourceIntegrityState == .failed
            }
            let assetsMatch = !operation.targets.contains(where: { $0.role == .extractedAssets })
                || image.extractedAssetIntegrityState == .failed
            return sourceMatches && assetsMatch
        }
    }

    /// A daemon command can be retried after process restart, after its in-memory
    /// response cache has disappeared. The durable operation ID is therefore the
    /// idempotency key: adopt a committed import instead of beginning another
    /// copy with a different image identity.
    private func replayedImportResult(
        operationID: UUID,
        sourceFilename: String
    ) async throws -> ManagedBootImage? {
        guard let record = await operationJournal.record(operationID) else { return nil }
        guard record.kind == .importImage, record.sourceFilename == sourceFilename else {
            throw ServiceError.invalidConfiguration(
                "The command ID is already journaled for a different library operation."
            )
        }
        let catalog = try await catalogStore.load()
        let commitVisible = try await queryOperationCommitVisibility(record, in: catalog)
        if record.stage == .failed {
            guard !commitVisible else {
                throw ServiceError.catalogCorrupt(
                    "A terminal pre-commit import journal record conflicts with a committed catalog image."
                )
            }
            throw ServiceError.importFailed(
                record.terminalDisposition == .cancelled
                    ? "The previous import with this command ID was cancelled before commit; submit a new command ID to retry."
                    : "The previous import attempt with this command ID failed before commit; submit a new command ID to retry."
            )
        }
        if commitVisible,
           let image = catalog.images.first(where: { $0.id == record.imageID }) {
            cachedCatalog = catalog
            return image
        }
        if record.stage.isTerminal {
            throw ServiceError.catalogCorrupt(
                "A completed import journal record has no matching committed catalog image."
            )
        }
        throw ServiceError.busy(retryAfterMilliseconds: 500)
    }

    private func replayedRemovalResult(
        operationID: UUID
    ) async throws -> PXECore.ImageRemovalAuditResult? {
        guard let record = await operationJournal.record(operationID) else { return nil }
        guard record.kind == .removeImage else {
            throw ServiceError.invalidConfiguration(
                "The command ID is already journaled for a different library operation."
            )
        }
        if record.stage == .failed {
            throw ServiceError.invalidConfiguration(
                "The previous removal with this command ID was recovered before commit; run preflight again with a new command ID."
            )
        }
        let catalog = try await catalogStore.load()
        let commitVisible = try await queryOperationCommitVisibility(record, in: catalog)
        guard commitVisible, let catalogRevision = record.catalogRevision else {
            if record.stage.isTerminal {
                throw ServiceError.catalogCorrupt(
                    "A completed removal journal record has no matching committed catalog state."
                )
            }
            throw ServiceError.busy(retryAfterMilliseconds: 500)
        }
        var resolvedTargets: [PXECore.ResolvedImageRemovalTarget] = []
        if record.catalogRecordRemovalRequested {
            resolvedTargets.append(.init(target: .catalogRecord, ownership: .metadata, exists: true))
        }
        for target in record.targets {
            let removalTarget: PXECore.ResolvedImageRemovalTargetKind
            if target.role == .managedISO,
               let locationID = target.imageLocationID
                    ?? managedLocationID(fromStagedPath: target.stagedPath) {
                removalTarget = .managedImageLocation(locationID)
            } else {
                removalTarget = target.role == .managedISO ? .managedISOCopy : .extractedAssets
            }
            resolvedTargets.append(.init(
                target: removalTarget,
                ownership: .pxeStudioManaged,
                exactPath: target.originalPath,
                exists: true
            ))
        }
        let cleanupPending = record.stage != .complete
        return removalAuditResult(
            operationID: record.id,
            imageID: record.imageID,
            removedTargets: resolvedTargets,
            catalogRevision: catalogRevision,
            cleanupPending: cleanupPending,
            message: cleanupPending
                ? "The prior catalog removal is durable; publication or cleanup remains pending."
                : "The prior exact-target removal completed successfully."
        )
    }

    private func managedLocationID(fromStagedPath path: String) -> UUID? {
        let name = URL(fileURLWithPath: path).lastPathComponent
        let prefix = "managed-"
        let suffix = ".iso"
        guard name.hasPrefix(prefix), name.hasSuffix(suffix) else { return nil }
        let start = name.index(name.startIndex, offsetBy: prefix.count)
        let end = name.index(name.endIndex, offsetBy: -suffix.count)
        return UUID(uuidString: String(name[start..<end]))
    }

    private func prepareRemovalTargets(
        _ resolved: [PXECore.ResolvedImageRemovalTarget],
        image: ManagedBootImage,
        stagingRoot: URL
    ) throws -> [LibraryOperationTarget] {
        var targets: [LibraryOperationTarget] = []
        var originalPaths = Set<String>()
        var stagedPaths = Set<String>()
        for (index, disclosed) in resolved.enumerated() where disclosed.ownership == .pxeStudioManaged {
            guard let exactPath = disclosed.exactPath else {
                throw ServiceError.invalidConfiguration("A managed removal target has no disclosed exact path.")
            }
            let original = URL(fileURLWithPath: exactPath).standardizedFileURL
            let currentlyExists = FileManager.default.fileExists(atPath: original.path)
            guard currentlyExists == disclosed.exists else {
                throw ServiceError.invalidConfiguration(
                    "A managed removal target changed after preflight; run preflight again."
                )
            }
            guard disclosed.exists else { continue }
            guard originalPaths.insert(original.path).inserted else {
                throw ServiceError.invalidConfiguration("A managed removal target was disclosed more than once.")
            }

            switch disclosed.target {
            case .managedImageLocation(let locationID):
                try validateManagedRemovalTarget(original, root: imagesDirectory, expectedType: S_IFREG)
                let staged = stagingRoot.appendingPathComponent("managed-\(locationID.uuidString).iso")
                guard stagedPaths.insert(staged.path).inserted else {
                    throw ServiceError.invalidConfiguration("Managed removal staging identities are not unique.")
                }
                targets.append(try LibraryOperationTarget.capture(
                    role: .managedISO,
                    originalURL: original,
                    stagedURL: staged,
                    imageLocationID: locationID
                ))
            case .managedISOCopy:
                try validateManagedRemovalTarget(original, root: imagesDirectory, expectedType: S_IFREG)
                let staged = stagingRoot.appendingPathComponent("managed-legacy-\(index).iso")
                guard stagedPaths.insert(staged.path).inserted else {
                    throw ServiceError.invalidConfiguration("Managed removal staging identities are not unique.")
                }
                targets.append(try LibraryOperationTarget.capture(
                    role: .managedISO,
                    originalURL: original,
                    stagedURL: staged
                ))
            case .extractedAssets:
                let expected = assetsDirectory
                    .appendingPathComponent(image.id.uuidString, isDirectory: true)
                    .standardizedFileURL
                guard original == expected else {
                    throw ServiceError.unsafePath("The disclosed extracted-assets target changed identity.")
                }
                try validateManagedRemovalTarget(original, root: assetsDirectory, expectedType: S_IFDIR)
                let staged = stagingRoot.appendingPathComponent("assets", isDirectory: true)
                guard stagedPaths.insert(staged.path).inserted else {
                    throw ServiceError.invalidConfiguration("Managed removal staging identities are not unique.")
                }
                targets.append(try LibraryOperationTarget.capture(
                    role: .extractedAssets,
                    originalURL: original,
                    stagedURL: staged
                ))
            case .catalogRecord, .sourceLocation, .userOwnedReferencedFile:
                throw ServiceError.invalidConfiguration(
                    "A non-managed removal target was incorrectly authorized for filesystem deletion."
                )
            }
        }
        return targets.sorted { $0.role.rawValue < $1.role.rawValue }
    }

    private func prepareConfirmedRemovalTargets(
        _ preparedTargets: [LibraryOperationTarget],
        stagingRoot: URL
    ) throws -> [LibraryOperationTarget] {
        var stagedPaths = Set<String>()
        return try preparedTargets.map { prepared in
            let original = URL(fileURLWithPath: prepared.originalPath).standardizedFileURL
            switch prepared.role {
            case .managedISO:
                try validateManagedRemovalTarget(original, root: imagesDirectory, expectedType: S_IFREG)
            case .extractedAssets:
                try validateManagedRemovalTarget(original, root: assetsDirectory, expectedType: S_IFDIR)
            }
            try prepared.verifyCurrentTarget(at: original)

            let component = URL(fileURLWithPath: prepared.stagedPath).lastPathComponent
            let staged = stagingRoot
                .appendingPathComponent(component, isDirectory: prepared.role == .extractedAssets)
                .standardizedFileURL
            guard stagedPaths.insert(staged.path).inserted else {
                throw ServiceError.invalidConfiguration("Managed removal staging identities are not unique.")
            }
            return LibraryOperationTarget(
                role: prepared.role,
                originalPath: prepared.originalPath,
                stagedPath: staged.path,
                identity: prepared.identity,
                imageLocationID: prepared.imageLocationID
            )
        }
    }

    private func stageRemovalTargets(_ targets: [LibraryOperationTarget]) throws {
        guard !targets.isEmpty else { return }
        let stagingRoot = URL(fileURLWithPath: targets[0].stagedPath).deletingLastPathComponent()
        let stagingParent = stagingRoot.deletingLastPathComponent().standardizedFileURL
        guard stagingParent == root.appendingPathComponent(".RemovalStaging", isDirectory: true).standardizedFileURL else {
            throw LibraryOperationJournalError.unsafeTarget(
                "A removal staging target escaped the managed staging root."
            )
        }
        try Self.createOrValidateManagedDirectory(stagingParent)
        try Self.createOrValidateManagedDirectory(stagingRoot)
        try synchronizeDirectory(at: stagingRoot.deletingLastPathComponent())
        for target in targets {
            let original = URL(fileURLWithPath: target.originalPath)
            let staged = URL(fileURLWithPath: target.stagedPath)
            try target.verifyCurrentTarget(at: original)
            guard !FileManager.default.fileExists(atPath: staged.path) else {
                throw LibraryOperationJournalError.targetChanged(
                    "The removal staging target already exists: \(staged.path)."
                )
            }
            try FileManager.default.moveItem(at: original, to: staged)
            try synchronizeMove(from: original.deletingLastPathComponent(), to: staged.deletingLastPathComponent())
            try target.verifyCurrentTarget(at: staged)
        }
    }

    private func restoreRemovalTargets(_ targets: [LibraryOperationTarget]) throws {
        for target in targets.reversed() {
            let original = URL(fileURLWithPath: target.originalPath)
            let staged = URL(fileURLWithPath: target.stagedPath)
            let originalExists = FileManager.default.fileExists(atPath: original.path)
            let stagedExists = FileManager.default.fileExists(atPath: staged.path)
            if stagedExists {
                guard !originalExists else {
                    throw LibraryOperationJournalError.targetChanged(
                        "Both the original and staged removal targets exist; automatic recovery stopped."
                    )
                }
                try target.verifyCurrentTarget(at: staged)
                try FileManager.default.createDirectory(
                    at: original.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try FileManager.default.moveItem(at: staged, to: original)
                try synchronizeMove(from: staged.deletingLastPathComponent(), to: original.deletingLastPathComponent())
                try target.verifyCurrentTarget(at: original)
            } else if originalExists {
                try target.verifyCurrentTarget(at: original)
            } else {
                throw LibraryOperationJournalError.targetChanged(
                    "Neither the original nor staged removal target exists; automatic recovery stopped."
                )
            }
        }
        try removeEmptyRemovalStagingParents(for: targets)
    }

    private func removeCommittedTargets(_ targets: [LibraryOperationTarget]) throws {
        for target in targets {
            let original = URL(fileURLWithPath: target.originalPath)
            let staged = URL(fileURLWithPath: target.stagedPath)
            guard !FileManager.default.fileExists(atPath: original.path) else {
                throw LibraryOperationJournalError.targetChanged(
                    "A committed removal target unexpectedly reappeared at its original path."
                )
            }
            guard FileManager.default.fileExists(atPath: staged.path) else { continue }
            try target.verifyCurrentTarget(at: staged)
            try FileManager.default.removeItem(at: staged)
            try synchronizeDirectory(at: staged.deletingLastPathComponent())
        }
        try removeEmptyRemovalStagingParents(for: targets)
    }

    private func removeImportedTargets(_ targets: [LibraryOperationTarget]) throws {
        for target in targets {
            let candidates = Set([target.originalPath, target.stagedPath])
            for path in candidates where FileManager.default.fileExists(atPath: path) {
                let url = URL(fileURLWithPath: path)
                try target.verifyCurrentTarget(at: url)
                try FileManager.default.removeItem(at: url)
                try synchronizeDirectory(at: url.deletingLastPathComponent())
            }
        }
    }

    private func removeImportWorkingPaths(_ operation: LibraryOperationRecord) throws {
        let expectedTemporary = imagesDirectory
            .appendingPathComponent(".import-\(operation.imageID.uuidString).tmp")
            .standardizedFileURL
        let expectedStaging = root
            .appendingPathComponent(".ImportStaging/\(operation.id.uuidString)", isDirectory: true)
            .standardizedFileURL
        for path in operation.workingPaths {
            let url = URL(fileURLWithPath: path).standardizedFileURL
            let expectedType: mode_t
            if url.path == expectedTemporary.path {
                expectedType = S_IFREG
            } else if url.path == expectedStaging.path {
                expectedType = S_IFDIR
                let stagingParent = expectedStaging.deletingLastPathComponent()
                if FileManager.default.fileExists(atPath: stagingParent.path) {
                    try Self.validateExistingManagedDirectory(stagingParent)
                }
            } else {
                throw LibraryOperationJournalError.unsafeTarget(
                    "An import working path does not match its journal identity."
                )
            }
            var info = stat()
            if lstat(url.path, &info) != 0 {
                if errno == ENOENT { continue }
                throw LibraryOperationJournalError.persistenceFailed(
                    "Could not inspect an import working path: \(String(cString: strerror(errno)))."
                )
            }
            guard info.st_mode & S_IFMT == expectedType,
                  info.st_uid == geteuid(),
                  info.st_mode & mode_t(0o022) == 0 else {
                throw LibraryOperationJournalError.targetChanged(
                    "An import working path changed owner or filesystem type; cleanup stopped."
                )
            }
            try FileManager.default.removeItem(at: url)
            try synchronizeDirectory(at: url.deletingLastPathComponent())
        }
    }

    private func removeEmptyRemovalStagingParents(for targets: [LibraryOperationTarget]) throws {
        guard let first = targets.first else { return }
        let operationRoot = URL(fileURLWithPath: first.stagedPath).deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: operationRoot.path),
           try FileManager.default.contentsOfDirectory(atPath: operationRoot.path).isEmpty {
            try FileManager.default.removeItem(at: operationRoot)
            try synchronizeDirectory(at: operationRoot.deletingLastPathComponent())
        }
    }

    private func synchronizeMove(from sourceDirectory: URL, to destinationDirectory: URL) throws {
        try synchronizeDirectory(at: sourceDirectory)
        if sourceDirectory.standardizedFileURL != destinationDirectory.standardizedFileURL {
            try synchronizeDirectory(at: destinationDirectory)
        }
    }

    private func synchronizeDirectory(at directory: URL) throws {
        let descriptor = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            throw LibraryOperationJournalError.persistenceFailed(
                "Could not open a mutation directory for synchronization: \(String(cString: strerror(errno)))."
            )
        }
        defer { close(descriptor) }
        guard fsync(descriptor) == 0 else {
            throw LibraryOperationJournalError.persistenceFailed(
                "Could not synchronize a mutation directory: \(String(cString: strerror(errno)))."
            )
        }
    }

    private func ensurePostCommitJournalState(
        operationID: UUID,
        catalogRevision: UInt64,
        error: Error
    ) async throws -> LibraryOperationRecord {
        var record = try requireOperationRecord(operationID, await operationJournal.record(operationID))
        if record.stage == .requested {
            record = try await operationJournal.transition(operationID, to: .staged)
        }
        if record.stage == .staged {
            record = try await operationJournal.transition(operationID, to: .validated)
        }
        if record.stage == .validated {
            record = try await operationJournal.transition(
                operationID,
                to: .catalogCommitted,
                catalogRevision: catalogRevision
            )
        }
        if record.stage == .catalogCommitted {
            record = try await operationJournal.transition(operationID, to: .publicationPending)
        }
        return try await operationJournal.noteRetry(
            operationID,
            message: "Catalog commit is durable; later work remains pending: \(error.localizedDescription)"
        )
    }

    private func requireOperationRecord(
        _ operationID: UUID,
        _ record: LibraryOperationRecord?
    ) throws -> LibraryOperationRecord {
        guard let record else { throw LibraryOperationJournalError.missingOperation(operationID) }
        return record
    }

    private func removalAuditResult(
        operationID: UUID,
        imageID: UUID,
        removedTargets: [PXECore.ResolvedImageRemovalTarget],
        catalogRevision: UInt64,
        cleanupPending: Bool,
        message: String
    ) -> PXECore.ImageRemovalAuditResult {
        PXECore.ImageRemovalAuditResult(
            operationID: operationID,
            imageID: imageID,
            removedTargets: removedTargets,
            catalogRevision: catalogRevision,
            cleanupPending: cleanupPending,
            message: message
        )
    }

    public func assetResolver() throws -> SafeAssetResolver {
        try SafeAssetResolver(root: root)
    }

    private func ensureCapacity(for byteCount: Int64, reserve: Int64) throws {
        let required = try capacityReservation(isoBytes: byteCount, extractedBytes: 0, reserve: reserve)
        if let available = try availableCapacity(root),
           available < required {
            throw ServiceError.importFailed("Not enough free space to copy this ISO while preserving the configured reserve.")
        }
    }

    private func ensureAdditionalCapacity(
        for byteCount: Int64,
        reserve: Int64,
        purpose: String
    ) throws {
        let required = try capacityReservation(isoBytes: byteCount, extractedBytes: 0, reserve: reserve)
        if let available = try availableCapacity(root),
           available < required {
            throw ServiceError.importFailed(
                "Not enough free space to \(purpose) while preserving the configured reserve."
            )
        }
    }

    private func capacityReservation(
        isoBytes: Int64,
        extractedBytes: Int64,
        reserve: Int64
    ) throws -> Int64 {
        var total: Int64 = 0
        for value in [max(0, isoBytes), max(0, extractedBytes), max(0, reserve)] {
            let (sum, overflow) = total.addingReportingOverflow(value)
            guard !overflow else {
                throw ServiceError.importFailed("The requested import capacity exceeds the supported range.")
            }
            total = sum
        }
        return total
    }

    private func copyAndHash(
        input: FileHandle,
        destination: URL,
        totalBytes: Int64,
        progress: ProgressHandler?
    ) async throws -> String {
        guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
            throw ServiceError.importFailed("Could not create the managed ISO copy.")
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
        let output = try FileHandle(forWritingTo: destination)
        defer {
            try? output.close()
        }

        try input.seek(toOffset: 0)
        var hasher = SHA256()
        var copied: Int64 = 0
        let chunkSize: Int64 = 4 * 1_024 * 1_024
        while copied < totalBytes {
            try Task.checkCancellation()
            let requested = Int(min(chunkSize, totalBytes - copied))
            guard let data = try input.read(upToCount: requested), !data.isEmpty else {
                throw ServiceError.importFailed("The ISO became shorter while it was being imported.")
            }
            hasher.update(data: data)
            try output.write(contentsOf: data)
            copied += Int64(data.count)
            await progress?(ImportProgress(phase: .copying, bytesCopied: copied, totalBytes: totalBytes))
        }
        if let trailing = try input.read(upToCount: 1), !trailing.isEmpty {
            throw ServiceError.importFailed("The ISO grew while it was being imported.")
        }
        var finalStat = stat()
        guard fstat(input.fileDescriptor, &finalStat) == 0,
              Int64(finalStat.st_size) == totalBytes else {
            throw ServiceError.importFailed("The ISO size changed while it was being imported.")
        }
        try output.synchronize()
        guard copied == totalBytes else {
            throw ServiceError.importFailed("The ISO changed while it was being imported.")
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func extractRequiredAssets(
        _ paths: [String],
        mountedAt mountRoot: URL,
        destinationRoot: URL,
        reserve: Int64
    ) throws -> Int64 {
        guard !paths.isEmpty else { return 0 }
        let sourceResolver = try SafeAssetResolver(root: mountRoot)
        let operationStagingRoot = destinationRoot.deletingLastPathComponent().standardizedFileURL
        let importStagingRoot = operationStagingRoot.deletingLastPathComponent().standardizedFileURL
        guard importStagingRoot == root.appendingPathComponent(".ImportStaging", isDirectory: true).standardizedFileURL else {
            throw ServiceError.unsafePath("The import extraction staging path escaped its managed root.")
        }
        try Self.createOrValidateManagedDirectory(importStagingRoot)
        try Self.createOrValidateManagedDirectory(operationStagingRoot)
        try Self.createOrValidateManagedDirectory(destinationRoot)
        do {
            var totalAssetBytes: Int64 = 0
            var sources: [(path: String, url: URL)] = []
            for path in paths {
                let source = try sourceResolver.resolve(relativePath: path)
                let sourceBytes = try regularNonEmptyFileSize(source, relativePath: path, root: mountRoot)
                let (newTotal, overflow) = totalAssetBytes.addingReportingOverflow(sourceBytes)
                guard !overflow else {
                    throw ServiceError.importFailed("Required ISO asset sizes exceed the supported range.")
                }
                totalAssetBytes = newTotal
                sources.append((path, source))
            }
            do {
                try ensureCapacity(for: totalAssetBytes, reserve: reserve)
            } catch {
                throw ImportCapacityReservationError(message: error.localizedDescription)
            }
            for (path, source) in sources {
                let destination = destinationRoot.appendingPathComponent(path)
                try FileManager.default.createDirectory(
                    at: destination.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try FileManager.default.copyItem(at: source, to: destination)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
                try synchronizeRegularFile(at: destination)
                try synchronizeDirectory(at: destination.deletingLastPathComponent())
            }
            try Self.makeTreePrivate(destinationRoot)
            try synchronizeDirectory(at: destinationRoot)
            return totalAssetBytes
        } catch {
            try? FileManager.default.removeItem(at: destinationRoot)
            throw error
        }
    }

    private func synchronizeRegularFile(at url: URL) throws {
        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            throw LibraryOperationJournalError.persistenceFailed(
                "Could not open an imported file for synchronization: \(String(cString: strerror(errno)))."
            )
        }
        defer { close(descriptor) }
        if fcntl(descriptor, F_FULLFSYNC) == 0 { return }
        let fullSyncError = errno
        guard fullSyncError == EINVAL || fullSyncError == ENOTSUP || fullSyncError == ENOTTY,
              fsync(descriptor) == 0 else {
            throw LibraryOperationJournalError.persistenceFailed(
                "Could not synchronize an imported file: \(String(cString: strerror(errno)))."
            )
        }
    }

    private func regularNonEmptyFileSize(_ url: URL, relativePath: String, root: URL) throws -> Int64 {
        _ = try PXECore.ManagedRelativePath(relativePath)
        var current = root.standardizedFileURL
        let components = relativePath.split(separator: "/").map(String.init)
        for (index, component) in components.enumerated() {
            current.appendPathComponent(component)
            var info = stat()
            guard lstat(current.path, &info) == 0,
                  info.st_mode & S_IFMT != S_IFLNK else {
                throw ServiceError.importFailed("A required ISO asset is missing or is a symbolic link.")
            }
            if index < components.count - 1 {
                guard info.st_mode & S_IFMT == S_IFDIR else {
                    throw ServiceError.importFailed("A required ISO asset path is not a directory.")
                }
            } else {
                guard info.st_mode & S_IFMT == S_IFREG, info.st_size > 0,
                      current.standardizedFileURL == url.standardizedFileURL else {
                    throw ServiceError.importFailed("A required ISO asset is not a regular non-empty file.")
                }
                return Int64(info.st_size)
            }
        }
        throw ServiceError.importFailed("A required ISO asset path is invalid.")
    }

    private func purgeExpiredRemovals(at now: Date) {
        pendingRemovals = pendingRemovals.filter { _, pending in
            guard let expiresAt = pending.preflight.expiresAt else { return false }
            return expiresAt >= now
        }
    }

    private func removalTargetOrder(_ lhs: PXECore.ImageRemovalTarget, _ rhs: PXECore.ImageRemovalTarget) -> Bool {
        removalTargetRank(lhs) < removalTargetRank(rhs)
    }

    private func removalTargetRank(_ target: PXECore.ImageRemovalTarget) -> Int {
        switch target {
        case .catalogRecord: 0
        case .sourceLocation: 1
        case .managedISOCopy: 2
        case .managedImageLocation: 3
        case .extractedAssets: 4
        case .userOwnedReferencedFile: 5
        }
    }

    private func validateManagedRemovalTarget(_ url: URL, root: URL, expectedType: mode_t) throws {
        let canonicalRoot = root.standardizedFileURL
        let candidate = url.standardizedFileURL
        let prefix = canonicalRoot.path.hasSuffix("/") ? canonicalRoot.path : canonicalRoot.path + "/"
        guard candidate.path.hasPrefix(prefix) else {
            throw ServiceError.unsafePath("A managed removal target escaped its owned root.")
        }
        var rootInfo = stat()
        guard lstat(canonicalRoot.path, &rootInfo) == 0,
              rootInfo.st_mode & S_IFMT == S_IFDIR else {
            throw ServiceError.unsafePath("A managed removal root changed type or became a symbolic link.")
        }
        var info = stat()
        guard lstat(candidate.path, &info) == 0,
              info.st_mode & S_IFMT == expectedType else {
            throw ServiceError.unsafePath("A managed removal target changed type or became a symbolic link.")
        }
    }

    private static func createOrValidateManagedDirectory(_ url: URL) throws {
        var before = stat()
        if lstat(url.path, &before) != 0 {
            guard errno == ENOENT else {
                throw ServiceError.invalidConfiguration(
                    "The managed library directory could not be inspected: \(String(cString: strerror(errno)))."
                )
            }
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        }
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == geteuid(),
              metadata.st_mode & mode_t(0o022) == 0 else {
            throw ServiceError.invalidConfiguration(
                "The managed library requires owner-controlled, non-symlink directories that are not group/world writable."
            )
        }
    }

    private static func makeTreePrivate(_ root: URL) throws {
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [])
        var directories = [root]
        try rejectExtendedAccessControlList(at: root)
        while let url = enumerator?.nextObject() as? URL {
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0, metadata.st_uid == geteuid() else {
                throw ServiceError.invalidConfiguration("An imported managed asset has unsafe ownership.")
            }
            try rejectExtendedAccessControlList(at: url)
            switch metadata.st_mode & S_IFMT {
            case S_IFDIR:
                directories.append(url)
            case S_IFREG:
                guard metadata.st_nlink == 1, chmod(url.path, 0o600) == 0 else {
                    throw ServiceError.invalidConfiguration("An imported managed asset could not be made private.")
                }
            default:
                throw ServiceError.invalidConfiguration("An imported managed asset has an unsupported filesystem type.")
            }
        }
        for directory in directories.sorted(by: { $0.pathComponents.count > $1.pathComponents.count }) {
            guard chmod(directory.path, 0o700) == 0 else {
                throw ServiceError.invalidConfiguration("An imported managed asset directory could not be made private.")
            }
        }
    }

    private static func validateExistingManagedDirectory(_ url: URL) throws {
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == geteuid(),
              metadata.st_mode & mode_t(0o022) == 0 else {
            throw LibraryOperationJournalError.unsafeTarget(
                "A managed staging ancestor changed owner, mode, or filesystem type."
            )
        }
    }
}
