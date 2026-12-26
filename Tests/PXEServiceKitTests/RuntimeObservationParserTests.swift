import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Runtime observation field boundaries")
struct RuntimeObservationParserTests {
    private let parser = DNSMasqRuntimeObservationParser()
    private let client = "02:00:00:00:00:54"
    private let address = "192.0.2.54"

    @Test("Partial event names and extended hardware addresses are ignored", arguments: [
        "DHCPDISCOVER(en7)", "DHCPOFFER(en7) 192.0.2.54", "DHCPACK(en7) 192.0.2.54"
    ])
    func requireWholeFields(event: String) {
        #expect(parser.parse("\(event) \(client)0") == nil)
        #expect(parser.parse("\(event) \(client):01") == nil)
        #expect(parser.parse("IGNORED_\(event) \(client)") == nil)
    }

    @Test("Oversized names are discarded intact while the observed client is preserved")
    func doNotPublishTruncatedHostnames() throws {
        let mac = try MACAddress(client)
        let ip = try IPv4Address(address)
        let longName = String(repeating: "a", count: 256)
        let observed = parser.parse("DHCPACK(en7) \(address) \(client) \(longName)")
        #expect(observed == .acknowledged(macAddress: mac, ipAddress: ip, hostName: nil))
    }

    @Test("Interface names, transaction IDs and whitespace remain valid field separators")
    func acceptCompleteObservations() throws {
        let mac = try MACAddress(client)
        let ip = try IPv4Address(address)
        #expect(parser.parse("dnsmasq-dhcp: 417 DHCPDISCOVER(en7) \(client) via en7") == .discovered(
            macAddress: mac
        ))
        #expect(parser.parse("dnsmasq-dhcp:DHCPOFFER \(address) \(client)") == .offered(
            macAddress: mac, ipAddress: ip
        ))
        #expect(parser.parse("DHCPACK(en7) \(address) \(client)\tdeploy-14.local") == .acknowledged(
            macAddress: mac, ipAddress: ip, hostName: "deploy-14.local"
        ))
        #expect(parser.parse("DHCPACK \(address) \(client)") == .acknowledged(
            macAddress: mac, ipAddress: ip, hostName: nil
        ))
    }

    @Test("The parser counts nonempty source lines even when some records are ignored")
    func boundedMixedRecords() throws {
        let input = ["", "ignored", "DHCPDISCOVER(en7) \(client)", "", "ignored", "ignored"]
            .joined(separator: "\r\n")
        let mac = try MACAddress(client)
        #expect(parser.parseBounded(input, maximumLineCount: 2) == [
            .discovered(macAddress: mac), .gap(droppedOutputCount: 2)
        ])
    }
}
