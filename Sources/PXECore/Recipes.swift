import Foundation

public enum RecipeBootStrategy: String, Codable, CaseIterable, Hashable, Sendable {
    case linuxKernel
    case windowsWIM
    case customIPXE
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
        self.priority = priority
        self.notes = notes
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

    private static func match(recipe: BootRecipe, inspection: ISOInspection) -> RecipeMatch? {
        if inspection.architecture != .unknown &&
            !recipe.architectures.contains(inspection.architecture) {
            return nil
        }

        let pathPairs = inspection.relativePaths.map { ($0, $0.rawValue.lowercased()) }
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
            guard let path = pathPairs.first(where: {
                Glob.matches(pattern, value: $0.1)
            })?.0 else { return nil }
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

        for pattern in recipe.detection.optionalPathPatterns where pathPairs.contains(where: {
            Glob.matches(pattern, value: $0.1)
        }) {
            score += 2
        }

        var assets: [String: ManagedRelativePath] = [:]
        for rule in recipe.assets {
            let match = rule.candidatePaths.lazy.compactMap { candidate in
                pathPairs.first(where: { Glob.matches(candidate, value: $0.1) })?.0
            }.first
            if rule.required && match == nil { return nil }
            if let match { assets[rule.role] = match }
        }

        return RecipeMatch(recipe: recipe, score: score, resolvedAssets: assets, matchedEvidence: evidence)
    }
}

private enum Glob {
    static func matches(_ pattern: String, value: String) -> Bool {
        let pattern = Array(pattern.lowercased())
        let value = Array(value.lowercased())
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
    static let builtIn = BootRecipeManifest(recipes: [
        BootRecipe(
            id: "org.pxestudio.ubuntu.lts",
            displayName: "Ubuntu LTS Desktop and Server",
            family: .ubuntu,
            secureBootPolicy: .supported,
            validatedReleasePatterns: ["24.04*", "26.04*"],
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
            priority: 100,
            notes: "Validated for current and previous Ubuntu LTS desktop and live-server media."
        ),
        BootRecipe(
            id: "org.pxestudio.debian.stable",
            displayName: "Debian stable netinst and live",
            family: .debian,
            secureBootPolicy: .supported,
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
            priority: 90,
            notes: "Supports Debian stable netinst (install.amd) and amd64 live layouts."
        ),
        BootRecipe(
            id: "org.pxestudio.fedora",
            displayName: "Fedora Workstation and Server",
            family: .fedora,
            secureBootPolicy: .supported,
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
            priority: 90,
            notes: "The shared images/pxeboot layout covers Workstation and Server media."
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
            priority: 90
        ),
        windowsRecipe(
            id: "org.pxestudio.windows.10.22h2",
            name: "Windows 10 22H2",
            productPatterns: ["Windows 10*"],
            validatedReleases: ["22H2"]
        ),
        windowsRecipe(
            id: "org.pxestudio.windows.11",
            name: "Windows 11",
            productPatterns: ["Windows 11*"],
            validatedReleases: ["24H2", "25H2", "26H2"]
        ),
    ])

    private static func windowsRecipe(
        id: String,
        name: String,
        productPatterns: [String],
        validatedReleases: [String]
    ) -> BootRecipe {
        BootRecipe(
            id: id,
            displayName: name,
            family: .windows,
            supportedFirmware: [.legacyBIOS, .uefiX64],
            secureBootPolicy: .supported,
            validatedReleasePatterns: validatedReleases,
            strategy: .windowsWIM,
            detection: RecipeDetectionRule(
                requiredPathPatterns: ["sources/boot.wim", "boot/bcd", "boot/boot.sdi"],
                optionalPathPatterns: ["bootmgr", "efi/microsoft/boot/bootmgfw.efi"],
                requiredMetadataPatterns: ["productName": productPatterns]
            ),
            assets: [
                RecipeAssetRule(role: "bootmgr", kind: .windowsBootManager, candidatePaths: ["bootmgr", "efi/microsoft/boot/bootmgfw.efi"]),
                RecipeAssetRule(role: "bcd", kind: .windowsBCD, candidatePaths: ["boot/bcd"]),
                RecipeAssetRule(role: "boot.sdi", kind: .windowsBootSDI, candidatePaths: ["boot/boot.sdi"]),
                RecipeAssetRule(role: "boot.wim", kind: .windowsBootWIM, candidatePaths: ["sources/boot.wim"]),
            ],
            priority: 110
        )
    }
}
