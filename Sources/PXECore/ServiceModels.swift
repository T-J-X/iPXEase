import Foundation

public enum DiagnosticKind: String, Codable, CaseIterable, Hashable, Sendable {
    case fullPreflight
    case interfaceAvailability
    case routerDHCP
    case portAvailability
    case firewall
    case localNetworkPermission
    case storage
    case helperApproval
    case contentIntegrity
    case serviceHealth
}

public enum DiagnosticStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case passed
    case warning
    case failed
    case unavailable
}

public enum DiagnosticSeverity: String, Codable, CaseIterable, Hashable, Sendable {
    case information
    case warning
    case error
    case critical
}

public struct DiagnosticFinding: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var severity: DiagnosticSeverity
    public var title: String
    public var detail: String
    public var remediation: String?
    public var technicalCode: String?

    public init(
        id: String,
        severity: DiagnosticSeverity,
        title: String,
        detail: String,
        remediation: String? = nil,
        technicalCode: String? = nil
    ) {
        self.id = id
        self.severity = severity
        self.title = title
        self.detail = detail
        self.remediation = remediation
        self.technicalCode = technicalCode
    }
}

public struct DiagnosticReport: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var kind: DiagnosticKind
    public var generatedAt: Date
    public var status: DiagnosticStatus
    public var summary: String
    public var findings: [DiagnosticFinding]

    public init(
        id: UUID = UUID(),
        kind: DiagnosticKind,
        generatedAt: Date = Date(),
        status: DiagnosticStatus,
        summary: String,
        findings: [DiagnosticFinding] = []
    ) {
        self.id = id
        self.kind = kind
        self.generatedAt = generatedAt
        self.status = status
        self.summary = summary
        self.findings = findings
    }
}

public enum ServerConfigurationError: Error, Equatable, Sendable, CustomStringConvertible {
    case invalidInterfaceName(String)
    case invalidHTTPPort(Int)
    case invalidRootPath(String)
    case addressOutsideSubnet(String)
    case invalidLeaseTiming

    public var description: String {
        switch self {
        case .invalidInterfaceName(let value): "Invalid interface name: \(value)"
        case .invalidHTTPPort(let value): "Invalid HTTP port: \(value)"
        case .invalidRootPath(let value): "Managed roots must be absolute paths: \(value)"
        case .addressOutsideSubnet(let value): "Server address is outside the selected subnet: \(value)"
        case .invalidLeaseTiming: "Lease timeout must be at least twice the heartbeat interval"
        }
    }
}

public struct ServerConfiguration: Codable, Hashable, Sendable {
    public var interfaceName: String
    public var subnet: IPv4Subnet
    public var serverAddress: IPv4Address
    public var httpPort: Int
    public var libraryRootPath: String
    public var tftpRootPath: String
    public var secureBootEnabled: Bool
    public var heartbeatIntervalSeconds: TimeInterval
    public var leaseTimeoutSeconds: TimeInterval

    public init(
        interfaceName: String,
        subnet: IPv4Subnet,
        serverAddress: IPv4Address,
        httpPort: Int = 8080,
        libraryRootPath: String,
        tftpRootPath: String,
        secureBootEnabled: Bool = true,
        heartbeatIntervalSeconds: TimeInterval = 10,
        leaseTimeoutSeconds: TimeInterval = 30
    ) throws {
        guard !interfaceName.isEmpty,
              interfaceName.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-._".contains($0)) }) else {
            throw ServerConfigurationError.invalidInterfaceName(interfaceName)
        }
        guard (1...65_535).contains(httpPort) else {
            throw ServerConfigurationError.invalidHTTPPort(httpPort)
        }
        guard libraryRootPath.hasPrefix("/"), !libraryRootPath.contains("\0"),
              !libraryRootPath.contains("\r"), !libraryRootPath.contains("\n") else {
            throw ServerConfigurationError.invalidRootPath(libraryRootPath)
        }
        guard tftpRootPath.hasPrefix("/"), !tftpRootPath.contains("\0"),
              !tftpRootPath.contains("\r"), !tftpRootPath.contains("\n") else {
            throw ServerConfigurationError.invalidRootPath(tftpRootPath)
        }
        guard subnet.contains(serverAddress) else {
            throw ServerConfigurationError.addressOutsideSubnet(serverAddress.rawValue)
        }
        guard heartbeatIntervalSeconds > 0,
              leaseTimeoutSeconds >= heartbeatIntervalSeconds * 2 else {
            throw ServerConfigurationError.invalidLeaseTiming
        }
        self.interfaceName = interfaceName
        self.subnet = subnet
        self.serverAddress = serverAddress
        self.httpPort = httpPort
        self.libraryRootPath = libraryRootPath
        self.tftpRootPath = tftpRootPath
        self.secureBootEnabled = secureBootEnabled
        self.heartbeatIntervalSeconds = heartbeatIntervalSeconds
        self.leaseTimeoutSeconds = leaseTimeoutSeconds
    }

    private enum CodingKeys: String, CodingKey {
        case interfaceName, subnet, serverAddress, httpPort, libraryRootPath, tftpRootPath
        case secureBootEnabled, heartbeatIntervalSeconds, leaseTimeoutSeconds
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            interfaceName: values.decode(String.self, forKey: .interfaceName),
            subnet: values.decode(IPv4Subnet.self, forKey: .subnet),
            serverAddress: values.decode(IPv4Address.self, forKey: .serverAddress),
            httpPort: values.decode(Int.self, forKey: .httpPort),
            libraryRootPath: values.decode(String.self, forKey: .libraryRootPath),
            tftpRootPath: values.decode(String.self, forKey: .tftpRootPath),
            secureBootEnabled: values.decode(Bool.self, forKey: .secureBootEnabled),
            heartbeatIntervalSeconds: values.decode(TimeInterval.self, forKey: .heartbeatIntervalSeconds),
            leaseTimeoutSeconds: values.decode(TimeInterval.self, forKey: .leaseTimeoutSeconds)
        )
    }
}

public enum ServiceState: String, Codable, CaseIterable, Hashable, Sendable {
    case stopped
    case starting
    case running
    case stopping
    case degraded
    case failed
}

public struct ThroughputSnapshot: Codable, Hashable, Sendable {
    public var bytesPerSecond: Int64
    public var totalBytesServed: Int64
    public var activeHTTPConnections: Int
    public var activeTFTPTransfers: Int

    public init(
        bytesPerSecond: Int64 = 0,
        totalBytesServed: Int64 = 0,
        activeHTTPConnections: Int = 0,
        activeTFTPTransfers: Int = 0
    ) {
        self.bytesPerSecond = max(bytesPerSecond, 0)
        self.totalBytesServed = max(totalBytesServed, 0)
        self.activeHTTPConnections = max(activeHTTPConnections, 0)
        self.activeTFTPTransfers = max(activeTFTPTransfers, 0)
    }
}

public struct ServiceSnapshot: Codable, Hashable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var revision: UInt64
    public var state: ServiceState
    public var configuration: ServerConfiguration?
    public var images: [BootImage]
    public var profiles: [BootProfile]
    public var sessions: [ClientSession]
    public var importJobs: [ImportJob]
    public var diagnostics: [DiagnosticReport]
    public var throughput: ThroughputSnapshot
    public var activeTransferCount: Int
    public var statusMessage: String?
    public var updatedAt: Date

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        revision: UInt64 = 0,
        state: ServiceState = .stopped,
        configuration: ServerConfiguration? = nil,
        images: [BootImage] = [],
        profiles: [BootProfile] = [],
        sessions: [ClientSession] = [],
        importJobs: [ImportJob] = [],
        diagnostics: [DiagnosticReport] = [],
        throughput: ThroughputSnapshot = ThroughputSnapshot(),
        activeTransferCount: Int = 0,
        statusMessage: String? = nil,
        updatedAt: Date = Date()
    ) {
        self.schemaVersion = schemaVersion
        self.revision = revision
        self.state = state
        self.configuration = configuration
        self.images = images
        self.profiles = profiles
        self.sessions = sessions
        self.importJobs = importJobs
        self.diagnostics = diagnostics
        self.throughput = throughput
        self.activeTransferCount = max(activeTransferCount, 0)
        self.statusMessage = statusMessage
        self.updatedAt = updatedAt
    }
}

public typealias ServerSnapshot = ServiceSnapshot
