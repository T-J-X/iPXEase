import Darwin
import Foundation
import PXECore
import SQLite3
import Security

@_silgen_name("mbr_uid_to_uuid")
private func pxe_mbr_uid_to_uuid(_ uid: uid_t, _ uuid: UnsafeMutablePointer<UInt8>) -> Int32

public protocol LocalAccountIdentityResolving: Sendable {
    /// Resolves a kernel-authenticated UID to a stable directory identity.
    /// A missing account must fail rather than manufacturing an identity from
    /// the reusable numeric UID.
    func accountIdentifier(for userIdentifier: UInt32) throws -> UUID
}

public struct SystemLocalAccountIdentityResolver: LocalAccountIdentityResolving {
    public init() {}

    public func accountIdentifier(for userIdentifier: UInt32) throws -> UUID {
        let uid = uid_t(userIdentifier)
        guard userIdentifier > 0, getpwuid(uid) != nil else {
            throw ServiceError.managementOwnerMismatch
        }
        var bytes: uuid_t = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        let status = withUnsafeMutableBytes(of: &bytes) { storage in
            pxe_mbr_uid_to_uuid(
                uid,
                storage.baseAddress!.assumingMemoryBound(to: UInt8.self)
            )
        }
        guard status == 0 else { throw ServiceError.managementOwnerMismatch }
        return UUID(uuid: bytes)
    }
}

public protocol ManagementAuthorizationVerifying: Sendable {
    /// Verifies an online Authorization Services proof. The caller UID is derived
    /// from the authenticated XPC connection and becomes the approved owner.
    func verifyInitialOwnerProof(_ proof: Data, callerUserIdentifier: UInt32) throws -> String
}

public struct AuthorizationServicesManagementVerifier: ManagementAuthorizationVerifying {
    public static let rightName = "system.privilege.admin"

    public init() {}

    /// Requests the administrator right from the active Security Agent session
    /// and returns the authorization kind for the authenticated XPC caller.
    /// This runs in the unsandboxed privileged daemon; the GUI is sandboxed and
    /// Apple does not support Authorization Services from an App Sandbox. The
    /// right is consumed in this same call because an external form may expire
    /// when its originating AuthorizationRef is released.
    public static func requestInteractiveAuthorizationKind() throws -> String {
        var authorization: AuthorizationRef?
        let createStatus = AuthorizationCreate(nil, nil, [], &authorization)
        guard createStatus == errAuthorizationSuccess, let authorization else {
            throw ServiceError.invalidConfiguration("The administrator authorization context is unavailable.")
        }
        defer { AuthorizationFree(authorization, []) }

        let copyStatus = rightName.withCString { name in
            var item = AuthorizationItem(name: name, valueLength: 0, value: nil, flags: 0)
            return withUnsafeMutablePointer(to: &item) { itemPointer in
                var rights = AuthorizationRights(count: 1, items: itemPointer)
                return AuthorizationCopyRights(
                    authorization,
                    &rights,
                    nil,
                    [.interactionAllowed, .extendRights],
                    nil
                )
            }
        }
        guard copyStatus == errAuthorizationSuccess else {
            throw ServiceError.invalidConfiguration("Administrator authorization is required to establish the management owner.")
        }

        return "authorization-services:\(Self.rightName)"
    }

    public func verifyInitialOwnerProof(_ proof: Data, callerUserIdentifier: UInt32) throws -> String {
        guard callerUserIdentifier > 0 else {
            throw ServiceError.invalidConfiguration("The root account cannot become the management owner.")
        }
        guard proof.count == MemoryLayout<AuthorizationExternalForm>.size else {
            throw ServiceError.invalidConfiguration("The management authorization proof has an invalid size.")
        }

        var externalForm = AuthorizationExternalForm()
        withUnsafeMutableBytes(of: &externalForm) { destination in
            _ = proof.copyBytes(to: destination)
        }
        var authorization: AuthorizationRef?
        let createStatus = withUnsafePointer(to: &externalForm) {
            AuthorizationCreateFromExternalForm($0, &authorization)
        }
        guard createStatus == errAuthorizationSuccess, let authorization else {
            throw ServiceError.invalidConfiguration("The management authorization proof is invalid or expired.")
        }
        defer { AuthorizationFree(authorization, []) }

        let copyStatus = Self.rightName.withCString { rightName in
            var item = AuthorizationItem(name: rightName, valueLength: 0, value: nil, flags: 0)
            return withUnsafeMutablePointer(to: &item) { itemPointer in
                var rights = AuthorizationRights(count: 1, items: itemPointer)
                // Interaction is deliberately absent in the privileged daemon.
                // The app must have completed the explicit authorization UI.
                return AuthorizationCopyRights(authorization, &rights, nil, [.extendRights], nil)
            }
        }
        guard copyStatus == errAuthorizationSuccess else {
            throw ServiceError.invalidConfiguration("Administrator authorization is required to establish the management owner.")
        }
        return "authorization-services:\(Self.rightName)"
    }
}

/// Captures the durable owner generation that authorized a privileged request.
/// Callers that may suspend before reaching a mutation sink must revalidate this
/// grant after the suspension so an explicit owner transfer revokes queued work.
public struct ManagementAuthorizationGrant: Sendable, Equatable {
    public let accountIdentifier: UUID
    /// The stored owner generation that authorized a privileged request, or
    /// nil when the grant was issued under local-user authority (no stored
    /// management owner exists).
    public let ownerEstablishedAt: Date?

    public init(accountIdentifier: UUID, ownerEstablishedAt: Date?) {
        self.accountIdentifier = accountIdentifier
        self.ownerEstablishedAt = ownerEstablishedAt
    }
}

public actor ManagementPolicyStore {
    public let databaseURL: URL

    private static let schemaVersion: Int32 = 2
    private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init(databaseURL: URL) {
        self.databaseURL = databaseURL.standardizedFileURL
    }

    public func loadOwner() throws -> ManagementOwner? {
        guard FileManager.default.fileExists(atPath: databaseURL.path) else { return nil }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database)
            let sql = "SELECT user_id, account_uuid, established_at, established_by_pid, authorization_kind FROM management_owner WHERE singleton = 1"
            var statement: OpaquePointer?
            try prepare(sql, database: database, statement: &statement)
            defer { sqlite3_finalize(statement) }
            let status = sqlite3_step(statement)
            if status == SQLITE_DONE { return nil }
            guard status == SQLITE_ROW,
                  let authorizationBytes = sqlite3_column_text(statement, 4) else {
                throw databaseError(database, context: "read the management owner")
            }
            let accountIdentifier = sqlite3_column_text(statement, 1).flatMap {
                UUID(uuidString: String(cString: $0))
            }
            let owner = ManagementOwner(
                userIdentifier: UInt32(sqlite3_column_int64(statement, 0)),
                accountIdentifier: accountIdentifier,
                establishedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 2)),
                establishedByProcessIdentifier: Int32(sqlite3_column_int(statement, 3)),
                authorizationKind: String(cString: authorizationBytes)
            )
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw ServiceError.catalogCorrupt("The management policy contains more than one owner.")
            }
            return owner
        }
    }

    public func insertInitialOwner(_ owner: ManagementOwner) throws {
        try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database)
            let sql = """
                INSERT INTO management_owner(
                    singleton, user_id, account_uuid, established_at, established_by_pid, authorization_kind
                ) VALUES(1, ?, ?, ?, ?, ?)
                """
            var statement: OpaquePointer?
            try prepare(sql, database: database, statement: &statement)
            defer { sqlite3_finalize(statement) }
            guard sqlite3_bind_int64(statement, 1, Int64(owner.userIdentifier)) == SQLITE_OK,
                  bind(owner.accountIdentifier?.uuidString, at: 2, statement: statement) == SQLITE_OK,
                  sqlite3_bind_double(statement, 3, owner.establishedAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_int(statement, 4, owner.establishedByProcessIdentifier) == SQLITE_OK,
                  sqlite3_bind_text(statement, 5, owner.authorizationKind, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw databaseError(database, context: "establish the management owner")
            }
        }
    }

    /// Replaces the singleton owner after an administrator-authorized transfer.
    public func replaceOwner(_ owner: ManagementOwner) throws {
        try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database)
            let sql = """
                INSERT INTO management_owner(
                    singleton, user_id, account_uuid, established_at, established_by_pid, authorization_kind
                ) VALUES(1, ?, ?, ?, ?, ?)
                ON CONFLICT(singleton) DO UPDATE SET
                    user_id = excluded.user_id,
                    account_uuid = excluded.account_uuid,
                    established_at = excluded.established_at,
                    established_by_pid = excluded.established_by_pid,
                    authorization_kind = excluded.authorization_kind
                """
            var statement: OpaquePointer?
            try prepare(sql, database: database, statement: &statement)
            defer { sqlite3_finalize(statement) }
            guard sqlite3_bind_int64(statement, 1, Int64(owner.userIdentifier)) == SQLITE_OK,
                  bind(owner.accountIdentifier?.uuidString, at: 2, statement: statement) == SQLITE_OK,
                  sqlite3_bind_double(statement, 3, owner.establishedAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_int(statement, 4, owner.establishedByProcessIdentifier) == SQLITE_OK,
                  sqlite3_bind_text(statement, 5, owner.authorizationKind, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw databaseError(database, context: "transfer the management owner")
            }
        }
    }

    public func removeOwner() throws {
        guard FileManager.default.fileExists(atPath: databaseURL.path) else { return }
        try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database)
            try execute("DELETE FROM management_owner WHERE singleton = 1", database: database)
        }
    }

    public func appendAudit(_ audit: PrivilegedOperationAudit) throws {
        try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database)
            let sql = """
                INSERT INTO privileged_operation_audit(
                    operation_id, operation, caller_uid, caller_pid, target,
                    decision, detail, occurred_at
                ) VALUES(?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(operation_id) DO NOTHING
                """
            var statement: OpaquePointer?
            try prepare(sql, database: database, statement: &statement)
            defer { sqlite3_finalize(statement) }
            guard sqlite3_bind_text(statement, 1, audit.operationID.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 2, audit.operation.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_int64(statement, 3, Int64(audit.callerUserIdentifier)) == SQLITE_OK,
                  sqlite3_bind_int(statement, 4, audit.callerProcessIdentifier) == SQLITE_OK,
                  sqlite3_bind_text(statement, 5, audit.target, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 6, audit.decision.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 7, audit.detail, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_double(statement, 8, audit.occurredAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw databaseError(database, context: "record the privileged operation audit")
            }
        }
    }

    public func auditLog(limit: Int = 100) throws -> [PrivilegedOperationAudit] {
        guard FileManager.default.fileExists(atPath: databaseURL.path) else { return [] }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database)
            let sql = """
                SELECT sequence, operation_id, operation, caller_uid, caller_pid,
                       target, decision, detail, occurred_at
                FROM privileged_operation_audit
                ORDER BY sequence DESC LIMIT ?
                """
            var statement: OpaquePointer?
            try prepare(sql, database: database, statement: &statement)
            defer { sqlite3_finalize(statement) }
            guard sqlite3_bind_int(statement, 1, Int32(max(1, min(limit, 1_000)))) == SQLITE_OK else {
                throw databaseError(database, context: "bind the audit history limit")
            }
            var result: [PrivilegedOperationAudit] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                guard let operationIDBytes = sqlite3_column_text(statement, 1),
                      let operationBytes = sqlite3_column_text(statement, 2),
                      let targetBytes = sqlite3_column_text(statement, 5),
                      let decisionBytes = sqlite3_column_text(statement, 6),
                      let detailBytes = sqlite3_column_text(statement, 7),
                      let operationID = UUID(uuidString: String(cString: operationIDBytes)),
                      let operation = PrivilegedOperationKind(rawValue: String(cString: operationBytes)),
                      let decision = PrivilegedOperationDecision(rawValue: String(cString: decisionBytes)) else {
                    throw ServiceError.catalogCorrupt("The management audit contains an invalid record.")
                }
                result.append(PrivilegedOperationAudit(
                    id: sqlite3_column_int64(statement, 0),
                    operationID: operationID,
                    operation: operation,
                    callerUserIdentifier: UInt32(sqlite3_column_int64(statement, 3)),
                    callerProcessIdentifier: Int32(sqlite3_column_int(statement, 4)),
                    target: String(cString: targetBytes),
                    decision: decision,
                    detail: String(cString: detailBytes),
                    occurredAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 8))
                ))
            }
            return result
        }
    }

    private func withDatabase<Result>(
        allowCreate: Bool,
        _ body: (OpaquePointer) throws -> Result
    ) throws -> Result {
        try rejectSymbolicLinkIfPresent()
        if allowCreate {
            try FileManager.default.createDirectory(
                at: databaseURL.deletingLastPathComponent(),
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        var database: OpaquePointer?
        var flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        if allowCreate { flags |= SQLITE_OPEN_CREATE }
        let status = sqlite3_open_v2(databaseURL.path, &database, flags, nil)
        guard status == SQLITE_OK, let database else {
            if let database { sqlite3_close_v2(database) }
            throw ServiceError.catalogCorrupt("The management policy database could not be opened.")
        }
        defer { sqlite3_close_v2(database) }
        sqlite3_extended_result_codes(database, 1)
        sqlite3_busy_timeout(database, 5_000)
        guard chmod(databaseURL.path, S_IRUSR | S_IWUSR) == 0 else {
            throw ServiceError.invalidConfiguration("The management policy database permissions could not be restricted.")
        }
        return try body(database)
    }

    private func configureAndMigrate(_ database: OpaquePointer) throws {
        try execute("PRAGMA foreign_keys = ON", database: database)
        let version = try scalarInt32("PRAGMA user_version", database: database)
        guard version >= 0, version <= Self.schemaVersion else {
            throw ServiceError.catalogCorrupt("Unsupported management policy schema version \(version).")
        }
        try execute("PRAGMA journal_mode = WAL", database: database)
        try execute("PRAGMA synchronous = FULL", database: database)
        if version == 0 {
            var committed = false
            try execute("BEGIN EXCLUSIVE", database: database)
            defer { if !committed { try? execute("ROLLBACK", database: database) } }
            try execute(
                """
                CREATE TABLE management_owner (
                    singleton INTEGER PRIMARY KEY NOT NULL CHECK (singleton = 1),
                    user_id INTEGER NOT NULL CHECK (user_id > 0),
                    account_uuid TEXT CHECK (account_uuid IS NULL OR length(account_uuid) = 36),
                    established_at REAL NOT NULL,
                    established_by_pid INTEGER NOT NULL CHECK (established_by_pid > 0),
                    authorization_kind TEXT NOT NULL CHECK (length(authorization_kind) BETWEEN 1 AND 256)
                ) WITHOUT ROWID
                """,
                database: database
            )
            try execute(
                """
                CREATE TABLE privileged_operation_audit (
                    sequence INTEGER PRIMARY KEY AUTOINCREMENT,
                    operation_id TEXT NOT NULL UNIQUE,
                    operation TEXT NOT NULL CHECK (length(operation) BETWEEN 1 AND 128),
                    caller_uid INTEGER NOT NULL,
                    caller_pid INTEGER NOT NULL,
                    target TEXT NOT NULL CHECK (length(target) <= 512),
                    decision TEXT NOT NULL CHECK (decision IN ('allowed', 'denied')),
                    detail TEXT NOT NULL CHECK (length(detail) <= 1024),
                    occurred_at REAL NOT NULL
                )
                """,
                database: database
            )
            try execute("PRAGMA user_version = \(Self.schemaVersion)", database: database)
            try execute("COMMIT", database: database)
            committed = true
        } else if version == 1 {
            var committed = false
            try execute("BEGIN EXCLUSIVE", database: database)
            defer { if !committed { try? execute("ROLLBACK", database: database) } }
            // Legacy rows deliberately remain NULL and therefore fail closed
            // until an administrator explicitly rebinds or resets ownership.
            try execute("ALTER TABLE management_owner ADD COLUMN account_uuid TEXT", database: database)
            try execute("PRAGMA user_version = \(Self.schemaVersion)", database: database)
            try execute("COMMIT", database: database)
            committed = true
        }
        guard try tableExists("management_owner", database: database),
              try tableExists("privileged_operation_audit", database: database) else {
            throw ServiceError.catalogCorrupt("The management policy schema is incomplete.")
        }
    }

    private func tableExists(_ name: String, database: OpaquePointer) throws -> Bool {
        var statement: OpaquePointer?
        try prepare("SELECT 1 FROM sqlite_schema WHERE type = 'table' AND name = ?", database: database, statement: &statement)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, name, -1, sqliteTransient) == SQLITE_OK else {
            throw databaseError(database, context: "verify the management policy schema")
        }
        return sqlite3_step(statement) == SQLITE_ROW
    }

    private func scalarInt32(_ sql: String, database: OpaquePointer) throws -> Int32 {
        var statement: OpaquePointer?
        try prepare(sql, database: database, statement: &statement)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else {
            throw databaseError(database, context: "read management policy metadata")
        }
        return sqlite3_column_int(statement, 0)
    }

    private func prepare(
        _ sql: String,
        database: OpaquePointer,
        statement: inout OpaquePointer?
    ) throws {
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
            throw databaseError(database, context: "prepare a management policy operation")
        }
    }

    private func execute(_ sql: String, database: OpaquePointer) throws {
        guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else {
            throw databaseError(database, context: "execute a management policy operation")
        }
    }

    private func bind(_ value: String?, at index: Int32, statement: OpaquePointer?) -> Int32 {
        if let value { return sqlite3_bind_text(statement, index, value, -1, sqliteTransient) }
        return sqlite3_bind_null(statement, index)
    }

    private func rejectSymbolicLinkIfPresent() throws {
        var info = stat()
        if lstat(databaseURL.path, &info) == 0, info.st_mode & S_IFMT == S_IFLNK {
            throw ServiceError.catalogCorrupt("The management policy database path is a symbolic link.")
        }
    }

    private func databaseError(_ database: OpaquePointer, context: String) -> ServiceError {
        ServiceError.catalogCorrupt("Could not \(context): \(String(cString: sqlite3_errmsg(database))).")
    }
}

public actor ManagementOwnerPolicy {
    private let store: ManagementPolicyStore
    private let verifier: any ManagementAuthorizationVerifying
    private let accountResolver: any LocalAccountIdentityResolving

    public init(
        store: ManagementPolicyStore,
        verifier: any ManagementAuthorizationVerifying = AuthorizationServicesManagementVerifier(),
        accountResolver: any LocalAccountIdentityResolving = SystemLocalAccountIdentityResolver()
    ) {
        self.store = store
        self.verifier = verifier
        self.accountResolver = accountResolver
    }

    public func owner() async throws -> ManagementOwner? {
        try await store.loadOwner()
    }

    /// Authorizes sensitive read-only control-plane data without generating a
    /// privileged-mutation audit row for every UI refresh.
    ///
    /// Local-user authority (D3 management-owner removal): without a stored
    /// management owner the authenticated caller's stable local account
    /// identity is the ordinary authority. A stored owner, when present,
    /// still must match.
    public func authorizeSensitiveRead(client: DaemonXPCClientIdentity) async throws {
        let callerAccountIdentifier = try accountResolver.accountIdentifier(
            for: client.effectiveUserIdentifier
        )
        guard let owner = try await store.loadOwner() else { return }
        guard let approvedAccountIdentifier = owner.accountIdentifier,
              approvedAccountIdentifier == callerAccountIdentifier else {
            throw ServiceError.managementOwnerMismatch
        }
    }

    @discardableResult
    public func claimInitialOwner(
        operationID: UUID,
        proof: Data,
        client: DaemonXPCClientIdentity,
        interactiveAuthorizationKind: String? = nil
    ) async throws -> ManagementOwner {
        let existing = try await store.loadOwner()
        let operation: PrivilegedOperationKind = existing == nil
            ? .establishManagementOwner
            : .transferManagementOwner
        let callerAccountIdentifier: UUID
        do {
            callerAccountIdentifier = try accountResolver.accountIdentifier(
                for: client.effectiveUserIdentifier
            )
        } catch {
            try await audit(
                operationID: operationID,
                operation: operation,
                client: client,
                target: "management-owner",
                decision: .denied,
                detail: "The authenticated UID does not resolve to a live local account."
            )
            throw ServiceError.managementOwnerMismatch
        }

        if let existing,
           existing.accountIdentifier == callerAccountIdentifier {
            try await audit(
                operationID: operationID,
                operation: .establishManagementOwner,
                client: client,
                target: "management-owner",
                decision: .allowed,
                detail: "The caller has the stable identity of the approved management owner."
            )
            return existing
        }

        let authorizationKind: String
        if let interactiveAuthorizationKind {
            authorizationKind = interactiveAuthorizationKind
        } else {
            do {
                authorizationKind = try verifier.verifyInitialOwnerProof(
                    proof,
                    callerUserIdentifier: client.effectiveUserIdentifier
                )
            } catch {
                try await audit(
                    operationID: operationID,
                    operation: operation,
                    client: client,
                    target: "management-owner",
                    decision: .denied,
                    detail: "The explicit authorization proof was rejected."
                )
                throw error
            }
        }

        let owner = ManagementOwner(
            userIdentifier: client.effectiveUserIdentifier,
            accountIdentifier: callerAccountIdentifier,
            establishedByProcessIdentifier: client.processIdentifier,
            authorizationKind: authorizationKind
        )
        if existing == nil {
            try await store.insertInitialOwner(owner)
        } else {
            try await store.replaceOwner(owner)
        }
        try await audit(
            operationID: operationID,
            operation: operation,
            client: client,
            target: "management-owner",
            decision: .allowed,
            detail: existing == nil
                ? "The initial management owner was established through explicit authorization."
                : "Management ownership was transferred through explicit administrator authorization."
        )
        return owner
    }

    /// Clears the owner binding after a fresh administrator authorization. The
    /// next mutating caller must establish a new owner before proceeding.
    public func resetOwner(
        operationID: UUID,
        proof: Data,
        client: DaemonXPCClientIdentity
    ) async throws {
        do {
            _ = try accountResolver.accountIdentifier(for: client.effectiveUserIdentifier)
            _ = try verifier.verifyInitialOwnerProof(
                proof,
                callerUserIdentifier: client.effectiveUserIdentifier
            )
        } catch {
            try await audit(
                operationID: operationID,
                operation: .resetManagementOwner,
                client: client,
                target: "management-owner",
                decision: .denied,
                detail: "The owner reset authorization was rejected."
            )
            throw error
        }
        try await store.removeOwner()
        try await audit(
            operationID: operationID,
            operation: .resetManagementOwner,
            client: client,
            target: "management-owner",
            decision: .allowed,
            detail: "The management owner was reset through explicit administrator authorization."
        )
    }

    @discardableResult
    public func authorize(
        operationID: UUID,
        operation: PrivilegedOperationKind,
        target: String,
        client: DaemonXPCClientIdentity
    ) async throws -> ManagementAuthorizationGrant {
        let callerAccountIdentifier: UUID
        do {
            callerAccountIdentifier = try accountResolver.accountIdentifier(
                for: client.effectiveUserIdentifier
            )
        } catch {
            try await audit(
                operationID: operationID,
                operation: operation,
                client: client,
                target: target,
                decision: .denied,
                detail: "The authenticated UID no longer resolves to a live local account."
            )
            throw ServiceError.managementOwnerMismatch
        }
        if let owner = try await store.loadOwner() {
            guard let approvedAccountIdentifier = owner.accountIdentifier,
                  approvedAccountIdentifier == callerAccountIdentifier else {
                try await audit(
                    operationID: operationID,
                    operation: operation,
                    client: client,
                    target: target,
                    decision: .denied,
                    detail: "The caller's stable account identity does not match the approved management owner."
                )
                throw ServiceError.managementOwnerMismatch
            }
            try await audit(
                operationID: operationID,
                operation: operation,
                client: client,
                target: target,
                decision: .allowed,
                detail: "The caller's stable account identity matches the approved management owner."
            )
            return ManagementAuthorizationGrant(
                accountIdentifier: approvedAccountIdentifier,
                ownerEstablishedAt: owner.establishedAt
            )
        }
        // Local-user authority (D3 management-owner removal): without a stored
        // management owner, the authenticated caller's stable local account
        // identity is the ordinary authority. The XPC layer has already
        // verified the exact app↔runner code-signing identity.
        try await audit(
            operationID: operationID,
            operation: operation,
            client: client,
            target: target,
            decision: .allowed,
            detail: "No stored management owner; local-user authority granted to the authenticated caller's stable account identity."
        )
        return ManagementAuthorizationGrant(
            accountIdentifier: callerAccountIdentifier,
            ownerEstablishedAt: nil
        )
    }

    /// Revalidates an earlier decision without adding a second audit row for the
    /// same command. A changed owner generation, removed account, or UID reuse
    /// fails closed before the caller reaches its privileged mutation sink.
    public func revalidate(
        _ grant: ManagementAuthorizationGrant,
        client: DaemonXPCClientIdentity
    ) async throws {
        let callerAccountIdentifier: UUID
        do {
            callerAccountIdentifier = try accountResolver.accountIdentifier(
                for: client.effectiveUserIdentifier
            )
        } catch {
            throw ServiceError.managementOwnerMismatch
        }
        if let owner = try await store.loadOwner() {
            guard let approvedAccountIdentifier = owner.accountIdentifier,
                  approvedAccountIdentifier == callerAccountIdentifier,
                  approvedAccountIdentifier == grant.accountIdentifier,
                  grant.ownerEstablishedAt == owner.establishedAt else {
                throw ServiceError.managementOwnerMismatch
            }
            return
        }
        // Local-user authority: the same stable account identity must still
        // resolve; account removal or UID reuse fails closed.
        guard callerAccountIdentifier == grant.accountIdentifier else {
            throw ServiceError.managementOwnerMismatch
        }
    }

    private func audit(
        operationID: UUID,
        operation: PrivilegedOperationKind,
        client: DaemonXPCClientIdentity,
        target: String,
        decision: PrivilegedOperationDecision,
        detail: String
    ) async throws {
        try await store.appendAudit(PrivilegedOperationAudit(
            operationID: operationID,
            operation: operation,
            callerUserIdentifier: client.effectiveUserIdentifier,
            callerProcessIdentifier: client.processIdentifier,
            target: bounded(target, maximum: 512),
            decision: decision,
            detail: bounded(detail, maximum: 1_024)
        ))
    }

    private func bounded(_ value: String, maximum: Int) -> String {
        String(value.replacingOccurrences(of: "\n", with: " ").prefix(maximum))
    }
}
