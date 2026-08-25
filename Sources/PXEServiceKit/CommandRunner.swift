import Darwin
import Foundation

public struct CommandResult: Sendable, Equatable {
    public var status: Int32
    public var standardOutput: Data
    public var standardError: Data

    public init(status: Int32, standardOutput: Data, standardError: Data) {
        self.status = status
        self.standardOutput = standardOutput
        self.standardError = standardError
    }

    public var outputString: String {
        String(decoding: standardOutput, as: UTF8.self)
    }

    public var errorString: String {
        String(decoding: standardError, as: UTF8.self)
    }
}

public protocol CommandRunning: Sendable {
    func run(executable: URL, arguments: [String], timeout: Duration) async throws -> CommandResult
}

/// A command runner variant that can provide secret input without placing it
/// in the child command line or the process list.
public protocol CommandRunningWithStandardInput: CommandRunning {
    func run(
        executable: URL,
        arguments: [String],
        standardInput: Data,
        timeout: Duration
    ) async throws -> CommandResult
}

/// Runs a fixed executable directly. It never invokes a shell, expands variables, or interprets arguments.
public actor FoundationCommandRunner: CommandRunning, CommandRunningWithStandardInput {
    public let maximumCapturedBytes: Int

    public init(maximumCapturedBytes: Int = 2 * 1_024 * 1_024) {
        self.maximumCapturedBytes = max(4_096, maximumCapturedBytes)
    }

    public func run(
        executable: URL,
        arguments: [String],
        timeout: Duration = .seconds(15)
    ) async throws -> CommandResult {
        try await execute(
            executable: executable,
            arguments: arguments,
            standardInput: nil,
            timeout: timeout
        )
    }

    public func run(
        executable: URL,
        arguments: [String],
        standardInput: Data,
        timeout: Duration = .seconds(15)
    ) async throws -> CommandResult {
        try await execute(
            executable: executable,
            arguments: arguments,
            standardInput: standardInput,
            timeout: timeout
        )
    }

    private func execute(
        executable: URL,
        arguments: [String],
        standardInput: Data?,
        timeout: Duration
    ) async throws -> CommandResult {
        guard executable.isFileURL, executable.path.hasPrefix("/"), !executable.path.contains("\0") else {
            throw ServiceError.invalidConfiguration("Commands require an absolute executable path.")
        }
        guard FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw ServiceError.invalidConfiguration("Executable is missing or not executable: \(executable.path)")
        }
        guard arguments.allSatisfy({ !$0.contains("\0") }) else {
            throw ServiceError.invalidConfiguration("Command arguments may not contain NUL bytes.")
        }

        let captureLimit = maximumCapturedBytes
        let cancellation = CommandCancellationBox()
        return try await withTaskCancellationHandler {
            let temporaryDirectory = FileManager.default.temporaryDirectory
                .appendingPathComponent("PXEStudio-Command-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: temporaryDirectory) }

            let stdoutURL = temporaryDirectory.appendingPathComponent("stdout")
            let stderrURL = temporaryDirectory.appendingPathComponent("stderr")
            FileManager.default.createFile(atPath: stdoutURL.path, contents: nil)
            FileManager.default.createFile(atPath: stderrURL.path, contents: nil)
            let stdoutHandle = try FileHandle(forWritingTo: stdoutURL)
            let stderrHandle = try FileHandle(forWritingTo: stderrURL)
            defer {
                try? stdoutHandle.close()
                try? stderrHandle.close()
            }

            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            process.standardOutput = stdoutHandle
            process.standardError = stderrHandle
            let inputPipe: Pipe?
            if standardInput != nil {
                let pipe = Pipe()
                inputPipe = pipe
                process.standardInput = pipe
            } else {
                inputPipe = nil
            }
            try process.run()
            cancellation.register(process.processIdentifier)
            defer { cancellation.clear() }

            if let standardInput, let inputPipe {
                var input = standardInput
                defer {
                    input.resetBytes(in: input.startIndex..<input.endIndex)
                    try? inputPipe.fileHandleForWriting.close()
                }
                do {
                    try inputPipe.fileHandleForWriting.write(contentsOf: input)
                    try inputPipe.fileHandleForWriting.close()
                } catch {
                    try Self.terminateAndReap(process, executable: executable)
                    throw error
                }
            }

            let timeoutSeconds = max(0.1, timeout.timeInterval)
            let deadline = Date().addingTimeInterval(timeoutSeconds)
            do {
                while process.isRunning && Date() < deadline {
                    try Task.checkCancellation()
                    try await Task.sleep(for: .milliseconds(25))
                }
            } catch {
                try Self.terminateAndReap(process, executable: executable)
                throw error
            }
            if process.isRunning {
                try Self.terminateAndReap(process, executable: executable)
                throw ServiceError.commandTimedOut(executable: executable.path)
            }
            cancellation.clear()
            try stdoutHandle.synchronize()
            try stderrHandle.synchronize()

            return CommandResult(
                status: process.terminationStatus,
                standardOutput: try Self.readPrefix(of: stdoutURL, maximumBytes: captureLimit),
                standardError: try Self.readPrefix(of: stderrURL, maximumBytes: captureLimit)
            )
        } onCancel: {
            cancellation.cancel()
        }
    }

    private nonisolated static func readPrefix(of url: URL, maximumBytes: Int) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try handle.read(upToCount: maximumBytes) ?? Data()
    }

    private nonisolated static func terminateAndReap(_ process: Process, executable: URL) throws {
        guard process.isRunning else {
            return
        }
        let pid = process.processIdentifier
        guard pid > 1 else {
            throw ServiceError.commandFailed(executable: executable.path, status: -1, message: "Invalid child PID.")
        }
        if kill(pid, SIGTERM) != 0, errno != ESRCH {
            throw ServiceError.commandFailed(executable: executable.path, status: -1, message: "Could not terminate child PID \(pid).")
        }
        wait(process, seconds: 1)
        if process.isRunning {
            if kill(pid, SIGINT) != 0, errno != ESRCH {
                throw ServiceError.commandFailed(executable: executable.path, status: -1, message: "Could not interrupt child PID \(pid).")
            }
            wait(process, seconds: 1)
        }
        if process.isRunning {
            if kill(pid, SIGKILL) != 0, errno != ESRCH {
                throw ServiceError.commandFailed(executable: executable.path, status: -1, message: "Could not kill child PID \(pid).")
            }
            wait(process, seconds: 2)
        }
        guard !process.isRunning else {
            throw ServiceError.commandFailed(executable: executable.path, status: -1, message: "Child PID \(pid) survived SIGKILL.")
        }
    }

    private nonisolated static func wait(_ process: Process, seconds: TimeInterval) {
        let deadline = Date().addingTimeInterval(seconds)
        while process.isRunning && Date() < deadline { usleep(25_000) }
    }
}

private final class CommandCancellationBox: @unchecked Sendable {
    private let lock = NSLock()
    private var processIdentifier: Int32?
    private var isCancelled = false

    func register(_ processIdentifier: Int32) {
        let shouldTerminate = lock.withLock { () -> Bool in
            self.processIdentifier = processIdentifier
            return isCancelled
        }
        if shouldTerminate, processIdentifier > 1 { _ = kill(processIdentifier, SIGTERM) }
    }

    func cancel() {
        let processIdentifier = lock.withLock { () -> Int32? in
            isCancelled = true
            return self.processIdentifier
        }
        if let processIdentifier, processIdentifier > 1 { _ = kill(processIdentifier, SIGTERM) }
    }

    func clear() {
        lock.withLock { processIdentifier = nil }
    }
}

private extension Duration {
    var timeInterval: TimeInterval {
        let components = self.components
        return TimeInterval(components.seconds) + TimeInterval(components.attoseconds) / 1e18
    }
}
