import Foundation

/// An explicit, read-only advisory request bound to a selected catalog image.
/// Paths, bookmarks and parser evidence are resolved by the service.
public struct GemmaImageIdentificationRequest: Codable, Equatable, Sendable {
    public let imageID: UUID
    public let expectedCatalogRevision: UInt64
    public let expectedSHA256: String
    public let expectedByteCount: Int64

    public init(imageID: UUID, expectedCatalogRevision: UInt64,
                expectedSHA256: String, expectedByteCount: Int64) {
        self.imageID = imageID
        self.expectedCatalogRevision = expectedCatalogRevision
        self.expectedSHA256 = expectedSHA256
        self.expectedByteCount = expectedByteCount
    }

    public func validate() throws {
        guard imageID != UUID(uuidString: "00000000-0000-0000-0000-000000000000"),
              (1..<UInt64(Int64.max)).contains(expectedCatalogRevision),
              expectedByteCount > 0, Self.isSHA256(expectedSHA256) else {
            throw GemmaAssistanceContractError.invalid("The selected image identity is incomplete. Verify the image and try again.")
        }
    }

    static func isSHA256(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy {
            (48...57).contains($0) || (97...102).contains($0)
        }
    }
}

public enum GemmaImageIdentificationDisposition: String, Codable, Sendable {
    case assessment, abstained, off, unavailable, incompatible, busy, failed, cancelled
}

/// A transient review result. It never grants image or profile authority.
public struct GemmaImageIdentificationResult: Codable, Equatable, Sendable {
    public let request: GemmaImageIdentificationRequest
    public let disposition: GemmaImageIdentificationDisposition
    public let assessment: GemmaAssessmentSummary?
    public let modelWasInvoked: Bool
    public let usedValidatedCache: Bool
    public let policyRevision: UInt64?

    public init(request: GemmaImageIdentificationRequest,
                disposition: GemmaImageIdentificationDisposition,
                assessment: GemmaAssessmentSummary? = nil,
                modelWasInvoked: Bool = false, usedValidatedCache: Bool = false,
                policyRevision: UInt64? = nil) {
        self.request = request
        self.disposition = disposition
        self.assessment = assessment
        self.modelWasInvoked = modelWasInvoked
        self.usedValidatedCache = usedValidatedCache
        self.policyRevision = policyRevision
    }

    public func validate() throws {
        try request.validate()
        guard policyRevision.map({ (1...UInt64(Int64.max)).contains($0) }) ?? true,
              !(modelWasInvoked && usedValidatedCache) else {
            throw GemmaAssistanceContractError.invalid("The image recognition execution result is inconsistent.")
        }
        if disposition == .assessment {
            guard let assessment, assessment.requiresUserReview,
                  assessment.filledFields.isEmpty, assessment.confidence.isFinite,
                  (0...1).contains(assessment.confidence), policyRevision != nil,
                  assessment.modelIdentity.map(GemmaImageIdentificationRequest.isSHA256) == true,
                  modelWasInvoked || usedValidatedCache else {
                throw GemmaAssistanceContractError.invalid("The image recognition assessment lacks its review or model binding.")
            }
        } else {
            guard assessment == nil, !usedValidatedCache,
                  disposition != .abstained || (modelWasInvoked && policyRevision != nil),
                  ![.off, .unavailable, .incompatible, .busy].contains(disposition) || !modelWasInvoked else {
                throw GemmaAssistanceContractError.invalid("The image recognition outcome contains unsupported suggestions or execution claims.")
            }
        }
    }
}
