import Darwin
import Foundation

public struct LocalTestGuardianLaunch: Sendable {
    public let provider: ValidatedLocalTestClientProvider
    public let nonce: UUID
    public let maximumRuntimeSeconds: Int
    public let arguments: [String]
    public let workingDirectory: URL
    public init(provider: ValidatedLocalTestClientProvider, nonce: UUID, maximumRuntimeSeconds: Int,
                arguments: [String], workingDirectory: URL) {
        self.provider = provider; self.nonce = nonce; self.maximumRuntimeSeconds = maximumRuntimeSeconds
        self.arguments = arguments; self.workingDirectory = workingDirectory
    }
}

public struct LocalTestGuardianReady: Sendable, Equatable {
    public let nonce: UUID
    public let guardian: LocalTestClientProcessIdentity
    public let gatedChild: LocalTestClientProcessIdentity
}

public protocol LocalTestClientGuardianDriving: Sendable {
    func prepare(_ launch: LocalTestGuardianLaunch) async throws -> LocalTestGuardianReady
    func execute(nonce: UUID) async throws
    func stop() async throws
    func isRunning() async -> Bool
}

/// Kernel-observed birth includes microseconds. It is never read from argv.
enum LocalTestProcessObservation {
    static func identity(pid: Int32) throws -> LocalTestClientProcessIdentity {
        var info = proc_bsdinfo()
        let size = MemoryLayout<proc_bsdinfo>.size
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(size)) == Int32(size),
              info.pbi_status != UInt32(SZOMB) else {
            throw ServiceError.invalidConfiguration("The Test Boot process identity could not be observed.")
        }
        var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else {
            throw ServiceError.invalidConfiguration("The Test Boot process executable could not be observed.")
        }
        let value = LocalTestClientProcessIdentity(
            processIdentifier: pid, parentProcessIdentifier: Int32(info.pbi_ppid),
            effectiveUserIdentifier: info.pbi_uid, startTimeSeconds: info.pbi_start_tvsec,
            startTimeMicroseconds: info.pbi_start_tvusec,
            executablePath: String(decoding: path.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        )
        try value.validate()
        return value
    }
}

enum LocalTestGuardianProtocol {
    static func ready(_ line: String, nonce: UUID, owner: LocalTestClientProcessIdentity,
                      executablePath: String) throws -> LocalTestGuardianReady {
        let fields = try tokens(line)
        guard fields.count == 13, fields[0] == "READY", fields[1] == "1",
              UUID(uuidString: fields[2]) == nonce else { throw malformed() }
        func identity(_ offset: Int) throws -> LocalTestClientProcessIdentity {
            guard let pid = Int32(fields[offset]), let parent = Int32(fields[offset + 1]),
                  let uid = UInt32(fields[offset + 2]), let seconds = UInt64(fields[offset + 3]),
                  let micros = UInt64(fields[offset + 4]) else { throw malformed() }
            let result = LocalTestClientProcessIdentity(processIdentifier: pid, parentProcessIdentifier: parent,
                effectiveUserIdentifier: uid, startTimeSeconds: seconds, startTimeMicroseconds: micros,
                executablePath: executablePath)
            try result.validate()
            return result
        }
        let guardian = try identity(3), child = try identity(8)
        guard guardian.parentProcessIdentifier == owner.processIdentifier,
              child.parentProcessIdentifier == guardian.processIdentifier,
              guardian.effectiveUserIdentifier == owner.effectiveUserIdentifier,
              child.effectiveUserIdentifier == owner.effectiveUserIdentifier,
              guardian.processIdentifier != child.processIdentifier else { throw malformed() }
        return LocalTestGuardianReady(nonce: nonce, guardian: guardian, gatedChild: child)
    }
    static func executed(_ line: String, ready: LocalTestGuardianReady) throws {
        let fields = try tokens(line)
        guard fields.count == 4, fields[0] == "EXECUTED", fields[1] == "1",
              UUID(uuidString: fields[2]) == ready.nonce,
              Int32(fields[3]) == ready.gatedChild.processIdentifier else { throw malformed() }
    }
    private static func tokens(_ line: String) throws -> [String] {
        guard line.utf8.count <= 512, !line.contains("\n"), !line.contains("\r"),
              !line.utf8.contains(0) else { throw malformed() }
        return line.components(separatedBy: "\t")
    }
    private static func malformed() -> ServiceError {
        .invalidConfiguration("The trusted Test Boot supervisor returned an invalid or stale response.")
    }
}

private final class LocalTestGuardianOutput: @unchecked Sendable {
    private let lock = NSLock()
    private var pending = Data()
    private var lines: [String] = []
    private var failure = false
    func append(_ bytes: Data) {
        lock.withLock {
            guard !failure else { return }
            pending.append(bytes)
            while let newline = pending.firstIndex(of: 10) {
                guard newline <= 512, lines.count < 64,
                      let line = String(data: pending[..<newline], encoding: .utf8) else {
                    failure = true; pending.removeAll(); lines.removeAll(); return
                }
                lines.append(line)
                pending.removeSubrange(...newline)
            }
            if pending.count > 512 { failure = true; pending.removeAll(); lines.removeAll() }
        }
    }
    func next() throws -> String? {
        try lock.withLock {
            guard !failure else {
                throw ServiceError.invalidConfiguration("The Test Boot supervisor output exceeded its protocol bound.")
            }
            return lines.isEmpty ? nil : lines.removeFirst()
        }
    }
}

/// The Process owns only the small, signed supervisor. QEMU is never executed
/// by a privileged process. Its pre-exec child is registered before Execute.
public actor LocalTestClientGuardian: LocalTestClientGuardianDriving {
    private var process: Process?
    private var input: Pipe?
    private var output: Pipe?
    private var source: DispatchSourceRead?
    private var ingress: LocalTestGuardianOutput?
    private var ready: LocalTestGuardianReady?
    private var stopTask: Task<Void, Error>?

    public init() {}

    public func prepare(_ launch: LocalTestGuardianLaunch) async throws -> LocalTestGuardianReady {
        guard process == nil, (5...14_400).contains(launch.maximumRuntimeSeconds) else {
            throw ServiceError.busy(retryAfterMilliseconds: 250)
        }
        let owner = try LocalTestProcessObservation.identity(pid: getpid())
        guard owner.effectiveUserIdentifier == geteuid(), geteuid() != 0 else {
            throw ServiceError.invalidConfiguration("Test Boot must run as the operator, without administrator privilege.")
        }
        let child = Process(), command = Pipe(), reply = Pipe()
        child.executableURL = launch.provider.guardianURL
        child.arguments = ["--guardian", "--owner-pid", String(owner.processIdentifier),
            "--owner-start-seconds", String(owner.startTimeSeconds),
            "--owner-start-microseconds", String(owner.startTimeMicroseconds),
            "--nonce", launch.nonce.uuidString, "--gate-timeout-seconds", "30",
            "--maximum-runtime-seconds", String(launch.maximumRuntimeSeconds),
            "--provider-sha256", launch.provider.executableSHA256,
            "--provider-cdhash", launch.provider.codeDirectoryHashHex,
            "--", launch.provider.executableURL.path] + launch.arguments
        child.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "C", "LC_ALL": "C"]
        child.currentDirectoryURL = launch.workingDirectory
        child.standardInput = command; child.standardOutput = reply
        child.standardError = FileHandle.nullDevice
        let ingress = LocalTestGuardianOutput()
        let fd = reply.fileHandleForReading.fileDescriptor
        guard fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK) == 0 else {
            throw ServiceError.invalidConfiguration("The Test Boot supervisor reply pipe could not be bounded.")
        }
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: DispatchQueue(label: "dev.pxestudio.test-guardian-replies"))
        source.setEventHandler {
            var bytes = [UInt8](repeating: 0, count: 4096)
            for _ in 0..<4 {
                let count = Darwin.read(fd, &bytes, bytes.count)
                if count <= 0 { break }
                ingress.append(Data(bytes.prefix(count)))
            }
        }
        self.process = child; self.input = command; self.output = reply
        self.source = source; self.ingress = ingress
        source.resume()
        do {
            try child.run()
            try command.fileHandleForReading.close()
            try reply.fileHandleForWriting.close()
            let line = try await nextLine(timeout: .seconds(10))
            let observed = try LocalTestGuardianProtocol.ready(line, nonce: launch.nonce, owner: owner,
                executablePath: launch.provider.guardianURL.path)
            guard observed.guardian.processIdentifier == child.processIdentifier,
                  try LocalTestProcessObservation.identity(pid: observed.guardian.processIdentifier) == observed.guardian,
                  try LocalTestProcessObservation.identity(pid: observed.gatedChild.processIdentifier) == observed.gatedChild else {
                throw ServiceError.invalidConfiguration("The Test Boot supervisor's process chain changed before registration.")
            }
            ready = observed
            return observed
        } catch {
            // Retain the Process on cleanup failure: another launch is blocked.
            do { try await stop() } catch { throw error }
            throw error
        }
    }

    public func execute(nonce: UUID) async throws {
        guard let ready, ready.nonce == nonce else { throw ServiceError.leaseRejected }
        try Task.checkCancellation()
        try write("EXECUTE\t\(nonce.uuidString)\n")
        try LocalTestGuardianProtocol.executed(try await nextLine(timeout: .seconds(10)), ready: ready)
    }

    public func isRunning() -> Bool { process?.isRunning == true }

    public func stop() async throws {
        if let stopTask { return try await stopTask.value }
        let task = Task { try await self.cleanup() }
        stopTask = task
        do { try await task.value; stopTask = nil }
        catch { stopTask = nil; throw error }
    }

    private func cleanup() async throws {
        guard let process else { return }
        if process.isRunning, let ready { try? write("STOP\t\(ready.nonce.uuidString)\n") }
        try? input?.fileHandleForWriting.close()
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while process.isRunning, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
        guard !process.isRunning else {
            throw ServiceError.commandTimedOut(executable: "IPXease Test Boot supervisor cleanup")
        }
        if let source {
            await withCheckedContinuation { continuation in
                source.setCancelHandler { continuation.resume() }
                source.cancel()
            }
            self.source = nil
        }
        try? output?.fileHandleForReading.close()
        try? output?.fileHandleForWriting.close()
        try? input?.fileHandleForReading.close()
        try? input?.fileHandleForWriting.close()
        self.process = nil; output = nil; input = nil; ingress = nil; ready = nil
    }

    private func write(_ command: String) throws {
        guard command.utf8.count <= 512, let input else { throw ServiceError.serviceNotRunning }
        try input.fileHandleForWriting.write(contentsOf: Data(command.utf8))
    }

    private func nextLine(timeout: Duration) async throws -> String {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            if let line = try ingress?.next() { return line }
            guard process?.isRunning == true else { throw ServiceError.serviceNotRunning }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw ServiceError.commandTimedOut(executable: "IPXease Test Boot supervisor admission")
    }
}
