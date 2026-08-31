import Foundation

/// A bounded, privacy-safe record of an on-device advisory attempt.
///
/// The contract deliberately has no fields for paths, bookmarks, prompts,
/// source content, generated prose, confidence, or free-form error text.
/// Records may only be emitted after the in-process service authority has
/// observed the execution outcome; a UI preference is not an outcome.
public struct GemmaAdvisoryAuditEvent: Codable, Hashable, Sendable, Identifiable {
    public static let currentSchemaVersion = 1
    public static let maximumVersion = 1_000_000

    public var schemaVersion: Int
    public var id: UUID
    public var attemptID: UUID
    public var subject: GemmaAdvisoryAuditSubject
    public var operation: GemmaAdvisoryAuditOperation
    public var outcome: GemmaAdvisoryAuditOutcome
    public var executionDisposition: GemmaAdvisoryExecutionDisposition
    public var authorityDisposition: GemmaAdvisoryAuthorityDisposition
    public var reviewRequirement: GemmaAdvisoryReviewRequirement
    public var confirmationSource: GemmaAdvisoryConfirmationSource
    public var modelBinding: GemmaAdvisoryModelBinding

    public init(
        schemaVersion: Int = currentSchemaVersion,
        id: UUID = UUID(),
        attemptID: UUID,
        subject: GemmaAdvisoryAuditSubject,
        operation: GemmaAdvisoryAuditOperation,
        outcome: GemmaAdvisoryAuditOutcome,
        executionDisposition: GemmaAdvisoryExecutionDisposition,
        authorityDisposition: GemmaAdvisoryAuthorityDisposition,
        reviewRequirement: GemmaAdvisoryReviewRequirement,
        confirmationSource: GemmaAdvisoryConfirmationSource = .inProcessServiceAuthority,
        modelBinding: GemmaAdvisoryModelBinding = .init()
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.attemptID = attemptID
        self.subject = subject
        self.operation = operation
        self.outcome = outcome
        self.executionDisposition = executionDisposition
        self.authorityDisposition = authorityDisposition
        self.reviewRequirement = reviewRequirement
        self.confirmationSource = confirmationSource
        self.modelBinding = modelBinding
    }

    public func validateForPersistence() throws {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw GemmaAdvisoryAuditContractError.invalidSchemaVersion
        }
        guard id != PXECoreContractIdentifiers.zeroUUID,
              attemptID != PXECoreContractIdentifiers.zeroUUID else {
            throw GemmaAdvisoryAuditContractError.invalidIdentity
        }
        try subject.validateForPersistence()
        try modelBinding.validateForPersistence()

        switch (operation, subject) {
        case (.evidenceClassification, .image),
             (.evidenceClassification, .sourceObservation),
             (.sessionFailureSuggestion, .clientSession):
            break
        default:
            throw GemmaAdvisoryAuditContractError.invalidSubjectBinding
        }

        if outcome == .classifiedEvidence, operation != .evidenceClassification {
            throw GemmaAdvisoryAuditContractError.invalidOutcomeBinding
        }
        if outcome == .cacheHit, operation != .evidenceClassification {
            throw GemmaAdvisoryAuditContractError.invalidOutcomeBinding
        }

        let appliedAdvisory = outcome == .classifiedEvidence
            || outcome == .suppliedSuggestion
            || outcome == .cacheHit
        guard authorityDisposition == (appliedAdvisory ? .advisorySupplement : .deterministicEvidenceOnly) else {
            throw GemmaAdvisoryAuditContractError.invalidAuthorityDisposition
        }
        guard reviewRequirement == (appliedAdvisory ? .required : .notApplicable) else {
            throw GemmaAdvisoryAuditContractError.invalidReviewRequirement
        }

        switch outcome {
        case .classifiedEvidence, .suppliedSuggestion:
            guard executionDisposition == .modelInvoked
                    || executionDisposition == .validatedCacheUsed else {
                throw GemmaAdvisoryAuditContractError.invalidExecutionDisposition
            }
            guard modelBinding.isComplete else {
                throw GemmaAdvisoryAuditContractError.incompleteModelBinding
            }
        case .cacheHit:
            guard executionDisposition == .validatedCacheUsed else {
                throw GemmaAdvisoryAuditContractError.invalidExecutionDisposition
            }
            guard modelBinding.isComplete else {
                throw GemmaAdvisoryAuditContractError.incompleteModelBinding
            }
        case .abstained:
            guard executionDisposition == .modelInvoked else {
                throw GemmaAdvisoryAuditContractError.invalidExecutionDisposition
            }
            guard modelBinding.isComplete else {
                throw GemmaAdvisoryAuditContractError.incompleteModelBinding
            }
        case .disabled, .unavailable, .incompatible:
            guard executionDisposition == .modelNotInvoked else {
                throw GemmaAdvisoryAuditContractError.invalidExecutionDisposition
            }
        case .failedClosed:
            guard executionDisposition != .validatedCacheUsed else {
                throw GemmaAdvisoryAuditContractError.invalidExecutionDisposition
            }
        }

        guard confirmationSource == .inProcessServiceAuthority else {
            throw GemmaAdvisoryAuditContractError.invalidConfirmationSource
        }
    }
}

public enum GemmaAdvisoryAuditSubject: Codable, Hashable, Sendable {
    case image(imageID: UUID)
    case sourceObservation(sourceID: UUID, observationID: UUID)
    case clientSession(sessionID: UUID)

    public func validateForPersistence() throws {
        let identifiers: [UUID] = switch self {
        case .image(let imageID): [imageID]
        case .sourceObservation(let sourceID, let observationID): [sourceID, observationID]
        case .clientSession(let sessionID): [sessionID]
        }
        guard identifiers.allSatisfy({ $0 != PXECoreContractIdentifiers.zeroUUID }) else {
            throw GemmaAdvisoryAuditContractError.invalidIdentity
        }
    }
}

public enum GemmaAdvisoryAuditOperation: String, Codable, CaseIterable, Hashable, Sendable {
    case evidenceClassification
    case sessionFailureSuggestion
}

public enum GemmaAdvisoryAuditOutcome: String, Codable, CaseIterable, Hashable, Sendable {
    case classifiedEvidence
    case suppliedSuggestion
    case abstained
    case disabled
    case cacheHit
    case failedClosed
    case unavailable
    case incompatible
}

/// Whether inference actually ran, a validated cache was used, or the model
/// was not invoked. This prevents requested settings from masquerading as
/// authoritative execution history.
public enum GemmaAdvisoryExecutionDisposition: String, Codable, CaseIterable, Hashable, Sendable {
    case modelInvoked
    case validatedCacheUsed
    case modelNotInvoked
}

public enum GemmaAdvisoryAuthorityDisposition: String, Codable, CaseIterable, Hashable, Sendable {
    /// A bounded advisory result supplemented deterministic evidence without
    /// changing recipe, readiness, activation, or publication authority.
    case advisorySupplement
    /// No advisory result was applied; deterministic evidence remained the
    /// sole authority for the operation.
    case deterministicEvidenceOnly
}

public enum GemmaAdvisoryReviewRequirement: String, Codable, CaseIterable, Hashable, Sendable {
    case required
    case notApplicable
}

public enum GemmaAdvisoryConfirmationSource: String, Codable, CaseIterable, Hashable, Sendable {
    case inProcessServiceAuthority
}

/// Exact bounded versions and model-tree identity, when the service could
/// establish them. The complete tuple is mandatory whenever a validated
/// advisory result or an authoritative model abstention is recorded.
public struct GemmaAdvisoryModelBinding: Codable, Hashable, Sendable {
    public var modelIdentitySHA256: String?
    public var scannerSchemaVersion: Int?
    public var promptVersion: Int?
    public var policyVersion: Int?

    public init(
        modelIdentitySHA256: String? = nil,
        scannerSchemaVersion: Int? = nil,
        promptVersion: Int? = nil,
        policyVersion: Int? = nil
    ) {
        self.modelIdentitySHA256 = modelIdentitySHA256
        self.scannerSchemaVersion = scannerSchemaVersion
        self.promptVersion = promptVersion
        self.policyVersion = policyVersion
    }

    /// Captures the exact current host-policy tuple at event creation time.
    /// Historical records retain these numeric values when constants advance.
    public static func current(modelIdentitySHA256: String?) -> Self {
        Self(
            modelIdentitySHA256: modelIdentitySHA256,
            scannerSchemaVersion: GemmaEnrichmentEnvelope.currentScannerSchemaVersion,
            promptVersion: GemmaEnrichmentEnvelope.currentPromptVersion,
            policyVersion: GemmaEnrichmentEnvelope.currentPolicyVersion
        )
    }

    public var isComplete: Bool {
        modelIdentitySHA256 != nil
            && scannerSchemaVersion != nil
            && promptVersion != nil
            && policyVersion != nil
    }

    public func validateForPersistence() throws {
        if let modelIdentitySHA256 {
            guard modelIdentitySHA256.utf8.count == 64,
                  modelIdentitySHA256.unicodeScalars.allSatisfy({
                      ("0"..."9").contains($0) || ("a"..."f").contains($0)
                  }) else {
                throw GemmaAdvisoryAuditContractError.invalidModelIdentity
            }
        }
        let versions = [scannerSchemaVersion, promptVersion, policyVersion].compactMap { $0 }
        guard versions.allSatisfy({ (1...GemmaAdvisoryAuditEvent.maximumVersion).contains($0) }) else {
            throw GemmaAdvisoryAuditContractError.invalidVersionBinding
        }
    }
}

public enum GemmaAdvisoryAuditContractError: Error, LocalizedError, Equatable, Sendable {
    case invalidSchemaVersion
    case invalidIdentity
    case invalidSubjectBinding
    case invalidOutcomeBinding
    case invalidExecutionDisposition
    case invalidAuthorityDisposition
    case invalidReviewRequirement
    case invalidConfirmationSource
    case invalidModelIdentity
    case invalidVersionBinding
    case incompleteModelBinding

    public var errorDescription: String? {
        switch self {
        case .invalidSchemaVersion: "The advisory audit schema version is unsupported."
        case .invalidIdentity: "The advisory audit identity is invalid."
        case .invalidSubjectBinding: "The advisory operation is not bound to a compatible subject."
        case .invalidOutcomeBinding: "The advisory outcome is not valid for this operation."
        case .invalidExecutionDisposition: "The advisory execution disposition contradicts its outcome."
        case .invalidAuthorityDisposition: "The advisory authority disposition contradicts its outcome."
        case .invalidReviewRequirement: "The advisory review requirement contradicts its outcome."
        case .invalidConfirmationSource: "The advisory audit was not confirmed by the service authority."
        case .invalidModelIdentity: "The advisory model identity is not an exact SHA-256 digest."
        case .invalidVersionBinding: "The advisory policy or prompt version is invalid."
        case .incompleteModelBinding: "The advisory model and policy binding is incomplete."
        }
    }
}
