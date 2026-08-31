import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Gemma advisory Activity history presentation")
struct StudioGemmaAdvisoryHistoryTests {
    private let timestamp = Date(timeIntervalSince1970: 1_900_300_000)
    private let modelIdentity = String(repeating: "c", count: 64)

    @Test("every typed outcome has a distinct bounded truthful presentation")
    func allOutcomesProjectTruthfully() throws {
        let expectedTitles: [GemmaAdvisoryAuditOutcome: String] = [
            .classifiedEvidence: "On-device evidence classified",
            .suppliedSuggestion: "On-device suggestion supplied",
            .abstained: "On-device assistance abstained",
            .disabled: "On-device assistance disabled",
            .cacheHit: "Validated advisory cache used",
            .failedClosed: "On-device assistance failed closed",
            .unavailable: "On-device assistance unavailable",
            .incompatible: "On-device assistance incompatible",
        ]

        for outcome in GemmaAdvisoryAuditOutcome.allCases {
            let audit = makeAudit(outcome: outcome)
            let event = try #require(StudioGemmaAdvisoryActivityProjection.activityEvent(
                from: audit,
                timestamp: timestamp
            ))

            #expect(event.id == audit.id)
            #expect(event.date == timestamp)
            #expect(event.title == expectedTitles[outcome])
            #expect(event.category == .onDeviceAssistance)
            #expect(event.detail.utf8.count <= StudioGemmaAdvisoryActivityProjection.maximumDetailUTF8Bytes)
            #expect(event.detail.contains("deterministic evidence"))
            #expect(event.detail.contains("Confirmed by the in-process service authority."))
            #expect(event.detail.contains("did not create, activate, or publish a Boot Profile"))
            #expect(!event.detail.contains("confidence"))
        }
    }

    @Test("exact model and version identity are visible without generated output")
    func exactIdentityAndPolicyAreVisible() throws {
        let audit = makeAudit(outcome: .suppliedSuggestion)
        let event = try #require(StudioGemmaAdvisoryActivityProjection.activityEvent(
            from: audit,
            timestamp: timestamp
        ))

        #expect(event.detail.contains("Model SHA-256: \(modelIdentity)."))
        #expect(event.detail.contains("Versions: scanner 1; prompt 2; policy 1."))
        #expect(event.detail.contains("Review: required before relying on this advisory result."))
        #expect(event.detail.contains("Authority: advisory supplement"))
        #expect(event.detail.contains("Session: "))
        #expect(!event.detail.contains("/Users/owner/private.iso"))
        #expect(!event.detail.contains("BEGIN PRIVATE KEY"))
    }

    @Test("accessibility exposes advisory authority and stable event identity")
    func accessibilityPresentation() throws {
        let audit = makeAudit(outcome: .failedClosed)
        let event = try #require(StudioGemmaAdvisoryActivityProjection.activityEvent(
            from: audit,
            timestamp: timestamp
        ))

        #expect(event.accessibilityLabel == "On-device assistance failed closed, Warning")
        #expect(event.accessibilityValue.contains(event.detail))
        #expect(event.accessibilityValue.contains("Recorded"))
        #expect(event.accessibilityValue.contains("deterministic evidence only"))
        #expect(event.accessibilityHint.contains("No Boot Profile was created, activated, or published"))
        #expect(event.accessibilityIdentifier == "activity.event.\(audit.id.uuidString.lowercased())")
    }

    @Test("the Activity filter uses typed category and preserves durable ordering")
    func typedFilterPreservesOrdering() throws {
        let newest = try #require(StudioGemmaAdvisoryActivityProjection.activityEvent(
            from: makeAudit(outcome: .cacheHit),
            timestamp: timestamp.addingTimeInterval(2)
        ))
        let older = try #require(StudioGemmaAdvisoryActivityProjection.activityEvent(
            from: makeAudit(outcome: .abstained),
            timestamp: timestamp
        ))
        let misleadingGeneral = StudioActivityEvent(
            id: UUID(),
            date: timestamp.addingTimeInterval(1),
            level: .info,
            title: "On-device assistance text in an unrelated log",
            detail: "Image text alone must not opt this row into typed assistance history.",
            symbol: "info.circle"
        )

        let filtered = StudioActivityQuery.events(
            from: [newest, misleadingGeneral, older],
            filter: .onDeviceAssistance,
            searchQuery: ""
        )
        #expect(filtered.map(\.id) == [newest.id, older.id])

        let transfers = StudioActivityQuery.events(
            from: [newest, misleadingGeneral, older],
            filter: .transfers,
            searchQuery: ""
        )
        #expect(transfers.map(\.id) == [misleadingGeneral.id])

        let searched = StudioActivityQuery.events(
            from: [newest, older],
            filter: .onDeviceAssistance,
            searchQuery: "abstained"
        )
        #expect(searched.map(\.id) == [older.id])
    }

    @Test("malformed records fail closed instead of projecting a claim")
    func malformedRecordDoesNotProject() {
        var audit = makeAudit(outcome: .cacheHit)
        audit.modelBinding.modelIdentitySHA256 = nil
        #expect(StudioGemmaAdvisoryActivityProjection.activityEvent(
            from: audit,
            timestamp: timestamp
        ) == nil)
    }

    @Test("in-process replay is newest-first and ignores non-Gemma service events")
    func inProcessReplayOrdering() throws {
        let journalID = UUID()
        let firstAudit = makeAudit(outcome: .classifiedEvidence)
        let secondAudit = makeAudit(outcome: .abstained)
        let events = [
            ServiceEvent(sequence: 1, timestamp: timestamp, payload: .stateChanged(.running)),
            ServiceEvent(sequence: 2, timestamp: timestamp.addingTimeInterval(2), payload: .gemmaAdvisoryAudit(firstAudit)),
            ServiceEvent(sequence: 3, timestamp: timestamp.addingTimeInterval(3), payload: .snapshotChanged(revision: 2)),
            ServiceEvent(sequence: 4, timestamp: timestamp.addingTimeInterval(4), payload: .gemmaAdvisoryAudit(secondAudit)),
        ]
        let request = ServiceEventListingRequest(limit: 4)
        let page = ServiceEventPage(
            journalID: journalID,
            events: events,
            cursor: .init(journalID: journalID, afterSequence: 4),
            oldestAvailableSequence: 1,
            latestSequence: 4,
            hasMore: false
        )
        var replay = StudioGemmaAdvisoryHistoryReplay()

        try replay.ingest(page, for: request)

        #expect(replay.activityEvents.map(\.id) == [secondAudit.id, firstAudit.id])
    }

    @Test("in-process replay resets on journal replacement")
    func inProcessReplayResetsOnJournalReplacement() throws {
        let oldJournalID = UUID()
        let oldAudit = makeAudit(outcome: .cacheHit)
        let oldRequest = ServiceEventListingRequest(limit: 1)
        let oldPage = ServiceEventPage(
            journalID: oldJournalID,
            events: [ServiceEvent(
                sequence: 1,
                timestamp: timestamp,
                payload: .gemmaAdvisoryAudit(oldAudit)
            )],
            cursor: .init(journalID: oldJournalID, afterSequence: 1),
            oldestAvailableSequence: 1,
            latestSequence: 1,
            hasMore: false
        )
        var replay = StudioGemmaAdvisoryHistoryReplay()
        try replay.ingest(oldPage, for: oldRequest)

        let newJournalID = UUID()
        let newAudit = makeAudit(outcome: .unavailable)
        let resetRequest = ServiceEventListingRequest(
            cursor: .init(journalID: oldJournalID, afterSequence: 1),
            limit: 1
        )
        let resetPage = ServiceEventPage(
            journalID: newJournalID,
            events: [ServiceEvent(
                sequence: 1,
                timestamp: timestamp.addingTimeInterval(1),
                payload: .gemmaAdvisoryAudit(newAudit)
            )],
            cursor: .init(journalID: newJournalID, afterSequence: 1),
            oldestAvailableSequence: 1,
            latestSequence: 1,
            hasMore: false,
            discontinuity: .journalReset
        )

        try replay.ingest(resetPage, for: resetRequest)

        #expect(replay.activityEvents.map(\.id) == [newAudit.id])
    }

    @Test("in-process replay retains only the newest bounded rows")
    func inProcessReplayIsBounded() throws {
        let eventCount = StudioGemmaAdvisoryHistoryReplay.maximumActivityEvents + 8
        let journalID = UUID()
        var replay = StudioGemmaAdvisoryHistoryReplay()
        var cursor: ServiceEventCursor?
        var nextSequence = 1

        while nextSequence <= eventCount {
            let upperBound = min(
                nextSequence + ServiceEventListingRequest.maximumLimit - 1,
                eventCount
            )
            let events = (nextSequence...upperBound).map { sequence in
                ServiceEvent(
                    sequence: UInt64(sequence),
                    timestamp: Date(timeIntervalSince1970: Double(sequence)),
                    payload: .gemmaAdvisoryAudit(makeAudit(outcome: .classifiedEvidence))
                )
            }
            let request = ServiceEventListingRequest(
                cursor: cursor,
                limit: ServiceEventListingRequest.maximumLimit
            )
            let page = ServiceEventPage(
                journalID: journalID,
                events: events,
                cursor: .init(journalID: journalID, afterSequence: UInt64(upperBound)),
                oldestAvailableSequence: 1,
                latestSequence: UInt64(eventCount),
                hasMore: upperBound < eventCount
            )
            try replay.ingest(page, for: request)
            cursor = page.cursor
            nextSequence = upperBound + 1
        }

        #expect(replay.activityEvents.count == StudioGemmaAdvisoryHistoryReplay.maximumActivityEvents)
        #expect(replay.activityEvents.first?.date == Date(timeIntervalSince1970: Double(eventCount)))
        #expect(replay.activityEvents.last?.date == Date(timeIntervalSince1970: 9))
    }

    @Test("runner-only service-event projection ignores Gemma audit payloads")
    @MainActor
    func runnerSurfaceIgnoresGemmaAudit() {
        let audit = makeAudit(outcome: .classifiedEvidence)
        let service = ProductionStudioService(snapshotEnrichmentMode: .runnerSurface)
        service.ingestServiceEventForTesting(ServiceEvent(
            sequence: 1,
            timestamp: timestamp,
            payload: .gemmaAdvisoryAudit(audit)
        ))

        let presented = service.presentAndStore(
            ServiceSnapshot(updatedAt: timestamp),
            now: timestamp
        )

        #expect(!presented.activity.contains(where: { $0.id == audit.id }))
    }

    private func makeAudit(outcome: GemmaAdvisoryAuditOutcome) -> GemmaAdvisoryAuditEvent {
        let appliedAdvisory = outcome == .classifiedEvidence
            || outcome == .suppliedSuggestion
            || outcome == .cacheHit
        let execution: GemmaAdvisoryExecutionDisposition = switch outcome {
        case .classifiedEvidence, .suppliedSuggestion, .abstained, .failedClosed:
            .modelInvoked
        case .cacheHit:
            .validatedCacheUsed
        case .disabled, .unavailable, .incompatible:
            .modelNotInvoked
        }
        let operation: GemmaAdvisoryAuditOperation = outcome == .suppliedSuggestion
            ? .sessionFailureSuggestion
            : .evidenceClassification
        let subject: GemmaAdvisoryAuditSubject = operation == .sessionFailureSuggestion
            ? .clientSession(sessionID: UUID())
            : .image(imageID: UUID())
        return GemmaAdvisoryAuditEvent(
            attemptID: UUID(),
            subject: subject,
            operation: operation,
            outcome: outcome,
            executionDisposition: execution,
            authorityDisposition: appliedAdvisory
                ? .advisorySupplement
                : .deterministicEvidenceOnly,
            reviewRequirement: appliedAdvisory ? .required : .notApplicable,
            modelBinding: GemmaAdvisoryModelBinding(
                modelIdentitySHA256: modelIdentity,
                scannerSchemaVersion: GemmaEnrichmentEnvelope.currentScannerSchemaVersion,
                promptVersion: GemmaEnrichmentEnvelope.currentPromptVersion,
                policyVersion: GemmaEnrichmentEnvelope.currentPolicyVersion
            )
        )
    }
}
