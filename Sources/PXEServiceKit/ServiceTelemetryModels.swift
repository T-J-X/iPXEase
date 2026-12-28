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
        var observations = lines.prefix(limit).compactMap { line -> DNSMasqRuntimeObservation? in
            // A line we cannot inspect is a loss, unlike an ordinary diagnostic.
            guard line.utf8.count <= Self.maximumLineBytes else {
                return .gap(droppedOutputCount: 1)
            }
            return parse(String(line))
        }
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

    /// Classify the decoded inner route without rewriting it. The generation
    /// manifest still authorizes the exact route before any transfer starts.
    static func generationResource(for route: String) -> Self? {
        if route.hasPrefix("/boot/profile/"), route.hasSuffix(".ipxe") {
            let id = route.dropFirst("/boot/profile/".count).dropLast(".ipxe".count)
            guard let profileID = UUID(uuidString: String(id)) else { return nil }
            return Self(kind: .imageScript, profileID: profileID)
        }
        if route.hasPrefix("/assets/") {
            let parts = route.dropFirst("/assets/".count)
                .split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, !parts[1].isEmpty,
                  let imageID = UUID(uuidString: String(parts[0])) else { return nil }
            return Self(kind: .asset, imageID: imageID)
        }
        if route.hasPrefix("/unattended/") { return Self(kind: .unattended) }
        return nil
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

extension HTTPTransferResource {
    func cacheControl(for fileURL: URL) -> String {
        guard kind == .asset, fileURL.pathExtension.lowercased() != "ipxe" else { return "no-store" }
        // Windows answers and launchers use the normal asset route. Both Active and
        // on-demand generations resolve them beneath the same sealed session directory.
        if fileURL.pathComponents.dropLast().suffix(2).elementsEqual(["assets", "session"]) {
            return "no-store"
        }
        return "public, max-age=3600"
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

    /// A queued completion retains the worker's timestamp. A future report
    /// cannot become a live rate later, and a late reply must not replace a
    /// newer measurement. Recover if a clock rollback put the old rate ahead.
    func completedRate(
        receivedAt: Date, replacing previous: Date?
    ) -> (bytesPerSecond: Int64, observedAt: Date)? {
        guard phase == .completed, elapsedNanoseconds > 0, bytesTransferred >= 0,
              observedAt.timeIntervalSince1970.isFinite, observedAt <= receivedAt else { return nil }
        if let previous, previous <= receivedAt, observedAt < previous { return nil }
        return (
            ServiceTransferObservation.wholeBytesPerSecond(
                byteCount: bytesTransferred, elapsedNanoseconds: elapsedNanoseconds
            ),
            observedAt
        )
    }

    public static func decodeTelemetryLine(_ line: String) throws -> Self? {
        // This is a wire prefix. A combining scalar in the body can extend
        // its trailing space into a different Swift Character.
        guard line.utf8.starts(with: linePrefix.utf8) else { return nil }
        let encoded = line.utf8.dropFirst(linePrefix.utf8.count)
        guard !encoded.isEmpty, encoded.count <= maximumEncodedBytes else {
            throw HTTPTransferTelemetryContractError.invalid
        }
        let record = try JSONDecoder().decode(Self.self, from: Data(encoded))
        try record.validate()
        return record
    }
}

extension PXECore.ThroughputSnapshot {
    /// Compare at the response boundary. A snapshot can suspend long enough for
    /// a rate to expire or for a new transfer to finish while it is being built.
    func rateObservation(
        observedAt: Date, reportedAt: Date, monitoring: Bool
    ) -> PXECore.TelemetryValue<Self> {
        let age = reportedAt.timeIntervalSince(observedAt)
        guard monitoring, (0...15).contains(age) else {
            return .stale(value: self, observedAt: observedAt)
        }
        return .available(value: self, observedAt: observedAt)
    }
}

/// One reader numbers bounded chunks in stream order. A discarded prefix
/// consumes a position too. A slow consumer can then locate each loss even
/// if it already dequeued an older, intact chunk when the buffer overflowed.
struct ProcessOutputChunk: Sendable {
    static let maximumChunkByteCount = 16 * 1_024
    static let maximumBufferedChunks = 32
    let data: Data
    private let position: UInt64

    static func makeStream() -> (stream: AsyncStream<Self>, continuation: AsyncStream<Self>.Continuation) {
        // The newest chunk is retained, so any loss is observed before
        // processing its successor, including the final chunk at EOF.
        AsyncStream.makeStream(of: Self.self, bufferingPolicy: .bufferingNewest(maximumBufferedChunks))
    }

    struct Reader {
        private var position: UInt64 = 0

        mutating func chunk(_ data: Data) -> ProcessOutputChunk {
            let bounded: Data
            if data.count > maximumChunkByteCount {
                position &+= 1
                bounded = Data(data.suffix(maximumChunkByteCount))
            } else {
                bounded = data
            }
            defer { position &+= 1 }
            return ProcessOutputChunk(data: bounded, position: position)
        }
    }

    struct Cursor {
        private var expectedPosition: UInt64 = 0

        mutating func dropped(before chunk: ProcessOutputChunk) -> Int {
            defer { expectedPosition = chunk.position &+ 1 }
            return Int(clamping: chunk.position &- expectedPosition)
        }
    }
}

struct DNSMasqOutputFramer: Sendable {
    static let maximumPendingByteCount = 64 * 1_024
    private var pending = Data()
    private var discardingUntilNewline = false

    mutating func ingest(
        _ data: Data,
        streamLoss: Bool = false,
        onOversizedLine: () -> Void = {}
    ) -> [String] {
        var outputs = [String]()
        var data = data
        if streamLoss {
            pending.removeAll(keepingCapacity: true)
            discardingUntilNewline = true
            outputs.append("[dnsmasq output dropped before redaction]\n")
        }
        if discardingUntilNewline {
            guard let newline = data.firstIndex(of: 0x0A) else { return outputs }
            data = Data(data[data.index(after: newline)...])
            discardingUntilNewline = false
        }
        pending.append(data)
        if let newline = pending.lastIndex(of: 0x0A) {
            let end = pending.index(after: newline)
            outputs.append(String(decoding: pending[..<end], as: UTF8.self))
            pending.removeSubrange(..<end)
        }
        if pending.count > Self.maximumPendingByteCount {
            onOversizedLine()
            pending.removeAll(keepingCapacity: true)
            discardingUntilNewline = true
            outputs.append("[oversized dnsmasq output line dropped before redaction]\n")
        }
        return outputs
    }

    mutating func finish() -> [String] {
        var outputs = [String]()
        if !discardingUntilNewline, !pending.isEmpty {
            outputs.append(String(decoding: pending, as: UTF8.self))
        }
        pending.removeAll(keepingCapacity: false)
        discardingUntilNewline = false
        return outputs
    }
}

struct ChildProcessOutputFramer: Sendable {
    static let maximumPendingByteCount = 64 * 1_024
    private var pending = Data()
    private var discardingUntilNewline = false

    mutating func ingest(
        _ incoming: Data,
        streamLoss: Bool = false,
        onOversizedTelemetry: () -> Void = {}
    ) -> [String] {
        var data = incoming
        var lines: [String] = []
        if streamLoss {
            pending.removeAll(keepingCapacity: true)
            discardingUntilNewline = true
            lines.append("[child output dropped before telemetry parsing]\n")
        }
        if discardingUntilNewline {
            guard let newline = data.firstIndex(of: 0x0A) else { return lines }
            data = Data(data[data.index(after: newline)...])
            discardingUntilNewline = false
        }
        pending.append(data)
        while let newline = pending.firstIndex(of: 0x0A) {
            let end = pending.index(after: newline)
            lines.append(String(decoding: pending[..<end], as: UTF8.self))
            pending.removeSubrange(..<end)
        }
        if pending.count > Self.maximumPendingByteCount {
            if pending.starts(with: HTTPTransferTelemetryRecord.linePrefix.utf8) {
                onOversizedTelemetry()
            }
            pending.removeAll(keepingCapacity: true)
            discardingUntilNewline = true
            lines.append("[oversized child output line dropped before telemetry parsing]\n")
        }
        return lines
    }

    mutating func finish() -> [String] {
        var lines = [String]()
        if !discardingUntilNewline, !pending.isEmpty {
            lines.append(String(decoding: pending, as: UTF8.self))
        }
        pending.removeAll(keepingCapacity: false)
        discardingUntilNewline = false
        return lines
    }
}
