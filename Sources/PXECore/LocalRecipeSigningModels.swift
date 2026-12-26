import CryptoKit
import Foundation

public enum LocalRecipeSigningError: Error, Equatable, Sendable, LocalizedError {
    case invalidIdentity
    case invalidReview(String)
    case unavailable
    case locked
    case cancelled
    case identityChanged
    case capacityExceeded
    case signingFailed

    public var errorDescription: String? {
        switch self {
        case .invalidIdentity: "Choose a valid local Ed25519 recipe signing identity."
        case .invalidReview(let reason): reason
        case .unavailable: "The local recipe signing identity is unavailable. Choose it again or explicitly create another identity."
        case .locked: "Unlock or allow access to the local recipe signing identity, then try again."
        case .cancelled: "Local recipe signing was cancelled. No trust or installation was approved."
        case .identityChanged: "The selected signing identity changed. Select it again and review the current recipe."
        case .capacityExceeded: "The local signing identity store exceeds its supported limits. Review the stored identities before creating another."
        case .signingFailed: "IPXease could not sign this local recipe. Review its identity and try again."
        }
    }
}

/// Public metadata only. The private key has no model, export or wire field.
/// Selecting or serializing this identity never approves publisher trust.
public struct LocalRecipeSigningIdentity: Codable, Hashable, Sendable {
    public static let currentSchemaVersion = 1
    public static let publisherID = "org.ipxease.local.authoring"
    public let schemaVersion: Int
    public let id: UUID
    public let revision: UUID
    public let name: String
    public let createdAt: Date
    public let publicKey: Data

    public init(id: UUID, revision: UUID, name: String, createdAt: Date, publicKey: Data) {
        schemaVersion = Self.currentSchemaVersion
        self.id = id
        self.revision = revision
        self.name = name
        self.createdAt = createdAt
        self.publicKey = publicKey
    }

    public var keyID: String { "local-ed25519-" + id.uuidString.lowercased() }
    public var publicKeyFingerprintSHA256: String { Self.digest(publicKey) }

    public static func validateName(_ name: String) throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name.utf8.count <= 128,
              name.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
            throw LocalRecipeSigningError.invalidIdentity
        }
    }

    public func validate() throws {
        try Self.validateName(name)
        let zero = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
        guard schemaVersion == Self.currentSchemaVersion, id != zero, revision != zero,
              createdAt.timeIntervalSince1970.isFinite,
              publicKey.count == 32, publicKey.contains(where: { $0 != 0 }),
              (try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey)) != nil else {
            throw LocalRecipeSigningError.invalidIdentity
        }
    }

    private static func digest(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }
}

/// Fresh nonsecret action state supplied by the caller before and after the
/// physical signing call. Its reader must consult current editor/catalog/trust
/// state; replaying a cached value does not establish current authority.
public struct LocalRecipeSigningActionState: Hashable, Sendable {
    public let draftSHA256: String
    public let basePack: RecipePackVersionReference
    public let baseManifestSHA256: String
    public let activePack: RecipePackVersionReference?
    public let recipePackRevision: UInt64
    public let trustRevision: UInt64

    public init(draftSHA256: String, basePack: RecipePackVersionReference,
                baseManifestSHA256: String, activePack: RecipePackVersionReference?,
                recipePackRevision: UInt64, trustRevision: UInt64) {
        self.draftSHA256 = draftSHA256
        self.basePack = basePack
        self.baseManifestSHA256 = baseManifestSHA256
        self.activePack = activePack
        self.recipePackRevision = recipePackRevision
        self.trustRevision = trustRevision
    }

    public func validate() throws {
        guard Self.isDigest(draftSHA256), Self.isDigest(baseManifestSHA256),
              recipePackRevision <= UInt64(Int64.max), trustRevision <= UInt64(Int64.max),
              !basePack.packID.isEmpty, basePack.packID.utf8.count <= 255,
              SemanticVersion(basePack.version.description) == basePack.version else {
            throw LocalRecipeSigningError.invalidReview("The recipe signing state is invalid. Refresh it and review again.")
        }
        if let activePack {
            guard !activePack.packID.isEmpty, activePack.packID.utf8.count <= 255,
                  SemanticVersion(activePack.version.description) == activePack.version else {
                throw LocalRecipeSigningError.invalidReview("The active recipe pack changed. Refresh it and review again.")
            }
        }
    }

    static func isDigest(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy {
            (48...57).contains($0) || (97...102).contains($0)
        }
    }
}

/// An immutable UI/action review, deliberately not a trust grant, signed
/// envelope or installable file format. The eventual trust mutation must
/// compare the actual archive SHA/public fingerprint with authoritative fresh
/// catalog/trust revisions; this value alone cannot approve any publisher.
public struct LocalRecipeSigningReviewSnapshot: Hashable, Sendable {
    public let identity: LocalRecipeSigningIdentity
    public let pack: RecipePackVersionReference
    public let manifestSHA256: String
    public let predecessor: RecipePackVersionReference?
    public let actionState: LocalRecipeSigningActionState

    public init(identity: LocalRecipeSigningIdentity, pack: RecipePackVersionReference,
                manifestSHA256: String, predecessor: RecipePackVersionReference?,
                actionState: LocalRecipeSigningActionState) {
        self.identity = identity
        self.pack = pack
        self.manifestSHA256 = manifestSHA256
        self.predecessor = predecessor
        self.actionState = actionState
    }

    public func validate() throws {
        try identity.validate()
        try actionState.validate()
        guard LocalRecipePackScope.isLocal(pack.packID),
              pack.packID != LocalRecipePackScope.packPrefix, pack.packID.utf8.count <= 255,
              SemanticVersion(pack.version.description) == pack.version,
              LocalRecipeSigningActionState.isDigest(manifestSHA256) else {
            throw LocalRecipeSigningError.invalidReview("Review the exact local recipe version before signing.")
        }
        if let predecessor {
            guard predecessor.packID == pack.packID, predecessor.version < pack.version,
                  actionState.activePack == predecessor else {
                throw LocalRecipeSigningError.invalidReview("Review the exact active predecessor before signing this update.")
            }
        } else if actionState.activePack?.packID == pack.packID {
            throw LocalRecipeSigningError.invalidReview("Prepare a newer version that names the active local recipe as its predecessor.")
        }
    }
}

/// The ordinary archive carries its existing Ed25519 signature over canonical
/// manifest bytes. The companion snapshot is an action fence, not another
/// signature protocol or evidence of durable trust/installation/qualification.
public struct LocalRecipeSignedCandidate: Hashable, Sendable {
    public let archive: RecipePackArchive
    public let review: LocalRecipeSigningReviewSnapshot

    public init(archive: RecipePackArchive, review: LocalRecipeSigningReviewSnapshot) {
        self.archive = archive
        self.review = review
    }
}
