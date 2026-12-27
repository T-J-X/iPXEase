import Foundation
import PXECore

/// Host-side projection of a Gemma verdict into an `ISOClassification` (design
/// 13c/13d). Deterministic classification is the sole authority. A model
/// verdict may add only a bounded, review-required advisory assessment; it
/// never fills canonical classification, recipe, readiness, or publication
/// fields.
public enum GemmaVerdictEnrichment {
    /// Verdicts below this confidence contribute no advisory assessment.
    public static let minimumUsefulConfidence = 0.45

    static let maximumPersistedAssessmentBytes = 16 * 1_024

    private static let persistedAssessmentSchemaVersion = 1
    private static let maximumSuggestedKernelArgumentCount = 32
    private static let maximumSuggestedKernelArgumentBytes = 1_024
    private static let knownAdvisoryRecipeIDs: Set<String> = ["org.pxestudio.ubuntu.lts"]
    private static let persistedAssessmentKeys: Set<String> = [
        "suggestedFamily",
        "suggestedArchitecture",
        "suggestedFirmwareModes",
        "suggestedKernelArguments",
        "suggestedEdition",
        "explanation",
        "evidence",
        "suggestedProfile",
        "suggestedRecipeID",
        "bootFramework",
        "deploymentStyle",
        "confidence",
        "requiresUserReview",
        "filledFields",
        "modelIdentity",
    ]
    private static let requiredPersistedAssessmentKeys: Set<String> = [
        "bootFramework",
        "deploymentStyle",
        "confidence",
        "requiresUserReview",
        "filledFields",
        "modelIdentity",
    ]

    public static func apply(
        verdict: GemmaEvidenceVerdict,
        to classification: ISOClassification,
        bundle: ISOEvidenceBundle,
        modelIdentity: String? = nil
    ) -> ISOClassification {
        var result = classification
        // Re-evaluation never preserves an assessment whose producing model
        // cannot be identified exactly.
        result.gemmaAssessment = nil

        guard let modelIdentity,
              isExactCompositeModelIdentity(modelIdentity) else {
            return result
        }

        // The classifier pipeline validates, but the seam accepts any
        // GemmaEvidenceClassifying; re-validate so the projection never
        // consumes an unclamped or parser-contradicted verdict.
        let validated = GemmaEvidenceVerdictValidator.validate(verdict, against: bundle)
        guard validated.confidence.isFinite,
              validated.confidence >= minimumUsefulConfidence else {
            return result
        }

        let suggestedProfile = validated.profileSuggestion ?? validated.recommendedProfile
        let assessment = GemmaAssessmentSummary(
            suggestedFamily: classification.family == .unknown && validated.family != .unknown
                ? validated.family
                : nil,
            suggestedArchitecture: classification.architecture == .unknown
                ? suggestedArchitecture(validated.architecture)
                : nil,
            suggestedFirmwareModes: classification.observedFirmware == nil
                && !validated.bootModes.isEmpty
                ? validated.bootModes.sorted { $0.rawValue < $1.rawValue }
                : nil,
            suggestedKernelArguments: classification.kernelArguments == nil
                && !validated.kernelArguments.isEmpty
                ? Array(validated.kernelArguments.prefix(maximumSuggestedKernelArgumentCount))
                : nil,
            suggestedEdition: classification.version == nil
                ? nonempty(validated.edition)
                : nil,
            explanation: nonempty(validated.explanation),
            evidence: nonempty(validated.evidence),
            suggestedProfile: nonempty(suggestedProfile),
            suggestedRecipeID: suggestedRecipeID(
                from: validated,
                authoritativeFamily: classification.family.coreFamily
            ),
            bootFramework: validated.bootFramework,
            deploymentStyle: validated.deploymentStyle,
            confidence: validated.confidence,
            requiresUserReview: true,
            filledFields: [],
            modelIdentity: modelIdentity
        )
        guard isPersistableAssessment(assessment) else { return result }
        result.gemmaAssessment = assessment
        return result
    }

    /// Encodes only the bounded, review-required advisory partition used by
    /// normalized catalog persistence. Invalid or legacy authority-bearing
    /// summaries fail closed to nil.
    static func persistedAssessmentData(
        for assessment: GemmaAssessmentSummary?
    ) -> Data? {
        guard let assessment, isPersistableAssessment(assessment) else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(PersistedAssessmentEnvelope(
            schemaVersion: persistedAssessmentSchemaVersion,
            assessment: assessment
        )), data.count <= maximumPersistedAssessmentBytes,
              persistedAssessmentUsesKnownSchema(data) else {
            return nil
        }
        return data
    }

    /// Decodes advisory catalog data independently from canonical image
    /// fields. Corrupt, oversized, unversioned, unprovenanced, or non-review
    /// data is discarded rather than promoted or allowed to fail the catalog.
    static func assessment(
        fromPersistedData data: Data?
    ) -> GemmaAssessmentSummary? {
        guard let data,
              data.count <= maximumPersistedAssessmentBytes,
              persistedAssessmentUsesKnownSchema(data),
              let envelope = try? JSONDecoder().decode(PersistedAssessmentEnvelope.self, from: data),
              envelope.schemaVersion == persistedAssessmentSchemaVersion,
              isPersistableAssessment(envelope.assessment) else {
            return nil
        }
        return envelope.assessment
    }

    private struct PersistedAssessmentEnvelope: Codable {
        var schemaVersion: Int
        var assessment: GemmaAssessmentSummary
    }

    private static func isPersistableAssessment(
        _ assessment: GemmaAssessmentSummary
    ) -> Bool {
        guard let modelIdentity = assessment.modelIdentity,
              assessment.requiresUserReview,
              assessment.filledFields.isEmpty,
              assessment.confidence.isFinite,
              (minimumUsefulConfidence...1.0).contains(assessment.confidence),
              isExactCompositeModelIdentity(modelIdentity),
              assessment.suggestedFamily.map({ $0 != .unknown }) ?? true,
              suggestedArchitectureIsBounded(assessment.suggestedArchitecture),
              suggestedFirmwareModesAreBounded(assessment.suggestedFirmwareModes),
              suggestedKernelArgumentsAreBounded(assessment.suggestedKernelArguments),
              boundedText(assessment.suggestedEdition, maximumCharacters: 256),
              boundedText(assessment.explanation, maximumCharacters: 1_024),
              boundedText(assessment.evidence, maximumCharacters: 256),
              boundedText(
                  assessment.suggestedProfile,
                  maximumCharacters: 256,
                  allowsNewlines: false
              ),
              assessment.suggestedRecipeID.map({
                  knownAdvisoryRecipeIDs.contains($0)
              }) ?? true else {
            return false
        }
        return true
    }

    private static func persistedAssessmentUsesKnownSchema(_ data: Data) -> Bool {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let envelope = object as? [String: Any],
              Set(envelope.keys) == Set(["schemaVersion", "assessment"]),
              let assessment = envelope["assessment"] as? [String: Any] else {
            return false
        }
        let keys = Set(assessment.keys)
        return keys.isSubset(of: persistedAssessmentKeys)
            && requiredPersistedAssessmentKeys.isSubset(of: keys)
    }

    private static func isExactCompositeModelIdentity(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { byte in
            (48...57).contains(byte) || (97...102).contains(byte)
        }
    }

    private static func suggestedArchitecture(
        _ architecture: MachineArchitecture
    ) -> MachineArchitecture? {
        switch architecture {
        case .x86_64, .arm64: architecture
        case .i386, .unknown: nil
        }
    }

    private static func suggestedArchitectureIsBounded(
        _ architecture: MachineArchitecture?
    ) -> Bool {
        architecture == nil || architecture == .x86_64 || architecture == .arm64
    }

    private static func suggestedFirmwareModesAreBounded(
        _ modes: [FirmwareMode]?
    ) -> Bool {
        guard let modes else { return true }
        guard !modes.isEmpty, modes.count <= FirmwareMode.allCases.count else { return false }
        return modes == Array(Set(modes)).sorted { $0.rawValue < $1.rawValue }
    }

    private static func suggestedKernelArgumentsAreBounded(
        _ arguments: [String]?
    ) -> Bool {
        guard let arguments else { return true }
        return !arguments.isEmpty
            && arguments.count <= maximumSuggestedKernelArgumentCount
            && arguments.allSatisfy {
                !$0.isEmpty
                    && $0.utf8.count <= maximumSuggestedKernelArgumentBytes
                    && IPXEScriptRenderer.isSafeKernelArgument($0)
            }
    }

    private static func boundedText(
        _ text: String?,
        maximumCharacters: Int,
        allowsNewlines: Bool = true
    ) -> Bool {
        guard let text else { return true }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              text.count <= maximumCharacters else {
            return false
        }
        return allowsNewlines || (!text.contains("\n") && !text.contains("\r"))
    }

    private static func nonempty(_ text: String?) -> String? {
        text.flatMap {
            let trimmed = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
    }

    /// Maps only a host-validated, high-confidence structured verdict to a
    /// known recipe identity. The result remains inside the review-required
    /// advisory assessment and never binds the recipe to the image.
    private static func suggestedRecipeID(
        from verdict: GemmaEvidenceVerdict,
        authoritativeFamily: PXECore.OperatingSystemFamily
    ) -> String? {
        guard !verdict.requiresUserReview,
              verdict.profileCompatibility == .high,
              verdict.family == authoritativeFamily else {
            return nil
        }
        switch (verdict.family, verdict.bootFramework, verdict.deploymentStyle) {
        case (.ubuntu, .casper, .installer),
             (.ubuntu, .casper, .serverInstaller),
             (.ubuntu, .casper, .live):
            return "org.pxestudio.ubuntu.lts"
        default:
            return nil
        }
    }
}

// MARK: - Validation

/// The deterministic rules the model can never bypass (design 13c): kernel
/// arguments must be safe renderable tokens, and boot modes must be supported
/// by the parser's observed firmware facts (El Torito / EFI files). Invalid
/// suggestions are dropped or clamped, never upgraded.
public enum GemmaEvidenceVerdictValidator {
    public static let maximumTextLength = 256

    public static func validate(
        _ verdict: GemmaEvidenceVerdict,
        against bundle: ISOEvidenceBundle
    ) -> GemmaEvidenceVerdict {
        var result = verdict
        let rawConfidence = result.confidence.isFinite ? result.confidence : 0.0
        result.confidence = min(max(rawConfidence, 0.0), 1.0)
        result.kernelArguments = verdict.kernelArguments.filter {
            IPXEScriptRenderer.isSafeKernelArgument($0)
        }
        var bootModes = result.bootModes
        if bootModes.contains(.legacyBIOS), !bundle.elTorito.bios {
            bootModes.remove(.legacyBIOS)
        }
        if bootModes.contains(.uefiX64), !(bundle.elTorito.uefi || !bundle.efiFiles.isEmpty) {
            bootModes.remove(.uefiX64)
        }
        result.bootModes = bootModes

        // Candidate indices must be strictly within bounds of deterministic candidate lists
        if var artifacts = result.bootArtifacts {
            if let kIndex = artifacts.kernelCandidateIndex, !bundle.kernelCandidates.indices.contains(kIndex) {
                artifacts.kernelCandidateIndex = nil
            }
            artifacts.initrdCandidateIndices = Array(Set(artifacts.initrdCandidateIndices)).filter {
                bundle.initrdCandidates.indices.contains($0)
            }.sorted()
            artifacts.evidenceIDs = artifacts.evidenceIDs.filter {
                bundle.validEvidenceIDs.contains($0)
            }
            let rawArtifactConf = artifacts.confidence.isFinite ? artifacts.confidence : 0.0
            artifacts.confidence = min(max(rawArtifactConf, 0.0), 1.0)
            result.bootArtifacts = artifacts
        }

        result.evidenceIDs = result.evidenceIDs.filter { bundle.validEvidenceIDs.contains($0) }
        result.edition = capped(verdict.edition)
        result.evidence = capped(verdict.evidence)
        result.lineage = capped(verdict.lineage)
        result.vendor = capped(verdict.vendor)
        result.subtitle = capped(verdict.subtitle)
        result.recommendedProfile = capped(verdict.recommendedProfile)
        result.explanation = capped(verdict.explanation, limit: 1_024)
        result.secureBootExplanation = capped(verdict.secureBootExplanation, limit: 512)
        result.clientCompatibilityExplanation = capped(verdict.clientCompatibilityExplanation, limit: 512)
        result.wimMetadataSummary = capped(verdict.wimMetadataSummary, limit: 256)
        result.relatedImageGroupID = capped(verdict.relatedImageGroupID, limit: 64)
        result.editionHints = Array(verdict.editionHints.prefix(8)).map {
            String($0.prefix(maximumTextLength))
        }
        result.profileDifferences = Array(verdict.profileDifferences.prefix(16)).map {
            String($0.prefix(maximumTextLength))
        }
        result.profileSuggestion = capped(verdict.profileSuggestion)?
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
        return result
    }

    private static func capped(_ text: String?, limit: Int = maximumTextLength) -> String? {
        guard let text else { return nil }
        return String(text.prefix(limit))
    }
}
