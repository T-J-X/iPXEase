import Foundation
import Testing
@testable import PXECore

@Suite("Gemma assistance wire contract")
struct GemmaAssistanceModelTests {
    private let identity = String(repeating: "a", count: 64)

    @Test("only an enabled available model permits invocation")
    func failClosedInvocationPredicate() throws {
        let enabled = GemmaAssistanceStatus(
            policy: .enabled,
            availability: .available,
            modelIdentity: identity,
            revision: 7
        )
        try enabled.validate()
        #expect(enabled.permitsModelInvocation)

        var disabled = enabled
        disabled.policy = .disabled
        #expect(!disabled.permitsModelInvocation)

        for availability in [
            GemmaModelAvailability.unavailable,
            .incompatible,
            .unknown,
        ] {
            let status = GemmaAssistanceStatus(
                policy: .enabled,
                availability: availability,
                detail: "Model assistance is not available.",
                revision: 8
            )
            try status.validate()
            #expect(!status.permitsModelInvocation)
        }
    }

    @Test("request and status round trip through their versioned Codable shapes")
    func codableRoundTrip() throws {
        let request = GemmaAssistancePolicyRequest(policy: .disabled, expectedRevision: 4)
        try request.validate()
        #expect(
            try JSONDecoder().decode(
                GemmaAssistancePolicyRequest.self,
                from: JSONEncoder().encode(request)
            ) == request
        )

        let status = GemmaAssistanceStatus(
            policy: .enabled,
            availability: .available,
            modelIdentity: identity,
            revision: 5
        )
        try status.validate()
        #expect(
            try JSONDecoder().decode(
                GemmaAssistanceStatus.self,
                from: JSONEncoder().encode(status)
            ) == status
        )
    }

    @Test("malformed or unbounded policy data is rejected")
    func malformedDataRejected() {
        #expect(throws: GemmaAssistanceContractError.self) {
            try GemmaAssistancePolicyRequest(
                schemaVersion: 2,
                policy: .enabled,
                expectedRevision: 1
            ).validate()
        }
        #expect(throws: GemmaAssistanceContractError.self) {
            try GemmaAssistancePolicyRequest(
                policy: .enabled,
                expectedRevision: 0
            ).validate()
        }
        let invalidIdentity = GemmaAssistanceStatus(
            policy: .enabled,
            availability: .available,
            modelIdentity: "not-a-digest",
            revision: 1
        )
        #expect(!invalidIdentity.permitsModelInvocation)
        #expect(throws: GemmaAssistanceContractError.self) {
            try invalidIdentity.validate()
        }
        #expect(throws: GemmaAssistanceContractError.self) {
            try GemmaAssistanceStatus(
                policy: .enabled,
                availability: .incompatible,
                detail: "unsafe\nstatus",
                revision: 1
            ).validate()
        }
        #expect(throws: GemmaAssistanceContractError.self) {
            try GemmaAssistanceStatus(
                policy: .disabled,
                availability: .unavailable,
                detail: String(repeating: "x", count: GemmaAssistanceStatus.maximumDetailBytes + 1),
                revision: 1
            ).validate()
        }
    }
}
