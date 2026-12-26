import CryptoKit
import Foundation
import PXECore

/// Explicit unprivileged local authoring only. Construction and review do not
/// read Keychain, create a key, approve trust, mutate a catalog or start PXE.
/// The caller owns the signing operation until this async call physically
/// finishes, including cancelled/denied Keychain access.
public struct LocalRecipeSigner: Sendable {
    public typealias CurrentStateReader = @Sendable () async throws -> LocalRecipeSigningActionState
    private let repository: any LocalRecipeSigningIdentityRepository
    private let context: RecipePackVerificationContext

    public init(repository: any LocalRecipeSigningIdentityRepository,
                context: RecipePackVerificationContext) {
        self.repository = repository
        self.context = context
    }

    /// Freeze a review from the current materialized draft, public identity and
    /// authoritative state snapshot. This has no trust or Keychain side effect.
    public func prepareReview(draft: CustomRecipeDraft, candidate: LocalRecipeCandidate,
                              identity: LocalRecipeSigningIdentity,
                              currentState: LocalRecipeSigningActionState) throws -> LocalRecipeSigningReviewSnapshot {
        try identity.validate()
        try currentState.validate()
        try validateCandidate(draft: draft, candidate: candidate, state: currentState)
        let review = LocalRecipeSigningReviewSnapshot(identity: identity,
            pack: .init(packID: candidate.manifest.packID, version: candidate.manifest.version),
            manifestSHA256: candidate.manifestSHA256, predecessor: candidate.manifest.supersedes,
            actionState: currentState)
        try review.validate()
        return review
    }

    /// The ordinary archive signature binds canonical manifest/predecessor and
    /// support-asset hashes. Review state is checked before/after the physical
    /// operation and must be checked again by the eventual separate trust action.
    /// No private key or durable trust capability is returned.
    public func sign(review: LocalRecipeSigningReviewSnapshot,
                     draft: CustomRecipeDraft, candidate: LocalRecipeCandidate,
                     currentState: @escaping CurrentStateReader) async throws -> LocalRecipeSignedCandidate {
        try Task.checkCancellation()
        try review.validate()
        let materialized = try prepareReview(draft: draft, candidate: candidate,
            identity: review.identity, currentState: review.actionState)
        guard materialized == review else { throw changedReview() }
        let before = try await currentState()
        try requireCurrent(before, review: review)
        let selected = try repository.selectIdentity(id: review.identity.id,
            expectedRevision: review.identity.revision)
        guard selected == review.identity else { throw LocalRecipeSigningError.identityChanged }
        try Task.checkCancellation()

        // This awaited operation cannot be abandoned through a timeout race.
        // Cancellation is observed after Keychain/signature work physically
        // returns, so the caller can retain its operation admission throughout.
        let signature = try await Self.signOffExecutor(repository: repository,
            manifest: candidate.canonicalManifest, identity: selected)
        try Task.checkCancellation()
        let after = try await currentState()
        try requireCurrent(after, review: review)
        // Reselect after the last suspension: editor/catalog state retrieval
        // can outlive an identity change even when those revisions are equal.
        let selectedAfter = try repository.selectIdentity(id: selected.id,
            expectedRevision: selected.revision)
        guard selectedAfter == selected else { throw LocalRecipeSigningError.identityChanged }
        try validateCandidate(draft: draft, candidate: candidate, state: after)
        try Task.checkCancellation()

        let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: selected.publicKey)
        guard signature.count == 64,
              publicKey.isValidSignature(signature, for: candidate.canonicalManifest) else {
            throw LocalRecipeSigningError.signingFailed
        }
        let archive = RecipePackArchive(canonicalManifest: candidate.canonicalManifest,
            manifestSHA256: candidate.manifestSHA256, signatureAlgorithm: .ed25519,
            keyID: selected.keyID, signature: signature, assets: candidate.assets)
        try Task.checkCancellation()
        return LocalRecipeSignedCandidate(archive: archive, review: review)
    }

    private func requireCurrent(_ state: LocalRecipeSigningActionState,
                                review: LocalRecipeSigningReviewSnapshot) throws {
        try Task.checkCancellation()
        try state.validate()
        guard state == review.actionState else { throw changedReview() }
    }

    private func validateCandidate(draft: CustomRecipeDraft, candidate: LocalRecipeCandidate,
                                   state: LocalRecipeSigningActionState) throws {
        try Task.checkCancellation()
        let base = RecipePackManifest.builtInCore
        let baseArchive = try RecipePackArchive.bundled(base)
        guard state.basePack == .init(packID: base.packID, version: base.version),
              state.baseManifestSHA256 == baseArchive.manifestSHA256,
              state.draftSHA256 == RecipePackVerifier.sha256(try CustomRecipeDraft.encode(draft)),
              candidate.manifest.publisherID == LocalRecipeSigningIdentity.publisherID else {
            throw changedReview()
        }
        let reproduced = try LocalRecipeAuthoringCompiler.prepare(draft,
            createdAt: candidate.manifest.createdAt, context: context,
            supersedes: candidate.manifest.supersedes)
        guard candidate.manifest == reproduced.manifest,
              candidate.canonicalManifest == reproduced.canonicalManifest,
              candidate.manifestSHA256 == reproduced.manifestSHA256,
              candidate.assets == reproduced.assets,
              candidate.preview == reproduced.preview,
              candidate.draftSHA256 == reproduced.draftSHA256 else {
            throw changedReview()
        }
        try Task.checkCancellation()
    }

    @concurrent
    private static func signOffExecutor(repository: any LocalRecipeSigningIdentityRepository,
                                        manifest: Data,
                                        identity: LocalRecipeSigningIdentity) async throws -> Data {
        try Task.checkCancellation()
        let signature = try repository.sign(manifest, using: identity)
        try Task.checkCancellation()
        return signature
    }

    private func changedReview() -> LocalRecipeSigningError {
        .invalidReview("The draft, bundled base, active predecessor or signing revisions changed. Refresh and review the current recipe before signing.")
    }
}
