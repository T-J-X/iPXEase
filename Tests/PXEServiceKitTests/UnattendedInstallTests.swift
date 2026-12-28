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

    @Test("An inspected Windows name survives XML escaping and Manual still omits edition and disk selection")
    func exactSetupNameAndDisplayLanguage() throws {
        let names = ["Windows 11 Home", "Windows 11 Pro, Éducation & Lab"]
        var metadata = [String: String]()
        WindowsSetupEditions.record(names, in: &metadata)
        let inspected = try #require(WindowsSetupEditions.names(in: metadata))
        let settings = WindowsUnattendConfiguration(
            inputLocale: "0809:00000809", systemLocale: "en-GB", userLocale: "en-GB", uiLanguage: "fr-FR",
            imageName: inspected[1], localAccountPassword: "", autoLogon: false, firstLogonCommands: []
        )
        let payload = UnattendedInstallPayload.windowsUnattend(settings)
        let automated = try #require(UnattendedPayloadSerializer.serialize(payload: payload, file: "unattend.xml"))
        let manual = try #require(UnattendedPayloadSerializer.serializeAttendedWindowsSetup(
            payload: payload, file: "unattend.xml"
        ))
        let selected = String(decoding: automated, as: UTF8.self)
        let interactive = String(decoding: manual, as: UTF8.self)
        for xml in [selected, interactive] {
            #expect(xml.components(separatedBy: "<UILanguage>fr-FR</UILanguage>").count == 4)
            #expect(xml.contains("<InputLocale>0809:00000809</InputLocale>"))
            #expect(xml.contains("<SystemLocale>en-GB</SystemLocale>"))
            #expect(xml.contains("<UserLocale>en-GB</UserLocale>"))
        }
        #expect(selected.contains("<Key>/IMAGE/NAME</Key>"))
        #expect(selected.contains("<Value>Windows 11 Pro, Éducation &amp; Lab</Value>"))
        #expect(!selected.contains("Windows 11 Home"))
        #expect(!interactive.contains("/IMAGE/NAME"))
        #expect(!interactive.contains("<DiskConfiguration>"))
        #expect(!interactive.contains("<ImageInstall>"))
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

@Suite("Temporary unattended session ownership")
struct UnattendedSessionOwnershipTests {
    private func temporaryLibrary() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        return root
    }

    private func directory(for bundle: UnattendedInstallBundle, in root: URL) -> URL {
        root.appendingPathComponent("Unattended").appendingPathComponent(bundle.id.uuidString)
    }

    @Test("Both payload layouts are private and a rejected duplicate preserves the first registration")
    func privateStorage() throws {
        let root = try temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = UnattendedSessionManager()
        let ubuntu = UnattendedInstallPayload.ubuntuNoCloud(.init())
        let windows = UnattendedInstallPayload.windowsUnattend(.init())
        for (payload, names) in [(ubuntu, ["meta-data", "user-data"]), (windows, ["unattend.xml"])] {
            let bundle = UnattendedInstallBundle(payload: payload)
            let folder = directory(for: bundle, in: root)
            try manager.registerSession(bundle, libraryRoot: root)
            var duplicate = bundle
            duplicate.payload = payload == ubuntu ? windows : ubuntu
            #expect(throws: (any Error).self) { try manager.registerSession(duplicate, libraryRoot: root) }
            #expect(manager.retrievePayload(id: bundle.id) == payload)
            let contents = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            #expect(Set(contents) == Set(names))
            for url in [folder] + names.map({ folder.appendingPathComponent($0) }) {
                let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
                let mode = try #require(attributes[.posixPermissions] as? NSNumber)
                #expect(mode.intValue == (url == folder ? 0o700 : 0o600))
            }
            manager.revokeSession(id: bundle.id, libraryRoot: root)
            #expect(!FileManager.default.fileExists(atPath: folder.path))
        }
    }

    @Test("Registration failures and unknown revocations never claim a pre-existing directory")
    func failedRegistration() throws {
        let root = try temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = UnattendedSessionManager()
        let bundle = UnattendedInstallBundle(payload: .ubuntuNoCloud(.init()))
        let folder = directory(for: bundle, in: root)
        let collision = folder.appendingPathComponent("user-data")
        try FileManager.default.createDirectory(at: collision, withIntermediateDirectories: true)
        #expect(throws: (any Error).self) { try manager.registerSession(bundle, libraryRoot: root) }
        #expect(manager.retrievePayload(id: bundle.id) == nil)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("meta-data").path))
        manager.revokeSession(id: bundle.id, libraryRoot: root)
        #expect(FileManager.default.fileExists(atPath: collision.path))
    }

    @Test("Revocation requires the registered root and preserves replaced or unrelated files")
    func boundedCleanup() throws {
        let root = try temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = UnattendedSessionManager()
        let bundle = UnattendedInstallBundle(payload: .ubuntuNoCloud(.init()))
        let folder = directory(for: bundle, in: root)
        let other = root.appendingPathComponent("Other")
        let foreign = directory(for: bundle, in: other)
        try FileManager.default.createDirectory(at: foreign, withIntermediateDirectories: true)
        try manager.registerSession(bundle, libraryRoot: root)
        manager.revokeSession(id: bundle.id, libraryRoot: other)
        #expect(FileManager.default.fileExists(atPath: foreign.path))
        #expect(manager.retrievePayload(id: bundle.id) == bundle.payload)
        let replaced = folder.appendingPathComponent("user-data")
        let unrelated = folder.appendingPathComponent("note")
        try FileManager.default.moveItem(at: replaced, to: root.appendingPathComponent("original"))
        try Data("replacement".utf8).write(to: replaced)
        try Data("retained".utf8).write(to: unrelated)
        manager.revokeSession(id: bundle.id, libraryRoot: root)
        #expect(manager.retrievePayload(id: bundle.id) == nil)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("meta-data").path))
        #expect(try Data(contentsOf: replaced) == Data("replacement".utf8))
        #expect(try Data(contentsOf: unrelated) == Data("retained".utf8))
    }

    @Test("An aliased parent is refused and releasing the manager removes its own private session")
    func sessionOwnership() throws {
        let root = try temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let other = root.appendingPathComponent("Other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("Unattended"), withDestinationURL: other)
        let bundle = UnattendedInstallBundle(payload: .ubuntuNoCloud(.init()))
        var manager: UnattendedSessionManager? = UnattendedSessionManager()
        #expect(throws: (any Error).self) { try manager?.registerSession(bundle, libraryRoot: root) }
        #expect(manager?.retrievePayload(id: bundle.id) == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: other.path).isEmpty)

        let library = root.appendingPathComponent("Fresh")
        let folder = directory(for: bundle, in: library)
        try manager?.registerSession(bundle, libraryRoot: library)
        #expect(FileManager.default.fileExists(atPath: folder.path))
        manager = nil
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test("A nonlocal or truncated root cannot register or revoke an answer")
    func invalidLibraryRoot() throws {
        let root = try temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = UnattendedSessionManager()
        let bundle = UnattendedInstallBundle(payload: .ubuntuNoCloud(.init()))
        var components = try #require(URLComponents(url: root, resolvingAgainstBaseURL: false))
        components.host = "fixture.invalid"
        let nonlocal = try #require(components.url)
        let truncated = try #require(URL(string: root.absoluteString + "%00suffix"))
        for rejected in [nonlocal, truncated] {
            #expect(throws: (any Error).self) { try manager.registerSession(bundle, libraryRoot: rejected) }
            #expect(manager.retrievePayload(id: bundle.id) == nil)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
        try manager.registerSession(bundle, libraryRoot: root)
        manager.revokeSession(id: bundle.id, libraryRoot: nonlocal)
        #expect(manager.retrievePayload(id: bundle.id) == bundle.payload)
        manager.revokeSession(id: bundle.id, libraryRoot: root)
    }

    @Test("Invalid lifetimes never publish files or schedule a timer")
    func invalidLifetime() throws {
        let root = try temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = UnattendedSessionManager()
        for duration in [0, -1, TimeInterval.nan, .infinity, .greatestFiniteMagnitude] {
            let bundle = UnattendedInstallBundle(payload: .ubuntuNoCloud(.init()), expirySeconds: duration)
            #expect(throws: (any Error).self) { try manager.registerSession(bundle, libraryRoot: root) }
            #expect(manager.retrievePayload(id: bundle.id) == nil)
            #expect(!FileManager.default.fileExists(atPath: directory(for: bundle, in: root).path))
        }
    }

    @Test("Expiry removes the registered files and cannot revoke a replacement with the same ID")
    func boundedExpiry() async throws {
        let root = try temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = UnattendedSessionManager()
        var bundle = UnattendedInstallBundle(payload: .ubuntuNoCloud(.init()), expirySeconds: 0.05)
        let folder = directory(for: bundle, in: root)
        try manager.registerSession(bundle, libraryRoot: root)
        let cutoff = ContinuousClock.now.advanced(by: .seconds(2))
        while FileManager.default.fileExists(atPath: folder.path), ContinuousClock.now < cutoff {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(manager.retrievePayload(id: bundle.id) == nil)
        try manager.registerSession(bundle, libraryRoot: root)
        manager.revokeSession(id: bundle.id, libraryRoot: root)
        bundle.expirySeconds = 3_600
        try manager.registerSession(bundle, libraryRoot: root)
        try await Task.sleep(for: .milliseconds(150))
        #expect(manager.retrievePayload(id: bundle.id) == bundle.payload)
        #expect(FileManager.default.fileExists(atPath: folder.path))
        manager.revokeSession(id: bundle.id, libraryRoot: root)
    }
}
