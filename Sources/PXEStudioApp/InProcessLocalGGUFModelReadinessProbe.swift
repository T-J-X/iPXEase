import PXECore
import PXEServiceKit

/// Verifies the optional local payload and owned runner only for an explicit
/// readiness request. Construction performs no resource work, and a successful
/// result is never cached as authority for a later request. This probe does not
/// construct an inference client, load a model, or qualify its predictions.
actor InProcessLocalGGUFModelReadinessProbe {
    typealias PayloadProvider = @Sendable () async throws -> LocalGGUFModelPayload?

    private let payloadProvider: PayloadProvider

    init(locator: LocalGGUFModelLocator) {
        payloadProvider = { try await locator.locateForInference() }
    }

    init(payloadProvider: @escaping PayloadProvider) {
        self.payloadProvider = payloadProvider
    }

    func result() async -> GemmaAssistanceModelProbeResult {
        do {
            try Task.checkCancellation()
            let payload = try await payloadProvider()
            try Task.checkCancellation()
            guard let payload else {
                return .unavailable(detail: "The optional local model is not available.")
            }
            guard payload.providerIdentitySHA256 == LocalModelRunnerContract.providerIdentitySHA256 else {
                return Self.verificationFailure
            }
            return .available(modelIdentity: payload.providerIdentitySHA256)
        } catch is CancellationError {
            return .unknown(detail: "The local model check was cancelled. No readiness was confirmed.")
        } catch {
            return Self.verificationFailure
        }
    }

    private static var verificationFailure: GemmaAssistanceModelProbeResult {
        .incompatible(detail: "The local model or its bundled runner failed verification.")
    }
}
