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
        secureBootEnabled: Bool = false,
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
            secureBootEnabled: values.decodeIfPresent(Bool.self, forKey: .secureBootEnabled) ?? false,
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

public enum TelemetryAvailability: String, Codable, CaseIterable, Hashable, Sendable {
    case available
    case stale
    case unavailable
}

/// A value whose absence and freshness are part of the wire contract. An
/// unavailable observation deliberately carries no substitute value, so clients
/// cannot accidentally turn missing telemetry into zero.
public enum TelemetryValue<Value>: Codable, Hashable, Sendable
where Value: Codable & Hashable & Sendable {
    case available(value: Value, observedAt: Date)
    case stale(value: Value, observedAt: Date)
    case unavailable(observedAt: Date, reason: String)

    public var availability: TelemetryAvailability {
        switch self {
        case .available: .available
        case .stale: .stale
        case .unavailable: .unavailable
        }
    }

    public var value: Value? {
        switch self {
        case .available(let value, _), .stale(let value, _): value
        case .unavailable: nil
        }
    }

    public var observedAt: Date {
        switch self {
        case .available(_, let observedAt), .stale(_, let observedAt), .unavailable(let observedAt, _): observedAt
        }
    }

    public var unavailableReason: String? {
        guard case .unavailable(_, let reason) = self else { return nil }
        return reason
    }
}

public enum ServiceComponentKind: String, Codable, CaseIterable, Hashable, Sendable {
    case proxyDHCP
    case tftp
    case http
    case smb
}

public enum ServiceComponentLifecycle: String, Codable, CaseIterable, Hashable, Sendable {
    case unavailable
    case stopped
    case starting
    case running
    case stopping
    case failed
}

public enum ServiceTransport: String, Codable, CaseIterable, Hashable, Sendable {
    case tcp
    case udp
    case system
}

public struct ServiceBindEndpoint: Codable, Hashable, Sendable {
    public var address: String
    public var port: Int
    public var transport: ServiceTransport
    public var interfaceName: String?

    public init(address: String, port: Int, transport: ServiceTransport, interfaceName: String? = nil) {
        precondition((0...65_535).contains(port), "Service bind ports must be valid numeric ports.")
        self.address = address
        self.port = port
        self.transport = transport
        self.interfaceName = interfaceName
    }
}

public enum ServiceHealthEvidenceKind: String, Codable, CaseIterable, Hashable, Sendable {
    case processRunning
    case processExited
    case configuredEndpoint
    case ownedShare
    case protectedWindowsSMBReady
    case notObserved
}

public struct ServiceHealthEvidence: Codable, Hashable, Sendable {
    public var kind: ServiceHealthEvidenceKind
    public var summary: String
    public var observedAt: Date

    public init(kind: ServiceHealthEvidenceKind, summary: String, observedAt: Date) {
        self.kind = kind
        self.summary = summary
        self.observedAt = observedAt
    }
}

public struct ServiceComponentSnapshot: Codable, Hashable, Sendable {
    public var kind: ServiceComponentKind
    public var lifecycle: ServiceComponentLifecycle
    public var processIdentifier: Int32?
    public var bindEndpoints: [ServiceBindEndpoint]
    public var observedAt: Date
    public var lastTransitionAt: Date
    public var lastError: String?
    public var activeGeneration: String?
    public var healthEvidence: [ServiceHealthEvidence]

    public init(
        kind: ServiceComponentKind,
        lifecycle: ServiceComponentLifecycle,
        processIdentifier: Int32? = nil,
        bindEndpoints: [ServiceBindEndpoint] = [],
        observedAt: Date,
        lastTransitionAt: Date,
        lastError: String? = nil,
        activeGeneration: String? = nil,
        healthEvidence: [ServiceHealthEvidence] = []
    ) {
        self.kind = kind
        self.lifecycle = lifecycle
        self.processIdentifier = processIdentifier
        self.bindEndpoints = bindEndpoints
        self.observedAt = observedAt
        self.lastTransitionAt = lastTransitionAt
        self.lastError = lastError
        self.activeGeneration = activeGeneration
        self.healthEvidence = healthEvidence
    }
}

public struct ThroughputSnapshot: Codable, Hashable, Sendable {
    public var bytesPerSecond: Int64
    public var totalBytesServed: Int64
    public var activeHTTPConnections: Int
    public var activeTFTPTransfers: Int?

    public init(
        bytesPerSecond: Int64 = 0,
        totalBytesServed: Int64 = 0,
        activeHTTPConnections: Int = 0,
        activeTFTPTransfers: Int? = nil
    ) {
        self.bytesPerSecond = max(bytesPerSecond, 0)
        self.totalBytesServed = max(totalBytesServed, 0)
        self.activeHTTPConnections = max(activeHTTPConnections, 0)
        self.activeTFTPTransfers = activeTFTPTransfers.map { max($0, 0) }
    }
}

public enum BootMenuPublicationState: String, Codable, CaseIterable, Hashable, Sendable {
    case active
    case none
    case unavailable
}

/// Immutable menu metadata read from the on-disk Active generation. This is
/// intentionally separate from `ServiceSnapshot.profiles`, which represents
/// mutable desired configuration and may diverge after a failed republish.
public struct BootMenuPublicationEntry: Codable, Hashable, Sendable {
    public var id: String
    public var profileID: UUID?
    public var imageID: UUID?
    public var title: String
    public var allowedFirmware: [FirmwareMode]
    public var scriptPath: String

    public init(
        id: String,
        profileID: UUID? = nil,
        imageID: UUID? = nil,
        title: String,
        allowedFirmware: [FirmwareMode],
        scriptPath: String
    ) {
        self.id = id
        self.profileID = profileID
        self.imageID = imageID
        self.title = title
        self.allowedFirmware = allowedFirmware
        self.scriptPath = scriptPath
    }
}

public struct BootMenuPublicationSnapshot: Codable, Hashable, Sendable {
    public var state: BootMenuPublicationState
    public var generationID: UUID?
    public var catalogRevision: UInt64?
    public var entries: [BootMenuPublicationEntry]
    public var defaultEntryID: String?
    public var timeoutMilliseconds: Int?
    /// Complete typed catalogue status for the immutable Active generation.
    /// Nil identifies legacy/ordinary publications or an unavailable status
    /// projection; clients must never reconstruct it from flat menu entries.
    public var catalogue: BootCatalogueSnapshot?
    /// Nil means no Active generation exists or the observation could not
    /// compare against a desired catalog. A false value is an explicit
    /// desired-vs-Active mismatch and must not be presented as live truth.
    public var desiredMatchesActive: Bool?
    public var observedAt: Date
    public var reason: String?

    public init(
        state: BootMenuPublicationState,
        generationID: UUID? = nil,
        catalogRevision: UInt64? = nil,
        entries: [BootMenuPublicationEntry] = [],
        defaultEntryID: String? = nil,
        timeoutMilliseconds: Int? = nil,
        catalogue: BootCatalogueSnapshot? = nil,
        desiredMatchesActive: Bool? = nil,
        observedAt: Date = Date(),
        reason: String? = nil
    ) {
        self.state = state
        self.generationID = generationID
        self.catalogRevision = catalogRevision
        self.entries = entries
        self.defaultEntryID = defaultEntryID
        self.timeoutMilliseconds = timeoutMilliseconds
        self.catalogue = catalogue
        self.desiredMatchesActive = desiredMatchesActive
        self.observedAt = observedAt
        self.reason = reason
    }
}

public struct ServiceSnapshot: Codable, Hashable, Sendable {
    public static let currentSchemaVersion = 4
    private static let activeBootMenuIntroducedSchemaVersion = 3

    public var schemaVersion: Int
    /// Identifies one daemon process lifetime so clients can distinguish a
    /// legitimate revision reset from a late response produced by an older
    /// process.
    public var instanceID: UUID?
    public var revision: UInt64
    public var state: ServiceState
    public var configuration: ServerConfiguration?
    public var images: [BootImage]
    public var profiles: [BootProfile]
    public var services: [ServiceComponentSnapshot]
    public var sessions: TelemetryValue<[ClientSession]>
    public var importJobs: [ImportJob]
    public var diagnostics: [DiagnosticReport]
    public var throughput: TelemetryValue<ThroughputSnapshot>
    public var activeTransferCount: TelemetryValue<Int>
    public var activeBootMenu: BootMenuPublicationSnapshot?
    public var statusMessage: String?
    public var updatedAt: Date
    public var staleAfter: TimeInterval

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        instanceID: UUID? = nil,
        revision: UInt64 = 0,
        state: ServiceState = .stopped,
        configuration: ServerConfiguration? = nil,
        images: [BootImage] = [],
        profiles: [BootProfile] = [],
        services: [ServiceComponentSnapshot] = [],
        sessions: TelemetryValue<[ClientSession]>? = nil,
        importJobs: [ImportJob] = [],
        diagnostics: [DiagnosticReport] = [],
        throughput: TelemetryValue<ThroughputSnapshot>? = nil,
        activeTransferCount: TelemetryValue<Int>? = nil,
        activeBootMenu: BootMenuPublicationSnapshot? = nil,
        statusMessage: String? = nil,
        updatedAt: Date = Date(),
        staleAfter: TimeInterval = 15
    ) {
        self.schemaVersion = schemaVersion
        self.instanceID = instanceID
        self.revision = revision
        self.state = state
        self.configuration = configuration
        self.images = images
        self.profiles = profiles
        self.services = services
        self.sessions = sessions ?? .unavailable(
            observedAt: updatedAt,
            reason: "Authoritative client-session telemetry is not implemented."
        )
        self.importJobs = importJobs
        self.diagnostics = diagnostics
        self.throughput = throughput ?? .unavailable(
            observedAt: updatedAt,
            reason: "Authoritative transfer-rate telemetry is not implemented."
        )
        self.activeTransferCount = activeTransferCount ?? .unavailable(
            observedAt: updatedAt,
            reason: "Authoritative active-transfer telemetry is not implemented."
        )
        self.activeBootMenu = activeBootMenu
        self.statusMessage = statusMessage
        self.updatedAt = updatedAt
        self.staleAfter = max(staleAfter, 1)
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, instanceID, revision, state, configuration, images, profiles, services, sessions
        case importJobs, diagnostics, throughput, activeTransferCount, activeBootMenu
        case statusMessage, updatedAt, staleAfter
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let decodedUpdatedAt = try values.decodeIfPresent(Date.self, forKey: .updatedAt)
            ?? Date(timeIntervalSince1970: 0)
        schemaVersion = try values.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        instanceID = try values.decodeIfPresent(UUID.self, forKey: .instanceID)
        revision = try values.decodeIfPresent(UInt64.self, forKey: .revision) ?? 0
        state = try values.decodeIfPresent(ServiceState.self, forKey: .state) ?? .stopped
        configuration = try values.decodeIfPresent(ServerConfiguration.self, forKey: .configuration)
        images = try values.decodeIfPresent([BootImage].self, forKey: .images) ?? []
        profiles = try values.decodeIfPresent([BootProfile].self, forKey: .profiles) ?? []
        services = try values.decodeIfPresent([ServiceComponentSnapshot].self, forKey: .services) ?? []
        if schemaVersion >= 2 {
            sessions = try values.decodeIfPresent(TelemetryValue<[ClientSession]>.self, forKey: .sessions)
                ?? .unavailable(
                    observedAt: decodedUpdatedAt,
                    reason: "The snapshot omitted client-session telemetry."
                )
        } else {
            sessions = .unavailable(
                observedAt: decodedUpdatedAt,
                reason: "Legacy snapshots do not carry authoritative client-session availability."
            )
        }
        importJobs = try values.decodeIfPresent([ImportJob].self, forKey: .importJobs) ?? []
        diagnostics = try values.decodeIfPresent([DiagnosticReport].self, forKey: .diagnostics) ?? []
        if schemaVersion >= 2 {
            throughput = try values.decodeIfPresent(TelemetryValue<ThroughputSnapshot>.self, forKey: .throughput)
                ?? .unavailable(
                    observedAt: decodedUpdatedAt,
                    reason: "The snapshot omitted transfer-rate telemetry."
                )
            activeTransferCount = try values.decodeIfPresent(TelemetryValue<Int>.self, forKey: .activeTransferCount)
                ?? .unavailable(
                    observedAt: decodedUpdatedAt,
                    reason: "The snapshot omitted active-transfer telemetry."
                )
        } else {
            throughput = .unavailable(
                observedAt: decodedUpdatedAt,
                reason: "Legacy snapshots do not carry authoritative transfer-rate availability."
            )
            activeTransferCount = .unavailable(
                observedAt: decodedUpdatedAt,
                reason: "Legacy snapshots do not carry authoritative active-transfer availability."
            )
        }
        activeBootMenu = schemaVersion >= Self.activeBootMenuIntroducedSchemaVersion
            ? try values.decodeIfPresent(BootMenuPublicationSnapshot.self, forKey: .activeBootMenu)
            : nil
        statusMessage = try values.decodeIfPresent(String.self, forKey: .statusMessage)
        updatedAt = decodedUpdatedAt
        staleAfter = max(try values.decodeIfPresent(TimeInterval.self, forKey: .staleAfter) ?? 15, 1)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(schemaVersion, forKey: .schemaVersion)
        try values.encodeIfPresent(instanceID, forKey: .instanceID)
        try values.encode(revision, forKey: .revision)
        try values.encode(state, forKey: .state)
        try values.encodeIfPresent(configuration, forKey: .configuration)
        try values.encode(images, forKey: .images)
        try values.encode(profiles, forKey: .profiles)
        try values.encode(services, forKey: .services)
        try values.encode(sessions, forKey: .sessions)
        try values.encode(importJobs, forKey: .importJobs)
        try values.encode(diagnostics, forKey: .diagnostics)
        try values.encode(throughput, forKey: .throughput)
        try values.encode(activeTransferCount, forKey: .activeTransferCount)
        try values.encodeIfPresent(activeBootMenu, forKey: .activeBootMenu)
        try values.encodeIfPresent(statusMessage, forKey: .statusMessage)
        try values.encode(updatedAt, forKey: .updatedAt)
        try values.encode(staleAfter, forKey: .staleAfter)
    }
}

public typealias ServerSnapshot = ServiceSnapshot
