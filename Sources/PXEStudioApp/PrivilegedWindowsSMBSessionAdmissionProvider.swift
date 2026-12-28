import Foundation
import PXECore
import PXEServiceKit

/// User-process proxy for the root helper's bounded Windows SMB worker. It
/// carries only validated session metadata over authenticated XPC; the SMB
/// password never crosses into the app process.
actor PrivilegedWindowsSMBSessionAdmissionProvider:
    WindowsSMBSourceSessionAdmissionProviding,
    WindowsSMBSessionPreparationProviding,
    WindowsSMBSessionAdmissionVerifying,
    WindowsSMBSessionCredentialHandoffProviding {
    private let client: ServiceXPCClient
    private var connected = false
    private var preparations: [UUID: DaemonWindowsSMBSessionPreparation] = [:]

    init(client: ServiceXPCClient = ServiceXPCClient()) {
        self.client = client
    }

    deinit { client.invalidate() }

    func admit(
        _ request: WindowsSMBSessionAdmissionRequest
    ) async throws -> WindowsSMBSessionAdmission {
        _ = request
        throw WindowsSMBSessionAdmissionFailure.providerUnavailable
    }

    func admit(
        _ request: WindowsSMBSessionAdmissionRequest,
        sourceDirectory: URL
    ) async throws -> WindowsSMBSessionAdmission {
        try await prepare(request, sourceDirectory: sourceDirectory).admission
    }

    /// Performs the privileged transaction in two authenticated XPC phases.
    /// The helper owns the password, share, mount, and cleanup. Between those
    /// phases this already-running signed app reads the mounted source so
    /// macOS 27 attributes Network Volumes authorization to the GUI app.
    func prepare(
        _ request: WindowsSMBSessionAdmissionRequest,
        sourceDirectory: URL
    ) async throws -> WindowsSMBSessionProviderPreparation {
        try await connectIfNeeded()
        let payload = DaemonWindowsSMBSessionPreparePayload(
            request: request, sourceDirectory: sourceDirectory
        )
        try payload.validate()
        try Task.checkCancellation()
        let initialResponse: DaemonXPCResponsePayload
        do {
            initialResponse = try await client.send(
                payload: .prepareWindowsSMBSession(payload),
                deadline: Date().addingTimeInterval(600)
            )
        } catch {
            throw Self.initialChallengeFailure(error)
        }
        guard case .windowsSMBSessionVerificationRequired(let challenge) = initialResponse else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }

        let challengeBelongsToRequest = challenge.admission.sessionID == request.sessionID
        let proof: DaemonWindowsSMBVerificationProof
        do {
            try challenge.validate()
            guard challengeBelongsToRequest,
                  challenge.admission.shareName == request.shareName,
                  challenge.admission.clientBinding == request.clientBinding,
                  challenge.serverAddress == request.serverAddress else {
                throw DaemonXPCContractError.kindMismatch
            }
            proof = try await WindowsSMBAppAttributedVerification
                .proveAndDetach(challenge)
        } catch {
            guard challengeBelongsToRequest else {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            try await rollbackChallenge(challenge.admission)
            throw error
        }

        let finalResponse: DaemonXPCResponsePayload
        do {
            finalResponse = try await client.send(
                payload: .completeWindowsSMBSession(
                    DaemonWindowsSMBSessionCompletePayload(
                        admission: challenge.admission,
                        proof: proof
                    )
                ),
                deadline: Date().addingTimeInterval(120)
            )
        } catch let service as ServiceErrorDTO {
            try await rollbackChallenge(challenge.admission)
            throw Self.mapped(service)
        } catch {
            try await rollbackChallenge(challenge.admission)
            throw error
        }
        guard case .windowsSMBSessionPrepared(let preparation) = finalResponse else {
            try await rollbackChallenge(challenge.admission)
            throw DaemonXPCContractError.kindMismatch
        }

        // The helper promotes the same admission it challenged. A different
        // final response cannot replace that exact cleanup authority.
        do {
            guard preparation.admission == challenge.admission else {
                throw DaemonXPCContractError.kindMismatch
            }
            let result = try WindowsSMBSessionProviderPreparation(
                admission: preparation.admission,
                credentialHandoff: preparation.credentialHandoff
            )
            preparations[request.sessionID] = preparation
            return result
        } catch {
            try await rollbackChallenge(challenge.admission)
            throw error
        }
    }

    func verifyActiveShare(_ admission: WindowsSMBSessionAdmission) async throws {
        guard preparations[admission.sessionID]?.admission == admission else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        // The helper does not return until it has activated the real share,
        // authenticated through native NetFS, verified app-attributed content
        // hashes, rejected a write probe, and unmounted its verification client.
    }

    func createCredentialHandoff(
        for admission: WindowsSMBSessionAdmission
    ) async throws -> WindowsSMBCredentialHandoff {
        guard let preparation = preparations[admission.sessionID],
              preparation.admission == admission else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        return preparation.credentialHandoff
    }

    func revoke(_ admission: WindowsSMBSessionAdmission) async throws {
        try await revokeExact(admission)
    }

    func reconcileAndRevoke(_ admission: WindowsSMBSessionAdmission) async throws {
        try await revokeExact(admission)
    }

    private func rollbackChallenge(_ admission: WindowsSMBSessionAdmission) async throws {
        do { try await revokeExact(admission) }
        catch { throw WindowsSMBPendingSessionCleanup(admission: admission) }
    }

    private func revokeExact(_ admission: WindowsSMBSessionAdmission) async throws {
        try await connectIfNeeded()
        let response = try await client.send(
            payload: .revokeWindowsSMBSession(
                DaemonWindowsSMBSessionRevokePayload(admission: admission)
            ),
            deadline: Date().addingTimeInterval(30)
        )
        guard case .windowsSMBSessionRevoked = response else {
            throw DaemonXPCContractError.kindMismatch
        }
        preparations.removeValue(forKey: admission.sessionID)
    }

    private func connectIfNeeded() async throws {
        guard !connected else { return }
        client.resume()
        _ = try await client.negotiateVersion()
        connected = true
    }

    // ServiceXPCClient validates the envelope and challenge before handing
    // either back. A lost or invalid reply can follow a successful helper
    // preparation. There is no validated admission to revoke in that case.
    static func initialChallengeFailure(_ error: any Error) -> any Error {
        if let service = error as? ServiceErrorDTO {
            if service.code == "windowsSMBCleanupIncomplete" {
                return WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            return mapped(service)
        }
        // The client checks cancellation and encodes before submission.
        // Preserve explicit provider errors and any exact retry proof.
        if error is CancellationError || error is EncodingError
            || error is WindowsSMBSessionAdmissionFailure || error is WindowsSMBPreparationFailure
            || error is WindowsSMBPendingSessionCleanup {
            return error
        }
        return WindowsSMBSessionAdmissionFailure.cleanupIncomplete
    }

    private static func mapped(_ service: ServiceErrorDTO) -> Error {
        if let failure = WindowsSMBPreparationFailure(serviceErrorCode: service.code) {
            return failure
        }
        return service
    }
}
