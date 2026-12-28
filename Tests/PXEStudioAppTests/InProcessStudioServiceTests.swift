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

    @Test("mini-TFTP receipts require a valid install and explicit evidence", arguments: [false, true], [false, true])
    func miniTFTPEvidence(capturing: Bool, requested: Bool) throws {
        let root = URL(fileURLWithPath: "/fixture/operator/TFTP", isDirectory: true)
        let manifest = MiniTFTPPayloadManifest(entries: [
            try .init(relativePath: "fixture.bin", sha256: String(repeating: "a", count: 64), byteCount: 7)
        ])
        let start = DaemonStartPayload(
            interfaceName: "en7", address: "192.0.2.1",
            qualificationCapture: capturing ? .init(imageID: UUID(), firmware: .uefiX64) : nil,
            proxyDHCPHostedByRunner: true
        )
        func evidence(_ receipt: MiniTFTPPayloadInstallResult) throws -> Data? {
            try StudioQualificationEvidence.$current.withValue(requested ? .record : .silent) {
                try InProcessStudioService.validatedMiniTFTPEvidence(
                    for: start, tftpRoot: root, manifest: manifest, receipt: receipt
                )
            }
        }

        let invalid = [
            MiniTFTPPayloadInstallResult(boundPort: 70, entryCount: 1, totalPayloadBytes: 7),
            .init(boundPort: 69, entryCount: 2, totalPayloadBytes: 7),
            .init(boundPort: 69, entryCount: 1, totalPayloadBytes: 8)
        ]
        for receipt in invalid {
            #expect(throws: ServiceError.self) { try evidence(receipt) }
        }
        let valid = MiniTFTPPayloadInstallResult(boundPort: 69, entryCount: 1, totalPayloadBytes: 7)
        let line = try evidence(valid)
        guard capturing, requested else {
            #expect(line == nil)
            return
        }
        struct Record: Decodable {
            let schemaVersion: Int
            let capturedAt: Date
            let payloadRoot: String
            let manifest: MiniTFTPPayloadManifest
            let receipt: MiniTFTPPayloadInstallResult
        }
        let bytes = try #require(line)
        let prefix = "qualification-capture: mini-tftp-installed=".utf8
        #expect(bytes.starts(with: prefix))
        #expect(bytes.last == 10)
        #expect(bytes.filter { $0 == 10 }.count == 1)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let record = try decoder.decode(Record.self, from: bytes.dropFirst(prefix.count))
        #expect(record.schemaVersion == 1)
        #expect(record.payloadRoot == root.standardizedFileURL.path)
        #expect(record.manifest == manifest)
        #expect(record.receipt == valid)
    }

    @Test("a lost or invalid first Windows reply leaves cleanup unconfirmed")
    func windowsFirstReplyUnconfirmed() {
        let failures: [any Error] = [
            DaemonXPCContractError.kindMismatch,
            DaemonXPCContractError.correlationMismatch,
            DaemonXPCContractError.deadlineExceeded,
            DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Fixture")),
            ServiceError.invalidConfiguration("Expired fixture challenge"),
            ServiceErrorDTO(code: "windowsSMBCleanupIncomplete", message: "Fixture"),
        ]
        for failure in failures {
            let result = PrivilegedWindowsSMBSessionAdmissionProvider.initialChallengeFailure(failure)
            #expect(result as? WindowsSMBSessionAdmissionFailure == .cleanupIncomplete)
        }
    }

    @Test("a Windows refusal, stage failure or cancellation keeps its original meaning")
    func windowsFirstReplyExplicitFailure() {
        let refusal = ServiceErrorDTO(code: "windowsSMBProviderUnavailable", message: "Fixture")
        let stage = WindowsSMBPreparationFailure(stage: .publicationSnapshot)
        let failure = PrivilegedWindowsSMBSessionAdmissionProvider.initialChallengeFailure
        #expect(failure(refusal) as? ServiceErrorDTO == refusal)
        #expect(failure(ServiceErrorDTO(code: stage.serviceErrorCode, message: "Fixture"))
                as? WindowsSMBPreparationFailure == stage)
        #expect(failure(CancellationError()) is CancellationError)
    }

    private func makeService(
        runner: PrivilegedRunnerStub = PrivilegedRunnerStub(),
        rootFixture: RootFixture = .initialized,
        gemmaAssistanceController: GemmaAssistanceController? = nil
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
        return (
            InProcessStudioService(
                baseRoot: root,
                runner: runner,
                gemmaAssistanceController: gemmaAssistanceController
            ),
            root
        )
    }

    @Test("configured storage uses this service root rather than an obsolete privileged path")
    func configuredStorageUsesCurrentRoot() throws {
        let (service, root) = try makeService()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(service.managedLibraryURL == root.appendingPathComponent("Library", isDirectory: true))
        let model = StudioAppModel(service: service)
        #expect(model.libraryLocation == root.appendingPathComponent("Library", isDirectory: true).path)
    }

    @Test("storage status reads the current library without requesting the unavailable runner")
    func storageReadDoesNotRequestRunner() async throws {
        let runner = PrivilegedRunnerStub()
        runner.refreshError = RunnerTestError.refreshFailed
        let (service, root) = try makeService(runner: runner)
        defer { try? FileManager.default.removeItem(at: root) }
        let libraryRoot = root.appendingPathComponent("Library", isDirectory: true)
        try FileManager.default.createDirectory(at: libraryRoot, withIntermediateDirectories: true)
        _ = try ManagedLibrary(root: libraryRoot, mounter: nil)
        // Finish initial local owner/catalog setup before taking the read-only
        // checkpoint. Initialization is not claimed to be a filesystem read.
        _ = try await service.listLibrarySources()
        let catalog = CatalogStore(catalogURL: libraryRoot.appendingPathComponent("catalog.sqlite3"))
        let before = try await catalog.load()
        runner.calls.removeAll()

        let status = try await service.bootPayloadStorageStatus()

        #expect(status.capacityRoot == libraryRoot.standardizedFileURL)
        #expect(status.volume.volumeURL != nil)
        #expect(status.budget.minimumFreeSpaceReserveBytes == BootPayloadStorageBudget.defaultMinimumFreeSpaceReserveBytes)
        #expect(runner.calls.isEmpty)
        #expect(runner.dataRootPreparationCount == 0)
        #expect(try await catalog.load().revision == before.revision)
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

    @Test("a retired heartbeat confirms idle once and never assumes the runner stopped",
          arguments: ["leaseRejected", "cancelled", "busy"])
    func retiredHeartbeatRequiresIdleEvidence(code: String) async throws {
        let runner = PrivilegedRunnerStub()
        runner.heartbeatError = PXECore.ServiceErrorDTO(code: code, message: "Injected heartbeat failure.")
        let (service, _) = try makeService(runner: runner)
        let observed = try await service.heartbeat()
        if code == "busy" {
            #expect(observed.phase == .degraded)
            #expect(runner.calls == ["heartbeat"])
            return
        }
        #expect(observed.phase == .offline)
        #expect(runner.calls == ["heartbeat", "refresh"])

        runner.refreshError = RunnerTestError.refreshFailed
        let unconfirmed = try await service.heartbeat()
        #expect(unconfirmed.phase == .degraded)
        #expect(runner.calls == ["heartbeat", "refresh", "heartbeat", "refresh"])
        #expect(unconfirmed.services.first { $0.kind == .proxyDHCP }?.observationAvailability == .unavailable)
        #expect(unconfirmed.services.first { $0.kind == .tftp }?.observationAvailability == .unavailable)

        runner.refreshError = nil
        let proxy = try #require(runner.snapshot.services.firstIndex { $0.kind == .proxyDHCP })
        runner.snapshot.services[proxy].processIdentifier = 999
        let residual = try await service.heartbeat()
        #expect(residual.phase == .degraded)
        #expect(runner.calls == ["heartbeat", "refresh", "heartbeat", "refresh", "heartbeat", "refresh"])
    }

    @Test("A delayed refresh cannot replace a newer runner heartbeat", arguments: [false, true])
    func delayedRunnerObservation(cancelled: Bool) async throws {
        let runner = PrivilegedRunnerStub()
        let (service, root) = try makeService(runner: runner)
        defer {
            runner.refreshHandler = nil
            try? FileManager.default.removeItem(at: root)
        }
        // The delayed success would incorrectly confirm Offline after a
        // newer runner failure. A retired read must not degrade fresh idle.
        if !cancelled { runner.heartbeatError = RunnerTestError.heartbeatFailed }
        runner.refreshHandler = {
            let delayed = runner.snapshot
            _ = try await service.heartbeat()
            if cancelled { throw CancellationError() }
            return delayed
        }
        await #expect(throws: CancellationError.self) {
            _ = try await service.refreshSnapshot()
        }
        #expect(runner.calls == ["refresh", "heartbeat"])
        #expect(service.initialSnapshot.phase == (cancelled ? .offline : .degraded))
        #expect(service.initialSnapshot.connectionState == .available)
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
        let (service, root) = try makeService(runner: runner)
        defer { try? FileManager.default.removeItem(at: root) }

        let stopped = try await service.stop()

        #expect(stopped.phase == .offline)
        #expect(runner.calls == ["stop"])
        #expect(stopped.activeSessionCount == 0)
        #expect(stopped.authoritativeActiveWorkCount == 0)
        #expect(stopped.activeTransferTelemetryAvailability == .available)

        let ordinary = try await service.refreshSnapshot()
        #expect(ordinary.sessionTelemetryAvailability == .unavailable)
        #expect(ordinary.activeSessionCount == nil)
    }

    @Test("runner Stop uses exact component residue instead of unavailable aggregate telemetry")
    func stopAcceptsRunnerOnlyUnavailableAggregateTelemetry() async throws {
        let runner = PrivilegedRunnerStub()
        runner.snapshot.authoritativeActiveWorkCount = nil
        runner.snapshot.activeTransferTelemetryAvailability = .unavailable
        runner.snapshot.sessionTelemetryAvailability = .unavailable
        let (service, _) = try makeService(runner: runner)

        let stopped = try await service.stop()

        #expect(stopped.phase == .offline)
        #expect(runner.calls == ["stop"])
    }

    @Test("runner Stop rejects residual process evidence")
    func stopRejectsRunnerProcessResidue() async throws {
        let runner = PrivilegedRunnerStub()
        let proxyIndex = try #require(
            runner.snapshot.services.firstIndex { $0.kind == .proxyDHCP }
        )
        runner.snapshot.services[proxyIndex].processIdentifier = 999
        let (service, _) = try makeService(runner: runner)

        await #expect(throws: InProcessCompositeLifecycleError.self) {
            try await service.stop()
        }

        #expect(runner.calls == ["stop"])
        #expect(service.initialSnapshot.phase == .degraded)
    }

    @Test("maintenance uses local maintenance Stop followed by ordinary runner Stop")
    func maintenanceUsesOrdinaryRunnerStop() async throws {
        let runner = PrivilegedRunnerStub()
        let (service, root) = try makeService(runner: runner)
        defer { try? FileManager.default.removeItem(at: root) }

        let stopped = try await service.prepareForHelperMaintenance()

        #expect(stopped.phase == .offline)
        #expect(runner.calls == ["stop"])
        #expect(stopped.activeSessionCount == 0)
        #expect(stopped.authoritativeActiveWorkCount == 0)
        #expect(stopped.activeTransferTelemetryAvailability == .available)

        let ordinary = try await service.refreshSnapshot()
        #expect(ordinary.sessionTelemetryAvailability == .unavailable)
        #expect(ordinary.activeSessionCount == nil)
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

    @Test("Gemma assistance starts disabled and unknown with one shared controller")
    func gemmaAssistanceStartsClosed() async throws {
        let classifier = InProcessGemmaCountingClassifier()
        let controller = GemmaAssistanceController(
            classifier: classifier,
            modelProbe: { .unknown() }
        )
        let (service, _) = try makeService(gemmaAssistanceController: controller)

        #expect(service.gemmaAssistanceControllerForTesting === controller)
        #expect(controller.modelIdentity == nil)
        #expect(try await controller.classify(gemmaEvidenceBundle()) == nil)
        #expect(classifier.counts == .init(classifications: 0, failureInterpretations: 0))

        let status = try await service.gemmaAssistanceStatus()
        #expect(status.policy == .disabled)
        #expect(status.availability == .unknown)
        #expect(status.modelIdentity == nil)
        #expect(!status.permitsModelInvocation)
    }

    @Test("passive in-process policy status does not inspect model readiness")
    func passiveGemmaPolicyStatusDoesNotInspectPayload() async throws {
        let classifier = InProcessGemmaCountingClassifier()
        let controller = GemmaAssistanceController(
            classifier: classifier,
            modelProbe: {
                Issue.record("Passive policy status must not inspect the bundled model payload.")
                return .unknown()
            }
        )
        let (service, root) = try makeService(gemmaAssistanceController: controller)
        defer { try? FileManager.default.removeItem(at: root) }

        let first = try await service.gemmaAssistancePolicyStatus()
        let repeated = try await service.gemmaAssistancePolicyStatus()
        #expect(first == repeated)
        #expect(first.policy == .disabled)
        #expect(first.availability == .unknown)
        #expect(first.revision == 1)
        #expect(first.modelIdentity == nil)
        #expect(!first.permitsModelInvocation)
        #expect(classifier.counts == .init(classifications: 0, failureInterpretations: 0))
    }

    @Test("in-process saved On restoration does not inspect model readiness")
    func savedGemmaPolicyRestorationIsPassive() async throws {
        let controller = GemmaAssistanceController(
            classifier: InProcessGemmaCountingClassifier(),
            modelProbe: {
                Issue.record("Saved-policy restoration must not inspect model readiness.")
                return .unknown()
            }
        )
        let (service, root) = try makeService(gemmaAssistanceController: controller)
        defer { try? FileManager.default.removeItem(at: root) }
        let observed = try await service.gemmaAssistancePolicyStatus()
        let restored = try await service.restoreGemmaAssistancePolicy(.init(
            policy: .enabled, expectedRevision: observed.revision
        ))
        #expect(restored.policy == .enabled)
        #expect(restored.availability == .unknown)
        #expect(restored.modelIdentity == nil)
        #expect(!restored.permitsModelInvocation)
        let repeated = try await service.gemmaAssistancePolicyStatus()
        #expect(repeated == restored)
    }

    @Test("explicit readiness status and enabling verify the production payload without inference")
    func explicitStatusAndEnablingDoNotInvokeInference() async throws {
        let identity = String(repeating: "d", count: 64)
        let payload = gemmaPayload(compositeIdentity: identity)
        let readinessProbe = InProcessGemmaModelReadinessProbe(payloadProvider: { payload })
        let classifier = InProcessGemmaCountingClassifier()
        let controller = InProcessStudioService.makeProductionGemmaAssistanceController(
            readinessProbe: readinessProbe, classifier: classifier
        )
        let (service, _) = try makeService(gemmaAssistanceController: controller)

        let status = try await service.gemmaAssistanceStatus()
        try status.validate()
        #expect(status.policy == .disabled)
        #expect(status.availability == .available)
        #expect(status.modelIdentity == identity)
        #expect(!status.permitsModelInvocation)
        #expect(try await controller.classify(gemmaEvidenceBundle()) == nil)
        #expect(classifier.counts == .init(classifications: 0, failureInterpretations: 0))

        let enabled = try await service.setGemmaAssistancePolicy(.init(
            policy: .enabled, expectedRevision: status.revision
        ))
        try enabled.validate()
        #expect(enabled.permitsModelInvocation, "Enabled means a verified payload may be used on demand, not that a prediction has qualified its runtime.")
        #expect(enabled.modelIdentity == identity)
        #expect(classifier.counts == .init(classifications: 0, failureInterpretations: 0))
        _ = try await service.gemmaAssistanceStatus()
        #expect(classifier.counts.classifications == 0)

        _ = try await controller.classify(gemmaEvidenceBundle())
        #expect(classifier.counts.classifications == 1, "Only an authorized classification request reaches inference.")
    }

    @Test("readiness failures stay redacted and keep enabled policy from invoking a classifier")
    func payloadReadinessFailureDoesNotInvokeInference() async throws {
        for probe in [
            InProcessGemmaModelReadinessProbe(payloadProvider: { nil }),
            InProcessGemmaModelReadinessProbe(payloadProvider: { throw InProcessGemmaProbeError.incompatibleABI }),
        ] {
            let classifier = InProcessGemmaCountingClassifier()
            let controller = InProcessStudioService.makeProductionGemmaAssistanceController(
                readinessProbe: probe, classifier: classifier
            )
            let observed = try await controller.status()
            #expect(observed.availability != .available)
            #expect(observed.modelIdentity == nil)
            let enabled = try await controller.setPolicy(.init(
                policy: .enabled, expectedRevision: observed.revision
            ))
            #expect(!enabled.permitsModelInvocation)
            #expect(try await controller.classify(gemmaEvidenceBundle()) == nil)
            #expect(classifier.counts.classifications == 0)
        }
    }

    @Test("prepared local factory leaves launch, passive observations and saved permission restoration inert")
    func localGGUFFactoryPassiveLaunchAndRestoration() async throws {
        let provider = InProcessLocalGGUFTestPayloadProvider()
        let probe = InProcessLocalGGUFModelReadinessProbe(payloadProvider: { await provider.payload() })
        let classifier = InProcessGemmaCountingClassifier()
        let controller = InProcessStudioService.makeLocalGGUFProductionAssistanceController(
            readinessProbe: probe, classifier: classifier
        )
        let (service, root) = try makeService(gemmaAssistanceController: controller)
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try await service.refreshSnapshot()
        let initial = try await service.gemmaAssistancePolicyStatus()
        #expect(initial.policy == .disabled)
        #expect(initial.availability == .unknown)
        #expect(!initial.permitsModelInvocation)
        #expect(try await controller.classify(gemmaEvidenceBundle()) == nil)
        let restored = try await service.restoreGemmaAssistancePolicy(.init(
            policy: .enabled, expectedRevision: initial.revision
        ))
        let observed = try await service.gemmaAssistancePolicyStatus()
        #expect(observed == restored)
        #expect(observed.policy == .enabled)
        #expect(observed.availability == .unknown)
        #expect(observed.modelIdentity == nil)
        #expect(!observed.permitsModelInvocation)
        _ = try await service.refreshSnapshot()
        #expect(await provider.calls == 0)
        #expect(classifier.counts == .init(classifications: 0, failureInterpretations: 0))
    }

    @Test("prepared local factory checks fresh readiness without inference and closes admission when resources disappear")
    func localGGUFFactoryExplicitChecksAreFresh() async throws {
        let provider = InProcessLocalGGUFTestPayloadProvider()
        let probe = InProcessLocalGGUFModelReadinessProbe(payloadProvider: { await provider.payload() })
        let classifier = InProcessGemmaCountingClassifier()
        let controller = InProcessStudioService.makeLocalGGUFProductionAssistanceController(
            readinessProbe: probe, classifier: classifier
        )
        let (service, root) = try makeService(gemmaAssistanceController: controller)
        defer { try? FileManager.default.removeItem(at: root) }
        let status = try await service.gemmaAssistanceStatus()
        #expect(status.policy == .disabled)
        #expect(status.availability == .available)
        #expect(status.modelIdentity == LocalModelRunnerContract.providerIdentitySHA256)
        let enabled = try await service.setGemmaAssistancePolicy(.init(
            policy: .enabled, expectedRevision: status.revision
        ))
        #expect(enabled.permitsModelInvocation)
        #expect(await provider.calls == 2)
        #expect(classifier.counts == .init(classifications: 0, failureInterpretations: 0))
        let passive = try await service.gemmaAssistancePolicyStatus()
        #expect(passive == enabled)
        #expect(await provider.calls == 2)
        await provider.setAvailable(false)
        let unavailable = try await service.gemmaAssistanceStatus()
        #expect(unavailable.policy == .enabled)
        #expect(unavailable.availability == .unavailable)
        #expect(unavailable.modelIdentity == nil)
        #expect(!unavailable.permitsModelInvocation)
        #expect(await provider.calls == 3)
        #expect(try await controller.classify(gemmaEvidenceBundle()) == nil)
        #expect(await provider.calls == 4)
        #expect(classifier.counts == .init(classifications: 0, failureInterpretations: 0))
    }

    @Test("prepared local factory verifies restored permission only when classification is explicitly requested")
    func localGGUFFactoryExplicitClassificationPreparesRestoredPermission() async throws {
        let provider = InProcessLocalGGUFTestPayloadProvider()
        let probe = InProcessLocalGGUFModelReadinessProbe(payloadProvider: { await provider.payload() })
        let classifier = InProcessGemmaCountingClassifier()
        let controller = InProcessStudioService.makeLocalGGUFProductionAssistanceController(
            readinessProbe: probe, classifier: classifier
        )
        let (service, root) = try makeService(gemmaAssistanceController: controller)
        defer { try? FileManager.default.removeItem(at: root) }
        let initial = try await service.gemmaAssistancePolicyStatus()
        _ = try await service.restoreGemmaAssistancePolicy(.init(
            policy: .enabled, expectedRevision: initial.revision
        ))
        #expect(await provider.calls == 0)
        _ = try await controller.classify(gemmaEvidenceBundle())
        #expect(await provider.calls == 1)
        #expect(classifier.counts == .init(classifications: 1, failureInterpretations: 0))
        let afterUse = try await service.gemmaAssistancePolicyStatus()
        #expect(afterUse.permitsModelInvocation)
        #expect(afterUse.modelIdentity == LocalModelRunnerContract.providerIdentitySHA256)
        #expect(await provider.calls == 1)
    }

    @Test("explicit compatibility qualification executes the ABI, caches success, and releases its engine")
    func compatibilityProbeExecutesAndCachesSuccess() async throws {
        let identity = String(repeating: "d", count: 64)
        let payload = gemmaPayload(compositeIdentity: identity)
        let harness = InProcessGemmaProbeHarness()
        let probe = InProcessGemmaModelCompatibilityProbe(
            payloadProvider: { payload },
            engineFactory: { payload in try harness.makeEngine(payload: payload) }
        )
        let classifier = InProcessGemmaCountingClassifier()
        let controller = GemmaAssistanceController(
            classifier: classifier,
            modelProbe: { await probe.result() }
        )
        let (service, _) = try makeService(gemmaAssistanceController: controller)

        let observed = try await service.gemmaAssistanceStatus()
        #expect(observed.policy == .disabled)
        #expect(observed.availability == .available)
        #expect(observed.modelIdentity == identity)
        #expect(observed.detail == nil)
        #expect(controller.modelIdentity == nil)
        #expect(harness.factoryCount == 1)
        #expect(harness.generateCount == 1)
        #expect(harness.generatedMaxTokenCounts == [1])
        #expect(harness.unloadCount == 1)
        #expect(harness.lastPrompt?.contains("compatibility-probe.iso") == true)
        #expect(harness.lastPrompt?.contains("/synthetic/model") == false)
        #expect(!harness.retainsEngine)

        let enabled = try await service.setGemmaAssistancePolicy(.init(
            policy: .enabled,
            expectedRevision: observed.revision
        ))
        #expect(enabled.permitsModelInvocation)
        #expect(enabled.modelIdentity == identity)
        #expect(controller.modelIdentity == identity)
        #expect(harness.factoryCount == 1, "a successful executable probe must be cached")

        _ = try await controller.classify(gemmaEvidenceBundle())
        _ = try await controller.interpretSessionFailure(
            stageReached: "tftp",
            errorDescriptions: ["timeout"],
            kernelOutputExcerpt: nil,
            initrdOutputExcerpt: nil,
            profileDisplayName: nil
        )
        #expect(classifier.counts == .init(classifications: 1, failureInterpretations: 1))

        await #expect(throws: GemmaAssistanceContractError.revisionMismatch(
            expected: observed.revision,
            actual: enabled.revision
        )) {
            try await service.setGemmaAssistancePolicy(.init(
                policy: .enabled,
                expectedRevision: observed.revision
            ))
        }
        #expect(controller.modelIdentity == identity)
    }

    @Test("an executable compatibility failure stays redacted, fail closed, and retryable")
    func compatibilityProbeFailureFailsClosed() async throws {
        let payload = gemmaPayload(compositeIdentity: String(repeating: "d", count: 64))
        let harness = InProcessGemmaProbeHarness(shouldFailGeneration: true)
        let probe = InProcessGemmaModelCompatibilityProbe(
            payloadProvider: { payload },
            engineFactory: { payload in try harness.makeEngine(payload: payload) }
        )
        let classifier = InProcessGemmaCountingClassifier()
        let controller = GemmaAssistanceController(
            classifier: classifier,
            modelProbe: { await probe.result() }
        )
        let (service, _) = try makeService(gemmaAssistanceController: controller)

        let observed = try await service.gemmaAssistanceStatus()
        #expect(observed.policy == .disabled)
        #expect(observed.availability == .incompatible)
        #expect(observed.modelIdentity == nil)
        #expect(observed.detail == GemmaAssistanceModelProbeResult.incompatible().detail)

        let requested = try await service.setGemmaAssistancePolicy(.init(
            policy: .enabled,
            expectedRevision: observed.revision
        ))
        #expect(!requested.permitsModelInvocation)
        #expect(requested.availability == .incompatible)
        #expect(requested.modelIdentity == nil)
        #expect(requested.detail == GemmaAssistanceModelProbeResult.incompatible().detail)
        #expect(harness.factoryCount == 2, "failed probes must not be cached as success")
        #expect(harness.generateCount == 2)
        #expect(harness.unloadCount == 2)
        #expect(!harness.retainsEngine)
        #expect(try await controller.classify(gemmaEvidenceBundle()) == nil)
        #expect(classifier.counts.classifications == 0)
    }

    @Test("disabling through the service cancels and suppresses admitted inference")
    func disablingCancelsSharedControllerInference() async throws {
        let identity = String(repeating: "e", count: 64)
        let classifier = InProcessGemmaCancellationClassifier()
        let controller = GemmaAssistanceController(
            classifier: classifier,
            modelProbe: { .available(modelIdentity: identity) }
        )
        let (service, _) = try makeService(gemmaAssistanceController: controller)
        let observed = try await service.gemmaAssistanceStatus()
        let enabled = try await service.setGemmaAssistancePolicy(.init(
            policy: .enabled,
            expectedRevision: observed.revision
        ))
        let inference = Task { @MainActor in
            try await service.gemmaAssistanceControllerForTesting.classify(
                gemmaEvidenceBundle()
            )
        }
        try await waitUntil { classifier.hasStarted }

        let disabled = try await service.setGemmaAssistancePolicy(.init(
            policy: .disabled,
            expectedRevision: enabled.revision
        ))

        #expect(try await inference.value == nil)
        #expect(disabled.policy == .disabled)
        #expect(!disabled.permitsModelInvocation)
        #expect(classifier.calls == 1)
        #expect(classifier.wasCancelled)
        #expect(controller.modelIdentity == nil)
    }

    @Test("durable advisory history is local, stable, newest-first, deduplicated, and restart-safe")
    func durableGemmaHistoryReplaysAcrossRestart() async throws {
        let runner = PrivilegedRunnerStub()
        let (service, root) = try makeService(runner: runner)
        _ = try await service.refreshSnapshot()

        let journal = ServiceEventJournal(
            databaseURL: root.appendingPathComponent("State/service-events.sqlite3")
        )
        let older = gemmaAudit(id: UUID())
        let newer = gemmaAudit(id: UUID())
        _ = try await journal.append(
            .stateChanged(.running),
            timestamp: Date(timeIntervalSince1970: 1_900_400_000)
        )
        _ = try await journal.append(
            .gemmaAdvisoryAudit(older),
            timestamp: Date(timeIntervalSince1970: 1_900_400_001)
        )
        _ = try await journal.append(
            .gemmaAdvisoryAudit(newer),
            timestamp: Date(timeIntervalSince1970: 1_900_400_002)
        )

        let replayed = try await service.refreshSnapshot()
        #expect(replayed.activity.map(\.id) == [newer.id, older.id])
        #expect(runner.calls == ["refresh", "refresh"])

        let repeated = try await service.refreshSnapshot()
        #expect(repeated.activity.map(\.id) == [newer.id, older.id])
        #expect(runner.calls == ["refresh", "refresh", "refresh"])

        let reopenedRunner = PrivilegedRunnerStub()
        let reopened = InProcessStudioService(baseRoot: root, runner: reopenedRunner)
        let restored = try await reopened.refreshSnapshot()
        #expect(restored.activity.map(\.id) == [newer.id, older.id])
        #expect(reopenedRunner.calls == ["refresh"])
    }

    @Test("synthetic advisory replay resets discontinuities, bounds rows, and rejects malformed pages")
    func syntheticGemmaHistoryIsBoundedAndFailClosed() async throws {
        let runner = PrivilegedRunnerStub()
        let (service, _) = try makeService(runner: runner)
        let oldJournalID = UUID()
        let oldAudit = gemmaAudit(id: UUID())
        try await service.synchronizeGemmaAdvisoryHistory { request in
            ServiceEventPage(
                journalID: oldJournalID,
                events: [ServiceEvent(
                    sequence: 1,
                    timestamp: Date(timeIntervalSince1970: 1),
                    payload: .gemmaAdvisoryAudit(oldAudit)
                )],
                cursor: .init(journalID: oldJournalID, afterSequence: 1),
                oldestAvailableSequence: 1,
                latestSequence: 1,
                hasMore: false
            )
        }
        #expect(service.initialSnapshot.activity.map(\.id) == [oldAudit.id])

        let eventCount = StudioGemmaAdvisoryHistoryReplay.maximumActivityEvents + 8
        let newJournalID = UUID()
        let audits = (1...eventCount).map { _ in gemmaAudit(id: UUID()) }
        let events = audits.enumerated().map { offset, audit in
            ServiceEvent(
                sequence: UInt64(offset + 1),
                timestamp: Date(timeIntervalSince1970: Double(offset + 1)),
                payload: .gemmaAdvisoryAudit(audit)
            )
        }
        let latestSequence = UInt64(eventCount)

        try await service.synchronizeGemmaAdvisoryHistory { request in
            let isReset = request.cursor?.journalID != newJournalID
            let afterSequence = isReset ? 0 : (request.cursor?.afterSequence ?? 0)
            let pageEvents = Array(
                events.dropFirst(Int(afterSequence)).prefix(request.limit)
            )
            let cursorSequence = pageEvents.last?.sequence ?? afterSequence
            return ServiceEventPage(
                journalID: newJournalID,
                events: pageEvents,
                cursor: .init(journalID: newJournalID, afterSequence: cursorSequence),
                oldestAvailableSequence: 1,
                latestSequence: latestSequence,
                hasMore: cursorSequence < latestSequence,
                discontinuity: isReset ? .journalReset : .none
            )
        }

        let bounded = service.initialSnapshot.activity
        #expect(bounded.count == StudioGemmaAdvisoryHistoryReplay.maximumActivityEvents)
        #expect(bounded.first?.id == audits.last?.id)
        #expect(bounded.last?.id == audits[8].id)
        #expect(!bounded.contains(where: { $0.id == oldAudit.id }))

        let finalEvent = try #require(events.last)
        try await service.synchronizeGemmaAdvisoryHistory { request in
            #expect(request.cursor?.journalID == newJournalID)
            #expect(request.cursor?.afterSequence == latestSequence)
            return ServiceEventPage(
                journalID: newJournalID,
                events: [finalEvent],
                cursor: .init(journalID: newJournalID, afterSequence: latestSequence),
                oldestAvailableSequence: 1,
                latestSequence: latestSequence,
                hasMore: false
            )
        }
        #expect(service.initialSnapshot.activity.map(\.id) == bounded.map(\.id))

        await service.synchronizeGemmaAdvisoryHistoryFailSoft { _ in
            ServiceEventPage(
                journalID: newJournalID,
                events: [finalEvent],
                cursor: .init(journalID: newJournalID, afterSequence: latestSequence - 1),
                oldestAvailableSequence: 1,
                latestSequence: latestSequence,
                hasMore: false
            )
        }
        #expect(service.initialSnapshot.activity.isEmpty)
        #expect(runner.calls.isEmpty, "advisory replay must never consult the runner")
    }

    @Test("an unavailable advisory journal cannot fail snapshot refresh or Stop")
    func advisoryJournalFailureHasNoLifecycleAuthority() async throws {
        let runner = PrivilegedRunnerStub()
        let (service, root) = try makeService(runner: runner)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("State/service-events.sqlite3"),
            withIntermediateDirectories: false
        )

        let refreshed = try await service.refreshSnapshot()
        #expect(refreshed.activity.isEmpty)
        #expect(runner.calls == ["refresh"])

        let stopped = try await service.stop()
        #expect(stopped.activity.isEmpty)
        #expect(runner.calls == ["refresh", "stop"])
    }

    @Test("local diagnostics keep runner evidence separate and preserve the report")
    func diagnosticsRequireRunnerEvidence() async throws {
        let runner = PrivilegedRunnerStub()
        let (service, root) = try makeService(runner: runner)
        defer { try? FileManager.default.removeItem(at: root) }
        let now = Date()
        let local = PXECore.ServiceSnapshot(
            state: .stopped,
            services: PXECore.ServiceComponentKind.allCases.map {
                .init(kind: $0, lifecycle: .stopped, observedAt: now, lastTransitionAt: now)
            },
            diagnostics: [.init(kind: .fullPreflight, status: .passed, summary: "Local report")],
            updatedAt: now
        )
        runner.refreshError = RunnerTestError.refreshFailed
        let unavailable = await service.presentCompletedDiagnostics(local)
        #expect(unavailable.phase == .degraded)
        #expect(unavailable.connectionState == .available)
        #expect(unavailable.diagnostics.first?.detail == "Local report")
        #expect(unavailable.services.first { $0.kind == .http }?.observationAvailability == .available)
        for kind in [StudioServiceKind.proxyDHCP, .tftp] {
            #expect(unavailable.services.first { $0.kind == kind }?.observationAvailability == .unavailable)
        }

        runner.refreshError = nil
        let proxy = try #require(runner.snapshot.services.firstIndex { $0.kind == .proxyDHCP })
        runner.snapshot.services[proxy].processIdentifier = 999
        let residual = await service.presentCompletedDiagnostics(local)
        #expect(residual.phase == .degraded)
        #expect(residual.services.first { $0.kind == .proxyDHCP }?.processIdentifier == 999)
        runner.snapshot.services[proxy].processIdentifier = nil
        let idle = await service.presentCompletedDiagnostics(local)
        #expect(idle.phase == .offline)
        runner.refreshError = CancellationError()
        let interrupted = await service.presentCompletedDiagnostics(local)
        #expect(interrupted.phase == .degraded)
        #expect(interrupted.diagnostics.first?.detail == "Local report")
        #expect(runner.calls == ["refresh", "refresh", "refresh", "refresh"])
    }

    enum InvalidRunnerReport: CaseIterable, Sendable {
        case expired, future, staleComponent, missingDate, duplicate, disconnected, inconsistentPhase
    }

    @Test("a fresh local observation never renews an invalid runner report",
          arguments: InvalidRunnerReport.allCases)
    func invalidRunnerEvidence(_ fault: InvalidRunnerReport) async throws {
        let runner = PrivilegedRunnerStub()
        let (service, root) = try makeService(runner: runner)
        defer { try? FileManager.default.removeItem(at: root) }
        let proxy = try #require(runner.snapshot.services.firstIndex { $0.kind == .proxyDHCP })
        switch fault {
        case .expired: runner.snapshot.generatedAt = .distantPast
        case .future: runner.snapshot.generatedAt = .distantFuture
        case .staleComponent: runner.snapshot.services[proxy].observedAt = .distantPast
        case .missingDate: runner.snapshot.services[proxy].observedAt = nil
        case .duplicate:
            let duplicate = runner.snapshot.services[proxy]
            runner.snapshot.services.append(duplicate)
        case .disconnected: runner.snapshot.connectionState = .unavailable
        case .inconsistentPhase: runner.snapshot.phase = .degraded
        }

        let refreshed = try await service.refreshSnapshot()
        #expect(refreshed.phase == .degraded)
        #expect(refreshed.connectionState == .available)
        #expect(refreshed.services.first { $0.kind == .http }?.observationAvailability == .available)
        #expect(refreshed.services.first { $0.kind == .proxyDHCP }?.observationAvailability == .unavailable)
        runner.heartbeatError = PXECore.ServiceErrorDTO(code: "leaseRejected", message: "Retired heartbeat.")
        let retried = try await service.heartbeat()
        #expect(retried.phase == .degraded)
        #expect(runner.calls == ["refresh", "heartbeat", "refresh"])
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
                processIdentifier: lifecycle == .stopped ? nil : 100,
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

        var retained = stopped
        retained[0].processIdentifier = 999
        #expect(InProcessStudioService.combinedPhase(backendState: .stopped, services: retained) == .degraded)
        retained = stopped
        retained[1].bindEndpoints = [.init(address: "192.0.2.1", port: 69, transport: .udp)]
        #expect(InProcessStudioService.combinedPhase(backendState: .stopped, services: retained) == .degraded)
        #expect(InProcessStudioService.combinedPhase(
            backendState: .stopped, services: [stopped[0], stopped[0]]
        ) == .degraded)
        #expect(InProcessStudioService.combinedPhase(
            backendState: .running, services: [healthy[0], healthy[0], healthy[2]]
        ) == .degraded)
    }

    private func gemmaEvidenceBundle() -> ISOEvidenceBundle {
        ISOEvidenceBundle(
            filename: "integration.iso",
            volumeLabel: "INTEGRATION",
            iso9660: true,
            elTorito: .init(bios: true, uefi: true),
            efiFiles: [],
            interestingFiles: [:],
            observedStrings: []
        )
    }

    private func gemmaPayload(compositeIdentity: String) -> GemmaModelPayload {
        GemmaModelPayload(
            modelDirectory: URL(fileURLWithPath: "/synthetic/model", isDirectory: true),
            vocabURL: URL(fileURLWithPath: "/synthetic/vocab.json"),
            tokenizerTestVectorsURL: URL(fileURLWithPath: "/synthetic/vectors.json"),
            runtimeContract: GemmaRuntimeContract(
                generationMode: .statelessFullPrefix,
                inputFeatureName: "inputIds",
                outputFeatureName: "logits",
                inputDataType: .int32,
                outputDataType: .float16,
                minimumSequenceLength: 1,
                maximumSequenceLength: 32,
                logitsVocabularySize: 16,
                promptFraming: .init(
                    format: .gemma3InstructionTurn,
                    prefixTokenIDs: [2],
                    suffixTokenIDs: [3],
                    stopTokenIDs: [1]
                )
            ),
            identity: GemmaModelIdentity(
                source: "synthetic",
                revision: "integration",
                classifierTreeManifestSHA256: String(repeating: "a", count: 64),
                vocabularySHA256: String(repeating: "b", count: 64),
                tokenizerTestVectorsSHA256: String(repeating: "c", count: 64),
                compositeSHA256: compositeIdentity
            )
        )
    }

    private func gemmaAudit(id: UUID) -> GemmaAdvisoryAuditEvent {
        GemmaAdvisoryAuditEvent(
            id: id,
            attemptID: UUID(),
            subject: .image(imageID: UUID()),
            operation: .evidenceClassification,
            outcome: .classifiedEvidence,
            executionDisposition: .modelInvoked,
            authorityDisposition: .advisorySupplement,
            reviewRequirement: .required,
            modelBinding: .current(
                modelIdentitySHA256: String(repeating: "f", count: 64)
            )
        )
    }

    private func waitUntil(
        timeout: Duration = .seconds(2),
        condition: @escaping @Sendable () -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while !condition() {
            if clock.now >= deadline { throw InProcessStudioServiceTestTimeout() }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}

private actor InProcessLocalGGUFTestPayloadProvider {
    private var isAvailable = true
    private(set) var calls = 0

    func setAvailable(_ value: Bool) { isAvailable = value }

    func payload() -> LocalGGUFModelPayload? {
        calls += 1
        guard isAvailable else { return nil }
        return LocalGGUFModelPayload(
            runnerURL: URL(fileURLWithPath: "/unopened-fixture.app/Contents/Library/LaunchServices/PXELocalModelRunner"),
            modelURL: URL(fileURLWithPath: "/unopened-fixture.app/Contents/Resources/ThirdParty/local-model/fixture.gguf"),
            providerIdentitySHA256: LocalModelRunnerContract.providerIdentitySHA256
        )
    }
}

private struct InProcessStudioServiceTestTimeout: Error {}

private struct InProcessGemmaInvocationCounts: Equatable, Sendable {
    var classifications = 0
    var failureInterpretations = 0
}

private final class InProcessGemmaCountingClassifier: GemmaEvidenceClassifying, @unchecked Sendable {
    private let lock = NSLock()
    private var storage = InProcessGemmaInvocationCounts()

    var counts: InProcessGemmaInvocationCounts {
        lock.withLock { storage }
    }

    func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
        lock.withLock { storage.classifications += 1 }
        return nil
    }

    func interpretSessionFailure(
        stageReached: String?,
        errorDescriptions: [String],
        kernelOutputExcerpt: String?,
        initrdOutputExcerpt: String?,
        profileDisplayName: String?
    ) async throws -> GemmaFailureVerdict? {
        lock.withLock { storage.failureInterpretations += 1 }
        return nil
    }
}

private final class InProcessGemmaCancellationClassifier: GemmaEvidenceClassifying, @unchecked Sendable {
    private let lock = NSLock()
    private var started = false
    private var cancelled = false
    private var invocationCount = 0

    var hasStarted: Bool { lock.withLock { started } }
    var wasCancelled: Bool { lock.withLock { cancelled } }
    var calls: Int { lock.withLock { invocationCount } }

    func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
        lock.withLock {
            started = true
            invocationCount += 1
        }
        do {
            try await Task.sleep(for: .seconds(30))
            return nil
        } catch is CancellationError {
            lock.withLock { cancelled = true }
            throw CancellationError()
        }
    }
}

private enum InProcessGemmaProbeError: Error {
    case incompatibleABI
}

private final class InProcessGemmaProbeHarness: @unchecked Sendable {
    private let lock = NSLock()
    private let shouldFailGeneration: Bool
    private var factoryCountStorage = 0
    private var generateCountStorage = 0
    private var unloadCountStorage = 0
    private var generatedMaxTokenCountsStorage: [Int] = []
    private var lastPromptStorage: String?
    private weak var engineStorage: InProcessGemmaProbeEngine?

    init(shouldFailGeneration: Bool = false) {
        self.shouldFailGeneration = shouldFailGeneration
    }

    var factoryCount: Int { lock.withLock { factoryCountStorage } }
    var generateCount: Int { lock.withLock { generateCountStorage } }
    var unloadCount: Int { lock.withLock { unloadCountStorage } }
    var generatedMaxTokenCounts: [Int] { lock.withLock { generatedMaxTokenCountsStorage } }
    var lastPrompt: String? { lock.withLock { lastPromptStorage } }
    var retainsEngine: Bool { lock.withLock { engineStorage != nil } }

    func makeEngine(payload _: GemmaModelPayload) throws -> any GemmaGenerationEngine {
        let engine = InProcessGemmaProbeEngine(harness: self)
        lock.withLock {
            factoryCountStorage += 1
            engineStorage = engine
        }
        return engine
    }

    func recordGeneration(prompt: String, maxNewTokens: Int) throws -> String {
        let shouldFail = lock.withLock {
            generateCountStorage += 1
            generatedMaxTokenCountsStorage.append(maxNewTokens)
            lastPromptStorage = prompt
            return shouldFailGeneration
        }
        if shouldFail { throw InProcessGemmaProbeError.incompatibleABI }
        return "{}"
    }

    func recordUnload() {
        lock.withLock { unloadCountStorage += 1 }
    }
}

private final class InProcessGemmaProbeEngine: GemmaGenerationEngine, @unchecked Sendable {
    private let harness: InProcessGemmaProbeHarness

    init(harness: InProcessGemmaProbeHarness) {
        self.harness = harness
    }

    func generate(prompt: String, maxNewTokens: Int) async throws -> String {
        try harness.recordGeneration(prompt: prompt, maxNewTokens: maxNewTokens)
    }

    func unload() async {
        harness.recordUnload()
    }
}

@MainActor
private final class PrivilegedRunnerStub: PrivilegedRunnerServicing {
    var calls: [String] = []
    var refreshError: (any Error)?
    var refreshHandler: (@MainActor () async throws -> StudioSnapshot)?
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
        if let refreshHandler { return try await refreshHandler() }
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
