import Foundation
import PXECore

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

