import CryptoKit
import Foundation
import NIOCore
import NIOHTTP1
import NIOPosix
import PXECore
import Security

public struct WindowsSMBCredentialHandoff: Codable, Sendable, Equatable {
    public let sessionID: UUID
    public let brokerAddress: PXECore.IPv4Address
    public let brokerPort: UInt16
    public let oneTimeToken: String
    public let tokenFingerprint: String
    public let bootstrapExecutable: Data
    public let bootstrapSHA256: String
    public let protocolVersion: Int

    public init(
        sessionID: UUID,
        brokerAddress: PXECore.IPv4Address,
        brokerPort: UInt16,
        oneTimeToken: String,
        tokenFingerprint: String,
        bootstrapExecutable: Data,
        bootstrapSHA256: String,
        protocolVersion: Int = 1
    ) throws {
        self.sessionID = sessionID
        self.brokerAddress = brokerAddress
        self.brokerPort = brokerPort
        self.oneTimeToken = oneTimeToken
        self.tokenFingerprint = tokenFingerprint
        self.bootstrapExecutable = bootstrapExecutable
        self.bootstrapSHA256 = bootstrapSHA256
        self.protocolVersion = protocolVersion
        try validate()
    }

    public func validate() throws {
        guard sessionID != PXECoreContractIdentifiers.zeroUUID,
              (1024...UInt16.max).contains(brokerPort),
              oneTimeToken.utf8.count == 64,
              oneTimeToken.allSatisfy({ $0.isHexDigit && !$0.isUppercase }),
              tokenFingerprint.utf8.count == 16,
              tokenFingerprint.allSatisfy({ $0.isHexDigit && !$0.isUppercase }),
              bootstrapExecutable.count >= 64 * 1_024,
              bootstrapExecutable.count <= 4 * 1_024 * 1_024,
              bootstrapSHA256.utf8.count == 64,
              bootstrapSHA256.allSatisfy({ $0.isHexDigit && !$0.isUppercase }),
              SHA256.hash(data: bootstrapExecutable).hexString == bootstrapSHA256,
              protocolVersion == 1 else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
    }
}

public protocol WindowsSMBSessionCredentialHandoffProviding: Sendable {
    func createCredentialHandoff(
        for admission: WindowsSMBSessionAdmission
    ) async throws -> WindowsSMBCredentialHandoff
}

public struct WindowsSMBCredentialBrokerConfiguration: Sendable, Equatable {
    public let address: PXECore.IPv4Address
    public let port: UInt16
    public let expectedClientBinding: String
    public let bootstrapExecutable: Data
    public let bootstrapSHA256: String
    public let aclRoot: URL
    public let sourceTraversalRoots: [URL]

    public init(
        address: PXECore.IPv4Address,
        port: UInt16,
        expectedClientBinding: String,
        bootstrapExecutable: Data,
        bootstrapSHA256: String,
        aclRoot: URL,
        sourceTraversalRoots: [URL] = []
    ) throws {
        guard (1024...UInt16.max).contains(port),
              Self.isCanonicalMACBinding(expectedClientBinding),
              aclRoot.isFileURL,
              aclRoot.path.hasPrefix("/private/var/run/PXEase/WindowsSMB/"),
              sourceTraversalRoots.count <= 16,
              sourceTraversalRoots.allSatisfy({
                  $0.isFileURL && $0.path.hasPrefix("/Users/")
              }) else {
            throw ServiceError.invalidConfiguration("The protected Windows SMB handoff configuration is invalid.")
        }
        self.address = address
        self.port = port
        self.expectedClientBinding = expectedClientBinding
        self.bootstrapExecutable = bootstrapExecutable
        self.bootstrapSHA256 = bootstrapSHA256
        self.aclRoot = aclRoot.standardizedFileURL
        self.sourceTraversalRoots = sourceTraversalRoots.map(\.standardizedFileURL)
        let descriptor = try WindowsSMBCredentialHandoff(
            sessionID: UUID(),
            brokerAddress: address,
            brokerPort: port,
            oneTimeToken: String(repeating: "0", count: 64),
            tokenFingerprint: String(repeating: "0", count: 16),
            bootstrapExecutable: bootstrapExecutable,
            bootstrapSHA256: bootstrapSHA256
        )
        try descriptor.validate()
    }

    static func isCanonicalMACBinding(_ value: String) -> Bool {
        value.utf8.count == 12 && value.allSatisfy { $0.isHexDigit && !$0.isUppercase }
    }
}

enum WindowsSMBARPClientBinding {
    static func canonicalBindings(in output: String) -> Set<String> {
        Set(
            output
                .lowercased()
                .split(whereSeparator: { $0.isWhitespace || $0 == "(" || $0 == ")" })
                .compactMap(canonicalBinding(from:))
        )
    }

    private static func canonicalBinding(from token: Substring) -> String? {
        let octets = token.split(separator: ":", omittingEmptySubsequences: false)
        guard octets.count == 6,
              octets.allSatisfy({
                  (1...2).contains($0.utf8.count) && $0.allSatisfy(\.isHexDigit)
              }) else {
            return nil
        }

        let canonical = octets
            .map { $0.utf8.count == 1 ? "0\($0)" : String($0) }
            .joined()
        guard WindowsSMBCredentialBrokerConfiguration.isCanonicalMACBinding(canonical) else {
            return nil
        }
        return canonical
    }
}

actor WindowsSMBCredentialVault {
    struct Record: Sendable {
        let principal: String
        var password: String
        let serverAddress: String
        let shareName: String
        let clientBinding: String
        let expiresAt: Date
        var token: Data?
        var claimedClientPublicKey: Data?
    }

    private var records: [UUID: Record] = [:]

    func insert(_ record: Record, for sessionID: UUID) {
        records[sessionID] = record
    }

    func record(for sessionID: UUID) -> Record? {
        records[sessionID]
    }

    func remove(for sessionID: UUID) -> Record? {
        guard var record = records.removeValue(forKey: sessionID) else { return nil }
        record.password = ""
        if var token = record.token {
            token.resetBytes(in: token.startIndex..<token.endIndex)
        }
        record.token = nil
        return record
    }

    func isEmpty() -> Bool { records.isEmpty }

    func issueToken(for sessionID: UUID) throws -> (token: String, fingerprint: String) {
        guard var record = records[sessionID], record.expiresAt > Date() else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        var bytes = Data(count: 32)
        let result = bytes.withUnsafeMutableBytes { pointer in
            SecRandomCopyBytes(kSecRandomDefault, pointer.count, pointer.baseAddress!)
        }
        guard result == errSecSuccess else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        record.token = bytes
        record.claimedClientPublicKey = nil
        records[sessionID] = record
        let token = bytes.hexString
        let fingerprint = String(SHA256.hash(data: bytes).hexString.prefix(16))
        return (token, fingerprint)
    }

    func expectedClientBinding(for sessionID: UUID) -> String? {
        records[sessionID]?.clientBinding
    }

    func sealCredential(
        sessionID: UUID,
        tokenHex: String,
        clientPublicKey: Data
    ) throws -> Data {
        guard var record = records[sessionID],
              record.expiresAt > Date(),
              let token = record.token,
              tokenHex.utf8.count == 64,
              let receivedToken = Data(strictLowercaseHex: tokenHex),
              Self.constantTimeEqual(token, receivedToken),
              clientPublicKey.count == 32 else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        if let claimed = record.claimedClientPublicKey {
            guard Self.constantTimeEqual(claimed, clientPublicKey) else {
                throw WindowsSMBSessionAdmissionFailure.clientConflict
            }
        } else {
            record.claimedClientPublicKey = clientPublicKey
            records[sessionID] = record
        }

        let clientKey: Curve25519.KeyAgreement.PublicKey
        do {
            clientKey = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: clientPublicKey)
        } catch {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }
        let serverKey = Curve25519.KeyAgreement.PrivateKey()
        let shared = try serverKey.sharedSecretFromKeyAgreement(with: clientKey)
        let associatedData = Self.associatedData(sessionID: sessionID, record: record)
        let symmetricKey = shared.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: token,
            sharedInfo: associatedData,
            outputByteCount: 32
        )
        let plaintext = try Self.credentialPayload(record)
        let nonce = ChaChaPoly.Nonce()
        let sealed = try ChaChaPoly.seal(
            plaintext,
            using: symmetricKey,
            nonce: nonce,
            authenticating: associatedData
        )
        var response = Data([1])
        response.append(serverKey.publicKey.rawRepresentation)
        response.append(nonce.withUnsafeBytes { Data($0) })
        response.append(sealed.ciphertext)
        response.append(sealed.tag)
        record.password = ""
        record.token = nil
        records[sessionID] = record
        return response
    }

    private static func associatedData(sessionID: UUID, record: Record) -> Data {
        Data(
            "PXEase-Windows-SMB-v1\n\(sessionID.uuidString)\n\(record.clientBinding)\n\(record.serverAddress)\n\(record.shareName)".utf8
        )
    }

    private static func credentialPayload(_ record: Record) throws -> Data {
        let unc = "\\\\\(record.serverAddress)\\\(record.shareName)"
        var result = Data([1])
        for value in [record.principal, record.password, unc] {
            let bytes = Data(value.utf8)
            guard !bytes.isEmpty, bytes.count <= Int(UInt16.max) else {
                throw WindowsSMBSessionAdmissionFailure.requirementsRejected
            }
            var length = UInt16(bytes.count).bigEndian
            withUnsafeBytes(of: &length) { result.append(contentsOf: $0) }
            result.append(bytes)
        }
        return result
    }

    private static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        return zip(lhs, rhs).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }
}

final class WindowsSMBCredentialBroker: @unchecked Sendable {
    private let address: String
    private let port: Int
    private let vault: WindowsSMBCredentialVault
    private let runner: any CommandRunning
    private let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
    private let lock = NSLock()
    private var channel: Channel?
    private var stopped = false

    init(
        address: PXECore.IPv4Address,
        port: UInt16,
        vault: WindowsSMBCredentialVault,
        runner: any CommandRunning
    ) {
        self.address = address.rawValue
        self.port = Int(port)
        self.vault = vault
        self.runner = runner
    }

    func start() async throws {
        if lock.withLock({ channel != nil }) { return }
        let bootstrap = ServerBootstrap(group: group)
            .serverChannelOption(ChannelOptions.backlog, value: 8)
            .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .childChannelOption(ChannelOptions.maxMessagesPerRead, value: 4)
            .childChannelInitializer { [vault, runner] channel in
                channel.pipeline.configureHTTPServerPipeline(
                    withPipeliningAssistance: false,
                    withErrorHandling: true
                ).flatMap {
                    channel.pipeline.addHandler(
                        WindowsSMBCredentialBrokerHandler(vault: vault, runner: runner)
                    )
                }
            }
        let bound = try await bootstrap.bind(host: address, port: port).get()
        lock.withLock { channel = bound }
    }

    func stop() async {
        let current = lock.withLock { () -> Channel? in
            guard !stopped else { return nil }
            stopped = true
            defer { channel = nil }
            return channel
        }
        if let current { try? await current.close().get() }
        await withCheckedContinuation { continuation in
            group.shutdownGracefully { _ in continuation.resume() }
        }
    }
}

private final class WindowsSMBCredentialBrokerHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = HTTPServerRequestPart
    typealias OutboundOut = HTTPServerResponsePart

    private let vault: WindowsSMBCredentialVault
    private let runner: any CommandRunning
    private var request: HTTPRequestHead?
    private var body = ByteBuffer()

    init(vault: WindowsSMBCredentialVault, runner: any CommandRunning) {
        self.vault = vault
        self.runner = runner
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        switch unwrapInboundIn(data) {
        case .head(let head):
            guard request == nil,
                  head.method == .POST,
                  head.headers.first(name: "content-length") == "32",
                  head.headers.first(name: "transfer-encoding") == nil else {
                send(status: .badRequest, body: Data(), context: context)
                return
            }
            request = head
        case .body(var buffer):
            guard request != nil, body.readableBytes + buffer.readableBytes <= 32 else {
                send(status: .payloadTooLarge, body: Data(), context: context)
                return
            }
            body.writeBuffer(&buffer)
        case .end:
            guard let request,
                  body.readableBytes == 32,
                  let sessionID = Self.sessionID(from: request.uri),
                  let token = request.headers.first(name: "x-pxease-token"),
                  let publicKeyBytes = body.readBytes(length: 32),
                  let remoteAddress = context.remoteAddress?.ipAddress else {
                send(status: .badRequest, body: Data(), context: context)
                return
            }
            let publicKey = Data(publicKeyBytes)
            let channel = context.channel
            Task { [vault, runner] in
                let response: (HTTPResponseStatus, Data)
                do {
                    guard let binding = await vault.expectedClientBinding(for: sessionID),
                          try await Self.verifyRemoteClient(
                              address: remoteAddress,
                              expectedBinding: binding,
                              runner: runner
                          ) else {
                        throw WindowsSMBSessionAdmissionFailure.clientConflict
                    }
                    response = (
                        .ok,
                        try await vault.sealCredential(
                            sessionID: sessionID,
                            tokenHex: token,
                            clientPublicKey: publicKey
                        )
                    )
                } catch {
                    response = (.forbidden, Data())
                }
                channel.eventLoop.execute {
                    Self.send(status: response.0, body: response.1, channel: channel)
                }
            }
        }
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        context.close(promise: nil)
    }

    private func send(status: HTTPResponseStatus, body: Data, context: ChannelHandlerContext) {
        Self.send(status: status, body: body, channel: context.channel)
    }

    private static func send(status: HTTPResponseStatus, body: Data, channel: Channel) {
        var headers = HTTPHeaders()
        headers.add(name: "content-length", value: "\(body.count)")
        headers.add(name: "content-type", value: "application/octet-stream")
        headers.add(name: "cache-control", value: "no-store")
        headers.add(name: "x-content-type-options", value: "nosniff")
        headers.add(name: "connection", value: "close")
        channel.write(
            HTTPServerResponsePart.head(.init(version: .http1_1, status: status, headers: headers)),
            promise: nil
        )
        if !body.isEmpty {
            var buffer = channel.allocator.buffer(capacity: body.count)
            buffer.writeBytes(body)
            channel.write(HTTPServerResponsePart.body(.byteBuffer(buffer)), promise: nil)
        }
        channel.writeAndFlush(HTTPServerResponsePart.end(nil)).whenComplete { _ in
            channel.close(promise: nil)
        }
    }

    private static func sessionID(from uri: String) -> UUID? {
        let prefix = "/v1/windows-smb-handoff/"
        guard uri.hasPrefix(prefix), !uri.dropFirst(prefix.count).contains("/") else { return nil }
        return UUID(uuidString: String(uri.dropFirst(prefix.count)))
    }

    private static func verifyRemoteClient(
        address: String,
        expectedBinding: String,
        runner: any CommandRunning
    ) async throws -> Bool {
        guard WindowsSMBCredentialBrokerConfiguration.isCanonicalMACBinding(expectedBinding),
              (try? PXECore.IPv4Address(address)) != nil else { return false }
        let result = try await runner.run(
            executable: URL(fileURLWithPath: "/usr/sbin/arp"),
            arguments: ["-n", address],
            timeout: .seconds(5)
        )
        guard result.status == 0 else { return false }
        return WindowsSMBARPClientBinding
            .canonicalBindings(in: result.outputString)
            .contains(expectedBinding)
    }
}

private extension Digest {
    var hexString: String { map { String(format: "%02x", $0) }.joined() }
}

private extension Data {
    var hexString: String { map { String(format: "%02x", $0) }.joined() }

    init?(strictLowercaseHex value: String) {
        guard value.count.isMultiple(of: 2),
              value.allSatisfy({ $0.isHexDigit && !$0.isUppercase }) else { return nil }
        var bytes = [UInt8]()
        bytes.reserveCapacity(value.count / 2)
        var index = value.startIndex
        while index < value.endIndex {
            let next = value.index(index, offsetBy: 2)
            guard let byte = UInt8(value[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        self.init(bytes)
    }
}
