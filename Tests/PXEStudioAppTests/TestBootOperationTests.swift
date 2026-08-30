import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Local test-client operation contract", .serialized)
@MainActor
struct TestBootOperationTests {
    @Test("launch is daemon-backed, tracked, and rejects a duplicate while pending")
    func launchRejectsDuplicateWhilePending() async {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false

        var continuation: CheckedContinuation<PXECore.TestClientStatus, Never>?
        service.testClientLaunchHandler = { _, _, _, _ in
            await withCheckedContinuation { continuation = $0 }
        }

        let model = await readyModel(service: service)
        #expect(model.testBootLaunchAvailability.isEnabled)

        let firstLaunch = Task {
            await model.launchTestBoot(
                firmware: .uefiX64,
                diskMegabytes: 65_536,
                displayCocoa: true
            )
        }
        await waitUntil {
            service.testClientLaunchCalls == 1 && model.isTestClientOperationRunning
        }

        #expect(!model.testBootLaunchAvailability.isEnabled)
        await model.launchTestBoot(firmware: .legacyBIOS)
        #expect(service.testClientLaunchCalls == 1)
        #expect(model.presentedError?.contains("Launching local test client") == true)

        continuation?.resume(returning: PXECore.TestClientStatus(running: true))
        await firstLaunch.value

        #expect(!model.isTestClientOperationRunning)
        #expect(model.testClientStatus?.running == true)
        #expect(model.operations.history.first?.key == .testClient)
        #expect(model.operations.history.first?.outcome == .succeeded)
        #expect(service.startQualificationCaptureCalls == 0)
    }

    @Test("stop is tracked and only available for a daemon-reported running client")
    func stopRequiresRunningClient() async {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        let model = await readyModel(service: service)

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
    func launchRequiresExplicitAuthorities() async {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        let model = await readyModel(service: service)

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
    func launchRequiresClientOnlyLauncherCapability() async {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        let model = await readyModel(
            service: service,
            clientOnlyLauncherAvailable: false
        )

        #expect(!model.testBootLaunchAvailability.isEnabled)
        #expect(model.testBootLaunchAvailability.help.contains("client-only QEMU launcher"))
        #expect(model.testBootLaunchAvailability.help.contains("Qualification Capture is a separate workflow"))
        await model.launchTestBoot(firmware: .uefiX64)
        #expect(service.testClientLaunchCalls == 0)
        #expect(service.startQualificationCaptureCalls == 0)
    }

    private func readyModel(
        service: StudioServiceStub,
        clientOnlyLauncherAvailable: Bool = true
    ) async -> StudioAppModel {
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
        await waitUntil { !model.isDiagnosticsRunning }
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

    private func waitUntil(
        attempts: Int = 100,
        condition: @escaping @MainActor () -> Bool
    ) async {
        for _ in 0..<attempts {
            if condition() { return }
            await Task.yield()
        }
    }
}
