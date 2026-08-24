import Darwin
import Foundation

struct MacOSWindowsSMBACLGrant: Equatable, Sendable {
    enum Access: Equatable, Sendable {
        case traverse
        case readDirectory
    }

    let directory: URL
    let access: Access
}

/// Installs UUID-qualified macOS extended ACLs without a shell command or a
/// user-name lookup. UUID qualifiers avoid Open Directory's negative-cache
/// window immediately after a transient account is created.
struct MacOSWindowsSMBSessionACL: Sendable {
    func install(
        identity: MacOSWindowsSMBRoleAccountIdentity,
        grants: [MacOSWindowsSMBACLGrant]
    ) throws {
        var installed: [MacOSWindowsSMBACLGrant] = []
        do {
            for grant in grants {
                try install(identity: identity, grant: grant)
                installed.append(grant)
            }
        } catch {
            for grant in installed.reversed() {
                try? remove(identity: identity, from: grant.directory)
            }
            throw WindowsSMBPreparationFailure(stage: .sessionACLInstall)
        }
    }

    func remove(
        identity: MacOSWindowsSMBRoleAccountIdentity,
        grants: [MacOSWindowsSMBACLGrant]
    ) throws {
        var failed = false
        for grant in grants.reversed() {
            do { try remove(identity: identity, from: grant.directory) }
            catch { failed = true }
        }
        guard !failed else { throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete }
    }

    private func install(
        identity: MacOSWindowsSMBRoleAccountIdentity,
        grant: MacOSWindowsSMBACLGrant
    ) throws {
        let directory = try validatedDirectory(grant.directory)
        var acl = acl_get_file(directory.path, ACL_TYPE_EXTENDED) ?? acl_init(1)
        guard acl != nil else { throw posixFailure() }
        defer {
            if let acl { _ = acl_free(UnsafeMutableRawPointer(acl)) }
        }

        try removeMatchingEntries(from: &acl, generatedUUID: identity.generatedUUID)
        var entry: acl_entry_t?
        guard acl_create_entry(&acl, &entry) == 0, let entry,
              acl_set_tag_type(entry, ACL_EXTENDED_ALLOW) == 0 else {
            throw posixFailure()
        }
        var generatedUUID = identity.generatedUUID.uuid
        guard withUnsafePointer(to: &generatedUUID, {
            acl_set_qualifier(entry, $0)
        }) == 0 else { throw posixFailure() }

        var permissions: acl_permset_t?
        guard acl_get_permset(entry, &permissions) == 0, let permissions,
              acl_clear_perms(permissions) == 0 else {
            throw posixFailure()
        }
        for permission in requiredPermissions(for: grant.access) {
            guard acl_add_perm(permissions, permission) == 0 else { throw posixFailure() }
        }
        guard acl_set_permset(entry, permissions) == 0,
              let acl,
              acl_valid(acl) == 0,
              acl_set_file(directory.path, ACL_TYPE_EXTENDED, acl) == 0,
              try containsExactGrant(
                  at: directory,
                  generatedUUID: identity.generatedUUID,
                  access: grant.access
              ) else {
            throw posixFailure()
        }
    }

    private func remove(
        identity: MacOSWindowsSMBRoleAccountIdentity,
        from directory: URL
    ) throws {
        let directory = try validatedDirectory(directory)
        guard let loadedACL = acl_get_file(directory.path, ACL_TYPE_EXTENDED) else { return }
        var acl: acl_t? = loadedACL
        defer {
            if let acl { _ = acl_free(UnsafeMutableRawPointer(acl)) }
        }
        try removeMatchingEntries(from: &acl, generatedUUID: identity.generatedUUID)
        guard let acl,
              acl_valid(acl) == 0,
              acl_set_file(directory.path, ACL_TYPE_EXTENDED, acl) == 0,
              try !containsIdentity(at: directory, generatedUUID: identity.generatedUUID) else {
            throw posixFailure()
        }
    }

    private func removeMatchingEntries(
        from acl: inout acl_t?,
        generatedUUID: UUID
    ) throws {
        guard let acl else { return }
        // Mutating an ACL can invalidate the implementation's entry cursor.
        // Delete one matching entry at a time and restart enumeration so a
        // duplicated stale grant can never survive cleanup.
        while true {
            var matchingEntry: acl_entry_t?
            var entry: acl_entry_t?
            var status = acl_get_entry(acl, ACL_FIRST_ENTRY.rawValue, &entry)
            while status == 0, let current = entry {
                if qualifier(of: current, matches: generatedUUID) {
                    matchingEntry = current
                    break
                }
                status = acl_get_entry(acl, ACL_NEXT_ENTRY.rawValue, &entry)
            }
            guard matchingEntry != nil || isEndOfACL(status) else { throw posixFailure() }
            guard let matchingEntry else { return }
            guard acl_delete_entry(acl, matchingEntry) == 0 else { throw posixFailure() }
        }
    }

    private func containsExactGrant(
        at directory: URL,
        generatedUUID: UUID,
        access: MacOSWindowsSMBACLGrant.Access
    ) throws -> Bool {
        guard let acl = acl_get_file(directory.path, ACL_TYPE_EXTENDED) else { return false }
        defer { _ = acl_free(UnsafeMutableRawPointer(acl)) }
        var entry: acl_entry_t?
        var status = acl_get_entry(acl, ACL_FIRST_ENTRY.rawValue, &entry)
        while status == 0, let current = entry {
            if qualifier(of: current, matches: generatedUUID),
               hasExactPermissions(current, access: access) {
                return true
            }
            status = acl_get_entry(acl, ACL_NEXT_ENTRY.rawValue, &entry)
        }
        guard isEndOfACL(status) else { throw posixFailure() }
        return false
    }

    private func containsIdentity(at directory: URL, generatedUUID: UUID) throws -> Bool {
        guard let acl = acl_get_file(directory.path, ACL_TYPE_EXTENDED) else { return false }
        defer { _ = acl_free(UnsafeMutableRawPointer(acl)) }
        var entry: acl_entry_t?
        var status = acl_get_entry(acl, ACL_FIRST_ENTRY.rawValue, &entry)
        while status == 0, let current = entry {
            if qualifier(of: current, matches: generatedUUID) { return true }
            status = acl_get_entry(acl, ACL_NEXT_ENTRY.rawValue, &entry)
        }
        guard isEndOfACL(status) else { throw posixFailure() }
        return false
    }

    /// Darwin returns `0` for a retrieved entry and reports the end of an ACL
    /// as `-1/EINVAL`; this differs from implementations that return `1` for
    /// an entry. Keep that platform contract explicit at every cursor site.
    private func isEndOfACL(_ status: Int32) -> Bool {
        status == -1 && errno == EINVAL
    }

    private func qualifier(of entry: acl_entry_t, matches generatedUUID: UUID) -> Bool {
        var tag = ACL_UNDEFINED_TAG
        guard acl_get_tag_type(entry, &tag) == 0,
              tag == ACL_EXTENDED_ALLOW,
              let qualifier = acl_get_qualifier(entry) else { return false }
        defer { _ = acl_free(qualifier) }
        var expected = generatedUUID.uuid
        return withUnsafeBytes(of: &expected) { bytes in
            memcmp(qualifier, bytes.baseAddress, bytes.count) == 0
        }
    }

    private func hasExactPermissions(
        _ entry: acl_entry_t,
        access: MacOSWindowsSMBACLGrant.Access
    ) -> Bool {
        var permissions: acl_permset_t?
        guard acl_get_permset(entry, &permissions) == 0, let permissions else { return false }
        let required = Set(requiredPermissions(for: access).map(\.rawValue))
        let known: [acl_perm_t] = [
            ACL_LIST_DIRECTORY, ACL_SEARCH, ACL_DELETE, ACL_ADD_FILE,
            ACL_ADD_SUBDIRECTORY, ACL_DELETE_CHILD, ACL_READ_ATTRIBUTES,
            ACL_WRITE_ATTRIBUTES, ACL_READ_EXTATTRIBUTES,
            ACL_WRITE_EXTATTRIBUTES, ACL_READ_SECURITY,
            ACL_WRITE_SECURITY, ACL_CHANGE_OWNER, ACL_SYNCHRONIZE,
        ]
        return known.allSatisfy { permission in
            (acl_get_perm_np(permissions, permission) == 1)
                == required.contains(permission.rawValue)
        }
    }

    private func requiredPermissions(
        for access: MacOSWindowsSMBACLGrant.Access
    ) -> [acl_perm_t] {
        switch access {
        case .traverse:
            [ACL_SEARCH]
        case .readDirectory:
            [
                ACL_LIST_DIRECTORY, ACL_SEARCH, ACL_READ_ATTRIBUTES,
                ACL_READ_EXTATTRIBUTES, ACL_READ_SECURITY,
            ]
        }
    }

    private func validatedDirectory(_ directory: URL) throws -> URL {
        let standardized = directory.standardizedFileURL
        let canonical = standardized.resolvingSymlinksInPath()
        var metadata = stat()
        guard directory.isFileURL,
              standardized.path == canonical.path,
              lstat(canonical.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR else {
            throw ServiceError.unsafePath("The Windows SMB ACL target is not an exact local directory.")
        }
        return canonical
    }

    private func posixFailure() -> Error {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}
