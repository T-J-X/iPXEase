import Darwin
import Foundation
import PXECore
import Synchronization

enum LocalRunnerFailure: Error {
    case invalidRequest, unavailable, incompatible, generationFailed, deadlineExceeded, cancelled

    var wireCode: LocalModelRunnerErrorCode {
        switch self {
        case .invalidRequest: .invalidRequest
        case .unavailable: .unavailable
        case .incompatible: .incompatible
        case .generationFailed: .generationFailed
        case .deadlineExceeded: .deadlineExceeded
        case .cancelled: .cancelled
        }
    }
}

/// A child-only watchdog. Metal and some loader/destructor calls cannot be
/// interrupted by the CPU callback. Exiting this owned process ends their
/// physical lifetime; its parent retains admission until it actually reaps it.
final class LocalRunnerControl: Sendable {
    private struct State: Sendable {
        var deadline: UInt64
        var finished = false
    }
    let parentPID: pid_t
    private let startedAt: UInt64
    private let state: Mutex<State>

    init() {
        parentPID = getppid()
        startedAt = DispatchTime.now().uptimeNanoseconds
        state = Mutex(State(deadline: startedAt + UInt64(LocalModelRunnerContract.maximumDeadlineMilliseconds) * 1_000_000))
    }

    func beginWatchdog() {
        Thread.detachNewThread { [self] in
            while true {
                let observation = state.withLock { ($0.deadline, $0.finished) }
                if observation.1 { return }
                if parentPID <= 1 || getppid() != parentPID { Darwin._exit(125) }
                if DispatchTime.now().uptimeNanoseconds >= observation.0 { Darwin._exit(124) }
                usleep(10_000)
            }
        }
    }

    func admit(_ request: LocalModelRunnerRequest) {
        state.withLock {
            $0.deadline = min($0.deadline, startedAt + UInt64(request.deadlineMilliseconds) * 1_000_000)
        }
    }

    func check() throws {
        if parentPID <= 1 || getppid() != parentPID { throw LocalRunnerFailure.cancelled }
        if state.withLock({ DispatchTime.now().uptimeNanoseconds >= $0.deadline }) {
            throw LocalRunnerFailure.deadlineExceeded
        }
    }

    var shouldAbort: Bool {
        (try? check()) == nil
    }

    func finish() { state.withLock { $0.finished = true } }
}

enum LocalRunnerWireIO {
    /// Exactly one newline-terminated request followed by EOF. A parent closes
    /// stdin after writing; a second line, trailing data, or oversized input is
    /// refused before any model preparation. The watchdog also bounds EOF wait.
    static func readRequest(control: LocalRunnerControl) throws -> LocalModelRunnerRequest {
        var data = Data()
        var bytes = [UInt8](repeating: 0, count: 4096)
        while true {
            try control.check()
            let count = Darwin.read(STDIN_FILENO, &bytes, bytes.count)
            if count < 0, errno == EINTR { continue }
            guard count >= 0 else { throw LocalRunnerFailure.invalidRequest }
            if count == 0 { break }
            data.append(contentsOf: bytes.prefix(count))
            guard data.count <= LocalModelRunnerContract.maximumEncodedRequestBytes else {
                throw LocalRunnerFailure.invalidRequest
            }
        }
        guard data.last == 10, data.filter({ $0 == 10 }).count == 1 else {
            throw LocalRunnerFailure.invalidRequest
        }
        do { return try LocalModelRunnerRequest.decodeLine(data) }
        catch { throw LocalRunnerFailure.invalidRequest }
    }

    /// Unbuffered complete frame before returning. A failed invoking write must
    /// prevent the model load; partial/trailing terminal frames never authorize
    /// a result in the parent's correlated event stream.
    static func write(_ event: LocalModelRunnerEvent, control: LocalRunnerControl) throws {
        let data: Data
        do { data = try event.encodedLine() }
        catch { throw LocalRunnerFailure.generationFailed }
        var offset = 0
        while offset < data.count {
            try control.check()
            let count = data.withUnsafeBytes {
                Darwin.write(STDOUT_FILENO, $0.baseAddress!.advanced(by: offset), data.count - offset)
            }
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { throw LocalRunnerFailure.cancelled }
            offset += count
        }
        try control.check()
    }
}

@main enum PXELocalModelRunnerMain {
    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments == ["--help"] {
            print("PXEase local ISO recognition runner\nReads one bounded, typed ISO-evidence request on stdin. No model work occurs for --help.")
            return
        }
        guard arguments.isEmpty else { Darwin.exit(64) }
        // Broken output is an ordinary refused request, not an asynchronous
        // SIGPIPE termination between the invoking marker and model admission.
        _ = Darwin.signal(SIGPIPE, SIG_IGN)
        let control = LocalRunnerControl()
        control.beginWatchdog()
        var request: LocalModelRunnerRequest?
        var invokingWritten = false
        do {
            let admitted = try LocalRunnerWireIO.readRequest(control: control)
            request = admitted
            control.admit(admitted)
            try control.check()
            let response = try LocalRunnerGeneration.generate(request: admitted, control: control) {
                try LocalRunnerWireIO.write(LocalModelRunnerEvent(
                    requestID: admitted.requestID, nonce: admitted.nonce,
                    providerIdentitySHA256: admitted.providerIdentitySHA256,
                    sequence: 1, kind: .invoking
                ), control: control)
                invokingWritten = true
            }
            // generate() has synchronously freed all model/context/sampler and
            // descriptor state before terminal success can cross the boundary.
            try control.check()
            try LocalRunnerWireIO.write(LocalModelRunnerEvent(
                requestID: admitted.requestID, nonce: admitted.nonce,
                providerIdentitySHA256: admitted.providerIdentitySHA256,
                sequence: 2, kind: .result, response: response
            ), control: control)
            control.finish()
        } catch {
            let failure = (error as? LocalRunnerFailure) ?? .generationFailed
            var terminalErrorWritten = false
            var deliveryFailure: LocalRunnerFailure?
            if let request {
                do {
                    try LocalRunnerWireIO.write(LocalModelRunnerEvent(
                        requestID: request.requestID, nonce: request.nonce,
                        providerIdentitySHA256: request.providerIdentitySHA256,
                        sequence: invokingWritten ? 2 : 1, kind: .error,
                        errorCode: failure.wireCode
                    ), control: control)
                    terminalErrorWritten = true
                } catch {
                    deliveryFailure = (error as? LocalRunnerFailure) ?? .generationFailed
                }
            }
            control.finish()
            // Finishing before the watchdog's next tick must not turn an
            // expired deadline or failed terminal write into successful EOF.
            // Before a request is bound, no event identity is invented.
            if case .deadlineExceeded = failure { Darwin.exit(124) }
            if case .deadlineExceeded? = deliveryFailure { Darwin.exit(124) }
            if case .cancelled = failure { Darwin.exit(125) }
            if case .cancelled? = deliveryFailure { Darwin.exit(125) }
            Darwin.exit(terminalErrorWritten ? 0 : (request == nil ? 64 : 70))
        }
    }
}
