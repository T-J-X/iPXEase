import Foundation
import NetFS
import OpenDirectory
import PXECore
import Security

public enum WindowsSMBProtocolFamily: String, Codable, Equatable, Sendable {
    case smb2Or3
}

/// The non-negotiable policy a provider must satisfy before a Windows Setup
/// source can be published. Keeping this in the request prevents a provider
/// from silently weakening the lane to guest SMB or a writable share.
public struct WindowsSMBSessionRequirements: Codable, Equatable, Sendable {
    public static let required: WindowsSMBSessionRequirements = try! WindowsSMBSessionRequirements()
    public let protocolFamily: WindowsSMBProtocolFamily
    public let readOnly: Bool
    public let guestAccess: Bool
    public let perSessionACL: Bool
    public let oneTimeCredential: Bool
    public let signingRequired: Bool
    public let encryptionRequired: Bool

    public init(
        protocolFamily: WindowsSMBProtocolFamily = .smb2Or3,
        readOnly: Bool = true,
        guestAccess: Bool = false,
        perSessionACL: Bool = true,
        oneTimeCredential: Bool = true,
        signingRequired: Bool = true,
        encryptionRequired: Bool = true
    ) throws {
        guard protocolFamily == .smb2Or3,
              readOnly,
              !guestAccess,
              perSessionACL,
              oneTimeCredential,
              signingRequired,
              encryptionRequired else {
            throw ServiceError.invalidConfiguration(
                "Windows Setup sources require SMB2/3, read-only access, guest access disabled, a per-session ACL, a one-time credential, signing, and encryption."
            )
        }
        self.protocolFamily = protocolFamily
        self.readOnly = readOnly
        self.guestAccess = guestAccess
        self.perSessionACL = perSessionACL
        self.oneTimeCredential = oneTimeCredential
        self.signingRequired = signingRequired
        self.encryptionRequired = encryptionRequired
        try validate()
    }

    public func validate() throws {
        guard protocolFamily == .smb2Or3,
              readOnly,
              !guestAccess,
              perSessionACL,
              oneTimeCredential,
              signingRequired,
              encryptionRequired else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            protocolFamily: container.decode(WindowsSMBProtocolFamily.self, forKey: .protocolFamily),
            readOnly: container.decode(Bool.self, forKey: .readOnly),
            guestAccess: container.decode(Bool.self, forKey: .guestAccess),
            perSessionACL: container.decode(Bool.self, forKey: .perSessionACL),
            oneTimeCredential: container.decode(Bool.self, forKey: .oneTimeCredential),
            signingRequired: container.decode(Bool.self, forKey: .signingRequired),
            encryptionRequired: container.decode(Bool.self, forKey: .encryptionRequired)
        )
    }

    private enum CodingKeys: String, CodingKey {
        case protocolFamily, readOnly, guestAccess, perSessionACL, oneTimeCredential
        case signingRequired, encryptionRequired
    }
}

public struct WindowsSMBSessionAdmissionRequest: Equatable, Sendable {
    public let sessionID: UUID
    public let shareName: String
    public let serverAddress: PXECore.IPv4Address
    public let clientBinding: String
    public let expiresAt: Date
    public let requirements: WindowsSMBSessionRequirements

    public init(
        sessionID: UUID,
        shareName: String,
        serverAddress: PXECore.IPv4Address,
        clientBinding: String,
        expiresAt: Date,
        requirements: WindowsSMBSessionRequirements = .required
    ) throws {
        guard sessionID != PXECoreContractIdentifiers.zeroUUID,
              shareName.hasPrefix("PXEStudio-"),
              clientBinding.utf8.count > 0,
              clientBinding.utf8.count <= 128,
              clientBinding.unicodeScalars.allSatisfy(Self.isSafeToken(_:)),
              expiresAt > Date(timeIntervalSince1970: 0) else {
            throw ServiceError.invalidConfiguration("The Windows SMB session admission request is missing a valid client binding or lifetime.")
        }
        self.sessionID = sessionID
        self.shareName = shareName
        self.serverAddress = serverAddress
        self.clientBinding = clientBinding
        self.expiresAt = expiresAt
        self.requirements = requirements
        try requirements.validate()
    }

    private static func isSafeToken(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x2D, 0x2E, 0x5F,
             0x30...0x39,
             0x41...0x5A,
             0x61...0x7A:
            return true
        default:
            return false
        }
    }
}

public enum WindowsSMBSessionAdmissionFailure: Error, Equatable, Sendable, LocalizedError {
    case providerUnavailable
    case clientConflict
    case requirementsRejected
    case cleanupIncomplete

    public var errorDescription: String? {
        switch self {
        case .providerUnavailable:
            return "Windows Setup is unavailable because PXEase has no qualified SMB2/3 credential and ACL provider. Ask the user to qualify the Windows worker before starting this profile."
        case .clientConflict:
            return "This Windows Setup session conflicts with another client or active session. Stop the conflicting session, confirm the intended client, and retry; no source was published."
        case .requirementsRejected:
            return "The Windows Setup provider rejected the required read-only, guest-disabled, per-session SMB policy. Review the worker configuration; PXEase will not fall back to guest SMB."
        case .cleanupIncomplete:
            return "Windows Setup session cleanup is incomplete. PXEase kept the session fail-closed and will retry cleanup before publishing it again."
        }
    }
}

/// Non-secret proof that a Windows installer source was admitted for one
/// bounded client session. The credential itself is deliberately owned by the
/// provider and is never represented in this value, a boot asset, or a log.
public struct WindowsSMBSessionAdmission: Codable, Equatable, Sendable {
    public let sessionID: UUID
    public let shareName: String
    public let principal: String
    public let clientBinding: String
    public let credentialReference: UUID
    public let expiresAt: Date
    public let requirements: WindowsSMBSessionRequirements

    public init(
        sessionID: UUID,
        shareName: String,
        principal: String,
        clientBinding: String,
        credentialReference: UUID,
        expiresAt: Date,
        requirements: WindowsSMBSessionRequirements = .required
    ) throws {
        guard sessionID != PXECoreContractIdentifiers.zeroUUID,
              Self.isSafeShareName(shareName),
              credentialReference != PXECoreContractIdentifiers.zeroUUID,
              Self.isSafeToken(principal),
              Self.isSafeToken(clientBinding),
              expiresAt > Date(timeIntervalSince1970: 0) else {
            throw ServiceError.invalidConfiguration("The Windows SMB session admission metadata is invalid.")
        }
        self.sessionID = sessionID
        self.shareName = shareName
        self.principal = principal
        self.clientBinding = clientBinding
        self.credentialReference = credentialReference
        self.expiresAt = expiresAt
        self.requirements = requirements
        try requirements.validate()
    }

    public func validate() throws {
        guard sessionID != PXECoreContractIdentifiers.zeroUUID,
              Self.isSafeShareName(shareName),
              credentialReference != PXECoreContractIdentifiers.zeroUUID,
              Self.isSafeToken(principal),
              Self.isSafeToken(clientBinding),
              expiresAt > Date(timeIntervalSince1970: 0) else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        try requirements.validate()
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            sessionID: container.decode(UUID.self, forKey: .sessionID),
            shareName: container.decode(String.self, forKey: .shareName),
            principal: container.decode(String.self, forKey: .principal),
            clientBinding: container.decode(String.self, forKey: .clientBinding),
            credentialReference: container.decode(UUID.self, forKey: .credentialReference),
            expiresAt: container.decode(Date.self, forKey: .expiresAt),
            requirements: container.decode(WindowsSMBSessionRequirements.self, forKey: .requirements)
        )
    }

    private enum CodingKeys: String, CodingKey {
        case sessionID, shareName, principal, clientBinding, credentialReference, expiresAt, requirements
    }

    private static func isSafeToken(_ value: String) -> Bool {
        let length = value.utf8.count
        return (1...128).contains(length)
            && value.unicodeScalars.allSatisfy { scalar in
                switch scalar.value {
                case 0x2D, 0x2E, 0x5F,
                     0x30...0x39,
                     0x41...0x5A,
                     0x61...0x7A:
                    return true
                default:
                    return false
                }
            }
    }

    private static func isSafeShareName(_ value: String) -> Bool {
        guard value.hasPrefix("PXEStudio-"),
              value.utf8.count == "PXEStudio-".utf8.count + 32 else {
            return false
        }
        return value.dropFirst("PXEStudio-".count).allSatisfy {
            $0.isHexDigit && !$0.isUppercase
        }
    }
}

/// A provider owns the platform-specific credential and ACL lifecycle. It may
/// use a Windows worker, a pre-provisioned host account, or another explicitly
/// qualified mechanism, but it must never return the credential material to
/// the publication layer.
public protocol WindowsSMBSessionAdmissionProviding: Sendable {
    /// The manager imposes a bounded admission wait. Providers must honor
    /// cancellation and return promptly so a timed-out transaction cannot
    /// outlive its reserved mount/share state.
    func admit(_ request: WindowsSMBSessionAdmissionRequest) async throws -> WindowsSMBSessionAdmission

    func revoke(_ admission: WindowsSMBSessionAdmission) async throws

    /// Reconcile a non-secret durable admission after daemon death. A
    /// qualified provider must make this idempotently revoke any matching
    /// credential/ACL, including when the worker itself restarted.
    func reconcileAndRevoke(_ admission: WindowsSMBSessionAdmission) async throws
}

/// Privileged providers need the exact read-only mount behind the opaque
/// share name. Keeping this as an optional refinement preserves the pure
/// admission contract for external providers while preventing path data from
/// entering the durable non-secret admission proof.
public protocol WindowsSMBSourceSessionAdmissionProviding: WindowsSMBSessionAdmissionProviding {
    func admit(
        _ request: WindowsSMBSessionAdmissionRequest,
        sourceDirectory: URL
    ) async throws -> WindowsSMBSessionAdmission
}

/// Optional second phase for a provider that can prove the newly activated
/// share is reachable with the admitted credential.  Admission is deliberately
/// completed before share activation; this hook closes that ordering gap
/// without returning the secret to the publication layer.
public protocol WindowsSMBSessionAdmissionVerifying: Sendable {
    func verifyActiveShare(_ admission: WindowsSMBSessionAdmission) async throws
}

/// Safe default until a real, target-compatible one-time credential and ACL
/// provider has been qualified. Keeping this explicit prevents a caller from
/// accidentally turning a local share primitive into a Windows capability.
public struct UnavailableWindowsSMBSessionAdmissionProvider: WindowsSMBSessionAdmissionProviding {
    public init() {}

    public func admit(_ request: WindowsSMBSessionAdmissionRequest) async throws -> WindowsSMBSessionAdmission {
        _ = request
        throw WindowsSMBSessionAdmissionFailure.providerUnavailable
    }

    public func revoke(_ admission: WindowsSMBSessionAdmission) async throws {
        _ = admission
    }

    public func reconcileAndRevoke(_ admission: WindowsSMBSessionAdmission) async throws {
        _ = admission
        throw WindowsSMBSessionAdmissionFailure.providerUnavailable
    }
}

/// A root-helper-owned macOS SMB provider for the local qualification lane.
///
/// Each admission creates a role account whose name is derived from the
/// opaque share identity and whose random password exists only in this helper
/// process.  `sharing` keeps the share guest-disabled, encrypted, and
/// read-only; the provider proves the authenticated path with a fresh SMB
/// mount before publication is allowed.  The password never enters an
/// admission record, boot asset, log, or evidence file.
public actor MacOSLocalWindowsSMBSessionAdmissionProvider:
    WindowsSMBSessionAdmissionProviding,
    WindowsSMBSessionAdmissionVerifying,
    WindowsSMBSessionCredentialHandoffProviding,
    Sendable {
    private let runner: any CommandRunning
    private let credentials: WindowsSMBCredentialVault
    private let brokerConfiguration: WindowsSMBCredentialBrokerConfiguration?
    private var broker: WindowsSMBCredentialBroker?

    private static let chmod = URL(fileURLWithPath: "/bin/chmod")
    private static let ls = URL(fileURLWithPath: "/bin/ls")

    public init(runner: any CommandRunning = FoundationCommandRunner()) {
        self.runner = runner
        self.credentials = WindowsSMBCredentialVault()
        self.brokerConfiguration = nil
    }

    public init(
        configuration: WindowsSMBCredentialBrokerConfiguration,
        runner: any CommandRunning = FoundationCommandRunner()
    ) {
        self.runner = runner
        self.credentials = WindowsSMBCredentialVault()
        self.brokerConfiguration = configuration
    }

    public func admit(_ request: WindowsSMBSessionAdmissionRequest) async throws -> WindowsSMBSessionAdmission {
        guard geteuid() == 0 else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        try request.requirements.validate()

        let principal = Self.principal(for: request.shareName)
        let password = try Self.randomPassword()
        let credentialReference = UUID()
        guard let brokerConfiguration,
              brokerConfiguration.expectedClientBinding == request.clientBinding,
              request.expiresAt > Date() else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        let record = WindowsSMBCredentialVault.Record(
            principal: principal,
            password: password,
            serverAddress: request.serverAddress.rawValue,
            shareName: request.shareName,
            clientBinding: request.clientBinding,
            expiresAt: request.expiresAt,
            token: nil,
            claimedClientPublicKey: nil
        )

        do {
            try createAccount(principal: principal, password: password)
            try await installSessionACL(principal: principal, at: brokerConfiguration.aclRoot)
            await credentials.insert(record, for: request.sessionID)
            return try WindowsSMBSessionAdmission(
                sessionID: request.sessionID,
                shareName: request.shareName,
                principal: principal,
                clientBinding: request.clientBinding,
                credentialReference: credentialReference,
                expiresAt: request.expiresAt,
                requirements: request.requirements
            )
        } catch {
            try? await removeSessionACL(principal: principal, at: brokerConfiguration.aclRoot)
            try? deleteAccount(principal: principal)
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
    }

    public func revoke(_ admission: WindowsSMBSessionAdmission) async throws {
        guard Self.isProviderPrincipal(admission.principal) else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        _ = await credentials.remove(for: admission.sessionID)
        if let brokerConfiguration {
            try await removeSessionACL(principal: admission.principal, at: brokerConfiguration.aclRoot)
        }
        try deleteAccount(principal: admission.principal)
        if await credentials.isEmpty(), let broker {
            await broker.stop()
            self.broker = nil
        }
    }

    public func reconcileAndRevoke(_ admission: WindowsSMBSessionAdmission) async throws {
        guard Self.isProviderPrincipal(admission.principal) else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        _ = await credentials.remove(for: admission.sessionID)
        if let brokerConfiguration {
            try? await removeSessionACL(principal: admission.principal, at: brokerConfiguration.aclRoot)
        }
        try deleteAccount(principal: admission.principal)
        if let broker {
            await broker.stop()
            self.broker = nil
        }
    }

    public func verifyActiveShare(_ admission: WindowsSMBSessionAdmission) async throws {
        guard let record = await credentials.record(for: admission.sessionID),
              record.principal == admission.principal,
              record.shareName == admission.shareName else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }

        let mountPoint = URL(fileURLWithPath: "/private/var/run/PXEase/WindowsSMB-Verify", isDirectory: true)
            .appendingPathComponent(admission.sessionID.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: mountPoint,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        var mounted = false
        var failure: Error?
        do {
            guard let endpoint = URL(string: "smb://\(record.serverAddress)/\(record.shareName)") else {
                throw WindowsSMBSessionAdmissionFailure.providerUnavailable
            }
            let openOptions = NSMutableDictionary(dictionary: [
                kNAUIOptionKey as String: kNAUIOptionNoUI,
                kNetFSAllowLoopbackKey as String: true,
                kNetFSUseGuestKey as String: false,
            ])
            let mountOptions = NSMutableDictionary(dictionary: [
                kNetFSMountFlagsKey as String: NSNumber(value: UInt32(MNT_RDONLY | MNT_DONTBROWSE)),
                kNetFSMountAtMountDirKey as String: true,
                kNetFSSoftMountKey as String: true,
            ])
            var mountedPaths: Unmanaged<CFArray>?
            let status = NetFSMountURLSync(
                endpoint as CFURL,
                mountPoint as CFURL,
                record.principal as CFString,
                record.password as CFString,
                openOptions,
                mountOptions,
                &mountedPaths
            )
            mountedPaths?.release()
            guard status == 0 else {
                throw WindowsSMBSessionAdmissionFailure.providerUnavailable
            }
            mounted = true

            let bootBCD = mountPoint.appendingPathComponent("boot/bcd")
            let handle = try FileHandle(forReadingFrom: bootBCD)
            let firstByte = try handle.read(upToCount: 1)
            try handle.close()
            guard firstByte?.isEmpty == false else {
                throw WindowsSMBSessionAdmissionFailure.providerUnavailable
            }

            let writeProbe = mountPoint.appendingPathComponent(".pxease-read-only-probe")
            guard !FileManager.default.createFile(atPath: writeProbe.path, contents: Data([0])) else {
                try? FileManager.default.removeItem(at: writeProbe)
                throw WindowsSMBSessionAdmissionFailure.requirementsRejected
            }
        } catch {
            failure = error
        }

        if mounted {
            if unmount(mountPoint.path, 0) != 0, failure == nil {
                failure = WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
        }
        try? FileManager.default.removeItem(at: mountPoint)
        if let failure {
            throw (failure as? WindowsSMBSessionAdmissionFailure)
                ?? WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
    }

    public func createCredentialHandoff(
        for admission: WindowsSMBSessionAdmission
    ) async throws -> WindowsSMBCredentialHandoff {
        guard let brokerConfiguration,
              admission.clientBinding == brokerConfiguration.expectedClientBinding,
              await credentials.record(for: admission.sessionID) != nil else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        let issued = try await credentials.issueToken(for: admission.sessionID)
        if broker == nil {
            let candidate = WindowsSMBCredentialBroker(
                address: brokerConfiguration.address,
                port: brokerConfiguration.port,
                vault: credentials,
                runner: runner
            )
            try await candidate.start()
            broker = candidate
        }
        return try WindowsSMBCredentialHandoff(
            sessionID: admission.sessionID,
            brokerAddress: brokerConfiguration.address,
            brokerPort: brokerConfiguration.port,
            oneTimeToken: issued.token,
            tokenFingerprint: issued.fingerprint,
            bootstrapExecutable: brokerConfiguration.bootstrapExecutable,
            bootstrapSHA256: brokerConfiguration.bootstrapSHA256
        )
    }

    private func createAccount(principal: String, password: String) throws {
        let uid = try nextRoleAccountUID()
        let node = try ODNode(session: ODSession.default(), name: "/Local/Default")
        if (try? node.record(
            withRecordType: kODRecordTypeUsers,
            name: principal,
            attributes: kODAttributeTypeAllAttributes
        )) != nil {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        let attributes: [AnyHashable: Any] = [
            kODAttributeTypeUniqueID: String(uid),
            kODAttributeTypePrimaryGroupID: "20",
            kODAttributeTypeNFSHomeDirectory: "/var/empty",
            kODAttributeTypeUserShell: "/usr/bin/false",
            kODAttributeTypeFullName: "PXEase SMB Session",
            "dsAttrTypeNative:IsHidden": "1",
        ]
        let record = try node.createRecord(
            withRecordType: kODRecordTypeUsers,
            name: principal,
            attributes: attributes
        )
        do {
            try record.changePassword(nil, toPassword: password)
        } catch {
            try? record.delete()
            throw error
        }
    }

    private func nextRoleAccountUID() throws -> Int {
        guard let uid = (450...499).first(where: { getpwuid(uid_t($0)) == nil }) else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        return uid
    }

    private func deleteAccount(principal: String) throws {
        guard Self.isProviderPrincipal(principal) else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        let node = try ODNode(session: ODSession.default(), name: "/Local/Default")
        guard let record = try? node.record(
            withRecordType: kODRecordTypeUsers,
            name: principal,
            attributes: kODAttributeTypeAllAttributes
        ) else { return }
        try record.delete()
    }

    private func installSessionACL(principal: String, at root: URL) async throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        let acl = "\(principal) allow list,search,readattr,readextattr,readsecurity"
        let result = try await runner.run(
            executable: Self.chmod,
            arguments: ["+a", acl, root.path],
            timeout: .seconds(5)
        )
        guard result.status == 0 else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        let proof = try await runner.run(
            executable: Self.ls,
            arguments: ["-lde", root.path],
            timeout: .seconds(5)
        )
        guard proof.status == 0,
              proof.outputString.contains(principal),
              proof.outputString.contains("allow") else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
    }

    private func removeSessionACL(principal: String, at root: URL) async throws {
        guard FileManager.default.fileExists(atPath: root.path) else { return }
        let acl = "\(principal) allow list,search,readattr,readextattr,readsecurity"
        let result = try await runner.run(
            executable: Self.chmod,
            arguments: ["-a", acl, root.path],
            timeout: .seconds(5)
        )
        guard result.status == 0 else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
    }

    private static func principal(for shareName: String) -> String {
        let suffix = shareName.dropFirst("PXEStudio-".count)
        return "_pxesmb" + suffix.prefix(24)
    }

    private static func isProviderPrincipal(_ principal: String) -> Bool {
        principal.hasPrefix("_pxesmb")
            && principal.utf8.count == 31
            && principal.dropFirst("_pxesmb".count).allSatisfy { $0.isHexDigit && !$0.isUppercase }
    }

    private static func randomPassword() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}

public struct LocalWindowsSMBSessionAdmissionProvider: WindowsSMBSessionAdmissionProviding {
    public init() {}

    public func admit(_ request: WindowsSMBSessionAdmissionRequest) async throws -> WindowsSMBSessionAdmission {
        try WindowsSMBSessionAdmission(
            sessionID: request.sessionID,
            shareName: request.shareName,
            principal: "guest",
            clientBinding: request.clientBinding,
            credentialReference: UUID(),
            expiresAt: request.expiresAt
        )
    }

    public func revoke(_ admission: WindowsSMBSessionAdmission) async throws {}

    public func reconcileAndRevoke(_ admission: WindowsSMBSessionAdmission) async throws {}
}
