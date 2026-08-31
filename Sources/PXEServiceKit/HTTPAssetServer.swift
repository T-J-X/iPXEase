import Darwin
import Foundation
import NIOCore
import NIOHTTP1
import NIOPosix
import PXECore

public struct HTTPServerConfiguration: Codable, Sendable, Equatable {
    public var host: String
    public var port: Int
    public var contentRoot: URL
    public var maximumConnections: Int
    /// UID that owns immutable boot publications. It is intentionally
    /// independent from the unprivileged UID that reads them over HTTP.
    public var trustedPublisherUserID: UInt32?
    public var lazyPublicationControlSocketURL: URL?

    public init(
        host: String = "0.0.0.0",
        port: Int = 8080,
        contentRoot: URL,
        maximumConnections: Int = 64,
        trustedPublisherUserID: UInt32? = nil,
        lazyPublicationControlSocketURL: URL? = nil
    ) {
        self.host = host
        self.port = port
        self.contentRoot = contentRoot
        self.maximumConnections = maximumConnections
        self.trustedPublisherUserID = trustedPublisherUserID
        self.lazyPublicationControlSocketURL = lazyPublicationControlSocketURL
    }

    public func validated() throws -> Self {
        guard (1...65_535).contains(port) else {
            throw ServiceError.invalidConfiguration("The HTTP port is outside the valid range.")
        }
        guard maximumConnections >= 1 && maximumConnections <= 1_024 else {
            throw ServiceError.invalidConfiguration("The HTTP connection limit must be between 1 and 1024.")
        }
        guard host.unicodeScalars.allSatisfy({ CharacterSet(charactersIn: "0123456789abcdefABCDEF:.").contains($0) }) else {
            throw ServiceError.invalidConfiguration("The HTTP bind host must be a numeric IP address.")
        }
        _ = try SafeAssetResolver(root: contentRoot)
        let store = try BootPublicationStore(
            libraryRoot: contentRoot,
            trustedOwnerUserID: trustedPublisherUserID.map { uid_t($0) }
        )
        if let lazyPublicationControlSocketURL {
            _ = try LazyPublicationControlClient(socketURL: lazyPublicationControlSocketURL)
        }
        var validated = self
        validated.trustedPublisherUserID = UInt32(store.trustedOwnerUserID)
        return validated
    }
}

public struct HTTPByteRange: Sendable, Equatable {
    public let start: Int64
    public let end: Int64

    public init(start: Int64, end: Int64) {
        self.start = start
        self.end = end
    }

    public var length: Int64 { end - start + 1 }
}

public enum HTTPRangeParseResult: Sendable, Equatable {
    case none
    case satisfiable(HTTPByteRange)
    case unsatisfiable
}

public struct HTTPRangeParser: Sendable {
    public init() {}

    public func parse(_ header: String?, resourceSize: Int64) -> HTTPRangeParseResult {
        guard let header else { return .none }
        guard resourceSize >= 0, header.hasPrefix("bytes=") else { return .unsatisfiable }
        let specification = header.dropFirst("bytes=".count)
        guard !specification.contains(","), let dash = specification.firstIndex(of: "-") else {
            return .unsatisfiable
        }
        let startText = specification[..<dash].trimmingCharacters(in: .whitespaces)
        let endText = specification[specification.index(after: dash)...].trimmingCharacters(in: .whitespaces)
        if startText.isEmpty {
            guard let suffixLength = Int64(endText), suffixLength > 0, resourceSize > 0 else {
                return .unsatisfiable
            }
            let length = min(suffixLength, resourceSize)
            return .satisfiable(HTTPByteRange(start: resourceSize - length, end: resourceSize - 1))
        }
        guard let start = Int64(startText), start >= 0, start < resourceSize else {
            return .unsatisfiable
        }
        if endText.isEmpty {
            return .satisfiable(HTTPByteRange(start: start, end: resourceSize - 1))
        }
        guard let requestedEnd = Int64(endText), requestedEnd >= start else { return .unsatisfiable }
        return .satisfiable(HTTPByteRange(start: start, end: min(requestedEnd, resourceSize - 1)))
    }
}

public struct HTTPAssetRouter: Sendable {
    public enum Route: Sendable, Equatable {
        case health
        case file(URL)
    }

    private let publicationStore: BootPublicationStore
    private let verificationCache = BootPublicationVerificationCache()
    private let contentRoot: URL
    private let lazyPublicationControlClient: LazyPublicationControlClient?

    var manifestValidationCount: Int { verificationCache.manifestValidationCount }

    public init(
        contentRoot: URL,
        trustedPublisherUserID: UInt32? = nil,
        lazyPublicationControlSocketURL: URL? = nil
    ) throws {
        self.contentRoot = contentRoot
        // Retain the existing root validation at this public boundary. Route
        // resolution itself is constrained by the active generation manifest.
        _ = try SafeAssetResolver(root: contentRoot)
        let store = try BootPublicationStore(
            libraryRoot: contentRoot,
            trustedOwnerUserID: trustedPublisherUserID.map { uid_t($0) }
        )
        publicationStore = store
        lazyPublicationControlClient = try lazyPublicationControlSocketURL.map {
            try LazyPublicationControlClient(socketURL: $0)
        }
        // Production constructs the router before binding NIO event loops, so
        // validate/decode the current immutable manifest here instead of on the
        // first client GET. A later Active switch invalidates by generation ID.
        try store.prewarmActiveSnapshot(verificationCache: verificationCache)
    }

    public func route(uri: String) throws -> Route {
        switch try parsedTarget(uri: uri) {
        case .health:
            return .health
        case .manifestRoute(let route, _):
            return .file(try publicationStore.resolveActiveRoute(route))
        case .catalogueSelection(let token, _):
            let selection = try publicationStore.activeCatalogueSelection(
                token: token,
                verificationCache: verificationCache
            )
            guard let selectionPath = selection.entry.selectionPath else {
                throw ServiceError.unsafePath(
                    "The catalogue entry has no selection route."
                )
            }
            return .file(try publicationStore.resolveActiveRoute("/\(selectionPath.rawValue)"))
        case .generationRoute(let generationID, let route, _):
            let opened = try publicationStore.openOnDemandRoute(
                generationID: generationID,
                route: route,
                verificationCache: verificationCache
            )
            return .file(opened.url)
        case .unattendedRoute(let route, _):
            if let active = try? publicationStore.resolveActiveRoute("/unattended/\(route)") {
                return .file(active)
            }
            return .file(contentRoot.appendingPathComponent("Unattended").appendingPathComponent(route))
        }
    }

    enum OpenRoute {
        case health
        case file(BootPublicationOpenFile, HTTPTransferResource)
        case catalogueSelection(BootCatalogueSelectionRoute, HTTPTransferResource)
    }

    func openRoute(uri: String) throws -> OpenRoute {
        switch try parsedTarget(uri: uri) {
        case .health:
            return .health
        case .manifestRoute(let route, let resource):
            return .file(
                try publicationStore.openActiveRoute(route, verificationCache: verificationCache),
                resource
            )
        case .catalogueSelection(let token, let resource):
            return .catalogueSelection(
                try publicationStore.activeCatalogueSelection(
                    token: token,
                    verificationCache: verificationCache
                ),
                resource
            )
        case .generationRoute(let generationID, let route, let resource):
            return .file(
                try publicationStore.openOnDemandRoute(
                    generationID: generationID,
                    route: route,
                    verificationCache: verificationCache
                ),
                resource
            )
        case .unattendedRoute(let relativePath, let resource):
            if let active = try? publicationStore.openActiveRoute(
                "/unattended/\(relativePath)",
                verificationCache: verificationCache
            ) {
                return .file(active, resource)
            }
            let url = contentRoot.appendingPathComponent("Unattended").appendingPathComponent(relativePath)
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let fileSize = attributes[.size] as? NSNumber else {
                throw ServiceError.unsafePath("Unattended payload not found.")
            }
            let descriptor = open(url.path, O_RDONLY)
            guard descriptor >= 0 else {
                throw ServiceError.unsafePath("Unattended payload not readable.")
            }
            return .file(
                BootPublicationOpenFile(url: url, byteCount: fileSize.int64Value, descriptor: descriptor),
                resource
            )
        }
    }

    private enum ParsedTarget {
        case health
        case manifestRoute(String, HTTPTransferResource)
        case unattendedRoute(String, HTTPTransferResource)
        case catalogueSelection(String, HTTPTransferResource)
        case generationRoute(UUID, String, HTTPTransferResource)
    }

    private func parsedTarget(uri: String) throws -> ParsedTarget {
        guard uri.utf8.count <= 4_096 else { throw ServiceError.unsafePath("Request URI is too long.") }
        let rawPath = String(uri.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)[0])
        guard rawPath.hasPrefix("/"),
              !containsEncodedPathSeparator(rawPath),
              let decoded = rawPath.removingPercentEncoding else {
            throw ServiceError.unsafePath("Malformed request path.")
        }
        if decoded == "/healthz" { return .health }

        if decoded == "/boot/menu.ipxe" {
            return .manifestRoute("/boot/menu.ipxe", .init(kind: .menu))
        }
        if decoded.hasPrefix("/boot/catalogue/select/"), decoded.hasSuffix(".ipxe") {
            let token = String(decoded
                .dropFirst("/boot/catalogue/select/".count)
                .dropLast(".ipxe".count))
            guard token.count == 64,
                  token.allSatisfy({
                      ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "f")
                  }) else {
                throw ServiceError.unsafePath("Invalid catalogue selection capability.")
            }
            return .catalogueSelection(
                token,
                .init(kind: .imageScript)
            )
        }
        if decoded.hasPrefix("/generation/") {
            let remainder = String(decoded.dropFirst("/generation/".count))
            let parts = remainder.split(separator: "/", maxSplits: 1).map(String.init)
            guard parts.count == 2,
                  let generationID = UUID(uuidString: parts[0]),
                  parts[0] == generationID.uuidString.lowercased() else {
                throw ServiceError.unsafePath("Invalid on-demand generation identity.")
            }
            let inner = "/\(parts[1])"
            let resource: HTTPTransferResource
            if inner.hasPrefix("/boot/profile/"), inner.hasSuffix(".ipxe") {
                resource = .init(kind: .imageScript)
            } else if inner.hasPrefix("/assets/") {
                resource = .init(kind: .asset)
            } else if inner.hasPrefix("/unattended/") {
                resource = .init(kind: .unattended)
            } else {
                throw ServiceError.unsafePath("Invalid on-demand generation route.")
            }
            return .generationRoute(generationID, inner, resource)
        }
        if decoded.hasPrefix("/boot/image/"), decoded.hasSuffix(".ipxe") {
            let filename = String(decoded.dropFirst("/boot/image/".count))
            let identifier = String(filename.dropLast(".ipxe".count))
            guard let imageID = UUID(uuidString: identifier) else {
                throw ServiceError.unsafePath("Invalid image identifier.")
            }
            return .manifestRoute(
                "/boot/image/\(imageID.uuidString).ipxe",
                .init(kind: .imageScript, imageID: imageID)
            )
        }
        if decoded.hasPrefix("/boot/profile/"), decoded.hasSuffix(".ipxe") {
            let filename = String(decoded.dropFirst("/boot/profile/".count))
            let identifier = String(filename.dropLast(".ipxe".count))
            guard let profileID = UUID(uuidString: identifier) else {
                throw ServiceError.unsafePath("Invalid boot profile identifier.")
            }
            return .manifestRoute(
                "/boot/profile/\(profileID.uuidString).ipxe",
                .init(kind: .imageScript, profileID: profileID)
            )
        }
        if decoded.hasPrefix("/assets/") {
            let remainder = String(decoded.dropFirst("/assets/".count))
            let parts = remainder.split(separator: "/", maxSplits: 1).map(String.init)
            guard parts.count == 2, let imageID = UUID(uuidString: parts[0]) else {
                throw ServiceError.unsafePath("Invalid asset identifier.")
            }
            let assetPath = try PXECore.ManagedRelativePath(parts[1])
            return .manifestRoute(
                "/assets/\(imageID.uuidString)/\(assetPath.rawValue)",
                .init(kind: .asset, imageID: imageID)
            )
        }
        if decoded.hasPrefix("/unattended/") {
            let remainder = String(decoded.dropFirst("/unattended/".count))
            let parts = remainder.split(separator: "/", maxSplits: 1).map(String.init)
            guard parts.count == 2, let sessionID = UUID(uuidString: parts[0]) else {
                throw ServiceError.unsafePath("Invalid unattended session identifier.")
            }
            let filename = parts[1]
            guard filename == "user-data" || filename == "meta-data" else {
                throw ServiceError.unsafePath("Invalid unattended payload filename.")
            }
            return .unattendedRoute(
                "\(sessionID.uuidString)/\(filename)",
                .init(kind: .unattended)
            )
        }
        throw ServiceError.unsafePath("Unknown endpoint.")
    }

    private func containsEncodedPathSeparator(_ path: String) -> Bool {
        var candidate = path
        for _ in 0..<3 {
            let lower = candidate.lowercased()
            if lower.contains("%2f") || lower.contains("%5c") { return true }
            guard let decoded = candidate.removingPercentEncoding else { return true }
            if decoded == candidate { break }
            candidate = decoded
        }
        return false
    }

    func renderCatalogueSelection(
        _ selection: BootCatalogueSelectionRoute,
        clientAddress: String
    ) throws -> String {
        let outcome: PXECore.BootCatalogueSelectionOutcome
        if let lazyPublicationControlClient {
            let response = try lazyPublicationControlClient.request(
                try LazyPublicationControlRequest(
                    catalogueGenerationID: selection.generationID,
                    capabilityToken: selection.token,
                    clientAddress: clientAddress
                )
            )
            outcome = response.outcome
        } else {
            outcome = .unavailable(
                reason: "The verified on-demand preparation service is unavailable."
            )
        }
        return try PXECore.BootCatalogueIPXERenderer.renderSelection(
            endpoint: selection.endpoint,
            entry: selection.entry,
            outcome: outcome
        )
    }
}

public final class PXEHTTPServer: @unchecked Sendable {
    private let configuration: HTTPServerConfiguration
    private let group: MultiThreadedEventLoopGroup
    private let quota: HTTPConnectionQuota
    private let telemetry: HTTPTransferTelemetryCounter
    private var channel: Channel?
    private let lock = NSLock()

    public init(
        configuration: HTTPServerConfiguration,
        telemetrySink: (@Sendable (HTTPTransferTelemetryRecord) -> Void)? = nil
    ) throws {
        self.configuration = try configuration.validated()
        self.group = MultiThreadedEventLoopGroup(numberOfThreads: max(1, min(4, System.coreCount)))
        self.quota = HTTPConnectionQuota(limit: configuration.maximumConnections)
        self.telemetry = HTTPTransferTelemetryCounter(sink: telemetrySink)
    }

    public func start() async throws {
        let router = try HTTPAssetRouter(
            contentRoot: configuration.contentRoot,
            trustedPublisherUserID: configuration.trustedPublisherUserID,
            lazyPublicationControlSocketURL: configuration.lazyPublicationControlSocketURL
        )
        let bootstrap = ServerBootstrap(group: group)
            .serverChannelOption(ChannelOptions.backlog, value: 128)
            .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .childChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .childChannelOption(ChannelOptions.maxMessagesPerRead, value: 16)
            .childChannelInitializer { [quota, telemetry] channel in
                guard let quotaToken = quota.acquire() else { return channel.close() }
                return channel.pipeline.configureHTTPServerPipeline(
                    withPipeliningAssistance: true,
                    withErrorHandling: true
                ).flatMap {
                    channel.pipeline.addHandler(HTTPConnectionQuotaHandler(token: quotaToken))
                }.flatMap {
                    // A slow client draining the kernel socket buffer keeps
                    // the channel non-writable for longer than any fixed stall
                    // window while a large body is still progressing, so a
                    // write-stall close would truncate legitimate transfers
                    // (a 6.6 GB live-root download died at the final
                    // gigabytes with "connection closed prematurely"). The
                    // idle handler bounds genuinely dead connections instead.
                    channel.pipeline.addHandler(HTTPConnectionIdleHandler(timeout: .seconds(30)))
                }.flatMap {
                    channel.pipeline.addHandler(HTTPAssetRequestHandler(router: router, telemetry: telemetry))
                }.flatMapError { error in
                    quotaToken.release()
                    return channel.eventLoop.makeFailedFuture(error)
                }
            }
        let bound = try await bootstrap.bind(host: configuration.host, port: configuration.port).get()
        lock.withLock { channel = bound }
    }

    public func waitUntilClosed() async throws {
        let current = lock.withLock { channel }
        try await current?.closeFuture.get()
    }

    public func stop() async throws {
        let current = lock.withLock { () -> Channel? in
            defer { channel = nil }
            return channel
        }
        if let current { try await current.close().get() }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            group.shutdownGracefully { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume() }
            }
        }
    }
}

private final class HTTPConnectionQuota: @unchecked Sendable {
    private let lock = NSLock()
    private let limit: Int
    private var current = 0

    init(limit: Int) { self.limit = limit }

    func acquire() -> HTTPConnectionQuotaToken? {
        lock.withLock {
            guard current < limit else { return nil }
            current += 1
            return HTTPConnectionQuotaToken(quota: self)
        }
    }

    fileprivate func release() {
        lock.withLock { current = max(0, current - 1) }
    }
}

private final class HTTPConnectionQuotaToken: @unchecked Sendable {
    private let lock = NSLock()
    private let quota: HTTPConnectionQuota
    private var released = false

    init(quota: HTTPConnectionQuota) { self.quota = quota }

    func release() {
        let shouldRelease = lock.withLock { () -> Bool in
            guard !released else { return false }
            released = true
            return true
        }
        if shouldRelease { quota.release() }
    }
}

private final class HTTPConnectionQuotaHandler: ChannelInboundHandler, RemovableChannelHandler, @unchecked Sendable {
    typealias InboundIn = ByteBuffer
    private let token: HTTPConnectionQuotaToken

    init(token: HTTPConnectionQuotaToken) { self.token = token }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        context.fireChannelRead(data)
    }

    func handlerRemoved(context: ChannelHandlerContext) { token.release() }
    func channelInactive(context: ChannelHandlerContext) {
        token.release()
        context.fireChannelInactive()
    }
}

final class HTTPConnectionIdleHandler: ChannelDuplexHandler, RemovableChannelHandler, @unchecked Sendable {
    typealias InboundIn = HTTPServerRequestPart
    typealias InboundOut = HTTPServerRequestPart
    typealias OutboundIn = HTTPServerResponsePart
    typealias OutboundOut = HTTPServerResponsePart

    private let timeout: TimeAmount
    private var scheduledClose: Scheduled<Void>?
    private var isActive = false
    private var responsesInFlight = 0

    init(timeout: TimeAmount) { self.timeout = timeout }

    func handlerAdded(context: ChannelHandlerContext) {
        isActive = true
        scheduleClose(context: context)
    }
    func handlerRemoved(context: ChannelHandlerContext) {
        isActive = false
        responsesInFlight = 0
        scheduledClose?.cancel()
    }
    func channelInactive(context: ChannelHandlerContext) {
        isActive = false
        responsesInFlight = 0
        scheduledClose?.cancel()
        context.fireChannelInactive()
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        // Each request fragment earns a fresh bounded read window, preventing slow clients from
        // occupying the connection quota forever without interrupting an active file response.
        if responsesInFlight == 0 {
            scheduleClose(context: context)
        }
        context.fireChannelRead(data)
    }

    func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        let part = unwrapOutboundIn(data)
        switch part {
        case .head:
            // The response is now in flight: the request-phase read window no
            // longer applies. A long body must never be closed by it (a
            // 6.6 GB live-root transfer takes longer than the window and was
            // being truncated when the request .end re-armed that window).
            responsesInFlight += 1
            scheduledClose?.cancel()
        case .body:
            break
        case .end:
            scheduledClose?.cancel()
            let completionPromise = promise ?? context.eventLoop.makePromise(of: Void.self)
            let channel = context.channel
            let timeout = self.timeout
            completionPromise.futureResult.whenComplete { [weak self] _ in
                guard let self, self.isActive else { return }
                self.responsesInFlight = max(0, self.responsesInFlight - 1)
                guard self.responsesInFlight == 0 else { return }
                self.scheduledClose = channel.eventLoop.scheduleTask(in: timeout) {
                    channel.close(promise: nil)
                }
            }
            context.write(data, promise: completionPromise)
            return
        }
        context.write(data, promise: promise)
    }

    private func scheduleClose(context: ChannelHandlerContext) {
        scheduledClose?.cancel()
        let channel = context.channel
        scheduledClose = context.eventLoop.scheduleTask(in: timeout) {
            channel.close(promise: nil)
        }
    }
}

private final class HTTPTransferTelemetryCounter: @unchecked Sendable {
    private let lock = NSLock()
    private let sink: (@Sendable (HTTPTransferTelemetryRecord) -> Void)?
    private var activeTransferCount = 0

    init(sink: (@Sendable (HTTPTransferTelemetryRecord) -> Void)?) {
        self.sink = sink
    }

    func begin(remoteAddress: String?, resource: HTTPTransferResource) -> HTTPTransferTelemetryToken? {
        guard let sink else { return nil }
        let active = lock.withLock { () -> Int in
            activeTransferCount += 1
            return activeTransferCount
        }
        let startedAt = DispatchTime.now().uptimeNanoseconds
        sink(HTTPTransferTelemetryRecord(
            phase: .started,
            remoteAddress: remoteAddress,
            resource: resource,
            activeTransferCount: active
        ))
        return HTTPTransferTelemetryToken(
            counter: self,
            sink: sink,
            remoteAddress: remoteAddress,
            resource: resource,
            startedAt: startedAt
        )
    }

    fileprivate func finish(
        sink: @Sendable (HTTPTransferTelemetryRecord) -> Void,
        remoteAddress: String?,
        resource: HTTPTransferResource,
        startedAt: UInt64,
        succeeded: Bool,
        bytesTransferred: Int64
    ) {
        let active = lock.withLock { () -> Int in
            activeTransferCount = max(0, activeTransferCount - 1)
            return activeTransferCount
        }
        let completedAt = DispatchTime.now().uptimeNanoseconds
        let elapsed = max(completedAt >= startedAt ? completedAt - startedAt : 0, 1)
        sink(HTTPTransferTelemetryRecord(
            phase: succeeded ? .completed : .failed,
            remoteAddress: remoteAddress,
            resource: resource,
            bytesTransferred: succeeded ? max(bytesTransferred, 0) : 0,
            elapsedNanoseconds: elapsed,
            activeTransferCount: active
        ))
    }
}

private final class HTTPTransferTelemetryToken: @unchecked Sendable {
    private let lock = NSLock()
    private let counter: HTTPTransferTelemetryCounter
    private let sink: @Sendable (HTTPTransferTelemetryRecord) -> Void
    private let remoteAddress: String?
    private let resource: HTTPTransferResource
    private let startedAt: UInt64
    private var isFinished = false

    init(
        counter: HTTPTransferTelemetryCounter,
        sink: @escaping @Sendable (HTTPTransferTelemetryRecord) -> Void,
        remoteAddress: String?,
        resource: HTTPTransferResource,
        startedAt: UInt64
    ) {
        self.counter = counter
        self.sink = sink
        self.remoteAddress = remoteAddress
        self.resource = resource
        self.startedAt = startedAt
    }

    func finish(succeeded: Bool, bytesTransferred: Int64) {
        let shouldFinish = lock.withLock { () -> Bool in
            guard !isFinished else { return false }
            isFinished = true
            return true
        }
        guard shouldFinish else { return }
        counter.finish(
            sink: sink,
            remoteAddress: remoteAddress,
            resource: resource,
            startedAt: startedAt,
            succeeded: succeeded,
            bytesTransferred: bytesTransferred
        )
    }
}

private final class HTTPAssetRequestHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = HTTPServerRequestPart
    typealias OutboundOut = HTTPServerResponsePart

    // File bodies stream through descriptor-anchored pread(2) calls instead of
    // FileRegion: the sandboxed in-process lane denies sendfile(2), so a
    // file-region response stalls forever after its head (200 + content-length,
    // zero body bytes). Keep the descriptor opened and validated by the
    // publication store; reopening its URL through NIOFileSystem would restore
    // a path-based TOCTOU window. Blocking reads run on NIO's managed singleton
    // pool and never block the event loop. This also avoids the legacy
    // NIOFileHandle and NonBlockingFileIO APIs.
    private static let streamingThreadPool = NIOThreadPool.singleton
    private static let streamingChunkBytes = 1 << 20

    private let router: HTTPAssetRouter
    private let telemetry: HTTPTransferTelemetryCounter
    private let rangeParser = HTTPRangeParser()
    private let maximumRequestsPerConnection = 32
    private var requestIsOpen = false
    private var responseIsInFlight = false
    private var requestCount = 0

    init(router: HTTPAssetRouter, telemetry: HTTPTransferTelemetryCounter) {
        self.router = router
        self.telemetry = telemetry
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        switch unwrapInboundIn(data) {
        case .head(let request):
            guard !requestIsOpen, !responseIsInFlight else {
                context.close(promise: nil)
                return
            }
            requestIsOpen = true
            responseIsInFlight = true
            guard requestCount < maximumRequestsPerConnection else {
                sendText(status: .tooManyRequests, text: "Request limit reached\n", keepAlive: false, context: context)
                return
            }
            requestCount += 1
            guard request.headers.first(name: "content-length") == nil,
                  request.headers.first(name: "transfer-encoding") == nil else {
                sendText(status: .badRequest, text: "Request bodies are not accepted\n", keepAlive: false, context: context)
                return
            }
            handle(request, allowKeepAlive: requestCount < maximumRequestsPerConnection, context: context)
        case .body:
            // GET/HEAD bodies are never useful to this read-only server. Closing
            // also prevents a trickled body from refreshing the idle timer.
            context.close(promise: nil)
        case .end:
            requestIsOpen = false
        }
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        context.close(promise: nil)
    }

    private func handle(_ request: HTTPRequestHead, allowKeepAlive: Bool, context: ChannelHandlerContext) {
        let keepAlive = request.isKeepAlive && allowKeepAlive
        guard request.method == .GET || request.method == .HEAD else {
            sendText(status: .methodNotAllowed, text: "Method not allowed\n", keepAlive: keepAlive, extraHeaders: [("allow", "GET, HEAD")], context: context)
            return
        }
        do {
            switch try router.openRoute(uri: request.uri) {
            case .health:
                sendText(
                    status: .ok,
                    text: "{\"status\":\"ok\"}\n",
                    contentType: "application/json; charset=utf-8",
                    includeBody: request.method == .GET,
                    keepAlive: keepAlive,
                    context: context
                )
            case .file(let file, let resource):
                try sendFile(
                    file: file,
                    resource: resource,
                    request: request,
                    keepAlive: keepAlive,
                    context: context
                )
            case .catalogueSelection(let selection, _):
                guard request.method == .GET else {
                    sendText(
                        status: .methodNotAllowed,
                        text: "Catalogue preparation requires GET\n",
                        keepAlive: keepAlive,
                        extraHeaders: [("allow", "GET")],
                        context: context
                    )
                    return
                }
                guard let clientAddress = context.remoteAddress?.ipAddress,
                      (try? PXECore.IPv4Address(clientAddress)) != nil else {
                    sendText(
                        status: .forbidden,
                        text: "An authoritative IPv4 client session is required\n",
                        keepAlive: keepAlive,
                        context: context
                    )
                    return
                }
                renderCatalogueSelection(
                    selection,
                    clientAddress: clientAddress,
                    keepAlive: keepAlive,
                    context: context
                )
            }
        } catch {
            sendText(status: .notFound, text: "Not found\n", includeBody: request.method == .GET, keepAlive: keepAlive, context: context)
        }
    }

    private func renderCatalogueSelection(
        _ selection: BootCatalogueSelectionRoute,
        clientAddress: String,
        keepAlive: Bool,
        context: ChannelHandlerContext
    ) {
        let boundContext = NIOLoopBound(context, eventLoop: context.eventLoop)
        Self.streamingThreadPool.runIfActive(eventLoop: context.eventLoop) { [router] in
            try router.renderCatalogueSelection(
                selection,
                clientAddress: clientAddress
            )
        }.whenComplete { [weak self] result in
            guard let self else { return }
            let context = boundContext.value
            switch result {
            case .success(let script):
                sendText(
                    status: .ok,
                    text: script,
                    includeBody: true,
                    keepAlive: keepAlive,
                    context: context
                )
            case .failure:
                sendText(
                    status: .serviceUnavailable,
                    text: "Lazy publication is unavailable\n",
                    includeBody: true,
                    keepAlive: keepAlive,
                    context: context
                )
            }
        }
    }

    private func sendFile(
        file: BootPublicationOpenFile,
        resource: HTTPTransferResource,
        request: HTTPRequestHead,
        keepAlive: Bool,
        context: ChannelHandlerContext
    ) throws {
        let size = file.byteCount
        let parsedRange = rangeParser.parse(request.headers.first(name: "range"), resourceSize: size)
        if parsedRange == .unsatisfiable {
            sendText(
                status: .rangeNotSatisfiable,
                text: "Range not satisfiable\n",
                includeBody: request.method == .GET,
                keepAlive: keepAlive,
                extraHeaders: [("content-range", "bytes */\(size)")],
                context: context
            )
            return
        }
        let byteRange: HTTPByteRange?
        if case .satisfiable(let range) = parsedRange { byteRange = range } else { byteRange = nil }
        let responseSize = byteRange?.length ?? size
        var headers = HTTPHeaders()
        headers.add(name: "content-length", value: "\(responseSize)")
        headers.add(name: "content-type", value: contentType(for: file.url.pathExtension))
        headers.add(name: "accept-ranges", value: "bytes")
        headers.add(name: "x-content-type-options", value: "nosniff")
        headers.add(
            name: "cache-control",
            value: file.url.pathExtension == "ipxe" ? "no-store" : "public, max-age=3600"
        )
        if let byteRange { headers.add(name: "content-range", value: "bytes \(byteRange.start)-\(byteRange.end)/\(size)") }
        if keepAlive { headers.add(name: "connection", value: "keep-alive") }
        else { headers.add(name: "connection", value: "close") }

        let status: HTTPResponseStatus = byteRange == nil ? .ok : .partialContent
        let telemetryToken = request.method == .GET
            ? telemetry.begin(remoteAddress: context.remoteAddress?.ipAddress, resource: resource)
            : nil
        let fileDescriptor: Int32?
        if request.method == .GET, responseSize > 0 {
            fileDescriptor = try file.takeDescriptorOwnership()
        } else {
            fileDescriptor = nil
        }
        context.write(wrapOutboundOut(.head(HTTPResponseHead(version: request.version, status: status, headers: headers))), promise: nil)
        guard let fileDescriptor else {
            finish(
                keepAlive: keepAlive,
                fileDescriptor: nil,
                telemetryToken: telemetryToken,
                bytesTransferred: request.method == .GET ? responseSize : 0,
                context: context
            )
            return
        }
        let start = Int64(byteRange?.start ?? 0)
        let end = Int64((byteRange?.end ?? (size - 1)) + 1)
        streamFile(
            fileDescriptor: fileDescriptor,
            from: start,
            to: end,
            keepAlive: keepAlive,
            telemetryToken: telemetryToken,
            context: context
        )
    }

    private func streamFile(
        fileDescriptor: Int32,
        from start: Int64,
        to end: Int64,
        keepAlive: Bool,
        telemetryToken: HTTPTransferTelemetryToken?,
        context: ChannelHandlerContext
    ) {
        let boundContext = NIOLoopBound(context, eventLoop: context.eventLoop)
        streamFileChunk(
            fileDescriptor: fileDescriptor,
            start: start,
            end: end,
            offset: start,
            keepAlive: keepAlive,
            telemetryToken: telemetryToken,
            context: boundContext
        )
    }

    /// Thread-pool completion closures are `@Sendable` in the current NIO
    /// surface. Preserve the handler's event-loop confinement explicitly
    /// instead of capturing a non-Sendable `ChannelHandlerContext` or a local
    /// recursive function across those closures.
    private func streamFileChunk(
        fileDescriptor: Int32,
        start: Int64,
        end: Int64,
        offset: Int64,
        keepAlive: Bool,
        telemetryToken: HTTPTransferTelemetryToken?,
        context: NIOLoopBound<ChannelHandlerContext>
    ) {
        let channelContext = context.value
        let remaining = end - offset
        guard remaining > 0 else {
            finish(
                keepAlive: keepAlive,
                fileDescriptor: fileDescriptor,
                telemetryToken: telemetryToken,
                bytesTransferred: end - start,
                context: channelContext
            )
            return
        }
        let byteCount = Int(min(Int64(Self.streamingChunkBytes), remaining))
        let allocator = channelContext.channel.allocator
        Self.streamingThreadPool.runIfActive(eventLoop: channelContext.eventLoop) {
            try Self.readDescriptor(
                fileDescriptor,
                fromOffset: offset,
                byteCount: byteCount,
                allocator: allocator
            )
        }.whenComplete { [self] result in
            let channelContext = context.value
            switch result {
            case .success(let buffer):
                guard buffer.readableBytes > 0 else {
                    // The immutable publication advertised bytes through
                    // `end`; an early EOF is an integrity failure, not a
                    // successful short response with a false Content-Length.
                    Darwin.close(fileDescriptor)
                    telemetryToken?.finish(succeeded: false, bytesTransferred: offset - start)
                    channelContext.close(promise: nil)
                    return
                }
                let advanced = Int64(buffer.readableBytes)
                channelContext.writeAndFlush(
                    wrapOutboundOut(.body(.byteBuffer(buffer)))
                ).whenComplete { [self] writeResult in
                    let channelContext = context.value
                    switch writeResult {
                    case .success:
                        streamFileChunk(
                            fileDescriptor: fileDescriptor,
                            start: start,
                            end: end,
                            offset: offset + advanced,
                            keepAlive: keepAlive,
                            telemetryToken: telemetryToken,
                            context: context
                        )
                    case .failure:
                        Darwin.close(fileDescriptor)
                        telemetryToken?.finish(succeeded: false, bytesTransferred: offset - start)
                        channelContext.close(promise: nil)
                    }
                }
            case .failure:
                Darwin.close(fileDescriptor)
                telemetryToken?.finish(succeeded: false, bytesTransferred: offset - start)
                channelContext.close(promise: nil)
            }
        }
    }

    private static func readDescriptor(
        _ descriptor: Int32,
        fromOffset offset: Int64,
        byteCount: Int,
        allocator: ByteBufferAllocator
    ) throws -> ByteBuffer {
        var buffer = allocator.buffer(capacity: byteCount)
        var bytesRead = 0
        while bytesRead < byteCount {
            let requested = byteCount - bytesRead
            let count = try buffer.writeWithUnsafeMutableBytes(
                minimumWritableBytes: requested
            ) { bytes throws(IOError) -> Int in
                while true {
                    let result = Darwin.pread(
                        descriptor,
                        bytes.baseAddress,
                        requested,
                        off_t(offset + Int64(bytesRead))
                    )
                    if result >= 0 { return result }
                    let code = errno
                    if code == EINTR { continue }
                    throw IOError(errnoCode: code, reason: "pread failed for a sealed boot asset")
                }
            }
            if count == 0 { break }
            bytesRead += count
        }
        return buffer
    }

    private func finish(
        keepAlive: Bool,
        fileDescriptor: Int32?,
        telemetryToken: HTTPTransferTelemetryToken? = nil,
        bytesTransferred: Int64 = 0,
        context: ChannelHandlerContext
    ) {
        let channel = context.channel
        context.writeAndFlush(wrapOutboundOut(.end(nil))).whenComplete { [weak self] result in
            self?.responseIsInFlight = false
            let succeeded: Bool
            switch result {
            case .success: succeeded = true
            case .failure: succeeded = false
            }
            telemetryToken?.finish(
                succeeded: succeeded,
                bytesTransferred: bytesTransferred
            )
            if let fileDescriptor { Darwin.close(fileDescriptor) }
            if !keepAlive { channel.close(promise: nil) }
        }
    }

    private func sendText(
        status: HTTPResponseStatus,
        text: String,
        contentType: String = "text/plain; charset=utf-8",
        includeBody: Bool = true,
        keepAlive: Bool,
        extraHeaders: [(String, String)] = [],
        context: ChannelHandlerContext
    ) {
        var body = context.channel.allocator.buffer(capacity: text.utf8.count)
        body.writeString(text)
        var headers = HTTPHeaders()
        headers.add(name: "content-length", value: "\(body.readableBytes)")
        headers.add(name: "content-type", value: contentType)
        headers.add(name: "cache-control", value: "no-store")
        headers.add(name: "x-content-type-options", value: "nosniff")
        headers.add(name: "connection", value: keepAlive ? "keep-alive" : "close")
        for (name, value) in extraHeaders { headers.add(name: name, value: value) }
        context.write(wrapOutboundOut(.head(HTTPResponseHead(version: .http1_1, status: status, headers: headers))), promise: nil)
        if includeBody { context.write(wrapOutboundOut(.body(.byteBuffer(body))), promise: nil) }
        finish(keepAlive: keepAlive, fileDescriptor: nil, context: context)
    }

    private func contentType(for pathExtension: String) -> String {
        switch pathExtension.lowercased() {
        case "ipxe": "text/plain; charset=utf-8"
        case "efi": "application/vnd.microsoft.portable-executable"
        case "wim", "sdi", "iso": "application/octet-stream"
        case "gz": "application/gzip"
        default: "application/octet-stream"
        }
    }
}
