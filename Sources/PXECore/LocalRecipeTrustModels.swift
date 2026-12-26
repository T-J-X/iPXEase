import CryptoKit
import Foundation

public enum LocalRecipeTrustError: Error, Equatable, Sendable, LocalizedError {
    case invalidApproval
    case staleReview
    case approvalRequired
    case revoked
    case stopRequired
    case capacityExceeded

    public var errorDescription: String? {
        switch self {
        case .invalidApproval: "The local recipe approval is invalid. Review the exact signed recipe again."
        case .staleReview: "The recipe, active pack or trust choices changed. Refresh and review again."
        case .approvalRequired: "Review and explicitly trust this exact signed local recipe before using it."
        case .revoked: "Trust for this local recipe was revoked. Review it again before a new use."
        case .stopRequired: "Stop the server and finish active preparation before changing local recipe trust."
        case .capacityExceeded: "The local recipe approval history has reached its supported limit."
        }
    }
}

/// Public, exact-archive approval history. No private key, broad publisher
/// trust, boot qualification or permission to start a service is represented.
public struct LocalRecipeTrustApproval: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public let pack: RecipePackVersionReference
    public let manifestSHA256: String
    public let archiveSHA256: String
    public let publisherID: String
    public let keyID: String
    public let publicKey: Data
    public let publicKeyFingerprintSHA256: String
    public let approvedAt: Date
    public let revokedAt: Date?

    public init(id: UUID = UUID(), pack: RecipePackVersionReference,
                manifestSHA256: String, archiveSHA256: String,
                publisherID: String = LocalRecipeSigningIdentity.publisherID,
                keyID: String, publicKey: Data, approvedAt: Date,
                revokedAt: Date? = nil) {
        self.id = id
        self.pack = pack
        self.manifestSHA256 = manifestSHA256
        self.archiveSHA256 = archiveSHA256
        self.publisherID = publisherID
        self.keyID = keyID
        self.publicKey = publicKey
        self.publicKeyFingerprintSHA256 = RecipePackVerifier.sha256(publicKey)
        self.approvedAt = approvedAt
        self.revokedAt = revokedAt
    }

    public var packID: String { pack.packID }
    public var version: SemanticVersion { pack.version }
    public var isRevoked: Bool { revokedAt != nil }

    public func validate() throws {
        guard id != UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)),
              LocalRecipePackScope.isLocal(packID), packID != LocalRecipePackScope.packPrefix,
              packID.utf8.count <= 255, SemanticVersion(version.description) == version,
              version.description.utf8.count <= 255,
              publisherID == LocalRecipeSigningIdentity.publisherID,
              keyID.hasPrefix("local-ed25519-"), keyID.utf8.count <= 128,
              UUID(uuidString: String(keyID.dropFirst("local-ed25519-".count)))
                .map({ "local-ed25519-" + $0.uuidString.lowercased() == keyID }) == true,
              keyID.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }),
              Self.isDigest(manifestSHA256), Self.isDigest(archiveSHA256),
              publicKey.count == 32, publicKey.contains(where: { $0 != 0 }),
              (try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey)) != nil,
              publicKeyFingerprintSHA256 == RecipePackVerifier.sha256(publicKey),
              approvedAt.timeIntervalSince1970.isFinite,
              revokedAt.map({ $0.timeIntervalSince1970.isFinite && $0 >= approvedAt }) != false else {
            throw LocalRecipeTrustError.invalidApproval
        }
    }

    public func matches(_ archive: RecipePackArchive, manifest: RecipePackManifest) throws -> Bool {
        try validate()
        return try !isRevoked && packID == manifest.packID && version == manifest.version
            && publisherID == manifest.publisherID && keyID == archive.keyID
            && manifestSHA256 == archive.manifestSHA256
            && archiveSHA256 == LocalRecipeTrustArchiveIdentity.sha256(archive)
    }

    /// Display matching only. A backend must read current durable approvals
    /// and verify the actual immutable archive before granting new use.
    public func matches(signedCandidate: LocalRecipeSignedCandidate) throws -> Bool {
        let manifest = try RecipePackCanonicalizer.decode(signedCandidate.archive.canonicalManifest)
        return try matches(signedCandidate.archive, manifest: manifest)
            && publicKeyFingerprintSHA256 == signedCandidate.review.identity.publicKeyFingerprintSHA256
            && publicKey == signedCandidate.review.identity.publicKey
    }

    private static func isDigest(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy {
            (48...57).contains($0) || (97...102).contains($0)
        }
    }
}

public struct LocalRecipeTrustListing: Codable, Hashable, Sendable {
    public let revision: UInt64
    public let approvals: [LocalRecipeTrustApproval]

    public init(revision: UInt64 = 0, approvals: [LocalRecipeTrustApproval] = []) {
        self.revision = revision
        self.approvals = approvals
    }

    public func validate() throws {
        guard revision <= UInt64(Int64.max), approvals.count <= 1_024,
              Set(approvals.map(\.id)).count == approvals.count else {
            throw LocalRecipeTrustError.invalidApproval
        }
        for approval in approvals { try approval.validate() }
    }
}

/// In-process action only; this is not a new wire envelope or a trust grant.
/// The backend rematerializes the draft and compares authoritative revisions.
public struct LocalRecipeTrustApprovalRequest: Hashable, Sendable {
    public let signedCandidate: LocalRecipeSignedCandidate
    public let draft: CustomRecipeDraft

    public init(signedCandidate: LocalRecipeSignedCandidate, draft: CustomRecipeDraft) {
        self.signedCandidate = signedCandidate
        self.draft = draft
    }

    public var expectedTrustRevision: UInt64 { signedCandidate.review.actionState.trustRevision }
    public var expectedRecipePackRevision: UInt64 { signedCandidate.review.actionState.recipePackRevision }

    public func validate() throws {
        try draft.validate()
        try signedCandidate.review.validate()
        try RecipePackInstallRequest(archive: signedCandidate.archive, activateAfterInstall: false,
            expectedRevision: expectedRecipePackRevision).validate()
    }
}

public struct LocalRecipeTrustRevocationRequest: Codable, Hashable, Sendable {
    public let approvalID: UUID
    public let expectedTrustRevision: UInt64
    public let expectedRecipePackRevision: UInt64

    public init(approvalID: UUID, expectedTrustRevision: UInt64, expectedRecipePackRevision: UInt64) {
        self.approvalID = approvalID
        self.expectedTrustRevision = expectedTrustRevision
        self.expectedRecipePackRevision = expectedRecipePackRevision
    }

    public func validate() throws {
        guard approvalID != UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)),
              expectedTrustRevision <= UInt64(Int64.max), expectedRecipePackRevision <= UInt64(Int64.max) else {
            throw LocalRecipeTrustError.invalidApproval
        }
    }
}

public struct LocalRecipeTrustMutationResult: Codable, Hashable, Sendable {
    public let listing: LocalRecipeTrustListing

    public init(listing: LocalRecipeTrustListing) { self.listing = listing }
}

/// A new explicit approval of an unchanged installed archive. The old revoked
/// row identifies the exact bytes and public key; no signing or version update
/// is performed, and the backend reloads the immutable installed files.
public struct LocalRecipeTrustReapprovalRequest: Codable, Hashable, Sendable {
    public let approvalID: UUID
    public let expectedTrustRevision: UInt64
    public let expectedRecipePackRevision: UInt64

    public init(approvalID: UUID, expectedTrustRevision: UInt64, expectedRecipePackRevision: UInt64) {
        self.approvalID = approvalID
        self.expectedTrustRevision = expectedTrustRevision
        self.expectedRecipePackRevision = expectedRecipePackRevision
    }

    public func validate() throws {
        try LocalRecipeTrustRevocationRequest(approvalID: approvalID,
            expectedTrustRevision: expectedTrustRevision,
            expectedRecipePackRevision: expectedRecipePackRevision).validate()
    }
}

/// Stable identity of the ordinary archive, including its signature and asset
/// bytes. Asset order is immaterial; exact path identities are never rewritten.
/// This hash is an approval scope, never a second signature or trust protocol.
public enum LocalRecipeTrustArchiveIdentity {
    public static func sha256(_ archive: RecipePackArchive) throws -> String {
        try RecipePackInstallRequest(archive: archive, activateAfterInstall: false, expectedRevision: 0).validate()
        guard Set(archive.assets.map(\.relativePath)).count == archive.assets.count else {
            throw LocalRecipeTrustError.invalidApproval
        }
        var canonical = archive
        canonical.assets.sort { $0.relativePath.rawValue < $1.relativePath.rawValue }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return RecipePackVerifier.sha256(try encoder.encode(canonical))
    }
}
