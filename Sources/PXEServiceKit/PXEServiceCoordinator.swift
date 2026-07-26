import Foundation

public struct BackendStartConfiguration: Sendable {
    public var proxyDHCP: ProxyDHCPConfiguration
    public var httpProcess: ChildProcessConfiguration
    public var ownerPID: Int32

    public init(proxyDHCP: ProxyDHCPConfiguration, httpProcess: ChildProcessConfiguration, ownerPID: Int32) {
        self.proxyDHCP = proxyDHCP
        self.httpProcess = httpProcess
        self.ownerPID = ownerPID
    }
}

/// Coordinates explicit service starts. Initializing this type never opens a socket or modifies host networking.
public actor PXEServiceCoordinator {
    private let dnsmasq: DNSMasqSupervisor
    private let http: ChildProcessSupervisor
    private let smb: TemporarySMBShareManager
    private let leases: ServiceLeaseManager
    private var state: ServiceRunState = .idle
    private var startedAt: Date?
    private var lastError: String?
    private var expiryTask: Task<Void, Never>?
    private var stopWaiters: [CheckedContinuation<Void, any Error>] = []

    public init(
        dnsmasq: DNSMasqSupervisor,
        http: ChildProcessSupervisor,
        smb: TemporarySMBShareManager,
        leaseTimeToLive: TimeInterval = 30
    ) {
        self.dnsmasq = dnsmasq
        self.http = http
        self.smb = smb
        self.leases = ServiceLeaseManager(timeToLive: leaseTimeToLive)
    }

    @discardableResult
    public func start(_ configuration: BackendStartConfiguration) async throws -> ServiceLease {
        let existingLease = await leases.current()
        guard state == .idle || (state == .failed && existingLease == nil) else {
            throw ServiceError.serviceAlreadyRunning
        }
        state = .starting
        lastError = nil
        do {
            _ = try await dnsmasq.preflight(configuration.proxyDHCP)
            try await http.start(configuration.httpProcess)
            do {
                try await dnsmasq.start(configuration.proxyDHCP)
            } catch {
                do {
                    try await http.stop()
                } catch let cleanupError {
                    throw ServiceError.commandFailed(
                        executable: "PXE Studio service startup",
                        status: -1,
                        message: "dnsmasq failed: \(error.localizedDescription). HTTP rollback also failed: \(cleanupError.localizedDescription)"
                    )
                }
                throw error
            }
            let lease = await leases.acquire(ownerPID: configuration.ownerPID)
            state = .running
            startedAt = Date()
            beginExpiryMonitor()
            return lease
        } catch {
            let startupError = error
            state = .failed
            lastError = startupError.localizedDescription
            do {
                try await stopInternal()
                state = .failed
                lastError = startupError.localizedDescription
            } catch let cleanupError {
                throw ServiceError.commandFailed(
                    executable: "PXE Studio service startup",
                    status: -1,
                    message: "Startup failed: \(startupError.localizedDescription). Cleanup failed: \(cleanupError.localizedDescription)"
                )
            }
            throw startupError
        }
    }

    @discardableResult
    public func heartbeat(leaseID: UUID, ownerPID: Int32) async throws -> ServiceLease {
        await reconcileChildHealth()
        guard state == .running else { throw ServiceError.serviceNotRunning }
        return try await leases.heartbeat(leaseID: leaseID, ownerPID: ownerPID)
    }

    public func stop(leaseID: UUID? = nil, force: Bool = false) async throws {
        if !force {
            guard let leaseID, let currentLease = await leases.current(), currentLease.id == leaseID else {
                throw ServiceError.leaseRejected
            }
        }
        try await stopInternal()
    }

    /// Used when the privileged helper is terminating. Cleanup is retried because
    /// returning while a root-owned listener or share is still live is unsafe.
    public func shutdown(maximumAttempts: Int = 3) async throws {
        let attempts = max(1, min(maximumAttempts, 10))
        var finalError: Error?
        for attempt in 1...attempts {
            do {
                try await stopInternal()
                return
            } catch {
                finalError = error
                if attempt < attempts { try? await Task.sleep(for: .milliseconds(250)) }
            }
        }
        throw finalError ?? ServiceError.commandFailed(
            executable: "PXE Studio service shutdown",
            status: -1,
            message: "Cleanup did not complete."
        )
    }

    public func snapshot() async -> BackendServiceSnapshot {
        await reconcileChildHealth()
        return BackendServiceSnapshot(
            state: state,
            lease: await leases.current(),
            startedAt: startedAt,
            lastError: lastError,
            activeSMBShares: await smb.activeShares().map(\.name)
        )
    }

    private func beginExpiryMonitor() {
        expiryTask?.cancel()
        expiryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                await self?.expireIfNeeded()
            }
        }
    }

    private func expireIfNeeded() async {
        await reconcileChildHealth()
        guard state == .running, await leases.isExpired() else { return }
        // Expiry is asynchronous, so a cleanup failure is exposed through the failed
        // state and lastError rather than being silently reported as idle.
        try? await stopInternal()
    }

    private func stopInternal() async throws {
        if state == .stopping {
            try await withCheckedThrowingContinuation { continuation in
                stopWaiters.append(continuation)
            }
            return
        }
        guard state != .idle else { return }
        state = .stopping
        expiryTask?.cancel()
        expiryTask = nil
        var failures: [String] = []
        do {
            try await dnsmasq.stop(grace: .seconds(3))
        } catch {
            failures.append("dnsmasq: \(error.localizedDescription)")
        }
        do {
            try await http.stop(grace: .seconds(10))
        } catch {
            failures.append("HTTP: \(error.localizedDescription)")
        }
        do {
            try await smb.removeAllShares()
        } catch {
            failures.append("SMB: \(error.localizedDescription)")
        }
        if failures.isEmpty {
            await leases.clear()
            state = .idle
            lastError = nil
            startedAt = nil
            completeStopWaiters(with: .success(()))
            return
        }
        let message = failures.joined(separator: " ")
        state = .failed
        lastError = message
        beginCleanupRetryMonitor()
        let error = ServiceError.commandFailed(executable: "PXE Studio service shutdown", status: -1, message: message)
        completeStopWaiters(with: .failure(error))
        throw error
    }

    private func beginCleanupRetryMonitor() {
        expiryTask?.cancel()
        expiryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, let self else { return }
                let snapshot = await self.snapshot()
                guard snapshot.state == .failed else { return }
                if (try? await self.stopInternal()) != nil { return }
            }
        }
    }

    private func reconcileChildHealth() async {
        guard state == .running else { return }
        let dnsmasqRunning = await dnsmasq.isRunning
        let httpRunning = await http.isRunning
        guard dnsmasqRunning, httpRunning else {
            let failedService = !dnsmasqRunning && !httpRunning
                ? "dnsmasq and HTTP exited unexpectedly"
                : (!dnsmasqRunning ? "dnsmasq exited unexpectedly" : "HTTP exited unexpectedly")
            let output = !dnsmasqRunning ? await dnsmasq.capturedOutput() : await http.capturedOutput()
            do {
                try await stopInternal()
                state = .failed
                lastError = [failedService, output.trimmingCharacters(in: .whitespacesAndNewlines)]
                    .filter { !$0.isEmpty }.joined(separator: ": ")
            } catch {
                lastError = "\(failedService): \(error.localizedDescription)"
            }
            return
        }
    }

    private func completeStopWaiters(with result: Result<Void, any Error>) {
        let waiters = stopWaiters
        stopWaiters.removeAll(keepingCapacity: true)
        for waiter in waiters {
            switch result {
            case .success: waiter.resume()
            case .failure(let error): waiter.resume(throwing: error)
            }
        }
    }
}
