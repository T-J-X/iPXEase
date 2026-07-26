import Foundation
import PXECore
import SQLite3
import Testing
@testable import PXEServiceKit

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
            verifier: FixedManagementVerifier(expectedProof: Data("approved".utf8))
        )
        let ownerClient = DaemonXPCClientIdentity(processIdentifier: 41, effectiveUserIdentifier: 501)
        let operationID = UUID()

        let owner = try await policy.claimInitialOwner(
            operationID: operationID,
            proof: Data("approved".utf8),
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
        #expect(try policySchemaVersion(at: databaseURL) == 1)
        let permissions = try FileManager.default.attributesOfItem(atPath: databaseURL.path)[.posixPermissions] as? NSNumber
        #expect(permissions?.intValue == 0o600)
    }

    @Test("only the approved caller UID may perform machine-wide mutations")
    func rejectsOtherLocalUsers() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ManagementPolicyStore(databaseURL: root.appendingPathComponent("management.sqlite3"))
        let policy = ManagementOwnerPolicy(
            store: store,
            verifier: FixedManagementVerifier(expectedProof: Data("approved".utf8))
        )
        let owner = DaemonXPCClientIdentity(processIdentifier: 50, effectiveUserIdentifier: 501)
        let other = DaemonXPCClientIdentity(processIdentifier: 60, effectiveUserIdentifier: 502)
        try await policy.claimInitialOwner(
            operationID: UUID(),
            proof: Data("approved".utf8),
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
        await #expect(throws: ServiceError.managementOwnerMismatch) {
            try await policy.claimInitialOwner(
                operationID: UUID(),
                proof: Data("approved".utf8),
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

    @Test("mutations fail closed before an owner is established")
    func requiresInitialOwner() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ManagementPolicyStore(databaseURL: root.appendingPathComponent("management.sqlite3"))
        let policy = ManagementOwnerPolicy(
            store: store,
            verifier: FixedManagementVerifier(expectedProof: Data("approved".utf8))
        )
        let client = DaemonXPCClientIdentity(processIdentifier: 70, effectiveUserIdentifier: 501)

        await #expect(throws: ServiceError.managementAuthorizationRequired) {
            try await policy.authorize(
                operationID: UUID(),
                operation: .importImage,
                target: "import:test.iso",
                client: client
            )
        }
        let audit = try #require(try await store.auditLog().first)
        #expect(audit.callerUserIdentifier == 501)
        #expect(audit.decision == .denied)
    }

    @Test("daemon owner claim gates start before interface or listener work")
    func daemonMutationGate() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ManagementPolicyStore(databaseURL: root.appendingPathComponent("State/management.sqlite3"))
        let policy = ManagementOwnerPolicy(
            store: store,
            verifier: FixedManagementVerifier(expectedProof: Data("approved".utf8))
        )
        let runtime = DaemonServiceRuntime(baseRoot: root, managementPolicy: policy)
        let owner = DaemonXPCClientIdentity(processIdentifier: 80, effectiveUserIdentifier: 501)
        let other = DaemonXPCClientIdentity(processIdentifier: 81, effectiveUserIdentifier: 502)
        let start = DaemonXPCRequest(
            kind: .start,
            payload: try JSONEncoder().encode(DaemonStartPayload(
                interfaceName: "definitely-not-an-interface",
                address: "192.0.2.10"
            ))
        )

        let beforeClaim = await runtime.handle(start, client: owner)
        #expect(beforeClaim.errorMessage?.contains("management owner") == true)

        let claim = DaemonXPCRequest(
            kind: .claimManagementOwner,
            payload: try JSONEncoder().encode(ManagementOwnerClaim(
                authorizationExternalForm: Data("approved".utf8)
            ))
        )
        let claimed = await runtime.handle(claim, client: owner)
        #expect(claimed.errorMessage == nil)

        let otherStart = DaemonXPCRequest(
            kind: .start,
            payload: start.payload
        )
        let rejectedOther = await runtime.handle(otherStart, client: other)
        #expect(rejectedOther.errorMessage?.contains("not the approved") == true)

        let ownerStart = DaemonXPCRequest(
            kind: .start,
            payload: start.payload
        )
        let rejectedInterface = await runtime.handle(ownerStart, client: owner)
        #expect(rejectedInterface.errorMessage?.contains("not active") == true)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("TFTP").path))
    }

    @Test("library source XPC contracts protect opaque bookmark grants with owner policy")
    func librarySourceMutationGate() async throws {
        let root = try temporaryPolicyDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ManagementPolicyStore(databaseURL: root.appendingPathComponent("State/management.sqlite3"))
        let policy = ManagementOwnerPolicy(
            store: store,
            verifier: FixedManagementVerifier(expectedProof: Data("approved".utf8))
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
        let upsertPayload = try JSONEncoder().encode(LibrarySourceUpsertRequest(source: source))

        let beforeClaim = await runtime.handle(
            DaemonXPCRequest(kind: .upsertLibrarySource, payload: upsertPayload),
            client: owner
        )
        #expect(beforeClaim.errorMessage?.contains("management owner") == true)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("Library").path))

        _ = await runtime.handle(
            DaemonXPCRequest(
                kind: .claimManagementOwner,
                payload: try JSONEncoder().encode(ManagementOwnerClaim(
                    authorizationExternalForm: Data("approved".utf8)
                ))
            ),
            client: owner
        )
        let rejectedOther = await runtime.handle(
            DaemonXPCRequest(kind: .upsertLibrarySource, payload: upsertPayload),
            client: other
        )
        #expect(rejectedOther.errorMessage?.contains("not the approved") == true)

        let accepted = await runtime.handle(
            DaemonXPCRequest(kind: .upsertLibrarySource, payload: upsertPayload),
            client: owner
        )
        #expect(accepted.errorMessage == nil)
        let acceptedListing = try JSONDecoder().decode(LibrarySourceListing.self, from: accepted.payload)
        #expect(acceptedListing.sources == [source])

        let listed = await runtime.handle(
            DaemonXPCRequest(kind: .listLibrarySources),
            client: other
        )
        #expect(listed.errorMessage?.contains("not the approved") == true)

        let ownerListingResponse = await runtime.handle(
            DaemonXPCRequest(kind: .listLibrarySources),
            client: owner
        )
        #expect(ownerListingResponse.errorMessage == nil)
        let ownerListing = try JSONDecoder().decode(LibrarySourceListing.self, from: ownerListingResponse.payload)
        #expect(ownerListing.sources == [source])

        let rejectedRemoval = await runtime.handle(
            DaemonXPCRequest(
                kind: .removeLibrarySource,
                payload: try JSONEncoder().encode(LibrarySourceRemovalRequest(sourceID: source.id))
            ),
            client: other
        )
        #expect(rejectedRemoval.errorMessage?.contains("not the approved") == true)
    }
}

private struct FixedManagementVerifier: ManagementAuthorizationVerifying {
    let expectedProof: Data

    func verifyInitialOwnerProof(_ proof: Data, callerUserIdentifier: UInt32) throws -> String {
        guard proof == expectedProof, callerUserIdentifier > 0 else {
            throw ServiceError.invalidConfiguration("Synthetic authorization rejected.")
        }
        return "test-explicit-authorization"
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
