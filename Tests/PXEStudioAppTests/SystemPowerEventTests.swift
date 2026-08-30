import Foundation
import Testing
@testable import PXEStudioApp

@Suite("System power events")
@MainActor
struct SystemPowerEventTests {
    @Test("system sleep marks online observations unavailable")
    func systemSleepMarksSnapshotUnavailable() {
        let service = StudioServiceStub()
        var online = StudioSnapshot.empty
        online.connectionState = .available
        online.phase = .online
        online.serverAddress = "192.168.50.20"
        online.selectedInterface = "en0"
        service.initialSnapshot = online

        let model = StudioAppModel(service: service)
        model.snapshot = online

        model.handleSystemSleep()

        #expect(model.snapshot.connectionState == .unavailable)
        #expect(model.snapshot.phase == .degraded)
        #expect(model.presentedError == nil)
        #expect(model.serviceObservationNotice?.contains("Mac sleeps") == true)
        #expect(service.heartbeatCalls == 0)
    }

    @Test("system wake reconciles service state and refreshes interfaces")
    func systemWakeReconcilesAfterSleep() async {
        let service = StudioServiceStub()
        var online = StudioSnapshot.empty
        online.connectionState = .available
        online.phase = .online
        online.serverAddress = "192.168.50.21"
        online.selectedInterface = "en0"
        service.initialSnapshot = online
        var refreshed = online
        refreshed.phase = .offline
        service.refreshSnapshotResults = [.success(refreshed)]
        let source = StudioLibrarySource(
            name: "Wake source",
            isEnabled: true,
            bookmarkData: Data("wake-bookmark".utf8),
            bookmarkSHA256: String(repeating: "a", count: 64),
            folderDisplayHint: "Wake source"
        )
        service.librarySourceListingResults = [
            .success(.init(sources: [source], discoveredImages: [])),
        ]

        let model = StudioAppModel(
            service: service,
            interfaceDiscovery: { [
                StudioNetworkInterface(name: "en0", displayName: "Ethernet", address: "192.168.50.21")
            ]}
        )
        model.helperStatus = .enabled
        model.snapshot = online
        model.handleSystemSleep()
        #expect(model.snapshot.connectionState == .unavailable)

        model.handleSystemWake()

        await waitUntil {
            service.refreshSnapshotCalls == 1
                && service.listLibrarySourcesCalls == 1
                && model.snapshot.phase == .offline
        }

        #expect(service.refreshSnapshotCalls == 1)
        #expect(service.listLibrarySourcesCalls == 1)
        #expect(model.librarySources.map(\.id) == [source.id])
        #expect(model.snapshot.phase == .offline)
        #expect(model.snapshot.serverAddress == "192.168.50.21")
    }

    @Test("system wake refreshes sources while the helper is unavailable")
    func systemWakeRefreshesSourcesWithoutHelper() async {
        let service = StudioServiceStub()
        var online = StudioSnapshot.empty
        online.connectionState = .available
        online.phase = .online
        service.initialSnapshot = online
        let source = StudioLibrarySource(
            name: "Offline-helper source",
            isEnabled: true,
            bookmarkData: Data("offline-helper-bookmark".utf8),
            bookmarkSHA256: String(repeating: "b", count: 64),
            folderDisplayHint: "Offline-helper source"
        )
        service.librarySourceListingResults = [
            .success(.init(sources: [source], discoveredImages: [])),
        ]

        let model = StudioAppModel(service: service)
        model.helperStatus = .notFound
        model.snapshot = online
        model.handleSystemSleep()
        model.handleSystemWake()

        await waitUntil {
            service.listLibrarySourcesCalls == 1
                && model.librarySources.map(\.id) == [source.id]
        }

        #expect(service.listLibrarySourcesCalls == 1)
        #expect(service.refreshSnapshotCalls == 0)
        #expect(model.librarySources.map(\.id) == [source.id])
    }

    private func waitUntil(
        timeout: Duration = .seconds(2),
        condition: @escaping @MainActor () -> Bool
    ) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while !condition() {
            guard clock.now < deadline else {
                Issue.record("Timed out waiting for the power-event assertion")
                return
            }
            await Task.yield()
        }
    }
}
