import Foundation
import Testing
@testable import PXEStudioApp
@testable import PXEServiceKit
import PXECore

@MainActor
@Suite("In-process service facade", .serialized)
struct InProcessStudioServiceTests {
    private enum RootFixture {
        case initialized
        case absent
        case conflict
    }

    private func makeService(
        runner: PrivilegedRunnerStub = PrivilegedRunnerStub(),
        rootFixture: RootFixture = .initialized
    ) throws -> (InProcessStudioService, URL) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-inprocess-facade-\(UUID().uuidString)", isDirectory: true)
        switch rootFixture {
        case .initialized:
            let state = root.appendingPathComponent("State", isDirectory: true)
            try FileManager.default.createDirectory(
                at: state,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o700],
                ofItemAtPath: state.path
            )
            try Data("{}".utf8).write(
                to: state.appendingPathComponent("data-root-migration.json"),
                options: .atomic
            )
        case .absent:
            break
        case .conflict:
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        }
        return (InProcessStudioService(baseRoot: root, runner: runner), root)
    }

    @Test("snapshot round-trips through the in-process facade")
    func snapshotRoundTrips() async throws {
        let (service, _) = try makeService()
        let snapshot = try await service.refreshSnapshot()
        #expect(snapshot.phase == .offline)
        #expect(snapshot.images.isEmpty)
        #expect(snapshot.connectionState == .available)
    }

    @Test("the app seeds itself as the management owner of its root")
    func ownerIsSeeded() async throws {
        let (service, root) = try makeService()
        _ = try await service.refreshSnapshot()
        let store = ManagementPolicyStore(
            databaseURL: root.appendingPathComponent("State/management.sqlite3")
        )
        let owner = try await store.loadOwner()
        #expect(owner != nil)
        #expect(owner?.authorizationKind == "in-process-local-owner")
        #expect(owner?.userIdentifier == geteuid())
    }

    @Test("catalog mutation round-trips through the in-process facade")
    func catalogMutationRoundTrips() async throws {
        let (service, _) = try makeService()
        let category = PXECore.ImageCategory(
            id: UUID(),
            name: "Test category",
            sortOrder: 1,
            createdAt: Date(),
            updatedAt: Date()
        )
        let taxonomy = try await service.upsertImageCategory(category)
        #expect(taxonomy.categories.contains { $0.id == category.id })
    }

    @Test("the control plane remains in-process when retired overrides are supplied")
    func controlPlaneIsAlwaysInProcess() {
        let retiredOverride = StudioServiceEnvironment.makeDefault(
            environment: ["PXEASE_XPC_LANE": "1"]
        )
        #expect(retiredOverride is InProcessStudioService)
        let inProcess = StudioServiceEnvironment.makeDefault(environment: [:])
        #expect(inProcess is InProcessStudioService)
        #expect(!inProcess.requiresEnabledHelper)
        #expect(inProcess.requiresEnabledRunner)
        #expect(inProcess.modeDescription.contains("privileged data-plane runner"))
    }

    @Test("migration failure blocks fresh state and remains retryable")
    func migrationFailureBlocksFreshStateAndRetries() async throws {
        let runner = PrivilegedRunnerStub()
        runner.prepareDataRootHandler = { _ in
            if runner.dataRootPreparationCount == 1 {
                throw RunnerTestError.migrationFailed
            }
            return .legacyRootAbsent
        }
        let (service, root) = try makeService(runner: runner, rootFixture: .absent)

        await #expect(throws: RunnerTestError.self) {
            try await service.refreshSnapshot()
        }
        #expect(!FileManager.default.fileExists(
            atPath: root.appendingPathComponent("State/management.sqlite3").path
        ))

        let snapshot = try await service.refreshSnapshot()
        #expect(snapshot.phase == .offline)
        #expect(runner.dataRootPreparationCount == 2)
        #expect(FileManager.default.fileExists(
            atPath: root.appendingPathComponent("State/management.sqlite3").path
        ))
    }

    @Test("typed migrated outcome permits owner seeding only after durable target appears")
    func migratedOutcomePermitsInitialization() async throws {
        let runner = PrivilegedRunnerStub()
        runner.prepareDataRootHandler = { targetRoot in
            let state = targetRoot.appendingPathComponent("State", isDirectory: true)
            try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)
            try Data("{}".utf8).write(
                to: state.appendingPathComponent("data-root-migration.json"),
                options: .atomic
            )
            return .migrated
        }
        let (service, root) = try makeService(runner: runner, rootFixture: .absent)

        let category = PXECore.ImageCategory(
            id: UUID(),
            name: "Migrated root",
            sortOrder: 0,
            createdAt: Date(),
            updatedAt: Date()
        )
        _ = try await service.upsertImageCategory(category)

        #expect(runner.dataRootPreparationCount == 1)
        let store = ManagementPolicyStore(
            databaseURL: root.appendingPathComponent("State/management.sqlite3")
        )
        #expect(try await store.loadOwner() != nil)
    }

    @Test("data-root classification distinguishes missing, initialized, and conflicting targets")
    func dataRootClassificationIsFailClosed() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-inprocess-migration-sentinel-\(UUID().uuidString)", isDirectory: true)
        #expect(InProcessStudioService.shouldAttemptDataRootMigration(at: root))

        // The migration is an exclusive-create transaction. An existing empty
        // root is a conflict, not permission to initialize fresh state.
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        #expect(!InProcessStudioService.shouldAttemptDataRootMigration(at: root))

        let catalog = root.appendingPathComponent("Library/catalog.sqlite3")
        try FileManager.default.createDirectory(
            at: catalog.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("catalog".utf8).write(to: catalog)
        #expect(!InProcessStudioService.shouldAttemptDataRootMigration(at: root))
    }

    @Test("target conflict never calls migration or creates fresh management state")
    func targetConflictBlocksFreshState() async throws {
        let runner = PrivilegedRunnerStub()
        let (service, root) = try makeService(runner: runner, rootFixture: .conflict)

        await #expect(throws: InProcessDataRootInitializationError.self) {
            try await service.refreshSnapshot()
        }

        #expect(runner.dataRootPreparationCount == 0)
        #expect(!FileManager.default.fileExists(
            atPath: root.appendingPathComponent("State/management.sqlite3").path
        ))
    }

    @Test("cancelled migration leaves initialization retryable without fresh state")
    func cancelledMigrationIsRetryable() async throws {
        let runner = PrivilegedRunnerStub()
        runner.prepareDataRootHandler = { _ in
            if runner.dataRootPreparationCount == 1 {
                throw CancellationError()
            }
            return .legacyRootAbsent
        }
        let (service, root) = try makeService(runner: runner, rootFixture: .absent)

        await #expect(throws: CancellationError.self) {
            try await service.refreshSnapshot()
        }
        #expect(!FileManager.default.fileExists(
            atPath: root.appendingPathComponent("State/management.sqlite3").path
        ))

        _ = try await service.refreshSnapshot()
        #expect(runner.dataRootPreparationCount == 2)
    }

    @Test("concurrent commands share one migration and owner-seeding operation")
    func concurrentCommandsShareInitialization() async throws {
        let runner = PrivilegedRunnerStub()
        let gate = MigrationPreparationGate()
        runner.prepareDataRootHandler = { _ in
            await gate.blockUntilReleased()
            return .legacyRootAbsent
        }
        let (service, root) = try makeService(runner: runner, rootFixture: .absent)

        let first = Task { @MainActor in try await service.refreshSnapshot() }
        await gate.waitUntilBlocked()
        let second = Task { @MainActor in try await service.refreshSnapshot() }
        await Task.yield()
        await gate.release()

        _ = try await first.value
        _ = try await second.value
        #expect(runner.dataRootPreparationCount == 1)

        let store = ManagementPolicyStore(
            databaseURL: root.appendingPathComponent("State/management.sqlite3")
        )
        #expect(try await store.loadOwner() != nil)
    }

    @Test("runner snapshots skip unsupported control-plane enrichment")
    func runnerSnapshotsSkipControlPlaneEnrichment() {
        let runner = ProductionStudioService(snapshotEnrichmentMode: .runnerSurface)
        let fullControlPlane = ProductionStudioService()
        #expect(!runner.includesControlPlaneSnapshotEnrichment)
        #expect(fullControlPlane.includesControlPlaneSnapshotEnrichment)
    }

    @Test("source-observation paths reject invalid source state")
    func sourceObservationPathsRejectInvalidState() async throws {
        let (service, _) = try makeService()
        // An empty bookmark cannot be resolved: the path validates the source
        // state first and fails closed with the invalid-image error.
        let source = StudioLibrarySource(
            name: "Test source",
            isEnabled: true,
            bookmarkData: Data(),
            bookmarkSHA256: "empty",
            folderDisplayHint: "/tmp",
            createdAt: Date(),
            updatedAt: Date(),
            availability: .available,
            errorCode: nil,
            errorMessage: nil,
            volumeIdentifierHint: nil,
            bookmarkIsStale: false,
            accessPolicy: .persistedBookmark,
            isAccessReleased: false,
            sortOrder: nil,
            revision: 1
        )
        let coreObservation = PXECore.DiscoveredLibraryImage(
            id: UUID(),
            sourceID: source.id,
            relativePath: "image.iso",
            filename: "image.iso",
            byteCount: 0,
            modificationDate: Date()
        )
        let observation = StudioDiscoveredLibraryImage(
            core: coreObservation,
            sourceName: source.name
        )
        await #expect(throws: LibrarySourceAccessError.self) {
            try await service.reconcileLibrarySourceObservation(
                source: source,
                observation: observation
            )
        }
    }

    @Test("runner heartbeat failure leaves local control-plane truth available but runner services unavailable")
    func heartbeatMarksRunnerUnavailable() async throws {
        let runner = PrivilegedRunnerStub()
        runner.heartbeatError = RunnerTestError.heartbeatFailed
        let (service, _) = try makeService(runner: runner)
        let snapshot = try await service.heartbeat()
        #expect(snapshot.phase == .degraded)
        #expect(snapshot.connectionState == .available)
        #expect(snapshot.services.first { $0.kind == .http }?.observationAvailability == .available)
        #expect(snapshot.services.first { $0.kind == .proxyDHCP }?.observationAvailability == .unavailable)
        #expect(snapshot.services.first { $0.kind == .tftp }?.observationAvailability == .unavailable)
        #expect(snapshot.statusMessage?.contains("runner observation is unavailable") == true)
    }

    @Test("runner refresh failure never projects its services as stopped or healthy")
    func refreshMarksRunnerUnavailable() async throws {
        let runner = PrivilegedRunnerStub()
        runner.refreshError = RunnerTestError.refreshFailed
        let (service, _) = try makeService(runner: runner)

        let snapshot = try await service.refreshSnapshot()

        #expect(snapshot.connectionState == .available)
        #expect(snapshot.phase == .degraded)
        #expect(snapshot.services.filter { $0.kind == .proxyDHCP || $0.kind == .tftp }
            .allSatisfy { $0.lifecycle == .unavailable && $0.observationAvailability == .unavailable })
    }

    @Test("normal Stop uses only ordinary runner Stop and confirms both lanes")
    func stopConfirmsBothLanesWithoutClear() async throws {
        let runner = PrivilegedRunnerStub()
        let (service, _) = try makeService(runner: runner)

        let stopped = try await service.stop()

        #expect(stopped.phase == .offline)
        #expect(runner.calls == ["stop"])
    }

    @Test("maintenance uses local maintenance Stop followed by ordinary runner Stop")
    func maintenanceUsesOrdinaryRunnerStop() async throws {
        let runner = PrivilegedRunnerStub()
        let (service, _) = try makeService(runner: runner)

        let stopped = try await service.prepareForHelperMaintenance()

        #expect(stopped.phase == .offline)
        #expect(runner.calls == ["stop"])
    }

    @Test("runner Stop failure is surfaced and the composite never claims Offline")
    func runnerStopFailureIsSurfaced() async throws {
        let runner = PrivilegedRunnerStub()
        runner.stopError = RunnerTestError.stopFailed
        let (service, _) = try makeService(runner: runner)

        await #expect(throws: InProcessCompositeLifecycleError.self) {
            try await service.stop()
        }

        #expect(runner.calls == ["stop"])
        #expect(service.initialSnapshot.phase == .degraded)
        #expect(service.initialSnapshot.statusMessage?.contains("Cleanup is unconfirmed") == true)
    }

    @Test("local Stop failure still attempts runner Stop")
    func localStopFailureStillAttemptsRunnerStop() async {
        var calls: [String] = []
        do {
            _ = try await InProcessCompositeLifecycle.stop(operation: "Stop") {
                calls.append("local")
                throw RunnerTestError.localStopFailed
            } runnerStop: {
                calls.append("runner")
                return PrivilegedRunnerStub.offlineSnapshot()
            }
            Issue.record("Expected composite Stop to fail")
        } catch let error as InProcessCompositeLifecycleError {
            #expect(error.errorDescription?.contains("local runtime Stop") == true)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
        #expect(calls == ["local", "runner"])
    }

    @Test("both Stop failures are aggregated after both cleanup attempts")
    func bothStopFailuresAreAggregated() async {
        var calls: [String] = []
        do {
            _ = try await InProcessCompositeLifecycle.stop(operation: "Stop") {
                calls.append("local")
                throw RunnerTestError.localStopFailed
            } runnerStop: {
                calls.append("runner")
                throw RunnerTestError.stopFailed
            }
            Issue.record("Expected composite Stop to fail")
        } catch let error as InProcessCompositeLifecycleError {
            #expect(error.cleanupFailures.count == 2)
            #expect(error.errorDescription?.contains("local runtime Stop") == true)
            #expect(error.errorDescription?.contains("privileged runner Stop") == true)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
        #expect(calls == ["local", "runner"])
    }

    @Test("failed Start preserves the primary error and aggregates rollback failure")
    func failedStartAggregatesRollbackFailure() async {
        var calls: [String] = []
        do {
            _ = try await InProcessCompositeLifecycle.start {
                calls.append("start")
                throw RunnerTestError.startFailed
            } localRollback: {
                calls.append("localRollback")
                throw RunnerTestError.localStopFailed
            } runnerRollback: {
                calls.append("runnerRollback")
                return PrivilegedRunnerStub.offlineSnapshot()
            }
            Issue.record("Expected Start to fail")
        } catch let error as InProcessCompositeLifecycleError {
            #expect(error.primaryFailure?.contains("primary Start failed") == true)
            #expect(error.cleanupFailures.count == 1)
            #expect(error.errorDescription?.contains("local runtime Stop") == true)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
        #expect(calls == ["start", "localRollback", "runnerRollback"])
    }

    @Test("combined readiness requires current HTTP, ProxyDHCP, and TFTP evidence")
    func combinedReadinessRequiresAllDataPlaneRoles() {
        func service(
            _ kind: StudioServiceKind,
            lifecycle: PXECore.ServiceComponentLifecycle = .running,
            availability: StudioObservationAvailability = .available
        ) -> StudioServiceState {
            StudioServiceState(
                kind: kind,
                lifecycle: lifecycle,
                processIdentifier: 100,
                bindEndpoints: [],
                observedAt: Date(),
                lastTransitionAt: Date(),
                lastError: nil,
                activeGeneration: nil,
                healthEvidence: [],
                observationAvailability: availability
            )
        }
        let healthy = [service(.proxyDHCP), service(.tftp), service(.http), service(.smb, lifecycle: .stopped)]
        #expect(InProcessStudioService.combinedPhase(backendState: .running, services: healthy) == .online)

        var starting = healthy
        starting[1] = service(.tftp, lifecycle: .starting)
        #expect(InProcessStudioService.combinedPhase(backendState: .running, services: starting) == .starting)

        var stale = healthy
        stale[0] = service(.proxyDHCP, availability: .stale)
        #expect(InProcessStudioService.combinedPhase(backendState: .running, services: stale) == .degraded)

        #expect(InProcessStudioService.combinedPhase(backendState: .stopped, services: healthy) == .degraded)
        let stopped = [
            service(.proxyDHCP, lifecycle: .stopped),
            service(.tftp, lifecycle: .stopped),
            service(.http, lifecycle: .stopped),
            service(.smb, lifecycle: .stopped),
        ]
        #expect(InProcessStudioService.combinedPhase(backendState: .stopped, services: stopped) == .offline)
    }
}

@MainActor
private final class PrivilegedRunnerStub: PrivilegedRunnerServicing {
    var calls: [String] = []
    var refreshError: (any Error)?
    var heartbeatError: (any Error)?
    var stopError: (any Error)?
    var prepareDataRootHandler: (@MainActor (URL) async throws -> PXECore.DataRootMigrationDisposition)?
    var dataRootPreparationCount = 0
    var snapshot = offlineSnapshot()

    static func offlineSnapshot() -> StudioSnapshot {
        var snapshot = StudioSnapshot.empty
        snapshot.connectionState = .available
        snapshot.phase = .offline
        snapshot.authoritativeActiveWorkCount = 0
        snapshot.activeTransferTelemetryAvailability = .available
        snapshot.sessionTelemetryAvailability = .available
        snapshot.generatedAt = Date()
        snapshot.services = StudioServiceKind.allCases.map {
            StudioServiceState(
                kind: $0,
                lifecycle: .stopped,
                processIdentifier: nil,
                bindEndpoints: [],
                observedAt: Date(),
                lastTransitionAt: Date(),
                lastError: nil,
                activeGeneration: nil,
                healthEvidence: [],
                observationAvailability: .available
            )
        }
        return snapshot
    }

    func start(
        configuration _: StudioServerConfiguration,
        hostsProxyDHCPForUserAccount _: DaemonUserAccount?
    ) async throws -> StudioSnapshot {
        calls.append("start")
        return snapshot
    }

    func stop() async throws -> StudioSnapshot {
        calls.append("stop")
        if let stopError { throw stopError }
        return snapshot
    }

    func installMiniTFTPPayload(
        manifest _: MiniTFTPPayloadManifest,
        payloadRoot _: URL
    ) async throws -> MiniTFTPPayloadInstallResult {
        throw RunnerTestError.unimplemented
    }

    func refreshSnapshot() async throws -> StudioSnapshot {
        calls.append("refresh")
        if let refreshError { throw refreshError }
        return snapshot
    }

    func prepareDataRoot(
        at targetRoot: URL
    ) async throws -> PXECore.DataRootMigrationDisposition {
        dataRootPreparationCount += 1
        calls.append("prepareDataRoot")
        if let prepareDataRootHandler {
            return try await prepareDataRootHandler(targetRoot)
        }
        return .legacyRootAbsent
    }

    func launchTestClient(
        interfaceName _: String,
        firmware _: PXECore.FirmwareMode,
        diskMegabytes _: Int,
        displayCocoa _: Bool
    ) async throws -> PXECore.TestClientStatus {
        .init(running: false)
    }

    func stopTestClient() async throws -> PXECore.TestClientStatus {
        .init(running: false)
    }

    func testClientStatus() async throws -> PXECore.TestClientStatus {
        .init(running: false)
    }

    func heartbeat() async throws -> StudioSnapshot {
        calls.append("heartbeat")
        if let heartbeatError { throw heartbeatError }
        return snapshot
    }

    func prepareForApplicationTermination() {
        calls.append("prepareForTermination")
    }
}

private enum RunnerTestError: LocalizedError {
    case unimplemented
    case startFailed
    case localStopFailed
    case stopFailed
    case refreshFailed
    case heartbeatFailed
    case migrationFailed

    var errorDescription: String? {
        switch self {
        case .unimplemented: "Unimplemented runner test operation."
        case .startFailed: "The primary Start failed."
        case .localStopFailed: "The local runtime Stop failed."
        case .stopFailed: "The runner Stop failed."
        case .refreshFailed: "The runner refresh failed."
        case .heartbeatFailed: "The runner heartbeat failed."
        case .migrationFailed: "The data-root migration failed."
        }
    }
}

private actor MigrationPreparationGate {
    private var isBlocked = false
    private var isReleased = false
    private var blockedWaiters: [CheckedContinuation<Void, Never>] = []
    private var releaseWaiters: [CheckedContinuation<Void, Never>] = []

    func blockUntilReleased() async {
        isBlocked = true
        blockedWaiters.forEach { $0.resume() }
        blockedWaiters.removeAll()
        guard !isReleased else { return }
        await withCheckedContinuation { continuation in
            releaseWaiters.append(continuation)
        }
    }

    func waitUntilBlocked() async {
        guard !isBlocked else { return }
        await withCheckedContinuation { continuation in
            blockedWaiters.append(continuation)
        }
    }

    func release() {
        isReleased = true
        releaseWaiters.forEach { $0.resume() }
        releaseWaiters.removeAll()
    }
}
