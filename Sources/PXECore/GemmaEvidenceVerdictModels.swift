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

/// Tri-state decision wrapper enforcing safe abstention.
public enum GemmaDecision<T: Codable & Hashable & Sendable>: Codable, Hashable, Sendable {
    case suggestion(T, confidence: Double)
    case ambiguous([T], confidence: Double)
    case unknown

    public var value: T? {
        if case .suggestion(let val, _) = self { return val }
        return nil
    }

    public var confidence: Double {
        switch self {
        case .suggestion(_, let conf): return conf
        case .ambiguous(_, let conf): return conf
        case .unknown: return 0.0
        }
    }
}

/// Central confidence gating policy defining UI behavior per threshold.
public enum GemmaConfidenceTier: String, Codable, CaseIterable, Hashable, Sendable {
    case highConfidence     // 0.90 - 1.00: Show normally as AI-enriched metadata
    case probable           // 0.75 - 0.89: Show as "Suggested"
    case ambiguous          // 0.50 - 0.74: Surface alternatives / require review
    case belowThreshold     // < 0.50: Do not auto-apply; display "Possible match" or "Unknown"

    public static func tier(for confidence: Double) -> GemmaConfidenceTier {
        if confidence >= 0.90 { return .highConfidence }
        if confidence >= 0.75 { return .probable }
        if confidence >= 0.50 { return .ambiguous }
        return .belowThreshold
    }
}

/// Specific piece of evidence supporting an inference.
public struct GemmaInferenceEvidence: Codable, Hashable, Sendable, Equatable {
    public var source: String     // e.g. "treeinfo", "volumeLabel", "grub.cfg", "filesystemMarker", "wimMetadata"
    public var value: String      // e.g. "Fedora", "Bazzite", "ostree", "IoTEnterpriseS"
    public var detail: String?

    public init(source: String, value: String, detail: String? = nil) {
        self.source = source
        self.value = value
        self.detail = detail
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

/// Candidate pair selection referencing scanner candidate indices.
public struct GemmaBootArtifacts: Codable, Hashable, Sendable, Equatable {
    public var kernelCandidateIndex: Int?
    public var initrdCandidateIndices: [Int]
    public var confidence: Double
    public var reasoningEvidence: [GemmaInferenceEvidence]

    public init(
        kernelCandidateIndex: Int? = nil,
        initrdCandidateIndices: [Int] = [],
        confidence: Double = 0.0,
        reasoningEvidence: [GemmaInferenceEvidence] = []
    ) {
        self.kernelCandidateIndex = kernelCandidateIndex
        self.initrdCandidateIndices = initrdCandidateIndices
        self.confidence = confidence
        self.reasoningEvidence = reasoningEvidence
    }
}

/// Bounded remediation actions understood by the PXEase engine.
public enum GemmaRemediationAction: String, Codable, CaseIterable, Hashable, Sendable {
    case verifyHTTPRootfsURL
    case compareFedoraAtomicProfile
    case increaseInitrdTimeout
    case disableSecureBootShim
    case forceTextInstallerMode
    case switchTransportToHTTP
    case switchTransportToTFTP
    case selectAlternativeKernelPair
    case addNomodesetKernelArg
    case verifyClientArchitectureMatch
    case customUserReviewRequired
}

/// A ranked remediation proposal with confidence.
public struct GemmaRankedRemediation: Codable, Hashable, Sendable, Equatable {
    public var action: GemmaRemediationAction
    public var description: String
    public var confidence: Double

    public init(action: GemmaRemediationAction, description: String, confidence: Double) {
        self.action = action
        self.description = description
        self.confidence = confidence
    }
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
    public var bootArtifacts: GemmaBootArtifacts?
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
    public var inferenceEvidence: [GemmaInferenceEvidence]
    public var secureBootExplanation: String?
    public var clientCompatibilityExplanation: String?
    public var wimMetadataSummary: String?
    public var relatedImageGroupID: String?
    public var requiresUserReview: Bool
    public var provenance: [String: FieldProvenance]?

    public init(
        family: OperatingSystemFamily = .unknown,
        lineage: String? = nil,
        vendor: String? = nil,
        edition: String? = nil,
        editionHints: [String] = [],
        architecture: MachineArchitecture = .unknown,
        deploymentStyle: GemmaDeploymentStyle = .unknown,
        bootModes: Set<FirmwareMode> = [],
        bootFramework: GemmaBootFramework = .unknown,
        kernelCandidate: String? = nil,
        initrdCandidate: String? = nil,
        bootArtifacts: GemmaBootArtifacts? = nil,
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
        inferenceEvidence: [GemmaInferenceEvidence] = [],
        secureBootExplanation: String? = nil,
        clientCompatibilityExplanation: String? = nil,
        wimMetadataSummary: String? = nil,
        relatedImageGroupID: String? = nil,
        requiresUserReview: Bool = false,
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
        self.bootArtifacts = bootArtifacts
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
        self.inferenceEvidence = inferenceEvidence
        self.secureBootExplanation = secureBootExplanation
        self.clientCompatibilityExplanation = clientCompatibilityExplanation
        self.wimMetadataSummary = wimMetadataSummary
        self.relatedImageGroupID = relatedImageGroupID
        self.requiresUserReview = requiresUserReview
        self.provenance = provenance
    }

    private enum CodingKeys: String, CodingKey {
        case family, lineage, vendor, edition, editionHints, architecture
        case deploymentStyle, bootModes, bootFramework, kernelCandidate
        case initrdCandidate, bootArtifacts, transportPreference, iconSuggestion, subtitle
        case profileCompatibility, recommendedProfile, profileDifferences
        case confidence, profileSuggestion, kernelArguments, explanation, evidence
        case inferenceEvidence, secureBootExplanation, clientCompatibilityExplanation
        case wimMetadataSummary, relatedImageGroupID, requiresUserReview, provenance
    }

    /// Tolerant decode: family, architecture, bootModes, and confidence are
    /// strict; every enrichment field defaults when the model omits or abstains.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        family = try values.decode(OperatingSystemFamily.self, forKey: .family)
        architecture = try values.decode(MachineArchitecture.self, forKey: .architecture)
        bootModes = try values.decodeIfPresent(Set<FirmwareMode>.self, forKey: .bootModes) ?? []
        confidence = try values.decode(Double.self, forKey: .confidence)
        lineage = try values.decodeIfPresent(String.self, forKey: .lineage)
        vendor = try values.decodeIfPresent(String.self, forKey: .vendor)
        edition = try values.decodeIfPresent(String.self, forKey: .edition)
        editionHints = try values.decodeIfPresent([String].self, forKey: .editionHints) ?? []
        deploymentStyle = try values.decodeIfPresent(GemmaDeploymentStyle.self, forKey: .deploymentStyle) ?? .unknown
        bootFramework = try values.decodeIfPresent(GemmaBootFramework.self, forKey: .bootFramework) ?? .unknown
        kernelCandidate = try values.decodeIfPresent(String.self, forKey: .kernelCandidate)
        initrdCandidate = try values.decodeIfPresent(String.self, forKey: .initrdCandidate)
        bootArtifacts = try values.decodeIfPresent(GemmaBootArtifacts.self, forKey: .bootArtifacts)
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
        inferenceEvidence = try values.decodeIfPresent([GemmaInferenceEvidence].self, forKey: .inferenceEvidence) ?? []
        secureBootExplanation = try values.decodeIfPresent(String.self, forKey: .secureBootExplanation)
        clientCompatibilityExplanation = try values.decodeIfPresent(String.self, forKey: .clientCompatibilityExplanation)
        wimMetadataSummary = try values.decodeIfPresent(String.self, forKey: .wimMetadataSummary)
        relatedImageGroupID = try values.decodeIfPresent(String.self, forKey: .relatedImageGroupID)
        requiresUserReview = try values.decodeIfPresent(Bool.self, forKey: .requiresUserReview) ?? (confidence < 0.75)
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
    public var remediations: [GemmaRankedRemediation]
    public var confidence: Double
    public var explanation: String?

    public init(
        stage: GemmaBootStage = .unknown,
        failureClass: String? = nil,
        probableCause: String? = nil,
        suggestion: String? = nil,
        remediations: [GemmaRankedRemediation] = [],
        confidence: Double,
        explanation: String? = nil
    ) {
        self.stage = stage
        self.failureClass = failureClass
        self.probableCause = probableCause
        self.suggestion = suggestion
        self.remediations = remediations
        self.confidence = confidence
        self.explanation = explanation
    }

    private enum CodingKeys: String, CodingKey {
        case stage, failureClass, probableCause, suggestion, remediations, confidence, explanation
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
        remediations = try values.decodeIfPresent([GemmaRankedRemediation].self, forKey: .remediations) ?? []
        confidence = try values.decode(Double.self, forKey: .confidence)
        explanation = try values.decodeIfPresent(String.self, forKey: .explanation)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(stage, forKey: .stage)
        try container.encodeIfPresent(failureClass, forKey: .failureClass)
        try container.encodeIfPresent(probableCause, forKey: .probableCause)
        try container.encodeIfPresent(suggestion, forKey: .suggestion)
        try container.encode(remediations, forKey: .remediations)
        try container.encode(confidence, forKey: .confidence)
        try container.encodeIfPresent(explanation, forKey: .explanation)
    }
}

/// Versioned envelope for model outputs with structural caching support.
public struct GemmaEnrichmentEnvelope: Codable, Hashable, Sendable, Equatable {
    public static let currentSchemaVersion = 2

    public var schemaVersion: Int
    public var modelIdentifier: String
    public var modelVersion: String
    public var generatedAt: Date
    public var isoFingerprint: String
    public var verdict: GemmaEvidenceVerdict

    public init(
        schemaVersion: Int = currentSchemaVersion,
        modelIdentifier: String = "google/gemma-3-270m-it",
        modelVersion: String = "1.0",
        generatedAt: Date = Date(),
        isoFingerprint: String,
        verdict: GemmaEvidenceVerdict
    ) {
        self.schemaVersion = schemaVersion
        self.modelIdentifier = modelIdentifier
        self.modelVersion = modelVersion
        self.generatedAt = generatedAt
        self.isoFingerprint = isoFingerprint
        self.verdict = verdict
    }
}

/// Record of a boot session for offline model tuning and evaluation dataset.
public struct GemmaBootFeedbackRecord: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var isoFingerprint: String
    public var timestamp: Date
    public var scannerEvidenceSummary: String
    public var gemmaVerdict: GemmaEvidenceVerdict?
    public var recommendedProfile: String?
    public var userSelectedProfile: String?
    public var bootStageReached: GemmaBootStage
    public var outcomeSuccess: Bool
    public var failureVerdict: GemmaFailureVerdict?
    public var userFeedbackNotes: String?

    public init(
        id: UUID = UUID(),
        isoFingerprint: String,
        timestamp: Date = Date(),
        scannerEvidenceSummary: String,
        gemmaVerdict: GemmaEvidenceVerdict? = nil,
        recommendedProfile: String? = nil,
        userSelectedProfile: String? = nil,
        bootStageReached: GemmaBootStage,
        outcomeSuccess: Bool,
        failureVerdict: GemmaFailureVerdict? = nil,
        userFeedbackNotes: String? = nil
    ) {
        self.id = id
        self.isoFingerprint = isoFingerprint
        self.timestamp = timestamp
        self.scannerEvidenceSummary = scannerEvidenceSummary
        self.gemmaVerdict = gemmaVerdict
        self.recommendedProfile = recommendedProfile
        self.userSelectedProfile = userSelectedProfile
        self.bootStageReached = bootStageReached
        self.outcomeSuccess = outcomeSuccess
        self.failureVerdict = failureVerdict
        self.userFeedbackNotes = userFeedbackNotes
    }
}
