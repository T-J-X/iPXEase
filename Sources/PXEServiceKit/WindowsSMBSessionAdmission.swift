import CryptoKit
import Darwin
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

/// The result of a provider that owns the complete source-side transaction.
///
/// A full-preparation provider performs admission, share activation, native
/// SMB verification, and credential-broker creation as one atomic operation.
/// The handoff is an in-memory publication capability; it is not a durable
/// credential record and must never be written to the admission ledger.
public struct WindowsSMBSessionProviderPreparation: Codable, Equatable, Sendable {
    public let admission: WindowsSMBSessionAdmission
    public let credentialHandoff: WindowsSMBCredentialHandoff

    public init(
        admission: WindowsSMBSessionAdmission,
        credentialHandoff: WindowsSMBCredentialHandoff
    ) throws {
        self.admission = admission
        self.credentialHandoff = credentialHandoff
        try admission.validate()
        try credentialHandoff.validate()
        guard admission.sessionID == credentialHandoff.sessionID,
              WindowsSMBCredentialBrokerConfiguration.isCanonicalMACBinding(
                  admission.clientBinding
              ) else {
            throw ServiceError.invalidConfiguration(
                "The Windows SMB provider preparation is not bound to one client session."
            )
        }
    }
}

/// Optional full-transaction refinement for a provider backed by a privileged
/// helper. The session manager reserves only a local, inactive identity before
/// calling this method. The provider then owns the real share, SMB service,
/// credential broker, and reverse-order cleanup. This prevents two layers from
/// registering the same share name against different directories.
public protocol WindowsSMBSessionPreparationProviding: WindowsSMBSessionAdmissionProviding {
    func prepare(
        _ request: WindowsSMBSessionAdmissionRequest,
        sourceDirectory: URL
    ) async throws -> WindowsSMBSessionProviderPreparation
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
/// The helper owns one hidden, shell-disabled service identity. Each admission
/// rotates that identity to a fresh random password held only in this helper;
/// cleanup rotates it again and discards the replacement, invalidating the
/// handed-off credential without relying on sandbox-prohibited account
/// deletion. `sharing` keeps the share guest-disabled, encrypted, and
/// read-only; the provider proves the authenticated path with a fresh SMB
/// mount before publication is allowed. No password enters an admission
/// record, boot asset, log, or evidence file.
public actor MacOSLocalWindowsSMBSessionAdmissionProvider:
    WindowsSMBSessionAdmissionProviding,
    WindowsSMBSessionAdmissionVerifying,
    WindowsSMBSessionCredentialHandoffProviding,
    Sendable {
    private let runner: any CommandRunning
    private let credentials: WindowsSMBCredentialVault
    private let brokerConfiguration: WindowsSMBCredentialBrokerConfiguration?
    private let roleAccounts: MacOSWindowsSMBRoleAccountStore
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
        self.roleAccounts = MacOSWindowsSMBRoleAccountStore(runner: runner)
    }

    public init(
        configuration: WindowsSMBCredentialBrokerConfiguration,
        runner: any CommandRunning = FoundationCommandRunner()
    ) {
        self.runner = runner
        self.credentials = WindowsSMBCredentialVault()
        self.brokerConfiguration = configuration
        self.roleAccounts = MacOSWindowsSMBRoleAccountStore(runner: runner)
    }

    public func admit(_ request: WindowsSMBSessionAdmissionRequest) async throws -> WindowsSMBSessionAdmission {
        guard geteuid() == 0 else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        try request.requirements.validate()

        let principal = MacOSWindowsSMBRoleAccountStore.stablePrincipal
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
            let created = try await roleAccounts.activate(principal: principal, password: password)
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
            if identity != nil, let retirementPassword = try? Self.randomPassword() {
                _ = try? await roleAccounts.retire(
                    principal: principal,
                    password: retirementPassword
                )
            }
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
        do {
            let retirementPassword = try Self.randomPassword()
            let retired = try await roleAccounts.retire(
                principal: admission.principal,
                password: retirementPassword
            )
            if let identity, retired != identity {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
        } catch {
            outcome.recordFailure()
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
            fileURLWithPath: "/Users/Shared/PXEase/WindowsSMB-Verify",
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

            do {
                try WindowsSMBClientVisibleSourceValidation.validate(at: mountPoint)
                Self.logger.notice("authenticated SMB Setup topology verified")
            } catch {
                Self.logger.error("authenticated SMB Setup topology verification failed")
                throw WindowsSMBPreparationFailure(stage: .bcdRead)
            }

            try Self.verifyBootBCDRead(at: mountPoint)
            try Self.verifyReadOnlyMount(at: mountPoint)
        } catch {
            failure = error
        }

        if mounted {
            do {
                try await detachVerificationMount(at: mountPoint)
            } catch where failure == nil {
                failure = error
            } catch {
                Self.logger.error(
                    "authenticated SMB verification cleanup also failed after an earlier verification failure"
                )
            }
        }
        try? FileManager.default.removeItem(at: mountPoint)
        if let failure {
            if let preparation = failure as? WindowsSMBPreparationFailure { throw preparation }
            Self.logger.error("authenticated SMB verification failed with an unmapped error")
            throw (failure as? WindowsSMBSessionAdmissionFailure)
                ?? WindowsSMBPreparationFailure(stage: .loopbackAuthentication)
        }
    }

    /// Route the exact helper-owned verification mount through Disk
    /// Arbitration. The detacher never force-unmounts and confirms namespace
    /// removal before this provider can publish the source.
    private func detachVerificationMount(at mountPoint: URL) async throws {
        try await MacOSSMBVerificationMountDetacher(runner: runner).detach(mountPoint)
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
        let result: CommandResult
        do {
            result = try await runner.run(
                executable: URL(fileURLWithPath: "/usr/bin/smbutil"),
                arguments: ["statshares", "-m", mountPoint.path, "-f", "json"],
                timeout: .seconds(10)
            )
        } catch {
            Self.logger.error("smbutil negotiated-security query could not execute")
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        guard result.status == 0 else {
            Self.logger.error(
                "smbutil negotiated-security query failed status=\(result.status, privacy: .public)"
            )
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        guard let object = try? JSONSerialization.jsonObject(with: result.standardOutput) else {
            Self.logger.error("smbutil negotiated-security JSON was malformed")
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        let evidence = WindowsSMBNegotiatedSecurityEvidence.assess(object)
        let evidenceSHA256 = SHA256.hash(data: result.standardOutput)
            .map { String(format: "%02x", $0) }
            .joined()
        guard evidence.isQualified else {
            Self.logger.error(
                "smbutil statshares evidence rejected bytes=\(result.standardOutput.count, privacy: .public) sha256=\(evidenceSHA256, privacy: .public) smb2Or3=\(evidence.usesSMB2Or3, privacy: .public) signing=\(evidence.signingActive, privacy: .public) encryption=\(evidence.encryptionActive, privacy: .public)"
            )
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        Self.logger.notice(
            "smbutil statshares evidence verified bytes=\(result.standardOutput.count, privacy: .public) sha256=\(evidenceSHA256, privacy: .public) smb2Or3=true signing=true encryption=true"
        )
        Self.logger.notice("negotiated SMB security verified smb2Or3=true signing=true encryption=true")
    }

    typealias AuthenticatedSMBReadOpener = (String, Int32) -> Int32

    /// Execute the controlled NetFS A/B diagnostic required by the protected
    /// Windows source contract. The plain read is the qualifying operation;
    /// O_NOFOLLOW is then measured separately so an SMB-specific EPERM can be
    /// distinguished from a content or ACL failure. Both descriptors are
    /// checked with fstat and perform a real one-byte read.
    static func verifyBootBCDRead(
        at mountPoint: URL,
        opener: AuthenticatedSMBReadOpener = { Darwin.open($0, $1) }
    ) throws {
        let bcdNoFollowErrno = try verifyAuthenticatedSMBFileRead(
            at: mountPoint.appendingPathComponent("boot/bcd"),
            label: "boot/bcd",
            opener: opener
        )
        let setupNoFollowErrno = try verifySetupExeRead(at: mountPoint, opener: opener)
        let behavior = bcdNoFollowErrno == setupNoFollowErrno ? "consistent" : "path-specific"
        logger.notice(
            "authenticated SMB O_NOFOLLOW comparison behavior=\(behavior, privacy: .public) bootBCD_errno=\(bcdNoFollowErrno ?? 0, privacy: .public) setupExe_errno=\(setupNoFollowErrno ?? 0, privacy: .public)"
        )
        logger.notice("authenticated boot/BCD one-byte read verified")
    }

    @discardableResult
    static func verifySetupExeRead(
        at mountPoint: URL,
        opener: AuthenticatedSMBReadOpener = { Darwin.open($0, $1) }
    ) throws -> Int32? {
        try verifyAuthenticatedSMBFileRead(
            at: mountPoint.appendingPathComponent("setup.exe"),
            label: "setup.exe",
            opener: opener
        )
    }

    /// Returns EPERM when only the O_NOFOLLOW probe is rejected, or nil when
    /// both flag sets are supported. Every other result fails closed.
    private static func verifyAuthenticatedSMBFileRead(
        at file: URL,
        label: String,
        opener: AuthenticatedSMBReadOpener
    ) throws -> Int32? {
        var pathMetadata = stat()
        let lstatStatus = lstat(file.path, &pathMetadata)
        let lstatErrno = lstatStatus == 0 ? 0 : errno
        logger.notice(
            "authenticated SMB read probe file=\(label, privacy: .public) operation=lstat status=\(lstatStatus, privacy: .public) errno=\(lstatErrno, privacy: .public) mode=\(String(format: "%o", pathMetadata.st_mode), privacy: .public) size=\(pathMetadata.st_size, privacy: .public) uid=\(pathMetadata.st_uid, privacy: .public) gid=\(pathMetadata.st_gid, privacy: .public)"
        )
        guard lstatStatus == 0,
              pathMetadata.st_mode & S_IFMT == S_IFREG,
              pathMetadata.st_size > 0 else {
            throw WindowsSMBPreparationFailure(stage: .bcdRead)
        }

        let plainErrno = try performAuthenticatedSMBReadProbe(
            at: file,
            label: label,
            variant: "plain",
            flags: O_RDONLY | O_CLOEXEC,
            expectedMetadata: pathMetadata,
            opener: opener
        )
        guard plainErrno == nil else {
            throw WindowsSMBPreparationFailure(stage: .bcdRead)
        }

        let noFollowErrno = try performAuthenticatedSMBReadProbe(
            at: file,
            label: label,
            variant: "nofollow",
            flags: O_RDONLY | O_CLOEXEC | O_NOFOLLOW,
            expectedMetadata: pathMetadata,
            opener: opener
        )
        guard noFollowErrno == nil || noFollowErrno == EPERM else {
            throw WindowsSMBPreparationFailure(stage: .bcdRead)
        }
        if noFollowErrno == EPERM {
            logger.notice(
                "authenticated SMB read probe file=\(label, privacy: .public) variant=nofollow accepted-rejection errno=\(EPERM, privacy: .public) safety=lstat-fstat-read-only-snapshot"
            )
        }
        return noFollowErrno
    }

    /// A non-nil return is the exact errno from open. Once open succeeds,
    /// fstat, read, and close are all mandatory and any failure throws.
    private static func performAuthenticatedSMBReadProbe(
        at file: URL,
        label: String,
        variant: String,
        flags: Int32,
        expectedMetadata: stat,
        opener: AuthenticatedSMBReadOpener
    ) throws -> Int32? {
        let descriptor = opener(file.path, flags)
        let openErrno = descriptor >= 0 ? 0 : errno
        logger.notice(
            "authenticated SMB read probe file=\(label, privacy: .public) variant=\(variant, privacy: .public) operation=open descriptor=\(descriptor, privacy: .public) errno=\(openErrno, privacy: .public)"
        )
        guard descriptor >= 0 else { return openErrno }

        var descriptorMetadata = stat()
        let fstatStatus = fstat(descriptor, &descriptorMetadata)
        let fstatErrno = fstatStatus == 0 ? 0 : errno
        logger.notice(
            "authenticated SMB read probe file=\(label, privacy: .public) variant=\(variant, privacy: .public) operation=fstat status=\(fstatStatus, privacy: .public) errno=\(fstatErrno, privacy: .public) mode=\(String(format: "%o", descriptorMetadata.st_mode), privacy: .public) size=\(descriptorMetadata.st_size, privacy: .public)"
        )

        var byte: UInt8 = 0
        var readCount = -1
        var readErrno: Int32 = 0
        if fstatStatus == 0 {
            while true {
                readCount = withUnsafeMutableBytes(of: &byte) { buffer in
                    read(descriptor, buffer.baseAddress, buffer.count)
                }
                readErrno = readCount < 0 ? errno : 0
                if readCount < 0, readErrno == EINTR { continue }
                break
            }
            logger.notice(
                "authenticated SMB read probe file=\(label, privacy: .public) variant=\(variant, privacy: .public) operation=read result=\(readCount, privacy: .public) errno=\(readErrno, privacy: .public)"
            )
        } else {
            logger.error(
                "authenticated SMB read probe file=\(label, privacy: .public) variant=\(variant, privacy: .public) operation=read result=skipped errno=0"
            )
        }

        let closeStatus = close(descriptor)
        let closeErrno = closeStatus == 0 ? 0 : errno
        logger.notice(
            "authenticated SMB read probe file=\(label, privacy: .public) variant=\(variant, privacy: .public) operation=close status=\(closeStatus, privacy: .public) errno=\(closeErrno, privacy: .public)"
        )

        guard fstatStatus == 0,
              descriptorMetadata.st_mode & S_IFMT == S_IFREG,
              descriptorMetadata.st_size > 0,
              descriptorMetadata.st_size == expectedMetadata.st_size,
              readCount == 1,
              readErrno == 0,
              closeStatus == 0 else {
            throw WindowsSMBPreparationFailure(stage: .bcdRead)
        }
        return nil
    }

    private static func verifyReadOnlyMount(at mountPoint: URL) throws {
        let writeProbe = mountPoint.appendingPathComponent(".pxease-read-only-probe")
        let descriptor = open(
            writeProbe.path,
            O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW,
            mode_t(0o600)
        )
        if descriptor >= 0 {
            _ = close(descriptor)
            _ = unlink(writeProbe.path)
            logger.error("authenticated SMB read-only probe unexpectedly created a file")
            throw WindowsSMBPreparationFailure(stage: .readOnlyProbe)
        }
        let code = errno
        guard [EROFS, EACCES, EPERM].contains(code) else {
            logger.error(
                "authenticated SMB read-only probe failed unexpectedly errno=\(code, privacy: .public)"
            )
            throw WindowsSMBPreparationFailure(stage: .readOnlyProbe)
        }
        logger.notice(
            "authenticated SMB read-only write rejection verified errno=\(code, privacy: .public)"
        )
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

    private static func aclGrants(
        for configuration: WindowsSMBCredentialBrokerConfiguration
    ) -> [MacOSWindowsSMBACLGrant] {
        configuration.sourceTraversalRoots.map {
            MacOSWindowsSMBACLGrant(directory: $0, access: .traverse)
        } + [MacOSWindowsSMBACLGrant(directory: configuration.aclRoot, access: .readDirectory)]
    }

    private static func isProviderPrincipal(_ principal: String) -> Bool {
        principal == MacOSWindowsSMBRoleAccountStore.stablePrincipal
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
