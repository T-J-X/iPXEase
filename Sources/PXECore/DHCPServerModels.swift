import Foundation

/// Standard DHCP message types (RFC 2131 Section 3.1).
public enum DHCPMessageType: UInt8, Codable, CaseIterable, Sendable {
    case discover = 1
    case offer = 2
    case request = 3
    case decline = 4
    case ack = 5
    case nak = 6
    case release = 7
    case inform = 8
}

/// Known client processor architecture types (RFC 4578 / IANA Option 93).
public enum DHCPClientArchitecture: UInt16, Codable, CaseIterable, Sendable {
    case biosX86 = 0
    case nec98 = 1
    case efiIA32 = 6
    case efiBC = 7
    case efiXscale = 8
    case efiX64 = 9
    case efiARM32 = 10
    case efiARM64 = 11
    case efiHTTP = 15
    case efiX64HTTP = 16
    case efiARM64HTTP = 19
    case unknown = 65535
}

/// Standard DHCP option codes (RFC 2132, RFC 4578).
public enum DHCPOptionCode: UInt8, Sendable {
    case pad = 0
    case subnetMask = 1
    case timeOffset = 2
    case router = 3
    case timeServer = 4
    case nameServer = 5
    case domainNameServer = 6
    case logServer = 7
    case hostName = 12
    case domainName = 15
    case broadcastAddress = 28
    case requestedIPAddress = 50
    case ipAddressLeaseTime = 51
    case optionOverload = 52
    case dhcpMessageType = 53
    case serverIdentifier = 54
    case parameterRequestList = 55
    case message = 56
    case maxDHCPMessageSize = 57
    case renewalTimeValue = 58
    case rebindingTimeValue = 59
    case vendorClassIdentifier = 60
    case clientIdentifier = 61
    case tftpServerName = 66
    case bootfileName = 67
    case clientSystemArchitecture = 93
    case ipxeSignature = 175
    case end = 255
}

/// Represents an active IP lease issued by the DHCP server.
public struct DHCPLease: Codable, Hashable, Sendable, Identifiable {
    public var id: String { macAddress }
    public var macAddress: String
    public var ipAddress: String
    public var hostName: String?
    public var leasedAt: Date
    public var expiresAt: Date

    public init(
        macAddress: String,
        ipAddress: String,
        hostName: String? = nil,
        leasedAt: Date = Date(),
        expiresAt: Date
    ) {
        self.macAddress = macAddress.lowercased()
        self.ipAddress = ipAddress
        self.hostName = hostName
        self.leasedAt = leasedAt
        self.expiresAt = expiresAt
    }

    public var isExpired: Bool {
        Date() >= expiresAt
    }
}

/// Configuration parameters for the authoritative first-party Swift DHCP server.
public struct DHCPServerConfiguration: Codable, Hashable, Sendable {
    public var serverAddress: String
    public var subnetMask: String
    public var routerAddress: String?
    public var domainNameServers: [String]
    public var poolStart: String
    public var poolEnd: String
    public var leaseDurationSeconds: UInt32
    public var biosBootFileName: String
    public var uefiBootFileName: String
    public var httpBootURL: String?

    public init(
        serverAddress: String,
        subnetMask: String = "255.255.255.0",
        routerAddress: String? = nil,
        domainNameServers: [String] = ["1.1.1.1", "8.8.8.8"],
        poolStart: String,
        poolEnd: String,
        leaseDurationSeconds: UInt32 = 43200, // 12 hours
        biosBootFileName: String = "undionly.kpxe",
        uefiBootFileName: String = "ipxe-unsigned.efi",
        httpBootURL: String? = nil
    ) {
        self.serverAddress = serverAddress
        self.subnetMask = subnetMask
        self.routerAddress = routerAddress
        self.domainNameServers = domainNameServers
        self.poolStart = poolStart
        self.poolEnd = poolEnd
        self.leaseDurationSeconds = leaseDurationSeconds
        self.biosBootFileName = biosBootFileName
        self.uefiBootFileName = uefiBootFileName
        self.httpBootURL = httpBootURL
    }
}

/// Binary DHCP Packet representation conforming to RFC 2131.
public struct DHCPPacket: Sendable, Equatable {
    public static let magicCookie: [UInt8] = [0x63, 0x82, 0x53, 0x63]
    public static let minimumPacketSize = 240

    public var op: UInt8               // 1 = BOOTREQUEST, 2 = BOOTREPLY
    public var htype: UInt8            // 1 = Ethernet (10Mb)
    public var hlen: UInt8             // 6 for MAC-48
    public var hops: UInt8
    public var xid: UInt32             // Transaction ID
    public var secs: UInt16
    public var flags: UInt16           // Broadcast bit = 0x8000
    public var ciaddr: [UInt8]         // Client IP address (4 bytes)
    public var yiaddr: [UInt8]         // "Your" (client) IP address (4 bytes)
    public var siaddr: [UInt8]         // Next server IP address (4 bytes)
    public var giaddr: [UInt8]         // Relay agent IP address (4 bytes)
    public var chaddr: [UInt8]         // Client hardware address (16 bytes)
    public var sname: String           // Server host name (64 bytes null-terminated)
    public var file: String            // Boot file name (128 bytes null-terminated)
    public var options: [UInt8: Data]  // Decoded TLV options

    public init(
        op: UInt8 = 1,
        htype: UInt8 = 1,
        hlen: UInt8 = 6,
        hops: UInt8 = 0,
        xid: UInt32 = 0,
        secs: UInt16 = 0,
        flags: UInt16 = 0,
        ciaddr: [UInt8] = [0, 0, 0, 0],
        yiaddr: [UInt8] = [0, 0, 0, 0],
        siaddr: [UInt8] = [0, 0, 0, 0],
        giaddr: [UInt8] = [0, 0, 0, 0],
        chaddr: [UInt8] = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        sname: String = "",
        file: String = "",
        options: [UInt8: Data] = [:]
    ) {
        self.op = op
        self.htype = htype
        self.hlen = hlen
        self.hops = hops
        self.xid = xid
        self.secs = secs
        self.flags = flags
        self.ciaddr = ciaddr
        self.yiaddr = yiaddr
        self.siaddr = siaddr
        self.giaddr = giaddr
        self.chaddr = chaddr
        self.sname = sname
        self.file = file
        self.options = options
    }

    /// Formatted MAC address (e.g. "00:1a:2b:3c:4d:5e").
    public var formattedMAC: String {
        let length = Int(min(hlen, 16))
        return chaddr.prefix(length).map { String(format: "%02x", $0) }.joined(separator: ":")
    }

    /// Extracted DHCP message type from Option 53.
    public var messageType: DHCPMessageType? {
        guard let data = options[DHCPOptionCode.dhcpMessageType.rawValue],
              let first = data.first else { return nil }
        return DHCPMessageType(rawValue: first)
    }

    /// Extracted Client Architecture from Option 93.
    public var clientArchitecture: DHCPClientArchitecture {
        guard let data = options[DHCPOptionCode.clientSystemArchitecture.rawValue],
              data.count >= 2 else { return .biosX86 }
        let raw = UInt16(data[0]) << 8 | UInt16(data[1])
        return DHCPClientArchitecture(rawValue: raw) ?? .unknown
    }

    /// Whether the client sent an iPXE encapsulation signature (Option 175).
    public var isIPXE: Bool {
        options[DHCPOptionCode.ipxeSignature.rawValue] != nil
    }

    /// Decodes a binary DHCP packet from wire data.
    public static func parse(from data: Data) -> DHCPPacket? {
        guard data.count >= minimumPacketSize else { return nil }

        let op = data[0]
        let htype = data[1]
        let hlen = data[2]
        let hops = data[3]

        let xid = (UInt32(data[4]) << 24) | (UInt32(data[5]) << 16) | (UInt32(data[6]) << 8) | UInt32(data[7])
        let secs = (UInt16(data[8]) << 8) | UInt16(data[9])
        let flags = (UInt16(data[10]) << 8) | UInt16(data[11])

        let ciaddr = Array(data[12..<16])
        let yiaddr = Array(data[16..<20])
        let siaddr = Array(data[20..<24])
        let giaddr = Array(data[24..<28])
        let chaddr = Array(data[28..<44])

        let snameData = data[44..<108]
        let sname = String(bytes: snameData.prefix(while: { $0 != 0 }), encoding: .utf8) ?? ""

        let fileData = data[108..<236]
        let file = String(bytes: fileData.prefix(while: { $0 != 0 }), encoding: .utf8) ?? ""

        var options: [UInt8: Data] = [:]
        if data.count >= 240 {
            let cookie = Array(data[236..<240])
            if cookie == magicCookie {
                var index = 240
                while index < data.count {
                    let code = data[index]
                    if code == DHCPOptionCode.end.rawValue {
                        break
                    }
                    if code == DHCPOptionCode.pad.rawValue {
                        index += 1
                        continue
                    }
                    guard index + 1 < data.count else { break }
                    let length = Int(data[index + 1])
                    let optionStart = index + 2
                    let optionEnd = optionStart + length
                    guard optionEnd <= data.count else { break }
                    let optionData = data.subdata(in: optionStart..<optionEnd)
                    options[code] = optionData
                    index = optionEnd
                }
            }
        }

        return DHCPPacket(
            op: op,
            htype: htype,
            hlen: hlen,
            hops: hops,
            xid: xid,
            secs: secs,
            flags: flags,
            ciaddr: ciaddr,
            yiaddr: yiaddr,
            siaddr: siaddr,
            giaddr: giaddr,
            chaddr: chaddr,
            sname: sname,
            file: file,
            options: options
        )
    }

    /// Serializes this packet to binary wire format.
    public func serialize() -> Data {
        var data = Data(capacity: 512)
        data.append(op)
        data.append(htype)
        data.append(hlen)
        data.append(hops)

        data.append(UInt8((xid >> 24) & 0xFF))
        data.append(UInt8((xid >> 16) & 0xFF))
        data.append(UInt8((xid >> 8) & 0xFF))
        data.append(UInt8(xid & 0xFF))

        data.append(UInt8((secs >> 8) & 0xFF))
        data.append(UInt8(secs & 0xFF))

        data.append(UInt8((flags >> 8) & 0xFF))
        data.append(UInt8(flags & 0xFF))

        data.append(contentsOf: ciaddr.prefix(4))
        while data.count < 16 { data.append(0) }

        data.append(contentsOf: yiaddr.prefix(4))
        while data.count < 20 { data.append(0) }

        data.append(contentsOf: siaddr.prefix(4))
        while data.count < 24 { data.append(0) }

        data.append(contentsOf: giaddr.prefix(4))
        while data.count < 28 { data.append(0) }

        data.append(contentsOf: chaddr.prefix(16))
        while data.count < 44 { data.append(0) }

        // sname (64 bytes)
        var snameBytes = Array(sname.utf8.prefix(63))
        while snameBytes.count < 64 { snameBytes.append(0) }
        data.append(contentsOf: snameBytes)

        // file (128 bytes)
        var fileBytes = Array(file.utf8.prefix(127))
        while fileBytes.count < 128 { fileBytes.append(0) }
        data.append(contentsOf: fileBytes)

        // Magic cookie
        data.append(contentsOf: Self.magicCookie)

        // Options
        for (code, value) in options.sorted(by: { $0.key < $1.key }) {
            data.append(code)
            data.append(UInt8(value.count))
            data.append(value)
        }

        // End option
        data.append(DHCPOptionCode.end.rawValue)

        // Pad to at least 300 bytes for standard compatibility
        while data.count < 300 {
            data.append(DHCPOptionCode.pad.rawValue)
        }

        return data
    }
}
