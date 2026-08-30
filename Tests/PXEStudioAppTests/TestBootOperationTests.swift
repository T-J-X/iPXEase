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
        service.initialSnapshot = readySnapshot()

        var continuation: CheckedContinuation<PXECore.TestClientStatus, Never>?
        service.testClientLaunchHandler = { _, _, _, _ in
            await withCheckedContinuation { continuation = $0 }
        }

        let model = StudioAppModel(service: service)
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
    }

    @Test("stop is tracked and only available for a daemon-reported running client")
    func stopRequiresRunningClient() async {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.initialSnapshot = readySnapshot()
        let model = StudioAppModel(service: service)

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

    @Test("launch fails closed without a ready image or wired bind endpoint")
    func launchRequiresMediaAndEndpoint() {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.initialSnapshot = readySnapshot()
        let model = StudioAppModel(service: service)

        model.snapshot.images = []
        #expect(!model.testBootLaunchAvailability.isEnabled)
        #expect(model.testBootLaunchAvailability.help.contains("verify"))

        model.snapshot.images = readySnapshot().images
        model.interfaceName = ""
        #expect(!model.testBootLaunchAvailability.isEnabled)
        #expect(model.testBootLaunchAvailability.help.contains("wired IPv4"))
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
