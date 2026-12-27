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

public actor ChildProcessSupervisor {
    private var process: Process?
    private var pipe: Pipe?
    private var ownershipLedgerURL: URL?
    private var outputIngress: AsyncStream<ProcessOutputChunk>.Continuation?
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
        if process != nil {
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
        let (outputStream, continuation) = ProcessOutputChunk.makeStream()
        outputIngress = continuation
        outputDrainTask = Task { [weak self] in
            var cursor = ProcessOutputChunk.Cursor()
            for await chunk in outputStream {
                let dropped = cursor.dropped(before: chunk)
                await self?.consumeOutput(chunk.data, dropped: dropped)
            }
            await self?.flushOutput()
        }
        let readingHandle = output.fileHandleForReading
        outputReaderTask = Task.detached {
            var reader = ProcessOutputChunk.Reader()
            defer { continuation.finish() }
            while true {
                let data = readingHandle.availableData
                guard !data.isEmpty else { return }
                continuation.yield(reader.chunk(data))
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
        if let ledgerURL = ownershipLedgerURL { try OwnedProcessLedger.remove(at: ledgerURL) }
        await finishOutputCapture()
        self.process = nil
        pipe = nil
        ownershipLedgerURL = nil
    }

    public func capturedOutput() -> String { recentOutput }

    private func consumeOutput(_ data: Data, dropped: Int) {
        if dropped > 0 {
            telemetryHandler?(HTTPTransferTelemetryRecord(phase: .gap, droppedRecordCount: dropped))
        }
        let lines = outputFramer.ingest(data, streamLoss: dropped > 0) { [telemetryHandler] in
            telemetryHandler?(HTTPTransferTelemetryRecord(phase: .gap, droppedRecordCount: 1))
        }
        for line in lines { appendLine(line) }
    }

    private func flushOutput() {
        for line in outputFramer.finish() { appendLine(line) }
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
        if line.utf8.starts(with: HTTPTransferTelemetryRecord.linePrefix.utf8) {
            do {
                guard let record = try HTTPTransferTelemetryRecord.decodeTelemetryLine(
                    line.trimmingCharacters(in: .newlines)
                ) else { return }
                telemetryHandler?(record)
            } catch {
                telemetryHandler?(HTTPTransferTelemetryRecord(phase: .gap, droppedRecordCount: 1))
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
