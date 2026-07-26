import CryptoKit
import Darwin
import Foundation

public actor ManagedLibrary {
    public typealias ProgressHandler = @Sendable (ImportProgress) async -> Void

    public let root: URL
    public let imagesDirectory: URL
    public let assetsDirectory: URL
    private let catalogStore: CatalogStore
    private let classifier: any ISOClassifying
    private let mounter: (any DiskImageMounting)?
    private let mountLedger: DiskImageMountLedger
    private var cachedCatalog: ImageCatalog?
    private var catalogMutationInProgress = false

    public init(
        root: URL,
        classifier: any ISOClassifying = BundledISOClassifier(),
        mounter: (any DiskImageMounting)? = HDIUtilDiskImageMounter()
    ) throws {
        guard root.isFileURL, root.path.hasPrefix("/") else {
            throw ServiceError.invalidConfiguration("The managed library requires an absolute local path.")
        }
        self.root = root.standardizedFileURL
        self.imagesDirectory = self.root.appendingPathComponent("Images", isDirectory: true)
        self.assetsDirectory = self.root.appendingPathComponent("Assets", isDirectory: true)
        self.catalogStore = CatalogStore(catalogURL: self.root.appendingPathComponent("catalog.sqlite3"))
        self.classifier = classifier
        self.mounter = mounter
        self.mountLedger = try DiskImageMountLedger(
            ledgerURL: self.root.deletingLastPathComponent().appendingPathComponent("State/iso-mount.json"),
            allowedImagesRoot: self.imagesDirectory
        )
        try FileManager.default.createDirectory(at: self.imagesDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: self.assetsDirectory, withIntermediateDirectories: true)
    }

    public func catalogSnapshot() async throws -> ImageCatalog {
        if let cachedCatalog { return cachedCatalog }
        let catalog = try await catalogStore.load()
        cachedCatalog = catalog
        return catalog
    }

    @discardableResult
    public func importISO(
        from sourceURL: URL,
        options: ImportOptions = ImportOptions(),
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
            progress: progress
        )
    }

    /// Imports from an already-authorized descriptor. The helper never resolves a client-supplied source path.
    @discardableResult
    public func importISO(
        fromReadOnlyFileHandle input: FileHandle,
        originalFilename: String,
        options: ImportOptions = ImportOptions(),
        progress: ProgressHandler? = nil
    ) async throws -> ManagedBootImage {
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
        try ensureCapacity(for: totalBytes, reserve: options.minimumFreeSpaceReserve)

        let imageID = UUID()
        let temporaryURL = imagesDirectory.appendingPathComponent(".import-\(imageID.uuidString).tmp")
        let destinationURL = imagesDirectory.appendingPathComponent("\(imageID.uuidString).iso")
        var shouldRemoveDestination = true
        defer {
            try? FileManager.default.removeItem(at: temporaryURL)
            if shouldRemoveDestination { try? FileManager.default.removeItem(at: destinationURL) }
        }

        let digest = try await copyAndHash(
            input: input,
            destination: temporaryURL,
            totalBytes: totalBytes,
            progress: progress
        )
        try FileManager.default.moveItem(at: temporaryURL, to: destinationURL)

        var catalog = try await catalogSnapshot()
        if let duplicate = catalog.images.first(where: { $0.sha256 == digest && $0.byteCount == totalBytes }) {
            throw ServiceError.importFailed("This ISO is already in the library as \(duplicate.classification.displayName).")
        }

        await progress?(ImportProgress(phase: .inspecting, bytesCopied: totalBytes, totalBytes: totalBytes))
        var classification: ISOClassification
        var inspectionMessage: String?
        var mountedImage: MountedDiskImage?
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
                classification = try await classifier.classify(sourceFilename: safeFilename, mountedAt: mounted.mountPoint)
                if classification.family != .unknown {
                    try extractRequiredAssets(classification.requiredRelativePaths, mountedAt: mounted.mountPoint, imageID: imageID)
                }
            } catch is CancellationError {
                if let mountedImage {
                    if (try? await mounter.unmount(mountedImage)) != nil { try? mountLedger.clear() }
                } else {
                    try? await mountLedger.cleanOrphan()
                }
                throw CancellationError()
            } catch {
                if mountedImage == nil { try? await mountLedger.cleanOrphan() }
                classification = try await classifier.classify(sourceFilename: safeFilename, mountedAt: nil)
                inspectionMessage = "Read-only ISO inspection failed: \(error.localizedDescription)"
            }
        } else {
            classification = try await classifier.classify(sourceFilename: safeFilename, mountedAt: nil)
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

        if let preferredName = options.preferredDisplayName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !preferredName.isEmpty {
            classification.displayName = String(preferredName.prefix(120))
        }
        if classification.family != .unknown,
           classification.recipeID == nil,
           classification.recommendation == nil {
            classification.recommendation = "No validated bundled recipe and release match was recorded for this image."
        }
        let state: ManagedImageState = classification.family == .unknown
            ? .unsupported
            : (inspectionMessage == nil && classification.recommendation == nil && classification.recipeID != nil
                && !classification.requiredRelativePaths.isEmpty
                ? .ready
                : .actionRequired)
        let image = ManagedBootImage(
            id: imageID,
            originalFilename: safeFilename,
            storedFilename: destinationURL.lastPathComponent,
            byteCount: totalBytes,
            sha256: digest,
            importedAt: Date(),
            classification: classification,
            state: state,
            statusMessage: inspectionMessage ?? classification.recommendation
        )

        await progress?(ImportProgress(phase: .cataloging, bytesCopied: totalBytes, totalBytes: totalBytes))
        catalog.revision &+= 1
        catalog.images.append(image)
        try await catalogStore.save(catalog)
        cachedCatalog = catalog
        shouldRemoveDestination = false
        await progress?(ImportProgress(phase: .complete, bytesCopied: totalBytes, totalBytes: totalBytes))
        return image
    }

    public func removeImage(id: UUID) async throws -> Bool {
        guard !catalogMutationInProgress else {
            throw ServiceError.importFailed("Another library change is already in progress.")
        }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }
        var catalog = try await catalogSnapshot()
        guard let index = catalog.images.firstIndex(where: { $0.id == id }) else { return false }
        let image = catalog.images[index]
        let isoURL = try SafeAssetResolver(root: imagesDirectory).resolve(relativePath: image.storedFilename)
        let imageAssets = assetsDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
        try FileManager.default.removeItem(at: isoURL)
        if FileManager.default.fileExists(atPath: imageAssets.path) {
            try FileManager.default.removeItem(at: imageAssets)
        }
        catalog.images.remove(at: index)
        catalog.revision &+= 1
        try await catalogStore.save(catalog)
        cachedCatalog = catalog
        return true
    }

    public func assetResolver() throws -> SafeAssetResolver {
        try SafeAssetResolver(root: root)
    }

    private func ensureCapacity(for byteCount: Int64, reserve: Int64) throws {
        let values = try root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let available = values.volumeAvailableCapacityForImportantUsage,
           available < byteCount + max(0, reserve) {
            throw ServiceError.importFailed("Not enough free space to copy this ISO while preserving the configured reserve.")
        }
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
        let output = try FileHandle(forWritingTo: destination)
        defer {
            try? output.close()
        }

        try input.seek(toOffset: 0)
        var hasher = SHA256()
        var copied: Int64 = 0
        let chunkSize = 4 * 1_024 * 1_024
        while let data = try input.read(upToCount: chunkSize), !data.isEmpty {
            try Task.checkCancellation()
            hasher.update(data: data)
            try output.write(contentsOf: data)
            copied += Int64(data.count)
            await progress?(ImportProgress(phase: .copying, bytesCopied: copied, totalBytes: totalBytes))
        }
        try output.synchronize()
        guard copied == totalBytes else {
            throw ServiceError.importFailed("The ISO changed while it was being imported.")
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func extractRequiredAssets(_ paths: [String], mountedAt mountRoot: URL, imageID: UUID) throws {
        guard !paths.isEmpty else { return }
        let sourceResolver = try SafeAssetResolver(root: mountRoot)
        let destinationRoot = assetsDirectory.appendingPathComponent(imageID.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: destinationRoot, withIntermediateDirectories: true)
        do {
            for path in paths {
                let source = try sourceResolver.resolve(relativePath: path)
                let destination = destinationRoot.appendingPathComponent(path)
                try FileManager.default.createDirectory(
                    at: destination.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try FileManager.default.copyItem(at: source, to: destination)
            }
        } catch {
            try? FileManager.default.removeItem(at: destinationRoot)
            throw error
        }
    }
}
