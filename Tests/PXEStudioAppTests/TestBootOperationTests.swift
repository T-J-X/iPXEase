import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Local test-client operation contract", .serialized)
@MainActor
struct TestBootOperationTests {
    @Test("launch is app-owned, tracked, and rejects a duplicate while pending")
    func launchRejectsDuplicateWhilePending() async throws {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false

        var continuation: CheckedContinuation<PXECore.TestClientStatus, Never>?
        var released = false
        service.testClientLaunchHandler = { _, _, _, _ in
            if released { return PXECore.TestClientStatus(running: false) }
            return await withCheckedContinuation { continuation = $0 }
        }

        let model = try await readyModel(service: service)
        #expect(model.testBootLaunchAvailability.isEnabled)

        let firstLaunch = Task {
            await model.launchTestBoot(
                firmware: .uefiX64,
                diskMegabytes: 65_536,
                displayCocoa: true
            )
        }
        do {
            try await waitUntil {
                service.testClientLaunchCalls == 1 && model.isTestClientOperationRunning
            }
            #expect(!model.testBootLaunchAvailability.isEnabled)
            await model.launchTestBoot(firmware: .legacyBIOS)
            #expect(service.testClientLaunchCalls == 1)
            #expect(model.presentedError?.contains("Launching local test client") == true)
            released = true
            continuation?.resume(returning: PXECore.TestClientStatus(running: true))
            continuation = nil
            await firstLaunch.value
        } catch {
            released = true
            continuation?.resume(returning: PXECore.TestClientStatus(running: false))
            continuation = nil
            firstLaunch.cancel()
            await firstLaunch.value
            throw error
        }

        #expect(!model.isTestClientOperationRunning)
        #expect(model.testClientStatus?.running == true)
        #expect(model.operations.history.first?.key == .testClient)
        #expect(model.operations.history.first?.outcome == .succeeded)
        #expect(service.startQualificationCaptureCalls == 0)
    }

    @Test("stop is tracked for a running owned client")
    func stopRequiresRunningClient() async throws {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        let model = try await readyModel(service: service)

        #expect(!model.testBootStopAvailability.isEnabled)
        await model.stopTestBoot()
        #expect(service.testClientStopCalls == 0)

        model.testClientStatus = PXECore.TestClientStatus(running: true)
        #expect(model.testBootStopAvailability.isEnabled)
        await model.stopTestBoot()

        #expect(service.testClientStopCalls == 1)
        #expect(model.testClientStatus?.running == false)
        #expect(model.operations.history.first?.key == .testClient)
        #expect(model.operations.history.first?.outcome == .succeeded)
    }

    @Test("launch requires explicit online service, current preflight, and immutable Active publication")
    func launchRequiresExplicitAuthorities() async throws {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        let model = try await readyModel(service: service)

        model.snapshot.phase = .offline
        #expect(!model.testBootLaunchAvailability.isEnabled)
        #expect(model.testBootLaunchAvailability.help.contains("Start PXE services explicitly"))
        await model.launchTestBoot(firmware: .uefiX64)
        #expect(service.startQualificationCaptureCalls == 0)
        #expect(service.testClientLaunchCalls == 0)

        model.snapshot.phase = .online
        model.snapshot.activeBootMenu = nil
        #expect(!model.testBootLaunchAvailability.isEnabled)
        #expect(model.testBootLaunchAvailability.help.contains("immutable Active"))

        model.snapshot.activeBootMenu = readySnapshot().activeBootMenu
        let observed = model.snapshot.generatedAt
        for offset in [-60.0, 60.0] {
            model.snapshot.activeBootMenu?.observedAt = observed.addingTimeInterval(offset)
            #expect(!model.testBootLaunchAvailability(for: .uefiX64).isEnabled)
            #expect(model.testBootLaunchAvailability.help.contains("Refresh service status"))
            await model.launchTestBoot(firmware: .uefiX64)
            #expect(service.testClientLaunchCalls == 0)
        }
        model.snapshot.activeBootMenu?.observedAt = observed
        model.snapshot.activeBootMenu?.desiredMatchesActive = nil
        #expect(!model.testBootLaunchAvailability.isEnabled)
        #expect(model.testBootLaunchAvailability.help.contains("did not report"))
        await model.launchTestBoot(firmware: .uefiX64)
        #expect(service.testClientLaunchCalls == 0)

        model.snapshot.activeBootMenu?.desiredMatchesActive = true
        model.snapshot.activeBootMenu?.entries[0].allowedFirmware = [.uefiX64]
        #expect(!model.testBootLaunchAvailability(for: .legacyBIOS).isEnabled)
        #expect(model.testBootLaunchAvailability(for: .legacyBIOS).help.contains("Legacy BIOS"))

        model.httpPort += 1
        #expect(!model.testBootLaunchAvailability.isEnabled)
        #expect(model.testBootLaunchAvailability.help.contains("current preflight"))

        model.interfaceName = ""
        #expect(!model.testBootLaunchAvailability.isEnabled)
        #expect(model.testBootLaunchAvailability.help.contains("wired IPv4"))
    }

    @Test("production keeps Test Boot disabled without a reviewed client-only launcher")
    func launchRequiresClientOnlyLauncherCapability() async throws {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        let model = try await readyModel(
            service: service,
            clientOnlyLauncherAvailable: false
        )

        #expect(!model.testBootLaunchAvailability.isEnabled)
        #expect(model.testBootLaunchAvailability.help.contains("Set up and review installed QEMU"))
        await model.launchTestBoot(firmware: .uefiX64)
        #expect(service.testClientLaunchCalls == 0)
        #expect(service.startQualificationCaptureCalls == 0)
    }

    @Test("failed cleanup remains actionable after launch failure and a failed Stop")
    func cleanupFailurePreservesStopRetry() async throws {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.testClientLaunchHandler = { _, _, _, _ in throw FixtureFailure.injected }
        service.testClientStopHandler = { throw FixtureFailure.injected }
        service.testClientStatusResult = PXECore.TestClientStatus(running: false,
            cleanupDetail: "Network cleanup remains owned.")
        let model = try await readyModel(service: service)

        await model.launchTestBoot(firmware: .uefiX64)
        #expect(!model.testBootLaunchAvailability.isEnabled)
        #expect(model.testBootStopAvailability.isEnabled)
        #expect(model.testClientStatus?.cleanupDetail != nil)

        await model.stopTestBoot()
        #expect(model.testBootStopAvailability.isEnabled)
        #expect(model.testClientStatus?.cleanupDetail != nil)
        service.testClientStopHandler = nil
        await model.stopTestBoot()
        #expect(model.testClientStatus?.cleanupDetail == nil)
        #expect(!model.testBootStopAvailability.isEnabled)
    }

    private func readyModel(
        service: StudioServiceStub,
        clientOnlyLauncherAvailable: Bool = true
    ) async throws -> StudioAppModel {
        let snapshot = readySnapshot()
        service.initialSnapshot = snapshot
        service.diagnosticResults = [.success(snapshot)]
        let model = StudioAppModel(
            service: service,
            clientOnlyTestBootLauncherAvailable: clientOnlyLauncherAvailable,
            interfaceDiscovery: {
                [StudioNetworkInterface(
                    name: "en7",
                    displayName: "Ethernet",
                    address: "192.0.2.10"
                )]
            }
        )
        model.runDiagnostics()
        try await waitUntil { !model.isDiagnosticsRunning }
        #expect(model.preflightState == .passed)
        return model
    }

    private func readySnapshot() -> StudioSnapshot {
        var snapshot = StudioSnapshot.empty
        snapshot.phase = .online
        snapshot.connectionState = .available
        snapshot.selectedInterface = "en7"
        snapshot.interfaceLabel = "Ethernet · en7"
        snapshot.serverAddress = "192.0.2.10"
        snapshot.images = [
            StudioBootImage(
                id: UUID(uuidString: "11111111-1111-4111-8111-111111111111")!,
                name: "Verified test media",
                release: "Current",
                family: .ubuntu,
                architecture: "x86_64",
                sizeBytes: 1_024,
                readiness: .ready,
                secureBoot: false,
                supportedFirmware: [.legacyBIOS, .uefiX64],
                checksum: String(repeating: "a", count: 64),
                importedAt: Date(timeIntervalSince1970: 1_800_000_000)
            ),
        ]
        snapshot.diagnostics = [
            StudioDiagnosticCheck(
                id: "router-dhcp",
                title: "Router DHCP authority",
                detail: "Existing DHCP authority remains authoritative.",
                remediation: nil,
                symbol: "network",
                status: .passed
            ),
        ]
        snapshot.activeBootMenu = PXECore.BootMenuPublicationSnapshot(
            state: .active,
            generationID: UUID(uuidString: "22222222-2222-4222-8222-222222222222"),
            catalogRevision: 7,
            entries: [
                PXECore.BootMenuPublicationEntry(
                    id: "verified-test-media",
                    imageID: snapshot.images[0].id,
                    title: "Verified test media",
                    allowedFirmware: [.legacyBIOS, .uefiX64],
                    scriptPath: "menu/verified-test-media.ipxe"
                ),
            ],
            defaultEntryID: "verified-test-media",
            timeoutMilliseconds: 5_000,
            desiredMatchesActive: true,
            observedAt: snapshot.generatedAt
        )
        return snapshot
    }

    private enum FixtureFailure: Error { case timedOut, injected }
    private func waitUntil(condition: @escaping @MainActor () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !condition() {
            guard ContinuousClock.now < deadline else { throw FixtureFailure.timedOut }
            try await Task.sleep(for: .milliseconds(1))
        }
    }
}
