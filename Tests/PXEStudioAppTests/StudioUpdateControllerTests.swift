import Foundation
import PXEServiceKit
import Testing
@testable import PXEStudioApp

@Suite("Signed application updates")
@MainActor
struct StudioUpdateControllerTests {
    @Test("an absent channel remains visibly disabled")
    func absentConfiguration() {
        let configuration = StudioUpdateConfiguration(infoDictionary: [
            "CFBundleVersion": "12",
            StudioBuildInfo.releaseChannelKey: "Stable",
        ])

        #expect(!configuration.isConfigured)
        #expect(configuration.issue?.contains("No signed update channel") == true)
    }

    @Test("feed and public key validation fail closed")
    func invalidSecurityMaterial() {
        let insecure = configuration(feed: "http://updates.example.test/appcast.xml")
        let credentialed = configuration(feed: "https://user@updates.example.test/appcast.xml")
        let malformedKey = StudioUpdateConfiguration(infoDictionary: [
            "CFBundleVersion": "12",
            StudioUpdateConfiguration.feedURLKey: "https://updates.example.test/appcast.xml",
            StudioUpdateConfiguration.publicKeyKey: Data(repeating: 0, count: 31).base64EncodedString(),
        ])

        #expect(!insecure.isConfigured)
        #expect(!credentialed.isConfigured)
        #expect(!malformedKey.isConfigured)
        #expect(malformedKey.issue?.contains("public key") == true)
    }

    @Test("only a strictly newer monotonic build is admitted")
    func monotonicUpgradePolicy() {
        let configuration = configuration()

        #expect(configuration.isConfigured)
        #expect(StudioBuildNumber("12.0.0") == StudioBuildNumber("12"))
        #expect(configuration.permitsUpgrade(to: "13"))
        #expect(configuration.permitsUpgrade(to: "12.1"))
        #expect(!configuration.permitsUpgrade(to: "12"))
        #expect(!configuration.permitsUpgrade(to: "11.99"))
        #expect(!configuration.permitsUpgrade(to: "beta"))
    }

    @Test("model blocks checks while service work may exist")
    func activeWorkGate() async {
        let updating = UpdateServiceStub(configuration: configuration())
        let service = StudioServiceStub()
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 1)
        let model = StudioAppModel(service: service, updater: updating)
        model.snapshot = maintenanceSnapshot(activeWorkCount: 0)

        model.checkForUpdates()
        await waitForUpdateAuthorization(model)

        #expect(service.refreshSnapshotCalls == 1)
        #expect(updating.checkCalls == 0)
        #expect(model.presentedError?.contains("could not safely begin") == true)
    }

    @Test("manual check is forwarded when the helper is authoritatively idle")
    func manualCheck() async {
        let updating = UpdateServiceStub(configuration: configuration())
        let service = StudioServiceStub()
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 0)
        let model = StudioAppModel(service: service, updater: updating)
        model.snapshot = maintenanceSnapshot(activeWorkCount: 0)

        #expect(model.canCheckForUpdates)
        model.checkForUpdates()
        await waitForUpdateAuthorization(model)

        #expect(service.refreshSnapshotCalls == 1)
        #expect(updating.checkCalls == 1)
        #expect(model.updateState == .checking)
        #expect(updating.admissionProvider?() == true)
    }

    @Test("local service activity invalidates an admitted update")
    func localActivityInvalidatesAdmission() async {
        let updating = UpdateServiceStub(configuration: configuration())
        let service = StudioServiceStub()
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 0)
        let model = StudioAppModel(service: service, updater: updating)

        model.checkForUpdates()
        await waitForUpdateAuthorization(model)
        #expect(updating.admissionProvider?() == true)

        model.isPerformingCommand = true
        model.isPerformingCommand = false
        #expect(updating.admissionProvider?() == false)
    }

    @Test("an active update session excludes new privileged work until dismissal")
    func activeUpdateExcludesPrivilegedWork() {
        let updating = UpdateServiceStub(configuration: configuration())
        let service = StudioServiceStub()
        let model = StudioAppModel(service: service, updater: updating)

        updating.stateDidChange?(.updateFound("13"))
        #expect(!model.canBeginPrivilegedOperation)
        model.importImage(at: URL(fileURLWithPath: "/tmp/blocked-during-update.iso"))
        #expect(service.importedURLs.isEmpty)
        #expect(model.presentedError?.contains("current software update") == true)

        updating.stateDidChange?(.ready)
        #expect(model.canBeginPrivilegedOperation)
    }

    @Test("install preparation authoritatively stops newly observed helper work")
    func installationPreparationStopsWork() async throws {
        let updating = UpdateServiceStub(configuration: configuration())
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.requiresEnabledRunner = true
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 0)
        service.helperMaintenanceResults = [.success(maintenanceSnapshot(activeWorkCount: 0))]
        let model = StudioAppModel(
            service: service,
            helperRegistration: UpdateHelperServiceStub(),
            updater: updating
        )

        try await updating.installationPreparation?()

        #expect(service.helperMaintenanceCalls == 1)
        #expect(service.refreshSnapshotCalls == 0)
        #expect(service.stopCalls == 0)
        #expect(model.snapshot.phase == .offline)
    }

    @Test("in-process update installation remains blocked when composite maintenance Stop fails")
    func installationPreparationBlocksOnCompositeStopFailure() async {
        let updating = UpdateServiceStub(configuration: configuration())
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.requiresEnabledRunner = true
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 0)
        service.helperMaintenanceResults = [.failure(UpdateTestError.stopUnconfirmed)]
        let model = StudioAppModel(
            service: service,
            helperRegistration: UpdateHelperServiceStub(),
            updater: updating
        )

        await #expect(throws: UpdateTestError.self) {
            try await updating.installationPreparation?()
        }

        #expect(service.helperMaintenanceCalls == 1)
        _ = model
    }

    @Test("update installation rejects unavailable session evidence after maintenance Stop")
    func installationPreparationRequiresZeroSessionEvidence() async {
        let updating = UpdateServiceStub(configuration: configuration())
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.requiresEnabledRunner = true
        var unconfirmed = maintenanceSnapshot(activeWorkCount: 0)
        unconfirmed.sessionTelemetryAvailability = .unavailable
        service.initialSnapshot = unconfirmed
        service.helperMaintenanceResults = [.success(unconfirmed)]
        let model = StudioAppModel(
            service: service,
            helperRegistration: UpdateHelperServiceStub(),
            updater: updating
        )

        await #expect(throws: (any Error).self) {
            try await updating.installationPreparation?()
        }

        #expect(service.helperMaintenanceCalls == 1)
        _ = model
    }

    @Test("paused installation retries only after authoritative preparation succeeds")
    func deferredInstallationRetry() async {
        let controller = StudioUpdateController(configuration: configuration())
        var preparationAttempts = 0
        var installationInvocations = 0
        controller.installationPreparation = {
            preparationAttempts += 1
            if preparationAttempts == 1 { throw UpdateTestError.stopUnconfirmed }
        }

        controller.postponeInstallationUntilPrepared(version: "13") {
            installationInvocations += 1
        }
        await waitUntil { controller.canRetryDeferredInstallation }

        #expect(controller.state.deferredVersion == "13")
        #expect(installationInvocations == 0)

        controller.retryDeferredInstallation()
        await waitUntil { installationInvocations == 1 }

        #expect(preparationAttempts == 2)
        #expect(controller.state == .installing("13"))
    }

    @Test("dismissing an already installing update keeps lifecycle maintenance held")
    func installingDismissalRemainsPending() {
        let controller = StudioUpdateController(configuration: configuration())

        controller.recordUserDismiss(version: "13", installationAlreadyStarted: true)

        #expect(controller.state == .installing("13"))
        #expect(controller.state.holdsLifecycleMaintenance)
    }

    @Test("Sparkle no-update abort does not overwrite the eligible-update result")
    func noUpdateAbortRemainsInformational() {
        let controller = StudioUpdateController(configuration: configuration())

        controller.recordNoEligibleUpdate("IPXease is up to date.")
        controller.recordNoUpdateAbort("No update found.")

        #expect(controller.state == .noEligibleUpdate("IPXease is up to date."))
    }

    private func configuration(
        feed: String = "https://updates.example.test/appcast.xml"
    ) -> StudioUpdateConfiguration {
        StudioUpdateConfiguration(infoDictionary: [
            "CFBundleVersion": "12",
            StudioBuildInfo.releaseChannelKey: "Stable",
            StudioUpdateConfiguration.feedURLKey: feed,
            StudioUpdateConfiguration.publicKeyKey: Data(repeating: 0xA5, count: 32).base64EncodedString(),
        ])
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

    private func waitForUpdateAuthorization(_ model: StudioAppModel) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(2))
        while model.isAuthorizingUpdateCheck {
            guard clock.now < deadline else {
                Issue.record("Timed out waiting for authoritative update admission")
                return
            }
            await Task.yield()
        }
    }

    private func waitUntil(
        timeout: Duration = .seconds(2),
        condition: @escaping @MainActor () -> Bool
    ) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while !condition() {
            guard clock.now < deadline else {
                Issue.record("Timed out waiting for the update lifecycle transition")
                return
            }
            await Task.yield()
        }
    }
}

@MainActor
private final class UpdateHelperServiceStub: HelperServiceManaging {
    var status: HelperRegistrationStatus = .enabled

    func register() throws {}
    func unregister() async throws { status = .notRegistered }
}

private enum UpdateTestError: LocalizedError {
    case stopUnconfirmed

    var errorDescription: String? { "The helper did not confirm Stop." }
}

private extension StudioUpdateState {
    var deferredVersion: String? {
        guard case .installationDeferred(let version, _) = self else { return nil }
        return version
    }
}

@MainActor
private final class UpdateServiceStub: StudioUpdating {
    let configuration: StudioUpdateConfiguration
    var state: StudioUpdateState = .ready
    var canCheckForUpdates = true
    var canRetryDeferredInstallation = false
    var stateDidChange: ((StudioUpdateState) -> Void)?
    var admissionProvider: (() -> Bool)?
    var installationPreparation: (() async throws -> Void)?
    var checkCalls = 0
    var retryCalls = 0

    init(configuration: StudioUpdateConfiguration) {
        self.configuration = configuration
    }

    func checkForUpdates() {
        checkCalls += 1
        state = .checking
        stateDidChange?(state)
    }

    func retryDeferredInstallation() {
        retryCalls += 1
    }
}
