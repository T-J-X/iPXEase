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

public enum ServiceSnapshotContractError: Error, LocalizedError, Sendable, Equatable {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): message
        }
    }
}

public struct ServiceSnapshot: Codable, Hashable, Sendable {
    public static let currentSchemaVersion = 2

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
        self.statusMessage = statusMessage
        self.updatedAt = updatedAt
        self.staleAfter = max(staleAfter, 1)
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, instanceID, revision, state, configuration, images, profiles, services, sessions
        case importJobs, diagnostics, throughput, activeTransferCount, statusMessage, updatedAt, staleAfter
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
        if schemaVersion >= Self.currentSchemaVersion {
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
        if schemaVersion >= Self.currentSchemaVersion {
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
        try values.encodeIfPresent(statusMessage, forKey: .statusMessage)
        try values.encode(updatedAt, forKey: .updatedAt)
        try values.encode(staleAfter, forKey: .staleAfter)
    }
}

public typealias ServerSnapshot = ServiceSnapshot

public extension ServiceSnapshot {
    public func validate() throws {
        try validateMetadata()
        try validateServices()
        try sessions.validate(field: "session telemetry") { sessions in
            for session in sessions {
                try session.validateForPersistence()
            }
        }
        try throughput.validate(field: "throughput telemetry") { throughput in
            guard throughput.bytesPerSecond >= 0,
                  throughput.totalBytesServed >= 0,
                  throughput.activeHTTPConnections >= 0,
                  throughput.activeTFTPTransfers ?? 0 >= 0 else {
                throw ServiceSnapshotContractError.invalid("Throughput telemetry is invalid.")
            }
        }
        try activeTransferCount.validate(field: "active transfer telemetry") { activeTransfers in
            guard activeTransfers >= 0 else {
                throw ServiceSnapshotContractError.invalid("Active transfer telemetry is invalid.")
            }
        }
        for importJob in importJobs {
            guard importJob.sourceFilename.utf8.count <= 4_096,
                  importJob.bytesCopied >= 0 else {
                throw ServiceSnapshotContractError.invalid("An import job payload is invalid.")
            }
            if let message = importJob.message {
                try validateText(message, field: "import job message", maximumBytes: 4_096)
            }
            if let failure = importJob.errorDescription {
                try validateText(failure, field: "import job error description", maximumBytes: 4_096)
            }
            guard Set([importJob.id]).count == importJobs.filter({ $0.id == importJob.id }).count else {
                throw ServiceSnapshotContractError.invalid("Import job identifiers are duplicated.")
            }
        }
    }

    private func validateMetadata() throws {
        guard (1...Self.currentSchemaVersion).contains(schemaVersion) else {
            throw ServiceSnapshotContractError.invalid("The service snapshot schema is unsupported.")
        }
        guard staleAfter >= 1 else {
            throw ServiceSnapshotContractError.invalid("The service snapshot stale interval is invalid.")
        }
        guard updatedAt.timeIntervalSince1970.isFinite else {
            throw ServiceSnapshotContractError.invalid("The service snapshot timestamp is invalid.")
        }
        if let statusMessage {
            try validateText(statusMessage, field: "snapshot status message", maximumBytes: 4_096)
        }
        guard Set(images.map(\.id)).count == images.count,
              Set(profiles.map(\.id)).count == profiles.count,
              Set(diagnostics.map(\.id)).count == diagnostics.count,
              Set(importJobs.map(\.id)).count == importJobs.count else {
            throw ServiceSnapshotContractError.invalid("The service snapshot contains duplicate identifiers.")
        }
        guard services.count <= 32 else {
            throw ServiceSnapshotContractError.invalid("Too many service component snapshots were reported.")
        }
    }

    private func validateServices() throws {
        guard Set(services.map(\.kind)).count == services.count else {
            throw ServiceSnapshotContractError.invalid("A service component snapshot is invalid.")
        }
        for component in services {
            guard component.observedAt.timeIntervalSince1970.isFinite,
                  component.lastTransitionAt.timeIntervalSince1970.isFinite,
                  component.lastTransitionAt <= component.observedAt else {
                throw ServiceSnapshotContractError.invalid("A service component snapshot is invalid.")
            }
            if let pid = component.processIdentifier {
                guard pid > 0 else {
                    throw ServiceSnapshotContractError.invalid("A service component process identifier is invalid.")
                }
            }
            for endpoint in component.bindEndpoints {
                guard (1...65_535).contains(endpoint.port),
                      !endpoint.address.isEmpty,
                      endpoint.address.utf8.count <= 255,
                      !endpoint.address.contains("\0"),
                      !endpoint.address.contains("\r"),
                      !endpoint.address.contains("\n") else {
                    throw ServiceSnapshotContractError.invalid("A service endpoint description is invalid.")
                }
                if let interfaceName = endpoint.interfaceName {
                    try validateText(interfaceName, field: "service endpoint interface", maximumBytes: 64)
                }
            }
            if let lastError = component.lastError {
                try validateText(lastError, field: "service component error", maximumBytes: 1_024)
            }
            if let activeGeneration = component.activeGeneration {
                try validateText(activeGeneration, field: "service component generation", maximumBytes: 256)
            }
            for evidence in component.healthEvidence {
                guard evidence.observedAt.timeIntervalSince1970.isFinite else {
                    throw ServiceSnapshotContractError.invalid("Service component health evidence is invalid.")
                }
                try validateText(evidence.summary, field: "health evidence summary", maximumBytes: 1_024)
            }
        }
    }

    private func validateText(_ value: String, field: String, maximumBytes: Int) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              value.utf8.count <= maximumBytes,
              !value.contains("\0"),
              !value.contains("\r"),
              !value.contains("\n") else {
            throw ServiceSnapshotContractError.invalid("The \(field) is invalid.")
        }
    }
}

private extension TelemetryValue {
    func validate(
        field: String,
        validateValue: (Value) throws -> Void
    ) throws {
        switch self {
        case .available(let value, let observedAt), .stale(let value, let observedAt):
            try validateValue(value)
            guard observedAt.timeIntervalSince1970.isFinite else {
                throw ServiceSnapshotContractError.invalid("The \(field) observation time is invalid.")
            }
        case .unavailable(let observedAt, let reason):
            let trimmedReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
            guard observedAt.timeIntervalSince1970.isFinite, !trimmedReason.isEmpty, reason.utf8.count <= 1_024 else {
                throw ServiceSnapshotContractError.invalid("The \(field) observation reason is invalid.")
            }
        }
    }
}
