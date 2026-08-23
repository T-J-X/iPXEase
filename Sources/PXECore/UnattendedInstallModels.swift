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

public struct WindowsCompatibilityOverrides: Codable, Hashable, Sendable {
    public var bypassTPMCheck: Bool
    public var bypassSecureBootCheck: Bool
    public var bypassRAMCheck: Bool
    public var bypassStorageCheck: Bool
    public var bypassCPUCheck: Bool
    public var preventDeviceEncryption: Bool

    public init(
        bypassTPMCheck: Bool = false,
        bypassSecureBootCheck: Bool = false,
        bypassRAMCheck: Bool = false,
        bypassStorageCheck: Bool = false,
        bypassCPUCheck: Bool = false,
        preventDeviceEncryption: Bool = false
    ) {
        self.bypassTPMCheck = bypassTPMCheck
        self.bypassSecureBootCheck = bypassSecureBootCheck
        self.bypassRAMCheck = bypassRAMCheck
        self.bypassStorageCheck = bypassStorageCheck
        self.bypassCPUCheck = bypassCPUCheck
        self.preventDeviceEncryption = preventDeviceEncryption
    }
}

public struct WindowsUnattendConfiguration: Codable, Hashable, Sendable {
    public var locale: String
    public var inputLocale: String
    public var systemLocale: String
    public var userLocale: String
    public var uiLanguage: String
    public var timezone: String
    public var computerName: String
    public var storageIntent: StorageIntent
    public var targetDiskID: Int
    public var targetPartitionID: Int
    public var imageName: String
    /// Optional Windows product key. `nil` means the answer file explicitly
    /// selects “I don't have a product key” and never opens the key page.
    /// The value is profile configuration, not an SMB credential.
    public var productKey: String?
    public var localAccountUsername: String
    public var localAccountFullName: String?
    public var localAccountPassword: String
    public var hideEULAPage: Bool
    public var hideLocalAccountScreen: Bool
    public var hideOnlineAccountScreens: Bool
    public var hideWirelessSetupInOOBE: Bool
    public var protectYourPC: Int
    public var autoLogon: Bool
    public var compatibilityOverrides: WindowsCompatibilityOverrides?
    public var firstLogonCommands: [String]

    public init(
        locale: String = "en-US",
        inputLocale: String = "0409:00000409",
        systemLocale: String = "en-US",
        userLocale: String = "en-US",
        uiLanguage: String = "en-US",
        timezone: String = "UTC",
        computerName: String = "WINDOWS-PXE",
        storageIntent: StorageIntent = .wipeAllAndInstall,
        targetDiskID: Int = 0,
        targetPartitionID: Int = 3,
        imageName: String = "Windows 11 IoT Enterprise LTSC 2024",
        productKey: String? = nil,
        localAccountUsername: String = "Admin",
        localAccountFullName: String? = "Administrator",
        localAccountPassword: String = "PXEaseSetup2026!",
        hideEULAPage: Bool = true,
        hideLocalAccountScreen: Bool = true,
        hideOnlineAccountScreens: Bool = true,
        hideWirelessSetupInOOBE: Bool = true,
        protectYourPC: Int = 3,
        autoLogon: Bool = true,
        compatibilityOverrides: WindowsCompatibilityOverrides? = nil,
        firstLogonCommands: [String] = ["cmd /c echo PXE_INSTALL_SUCCESS > C:\\pxease-installed.txt"]
    ) {
        self.locale = locale
        self.inputLocale = inputLocale
        self.systemLocale = systemLocale
        self.userLocale = userLocale
        self.uiLanguage = uiLanguage
        self.timezone = timezone
        self.computerName = computerName
        self.storageIntent = storageIntent
        self.targetDiskID = targetDiskID
        self.targetPartitionID = targetPartitionID
        self.imageName = imageName
        self.productKey = productKey
        self.localAccountUsername = localAccountUsername
        self.localAccountFullName = localAccountFullName
        self.localAccountPassword = localAccountPassword
        self.hideEULAPage = hideEULAPage
        self.hideLocalAccountScreen = hideLocalAccountScreen
        self.hideOnlineAccountScreens = hideOnlineAccountScreens
        self.hideWirelessSetupInOOBE = hideWirelessSetupInOOBE
        self.protectYourPC = protectYourPC
        self.autoLogon = autoLogon
        self.compatibilityOverrides = compatibilityOverrides
        self.firstLogonCommands = firstLogonCommands
    }
}

public enum UnattendedInstallPayload: Codable, Hashable, Sendable {
    case ubuntuNoCloud(NoCloudUbuntuAutoinstall)
    case windowsUnattend(WindowsUnattendConfiguration)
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
