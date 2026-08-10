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

    @Test("the empty snapshot says connecting until an unavailable reason is authoritative")
    func emptySnapshotUsesConnectingCopy() {
        var snapshot = StudioSnapshot.empty
        #expect(snapshot.interfaceLabel == "Connecting to privileged helper…")
        #expect(snapshot.services.allSatisfy { $0.lastError == "Connecting to privileged helper…" })

        snapshot.markConnectionUnavailable(
            at: Date(timeIntervalSince1970: 100),
            reason: "Privileged helper disconnected."
        )
        #expect(snapshot.interfaceLabel == "Privileged helper disconnected.")
        #expect(snapshot.services.allSatisfy { $0.lastError == "Privileged helper disconnected." })

        snapshot = .empty
        snapshot.markConnectionStale(at: Date(timeIntervalSince1970: 200))
        #expect(snapshot.interfaceLabel == "Connection stale — reconnecting to privileged helper")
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
        initial.sessionTelemetryAvailability = .available
        initial.throughputTelemetryAvailability = .available
        initial.activeTransferTelemetryAvailability = .available
        initial.throughput = [StudioThroughputPoint(
            date: observedAt,
            megabytesPerSecond: 12.5
        )]
        initial.authoritativeActiveWorkCount = 3
        if let httpIndex = initial.services.firstIndex(where: { $0.kind == .http }) {
            initial.services[httpIndex].lifecycle = .running
            initial.services[httpIndex].activeGeneration = "generation-42"
            initial.services[httpIndex].observationAvailability = .available
        }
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
        #expect(model.serviceEvidencePresentation.connectionAvailability == .stale)
        #expect(model.presentedSessionTelemetryAvailability == .stale)
        #expect(model.presentedThroughputTelemetryAvailability == .stale)
        #expect(model.presentedActiveTransferTelemetryAvailability == .stale)
        #expect(model.serviceEvidencePresentation.availability(for: .available) == .stale)
        #expect(model.presentedServiceAvailability(
            for: model.snapshot.services.first(where: { $0.kind == .http })
        ) == .stale)
        #expect(model.presentedActiveSessionCountText == "Stale")
        #expect(model.presentedCurrentThroughputText == "Stale")
        #expect(model.presentedActiveWorkCount == nil)
        #expect(model.shouldOfferServerStop)
        #expect(model.serverToggleTitle == "Stop Server")
        #expect(model.canToggleServer)

        model.snapshot.connectionState = .unavailable
        #expect(model.shellStatus == .disconnected)
        #expect(model.serviceEvidencePresentation.connectionAvailability == .unavailable)
        #expect(model.presentedSessionTelemetryAvailability == .unavailable)
        #expect(model.presentedThroughputTelemetryAvailability == .unavailable)
        #expect(model.presentedActiveTransferTelemetryAvailability == .unavailable)
        #expect(model.presentedServiceAvailability(
            for: model.snapshot.services.first(where: { $0.kind == .http })
        ) == .unavailable)
        #expect(model.presentedActiveSessionCountText == "Unavailable")
        #expect(model.presentedCurrentThroughputText == "Unavailable")
        #expect(model.shouldOfferServerStop)
        #expect(model.canToggleServer)
    }

    @Test("current connection evidence preserves each observation's own availability")
    func currentEvidencePreservesObservationAvailability() {
        let presentation = StudioServiceEvidencePresentation(shellStatus: .online)

        #expect(presentation.availability(for: .available) == .available)
        #expect(presentation.availability(for: .stale) == .stale)
        #expect(presentation.availability(for: .unavailable) == .unavailable)
        #expect(presentation.value(for: .available, current: "Running") == "Running")
        #expect(presentation.value(for: .stale, current: "Running") == "Stale")
        #expect(presentation.value(for: .unavailable, current: "Running") == "Unavailable")
    }

    @Test("expired service health cannot render as current green evidence")
    func expiredServiceHealthIsNoticeOnly() {
        let service = StudioServiceState(
            kind: .http,
            lifecycle: .running,
            processIdentifier: 42,
            bindEndpoints: [],
            observedAt: Date(timeIntervalSince1970: 100),
            lastTransitionAt: Date(timeIntervalSince1970: 90),
            activeGeneration: "generation-42",
            healthEvidence: [
                .init(
                    kind: .processRunning,
                    summary: "Process is running",
                    observedAt: Date(timeIntervalSince1970: 100)
                )
            ],
            observationAvailability: .available
        )

        let stale = StudioServiceHealthPresentation.resolve(service: service, availability: .stale)
        #expect(stale.symbol == "clock.badge.exclamationmark")
        #expect(stale.value.contains("Stale"))

        let current = StudioServiceHealthPresentation.resolve(service: service, availability: .available)
        #expect(current.symbol == "checkmark.circle.fill")
        #expect(current.value == "Process is running")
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
