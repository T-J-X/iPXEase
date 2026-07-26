import CryptoKit
import Darwin
import Foundation
import PXECore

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
    private struct PendingRemoval {
        var preflight: PXECore.ImageRemovalPreflight
        var targets: Set<PXECore.ImageRemovalTarget>
    }
    private var pendingRemovals: [UUID: PendingRemoval] = [:]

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
        var catalog = try await catalogStore.load()
        var changed = false
        let endpoint = try PXECore.HTTPServerEndpoint(address: PXECore.IPv4Address("192.0.2.1"), port: 8080)
        for index in catalog.images.indices where catalog.images[index].state == .ready {
            let assessment = BootReadinessValidator().assess(
                image: catalog.images[index],
                libraryRoot: root,
                endpoint: endpoint,
                requireRecordedIntegrity: true
            )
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
    public func removeLibrarySource(id: UUID) async throws -> Bool {
        try await catalogStore.removeLibrarySource(id: id)
    }

    public func commitLibrarySourceScan(_ result: PXECore.LibrarySourceScanResult) async throws {
        try await catalogStore.commitLibrarySourceScan(result)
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
            let readiness = BootReadinessValidator().assess(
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
        catalog.revision &+= 1
        catalog.images.append(image)
        try await catalogStore.save(catalog)
        cachedCatalog = catalog
        shouldRemoveDestination = false
        await progress?(ImportProgress(phase: .complete, bytesCopied: totalBytes, totalBytes: totalBytes))
        return image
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
        purgeExpiredRemovals(at: now)
        let targets = Set(request.targets)
        var blockers: [String] = []
        if targets.isEmpty { blockers.append("Select at least one exact removal target.") }
        if catalogMutationInProgress { blockers.append("Another library mutation is in progress.") }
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

        let isoURL = imagesDirectory.appendingPathComponent(image.storedFilename).standardizedFileURL
        let assetsURL = assetsDirectory.appendingPathComponent(image.id.uuidString, isDirectory: true).standardizedFileURL
        let isoExists = FileManager.default.fileExists(atPath: isoURL.path)
        let assetsExist = FileManager.default.fileExists(atPath: assetsURL.path)
        var resolved: [PXECore.ResolvedImageRemovalTarget] = []
        for target in targets.sorted(by: removalTargetOrder) {
            switch target {
            case .catalogRecord:
                resolved.append(.init(target: target, ownership: .metadata, exists: true))
            case .managedISOCopy:
                resolved.append(.init(
                    target: target,
                    ownership: .pxeStudioManaged,
                    exactPath: isoURL.path,
                    exists: isoExists
                ))
            case .extractedAssets:
                resolved.append(.init(
                    target: target,
                    ownership: .pxeStudioManaged,
                    exactPath: assetsURL.path,
                    exists: assetsExist
                ))
            case .sourceLocation:
                blockers.append("Source-location removal requires an ImageLocation record from the V2 source schema.")
                resolved.append(.init(target: target, ownership: .metadata, exists: false))
            case .userOwnedReferencedFile:
                blockers.append("A user-owned referenced source file is never deleted by catalog removal.")
                resolved.append(.init(target: target, ownership: .userOwned, exists: false))
            }
        }
        if targets.contains(.catalogRecord) {
            if isoExists, !targets.contains(.managedISOCopy) {
                blockers.append("Removing the catalog record also requires an explicit decision for its managed ISO copy.")
            }
            if assetsExist, !targets.contains(.extractedAssets) {
                blockers.append("Removing the catalog record also requires an explicit decision for extracted assets.")
            }
        }

        var preflight = PXECore.ImageRemovalPreflight(
            imageID: request.imageID,
            catalogRevision: catalog.revision,
            resolvedTargets: resolved,
            blockers: Array(Set(blockers)).sorted()
        )
        if preflight.blockers.isEmpty {
            let token = UUID()
            preflight.confirmationToken = token
            preflight.expiresAt = now.addingTimeInterval(60)
            if pendingRemovals.count >= 32, let oldest = pendingRemovals.keys.first {
                pendingRemovals.removeValue(forKey: oldest)
            }
            pendingRemovals[token] = PendingRemoval(preflight: preflight, targets: targets)
        }
        return preflight
    }

    public func executeRemoval(
        confirmationToken: UUID,
        operationID: UUID,
        activeWorkCount: Int,
        now: Date = Date()
    ) async throws -> PXECore.ImageRemovalAuditResult {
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
        let stagingRoot = root.appendingPathComponent(".RemovalStaging/\(operationID.uuidString)", isDirectory: true)
        var staged: [(original: URL, staged: URL)] = []
        do {
            if pending.targets.contains(.managedISOCopy) {
                let isoURL = imagesDirectory.appendingPathComponent(image.storedFilename).standardizedFileURL
                if FileManager.default.fileExists(atPath: isoURL.path) {
                    try validateManagedRemovalTarget(isoURL, root: imagesDirectory, expectedType: S_IFREG)
                    let stagedURL = stagingRoot.appendingPathComponent("managed.iso")
                    try FileManager.default.createDirectory(at: stagingRoot, withIntermediateDirectories: true)
                    try FileManager.default.moveItem(at: isoURL, to: stagedURL)
                    staged.append((isoURL, stagedURL))
                }
            }
            if pending.targets.contains(.extractedAssets) {
                let assetsURL = assetsDirectory.appendingPathComponent(image.id.uuidString, isDirectory: true).standardizedFileURL
                if FileManager.default.fileExists(atPath: assetsURL.path) {
                    try validateManagedRemovalTarget(assetsURL, root: assetsDirectory, expectedType: S_IFDIR)
                    let stagedURL = stagingRoot.appendingPathComponent("assets", isDirectory: true)
                    try FileManager.default.createDirectory(at: stagingRoot, withIntermediateDirectories: true)
                    try FileManager.default.moveItem(at: assetsURL, to: stagedURL)
                    staged.append((assetsURL, stagedURL))
                }
            }

            if pending.targets.contains(.catalogRecord) {
                catalog.images.remove(at: index)
            } else {
                if pending.targets.contains(.managedISOCopy) {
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
            try await catalogStore.save(catalog)
            cachedCatalog = catalog
        } catch {
            for item in staged.reversed() where FileManager.default.fileExists(atPath: item.staged.path) {
                try? FileManager.default.createDirectory(
                    at: item.original.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try? FileManager.default.moveItem(at: item.staged, to: item.original)
            }
            try? FileManager.default.removeItem(at: stagingRoot)
            throw error
        }

        var cleanupPending = false
        if FileManager.default.fileExists(atPath: stagingRoot.path) {
            do { try FileManager.default.removeItem(at: stagingRoot) }
            catch { cleanupPending = true }
        }
        return PXECore.ImageRemovalAuditResult(
            operationID: operationID,
            imageID: image.id,
            removedTargets: pending.preflight.resolvedTargets,
            catalogRevision: catalog.revision,
            cleanupPending: cleanupPending,
            message: cleanupPending
                ? "Catalog removal committed; managed staging cleanup remains pending."
                : "The exact confirmed removal targets were committed."
        )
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

    private func extractRequiredAssets(_ paths: [String], mountedAt mountRoot: URL, imageID: UUID) throws {
        guard !paths.isEmpty else { return }
        let sourceResolver = try SafeAssetResolver(root: mountRoot)
        let destinationRoot = assetsDirectory.appendingPathComponent(imageID.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: destinationRoot, withIntermediateDirectories: true)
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
            try ensureCapacity(for: totalAssetBytes, reserve: 0)
            for (path, source) in sources {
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
        case .extractedAssets: 3
        case .userOwnedReferencedFile: 4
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
}
