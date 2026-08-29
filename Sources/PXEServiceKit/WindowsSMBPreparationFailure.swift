import Foundation

/// Non-secret stages in the privileged Windows SMB preparation pipeline.
///
/// Stage identifiers are safe to cross XPC and enter qualification evidence;
/// paths, account passwords, and credential material are deliberately absent.
public enum WindowsSMBPreparationStage: String, Codable, CaseIterable, Sendable {
    case roleAccountCreate = "role-account-create"
    case sessionACLInstall = "session-acl-install"
    case publicationSnapshot = "publication-snapshot"
    case shareActivation = "share-activation"
    case hostGuestAccessValidation = "host-guest-access-validation"
    case smbServiceActivation = "smb-service-activation"
    case smbServiceReadiness = "smb-service-readiness"
    case loopbackAuthentication = "loopback-authentication"
    case negotiatedSecurity = "negotiated-security"
    case networkVolumeAuthorization = "network-volume-authorization"
    case setupSourceReadAccess = "setup-source-read-access"
    case bcdRead = "bcd-read"
    case readOnlyProbe = "read-only-probe"
    case credentialHandoff = "credential-handoff"

    var displayName: String {
        switch self {
        case .roleAccountCreate: "temporary role-account creation"
        case .sessionACLInstall: "session-scoped ACL installation"
        case .publicationSnapshot: "private APFS publication snapshot"
        case .shareActivation: "read-only SMB share activation"
        case .hostGuestAccessValidation: "host guest-access validation"
        case .smbServiceActivation: "native SMB2/3 service activation"
        case .smbServiceReadiness: "native SMB2/3 TCP 445 readiness"
        case .loopbackAuthentication: "authenticated SMB loopback mount"
        case .negotiatedSecurity: "SMB2/3 signing and encryption verification"
        case .networkVolumeAuthorization: "app-attributed Network Volumes authorization"
        case .setupSourceReadAccess: "authenticated Windows Setup source read access"
        case .bcdRead: "authenticated boot/BCD read"
        case .readOnlyProbe: "read-only write rejection"
        case .credentialHandoff: "protected WinPE credential handoff"
        }
    }
}

public struct WindowsSMBPreparationFailure: Error, Equatable, Sendable, LocalizedError {
    public static let errorCodePrefix = "windowsSMBPreparation."

    public let stage: WindowsSMBPreparationStage

    public init(stage: WindowsSMBPreparationStage) {
        self.stage = stage
    }

    public init?(serviceErrorCode: String) {
        guard serviceErrorCode.hasPrefix(Self.errorCodePrefix),
              let stage = WindowsSMBPreparationStage(
                  rawValue: String(serviceErrorCode.dropFirst(Self.errorCodePrefix.count))
              ) else { return nil }
        self.stage = stage
    }

    public var serviceErrorCode: String { Self.errorCodePrefix + stage.rawValue }

    public var errorDescription: String? {
        "Windows SMB preparation failed during \(stage.displayName). No Windows source was published, and transaction cleanup was requested."
    }
}
