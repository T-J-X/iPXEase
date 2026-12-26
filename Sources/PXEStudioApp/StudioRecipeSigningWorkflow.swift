import Foundation
import Observation
import PXECore
import PXEServiceKit

/// Native, app-owned bridges. None of these closures approves trust merely by
/// returning a review, reading an identity or preparing a signature.
@MainActor
struct StudioRecipeSigningEnvironment {
    var availability: (_ requiresOffline: Bool) -> StudioControlAvailability
    var beginOperation: (_ label: String, _ requiresOffline: Bool) throws -> UUID
    var finishOperation: (_ id: UUID, _ outcome: StudioOperationOutcome) -> Void
    var listPacks: () async throws -> RecipePackListing
    var listTrust: () async throws -> LocalRecipeTrustListing
    var approveTrust: (LocalRecipeTrustApprovalRequest) async throws -> LocalRecipeTrustMutationResult
    var revokeTrust: (LocalRecipeTrustRevocationRequest) async throws -> LocalRecipeTrustMutationResult
    var reapproveTrust: (LocalRecipeTrustReapprovalRequest) async throws -> LocalRecipeTrustMutationResult
    var install: (RecipePackInstallRequest) async throws -> RecipePackMutationResult
    var activate: (RecipePackActivationRequest) async throws -> RecipePackMutationResult
}

enum StudioRecipeSigningAction {
    case refresh
    case createIdentity(String)
    case selectIdentity(UUID, UUID)
    case prepareReview
    case sign
    case approveTrust
    case install
    case activate
    case revokeTrust(UUID)
    case reviewReapproval(UUID)
    case reapproveTrust(StudioRecipeReapprovalReview)

    var requiresOffline: Bool {
        switch self {
        case .refresh, .createIdentity, .selectIdentity, .prepareReview, .sign, .reviewReapproval: false
        case .approveTrust, .install, .activate, .revokeTrust, .reapproveTrust: true
        }
    }

    var label: String {
        switch self {
        case .refresh: "Refreshing recipe identities and approvals…"
        case .createIdentity: "Creating the selected local signing identity…"
        case .selectIdentity: "Reading the selected signing identity…"
        case .prepareReview: "Preparing the exact signing review…"
        case .sign: "Signing the reviewed recipe…"
        case .approveTrust: "Approving this exact signed recipe…"
        case .install: "Installing the approved recipe inactive…"
        case .activate: "Activating the approved recipe…"
        case .revokeTrust: "Revoking the selected recipe approval…"
        case .reviewReapproval: "Reviewing the exact installed archive for trust…"
        case .reapproveTrust: "Reapproving the reviewed installed archive…"
        }
    }
}

/// Fresh operator review of a prior exact archive. This carries no trust and
/// cannot authorize replacing/signing a version or changing its predecessor.
struct StudioRecipeReapprovalReview: Equatable, Sendable {
    let approval: LocalRecipeTrustApproval
    let recipePackRevision: UInt64
    let trustRevision: UInt64
}

/// The editor holds one control/state tree. Busy admission is retained until
/// the physical Keychain/signing or service call returns, even after Cancel.
/// Construction does not read Keychain, generate a key or contact the service.
@MainActor
@Observable
final class StudioRecipeSigningWorkflow {
    @ObservationIgnored private let session: StudioRecipeAuthoringModel
    @ObservationIgnored private let repository: any LocalRecipeSigningIdentityRepository
    @ObservationIgnored private let environment: StudioRecipeSigningEnvironment
    @ObservationIgnored private let context: RecipePackVerificationContext
    @ObservationIgnored private var ownedTask: Task<Void, Never>?
    @ObservationIgnored private var preparedCandidate: LocalRecipeCandidate?
    private var storedReview: LocalRecipeSigningReviewSnapshot?
    private var storedSignedCandidate: LocalRecipeSignedCandidate?
    private(set) var identities: [LocalRecipeSigningIdentity] = []
    private(set) var selectedIdentity: LocalRecipeSigningIdentity?
    private(set) var packs = RecipePackListing()
    private(set) var trust = LocalRecipeTrustListing()
    private(set) var isBusy = false
    private(set) var isCancelling = false
    private(set) var notice: String?
    private(set) var failure: String?
    private(set) var reapprovalReview: StudioRecipeReapprovalReview?

    init(session: StudioRecipeAuthoringModel,
         repository: any LocalRecipeSigningIdentityRepository,
         context: RecipePackVerificationContext,
         environment: StudioRecipeSigningEnvironment) {
        self.session = session
        self.repository = repository
        self.context = context
        self.environment = environment
    }

    var review: LocalRecipeSigningReviewSnapshot? {
        guard let review = storedReview, isCurrentDraft(review),
              selectedIdentity == review.identity else { return nil }
        return review
    }

    var signedCandidate: LocalRecipeSignedCandidate? {
        guard let signed = storedSignedCandidate,
              review == signed.review else { return nil }
        return signed
    }

    var archiveSHA256: String? {
        guard let signedCandidate else { return nil }
        return try? LocalRecipeTrustArchiveIdentity.sha256(signedCandidate.archive)
    }

    var exactApproval: LocalRecipeTrustApproval? {
        guard let signedCandidate else { return nil }
        return trust.approvals.first { (try? $0.matches(signedCandidate: signedCandidate)) == true }
    }

    var installedRecord: RecipePackRecord? {
        guard let signedCandidate else { return nil }
        return packs.records.first {
            $0.packID == signedCandidate.review.pack.packID
                && $0.version == signedCandidate.review.pack.version
                && $0.manifestSHA256 == signedCandidate.archive.manifestSHA256
        }
    }

    func availability(for action: StudioRecipeSigningAction) -> StudioControlAvailability {
        if isBusy { return .disabled(isCancelling ? "Cancellation is pending. Wait for the owned operation to finish." : "Wait for the current recipe operation to finish.") }
        let admission = environment.availability(action.requiresOffline)
        guard admission.isEnabled else { return admission }
        switch action {
        case .prepareReview:
            if session.candidate == nil { return .disabled("Validate the current draft first.") }
            if selectedIdentity == nil { return .disabled("List or create a local identity, then choose Use Identity.") }
        case .sign:
            if review == nil { return .disabled("Prepare and review the exact recipe and signing identity first.") }
        case .approveTrust:
            if signedCandidate == nil { return .disabled("Sign the current reviewed recipe first.") }
            if exactApproval != nil { return .disabled("This exact signed archive already has an approval. Installation is a separate action.") }
        case .install:
            if signedCandidate == nil { return .disabled("Sign the current reviewed recipe first.") }
            if exactApproval == nil { return .disabled("Review and approve this exact signed archive first.") }
            if installedRecord != nil { return .disabled("This exact recipe version is already installed. Choose Activate separately.") }
        case .activate:
            if exactApproval == nil { return .disabled("This exact signed archive needs a current approval.") }
            guard let record = installedRecord else { return .disabled("Install this approved recipe inactive first.") }
            if record.state == .active { return .disabled("This recipe is already active. Activation does not qualify its media for network boot.") }
        case .revokeTrust(let id):
            if trust.approvals.first(where: { $0.id == id && !$0.isRevoked }) == nil {
                return .disabled("Refresh approvals and select a current approval to revoke.")
            }
        case .reviewReapproval(let id):
            guard let approval = trust.approvals.first(where: { $0.id == id && $0.isRevoked }),
                  packs.records.contains(where: {
                      $0.packID == approval.packID && $0.version == approval.version
                          && $0.manifestSHA256 == approval.manifestSHA256
                  }) else {
                return .disabled("Refresh history and choose a revoked approval for an installed archive.")
            }
        case .reapproveTrust(let reviewed):
            if !trust.approvals.contains(reviewed.approval) || !reviewed.approval.isRevoked {
                return .disabled("Review the exact installed archive and current revisions again.")
            }
        case .refresh, .createIdentity, .selectIdentity: break
        }
        return admission
    }

    func start(_ action: StudioRecipeSigningAction) {
        guard ownedTask == nil, !isBusy else { return }
        ownedTask = Task { [self] in
            await perform(action)
            ownedTask = nil
        }
    }

    func cancel() {
        guard isBusy else { return }
        isCancelling = true
        ownedTask?.cancel()
        notice = "Cancelling. IPXease will wait for the owned signing or service call to return."
    }

    func approveReviewed(_ reviewed: LocalRecipeSignedCandidate) {
        guard reviewed == signedCandidate else {
            failure = LocalRecipeTrustError.staleReview.localizedDescription
            return
        }
        start(.approveTrust)
    }

    func discardReapprovalReview() { reapprovalReview = nil }

    func reapproveReviewed(_ reviewed: StudioRecipeReapprovalReview) {
        guard reviewed == reapprovalReview else {
            failure = LocalRecipeTrustError.staleReview.localizedDescription
            return
        }
        reapprovalReview = nil
        start(.reapproveTrust(reviewed))
    }

    /// Async entry point also permits synthetic environment/repository tests.
    /// A denied or stale review cannot advance to another workflow action.
    func perform(_ action: StudioRecipeSigningAction) async {
        let admission = availability(for: action)
        guard admission.isEnabled else { failure = admission.help; return }
        let operationID: UUID
        do { operationID = try environment.beginOperation(action.label, action.requiresOffline) }
        catch { failure = error.localizedDescription; return }
        isBusy = true
        isCancelling = false
        failure = nil
        notice = nil
        var outcome: StudioOperationOutcome = .succeeded
        defer {
            environment.finishOperation(operationID, outcome)
            isBusy = false
            isCancelling = false
        }
        do {
            try Task.checkCancellation()
            switch action {
            case .refresh:
                let read = try await Self.listIdentities(repository: repository)
                let listing = try await environment.listTrust()
                let packListing = try await environment.listPacks()
                try Task.checkCancellation()
                try listing.validate()
                try packListing.validate()
                identities = read
                trust = listing
                packs = packListing
                if let selectedIdentity, !read.contains(selectedIdentity) { clearSelectedIdentity() }
                notice = "Public identities and approval history refreshed. No key was created and no trust was changed."
            case .createIdentity(let name):
                let created = try await Self.createIdentity(named: name, repository: repository)
                try Task.checkCancellation()
                identities = try await Self.listIdentities(repository: repository)
                notice = "Created \(created.name). Choose Use Identity to select it. Creation does not approve any recipe."
            case .selectIdentity(let id, let revision):
                let identity = try await Self.selectIdentity(id: id, revision: revision, repository: repository)
                try Task.checkCancellation()
                selectedIdentity = identity
                invalidateReview()
                notice = "Selected \(identity.name). Validate the draft and prepare a signing review."
            case .prepareReview: try await prepareReview()
            case .sign: try await sign()
            case .approveTrust: try await approveTrust()
            case .install: try await install()
            case .activate: try await activate()
            case .revokeTrust(let id): try await revokeTrust(id)
            case .reviewReapproval(let id): try await reviewReapproval(id)
            case .reapproveTrust(let reviewed): try await reapproveTrust(reviewed)
            }
        } catch {
            outcome = .failed(error.localizedDescription)
            notice = nil
            failure = error is CancellationError
                ? "The operation was cancelled. Refresh approval and installation status before trying another action."
                : error.localizedDescription
        }
    }

    func signedArchiveData() throws -> Data {
        guard let signedCandidate else { throw LocalRecipeTrustError.staleReview }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(signedCandidate.archive)
        guard data.count <= 2 * 1_024 * 1_024 else { throw RecipePackError.archiveTooLarge }
        return data
    }

    private func prepareReview() async throws {
        guard let selectedIdentity, let validated = session.candidate else { throw LocalRecipeTrustError.staleReview }
        let draft = try session.fields.materialize()
        invalidateReview()
        let state = try await readCurrentState()
        guard state.draftSHA256 == RecipePackVerifier.sha256(try CustomRecipeDraft.encode(draft)) else {
            throw LocalRecipeTrustError.staleReview
        }
        let predecessor = state.activePack?.packID == draft.packID ? state.activePack : nil
        let candidate = try LocalRecipeAuthoringCompiler.prepare(draft, createdAt: validated.manifest.createdAt,
            context: context, supersedes: predecessor)
        let signer = LocalRecipeSigner(repository: repository, context: context)
        let review = try signer.prepareReview(draft: draft, candidate: candidate,
            identity: selectedIdentity, currentState: state)
        try Task.checkCancellation()
        preparedCandidate = candidate
        storedReview = review
        notice = "Review this manifest, predecessor and public key fingerprint. Sign is a separate action."
    }

    private func sign() async throws {
        guard let review, let candidate = preparedCandidate else { throw LocalRecipeTrustError.staleReview }
        let draft = try session.fields.materialize()
        let signer = LocalRecipeSigner(repository: repository, context: context)
        let result = try await signer.sign(review: review, draft: draft, candidate: candidate) { [self] in
            try await readCurrentState()
        }
        guard isCurrentDraft(result.review), selectedIdentity == result.review.identity else {
            throw LocalRecipeTrustError.staleReview
        }
        storedSignedCandidate = result
        notice = "Signed with \(review.identity.name). This archive has no trust approval and is not installed."
    }

    private func approveTrust() async throws {
        guard let signedCandidate else { throw LocalRecipeTrustError.staleReview }
        let current = try await readCurrentState()
        guard current == signedCandidate.review.actionState else { throw LocalRecipeTrustError.staleReview }
        try Task.checkCancellation()
        let result = try await environment.approveTrust(.init(signedCandidate: signedCandidate,
            draft: session.fields.materialize()))
        try result.listing.validate()
        trust = result.listing
        guard result.listing.approvals.contains(where: { (try? $0.matches(signedCandidate: signedCandidate)) == true }) else {
            throw LocalRecipeTrustError.approvalRequired
        }
        notice = "Approved only this exact signed archive and key. Choose Install Inactive separately."
    }

    private func install() async throws {
        guard let signedCandidate else { throw LocalRecipeTrustError.staleReview }
        let state = try await readCurrentState()
        try requireCurrentSignedContent(signedCandidate, state: state)
        guard exactApproval != nil else { throw LocalRecipeTrustError.approvalRequired }
        try Task.checkCancellation()
        let result = try await environment.install(.init(archive: signedCandidate.archive,
            activateAfterInstall: false, expectedRevision: state.recipePackRevision))
        try result.listing.validate()
        packs = result.listing
        notice = "Installed inactive. Activate is a separate action; the custom recipe remains experimental."
    }

    private func activate() async throws {
        guard let signedCandidate else { throw LocalRecipeTrustError.staleReview }
        let state = try await readCurrentState()
        try requireCurrentSignedContent(signedCandidate, state: state)
        guard exactApproval != nil, let record = installedRecord else { throw LocalRecipeTrustError.approvalRequired }
        try Task.checkCancellation()
        let result = try await environment.activate(.init(packID: record.packID,
            version: record.version, expectedRevision: state.recipePackRevision))
        try result.listing.validate()
        packs = result.listing
        notice = "Recipe activated. Media readiness, boot qualification and server Start remain separate checks. Use Settings → Recipe Packs → Roll Back to restore the recorded previous pack."
    }

    private func revokeTrust(_ id: UUID) async throws {
        let current = try await readCurrentListings()
        guard trust.approvals.contains(where: { $0.id == id && !$0.isRevoked }) else {
            throw LocalRecipeTrustError.staleReview
        }
        try Task.checkCancellation()
        let result = try await environment.revokeTrust(.init(approvalID: id,
            expectedTrustRevision: current.trust.revision, expectedRecipePackRevision: current.packs.revision))
        try result.listing.validate()
        trust = result.listing
        notice = "Approval revoked. The revoked archive cannot be used for a new activation or server publication."
    }

    private func reviewReapproval(_ id: UUID) async throws {
        reapprovalReview = nil
        let current = try await readCurrentListings()
        guard let approval = trust.approvals.first(where: { $0.id == id && $0.isRevoked }),
              packs.records.contains(where: {
                  $0.packID == approval.packID && $0.version == approval.version
                      && $0.manifestSHA256 == approval.manifestSHA256
              }) else { throw LocalRecipeTrustError.staleReview }
        reapprovalReview = .init(approval: approval, recipePackRevision: current.packs.revision,
            trustRevision: current.trust.revision)
        notice = "Review the exact installed archive and original public key. Trust Again changes no bytes, version or predecessor and performs no signing."
    }

    private func reapproveTrust(_ reviewed: StudioRecipeReapprovalReview) async throws {
        let current = try await readCurrentListings()
        guard current.packs.revision == reviewed.recipePackRevision,
              current.trust.revision == reviewed.trustRevision,
              trust.approvals.contains(reviewed.approval), reviewed.approval.isRevoked else {
            reapprovalReview = nil
            throw LocalRecipeTrustError.staleReview
        }
        try Task.checkCancellation()
        let result = try await environment.reapproveTrust(.init(approvalID: reviewed.approval.id,
            expectedTrustRevision: reviewed.trustRevision, expectedRecipePackRevision: reviewed.recipePackRevision))
        try result.listing.validate()
        trust = result.listing
        reapprovalReview = nil
        notice = "Reapproved the same installed archive and public key. No signing, replacement, activation or PXE Start occurred."
    }

    /// Re-read both domains; never replay the review's revisions. The second
    /// pack read fences a pack change during the intervening trust read. The
    /// service remains the authority for its atomic mutation admission.
    private func readCurrentState() async throws -> LocalRecipeSigningActionState {
        let current = try await readCurrentListings()
        let draft = try session.fields.materialize()
        let base = RecipePackManifest.builtInCore
        let archive = try RecipePackArchive.bundled(base)
        return LocalRecipeSigningActionState(draftSHA256: RecipePackVerifier.sha256(try CustomRecipeDraft.encode(draft)),
            basePack: .init(packID: base.packID, version: base.version), baseManifestSHA256: archive.manifestSHA256,
            activePack: current.packs.active.map { .init(packID: $0.packID, version: $0.version) },
            recipePackRevision: current.packs.revision, trustRevision: current.trust.revision)
    }

    /// Approval history actions have no dependency on an unrelated open draft.
    /// This permits revocation/reapproval even while its editable fields are invalid.
    private func readCurrentListings() async throws -> (packs: RecipePackListing, trust: LocalRecipeTrustListing) {
        let first = try await environment.listPacks()
        let listing = try await environment.listTrust()
        let last = try await environment.listPacks()
        try Task.checkCancellation()
        try first.validate()
        try last.validate()
        try listing.validate()
        guard first == last else { throw LocalRecipeTrustError.staleReview }
        packs = last
        trust = listing
        return (last, listing)
    }

    private func requireCurrentSignedContent(_ signed: LocalRecipeSignedCandidate,
                                            state: LocalRecipeSigningActionState) throws {
        let reviewed = signed.review.actionState
        guard isCurrentDraft(signed.review), selectedIdentity == signed.review.identity,
              state.draftSHA256 == reviewed.draftSHA256,
              state.basePack == reviewed.basePack, state.baseManifestSHA256 == reviewed.baseManifestSHA256,
              state.activePack == reviewed.activePack else { throw LocalRecipeTrustError.staleReview }
    }

    private func isCurrentDraft(_ review: LocalRecipeSigningReviewSnapshot) -> Bool {
        guard let draft = try? session.fields.materialize(), let bytes = try? CustomRecipeDraft.encode(draft) else { return false }
        return RecipePackVerifier.sha256(bytes) == review.actionState.draftSHA256
    }

    private func invalidateReview() {
        preparedCandidate = nil
        storedReview = nil
        storedSignedCandidate = nil
    }

    private func clearSelectedIdentity() {
        selectedIdentity = nil
        invalidateReview()
    }

    @concurrent
    private static func listIdentities(repository: any LocalRecipeSigningIdentityRepository) async throws -> [LocalRecipeSigningIdentity] {
        try Task.checkCancellation()
        let result = try repository.listIdentities()
        try Task.checkCancellation()
        return result
    }

    @concurrent
    private static func createIdentity(named name: String,
                                       repository: any LocalRecipeSigningIdentityRepository) async throws -> LocalRecipeSigningIdentity {
        try Task.checkCancellation()
        let result = try repository.createIdentity(named: name)
        try Task.checkCancellation()
        return result
    }

    @concurrent
    private static func selectIdentity(id: UUID, revision: UUID,
                                       repository: any LocalRecipeSigningIdentityRepository) async throws -> LocalRecipeSigningIdentity {
        try Task.checkCancellation()
        let result = try repository.selectIdentity(id: id, expectedRevision: revision)
        try Task.checkCancellation()
        return result
    }
}
