import Darwin
import Foundation

struct LocalTestClientBridgeEndpointReceipt: Codable, Sendable, Equatable {
    let directoryDevice: UInt64
    let directoryInode: UInt64
    let socketDevice: UInt64
    let socketInode: UInt64
}

/// Descriptor-relative root endpoint; one peer, no reconnect, bounded stream
/// decoding and queues. All mutable state belongs to the serial queue.
final class LocalTestClientEthernetRelay: LocalTestClientEthernetRelaying, @unchecked Sendable {
    private let queue = DispatchQueue(label: "dev.pxestudio.local-test.ethernet")
    private var listener: Int32 = -1
    private var peer: Int32 = -1
    private var parentDirectory: Int32 = -1
    private var directory: Int32 = -1
    private var directoryName: String?
    private var receipt: LocalTestClientBridgeEndpointReceipt?
    private var listenSource: DispatchSourceRead?
    private var readSource: DispatchSourceRead?
    private var writeSource: DispatchSourceWrite?
    private var writeSuspended = false
    private var forward = false
    private var expectedUID: UInt32 = 0
    private var maximumFrameBytes = 0
    private var decoder: LocalTestClientEthernetFrameDecoder?
    private var receiver: (@Sendable (Data) async -> Void)?
    private var incoming: [Data] = []
    private var incomingBytes = 0
    private var pumping = false
    private var outgoing: [Data] = []
    private var outgoingOffset = 0
    private var outgoingBytes = 0
    private var failure: String?
    private var resourcesClosed = true

    func open(bridgeID: UUID, userID: UInt32, groupID: UInt32, mac: String, maximumFrameBytes: Int,
              receive: @escaping @Sendable (Data) async -> Void) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                guard resourcesClosed else {
                    continuation.resume(throwing: ServiceError.invalidConfiguration("The previous Test Boot relay remains owned.")); return
                }
                resourcesClosed = false; failure = nil
                do {
                    let path = try createEndpoint(bridgeID: bridgeID, userID: userID, groupID: groupID,
                                                  mac: mac, maximumFrameBytes: maximumFrameBytes, receive: receive)
                    continuation.resume(returning: path)
                } catch {
                    try? closeOwnedResources(); failure = String(decoding: error.localizedDescription.utf8.prefix(500), as: UTF8.self)
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func createEndpoint(bridgeID: UUID, userID: UInt32, groupID: UInt32, mac: String, maximumFrameBytes: Int,
                                receive: @escaping @Sendable (Data) async -> Void) throws -> String {
        guard userID > 0, let bytes = LocalTestBridgeValidation.mac(mac),
              (14...65_536).contains(maximumFrameBytes) else { throw ServiceError.leaseRejected }
        expectedUID = userID; self.maximumFrameBytes = maximumFrameBytes; receiver = receive
        decoder = LocalTestClientEthernetFrameDecoder(maximumFrameBytes: maximumFrameBytes, sourceMAC: bytes)
        parentDirectory = Darwin.open("/private/tmp", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard parentDirectory >= 0 else { throw ServiceError.leaseRejected }
        var parent = stat()
        guard fstat(parentDirectory, &parent) == 0, parent.st_uid == 0,
              parent.st_mode & S_IFMT == S_IFDIR, parent.st_mode & S_ISVTX != 0 else { throw ServiceError.leaseRejected }
        let name = "IPXease-LocalTestBridge-" + bridgeID.uuidString
        guard mkdirat(parentDirectory, name, 0o710) == 0 else { throw ServiceError.leaseRejected }
        directoryName = name
        var created = stat()
        guard fstatat(parentDirectory, name, &created, AT_SYMLINK_NOFOLLOW) == 0,
              created.st_uid == 0, created.st_mode & S_IFMT == S_IFDIR else { throw ServiceError.leaseRejected }
        receipt = LocalTestClientBridgeEndpointReceipt(directoryDevice: UInt64(created.st_dev),
            directoryInode: UInt64(created.st_ino), socketDevice: 0, socketInode: 0)
        directory = openat(parentDirectory, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directory >= 0, fchown(directory, 0, gid_t(groupID)) == 0, fchmod(directory, 0o710) == 0 else {
            throw ServiceError.leaseRejected
        }
        var directoryInfo = stat()
        guard fstat(directory, &directoryInfo) == 0, directoryInfo.st_uid == 0,
              directoryInfo.st_mode & mode_t(0o7777) == 0o710 else { throw ServiceError.leaseRejected }
        try RunnerSecureFilesystem.validateRestrictiveExtendedACL(directory, role: "Test Boot bridge endpoint")
        listener = socket(AF_UNIX, SOCK_STREAM, 0)
        guard listener >= 0, fcntl(listener, F_SETFD, FD_CLOEXEC) == 0,
              fcntl(listener, F_SETFL, O_NONBLOCK) == 0 else { throw ServiceError.leaseRejected }
        let path = "/private/tmp/" + name + "/ethernet.sock"
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(path.utf8) + [0]
        guard pathBytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw ServiceError.leaseRejected }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in buffer.copyBytes(from: pathBytes) }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(listener, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0 else { throw ServiceError.leaseRejected }
        var createdSocket = stat()
        guard fstatat(directory, "ethernet.sock", &createdSocket, AT_SYMLINK_NOFOLLOW) == 0,
              createdSocket.st_mode & S_IFMT == S_IFSOCK else { throw ServiceError.leaseRejected }
        receipt = LocalTestClientBridgeEndpointReceipt(directoryDevice: UInt64(directoryInfo.st_dev),
            directoryInode: UInt64(directoryInfo.st_ino), socketDevice: UInt64(createdSocket.st_dev), socketInode: UInt64(createdSocket.st_ino))
        guard fchownat(directory, "ethernet.sock", uid_t(userID), gid_t(groupID), AT_SYMLINK_NOFOLLOW) == 0,
              fchmodat(directory, "ethernet.sock", 0o600, AT_SYMLINK_NOFOLLOW) == 0 else { throw ServiceError.leaseRejected }
        var socketInfo = stat()
        guard fstatat(directory, "ethernet.sock", &socketInfo, AT_SYMLINK_NOFOLLOW) == 0,
              socketInfo.st_mode & S_IFMT == S_IFSOCK, socketInfo.st_uid == userID,
              socketInfo.st_mode & mode_t(0o7777) == 0o600 else { throw ServiceError.leaseRejected }
        receipt = LocalTestClientBridgeEndpointReceipt(directoryDevice: UInt64(directoryInfo.st_dev),
            directoryInode: UInt64(directoryInfo.st_ino), socketDevice: UInt64(socketInfo.st_dev), socketInode: UInt64(socketInfo.st_ino))
        guard listen(listener, 1) == 0 else { throw ServiceError.leaseRejected }
        let source = DispatchSource.makeReadSource(fileDescriptor: listener, queue: queue)
        source.setEventHandler { [weak self] in self?.acceptOnlyPeer() }
        listenSource = source; source.resume()
        return path
    }

    func endpointReceipt() async throws -> LocalTestClientBridgeEndpointReceipt {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                guard let receipt else { continuation.resume(throwing: ServiceError.leaseRejected); return }
                continuation.resume(returning: receipt)
            }
        }
    }

    func peerIdentity() async throws -> (pid: Int32, uid: UInt32)? {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                do {
                    if let failure { throw ServiceError.invalidConfiguration(failure) }
                    continuation.resume(returning: try inspectPeer())
                } catch { continuation.resume(throwing: error) }
            }
        }
    }

    func enableForwarding(expectedPID: Int32, expectedUID: UInt32) async throws {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                do {
                    guard !forward, failure == nil, let identity = try inspectPeer(),
                          identity.pid == expectedPID, identity.uid == expectedUID else { throw ServiceError.leaseRejected }
                    forward = true; continuation.resume()
                } catch { continuation.resume(throwing: error) }
            }
        }
    }

    func send(_ frame: Data) async throws {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                do {
                    guard forward, peer >= 0, failure == nil else { throw ServiceError.leaseRejected }
                    let encoded = try LocalTestClientEthernetFrameDecoder.encode(frame, maximumFrameBytes: maximumFrameBytes)
                    guard outgoing.count < 64, outgoingBytes + encoded.count <= 1_048_576 else {
                        throw ServiceError.invalidConfiguration("The Test Boot outgoing packet queue exceeded its limit.")
                    }
                    outgoing.append(encoded); outgoingBytes += encoded.count
                    if writeSuspended { writeSuspended = false; writeSource?.resume() }
                    flushOutgoing(); continuation.resume()
                } catch { failAndClose(error); continuation.resume(throwing: error) }
            }
        }
    }

    func stop() async throws {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                do { try closeOwnedResources(); continuation.resume() }
                catch { continuation.resume(throwing: error) }
            }
        }
    }
    func isPhysicallyStopped() async -> Bool {
        await withCheckedContinuation { continuation in queue.async { [self] in continuation.resume(returning: resourcesClosed) } }
    }

    private func inspectPeer() throws -> (pid: Int32, uid: UInt32)? {
        guard peer >= 0 else { return nil }
        var user: uid_t = 0, group: gid_t = 0, pid: pid_t = 0
        var length = socklen_t(MemoryLayout<pid_t>.size)
        guard getpeereid(peer, &user, &group) == 0,
              getsockopt(peer, SOL_LOCAL, LOCAL_PEERPID, &pid, &length) == 0,
              length == MemoryLayout<pid_t>.size, user == expectedUID, pid > 1 else { throw ServiceError.leaseRejected }
        return (pid, UInt32(user))
    }

    private func acceptOnlyPeer() {
        guard listener >= 0, peer < 0 else { return }
        let accepted = accept(listener, nil, nil)
        if accepted < 0 { if errno != EAGAIN && errno != EWOULDBLOCK { failAndClose(ServiceError.leaseRejected) }; return }
        peer = accepted
        do {
            guard fcntl(peer, F_SETFD, FD_CLOEXEC) == 0, fcntl(peer, F_SETFL, O_NONBLOCK) == 0,
                  try inspectPeer() != nil else { throw ServiceError.leaseRejected }
            var noSignal: Int32 = 1
            guard setsockopt(peer, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
                throw ServiceError.leaseRejected
            }
            // Cancel first listener permanently: reconnection cannot replace
            // the peer whose kernel identity was admitted.
            listenSource?.cancel(); listenSource = nil
            close(listener); listener = -1
            let reading = DispatchSource.makeReadSource(fileDescriptor: peer, queue: queue)
            reading.setEventHandler { [weak self] in self?.readIncoming() }
            readSource = reading; reading.resume()
            let writing = DispatchSource.makeWriteSource(fileDescriptor: peer, queue: queue)
            writing.setEventHandler { [weak self] in self?.flushOutgoing() }
            writeSource = writing; writeSuspended = true
        } catch { failAndClose(error) }
    }

    private func readIncoming() {
        guard peer >= 0 else { return }
        var buffer = [UInt8](repeating: 0, count: 65_536)
        for _ in 0..<16 {
            let count = Darwin.read(peer, &buffer, buffer.count)
            if count < 0 {
                if errno == EINTR { continue }
                if errno == EAGAIN || errno == EWOULDBLOCK { break }
                failAndClose(ServiceError.leaseRejected); return
            }
            if count == 0 { failAndClose(ServiceError.invalidConfiguration("The Test Boot peer disconnected.")); return }
            do {
                guard forward else { throw ServiceError.invalidConfiguration("The Test Boot peer sent packets before registration.") }
                let frames = try decoder?.append(Data(buffer.prefix(count))) ?? []
                let bytes = frames.reduce(0) { $0 + $1.count }
                guard incoming.count + frames.count <= 64, incomingBytes + bytes <= 1_048_576 else {
                    throw ServiceError.invalidConfiguration("The Test Boot incoming packet queue exceeded its limit.")
                }
                incoming.append(contentsOf: frames); incomingBytes += bytes
            } catch { failAndClose(error); return }
        }
        guard !pumping, !incoming.isEmpty else { return }
        pumping = true
        Task { [self] in while let item = await nextDelivery() { await item.receive(item.frame) } }
    }

    private func nextDelivery() async -> (frame: Data, receive: @Sendable (Data) async -> Void)? {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                guard forward, let receiver, !incoming.isEmpty else { pumping = false; continuation.resume(returning: nil); return }
                let frame = incoming.removeFirst(); incomingBytes -= frame.count
                continuation.resume(returning: (frame, receiver))
            }
        }
    }

    private func flushOutgoing() {
        guard peer >= 0, forward else { return }
        while let first = outgoing.first {
            let count = first.withUnsafeBytes { bytes in
                Darwin.write(peer, bytes.baseAddress!.advanced(by: outgoingOffset), bytes.count - outgoingOffset)
            }
            if count < 0 {
                if errno == EINTR { continue }
                if errno == EAGAIN || errno == EWOULDBLOCK { return }
                failAndClose(ServiceError.leaseRejected); return
            }
            guard count > 0 else { failAndClose(ServiceError.leaseRejected); return }
            outgoingOffset += count; outgoingBytes -= count
            if outgoingOffset == first.count { outgoing.removeFirst(); outgoingOffset = 0 }
        }
        if !writeSuspended { writeSuspended = true; writeSource?.suspend() }
    }

    private func failAndClose(_ error: any Error) {
        failure = String(decoding: error.localizedDescription.utf8.prefix(500), as: UTF8.self)
        try? closeOwnedResources()
    }

    private func closeOwnedResources() throws {
        forward = false; receiver = nil; incoming.removeAll(); incomingBytes = 0
        outgoing.removeAll(); outgoingBytes = 0; outgoingOffset = 0
        listenSource?.cancel(); listenSource = nil; readSource?.cancel(); readSource = nil
        if writeSuspended { writeSource?.resume(); writeSuspended = false }
        writeSource?.cancel(); writeSource = nil
        if listener >= 0 { close(listener); listener = -1 }
        if peer >= 0 { close(peer); peer = -1 }
        if directory < 0, receipt != nil, parentDirectory >= 0, let directoryName {
            directory = openat(parentDirectory, directoryName, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            if directory < 0, errno == ENOENT { self.directoryName = nil; receipt = nil }
        }
        if let receipt, directory >= 0, parentDirectory >= 0, let directoryName {
            var directoryInfo = stat(), socketInfo = stat()
            guard fstatat(parentDirectory, directoryName, &directoryInfo, AT_SYMLINK_NOFOLLOW) == 0,
                  UInt64(directoryInfo.st_dev) == receipt.directoryDevice, UInt64(directoryInfo.st_ino) == receipt.directoryInode,
                  directoryInfo.st_uid == 0 else { throw ServiceError.leaseRejected }
            if fstatat(directory, "ethernet.sock", &socketInfo, AT_SYMLINK_NOFOLLOW) == 0 {
                guard UInt64(socketInfo.st_dev) == receipt.socketDevice, UInt64(socketInfo.st_ino) == receipt.socketInode,
                      socketInfo.st_mode & S_IFMT == S_IFSOCK, (socketInfo.st_uid == expectedUID || socketInfo.st_uid == 0) else { throw ServiceError.leaseRejected }
                guard unlinkat(directory, "ethernet.sock", 0) == 0 else { throw ServiceError.leaseRejected }
            } else if errno != ENOENT { throw ServiceError.leaseRejected }
            guard unlinkat(parentDirectory, directoryName, AT_REMOVEDIR) == 0 || errno == ENOENT else { throw ServiceError.leaseRejected }
        } else if directoryName != nil {
            // A partially created endpoint stays retained until its exact inode
            // is captured; never delete a name alone after an uncertain failure.
            throw ServiceError.invalidConfiguration("A partial Test Boot endpoint requires retained cleanup.")
        }
        if directory >= 0 { close(directory); directory = -1 }
        if parentDirectory >= 0 { close(parentDirectory); parentDirectory = -1 }
        directoryName = nil; receipt = nil; resourcesClosed = true
    }
}
