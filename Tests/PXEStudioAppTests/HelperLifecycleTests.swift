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
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 2)
        let helper = HelperServiceStub(status: .enabled)
        let model = StudioAppModel(service: service, helperRegistration: helper)
        model.snapshot = maintenanceSnapshot(activeWorkCount: 0)

        model.repairHelper()
        try await waitForHelperMaintenance(model)

        #expect(service.helperMaintenanceCalls == 1)
        #expect(service.refreshSnapshotCalls == 0)
        #expect(helper.calls.isEmpty)
        #expect(model.helperOperationState.failureMessage?.contains("active PXE services") == true)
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
        #expect(model.libraryLocation == "/Library/Application Support/PXE Studio/Library")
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

    @Test("termination refreshes a cached Offline snapshot before deciding whether to Stop")
    func cachedOfflineTerminationIsRevalidated() async {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.requiresEnabledRunner = true
        var newlyActive = maintenanceSnapshot(activeWorkCount: 1)
        newlyActive.phase = .online
        service.initialSnapshot = newlyActive
        service.stopResults = [.success(maintenanceSnapshot(activeWorkCount: 0))]
        let model = StudioAppModel(
            service: service,
            helperRegistration: HelperServiceStub(status: .enabled)
        )
        model.snapshot = maintenanceSnapshot(activeWorkCount: 0)

        let stopped = await model.stopForApplicationTermination()

        #expect(stopped)
        #expect(service.refreshSnapshotCalls == 1)
        #expect(service.stopCalls == 1)
        #expect(service.prepareForTerminationCalls == 1)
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
