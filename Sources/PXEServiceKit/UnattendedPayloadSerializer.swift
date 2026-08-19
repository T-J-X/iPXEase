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
        }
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
        lines.append("    password: \"$6$exDY1mhS4KUYCE/2$z38jtum1NhF.uJ0r/R33EaH/L0R8n.65e/jLioOotWd/4Tz2Vp8OqL9iL85Zp5z1x300kS4K.7J.0n1fX8oP11\"") // ubuntu
        lines.append("    realname: Ubuntu User")
        lines.append("  ssh:")
        lines.append("    install-server: true")
        lines.append("    allow-pw: true")
        if !config.additionalPackages.isEmpty {
            lines.append("  packages:")
            for pkg in config.additionalPackages {
                lines.append("    - \(pkg)")
            }
        }
        lines.append("  shutdown: reboot")
        lines.append("  late-commands:")
        lines.append("    - \"echo 'PXE_INSTALL_SUCCESS' > /target/etc/pxease-installed\"")
        lines.append("  user-data:")
        lines.append("    disable_root: false")
        
        return lines.joined(separator: "\n").data(using: .utf8) ?? Data()
    }
}

