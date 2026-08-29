import Foundation
import Testing
@testable import PXECore
@testable import PXEServiceKit

@Suite("Unattended Install Tests")
struct UnattendedInstallTests {
    @Test("Test Unattended Payload Serialization")
    func testPayloadSerialization() throws {
        let config = NoCloudUbuntuAutoinstall(
            locale: "en_GB.UTF-8",
            keyboard: "uk",
            timezone: "Europe/London",
            storageIntent: .wipeAllAndInstall,
            users: [],
            additionalPackages: []
        )
        let payload = UnattendedInstallPayload.ubuntuNoCloud(config)
        
        let userData = try #require(UnattendedPayloadSerializer.serialize(payload: payload, file: "user-data"))
        let userDataString = try #require(String(data: userData, encoding: .utf8))
        
        #expect(userDataString.hasPrefix("#cloud-config"))
        #expect(userDataString.contains("autoinstall:"))
        #expect(userDataString.contains("layout: uk"))
        #expect(userDataString.contains("locale: en_GB.UTF-8"))
        #expect(userDataString.contains("install-server: false"))
        #expect(userDataString.contains("allow-pw: false"))
        #expect(userDataString.contains("disable_root: true"))
        #expect(userDataString.contains("PXE_INSTALL_SUCCESS"))
        #expect(userDataString.contains("PXE_FIRST_BOOT_SUCCESS"))
        #expect(!userDataString.contains("allow-pw: true"))
        
        let metaData = try #require(UnattendedPayloadSerializer.serialize(payload: payload, file: "meta-data"))
        let metaDataString = try #require(String(data: metaData, encoding: .utf8))
        #expect(metaDataString == "instance-id: pxe-session\n")
    }
    
    @Test("Test UnattendedSessionManager Disk Storage")
    func testSessionManagerStorage() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        
        let manager = UnattendedSessionManager()
        let config = NoCloudUbuntuAutoinstall()
        let payload = UnattendedInstallPayload.ubuntuNoCloud(config)
        
        let bundle = UnattendedInstallBundle(id: UUID(), payload: payload, expirySeconds: 3600)
        try manager.registerSession(bundle, libraryRoot: root)
        
        let sessionDir = root.appendingPathComponent("Unattended").appendingPathComponent(bundle.id.uuidString)
        #expect(FileManager.default.fileExists(atPath: sessionDir.appendingPathComponent("user-data").path))
        #expect(FileManager.default.fileExists(atPath: sessionDir.appendingPathComponent("meta-data").path))
        
        // Ensure revocation removes files
        manager.revokeSession(id: bundle.id, libraryRoot: root)
        #expect(!FileManager.default.fileExists(atPath: sessionDir.path))
    }

    @Test("Test Windows Unattended Answer File Serialization")
    func testWindowsUnattendSerialization() throws {
        let overrides = WindowsCompatibilityOverrides(
            bypassTPMCheck: true,
            bypassSecureBootCheck: true,
            bypassRAMCheck: true,
            bypassStorageCheck: false,
            bypassCPUCheck: false,
            preventDeviceEncryption: true
        )
        let config = WindowsUnattendConfiguration(
            locale: "en-US",
            inputLocale: "0409:00000409",
            systemLocale: "en-US",
            userLocale: "en-US",
            uiLanguage: "en-US",
            timezone: "UTC",
            computerName: "WIN11-PXE",
            storageIntent: .wipeAllAndInstall,
            targetDiskID: 0,
            targetPartitionID: 3,
            imageName: "Windows 11 IoT Enterprise LTSC 2024",
            localAccountUsername: "Admin",
            localAccountFullName: "Local Administrator",
            localAccountPassword: "PXEasePassword2026!",
            hideEULAPage: true,
            hideLocalAccountScreen: true,
            hideOnlineAccountScreens: true,
            hideWirelessSetupInOOBE: true,
            protectYourPC: 3,
            autoLogon: true,
            compatibilityOverrides: overrides,
            firstLogonCommands: ["cmd /c echo PXE_INSTALL_SUCCESS > C:\\pxease-installed.txt"]
        )
        let payload = UnattendedInstallPayload.windowsUnattend(config)

        let xmlData = try #require(UnattendedPayloadSerializer.serialize(payload: payload, file: "unattend.xml"))
        let xmlString = try #require(String(data: xmlData, encoding: .utf8))

        #expect(xmlString.contains("<unattend xmlns=\"urn:schemas-microsoft-com:unattend\">"))
        #expect(xmlString.contains("<UILanguage>en-US</UILanguage>"))
        #expect(xmlString.contains("<InputLocale>0409:00000409</InputLocale>"))
        #expect(xmlString.contains("<DiskID>0</DiskID>"))
        #expect(xmlString.contains("<WillWipeDisk>true</WillWipeDisk>"))
        #expect(xmlString.contains("<Value>Windows 11 IoT Enterprise LTSC 2024</Value>"))
        #expect(xmlString.contains("<ComputerName>WIN11-PXE</ComputerName>"))
        #expect(xmlString.contains("<TimeZone>UTC</TimeZone>"))
        #expect(xmlString.contains("<Name>Admin</Name>"))
        #expect(xmlString.contains("<Value>PXEasePassword2026!</Value>"))
        #expect(xmlString.contains("<HideEULAPage>true</HideEULAPage>"))
        #expect(xmlString.contains("<HideOnlineAccountScreens>true</HideOnlineAccountScreens>"))
        #expect(xmlString.contains("BypassTPMCheck"))
        #expect(xmlString.contains("BypassSecureBootCheck"))
        #expect(xmlString.contains("BypassRAMCheck"))
        #expect(xmlString.contains("PreventDeviceEncryption"))
        #expect(xmlString.contains("PXE_INSTALL_SUCCESS"))

        // Also test AutoUnattend.xml
        let autoXmlData = try #require(UnattendedPayloadSerializer.serialize(payload: payload, file: "AutoUnattend.xml"))
        #expect(autoXmlData == xmlData)
    }

    @Test("attended Windows policy preserves operator disk selection while applying saved setup choices")
    func attendedWindowsSetupPolicyOmitsAutomatedImageSelection() throws {
        let config = WindowsUnattendConfiguration(
            storageIntent: .wipeAllAndInstall,
            targetDiskID: 7,
            targetPartitionID: 9,
            imageName: "Windows image selected by operator",
            localAccountUsername: "PXEAdmin",
            localAccountPassword: "",
            compatibilityOverrides: WindowsCompatibilityOverrides(
                bypassTPMCheck: false,
                bypassSecureBootCheck: true,
                bypassRAMCheck: false,
                bypassStorageCheck: false,
                bypassCPUCheck: false,
                preventDeviceEncryption: true
            ),
            firstLogonCommands: []
        )
        let payload = UnattendedInstallPayload.windowsUnattend(config)
        let data = try #require(UnattendedPayloadSerializer.serializeAttendedWindowsSetup(
            payload: payload,
            file: "unattend.xml"
        ))
        let xml = try #require(String(data: data, encoding: .utf8))

        #expect(!xml.contains("<DiskConfiguration>"))
        #expect(!xml.contains("<ImageInstall>"))
        #expect(!xml.contains("<InstallTo>"))
        #expect(!xml.contains("Windows image selected by operator"))
        #expect(!xml.contains("<DiskID>7</DiskID>"))
        #expect(xml.contains("BypassSecureBootCheck"))
        #expect(!xml.contains("BypassTPMCheck"))
        #expect(xml.contains("PreventDeviceEncryption"))
        #expect(xml.contains("<Name>PXEAdmin</Name>"))
        #expect(xml.contains("<HideEULAPage>true</HideEULAPage>"))
    }

    @Test("Windows unattended profile binds Admin, blank password, OOBE switches, and every compatibility override")
    func windowsUnattendProfileOptionsAreSerialized() throws {
        let overrides = WindowsCompatibilityOverrides(
            bypassTPMCheck: true,
            bypassSecureBootCheck: true,
            bypassRAMCheck: true,
            bypassStorageCheck: true,
            bypassCPUCheck: true,
            preventDeviceEncryption: true
        )
        let config = WindowsUnattendConfiguration(
            localAccountUsername: "Admin",
            localAccountFullName: "Administrator",
            localAccountPassword: "",
            hideEULAPage: true,
            hideLocalAccountScreen: true,
            hideOnlineAccountScreens: true,
            hideWirelessSetupInOOBE: true,
            autoLogon: true,
            compatibilityOverrides: overrides,
            firstLogonCommands: ["cmd /c echo PXE_WINDOWS_UNATTENDED_COMPLETE > C:\\pxease-windows-unattended.txt"]
        )
        let payload = UnattendedInstallPayload.windowsUnattend(config)
        let xmlData = try #require(
            UnattendedPayloadSerializer.serialize(payload: payload, file: "unattend.xml")
        )
        let xml = try #require(String(data: xmlData, encoding: .utf8))

        #expect(xml.contains("<Name>Admin</Name>"))
        #expect(xml.contains("<Group>Administrators</Group>"))
        #expect(xml.contains("<Value></Value>"))
        #expect(xml.contains("<HideEULAPage>true</HideEULAPage>"))
        #expect(xml.contains("<HideLocalAccountScreen>true</HideLocalAccountScreen>"))
        #expect(!xml.contains("<HideOEMRegistrationScreens>"))
        #expect(xml.contains("<HideOnlineAccountScreens>true</HideOnlineAccountScreens>"))
        #expect(xml.contains("<HideWirelessSetupInOOBE>true</HideWirelessSetupInOOBE>"))
        #expect(xml.contains("name=\"Microsoft-Windows-International-Core\""))
        #expect(xml.contains("<InputLocale>0409:00000409</InputLocale>"))
        #expect(xml.contains("<SystemLocale>en-US</SystemLocale>"))
        #expect(xml.contains("<UILanguage>en-US</UILanguage>"))
        #expect(xml.contains("<UserLocale>en-US</UserLocale>"))
        #expect(xml.contains("<ProductKey>"))
        #expect(xml.contains("<Key></Key>"))
        #expect(xml.contains("<WillShowUI>Never</WillShowUI>"))
        #expect(!xml.contains("<Key>AAAAA-"))
        #expect(xml.contains("<AutoLogon>"))
        #expect(xml.contains("BypassTPMCheck"))
        #expect(xml.contains("BypassSecureBootCheck"))
        #expect(xml.contains("BypassRAMCheck"))
        #expect(xml.contains("BypassStorageCheck"))
        #expect(xml.contains("BypassCPUCheck"))
        #expect(xml.contains("PreventDeviceEncryption"))
        #expect(xml.contains("PXE_WINDOWS_UNATTENDED_COMPLETE"))
    }

    @Test("Windows unattended emits an explicit product key only when selected")
    func windowsProductKeySelectionIsSerialized() throws {
        let config = WindowsUnattendConfiguration(
            productKey: "AAAAA-BBBBB-CCCCC-DDDDD-EEEEE"
        )
        let payload = UnattendedInstallPayload.windowsUnattend(config)
        let xmlData = try #require(
            UnattendedPayloadSerializer.serialize(payload: payload, file: "unattend.xml")
        )
        let xml = try #require(String(data: xmlData, encoding: .utf8))

        #expect(xml.contains("<Key>AAAAA-BBBBB-CCCCC-DDDDD-EEEEE</Key>"))
        #expect(xml.contains("<WillShowUI>Never</WillShowUI>"))
    }

    @Test("Windows unattended post-install command is escaped and can be disabled")
    func windowsPostInstallCommandOptionIsSerialized() throws {
        let enabledConfig = WindowsUnattendConfiguration(
            firstLogonCommands: ["cmd /c echo ready & echo <done> > C:\\pxease-post-install.txt"]
        )
        let enabledPayload = UnattendedInstallPayload.windowsUnattend(enabledConfig)
        let enabledData = try #require(
            UnattendedPayloadSerializer.serialize(payload: enabledPayload, file: "unattend.xml")
        )
        let enabledXML = try #require(String(data: enabledData, encoding: .utf8))

        #expect(enabledXML.contains("<FirstLogonCommands>"))
        #expect(enabledXML.contains("cmd /c echo ready &amp; echo &lt;done&gt; &gt; C:\\pxease-post-install.txt"))

        let disabledConfig = WindowsUnattendConfiguration(firstLogonCommands: [])
        let disabledPayload = UnattendedInstallPayload.windowsUnattend(disabledConfig)
        let disabledData = try #require(
            UnattendedPayloadSerializer.serialize(payload: disabledPayload, file: "unattend.xml")
        )
        let disabledXML = try #require(String(data: disabledData, encoding: .utf8))

        #expect(!disabledXML.contains("<FirstLogonCommands>"))
    }

    @Test("Test Windows Unattended Session Storage in UnattendedSessionManager")
    func testWindowsSessionStorage() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let manager = UnattendedSessionManager()
        let config = WindowsUnattendConfiguration()
        let payload = UnattendedInstallPayload.windowsUnattend(config)

        let bundle = UnattendedInstallBundle(id: UUID(), payload: payload, expirySeconds: 3600)
        try manager.registerSession(bundle, libraryRoot: root)

        let sessionDir = root.appendingPathComponent("Unattended").appendingPathComponent(bundle.id.uuidString)
        #expect(FileManager.default.fileExists(atPath: sessionDir.appendingPathComponent("unattend.xml").path))

        let retrieved = manager.retrievePayload(id: bundle.id)
        #expect(retrieved == payload)

        manager.revokeSession(id: bundle.id, libraryRoot: root)
        #expect(!FileManager.default.fileExists(atPath: sessionDir.path))
    }
}
