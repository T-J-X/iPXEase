import Foundation
import PXECore

enum DataPlaneRuntimeObservation: Sendable, Equatable {
    case dnsmasq(DNSMasqRuntimeObservation)
    case http(HTTPTransferTelemetryRecord)
}

final class BoundedDataPlaneObservationIngress: @unchecked Sendable {
    static let maximumBufferedObservations = 256
    private let continuation: AsyncStream<DataPlaneRuntimeObservation>.Continuation
    private let lock = NSLock()
    private var droppedObservationCount = 0

    init(continuation: AsyncStream<DataPlaneRuntimeObservation>.Continuation) {
        self.continuation = continuation
    }

    func yield(_ observation: DataPlaneRuntimeObservation) {
        if case .dropped = continuation.yield(observation) {
            lock.withLock { droppedObservationCount += 1 }
        }
    }

    func takeDroppedObservationCount() -> Int {
        lock.withLock {
            defer { droppedObservationCount = 0 }
            return droppedObservationCount
        }
    }

    func finish() { continuation.finish() }
}

public enum DNSMasqRuntimeObservation: Sendable, Equatable {
    case gap(droppedOutputCount: Int)
    case discovered(macAddress: PXECore.MACAddress)
    case offered(macAddress: PXECore.MACAddress, ipAddress: PXECore.IPv4Address)
    case acknowledged(
        macAddress: PXECore.MACAddress,
        ipAddress: PXECore.IPv4Address,
        hostName: String?
    )
    case tftpCompleted(ipAddress: PXECore.IPv4Address, absolutePath: String)
}

public struct DNSMasqRuntimeObservationParser: Sendable {
    public static let maximumLineBytes = 8 * 1_024

    public init() {}

    public func parseBounded(_ output: String, maximumLineCount: Int = 128) -> [DNSMasqRuntimeObservation] {
        let lines = output.split(whereSeparator: { $0.isNewline })
        let limit = max(1, maximumLineCount)
        var observations = lines.prefix(limit).compactMap { parse(String($0)) }
        if lines.count > limit {
            observations.append(.gap(droppedOutputCount: lines.count - limit))
        }
        return observations
    }

    public func parse(_ line: String) -> DNSMasqRuntimeObservation? {
        guard !line.isEmpty, line.utf8.count <= Self.maximumLineBytes else { return nil }

        // Match whole event and address fields. Validate the complete hostname
        // below so a long token cannot silently become a different, shorter name.
        if let match = line.firstMatch(of: /(?:^|[\s:])DHCPDISCOVER(?:\([^\r\n)]{1,64}\))?\s+([0-9A-Fa-f]{2}(?::[0-9A-Fa-f]{2}){5})(?:\s|$)/) {
            guard let macAddress = try? PXECore.MACAddress(String(match.1)) else { return nil }
            return .discovered(macAddress: macAddress)
        }
        if let match = line.firstMatch(of: /(?:^|[\s:])DHCPOFFER(?:\([^\r\n)]{1,64}\))?\s+([0-9]{1,3}(?:\.[0-9]{1,3}){3})\s+([0-9A-Fa-f]{2}(?::[0-9A-Fa-f]{2}){5})(?:\s|$)/) {
            guard let ipAddress = try? PXECore.IPv4Address(String(match.1)),
                  let macAddress = try? PXECore.MACAddress(String(match.2)) else { return nil }
            return .offered(macAddress: macAddress, ipAddress: ipAddress)
        }
        if let match = line.firstMatch(of: /(?:^|[\s:])DHCPACK(?:\([^\r\n)]{1,64}\))?\s+([0-9]{1,3}(?:\.[0-9]{1,3}){3})\s+([0-9A-Fa-f]{2}(?::[0-9A-Fa-f]{2}){5})(?:\s+(\S+)?|$)/) {
            guard let ipAddress = try? PXECore.IPv4Address(String(match.1)),
                  let macAddress = try? PXECore.MACAddress(String(match.2)) else { return nil }
            return .acknowledged(
                macAddress: macAddress,
                ipAddress: ipAddress,
                hostName: Self.validatedHostName(match.3.map(String.init))
            )
        }
        if let match = line.firstMatch(of: /(?:^|[\s:])sent\s+([^\r\n]{1,4096}?)\s+to\s+([0-9]{1,3}(?:\.[0-9]{1,3}){3})(?:\s|$)/) {
            let path = String(match.1)
            guard path.hasPrefix("/"), !path.contains("\0"),
                  let ipAddress = try? PXECore.IPv4Address(String(match.2)) else { return nil }
            return .tftpCompleted(ipAddress: ipAddress, absolutePath: path)
        }
        return nil
    }

    private static func validatedHostName(_ proposed: String?) -> String? {
        guard let proposed,
              !proposed.isEmpty,
              proposed.utf8.count <= 255,
              proposed.first?.isLetter == true || proposed.first?.isNumber == true,
              proposed.last?.isLetter == true || proposed.last?.isNumber == true,
              proposed.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }) else {
            return nil
        }
        return proposed
    }
}

public enum HTTPTransferTelemetryPhase: String, Codable, Sendable, Equatable {
    case started
    case completed
    case failed
    case gap
}

public enum HTTPTransferResourceKind: String, Codable, Sendable, Equatable {
    case menu
    case imageScript
    case asset
    case unattended
}

public struct HTTPTransferResource: Codable, Sendable, Equatable {
    public var kind: HTTPTransferResourceKind
    public var imageID: UUID?
    public var profileID: UUID?

    public init(
        kind: HTTPTransferResourceKind,
        imageID: UUID? = nil,
        profileID: UUID? = nil
    ) {
        self.kind = kind
        self.imageID = imageID
        self.profileID = profileID
    }

    public func validate() throws {
        let isValid = switch kind {
        case .menu:
            imageID == nil && profileID == nil
        case .imageScript:
            (imageID == nil) != (profileID == nil)
        case .asset:
            imageID != nil && profileID == nil
        case .unattended:
            imageID == nil && profileID == nil
        }
        guard isValid else {
            throw HTTPTransferTelemetryContractError.invalid
        }
    }
}

public enum HTTPTransferTelemetryContractError: Error, Sendable, Equatable {
    case invalid
}

public struct HTTPTransferTelemetryRecord: Codable, Sendable, Equatable {
    public static let currentVersion = 1
    public static let linePrefix = "PXE_HTTP_TELEMETRY_V1 "
    public static let maximumEncodedBytes = 4 * 1_024

    public var version: Int
    public var phase: HTTPTransferTelemetryPhase
    public var remoteAddress: String?
    public var resource: HTTPTransferResource?
    public var bytesTransferred: Int64
    public var elapsedNanoseconds: UInt64
    public var activeTransferCount: Int
    public var observedAt: Date
    public var droppedRecordCount: Int

    public init(
        version: Int = Self.currentVersion,
        phase: HTTPTransferTelemetryPhase,
        remoteAddress: String? = nil,
        resource: HTTPTransferResource? = nil,
        bytesTransferred: Int64 = 0,
        elapsedNanoseconds: UInt64 = 0,
        activeTransferCount: Int = 0,
        observedAt: Date = Date(),
        droppedRecordCount: Int = 0
    ) {
        self.version = version
        self.phase = phase
        self.remoteAddress = remoteAddress
        self.resource = resource
        self.bytesTransferred = bytesTransferred
        self.elapsedNanoseconds = elapsedNanoseconds
        self.activeTransferCount = activeTransferCount
        self.observedAt = observedAt
        self.droppedRecordCount = droppedRecordCount
    }

    public func validate() throws {
        guard version == Self.currentVersion,
              observedAt.timeIntervalSince1970.isFinite,
              bytesTransferred >= 0,
              (0...1_024).contains(activeTransferCount),
              droppedRecordCount >= 0 else {
            throw HTTPTransferTelemetryContractError.invalid
        }
        if let remoteAddress { _ = try PXECore.IPv4Address(remoteAddress) }
        try resource?.validate()
        switch phase {
        case .started:
            guard resource != nil, bytesTransferred == 0, elapsedNanoseconds == 0,
                  droppedRecordCount == 0 else { throw HTTPTransferTelemetryContractError.invalid }
        case .completed:
            guard resource != nil, elapsedNanoseconds > 0,
                  droppedRecordCount == 0 else { throw HTTPTransferTelemetryContractError.invalid }
        case .failed:
            guard resource != nil, bytesTransferred == 0, elapsedNanoseconds > 0,
                  droppedRecordCount == 0 else { throw HTTPTransferTelemetryContractError.invalid }
        case .gap:
            guard remoteAddress == nil, resource == nil, bytesTransferred == 0,
                  elapsedNanoseconds == 0, droppedRecordCount > 0 else {
                throw HTTPTransferTelemetryContractError.invalid
            }
        }
        guard try JSONEncoder().encode(self).count <= Self.maximumEncodedBytes else {
            throw HTTPTransferTelemetryContractError.invalid
        }
    }

    public static func decodeTelemetryLine(_ line: String) throws -> Self? {
        guard line.hasPrefix(linePrefix) else { return nil }
        let encoded = line.dropFirst(linePrefix.count)
        guard !encoded.isEmpty, encoded.utf8.count <= maximumEncodedBytes else {
            throw HTTPTransferTelemetryContractError.invalid
        }
        let record = try JSONDecoder().decode(Self.self, from: Data(encoded.utf8))
        try record.validate()
        return record
    }
}
