import Foundation

public enum RecipeBootStrategy: String, Codable, CaseIterable, Hashable, Sendable {
    case linuxKernel
    case windowsWIM
    case customIPXE
}

public enum RecipeReadinessTier: String, Codable, CaseIterable, Hashable, Sendable {
    case ready
    case experimental
    case actionRequired
    case unsupported
}

public enum RecipeInstallationSourceStrategy: String, Codable, CaseIterable, Hashable, Sendable {
    /// Serve the immutable source ISO from the active generation and append a
    /// recipe-owned URL argument (for example Ubuntu casper's `url=`).
    case generationHTTPISO
    /// The extracted installer kernel/initrd owns its subsequent network source
    /// selection. This does not imply that a live filesystem is complete.
    case installerNetwork
    /// WinPE receives immutable bootstrap assets over HTTP, then launches Setup
    /// from a daemon-owned, authenticated, encrypted, read-only SMB share that
    /// exists only for the active service session on an explicitly trusted
    /// local network.
    case sessionReadOnlySMB
    /// A complete source strategy is intentionally not yet implemented.
    case incomplete
}

public enum RecipePathCasePolicy: String, Codable, CaseIterable, Hashable, Sendable {
    case exact
    case insensitive
}

public struct RecipeExtractionPolicy: Codable, Hashable, Sendable {
    public var maximumAssetCount: Int
    public var maximumTotalBytes: Int64

    public init(maximumAssetCount: Int = 16, maximumTotalBytes: Int64 = 512 * 1_024 * 1_024) {
        self.maximumAssetCount = maximumAssetCount
        self.maximumTotalBytes = maximumTotalBytes
    }
}

public struct RecipeAssetRule: Codable, Hashable, Sendable {
    public var role: String
    public var kind: BootAssetKind
    public var candidatePaths: [String]
    public var required: Bool

    public init(
        role: String,
        kind: BootAssetKind,
        candidatePaths: [String],
        required: Bool = true
    ) {
        self.role = role
        self.kind = kind
        self.candidatePaths = candidatePaths
        self.required = required
    }
}

public struct RecipeDetectionRule: Codable, Hashable, Sendable {
    public var volumeLabelPatterns: [String]
    public var requiredPathPatterns: [String]
    public var optionalPathPatterns: [String]
    public var requiredMetadataPatterns: [String: [String]]

    public init(
        volumeLabelPatterns: [String] = [],
        requiredPathPatterns: [String] = [],
        optionalPathPatterns: [String] = [],
        requiredMetadataPatterns: [String: [String]] = [:]
    ) {
        self.volumeLabelPatterns = volumeLabelPatterns
        self.requiredPathPatterns = requiredPathPatterns
        self.optionalPathPatterns = optionalPathPatterns
        self.requiredMetadataPatterns = requiredMetadataPatterns
    }
}

public struct BootRecipe: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var displayName: String
    public var family: OperatingSystemFamily
    public var architectures: [MachineArchitecture]
    public var supportedFirmware: [FirmwareMode]
    public var secureBootPolicy: SecureBootPolicy
    public var validatedReleasePatterns: [String]
    public var strategy: RecipeBootStrategy
    public var detection: RecipeDetectionRule
    public var assets: [RecipeAssetRule]
    public var kernelArguments: [String]
    public var readinessTier: RecipeReadinessTier
    public var installationSourceStrategy: RecipeInstallationSourceStrategy
    public var sourceArgumentName: String?
    public var pathCasePolicy: RecipePathCasePolicy
    public var extractionPolicy: RecipeExtractionPolicy
    public var fixtureIDs: [String]
    public var limitations: [String]
    public var priority: Int
    public var notes: String?

    public init(
        id: String,
        displayName: String,
        family: OperatingSystemFamily,
        architectures: [MachineArchitecture] = [.x86_64],
        supportedFirmware: [FirmwareMode] = FirmwareMode.allCases,
        secureBootPolicy: SecureBootPolicy,
        validatedReleasePatterns: [String] = [],
        strategy: RecipeBootStrategy,
        detection: RecipeDetectionRule,
        assets: [RecipeAssetRule],
        kernelArguments: [String] = [],
        readinessTier: RecipeReadinessTier = .actionRequired,
        installationSourceStrategy: RecipeInstallationSourceStrategy = .incomplete,
        sourceArgumentName: String? = nil,
        pathCasePolicy: RecipePathCasePolicy = .insensitive,
        extractionPolicy: RecipeExtractionPolicy = .init(),
        fixtureIDs: [String] = [],
        limitations: [String] = [],
        priority: Int = 0,
        notes: String? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.family = family
        self.architectures = architectures
        self.supportedFirmware = supportedFirmware
        self.secureBootPolicy = secureBootPolicy
        self.validatedReleasePatterns = validatedReleasePatterns
        self.strategy = strategy
        self.detection = detection
        self.assets = assets
        self.kernelArguments = kernelArguments
        self.readinessTier = readinessTier
        self.installationSourceStrategy = installationSourceStrategy
        self.sourceArgumentName = sourceArgumentName
        self.pathCasePolicy = pathCasePolicy
        self.extractionPolicy = extractionPolicy
        self.fixtureIDs = fixtureIDs
        self.limitations = limitations
        self.priority = priority
        self.notes = notes
    }

    private enum CodingKeys: String, CodingKey {
        case id, displayName, family, architectures, supportedFirmware, secureBootPolicy
        case validatedReleasePatterns, strategy, detection, assets, kernelArguments
        case readinessTier, installationSourceStrategy, sourceArgumentName, pathCasePolicy
        case extractionPolicy, fixtureIDs, limitations, priority, notes
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        displayName = try values.decode(String.self, forKey: .displayName)
        family = try values.decode(OperatingSystemFamily.self, forKey: .family)
        architectures = try values.decodeIfPresent([MachineArchitecture].self, forKey: .architectures) ?? [.x86_64]
        supportedFirmware = try values.decodeIfPresent([FirmwareMode].self, forKey: .supportedFirmware) ?? FirmwareMode.allCases
        secureBootPolicy = try values.decode(SecureBootPolicy.self, forKey: .secureBootPolicy)
        validatedReleasePatterns = try values.decodeIfPresent([String].self, forKey: .validatedReleasePatterns) ?? []
        strategy = try values.decode(RecipeBootStrategy.self, forKey: .strategy)
        detection = try values.decode(RecipeDetectionRule.self, forKey: .detection)
        assets = try values.decodeIfPresent([RecipeAssetRule].self, forKey: .assets) ?? []
        kernelArguments = try values.decodeIfPresent([String].self, forKey: .kernelArguments) ?? []
        readinessTier = try values.decodeIfPresent(RecipeReadinessTier.self, forKey: .readinessTier) ?? .actionRequired
        installationSourceStrategy = try values.decodeIfPresent(
            RecipeInstallationSourceStrategy.self,
            forKey: .installationSourceStrategy
        ) ?? .incomplete
        sourceArgumentName = try values.decodeIfPresent(String.self, forKey: .sourceArgumentName)
        pathCasePolicy = try values.decodeIfPresent(RecipePathCasePolicy.self, forKey: .pathCasePolicy) ?? .insensitive
        extractionPolicy = try values.decodeIfPresent(RecipeExtractionPolicy.self, forKey: .extractionPolicy) ?? .init()
        fixtureIDs = try values.decodeIfPresent([String].self, forKey: .fixtureIDs) ?? []
        limitations = try values.decodeIfPresent([String].self, forKey: .limitations) ?? []
        priority = try values.decodeIfPresent(Int.self, forKey: .priority) ?? 0
        notes = try values.decodeIfPresent(String.self, forKey: .notes)
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(displayName, forKey: .displayName)
        try values.encode(family, forKey: .family)
        try values.encode(architectures, forKey: .architectures)
        try values.encode(supportedFirmware, forKey: .supportedFirmware)
        try values.encode(secureBootPolicy, forKey: .secureBootPolicy)
        try values.encode(validatedReleasePatterns, forKey: .validatedReleasePatterns)
        try values.encode(strategy, forKey: .strategy)
        try values.encode(detection, forKey: .detection)
        try values.encode(assets, forKey: .assets)
        try values.encode(kernelArguments, forKey: .kernelArguments)
        try values.encode(readinessTier, forKey: .readinessTier)
        try values.encode(installationSourceStrategy, forKey: .installationSourceStrategy)
        try values.encodeIfPresent(sourceArgumentName, forKey: .sourceArgumentName)
        try values.encode(pathCasePolicy, forKey: .pathCasePolicy)
        try values.encode(extractionPolicy, forKey: .extractionPolicy)
        try values.encode(fixtureIDs, forKey: .fixtureIDs)
        try values.encode(limitations, forKey: .limitations)
        try values.encode(priority, forKey: .priority)
        try values.encodeIfPresent(notes, forKey: .notes)
    }
}

public struct BootRecipeManifest: Codable, Hashable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var recipes: [BootRecipe]

    public init(schemaVersion: Int = Self.currentSchemaVersion, recipes: [BootRecipe]) {
        self.schemaVersion = schemaVersion
        self.recipes = recipes
    }
}

public enum RecipeManifestError: Error, Equatable, Sendable, CustomStringConvertible {
    case unsupportedSchemaVersion(Int)
    case duplicateRecipeID(String)
    case emptyRecipeID
    case duplicateAssetRole(recipeID: String, role: String)
    case assetHasNoCandidates(recipeID: String, role: String)
    case invalidPathPattern(recipeID: String, pattern: String)

    public var description: String {
        switch self {
        case .unsupportedSchemaVersion(let version):
            "Unsupported recipe manifest schema version: \(version)"
        case .duplicateRecipeID(let id):
            "Duplicate recipe identifier: \(id)"
        case .emptyRecipeID:
            "Recipe identifiers must not be empty"
        case .duplicateAssetRole(let recipeID, let role):
            "Recipe \(recipeID) contains duplicate asset role \(role)"
        case .assetHasNoCandidates(let recipeID, let role):
            "Recipe \(recipeID) asset \(role) has no candidate paths"
        case .invalidPathPattern(let recipeID, let pattern):
            "Recipe \(recipeID) contains an unsafe path pattern: \(pattern)"
        }
    }
}

public enum RecipeManifestParser {
    public static func decode(
        _ data: Data,
        decoder: JSONDecoder = JSONDecoder()
    ) throws -> BootRecipeManifest {
        let manifest = try decoder.decode(BootRecipeManifest.self, from: data)
        try validate(manifest)
        return manifest
    }

    public static func validate(_ manifest: BootRecipeManifest) throws {
        guard manifest.schemaVersion == BootRecipeManifest.currentSchemaVersion else {
            throw RecipeManifestError.unsupportedSchemaVersion(manifest.schemaVersion)
        }
        var recipeIDs = Set<String>()
        for recipe in manifest.recipes {
            guard !recipe.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw RecipeManifestError.emptyRecipeID
            }
            guard recipeIDs.insert(recipe.id).inserted else {
                throw RecipeManifestError.duplicateRecipeID(recipe.id)
            }
            var roles = Set<String>()
            for asset in recipe.assets {
                guard roles.insert(asset.role).inserted else {
                    throw RecipeManifestError.duplicateAssetRole(recipeID: recipe.id, role: asset.role)
                }
                guard !asset.candidatePaths.isEmpty else {
                    throw RecipeManifestError.assetHasNoCandidates(recipeID: recipe.id, role: asset.role)
                }
                for path in asset.candidatePaths {
                    try validatePathPattern(path, recipeID: recipe.id)
                }
            }
            for pattern in recipe.detection.requiredPathPatterns + recipe.detection.optionalPathPatterns {
                try validatePathPattern(pattern, recipeID: recipe.id)
            }
        }
    }

    private static func validatePathPattern(_ pattern: String, recipeID: String) throws {
        guard !pattern.isEmpty,
              !pattern.hasPrefix("/"),
              !pattern.hasPrefix("~"),
              !pattern.contains("\\"),
              !pattern.contains("\0"),
              !pattern.contains("\r"),
              !pattern.contains("\n"),
              !pattern.split(separator: "/").contains("..") else {
            throw RecipeManifestError.invalidPathPattern(recipeID: recipeID, pattern: pattern)
        }
    }
}

public struct ISOInspection: Codable, Hashable, Sendable {
    public var volumeLabel: String?
    public var architecture: MachineArchitecture
    public var release: String?
    public var relativePaths: [ManagedRelativePath]
    public var metadata: [String: String]

    public init(
        volumeLabel: String? = nil,
        architecture: MachineArchitecture = .unknown,
        release: String? = nil,
        relativePaths: [ManagedRelativePath],
        metadata: [String: String] = [:]
    ) {
        self.volumeLabel = volumeLabel
        self.architecture = architecture
        self.release = release
        self.relativePaths = relativePaths
        self.metadata = metadata
    }

    public init(
        volumeLabel: String? = nil,
        architecture: MachineArchitecture = .unknown,
        release: String? = nil,
        rawRelativePaths: [String],
        metadata: [String: String] = [:]
    ) throws {
        self.volumeLabel = volumeLabel
        self.architecture = architecture
        self.release = release
        self.relativePaths = try rawRelativePaths.map {
            try ManagedRelativePath(rawValue: $0, allowHiddenComponents: true)
        }
        self.metadata = metadata
    }
}

public struct RecipeMatch: Codable, Hashable, Sendable {
    public var recipe: BootRecipe
    public var score: Int
    public var resolvedAssets: [String: ManagedRelativePath]
    public var matchedEvidence: [String]

    public init(
        recipe: BootRecipe,
        score: Int,
        resolvedAssets: [String: ManagedRelativePath],
        matchedEvidence: [String]
    ) {
        self.recipe = recipe
        self.score = score
        self.resolvedAssets = resolvedAssets
        self.matchedEvidence = matchedEvidence
    }
}

public enum RecipeMatcher {
    public static func bestMatch(
        in manifest: BootRecipeManifest,
        inspection: ISOInspection
    ) -> RecipeMatch? {
        rankedMatches(in: manifest, inspection: inspection).first
    }

    public static func rankedMatches(
        in manifest: BootRecipeManifest,
        inspection: ISOInspection
    ) -> [RecipeMatch] {
        manifest.recipes.compactMap { match(recipe: $0, inspection: inspection) }
            .sorted {
                if $0.score == $1.score { return $0.recipe.id < $1.recipe.id }
                return $0.score > $1.score
            }
    }

    public static func match(recipe: BootRecipe, inspection: ISOInspection) -> RecipeMatch? {
        if inspection.architecture != .unknown &&
            !recipe.architectures.contains(inspection.architecture) {
            return nil
        }

        func matchingPath(_ pattern: String) -> ManagedRelativePath? {
            inspection.relativePaths.first {
                Glob.matches(pattern, value: $0.rawValue, caseSensitive: recipe.pathCasePolicy == .exact)
            }
        }
        var evidence: [String] = []
        var score = recipe.priority

        if !recipe.detection.volumeLabelPatterns.isEmpty {
            guard let label = inspection.volumeLabel,
                  recipe.detection.volumeLabelPatterns.contains(where: {
                      Glob.matches($0, value: label)
                  }) else { return nil }
            evidence.append("volume:\(label)")
            score += 30
        }

        for pattern in recipe.detection.requiredPathPatterns {
            guard let path = matchingPath(pattern) else { return nil }
            evidence.append("path:\(path.rawValue)")
            score += 10
        }

        for (key, patterns) in recipe.detection.requiredMetadataPatterns {
            guard let metadata = inspection.metadata.first(where: {
                $0.key.caseInsensitiveCompare(key) == .orderedSame
            })?.value,
                  patterns.contains(where: { Glob.matches($0, value: metadata) }) else {
                return nil
            }
            evidence.append("metadata:\(key)=\(metadata)")
            score += 25
        }

        for pattern in recipe.detection.optionalPathPatterns where matchingPath(pattern) != nil {
            score += 2
        }

        var assets: [String: ManagedRelativePath] = [:]
        for rule in recipe.assets {
            let match = rule.candidatePaths.lazy.compactMap(matchingPath).first
            if rule.required && match == nil { return nil }
            if let match { assets[rule.role] = match }
        }

        return RecipeMatch(recipe: recipe, score: score, resolvedAssets: assets, matchedEvidence: evidence)
    }
}

private enum Glob {
    static func matches(_ pattern: String, value: String, caseSensitive: Bool = false) -> Bool {
        let pattern = Array(caseSensitive ? pattern : pattern.lowercased())
        let value = Array(caseSensitive ? value : value.lowercased())
        var patternIndex = 0
        var valueIndex = 0
        var starIndex: Int?
        var starValueIndex = 0

        while valueIndex < value.count {
            if patternIndex < pattern.count &&
                (pattern[patternIndex] == "?" || pattern[patternIndex] == value[valueIndex]) {
                patternIndex += 1
                valueIndex += 1
            } else if patternIndex < pattern.count && pattern[patternIndex] == "*" {
                starIndex = patternIndex
                starValueIndex = valueIndex
                patternIndex += 1
            } else if let starIndex {
                patternIndex = starIndex + 1
                starValueIndex += 1
                valueIndex = starValueIndex
            } else {
                return false
            }
        }
        while patternIndex < pattern.count && pattern[patternIndex] == "*" {
            patternIndex += 1
        }
        return patternIndex == pattern.count
    }
}

public extension BootRecipeManifest {
    static let inspectedWindowsRecipeID = "org.pxestudio.windows.x64"
    static let inspectedWindowsMetadataKey = "windowsWIMInspection"
    static let inspectedWindowsMetadataValue = "x64-client-v1"

    static let builtIn = BootRecipeManifest(recipes: [
        BootRecipe(
            id: "org.pxestudio.windows11.ltsc2024",
            displayName: "Windows 11 IoT Enterprise LTSC 2024",
            family: .windows,
            architectures: [.x86_64],
            supportedFirmware: [.legacyBIOS, .uefiX64],
            secureBootPolicy: .unsupported,
            validatedReleasePatterns: ["26100.1742"],
            strategy: .windowsWIM,
            detection: RecipeDetectionRule(
                volumeLabelPatterns: ["*Windows*"],
                requiredPathPatterns: ["boot/bcd", "boot/boot.sdi", "sources/boot.wim"]
            ),
            assets: [
                RecipeAssetRule(role: "bcd", kind: .windowsBCD, candidatePaths: ["boot/bcd"]),
                RecipeAssetRule(role: "boot-sdi", kind: .windowsBootSDI, candidatePaths: ["boot/boot.sdi"]),
                RecipeAssetRule(role: "boot-wim", kind: .windowsBootWIM, candidatePaths: ["sources/boot.wim"]),
            ],
            readinessTier: .ready,
            installationSourceStrategy: .sessionReadOnlySMB,
            pathCasePolicy: .insensitive,
            extractionPolicy: RecipeExtractionPolicy(
                maximumAssetCount: 3,
                maximumTotalBytes: 768 * 1_024 * 1_024
            ),
            fixtureIDs: ["windows11-ltsc2024-26100.1742-amd64"],
            limitations: [
                "Secure Boot remains disabled until the entire loaded chain is qualified.",
                "Attended and unattended profiles use the same exact Windows source; unattended is a separate answer-file profile and remains independently gated.",
                "The network installer source requires a session-scoped authenticated SMB credential and ACL; local-source profiles may omit SMB, and guest access is disabled."
            ],
            priority: 110,
            notes: "Publication is additionally gated by an exact full-ISO digest qualification. The local Windows Admin account is independent from SMB source credentials."
        ),
        BootRecipe(
            id: inspectedWindowsRecipeID,
            displayName: "Inspected Windows 10 and Windows 11 x64 installation media",
            family: .windows,
            architectures: [.x86_64],
            supportedFirmware: [.legacyBIOS, .uefiX64],
            secureBootPolicy: .unsupported,
            strategy: .windowsWIM,
            detection: RecipeDetectionRule(
                requiredPathPatterns: ["boot/bcd", "boot/boot.sdi", "sources/boot.wim"],
                requiredMetadataPatterns: [inspectedWindowsMetadataKey: [inspectedWindowsMetadataValue]]
            ),
            assets: [
                RecipeAssetRule(role: "bcd", kind: .windowsBCD, candidatePaths: ["boot/bcd"]),
                RecipeAssetRule(role: "boot-sdi", kind: .windowsBootSDI, candidatePaths: ["boot/boot.sdi"]),
                RecipeAssetRule(role: "boot-wim", kind: .windowsBootWIM, candidatePaths: ["sources/boot.wim"]),
            ],
            readinessTier: .experimental,
            installationSourceStrategy: .sessionReadOnlySMB,
            pathCasePolicy: .insensitive,
            extractionPolicy: RecipeExtractionPolicy(
                maximumAssetCount: 3,
                maximumTotalBytes: 1_024 * 1_024 * 1_024
            ),
            fixtureIDs: ["inspected-windows10-x64-wim-layout", "inspected-windows11-x64-wim-layout"],
            limitations: [
                "Preparation requires source-bound inspection of x64 Windows PE, client installation WIM metadata, and complete setup files; filenames and boot-file presence alone are insufficient.",
                "Prepared boot assets do not qualify installation media for a particular PC. Client network, storage drivers, installation and lifecycle results require separate validation.",
                "Secure Boot remains unsupported until the entire loaded chain is qualified.",
                "The existing network installation source uses a session-scoped authenticated read-only SMB share. ESD and split SWM installation sources require conversion to a single WIM."
            ],
            priority: 120,
            notes: "Install and WinPE builds are inspected independently. The metadata marker selects this layout only after the service validates the complete source binding; synthetic fixtures do not establish physical boot or installation qualification."
        ),
        BootRecipe(
            id: "org.pxestudio.ubuntu.lts",
            displayName: "Ubuntu 24.04.4 LTS Desktop and Live Server",
            family: .ubuntu,
            secureBootPolicy: .unsupported,
            validatedReleasePatterns: ["24.04.4"],
            strategy: .linuxKernel,
            detection: RecipeDetectionRule(
                volumeLabelPatterns: ["*ubuntu*"],
                requiredPathPatterns: ["casper/vmlinuz", "casper/initrd*"],
                optionalPathPatterns: ["boot/grub/efi.img", ".disk/info"]
            ),
            assets: [
                RecipeAssetRule(role: "kernel", kind: .kernel, candidatePaths: ["casper/vmlinuz"]),
                RecipeAssetRule(role: "initrd", kind: .initrd, candidatePaths: ["casper/initrd", "casper/initrd.lz", "casper/initrd.gz"]),
            ],
            kernelArguments: ["ip=dhcp", "boot=casper"],
            readinessTier: .ready,
            installationSourceStrategy: .generationHTTPISO,
            sourceArgumentName: "url",
            fixtureIDs: ["ubuntu-24.04.4-desktop-amd64", "ubuntu-24.04.4-live-server-amd64"],
            limitations: ["Secure Boot requires separate complete child-payload evidence."],
            priority: 100,
            notes: "The exact 24.04.4 release/layout is the first VM and physical qualification target."
        ),
        BootRecipe(
            id: "org.pxestudio.debian.stable",
            displayName: "Debian stable netinst and live",
            family: .debian,
            secureBootPolicy: .unsupported,
            validatedReleasePatterns: ["12*", "13*"],
            strategy: .linuxKernel,
            detection: RecipeDetectionRule(
                volumeLabelPatterns: ["*debian*"],
                optionalPathPatterns: ["isolinux/menu.cfg", "boot/grub/grub.cfg"]
            ),
            assets: [
                RecipeAssetRule(role: "kernel", kind: .kernel, candidatePaths: ["install.amd/vmlinuz", "live/vmlinuz*"]),
                RecipeAssetRule(role: "initrd", kind: .initrd, candidatePaths: ["install.amd/initrd.gz", "live/initrd*"]),
            ],
            kernelArguments: ["ip=dhcp"],
            readinessTier: .actionRequired,
            installationSourceStrategy: .incomplete,
            fixtureIDs: ["debian-13-netinst-amd64", "debian-13-live-amd64"],
            limitations: ["The live/root filesystem source strategy is not yet complete."],
            priority: 90,
            notes: "Detection and asset extraction are retained without claiming an installer entrypoint."
        ),
        BootRecipe(
            id: "org.pxestudio.fedora",
            displayName: "Fedora Workstation and Server",
            family: .fedora,
            secureBootPolicy: .unsupported,
            validatedReleasePatterns: ["43*", "44*"],
            strategy: .linuxKernel,
            detection: RecipeDetectionRule(
                volumeLabelPatterns: ["Fedora-*"],
                requiredPathPatterns: ["images/pxeboot/vmlinuz", "images/pxeboot/initrd.img"]
            ),
            assets: [
                RecipeAssetRule(role: "kernel", kind: .kernel, candidatePaths: ["images/pxeboot/vmlinuz"]),
                RecipeAssetRule(role: "initrd", kind: .initrd, candidatePaths: ["images/pxeboot/initrd.img"]),
            ],
            kernelArguments: ["ip=dhcp"],
            readinessTier: .actionRequired,
            installationSourceStrategy: .incomplete,
            fixtureIDs: ["fedora-44-workstation-x86_64", "fedora-44-server-x86_64"],
            limitations: ["A complete Anaconda tree and verified inst.stage2 source are required."],
            priority: 90,
            notes: "The shared images/pxeboot layout is detection evidence only."
        ),
        BootRecipe(
            id: "org.pxestudio.archlinux",
            displayName: "Arch Linux monthly ISO",
            family: .archLinux,
            secureBootPolicy: .unsupported,
            validatedReleasePatterns: ["2026.*"],
            strategy: .linuxKernel,
            detection: RecipeDetectionRule(
                volumeLabelPatterns: ["ARCH_*"],
                requiredPathPatterns: ["arch/boot/x86_64/vmlinuz-linux", "arch/boot/x86_64/initramfs-linux.img"]
            ),
            assets: [
                RecipeAssetRule(role: "kernel", kind: .kernel, candidatePaths: ["arch/boot/x86_64/vmlinuz-linux"]),
                RecipeAssetRule(role: "initrd", kind: .initrd, candidatePaths: ["arch/boot/x86_64/initramfs-linux.img"]),
            ],
            kernelArguments: ["ip=dhcp"],
            readinessTier: .actionRequired,
            installationSourceStrategy: .incomplete,
            fixtureIDs: ["arch-2026.08.01-x86_64"],
            limitations: ["The complete archiso payload and release-specific HTTP source are required."],
            priority: 90
        ),
        BootRecipe(
            id: "org.pxestudio.bazzite",
            displayName: "Bazzite (detection only)",
            family: .custom,
            secureBootPolicy: .unsupported,
            validatedReleasePatterns: [],
            strategy: .linuxKernel,
            detection: RecipeDetectionRule(
                volumeLabelPatterns: ["*bazzite*"],
                requiredPathPatterns: ["images/pxeboot/vmlinuz", "images/pxeboot/initrd.img"]
            ),
            assets: [
                RecipeAssetRule(role: "kernel", kind: .kernel, candidatePaths: ["images/pxeboot/vmlinuz"]),
                RecipeAssetRule(role: "initrd", kind: .initrd, candidatePaths: ["images/pxeboot/initrd.img"]),
            ],
            readinessTier: .actionRequired,
            installationSourceStrategy: .incomplete,
            fixtureIDs: ["bazzite-detection-x86_64"],
            limitations: ["Exact Atomic image, ostree/live source, firmware, and payload-trust evidence are required."],
            priority: 140
        ),
        BootRecipe(
            id: "org.pxestudio.cachyos",
            displayName: "CachyOS (detection only)",
            family: .custom,
            secureBootPolicy: .unsupported,
            validatedReleasePatterns: [],
            strategy: .linuxKernel,
            detection: RecipeDetectionRule(
                volumeLabelPatterns: ["*cachyos*"],
                requiredPathPatterns: ["arch/boot/x86_64/vmlinuz-linux", "arch/boot/x86_64/initramfs-linux.img"]
            ),
            assets: [
                RecipeAssetRule(role: "kernel", kind: .kernel, candidatePaths: ["arch/boot/x86_64/vmlinuz-linux"]),
                RecipeAssetRule(role: "initrd", kind: .initrd, candidatePaths: ["arch/boot/x86_64/initramfs-linux.img"]),
            ],
            readinessTier: .actionRequired,
            installationSourceStrategy: .incomplete,
            fixtureIDs: ["cachyos-detection-x86_64"],
            limitations: ["Exact derivative layout, microcode ordering, complete payload source, and release evidence are required."],
            priority: 140
        ),
        BootRecipe(
            id: "org.pxestudio.pop-os",
            displayName: "Pop!_OS (detection only)",
            family: .custom,
            secureBootPolicy: .unsupported,
            validatedReleasePatterns: [],
            strategy: .linuxKernel,
            detection: RecipeDetectionRule(
                volumeLabelPatterns: ["*pop*os*"],
                requiredPathPatterns: ["casper/vmlinuz", "casper/initrd*"]
            ),
            assets: [
                RecipeAssetRule(role: "kernel", kind: .kernel, candidatePaths: ["casper/vmlinuz"]),
                RecipeAssetRule(role: "initrd", kind: .initrd, candidatePaths: ["casper/initrd*"])
            ],
            readinessTier: .actionRequired,
            installationSourceStrategy: .incomplete,
            fixtureIDs: ["pop-os-detection-x86_64"],
            limitations: ["Exact Intel/NVIDIA variant, casper/rootfs source, firmware, and trust evidence are required."],
            priority: 140
        ),
        BootRecipe(
            id: "org.pxestudio.nobara",
            displayName: "Nobara (detection only)",
            family: .custom,
            secureBootPolicy: .unsupported,
            validatedReleasePatterns: [],
            strategy: .linuxKernel,
            detection: RecipeDetectionRule(
                volumeLabelPatterns: ["*nobara*"],
                requiredPathPatterns: ["images/pxeboot/vmlinuz", "images/pxeboot/initrd.img"]
            ),
            assets: [
                RecipeAssetRule(role: "kernel", kind: .kernel, candidatePaths: ["images/pxeboot/vmlinuz"]),
                RecipeAssetRule(role: "initrd", kind: .initrd, candidatePaths: ["images/pxeboot/initrd.img"])
            ],
            readinessTier: .actionRequired,
            installationSourceStrategy: .incomplete,
            fixtureIDs: ["nobara-detection-x86_64"],
            limitations: ["Exact edition/release detection, Anaconda/live payload source, firmware, and trust evidence are required."],
            priority: 140
        ),
    ])
}
