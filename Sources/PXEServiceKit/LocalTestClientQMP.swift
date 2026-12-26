import Darwin
import Foundation

public struct LocalTestQMPSocketIdentity: Sendable, Equatable {
    public let device: UInt64
    public let inode: UInt64
    public let userIdentifier: UInt32
}

public protocol LocalTestClientQMPDriving: Sendable {
    func connect(socketURL: URL, expectedProcessIdentifier: Int32,
                 onVerifiedSocket: @Sendable (LocalTestQMPSocketIdentity) throws -> Void) async throws
    func resumeAndVerifyRunning() async throws
    func quit() async throws
    func close() async
}

public extension LocalTestClientQMPDriving {
    func connect(socketURL: URL, expectedProcessIdentifier: Int32) async throws {
        try await connect(socketURL: socketURL, expectedProcessIdentifier: expectedProcessIdentifier, onVerifiedSocket: { _ in })
    }
}

public enum LocalTestClientQMPError: Error, Sendable, Equatable, LocalizedError {
    case busy, closed, cancelled, timedOut, invalidSocket, malformedMessage, oversizedMessage
    case unexpectedReply, commandFailed(String), notRunning, system(Int32)

    public var errorDescription: String? {
        switch self {
        case .busy: "The test-client control connection is busy."
        case .closed: "The test-client control connection is closed."
        case .cancelled: "Test-client control was cancelled."
        case .timedOut: "The test client did not answer within the control deadline."
        case .invalidSocket: "The test-client control socket does not have the expected private ownership."
        case .malformedMessage: "The test client sent an invalid control message."
        case .oversizedMessage: "The test client exceeded the control-message limit."
        case .unexpectedReply: "The test client answered a different control request."
        case .commandFailed(let reason): "The test client rejected a control request: \(reason)"
        case .notRunning: "The test client did not enter its running state."
        case .system(let code): "The test-client control connection failed (\(code))."
        }
    }
}

/// Incremental newline-delimited QMP framing. No unbounded JSON/event stream is retained.
struct LocalTestClientQMPFramer: Sendable {
    static let maximumMessageBytes = 16 * 1_024
    private(set) var pending = Data()

    mutating func ingest(_ bytes: Data) throws -> [Data] {
        guard bytes.count <= Self.maximumMessageBytes else { throw LocalTestClientQMPError.oversizedMessage }
        pending.append(bytes)
        var messages: [Data] = []
        while let newline = pending.firstIndex(of: 0x0a) {
            let length = pending.distance(from: pending.startIndex, to: newline)
            guard length <= Self.maximumMessageBytes else { throw LocalTestClientQMPError.oversizedMessage }
            var line = Data(pending[..<newline])
            pending.removeSubrange(...newline)
            if line.last == 0x0d { line.removeLast() }
            if !line.isEmpty { messages.append(line) }
            guard messages.count <= 64 else { throw LocalTestClientQMPError.oversizedMessage }
        }
        guard pending.count <= Self.maximumMessageBytes else { throw LocalTestClientQMPError.oversizedMessage }
        return messages
    }

    func validateEOF() throws {
        guard pending.isEmpty else { throw LocalTestClientQMPError.malformedMessage }
    }
}

enum LocalTestClientQMPMessage: Sendable, Equatable {
    case greeting
    case event
    case reply(id: String, result: Data)
    case error(id: String, reason: String)

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= LocalTestClientQMPFramer.maximumMessageBytes,
              let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = object as? [String: Any] else { throw LocalTestClientQMPError.malformedMessage }
        if let greeting = dictionary["QMP"] as? [String: Any] {
            guard dictionary.count == 1, greeting["version"] is [String: Any],
                  greeting["capabilities"] is [Any] else { throw LocalTestClientQMPError.malformedMessage }
            return .greeting
        }
        if let event = dictionary["event"] as? String {
            guard !event.isEmpty, dictionary["id"] == nil,
                  dictionary["return"] == nil, dictionary["error"] == nil else { throw LocalTestClientQMPError.malformedMessage }
            return .event
        }
        guard let id = dictionary["id"] as? String, !id.isEmpty, id.utf8.count <= 64 else {
            throw LocalTestClientQMPError.malformedMessage
        }
        if let error = dictionary["error"] as? [String: Any] {
            guard dictionary["return"] == nil, let reason = error["desc"] as? String,
                  !reason.isEmpty else { throw LocalTestClientQMPError.malformedMessage }
            return .error(id: id, reason: String(reason.prefix(512)))
        }
        guard let result = dictionary["return"], JSONSerialization.isValidJSONObject(result) else {
            throw LocalTestClientQMPError.malformedMessage
        }
        return .reply(id: id, result: try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]))
    }
}

/// Owns one nonblocking UNIX descriptor. Each operation polls in bounded 10 ms steps;
/// cancellation and close synchronously close the owned descriptor before returning.
/// There are no detached tasks, background socket workers, or pending continuations.
public actor LocalTestClientQMP: LocalTestClientQMPDriving {
    private let requestTimeout: Duration
    private let clock = ContinuousClock()
    private var descriptor: Int32 = -1
    private var generation: UInt64 = 0
    private var operation: UUID?
    private var framer = LocalTestClientQMPFramer()
    private var messages: [Data] = []
    private var ready = false
    private var sequence: UInt64 = 0

    public init(requestTimeout: Duration = .seconds(3)) {
        self.requestTimeout = max(.milliseconds(10), min(requestTimeout, .seconds(3)))
    }

    deinit { if descriptor >= 0 { Darwin.close(descriptor) } }

    public func connect(socketURL: URL, expectedProcessIdentifier: Int32,
                        onVerifiedSocket: @Sendable (LocalTestQMPSocketIdentity) throws -> Void = { _ in }) async throws {
        let token = try begin()
        defer { finish(token) }
        guard descriptor < 0, !ready else { throw LocalTestClientQMPError.busy }
        guard expectedProcessIdentifier > 1 else { throw LocalTestClientQMPError.invalidSocket }
        let epoch = generation
        let deadline = clock.now.advanced(by: requestTimeout)
        do {
            _ = try validatePath(socketURL)
            var connectionReceipt: LocalTestQMPSocketIdentity?
            var address = sockaddr_un()
            address.sun_family = sa_family_t(AF_UNIX)
            let path = Array(socketURL.path.utf8) + [0]
            guard path.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw LocalTestClientQMPError.invalidSocket }
            address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
            withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path) }
            while true {
                try check(epoch, deadline)
                guard let before = try validatePath(socketURL) else {
                    try await pause(epoch, deadline)
                    continue
                }
                connectionReceipt = before
                descriptor = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
                guard descriptor >= 0 else { throw LocalTestClientQMPError.system(errno) }
                guard fcntl(descriptor, F_SETFD, FD_CLOEXEC) == 0,
                      fcntl(descriptor, F_SETFL, O_NONBLOCK) == 0 else { throw LocalTestClientQMPError.system(errno) }
                var noSIGPIPE: Int32 = 1
                guard setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &noSIGPIPE,
                                 socklen_t(MemoryLayout<Int32>.size)) == 0 else { throw LocalTestClientQMPError.system(errno) }
                let result = withUnsafePointer(to: &address) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        Darwin.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
                    }
                }
                if result == 0 { break }
                let code = errno
                if code == EINPROGRESS {
                    try await awaitConnection(epoch: epoch, deadline: deadline)
                    break
                }
                Darwin.close(descriptor)
                descriptor = -1
                guard code == ENOENT || code == ECONNREFUSED else { throw LocalTestClientQMPError.system(code) }
                try await pause(epoch, deadline)
            }
            guard let socketReceipt = try validatePath(socketURL), socketReceipt == connectionReceipt else {
                throw LocalTestClientQMPError.invalidSocket
            }
            var uid: uid_t = 0
            var gid: gid_t = 0
            var peerPID: pid_t = 0
            var peerPIDLength = socklen_t(MemoryLayout<pid_t>.size)
            guard getpeereid(descriptor, &uid, &gid) == 0, uid == getuid(),
                  getsockopt(descriptor, SOL_LOCAL, LOCAL_PEERPID, &peerPID, &peerPIDLength) == 0,
                  peerPIDLength == socklen_t(MemoryLayout<pid_t>.size), peerPID == expectedProcessIdentifier else {
                throw LocalTestClientQMPError.invalidSocket
            }
            try onVerifiedSocket(socketReceipt)
            let greeting = try await nextMessage(epoch: epoch, deadline: deadline)
            guard try LocalTestClientQMPMessage.decode(greeting) == .greeting else {
                throw LocalTestClientQMPError.malformedMessage
            }
            try validateAcknowledgement(await command("qmp_capabilities", epoch: epoch, deadline: deadline))
            ready = true
        } catch {
            invalidate()
            throw error
        }
    }

    public func resumeAndVerifyRunning() async throws {
        let token = try begin()
        defer { finish(token) }
        guard ready, descriptor >= 0 else { throw LocalTestClientQMPError.closed }
        let epoch = generation
        do {
            try validateAcknowledgement(await command("cont", epoch: epoch, deadline: clock.now.advanced(by: requestTimeout)))
            let data = try await command("query-status", epoch: epoch, deadline: clock.now.advanced(by: requestTimeout))
            struct Status: Decodable { var running: Bool; var status: String }
            guard let status = try? JSONDecoder().decode(Status.self, from: data),
                  status.running, status.status == "running" else {
                throw LocalTestClientQMPError.notRunning
            }
        } catch { invalidate(); throw error }
    }

    public func quit() async throws {
        let token = try begin()
        defer { finish(token) }
        guard ready, descriptor >= 0 else { throw LocalTestClientQMPError.closed }
        do {
            try validateAcknowledgement(await command("quit", epoch: generation, deadline: clock.now.advanced(by: requestTimeout)))
            invalidate()
        } catch { invalidate(); throw error }
    }

    public func close() { invalidate() }

    private func validateAcknowledgement(_ data: Data) throws {
        guard data == Data("{}".utf8) else { throw LocalTestClientQMPError.malformedMessage }
    }

    private func begin() throws -> UUID {
        guard operation == nil else { throw LocalTestClientQMPError.busy }
        let token = UUID()
        operation = token
        return token
    }

    private func finish(_ token: UUID) { if operation == token { operation = nil } }

    private func invalidate() {
        generation &+= 1
        ready = false
        if descriptor >= 0 { Darwin.close(descriptor); descriptor = -1 }
        framer = LocalTestClientQMPFramer()
        messages.removeAll()
    }

    private func check(_ epoch: UInt64, _ deadline: ContinuousClock.Instant) throws {
        guard epoch == generation else { throw LocalTestClientQMPError.closed }
        guard !Task.isCancelled else { throw LocalTestClientQMPError.cancelled }
        guard clock.now < deadline else { throw LocalTestClientQMPError.timedOut }
    }

    private func pause(_ epoch: UInt64, _ deadline: ContinuousClock.Instant) async throws {
        try check(epoch, deadline)
        do { try await Task.sleep(for: .milliseconds(10)) }
        catch { throw LocalTestClientQMPError.cancelled }
        try check(epoch, deadline)
    }

    private func awaitConnection(epoch: UInt64, deadline: ContinuousClock.Instant) async throws {
        while true {
            try check(epoch, deadline)
            var item = pollfd(fd: descriptor, events: Int16(POLLOUT), revents: 0)
            let count = Darwin.poll(&item, 1, 0)
            if count < 0, errno != EINTR { throw LocalTestClientQMPError.system(errno) }
            if count > 0 {
                var error: Int32 = 0
                var length = socklen_t(MemoryLayout<Int32>.size)
                guard getsockopt(descriptor, SOL_SOCKET, SO_ERROR, &error, &length) == 0 else {
                    throw LocalTestClientQMPError.system(errno)
                }
                guard error == 0 else { throw LocalTestClientQMPError.system(error) }
                return
            }
            try await pause(epoch, deadline)
        }
    }

    private func command(_ name: String, epoch: UInt64, deadline: ContinuousClock.Instant) async throws -> Data {
        guard ["qmp_capabilities", "cont", "query-status", "quit"].contains(name) else {
            throw LocalTestClientQMPError.malformedMessage
        }
        sequence &+= 1
        let id = "ipxease-\(sequence)"
        var data = try JSONSerialization.data(withJSONObject: ["execute": name, "id": id], options: [.sortedKeys])
        data.append(contentsOf: [0x0d, 0x0a])
        var offset = 0
        while offset < data.count {
            try check(epoch, deadline)
            let written = data.withUnsafeBytes {
                Darwin.send(descriptor, $0.baseAddress!.advanced(by: offset), data.count - offset, 0)
            }
            if written > 0 { offset += written; continue }
            if written < 0, errno == EINTR { continue }
            guard written < 0, errno == EAGAIN || errno == EWOULDBLOCK else {
                throw LocalTestClientQMPError.system(written == 0 ? EPIPE : errno)
            }
            try await pause(epoch, deadline)
        }
        var eventCount = 0
        while true {
            let message = try LocalTestClientQMPMessage.decode(await nextMessage(epoch: epoch, deadline: deadline))
            switch message {
            case .event:
                eventCount += 1
                guard eventCount <= 64 else { throw LocalTestClientQMPError.oversizedMessage }
            case .reply(let replyID, let result):
                guard replyID == id else { throw LocalTestClientQMPError.unexpectedReply }
                return result
            case .error(let replyID, let reason):
                guard replyID == id else { throw LocalTestClientQMPError.unexpectedReply }
                throw LocalTestClientQMPError.commandFailed(reason)
            case .greeting: throw LocalTestClientQMPError.malformedMessage
            }
        }
    }

    private func nextMessage(epoch: UInt64, deadline: ContinuousClock.Instant) async throws -> Data {
        while true {
            try check(epoch, deadline)
            if !messages.isEmpty { return messages.removeFirst() }
            var bytes = [UInt8](repeating: 0, count: LocalTestClientQMPFramer.maximumMessageBytes)
            let count = bytes.withUnsafeMutableBytes { Darwin.recv(descriptor, $0.baseAddress, $0.count, 0) }
            if count > 0 {
                messages = try framer.ingest(Data(bytes.prefix(count)))
                continue
            }
            if count == 0 { try framer.validateEOF(); throw LocalTestClientQMPError.closed }
            if errno == EINTR { continue }
            guard errno == EAGAIN || errno == EWOULDBLOCK else { throw LocalTestClientQMPError.system(errno) }
            try await pause(epoch, deadline)
        }
    }

    private func validatePath(_ url: URL) throws -> LocalTestQMPSocketIdentity? {
        guard url.isFileURL, LocalTestClientPathValidation.absolute(url.path) else {
            throw LocalTestClientQMPError.invalidSocket
        }
        var parentDescriptor = Darwin.open("/", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard parentDescriptor >= 0 else { throw LocalTestClientQMPError.invalidSocket }
        defer { Darwin.close(parentDescriptor) }
        for component in url.deletingLastPathComponent().pathComponents.dropFirst() {
            let child = openat(parentDescriptor, component, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard child >= 0 else { throw LocalTestClientQMPError.invalidSocket }
            Darwin.close(parentDescriptor)
            parentDescriptor = child
        }
        var parent = stat()
        guard fstat(parentDescriptor, &parent) == 0,
              parent.st_mode & S_IFMT == S_IFDIR, parent.st_uid == getuid(),
              parent.st_mode & 0o777 == 0o700 else { throw LocalTestClientQMPError.invalidSocket }
        var socket = stat()
        if fstatat(parentDescriptor, url.lastPathComponent, &socket, AT_SYMLINK_NOFOLLOW) == 0 {
            guard socket.st_mode & S_IFMT == S_IFSOCK, socket.st_uid == getuid(),
                  socket.st_mode & 0o077 == 0 else { throw LocalTestClientQMPError.invalidSocket }
            return LocalTestQMPSocketIdentity(device: UInt64(socket.st_dev), inode: socket.st_ino, userIdentifier: socket.st_uid)
        } else if errno != ENOENT { throw LocalTestClientQMPError.invalidSocket }
        return nil
    }
}
