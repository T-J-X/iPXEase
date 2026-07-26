import Foundation

public enum NetworkValueError: Error, Equatable, Sendable, CustomStringConvertible {
    case invalidIPv4Address(String)
    case invalidPrefixLength(Int)
    case nonCanonicalNetworkAddress(String, prefixLength: Int)
    case invalidMACAddress(String)

    public var description: String {
        switch self {
        case .invalidIPv4Address(let value):
            "Invalid IPv4 address: \(value)"
        case .invalidPrefixLength(let value):
            "Invalid IPv4 prefix length: \(value)"
        case .nonCanonicalNetworkAddress(let value, let prefixLength):
            "\(value) is not a /\(prefixLength) network address"
        case .invalidMACAddress(let value):
            "Invalid MAC address: \(value)"
        }
    }
}

public struct IPv4Address: Codable, Hashable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init(rawValue: String) throws {
        let parts = rawValue.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else {
            throw NetworkValueError.invalidIPv4Address(rawValue)
        }

        var octets: [UInt8] = []
        octets.reserveCapacity(4)
        for part in parts {
            guard !part.isEmpty,
                  part.allSatisfy(\.isNumber),
                  !(part.count > 1 && part.first == "0"),
                  let value = UInt8(part) else {
                throw NetworkValueError.invalidIPv4Address(rawValue)
            }
            octets.append(value)
        }
        self.rawValue = octets.map(String.init).joined(separator: ".")
    }

    public init(_ value: String) throws {
        try self.init(rawValue: value)
    }

    public var description: String { rawValue }

    public var octets: [UInt8] {
        rawValue.split(separator: ".").compactMap { UInt8($0) }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        try self.init(rawValue: container.decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    package var numericValue: UInt32 {
        octets.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    package init(numericValue: UInt32) {
        let values = [
            UInt8((numericValue >> 24) & 0xff),
            UInt8((numericValue >> 16) & 0xff),
            UInt8((numericValue >> 8) & 0xff),
            UInt8(numericValue & 0xff),
        ]
        self.rawValue = values.map(String.init).joined(separator: ".")
    }
}

public struct IPv4Subnet: Codable, Hashable, Sendable, CustomStringConvertible {
    public let networkAddress: IPv4Address
    public let prefixLength: Int

    public init(networkAddress: IPv4Address, prefixLength: Int) throws {
        guard (0...32).contains(prefixLength) else {
            throw NetworkValueError.invalidPrefixLength(prefixLength)
        }
        let mask = Self.mask(for: prefixLength)
        guard networkAddress.numericValue & mask == networkAddress.numericValue else {
            throw NetworkValueError.nonCanonicalNetworkAddress(
                networkAddress.rawValue,
                prefixLength: prefixLength
            )
        }
        self.networkAddress = networkAddress
        self.prefixLength = prefixLength
    }

    public init(cidr: String) throws {
        let parts = cidr.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, let prefix = Int(parts[1]) else {
            throw NetworkValueError.invalidIPv4Address(cidr)
        }
        try self.init(networkAddress: IPv4Address(String(parts[0])), prefixLength: prefix)
    }

    public var netmask: IPv4Address {
        IPv4Address(numericValue: Self.mask(for: prefixLength))
    }

    public var broadcastAddress: IPv4Address {
        IPv4Address(numericValue: networkAddress.numericValue | ~Self.mask(for: prefixLength))
    }

    public var description: String { "\(networkAddress.rawValue)/\(prefixLength)" }

    public func contains(_ address: IPv4Address) -> Bool {
        address.numericValue & Self.mask(for: prefixLength) == networkAddress.numericValue
    }

    private enum CodingKeys: String, CodingKey { case networkAddress, prefixLength }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            networkAddress: values.decode(IPv4Address.self, forKey: .networkAddress),
            prefixLength: values.decode(Int.self, forKey: .prefixLength)
        )
    }

    private static func mask(for prefixLength: Int) -> UInt32 {
        guard prefixLength > 0 else { return 0 }
        return UInt32.max << UInt32(32 - prefixLength)
    }
}

public struct MACAddress: Codable, Hashable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init(rawValue: String) throws {
        let normalized = rawValue.replacingOccurrences(of: "-", with: ":").uppercased()
        let parts = normalized.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 6,
              parts.allSatisfy({ part in
                  part.count == 2 && part.allSatisfy(\.isHexDigit)
              }) else {
            throw NetworkValueError.invalidMACAddress(rawValue)
        }
        self.rawValue = parts.joined(separator: ":")
    }

    public init(_ value: String) throws {
        try self.init(rawValue: value)
    }

    public var description: String { rawValue }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        try self.init(rawValue: container.decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
