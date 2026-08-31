import CryptoKit
import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Mini-TFTP payload and server", .serialized)
struct MiniTFTPTests {
    // MARK: - Fixtures

    private struct PayloadFixture {
        let root: URL
        let manifest: MiniTFTPPayloadManifest
        let payloadBytes: [String: Data]

        init(
            bootFile requestedBootFile: Data? = nil,
            runnerCompatible: Bool = false
        ) throws {
            root = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Caches", isDirectory: true)
                .appendingPathComponent("mini-tftp-payload-\(UUID().uuidString)", isDirectory: true)
            let bootFile: Data = requestedBootFile
                ?? Data((0..<1_500).map { UInt8(truncatingIfNeeded: $0 &* 7) })
            let files: [String: Data]
            let manifestPaths: [String]
            if runnerCompatible {
                try FileManager.default.createDirectory(
                    at: root,
                    withIntermediateDirectories: true
                )
                let uefiFile = Data((0..<1_024).map {
                    UInt8(truncatingIfNeeded: $0 &* 11)
                })
                files = [
                    "undionly.kpxe": bootFile,
                    "snponly-unsigned.efi": uefiFile,
                ]
                try bootFile.write(to: root.appendingPathComponent("undionly.kpxe"))
                try uefiFile.write(to: root.appendingPathComponent("snponly-unsigned.efi"))
                manifestPaths = ["undionly.kpxe", "snponly-unsigned.efi"]
            } else {
                try FileManager.default.createDirectory(
                    at: root.appendingPathComponent("boot", isDirectory: true),
                    withIntermediateDirectories: true
                )
                let menuFile = Data("boot menu".utf8)
                let emptyFile = Data()
                files = [
                    "undionly.kpxe": bootFile,
                    "boot/menu.ipxe": menuFile,
                    "empty.bin": emptyFile,
                ]
                try bootFile.write(to: root.appendingPathComponent("undionly.kpxe"))
                try menuFile.write(to: root.appendingPathComponent("boot/menu.ipxe"))
                try emptyFile.write(to: root.appendingPathComponent("empty.bin"))
                manifestPaths = ["undionly.kpxe", "boot/menu.ipxe", "empty.bin"]
            }
            payloadBytes = files
            manifest = MiniTFTPPayloadManifest(
                entries: try manifestPaths.map { path in
                    guard let data = files[path] else {
                        throw MiniTFTPPayloadError.payloadFileMissing(path)
                    }
                    return try .init(
                        relativePath: path,
                        sha256: Self.digest(data),
                        byteCount: Int64(data.count)
                    )
                }
            )
        }

        static func digest(_ data: Data) -> String {
            SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }
    }

    private func makeServer(_ fixture: PayloadFixture) throws -> MiniTFTPServer {
        try sealPayloadTree(at: fixture.root)
        return makeUnverifiedServer(fixture)
    }

    private func makeUnverifiedServer(
        _ fixture: PayloadFixture,
        payloadRoot: URL? = nil,
        ownerUserIdentifier: UInt32 = UInt32(geteuid())
    ) -> MiniTFTPServer {
        MiniTFTPServer(configuration: .init(
            port: 0,
            payloadRoot: payloadRoot ?? fixture.root,
            manifest: fixture.manifest,
            ownerUserIdentifier: ownerUserIdentifier,
            retransmitCount: 2,
            retransmitIntervalNanoseconds: 50_000_000
        ))
    }

    private func withStartedServer<Result: Sendable>(
        _ server: MiniTFTPServer,
        operation: @Sendable () async throws -> Result
    ) async throws -> Result {
        try await server.start()
        do {
            let result = try await operation()
            try await server.stop()
            return result
        } catch {
            try? await server.stop()
            throw error
        }
    }

    private func sealPayloadTree(at root: URL) throws {
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: nil
        ) else {
            throw MiniTFTPPayloadError.payloadRootInvalid
        }
        var directories: [URL] = []
        for case let entry as URL in enumerator {
            var metadata = stat()
            guard lstat(entry.path, &metadata) == 0 else {
                throw MiniTFTPPayloadError.payloadFileInvalid(entry.lastPathComponent)
            }
            switch metadata.st_mode & S_IFMT {
            case S_IFDIR:
                directories.append(entry)
            case S_IFREG:
                guard chmod(entry.path, 0o440) == 0 else {
                    throw MiniTFTPPayloadError.payloadFileInvalid(entry.lastPathComponent)
                }
            default:
                continue
            }
        }
        for directory in directories.sorted(by: { $0.pathComponents.count > $1.pathComponents.count }) {
            guard chmod(directory.path, 0o550) == 0 else {
                throw MiniTFTPPayloadError.payloadDirectoryInvalid(directory.lastPathComponent)
            }
        }
        guard chmod(root.path, 0o550) == 0 else {
            throw MiniTFTPPayloadError.payloadRootInvalid
        }
    }

    private func removePayloadTree(at root: URL) {
        _ = chmod(root.path, 0o700)
        if let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: nil
        ) {
            for case let entry as URL in enumerator {
                var metadata = stat()
                guard lstat(entry.path, &metadata) == 0 else { continue }
                switch metadata.st_mode & S_IFMT {
                case S_IFDIR:
                    _ = chmod(entry.path, 0o700)
                case S_IFREG:
                    _ = chmod(entry.path, 0o600)
                default:
                    break
                }
            }
        }
        try? FileManager.default.removeItem(at: root)
    }

    /// A loopback TFTP client: sends an RRQ and drives the TID handshake.
    private final class TestClient: @unchecked Sendable {
        let socket: Int32
        let port: UInt16
        var serverTransferEndpoint: sockaddr_in?

        init() throws {
            let socketFD = Darwin.socket(AF_INET, SOCK_DGRAM, 0)
            guard socketFD >= 0 else { throw MiniTFTPServerError.socketFailed }
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = UInt16(0).bigEndian
            address.sin_addr.s_addr = Self.loopback
            let bound = withUnsafeMutablePointer(to: &address) {
                Darwin.bind(socketFD, UnsafeMutableRawPointer($0).assumingMemoryBound(to: sockaddr.self), socklen_t(MemoryLayout<sockaddr_in>.size))
            }
            guard bound == 0 else {
                Darwin.close(socketFD)
                throw MiniTFTPServerError.bindFailed(0)
            }
            var boundAddress = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            withUnsafeMutablePointer(to: &boundAddress) {
                _ = Darwin.getsockname(socketFD, UnsafeMutableRawPointer($0).assumingMemoryBound(to: sockaddr.self), &length)
            }
            socket = socketFD
            port = UInt16(bigEndian: boundAddress.sin_port)
        }

        deinit {
            Darwin.close(socket)
        }

        var peerAddress: sockaddr_in {
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = port.bigEndian
            address.sin_addr.s_addr = Self.loopback
            return address
        }

        static let loopback: in_addr_t = {
            var address = in_addr()
            inet_pton(AF_INET, "127.0.0.1", &address)
            return address.s_addr
        }()

        func sendRRQ(
            path: String,
            options: [(String, String)] = [],
            serverPort: UInt16? = nil,
            via socketOverride: Int32? = nil
        ) throws {
            var data = Data([0, 1])
            data.append(Data(path.utf8))
            data.append(0)
            for (name, value) in options {
                data.append(Data(name.utf8))
                data.append(0)
                data.append(Data(value.utf8))
                data.append(0)
            }
            let target = socketOverride ?? socket
            // Direct-transfer tests use the discard port; dispatch tests can
            // target the server's bound primary port.
            var destination = sockaddr_in()
            destination.sin_family = sa_family_t(AF_INET)
            destination.sin_port = (serverPort ?? 9).bigEndian
            destination.sin_addr.s_addr = Self.loopback
            let sent = data.withUnsafeBytes { raw in
                Darwin.sendto(
                    target,
                    raw.baseAddress,
                    raw.count,
                    0,
                    withUnsafeMutablePointer(to: &destination) {
                        UnsafeMutableRawPointer($0).assumingMemoryBound(to: sockaddr.self)
                    },
                    socklen_t(MemoryLayout<sockaddr_in>.size)
                )
            }
            #expect(sent == data.count)
        }

        func receive(
            from socketOverride: Int32? = nil,
            timeoutMicroseconds: Int32 = 2_000_000
        ) throws -> Data {
            var buffer = [UInt8](repeating: 0, count: 9_600)
            var source = sockaddr_in()
            var sourceLength = socklen_t(MemoryLayout<sockaddr_in>.size)
            let target = socketOverride ?? socket
            // Bounded receive: a broken handshake must fail the test, not hang it.
            var timeout = timeval(
                tv_sec: Int(timeoutMicroseconds / 1_000_000),
                tv_usec: timeoutMicroseconds % 1_000_000
            )
            Darwin.setsockopt(target, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            let received = buffer.withUnsafeMutableBytes { raw in
                Darwin.recvfrom(
                    target,
                    raw.baseAddress,
                    raw.count,
                    0,
                    withUnsafeMutablePointer(to: &source) {
                        UnsafeMutableRawPointer($0).assumingMemoryBound(to: sockaddr.self)
                    },
                    &sourceLength
                )
            }
            guard received > 0 else { throw MiniTFTPServerError.transferTimedOut }
            if socketOverride == nil {
                if let serverTransferEndpoint {
                    #expect(source.sin_family == serverTransferEndpoint.sin_family)
                    #expect(source.sin_addr.s_addr == serverTransferEndpoint.sin_addr.s_addr)
                    #expect(source.sin_port == serverTransferEndpoint.sin_port)
                } else {
                    serverTransferEndpoint = source
                }
            }
            return Data(buffer.prefix(received))
        }

        func receiveIfAvailable(timeoutMicroseconds: Int32 = 200_000) -> Data? {
            try? receive(timeoutMicroseconds: timeoutMicroseconds)
        }

        func sendAcknowledgment(block: UInt16, from socketOverride: Int32? = nil) throws {
            var data = Data([0, 4])
            data.append(UInt8(truncatingIfNeeded: block >> 8))
            data.append(UInt8(truncatingIfNeeded: block))
            guard var destination = serverTransferEndpoint else {
                throw MiniTFTPServerError.transferTimedOut
            }
            let sourceSocket = socketOverride ?? socket
            let sent = data.withUnsafeBytes { raw in
                Darwin.sendto(
                    sourceSocket,
                    raw.baseAddress,
                    raw.count,
                    0,
                    withUnsafeMutablePointer(to: &destination) {
                        UnsafeMutableRawPointer($0).assumingMemoryBound(to: sockaddr.self)
                    },
                    socklen_t(MemoryLayout<sockaddr_in>.size)
                )
            }
            #expect(sent == 4)
        }

        func receiveAll(expectingBlocks: Int, blockSize: Int = 512) throws -> Data {
            var received = Data()
            for _ in 0..<expectingBlocks {
                let packet = try receive()
                guard packet.count >= 4, packet[0] == 0, packet[1] == 3 else {
                    return Data()
                }
                received.append(packet.dropFirst(4))
                let block = (UInt16(packet[2]) << 8) | UInt16(packet[3])
                try sendAcknowledgment(block: block)
                if packet.count < blockSize + 4 { break }
            }
            return received
        }
    }

    private func receiveFirstPacket(
        path: String,
        from serverPort: UInt16
    ) async throws -> (client: TestClient, packet: Data) {
        for _ in 0..<5 {
            let client = try TestClient()
            try client.sendRRQ(path: path, serverPort: serverPort)
            if let packet = client.receiveIfAvailable(timeoutMicroseconds: 400_000) {
                return (client, packet)
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw MiniTFTPServerError.transferTimedOut
    }

    // MARK: - Manifest and payload verification

    @Test("manifest entries reject traversal and invalid fields")
    func manifestValidation() {
        #expect(throws: MiniTFTPPayloadError.unsafeManifestPath("../evil")) {
            _ = try MiniTFTPPayloadManifest.Entry(
                relativePath: "../evil",
                sha256: String(repeating: "a", count: 64),
                byteCount: 1
            )
        }
        #expect(throws: MiniTFTPPayloadError.unsafeManifestPath("boot/../../etc")) {
            _ = try MiniTFTPPayloadManifest.Entry(
                relativePath: "boot/../../etc",
                sha256: String(repeating: "a", count: 64),
                byteCount: 1
            )
        }
        #expect(throws: MiniTFTPPayloadError.invalidManifestDigest("x")) {
            _ = try MiniTFTPPayloadManifest.Entry(relativePath: "x", sha256: "not-a-digest", byteCount: 1)
        }
        #expect(throws: MiniTFTPPayloadError.invalidManifestByteCount("x")) {
            _ = try MiniTFTPPayloadManifest.Entry(
                relativePath: "x",
                sha256: String(repeating: "a", count: 64),
                byteCount: -1
            )
        }
    }

    @Test("decoded manifest entries cannot bypass traversal validation")
    func decodedManifestRejectsTraversal() {
        let digest = String(repeating: "a", count: 64)
        let encoded = Data(
            """
            {
              "schemaVersion": 1,
              "entries": [
                {
                  "relativePath": "../evil",
                  "sha256": "\(digest)",
                  "byteCount": 1
                }
              ]
            }
            """.utf8
        )
        #expect(throws: MiniTFTPPayloadError.unsafeManifestPath("../evil")) {
            _ = try JSONDecoder().decode(MiniTFTPPayloadManifest.self, from: encoded)
        }
    }

    @Test("manifest validation rejects case-insensitive duplicate paths")
    func manifestRejectsCaseInsensitiveDuplicates() throws {
        let digest = String(repeating: "a", count: 64)
        let manifest = MiniTFTPPayloadManifest(entries: [
            try .init(relativePath: "Boot/Menu.ipxe", sha256: digest, byteCount: 1),
            try .init(relativePath: "boot/menu.ipxe", sha256: digest, byteCount: 1),
        ])
        #expect(throws: MiniTFTPPayloadError.duplicateManifestPath("boot/menu.ipxe")) {
            try manifest.validate()
        }

        let encoded = try JSONEncoder().encode(manifest)
        #expect(throws: MiniTFTPPayloadError.duplicateManifestPath("boot/menu.ipxe")) {
            _ = try JSONDecoder().decode(MiniTFTPPayloadManifest.self, from: encoded)
        }
    }

    @Test("manifest aggregate bounds fail closed without arithmetic overflow")
    func manifestAggregateBounds() throws {
        let digest = String(repeating: "a", count: 64)
        let manifest = MiniTFTPPayloadManifest(entries: try (0..<5).map { index in
            try .init(
                relativePath: "payload-\(index).bin",
                sha256: digest,
                byteCount: MiniTFTPPayloadManifest.maximumEntryByteCount
            )
        })
        #expect(throws: MiniTFTPPayloadError.manifestPayloadTooLarge) {
            try manifest.validate()
        }
        #expect(manifest.totalPayloadBytes == Int64.max)

        let encoded = try JSONEncoder().encode(manifest)
        #expect(throws: MiniTFTPPayloadError.manifestPayloadTooLarge) {
            _ = try JSONDecoder().decode(MiniTFTPPayloadManifest.self, from: encoded)
        }

        var mutatedEntry = try MiniTFTPPayloadManifest.Entry(
            relativePath: "mutated.bin",
            sha256: digest,
            byteCount: 1
        )
        mutatedEntry.byteCount = Int64.max
        let mutatedManifest = MiniTFTPPayloadManifest(entries: [mutatedEntry])
        #expect(mutatedManifest.totalPayloadBytes == Int64.max)
    }

    @Test("manifest entries accept the largest staged bootstrap and cap at 16 MiB")
    func manifestEntryByteCountBoundary() throws {
        let digest = String(repeating: "a", count: 64)
        // The live boot chain stages ipxe-unsigned.efi at 1,148,416 bytes,
        // which exceeded the original 1 MiB cap and rolled every Start back.
        _ = try MiniTFTPPayloadManifest.Entry(
            relativePath: "ipxe-unsigned.efi",
            sha256: digest,
            byteCount: 1_148_416
        )
        #expect(throws: MiniTFTPPayloadError.invalidManifestByteCount("x")) {
            _ = try MiniTFTPPayloadManifest.Entry(
                relativePath: "x",
                sha256: digest,
                byteCount: MiniTFTPPayloadManifest.maximumEntryByteCount + 1
            )
        }
    }

    @Test("payload verification accepts a bootstrap larger than 1 MiB")
    func payloadVerificationAcceptsLargeBootstrap() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mini-tftp-large-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let data = Data(repeating: 0x5A, count: 1_148_416)
        let fileURL = root.appendingPathComponent("ipxe-unsigned.efi")
        try data.write(to: fileURL)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let manifest = MiniTFTPPayloadManifest(entries: [
            try MiniTFTPPayloadManifest.Entry(
                relativePath: "ipxe-unsigned.efi",
                sha256: digest,
                byteCount: Int64(data.count)
            ),
        ])
        try MiniTFTPPayloadVerifier.verify(payloadRoot: root, manifest: manifest)
    }

    @Test("payload verification is hash-bound and fail-closed")
    func payloadVerification() throws {
        let fixture = try PayloadFixture()
        defer { removePayloadTree(at: fixture.root) }
        try MiniTFTPPayloadVerifier.verify(payloadRoot: fixture.root, manifest: fixture.manifest)

        try Data("tampered".utf8).write(to: fixture.root.appendingPathComponent("boot/menu.ipxe"))
        #expect(throws: MiniTFTPPayloadError.payloadByteCountMismatch("boot/menu.ipxe")) {
            try MiniTFTPPayloadVerifier.verify(payloadRoot: fixture.root, manifest: fixture.manifest)
        }

        try Data(repeating: 0x58, count: 9).write(to: fixture.root.appendingPathComponent("boot/menu.ipxe"))
        #expect(throws: MiniTFTPPayloadError.payloadHashMismatch("boot/menu.ipxe")) {
            try MiniTFTPPayloadVerifier.verify(payloadRoot: fixture.root, manifest: fixture.manifest)
        }

        try FileManager.default.removeItem(at: fixture.root.appendingPathComponent("undionly.kpxe"))
        #expect(throws: MiniTFTPPayloadError.payloadFileMissing("undionly.kpxe")) {
            try MiniTFTPPayloadVerifier.verify(payloadRoot: fixture.root, manifest: fixture.manifest)
        }
    }

    // MARK: - Descriptor authority

    @Test("the payload root cannot be a symlink")
    func symlinkPayloadRootIsRefused() async throws {
        let fixture = try PayloadFixture()
        defer { removePayloadTree(at: fixture.root) }
        try sealPayloadTree(at: fixture.root)
        let linkedRoot = fixture.root.deletingLastPathComponent()
            .appendingPathComponent("mini-tftp-root-link-\(UUID().uuidString)")
        try FileManager.default.createSymbolicLink(
            at: linkedRoot,
            withDestinationURL: fixture.root
        )
        defer { try? FileManager.default.removeItem(at: linkedRoot) }

        let server = makeUnverifiedServer(fixture, payloadRoot: linkedRoot)
        await #expect(throws: MiniTFTPPayloadError.payloadRootInvalid) {
            try await server.start()
        }
    }

    @Test("an intermediate payload directory cannot be a symlink")
    func symlinkPayloadDirectoryIsRefused() async throws {
        let fixture = try PayloadFixture()
        defer { removePayloadTree(at: fixture.root) }
        try sealPayloadTree(at: fixture.root)
        let bootDirectory = fixture.root.appendingPathComponent("boot", isDirectory: true)
        let realBootDirectory = fixture.root.appendingPathComponent("boot-real", isDirectory: true)
        try #require(chmod(fixture.root.path, 0o750) == 0)
        try FileManager.default.moveItem(at: bootDirectory, to: realBootDirectory)
        try FileManager.default.createSymbolicLink(
            at: bootDirectory,
            withDestinationURL: realBootDirectory
        )
        try #require(chmod(fixture.root.path, 0o550) == 0)

        let server = makeUnverifiedServer(fixture)
        await #expect(throws: MiniTFTPPayloadError.payloadDirectoryInvalid("boot")) {
            try await server.start()
        }
    }

    @Test("a payload file cannot be a symlink")
    func symlinkPayloadFileIsRefused() async throws {
        let fixture = try PayloadFixture()
        defer { removePayloadTree(at: fixture.root) }
        try sealPayloadTree(at: fixture.root)
        let payload = fixture.root.appendingPathComponent("undionly.kpxe")
        let realPayload = fixture.root.appendingPathComponent("undionly-real.kpxe")
        try #require(chmod(fixture.root.path, 0o750) == 0)
        try FileManager.default.moveItem(at: payload, to: realPayload)
        try FileManager.default.createSymbolicLink(at: payload, withDestinationURL: realPayload)
        try #require(chmod(fixture.root.path, 0o550) == 0)

        let server = makeUnverifiedServer(fixture)
        await #expect(throws: MiniTFTPPayloadError.payloadFileInvalid("undionly.kpxe")) {
            try await server.start()
        }
    }

    @Test("the server requires an explicit non-root payload owner")
    func explicitPayloadOwnerIsRequired() async throws {
        let fixture = try PayloadFixture()
        defer { removePayloadTree(at: fixture.root) }
        try sealPayloadTree(at: fixture.root)

        let missingOwnerServer = MiniTFTPServer(configuration: .init(
            port: 0,
            payloadRoot: fixture.root,
            manifest: MiniTFTPPayloadManifest(entries: []),
            ownerUserIdentifier: 0
        ))
        await #expect(throws: MiniTFTPServerError.invalidOwnerUserIdentifier) {
            try await missingOwnerServer.start()
        }

        let currentOwner = UInt32(geteuid())
        let differentOwner: UInt32 = currentOwner == 1 ? 2 : 1
        let foreignOwnerServer = makeUnverifiedServer(
            fixture,
            ownerUserIdentifier: differentOwner
        )
        await #expect(throws: MiniTFTPPayloadError.payloadRootInvalid) {
            try await foreignOwnerServer.start()
        }
    }

    @Test("writable payload roots are refused")
    func writablePayloadRootIsRefused() async throws {
        let fixture = try PayloadFixture()
        defer { removePayloadTree(at: fixture.root) }
        try sealPayloadTree(at: fixture.root)
        try #require(chmod(fixture.root.path, 0o750) == 0)

        let server = makeUnverifiedServer(fixture)
        await #expect(throws: MiniTFTPPayloadError.payloadRootInvalid) {
            try await server.start()
        }
    }

    @Test("writable payload directories are refused")
    func writablePayloadDirectoryIsRefused() async throws {
        let fixture = try PayloadFixture()
        defer { removePayloadTree(at: fixture.root) }
        try sealPayloadTree(at: fixture.root)
        try #require(chmod(fixture.root.appendingPathComponent("boot").path, 0o750) == 0)

        let server = makeUnverifiedServer(fixture)
        await #expect(throws: MiniTFTPPayloadError.payloadDirectoryInvalid("boot")) {
            try await server.start()
        }
    }

    @Test("writable payload files are refused")
    func writablePayloadFileIsRefused() async throws {
        let fixture = try PayloadFixture()
        defer { removePayloadTree(at: fixture.root) }
        try sealPayloadTree(at: fixture.root)
        try #require(chmod(fixture.root.appendingPathComponent("undionly.kpxe").path, 0o640) == 0)

        let server = makeUnverifiedServer(fixture)
        await #expect(throws: MiniTFTPPayloadError.payloadFileInvalid("undionly.kpxe")) {
            try await server.start()
        }
    }

    @Test("multiply linked payload files are refused")
    func hardLinkedPayloadFileIsRefused() async throws {
        let fixture = try PayloadFixture()
        defer { removePayloadTree(at: fixture.root) }
        try sealPayloadTree(at: fixture.root)
        let payload = fixture.root.appendingPathComponent("undionly.kpxe")
        let secondLink = fixture.root.appendingPathComponent("undionly-shadow.kpxe")
        try #require(chmod(fixture.root.path, 0o750) == 0)
        try FileManager.default.linkItem(at: payload, to: secondLink)
        try #require(chmod(fixture.root.path, 0o550) == 0)

        let server = makeUnverifiedServer(fixture)
        await #expect(throws: MiniTFTPPayloadError.payloadFileInvalid("undionly.kpxe")) {
            try await server.start()
        }
    }

    // MARK: - Transfer supervision

    @Test("burst admission is capped at eight with no pending queue")
    func transferAdmissionCap() async throws {
        let supervisor = MiniTFTPTransferSupervisor(limit: 8)
        let generation = try supervisor.beginGeneration()
        let attempts = (0..<64).map { _ in
            supervisor.tryAdmit(generation: generation)
        }
        let permits = attempts.compactMap { $0 }
        let snapshot = supervisor.snapshot()

        #expect(permits.count == 8)
        #expect(snapshot.activeCount == 8)
        #expect(snapshot.peakActiveCount == 8)
        #expect(snapshot.rejectedCount == 56)

        supervisor.invalidate(generation: generation)
        for permit in permits {
            permit.finish()
        }
        #expect(await supervisor.waitUntilDrained(timeoutNanoseconds: 100_000_000))
    }

    @Test("invalidation cancels a task registered after the snapshot race")
    func invalidationBeforeLateTaskRegistration() async throws {
        let supervisor = MiniTFTPTransferSupervisor(limit: 1)
        let generation = try supervisor.beginGeneration()
        let permit = try #require(supervisor.tryAdmit(generation: generation))

        supervisor.invalidate(generation: generation)
        let task = Task<Void, Never> {
            defer { permit.finish() }
            try? await Task.sleep(for: .seconds(30))
        }
        permit.register(task: task)
        await task.value

        #expect(task.isCancelled)
        #expect(await supervisor.waitUntilDrained(timeoutNanoseconds: 100_000_000))
    }

    // MARK: - Transfers

    @Test("a same-size post-start mutation is rejected before RRQ payload bytes")
    func sameSizePostStartMutationIsRefused() async throws {
        let fixture = try PayloadFixture()
        defer { removePayloadTree(at: fixture.root) }
        let server = try makeServer(fixture)
        try await server.start()
        do {
            let payload = fixture.root.appendingPathComponent("undionly.kpxe")
            let mutatedBytes = Data(repeating: 0xA5, count: 1_500)
            try #require(chmod(payload.path, 0o600) == 0)
            try mutatedBytes.write(to: payload)
            try #require(chmod(payload.path, 0o440) == 0)

            let client = try TestClient()
            let request = try #require(MiniTFTPRequestPacket.parse(
                Data([0, 1]) + Data("undionly.kpxe".utf8) + Data([0])
            ))
            let peer = MiniTFTPPeerAddress(client.peerAddress)
            let serverTask = Task {
                try await server.serveRequest(
                    rrq: request,
                    from: peer
                )
            }
            let response = try client.receive()
            #expect(response.count >= 4)
            #expect(response.prefix(4) == Data([0, 5, 0, 2]))
            #expect(try await serverTask.value == 0)
            try await server.stop()
        } catch {
            try? await server.stop()
            throw error
        }
    }

    @Test("an RRQ transfers the exact sealed bytes with the TID handshake")
    func rrqTransfersExactBytes() async throws {
        let fixture = try PayloadFixture()
        let server = try makeServer(fixture)
        let client = try TestClient()
        defer { removePayloadTree(at: fixture.root) }
        _ = try await withStartedServer(server) {
            try client.sendRRQ(path: "undionly.kpxe")
            var requestBytes = Data([0, 1])
            requestBytes.append(Data("undionly.kpxe".utf8))
            requestBytes.append(0)
            let request = try #require(MiniTFTPRequestPacket.parse(requestBytes))
            let peer = MiniTFTPPeerAddress(client.peerAddress)
            let serverTask = Task {
                try await server.serveRequest(rrq: request, from: peer)
            }
            var received = Data()
            for _ in 0..<8 {
                let packet = try client.receive()
                guard packet.count >= 4, packet[0] == 0, packet[1] == 3 else { break }
                received.append(packet.dropFirst(4))
                let block = (UInt16(packet[2]) << 8) | UInt16(packet[3])
                try client.sendAcknowledgment(block: block)
                if packet.count < 512 + 4 { break }
            }
            let result = try await serverTask.value
            #expect(result == 1_500)
            #expect(received == fixture.payloadBytes["undionly.kpxe"])
        }
    }

    @Test("the blocksize option is negotiated with an OACK")
    func blocksizeNegotiation() async throws {
        let fixture = try PayloadFixture()
        let server = try makeServer(fixture)
        let client = try TestClient()
        defer { removePayloadTree(at: fixture.root) }
        try await withStartedServer(server) {
            try client.sendRRQ(path: "undionly.kpxe", options: [("blksize", "1024")])
            var requestBytes = Data([0, 1])
            requestBytes.append(Data("undionly.kpxe".utf8))
            requestBytes.append(0)
            requestBytes.append(Data("blksize".utf8))
            requestBytes.append(0)
            requestBytes.append(Data("1024".utf8))
            requestBytes.append(0)
            let request = try #require(MiniTFTPRequestPacket.parse(requestBytes))
            let peer = MiniTFTPPeerAddress(client.peerAddress)
            let serverTask = Task {
                try await server.serveRequest(rrq: request, from: peer)
            }

            let first = try client.receive()
            #expect(first.count >= 4)
            #expect(first[0] == 0 && first[1] == 6)  // OACK
            try client.sendAcknowledgment(block: 0)

            var received = Data()
            for _ in 0..<8 {
                let packet = try client.receive()
                guard packet.count >= 4, packet[0] == 0, packet[1] == 3 else { break }
                received.append(packet.dropFirst(4))
                let block = (UInt16(packet[2]) << 8) | UInt16(packet[3])
                try client.sendAcknowledgment(block: block)
                if packet.count < 1024 + 4 { break }
            }
            let result = try await serverTask.value
            #expect(result == 1_500)
            #expect(received == fixture.payloadBytes["undionly.kpxe"])
        }
    }

    @Test("the tsize 0 option is answered with the exact sealed byte count in OACK")
    func tsizeNegotiation() async throws {
        let fixture = try PayloadFixture()
        let server = try makeServer(fixture)
        let client = try TestClient()
        defer { removePayloadTree(at: fixture.root) }
        try await withStartedServer(server) {
            try client.sendRRQ(path: "/undionly.kpxe", options: [("blksize", "1468"), ("tsize", "0")])
            var requestBytes = Data([0, 1])
            requestBytes.append(Data("/undionly.kpxe".utf8))
            requestBytes.append(0)
            requestBytes.append(Data("octet".utf8))
            requestBytes.append(0)
            requestBytes.append(Data("blksize".utf8))
            requestBytes.append(0)
            requestBytes.append(Data("1468".utf8))
            requestBytes.append(0)
            requestBytes.append(Data("tsize".utf8))
            requestBytes.append(0)
            requestBytes.append(Data("0".utf8))
            requestBytes.append(0)
            let request = try #require(MiniTFTPRequestPacket.parse(requestBytes))
            let peer = MiniTFTPPeerAddress(client.peerAddress)
            let serverTask = Task {
                try await server.serveRequest(rrq: request, from: peer)
            }

            let first = try client.receive()
            #expect(first.count >= 4)
            #expect(first[0] == 0 && first[1] == 6)  // OACK
            let oackString = String(decoding: first.dropFirst(2), as: UTF8.self)
            #expect(oackString.contains("tsize\01500\0"))
            #expect(oackString.contains("blksize\01468\0"))
            try client.sendAcknowledgment(block: 0)

            var received = Data()
            for _ in 0..<8 {
                let packet = try client.receive()
                guard packet.count >= 4, packet[0] == 0, packet[1] == 3 else { break }
                received.append(packet.dropFirst(4))
                let block = (UInt16(packet[2]) << 8) | UInt16(packet[3])
                try client.sendAcknowledgment(block: block)
                if packet.count < 1468 + 4 { break }
            }
            let result = try await serverTask.value
            #expect(result == 1_500)
            #expect(received == fixture.payloadBytes["undionly.kpxe"])
        }
    }

    @Test("unsealed paths are refused with file-not-found and write requests are illegal")
    func refusals() async throws {
        let fixture = try PayloadFixture()
        let server = try makeServer(fixture)
        defer { removePayloadTree(at: fixture.root) }
        try await withStartedServer(server) {
            let traversal = try #require(MiniTFTPRequestPacket.parse(
                Data([0, 1]) + Data("../../etc/passwd".utf8) + Data([0])
            ))
            #expect(try await server.serveRequest(rrq: traversal, from: MiniTFTPPeerAddress(TestClient().peerAddress)) == 0)

            let unknown = try #require(MiniTFTPRequestPacket.parse(
                Data([0, 1]) + Data("not-in-manifest.bin".utf8) + Data([0])
            ))
            #expect(try await server.serveRequest(rrq: unknown, from: MiniTFTPPeerAddress(TestClient().peerAddress)) == 0)

            let write = try #require(MiniTFTPRequestPacket.parse(
                Data([0, 2]) + Data("undionly.kpxe".utf8) + Data([0])
            ))
            #expect(try await server.serveRequest(rrq: write, from: MiniTFTPPeerAddress(TestClient().peerAddress)) == 0)
        }
    }

    @Test("a silent client triggers bounded retransmission then a timeout")
    func retransmitAndTimeout() async throws {
        let fixture = try PayloadFixture()
        defer { removePayloadTree(at: fixture.root) }
        try sealPayloadTree(at: fixture.root)
        let server = MiniTFTPServer(configuration: .init(
            port: 0,
            payloadRoot: fixture.root,
            manifest: fixture.manifest,
            ownerUserIdentifier: UInt32(geteuid()),
            retransmitCount: 1,
            retransmitIntervalNanoseconds: 30_000_000
        ))
        let client = try TestClient()
        try client.sendRRQ(path: "undionly.kpxe")
        let request = try #require(MiniTFTPRequestPacket.parse(
            Data([0, 1]) + Data("undionly.kpxe".utf8) + Data([0])
        ))
        _ = try await withStartedServer(server) {
            await #expect(throws: MiniTFTPServerError.transferTimedOut) {
                _ = try await server.serveRequest(
                    rrq: request,
                    from: MiniTFTPPeerAddress(client.peerAddress)
                )
            }
        }
    }

    @Test("an ACK from the same IP but a different TID cannot advance a transfer")
    func wrongSourcePortAcknowledgmentIsIgnored() async throws {
        let fixture = try PayloadFixture()
        defer { removePayloadTree(at: fixture.root) }
        try sealPayloadTree(at: fixture.root)
        let server = MiniTFTPServer(configuration: .init(
            port: 0,
            payloadRoot: fixture.root,
            manifest: fixture.manifest,
            ownerUserIdentifier: UInt32(geteuid()),
            retransmitCount: 2,
            retransmitIntervalNanoseconds: 300_000_000
        ))
        let authorizedClient = try TestClient()
        let wrongTIDClient = try TestClient()
        try #require(authorizedClient.port != wrongTIDClient.port)
        let expectedBytes = try #require(fixture.payloadBytes["undionly.kpxe"])
        let request = try #require(MiniTFTPRequestPacket.parse(
            Data([0, 1]) + Data("undionly.kpxe".utf8) + Data([0])
        ))

        try await server.start()
        let transferTask = Task {
            try await server.serveRequest(
                rrq: request,
                from: MiniTFTPPeerAddress(authorizedClient.peerAddress)
            )
        }
        do {
            let first = try authorizedClient.receive()
            try #require(first.count >= 4)
            #expect(first.prefix(4) == Data([0, 3, 0, 1]))
            #expect(Data(first.dropFirst(4)) == Data(expectedBytes.prefix(512)))

            try authorizedClient.sendAcknowledgment(
                block: 1,
                from: wrongTIDClient.socket
            )
            let earlyPacket = authorizedClient.receiveIfAvailable(
                timeoutMicroseconds: 100_000
            )
            #expect(earlyPacket == nil)

            let retransmission: Data
            if let earlyPacket {
                retransmission = earlyPacket
            } else {
                retransmission = try authorizedClient.receive(
                    timeoutMicroseconds: 500_000
                )
            }
            #expect(retransmission == first)

            try authorizedClient.sendAcknowledgment(block: 1)
            let second = try authorizedClient.receive()
            try #require(second.count >= 4)
            #expect(second.prefix(4) == Data([0, 3, 0, 2]))
            try authorizedClient.sendAcknowledgment(block: 2)

            let final = try authorizedClient.receive()
            try #require(final.count >= 4)
            #expect(final.prefix(4) == Data([0, 3, 0, 3]))
            try authorizedClient.sendAcknowledgment(block: 3)

            #expect(try await transferTask.value == 1_500)
            try await server.stop()
        } catch {
            try? await server.stop()
            transferTask.cancel()
            _ = try? await transferTask.value
            throw error
        }
    }

    @Test("Stop cancels and drains an in-flight transfer before returning")
    func stopDrainsInFlightTransfer() async throws {
        let fixture = try PayloadFixture()
        defer { removePayloadTree(at: fixture.root) }
        try sealPayloadTree(at: fixture.root)
        let server = MiniTFTPServer(configuration: .init(
            port: 0,
            payloadRoot: fixture.root,
            manifest: fixture.manifest,
            ownerUserIdentifier: UInt32(geteuid()),
            retransmitCount: 3,
            retransmitIntervalNanoseconds: 5_000_000_000
        ))
        let client = try TestClient()
        let request = try #require(MiniTFTPRequestPacket.parse(
            Data([0, 1]) + Data("undionly.kpxe".utf8) + Data([0])
        ))

        try await server.start()
        let requestTask = Task {
            try await server.serveRequest(
                rrq: request,
                from: MiniTFTPPeerAddress(client.peerAddress)
            )
        }
        do {
            let firstPacket = try client.receive()
            #expect(firstPacket.prefix(4) == Data([0, 3, 0, 1]))

            let clock = ContinuousClock()
            let started = clock.now
            try await server.stop()
            let elapsed = started.duration(to: clock.now)
            let snapshot = await server.transferSupervisorSnapshot()

            #expect(elapsed < .seconds(2))
            #expect(snapshot.activeCount == 0)
            #expect(!snapshot.isAccepting)
            await #expect(throws: CancellationError.self) {
                _ = try await requestTask.value
            }

            try client.sendAcknowledgment(block: 1)
            #expect(client.receiveIfAvailable() == nil)
        } catch {
            try? await server.stop()
            requestTask.cancel()
            _ = try? await requestTask.value
            throw error
        }
    }

    @Test("runner reinstall and clear drain the old transfer generation")
    func runnerReinstallDrainsOldGeneration() async throws {
        let firstBoot = Data(repeating: 0x31, count: 1_500)
        let secondBoot = Data(repeating: 0xE2, count: 1_500)
        let firstFixture = try PayloadFixture(
            bootFile: firstBoot,
            runnerCompatible: true
        )
        let secondFixture = try PayloadFixture(
            bootFile: secondBoot,
            runnerCompatible: true
        )
        defer {
            removePayloadTree(at: firstFixture.root)
            removePayloadTree(at: secondFixture.root)
        }
        try sealPayloadTree(at: firstFixture.root)
        try sealPayloadTree(at: secondFixture.root)

        let ownerUserIdentifier = UInt32(geteuid())
        try #require(ownerUserIdentifier > 0)
        let service = PrivilegedRunnerMiniTFTPService(port: 0)
        do {
            let firstInstall = try await service.install(
                DaemonMiniTFTPPayloadInstall(
                    manifest: firstFixture.manifest,
                    payloadRoot: firstFixture.root
                ),
                ownerUserIdentifier: ownerUserIdentifier
            )
            let oldTransfer = try await receiveFirstPacket(
                path: "undionly.kpxe",
                from: firstInstall.boundPort
            )
            #expect(oldTransfer.packet.prefix(4) == Data([0, 3, 0, 1]))
            #expect(
                Data(oldTransfer.packet.dropFirst(4))
                    == Data(firstBoot.prefix(512))
            )

            let secondInstall = try await service.install(
                DaemonMiniTFTPPayloadInstall(
                    manifest: secondFixture.manifest,
                    payloadRoot: secondFixture.root
                ),
                ownerUserIdentifier: ownerUserIdentifier
            )

            try oldTransfer.client.sendAcknowledgment(block: 1)
            #expect(oldTransfer.client.receiveIfAvailable() == nil)

            let newTransfer = try await receiveFirstPacket(
                path: "undionly.kpxe",
                from: secondInstall.boundPort
            )
            #expect(newTransfer.packet.prefix(4) == Data([0, 3, 0, 1]))
            #expect(
                Data(newTransfer.packet.dropFirst(4))
                    == Data(secondBoot.prefix(512))
            )

            try await service.clear()
            let observation = await service.observation()
            #expect(observation.lifecycle == .stopped)
            #expect(observation.boundPort == nil)
        } catch {
            try? await service.clear()
            throw error
        }
    }

    @Test("the server starts on an ephemeral port and stops cleanly")
    func startStop() async throws {
        let fixture = try PayloadFixture()
        defer { removePayloadTree(at: fixture.root) }
        let server = try makeServer(fixture)
        try await server.start()
        let port = await server.boundPort
        #expect(port != nil && port != 0)
        try await server.stop()
        #expect(await server.boundPort == nil)
    }

    @Test("stopping a server frees its port for an immediate rebind")
    func stopReleasesPortForRebind() async throws {
        let fixture = try PayloadFixture()
        defer { removePayloadTree(at: fixture.root) }
        let first = try makeServer(fixture)
        try await first.start()
        let port = try #require(await first.boundPort)
        try await first.stop()
        // The dispatch loop owns the descriptor close; stop() must wait for
        // it, otherwise an immediate rebind of the same port races a still
        // open socket and fails with bindFailed (the live bindFailed(69)).
        let second = MiniTFTPServer(configuration: .init(
            port: port,
            payloadRoot: fixture.root,
            manifest: fixture.manifest,
            ownerUserIdentifier: UInt32(geteuid())
        ))
        try await second.start()
        #expect(await second.boundPort == port)
        try await second.stop()
    }

    @Test("the dispatch loop serves the exact sealed bytes from loopback")
    func dispatchLoopReceives() async throws {
        let fixture = try PayloadFixture()
        defer { removePayloadTree(at: fixture.root) }
        try sealPayloadTree(at: fixture.root)
        let server = MiniTFTPServer(configuration: .init(
            port: 0,
            payloadRoot: fixture.root,
            manifest: fixture.manifest,
            ownerUserIdentifier: UInt32(geteuid()),
            retransmitCount: 2,
            retransmitIntervalNanoseconds: 300_000_000
        ))
        try await server.start()
        do {
            let port = try #require(await server.boundPort)
            let transfer = try await receiveFirstPacket(
                path: "undionly.kpxe",
                from: port
            )
            var packet = transfer.packet
            var received = Data()
            for _ in 0..<8 {
                try #require(packet.count >= 4)
                try #require(packet[0] == 0 && packet[1] == 3)
                received.append(packet.dropFirst(4))
                let block = (UInt16(packet[2]) << 8) | UInt16(packet[3])
                try transfer.client.sendAcknowledgment(block: block)
                if packet.count < 516 {
                    break
                }
                packet = try transfer.client.receive()
            }
            #expect(received == fixture.payloadBytes["undionly.kpxe"])
            try await server.stop()
        } catch {
            try? await server.stop()
            throw error
        }
    }

    @Test("starting against a tampered payload fails closed")
    func startFailsOnTamperedPayload() async throws {
        let fixture = try PayloadFixture()
        defer { removePayloadTree(at: fixture.root) }
        try Data("tampered".utf8).write(to: fixture.root.appendingPathComponent("undionly.kpxe"))
        let server = try makeServer(fixture)
        await #expect(throws: MiniTFTPPayloadError.self) {
            try await server.start()
        }
    }
}
