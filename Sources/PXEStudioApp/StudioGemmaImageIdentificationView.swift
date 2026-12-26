import PXECore
import SwiftUI

struct StudioGemmaImageIdentificationPresentation: Equatable, Sendable {
    let title: String
    let detail: String
    let symbol: String
    let offersSettings: Bool

    static func resolve(
        result: GemmaImageIdentificationResult?,
        failure: String?,
        isRunning: Bool,
        wasCancelled: Bool,
        requestedPolicy: GemmaAssistancePolicy,
        isCancelling: Bool = false
    ) -> Self {
        if isRunning {
            if isCancelling {
                return Self(title: "Finishing cancellation…",
                            detail: "The recognition request is still finishing. Profile review remains available; another identification can start after this request returns.",
                            symbol: "clock", offersSettings: false)
            }
            return Self(title: "Checking image…",
                        detail: "Reading ISO evidence and checking it on this Mac. You can cancel this request.",
                        symbol: "brain.head.profile", offersSettings: false)
        }
        if wasCancelled {
            return Self(title: "Identification cancelled",
                        detail: "No suggestions were applied. Your image and boot settings are unchanged.",
                        symbol: "xmark.circle", offersSettings: false)
        }
        if let failure {
            return Self(title: "Identification failed", detail: failure,
                        symbol: "exclamationmark.triangle", offersSettings: false)
        }
        guard let result else {
            return Self(title: "Identify with AI",
                        detail: requestedPolicy == .disabled
                            ? "AI-assisted media recognition is optional and currently off. Turn it on in Settings → AI features when you want help identifying media."
                            : "Ask the local model to help identify this ISO. Suggestions are for review and do not change your image or boot settings.",
                        symbol: "brain.head.profile", offersSettings: requestedPolicy == .disabled)
        }
        switch result.disposition {
        case .assessment:
            return Self(title: "Suggestions ready",
                        detail: "Review these suggestions alongside the media’s deterministic checks. They do not verify network-boot support or change image and profile settings.",
                        symbol: "sparkles", offersSettings: false)
        case .abstained:
            return Self(title: "No reliable suggestion",
                        detail: "IPXease could not confirm an identification from the available image evidence. Review Image Details or continue in Setup Assistant.",
                        symbol: "questionmark.circle", offersSettings: false)
        case .off:
            return Self(title: "AI-assisted recognition is off",
                        detail: "Turn on AI-assisted media recognition in Settings → AI features, then choose Identify with AI again.",
                        symbol: "pause.circle", offersSettings: true)
        case .unavailable:
            return Self(title: "Model unavailable",
                        detail: "The local model is unavailable. Review AI features in Settings. You can still import media and use deterministic checks.",
                        symbol: "exclamationmark.triangle", offersSettings: true)
        case .incompatible:
            return Self(title: "Model not supported",
                        detail: "The local model is incompatible with this runtime. Review AI features in Settings; your existing media and boot settings remain available.",
                        symbol: "xmark.octagon", offersSettings: true)
        case .busy:
            return Self(title: "Local model is busy",
                        detail: "Wait for the current on-device request to finish, then try again.",
                        symbol: "clock", offersSettings: false)
        case .failed:
            return Self(title: "Identification failed",
                        detail: "IPXease could not complete this request. Try again; your image and boot settings are unchanged.",
                        symbol: "exclamationmark.triangle", offersSettings: false)
        case .cancelled:
            return Self(title: "Identification cancelled",
                        detail: "No suggestions were applied. Your image and boot settings are unchanged.",
                        symbol: "xmark.circle", offersSettings: false)
        }
    }
}

struct StudioGemmaImageIdentificationCard: View {
    let imageID: UUID
    let requestedPolicy: GemmaAssistancePolicy
    let isRunning: Bool
    var isCancelling: Bool = false
    let wasCancelled: Bool
    let availability: StudioControlAvailability
    let result: GemmaImageIdentificationResult?
    let failure: String?
    let onIdentify: () -> Void
    let onCancel: () -> Void
    let onSetupAssistant: () -> Void

    var body: some View {
        let presentation = StudioGemmaImageIdentificationPresentation.resolve(
            result: result, failure: failure, isRunning: isRunning,
            wasCancelled: wasCancelled,
            requestedPolicy: requestedPolicy, isCancelling: isCancelling
        )

        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                Label(presentation.title, systemImage: presentation.symbol)
                    .font(StudioTypography.groupTitle)
                    .foregroundStyle(StudioPalette.interactiveTiffany)
                    .accessibilityIdentifier(StudioControlID.Images.control("gemma.status", id: imageID))
                Text(presentation.detail)
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !isRunning, !wasCancelled, result == nil, failure == nil,
                   let reason = availability.disabledReason {
                    Text(reason)
                        .font(StudioTypography.caption)
                        .foregroundStyle(StudioPalette.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if isRunning {
                    HStack {
                        ProgressView().controlSize(.small)
                            .accessibilityLabel("AI image identification in progress")
                        Spacer(minLength: 0)
                        Button(isCancelling ? "Cancelling…" : "Cancel", systemImage: "xmark.circle", action: onCancel)
                            .buttonStyle(.glass)
                            .disabled(isCancelling)
                            .accessibilityIdentifier(StudioControlID.Images.control("gemma.cancel", id: imageID))
                    }
                } else {
                    Button("Identify with AI", systemImage: "brain.head.profile", action: onIdentify)
                        .buttonStyle(.glass)
                        .studioControlAvailability(availability)
                        .accessibilityIdentifier(StudioControlID.Images.control("gemma.identify", id: imageID))
                }
                if presentation.offersSettings {
                    SettingsLink {
                        Label("Open Settings", systemImage: "gearshape")
                    }
                    .buttonStyle(.glass)
                    .help("Select AI features in Settings to review local model status and recognition permission.")
                    .accessibilityIdentifier(StudioControlID.Images.control("gemma.settings", id: imageID))
                }
                if !isRunning {
                    if let assessment = result?.assessment {
                        StudioGemmaAssessmentDetails(assessment: assessment)
                    }
                }
                Button("Open Setup Assistant…", systemImage: "sparkles", action: onSetupAssistant)
                    .buttonStyle(.glass)
                    .help("Review a disabled boot-profile draft using the current image. Profile review remains available while optional recognition finishes.")
                    .accessibilityIdentifier(StudioControlID.Images.control("gemma.setupAssistant", id: imageID))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(StudioControlID.Images.control("gemma.identification", id: imageID))
    }
}

struct StudioGemmaAssessmentDetails: View {
    let assessment: GemmaAssessmentSummary

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            if let family = assessment.suggestedFamily {
                StudioPropertyRow(title: "Suggested family", value: familyTitle(family))
            }
            if let architecture = assessment.suggestedArchitecture {
                StudioPropertyRow(title: "Suggested architecture",
                                  value: architecture.rawValue.replacingOccurrences(of: "_", with: "-"))
                Text("This suggests a boot target. It does not verify the operating system’s architecture or boot readiness.")
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if assessment.bootFramework != .unknown {
                StudioPropertyRow(title: "Boot framework", value: assessment.bootFramework.rawValue)
            }
            if assessment.deploymentStyle != .unknown {
                StudioPropertyRow(title: "Deployment style", value: assessment.deploymentStyle.rawValue)
            }
            if let modes = assessment.suggestedFirmwareModes, !modes.isEmpty {
                StudioPropertyRow(title: "Suggested firmware", value: modes.map(\.rawValue).joined(separator: " + "))
            }
            if let arguments = assessment.suggestedKernelArguments, !arguments.isEmpty {
                StudioPropertyRow(title: "Suggested kernel arguments", value: arguments.joined(separator: " "))
            }
            if let edition = assessment.suggestedEdition, !edition.isEmpty {
                StudioPropertyRow(title: "Suggested edition", value: edition)
            }
            if let profile = assessment.suggestedProfile, !profile.isEmpty {
                StudioPropertyRow(title: "Suggested profile", value: profile)
            }
            if let recipeID = assessment.suggestedRecipeID, !recipeID.isEmpty {
                StudioPropertyRow(title: "Suggested recipe", value: recipeID)
                Text("Recipe recommendation only. Automatic installation needs an exact signed recipe and verified configuration.")
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let explanation = assessment.explanation, !explanation.isEmpty {
                StudioPropertyRow(title: "Explanation", value: explanation)
            }
            if let evidence = assessment.evidence, !evidence.isEmpty {
                StudioPropertyRow(title: "Evidence", value: evidence)
            }
            StudioPropertyRow(title: "Confidence",
                              value: assessment.confidence.formatted(.percent.precision(.fractionLength(0))))
            if assessment.requiresUserReview {
                Text("Review suggested fields against your media before using them in a boot profile. Readiness and publication still require deterministic verification.")
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let identity = assessment.modelIdentity, !identity.isEmpty {
                DisclosureGroup("Model details") {
                    StudioPropertyRow(title: "Model payload", value: "\(identity.prefix(12))…")
                }
                .font(StudioTypography.caption)
            }
        }
    }

    private func familyTitle(_ family: OperatingSystemFamily) -> String {
        switch family {
        case .ubuntu: "Ubuntu"
        case .debian: "Debian"
        case .fedora: "Fedora"
        case .archLinux: "Arch Linux"
        case .windows: "Windows"
        case .custom: "Custom"
        case .unknown: "Unknown"
        }
    }
}
