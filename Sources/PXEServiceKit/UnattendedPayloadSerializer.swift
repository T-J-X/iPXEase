import Foundation
import PXECore

public enum UnattendedPayloadSerializer {
    public static func serialize(payload: UnattendedInstallPayload, file: String) -> Data? {
        switch payload {
        case .ubuntuNoCloud(let config):
            if file == "meta-data" {
                return "instance-id: pxe-session\n".data(using: .utf8)
            } else if file == "user-data" {
                return serializeUbuntu(config)
            }
            return nil
        case .windowsUnattend(let config):
            if file == "unattend.xml" || file == "AutoUnattend.xml" {
                return serializeWindows(config, automateImageSelection: true)
            }
            return nil
        }
    }

    /// Serializes the same persisted Windows policy without DiskConfiguration,
    /// ImageInstall, or InstallTo. Windows Setup therefore remains attended at
    /// edition/destination selection while the owner's compatibility, product
    /// key, locale, local-account, OOBE, and post-install choices still apply.
    static func serializeAttendedWindowsSetup(
        payload: UnattendedInstallPayload,
        file: String
    ) -> Data? {
        guard file == "unattend.xml" || file == "AutoUnattend.xml",
              case let .windowsUnattend(config) = payload else { return nil }
        return serializeWindows(config, automateImageSelection: false)
    }
    
    private static func serializeUbuntu(_ config: NoCloudUbuntuAutoinstall) -> Data {
        var lines: [String] = []
        lines.append("#cloud-config")
        lines.append("autoinstall:")
        lines.append("  version: 1")
        lines.append("  refresh-installer:")
        lines.append("    update: false")
        lines.append("  locale: \(config.locale)")
        lines.append("  keyboard:")
        lines.append("    layout: \(config.keyboard)")
        lines.append("  timezone: \(config.timezone)")
        if config.storageIntent == .wipeAllAndInstall {
            lines.append("  storage:")
            lines.append("    layout:")
            lines.append("      name: direct")
        }
        lines.append("  identity:")
        lines.append("    hostname: ubuntu-pxe")
        lines.append("    username: ubuntu")
        lines.append("    password: \"!\"")
        lines.append("    realname: Ubuntu User")
        lines.append("  ssh:")
        lines.append("    install-server: false")
        lines.append("    allow-pw: false")
        if !config.additionalPackages.isEmpty {
            lines.append("  packages:")
            for pkg in config.additionalPackages {
                lines.append("    - \(pkg)")
            }
        }
        lines.append("  shutdown: reboot")
        lines.append("  late-commands:")
        lines.append("    - \"echo 'PXE_INSTALL_SUCCESS' > /target/etc/pxease-installed\"")
        lines.append("    - \"if mountpoint -q /target/boot/efi; then echo 'PXE_INSTALL_SUCCESS' > /target/boot/efi/pxease-installed; fi\"")
        lines.append("  user-data:")
        lines.append("    disable_root: true")
        lines.append("    runcmd:")
        lines.append("      - [ sh, -c, \"echo 'PXE_FIRST_BOOT_SUCCESS' > /etc/pxease-first-boot\" ]")
        lines.append("      - [ sh, -c, \"if mountpoint -q /boot/efi; then echo 'PXE_FIRST_BOOT_SUCCESS' > /boot/efi/pxease-first-boot; fi\" ]")
        
        return lines.joined(separator: "\n").data(using: .utf8) ?? Data()
    }

    private static func xmlEscaped(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private static func serializeWindows(
        _ config: WindowsUnattendConfiguration,
        automateImageSelection: Bool
    ) -> Data {
        var xml: [String] = []
        xml.append("<?xml version=\"1.0\" encoding=\"utf-8\"?>")
        xml.append("<unattend xmlns=\"urn:schemas-microsoft-com:unattend\">")
        
        // Pass: windowsPE
        xml.append("  <settings pass=\"windowsPE\">")
        xml.append("    <component name=\"Microsoft-Windows-International-Core-WinPE\" processorArchitecture=\"amd64\" publicKeyToken=\"31bf3856ad364e35\" language=\"neutral\" versionScope=\"nonSxS\" xmlns:wcm=\"http://schemas.microsoft.com/WMIConfig/2002/State\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">")
        xml.append("      <SetupUILanguage>")
        xml.append("        <UILanguage>\(xmlEscaped(config.uiLanguage))</UILanguage>")
        xml.append("      </SetupUILanguage>")
        xml.append("      <InputLocale>\(xmlEscaped(config.inputLocale))</InputLocale>")
        xml.append("      <SystemLocale>\(xmlEscaped(config.systemLocale))</SystemLocale>")
        xml.append("      <UILanguage>\(xmlEscaped(config.uiLanguage))</UILanguage>")
        xml.append("      <UserLocale>\(xmlEscaped(config.userLocale))</UserLocale>")
        xml.append("    </component>")
        xml.append("    <component name=\"Microsoft-Windows-Setup\" processorArchitecture=\"amd64\" publicKeyToken=\"31bf3856ad364e35\" language=\"neutral\" versionScope=\"nonSxS\" xmlns:wcm=\"http://schemas.microsoft.com/WMIConfig/2002/State\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">")
        
        if automateImageSelection, config.storageIntent == .wipeAllAndInstall {
            xml.append("      <DiskConfiguration>")
            xml.append("        <Disk wcm:action=\"add\">")
            xml.append("          <DiskID>\(config.targetDiskID)</DiskID>")
            xml.append("          <WillWipeDisk>true</WillWipeDisk>")
            xml.append("          <CreatePartitions>")
            xml.append("            <CreatePartition wcm:action=\"add\">")
            xml.append("              <Order>1</Order>")
            xml.append("              <Type>EFI</Type>")
            xml.append("              <Size>100</Size>")
            xml.append("            </CreatePartition>")
            xml.append("            <CreatePartition wcm:action=\"add\">")
            xml.append("              <Order>2</Order>")
            xml.append("              <Type>MSR</Type>")
            xml.append("              <Size>16</Size>")
            xml.append("            </CreatePartition>")
            xml.append("            <CreatePartition wcm:action=\"add\">")
            xml.append("              <Order>3</Order>")
            xml.append("              <Type>Primary</Type>")
            xml.append("              <Extend>true</Extend>")
            xml.append("            </CreatePartition>")
            xml.append("          </CreatePartitions>")
            xml.append("          <ModifyPartitions>")
            xml.append("            <ModifyPartition wcm:action=\"add\">")
            xml.append("              <Order>1</Order>")
            xml.append("              <PartitionID>1</PartitionID>")
            xml.append("              <Label>System</Label>")
            xml.append("              <Format>FAT32</Format>")
            xml.append("            </ModifyPartition>")
            xml.append("            <ModifyPartition wcm:action=\"add\">")
            xml.append("              <Order>2</Order>")
            xml.append("              <PartitionID>2</PartitionID>")
            xml.append("            </ModifyPartition>")
            xml.append("            <ModifyPartition wcm:action=\"add\">")
            xml.append("              <Order>3</Order>")
            xml.append("              <PartitionID>3</PartitionID>")
            xml.append("              <Label>Windows</Label>")
            xml.append("              <Letter>C</Letter>")
            xml.append("              <Format>NTFS</Format>")
            xml.append("            </ModifyPartition>")
            xml.append("          </ModifyPartitions>")
            xml.append("        </Disk>")
            xml.append("      </DiskConfiguration>")
        }
        
        if automateImageSelection {
            xml.append("      <ImageInstall>")
            xml.append("        <OSImage>")
            xml.append("          <InstallFrom>")
            xml.append("            <MetaData wcm:action=\"add\">")
            xml.append("              <Key>/IMAGE/NAME</Key>")
            xml.append("              <Value>\(xmlEscaped(config.imageName))</Value>")
            xml.append("            </MetaData>")
            xml.append("          </InstallFrom>")
            xml.append("          <InstallTo>")
            xml.append("            <DiskID>\(config.targetDiskID)</DiskID>")
            xml.append("            <PartitionID>\(config.targetPartitionID)</PartitionID>")
            xml.append("          </InstallTo>")
            xml.append("          <WillShowUI>OnError</WillShowUI>")
            xml.append("        </OSImage>")
            xml.append("      </ImageInstall>")
        }
        
        xml.append("      <UserData>")
        if config.hideEULAPage {
            xml.append("        <AcceptEula>true</AcceptEula>")
        }
        xml.append("        <FullName>\(xmlEscaped(config.localAccountFullName ?? config.localAccountUsername))</FullName>")
        xml.append("        <Organization>IPXease</Organization>")
        // A nil product key is the answer-file equivalent of selecting
        // “I don't have a product key” in Windows Setup. The Windows answer
        // file schema still requires the Key element, so the no-key branch
        // emits an explicitly empty element. WillShowUI=Never prevents the
        // key page from becoming a manual-input gate.
        xml.append("        <ProductKey>")
        if let productKey = config.productKey?.trimmingCharacters(in: .whitespacesAndNewlines),
           !productKey.isEmpty {
            xml.append("          <Key>\(xmlEscaped(productKey))</Key>")
        } else {
            xml.append("          <Key></Key>")
        }
        xml.append("          <WillShowUI>Never</WillShowUI>")
        xml.append("        </ProductKey>")
        xml.append("      </UserData>")
        
        if let overrides = config.compatibilityOverrides {
            var order = 1
            xml.append("      <RunSynchronous>")
            if overrides.bypassTPMCheck {
                xml.append("        <RunSynchronousCommand wcm:action=\"add\">")
                xml.append("          <Order>\(order)</Order>")
                xml.append("          <Path>reg add HKLM\\SYSTEM\\Setup\\LabConfig /v BypassTPMCheck /t REG_DWORD /d 1 /f</Path>")
                xml.append("          <Description>Bypass TPM Check</Description>")
                xml.append("        </RunSynchronousCommand>")
                order += 1
            }
            if overrides.bypassSecureBootCheck {
                xml.append("        <RunSynchronousCommand wcm:action=\"add\">")
                xml.append("          <Order>\(order)</Order>")
                xml.append("          <Path>reg add HKLM\\SYSTEM\\Setup\\LabConfig /v BypassSecureBootCheck /t REG_DWORD /d 1 /f</Path>")
                xml.append("          <Description>Bypass Secure Boot Check</Description>")
                xml.append("        </RunSynchronousCommand>")
                order += 1
            }
            if overrides.bypassRAMCheck {
                xml.append("        <RunSynchronousCommand wcm:action=\"add\">")
                xml.append("          <Order>\(order)</Order>")
                xml.append("          <Path>reg add HKLM\\SYSTEM\\Setup\\LabConfig /v BypassRAMCheck /t REG_DWORD /d 1 /f</Path>")
                xml.append("          <Description>Bypass RAM Check</Description>")
                xml.append("        </RunSynchronousCommand>")
                order += 1
            }
            if overrides.bypassStorageCheck {
                xml.append("        <RunSynchronousCommand wcm:action=\"add\">")
                xml.append("          <Order>\(order)</Order>")
                xml.append("          <Path>reg add HKLM\\SYSTEM\\Setup\\LabConfig /v BypassStorageCheck /t REG_DWORD /d 1 /f</Path>")
                xml.append("          <Description>Bypass Storage Check</Description>")
                xml.append("        </RunSynchronousCommand>")
                order += 1
            }
            if overrides.bypassCPUCheck {
                xml.append("        <RunSynchronousCommand wcm:action=\"add\">")
                xml.append("          <Order>\(order)</Order>")
                xml.append("          <Path>reg add HKLM\\SYSTEM\\Setup\\LabConfig /v BypassCPUCheck /t REG_DWORD /d 1 /f</Path>")
                xml.append("          <Description>Bypass CPU Check</Description>")
                xml.append("        </RunSynchronousCommand>")
                order += 1
            }
            if overrides.preventDeviceEncryption {
                xml.append("        <RunSynchronousCommand wcm:action=\"add\">")
                xml.append("          <Order>\(order)</Order>")
                xml.append("          <Path>reg add HKLM\\SYSTEM\\CurrentControlSet\\Control\\BitLocker /v PreventDeviceEncryption /t REG_DWORD /d 1 /f</Path>")
                xml.append("          <Description>Prevent Automatic Device Encryption</Description>")
                xml.append("        </RunSynchronousCommand>")
                order += 1
            }
            xml.append("      </RunSynchronous>")
        }
        
        xml.append("    </component>")
        xml.append("  </settings>")
        
        // Pass: specialize
        xml.append("  <settings pass=\"specialize\">")
        xml.append("    <component name=\"Microsoft-Windows-Shell-Setup\" processorArchitecture=\"amd64\" publicKeyToken=\"31bf3856ad364e35\" language=\"neutral\" versionScope=\"nonSxS\" xmlns:wcm=\"http://schemas.microsoft.com/WMIConfig/2002/State\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">")
        xml.append("      <ComputerName>\(xmlEscaped(config.computerName))</ComputerName>")
        xml.append("      <TimeZone>\(xmlEscaped(config.timezone))</TimeZone>")
        xml.append("    </component>")
        xml.append("  </settings>")
        
        // Pass: oobeSystem
        xml.append("  <settings pass=\"oobeSystem\">")
        // Country/region and keyboard selection are owned by the
        // International-Core component in oobeSystem. The windowsPE
        // component above only configures WinPE; omitting this second
        // component leaves Windows 10/11 OOBE interactive even when all
        // Shell-Setup OOBE screens are hidden. This is the common policy for
        // every imported Windows image, independent of edition or build.
        xml.append("    <component name=\"Microsoft-Windows-International-Core\" processorArchitecture=\"amd64\" publicKeyToken=\"31bf3856ad364e35\" language=\"neutral\" versionScope=\"nonSxS\" xmlns:wcm=\"http://schemas.microsoft.com/WMIConfig/2002/State\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">")
        xml.append("      <InputLocale>\(xmlEscaped(config.inputLocale))</InputLocale>")
        xml.append("      <SystemLocale>\(xmlEscaped(config.systemLocale))</SystemLocale>")
        xml.append("      <UILanguage>\(xmlEscaped(config.uiLanguage))</UILanguage>")
        xml.append("      <UserLocale>\(xmlEscaped(config.userLocale))</UserLocale>")
        xml.append("    </component>")
        xml.append("    <component name=\"Microsoft-Windows-Shell-Setup\" processorArchitecture=\"amd64\" publicKeyToken=\"31bf3856ad364e35\" language=\"neutral\" versionScope=\"nonSxS\" xmlns:wcm=\"http://schemas.microsoft.com/WMIConfig/2002/State\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">")
        xml.append("      <OOBE>")
        if config.hideEULAPage {
            xml.append("        <HideEULAPage>true</HideEULAPage>")
        }
        if config.hideLocalAccountScreen {
            xml.append("        <HideLocalAccountScreen>true</HideLocalAccountScreen>")
        }
        // Windows 11 IoT Enterprise LTSC 2024 does not define this OOBE
        // setting in Microsoft-Windows-Shell-Setup. Emitting it makes
        // oobeldr.exe reject the complete oobeSystem pass for generic
        // imported Windows media, so keep the generated answer file schema-safe.
        if config.hideOnlineAccountScreens {
            xml.append("        <HideOnlineAccountScreens>true</HideOnlineAccountScreens>")
        }
        if config.hideWirelessSetupInOOBE {
            xml.append("        <HideWirelessSetupInOOBE>true</HideWirelessSetupInOOBE>")
        }
        xml.append("        <NetworkLocation>Work</NetworkLocation>")
        xml.append("        <ProtectYourPC>\(config.protectYourPC)</ProtectYourPC>")
        xml.append("      </OOBE>")
        
        // Local Accounts
        xml.append("      <UserAccounts>")
        xml.append("        <LocalAccounts>")
        xml.append("          <LocalAccount wcm:action=\"add\">")
        xml.append("            <Description>Local Administrator</Description>")
        xml.append("            <DisplayName>\(xmlEscaped(config.localAccountFullName ?? config.localAccountUsername))</DisplayName>")
        xml.append("            <Group>Administrators</Group>")
        xml.append("            <Name>\(xmlEscaped(config.localAccountUsername))</Name>")
        xml.append("            <Password>")
        xml.append("              <Value>\(xmlEscaped(config.localAccountPassword))</Value>")
        xml.append("              <PlainText>true</PlainText>")
        xml.append("            </Password>")
        xml.append("          </LocalAccount>")
        xml.append("        </LocalAccounts>")
        xml.append("      </UserAccounts>")
        
        if config.autoLogon {
            xml.append("      <AutoLogon>")
            xml.append("        <Password>")
            xml.append("          <Value>\(xmlEscaped(config.localAccountPassword))</Value>")
            xml.append("          <PlainText>true</PlainText>")
            xml.append("        </Password>")
            xml.append("        <Enabled>true</Enabled>")
            xml.append("        <LogonCount>1</LogonCount>")
            xml.append("        <Username>\(xmlEscaped(config.localAccountUsername))</Username>")
            xml.append("      </AutoLogon>")
        }
        
        if !config.firstLogonCommands.isEmpty {
            xml.append("      <FirstLogonCommands>")
            for (idx, cmd) in config.firstLogonCommands.enumerated() {
                xml.append("        <SynchronousCommand wcm:action=\"add\">")
                xml.append("          <Order>\(idx + 1)</Order>")
                xml.append("          <CommandLine>\(xmlEscaped(cmd))</CommandLine>")
                xml.append("          <Description>First Logon Command \(idx + 1)</Description>")
                xml.append("        </SynchronousCommand>")
            }
            xml.append("      </FirstLogonCommands>")
        }
        
        xml.append("    </component>")
        xml.append("  </settings>")
        xml.append("</unattend>")
        
        return xml.joined(separator: "\r\n").data(using: .utf8) ?? Data()
    }
}
