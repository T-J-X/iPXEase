import Foundation
import OpenDirectory
import OSLog

struct MacOSWindowsSMBRoleAccountIdentity: Equatable, Sendable {
    let principal: String
    let userID: UInt32
    let generatedUUID: UUID
}

/// Owns the single hidden macOS service identity used by Windows SMB sessions.
///
/// macOS permits the privileged helper to create and rotate a local account,
/// but rejects account deletion from the helper's sandbox. The account is
/// therefore durable infrastructure while its credential is not: admission
/// assigns a fresh random password and cleanup assigns another random password
/// that is immediately discarded. The account has no home, no login shell,
/// and receives filesystem access only through a transaction-owned ACL.
///
/// UID selection enumerates existing Open Directory records in one query. It
/// intentionally does not probe candidate UIDs with `getpwuid`: a negative
/// libc identity lookup is cached by macOS and can make a newly-created user
/// temporarily invisible to ACL and SMB authorization.
struct MacOSWindowsSMBRoleAccountStore: Sendable {
    static let stablePrincipal = "_pxesmbworker"
    private static let candidateUserIDs = 450...498
    private static let serviceGroupName = "_pxestudio"
    private static let fullName = "PXEase SMB Worker"
    private static let hiddenAttribute = "dsAttrTypeNative:IsHidden"
    private static let logger = Logger(
        subsystem: "dev.pxestudio.smb",
        category: "role-account"
    )

    private let runner: any CommandRunning
    private let dscl: URL

    private static let smbAuthenticationAuthority = ";ShadowHash;HASHLIST:<SALTED-SHA512-PBKDF2,SMB-NT>"

    // Password activation must use the local directory's native password
    // command. sysadminctl is not usable from a root launchd helper on this
    // host: macOS requires a secure-token unlock even when the caller is root.
    // `dscl` accepts the new password through its prompt on standard input and
    // creates the ShadowHash authority with SMB-NT that smbd needs for NTLM authentication.
    init(
        runner: any CommandRunning = FoundationCommandRunner(),
        dscl: URL = URL(fileURLWithPath: "/usr/bin/dscl")
    ) {
        self.runner = runner
        self.dscl = dscl
    }

    /// Creates the exact worker identity once, or validates and reuses it,
    /// then assigns the transaction's new in-memory credential.
    func activate(
        principal: String,
        password: String
    ) async throws -> MacOSWindowsSMBRoleAccountIdentity {
        try Self.requireStablePrincipal(principal)
        let node = try localNode()
        guard let group = getgrnam(Self.serviceGroupName) else {
            throw WindowsSMBPreparationFailure(stage: .roleAccountCreate)
        }
        let groupID = group.pointee.gr_gid

        if let existing = record(in: node, principal: principal) {
            let identity = try verifiedIdentity(
                existing,
                principal: principal,
                expectedGroupID: groupID
            )
            try await ensureAuthenticationAuthority(on: existing)
            try await assignPassword(password, to: existing)
            _ = try verifiedIdentity(
                existing,
                principal: principal,
                expectedGroupID: groupID
            )
            Self.logger.notice("SMB worker credential activated for one transaction")
            return identity
        }

        let userID = try nextAvailableUserID(in: node)
        let generatedUUID = UUID()
        let attributes = Self.recordAttributes(
            userID: userID,
            groupID: groupID,
            generatedUUID: generatedUUID
        )
        var operation = "create-record"
        do {
            let created = try node.createRecord(
                withRecordType: kODRecordTypeUsers,
                name: principal,
                attributes: attributes
            )
            operation = "set-password"
            try await assignPassword(password, to: created)
            operation = "verify-readback"
            let identity = try verifiedIdentity(
                created,
                principal: principal,
                expectedGroupID: groupID
            )
            Self.logger.notice("SMB worker identity created and credential activated")
            return identity
        } catch {
            // Do not attempt account deletion here. macOS rejects deletion in
            // this helper context; a subsequent activation can safely validate
            // the exact record and replace any unknown partial credential.
            let nsError = error as NSError
            Self.logger.error(
                "SMB worker activation failed operation=\(operation, privacy: .public) domain=\(nsError.domain, privacy: .public) code=\(nsError.code, privacy: .public)"
            )
            throw WindowsSMBPreparationFailure(stage: .roleAccountCreate)
        }
    }

    /// Invalidates the transaction credential by replacing it with a random
    /// retirement credential that the caller immediately discards.
    func retire(
        principal: String,
        password: String
    ) async throws -> MacOSWindowsSMBRoleAccountIdentity {
        try Self.requireStablePrincipal(principal)
        let node = try localNode()
        guard let group = getgrnam(Self.serviceGroupName),
              let existing = record(in: node, principal: principal) else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        let identity = try verifiedIdentity(
            existing,
            principal: principal,
            expectedGroupID: group.pointee.gr_gid
        )
        do {
            try await assignPassword(password, to: existing)
            _ = try verifiedIdentity(
                existing,
                principal: principal,
                expectedGroupID: group.pointee.gr_gid
            )
        } catch {
            let nsError = error as NSError
            Self.logger.error(
                "SMB worker credential retirement failed domain=\(nsError.domain, privacy: .public) code=\(nsError.code, privacy: .public)"
            )
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        Self.logger.notice("SMB transaction credential rotated and discarded")
        return identity
    }

    func identity(for principal: String) throws -> MacOSWindowsSMBRoleAccountIdentity? {
        try Self.requireStablePrincipal(principal)
        let node = try localNode()
        guard let group = getgrnam(Self.serviceGroupName),
              let existing = record(in: node, principal: principal) else {
            return nil
        }
        return try verifiedIdentity(
            existing,
            principal: principal,
            expectedGroupID: group.pointee.gr_gid
        )
    }

    static func requireStablePrincipal(_ principal: String) throws {
        guard principal == stablePrincipal else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
    }

    private func localNode() throws -> ODNode {
        try ODNode(session: ODSession.default(), name: "/Local/Default")
    }

    private func record(in node: ODNode, principal: String) -> ODRecord? {
        try? node.record(
            withRecordType: kODRecordTypeUsers,
            name: principal,
            attributes: kODAttributeTypeAllAttributes
        )
    }

    /// OpenDirectory's record-creation contract requires every attribute
    /// dictionary value to be an array, including single-valued attributes.
    /// Supplying scalar strings fails with OD error 4200 before a record is
    /// created.
    static func recordAttributes(
        userID: UInt32,
        groupID: gid_t,
        generatedUUID: UUID
    ) -> [AnyHashable: Any] {
        [
            kODAttributeTypeUniqueID: [String(userID)],
            kODAttributeTypePrimaryGroupID: [String(groupID)],
            kODAttributeTypeNFSHomeDirectory: ["/var/empty"],
            kODAttributeTypeUserShell: ["/usr/bin/false"],
            kODAttributeTypeFullName: [fullName],
            kODAttributeTypeGUID: [generatedUUID.uuidString],
            hiddenAttribute: ["1"],
            kODAttributeTypeAuthenticationAuthority: [smbAuthenticationAuthority],
        ]
    }

    private func ensureAuthenticationAuthority(on record: ODRecord) async throws {
        let values = (try? record.values(forAttribute: kODAttributeTypeAuthenticationAuthority)) ?? []
        let hasSmbAuthority = values.contains { value in
            let str = String(describing: value)
            return str.contains("ShadowHash") && str.contains("SMB-NT")
        }
        if !hasSmbAuthority {
            var setSuccess = false
            do {
                try record.setValue([Self.smbAuthenticationAuthority], forAttribute: kODAttributeTypeAuthenticationAuthority)
                try record.synchronize()
                setSuccess = true
            } catch {
                Self.logger.notice("Direct ODRecord setValue for AuthenticationAuthority threw \(error.localizedDescription); falling back to dscl")
            }
            if !setSuccess, let principal = record.recordName {
                _ = try? await runner.run(
                    executable: dscl,
                    arguments: [".", "-create", "/Users/\(principal)", "AuthenticationAuthority", Self.smbAuthenticationAuthority],
                    timeout: .seconds(10)
                )
                try? record.synchronize()
            }
        }
    }

    private func nextAvailableUserID(in node: ODNode) throws -> UInt32 {
        let query = try ODQuery(
            node: node,
            forRecordTypes: kODRecordTypeUsers,
            attribute: kODAttributeTypeRecordName,
            matchType: ODMatchType(kODMatchAny),
            queryValues: kODMatchAny,
            returnAttributes: [kODAttributeTypeUniqueID],
            maximumResults: 0
        )
        let records = try query.resultsAllowingPartial(false).compactMap { $0 as? ODRecord }
        let used = try Set(records.compactMap {
            try integerValue($0, attribute: kODAttributeTypeUniqueID)
        })
        guard let candidate = Self.candidateUserIDs.first(where: { !used.contains(UInt32($0)) }) else {
            throw WindowsSMBPreparationFailure(stage: .roleAccountCreate)
        }
        return UInt32(candidate)
    }

    static func passwordChangeArguments(for principal: String) -> [String] {
        [".", "-passwd", "/Users/\(principal)"]
    }

    private func assignPassword(_ password: String, to record: ODRecord) async throws {
        guard password.utf8.count >= 64 else {
            throw WindowsSMBPreparationFailure(stage: .roleAccountCreate)
        }

        guard let runner = runner as? any CommandRunningWithStandardInput else {
            throw WindowsSMBPreparationFailure(stage: .roleAccountCreate)
        }

        var passwordInput = Data(password.utf8)
        passwordInput.append(0x0A)
        defer {
            passwordInput.resetBytes(in: passwordInput.startIndex..<passwordInput.endIndex)
        }
        let result = try await runner.run(
            executable: dscl,
            arguments: Self.passwordChangeArguments(for: record.recordName),
            standardInput: passwordInput,
            timeout: .seconds(15)
        )
        let commandOutput = String(
            decoding: result.standardOutput + result.standardError,
            as: UTF8.self
        )
        guard result.status == 0,
              !commandOutput.contains("DS Error:"),
              !commandOutput.contains("Invalid Path") else {
            Self.logger.error(
                "Native SMB worker password activation failed status=\(result.status, privacy: .public)"
            )
            throw WindowsSMBPreparationFailure(stage: .roleAccountCreate)
        }
        try record.synchronize()

        // A successful directory write is not sufficient: Windows SMB needs
        // password authentication material, not only a visible Password
        // attribute. Read the record again and fail closed unless Apple's
        // ShadowHash authority with SMB-NT is present after dscl completes.
        let node = try localNode()
        guard let refreshed = try? node.record(
            withRecordType: kODRecordTypeUsers,
            name: record.recordName,
            attributes: kODAttributeTypeAllAttributes
        ), try hasPasswordAuthenticationAuthority(refreshed) else {
            Self.logger.error("Native SMB worker password activation produced no ShadowHash authority")
            throw WindowsSMBPreparationFailure(stage: .roleAccountCreate)
        }
    }

    private func hasPasswordAuthenticationAuthority(_ record: ODRecord) throws -> Bool {
        let values = (try? record.values(forAttribute: kODAttributeTypeAuthenticationAuthority)) ?? []
        return values.contains { value in
            let str = String(describing: value)
            return str.contains("ShadowHash") && str.contains("SMB-NT")
        }
    }

    private func verifiedIdentity(
        _ record: ODRecord,
        principal: String,
        expectedGroupID: gid_t
    ) throws -> MacOSWindowsSMBRoleAccountIdentity {
        guard record.recordName == principal,
              principal == Self.stablePrincipal,
              let userID = try integerValue(record, attribute: kODAttributeTypeUniqueID),
              Self.candidateUserIDs.contains(Int(userID)),
              try integerValue(record, attribute: kODAttributeTypePrimaryGroupID)
                == UInt32(expectedGroupID),
              try stringValue(record, attribute: kODAttributeTypeNFSHomeDirectory) == "/var/empty",
              try stringValue(record, attribute: kODAttributeTypeUserShell) == "/usr/bin/false",
              let fullName = try stringValue(record, attribute: kODAttributeTypeFullName),
              fullName == Self.fullName || fullName == Self.stablePrincipal,
              try stringValue(record, attribute: Self.hiddenAttribute) == "1",
              let generatedUUID = try uuidValue(record, attribute: kODAttributeTypeGUID) else {
            throw WindowsSMBPreparationFailure(stage: .roleAccountCreate)
        }
        return MacOSWindowsSMBRoleAccountIdentity(
            principal: principal,
            userID: userID,
            generatedUUID: generatedUUID
        )
    }

    private func integerValue(_ record: ODRecord, attribute: String) throws -> UInt32? {
        guard let value = try record.values(forAttribute: attribute).first else { return nil }
        if let number = value as? NSNumber { return number.uint32Value }
        guard let string = value as? String else { return nil }
        return UInt32(string)
    }

    private func stringValue(_ record: ODRecord, attribute: String) throws -> String? {
        guard let value = try record.values(forAttribute: attribute).first else { return nil }
        if let string = value as? String { return string }
        return (value as? NSNumber)?.stringValue
    }

    private func uuidValue(_ record: ODRecord, attribute: String) throws -> UUID? {
        guard let string = try stringValue(record, attribute: attribute) else { return nil }
        return UUID(uuidString: string)
    }
}
