import Foundation
import PXECore

/// The sealed mini-TFTP listener owned by `PrivilegedRunnerLifecycle`.
/// Installation validates the complete manifest before the listener becomes
/// observable, and clear is deliberately idempotent.
actor PrivilegedRunnerMiniTFTPService {
    private let port: UInt16
    private var server: MiniTFTPServer?
    private var lifecycle: PXECore.ServiceComponentLifecycle = .stopped
    private var lastTransitionAt: Date
    private var lastError: String?

    init(port: UInt16 = 69, initializedAt: Date = Date()) {
        self.port = port
        self.lastTransitionAt = initializedAt
    }

    func install(
        _ payload: DaemonMiniTFTPPayloadInstall,
        ownerUserIdentifier: UInt32,
        at now: Date = Date()
    ) async throws -> PXECore.MiniTFTPPayloadInstallResult {
        guard ownerUserIdentifier > 0 else {
            throw ServiceError.leaseRejected
        }
        try payload.validateForPersistence()
        if let server {
            lifecycle = .stopping
            lastTransitionAt = now
            do {
                try await server.stop()
                self.server = nil
            } catch {
                lifecycle = .failed
                lastTransitionAt = now
                lastError = error.localizedDescription
                throw error
            }
        }

        lifecycle = .starting
        lastTransitionAt = now
        lastError = nil
        let candidate = MiniTFTPServer(configuration: .init(
            port: port,
            payloadRoot: payload.payloadRoot,
            manifest: payload.manifest,
            ownerUserIdentifier: ownerUserIdentifier
        ))
        do {
            try await candidate.start()
            guard let boundPort = await candidate.boundPort else {
                do {
                    try await candidate.stop()
                } catch {
                    // Retain authority over a candidate that could not prove it
                    // drained; a later clear/install can retry the same Stop.
                    server = candidate
                    throw error
                }
                throw ServiceError.commandFailed(
                    executable: "mini-TFTP",
                    status: -1,
                    message: "The listener did not report its bound UDP port."
                )
            }
            server = candidate
            lifecycle = .running
            lastTransitionAt = now
            return PXECore.MiniTFTPPayloadInstallResult(
                boundPort: boundPort,
                entryCount: payload.manifest.entries.count,
                totalPayloadBytes: payload.manifest.totalPayloadBytes
            )
        } catch {
            lifecycle = .failed
            lastTransitionAt = now
            lastError = error.localizedDescription
            throw error
        }
    }

    func clear(at now: Date = Date()) async throws {
        guard let server else {
            if lifecycle != .stopped {
                lifecycle = .stopped
                lastTransitionAt = now
                lastError = nil
            }
            return
        }
        lifecycle = .stopping
        lastTransitionAt = now
        do {
            try await server.stop()
            self.server = nil
            lifecycle = .stopped
            lastTransitionAt = now
            lastError = nil
        } catch {
            lifecycle = .failed
            lastTransitionAt = now
            lastError = error.localizedDescription
            throw error
        }
    }

    func observation(
        at now: Date = Date()
    ) async -> PrivilegedRunnerMiniTFTPObservation {
        guard let server else {
            return PrivilegedRunnerMiniTFTPObservation(
                lifecycle: lifecycle,
                processIdentifier: nil,
                boundPort: nil,
                observedAt: now,
                lastTransitionAt: lastTransitionAt,
                lastError: lastError
            )
        }
        let boundPort = await server.boundPort
        if boundPort == nil, lifecycle == .running {
            lifecycle = .failed
            lastTransitionAt = now
            lastError = "The mini-TFTP listener no longer reports a bound UDP port."
        }
        return PrivilegedRunnerMiniTFTPObservation(
            lifecycle: lifecycle,
            processIdentifier: boundPort == nil
                ? nil
                : ProcessInfo.processInfo.processIdentifier,
            boundPort: boundPort,
            observedAt: now,
            lastTransitionAt: lastTransitionAt,
            lastError: lastError
        )
    }
}
