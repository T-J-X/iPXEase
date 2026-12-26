import Foundation
import Testing
@testable import PXEStudioApp

@MainActor
@Suite("Idle snapshot freshness")
struct IdleSnapshotRefreshTests {
    @Test("a fresh stopped service is refreshed at normal cadence before its evidence expires")
    func freshOfflineServiceKeepsNormalCadence() async throws {
        let observedAt = Date(timeIntervalSince1970: 100_000)
        let now = observedAt.addingTimeInterval(1)
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        var initial = StudioSnapshot.empty
        initial.phase = .offline
        initial.connectionState = .available
        initial.generatedAt = observedAt
        initial.staleAfter = 15
        service.initialSnapshot = initial
        service.refreshSnapshotHandler = {
            var refreshed = initial
            refreshed.revision = service.refreshSnapshotCalls
            refreshed.generatedAt = now
            return refreshed
        }
        // The clock stays within the original freshness window. Observation
        // must happen without waiting for a stale/unavailable predicate.
        let model = StudioAppModel(
            service: service,
            interfaceDiscovery: { [] },
            heartbeatInterval: .milliseconds(10),
            currentDate: { now }
        )
        defer { model.prepareForApplicationTermination() }

        model.startHeartbeatLoop()
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(2))
        while service.refreshSnapshotCalls < 2, clock.now < deadline {
            await Task.yield()
        }

        try #require(service.refreshSnapshotCalls >= 2)
        #expect(service.heartbeatCalls == 0)
        #expect(service.startCalls == 0)
        #expect(service.stopCalls == 0)
        #expect(model.snapshot.phase == .offline)
        #expect(model.snapshot.generatedAt == now)
        #expect(model.shellStatus == .offline)
        #expect(model.serviceObservationNotice == nil)
    }
}
