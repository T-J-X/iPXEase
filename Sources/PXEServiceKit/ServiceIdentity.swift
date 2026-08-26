import Darwin
import Foundation

public struct ServiceIdentity: Hashable, Sendable {
    public static let accountName = "_pxestudio"

    public let userName: String
    public let groupName: String
    public let userID: uid_t
    public let groupID: gid_t

    /// The HTTP helper drops to the service account only when the process
    /// does not already run as that account (the root daemon lane). In the
    /// user-level data-plane lane the identity is the current user and the
    /// children inherit it directly.
    public var httpPrivilegeDropArguments: [String] {
        guard userID != geteuid() || groupID != getegid() else { return [] }
        return ["--run-as-user", "\(userID)", "--run-as-group", "\(groupID)"]
    }

    public init(userName: String, groupName: String, userID: uid_t, groupID: gid_t) throws {
        guard !userName.isEmpty, userName.utf8.count <= 128,
              userName.utf8.allSatisfy({ $0 >= 32 && $0 < 127 }),
              !groupName.isEmpty, groupName.utf8.count <= 128,
              groupName.utf8.allSatisfy({ $0 >= 32 && $0 < 127 }),
              userID > 0,
              groupID > 0 else {
            throw ServiceError.invalidConfiguration(
                "The data-plane service identity must name a non-root local account."
            )
        }
        self.userName = userName
        self.groupName = groupName
        self.userID = userID
        self.groupID = groupID
    }

    /// The user-level data-plane identity (design Phase B): the current
    /// process account, resolved with a numeric round-trip so a renamed
    /// account cannot smuggle capabilities.
    public static func currentUser() throws -> ServiceIdentity {
        let userID = geteuid()
        guard userID > 0,
              let password = getpwuid(userID)?.pointee else {
            throw ServiceError.invalidConfiguration(
                "The data plane requires a non-root local user account."
            )
        }
        let userName = String(cString: password.pw_name)
        let primaryGroupID = password.pw_gid
        guard let group = getgrgid(primaryGroupID)?.pointee else {
            throw ServiceError.invalidConfiguration(
                "The current user's primary group could not be resolved."
            )
        }
        let identity = try ServiceIdentity(
            userName: userName,
            groupName: String(cString: group.gr_name),
            userID: userID,
            groupID: primaryGroupID
        )
        guard let canonicalUser = getpwuid(identity.userID)?.pointee.pw_name,
              String(cString: canonicalUser) == userName,
              let canonicalGroup = getgrgid(identity.groupID)?.pointee.gr_name,
              String(cString: canonicalGroup) == identity.groupName else {
            throw ServiceError.invalidConfiguration(
                "The current user's numeric identity does not resolve uniquely back to its account."
            )
        }
        return identity
    }
}

public struct ServiceIdentityInstallContract: Hashable, Sendable {
    public let accountName = ServiceIdentity.accountName
    public let groupName = ServiceIdentity.accountName
    public let homeDirectory = "/var/empty"
    public let loginShell = "/usr/bin/false"
    public let isHidden = true
    public let passwordAuthenticationIsDisabled = true
    public let allowsSupplementaryGroups = false

    public init() {}
}

public protocol ServiceIdentityResolving: Sendable {
    func resolve() throws -> ServiceIdentity
}

public struct SystemServiceIdentityResolver: ServiceIdentityResolving {
    public init() {}

    public func resolve() throws -> ServiceIdentity {
        // The user-level data-plane lane (design Phase B) runs in the app
        // process and owns the children directly; the strict _pxestudio
        // drop identity applies only to the root daemon lane.
        if geteuid() != 0 {
            return try ServiceIdentity.currentUser()
        }
        let account = ServiceIdentity.accountName
        guard let password = getpwnam(account)?.pointee else {
            throw ServiceError.invalidConfiguration(
                "The dedicated _pxestudio service identity is not installed. Run the privileged install/repair workflow before starting services."
            )
        }
        let userName = String(cString: password.pw_name)
        let userID = password.pw_uid
        let primaryGroupID = password.pw_gid
        guard String(cString: password.pw_dir) == "/var/empty",
              String(cString: password.pw_shell) == "/usr/bin/false" else {
            throw ServiceError.invalidConfiguration(
                "The _pxestudio account must use /var/empty and the non-login /usr/bin/false shell."
            )
        }
        guard let group = getgrnam(account)?.pointee else {
            throw ServiceError.invalidConfiguration(
                "The dedicated _pxestudio service identity is not installed. Run the privileged install/repair workflow before starting services."
            )
        }
        let groupName = String(cString: group.gr_name)
        guard primaryGroupID == group.gr_gid else {
            throw ServiceError.invalidConfiguration(
                "The _pxestudio account primary group does not match the dedicated _pxestudio group."
            )
        }
        var explicitMembers = [String]()
        if let members = group.gr_mem {
            var index = 0
            while let member = members[index] {
                explicitMembers.append(String(cString: member))
                index += 1
            }
        }
        guard explicitMembers.allSatisfy({ $0 == account }) else {
            throw ServiceError.invalidConfiguration(
                "The dedicated _pxestudio group must not grant service capabilities to another account."
            )
        }
        let identity = try ServiceIdentity(
            userName: userName,
            groupName: groupName,
            userID: userID,
            groupID: group.gr_gid
        )
        guard let canonicalUser = getpwuid(identity.userID)?.pointee.pw_name,
              String(cString: canonicalUser) == account,
              let canonicalGroup = getgrgid(identity.groupID)?.pointee.gr_name,
              String(cString: canonicalGroup) == account else {
            throw ServiceError.invalidConfiguration(
                "The _pxestudio numeric identity does not resolve uniquely back to the dedicated account."
            )
        }
        let supplementaryGroups = try explicitlyGrantedSupplementaryGroups(for: identity)
        guard supplementaryGroups.isEmpty else {
            throw ServiceError.invalidConfiguration(
                "The _pxestudio account must not belong to supplementary groups."
            )
        }
        return identity
    }

    private func explicitlyGrantedSupplementaryGroups(for identity: ServiceIdentity) throws -> [gid_t] {
        setgrent()
        defer { endgrent() }

        var groupsChecked = 0
        var explicitGroups = [gid_t]()
        while let group = getgrent()?.pointee {
            groupsChecked += 1
            guard groupsChecked <= 4_096 else {
                throw ServiceError.invalidConfiguration("Could not enumerate the _pxestudio account groups safely.")
            }
            guard group.gr_gid != identity.groupID,
                  let members = group.gr_mem else {
                continue
            }
            var index = 0
            while let member = members[index] {
                if String(cString: member) == identity.userName {
                    explicitGroups.append(group.gr_gid)
                    break
                }
                index += 1
            }
        }
        return explicitGroups
    }
}

public struct FixedServiceIdentityResolver: ServiceIdentityResolving {
    public let identity: ServiceIdentity

    public init(identity: ServiceIdentity) {
        self.identity = identity
    }

    public func resolve() throws -> ServiceIdentity { identity }
}

public struct ServiceFilesystemLayout: Sendable, Equatable {
    public let baseRoot: URL
    public var libraryRoot: URL { baseRoot.appendingPathComponent("Library", isDirectory: true) }
    public var imagesRoot: URL { libraryRoot.appendingPathComponent("Images", isDirectory: true) }
    public var assetsRoot: URL { libraryRoot.appendingPathComponent("Assets", isDirectory: true) }
    public var tftpRoot: URL { baseRoot.appendingPathComponent("TFTP", isDirectory: true) }
    public var stateRoot: URL { baseRoot.appendingPathComponent("State", isDirectory: true) }
    public var logsRoot: URL { baseRoot.appendingPathComponent("Logs", isDirectory: true) }
    /// Runtime files that a privilege-dropped data-plane child may open. This
    /// remains separate from daemon-private State and its control-plane ledgers.
    public var runtimeRoot: URL { baseRoot.appendingPathComponent("Runtime", isDirectory: true) }

    public init(baseRoot: URL) {
        self.baseRoot = baseRoot.standardizedFileURL
    }
}

public struct ServiceFilesystemPolicy: Sendable {
    public let layout: ServiceFilesystemLayout
    public let identity: ServiceIdentity

    public init(baseRoot: URL, identity: ServiceIdentity) {
        self.layout = ServiceFilesystemLayout(baseRoot: baseRoot)
        self.identity = identity
    }

    /// Creates only the stable ownership boundary. State and Logs remain
    /// daemon-private; Images and Assets are never capabilities of data-plane children.
    /// When the daemon creates the data root on the operator's behalf
    /// (`operatorUserID`, phase-C semantics), the created operator-visible
    /// roots are adopted to the operator account instead of remaining owned
    /// by the daemon process — a root-created root breaks the user-privilege
    /// write lane (EACCES). Pre-existing roots are never re-adopted here;
    /// the one-shot migration lane is the recovery path for legacy roots.
    public func prepareRoots(operatorUserID: uid_t? = nil) throws {
        let createdRoots = try createdOperatorVisibleRoots()
        try secureDirectory(layout.baseRoot, owner: geteuid(), group: identity.groupID, mode: 0o710)
        try secureDirectory(layout.libraryRoot, owner: geteuid(), group: identity.groupID, mode: 0o710)
        try secureDirectory(layout.imagesRoot, owner: geteuid(), group: getegid(), mode: 0o700)
        try secureDirectory(layout.assetsRoot, owner: geteuid(), group: getegid(), mode: 0o700)
        try secureDirectory(layout.tftpRoot, owner: geteuid(), group: identity.groupID, mode: 0o710)
        try secureDirectory(layout.stateRoot, owner: geteuid(), group: getegid(), mode: 0o700)
        try secureDirectory(layout.logsRoot, owner: geteuid(), group: getegid(), mode: 0o700)
        try secureDirectory(layout.runtimeRoot, owner: identity.userID, group: identity.groupID, mode: 0o700)
        for privateRoot in [layout.imagesRoot, layout.assetsRoot, layout.stateRoot, layout.logsRoot] {
            try secureTree(
                at: privateRoot,
                fileOwner: geteuid(),
                group: getegid(),
                fileMode: 0o600,
                directoryMode: 0o700,
                rootOwner: geteuid()
            )
        }
        try secureTree(
            at: layout.runtimeRoot,
            fileOwner: identity.userID,
            group: identity.groupID,
            fileMode: 0o600,
            directoryMode: 0o700,
            rootOwner: identity.userID
        )
        if let operatorUserID, operatorUserID > 0, operatorUserID != geteuid() {
            for root in createdRoots {
                guard chown(root.path, operatorUserID, identity.groupID) == 0 else {
                    throw filesystemFailure("adopt created data root", root)
                }
            }
        }
    }

    /// The operator-visible roots this invocation is about to create: the
    /// data root, its library, and its state directory. Adoption applies
    /// only to what the daemon creates, never to pre-existing state.
    private func createdOperatorVisibleRoots() throws -> [URL] {
        let candidates = [
            layout.baseRoot,
            layout.libraryRoot,
            layout.stateRoot,
        ]
        return candidates.filter { !FileManager.default.fileExists(atPath: $0.path) }
    }

    public func sealTFTPRoot(allowedFilenames: Set<String>) throws {
        guard !allowedFilenames.isEmpty,
              allowedFilenames.allSatisfy({ name in
                  !name.isEmpty && name == URL(fileURLWithPath: name).lastPathComponent && !name.hasPrefix(".")
              }) else {
            throw ServiceError.invalidConfiguration("The managed TFTP allowlist is invalid.")
        }
        let contents = try FileManager.default.contentsOfDirectory(
            at: layout.tftpRoot,
            includingPropertiesForKeys: nil,
            options: []
        )
        guard Set(contents.map(\.lastPathComponent)) == allowedFilenames else {
            throw ServiceError.invalidConfiguration(
                "The managed TFTP root must contain exactly the verified bootstrap allowlist."
            )
        }
        for url in contents {
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0,
                  metadata.st_mode & S_IFMT == S_IFREG,
                  metadata.st_uid == geteuid(),
                  metadata.st_nlink == 1,
                  chown(url.path, geteuid(), identity.groupID) == 0,
                  chmod(url.path, 0o440) == 0 else {
                throw filesystemFailure("seal TFTP bootstrap", url)
            }
            try rejectExtendedACL(at: url)
        }
        var rootMetadata = stat()
        guard lstat(layout.tftpRoot.path, &rootMetadata) == 0,
              rootMetadata.st_mode & S_IFMT == S_IFDIR,
              rootMetadata.st_uid == geteuid(),
              chown(layout.tftpRoot.path, geteuid(), identity.groupID) == 0,
              // dnsmasq drops to the service account before opening the
              // directory. It needs read+execute on the sealed directory to
              // resolve the two allowlisted bootstrap names; the group still
              // has no write capability.
              chmod(layout.tftpRoot.path, 0o550) == 0 else {
            throw filesystemFailure("seal TFTP root", layout.tftpRoot)
        }
        try rejectExtendedACL(at: layout.tftpRoot)
    }

    private func secureTree(
        at root: URL,
        fileOwner: uid_t,
        group: gid_t,
        fileMode: mode_t,
        directoryMode: mode_t,
        rootOwner: uid_t
    ) throws {
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [])
        var directories = [root]
        while let url = enumerator?.nextObject() as? URL {
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0 else { throw filesystemFailure("inspect", url) }
            switch metadata.st_mode & S_IFMT {
            case S_IFDIR:
                directories.append(url)
            case S_IFREG:
                guard metadata.st_nlink == 1,
                      chown(url.path, fileOwner, group) == 0,
                      chmod(url.path, fileMode) == 0 else {
                    throw filesystemFailure("seal", url)
                }
                try rejectExtendedACL(at: url)
            default:
                throw ServiceError.invalidConfiguration("A service data root contains an unsupported filesystem entry.")
            }
        }
        for directory in directories.sorted(by: { $0.pathComponents.count > $1.pathComponents.count }) {
            let owner = directory == root ? rootOwner : fileOwner
            guard chown(directory.path, owner, group) == 0,
                  chmod(directory.path, directoryMode) == 0 else {
                throw filesystemFailure("seal", directory)
            }
            try rejectExtendedACL(at: directory)
        }
    }

    private func secureDirectory(_ url: URL, owner: uid_t, group: gid_t, mode: mode_t) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              chown(url.path, owner, group) == 0,
              chmod(url.path, mode) == 0,
              lstat(url.path, &metadata) == 0,
              metadata.st_uid == owner,
              metadata.st_gid == group,
              metadata.st_mode & mode_t(0o7777) == mode else {
            throw filesystemFailure("secure", url)
        }
        try rejectExtendedACL(at: url)
    }

    private func rejectExtendedACL(at url: URL) throws {
        errno = 0
        guard let accessControlList = acl_get_file(url.path, ACL_TYPE_EXTENDED) else {
            guard errno == ENOENT || errno == ENOTSUP else {
                throw filesystemFailure("inspect access control", url)
            }
            return
        }
        defer { acl_free(UnsafeMutableRawPointer(accessControlList)) }
        if Self.isReadOnlyOrTraverseACL(accessControlList) {
            return
        }
        throw ServiceError.invalidConfiguration(
            "A private service path must not contain an extended access-control list: \(url.path)"
        )
    }

    static func isReadOnlyOrTraverseACL(_ acl: acl_t) -> Bool {
        var entry: acl_entry_t?
        var status = acl_get_entry(acl, ACL_FIRST_ENTRY.rawValue, &entry)
        while status == 0, let current = entry {
            var tag = ACL_UNDEFINED_TAG
            if acl_get_tag_type(current, &tag) != 0 || tag != ACL_EXTENDED_ALLOW {
                return false
            }
            var permissions: acl_permset_t?
            if acl_get_permset(current, &permissions) != 0 || permissions == nil {
                return false
            }
            let dangerousPerms: [acl_perm_t] = [
                ACL_DELETE, ACL_ADD_FILE, ACL_ADD_SUBDIRECTORY,
                ACL_DELETE_CHILD, ACL_WRITE_ATTRIBUTES,
                ACL_WRITE_EXTATTRIBUTES, ACL_WRITE_SECURITY,
                ACL_CHANGE_OWNER
            ]
            for perm in dangerousPerms {
                if acl_get_perm_np(permissions, perm) == 1 {
                    return false
                }
            }
            status = acl_get_entry(acl, ACL_NEXT_ENTRY.rawValue, &entry)
        }
        return status == -1 && (errno == EINVAL || errno == 0)
    }

    private func filesystemFailure(_ operation: String, _ url: URL) -> ServiceError {
        ServiceError.commandFailed(
            executable: operation,
            status: Int32(errno),
            message: "Could not enforce the private service filesystem policy at \(url.path)."
        )
    }
}

public actor PrivateBoundedLogSink {
    public let fileURL: URL
    public let maximumByteCount: Int

    public init(fileURL: URL, maximumByteCount: Int = 1 * 1_024 * 1_024) throws {
        guard fileURL.isFileURL,
              fileURL.path.hasPrefix("/"),
              (4 * 1_024...16 * 1_024 * 1_024).contains(maximumByteCount) else {
            throw ServiceError.invalidConfiguration("The private log sink configuration is invalid.")
        }
        self.fileURL = fileURL.standardizedFileURL
        self.maximumByteCount = maximumByteCount
        try Self.prepare(fileURL: self.fileURL, maximumByteCount: maximumByteCount)
    }

    public func append(_ text: String) throws {
        let incoming = Data(Data(Self.redact(text).utf8).suffix(maximumByteCount))
        let descriptor = open(fileURL.path, O_RDWR | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else { throw Self.posixFailure("open", fileURL) }
        defer { close(descriptor) }
        try Self.validate(descriptor: descriptor, fileURL: fileURL)
        guard flock(descriptor, LOCK_EX) == 0 else { throw Self.posixFailure("lock", fileURL) }
        defer { flock(descriptor, LOCK_UN) }

        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0 else { throw Self.posixFailure("inspect", fileURL) }
        let retainedCount = min(maximumByteCount - incoming.count, max(0, Int(metadata.st_size)))
        var retained = Data(count: retainedCount)
        if retainedCount > 0 {
            let offset = max(0, metadata.st_size - off_t(retainedCount))
            try Self.readExactly(into: &retained, descriptor: descriptor, offset: offset, fileURL: fileURL)
        }
        let result = retained + incoming
        guard ftruncate(descriptor, 0) == 0 else { throw Self.posixFailure("truncate", fileURL) }
        var written = 0
        while written < result.count {
            let count = result.withUnsafeBytes { bytes in
                pwrite(descriptor, bytes.baseAddress?.advanced(by: written), result.count - written, off_t(written))
            }
            guard count > 0 else {
                if count < 0, errno == EINTR { continue }
                throw Self.posixFailure("write", fileURL)
            }
            written += count
        }
        guard fsync(descriptor) == 0 else { throw Self.posixFailure("synchronize", fileURL) }
    }

    public func snapshot() throws -> String {
        let descriptor = open(fileURL.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else { throw Self.posixFailure("open", fileURL) }
        defer { close(descriptor) }
        try Self.validate(descriptor: descriptor, fileURL: fileURL)
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0 else { throw Self.posixFailure("inspect", fileURL) }
        let count = min(maximumByteCount, max(0, Int(metadata.st_size)))
        var data = Data(count: count)
        try Self.readExactly(
            into: &data,
            descriptor: descriptor,
            offset: max(0, metadata.st_size - off_t(count)),
            fileURL: fileURL
        )
        return String(decoding: data, as: UTF8.self)
    }

    public nonisolated static func redact(_ text: String) -> String {
        let text = redactIPv6(in: text)
        let replacements = [
            (#"(?i)\b(?:[0-9a-f]{2}[:-]){5}[0-9a-f]{2}\b"#, "<mac>"),
            (#"\b(?:[0-9]{1,3}\.){3}[0-9]{1,3}\b"#, "<ipv4>"),
            (#"(?i)\b(hostname|client-id|clientid|client-name|name)\s*[=:]\s*[^\s,]+"#, "$1=<client>"),
            (#"(?im)(\bDHCP(?:ACK|OFFER|REQUEST|DISCOVER|INFORM|DECLINE|RELEASE|NAK)\([^\r\n)]*\)[^\r\n]*?<mac>\s+)[^\s,\r\n]+(?=\s*$)"#, "$1<client>"),
            (#"(?im)\b(vendor class|user class)\s*:\s*[^\r\n]*"#, "$1: <client-class>"),
        ]
        return replacements.reduce(text) { value, replacement in
            guard let expression = try? NSRegularExpression(pattern: replacement.0) else { return value }
            let range = NSRange(value.startIndex..<value.endIndex, in: value)
            return expression.stringByReplacingMatches(in: value, range: range, withTemplate: replacement.1)
        }
    }

    private nonisolated static func redactIPv6(in text: String) -> String {
        guard let expression = try? NSRegularExpression(
            pattern: #"(?i)(?<![0-9a-f:])[0-9a-f:]{2,39}(?![0-9a-f:])"#
        ) else {
            return text
        }
        var redacted = text
        let matches = expression.matches(
            in: text,
            range: NSRange(text.startIndex..<text.endIndex, in: text)
        )
        for match in matches.reversed() {
            guard let range = Range(match.range, in: redacted) else { continue }
            let candidate = String(redacted[range])
            var address = in6_addr()
            let isIPv6 = candidate.withCString { inet_pton(AF_INET6, $0, &address) == 1 }
            if isIPv6 {
                redacted.replaceSubrange(range, with: "<ipv6>")
            }
        }
        return redacted
    }

    private nonisolated static func prepare(fileURL: URL, maximumByteCount: Int) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var directoryMetadata = stat()
        guard lstat(directory.path, &directoryMetadata) == 0,
              directoryMetadata.st_mode & S_IFMT == S_IFDIR,
              directoryMetadata.st_uid == geteuid() else {
            throw ServiceError.invalidConfiguration("The private log directory has unsafe ownership, type, or permissions.")
        }
        try rejectExtendedAccessControlList(at: directory)
        guard chmod(directory.path, 0o700) == 0,
              lstat(directory.path, &directoryMetadata) == 0,
              directoryMetadata.st_mode & mode_t(0o7777) == 0o700 else {
            throw posixFailure("secure", directory)
        }
        let descriptor = open(fileURL.path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, mode_t(0o600))
        guard descriptor >= 0 else { throw posixFailure("create", fileURL) }
        defer { close(descriptor) }
        guard fchmod(descriptor, 0o600) == 0 else { throw posixFailure("secure", fileURL) }
        try validate(descriptor: descriptor, fileURL: fileURL)
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0 else { throw posixFailure("inspect", fileURL) }
        if metadata.st_size > 0 {
            let retainedCount = Int(min(metadata.st_size, off_t(maximumByteCount)))
            var retained = Data(count: retainedCount)
            try readExactly(
                into: &retained,
                descriptor: descriptor,
                offset: metadata.st_size - off_t(retainedCount),
                fileURL: fileURL
            )
            if metadata.st_size > off_t(retainedCount) {
                if let newline = retained.firstIndex(of: 0x0A) {
                    retained.removeSubrange(...newline)
                } else {
                    retained.removeAll()
                }
            }
            let sanitized = Data(Data(redact(String(decoding: retained, as: UTF8.self)).utf8)
                .suffix(maximumByteCount))
            guard ftruncate(descriptor, 0) == 0 else { throw posixFailure("truncate", fileURL) }
            var written = 0
            while written < sanitized.count {
                let count = sanitized.withUnsafeBytes { bytes in
                    pwrite(
                        descriptor,
                        bytes.baseAddress?.advanced(by: written),
                        sanitized.count - written,
                        off_t(written)
                    )
                }
                guard count > 0 else {
                    if count < 0, errno == EINTR { continue }
                    throw posixFailure("write", fileURL)
                }
                written += count
            }
            guard fsync(descriptor) == 0 else { throw posixFailure("synchronize", fileURL) }
        }
    }

    private nonisolated static func validate(descriptor: Int32, fileURL: URL) throws {
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == geteuid(),
              metadata.st_nlink == 1,
              metadata.st_mode & mode_t(0o7777) == 0o600 else {
            throw ServiceError.invalidConfiguration("The private log sink has unsafe ownership, type, or permissions.")
        }
        errno = 0
        if let accessControlList = acl_get_fd_np(descriptor, ACL_TYPE_EXTENDED) {
            acl_free(UnsafeMutableRawPointer(accessControlList))
            throw ServiceError.invalidConfiguration("The private log sink must not have an extended access-control list.")
        }
        guard errno == ENOENT || errno == ENOTSUP else {
            throw posixFailure("inspect access control", fileURL)
        }
    }

    private nonisolated static func readExactly(
        into data: inout Data,
        descriptor: Int32,
        offset: off_t,
        fileURL: URL
    ) throws {
        let byteCount = data.count
        var readCount = 0
        while readCount < byteCount {
            let result = data.withUnsafeMutableBytes { bytes in
                pread(
                    descriptor,
                    bytes.baseAddress?.advanced(by: readCount),
                    byteCount - readCount,
                    offset + off_t(readCount)
                )
            }
            guard result > 0 else {
                if result < 0, errno == EINTR { continue }
                throw posixFailure("read", fileURL)
            }
            readCount += result
        }
    }

    private nonisolated static func posixFailure(_ operation: String, _ url: URL) -> ServiceError {
        ServiceError.commandFailed(
            executable: operation,
            status: Int32(errno),
            message: "Private log sink failure at \(url.path)."
        )
    }
}
