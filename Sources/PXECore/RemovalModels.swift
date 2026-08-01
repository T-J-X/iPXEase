import Foundation

public protocol CorrelatedServiceResponsePayload: Codable, Sendable {
    var commandID: UUID { get }
}

public enum ImageRemovalTarget: Codable, Hashable, Sendable {
    case catalogRecord
    case sourceLocation(UUID)
    case managedISOCopy
    case extractedAssets
    case userOwnedReferencedFile(UUID)
}

public enum ResolvedImageRemovalTargetKind: Codable, Hashable, Sendable {
    case catalogRecord
    case sourceLocation(UUID)
    case managedImageLocation(UUID)
    case managedISOCopy
    case extractedAssets
    case userOwnedReferencedFile(UUID)
}

public enum RemovalTargetOwnership: String, Codable, Hashable, Sendable {
    case metadata
    case pxeStudioManaged
    case userOwned
}

public struct ResolvedImageRemovalTarget: Codable, Hashable, Sendable {
    public var target: ResolvedImageRemovalTargetKind
    public var ownership: RemovalTargetOwnership
    public var exactPath: String?
    public var exists: Bool

    public init(
        target: ResolvedImageRemovalTargetKind,
        ownership: RemovalTargetOwnership,
        exactPath: String? = nil,
        exists: Bool
    ) {
        self.target = target
        self.ownership = ownership
        self.exactPath = exactPath
        self.exists = exists
    }
}

public struct ImageRemovalPreflightRequest: Codable, Hashable, Sendable {
    public var imageID: UUID
    public var targets: [ImageRemovalTarget]

    public init(imageID: UUID, targets: [ImageRemovalTarget]) {
        self.imageID = imageID
        self.targets = targets
    }
}

public struct ImageRemovalPreflight: Codable, Hashable, Sendable {
    public var imageID: UUID
    public var catalogRevision: UInt64
    public var resolvedTargets: [ResolvedImageRemovalTarget]
    public var blockers: [String]
    public var confirmationToken: UUID?
    public var expiresAt: Date?

    public init(
        imageID: UUID,
        catalogRevision: UInt64,
        resolvedTargets: [ResolvedImageRemovalTarget],
        blockers: [String],
        confirmationToken: UUID? = nil,
        expiresAt: Date? = nil
    ) {
        self.imageID = imageID
        self.catalogRevision = catalogRevision
        self.resolvedTargets = resolvedTargets
        self.blockers = blockers
        self.confirmationToken = confirmationToken
        self.expiresAt = expiresAt
    }

    public var canExecute: Bool { blockers.isEmpty && confirmationToken != nil }
}

public struct ImageRemovalPreflightResponse: CorrelatedServiceResponsePayload, Hashable {
    public var commandID: UUID
    public var preflight: ImageRemovalPreflight

    public init(commandID: UUID, preflight: ImageRemovalPreflight) {
        self.commandID = commandID
        self.preflight = preflight
    }
}

public struct ImageRemovalExecutionRequest: Codable, Hashable, Sendable {
    public var confirmationToken: UUID

    public init(confirmationToken: UUID) {
        self.confirmationToken = confirmationToken
    }
}

public struct ImageRemovalAuditResult: Codable, Hashable, Sendable {
    public var operationID: UUID
    public var imageID: UUID
    public var removedTargets: [ResolvedImageRemovalTarget]
    public var catalogRevision: UInt64
    public var cleanupPending: Bool
    public var message: String

    public init(
        operationID: UUID,
        imageID: UUID,
        removedTargets: [ResolvedImageRemovalTarget],
        catalogRevision: UInt64,
        cleanupPending: Bool,
        message: String
    ) {
        self.operationID = operationID
        self.imageID = imageID
        self.removedTargets = removedTargets
        self.catalogRevision = catalogRevision
        self.cleanupPending = cleanupPending
        self.message = message
    }
}

public struct ImageRemovalResponse: CorrelatedServiceResponsePayload, Hashable {
    public var commandID: UUID
    public var operationID: UUID
    public var catalogRevision: UInt64
    public var cleanupPending: Bool
    public var auditResult: ImageRemovalAuditResult
    public var snapshot: ServiceSnapshot?

    public init(
        commandID: UUID,
        auditResult: ImageRemovalAuditResult,
        snapshot: ServiceSnapshot? = nil
    ) {
        self.commandID = commandID
        self.operationID = auditResult.operationID
        self.catalogRevision = auditResult.catalogRevision
        self.cleanupPending = auditResult.cleanupPending
        self.auditResult = auditResult
        self.snapshot = snapshot
    }

    private enum CodingKeys: String, CodingKey {
        case commandID
        case operationID
        case catalogRevision
        case cleanupPending
        case auditResult
        case snapshot
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        commandID = try container.decode(UUID.self, forKey: .commandID)
        operationID = try container.decode(UUID.self, forKey: .operationID)
        catalogRevision = try container.decode(UInt64.self, forKey: .catalogRevision)
        cleanupPending = try container.decode(Bool.self, forKey: .cleanupPending)
        auditResult = try container.decode(ImageRemovalAuditResult.self, forKey: .auditResult)
        snapshot = try container.decodeIfPresent(ServiceSnapshot.self, forKey: .snapshot)
        guard operationID == auditResult.operationID,
              catalogRevision == auditResult.catalogRevision,
              cleanupPending == auditResult.cleanupPending else {
            throw DecodingError.dataCorruptedError(
                forKey: .auditResult,
                in: container,
                debugDescription: "The image-removal response metadata does not match its audit result."
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(commandID, forKey: .commandID)
        try container.encode(operationID, forKey: .operationID)
        try container.encode(catalogRevision, forKey: .catalogRevision)
        try container.encode(cleanupPending, forKey: .cleanupPending)
        try container.encode(auditResult, forKey: .auditResult)
        try container.encodeIfPresent(snapshot, forKey: .snapshot)
    }
}
