import CryptoKit
import Darwin
import Foundation
import PXECore
import Synchronization
import Testing
@testable import PXEServiceKit

@Suite("Exact local recipe trust and immutable managed use", .timeLimit(.minutes(2)))
struct LocalRecipeTrustLifecycleTests {
    @Test("signing alone cannot install even when a caller supplies the same publisher pin")
    func signingDoesNotApprove() async throws {
        let fixture = try await Fixture.make()
        defer { fixture.remove() }
        #expect(try await fixture.library.listLocalRecipeTrust() == LocalRecipeTrustListing())
        await #expect(throws: LocalRecipeTrustError.approvalRequired) {
            try await fixture.library.installRecipePack(fixture.installRequest, commandID: UUID())
        }
        let pinned = try ManagedLibrary(root: fixture.root, mounter: nil,
            recipePackTrustStore: .init(keys: [.init(publisherID: LocalRecipeSigningIdentity.publisherID,
                keyID: fixture.signed.archive.keyID, rawRepresentation: fixture.identity.publicKey)]))
        await #expect(throws: LocalRecipeTrustError.approvalRequired) {
            try await pinned.installRecipePack(fixture.installRequest, commandID: UUID())
        }
        #expect(try await fixture.library.recipePacks() == fixture.initialPacks)
        #expect(!FileManager.default.fileExists(atPath: fixture.installedRoot.path))
    }

    @Test("explicit approval binds archive, key and version, remains experimental, and does not activate")
    func explicitApprovalThenInstall() async throws {
        let fixture = try await Fixture.make()
        defer { fixture.remove() }
        let trusted = try await fixture.approve()
        let approval = try #require(trusted.listing.approvals.only)
        #expect(trusted.listing.revision == 1)
        #expect(approval.packID == fixture.draft.packID)
        #expect(approval.version == fixture.draft.version)
        #expect(approval.archiveSHA256 == (try LocalRecipeTrustArchiveIdentity.sha256(fixture.signed.archive)))
        #expect(approval.publicKeyFingerprintSHA256 == fixture.identity.publicKeyFingerprintSHA256)
        #expect(try approval.matches(signedCandidate: fixture.signed))
        #expect(try await fixture.library.recipePacks() == fixture.initialPacks)
        let installed = try await fixture.library.installRecipePack(fixture.installRequest, commandID: UUID())
        #expect(installed.listing.active?.id == fixture.initialPacks.active?.id)
        #expect(installed.listing.records.first { $0.packID == fixture.draft.packID }?.state == .installed)
        let activated = try await fixture.library.activateRecipePack(.init(packID: fixture.draft.packID,
            version: fixture.draft.version, expectedRevision: installed.listing.revision), commandID: UUID())
        let active = try await fixture.library.activeRecipePack()
        #expect(active.manifest.recipes.last?.readinessTier == .experimental)
        #expect(active.manifest.recipes.last?.secureBootPolicy == .unsupported)
        #expect(activated.listing.active?.packID == fixture.draft.packID)
        let reopened = try ManagedLibrary(root: fixture.root, mounter: nil)
        #expect(try await reopened.listLocalRecipeTrust() == trusted.listing)
        #expect(try await reopened.activeRecipePack().manifestSHA256 == active.manifestSHA256)
    }

    @Test("stale trust or recipe revision and a changed draft refuse approval without durable changes", arguments: [0, 1, 2])
    func staleApprovalReview(kind: Int) async throws {
        let fixture = try await Fixture.make()
        defer { fixture.remove() }
        var draft = fixture.draft
        let state = fixture.signed.review.actionState
        let alteredState = LocalRecipeSigningActionState(draftSHA256: state.draftSHA256,
            basePack: state.basePack, baseManifestSHA256: state.baseManifestSHA256,
            activePack: state.activePack,
            recipePackRevision: state.recipePackRevision + (kind == 0 ? 1 : 0),
            trustRevision: state.trustRevision + (kind == 1 ? 1 : 0))
        let old = fixture.signed.review
        let review = LocalRecipeSigningReviewSnapshot(identity: old.identity, pack: old.pack,
            manifestSHA256: old.manifestSHA256, predecessor: old.predecessor, actionState: alteredState)
        if kind == 2 { draft.menuTitle = "An edited draft" }
        await #expect(throws: LocalRecipeTrustError.staleReview) {
            try await fixture.library.approveLocalRecipeTrust(.init(signedCandidate:
                .init(archive: fixture.signed.archive, review: review), draft: draft), commandID: UUID())
        }
        #expect(try await fixture.library.listLocalRecipeTrust() == LocalRecipeTrustListing())
        #expect(try await fixture.library.recipePacks() == fixture.initialPacks)
    }

    @Test("tampered signature, reviewed public key, or embedded asset cannot become approved", arguments: [0, 1, 2])
    func tamperedApproval(kind: Int) async throws {
        let fixture = try await Fixture.make()
        defer { fixture.remove() }
        var archive = fixture.signed.archive
        var review = fixture.signed.review
        switch kind {
        case 0: archive.signature[0] ^= 1
        case 1:
            let another = try Curve25519.Signing.PrivateKey(rawRepresentation: Data(repeating: 0x44, count: 32))
            let identity = LocalRecipeSigningIdentity(id: fixture.identity.id, revision: fixture.identity.revision,
                name: fixture.identity.name, createdAt: fixture.identity.createdAt,
                publicKey: another.publicKey.rawRepresentation)
            review = .init(identity: identity, pack: review.pack, manifestSHA256: review.manifestSHA256,
                predecessor: review.predecessor, actionState: review.actionState)
        default:
            try #require(!archive.assets.isEmpty)
            archive.assets[0].data.append(0x41)
        }
        do {
            _ = try await fixture.library.approveLocalRecipeTrust(.init(signedCandidate:
                .init(archive: archive, review: review), draft: fixture.draft), commandID: UUID())
            Issue.record("Tampered signed material was approved.")
        } catch {
            #expect(error is RecipePackError || error is LocalRecipeTrustError)
        }
        #expect(try await fixture.library.listLocalRecipeTrust() == LocalRecipeTrustListing())
        #expect(!FileManager.default.fileExists(atPath: fixture.installedRoot.path))
    }

    @Test("revoked active trust blocks use but preserves read-only recovery and exact stored reapproval")
    func revokeReopenReapproveSameArchive() async throws {
        let fixture = try await Fixture.make()
        defer { fixture.remove() }
        let approval = try #require(try await fixture.approve().listing.approvals.only)
        let installed = try await fixture.library.installRecipePack(fixture.installRequest, commandID: UUID())
        let activated = try await fixture.library.activateRecipePack(.init(packID: fixture.draft.packID,
            version: fixture.draft.version, expectedRevision: installed.listing.revision), commandID: UUID())
        try await fixture.seedRecoveryRows()
        let beforeCatalog = try await fixture.store.load()
        let beforeMetadata = try await fixture.store.catalogMetadataSnapshot()
        let files = try fixture.fileWitness()
        let trust = try await fixture.library.listLocalRecipeTrust()
        let revoked = try await fixture.library.revokeLocalRecipeTrust(.init(approvalID: approval.id,
            expectedTrustRevision: trust.revision, expectedRecipePackRevision: activated.listing.revision), commandID: UUID())
        #expect(revoked.listing.revision == trust.revision + 1)
        let reopened = try ManagedLibrary(root: fixture.root, mounter: nil)
        #expect(try await reopened.catalogSnapshot() == beforeCatalog)
        #expect(try await reopened.catalogMetadataSnapshot() == beforeMetadata)
        #expect(try await reopened.recipePacks() == activated.listing)
        #expect(try await reopened.localRecipeTrustBlocker() != nil)
        await #expect(throws: LocalRecipeTrustError.revoked) { try await reopened.activeRecipePack() }
        let restored = try await reopened.reapproveLocalRecipeTrust(.init(approvalID: approval.id,
            expectedTrustRevision: revoked.listing.revision,
            expectedRecipePackRevision: activated.listing.revision), commandID: UUID())
        #expect(restored.listing.revision == revoked.listing.revision + 1)
        #expect(restored.listing.approvals.count == 2)
        #expect(restored.listing.approvals.first { $0.id == approval.id }?.isRevoked == true)
        let renewed = try #require(restored.listing.approvals.first { !$0.isRevoked })
        #expect(renewed.id != approval.id)
        #expect(renewed.pack == approval.pack)
        #expect(renewed.archiveSHA256 == approval.archiveSHA256)
        #expect(renewed.publicKey == approval.publicKey)
        #expect(try await reopened.activeRecipePack().manifestSHA256 == approval.manifestSHA256)
        #expect(try await reopened.localRecipeTrustBlocker() == nil)
        #expect(try await fixture.store.load() == beforeCatalog)
        #expect(try await fixture.store.catalogMetadataSnapshot() == beforeMetadata)
        #expect(try await reopened.recipePacks() == activated.listing)
        #expect(try fixture.fileWitness() == files)
    }

    @Test("rollback from a revoked active pack recovers core, and revoked previous cannot be used")
    func revokedRollbackIsDirectional() async throws {
        let fixture = try await Fixture.make()
        defer { fixture.remove() }
        let approval = try #require(try await fixture.approve().listing.approvals.only)
        let installed = try await fixture.library.installRecipePack(fixture.installRequest, commandID: UUID())
        let activated = try await fixture.library.activateRecipePack(.init(packID: fixture.draft.packID,
            version: fixture.draft.version, expectedRevision: installed.listing.revision), commandID: UUID())
        let trust = try await fixture.library.listLocalRecipeTrust()
        _ = try await fixture.library.revokeLocalRecipeTrust(.init(approvalID: approval.id,
            expectedTrustRevision: trust.revision, expectedRecipePackRevision: activated.listing.revision), commandID: UUID())
        let recovered = try await fixture.library.rollbackRecipePack(.init(expectedRevision: activated.listing.revision), commandID: UUID())
        #expect(recovered.listing.active?.packID == RecipePackManifest.builtInCore.packID)
        #expect(recovered.listing.previous?.packID == fixture.draft.packID)
        #expect(try await fixture.library.activeRecipePack().manifest.packID == RecipePackManifest.builtInCore.packID)
        await #expect(throws: LocalRecipeTrustError.revoked) {
            try await fixture.library.rollbackRecipePack(.init(expectedRevision: recovered.listing.revision), commandID: UUID())
        }
        await #expect(throws: LocalRecipeTrustError.revoked) {
            try await fixture.library.activateRecipePack(.init(packID: fixture.draft.packID,
                version: fixture.draft.version, expectedRevision: recovered.listing.revision), commandID: UUID())
        }
        #expect(try await fixture.library.recipePacks() == recovered.listing)
    }

    @Test("a live approval with changed or missing managed archive remains displayable and blocks use", arguments: [false, true])
    func corruptedLiveArchiveRecovery(removeManifest: Bool) async throws {
        let fixture = try await Fixture.make()
        defer { fixture.remove() }
        _ = try await fixture.approve()
        let installed = try await fixture.library.installRecipePack(fixture.installRequest, commandID: UUID())
        _ = try await fixture.library.activateRecipePack(.init(packID: fixture.draft.packID,
            version: fixture.draft.version, expectedRevision: installed.listing.revision), commandID: UUID())
        try await fixture.seedRecoveryRows()
        let before = try await fixture.store.load()
        let target = fixture.installedRoot.appendingPathComponent(removeManifest ? "manifest.json" : "signature.bin")
        if removeManifest { try FileManager.default.removeItem(at: target) }
        else { try Data(repeating: 0, count: 64).write(to: target) }
        let reopened = try ManagedLibrary(root: fixture.root, mounter: nil)
        #expect(try await reopened.catalogSnapshot() == before)
        #expect(try await reopened.localRecipeTrustBlocker() != nil)
        do { _ = try await reopened.activeRecipePack(); Issue.record("Changed files allowed current use.") }
        catch { #expect(error is LocalRecipeTrustError || error is RecipePackError) }
        #expect(try await fixture.store.load() == before)
    }

    @Test("reapproval rejects replaced signature, modified asset, symlink and hardlink", arguments: [0, 1, 2, 3])
    func reapprovalReloadsActualFiles(kind: Int) async throws {
        let fixture = try await Fixture.make()
        defer { fixture.remove() }
        let approval = try #require(try await fixture.approve().listing.approvals.only)
        let installed = try await fixture.library.installRecipePack(fixture.installRequest, commandID: UUID())
        let trust = try await fixture.library.listLocalRecipeTrust()
        let revoked = try await fixture.library.revokeLocalRecipeTrust(.init(approvalID: approval.id,
            expectedTrustRevision: trust.revision, expectedRecipePackRevision: installed.listing.revision), commandID: UUID())
        let signature = fixture.installedRoot.appendingPathComponent("signature.bin")
        switch kind {
        case 0: try Data(repeating: 0x42, count: 64).write(to: signature)
        case 1:
            let path = try #require(fixture.signed.archive.assets.first?.relativePath.rawValue)
            try Data("changed asset".utf8).write(to: fixture.installedRoot.appendingPathComponent("Assets/" + path))
        case 2:
            let external = fixture.root.appendingPathComponent("external-signature.bin")
            try Data(contentsOf: signature).write(to: external)
            try FileManager.default.removeItem(at: signature)
            try FileManager.default.createSymbolicLink(at: signature, withDestinationURL: external)
        default:
            try FileManager.default.linkItem(at: signature, to: fixture.root.appendingPathComponent("signature-hardlink.bin"))
        }
        do {
            _ = try await fixture.library.reapproveLocalRecipeTrust(.init(approvalID: approval.id,
                expectedTrustRevision: revoked.listing.revision,
                expectedRecipePackRevision: installed.listing.revision), commandID: UUID())
            Issue.record("Changed immutable archive was reapproved.")
        } catch { #expect(error is LocalRecipeTrustError || error is RecipePackError) }
        #expect(try await fixture.library.listLocalRecipeTrust() == revoked.listing)
        #expect(try await fixture.library.recipePacks() == installed.listing)
    }

    @Test("stored reapproval requires both fresh revisions", arguments: [false, true])
    func staleStoredReapproval(recipeRevision: Bool) async throws {
        let fixture = try await Fixture.make()
        defer { fixture.remove() }
        let approval = try #require(try await fixture.approve().listing.approvals.only)
        let installed = try await fixture.library.installRecipePack(fixture.installRequest, commandID: UUID())
        let trust = try await fixture.library.listLocalRecipeTrust()
        let revoked = try await fixture.library.revokeLocalRecipeTrust(.init(approvalID: approval.id,
            expectedTrustRevision: trust.revision, expectedRecipePackRevision: installed.listing.revision), commandID: UUID())
        await #expect(throws: LocalRecipeTrustError.staleReview) {
            try await fixture.library.reapproveLocalRecipeTrust(.init(approvalID: approval.id,
                expectedTrustRevision: recipeRevision ? revoked.listing.revision : trust.revision,
                expectedRecipePackRevision: installed.listing.revision + (recipeRevision ? 1 : 0)), commandID: UUID())
        }
        #expect(try await fixture.library.listLocalRecipeTrust() == revoked.listing)
    }

    @Test("the catalog rejects an invented VerifiedRecipePack without service archive authority")
    func catalogCannotSkipApprovedArchiveUse() async throws {
        let fixture = try await Fixture.make()
        defer { fixture.remove() }
        _ = try await fixture.approve()
        let verified = try fixture.verified()
        await #expect(throws: LocalRecipeTrustError.approvalRequired) {
            try await fixture.store.installRecipePack(verified, activateAfterInstall: true,
                expectedRevision: fixture.initialPacks.revision)
        }
        #expect(try await fixture.store.listRecipePacks() == fixture.initialPacks)
    }

    @Test("a fresh file revalidation failure before COMMIT rolls back pack rows and revision")
    func physicalRevalidationIsInsideCommit() async throws {
        let fixture = try await Fixture.make()
        defer { fixture.remove() }
        let trust = try await fixture.approve().listing
        let calls = Mutex(0)
        let authority = LocalRecipeArchiveAuthority(archive: fixture.signed.archive,
            trustRevision: trust.revision, context: fixture.context) {
            let count = calls.withLock { $0 += 1; return $0 }
            if count == 2 { throw LocalRecipeTrustError.staleReview }
        }
        await #expect(throws: LocalRecipeTrustError.staleReview) {
            try await fixture.store.installRecipePack(fixture.verified(), activateAfterInstall: true,
                expectedRevision: fixture.initialPacks.revision, localTrustAuthority: authority)
        }
        #expect(calls.withLock { $0 } == 2)
        #expect(try await fixture.store.listRecipePacks() == fixture.initialPacks)
        #expect(try await fixture.store.listLocalRecipeTrust() == trust)
    }

    @Test("the writer rejects stale trust use before any physical revalidation or catalog change")
    func catalogRejectsStaleTrustUse() async throws {
        let fixture = try await Fixture.make()
        defer { fixture.remove() }
        let trust = try await fixture.approve().listing
        let calls = Mutex(0)
        let stale = LocalRecipeArchiveAuthority(archive: fixture.signed.archive,
            trustRevision: trust.revision - 1, context: fixture.context) { calls.withLock { $0 += 1 } }
        await #expect(throws: LocalRecipeTrustError.staleReview) {
            try await fixture.store.installRecipePack(fixture.verified(), activateAfterInstall: true,
                expectedRevision: fixture.initialPacks.revision, localTrustAuthority: stale)
        }
        #expect(calls.withLock { $0 } == 0)
        #expect(try await fixture.store.listRecipePacks() == fixture.initialPacks)
        #expect(try await fixture.store.listLocalRecipeTrust() == trust)
    }

    @Test("cancellation during stored reapproval final validation rolls back the new grant and trust revision")
    func reapprovalPrecommitCancellation() async throws {
        let fixture = try await Fixture.make()
        defer { fixture.remove() }
        let old = try #require(try await fixture.approve().listing.approvals.only)
        let installed = try await fixture.library.installRecipePack(fixture.installRequest, commandID: UUID())
        let trust = try await fixture.library.listLocalRecipeTrust()
        let revoked = try await fixture.library.revokeLocalRecipeTrust(.init(approvalID: old.id,
            expectedTrustRevision: trust.revision, expectedRecipePackRevision: installed.listing.revision), commandID: UUID())
        let authority = LocalRecipeArchiveAuthority(archive: fixture.signed.archive,
            trustRevision: revoked.listing.revision, context: fixture.context) { throw CancellationError() }
        await #expect(throws: CancellationError.self) {
            try await fixture.store.reapproveLocalRecipeTrust(.init(approvalID: old.id,
                expectedTrustRevision: revoked.listing.revision,
                expectedRecipePackRevision: installed.listing.revision), authority: authority)
        }
        #expect(try await fixture.store.listLocalRecipeTrust() == revoked.listing)
        #expect(try await fixture.store.listRecipePacks() == installed.listing)
    }

    @Test("hosted trust actions reject another process or connection before reading or writing", arguments: [false, true])
    func exactHostedIdentity(changeProcess: Bool) async throws {
        let admission = try AdmissionFixture()
        defer { admission.remove() }
        let client = admission.runtime.inProcessClientIdentity
        let other = DaemonXPCClientIdentity(processIdentifier: changeProcess ? client.processIdentifier + 1 : client.processIdentifier,
            effectiveUserIdentifier: client.effectiveUserIdentifier,
            connectionGeneration: changeProcess ? client.connectionGeneration : UUID())
        await #expect(throws: ServiceError.leaseRejected) {
            try await admission.runtime.listLocalRecipeTrust(client: other)
        }
        await #expect(throws: ServiceError.leaseRejected) {
            try await admission.runtime.revokeLocalRecipeTrust(.init(approvalID: UUID(),
                expectedTrustRevision: 0, expectedRecipePackRevision: 0), client: other)
        }
        await #expect(throws: ServiceError.leaseRejected) {
            try await admission.runtime.reapproveLocalRecipeTrust(.init(approvalID: UUID(),
                expectedTrustRevision: 0, expectedRecipePackRevision: 0), client: other)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: admission.root.path).isEmpty)
    }

    @Test("an owned capture blocks a trust mutation before any archive or catalog is created")
    func captureRequiresStop() async throws {
        let admission = try AdmissionFixture()
        defer { admission.remove() }
        let libraryRoot = admission.root.appendingPathComponent("Library", isDirectory: true)
        try FileManager.default.createDirectory(at: libraryRoot, withIntermediateDirectories: true)
        let runner = UnusedRunner()
        try await admission.runtime.configureAutomaticWindowsNeighborForTesting(scope: nil,
            binding: IPv4InterfaceBinding(interfaceName: "en7", address: "192.0.2.80", network: "192.0.2.0",
                netmask: "255.255.255.0", prefixLength: 24),
            deploymentRun: DeploymentRunIdentity(serviceInstanceID: UUID(), publicationGenerationID: UUID(), catalogRevision: 1),
            runner: runner)
        await #expect(throws: LocalRecipeTrustError.stopRequired) {
            try await admission.runtime.revokeLocalRecipeTrust(.init(approvalID: UUID(),
                expectedTrustRevision: 0, expectedRecipePackRevision: 0), client: admission.runtime.inProcessClientIdentity)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: libraryRoot.path).isEmpty)
        #expect(await runner.callCount == 0)
    }

    @Test("cancelled queued trust action retains admission until release and cannot grant approval")
    func cancellationWhileQueued() async throws {
        let admission = try AdmissionFixture()
        defer { admission.remove() }
        let fixture = try await Fixture.make(root: admission.root.appendingPathComponent("Library", isDirectory: true))
        try await admission.runtime.beginHeldMutationForTesting()
        let task = Task {
            try await admission.runtime.approveLocalRecipeTrust(.init(signedCandidate: fixture.signed, draft: fixture.draft),
                client: admission.runtime.inProcessClientIdentity)
        }
        do {
            try await waitForQueuedMutation(admission.runtime)
            task.cancel()
            await admission.runtime.endHeldMutationForTesting()
            await #expect(throws: CancellationError.self) { try await task.value }
            #expect(try await fixture.library.listLocalRecipeTrust() == LocalRecipeTrustListing())
        } catch {
            task.cancel()
            await admission.runtime.endHeldMutationForTesting()
            _ = try? await task.value
            throw error
        }
    }

    @Test("owner transfer invalidates a trust action waiting for serialized admission")
    func queuedOwnerTransfer() async throws {
        let admission = try AdmissionFixture()
        defer { admission.remove() }
        let fixture = try await Fixture.make(root: admission.root.appendingPathComponent("Library", isDirectory: true))
        let client = admission.runtime.inProcessClientIdentity
        _ = try await admission.policy.claimInitialOwner(operationID: UUID(), proof: AdmissionFixture.proof, client: client)
        try await admission.runtime.beginHeldMutationForTesting()
        let task = Task {
            try await admission.runtime.approveLocalRecipeTrust(.init(signedCandidate: fixture.signed, draft: fixture.draft), client: client)
        }
        do {
            try await waitForQueuedMutation(admission.runtime)
            _ = try await admission.policy.claimInitialOwner(operationID: UUID(), proof: AdmissionFixture.proof,
                client: .init(processIdentifier: client.processIdentifier + 1,
                    effectiveUserIdentifier: client.effectiveUserIdentifier + 1))
            await admission.runtime.endHeldMutationForTesting()
            await #expect(throws: ServiceError.managementOwnerMismatch) { try await task.value }
            #expect(try await fixture.library.listLocalRecipeTrust() == LocalRecipeTrustListing())
        } catch {
            task.cancel()
            await admission.runtime.endHeldMutationForTesting()
            _ = try? await task.value
            throw error
        }
    }

    @Test("revoked retained recipe leaves hosted snapshot stopped and recoverable, with unavailable menu")
    func hostedRevocationSnapshot() async throws {
        let admission = try AdmissionFixture()
        defer { admission.remove() }
        let fixture = try await Fixture.make(root: admission.root.appendingPathComponent("Library", isDirectory: true))
        let approval = try #require(try await fixture.approve().listing.approvals.only)
        let installed = try await fixture.library.installRecipePack(fixture.installRequest, commandID: UUID())
        let activated = try await fixture.library.activateRecipePack(.init(packID: fixture.draft.packID,
            version: fixture.draft.version, expectedRevision: installed.listing.revision), commandID: UUID())
        try await fixture.seedRecoveryRows()
        let trust = try await fixture.library.listLocalRecipeTrust()
        _ = try await fixture.library.revokeLocalRecipeTrust(.init(approvalID: approval.id,
            expectedTrustRevision: trust.revision, expectedRecipePackRevision: activated.listing.revision), commandID: UUID())
        await admission.runtime.disableSensitiveReadAuthorizationForTesting()
        let request = DaemonXPCRequest(commandID: UUID(), correlationID: UUID(), issuedAt: Date(),
            deadline: Date().addingTimeInterval(60), payload: .snapshot(SnapshotRequest()))
        let response = try await admission.runtime.executeInProcess(request)
        let payload = try response.successPayload(for: request)
        guard case .snapshot(let snapshot) = payload else { Issue.record("Expected stopped snapshot."); return }
        #expect(snapshot.state == .stopped)
        #expect(snapshot.images.count == 1)
        #expect(snapshot.profiles.count == 1)
        let activeMenu = try #require(snapshot.activeBootMenu)
        #expect(activeMenu.state == .unavailable)
        #expect(activeMenu.reason?.contains("revoked") == true)
        #expect(try await fixture.library.recipePacks() == activated.listing)
    }

    private func waitForQueuedMutation(_ runtime: DaemonServiceRuntime) async throws {
        let deadline = ContinuousClock().now.advanced(by: .seconds(2))
        while await runtime.mutationWaiterCountForTesting() == 0 {
            guard ContinuousClock().now < deadline else { throw AdmissionTimeout() }
            try await Task.sleep(for: .milliseconds(1))
        }
        try #require(await runtime.mutationWaiterCountForTesting() == 1)
    }
    private struct AdmissionTimeout: Error {}

    private struct AdmissionFixture: Sendable {
        static let proof = Data([0x59])
        let root: URL
        let policy: ManagementOwnerPolicy
        let runtime: DaemonServiceRuntime
        init() throws {
            root = try localRecipeTrustFixtureRoot("IPXeaseLocalTrustAdmission")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            policy = ManagementOwnerPolicy(store: ManagementPolicyStore(databaseURL: root.appendingPathComponent("State/management.sqlite3")),
                verifier: AdmissionVerifier(), accountResolver: AdmissionAccounts())
            runtime = DaemonServiceRuntime(baseRoot: root, managementPolicy: policy)
        }
        func remove() { try? FileManager.default.removeItem(at: root) }
    }
    private struct AdmissionVerifier: ManagementAuthorizationVerifying {
        func verifyInitialOwnerProof(_ proof: Data, callerUserIdentifier: UInt32) throws -> String {
            guard proof == AdmissionFixture.proof else { throw ServiceError.managementOwnerMismatch }
            return "inert-local-trust-owner-proof"
        }
    }
    private struct AdmissionAccounts: LocalAccountIdentityResolving {
        func accountIdentifier(for userIdentifier: UInt32) throws -> UUID {
            switch userIdentifier {
            case geteuid(): UUID(uuidString: "DEAC2F84-221A-47EE-A4BE-9682F290336F")!
            case geteuid() + 1: UUID(uuidString: "8754DC1E-544F-4237-B6DB-1946D39E0425")!
            default: throw ServiceError.managementOwnerMismatch
            }
        }
    }
    private actor UnusedRunner: CommandRunning {
        private(set) var callCount = 0
        func run(executable: URL, arguments: [String], timeout: Duration) async throws -> CommandResult {
            callCount += 1
            throw LocalRecipeTrustError.stopRequired
        }
    }

    private struct Fixture: Sendable {
        let root: URL
        let library: ManagedLibrary
        let store: CatalogStore
        let initialPacks: RecipePackListing
        let context: RecipePackVerificationContext
        let identity: LocalRecipeSigningIdentity
        let draft: CustomRecipeDraft
        let signed: LocalRecipeSignedCandidate

        var installedRoot: URL { root.appendingPathComponent("Support/Packs/" + draft.packID + "/" + draft.version.description) }
        var installRequest: RecipePackInstallRequest {
            .init(archive: signed.archive, activateAfterInstall: false, expectedRevision: initialPacks.revision)
        }

        static func make(root suppliedRoot: URL? = nil) async throws -> Self {
            let root = try suppliedRoot ?? localRecipeTrustFixtureRoot("IPXeaseLocalTrust")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            do {
                let library = try ManagedLibrary(root: root, mounter: nil)
                let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
                let packs = try await library.recipePacks()
                let trust = try await library.listLocalRecipeTrust()
                let context = RecipePackVerificationContext(appVersion: SemanticVersion("0.1.0")!)
                let draft = CustomRecipeDraft(packSlug: "trust-fixture", version: SemanticVersion("1.0.0")!,
                    menuTitle: "Synthetic local recipe", family: .debian, firmware: [.uefiX64],
                    exactVolumeLabel: "IPXEASE_LOCAL_TRUST", exactRelease: "local-2026.10",
                    kernelPath: try ManagedRelativePath("local/vmlinuz"),
                    initrdPaths: [try ManagedRelativePath("local/initrd.img")],
                    options: [.dhcp], isoSourceArgument: .url, releaseNotes: "Synthetic trust lifecycle fixture.")
                let candidate = try LocalRecipeAuthoringCompiler.prepare(draft,
                    createdAt: Date(timeIntervalSince1970: 1_800_000_000), context: context)
                let key = try Curve25519.Signing.PrivateKey(rawRepresentation: Data(repeating: 0x72, count: 32))
                let identity = LocalRecipeSigningIdentity(id: UUID(uuidString: "A541C24A-AC2E-4DD5-8B12-EE537115997E")!,
                    revision: UUID(uuidString: "542D602D-8655-4AB0-98D6-E1F2A365178C")!,
                    name: "Inert fixture identity", createdAt: candidate.manifest.createdAt,
                    publicKey: key.publicKey.rawRepresentation)
                let core = RecipePackManifest.builtInCore
                let state = LocalRecipeSigningActionState(draftSHA256: candidate.draftSHA256,
                    basePack: .init(packID: core.packID, version: core.version),
                    baseManifestSHA256: try RecipePackArchive.bundled(core).manifestSHA256,
                    activePack: packs.active.map { .init(packID: $0.packID, version: $0.version) },
                    recipePackRevision: packs.revision, trustRevision: trust.revision)
                let review = LocalRecipeSigningReviewSnapshot(identity: identity,
                    pack: .init(packID: draft.packID, version: draft.version),
                    manifestSHA256: candidate.manifestSHA256, predecessor: nil, actionState: state)
                let archive = RecipePackArchive(canonicalManifest: candidate.canonicalManifest,
                    manifestSHA256: candidate.manifestSHA256, signatureAlgorithm: .ed25519,
                    keyID: identity.keyID, signature: try key.signature(for: candidate.canonicalManifest), assets: candidate.assets)
                return Self(root: root, library: library, store: store, initialPacks: packs,
                    context: context, identity: identity, draft: draft,
                    signed: .init(archive: archive, review: review))
            } catch { try? FileManager.default.removeItem(at: root); throw error }
        }

        func approve() async throws -> LocalRecipeTrustMutationResult {
            try await library.approveLocalRecipeTrust(.init(signedCandidate: signed, draft: draft), commandID: UUID())
        }

        func verified() throws -> VerifiedRecipePack {
            try RecipePackVerifier.verify(signed.archive,
                trustStore: .init(keys: [.init(publisherID: LocalRecipeSigningIdentity.publisherID,
                    keyID: identity.keyID, rawRepresentation: identity.publicKey)]), context: context)
        }

        func seedRecoveryRows() async throws {
            // Persistence-only disabled operator work, never physical media or
            // Ready boot evidence. Revocation must not discard these choices.
            let imageID = UUID()
            let time = Date(timeIntervalSince1970: 1_790_000_000)
            let image = ManagedBootImage(id: imageID, originalFilename: "retained-local.iso",
                storedFilename: "\(imageID.uuidString).iso", byteCount: 32,
                sha256: String(repeating: "a", count: 64), importedAt: time,
                classification: .init(family: .debian, displayName: "Retained local configuration",
                    architecture: .x86_64, recipeID: draft.recipeID,
                    recipePackID: draft.packID, recipePackVersion: draft.version.description,
                    recipePackManifestSHA256: signed.archive.manifestSHA256),
                state: .actionRequired, statusMessage: "Retained disabled configuration")
            try await store.save(ImageCatalog(revision: 7, images: [image]))
            let profile = BootProfile(name: "Retained disabled local draft", imageID: imageID,
                isEnabled: false, allowedFirmware: [.uefiX64], kernelArguments: ["quiet"],
                createdAt: time, updatedAt: time)
            _ = try await store.applyCatalogMetadataMutation(.upsertProfile(profile))
        }

        func fileWitness() throws -> [String: Data] {
            let enumerator = FileManager.default.enumerator(at: installedRoot, includingPropertiesForKeys: [.isRegularFileKey])
            var result: [String: Data] = [:]
            while let url = enumerator?.nextObject() as? URL {
                if try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
                    result[String(url.path.dropFirst(installedRoot.path.count))] = try Data(contentsOf: url)
                }
            }
            return result
        }
        func remove() { try? FileManager.default.removeItem(at: root) }
    }
}

// Foundation can rewrite resolved /private/var test paths to the /var
// symlink. Keep the real no-follow reader checks on a physical private fixture.
private func localRecipeTrustFixtureRoot(_ prefix: String) throws -> URL {
    let cache = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask,
                                            appropriateFor: nil, create: true)
    guard let physicalPath = realpath(cache.path, nil) else {
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }
    let physicalCache = URL(fileURLWithPath: String(cString: physicalPath), isDirectory: true)
    free(physicalPath)
    return physicalCache.appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
}

private extension Array {
    var only: Element? { count == 1 ? first : nil }
}
