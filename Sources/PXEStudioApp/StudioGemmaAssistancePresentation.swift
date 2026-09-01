import PXECore

struct StudioGemmaAssistancePresentation: Equatable, Sendable {
    let statusTitle: String
    let statusDetail: String
    let symbol: String

    static let sessionFailureUnavailableDetail =
        "The model does not process client-session evidence. Session-failure inference and advice are unavailable in this build."

    static let toggleHelp = scopedDetail(
        "Use the bundled on-device Gemma model only for advisory ISO and source-evidence classification. Turning it off prevents model invocation; deterministic checks and PXE services continue."
    )

    static let capabilityDetail = scopedDetail(
        "Gemma runs only for advisory ISO and source-evidence classification from bounded media evidence on this Mac. Its advice never sets readiness, publishes a boot menu, qualifies an image, or changes Boot Profiles."
    )

    static let deterministicFallbackDetail = scopedDetail(
        "When Gemma assistance is off or unavailable, PXEase continues deterministic ISO and source-evidence checks and PXE services without invoking the model."
    )

    static func resolve(
        requestedPolicy: GemmaAssistancePolicy,
        status: GemmaAssistanceStatus?,
        isUpdating: Bool,
        failure: String?
    ) -> Self {
        if isUpdating {
            return Self(
                statusTitle: requestedPolicy == .enabled ? "Turning on…" : "Turning off…",
                statusDetail: scopedDetail(
                    "Waiting for the service to confirm the bundled on-device ISO and source-evidence classification policy."
                ),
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
                    statusDetail: scopedDetail(
                        "The service last reported advisory ISO and source-evidence classification \(reportedPolicy). \(failure)"
                    ),
                    symbol: "exclamationmark.triangle"
                )
            }
            return Self(
                statusTitle: "Service status unavailable",
                statusDetail: scopedDetail(
                    "PXEase does not present advisory ISO and source-evidence classification as available without service confirmation. \(failure)"
                ),
                symbol: "exclamationmark.triangle"
            )
        }

        guard let status else {
            return Self(
                statusTitle: "Service status unavailable",
                statusDetail: scopedDetail(
                    "PXEase has not confirmed the advisory ISO and source-evidence classification policy. Model invocation remains fail closed."
                ),
                symbol: "questionmark.circle"
            )
        }

        guard status.policy == requestedPolicy else {
            return Self(
                statusTitle: "Preference not confirmed",
                statusDetail: scopedDetail(
                    "The saved preference and service policy differ. Advisory ISO and source-evidence classification remains fail closed until they are synchronized."
                ),
                symbol: "exclamationmark.triangle"
            )
        }

        switch status.availability {
        case .available where status.policy == .enabled:
            return Self(
                statusTitle: "Available · On-device",
                statusDetail: scopedDetail(
                    "The bundled Gemma model is available only for advisory ISO and source-evidence classification on this Mac."
                ),
                symbol: "checkmark.circle"
            )
        case .available:
            return Self(
                statusTitle: "Available · Off",
                statusDetail: scopedDetail(
                    "The service confirms model invocation for advisory ISO and source-evidence classification is off. Deterministic checks and PXE services continue."
                ),
                symbol: "pause.circle"
            )
        case .unavailable:
            return Self(
                statusTitle: "Model unavailable",
                statusDetail: unavailableDetail(
                    status.detail ?? "The bundled Gemma model is not available."
                ),
                symbol: "exclamationmark.triangle"
            )
        case .incompatible:
            return Self(
                statusTitle: "Model incompatible",
                statusDetail: unavailableDetail(
                    status.detail ?? "The bundled Gemma model is incompatible with this runtime."
                ),
                symbol: "xmark.octagon"
            )
        case .unknown:
            return Self(
                statusTitle: "Status unavailable",
                statusDetail: scopedDetail(
                    "The service could not confirm advisory ISO and source-evidence classification. \(status.detail ?? "Model availability is unknown.")"
                ),
                symbol: "questionmark.circle"
            )
        }
    }

    private static func unavailableDetail(_ detail: String) -> String {
        scopedDetail(
            "Advisory ISO and source-evidence classification is unavailable. \(detail)"
        )
    }

    private static func scopedDetail(_ detail: String) -> String {
        "\(detail) \(sessionFailureUnavailableDetail)"
    }
}
