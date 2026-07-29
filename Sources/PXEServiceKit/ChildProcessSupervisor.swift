import Darwin
import Foundation

public struct ChildProcessConfiguration: Sendable, Equatable {
    public var executableURL: URL
    public var arguments: [String]
    public var workingDirectory: URL?
    public var ownershipLedgerURL: URL?

    public init(
        executableURL: URL,
        arguments: [String],
        workingDirectory: URL? = nil,
        ownershipLedgerURL: URL? = nil
    ) {
        self.executableURL = executableURL
        self.arguments = arguments
        self.workingDirectory = workingDirectory
        self.ownershipLedgerURL = ownershipLedgerURL
    }
}

private final class BoundedChildProcessOutputIngress: @unchecked Sendable {
    private static let maximumChunkByteCount = 16 * 1_024
    private let continuation: AsyncStream<Data>.Continuation
    private let lock = NSLock()
    private var droppedChunkCount = 0

    init(continuation: AsyncStream<Data>.Continuation) {
        self.continuation = continuation
    }

    func yield(_ data: Data) {
        let bounded: Data
        if data.count > Self.maximumChunkByteCount {
            bounded = Data(data.suffix(Self.maximumChunkByteCount))
            lock.withLock { droppedChunkCount += 1 }
        } else {
            bounded = data
        }
        if case .dropped = continuation.yield(bounded) {
            lock.withLock { droppedChunkCount += 1 }
        }
    }

    func takeDroppedChunkCount() -> Int {
        lock.withLock {
            defer { droppedChunkCount = 0 }
            return droppedChunkCount
        }
    }

    func finish() { continuation.finish() }
}

struct ChildProcessOutputFramer: Sendable {
    static let maximumPendingByteCount = 64 * 1_024
    private var pending = Data()
    private var discardingUntilNewline = false

    mutating func ingest(_ incoming: Data, streamLoss: Bool = false) -> [String] {
        var data = incoming
        var lines: [String] = []
        if streamLoss {
            pending.removeAll(keepingCapacity: true)
            discardingUntilNewline = true
            lines.append("[child output dropped before telemetry parsing]\n")
        }
        if discardingUntilNewline {
            guard let newline = data.firstIndex(of: 0x0A) else { return lines }
            data = Data(data[data.index(after: newline)...])
            discardingUntilNewline = false
        }
        pending.append(data)
        while let newline = pending.firstIndex(of: 0x0A) {
            let end = pending.index(after: newline)
            lines.append(String(decoding: pending[..<end], as: UTF8.self))
            pending.removeSubrange(..<end)
        }
        if pending.count > Self.maximumPendingByteCount {
            pending.removeAll(keepingCapacity: true)
            discardingUntilNewline = true
            lines.append("[oversized child output line dropped before telemetry parsing]\n")
        }
        return lines
    }

    mutating func finish(streamLoss: Bool = false) -> [String] {
        var lines = streamLoss ? ["[child output dropped before telemetry parsing]\n"] : []
        if !discardingUntilNewline, !pending.isEmpty {
            lines.append(String(decoding: pending, as: UTF8.self))
        }
        pending.removeAll(keepingCapacity: false)
        discardingUntilNewline = false
        return lines
    }
}

public actor ChildProcessSupervisor {
    private var process: Process?
    private var pipe: Pipe?
    private var ownershipLedgerURL: URL?
    private var outputIngress: BoundedChildProcessOutputIngress?
    private var outputReaderTask: Task<Void, Never>?
    private var outputDrainTask: Task<Void, Never>?
    private var outputFramer = ChildProcessOutputFramer()
    private var recentOutput = ""
    private let telemetryHandler: (@Sendable (HTTPTransferTelemetryRecord) -> Void)?

    public init(
        telemetryHandler: (@Sendable (HTTPTransferTelemetryRecord) -> Void)? = nil
    ) {
        self.telemetryHandler = telemetryHandler
    }

    public var isRunning: Bool { process?.isRunning == true }

    public var processIdentifier: Int32? { process?.processIdentifier }

    public func observation(at date: Date = Date()) -> SupervisedProcessObservation {
        let running = process?.isRunning == true
        return SupervisedProcessObservation(
            processIdentifier: process?.processIdentifier,
            isRunning: running,
            terminationStatus: process.flatMap { running ? nil : $0.terminationStatus },
            capturedOutput: recentOutput,
            observedAt: date
        )
    }

    public func start(_ configuration: ChildProcessConfiguration) async throws {
        guard !isRunning else { throw ServiceError.serviceAlreadyRunning }
        guard configuration.executableURL.isFileURL,
              FileManager.default.isExecutableFile(atPath: configuration.executableURL.path),
              configuration.arguments.allSatisfy({ !$0.contains("\0") }) else {
            throw ServiceError.invalidConfiguration("The child process configuration is invalid.")
        }
        if let directory = configuration.workingDirectory {
            var isDirectory: ObjCBool = false
            guard directory.isFileURL,
                  FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else {
                throw ServiceError.invalidConfiguration("The child process working directory is invalid.")
            }
        }
        if let previous = process {
            previous.waitUntilExit()
            await finishOutputCapture()
            if let ownershipLedgerURL { try? OwnedProcessLedger.remove(at: ownershipLedgerURL) }
            process = nil
            pipe = nil
            ownershipLedgerURL = nil
        } else if outputReaderTask != nil || outputDrainTask != nil {
            await finishOutputCapture()
            pipe = nil
        }

        let output = Pipe()
        let child = Process()
        child.executableURL = configuration.executableURL
        child.arguments = configuration.arguments
        child.currentDirectoryURL = configuration.workingDirectory
        child.standardOutput = output
        child.standardError = output
        recentOutput = ""
        outputFramer = ChildProcessOutputFramer()
        let (outputStream, continuation) = AsyncStream<Data>.makeStream(
            bufferingPolicy: .bufferingNewest(32)
        )
        let ingress = BoundedChildProcessOutputIngress(continuation: continuation)
        outputIngress = ingress
        outputDrainTask = Task { [weak self] in
            for await data in outputStream {
                await self?.consumeOutput(data, ingress: ingress)
            }
            await self?.flushOutput(ingress: ingress)
        }
        let readingHandle = output.fileHandleForReading
        outputReaderTask = Task.detached {
            defer { ingress.finish() }
            while true {
                let data = readingHandle.availableData
                guard !data.isEmpty else { return }
                ingress.yield(data)
            }
        }
        do {
            try child.run()
            output.fileHandleForWriting.closeFile()
            process = child
            pipe = output
            ownershipLedgerURL = configuration.ownershipLedgerURL
            if let ledgerURL = configuration.ownershipLedgerURL {
                try OwnedProcessLedger.record(
                    process: child,
                    role: "http",
                    executable: configuration.executableURL,
                    at: ledgerURL
                )
            }
            try await Task.sleep(for: .milliseconds(100))
            guard child.isRunning else {
                child.waitUntilExit()
                await finishOutputCapture()
                if let ledgerURL = configuration.ownershipLedgerURL {
                    try? OwnedProcessLedger.remove(at: ledgerURL)
                }
                process = nil
                pipe = nil
                ownershipLedgerURL = nil
                throw ServiceError.commandFailed(
                    executable: configuration.executableURL.path,
                    status: child.terminationStatus,
                    message: recentOutput
                )
            }
        } catch {
            var cleanupError: Error?
            if process === child {
                do { try await stop(grace: .seconds(1)) }
                catch { cleanupError = error }
            }
            output.fileHandleForWriting.closeFile()
            await finishOutputCapture()
            if let cleanupError {
                throw ServiceError.commandFailed(
                    executable: configuration.executableURL.path,
                    status: -1,
                    message: "Startup failed: \(error.localizedDescription). Cleanup failed: \(cleanupError.localizedDescription)"
                )
            }
            throw error
        }
    }

    public func stop(grace: Duration = .seconds(3)) async throws {
        guard let process else {
            await finishOutputCapture()
            return
        }
        let clock = ContinuousClock()
        if process.isRunning {
            process.terminate()
            let deadline = clock.now.advanced(by: grace)
            while process.isRunning && clock.now < deadline {
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
        if process.isRunning {
            process.interrupt()
            let interruptDeadline = clock.now.advanced(by: .seconds(1))
            while process.isRunning && clock.now < interruptDeadline {
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
        if process.isRunning {
            let pid = process.processIdentifier
            guard pid > 1, kill(pid, SIGKILL) == 0 || errno == ESRCH else {
                throw ServiceError.commandFailed(
                    executable: process.executableURL?.path ?? "child",
                    status: -1,
                    message: "Could not terminate child PID \(pid)."
                )
            }
            let killDeadline = clock.now.advanced(by: .seconds(2))
            while process.isRunning && clock.now < killDeadline {
                try? await Task.sleep(for: .milliseconds(25))
            }
        }
        guard !process.isRunning else {
            throw ServiceError.commandFailed(
                executable: process.executableURL?.path ?? "child",
                status: -1,
                message: "Child process did not exit after SIGKILL."
            )
        }
        process.waitUntilExit()
        if let ledgerURL = ownershipLedgerURL { try OwnedProcessLedger.remove(at: ledgerURL) }
        await finishOutputCapture()
        self.process = nil
        pipe = nil
        ownershipLedgerURL = nil
    }

    public func capturedOutput() -> String { recentOutput }

    private func consumeOutput(_ data: Data, ingress: BoundedChildProcessOutputIngress) {
        let dropped = ingress.takeDroppedChunkCount()
        if dropped > 0 {
            telemetryHandler?(HTTPTransferTelemetryRecord(phase: .gap, droppedRecordCount: dropped))
        }
        for line in outputFramer.ingest(data, streamLoss: dropped > 0) { appendLine(line) }
    }

    private func flushOutput(ingress: BoundedChildProcessOutputIngress) {
        let dropped = ingress.takeDroppedChunkCount()
        if dropped > 0 {
            telemetryHandler?(HTTPTransferTelemetryRecord(phase: .gap, droppedRecordCount: dropped))
        }
        for line in outputFramer.finish(streamLoss: dropped > 0) { appendLine(line) }
    }

    private func finishOutputCapture() async {
        pipe?.fileHandleForWriting.closeFile()
        if let outputReaderTask {
            await outputReaderTask.value
        } else {
            outputIngress?.finish()
        }
        if let outputDrainTask { await outputDrainTask.value }
        outputReaderTask = nil
        outputDrainTask = nil
        outputIngress = nil
    }

    private func appendLine(_ line: String) {
        if line.hasPrefix(HTTPTransferTelemetryRecord.linePrefix) {
            do {
                guard let record = try HTTPTransferTelemetryRecord.decodeTelemetryLine(
                    line.trimmingCharacters(in: .newlines)
                ) else { return }
                telemetryHandler?(record)
            } catch {
                appendOrdinaryOutput("[invalid HTTP telemetry record dropped]\n")
            }
            return
        }
        appendOrdinaryOutput(line)
    }

    private func appendOrdinaryOutput(_ text: String) {
        recentOutput.append(text)
        if recentOutput.utf8.count > 256 * 1_024 {
            recentOutput = String(decoding: Data(recentOutput.utf8).suffix(128 * 1_024), as: UTF8.self)
        }
    }
}
