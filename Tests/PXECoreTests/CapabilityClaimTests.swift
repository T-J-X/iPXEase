import Foundation
import Testing
@testable import PXECore

@Suite("Unsupported capability configuration")
struct CoreCapabilityClaimTests {
    @Test("Secure Boot defaults to disabled and missing legacy evidence fails closed")
    func secureBootConfigurationDefaultsFailClosed() throws {
        let configuration = try ServerConfiguration(
            interfaceName: "en7",
            subnet: IPv4Subnet(cidr: "192.168.50.0/24"),
            serverAddress: IPv4Address("192.168.50.2"),
            libraryRootPath: "/private/var/lib/pxestudio/library",
            tftpRootPath: "/private/var/lib/pxestudio/tftp"
        )
        #expect(!configuration.secureBootEnabled)

        var encoded = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(configuration)) as? [String: Any]
        )
        encoded.removeValue(forKey: "secureBootEnabled")
        let legacyData = try JSONSerialization.data(withJSONObject: encoded)
        let legacy = try JSONDecoder().decode(ServerConfiguration.self, from: legacyData)
        #expect(!legacy.secureBootEnabled)
    }
}
