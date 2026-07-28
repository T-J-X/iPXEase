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
    private var recentOutput = ""

    public init() {}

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

        let output = Pipe()
        let child = Process()
        child.executableURL = configuration.executableURL
        child.arguments = configuration.arguments
        child.currentDirectoryURL = configuration.workingDirectory
        child.standardOutput = output
        child.standardError = output
        recentOutput = ""
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            let text = String(decoding: data, as: UTF8.self)
            Task { await self?.append(text) }
        }
        do {
            try child.run()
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
                output.fileHandleForReading.readabilityHandler = nil
                if let ledgerURL = configuration.ownershipLedgerURL { try? OwnedProcessLedger.remove(at: ledgerURL) }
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
            output.fileHandleForReading.readabilityHandler = nil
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
        guard let process else { return }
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
                throw ServiceError.commandFailed(executable: process.executableURL?.path ?? "child", status: -1, message: "Could not terminate child PID \(pid).")
            }
            let killDeadline = clock.now.advanced(by: .seconds(2))
            while process.isRunning && clock.now < killDeadline {
                try? await Task.sleep(for: .milliseconds(25))
            }
        }
        guard !process.isRunning else {
            throw ServiceError.commandFailed(executable: process.executableURL?.path ?? "child", status: -1, message: "Child process did not exit after SIGKILL.")
        }
        process.waitUntilExit()
        if let ledgerURL = ownershipLedgerURL {
            try OwnedProcessLedger.remove(at: ledgerURL)
        }
        pipe?.fileHandleForReading.readabilityHandler = nil
        self.process = nil
        pipe = nil
        ownershipLedgerURL = nil
    }

    public func capturedOutput() -> String { recentOutput }

    private func append(_ text: String) {
        recentOutput.append(text)
        if recentOutput.utf8.count > 256 * 1_024 {
            recentOutput = String(recentOutput.suffix(128 * 1_024))
        }
    }

}
