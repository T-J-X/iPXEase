import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Health and telemetry presentation")
@MainActor
struct HealthTelemetryPresentationTests {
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
