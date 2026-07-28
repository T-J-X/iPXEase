import Foundation
import Testing
@testable import PXEServiceKit

@Suite("Unsupported capability claims")
struct CapabilityClaimTests {
    @Test("proxy DHCP defaults to the non-Secure-Boot UEFI chain")
    func proxyDHCPDefaultsFailClosed() throws {
        let configuration = ProxyDHCPConfiguration(
            interfaceName: "en7",
            subnetNetwork: "192.168.50.0",
            subnetMask: "255.255.255.0",
            serverAddress: "192.168.50.2",
            tftpRoot: URL(fileURLWithPath: "/private/var/lib/pxestudio/tftp")
        )

        #expect(!configuration.secureBootEnabled)
        #expect(configuration.uefiBootstrap == "snponly-unsigned.efi")
        let rendered = try DNSMasqConfigurationRenderer().render(configuration)
        #expect(rendered.contains("snponly-unsigned.efi"))
        #expect(!rendered.contains("shimx64.efi"))
    }

    @Test("proxy DHCP refuses an unqualified Secure Boot request")
    func proxyDHCPRejectsSecureBoot() {
        let configuration = ProxyDHCPConfiguration(
            interfaceName: "en7",
            subnetNetwork: "192.168.50.0",
            subnetMask: "255.255.255.0",
            serverAddress: "192.168.50.2",
            tftpRoot: URL(fileURLWithPath: "/private/var/lib/pxestudio/tftp"),
            uefiBootstrap: "shimx64.efi",
            secureBootEnabled: true
        )

        #expect(throws: ServiceError.self) {
            try DNSMasqConfigurationRenderer().render(configuration)
        }
    }
}
