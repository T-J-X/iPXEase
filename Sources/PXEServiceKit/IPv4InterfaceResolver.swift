import Darwin
import Foundation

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

public struct IPv4InterfaceResolver: Sendable {
    public init() {}

    public func resolve(interfaceName: String, address requestedAddress: String) throws -> IPv4InterfaceBinding {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else {
            throw ServiceError.invalidConfiguration("Network interfaces could not be inspected.")
        }
        defer { freeifaddrs(head) }

        var cursor = head
        while let interface = cursor?.pointee {
            defer { cursor = interface.ifa_next }
            guard String(cString: interface.ifa_name) == interfaceName,
                  let addressPointer = interface.ifa_addr,
                  let maskPointer = interface.ifa_netmask,
                  Int32(addressPointer.pointee.sa_family) == AF_INET else { continue }

            let address = try numericIPv4(addressPointer)
            guard address == requestedAddress else { continue }
            let netmask = try numericIPv4(maskPointer)
            guard let addressValue = ipv4Value(address), let maskValue = ipv4Value(netmask) else { continue }
            let inverted = ~maskValue
            guard inverted &+ 1 != 0, (inverted & (inverted &+ 1)) == 0 else {
                throw ServiceError.invalidConfiguration("The selected interface has a non-contiguous IPv4 netmask.")
            }
            let prefixLength = maskValue.nonzeroBitCount
            let network = ipv4String(addressValue & maskValue)
            return IPv4InterfaceBinding(
                interfaceName: interfaceName,
                address: address,
                network: network,
                netmask: netmask,
                prefixLength: prefixLength
            )
        }
        throw ServiceError.invalidConfiguration("The selected IPv4 address is not active on \(interfaceName).")
    }

    private func numericIPv4(_ address: UnsafePointer<sockaddr>) throws -> String {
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

    private func ipv4Value(_ string: String) -> UInt32? {
        var address = in_addr()
        guard string.withCString({ inet_pton(AF_INET, $0, &address) }) == 1 else { return nil }
        return UInt32(bigEndian: address.s_addr)
    }

    private func ipv4String(_ value: UInt32) -> String {
        var address = in_addr(s_addr: value.bigEndian)
        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        _ = inet_ntop(AF_INET, &address, &buffer, socklen_t(buffer.count))
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
