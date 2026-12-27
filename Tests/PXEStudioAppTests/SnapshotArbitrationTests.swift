import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Snapshot arbitration")
@MainActor
struct SnapshotArbitrationTests {
    @Test("late and superseded snapshots cannot overwrite newer truth")
    func rejectsOlderSnapshots() {
        let service = StudioServiceStub()
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        initial.phase = .offline
        initial.revision = 8
        initial.generatedAt = Date(timeIntervalSince1970: 80)
        service.initialSnapshot = initial
        let model = StudioAppModel(service: service)

        var newest = initial
        newest.phase = .online
        newest.serverAddress = "192.0.2.20"
        newest.revision = 9
        newest.generatedAt = Date(timeIntervalSince1970: 90)
        #expect(model.applySnapshot(newest))

        var olderRevision = newest
        olderRevision.phase = .offline
        olderRevision.serverAddress = "192.0.2.8"
        olderRevision.revision = 8
        olderRevision.generatedAt = Date(timeIntervalSince1970: 100)
        #expect(!model.applySnapshot(olderRevision))
        #expect(model.snapshot.phase == .online)
        #expect(model.snapshot.serverAddress == "192.0.2.20")

        var olderObservation = newest
        olderObservation.phase = .degraded
        olderObservation.serverAddress = "192.0.2.9"
        olderObservation.generatedAt = Date(timeIntervalSince1970: 89)
        #expect(!model.applySnapshot(olderObservation))
        #expect(model.snapshot.phase == .online)
        #expect(model.snapshot.serverAddress == "192.0.2.20")

        var laterObservation = newest
        laterObservation.phase = .degraded
        laterObservation.serverAddress = "192.0.2.21"
        laterObservation.generatedAt = Date(timeIntervalSince1970: 91)
        #expect(model.applySnapshot(laterObservation))
        #expect(model.snapshot.phase == .degraded)
        #expect(model.snapshot.serverAddress == "192.0.2.21")
    }

    @Test("a clock rollback allows current evidence to recover without undoing revision or retirement checks")
    func clockRollbackRecovery() {
        let now = Date(timeIntervalSince1970: 20_000)
        let service = StudioServiceStub()
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        initial.phase = .online
        initial.serviceInstanceID = UUID()
        initial.revision = 40
        initial.generatedAt = now.addingTimeInterval(3_600)
        initial.staleAfter = 15
        service.initialSnapshot = initial
        let model = StudioAppModel(service: service, currentDate: { now })

        #expect(model.shellStatus == .stale)
        #expect(!model.isConfirmedOnline)
        #expect(model.shouldOfferServerStop && model.canToggleServer)
        var reply = initial
        reply.generatedAt = now
        reply.revision -= 1
        #expect(!model.applySnapshot(reply))
        reply.revision = initial.revision
        reply.generatedAt = now.addingTimeInterval(-16)
        #expect(!model.applySnapshot(reply))
        reply.generatedAt = now
        #expect(model.applySnapshot(reply))
        #expect(model.isConfirmedOnline)
        #expect(!model.applySnapshot(initial))

        var advanced = initial
        advanced.revision += 1
        #expect(model.applySnapshot(advanced))
        #expect(model.shellStatus == .stale)
        #expect(model.shouldOfferServerStop && model.canToggleServer)
        var restarted = reply
        restarted.serviceInstanceID = UUID()
        restarted.revision = 1
        #expect(model.applySnapshot(restarted))
        #expect(model.isConfirmedOnline)
        reply.revision += 2
        #expect(!model.applySnapshot(reply))
        #expect(model.snapshot.serviceInstanceID == restarted.serviceInstanceID)
    }

    @Test("a new daemon instance may reset revision while retired instances stay rejected")
    func admitsOneDaemonRevisionReset() {
        let oldInstance = UUID()
        let newInstance = UUID()
        let service = StudioServiceStub()
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        initial.serviceInstanceID = oldInstance
        initial.phase = .online
        initial.revision = 40
        initial.generatedAt = Date(timeIntervalSince1970: 100)
        service.initialSnapshot = initial
        let model = StudioAppModel(service: service)

        var restarted = initial
        restarted.serviceInstanceID = newInstance
        restarted.phase = .offline
        restarted.revision = 1
        restarted.generatedAt = Date(timeIntervalSince1970: 110)
        #expect(model.applySnapshot(restarted))
        #expect(model.snapshot.revision == 1)
        #expect(model.snapshot.serviceInstanceID == newInstance)

        var lateOldResponse = initial
        lateOldResponse.revision = 41
        lateOldResponse.generatedAt = Date(timeIntervalSince1970: 120)
        #expect(!model.applySnapshot(lateOldResponse))
        #expect(model.snapshot.serviceInstanceID == newInstance)
        #expect(model.snapshot.phase == .offline)
    }

    @Test("same-target work is single-flight while unrelated operations overlap")
    func operationScopesAllowSafeOverlap() async {
        let gate = SnapshotTestGate()
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        initial.phase = .offline
        initial.revision = 1
        initial.generatedAt = Date(timeIntervalSince1970: 100)
        service.initialSnapshot = initial

        var diagnostic = initial
        diagnostic.revision = 2
        diagnostic.generatedAt = Date(timeIntervalSince1970: 102)
        service.diagnosticResults = [.success(diagnostic)]

        var imported = initial
        imported.revision = 3
        imported.generatedAt = Date(timeIntervalSince1970: 103)
        service.importImageHandler = { _ in
            await gate.wait()
            return imported
        }

        let model = StudioAppModel(service: service)
        model.importImage(at: URL(fileURLWithPath: "/tmp/first.iso"))
        await waitUntil { model.isImporting && service.importedURLs.count == 1 }

        model.importImage(at: URL(fileURLWithPath: "/tmp/duplicate.iso"))
        model.runDiagnostics()
        await waitUntil { service.diagnosticCalls == 1 && !model.isDiagnosticsRunning }

        #expect(service.importedURLs.count == 1)
        #expect(model.isImporting)
        #expect(model.activeOperations.count == 1)

        await gate.open()
        await waitUntil { !model.isImporting }
        #expect(model.activeOperations.isEmpty)
    }
}

@MainActor
private func waitUntil(
    timeout: Duration = .seconds(2),
    condition: @escaping @MainActor () -> Bool
) async {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while !condition() {
        guard clock.now < deadline else {
            Issue.record("Timed out waiting for operation state")
            return
        }
        await Task.yield()
    }
}

private actor SnapshotTestGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func open() {
        isOpen = true
        let pending = waiters
        waiters.removeAll()
        pending.forEach { $0.resume() }
    }
}
