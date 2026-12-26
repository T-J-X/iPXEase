import Foundation
import PXECore

/// A narrow, injectable adapter around the one process the privileged runner
/// may launch. The live initializer binds the adapter to `DNSMasqSupervisor`;
/// tests inject an in-memory driver without opening network listeners.
struct PrivilegedRunnerProxyDHCPDriver: Sendable {
    let start: @Sendable (ProxyDHCPConfiguration) async throws -> Void
    let stop: @Sendable () async throws -> Void
    let observation: @Sendable (Date) async -> SupervisedProcessObservation

    init(
        start: @escaping @Sendable (ProxyDHCPConfiguration) async throws -> Void,
        stop: @escaping @Sendable () async throws -> Void,
        observation: @escaping @Sendable (Date) async -> SupervisedProcessObservation
    ) {
        self.start = start
        self.stop = stop
        self.observation = observation
    }

    init(supervisor: DNSMasqSupervisor) {
        self.init(
            start: { configuration in
                try await supervisor.start(configuration)
            },
            stop: {
                try await supervisor.stop()
            },
            observation: { date in
                await supervisor.observation(at: date)
            }
        )
    }
}

struct PrivilegedRunnerMiniTFTPObservation: Sendable, Equatable {
    var lifecycle: PXECore.ServiceComponentLifecycle
    var processIdentifier: Int32?
    var boundPort: UInt16?
    var observedAt: Date
    var lastTransitionAt: Date
    var lastError: String?

    static func stopped(at date: Date) -> Self {
        Self(
            lifecycle: .stopped,
            processIdentifier: nil,
            boundPort: nil,
            observedAt: date,
            lastTransitionAt: date,
            lastError: nil
        )
    }
}

struct PrivilegedRunnerMiniTFTPDriver: Sendable {
    let install: @Sendable (
        DaemonMiniTFTPPayloadInstall,
        UInt32,
        Date
    ) async throws -> PXECore.MiniTFTPPayloadInstallResult
    let clear: @Sendable (Date) async throws -> Void
    let observation: @Sendable (Date) async -> PrivilegedRunnerMiniTFTPObservation

    init(
        install: @escaping @Sendable (
            DaemonMiniTFTPPayloadInstall,
            UInt32,
            Date
        ) async throws -> PXECore.MiniTFTPPayloadInstallResult,
        clear: @escaping @Sendable (Date) async throws -> Void,
        observation: @escaping @Sendable (Date) async -> PrivilegedRunnerMiniTFTPObservation
    ) {
        self.install = install
        self.clear = clear
        self.observation = observation
    }

    init(service: PrivilegedRunnerMiniTFTPService) {
        self.init(
            install: { payload, ownerUserIdentifier, date in
                try await service.install(
                    payload,
                    ownerUserIdentifier: ownerUserIdentifier,
                    at: date
                )
            },
            clear: { date in
                try await service.clear(at: date)
            },
            observation: { date in
                await service.observation(at: date)
            }
        )
    }
}

/// Owns only the privileged proxy-DHCP child, the sealed mini-TFTP listener,
/// and their exact authenticated client lease. This type intentionally has no
/// data-root, catalog, library, qualification, publication, diagnostics, or
/// model-enrichment dependency.
public actor PrivilegedRunnerLifecycle {
    private enum Phase: Equatable {
        case stopped
        case starting(UUID)
        case running
        case stopping(UUID)
        case degraded

        var isStopping: Bool {
            if case .stopping = self { return true }
            return false
        }
    }

    private struct TeardownOperation {
        let id: UUID
        let task: Task<Void, any Error>
    }

    private struct DisconnectedCleanupAuthority: Equatable {
        let userIdentifier: UInt32
        let invalidatedConnectionGeneration: UUID

        func admits(_ client: DaemonXPCClientIdentity) -> Bool {
            client.effectiveUserIdentifier == userIdentifier
                && client.connectionGeneration != invalidatedConnectionGeneration
        }
    }

    public static let handledKinds: Set<DaemonXPCRequestKind> = [
        .snapshot,
        .start,
        .stop,
        .heartbeat,
        .localTestClientBridgeCapabilities,
        .prepareLocalTestClientBridge,
        .registerLocalTestClientBridge,
        .revokeLocalTestClientBridge,
        .localTestClientBridgeStatus,
        .launchTestClient,
        .stopTestClient,
        .testClientStatus,
        .installMiniTFTPPayload,
        .clearMiniTFTPPayload,
    ]

    static let testBootUnavailableReason =
        "The legacy privileged Test Boot launch is unavailable. Use the app-owned Local Test Boot client; qualification capture is a separate control-plane workflow."

    private static let runnerTelemetryUnavailableReason =
        "The privileged runner does not expose control-plane or client telemetry."

    private let instanceID: UUID
    private let interfaceResolver: IPv4InterfaceResolver
    private let proxyDHCP: PrivilegedRunnerProxyDHCPDriver
    private let miniTFTP: PrivilegedRunnerMiniTFTPDriver
    private let localTestClientBridge: PrivilegedLocalTestClientBridge?
    private var leaseState: ServiceLeaseStateMachine

    private var phase: Phase = .stopped
    private var owner: DaemonXPCClientIdentity?
    private var ownerContext: RunnerClientContext?
    private var disconnectedCleanupAuthority: DisconnectedCleanupAuthority?
    private var proxyConfiguration: ProxyDHCPConfiguration?
    private var lastTransitionAt: Date
    private var lastError: String?
    private var miniTFTPPayloadInstalled = false
    private var lifecycleGeneration: UInt64 = 0
    private var revision: UInt64 = 0
    private var teardownOperation: TeardownOperation?

    init(
        proxyDHCP: PrivilegedRunnerProxyDHCPDriver,
        miniTFTP: PrivilegedRunnerMiniTFTPDriver,
        localTestClientBridge: PrivilegedLocalTestClientBridge? = nil,
        interfaceResolver: IPv4InterfaceResolver = IPv4InterfaceResolver(),
        leaseTimeToLive: TimeInterval = 30,
        instanceID: UUID = UUID(),
        initializedAt: Date = Date()
    ) {
        self.proxyDHCP = proxyDHCP
        self.miniTFTP = miniTFTP
        self.localTestClientBridge = localTestClientBridge
        self.interfaceResolver = interfaceResolver
        self.leaseState = ServiceLeaseStateMachine(timeToLive: leaseTimeToLive)
        self.instanceID = instanceID
        self.lastTransitionAt = initializedAt
    }

    init(
        dnsmasqSupervisor: DNSMasqSupervisor,
        miniTFTPService: PrivilegedRunnerMiniTFTPService,
        localTestClientBridge: PrivilegedLocalTestClientBridge? = nil,
        interfaceResolver: IPv4InterfaceResolver = IPv4InterfaceResolver(),
        leaseTimeToLive: TimeInterval = 30,
        instanceID: UUID = UUID(),
        initializedAt: Date = Date()
    ) {
        self.init(
            proxyDHCP: PrivilegedRunnerProxyDHCPDriver(
                supervisor: dnsmasqSupervisor
            ),
            miniTFTP: PrivilegedRunnerMiniTFTPDriver(
                service: miniTFTPService
            ),
            localTestClientBridge: localTestClientBridge,
            interfaceResolver: interfaceResolver,
            leaseTimeToLive: leaseTimeToLive,
            instanceID: instanceID,
            initializedAt: initializedAt
        )
    }

    public init(
        dnsmasqSupervisor: DNSMasqSupervisor,
        miniTFTPPort: UInt16 = 69,
        localTestClientStateRoot: URL? = nil,
        leaseTimeToLive: TimeInterval = 30,
        instanceID: UUID = UUID(),
        initializedAt: Date = Date()
    ) {
        let miniTFTPService = PrivilegedRunnerMiniTFTPService(
            port: miniTFTPPort,
            initializedAt: initializedAt
        )
        self.init(
            dnsmasqSupervisor: dnsmasqSupervisor,
            miniTFTPService: miniTFTPService,
            localTestClientBridge: localTestClientStateRoot.map { PrivilegedLocalTestClientBridge.production(stateRoot: $0) },
            leaseTimeToLive: leaseTimeToLive,
            instanceID: instanceID,
            initializedAt: initializedAt
        )
    }

    public func handle(
        _ request: DaemonXPCRequest,
        client: DaemonXPCClientIdentity,
        now: Date = Date()
    ) async -> DaemonXPCResponse {
        let resolvedClientContext: RunnerClientContext?
        switch request.payload {
        case .start, .installMiniTFTPPayload, .localTestClientBridgeCapabilities,
             .prepareLocalTestClientBridge, .registerLocalTestClientBridge,
             .revokeLocalTestClientBridge, .localTestClientBridgeStatus:
            resolvedClientContext = RunnerSurface.resolveClientContext(
                userIdentifier: client.effectiveUserIdentifier
            )
        default:
            resolvedClientContext = nil
        }
        return await handle(
            request,
            client: client,
            resolvedClientContext: resolvedClientContext,
            now: now
        )
    }

    func handle(
        _ request: DaemonXPCRequest,
        client: DaemonXPCClientIdentity,
        resolvedClientContext: RunnerClientContext?,
        now: Date = Date()
    ) async -> DaemonXPCResponse {
        guard Self.handledKinds.contains(request.kind) else {
            return RunnerSurface.runnerOnlyResponse(for: request)
        }
        do {
            try request.validate(at: now)
            guard RunnerSurface.admits(
                request,
                client: client,
                resolvedClientContext: resolvedClientContext
            ) else {
                return RunnerSurface.runnerOnlyResponse(for: request)
            }
            let payload: DaemonXPCResponsePayload
            switch request.payload {
            case .snapshot:
                payload = .snapshot(try await snapshot(
                    client: client,
                    at: now
                ))
            case .start(let startPayload):
                payload = .serverStarted(try await start(
                    startPayload,
                    client: client,
                    resolvedClientContext: resolvedClientContext,
                    at: now
                ))
            case .stop(let stopPayload):
                payload = .serverStopped(try await stop(
                    stopPayload,
                    client: client,
                    at: now
                ))
            case .heartbeat(let heartbeatPayload):
                payload = .heartbeatAccepted(try await heartbeat(
                    heartbeatPayload,
                    client: client,
                    at: now
                ))
            case .localTestClientBridgeCapabilities(let submitted):
                guard let bridge = localTestClientBridge else { throw ServiceError.invalidConfiguration("The installed helper has no local Test Boot bridge.") }
                payload = .localTestClientBridgeCapabilities(try await bridge.capabilities(submitted, resolver: interfaceResolver))
            case .prepareLocalTestClientBridge(let submitted):
                guard let bridge = localTestClientBridge else { throw ServiceError.invalidConfiguration("The installed helper has no local Test Boot bridge.") }
                let authority = try await localTestClientAuthority(network: submitted.network, client: client,
                                                                   context: resolvedClientContext)
                let grant = try await bridge.prepare(submitted, authority: authority) { [weak self] in
                    guard let self else { throw CancellationError() }
                    return try await self.localTestClientAuthority(network: submitted.network, client: client,
                                                                    context: resolvedClientContext)
                }
                payload = .localTestClientBridgePrepared(grant)
            case .registerLocalTestClientBridge(let submitted):
                try authorizeObservationOrCleanup(client)
                guard let bridge = localTestClientBridge else { throw ServiceError.invalidConfiguration("The installed helper has no local Test Boot bridge.") }
                payload = .localTestClientBridgeRegistered(try await bridge.register(submitted, client: client))
            case .revokeLocalTestClientBridge(let submitted):
                try authorizeObservationOrCleanup(client)
                guard let bridge = localTestClientBridge else { throw ServiceError.invalidConfiguration("The installed helper has no local Test Boot bridge.") }
                payload = .localTestClientBridgeRevoked(try await bridge.revoke(submitted, client: client,
                    runnerInstanceID: instanceID, lifecycleGeneration: lifecycleGeneration))
            case .localTestClientBridgeStatus(let submitted):
                try authorizeObservationOrCleanup(client)
                guard let bridge = localTestClientBridge else { throw ServiceError.invalidConfiguration("The installed helper has no local Test Boot bridge.") }
                payload = .localTestClientBridgeStatus(try await bridge.status(submitted, client: client))
            case .launchTestClient:
                throw ServiceError.invalidConfiguration(
                    Self.testBootUnavailableReason
                )
            case .stopTestClient:
                payload = .testClientStopped(Self.testBootStatus())
            case .testClientStatus:
                payload = .testClientStatus(Self.testBootStatus())
            case .installMiniTFTPPayload(let installPayload):
                payload = .miniTFTPPayloadInstalled(
                    try await installMiniTFTPPayload(
                        installPayload,
                        client: client,
                        resolvedClientContext: resolvedClientContext,
                        at: now
                    )
                )
            case .clearMiniTFTPPayload:
                try await clearMiniTFTPPayload(client: client, at: now)
                payload = .miniTFTPPayloadCleared
            default:
                return RunnerSurface.runnerOnlyResponse(for: request)
            }
            return .success(for: request, payload: payload)
        } catch {
            return .failure(
                for: request,
                error: Self.transportError(error)
            )
        }
    }

    private func localTestClientAuthority(
        network: LocalTestClientNetworkBinding, client: DaemonXPCClientIdentity,
        context: RunnerClientContext?
    ) async throws -> LocalTestClientBridgeRunnerAuthority {
        try network.validate()
        guard phase == .running, owner == client, let context, context == ownerContext,
              context.userIdentifier == client.effectiveUserIdentifier,
              let lease = leaseState.current, lease.ownerPID == client.processIdentifier, lease.expiresAt > Date(),
              miniTFTPPayloadInstalled, let configuration = proxyConfiguration,
              configuration.interfaceName == network.interfaceName,
              configuration.serverAddress == network.address else { throw ServiceError.leaseRejected }
        let generation = lifecycleGeneration
        let verified = try interfaceResolver.resolve(interfaceName: network.interfaceName, address: network.address)
        guard verified == network.interfaceBinding else { throw ServiceError.leaseRejected }
        let proxy = await proxyDHCP.observation(Date())
        let tftp = await miniTFTP.observation(Date())
        guard proxy.isRunning, tftp.lifecycle == .running, tftp.boundPort != nil,
              phase == .running, owner == client, ownerContext == context, lifecycleGeneration == generation,
              proxyConfiguration == configuration, miniTFTPPayloadInstalled,
              let currentLease = leaseState.current, currentLease.id == lease.id,
              currentLease.ownerPID == client.processIdentifier, currentLease.expiresAt > Date(),
              try interfaceResolver.resolve(interfaceName: network.interfaceName, address: network.address) == verified else {
            throw ServiceError.leaseRejected
        }
        return LocalTestClientBridgeRunnerAuthority(owner: client, groupIdentifier: context.primaryGroupIdentifier,
            instanceID: instanceID, leaseID: currentLease.id, leaseExpiresAt: currentLease.expiresAt,
            leaseTimeToLiveSeconds: leaseState.timeToLive,
            lifecycleGeneration: generation, network: network)
    }

    func start(
        _ payload: DaemonStartPayload,
        client: DaemonXPCClientIdentity,
        resolvedClientContext context: RunnerClientContext?,
        at now: Date = Date()
    ) async throws -> PXECore.ServiceSnapshot {
        _ = try await reapExpiredLease(at: now)
        guard phase == .stopped,
              owner == nil,
              disconnectedCleanupAuthority == nil else {
            if let owner, owner != client {
                throw ServiceError.leaseRejected
            }
            if let disconnectedCleanupAuthority,
               !disconnectedCleanupAuthority.admits(client) {
                throw ServiceError.leaseRejected
            }
            throw ServiceError.serviceAlreadyRunning
        }
        let context = try Self.validateStartAuthority(
            payload,
            client: client,
            resolvedClientContext: context
        )
        let configuration = try Self.makeProxyDHCPConfiguration(
            payload,
            context: context,
            interfaceResolver: interfaceResolver
        )

        let startID = UUID()
        lifecycleGeneration &+= 1
        let admittedGeneration = lifecycleGeneration
        owner = client
        ownerContext = context
        proxyConfiguration = configuration
        phase = .starting(startID)
        lastError = nil
        lastTransitionAt = now
        revision &+= 1

        do {
            try await proxyDHCP.start(configuration)
            guard lifecycleGeneration == admittedGeneration,
                  phase == .starting(startID),
                  owner == client else {
                try? await proxyDHCP.stop()
                throw CancellationError()
            }
            let observation = await proxyDHCP.observation(now)
            guard observation.isRunning else {
                throw ServiceError.commandFailed(
                    executable: "dnsmasq",
                    status: observation.terminationStatus ?? -1,
                    message: "The privileged runner did not observe the proxy-DHCP child running after Start."
                )
            }
            _ = leaseState.acquire(
                ownerPID: client.processIdentifier,
                now: now
            )
            phase = .running
            lastTransitionAt = now
            revision &+= 1
            return await projectedSnapshot(at: now)
        } catch {
            let startError = error
            do {
                try await tearDown(
                    reason: "Proxy-DHCP startup failed.",
                    at: now
                )
            } catch let cleanupError {
                throw ServiceError.commandFailed(
                    executable: "dnsmasq",
                    status: -1,
                    message: "Startup failed: \(startError.localizedDescription). Cleanup failed: \(cleanupError.localizedDescription)"
                )
            }
            throw startError
        }
    }

    func stop(
        _ payload: DaemonStopPayload,
        client: DaemonXPCClientIdentity,
        at now: Date = Date()
    ) async throws -> PXECore.ServiceSnapshot {
        guard !payload.holdForMaintenance else {
            throw ServiceError.invalidConfiguration(
                "Runner Stop cannot reserve control-plane helper maintenance."
            )
        }
        _ = try await reapExpiredLease(at: now)
        try authorizeObservationOrCleanup(client)
        guard phase != .stopped
                || owner != nil
                || disconnectedCleanupAuthority != nil
                || miniTFTPPayloadInstalled else {
            return await projectedSnapshot(at: now)
        }
        try await tearDown(reason: payload.reason, at: now)
        return await projectedSnapshot(at: now)
    }

    func heartbeat(
        _ payload: DaemonHeartbeatPayload,
        client: DaemonXPCClientIdentity,
        at now: Date = Date()
    ) async throws -> PXECore.ServiceSnapshot {
        if try await reapExpiredLease(at: now) {
            throw ServiceError.leaseRejected
        }
        guard payload.processIdentifier == client.processIdentifier,
              owner == client,
              phase == .running,
              let lease = leaseState.current else {
            throw ServiceError.leaseRejected
        }
        _ = try leaseState.heartbeat(
            leaseID: lease.id,
            ownerPID: client.processIdentifier,
            now: now
        )
        revision &+= 1
        return await projectedSnapshot(at: now)
    }

    func snapshot(
        client: DaemonXPCClientIdentity,
        at now: Date = Date()
    ) async throws -> PXECore.ServiceSnapshot {
        _ = try await reapExpiredLease(at: now)
        try authorizeObservationOrCleanup(client)
        return await projectedSnapshot(at: now)
    }

    func installMiniTFTPPayload(
        _ payload: DaemonMiniTFTPPayloadInstall,
        client: DaemonXPCClientIdentity,
        resolvedClientContext context: RunnerClientContext?,
        at now: Date = Date()
    ) async throws -> PXECore.MiniTFTPPayloadInstallResult {
        if try await reapExpiredLease(at: now) {
            throw ServiceError.leaseRejected
        }
        guard owner == client,
              phase == .running,
              leaseState.current != nil,
              let ownerContext,
              let context,
              context == ownerContext,
              context.userIdentifier == client.effectiveUserIdentifier,
              payload.payloadRoot.standardizedFileURL
                == context.miniTFTPPayloadRoot else {
            throw ServiceError.leaseRejected
        }
        try payload.validateForPersistence()
        let admittedGeneration = lifecycleGeneration
        let result = try await miniTFTP.install(
            payload,
            context.userIdentifier,
            now
        )
        guard admittedGeneration == lifecycleGeneration,
              owner == client,
              phase == .running else {
            try? await miniTFTP.clear(now)
            throw CancellationError()
        }
        miniTFTPPayloadInstalled = true
        revision &+= 1
        return result
    }

    func clearMiniTFTPPayload(
        client: DaemonXPCClientIdentity,
        at now: Date = Date()
    ) async throws {
        if try await reapExpiredLease(at: now) {
            throw ServiceError.leaseRejected
        }
        guard owner == client,
              phase == .running,
              leaseState.current != nil else {
            throw ServiceError.leaseRejected
        }
        guard miniTFTPPayloadInstalled else { return }
        try await miniTFTP.clear(now)
        miniTFTPPayloadInstalled = false
        revision &+= 1
    }

    public func stopIfOwnerDisconnected(
        _ disconnectedClient: DaemonXPCClientIdentity,
        at now: Date = Date()
    ) async {
        guard owner == disconnectedClient else { return }
        // Invalidate the dead connection before awaiting child cleanup. Actor
        // reentrancy must never leave a disconnected generation usable as an
        // authorization token, even when a child refuses to stop.
        if let ownerContext,
           ownerContext.userIdentifier
            == disconnectedClient.effectiveUserIdentifier {
            disconnectedCleanupAuthority = DisconnectedCleanupAuthority(
                userIdentifier: ownerContext.userIdentifier,
                invalidatedConnectionGeneration:
                    disconnectedClient.connectionGeneration
            )
        } else {
            disconnectedCleanupAuthority = nil
        }
        owner = nil
        ownerContext = nil
        leaseState.clear()
        try? await tearDown(
            reason: "The owning XPC connection disconnected.",
            at: now
        )
    }

    public func shutdown(at now: Date = Date()) async throws {
        try await tearDown(
            reason: "The privileged runner is shutting down.",
            at: now
        )
    }

    private func projectedSnapshot(
        at now: Date
    ) async -> PXECore.ServiceSnapshot {
        let proxyDriver = proxyDHCP
        let miniTFTPDriver = miniTFTP
        async let proxyObservation = proxyDriver.observation(now)
        async let tftpObservation = miniTFTPDriver.observation(now)
        let (observedProxy, observedTFTP) = await (
            proxyObservation,
            tftpObservation
        )

        if phase == .running, !observedProxy.isRunning {
            lastError = "The supervised proxy-DHCP child is no longer running."
            phase = .degraded
            lastTransitionAt = now
            revision &+= 1
            try? await tearDown(
                reason: "The proxy-DHCP child exited unexpectedly.",
                at: now
            )
            return await projectedSnapshot(at: now)
        }

        let proxyComponent = makeProxyDHCPComponent(
            observation: observedProxy,
            at: now
        )
        let tftpComponent = makeMiniTFTPComponent(
            observation: observedTFTP,
            at: now
        )
        let state = projectedState(
            proxy: proxyComponent,
            miniTFTP: tftpComponent
        )
        let unavailableSessions: PXECore.TelemetryValue<[PXECore.ClientSession]> =
            .unavailable(
                observedAt: now,
                reason: Self.runnerTelemetryUnavailableReason
            )
        let unavailableThroughput: PXECore.TelemetryValue<PXECore.ThroughputSnapshot> =
            .unavailable(
                observedAt: now,
                reason: Self.runnerTelemetryUnavailableReason
            )
        let unavailableTransfers: PXECore.TelemetryValue<Int> = .unavailable(
            observedAt: now,
            reason: Self.runnerTelemetryUnavailableReason
        )
        return PXECore.ServiceSnapshot(
            instanceID: instanceID,
            revision: revision,
            state: state,
            configuration: nil,
            images: [],
            profiles: [],
            services: [proxyComponent, tftpComponent],
            sessions: unavailableSessions,
            importJobs: [],
            diagnostics: [],
            throughput: unavailableThroughput,
            activeTransferCount: unavailableTransfers,
            activeBootMenu: nil,
            statusMessage: lastError
                ?? "Privileged runner projection: proxy-DHCP and sealed mini-TFTP only.",
            updatedAt: now,
            staleAfter: 15
        )
    }

    private func makeProxyDHCPComponent(
        observation: SupervisedProcessObservation,
        at now: Date
    ) -> PXECore.ServiceComponentSnapshot {
        let lifecycle: PXECore.ServiceComponentLifecycle
        switch phase {
        case .stopped: lifecycle = .stopped
        case .starting: lifecycle = .starting
        case .running:
            lifecycle = observation.isRunning ? .running : .failed
        case .stopping: lifecycle = .stopping
        case .degraded: lifecycle = .failed
        }
        let endpoints: [PXECore.ServiceBindEndpoint]
        if let proxyConfiguration, phase != .stopped {
            endpoints = [
                PXECore.ServiceBindEndpoint(
                    address: proxyConfiguration.serverAddress,
                    port: 67,
                    transport: .udp,
                    interfaceName: proxyConfiguration.interfaceName
                ),
                PXECore.ServiceBindEndpoint(
                    address: proxyConfiguration.serverAddress,
                    port: 4_011,
                    transport: .udp,
                    interfaceName: proxyConfiguration.interfaceName
                ),
            ]
        } else {
            endpoints = []
        }
        let evidenceKind: PXECore.ServiceHealthEvidenceKind = observation.isRunning
            ? .processRunning
            : .notObserved
        let evidenceSummary = observation.isRunning
            ? "The runner observed its dnsmasq proxy-DHCP child running."
            : "No runner-owned proxy-DHCP child is active."
        return PXECore.ServiceComponentSnapshot(
            kind: .proxyDHCP,
            lifecycle: lifecycle,
            processIdentifier: observation.isRunning
                ? observation.processIdentifier
                : nil,
            bindEndpoints: endpoints,
            observedAt: observation.observedAt,
            lastTransitionAt: lastTransitionAt,
            lastError: lifecycle == .failed
                ? lastError ?? "The proxy-DHCP child is not running."
                : nil,
            activeGeneration: nil,
            healthEvidence: [PXECore.ServiceHealthEvidence(
                kind: evidenceKind,
                summary: evidenceSummary,
                observedAt: now
            )]
        )
    }

    private func makeMiniTFTPComponent(
        observation: PrivilegedRunnerMiniTFTPObservation,
        at now: Date
    ) -> PXECore.ServiceComponentSnapshot {
        let lifecycle = phase.isStopping
            ? PXECore.ServiceComponentLifecycle.stopping
            : observation.lifecycle
        let endpoint = observation.boundPort.map {
            PXECore.ServiceBindEndpoint(
                address: proxyConfiguration?.serverAddress ?? "0.0.0.0",
                port: Int($0),
                transport: .udp,
                interfaceName: proxyConfiguration?.interfaceName
            )
        }
        let running = lifecycle == .running && endpoint != nil
        return PXECore.ServiceComponentSnapshot(
            kind: .tftp,
            lifecycle: lifecycle,
            processIdentifier: running
                ? observation.processIdentifier
                : nil,
            bindEndpoints: endpoint.map { [$0] } ?? [],
            observedAt: observation.observedAt,
            lastTransitionAt: observation.lastTransitionAt,
            lastError: observation.lastError,
            activeGeneration: nil,
            healthEvidence: [PXECore.ServiceHealthEvidence(
                kind: running ? .processRunning : .notObserved,
                summary: running
                    ? "The runner observed sealed mini-TFTP bound to UDP \(endpoint!.port)."
                    : "No sealed mini-TFTP listener is active.",
                observedAt: now
            )]
        )
    }

    private func projectedState(
        proxy: PXECore.ServiceComponentSnapshot,
        miniTFTP: PXECore.ServiceComponentSnapshot
    ) -> PXECore.ServiceState {
        switch phase {
        case .stopped: .stopped
        case .starting: .starting
        case .stopping: .stopping
        case .degraded: .degraded
        case .running:
            if proxy.lifecycle != .running || miniTFTP.lifecycle == .failed {
                .degraded
            } else {
                .running
            }
        }
    }

    private func reapExpiredLease(at now: Date) async throws -> Bool {
        guard leaseState.isExpired(at: now) else { return false }
        try await tearDown(reason: "The runner lease expired.", at: now)
        return true
    }

    private func tearDown(reason: String, at now: Date) async throws {
        if let operation = teardownOperation {
            return try await awaitTeardown(operation, at: now)
        }
        guard phase != .stopped
                || owner != nil
                || disconnectedCleanupAuthority != nil
                || miniTFTPPayloadInstalled else {
            return
        }

        let operationID = UUID()
        lifecycleGeneration &+= 1
        phase = .stopping(operationID)
        lastTransitionAt = now
        leaseState.clear()
        revision &+= 1

        let proxyDriver = proxyDHCP
        let miniTFTPDriver = miniTFTP
        let clientBridge = localTestClientBridge
        let runnerInstance = instanceID
        let invalidatingGeneration = lifecycleGeneration
        let task = Task {
            try await Self.performTeardown(
                proxyDHCP: proxyDriver,
                miniTFTP: miniTFTPDriver,
                localTestClientBridge: clientBridge,
                runnerInstanceID: runnerInstance,
                invalidatingGeneration: invalidatingGeneration,
                reason: reason,
                at: now
            )
        }
        let operation = TeardownOperation(id: operationID, task: task)
        teardownOperation = operation
        try await awaitTeardown(operation, at: now)
    }

    private func awaitTeardown(
        _ operation: TeardownOperation,
        at now: Date
    ) async throws {
        do {
            try await operation.task.value
            if teardownOperation?.id == operation.id {
                teardownOperation = nil
                phase = .stopped
                owner = nil
                ownerContext = nil
                disconnectedCleanupAuthority = nil
                proxyConfiguration = nil
                miniTFTPPayloadInstalled = false
                lastError = nil
                lastTransitionAt = now
                revision &+= 1
            }
        } catch {
            if teardownOperation?.id == operation.id {
                teardownOperation = nil
                phase = .degraded
                leaseState.clear()
                lastError = error.localizedDescription
                lastTransitionAt = now
                revision &+= 1
            }
            throw error
        }
    }

    private func authorizeObservationOrCleanup(
        _ client: DaemonXPCClientIdentity
    ) throws {
        if let owner {
            guard owner == client else { throw ServiceError.leaseRejected }
            return
        }
        if let disconnectedCleanupAuthority {
            guard phase == .degraded || phase.isStopping,
                  disconnectedCleanupAuthority.admits(client) else {
                throw ServiceError.leaseRejected
            }
            return
        }
        guard phase == .stopped else { throw ServiceError.leaseRejected }
    }

    private nonisolated static func performTeardown(
        proxyDHCP: PrivilegedRunnerProxyDHCPDriver,
        miniTFTP: PrivilegedRunnerMiniTFTPDriver,
        localTestClientBridge: PrivilegedLocalTestClientBridge?,
        runnerInstanceID: UUID,
        invalidatingGeneration: UInt64,
        reason: String,
        at now: Date
    ) async throws {
        var failures: [String] = []
        do {
            try await localTestClientBridge?.stopForRunnerLifecycle(reason: reason,
                runnerInstanceID: runnerInstanceID, invalidatingGeneration: invalidatingGeneration)
        }
        catch { failures.append("local Test Boot: \(error.localizedDescription)") }
        do {
            try await proxyDHCP.stop()
        } catch {
            failures.append("proxy-DHCP: \(error.localizedDescription)")
        }
        do {
            try await miniTFTP.clear(now)
        } catch {
            failures.append("mini-TFTP: \(error.localizedDescription)")
        }
        guard failures.isEmpty else {
            throw ServiceError.commandFailed(
                executable: "privileged runner teardown",
                status: -1,
                message: "\(reason) \(failures.joined(separator: "; "))"
            )
        }
    }

    private nonisolated static func validateStartAuthority(
        _ payload: DaemonStartPayload,
        client: DaemonXPCClientIdentity,
        resolvedClientContext context: RunnerClientContext?
    ) throws -> RunnerClientContext {
        guard client.processIdentifier > 0,
              client.effectiveUserIdentifier > 0,
              payload.proxyModeOnly,
              payload.qualificationCapture == nil,
              !payload.proxyDHCPHostedByRunner,
              let requestedAccount = payload.hostsProxyDHCPForUserAccount,
              let context,
              context.userIdentifier == client.effectiveUserIdentifier,
              context.primaryGroupIdentifier > 0,
              requestedAccount == context.account else {
            throw ServiceError.invalidConfiguration(
                "Runner Start requires one exact authenticated non-root account and the proxy-DHCP-only payload."
            )
        }
        return context
    }

    private nonisolated static func makeProxyDHCPConfiguration(
        _ payload: DaemonStartPayload,
        context: RunnerClientContext,
        interfaceResolver: IPv4InterfaceResolver
    ) throws -> ProxyDHCPConfiguration {
        let binding = try interfaceResolver.resolve(
            interfaceName: payload.interfaceName,
            address: payload.address
        )
        let configuration = ProxyDHCPConfiguration(
            interfaceName: binding.interfaceName,
            subnetNetwork: binding.network,
            subnetMask: binding.netmask,
            serverAddress: binding.address,
            httpPort: payload.httpPort,
            tftpRoot: context.miniTFTPPayloadRoot,
            biosBootstrap: "undionly.kpxe",
            uefiBootstrap: "snponly-unsigned.efi",
            secureBootEnabled: false,
            runtimeFileOwnerUserIdentifier: context.userIdentifier,
            dropsToUserAccount: (
                context.account.userName,
                context.account.groupName
            )
        )
        let rendered = try configuration.renderedDNSMasqConfiguration()
        let exactProxyRange =
            "dhcp-range=\(binding.network),proxy,\(binding.netmask)"
        guard rendered.contains("port=0\n"),
              rendered.contains("user=\(context.account.userName)\n"),
              rendered.contains("group=\(context.account.groupName)\n"),
              rendered.contains("\(exactProxyRange)\n"),
              !rendered.contains("enable-tftp"),
              !rendered.contains("dhcp-authoritative") else {
            throw ServiceError.invalidConfiguration(
                "Runner Start did not render the exact proxy-DHCP-only dnsmasq contract."
            )
        }
        return configuration
    }

    private nonisolated static func transportError(
        _ error: any Error
    ) -> PXECore.ServiceErrorDTO {
        if error is CancellationError {
            return PXECore.ServiceErrorDTO(
                code: "cancelled",
                message: "The operation was cancelled."
            )
        }
        if let contract = error as? DaemonXPCContractError {
            let code = switch contract {
            case .unsupportedVersion: "unsupportedVersion"
            case .invalidDeadline: "invalidDeadline"
            case .deadlineExceeded: "deadlineExceeded"
            case .correlationMismatch: "correlationMismatch"
            case .commandMismatch: "commandMismatch"
            case .kindMismatch: "kindMismatch"
            case .embeddedCommandMismatch: "embeddedCommandMismatch"
            case .sourceLeaseRequired: "sourceLeaseRequired"
            }
            return PXECore.ServiceErrorDTO(
                code: code,
                message: contract.localizedDescription
            )
        }
        if let service = error as? ServiceError {
            let code: String
            let retryAfterMilliseconds: Int?
            switch service {
            case .busy(let retryAfter):
                code = "busy"
                retryAfterMilliseconds = retryAfter
            case .leaseRejected:
                code = "leaseRejected"
                retryAfterMilliseconds = nil
            case .serviceAlreadyRunning:
                code = "alreadyRunning"
                retryAfterMilliseconds = nil
            case .serviceNotRunning:
                code = "notRunning"
                retryAfterMilliseconds = nil
            case .commandTimedOut:
                code = "deadlineExceeded"
                retryAfterMilliseconds = nil
            case .invalidConfiguration:
                code = "invalidRequest"
                retryAfterMilliseconds = nil
            case .unsafePath:
                code = "unsafePath"
                retryAfterMilliseconds = nil
            case .commandFailed:
                code = "commandFailed"
                retryAfterMilliseconds = nil
            case .managementOwnerMismatch:
                code = "managementOwnerMismatch"
                retryAfterMilliseconds = nil
            case .importFailed:
                code = "importFailed"
                retryAfterMilliseconds = nil
            case .catalogCorrupt:
                code = "catalogCorrupt"
                retryAfterMilliseconds = nil
            }
            return PXECore.ServiceErrorDTO(
                code: code,
                message: service.localizedDescription,
                retryAfterMilliseconds: retryAfterMilliseconds
            )
        }
        return PXECore.ServiceErrorDTO(
            code: "internalError",
            message: error.localizedDescription
        )
    }

    private nonisolated static func testBootStatus() -> PXECore.TestClientStatus {
        PXECore.TestClientStatus(
            evidenceRoot: nil,
            running: false,
            qemuPID: nil,
            serialTail: Self.testBootUnavailableReason,
            startedAt: nil
        )
    }
}
