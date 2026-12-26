import CryptoKit
import Foundation
import PXECore
import Synchronization
import Testing
@testable import PXEServiceKit

@Suite("Unprivileged local recipe signing action fences")
struct LocalRecipeSignerTests {
    @Test("Construction and review never create or read a private key or grant trust")
    func reviewIsPure() throws {
        let fixture = try SigningFixture.make()
        #expect(fixture.repository.calls == .init())
        try fixture.review.validate()
        #expect(fixture.review.manifestSHA256 == fixture.candidate.manifestSHA256)
        #expect(fixture.review.identity.publicKeyFingerprintSHA256 == fixture.repository.identity.publicKeyFingerprintSHA256)
        #expect(fixture.repository.calls == .init())
    }

    @Test("The returned archive signs exact canonical bytes and is still untrusted in the production empty store")
    func canonicalSignatureWithoutTrustGrant() async throws {
        let fixture = try SigningFixture.make()
        let reads = Mutex(0)
        let result = try await fixture.signer.sign(review: fixture.review, draft: fixture.draft,
            candidate: fixture.candidate, currentState: {
                reads.withLock { $0 += 1 }
                return fixture.state
            })
        #expect(reads.withLock { $0 } == 2)
        #expect(result.review == fixture.review)
        #expect(result.archive.canonicalManifest == fixture.candidate.canonicalManifest)
        #expect(result.archive.manifestSHA256 == fixture.candidate.manifestSHA256)
        #expect(result.archive.signatureAlgorithm == .ed25519)
        #expect(result.archive.keyID == fixture.review.identity.keyID)
        #expect(result.archive.assets == fixture.candidate.assets)
        let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: result.review.identity.publicKey)
        #expect(publicKey.isValidSignature(result.archive.signature, for: fixture.candidate.canonicalManifest))
        #expect(!publicKey.isValidSignature(result.archive.signature, for: Data(result.archive.manifestSHA256.utf8)))
        #expect(throws: RecipePackError.untrustedKey(fixture.review.identity.keyID)) {
            try RecipePackVerifier.verify(result.archive, trustStore: .init(), context: fixture.context)
        }
        // Explicit fixture pin only validates the returned crypto/asset bytes;
        // it is not a production owner approval or installation.
        let verified = try RecipePackVerifier.verify(result.archive,
            trustStore: .init(keys: [.init(publisherID: LocalRecipeSigningIdentity.publisherID,
                keyID: result.archive.keyID, rawRepresentation: result.review.identity.publicKey)]),
            context: fixture.context)
        #expect(verified.manifest == fixture.candidate.manifest)
        #expect(verified.manifest.recipes.last?.readinessTier == .experimental)
        #expect(fixture.repository.calls.signs == 1 && fixture.repository.calls.creates == 0)
    }

    @Test("An exact update predecessor is signed and fenced against the active pack")
    func reviewedUpdate() async throws {
        let fixture = try SigningFixture.make(update: true)
        let result = try await fixture.signer.sign(review: fixture.review, draft: fixture.draft,
            candidate: fixture.candidate, currentState: { fixture.state })
        let manifest = try RecipePackCanonicalizer.decode(result.archive.canonicalManifest)
        #expect(manifest.supersedes == fixture.state.activePack)
        #expect(result.review.predecessor == manifest.supersedes)
    }

    @Test("A stale draft or substituted candidate refuses before repository signing")
    func staleMaterializedDraft() async throws {
        let fixture = try SigningFixture.make()
        var changed = fixture.draft
        changed.kernelPath = try ManagedRelativePath("changed/vmlinuz")
        await #expect(throws: (any Error).self) {
            try await fixture.signer.sign(review: fixture.review, draft: changed,
                candidate: fixture.candidate, currentState: { fixture.state })
        }
        #expect(fixture.repository.calls.signs == 0 && fixture.repository.calls.selections == 0)
    }

    @Test("Fresh draft/base/predecessor/catalog/trust changes reject before or after the owned signing call",
          arguments: SigningStateChange.allCases, [false, true])
    private func currentStateFences(change: SigningStateChange, afterSigning: Bool) async throws {
        let fixture = try SigningFixture.make()
        let reads = Mutex(0)
        await #expect(throws: LocalRecipeSigningError.self) {
            try await fixture.signer.sign(review: fixture.review, draft: fixture.draft,
                candidate: fixture.candidate, currentState: {
                    let count = reads.withLock { value in value += 1; return value }
                    return !afterSigning || count > 1 ? changedSigningState(fixture.state, change: change) : fixture.state
                })
        }
        #expect(fixture.repository.calls.signs == (afterSigning ? 1 : 0))
    }

    @Test("Identity replacement during the physical call cannot expose a signed candidate")
    func identityFence() async throws {
        let fixture = try SigningFixture.make()
        fixture.repository.onSign = { fixture.repository.replaceIdentityRevision() }
        await #expect(throws: LocalRecipeSigningError.identityChanged) {
            try await fixture.signer.sign(review: fixture.review, draft: fixture.draft,
                candidate: fixture.candidate, currentState: { fixture.state })
        }
        #expect(fixture.repository.calls.signs == 1)
    }

    @Test("Identity changes during the final current-state suspension are fenced after that read")
    func identityChangesDuringFinalStateRead() async throws {
        let fixture = try SigningFixture.make()
        let reads = Mutex(0)
        await #expect(throws: LocalRecipeSigningError.identityChanged) {
            try await fixture.signer.sign(review: fixture.review, draft: fixture.draft,
                candidate: fixture.candidate, currentState: {
                    let count = reads.withLock { value in value += 1; return value }
                    if count == 2 { fixture.repository.replaceIdentityRevision() }
                    return fixture.state
                })
        }
        #expect(fixture.repository.calls.signs == 1)
    }

    @Test("A wrong signature remains a signing failure instead of a trusted archive")
    func invalidSignature() async throws {
        let fixture = try SigningFixture.make()
        fixture.repository.corruptSignature = true
        await #expect(throws: LocalRecipeSigningError.signingFailed) {
            try await fixture.signer.sign(review: fixture.review, draft: fixture.draft,
                candidate: fixture.candidate, currentState: { fixture.state })
        }
    }

    @Test("Cancellation keeps the signing task alive until its synchronous worker returns")
    func cancellationRetainsOwnedWork() async throws {
        let gate = SigningWorkerGate()
        let fixture = try SigningFixture.make()
        fixture.repository.onSign = { try gate.waitForRelease() }
        let completed = Mutex(false)
        let task = Task {
            defer { completed.withLock { $0 = true } }
            return try await fixture.signer.sign(review: fixture.review, draft: fixture.draft,
                candidate: fixture.candidate, currentState: { fixture.state })
        }
        defer { task.cancel(); gate.release() }
        try await waitForSigningCondition { gate.entered }
        task.cancel()
        try await Task.sleep(for: .milliseconds(20))
        #expect(!completed.withLock { $0 })
        gate.release()
        let result = await task.result
        switch result {
        case .failure(let error): #expect(error is CancellationError)
        case .success: Issue.record("Cancelled signing exposed a signed candidate.")
        }
        #expect(completed.withLock { $0 })
    }
}

private enum SigningStateChange: CaseIterable, Sendable {
    case draft, baseDigest, baseVersion, activePredecessor, catalogRevision, trustRevision
}

private func changedSigningState(_ state: LocalRecipeSigningActionState,
                                 change: SigningStateChange) -> LocalRecipeSigningActionState {
    .init(draftSHA256: change == .draft ? String(repeating: "a", count: 64) : state.draftSHA256,
        basePack: change == .baseVersion ? .init(packID: state.basePack.packID, version: SemanticVersion("9.0.0")!) : state.basePack,
        baseManifestSHA256: change == .baseDigest ? String(repeating: "b", count: 64) : state.baseManifestSHA256,
        activePack: change == .activePredecessor ? .init(packID: "org.ipxease.local.other", version: SemanticVersion("1.0.0")!) : state.activePack,
        recipePackRevision: state.recipePackRevision + (change == .catalogRevision ? 1 : 0),
        trustRevision: state.trustRevision + (change == .trustRevision ? 1 : 0))
}

private struct SigningFixture: Sendable {
    let repository: SigningRepositoryFixture
    let signer: LocalRecipeSigner
    let context: RecipePackVerificationContext
    let draft: CustomRecipeDraft
    let candidate: LocalRecipeCandidate
    let state: LocalRecipeSigningActionState
    let review: LocalRecipeSigningReviewSnapshot

    static func make(update: Bool = false) throws -> Self {
        let repository = try SigningRepositoryFixture()
        let context = RecipePackVerificationContext(appVersion: SemanticVersion("0.1.0")!)
        let signer = LocalRecipeSigner(repository: repository, context: context)
        let draft = CustomRecipeDraft(packSlug: "signer-fixture", version: SemanticVersion(update ? "1.1.0" : "1.0.0")!,
            menuTitle: "Local signer fixture", family: .debian, firmware: [.uefiX64],
            exactVolumeLabel: "LOCAL_SIGNER_FIXTURE", exactRelease: "local-2026.10",
            kernelPath: try ManagedRelativePath("local/vmlinuz"), initrdPaths: [try ManagedRelativePath("local/initrd.img")],
            options: [.dhcp], isoSourceArgument: .url, releaseNotes: "Synthetic signing action fixture.")
        let predecessor = update ? RecipePackVersionReference(packID: draft.packID, version: SemanticVersion("1.0.0")!) : nil
        let candidate = try LocalRecipeAuthoringCompiler.prepare(draft,
            createdAt: Date(timeIntervalSince1970: 1_800_000_000), context: context, supersedes: predecessor)
        let base = RecipePackManifest.builtInCore
        let baseArchive = try RecipePackArchive.bundled(base)
        let state = LocalRecipeSigningActionState(draftSHA256: candidate.draftSHA256,
            basePack: .init(packID: base.packID, version: base.version), baseManifestSHA256: baseArchive.manifestSHA256,
            activePack: predecessor, recipePackRevision: 4, trustRevision: 2)
        let review = try signer.prepareReview(draft: draft, candidate: candidate,
            identity: repository.identity, currentState: state)
        return Self(repository: repository, signer: signer, context: context, draft: draft,
            candidate: candidate, state: state, review: review)
    }
}

/// Fixed synthetic bytes, never a production Keychain or identity. This fixture
/// exposes no private key through the repository interface.
private final class SigningRepositoryFixture: LocalRecipeSigningIdentityRepository, @unchecked Sendable {
    struct Calls: Equatable { var lists = 0; var creates = 0; var selections = 0; var signs = 0 }
    private struct State {
        var identity: LocalRecipeSigningIdentity
        var calls = Calls()
        var onSign: (@Sendable () throws -> Void)?
        var corruptSignature = false
    }
    private let key: Curve25519.Signing.PrivateKey
    private let state: Mutex<State>

    init() throws {
        key = try Curve25519.Signing.PrivateKey(rawRepresentation: Data(repeating: 0x7a, count: 32))
        state = Mutex(State(identity: .init(id: UUID(uuidString: "B97D936F-0EA1-4DA0-81FC-DBD97E2BCA1F")!,
            revision: UUID(uuidString: "631F8223-26FC-418E-A049-2D0DCB058ACA")!,
            name: "Synthetic signing identity", createdAt: Date(timeIntervalSince1970: 1_800_000_000),
            publicKey: key.publicKey.rawRepresentation)))
    }
    var identity: LocalRecipeSigningIdentity { state.withLock { $0.identity } }
    var calls: Calls { state.withLock { $0.calls } }
    var onSign: (@Sendable () throws -> Void)? {
        get { state.withLock { $0.onSign } }
        set { state.withLock { $0.onSign = newValue } }
    }
    var corruptSignature: Bool {
        get { state.withLock { $0.corruptSignature } }
        set { state.withLock { $0.corruptSignature = newValue } }
    }
    func listIdentities() throws -> [LocalRecipeSigningIdentity] {
        state.withLock { $0.calls.lists += 1; return [$0.identity] }
    }
    func createIdentity(named: String) throws -> LocalRecipeSigningIdentity {
        state.withLock { $0.calls.creates += 1 }
        throw LocalRecipeSigningError.unavailable
    }
    func selectIdentity(id: UUID, expectedRevision: UUID) throws -> LocalRecipeSigningIdentity {
        try state.withLock {
            $0.calls.selections += 1
            guard $0.identity.id == id, $0.identity.revision == expectedRevision else {
                throw LocalRecipeSigningError.identityChanged
            }
            return $0.identity
        }
    }
    func sign(_ message: Data, using identity: LocalRecipeSigningIdentity) throws -> Data {
        let action = state.withLock { $0.calls.signs += 1; return $0.onSign }
        try action?()
        if state.withLock({ $0.corruptSignature }) { return Data(repeating: 0, count: 64) }
        return try key.signature(for: message)
    }
    func replaceIdentityRevision() {
        state.withLock {
            $0.identity = .init(id: $0.identity.id, revision: UUID(), name: $0.identity.name,
                createdAt: $0.identity.createdAt, publicKey: $0.identity.publicKey)
        }
    }
}

private final class SigningWorkerGate: @unchecked Sendable {
    private let start = Mutex(false)
    private let semaphore = DispatchSemaphore(value: 0)
    var entered: Bool { start.withLock { $0 } }
    func waitForRelease() throws {
        start.withLock { $0 = true }
        guard semaphore.wait(timeout: .now() + 2) == .success else {
            throw LocalRecipeSigningError.signingFailed
        }
    }
    func release() { semaphore.signal() }
}

private func waitForSigningCondition(_ condition: @escaping @Sendable () -> Bool) async throws {
    let deadline = ContinuousClock.now.advanced(by: .seconds(2))
    while !condition() {
        guard ContinuousClock.now < deadline else {
            Issue.record("The expected signing request never entered its worker.")
            throw LocalRecipeSigningError.signingFailed
        }
        try await Task.sleep(for: .milliseconds(5))
    }
}
