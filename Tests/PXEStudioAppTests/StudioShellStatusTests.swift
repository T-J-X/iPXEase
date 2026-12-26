import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("IPXease shell and menu-bar status")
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

@Suite("Overview saved work and next action")
struct OverviewWorkspacePresentationTests {
    @Test("saved publication failures remain visible when there are no requests in this launch")
    func savedPublicationFailureIsVisible() {
        let timestamp = Date(timeIntervalSince1970: 30_000)
        let failure = CatalogOperation(
            kind: .publishCatalog,
            phase: .failed,
            requestedAt: timestamp,
            updatedAt: timestamp,
            completedAt: timestamp,
            message: "Review the enabled profiles before publishing again.",
            failureCode: "publication-needs-review",
            isRetryable: true
        )
        let records = StudioOverviewOperationSummary.resolve(catalog: [failure], appRequests: [])

        #expect(records.count == 1)
        #expect(records.first?.state == .failed)
        #expect(records.first?.title == "Boot-menu publication")
        #expect(records.first?.detail.contains("Saved operation") == true)
    }

    @Test("catalog records and launch requests keep separate identities even with the same correlation")
    func operationIdentitiesRemainSeparate() {
        let correlation = UUID()
        let timestamp = Date(timeIntervalSince1970: 30_000)
        let saved = CatalogOperation(id: correlation, kind: .publishCatalog, requestedAt: timestamp, updatedAt: timestamp)
        let request = StudioOperationRecord(
            id: correlation, key: .diagnostics, label: "Running checks",
            startedAt: timestamp, updatedAt: timestamp, outcome: .running
        )
        let records = StudioOverviewOperationSummary.resolve(catalog: [saved], appRequests: [request])

        #expect(records.count == 2)
        #expect(Set(records.map(\.id)).count == 2)
        #expect(records.contains(where: { $0.detail == "Request from this launch" }))
        #expect(records.contains(where: { $0.detail == "Saved catalog operation" }))
    }

    @Test("the hero never offers Start for an enabled degraded Stop action")
    func degradedStopIsNotAStartAction() {
        let action = StudioOverviewNextAction.resolve(
            status: .attention, readyImageCount: 2, hasSelectedNetwork: true,
            canImport: true, canRunChecks: true, canStart: true, workIsRunning: false
        )

        #expect(action == .reviewChecks)
    }

    @Test("the next action follows admitted media, network, checks, and start capabilities")
    func setupNextAction() {
        #expect(StudioOverviewNextAction.resolve(
            status: .offline, readyImageCount: 0, hasSelectedNetwork: false,
            canImport: true, canRunChecks: true, canStart: false, workIsRunning: false
        ) == .importMedia)
        #expect(StudioOverviewNextAction.resolve(
            status: .offline, readyImageCount: 1, hasSelectedNetwork: false,
            canImport: true, canRunChecks: true, canStart: false, workIsRunning: false
        ) == .configureNetwork)
        #expect(StudioOverviewNextAction.resolve(
            status: .offline, readyImageCount: 1, hasSelectedNetwork: true,
            canImport: true, canRunChecks: true, canStart: false, workIsRunning: false
        ) == .runChecks)
        #expect(StudioOverviewNextAction.resolve(
            status: .offline, readyImageCount: 1, hasSelectedNetwork: true,
            canImport: true, canRunChecks: true, canStart: true, workIsRunning: false
        ) == .startServer)
    }
}

@Suite("Overview server action presentation")
struct OverviewServerStepPresentationTests {
    @Test("an available Stop action never presents degraded or unobserved services as ready")
    func availableStopDoesNotImplyReadiness() {
        let stop = StudioControlAvailability.enabled("Stop PXE services and close temporary shares")
        for status in [StudioShellStatus.attention, .stale, .disconnected] {
            let presentation = StudioOverviewServerStepPresentation.resolve(
                status: status,
                commandAvailability: stop
            )

            #expect(presentation.state != .ready)
            #expect(presentation.title != "Manage running services")
            #expect(!presentation.detail.localizedCaseInsensitiveContains("configuration is ready"))
            #expect(!presentation.detail.localizedCaseInsensitiveContains("services are running"))
        }
    }

    @Test("offline setup displays the specific start blocker")
    func offlineStartBlocker() {
        let reason = "Run and pass current preflight diagnostics before starting services"
        let presentation = StudioOverviewServerStepPresentation.resolve(
            status: .offline,
            commandAvailability: .disabled(reason)
        )

        #expect(presentation.state == .attention)
        #expect(presentation.detail == reason)
    }

    @Test("readiness is positive only for an admitted offline start or observed online services")
    func admittedStartAndObservedServices() {
        let ready = StudioOverviewServerStepPresentation.resolve(
            status: .offline,
            commandAvailability: .enabled("Start PXE services")
        )
        let online = StudioOverviewServerStepPresentation.resolve(
            status: .online,
            commandAvailability: .disabled("Wait for another command to finish")
        )

        #expect(ready.state == .ready)
        #expect(ready.title == "Start network boot")
        #expect(online.state == .ready)
        #expect(online.title == "Manage running services")
    }

    @Test("service transitions remain in progress even while a command is disabled")
    func transitionsRemainInProgress() {
        for status in [StudioShellStatus.starting, .stopping] {
            let presentation = StudioOverviewServerStepPresentation.resolve(
                status: status,
                commandAvailability: .disabled("Wait for the current server command to finish")
            )

            #expect(presentation.state == .running)
            #expect(!presentation.detail.localizedCaseInsensitiveContains("configuration is ready"))
        }
    }
}
