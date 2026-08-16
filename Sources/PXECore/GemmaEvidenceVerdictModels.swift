import Foundation

/// Authority tier for classification metadata fields.
public enum FieldAuthority: String, Codable, CaseIterable, Hashable, Sendable {
    case deterministic
    case advisory
}

/// Provenance and authority tracking for an individual evidence or classification field.
public struct FieldProvenance: Codable, Hashable, Sendable, Equatable {
    public var source: String
    public var authority: FieldAuthority
    public var confidence: Double?

    public init(source: String, authority: FieldAuthority, confidence: Double? = nil) {
        self.source = source
        self.authority = authority
        self.confidence = confidence
    }
}

/// Image purpose classification suggested by the on-device intelligence tier.
public enum GemmaDeploymentStyle: String, Codable, CaseIterable, Hashable, Sendable {
    case unknown
    case live
    case installer
    case serverInstaller
    case netinstall
    case windowsInstaller
    case rescue
    case diagnostic
    case firmwareUtility
    case hypervisor
    case firewallAppliance
    case winPE
}

/// The boot technology the classifier infers from the evidence. Drives the
/// boot-profile suggestion; the deterministic renderer verifies every path
/// before anything is served.
public enum GemmaBootFramework: String, Codable, CaseIterable, Hashable, Sendable {
    case unknown
    case archISO
    case casper
    case dracut
    case anaconda
    case debianInstaller
    case liveOS
    case ostree
    case wimboot
    case winPE
    case grubChainload
    case systemdBoot
    case memdisk
}

/// Suggested transport tier for the boot chain. The app still makes the
/// actual networking decisions; this only annotates the recommendation.
public enum GemmaTransportPreference: String, Codable, CaseIterable, Hashable, Sendable {
    case unknown
    case tftpSuitable
    case httpRecommended
    case httpRequired
    case nfsLikely
    case isoLoopback
    case wimbootRequired
}

/// Suggested library icon. An enum only: the app chooses the bundled asset.
public enum GemmaIconSuggestion: String, Codable, CaseIterable, Hashable, Sendable {
    case unknown
    case ubuntu
    case debian
    case arch
    case fedora
    case windows
    case freebsd
    case rescue
    case diagnostics
    case unknownLinux
}

/// How well the evidence matches a known boot profile.
public enum GemmaProfileCompatibility: String, Codable, CaseIterable, Hashable, Sendable {
    case high
    case partial
    case none
}

/// Structured boot progression stages for failure classification.
public enum GemmaBootStage: String, Codable, CaseIterable, Hashable, Sendable {
    case unknown
    case dhcp
    case tftp
    case http
    case ipxeScript
    case kernelFetch
    case initrdFetch
    case kernelHandoff
    case initramfs
    case rootfsDiscovery
    case installerStage
    case postInstallReboot
}

/// The on-device Gemma tier's evidence verdict (design 13c/13d output spec).
///
/// The verdict is produced from an `ISOEvidenceBundle` (the parser stays the
/// fact boundary) and is always validated against the deterministic rules
/// before use: kernel arguments must be safe renderable tokens, boot modes
/// must be supported by the observed El Torito / EFI facts, and every
/// suggested path must exist in the bundle's own file evidence. A verdict
/// never bypasses the deterministic classifier or grants publication
/// eligibility by itself.
public struct GemmaEvidenceVerdict: Codable, Hashable, Sendable, Equatable {
    public var family: OperatingSystemFamily
    public var lineage: String?
    public var vendor: String?
    public var edition: String?
    public var editionHints: [String]
    public var architecture: MachineArchitecture
    public var deploymentStyle: GemmaDeploymentStyle
    public var bootModes: Set<FirmwareMode>
    public var bootFramework: GemmaBootFramework
    public var kernelCandidate: String?
    public var initrdCandidate: String?
    public var transportPreference: GemmaTransportPreference
    public var iconSuggestion: GemmaIconSuggestion
    public var subtitle: String?
    public var profileCompatibility: GemmaProfileCompatibility
    public var recommendedProfile: String?
    public var profileDifferences: [String]
    public var confidence: Double
    public var profileSuggestion: String?
    public var kernelArguments: [String]
    public var explanation: String?
    public var evidence: String?
    public var provenance: [String: FieldProvenance]?

    public init(
        family: OperatingSystemFamily,
        lineage: String? = nil,
        vendor: String? = nil,
        edition: String? = nil,
        editionHints: [String] = [],
        architecture: MachineArchitecture,
        deploymentStyle: GemmaDeploymentStyle = .unknown,
        bootModes: Set<FirmwareMode> = [],
        bootFramework: GemmaBootFramework = .unknown,
        kernelCandidate: String? = nil,
        initrdCandidate: String? = nil,
        transportPreference: GemmaTransportPreference = .unknown,
        iconSuggestion: GemmaIconSuggestion = .unknown,
        subtitle: String? = nil,
        profileCompatibility: GemmaProfileCompatibility = .none,
        recommendedProfile: String? = nil,
        profileDifferences: [String] = [],
        confidence: Double,
        profileSuggestion: String? = nil,
        kernelArguments: [String] = [],
        explanation: String? = nil,
        evidence: String? = nil,
        provenance: [String: FieldProvenance]? = nil
    ) {
        self.family = family
        self.lineage = lineage
        self.vendor = vendor
        self.edition = edition
        self.editionHints = editionHints
        self.architecture = architecture
        self.deploymentStyle = deploymentStyle
        self.bootModes = bootModes
        self.bootFramework = bootFramework
        self.kernelCandidate = kernelCandidate
        self.initrdCandidate = initrdCandidate
        self.transportPreference = transportPreference
        self.iconSuggestion = iconSuggestion
        self.subtitle = subtitle
        self.profileCompatibility = profileCompatibility
        self.recommendedProfile = recommendedProfile
        self.profileDifferences = profileDifferences
        self.confidence = confidence
        self.profileSuggestion = profileSuggestion
        self.kernelArguments = kernelArguments
        self.explanation = explanation
        self.evidence = evidence
        self.provenance = provenance
    }

    private enum CodingKeys: String, CodingKey {
        case family, lineage, vendor, edition, editionHints, architecture
        case deploymentStyle, bootModes, bootFramework, kernelCandidate
        case initrdCandidate, transportPreference, iconSuggestion, subtitle
        case profileCompatibility, recommendedProfile, profileDifferences
        case confidence, profileSuggestion, kernelArguments, explanation, evidence, provenance
    }

    /// Tolerant decode: family, architecture, bootModes, and confidence are
    /// strict; every enrichment field defaults when the model omits it.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        family = try values.decode(OperatingSystemFamily.self, forKey: .family)
        architecture = try values.decode(MachineArchitecture.self, forKey: .architecture)
        bootModes = try values.decode(Set<FirmwareMode>.self, forKey: .bootModes)
        confidence = try values.decode(Double.self, forKey: .confidence)
        lineage = try values.decodeIfPresent(String.self, forKey: .lineage)
        vendor = try values.decodeIfPresent(String.self, forKey: .vendor)
        edition = try values.decodeIfPresent(String.self, forKey: .edition)
        editionHints = try values.decodeIfPresent([String].self, forKey: .editionHints) ?? []
        deploymentStyle = try values.decodeIfPresent(GemmaDeploymentStyle.self, forKey: .deploymentStyle) ?? .unknown
        bootFramework = try values.decodeIfPresent(GemmaBootFramework.self, forKey: .bootFramework) ?? .unknown
        kernelCandidate = try values.decodeIfPresent(String.self, forKey: .kernelCandidate)
        initrdCandidate = try values.decodeIfPresent(String.self, forKey: .initrdCandidate)
        transportPreference = try values.decodeIfPresent(GemmaTransportPreference.self, forKey: .transportPreference) ?? .unknown
        iconSuggestion = try values.decodeIfPresent(GemmaIconSuggestion.self, forKey: .iconSuggestion) ?? .unknown
        subtitle = try values.decodeIfPresent(String.self, forKey: .subtitle)
        profileCompatibility = try values.decodeIfPresent(GemmaProfileCompatibility.self, forKey: .profileCompatibility) ?? .none
        recommendedProfile = try values.decodeIfPresent(String.self, forKey: .recommendedProfile)
        profileDifferences = try values.decodeIfPresent([String].self, forKey: .profileDifferences) ?? []
        profileSuggestion = try values.decodeIfPresent(String.self, forKey: .profileSuggestion)
        kernelArguments = try values.decodeIfPresent([String].self, forKey: .kernelArguments) ?? []
        explanation = try values.decodeIfPresent(String.self, forKey: .explanation)
        evidence = try values.decodeIfPresent(String.self, forKey: .evidence)
        provenance = try values.decodeIfPresent([String: FieldProvenance].self, forKey: .provenance)
    }
}

/// Boot-failure interpretation (design 13c, troubleshooting tier). The input
/// is bounded client-session failure evidence (stage reached, kernel/initrd
/// output excerpts); the output is a structured, plain-language diagnosis.
public struct GemmaFailureVerdict: Codable, Hashable, Sendable, Equatable {
    public var stage: GemmaBootStage
    public var failureClass: String?
    public var probableCause: String?
    public var suggestion: String?
    public var confidence: Double
    public var explanation: String?

    public init(
        stage: GemmaBootStage = .unknown,
        failureClass: String? = nil,
        probableCause: String? = nil,
        suggestion: String? = nil,
        confidence: Double,
        explanation: String? = nil
    ) {
        self.stage = stage
        self.failureClass = failureClass
        self.probableCause = probableCause
        self.suggestion = suggestion
        self.confidence = confidence
        self.explanation = explanation
    }

    private enum CodingKeys: String, CodingKey {
        case stage, failureClass, probableCause, suggestion, confidence, explanation
    }

    private enum FallbackKeys: String, CodingKey {
        case likelyCause
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        stage = try values.decodeIfPresent(GemmaBootStage.self, forKey: .stage) ?? .unknown
        failureClass = try values.decodeIfPresent(String.self, forKey: .failureClass)
        let fallback = try? decoder.container(keyedBy: FallbackKeys.self)
        probableCause = try values.decodeIfPresent(String.self, forKey: .probableCause) ?? fallback?.decodeIfPresent(String.self, forKey: .likelyCause)
        suggestion = try values.decodeIfPresent(String.self, forKey: .suggestion)
        confidence = try values.decode(Double.self, forKey: .confidence)
        explanation = try values.decodeIfPresent(String.self, forKey: .explanation)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(stage, forKey: .stage)
        try container.encodeIfPresent(failureClass, forKey: .failureClass)
        try container.encodeIfPresent(probableCause, forKey: .probableCause)
        try container.encodeIfPresent(suggestion, forKey: .suggestion)
        try container.encode(confidence, forKey: .confidence)
        try container.encodeIfPresent(explanation, forKey: .explanation)
    }
}
