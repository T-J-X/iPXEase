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

/// Presentation metadata for the exact install.wim NAME values, in inspection order.
/// The lengths describe the existing display string. Neither field grants readiness.
public enum WindowsSetupEditions {
    private static let displayKey = "windows.editions"
    private static let lengthsKey = "windows.editionUTF8Lengths"
    private static let separator = ", "
    private static let maximumCount = 64
    private static let maximumNameBytes = Int(UInt8.max)

    public static func record(_ names: [String], in metadata: inout [String: String]) {
        metadata[displayKey] = nil
        metadata[lengthsKey] = nil
        guard (1...maximumCount).contains(names.count), names.allSatisfy(validName) else { return }
        metadata[displayKey] = names.joined(separator: separator)
        guard Set(names).count == names.count else { return }
        // One byte per name avoids repeating up to 16 KiB of names in each snapshot.
        metadata[lengthsKey] = encode(Data(names.map { UInt8($0.utf8.count) }))
    }

    public static func names(in metadata: [String: String]) -> [String]? {
        let maximumDisplayBytes = maximumCount * maximumNameBytes + (maximumCount - 1) * separator.utf8.count
        guard let display = metadata[displayKey], display.utf8.count <= maximumDisplayBytes,
              let encoded = metadata[lengthsKey], encoded.utf8.count <= (maximumCount + 2) / 3 * 4 else { return nil }
        let base64 = encoded.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        guard let lengths = Data(base64Encoded: base64), (1...maximumCount).contains(lengths.count),
              encode(lengths) == encoded else { return nil }

        // A comma and space can also occur inside a single WIM name.
        var bytes = display.utf8[...]
        var result: [String] = []
        for length in lengths {
            if !result.isEmpty {
                guard bytes.starts(with: separator.utf8) else { return nil }
                bytes = bytes.dropFirst(separator.utf8.count)
            }
            let count = Int(length)
            guard count > 0, count <= bytes.count,
                  let name = String(bytes: bytes.prefix(count), encoding: .utf8),
                  validName(name) else { return nil }
            result.append(name)
            bytes = bytes.dropFirst(count)
        }
        guard bytes.isEmpty, Set(result).count == result.count else { return nil }
        return result
    }

    // Padded Base64URL avoids JSON escaping a slash for almost every 255-byte name.
    private static func encode(_ lengths: Data) -> String {
        lengths.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
    }

    private static func validName(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= maximumNameBytes
            && !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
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
