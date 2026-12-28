import Foundation
import PXECore

public struct BackendStartConfiguration: Sendable {
    public var proxyDHCP: ProxyDHCPConfiguration
    public var httpProcess: ChildProcessConfiguration
    public var ownerPID: Int32
    public var activeGeneration: String?

    public init(
        proxyDHCP: ProxyDHCPConfiguration,
        httpProcess: ChildProcessConfiguration,
        ownerPID: Int32,
        activeGeneration: String? = nil
    ) {
        self.proxyDHCP = proxyDHCP
        self.httpProcess = httpProcess
        self.ownerPID = ownerPID
        self.activeGeneration = activeGeneration
    }
}

/// Coordinates explicit service starts. Initializing this type never opens a socket or modifies host networking.
public actor PXEServiceCoordinator {
    private struct HelperOwnedWindowsSMBHealthRecord: Sendable {
        var ownership: WindowsInstallSessionOwnershipIdentity
        var shareName: String
        var serverAddress: String
        var brokerPort: UInt16
    }

    private struct ComponentRecord: Sendable {
        var kind: ServiceComponentKind
        var lifecycle: ServiceComponentLifecycle
        var processIdentifier: Int32?
        var bindEndpoints: [ServiceBindEndpoint]
        var observedAt: Date
        var lastTransitionAt: Date
        var lastError: String?
        var activeGeneration: String?
        var healthEvidence: [ServiceHealthEvidence]

        var snapshot: ServiceComponentSnapshot {
            ServiceComponentSnapshot(
                kind: kind,
                lifecycle: lifecycle,
                processIdentifier: processIdentifier,
                bindEndpoints: bindEndpoints,
                observedAt: observedAt,
                lastTransitionAt: lastTransitionAt,
                lastError: lastError,
                activeGeneration: activeGeneration,
                healthEvidence: healthEvidence
            )
        }
    }

    private let dnsmasq: DNSMasqSupervisor?
    private let http: ChildProcessSupervisor?
    private let smb: TemporarySMBShareManager
    private let windowsSessions: WindowsInstallSessionManager?
    private let leases: ServiceLeaseManager
    private var lifecycleRevision: UInt64 = 0
    private var issuedSnapshot: UInt64 = 0
    private var supersededThrough: UInt64 = 0
    private var state: ServiceRunState = .idle {
        didSet {
            if oldValue != state { lifecycleRevision &+= 1 }
            supersededThrough = issuedSnapshot
        }
    }
    // A Stop before Start may need to retire shares. It must not claim
    // ownership of child supervisors that this coordinator never started.
    private var supervisorCleanupPending = false
    private var startedAt: Date?
    private var lastError: String?
    private var activeGeneration: String?
    private var helperOwnedWindowsSMB: [String: HelperOwnedWindowsSMBHealthRecord] = [:]
    private var dnsmasqHostsTFTP = false
    private var components: [ServiceComponentKind: ComponentRecord]
    private var expiryTask: Task<Void, Never>?
    private var startupDrain: CheckedContinuation<Void, Never>?
    private var stopWaiters: [CheckedContinuation<Void, any Error>] = []

    public init(
        dnsmasq: DNSMasqSupervisor?,
        http: ChildProcessSupervisor?,
        smb: TemporarySMBShareManager,
        windowsSessions: WindowsInstallSessionManager? = nil,
        leaseTimeToLive: TimeInterval = 30
    ) {
        let now = Date()
        self.dnsmasq = dnsmasq
        self.http = http
        self.smb = smb
        self.windowsSessions = windowsSessions
        self.leases = ServiceLeaseManager(timeToLive: leaseTimeToLive)
        self.components = Dictionary(uniqueKeysWithValues: ServiceComponentKind.allCases.map { kind in
            (kind, ComponentRecord(
                kind: kind,
                lifecycle: .stopped,
                processIdentifier: nil,
                bindEndpoints: [],
                observedAt: now,
                lastTransitionAt: now,
                lastError: nil,
                activeGeneration: nil,
                healthEvidence: [ServiceHealthEvidence(
                    kind: .notObserved,
                    summary: "No supervised process or owned share is active.",
                    observedAt: now
                )]
            ))
        })
    }

    @discardableResult
    public func start(_ configuration: BackendStartConfiguration) async throws -> ServiceLease {
        // Observe the lease and admit the transition in one coordinator turn.
        let existingLease = leases.observedLease
        guard state == .idle || (state == .failed && existingLease == nil) else {
            throw ServiceError.serviceAlreadyRunning
        }
        // A Windows admission can fail to retire before a lease was issued.
        guard expiryTask == nil else { throw ServiceError.busy(retryAfterMilliseconds: 2_000) }
        let startAt = Date()
        state = .starting
        supervisorCleanupPending = true
        lastError = nil
        activeGeneration = configuration.activeGeneration
        dnsmasqHostsTFTP = !configuration.proxyDHCP.runsWithoutPrivileges
            && configuration.proxyDHCP.dropsToUserAccount == nil
        configureComponents(for: configuration, at: startAt)
        var startupFailureKinds = dnsmasqOwnedComponentKinds
        do {
            try Task.checkCancellation()
            if let dnsmasq {
                _ = try await dnsmasq.preflight(configuration.proxyDHCP)
                try requireActiveStartup()
            }
            startupFailureKinds = [.http]
            if let http {
                try await http.start(configuration.httpProcess)
                try requireActiveStartup()
                let httpObservation = await http.observation()
                try requireActiveStartup()
                observeRunning(.http, process: httpObservation)
            }
            do {
                startupFailureKinds = dnsmasqOwnedComponentKinds
                if let dnsmasq {
                    try await dnsmasq.start(configuration.proxyDHCP)
                    try requireActiveStartup()
                    let dnsmasqObservation = await dnsmasq.observation()
                    try requireActiveStartup()
                    observeRunning(.proxyDHCP, process: dnsmasqObservation)
                    if dnsmasqHostsTFTP {
                        observeRunning(.tftp, process: dnsmasqObservation)
                    }
                }
            } catch {
                guard state == .starting else { throw error }
                if let http {
                    do {
                        try await http.stop()
                    } catch let cleanupError {
                        throw ServiceError.commandFailed(
                            executable: "IPXease service startup",
                            status: -1,
                            message: "dnsmasq failed: \(error.localizedDescription). HTTP rollback also failed: \(cleanupError.localizedDescription)"
                        )
                    }
                }
                throw error
            }
            let lease = await leases.acquire(ownerPID: configuration.ownerPID)
            try requireActiveStartup()
            state = .running
            startedAt = Date()
            // The service lifetime is bound to the owning app's XPC connection
            // (the runtime stops it when that connection dies) and to explicit
            // stop commands and bounded capture timers. A lease expiry must
            // never silently kill a healthy data plane mid-transaction.
            return lease
        } catch {
            if let startupDrain {
                // Stop already owns teardown. Joining it here would wait on ourselves.
                self.startupDrain = nil
                startupDrain.resume()
                throw error
            }
            let startupError = error
            let failureAt = Date()
            let message = startupError.localizedDescription
            state = .failed
            lastError = message
            for kind in startupFailureKinds {
                transitionComponent(
                    kind,
                    to: .failed,
                    processIdentifier: nil,
                    at: failureAt,
                    error: message,
                    evidence: ServiceHealthEvidence(
                        kind: .processExited,
                        summary: "Service startup failed: \(message)",
                        observedAt: failureAt
                    )
                )
            }
            do {
                try await stopInternal(preservingFailures: startupFailureKinds, aggregateFailure: message)
            } catch let cleanupError {
                throw ServiceError.commandFailed(
                    executable: "IPXease service startup",
                    status: -1,
                    message: "Startup failed: \(startupError.localizedDescription). Cleanup failed: \(cleanupError.localizedDescription)"
                )
            }
            throw startupError
        }
    }

    private func requireActiveStartup() throws {
        guard state == .starting else { throw CancellationError() }
        try Task.checkCancellation()
    }

    @discardableResult
    public func heartbeat(leaseID: UUID, ownerPID: Int32) async throws -> ServiceLease {
        await reconcileChildHealth()
        guard state == .running else { throw ServiceError.serviceNotRunning }
        return try await leases.heartbeat(leaseID: leaseID, ownerPID: ownerPID)
    }

    /// Rebinds a running backend's lease to a replacement app process. The
    /// runtime must authorize the replacement account before calling this.
    @discardableResult
    public func reclaimLease(leaseID: UUID, ownerPID: Int32) async throws -> ServiceLease {
        await reconcileChildHealth()
        guard state == .running else { throw ServiceError.serviceNotRunning }
        return try await leases.reclaim(leaseID: leaseID, ownerPID: ownerPID)
    }

    public func stop(leaseID: UUID? = nil, force: Bool = false) async throws {
        if !force {
            guard let leaseID, leases.observedLease?.id == leaseID else {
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
            executable: "IPXease service shutdown",
            status: -1,
            message: "Cleanup did not complete."
        )
    }

    public func snapshot() async -> BackendServiceSnapshot {
        await snapshot(afterObservation: nil)
    }

    // The test callback can delay a real observation, never supply its values.
    func snapshot(afterObservation: (@Sendable () async -> Void)?) async -> BackendServiceSnapshot {
        await reconcileChildHealth()
        for _ in 0..<3 {
            issuedSnapshot &+= 1
            let ticket = issuedSnapshot
            let localShares = await smb.activeShares().map(\.name)
            let windows = await windowsSessions?.serviceObservation()
            if let afterObservation { await afterObservation() }
            // Never publish a partial sample or overwrite a newer observation.
            guard ticket > supersededThrough else {
                if Task.isCancelled { break }
                continue
            }
            supersededThrough = ticket
            if let windows { installHelperOwnedSMBContexts(windows.contexts) }
            let shares = Array(Set(localShares).union(helperOwnedWindowsSMB.keys)).sorted()
            observeShares(
                shares, cleanupUnconfirmed: windows?.cleanupUnconfirmed == true,
                cleanupInProgress: windows?.cleanupInProgress == true
            )
            return currentSnapshot(shares: shares)
        }
        // Do not alter the live components, clear a confirmed failure or
        // withdraw Stop authority when observations keep being superseded.
        var result = currentSnapshot(shares: helperOwnedWindowsSMB.keys.sorted())
        if state == .running, let index = result.services.firstIndex(where: { $0.kind == .smb }),
           result.services[index].lifecycle != .failed {
            let now = Date()
            let reason = "SMB status changed during refresh. Refresh to check the current shares."
            result.services[index] = ServiceComponentSnapshot(
                kind: .smb, lifecycle: .unavailable, bindEndpoints: result.services[index].bindEndpoints,
                observedAt: now, lastTransitionAt: now,
                lastError: reason, activeGeneration: activeGeneration,
                healthEvidence: [.init(kind: .notObserved, summary: reason, observedAt: now)]
            )
            result.lastError = result.lastError ?? reason
        }
        return result
    }

    private func observeShares(_ shares: [String], cleanupUnconfirmed: Bool, cleanupInProgress: Bool) {
        if state == .running, cleanupUnconfirmed {
            markStopFailure([.smb], error: WindowsSMBSessionAdmissionFailure.cleanupIncomplete, at: Date())
        } else if state == .running, shares.isEmpty, cleanupInProgress {
            let now = Date()
            transitionComponent(
                .smb, to: .stopping, processIdentifier: nil, at: now, error: nil,
                evidence: ServiceHealthEvidence(
                    kind: .notObserved, summary: "Windows Setup cleanup is in progress.", observedAt: now
                )
            )
        } else {
            observeSMB(shares: shares, at: Date())
        }
    }

    private func currentSnapshot(shares: [String]) -> BackendServiceSnapshot {
        BackendServiceSnapshot(
            state: state,
            lease: leases.observedLease,
            startedAt: startedAt,
            lastError: lastError ?? components[.smb]?.lastError,
            activeSMBShares: shares,
            services: ServiceComponentKind.allCases.compactMap { components[$0]?.snapshot },
            activeGeneration: activeGeneration
        )
    }

    /// The app-side manager intentionally keeps its reservation inactive when
    /// the root helper owns the real macOS share. Project that exact active
    /// session into service health without pretending the user process owns or
    /// may remove the external share.
    public func updateHelperOwnedSMBContexts(_ contexts: [WindowsBootPublicationContext]) {
        supersededThrough = issuedSnapshot
        installHelperOwnedSMBContexts(contexts)
    }

    private func installHelperOwnedSMBContexts(_ contexts: [WindowsBootPublicationContext]) {
        var records: [String: HelperOwnedWindowsSMBHealthRecord] = [:]
        for context in contexts {
            guard (try? context.admission.validate()) != nil,
                  (try? context.credentialHandoff.validate()) != nil,
                  context.shareName == context.admission.shareName,
                  context.serverAddress == context.credentialHandoff.brokerAddress,
                  context.admission.sessionID == context.credentialHandoff.sessionID,
                  context.expiresAt > Date() else {
                continue
            }
            records[context.shareName] = HelperOwnedWindowsSMBHealthRecord(
                ownership: WindowsInstallSessionOwnershipIdentity(context: context),
                shareName: context.shareName,
                serverAddress: context.serverAddress.rawValue,
                brokerPort: context.credentialHandoff.brokerPort
            )
        }
        helperOwnedWindowsSMB = records
        let interfaceName = components[.proxyDHCP]?.bindEndpoints.first?.interfaceName
        components[.smb]?.bindEndpoints = helperOwnedSMBBindEndpoints(
            interfaceName: interfaceName
        )
    }

    func helperOwnedWindowsSMBSessionIdentities() -> [UUID: WindowsInstallSessionOwnershipIdentity] {
        var identities: [UUID: WindowsInstallSessionOwnershipIdentity] = [:]
        for record in helperOwnedWindowsSMB.values {
            identities[record.ownership.imageID] = record.ownership
        }
        return identities
    }

    /// Updates the immutable generation currently served by the running
    /// data-plane. Publication is atomic, so every component reports the same
    /// generation ID rather than retaining the value from the initial start.
    /// This is observation-only: it does not start, stop, or reconfigure any
    /// supervised process.
    public func updateActiveGeneration(_ generationID: UUID?) {
        supersededThrough = issuedSnapshot
        activeGeneration = generationID?.uuidString.lowercased()
        for kind in ServiceComponentKind.allCases {
            components[kind]?.activeGeneration = activeGeneration
        }
    }

    /// Records the first-party mini-TFTP listener that is hosted inside the
    /// privileged runner rather than by dnsmasq. The caller supplies the
    /// post-bind port receipt, so a configured UDP 69 endpoint cannot be
    /// reported as running before the socket is actually bound.
    public func observeExternalTFTPBound(
        processIdentifier: Int32,
        boundPort: UInt16,
        at date: Date = Date()
    ) throws {
        guard !dnsmasqHostsTFTP else {
            throw ServiceError.invalidConfiguration(
                "An external mini-TFTP listener cannot replace dnsmasq-owned TFTP."
            )
        }
        guard state == .running else { throw ServiceError.serviceNotRunning }
        guard processIdentifier > 0,
              components[.tftp]?.bindEndpoints.contains(where: {
                  $0.transport == .udp && $0.port == Int(boundPort)
              }) == true else {
            throw ServiceError.invalidConfiguration(
                "The mini-TFTP process or bound port does not match the configured TFTP endpoint."
            )
        }
        transitionComponent(
            .tftp,
            to: .running,
            processIdentifier: processIdentifier,
            at: date,
            error: nil,
            evidence: ServiceHealthEvidence(
                kind: .processRunning,
                summary: "The privileged runner observed mini-TFTP bound to UDP \(boundPort) in PID \(processIdentifier).",
                observedAt: date
            )
        )
    }

    public func observeExternalTFTPStopped(at date: Date = Date()) {
        guard !dnsmasqHostsTFTP, state == .running || state == .starting else { return }
        transitionComponent(
            .tftp,
            to: .stopped,
            processIdentifier: nil,
            at: date,
            error: nil,
            evidence: ServiceHealthEvidence(
                kind: .notObserved,
                summary: "The privileged mini-TFTP listener is stopped.",
                observedAt: date
            )
        )
    }

    public func observeExternalTFTPFailure(_ message: String, at date: Date = Date()) {
        guard !dnsmasqHostsTFTP else { return }
        transitionComponent(
            .tftp,
            to: .failed,
            processIdentifier: nil,
            at: date,
            error: message,
            evidence: ServiceHealthEvidence(
                kind: .processExited,
                summary: "The privileged mini-TFTP listener failed: \(message)",
                observedAt: date
            )
        )
    }

    private func stopInternal(
        preservingFailures: Set<ServiceComponentKind> = [],
        aggregateFailure: String? = nil,
        retrying revision: UInt64? = nil
    ) async throws {
        if let revision {
            guard !Task.isCancelled, state == .failed, lifecycleRevision == revision else { return }
            // This is the scheduled retry itself. Never cancel its provider work.
            expiryTask = nil
        }
        if state == .stopping {
            try await withCheckedThrowingContinuation { continuation in
                stopWaiters.append(continuation)
            }
            return
        }
        // Share cleanup can precede the first lease. Reserve Stop before
        // any await so a new Start cannot cross that cleanup or its retry.
        let interruptingStartup = state == .starting
        state = .stopping
        let stoppingAt = Date()
        for kind in ServiceComponentKind.allCases where !preservingFailures.contains(kind) {
            guard let lifecycle = components[kind]?.lifecycle,
                  lifecycle == .starting || lifecycle == .running || lifecycle == .failed else { continue }
            transitionComponent(
                kind,
                to: .stopping,
                processIdentifier: components[kind]?.processIdentifier,
                at: stoppingAt,
                error: nil,
                evidence: ServiceHealthEvidence(
                    kind: .notObserved,
                    summary: aggregateFailure == nil
                        ? "Stop requested; waiting for the supervised resource to exit."
                        : "Containment stop requested after a dependent service failed.",
                    observedAt: stoppingAt
                )
            )
        }
        expiryTask?.cancel()
        expiryTask = nil
        if interruptingStartup {
            // A supervisor can still launch during its own awaited preflight.
            // Keep Start and other Stop callers out until that step settles.
            await withCheckedContinuation { startupDrain = $0 }
        }
        var failures: [String] = []
        if supervisorCleanupPending, let dnsmasq {
            do {
                try await dnsmasq.stop(grace: .seconds(3))
            } catch {
                failures.append("dnsmasq: \(error.localizedDescription)")
                markStopFailure(dnsmasqOwnedComponentKinds, error: error, at: Date())
            }
        }
        if supervisorCleanupPending, let http {
            do {
                try await http.stop(grace: .seconds(10))
            } catch {
                failures.append("HTTP: \(error.localizedDescription)")
                markStopFailure([.http], error: error, at: Date())
            }
        }
        if let windowsSessions {
            do {
                try await windowsSessions.stopAll()
                helperOwnedWindowsSMB.removeAll()
                components[.smb]?.bindEndpoints = []
            } catch {
                failures.append("Windows sessions: \(error.localizedDescription)")
                markStopFailure([.smb], error: error, at: Date())
            }
        }
        do {
            try await smb.removeAllShares()
        } catch {
            failures.append("SMB: \(error.localizedDescription)")
            markStopFailure([.smb], error: error, at: Date())
        }
        if failures.isEmpty {
            let stoppedAt = Date()
            helperOwnedWindowsSMB.removeAll()
            components[.smb]?.bindEndpoints = []
            await leases.clear()
            for kind in ServiceComponentKind.allCases {
                components[kind]?.activeGeneration = nil
                if preservingFailures.contains(kind) {
                    components[kind]?.processIdentifier = nil
                    components[kind]?.observedAt = stoppedAt
                    continue
                }
                transitionComponent(
                    kind,
                    to: .stopped,
                    processIdentifier: nil,
                    at: stoppedAt,
                    error: nil,
                    evidence: ServiceHealthEvidence(
                        kind: .notObserved,
                        summary: kind == .smb && aggregateFailure == nil
                            ? "Protected SMB is stopped; IPXease share leases and credential brokers are revoked."
                            : (aggregateFailure == nil
                                ? "The supervised resource is stopped."
                                : "Stopped as containment after another service failed."),
                        observedAt: stoppedAt
                    )
                )
            }
            supervisorCleanupPending = false
            state = preservingFailures.isEmpty ? .idle : .failed
            lastError = aggregateFailure
            startedAt = nil
            activeGeneration = nil
            dnsmasqHostsTFTP = false
            completeStopWaiters(with: .success(()))
            return
        }
        let message = failures.joined(separator: " ")
        state = .failed
        lastError = message
        beginCleanupRetryMonitor()
        let error = ServiceError.commandFailed(executable: "IPXease service shutdown", status: -1, message: message)
        completeStopWaiters(with: .failure(error))
        throw error
    }

    private func beginCleanupRetryMonitor() {
        expiryTask?.cancel()
        let revision = lifecycleRevision
        expiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            // A failed retry schedules the next attempt for its own revision.
            try? await self?.stopInternal(retrying: revision)
        }
    }

    private func reconcileChildHealth() async {
        guard state == .running else { return }
        let observedAt = Date()
        let revision = lifecycleRevision
        let dnsmasqObservation = await dnsmasq?.observation(at: observedAt)
        let httpObservation = await http?.observation(at: observedAt)
        // Old child health must never revive a stopped PID or stop a new run.
        guard revision == lifecycleRevision else { return }
        if let dnsmasqObservation, dnsmasqObservation.isRunning {
            observeRunning(.proxyDHCP, process: dnsmasqObservation)
            if dnsmasqHostsTFTP {
                observeRunning(.tftp, process: dnsmasqObservation)
            }
        }
        if let httpObservation, httpObservation.isRunning {
            observeRunning(.http, process: httpObservation)
        }
        let dnsmasqHealthy = dnsmasqObservation?.isRunning ?? true
        let httpHealthy = httpObservation?.isRunning ?? true
        guard dnsmasqHealthy, httpHealthy else {
            let failedService = !dnsmasqHealthy && !httpHealthy
                ? "dnsmasq and HTTP exited unexpectedly"
                : (!dnsmasqHealthy ? "dnsmasq exited unexpectedly" : "HTTP exited unexpectedly")
            let output = !dnsmasqHealthy
                ? dnsmasqObservation?.capturedOutput ?? ""
                : httpObservation?.capturedOutput ?? ""
            let message = [failedService, output.trimmingCharacters(in: .whitespacesAndNewlines)]
                .filter { !$0.isEmpty }.joined(separator: ": ")
            var failedKinds = Set<ServiceComponentKind>()
            if !dnsmasqHealthy, let dnsmasqObservation {
                failedKinds.formUnion(dnsmasqOwnedComponentKinds)
                markUnexpectedExit(dnsmasqOwnedComponentKinds, process: dnsmasqObservation, message: message)
            }
            if !httpHealthy, let httpObservation {
                failedKinds.insert(.http)
                markUnexpectedExit([.http], process: httpObservation, message: message)
            }
            do {
                try await stopInternal(preservingFailures: failedKinds, aggregateFailure: message)
            } catch {
                state = .failed
                lastError = "\(message): \(error.localizedDescription)"
            }
            return
        }
    }

    private var dnsmasqOwnedComponentKinds: Set<ServiceComponentKind> {
        dnsmasqHostsTFTP ? [.proxyDHCP, .tftp] : [.proxyDHCP]
    }

    private func configureComponents(for configuration: BackendStartConfiguration, at date: Date) {
        let address = configuration.proxyDHCP.serverAddress
        let interface = configuration.proxyDHCP.interfaceName
        let endpoints: [ServiceComponentKind: [ServiceBindEndpoint]] = [
            .proxyDHCP: [
                ServiceBindEndpoint(address: address, port: 67, transport: .udp, interfaceName: interface),
                ServiceBindEndpoint(address: address, port: 4_011, transport: .udp, interfaceName: interface),
            ],
            .tftp: [ServiceBindEndpoint(address: address, port: 69, transport: .udp, interfaceName: interface)],
            .http: [ServiceBindEndpoint(address: address, port: configuration.proxyDHCP.httpPort, transport: .tcp, interfaceName: interface)],
            .smb: helperOwnedSMBBindEndpoints(interfaceName: interface),
        ]
        let protectedSMBPrepared = !helperOwnedWindowsSMB.isEmpty
        for kind in ServiceComponentKind.allCases {
            components[kind]?.bindEndpoints = endpoints[kind] ?? []
            components[kind]?.activeGeneration = configuration.activeGeneration
            transitionComponent(
                kind,
                to: kind == .smb
                    ? (protectedSMBPrepared ? .starting : .stopped)
                    : .starting,
                processIdentifier: nil,
                at: date,
                error: nil,
                evidence: ServiceHealthEvidence(
                    kind: kind == .smb && !protectedSMBPrepared
                        ? .notObserved
                        : .configuredEndpoint,
                    summary: kind == .smb
                        ? (protectedSMBPrepared
                            ? "The root helper completed protected SMB preparation; awaiting the running snapshot."
                            : "No IPXease-owned protected SMB share is active.")
                        : "Endpoint configured; process health has not yet been observed.",
                    observedAt: date
                )
            )
        }
    }

    private func observeRunning(_ kind: ServiceComponentKind, process: SupervisedProcessObservation) {
        let pidDescription = process.processIdentifier.map(String.init) ?? "unknown"
        transitionComponent(
            kind,
            to: .running,
            processIdentifier: process.processIdentifier,
            at: process.observedAt,
            error: nil,
            evidence: ServiceHealthEvidence(
                kind: .processRunning,
                summary: "The supervisor observed Process.isRunning for PID \(pidDescription).",
                observedAt: process.observedAt
            )
        )
    }

    private func observeSMB(shares: [String], at date: Date) {
        guard state == .running || state == .failed else { return }
        // Teardown withdraws the publication before revocation. An empty
        // share list cannot clear an explicit Stop failure.
        if state == .failed, components[.smb]?.lifecycle == .failed { return }
        let running = !shares.isEmpty
        let protectedRecords = helperOwnedWindowsSMB.values
            .filter { shares.contains($0.shareName) }
            .sorted { lhs, rhs in
                if lhs.serverAddress != rhs.serverAddress {
                    return lhs.serverAddress < rhs.serverAddress
                }
                if lhs.brokerPort != rhs.brokerPort {
                    return lhs.brokerPort < rhs.brokerPort
                }
                return lhs.shareName < rhs.shareName
            }
        transitionComponent(
            .smb,
            to: running ? .running : .stopped,
            processIdentifier: nil,
            at: date,
            error: nil,
            evidence: ServiceHealthEvidence(
                kind: running ? .ownedShare : .notObserved,
                summary: running
                    ? "IPXease reports \(shares.count) owned SMB share\(shares.count == 1 ? "" : "s")."
                    : "IPXease reports no owned SMB shares.",
                observedAt: date
            )
        )
        guard !protectedRecords.isEmpty else { return }
        let addresses = Array(Set(protectedRecords.map(\.serverAddress))).sorted()
        let brokerPorts = Array(Set(protectedRecords.map { Int($0.brokerPort) })).sorted()
        components[.smb]?.healthEvidence = [
            ServiceHealthEvidence(
                kind: .configuredEndpoint,
                summary: "The root helper completed native SMB daemon lease acquisition on TCP 445 at \(addresses.joined(separator: ", ")).",
                observedAt: date
            ),
            ServiceHealthEvidence(
                kind: .ownedShare,
                summary: "The Windows session manager reports \(protectedRecords.count) IPXease-owned protected share/lease\(protectedRecords.count == 1 ? "" : "s").",
                observedAt: date
            ),
            ServiceHealthEvidence(
                kind: .configuredEndpoint,
                summary: "The one-time credential broker is available on TCP \(brokerPorts.map(String.init).joined(separator: ", ")).",
                observedAt: date
            ),
            ServiceHealthEvidence(
                kind: .protectedWindowsSMBReady,
                summary: "Protected Windows SMB ready: native TCP 445, \(protectedRecords.count) IPXease-owned share/lease\(protectedRecords.count == 1 ? "" : "s"), credential broker, and signed/encrypted read-only SMB3 verification complete.",
                observedAt: date
            ),
        ]
    }

    private func helperOwnedSMBBindEndpoints(
        interfaceName: String?
    ) -> [ServiceBindEndpoint] {
        var endpoints = Set<ServiceBindEndpoint>()
        for record in helperOwnedWindowsSMB.values {
            endpoints.insert(ServiceBindEndpoint(
                address: record.serverAddress,
                port: 445,
                transport: .tcp,
                interfaceName: interfaceName
            ))
            endpoints.insert(ServiceBindEndpoint(
                address: record.serverAddress,
                port: Int(record.brokerPort),
                transport: .tcp,
                interfaceName: interfaceName
            ))
        }
        return endpoints.sorted { lhs, rhs in
            if lhs.address != rhs.address { return lhs.address < rhs.address }
            if lhs.port != rhs.port { return lhs.port < rhs.port }
            return lhs.transport.rawValue < rhs.transport.rawValue
        }
    }

    private func markUnexpectedExit(
        _ kinds: Set<ServiceComponentKind>,
        process: SupervisedProcessObservation,
        message: String
    ) {
        let pidDescription = process.processIdentifier.map(String.init) ?? "unknown"
        let statusDescription = process.terminationStatus.map(String.init) ?? "unknown"
        for kind in kinds {
            transitionComponent(
                kind,
                to: .failed,
                processIdentifier: nil,
                at: process.observedAt,
                error: message,
                evidence: ServiceHealthEvidence(
                    kind: .processExited,
                    summary: "Supervised PID \(pidDescription) exited unexpectedly with status \(statusDescription).",
                    observedAt: process.observedAt
                )
            )
        }
    }

    private func markStopFailure(_ kinds: Set<ServiceComponentKind>, error: any Error, at date: Date) {
        for kind in kinds {
            transitionComponent(
                kind,
                to: .failed,
                processIdentifier: components[kind]?.processIdentifier,
                at: date,
                error: error.localizedDescription,
                evidence: ServiceHealthEvidence(
                    kind: kind == .smb ? .notObserved : .processRunning,
                    summary: "The supervisor could not confirm that the resource stopped.",
                    observedAt: date
                )
            )
        }
    }

    private func transitionComponent(
        _ kind: ServiceComponentKind,
        to lifecycle: ServiceComponentLifecycle,
        processIdentifier: Int32?,
        at date: Date,
        error: String?,
        evidence: ServiceHealthEvidence
    ) {
        guard var component = components[kind] else { return }
        if component.lifecycle != lifecycle {
            component.lifecycle = lifecycle
            component.lastTransitionAt = date
        }
        component.processIdentifier = processIdentifier
        component.observedAt = date
        component.lastError = error
        component.healthEvidence = [evidence]
        components[kind] = component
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
