import Darwin
import Foundation
import PXECore

public struct DaemonStartPayload: Codable, Sendable, Equatable {
    public var interfaceName: String
    public var address: String
    public var httpPort: Int
    public var proxyModeOnly: Bool

    public init(interfaceName: String, address: String, httpPort: Int = 8080, proxyModeOnly: Bool = true) {
        self.interfaceName = interfaceName
        self.address = address
        self.httpPort = httpPort
        self.proxyModeOnly = proxyModeOnly
    }
}

public struct DaemonImportPayload: Codable, Sendable, Equatable {
    public var originalFilename: String
    public var preferredDisplayName: String?

    public init(originalFilename: String, preferredDisplayName: String? = nil) {
        self.originalFilename = originalFilename
        self.preferredDisplayName = preferredDisplayName
    }
}

public struct DaemonDiagnosticPayload: Codable, Sendable, Equatable {
    public var selectedInterface: String?
    public var address: String?
    public var httpPort: Int

    public init(selectedInterface: String?, address: String?, httpPort: Int = 8080) {
        self.selectedInterface = selectedInterface
        self.address = address
        self.httpPort = httpPort
    }
}

/// Stateful production request dispatcher. Construction is read-only; managed directories and listeners
/// are created only by explicit start/import requests from an authenticated XPC client.
public actor DaemonServiceRuntime {
    private enum MutationPhase { case starting, stopping, importing, removing, configuringLibrary }
    private static let maximumPendingCommands = 24
    private static let maximumPendingCommandsWithControl = 32
    private static let maximumPendingPerClient = 8
    private static let maximumPendingGeneralPerClient = 6
    private static let maximumDuplicateWaiters = 4
    private static let maximumMutationWaiters = 8
    private struct CommandKey: Hashable {
        let processIdentifier: Int32
        let effectiveUserIdentifier: UInt32
        let commandID: UUID
    }
    private struct CommandFingerprint: Equatable {
        let protocolVersion: Int
        let kind: String
        let payload: Data
    }
    private struct CachedCommandResponse {
        let fingerprint: CommandFingerprint
        let response: DaemonXPCResponse
    }
    private struct PendingCommand {
        let fingerprint: CommandFingerprint
        var waiters: [CheckedContinuation<DaemonXPCResponse, Never>]
    }
    private enum CommandAdmission {
        case execute(CommandKey, CommandFingerprint)
        case respond(DaemonXPCResponse)
    }
    private struct PublicationContext: Sendable {
        let publisher: BootScriptPublisher
        let serverAddress: String
        let httpPort: Int
    }

    public let baseRoot: URL
    private let thirdPartyRoot: URL?
    private let httpExecutableOverride: URL?
    private let interfaceResolver: IPv4InterfaceResolver
    private let diagnosticEngine: DiagnosticEngine
    private let initializedAt: Date

    private var managementPolicy: ManagementOwnerPolicy?
    private var coordinator: PXEServiceCoordinator?
    private var library: ManagedLibrary?
    private var publisher: BootScriptPublisher?
    private var serviceConfiguration: PXECore.ServerConfiguration?
    private var lease: ServiceLease?
    private var owner: DaemonXPCClientIdentity?
    private var cleanupBlocked = false
    private var diagnosticReports: [PXECore.DiagnosticReport] = []
    private var importJobs: [UUID: PXECore.ImportJob] = [:]
    private var importJobOrder: [UUID] = []
    private var revision: UInt64 = 0
    private var responseCache: [CommandKey: CachedCommandResponse] = [:]
    private var responseOrder: [CommandKey] = []
    private var pendingCommands: [CommandKey: PendingCommand] = [:]
    private var mutationPhase: MutationPhase?
    private var mutationWaiters: [CheckedContinuation<Void, Never>] = []

    public init(
        baseRoot: URL = URL(fileURLWithPath: "/Library/Application Support/PXE Studio", isDirectory: true),
        thirdPartyRoot: URL? = nil,
        httpExecutableURL: URL? = nil,
        interfaceResolver: IPv4InterfaceResolver = IPv4InterfaceResolver(),
        diagnosticEngine: DiagnosticEngine = DiagnosticEngine(),
        managementPolicy: ManagementOwnerPolicy? = nil
    ) {
        self.baseRoot = baseRoot.standardizedFileURL
        self.thirdPartyRoot = thirdPartyRoot
        self.httpExecutableOverride = httpExecutableURL
        self.interfaceResolver = interfaceResolver
        self.diagnosticEngine = diagnosticEngine
        self.managementPolicy = managementPolicy
        self.initializedAt = Date()
    }

    public func handle(_ request: DaemonXPCRequest, client: DaemonXPCClientIdentity) async -> DaemonXPCResponse {
        let admission = await admit(request, client: client)
        let commandKey: CommandKey
        let fingerprint: CommandFingerprint
        switch admission {
        case .respond(let response): return response
        case .execute(let key, let admittedFingerprint):
            commandKey = key
            fingerprint = admittedFingerprint
        }
        await refreshExpiredSession()
        let response: DaemonXPCResponse
        do {
            try Task.checkCancellation()
            switch request.kind {
            case .snapshot:
                response = try await encodedSnapshot(commandID: request.commandID, kind: request.kind)
            case .listLibrarySources:
                try await ensureManagementPolicy().authorize(
                    operationID: request.commandID,
                    operation: .changeLibraryConfiguration,
                    target: "library-source-listing",
                    client: client
                )
                let listingRequest = request.payload.isEmpty
                    ? PXECore.LibrarySourceListingRequest()
                    : try JSONDecoder().decode(PXECore.LibrarySourceListingRequest.self, from: request.payload)
                response = DaemonXPCResponse(
                    commandID: request.commandID,
                    kind: request.kind,
                    payload: try JSONEncoder().encode(try await librarySourceListing(listingRequest))
                )
            case .claimManagementOwner:
                let claim = try JSONDecoder().decode(PXECore.ManagementOwnerClaim.self, from: request.payload)
                _ = try await ensureManagementPolicy().claimInitialOwner(
                    operationID: request.commandID,
                    proof: claim.authorizationExternalForm,
                    client: client
                )
                response = try await encodedSnapshot(commandID: request.commandID, kind: request.kind)
            case .start:
                let payload = try JSONDecoder().decode(DaemonStartPayload.self, from: request.payload)
                try await start(payload, operationID: request.commandID, client: client)
                response = try await encodedSnapshot(commandID: request.commandID, kind: request.kind)
            case .stop:
                try await stop(client: client)
                response = try await encodedSnapshot(commandID: request.commandID, kind: request.kind)
            case .heartbeat:
                let claimedPID = try JSONDecoder().decode(Int32.self, from: request.payload)
                try await heartbeat(claimedPID: claimedPID, client: client)
                response = try await encodedSnapshot(commandID: request.commandID, kind: request.kind)
            case .preflightImageRemoval:
                let payload = try JSONDecoder().decode(PXECore.ImageRemovalPreflightRequest.self, from: request.payload)
                let result = try await preflightImageRemoval(
                    payload,
                    operationID: request.commandID,
                    client: client
                )
                response = DaemonXPCResponse(
                    commandID: request.commandID,
                    kind: request.kind,
                    payload: try JSONEncoder().encode(PXECore.ImageRemovalPreflightResponse(
                        commandID: request.commandID,
                        preflight: result
                    ))
                )
            case .removeImage:
                let payload = try JSONDecoder().decode(PXECore.ImageRemovalExecutionRequest.self, from: request.payload)
                let result = try await executeImageRemoval(
                    payload,
                    operationID: request.commandID,
                    client: client
                )
                response = DaemonXPCResponse(
                    commandID: request.commandID,
                    kind: request.kind,
                    payload: try JSONEncoder().encode(PXECore.ImageRemovalResponse(
                        commandID: request.commandID,
                        auditResult: result,
                        snapshot: try? await snapshot()
                    ))
                )
            case .upsertLibrarySource:
                let payload = try JSONDecoder().decode(PXECore.LibrarySourceUpsertRequest.self, from: request.payload)
                try await upsertLibrarySource(payload.source, operationID: request.commandID, client: client)
                response = DaemonXPCResponse(
                    commandID: request.commandID,
                    kind: request.kind,
                    payload: try JSONEncoder().encode(try await librarySourceListing(.init()))
                )
            case .removeLibrarySource:
                let payload = try JSONDecoder().decode(PXECore.LibrarySourceRemovalRequest.self, from: request.payload)
                try await removeLibrarySource(payload.sourceID, operationID: request.commandID, client: client)
                response = DaemonXPCResponse(
                    commandID: request.commandID,
                    kind: request.kind,
                    payload: try JSONEncoder().encode(try await librarySourceListing(.init()))
                )
            case .commitLibrarySourceScan:
                let payload = try JSONDecoder().decode(PXECore.LibrarySourceScanCommitRequest.self, from: request.payload)
                try await commitLibrarySourceScan(payload.result, operationID: request.commandID, client: client)
                response = DaemonXPCResponse(
                    commandID: request.commandID,
                    kind: request.kind,
                    payload: try JSONEncoder().encode(try await librarySourceListing(
                        .init(sourceID: payload.result.sourceID)
                    ))
                )
            case .diagnostics:
                let payload = try JSONDecoder().decode(DaemonDiagnosticPayload.self, from: request.payload)
                try await runDiagnostics(payload)
                response = try await encodedSnapshot(commandID: request.commandID, kind: request.kind)
            case .importImage:
                throw ServiceError.invalidConfiguration("ISO import requires the dedicated read-only file-handle XPC method.")
            }
        } catch {
            response = DaemonXPCResponse(
                commandID: request.commandID,
                kind: request.kind,
                errorMessage: error.localizedDescription
            )
        }
        finishCommand(response, key: commandKey, fingerprint: fingerprint)
        return response
    }

    public func importImage(
        _ request: DaemonXPCRequest,
        readOnlyFileHandle: FileHandle,
        client: DaemonXPCClientIdentity
    ) async -> DaemonXPCResponse {
        let admission = await admit(request, client: client)
        let commandKey: CommandKey
        let fingerprint: CommandFingerprint
        switch admission {
        case .respond(let response): return response
        case .execute(let key, let admittedFingerprint):
            commandKey = key
            fingerprint = admittedFingerprint
        }
        await refreshExpiredSession()
        let response: DaemonXPCResponse
        var trackedJobID: UUID?
        do {
            let payload = try JSONDecoder().decode(DaemonImportPayload.self, from: request.payload)
            try await ensureManagementPolicy().authorize(
                operationID: request.commandID,
                operation: .importImage,
                target: "import:\(payload.originalFilename)",
                client: client
            )
            try await acquireMutation(.importing)
            defer { releaseMutation() }
            try authorizeLibraryMutation(client)
            let jobID = request.commandID
            trackedJobID = jobID
            importJobs[jobID] = PXECore.ImportJob(
                id: jobID,
                sourceFilename: payload.originalFilename,
                startedAt: Date(),
                state: .running,
                phase: .validating
            )
            importJobOrder.append(jobID)
            trimImportJobs()
            revision &+= 1
            let library = try ensureManagedLibrary()
            let publicationRequired = try await publicationContext(for: library) != nil
            if publicationRequired {
                _ = try await reconcileLibraryOperationsIfRequired(library)
            }
            let image = try await library.importISO(
                fromReadOnlyFileHandle: readOnlyFileHandle,
                originalFilename: payload.originalFilename,
                options: ImportOptions(preferredDisplayName: payload.preferredDisplayName),
                operationID: jobID,
                publicationRequired: publicationRequired,
                progress: { [weak self] progress in
                    await self?.updateImportJob(jobID, progress: progress)
                }
            )
            if publicationRequired {
                _ = try? await reconcileLibraryOperationsIfRequired(library)
            }
            let operation = await library.operationRecord(jobID)
            if var job = importJobs[jobID] {
                job.state = .succeeded
                job.phase = .complete
                job.progress = 1
                job.completedAt = Date()
                job.imageID = image.id
                job.message = operation?.stage == .complete
                    ? "Import complete"
                    : "Import committed; boot publication or cleanup remains pending and will be retried."
                importJobs[jobID] = job
            }
            revision &+= 1
            response = try await encodedSnapshot(commandID: request.commandID, kind: request.kind)
        } catch {
            if let trackedJobID, var job = importJobs[trackedJobID] {
                job.state = error is CancellationError ? .cancelled : .failed
                job.completedAt = Date()
                job.errorDescription = error.localizedDescription
                importJobs[trackedJobID] = job
                revision &+= 1
            }
            response = DaemonXPCResponse(
                commandID: request.commandID,
                kind: request.kind,
                errorMessage: error.localizedDescription
            )
        }
        finishCommand(response, key: commandKey, fingerprint: fingerprint)
        return response
    }

    /// Removes only previously-ledgered PXE Studio shares. It does not create managed roots.
    public func cleanUpOrphanedShares() async throws {
        let mountLedgerURL = baseRoot.appendingPathComponent("State/iso-mount.json")
        if FileManager.default.fileExists(atPath: mountLedgerURL.path) {
            let mountLedger = try DiskImageMountLedger(
                ledgerURL: mountLedgerURL,
                allowedImagesRoot: baseRoot.appendingPathComponent("Library/Images", isDirectory: true)
            )
            try await mountLedger.cleanOrphan()
        }
        try await cleanUpOrphanedProcesses()
        let libraryRoot = baseRoot.appendingPathComponent("Library", isDirectory: true)
        let ledger = baseRoot.appendingPathComponent("State/smb-shares.json")
        guard FileManager.default.fileExists(atPath: ledger.path) else { return }
        let manager = try TemporarySMBShareManager(allowedRoot: libraryRoot, ledgerURL: ledger)
        try await manager.cleanUpOrphans()
    }

    /// Stops every child process and temporary share before the launch daemon exits.
    /// This is intentionally bounded but retries cleanup before returning an error.
    public func shutdown() async throws {
        try await acquireMutation(.stopping, control: true)
        defer { releaseMutation() }
        if let coordinator {
            try await coordinator.shutdown(maximumAttempts: 3)
            self.coordinator = nil
            lease = nil
            owner = nil
            serviceConfiguration = nil
            cleanupBlocked = false
            revision &+= 1
        }
        try await cleanUpOrphanedShares()
    }

    private func start(
        _ payload: DaemonStartPayload,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws {
        guard payload.proxyModeOnly else {
            throw ServiceError.invalidConfiguration("Full DHCP mode is not supported; proxy mode is mandatory.")
        }
        try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .startServer,
            target: "server:\(payload.interfaceName)",
            client: client
        )
        try await acquireMutation(.starting)
        defer { releaseMutation() }
        guard !cleanupBlocked else {
            throw ServiceError.serviceAlreadyRunning
        }
        let previousOwner = owner
        if let owner {
            guard owner == client else { throw ServiceError.leaseRejected }
            if await coordinator?.snapshot().state == .running { return }
            if await coordinator?.snapshot().lease != nil { throw ServiceError.serviceAlreadyRunning }
        }
        // Reserve ownership before the first launch-related await. Concurrent XPC
        // starts wait on the mutation token and can never overwrite this session.
        owner = client
        do {
        guard client.effectiveUserIdentifier > 0 else {
            throw ServiceError.invalidConfiguration("A non-root client account is required to own the service lease.")
        }
        guard let unprivilegedUser = getpwnam("nobody")?.pointee,
              let unprivilegedGroup = getgrnam("nobody")?.pointee else {
            throw ServiceError.invalidConfiguration("The macOS nobody account required for isolated LAN services is unavailable.")
        }

        let binding = try interfaceResolver.resolve(interfaceName: payload.interfaceName, address: payload.address)
        let libraryRoot = baseRoot.appendingPathComponent("Library", isDirectory: true)
        let tftpRoot = baseRoot.appendingPathComponent("TFTP", isDirectory: true)
        let stateRoot = baseRoot.appendingPathComponent("State", isDirectory: true)
        try createManagedDirectory(baseRoot)
        try createManagedDirectory(libraryRoot)
        try createManagedDirectory(tftpRoot)
        try createManagedDirectory(stateRoot)

        let componentLocator = try BundledComponentLocator(thirdPartyRoot: thirdPartyRoot)
        let components = try await componentLocator.locateAndValidate()
        try await componentLocator.stageBootstraps(
            in: tftpRoot,
            ownerUserID: unprivilegedUser.pw_uid,
            ownerGroupID: unprivilegedGroup.gr_gid
        )

        let library = try ensureManagedLibrary()
        let publisher = BootScriptPublisher(libraryRoot: libraryRoot)
        self.publisher = publisher
        let catalog = try await library.catalogSnapshot()
        _ = try await library.reconcileOperations(publish: { catalog, record in
            try await Self.publishOperation(
                publisher: publisher,
                catalog: catalog,
                operationID: record.id,
                serverAddress: payload.address,
                httpPort: payload.httpPort,
                libraryRoot: libraryRoot
            )
        })
        guard (await library.operationRecords(includeTerminal: false)).isEmpty else {
            throw ServiceError.invalidConfiguration(
                "A durable library operation could not finish publication or cleanup; service startup is fail-closed."
            )
        }
        _ = try await Self.publishOperation(
            publisher: publisher,
            catalog: catalog,
            operationID: operationID,
            serverAddress: payload.address,
            httpPort: payload.httpPort,
            libraryRoot: libraryRoot
        )
        try enforceReadOnlyHTTPContent(at: libraryRoot)

        let coreConfiguration = try PXECore.ServerConfiguration(
            interfaceName: payload.interfaceName,
            subnet: PXECore.IPv4Subnet(cidr: "\(binding.network)/\(binding.prefixLength)"),
            serverAddress: PXECore.IPv4Address(payload.address),
            httpPort: payload.httpPort,
            libraryRootPath: libraryRoot.path,
            tftpRootPath: tftpRoot.path,
            secureBootEnabled: false
        )
        let proxyConfiguration = ProxyDHCPConfiguration(
            interfaceName: payload.interfaceName,
            subnetNetwork: binding.network,
            subnetMask: binding.netmask,
            serverAddress: payload.address,
            httpPort: payload.httpPort,
            tftpRoot: tftpRoot,
            biosBootstrap: "undionly.kpxe",
            uefiBootstrap: "snponly-unsigned.efi",
            secureBootEnabled: false
        )
        let dnsmasq = DNSMasqSupervisor(
            executableURL: components.dnsmasq,
            configurationURL: stateRoot.appendingPathComponent("dnsmasq.conf"),
            ownershipLedgerURL: stateRoot.appendingPathComponent("dnsmasq-process.json")
        )
        let smb = try TemporarySMBShareManager(
            allowedRoot: libraryRoot,
            ledgerURL: stateRoot.appendingPathComponent("smb-shares.json")
        )
        try await smb.cleanUpOrphans()
        let coordinator = PXEServiceCoordinator(
            dnsmasq: dnsmasq,
            http: ChildProcessSupervisor(),
            smb: smb,
            leaseTimeToLive: coreConfiguration.leaseTimeoutSeconds
        )
        self.coordinator = coordinator
        let httpExecutable = try locateHTTPExecutable()
        let startConfiguration = BackendStartConfiguration(
            proxyDHCP: proxyConfiguration,
            httpProcess: ChildProcessConfiguration(
                executableURL: httpExecutable,
                arguments: [
                    "--serve", "--root", libraryRoot.path,
                    "--host", payload.address,
                    "--port", "\(payload.httpPort)",
                    "--max-connections", "64",
                    "--run-as-user", "\(unprivilegedUser.pw_uid)",
                    "--run-as-group", "\(unprivilegedGroup.gr_gid)"
                ],
                ownershipLedgerURL: stateRoot.appendingPathComponent("http-process.json")
            ),
            ownerPID: client.processIdentifier
        )
        let lease = try await coordinator.start(startConfiguration)
        self.coordinator = coordinator
        self.serviceConfiguration = coreConfiguration
        self.lease = lease
        self.owner = client
        revision &+= 1
        } catch {
            let startupError = error
            if lease == nil {
                if let failedCoordinator = coordinator {
                    do {
                        try await failedCoordinator.shutdown(maximumAttempts: 3)
                    } catch let cleanupError {
                        owner = client
                        cleanupBlocked = true
                        throw ServiceError.commandFailed(
                            executable: "PXE Studio service startup",
                            status: -1,
                            message: "Startup failed: \(startupError.localizedDescription). Cleanup failed: \(cleanupError.localizedDescription)"
                        )
                    }
                }
                owner = previousOwner
                coordinator = nil
                serviceConfiguration = nil
                cleanupBlocked = false
            }
            throw startupError
        }
    }

    private func stop(client: DaemonXPCClientIdentity) async throws {
        try await acquireMutation(.stopping, control: true)
        defer { releaseMutation() }
        guard let owner, owner == client, let coordinator, let lease else {
            if self.owner == nil { return }
            throw ServiceError.leaseRejected
        }
        try await coordinator.stop(leaseID: lease.id)
        self.lease = nil
        self.owner = nil
        revision &+= 1
    }

    private func heartbeat(claimedPID: Int32, client: DaemonXPCClientIdentity) async throws {
        guard claimedPID == client.processIdentifier,
              owner == client,
              let coordinator,
              let lease else { throw ServiceError.leaseRejected }
        self.lease = try await coordinator.heartbeat(leaseID: lease.id, ownerPID: client.processIdentifier)
    }

    private func authorizeLibraryMutation(_ client: DaemonXPCClientIdentity) throws {
        if let owner, owner != client { throw ServiceError.leaseRejected }
    }

    private func preflightImageRemoval(
        _ request: PXECore.ImageRemovalPreflightRequest,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.ImageRemovalPreflight {
        try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .removeImage,
            target: "image-preflight:\(request.imageID.uuidString)",
            client: client
        )
        guard let library = try existingManagedLibrary() else {
            throw ServiceError.invalidConfiguration("The managed library does not exist.")
        }
        // Removal preflight must report an invalid durable publication state
        // instead of issuing a confirmation token that execution will reject.
        _ = try await reconcileLibraryOperationsIfRequired(library)
        return try await library.preflightRemoval(
            request,
            activeWorkCount: await authoritativeActiveWorkCount()
        )
    }

    private func executeImageRemoval(
        _ request: PXECore.ImageRemovalExecutionRequest,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.ImageRemovalAuditResult {
        try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .removeImage,
            target: "image-removal-confirmation:\(request.confirmationToken.uuidString)",
            client: client
        )
        try await acquireMutation(.removing)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        guard let library = try existingManagedLibrary() else {
            throw ServiceError.invalidConfiguration("The managed library does not exist.")
        }
        let publicationRequired = try await publicationContext(for: library) != nil
        if publicationRequired {
            _ = try await reconcileLibraryOperationsIfRequired(library)
        }
        let result = try await library.executeRemoval(
            confirmationToken: request.confirmationToken,
            operationID: operationID,
            activeWorkCount: await authoritativeActiveWorkCount(),
            publicationRequired: publicationRequired
        )
        if publicationRequired {
            _ = try? await reconcileLibraryOperationsIfRequired(library)
        }
        let operation = await library.operationRecord(operationID)
        revision &+= 1
        return PXECore.ImageRemovalAuditResult(
            operationID: result.operationID,
            imageID: result.imageID,
            removedTargets: result.removedTargets,
            catalogRevision: operation?.catalogRevision ?? result.catalogRevision,
            cleanupPending: operation?.stage != .complete,
            message: operation?.stage == .complete
                ? "The exact confirmed removal targets were committed and cleanup completed."
                : "Catalog removal committed; publication or exact-target cleanup remains pending and will be retried."
        )
    }

    private func librarySourceListing(
        _ request: PXECore.LibrarySourceListingRequest
    ) async throws -> PXECore.LibrarySourceListing {
        guard let library = try existingManagedLibrary() else {
            return PXECore.LibrarySourceListing(sources: [], images: [])
        }
        let sources = try await library.librarySources()
        let filteredSources = request.sourceID.map { id in sources.filter { $0.id == id } } ?? sources
        let images = try await library.discoveredLibraryImages(
            sourceID: request.sourceID,
            limit: max(1, min(request.imageLimit, PXECore.LibrarySourceScanResult.maximumImages))
        )
        return PXECore.LibrarySourceListing(sources: filteredSources, images: images)
    }

    private func upsertLibrarySource(
        _ source: PXECore.LibrarySource,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws {
        try source.validateForPersistence()
        try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .changeLibraryConfiguration,
            target: "library-source:\(source.id.uuidString)",
            client: client
        )
        try await acquireMutation(.configuringLibrary)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        try await ensureManagedLibrary().upsertLibrarySource(source)
        revision &+= 1
    }

    private func removeLibrarySource(
        _ sourceID: UUID,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws {
        try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .changeLibraryConfiguration,
            target: "library-source-removal:\(sourceID.uuidString)",
            client: client
        )
        try await acquireMutation(.configuringLibrary)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        guard let library = try existingManagedLibrary() else { return }
        _ = try await library.removeLibrarySource(id: sourceID)
        revision &+= 1
    }

    private func commitLibrarySourceScan(
        _ result: PXECore.LibrarySourceScanResult,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws {
        try result.validateForPersistence()
        try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .changeLibraryConfiguration,
            target: "library-source-scan:\(result.sourceID.uuidString)",
            client: client
        )
        try await acquireMutation(.configuringLibrary)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        guard let library = try existingManagedLibrary() else {
            throw ServiceError.invalidConfiguration("The managed library does not exist.")
        }
        try await library.commitLibrarySourceScan(result)
        revision &+= 1
    }

    private func authoritativeActiveWorkCount() async -> Int {
        let imports = importJobs.values.filter { $0.state == .running || $0.state == .queued }.count
        guard let backend = await coordinator?.snapshot() else { return imports }
        // Until HTTP/TFTP per-image telemetry exists, an online data plane is a
        // conservative active-work blocker for destructive catalog operations.
        let unknownOnlineTransfers = backend.state == .running ? 1 : 0
        return imports + backend.activeSMBShares.count + unknownOnlineTransfers
    }

    private func runDiagnostics(_ proposed: DaemonDiagnosticPayload) async throws {
        if let interface = proposed.selectedInterface {
            let interfacePattern = /^[A-Za-z0-9][A-Za-z0-9_.-]{0,31}$/
            guard interface.wholeMatch(of: interfacePattern) != nil else {
                throw ServiceError.invalidConfiguration("The proposed diagnostic interface name is invalid.")
            }
        }
        if let address = proposed.address { _ = try PXECore.IPv4Address(address) }
        guard (1...65_535).contains(proposed.httpPort) else {
            throw ServiceError.invalidConfiguration("The proposed diagnostic HTTP port is invalid.")
        }
        let dnsmasqURL: URL
        do {
            dnsmasqURL = try await BundledComponentLocator(thirdPartyRoot: thirdPartyRoot).locateAndValidate().dnsmasq
        } catch {
            dnsmasqURL = baseRoot.appendingPathComponent("Unavailable/dnsmasq")
        }
        let reports = await diagnosticEngine.run(DiagnosticConfiguration(
            selectedInterface: proposed.selectedInterface,
            requiredPorts: [.udp(67), .udp(69), .udp(4011), .tcp(proposed.httpPort)],
            dnsmasqExecutable: dnsmasqURL,
            libraryRoot: library?.root
        ))
        diagnosticReports = [mapDiagnostics(reports)]
        revision &+= 1
    }

    private func refreshExpiredSession() async {
        guard let coordinator else { return }
        let snapshot = await coordinator.snapshot()
        if (snapshot.state == .idle || (snapshot.state == .failed && snapshot.lease == nil)), lease != nil {
            lease = nil
            owner = nil
            revision &+= 1
        }
        if snapshot.state == .idle, cleanupBlocked {
            cleanupBlocked = false
            lease = nil
            owner = nil
            revision &+= 1
        }
    }

    private func ensureManagedLibrary() throws -> ManagedLibrary {
        if let library { return library }
        let libraryRoot = baseRoot.appendingPathComponent("Library", isDirectory: true)
        try createManagedDirectory(baseRoot)
        try createManagedDirectory(libraryRoot)
        let library = try ManagedLibrary(root: libraryRoot)
        self.library = library
        return library
    }

    @discardableResult
    private func reconcileLibraryOperationsIfRequired(
        _ library: ManagedLibrary
    ) async throws -> [LibraryOperationRecord] {
        guard let context = try await publicationContext(for: library) else {
            return await library.operationRecords(includeTerminal: false)
        }
        let libraryRoot = library.root
        let remaining = try await library.reconcileOperations(publish: { catalog, record in
            try await Self.publishOperation(
                publisher: context.publisher,
                catalog: catalog,
                operationID: record.id,
                serverAddress: context.serverAddress,
                httpPort: context.httpPort,
                libraryRoot: libraryRoot
            )
        })
        return remaining
    }

    private func publicationContext(for library: ManagedLibrary) async throws -> PublicationContext? {
        let libraryRoot = library.root
        let configuredContext: PublicationContext? = {
            guard let publisher, let configuration = serviceConfiguration else { return nil }
            return PublicationContext(
                publisher: publisher,
                serverAddress: configuration.serverAddress.rawValue,
                httpPort: configuration.httpPort
            )
        }()
        let durablePublisher = configuredContext?.publisher ?? BootScriptPublisher(libraryRoot: libraryRoot)
        guard let active = try await durablePublisher.validatedActivePublication() else {
            return configuredContext
        }
        if let configuredContext {
            let configuredEndpoint = try PXECore.HTTPServerEndpoint(
                address: PXECore.IPv4Address(configuredContext.serverAddress),
                port: configuredContext.httpPort
            )
            guard active.endpoint == configuredEndpoint else {
                throw ServiceError.invalidConfiguration(
                    "The durable Active boot endpoint does not match the running service configuration."
                )
            }
            return configuredContext
        }
        return PublicationContext(
            publisher: durablePublisher,
            serverAddress: active.endpoint.address.rawValue,
            httpPort: active.endpoint.port
        )
    }

    private nonisolated static func publishOperation(
        publisher: BootScriptPublisher,
        catalog: ImageCatalog,
        operationID: UUID,
        serverAddress: String,
        httpPort: Int,
        libraryRoot: URL
    ) async throws -> LibraryOperationPublicationReceipt {
        let publication = try await publisher.publish(
            catalog: catalog,
            serverAddress: serverAddress,
            httpPort: httpPort,
            operationID: operationID
        )
        guard publication.payloadsAreSelfContained else {
            throw ServiceError.invalidConfiguration(
                "The publisher did not prove that retained boot payloads are generation-local."
            )
        }
        try HTTPContentPermissionEnforcer.enforce(at: libraryRoot)
        return LibraryOperationPublicationReceipt(
            generationID: publication.generationID,
            previousGenerationID: publication.previousGenerationID,
            payloadsAreSelfContained: true
        )
    }

    private func encodedSnapshot(
        commandID: UUID,
        kind: DaemonXPCRequestKind
    ) async throws -> DaemonXPCResponse {
        DaemonXPCResponse(
            commandID: commandID,
            kind: kind,
            payload: try JSONEncoder().encode(try await snapshot())
        )
    }

    private func snapshot() async throws -> PXECore.ServiceSnapshot {
        let backend = await coordinator?.snapshot()
        let observedAt = Date()
        let catalog: ImageCatalog
        if let library = try existingManagedLibrary() {
            _ = try await reconcileLibraryOperationsIfRequired(library)
            catalog = try await library.catalogSnapshot()
        } else {
            catalog = ImageCatalog()
        }
        let images = try catalog.images.map(mapImage)
        let profiles = images.filter { $0.status == .ready }.map { image in
            PXECore.BootProfile(
                id: image.id,
                name: image.displayName,
                imageID: image.id,
                isEnabled: true,
                isDefault: image.id == images.first(where: { $0.status == .ready })?.id,
                allowedFirmware: image.supportedFirmware
            )
        }
        return PXECore.ServiceSnapshot(
            revision: revision &+ catalog.revision,
            state: mapState(backend?.state ?? .idle),
            configuration: serviceConfiguration,
            images: images,
            profiles: profiles,
            services: backend?.services ?? stoppedServiceComponents(observedAt: observedAt),
            sessions: .unavailable(
                observedAt: observedAt,
                reason: "Client sessions are unavailable until the authoritative Phase 3 event pipeline is implemented."
            ),
            importJobs: importJobOrder.compactMap { importJobs[$0] },
            diagnostics: diagnosticReports,
            throughput: .unavailable(
                observedAt: observedAt,
                reason: "Transfer rates are unavailable until the authoritative Phase 3 event pipeline is implemented."
            ),
            activeTransferCount: activeTransferTelemetry(backend: backend, observedAt: observedAt),
            statusMessage: backend?.lastError,
            updatedAt: observedAt
        )
    }

    private func activeTransferTelemetry(
        backend: BackendServiceSnapshot?,
        observedAt: Date
    ) -> PXECore.TelemetryValue<Int> {
        if backend?.state == .idle, backend?.activeSMBShares.isEmpty != false {
            return .available(value: 0, observedAt: observedAt)
        }
        return .unavailable(
            observedAt: observedAt,
            reason: "Active transfer counts are unavailable while the Phase 3 event pipeline is not implemented."
        )
    }

    private func stoppedServiceComponents(observedAt: Date) -> [PXECore.ServiceComponentSnapshot] {
        PXECore.ServiceComponentKind.allCases.map { kind in
            PXECore.ServiceComponentSnapshot(
                kind: kind,
                lifecycle: .stopped,
                observedAt: observedAt,
                lastTransitionAt: initializedAt,
                healthEvidence: [PXECore.ServiceHealthEvidence(
                    kind: .notObserved,
                    summary: "The daemon owns no supervisor for this service in the current stopped state.",
                    observedAt: observedAt
                )]
            )
        }
    }

    private func mapImage(_ image: ManagedBootImage) throws -> PXECore.BootImage {
        let family: PXECore.OperatingSystemFamily = switch image.classification.family {
        case .ubuntu: .ubuntu
        case .debian: .debian
        case .fedora: .fedora
        case .archLinux: .archLinux
        case .windows10, .windows11: .windows
        case .unknown: .unknown
        }
        let architecture: PXECore.MachineArchitecture = switch image.classification.architecture {
        case .x86_64: .x86_64
        case .arm64: .arm64
        case .unknown: .unknown
        }
        let status: PXECore.BootImageStatus = switch image.state {
        case .importing: .importing
        case .ready: .ready
        case .actionRequired: .actionRequired
        case .unsupported: .unsupported
        case .failed: .failed
        }
        let firmware = Set(image.classification.supportedFirmware.compactMap { value -> PXECore.FirmwareMode? in
            switch value {
            case .bios: .legacyBIOS
            case .uefiX64: .uefiX64
            case .secureBootX64: nil
            }
        }).sorted { $0.rawValue < $1.rawValue }
        let assets = try image.classification.requiredRelativePaths.map { path in
            let integrity = image.extractedAssetIntegrity?.first(where: { $0.relativePath == path })
            return PXECore.BootAsset(
                kind: assetKind(path),
                relativePath: try PXECore.ManagedRelativePath("Assets/\(image.id.uuidString)/\(path)"),
                byteCount: integrity?.byteCount,
                sha256: integrity?.sha256
            )
        }
        return PXECore.BootImage(
            id: image.id,
            displayName: image.classification.displayName,
            sourceFilename: image.originalFilename,
            sha256: image.sha256,
            byteCount: image.byteCount,
            importedAt: image.importedAt,
            updatedAt: image.importedAt,
            operatingSystem: PXECore.OperatingSystemDescriptor(
                family: family,
                name: image.classification.displayName,
                release: image.classification.version,
                edition: image.classification.family == .windows11 ? "Windows 11" : image.classification.family == .windows10 ? "Windows 10" : nil,
                architecture: architecture
            ),
            recipeID: image.classification.recipeID,
            status: status,
            statusMessage: image.statusMessage,
            relativeISOPath: try PXECore.ManagedRelativePath("Images/\(image.storedFilename)"),
            assets: assets,
            supportedFirmware: firmware,
            secureBootPolicy: .unsupported
        )
    }

    private func assetKind(_ path: String) -> PXECore.BootAssetKind {
        let lower = path.lowercased()
        if lower.contains("vmlinuz") { return .kernel }
        if lower.contains("initrd") { return .initrd }
        if lower.hasSuffix("boot.wim") { return .windowsBootWIM }
        if lower.hasSuffix("boot.sdi") { return .windowsBootSDI }
        if lower.hasSuffix("bcd") { return .windowsBCD }
        return .other
    }

    private func mapDiagnostics(_ reports: [BackendDiagnostic]) -> PXECore.DiagnosticReport {
        let findings = reports.map { report in
            let severity: PXECore.DiagnosticSeverity = switch report.severity {
            case .information: .information
            case .warning: .warning
            case .error: .error
            }
            return PXECore.DiagnosticFinding(
                id: report.id,
                severity: severity,
                title: report.title,
                detail: report.detail,
                remediation: report.remediation
            )
        }
        let status: PXECore.DiagnosticStatus = reports.contains(where: { $0.severity == .error })
            ? .failed
            : reports.contains(where: { $0.severity == .warning }) ? .warning : .passed
        return PXECore.DiagnosticReport(
            kind: .fullPreflight,
            status: status,
            summary: "\(reports.count) preflight checks completed.",
            findings: findings
        )
    }

    private func mapState(_ state: ServiceRunState) -> PXECore.ServiceState {
        switch state {
        case .idle: .stopped
        case .starting: .starting
        case .running: .running
        case .stopping: .stopping
        case .failed: .failed
        }
    }

    private func locateHTTPExecutable() throws -> URL {
        if let httpExecutableOverride { return httpExecutableOverride }
        let sibling = URL(fileURLWithPath: CommandLine.arguments[0])
            .deletingLastPathComponent().appendingPathComponent("PXEHTTPServer")
        guard FileManager.default.isExecutableFile(atPath: sibling.path) else {
            throw ServiceError.invalidConfiguration("The bundled HTTP helper is missing.")
        }
        return sibling
    }

    private func cleanUpOrphanedProcesses() async throws {
        let stateRoot = baseRoot.appendingPathComponent("State", isDirectory: true)
        let dnsmasqLedger = stateRoot.appendingPathComponent("dnsmasq-process.json")
        if FileManager.default.fileExists(atPath: dnsmasqLedger.path) {
            let components = try await BundledComponentLocator(thirdPartyRoot: thirdPartyRoot).locateAndValidate()
            try await OwnedProcessLedger.cleanOrphan(
                at: dnsmasqLedger,
                expectedRole: "dnsmasq",
                expectedExecutable: components.dnsmasq
            )
        }
        let httpLedger = stateRoot.appendingPathComponent("http-process.json")
        if FileManager.default.fileExists(atPath: httpLedger.path) {
            try await OwnedProcessLedger.cleanOrphan(
                at: httpLedger,
                expectedRole: "http",
                expectedExecutable: try locateHTTPExecutable()
            )
        }
    }

    private func createManagedDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    private func enforceReadOnlyHTTPContent(at root: URL) throws {
        try HTTPContentPermissionEnforcer.enforce(at: root)
    }

    private func admit(_ request: DaemonXPCRequest, client: DaemonXPCClientIdentity) async -> CommandAdmission {
        let key = CommandKey(
            processIdentifier: client.processIdentifier,
            effectiveUserIdentifier: client.effectiveUserIdentifier,
            commandID: request.commandID
        )
        let fingerprint = CommandFingerprint(
            protocolVersion: request.protocolVersion,
            kind: request.kind.rawValue,
            payload: request.payload
        )
        if let cached = responseCache[key] {
            guard cached.fingerprint == fingerprint else {
                return .respond(DaemonXPCResponse(
                    commandID: request.commandID,
                    kind: request.kind,
                    errorMessage: "The command ID was already used for a different request."
                ))
            }
            return .respond(cached.response)
        }
        if var pending = pendingCommands[key] {
            guard pending.fingerprint == fingerprint else {
                return .respond(DaemonXPCResponse(
                    commandID: request.commandID,
                    kind: request.kind,
                    errorMessage: "The command ID is already in flight for a different request."
                ))
            }
            guard pending.waiters.count < Self.maximumDuplicateWaiters else {
                return .respond(busyResponse(commandID: request.commandID, kind: request.kind))
            }
            let response = await withCheckedContinuation { continuation in
                pending.waiters.append(continuation)
                pendingCommands[key] = pending
            }
            return .respond(response)
        }
        let isControl = request.kind == .snapshot || request.kind == .listLibrarySources ||
            request.kind == .stop || request.kind == .heartbeat
        let clientPending = pendingCommands.keys.filter {
            $0.processIdentifier == client.processIdentifier &&
            $0.effectiveUserIdentifier == client.effectiveUserIdentifier
        }.count
        let globalLimit = isControl
            ? Self.maximumPendingCommandsWithControl
            : Self.maximumPendingCommands
        let clientLimit = isControl
            ? Self.maximumPendingPerClient
            : Self.maximumPendingGeneralPerClient
        guard pendingCommands.count < globalLimit, clientPending < clientLimit else {
            return .respond(busyResponse(commandID: request.commandID, kind: request.kind))
        }
        pendingCommands[key] = PendingCommand(fingerprint: fingerprint, waiters: [])
        return .execute(key, fingerprint)
    }

    private func finishCommand(
        _ response: DaemonXPCResponse,
        key: CommandKey,
        fingerprint: CommandFingerprint
    ) {
        let waiters = pendingCommands.removeValue(forKey: key)?.waiters ?? []
        responseCache[key] = CachedCommandResponse(fingerprint: fingerprint, response: response)
        responseOrder.append(key)
        if responseOrder.count > 256 {
            for expired in responseOrder.prefix(responseOrder.count - 256) { responseCache.removeValue(forKey: expired) }
            responseOrder.removeFirst(responseOrder.count - 256)
        }
        for waiter in waiters { waiter.resume(returning: response) }
    }

    private func existingManagedLibrary() throws -> ManagedLibrary? {
        if let library { return library }
        let libraryRoot = baseRoot.appendingPathComponent("Library", isDirectory: true)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: libraryRoot.path, isDirectory: &isDirectory),
              isDirectory.boolValue else { return nil }
        let library = try ManagedLibrary(root: libraryRoot)
        self.library = library
        return library
    }

    private func ensureManagementPolicy() -> ManagementOwnerPolicy {
        if let managementPolicy { return managementPolicy }
        let policy = ManagementOwnerPolicy(store: ManagementPolicyStore(
            databaseURL: baseRoot.appendingPathComponent("State/management.sqlite3")
        ))
        managementPolicy = policy
        return policy
    }

    private func acquireMutation(_ phase: MutationPhase, control: Bool = false) async throws {
        try Task.checkCancellation()
        while mutationPhase != nil {
            guard control || mutationWaiters.count < Self.maximumMutationWaiters else {
                throw ServiceError.busy(retryAfterMilliseconds: 250)
            }
            await withCheckedContinuation { continuation in
                mutationWaiters.append(continuation)
            }
            try Task.checkCancellation()
        }
        mutationPhase = phase
    }

    private func busyResponse(commandID: UUID, kind: DaemonXPCRequestKind) -> DaemonXPCResponse {
        DaemonXPCResponse(
            commandID: commandID,
            kind: kind,
            errorMessage: ServiceError.busy(retryAfterMilliseconds: 250).localizedDescription
        )
    }

    private func releaseMutation() {
        mutationPhase = nil
        let waiters = mutationWaiters
        mutationWaiters.removeAll(keepingCapacity: true)
        for waiter in waiters { waiter.resume() }
    }

    private func updateImportJob(_ id: UUID, progress: ImportProgress) {
        guard var job = importJobs[id], job.state == .running else { return }
        job.phase = switch progress.phase {
        case .validating: .validating
        case .copying: .copying
        case .inspecting: .inspecting
        case .cataloging: .generatingScripts
        case .complete: .complete
        }
        job.bytesCopied = progress.bytesCopied
        job.totalBytes = progress.totalBytes > 0 ? progress.totalBytes : job.totalBytes
        if progress.totalBytes > 0 {
            job.progress = min(max(Double(progress.bytesCopied) / Double(progress.totalBytes), 0), 1)
        }
        importJobs[id] = job
        revision &+= 1
    }

    private func trimImportJobs() {
        guard importJobOrder.count > 64 else { return }
        let removable = importJobOrder.filter {
            guard let job = importJobs[$0] else { return true }
            return job.state != .running && job.state != .queued
        }
        for id in removable.prefix(importJobOrder.count - 64) {
            importJobs.removeValue(forKey: id)
            importJobOrder.removeAll { $0 == id }
        }
    }
}

/// Applies the HTTP worker's read-only permission policy without mutating the
/// immutable boot generations or following the Active/Previous symlinks.
enum HTTPContentPermissionEnforcer {
    static func enforce(at root: URL) throws {
        for name in ["Images", "Assets"] {
            let url = root.appendingPathComponent(name, isDirectory: true)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let enumerator = FileManager.default.enumerator(
                at: url,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            while let child = enumerator?.nextObject() as? URL {
                let isDirectory = (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                try FileManager.default.setAttributes(
                    [.posixPermissions: isDirectory ? 0o755 : 0o644],
                    ofItemAtPath: child.path
                )
            }
        }

        // BootScriptPublisher owns everything beneath Boot. Its 0444/0555
        // generation seal and atomic pointers are security invariants, not
        // permissions for this broad content pass to normalize.
        let bootRoot = root.appendingPathComponent(BootPublicationStore.bootDirectoryName, isDirectory: true)
        guard FileManager.default.fileExists(atPath: bootRoot.path) else { return }
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bootRoot.path)
    }
}
