import Foundation

public enum ImageRemovalTarget: Codable, Hashable, Sendable {
    case catalogRecord
    case sourceLocation(UUID)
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
    public var target: ImageRemovalTarget
    public var ownership: RemovalTargetOwnership
    public var exactPath: String?
    public var exists: Bool

    public init(
        target: ImageRemovalTarget,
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
