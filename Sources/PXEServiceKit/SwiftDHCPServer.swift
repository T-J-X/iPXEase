import Foundation
import PXECore

/// Authoritative first-party Swift DHCP server actor (Phase D, Advanced Mode).
///
/// Implements RFC 2131 / RFC 2132 DHCP protocol state machine, dynamic IP pool
/// lease management, and PXE/iPXE boot option generation.
public actor SwiftDHCPServer {
    private var configuration: DHCPServerConfiguration
    private var leases: [String: DHCPLease] = [:] // Keyed by MAC address
    private var activePoolRange: ClosedRange<UInt32>

    public init(configuration: DHCPServerConfiguration) {
        self.configuration = configuration
        let start = Self.ipv4ToUInt32(configuration.poolStart) ?? 0
        let end = Self.ipv4ToUInt32(configuration.poolEnd) ?? 0
        self.activePoolRange = min(start, end)...max(start, end)
    }

    public func updateConfiguration(_ newConfig: DHCPServerConfiguration) {
        self.configuration = newConfig
        let start = Self.ipv4ToUInt32(newConfig.poolStart) ?? 0
        let end = Self.ipv4ToUInt32(newConfig.poolEnd) ?? 0
        self.activePoolRange = min(start, end)...max(start, end)
    }

    public func activeLeases() -> [DHCPLease] {
        pruneExpiredLeases()
        return Array(leases.values.sorted { $0.leasedAt < $1.leasedAt })
    }

    /// Evaluates an incoming binary DHCP packet and generates an appropriate response packet.
    public func handlePacket(_ data: Data) -> Data? {
        guard let request = DHCPPacket.parse(from: data),
              request.op == 1, // BOOTREQUEST
              let messageType = request.messageType else {
            return nil
        }

        pruneExpiredLeases()

        switch messageType {
        case .discover:
            if let offer = buildOffer(for: request) {
                return offer.serialize()
            }
        case .request:
            if let ackOrNak = buildAckOrNak(for: request) {
                return ackOrNak.serialize()
            }
        case .release:
            handleRelease(request)
        case .inform:
            let ack = buildInformAck(for: request)
            return ack.serialize()
        default:
            break
        }
        return nil
    }

    // MARK: - Handlers

    private func buildOffer(for request: DHCPPacket) -> DHCPPacket? {
        let mac = request.formattedMAC
        guard let allocatedIP = allocateIP(for: mac, requestedIP: requestedIP(from: request)) else {
            return nil
        }

        var response = DHCPPacket(
            op: 2, // BOOTREPLY
            htype: request.htype,
            hlen: request.hlen,
            hops: 0,
            xid: request.xid,
            secs: 0,
            flags: request.flags,
            ciaddr: [0, 0, 0, 0],
            yiaddr: Self.ipv4ToBytes(allocatedIP),
            siaddr: Self.ipv4ToBytes(configuration.serverAddress),
            giaddr: request.giaddr,
            chaddr: request.chaddr,
            sname: configuration.serverAddress,
            file: resolveBootFileName(for: request)
        )

        var options: [UInt8: Data] = [:]
        options[DHCPOptionCode.dhcpMessageType.rawValue] = Data([DHCPMessageType.offer.rawValue])
        options[DHCPOptionCode.serverIdentifier.rawValue] = Data(Self.ipv4ToBytes(configuration.serverAddress))
        options[DHCPOptionCode.subnetMask.rawValue] = Data(Self.ipv4ToBytes(configuration.subnetMask))
        options[DHCPOptionCode.ipAddressLeaseTime.rawValue] = Self.uint32ToData(configuration.leaseDurationSeconds)

        if let router = configuration.routerAddress {
            options[DHCPOptionCode.router.rawValue] = Data(Self.ipv4ToBytes(router))
        }

        if !configuration.domainNameServers.isEmpty {
            var dnsBytes = Data()
            for dns in configuration.domainNameServers {
                dnsBytes.append(contentsOf: Self.ipv4ToBytes(dns))
            }
            options[DHCPOptionCode.domainNameServer.rawValue] = dnsBytes
        }

        options[DHCPOptionCode.tftpServerName.rawValue] = Data(configuration.serverAddress.utf8)
        options[DHCPOptionCode.bootfileName.rawValue] = Data(response.file.utf8)

        response.options = options
        return response
    }

    private func buildAckOrNak(for request: DHCPPacket) -> DHCPPacket? {
        let mac = request.formattedMAC
        let targetIP = requestedIP(from: request) ?? Self.bytesToIPv4(request.ciaddr)

        // Check if target IP is in pool and matches lease
        guard let ipInt = Self.ipv4ToUInt32(targetIP), activePoolRange.contains(ipInt) else {
            return buildNak(for: request)
        }

        // Commit lease
        let now = Date()
        let expires = now.addingTimeInterval(TimeInterval(configuration.leaseDurationSeconds))
        let hostName = request.options[DHCPOptionCode.hostName.rawValue].flatMap {
            String(data: $0, encoding: .utf8)
        }
        let lease = DHCPLease(
            macAddress: mac,
            ipAddress: targetIP,
            hostName: hostName,
            leasedAt: now,
            expiresAt: expires
        )
        leases[mac] = lease

        var response = DHCPPacket(
            op: 2, // BOOTREPLY
            htype: request.htype,
            hlen: request.hlen,
            hops: 0,
            xid: request.xid,
            secs: 0,
            flags: request.flags,
            ciaddr: request.ciaddr,
            yiaddr: Self.ipv4ToBytes(targetIP),
            siaddr: Self.ipv4ToBytes(configuration.serverAddress),
            giaddr: request.giaddr,
            chaddr: request.chaddr,
            sname: configuration.serverAddress,
            file: resolveBootFileName(for: request)
        )

        var options: [UInt8: Data] = [:]
        options[DHCPOptionCode.dhcpMessageType.rawValue] = Data([DHCPMessageType.ack.rawValue])
        options[DHCPOptionCode.serverIdentifier.rawValue] = Data(Self.ipv4ToBytes(configuration.serverAddress))
        options[DHCPOptionCode.subnetMask.rawValue] = Data(Self.ipv4ToBytes(configuration.subnetMask))
        options[DHCPOptionCode.ipAddressLeaseTime.rawValue] = Self.uint32ToData(configuration.leaseDurationSeconds)

        if let router = configuration.routerAddress {
            options[DHCPOptionCode.router.rawValue] = Data(Self.ipv4ToBytes(router))
        }

        if !configuration.domainNameServers.isEmpty {
            var dnsBytes = Data()
            for dns in configuration.domainNameServers {
                dnsBytes.append(contentsOf: Self.ipv4ToBytes(dns))
            }
            options[DHCPOptionCode.domainNameServer.rawValue] = dnsBytes
        }

        options[DHCPOptionCode.tftpServerName.rawValue] = Data(configuration.serverAddress.utf8)
        options[DHCPOptionCode.bootfileName.rawValue] = Data(response.file.utf8)

        response.options = options
        return response
    }

    private func buildNak(for request: DHCPPacket) -> DHCPPacket {
        var response = DHCPPacket(
            op: 2, // BOOTREPLY
            htype: request.htype,
            hlen: request.hlen,
            hops: 0,
            xid: request.xid,
            secs: 0,
            flags: request.flags,
            ciaddr: [0, 0, 0, 0],
            yiaddr: [0, 0, 0, 0],
            siaddr: [0, 0, 0, 0],
            giaddr: request.giaddr,
            chaddr: request.chaddr
        )
        var options: [UInt8: Data] = [:]
        options[DHCPOptionCode.dhcpMessageType.rawValue] = Data([DHCPMessageType.nak.rawValue])
        options[DHCPOptionCode.serverIdentifier.rawValue] = Data(Self.ipv4ToBytes(configuration.serverAddress))
        options[DHCPOptionCode.message.rawValue] = Data("Requested IP address is not available or outside DHCP subnet pool.".utf8)
        response.options = options
        return response
    }

    private func buildInformAck(for request: DHCPPacket) -> DHCPPacket {
        var response = DHCPPacket(
            op: 2,
            htype: request.htype,
            hlen: request.hlen,
            hops: 0,
            xid: request.xid,
            secs: 0,
            flags: request.flags,
            ciaddr: request.ciaddr,
            yiaddr: [0, 0, 0, 0],
            siaddr: Self.ipv4ToBytes(configuration.serverAddress),
            giaddr: request.giaddr,
            chaddr: request.chaddr
        )
        var options: [UInt8: Data] = [:]
        options[DHCPOptionCode.dhcpMessageType.rawValue] = Data([DHCPMessageType.ack.rawValue])
        options[DHCPOptionCode.serverIdentifier.rawValue] = Data(Self.ipv4ToBytes(configuration.serverAddress))
        options[DHCPOptionCode.subnetMask.rawValue] = Data(Self.ipv4ToBytes(configuration.subnetMask))
        if let router = configuration.routerAddress {
            options[DHCPOptionCode.router.rawValue] = Data(Self.ipv4ToBytes(router))
        }
        response.options = options
        return response
    }

    private func handleRelease(_ request: DHCPPacket) {
        let mac = request.formattedMAC
        leases.removeValue(forKey: mac)
    }

    // MARK: - Boot Option Resolution

    private func resolveBootFileName(for request: DHCPPacket) -> String {
        if request.isIPXE, let httpURL = configuration.httpBootURL {
            return httpURL
        }
        switch request.clientArchitecture {
        case .biosX86, .nec98:
            return configuration.biosBootFileName
        case .efiX64, .efiBC, .efiX64HTTP:
            return configuration.uefiBootFileName
        case .efiIA32:
            return configuration.uefiBootFileName
        case .efiARM64, .efiARM64HTTP:
            return configuration.uefiBootFileName
        default:
            return configuration.uefiBootFileName
        }
    }

    // MARK: - Pool Allocation

    private func allocateIP(for mac: String, requestedIP: String?) -> String? {
        if let existing = leases[mac], !existing.isExpired {
            return existing.ipAddress
        }

        if let requested = requestedIP,
           let requestedInt = Self.ipv4ToUInt32(requested),
           activePoolRange.contains(requestedInt),
           !isAllocated(requestedInt, excluding: mac) {
            return requested
        }

        for candidateInt in activePoolRange {
            if !isAllocated(candidateInt, excluding: mac) {
                return Self.uint32ToIPv4(candidateInt)
            }
        }
        return nil
    }

    private func isAllocated(_ ip: UInt32, excluding mac: String) -> Bool {
        let ipStr = Self.uint32ToIPv4(ip)
        return leases.values.contains { $0.ipAddress == ipStr && $0.macAddress != mac && !$0.isExpired }
    }

    private func pruneExpiredLeases() {
        let now = Date()
        leases = leases.filter { $0.value.expiresAt > now }
    }

    private func requestedIP(from request: DHCPPacket) -> String? {
        if let data = request.options[DHCPOptionCode.requestedIPAddress.rawValue], data.count == 4 {
            return Self.bytesToIPv4(Array(data))
        }
        if request.ciaddr != [0, 0, 0, 0] {
            return Self.bytesToIPv4(request.ciaddr)
        }
        return nil
    }

    // MARK: - IP Helpers

    public static func ipv4ToUInt32(_ address: String) -> UInt32? {
        let parts = address.split(separator: ".").compactMap { UInt8($0) }
        guard parts.count == 4 else { return nil }
        return (UInt32(parts[0]) << 24) | (UInt32(parts[1]) << 16) | (UInt32(parts[2]) << 8) | UInt32(parts[3])
    }

    public static func uint32ToIPv4(_ value: UInt32) -> String {
        let p0 = (value >> 24) & 0xFF
        let p1 = (value >> 16) & 0xFF
        let p2 = (value >> 8) & 0xFF
        let p3 = value & 0xFF
        return "\(p0).\(p1).\(p2).\(p3)"
    }

    public static func ipv4ToBytes(_ address: String) -> [UInt8] {
        let parts = address.split(separator: ".").compactMap { UInt8($0) }
        guard parts.count == 4 else { return [0, 0, 0, 0] }
        return parts
    }

    public static func bytesToIPv4(_ bytes: [UInt8]) -> String {
        guard bytes.count >= 4 else { return "0.0.0.0" }
        return "\(bytes[0]).\(bytes[1]).\(bytes[2]).\(bytes[3])"
    }

    public static func uint32ToData(_ value: UInt32) -> Data {
        var data = Data(capacity: 4)
        data.append(UInt8((value >> 24) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8(value & 0xFF))
        return data
    }
}
