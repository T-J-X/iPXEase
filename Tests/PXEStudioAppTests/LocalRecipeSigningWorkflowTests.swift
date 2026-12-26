import CryptoKit
import Foundation
import PXECore
import PXEServiceKit
import Testing
import UniformTypeIdentifiers
@testable import PXEStudioApp

@Suite("Explicit local recipe signing and approval workflow")
@MainActor
struct LocalRecipeSigningWorkflowTests {
    @Test("construction is inert and signing does not imply trust, installation or activation")
    func actionsRemainSeparate() async throws {
        let fixture = try Fixture()
        #expect(fixture.repository.readCount == 0)
        #expect(fixture.operationCount == 0)
        #expect(fixture.approveCount == 0)
        try await fixture.signDraft()
        let signed = try #require(fixture.workflow.signedCandidate)
        #expect(signed.archive.signatureAlgorithm == .ed25519)
        #expect(fixture.approveCount == 0)
        #expect(fixture.installCount == 0)
        #expect(fixture.activateCount == 0)
        await fixture.workflow.perform(.install)
        #expect(fixture.installCount == 0)
        #expect(fixture.workflow.failure?.contains("approve") == true)
        await fixture.workflow.perform(.approveTrust)
        #expect(fixture.approveCount == 1)
        #expect(fixture.workflow.exactApproval != nil)
        #expect(fixture.installCount == 0)
        await fixture.workflow.perform(.install)
        #expect(fixture.installCount == 1)
        #expect(fixture.lastInstall?.activateAfterInstall == false)
        #expect(fixture.activateCount == 0)
        #expect(fixture.workflow.installedRecord?.state == .installed)
        await fixture.workflow.perform(.activate)
        #expect(fixture.activateCount == 1)
        #expect(fixture.workflow.installedRecord?.state == .active)
        #expect(fixture.pendingOperations == 0)
    }

    @Test("a draft edit invalidates the displayed review and captured trust confirmation")
    func editedDraftCannotApprovePriorArchive() async throws {
        let fixture = try Fixture()
        try await fixture.signDraft()
        let captured = try #require(fixture.workflow.signedCandidate)
        fixture.session.fields.menuTitle = "Changed after the signing review"
        #expect(fixture.workflow.review == nil)
        #expect(fixture.workflow.signedCandidate == nil)
        fixture.workflow.approveReviewed(captured)
        #expect(fixture.workflow.failure != nil)
        #expect(fixture.approveCount == 0)
        await fixture.workflow.perform(.approveTrust)
        #expect(fixture.approveCount == 0)
        #expect(fixture.installCount == 0)
    }

    @Test("signed export is an ordinary archive with the same document type as Install Signed Pack")
    func signedExportCanReenterTheOrdinaryPicker() async throws {
        let fixture = try Fixture()
        try await fixture.signDraft()
        let signed = try #require(fixture.workflow.signedCandidate)
        let name = StudioRecipePackDocument.filename(packSlug: fixture.session.fields.packSlug)
        let extensionName = URL(fileURLWithPath: name).pathExtension
        #expect(extensionName == "pxerecipepack")
        #expect(UTType(filenameExtension: extensionName) == StudioRecipePackDocument.contentType)
        let exported = try JSONDecoder().decode(RecipePackArchive.self, from: fixture.workflow.signedArchiveData())
        #expect(exported == signed.archive)
        #expect(fixture.approveCount == 0)
        #expect(fixture.installCount == 0)
    }

    @Test("fresh catalog state refuses signing a stale predecessor review")
    func changedRevisionRefusesSigning() async throws {
        let fixture = try Fixture()
        try fixture.session.validate(appVersion: version)
        await fixture.workflow.perform(.selectIdentity(fixture.repository.identity.id, fixture.repository.identity.revision))
        await fixture.workflow.perform(.prepareReview)
        #expect(fixture.workflow.review != nil)
        fixture.packListing.revision += 1
        await fixture.workflow.perform(.sign)
        #expect(fixture.repository.signCount == 0)
        #expect(fixture.workflow.signedCandidate == nil)
        #expect(fixture.workflow.failure != nil)
        #expect(fixture.pendingOperations == 0)
    }

    @Test("a committed exact approval remains visible in history when the editor changes during submission")
    func approvedRequestIsNotMisreportedAsMissingAfterEditorChanges() async throws {
        let fixture = try Fixture()
        try await fixture.signDraft()
        let signed = try #require(fixture.workflow.signedCandidate)
        fixture.beforeApprovalCommit = { fixture.session.fields.menuTitle = "A later draft edit" }
        await fixture.workflow.perform(.approveTrust)
        #expect(fixture.approveCount == 1)
        #expect(fixture.workflow.failure == nil)
        #expect(fixture.workflow.signedCandidate == nil)
        #expect(fixture.workflow.trust.approvals.contains { (try? $0.matches(signedCandidate: signed)) == true })
        #expect(!fixture.workflow.availability(for: .install).isEnabled)
        #expect(fixture.installCount == 0)
    }

    @Test("a local update signs the exact current same-pack predecessor")
    func reviewedUpdateCarriesExactPredecessor() async throws {
        let fixture = try Fixture()
        let old = try LocalRecipeAuthoringCompiler.prepare(fixture.session.fields.materialize(),
            createdAt: Date(timeIntervalSince1970: 100), context: .init(appVersion: version))
        fixture.packListing = .init(revision: 4, records: [Fixture.record(old.manifest, state: .active)])
        fixture.session.fields.version = "1.1.0"
        try await fixture.signDraft()
        let signed = try #require(fixture.workflow.signedCandidate)
        let manifest = try RecipePackCanonicalizer.decode(signed.archive.canonicalManifest)
        let predecessor = RecipePackVersionReference(packID: old.manifest.packID, version: old.manifest.version)
        #expect(manifest.supersedes == predecessor)
        #expect(signed.review.predecessor == predecessor)
        #expect(signed.review.actionState.recipePackRevision == 4)
    }

    @Test("cancellation holds operation admission until the physical signer returns")
    func cancellationRetainsPhysicalWorker() async throws {
        let fixture = try Fixture()
        try fixture.session.validate(appVersion: version)
        await fixture.workflow.perform(.selectIdentity(fixture.repository.identity.id, fixture.repository.identity.revision))
        await fixture.workflow.perform(.prepareReview)
        let worker = BlockingWorker()
        fixture.repository.worker = worker
        fixture.workflow.start(.sign)
        do {
            try await waitUntil { worker.hasStarted }
            #expect(fixture.workflow.isBusy)
            #expect(fixture.pendingOperations == 1)
            fixture.workflow.cancel()
            fixture.workflow.start(.sign)
            #expect(fixture.workflow.isBusy)
            #expect(fixture.workflow.isCancelling)
            #expect(fixture.pendingOperations == 1)
            #expect(fixture.repository.signCount == 1)
            worker.release()
            try await waitUntil { !fixture.workflow.isBusy }
        } catch {
            fixture.workflow.cancel()
            worker.release()
            try? await waitUntil { !fixture.workflow.isBusy }
            throw error
        }
        #expect(fixture.workflow.signedCandidate == nil)
        #expect(fixture.pendingOperations == 0)
        #expect(fixture.approveCount == 0)
        #expect(fixture.repository.signCount == 1)
    }

    @Test("Stop-first admission applies to trust changes without blocking pure local identity actions")
    func offlineRequirementIsConcrete() async throws {
        let fixture = try Fixture()
        try await fixture.signDraft()
        fixture.isOffline = false
        #expect(!fixture.workflow.availability(for: .approveTrust).isEnabled)
        #expect(fixture.workflow.availability(for: .approveTrust).help.contains("Stop"))
        await fixture.workflow.perform(.approveTrust)
        #expect(fixture.approveCount == 0)
        await fixture.workflow.perform(.createIdentity("An explicit new identity"))
        #expect(fixture.repository.createCount == 1)
        #expect(fixture.pendingOperations == 0)
    }

    @Test("revoked active archive can be separately reviewed and reapproved without signing or replacement")
    func revokeThenReviewAndReapproveExactInstalledArchive() async throws {
        let fixture = try Fixture()
        try await fixture.installAndActivate()
        let original = try #require(fixture.workflow.exactApproval)
        let signatureCount = fixture.repository.signCount
        let archivedBytes = fixture.lastInstall?.archive
        // History and trust recovery must remain usable with an invalid,
        // unrelated editable draft; they do not author/sign replacement bytes.
        fixture.session.fields.version = "invalid editable version"
        await fixture.workflow.perform(.revokeTrust(original.id))
        #expect(fixture.workflow.exactApproval == nil)
        await fixture.workflow.perform(.reviewReapproval(original.id))
        let reviewed = try #require(fixture.workflow.reapprovalReview)
        #expect(reviewed.approval.archiveSHA256 == original.archiveSHA256)
        #expect(reviewed.approval.publicKeyFingerprintSHA256 == original.publicKeyFingerprintSHA256)
        await fixture.workflow.perform(.reapproveTrust(reviewed))
        #expect(fixture.reapproveCount == 1)
        #expect(fixture.workflow.trust.approvals.contains { !$0.isRevoked && $0.archiveSHA256 == original.archiveSHA256 })
        #expect(fixture.lastInstall?.archive == archivedBytes)
        #expect(fixture.repository.signCount == signatureCount)
        #expect(fixture.installCount == 1)
        #expect(fixture.activateCount == 1)
        #expect(fixture.packListing.active?.manifestSHA256 == original.manifestSHA256)
    }

    @Test("reapproval refuses changed approval or catalog revisions after operator review")
    func staleReapprovalCannotMutateTrust() async throws {
        for changeTrust in [false, true] {
            let fixture = try Fixture()
            try await fixture.installAndActivate()
            let approval = try #require(fixture.workflow.exactApproval)
            await fixture.workflow.perform(.revokeTrust(approval.id))
            await fixture.workflow.perform(.reviewReapproval(approval.id))
            let reviewed = try #require(fixture.workflow.reapprovalReview)
            if changeTrust {
                fixture.trustListing = .init(revision: fixture.trustListing.revision + 1,
                    approvals: fixture.trustListing.approvals)
            } else { fixture.packListing.revision += 1 }
            await fixture.workflow.perform(.reapproveTrust(reviewed))
            #expect(fixture.reapproveCount == 0)
            #expect(fixture.workflow.exactApproval == nil)
            #expect(fixture.workflow.failure != nil)
            #expect(fixture.pendingOperations == 0)
        }
    }

    private var version: SemanticVersion { SemanticVersion("0.1.0")! }

    private func waitUntil(_ predicate: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while !predicate() {
            guard ContinuousClock.now < deadline else { throw FixtureTimeout.elapsed }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}

private enum FixtureTimeout: Error { case elapsed }

@MainActor
private final class Fixture {
    let session = StudioRecipeAuthoringModel()
    let repository: SyntheticRepository
    var workflow: StudioRecipeSigningWorkflow!
    var packListing = RecipePackListing()
    var trustListing = LocalRecipeTrustListing()
    var isOffline = true
    var operationCount = 0
    var pendingOperations = 0
    var approveCount = 0
    var reapproveCount = 0
    var installCount = 0
    var activateCount = 0
    var lastInstall: RecipePackInstallRequest?
    var beforeApprovalCommit: (() -> Void)?

    init() throws {
        repository = try SyntheticRepository()
        let environment = StudioRecipeSigningEnvironment(
            availability: { [weak self] offline in
                guard let self else { return .disabled("Fixture ended") }
                return offline && !isOffline ? .disabled("Stop PXE before changing trust.") : .enabled("Explicit action")
            },
            beginOperation: { [weak self] _, offline in
                guard let self else { throw LocalRecipeTrustError.staleReview }
                guard pendingOperations == 0 else { throw LocalRecipeTrustError.staleReview }
                if offline && !isOffline { throw LocalRecipeTrustError.stopRequired }
                operationCount += 1
                pendingOperations += 1
                return UUID()
            },
            finishOperation: { [weak self] _, _ in self?.pendingOperations -= 1 },
            listPacks: { [weak self] in
                guard let self else { throw LocalRecipeTrustError.staleReview }; return packListing
            },
            listTrust: { [weak self] in
                guard let self else { throw LocalRecipeTrustError.staleReview }; return trustListing
            },
            approveTrust: { [weak self] request in
                guard let self else { throw LocalRecipeTrustError.staleReview }
                guard request.expectedTrustRevision == trustListing.revision,
                      request.expectedRecipePackRevision == packListing.revision else { throw LocalRecipeTrustError.staleReview }
                approveCount += 1
                let editorMutation = beforeApprovalCommit
                beforeApprovalCommit = nil
                editorMutation?()
                let signed = request.signedCandidate
                let approval = LocalRecipeTrustApproval(pack: signed.review.pack,
                    manifestSHA256: signed.archive.manifestSHA256,
                    archiveSHA256: try LocalRecipeTrustArchiveIdentity.sha256(signed.archive),
                    keyID: signed.archive.keyID, publicKey: signed.review.identity.publicKey,
                    approvedAt: Date(timeIntervalSince1970: 200))
                trustListing = .init(revision: trustListing.revision + 1, approvals: trustListing.approvals + [approval])
                return .init(listing: trustListing)
            },
            revokeTrust: { [weak self] request in
                guard let self else { throw LocalRecipeTrustError.staleReview }
                guard request.expectedTrustRevision == trustListing.revision,
                      request.expectedRecipePackRevision == packListing.revision,
                      let old = trustListing.approvals.first(where: { $0.id == request.approvalID }) else {
                    throw LocalRecipeTrustError.staleReview
                }
                let revoked = LocalRecipeTrustApproval(id: old.id, pack: old.pack,
                    manifestSHA256: old.manifestSHA256, archiveSHA256: old.archiveSHA256,
                    keyID: old.keyID, publicKey: old.publicKey, approvedAt: old.approvedAt,
                    revokedAt: Date(timeIntervalSince1970: 300))
                trustListing = .init(revision: trustListing.revision + 1,
                    approvals: trustListing.approvals.map { $0.id == old.id ? revoked : $0 })
                return .init(listing: trustListing)
            },
            reapproveTrust: { [weak self] request in
                guard let self else { throw LocalRecipeTrustError.staleReview }
                guard request.expectedTrustRevision == trustListing.revision,
                      request.expectedRecipePackRevision == packListing.revision,
                      let old = trustListing.approvals.first(where: { $0.id == request.approvalID && $0.isRevoked }) else {
                    throw LocalRecipeTrustError.staleReview
                }
                reapproveCount += 1
                let renewal = LocalRecipeTrustApproval(pack: old.pack, manifestSHA256: old.manifestSHA256,
                    archiveSHA256: old.archiveSHA256, keyID: old.keyID, publicKey: old.publicKey,
                    approvedAt: Date(timeIntervalSince1970: 400))
                trustListing = .init(revision: trustListing.revision + 1, approvals: trustListing.approvals + [renewal])
                return .init(listing: trustListing)
            },
            install: { [weak self] request in
                guard let self else { throw LocalRecipeTrustError.staleReview }
                guard request.expectedRevision == packListing.revision else { throw LocalRecipeTrustError.staleReview }
                installCount += 1
                lastInstall = request
                let manifest = try RecipePackCanonicalizer.decode(request.archive.canonicalManifest)
                packListing = .init(revision: packListing.revision + 1,
                    records: packListing.records + [Self.record(manifest, state: .installed)])
                return .init(commandID: UUID(), listing: packListing)
            },
            activate: { [weak self] request in
                guard let self else { throw LocalRecipeTrustError.staleReview }
                guard request.expectedRevision == packListing.revision else { throw LocalRecipeTrustError.staleReview }
                activateCount += 1
                var records = packListing.records
                for index in records.indices {
                    if records[index].packID == request.packID && records[index].version == request.version {
                        records[index].state = .active
                    } else if records[index].state == .active { records[index].state = .previous }
                }
                packListing = .init(revision: packListing.revision + 1, records: records)
                return .init(commandID: UUID(), listing: packListing)
            }
        )
        workflow = StudioRecipeSigningWorkflow(session: session, repository: repository,
            context: .init(appVersion: SemanticVersion("0.1.0")!), environment: environment)
    }

    func signDraft() async throws {
        try session.validate(appVersion: SemanticVersion("0.1.0")!)
        await workflow.perform(.selectIdentity(repository.identity.id, repository.identity.revision))
        await workflow.perform(.prepareReview)
        await workflow.perform(.sign)
        _ = try #require(workflow.signedCandidate)
    }

    func installAndActivate() async throws {
        try await signDraft()
        await workflow.perform(.approveTrust)
        await workflow.perform(.install)
        await workflow.perform(.activate)
        _ = try #require(workflow.exactApproval)
    }

    static func record(_ manifest: RecipePackManifest, state: RecipePackLifecycleState) -> RecipePackRecord {
        .init(packID: manifest.packID, version: manifest.version,
            manifestSHA256: RecipePackVerifier.sha256(try! RecipePackCanonicalizer.encode(manifest)),
            publisherID: manifest.publisherID, provenance: manifest.provenance,
            trustPolicy: manifest.trustPolicy, signatureAlgorithm: .ed25519,
            keyID: "local-fixture", state: state, recipeCount: manifest.recipes.count,
            supportAssetCount: manifest.supportAssets.count,
            supportAssetBytes: manifest.supportAssets.reduce(0) { $0 + $1.byteCount },
            releaseNotes: manifest.releaseNotes, installedAt: Date(timeIntervalSince1970: 250))
    }
}

private final class SyntheticRepository: LocalRecipeSigningIdentityRepository, @unchecked Sendable {
    let identity: LocalRecipeSigningIdentity
    private let key: Curve25519.Signing.PrivateKey
    private let lock = NSLock()
    private var reads = 0
    private var signs = 0
    private var creates = 0
    private var storedWorker: BlockingWorker?

    init() throws {
        // Fixed fixture bytes: no real Keychain or production key generation.
        key = try Curve25519.Signing.PrivateKey(rawRepresentation: Data(repeating: 11, count: 32))
        identity = .init(id: UUID(), revision: UUID(), name: "Synthetic local recipe identity",
            createdAt: Date(timeIntervalSince1970: 50), publicKey: key.publicKey.rawRepresentation)
    }

    var readCount: Int { lock.withLock { reads } }
    var signCount: Int { lock.withLock { signs } }
    var createCount: Int { lock.withLock { creates } }
    var worker: BlockingWorker? {
        get { lock.withLock { storedWorker } }
        set { lock.withLock { storedWorker = newValue } }
    }

    func listIdentities() throws -> [LocalRecipeSigningIdentity] {
        lock.withLock { reads += 1 }
        return [identity]
    }

    func createIdentity(named name: String) throws -> LocalRecipeSigningIdentity {
        try LocalRecipeSigningIdentity.validateName(name)
        lock.withLock { creates += 1 }
        return identity
    }

    func selectIdentity(id: UUID, expectedRevision: UUID) throws -> LocalRecipeSigningIdentity {
        lock.withLock { reads += 1 }
        guard id == identity.id, expectedRevision == identity.revision else { throw LocalRecipeSigningError.identityChanged }
        return identity
    }

    func sign(_ message: Data, using identity: LocalRecipeSigningIdentity) throws -> Data {
        guard identity == self.identity else { throw LocalRecipeSigningError.identityChanged }
        let physical = lock.withLock { signs += 1; return storedWorker }
        try physical?.waitForRelease()
        return try key.signature(for: message)
    }
}

private final class BlockingWorker: @unchecked Sendable {
    private let condition = NSCondition()
    private var started = false
    private var released = false
    var hasStarted: Bool { condition.lock(); defer { condition.unlock() }; return started }

    func waitForRelease() throws {
        condition.lock()
        defer { condition.unlock() }
        started = true
        condition.broadcast()
        let deadline = Date().addingTimeInterval(2)
        while !released {
            guard condition.wait(until: deadline) || released else { throw FixtureTimeout.elapsed }
        }
    }

    func release() {
        condition.lock()
        released = true
        condition.broadcast()
        condition.unlock()
    }
}
