import Darwin
import Foundation
import vmnet

/// All handle, callback, timeout and packet state is confined to `queue`.
/// Timeout resumes the caller but retains the native handle until stop's actual
/// completion callback; no timeout is interpreted as physical shutdown.
final class LocalTestClientVMNetDriver: LocalTestClientNativeInterfaceDriving, @unchecked Sendable {
    private let queue = DispatchQueue(label: "dev.pxestudio.local-test.vmnet")
    private var handle: interface_ref?
    private var startCompleted = false
    private var stopRequested = false
    private var stopInFlight = false
    private var startContinuation: CheckedContinuation<LocalTestClientNativeInterfaceParameters, any Error>?
    private var stopContinuations: [UUID: CheckedContinuation<Void, any Error>] = [:]
    private var receiver: (@Sendable (Data) async -> Void)?
    private var incoming: [Data] = []
    private var incomingBytes = 0
    private var pumping = false
    private var maximumFrameBytes = 0
    private var failure: String?

    static func availableBridgedInterfaces() throws -> [String] {
        guard let list = vmnet_copy_shared_interface_list() else {
            throw ServiceError.invalidConfiguration("macOS could not inspect bridged Test Boot interfaces.")
        }
        let count = xpc_array_get_count(list)
        guard count <= 64 else { throw ServiceError.invalidConfiguration("The native interface list exceeded its limit.") }
        return (0..<count).compactMap { index in
            xpc_array_get_string(list, index).map { String(cString: $0) }
        }
    }

    func start(interfaceName: String) async throws -> LocalTestClientNativeInterfaceParameters {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                guard handle == nil, startContinuation == nil, !stopInFlight else {
                    continuation.resume(throwing: ServiceError.invalidConfiguration("The native Test Boot interface is already owned.")); return
                }
                startCompleted = false; stopRequested = false; failure = nil
                startContinuation = continuation
                let description = xpc_dictionary_create(nil, nil, 0)
                xpc_dictionary_set_uint64(description, vmnet_operation_mode_key, 1002)
                xpc_dictionary_set_string(description, vmnet_shared_interface_name_key, interfaceName)
                xpc_dictionary_set_bool(description, vmnet_allocate_mac_address_key, true)
                handle = vmnet_start_interface(description, queue) { [self] status, parameters in
                    startCompleted = true
                    guard status.rawValue == 1000, let parameters,
                          let mac = xpc_dictionary_get_string(parameters, vmnet_mac_address_key) else {
                        failure = "macOS did not create the bridged Test Boot interface."
                        resumeStartFailure(failure!)
                        stopRequested = true; beginStopIfReady(); return
                    }
                    let rawLimit = xpc_dictionary_get_uint64(parameters, vmnet_max_packet_size_key)
                    guard rawLimit >= 14, rawLimit <= 65_536,
                          let canonical = LocalTestBridgeValidation.mac(String(cString: mac)) else {
                        failure = "macOS returned invalid Test Boot interface parameters."
                        resumeStartFailure(failure!); stopRequested = true; beginStopIfReady(); return
                    }
                    maximumFrameBytes = min(Int(rawLimit) + 12, 65_536)
                    if stopRequested { resumeStartFailure("Test Boot bridge creation was cancelled."); beginStopIfReady(); return }
                    let result = LocalTestClientNativeInterfaceParameters(
                        canonicalMAC: canonical.map { String(format: "%02x", $0) }.joined(separator: ":"),
                        maximumFrameBytes: maximumFrameBytes)
                    let waiter = startContinuation; startContinuation = nil
                    waiter?.resume(returning: result)
                }
                if handle == nil {
                    startCompleted = true
                    resumeStartFailure("macOS refused to allocate the bridged Test Boot interface.")
                    finishStopIfUnowned(); return
                }
                queue.asyncAfter(deadline: .now() + 10) { [self] in
                    guard startContinuation != nil else { return }
                    stopRequested = true
                    resumeStartFailure("Test Boot bridge creation exceeded its deadline; native cleanup remains owned.")
                    beginStopIfReady()
                }
            }
        }
    }

    func installFrameReceiver(_ receive: @escaping @Sendable (Data) async -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            queue.async { [self] in
                guard let handle, startCompleted, !stopRequested else { continuation.resume(throwing: ServiceError.leaseRejected); return }
                receiver = receive
                let status = vmnet_interface_set_event_callback(handle, interface_event_t(rawValue: 1), queue) { [self] _, _ in
                    drainNativePackets()
                }
                guard status.rawValue == 1000 else { continuation.resume(throwing: ServiceError.leaseRejected); return }
                continuation.resume()
            }
        }
    }

    func write(_ frame: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            queue.async { [self] in
                guard let handle, startCompleted, !stopRequested, failure == nil,
                      (14...maximumFrameBytes).contains(frame.count) else {
                    continuation.resume(throwing: ServiceError.leaseRejected); return
                }
                let result = frame.withUnsafeBytes { bytes -> Bool in
                    var vector = iovec(iov_base: UnsafeMutableRawPointer(mutating: bytes.baseAddress), iov_len: bytes.count)
                    return withUnsafeMutablePointer(to: &vector) { vector in
                        var packet = vmpktdesc(vm_pkt_size: bytes.count, vm_pkt_iov: vector, vm_pkt_iovcnt: 1, vm_flags: 0)
                        var count: Int32 = 1
                        return vmnet_write(handle, &packet, &count).rawValue == 1000 && count == 1
                    }
                }
                if result { continuation.resume() }
                else { continuation.resume(throwing: ServiceError.invalidConfiguration("The native Test Boot packet write failed.")) }
            }
        }
    }

    func stop() async throws {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                stopRequested = true; receiver = nil; incoming.removeAll(); incomingBytes = 0
                resumeStartFailure("Test Boot bridge creation was cancelled.")
                let requestID = UUID()
                stopContinuations[requestID] = continuation
                beginStopIfReady()
                queue.asyncAfter(deadline: .now() + 10) { [self] in
                    guard let waiter = stopContinuations.removeValue(forKey: requestID) else { return }
                    waiter.resume(throwing: ServiceError.invalidConfiguration("The native Test Boot stop callback has not completed; its handle remains owned."))
                }
            }
        }
    }

    func isHealthy() async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async { [self] in continuation.resume(returning: handle != nil && startCompleted && !stopRequested && failure == nil) }
        }
    }

    func isPhysicallyStopped() async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async { [self] in continuation.resume(returning: handle == nil && !stopInFlight && startContinuation == nil) }
        }
    }

    private func resumeStartFailure(_ reason: String) {
        let continuation = startContinuation; startContinuation = nil
        continuation?.resume(throwing: ServiceError.invalidConfiguration(reason))
    }

    private func beginStopIfReady() {
        guard stopRequested else { return }
        guard let handle else { finishStopIfUnowned(); return }
        guard startCompleted, !stopInFlight else { return }
        stopInFlight = true
        _ = vmnet_interface_set_event_callback(handle, interface_event_t(rawValue: 0), nil, nil)
        let status = vmnet_stop_interface(handle, queue) { [self] status in
            stopInFlight = false
            if status.rawValue == 1000 { self.handle = nil; finishStopIfUnowned() }
            else {
                failure = "The native Test Boot interface did not acknowledge shutdown."
                let waiters = stopContinuations; stopContinuations.removeAll()
                for waiter in waiters.values { waiter.resume(throwing: ServiceError.invalidConfiguration(failure!)) }
            }
        }
        if status.rawValue != 1000 {
            stopInFlight = false
            let waiters = stopContinuations; stopContinuations.removeAll()
            for waiter in waiters.values { waiter.resume(throwing: ServiceError.invalidConfiguration("macOS rejected the Test Boot stop request; the handle remains owned.")) }
        }
    }

    private func finishStopIfUnowned() {
        guard handle == nil, !stopInFlight else { return }
        let waiters = stopContinuations; stopContinuations.removeAll()
        for waiter in waiters.values { waiter.resume() }
    }

    private func drainNativePackets() {
        guard let handle, !stopRequested, receiver != nil else { return }
        for _ in 0..<64 {
            var frame = Data(count: maximumFrameBytes)
            var length = 0
            let result = frame.withUnsafeMutableBytes { bytes -> Bool in
                var vector = iovec(iov_base: bytes.baseAddress, iov_len: bytes.count)
                return withUnsafeMutablePointer(to: &vector) { vector in
                    var packet = vmpktdesc(vm_pkt_size: bytes.count, vm_pkt_iov: vector, vm_pkt_iovcnt: 1, vm_flags: 0)
                    var count: Int32 = 1
                    let status = vmnet_read(handle, &packet, &count)
                    if status.rawValue != 1000 { failure = "The native Test Boot packet read failed."; return false }
                    guard count == 1 else { return false }
                    length = packet.vm_pkt_size; return true
                }
            }
            guard result else { break }
            guard (14...maximumFrameBytes).contains(length), incoming.count < 64,
                  incomingBytes + length <= 1_048_576 else {
                failure = "The native Test Boot packet queue exceeded its limit."; stopRequested = true; beginStopIfReady(); return
            }
            frame.count = length; incoming.append(frame); incomingBytes += length
        }
        if failure != nil { stopRequested = true; beginStopIfReady(); return }
        guard !pumping, !incoming.isEmpty else { return }
        pumping = true
        Task { [self] in
            while let delivery = await nextDelivery() { await delivery.receive(delivery.frame) }
        }
    }

    private func nextDelivery() async -> (frame: Data, receive: @Sendable (Data) async -> Void)? {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                guard !stopRequested, let receiver, !incoming.isEmpty else {
                    pumping = false; continuation.resume(returning: nil); return
                }
                let frame = incoming.removeFirst(); incomingBytes -= frame.count
                continuation.resume(returning: (frame, receiver))
            }
        }
    }
}
