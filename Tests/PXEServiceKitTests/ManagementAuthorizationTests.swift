import Foundation
import Security
import PXECore
import SQLite3
import Testing
@testable import PXEServiceKit

private let approvedManagementAuthorizationProof = Data(
    repeating: 0xA5,
    count: MemoryLayout<AuthorizationExternalForm>.size
)

@Suite("Management-owner authorization")
struct ManagementAuthorizationTests {
    @Test("an explicit proof establishes exactly one persistent owner")
    func establishesPersistentOwner() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let databaseURL = root.appendingPathComponent("State/management.sqlite3")
        let store = ManagementPolicyStore(databaseURL: databaseURL)
        let policy = ManagementOwnerPolicy(
            store: store,
            verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
            accountResolver: FixedLocalAccountResolver.standard
        )
        let ownerClient = DaemonXPCClientIdentity(processIdentifier: 41, effectiveUserIdentifier: 501)
        let operationID = UUID()

        let owner = try await policy.claimInitialOwner(
            operationID: operationID,
            proof: approvedManagementAuthorizationProof,
            client: ownerClient
        )
        #expect(owner.userIdentifier == 501)
        #expect(owner.establishedByProcessIdentifier == 41)

        // A repeated command is safe and does not create another audit row.
        let duplicate = try await policy.claimInitialOwner(
            operationID: operationID,
            proof: Data(),
            client: ownerClient
        )
        #expect(duplicate.userIdentifier == owner.userIdentifier)
        #expect(duplicate.establishedByProcessIdentifier == owner.establishedByProcessIdentifier)
        #expect(abs(duplicate.establishedAt.timeIntervalSince(owner.establishedAt)) < 0.001)

        let reopened = ManagementPolicyStore(databaseURL: databaseURL)
        let persisted = try #require(try await reopened.loadOwner())
        #expect(persisted.userIdentifier == owner.userIdentifier)
        #expect(persisted.authorizationKind == owner.authorizationKind)
        #expect(try await reopened.auditLog().count == 1)
        #expect(try policySchemaVersion(at: databaseURL) == 2)
        let permissions = try FileManager.default.attributesOfItem(atPath: databaseURL.path)[.posixPermissions] as? NSNumber
        #expect(permissions?.intValue == 0o600)
    }

    @Test("a daemon-completed interactive right establishes ownership without an external form")
    func establishesOwnerFromInteractiveAuthorizationKind() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ManagementPolicyStore(databaseURL: root.appendingPathComponent("management.sqlite3"))
        let policy = ManagementOwnerPolicy(
            store: store,
            verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
            accountResolver: FixedLocalAccountResolver.standard
        )
        let owner = try await policy.claimInitialOwner(
            operationID: UUID(),
            proof: Data(),
            client: DaemonXPCClientIdentity(processIdentifier: 42, effectiveUserIdentifier: 501),
            interactiveAuthorizationKind: "authorization-services:system.privilege.admin"
        )
        #expect(owner.authorizationKind == "authorization-services:system.privilege.admin")
        #expect(try await store.loadOwner()?.accountIdentifier == FixedLocalAccountResolver.firstIdentity)
    }

    @Test("malformed proofs are rejected without mutating management ownership")
    func malformedProofsAreRejectedSafely() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ManagementPolicyStore(databaseURL: root.appendingPathComponent("management.sqlite3"))
        let policy = ManagementOwnerPolicy(
            store: store,
            verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
            accountResolver: FixedLocalAccountResolver.standard
        )
        let client = DaemonXPCClientIdentity(processIdentifier: 250, effectiveUserIdentifier: 501)
        let malformedProofs = [
            Data(),
            Data(repeating: 0xA5, count: approvedManagementAuthorizationProof.count + 1),
            Data(repeating: 0xA5, count: max(0, approvedManagementAuthorizationProof.count - 1))
        ]

        for proof in malformedProofs {
            await #expect(throws: ServiceError.self) {
                try await policy.claimInitialOwner(
                    operationID: UUID(),
                    proof: proof,
                    client: client
                )
            }
        }

        _ = try await policy.claimInitialOwner(
            operationID: UUID(),
            proof: approvedManagementAuthorizationProof,
            client: client
        )
        let established = try await store.loadOwner()
        #expect(established != nil)
        let beforeResetAudit = try await store.auditLog().count

        for proof in malformedProofs {
            await #expect(throws: ServiceError.self) {
                try await policy.resetOwner(
                    operationID: UUID(),
                    proof: proof,
                    client: client
                )
            }
            #expect(try await store.loadOwner() == established)
        }

        let audits = try await store.auditLog()
        let deniedClaims = audits.filter { $0.operation == .establishManagementOwner && $0.decision == .denied }.count
        let deniedResets = audits.filter { $0.operation == .resetManagementOwner && $0.decision == .denied }.count
        #expect(audits.count == beforeResetAudit + malformedProofs.count)
        #expect(deniedClaims == malformedProofs.count)
        #expect(deniedResets == malformedProofs.count)
    }

    @Test("runtime denies malformed management-owner claims without changing owner")
    func runtimeRejectsMalformedManagementOwnerClaims() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ManagementPolicyStore(databaseURL: root.appendingPathComponent("State/management.sqlite3"))
        let policy = ManagementOwnerPolicy(
            store: store,
            verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
            accountResolver: FixedLocalAccountResolver.standard
        )
        let runtime = DaemonServiceRuntime(baseRoot: root, managementPolicy: policy)
        let owner = DaemonXPCClientIdentity(processIdentifier: 250, effectiveUserIdentifier: 501)
        let established = await runtime.handle(
            DaemonXPCRequest(
                payload: .claimManagementOwner(.init(authorizationExternalForm: approvedManagementAuthorizationProof))
            ),
            client: owner
        )
        #expect(established.failure == nil)
        let establishedOwner = try #require(await store.loadOwner())
        #expect(establishedOwner.userIdentifier == 501)
        let baseAuditCount = try await store.auditLog().count
        let malformedProofs = [
            Data(),
            Data(repeating: 0xA5, count: approvedManagementAuthorizationProof.count + 1),
            Data(repeating: 0xA5, count: max(0, approvedManagementAuthorizationProof.count - 1)),
        ]

        for proof in malformedProofs {
            let response = await runtime.handle(
                DaemonXPCRequest(
                    payload: .claimManagementOwner(.init(authorizationExternalForm: proof))
                ),
                client: owner
            )
            #expect(response.failure?.code == "invalidRequest")
            #expect(response.failure?.message.contains("invalid size") == true)
            #expect(try await store.loadOwner() == establishedOwner)
        }
        #expect(try await store.auditLog().count == baseAuditCount)
    }

    @Test("image-removal operations fail closed without a library and reject a non-matching stored owner")
    func imageRemovalRuntimeAuthorizationGate() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let runtime = DaemonServiceRuntime(
            baseRoot: root,
            managementPolicy: ManagementOwnerPolicy(
                store: ManagementPolicyStore(databaseURL: root.appendingPathComponent("State/management.sqlite3")),
                verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
                accountResolver: FixedLocalAccountResolver.standard
            )
        )
        let owner = DaemonXPCClientIdentity(processIdentifier: 150, effectiveUserIdentifier: 501)
        let other = DaemonXPCClientIdentity(processIdentifier: 151, effectiveUserIdentifier: 502)
        let imageID = UUID()
        let preflightPayload = DaemonXPCRequest(payload: .preflightImageRemoval(.init(
            imageID: imageID,
            targets: [.catalogRecord]
        )))
        let executePayload = DaemonXPCRequest(payload: .removeImage(.init(confirmationToken: UUID())))

        // Local-user authority: without a stored owner, removal proceeds to
        // the library boundary and fails closed there before any mutation.
        let ownerlessPreflight = await runtime.handle(preflightPayload, client: owner)
        #expect(ownerlessPreflight.failure?.code == "invalidRequest")

        let ownerlessExecute = await runtime.handle(executePayload, client: owner)
        #expect(ownerlessExecute.failure?.code == "invalidRequest")

        _ = await runtime.handle(
            DaemonXPCRequest(payload: .claimManagementOwner(.init(
                authorizationExternalForm: approvedManagementAuthorizationProof
            ))),
            client: owner
        )

        let rejectedPreflight = await runtime.handle(preflightPayload, client: other)
        #expect(rejectedPreflight.failure?.code == "managementOwnerMismatch")

        let rejectedExecute = await runtime.handle(
            DaemonXPCRequest(payload: .removeImage(.init(confirmationToken: UUID()))),
            client: other
        )
        #expect(rejectedExecute.failure?.code == "managementOwnerMismatch")
    }

    @Test("only the approved caller UID may perform machine-wide mutations")
    func rejectsOtherLocalUsers() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ManagementPolicyStore(databaseURL: root.appendingPathComponent("management.sqlite3"))
        let policy = ManagementOwnerPolicy(
            store: store,
            verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
            accountResolver: FixedLocalAccountResolver.standard
        )
        let owner = DaemonXPCClientIdentity(processIdentifier: 50, effectiveUserIdentifier: 501)
        let other = DaemonXPCClientIdentity(processIdentifier: 60, effectiveUserIdentifier: 502)
        try await policy.claimInitialOwner(
            operationID: UUID(),
            proof: approvedManagementAuthorizationProof,
            client: owner
        )

        try await policy.authorize(
            operationID: UUID(),
            operation: .startServer,
            target: "server:en7",
            client: owner
        )
        await #expect(throws: ServiceError.managementOwnerMismatch) {
            try await policy.authorize(
                operationID: UUID(),
                operation: .removeImage,
                target: "image:test",
                client: other
            )
        }
        await #expect(throws: ServiceError.self) {
            try await policy.claimInitialOwner(
                operationID: UUID(),
                proof: Data("not-approved".utf8),
                client: other
            )
        }

        let audits = try await store.auditLog()
        #expect(audits.count == 4)
        #expect(audits.contains {
            $0.operation == .removeImage &&
            $0.callerUserIdentifier == 502 &&
            $0.decision == .denied
        })
        #expect(audits.contains {
            $0.operation == .startServer &&
            $0.callerUserIdentifier == 501 &&
            $0.decision == .allowed
        })
    }

    @Test("authorize grants local-user authority when no stored owner exists")
    func localUserAuthorityWithoutStoredOwner() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ManagementPolicyStore(databaseURL: root.appendingPathComponent("State/management.sqlite3"))
        let policy = ManagementOwnerPolicy(
            store: store,
            verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
            accountResolver: FixedLocalAccountResolver.standard
        )
        let client = DaemonXPCClientIdentity(processIdentifier: 70, effectiveUserIdentifier: 501)
        let other = DaemonXPCClientIdentity(processIdentifier: 71, effectiveUserIdentifier: 502)

        // No stored management owner: the authenticated caller's stable local
        // account identity is the ordinary authority (D3 removal). No owner
        // row is created and the grant survives revalidation.
        let grant = try await policy.authorize(
            operationID: UUID(),
            operation: .startServer,
            target: "server:en7",
            client: client
        )
        #expect(grant.accountIdentifier == FixedLocalAccountResolver.firstIdentity)
        #expect(grant.ownerEstablishedAt == nil)
        #expect(try await store.loadOwner() == nil)

        try await policy.revalidate(grant, client: client)
        await #expect(throws: ServiceError.managementOwnerMismatch) {
            try await policy.revalidate(grant, client: other)
        }

        // A different resolvable account also receives its own local-user
        // grant while no stored owner exists; the grant remains bound to that
        // account and cannot be revalidated by the first caller.
        let otherGrant = try await policy.authorize(
            operationID: UUID(),
            operation: .stopServer,
            target: "server",
            client: other
        )
        #expect(otherGrant.accountIdentifier == FixedLocalAccountResolver.secondIdentity)
        #expect(otherGrant.ownerEstablishedAt == nil)
        try await policy.revalidate(otherGrant, client: other)
        await #expect(throws: ServiceError.managementOwnerMismatch) {
            try await policy.revalidate(otherGrant, client: client)
        }

        let audit = try #require(try await store.auditLog().first(where: {
            $0.callerUserIdentifier == 501 && $0.operation == .startServer
        }))
        #expect(audit.decision == .allowed)
        #expect(audit.detail.localizedCaseInsensitiveContains("local-user authority") == true)
    }

    @Test("a replacement process for the same approved account may stop the server")
    func sameAccountRelaunchAuthorization() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let policy = ManagementOwnerPolicy(
            store: ManagementPolicyStore(databaseURL: root.appendingPathComponent("management.sqlite3")),
            verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
            accountResolver: FixedLocalAccountResolver.standard
        )
        let original = DaemonXPCClientIdentity(processIdentifier: 100, effectiveUserIdentifier: 501)
        let relaunched = DaemonXPCClientIdentity(processIdentifier: 200, effectiveUserIdentifier: 501)
        _ = try await policy.claimInitialOwner(
            operationID: UUID(),
            proof: approvedManagementAuthorizationProof,
            client: original
        )

        try await policy.authorize(
            operationID: UUID(),
            operation: .stopServer,
            target: "server",
            client: relaunched
        )
    }

    @Test("removed accounts and reused UIDs fail closed")
    func ownerRemovalAndUIDReuse() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let originalIdentity = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let reusedIdentity = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let resolver = MutableLocalAccountResolver([501: originalIdentity])
        let policy = ManagementOwnerPolicy(
            store: ManagementPolicyStore(databaseURL: root.appendingPathComponent("management.sqlite3")),
            verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
            accountResolver: resolver
        )
        let client = DaemonXPCClientIdentity(processIdentifier: 300, effectiveUserIdentifier: 501)
        _ = try await policy.claimInitialOwner(
            operationID: UUID(),
            proof: approvedManagementAuthorizationProof,
            client: client
        )

        resolver.set(nil, for: 501)
        await #expect(throws: ServiceError.managementOwnerMismatch) {
            try await policy.authorize(
                operationID: UUID(),
                operation: .stopServer,
                target: "server",
                client: client
            )
        }

        resolver.set(reusedIdentity, for: 501)
        await #expect(throws: ServiceError.managementOwnerMismatch) {
            try await policy.authorize(
                operationID: UUID(),
                operation: .emergencyStop,
                target: "server",
                client: client
            )
        }
    }

    @Test("administrator proof transfers and resets management ownership")
    func administratorTransferAndReset() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ManagementPolicyStore(databaseURL: root.appendingPathComponent("management.sqlite3"))
        let policy = ManagementOwnerPolicy(
            store: store,
            verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
            accountResolver: FixedLocalAccountResolver.standard
        )
        let first = DaemonXPCClientIdentity(processIdentifier: 400, effectiveUserIdentifier: 501)
        let second = DaemonXPCClientIdentity(processIdentifier: 500, effectiveUserIdentifier: 502)
        _ = try await policy.claimInitialOwner(
            operationID: UUID(),
            proof: approvedManagementAuthorizationProof,
            client: first
        )

        let transferred = try await policy.claimInitialOwner(
            operationID: UUID(),
            proof: approvedManagementAuthorizationProof,
            client: second
        )
        #expect(transferred.userIdentifier == 502)
        #expect(transferred.accountIdentifier == FixedLocalAccountResolver.secondIdentity)
        await #expect(throws: ServiceError.managementOwnerMismatch) {
            try await policy.authorize(
                operationID: UUID(),
                operation: .stopServer,
                target: "server",
                client: first
            )
        }
        try await policy.authorize(
            operationID: UUID(),
            operation: .emergencyStop,
            target: "server",
            client: second
        )

        try await policy.resetOwner(
            operationID: UUID(),
            proof: approvedManagementAuthorizationProof,
            client: first
        )
        #expect(try await store.loadOwner() == nil)
        // After a reset, authorization falls back to local-user authority:
        // the stored row is no longer a prerequisite and no row is recreated.
        let localUserGrant = try await policy.authorize(
            operationID: UUID(),
            operation: .startServer,
            target: "server",
            client: second
        )
        #expect(localUserGrant.accountIdentifier == FixedLocalAccountResolver.secondIdentity)
        #expect(localUserGrant.ownerEstablishedAt == nil)
        #expect(try await store.loadOwner() == nil)
        try await policy.revalidate(localUserGrant, client: second)
    }

    @Test("owner transfer revokes an authorization grant before a queued mutation resumes")
    func ownerTransferRevokesQueuedAuthorizationGrant() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let policy = ManagementOwnerPolicy(
            store: ManagementPolicyStore(databaseURL: root.appendingPathComponent("management.sqlite3")),
            verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
            accountResolver: FixedLocalAccountResolver.standard
        )
        let first = DaemonXPCClientIdentity(processIdentifier: 601, effectiveUserIdentifier: 501)
        let second = DaemonXPCClientIdentity(processIdentifier: 602, effectiveUserIdentifier: 502)
        _ = try await policy.claimInitialOwner(
            operationID: UUID(),
            proof: approvedManagementAuthorizationProof,
            client: first
        )
        let queuedGrant = try await policy.authorize(
            operationID: UUID(),
            operation: .changeLibraryConfiguration,
            target: "boot-profile:test",
            client: first
        )

        try await policy.revalidate(queuedGrant, client: first)
        _ = try await policy.claimInitialOwner(
            operationID: UUID(),
            proof: approvedManagementAuthorizationProof,
            client: second
        )

        await #expect(throws: ServiceError.managementOwnerMismatch) {
            try await policy.revalidate(queuedGrant, client: first)
        }
        let currentGrant = try await policy.authorize(
            operationID: UUID(),
            operation: .changeLibraryConfiguration,
            target: "boot-profile:test",
            client: second
        )
        try await policy.revalidate(currentGrant, client: second)
    }

    @Test("owner transfer rejects a former owner's request suspended in the real mutation queue")
    func ownerTransferRejectsQueuedRuntimeMutation() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let policy = ManagementOwnerPolicy(
            store: ManagementPolicyStore(databaseURL: root.appendingPathComponent("State/management.sqlite3")),
            verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
            accountResolver: FixedLocalAccountResolver.standard
        )
        let runtime = DaemonServiceRuntime(baseRoot: root, managementPolicy: policy)
        let first = DaemonXPCClientIdentity(processIdentifier: 611, effectiveUserIdentifier: 501)
        let second = DaemonXPCClientIdentity(processIdentifier: 612, effectiveUserIdentifier: 502)
        _ = await runtime.handle(
            DaemonXPCRequest(payload: .claimManagementOwner(.init(
                authorizationExternalForm: approvedManagementAuthorizationProof
            ))),
            client: first
        )
        try await runtime.beginHeldMutationForTesting()

        let tag = ImageTag(name: "must-not-commit")
        let queuedRequest = DaemonXPCRequest(payload: .mutateCatalogMetadata(.init(
            mutation: .upsertTag(tag)
        )))
        let queuedMutation = Task {
            await runtime.handle(queuedRequest, client: first)
        }
        for _ in 0..<100 where await runtime.mutationWaiterCountForTesting() == 0 {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await runtime.mutationWaiterCountForTesting() == 1)

        let transfer = await runtime.handle(
            DaemonXPCRequest(payload: .claimManagementOwner(.init(
                authorizationExternalForm: approvedManagementAuthorizationProof
            ))),
            client: second
        )
        #expect(transfer.failure == nil)
        await runtime.endHeldMutationForTesting()

        let rejected = await queuedMutation.value
        #expect(rejected.failure?.code == "managementOwnerMismatch")
        let emptyListing = await runtime.handle(
            DaemonXPCRequest(payload: .listCatalogMetadata(.init(kind: .tags))),
            client: second
        )
        guard case .success(.catalogMetadataListed(let emptyPage)) = emptyListing.result,
              case .tags(let emptyTags) = emptyPage.values else {
            Issue.record("Expected a typed empty tag page after stale mutation rejection")
            return
        }
        #expect(emptyTags.isEmpty)

        let accepted = await runtime.handle(
            DaemonXPCRequest(payload: .mutateCatalogMetadata(.init(
                mutation: .upsertTag(tag)
            ))),
            client: second
        )
        #expect(accepted.failure == nil)
        guard case .success(.catalogMetadataMutated(let receipt)) = accepted.result else {
            Issue.record("Expected the current owner's mutation receipt")
            return
        }
        #expect(receipt.recordIdentifier == tag.id.uuidString)
    }

    @Test("owner transfer rejects a queued user download source before persistence")
    func ownerTransferRejectsQueuedDownloadSourceMutation() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let policy = ManagementOwnerPolicy(
            store: ManagementPolicyStore(databaseURL: root.appendingPathComponent("State/management.sqlite3")),
            verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
            accountResolver: FixedLocalAccountResolver.standard
        )
        let runtime = DaemonServiceRuntime(
            baseRoot: root,
            downloadTransport: RejectingDownloadTransport(),
            managementPolicy: policy
        )
        let first = DaemonXPCClientIdentity(processIdentifier: 615, effectiveUserIdentifier: 501)
        let second = DaemonXPCClientIdentity(processIdentifier: 616, effectiveUserIdentifier: 502)
        _ = await runtime.handle(
            DaemonXPCRequest(payload: .claimManagementOwner(.init(
                authorizationExternalForm: approvedManagementAuthorizationProof
            ))),
            client: first
        )
        let listedRequest = DaemonXPCRequest(payload: .listDownloads(.init()))
        let listed = await runtime.handle(listedRequest, client: first)
        guard case .success(.downloadsListed(let initial)) = listed.result else {
            Issue.record("Expected an initial download listing")
            return
        }
        try await runtime.beginHeldMutationForTesting()

        let sourceID = UUID(uuidString: "7b000000-0000-0000-0000-000000000001")!
        let installRequest = DaemonXPCRequest(payload: .installUserTrustedDownloadSource(.init(
            sourceID: sourceID,
            displayName: "Queued owner source",
            sourceURL: URL(string: "https://downloads.example/queued.iso")!,
            provenanceURL: URL(string: "https://downloads.example/releases/queued")!,
            exactByteCount: 4_294_967_296,
            sha256: String(repeating: "e", count: 64),
            allowedRedirectHosts: ["downloads.example"],
            architecture: .x86_64,
            family: .custom,
            trustedAt: Date(timeIntervalSince1970: 1_800_000_000),
            confirmsLocalUserTrust: true,
            expectedRevision: initial.revision
        )))
        let queuedMutation = Task {
            await runtime.handle(installRequest, client: first)
        }
        for _ in 0..<100 where await runtime.mutationWaiterCountForTesting() == 0 {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await runtime.mutationWaiterCountForTesting() == 1)

        let transfer = await runtime.handle(
            DaemonXPCRequest(payload: .claimManagementOwner(.init(
                authorizationExternalForm: approvedManagementAuthorizationProof
            ))),
            client: second
        )
        #expect(transfer.failure == nil)
        await runtime.endHeldMutationForTesting()

        let rejected = await queuedMutation.value
        #expect(rejected.failure?.code == "managementOwnerMismatch")
        let secondListing = await runtime.handle(
            DaemonXPCRequest(payload: .listDownloads(.init())),
            client: second
        )
        guard case .success(.downloadsListed(let final)) = secondListing.result else {
            Issue.record("Expected a download listing after stale source rejection")
            return
        }
        #expect(!final.providers.contains(where: {
            $0.providerID == UserTrustedDownloadSourceInstallRequest.providerIDPrefix
                + sourceID.uuidString.lowercased()
        }))
    }

    @Test("a managed download can be cancelled after it blocks a maintenance reservation")
    func maintenanceWaitsForDownloads() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let policy = ManagementOwnerPolicy(
            store: ManagementPolicyStore(databaseURL: root.appendingPathComponent("State/management.sqlite3")),
            verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
            accountResolver: FixedLocalAccountResolver.standard
        )
        let transport = HeldMaintenanceTransport()
        let runtime = DaemonServiceRuntime(baseRoot: root, downloadTransport: transport, managementPolicy: policy)
        let owner = DaemonXPCClientIdentity(processIdentifier: 612, effectiveUserIdentifier: 501)
        let claim = await runtime.handle(DaemonXPCRequest(payload: .claimManagementOwner(.init(
            authorizationExternalForm: approvedManagementAuthorizationProof
        ))), client: owner)
        try #require(claim.failure == nil)
        let initial = await runtime.handle(DaemonXPCRequest(payload: .listDownloads(.init())), client: owner)
        guard case .success(.downloadsListed(let listing)) = initial.result else {
            Issue.record("Expected the initial download listing")
            return
        }
        let source = UserTrustedDownloadSourceInstallRequest(
            displayName: "Maintenance fixture", sourceURL: try #require(URL(string: "https://downloads.example/test.iso")),
            provenanceURL: try #require(URL(string: "https://downloads.example/releases")),
            exactByteCount: 2_048, sha256: String(repeating: "a", count: 64),
            allowedRedirectHosts: ["downloads.example"], architecture: .x86_64, family: .custom,
            trustedAt: Date(timeIntervalSince1970: 1_800_000_000), confirmsLocalUserTrust: true,
            expectedRevision: listing.revision
        )
        let install = DaemonXPCRequest(payload: .installUserTrustedDownloadSource(source))
        let installed = await runtime.handle(install, client: owner)
        guard case .success(.userTrustedDownloadSourceInstalled(let accepted)) = installed.result,
              let provider = accepted.listing.providers.first(where: { $0.providerID == source.providerID }),
              let artifact = provider.artifacts.first else {
            Issue.record("Expected the installed synthetic source")
            return
        }
        let request = DaemonXPCRequest(payload: .createDownloadJob(.init(
            providerID: provider.providerID, providerVersion: provider.version, artifactID: artifact.id,
            destinationMode: .downloadOnly, automaticallyImport: false, expectedRevision: accepted.listing.revision
        )))
        let result = await runtime.handle(request, client: owner)
        guard case .success(.downloadJobCreated(let job)) = result.result else {
            Issue.record("Expected a queued download")
            return
        }
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while !(await transport.entered), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(await transport.entered)
        func maintenanceRequest() -> DaemonXPCRequest {
            DaemonXPCRequest(payload: .stop(.init(reason: "helperMaintenance", gracePeriod: 1, holdForMaintenance: true)))
        }
        let denied = await runtime.handle(maintenanceRequest(), client: owner)
        #expect(denied.failure?.code == "busy")
        let cancel = DaemonXPCRequest(payload: .controlDownloadJob(.init(
            jobID: request.commandID, action: .cancel, expectedRevision: job.listing.revision
        )))
        let cancelled = await runtime.handle(cancel, client: owner)
        try #require(cancelled.failure == nil)
        let drained = ContinuousClock.now.advanced(by: .seconds(10))
        while ContinuousClock.now < drained {
            let attempt = await runtime.handle(maintenanceRequest(), client: owner)
            if case .success(.serverStopped) = attempt.result {
                #expect(await transport.finished)
                return
            }
            try #require(attempt.failure?.code == "busy")
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("A drained download still blocked maintenance")
    }

    @Test("helper maintenance stop atomically blocks later privileged work")
    func helperMaintenanceReservationBlocksNewWork() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let policy = ManagementOwnerPolicy(
            store: ManagementPolicyStore(databaseURL: root.appendingPathComponent("State/management.sqlite3")),
            verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
            accountResolver: FixedLocalAccountResolver.standard
        )
        let runtime = DaemonServiceRuntime(baseRoot: root, managementPolicy: policy)
        let owner = DaemonXPCClientIdentity(processIdentifier: 613, effectiveUserIdentifier: 501)
        _ = await runtime.handle(
            DaemonXPCRequest(payload: .claimManagementOwner(.init(
                authorizationExternalForm: approvedManagementAuthorizationProof
            ))),
            client: owner
        )

        let maintenance = DaemonXPCRequest(payload: .stop(.init(
            reason: "helperMaintenance",
            gracePeriod: 1,
            holdForMaintenance: true
        )))
        let maintenanceResponse = await runtime.handle(maintenance, client: owner)
        #expect(maintenanceResponse.failure == nil)
        guard case let .serverStopped(stopped) = try maintenanceResponse.successPayload(for: maintenance) else {
            Issue.record("Expected explicit Stop evidence")
            return
        }
        #expect(stopped.state == .stopped)
        #expect(stopped.sessions == .available(value: [], observedAt: stopped.updatedAt))
        #expect(stopped.activeTransferCount.availability == .available)
        #expect(stopped.activeTransferCount.value == 0)

        let mutation = DaemonXPCRequest(payload: .mutateCatalogMetadata(.init(
            mutation: .upsertTag(ImageTag(name: "must-not-enter"))
        )))
        let rejected = await runtime.handle(mutation, client: owner)
        #expect(rejected.failure?.code == "maintenanceInProgress")

        let snapshotRequest = DaemonXPCRequest(payload: .snapshot(.init()))
        let snapshotResponse = await runtime.handle(snapshotRequest, client: owner)
        #expect(snapshotResponse.failure == nil)
        guard case let .snapshot(current) = try snapshotResponse.successPayload(for: snapshotRequest) else {
            Issue.record("Expected an ordinary snapshot")
            return
        }
        #expect(current.sessions.availability == .unavailable)
        #expect(current.sessions.value == nil)
    }

    @Test("start uses local-user authority without a stored owner and rejects a non-matching owner")
    func daemonMutationGate() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ManagementPolicyStore(databaseURL: root.appendingPathComponent("State/management.sqlite3"))
        let policy = ManagementOwnerPolicy(
            store: store,
            verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
            accountResolver: FixedLocalAccountResolver.standard
        )
        let runtime = DaemonServiceRuntime(baseRoot: root, managementPolicy: policy)
        let owner = DaemonXPCClientIdentity(processIdentifier: 80, effectiveUserIdentifier: 501)
        let other = DaemonXPCClientIdentity(processIdentifier: 81, effectiveUserIdentifier: 502)
        let start = DaemonXPCRequest(
            payload: .start(DaemonStartPayload(
                interfaceName: "definitely-not-an-interface",
                address: "192.0.2.10"
            ))
        )

        // Local-user authority: without a stored owner, start proceeds past
        // authorization and fails at the interface boundary before any
        // listener work.
        let beforeClaim = await runtime.handle(start, client: owner)
        #expect(beforeClaim.failure?.message.contains("not active") == true)

        let claim = DaemonXPCRequest(
            payload: .claimManagementOwner(ManagementOwnerClaim(
                authorizationExternalForm: approvedManagementAuthorizationProof
            ))
        )
        let claimed = await runtime.handle(claim, client: owner)
        #expect(claimed.failure == nil)

        let otherStart = DaemonXPCRequest(
            payload: start.payload
        )
        let rejectedOther = await runtime.handle(otherStart, client: other)
        #expect(rejectedOther.failure?.code == "managementOwnerMismatch")

        let ownerStart = DaemonXPCRequest(
            payload: start.payload
        )
        let rejectedInterface = await runtime.handle(ownerStart, client: owner)
        #expect(rejectedInterface.failure?.message.contains("not active") == true)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("TFTP").path))
    }

    @Test("sensitive telemetry reads use local-user authority and reject a non-matching owner")
    func sensitiveTelemetryReadGate() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let policy = ManagementOwnerPolicy(
            store: ManagementPolicyStore(databaseURL: root.appendingPathComponent("State/management.sqlite3")),
            verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
            accountResolver: FixedLocalAccountResolver.standard
        )
        let runtime = DaemonServiceRuntime(baseRoot: root, managementPolicy: policy)
        let owner = DaemonXPCClientIdentity(processIdentifier: 82, effectiveUserIdentifier: 501)
        let other = DaemonXPCClientIdentity(processIdentifier: 83, effectiveUserIdentifier: 502)

        let ownerlessSnapshot = await runtime.handle(
            DaemonXPCRequest(payload: .snapshot(.init())),
            client: owner
        )
        // Local-user authority: without a stored owner, sensitive reads by
        // the authenticated caller succeed.
        #expect(ownerlessSnapshot.failure == nil)

        _ = await runtime.handle(
            DaemonXPCRequest(payload: .claimManagementOwner(.init(
                authorizationExternalForm: approvedManagementAuthorizationProof
            ))),
            client: owner
        )
        let ownerSnapshot = await runtime.handle(
            DaemonXPCRequest(payload: .snapshot(.init())),
            client: owner
        )
        #expect(ownerSnapshot.failure == nil)

        for payload in [
            DaemonXPCRequestPayload.snapshot(.init()),
            .listServiceEvents(.init()),
            .listCatalogMetadata(.init(kind: .sessions)),
        ] {
            let response = await runtime.handle(DaemonXPCRequest(payload: payload), client: other)
            #expect(response.failure?.code == "managementOwnerMismatch")
        }
    }

    @Test("diagnostics requests use local-user authority and reject a non-matching owner")
    func diagnosticsRequestRequiresStableOwner() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let policy = ManagementOwnerPolicy(
            store: ManagementPolicyStore(databaseURL: root.appendingPathComponent("State/management.sqlite3")),
            verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
            accountResolver: FixedLocalAccountResolver.standard
        )
        let runtime = DaemonServiceRuntime(baseRoot: root, managementPolicy: policy)
        let owner = DaemonXPCClientIdentity(processIdentifier: 83, effectiveUserIdentifier: 501)
        let other = DaemonXPCClientIdentity(processIdentifier: 84, effectiveUserIdentifier: 502)
        let diagnosticsPayload = DaemonDiagnosticPayload(
            selectedInterface: "en0",
            address: "10.0.0.22",
            httpPort: 8_080
        )

        let ownerless = await runtime.handle(
            DaemonXPCRequest(payload: .diagnostics(diagnosticsPayload)),
            client: owner
        )
        #expect(ownerless.failure == nil)

        let claimed = await runtime.handle(
            DaemonXPCRequest(
                payload: .claimManagementOwner(.init(authorizationExternalForm: approvedManagementAuthorizationProof))
            ),
            client: owner
        )
        #expect(claimed.failure == nil)
        let claimedOwner = try await policy.owner()
        #expect(claimedOwner != nil)
        #expect(claimedOwner?.userIdentifier == 501)

        let rejectedByOther = await runtime.handle(
            DaemonXPCRequest(payload: .diagnostics(diagnosticsPayload)),
            client: other
        )
        #expect(rejectedByOther.failure?.code == "managementOwnerMismatch")

        let acceptedRequest = DaemonXPCRequest(payload: .diagnostics(diagnosticsPayload))
        let accepted = await runtime.handle(acceptedRequest, client: owner)
        #expect(accepted.failure == nil)
        guard case .success(.diagnosticsCompleted(_)) = accepted.result else {
            Issue.record("Expected a typed diagnostics response")
            return
        }
        try accepted.validate(for: acceptedRequest)
    }

    @Test("library source XPC contracts protect opaque bookmark grants with owner policy")
    func librarySourceMutationGate() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ManagementPolicyStore(databaseURL: root.appendingPathComponent("State/management.sqlite3"))
        let policy = ManagementOwnerPolicy(
            store: store,
            verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
            accountResolver: FixedLocalAccountResolver.standard
        )
        let runtime = DaemonServiceRuntime(baseRoot: root, managementPolicy: policy)
        let owner = DaemonXPCClientIdentity(processIdentifier: 90, effectiveUserIdentifier: 501)
        let other = DaemonXPCClientIdentity(processIdentifier: 91, effectiveUserIdentifier: 502)
        let source = LibrarySource(
            name: "Install media",
            bookmarkData: Data("opaque-bookmark".utf8),
            folderDisplayHint: "Install Media",
            createdAt: Date(timeIntervalSince1970: 1_800_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_800_000_001)
        )
        let upsertPayload = DaemonXPCRequestPayload.upsertLibrarySource(
            LibrarySourceUpsertRequest(source: source)
        )

        let beforeClaim = await runtime.handle(
            DaemonXPCRequest(payload: upsertPayload),
            client: owner
        )
        // Local-user authority: without a stored owner the authenticated
        // caller may configure library sources; the library root is created
        // and the source persists.
        #expect(beforeClaim.failure == nil)
        guard case .success(.librarySourceUpserted) = beforeClaim.result else {
            Issue.record("Expected a local-user library-source upsert response")
            return
        }

        _ = await runtime.handle(
            DaemonXPCRequest(
                payload: .claimManagementOwner(ManagementOwnerClaim(
                    authorizationExternalForm: approvedManagementAuthorizationProof
                ))
            ),
            client: owner
        )
        let rejectedOther = await runtime.handle(
            DaemonXPCRequest(payload: upsertPayload),
            client: other
        )
        #expect(rejectedOther.failure?.code == "managementOwnerMismatch")

        let accepted = await runtime.handle(
            DaemonXPCRequest(payload: upsertPayload),
            client: owner
        )
        #expect(accepted.failure == nil)
        guard case .success(.librarySourceUpserted(let acceptedListing)) = accepted.result,
              let persistedSource = acceptedListing.sources.first else {
            Issue.record("Expected a typed library-source upsert response")
            return
        }
        #expect(persistedSource.name == source.name)

        let listed = await runtime.handle(
            DaemonXPCRequest(payload: .listLibrarySources(.init())),
            client: other
        )
        #expect(listed.failure?.code == "managementOwnerMismatch")

        let ownerListingResponse = await runtime.handle(
            DaemonXPCRequest(payload: .listLibrarySources(.init())),
            client: owner
        )
        #expect(ownerListingResponse.failure == nil)
        guard case .success(.librarySourcesListed(let ownerListing)) = ownerListingResponse.result else {
            Issue.record("Expected a typed library-source listing response")
            return
        }
        #expect(ownerListing.sources == [persistedSource])

        let rejectedRemoval = await runtime.handle(
            DaemonXPCRequest(
                payload: .removeLibrarySource(LibrarySourceRemovalRequest(sourceID: source.id))
            ),
            client: other
        )
        #expect(rejectedRemoval.failure?.code == "managementOwnerMismatch")
    }

    @Test("recipe-pack lifecycle uses local-user authority and rejects a non-matching stored owner")
    func recipePackLifecycleGate() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let policy = ManagementOwnerPolicy(
            store: ManagementPolicyStore(databaseURL: root.appendingPathComponent("State/management.sqlite3")),
            verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
            accountResolver: FixedLocalAccountResolver.standard
        )
        let runtime = DaemonServiceRuntime(baseRoot: root, managementPolicy: policy)
        let owner = DaemonXPCClientIdentity(processIdentifier: 93, effectiveUserIdentifier: 501)
        let other = DaemonXPCClientIdentity(processIdentifier: 94, effectiveUserIdentifier: 502)
        let version = try #require(SemanticVersion("1.0.0"))
        let invalidArchive = RecipePackArchive(
            canonicalManifest: Data("{}".utf8),
            manifestSHA256: String(repeating: "0", count: 64),
            signatureAlgorithm: .ed25519,
            keyID: "publisher-key",
            signature: Data(repeating: 1, count: 64)
        )
        let operations: [DaemonXPCRequestPayload] = [
            .listRecipePacks(.init()),
            .installRecipePack(.init(archive: invalidArchive, expectedRevision: 0)),
            .activateRecipePack(.init(packID: "org.example.pack", version: version, expectedRevision: 0)),
            .rollbackRecipePack(.init(expectedRevision: 0)),
            .removeRecipePack(.init(packID: "org.example.pack", version: version, expectedRevision: 0)),
        ]

        // Local-user authority: without a stored owner, recipe-pack work is
        // authorized for the authenticated caller. The listing succeeds and
        // catalogue state may be created; mutation requests fail on their own
        // validation, never on a missing management owner.
        let ownerlessListing = await runtime.handle(
            DaemonXPCRequest(payload: .listRecipePacks(.init())),
            client: owner
        )
        #expect(ownerlessListing.failure == nil)

        for payload in operations.dropFirst() {
            let response = await runtime.handle(DaemonXPCRequest(payload: payload), client: owner)
            #expect(response.failure?.code != "authorizationRequired")
            #expect(response.failure?.code != "managementOwnerMismatch")
        }

        _ = await runtime.handle(
            DaemonXPCRequest(payload: .claimManagementOwner(.init(
                authorizationExternalForm: approvedManagementAuthorizationProof
            ))),
            client: owner
        )

        for payload in operations {
            let response = await runtime.handle(DaemonXPCRequest(payload: payload), client: other)
            #expect(response.failure?.code == "managementOwnerMismatch")
        }

        let listed = await runtime.handle(
            DaemonXPCRequest(payload: .listRecipePacks(.init())),
            client: owner
        )
        #expect(listed.failure == nil)
        guard case .success(.recipePacksListed(let listing)) = listed.result else {
            Issue.record("Expected an owner-authorized recipe-pack listing")
            return
        }
        #expect(listing.active?.packID == RecipePackManifest.builtInCore.packID)
    }

    @Test("metadata listing without a library rejects a stale revision cursor")
    func emptyCatalogRejectsStaleMetadataCursor() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let runtime = DaemonServiceRuntime(baseRoot: root)
        let client = DaemonXPCClientIdentity(processIdentifier: 91, effectiveUserIdentifier: 501)
        let request = DaemonXPCRequest(payload: .listCatalogMetadata(.init(
            kind: .profiles,
            cursor: .init(kind: .profiles, revision: 1, offset: 4)
        )))

        let response = await runtime.handle(request, client: client)

        #expect(response.failure?.code == "invalidRequest")
        #expect(response.failure?.message.contains("catalog changed") == true)
    }

    @Test("catalog metadata XPC mutations and bulk outcomes are owner-gated, durable, and restart-safe")
    func catalogMetadataMutationGateAndRestartRoundTrip() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let policyURL = root.appendingPathComponent("State/management.sqlite3")
        let policy = ManagementOwnerPolicy(
            store: ManagementPolicyStore(databaseURL: policyURL),
            verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
            accountResolver: FixedLocalAccountResolver.standard
        )
        let libraryRoot = root.appendingPathComponent("Library", isDirectory: true)
        let imageID = UUID(uuidString: "3AA4DDA2-33D3-4911-819E-4B287E266281")!
        let importedAt = Date(timeIntervalSince1970: 1_800_001_000)
        let image = ManagedBootImage(
            id: imageID,
            originalFilename: "ubuntu.iso",
            storedFilename: "\(imageID.uuidString).iso",
            byteCount: 4_096,
            sha256: String(repeating: "d", count: 64),
            importedAt: importedAt,
            classification: ISOClassification(
                family: .ubuntu,
                displayName: "Ubuntu 24.04 LTS",
                version: "24.04",
                architecture: .x86_64,
                supportedFirmware: [.bios, .uefiX64],
                requiredRelativePaths: ["casper/vmlinuz", "casper/initrd"],
                recipeID: "org.pxestudio.ubuntu.lts",
                kernelArguments: ["ip=dhcp", "boot=casper"]
            ),
            state: .ready
        )
        try await CatalogStore(catalogURL: libraryRoot.appendingPathComponent("catalog.sqlite3"))
            .save(ImageCatalog(revision: 1, images: [image]))

        let runtime = DaemonServiceRuntime(baseRoot: root, managementPolicy: policy)
        let owner = DaemonXPCClientIdentity(processIdentifier: 92, effectiveUserIdentifier: 501)
        let listingResponse = await runtime.handle(
            DaemonXPCRequest(payload: .listCatalogMetadata(.init())),
            client: owner
        )
        guard case .success(.catalogMetadataListed(let initial)) = listingResponse.result,
              case .profiles(let initialProfiles) = initial.values,
              var profile = initialProfiles.first else {
            Issue.record("Expected the automatically provisioned persistent profile")
            return
        }
        profile.isEnabled = false
        profile.isDefault = false
        profile.updatedAt = importedAt.addingTimeInterval(1)
        let mutationPayload = DaemonXPCRequestPayload.mutateCatalogMetadata(
            .init(mutation: .upsertProfile(profile))
        )
        let beforeClaim = await runtime.handle(
            DaemonXPCRequest(payload: mutationPayload),
            client: owner
        )
        // Local-user authority: without a stored owner the authenticated
        // caller may mutate catalog metadata; the mutation is applied.
        guard case .success(.catalogMetadataMutated(let mutated)) = beforeClaim.result else {
            Issue.record("Expected a local-user catalog metadata mutation response")
            return
        }
        #expect(mutated.kind == .profiles)
        #expect(mutated.recordIdentifier == profile.id.uuidString)
        #expect(mutated.action == .upsert)
        profile.revision += 1

        _ = await runtime.handle(
            DaemonXPCRequest(payload: .claimManagementOwner(.init(
                authorizationExternalForm: approvedManagementAuthorizationProof
            ))),
            client: owner
        )
        let forgedSession = ClientSession(
            client: ClientIdentity(macAddress: try MACAddress("02:00:00:00:00:92")),
            startedAt: importedAt,
            stage: .discovered
        )
        let rejectedSystemMutation = await runtime.handle(
            DaemonXPCRequest(payload: .mutateCatalogMetadata(.init(
                mutation: .upsertSession(forgedSession)
            ))),
            client: owner
        )
        #expect(rejectedSystemMutation.failure?.code == "invalidRequest")
        #expect(rejectedSystemMutation.failure?.message.contains("daemon-owned") == true)

        let category = ImageCategory(name: "Gaming", createdAt: importedAt, updatedAt: importedAt)
        let tag = ImageTag(name: "Lab", createdAt: importedAt, updatedAt: importedAt)
        for mutation in [
            CatalogMetadataMutation.upsertCategory(category),
            .upsertTag(tag),
        ] {
            let response = await runtime.handle(
                DaemonXPCRequest(payload: .mutateCatalogMetadata(.init(mutation: mutation))),
                client: owner
            )
            #expect(response.failure == nil)
        }

        let bulkRequest = DaemonXPCRequest(payload: .bulkMutateImageMetadata(.init(
            imageIDs: [imageID],
            categoryMode: .add,
            categoryIDs: [category.id],
            tagMode: .replace,
            tagIDs: [tag.id]
        )))
        let rejectedBulk = await runtime.handle(bulkRequest, client: .init(
            processIdentifier: 93,
            effectiveUserIdentifier: 502
        ))
        #expect(rejectedBulk.failure?.code == "managementOwnerMismatch")

        let acceptedBulk = await runtime.handle(bulkRequest, client: owner)
        guard case .success(.imageMetadataBulkMutated(let bulkResult)) = acceptedBulk.result else {
            Issue.record("Expected a typed image-metadata bulk response")
            return
        }
        #expect(bulkResult.commandID == bulkRequest.commandID)
        #expect(bulkResult.outcomes.map(\.status) == [.succeeded])
        #expect(bulkResult.outcomes.first?.categoryCount == 1)
        #expect(bulkResult.outcomes.first?.tagCount == 1)
        #expect(await runtime.handle(bulkRequest, client: owner) == acceptedBulk)

        let snapshotResponse = await runtime.handle(
            DaemonXPCRequest(payload: .snapshot(.init())),
            client: owner
        )
        guard case .success(.snapshot(let serviceSnapshot)) = snapshotResponse.result else {
            Issue.record("Expected a service snapshot after metadata mutation: \(String(describing: snapshotResponse.failure))")
            return
        }
        #expect(serviceSnapshot.profiles == [profile])
        #expect(serviceSnapshot.sessions.availability == .unavailable)
        #expect(serviceSnapshot.sessions.value == nil)

        let reopenedRuntime = DaemonServiceRuntime(
            baseRoot: root,
            managementPolicy: ManagementOwnerPolicy(
                store: ManagementPolicyStore(databaseURL: policyURL),
                verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
                accountResolver: FixedLocalAccountResolver.standard
            )
        )
        let reopenedResponse = await reopenedRuntime.handle(
            DaemonXPCRequest(payload: .snapshot(.init())),
            client: owner
        )
        guard case .success(.snapshot(let reopened)) = reopenedResponse.result else {
            Issue.record("Expected a reopened service snapshot")
            return
        }
        #expect(reopened.profiles == [profile])
        #expect(reopened.revision >= serviceSnapshot.revision)

        let categoryMembershipResponse = await reopenedRuntime.handle(
            DaemonXPCRequest(payload: .listCatalogMetadata(.init(kind: .categoryMemberships))),
            client: owner
        )
        let tagMembershipResponse = await reopenedRuntime.handle(
            DaemonXPCRequest(payload: .listCatalogMetadata(.init(kind: .tagMemberships))),
            client: owner
        )
        guard case .success(.catalogMetadataListed(let categoryPage)) = categoryMembershipResponse.result,
              case .categoryMemberships(let categoryMemberships) = categoryPage.values,
              case .success(.catalogMetadataListed(let tagPage)) = tagMembershipResponse.result,
              case .tagMemberships(let tagMemberships) = tagPage.values else {
            Issue.record("Expected durable image metadata memberships after restart")
            return
        }
        #expect(categoryMemberships.map(\.imageID) == [imageID])
        #expect(categoryMemberships.map(\.categoryID) == [category.id])
        #expect(tagMemberships.map(\.imageID) == [imageID])
        #expect(tagMemberships.map(\.tagID) == [tag.id])
    }

    @Test("official download listing and job creation use local-user authority and reject a non-matching owner")
    func downloadRuntimeGate() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let policyURL = root.appendingPathComponent("State/management.sqlite3")
        let store = ManagementPolicyStore(databaseURL: policyURL)
        let policy = ManagementOwnerPolicy(
            store: store,
            verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
            accountResolver: FixedLocalAccountResolver.standard
        )
        let runtime = DaemonServiceRuntime(
            baseRoot: root,
            downloadTransport: RejectingDownloadTransport(),
            managementPolicy: policy
        )
        let owner = DaemonXPCClientIdentity(processIdentifier: 120, effectiveUserIdentifier: 501)
        let other = DaemonXPCClientIdentity(processIdentifier: 121, effectiveUserIdentifier: 502)

        // Local-user authority: without a stored owner, the authenticated
        // caller may list official downloads.
        let ownerless = await runtime.handle(
            DaemonXPCRequest(payload: .listDownloads(.init())),
            client: owner
        )
        #expect(ownerless.failure == nil)

        _ = await runtime.handle(
            DaemonXPCRequest(payload: .claimManagementOwner(.init(
                authorizationExternalForm: approvedManagementAuthorizationProof
            ))),
            client: owner
        )
        let rejected = await runtime.handle(
            DaemonXPCRequest(payload: .listDownloads(.init())),
            client: other
        )
        #expect(rejected.failure?.code == "managementOwnerMismatch")

        let listedRequest = DaemonXPCRequest(payload: .listDownloads(.init()))
        let listed = await runtime.handle(listedRequest, client: owner)
        guard case .success(.downloadsListed(let listing)) = listed.result,
              let provider = listing.providers.first,
              let artifact = provider.artifacts.first else {
            Issue.record("Expected the verified built-in download provider")
            return
        }
        try listed.validate(for: listedRequest)

        let sourceID = UUID(uuidString: "79000000-0000-0000-0000-000000000001")!
        let installPayload = UserTrustedDownloadSourceInstallRequest(
            sourceID: sourceID,
            displayName: "Owner-approved custom ISO",
            sourceURL: URL(string: "https://downloads.example/owner-approved.iso")!,
            provenanceURL: URL(string: "https://downloads.example/releases/owner-approved")!,
            exactByteCount: 4_294_967_296,
            sha256: String(repeating: "c", count: 64),
            allowedRedirectHosts: ["downloads.example"],
            architecture: .x86_64,
            family: .custom,
            trustedAt: Date(timeIntervalSince1970: 1_800_000_000),
            confirmsLocalUserTrust: true,
            expectedRevision: listing.revision
        )
        let rejectedSourceInstall = await runtime.handle(
            DaemonXPCRequest(payload: .installUserTrustedDownloadSource(installPayload)),
            client: other
        )
        #expect(rejectedSourceInstall.failure?.code == "managementOwnerMismatch")

        let installRequest = DaemonXPCRequest(payload: .installUserTrustedDownloadSource(installPayload))
        let installedSource = await runtime.handle(installRequest, client: owner)
        guard case .success(.userTrustedDownloadSourceInstalled(let installedSourceResult)) = installedSource.result else {
            Issue.record("Expected an owner-authorized user download source installation")
            return
        }
        try installedSource.validate(for: installRequest)
        #expect(installedSourceResult.listing.providers.contains(where: {
            $0.providerID == installPayload.providerID && $0.trustTier == .userTrusted
        }))
        #expect(try await store.auditLog().contains(where: {
            $0.operationID == installRequest.commandID && $0.operation == .manageDownloads
        }))

        let reopenedRuntime = DaemonServiceRuntime(
            baseRoot: root,
            downloadTransport: RejectingDownloadTransport(),
            managementPolicy: policy
        )
        let restartedListRequest = DaemonXPCRequest(payload: .listDownloads(.init()))
        let restartedList = await reopenedRuntime.handle(restartedListRequest, client: owner)
        guard case .success(.downloadsListed(let restartedListing)) = restartedList.result else {
            Issue.record("Expected user download source state to survive daemon restart")
            return
        }
        #expect(restartedListing.providers.contains(where: { $0.providerID == installPayload.providerID }))

        let removeSourceRequest = DaemonXPCRequest(payload: .removeUserTrustedDownloadSource(.init(
            sourceID: sourceID,
            expectedRevision: restartedListing.revision
        )))
        let removedSource = await reopenedRuntime.handle(removeSourceRequest, client: owner)
        guard case .success(.userTrustedDownloadSourceRemoved(let removedSourceResult)) = removedSource.result else {
            Issue.record("Expected an owner-authorized user download source removal")
            return
        }
        try removedSource.validate(for: removeSourceRequest)
        #expect(!removedSourceResult.listing.providers.contains(where: { $0.providerID == installPayload.providerID }))

        let createRequest = DaemonXPCRequest(payload: .createDownloadJob(.init(
            providerID: provider.providerID,
            providerVersion: provider.version,
            artifactID: artifact.id,
            automaticallyImport: false,
            expectedRevision: removedSourceResult.listing.revision
        )))
        let created = await runtime.handle(createRequest, client: owner)
        guard case .success(.downloadJobCreated(let result)) = created.result else {
            Issue.record("Expected a typed download creation result: \(String(describing: created.failure))")
            return
        }
        try created.validate(for: createRequest)
        #expect(result.commandID == createRequest.commandID)
        #expect(result.listing.jobs.contains(where: { $0.id == createRequest.commandID }))
        #expect(try await store.auditLog().contains(where: {
            $0.operationID == createRequest.commandID && $0.operation == .manageDownloads
        }))
    }

    @Test("qualification evidence acceptance and revocation stay owner-gated and durable")
    func qualificationEvidenceTransactionsAreOwnerGatedAndDurable() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ManagementPolicyStore(databaseURL: root.appendingPathComponent("State/management.sqlite3"))
        let policy = ManagementOwnerPolicy(
            store: store,
            verifier: FixedManagementVerifier(expectedProof: approvedManagementAuthorizationProof),
            accountResolver: FixedLocalAccountResolver.standard
        )
        let runtime = DaemonServiceRuntime(baseRoot: root, managementPolicy: policy)
        let owner = DaemonXPCClientIdentity(processIdentifier: 700, effectiveUserIdentifier: 501)
        let other = DaemonXPCClientIdentity(processIdentifier: 701, effectiveUserIdentifier: 502)
        _ = await runtime.handle(
            DaemonXPCRequest(payload: .claimManagementOwner(.init(
                authorizationExternalForm: approvedManagementAuthorizationProof
            ))),
            client: owner
        )

        let record = try qualificationEvidenceFixture()
        let acceptRequest = DaemonXPCRequest(payload: .acceptQualificationEvidence(.init(record: record)))
        let rejected = await runtime.handle(acceptRequest, client: other)
        #expect(rejected.failure?.code == "managementOwnerMismatch")

        let accepted = await runtime.handle(acceptRequest, client: owner)
        guard case .success(.qualificationEvidenceAccepted(let acceptedRecord)) = accepted.result else {
            Issue.record("Expected owner-authorized qualification evidence acceptance: \(String(describing: accepted.failure))")
            return
        }
        #expect(acceptedRecord == record)
        try accepted.validate(for: acceptRequest)

        var q1Record = record
        q1Record.id = UUID()
        q1Record.gate = .q1
        q1Record.dimensions.generationID = UUID()
        let acceptQ1Request = DaemonXPCRequest(payload: .acceptQualificationEvidence(.init(
            record: q1Record
        )))
        let acceptedQ1 = await runtime.handle(acceptQ1Request, client: owner)
        guard case .success(.qualificationEvidenceAccepted) = acceptedQ1.result else {
            Issue.record("Expected the second exact campaign gate to be accepted.")
            return
        }

        let campaign = QualificationCampaignRecord(
            id: try #require(record.dimensions.campaignID),
            displayName: "Owner-gated Ubuntu campaign",
            evidenceRecordIDs: [record.id, q1Record.id],
            authorityID: "helper"
        )
        let acceptCampaignRequest = DaemonXPCRequest(payload: .acceptQualificationCampaign(.init(
            campaign: campaign
        )))
        let rejectedCampaign = await runtime.handle(acceptCampaignRequest, client: other)
        #expect(rejectedCampaign.failure?.code == "managementOwnerMismatch")
        let acceptedCampaign = await runtime.handle(acceptCampaignRequest, client: owner)
        guard case .success(.qualificationCampaignAccepted(let campaignResult)) = acceptedCampaign.result else {
            Issue.record("Expected owner-authorized campaign acceptance.")
            return
        }
        #expect(campaignResult == campaign)
        try acceptedCampaign.validate(for: acceptCampaignRequest)

        let listRequest = DaemonXPCRequest(payload: .listQualificationAuthority(.init()))
        let listed = await runtime.handle(listRequest, client: owner)
        guard case .success(.qualificationAuthorityListed(let authoritySnapshot)) = listed.result else {
            Issue.record("Expected a typed qualification authority snapshot.")
            return
        }
        #expect(authoritySnapshot.records.count == 2)
        #expect(authoritySnapshot.campaigns == [campaign])
        try listed.validate(for: listRequest)

        let revokeCampaignRequest = DaemonXPCRequest(payload: .revokeQualificationCampaign(.init(
            id: campaign.id,
            reason: "Campaign route withdrawn."
        )))
        let revokedCampaignResponse = await runtime.handle(revokeCampaignRequest, client: owner)
        guard case .success(.qualificationCampaignRevoked(let revokedCampaign)) = revokedCampaignResponse.result else {
            Issue.record("Expected owner-authorized campaign revocation.")
            return
        }
        #expect(revokedCampaign.status == .revoked)
        try revokedCampaignResponse.validate(for: revokeCampaignRequest)

        let revokeRequest = DaemonXPCRequest(payload: .revokeQualificationEvidence(.init(
            id: record.id,
            reason: "The qualification generation was superseded."
        )))
        let revoked = await runtime.handle(revokeRequest, client: owner)
        guard case .success(.qualificationEvidenceRevoked(let revokedRecord)) = revoked.result else {
            Issue.record("Expected owner-authorized qualification evidence revocation: \(String(describing: revoked.failure))")
            return
        }
        #expect(revokedRecord.status == .revoked)
        try revoked.validate(for: revokeRequest)

        let reopened = try QualificationEvidenceAuthority(
            databaseURL: root.appendingPathComponent("State/qualification-evidence.json")
        )
        let persisted = try #require(await reopened.list().first(where: { $0.id == revokedRecord.id }))
        #expect(persisted.id == revokedRecord.id)
        #expect(persisted.status == .revoked)
        #expect(persisted.revocationReason == revokedRecord.revocationReason)
        #expect(persisted.dimensions == revokedRecord.dimensions)
        #expect(await reopened.listCampaigns().first?.status == .revoked)
        #expect(try await store.auditLog().contains(where: {
            $0.operationID == acceptRequest.commandID && $0.operation == .manageQualificationEvidence
        }))
        #expect(try await store.auditLog().contains(where: {
            $0.operationID == revokeRequest.commandID && $0.operation == .manageQualificationEvidence
        }))
        #expect(try await store.auditLog().contains(where: {
            $0.operationID == acceptCampaignRequest.commandID
                && $0.operation == .manageQualificationEvidence
        }))
        #expect(try await store.auditLog().contains(where: {
            $0.operationID == revokeCampaignRequest.commandID
                && $0.operation == .manageQualificationEvidence
        }))
    }
}

private actor HeldMaintenanceTransport: DownloadTransport {
    private(set) var entered = false
    private(set) var finished = false

    func transfer(
        _: DownloadTransferRequest,
        progress _: @escaping @Sendable (Int64) -> Void
    ) async throws -> DownloadTransferResult {
        entered = true
        defer { finished = true }
        try await Task.sleep(for: .seconds(20))
        throw DownloadTransportError.cancelled
    }
}

private struct RejectingDownloadTransport: DownloadTransport {
    func transfer(
        _: DownloadTransferRequest,
        progress _: @escaping @Sendable (Int64) -> Void
    ) async throws -> DownloadTransferResult {
        throw DownloadTransportError.invalidResponse("Synthetic offline transport.")
    }
}

private struct FixedManagementVerifier: ManagementAuthorizationVerifying {
    let expectedProof: Data

    func verifyInitialOwnerProof(_ proof: Data, callerUserIdentifier: UInt32) throws -> String {
        guard proof.count == expectedProof.count, callerUserIdentifier > 0 else {
            throw ServiceError.invalidConfiguration("Synthetic authorization rejected.")
        }
        guard proof == expectedProof else {
            throw ServiceError.invalidConfiguration("Synthetic authorization rejected.")
        }
        return "test-explicit-authorization"
    }
}

private struct FixedLocalAccountResolver: LocalAccountIdentityResolving {
    static let firstIdentity = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    static let secondIdentity = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
    static let standard = Self(identities: [501: firstIdentity, 502: secondIdentity])

    let identities: [UInt32: UUID]

    func accountIdentifier(for userIdentifier: UInt32) throws -> UUID {
        guard let identifier = identities[userIdentifier] else {
            throw ServiceError.managementOwnerMismatch
        }
        return identifier
    }
}

private final class MutableLocalAccountResolver: LocalAccountIdentityResolving, @unchecked Sendable {
    private let lock = NSLock()
    private var identities: [UInt32: UUID]

    init(_ identities: [UInt32: UUID]) {
        self.identities = identities
    }

    func set(_ identifier: UUID?, for userIdentifier: UInt32) {
        lock.withLock { identities[userIdentifier] = identifier }
    }

    func accountIdentifier(for userIdentifier: UInt32) throws -> UUID {
        try lock.withLock {
            guard let identifier = identities[userIdentifier] else {
                throw ServiceError.managementOwnerMismatch
            }
            return identifier
        }
    }
}

private func policySchemaVersion(at databaseURL: URL) throws -> Int32 {
    var database: OpaquePointer?
    guard sqlite3_open_v2(databaseURL.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
          let database else {
        throw ServiceError.catalogCorrupt("Could not open the policy database in the test.")
    }
    defer { sqlite3_close_v2(database) }
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(database, "PRAGMA user_version", -1, &statement, nil) == SQLITE_OK,
          let statement else {
        throw ServiceError.catalogCorrupt("Could not inspect the policy schema in the test.")
    }
    defer { sqlite3_finalize(statement) }
    guard sqlite3_step(statement) == SQLITE_ROW else {
        throw ServiceError.catalogCorrupt("The policy schema version is absent in the test.")
    }
    return sqlite3_column_int(statement, 0)
}

private func temporaryPolicyDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("PXEManagementPolicyTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func qualificationEvidenceFixture() throws -> QualificationEvidenceRecord {
    let digest = String(repeating: "a", count: 64)
    let capturedAt = Date()
    let artifact = QualificationEvidenceArtifact(
        relativePath: "capture.pcap",
        sha256: String(repeating: "b", count: 64),
        byteCount: 512,
        classification: .restrictedRawCapture
    )
    let dimensions = QualificationEvidenceDimensions(
        campaignID: UUID(),
        imageFamily: .ubuntu,
        imageSHA256: digest,
        imageByteCount: 4_096,
        providerID: "ubuntu",
        providerManifestSHA256: digest,
        recipeID: "ubuntu-manual",
        recipeManifestSHA256: digest,
        appBuild: "0.1.0+1",
        helperBuild: "0.1.0+1",
        sourceCommit: String(repeating: "1", count: 40),
        packageSHA256: digest,
        appSHA256: digest,
        helperSHA256: digest,
        toolchainSHA256: digest,
        profileID: UUID(),
        profileRevision: 1,
        profileSHA256: digest,
        generationID: UUID(),
        captureGenerationManifestSHA256: digest,
        firmware: .uefiX64,
        secureBoot: false,
        machineIdentifier: "qemu-q35-tcg",
        topologySHA256: digest,
        clientArchitecture: .x86_64,
        installMode: .manual
    )
    let bootEvidence = BootEvidenceManifest(
        captureFilter: "udp port 67 or udp port 68",
        clientMAC: "52:54:00:12:34:58",
        terminalOutcome: "Q0 proxy response observed",
        artifacts: [artifact],
        capturedAt: capturedAt
    )
    let record = QualificationEvidenceRecord(
        gate: .q0,
        status: .passed,
        dimensions: dimensions,
        bootEvidence: bootEvidence,
        retainedArtifacts: [artifact],
        authorityID: "helper",
        capturedAt: capturedAt,
        expiresAt: capturedAt.addingTimeInterval(3_600)
    )
    try record.validate(now: capturedAt)
    return record
}
