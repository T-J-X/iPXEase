import Foundation
import Testing
@testable import PXEStudioApp

@Suite("PXEase shell and menu-bar status")
struct StudioShellStatusTests {
    @Test("connection freshness takes precedence over lifecycle phase")
    func freshnessPrecedence() {
        #expect(StudioShellStatus.resolve(
            connectionState: .unavailable,
            phase: .online,
            hasCurrentEvidence: false
        ) == .disconnected)
        #expect(StudioShellStatus.resolve(
            connectionState: .stale,
            phase: .online,
            hasCurrentEvidence: false
        ) == .stale)
        #expect(StudioShellStatus.resolve(
            connectionState: .available,
            phase: .online,
            hasCurrentEvidence: false
        ) == .stale)
    }

    @Test("current lifecycle states remain distinct without colour")
    func currentLifecycleStates() {
        let cases: [(StudioServerPhase, StudioShellStatus)] = [
            (.offline, .offline),
            (.starting, .starting),
            (.online, .online),
            (.stopping, .stopping),
            (.degraded, .attention),
        ]

        for (phase, expected) in cases {
            #expect(StudioShellStatus.resolve(
                connectionState: .available,
                phase: phase,
                hasCurrentEvidence: true
            ) == expected)
        }
    }

    @Test("expired online evidence presents stale truth while preserving a conservative Stop action")
    @MainActor
    func expiredOnlineEvidencePreservesStopAction() {
        let observedAt = Date(timeIntervalSince1970: 20_000)
        let service = StudioServiceStub()
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        initial.phase = .online
        initial.generatedAt = observedAt
        initial.staleAfter = 15
        service.initialSnapshot = initial
        let model = StudioAppModel(
            service: service,
            currentDate: { observedAt.addingTimeInterval(16) }
        )

        #expect(model.snapshot.connectionState == .available)
        #expect(model.snapshot.phase == .online)
        #expect(model.shellStatus == .stale)
        #expect(model.shellStatus.title == "Status stale")
        #expect(!model.isConfirmedOnline)
        #expect(model.shouldOfferServerStop)
        #expect(model.serverToggleTitle == "Stop Server")
        #expect(model.canToggleServer)

        model.snapshot.connectionState = .unavailable
        #expect(model.shellStatus == .disconnected)
        #expect(model.shouldOfferServerStop)
        #expect(model.canToggleServer)
    }

    @Test("verified metrics appear only for current online evidence")
    func verifiedMetrics() {
        let online = StudioMenuBarPresentation.make(
            status: .online,
            serverAddress: "192.168.1.10",
            activeClients: "Unavailable",
            activeWork: "2",
            readyImages: 3
        )
        #expect(online.subtitle == "Live on 192.168.1.10")
        #expect(online.metrics.map(\.value) == ["Unavailable", "2", "3"])

        for status in [
            StudioShellStatus.disconnected,
            .stale,
            .offline,
            .starting,
            .stopping,
            .attention,
        ] {
            let presentation = StudioMenuBarPresentation.make(
                status: status,
                serverAddress: "192.168.1.10",
                activeClients: "7",
                activeWork: "2",
                readyImages: 3
            )
            #expect(presentation.metrics.isEmpty)
            #expect(!presentation.subtitle.hasPrefix("Live on"))
        }
    }
}
