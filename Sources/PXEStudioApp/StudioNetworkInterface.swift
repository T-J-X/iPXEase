import Darwin
import Foundation
import SystemConfiguration

struct StudioNetworkInterface: Identifiable, Hashable, Sendable {
    var id: String { name }
    let name: String
    let displayName: String
    let address: String

    var menuTitle: String {
        displayName.localizedCaseInsensitiveContains(name)
            ? displayName
            : "\(displayName) (\(name))"
    }
}

enum StudioNetworkInterfaceDiscovery {
    /// Returns active IPv4 Ethernet interfaces only. Wi-Fi is deliberately
    /// excluded because firmware Wi-Fi PXE is outside the supported product.
    static func activeWiredInterfaces() -> [StudioNetworkInterface] {
        let addresses = activeIPv4Addresses()
        let interfaces = SCNetworkInterfaceCopyAll() as NSArray
        var result: [StudioNetworkInterface] = []

        for case let networkInterface as SCNetworkInterface in interfaces {
            guard SCNetworkInterfaceGetInterfaceType(networkInterface).map({ $0 as String }) == kSCNetworkInterfaceTypeEthernet as String,
                  let name = SCNetworkInterfaceGetBSDName(networkInterface).map({ $0 as String }),
                  let address = addresses[name] else { continue }
            let displayName = SCNetworkInterfaceGetLocalizedDisplayName(networkInterface)
                .map { $0 as String } ?? name
            result.append(StudioNetworkInterface(name: name, displayName: displayName, address: address))
        }

        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func activeIPv4Addresses() -> [String: String] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let first else { return [:] }
        defer { freeifaddrs(first) }

        var result: [String: String] = [:]
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let interface = cursor {
            defer { cursor = interface.pointee.ifa_next }
            guard let address = interface.pointee.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_INET) else { continue }
            let flags = Int32(interface.pointee.ifa_flags)
            guard flags & IFF_UP != 0,
                  flags & IFF_RUNNING != 0,
                  flags & IFF_LOOPBACK == 0 else { continue }

            let name = String(cString: interface.pointee.ifa_name)
            var ipv4 = UnsafeRawPointer(address)
                .assumingMemoryBound(to: sockaddr_in.self)
                .pointee.sin_addr
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &ipv4, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else { continue }
            let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
            result[name] = String(decoding: bytes, as: UTF8.self)
        }
        return result
    }
}
