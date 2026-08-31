import Foundation
import Testing
@testable import PXECore

@Suite("Bounded Gemma advisory audit contract")
struct GemmaAdvisoryAuditModelsTests {
    private let modelIdentity = String(repeating: "a", count: 64)

    @Test("every supported service-confirmed outcome validates and round trips")
    func outcomesValidateAndRoundTrip() throws {
        for outcome in GemmaAdvisoryAuditOutcome.allCases {
            let event = makeEvent(outcome: outcome)
            try event.validateForPersistence()

            let encoded = try JSONEncoder().encode(event)
            let decoded = try JSONDecoder().decode(GemmaAdvisoryAuditEvent.self, from: encoded)
            #expect(decoded == event)
            #expect(encoded.count < 1_024)
        }
    }

    @Test("the schema has no requested-preference or unsafe free-form outcome")
    func outcomesAreExecutionFactsOnly() {
        #expect(Set(GemmaAdvisoryAuditOutcome.allCases) == [
            .classifiedEvidence,
            .suppliedSuggestion,
            .abstained,
            .disabled,
            .cacheHit,
            .failedClosed,
            .unavailable,
            .incompatible,
        ])
    }

    @Test("encoded history excludes raw and generated data classes")
    func encodingIsPrivacyAllowlisted() throws {
        let encoded = try JSONEncoder().encode(makeEvent(outcome: .classifiedEvidence))
        let text = try #require(String(data: encoded, encoding: .utf8))
        let object = try #require(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )

        #expect(Set(object.keys) == [
            "schemaVersion",
            "id",
            "attemptID",
            "subject",
            "operation",
            "outcome",
            "executionDisposition",
            "authorityDisposition",
            "reviewRequirement",
            "confirmationSource",
            "modelBinding",
        ])

        for prohibited in [
            "confidence",
            "bookmark",
            "isoContent",
            "generatedText",
            "wholePrompt",
            "/Users/owner/private.iso",
            "BEGIN PRIVATE KEY",
        ] {
            #expect(!text.contains(prohibited))
        }
    }

    @Test("legacy service-event payloads remain decodable")
    func legacyServiceEventPayloadRemainsDecodable() throws {
        let legacy = Data(#"{"stateChanged":{"_0":"running"}}"#.utf8)
        let decoded = try JSONDecoder().decode(ServiceEventPayload.self, from: legacy)
        guard case .stateChanged(.running) = decoded else {
            Issue.record("Expected the legacy stateChanged payload shape")
            return
        }
    }

    @Test("source and session subjects require safe nonzero identities")
    func subjectIdentityValidation() {
        var event = makeEvent(outcome: .classifiedEvidence)
        event.id = PXECoreContractIdentifiers.zeroUUID
        #expect(throws: GemmaAdvisoryAuditContractError.invalidIdentity) {
            try event.validateForPersistence()
        }

        event = makeEvent(outcome: .classifiedEvidence)
        event.subject = .sourceObservation(
            sourceID: UUID(),
            observationID: PXECoreContractIdentifiers.zeroUUID
        )
        #expect(throws: GemmaAdvisoryAuditContractError.invalidIdentity) {
            try event.validateForPersistence()
        }

        event = makeEvent(outcome: .suppliedSuggestion)
        event.subject = .image(imageID: UUID())
        #expect(throws: GemmaAdvisoryAuditContractError.invalidSubjectBinding) {
            try event.validateForPersistence()
        }
    }

    @Test("contradictory execution, authority, review, and cache claims fail closed")
    func contradictoryClaimsFailClosed() {
        var event = makeEvent(outcome: .disabled)
        event.executionDisposition = .modelInvoked
        #expect(throws: GemmaAdvisoryAuditContractError.invalidExecutionDisposition) {
            try event.validateForPersistence()
        }

        event = makeEvent(outcome: .suppliedSuggestion)
        event.authorityDisposition = .deterministicEvidenceOnly
        #expect(throws: GemmaAdvisoryAuditContractError.invalidAuthorityDisposition) {
            try event.validateForPersistence()
        }

        event = makeEvent(outcome: .abstained)
        event.reviewRequirement = .required
        #expect(throws: GemmaAdvisoryAuditContractError.invalidReviewRequirement) {
            try event.validateForPersistence()
        }

        event = makeEvent(outcome: .cacheHit)
        event.modelBinding.policyVersion = nil
        #expect(throws: GemmaAdvisoryAuditContractError.incompleteModelBinding) {
            try event.validateForPersistence()
        }

        event = makeEvent(outcome: .classifiedEvidence)
        event.modelBinding.modelIdentitySHA256 = nil
        #expect(throws: GemmaAdvisoryAuditContractError.incompleteModelBinding) {
            try event.validateForPersistence()
        }

        event = makeEvent(outcome: .abstained)
        event.modelBinding.promptVersion = nil
        #expect(throws: GemmaAdvisoryAuditContractError.incompleteModelBinding) {
            try event.validateForPersistence()
        }
    }

    @Test("model identity and policy versions are exact and bounded")
    func modelBindingValidation() {
        var event = makeEvent(outcome: .classifiedEvidence)
        event.modelBinding.modelIdentitySHA256 = String(repeating: "A", count: 64)
        #expect(throws: GemmaAdvisoryAuditContractError.invalidModelIdentity) {
            try event.validateForPersistence()
        }

        event = makeEvent(outcome: .classifiedEvidence)
        event.modelBinding.modelIdentitySHA256 = String(repeating: "a", count: 63)
        #expect(throws: GemmaAdvisoryAuditContractError.invalidModelIdentity) {
            try event.validateForPersistence()
        }

        event = makeEvent(outcome: .classifiedEvidence)
        event.modelBinding.policyVersion = 0
        #expect(throws: GemmaAdvisoryAuditContractError.invalidVersionBinding) {
            try event.validateForPersistence()
        }

        event = makeEvent(outcome: .classifiedEvidence)
        event.modelBinding.promptVersion = GemmaAdvisoryAuditEvent.maximumVersion + 1
        #expect(throws: GemmaAdvisoryAuditContractError.invalidVersionBinding) {
            try event.validateForPersistence()
        }
    }

    private func makeEvent(outcome: GemmaAdvisoryAuditOutcome) -> GemmaAdvisoryAuditEvent {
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
