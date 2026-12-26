import Foundation
import Testing
@testable import PXECore

@Suite("Gemma image identification advisory contract")
struct GemmaImageIdentificationModelsTests {
    private let imageID = UUID(uuidString: "E25D6408-8100-4ADB-A029-09813C549DB0")!
    private let imageDigest = String(repeating: "b", count: 64)
    private let modelDigest = String(repeating: "a", count: 64)

    @Test("wire requests preserve the exact selected catalog identity without path authority")
    func requestPreservesSelectedIdentity() throws {
        let request = makeRequest()
        try request.validate()
        let encoded = try JSONEncoder().encode(request)
        let object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let decoded = try JSONDecoder().decode(GemmaImageIdentificationRequest.self, from: encoded)

        try decoded.validate()
        #expect(decoded.imageID == imageID)
        #expect(decoded.expectedCatalogRevision == 7)
        #expect(decoded.expectedSHA256 == imageDigest)
        #expect(decoded.expectedByteCount == 4_096)
        #expect(Set(object.keys) == [
            "imageID", "expectedCatalogRevision", "expectedSHA256", "expectedByteCount",
        ])
    }

    @Test("a zero image identifier cannot authorize an advisory read")
    func zeroImageIdentityRejected() throws {
        let request = GemmaImageIdentificationRequest(
            imageID: UUID(uuidString: "00000000-0000-0000-0000-000000000000")!,
            expectedCatalogRevision: 7, expectedSHA256: imageDigest, expectedByteCount: 4_096
        )
        let decoded = try roundTrip(request)
        #expect(throws: GemmaAssistanceContractError.self) { try decoded.validate() }
    }

    @Test("unversioned and nonpersistable catalog revisions are rejected", arguments: [
        UInt64(0), UInt64(Int64.max), UInt64.max,
    ])
    func invalidCatalogRevisionRejected(_ revision: UInt64) throws {
        let decoded = try roundTrip(makeRequest(revision: revision))
        #expect(throws: GemmaAssistanceContractError.self) { try decoded.validate() }
    }

    @Test("nonpositive selected-image sizes are rejected", arguments: [Int64(0), Int64(-1)])
    func invalidByteCountRejected(_ byteCount: Int64) throws {
        let decoded = try roundTrip(makeRequest(byteCount: byteCount))
        #expect(throws: GemmaAssistanceContractError.self) { try decoded.validate() }
    }

    @Test("selected-image digests require exact lowercase ASCII SHA-256", arguments: [
        String(repeating: "B", count: 64),
        String(repeating: "b", count: 63),
        String(repeating: "b", count: 65),
        String(repeating: "g", count: 64),
        String(repeating: "b", count: 63) + "é",
    ])
    func malformedImageDigestRejected(_ digest: String) throws {
        let decoded = try roundTrip(makeRequest(digest: digest))
        #expect(throws: GemmaAssistanceContractError.self) { try decoded.validate() }
    }

    @Test("fresh and cached assessments remain bound review-only suggestions", arguments: [
        (true, false), (false, true),
    ])
    func validAssessment(modelWasInvoked: Bool, usedValidatedCache: Bool) throws {
        let request = makeRequest()
        let result = GemmaImageIdentificationResult(
            request: request, disposition: .assessment, assessment: makeAssessment(),
            modelWasInvoked: modelWasInvoked, usedValidatedCache: usedValidatedCache,
            policyRevision: 11
        )
        let decoded = try roundTrip(result)
        try decoded.validate()
        let assessment = try #require(decoded.assessment)

        #expect(decoded.request == request)
        #expect(decoded.policyRevision == 11)
        #expect(assessment.suggestedFamily == .ubuntu)
        #expect(assessment.requiresUserReview)
        #expect(assessment.filledFields.isEmpty)
        #expect(assessment.modelIdentity == modelDigest)
        #expect(decoded.modelWasInvoked == modelWasInvoked)
        #expect(decoded.usedValidatedCache == usedValidatedCache)
    }

    @Test("an assessment cannot waive review or claim it changed catalog fields")
    func forgedAssessmentAuthorityRejected() throws {
        var noReview = makeAssessment()
        noReview.requiresUserReview = false
        let reviewResult = try roundTrip(makeAssessmentResult(assessment: noReview))
        #expect(throws: GemmaAssistanceContractError.self) { try reviewResult.validate() }

        var autoApplied = makeAssessment()
        autoApplied.filledFields = ["family", "firmware"]
        let appliedResult = try roundTrip(makeAssessmentResult(assessment: autoApplied))
        #expect(throws: GemmaAssistanceContractError.self) { try appliedResult.validate() }
    }

    @Test("nonfinite or out-of-range confidence cannot become a visible assessment", arguments: [
        Double.nan, Double.infinity, -Double.infinity,
        -Double.leastNonzeroMagnitude, Double(1).nextUp,
    ])
    func invalidConfidenceRejected(_ confidence: Double) throws {
        var assessment = makeAssessment()
        assessment.confidence = confidence
        let decoded = try roundTrip(makeAssessmentResult(assessment: assessment))
        #expect(throws: GemmaAssistanceContractError.self) { try decoded.validate() }
    }

    @Test("assessments require full model identity rather than legacy display prefixes", arguments: [
        String(repeating: "A", count: 64),
        String(repeating: "a", count: 12),
        String(repeating: "g", count: 64),
    ])
    func invalidModelIdentityRejected(_ identity: String) throws {
        var assessment = makeAssessment()
        assessment.modelIdentity = identity
        let decoded = try roundTrip(makeAssessmentResult(assessment: assessment))
        #expect(throws: GemmaAssistanceContractError.self) { try decoded.validate() }
    }

    @Test("assessments require both the review payload and its model and policy bindings")
    func incompleteAssessmentRejected() throws {
        let missingAssessment = try roundTrip(makeAssessmentResult(assessment: nil))
        #expect(throws: GemmaAssistanceContractError.self) { try missingAssessment.validate() }

        var assessment = makeAssessment()
        assessment.modelIdentity = nil
        let missingModel = try roundTrip(makeAssessmentResult(assessment: assessment))
        #expect(throws: GemmaAssistanceContractError.self) { try missingModel.validate() }

        let missingPolicy = try roundTrip(makeAssessmentResult(policyRevision: nil))
        #expect(throws: GemmaAssistanceContractError.self) { try missingPolicy.validate() }
    }

    @Test("a result cannot claim both fresh inference and a cache hit or neither", arguments: [
        (true, true), (false, false),
    ])
    func contradictoryAssessmentExecutionRejected(modelWasInvoked: Bool, usedValidatedCache: Bool) throws {
        let decoded = try roundTrip(makeAssessmentResult(
            modelWasInvoked: modelWasInvoked, usedValidatedCache: usedValidatedCache
        ))
        #expect(throws: GemmaAssistanceContractError.self) { try decoded.validate() }
    }

    @Test("optional policy revisions cannot contain zero or nonpersistable values", arguments: [
        UInt64(0), UInt64.max,
    ])
    func invalidPolicyRevisionRejected(_ revision: UInt64) throws {
        let decoded = try roundTrip(GemmaImageIdentificationResult(
            request: makeRequest(), disposition: .off, policyRevision: revision
        ))
        #expect(throws: GemmaAssistanceContractError.self) { try decoded.validate() }
    }

    @Test("abstention records actual model use without inventing a suggestion")
    func abstentionRequiresInvocationBinding() throws {
        let valid = try roundTrip(GemmaImageIdentificationResult(
            request: makeRequest(), disposition: .abstained,
            modelWasInvoked: true, policyRevision: 11
        ))
        try valid.validate()
        #expect(valid.assessment == nil)
        #expect(!valid.usedValidatedCache)

        let neverInvoked = try roundTrip(GemmaImageIdentificationResult(
            request: makeRequest(), disposition: .abstained, policyRevision: 11
        ))
        #expect(throws: GemmaAssistanceContractError.self) { try neverInvoked.validate() }

        let missingPolicy = try roundTrip(GemmaImageIdentificationResult(
            request: makeRequest(), disposition: .abstained, modelWasInvoked: true
        ))
        #expect(throws: GemmaAssistanceContractError.self) { try missingPolicy.validate() }
    }

    @Test("nonexecution outcomes cannot claim inference", arguments: [
        GemmaImageIdentificationDisposition.off, .unavailable, .incompatible, .busy,
    ])
    func nonexecutionOutcomesRejectInvocation(_ disposition: GemmaImageIdentificationDisposition) throws {
        let valid = try roundTrip(GemmaImageIdentificationResult(request: makeRequest(), disposition: disposition))
        try valid.validate()

        let forged = try roundTrip(GemmaImageIdentificationResult(
            request: makeRequest(), disposition: disposition,
            modelWasInvoked: true, policyRevision: 11
        ))
        #expect(throws: GemmaAssistanceContractError.self) { try forged.validate() }
    }

    @Test("nonassessment outcomes cannot smuggle review payloads", arguments: [
        (GemmaImageIdentificationDisposition.abstained, true),
        (.off, false), (.unavailable, false), (.incompatible, false),
        (.busy, false), (.failed, true), (.cancelled, true),
    ])
    func nonassessmentOutcomesRejectPayload(
        disposition: GemmaImageIdentificationDisposition, modelWasInvoked: Bool
    ) throws {
        let forgedPayload = try roundTrip(GemmaImageIdentificationResult(
            request: makeRequest(), disposition: disposition, assessment: makeAssessment(),
            modelWasInvoked: modelWasInvoked, policyRevision: 11
        ))
        #expect(throws: GemmaAssistanceContractError.self) { try forgedPayload.validate() }
    }

    @Test("nonexecution and interrupted outcomes cannot claim a cached assessment", arguments: [
        GemmaImageIdentificationDisposition.off, .unavailable, .incompatible,
        .busy, .failed, .cancelled,
    ])
    func nonassessmentOutcomesRejectCache(_ disposition: GemmaImageIdentificationDisposition) throws {
        let forgedCache = try roundTrip(GemmaImageIdentificationResult(
            request: makeRequest(), disposition: disposition,
            usedValidatedCache: true, policyRevision: 11
        ))
        #expect(throws: GemmaAssistanceContractError.self) { try forgedCache.validate() }
    }

    @Test("failed or cancelled work can honestly record invocation without returning advice", arguments: [
        GemmaImageIdentificationDisposition.failed, .cancelled,
    ], [false, true])
    func interruptedOutcome(disposition: GemmaImageIdentificationDisposition, modelWasInvoked: Bool) throws {
        let decoded = try roundTrip(GemmaImageIdentificationResult(
            request: makeRequest(), disposition: disposition,
            modelWasInvoked: modelWasInvoked, policyRevision: 11
        ))
        try decoded.validate()
        #expect(decoded.assessment == nil)
        #expect(!decoded.usedValidatedCache)
        #expect(decoded.modelWasInvoked == modelWasInvoked)
    }

    @Test("result validation also rejects an invalid nested selected-image identity")
    func invalidNestedRequestRejected() throws {
        let decoded = try roundTrip(GemmaImageIdentificationResult(
            request: makeRequest(revision: 0), disposition: .assessment,
            assessment: makeAssessment(), modelWasInvoked: true, policyRevision: 11
        ))
        #expect(throws: GemmaAssistanceContractError.self) { try decoded.validate() }
    }

    private func makeRequest(
        revision: UInt64 = 7, digest: String? = nil, byteCount: Int64 = 4_096
    ) -> GemmaImageIdentificationRequest {
        GemmaImageIdentificationRequest(
            imageID: imageID, expectedCatalogRevision: revision,
            expectedSHA256: digest ?? imageDigest, expectedByteCount: byteCount
        )
    }

    private func makeAssessment() -> GemmaAssessmentSummary {
        GemmaAssessmentSummary(suggestedFamily: .ubuntu, confidence: 0.82, modelIdentity: modelDigest)
    }

    private func makeAssessmentResult(
        assessment: GemmaAssessmentSummary? = GemmaAssessmentSummary(
            suggestedFamily: .ubuntu, confidence: 0.82, modelIdentity: String(repeating: "a", count: 64)
        ),
        modelWasInvoked: Bool = true, usedValidatedCache: Bool = false,
        policyRevision: UInt64? = 11
    ) -> GemmaImageIdentificationResult {
        GemmaImageIdentificationResult(
            request: makeRequest(), disposition: .assessment, assessment: assessment,
            modelWasInvoked: modelWasInvoked, usedValidatedCache: usedValidatedCache,
            policyRevision: policyRevision
        )
    }

    private func roundTrip<Value: Codable>(_ value: Value) throws -> Value {
        let encoder = JSONEncoder()
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
            positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN"
        )
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN"
        )
        return try decoder.decode(Value.self, from: encoder.encode(value))
    }
}
