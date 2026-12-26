import Foundation
import PXECore

/// Pure validation of one explicit operator approval. An identity or signing
/// snapshot is not authority; the caller supplies fresh database revisions.
enum LocalRecipeTrustValidation {
    static func verify(_ archive: RecipePackArchive, approval: LocalRecipeTrustApproval,
                       context: RecipePackVerificationContext, allowRevoked: Bool = false) throws -> VerifiedRecipePack {
        try approval.validate()
        let manifest = try RecipePackCanonicalizer.decode(archive.canonicalManifest)
        try LocalRecipePackScope.validate(manifest)
        guard (allowRevoked || !approval.isRevoked),
              approval.packID == manifest.packID, approval.version == manifest.version,
              approval.publisherID == manifest.publisherID,
              approval.keyID == archive.keyID, archive.signatureAlgorithm == .ed25519,
              approval.manifestSHA256 == archive.manifestSHA256,
              approval.archiveSHA256 == (try LocalRecipeTrustArchiveIdentity.sha256(archive)) else {
            throw approval.isRevoked ? LocalRecipeTrustError.revoked : LocalRecipeTrustError.approvalRequired
        }
        return try RecipePackVerifier.verify(archive,
            trustStore: .init(keys: [.init(publisherID: approval.publisherID,
                keyID: approval.keyID, rawRepresentation: approval.publicKey)]), context: context)
    }

    static func approved(_ archive: RecipePackArchive, currentTrust: LocalRecipeTrustListing,
                         context: RecipePackVerificationContext) throws -> VerifiedRecipePack {
        try currentTrust.validate()
        let manifest = try RecipePackCanonicalizer.decode(archive.canonicalManifest)
        let hash = try LocalRecipeTrustArchiveIdentity.sha256(archive)
        let exact = currentTrust.approvals.filter {
            $0.packID == manifest.packID && $0.version == manifest.version
                && $0.manifestSHA256 == archive.manifestSHA256 && $0.archiveSHA256 == hash
                && $0.keyID == archive.keyID
        }
        guard let approval = exact.first(where: { !$0.isRevoked }) else {
            throw exact.isEmpty ? LocalRecipeTrustError.approvalRequired : LocalRecipeTrustError.revoked
        }
        return try verify(archive, approval: approval, context: context)
    }

    static func reapproval(_ request: LocalRecipeTrustReapprovalRequest,
                          archive: RecipePackArchive, currentRecipePacks: RecipePackListing,
                          currentTrust: LocalRecipeTrustListing,
                          context: RecipePackVerificationContext, approvedAt: Date) throws -> LocalRecipeTrustApproval {
        try request.validate()
        try currentRecipePacks.validate()
        try currentTrust.validate()
        guard request.expectedTrustRevision == currentTrust.revision,
              request.expectedRecipePackRevision == currentRecipePacks.revision else {
            throw LocalRecipeTrustError.staleReview
        }
        guard let old = currentTrust.approvals.first(where: { $0.id == request.approvalID }), old.isRevoked,
              let record = currentRecipePacks.records.first(where: {
                  $0.packID == old.packID && $0.version == old.version
              }), record.manifestSHA256 == old.manifestSHA256,
              record.publisherID == old.publisherID, record.keyID == old.keyID,
              record.signatureAlgorithm == .ed25519,
              approvedAt.timeIntervalSince1970.isFinite,
              approvedAt >= (old.revokedAt ?? old.approvedAt) else {
            throw LocalRecipeTrustError.invalidApproval
        }
        _ = try verify(archive, approval: old, context: context, allowRevoked: true)
        try Task.checkCancellation()
        return LocalRecipeTrustApproval(pack: old.pack, manifestSHA256: old.manifestSHA256,
            archiveSHA256: old.archiveSHA256, publisherID: old.publisherID,
            keyID: old.keyID, publicKey: old.publicKey, approvedAt: approvedAt)
    }

    static func approval(
        for request: LocalRecipeTrustApprovalRequest,
        currentRecipePacks: RecipePackListing,
        currentTrust: LocalRecipeTrustListing,
        context: RecipePackVerificationContext,
        approvedAt: Date
    ) throws -> LocalRecipeTrustApproval {
        try Task.checkCancellation()
        try request.validate()
        try currentRecipePacks.validate()
        try currentTrust.validate()
        let signed = request.signedCandidate
        let review = signed.review
        let state = review.actionState
        let core = RecipePackManifest.builtInCore
        let base = try RecipePackArchive.bundled(core)
        let active = currentRecipePacks.active.map { RecipePackVersionReference(packID: $0.packID, version: $0.version) }
        guard state.recipePackRevision == currentRecipePacks.revision,
              state.trustRevision == currentTrust.revision,
              state.activePack == active,
              state.basePack == RecipePackVersionReference(packID: core.packID, version: core.version),
              state.baseManifestSHA256 == base.manifestSHA256,
              state.draftSHA256 == RecipePackVerifier.sha256(try CustomRecipeDraft.encode(request.draft)) else {
            throw LocalRecipeTrustError.staleReview
        }
        let manifest = try RecipePackCanonicalizer.decode(signed.archive.canonicalManifest)
        let candidate = try LocalRecipeAuthoringCompiler.prepare(request.draft,
            createdAt: manifest.createdAt, context: context, supersedes: manifest.supersedes)
        guard review.pack == RecipePackVersionReference(packID: manifest.packID, version: manifest.version),
              review.predecessor == manifest.supersedes,
              review.manifestSHA256 == candidate.manifestSHA256,
              signed.archive.canonicalManifest == candidate.canonicalManifest,
              signed.archive.manifestSHA256 == candidate.manifestSHA256,
              signed.archive.assets == candidate.assets,
              signed.archive.signatureAlgorithm == .ed25519,
              signed.archive.keyID == review.identity.keyID else {
            throw LocalRecipeTrustError.staleReview
        }
        let verified = try RecipePackVerifier.verify(signed.archive,
            trustStore: .init(keys: [.init(publisherID: LocalRecipeSigningIdentity.publisherID,
                keyID: review.identity.keyID, rawRepresentation: review.identity.publicKey)]),
            context: context)
        guard verified.manifest == candidate.manifest else { throw LocalRecipeTrustError.invalidApproval }
        try Task.checkCancellation()
        let result = LocalRecipeTrustApproval(pack: review.pack,
            manifestSHA256: candidate.manifestSHA256,
            archiveSHA256: try LocalRecipeTrustArchiveIdentity.sha256(signed.archive),
            keyID: review.identity.keyID, publicKey: review.identity.publicKey, approvedAt: approvedAt)
        try result.validate()
        return result
    }
}
