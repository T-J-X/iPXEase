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
        let initialResponse: DaemonXPCResponsePayload
        do {
            initialResponse = try await client.send(
                payload: .prepareWindowsSMBSession(
                    DaemonWindowsSMBSessionPreparePayload(
                        request: request,
                        sourceDirectory: sourceDirectory
                    )
                ),
                deadline: Date().addingTimeInterval(600)
            )
        } catch let service as ServiceErrorDTO {
            throw Self.mapped(service)
        }
        guard case .windowsSMBSessionVerificationRequired(let challenge) = initialResponse else {
            throw DaemonXPCContractError.kindMismatch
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
            guard challengeBelongsToRequest else { throw error }
            do { try await revokeExact(challenge.admission) }
            catch { throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete }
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
            do { try await revokeExact(challenge.admission) }
            catch { throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete }
            throw Self.mapped(service)
        } catch {
            do { try await revokeExact(challenge.admission) }
            catch { throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete }
            throw error
        }
        guard case .windowsSMBSessionPrepared(let preparation) = finalResponse else {
            do { try await revokeExact(challenge.admission) }
            catch { throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete }
            throw DaemonXPCContractError.kindMismatch
        }

        // A prepared response represents a real helper-owned share. Validate
        // it before caching it, but do not strand that share if the response
        // is malformed or the publication contract has drifted. The session
        // UUID is the only safe cleanup selector available from an untrusted
        // response; the helper still requires the exact admission it issued.
        let belongsToRequest = preparation.admission.sessionID == request.sessionID
        do {
            guard belongsToRequest,
                  preparation.admission.shareName == request.shareName,
                  preparation.admission.clientBinding == request.clientBinding else {
                throw DaemonXPCContractError.kindMismatch
            }
            let result = try WindowsSMBSessionProviderPreparation(
                admission: preparation.admission,
                credentialHandoff: preparation.credentialHandoff
            )
            preparations[request.sessionID] = preparation
            return result
        } catch {
            guard belongsToRequest else { throw error }
            do {
                try await revokeExact(preparation.admission)
            } catch {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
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

    private static func mapped(_ service: ServiceErrorDTO) -> Error {
        if let failure = WindowsSMBPreparationFailure(serviceErrorCode: service.code) {
            return failure
        }
        return service
    }
}
