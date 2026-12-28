import Foundation
import PXECore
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
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 0)
        service.refreshSnapshotResults = [.success(maintenanceSnapshot(activeWorkCount: 1))]
        let model = StudioAppModel(service: service, updater: updating)

        model.checkForUpdates()
        await waitForUpdateAuthorization(model)

        #expect(service.refreshSnapshotCalls == 1)
        #expect(updating.checkCalls == 0)
        #expect(updating.admissionProvider?() == false)
        #expect(!model.isAuthorizingUpdateCheck)
        #expect(model.presentedError?.contains("could not safely begin") == true)
    }

    @Test("hosted download activity blocks the check and leaves transfer controls available until retry")
    func hostedDownloadAdmission() async {
        let updating = UpdateServiceStub(configuration: configuration())
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.requiresEnabledRunner = true
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 0)
        service.hostedDownloadActivity = { true }
        service.downloadListingResults = [.success(.init(revision: 7))]
        let model = StudioAppModel(service: service, updater: updating)

        model.checkForUpdates()
        await waitForUpdateAuthorization(model)
        #expect(updating.checkCalls == 0)
        #expect(updating.admissionProvider?() == false)
        #expect(model.canManageDownloads)
        #expect(model.presentedError?.contains("download") == true)
        #expect(service.downloadListingResults.count == 1)

        service.hostedDownloadActivity = { false }
        model.checkForUpdates()
        await waitForUpdateAuthorization(model)
        #expect(updating.checkCalls == 1)
        #expect(updating.admissionDuringCheck == true)
        #expect(service.downloadListingResults.count == 1)
    }

    @Test("a completed queue command invalidates an earlier idle observation")
    func downloadQueuedDuringUpdateAdmission() async throws {
        let updating = UpdateServiceStub(configuration: configuration())
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.requiresEnabledRunner = true
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 0)
        service.downloadMutationResults = [.success(.init(commandID: UUID(), listing: .init(revision: 1)))]
        let provider = DownloadProviderManifest.builtInUbuntu
        let artifact = try #require(provider.artifacts.first)
        let model = StudioAppModel(service: service, updater: updating)
        var pending: CheckedContinuation<Bool, Never>?
        service.hostedDownloadActivity = { await withCheckedContinuation { pending = $0 } }
        defer { pending?.resume(returning: true) }

        model.checkForUpdates()
        await waitUntil { pending != nil }
        let reply = try #require(pending)
        model.createDownload(provider: provider, artifact: artifact, automaticallyImport: true)
        await waitUntil { !model.isDownloadDomainBusy }
        #expect(service.downloadCreationCalls.count == 1)
        #expect(model.downloadListing.revision == 1)
        pending = nil
        reply.resume(returning: false)
        await waitForUpdateAuthorization(model)

        #expect(updating.checkCalls == 0)
        #expect(updating.admissionProvider?() == false)
        #expect(model.canManageDownloads)
    }

    @Test("an update cannot trigger first-listing recovery and dismissal restores it")
    func deferFirstDownloadRead() async {
        let updating = UpdateServiceStub(configuration: configuration())
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.requiresEnabledRunner = true
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 0)
        service.downloadListingResults = [.success(.init(revision: 7))]
        let model = StudioAppModel(service: service, updater: updating)

        model.checkForUpdates()
        await waitForUpdateAuthorization(model)
        #expect(updating.admissionDuringCheck == true)
        await model.refreshDownloads()
        #expect(service.downloadListingResults.count == 1)
        #expect(!model.isRefreshingDownloads)

        updating.stateDidChange?(.ready)
        await model.refreshDownloads()
        #expect(model.downloadListing.revision == 7)
    }

    @Test("Downloads settings waits for update dismissal only while visible", arguments: [false, true])
    func deferredDownloadSettings(close: Bool) async {
        let updating = UpdateServiceStub(configuration: configuration())
        let service = StudioServiceStub()
        service.downloadListingResults = [.success(.init(revision: 7))]
        let model = StudioAppModel(service: service, updater: updating)
        updating.stateDidChange?(.checking)
        var started = false
        var returned = false
        let load = Task { @MainActor in
            started = true
            await model.refreshDownloadsForSettings()
            returned = true
        }
        defer { load.cancel() }
        await waitUntil { started }
        #expect(!returned)
        #expect(service.downloadListingResults.count == 1)

        if close {
            load.cancel()
            await waitUntil { returned }
        }
        updating.stateDidChange?(.ready)
        await waitUntil { returned }
        #expect(service.downloadListingResults.count == (close ? 1 : 0))
        #expect(model.downloadListing.revision == (close ? 0 : 7))
        #expect(!model.isRefreshingDownloads)
    }

    @Test("a refreshed active session stops the check before synchronous updater callbacks")
    func refreshedSessionBlocksCheck() async {
        let updating = UpdateServiceStub(configuration: configuration())
        let service = StudioServiceStub()
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 0)
        var refreshed = service.initialSnapshot
        refreshed.sessions = [.init(
            id: UUID(), deviceName: "Fixture", manufacturer: "", macAddress: "", ipAddress: "",
            firmware: "", architecture: "", imageName: "", stage: .transferring,
            bytesPerSecond: nil, startedAt: refreshed.generatedAt, endedAt: nil, lastSeen: refreshed.generatedAt
        )]
        service.refreshSnapshotResults = [.success(refreshed)]
        let model = StudioAppModel(service: service, updater: updating)

        model.checkForUpdates()
        await waitForUpdateAuthorization(model)

        #expect(updating.checkCalls == 0)
        #expect(updating.admissionProvider?() == false)
        #expect(model.activeWorkCount == 1)
    }

    @Test("manual check is forwarded when the helper is authoritatively idle")
    func manualCheck() async {
        let updating = UpdateServiceStub(configuration: configuration())
        let service = StudioServiceStub()
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 0)
        let model = StudioAppModel(service: service, updater: updating)

        #expect(model.canCheckForUpdates)
        model.checkForUpdates()
        #expect(model.isAuthorizingUpdateCheck)
        #expect(!model.canCheckForUpdates)
        #expect(model.updateCheckHelp.contains("confirming"))
        await waitForUpdateAuthorization(model)

        #expect(service.refreshSnapshotCalls == 1)
        #expect(updating.checkCalls == 1)
        #expect(updating.admissionDuringCheck == true)
        #expect(model.updateState == .checking)
        #expect(!model.canCheckForUpdates)
        #expect(model.updateCheckHelp.contains("checking the configured appcast"))
        #expect(updating.admissionProvider?() == true)
    }

    enum InvalidRefresh: CaseIterable, Sendable {
        case stale, unavailable, expired, future, olderRevision, earlierObservation
    }

    @Test("offline and zero work cannot authorize an update without a current accepted refresh",
          arguments: InvalidRefresh.allCases)
    func rejectsUnconfirmedRefresh(_ reason: InvalidRefresh) async {
        let now = Date(timeIntervalSince1970: 20_000)
        let updating = UpdateServiceStub(configuration: configuration())
        let service = StudioServiceStub()
        var cached = maintenanceSnapshot(activeWorkCount: 0)
        cached.revision = 7
        cached.generatedAt = now.addingTimeInterval(-1)
        cached.staleAfter = 15
        let reply = invalidReply(reason, cached: cached, now: now)
        service.initialSnapshot = cached
        service.refreshSnapshotResults = [.success(reply)]
        let model = StudioAppModel(service: service, updater: updating, currentDate: { now })

        model.checkForUpdates()
        await waitForUpdateAuthorization(model)

        #expect(service.refreshSnapshotCalls == 1)
        #expect(updating.checkCalls == 0)
        #expect(updating.admissionProvider?() == false)
        #expect(model.presentedError?.contains("current service status") == true)
    }

    @Test("a same-revision refresh can restore idle evidence and callbacks recheck freshness")
    func rechecksUpdateEvidence() async {
        let now = Date(timeIntervalSince1970: 20_000)
        let updating = UpdateServiceStub(configuration: configuration())
        let service = StudioServiceStub()
        var refreshed = maintenanceSnapshot(activeWorkCount: 0)
        refreshed.generatedAt = now
        refreshed.staleAfter = 15
        service.initialSnapshot = refreshed
        service.initialSnapshot.generatedAt = now.addingTimeInterval(-16)
        service.refreshSnapshotResults = [.success(refreshed)]
        let model = StudioAppModel(service: service, updater: updating, currentDate: { now })

        model.checkForUpdates()
        await waitForUpdateAuthorization(model)

        #expect(updating.admissionDuringCheck == true)
        #expect(model.snapshot.generatedAt == now)
        model.snapshot.markConnectionStale(at: now)
        #expect(updating.admissionProvider?() == false)
        model.snapshot = refreshed
        model.snapshot.connectionState = .unavailable
        #expect(updating.admissionProvider?() == false)
        model.snapshot = refreshed
        model.snapshot.generatedAt = now.addingTimeInterval(-16)
        #expect(updating.admissionProvider?() == false)
    }

    @Test("sleep and quit revoke an idle check even when its snapshot remains current", arguments: [false, true])
    func revokeUpdateAdmission(quit: Bool) async {
        let service = StudioServiceStub()
        let updating = UpdateServiceStub(configuration: configuration())
        let idle = maintenanceSnapshot(activeWorkCount: 0)
        service.initialSnapshot = idle
        let model = StudioAppModel(
            service: service, helperRegistration: UpdateHelperServiceStub(), updater: updating,
            interfaceDiscovery: { [] }, currentDate: { idle.generatedAt }
        )
        defer { if !quit { model.prepareForApplicationTermination() } }
        model.checkForUpdates()
        await waitForUpdateAuthorization(model)
        #expect(updating.admissionProvider?() == true)

        if quit {
            model.prepareForApplicationTermination()
        } else {
            model.handleSystemSleep()
            model.handleSystemWake()
        }
        #expect(model.snapshot.connectionState == .available)
        #expect(updating.admissionProvider?() == false)
    }

    @Test("late authorization cannot check for updates or replace wake evidence after sleep or quit",
          arguments: [false, true], [false, true])
    func interruptedUpdateCheck(quit: Bool, fail: Bool) async throws {
        let service = StudioServiceStub()
        let updating = UpdateServiceStub(configuration: configuration())
        let idle = maintenanceSnapshot(activeWorkCount: 0)
        service.initialSnapshot = idle
        var pending: CheckedContinuation<StudioSnapshot, any Error>?
        service.refreshSnapshotHandler = { try await withCheckedThrowingContinuation { pending = $0 } }
        defer { pending?.resume(throwing: CancellationError()) }
        let model = StudioAppModel(
            service: service, helperRegistration: UpdateHelperServiceStub(), updater: updating,
            interfaceDiscovery: { [] }, currentDate: { idle.generatedAt }
        )
        defer { if !quit { model.prepareForApplicationTermination() } }
        model.checkForUpdates()
        await waitUntil { pending != nil }
        let reply = try #require(pending)
        pending = nil
        service.refreshSnapshotHandler = nil
        if quit {
            model.prepareForApplicationTermination()
        } else {
            model.handleSystemSleep()
            model.handleSystemWake()
        }
        var late = idle
        late.revision += 1
        if fail { reply.resume(throwing: CancellationError()) } else { reply.resume(returning: late) }
        await waitForUpdateAuthorization(model)

        #expect(updating.checkCalls == 0)
        #expect(updating.admissionProvider?() == false)
        #expect(model.snapshot.revision == idle.revision)
        let outcome = model.operations.history.first { $0.key == .updateAuthorization }?.outcome
        #expect(outcome == .cancelled)
        #expect(model.presentedError?.contains("begin an update check") != true)
    }

    @Test("a pre-sleep maintenance Stop cannot install until a fresh retry succeeds after wake")
    func interruptedUpdateStop() async throws {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.requiresEnabledRunner = true
        let idle = maintenanceSnapshot(activeWorkCount: 0)
        service.initialSnapshot = idle
        var pending: CheckedContinuation<StudioSnapshot, any Error>?
        service.helperMaintenanceHandler = { try await withCheckedThrowingContinuation { pending = $0 } }
        defer { pending?.resume(throwing: CancellationError()) }
        let controller = StudioUpdateController(configuration: configuration())
        let model = StudioAppModel(
            service: service, helperRegistration: UpdateHelperServiceStub(), updater: controller,
            interfaceDiscovery: { [] }, currentDate: { idle.generatedAt }
        )
        defer { model.prepareForApplicationTermination() }
        var installs = 0
        controller.postponeInstallationUntilPrepared(version: "13") { installs += 1 }
        await waitUntil { pending != nil }
        let reply = try #require(pending)
        pending = nil
        service.helperMaintenanceHandler = nil
        model.handleSystemSleep()
        model.handleSystemWake()
        var late = idle
        late.revision += 1
        reply.resume(returning: late)
        await waitUntil { model.canRetryUpdateInstallation || installs != 0 }
        #expect(installs == 0)
        #expect(model.snapshot.revision == idle.revision)
        #expect(model.canRetryUpdateInstallation)

        model.retryUpdateInstallation()
        await waitUntil { installs != 0 || model.canRetryUpdateInstallation }
        #expect(installs == 1)
        #expect(service.helperMaintenanceCalls == 2)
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

    @Test("Unconfirmed Windows cleanup offers Stop without claiming a closed share or idle work", arguments: [false, true])
    func unconfirmedWindowsStop(otherShare: Bool) async {
        let updating = UpdateServiceStub(configuration: configuration())
        let observedAt = Date(timeIntervalSince1970: 20_000)
        let instruction = "Choose Stop Server to retry Windows cleanup."
        let endpoint = ServiceBindEndpoint(address: "192.0.2.2", port: 445, transport: .tcp, interfaceName: "fixture0")
        let smb = StudioSnapshotPresentation.adaptService(.init(
            kind: .smb, lifecycle: .failed, bindEndpoints: otherShare ? [endpoint] : [],
            observedAt: observedAt, lastTransitionAt: observedAt,
            lastError: instruction,
            healthEvidence: [.init(kind: .notObserved, summary: instruction, observedAt: observedAt)]
        ), kind: .smb)
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        initial.generatedAt = observedAt
        initial.services = [smb]
        initial.phase = InProcessStudioService.combinedPhase(backendState: .failed, services: initial.services)
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.requiresEnabledRunner = true
        service.initialSnapshot = initial
        var failedStop = initial
        failedStop.revision += 1
        service.helperMaintenanceResults = [.success(failedStop)]
        let model = StudioAppModel(
            service: service, helperRegistration: UpdateHelperServiceStub(), updater: updating,
            interfaceDiscovery: { [] }, currentDate: { observedAt }, launchArguments: []
        )

        #expect(model.shellStatus == .attention)
        #expect(model.snapshot.windowsRecoveryMessage == instruction)
        let guidance = model.snapshot.windowsRecoveryGuidance
        #expect(guidance?.hasPrefix("Stop Server can interrupt other installations.") == true)
        #expect(guidance?.hasSuffix(instruction) == true)
        #expect(model.serverStopConfirmation(quitting: false).contains("Wait for confirmation"))
        #expect(model.serverStopConfirmation(quitting: true).contains("without confirmation"))
        let configured = "Configured · TCP 192.0.2.2:445 on fixture0"
        #expect(smb.endpointSummary == (otherShare ? configured : "Binding unconfirmed"))
        #expect(model.presentedActiveSessionCountText == "Unavailable")
        #expect(model.presentedActiveWorkCount == nil)
        #expect(model.activeWorkMayExist)
        #expect(model.serverToggleTitle == "Stop Server")
        #expect(model.canToggleServer)
        #expect(!model.canPrepareForUpdate)
        await #expect(throws: (any Error).self) { try await updating.installationPreparation?() }
        #expect(service.helperMaintenanceCalls == 1)
        #expect(model.snapshot.revision == failedStop.revision)
        #expect(model.canToggleServer)

        initial.connectionState = .stale
        #expect(initial.windowsRecoveryMessage == nil)
        #expect(initial.windowsRecoveryGuidance == nil)
        initial.connectionState = .available
        initial.services[0].observationAvailability = .stale
        #expect(initial.windowsRecoveryMessage == nil)
        initial.services[0].observationAvailability = .available
        initial.services[0].lifecycle = .stopping
        #expect(initial.windowsRecoveryMessage == nil)
        #expect(initial.services[0].endpointSummary == (otherShare ? configured : "Cleanup in progress"))
        initial.services[0].lifecycle = .unavailable
        #expect(initial.windowsRecoveryMessage == nil)
        #expect(initial.services[0].endpointSummary == (otherShare ? configured : "Binding status unavailable"))
        initial.services[0].lifecycle = .stopped
        initial.services[0].bindEndpoints = []
        #expect(initial.windowsRecoveryMessage == nil)
        #expect(initial.services[0].endpointSummary == "Not bound")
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

    @Test("retry requires a current accepted Stop and accepts a fresh same-revision recovery",
          arguments: InvalidRefresh.allCases)
    func retryRechecksStop(_ reason: InvalidRefresh) async {
        let now = Date(timeIntervalSince1970: 20_000)
        let controller = StudioUpdateController(configuration: configuration())
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.requiresEnabledRunner = true
        var idle = maintenanceSnapshot(activeWorkCount: 0)
        idle.revision = 7
        idle.generatedAt = now.addingTimeInterval(-1)
        idle.staleAfter = 15
        service.initialSnapshot = idle
        let invalid = invalidReply(reason, cached: idle, now: now)
        var recovered = idle
        recovered.revision = max(idle.revision, invalid.revision)
        recovered.generatedAt = now
        service.helperMaintenanceResults = [
            .failure(UpdateTestError.stopUnconfirmed), .success(invalid), .success(recovered),
        ]
        let model = StudioAppModel(
            service: service,
            helperRegistration: UpdateHelperServiceStub(),
            updater: controller,
            currentDate: { now }
        )
        var installs = 0
        controller.postponeInstallationUntilPrepared(version: "13") { installs += 1 }
        await waitUntil { model.canRetryUpdateInstallation }

        var busy = idle
        busy.phase = .online
        busy.authoritativeActiveWorkCount = 2
        model.applySnapshot(busy)
        model.retryUpdateInstallation()
        await waitUntil { model.canRetryUpdateInstallation || installs != 0 }
        #expect(installs == 0)
        #expect(model.canRetryUpdateInstallation)

        model.retryUpdateInstallation()
        await waitUntil { installs != 0 || model.canRetryUpdateInstallation }
        #expect(installs == 1)
        #expect(service.helperMaintenanceCalls == 3)
        #expect(!model.canRetryUpdateInstallation)
    }

    @Test("an aborted deferred installation cannot be retried")
    func abortDiscardsRetry() async {
        let controller = StudioUpdateController(configuration: configuration())
        controller.installationPreparation = { throw UpdateTestError.stopUnconfirmed }
        controller.postponeInstallationUntilPrepared(version: "13") { Issue.record("Aborted installation resumed") }
        await waitUntil { controller.canRetryDeferredInstallation }

        controller.recordUpdateAbort(CancellationError())
        #expect(!controller.canRetryDeferredInstallation)
        controller.retryDeferredInstallation()
        #expect(!controller.state.holdsLifecycleMaintenance)
    }

    @Test("abort and confirmed quit discard late preparation successes and failures",
          arguments: [false, true], [false, true])
    func discardInterruptedPreparation(quit: Bool, fail: Bool) async {
        let controller = StudioUpdateController(configuration: configuration())
        let service = StudioServiceStub()
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 0)
        let model = StudioAppModel(service: service, helperRegistration: UpdateHelperServiceStub(), updater: controller)
        var release: CheckedContinuation<Void, Never>?
        var returned = false
        var installs = 0
        controller.installationPreparation = {
            await withCheckedContinuation { release = $0 }
            returned = true
            if fail { throw UpdateTestError.stopUnconfirmed }
        }
        controller.postponeInstallationUntilPrepared(version: "13") { installs += 1 }
        await waitUntil { release != nil }
        if quit {
            let proceeds = await model.stopForApplicationTermination()
            #expect(proceeds)
        } else {
            controller.recordUpdateAbort(CancellationError())
        }
        let interruptedState = controller.state
        release?.resume()
        await waitUntil { returned }
        #expect(installs == 0)
        #expect(!model.canRetryUpdateInstallation)
        #expect(controller.state == interruptedState)
    }

    @Test("an admitted installation can request termination exactly once")
    func admittedInstallationCanQuit() async {
        let controller = StudioUpdateController(configuration: configuration())
        let service = StudioServiceStub()
        service.initialSnapshot = maintenanceSnapshot(activeWorkCount: 0)
        let model = StudioAppModel(service: service, helperRegistration: UpdateHelperServiceStub(), updater: controller)
        var termination: Task<Bool, Never>?
        var installs = 0
        controller.postponeInstallationUntilPrepared(version: "13") {
            installs += 1
            termination = Task { await model.stopForApplicationTermination() }
        }
        controller.recordUserDismiss(version: "13", installationAlreadyStarted: true)
        await waitUntil { termination != nil }
        let proceeds = await termination?.value

        #expect(proceeds == true)
        #expect(service.prepareForTerminationCalls == 1)
        #expect(installs == 1)
        #expect(!model.canRetryUpdateInstallation)
        #expect(model.updateState == .installing("13"))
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

    private func invalidReply(_ reason: InvalidRefresh, cached: StudioSnapshot, now: Date) -> StudioSnapshot {
        var reply = cached
        reply.generatedAt = now
        switch reason {
        case .stale: reply.markConnectionStale(at: now)
        case .unavailable: reply.connectionState = .unavailable
        case .expired:
            reply.revision += 1
            reply.generatedAt = now.addingTimeInterval(-16)
        case .future:
            reply.revision += 1
            reply.generatedAt = now.addingTimeInterval(3_600)
        case .olderRevision: reply.revision -= 1
        case .earlierObservation: reply.generatedAt = now.addingTimeInterval(-2)
        }
        return reply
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
    private(set) var admissionDuringCheck: Bool?
    var retryCalls = 0

    init(configuration: StudioUpdateConfiguration) {
        self.configuration = configuration
    }

    func checkForUpdates() {
        checkCalls += 1
        state = .checking
        stateDidChange?(state)
        admissionDuringCheck = admissionProvider?()
    }

    func retryDeferredInstallation() {
        retryCalls += 1
    }

    func cancelPendingInstallation() {
        canRetryDeferredInstallation = false
    }
}
