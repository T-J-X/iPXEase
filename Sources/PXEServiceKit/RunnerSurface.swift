import Foundation
import PXECore

/// The privileged data-plane runner surface (in-app architecture, Phase A
/// step 3). Once the default app lane hosts the control plane in-process,
/// the daemon serves ONLY these kinds; every other request is rejected with
/// `runnerOnlyResponse`. The runner additionally owns the one-shot data-root
/// migration (Phase B), which needs privileged read access to the legacy
/// root-owned data root.
public enum RunnerSurface {
    public static let supportedKinds: Set<DaemonXPCRequestKind> = [
        .start,
        .stop,
        .heartbeat,
        .snapshot,
        .launchTestClient,
        .stopTestClient,
        .testClientStatus,
        .migrateDataRoot,
        .installMiniTFTPPayload,
        .clearMiniTFTPPayload,
        .prepareWindowsSMBSession,
        .completeWindowsSMBSession,
        .revokeWindowsSMBSession,
    ]

    public static func supports(_ kind: DaemonXPCRequestKind) -> Bool {
        supportedKinds.contains(kind)
    }

    public static func runnerOnlyResponse(
        for request: DaemonXPCRequest
    ) -> DaemonXPCResponse {
        .failure(for: request, error: PXECore.ServiceErrorDTO(
            code: "runnerOnly",
            message: "This request kind is not served by the privileged runner (in-app carve-out)."
        ))
    }
}
