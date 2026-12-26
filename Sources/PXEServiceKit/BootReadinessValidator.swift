import CryptoKit
import Darwin
import Foundation
import PXECore

public struct BootReadinessAssessment: Sendable, Equatable {
    public var isReady: Bool
    public var message: String?
    public var sourceIntegrity: SourceIntegrityRecord?
    public var assetIntegrity: [ExtractedAssetIntegrityRecord]

    public init(
        isReady: Bool,
        message: String? = nil,
        sourceIntegrity: SourceIntegrityRecord? = nil,
        assetIntegrity: [ExtractedAssetIntegrityRecord] = []
    ) {
        self.isReady = isReady
        self.message = message
        self.sourceIntegrity = sourceIntegrity
        self.assetIntegrity = assetIntegrity
    }
}

public struct BootReadinessValidator: Sendable {
    private let manifest: PXECore.BootRecipeManifest
    private let packID: String?
    private let packVersion: String?
    private let manifestSHA256: String?
    private let requirePackBinding: Bool
    private let windowsMediaQualifications: [WindowsMediaQualification]
    private let interruptionCheck: @Sendable () throws -> Void
    private let sourceURLProvider: @Sendable (ManagedBootImage) -> URL?

    public init(
        manifest: PXECore.BootRecipeManifest = .builtIn,
        packID: String? = nil,
        packVersion: String? = nil,
        manifestSHA256: String? = nil,
        requirePackBinding: Bool = false,
        windowsMediaQualifications: [WindowsMediaQualification] = WindowsMediaQualificationCatalog.builtIn,
        interruptionCheck: @escaping @Sendable () throws -> Void = {},
        sourceURLProvider: @escaping @Sendable (ManagedBootImage) -> URL? = { _ in nil }
    ) {
        self.manifest = manifest
        self.packID = packID
        self.packVersion = packVersion
        self.manifestSHA256 = manifestSHA256
        self.requirePackBinding = requirePackBinding
        self.windowsMediaQualifications = windowsMediaQualifications
        self.interruptionCheck = interruptionCheck
        self.sourceURLProvider = sourceURLProvider
    }

    /// Computes fresh integrity evidence. When `requireRecordedIntegrity` is true,
    /// every computed value must also match the catalog record. This is used before
    /// publishing so stale or replaced assets cannot remain advertised.
    public func assess(
        image: ManagedBootImage,
        libraryRoot: URL,
        endpoint: PXECore.HTTPServerEndpoint,
        requireRecordedIntegrity: Bool
    ) -> BootReadinessAssessment {
        do {
            try interruptionCheck()
        } catch {
            return failed("Boot readiness validation was interrupted.")
        }
        guard !image.classification.supportedFirmware.contains(.secureBootX64) else {
            return failed(
                "Secure Boot remains Action Required: the bundled iPXE 2.0.0 first stage is rooted in Microsoft UEFI CA 2011, and compatible firmware db/dbx plus the complete loaded payload chain still require retained Q2 evidence."
            )
        }
        let windowsDescriptor = WindowsMediaQualificationResolver.resolve(
            image: image, historicalQualifications: windowsMediaQualifications
        )
        let inspectedWindows = windowsDescriptor?.isInspectedSource == true
        guard image.classification.family != .unknown,
              image.classification.recommendation == nil,
              let recipeID = image.classification.recipeID,
              let recipe = manifest.recipes.first(where: { $0.id == recipeID }),
              recipe.readinessTier == .ready || (
                  inspectedWindows && recipe.id == PXECore.BootRecipeManifest.inspectedWindowsRecipeID
                      && recipe.readinessTier == .experimental
              ),
              recipe.installationSourceStrategy != .incomplete,
              image.classification.kernelArguments == recipe.kernelArguments,
              !image.classification.requiredRelativePaths.isEmpty else {
            return failed("A validated recipe, release, and complete boot layout are required.")
        }
        if requirePackBinding {
            guard image.classification.recipePackID == packID,
                  image.classification.recipePackVersion == packVersion,
                  image.classification.recipePackManifestSHA256 == manifestSHA256 else {
                return failed("The image was not validated against the active recipe-pack version.")
            }
        }
        switch image.classification.family {
        case .windows10, .windows11:
            guard recipe.strategy == .windowsWIM,
                  recipe.installationSourceStrategy == .sessionReadOnlySMB,
                  windowsDescriptor != nil,
                  image.classification.kernelArguments == [] else {
                return failed("Exact Windows media metadata from source inspection or a retained qualification, and a session-scoped SMB recipe, are required.")
            }
        default:
            guard recipe.strategy == .linuxKernel else {
                return failed("This recipe's complete boot source strategy is not enabled.")
            }
        }

        do {
            let inspection = try PXECore.ISOInspection(
                volumeLabel: recipeVolumeLabel(for: image.classification.family),
                architecture: coreArchitecture(image.classification.architecture),
                release: image.classification.version,
                rawRelativePaths: image.classification.requiredRelativePaths,
                metadata: inspectedWindows ? [
                    PXECore.BootRecipeManifest.inspectedWindowsMetadataKey:
                        PXECore.BootRecipeManifest.inspectedWindowsMetadataValue,
                ] : [:]
            )
            guard let layoutMatch = PXECore.RecipeMatcher.match(recipe: recipe, inspection: inspection),
                  Set(layoutMatch.resolvedAssets.values.map(\.rawValue)) == Set(image.classification.requiredRelativePaths),
                  let release = image.classification.version,
                  inspectedWindows || recipe.validatedReleasePatterns.contains(where: { releaseMatches($0, release: release) }) else {
                return failed("The image architecture, release, or asset layout does not match its recipe.")
            }
        } catch {
            return failed("The image layout cannot be represented safely: \(error.localizedDescription)")
        }

        do {
            try interruptionCheck()
            let providedSourceURL = sourceURLProvider(image)
            guard let sourceURL = providedSourceURL ?? image.storedFilename.map({
                libraryRoot.appendingPathComponent("Images/\($0)")
            }) else {
                return failed(
                    "Referenced-only media remains Action Required until an explicit preparation workflow establishes boot authority."
                )
            }
            let sourceRoot = providedSourceURL?.deletingLastPathComponent()
                ?? libraryRoot.appendingPathComponent("Images")
            let sourceFile = try inspectRegularFile(sourceURL, containedBy: sourceRoot)
            guard sourceFile.byteCount == image.byteCount else {
                return failed("The managed ISO size no longer matches the catalog.")
            }
            let sourceDigest = try sha256(of: sourceURL)
            guard sourceDigest == image.sha256 else {
                return failed("The managed ISO checksum no longer matches the catalog.")
            }
            let sourceIntegrity = SourceIntegrityRecord(
                byteCount: sourceFile.byteCount,
                sha256: sourceDigest
            )
            if requireRecordedIntegrity {
                guard image.sourceIntegrityState == .verified,
                      let recorded = image.sourceIntegrity,
                      recorded.byteCount == sourceIntegrity.byteCount,
                      recorded.sha256 == sourceIntegrity.sha256 else {
                    return failed("The managed ISO has no matching recorded integrity evidence.")
                }
            }

            let assetRoot = libraryRoot.appendingPathComponent("Assets/\(image.id.uuidString)", isDirectory: true)
            var assets: [ExtractedAssetIntegrityRecord] = []
            for relativePath in image.classification.requiredRelativePaths {
                try interruptionCheck()
                _ = try PXECore.ManagedRelativePath(relativePath)
                let url = assetRoot.appendingPathComponent(relativePath)
                let file = try inspectRegularFile(url, containedBy: assetRoot)
                assets.append(ExtractedAssetIntegrityRecord(
                    relativePath: relativePath,
                    byteCount: file.byteCount,
                    sha256: try sha256(of: url)
                ))
            }
            try interruptionCheck()
            assets.sort { $0.relativePath < $1.relativePath }
            if requireRecordedIntegrity {
                guard image.extractedAssetIntegrityState == .verified,
                      image.extractedAssetIntegrity?.sorted(by: { $0.relativePath < $1.relativePath }) == assets else {
                    return failed("Extracted boot assets are stale or have no matching recorded integrity evidence.")
                }
            }

            guard let entry = try BootImageScriptFactory.makeBootEntry(
                image,
                endpoint: endpoint,
                libraryRoot: libraryRoot,
                recipe: recipe
            ) else {
                return failed("The validated recipe could not produce a complete boot entry.")
            }
            let script = try PXECore.IPXEScriptRenderer.renderBootScript(endpoint: endpoint, entry: entry)
            guard script.hasPrefix("#!ipxe\n"), !script.contains("\0") else {
                return failed("The generated iPXE script failed static validation.")
            }
            return BootReadinessAssessment(
                isReady: true,
                sourceIntegrity: sourceIntegrity,
                assetIntegrity: assets
            )
        } catch {
            return failed("Boot readiness validation failed: \(error.localizedDescription)")
        }
    }

    private func failed(_ message: String) -> BootReadinessAssessment {
        BootReadinessAssessment(isReady: false, message: message)
    }

    private func coreArchitecture(_ architecture: ImageArchitecture) -> PXECore.MachineArchitecture {
        switch architecture {
        case .x86_64: .x86_64
        case .arm64: .arm64
        case .unknown: .unknown
        }
    }

    private func recipeVolumeLabel(for family: OperatingSystemFamily) -> String {
        switch family {
        case .ubuntu: "Ubuntu"
        case .debian: "Debian"
        case .fedora: "Fedora-"
        case .archLinux: "ARCH_"
        case .custom: "CachyOS"
        case .windows10, .windows11: "Windows"
        case .unknown: "Unknown"
        }
    }

    private func releaseMatches(_ pattern: String, release: String) -> Bool {
        let pattern = pattern.lowercased()
        let release = release.lowercased()
        return pattern.hasSuffix("*")
            ? release.hasPrefix(pattern.dropLast())
            : release == pattern
    }

    private func inspectRegularFile(_ url: URL, containedBy root: URL) throws -> (byteCount: Int64, mode: mode_t) {
        let canonicalRoot = root.standardizedFileURL
        let candidate = url.standardizedFileURL
        let prefix = canonicalRoot.path.hasSuffix("/") ? canonicalRoot.path : canonicalRoot.path + "/"
        guard candidate.path.hasPrefix(prefix), candidate.path != canonicalRoot.path else {
            throw ServiceError.unsafePath("The readiness file is outside its managed root.")
        }

        var rootInfo = stat()
        guard lstat(canonicalRoot.path, &rootInfo) == 0,
              rootInfo.st_mode & S_IFMT == S_IFDIR else {
            throw ServiceError.unsafePath("The readiness root is missing, linked, or not a directory.")
        }
        let relative = candidate.path.dropFirst(prefix.count)
        var current = canonicalRoot
        let components = relative.split(separator: "/").map(String.init)
        for (index, component) in components.enumerated() {
            current.appendPathComponent(component)
            var info = stat()
            guard lstat(current.path, &info) == 0 else {
                throw ServiceError.unsafePath("A required readiness file is missing.")
            }
            guard info.st_mode & S_IFMT != S_IFLNK else {
                throw ServiceError.unsafePath("Symbolic links are not accepted as boot assets.")
            }
            if index < components.count - 1 {
                guard info.st_mode & S_IFMT == S_IFDIR else {
                    throw ServiceError.unsafePath("A boot-asset path component is not a directory.")
                }
            } else {
                guard info.st_mode & S_IFMT == S_IFREG, info.st_size > 0 else {
                    throw ServiceError.unsafePath("A required boot asset is not a regular non-empty file.")
                }
                return (Int64(info.st_size), info.st_mode)
            }
        }
        throw ServiceError.unsafePath("A required readiness path is empty.")
    }

    private func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        func hashNextChunk() throws -> Bool {
            guard let data = try handle.read(upToCount: 4 * 1_024 * 1_024), !data.isEmpty else {
                return false
            }
            try interruptionCheck()
            hasher.update(data: data)
            return true
        }
        while true {
            // Drain Foundation's temporary read buffers after each chunk, rather
            // than retaining them until a complete ISO has been validated.
            #if canImport(Darwin)
            let consumedChunk = try autoreleasepool(invoking: hashNextChunk)
            #else
            let consumedChunk = try hashNextChunk()
            #endif
            guard consumedChunk else { break }
        }
        try interruptionCheck()
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

enum BootImageScriptFactory {
    static func makeBootEntry(
        _ image: ManagedBootImage,
        endpoint: PXECore.HTTPServerEndpoint,
        libraryRoot: URL,
        id: String? = nil,
        title: String? = nil,
        kernelArguments: [String]? = nil,
        recipe suppliedRecipe: PXECore.BootRecipe? = nil,
        unattended: Bool = false,
        unattendedProfileID: UUID? = nil,
        windowsSetupProfileID: UUID? = nil,
        windowsSourceMode: PXECore.WindowsSMBProfileMode = .authenticatedSession,
        windowsDriverFiles: [PXECore.WIMBootFile] = [],
        windowsInstallScriptProfileID: UUID? = nil
    ) throws -> PXECore.IPXEBootEntry? {
        guard image.classification.recommendation == nil,
              let recipeID = image.classification.recipeID else { return nil }
        let recipe = suppliedRecipe
            ?? PXECore.BootRecipeManifest.builtIn.recipes.first(where: { $0.id == recipeID })
        let inspectedWindows = WindowsMediaQualificationResolver.resolve(image: image)?.isInspectedSource == true
        guard let recipe,
              recipe.id == recipeID,
              recipe.readinessTier == .ready || (
                  inspectedWindows && recipe.id == PXECore.BootRecipeManifest.inspectedWindowsRecipeID
                      && recipe.readinessTier == .experimental
              ),
              image.classification.kernelArguments == recipe.kernelArguments else { return nil }
        let assetPrefix = "assets/\(image.id.uuidString)/"
        let paths = image.classification.requiredRelativePaths
        switch image.classification.family {
        case .ubuntu, .debian, .fedora, .archLinux:
            guard recipe.strategy == .linuxKernel else { return nil }
            guard let kernel = paths.first(where: { $0.lowercased().contains("vmlinuz") }),
                  let initrd = paths.first(where: { $0.lowercased().contains("initrd") }) else { return nil }
            let sourceISO = endpoint.url(for: try PXECore.ManagedRelativePath("assets/\(image.id.uuidString)/source.iso"))
            var arguments = kernelArguments ?? recipe.kernelArguments
            switch recipe.installationSourceStrategy {
            case .generationHTTPISO:
                guard let argumentName = recipe.sourceArgumentName else { return nil }
                arguments.append("\(argumentName)=\(sourceISO)")
            case .installerNetwork:
                break
            case .sessionReadOnlySMB, .incomplete:
                return nil
            }
            if let unattendedProfileID {
                // The immutable generation owns Ubuntu's unattended control
                // tokens. Older profiles may retain a preview NoCloud URL in
                // their authored arguments; carrying that URL forward would
                // make the selected data source ambiguous even though the
                // signed bundle is bound to this profile. Preserve every
                // unrelated argument, then emit one exact authoritative pair.
                arguments.removeAll { argument in
                    argument == "autoinstall" || argument.hasPrefix("ds=nocloud")
                }
                arguments.append("autoinstall")
                arguments.append(
                    "ds=nocloud-net;s=\(endpoint.origin)/unattended/\(unattendedProfileID.uuidString)/"
                )
                // Ubuntu's casper boot entry uses `---` to terminate the
                // installer arguments before the live-session arguments. The
                // delimiter is required for the unattended Desktop route to
                // hand control to the installer and consume NoCloud.
                if image.classification.family == .ubuntu {
                    arguments.append("---")
                }
            }
            return try PXECore.IPXEBootEntry(
                id: id ?? "image-\(image.id.uuidString.lowercased())",
                title: title ?? image.classification.displayName,
                payload: .linux(
                    kernel: PXECore.ManagedRelativePath(assetPrefix + kernel),
                    initrds: [PXECore.ManagedRelativePath(assetPrefix + initrd)],
                    arguments: arguments
                )
            )
        case .windows10, .windows11:
            guard recipe.strategy == .windowsWIM,
                  recipe.installationSourceStrategy == .sessionReadOnlySMB,
                  image.classification.windowsMedia != nil,
                  paths == ["boot/bcd", "boot/boot.sdi", "sources/boot.wim"],
                  kernelArguments == nil || kernelArguments == [],
                  windowsSourceMode != .guestLabNonQualifying else { return nil }
            let installScriptName = windowsInstallScriptProfileID.map {
                "install-\($0.uuidString).bat"
            } ?? "install.bat"
            var files = try [
                PXECore.WIMBootFile(
                    source: PXECore.ManagedRelativePath(assetPrefix + "boot/bcd"),
                    destinationName: "BCD"
                ),
                PXECore.WIMBootFile(
                    source: PXECore.ManagedRelativePath(assetPrefix + "boot/boot.sdi"),
                    destinationName: "boot.sdi"
                ),
            ]
            if windowsSourceMode == .authenticatedSession {
                // Stock wimboot injects ordinary initrd files into
                // `X:\\Windows\\System32` and deliberately excludes `.wim`
                // names. Publish the sealed ISO under its canonical `.iso`
                // name before the real boot.wim so WinPE receives one
                // deterministic local media-binding container.
                files.append(try PXECore.WIMBootFile(
                    source: PXECore.ManagedRelativePath(
                        assetPrefix + "session/\(SystemWindowsSetupMediaBindingBuilder.virtualFilename)"
                    ),
                    destinationName: SystemWindowsSetupMediaBindingBuilder.virtualFilename
                ))
            }
            files.append(contentsOf: try [
                PXECore.WIMBootFile(
                    source: PXECore.ManagedRelativePath(assetPrefix + "sources/boot.wim"),
                    destinationName: "boot.wim"
                ),
                PXECore.WIMBootFile(
                    source: PXECore.ManagedRelativePath(assetPrefix + "session/" + installScriptName),
                    destinationName: "install.bat"
                ),
                PXECore.WIMBootFile(
                    source: PXECore.ManagedRelativePath(assetPrefix + "session/winpeshl.ini"),
                    destinationName: "winpeshl.ini"
                ),
            ])
            files.append(contentsOf: windowsDriverFiles)
            if windowsSourceMode == .authenticatedSession {
                files.append(
                    try PXECore.WIMBootFile(
                        source: PXECore.ManagedRelativePath(assetPrefix + "session/pxease-winpe-bootstrap.exe"),
                        destinationName: "pxease-winpe-bootstrap.exe"
                    )
                )
            }
            if unattended || windowsSetupProfileID != nil {
                let answerProfileID = windowsSetupProfileID ?? unattendedProfileID
                let unattendedFilename = answerProfileID.map {
                    "unattend-\($0.uuidString).xml"
                } ?? "unattend.xml"
                files.append(
                    try PXECore.WIMBootFile(
                        source: PXECore.ManagedRelativePath(assetPrefix + "session/\(unattendedFilename)"),
                        destinationName: "unattend.xml"
                    )
                )
            }
            return try PXECore.IPXEBootEntry(
                id: id ?? "image-\(image.id.uuidString.lowercased())",
                title: title ?? image.classification.displayName,
                payload: .windows(
                    wimboot: PXECore.ManagedRelativePath(assetPrefix + "runtime/wimboot"),
                    files: files
                )
            )
        case .custom, .unknown:
            return nil
        }
    }
}
