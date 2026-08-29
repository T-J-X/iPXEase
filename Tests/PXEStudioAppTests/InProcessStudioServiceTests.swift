import Foundation
import Testing
@testable import PXEStudioApp
@testable import PXEServiceKit
import PXECore

@MainActor
@Suite("In-process service facade", .serialized)
struct InProcessStudioServiceTests {
    private func makeService() throws -> (InProcessStudioService, URL) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-inprocess-facade-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return (InProcessStudioService(baseRoot: root), root)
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

    @Test("the default lane is in-process; the XPC lane is the opt-out")
    func defaultLaneIsInProcess() {
        let production = StudioServiceEnvironment.makeDefault(
            environment: ["PXEASE_XPC_LANE": "1"]
        )
        #expect(production is ProductionStudioService)
        let inProcess = StudioServiceEnvironment.makeDefault(environment: [:])
        #expect(inProcess is InProcessStudioService)
    }

    @Test("the migration trigger is best-effort when the runner is unreachable")
    func migrationTriggerIsBestEffort() async throws {
        let (service, _) = try makeService()
        // The runner is the real XPC client (no daemon in tests): the one-shot
        // migration attempt fails silently and the facade still works with a
        // fresh root.
        let snapshot = try await service.refreshSnapshot()
        #expect(snapshot.phase == .offline)
    }

    @Test("initialized user data roots never retrigger legacy migration")
    func initializedDataRootSkipsMigration() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-inprocess-migration-sentinel-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        #expect(InProcessStudioService.shouldAttemptDataRootMigration(at: root))

        let catalog = root.appendingPathComponent("Library/catalog.sqlite3")
        try FileManager.default.createDirectory(
            at: catalog.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("catalog".utf8).write(to: catalog)
        #expect(!InProcessStudioService.shouldAttemptDataRootMigration(at: root))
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

    @Test("heartbeat returns the in-process snapshot and tolerates unreachable runner")
    func heartbeatReturnsSnapshot() async throws {
        let (service, _) = try makeService()
        let snapshot = try await service.heartbeat()
        #expect(snapshot.phase == .offline)
        #expect(snapshot.connectionState == .available)
        #expect(snapshot.services.contains { $0.kind == .http })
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
    }
}
