import CryptoKit
import Darwin
import Foundation
import PXECore

public actor BootScriptPublisher {
    public let libraryRoot: URL
    private let faultInjector: @Sendable (BootPublicationFaultPoint, URL) throws -> Void

    public init(libraryRoot: URL) {
        self.libraryRoot = libraryRoot.standardizedFileURL
        self.faultInjector = { _, _ in }
    }

    init(
        libraryRoot: URL,
        faultInjector: @escaping @Sendable (BootPublicationFaultPoint, URL) throws -> Void
    ) {
        self.libraryRoot = libraryRoot.standardizedFileURL
        self.faultInjector = faultInjector
    }

    /// Builds and validates one complete immutable generation before atomically
    /// changing the only pointer used by boot and asset routes.
    @discardableResult
    public func publish(
        catalog: ImageCatalog,
        serverAddress: String,
        httpPort: Int
    ) throws -> BootPublication {
        guard catalog.schemaVersion == ImageCatalog.currentSchemaVersion else {
            throw ServiceError.invalidConfiguration("The image catalog schema is unsupported for boot publication.")
        }
        let endpoint = try PXECore.HTTPServerEndpoint(
            address: PXECore.IPv4Address(serverAddress),
            port: httpPort
        )
        let store = try BootPublicationStore(libraryRoot: libraryRoot)
        try store.prepareRoots()
        let initialPointers = try store.pointerState()
        let generationID = UUID()
        let stagingURL = try store.createStagingDirectory(generationID: generationID)
        var stagingExists = true
        var committedGenerationURL: URL?
        var pointerUpdatesBegan = false

        do {
            let manifest = try buildGeneration(
                catalog: catalog,
                endpoint: endpoint,
                generationID: generationID,
                stagingURL: stagingURL
            )
            try faultInjector(.afterStaging, stagingURL)
            try sealGeneration(at: stagingURL)
            try faultInjector(.beforeValidation, stagingURL)
            try validateGeneration(
                at: stagingURL,
                expectedManifest: manifest,
                catalog: catalog,
                revalidateCatalog: true
            )
            try store.synchronizeGeneration(at: stagingURL)
            try faultInjector(.afterValidation, stagingURL)

            let generationURL = try store.commit(stagingURL: stagingURL, generationID: generationID)
            stagingExists = false
            committedGenerationURL = generationURL
            try faultInjector(.beforeActivation, generationURL)

            pointerUpdatesBegan = true
            try store.replacePointer(
                named: BootPublicationStore.previousPointerName,
                with: initialPointers.active
            )
            try faultInjector(.afterPreviousPointer, generationURL)
            try store.replacePointer(
                named: BootPublicationStore.activePointerName,
                with: generationID
            )
            try faultInjector(.afterActivation, generationURL)
            try faultInjector(.beforeCleanup, generationURL)

            var retained = Set([generationID])
            if let prior = initialPointers.active { retained.insert(prior) }
            // Activation is already durable. Failure to prune an older,
            // unreferenced generation must not make callers believe the
            // publication failed while the new generation is live. A later
            // publication retries the same bounded cleanup.
            try? store.cleanupGenerations(keeping: retained)
            return BootPublication(
                generationID: generationID,
                previousGenerationID: initialPointers.active,
                catalogRevision: catalog.revision,
                endpoint: endpoint,
                generationURL: generationURL
            )
        } catch {
            let originalError = error
            if pointerUpdatesBegan {
                do {
                    try store.restorePointers(initialPointers)
                } catch {
                    throw ServiceError.invalidConfiguration(
                        "Boot publication failed and the previous generation pointers could not be restored: \(error.localizedDescription)"
                    )
                }
            }
            do {
                if let committedGenerationURL {
                    try store.removeGeneration(at: committedGenerationURL)
                } else if stagingExists {
                    try store.removeStagingDirectory(at: stagingURL)
                }
            } catch {
                throw ServiceError.invalidConfiguration(
                    "Boot publication failed and its unactivated generation could not be removed: \(error.localizedDescription)"
                )
            }
            throw originalError
        }
    }

    /// Restores the retained known-good generation after validating every file
    /// and asset recorded by its immutable manifest.
    @discardableResult
    public func rollbackToPreviousGeneration() throws -> BootPublication {
        let store = try BootPublicationStore(libraryRoot: libraryRoot)
        try store.prepareRoots()
        let initialPointers = try store.pointerState()
        guard let activeID = initialPointers.active,
              let previousID = initialPointers.previous,
              activeID != previousID else {
            throw ServiceError.invalidConfiguration("No distinct previous boot generation is available for rollback.")
        }
        let previous = try store.snapshot(for: previousID)
        try validateGeneration(
            at: previous.generationURL,
            expectedManifest: previous.manifest,
            catalog: nil,
            revalidateCatalog: false
        )

        do {
            try store.replacePointer(named: BootPublicationStore.previousPointerName, with: activeID)
            try store.replacePointer(named: BootPublicationStore.activePointerName, with: previousID)
        } catch {
            do {
                try store.restorePointers(initialPointers)
            } catch {
                throw ServiceError.invalidConfiguration(
                    "Boot rollback failed and the original pointers could not be restored: \(error.localizedDescription)"
                )
            }
            throw error
        }
        return BootPublication(
            generationID: previousID,
            previousGenerationID: activeID,
            catalogRevision: previous.manifest.catalogRevision,
            endpoint: previous.manifest.endpoint,
            generationURL: previous.generationURL
        )
    }

    private func buildGeneration(
        catalog: ImageCatalog,
        endpoint: PXECore.HTTPServerEndpoint,
        generationID: UUID,
        stagingURL: URL
    ) throws -> BootGenerationManifest {
        let imageScriptsRoot = stagingURL.appendingPathComponent("Images", isDirectory: true)
        try FileManager.default.createDirectory(at: imageScriptsRoot, withIntermediateDirectories: false)
        guard chmod(imageScriptsRoot.path, 0o700) == 0 else {
            throw posixFailure("set private staging-directory permissions", code: errno)
        }

        var menuEntries: [PXECore.IPXEMenuEntry] = []
        var scripts: [BootGenerationScript] = []
        var assets: [BootGenerationAsset] = []
        var imageIDs: [UUID] = []

        for image in catalog.images.sorted(by: { $0.id.uuidString < $1.id.uuidString }) where image.state == .ready {
            let readiness = BootReadinessValidator().assess(
                image: image,
                libraryRoot: libraryRoot,
                endpoint: endpoint,
                requireRecordedIntegrity: true
            )
            guard readiness.isReady,
                  let bootEntry = try BootImageScriptFactory.makeBootEntry(
                      image,
                      endpoint: endpoint,
                      libraryRoot: libraryRoot
                  ) else { continue }

            let imageAssets = try collectAssets(for: image)
            let script = try PXECore.IPXEScriptRenderer.renderBootScript(endpoint: endpoint, entry: bootEntry)
            let filename = "\(image.id.uuidString).ipxe"
            let relativePath = "Images/\(filename)"
            let route = "/boot/image/\(filename)"
            scripts.append(try writeScript(
                script,
                route: route,
                relativePath: relativePath,
                generationRoot: stagingURL
            ))
            assets.append(contentsOf: imageAssets)
            imageIDs.append(image.id)
            menuEntries.append(try PXECore.IPXEMenuEntry(
                id: "image-\(image.id.uuidString.lowercased())",
                title: image.classification.displayName,
                subtitle: image.classification.version,
                scriptPath: PXECore.ManagedRelativePath("boot/image/\(filename)")
            ))
        }

        let menu = try PXECore.IPXEScriptRenderer.renderMenu(
            endpoint: endpoint,
            entries: menuEntries,
            title: "PXE Studio",
            defaultEntryID: menuEntries.first?.id
        )
        scripts.append(try writeScript(
            menu,
            route: "/boot/menu.ipxe",
            relativePath: "menu.ipxe",
            generationRoot: stagingURL
        ))
        scripts.sort { $0.route < $1.route }
        assets.sort { $0.route < $1.route }
        imageIDs.sort { $0.uuidString < $1.uuidString }
        try requireUniqueRoutes(scripts: scripts, assets: assets)

        let manifest = BootGenerationManifest(
            schemaVersion: BootGenerationManifest.currentSchemaVersion,
            generationID: generationID,
            createdAt: Date(),
            catalogSchemaVersion: catalog.schemaVersion,
            catalogRevision: catalog.revision,
            endpoint: endpoint,
            imageIDs: imageIDs,
            scripts: scripts,
            assets: assets
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try writePrivateFile(
            try encoder.encode(manifest),
            to: stagingURL.appendingPathComponent(BootPublicationStore.manifestFilename)
        )
        return manifest
    }

    private func collectAssets(for image: ManagedBootImage) throws -> [BootGenerationAsset] {
        var result: [BootGenerationAsset] = []
        let sourceRelativePath = "Images/\(image.storedFilename)"
        let sourceURL = libraryRoot.appendingPathComponent(sourceRelativePath)
        try validateRegularFile(
            sourceURL,
            expectedPermissions: nil,
            expectedByteCount: image.byteCount,
            expectedOwner: geteuid()
        )
        let sourceDigest = try bootPublicationSHA256(of: sourceURL)
        guard sourceDigest == image.sha256,
              image.sourceIntegrity?.byteCount == image.byteCount,
              image.sourceIntegrity?.sha256 == sourceDigest else {
            throw ServiceError.invalidConfiguration("The source ISO changed while its boot generation was staged.")
        }
        result.append(BootGenerationAsset(
            route: "/assets/\(image.id.uuidString)/source.iso",
            relativePath: sourceRelativePath,
            byteCount: image.byteCount,
            sha256: sourceDigest
        ))

        let assetRoot = libraryRoot.appendingPathComponent("Assets/\(image.id.uuidString)", isDirectory: true)
        try validateAssetDirectory(assetRoot)
        var enumerationError: Error?
        let enumerator = FileManager.default.enumerator(
            at: assetRoot,
            includingPropertiesForKeys: nil,
            options: [],
            errorHandler: { _, error in
                enumerationError = error
                return false
            }
        )
        while let url = enumerator?.nextObject() as? URL {
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0 else {
                throw posixFailure("inspect a published asset", code: errno)
            }
            let relativePath = try relativePath(of: url, beneath: assetRoot)
            _ = try PXECore.ManagedRelativePath(relativePath)
            switch metadata.st_mode & S_IFMT {
            case S_IFDIR:
                try validateAssetDirectory(url)
            case S_IFREG:
                try validateRegularFile(
                    url,
                    expectedPermissions: nil,
                    expectedByteCount: Int64(metadata.st_size),
                    expectedOwner: geteuid()
                )
                guard metadata.st_size > 0 else {
                    throw ServiceError.invalidConfiguration("Published boot assets must not be empty.")
                }
                result.append(BootGenerationAsset(
                    route: "/assets/\(image.id.uuidString)/\(relativePath)",
                    relativePath: "Assets/\(image.id.uuidString)/\(relativePath)",
                    byteCount: Int64(metadata.st_size),
                    sha256: try bootPublicationSHA256(of: url)
                ))
            default:
                throw ServiceError.invalidConfiguration(
                    "Published asset trees may contain only owner-controlled directories and regular files."
                )
            }
        }
        if let enumerationError { throw enumerationError }

        let recorded = Dictionary(
            uniqueKeysWithValues: (image.extractedAssetIntegrity ?? []).map { ($0.relativePath, $0) }
        )
        for requiredPath in image.classification.requiredRelativePaths {
            guard let asset = result.first(where: {
                $0.relativePath == "Assets/\(image.id.uuidString)/\(requiredPath)"
            }), let expected = recorded[requiredPath],
            asset.byteCount == expected.byteCount,
            asset.sha256 == expected.sha256 else {
                throw ServiceError.invalidConfiguration(
                    "A required boot asset changed while its generation was staged."
                )
            }
        }
        return result
    }

    private func writeScript(
        _ script: String,
        route: String,
        relativePath: String,
        generationRoot: URL
    ) throws -> BootGenerationScript {
        let data = Data(script.utf8)
        guard data.count <= 1 * 1_024 * 1_024 else {
            throw ServiceError.invalidConfiguration("A generated iPXE script is unexpectedly large.")
        }
        let destination = generationRoot.appendingPathComponent(relativePath)
        try writePrivateFile(data, to: destination)
        return BootGenerationScript(
            route: route,
            relativePath: relativePath,
            byteCount: data.count,
            sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        )
    }

    private func writePrivateFile(_ data: Data, to destination: URL) throws {
        try data.write(to: destination, options: [.withoutOverwriting])
        guard chmod(destination.path, 0o600) == 0 else {
            throw posixFailure("set private boot-generation staging permissions", code: errno)
        }
    }

    private func sealGeneration(at generationURL: URL) throws {
        let enumerator = FileManager.default.enumerator(
            at: generationURL,
            includingPropertiesForKeys: nil,
            options: []
        )
        var directories = [generationURL]
        while let url = enumerator?.nextObject() as? URL {
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0 else {
                throw posixFailure("inspect a staged boot-generation entry", code: errno)
            }
            switch metadata.st_mode & S_IFMT {
            case S_IFDIR:
                directories.append(url)
            case S_IFREG:
                guard chmod(url.path, 0o444) == 0 else {
                    throw posixFailure("seal a boot-generation file", code: errno)
                }
            default:
                throw ServiceError.invalidConfiguration("A boot generation contains an unsupported filesystem entry.")
            }
        }
        for directory in directories.sorted(by: { $0.pathComponents.count > $1.pathComponents.count }) {
            guard chmod(directory.path, 0o555) == 0 else {
                throw posixFailure("seal a boot-generation directory", code: errno)
            }
        }
    }

    private func validateGeneration(
        at generationURL: URL,
        expectedManifest: BootGenerationManifest,
        catalog: ImageCatalog?,
        revalidateCatalog: Bool
    ) throws {
        let store = try BootPublicationStore(libraryRoot: libraryRoot)
        let decodedManifest = try store.loadManifest(from: generationURL)
        guard decodedManifest == expectedManifest,
              decodedManifest.schemaVersion == BootGenerationManifest.currentSchemaVersion else {
            throw ServiceError.invalidConfiguration("The staged boot-generation manifest changed before activation.")
        }
        if let catalog, decodedManifest.catalogSchemaVersion != catalog.schemaVersion {
            throw ServiceError.invalidConfiguration("The boot generation has the wrong catalog schema version.")
        }
        _ = try PXECore.HTTPServerEndpoint(
            address: decodedManifest.endpoint.address,
            port: decodedManifest.endpoint.port
        )
        try requireUniqueRoutes(scripts: decodedManifest.scripts, assets: decodedManifest.assets)
        try validateManifestRoutes(decodedManifest)
        try validateGenerationTree(at: generationURL, manifest: decodedManifest)
        try validateScripts(at: generationURL, manifest: decodedManifest)
        try validateAssets(decodedManifest.assets)

        if revalidateCatalog, let catalog {
            let catalogImages = Dictionary(uniqueKeysWithValues: catalog.images.map { ($0.id, $0) })
            for imageID in decodedManifest.imageIDs {
                guard let image = catalogImages[imageID], image.state == .ready else {
                    throw ServiceError.invalidConfiguration("A staged image is no longer Ready in the catalog.")
                }
                let readiness = BootReadinessValidator().assess(
                    image: image,
                    libraryRoot: libraryRoot,
                    endpoint: decodedManifest.endpoint,
                    requireRecordedIntegrity: true
                )
                guard readiness.isReady else {
                    throw ServiceError.invalidConfiguration(
                        readiness.message ?? "A staged image failed final boot-readiness validation."
                    )
                }
            }
        }
    }

    private func validateGenerationTree(at root: URL, manifest: BootGenerationManifest) throws {
        try validateSealedDirectory(root)
        let expectedFiles = Set(
            manifest.scripts.map(\.relativePath) + [BootPublicationStore.manifestFilename]
        )
        let expectedDirectories: Set<String> = ["Images"]
        var observedFiles = Set<String>()
        var observedDirectories = Set<String>()
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [])
        while let url = enumerator?.nextObject() as? URL {
            let relativePath = try relativePath(of: url, beneath: root)
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0 else {
                throw posixFailure("inspect the sealed boot generation", code: errno)
            }
            switch metadata.st_mode & S_IFMT {
            case S_IFDIR:
                try validateSealedDirectory(url)
                observedDirectories.insert(relativePath)
            case S_IFREG:
                try validateRegularFile(
                    url,
                    expectedPermissions: 0o444,
                    expectedByteCount: nil,
                    expectedOwner: geteuid()
                )
                observedFiles.insert(relativePath)
            default:
                throw ServiceError.invalidConfiguration("The sealed boot generation contains an unsupported entry.")
            }
        }
        guard observedFiles == expectedFiles, observedDirectories == expectedDirectories else {
            throw ServiceError.invalidConfiguration("The sealed boot generation contains unmanifested content.")
        }
    }

    private func validateScripts(at root: URL, manifest: BootGenerationManifest) throws {
        let allowedRoutes = Set(manifest.scripts.map(\.route) + manifest.assets.map(\.route))
        guard let menuRecord = manifest.scripts.first(where: { $0.route == "/boot/menu.ipxe" }) else {
            throw ServiceError.invalidConfiguration("The boot generation does not contain a menu route.")
        }
        let menuURL = root.appendingPathComponent(menuRecord.relativePath)
        let menu = try String(contentsOf: menuURL, encoding: .utf8)
        for scriptRecord in manifest.scripts {
            let url = root.appendingPathComponent(scriptRecord.relativePath)
            try validateRegularFile(
                url,
                expectedPermissions: 0o444,
                expectedByteCount: Int64(scriptRecord.byteCount),
                expectedOwner: geteuid()
            )
            guard try bootPublicationSHA256(of: url) == scriptRecord.sha256,
                  let script = String(data: try Data(contentsOf: url), encoding: .utf8),
                  script.hasPrefix("#!ipxe\n"),
                  !script.contains("\0"),
                  !script.contains("\r") else {
                throw ServiceError.invalidConfiguration("A generated iPXE script failed immutable digest or syntax validation.")
            }
            for route in try referencedRoutes(in: script, endpoint: manifest.endpoint) {
                guard allowedRoutes.contains(route) else {
                    throw ServiceError.invalidConfiguration(
                        "A generated iPXE script references a route outside its generation manifest."
                    )
                }
            }
            if scriptRecord.route != "/boot/menu.ipxe" {
                guard menu.contains(manifest.endpoint.origin + scriptRecord.route) else {
                    throw ServiceError.invalidConfiguration("The boot menu omits a generated image script.")
                }
            }
        }
    }

    private func validateManifestRoutes(_ manifest: BootGenerationManifest) throws {
        let imageIDs = Set(manifest.imageIDs)
        guard imageIDs.count == manifest.imageIDs.count else {
            throw ServiceError.invalidConfiguration("A boot generation contains duplicate image identifiers.")
        }

        let expectedScriptRoutes = Set(
            ["/boot/menu.ipxe"] + imageIDs.map { "/boot/image/\($0.uuidString).ipxe" }
        )
        guard Set(manifest.scripts.map(\.route)) == expectedScriptRoutes else {
            throw ServiceError.invalidConfiguration("The boot-generation script routes do not match its image set.")
        }
        for script in manifest.scripts {
            let expectedPath: String
            if script.route == "/boot/menu.ipxe" {
                expectedPath = "menu.ipxe"
            } else {
                let filename = String(script.route.dropFirst("/boot/image/".count))
                expectedPath = "Images/\(filename)"
            }
            guard script.relativePath == expectedPath else {
                throw ServiceError.invalidConfiguration("A boot-generation script has a mismatched route and path.")
            }
        }

        var sourceRoutes = Set<String>()
        for asset in manifest.assets {
            guard asset.route.hasPrefix("/assets/") else {
                throw ServiceError.invalidConfiguration("A boot-generation asset has an invalid route prefix.")
            }
            let routeRemainder = String(asset.route.dropFirst("/assets/".count))
            let parts = routeRemainder.split(separator: "/", maxSplits: 1).map(String.init)
            guard parts.count == 2,
                  let imageID = UUID(uuidString: parts[0]),
                  imageID.uuidString == parts[0],
                  imageIDs.contains(imageID) else {
                throw ServiceError.invalidConfiguration("A boot-generation asset route has an invalid image identity.")
            }
            let routedPath = try PXECore.ManagedRelativePath(parts[1])
            _ = try PXECore.ManagedRelativePath(asset.relativePath)
            if routedPath.rawValue == "source.iso" {
                let storedPath = try PXECore.ManagedRelativePath(asset.relativePath)
                guard storedPath.components.count == 2, storedPath.components.first == "Images" else {
                    throw ServiceError.invalidConfiguration("A source ISO route has an invalid managed path.")
                }
                sourceRoutes.insert(asset.route)
            } else {
                guard asset.relativePath == "Assets/\(imageID.uuidString)/\(routedPath.rawValue)" else {
                    throw ServiceError.invalidConfiguration("An extracted-asset route has a mismatched managed path.")
                }
            }
        }
        let expectedSourceRoutes = Set(imageIDs.map { "/assets/\($0.uuidString)/source.iso" })
        guard sourceRoutes == expectedSourceRoutes else {
            throw ServiceError.invalidConfiguration("Every published image must have exactly one source ISO route.")
        }
    }

    private func validateAssets(_ assets: [BootGenerationAsset]) throws {
        let resolver = try SafeAssetResolver(root: libraryRoot)
        for asset in assets {
            guard asset.route.hasPrefix("/assets/"), asset.sha256.count == 64, asset.byteCount > 0 else {
                throw ServiceError.invalidConfiguration("The boot-generation asset manifest contains an invalid route.")
            }
            let url = try resolver.resolve(relativePath: asset.relativePath)
            try validateRegularFile(
                url,
                expectedPermissions: nil,
                expectedByteCount: asset.byteCount,
                expectedOwner: geteuid()
            )
            guard try bootPublicationSHA256(of: url) == asset.sha256 else {
                throw ServiceError.invalidConfiguration("A published asset changed before generation activation.")
            }
        }
    }

    private func referencedRoutes(
        in script: String,
        endpoint: PXECore.HTTPServerEndpoint
    ) throws -> Set<String> {
        var routes = Set<String>()
        for tokenSlice in script.split(whereSeparator: { $0.isWhitespace }) {
            let token = String(tokenSlice)
            guard let schemeRange = token.range(of: "http://") else { continue }
            var urlText = String(token[schemeRange.lowerBound...])
            while let last = urlText.last, "\"'()[]{}".contains(last) { urlText.removeLast() }
            guard urlText.hasPrefix(endpoint.origin + "/") else {
                throw ServiceError.invalidConfiguration("A generated iPXE script references an unexpected server origin.")
            }
            let encodedPath = String(urlText.dropFirst(endpoint.origin.count))
            guard let decodedPath = encodedPath.removingPercentEncoding,
                  decodedPath.hasPrefix("/") else {
                throw ServiceError.invalidConfiguration("A generated iPXE script contains a malformed route.")
            }
            routes.insert(decodedPath)
        }
        return routes
    }

    private func requireUniqueRoutes(
        scripts: [BootGenerationScript],
        assets: [BootGenerationAsset]
    ) throws {
        let routes = scripts.map(\.route) + assets.map(\.route)
        guard Set(routes).count == routes.count else {
            throw ServiceError.invalidConfiguration("A boot generation contains duplicate routes.")
        }
    }

    private func validateAssetDirectory(_ url: URL) throws {
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == geteuid(),
              metadata.st_mode & mode_t(0o022) == 0 else {
            throw ServiceError.invalidConfiguration(
                "Published asset directories must be owner-controlled and not group- or world-writable."
            )
        }
    }

    private func validateSealedDirectory(_ url: URL) throws {
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == geteuid(),
              metadata.st_mode & mode_t(0o7777) == 0o555 else {
            throw ServiceError.invalidConfiguration("Boot-generation directories must be sealed with 0555 permissions.")
        }
    }

    private func relativePath(of url: URL, beneath root: URL) throws -> String {
        let rootPath = root.standardizedFileURL.path.hasSuffix("/")
            ? root.standardizedFileURL.path
            : root.standardizedFileURL.path + "/"
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(rootPath) else {
            throw ServiceError.unsafePath("A publication path escaped its managed root.")
        }
        return String(path.dropFirst(rootPath.count))
    }
}
