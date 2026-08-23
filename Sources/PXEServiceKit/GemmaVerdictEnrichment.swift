import Foundation
import PXECore

/// Host-side merge of a Gemma verdict into an `ISOClassification` (design
/// 13c/13d). The deterministic classifier stays the authority: the model can
/// only fill fields the deterministic tier left unresolved, and only above a
/// confidence floor. Firmware support, recipe, qualification, and layout
/// fields are never touched by the model.
public enum GemmaVerdictEnrichment {
    /// Verdicts at or below this confidence contribute nothing to the
    /// classification (the deterministic result stands as-is).
    public static let minimumUsefulConfidence = 0.45

    public static func apply(
        verdict: GemmaEvidenceVerdict,
        to classification: ISOClassification,
        bundle: ISOEvidenceBundle,
        modelIdentity: String? = nil
    ) -> ISOClassification {
        // The classifier pipeline validates, but the seam accepts any
        // GemmaEvidenceClassifying; re-validate so the merge never consumes
        // an unclamped or parser-contradicted verdict.
        let validated = GemmaEvidenceVerdictValidator.validate(verdict, against: bundle)
        guard validated.confidence.isFinite,
              validated.confidence >= minimumUsefulConfidence else {
            return classification
        }
        var result = classification
        var filled: [String] = []
        if result.family == .unknown, validated.family != .unknown,
           let family = serviceFamily(from: validated.family, edition: validated.edition) {
            result.family = family
            filled.append("family")
        }
        if result.architecture == .unknown {
            result.architecture = imageArchitecture(from: validated.architecture)
            if result.architecture != .unknown { filled.append("architecture") }
        }
        if result.kernelArguments == nil, !validated.kernelArguments.isEmpty {
            result.kernelArguments = validated.kernelArguments
            filled.append("kernelArguments")
        }
        if result.recommendation == nil {
            result.recommendation = recommendation(from: validated)
            if result.recommendation != nil { filled.append("recommendation") }
        }
        let observed = Set(validated.bootModes.compactMap(firmwareKind))
        if !observed.isEmpty {
            result.observedFirmware = (result.observedFirmware ?? []).union(observed)
            filled.append("observedFirmware")
        }
        let suggestedProfile = validated.profileSuggestion ?? validated.recommendedProfile
        let suggestedRecipeID = suggestedRecipeID(
            from: validated,
            authoritativeFamily: result.family.coreFamily
        )
        // Bounded projection so the verdict survives with the image record.
        // Presentation only: it never changes readiness or publication policy,
        // and the UI labels every field as AI-suggested.
        result.gemmaAssessment = GemmaAssessmentSummary(
            suggestedFamily: filled.contains("family") ? validated.family : nil,
            suggestedArchitecture: filled.contains("architecture") ? validated.architecture : nil,
            suggestedFirmwareModes: filled.contains("observedFirmware")
                ? validated.bootModes.sorted { $0.rawValue < $1.rawValue }
                : nil,
            suggestedKernelArguments: filled.contains("kernelArguments")
                ? validated.kernelArguments
                : nil,
            suggestedEdition: validated.edition.flatMap { $0.isEmpty ? nil : $0 },
            explanation: validated.explanation.flatMap { $0.isEmpty ? nil : $0 },
            evidence: validated.evidence.flatMap { $0.isEmpty ? nil : $0 },
            suggestedProfile: suggestedProfile.flatMap { $0.isEmpty ? nil : $0 },
            suggestedRecipeID: suggestedRecipeID,
            bootFramework: validated.bootFramework,
            deploymentStyle: validated.deploymentStyle,
            confidence: validated.confidence,
            requiresUserReview: validated.requiresUserReview,
            filledFields: filled,
            modelIdentity: modelIdentity
        )
        return result
    }

    /// Maps only a host-validated, high-confidence structured verdict to a
    /// known recipe identity. The result is stored in the advisory assessment
    /// and deliberately never copied into the authoritative classification.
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

    private static func serviceFamily(
        from core: PXECore.OperatingSystemFamily,
        edition: String?
    ) -> PXEServiceKit.OperatingSystemFamily? {
        switch core {
        case .ubuntu: return PXEServiceKit.OperatingSystemFamily.ubuntu
        case .debian: return PXEServiceKit.OperatingSystemFamily.debian
        case .fedora: return PXEServiceKit.OperatingSystemFamily.fedora
        case .archLinux: return PXEServiceKit.OperatingSystemFamily.archLinux
        case .custom: return PXEServiceKit.OperatingSystemFamily.custom
        case .unknown: return nil
        case .windows:
            // PXECore collapses Windows editions; the service model splits
            // 10/11. The edition text decides; otherwise abstain rather than
            // guess a Windows generation.
            if let edition, edition.localizedCaseInsensitiveContains("11") {
                return .windows11
            }
            if let edition, edition.localizedCaseInsensitiveContains("10") {
                return .windows10
            }
            return nil
        }
    }

    private static func imageArchitecture(from machine: MachineArchitecture) -> ImageArchitecture {
        switch machine {
        case .x86_64: .x86_64
        case .arm64: .arm64
        case .i386, .unknown: .unknown
        }
    }

    private static func firmwareKind(from mode: FirmwareMode) -> FirmwareKind {
        switch mode {
        case .legacyBIOS: .bios
        case .uefiX64: .uefiX64
        }
    }

    private static func recommendation(from verdict: GemmaEvidenceVerdict) -> String? {
        let profile = verdict.profileSuggestion ?? verdict.recommendedProfile
        var text = ""
        if let profile, !profile.isEmpty {
            text += "Suggested profile: \(profile)."
        }
        if let evidence = verdict.evidence, !evidence.isEmpty {
            if !text.isEmpty { text += " " }
            text += "Evidence: \(evidence)"
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty
            ? nil
            : String(trimmed.prefix(GemmaEvidenceVerdictValidator.maximumTextLength))
    }
}
