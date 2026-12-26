import Darwin
import Foundation
import Synchronization
import Testing
@testable import PXEServiceKit

struct LocalTestClientQMPTests {
    @Test("Fragmented and coalesced messages keep exact boundaries; oversized and partial messages fail")
    func framing() throws {
        var framer = LocalTestClientQMPFramer()
        let initial = try framer.ingest(Data(#"{"return":{},"id":"first"}"#.utf8))
        #expect(initial.isEmpty)
        let messages = try framer.ingest(Data("\r\n{\"event\":\"RESUME\"}\n".utf8))
        #expect(messages.count == 2)
        #expect(try LocalTestClientQMPMessage.decode(messages[0]) == .reply(id: "first", result: Data("{}".utf8)))
        #expect(try LocalTestClientQMPMessage.decode(messages[1]) == .event)
        try framer.validateEOF()
        var partial = LocalTestClientQMPFramer()
        _ = try partial.ingest(Data("{".utf8))
        #expect(throws: LocalTestClientQMPError.malformedMessage) { try partial.validateEOF() }
        var oversized = LocalTestClientQMPFramer()
        #expect(throws: LocalTestClientQMPError.oversizedMessage) {
            try oversized.ingest(Data(repeating: 0x20, count: 16 * 1024 + 1))
        }
    }

    @Test("Malformed control messages cannot become successful command replies", arguments: [
        "[]", "{}", "{\"return\":{}}", "{\"return\":{},\"id\":3}",
        "{\"error\":{},\"id\":\"x\"}", "{\"event\":\"RESUME\",\"return\":{}}",
        "{\"QMP\":{}}", "{\"return\":{},\"error\":{\"desc\":\"x\"},\"id\":\"x\"}",
    ])
    func malformed(message: String) {
        #expect(throws: LocalTestClientQMPError.self) { try LocalTestClientQMPMessage.decode(Data(message.utf8)) }
    }

    @Test("Connecting only negotiates capabilities; explicit resume requires cont ACK and running status")
    func realSocketHappyPath() async throws {
        try await withFixture(.success) { client, server in
            try await client.connect(socketURL: server.socketURL, expectedProcessIdentifier: getpid())
            #expect(await server.commands() == ["qmp_capabilities"])
            try await client.resumeAndVerifyRunning()
            #expect(await server.commands() == ["qmp_capabilities", "cont", "query-status"])
            try await client.quit()
            #expect(await server.commands() == ["qmp_capabilities", "cont", "query-status", "quit"])
        }
    }

    @Test("An existing physical /private/tmp socket retains exact path and peer authority")
    func physicalPrivateTemporarySocket() async throws {
        try await withFixture(.success, fixtureBaseURL: URL(fileURLWithPath: "/private/tmp")) { client, server in
            #expect(server.socketURL.path.hasPrefix("/private/tmp/"))
            var directory = stat()
            var socket = stat()
            try #require(lstat(server.rootURL.path, &directory) == 0)
            try #require(lstat(server.socketURL.path, &socket) == 0)
            #expect(directory.st_mode & S_IFMT == S_IFDIR)
            #expect(directory.st_mode & 0o777 == 0o700)
            #expect(directory.st_uid == getuid())
            #expect(socket.st_mode & S_IFMT == S_IFSOCK)
            #expect(socket.st_mode & 0o777 == 0o600)
            try await client.connect(socketURL: server.socketURL, expectedProcessIdentifier: getpid())
            try await client.resumeAndVerifyRunning()
            try await client.quit()
            #expect(await server.commands() == ["qmp_capabilities", "cont", "query-status", "quit"])
        }
    }

    @Test("Wrong IDs, command rejection and stopped status do not report a running client", arguments: [
        QMPFixtureScenario.wrongID, .contError, .notRunning,
    ])
    private func failedResume(scenario: QMPFixtureScenario) async throws {
        try await withFixture(scenario) { client, server in
            try await client.connect(socketURL: server.socketURL, expectedProcessIdentifier: getpid())
            do { try await client.resumeAndVerifyRunning(); Issue.record("Unsafe resume was accepted") }
            catch {
                #expect(error is LocalTestClientQMPError)
            }
            do { try await client.resumeAndVerifyRunning(); Issue.record("Failed connection remained reusable") }
            catch { #expect(error as? LocalTestClientQMPError == .closed) }
        }
    }

    @Test("A missing reply times out and closes the physical descriptor")
    func deadline() async throws {
        try await withFixture(.silent) { client, server in
            do { try await client.connect(socketURL: server.socketURL, expectedProcessIdentifier: getpid()); Issue.record("Silent fixture was accepted") }
            catch { #expect(error as? LocalTestClientQMPError == .timedOut) }
            let closed = await server.waitForPeerEOF()
            #expect(closed)
        }
    }

    @Test("A same-user socket from a different process identity is rejected before capabilities")
    func differentPeer() async throws {
        try await withFixture(.success) { client, server in
            let called = Mutex(false)
            do {
                try await client.connect(socketURL: server.socketURL, expectedProcessIdentifier: getpid() + 1,
                    onVerifiedSocket: { _ in called.withLock { $0 = true } })
                Issue.record("A foreign control peer was accepted")
            } catch { #expect(error as? LocalTestClientQMPError == .invalidSocket) }
            #expect(!called.withLock { $0 })
            #expect(await server.commands().isEmpty)
        }
    }

    @Test("Exact socket receipt is delivered before a malformed or silent control handshake", arguments: [
        QMPFixtureScenario.malformedGreeting, .silent,
    ])
    private func failedHandshakeRetainsReceipt(scenario: QMPFixtureScenario) async throws {
        try await withFixture(scenario) { client, server in
            let receipt = Mutex<LocalTestQMPSocketIdentity?>(nil)
            do {
                try await client.connect(socketURL: server.socketURL, expectedProcessIdentifier: getpid(),
                    onVerifiedSocket: { observed in receipt.withLock { $0 = observed } })
                Issue.record("Invalid handshake was accepted")
            } catch { #expect(error is LocalTestClientQMPError) }
            let captured = receipt.withLock { $0 }
            #expect(captured != nil)
            var metadata = stat()
            let observed = lstat(server.socketURL.path, &metadata)
            #expect(observed == 0)
            #expect(captured?.inode == metadata.st_ino)
            #expect(captured?.userIdentifier == getuid())
        }
    }

    @Test("Cancellation during an awaited reply closes and joins without an orphan socket worker")
    func cancellation() async throws {
        try await withFixture(.silent) { client, server in
            let request = Task { try await client.connect(socketURL: server.socketURL, expectedProcessIdentifier: getpid()) }
            let accepted = await server.waitForCommand()
            #expect(accepted)
            request.cancel()
            let result = await request.result
            if case .failure(let error) = result {
                #expect(error as? LocalTestClientQMPError == .cancelled)
            } else { Issue.record("Cancelled request succeeded") }
            let closed = await server.waitForPeerEOF()
            #expect(closed)
        }
    }

    @Test("Close during connection invalidates the request before descriptor reuse")
    func explicitClose() async throws {
        try await withFixture(.silent) { client, server in
            let request = Task { try await client.connect(socketURL: server.socketURL, expectedProcessIdentifier: getpid()) }
            let accepted = await server.waitForCommand()
            #expect(accepted)
            await client.close()
            let result = await request.result
            if case .failure(let error) = result {
                #expect(error as? LocalTestClientQMPError == .closed)
            } else { Issue.record("Closed request succeeded") }
            let closed = await server.waitForPeerEOF()
            #expect(closed)
        }
    }

    private func withFixture(_ scenario: QMPFixtureScenario,
                             fixtureBaseURL: URL = FileManager.default.homeDirectoryForCurrentUser,
                             body: (LocalTestClientQMP, QMPNativeSocketFixture) async throws -> Void) async throws {
        let server = try QMPNativeSocketFixture(scenario: scenario, fixtureBaseURL: fixtureBaseURL)
        let client = LocalTestClientQMP(requestTimeout: .milliseconds(300))
        let serving = Task { try await server.run() }
        do {
            try await body(client, server)
            await client.close()
            await server.close()
            serving.cancel()
            _ = await serving.result
            try FileManager.default.removeItem(at: server.rootURL)
        } catch {
            await client.close()
            await server.close()
            serving.cancel()
            _ = await serving.result
            try? FileManager.default.removeItem(at: server.rootURL)
            throw error
        }
    }
}

private enum QMPFixtureScenario: Sendable { case success, wrongID, contError, notRunning, silent, malformedGreeting }

/// Inert UNIX fixture: no QEMU, vmnet, PXE, privileged helper, or user media.
/// Every accept/read/write wait ends within two seconds; teardown closes descriptors and joins run().
private actor QMPNativeSocketFixture {
    nonisolated let socketURL: URL
    nonisolated let rootURL: URL
    private let scenario: QMPFixtureScenario
    private var listener: Int32
    private var peer: Int32 = -1
    private var recorded: [String] = []
    private var observedEOF = false
    private let clock = ContinuousClock()

    init(scenario: QMPFixtureScenario, fixtureBaseURL: URL) throws {
        self.scenario = scenario
        rootURL = fixtureBaseURL.appendingPathComponent(".IPXease-qmp-fixture-\(UUID())")
        socketURL = rootURL.appendingPathComponent("qmp.sock")
        listener = -1
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            listener = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
            guard listener >= 0, fcntl(listener, F_SETFL, O_NONBLOCK) == 0,
                  fcntl(listener, F_SETFD, FD_CLOEXEC) == 0 else { throw LocalTestClientQMPError.system(errno) }
            var address = sockaddr_un()
            address.sun_family = sa_family_t(AF_UNIX)
            address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
            let path = Array(socketURL.path.utf8) + [0]
            guard path.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw LocalTestClientQMPError.invalidSocket }
            withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path) }
            let listeningDescriptor = listener
            let bound = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.bind(listeningDescriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }
            guard bound == 0, chmod(socketURL.path, 0o600) == 0, Darwin.listen(listener, 1) == 0 else {
                throw LocalTestClientQMPError.system(errno)
            }
        } catch {
            if listener >= 0 { Darwin.close(listener); listener = -1 }
            try? FileManager.default.removeItem(at: rootURL)
            throw error
        }
    }

    deinit {
        if peer >= 0 { Darwin.close(peer) }
        if listener >= 0 { Darwin.close(listener) }
    }

    func commands() -> [String] { recorded }

    func close() {
        if peer >= 0 { Darwin.close(peer); peer = -1 }
        if listener >= 0 { Darwin.close(listener); listener = -1 }
    }

    func waitForCommand() async -> Bool {
        let deadline = clock.now.advanced(by: .seconds(1))
        while recorded.isEmpty, clock.now < deadline, listener >= 0 {
            do { try await Task.sleep(for: .milliseconds(5)) } catch { return false }
        }
        return !recorded.isEmpty
    }

    func waitForPeerEOF() async -> Bool {
        let deadline = clock.now.advanced(by: .seconds(1))
        while !observedEOF, clock.now < deadline, listener >= 0 {
            do { try await Task.sleep(for: .milliseconds(5)) } catch { return false }
        }
        return observedEOF
    }

    func run() async throws {
        let deadline = clock.now.advanced(by: .seconds(2))
        while peer < 0 {
            try check(deadline)
            peer = Darwin.accept(listener, nil, nil)
            if peer >= 0 { break }
            guard errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR else {
                throw LocalTestClientQMPError.system(errno)
            }
            try await Task.sleep(for: .milliseconds(5))
        }
        guard fcntl(peer, F_SETFL, O_NONBLOCK) == 0 else { throw LocalTestClientQMPError.system(errno) }
        var noSIGPIPE: Int32 = 1
        guard setsockopt(peer, SOL_SOCKET, SO_NOSIGPIPE, &noSIGPIPE, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
            throw LocalTestClientQMPError.system(errno)
        }
        // Deliberately fragment the greeting to exercise real socket framing.
        let greeting = Data((scenario == .malformedGreeting ? "{}\r\n" : "{\"QMP\":{\"version\":{\"qemu\":{\"major\":11}},\"capabilities\":[]}}\r\n").utf8)
        try await send(Data(greeting.prefix(8)), deadline)
        try await send(Data(greeting.dropFirst(8)), deadline)
        var framer = LocalTestClientQMPFramer()
        while true {
            try check(deadline)
            var bytes = [UInt8](repeating: 0, count: 1024)
            let count = bytes.withUnsafeMutableBytes { Darwin.recv(peer, $0.baseAddress, $0.count, 0) }
            if count == 0 { observedEOF = true; return }
            if count < 0 {
                guard errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR else {
                    throw LocalTestClientQMPError.system(errno)
                }
                try await Task.sleep(for: .milliseconds(5))
                continue
            }
            for message in try framer.ingest(Data(bytes.prefix(count))) {
                guard let dictionary = try JSONSerialization.jsonObject(with: message) as? [String: Any],
                      let command = dictionary["execute"] as? String, let id = dictionary["id"] as? String else {
                    throw LocalTestClientQMPError.malformedMessage
                }
                recorded.append(command)
                if scenario == .silent { continue }
                var reply: [String: Any] = ["id": id, "return": [:]]
                if command == "cont" {
                    if scenario == .wrongID { reply["id"] = "foreign-request" }
                    else if scenario == .contError { reply = ["id": id, "error": ["desc": "fixture denied cont"]] }
                    else { try await send(Data("{\"event\":\"RESUME\"}\r\n".utf8), deadline) }
                }
                if command == "query-status" {
                    reply["return"] = ["running": scenario != .notRunning,
                                         "status": scenario == .notRunning ? "paused" : "running"]
                }
                var data = try JSONSerialization.data(withJSONObject: reply)
                data.append(contentsOf: [13, 10])
                try await send(data, deadline)
            }
        }
    }

    private func check(_ deadline: ContinuousClock.Instant) throws {
        try Task.checkCancellation()
        guard listener >= 0, clock.now < deadline else { throw LocalTestClientQMPError.closed }
    }

    private func send(_ bytes: Data, _ deadline: ContinuousClock.Instant) async throws {
        var offset = 0
        while offset < bytes.count {
            try check(deadline)
            let count = bytes.withUnsafeBytes { Darwin.send(peer, $0.baseAddress!.advanced(by: offset), bytes.count - offset, 0) }
            if count > 0 { offset += count; continue }
            guard count < 0, errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR else {
                throw LocalTestClientQMPError.system(errno)
            }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}
