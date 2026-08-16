import Foundation
import Testing
@testable import PXEServiceKit
import PXECore

@Suite("First-Party Swift DHCP Server", .serialized)
struct SwiftDHCPServerTests {
    private func makeServer() -> SwiftDHCPServer {
        let config = DHCPServerConfiguration(
            serverAddress: "192.168.1.10",
            subnetMask: "255.255.255.0",
            routerAddress: "192.168.1.1",
            domainNameServers: ["1.1.1.1", "8.8.8.8"],
            poolStart: "192.168.1.100",
            poolEnd: "192.168.1.110",
            leaseDurationSeconds: 3600,
            biosBootFileName: "undionly.kpxe",
            uefiBootFileName: "ipxe-unsigned.efi",
            httpBootURL: "http://192.168.1.10:8080/boot/menu.ipxe"
        )
        return SwiftDHCPServer(configuration: config)
    }

    private func makeDiscoverPacket(
        mac: [UInt8] = [0x52, 0x54, 0x00, 0x12, 0x34, 0x56],
        xid: UInt32 = 0x12345678,
        arch: UInt16? = nil,
        isIPXE: Bool = false
    ) -> DHCPPacket {
        var chaddr = mac
        while chaddr.count < 16 { chaddr.append(0) }

        var options: [UInt8: Data] = [:]
        options[DHCPOptionCode.dhcpMessageType.rawValue] = Data([DHCPMessageType.discover.rawValue])

        if let arch {
            let archBytes = Data([UInt8((arch >> 8) & 0xFF), UInt8(arch & 0xFF)])
            options[DHCPOptionCode.clientSystemArchitecture.rawValue] = archBytes
        }

        if isIPXE {
            options[DHCPOptionCode.ipxeSignature.rawValue] = Data([1, 2, 3])
        }

        return DHCPPacket(
            op: 1,
            htype: 1,
            hlen: UInt8(mac.count),
            hops: 0,
            xid: xid,
            secs: 0,
            flags: 0x8000, // broadcast
            chaddr: chaddr,
            options: options
        )
    }

    private func makeRequestPacket(
        mac: [UInt8] = [0x52, 0x54, 0x00, 0x12, 0x34, 0x56],
        requestedIP: String,
        serverIP: String = "192.168.1.10",
        xid: UInt32 = 0x12345678
    ) -> DHCPPacket {
        var chaddr = mac
        while chaddr.count < 16 { chaddr.append(0) }

        var options: [UInt8: Data] = [:]
        options[DHCPOptionCode.dhcpMessageType.rawValue] = Data([DHCPMessageType.request.rawValue])
        options[DHCPOptionCode.serverIdentifier.rawValue] = Data(SwiftDHCPServer.ipv4ToBytes(serverIP))
        options[DHCPOptionCode.requestedIPAddress.rawValue] = Data(SwiftDHCPServer.ipv4ToBytes(requestedIP))

        return DHCPPacket(
            op: 1,
            htype: 1,
            hlen: UInt8(mac.count),
            xid: xid,
            chaddr: chaddr,
            options: options
        )
    }

    @Test("DHCP packet round-trips serialize and parse")
    func packetSerialization() {
        let original = makeDiscoverPacket(arch: 9)
        let wireData = original.serialize()
        #expect(wireData.count >= 300)

        let parsed = DHCPPacket.parse(from: wireData)
        #expect(parsed != nil)
        #expect(parsed?.op == 1)
        #expect(parsed?.xid == original.xid)
        #expect(parsed?.messageType == .discover)
        #expect(parsed?.clientArchitecture == .efiX64)
        #expect(parsed?.formattedMAC == "52:54:00:12:34:56")
    }

    @Test("DHCP server responds to DISCOVER with DHCPOFFER and allocated pool IP")
    func discoverOffersPoolIP() async {
        let server = makeServer()
        let discover = makeDiscoverPacket(arch: 0) // BIOS
        let responseData = await server.handlePacket(discover.serialize())

        #expect(responseData != nil)
        guard let responseData, let offer = DHCPPacket.parse(from: responseData) else { return }

        #expect(offer.op == 2) // BOOTREPLY
        #expect(offer.messageType == .offer)
        #expect(offer.xid == discover.xid)

        let offeredIP = SwiftDHCPServer.bytesToIPv4(offer.yiaddr)
        #expect(offeredIP == "192.168.1.100")
        #expect(offer.file == "undionly.kpxe") // BIOS boot file
    }

    @Test("DHCP server offers UEFI boot file for EFI x64 architecture")
    func discoverOffersUEFIBootFile() async {
        let server = makeServer()
        let discover = makeDiscoverPacket(arch: 9) // EFI x64
        let responseData = await server.handlePacket(discover.serialize())

        #expect(responseData != nil)
        guard let responseData, let offer = DHCPPacket.parse(from: responseData) else { return }

        #expect(offer.file == "ipxe-unsigned.efi")
    }

    @Test("DHCP server chains directly to HTTP URL when client presents iPXE option 175")
    func discoverChainsHTTPForIPXE() async {
        let server = makeServer()
        let discover = makeDiscoverPacket(isIPXE: true)
        let responseData = await server.handlePacket(discover.serialize())

        #expect(responseData != nil)
        guard let responseData, let offer = DHCPPacket.parse(from: responseData) else { return }

        #expect(offer.file == "http://192.168.1.10:8080/boot/menu.ipxe")
    }

    @Test("DHCP server commits lease on REQUEST and replies with DHCPACK")
    func requestCommitsLease() async {
        let server = makeServer()
        let request = makeRequestPacket(requestedIP: "192.168.1.105")
        let responseData = await server.handlePacket(request.serialize())

        #expect(responseData != nil)
        guard let responseData, let ack = DHCPPacket.parse(from: responseData) else { return }

        #expect(ack.op == 2)
        #expect(ack.messageType == .ack)
        #expect(SwiftDHCPServer.bytesToIPv4(ack.yiaddr) == "192.168.1.105")

        let activeLeases = await server.activeLeases()
        #expect(activeLeases.count == 1)
        #expect(activeLeases.first?.ipAddress == "192.168.1.105")
        #expect(activeLeases.first?.macAddress == "52:54:00:12:34:56")
    }

    @Test("DHCP server sends NAK when requested IP is outside pool")
    func requestOutOfPoolRepliesNAK() async {
        let server = makeServer()
        let request = makeRequestPacket(requestedIP: "10.0.0.99")
        let responseData = await server.handlePacket(request.serialize())

        #expect(responseData != nil)
        guard let responseData, let nak = DHCPPacket.parse(from: responseData) else { return }

        #expect(nak.op == 2)
        #expect(nak.messageType == .nak)
    }

    @Test("DHCP server releases lease on RELEASE")
    func releaseRemovesLease() async {
        let server = makeServer()
        let request = makeRequestPacket(requestedIP: "192.168.1.105")
        _ = await server.handlePacket(request.serialize())

        var leases = await server.activeLeases()
        #expect(leases.count == 1)

        var release = request
        release.options[DHCPOptionCode.dhcpMessageType.rawValue] = Data([DHCPMessageType.release.rawValue])
        _ = await server.handlePacket(release.serialize())

        leases = await server.activeLeases()
        #expect(leases.isEmpty)
    }
}
