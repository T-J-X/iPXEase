import AppKit
import Foundation
import PXECore
import PXEServiceKit
import Synchronization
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

    private func protectedSMBModel(at observedAt: Date) -> StudioAppModel {
        let service = StudioServiceStub()
        var initial = StudioSnapshot.empty
        initial.phase = .online
        initial.connectionState = .available
        initial.generatedAt = observedAt
        initial.serverAddress = "192.0.2.10"
        initial.selectedInterface = "en7"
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
        return StudioAppModel(
            service: service, preferencesStore: VolatileStudioPreferencesStore(StudioPreferences()),
            interfaceDiscovery: { [] }, currentDate: { observedAt }, launchArguments: []
        )
    }

    @Test("protected SMB readiness replaces misleading stale HTTP throughput copy")
    func protectedSMBReadinessExplainsHTTPTelemetryBoundary() {
        let model = protectedSMBModel(at: Date(timeIntervalSince1970: 10_000))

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

    @Test("protected SMB proof must belong to the current publication and observation")
    func protectedSMBTracksPublication() {
        let now = Date(timeIntervalSince1970: 10_000)
        let model = protectedSMBModel(at: now)
        let generation = UUID()
        model.snapshot.services[0].activeGeneration = nil
        #expect(!model.protectedWindowsSMBIsReady)
        model.snapshot.services[0].activeGeneration = generation.uuidString.lowercased()
        model.snapshot.services[0].healthEvidence[0].summary = "Typed evidence, independent of wording."
        #expect(model.protectedWindowsSMBIsReady) // Older snapshots can omit the menu.
        model.snapshot.activeBootMenu = .init(state: .active, generationID: generation, observedAt: now)
        #expect(model.protectedWindowsSMBIsReady)

        model.snapshot.activeBootMenu?.generationID = UUID()
        #expect(!model.protectedWindowsSMBIsReady)
        #expect(model.presentedTransferMetricValue == "Stale")
        model.snapshot.activeBootMenu?.generationID = nil
        #expect(!model.protectedWindowsSMBIsReady)
        model.snapshot.activeBootMenu?.generationID = generation
        model.snapshot.activeBootMenu?.state = .unavailable
        #expect(!model.protectedWindowsSMBIsReady)
        model.snapshot.activeBootMenu?.state = .none
        #expect(!model.protectedWindowsSMBIsReady)
        model.snapshot.activeBootMenu?.state = .active
        let expired = now.addingTimeInterval(-model.snapshot.staleAfter - 1)
        model.snapshot.activeBootMenu?.observedAt = expired
        #expect(!model.protectedWindowsSMBIsReady)
        model.snapshot.activeBootMenu?.observedAt = now
        model.snapshot.services[0].healthEvidence[0].observedAt = now.addingTimeInterval(-1)
        #expect(!model.protectedWindowsSMBIsReady)
        model.snapshot.services[0].observedAt = expired
        model.snapshot.services[0].healthEvidence[0].observedAt = expired
        #expect(!model.protectedWindowsSMBIsReady)
        model.snapshot.services[0].observedAt = now
        model.snapshot.services[0].healthEvidence[0].observedAt = now
        #expect(model.protectedWindowsSMBIsReady)
        model.snapshot.generatedAt = expired
        #expect(!model.protectedWindowsSMBIsReady)
        model.snapshot.generatedAt = now
        model.snapshot.connectionState = .stale
        #expect(!model.protectedWindowsSMBIsReady)
        model.snapshot.connectionState = .available
        model.snapshot.activeBootMenu = nil
        model.snapshot.services[0].activeGeneration = PXECoreContractIdentifiers.zeroUUID.uuidString
        #expect(!model.protectedWindowsSMBIsReady)
    }

    @Test("The header and service rows agree after a republish and across server transitions")
    func protectedSMBHealthTracksStatus() {
        let now = Date(timeIntervalSince1970: 10_000)
        let model = protectedSMBModel(at: now)
        let generation = UUID()
        model.snapshot.services[0].activeGeneration = generation.uuidString
        model.snapshot.activeBootMenu = .init(state: .active, generationID: UUID(), observedAt: now)
        func health() -> StudioServiceHealthPresentation {
            model.presentedServiceHealth(for: model.snapshot.services[0])
        }

        #expect(health().needsSMBRefresh)
        #expect(health().symbol != "checkmark.circle.fill")
        #expect(!health().value.contains("SMB ready"))
        #expect(model.presentedTransferMetricTitle == "Throughput")
        model.snapshot.activeBootMenu?.generationID = generation
        for phase in [StudioServerPhase.online, .degraded] {
            model.snapshot.phase = phase
            #expect(model.protectedWindowsSMBIsReady)
            #expect(!health().needsSMBRefresh)
            #expect(health().symbol == "checkmark.circle.fill")
        }
        for phase in [StudioServerPhase.starting, .stopping, .offline] {
            model.snapshot.phase = phase
            #expect(!model.protectedWindowsSMBIsReady)
            #expect(health().needsSMBRefresh)
        }
        model.snapshot.phase = .degraded
        model.snapshot.services[0].lifecycle = .failed
        model.snapshot.services[0].healthEvidence[0].kind = .notObserved
        model.snapshot.services[0].lastError = "Share cleanup needs another Stop"
        #expect(!health().needsSMBRefresh)
        #expect(health().value == "Share cleanup needs another Stop")
        #expect(!model.protectedWindowsSMBIsReady)
    }

    @Test("SMB and a supported custom broker must share the configured TCP binding")
    func protectedSMBTracksEndpoints() {
        let model = protectedSMBModel(at: Date(timeIntervalSince1970: 10_000))
        for port in [0, 80, 445, 1_023] {
            model.snapshot.services[0].bindEndpoints[1].port = port
            #expect(!model.protectedWindowsSMBIsReady)
        }
        for port in [1_024, 9_091, 65_535] {
            model.snapshot.services[0].bindEndpoints[1].port = port
            #expect(model.protectedWindowsSMBIsReady)
        }
        model.snapshot.services[0].bindEndpoints[1].transport = .udp
        #expect(!model.protectedWindowsSMBIsReady)
        model.snapshot.services[0].bindEndpoints[1].transport = .tcp
        model.snapshot.services[0].bindEndpoints[1].interfaceName = "en8"
        #expect(!model.protectedWindowsSMBIsReady)
        model.snapshot.services[0].bindEndpoints[0].interfaceName = "en8"
        #expect(!model.protectedWindowsSMBIsReady)
        model.snapshot.selectedInterface = "en8"
        #expect(model.protectedWindowsSMBIsReady)
        model.snapshot.serverAddress = "192.0.2.11"
        #expect(!model.protectedWindowsSMBIsReady)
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

    @Test("Copying a replaced diagnostic preserves the selected result and labels it as stale")
    func retainedDiagnosticSelection() {
        let selected = StudioDiagnosticCheck(
            id: "helper", title: "Privileged helper", detail: "Available", remediation: nil,
            symbol: "lock.shield", status: .passed
        )
        var replacement = selected
        replacement.status = .failed
        replacement.detail = "Approval required"
        replacement.remediation = "Review System Settings"
        let original = "[Passed] Privileged helper: Available"
        #expect(selected.report(in: [selected], preflight: .passed) == original)
        for checks in [[replacement], []] {
            let report = selected.report(in: checks, preflight: .needsAttention)
            #expect(report.hasPrefix("[Preflight] These results are stale."))
            #expect(report.hasSuffix("\n" + original))
            #expect(!report.contains(replacement.detail))
        }
        let report = replacement.report(in: [replacement], preflight: .needsAttention)
        #expect(report == "[Failed] Privileged helper: Approval required\nRemediation: Review System Settings")
    }

    @Test("Detailed Settings reports retain recovery steps and distinguish repeated activity")
    func detailedSettingsReport() {
        let checks = [
            StudioDiagnosticCheck(
                id: "private-check-id", title: "Helper", detail: "Approval required",
                remediation: "Open Settings.\nReview approval.", symbol: "private-symbol", status: .failed
            ),
            StudioDiagnosticCheck(
                id: "ports", title: "Ports", detail: "Available", remediation: nil, symbol: "network", status: .passed
            )
        ]
        let events = [
            StudioActivityEvent(
                id: UUID(), date: Date(timeIntervalSince1970: 1_700_000_000.125), level: .info,
                title: "Refresh", detail: "Fixture", symbol: "private-symbol"
            ),
            StudioActivityEvent(
                id: UUID(), date: Date(timeIntervalSince1970: 1_700_000_000.375), level: .error,
                title: "Refresh", detail: "Fixture", symbol: "private-symbol"
            )
        ]
        let report = StudioDetailedReport.combined(preflight: .stale, diagnostics: checks, activity: events)
        #expect(report == """
            [Preflight] These results are stale. Run checks again before relying on them.
            [Failed] Helper: Approval required
            Remediation: Open Settings.
            Review approval.
            [Passed] Ports: Available
            [Activity] [2023-11-14T22:13:20.125Z] [Info] Refresh: Fixture
            [Activity] [2023-11-14T22:13:20.375Z] [Error] Refresh: Fixture
            """)
    }

    @Test("Settings support summaries exclude operator, device and event text")
    func supportReportBoundary() {
        let model = StudioAppModel(service: StudioServiceStub())
        let detail = "Private-PC 192.0.2.10 /Volumes/Personal"
        model.snapshot.connectionState = .stale
        model.snapshot.phase = .online
        model.snapshot.serverAddress = detail
        model.snapshot.interfaceLabel = detail
        model.snapshot.diagnostics = [
            .init(id: detail, title: detail, detail: detail, remediation: detail, symbol: detail, status: .passed)
        ]
        model.snapshot.activity = [
            .init(id: UUID(), date: .now, level: .error, title: detail, detail: detail, symbol: detail)
        ]
        let report = model.supportSummary(build: StudioBuildInfo(infoDictionary: [
            "CFBundleVersion": "125", "CFBundleShortVersionString": "0.1.0"
        ]))
        #expect(report == """
            [IPXease] Version 0.1.0, build 125
            Server: Status stale
            Preflight: Stale — run again
            Recorded activity: 1 event, 0 warnings, 1 error
            """)
    }

    @Test("reports use the selected pasteboard and empty reports never clear it")
    func reportClipboard() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        #expect(StudioReportClipboard.write("[IPXease] Test", to: board))
        let count = board.changeCount
        #expect(!StudioReportClipboard.write("", to: board))
        #expect(board.changeCount == count)
        #expect(board.string(forType: .string) == "[IPXease] Test")
    }

    @Test("Report copy announces the action once and never speaks a private result")
    func reportCopyAnnouncesActionOnly() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let content = "[Review] Synthetic device at 192.0.2.8"
        let actions: [StudioReportClipboard.Confirmation] = [
            .event, .activity, .diagnostic, .diagnostics, .summary, .detailed
        ]
        for action in actions {
            var messages: [String] = []
            let copied = StudioReportClipboard.copy(content, confirming: action, to: board) {
                messages.append($0)
            }
            #expect(copied)
            #expect(messages == [action.rawValue])
            #expect(!messages.contains(where: { $0.contains("192.0.2.8") }))
            #expect(board.string(forType: .string) == content)
            let count = board.changeCount
            let empty = StudioReportClipboard.copy("", confirming: action, to: board) {
                messages.append($0)
            }
            #expect(!empty)
            #expect(messages == [action.rawValue, StudioReportClipboard.failureMessage])
            #expect(board.changeCount == count)
        }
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

    private func preflightFixture(
        timeShift: @escaping @Sendable () -> TimeInterval = { 0 }
    ) -> (StudioServiceStub, StudioAppModel, StudioSnapshot) {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        var passed = StudioSnapshot.empty
        passed.generatedAt = now
        passed.connectionState = .available
        passed.phase = .offline
        passed.revision = 2
        passed.diagnostics = [
            StudioDiagnosticCheck(
                id: "helper", title: "Privileged helper", detail: "Ready.",
                remediation: nil, symbol: "network", status: .passed
            ),
            StudioDiagnosticCheck(
                id: "router-dhcp", title: "Router DHCP", detail: "Previously passed.",
                remediation: nil, symbol: "network", status: .passed
            ),
        ]
        service.initialSnapshot = passed
        let model = StudioAppModel(service: service, interfaceDiscovery: {
            [StudioNetworkInterface(name: "en0", displayName: "Ethernet", address: "192.0.2.10")]
        }, currentDate: { now.addingTimeInterval(timeShift()) })
        return (service, model, passed)
    }

    enum PendingStartChange: CaseIterable, Sendable {
        case deadline, expired, edited, asleep, otherInstance, replacementProcess
    }

    @Test("Start rechecks the clicked configuration and runner before dispatch",
          arguments: PendingStartChange.allCases)
    func pendingStartRechecksAuthority(change: PendingStartChange) async throws {
        let elapsed = Mutex<TimeInterval>(0)
        let (service, model, initial) = preflightFixture(timeShift: { elapsed.withLock { $0 } })
        service.requiresEnabledRunner = true
        model.helperStatus = .enabled
        var current = initial
        current.serviceInstanceID = UUID()
        current.services = [StudioServiceKind.proxyDHCP, .tftp].map { kind in
            StudioServiceState(
                kind: kind, lifecycle: .stopped, processIdentifier: nil, bindEndpoints: [],
                observedAt: initial.generatedAt.addingTimeInterval(1 - initial.staleAfter),
                lastTransitionAt: nil, lastError: nil, activeGeneration: nil,
                healthEvidence: [], observationAvailability: .available
            )
        }
        service.initialSnapshot = current
        service.diagnosticResults = [.success(current)]
        model.runDiagnostics()
        await waitUntil { service.diagnosticCalls == 1 && !model.isDiagnosticsRunning }
        try #require(model.canToggleServer)
        model.toggleServer()
        // No suspension here. Reproduce a change after admission but before
        // the scheduled main-actor Start task gets to call the service.
        switch change {
        case .deadline: elapsed.withLock { $0 = 1 }
        case .expired: elapsed.withLock { $0 = 1.01 }
        case .edited: model.httpPort = model.httpPort == 9090 ? 8080 : 9090
        case .asleep: model.handleSystemSleep()
        case .otherInstance:
            current.serviceInstanceID = UUID()
            try #require(model.applySnapshot(current))
        case .replacementProcess:
            current.revision += 1
            current.phase = .degraded
            current.services[0].processIdentifier = 77
            try #require(model.applySnapshot(current))
        }
        await waitUntil { !model.isServerCommandRunning }
        #expect(service.startCalls == (change == .deadline ? 1 : 0))
        #expect(service.stopCalls == 0)
        if change == .replacementProcess {
            #expect(model.shouldOfferServerStop)
            #expect(model.canToggleServer)
        }
    }

    enum StartInterruption: CaseIterable, Sendable {
        case asleep, shutdown, failedWake, currentWake, pendingWake
    }

    @Test("an issued Start cannot replace sleep, shutdown or wake evidence",
          arguments: StartInterruption.allCases, [false, true])
    func interruptedServerReply(interruption: StartInterruption, lateFailure: Bool) async throws {
        let (service, model, initial) = preflightFixture()
        defer { model.prepareForApplicationTermination() }
        model.helperStatus = .enabled
        model.hasManagementOwner = true
        var current = initial
        current.services = [StudioServiceKind.proxyDHCP, .tftp].map { kind in
            StudioServiceState(
                kind: kind, lifecycle: .stopped, processIdentifier: nil, bindEndpoints: [],
                observedAt: initial.generatedAt, lastTransitionAt: nil, lastError: nil,
                activeGeneration: nil, healthEvidence: [], observationAvailability: .available
            )
        }
        service.requiresEnabledRunner = true
        service.initialSnapshot = current
        model.runDiagnostics()
        await waitUntil { service.diagnosticCalls == 1 && !model.isDiagnosticsRunning }
        try #require(model.canToggleServer)

        let command = HealthDiagnosticGate()
        var delayed = current
        delayed.phase = .online
        delayed.revision += 2
        service.startHandler = {
            await command.wait()
            if lateFailure { throw StudioServiceError.helperUnavailable }
            return delayed
        }
        model.toggleServer()
        await waitUntil { service.startCalls == 1 }
        let wake = HealthDiagnosticGate()
        var observed = current
        observed.revision += 1
        if interruption == .shutdown {
            model.prepareForApplicationTermination()
        } else {
            model.handleSystemSleep()
            if interruption != .asleep {
                service.heartbeatResults = [.failure(CancellationError())]
                service.refreshSnapshotHandler = {
                    if interruption == .failedWake { throw StudioServiceError.helperUnavailable }
                    if interruption == .pendingWake { await wake.wait() }
                    return observed
                }
                model.handleSystemWake()
                await waitUntil {
                    interruption == .currentWake
                        ? model.snapshot.revision == observed.revision : service.refreshSnapshotCalls > 0
                }
            }
        }
        let notice = model.serviceObservationNotice
        await command.open()
        await waitUntil { !model.isServerCommandRunning }

        #expect(!model.isConfirmedOnline)
        #expect(model.serviceObservationNotice == notice)
        #expect(model.presentedError == nil)
        if interruption == .currentWake {
            #expect(model.snapshot.revision == observed.revision)
            #expect(model.snapshot.connectionState == .available)
            #expect(model.snapshot.phase == .offline)
            #expect(!model.canToggleServer)
        } else {
            #expect(model.snapshot.connectionState == .unavailable)
            #expect(model.shouldOfferServerStop && model.serverControlAvailability.isEnabled)
        }
        await wake.open()
        if interruption == .pendingWake {
            await waitUntil { model.snapshot.revision >= observed.revision }
            #expect(model.snapshot.revision == observed.revision)
            #expect(model.snapshot.connectionState == .available)
            #expect(model.snapshot.phase == .offline)
        }
        #expect(service.startCalls == 1 && service.stopCalls == 0)
        let record = try #require(model.operations.history.first { $0.key == .server })
        #expect(record.outcome == .unconfirmed)
        let row = try #require(StudioOverviewOperationSummary.resolve(catalog: [], appRequests: [record]).first)
        #expect(row.state.title == "Unconfirmed")
        #expect(row.detail.contains("Refresh server status"))
    }

    @Test("a service replacement cannot inherit preflight approval", arguments: [false, true])
    func replacementRequiresNewPreflight(duringChecks: Bool) async throws {
        let (service, model, initial) = preflightFixture()
        var established = initial
        established.serviceInstanceID = UUID()
        service.initialSnapshot = established
        model.runDiagnostics()
        await waitUntil { service.diagnosticCalls == 1 && !model.isDiagnosticsRunning }
        try #require(model.canToggleServer)

        var replacement = established
        replacement.serviceInstanceID = UUID()
        replacement.revision = 1
        service.initialSnapshot = replacement
        if duringChecks {
            model.runDiagnostics()
            await waitUntil { service.diagnosticCalls == 2 && !model.isDiagnosticsRunning }
        } else {
            try #require(model.applySnapshot(replacement))
        }
        #expect(model.snapshot.serviceInstanceID == replacement.serviceInstanceID)
        #expect(model.preflightState == .notRun)
        #expect(!model.canToggleServer)
        #expect(!model.applySnapshot(established))

        model.runDiagnostics()
        await waitUntil { !model.isDiagnosticsRunning }
        #expect(model.preflightState == .passed)
        #expect(model.canToggleServer)
    }

    @Test("the first known service ID can arrive while an approved Start is queued")
    func firstInstanceDuringStart() async throws {
        let (service, model, initial) = preflightFixture()
        model.runDiagnostics()
        await waitUntil { service.diagnosticCalls == 1 && !model.isDiagnosticsRunning }
        try #require(model.canToggleServer)
        model.toggleServer()
        var identified = initial
        identified.serviceInstanceID = UUID()
        service.initialSnapshot = identified
        try #require(model.applySnapshot(identified))
        await waitUntil { !model.isServerCommandRunning }
        #expect(service.startCalls == 1)
    }

    @Test("a status refresh cannot turn a failed or superseded preflight into a pass",
          arguments: [false, true])
    func failedPreflightSurvivesRefresh(superseded: Bool) async {
        let (service, model, passed) = preflightFixture()
        var older = passed
        older.revision = 1
        var recovered = passed
        recovered.revision = 5
        service.diagnosticResults = [
            .success(passed),
            superseded ? .success(older) : .failure(StudioServiceStub.StubError.unimplemented),
            .success(recovered),
        ]
        model.runDiagnostics()
        await waitUntil { service.diagnosticCalls == 1 && !model.isDiagnosticsRunning }
        #expect(model.canToggleServer)

        model.runDiagnostics()
        await waitUntil { service.diagnosticCalls == 2 && !model.isDiagnosticsRunning }
        #expect(model.preflightState == .needsAttention)
        #expect(!model.canToggleServer)

        for revision in 3...4 {
            var refreshed = passed
            refreshed.revision = revision
            #expect(model.applySnapshot(refreshed))
            #expect(model.snapshot.revision == revision)
            #expect(model.snapshot.diagnostics.filter { $0.id == "preflight-run" && $0.status == .failed }.count == 1)
            #expect(model.preflightState == .needsAttention)
            #expect(!model.canToggleServer)
        }

        model.runDiagnostics()
        await waitUntil { service.diagnosticCalls == 3 && !model.isDiagnosticsRunning }
        #expect(!model.snapshot.diagnostics.contains { $0.id == "preflight-run" })
        #expect(model.preflightState == .passed)
        #expect(model.canToggleServer)
    }

    @Test("diagnostics cannot displace a queued Start or run during suspension", arguments: [false, true])
    func diagnosticsRespectServerLifecycle(terminating: Bool) async throws {
        let (service, model, passed) = preflightFixture()
        service.diagnosticResults = [.success(passed), .success(passed)]
        model.runDiagnostics()
        await waitUntil { service.diagnosticCalls == 1 && !model.isDiagnosticsRunning }
        try #require(model.canToggleServer)
        model.toggleServer()
        try #require(model.isServerCommandRunning)
        #expect(!model.canRunDiagnostics)
        #expect(!model.diagnosticsControlAvailability.isEnabled)
        model.runDiagnostics()
        await waitUntil { !model.isServerCommandRunning && !model.isDiagnosticsRunning }
        #expect(service.startCalls == 1)
        #expect(service.diagnosticCalls == 1)
        #expect(model.diagnosticsControlAvailability.isEnabled)
        model.runDiagnostics()
        await waitUntil { !model.isDiagnosticsRunning }
        #expect(service.diagnosticCalls == 2)
        #expect(model.preflightState == .passed)

        if terminating {
            model.prepareForApplicationTermination()
        } else {
            model.handleSystemSleep()
        }
        #expect(!model.canRunDiagnostics)
        #expect(!model.diagnosticsControlAvailability.isEnabled)
        #expect(!model.canToggleServer)
        model.runDiagnostics()
        #expect(!model.isDiagnosticsRunning)
        #expect(service.diagnosticCalls == 2)
    }

    enum RejectedRetry: CaseIterable, Sendable {
        case stale, unavailable, expired, future
    }

    @Test("an unverified diagnostic reply cannot retire a failed preflight", arguments: RejectedRetry.allCases)
    func rejectedRetryDoesNotRestoreStart(reason: RejectedRetry) async throws {
        let (service, model, passed) = preflightFixture()
        var retry = passed
        retry.revision = 3
        switch reason {
        case .stale: retry.connectionState = .stale
        case .unavailable: retry.connectionState = .unavailable
        case .expired: retry.generatedAt = passed.generatedAt.addingTimeInterval(-passed.staleAfter - 1)
        case .future: retry.generatedAt = passed.generatedAt.addingTimeInterval(1)
        }
        var refreshed = passed
        refreshed.revision = 4
        service.diagnosticResults = [
            .failure(StudioServiceStub.StubError.unimplemented), .success(retry), .success(refreshed),
        ]
        model.runDiagnostics()
        await waitUntil { service.diagnosticCalls == 1 && !model.isDiagnosticsRunning }
        try #require(model.preflightState == .needsAttention)
        model.runDiagnostics()
        await waitUntil { service.diagnosticCalls == 2 && !model.isDiagnosticsRunning }
        try #require(model.applySnapshot(refreshed))
        #expect(model.snapshot.diagnostics.filter { $0.id == "preflight-run" && $0.status == .failed }.count == 1)
        #expect(model.preflightState == .needsAttention)
        #expect(!model.canToggleServer)
        model.runDiagnostics()
        await waitUntil { service.diagnosticCalls == 3 && !model.isDiagnosticsRunning }
        #expect(!model.snapshot.diagnostics.contains { $0.id == "preflight-run" })
        #expect(model.canToggleServer)
    }

    @Test("changed network or sleep retires a pending preflight reply",
          arguments: [false, true], [false, true])
    func retiredPreflight(sleep: Bool, lateFailure: Bool) async {
        let (service, model, initial) = preflightFixture()
        service.diagnosticResults = [.success(initial)]
        model.runDiagnostics()
        await waitUntil { service.diagnosticCalls == 1 && !model.isDiagnosticsRunning }
        #expect(model.canToggleServer)

        let gate = HealthDiagnosticGate()
        var late = initial
        late.revision = 3
        service.diagnosticHandler = {
            await gate.wait()
            if lateFailure { throw StudioServiceStub.StubError.unimplemented }
            return late
        }
        model.runDiagnostics()
        await waitUntil { service.diagnosticCalls == 2 }
        if sleep {
            model.handleSystemSleep()
        } else {
            let address = model.serverAddress
            model.serverAddress = "192.0.2.11"
            model.serverAddress = address
        }
        await gate.open()
        await waitUntil { !model.isDiagnosticsRunning }
        #expect(model.snapshot.revision == initial.revision)
        #expect(!model.snapshot.diagnostics.contains { $0.status == .running })
        #expect(model.snapshot.diagnostics.first { $0.id == "helper" }?.status == .passed)
        #expect(model.presentedError == nil)
        #expect(model.preflightState == .notRun)
        #expect(!model.canToggleServer)
        #expect(model.applySnapshot(initial))
        #expect(model.preflightState == .notRun)
        #expect(!model.canToggleServer)

        if !sleep {
            service.diagnosticHandler = nil
            service.diagnosticResults = [.success(late)]
            model.runDiagnostics()
            await waitUntil { service.diagnosticCalls == 3 && !model.isDiagnosticsRunning }
            #expect(model.preflightState == .passed)
            #expect(model.canToggleServer)
        }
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
        let future = service.adapt(backend, now: observedAt.addingTimeInterval(-1))
        #expect(future.connectionState == .stale)
        #expect(future.phase == .degraded)
        #expect(future.services.allSatisfy { $0.observationAvailability == .stale })

        var presented = service.adapt(backend, now: observedAt)
        #expect(presented.connectionState == .available)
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

    @Test("Session rates format the bounded whole-byte value and reject invalid samples")
    func boundedSessionRateDisplay() {
        let now = Date(timeIntervalSince1970: 40_000)
        var session = StudioClientSession(
            id: UUID(), deviceName: "Test", manufacturer: "Test",
            macAddress: "02:00:00:00:00:54", ipAddress: "192.0.2.54",
            firmware: "UEFI", architecture: "x86_64", imageName: "Test",
            stage: .transferring, startedAt: now, lastSeen: now
        )
        for invalid in [nil, Double.nan, Double.infinity, -1] as [Double?] {
            session.bytesPerSecond = invalid
            #expect(session.formattedRate == "Unavailable")
        }
        session.bytesPerSecond = 123.75
        #expect(session.formattedRate == ByteCountFormatter.string(fromByteCount: 123, countStyle: .file) + "/s")
        session.bytesPerSecond = Double(Int64.max)
        #expect(session.formattedRate == ByteCountFormatter.string(fromByteCount: Int64.max, countStyle: .file) + "/s")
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
