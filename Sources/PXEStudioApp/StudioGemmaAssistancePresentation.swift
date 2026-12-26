import PXECore

struct StudioGemmaAssistancePresentation: Equatable, Sendable {
    let statusTitle: String
    let statusDetail: String
    let symbol: String

    static let sessionFailureUnavailableDetail =
        "Media recognition does not use client-session data."

    static let toggleHelp =
        "Allow the local model to help recognize ISO media on request. Turning it off prevents model invocation; deterministic checks and PXE services continue."

    static let capabilityDetail =
        "The local model helps recognize ISO media and source evidence on this Mac. Suggestions never set readiness, publish a boot menu, qualify an image or change saved boot profiles. \(sessionFailureUnavailableDetail)"

    static let deterministicFallbackDetail =
        "When AI-assisted media recognition is off or unavailable, deterministic checks and PXE services continue without invoking the model."

    static func resolve(
        requestedPolicy: GemmaAssistancePolicy,
        status: GemmaAssistanceStatus?,
        isUpdating: Bool,
        failure: String?
    ) -> Self {
        if isUpdating {
            return Self(
                statusTitle: requestedPolicy == .enabled ? "Turning on…" : "Turning off…",
                statusDetail: "Waiting for IPXease to confirm your media-recognition preference.",
                symbol: "arrow.trianglehead.2.clockwise.rotate.90"
            )
        }

        if let failure {
            if let status, status.policy != requestedPolicy {
                let requestedTitle = requestedPolicy == .disabled
                    ? "Off not confirmed"
                    : "On not confirmed"
                let reportedPolicy = status.policy == .enabled ? "on" : "off"
                return Self(
                    statusTitle: requestedTitle,
                    statusDetail: "IPXease last reported media recognition \(reportedPolicy). \(failure)",
                    symbol: "exclamationmark.triangle"
                )
            }
            return Self(
                statusTitle: "Service status unavailable",
                statusDetail: "IPXease could not confirm your media-recognition preference. \(failure)",
                symbol: "exclamationmark.triangle"
            )
        }

        guard let status else {
            return Self(
                statusTitle: "Service status unavailable",
                statusDetail: "IPXease has not confirmed your recognition preference. The local model cannot be used yet.",
                symbol: "questionmark.circle"
            )
        }

        guard status.policy == requestedPolicy else {
            return Self(
                statusTitle: "Preference not confirmed",
                statusDetail: "Your saved preference differs from the service policy. Recognition is unavailable until they agree; try changing the preference again.",
                symbol: "exclamationmark.triangle"
            )
        }

        switch status.availability {
        case .available where status.policy == .enabled:
            return Self(
                statusTitle: "Available · On-device",
                statusDetail: "Ask the local model for an ISO identification on request. Review any suggestions before using them.",
                symbol: "checkmark.circle"
            )
        case .available:
            return Self(
                statusTitle: "Available · Off",
                statusDetail: "AI-assisted media recognition is off. Deterministic checks and PXE services continue.",
                symbol: "pause.circle"
            )
        case .unavailable:
            return Self(
                statusTitle: "Model unavailable",
                statusDetail: unavailableDetail(
                    status.detail ?? "The local model is not available."
                ),
                symbol: "exclamationmark.triangle"
            )
        case .incompatible:
            return Self(
                statusTitle: "Model incompatible",
                statusDetail: unavailableDetail(
                    status.detail ?? "The local model is incompatible with this runtime."
                ),
                symbol: "xmark.octagon"
            )
        case .unknown where status.policy == .disabled:
            return Self(
                statusTitle: "Off · Model not checked",
                statusDetail: "AI-assisted media recognition is off. Turn it on, then choose Identify with AI in the Image Library to check the local model. You can still import media and use IPXease.",
                symbol: "pause.circle"
            )
        case .unknown where status.policy == .enabled:
            return Self(
                statusTitle: "On · Model not checked",
                statusDetail: "Choose Identify with AI in the Image Library, or verify media in ISO Folders, to check the local model. Suggestions need your review.",
                symbol: "questionmark.circle"
            )
        case .unknown:
            return Self(
                statusTitle: "Status unavailable",
                statusDetail: "The service could not confirm media-recognition status. \(status.detail ?? "Model availability is unknown.")",
                symbol: "questionmark.circle"
            )
        }
    }

    private static func unavailableDetail(_ detail: String) -> String {
        "Media recognition is unavailable. \(detail) You can still use deterministic checks."
    }
}
