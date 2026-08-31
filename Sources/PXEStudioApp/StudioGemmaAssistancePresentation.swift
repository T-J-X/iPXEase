import PXECore

struct StudioGemmaAssistancePresentation: Equatable, Sendable {
    let statusTitle: String
    let statusDetail: String
    let symbol: String

    static func resolve(
        requestedPolicy: GemmaAssistancePolicy,
        status: GemmaAssistanceStatus?,
        isUpdating: Bool,
        failure: String?
    ) -> Self {
        if isUpdating {
            return Self(
                statusTitle: requestedPolicy == .enabled ? "Turning on…" : "Turning off…",
                statusDetail: "Waiting for the service to confirm the on-device model policy.",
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
                    statusDetail: "The service last reported Gemma assistance \(reportedPolicy). \(failure)",
                    symbol: "exclamationmark.triangle"
                )
            }
            return Self(
                statusTitle: "Service status unavailable",
                statusDetail: "PXEase does not present Gemma assistance as available without service confirmation. \(failure)",
                symbol: "exclamationmark.triangle"
            )
        }

        guard let status else {
            return Self(
                statusTitle: "Service status unavailable",
                statusDetail: "PXEase has not confirmed the model policy. Gemma remains fail closed.",
                symbol: "questionmark.circle"
            )
        }

        guard status.policy == requestedPolicy else {
            return Self(
                statusTitle: "Preference not confirmed",
                statusDetail: "The saved preference and service policy differ. Gemma remains fail closed until they are synchronized.",
                symbol: "exclamationmark.triangle"
            )
        }

        switch status.availability {
        case .available where status.policy == .enabled:
            return Self(
                statusTitle: "Available · On-device",
                statusDetail: "Gemma may provide advisory suggestions from bounded evidence on this Mac.",
                symbol: "checkmark.circle"
            )
        case .available:
            return Self(
                statusTitle: "Available · Off",
                statusDetail: "The service confirms model invocation is off. Deterministic checks continue.",
                symbol: "pause.circle"
            )
        case .unavailable:
            return Self(
                statusTitle: "Model unavailable",
                statusDetail: status.detail ?? "The bundled Gemma model is not available.",
                symbol: "exclamationmark.triangle"
            )
        case .incompatible:
            return Self(
                statusTitle: "Model incompatible",
                statusDetail: status.detail ?? "The bundled Gemma model is incompatible with this runtime.",
                symbol: "xmark.octagon"
            )
        case .unknown:
            return Self(
                statusTitle: "Status unavailable",
                statusDetail: status.detail ?? "The service could not confirm model availability.",
                symbol: "questionmark.circle"
            )
        }
    }
}
