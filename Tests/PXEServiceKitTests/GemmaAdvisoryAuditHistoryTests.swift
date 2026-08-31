import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Durable Gemma advisory audit history")
struct GemmaAdvisoryAuditHistoryTests {
    @Test("typed audit records persist beside legacy events in monotonic order")
    func persistenceOrderingAndLegacyReplay() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-gemma-audit-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let databaseURL = root.appendingPathComponent("State/service-events.sqlite3")
        let journal = ServiceEventJournal(databaseURL: databaseURL, retentionLimit: 3)
        let timestamp = Date(timeIntervalSince1970: 1_900_100_000)

        let legacy = try await journal.append(.stateChanged(.running), timestamp: timestamp)
        let audit = makeAuditEvent()
        let recorded = try await journal.recordGemmaAdvisoryAudit(
            audit,
            timestamp: timestamp.addingTimeInterval(1)
        )
        _ = try await journal.append(
            .diagnosticCompleted(DiagnosticReport(
                kind: .fullPreflight,
                status: .passed,
                summary: "Checks passed."
            )),
            timestamp: timestamp.addingTimeInterval(2)
        )

        let reopened = ServiceEventJournal(databaseURL: databaseURL, retentionLimit: 3)
        let request = ServiceEventListingRequest(limit: 3)
        let page = try await reopened.page(request)
        try page.validate(for: request)

        #expect(page.events.map(\.sequence) == [legacy.sequence, recorded.sequence, 3])
        #expect(page.events.map(\.timestamp) == [
            timestamp,
            timestamp.addingTimeInterval(1),
            timestamp.addingTimeInterval(2),
        ])
        guard case .stateChanged(.running) = page.events[0].payload else {
            Issue.record("Expected the pre-audit service-event payload to remain decodable")
            return
        }
        guard case .gemmaAdvisoryAudit(let replayed) = page.events[1].payload else {
            Issue.record("Expected a replayed typed Gemma audit event")
            return
        }
        #expect(replayed == audit)
        #expect(page.discontinuity == .none)
    }

    @Test("journal retention remains bounded for advisory history")
    func retentionRemainsBounded() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-gemma-retention-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let journal = ServiceEventJournal(
            databaseURL: root.appendingPathComponent("events.sqlite3"),
            retentionLimit: 2
        )

        for offset in 0..<3 {
            var audit = makeAuditEvent()
            audit.id = UUID()
            audit.attemptID = UUID()
            _ = try await journal.recordGemmaAdvisoryAudit(
                audit,
                timestamp: Date(timeIntervalSince1970: 1_900_200_000 + Double(offset))
            )
        }

        let events = try await journal.page(.init(limit: 2)).events
        #expect(events.count == 2)
        #expect(events.map(\.sequence) == [2, 3])
    }

    @Test("invalid audit records never enter durable history")
    func invalidRecordFailsBeforePersistence() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-gemma-invalid-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let journal = ServiceEventJournal(databaseURL: root.appendingPathComponent("events.sqlite3"))
        var audit = makeAuditEvent()
        audit.authorityDisposition = .deterministicEvidenceOnly

        await #expect(throws: GemmaAdvisoryAuditContractError.invalidAuthorityDisposition) {
            _ = try await journal.recordGemmaAdvisoryAudit(audit, timestamp: .now)
        }
        #expect(try await journal.page(.init()).events.isEmpty)
    }

    private func makeAuditEvent() -> GemmaAdvisoryAuditEvent {
        GemmaAdvisoryAuditEvent(
            attemptID: UUID(),
            subject: .sourceObservation(sourceID: UUID(), observationID: UUID()),
            operation: .evidenceClassification,
            outcome: .cacheHit,
            executionDisposition: .validatedCacheUsed,
            authorityDisposition: .advisorySupplement,
            reviewRequirement: .required,
            modelBinding: GemmaAdvisoryModelBinding(
                modelIdentitySHA256: String(repeating: "b", count: 64),
                scannerSchemaVersion: GemmaEnrichmentEnvelope.currentScannerSchemaVersion,
                promptVersion: GemmaEnrichmentEnvelope.currentPromptVersion,
                policyVersion: GemmaEnrichmentEnvelope.currentPolicyVersion
            )
        )
    }
}
