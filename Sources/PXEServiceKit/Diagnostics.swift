import Darwin
import Foundation

public enum DiagnosticSeverity: String, Codable, Sendable, Comparable {
    case information
    case warning
    case error

    public static func < (lhs: DiagnosticSeverity, rhs: DiagnosticSeverity) -> Bool {
        let order: [Self] = [.information, .warning, .error]
        return order.firstIndex(of: lhs)! < order.firstIndex(of: rhs)!
    }
}

public struct BackendDiagnostic: Codable, Identifiable, Sendable, Equatable {
    public let id: String
    public var title: String
    public var detail: String
    public var severity: DiagnosticSeverity
    public var remediation: String?

    public init(id: String, title: String, detail: String, severity: DiagnosticSeverity, remediation: String? = nil) {
        self.id = id
        self.title = title
        self.detail = detail
        self.severity = severity
        self.remediation = remediation
    }
}

public struct NetworkInterfaceInfo: Codable, Identifiable, Sendable, Equatable {
    public var id: String { name }
    public var name: String
    public var ipv4Addresses: [String]
    public var isUp: Bool
    public var isLoopback: Bool

    public init(name: String, ipv4Addresses: [String], isUp: Bool, isLoopback: Bool) {
        self.name = name
        self.ipv4Addresses = ipv4Addresses
        self.isUp = isUp
        self.isLoopback = isLoopback
    }
}

public struct DiagnosticConfiguration: Sendable {
    public var selectedInterface: String?
    public var requiredPorts: [PortProbe]
    /// Ports already owned by PXEase's supervised service stack. These are
    /// healthy while the server is running and must not be reported as an
    /// unrelated conflict by an online diagnostics refresh.
    public var ownedPorts: Set<PortProbe>
    public var dnsmasqExecutable: URL
    public var libraryRoot: URL?

    public init(
        selectedInterface: String? = nil,
        requiredPorts: [PortProbe] = [.udp(67), .udp(69), .udp(4011), .tcp(8080)],
        ownedPorts: Set<PortProbe> = [],
        dnsmasqExecutable: URL = URL(fileURLWithPath: "/opt/homebrew/sbin/dnsmasq"),
        libraryRoot: URL? = nil
    ) {
        self.selectedInterface = selectedInterface
        self.requiredPorts = requiredPorts
        self.ownedPorts = ownedPorts
        self.dnsmasqExecutable = dnsmasqExecutable
        self.libraryRoot = libraryRoot
    }
}

public struct PortProbe: Codable, Sendable, Hashable {
    public enum Transport: String, Codable, Sendable { case tcp, udp }
    public var transport: Transport
    public var port: Int

    public init(transport: Transport, port: Int) {
        self.transport = transport
        self.port = port
    }

    public static func tcp(_ port: Int) -> Self { Self(transport: .tcp, port: port) }
    public static func udp(_ port: Int) -> Self { Self(transport: .udp, port: port) }
}

public struct NetworkInterfaceDiscoverer: Sendable {
    public init() {}

    public func discover() -> [NetworkInterfaceInfo] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(head) }

        struct Accumulator {
            var addresses: Set<String> = []
            var isUp = false
            var isLoopback = false
        }
        var accumulated: [String: Accumulator] = [:]
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let interface = cursor?.pointee {
            let name = String(cString: interface.ifa_name)
            var entry = accumulated[name, default: Accumulator()]
            entry.isUp = entry.isUp || (Int32(interface.ifa_flags) & IFF_UP) != 0
            entry.isLoopback = entry.isLoopback || (Int32(interface.ifa_flags) & IFF_LOOPBACK) != 0
            if let address = interface.ifa_addr, Int32(address.pointee.sa_family) == AF_INET {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let result = getnameinfo(
                    address,
                    socklen_t(address.pointee.sa_len),
                    &hostname,
                    socklen_t(hostname.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                )
                if result == 0 {
                    let bytes = hostname.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
                    entry.addresses.insert(String(decoding: bytes, as: UTF8.self))
                }
            }
            accumulated[name] = entry
            cursor = interface.ifa_next
        }
        return accumulated.map { name, value in
            NetworkInterfaceInfo(
                name: name,
                ipv4Addresses: value.addresses.sorted(),
                isUp: value.isUp,
                isLoopback: value.isLoopback
            )
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

public actor DiagnosticEngine {
    private let runner: any CommandRunning
    private let interfaceDiscoverer: NetworkInterfaceDiscoverer
    private let lsofURL = URL(fileURLWithPath: "/usr/sbin/lsof")
    private let hdiutilURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
    private let firewallURL = URL(fileURLWithPath: "/usr/libexec/ApplicationFirewall/socketfilterfw")
    private let ipconfigURL: URL

    public init(
        runner: any CommandRunning = FoundationCommandRunner(),
        interfaceDiscoverer: NetworkInterfaceDiscoverer = NetworkInterfaceDiscoverer(),
        ipconfigURL: URL = URL(fileURLWithPath: "/usr/sbin/ipconfig")
    ) {
        self.runner = runner
        self.interfaceDiscoverer = interfaceDiscoverer
        self.ipconfigURL = ipconfigURL
    }

    /// Executes read-only checks. It does not bind ports, alter the firewall, or start services.
    public func run(_ configuration: DiagnosticConfiguration) async -> [BackendDiagnostic] {
        var reports: [BackendDiagnostic] = []
        reports.append(interfaceReport(configuration.selectedInterface))
        reports.append(await routerDHCPReport(selectedInterface: configuration.selectedInterface))
        reports.append(contentsOf: await portReports(
            configuration.requiredPorts,
            ownedPorts: configuration.ownedPorts
        ))
        reports.append(await executableReport(
            id: "dnsmasq",
            title: "dnsmasq",
            executable: configuration.dnsmasqExecutable,
            arguments: ["--version"],
            expectedText: "Dnsmasq version 2.93"
        ))
        reports.append(await executableReport(
            id: "hdiutil",
            title: "Disk image service",
            executable: hdiutilURL,
            arguments: ["help"]
        ))
        reports.append(await firewallReport())
        if let root = configuration.libraryRoot { reports.append(libraryReport(root)) }
        return reports.sorted { lhs, rhs in
            if lhs.severity != rhs.severity { return lhs.severity > rhs.severity }
            return lhs.title < rhs.title
        }
    }

    public func interfaces() -> [NetworkInterfaceInfo] { interfaceDiscoverer.discover() }

    /// Reads the selected interface's cached DHCP packet. It never sends a DHCP
    /// request and therefore cannot disturb the router or acquire a lease.
    public func routerDHCPReport(selectedInterface: String?) async -> BackendDiagnostic {
        guard let selectedInterface else {
            return BackendDiagnostic(
                id: "router-dhcp",
                title: "Router DHCP",
                detail: "Router DHCP has not been checked because no interface is selected.",
                severity: .warning,
                remediation: "Select the wired interface, then run diagnostics again."
            )
        }
        let interfacePattern = /^[A-Za-z0-9][A-Za-z0-9_.-]{0,31}$/
        guard selectedInterface.wholeMatch(of: interfacePattern) != nil else {
            return BackendDiagnostic(
                id: "router-dhcp",
                title: "Router DHCP",
                detail: "The selected interface name is invalid.",
                severity: .error,
                remediation: "Select an interface discovered by IPXease."
            )
        }
        guard FileManager.default.isExecutableFile(atPath: ipconfigURL.path) else {
            return BackendDiagnostic(
                id: "router-dhcp",
                title: "Router DHCP",
                detail: "The macOS DHCP inspection tool is unavailable.",
                severity: .warning
            )
        }
        do {
            let result = try await runner.run(
                executable: ipconfigURL,
                arguments: ["getpacket", selectedInterface],
                timeout: .seconds(5)
            )
            let text = result.outputString + result.errorString
            let hasServerIdentifier = text.split(whereSeparator: { $0.isNewline }).contains { line in
                line.trimmingCharacters(in: .whitespaces).hasPrefix("server_identifier")
            }
            if result.status == 0, hasServerIdentifier {
                return BackendDiagnostic(
                    id: "router-dhcp",
                    title: "Router DHCP",
                    detail: "A router DHCP server identifier is present in the cached lease for \(selectedInterface).",
                    severity: .information
                )
            }
            return BackendDiagnostic(
                id: "router-dhcp",
                title: "Router DHCP",
                detail: "No router DHCP server identifier was returned for \(selectedInterface).",
                severity: .warning,
                remediation: "Reconnect Ethernet, renew the Mac's DHCP lease, and run diagnostics again."
            )
        } catch {
            return BackendDiagnostic(
                id: "router-dhcp",
                title: "Router DHCP",
                detail: "Router DHCP inspection failed: \(error.localizedDescription)",
                severity: .warning
            )
        }
    }

    private func interfaceReport(_ selected: String?) -> BackendDiagnostic {
        let interfaces = interfaceDiscoverer.discover()
        guard let selected else {
            return BackendDiagnostic(
                id: "interface",
                title: "Wired interface",
                detail: "No interface has been selected.",
                severity: .warning,
                remediation: "Select an active Ethernet interface before starting PXE services."
            )
        }
        guard let match = interfaces.first(where: { $0.name == selected }) else {
            return BackendDiagnostic(
                id: "interface",
                title: "Wired interface",
                detail: "\(selected) is not present.",
                severity: .error,
                remediation: "Reconnect the adapter or select another interface."
            )
        }
        guard match.isUp, !match.ipv4Addresses.isEmpty else {
            return BackendDiagnostic(
                id: "interface",
                title: "Wired interface",
                detail: "\(selected) does not have an active IPv4 address.",
                severity: .error,
                remediation: "Connect Ethernet to the target switch and wait for an address."
            )
        }
        return BackendDiagnostic(
            id: "interface",
            title: "Wired interface",
            detail: "\(selected) is active at \(match.ipv4Addresses.joined(separator: ", ")).",
            severity: .information
        )
    }

    private func portReports(
        _ probes: [PortProbe],
        ownedPorts: Set<PortProbe>
    ) async -> [BackendDiagnostic] {
        guard FileManager.default.isExecutableFile(atPath: lsofURL.path) else {
            return [BackendDiagnostic(
                id: "ports",
                title: "Port availability",
                detail: "lsof is unavailable, so listeners could not be inspected.",
                severity: .warning
            )]
        }
        var reports: [BackendDiagnostic] = []
        for probe in probes {
            guard (1...65_535).contains(probe.port) else { continue }
            if ownedPorts.contains(probe) {
                reports.append(BackendDiagnostic(
                    id: "port-\(probe.transport.rawValue)-\(probe.port)",
                    title: "\(probe.transport.rawValue.uppercased()) \(probe.port)",
                    detail: "IPXease owns this port for the running service.",
                    severity: .information
                ))
                continue
            }
            let selector = probe.transport == .tcp ? "-iTCP:\(probe.port)" : "-iUDP:\(probe.port)"
            do {
                let result = try await runner.run(
                    executable: lsofURL,
                    arguments: ["-nP", selector],
                    timeout: .seconds(5)
                )
                let occupied = result.status == 0 && !result.standardOutput.isEmpty
                reports.append(BackendDiagnostic(
                    id: "port-\(probe.transport.rawValue)-\(probe.port)",
                    title: "\(probe.transport.rawValue.uppercased()) \(probe.port)",
                    detail: occupied ? "Another process appears to be using this port." : "No current listener was found.",
                    severity: occupied ? .error : .information,
                    remediation: occupied ? "Stop the conflicting service or choose another configurable port." : nil
                ))
            } catch {
                reports.append(BackendDiagnostic(
                    id: "port-\(probe.transport.rawValue)-\(probe.port)",
                    title: "\(probe.transport.rawValue.uppercased()) \(probe.port)",
                    detail: "Port inspection failed: \(error.localizedDescription)",
                    severity: .warning
                ))
            }
        }
        return reports
    }

    private func executableReport(
        id: String,
        title: String,
        executable: URL,
        arguments: [String],
        expectedText: String? = nil
    ) async -> BackendDiagnostic {
        guard FileManager.default.isExecutableFile(atPath: executable.path) else {
            return BackendDiagnostic(
                id: id,
                title: title,
                detail: "Required executable was not found at \(executable.path).",
                severity: .error,
                remediation: "Install or restore the pinned IPXease component."
            )
        }
        do {
            let result = try await runner.run(executable: executable, arguments: arguments, timeout: .seconds(10))
            let combined = result.outputString + result.errorString
            let matches = expectedText.map { combined.localizedCaseInsensitiveContains($0) } ?? true
            return BackendDiagnostic(
                id: id,
                title: title,
                detail: result.status == 0 && matches ? "Available and responding." : "The executable responded with an unexpected version or status.",
                severity: result.status == 0 && matches ? .information : .error,
                remediation: matches ? nil : "Use the pinned component shipped with IPXease."
            )
        } catch {
            return BackendDiagnostic(id: id, title: title, detail: error.localizedDescription, severity: .error)
        }
    }

    private func firewallReport() async -> BackendDiagnostic {
        guard FileManager.default.isExecutableFile(atPath: firewallURL.path) else {
            return BackendDiagnostic(id: "firewall", title: "macOS firewall", detail: "Firewall state could not be read.", severity: .warning)
        }
        do {
            let result = try await runner.run(executable: firewallURL, arguments: ["--getglobalstate"], timeout: .seconds(5))
            let text = (result.outputString + result.errorString).trimmingCharacters(in: .whitespacesAndNewlines)
            let enabled = text.contains("State = 1") || text.localizedCaseInsensitiveContains("enabled")
            return BackendDiagnostic(
                id: "firewall",
                title: "macOS firewall",
                detail: text.isEmpty ? "Firewall state returned no detail." : text,
                severity: enabled ? .warning : .information,
                remediation: enabled ? "Allow IPXease and its signed HTTP helper when macOS prompts." : nil
            )
        } catch {
            return BackendDiagnostic(id: "firewall", title: "macOS firewall", detail: error.localizedDescription, severity: .warning)
        }
    }

    private func libraryReport(_ root: URL) -> BackendDiagnostic {
        var isDirectory: ObjCBool = false
        let present = FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory) && isDirectory.boolValue
        let writable = FileManager.default.isWritableFile(atPath: root.path)
        return BackendDiagnostic(
            id: "library",
            title: "Managed library",
            detail: present && writable ? "The managed library is available and writable." : "The managed library is missing or read-only.",
            severity: present && writable ? .information : .error,
            remediation: present && writable ? nil : "Reconnect its volume or select a writable library location."
        )
    }
}
