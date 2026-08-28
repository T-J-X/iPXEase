import Darwin
import Foundation

struct MacOSWindowsSMBACLGrant: Equatable, Sendable {
    enum Access: Equatable, Sendable {
        case traverse
        case readDirectory
        case readFile
        case readExecutableFile
    }

    let item: URL
    let access: Access
}

/// Installs UUID-qualified macOS extended ACLs without a shell command or a
/// user-name lookup. UUID qualifiers avoid Open Directory's negative-cache
/// window immediately after a transient account is created.
struct MacOSWindowsSMBSessionACL: Sendable {
    private static let maximumPublicationEntryCount = 65_536
    private static let maximumPublicationDirectoryDepth = 64

    /// Expands the immutable publication tree into direct, UUID-qualified
    /// grants. Setting an inheritable ACE after descendants already exist does
    /// not retrofit those descendants on APFS, so every object is deliberately
    /// covered before `smbd` publishes the share.
    static func publicationGrants(at root: URL) throws -> [MacOSWindowsSMBACLGrant] {
        let standardizedRoot = root.standardizedFileURL
        let canonicalRoot = standardizedRoot.resolvingSymlinksInPath()
        var rootMetadata = stat()
        guard root.isFileURL,
              standardizedRoot.path == canonicalRoot.path,
              lstat(canonicalRoot.path, &rootMetadata) == 0,
              rootMetadata.st_mode & S_IFMT == S_IFDIR else {
            throw ServiceError.unsafePath(
                "The Windows SMB ACL publication root is not an exact directory."
            )
        }

        var grants: [MacOSWindowsSMBACLGrant] = []
        try collectPublicationGrants(
            beneath: canonicalRoot,
            depth: 0,
            isRoot: true,
            grants: &grants
        )
        return grants
    }

    private static func collectPublicationGrants(
        beneath item: URL,
        depth: Int,
        isRoot: Bool,
        grants: inout [MacOSWindowsSMBACLGrant]
    ) throws {
        guard depth <= maximumPublicationDirectoryDepth,
              grants.count <= maximumPublicationEntryCount else {
            throw ServiceError.unsafePath("The Windows SMB ACL publication tree exceeds its bound.")
        }
        var metadata = stat()
        let standardized = item.standardizedFileURL
        let canonical = standardized.resolvingSymlinksInPath()
        guard standardized.path == canonical.path,
              lstat(canonical.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              isRoot || metadata.st_mode & mode_t(0o222) == 0 else {
            throw ServiceError.unsafePath(
                "The Windows SMB ACL publication tree contains an unsafe directory."
            )
        }
        grants.append(MacOSWindowsSMBACLGrant(item: canonical, access: .readDirectory))

        let children = try FileManager.default.contentsOfDirectory(
            at: canonical,
            includingPropertiesForKeys: nil,
            options: []
        ).sorted {
            $0.lastPathComponent.utf8.lexicographicallyPrecedes($1.lastPathComponent.utf8)
        }
        for child in children {
            guard grants.count <= maximumPublicationEntryCount else {
                throw ServiceError.unsafePath(
                    "The Windows SMB ACL publication tree exceeds its entry bound."
                )
            }
            let standardizedChild = child.standardizedFileURL
            let canonicalChild = standardizedChild.resolvingSymlinksInPath()
            var childMetadata = stat()
            guard standardizedChild.path == canonicalChild.path,
                  lstat(canonicalChild.path, &childMetadata) == 0,
                  childMetadata.st_mode & mode_t(0o222) == 0 else {
                throw ServiceError.unsafePath(
                    "The Windows SMB ACL publication tree contains an unsafe item."
                )
            }
            switch childMetadata.st_mode & S_IFMT {
            case S_IFDIR:
                try collectPublicationGrants(
                    beneath: canonicalChild,
                    depth: depth + 1,
                    isRoot: false,
                    grants: &grants
                )
            case S_IFREG:
                let executeBits = mode_t(S_IXUSR | S_IXGRP | S_IXOTH)
                let access: MacOSWindowsSMBACLGrant.Access =
                    childMetadata.st_mode & executeBits == 0
                        ? .readFile
                        : .readExecutableFile
                grants.append(MacOSWindowsSMBACLGrant(item: canonicalChild, access: access))
            default:
                throw ServiceError.unsafePath(
                    "The Windows SMB ACL publication tree contains an unsupported item."
                )
            }
        }
    }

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
                try? remove(identity: identity, from: grant.item)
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
            do { try remove(identity: identity, from: grant.item) }
            catch { failed = true }
        }
        guard !failed else { throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete }
    }

    private func install(
        identity: MacOSWindowsSMBRoleAccountIdentity,
        grant: MacOSWindowsSMBACLGrant
    ) throws {
        let item = try validatedItem(grant.item, access: grant.access)
        var acl = acl_get_file(item.path, ACL_TYPE_EXTENDED) ?? acl_init(1)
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
              acl_set_file(item.path, ACL_TYPE_EXTENDED, acl) == 0,
              try containsExactGrant(
                  at: item,
                  generatedUUID: identity.generatedUUID,
                  access: grant.access
              ) else {
            throw posixFailure()
        }
    }

    private func remove(
        identity: MacOSWindowsSMBRoleAccountIdentity,
        from item: URL
    ) throws {
        let item = try validatedItem(item)
        guard let loadedACL = acl_get_file(item.path, ACL_TYPE_EXTENDED) else { return }
        var acl: acl_t? = loadedACL
        defer {
            if let acl { _ = acl_free(UnsafeMutableRawPointer(acl)) }
        }
        try removeMatchingEntries(from: &acl, generatedUUID: identity.generatedUUID)
        guard let acl,
              acl_valid(acl) == 0,
              acl_set_file(item.path, ACL_TYPE_EXTENDED, acl) == 0,
              try !containsIdentity(at: item, generatedUUID: identity.generatedUUID) else {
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
        at item: URL,
        generatedUUID: UUID,
        access: MacOSWindowsSMBACLGrant.Access
    ) throws -> Bool {
        guard let acl = acl_get_file(item.path, ACL_TYPE_EXTENDED) else { return false }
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

    private func containsIdentity(at item: URL, generatedUUID: UUID) throws -> Bool {
        guard let acl = acl_get_file(item.path, ACL_TYPE_EXTENDED) else { return false }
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
            ACL_READ_DATA, ACL_EXECUTE, ACL_DELETE, ACL_ADD_FILE,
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
                ACL_READ_EXTATTRIBUTES, ACL_READ_SECURITY, ACL_SYNCHRONIZE,
            ]
        case .readFile:
            [
                ACL_READ_DATA, ACL_READ_ATTRIBUTES, ACL_READ_EXTATTRIBUTES,
                ACL_READ_SECURITY, ACL_SYNCHRONIZE,
            ]
        case .readExecutableFile:
            [
                ACL_READ_DATA, ACL_EXECUTE, ACL_READ_ATTRIBUTES,
                ACL_READ_EXTATTRIBUTES, ACL_READ_SECURITY, ACL_SYNCHRONIZE,
            ]
        }
    }

    private func validatedItem(
        _ item: URL,
        access: MacOSWindowsSMBACLGrant.Access? = nil
    ) throws -> URL {
        let standardized = item.standardizedFileURL
        let canonical = standardized.resolvingSymlinksInPath()
        var metadata = stat()
        guard item.isFileURL,
              standardized.path == canonical.path,
              lstat(canonical.path, &metadata) == 0,
              [S_IFDIR, S_IFREG].contains(metadata.st_mode & S_IFMT) else {
            throw ServiceError.unsafePath("The Windows SMB ACL target is not an exact local item.")
        }
        if let access {
            let expectedType: mode_t = switch access {
            case .traverse, .readDirectory: S_IFDIR
            case .readFile, .readExecutableFile: S_IFREG
            }
            guard metadata.st_mode & S_IFMT == expectedType,
                  access != .readExecutableFile
                    || metadata.st_mode & mode_t(S_IXUSR | S_IXGRP | S_IXOTH) != 0 else {
                throw ServiceError.unsafePath(
                    "The Windows SMB ACL target does not match its qualified access class."
                )
            }
        }
        return canonical
    }

    private func posixFailure() -> Error {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}
