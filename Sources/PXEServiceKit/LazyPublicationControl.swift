import Darwin
import Foundation
import PXECore

public struct LazyPublicationControlRequest: Codable, Hashable, Sendable {
    public static let maximumEncodedBytes = 4 * 1_024

    public let catalogueGenerationID: UUID
    public let capabilityToken: String
    public let clientAddress: String

    public init(
        catalogueGenerationID: UUID,
        capabilityToken: String,
        clientAddress: String
    ) throws {
        guard catalogueGenerationID != PXECoreContractIdentifiers.zeroUUID,
              capabilityToken.count == 64,
              capabilityToken.allSatisfy({
                  ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "f")
              }),
              (try? PXECore.IPv4Address(clientAddress)) != nil else {
            throw ServiceError.invalidConfiguration(
                "The lazy-publication control request is malformed."
            )
        }
        self.catalogueGenerationID = catalogueGenerationID
        self.capabilityToken = capabilityToken
        self.clientAddress = clientAddress
    }

    public func validate() throws {
        _ = try Self(
            catalogueGenerationID: catalogueGenerationID,
            capabilityToken: capabilityToken,
            clientAddress: clientAddress
        )
    }
}

public struct LazyPublicationControlResponse: Codable, Hashable, Sendable {
    public let outcome: PXECore.BootCatalogueSelectionOutcome

    public init(outcome: PXECore.BootCatalogueSelectionOutcome) {
        self.outcome = outcome
    }
}

public enum LazyPublicationPreparationResult: Sendable, Equatable {
    case loaded(
        generationID: UUID,
        identity: PXECore.BootCataloguePayloadIdentity,
        bootScriptPath: PXECore.ManagedRelativePath
    )
    case unavailable(reason: String)
}

public struct LazyPublicationSelectionRetirement: Sendable, Equatable {
    public let catalogueGenerationID: UUID
    public let capabilityToken: String
    public let clientBinding: String
    public let preparedGenerationID: UUID?
    public let removesSelectionState: Bool

    fileprivate init(
        catalogueGenerationID: UUID,
        capabilityToken: String,
        clientBinding: String,
        preparedGenerationID: UUID?,
        removesSelectionState: Bool
    ) {
        self.catalogueGenerationID = catalogueGenerationID
        self.capabilityToken = capabilityToken
        self.clientBinding = clientBinding
        self.preparedGenerationID = preparedGenerationID
        self.removesSelectionState = removesSelectionState
    }
}

/// Exact counted ownership for prepared-generation pins held by lazy
/// selections. One prepared generation may be reused by several client-bound
/// selections, so a Set cannot represent the release authority safely.
struct LazyPublicationPreparedGenerationOwnership: Sendable, Equatable {
    private var pinCounts: [UUID: Int] = [:]

    var isEmpty: Bool { pinCounts.isEmpty }

    mutating func recordRetain(_ generationID: UUID) {
        pinCounts[generationID, default: 0] += 1
    }

    /// Consumes exactly one locally owned pin. A false result means stop or a
    /// previous retirement already drained that receipt, so the publisher
    /// must not be decremented again.
    mutating func consumeRetirement(_ generationID: UUID) -> Bool {
        guard let count = pinCounts[generationID], count > 0 else { return false }
        if count == 1 {
            pinCounts.removeValue(forKey: generationID)
        } else {
            pinCounts[generationID] = count - 1
        }
        return true
    }

    mutating func drain() -> [(generationID: UUID, count: Int)] {
        let drained = pinCounts.map { (generationID: $0.key, count: $0.value) }
            .sorted { $0.generationID.uuidString < $1.generationID.uuidString }
        pinCounts.removeAll(keepingCapacity: true)
        return drained
    }
}

public struct LazyPublicationCoordinatorSnapshot: Sendable, Equatable {
    public let preparingCount: Int
    public let loadedCount: Int
    public let unavailableCount: Int
    public let trackedSelectionCount: Int

    fileprivate init(
        preparingCount: Int,
        loadedCount: Int,
        unavailableCount: Int,
        trackedSelectionCount: Int
    ) {
        self.preparingCount = preparingCount
        self.loadedCount = loadedCount
        self.unavailableCount = unavailableCount
        self.trackedSelectionCount = trackedSelectionCount
    }
}

/// Bounded daemon-side single-flight state for opaque catalogue routes.
///
/// The caller must first map `request.clientAddress` to one authoritative live
/// DHCP/session MAC. A capability token by itself is intentionally not enough
/// to enter this actor. Work starts once, returns Preparing immediately, and a
/// poll of the same generation/token/MAC observes the retained result.
public actor LazyPublicationSelectionCoordinator {
    public typealias Preparation = @Sendable (
        LazyPublicationControlRequest,
        String
    ) async throws -> LazyPublicationPreparationResult
    public typealias Retirement = @Sendable (
        LazyPublicationSelectionRetirement
    ) async -> Void

    private struct Key: Hashable, Sendable {
        let catalogueGenerationID: UUID
        let capabilityToken: String
        let clientBinding: String
    }

    private enum State: Sendable {
        case preparing
        case loaded(
            generationID: UUID,
            identity: PXECore.BootCataloguePayloadIdentity,
            bootScriptPath: PXECore.ManagedRelativePath
        )
        case unavailable(reason: String)
    }

    private struct Record: Sendable {
        let attemptID: UUID
        let startedAt: Date
        var lastAccessedAt: Date
        var state: State
        var task: Task<LazyPublicationPreparationResult, Never>?
    }

    private enum TrackingCapacityReservation: Sendable {
        case available
        case retiring(key: Key, state: State)
    }

    public static let defaultMaximumConcurrentPreparations = 4
    public static let defaultMaximumStartsPerMinutePerClient = 8
    public static let defaultMaximumTrackedSelections = 128
    public static let defaultTerminalLifetime: TimeInterval = 2 * 60 * 60

    private let maximumConcurrentPreparations: Int
    private let maximumStartsPerMinutePerClient: Int
    private let maximumTrackedSelections: Int
    private let terminalLifetime: TimeInterval
    private let now: @Sendable () -> Date
    private let preparation: Preparation
    private let retirement: Retirement
    private var records: [Key: Record] = [:]
    private var startsByClient: [String: [Date]] = [:]
    private var retiringKeys: Set<Key> = []

    public init(
        maximumConcurrentPreparations: Int = defaultMaximumConcurrentPreparations,
        maximumStartsPerMinutePerClient: Int = defaultMaximumStartsPerMinutePerClient,
        maximumTrackedSelections: Int = defaultMaximumTrackedSelections,
        terminalLifetime: TimeInterval = defaultTerminalLifetime,
        now: @escaping @Sendable () -> Date = Date.init,
        preparation: @escaping Preparation,
        retirement: @escaping Retirement = { _ in }
    ) throws {
        guard (1...16).contains(maximumConcurrentPreparations),
              (1...60).contains(maximumStartsPerMinutePerClient),
              (1...1_024).contains(maximumTrackedSelections),
              terminalLifetime >= 60,
              terminalLifetime <= 24 * 60 * 60 else {
            throw ServiceError.invalidConfiguration(
                "The lazy-publication coordinator bounds are invalid."
            )
        }
        self.maximumConcurrentPreparations = maximumConcurrentPreparations
        self.maximumStartsPerMinutePerClient = maximumStartsPerMinutePerClient
        self.maximumTrackedSelections = maximumTrackedSelections
        self.terminalLifetime = terminalLifetime
        self.now = now
        self.preparation = preparation
        self.retirement = retirement
    }

    public func outcome(
        for request: LazyPublicationControlRequest,
        clientBinding: String
    ) async -> PXECore.BootCatalogueSelectionOutcome {
        do {
            try request.validate()
        } catch {
            return .unavailable(reason: "The catalogue selection request is invalid.")
        }
        guard Self.isCanonicalClientBinding(clientBinding) else {
            return .unavailable(
                reason: "An authoritative client session is required for preparation."
            )
        }
        let observedAt = now()
        await prune(at: observedAt)
        let key = Key(
            catalogueGenerationID: request.catalogueGenerationID,
            capabilityToken: request.capabilityToken,
            clientBinding: clientBinding
        )
        if retiringKeys.contains(key) {
            return .preparing(retryAfterSeconds: 1)
        }
        if var record = records[key] {
            record.lastAccessedAt = observedAt
            records[key] = record
            return Self.outcome(for: record.state)
        }

        guard records.values.reduce(0, { count, record in
            if case .preparing = record.state { return count + 1 }
            return count
        }) < maximumConcurrentPreparations else {
            return .unavailable(
                reason: "The preparation queue is busy. Return to the catalogue and retry."
            )
        }
        var starts = startsByClient[clientBinding, default: []].filter {
            $0 > observedAt.addingTimeInterval(-60)
        }
        guard starts.count < maximumStartsPerMinutePerClient else {
            startsByClient[clientBinding] = starts
            return .unavailable(
                reason: "Too many preparations were requested for this client. Retry shortly."
            )
        }
        guard let trackingReservation = reserveTrackingCapacity() else {
            return .unavailable(
                reason: "The bounded preparation cache is busy. Retry shortly."
            )
        }

        // Reserve rate, concurrent-preparation, and tracking authority before
        // an evicted selection's retirement can suspend and reenter the actor.
        starts.append(observedAt)
        startsByClient[clientBinding] = starts
        let attemptID = UUID()
        records[key] = Record(
            attemptID: attemptID,
            startedAt: observedAt,
            lastAccessedAt: observedAt,
            state: .preparing,
            task: nil
        )
        if case .retiring(let retiredKey, let retiredState) = trackingReservation {
            await retireRemoved(key: retiredKey, state: retiredState)
        }

        guard var record = records[key], record.attemptID == attemptID else {
            if let replacement = records[key] {
                return Self.outcome(for: replacement.state)
            }
            return .preparing(retryAfterSeconds: 1)
        }
        let preparation = self.preparation
        let task = Task<LazyPublicationPreparationResult, Never> {
            do {
                try Task.checkCancellation()
                return try await preparation(request, clientBinding)
            } catch is CancellationError {
                return .unavailable(reason: "Preparation was cancelled because the service stopped.")
            } catch {
                return .unavailable(
                    reason: "The selected media could not be prepared safely."
                )
            }
        }
        record.task = task
        records[key] = record
        // Retain the coordinator until this attempt has reached its terminal
        // result. `Task.cancel()` is cooperative, so a preparation may still
        // publish and pin a generation after the daemon invalidates the key.
        // The completion path must remain alive to retire that late receipt.
        Task {
            let result = await task.value
            await self.complete(
                key: key,
                attemptID: attemptID,
                result: result
            )
        }
        return .preparing(retryAfterSeconds: 2)
    }

    public func invalidateSelections(except generationID: UUID? = nil) async {
        let removed = records.filter { key, _ in
            key.catalogueGenerationID != generationID
        }
        records = records.filter { key, _ in
            key.catalogueGenerationID == generationID
        }
        retiringKeys.formUnion(removed.keys)
        for record in removed.values { record.task?.cancel() }
        for (key, record) in removed {
            await retireRemoved(key: key, state: record.state)
        }
        if generationID == nil { startsByClient.removeAll(keepingCapacity: true) }
    }

    public func snapshot() -> LazyPublicationCoordinatorSnapshot {
        var preparing = 0
        var loaded = 0
        var unavailable = 0
        for record in records.values {
            switch record.state {
            case .preparing: preparing += 1
            case .loaded: loaded += 1
            case .unavailable: unavailable += 1
            }
        }
        return LazyPublicationCoordinatorSnapshot(
            preparingCount: preparing,
            loadedCount: loaded,
            unavailableCount: unavailable,
            trackedSelectionCount: records.count
        )
    }

    private func complete(
        key: Key,
        attemptID: UUID,
        result: LazyPublicationPreparationResult
    ) async {
        guard var record = records[key], record.attemptID == attemptID else {
            if case .loaded(let generationID, _, _) = result {
                let removesSelectionState = records[key] == nil
                if removesSelectionState { retiringKeys.insert(key) }
                await retirement(LazyPublicationSelectionRetirement(
                    catalogueGenerationID: key.catalogueGenerationID,
                    capabilityToken: key.capabilityToken,
                    clientBinding: key.clientBinding,
                    preparedGenerationID: generationID,
                    removesSelectionState: removesSelectionState
                ))
                if removesSelectionState { retiringKeys.remove(key) }
            }
            return
        }
        record.task = nil
        record.lastAccessedAt = now()
        switch result {
        case .loaded(let generationID, let identity, let bootScriptPath):
            record.state = .loaded(
                generationID: generationID,
                identity: identity,
                bootScriptPath: bootScriptPath
            )
        case .unavailable(let reason):
            record.state = .unavailable(
                reason: Self.safeUnavailableReason(reason)
            )
        }
        records[key] = record
    }

    private func prune(at observedAt: Date) async {
        let cutoff = observedAt.addingTimeInterval(-terminalLifetime)
        let expired = records.filter { _, record in
            guard record.lastAccessedAt <= cutoff else { return false }
            if case .preparing = record.state { return false }
            return true
        }
        for key in expired.keys {
            records.removeValue(forKey: key)
        }
        retiringKeys.formUnion(expired.keys)
        for (key, record) in expired {
            await retireRemoved(key: key, state: record.state)
        }
        let rateCutoff = observedAt.addingTimeInterval(-60)
        startsByClient = startsByClient.compactMapValues { values in
            let retained = values.filter { $0 > rateCutoff }
            return retained.isEmpty ? nil : retained
        }
    }

    private func reserveTrackingCapacity() -> TrackingCapacityReservation? {
        guard records.count >= maximumTrackedSelections else { return .available }
        let terminal = records
            .filter { _, record in
                if case .preparing = record.state { return false }
                return true
            }
            .min { lhs, rhs in
                if lhs.value.lastAccessedAt == rhs.value.lastAccessedAt {
                    return lhs.key.capabilityToken < rhs.key.capabilityToken
                }
                return lhs.value.lastAccessedAt < rhs.value.lastAccessedAt
        }
        guard let terminal else { return nil }
        records.removeValue(forKey: terminal.key)
        retiringKeys.insert(terminal.key)
        return .retiring(key: terminal.key, state: terminal.value.state)
    }

    private func retireRemoved(key: Key, state: State) async {
        let preparedGenerationID: UUID? = switch state {
        case .loaded(let generationID, _, _): generationID
        case .preparing, .unavailable: nil
        }
        await retirement(LazyPublicationSelectionRetirement(
            catalogueGenerationID: key.catalogueGenerationID,
            capabilityToken: key.capabilityToken,
            clientBinding: key.clientBinding,
            preparedGenerationID: preparedGenerationID,
            removesSelectionState: true
        ))
        retiringKeys.remove(key)
    }

    private static func outcome(for state: State) -> PXECore.BootCatalogueSelectionOutcome {
        switch state {
        case .preparing:
            .preparing(retryAfterSeconds: 2)
        case .loaded(_, let identity, let bootScriptPath):
            .loaded(identity: identity, bootScriptPath: bootScriptPath)
        case .unavailable(let reason):
            .unavailable(reason: reason)
        }
    }

    private static func isCanonicalClientBinding(_ value: String) -> Bool {
        value.count == 12 && value.allSatisfy {
            ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "f")
        }
    }

    private static func safeUnavailableReason(_ value: String) -> String {
        let singleLine = value.unicodeScalars.map { scalar -> Character in
            if scalar.value >= 32, scalar.value != 127 { return Character(scalar) }
            return " "
        }
        let trimmed = String(singleLine)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return "The selected media could not be prepared safely."
        }
        return String(trimmed.prefix(512))
    }
}

public final class LazyPublicationControlClient: @unchecked Sendable {
    private let socketPath: String

    public init(socketURL: URL) throws {
        guard socketURL.isFileURL,
              socketURL.path.hasPrefix("/"),
              socketURL.path.utf8.count < MemoryLayout<sockaddr_un>.size - 2 else {
            throw ServiceError.invalidConfiguration(
                "The lazy-publication control socket path is invalid."
            )
        }
        socketPath = socketURL.standardizedFileURL.path
    }

    public func request(
        _ request: LazyPublicationControlRequest
    ) throws -> LazyPublicationControlResponse {
        try request.validate()
        let descriptor = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw Self.controlUnavailable() }
        defer { close(descriptor) }
        try Self.configureConnectedSocket(descriptor)
        var address = try Self.unixAddress(path: socketPath)
        let connected = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else { throw Self.controlUnavailable() }
        let encoder = JSONEncoder()
        let payload = try encoder.encode(request)
        guard payload.count <= LazyPublicationControlRequest.maximumEncodedBytes else {
            throw ServiceError.invalidConfiguration(
                "The lazy-publication control request exceeds its bound."
            )
        }
        try Self.writeFrame(payload, descriptor: descriptor)
        let responseData = try Self.readFrame(
            descriptor: descriptor,
            maximumBytes: 16 * 1_024
        )
        return try JSONDecoder().decode(LazyPublicationControlResponse.self, from: responseData)
    }

    fileprivate static func unixAddress(path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let bytes = Array(path.utf8CString)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard bytes.count <= capacity else { throw controlUnavailable() }
        withUnsafeMutablePointer(to: &address.sun_path) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: capacity) { destination in
                for index in 0..<bytes.count { destination[index] = bytes[index] }
            }
        }
        return address
    }

    static func configureConnectedSocket(_ descriptor: Int32) throws {
        var suppressSIGPIPE: Int32 = 1
        guard setsockopt(
            descriptor,
            SOL_SOCKET,
            SO_NOSIGPIPE,
            &suppressSIGPIPE,
            socklen_t(MemoryLayout<Int32>.size)
        ) == 0 else {
            throw controlUnavailable()
        }
        configureTimeouts(descriptor)
    }

    private static func configureTimeouts(_ descriptor: Int32) {
        var timeout = timeval(tv_sec: 3, tv_usec: 0)
        withUnsafePointer(to: &timeout) { pointer in
            _ = setsockopt(
                descriptor,
                SOL_SOCKET,
                SO_RCVTIMEO,
                pointer,
                socklen_t(MemoryLayout<timeval>.size)
            )
            _ = setsockopt(
                descriptor,
                SOL_SOCKET,
                SO_SNDTIMEO,
                pointer,
                socklen_t(MemoryLayout<timeval>.size)
            )
        }
    }

    fileprivate static func readFrame(
        descriptor: Int32,
        maximumBytes: Int
    ) throws -> Data {
        let header = try readExactly(descriptor: descriptor, byteCount: 4)
        let length = header.withUnsafeBytes { bytes in
            bytes.loadUnaligned(as: UInt32.self).bigEndian
        }
        guard length > 0, length <= UInt32(maximumBytes) else { throw controlUnavailable() }
        return try readExactly(descriptor: descriptor, byteCount: Int(length))
    }

    static func writeFrame(_ data: Data, descriptor: Int32) throws {
        var length = UInt32(data.count).bigEndian
        let header = withUnsafeBytes(of: &length) { Data($0) }
        try writeAll(header, descriptor: descriptor)
        try writeAll(data, descriptor: descriptor)
    }

    private static func readExactly(descriptor: Int32, byteCount: Int) throws -> Data {
        var result = Data(count: byteCount)
        var offset = 0
        while offset < byteCount {
            let count = result.withUnsafeMutableBytes { bytes in
                Darwin.read(
                    descriptor,
                    bytes.baseAddress?.advanced(by: offset),
                    byteCount - offset
                )
            }
            guard count > 0 else {
                if count < 0, errno == EINTR { continue }
                throw controlUnavailable()
            }
            offset += count
        }
        return result
    }

    static func writeAll(_ data: Data, descriptor: Int32) throws {
        var offset = 0
        while offset < data.count {
            let count = data.withUnsafeBytes { bytes in
                Darwin.write(
                    descriptor,
                    bytes.baseAddress?.advanced(by: offset),
                    data.count - offset
                )
            }
            guard count > 0 else {
                if count < 0, errno == EINTR { continue }
                throw controlUnavailable()
            }
            offset += count
        }
    }

    private static func controlUnavailable() -> ServiceError {
        .invalidConfiguration("The on-demand publication control service is unavailable.")
    }
}

public final class LazyPublicationControlServer: @unchecked Sendable {
    public typealias Handler = @Sendable (
        LazyPublicationControlRequest
    ) async -> LazyPublicationControlResponse

    private let socketURL: URL
    private let allowedPeerUserID: uid_t
    private let readerGroupID: gid_t
    private let handler: Handler
    private let queue = DispatchQueue(label: "dev.pxestudio.lazy-publication-control")
    private let lock = NSLock()
    private var listenerDescriptor: Int32 = -1
    private var source: DispatchSourceRead?

    public init(
        socketURL: URL,
        allowedPeerUserID: uid_t,
        readerGroupID: gid_t,
        handler: @escaping Handler
    ) throws {
        guard allowedPeerUserID > 0,
              readerGroupID > 0,
              socketURL.isFileURL,
              socketURL.path.hasPrefix("/"),
              socketURL.path.utf8.count < MemoryLayout<sockaddr_un>.size - 2 else {
            throw ServiceError.invalidConfiguration(
                "The lazy-publication control server identity is invalid."
            )
        }
        self.socketURL = socketURL.standardizedFileURL
        self.allowedPeerUserID = allowedPeerUserID
        self.readerGroupID = readerGroupID
        self.handler = handler
    }

    public func start() throws {
        try lock.withLock {
            guard listenerDescriptor < 0 else { return }
            if FileManager.default.fileExists(atPath: socketURL.path) {
                var metadata = stat()
                guard lstat(socketURL.path, &metadata) == 0,
                      metadata.st_mode & S_IFMT == S_IFSOCK,
                      metadata.st_uid == geteuid() else {
                    throw ServiceError.invalidConfiguration(
                        "The lazy-publication control socket path is occupied unsafely."
                    )
                }
                guard unlink(socketURL.path) == 0 else {
                    throw ServiceError.invalidConfiguration(
                        "The stale lazy-publication control socket could not be removed."
                    )
                }
            }
            let descriptor = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
            guard descriptor >= 0 else { throw ServiceError.invalidConfiguration("Control socket creation failed.") }
            var address = try LazyPublicationControlClient.unixAddress(path: socketURL.path)
            let bound = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }
            guard bound == 0,
                  chown(socketURL.path, geteuid(), readerGroupID) == 0,
                  chmod(socketURL.path, 0o660) == 0,
                  listen(descriptor, 16) == 0 else {
                close(descriptor)
                _ = unlink(socketURL.path)
                throw ServiceError.invalidConfiguration("Control socket binding failed.")
            }
            _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
            listenerDescriptor = descriptor
            let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
            source.setEventHandler { [weak self] in self?.acceptAvailableConnections() }
            source.setCancelHandler { close(descriptor) }
            self.source = source
            source.resume()
        }
    }

    public func stop() {
        let current = lock.withLock { () -> DispatchSourceRead? in
            guard listenerDescriptor >= 0 else { return nil }
            listenerDescriptor = -1
            let current = source
            source = nil
            return current
        }
        current?.cancel()
        var metadata = stat()
        if lstat(socketURL.path, &metadata) == 0,
           metadata.st_mode & S_IFMT == S_IFSOCK,
           metadata.st_uid == geteuid() {
            _ = unlink(socketURL.path)
        }
    }

    deinit { stop() }

    private func acceptAvailableConnections() {
        while true {
            let listener = lock.withLock { listenerDescriptor }
            guard listener >= 0 else { return }
            let client = Darwin.accept(listener, nil, nil)
            guard client >= 0 else {
                if errno == EINTR { continue }
                return
            }
            do {
                try Self.configureAcceptedSocket(client)
            } catch {
                close(client)
                continue
            }
            queue.async { [weak self] in self?.handleClient(client) }
        }
    }

    static func configureAcceptedSocket(_ descriptor: Int32) throws {
        try LazyPublicationControlClient.configureConnectedSocket(descriptor)
    }

    private func handleClient(_ descriptor: Int32) {
        var peerUserID: uid_t = 0
        var peerGroupID: gid_t = 0
        guard getpeereid(descriptor, &peerUserID, &peerGroupID) == 0,
              peerUserID == allowedPeerUserID else {
            close(descriptor)
            return
        }
        do {
            let data = try LazyPublicationControlClient.readFrame(
                descriptor: descriptor,
                maximumBytes: LazyPublicationControlRequest.maximumEncodedBytes
            )
            let request = try JSONDecoder().decode(LazyPublicationControlRequest.self, from: data)
            try request.validate()
            Task { [handler] in
                let response = await handler(request)
                do {
                    let encoded = try JSONEncoder().encode(response)
                    try LazyPublicationControlClient.writeFrame(encoded, descriptor: descriptor)
                } catch {
                    // The HTTP child treats a closed control channel as a
                    // fail-closed Unavailable response.
                }
                close(descriptor)
            }
        } catch {
            close(descriptor)
        }
    }
}
