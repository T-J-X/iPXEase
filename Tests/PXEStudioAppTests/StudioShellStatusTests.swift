import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("IPXease shell and menu-bar status")
struct StudioShellStatusTests {
    enum MenuObservation: CaseIterable, Sendable {
        case interrupted, expired, future, disconnected, oldMenu, futureMenu
    }

    @Test("A retained menu cannot confirm the current generation, default or cache",
          arguments: MenuObservation.allCases)
    @MainActor
    func retainedMenuIsHistory(_ observation: MenuObservation) {
        let now = Date(timeIntervalSince1970: 20_000)
        let entry = PXECore.BootMenuPublicationEntry(
            id: "observed", title: "Last observed entry", allowedFirmware: [.uefiX64], scriptPath: "fixture.txt"
        )
        let publication = PXECore.BootMenuPublicationSnapshot(
            state: .active, generationID: UUID(), entries: [entry],
            defaultEntryID: entry.id, desiredMatchesActive: true, observedAt: now
        )
        let service = StudioServiceStub()
        var snapshot = StudioSnapshot.empty
        snapshot.connectionState = .available
        snapshot.phase = .online
        snapshot.generatedAt = now
        snapshot.staleAfter = 15
        snapshot.activeBootMenu = publication
        service.initialSnapshot = snapshot
        let model = StudioAppModel(service: service, currentDate: { now })
        let confirmed = model.presentedBootMenu
        #expect(confirmed.currentPublication == publication)
        #expect(model.presentedBootMenu.currentGenerationID == publication.generationID)
        switch observation {
        case .interrupted: model.snapshot.markConnectionStale(at: now)
        case .expired: model.snapshot.generatedAt = now.addingTimeInterval(-16)
        case .future: model.snapshot.generatedAt = now.addingTimeInterval(1)
        case .oldMenu: model.snapshot.activeBootMenu?.observedAt = now.addingTimeInterval(-16)
        case .futureMenu: model.snapshot.activeBootMenu?.observedAt = now.addingTimeInterval(1)
        case .disconnected: model.snapshot.connectionState = .unavailable
        }
        let retained = model.snapshot.activeBootMenu
        let presentation = model.presentedBootMenu
        #expect(confirmed.hasPublishedMenu)
        #expect(confirmed.overviewTitle == "Menu published")
        #expect(confirmed.observedEntryCount == 1)
        #expect(!presentation.hasPublishedMenu)
        #expect(presentation.overviewDetail.contains("Refresh"))
        #expect(model.snapshot.activeBootMenu == retained)
        #expect(presentation.state == .unavailable)
        #expect(presentation.currentPublication == nil)
        #expect(presentation.currentGenerationID == nil)
        #expect(presentation.defaultEntryID == nil)
        #expect(presentation.desiredMatchesActive == nil)
        #expect(presentation.detail.contains("Refresh"))
        if observation == .disconnected {
            #expect(presentation.entries.isEmpty)
            #expect(presentation.observedEntryCount == nil)
            #expect(presentation.overviewTitle == "Menu status unavailable")
        } else {
            #expect(presentation.hasHistoricalEntries)
            #expect(presentation.observedEntryCount == 1)
            #expect(presentation.overviewTitle == "Last published menu")
            #expect(presentation.title == "Last published menu")
            #expect(presentation.entries == [entry])
        }

        model.snapshot = snapshot
        model.snapshot.phase = .offline
        #expect(model.presentedBootMenu.state == .active)
        #expect(model.presentedBootMenu.defaultEntryID == entry.id)
        #expect(model.presentedBootMenu.currentGenerationID == publication.generationID)
    }

    @Test("A stale or missing transfer count cannot turn a slow rate into idle status")
    @MainActor
    func transferCountEvidence() {
        var snapshot = StudioServiceStub().initialSnapshot
        snapshot.connectionState = .available
        snapshot.throughputTelemetryAvailability = .available
        snapshot.throughput = [.init(date: .now, megabytesPerSecond: 0.01)]
        snapshot.authoritativeActiveWorkCount = 0
        for availability: StudioObservationAvailability in [.unavailable, .stale] {
            snapshot.activeTransferTelemetryAvailability = availability
            #expect(snapshot.currentThroughputText == "Under 0.1 MB/s")
        }
        snapshot.activeTransferTelemetryAvailability = .available
        #expect(snapshot.currentThroughputText == "No active transfer")
        snapshot.authoritativeActiveWorkCount = 1
        #expect(snapshot.currentThroughputText == "Under 0.1 MB/s")
        snapshot.throughput = [.init(date: .now, megabytesPerSecond: 0)]
        #expect(snapshot.currentThroughputText == "0 MB/s")
        snapshot.throughputTelemetryAvailability = .stale
        #expect(snapshot.currentThroughputText == "Unavailable")
    }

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
