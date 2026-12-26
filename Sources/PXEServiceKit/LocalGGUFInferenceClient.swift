import Darwin
import Foundation
import PXECore
import Security
import Synchronization

/// Runs the verified, bundled inference child only on explicit request. The
/// physical reservation ends after the child is reaped and its output drained.
public actor LocalGGUFInferenceClient: GemmaGenerationEngine, GemmaPhysicalExecutionGenerating {
    private let runnerURL: URL
    private let providerIdentity: String
    private let maximumGenerationDuration: Duration
    private let admission: LocalGGUFProcessAdmission
    private let requestIdentity: @Sendable () throws -> (UUID, String)
    private var activeInvocation: LocalGGUFProcessInvocation?

    public init(
        payload: LocalGGUFModelPayload,
        maximumGenerationDuration: Duration = .seconds(30)
    ) {
        runnerURL = payload.runnerURL
        providerIdentity = payload.providerIdentitySHA256
        self.maximumGenerationDuration = maximumGenerationDuration
        admission = .shared
        requestIdentity = Self.makeRequestIdentity
    }

    // Internal fixture seam; production callers cannot select an executable,
    // environment, request identity, or a separate physical reservation.
    init(
        fixtureRunnerURL: URL,
        providerIdentity: String,
        maximumGenerationDuration: Duration,
        admission: LocalGGUFProcessAdmission,
        requestIdentity: @escaping @Sendable () throws -> (UUID, String)
    ) {
        runnerURL = fixtureRunnerURL
        self.providerIdentity = providerIdentity
        self.maximumGenerationDuration = maximumGenerationDuration
        self.admission = admission
        self.requestIdentity = requestIdentity
    }

    public func generate(prompt: String, maxNewTokens: Int) async throws -> String {
        let outcome = await generateWithPhysicalExecution(prompt: prompt, maxNewTokens: maxNewTokens)
        guard let result = try outcome.compatibilityValue() else {
            throw GemmaClassificationError.generationFailed("The local model did not return a response.")
        }
        return result
    }

    func generateWithPhysicalExecution(
        prompt: String,
        maxNewTokens: Int
    ) async -> GemmaPhysicalExecutionOutcome<String> {
        if Task.isCancelled { return .notInvoked(.cancelledBeforeStart, error: CancellationError()) }
        let components = maximumGenerationDuration.components
        let seconds = Double(components.seconds) + Double(components.attoseconds) / 1e18
        guard seconds.isFinite, seconds > 0 else {
            return .notInvoked(.invalidDeadline, error: GemmaClassificationError.generationFailed(
                "The local model execution deadline must be positive."
            ))
        }
        let request: LocalModelRunnerRequest
        let encodedRequest: Data
        do {
            let (id, nonce) = try requestIdentity()
            request = LocalModelRunnerRequest(
                requestID: id,
                nonce: nonce,
                providerIdentitySHA256: providerIdentity,
                evidenceJSON: prompt,
                maximumNewTokens: maxNewTokens,
                deadlineMilliseconds: Int(min(30_000, ceil(seconds * 1_000)))
            )
            encodedRequest = try request.encodedLine()
        } catch {
            return .notInvoked(.preflightFailed, error: error)
        }
        guard let reservation = admission.reserve() else {
            return .notInvoked(.capacityUnavailable, error: GemmaClassificationError.inferenceCapacityUnavailable)
        }
        let invocation = LocalGGUFProcessInvocation()
        activeInvocation = invocation
        let runnerURL = runnerURL
        let admission = admission
        let deadline = ContinuousClock().now.advanced(by: .milliseconds(request.deadlineMilliseconds))
        let outcome = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    let result = Self.run(
                        runnerURL: runnerURL,
                        request: request,
                        encodedRequest: encodedRequest,
                        deadline: deadline,
                        invocation: invocation
                    )
                    admission.release(reservation)
                    invocation.finish()
                    continuation.resume(returning: result)
                }
            }
        } onCancel: {
            invocation.cancel()
        }
        if activeInvocation === invocation { activeInvocation = nil }
        return outcome
    }

    public func unload() async {
        guard let invocation = activeInvocation else { return }
        invocation.cancel()
        await invocation.waitForCompletion()
    }

    private nonisolated static func makeRequestIdentity() throws -> (UUID, String) {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw GemmaClassificationError.generationFailed("Could not create a local model request identity.")
        }
        return (UUID(), bytes.map { String(format: "%02x", $0) }.joined())
    }

    private nonisolated static func run(
        runnerURL: URL,
        request: LocalModelRunnerRequest,
        encodedRequest: Data,
        deadline: ContinuousClock.Instant,
        invocation: LocalGGUFProcessInvocation
    ) -> GemmaPhysicalExecutionOutcome<String> {
        if invocation.isCancelled { return .notInvoked(.cancelledBeforeStart, error: CancellationError()) }
        let clock = ContinuousClock()
        if clock.now >= deadline { return .notInvoked(.timedOutBeforeStart, error: runnerFailure("The local model exceeded its execution deadline.")) }
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        let errors = Pipe()
        defer {
            for handle in [input.fileHandleForReading, input.fileHandleForWriting,
                           output.fileHandleForReading, output.fileHandleForWriting,
                           errors.fileHandleForReading, errors.fileHandleForWriting] {
                try? handle.close()
            }
        }
        process.executableURL = runnerURL
        process.arguments = []
        // The child has fixed bundled resources and no environment overrides.
        process.environment = [:]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        var stream: LocalGGUFEventStream
        do { stream = try LocalGGUFEventStream(request: request) }
        catch { return .notInvoked(.preflightFailed, error: error) }
        let inputFD = input.fileHandleForWriting.fileDescriptor
        let outputFD = output.fileHandleForReading.fileDescriptor
        let errorFD = errors.fileHandleForReading.fileDescriptor
        for descriptor in [inputFD, outputFD, errorFD] {
            let flags = fcntl(descriptor, F_GETFL)
            guard flags != -1, fcntl(descriptor, F_SETFL, flags | O_NONBLOCK) != -1 else {
                return .notInvoked(.preflightFailed, error: runnerFailure("Could not configure the inference pipes."))
            }
        }
        guard fcntl(inputFD, F_SETNOSIGPIPE, 1) != -1 else {
            return .notInvoked(.preflightFailed, error: runnerFailure("Could not protect the inference input pipe."))
        }
        if invocation.isCancelled { return .notInvoked(.cancelledBeforeStart, error: CancellationError()) }
        if clock.now >= deadline { return .notInvoked(.timedOutBeforeStart, error: runnerFailure("The local model exceeded its execution deadline.")) }
        do { try process.run() }
        catch { return .notInvoked(.preflightFailed, error: runnerFailure("The bundled inference process could not start.")) }
        // Close the parent's copies of child ends so exit produces EOF.
        try? input.fileHandleForReading.close()
        try? output.fileHandleForWriting.close()
        try? errors.fileHandleForWriting.close()

        var inputOffset = 0
        var inputClosed = false
        var outputEnded = false
        var errorsEnded = false
        var failure: (any Error)?
        var timedOut = false
        var terminationStarted: ContinuousClock.Instant?
        var postExitDrainDeadline: ContinuousClock.Instant?
        var killSent = false
        var buffer = [UInt8](repeating: 0, count: 4_096)

        while process.isRunning || !outputEnded || !errorsEnded {
            let now = clock.now
            if process.isRunning, now >= deadline { timedOut = true }
            if !process.isRunning, postExitDrainDeadline == nil {
                process.waitUntilExit()
                postExitDrainDeadline = now.advanced(by: .milliseconds(250))
            }
            let shouldStop = invocation.isCancelled || timedOut || failure != nil
            if shouldStop, process.isRunning {
                if terminationStarted == nil {
                    process.terminate()
                    terminationStarted = now
                } else if !killSent, now - terminationStarted! >= .milliseconds(250) {
                    // Only this unreaped, still-running child owns this PID.
                    _ = Darwin.kill(process.processIdentifier, SIGKILL)
                    killSent = true
                }
            }

            if !inputClosed {
                if shouldStop || inputOffset == encodedRequest.count || !process.isRunning {
                    try? input.fileHandleForWriting.close()
                    inputClosed = true
                } else {
                    let count = encodedRequest.withUnsafeBytes { bytes in
                        Darwin.write(inputFD, bytes.baseAddress!.advanced(by: inputOffset), encodedRequest.count - inputOffset)
                    }
                    if count > 0 { inputOffset += count }
                    else if count < 0, errno != EAGAIN, errno != EINTR {
                        failure = runnerFailure("The inference request could not be delivered.")
                    }
                }
            }

            // Bound each pass so a noisy child cannot starve deadline checks.
            for (descriptor, isOutput) in [(outputFD, true), (errorFD, false)] {
                if isOutput ? outputEnded : errorsEnded { continue }
                for _ in 0..<64 {
                    let count = buffer.withUnsafeMutableBytes {
                        Darwin.read(descriptor, $0.baseAddress, $0.count)
                    }
                    if count > 0 {
                        if isOutput {
                            do { try stream.append(Data(buffer.prefix(count))) }
                            catch { if failure == nil { failure = error } }
                        }
                    } else if count == 0 {
                        if isOutput { outputEnded = true } else { errorsEnded = true }
                        break
                    } else {
                        if errno != EAGAIN, errno != EINTR {
                            if failure == nil { failure = runnerFailure("The inference response pipe failed.") }
                            if isOutput { outputEnded = true } else { errorsEnded = true }
                        }
                        break
                    }
                }
            }
            if !process.isRunning, outputEnded, errorsEnded { break }
            if let postExitDrainDeadline, clock.now >= postExitDrainDeadline {
                // A retained writer must not make a dead child's drain wait
                // forever. All available bytes were read above before closing.
                failure = failure ?? runnerFailure("The inference pipes did not close after the child exited.")
                break
            }
            // poll supplies a short monotonic-friendly wait without a run loop.
            var descriptors = [pollfd(fd: outputEnded ? -1 : outputFD, events: Int16(POLLIN), revents: 0),
                               pollfd(fd: errorsEnded ? -1 : errorFD, events: Int16(POLLIN), revents: 0)]
            _ = descriptors.withUnsafeMutableBufferPointer {
                Darwin.poll($0.baseAddress, nfds_t($0.count), 10)
            }
        }
        process.waitUntilExit()
        do { try stream.finish() }
        catch { if failure == nil { failure = error } }
        let invoked = stream.modelWasInvoked
        if invocation.isCancelled {
            return invoked ? .invokedCancelled : .notInvoked(.cancelledBeforeStart, error: CancellationError())
        }
        if timedOut || (process.terminationReason == .exit && process.terminationStatus == 124) {
            return invoked ? .invokedTimedOut : .notInvoked(.timedOutBeforeStart, error: runnerFailure("The local model exceeded its execution deadline."))
        }
        if process.terminationReason != .exit || process.terminationStatus != 0 {
            failure = failure ?? runnerFailure("The local model process ended without a successful response.")
        }
        if let failure {
            return invoked ? .invokedFailure(failure) : .notInvoked(.preflightFailed, error: failure)
        }
        guard let terminal = stream.terminalEvent else {
            return invoked ? .invokedFailure(runnerFailure("The local model returned no terminal response."))
                : .notInvoked(.preflightFailed, error: runnerFailure("The local model returned no terminal response."))
        }
        if terminal.kind == .result, let response = terminal.response {
            return .invokedSuccess(response)
        }
        if terminal.errorCode == .cancelled {
            return invoked ? .invokedCancelled : .notInvoked(.cancelledBeforeStart, error: CancellationError())
        }
        if terminal.errorCode == .deadlineExceeded {
            return invoked ? .invokedTimedOut : .notInvoked(.timedOutBeforeStart, error: runnerFailure("The local model exceeded its execution deadline."))
        }
        if terminal.errorCode == .busy, !invoked {
            return .notInvoked(.capacityUnavailable, error: GemmaClassificationError.inferenceCapacityUnavailable)
        }
        let error = runnerFailure("The local model could not complete this request.")
        return invoked ? .invokedFailure(error) : .notInvoked(.preflightFailed, error: error)
    }

    private nonisolated static func runnerFailure(_ description: String) -> GemmaClassificationError {
        .generationFailed(description)
    }
}

final class LocalGGUFProcessAdmission: Sendable {
    static let shared = LocalGGUFProcessAdmission()
    private let reservation = Mutex<UUID?>(nil)

    func reserve() -> UUID? {
        reservation.withLock { value in
            guard value == nil else { return nil }
            let token = UUID()
            value = token
            return token
        }
    }

    func release(_ token: UUID) {
        reservation.withLock { value in if value == token { value = nil } }
    }
}

private final class LocalGGUFProcessInvocation: Sendable {
    private struct State: Sendable {
        var cancelled = false
        var completed = false
        var waiters: [CheckedContinuation<Void, Never>] = []
    }
    private let state = Mutex(State())
    var isCancelled: Bool { state.withLock { $0.cancelled } }
    func cancel() { state.withLock { $0.cancelled = true } }
    func finish() {
        let waiters = state.withLock { value in
            value.completed = true
            let waiters = value.waiters
            value.waiters.removeAll()
            return waiters
        }
        for waiter in waiters { waiter.resume() }
    }
    func waitForCompletion() async {
        await withCheckedContinuation { continuation in
            let completed = state.withLock { value in
                if value.completed { return true }
                value.waiters.append(continuation)
                return false
            }
            if completed { continuation.resume() }
        }
    }
}

/// Keeps complete correlated markers even when later frames fail validation.
struct LocalGGUFEventStream {
    private var pending = Data()
    private var sequence: LocalModelRunnerEventSequence
    private let request: LocalModelRunnerRequest
    private(set) var modelWasInvoked = false
    var terminalEvent: LocalModelRunnerEvent? { sequence.terminalEvent }

    init(request: LocalModelRunnerRequest) throws {
        self.request = request
        sequence = try LocalModelRunnerEventSequence(request: request)
    }

    mutating func append(_ data: Data) throws {
        pending.append(data)
        var failure: (any Error)?
        while let newline = pending.firstIndex(of: 10) {
            let line = Data(pending.prefix(through: newline))
            pending.removeSubrange(...newline)
            do {
                let event = try LocalModelRunnerEvent.decodeLine(line)
                try event.validate(for: request)
                if event.kind == .invoking, event.sequence == 1 { modelWasInvoked = true }
                try sequence.accept(event)
            } catch {
                if failure == nil { failure = error }
            }
        }
        guard pending.count <= LocalModelRunnerContract.maximumEncodedEventBytes else {
            pending.removeAll(keepingCapacity: false)
            throw GemmaClassificationError.invalidModelOutput("The local model event exceeded its wire limit.")
        }
        if let failure { throw failure }
    }

    mutating func finish() throws {
        guard pending.isEmpty else {
            throw GemmaClassificationError.invalidModelOutput("The local model returned an incomplete event frame.")
        }
        try sequence.validateCompletion()
    }
}
