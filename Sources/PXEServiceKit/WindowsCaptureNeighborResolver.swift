import Foundation

/// A read-only neighbor lookup for an explicitly authorized hardware test.
/// The caller owns the current run/profile scope and must recheck it after
/// awaiting this lookup. This is not evidence that proxyDHCP saw the client.
struct WindowsCaptureNeighborResolver: Sendable {
    private let runner: any CommandRunning
    private static let maximumOutputBytes = 4 * 1_024
    private static let maximumAttempts = 3
    private static let maximumLookupDuration: Duration = .seconds(2)

    // Retain a sentinel byte beyond the accepted bound so truncated command
    // output cannot hide a competing row after an otherwise valid first row.
    init(runner: any CommandRunning = FoundationCommandRunner(maximumCapturedBytes: 4 * 1_024 + 1)) {
        self.runner = runner
    }

    func resolve(address: String, binding: IPv4InterfaceBinding) async throws -> String? {
        try Task.checkCancellation()
        guard Self.isDirectPeer(address: address, binding: binding) else { return nil }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: Self.maximumLookupDuration)
        for attempt in 0..<Self.maximumAttempts {
            try Task.checkCancellation()
            let remaining = clock.now.duration(to: deadline)
            guard remaining > .zero else { return nil }
            let result = try await runner.run(
                executable: URL(fileURLWithPath: "/usr/sbin/arp"),
                arguments: ["-n", "-i", binding.interfaceName, address],
                timeout: min(Self.maximumLookupDuration, remaining)
            )
            try Task.checkCancellation()
            guard clock.now < deadline,
                  result.standardOutput.count <= Self.maximumOutputBytes,
                  result.standardError.count <= Self.maximumOutputBytes else { return nil }
            if result.status == 0 {
                guard result.standardError.isEmpty,
                      let output = String(data: result.standardOutput, encoding: .utf8) else { return nil }
                switch Self.parse(output, address: address, interfaceName: binding.interfaceName) {
                case .found(let mac): return mac
                case .invalid: return nil
                case .missing: break
                }
            }
            if attempt + 1 < Self.maximumAttempts {
                let delay = min(Duration.milliseconds(100), clock.now.duration(to: deadline))
                guard delay > .zero else { return nil }
                try await Task.sleep(for: delay)
            }
        }
        return nil
    }

    private enum Lookup {
        case found(String)
        case missing
        case invalid
    }

    /// Accept one complete ordinary Ethernet row, not a free-floating MAC
    /// token, a static/proxy entry, or a second row with competing authority.
    private static func parse(_ output: String, address: String, interfaceName: String) -> Lookup {
        guard output.utf8.count <= maximumOutputBytes,
              !output.contains("\0") else { return .invalid }
        let lines = output.split(whereSeparator: { $0.isNewline })
            .filter { !$0.allSatisfy(\.isWhitespace) }
        guard !lines.isEmpty else { return .missing }
        guard lines.count == 1 else { return .invalid }
        let fields = lines[0].split(whereSeparator: { $0 == " " || $0 == "\t" })
        guard fields.count >= 6,
              fields[0] == "?", fields[1] == "(\(address))", fields[2] == "at",
              fields[4] == "on", fields[5] == Substring(interfaceName) else { return .invalid }
        let suffix = Array(fields.dropFirst(6)).map(String.init)
        guard suffix.isEmpty || suffix == ["ifscope"] || suffix == ["[ethernet]"]
                || suffix == ["ifscope", "[ethernet]"] else { return .invalid }
        if fields[3] == "(incomplete)" { return .missing }
        guard let mac = canonicalUnicastMAC(fields[3]) else { return .invalid }
        return .found(mac)
    }

    private static func canonicalUnicastMAC(_ value: Substring) -> String? {
        let octets = value.split(separator: ":", omittingEmptySubsequences: false)
        guard octets.count == 6 else { return nil }
        var bytes: [UInt8] = []
        for octet in octets {
            guard (1...2).contains(octet.utf8.count), octet.utf8.allSatisfy({
                (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
            }), let byte = UInt8(octet, radix: 16) else { return nil }
            bytes.append(byte)
        }
        guard bytes[0] & 1 == 0, bytes.contains(where: { $0 != 0 }) else { return nil }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    private static func isDirectPeer(address: String, binding: IPv4InterfaceBinding) -> Bool {
        let interface = Array(binding.interfaceName.utf8)
        guard (1...32).contains(interface.count),
              interface.allSatisfy({ (48...57).contains($0) || (65...90).contains($0)
                || (97...122).contains($0) || $0 == 45 || $0 == 46 || $0 == 95 }),
              interface.first != 45, interface.first != 46, interface.first != 95,
              (1...30).contains(binding.prefixLength),
              let peer = ipv4(address), let server = ipv4(binding.address),
              let network = ipv4(binding.network), let mask = ipv4(binding.netmask),
              mask.nonzeroBitCount == binding.prefixLength else { return false }
        let inverse = ~mask
        guard inverse & (inverse &+ 1) == 0,
              server & mask == network, peer & mask == network,
              server != network, server != (network | inverse),
              peer != server, peer != network, peer != (network | inverse) else { return false }
        let firstOctet = peer >> 24
        let serverFirstOctet = server >> 24
        return firstOctet > 0 && firstOctet < 224 && firstOctet != 127
            && serverFirstOctet > 0 && serverFirstOctet < 224 && serverFirstOctet != 127
    }

    private static func ipv4(_ value: String) -> UInt32? {
        let octets = value.split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4 else { return nil }
        var result: UInt32 = 0
        for octet in octets {
            guard (1...3).contains(octet.utf8.count),
                  octet.utf8.allSatisfy({ (48...57).contains($0) }),
                  let byte = UInt8(octet), String(byte) == String(octet) else { return nil }
            result = (result << 8) | UInt32(byte)
        }
        return result
    }
}
