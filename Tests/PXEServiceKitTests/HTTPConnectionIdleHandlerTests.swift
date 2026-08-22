import NIOCore
import NIOEmbedded
import NIOHTTP1
import Testing
@testable import PXEServiceKit

@Suite("HTTP connection idle lifetime")
struct HTTPConnectionIdleHandlerTests {
    @Test("request end cannot time out an active response")
    func activeResponseOutlivesIdleWindow() throws {
        let loop = EmbeddedEventLoop()
        let channel = EmbeddedChannel(
            handler: HTTPConnectionIdleHandler(timeout: .seconds(30)),
            loop: loop
        )
        defer { _ = try? channel.finish(acceptAlreadyClosed: true) }

        try channel.connect(to: SocketAddress(ipAddress: "127.0.0.1", port: 1)).wait()

        let requestHead = HTTPRequestHead(version: .http1_1, method: .GET, uri: "/asset.iso")
        try channel.writeInbound(HTTPServerRequestPart.head(requestHead))
        _ = try channel.readInbound(as: HTTPServerRequestPart.self)

        let responseHead = HTTPResponseHead(version: .http1_1, status: .ok)
        try channel.writeOutbound(HTTPServerResponsePart.head(responseHead))
        _ = try channel.readOutbound(as: HTTPServerResponsePart.self)

        // NIO can deliver the request terminator after the application has
        // started its response. This exact ordering used to re-arm the idle
        // close and truncate every response that took more than 30 seconds.
        try channel.writeInbound(HTTPServerRequestPart.end(nil))
        _ = try channel.readInbound(as: HTTPServerRequestPart.self)

        loop.advanceTime(by: .seconds(31))
        #expect(channel.isActive)

        try channel.writeOutbound(HTTPServerResponsePart.end(nil))
        _ = try channel.readOutbound(as: HTTPServerResponsePart.self)

        loop.advanceTime(by: .seconds(29))
        #expect(channel.isActive)
        loop.advanceTime(by: .seconds(1))
        #expect(!channel.isActive)
    }
}
