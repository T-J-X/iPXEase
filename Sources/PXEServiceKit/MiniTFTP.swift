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

/// First-party read-only TFTP server (design Phase C): serves ONLY the sealed
/// payload manifest on the primary UDP port; each request continues on its
/// own ephemeral transfer port (RFC 1350 TID handshake). Write requests and
/// anything outside the manifest are refused fail-closed.
public actor MiniTFTPServer {
    public struct Configuration: Sendable {
        public var port: UInt16
        public var payloadRoot: URL
        public var manifest: MiniTFTPPayloadManifest
        public var retransmitCount: Int
        public var retransmitIntervalNanoseconds: UInt64
        public var maximumBlockSize: Int

        public init(
            port: UInt16 = 69,
            payloadRoot: URL,
            manifest: MiniTFTPPayloadManifest,
            retransmitCount: Int = 3,
            retransmitIntervalNanoseconds: UInt64 = 1_000_000_000,
            maximumBlockSize: Int = 8_192
        ) {
            self.port = port
            self.payloadRoot = payloadRoot
            self.manifest = manifest
            self.retransmitCount = retransmitCount
            self.retransmitIntervalNanoseconds = retransmitIntervalNanoseconds
            self.maximumBlockSize = maximumBlockSize
        }
    }

    private enum Constants {
        static let maximumDatagramBytes = 65_507
        static let maximumRequestPathBytes = 2_048
        static let maximumTransferPacketBytes = 9_000
    }

    private let configuration: Configuration
    private var listenSocket: Int32?
    private var dispatchWorkItem: DispatchWorkItem?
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
        try MiniTFTPPayloadVerifier.verify(
            payloadRoot: configuration.payloadRoot,
            manifest: configuration.manifest
        )
        let socket = try Self.makeBoundSocket(port: configuration.port)
        // The dispatch loop polls with a receive timeout so a stop() is
        // always observed. It runs on a plain GCD queue thread: a blocking
        // recvfrom on the actor (or on a Swift-concurrency detached task)
        // can wedge the executor or drop the first loopback datagrams.
        Self.applyReceiveTimeout(socket, nanoseconds: 100_000_000)
        listenSocket = socket
        let socketCopy = socket
        var workItem: DispatchWorkItem?
        let work = DispatchWorkItem { [weak self] in
            Self.blockingDispatchLoop(
                socket: socketCopy,
                isCancelled: { workItem?.isCancelled ?? false }
            ) { packet, peer in
                Task { [weak self] in
                    guard let self else { return }
                    do {
                        _ = try await self.serveRequest(rrq: packet, from: peer)
                    } catch {
                        await self.recordServeError(error.localizedDescription)
                    }
                }
            }
        }
        workItem = work
        dispatchWorkItem = work
        DispatchQueue.global(qos: .utility).async(execute: work)
    }

    public func stop() async {
        // shutdown() wakes a blocked recvfrom (which close() alone does not
        // reliably do); the dispatch loop observes EOF + cancellation and
        // owns the descriptor close so no fd-reuse race is possible. The
        // continuation waits for the loop's completion (and thus the close)
        // so a caller that immediately rebinds the same port can never race
        // a still-open descriptor.
        if let listenSocket {
            Darwin.shutdown(listenSocket, SHUT_RDWR)
        }
        if let work = dispatchWorkItem {
            dispatchWorkItem = nil
            work.cancel()
            await withCheckedContinuation { continuation in
                work.notify(queue: .global(qos: .utility)) { continuation.resume() }
            }
        }
        listenSocket = nil
    }

    /// Serves a single request directly (test seam and unit entry point):
    /// resolves the sealed path, performs the full RRQ exchange on the
    /// ephemeral socket, and returns the transferred byte count.
    public func serveRequest(
        rrq: MiniTFTPRequestPacket,
        from peer: MiniTFTPPeerAddress
    ) async throws -> Int64 {
        let peerAddress = peer.sockaddr
        guard case .read(let path, let options) = rrq.opcode else {
            let socket = try Self.makeBoundSocket(port: 0)
            defer { Darwin.close(socket) }
            try Self.sendError(
                .illegalOperation,
                message: "This server is read-only.",
                to: peerAddress,
                from: socket
            )
            return 0
        }
        guard let entry = configuration.manifest.entry(forPath: path) else {
            let socket = try Self.makeBoundSocket(port: 0)
            defer { Darwin.close(socket) }
            try Self.sendError(
                .fileNotFound,
                message: "The requested path is not part of the sealed payload.",
                to: peerAddress,
                from: socket
            )
            return 0
        }
        let fileURL = configuration.payloadRoot.appendingPathComponent(entry.relativePath)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            let socket = try Self.makeBoundSocket(port: 0)
            defer { Darwin.close(socket) }
            try Self.sendError(
                .fileNotFound,
                message: "The sealed payload file is unavailable.",
                to: peerAddress,
                from: socket
            )
            return 0
        }
        let blockSize = negotiatedBlockSize(options)
        let transferSocket = try Self.makeBoundSocket(port: 0)
        defer { Darwin.close(transferSocket) }
        return try await transfer(
            fileURL: fileURL,
            entry: entry,
            blockSize: blockSize,
            options: options,
            peer: peerAddress,
            socket: transferSocket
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
                let errorSocket = Self.makeBoundSocketOrNil(port: 0)
                if let errorSocket {
                    try? Self.sendError(
                        .illegalOperation,
                        message: "Malformed request.",
                        to: peer,
                        from: errorSocket
                    )
                    Darwin.close(errorSocket)
                }
                continue
            }
            onRequest(packet, MiniTFTPPeerAddress(peer))
        }
    }

    // MARK: - Transfer

    private func transfer(
        fileURL: URL,
        entry: MiniTFTPPayloadManifest.Entry,
        blockSize: Int,
        options: MiniTFTPRequestOptions,
        peer: sockaddr_in,
        socket: Int32
    ) async throws -> Int64 {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL, options: .mappedIfSafe)
        } catch {
            try Self.sendError(.notDefined, message: "The sealed payload file could not be read.", to: peer, from: socket)
            return 0
        }
        guard data.count == entry.byteCount else {
            try Self.sendError(.notDefined, message: "The sealed payload file changed on disk.", to: peer, from: socket)
            return 0
        }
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
                    try Self.send(oack, to: peer, from: socket)
                    if try await Self.expectAcknowledgment(
                        forBlock: 0,
                        peer: peer,
                        socket: socket,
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
                try Self.send(packet, to: peer, from: socket)
                if try await Self.expectAcknowledgment(
                    forBlock: block,
                    peer: peer,
                    socket: socket,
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

    private static func makeBoundSocketOrNil(port: UInt16) -> Int32? {
        try? makeBoundSocket(port: port)
    }

    private static func send(_ data: Data, to peer: sockaddr_in, from socket: Int32) throws {
        let sent = data.withUnsafeBytes { raw in
            var mutablePeer = peer
            return Darwin.sendto(
                socket,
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
        socket: Int32,
        timeoutNanoseconds: UInt64
    ) async throws -> Bool {
        var timeout = timeval(
            tv_sec: Int(timeoutNanoseconds / 1_000_000_000),
            tv_usec: Int32((timeoutNanoseconds % 1_000_000_000) / 1_000)
        )
        Darwin.setsockopt(
            socket,
            SOL_SOCKET,
            SO_RCVTIMEO,
            &timeout,
            socklen_t(MemoryLayout<timeval>.size)
        )
        defer {
            var zero = timeval(tv_sec: 0, tv_usec: 0)
            Darwin.setsockopt(
                socket,
                SOL_SOCKET,
                SO_RCVTIMEO,
                &zero,
                socklen_t(MemoryLayout<timeval>.size)
            )
        }
        return try await withCheckedThrowingContinuation { continuation in
            Task.detached(priority: .utility) {
                var buffer = [UInt8](repeating: 0, count: Constants.maximumTransferPacketBytes)
                var source = sockaddr_in()
                var sourceLength = socklen_t(MemoryLayout<sockaddr_in>.size)
                let received = buffer.withUnsafeMutableBytes { raw in
                    Darwin.recvfrom(
                        socket,
                        raw.baseAddress,
                        raw.count,
                        0,
                        withUnsafeMutablePointer(to: &source) {
                            UnsafeMutableRawPointer($0).assumingMemoryBound(to: sockaddr.self)
                        },
                        &sourceLength
                    )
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
            }
        }
    }

    private static func sendError(
        _ code: MiniTFTPErrorCode,
        message: String,
        to peer: sockaddr_in,
        from socket: Int32
    ) throws {
        var packet = Data([0, 5])
        packet.append(UInt8(truncatingIfNeeded: code.rawValue >> 8))
        packet.append(UInt8(truncatingIfNeeded: code.rawValue))
        packet.append(Data(message.utf8.prefix(512)))
        packet.append(0)
        try send(packet, to: peer, from: socket)
    }
}

public enum MiniTFTPServerError: Error, Equatable, Sendable {
    case socketFailed
    case bindFailed(UInt16)
    case sendFailed
    case transferTimedOut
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
