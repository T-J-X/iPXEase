import Darwin
import Foundation
import SystemConfiguration

public struct IPv4InterfaceBinding: Sendable, Equatable {
    public let interfaceName: String
    public let address: String
    public let network: String
    public let netmask: String
    public let prefixLength: Int

    public init(interfaceName: String, address: String, network: String, netmask: String, prefixLength: Int) {
        self.interfaceName = interfaceName
        self.address = address
        self.network = network
        self.netmask = netmask
        self.prefixLength = prefixLength
    }
}

public enum NetworkInterfaceLinkKind: String, Sendable, Equatable {
    case ethernet
    case wifi
    case other
}

public struct IPv4InterfaceCandidate: Sendable, Equatable {
    public var name: String
    public var address: String
    public var netmask: String
    public var isUp: Bool
    public var isRunning: Bool
    public var isLoopback: Bool
    public var linkKind: NetworkInterfaceLinkKind

    public init(
        name: String,
        address: String,
        netmask: String,
        isUp: Bool,
        isRunning: Bool,
        isLoopback: Bool,
        linkKind: NetworkInterfaceLinkKind
    ) {
        self.name = name
        self.address = address
        self.netmask = netmask
        self.isUp = isUp
        self.isRunning = isRunning
        self.isLoopback = isLoopback
        self.linkKind = linkKind
    }
}

public struct IPv4InterfaceResolver: Sendable {
    private let candidates: @Sendable () throws -> [IPv4InterfaceCandidate]

    public init() {
        self.candidates = { try Self.systemCandidates() }
    }

    public init(candidates: @escaping @Sendable () throws -> [IPv4InterfaceCandidate]) {
        self.candidates = candidates
    }

    public func resolve(interfaceName: String, address requestedAddress: String) throws -> IPv4InterfaceBinding {
        let interfacePattern = /^[A-Za-z0-9][A-Za-z0-9_.-]{0,31}$/
        guard interfaceName.wholeMatch(of: interfacePattern) != nil else {
            throw ServiceError.invalidConfiguration("The selected network interface name is invalid.")
        }
        guard Self.ipv4Value(requestedAddress) != nil else {
            throw ServiceError.invalidConfiguration("The selected interface address is not a canonical IPv4 address.")
        }
        guard let candidate = try candidates().first(where: {
            $0.name == interfaceName && $0.address == requestedAddress
        }) else {
            throw ServiceError.invalidConfiguration("The selected IPv4 address is not active on \(interfaceName).")
        }
        guard candidate.isUp, candidate.isRunning, !candidate.isLoopback else {
            throw ServiceError.invalidConfiguration("The selected interface is not active and running.")
        }
        guard candidate.linkKind == .ethernet else {
            throw ServiceError.invalidConfiguration("The supported v1 path requires a daemon-verified wired Ethernet interface.")
        }
        guard let addressValue = Self.ipv4Value(candidate.address),
              let maskValue = Self.ipv4Value(candidate.netmask) else {
            throw ServiceError.invalidConfiguration("The selected interface address or netmask is invalid.")
        }
        let inverted = ~maskValue
        guard inverted &+ 1 != 0, (inverted & (inverted &+ 1)) == 0 else {
            throw ServiceError.invalidConfiguration("The selected interface has a non-contiguous IPv4 netmask.")
        }
        let prefixLength = maskValue.nonzeroBitCount
        return IPv4InterfaceBinding(
            interfaceName: interfaceName,
            address: candidate.address,
            network: Self.ipv4String(addressValue & maskValue),
            netmask: candidate.netmask,
            prefixLength: prefixLength
        )
    }

    private static func systemCandidates() throws -> [IPv4InterfaceCandidate] {
        let linkKinds = systemLinkKinds()
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else {
            throw ServiceError.invalidConfiguration("Network interfaces could not be inspected.")
        }
        defer { freeifaddrs(head) }

        var result: [IPv4InterfaceCandidate] = []
        var cursor = head
        while let interface = cursor?.pointee {
            defer { cursor = interface.ifa_next }
            guard let addressPointer = interface.ifa_addr,
                  let maskPointer = interface.ifa_netmask,
                  Int32(addressPointer.pointee.sa_family) == AF_INET else { continue }
            let name = String(cString: interface.ifa_name)
            let flags = Int32(interface.ifa_flags)
            result.append(IPv4InterfaceCandidate(
                name: name,
                address: try numericIPv4(addressPointer),
                netmask: try numericIPv4(maskPointer),
                isUp: flags & IFF_UP != 0,
                isRunning: flags & IFF_RUNNING != 0,
                isLoopback: flags & IFF_LOOPBACK != 0,
                linkKind: linkKinds[name] ?? .other
            ))
        }
        return result
    }

    private static func systemLinkKinds() -> [String: NetworkInterfaceLinkKind] {
        guard let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] else { return [:] }
        var result: [String: NetworkInterfaceLinkKind] = [:]
        for interface in interfaces {
            guard let name = SCNetworkInterfaceGetBSDName(interface) as String? else { continue }
            let type = SCNetworkInterfaceGetInterfaceType(interface)
            if type == kSCNetworkInterfaceTypeEthernet {
                result[name] = .ethernet
            } else if type == kSCNetworkInterfaceTypeIEEE80211 {
                result[name] = .wifi
            } else {
                result[name] = .other
            }
        }
        return result
    }

    private static func numericIPv4(_ address: UnsafePointer<sockaddr>) throws -> String {
        var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        guard getnameinfo(
            address,
            socklen_t(address.pointee.sa_len),
            &hostname,
            socklen_t(hostname.count),
            nil,
            0,
            NI_NUMERICHOST
        ) == 0 else {
            throw ServiceError.invalidConfiguration("An interface address could not be decoded.")
        }
        let bytes = hostname.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func ipv4Value(_ string: String) -> UInt32? {
        var address = in_addr()
        guard string.withCString({ inet_pton(AF_INET, $0, &address) }) == 1 else { return nil }
        return UInt32(bigEndian: address.s_addr)
    }

    private static func ipv4String(_ value: UInt32) -> String {
        var address = in_addr(s_addr: value.bigEndian)
        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        _ = inet_ntop(AF_INET, &address, &buffer, socklen_t(buffer.count))
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
