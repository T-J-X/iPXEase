import Darwin
import Dispatch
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
        let cancellation = CommandProcessTreeTracker()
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
            let termination = ProcessTerminationLatch()
            process.executableURL = executable
            process.arguments = arguments
            process.standardOutput = stdoutHandle
            process.standardError = stderrHandle
            process.terminationHandler = { _ in
                termination.signal()
            }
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
                    try Self.terminateAndReap(
                        process,
                        executable: executable,
                        processTree: cancellation
                    )
                    throw error
                }
            }

            let timeoutSeconds = max(0.1, timeout.timeInterval)
            let timeoutMilliseconds = Int(
                min(Double(Int.max), ceil(timeoutSeconds * 1_000))
            )
            do {
                let didTerminate = await termination.wait(
                    for: .milliseconds(timeoutMilliseconds)
                )
                try Task.checkCancellation()
                if !didTerminate, !termination.hasTerminated {
                    try Self.terminateAndReap(
                        process,
                        executable: executable,
                        processTree: cancellation
                    )
                    throw ServiceError.commandTimedOut(executable: executable.path)
                }
            } catch {
                try Self.terminateAndReap(
                    process,
                    executable: executable,
                    processTree: cancellation
                )
                throw error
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

    private nonisolated static func terminateAndReap(
        _ process: Process,
        executable: URL,
        processTree: CommandProcessTreeTracker
    ) throws {
        let pid = process.processIdentifier
        guard pid > 1 else {
            throw ServiceError.commandFailed(executable: executable.path, status: -1, message: "Invalid child PID.")
        }
        processTree.register(pid)
        processTree.captureDescendants()
        guard process.isRunning || !processTree.livingProcesses().isEmpty else { return }

        for (signal, seconds) in [(SIGTERM, 1.0), (SIGINT, 1.0), (SIGKILL, 2.0)] {
            processTree.captureDescendants()
            processTree.signalLivingProcesses(signal)
            wait(process, processTree: processTree, seconds: seconds)
            if !process.isRunning, processTree.livingProcesses().isEmpty { return }
        }

        let survivors = processTree.livingProcesses()
            .map(\.processIdentifier)
            .sorted()
            .map(String.init)
            .joined(separator: ",")
        guard !process.isRunning, survivors.isEmpty else {
            let detail = survivors.isEmpty ? String(pid) : survivors
            throw ServiceError.commandFailed(
                executable: executable.path,
                status: -1,
                message: "Command process tree survived SIGKILL (PIDs: \(detail))."
            )
        }
    }

    private nonisolated static func wait(
        _ process: Process,
        processTree: CommandProcessTreeTracker,
        seconds: TimeInterval
    ) {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if !process.isRunning, processTree.livingProcesses().isEmpty { return }
            usleep(25_000)
        }
    }
}

/// A one-shot child termination event that does not depend on repeatedly
/// polling Foundation's `Process.isRunning`. The latter can lag behind child
/// exit under the Xcode 27 app-host runtime. Cancellation wakes the waiter;
/// the command runner then performs its existing bounded terminate-and-reap.
final class ProcessTerminationLatch: @unchecked Sendable {
    private let lock = NSLock()
    private var didTerminate = false
    private var waitCancelled = false
    private var waiter: CheckedContinuation<Bool, Never>?
    private var timeoutWorkItem: DispatchWorkItem?

    func signal() {
        resolve(terminated: true, cancelled: false)
    }

    func wait(for timeout: DispatchTimeInterval) async -> Bool {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                lock.lock()
                if didTerminate {
                    lock.unlock()
                    continuation.resume(returning: true)
                    return
                }
                if waitCancelled {
                    lock.unlock()
                    continuation.resume(returning: false)
                    return
                }
                precondition(waiter == nil)
                waiter = continuation
                let timeoutWorkItem = DispatchWorkItem { [weak self] in
                    self?.resolve(terminated: false, cancelled: false)
                }
                self.timeoutWorkItem = timeoutWorkItem
                lock.unlock()

                DispatchQueue.global(qos: .utility).asyncAfter(
                    deadline: .now() + timeout,
                    execute: timeoutWorkItem
                )
            }
        } onCancel: {
            self.resolve(terminated: false, cancelled: true)
        }
    }

    var hasTerminated: Bool {
        lock.withLock { didTerminate }
    }

    private func resolve(terminated: Bool, cancelled: Bool) {
        let resolved = lock.withLock { () -> (CheckedContinuation<Bool, Never>?, DispatchWorkItem?) in
            if terminated { didTerminate = true }
            if cancelled { waitCancelled = true }
            let continuation = waiter
            let timeoutWorkItem = self.timeoutWorkItem
            waiter = nil
            self.timeoutWorkItem = nil
            return (continuation, timeoutWorkItem)
        }
        resolved.1?.cancel()
        resolved.0?.resume(returning: terminated)
    }
}

/// Retains kernel start identities for the direct child and every observed
/// descendant. Wrapper processes can exit before their work does; retaining
/// these identities lets timeout and cancellation cleanup finish the exact
/// launched tree without ever signalling a reused PID.
private final class CommandProcessTreeTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var rootProcess: CommandProcessIdentity?
    private var trackedProcesses: [Int32: CommandProcessIdentity] = [:]
    private var isCancelled = false

    func register(_ processIdentifier: Int32) {
        guard processIdentifier > 1,
              let identity = CommandProcessTree.identity(of: processIdentifier, depth: 0) else { return }
        let shouldTerminate = lock.withLock { () -> Bool in
            if rootProcess == nil {
                rootProcess = identity
                trackedProcesses[processIdentifier] = identity
            }
            return isCancelled
        }
        captureDescendants()
        if shouldTerminate { signalLivingProcesses(SIGTERM) }
    }

    func cancel() {
        let hasRootProcess = lock.withLock { () -> Bool in
            isCancelled = true
            return rootProcess != nil
        }
        guard hasRootProcess else { return }
        captureDescendants()
        signalLivingProcesses(SIGTERM)
    }

    func clear() {
        lock.withLock {
            rootProcess = nil
            trackedProcesses.removeAll(keepingCapacity: false)
        }
    }

    func captureDescendants() {
        guard let root = lock.withLock({ rootProcess }) else { return }
        let snapshot = CommandProcessTree.snapshot(root: root)
        guard !snapshot.isEmpty else { return }
        lock.withLock {
            guard rootProcess?.matchesIdentity(of: root) == true else { return }
            for process in snapshot {
                if let existing = trackedProcesses[process.processIdentifier],
                   existing.matchesIdentity(of: process) {
                    trackedProcesses[process.processIdentifier] = process.depth > existing.depth
                        ? process
                        : existing
                } else {
                    trackedProcesses[process.processIdentifier] = process
                }
            }
        }
    }

    func livingProcesses() -> [CommandProcessIdentity] {
        let tracked = lock.withLock { Array(trackedProcesses.values) }
        return tracked.filter(CommandProcessTree.matches)
    }

    func signalLivingProcesses(_ signal: Int32) {
        let living = livingProcesses().sorted {
            if $0.depth != $1.depth { return $0.depth > $1.depth }
            return $0.processIdentifier > $1.processIdentifier
        }
        for process in living {
            guard CommandProcessTree.matches(process) else { continue }
            _ = kill(process.processIdentifier, signal)
        }
    }
}

private struct CommandProcessIdentity: Sendable, Equatable {
    let processIdentifier: Int32
    let parentProcessIdentifier: Int32
    let startTimeSeconds: UInt64
    let startTimeMicroseconds: UInt64
    let depth: Int

    func matchesIdentity(of other: Self) -> Bool {
        processIdentifier == other.processIdentifier
            && startTimeSeconds == other.startTimeSeconds
            && startTimeMicroseconds == other.startTimeMicroseconds
    }
}

private enum CommandProcessTree {
    static func identity(of processIdentifier: Int32, depth: Int) -> CommandProcessIdentity? {
        guard processIdentifier > 1 else { return nil }
        var info = proc_bsdinfo()
        let infoSize = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(
            processIdentifier,
            PROC_PIDTBSDINFO,
            0,
            &info,
            infoSize
        ) == infoSize else { return nil }
        return CommandProcessIdentity(
            processIdentifier: processIdentifier,
            parentProcessIdentifier: Int32(bitPattern: info.pbi_ppid),
            startTimeSeconds: info.pbi_start_tvsec,
            startTimeMicroseconds: info.pbi_start_tvusec,
            depth: depth
        )
    }

    static func matches(_ expected: CommandProcessIdentity) -> Bool {
        guard let current = identity(of: expected.processIdentifier, depth: expected.depth) else { return false }
        return current.matchesIdentity(of: expected)
    }

    static func snapshot(root: CommandProcessIdentity) -> [CommandProcessIdentity] {
        guard matches(root) else { return [] }
        var snapshot = [root]
        var visited = Set([root.processIdentifier])
        var pending = [root]
        while let parent = pending.popLast() {
            for childPID in childProcessIdentifiers(of: parent.processIdentifier) {
                guard visited.insert(childPID).inserted,
                      let child = identity(of: childPID, depth: parent.depth + 1),
                      child.parentProcessIdentifier == parent.processIdentifier else { continue }
                snapshot.append(child)
                pending.append(child)
            }
        }
        return snapshot
    }

    private static func childProcessIdentifiers(of parentPID: Int32) -> [Int32] {
        let processIdentifierSize = MemoryLayout<pid_t>.stride
        let requiredBytes = proc_listchildpids(parentPID, nil, 0)
        guard requiredBytes > 0 else { return [] }
        let capacity = Int(requiredBytes) / processIdentifierSize + 16
        var processIdentifiers = [pid_t](repeating: 0, count: capacity)
        let populatedCount = processIdentifiers.withUnsafeMutableBytes { buffer in
            proc_listchildpids(parentPID, buffer.baseAddress, Int32(buffer.count))
        }
        guard populatedCount > 0 else { return [] }
        // With a nil buffer libproc reports required bytes; with a populated
        // buffer it reports the number of PIDs written.
        return processIdentifiers
            .prefix(min(Int(populatedCount), processIdentifiers.count))
            .filter { $0 > 1 }
    }
}

private extension Duration {
    var timeInterval: TimeInterval {
        let components = self.components
        return TimeInterval(components.seconds) + TimeInterval(components.attoseconds) / 1e18
    }
}
