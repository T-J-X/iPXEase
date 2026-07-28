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
