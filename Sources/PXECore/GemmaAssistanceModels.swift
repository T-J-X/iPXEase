import Foundation

/// The service-authoritative policy for optional on-device Gemma assistance.
/// Deterministic ISO classification and service behavior remain active for
/// both values; this policy controls model invocation only.
public enum GemmaAssistancePolicy: String, Codable, CaseIterable, Hashable, Sendable {
    case enabled
    case disabled
}

/// The validated state of the bundled on-device model payload.
public enum GemmaModelAvailability: String, Codable, CaseIterable, Hashable, Sendable {
    case available
    case unavailable
    case incompatible
    case unknown
}

public enum GemmaAssistanceContractError: Error, LocalizedError, Equatable, Sendable {
    case invalid(String)
    case revisionMismatch(expected: UInt64, actual: UInt64)
    case revisionExhausted

    public var errorDescription: String? {
        switch self {
        case .invalid(let message):
            message
        case .revisionMismatch(let expected, let actual):
            "The Gemma assistance policy revision changed (expected \(expected), actual \(actual))."
        case .revisionExhausted:
            "The Gemma assistance policy revision is exhausted. Model assistance is disabled."
        }
    }
}

/// Optimistically locked mutation request for the service-owned policy.
public struct GemmaAssistancePolicyRequest: Codable, Equatable, Hashable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var policy: GemmaAssistancePolicy
    public var expectedRevision: UInt64

    public init(
        schemaVersion: Int = currentSchemaVersion,
        policy: GemmaAssistancePolicy,
        expectedRevision: UInt64
    ) {
        self.schemaVersion = schemaVersion
        self.policy = policy
        self.expectedRevision = expectedRevision
    }

    public func validate() throws {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw GemmaAssistanceContractError.invalid(
                "The Gemma assistance request has an unsupported schema version."
            )
        }
        guard (1...UInt64(Int64.max)).contains(expectedRevision) else {
            throw GemmaAssistanceContractError.invalid(
                "The Gemma assistance request revision is invalid."
            )
        }
    }
}

/// Service-authoritative policy and payload state. App preferences are only a
/// requested value; callers must use this status before claiming that model
/// assistance is active.
public struct GemmaAssistanceStatus: Codable, Equatable, Hashable, Sendable {
    public static let currentSchemaVersion = 1
    public static let maximumDetailBytes = 512

    public var schemaVersion: Int
    public var policy: GemmaAssistancePolicy
    public var availability: GemmaModelAvailability
    public var modelIdentity: String?
    public var detail: String?
    public var revision: UInt64

    public init(
        schemaVersion: Int = currentSchemaVersion,
        policy: GemmaAssistancePolicy,
        availability: GemmaModelAvailability,
        modelIdentity: String? = nil,
        detail: String? = nil,
        revision: UInt64
    ) {
        self.schemaVersion = schemaVersion
        self.policy = policy
        self.availability = availability
        self.modelIdentity = modelIdentity
        self.detail = detail
        self.revision = revision
    }

    /// A single fail-closed predicate shared by runtime gates and UI status.
    public var permitsModelInvocation: Bool {
        schemaVersion == Self.currentSchemaVersion
            && (1...UInt64(Int64.max)).contains(revision)
            && policy == .enabled
            && availability == .available
            && detail == nil
            && modelIdentity.map(Self.isLowercaseSHA256) == true
    }

    public func validate() throws {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw GemmaAssistanceContractError.invalid(
                "The Gemma assistance status has an unsupported schema version."
            )
        }
        guard (1...UInt64(Int64.max)).contains(revision) else {
            throw GemmaAssistanceContractError.invalid(
                "The Gemma assistance status revision is invalid."
            )
        }

        switch availability {
        case .available:
            guard let modelIdentity,
                  Self.isLowercaseSHA256(modelIdentity),
                  detail == nil else {
                throw GemmaAssistanceContractError.invalid(
                    "An available Gemma model requires one lowercase SHA-256 identity and no failure detail."
                )
            }
        case .unavailable, .incompatible, .unknown:
            guard modelIdentity == nil, let detail else {
                throw GemmaAssistanceContractError.invalid(
                    "A non-available Gemma model requires bounded status detail and no model identity."
                )
            }
            try Self.validateDetail(detail)
        }
    }

    private static func isLowercaseSHA256(_ value: String) -> Bool {
        let bytes = value.utf8
        return bytes.count == 64 && bytes.allSatisfy {
            (48...57).contains($0) || (97...102).contains($0)
        }
    }

    private static func validateDetail(_ value: String) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let containsUnsafeControl = value.unicodeScalars.contains {
            CharacterSet.controlCharacters.contains($0)
        }
        guard value == trimmed,
              !value.isEmpty,
              value.utf8.count <= maximumDetailBytes,
              !containsUnsafeControl else {
            throw GemmaAssistanceContractError.invalid(
                "The Gemma assistance status detail is empty, unsafe, or too long."
            )
        }
    }
}
