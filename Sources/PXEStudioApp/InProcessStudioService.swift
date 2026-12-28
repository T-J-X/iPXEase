import Darwin
import Foundation
import CryptoKit
import PXECore
import PXEServiceKit

struct InProcessCompositeLifecycleError: LocalizedError {
    let operation: String
    let primaryFailure: String?
    let cleanupFailures: [String]

    var errorDescription: String? {
        let cleanup = cleanupFailures.joined(separator: "; ")
        if let primaryFailure {
            return "\(operation) failed: \(primaryFailure) Cleanup could not be confirmed: \(cleanup)"
        }
        return "\(operation) could not be confirmed: \(cleanup)"
    }
}

enum InProcessDataRootInitializationError: LocalizedError {
    case targetConflict
    case targetInspectionFailed(Int32)
    case migratedTargetUnavailable

    var errorDescription: String? {
        switch self {
        case .targetConflict:
            "The user data root already exists without recognized durable IPXease state. IPXease will not merge or initialize over it."
        case .targetInspectionFailed(let code):
            "The user data root could not be inspected safely (errno \(code))."
        case .migratedTargetUnavailable:
            "The privileged runner reported a completed migration, but the migrated user data root is unavailable."
        }
    }
}

/// Verifies the sealed payload, declared ABI, tokenizer, and framing vectors
/// without constructing a generation engine or loading Core ML. Availability
/// here authorizes a lazy classification attempt; the first such attempt
/// still validates the loaded model and falls back if execution is incompatible.
actor InProcessGemmaModelReadinessProbe {
    typealias PayloadProvider = @Sendable () throws -> GemmaModelPayload?
    private let payloadProvider: PayloadProvider
    private var successfulResult: GemmaAssistanceModelProbeResult?

    init(locator: GemmaModelLocator) {
        payloadProvider = { try locator.locate() }
    }

    init(payloadProvider: @escaping PayloadProvider) {
        self.payloadProvider = payloadProvider
    }

    func result() -> GemmaAssistanceModelProbeResult {
        do {
            try Task.checkCancellation()
            if let successfulResult { return successfulResult }
            guard let payload = try payloadProvider() else { return .unavailable() }
            try Task.checkCancellation()
            let result = GemmaAssistanceModelProbeResult.available(
                modelIdentity: payload.identity.compositeSHA256
            )
            successfulResult = result
            return result
        } catch is CancellationError {
            return .unknown()
        } catch {
            return .incompatible()
        }
    }
}

/// Explicit executable qualification probe; ordinary production status and
/// preference synchronization use the payload-readiness probe above instead.
/// Executes one bounded prediction against the hash-verified bundled model.
/// Only a successful compatibility result is cached. The generation engine is
/// always unloaded and never retained by this probe.
actor InProcessGemmaModelCompatibilityProbe {
    typealias PayloadProvider = @Sendable () throws -> GemmaModelPayload?
    typealias EngineFactory = @Sendable (GemmaModelPayload) throws -> any GemmaGenerationEngine

    private struct ProbeOperation {
        let id: UUID
        let task: Task<GemmaAssistanceModelProbeResult, Never>
    }

    private let payloadProvider: PayloadProvider
    private let engineFactory: EngineFactory
    private var successfulResult: GemmaAssistanceModelProbeResult?
    private var operation: ProbeOperation?

    init(
        locator: GemmaModelLocator,
        engineFactory: @escaping EngineFactory = { payload in
            try CoreMLGemmaGenerationEngine(payload: payload)
        }
    ) {
        self.payloadProvider = { try locator.locate() }
        self.engineFactory = engineFactory
    }

    init(
        payloadProvider: @escaping PayloadProvider,
        engineFactory: @escaping EngineFactory
    ) {
        self.payloadProvider = payloadProvider
        self.engineFactory = engineFactory
    }

    func result() async -> GemmaAssistanceModelProbeResult {
        if let successfulResult { return successfulResult }

        let current: ProbeOperation
        if let operation {
            current = operation
        } else {
            let id = UUID()
            let payloadProvider = self.payloadProvider
            let engineFactory = self.engineFactory
            current = ProbeOperation(
                id: id,
                task: Task {
                    await Self.executeProbe(
                        payloadProvider: payloadProvider,
                        engineFactory: engineFactory
                    )
                }
            )
            operation = current
        }

        let result = await withTaskCancellationHandler {
            await current.task.value
        } onCancel: {
            current.task.cancel()
        }
        if operation?.id == current.id {
            operation = nil
            if result.availability == .available {
                successfulResult = result
            }
        }
        return result
    }

    private static func executeProbe(
        payloadProvider: PayloadProvider,
        engineFactory: EngineFactory
    ) async -> GemmaAssistanceModelProbeResult {
        do {
            try Task.checkCancellation()
            guard let payload = try payloadProvider() else {
                return .unavailable()
            }
            let engine = try engineFactory(payload)
            do {
                try Task.checkCancellation()
                _ = try await engine.generate(
                    prompt: compatibilityPrompt,
                    maxNewTokens: 1
                )
            } catch {
                await engine.unload()
                if error is CancellationError {
                    return .unknown()
                }
                return .incompatible()
            }
            await engine.unload()
            do {
                try Task.checkCancellation()
                return .available(modelIdentity: payload.identity.compositeSHA256)
            } catch {
                return .unknown()
            }
        } catch is CancellationError {
            return .unknown()
        } catch {
            return .incompatible()
        }
    }

    /// A deterministic, non-secret input that exercises the landed tokenizer,
    /// prompt framing, Core ML feature contract, prediction, and logits shape.
    private static let compatibilityPrompt = GemmaEvidencePrompt.makePrompt(
        for: ISOEvidenceBundle(
            filename: "compatibility-probe.iso",
            volumeLabel: "PXEASE_COMPATIBILITY",
            iso9660: true,
            elTorito: .init(bios: false, uefi: true),
            efiFiles: [],
            interestingFiles: [:],
            observedStrings: []
        )
    )
}

/// Coordinates the local control-plane runtime and privileged runner without
/// short-circuiting the second cleanup lane when the first one fails.
@MainActor
enum InProcessCompositeLifecycle {
    static func start(
        operation: () async throws -> StudioSnapshot,
        localRollback: () async throws -> PXECore.ServiceSnapshot,
        runnerRollback: () async throws -> StudioSnapshot
    ) async throws -> StudioSnapshot {
        do {
            return try await operation()
        } catch {
            let primaryFailure = error
            let cleanup = await attemptStops(
                localStop: localRollback,
                runnerStop: runnerRollback
            )
            guard !cleanup.failures.isEmpty else { throw primaryFailure }
            throw InProcessCompositeLifecycleError(
                operation: "Start",
                primaryFailure: primaryFailure.localizedDescription,
                cleanupFailures: cleanup.failures
            )
        }
    }

    static func stop(
        operation: String,
        localStop: () async throws -> PXECore.ServiceSnapshot,
        runnerStop: () async throws -> StudioSnapshot
    ) async throws -> (local: PXECore.ServiceSnapshot, runner: StudioSnapshot) {
        let result = await attemptStops(localStop: localStop, runnerStop: runnerStop)
        guard result.failures.isEmpty,
              let local = result.local,
              let runner = result.runner else {
            throw InProcessCompositeLifecycleError(
                operation: operation,
                primaryFailure: nil,
                cleanupFailures: result.failures
            )
        }
        return (local, runner)
    }

    private static func attemptStops(
        localStop: () async throws -> PXECore.ServiceSnapshot,
        runnerStop: () async throws -> StudioSnapshot
    ) async -> (
        local: PXECore.ServiceSnapshot?,
        runner: StudioSnapshot?,
        failures: [String]
    ) {
        var local: PXECore.ServiceSnapshot?
        var runner: StudioSnapshot?
        var failures: [String] = []
        do {
            local = try await localStop()
        } catch {
            failures.append("local runtime Stop: \(error.localizedDescription)")
        }
        do {
            runner = try await runnerStop()
        } catch {
            failures.append("privileged runner Stop: \(error.localizedDescription)")
        }
        return (local, runner, failures)
    }
}

/// Owns the bounded capture lifetime across both service lanes. Cancellation
/// joins any already-running expiry cleanup before another run can start.
@MainActor
final class InProcessCaptureExpiry {
    private struct Operation {
        let id: UUID
        let task: Task<Void, Never>
    }

    private var operation: Operation?
    var isArmed: Bool { operation != nil }

    func arm(
        until deadline: ContinuousClock.Instant,
        expire: @escaping @MainActor () async -> Void
    ) throws {
        guard operation == nil else {
            throw ServiceError.invalidConfiguration("Stop the current hardware test before starting another server.")
        }
        let id = UUID()
        let task = Task { [weak self] in
            defer {
                if self?.operation?.id == id { self?.operation = nil }
            }
            do {
                try await ContinuousClock().sleep(until: deadline)
                try Task.checkCancellation()
            } catch { return }
            guard self?.operation?.id == id else { return }
            await expire()
        }
        operation = Operation(id: id, task: task)
    }

    func cancelAndJoin() async {
        guard let operation else { return }
        operation.task.cancel()
        await operation.task.value
        if self.operation?.id == operation.id { self.operation = nil }
    }
}

/// The application-owned in-process control plane. It hosts the runtime
/// directly in the app process over the transport-agnostic `executeInProcess`
/// entry. The user-level data plane also runs in-process; only the enumerated
/// privileged runner surface (including QEMU test clients, sealed mini-TFTP on
/// UDP 69, SMB session admission, and one-shot legacy migration) delegates to
/// the authenticated XPC runner.
///
/// The data root defaults to the user-owned `~/Library/Application Support/PXEase`
/// (override with `PXEASE_IN_PROCESS_ROOT` for testing). The app seeds itself as
/// the management owner of that root: with no privileged boundary, the app's own
/// local account is the authority by construction.
@MainActor
final class InProcessStudioService: StudioServiceFacade, StudioFolderReconciliationServicing {
    private static let environmentKey = "PXEASE_IN_PROCESS_ROOT"

    private struct MiniTFTPEvidenceRecord: Codable {
        var schemaVersion: Int
        var capturedAt: Date
        var payloadRoot: String
        var manifest: MiniTFTPPayloadManifest
        var receipt: MiniTFTPPayloadInstallResult
    }

    private enum PrivilegedRunnerObservation {
        case available(StudioSnapshot)
        case unavailable(String)

        // Local work and event replay can suspend after an authenticated
        // runner read. Recheck that read at the point of use.
        func checked(at now: Date) -> Self {
            guard case .available(let report) = self else { return self }
            let roles: Set<StudioServiceKind> = [.proxyDHCP, .tftp]
            let rows = report.services.filter { roles.contains($0.kind) }
            guard rows.count == roles.count, Set(rows.map(\.kind)) == roles else {
                return .unavailable("The runner did not report each service exactly once. Refresh status.")
            }
            guard report.connectionState == .available,
                  StudioEvidenceTime.isCurrent(report.generatedAt, at: now, lifetime: report.staleAfter),
                  rows.allSatisfy({ row in
                      guard row.observationAvailability == .available, let date = row.observedAt else { return false }
                      return StudioEvidenceTime.isCurrent(date, at: now, lifetime: report.staleAfter)
                  }) else {
                return .unavailable("Runner status could not be confirmed. Refresh status before continuing.")
            }
            if report.phase != .offline, rows.allSatisfy({ $0.lifecycle == .stopped }) {
                return .unavailable("The runner has not confirmed that it stopped. Retry Stop.")
            }
            return self
        }
    }

    private enum DataRootPreparationRequirement: Equatable {
        case existingState
        case migrationRequired
        case targetConflict
    }

    private struct InitializationOperation {
        let id: UUID
        let task: Task<Void, any Error>
    }

    private enum InitializationState {
        case idle
        case preparing(InitializationOperation)
        case ready
    }

    var managedLibraryURL: URL? { baseRoot.appendingPathComponent("Library", isDirectory: true) }
    var supportsManagedWindowsReinspection: Bool { true }

    private let baseRoot: URL
    private let runtime: DaemonServiceRuntime
    private let runner: any PrivilegedRunnerServicing
    private let gemmaAssistanceController: GemmaAssistanceController
    private let statusReads = StudioStatusReadOrder()
    private var snapshot = StudioSnapshot.empty
    private var throughputHistory: [StudioThroughputPoint] = []
    private let advisoryEventReplay = StudioEventReplay()
    private var gemmaAdvisoryHistoryReplay = StudioGemmaAdvisoryHistoryReplay()
    private var removalHistory = StudioRemovalWarningHistory()
    private var initializationState: InitializationState = .idle
    private var folderReconciler: LibrarySourceReconciler?
    private let captureExpiry = InProcessCaptureExpiry()

    init(
        baseRoot: URL? = nil,
        runner: any PrivilegedRunnerServicing = ProductionStudioService(
            snapshotEnrichmentMode: .runnerSurface
        ),
        gemmaAssistanceController: GemmaAssistanceController? = nil
    ) {
        self.baseRoot = baseRoot ?? Self.defaultBaseRoot()
        self.runner = runner
        let assistanceController = gemmaAssistanceController
            ?? Self.makeLocalGGUFProductionAssistanceController()
        self.gemmaAssistanceController = assistanceController
        // The HTTP helper lives beside the daemon in the app bundle's
        // LaunchServices directory; the in-process lane must resolve it
        // explicitly (the daemon-lane sibling heuristic does not apply).
        let bundledHTTPHelper = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Library/LaunchServices/PXEHTTPServer")
        let bundledThirdPartyRoot = Bundle.main.resourceURL?
            .appendingPathComponent("ThirdParty", isDirectory: true)
        let windowsSMBAdmissionProvider = PrivilegedWindowsSMBSessionAdmissionProvider()
        let providerRoot = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/PXEase/State/LocalTestProvider", isDirectory: true)
        let guardianURL = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/IPXeaseLocalTestSupervisor")
        let launcher = StudioLocalTestClientSession(provider: {
            guard let provider = try LocalTestClientProviderRegistration.readConfiguredProvider(
                configurationRoot: providerRoot, trustedGuardianURL: guardianURL) else {
                throw ServiceError.invalidConfiguration("Set up QEMU and firmware from Overview → Local test client → Set Up Provider.")
            }
            return provider
        }, bridge: StudioLocalTestClientBridge(
            prepare: { try await runner.prepareLocalTestClientBridge($0) },
            register: { try await runner.registerLocalTestClientBridge($0) },
            revoke: { try await runner.revokeLocalTestClientBridge($0) },
            status: { try await runner.localTestClientBridgeStatus($0) }
        ), resourcesRoot: LocalTestClientResources.defaultBaseRoot)
        self.runtime = DaemonServiceRuntime(
            baseRoot: self.baseRoot,
            thirdPartyRoot: bundledThirdPartyRoot,
            httpExecutableURL: FileManager.default.isExecutableFile(
                atPath: bundledHTTPHelper.path
            ) ? bundledHTTPHelper : nil,
            // One controller gates ISO/source-evidence enrichment. The legacy
            // failureInsightSource parameter is only a model-not-invoked audit
            // signal; Pass 09 never sends client-session evidence to Gemma.
            // The runner/daemon composition receives neither authority.
            failureInsightSource: assistanceController,
            gemmaClassifier: assistanceController,
            windowsSMBAdmissionProvider: windowsSMBAdmissionProvider,
            localTestClientLauncher: launcher,
            includesWindowsEditionBoundaries: true
        )
    }

    /// Retained composition for historical Core ML regression coverage. Current
    /// application bundles carry the local GGUF provider selected at launch.
    static func makeProductionGemmaAssistanceController(
        bundle: Bundle = .main,
        readinessProbe: InProcessGemmaModelReadinessProbe? = nil,
        classifier: (any GemmaEvidenceClassifying)? = nil
    ) -> GemmaAssistanceController {
        let locator = GemmaModelLocator(bundle: bundle)
        let classifier = classifier ?? CoreMLGemmaEvidenceClassifier(locator: locator)
        let readinessProbe = readinessProbe ?? InProcessGemmaModelReadinessProbe(locator: locator)
        return GemmaAssistanceController(
            classifier: classifier,
            modelProbe: { await readinessProbe.result() }
        )
    }

    /// Passive composition: the model is verified and loaded only after an
    /// explicit operator request, using the same locator for both stages.
    static func makeLocalGGUFProductionAssistanceController(
        readinessProbe: InProcessLocalGGUFModelReadinessProbe? = nil,
        classifier: (any GemmaEvidenceClassifying)? = nil
    ) -> GemmaAssistanceController {
        let locator = LocalGGUFModelLocator()
        let classifier = classifier ?? LocalGGUFEvidenceClassifier(locator: locator)
        let readinessProbe = readinessProbe ?? InProcessLocalGGUFModelReadinessProbe(locator: locator)
        return GemmaAssistanceController(
            classifier: classifier,
            modelProbe: { await readinessProbe.result() }
        )
    }

    static func defaultBaseRoot() -> URL {
        if let override = ProcessInfo.processInfo.environment[environmentKey],
           !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/PXEase", isDirectory: true)
    }

    var modeDescription: String { "In-process control plane · privileged data-plane runner" }
    var initialSnapshot: StudioSnapshot { snapshot }
    var requiresEnabledHelper: Bool { false }
    var requiresEnabledRunner: Bool { true }
    var supportsProfileEditing: Bool { true }

    // MARK: - In-process transport

    static func shouldAttemptDataRootMigration(
        at baseRoot: URL
    ) -> Bool {
        (try? dataRootPreparationRequirement(at: baseRoot)) == .migrationRequired
    }

    private static func dataRootPreparationRequirement(
        at baseRoot: URL,
        fileManager: FileManager = .default
    ) throws -> DataRootPreparationRequirement {
        var metadata = stat()
        guard lstat(baseRoot.path, &metadata) == 0 else {
            let code = errno
            if code == ENOENT { return .migrationRequired }
            throw InProcessDataRootInitializationError.targetInspectionFailed(code)
        }
        guard metadata.st_mode & S_IFMT == S_IFDIR else {
            return .targetConflict
        }
        let durableState = [
            baseRoot.appendingPathComponent("Library/catalog.sqlite3"),
            baseRoot.appendingPathComponent("State/management.sqlite3"),
            baseRoot.appendingPathComponent("State/service-events.sqlite3"),
            baseRoot.appendingPathComponent("State/data-root-migration.json"),
            // Build 96 and earlier incorrectly treated this legacy target path
            // as current. Its presence still means the target is not empty and
            // must not be merged into automatically.
            baseRoot.appendingPathComponent("catalog.sqlite3"),
        ]
        return durableState.contains {
            fileManager.fileExists(atPath: $0.path)
        } ? .existingState : .targetConflict
    }

    private func ensureInitialized() async throws {
        switch initializationState {
        case .ready:
            return
        case .preparing(let operation):
            try await awaitInitialization(operation)
        case .idle:
            let operation = InitializationOperation(
                id: UUID(),
                task: Task { @MainActor [self] in
                    try await prepareDataRootAndSeedOwner()
                }
            )
            initializationState = .preparing(operation)
            try await awaitInitialization(operation)
        }
    }

    private func awaitInitialization(_ operation: InitializationOperation) async throws {
        do {
            try await operation.task.value
            if case .preparing(let current) = initializationState,
               current.id == operation.id {
                initializationState = .ready
            }
        } catch {
            if case .preparing(let current) = initializationState,
               current.id == operation.id {
                initializationState = .idle
            }
            throw error
        }
    }

    /// Migration and owner seeding are one retryable operation. An absent root
    /// may advance only after the runner returns a typed migrated/absent
    /// outcome; generic transport, validation, and cancellation failures leave
    /// initialization idle so a later command can retry.
    private func prepareDataRootAndSeedOwner() async throws {
        switch try Self.dataRootPreparationRequirement(at: baseRoot) {
        case .existingState:
            break
        case .targetConflict:
            throw InProcessDataRootInitializationError.targetConflict
        case .migrationRequired:
            switch try await runner.prepareDataRoot(at: baseRoot) {
            case .migrated:
                guard try Self.dataRootPreparationRequirement(at: baseRoot) == .existingState else {
                    throw InProcessDataRootInitializationError.migratedTargetUnavailable
                }
            case .legacyRootAbsent:
                guard try Self.dataRootPreparationRequirement(at: baseRoot) == .migrationRequired else {
                    throw InProcessDataRootInitializationError.targetConflict
                }
            }
        }

        let store = ManagementPolicyStore(
            databaseURL: baseRoot.appendingPathComponent("State/management.sqlite3")
        )
        guard try await store.loadOwner() == nil else { return }
        let uid = geteuid()
        let accountID = try SystemLocalAccountIdentityResolver().accountIdentifier(for: uid)
        try await store.insertInitialOwner(ManagementOwner(
            userIdentifier: uid,
            accountIdentifier: accountID,
            establishedAt: Date(),
            establishedByProcessIdentifier: ProcessInfo.processInfo.processIdentifier,
            authorizationKind: "in-process-local-owner"
        ))
    }

    private func execute(
        _ payload: DaemonXPCRequestPayload
    ) async throws -> DaemonXPCResponsePayload {
        try await ensureInitialized()
        let request = DaemonXPCRequest(
            commandID: UUID(),
            correlationID: UUID(),
            issuedAt: Date(),
            payload: payload
        )
        let response = try await runtime.executeInProcess(request)
        return try response.successPayload(for: request)
    }

    private func snapshotPayload(
        _ payload: DaemonXPCResponsePayload
    ) throws -> PXECore.ServiceSnapshot {
        switch payload {
        case .snapshot(let snapshot),
             .serverStarted(let snapshot),
             .serverStopped(let snapshot),
             .imageImported(let snapshot),
             .diagnosticsCompleted(let snapshot):
            return snapshot
        default:
            throw DaemonXPCContractError.kindMismatch
        }
    }

    // MARK: - Presentation

    private func adapt(
        _ backend: PXECore.ServiceSnapshot,
        runnerObservation: PrivilegedRunnerObservation,
        now: Date = Date()
    ) -> StudioSnapshot {
        let images = backend.images.map(StudioSnapshotPresentation.adaptImage)
        let imageNames = Dictionary(uniqueKeysWithValues: images.map { ($0.id, $0.name) })
        let profileNames = Dictionary(uniqueKeysWithValues: backend.profiles.map { ($0.id, $0.name) })
        let sessions = (backend.sessions.value ?? []).map {
            StudioSnapshotPresentation.adaptSession(
                $0,
                imageNames: imageNames,
                profileNames: profileNames,
                now: now
            )
        }
        let throughput: [StudioThroughputPoint]
        switch backend.throughput {
        case .available(let value, let observedAt):
            var points = throughputHistory.suffix(29).map { $0 }
            points.append(StudioThroughputPoint(
                date: observedAt,
                megabytesPerSecond: Double(value.bytesPerSecond) / 1_000_000
            ))
            throughput = points
        case .stale(let value, let observedAt):
            if throughputHistory.isEmpty {
                throughput = [StudioThroughputPoint(
                    date: observedAt,
                    megabytesPerSecond: Double(value.bytesPerSecond) / 1_000_000
                )]
            } else {
                throughput = throughputHistory
            }
        case .unavailable:
            throughput = []
        }
        let componentByKind = StudioServiceRows.components(backend.services)
        let presentation: (serverAddress: String, selectedInterface: String, interfaceLabel: String)
        if let configuration = backend.configuration {
            presentation = (
                configuration.serverAddress.rawValue,
                configuration.interfaceName,
                configuration.interfaceName
            )
        } else {
            presentation = ("Not configured", "—", "—")
        }
        let runnerObservation = runnerObservation.checked(at: now)
        let services = StudioServiceKind.allCases.map { kind in
            if kind == .proxyDHCP || kind == .tftp {
                switch runnerObservation {
                case .available(let runnerSnapshot):
                    if let runnerService = runnerSnapshot.services.first(where: { $0.kind == kind }) {
                        return runnerService
                    }
                    return Self.unavailableRunnerService(
                        kind: kind,
                        observedAt: now,
                        reason: "The privileged runner did not report this service."
                    )
                case .unavailable(let reason):
                    return Self.unavailableRunnerService(
                        kind: kind,
                        observedAt: now,
                        reason: reason
                    )
                }
            }
            guard let component = componentByKind[StudioSnapshotPresentation.coreKind(kind)] else {
                return StudioSnapshotPresentation.unavailableService(
                    kind: kind,
                    observedAt: backend.updatedAt
                )
            }
            return StudioSnapshotPresentation.adaptService(component, kind: kind)
        }
        var adapted = StudioSnapshot(
            connectionState: .available,
            serviceInstanceID: backend.instanceID,
            phase: Self.combinedPhase(backendState: backend.state, services: services),
            statusMessage: backend.statusMessage,
            serverAddress: presentation.serverAddress,
            selectedInterface: presentation.selectedInterface,
            interfaceLabel: presentation.interfaceLabel,
            images: images,
            profiles: backend.profiles.map {
                StudioSnapshotPresentation.adaptProfile($0, imageNames: imageNames)
            },
            activeBootMenu: backend.activeBootMenu,
            sessions: sessions,
            services: services,
            throughput: throughput,
            sessionTelemetryAvailability: StudioSnapshotPresentation.adaptAvailability(backend.sessions.availability),
            throughputTelemetryAvailability: StudioSnapshotPresentation.adaptAvailability(backend.throughput.availability),
            activeTransferTelemetryAvailability: StudioSnapshotPresentation.adaptAvailability(backend.activeTransferCount.availability),
            sessionTelemetryMessage: backend.sessions.unavailableReason,
            sessionTelemetryObservedAt: backend.sessions.observedAt,
            throughputTelemetryMessage: backend.throughput.unavailableReason,
            activeTransferTelemetryMessage: backend.activeTransferCount.unavailableReason,
            activity: activityEvents,
            diagnostics: StudioSnapshotPresentation.adaptDiagnostics(backend.diagnostics),
            importJobs: backend.importJobs,
            authoritativeActiveWorkCount: backend.activeTransferCount.value,
            libraryBytes: images.reduce(0) { $0 + $1.sizeBytes },
            revision: Int(clamping: backend.revision),
            generatedAt: backend.updatedAt,
            staleAfter: backend.staleAfter,
            connectionChangedAt: now
        )
        if !StudioEvidenceTime.isCurrent(backend.updatedAt, at: now, lifetime: backend.staleAfter) {
            adapted.markConnectionStale(at: now)
        }
        if case .unavailable(let reason) = runnerObservation {
            adapted.statusMessage = adapted.windowsRecoveryMessage.map { "\($0) \(reason)" } ?? reason
        }
        throughputHistory = throughput
        snapshot = adapted
        return adapted
    }

    private static func unavailableRunnerService(
        kind: StudioServiceKind,
        observedAt: Date,
        reason: String
    ) -> StudioServiceState {
        StudioServiceState(
            kind: kind,
            lifecycle: .unavailable,
            processIdentifier: nil,
            bindEndpoints: [],
            observedAt: observedAt,
            lastTransitionAt: nil,
            lastError: reason,
            activeGeneration: nil,
            healthEvidence: [PXECore.ServiceHealthEvidence(
                kind: .notObserved,
                summary: reason,
                observedAt: observedAt
            )],
            observationAvailability: .unavailable
        )
    }

    nonisolated static func combinedPhase(
        backendState: PXECore.ServiceState,
        services: [StudioServiceState]
    ) -> StudioServerPhase {
        switch backendState {
        case .stopped:
            return hasStoppedRunnerComponents(services) ? .offline : .degraded
        case .starting: return .starting
        case .stopping: return .stopping
        case .degraded, .failed: return .degraded
        case .running:
            let requiredKinds: Set<StudioServiceKind> = [.proxyDHCP, .tftp, .http]
            let required = services.filter { requiredKinds.contains($0.kind) }
            guard required.count == requiredKinds.count,
                  Set(required.map(\.kind)) == requiredKinds else { return .degraded }
            if required.allSatisfy(\.isHealthy) { return .online }
            if required.contains(where: {
                $0.observationAvailability != .available
                    || $0.lifecycle == .unavailable
                    || $0.lifecycle == .stopped
                    || $0.lifecycle == .failed
            }) {
                return .degraded
            }
            return .starting
        }
    }

    private func refresh() async throws -> StudioSnapshot {
        let runnerObservation = await runnerAfterCommand()
        let payload = try await execute(.snapshot(PXECore.SnapshotRequest()))
        return await adaptWithGemmaAdvisoryHistory(
            try snapshotPayload(payload),
            runnerObservation: runnerObservation
        )
    }

    private func adaptWithGemmaAdvisoryHistory(
        _ backend: PXECore.ServiceSnapshot,
        runnerObservation: PrivilegedRunnerObservation
    ) async -> StudioSnapshot {
        await refreshGemmaAdvisoryHistory()
        statusReads.retirePending()
        return adapt(backend, runnerObservation: runnerObservation)
    }

    private func refreshGemmaAdvisoryHistory() async {
        await synchronizeGemmaAdvisoryHistoryFailSoft { request in
            let payload = try await self.execute(.listServiceEvents(request))
            guard case .serviceEventsListed(let page) = payload else {
                throw DaemonXPCContractError.kindMismatch
            }
            return page
        }
    }

    /// Advisory replay has no lifecycle authority. Any unavailable or invalid
    /// page clears partial history and retries from a safe cursor later.
    func synchronizeGemmaAdvisoryHistoryFailSoft(
        fetchPage: @MainActor (
            PXECore.ServiceEventListingRequest
        ) async throws -> PXECore.ServiceEventPage
    ) async {
        try? await synchronizeGemmaAdvisoryHistory(
            resetOnFailure: { [self] in
                gemmaAdvisoryHistoryReplay.reset()
                snapshot.activity = activityEvents
            },
            fetchPage: fetchPage
        )
    }

    /// Replays only the in-process runtime's durable advisory events. The
    /// privileged runner is intentionally absent from this path.
    func synchronizeGemmaAdvisoryHistory(
        resetOnFailure: (@MainActor () -> Void)? = nil,
        fetchPage: @MainActor (
            PXECore.ServiceEventListingRequest
        ) async throws -> PXECore.ServiceEventPage
    ) async throws {
        try await advisoryEventReplay.synchronize(fetchPage: fetchPage, resetOnFailure: resetOnFailure) { page, request in
            try gemmaAdvisoryHistoryReplay.ingest(page, for: request)
            snapshot.activity = activityEvents
        }
    }

    // A committed command still owns its local result if the runner read
    // was interrupted. Only a passive observation may be discarded.
    private func runnerAfterCommand() async -> PrivilegedRunnerObservation {
        (try? await observeRunner { try await runner.refreshAfterCommand() })
            ?? .unavailable("Runner status changed. Refresh status before continuing.")
    }

    private func observeRunner(
        _ operation: () async throws -> StudioSnapshot
    ) async throws -> PrivilegedRunnerObservation {
        do {
            return .available(try await operation())
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return .unavailable(
                "Privileged runner observation is unavailable: \(error.localizedDescription)"
            )
        }
    }

    // MARK: - StudioServiceFacade

    func gemmaAssistancePolicyStatus() async throws -> PXECore.GemmaAssistanceStatus {
        try await gemmaAssistanceController.policyStatus()
    }

    func gemmaAssistanceStatus() async throws -> PXECore.GemmaAssistanceStatus {
        try await observingGemmaAuthorityChange {
            try await gemmaAssistanceController.status()
        }
    }

    func restoreGemmaAssistancePolicy(
        _ request: PXECore.GemmaAssistancePolicyRequest
    ) async throws -> PXECore.GemmaAssistanceStatus {
        try await observingGemmaAuthorityChange {
            try await gemmaAssistanceController.restoreRequestedPolicy(request)
        }
    }

    func setGemmaAssistancePolicy(
        _ request: PXECore.GemmaAssistancePolicyRequest
    ) async throws -> PXECore.GemmaAssistanceStatus {
        try await observingGemmaAuthorityChange {
            try await gemmaAssistanceController.setPolicy(request)
        }
    }

    private func observingGemmaAuthorityChange(
        _ operation: @MainActor () async throws -> PXECore.GemmaAssistanceStatus
    ) async rethrows -> PXECore.GemmaAssistanceStatus {
        let admittedBinding = gemmaAssistanceController.advisoryExecutionBinding
        do {
            let status = try await operation()
            if gemmaAssistanceController.advisoryExecutionBinding != admittedBinding {
                await runtime.notifyGemmaAssistanceAuthorityChanged()
            }
            return status
        } catch {
            if gemmaAssistanceController.advisoryExecutionBinding != admittedBinding {
                await runtime.notifyGemmaAssistanceAuthorityChanged()
            }
            throw error
        }
    }

    var gemmaAssistanceControllerForTesting: GemmaAssistanceController {
        gemmaAssistanceController
    }

    func start(
        configuration: StudioServerConfiguration,
        hostsProxyDHCPForUserAccount: DaemonUserAccount? = nil
    ) async throws -> StudioSnapshot {
        // The hosted runtime owns the user-level HTTP plane (design Phase
        // B/C): PXEHTTPServer binds in-process as the current user. dnsmasq
        // needs a BPF socket the sandbox denies, so proxyDHCP is hosted by
        // the privileged runner and drops to the operator's account.
        let runnerAccount = try hostsProxyDHCPForUserAccount
            ?? Self.currentUserAccount()
        return try await startComposite(
            payload: DaemonStartPayload(
                interfaceName: configuration.interfaceName,
                address: configuration.address,
                httpPort: configuration.httpPort,
                proxyModeOnly: configuration.proxyModeOnly,
                proxyDHCPHostedByRunner: true
            ),
            configuration: configuration,
            runnerAccount: runnerAccount
        )
    }

    private static func currentUserAccount() throws -> DaemonUserAccount {
        let identity = try ServiceIdentity.currentUser()
        return DaemonUserAccount(
            userName: identity.userName,
            groupName: identity.groupName
        )
    }

    func startQualificationCapture(
        configuration: StudioServerConfiguration,
        imageID: UUID,
        profileID: UUID?,
        firmware: PXECore.FirmwareMode,
        durationSeconds: Int,
        windowsSMBMode: PXECore.WindowsSMBProfileMode?,
        clientBinding: String?
    ) async throws -> StudioSnapshot {
        try await preparePass05AutomatedProfileIfRequested(
            imageID: imageID,
            profileID: profileID
        )
        // The capture validates the exact Ready image and profile against the
        // user-owned in-process catalog (the same lane that imported it),
        // then hosts HTTP in-process. The privileged runner hosts only
        // proxyDHCP (user-drop) and the sealed mini-TFTP payload.
        return try await startComposite(
            payload: DaemonStartPayload(
                interfaceName: configuration.interfaceName,
                address: configuration.address,
                httpPort: configuration.httpPort,
                proxyModeOnly: configuration.proxyModeOnly,
                qualificationCapture: DaemonQualificationCapturePayload(
                    imageID: imageID,
                    firmware: firmware,
                    durationSeconds: durationSeconds,
                    profileID: profileID,
                    windowsSMBMode: windowsSMBMode,
                    clientBinding: clientBinding
                ),
                proxyDHCPHostedByRunner: true
            ),
            configuration: configuration,
            runnerAccount: try Self.currentUserAccount()
        )
    }

    func startWindowsServicingQualificationCapture(
        configuration: StudioServerConfiguration,
        imageID: UUID,
        profileID: UUID,
        reference: WindowsServicingQualificationCandidateReference,
        durationSeconds: Int
    ) async throws -> StudioSnapshot {
        try reference.validate()
        guard imageID != PXECoreContractIdentifiers.zeroUUID,
              profileID != PXECoreContractIdentifiers.zeroUUID,
              (5...QualificationCaptureLaunchRequest.maximumDurationSeconds).contains(durationSeconds) else {
            throw WindowsServicingError.invalidSelection
        }
        // The authenticated runtime resolves this exact derivative receipt.
        // No legacy Pass05 profile is created or edited for this explicit route.
        return try await startComposite(
            payload: DaemonStartPayload(
                interfaceName: configuration.interfaceName,
                address: configuration.address,
                httpPort: configuration.httpPort,
                proxyModeOnly: configuration.proxyModeOnly,
                qualificationCapture: DaemonQualificationCapturePayload(
                    imageID: imageID,
                    firmware: .uefiX64,
                    durationSeconds: durationSeconds,
                    profileID: profileID,
                    windowsSMBMode: .authenticatedSession,
                    clientBinding: nil,
                    windowsServicingDerivative: reference
                ),
                proxyDHCPHostedByRunner: true
            ),
            configuration: configuration,
            runnerAccount: try Self.currentUserAccount()
        )
    }

    private func startComposite(
        payload: DaemonStartPayload,
        configuration: StudioServerConfiguration,
        runnerAccount: DaemonUserAccount
    ) async throws -> StudioSnapshot {
        guard !captureExpiry.isArmed else {
            throw ServiceError.invalidConfiguration("Stop the current hardware test before starting another server.")
        }
        do {
            return try await InProcessCompositeLifecycle.start {
                let localPayload = try await self.execute(.start(payload))
                let localSnapshot = try self.snapshotPayload(localPayload)
                var captureDeadline = payload.qualificationCapture.map {
                    ContinuousClock().now.advanced(by: .seconds($0.durationSeconds))
                }
                if let capture = payload.qualificationCapture, let reference = capture.windowsServicingDerivative {
                    // Local verification may hash large media. Re-read the
                    // authenticated exact candidate before admitting the runner.
                    let status = try await self.windowsServicingStatus()
                    guard !status.isBusy,
                          let candidate = status.candidates.first(where: { $0.id == reference.id }) else {
                        throw WindowsServicingError.invalidSelection
                    }
                    let binding = try WindowsServicingQualificationDerivativeBinding(candidate: candidate)
                    try binding.validate(reference: reference)
                    guard binding.imageID == capture.imageID, binding.profileID == capture.profileID else {
                        throw WindowsServicingError.invalidSelection
                    }
                    let remaining = try WindowsServicingQualificationLifetime.remainingSeconds(
                        requestedSeconds: capture.durationSeconds,
                        expiresAt: candidate.manifest.scope.hardwareEvidenceExpiresAt)
                    captureDeadline = ContinuousClock().now.advanced(by: .seconds(remaining))
                }
                _ = try await self.runner.start(
                    configuration: configuration,
                    hostsProxyDHCPForUserAccount: runnerAccount
                )
                if payload.qualificationCapture?.windowsServicingDerivative != nil,
                   let captureDeadline {
                    try Task.checkCancellation()
                    guard ContinuousClock().now < captureDeadline else { throw WindowsServicingError.invalidWorkerEvidence }
                }
                try await self.installMiniTFTPPayload(for: payload)
                if payload.qualificationCapture?.windowsServicingDerivative != nil,
                   let captureDeadline {
                    try Task.checkCancellation()
                    guard ContinuousClock().now < captureDeadline else { throw WindowsServicingError.invalidWorkerEvidence }
                }
                let runnerSnapshot = try await self.runner.refreshAfterCommand()
                let started = await self.adaptWithGemmaAdvisoryHistory(
                    localSnapshot,
                    runnerObservation: .available(runnerSnapshot)
                )
                if let captureDeadline {
                    if payload.qualificationCapture?.windowsServicingDerivative != nil {
                        try Task.checkCancellation()
                        guard ContinuousClock().now < captureDeadline else { throw WindowsServicingError.invalidWorkerEvidence }
                    }
                    try self.captureExpiry.arm(until: captureDeadline) { [weak self] in
                        await self?.expireCompositeCapture()
                    }
                }
                return started
            } localRollback: {
                try await self.stopRuntime(
                    reason: "runnerStartFailed",
                    gracePeriod: 0,
                    holdForMaintenance: false
                )
            } runnerRollback: {
                try await self.stopRunnerAndConfirm()
            }
        } catch {
            if error is InProcessCompositeLifecycleError {
                markCleanupUnconfirmed(error.localizedDescription)
            } else {
                _ = try? await refresh()
            }
            throw error
        }
    }

    /// This mutation is limited to the explicit, owner-authorized Pass 05
    /// qualification operation. Ordinary app startup remains side-effect free
    /// with respect to durable boot-profile policy.
    private func preparePass05AutomatedProfileIfRequested(
        imageID: UUID,
        profileID: UUID?
    ) async throws {
        guard imageID == UUID(uuidString: "DC150B4A-26CA-4D34-885A-35379FBE5543"),
              profileID == UUID(uuidString: "964DFC34-D43A-4BF3-8347-663F17E2979C") else {
            return
        }
        // The first catalog snapshot is also the managed-library lifecycle
        // point that verifies and activates the bundled core recipe pack.
        // Perform it before constructing the hash-bound profile reference so
        // persistence validation sees the same active 1.2.0 pack that will be
        // used by the publication transaction.
        _ = try await refresh()
        var profile = try await catalogProfile(id: profileID!)
        guard profile.imageID == imageID else {
            throw ServiceError.invalidConfiguration(
                "The Pass 05 profile does not reference the accepted Ubuntu image."
            )
        }
        let reference = try RecipePackManifest.builtInUbuntuAutomatedInstallReference()
        if profile.installMode != .automated
            || profile.automatedInstall != reference
            || !profile.isEnabled
        {
            let requestedDefault = profile.isDefault
            // Commit the exact reference while disabled first. The catalog
            // publisher runs after every profile mutation; separating the
            // reference bind from the enablement makes the durable state
            // observable and prevents a publication retry from ever seeing
            // an automated profile without its bundle descriptor.
            profile.installMode = .automated
            profile.automatedInstall = reference
            profile.isEnabled = false
            profile.isDefault = false
            profile.updatedAt = Date()
            _ = try await mutateCatalogMetadata(.upsertProfile(profile))

            var persisted = try await catalogProfile(id: profile.id)
            guard persisted.installMode == .automated,
                  persisted.automatedInstall == reference else {
                throw ServiceError.invalidConfiguration(
                    "The Pass 05 automated profile reference was not retained by the catalog."
                )
            }
            persisted.isEnabled = true
            persisted.isDefault = requestedDefault
            persisted.updatedAt = Date()
            _ = try await mutateCatalogMetadata(.upsertProfile(persisted))
        }
    }

    func stop() async throws -> StudioSnapshot {
        try await stopComposite(
            operation: "Stop",
            reason: "applicationRequest",
            holdForMaintenance: false
        )
    }

    private func stopComposite(
        operation: String,
        reason: String,
        holdForMaintenance: Bool,
        cancelsCaptureExpiry: Bool = true
    ) async throws -> StudioSnapshot {
        if cancelsCaptureExpiry { await captureExpiry.cancelAndJoin() }
        do {
            let stopped = try await InProcessCompositeLifecycle.stop(
                operation: operation
            ) {
                try await self.stopRuntime(
                    reason: reason,
                    gracePeriod: 10,
                    holdForMaintenance: holdForMaintenance
                )
            } runnerStop: {
                try await self.stopRunnerAndConfirm()
            }
            if holdForMaintenance {
                // Event replay is unavailable during the reservation. Keep
                // the previous activity and return both Stop results promptly.
                statusReads.retirePending()
                return adapt(stopped.local, runnerObservation: .available(stopped.runner))
            }
            return await adaptWithGemmaAdvisoryHistory(
                stopped.local,
                runnerObservation: .available(stopped.runner)
            )
        } catch {
            markCleanupUnconfirmed(error.localizedDescription)
            throw error
        }
    }

    private func expireCompositeCapture() async {
        do {
            _ = try await stopComposite(
                operation: "Hardware test expiry",
                reason: "qualificationCaptureExpired",
                holdForMaintenance: false,
                cancelsCaptureExpiry: false
            )
        } catch {
            // stopComposite records unconfirmed cleanup and still attempts
            // both local and privileged Stop. A heartbeat cannot extend this
            // capture timer or restart either lane.
        }
    }

    private func stopRuntime(
        reason: String,
        gracePeriod: TimeInterval,
        holdForMaintenance: Bool
    ) async throws -> PXECore.ServiceSnapshot {
        let payload = try await execute(.stop(DaemonStopPayload(
            reason: reason,
            gracePeriod: gracePeriod,
            holdForMaintenance: holdForMaintenance
        )))
        return try snapshotPayload(payload)
    }

    private func stopRunnerAndConfirm() async throws -> StudioSnapshot {
        let stopped = try await runner.stop()
        return try requireStoppedRunner(stopped)
    }

    private nonisolated static func hasStoppedRunnerComponents(_ services: [StudioServiceState]) -> Bool {
        let runnerKinds: Set<StudioServiceKind> = [.proxyDHCP, .tftp]
        let runnerServices = services.filter { runnerKinds.contains($0.kind) }
        // The runner surface deliberately reports aggregate session and
        // transfer telemetry as unavailable: it owns only proxy-DHCP and the
        // sealed mini-TFTP listener. Exact Stop evidence therefore comes from
        // those two authoritative component observations, including the
        // absence of both process and bind-endpoint residue.
        return runnerServices.count == runnerKinds.count
            && Set(runnerServices.map(\.kind)) == runnerKinds
            && runnerServices.allSatisfy {
                $0.observationAvailability == .available
                    && $0.lifecycle == .stopped
                    && $0.processIdentifier == nil
                    && $0.bindEndpoints.isEmpty
            }
    }

    private func requireStoppedRunner(_ stopped: StudioSnapshot) throws -> StudioSnapshot {
        guard case .available = PrivilegedRunnerObservation.available(stopped).checked(at: Date()),
              stopped.phase == .offline,
              Self.hasStoppedRunnerComponents(stopped.services) else {
            throw ServiceError.invalidConfiguration(
                "The privileged runner did not return exact Offline, zero-work Stop evidence."
            )
        }
        return stopped
    }

    private func markCleanupUnconfirmed(_ detail: String) {
        statusReads.retirePending()
        let now = Date()
        let reason = "Cleanup is unconfirmed. \(detail)"
        snapshot.phase = .degraded
        snapshot.statusMessage = reason
        for kind in [StudioServiceKind.proxyDHCP, .tftp] {
            if let index = snapshot.services.firstIndex(where: { $0.kind == kind }) {
                snapshot.services[index] = Self.unavailableRunnerService(
                    kind: kind,
                    observedAt: now,
                    reason: reason
                )
            } else {
                snapshot.services.append(Self.unavailableRunnerService(
                    kind: kind,
                    observedAt: now,
                    reason: reason
                ))
            }
        }
    }

    /// Stages the bootstraps the runtime already placed in the TFTP root
    /// into a hash-bound manifest and hands it to the privileged runner.
    private func installMiniTFTPPayload(for request: DaemonStartPayload) async throws {
        let tftpRoot = baseRoot.appendingPathComponent("TFTP", isDirectory: true)
        var entries: [MiniTFTPPayloadManifest.Entry] = []
        for name in BundledComponentLocator.stagedBootstrapNames.sorted() {
            let fileURL = tftpRoot.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: fileURL.path) else { continue }
            let values = try fileURL.resourceValues(forKeys: [.fileSizeKey])
            let byteCount = Int64(values.fileSize ?? 0)
            guard byteCount > 0, byteCount <= MiniTFTPPayloadManifest.maximumEntryByteCount else { continue }
            let digest = try Self.sha256Hex(of: fileURL)
            entries.append(try .init(
                relativePath: name,
                sha256: digest,
                byteCount: byteCount
            ))
        }
        let manifest = MiniTFTPPayloadManifest(entries: entries)
        let receipt = try await runner.installMiniTFTPPayload(
            manifest: manifest,
            payloadRoot: tftpRoot
        )
        if let line = try Self.validatedMiniTFTPEvidence(
            for: request, tftpRoot: tftpRoot, manifest: manifest, receipt: receipt
        ) {
            FileHandle.standardError.write(line)
        }
    }

    static func validatedMiniTFTPEvidence(
        for request: DaemonStartPayload,
        tftpRoot: URL,
        manifest: MiniTFTPPayloadManifest,
        receipt: MiniTFTPPayloadInstallResult
    ) throws -> Data? {
        guard receipt.boundPort == 69,
              receipt.entryCount == manifest.entries.count,
              receipt.totalPayloadBytes == manifest.totalPayloadBytes else {
            throw ServiceError.invalidConfiguration(
                "The privileged mini-TFTP install receipt did not match the sealed payload manifest."
            )
        }

        // Validate every install. Ordinary starts and bounded GUI actions
        // (including Try on a PC) must not log the local payload path.
        guard StudioQualificationEvidence.current == .record,
              request.qualificationCapture != nil else { return nil }

        // Qualification capture retains stdout/stderr verbatim. Emit the exact
        // manifest handed over XPC and the runner's post-bind receipt so a
        // canonical run can prove the live serve boundary without reconstructing
        // it from the directory after Stop.
        let evidence = MiniTFTPEvidenceRecord(
            schemaVersion: 1,
            capturedAt: Date(),
            payloadRoot: tftpRoot.standardizedFileURL.path,
            manifest: manifest,
            receipt: receipt
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let encoded = try encoder.encode(evidence)
        guard let line = String(data: encoded, encoding: .utf8) else {
            throw ServiceError.invalidConfiguration(
                "The mini-TFTP evidence receipt could not be encoded."
            )
        }
        return Data("qualification-capture: mini-tftp-installed=\(line)\n".utf8)
    }

    private static func sha256Hex(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = CryptoKit.SHA256()
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    func prepareForHelperMaintenance() async throws -> StudioSnapshot {
        try await stopComposite(
            operation: "Maintenance Stop",
            reason: "helperMaintenance",
            holdForMaintenance: true
        )
    }

    func hasUnsettledHostedDownloads() async -> Bool {
        await runtime.hasUnsettledHostedDownloads()
    }

    func refreshSnapshot() async throws -> StudioSnapshot {
        try await readStatus(renewingLease: false)
    }

    func importImage(from url: URL) async throws -> StudioSnapshot {
        guard url.pathExtension.lowercased() == "iso" else {
            throw StudioServiceError.invalidImage
        }
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess { url.stopAccessingSecurityScopedResource() }
        }
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: url)
        } catch {
            throw StudioServiceError.invalidImage
        }
        defer { try? handle.close() }
        let request = DaemonXPCRequest(
            commandID: UUID(),
            correlationID: UUID(),
            issuedAt: Date(),
            deadline: Date().addingTimeInterval(60),
            payload: .importImage(DaemonImportPayload(originalFilename: url.lastPathComponent))
        )
        let response = await runtime.importImage(
            request,
            readOnlyFileHandle: handle,
            client: inProcessIdentity
        )
        _ = try response.successPayload(for: request)
        return try await refresh()
    }

    func reinspectManagedWindowsImage(
        imageID: UUID,
        expectedCatalogRevision: UInt64,
        progress: ManagedLibrary.ProgressHandler?
    ) async throws -> StudioSnapshot {
        try await ensureInitialized()
        _ = try await runtime.reinspectManagedWindowsImage(
            imageID: imageID,
            expectedCatalogRevision: expectedCatalogRevision,
            client: inProcessIdentity,
            progress: progress
        )
        return try await refresh()
    }

    func removeImage(id: UUID) async throws -> StudioSnapshot {
        let preflight = try await preflightImageRemoval(imageID: id)
        return try await executeImageRemoval(preflight)
    }

    func launchTestClient(
        interfaceName: String,
        firmware: PXECore.FirmwareMode,
        diskMegabytes: Int,
        displayCocoa: Bool
    ) async throws -> PXECore.TestClientStatus {
        try await ensureInitialized()
        let response = try await execute(.launchTestClient(DaemonTestClientLaunchPayload(
            interfaceName: interfaceName, firmware: firmware, captureImageID: nil,
            diskMegabytes: diskMegabytes, displayCocoa: displayCocoa)))
        guard case .testClientLaunched(let status) = response else { throw DaemonXPCContractError.kindMismatch }
        return status
    }

    func stopTestClient() async throws -> PXECore.TestClientStatus {
        let response = try await execute(.stopTestClient(DaemonTestClientStopPayload()))
        guard case .testClientStopped(let status) = response else { throw DaemonXPCContractError.kindMismatch }
        return status
    }

    func testClientStatus() async throws -> PXECore.TestClientStatus {
        let response = try await execute(.testClientStatus(DaemonTestClientStatusRequest()))
        guard case .testClientStatus(let status) = response else { throw DaemonXPCContractError.kindMismatch }
        return status
    }

    func localTestBootCapabilities() async throws -> LocalTestBootCapabilities {
        await runtime.localTestBootCapabilities()
    }

    func claimManagementOwner(proof: Data) async throws {
        // Management authority is in-process local user space; no privileged XPC claim needed.
    }

    func bootPayloadStorageStatus() async throws -> BootPayloadStorageStatus {
        try await ensureInitialized()
        return try await runtime.bootPayloadStorageStatus(client: runtime.inProcessClientIdentity)
    }

    func listLibrarySources() async throws -> StudioLibrarySourceListing {
        let payload = try await execute(.listLibrarySources(PXECore.LibrarySourceListingRequest()))
        guard case .librarySourcesListed(let listing) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        return StudioSnapshotPresentation.adaptLibrarySourceListing(listing)
    }

    func listRecipePacks() async throws -> PXECore.RecipePackListing {
        let payload = try await execute(.listRecipePacks(.init()))
        guard case .recipePacksListed(let listing) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        try listing.validate()
        return listing
    }

    func listLocalRecipeTrust() async throws -> PXECore.LocalRecipeTrustListing {
        try await ensureInitialized()
        return try await runtime.listLocalRecipeTrust(client: inProcessIdentity)
    }

    func approveLocalRecipeTrust(
        _ request: PXECore.LocalRecipeTrustApprovalRequest
    ) async throws -> PXECore.LocalRecipeTrustMutationResult {
        try await ensureInitialized()
        return try await runtime.approveLocalRecipeTrust(request, client: inProcessIdentity)
    }

    func revokeLocalRecipeTrust(
        _ request: PXECore.LocalRecipeTrustRevocationRequest
    ) async throws -> PXECore.LocalRecipeTrustMutationResult {
        try await ensureInitialized()
        return try await runtime.revokeLocalRecipeTrust(request, client: inProcessIdentity)
    }

    func reapproveLocalRecipeTrust(
        _ request: PXECore.LocalRecipeTrustReapprovalRequest
    ) async throws -> PXECore.LocalRecipeTrustMutationResult {
        try await ensureInitialized()
        return try await runtime.reapproveLocalRecipeTrust(request, client: inProcessIdentity)
    }

    func listQualificationAuthority() async throws -> PXECore.QualificationAuthoritySnapshot {
        let payload = try await execute(.listQualificationAuthority(.init()))
        guard case .qualificationAuthorityListed(let snapshot) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        try snapshot.validate()
        return snapshot
    }

    func acceptQualificationEvidence(
        _ record: PXECore.QualificationEvidenceRecord
    ) async throws -> PXECore.QualificationEvidenceRecord {
        let payload = try await execute(.acceptQualificationEvidence(.init(record: record)))
        guard case .qualificationEvidenceAccepted(let accepted) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        try accepted.validate()
        return accepted
    }

    func revokeQualificationEvidence(
        id: UUID,
        reason: String
    ) async throws -> PXECore.QualificationEvidenceRecord {
        let payload = try await execute(.revokeQualificationEvidence(.init(id: id, reason: reason)))
        guard case .qualificationEvidenceRevoked(let revoked) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        try revoked.validate()
        return revoked
    }

    func acceptQualificationCampaign(
        _ campaign: PXECore.QualificationCampaignRecord
    ) async throws -> PXECore.QualificationCampaignRecord {
        let payload = try await execute(.acceptQualificationCampaign(.init(campaign: campaign)))
        guard case .qualificationCampaignAccepted(let accepted) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        try accepted.validate()
        return accepted
    }

    func revokeQualificationCampaign(
        id: UUID,
        reason: String
    ) async throws -> PXECore.QualificationCampaignRecord {
        let payload = try await execute(.revokeQualificationCampaign(.init(id: id, reason: reason)))
        guard case .qualificationCampaignRevoked(let revoked) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        try revoked.validate()
        return revoked
    }

    func listDownloads() async throws -> PXECore.DownloadListing {
        let payload = try await execute(.listDownloads(.init()))
        guard case .downloadsListed(let listing) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        try listing.validate()
        return listing
    }

    func completedDownloadFileURL(for jobID: UUID) async throws -> URL {
        // Refresh the catalog rather than accepting the view's cached path.
        let listing = try await listDownloads()
        try Task.checkCancellation()
        return try Self.completedDownloadFileURL(
            for: jobID,
            in: listing,
            baseRoot: baseRoot
        )
    }

    static func completedDownloadFileURL(
        for jobID: UUID,
        in listing: PXECore.DownloadListing,
        baseRoot: URL
    ) throws -> URL {
        guard let job = listing.jobs.first(where: { $0.id == jobID }) else {
            throw ServiceError.invalidConfiguration("This download is no longer in the retained history. Refresh Downloads.")
        }
        try job.validate()
        let relativePath = "completed/\(job.id.uuidString)/\(job.filename)"
        guard job.state == .completed,
              job.destinationMode == .downloadOnly,
              !job.automaticallyImport,
              job.verificationState == .verified,
              job.actualSHA256 == job.expectedSHA256,
              job.receivedByteCount == job.expectedByteCount,
              job.completedRelativePath == relativePath else {
            throw ServiceError.invalidConfiguration("This job has no completed, verified Download Only file to reveal.")
        }

        guard baseRoot.isFileURL, baseRoot.path.hasPrefix("/") else {
            throw ServiceError.unsafePath("The retained download's managed root is invalid.")
        }
        let root = baseRoot.standardizedFileURL
        var descriptors: [Int32] = []
        defer { for descriptor in descriptors.reversed() { Darwin.close(descriptor) } }

        func validateDirectory(_ descriptor: Int32, privateMode: Bool) throws {
            var metadata = stat()
            guard descriptor >= 0,
                  fstat(descriptor, &metadata) == 0,
                  metadata.st_mode & S_IFMT == S_IFDIR,
                  metadata.st_uid == geteuid(),
                  metadata.st_mode & (privateMode ? 0o077 : 0o022) == 0 else {
                throw ServiceError.unsafePath("The retained download's managed directory is missing or unsafe.")
            }
        }

        // Walk directory descriptors so an intermediate symlink cannot turn a
        // catalog-relative path into authority outside the app-owned root.
        var directory = Darwin.open(root.path, O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW)
        guard directory >= 0 else {
            throw ServiceError.unsafePath("The retained download's managed root is missing or unsafe.")
        }
        descriptors.append(directory)
        try validateDirectory(directory, privateMode: false)
        let components = ["Library", "Support", "Downloads", "completed", job.id.uuidString]
        for (index, component) in components.enumerated() {
            directory = Darwin.openat(directory, component, O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW)
            guard directory >= 0 else {
                throw ServiceError.unsafePath("The retained download is missing or its location is unsafe. Refresh Downloads.")
            }
            descriptors.append(directory)
            try validateDirectory(directory, privateMode: index >= 2)
        }
        let file = Darwin.openat(directory, job.filename, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard file >= 0 else {
            throw ServiceError.unsafePath("The retained ISO is missing or unsafe. Refresh Downloads.")
        }
        descriptors.append(file)
        var metadata = stat()
        guard fstat(file, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == geteuid(),
              metadata.st_nlink == 1,
              metadata.st_mode & 0o022 == 0,
              Int64(metadata.st_size) == job.expectedByteCount else {
            throw ServiceError.unsafePath("The retained ISO changed or is no longer a private regular file.")
        }
        // Finder receives a location only. This read-only disclosure neither
        // re-qualifies the current bytes nor imports or publishes the ISO.
        return root.appendingPathComponent("Library/Support/Downloads/\(relativePath)")
    }

    func prepareWindowsDriverArchiveExtraction(_ request: WindowsDriverArchivePreparationRequest) async throws -> WindowsDriverArchivePlanReview {
        try await ensureInitialized()
        return try await runtime.prepareWindowsDriverArchiveExtraction(request, client: inProcessIdentity)
    }
    func startWindowsDriverArchiveExtraction(planID: UUID, expectedRequestSHA256: String) async throws -> WindowsDriverExtractedSourceReview {
        try await ensureInitialized()
        return try await runtime.startWindowsDriverArchiveExtraction(planID: planID, expectedRequestSHA256: expectedRequestSHA256, client: inProcessIdentity)
    }
    func adoptExtractedWindowsDriverSource(sourceID: UUID, expectedReceiptSHA256: String) async throws -> WindowsDriverSourceRecord {
        try await ensureInitialized()
        return try await runtime.adoptExtractedWindowsDriverSource(sourceID: sourceID, expectedReceiptSHA256: expectedReceiptSHA256, client: inProcessIdentity)
    }
    func prepareExtractedWindowsDriverPackage(sourceID: UUID, expectedReceiptSHA256: String, infRelativePath: String) async throws -> URL {
        try await ensureInitialized()
        return try await runtime.prepareExtractedWindowsDriverPackage(sourceID: sourceID, expectedReceiptSHA256: expectedReceiptSHA256, infRelativePath: infRelativePath, client: inProcessIdentity)
    }
    func discardExtractedWindowsDriverSource(sourceID: UUID, expectedReceiptSHA256: String) async throws {
        try await ensureInitialized()
        try await runtime.discardExtractedWindowsDriverSource(sourceID: sourceID, expectedReceiptSHA256: expectedReceiptSHA256, client: inProcessIdentity)
    }

    func windowsServicingStatus() async throws -> WindowsServicingWorkflowStatus {
        try await ensureInitialized()
        return try await runtime.windowsServicingStatus(client: inProcessIdentity)
    }

    func enrollWindowsServicingWorker(_ request: WindowsServicingEnrollmentRequest) async throws {
        try await ensureInitialized()
        try await runtime.enrollWindowsServicingWorker(request, client: inProcessIdentity)
    }

    func prepareWindowsServicingPlan(_ request: WindowsServicingPreparationRequest) async throws -> WindowsServicingPlanReview {
        try await ensureInitialized()
        return try await runtime.prepareWindowsServicingPlan(request, client: inProcessIdentity)
    }

    func startWindowsServicingPlan(planID: UUID, expectedManifestSHA256: String) async throws -> WindowsServicingCandidateReview {
        try await ensureInitialized()
        return try await runtime.startWindowsServicingPlan(planID: planID,
            expectedManifestSHA256: expectedManifestSHA256, client: inProcessIdentity)
    }

    func cancelWindowsServicing() async throws {
        try await ensureInitialized()
        try await runtime.cancelWindowsServicing(client: inProcessIdentity)
    }

    func reconcileWindowsServicing() async throws {
        try await ensureInitialized()
        try await runtime.reconcileWindowsServicing(client: inProcessIdentity)
    }

    func windowsServicingCandidateURL(id: UUID, expectedSHA256: String) async throws -> URL {
        try await ensureInitialized()
        return try await runtime.windowsServicingCandidateURL(id: id, expectedSHA256: expectedSHA256,
            client: inProcessIdentity)
    }

    func discardWindowsServicingCandidate(id: UUID, expectedSHA256: String) async throws {
        try await ensureInitialized()
        try await runtime.discardWindowsServicingCandidate(id: id, expectedSHA256: expectedSHA256,
            client: inProcessIdentity)
    }

    func listWindowsDriverSources() async throws -> [PXECore.WindowsDriverSourceRecord] {
        try await collectCatalogPages(kind: .windowsDriverSources) { page in
            guard case .windowsDriverSources(let records) = page.values else {
                throw DaemonXPCContractError.kindMismatch
            }
            return records
        }.flatMap { $0 }
    }

    func upsertWindowsDriverSource(_ record: PXECore.WindowsDriverSourceRecord) async throws {
        _ = try await mutateCatalogMetadata(.upsertWindowsDriverSource(record))
    }

    func removeWindowsDriverSource(_ deletion: PXECore.WindowsDriverSourceDeletion) async throws {
        _ = try await mutateCatalogMetadata(.removeWindowsDriverSource(deletion))
    }

    func listImageLocations(
        for imageID: UUID
    ) async throws -> PXECore.ImageLocationDisclosureListing {
        let payload = try await execute(.listImageLocations(
            PXECore.ImageLocationListingRequest(imageID: imageID)
        ))
        guard case .imageLocationsListed(let listing) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        try listing.validate()
        guard listing.canonicalImageID == imageID else {
            throw DaemonXPCContractError.kindMismatch
        }
        return listing
    }

    func identifyImageWithGemma(
        imageID: UUID, expectedSHA256: String, expectedByteCount: Int64
    ) async throws -> PXECore.GemmaImageIdentificationResult {
        let locations = try await listImageLocations(for: imageID)
        try Task.checkCancellation()
        let request = PXECore.GemmaImageIdentificationRequest(
            imageID: imageID, expectedCatalogRevision: locations.revision,
            expectedSHA256: expectedSHA256, expectedByteCount: expectedByteCount
        )
        try request.validate()
        let result = try await runtime.identifyImageWithGemma(request, client: inProcessIdentity)
        try result.validate()
        guard result.request == request else { throw DaemonXPCContractError.kindMismatch }
        return result
    }

    func attachReferencedImageLocation(
        from url: URL,
        to imageID: UUID,
        expectedRevision: UInt64
    ) async throws -> PXECore.ImageLocationDisclosureListing {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess { url.stopAccessingSecurityScopedResource() }
        }
        guard url.pathExtension.lowercased() == "iso" else {
            throw StudioServiceError.invalidImage
        }
        let bookmark: Data
        let handle: FileHandle
        do {
            bookmark = try url.bookmarkData(
                options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                includingResourceValuesForKeys: [.volumeNameKey],
                relativeTo: nil
            )
            handle = try FileHandle(forReadingFrom: url)
        } catch {
            throw StudioServiceError.invalidImage
        }
        defer { try? handle.close() }
        let attachment = PXECore.ImageLocationAttachmentRequest(
            imageID: imageID,
            expectedRevision: expectedRevision,
            originalFilename: url.lastPathComponent,
            bookmarkData: bookmark,
            volumeIdentifierHint: url.lastPathComponent
        )
        try attachment.validate()
        let request = DaemonXPCRequest(
            commandID: UUID(),
            correlationID: UUID(),
            issuedAt: Date(),
            deadline: Date().addingTimeInterval(60),
            payload: .attachImageLocation(attachment)
        )
        let response = await runtime.attachImageLocation(
            request,
            readOnlyFileHandle: handle,
            client: inProcessIdentity
        )
        let payload = try response.successPayload(for: request)
        guard case .imageLocationAttached(let result) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        return result.listing
    }

    func detachImageLocation(
        id locationID: UUID,
        from imageID: UUID,
        expectedRevision: UInt64
    ) async throws -> PXECore.ImageLocationDisclosureListing {
        let request = PXECore.ImageLocationDetachmentRequest(
            imageID: imageID,
            locationID: locationID,
            expectedRevision: expectedRevision
        )
        try request.validate()
        let payload = try await execute(.detachImageLocation(request))
        guard case .imageLocationDetached(let result) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        return result.listing
    }

    func setPrimaryImageLocation(
        id locationID: UUID,
        for imageID: UUID,
        expectedRevision: UInt64
    ) async throws -> PXECore.ImageLocationDisclosureListing {
        let request = PXECore.ImageLocationPrimarySelectionRequest(
            imageID: imageID,
            locationID: locationID,
            expectedRevision: expectedRevision
        )
        try request.validate()
        let payload = try await execute(.setPrimaryImageLocation(request))
        guard case .primaryImageLocationSet(let result) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        return result.listing
    }

    func preflightManagedCopyRemoval(
        imageID: UUID,
        locationID: UUID
    ) async throws -> StudioImageRemovalPreflight {
        let payload = try await execute(.preflightImageRemoval(
            PXECore.ImageRemovalPreflightRequest(
                imageID: imageID,
                targets: [.managedImageLocation(locationID)]
            )
        ))
        guard case .imageRemovalPrepared(let response) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        return StudioImageRemovalPreflight(core: response.preflight)
    }

    func installUserTrustedDownloadSource(
        _ request: PXECore.UserTrustedDownloadSourceInstallRequest
    ) async throws -> PXECore.DownloadSourceMutationResult {
        let payload = try await execute(.installUserTrustedDownloadSource(request))
        guard case .userTrustedDownloadSourceInstalled(let result) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        return result
    }

    func removeUserTrustedDownloadSource(
        _ request: PXECore.UserTrustedDownloadSourceRemovalRequest
    ) async throws -> PXECore.DownloadSourceMutationResult {
        let payload = try await execute(.removeUserTrustedDownloadSource(request))
        guard case .userTrustedDownloadSourceRemoved(let result) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        return result
    }

    func createDownloadJob(_ request: PXECore.DownloadJobCreationRequest) async throws -> PXECore.DownloadJobMutationResult {
        let payload = try await execute(.createDownloadJob(request))
        guard case .downloadJobCreated(let result) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        return result
    }

    func controlDownloadJob(_ request: PXECore.DownloadJobControlRequest) async throws -> PXECore.DownloadJobMutationResult {
        let payload = try await execute(.controlDownloadJob(request))
        guard case .downloadJobControlled(let result) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        return result
    }

    func installRecipePack(_ request: PXECore.RecipePackInstallRequest) async throws -> PXECore.RecipePackMutationResult {
        let payload = try await execute(.installRecipePack(request))
        guard case .recipePackInstalled(let result) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        return result
    }

    func activateRecipePack(_ request: PXECore.RecipePackActivationRequest) async throws -> PXECore.RecipePackMutationResult {
        let payload = try await execute(.activateRecipePack(request))
        guard case .recipePackActivated(let result) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        return result
    }

    func rollbackRecipePack(_ request: PXECore.RecipePackRollbackRequest) async throws -> PXECore.RecipePackMutationResult {
        let payload = try await execute(.rollbackRecipePack(request))
        guard case .recipePackRolledBack(let result) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        return result
    }

    func removeRecipePack(_ request: PXECore.RecipePackRemovalRequest) async throws -> PXECore.RecipePackMutationResult {
        let payload = try await execute(.removeRecipePack(request))
        guard case .recipePackRemoved(let result) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        return result
    }

    func listLibraryTaxonomy() async throws -> StudioLibraryTaxonomy {
        try await listLibraryMetadata(kinds: [
            PXECore.CatalogMetadataKind.operations,
            PXECore.CatalogMetadataKind.categories,
            .tags,
            .categoryMemberships,
            .tagMemberships,
        ])
    }

    func listCatalogOperations() async throws -> [PXECore.CatalogOperation] {
        try await listLibraryMetadata(kinds: [.operations]).operations
    }

    private func listLibraryMetadata(
        kinds: [PXECore.CatalogMetadataKind]
    ) async throws -> StudioLibraryTaxonomy {
        var taxonomy = StudioLibraryTaxonomy.empty
        for kind in kinds {
            var cursor: PXECore.CatalogMetadataCursor?
            var pageCount = 0
            repeat {
                guard pageCount < 4_096 else {
                    throw PXECore.CatalogMetadataContractError.invalid(
                        "The bounded library taxonomy listing did not terminate."
                    )
                }
                pageCount += 1
                let request = PXECore.CatalogMetadataListingRequest(kind: kind, cursor: cursor)
                let payload = try await execute(.listCatalogMetadata(request))
                guard case .catalogMetadataListed(let page) = payload else {
                    throw DaemonXPCContractError.kindMismatch
                }
                try page.validate(for: request)
                switch page.values {
                case .operations(let values): taxonomy.operations.append(contentsOf: values)
                case .categories(let values): taxonomy.categories.append(contentsOf: values)
                case .tags(let values): taxonomy.tags.append(contentsOf: values)
                case .categoryMemberships(let values): taxonomy.categoryMemberships.append(contentsOf: values)
                case .tagMemberships(let values): taxonomy.tagMemberships.append(contentsOf: values)
                default: throw DaemonXPCContractError.kindMismatch
                }
                cursor = page.nextCursor
            } while cursor != nil
        }
        return taxonomy
    }

    func preflightImageRemoval(imageID: UUID) async throws -> StudioImageRemovalPreflight {
        let payload = try await execute(.preflightImageRemoval(
            PXECore.ImageRemovalPreflightRequest(
                imageID: imageID,
                targets: [.catalogRecord, .managedISOCopy, .extractedAssets]
            )
        ))
        guard case .imageRemovalPrepared(let response) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        return StudioImageRemovalPreflight(core: response.preflight)
    }

    func executeImageRemoval(_ preflight: StudioImageRemovalPreflight) async throws -> StudioSnapshot {
        guard preflight.confirmationToken != nil else {
            throw StudioServiceError.invalidImage
        }
        guard case .imageRemoved(let response) = try await execute(.removeImage(preflight.asCore())),
              response.auditResult.imageID == preflight.imageID else {
            throw DaemonXPCContractError.kindMismatch
        }
        return try await applyImageRemovalResponse(response) { try await refresh() }
    }

    // The catalog commit precedes the snapshot refresh. Keep its warning in
    // this session even if refresh fails, without storing paths or audit text.
    func applyImageRemovalResponse(
        _ response: PXECore.ImageRemovalResponse,
        refreshSnapshot: @MainActor () async throws -> StudioSnapshot
    ) async throws -> StudioSnapshot {
        if removalHistory.record(response) {
            snapshot.activity = activityEvents
        }
        return try await refreshSnapshot()
    }

    private var activityEvents: [StudioActivityEvent] {
        removalHistory.merging(
            gemmaAdvisoryHistoryReplay.activityEvents,
            limit: StudioGemmaAdvisoryHistoryReplay.maximumActivityEvents
        )
    }

    private func ensureFolderReconciler() async throws -> LibrarySourceReconciler {
        try await ensureInitialized()
        if let folderReconciler { return folderReconciler }
        let backend = RuntimeFolderReconciliationBackend(runtime: runtime, client: inProcessIdentity)
        let reconciler = LibrarySourceReconciler(backend: backend)
        folderReconciler = reconciler
        return reconciler
    }

    func startFolderObservation() async throws {
        try await ensureFolderReconciler().start()
    }

    func reloadCommittedFolderSources() async throws {
        try await ensureFolderReconciler().reloadCommittedSources()
    }

    func suspendFolderObservation() async {
        await folderReconciler?.suspend()
    }

    func stopFolderObservation() async {
        await folderReconciler?.stop()
    }

    func folderObservationStatuses() async -> [PXECore.FolderSourceReconciliationStatus] {
        // Passive; do not initialize, resolve bookmarks, or start a worker.
        await folderReconciler?.statuses() ?? []
    }

    func refreshFolderSource(sourceID: UUID, revision: UInt64,
                             oneTime: PXECore.FolderOneTimeAuthorization?) async throws -> PXECore.FolderReconciliationRequestReceipt {
        let reconciler = try await ensureFolderReconciler()
        try await reconciler.start()
        return try await reconciler.refresh(sourceID: sourceID, expectedRevision: revision, oneTimeAuthorization: oneTime)
    }

    func cancelFolderSource(sourceID: UUID, revision: UInt64, generationID: UUID) async -> Bool {
        await folderReconciler?.cancel(sourceID: sourceID, sourceRevision: revision, generationID: generationID) ?? false
    }

    func folderObservationPage(sourceID: UUID, revision: UInt64, cursor: PXECore.FolderObservationPageCursor?,
                               query: String, limit: Int) async throws -> PXECore.FolderObservationPage {
        // Passive catalog read, even before observation has been started.
        try await ensureInitialized()
        return try await RuntimeFolderReconciliationBackend(runtime: runtime, client: inProcessIdentity)
            .page(sourceID: sourceID, revision: revision, cursor: cursor, query: query, limit: limit)
    }

    func upsertLibrarySource(_ source: StudioLibrarySource) async throws -> StudioLibrarySourceListing {
        let request = PXECore.LibrarySourceUpsertRequest(source: source.asCore())
        let payload = try await execute(.upsertLibrarySource(request))
        guard case .librarySourceUpserted(let listing) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        return StudioSnapshotPresentation.adaptLibrarySourceListing(listing)
    }

    func removeLibrarySource(_ source: StudioLibrarySource) async throws -> StudioLibrarySourceListing {
        let request = PXECore.LibrarySourceRemovalRequest(
            sourceID: source.id,
            expectedRevision: source.revision
        )
        let payload = try await execute(.removeLibrarySource(request))
        guard case .librarySourceRemoved(let listing) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        return StudioSnapshotPresentation.adaptLibrarySourceListing(listing)
    }

    func commitLibrarySourceScan(_ result: PXECore.LibrarySourceScanResult) async throws -> StudioLibrarySourceListing {
        let request = PXECore.LibrarySourceScanCommitRequest(result: result)
        let payload = try await execute(.commitLibrarySourceScan(request))
        guard case .librarySourceScanCommitted(let listing) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        return StudioSnapshotPresentation.adaptLibrarySourceListing(listing)
    }

    func pruneLibrarySourceDerivedCache(
        _ source: StudioLibrarySource
    ) async throws -> PXECore.LibrarySourceDerivedCachePruneResult {
        let request = PXECore.LibrarySourceDerivedCachePruneRequest(
            sourceID: source.id,
            expectedSourceRevision: source.revision
        )
        try request.validate()
        let payload = try await execute(.pruneLibrarySourceDerivedCache(request))
        guard case .librarySourceDerivedCachePruned(let result) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        try result.validate(for: request)
        return result
    }

    func reconcileLibrarySourceObservation(
        source: StudioLibrarySource,
        observation: StudioDiscoveredLibraryImage
    ) async throws -> PXECore.LibrarySourceObservationReconciliationResult {
        try await performLibrarySourceObservationReconciliation(
            source: source,
            observation: observation,
            intent: .verifyOnly,
            admissionEvidence: nil
        )
    }

    func addLibrarySourceObservationAsReference(
        source: StudioLibrarySource,
        observation: StudioDiscoveredLibraryImage,
        preferMetadataVerification: Bool = false
    ) async throws -> PXECore.LibrarySourceObservationReconciliationResult {
        if preferMetadataVerification {
            // Metadata-fast admission: attach from the folder metadata
            // (authority seal + byte count); the full hash and the
            // mounted-evidence classification upgrade the card later.
            guard observation.identity == nil else {
                throw StudioServiceError.invalidImage
            }
            return try await performLibrarySourceObservationReconciliation(
                source: source,
                observation: observation,
                intent: .addReference,
                admissionEvidence: .init(
                    observationFingerprintSHA256: observation.observationFingerprintSHA256,
                    contentSHA256: nil,
                    verifiedByteCount: observation.byteCount
                ),
                preferMetadataVerification: true
            )
        }
        guard let identity = observation.identity,
              identity.state == .verifiedUnmatched else {
            throw StudioServiceError.invalidImage
        }
        return try await performLibrarySourceObservationReconciliation(
            source: source,
            observation: observation,
            intent: .addReference,
            admissionEvidence: .init(identity: identity)
        )
    }

    private func performLibrarySourceObservationReconciliation(
        source: StudioLibrarySource,
        observation: StudioDiscoveredLibraryImage,
        intent: PXECore.LibrarySourceObservationReconciliationIntent,
        admissionEvidence: PXECore.LibrarySourceObservationAdmissionEvidence?,
        preferMetadataVerification: Bool = false
    ) async throws -> PXECore.LibrarySourceObservationReconciliationResult {
        guard source.id == observation.sourceID,
              source.isEnabled,
              observation.availability == .available || observation.availability == .changed else {
            throw StudioServiceError.invalidImage
        }
        let result = try await withReadOnlySourceObservation(source: source, observation: observation) { access in
            let payload = PXECore.LibrarySourceObservationReconciliationRequest(
                sourceID: source.id,
                observationID: observation.id,
                expectedSourceRevision: source.revision,
                bookmarkData: access.bookmarkData,
                intent: intent,
                admissionEvidence: admissionEvidence,
                sourceLease: access.sourceLease,
                preferMetadataVerification: preferMetadataVerification
            )
            try payload.validate()
            let request = DaemonXPCRequest(
                commandID: UUID(),
                correlationID: UUID(),
                issuedAt: Date(),
                deadline: Date().addingTimeInterval(60),
                payload: .reconcileLibrarySourceObservation(payload)
            )
            let response = await runtime.reconcileLibrarySourceObservation(
                request,
                readOnlyFileHandle: access.fileHandle,
                client: inProcessIdentity
            )
            let resultPayload = try response.successPayload(for: request)
            guard case .librarySourceObservationReconciled(let result) = resultPayload else {
                throw DaemonXPCContractError.kindMismatch
            }
            return result
        }
        // Verify, metadata Add and verified Add share this durable commit path.
        // Notify only an already-existing observer after its read-only lease
        // drains. Failure here cannot retract or misreport the saved ISO result;
        // the coordinator retains a recovery detail and rechecks on next use.
        _ = try? await folderReconciler?.synchronizeCommittedObservationRevision(
            sourceID: result.sourceID, minimumRevision: result.sourceRevision
        )
        return result
    }

    func prepareReferencedImage(
        source: StudioLibrarySource,
        observation: StudioDiscoveredLibraryImage,
        imageID: UUID,
        referencedLocationID: UUID,
        expectedCatalogRevision: UInt64
    ) async throws -> PXECore.ReferencedImagePreparationResult {
        guard source.id == observation.sourceID,
              source.isEnabled,
              source.isHealthy,
              !source.bookmarkIsStale,
              observation.availability == .available,
              let identity = observation.identity,
              identity.state == .attached,
              identity.canonicalImageID == imageID,
              identity.imageLocationID == referencedLocationID,
              identity.verifiedByteCount == observation.byteCount else {
            throw StudioServiceError.invalidImage
        }
        return try await withReadOnlySourceObservation(source: source, observation: observation) { access in
            let payload = PXECore.ReferencedImagePreparationRequest(
                imageID: imageID,
                referencedLocationID: referencedLocationID,
                expectedCatalogRevision: expectedCatalogRevision,
                sourceID: source.id,
                observationID: observation.id,
                expectedSourceRevision: source.revision,
                observationFingerprintSHA256: identity.observationFingerprintSHA256,
                expectedSHA256: identity.contentSHA256,
                expectedByteCount: identity.verifiedByteCount,
                createInitialProfile: true,
                preferredDisplayName: nil,
                sourceLease: access.sourceLease
            )
            try payload.validate()
            let request = DaemonXPCRequest(
                commandID: UUID(),
                correlationID: UUID(),
                issuedAt: Date(),
                deadline: Date().addingTimeInterval(60),
                payload: .prepareReferencedImage(payload)
            )
            let response = await runtime.prepareReferencedImage(
                request,
                readOnlyFileHandle: access.fileHandle,
                client: inProcessIdentity
            )
            let resultPayload = try response.successPayload(for: request)
            guard case .referencedImagePrepared(let result) = resultPayload else {
                throw DaemonXPCContractError.kindMismatch
            }
            return result
        }
    }

    private struct ReadOnlySourceObservationAccess {
        let fileHandle: FileHandle
        let bookmarkData: Data
        let sourceLease: PXECore.LibrarySourceLease
    }

    private func withReadOnlySourceObservation<Result>(
        source: StudioLibrarySource,
        observation: StudioDiscoveredLibraryImage,
        operation: @MainActor (ReadOnlySourceObservationAccess) async throws -> Result
    ) async throws -> Result {
        let coreSource = source.asCore()
        let scopedAccess = try FoundationLibrarySourceAccessResolver().resolve(coreSource)
        defer { scopedAccess.close() }
        let relativePath = try ManagedRelativePath(observation.relativePath)
        guard relativePath.lastComponent == observation.filename,
              observation.filename.lowercased().hasSuffix(".iso") else {
            throw StudioServiceError.invalidImage
        }
        var candidateURL = scopedAccess.rootURL
        for component in relativePath.components {
            candidateURL.appendPathComponent(component, isDirectory: false)
        }
        let bookmark = try candidateURL.bookmarkData(
            options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
            includingResourceValuesForKeys: [
                .fileResourceIdentifierKey,
                .volumeIdentifierKey,
                .contentModificationDateKey,
                .fileSizeKey,
            ],
            relativeTo: nil
        )
        let handle = try Self.openReadOnlyObservation(
            relativePath,
            beneath: scopedAccess.rootURL,
            expectedByteCount: observation.byteCount
        )
        defer { try? handle.close() }
        let lease = try PXECore.LibrarySourceLease.issue(
            source: coreSource,
            observationID: observation.id,
            observationFingerprintSHA256: observation.observationFingerprintSHA256,
            contentSHA256: observation.identity?.contentSHA256,
            verifiedByteCount: observation.byteCount,
            bookmarkSHA256: PXECore.OpaqueBookmarkGrant.digest(bookmark),
            generation: source.revision
        )
        return try await operation(ReadOnlySourceObservationAccess(
            fileHandle: handle,
            bookmarkData: bookmark,
            sourceLease: lease
        ))
    }

    private nonisolated static func openReadOnlyObservation(
        _ relativePath: ManagedRelativePath,
        beneath rootURL: URL,
        expectedByteCount: Int64
    ) throws -> FileHandle {
        var currentDescriptor = Darwin.open(
            rootURL.path,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard currentDescriptor >= 0 else { throw StudioServiceError.invalidImage }
        defer {
            if currentDescriptor >= 0 { _ = Darwin.close(currentDescriptor) }
        }
        for component in relativePath.components.dropLast() {
            let nextDescriptor = component.withCString {
                Darwin.openat(
                    currentDescriptor,
                    $0,
                    O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
                )
            }
            guard nextDescriptor >= 0 else { throw StudioServiceError.invalidImage }
            _ = Darwin.close(currentDescriptor)
            currentDescriptor = nextDescriptor
        }
        guard let filename = relativePath.components.last else {
            throw StudioServiceError.invalidImage
        }
        let fileDescriptor = filename.withCString {
            Darwin.openat(currentDescriptor, $0, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        }
        guard fileDescriptor >= 0 else { throw StudioServiceError.invalidImage }
        var metadata = stat()
        guard fstat(fileDescriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              fcntl(fileDescriptor, F_GETFL) & O_ACCMODE == O_RDONLY,
              Int64(metadata.st_size) == expectedByteCount else {
            _ = Darwin.close(fileDescriptor)
            throw StudioServiceError.invalidImage
        }
        return FileHandle(fileDescriptor: fileDescriptor, closeOnDealloc: true)
    }

    func upsertImageCategory(_ category: PXECore.ImageCategory) async throws -> StudioLibraryTaxonomy {
        _ = try await mutateCatalogMetadata(.upsertCategory(category))
        return try await listLibraryTaxonomy()
    }

    func removeImageCategory(_ id: UUID) async throws -> StudioLibraryTaxonomy {
        _ = try await mutateCatalogMetadata(.removeCategory(id))
        return try await listLibraryTaxonomy()
    }

    func upsertImageTag(_ tag: PXECore.ImageTag) async throws -> StudioLibraryTaxonomy {
        _ = try await mutateCatalogMetadata(.upsertTag(tag))
        return try await listLibraryTaxonomy()
    }

    func removeImageTag(_ id: UUID) async throws -> StudioLibraryTaxonomy {
        _ = try await mutateCatalogMetadata(.removeTag(id))
        return try await listLibraryTaxonomy()
    }

    func applyImageMetadataBulk(_ request: PXECore.ImageMetadataBulkRequest) async throws -> PXECore.ImageMetadataBulkResult {
        try request.validate()
        let payload = try await execute(.bulkMutateImageMetadata(request))
        guard case .imageMetadataBulkMutated(let result) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        try result.validate(for: request)
        return result
    }

    func setProfileEnabled(_ id: UUID, enabled: Bool) async throws -> StudioSnapshot {
        var profile = try await catalogProfile(id: id)
        profile.isEnabled = enabled
        if !enabled { profile.isDefault = false }
        profile.updatedAt = Date()
        _ = try await mutateCatalogMetadata(.upsertProfile(profile))
        return try await refresh()
    }

    func makeDefaultProfile(_ id: UUID) async throws -> StudioSnapshot {
        var profile = try await catalogProfile(id: id)
        profile.isEnabled = true
        profile.isDefault = true
        profile.updatedAt = Date()
        _ = try await mutateCatalogMetadata(.upsertProfile(profile))
        return try await refresh()
    }

    func upsertProfile(_ profile: PXECore.BootProfile) async throws -> StudioSnapshot {
        _ = try await mutateCatalogMetadata(.upsertProfile(profile))
        return try await refresh()
    }

    func removeProfile(id: UUID, expectedRevision: UInt64) async throws -> StudioSnapshot {
        _ = try await mutateCatalogMetadata(.removeProfile(.init(
            id: id,
            expectedRevision: expectedRevision
        )))
        return try await refresh()
    }

    func reorderProfiles(_ order: PXECore.BootProfileOrder) async throws -> StudioSnapshot {
        _ = try await mutateCatalogMetadata(.reorderProfiles(order))
        return try await refresh()
    }

    func runDiagnostics(configuration: StudioServerConfiguration) async throws -> StudioSnapshot {
        let payload = try await execute(.diagnostics(DaemonDiagnosticPayload(
            selectedInterface: configuration.interfaceName,
            address: configuration.address,
            httpPort: configuration.httpPort
        )))
        return await presentCompletedDiagnostics(try snapshotPayload(payload))
    }

    // Local diagnostics can describe the control plane, but their placeholder
    // rows cannot establish the privileged runner's state.
    func presentCompletedDiagnostics(_ local: PXECore.ServiceSnapshot) async -> StudioSnapshot {
        let runnerObservation = await runnerAfterCommand()
        return await adaptWithGemmaAdvisoryHistory(local, runnerObservation: runnerObservation)
    }

    func heartbeat() async throws -> StudioSnapshot {
        try await readStatus(renewingLease: true)
    }

    // The local clock and revision cannot order replies from the runner.
    // A delayed read must not acquire a fresh timestamp from the local lane.
    private func readStatus(renewingLease: Bool) async throws -> StudioSnapshot {
        try await statusReads.perform { ticket in
            var confirmStopped = false
            var runnerObservation = try await observeRunner {
                guard renewingLease else { return try await runner.refreshSnapshot() }
                do {
                    return try await runner.heartbeat()
                } catch let error as PXECore.ServiceErrorDTO
                    where error.code == "leaseRejected" || error.code == "cancelled" {
                    confirmStopped = true
                    throw error
                }
            }
            try statusReads.check(ticket)
            let payload = try await execute(.snapshot(PXECore.SnapshotRequest()))
            let local = try snapshotPayload(payload)
            try statusReads.check(ticket)
            // A heartbeat crossing Stop can be retired. A stopped runner rejects
            // renewals, so confirm idle with one authorized read before reporting it.
            if confirmStopped, local.state == .stopped, !Task.isCancelled {
                runnerObservation = try await observeRunner {
                    let refreshed = try await runner.refreshSnapshot()
                    return try requireStoppedRunner(refreshed)
                }
            }
            try statusReads.check(ticket)
            await refreshGemmaAdvisoryHistory()
            try statusReads.check(ticket)
            return adapt(local, runnerObservation: runnerObservation)
        }
    }

    func prepareForApplicationTermination() {
        runner.prepareForApplicationTermination()
    }

    // MARK: - Helpers

    private var inProcessIdentity: DaemonXPCClientIdentity {
        runtime.inProcessClientIdentity
    }

    private func mutateCatalogMetadata(
        _ mutation: PXECore.CatalogMetadataMutation
    ) async throws -> PXECore.CatalogMetadataMutationReceipt {
        try mutation.validateForPersistence()
        let payload = try await execute(.mutateCatalogMetadata(
            .init(mutation: mutation)
        ))
        guard case .catalogMetadataMutated(let receipt) = payload else {
            throw DaemonXPCContractError.kindMismatch
        }
        return receipt
    }

    private func catalogProfile(id: UUID) async throws -> PXECore.BootProfile {
        if let profile = try await catalogProfiles().first(where: { $0.id == id }) {
            return profile
        }
        throw StudioServiceError.profileUnavailable
    }

    private func catalogProfiles() async throws -> [PXECore.BootProfile] {
        try await collectCatalogPages(kind: .profiles) { page in
            guard case .profiles(let profiles) = page.values else {
                throw DaemonXPCContractError.kindMismatch
            }
            return profiles
        }.flatMap { $0 }
    }

    private func collectCatalogPages<Value>(
        kind: PXECore.CatalogMetadataKind,
        extract: (PXECore.CatalogMetadataPage) throws -> Value
    ) async throws -> [Value] {
        var cursor: PXECore.CatalogMetadataCursor?
        var result: [Value] = []
        repeat {
            let request = PXECore.CatalogMetadataListingRequest(kind: kind, cursor: cursor)
            let payload = try await execute(.listCatalogMetadata(request))
            guard case .catalogMetadataListed(let page) = payload else {
                throw DaemonXPCContractError.kindMismatch
            }
            try page.validate(for: request)
            result.append(try extract(page))
            cursor = page.nextCursor
        } while cursor != nil
        return result
    }
}
