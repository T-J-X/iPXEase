import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Lazy publication control socket resilience", .serialized)
struct LazyPublicationControlSocketTests {
    @Test("client descriptor survives a peer disconnect before the frame header")
    func clientDisconnectBeforeHeader() throws {
        try exerciseDisconnect(before: .header) { descriptor in
            try LazyPublicationControlClient.configureConnectedSocket(descriptor)
        }
    }

    @Test("client descriptor survives a peer disconnect before the frame body")
    func clientDisconnectBeforeBody() throws {
        try exerciseDisconnect(before: .body) { descriptor in
            try LazyPublicationControlClient.configureConnectedSocket(descriptor)
        }
    }

    @Test("accepted descriptor survives a peer disconnect before the frame header")
    func acceptedDisconnectBeforeHeader() throws {
        try exerciseDisconnect(before: .header) { descriptor in
            try LazyPublicationControlServer.configureAcceptedSocket(descriptor)
        }
    }

    @Test("accepted descriptor survives a peer disconnect before the frame body")
    func acceptedDisconnectBeforeBody() throws {
        try exerciseDisconnect(before: .body) { descriptor in
            try LazyPublicationControlServer.configureAcceptedSocket(descriptor)
        }
    }

    @Test("connected descriptor policy fails closed when SO_NOSIGPIPE cannot be set")
    func invalidDescriptorsFailClosed() {
        #expect(throws: ServiceError.self) {
            try LazyPublicationControlClient.configureConnectedSocket(-1)
        }
        #expect(throws: ServiceError.self) {
            try LazyPublicationControlServer.configureAcceptedSocket(-1)
        }
    }

    private enum DisconnectStage {
        case header
        case body
    }

    private func exerciseDisconnect(
        before stage: DisconnectStage,
        configure: (Int32) throws -> Void
    ) throws {
        var descriptors: [Int32] = [-1, -1]
        guard Darwin.socketpair(AF_UNIX, SOCK_STREAM, 0, &descriptors) == 0 else {
            throw ServiceError.invalidConfiguration("The socket test fixture could not be created.")
        }
        let writer = descriptors[0]
        var peer = descriptors[1]
        defer {
            if writer >= 0 { close(writer) }
            if peer >= 0 { close(peer) }
        }

        try configure(writer)
        assertSIGPIPEIsSuppressed(on: writer)

        switch stage {
        case .header:
            close(peer)
            peer = -1
            #expect(throws: ServiceError.self) {
                try LazyPublicationControlClient.writeFrame(Data([0xA5]), descriptor: writer)
            }
        case .body:
            var encodedLength = UInt32(1).bigEndian
            let header = withUnsafeBytes(of: &encodedLength) { Data($0) }
            try LazyPublicationControlClient.writeAll(header, descriptor: writer)
            close(peer)
            peer = -1
            #expect(throws: ServiceError.self) {
                try LazyPublicationControlClient.writeAll(Data([0xA5]), descriptor: writer)
            }
        }

        try proveProcessContinuesAfterFailedWrite()
    }

    private func assertSIGPIPEIsSuppressed(on descriptor: Int32) {
        var enabled: Int32 = 0
        var length = socklen_t(MemoryLayout<Int32>.size)
        #expect(getsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &enabled, &length) == 0)
        #expect(enabled == 1)
    }

    private func proveProcessContinuesAfterFailedWrite() throws {
        var descriptors: [Int32] = [-1, -1]
        guard Darwin.socketpair(AF_UNIX, SOCK_STREAM, 0, &descriptors) == 0 else {
            throw ServiceError.invalidConfiguration("The socket survival proof could not be created.")
        }
        defer {
            close(descriptors[0])
            close(descriptors[1])
        }
        try LazyPublicationControlClient.configureConnectedSocket(descriptors[0])
        try LazyPublicationControlClient.writeAll(Data([0x5A]), descriptor: descriptors[0])

        var received: UInt8 = 0
        let count = withUnsafeMutableBytes(of: &received) { bytes in
            Darwin.read(descriptors[1], bytes.baseAddress, bytes.count)
        }
        #expect(count == 1)
        #expect(received == 0x5A)
    }
}
