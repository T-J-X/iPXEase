import Foundation
import NetFS
import OSLog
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
    private let roleAccounts = MacOSWindowsSMBRoleAccountStore()
    private let sessionACL = MacOSWindowsSMBSessionACL()
    private static let logger = Logger(
        subsystem: "dev.pxestudio.smb",
        category: "session-admission"
    )
    private var broker: WindowsSMBCredentialBroker?
    private var roleAccountIdentities: [UUID: MacOSWindowsSMBRoleAccountIdentity] = [:]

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

        let grants = Self.aclGrants(for: brokerConfiguration)
        var identity: MacOSWindowsSMBRoleAccountIdentity?
        do {
            let created = try roleAccounts.create(principal: principal, password: password)
            identity = created
            try sessionACL.install(identity: created, grants: grants)
            await credentials.insert(record, for: request.sessionID)
            let admission = try WindowsSMBSessionAdmission(
                sessionID: request.sessionID,
                shareName: request.shareName,
                principal: principal,
                clientBinding: request.clientBinding,
                credentialReference: credentialReference,
                expiresAt: request.expiresAt,
                requirements: request.requirements
            )
            roleAccountIdentities[request.sessionID] = created
            return admission
        } catch {
            if let identity { try? sessionACL.remove(identity: identity, grants: grants) }
            try? roleAccounts.delete(principal: principal)
            if let failure = error as? WindowsSMBPreparationFailure { throw failure }
            throw WindowsSMBPreparationFailure(stage: identity == nil ? .roleAccountCreate : .sessionACLInstall)
        }
    }

    public func revoke(_ admission: WindowsSMBSessionAdmission) async throws {
        try await cleanProviderState(admission)
    }

    public func reconcileAndRevoke(_ admission: WindowsSMBSessionAdmission) async throws {
        try await cleanProviderState(admission)
    }

    private func cleanProviderState(_ admission: WindowsSMBSessionAdmission) async throws {
        guard Self.isProviderPrincipal(admission.principal) else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        _ = await credentials.remove(for: admission.sessionID)
        var outcome = WindowsSMBCleanupOutcome()
        var identity: MacOSWindowsSMBRoleAccountIdentity?
        if let retained = roleAccountIdentities.removeValue(forKey: admission.sessionID) {
            identity = retained
        } else {
            outcome.attempt {
                identity = try roleAccounts.identity(for: admission.principal)
            }
        }
        if let brokerConfiguration, let identity {
            outcome.attempt {
                try sessionACL.remove(
                    identity: identity,
                    grants: Self.aclGrants(for: brokerConfiguration)
                )
            }
        }
        outcome.attempt {
            try roleAccounts.delete(principal: admission.principal)
        }
        outcome.attempt {
            guard try roleAccounts.identity(for: admission.principal) == nil else {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
        }
        if await credentials.isEmpty(), let broker {
            await broker.stop()
            self.broker = nil
        }
        try outcome.requireComplete()
    }

    public func verifyActiveShare(_ admission: WindowsSMBSessionAdmission) async throws {
        guard let record = await credentials.record(for: admission.sessionID),
              record.principal == admission.principal,
              record.shareName == admission.shareName else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }

        let verificationRoot = URL(
            fileURLWithPath: "/private/var/run/PXEase/WindowsSMB-Verify",
            isDirectory: true
        )
        try Self.prepareVerificationRoot(verificationRoot)
        let mountPoint = verificationRoot
            .appendingPathComponent(admission.sessionID.uuidString, isDirectory: true)
        guard !FileManager.default.fileExists(atPath: mountPoint.path) else {
            throw WindowsSMBSessionAdmissionFailure.clientConflict
        }
        try FileManager.default.createDirectory(
            at: mountPoint,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        var mounted = false
        var failure: Error?
        do {
            guard let endpoint = URL(string: "smb://\(record.serverAddress)/\(record.shareName)") else {
                throw WindowsSMBPreparationFailure(stage: .loopbackAuthentication)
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
                Self.logger.error(
                    "authenticated SMB loopback mount failed netfsStatus=\(status, privacy: .public)"
                )
                throw WindowsSMBPreparationFailure(stage: .loopbackAuthentication)
            }
            mounted = true

            do { try await verifyNegotiatedSessionSecurity(at: mountPoint) }
            catch { throw WindowsSMBPreparationFailure(stage: .negotiatedSecurity) }

            let bootBCD = mountPoint.appendingPathComponent("boot/bcd")
            let handle = try FileHandle(forReadingFrom: bootBCD)
            let firstByte = try handle.read(upToCount: 1)
            try handle.close()
            guard firstByte?.isEmpty == false else {
                throw WindowsSMBPreparationFailure(stage: .bcdRead)
            }

            let writeProbe = mountPoint.appendingPathComponent(".pxease-read-only-probe")
            guard !FileManager.default.createFile(atPath: writeProbe.path, contents: Data([0])) else {
                try? FileManager.default.removeItem(at: writeProbe)
                throw WindowsSMBPreparationFailure(stage: .readOnlyProbe)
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
            if let preparation = failure as? WindowsSMBPreparationFailure { throw preparation }
            throw (failure as? WindowsSMBSessionAdmissionFailure)
                ?? WindowsSMBPreparationFailure(stage: .loopbackAuthentication)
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
        do {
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
        } catch {
            throw WindowsSMBPreparationFailure(stage: .credentialHandoff)
        }
    }

    private func verifyNegotiatedSessionSecurity(at mountPoint: URL) async throws {
        let result = try await runner.run(
            executable: URL(fileURLWithPath: "/usr/bin/smbutil"),
            arguments: ["statshares", "-m", mountPoint.path, "-f", "json"],
            timeout: .seconds(10)
        )
        guard result.status == 0,
              let object = try? JSONSerialization.jsonObject(with: result.standardOutput),
              Self.containsSMB2Or3(in: object),
              Self.containsEnabledFlag(named: "SIGNING_ON", in: object),
              Self.containsRequiredEncryption(in: object) else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
    }

    private static func prepareVerificationRoot(_ root: URL) throws {
        var metadata = stat()
        if lstat(root.path, &metadata) == 0 {
            guard metadata.st_mode & S_IFMT == S_IFDIR, metadata.st_uid == 0 else {
                throw WindowsSMBSessionAdmissionFailure.providerUnavailable
            }
        } else {
            guard errno == ENOENT else {
                throw WindowsSMBSessionAdmissionFailure.providerUnavailable
            }
            try FileManager.default.createDirectory(
                at: root,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
    }

    private static func containsSMB2Or3(in object: Any) -> Bool {
        values(named: "SMB_VERSION", in: object).contains { value in
            guard let version = value as? String else { return false }
            let normalized = version.uppercased()
            return normalized.contains("SMB_2") || normalized.contains("SMB_3")
        }
    }

    private static func containsRequiredEncryption(in object: Any) -> Bool {
        if containsEnabledFlag(named: "ENCRYPTION_REQUIRED", in: object) {
            return true
        }
        return values(named: "SMB_CURR_ENCRYPT_ALGORITHM", in: object).contains { value in
            guard let algorithm = value as? String else { return false }
            let normalized = algorithm.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            return !normalized.isEmpty && normalized != "NONE" && normalized != "OFF"
        }
    }

    private static func containsEnabledFlag(named name: String, in object: Any) -> Bool {
        values(named: name, in: object).contains { value in
            if let number = value as? NSNumber { return number.intValue == 1 }
            if let string = value as? String {
                return ["1", "YES", "TRUE", "ON", "REQUIRED"].contains(string.uppercased())
            }
            return false
        }
    }

    private static func values(named name: String, in object: Any) -> [Any] {
        if let dictionary = object as? [String: Any] {
            var matches = dictionary.compactMap { key, value in
                key.caseInsensitiveCompare(name) == .orderedSame ? value : nil
            }
            for value in dictionary.values {
                matches.append(contentsOf: values(named: name, in: value))
            }
            return matches
        }
        if let array = object as? [Any] {
            return array.flatMap { values(named: name, in: $0) }
        }
        return []
    }

    private static func aclGrants(
        for configuration: WindowsSMBCredentialBrokerConfiguration
    ) -> [MacOSWindowsSMBACLGrant] {
        configuration.sourceTraversalRoots.map {
            MacOSWindowsSMBACLGrant(directory: $0, access: .traverse)
        } + [MacOSWindowsSMBACLGrant(directory: configuration.aclRoot, access: .readDirectory)]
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
        let status = bytes.withUnsafeMutableBytes { buffer in
            guard let baseAddress = buffer.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, buffer.count, baseAddress)
        }
        guard status == errSecSuccess else {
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
