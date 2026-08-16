import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Heartbeat monitoring", .serialized)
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

    @Test("heartbeat interruptions become stale then recover when the helper returns")
    func temporaryHeartbeatInterruptionRecoveringToOnline() async {
        let service = StudioServiceStub()
        var online = StudioSnapshot.empty
        online.connectionState = .available
        online.phase = .online
        online.serverAddress = "192.168.50.9"
        online.selectedInterface = "en0"
        service.initialSnapshot = online
        service.heartbeatResults = [
            .failure(HeartbeatFailure()),
            .success(online)
        ]
        let discovered = [
            StudioNetworkInterface(name: "en0", displayName: "Ethernet", address: "192.168.50.9")
        ]

        let model = StudioAppModel(
            service: service,
            interfaceDiscovery: { discovered },
            heartbeatInterval: .milliseconds(50)
        )

        model.serverAddress = online.serverAddress
        model.interfaceName = online.selectedInterface
        model.startHeartbeatLoop()

        await waitUntil {
            service.heartbeatCalls >= 2
        }

        #expect(service.heartbeatCalls >= 2)
        #expect(model.snapshot.connectionState == .available)
        #expect(model.snapshot.phase == .online)
        #expect(model.presentedError == nil)
        model.prepareForApplicationTermination()
    }

    @Test("heartbeat accepts restarted daemon snapshots after crash")
    func heartbeatAcceptsRestartedDaemonInstance() async {
        let oldInstance = UUID()
        let restartedInstance = UUID()
        let service = StudioServiceStub()
        var online = StudioSnapshot.empty
        online.connectionState = .available
        online.phase = .online
        online.serverAddress = "192.168.50.15"
        online.selectedInterface = "en0"
        online.serviceInstanceID = oldInstance
        online.revision = 40
        online.generatedAt = Date(timeIntervalSince1970: 100)
        service.initialSnapshot = online
        let restarted = {
            var restarted = online
            restarted.serviceInstanceID = restartedInstance
            restarted.revision = 1
            restarted.generatedAt = Date(timeIntervalSince1970: 110)
            return restarted
        }()
        service.heartbeatResults = [.success(restarted)]

        let discovered = [
            StudioNetworkInterface(name: "en0", displayName: "Ethernet", address: "192.168.50.15")
        ]

        let model = StudioAppModel(
            service: service,
            interfaceDiscovery: { discovered },
            heartbeatInterval: .milliseconds(50)
        )

        model.serverAddress = online.serverAddress
        model.interfaceName = online.selectedInterface
        model.startHeartbeatLoop()

        await waitUntil {
            service.heartbeatCalls == 1
        }

        #expect(service.heartbeatCalls == 1)
        #expect(model.snapshot.serviceInstanceID == restartedInstance)
        #expect(model.snapshot.revision == 1)
        #expect(model.snapshot.phase == .online)
        #expect(model.presentedError == nil)
        model.prepareForApplicationTermination()
    }

    @Test("continuous heartbeat outages become unavailable after threshold")
    func heartbeatThresholdMarksUnavailable() async {
        let service = StudioServiceStub()
        // Keep this timing test independent of whether the host has an
        // installer-managed helper currently enabled.
        service.requiresEnabledHelper = false
        var online = StudioSnapshot.empty
        online.connectionState = .available
        online.phase = .online
        online.serverAddress = "192.168.50.12"
        online.selectedInterface = "en0"
        service.initialSnapshot = online
        service.heartbeatResults = Array(
            repeating: .failure(HeartbeatFailure()),
            count: 20
        )
        let discovered = [
            StudioNetworkInterface(name: "en0", displayName: "Ethernet", address: "192.168.50.12")
        ]

        let model = StudioAppModel(
            service: service,
            interfaceDiscovery: { discovered },
            heartbeatInterval: .milliseconds(50)
        )

        model.serverAddress = online.serverAddress
        model.interfaceName = online.selectedInterface
        model.startHeartbeatLoop()

        await waitUntil {
            model.snapshot.connectionState == .unavailable
        }

        #expect(service.heartbeatCalls >= 3)
        #expect(model.snapshot.connectionState == .unavailable)
        #expect(model.snapshot.phase == .degraded)
        #expect(model.snapshot.authoritativeActiveWorkCount == nil)
        #expect(model.presentedError?.contains("could not be reached") == true)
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

    @Test("offline heartbeat monitoring retries helper reconciliation and restores authority")
    func offlineMonitoringReconnectsHelper() async {
        let service = StudioServiceStub()
        var unavailable = StudioSnapshot.empty
        unavailable.connectionState = .unavailable
        unavailable.phase = .offline
        service.initialSnapshot = unavailable
        var restored = unavailable
        restored.connectionState = .available
        restored.revision = 1
        restored.generatedAt = Date()
        service.refreshSnapshotResults = [.success(restored), .success(restored)]
        let model = StudioAppModel(
            service: service,
            interfaceDiscovery: { [] },
            heartbeatInterval: .milliseconds(25)
        )
        model.helperStatus = .enabled
        model.startHeartbeatLoop()
        // Mirrors the real onAppear sequence: the supervision loop observes
        // the stopped server via the light snapshot read, and the startup
        // reconciliation restores the management owner from a fresh snapshot.
        model.reconcileServiceState()

        await waitUntil {
            service.refreshSnapshotCalls >= 2 && model.hasManagementOwner
        }

        #expect(service.refreshSnapshotCalls >= 1)
        #expect(model.snapshot.connectionState == .available)
        #expect(model.hasManagementOwner)
        model.prepareForApplicationTermination()
    }

    private func waitUntil(
        timeout: Duration = .seconds(20),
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
