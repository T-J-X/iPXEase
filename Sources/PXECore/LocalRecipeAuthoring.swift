import Foundation

public enum LocalRecipeAuthoringError: Error, Equatable, Sendable, LocalizedError {
    case invalidDraft(String)

    public var errorDescription: String? {
        switch self { case .invalidDraft(let reason): reason }
    }
}

/// This vocabulary is intentionally smaller than the existing pack schema.
/// Expanding it requires review of the corresponding renderer and installer.
public enum LocalLinuxKernelOption: String, Codable, CaseIterable, Hashable, Sendable {
    case quiet
    case splash
    case nomodeset
    case dhcp = "ip=dhcp"
    case casper = "boot=casper"
    case networkRequired = "rd.neednet=1"
    case textInstaller = "inst.text"
}

public enum LocalLinuxISOSourceArgument: String, Codable, CaseIterable, Hashable, Sendable {
    case url
    case fetch
}

public struct CustomRecipeDraft: Codable, Hashable, Sendable {
    public static let currentSchemaVersion = 1
    public static let maximumEncodedBytes = 64 * 1_024

    public var schemaVersion: Int
    public var packSlug: String
    public var version: SemanticVersion
    public var menuTitle: String
    public var family: OperatingSystemFamily
    public var firmware: [FirmwareMode]
    public var exactVolumeLabel: String
    public var exactRelease: String
    public var kernelPath: ManagedRelativePath
    public var initrdPaths: [ManagedRelativePath]
    public var options: [LocalLinuxKernelOption]
    public var isoSourceArgument: LocalLinuxISOSourceArgument
    public var releaseNotes: String

    public init(
        packSlug: String, version: SemanticVersion, menuTitle: String,
        family: OperatingSystemFamily, firmware: [FirmwareMode],
        exactVolumeLabel: String, exactRelease: String,
        kernelPath: ManagedRelativePath, initrdPaths: [ManagedRelativePath],
        options: [LocalLinuxKernelOption] = [], isoSourceArgument: LocalLinuxISOSourceArgument,
        releaseNotes: String
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.packSlug = packSlug
        self.version = version
        self.menuTitle = menuTitle
        self.family = family
        self.firmware = firmware
        self.exactVolumeLabel = exactVolumeLabel
        self.exactRelease = exactRelease
        self.kernelPath = kernelPath
        self.initrdPaths = initrdPaths
        self.options = options
        self.isoSourceArgument = isoSourceArgument
        self.releaseNotes = releaseNotes
    }

    public var packID: String { LocalRecipePackScope.packPrefix + packSlug }
    public var recipeID: String { packID + ".linux" }

    public func validate() throws {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw LocalRecipeAuthoringError.invalidDraft("This draft uses an unsupported schema version.")
        }
        guard version.description.utf8.count <= 64, SemanticVersion(version.description) == version else {
            throw LocalRecipeAuthoringError.invalidDraft("Enter a semantic version such as 1.0.0.")
        }
        guard !packSlug.isEmpty, packSlug.utf8.count <= 64,
              packSlug.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }),
              packSlug.first != "-", packSlug.last != "-" else {
            throw LocalRecipeAuthoringError.invalidDraft("Use 1–64 lowercase letters, numbers or interior hyphens for the pack name.")
        }
        guard Self.safeExactText(menuTitle, maximumBytes: 128),
              Self.safeExactText(exactVolumeLabel, maximumBytes: 128),
              Self.safeExactText(exactRelease, maximumBytes: 64) else {
            throw LocalRecipeAuthoringError.invalidDraft("Enter a title, exact ISO label and release using plain ASCII text, without variables, wildcards or script delimiters. Titles and labels allow 128 bytes; releases allow 64.")
        }
        guard [.ubuntu, .debian, .fedora, .archLinux].contains(family),
              !firmware.isEmpty, Set(firmware).count == firmware.count else {
            throw LocalRecipeAuthoringError.invalidDraft("Choose Ubuntu, Debian, Fedora or Arch Linux and at least one firmware type, without duplicate selections.")
        }
        guard initrdPaths.count == 1,
              kernelPath.rawValue.lowercased().contains("vmlinuz"),
              !kernelPath.rawValue.lowercased().contains("initrd"),
              initrdPaths.allSatisfy({ $0.rawValue.lowercased().contains("initrd") && !$0.rawValue.lowercased().contains("vmlinuz") }),
              !initrdPaths.contains(kernelPath),
              ([kernelPath] + initrdPaths).allSatisfy(Self.safeExactPath) else {
            throw LocalRecipeAuthoringError.invalidDraft("Enter two distinct relative ISO paths: one containing vmlinuz and one containing initrd. Use letters, numbers, slash, dot, underscore or hyphen, up to 512 bytes; URLs and wildcards are unavailable.")
        }
        guard options.count <= LocalLinuxKernelOption.allCases.count, Set(options).count == options.count else {
            throw LocalRecipeAuthoringError.invalidDraft("Select each supported kernel option at most once.")
        }
        guard !releaseNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              releaseNotes.utf8.count <= 2_048,
              !releaseNotes.unicodeScalars.contains(where: { $0.value == 0 }) else {
            throw LocalRecipeAuthoringError.invalidDraft("Add release notes of at most 2,048 bytes without null characters.")
        }
        guard try Self.encode(self).count <= Self.maximumEncodedBytes else {
            throw LocalRecipeAuthoringError.invalidDraft("The draft exceeds 64 KiB.")
        }
    }

    public static func decode(_ data: Data) throws -> Self {
        guard data.count <= maximumEncodedBytes else {
            throw LocalRecipeAuthoringError.invalidDraft("The draft exceeds 64 KiB.")
        }
        let allowedFields: Set<String> = ["schemaVersion", "packSlug", "version", "menuTitle", "family", "firmware",
            "exactVolumeLabel", "exactRelease", "kernelPath", "initrdPaths", "options", "isoSourceArgument", "releaseNotes"]
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(object.keys) == allowedFields else {
            throw LocalRecipeAuthoringError.invalidDraft("Only the versioned typed draft fields are accepted.")
        }
        let draft = try JSONDecoder().decode(Self.self, from: data)
        try draft.validate()
        return draft
    }

    public static func encode(_ draft: Self) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(draft)
    }

    private static func safeExactText(_ text: String, maximumBytes: Int) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.utf8.count <= maximumBytes &&
        text.utf8.allSatisfy { (32...126).contains($0) && ![36, 42, 63, 59, 92].contains($0) }
    }

    private static func safeExactPath(_ path: ManagedRelativePath) -> Bool {
        path.rawValue.utf8.count <= 512 && path.rawValue.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) ||
            [45, 46, 47, 95].contains($0)
        }
    }
}

public struct LocalRecipeCandidate: Sendable {
    public let manifest: RecipePackManifest
    public let canonicalManifest: Data
    public let manifestSHA256: String
    public let assets: [RecipePackEmbeddedAsset]
    public let preview: String
    public let draftSHA256: String
}

public enum LocalRecipePackScope {
    public static let packPrefix = "org.ipxease.local."

    public static func isLocal(_ packID: String) -> Bool { packID.hasPrefix(packPrefix) }

    /// Checks that an unsigned authoring candidate is reproducible by this editor.
    /// This provides no signing, trust, installation or publication authority.
    public static func validate(_ manifest: RecipePackManifest) throws {
        let base = RecipePackManifest.builtInCore
        guard isLocal(manifest.packID), manifest.packID != packPrefix,
              manifest.trustPolicy == .pinnedPublisherKey,
              manifest.recipes.count == base.recipes.count + 1,
              Array(manifest.recipes.prefix(base.recipes.count)) == base.recipes,
              manifest.supportAssets == base.supportAssets,
              Array(manifest.fixtures.prefix(base.fixtures.count)) == base.fixtures,
              manifest.fixtures.count == base.fixtures.count + 1,
              let local = manifest.recipes.last,
              local.id == manifest.packID + ".linux",
              local.strategy == .linuxKernel, local.readinessTier == .experimental,
              local.secureBootPolicy == .unsupported,
              local.architectures == [.x86_64],
              local.installationSourceStrategy == .generationHTTPISO,
              local.sourceArgumentName.map({ LocalLinuxISOSourceArgument(rawValue: $0) != nil }) == true,
              local.kernelArguments.allSatisfy({ LocalLinuxKernelOption(rawValue: $0) != nil }),
              local.fixtureIDs == [manifest.packID + ".fixture"],
              manifest.fixtures.last?.id == local.fixtureIDs.first
        else { throw LocalRecipeAuthoringError.invalidDraft("The local pack must retain the bundled core and a bounded experimental Linux recipe.") }
        guard let label = local.detection.volumeLabelPatterns.only,
              let release = local.validatedReleasePatterns.only,
              let kernel = local.assets.first, kernel.role == "kernel", kernel.kind == .kernel,
              let kernelText = kernel.candidatePaths.only,
              let argumentText = local.sourceArgumentName,
              let sourceArgument = LocalLinuxISOSourceArgument(rawValue: argumentText) else {
            throw LocalRecipeAuthoringError.invalidDraft("The local recipe must contain exact typed inputs.")
        }
        let initrds = try local.assets.dropFirst().enumerated().map { index, asset in
            guard asset.role == "initrd\(index)", asset.kind == .initrd,
                  let path = asset.candidatePaths.only else {
                throw LocalRecipeAuthoringError.invalidDraft("The initrd roles must be unique and ordered.")
            }
            return try ManagedRelativePath(path)
        }
        let draft = CustomRecipeDraft(packSlug: String(manifest.packID.dropFirst(packPrefix.count)),
            version: manifest.version, menuTitle: local.displayName, family: local.family,
            firmware: local.supportedFirmware, exactVolumeLabel: label, exactRelease: release,
            kernelPath: try ManagedRelativePath(kernelText), initrdPaths: initrds,
            options: local.kernelArguments.compactMap(LocalLinuxKernelOption.init(rawValue:)),
            isoSourceArgument: sourceArgument, releaseNotes: manifest.releaseNotes)
        try draft.validate()
        guard local == LocalRecipeAuthoringCompiler.makeRecipe(draft),
              manifest.fixtures.last == LocalRecipeAuthoringCompiler.makeFixture(draft, recipe: local) else {
            throw LocalRecipeAuthoringError.invalidDraft("The local recipe or fixture differs from the bounded editor output.")
        }
    }
}

public enum LocalRecipeAuthoringCompiler {
    public static func prepare(
        _ draft: CustomRecipeDraft, createdAt: Date, context: RecipePackVerificationContext,
        supersedes: RecipePackVersionReference? = nil
    ) throws -> LocalRecipeCandidate {
        try draft.validate()
        if let supersedes {
            guard supersedes.packID == draft.packID, supersedes.version < draft.version else {
                throw LocalRecipeAuthoringError.invalidDraft("An update must name an older exact version of the same local pack.")
            }
        }
        let core = RecipePackManifest.builtInCore
        let baseArchive = try RecipePackArchive.bundled(core)
        // This is the actual app-pinned bundled identity, not a caller-created
        // fake application seal used to authorize a candidate manifest.
        var baseContext = context
        baseContext.bundledManifestDigests[core.packID] = baseArchive.manifestSHA256
        _ = try RecipePackVerifier.verify(baseArchive, trustStore: .init(), context: baseContext)
        let recipe = makeRecipe(draft)
        let fixture = makeFixture(draft, recipe: recipe)
        let manifest = RecipePackManifest(
            packID: draft.packID, version: draft.version, createdAt: createdAt,
            provenance: "Local typed authoring; unchanged bundled base \(core.packID)@\(core.version); base SHA-256 \(baseArchive.manifestSHA256).",
            publisherID: "org.ipxease.local.authoring", minimumAppVersion: core.minimumAppVersion,
            maximumAppVersion: core.maximumAppVersion, trustPolicy: .pinnedPublisherKey,
            releaseNotes: draft.releaseNotes, supersedes: supersedes, recipes: core.recipes + [recipe],
            supportAssets: core.supportAssets, fixtures: core.fixtures + [fixture]
        )
        try LocalRecipePackScope.validate(manifest)
        // Lint has no trust side effect and does not manufacture VerifiedRecipePack.
        try RecipePackVerifier.lintContents(manifest, assets: baseArchive.assets, context: context)
        let endpoint = try HTTPServerEndpoint(address: IPv4Address("192.0.2.1"))
        let previewPrefix = "assets/00000000-0000-0000-0000-000000000000/"
        let sourcePath = try ManagedRelativePath(previewPrefix + "source.iso")
        let entry = try IPXEBootEntry(id: recipe.id, title: recipe.displayName,
            payload: .linux(kernel: try ManagedRelativePath(previewPrefix + draft.kernelPath.rawValue),
                initrds: try draft.initrdPaths.map { try ManagedRelativePath(previewPrefix + $0.rawValue) },
                arguments: recipe.kernelArguments + [draft.isoSourceArgument.rawValue + "=" + endpoint.url(for: sourcePath)]))
        let preview = try IPXEScriptRenderer.renderBootScript(endpoint: endpoint, entry: entry)
        let canonical = try RecipePackCanonicalizer.encode(manifest)
        return .init(manifest: manifest, canonicalManifest: canonical,
            manifestSHA256: RecipePackVerifier.sha256(canonical), assets: baseArchive.assets,
            preview: preview, draftSHA256: RecipePackVerifier.sha256(try CustomRecipeDraft.encode(draft)))
    }
    static func makeRecipe(_ draft: CustomRecipeDraft) -> BootRecipe {
        let fixtureID = draft.packID + ".fixture"
        return BootRecipe(
            id: draft.recipeID, displayName: draft.menuTitle, family: draft.family,
            architectures: [.x86_64], supportedFirmware: draft.firmware,
            secureBootPolicy: .unsupported, validatedReleasePatterns: [draft.exactRelease],
            strategy: .linuxKernel,
            detection: .init(volumeLabelPatterns: [draft.exactVolumeLabel], requiredPathPatterns: [draft.kernelPath.rawValue] + draft.initrdPaths.map(\.rawValue)),
            assets: [.init(role: "kernel", kind: .kernel, candidatePaths: [draft.kernelPath.rawValue])] +
                draft.initrdPaths.enumerated().map { .init(role: "initrd\($0.offset)", kind: .initrd, candidatePaths: [$0.element.rawValue]) },
            kernelArguments: draft.options.map(\.rawValue), readinessTier: .experimental,
            installationSourceStrategy: .generationHTTPISO, sourceArgumentName: draft.isoSourceArgument.rawValue,
            pathCasePolicy: .exact,
            extractionPolicy: .init(maximumAssetCount: 2, maximumTotalBytes: 512 * 1_024 * 1_024),
            fixtureIDs: [fixtureID],
            limitations: ["Experimental local recipe. Exact-client boot and installation qualification is still required."],
            priority: 0
        )
    }

    static func makeFixture(_ draft: CustomRecipeDraft, recipe: BootRecipe) -> RecipePackFixture {
        let fixtureID = draft.packID + ".fixture"
        return RecipePackFixture(
            id: fixtureID,
            inspection: .init(volumeLabel: draft.exactVolumeLabel, architecture: .x86_64,
                release: draft.exactRelease, relativePaths: [draft.kernelPath] + draft.initrdPaths),
            expectedRecipeID: recipe.id, expectedReadiness: .experimental
        )
    }

}

private extension Array {
    var only: Element? { count == 1 ? first : nil }
}

/// A review document, deliberately distinct from RecipePackArchive. It cannot
/// be installed as a pack and contains no key, signature or grant of trust.
public struct LocalRecipeReviewBundle: Encodable, Sendable {
    public let schemaVersion = 1
    public let documentType = "ipxease.recipe-authoring-review"
    public let notice = "Unsigned experimental recipe review. The preview uses a documentation-only server address. Signing, trusted installation and exact-client qualification are separate requirements. This document does not authorize activation, publication or service startup."
    public let draft: CustomRecipeDraft
    public let canonicalManifest: Data
    public let manifestSHA256: String
    public let supportAssets: [RecipePackEmbeddedAsset]
    public let preview: String

    public init(draft: CustomRecipeDraft, candidate: LocalRecipeCandidate) throws {
        try draft.validate()
        guard RecipePackVerifier.sha256(try CustomRecipeDraft.encode(draft)) == candidate.draftSHA256 else {
            throw LocalRecipeAuthoringError.invalidDraft("The draft changed after validation. Validate again before exporting the review.")
        }
        self.draft = draft
        canonicalManifest = candidate.canonicalManifest
        manifestSHA256 = candidate.manifestSHA256
        supportAssets = candidate.assets
        preview = candidate.preview
    }

    public func encode() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}
