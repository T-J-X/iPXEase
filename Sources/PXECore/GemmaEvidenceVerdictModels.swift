import Foundation

/// Authority tier for classification metadata fields.
public enum FieldAuthority: String, Codable, CaseIterable, Hashable, Sendable {
    case deterministic
    case advisory
}

/// Provenance and authority tracking for an individual evidence or classification field.
/// Strictly populated by the PXEase host merge engine; never decodable from model output.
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

/// Specific capability target for confidence policy evaluation.
public enum GemmaCapabilityTarget: String, Codable, CaseIterable, Sendable {
    case subtitleAndIcon
    case distroAndLineage
    case recommendedProfile
    case bootArtifactPair
}

/// Central capability-differentiated confidence gating policy.
public enum GemmaConfidenceTier: String, Codable, CaseIterable, Hashable, Sendable {
    case highConfidence     // Show normally as AI-enriched metadata
    case probable           // Show as "Suggested"
    case ambiguous          // Surface alternatives / require user review
    case belowThreshold     // Do not auto-apply; display "Possible match" or "Unknown"

    public static func threshold(for target: GemmaCapabilityTarget) -> Double {
        switch target {
        case .subtitleAndIcon: return 0.75
        case .distroAndLineage: return 0.85
        case .recommendedProfile: return 0.90
        case .bootArtifactPair: return 0.95
        }
    }

    public static func tier(for confidence: Double, target: GemmaCapabilityTarget = .recommendedProfile) -> GemmaConfidenceTier {
        guard confidence.isFinite, confidence >= 0.0, confidence <= 1.0 else {
            return .belowThreshold
        }
        let required = threshold(for: target)
        if confidence >= required { return .highConfidence }
        if confidence >= required - 0.15 { return .probable }
        if confidence >= required - 0.35 { return .ambiguous }
        return .belowThreshold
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

/// Candidate pair selection referencing scanner candidate indices only.
/// Gemma cannot return arbitrary file paths.
public struct GemmaBootArtifacts: Codable, Hashable, Sendable, Equatable {
    public var kernelCandidateIndex: Int?
    public var initrdCandidateIndices: [Int]
    public var confidence: Double
    public var evidenceIDs: [String]

    public init(
        kernelCandidateIndex: Int? = nil,
        initrdCandidateIndices: [Int] = [],
        confidence: Double = 0.0,
        evidenceIDs: [String] = []
    ) {
        self.kernelCandidateIndex = kernelCandidateIndex
        self.initrdCandidateIndices = initrdCandidateIndices
        self.confidence = confidence
        self.evidenceIDs = evidenceIDs
    }
}

/// Bounded remediation actions understood by the PXEase engine.
public enum GemmaRemediationAction: String, Codable, CaseIterable, Hashable, Sendable {
    case verifyHTTPRootfsURL
    case compareFedoraAtomicProfile
    case increaseInitrdTimeout
    case reviewSecureBootCompatibility
    case forceTextInstallerMode
    case switchTransportToHTTP
    case switchTransportToTFTP
    case selectAlternativeKernelPair
    case addNomodesetKernelArg
    case verifyClientArchitectureMatch
    case customUserReviewRequired

    public var userFacingDescription: String {
        switch self {
        case .verifyHTTPRootfsURL:
            return "Verify that the HTTP root filesystem URL is reachable by the client."
        case .compareFedoraAtomicProfile:
            return "Compare boot arguments with the validated Fedora Atomic profile template."
        case .increaseInitrdTimeout:
            return "Increase the initramfs / dracut queue settlement timeout."
        case .reviewSecureBootCompatibility:
            return "Review client Secure Boot enrollment and Microsoft UEFI CA validation."
        case .forceTextInstallerMode:
            return "Append text-mode installer parameters to bypass GPU framebuffer issues."
        case .switchTransportToHTTP:
            return "Switch network transport from TFTP to high-throughput HTTP."
        case .switchTransportToTFTP:
            return "Fallback transport to TFTP for legacy network interfaces."
        case .selectAlternativeKernelPair:
            return "Select alternative kernel/initrd candidate pair from scanned media."
        case .addNomodesetKernelArg:
            return "Add 'nomodeset' kernel argument to prevent early DRM display lockups."
        case .verifyClientArchitectureMatch:
            return "Verify that client machine CPU architecture matches image architecture."
        case .customUserReviewRequired:
            return "Inspect full boot console logs and review recipe configuration."
        }
    }
}

/// A ranked remediation proposal with confidence.
public struct GemmaRankedRemediation: Codable, Hashable, Sendable, Equatable {
    public var action: GemmaRemediationAction
    public var confidence: Double

    public var description: String {
        action.userFacingDescription
    }

    public init(action: GemmaRemediationAction, confidence: Double) {
        self.action = action
        self.confidence = confidence
    }
}

/// The on-device Gemma tier's evidence verdict (design 13c/13d output spec).
///
/// The verdict is produced from an `ISOEvidenceBundle` and is always validated
/// against deterministic rules before use. A verdict never bypasses the
/// deterministic classifier or grants publication eligibility by itself.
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
    public var evidenceIDs: [String]
    public var secureBootExplanation: String?
    public var clientCompatibilityExplanation: String?
    public var wimMetadataSummary: String?
    public var relatedImageGroupID: String?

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
        evidenceIDs: [String] = [],
        secureBootExplanation: String? = nil,
        clientCompatibilityExplanation: String? = nil,
        wimMetadataSummary: String? = nil,
        relatedImageGroupID: String? = nil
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
        self.evidenceIDs = evidenceIDs
        self.secureBootExplanation = secureBootExplanation
        self.clientCompatibilityExplanation = clientCompatibilityExplanation
        self.wimMetadataSummary = wimMetadataSummary
        self.relatedImageGroupID = relatedImageGroupID
    }

    /// Host-calculated determination of whether user review is required.
    /// Never decodable or controllable by the model.
    public var requiresUserReview: Bool {
        GemmaConfidenceTier.tier(for: confidence, target: .recommendedProfile) != .highConfidence
            || profileCompatibility != .high
            || family == .unknown
    }

    private enum CodingKeys: String, CodingKey {
        case family, lineage, vendor, edition, editionHints, architecture
        case deploymentStyle, bootModes, bootFramework, bootArtifacts
        case transportPreference, iconSuggestion, subtitle
        case profileCompatibility, recommendedProfile, profileDifferences
        case confidence, profileSuggestion, kernelArguments, explanation, evidence
        case evidenceIDs, secureBootExplanation, clientCompatibilityExplanation
        case wimMetadataSummary, relatedImageGroupID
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
        evidenceIDs = try values.decodeIfPresent([String].self, forKey: .evidenceIDs) ?? []
        secureBootExplanation = try values.decodeIfPresent(String.self, forKey: .secureBootExplanation)
        clientCompatibilityExplanation = try values.decodeIfPresent(String.self, forKey: .clientCompatibilityExplanation)
        wimMetadataSummary = try values.decodeIfPresent(String.self, forKey: .wimMetadataSummary)
        relatedImageGroupID = try values.decodeIfPresent(String.self, forKey: .relatedImageGroupID)
    }

    /// Resolves the model-selected kernel candidate path safely from the deterministic bundle.
    public func resolvedKernelCandidate(from bundle: ISOEvidenceBundle) -> String? {
        guard let index = bootArtifacts?.kernelCandidateIndex,
              bundle.kernelCandidates.indices.contains(index) else { return nil }
        return bundle.kernelCandidates[index]
    }

    /// Resolves the model-selected initrd candidate paths safely from the deterministic bundle.
    public func resolvedInitrdCandidates(from bundle: ISOEvidenceBundle) -> [String] {
        guard let indices = bootArtifacts?.initrdCandidateIndices else { return [] }
        return indices.compactMap { index in
            bundle.initrdCandidates.indices.contains(index) ? bundle.initrdCandidates[index] : nil
        }
    }
}

/// Boot-failure interpretation (design 13c, troubleshooting tier). The input
/// is bounded client-session failure evidence; the output is a structured diagnosis.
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

/// Versioned envelope for model outputs with full structural caching support.
public struct GemmaEnrichmentEnvelope: Codable, Hashable, Sendable, Equatable {
    public static let currentSchemaVersion = 2
    public static let currentScannerSchemaVersion = 1
    public static let currentPromptVersion = 2
    public static let currentPolicyVersion = 1

    public var schemaVersion: Int
    public var scannerSchemaVersion: Int
    public var promptVersion: Int
    public var policyVersion: Int
    public var modelIdentifier: String
    public var modelVersion: String
    public var modelSHA256: String
    public var isoFingerprint: String
    public var generatedAt: Date
    public var verdict: GemmaEvidenceVerdict

    public init(
        schemaVersion: Int = currentSchemaVersion,
        scannerSchemaVersion: Int = currentScannerSchemaVersion,
        promptVersion: Int = currentPromptVersion,
        policyVersion: Int = currentPolicyVersion,
        modelIdentifier: String = "google/gemma-3-270m-it",
        modelVersion: String = "1.0",
        modelSHA256: String = "",
        isoFingerprint: String,
        generatedAt: Date = Date(),
        verdict: GemmaEvidenceVerdict
    ) {
        self.schemaVersion = schemaVersion
        self.scannerSchemaVersion = scannerSchemaVersion
        self.promptVersion = promptVersion
        self.policyVersion = policyVersion
        self.modelIdentifier = modelIdentifier
        self.modelVersion = modelVersion
        self.modelSHA256 = modelSHA256
        self.isoFingerprint = isoFingerprint
        self.generatedAt = generatedAt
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

/// Bounded, presentation-only projection of the on-device assessment,
/// stored with the image record so the app can surface where the
/// deterministic tier abstained. Built exclusively by the host merge engine
/// (`GemmaVerdictEnrichment`) — never decoded from model output — and never
/// affecting readiness, recipe binding, or client-publication policy.
public struct GemmaAssessmentSummary: Codable, Hashable, Sendable, Equatable {
    /// The verdict's family when the deterministic tier left it unresolved.
    public var suggestedFamily: OperatingSystemFamily?
    /// The verdict's architecture when the deterministic tier left it unresolved.
    public var suggestedArchitecture: MachineArchitecture?
    /// The verdict's firmware modes when the deterministic tier left the
    /// observed set unresolved. Presentation-only prefill for a boot-profile
    /// draft; never a validated publication claim.
    public var suggestedFirmwareModes: [FirmwareMode]?
    /// The verdict's kernel arguments when the deterministic tier left the
    /// argument list unresolved. Presentation-only prefill; every argument is
    /// re-validated as an iPXE token before it can persist.
    public var suggestedKernelArguments: [String]?
    /// The verdict's edition when the deterministic tier had none.
    public var suggestedEdition: String?
    /// Plain-English explanation of the classification, carried from the
    /// validated verdict for the inspector. AI-suggested, never policy.
    public var explanation: String?
    /// Supporting evidence summary carried from the validated verdict.
    public var evidence: String?
    /// The model's bounded profile text after host validation. Presentation
    /// only; it is never interpreted as a recipe identity by itself.
    public var suggestedProfile: String?
    /// A known recipe identity mapped by host policy from a high-confidence,
    /// compatible structured verdict. This remains advisory and never writes
    /// `ISOClassification.recipeID` or grants publication eligibility.
    public var suggestedRecipeID: String?
    public var bootFramework: GemmaBootFramework
    public var deploymentStyle: GemmaDeploymentStyle
    /// Post-validation confidence of the applied verdict.
    public var confidence: Double
    /// Host-computed flag (capability threshold + compatibility + family
    /// coverage) surfaced for operator awareness, never auto-actioned.
    public var requiresUserReview: Bool
    /// Which classification fields the merge actually filled, for honest
    /// "AI-suggested" labelling in the UI.
    public var filledFields: [String]
    /// Short payload identity (tree-manifest prefix) for traceability when
    /// the model is swapped. Nil on legacy or non-Gemma records.
    public var modelIdentity: String?

    public init(
        suggestedFamily: OperatingSystemFamily? = nil,
        suggestedArchitecture: MachineArchitecture? = nil,
        suggestedFirmwareModes: [FirmwareMode]? = nil,
        suggestedKernelArguments: [String]? = nil,
        suggestedEdition: String? = nil,
        explanation: String? = nil,
        evidence: String? = nil,
        suggestedProfile: String? = nil,
        suggestedRecipeID: String? = nil,
        bootFramework: GemmaBootFramework = .unknown,
        deploymentStyle: GemmaDeploymentStyle = .unknown,
        confidence: Double = 0,
        requiresUserReview: Bool = true,
        filledFields: [String] = [],
        modelIdentity: String? = nil
    ) {
        self.suggestedFamily = suggestedFamily
        self.suggestedArchitecture = suggestedArchitecture
        self.suggestedFirmwareModes = suggestedFirmwareModes
        self.suggestedKernelArguments = suggestedKernelArguments
        self.suggestedEdition = suggestedEdition
        self.explanation = explanation
        self.evidence = evidence
        self.suggestedProfile = suggestedProfile
        self.suggestedRecipeID = suggestedRecipeID
        self.bootFramework = bootFramework
        self.deploymentStyle = deploymentStyle
        self.confidence = confidence
        self.requiresUserReview = requiresUserReview
        self.filledFields = filledFields
        self.modelIdentity = modelIdentity
    }
}
