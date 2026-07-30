import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Heartbeat monitoring")
@MainActor
struct HeartbeatMonitoringTests {
    @Test("heartbeat loop stops services when interface binding changes")
    func interfaceTransitionStopsService() async {
        let service = StudioServiceStub()
        var online = StudioSnapshot.empty
        online.connectionState = .available
        online.phase = .online
        online.serverAddress = "192.168.50.2"
        online.selectedInterface = "en0"
        service.initialSnapshot = online

        var offline = online
        offline.phase = .offline
        service.stopResults = [.success(offline)]
        let staleAddressInterface = [
            StudioNetworkInterface(name: "en0", displayName: "Ethernet", address: "203.0.113.11")
        ]

        let model = StudioAppModel(
            service: service,
            interfaceDiscovery: { staleAddressInterface },
            heartbeatInterval: .milliseconds(50)
        )

        let discovered = model.snapshot
        model.serverAddress = discovered.serverAddress
        model.interfaceName = discovered.selectedInterface
        model.startHeartbeatLoop()

        await waitUntil {
            service.stopCalls == 1
        }

        #expect(service.stopCalls == 1)
        #expect(model.snapshot.phase == .offline)
        #expect(model.presentedError?.contains("selected Ethernet link or IPv4 address changed") == true)
        model.prepareForApplicationTermination()
    }

    @Test("heartbeat loop keeps the app degraded when helper stop fails after transition")
    func interfaceTransitionKeepsDegradedOnStopFailure() async {
        let service = StudioServiceStub()
        var online = StudioSnapshot.empty
        online.connectionState = .available
        online.phase = .online
        online.serverAddress = "192.168.50.7"
        online.selectedInterface = "en0"
        service.initialSnapshot = online
        service.stopResults = [.failure(HeartbeatFailure())]

        let mismatchedAddress = [
            StudioNetworkInterface(name: "en0", displayName: "Ethernet", address: "198.51.100.10")
        ]

        let model = StudioAppModel(
            service: service,
            interfaceDiscovery: { mismatchedAddress },
            heartbeatInterval: .milliseconds(50)
        )

        model.serverAddress = service.initialSnapshot.serverAddress
        model.interfaceName = service.initialSnapshot.selectedInterface
        model.startHeartbeatLoop()

        await waitUntil {
            service.stopCalls == 1
        }

        #expect(service.stopCalls == 1)
        #expect(model.snapshot.phase == .degraded)
        #expect(model.presentedError?.contains("did not confirm shutdown") == true)
        model.prepareForApplicationTermination()
    }

    @Test("refresh with empty discovery clears selection")
    func refreshNetworkInterfacesClearsOfflineSelection() {
        let service = StudioServiceStub()
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        initial.phase = .offline
        initial.serverAddress = "192.168.50.30"
        initial.selectedInterface = "en0"
        service.initialSnapshot = initial

        let model = StudioAppModel(
            service: service,
            interfaceDiscovery: { [] }
        )

        model.refreshNetworkInterfaces()

        #expect(model.interfaceName == "")
        #expect(model.serverAddress == "")
    }

    private func waitUntil(
        timeout: Duration = .seconds(1),
        condition: @escaping @MainActor () -> Bool
    ) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while !condition() {
            guard clock.now < deadline else {
                Issue.record("Timed out waiting for heartbeat behavior")
                return
            }
            await Task.yield()
        }
    }

    private struct HeartbeatFailure: Error {}
}

