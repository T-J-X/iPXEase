import Foundation
import PXECore
import PXEServiceKit
import Testing
@testable import PXEStudioApp

@Suite("Health and telemetry presentation")
@MainActor
struct HealthTelemetryPresentationTests {
    @Test("live presentation requires current online evidence")
    func livePresentationRequiresCurrentEvidence() {
        let service = StudioServiceStub()
        var initial = StudioSnapshot.empty
        initial.phase = .online
        initial.connectionState = .stale
        service.initialSnapshot = initial
        let model = StudioAppModel(service: service)

        #expect(model.isOnline)
        #expect(!model.isConfirmedOnline)

        model.snapshot.connectionState = .unavailable
        #expect(!model.isConfirmedOnline)

        model.snapshot.connectionState = .available
        #expect(model.isConfirmedOnline)
    }

    @Test("protected SMB readiness replaces misleading stale HTTP throughput copy")
    func protectedSMBReadinessExplainsHTTPTelemetryBoundary() {
        let observedAt = Date(timeIntervalSince1970: 10_000)
        let service = StudioServiceStub()
        var initial = StudioSnapshot.empty
        initial.phase = .online
        initial.connectionState = .available
        initial.throughputTelemetryAvailability = .stale
        initial.activeTransferTelemetryAvailability = .stale
        initial.services = [
            StudioServiceState(
                kind: .smb,
                lifecycle: .running,
                processIdentifier: nil,
                bindEndpoints: [
                    ServiceBindEndpoint(
                        address: "192.0.2.10",
                        port: 445,
                        transport: .tcp,
                        interfaceName: "en7"
                    ),
                    ServiceBindEndpoint(
                        address: "192.0.2.10",
                        port: 9_091,
                        transport: .tcp,
                        interfaceName: "en7"
                    ),
                ],
                observedAt: observedAt,
                lastTransitionAt: observedAt,
                lastError: nil,
                activeGeneration: UUID().uuidString,
                healthEvidence: [
                    ServiceHealthEvidence(
                        kind: .protectedWindowsSMBReady,
                        summary: "Protected Windows SMB ready: native TCP 445, 1 PXEase-owned share/lease, credential broker, and signed/encrypted read-only SMB3 verification complete.",
                        observedAt: observedAt
                    ),
                ],
                observationAvailability: .available
            ),
        ]
        service.initialSnapshot = initial
        let model = StudioAppModel(service: service)

        #expect(model.protectedWindowsSMBIsReady)
        #expect(model.presentedTransferMetricTitle == "Windows source")
        #expect(model.presentedTransferMetricValue == "SMB ready")
        #expect(model.presentedTransferMetricDetail.contains("outside HTTP telemetry"))
        #expect(model.presentedThroughputChartSubtitle.contains("SMB install traffic is not metered"))
        #expect(model.presentedThroughputChartStatusMessage?.contains("does not include SMB 445 traffic") == true)

        model.snapshot.services[0].activeGeneration = ""
        #expect(!model.protectedWindowsSMBIsReady)
        model.snapshot.services[0].activeGeneration = "not-a-generation"
        #expect(!model.protectedWindowsSMBIsReady)
        model.snapshot.services[0].activeGeneration = UUID().uuidString
        model.snapshot.services[0].lifecycle = .stopped
        #expect(!model.protectedWindowsSMBIsReady)
        model.snapshot.services[0].lifecycle = .running
        #expect(model.protectedWindowsSMBIsReady)
        model.snapshot.services[0].observationAvailability = .stale
        #expect(!model.protectedWindowsSMBIsReady)
        model.snapshot.services[0].observationAvailability = .available
        #expect(model.protectedWindowsSMBIsReady)

        model.snapshot.services[0].bindEndpoints.removeAll { $0.port != 445 }
        #expect(!model.protectedWindowsSMBIsReady)

        model.snapshot.services[0].bindEndpoints.append(ServiceBindEndpoint(
            address: "192.0.2.10",
            port: 9_091,
            transport: .tcp,
            interfaceName: "en7"
        ))
        model.snapshot.services[0].bindEndpoints[1].address = "192.0.2.11"
        #expect(!model.protectedWindowsSMBIsReady)
        model.snapshot.services[0].bindEndpoints[1].address = "192.0.2.10"
        #expect(model.protectedWindowsSMBIsReady)

        model.snapshot.services[0].healthEvidence[0].kind = .ownedShare
        #expect(!model.protectedWindowsSMBIsReady)
        model.snapshot.services[0].healthEvidence[0].kind = .protectedWindowsSMBReady
        #expect(model.protectedWindowsSMBIsReady)
        model.snapshot.services[0].healthEvidence = []
        #expect(!model.protectedWindowsSMBIsReady)
        #expect(model.presentedTransferMetricTitle == "Throughput")
        #expect(model.presentedTransferMetricValue == "Stale")
        #expect(model.presentedThroughputChartStatusMessage == nil)
    }

    @Test("an unused missing helper does not disconnect a non-privileged composition")
    func nonPrivilegedCompositionIgnoresHelperRegistration() {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        service.initialSnapshot = initial
        let model = StudioAppModel(
            service: service,
            helperRegistration: HealthHelperStub(status: .notFound)
        )

        model.refreshHelperStatus()

        #expect(model.snapshot.connectionState == .available)
        #expect(!model.snapshot.diagnostics.contains { $0.id == "helper" })
    }

    @Test("retained diagnostic counts announce the same history qualifier as the visible caption")
    func diagnosticCountAccessibility() {
        let checks = [
            StudioDiagnosticCheck(
                id: "helper", title: "Privileged helper", detail: "", remediation: nil,
                symbol: "lock.shield", status: .passed
            ),
            StudioDiagnosticCheck(
                id: "firewall", title: "Firewall", detail: "", remediation: nil,
                symbol: "shield", status: .warning
            ),
        ]
        for state in [StudioPreflightState.stale, .unavailable] {
            let retained = StudioDiagnosticCountPresentation(checks: checks, state: state)
            #expect(retained.caption == "passed in last results")
            #expect(retained.accessibilityLabel == "1 of 2 passed in last results")
        }
        let current = StudioDiagnosticCountPresentation(checks: checks, state: .passed)
        #expect(current.accessibilityLabel == "1 of 2 checks passed")
    }

    @Test("a helper row or incomplete check cannot sound like a completed preflight")
    func incompleteDiagnosticCount() {
        let check = StudioDiagnosticCheck(
            id: "helper", title: "Privileged helper", detail: "", remediation: nil,
            symbol: "lock.shield", status: .passed
        )
        let idle = StudioDiagnosticCountPresentation(checks: [check], state: .notRun)
        #expect(idle.accessibilityLabel == "Preflight not run")
        let running = StudioDiagnosticCountPresentation(checks: [check], state: .running)
        #expect(running.accessibilityLabel == "Checking diagnostics")
        let empty = StudioDiagnosticCountPresentation(checks: [], state: .unavailable)
        #expect(empty.accessibilityLabel == "No diagnostic results")
    }

    @Test("diagnostic copy buttons identify the check without announcing report contents")
    func diagnosticCopyAccessibility() {
        var check = StudioDiagnosticCheck(
            id: "helper", title: "Privileged helper", detail: "Local detail", remediation: "Recovery step",
            symbol: "lock.shield", status: .failed
        )
        #expect(check.copyActionLabel == "Copy diagnostic result for Privileged helper")
        check.title = "Firewall"
        #expect(check.copyActionLabel == "Copy diagnostic result for Firewall")
    }

    @Test("helper readiness never impersonates a completed preflight")
    func helperReadinessIsNotPreflight() {
        let service = StudioServiceStub()
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        initial.phase = .offline
        service.initialSnapshot = initial
        let model = StudioAppModel(
            service: service,
            helperRegistration: HealthHelperStub(status: .enabled)
        )

        model.refreshHelperStatus()

        #expect(model.snapshot.diagnostics.count == 1)
        #expect(model.snapshot.diagnostics.first?.title == "Privileged helper")
        #expect(model.preflightState == .notRun)
    }

    @Test("an unavailable helper points to the supported package lifecycle")
    func unavailableHelperExplainsSupportedPackage() {
        let service = StudioServiceStub()
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        initial.phase = .offline
        service.initialSnapshot = initial
        let model = StudioAppModel(
            service: service,
            helperRegistration: HealthHelperStub(status: .notFound)
        )

        model.refreshHelperStatus()

        #expect(model.helperStatusTitle == "Unavailable")
        #expect(model.snapshot.diagnostics.first?.detail.contains("supported privileged-helper package") == true)
        #expect(model.snapshot.diagnostics.first?.remediation?.contains("supported privileged-helper package") == true)
        #expect(model.snapshot.connectionState == .unavailable)
    }

    @Test("start remains unavailable while daemon evidence is stale or disconnected")
    func startRequiresCurrentDaemonEvidence() async {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        var completed = StudioSnapshot.empty
        completed.connectionState = .available
        completed.diagnostics = [
            StudioDiagnosticCheck(
                id: "router-dhcp",
                title: "Router DHCP",
                detail: "Router DHCP remained authoritative.",
                remediation: nil,
                symbol: "network",
                status: .passed
            )
        ]
        service.diagnosticResults = [.success(completed)]
        let model = StudioAppModel(service: service)
        model.interfaceName = "en0"
        model.serverAddress = "192.0.2.10"

        model.snapshot.connectionState = .unavailable
        #expect(!model.canToggleServer)
        #expect(model.snapshot.shellStatusTitle == "Disconnected")

        model.snapshot.connectionState = .stale
        #expect(!model.canToggleServer)
        #expect(model.snapshot.shellStatusTitle == "Stale")

        model.snapshot.connectionState = .available
        #expect(!model.canToggleServer)
        model.runDiagnostics()
        await waitUntil { service.diagnosticCalls == 1 && !model.isDiagnosticsRunning }
        #expect(model.canToggleServer)
    }

    @Test("preflight passes only for the current configuration and complete router evidence")
    func preflightRequiresCurrentCompleteEvidence() async throws {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        initial.phase = .offline
        service.initialSnapshot = initial
        var completed = initial
        completed.diagnostics = [
            StudioDiagnosticCheck(
                id: "router-dhcp",
                title: "Router DHCP",
                detail: "Router DHCP remained authoritative.",
                remediation: nil,
                symbol: "network",
                status: .passed
            ),
            StudioDiagnosticCheck(
                id: "ports",
                title: "Service ports",
                detail: "Required ports are available.",
                remediation: nil,
                symbol: "checkmark.circle",
                status: .passed
            ),
        ]
        service.diagnosticResults = [.success(completed)]
        let model = StudioAppModel(service: service)
        model.interfaceName = "en0"
        model.serverAddress = "192.0.2.10"

        model.runDiagnostics()
        await waitUntil { service.diagnosticCalls == 1 && !model.isPerformingCommand }

        #expect(model.preflightState == .passed)
        model.httpPort = model.httpPort == 9_090 ? 9_091 : 9_090
        #expect(model.preflightState == .notRun)
    }

    @Test("advisory findings stay visible but never gate Start; failures still block")
    func advisoryFindingsDoNotGateStart() async throws {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        initial.phase = .offline
        service.initialSnapshot = initial
        var advisory = initial
        advisory.diagnostics = [
            StudioDiagnosticCheck(
                id: "router-dhcp",
                title: "Router DHCP",
                detail: "No router DHCP server identifier was returned for en7.",
                remediation: "Reconnect Ethernet, renew the Mac's DHCP lease, and run diagnostics again.",
                symbol: "network",
                status: .warning
            ),
            StudioDiagnosticCheck(
                id: "firewall",
                title: "macOS firewall",
                detail: "Firewall state could not be read.",
                remediation: nil,
                symbol: "flame",
                status: .warning
            ),
            StudioDiagnosticCheck(
                id: "ports",
                title: "Service ports",
                detail: "Required ports are available.",
                remediation: nil,
                symbol: "checkmark.circle",
                status: .passed
            ),
        ]
        service.diagnosticResults = [.success(advisory)]
        let model = StudioAppModel(service: service)
        model.interfaceName = "en7"
        model.serverAddress = "192.168.68.107"

        model.runDiagnostics()
        await waitUntil { service.diagnosticCalls == 1 && !model.isPerformingCommand }

        #expect(model.preflightState == .passed)
        #expect(model.canToggleServer)

        var failed = advisory
        failed.diagnostics.append(StudioDiagnosticCheck(
            id: "dnsmasq",
            title: "dnsmasq",
            detail: "The bundled dnsmasq binary is unavailable.",
            remediation: nil,
            symbol: "xmark.octagon",
            status: .failed
        ))
        service.diagnosticResults = [.success(failed)]
        model.runDiagnostics()
        await waitUntil { service.diagnosticCalls == 2 && !model.isPerformingCommand }
        #expect(model.preflightState == .needsAttention)
        #expect(!model.canToggleServer)
    }

    @Test("a failed diagnostic request exits Running and blocks start")
    func diagnosticFailureDoesNotStayRunning() async {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        initial.phase = .offline
        initial.diagnostics = [
            StudioDiagnosticCheck(
                id: "router-dhcp",
                title: "Router DHCP",
                detail: "Previously passed.",
                remediation: nil,
                symbol: "network",
                status: .passed
            ),
        ]
        service.initialSnapshot = initial
        service.diagnosticResults = [.failure(StudioServiceStub.StubError.unimplemented)]
        let model = StudioAppModel(service: service)
        model.interfaceName = "en0"
        model.serverAddress = "192.0.2.10"

        model.runDiagnostics()
        await waitUntil { service.diagnosticCalls == 1 && !model.isDiagnosticsRunning }

        #expect(!model.snapshot.diagnostics.contains { $0.status == .running })
        #expect(model.snapshot.diagnostics.contains {
            $0.id == "preflight-run" && $0.status == .failed
        })
        #expect(model.preflightState == .needsAttention)
        #expect(!model.canToggleServer)
    }

    @Test("start remains blocked while a fresh diagnostic run is in flight")
    func startCannotRaceDiagnostics() async {
        let gate = HealthDiagnosticGate()
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        initial.phase = .offline
        service.initialSnapshot = initial
        var passed = initial
        passed.revision = 1
        passed.generatedAt = initial.generatedAt.addingTimeInterval(1)
        passed.diagnostics = [
            StudioDiagnosticCheck(
                id: "router-dhcp",
                title: "Router DHCP",
                detail: "Router DHCP remained authoritative.",
                remediation: nil,
                symbol: "network",
                status: .passed
            ),
        ]
        service.diagnosticResults = [.success(passed)]
        let model = StudioAppModel(service: service)
        model.interfaceName = "en0"
        model.serverAddress = "192.0.2.10"
        model.runDiagnostics()
        await waitUntil { service.diagnosticCalls == 1 && !model.isDiagnosticsRunning }
        #expect(model.canToggleServer)

        service.diagnosticHandler = {
            await gate.wait()
            return passed
        }
        model.runDiagnostics()
        #expect(model.isDiagnosticsRunning)
        #expect(model.preflightState == .running)
        #expect(!model.canToggleServer)

        await gate.open()
        await waitUntil { !model.isDiagnosticsRunning }
    }

    @Test("partial failure and unavailable telemetry stay explicit")
    func partialFailurePresentation() throws {
        let observedAt = Date(timeIntervalSince1970: 20_000)
        let backend = ServiceSnapshot(
            state: .failed,
            services: [
                component(.proxyDHCP, .stopped, observedAt: observedAt, evidence: "Stopped after dependent HTTP failure"),
                component(.tftp, .stopped, observedAt: observedAt, evidence: "Stopped after dependent HTTP failure"),
                component(
                    .http,
                    .failed,
                    observedAt: observedAt,
                    error: "HTTP exited unexpectedly",
                    evidence: "Process exited"
                ),
                component(.smb, .stopped, observedAt: observedAt, evidence: "No owned shares")
            ],
            sessions: .unavailable(observedAt: observedAt, reason: "Session pipeline is not implemented."),
            throughput: .unavailable(observedAt: observedAt, reason: "Rate pipeline is not implemented."),
            activeTransferCount: .unavailable(observedAt: observedAt, reason: "Transfer pipeline is not implemented."),
            statusMessage: "HTTP exited unexpectedly",
            updatedAt: observedAt
        )

        let service = ProductionStudioService()
        let presented = service.adapt(backend, now: observedAt)

        #expect(presented.phase == .degraded)
        #expect(presented.services.filter { $0.lifecycle == .failed }.map(\.kind) == [.http])
        #expect(presented.services.first(where: { $0.kind == .proxyDHCP })?.lifecycle == .stopped)
        #expect(presented.sessionTelemetryAvailability == .unavailable)
        #expect(presented.throughputTelemetryAvailability == .unavailable)
        #expect(presented.activeSessionCount == nil)
        #expect(presented.activeSessionCountText == "Unavailable")
        #expect(presented.currentThroughputText == "Unavailable")
    }

    @Test("a lost daemon transitions cached evidence from stale to unavailable")
    func disconnectFreshnessPresentation() {
        let observedAt = Date(timeIntervalSince1970: 30_000)
        let backend = ServiceSnapshot(
            state: .running,
            services: [
                component(.proxyDHCP, .running, observedAt: observedAt, processIdentifier: 101, evidence: "Process running"),
                component(.tftp, .running, observedAt: observedAt, processIdentifier: 101, evidence: "Process running"),
                component(.http, .running, observedAt: observedAt, processIdentifier: 102, evidence: "Process running"),
                component(.smb, .stopped, observedAt: observedAt, evidence: "No owned shares")
            ],
            sessions: .unavailable(observedAt: observedAt, reason: "Session pipeline is not implemented."),
            throughput: .unavailable(observedAt: observedAt, reason: "Rate pipeline is not implemented."),
            activeTransferCount: .unavailable(observedAt: observedAt, reason: "Transfer pipeline is not implemented."),
            updatedAt: observedAt
        )
        let service = ProductionStudioService()
        var presented = service.adapt(backend, now: observedAt)

        presented.markConnectionStale(at: observedAt.addingTimeInterval(10))
        #expect(presented.connectionState == .stale)
        #expect(presented.phase == .degraded)
        #expect(presented.services.allSatisfy { $0.observationAvailability == .stale })
        #expect(presented.services.allSatisfy { !$0.isHealthy })

        presented.markConnectionUnavailable(
            at: observedAt.addingTimeInterval(30),
            reason: "Privileged helper disconnected."
        )
        #expect(presented.connectionState == .unavailable)
        #expect(presented.services.allSatisfy { $0.observationAvailability == .unavailable })
        #expect(presented.services.allSatisfy { $0.processIdentifier == nil })
        #expect(presented.activeSessionCountText == "Unavailable")
        #expect(presented.currentThroughputText == "Unavailable")
    }

    @Test("durable replay drives activity, session detail, rates, and diagnostics from one cursor")
    func durableEventProjection() async throws {
        let service = ProductionStudioService()
        let journalID = UUID()
        let observedAt = Date(timeIntervalSince1970: 40_000)
        let sessionID = UUID()
        let sessionEvent = ClientSessionEvent(
            sequence: 1,
            timestamp: observedAt,
            stage: .transferringAssets,
            message: "HTTP boot-resource transfer completed."
        )
        let diagnostic = DiagnosticReport(
            kind: .serviceHealth,
            generatedAt: observedAt.addingTimeInterval(2),
            status: .warning,
            summary: "One service needs review."
        )
        let events = [
            ServiceEvent(
                sequence: 1,
                timestamp: observedAt,
                payload: .sessionEvent(sessionID: sessionID, event: sessionEvent)
            ),
            ServiceEvent(
                sequence: 2,
                timestamp: observedAt.addingTimeInterval(1),
                payload: .transferObserved(.init(
                    transport: .http,
                    sessionID: sessionID,
                    bytesTransferred: 2_048,
                    elapsedNanoseconds: 2_000_000,
                    activeTransferCount: 0
                ))
            ),
            ServiceEvent(
                sequence: 3,
                timestamp: observedAt.addingTimeInterval(2),
                payload: .diagnosticCompleted(diagnostic)
            )
        ]
        try await service.synchronizeServiceEvents { request in
            #expect(request.cursor == nil)
            return ServiceEventPage(
                journalID: journalID,
                events: events,
                cursor: .init(journalID: journalID, afterSequence: 3),
                oldestAvailableSequence: 1,
                latestSequence: 3,
                hasMore: false
            )
        }

        let session = ClientSession(
            id: sessionID,
            client: ClientIdentity(macAddress: try MACAddress("02:00:00:00:00:51")),
            startedAt: observedAt,
            stage: .transferringAssets
        )
        let backend = service.applyServiceEventProjection(to: ServiceSnapshot(
            state: .running,
            sessions: .available(value: [session], observedAt: observedAt.addingTimeInterval(2)),
            updatedAt: observedAt.addingTimeInterval(2)
        ))
        let presented = service.adapt(backend, now: observedAt.addingTimeInterval(3))
        #expect(presented.sessions.first?.events.map(\.message) == [sessionEvent.message])
        #expect(presented.sessions.first?.bytesPerSecond == 1_024_000)
        #expect(presented.diagnostics.first?.detail == diagnostic.summary)
        #expect(presented.activity.count == 3)
        #expect(presented.activity.first?.title == "Diagnostics: warning")

        let resetJournalID = UUID()
        try await service.synchronizeServiceEvents { request in
            #expect(request.cursor?.journalID == journalID)
            #expect(request.cursor?.afterSequence == 3)
            let resetEvent = ServiceEvent(
                sequence: 1,
                timestamp: observedAt.addingTimeInterval(4),
                payload: .log(level: .warning, message: "The durable event journal was replaced.")
            )
            return ServiceEventPage(
                journalID: resetJournalID,
                events: [resetEvent],
                cursor: .init(journalID: resetJournalID, afterSequence: 1),
                oldestAvailableSequence: 1,
                latestSequence: 1,
                hasMore: false,
                discontinuity: .journalReset
            )
        }
        let resetBackend = service.applyServiceEventProjection(to: ServiceSnapshot(
            state: .running,
            sessions: .available(value: [session], observedAt: observedAt.addingTimeInterval(4)),
            updatedAt: observedAt.addingTimeInterval(4)
        ))
        let resetPresented = service.adapt(resetBackend, now: observedAt.addingTimeInterval(5))
        #expect(resetPresented.sessions.first?.events.isEmpty == true)
        #expect(resetPresented.sessions.first?.bytesPerSecond == nil)
        #expect(resetPresented.diagnostics.isEmpty)
        #expect(resetPresented.activity.map(\.detail) == ["The durable event journal was replaced."])
    }

    @Test("session projection indexes remain bounded by retained replay events")
    @MainActor
    func sessionProjectionIndexesRemainBounded() async throws {
        let service = ProductionStudioService()
        let totalEvents = 8_192
        for offset in 0..<totalEvents {
            let sequence = UInt64(offset + 1)
            let sessionID = UUID(uuidString: String(
                format: "00000000-0000-4000-8000-%012llX",
                UInt64(offset / 2)
            ))!
            let event: ServiceEvent
            if offset.isMultiple(of: 2) {
                event = ServiceEvent(
                    sequence: sequence,
                    timestamp: Date(timeIntervalSince1970: Double(sequence)),
                    payload: .sessionEvent(
                        sessionID: sessionID,
                        event: ClientSessionEvent(
                            sequence: sequence,
                            timestamp: Date(timeIntervalSince1970: Double(sequence)),
                            stage: .discovered,
                            message: "Observed client"
                        )
                    )
                )
            } else {
                event = ServiceEvent(
                    sequence: sequence,
                    timestamp: Date(timeIntervalSince1970: Double(sequence)),
                    payload: .transferObserved(.init(
                        transport: .http,
                        sessionID: sessionID,
                        bytesTransferred: 1,
                        elapsedNanoseconds: 1,
                        activeTransferCount: 0
                    ))
                )
            }
            service.ingestServiceEventForTesting(event)
        }

        let counts = service.serviceEventProjectionIndexCountsForTesting
        #expect(counts.sessionEvents <= 2_048)
        #expect(counts.sessionRates <= 2_048)
    }

    private func component(
        _ kind: ServiceComponentKind,
        _ lifecycle: ServiceComponentLifecycle,
        observedAt: Date,
        processIdentifier: Int32? = nil,
        error: String? = nil,
        evidence: String
    ) -> ServiceComponentSnapshot {
        ServiceComponentSnapshot(
            kind: kind,
            lifecycle: lifecycle,
            processIdentifier: processIdentifier,
            bindEndpoints: [],
            observedAt: observedAt,
            lastTransitionAt: observedAt,
            lastError: error,
            activeGeneration: nil,
            healthEvidence: [ServiceHealthEvidence(
                kind: lifecycle == .failed ? .processExited : lifecycle == .running ? .processRunning : .notObserved,
                summary: evidence,
                observedAt: observedAt
            )]
        )
    }
}

@MainActor
private func waitUntil(
    timeout: Duration = .seconds(2),
    condition: @escaping @MainActor () -> Bool
) async {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while !condition() {
        guard clock.now < deadline else {
            Issue.record("Timed out waiting for the model action")
            return
        }
        await Task.yield()
    }
}

@MainActor
private final class HealthHelperStub: HelperServiceManaging {
    var status: HelperRegistrationStatus

    init(status: HelperRegistrationStatus) {
        self.status = status
    }

    func register() throws {
        status = .enabled
    }

    func unregister() async throws {
        status = .notRegistered
    }
}

private actor HealthDiagnosticGate {
    private var isOpen = false
    private var continuations: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { continuations.append($0) }
    }

    func open() {
        isOpen = true
        let waiting = continuations
        continuations.removeAll()
        waiting.forEach { $0.resume() }
    }
}
