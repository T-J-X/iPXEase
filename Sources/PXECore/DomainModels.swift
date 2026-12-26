import Foundation

public enum OperatingSystemFamily: String, Codable, CaseIterable, Hashable, Sendable {
    case ubuntu
    case debian
    case fedora
    case archLinux
    case windows
    case custom
    case unknown
}

public enum MachineArchitecture: String, Codable, CaseIterable, Hashable, Sendable {
    case x86_64
    case arm64
    case i386
    case unknown
}

/// Operator intent for selecting compatible hardware-specific installation
/// inputs. This is a routing hint for the typed driver/catalog workflow, not a
/// claim that a source supports every machine from that vendor.
public enum BootHardwareTarget: String, Codable, CaseIterable, Hashable, Sendable {
    case clientDecides
    case intel
    case amd
    case other

    public var title: String {
        switch self {
        case .clientDecides: "Client decides"
        case .intel: "Intel"
        case .amd: "AMD"
        case .other: "Other / vendor-neutral"
        }
    }

    public var detail: String {
        switch self {
        case .clientDecides:
            "Let the client and the exact compatible catalog entry determine the hardware path."
        case .intel:
            "Prefer exact Intel hardware IDs when selecting signed driver packages; generation labels are not sufficient."
        case .amd:
            "Prefer exact AMD hardware IDs when selecting signed driver packages; vendor support remains catalog-driven."
        case .other:
            "Use the same exact hardware-ID, architecture, OS, and signature checks for any supported vendor."
        }
    }
}

public enum FirmwareMode: String, Codable, CaseIterable, Hashable, Sendable {
    case legacyBIOS
    case uefiX64
}

public struct TestClientStatus: Codable, Sendable, Equatable {
    public var evidenceRoot: String?
    public var running: Bool
    public var qemuPID: Int32?
    public var serialTail: String
    public var startedAt: Date?
    /// Nil for complete cleanup; a bounded detail retains an explicit retry route.
    public var cleanupDetail: String?

    public init(
        evidenceRoot: String? = nil,
        running: Bool = false,
        qemuPID: Int32? = nil,
        serialTail: String = "",
        startedAt: Date? = nil,
        cleanupDetail: String? = nil
    ) {
        self.evidenceRoot = evidenceRoot
        self.running = running
        self.qemuPID = qemuPID
        self.serialTail = serialTail
        self.startedAt = startedAt
        self.cleanupDetail = cleanupDetail
    }
}

public enum SecureBootPolicy: String, Codable, CaseIterable, Hashable, Sendable {
    case required
    case supported
    case unsupported
}

/// Selects whether a client is handed the ordinary interactive installer or a
/// separately validated unattended-install adapter.
public enum BootInstallMode: String, Codable, CaseIterable, Hashable, Sendable {
    case manual
    case automated
}

/// Selects whether a Windows profile obtains its installer source through SMB.
/// A local-media draft does not request SMB at all. Guest/no-password access
/// remains explicitly non-qualifying; the Windows PXE/Q2 route is always
/// provider-managed and session-scoped.
public enum WindowsSMBProfileMode: String, Codable, CaseIterable, Hashable, Sendable {
    case authenticatedSession
    case notRequired
    case guestLabNonQualifying

    public var displayName: String {
        switch self {
        case .authenticatedSession: "Provider-managed authenticated SMB"
        case .notRequired: "SMB not required / local source"
        case .guestLabNonQualifying: "Guest / no-password lab (not Q2)"
        }
    }

    public var help: String {
        switch self {
        case .authenticatedSession:
            "The qualified worker creates a one-time, per-client credential and ACL; the secret is not placed in the boot profile or logs."
        case .notRequired:
            "Use this for a local installer source when SMB is not part of the user's route. The network Windows PXE/Q2 source still requires provider-managed authenticated SMB."
        case .guestLabNonQualifying:
            "Temporary guest/no-password access is for disposable local testing only. It cannot be enabled or count as Windows Q2 evidence."
        }
    }
}

/// Typed configuration formats planned by the unattended-install track.
///
/// These cases identify and validate configuration bundles; they do not by
/// themselves claim that the production publisher can deliver the format.
public enum AutomatedInstallAdapter: String, Codable, CaseIterable, Hashable, Sendable {
    case ubuntuAutoinstall
    case debianPreseed
    case fedoraKickstart
    case ignition
    case windowsUnattend

    public var displayName: String {
        switch self {
        case .ubuntuAutoinstall: "Ubuntu autoinstall"
        case .debianPreseed: "Debian Preseed"
        case .fedoraKickstart: "Fedora Kickstart"
        case .ignition: "Ignition"
        case .windowsUnattend: "Windows unattend"
        }
    }

    public var supportedOperatingSystemFamilies: [OperatingSystemFamily] {
        switch self {
        case .ubuntuAutoinstall: [.ubuntu]
        case .debianPreseed: [.debian]
        case .fedoraKickstart: [.fedora]
        case .ignition: [.custom]
        case .windowsUnattend: [.windows]
        }
    }

    public func supports(_ family: OperatingSystemFamily) -> Bool {
        supportedOperatingSystemFamilies.contains(family)
    }

    public var publicationBlockReason: AutomatedInstallPublicationBlockReason? {
        switch self {
        case .ubuntuAutoinstall:
            nil
        case .debianPreseed, .fedoraKickstart, .ignition, .windowsUnattend:
            .adapterNotQualified
        }
    }

    public var isPublicationAvailable: Bool { publicationBlockReason == nil }

    /// Indicates that the imported image can carry a complete, exact
    /// unattended configuration reference in a profile. This is deliberately
    /// separate from production client-menu publication: a profile may be
    /// prepared and enabled for local/qualification use before its full
    /// firmware-to-installer route is qualified.
    public var isConfigurationAvailable: Bool {
        switch self {
        case .ubuntuAutoinstall, .windowsUnattend:
            true
        case .debianPreseed, .fedoraKickstart, .ignition:
            false
        }
    }

    public var availabilityHelp: String {
        switch self {
        case .ubuntuAutoinstall:
            "Ubuntu unattended is available for imported images with the exact signed, hash-bound NoCloud bundle. Client publication remains independently qualified."
        case .windowsUnattend:
            "Windows unattended is available for every imported Windows image with the bundled, hash-bound answer-file adapter. Choose a product key or skip it; client publication remains independently verified."
        case .debianPreseed, .fedoraKickstart, .ignition:
            "\(displayName) does not yet have a bundled, verified unattended configuration for this image family."
        }
    }
}

public enum AutomatedInstallPublicationBlockReason: String, Codable, Hashable, Sendable {
    case configurationMissing
    case adapterNotQualified

    public var serviceMessage: String {
        switch self {
        case .configurationMissing:
            "An automated boot profile has no exact configuration-bundle reference."
        case .adapterNotQualified:
            "Automated PXE publication has not completed its required security, recovery, VM, and physical qualification."
        }
    }
}

public enum BootInstallPublicationPolicy {
    /// Validates whether the profile has a complete, exact unattended
    /// configuration reference. This is the profile-editing gate; it is not
    /// the client-menu qualification gate.
    public static func configurationBlockReason(
        for profile: BootProfile
    ) -> AutomatedInstallPublicationBlockReason? {
        switch profile.installMode {
        case .manual:
            return nil
        case .automated:
            guard let reference = profile.automatedInstall else {
                return .configurationMissing
            }
            return reference.adapter.isConfigurationAvailable ? nil : .adapterNotQualified
        }
    }

    /// Validates whether the profile's unattended adapter is qualified for
    /// durable production publication. Keep this stricter than
    /// `configurationBlockReason` so local and qualification profiles can be
    /// enabled without making an unqualified network menu claim.
    public static func blockReason(
        for profile: BootProfile
    ) -> AutomatedInstallPublicationBlockReason? {
        switch profile.installMode {
        case .manual:
            return nil
        case .automated:
            guard let reference = profile.automatedInstall else {
                return .configurationMissing
            }
            return reference.adapter.publicationBlockReason
        }
    }
}

/// Product qualification that is stricter than local media inspection.
///
/// A media image can be structurally Ready while its complete client delivery
/// path is still awaiting retained VM or physical evidence. Keeping that
/// distinction explicit prevents a locally validated image from becoming a
/// production client-menu claim.
public enum BootClientPublicationBlockReason: String, Codable, Hashable, Sendable {
    case ubuntuQ0Q1EvidenceRequired
    case windowsQ2EvidenceRequired
    case familyQualificationEvidenceRequired

    public var serviceMessage: String {
        switch self {
        case .ubuntuQ0Q1EvidenceRequired:
            "Ubuntu client publication remains unavailable until the firmware-to-iPXE menu path and declared installer or live entrypoint have retained Q0/Q1 evidence."
        case .windowsQ2EvidenceRequired:
            "Windows client publication remains unavailable until the complete wimboot, WinPE, and session-scoped install-source path has retained Q2 evidence."
        case .familyQualificationEvidenceRequired:
            "Client publication remains unavailable until this image family has a reviewed firmware-to-client qualification record and retained recovery evidence."
        }
    }
}

public enum BootClientPublicationPolicy {
    public static func blockReason(
        for family: OperatingSystemFamily
    ) -> BootClientPublicationBlockReason? {
        switch family {
        case .ubuntu:
            .ubuntuQ0Q1EvidenceRequired
        case .windows:
            .windowsQ2EvidenceRequired
        case .debian, .fedora, .archLinux, .custom, .unknown:
            .familyQualificationEvidenceRequired
        }
    }

    /// Evaluates the only supported transition from local readiness to client
    /// publication.  The simple family overload above intentionally remains
    /// fail-closed for callers that do not possess helper-authorized evidence.
    /// This overload is for the publication boundary: every requested
    /// firmware/path dimension must have an exact, currently admitted record
    /// for every gate required by that family.  A record for one firmware,
    /// gate, image, generation, or topology never broadens to another path.
    public static func blockReason(
        for family: OperatingSystemFamily,
        qualificationRecords: [QualificationEvidenceRecord],
        dimensions: [QualificationEvidenceDimensions],
        now: Date = Date()
    ) -> BootClientPublicationBlockReason? {
        guard let staticReason = blockReason(for: family) else { return nil }
        guard !dimensions.isEmpty else { return staticReason }

        for dimension in dimensions {
            let requiredGates: [QualificationGate] = switch family {
            case .ubuntu:
                [.q0, .q1]
            case .windows:
                dimension.secureBoot ? [.q0, .q2SecureBoot] : [.q0, .q2]
            case .debian, .fedora, .archLinux, .custom, .unknown:
                []
            }
            guard !requiredGates.isEmpty,
                  requiredGates.allSatisfy({ gate in
                      qualificationRecords.contains {
                          $0.gate == gate && $0.admits(dimension, now: now)
                      }
                  }) else {
                return staticReason
            }
        }
        return nil
    }
}

/// An opaque unattended configuration bundle already verified as an immutable
/// support asset in an exact signed recipe-pack version. Configuration bytes
/// and secrets deliberately never enter boot profiles, snapshots, or logs.
public struct AutomatedInstallConfigurationReference: Codable, Hashable, Sendable {
    public var adapter: AutomatedInstallAdapter
    public var recipePack: RecipePackVersionReference
    public var recipePackManifestSHA256: String
    public var bundleAsset: RecipePackSupportAsset

    public init(
        adapter: AutomatedInstallAdapter,
        recipePack: RecipePackVersionReference,
        recipePackManifestSHA256: String,
        bundleAsset: RecipePackSupportAsset
    ) {
        self.adapter = adapter
        self.recipePack = recipePack
        self.recipePackManifestSHA256 = recipePackManifestSHA256
        self.bundleAsset = bundleAsset
    }
}

public struct BootInstallModeAvailability: Codable, Hashable, Sendable, Identifiable {
    public var mode: BootInstallMode
    public var title: String
    public var isAvailable: Bool
    public var help: String
    public var adapters: [AutomatedInstallAdapter]

    public var id: BootInstallMode { mode }

    public init(
        mode: BootInstallMode,
        title: String,
        isAvailable: Bool,
        help: String,
        adapters: [AutomatedInstallAdapter] = []
    ) {
        self.mode = mode
        self.title = title
        self.isAvailable = isAvailable
        self.help = help
        self.adapters = adapters
    }
}

public enum BootInstallCapabilityCatalog {
    public static func options(for family: OperatingSystemFamily) -> [BootInstallModeAvailability] {
        let adapters = AutomatedInstallAdapter.allCases.filter { $0.supports(family) }
        let manualTitle = "Manual"
        let automatedTitle = "Unattended"
        let automatedHelp: String
        if adapters.isEmpty {
            automatedHelp = "No automated-install configuration adapter is defined for this operating-system family."
        } else {
            automatedHelp = adapters.map(\.availabilityHelp).joined(separator: " ")
        }
        return [
            BootInstallModeAvailability(
                mode: .manual,
                title: manualTitle,
                isAvailable: true,
                help: "The client uses the validated interactive installer, live environment, or recovery flow."
            ),
            BootInstallModeAvailability(
                mode: .automated,
                title: automatedTitle,
                isAvailable: adapters.contains(where: \.isConfigurationAvailable),
                help: automatedHelp,
                adapters: adapters
            ),
        ]
    }
}

public struct OperatingSystemDescriptor: Codable, Hashable, Sendable {
    public var family: OperatingSystemFamily
    public var name: String
    public var release: String?
    public var edition: String?
    public var architecture: MachineArchitecture

    public init(
        family: OperatingSystemFamily,
        name: String,
        release: String? = nil,
        edition: String? = nil,
        architecture: MachineArchitecture = .x86_64
    ) {
        self.family = family
        self.name = name
        self.release = release
        self.edition = edition
        self.architecture = architecture
    }
}

public enum BootAssetKind: String, Codable, CaseIterable, Hashable, Sendable {
    case installationMedia
    case kernel
    case initrd
    case shim
    case wimboot
    case windowsBootManager
    case windowsBCD
    case windowsBootSDI
    case windowsBootWIM
    case metadata
    case other
}

public struct BootAsset: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var kind: BootAssetKind
    public var relativePath: ManagedRelativePath
    public var byteCount: Int64?
    public var sha256: String?

    public init(
        id: UUID = UUID(),
        kind: BootAssetKind,
        relativePath: ManagedRelativePath,
        byteCount: Int64? = nil,
        sha256: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.relativePath = relativePath
        self.byteCount = byteCount
        self.sha256 = sha256
    }
}

public enum BootImageStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case importing
    case ready
    case actionRequired
    case unsupported
    case failed
}

public struct BootImage: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var displayName: String
    public var sourceFilename: String
    public var sha256: String
    public var byteCount: Int64
    public var importedAt: Date
    public var updatedAt: Date
    public var operatingSystem: OperatingSystemDescriptor
    public var recipeID: String?
    public var status: BootImageStatus
    public var statusMessage: String?
    /// Present only when PXEase owns a managed ISO copy. Referenced-only
    /// catalog records remain Action Required until an explicit preparation
    /// workflow creates bootable support assets and authority.
    public var relativeISOPath: ManagedRelativePath?
    public var assets: [BootAsset]
    public var supportedFirmware: [FirmwareMode]
    public var kernelArguments: [String]?
    public var secureBootPolicy: SecureBootPolicy
    /// Bounded, authoritative metadata extracted from the inspected media.
    /// This is presentation metadata only; readiness and publication policy
    /// remain represented by `status` and `statusMessage`.
    public var metadata: [String: String]
    /// Presentation-only projection of the on-device assessment, when the
    /// admission lane produced one. Never policy; legacy records decode nil.
    public var assessment: GemmaAssessmentSummary?

    public init(
        id: UUID = UUID(),
        displayName: String,
        sourceFilename: String,
        sha256: String,
        byteCount: Int64,
        importedAt: Date = Date(),
        updatedAt: Date = Date(),
        operatingSystem: OperatingSystemDescriptor,
        recipeID: String? = nil,
        status: BootImageStatus,
        statusMessage: String? = nil,
        relativeISOPath: ManagedRelativePath?,
        assets: [BootAsset] = [],
        supportedFirmware: [FirmwareMode] = [],
        kernelArguments: [String]? = nil,
        secureBootPolicy: SecureBootPolicy = .unsupported,
        metadata: [String: String] = [:],
        assessment: GemmaAssessmentSummary? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.sourceFilename = sourceFilename
        self.sha256 = sha256
        self.byteCount = byteCount
        self.importedAt = importedAt
        self.updatedAt = updatedAt
        self.operatingSystem = operatingSystem
        self.recipeID = recipeID
        self.status = status
        self.statusMessage = statusMessage
        self.relativeISOPath = relativeISOPath
        self.assets = assets
        self.supportedFirmware = supportedFirmware
        self.kernelArguments = kernelArguments
        self.secureBootPolicy = secureBootPolicy
        self.metadata = metadata
        self.assessment = assessment
    }

    private enum CodingKeys: String, CodingKey {
        case id, displayName, sourceFilename, sha256, byteCount, importedAt, updatedAt
        case operatingSystem, recipeID, status, statusMessage, relativeISOPath, assets
        case supportedFirmware, kernelArguments, secureBootPolicy, metadata, assessment
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        displayName = try values.decode(String.self, forKey: .displayName)
        sourceFilename = try values.decode(String.self, forKey: .sourceFilename)
        sha256 = try values.decode(String.self, forKey: .sha256)
        byteCount = try values.decode(Int64.self, forKey: .byteCount)
        importedAt = try values.decode(Date.self, forKey: .importedAt)
        updatedAt = try values.decode(Date.self, forKey: .updatedAt)
        operatingSystem = try values.decode(OperatingSystemDescriptor.self, forKey: .operatingSystem)
        recipeID = try values.decodeIfPresent(String.self, forKey: .recipeID)
        status = try values.decode(BootImageStatus.self, forKey: .status)
        statusMessage = try values.decodeIfPresent(String.self, forKey: .statusMessage)
        relativeISOPath = try values.decodeIfPresent(ManagedRelativePath.self, forKey: .relativeISOPath)
        assets = try values.decodeIfPresent([BootAsset].self, forKey: .assets) ?? []
        supportedFirmware = try values.decodeIfPresent([FirmwareMode].self, forKey: .supportedFirmware) ?? []
        kernelArguments = try values.decodeIfPresent([String].self, forKey: .kernelArguments)
        secureBootPolicy = try values.decodeIfPresent(SecureBootPolicy.self, forKey: .secureBootPolicy) ?? .unsupported
        metadata = try values.decodeIfPresent([String: String].self, forKey: .metadata) ?? [:]
        assessment = try values.decodeIfPresent(GemmaAssessmentSummary.self, forKey: .assessment)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(displayName, forKey: .displayName)
        try values.encode(sourceFilename, forKey: .sourceFilename)
        try values.encode(sha256, forKey: .sha256)
        try values.encode(byteCount, forKey: .byteCount)
        try values.encode(importedAt, forKey: .importedAt)
        try values.encode(updatedAt, forKey: .updatedAt)
        try values.encode(operatingSystem, forKey: .operatingSystem)
        try values.encodeIfPresent(recipeID, forKey: .recipeID)
        try values.encode(status, forKey: .status)
        try values.encodeIfPresent(statusMessage, forKey: .statusMessage)
        try values.encodeIfPresent(relativeISOPath, forKey: .relativeISOPath)
        try values.encode(assets, forKey: .assets)
        try values.encode(supportedFirmware, forKey: .supportedFirmware)
        try values.encodeIfPresent(kernelArguments, forKey: .kernelArguments)
        try values.encode(secureBootPolicy, forKey: .secureBootPolicy)
        try values.encode(metadata, forKey: .metadata)
        try values.encodeIfPresent(assessment, forKey: .assessment)
    }
}

/// The source mode recorded by a user-created customization draft.  This is
/// descriptive intent only; it never grants ownership of a referenced source
/// or changes the immutable image/source authority.
public enum BootInstallSourceMode: String, Codable, CaseIterable, Hashable, Sendable {
    case managedCopy
    case referencedInPlace
    case derivedSession
}

/// A tri-state Secure Boot choice for an Action Required draft.  `unspecified`
/// is deliberately distinct from an observed or qualified Secure Boot fact.
public enum BootSecureBootIntent: String, Codable, CaseIterable, Hashable, Sendable {
    case unspecified
    case required
    case notRequired
}

public enum BootMetadataFactOrigin: String, Codable, CaseIterable, Hashable, Sendable {
    case observed
    case suggested
    case userOverride
}

/// Bounded provenance attached to an editable metadata value.  It is retained
/// so a draft can explain where a value came from without promoting it to
/// qualification evidence.
public struct BootMetadataFact: Codable, Hashable, Sendable, Identifiable {
    public var key: String
    public var value: String
    public var origin: BootMetadataFactOrigin
    public var source: String
    public var parserVersion: String
    public var observedAt: Date

    public var id: String { key }

    public init(
        key: String,
        value: String,
        origin: BootMetadataFactOrigin,
        source: String,
        parserVersion: String,
        observedAt: Date = Date()
    ) {
        self.key = key
        self.value = value
        self.origin = origin
        self.source = source
        self.parserVersion = parserVersion
        self.observedAt = observedAt
    }
}

public struct BootFirmwareBranch: Codable, Hashable, Sendable, Identifiable {
    public var firmware: FirmwareMode
    public var kernelArguments: [String]
    public var assetPaths: [ManagedRelativePath]

    public var id: FirmwareMode { firmware }

    public init(
        firmware: FirmwareMode,
        kernelArguments: [String] = [],
        assetPaths: [ManagedRelativePath] = []
    ) {
        self.firmware = firmware
        self.kernelArguments = kernelArguments
        self.assetPaths = assetPaths
    }
}

/// An explicitly unqualified recipe proposal.  A draft may be inspected and
/// edited, but the publisher only accepts a separately verified recipe-pack
/// reference through `AutomatedInstallConfigurationReference`.
public struct BootRecipeDraft: Codable, Hashable, Sendable {
    public var identifier: String?
    public var notes: String
    public var validity: RecipeReadinessTier

    public init(
        identifier: String? = nil,
        notes: String = "",
        validity: RecipeReadinessTier = .actionRequired
    ) {
        self.identifier = identifier
        self.notes = notes
        self.validity = validity
    }
}

/// An explicit, hash-bound selection of managed Windows driver bytes. This
/// reference grants no image qualification or hardware-compatibility claim.
public struct WindowsDriverDeliveryReference: Codable, Hashable, Sendable {
    public var sourceID: UUID
    public var manifest: BootAsset

    public init(sourceID: UUID, manifest: BootAsset) {
        self.sourceID = sourceID
        self.manifest = manifest
    }

    public func validateForPersistence() throws {
        guard manifest.kind == .metadata,
              manifest.relativePath.rawValue == "DriverPayloads/\(sourceID.uuidString)/manifest.json",
              let byteCount = manifest.byteCount, (1...65_536).contains(byteCount),
              let sha256 = manifest.sha256, sha256.utf8.count == 64,
              sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw CatalogMetadataContractError.invalid(
                "The selected Windows driver package does not have a canonical, hash-bound manifest."
            )
        }
    }
}

/// Durable, typed user intent for a boot/install profile. Descriptive fields
/// remain draft metadata and never unlock an image or claim qualification.
/// The optional driver payload is delivered only after independent byte checks.
public struct BootInstallCustomizationProfile: Codable, Hashable, Sendable {
    public var displayName: String
    public var notes: String
    public var family: OperatingSystemFamily?
    public var baseFamily: OperatingSystemFamily?
    public var release: String?
    public var edition: String?
    public var language: String?
    public var architecture: MachineArchitecture
    public var hardwareTarget: BootHardwareTarget?
    public var partitionLayout: String?
    public var firmwareIntent: [FirmwareMode]
    public var secureBootIntent: BootSecureBootIntent
    public var sourceMode: BootInstallSourceMode
    public var assets: [BootAsset]
    public var firmwareBranches: [BootFirmwareBranch]
    public var driverSourceID: UUID?
    /// Optional operational driver selection. Publication independently verifies
    /// its managed bytes; draft driver inventory IDs alone are not delivered.
    public var windowsDriverPayload: WindowsDriverDeliveryReference?
    public var recipeDraft: BootRecipeDraft?
    public var observedFacts: [BootMetadataFact]
    public var suggestions: [BootMetadataFact]
    public var overrides: [BootMetadataFact]
    public var blockedReasons: [String]
    public var warnings: [String]

    public init(
        displayName: String = "",
        notes: String = "",
        family: OperatingSystemFamily? = nil,
        baseFamily: OperatingSystemFamily? = nil,
        release: String? = nil,
        edition: String? = nil,
        language: String? = nil,
        architecture: MachineArchitecture = .unknown,
        hardwareTarget: BootHardwareTarget? = nil,
        partitionLayout: String? = nil,
        firmwareIntent: [FirmwareMode] = [],
        secureBootIntent: BootSecureBootIntent = .unspecified,
        sourceMode: BootInstallSourceMode = .managedCopy,
        assets: [BootAsset] = [],
        firmwareBranches: [BootFirmwareBranch] = [],
        driverSourceID: UUID? = nil,
        windowsDriverPayload: WindowsDriverDeliveryReference? = nil,
        recipeDraft: BootRecipeDraft? = nil,
        observedFacts: [BootMetadataFact] = [],
        suggestions: [BootMetadataFact] = [],
        overrides: [BootMetadataFact] = [],
        blockedReasons: [String] = [],
        warnings: [String] = []
    ) {
        self.displayName = displayName
        self.notes = notes
        self.family = family
        self.baseFamily = baseFamily
        self.release = release
        self.edition = edition
        self.language = language
        self.architecture = architecture
        self.hardwareTarget = hardwareTarget
        self.partitionLayout = partitionLayout
        self.firmwareIntent = firmwareIntent
        self.secureBootIntent = secureBootIntent
        self.sourceMode = sourceMode
        self.assets = assets
        self.firmwareBranches = firmwareBranches
        self.driverSourceID = driverSourceID
        self.windowsDriverPayload = windowsDriverPayload
        self.recipeDraft = recipeDraft
        self.observedFacts = observedFacts
        self.suggestions = suggestions
        self.overrides = overrides
        self.blockedReasons = blockedReasons
        self.warnings = warnings
    }
}

public struct BootProfile: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var imageID: UUID
    public var isEnabled: Bool
    public var isDefault: Bool
    public var sortOrder: Int
    public var timeoutSeconds: Int
    public var allowedFirmware: [FirmwareMode]
    public var kernelArguments: [String]
    public var customScript: String?
    public var installMode: BootInstallMode
    public var windowsSMBMode: WindowsSMBProfileMode
    public var automatedInstall: AutomatedInstallConfigurationReference?
    public var unattendedPayload: UnattendedInstallPayload?
    public var customization: BootInstallCustomizationProfile?
    public var revision: UInt64
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        imageID: UUID,
        isEnabled: Bool = true,
        isDefault: Bool = false,
        sortOrder: Int = 0,
        timeoutSeconds: Int = 8,
        allowedFirmware: [FirmwareMode] = FirmwareMode.allCases,
        kernelArguments: [String] = [],
        customScript: String? = nil,
        installMode: BootInstallMode = .manual,
        windowsSMBMode: WindowsSMBProfileMode = .authenticatedSession,
        automatedInstall: AutomatedInstallConfigurationReference? = nil,
        unattendedPayload: UnattendedInstallPayload? = nil,
        customization: BootInstallCustomizationProfile? = nil,
        revision: UInt64 = 1,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.imageID = imageID
        self.isEnabled = isEnabled
        self.isDefault = isDefault
        self.sortOrder = sortOrder
        self.timeoutSeconds = timeoutSeconds
        self.allowedFirmware = allowedFirmware
        self.kernelArguments = kernelArguments
        self.customScript = customScript
        self.installMode = installMode
        self.windowsSMBMode = windowsSMBMode
        self.automatedInstall = automatedInstall
        self.unattendedPayload = unattendedPayload
        self.customization = customization
        self.revision = revision
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, imageID, isEnabled, isDefault, sortOrder, timeoutSeconds
        case allowedFirmware, kernelArguments, customScript, installMode, windowsSMBMode, automatedInstall
        case unattendedPayload, customization
        case revision, createdAt, updatedAt
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        imageID = try values.decode(UUID.self, forKey: .imageID)
        isEnabled = try values.decode(Bool.self, forKey: .isEnabled)
        isDefault = try values.decode(Bool.self, forKey: .isDefault)
        sortOrder = try values.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0
        timeoutSeconds = try values.decodeIfPresent(Int.self, forKey: .timeoutSeconds) ?? 8
        allowedFirmware = try values.decode([FirmwareMode].self, forKey: .allowedFirmware)
        kernelArguments = try values.decode([String].self, forKey: .kernelArguments)
        customScript = try values.decodeIfPresent(String.self, forKey: .customScript)
        installMode = try values.decodeIfPresent(BootInstallMode.self, forKey: .installMode) ?? .manual
        windowsSMBMode = try values.decodeIfPresent(WindowsSMBProfileMode.self, forKey: .windowsSMBMode)
            ?? .authenticatedSession
        automatedInstall = try values.decodeIfPresent(
            AutomatedInstallConfigurationReference.self,
            forKey: .automatedInstall
        )
        unattendedPayload = try values.decodeIfPresent(
            UnattendedInstallPayload.self,
            forKey: .unattendedPayload
        )
        customization = try values.decodeIfPresent(
            BootInstallCustomizationProfile.self,
            forKey: .customization
        )
        revision = try values.decodeIfPresent(UInt64.self, forKey: .revision) ?? 1
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        updatedAt = try values.decode(Date.self, forKey: .updatedAt)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(name, forKey: .name)
        try values.encode(imageID, forKey: .imageID)
        try values.encode(isEnabled, forKey: .isEnabled)
        try values.encode(isDefault, forKey: .isDefault)
        try values.encode(sortOrder, forKey: .sortOrder)
        try values.encode(timeoutSeconds, forKey: .timeoutSeconds)
        try values.encode(allowedFirmware, forKey: .allowedFirmware)
        try values.encode(kernelArguments, forKey: .kernelArguments)
        try values.encodeIfPresent(customScript, forKey: .customScript)
        try values.encode(installMode, forKey: .installMode)
        try values.encode(windowsSMBMode, forKey: .windowsSMBMode)
        try values.encodeIfPresent(automatedInstall, forKey: .automatedInstall)
        try values.encodeIfPresent(unattendedPayload, forKey: .unattendedPayload)
        try values.encodeIfPresent(customization, forKey: .customization)
        try values.encode(revision, forKey: .revision)
        try values.encode(createdAt, forKey: .createdAt)
        try values.encode(updatedAt, forKey: .updatedAt)
    }
}

public struct ClientIdentity: Codable, Hashable, Sendable {
    public var macAddress: MACAddress
    public var ipAddress: IPv4Address?
    public var hostName: String?
    public var architecture: MachineArchitecture
    public var firmware: FirmwareMode?
    public var vendor: String?

    public init(
        macAddress: MACAddress,
        ipAddress: IPv4Address? = nil,
        hostName: String? = nil,
        architecture: MachineArchitecture = .unknown,
        firmware: FirmwareMode? = nil,
        vendor: String? = nil
    ) {
        self.macAddress = macAddress
        self.ipAddress = ipAddress
        self.hostName = hostName
        self.architecture = architecture
        self.firmware = firmware
        self.vendor = vendor
    }
}

public enum ClientSessionStage: String, Codable, CaseIterable, Hashable, Sendable {
    case discovered
    case proxyDHCPOffered
    case tftpBootstrap
    case ipxeMenu
    case transferringAssets
    case installerStarted
    case completed
    case failed
}

public struct ClientSessionEvent: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var sequence: UInt64
    public var timestamp: Date
    public var stage: ClientSessionStage
    public var message: String

    public init(
        id: UUID = UUID(),
        sequence: UInt64,
        timestamp: Date = Date(),
        stage: ClientSessionStage,
        message: String
    ) {
        self.id = id
        self.sequence = sequence
        self.timestamp = timestamp
        self.stage = stage
        self.message = message
    }
}

/// Immutable helper-issued identity for the local service and boot publication
/// that admitted a client session. Presentation clients may group sessions only
/// when this complete value is present and equal; absence is not permission to
/// infer a run from timestamps or network identity.
public struct DeploymentRunIdentity: Codable, Hashable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var serviceInstanceID: UUID
    public var publicationGenerationID: UUID?
    public var catalogRevision: UInt64?

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        serviceInstanceID: UUID,
        publicationGenerationID: UUID? = nil,
        catalogRevision: UInt64? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.serviceInstanceID = serviceInstanceID
        self.publicationGenerationID = publicationGenerationID
        self.catalogRevision = catalogRevision
    }
}

public struct ClientSession: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var client: ClientIdentity
    public var startedAt: Date
    public var endedAt: Date?
    public var stage: ClientSessionStage
    public var imageID: UUID?
    public var profileID: UUID?
    public var bytesTransferred: Int64
    public var errorDescription: String?
    public var events: [ClientSessionEvent]
    /// Helper-authoritative deployment-run identity. Nil identifies retained
    /// legacy evidence or a session for which the helper could not report a
    /// complete run; clients must not fabricate one.
    public var deploymentRun: DeploymentRunIdentity?
    /// Structured on-device diagnosis of the boot failure, when the Gemma
    /// tier interpreted this session's failure evidence. AI-suggested and
    /// presentation-only; never changes session authority.
    public var failureInsight: GemmaFailureVerdict?

    public init(
        id: UUID = UUID(),
        client: ClientIdentity,
        startedAt: Date = Date(),
        endedAt: Date? = nil,
        stage: ClientSessionStage = .discovered,
        imageID: UUID? = nil,
        profileID: UUID? = nil,
        bytesTransferred: Int64 = 0,
        errorDescription: String? = nil,
        events: [ClientSessionEvent] = [],
        deploymentRun: DeploymentRunIdentity? = nil,
        failureInsight: GemmaFailureVerdict? = nil
    ) {
        self.id = id
        self.client = client
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.stage = stage
        self.imageID = imageID
        self.profileID = profileID
        self.bytesTransferred = bytesTransferred
        self.errorDescription = errorDescription
        self.events = events
        self.deploymentRun = deploymentRun
        self.failureInsight = failureInsight
    }
}

public enum ImportPhase: String, Codable, CaseIterable, Hashable, Sendable {
    case queued
    case copying
    case inspecting
    case matchingRecipe
    case extracting
    case generatingScripts
    case validating
    case complete
}

public enum ImportJobState: String, Codable, CaseIterable, Hashable, Sendable {
    case queued
    case running
    case succeeded
    case failed
    case cancelled
}

public struct ImportJob: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var sourceFilename: String
    public var startedAt: Date?
    public var completedAt: Date?
    public var state: ImportJobState
    public var phase: ImportPhase
    public var progress: Double
    public var bytesCopied: Int64
    public var totalBytes: Int64?
    public var imageID: UUID?
    public var message: String?
    public var errorDescription: String?

    public init(
        id: UUID = UUID(),
        sourceFilename: String,
        startedAt: Date? = nil,
        completedAt: Date? = nil,
        state: ImportJobState = .queued,
        phase: ImportPhase = .queued,
        progress: Double = 0,
        bytesCopied: Int64 = 0,
        totalBytes: Int64? = nil,
        imageID: UUID? = nil,
        message: String? = nil,
        errorDescription: String? = nil
    ) {
        self.id = id
        self.sourceFilename = sourceFilename
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.state = state
        self.phase = phase
        self.progress = min(max(progress, 0), 1)
        self.bytesCopied = max(bytesCopied, 0)
        self.totalBytes = totalBytes
        self.imageID = imageID
        self.message = message
        self.errorDescription = errorDescription
    }
}
