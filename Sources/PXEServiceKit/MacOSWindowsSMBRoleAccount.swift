import Foundation
import OpenDirectory
import OSLog

struct MacOSWindowsSMBRoleAccountIdentity: Equatable, Sendable {
    let principal: String
    let userID: UInt32
    let generatedUUID: UUID
}

/// Creates and removes the one-transaction macOS identity used by SMB.
///
/// UID selection enumerates existing Open Directory records in one query.
/// It intentionally does not probe candidate UIDs with `getpwuid`: a negative
/// libc identity lookup is cached by macOS and can make a newly-created user
/// temporarily invisible to ACL and SMB authorization.
struct MacOSWindowsSMBRoleAccountStore: Sendable {
    private static let candidateUserIDs = 450...498
    private static let serviceGroupName = "_pxestudio"
    private static let logger = Logger(
        subsystem: "dev.pxestudio.smb",
        category: "role-account"
    )

    func create(principal: String, password: String) throws -> MacOSWindowsSMBRoleAccountIdentity {
        let node = try localNode()
        let userID = try nextAvailableUserID(in: node)
        guard let group = getgrnam(Self.serviceGroupName) else {
            throw WindowsSMBPreparationFailure(stage: .roleAccountCreate)
        }
        let generatedUUID = UUID()
        let attributes = Self.recordAttributes(
            userID: userID,
            groupID: group.pointee.gr_gid,
            generatedUUID: generatedUUID
        )

        var record: ODRecord?
        var operation = "create-record"
        do {
            // The principal is derived from a fresh opaque share UUID. Let
            // Open Directory reject the astronomically unlikely collision;
            // querying it first would seed the same negative-name cache race.
            let created = try node.createRecord(
                withRecordType: kODRecordTypeUsers,
                name: principal,
                attributes: attributes
            )
            record = created
            operation = "set-password"
            try created.changePassword(nil, toPassword: password)
            operation = "synchronize"
            try created.synchronize()
            operation = "verify-readback"
            try verify(
                created,
                principal: principal,
                userID: userID,
                generatedUUID: generatedUUID
            )
        } catch {
            if let record { try? record.delete() }
            let nsError = error as NSError
            Self.logger.error(
                "temporary role account failed operation=\(operation, privacy: .public) domain=\(nsError.domain, privacy: .public) code=\(nsError.code, privacy: .public)"
            )
            throw WindowsSMBPreparationFailure(stage: .roleAccountCreate)
        }
        return MacOSWindowsSMBRoleAccountIdentity(
            principal: principal,
            userID: userID,
            generatedUUID: generatedUUID
        )
    }

    func identity(for principal: String) throws -> MacOSWindowsSMBRoleAccountIdentity? {
        let node = try localNode()
        guard let record = try? node.record(
            withRecordType: kODRecordTypeUsers,
            name: principal,
            attributes: [kODAttributeTypeUniqueID, kODAttributeTypeGUID]
        ) else { return nil }
        guard let userID = try integerValue(record, attribute: kODAttributeTypeUniqueID),
              let generatedUUID = try uuidValue(record, attribute: kODAttributeTypeGUID) else {
            throw WindowsSMBPreparationFailure(stage: .roleAccountCreate)
        }
        return MacOSWindowsSMBRoleAccountIdentity(
            principal: principal,
            userID: userID,
            generatedUUID: generatedUUID
        )
    }

    func delete(principal: String) throws {
        let node = try localNode()
        guard let record = try? node.record(
            withRecordType: kODRecordTypeUsers,
            name: principal,
            attributes: kODAttributeTypeAllAttributes
        ) else { return }
        try record.delete()
    }

    private func localNode() throws -> ODNode {
        try ODNode(session: ODSession.default(), name: "/Local/Default")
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
            kODAttributeTypeFullName: ["PXEase SMB Session"],
            kODAttributeTypeGUID: [generatedUUID.uuidString],
            "dsAttrTypeNative:IsHidden": ["1"],
        ]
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

    private func verify(
        _ record: ODRecord,
        principal: String,
        userID: UInt32,
        generatedUUID: UUID
    ) throws {
        guard record.recordName == principal,
              try integerValue(record, attribute: kODAttributeTypeUniqueID) == userID,
              try uuidValue(record, attribute: kODAttributeTypeGUID) == generatedUUID else {
            throw WindowsSMBPreparationFailure(stage: .roleAccountCreate)
        }
    }

    private func integerValue(_ record: ODRecord, attribute: String) throws -> UInt32? {
        guard let value = try record.values(forAttribute: attribute).first else { return nil }
        if let number = value as? NSNumber { return number.uint32Value }
        guard let string = value as? String else { return nil }
        return UInt32(string)
    }

    private func uuidValue(_ record: ODRecord, attribute: String) throws -> UUID? {
        guard let string = try record.values(forAttribute: attribute).first as? String else {
            return nil
        }
        return UUID(uuidString: string)
    }
}
