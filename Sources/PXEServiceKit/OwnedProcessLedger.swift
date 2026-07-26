import Darwin
import Foundation

public struct OwnedProcessRecord: Codable, Sendable, Equatable {
    public let role: String
    public let processIdentifier: Int32
    public let startTimeSeconds: UInt64
    public let executablePath: String
}

/// Crash-recovery ledger for independently running service children. A PID is
/// never signalled unless both its kernel start time and executable path still
/// match the root-owned record, preventing PID-reuse kills.
public enum OwnedProcessLedger {
    public static func record(
        process: Process,
        role: String,
        executable: URL,
        at ledgerURL: URL
    ) throws {
        let pid = process.processIdentifier
        guard pid > 1, let identity = identity(of: pid) else {
            throw ServiceError.commandFailed(
                executable: executable.path,
                status: -1,
                message: "Could not capture the child process identity."
            )
        }
        let expected = executable.standardizedFileURL.resolvingSymlinksInPath().path
        guard identity.executablePath == expected else {
            throw ServiceError.commandFailed(
                executable: executable.path,
                status: -1,
                message: "The launched executable identity did not match its configured path."
            )
        }
        let record = OwnedProcessRecord(
            role: role,
            processIdentifier: pid,
            startTimeSeconds: identity.startTimeSeconds,
            executablePath: expected
        )
        let directory = ledgerURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(record)
        try data.write(to: ledgerURL, options: [.atomic, .completeFileProtectionUnlessOpen])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: ledgerURL.path)
    }

    public static func remove(at ledgerURL: URL) throws {
        guard FileManager.default.fileExists(atPath: ledgerURL.path) else { return }
        try FileManager.default.removeItem(at: ledgerURL)
    }

    public static func cleanOrphan(
        at ledgerURL: URL,
        expectedRole: String,
        expectedExecutable: URL
    ) async throws {
        guard FileManager.default.fileExists(atPath: ledgerURL.path) else { return }
        let record = try JSONDecoder().decode(OwnedProcessRecord.self, from: Data(contentsOf: ledgerURL))
        let expectedPath = expectedExecutable.standardizedFileURL.resolvingSymlinksInPath().path
        guard record.role == expectedRole, record.processIdentifier > 1,
              record.executablePath == expectedPath else {
            throw ServiceError.invalidConfiguration("The child process ownership ledger is invalid.")
        }
        guard matches(record) else {
            // The process is gone or the PID was reused. It is safe to discard the
            // stale record, but never safe to signal the new occupant.
            try remove(at: ledgerURL)
            return
        }
        try await signalAndWait(record, signal: SIGTERM, timeout: .seconds(2))
        if matches(record) { try await signalAndWait(record, signal: SIGINT, timeout: .seconds(1)) }
        if matches(record) { try await signalAndWait(record, signal: SIGKILL, timeout: .seconds(2)) }
        guard !matches(record) else {
            throw ServiceError.commandFailed(
                executable: expectedPath,
                status: -1,
                message: "The orphaned \(expectedRole) process did not terminate after SIGKILL."
            )
        }
        try remove(at: ledgerURL)
    }

    private static func signalAndWait(
        _ record: OwnedProcessRecord,
        signal: Int32,
        timeout: Duration
    ) async throws {
        guard matches(record) else { return }
        guard kill(record.processIdentifier, signal) == 0 || errno == ESRCH else {
            throw ServiceError.commandFailed(
                executable: record.executablePath,
                status: -1,
                message: "Could not signal orphaned PID \(record.processIdentifier)."
            )
        }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while matches(record), clock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    private static func matches(_ record: OwnedProcessRecord) -> Bool {
        guard let current = identity(of: record.processIdentifier) else { return false }
        return current.startTimeSeconds == record.startTimeSeconds
            && current.executablePath == record.executablePath
    }

    private static func identity(of pid: Int32) -> (startTimeSeconds: UInt64, executablePath: String)? {
        var info = proc_bsdinfo()
        let infoSize = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, infoSize) == infoSize else { return nil }
        var pathBuffer = [CChar](repeating: 0, count: 4_096)
        guard proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count)) > 0 else { return nil }
        let bytes = pathBuffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        let path = URL(fileURLWithPath: String(decoding: bytes, as: UTF8.self))
            .standardizedFileURL.resolvingSymlinksInPath().path
        return (UInt64(info.pbi_start_tvsec), path)
    }
}
