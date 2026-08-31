import CryptoKit
import Darwin
import Foundation
import PXECore

/// A Sendable copy of a UDP peer address (the C layout is a plain value).
public struct MiniTFTPPeerAddress: @unchecked Sendable {
    public let sockaddr: sockaddr_in

    public init(_ address: sockaddr_in) {
        self.sockaddr = address
    }
}

private enum MiniTFTPPayloadFileAuthority {
    private static let sealedDirectoryPermissions = mode_t(0o550)
    private static let sealedFilePermissions = mode_t(0o440)
    private static let readChunkByteCount = 1_048_576

    static func verify(
        payloadRoot: URL,
        manifest: MiniTFTPPayloadManifest,
        ownerUserIdentifier: UInt32
    ) throws {
        try manifest.validate()
        let rootDescriptor = try openValidatedRoot(
            at: payloadRoot,
            ownerUserIdentifier: ownerUserIdentifier
        )
        Darwin.close(rootDescriptor)
        for entry in manifest.entries {
            _ = try read(
                entry: entry,
                payloadRoot: payloadRoot,
                ownerUserIdentifier: ownerUserIdentifier
            )
        }
    }

    static func read(
        entry: MiniTFTPPayloadManifest.Entry,
        payloadRoot: URL,
        ownerUserIdentifier: UInt32
    ) throws -> Data {
        var directoryDescriptor = try openValidatedRoot(
            at: payloadRoot,
            ownerUserIdentifier: ownerUserIdentifier
        )
        defer { Darwin.close(directoryDescriptor) }

        let components = entry.relativePath.split(
            separator: "/",
            omittingEmptySubsequences: false
        ).map(String.init)
        guard let filename = components.last else {
            throw MiniTFTPPayloadError.unsafeManifestPath(entry.relativePath)
        }
        var walkedComponents: [String] = []
        for component in components.dropLast() {
            walkedComponents.append(component)
            let next = Darwin.openat(
                directoryDescriptor,
                component,
                O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
            )
            guard next >= 0 else {
                throw MiniTFTPPayloadError.payloadDirectoryInvalid(
                    walkedComponents.joined(separator: "/")
                )
            }
            do {
                try validateDirectory(
                    descriptor: next,
                    ownerUserIdentifier: ownerUserIdentifier,
                    relativePath: walkedComponents.joined(separator: "/")
                )
            } catch {
                Darwin.close(next)
                throw error
            }
            Darwin.close(directoryDescriptor)
            directoryDescriptor = next
        }

        let fileDescriptor = Darwin.openat(
            directoryDescriptor,
            filename,
            O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW
        )
        guard fileDescriptor >= 0 else {
            if errno == ENOENT {
                throw MiniTFTPPayloadError.payloadFileMissing(entry.relativePath)
            }
            throw MiniTFTPPayloadError.payloadFileInvalid(entry.relativePath)
        }
        defer { Darwin.close(fileDescriptor) }

        let before = try validatedFileMetadata(
            descriptor: fileDescriptor,
            entry: entry,
            ownerUserIdentifier: ownerUserIdentifier
        )
        var result = Data()
        result.reserveCapacity(Int(entry.byteCount))
        var hasher = SHA256()
        var buffer = [UInt8](repeating: 0, count: readChunkByteCount)
        while true {
            let count = buffer.withUnsafeMutableBytes { rawBuffer in
                Darwin.read(fileDescriptor, rawBuffer.baseAddress, rawBuffer.count)
            }
            if count < 0, errno == EINTR {
                continue
            }
            guard count >= 0 else {
                throw MiniTFTPPayloadError.manifestFileUnreadable(entry.relativePath)
            }
            guard count > 0 else { break }
            guard result.count <= Int(entry.byteCount) - count else {
                throw MiniTFTPPayloadError.payloadByteCountMismatch(entry.relativePath)
            }
            let chunk = Data(buffer.prefix(count))
            hasher.update(data: chunk)
            result.append(chunk)
        }
        guard result.count == Int(entry.byteCount) else {
            throw MiniTFTPPayloadError.payloadByteCountMismatch(entry.relativePath)
        }
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        guard digest == entry.sha256 else {
            throw MiniTFTPPayloadError.payloadHashMismatch(entry.relativePath)
        }
        let after = try validatedFileMetadata(
            descriptor: fileDescriptor,
            entry: entry,
            ownerUserIdentifier: ownerUserIdentifier
        )
        guard before.st_dev == after.st_dev,
              before.st_ino == after.st_ino,
              before.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec,
              before.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec,
              before.st_ctimespec.tv_sec == after.st_ctimespec.tv_sec,
              before.st_ctimespec.tv_nsec == after.st_ctimespec.tv_nsec else {
            throw MiniTFTPPayloadError.payloadFileInvalid(entry.relativePath)
        }
        return result
    }

    private static func openValidatedRoot(
        at payloadRoot: URL,
        ownerUserIdentifier: UInt32
    ) throws -> Int32 {
        guard ownerUserIdentifier > 0 else {
            throw MiniTFTPServerError.invalidOwnerUserIdentifier
        }
        let descriptor: Int32
        do {
            descriptor = try RunnerSecureFilesystem.openTrustedDirectory(
                at: payloadRoot,
                userIdentifier: ownerUserIdentifier
            )
        } catch {
            throw MiniTFTPPayloadError.payloadRootInvalid
        }
        do {
            try validateDirectory(
                descriptor: descriptor,
                ownerUserIdentifier: ownerUserIdentifier,
                relativePath: ""
            )
            return descriptor
        } catch {
            Darwin.close(descriptor)
            throw error
        }
    }

    private static func validateDirectory(
        descriptor: Int32,
        ownerUserIdentifier: UInt32,
        relativePath: String
    ) throws {
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == uid_t(ownerUserIdentifier),
              metadata.st_nlink >= 1,
              metadata.st_mode & mode_t(0o7777) == sealedDirectoryPermissions else {
            if relativePath.isEmpty {
                throw MiniTFTPPayloadError.payloadRootInvalid
            }
            throw MiniTFTPPayloadError.payloadDirectoryInvalid(relativePath)
        }
    }

    private static func validatedFileMetadata(
        descriptor: Int32,
        entry: MiniTFTPPayloadManifest.Entry,
        ownerUserIdentifier: UInt32
    ) throws -> stat {
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == uid_t(ownerUserIdentifier),
              metadata.st_nlink == 1,
              metadata.st_mode & mode_t(0o7777) == sealedFilePermissions else {
            throw MiniTFTPPayloadError.payloadFileInvalid(entry.relativePath)
        }
        guard metadata.st_size == entry.byteCount else {
            throw MiniTFTPPayloadError.payloadByteCountMismatch(entry.relativePath)
        }
        return metadata
    }
}

final class MiniTFTPTransferSocket: @unchecked Sendable {
    private let lock = NSLock()
    private var descriptor: Int32?

    init(descriptor: Int32) {
        self.descriptor = descriptor
    }

    func fileDescriptor() throws -> Int32 {
        lock.lock()
        defer { lock.unlock() }
        guard let descriptor else {
            throw CancellationError()
        }
        return descriptor
    }

    func shutdown() {
        lock.lock()
        defer { lock.unlock() }
        guard let descriptor else { return }
        _ = Darwin.shutdown(descriptor, SHUT_RDWR)
    }

    func close() {
        lock.lock()
        defer { lock.unlock() }
        guard let descriptor else { return }
        self.descriptor = nil
        _ = Darwin.close(descriptor)
    }

    deinit {
        close()
    }
}

private final class MiniTFTPDispatchCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}

struct MiniTFTPTransferSupervisorSnapshot: Equatable, Sendable {
    let generation: UInt64
    let isAccepting: Bool
    let activeCount: Int
    let peakActiveCount: Int
    let rejectedCount: Int
}

final class MiniTFTPTransferSupervisor: @unchecked Sendable {
    final class Permit: @unchecked Sendable {
        fileprivate let identifier: UUID
        fileprivate let generation: UInt64
        private let supervisor: MiniTFTPTransferSupervisor
        private let finishLock = NSLock()
        private var didFinish = false

        fileprivate init(
            identifier: UUID,
            generation: UInt64,
            supervisor: MiniTFTPTransferSupervisor
        ) {
            self.identifier = identifier
            self.generation = generation
            self.supervisor = supervisor
        }

        func register(task: Task<Void, Never>) {
            supervisor.register(task: task, for: self)
        }

        @discardableResult
        func attach(socket: MiniTFTPTransferSocket) -> Bool {
            supervisor.attach(socket: socket, to: self)
        }

        func checkCurrent() throws {
            try Task.checkCancellation()
            guard supervisor.isCurrent(self) else {
                throw CancellationError()
            }
        }

        func finish() {
            finishLock.lock()
            guard !didFinish else {
                finishLock.unlock()
                return
            }
            didFinish = true
            finishLock.unlock()
            supervisor.finish(self)
        }

        deinit {
            finish()
        }
    }

    private struct Record {
        var task: Task<Void, Never>?
        var socket: MiniTFTPTransferSocket?
    }

    private let lock = NSLock()
    private let limit: Int
    private var generation: UInt64 = 0
    private var isAccepting = false
    private var records: [UUID: Record] = [:]
    private var peakActiveCount = 0
    private var rejectedCount = 0

    init(limit: Int) {
        precondition(limit > 0)
        self.limit = limit
    }

    func beginGeneration() throws -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        guard !isAccepting, records.isEmpty else {
            throw MiniTFTPServerError.invalidLifecycle
        }
        generation &+= 1
        if generation == 0 {
            generation = 1
        }
        isAccepting = true
        peakActiveCount = 0
        rejectedCount = 0
        return generation
    }

    func tryAdmit(generation requestedGeneration: UInt64) -> Permit? {
        lock.lock()
        defer { lock.unlock() }
        guard isAccepting,
              requestedGeneration == generation,
              records.count < limit else {
            rejectedCount &+= 1
            return nil
        }
        let identifier = UUID()
        records[identifier] = Record()
        peakActiveCount = max(peakActiveCount, records.count)
        return Permit(
            identifier: identifier,
            generation: requestedGeneration,
            supervisor: self
        )
    }

    func invalidate(generation invalidatedGeneration: UInt64) {
        let tasksAndSockets: ([Task<Void, Never>], [MiniTFTPTransferSocket])
        lock.lock()
        guard invalidatedGeneration == generation else {
            lock.unlock()
            return
        }
        isAccepting = false
        tasksAndSockets = (
            records.values.compactMap(\.task),
            records.values.compactMap(\.socket)
        )
        lock.unlock()

        for task in tasksAndSockets.0 {
            task.cancel()
        }
        for socket in tasksAndSockets.1 {
            socket.shutdown()
        }
    }

    func waitUntilDrained(timeoutNanoseconds: UInt64) async -> Bool {
        let now = DispatchTime.now().uptimeNanoseconds
        let addition = now.addingReportingOverflow(timeoutNanoseconds)
        let deadline = addition.overflow ? UInt64.max : addition.partialValue
        while true {
            if hasNoActiveTransfers() {
                return true
            }
            if DispatchTime.now().uptimeNanoseconds >= deadline {
                return false
            }
            await Self.waitForNextDrainPoll()
        }
    }

    private func hasNoActiveTransfers() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return records.isEmpty
    }

    func snapshot() -> MiniTFTPTransferSupervisorSnapshot {
        lock.lock()
        defer { lock.unlock() }
        return MiniTFTPTransferSupervisorSnapshot(
            generation: generation,
            isAccepting: isAccepting,
            activeCount: records.count,
            peakActiveCount: peakActiveCount,
            rejectedCount: rejectedCount
        )
    }

    private func register(task: Task<Void, Never>, for permit: Permit) {
        let shouldCancel: Bool
        lock.lock()
        if var record = records[permit.identifier],
           permit.generation == generation {
            record.task = task
            records[permit.identifier] = record
            shouldCancel = !isAccepting
        } else {
            // Completion may win the race with task registration. Cancelling an
            // already-completed task is harmless and keeps late registration
            // fail-closed.
            shouldCancel = true
        }
        lock.unlock()
        if shouldCancel {
            task.cancel()
        }
    }

    private func attach(socket: MiniTFTPTransferSocket, to permit: Permit) -> Bool {
        lock.lock()
        guard isAccepting,
              permit.generation == generation,
              var record = records[permit.identifier] else {
            lock.unlock()
            socket.shutdown()
            return false
        }
        record.socket = socket
        records[permit.identifier] = record
        lock.unlock()
        return true
    }

    private func isCurrent(_ permit: Permit) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return isAccepting
            && permit.generation == generation
            && records[permit.identifier] != nil
    }

    private func finish(_ permit: Permit) {
        lock.lock()
        if permit.generation == generation {
            records.removeValue(forKey: permit.identifier)
        }
        lock.unlock()
    }

    private static func waitForNextDrainPoll() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).asyncAfter(
                deadline: .now() + .milliseconds(10)
            ) {
                continuation.resume()
            }
        }
    }
}

/// First-party read-only TFTP server (design Phase C): serves ONLY the sealed
/// payload manifest on the primary UDP port; each request continues on its
/// own ephemeral transfer port (RFC 1350 TID handshake). Write requests and
/// anything outside the manifest are refused fail-closed.
public actor MiniTFTPServer {
    public struct Configuration: Sendable {
        public var port: UInt16
        public var payloadRoot: URL
        public var manifest: MiniTFTPPayloadManifest
        public var ownerUserIdentifier: UInt32
        public var retransmitCount: Int
        public var retransmitIntervalNanoseconds: UInt64
        public var maximumBlockSize: Int

        public init(
            port: UInt16 = 69,
            payloadRoot: URL,
            manifest: MiniTFTPPayloadManifest,
            ownerUserIdentifier: UInt32,
            retransmitCount: Int = 3,
            retransmitIntervalNanoseconds: UInt64 = 1_000_000_000,
            maximumBlockSize: Int = 8_192
        ) {
            self.port = port
            self.payloadRoot = payloadRoot
            self.manifest = manifest
            self.ownerUserIdentifier = ownerUserIdentifier
            self.retransmitCount = retransmitCount
            self.retransmitIntervalNanoseconds = retransmitIntervalNanoseconds
            self.maximumBlockSize = maximumBlockSize
        }

    }

    private enum Constants {
        static let maximumDatagramBytes = 65_507
        static let maximumRequestPathBytes = 2_048
        static let maximumTransferPacketBytes = 9_000
        static let maximumConcurrentTransfers = 8
        static let stopDrainTimeoutNanoseconds: UInt64 = 5_000_000_000
    }

    private enum Lifecycle: Equatable {
        case stopped
        case running(UInt64)
        case stopping(UInt64)
    }

    private let configuration: Configuration
    private let transferSupervisor = MiniTFTPTransferSupervisor(
        limit: Constants.maximumConcurrentTransfers
    )
    private var listenSocket: Int32?
    private var dispatchWorkItem: DispatchWorkItem?
    private var dispatchCancellation: MiniTFTPDispatchCancellation?
    private var lifecycle: Lifecycle = .stopped
    private var lastServeErrorDescription: String?
    /// Diagnostics seam: how many receive polls the dispatch loop completed.
    nonisolated(unsafe) public static var debugPollCount: Int64 = 0
    nonisolated(unsafe) public static var debugLastPollResult: Int32 = 0
    nonisolated(unsafe) public static var debugLastPollErrno: Int32 = 0
    nonisolated(unsafe) public static var debugLastPollAt: Date = .distantPast
    nonisolated(unsafe) public static var debugLoopPort: UInt16 = 0

    public init(configuration: Configuration) {
        self.configuration = configuration
    }

    /// The last dispatch failure (diagnostics seam; cleared on each request).
    public func consumeLastServeError() -> String? {
        let value = lastServeErrorDescription
        lastServeErrorDescription = nil
        return value
    }

    private func recordServeError(_ description: String) {
        lastServeErrorDescription = description
    }

    public var boundPort: UInt16? {
        guard let listenSocket else { return nil }
        var address = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        guard withUnsafeMutablePointer(to: &address, {
            Darwin.getsockname(listenSocket, UnsafeMutableRawPointer($0).assumingMemoryBound(to: sockaddr.self), &length)
        }) == 0 else { return nil }
        return UInt16(bigEndian: address.sin_port)
    }

    /// Binds the primary port and starts dispatching RRQs. The payload is
    /// verified against the manifest first; nothing is served unless the
    /// whole payload verifies.
    public func start() throws {
        guard lifecycle == .stopped else {
            throw MiniTFTPServerError.invalidLifecycle
        }
        try MiniTFTPPayloadFileAuthority.verify(
            payloadRoot: configuration.payloadRoot,
            manifest: configuration.manifest,
            ownerUserIdentifier: configuration.ownerUserIdentifier
        )
        let socket = try Self.makeBoundSocket(port: configuration.port)
        let generation: UInt64
        do {
            generation = try transferSupervisor.beginGeneration()
        } catch {
            Darwin.close(socket)
            throw error
        }
        // The dispatch loop polls with a receive timeout so a stop() is
        // always observed. It runs on a plain GCD queue thread: a blocking
        // recvfrom on the actor (or on a Swift-concurrency detached task)
        // can wedge the executor or drop the first loopback datagrams.
        Self.applyReceiveTimeout(socket, nanoseconds: 100_000_000)
        listenSocket = socket
        lifecycle = .running(generation)
        let socketCopy = socket
        let transferSupervisor = transferSupervisor
        let dispatchCancellation = MiniTFTPDispatchCancellation()
        let work = DispatchWorkItem { [weak self] in
            Self.blockingDispatchLoop(
                socket: socketCopy,
                isCancelled: { dispatchCancellation.isCancelled }
            ) { packet, peer in
                guard let permit = transferSupervisor.tryAdmit(
                    generation: generation
                ) else {
                    return
                }
                let task = Task { [weak self] in
                    defer { permit.finish() }
                    guard let self else { return }
                    do {
                        _ = try await self.serveAdmittedRequest(
                            rrq: packet,
                            from: peer,
                            permit: permit
                        )
                    } catch is CancellationError {
                        return
                    } catch {
                        await self.recordServeError(error.localizedDescription)
                    }
                }
                permit.register(task: task)
            }
        }
        dispatchWorkItem = work
        self.dispatchCancellation = dispatchCancellation
        DispatchQueue.global(qos: .utility).async(execute: work)
    }

    public func stop() async throws {
        let generation: UInt64
        switch lifecycle {
        case .stopped:
            return
        case .running(let runningGeneration):
            generation = runningGeneration
            lifecycle = .stopping(runningGeneration)
        case .stopping(let stoppingGeneration):
            generation = stoppingGeneration
        }
        // Invalidate admission before the first suspension. A receive callback
        // that won admission immediately before this point is part of the same
        // generation and will be cancelled and drained below.
        transferSupervisor.invalidate(generation: generation)
        // shutdown() wakes a blocked recvfrom (which close() alone does not
        // reliably do); the dispatch loop observes EOF + cancellation and
        // owns the descriptor close so no fd-reuse race is possible. The
        // continuation waits for the loop's completion (and thus the close)
        // so a caller that immediately rebinds the same port can never race
        // a still-open descriptor.
        if let listenSocket {
            Darwin.shutdown(listenSocket, SHUT_RDWR)
        }
        dispatchCancellation?.cancel()
        if let work = dispatchWorkItem {
            work.cancel()
            await withCheckedContinuation { continuation in
                work.notify(queue: .global(qos: .utility)) { continuation.resume() }
            }
        }
        if lifecycle == .stopping(generation) {
            listenSocket = nil
            dispatchWorkItem = nil
            dispatchCancellation = nil
        }

        let drained = await transferSupervisor.waitUntilDrained(
            timeoutNanoseconds: Constants.stopDrainTimeoutNanoseconds
        )
        guard lifecycle == .stopping(generation) else {
            return
        }
        guard drained else {
            recordServeError("The mini-TFTP transfer generation did not drain before Stop timed out.")
            throw MiniTFTPServerError.transferDrainFailed
        }
        lifecycle = .stopped
    }

    /// Serves a single request directly (test seam and unit entry point):
    /// resolves the sealed path, performs the full RRQ exchange on the
    /// ephemeral socket, and returns the transferred byte count.
    public func serveRequest(
        rrq: MiniTFTPRequestPacket,
        from peer: MiniTFTPPeerAddress
    ) async throws -> Int64 {
        guard case .running(let generation) = lifecycle else {
            throw MiniTFTPServerError.serverNotRunning
        }
        guard let permit = transferSupervisor.tryAdmit(generation: generation) else {
            throw MiniTFTPServerError.serverBusy
        }
        defer { permit.finish() }
        return try await serveAdmittedRequest(
            rrq: rrq,
            from: peer,
            permit: permit
        )
    }

    func transferSupervisorSnapshot() -> MiniTFTPTransferSupervisorSnapshot {
        transferSupervisor.snapshot()
    }

    private func serveAdmittedRequest(
        rrq: MiniTFTPRequestPacket,
        from peer: MiniTFTPPeerAddress,
        permit: MiniTFTPTransferSupervisor.Permit
    ) async throws -> Int64 {
        try permit.checkCurrent()
        let peerAddress = peer.sockaddr
        guard case .read(let path, let options) = rrq.opcode else {
            let socket = try Self.makeTransferSocket(for: permit)
            defer { socket.close() }
            try Self.sendError(
                .illegalOperation,
                message: "This server is read-only.",
                to: peerAddress,
                from: socket,
                permit: permit
            )
            return 0
        }
        guard let entry = configuration.manifest.entry(forPath: path) else {
            let socket = try Self.makeTransferSocket(for: permit)
            defer { socket.close() }
            try Self.sendError(
                .fileNotFound,
                message: "The requested path is not part of the sealed payload.",
                to: peerAddress,
                from: socket,
                permit: permit
            )
            return 0
        }
        let blockSize = negotiatedBlockSize(options)
        let transferSocket = try Self.makeTransferSocket(for: permit)
        defer { transferSocket.close() }
        let data: Data
        do {
            try configuration.manifest.validate()
            data = try MiniTFTPPayloadFileAuthority.read(
                entry: entry,
                payloadRoot: configuration.payloadRoot,
                ownerUserIdentifier: configuration.ownerUserIdentifier
            )
        } catch {
            recordServeError(error.localizedDescription)
            try Self.sendError(
                .accessViolation,
                message: "The sealed payload file failed immutable validation.",
                to: peerAddress,
                from: transferSocket,
                permit: permit
            )
            return 0
        }
        return try await transfer(
            data: data,
            entry: entry,
            blockSize: blockSize,
            options: options,
            peer: peerAddress,
            socket: transferSocket,
            permit: permit
        )
    }

    // MARK: - Dispatch

    /// The blocking receive loop. Runs on a plain GCD queue thread; `stop()`
    /// shuts the socket down, the loop observes the EOF and exits, and its
    /// defer owns the descriptor close. Each request is handed to the
    /// callback, which hops to the actor for serving.
    nonisolated private static func blockingDispatchLoop(
        socket: Int32,
        isCancelled: @escaping () -> Bool,
        onRequest: @escaping (MiniTFTPRequestPacket, MiniTFTPPeerAddress) -> Void
    ) {
        defer { Darwin.close(socket) }
        var buffer = [UInt8](repeating: 0, count: Constants.maximumDatagramBytes)
        while !isCancelled() {
            var peer = sockaddr_in()
            var peerLength = socklen_t(MemoryLayout<sockaddr_in>.size)
            let received = buffer.withUnsafeMutableBytes { raw in
                Darwin.recvfrom(
                    socket,
                    raw.baseAddress,
                    raw.count,
                    0,
                    withUnsafeMutablePointer(to: &peer) {
                        UnsafeMutableRawPointer($0).assumingMemoryBound(to: sockaddr.self)
                    },
                    &peerLength
                )
            }
            debugPollCount &+= 1
            debugLastPollResult = Int32(received)
            debugLastPollErrno = errno
            debugLastPollAt = Date()
            if debugPollCount == 1 {
                var bound = sockaddr_in()
                var boundLength = socklen_t(MemoryLayout<sockaddr_in>.size)
                if withUnsafeMutablePointer(to: &bound, {
                    Darwin.getsockname(socket, UnsafeMutableRawPointer($0).assumingMemoryBound(to: sockaddr.self), &boundLength)
                }) == 0 {
                    debugLoopPort = UInt16(bigEndian: bound.sin_port)
                }
            }
            if isCancelled() { break }
            if received == 0 { break }
            if received < 0 {
                let err = errno
                if err == EBADF || err == ENOTCONN || err == EINVAL {
                    break
                }
                continue
            }
            guard let packet = MiniTFTPRequestPacket.parse(
                Data(buffer.prefix(received))
            ) else {
                // Malformed datagrams are rejected before transfer admission.
                // Silently dropping them avoids an untracked response path and
                // leaves retransmission policy with the requesting client.
                continue
            }
            onRequest(packet, MiniTFTPPeerAddress(peer))
        }
    }

    // MARK: - Transfer

    private func transfer(
        data: Data,
        entry: MiniTFTPPayloadManifest.Entry,
        blockSize: Int,
        options: MiniTFTPRequestOptions,
        peer: sockaddr_in,
        socket: MiniTFTPTransferSocket,
        permit: MiniTFTPTransferSupervisor.Permit
    ) async throws -> Int64 {
        try permit.checkCurrent()
        precondition(data.count == Int(entry.byteCount))
        var negotiatedBlockSize = blockSize
        if !options.isEmpty {
            // RFC 2347 / 2348 / 2349 option acknowledgment before the first DATA block.
            var oackKeyValues: [(String, String)] = []
            for key in options.orderedKeys {
                switch key {
                case "blksize":
                    let negotiated = self.negotiatedBlockSize(options)
                    negotiatedBlockSize = negotiated
                    oackKeyValues.append(("blksize", "\(negotiated)"))
                case "tsize":
                    oackKeyValues.append(("tsize", "\(data.count)"))
                case "timeout":
                    if let timeout = options.values["timeout"] {
                        oackKeyValues.append(("timeout", timeout))
                    }
                default:
                    break
                }
            }
            if !oackKeyValues.isEmpty {
                let optionList = oackKeyValues.map { "\($0.0)\0\($0.1)\0" }.joined()
                let oack = Data([0, 6]) + Data(optionList.utf8)
                var acknowledged = false
                for _ in 0...configuration.retransmitCount {
                    try Self.send(
                        oack,
                        to: peer,
                        from: socket,
                        permit: permit
                    )
                    if try await Self.expectAcknowledgment(
                        forBlock: 0,
                        peer: peer,
                        socket: socket,
                        permit: permit,
                        timeoutNanoseconds: configuration.retransmitIntervalNanoseconds
                    ) {
                        acknowledged = true
                        break
                    }
                }
                guard acknowledged else {
                    throw MiniTFTPServerError.transferTimedOut
                }
            }
        }
        var block: UInt16 = 1
        var offset = 0
        var transferred: Int64 = 0
        while offset <= data.count {
            let end = min(offset + negotiatedBlockSize, data.count)
            let chunk = data.subdata(in: offset..<end)
            var packet = Data([0, 3])
            packet.append(UInt8(truncatingIfNeeded: block >> 8))
            packet.append(UInt8(truncatingIfNeeded: block))
            packet.append(chunk)
            var acknowledged = false
            for _ in 0...configuration.retransmitCount {
                try Self.send(
                    packet,
                    to: peer,
                    from: socket,
                    permit: permit
                )
                if try await Self.expectAcknowledgment(
                    forBlock: block,
                    peer: peer,
                    socket: socket,
                    permit: permit,
                    timeoutNanoseconds: configuration.retransmitIntervalNanoseconds
                ) {
                    acknowledged = true
                    break
                }
            }
            guard acknowledged else {
                throw MiniTFTPServerError.transferTimedOut
            }
            transferred += Int64(chunk.count)
            if chunk.count < negotiatedBlockSize {
                break
            }
            offset += chunk.count
            block &+= 1
        }
        return transferred
    }

    private func negotiatedBlockSize(_ options: MiniTFTPRequestOptions) -> Int {
        guard let requested = options.blockSize else { return 512 }
        return min(max(requested, 512), configuration.maximumBlockSize)
    }

    // MARK: - Sockets and packets

    private static func makeBoundSocket(port: UInt16) throws -> Int32 {
        let socket = Darwin.socket(AF_INET, SOCK_DGRAM, 0)
        guard socket >= 0 else {
            throw MiniTFTPServerError.socketFailed
        }
        var reuse: Int32 = 1
        Darwin.setsockopt(socket, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        Darwin.setsockopt(socket, SOL_SOCKET, SO_REUSEPORT, &reuse, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = INADDR_ANY
        let bound = withUnsafeMutablePointer(to: &address) {
            Darwin.bind(socket, UnsafeMutableRawPointer($0).assumingMemoryBound(to: sockaddr.self), socklen_t(MemoryLayout<sockaddr_in>.size))
        }
        guard bound == 0 else {
            Darwin.close(socket)
            throw MiniTFTPServerError.bindFailed(port)
        }
        return socket
    }

    private static func applyReceiveTimeout(_ socket: Int32, nanoseconds: UInt64) {
        var timeout = timeval(
            tv_sec: Int(nanoseconds / 1_000_000_000),
            tv_usec: Int32((nanoseconds % 1_000_000_000) / 1_000)
        )
        Darwin.setsockopt(
            socket,
            SOL_SOCKET,
            SO_RCVTIMEO,
            &timeout,
            socklen_t(MemoryLayout<timeval>.size)
        )
    }

    private static func makeTransferSocket(
        for permit: MiniTFTPTransferSupervisor.Permit
    ) throws -> MiniTFTPTransferSocket {
        try permit.checkCurrent()
        let socket = MiniTFTPTransferSocket(
            descriptor: try makeBoundSocket(port: 0)
        )
        guard permit.attach(socket: socket) else {
            socket.close()
            throw CancellationError()
        }
        try permit.checkCurrent()
        return socket
    }

    private static func send(
        _ data: Data,
        to peer: sockaddr_in,
        from socket: MiniTFTPTransferSocket,
        permit: MiniTFTPTransferSupervisor.Permit
    ) throws {
        try permit.checkCurrent()
        let descriptor = try socket.fileDescriptor()
        try permit.checkCurrent()
        let sent = data.withUnsafeBytes { raw in
            var mutablePeer = peer
            return Darwin.sendto(
                descriptor,
                raw.baseAddress,
                raw.count,
                0,
                withUnsafeMutablePointer(to: &mutablePeer) {
                    UnsafeMutableRawPointer($0).assumingMemoryBound(to: sockaddr.self)
                },
                socklen_t(MemoryLayout<sockaddr_in>.size)
            )
        }
        guard sent == data.count else {
            throw MiniTFTPServerError.sendFailed
        }
    }

    /// Waits for a well-formed ACK for the expected block from the expected
    /// peer. The socket receive is bounded by SO_RCVTIMEO, so a silent client
    /// cannot stall the transfer beyond the retransmit budget.
    private static func expectAcknowledgment(
        forBlock block: UInt16,
        peer: sockaddr_in,
        socket: MiniTFTPTransferSocket,
        permit: MiniTFTPTransferSupervisor.Permit,
        timeoutNanoseconds: UInt64
    ) async throws -> Bool {
        try permit.checkCurrent()
        let descriptor = try socket.fileDescriptor()
        let receivePollNanoseconds = max(
            UInt64(1_000_000),
            min(timeoutNanoseconds, UInt64(100_000_000))
        )
        var timeout = timeval(
            tv_sec: Int(receivePollNanoseconds / 1_000_000_000),
            tv_usec: Int32((receivePollNanoseconds % 1_000_000_000) / 1_000)
        )
        Darwin.setsockopt(
            descriptor,
            SOL_SOCKET,
            SO_RCVTIMEO,
            &timeout,
            socklen_t(MemoryLayout<timeval>.size)
        )
        defer {
            var zero = timeval(tv_sec: 0, tv_usec: 0)
            Darwin.setsockopt(
                descriptor,
                SOL_SOCKET,
                SO_RCVTIMEO,
                &zero,
                socklen_t(MemoryLayout<timeval>.size)
            )
        }
        let acknowledged = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                Task.detached(priority: .utility) {
                    let now = DispatchTime.now().uptimeNanoseconds
                    let addition = now.addingReportingOverflow(timeoutNanoseconds)
                    let deadline = addition.overflow
                        ? UInt64.max
                        : addition.partialValue
                    var buffer = [UInt8](
                        repeating: 0,
                        count: Constants.maximumTransferPacketBytes
                    )
                    while true {
                        do {
                            try permit.checkCurrent()
                        } catch {
                            continuation.resume(returning: false)
                            return
                        }
                        var source = sockaddr_in()
                        var sourceLength = socklen_t(MemoryLayout<sockaddr_in>.size)
                        let received = buffer.withUnsafeMutableBytes { raw in
                            Darwin.recvfrom(
                                descriptor,
                                raw.baseAddress,
                                raw.count,
                                0,
                                withUnsafeMutablePointer(to: &source) {
                                    UnsafeMutableRawPointer($0).assumingMemoryBound(to: sockaddr.self)
                                },
                                &sourceLength
                            )
                        }
                        if received < 0,
                           errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR {
                            if DispatchTime.now().uptimeNanoseconds >= deadline {
                                continuation.resume(returning: false)
                                return
                            }
                            continue
                        }
                        guard received >= 4,
                              source.sin_addr.s_addr == peer.sin_addr.s_addr else {
                            continuation.resume(returning: false)
                            return
                        }
                        let data = Data(buffer.prefix(received))
                        guard data[0] == 0, data[1] == 4 else {
                            continuation.resume(returning: false)
                            return
                        }
                        let acknowledgedBlock = (UInt16(data[2]) << 8) | UInt16(data[3])
                        continuation.resume(returning: acknowledgedBlock == block)
                        return
                    }
                }
            }
        } onCancel: {
            socket.shutdown()
        }
        try permit.checkCurrent()
        return acknowledged
    }

    private static func sendError(
        _ code: MiniTFTPErrorCode,
        message: String,
        to peer: sockaddr_in,
        from socket: MiniTFTPTransferSocket,
        permit: MiniTFTPTransferSupervisor.Permit
    ) throws {
        var packet = Data([0, 5])
        packet.append(UInt8(truncatingIfNeeded: code.rawValue >> 8))
        packet.append(UInt8(truncatingIfNeeded: code.rawValue))
        packet.append(Data(message.utf8.prefix(512)))
        packet.append(0)
        try send(packet, to: peer, from: socket, permit: permit)
    }
}

public enum MiniTFTPServerError: Error, Equatable, Sendable {
    case invalidOwnerUserIdentifier
    case invalidLifecycle
    case serverNotRunning
    case serverBusy
    case socketFailed
    case bindFailed(UInt16)
    case sendFailed
    case transferTimedOut
    case transferDrainFailed
}

public enum MiniTFTPErrorCode: UInt16, Sendable {
    case notDefined = 0
    case fileNotFound = 1
    case accessViolation = 2
    case diskFull = 3
    case illegalOperation = 4
    case unknownTransferID = 5
    case fileExists = 6
    case noSuchUser = 7
}

/// A parsed RRQ/WRQ request (opcode 1/2): the requested path plus the RFC 2347
/// option list (blksize, tsize, timeout), in first-seen order.
public struct MiniTFTPRequestPacket: Sendable {
    public enum Kind: Sendable, Equatable {
        case read(path: String, options: MiniTFTPRequestOptions)
        case write(path: String)
    }

    public let opcode: Kind

    public static func parse(_ data: Data) -> MiniTFTPRequestPacket? {
        guard data.count >= 4,
              data[data.count - 1] == 0 else { return nil }
        let opcode = (UInt16(data[0]) << 8) | UInt16(data[1])
        guard opcode == 1 || opcode == 2 else { return nil }
        let payload = Data(data.dropFirst(2))
        var fields: [String] = []
        var current: [UInt8] = []
        for byte in payload {
            if byte == 0 {
                guard let field = String(bytes: current, encoding: .utf8) else { return nil }
                fields.append(field)
                current = []
            } else {
                current.append(byte)
            }
        }
        guard !fields.isEmpty, !fields[0].isEmpty,
              fields[0].utf8.count <= 2_048 else { return nil }
        let path = fields[0]
        guard opcode == 1 else {
            return MiniTFTPRequestPacket(opcode: .write(path: path))
        }
        var options = MiniTFTPRequestOptions()
        var index = 2
        if fields.count >= 3 {
            let candidateKey = fields[1].lowercased()
            if candidateKey == "blksize" || candidateKey == "tsize" || candidateKey == "timeout" || candidateKey == "windowsize" {
                index = 1
            }
        }
        while index + 1 < fields.count {
            options.set(name: fields[index], value: fields[index + 1])
            index += 2
        }
        return MiniTFTPRequestPacket(opcode: .read(path: path, options: options))
    }
}

public struct MiniTFTPRequestOptions: Sendable, Equatable {
    private(set) var values: [String: String] = [:]
    private(set) var orderedKeys: [String] = []

    public init() {}

    public var isEmpty: Bool { orderedKeys.isEmpty }

    public var blockSize: Int? {
        values["blksize"].flatMap(Int.init)
    }

    public mutating func set(name: String, value: String) {
        let normalized = name.lowercased()
        guard normalized == "blksize" || normalized == "tsize" || normalized == "timeout" else {
            return
        }
        guard values[normalized] == nil else { return }
        values[normalized] = value
        orderedKeys.append(normalized)
    }
}
