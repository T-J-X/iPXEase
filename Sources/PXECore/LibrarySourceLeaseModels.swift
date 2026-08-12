import CryptoKit
import Foundation

public enum PXECoreContractIdentifiers {
    public static let zeroUUID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
}

/// A short-lived capability bound to one source observation.
///
/// The lease is not a filesystem path and is not a replacement for the
/// descriptor verifier. It binds the descriptor handoff to the catalog
/// revision, observation identity, and a bounded lifetime so a replayed or
/// delayed request cannot silently reuse an old source grant.
public struct LibrarySourceLease: Codable, Hashable, Sendable {
    public static let currentVersion = 1
    public static let maximumLifetime: TimeInterval = 5 * 60

    public var version: Int
    public var leaseID: UUID
    public var sessionID: UUID
    public var sourceID: UUID
    public var sourceRevision: UInt64
    public var observationID: UUID
    public var generation: UInt64
    public var bookmarkSHA256: String
    public var observationFingerprintSHA256: String
    public var contentSHA256: String?
    public var verifiedByteCount: Int64
    public var issuedAt: Date
    public var expiresAt: Date
    public var revokedAt: Date?

    public init(
        version: Int = Self.currentVersion,
        leaseID: UUID = UUID(),
        sessionID: UUID = UUID(),
        sourceID: UUID,
        sourceRevision: UInt64,
        observationID: UUID,
        generation: UInt64,
        bookmarkSHA256: String,
        observationFingerprintSHA256: String,
        contentSHA256: String? = nil,
        verifiedByteCount: Int64,
        issuedAt: Date = Date(),
        expiresAt: Date,
        revokedAt: Date? = nil
    ) {
        self.version = version
        self.leaseID = leaseID
        self.sessionID = sessionID
        self.sourceID = sourceID
        self.sourceRevision = sourceRevision
        self.observationID = observationID
        self.generation = generation
        self.bookmarkSHA256 = bookmarkSHA256
        self.observationFingerprintSHA256 = observationFingerprintSHA256
        self.contentSHA256 = contentSHA256
        self.verifiedByteCount = verifiedByteCount
        self.issuedAt = issuedAt
        self.expiresAt = expiresAt
        self.revokedAt = revokedAt
    }

    public static func issue(
        source: LibrarySource,
        observation: DiscoveredLibraryImage,
        bookmarkSHA256: String,
        sessionID: UUID = UUID(),
        generation: UInt64,
        issuedAt: Date = Date(),
        lifetime: TimeInterval = 120
    ) throws -> Self {
        guard lifetime > 0, lifetime <= maximumLifetime else {
            throw LibrarySourceContractError.invalid(
                "The source lease lifetime exceeds the supported bound."
            )
        }
        let contentSHA256 = observation.identity?.contentSHA256
        let lease = Self(
            sessionID: sessionID,
            sourceID: source.id,
            sourceRevision: source.revision,
            observationID: observation.id,
            generation: generation,
            bookmarkSHA256: bookmarkSHA256,
            observationFingerprintSHA256: observation.observationFingerprintSHA256,
            contentSHA256: contentSHA256,
            verifiedByteCount: observation.byteCount,
            issuedAt: issuedAt,
            expiresAt: issuedAt.addingTimeInterval(lifetime)
        )
        try lease.validate(at: issuedAt)
        return lease
    }

    /// Boundary initializer for presentation adapters that carry only the
    /// already-normalized observation identity from PXECore. It deliberately
    /// accepts no display path or reconstructed filesystem metadata.
    public static func issue(
        source: LibrarySource,
        observationID: UUID,
        observationFingerprintSHA256: String,
        contentSHA256: String?,
        verifiedByteCount: Int64,
        bookmarkSHA256: String,
        sessionID: UUID = UUID(),
        generation: UInt64,
        issuedAt: Date = Date(),
        lifetime: TimeInterval = 120
    ) throws -> Self {
        guard lifetime > 0, lifetime <= maximumLifetime else {
            throw LibrarySourceContractError.invalid(
                "The source lease lifetime exceeds the supported bound."
            )
        }
        let lease = Self(
            sessionID: sessionID,
            sourceID: source.id,
            sourceRevision: source.revision,
            observationID: observationID,
            generation: generation,
            bookmarkSHA256: bookmarkSHA256,
            observationFingerprintSHA256: observationFingerprintSHA256,
            contentSHA256: contentSHA256,
            verifiedByteCount: verifiedByteCount,
            issuedAt: issuedAt,
            expiresAt: issuedAt.addingTimeInterval(lifetime)
        )
        try lease.validate(at: issuedAt)
        return lease
    }

    public var isRevoked: Bool { revokedAt != nil }

    public func isExpired(at date: Date = Date()) -> Bool {
        date >= expiresAt
    }

    public func isActive(at date: Date = Date()) -> Bool {
        revokedAt == nil && date >= issuedAt && date < expiresAt
    }

    public func validate(at date: Date = Date()) throws {
        guard version == Self.currentVersion,
              leaseID != PXECoreContractIdentifiers.zeroUUID,
              sessionID != PXECoreContractIdentifiers.zeroUUID,
              sourceID != PXECoreContractIdentifiers.zeroUUID,
              observationID != PXECoreContractIdentifiers.zeroUUID,
              (1..<UInt64(Int64.max)).contains(sourceRevision),
              (1..<UInt64(Int64.max)).contains(generation) else {
            throw LibrarySourceContractError.invalid("The source lease identity is invalid.")
        }
        try Self.validateSHA256(bookmarkSHA256, field: "bookmark")
        try Self.validateSHA256(observationFingerprintSHA256, field: "observation")
        if let contentSHA256 {
            try Self.validateSHA256(contentSHA256, field: "content")
        }
        guard verifiedByteCount > 0,
              issuedAt.timeIntervalSinceReferenceDate.isFinite,
              expiresAt.timeIntervalSinceReferenceDate.isFinite,
              expiresAt > issuedAt,
              expiresAt.timeIntervalSince(issuedAt) <= Self.maximumLifetime,
              revokedAt?.timeIntervalSinceReferenceDate.isFinite ?? true,
              revokedAt.map({ $0 >= issuedAt && $0 <= expiresAt }) ?? true else {
            throw LibrarySourceContractError.invalid("The source lease bounds are invalid.")
        }
        guard isActive(at: date) else {
            throw LibrarySourceContractError.invalid(
                revokedAt == nil ? "The source lease has expired." : "The source lease has been revoked."
            )
        }
    }

    public func validateBinding(
        sourceID: UUID,
        sourceRevision: UInt64,
        observationID: UUID,
        bookmarkSHA256: String,
        observationFingerprintSHA256: String,
        byteCount: Int64,
        contentSHA256: String? = nil,
        at date: Date = Date()
    ) throws {
        try validate(at: date)
        guard self.sourceID == sourceID,
              self.sourceRevision == sourceRevision,
              self.observationID == observationID,
              self.bookmarkSHA256 == bookmarkSHA256,
              self.observationFingerprintSHA256 == observationFingerprintSHA256,
              verifiedByteCount == byteCount,
              self.contentSHA256 == nil || self.contentSHA256 == contentSHA256 else {
            throw LibrarySourceContractError.invalid(
                "The source lease is not bound to the verified source observation."
            )
        }
    }

    public mutating func revoke(at date: Date = Date()) throws {
        guard date.timeIntervalSinceReferenceDate.isFinite,
              date >= issuedAt,
              date <= expiresAt else {
            throw LibrarySourceContractError.invalid("The source lease revocation time is invalid.")
        }
        revokedAt = date
    }

    private static func validateSHA256(_ value: String, field: String) throws {
        guard value.utf8.count == 64,
              value.utf8.allSatisfy({ byte in
                  (byte >= 48 && byte <= 57) || (byte >= 97 && byte <= 102)
              }) else {
            throw LibrarySourceContractError.invalid(
                "The source lease \(field) is not a lowercase SHA-256 digest."
            )
        }
    }
}
