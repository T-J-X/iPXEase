import Foundation

public struct PXEProtocolVersion: Codable, Hashable, Comparable, Sendable, CustomStringConvertible {
    public static let current = PXEProtocolVersion(major: 1, minor: 0)

    public var major: UInt16
    public var minor: UInt16

    public init(major: UInt16, minor: UInt16) {
        self.major = major
        self.minor = minor
    }

    public var description: String { "\(major).\(minor)" }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.major == rhs.major ? lhs.minor < rhs.minor : lhs.major < rhs.major
    }

    public func isWireCompatible(with other: Self) -> Bool { major == other.major }
}

public enum ServiceFeature: String, Codable, CaseIterable, Hashable, Sendable {
    case proxyDHCP
    case tftpBootstrap
    case httpRangeRequests
    case secureBoot
    case windowsWIMBoot
    case temporarySMBShares
    case recipeImports
    case eventSubscription
}

public struct ServiceCapabilities: Codable, Hashable, Sendable {
    public var protocolVersion: PXEProtocolVersion
    public var minimumClientVersion: PXEProtocolVersion
    public var serviceVersion: String
    public var features: Set<ServiceFeature>
    public var maximumMessageBytes: Int

    public init(
        protocolVersion: PXEProtocolVersion = .current,
        minimumClientVersion: PXEProtocolVersion = PXEProtocolVersion(major: 1, minor: 0),
        serviceVersion: String,
        features: Set<ServiceFeature>,
        maximumMessageBytes: Int = 1_048_576
    ) {
        self.protocolVersion = protocolVersion
        self.minimumClientVersion = minimumClientVersion
        self.serviceVersion = serviceVersion
        self.features = features
        self.maximumMessageBytes = max(maximumMessageBytes, 1_024)
    }
}

public struct VersionNegotiationRequest: Codable, Hashable, Sendable {
    public var clientVersion: PXEProtocolVersion
    public init(clientVersion: PXEProtocolVersion) { self.clientVersion = clientVersion }
}

public struct VersionNegotiationResponse: Codable, Hashable, Sendable {
    public var compatible: Bool
    public var capabilities: ServiceCapabilities
    public var message: String?

    public init(compatible: Bool, capabilities: ServiceCapabilities, message: String? = nil) {
        self.compatible = compatible
        self.capabilities = capabilities
        self.message = message
    }
}

public enum CommandDisposition: String, Codable, CaseIterable, Hashable, Sendable {
    case accepted
    case alreadyApplied
    case rejected
}

public struct ServiceErrorDTO: Codable, Hashable, Sendable, Error {
    public var code: String
    public var message: String
    public var recoverySuggestion: String?

    public init(code: String, message: String, recoverySuggestion: String? = nil) {
        self.code = code
        self.message = message
        self.recoverySuggestion = recoverySuggestion
    }
}

public struct SnapshotRequest: Codable, Hashable, Sendable {
    public var afterRevision: UInt64?
    public init(afterRevision: UInt64? = nil) { self.afterRevision = afterRevision }
}

public struct SnapshotResponse: Codable, Hashable, Sendable {
    public var snapshot: ServiceSnapshot
    public init(snapshot: ServiceSnapshot) { self.snapshot = snapshot }
}

public struct StartServerRequest: Codable, Hashable, Sendable {
    public var commandID: UUID
    public var expectedRevision: UInt64
    public var configuration: ServerConfiguration
    public var ownerProcessIdentifier: Int32

    public init(
        commandID: UUID = UUID(),
        expectedRevision: UInt64,
        configuration: ServerConfiguration,
        ownerProcessIdentifier: Int32
    ) {
        self.commandID = commandID
        self.expectedRevision = expectedRevision
        self.configuration = configuration
        self.ownerProcessIdentifier = ownerProcessIdentifier
    }
}

public struct StartServerResult: Codable, Hashable, Sendable {
    public var commandID: UUID
    public var disposition: CommandDisposition
    public var lease: ServiceLease?
    public var snapshot: ServiceSnapshot
    public var error: ServiceErrorDTO?

    public init(
        commandID: UUID,
        disposition: CommandDisposition,
        lease: ServiceLease? = nil,
        snapshot: ServiceSnapshot,
        error: ServiceErrorDTO? = nil
    ) {
        self.commandID = commandID
        self.disposition = disposition
        self.lease = lease
        self.snapshot = snapshot
        self.error = error
    }
}

public struct StopServerRequest: Codable, Hashable, Sendable {
    public var commandID: UUID
    public var expectedRevision: UInt64
    public var reason: ServiceStopReason
    public var gracePeriod: TimeInterval

    public init(
        commandID: UUID = UUID(),
        expectedRevision: UInt64,
        reason: ServiceStopReason,
        gracePeriod: TimeInterval = 10
    ) {
        self.commandID = commandID
        self.expectedRevision = expectedRevision
        self.reason = reason
        self.gracePeriod = max(gracePeriod, 0)
    }
}

public struct StopServerResult: Codable, Hashable, Sendable {
    public var commandID: UUID
    public var disposition: CommandDisposition
    public var snapshot: ServiceSnapshot
    public var error: ServiceErrorDTO?

    public init(
        commandID: UUID,
        disposition: CommandDisposition,
        snapshot: ServiceSnapshot,
        error: ServiceErrorDTO? = nil
    ) {
        self.commandID = commandID
        self.disposition = disposition
        self.snapshot = snapshot
        self.error = error
    }
}

public struct ImportOptions: Codable, Hashable, Sendable {
    public var retainOriginalISO: Bool
    public var createDefaultProfile: Bool
    public var customDisplayName: String?

    public init(
        retainOriginalISO: Bool = true,
        createDefaultProfile: Bool = true,
        customDisplayName: String? = nil
    ) {
        self.retainOriginalISO = retainOriginalISO
        self.createDefaultProfile = createDefaultProfile
        self.customDisplayName = customDisplayName
    }
}

/// Metadata paired with a separately transferred read-only file handle by the XPC layer.
public struct ImportImageRequest: Codable, Hashable, Sendable {
    public var commandID: UUID
    public var expectedRevision: UInt64
    public var sourceFilename: String
    public var expectedByteCount: Int64?
    public var expectedSHA256: String?
    public var options: ImportOptions

    public init(
        commandID: UUID = UUID(),
        expectedRevision: UInt64,
        sourceFilename: String,
        expectedByteCount: Int64? = nil,
        expectedSHA256: String? = nil,
        options: ImportOptions = ImportOptions()
    ) {
        self.commandID = commandID
        self.expectedRevision = expectedRevision
        self.sourceFilename = sourceFilename
        self.expectedByteCount = expectedByteCount
        self.expectedSHA256 = expectedSHA256
        self.options = options
    }
}

public struct ImportImageResult: Codable, Hashable, Sendable {
    public var commandID: UUID
    public var disposition: CommandDisposition
    public var job: ImportJob?
    public var error: ServiceErrorDTO?

    public init(
        commandID: UUID,
        disposition: CommandDisposition,
        job: ImportJob? = nil,
        error: ServiceErrorDTO? = nil
    ) {
        self.commandID = commandID
        self.disposition = disposition
        self.job = job
        self.error = error
    }
}

public struct RemoveImageRequest: Codable, Hashable, Sendable {
    public var commandID: UUID
    public var expectedRevision: UInt64
    public var imageID: UUID

    public init(commandID: UUID = UUID(), expectedRevision: UInt64, imageID: UUID) {
        self.commandID = commandID
        self.expectedRevision = expectedRevision
        self.imageID = imageID
    }
}

public struct RemoveImageResult: Codable, Hashable, Sendable {
    public var commandID: UUID
    public var disposition: CommandDisposition
    public var removedImageID: UUID?
    public var snapshot: ServiceSnapshot
    public var error: ServiceErrorDTO?

    public init(
        commandID: UUID,
        disposition: CommandDisposition,
        removedImageID: UUID? = nil,
        snapshot: ServiceSnapshot,
        error: ServiceErrorDTO? = nil
    ) {
        self.commandID = commandID
        self.disposition = disposition
        self.removedImageID = removedImageID
        self.snapshot = snapshot
        self.error = error
    }
}

public struct DiagnosticRequest: Codable, Hashable, Sendable {
    public var commandID: UUID
    public var kind: DiagnosticKind

    public init(commandID: UUID = UUID(), kind: DiagnosticKind) {
        self.commandID = commandID
        self.kind = kind
    }
}

public struct DiagnosticResponse: Codable, Hashable, Sendable {
    public var commandID: UUID
    public var report: DiagnosticReport?
    public var error: ServiceErrorDTO?

    public init(commandID: UUID, report: DiagnosticReport? = nil, error: ServiceErrorDTO? = nil) {
        self.commandID = commandID
        self.report = report
        self.error = error
    }
}

public struct EventSubscriptionRequest: Codable, Hashable, Sendable {
    public var afterSequence: UInt64
    public init(afterSequence: UInt64 = 0) { self.afterSequence = afterSequence }
}

public enum ServiceEventPayload: Codable, Hashable, Sendable {
    case snapshotChanged(revision: UInt64)
    case stateChanged(ServiceState)
    case importJobChanged(ImportJob)
    case sessionChanged(ClientSession)
    case diagnosticCompleted(DiagnosticReport)
    case log(level: DiagnosticSeverity, message: String)
}

public struct ServiceEvent: Codable, Hashable, Sendable {
    public var sequence: UInt64
    public var timestamp: Date
    public var payload: ServiceEventPayload

    public init(sequence: UInt64, timestamp: Date = Date(), payload: ServiceEventPayload) {
        self.sequence = sequence
        self.timestamp = timestamp
        self.payload = payload
    }
}
