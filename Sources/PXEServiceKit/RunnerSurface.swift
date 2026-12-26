import Darwin
import Foundation
import PXECore

struct RunnerClientContext: Sendable, Equatable {
    let userIdentifier: UInt32
    let primaryGroupIdentifier: UInt32
    let account: DaemonUserAccount
    let homeDirectory: URL

    var dataRoot: URL {
        homeDirectory.appendingPathComponent(
            "Library/Application Support/PXEase",
            isDirectory: true
        ).standardizedFileURL
    }

    var miniTFTPPayloadRoot: URL {
        dataRoot.appendingPathComponent("TFTP", isDirectory: true)
            .standardizedFileURL
    }
}

enum RunnerSecureFilesystem {
    /// Opens an absolute directory one component at a time with O_NOFOLLOW.
    /// Root-owned system ancestors are allowed until the path enters the
    /// authenticated user's tree; every later component must remain owned by
    /// that user and no component may be group/other writable.
    static func openTrustedDirectory(
        at directory: URL,
        userIdentifier: UInt32
    ) throws -> Int32 {
        guard let descriptor = try openTrustedDirectory(
            at: directory,
            userIdentifier: userIdentifier,
            permitsRootIdentity: false,
            permitsMissingFinalComponent: false
        ) else {
            throw ServiceError.invalidConfiguration(
                "The runner directory disappeared during secure traversal."
            )
        }
        return descriptor
    }

    /// Opens a fixed migration source as the current helper identity. The
    /// installed helper runs as root; unit tests exercise the same traversal
    /// beneath their non-root temporary owner.
    static func openProcessOwnedDirectory(at directory: URL) throws -> Int32 {
        guard let descriptor = try openTrustedDirectory(
            at: directory,
            userIdentifier: UInt32(geteuid()),
            permitsRootIdentity: true,
            permitsMissingFinalComponent: false
        ) else {
            throw ServiceError.invalidConfiguration(
                "The fixed migration source disappeared during secure traversal."
            )
        }
        return descriptor
    }

    /// Returns nil only when the final fixed source leaf is absent. Missing or
    /// unsafe ancestors, links, foreign ownership, writable components, ACL
    /// grants, and inspection failures remain errors.
    static func openProcessOwnedDirectoryIfPresent(
        at directory: URL
    ) throws -> Int32? {
        try openTrustedDirectory(
            at: directory,
            userIdentifier: UInt32(geteuid()),
            permitsRootIdentity: true,
            permitsMissingFinalComponent: true
        )
    }

    private static func openTrustedDirectory(
        at directory: URL,
        userIdentifier: UInt32,
        permitsRootIdentity: Bool,
        permitsMissingFinalComponent: Bool
    ) throws -> Int32? {
        let standardized = directory.standardizedFileURL
        guard standardized.isFileURL,
              standardized.path.hasPrefix("/"),
              userIdentifier > 0 || permitsRootIdentity else {
            throw ServiceError.invalidConfiguration(
                "The runner directory must be an absolute client-owned path."
            )
        }
        let components = standardized.pathComponents.filter { $0 != "/" }
        var descriptor = Darwin.open(
            "/",
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard descriptor >= 0 else {
            throw posixFailure("open the runner filesystem root")
        }
        var enteredClientTree = false
        do {
            try validateTrustedDirectoryComponent(
                descriptor,
                userIdentifier: userIdentifier,
                enteredClientTree: &enteredClientTree
            )
            for (index, component) in components.enumerated() {
                let next = Darwin.openat(
                    descriptor,
                    component,
                    O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
                )
                guard next >= 0 else {
                    let code = errno
                    if permitsMissingFinalComponent,
                       index == components.index(before: components.endIndex),
                       code == ENOENT {
                        Darwin.close(descriptor)
                        return nil
                    }
                    throw posixFailure(
                        "open runner path component \(component) beneath \(standardized.path)",
                        code: code
                    )
                }
                do {
                    try validateTrustedDirectoryComponent(
                        next,
                        userIdentifier: userIdentifier,
                        enteredClientTree: &enteredClientTree
                    )
                } catch {
                    Darwin.close(next)
                    throw error
                }
                Darwin.close(descriptor)
                descriptor = next
            }
            guard enteredClientTree else {
                throw ServiceError.invalidConfiguration(
                    "The runner path never entered the authenticated user's tree."
                )
            }
            return descriptor
        } catch {
            Darwin.close(descriptor)
            throw error
        }
    }

    private static func validateTrustedDirectoryComponent(
        _ descriptor: Int32,
        userIdentifier: UInt32,
        enteredClientTree: inout Bool
    ) throws {
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0 else {
            throw posixFailure("inspect a runner path component")
        }
        let owner = UInt32(metadata.st_uid)
        let permissions = metadata.st_mode & mode_t(0o7777)
        let ownerIsTrusted = owner == userIdentifier
        guard metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_nlink >= 1,
              permissions & mode_t(0o022) == 0,
              ownerIsTrusted || (!enteredClientTree && owner == 0) else {
            throw ServiceError.invalidConfiguration(
                "A runner path component is symlinked, writable by another account, or has foreign ownership."
            )
        }
        try validateRestrictiveExtendedACL(
            descriptor,
            role: "runner path component"
        )
        enteredClientTree = enteredClientTree || ownerIsTrusted
    }

    /// Existing user and migration-source paths may carry macOS's restrictive
    /// `everyone deny delete` entries. Any grant (or unknown ACL shape) expands
    /// authority and is rejected.
    static func validateRestrictiveExtendedACL(
        _ descriptor: Int32,
        role: String
    ) throws {
        errno = 0
        guard let accessControlList = acl_get_fd_np(
            descriptor,
            ACL_TYPE_EXTENDED
        ) else {
            guard errno == ENOENT || errno == ENOTSUP else {
                throw posixFailure("inspect the \(role) access-control list")
            }
            return
        }
        defer { _ = acl_free(UnsafeMutableRawPointer(accessControlList)) }

        var entry: acl_entry_t?
        errno = 0
        var status = acl_get_entry(
            accessControlList,
            ACL_FIRST_ENTRY.rawValue,
            &entry
        )
        while status == 0, let current = entry {
            var tag = ACL_UNDEFINED_TAG
            guard acl_get_tag_type(current, &tag) == 0,
                  tag == ACL_EXTENDED_DENY else {
                throw ServiceError.invalidConfiguration(
                    "The \(role) contains an access-control grant."
                )
            }
            errno = 0
            status = acl_get_entry(
                accessControlList,
                ACL_NEXT_ENTRY.rawValue,
                &entry
            )
        }
        guard status == -1, errno == EINVAL else {
            throw posixFailure("enumerate the \(role) access-control list")
        }
    }

    static func stripExtendedACL(_ descriptor: Int32, role: String) throws {
        guard let emptyACL = acl_init(0) else {
            throw posixFailure("allocate an empty \(role) access-control list")
        }
        defer { _ = acl_free(UnsafeMutableRawPointer(emptyACL)) }
        guard acl_set_fd_np(descriptor, emptyACL, ACL_TYPE_EXTENDED) == 0 else {
            throw posixFailure("strip the \(role) access-control list")
        }
        try validateNoExtendedACL(descriptor, role: role)
    }

    static func validateNoExtendedACL(_ descriptor: Int32, role: String) throws {
        errno = 0
        guard let accessControlList = acl_get_fd_np(
            descriptor,
            ACL_TYPE_EXTENDED
        ) else {
            guard errno == ENOENT || errno == ENOTSUP else {
                throw posixFailure("inspect the \(role) access-control list")
            }
            return
        }
        defer { _ = acl_free(UnsafeMutableRawPointer(accessControlList)) }
        var entry: acl_entry_t?
        errno = 0
        let status = acl_get_entry(
            accessControlList,
            ACL_FIRST_ENTRY.rawValue,
            &entry
        )
        guard status == -1, errno == EINVAL else {
            throw ServiceError.invalidConfiguration(
                "The \(role) must not retain an extended access-control list."
            )
        }
    }

    static func validateOwnedDirectoryDescriptor(
        _ descriptor: Int32,
        userIdentifier: UInt32,
        groupIdentifier: UInt32,
        permissions: mode_t = 0o700
    ) throws {
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == uid_t(userIdentifier),
              metadata.st_gid == gid_t(groupIdentifier),
              metadata.st_mode & mode_t(0o7777) == permissions else {
            throw ServiceError.invalidConfiguration(
                "A runner-created directory failed its ownership or permission contract."
            )
        }
        try validateNoExtendedACL(descriptor, role: "runner-created directory")
    }

    private static func posixFailure(
        _ operation: String,
        code: Int32 = errno
    ) -> ServiceError {
        ServiceError.invalidConfiguration(
            "Could not \(operation): \(String(cString: strerror(code)))."
        )
    }
}

/// Fixed root-owned state for the one privileged child process. This is not a
/// caller-selected filesystem capability: every ancestor and the final leaf
/// are opened descriptor-relatively without following links before the daemon
/// creates a configuration file or process ledger.
public enum RunnerPrivilegedFilesystem {
    public static let stateRoot = URL(
        fileURLWithPath: "/Library/Application Support/PXE Studio/Runner",
        isDirectory: true
    ).standardizedFileURL

    public static func prepareStateRoot() throws -> URL {
        guard geteuid() == 0 else {
            throw ServiceError.invalidConfiguration(
                "The privileged runner state root can only be prepared by the root helper."
            )
        }
        var descriptor = Darwin.open(
            "/",
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard descriptor >= 0 else {
            throw posixFailure("open the filesystem root")
        }
        defer { Darwin.close(descriptor) }
        try validateRootOwnedDirectory(
            descriptor,
            exactPermissions: nil,
            permitsRestrictiveACL: true
        )

        for component in ["Library", "Application Support", "PXE Studio"] {
            let next = Darwin.openat(
                descriptor,
                component,
                O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
            )
            guard next >= 0 else {
                throw posixFailure("open the fixed runner ancestor \(component)")
            }
            do {
                try validateRootOwnedDirectory(
                    next,
                    exactPermissions: nil,
                    permitsRestrictiveACL: true
                )
            } catch {
                Darwin.close(next)
                throw error
            }
            Darwin.close(descriptor)
            descriptor = next
        }

        let leaf = "Runner"
        let created: Bool
        if Darwin.mkdirat(descriptor, leaf, mode_t(0o700)) == 0 {
            created = true
        } else if errno == EEXIST {
            created = false
        } else {
            throw posixFailure("create the fixed runner state root")
        }
        let stateDescriptor = Darwin.openat(
            descriptor,
            leaf,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard stateDescriptor >= 0 else {
            throw posixFailure("open the fixed runner state root")
        }
        do {
            if created {
                guard fchown(stateDescriptor, 0, 0) == 0 else {
                    throw posixFailure(
                        "adopt the fixed runner state root",
                        code: errno
                    )
                }
                guard fchmod(stateDescriptor, mode_t(0o700)) == 0 else {
                    throw posixFailure(
                        "seal the fixed runner state root",
                        code: errno
                    )
                }
                try RunnerSecureFilesystem.stripExtendedACL(
                    stateDescriptor,
                    role: "fixed runner state root"
                )
                guard fsync(stateDescriptor) == 0,
                      fsync(descriptor) == 0 else {
                    throw posixFailure(
                        "persist the fixed runner state root",
                        code: errno
                    )
                }
            }
            try validateRootOwnedDirectory(
                stateDescriptor,
                exactPermissions: mode_t(0o700),
                permitsRestrictiveACL: false
            )
        } catch {
            Darwin.close(stateDescriptor)
            if created {
                _ = Darwin.unlinkat(descriptor, leaf, AT_REMOVEDIR)
                _ = fsync(descriptor)
            }
            throw error
        }
        Darwin.close(stateDescriptor)
        return stateRoot
    }

    private static func validateRootOwnedDirectory(
        _ descriptor: Int32,
        exactPermissions: mode_t?,
        permitsRestrictiveACL: Bool
    ) throws {
        var metadata = stat()
        let validPermissions: Bool
        guard fstat(descriptor, &metadata) == 0 else {
            throw posixFailure("inspect a fixed runner directory")
        }
        let permissions = metadata.st_mode & mode_t(0o7777)
        if let exactPermissions {
            validPermissions = permissions == exactPermissions
        } else {
            validPermissions = permissions & mode_t(0o022) == 0
        }
        guard metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == 0,
              metadata.st_nlink >= 1,
              validPermissions else {
            throw ServiceError.invalidConfiguration(
                "A fixed runner state component has unsafe ownership or permissions."
            )
        }
        if permitsRestrictiveACL {
            try RunnerSecureFilesystem.validateRestrictiveExtendedACL(
                descriptor,
                role: "fixed runner state ancestor"
            )
        } else {
            try RunnerSecureFilesystem.validateNoExtendedACL(
                descriptor,
                role: "fixed runner state leaf"
            )
        }
    }

    private static func posixFailure(
        _ operation: String,
        code: Int32 = errno
    ) -> ServiceError {
        ServiceError.invalidConfiguration(
            "Could not \(operation): \(String(cString: strerror(code)))."
        )
    }
}

/// The complete privileged data-plane runner boundary. The app owns the
/// control plane in-process; the daemon serves ONLY these kinds and rejects
/// every other ordinary or file-handle request with `runnerOnlyResponse`.
/// The runner additionally owns the one-shot data-root migration, which needs
/// privileged read access to the legacy root-owned data root.
public enum RunnerSurface {
    private struct PasswordRecord {
        let userName: String
        let userIdentifier: UInt32
        let primaryGroupIdentifier: UInt32
        let homeDirectory: URL
    }

    private struct GroupRecord {
        let groupName: String
        let groupIdentifier: UInt32
    }

    public static let explicitLaunchArgument = "--runner-only"

    public static let supportedKinds: Set<DaemonXPCRequestKind> = [
        .start,
        .stop,
        .heartbeat,
        .snapshot,
        .localTestClientBridgeCapabilities,
        .prepareLocalTestClientBridge,
        .registerLocalTestClientBridge,
        .revokeLocalTestClientBridge,
        .localTestClientBridgeStatus,
        .launchTestClient,
        .stopTestClient,
        .testClientStatus,
        .migrateDataRoot,
        .installMiniTFTPPayload,
        .clearMiniTFTPPayload,
        .prepareWindowsSMBSession,
        .completeWindowsSMBSession,
        .revokeWindowsSMBSession,
    ]

    public static let supportedReadOnlyFileHandleKinds: Set<DaemonXPCRequestKind> = []

    /// SMAppService launches the embedded daemon without arguments, while the
    /// local installer spells out the runner-only mode. Both forms bind to the
    /// same restricted surface; duplicate, malformed, or extra arguments do
    /// not start an XPC listener.
    public static func acceptsXPCLaunch(arguments: [String]) -> Bool {
        arguments.isEmpty || arguments == [explicitLaunchArgument]
    }

    public static func supports(_ kind: DaemonXPCRequestKind) -> Bool {
        supportedKinds.contains(kind)
    }

    /// Admits a request only when both its kind and its payload belong to the
    /// privileged runner. In particular, `.start` is not general start
    /// authority: it is the exact proxy-DHCP-only child owned by the signed
    /// app connection and dropped to that connection's canonical local user.
    public static func admits(
        _ request: DaemonXPCRequest,
        client: DaemonXPCClientIdentity
    ) -> Bool {
        guard supports(request.kind) else { return false }
        return admits(
            request,
            client: client,
            resolvedClientContext: requiresResolvedClientContext(request.payload)
                ? resolveClientContext(
                    userIdentifier: client.effectiveUserIdentifier
                )
                : nil
        )
    }

    /// Pure admission seam used by contract tests. The production overload
    /// supplies `resolvedClientContext` from the helper's passwd/group lookup;
    /// callers never get to nominate this authority through the payload.
    static func admits(
        _ request: DaemonXPCRequest,
        client: DaemonXPCClientIdentity,
        resolvedClientContext: RunnerClientContext?
    ) -> Bool {
        guard supports(request.kind) else { return false }
        switch request.payload {
        case .start(let payload):
            guard client.effectiveUserIdentifier > 0,
                  payload.proxyModeOnly,
                  payload.qualificationCapture == nil,
                  !payload.proxyDHCPHostedByRunner,
                  let requestedAccount = payload.hostsProxyDHCPForUserAccount,
                  let resolvedClientContext,
                  resolvedClientContext.userIdentifier == client.effectiveUserIdentifier,
                  requestedAccount == resolvedClientContext.account else {
                return false
            }
            return true
        case .migrateDataRoot(let payload):
            guard let resolvedClientContext,
                  client.effectiveUserIdentifier > 0,
                  resolvedClientContext.userIdentifier == client.effectiveUserIdentifier,
                  payload.targetUserIdentifier == client.effectiveUserIdentifier,
                  payload.targetRoot.standardizedFileURL
                    == resolvedClientContext.dataRoot else {
                return false
            }
            return true
        case .installMiniTFTPPayload(let payload):
            guard let resolvedClientContext,
                  client.effectiveUserIdentifier > 0,
                  resolvedClientContext.userIdentifier == client.effectiveUserIdentifier,
                  payload.payloadRoot.standardizedFileURL
                    == resolvedClientContext.miniTFTPPayloadRoot else {
                return false
            }
            return true
        case .localTestClientBridgeCapabilities, .prepareLocalTestClientBridge,
             .registerLocalTestClientBridge, .revokeLocalTestClientBridge, .localTestClientBridgeStatus:
            guard let resolvedClientContext, client.effectiveUserIdentifier > 0,
                  resolvedClientContext.userIdentifier == client.effectiveUserIdentifier else { return false }
            return true
        case .stopTestClient(let payload):
            // The reviewed generic client-only launcher does not exist. The
            // stopped projection has no evidence root, and a caller path is
            // never privileged file-read authority.
            return payload.evidenceRoot == nil
        case .testClientStatus(let payload):
            return payload.evidenceRoot == nil
        default:
            return true
        }
    }

    static func resolveClientContext(
        userIdentifier: UInt32
    ) -> RunnerClientContext? {
        guard userIdentifier > 0,
              let password = passwordRecord(userIdentifier: userIdentifier),
              password.userIdentifier == userIdentifier else {
            return nil
        }
        guard password.primaryGroupIdentifier > 0,
              password.homeDirectory.path.hasPrefix("/Users/"),
              password.homeDirectory.path != "/Users",
              let group = groupRecord(
                  groupIdentifier: password.primaryGroupIdentifier
              ) else {
            return nil
        }

        // Round-trip both names to their numeric identities. This prevents a
        // renamed or ambiguous account record from expanding the signed XPC
        // client's runner authority.
        guard let canonicalPassword = passwordRecord(userName: password.userName),
              canonicalPassword.userIdentifier == userIdentifier,
              canonicalPassword.primaryGroupIdentifier
                == password.primaryGroupIdentifier,
              canonicalPassword.homeDirectory == password.homeDirectory,
              let canonicalGroup = groupRecord(groupName: group.groupName),
              canonicalGroup.groupIdentifier
                == password.primaryGroupIdentifier else {
            return nil
        }
        return RunnerClientContext(
            userIdentifier: userIdentifier,
            primaryGroupIdentifier: password.primaryGroupIdentifier,
            account: DaemonUserAccount(
                userName: password.userName,
                groupName: group.groupName
            ),
            homeDirectory: password.homeDirectory
        )
    }

    /// Public narrow projection for executable-module integrations that need
    /// the canonical authenticated user's managed root without exposing the
    /// passwd/group record or accepting a caller-supplied path.
    public static func canonicalDataRoot(
        forAuthenticatedUserIdentifier userIdentifier: UInt32
    ) -> URL? {
        resolveClientContext(userIdentifier: userIdentifier)?.dataRoot
    }

    private static func passwordRecord(
        userIdentifier: UInt32
    ) -> PasswordRecord? {
        passwordRecord { record, buffer, result in
            getpwuid_r(
                uid_t(userIdentifier),
                &record,
                buffer.baseAddress!,
                buffer.count,
                &result
            )
        }
    }

    private static func passwordRecord(userName: String) -> PasswordRecord? {
        passwordRecord { record, buffer, result in
            userName.withCString { name in
                getpwnam_r(
                    name,
                    &record,
                    buffer.baseAddress!,
                    buffer.count,
                    &result
                )
            }
        }
    }

    private static func passwordRecord(
        lookup: (
            inout passwd,
            UnsafeMutableBufferPointer<CChar>,
            inout UnsafeMutablePointer<passwd>?
        ) -> Int32
    ) -> PasswordRecord? {
        var capacity = max(16_384, Int(sysconf(_SC_GETPW_R_SIZE_MAX)))
        if capacity > 1_048_576 { capacity = 1_048_576 }
        while capacity <= 1_048_576 {
            var record = passwd()
            var result: UnsafeMutablePointer<passwd>?
            var buffer = [CChar](repeating: 0, count: capacity)
            let status = buffer.withUnsafeMutableBufferPointer {
                lookup(&record, $0, &result)
            }
            if status == ERANGE {
                capacity *= 2
                continue
            }
            guard status == 0,
                  result != nil,
                  let name = record.pw_name,
                  let home = record.pw_dir else {
                return nil
            }
            return PasswordRecord(
                userName: String(cString: name),
                userIdentifier: UInt32(record.pw_uid),
                primaryGroupIdentifier: UInt32(record.pw_gid),
                homeDirectory: URL(
                    fileURLWithPath: String(cString: home),
                    isDirectory: true
                ).standardizedFileURL
            )
        }
        return nil
    }

    private static func groupRecord(
        groupIdentifier: UInt32
    ) -> GroupRecord? {
        groupRecord { record, buffer, result in
            getgrgid_r(
                gid_t(groupIdentifier),
                &record,
                buffer.baseAddress!,
                buffer.count,
                &result
            )
        }
    }

    private static func groupRecord(groupName: String) -> GroupRecord? {
        groupRecord { record, buffer, result in
            groupName.withCString { name in
                getgrnam_r(
                    name,
                    &record,
                    buffer.baseAddress!,
                    buffer.count,
                    &result
                )
            }
        }
    }

    private static func groupRecord(
        lookup: (
            inout group,
            UnsafeMutableBufferPointer<CChar>,
            inout UnsafeMutablePointer<group>?
        ) -> Int32
    ) -> GroupRecord? {
        var capacity = max(16_384, Int(sysconf(_SC_GETGR_R_SIZE_MAX)))
        if capacity > 1_048_576 { capacity = 1_048_576 }
        while capacity <= 1_048_576 {
            var record = group()
            var result: UnsafeMutablePointer<group>?
            var buffer = [CChar](repeating: 0, count: capacity)
            let status = buffer.withUnsafeMutableBufferPointer {
                lookup(&record, $0, &result)
            }
            if status == ERANGE {
                capacity *= 2
                continue
            }
            guard status == 0,
                  result != nil,
                  let name = record.gr_name else {
                return nil
            }
            return GroupRecord(
                groupName: String(cString: name),
                groupIdentifier: UInt32(record.gr_gid)
            )
        }
        return nil
    }

    private static func requiresResolvedClientContext(
        _ payload: DaemonXPCRequestPayload
    ) -> Bool {
        switch payload {
        case .start, .migrateDataRoot, .installMiniTFTPPayload,
             .localTestClientBridgeCapabilities, .prepareLocalTestClientBridge,
             .registerLocalTestClientBridge, .revokeLocalTestClientBridge, .localTestClientBridgeStatus:
            true
        default:
            false
        }
    }

    /// File descriptors are consumed by the in-process control plane. No
    /// privileged runner request is admitted through an XPC file-handle lane.
    public static func supportsReadOnlyFileHandleRoute(
        _ kind: DaemonXPCRequestKind
    ) -> Bool {
        supportedReadOnlyFileHandleKinds.contains(kind)
    }

    public static func runnerOnlyResponse(
        for request: DaemonXPCRequest
    ) -> DaemonXPCResponse {
        .failure(for: request, error: PXECore.ServiceErrorDTO(
            code: "runnerOnly",
            message: "This request kind is not served by the privileged runner (in-app carve-out)."
        ))
    }
}
