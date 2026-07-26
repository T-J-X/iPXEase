import Darwin
import Foundation
import PXECore
import SQLite3
import Security

public protocol ManagementAuthorizationVerifying: Sendable {
    /// Verifies an online Authorization Services proof. The caller UID is derived
    /// from the authenticated XPC connection and becomes the approved owner.
    func verifyInitialOwnerProof(_ proof: Data, callerUserIdentifier: UInt32) throws -> String
}

public struct AuthorizationServicesManagementVerifier: ManagementAuthorizationVerifying {
    public static let rightName = "system.privilege.admin"

    public init() {}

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

public actor ManagementPolicyStore {
    public let databaseURL: URL

    private static let schemaVersion: Int32 = 1
    private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init(databaseURL: URL) {
        self.databaseURL = databaseURL.standardizedFileURL
    }

    public func loadOwner() throws -> ManagementOwner? {
        guard FileManager.default.fileExists(atPath: databaseURL.path) else { return nil }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database)
            let sql = "SELECT user_id, established_at, established_by_pid, authorization_kind FROM management_owner WHERE singleton = 1"
            var statement: OpaquePointer?
            try prepare(sql, database: database, statement: &statement)
            defer { sqlite3_finalize(statement) }
            let status = sqlite3_step(statement)
            if status == SQLITE_DONE { return nil }
            guard status == SQLITE_ROW,
                  let authorizationBytes = sqlite3_column_text(statement, 3) else {
                throw databaseError(database, context: "read the management owner")
            }
            let owner = ManagementOwner(
                userIdentifier: UInt32(sqlite3_column_int64(statement, 0)),
                establishedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 1)),
                establishedByProcessIdentifier: Int32(sqlite3_column_int(statement, 2)),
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
                    singleton, user_id, established_at, established_by_pid, authorization_kind
                ) VALUES(1, ?, ?, ?, ?)
                """
            var statement: OpaquePointer?
            try prepare(sql, database: database, statement: &statement)
            defer { sqlite3_finalize(statement) }
            guard sqlite3_bind_int64(statement, 1, Int64(owner.userIdentifier)) == SQLITE_OK,
                  sqlite3_bind_double(statement, 2, owner.establishedAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_int(statement, 3, owner.establishedByProcessIdentifier) == SQLITE_OK,
                  sqlite3_bind_text(statement, 4, owner.authorizationKind, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw databaseError(database, context: "establish the management owner")
            }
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

    public init(
        store: ManagementPolicyStore,
        verifier: any ManagementAuthorizationVerifying = AuthorizationServicesManagementVerifier()
    ) {
        self.store = store
        self.verifier = verifier
    }

    public func owner() async throws -> ManagementOwner? {
        try await store.loadOwner()
    }

    @discardableResult
    public func claimInitialOwner(
        operationID: UUID,
        proof: Data,
        client: DaemonXPCClientIdentity
    ) async throws -> ManagementOwner {
        if let existing = try await store.loadOwner() {
            if existing.userIdentifier == client.effectiveUserIdentifier {
                try await audit(
                    operationID: operationID,
                    operation: .establishManagementOwner,
                    client: client,
                    target: "management-owner",
                    decision: .allowed,
                    detail: "The caller is already the approved management owner."
                )
                return existing
            }
            try await audit(
                operationID: operationID,
                operation: .establishManagementOwner,
                client: client,
                target: "management-owner",
                decision: .denied,
                detail: "A different management owner is already approved."
            )
            throw ServiceError.managementOwnerMismatch
        }

        let authorizationKind: String
        do {
            authorizationKind = try verifier.verifyInitialOwnerProof(
                proof,
                callerUserIdentifier: client.effectiveUserIdentifier
            )
        } catch {
            try await audit(
                operationID: operationID,
                operation: .establishManagementOwner,
                client: client,
                target: "management-owner",
                decision: .denied,
                detail: "The explicit authorization proof was rejected."
            )
            throw error
        }

        let owner = ManagementOwner(
            userIdentifier: client.effectiveUserIdentifier,
            establishedByProcessIdentifier: client.processIdentifier,
            authorizationKind: authorizationKind
        )
        try await store.insertInitialOwner(owner)
        try await audit(
            operationID: operationID,
            operation: .establishManagementOwner,
            client: client,
            target: "management-owner",
            decision: .allowed,
            detail: "The initial management owner was established through explicit authorization."
        )
        return owner
    }

    public func authorize(
        operationID: UUID,
        operation: PrivilegedOperationKind,
        target: String,
        client: DaemonXPCClientIdentity
    ) async throws {
        guard let owner = try await store.loadOwner() else {
            try await audit(
                operationID: operationID,
                operation: operation,
                client: client,
                target: target,
                decision: .denied,
                detail: "No management owner has been established."
            )
            throw ServiceError.managementAuthorizationRequired
        }
        guard owner.userIdentifier == client.effectiveUserIdentifier else {
            try await audit(
                operationID: operationID,
                operation: operation,
                client: client,
                target: target,
                decision: .denied,
                detail: "The caller UID does not match the approved management owner."
            )
            throw ServiceError.managementOwnerMismatch
        }
        try await audit(
            operationID: operationID,
            operation: operation,
            client: client,
            target: target,
            decision: .allowed,
            detail: "The caller UID matches the approved management owner."
        )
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
