import Foundation

/// Represents a secure reference to a sensitive secret (like a password hash or private key)
/// stored in the system Keychain. The actual secret material never enters the JSON or logs.
public struct KeychainSecretHandle: Codable, Hashable, Sendable {
    public var label: String
    public var keychainIdentifier: String
    
    public init(label: String, keychainIdentifier: String) {
        self.label = label
        self.keychainIdentifier = keychainIdentifier
    }
}

public enum StorageIntent: String, Codable, Hashable, Sendable {
    case wipeAllAndInstall
    case keepPartitionsIfPossible
}

public struct UserAccountDefinition: Codable, Hashable, Sendable {
    public var username: String
    public var fullName: String?
    public var sshAuthorizedKeys: [String]
    public var passwordHandle: KeychainSecretHandle?
    
    public init(
        username: String,
        fullName: String? = nil,
        sshAuthorizedKeys: [String] = [],
        passwordHandle: KeychainSecretHandle? = nil
    ) {
        self.username = username
        self.fullName = fullName
        self.sshAuthorizedKeys = sshAuthorizedKeys
        self.passwordHandle = passwordHandle
    }
}

public struct NoCloudUbuntuAutoinstall: Codable, Hashable, Sendable {
    public var locale: String
    public var keyboard: String
    public var timezone: String
    public var storageIntent: StorageIntent
    public var users: [UserAccountDefinition]
    public var additionalPackages: [String]
    
    public init(
        locale: String = "en_US.UTF-8",
        keyboard: String = "us",
        timezone: String = "UTC",
        storageIntent: StorageIntent = .wipeAllAndInstall,
        users: [UserAccountDefinition] = [],
        additionalPackages: [String] = []
    ) {
        self.locale = locale
        self.keyboard = keyboard
        self.timezone = timezone
        self.storageIntent = storageIntent
        self.users = users
        self.additionalPackages = additionalPackages
    }
}

public enum UnattendedInstallPayload: Codable, Hashable, Sendable {
    case ubuntuNoCloud(NoCloudUbuntuAutoinstall)
}

public struct UnattendedInstallBundle: Codable, Hashable, Sendable {
    public var id: UUID
    public var payload: UnattendedInstallPayload
    public var expirySeconds: TimeInterval
    
    public init(
        id: UUID = UUID(),
        payload: UnattendedInstallPayload,
        expirySeconds: TimeInterval = 3600
    ) {
        self.id = id
        self.payload = payload
        self.expirySeconds = expirySeconds
    }
}
