import Foundation
import PXEServiceKit
import Testing
@testable import PXEStudioApp

@Suite("Privileged helper lifecycle", .serialized)
@MainActor
struct HelperLifecycleTests {
    @Test("repair proves authoritative inactivity before re-registering")
    func repairUsesSafeOrder() async throws {
        let service = StudioServiceStub()
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 0)
        let helper = HelperServiceStub(status: .enabled)
        let model = StudioAppModel(service: service, helperRegistration: helper)

        model.repairHelper()
        try await waitForHelperMaintenance(model)

        #expect(service.helperMaintenanceCalls == 1)
        #expect(service.refreshSnapshotCalls == 0)
        #expect(helper.calls == ["unregister", "register"])
        #expect(model.helperStatus == .enabled)
        #expect(model.helperOperationState == .idle)
    }

    @Test("repair fails closed when authoritative work exists")
    func repairRefusesActiveWork() async throws {
        let service = StudioServiceStub()
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 0)
        service.helperMaintenanceResults = [.success(maintenanceSnapshot(activeWorkCount: 2))]
        let helper = HelperServiceStub(status: .enabled)
        let model = StudioAppModel(service: service, helperRegistration: helper)

        model.repairHelper()
        try await waitForHelperMaintenance(model)

        #expect(service.helperMaintenanceCalls == 1)
        #expect(service.refreshSnapshotCalls == 0)
        #expect(helper.calls.isEmpty)
        #expect(model.helperOperationState.failureMessage?.contains("active PXE services") == true)
    }

    @Test("a superseded idle Stop cannot authorize helper removal")
    func removalRejectsSupersededStop() async throws {
        let service = StudioServiceStub()
        let old = maintenanceSnapshot(activeWorkCount: 0)
        service.initialSnapshot = old
        service.initialSnapshot.revision += 1
        service.helperMaintenanceResults = [.success(old)]
        let helper = HelperServiceStub(status: .enabled)
        let model = StudioAppModel(service: service, helperRegistration: helper)

        model.unregisterHelper()
        try await waitForHelperMaintenance(model)

        #expect(service.helperMaintenanceCalls == 1)
        #expect(helper.calls.isEmpty)
        #expect(model.helperOperationState.failureMessage?.contains("current service status") == true)
    }

    @Test("sleep invalidates a queued or suspended helper removal and repair",
          arguments: [false, true], [false, true])
    func interruptedHelperMaintenance(repair: Bool, suspendStop: Bool) async throws {
        let service = StudioServiceStub()
        let idle = maintenanceSnapshot(activeWorkCount: 0)
        service.initialSnapshot = idle
        var pending: CheckedContinuation<StudioSnapshot, any Error>?
        if suspendStop {
            service.helperMaintenanceHandler = { try await withCheckedThrowingContinuation { pending = $0 } }
        }
        defer { pending?.resume(throwing: CancellationError()) }
        let helper = HelperServiceStub(status: .enabled)
        let model = StudioAppModel(
            service: service, helperRegistration: helper,
            preferencesStore: VolatileStudioPreferencesStore(StudioPreferences()),
            interfaceDiscovery: { [] }, currentDate: { idle.generatedAt }
        )
        defer { model.prepareForApplicationTermination() }

        if repair { model.repairHelper() } else { model.unregisterHelper() }
        if suspendStop { try await waitUntil { pending != nil } }
        model.handleSystemSleep()
        model.handleSystemWake()
        if let reply = pending {
            pending = nil
            reply.resume(returning: idle)
        }
        try await waitForHelperMaintenance(model)

        #expect(service.helperMaintenanceCalls == (suspendStop ? 1 : 0))
        #expect(helper.calls.isEmpty)
        #expect(model.helperStatus == .enabled)
        #expect(model.helperOperationState.failureMessage?.contains("current service status") == true)
    }

    @Test("remove is single-flight and retains the managed library")
    func removalIsSingleFlight() async throws {
        let service = StudioServiceStub()
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 0)
        let helper = HelperServiceStub(status: .enabled)
        let model = StudioAppModel(service: service, helperRegistration: helper)

        model.unregisterHelper()
        model.unregisterHelper()
        try await waitForHelperMaintenance(model)

        #expect(service.helperMaintenanceCalls == 1)
        #expect(service.refreshSnapshotCalls == 0)
        #expect(helper.calls == ["unregister"])
        #expect(model.helperStatus == .notRegistered)
        #expect(model.libraryLocation == "Unknown")
    }

    @Test("helper maintenance rejects a newly requested privileged mutation")
    func maintenanceRejectsImport() {
        let service = StudioServiceStub()
        let model = StudioAppModel(
            service: service,
            helperRegistration: HelperServiceStub(status: .enabled)
        )
        model.helperOperationState = .removing

        model.importImage(at: URL(fileURLWithPath: "/tmp/blocked-during-helper-maintenance.iso"))

        #expect(service.importedURLs.isEmpty)
        #expect(!model.isImporting)
        #expect(model.presentedError?.contains("helper maintenance") == true)
    }

    @Test("successful owner-authorized reconciliation restores owner presentation")
    func reconciliationRestoresOwnerPresentation() async throws {
        let service = StudioServiceStub()
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 0)
        let helper = HelperServiceStub(status: .enabled)
        let model = StudioAppModel(service: service, helperRegistration: helper)

        #expect(!model.hasManagementOwner)
        model.reconcileServiceState()
        try await waitUntil { model.hasManagementOwner }

        #expect(model.hasManagementOwner)
    }

    @Test("a superseded refresh cannot restore ownership or change the selected interface",
          arguments: [false, true])
    func supersededReconciliation(usesHelper: Bool) async throws {
        let now = Date(timeIntervalSince1970: 20_000)
        let service = StudioServiceStub()
        service.requiresEnabledHelper = usesHelper
        service.requiresEnabledRunner = true
        service.supportsProfileEditing = true
        var older = maintenanceSnapshot(activeWorkCount: 0)
        older.revision = 7
        older.generatedAt = now.addingTimeInterval(-1)
        service.initialSnapshot = older
        var current = older
        current.revision = 8
        current.generatedAt = now
        current.phase = .online
        current.selectedInterface = "en8"
        current.serverAddress = "192.0.2.8"
        var pending: CheckedContinuation<StudioSnapshot, Never>?
        service.refreshSnapshotHandler = {
            await withCheckedContinuation { pending = $0 }
        }
        defer { pending?.resume(returning: current) }
        let preferences = VolatileStudioPreferencesStore(StudioPreferences(preferredInterfaceName: "en7"))
        let model = StudioAppModel(
            service: service,
            helperRegistration: HelperServiceStub(status: .enabled),
            preferencesStore: preferences,
            interfaceDiscovery: { [StudioNetworkInterface(name: "en7", displayName: "Test", address: "192.0.2.7")] },
            currentDate: { now }
        )

        model.reconcileServiceState()
        try await waitUntil { pending != nil }
        #expect(model.applySnapshot(current))
        model.reconcileServiceState()
        pending?.resume(returning: older)
        pending = nil
        try await waitUntil { pending != nil }

        #expect(model.snapshot.revision == 8)
        #expect(!model.hasManagementOwner)
        #expect(model.canEditProfiles == !usesHelper)
        #expect(model.interfaceName == "en7")
        #expect(model.serverAddress == "192.0.2.7")
        #expect(preferences.load().preferredInterfaceName == "en7")

        pending?.resume(returning: current)
        pending = nil
        try await waitUntil { model.interfaceName == "en8" && model.canEditProfiles }
        #expect(service.refreshSnapshotCalls == 2)
        #expect(model.serverAddress == "192.0.2.8")
        #expect(preferences.load().preferredInterfaceName == "en8")
    }

    enum ReconciliationIssue: CaseIterable, Sendable {
        case stale, unavailable, expired, future, helperDisabled
    }

    @Test("a refresh requires current evidence and continued helper availability to restore ownership",
          arguments: ReconciliationIssue.allCases)
    func unconfirmedReconciliation(_ issue: ReconciliationIssue) async throws {
        let now = Date(timeIntervalSince1970: 20_000)
        let service = StudioServiceStub()
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 0)
        service.initialSnapshot.generatedAt = now
        let model = StudioAppModel(
            service: service,
            helperRegistration: HelperServiceStub(status: .enabled),
            interfaceDiscovery: { [] },
            currentDate: { now }
        )
        var returned = false
        service.refreshSnapshotHandler = {
            var reply = service.initialSnapshot
            reply.revision = 1
            reply.generatedAt = now
            reply.staleAfter = 15
            switch issue {
            case .stale: reply.connectionState = .stale
            case .unavailable: reply.connectionState = .unavailable
            case .expired: reply.generatedAt = now.addingTimeInterval(-16)
            case .future: reply.generatedAt = now.addingTimeInterval(3_600)
            case .helperDisabled: model.helperStatus = .notRegistered
            }
            returned = true
            return reply
        }
        defer { service.refreshSnapshotHandler = nil }

        model.reconcileServiceState()
        try await waitUntil { returned }

        #expect(!model.hasManagementOwner)
        #expect(model.snapshot.revision == (issue == .helperDisabled ? 0 : 1))
    }

    @Test("sandboxed GUI delegates the interactive owner prompt to the helper")
    func ownerClaimUsesDaemonInteractiveAuthorization() async throws {
        let service = StudioServiceStub()
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 0)
        let model = StudioAppModel(
            service: service,
            helperRegistration: HelperServiceStub(status: .enabled)
        )

        model.claimManagementOwner()
        try await waitUntil { service.managementOwnerProofs.count == 1 }
        try await waitUntil { model.hasManagementOwner }

        #expect(service.managementOwnerProofs == [Data()])
        #expect(model.hasManagementOwner)
    }

    @Test("a reconciliation requested during an active refresh is coalesced and run afterward")
    func reconciliationCoalescesFollowUpRequest() async throws {
        let service = StudioServiceStub()
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 0)
        var releaseFirstRefresh: CheckedContinuation<Void, Never>?
        service.refreshSnapshotHandler = {
            if service.refreshSnapshotCalls == 1 {
                await withCheckedContinuation { continuation in
                    releaseFirstRefresh = continuation
                }
            }
            var refreshed = service.initialSnapshot
            refreshed.revision = service.refreshSnapshotCalls
            refreshed.generatedAt = Date()
            return refreshed
        }
        let model = StudioAppModel(
            service: service,
            helperRegistration: HelperServiceStub(status: .enabled)
        )

        model.reconcileServiceState()
        try await waitUntil { service.refreshSnapshotCalls == 1 && releaseFirstRefresh != nil }
        model.reconcileServiceState()
        releaseFirstRefresh?.resume()
        releaseFirstRefresh = nil
        try await waitUntil { service.refreshSnapshotCalls == 2 }

        #expect(service.refreshSnapshotCalls == 2)
        #expect(model.hasManagementOwner)
        #expect(model.snapshot.connectionState == .available)
    }

    @Test("sleep or termination discards an outstanding refresh and its queued follow-up",
          arguments: [false, true])
    func suspendedReconciliation(terminating: Bool) async throws {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.requiresEnabledRunner = true
        var online = maintenanceSnapshot(activeWorkCount: 1)
        online.phase = .online
        online.revision = 7
        online.selectedInterface = "en8"
        online.serverAddress = "192.0.2.8"
        service.initialSnapshot = online
        var pending: CheckedContinuation<Void, Never>?
        var returned = false
        service.refreshSnapshotHandler = {
            if service.refreshSnapshotCalls == 1 {
                await withCheckedContinuation { pending = $0 }
                returned = true
            }
            return online
        }
        defer {
            pending?.resume()
            service.refreshSnapshotHandler = nil
        }
        let now = online.generatedAt
        let model = StudioAppModel(
            service: service,
            helperRegistration: HelperServiceStub(status: .enabled),
            preferencesStore: VolatileStudioPreferencesStore(StudioPreferences()),
            interfaceDiscovery: { [.init(name: "en7", displayName: "Test", address: "192.0.2.7")] },
            currentDate: { now }
        )
        model.hasManagementOwner = true
        model.reconcileServiceState()
        try await waitUntil { pending != nil }
        model.reconcileServiceState()
        if terminating {
            service.stopResults = [.failure(HelperTestError.stopFailed)]
            let proceeds = await model.stopForApplicationTermination()
            #expect(proceeds)
            #expect(service.stopCalls == 1)
            #expect(service.prepareForTerminationCalls == 1)
        } else {
            model.handleSystemSleep()
        }
        pending?.resume()
        pending = nil
        try await waitUntil { returned }

        #expect(service.refreshSnapshotCalls == (terminating ? 2 : 1))
        #expect(model.snapshot.connectionState == .unavailable)
        #expect(model.snapshot.phase == .degraded)
        #expect(!model.hasManagementOwner)
        #expect(model.interfaceName == "en7")
        if terminating {
            #expect(model.snapshot.statusMessage?.contains("cleanup is unconfirmed") == true)
        } else {
            #expect(model.serviceObservationNotice?.contains("Mac sleeps") == true)
        }
    }

    @Test("a pre-sleep reply cannot replace fresh wake evidence or suppress the queued refresh",
          arguments: [false, true])
    func wakeReconciliation(lateFailure: Bool) async throws {
        let service = StudioServiceStub()
        service.supportsProfileEditing = true
        var current = maintenanceSnapshot(activeWorkCount: 1)
        current.phase = .online
        current.revision = 8
        current.selectedInterface = "en7"
        current.serverAddress = "192.0.2.7"
        service.initialSnapshot = current
        service.initialSnapshot.revision = 7
        service.heartbeatResults = [.success(current)]
        var pending: CheckedContinuation<StudioSnapshot, any Error>?
        service.refreshSnapshotHandler = {
            try await withCheckedThrowingContinuation { pending = $0 }
        }
        defer { pending?.resume(throwing: CancellationError()) }
        let now = current.generatedAt
        let model = StudioAppModel(
            service: service,
            helperRegistration: HelperServiceStub(status: .enabled),
            preferencesStore: VolatileStudioPreferencesStore(StudioPreferences()),
            interfaceDiscovery: { [.init(name: "en7", displayName: "Test", address: "192.0.2.7")] },
            currentDate: { now }
        )
        defer { model.prepareForApplicationTermination() }
        model.hasManagementOwner = true
        model.reconcileServiceState()
        try await waitUntil { pending != nil }
        model.handleSystemSleep()
        model.handleSystemWake()
        try await waitUntil { model.snapshot.revision == 8 }
        model.reconcileServiceState()
        if lateFailure {
            pending?.resume(throwing: StudioServiceError.helperUnavailable)
        } else {
            pending?.resume(returning: current)
        }
        pending = nil
        try await waitUntil { pending != nil }

        #expect(model.snapshot.connectionState == .available)
        #expect(model.snapshot.authoritativeActiveWorkCount == 1)
        #expect(!model.hasManagementOwner)
        #expect(!model.canEditProfiles)
        pending?.resume(returning: current)
        pending = nil
        try await waitUntil { model.canEditProfiles }
        #expect(service.refreshSnapshotCalls == 2)

        service.refreshSnapshotHandler = { throw ServiceError.managementOwnerMismatch }
        model.reconcileServiceState()
        try await waitUntil { !model.hasManagementOwner }
        #expect(!model.canEditProfiles)
    }

    @Test("only a live monitor may request Stop after an idle read discovers a missing link",
          arguments: [false, true])
    func cancelledMonitorCannotStop(cancelled: Bool) async throws {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.requiresEnabledRunner = true
        let idle = maintenanceSnapshot(activeWorkCount: 0)
        service.initialSnapshot = idle
        var online = idle
        online.phase = .online
        online.revision = 1
        var stopped = idle
        stopped.revision = 2
        service.stopResults = [.success(stopped)]
        var pending: CheckedContinuation<Void, Never>?
        var returned = false
        service.refreshSnapshotHandler = {
            await withCheckedContinuation { pending = $0 }
            returned = true
            return online
        }
        defer { pending?.resume() }
        let now = idle.generatedAt
        let model = StudioAppModel(
            service: service,
            helperRegistration: HelperServiceStub(status: .enabled),
            preferencesStore: VolatileStudioPreferencesStore(StudioPreferences()),
            interfaceDiscovery: { [] },
            currentDate: { now }
        )
        defer { model.prepareForApplicationTermination() }
        model.startHeartbeatLoop()
        try await waitUntil { pending != nil }
        if cancelled { model.handleSystemSleep() }
        pending?.resume()
        pending = nil
        try await waitUntil { returned && (cancelled || service.stopCalls > 0) }

        #expect(service.stopCalls == (cancelled ? 0 : 1))
        #expect(model.snapshot.phase == .offline)
        #expect(model.snapshot.revision == (cancelled ? 0 : 2))
        #expect((model.presentedError == nil) == cancelled)
    }

    @Test("registration failure is actionable and does not open a second operation")
    func registrationFailure() {
        let helper = HelperServiceStub(status: .notRegistered)
        helper.registerError = HelperTestError.authorizationCancelled
        let model = StudioAppModel(service: StudioServiceStub(), helperRegistration: helper)

        model.requestHelperRegistration()

        #expect(helper.calls == ["register"])
        #expect(model.helperStatus == .notRegistered)
        #expect(model.helperOperationState.failureMessage?.contains("cancelled") == true)
        #expect(model.presentedError?.contains("cancelled") == true)
    }

    @Test("installer-managed helpers do not expose app-owned lifecycle actions")
    func installerManagedLifecycleIsReadOnly() {
        let helper = HelperServiceStub(status: .notRegistered)
        helper.supportsAppManagedLifecycle = false
        let model = StudioAppModel(service: StudioServiceStub(), helperRegistration: helper)

        #expect(model.helperLifecycleDescription == "Managed by local installer")
        #expect(!model.canRegisterHelper)
        #expect(!model.canRepairHelper)
        #expect(!model.canUnregisterHelper)

        model.requestHelperRegistration()

        #expect(helper.calls.isEmpty)
        #expect(model.presentedError?.contains("managed by the local installer") == true)
    }

    @Test("termination waits for confirmed Stop before disconnecting")
    func cleanTermination() async {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.requiresEnabledRunner = true
        var online = maintenanceSnapshot(activeWorkCount: 0)
        online.phase = .online
        service.initialSnapshot = online
        service.stopResults = [.success(maintenanceSnapshot(activeWorkCount: 0))]
        let model = StudioAppModel(
            service: service,
            helperRegistration: HelperServiceStub(status: .enabled)
        )

        let stopped = await model.stopForApplicationTermination()

        #expect(stopped)
        #expect(service.stopCalls == 1)
        #expect(service.refreshSnapshotCalls == 1)
        #expect(service.prepareForTerminationCalls == 1)
        #expect(model.snapshot.phase == .offline)
    }

    @Test("termination proceeds when Stop cannot be confirmed (policy: never trap the user)")
    func blockedTerminationProceeds() async {
        let service = StudioServiceStub()
        var online = maintenanceSnapshot(activeWorkCount: 1)
        online.phase = .online
        service.initialSnapshot = online
        service.stopResults = [.failure(HelperTestError.stopFailed)]
        let model = StudioAppModel(
            service: service,
            helperRegistration: HelperServiceStub(status: .enabled)
        )

        let stopped = await model.stopForApplicationTermination()

        #expect(stopped)
        #expect(service.stopCalls == 1)
        #expect(service.prepareForTerminationCalls == 1)
        #expect(model.snapshot.phase == .degraded)
        #expect(model.snapshot.connectionState == .unavailable)
        #expect(model.snapshot.statusMessage?.contains("cleanup is unconfirmed") == true)
    }

    @Test("a superseded or expired idle Stop leaves cleanup unconfirmed without trapping quit",
          arguments: [false, true])
    func terminationRejectsUnconfirmedStop(expired: Bool) async {
        let now = Date(timeIntervalSince1970: 20_000)
        let service = StudioServiceStub()
        var online = maintenanceSnapshot(activeWorkCount: 2)
        online.phase = .online
        online.generatedAt = now
        online.revision = 7
        service.initialSnapshot = online
        var stopped = maintenanceSnapshot(activeWorkCount: 0)
        stopped.revision = expired ? 8 : 6
        stopped.generatedAt = expired ? now.addingTimeInterval(-16) : now
        stopped.staleAfter = 15
        service.stopResults = [.success(stopped)]
        let model = StudioAppModel(
            service: service,
            helperRegistration: HelperServiceStub(status: .enabled),
            currentDate: { now }
        )

        let proceeds = await model.stopForApplicationTermination()

        #expect(proceeds)
        #expect(service.prepareForTerminationCalls == 1)
        #expect(model.snapshot.phase == .degraded)
        #expect(model.snapshot.connectionState == .unavailable)
        #expect(model.snapshot.statusMessage?.contains("cleanup is unconfirmed") == true)
    }

    @Test("termination refreshes a cached Offline snapshot before deciding whether to Stop")
    func cachedOfflineTerminationIsRevalidated() async {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.requiresEnabledRunner = true
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 0)
        var newlyActive = maintenanceSnapshot(activeWorkCount: 1)
        newlyActive.phase = .online
        newlyActive.revision = 1
        service.refreshSnapshotResults = [.success(newlyActive)]
        var stopped = maintenanceSnapshot(activeWorkCount: 0)
        stopped.revision = 2
        service.stopResults = [.success(stopped)]
        let model = StudioAppModel(
            service: service,
            helperRegistration: HelperServiceStub(status: .enabled)
        )

        let proceeds = await model.stopForApplicationTermination()

        #expect(proceeds)
        #expect(service.refreshSnapshotCalls == 1)
        #expect(service.stopCalls == 1)
        #expect(service.prepareForTerminationCalls == 1)
        #expect(model.snapshot.revision == 2)
        #expect(model.snapshot.phase == .offline)
        #expect(model.snapshot.connectionState == .available)
    }

    @Test("in-process termination still issues composite Stop after an authoritative Offline refresh")
    func authoritativeOfflineTerminationStillStopsComposite() async {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.requiresEnabledRunner = true
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 0)
        service.stopResults = [.success(maintenanceSnapshot(activeWorkCount: 0))]
        let model = StudioAppModel(
            service: service,
            helperRegistration: HelperServiceStub(status: .enabled)
        )

        let terminationMayProceed = await model.stopForApplicationTermination()

        #expect(terminationMayProceed)
        #expect(service.refreshSnapshotCalls == 1)
        #expect(service.stopCalls == 1)
        #expect(model.snapshot.phase == .offline)
    }

    private func maintenanceSnapshot(activeWorkCount: Int) -> StudioSnapshot {
        var snapshot = StudioSnapshot.empty
        snapshot.connectionState = .available
        snapshot.phase = .offline
        snapshot.authoritativeActiveWorkCount = activeWorkCount
        snapshot.activeTransferTelemetryAvailability = .available
        snapshot.sessionTelemetryAvailability = .available
        return snapshot
    }

    private func waitForHelperMaintenance(_ model: StudioAppModel) async throws {
        try await waitUntil { !model.isMaintainingHelper }
    }

    private func waitUntil(
        timeout: Duration = .seconds(2),
        condition: @escaping @MainActor () -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while !condition() {
            guard clock.now < deadline else {
                Issue.record("Timed out waiting for the helper lifecycle action")
                return
            }
            await Task.yield()
        }
    }
}

@MainActor
private final class HelperServiceStub: HelperServiceManaging {
    var status: HelperRegistrationStatus
    var supportsAppManagedLifecycle = true
    var calls: [String] = []
    var registerError: (any Error)?

    init(status: HelperRegistrationStatus) {
        self.status = status
    }

    func register() throws {
        calls.append("register")
        if let registerError { throw registerError }
        status = .enabled
    }

    func unregister() async throws {
        calls.append("unregister")
        status = .notRegistered
    }
}

private enum HelperTestError: LocalizedError {
    case authorizationCancelled
    case stopFailed

    var errorDescription: String? {
        switch self {
        case .authorizationCancelled:
            "Administrator authorization was cancelled."
        case .stopFailed:
            "The helper did not confirm cleanup."
        }
    }
}

private extension StudioHelperOperationState {
    var failureMessage: String? {
        guard case .failed(let message) = self else { return nil }
        return message
    }
}
