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

    /// Performs the complete privileged source transaction in one XPC call.
    /// The helper owns the real share and credential lifecycle; the app-side
    /// install-session manager retains only the returned publication metadata.
    func prepare(
        _ request: WindowsSMBSessionAdmissionRequest,
        sourceDirectory: URL
    ) async throws -> WindowsSMBSessionProviderPreparation {
        try await connectIfNeeded()
        let response: DaemonXPCResponsePayload
        do {
            response = try await client.send(
                payload: .prepareWindowsSMBSession(
                    DaemonWindowsSMBSessionPreparePayload(
                        request: request,
                        sourceDirectory: sourceDirectory
                    )
                ),
                deadline: Date().addingTimeInterval(600)
            )
        } catch let service as ServiceErrorDTO {
            if let failure = WindowsSMBPreparationFailure(serviceErrorCode: service.code) {
                throw failure
            }
            throw service
        }
        guard case .windowsSMBSessionPrepared(let preparation) = response else {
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
        // authenticated through native NetFS, read boot/bcd, rejected a write
        // probe, and unmounted its verification client.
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
}
