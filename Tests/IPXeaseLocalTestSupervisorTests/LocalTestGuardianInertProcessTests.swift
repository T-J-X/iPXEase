import Darwin
import Foundation
import XCTest

/// Exercises the tiny gate and rejected nonregular provider. No QEMU, PXE,
/// vmnet, helper, source media, listener or installed app is used.
final class LocalTestGuardianInertProcessTests: XCTestCase {
    func testStopBeforeRegistrationReapsGateWithoutExecutingProvider() throws {
        let fixture = try GuardianInertFixture()
        defer { fixture.cleanup() }
        let ready = try fixture.readEvent(prefix: "READY", within: 3)
        try fixture.verifyGateStillSupervisor(ready)
        try fixture.send("STOP\t\(fixture.nonce)\n")
        let exit = try fixture.readEvent(prefix: "EXIT", within: 7)
        XCTAssertEqual(exit[3], ready[8])
        XCTAssertFalse(fixture.events.contains { $0.first == "EXECUTED" })
        try fixture.join(within: 2)
        XCTAssertTrue(fixture.gateHasExited)
    }

    func testControlEOFReapsUnregisteredGate() throws {
        let fixture = try GuardianInertFixture()
        defer { fixture.cleanup() }
        let ready = try fixture.readEvent(prefix: "READY", within: 3)
        try fixture.verifyGateStillSupervisor(ready)
        fixture.closeInput()
        _ = try fixture.readEvent(prefix: "EXIT", within: 7)
        try fixture.join(within: 2)
        XCTAssertTrue(fixture.gateHasExited)
        XCTAssertFalse(fixture.events.contains { $0.first == "EXECUTED" })
    }

    func testGateTimeoutExitsWithoutExecuteOrRegistration() throws {
        let fixture = try GuardianInertFixture(gateTimeout: 1)
        defer { fixture.cleanup() }
        let ready = try fixture.readEvent(prefix: "READY", within: 3)
        try fixture.verifyGateStillSupervisor(ready)
        _ = try fixture.readEvent(prefix: "EXIT", within: 7)
        try fixture.join(within: 2)
        XCTAssertTrue(fixture.gateHasExited)
        XCTAssertFalse(fixture.events.contains { $0.first == "EXECUTED" })
    }

    func testForeignExecuteNonceStopsGateAndCannotLoadProvider() throws {
        let fixture = try GuardianInertFixture()
        defer { fixture.cleanup() }
        let ready = try fixture.readEvent(prefix: "READY", within: 3)
        try fixture.verifyGateStillSupervisor(ready)
        try fixture.send("EXECUTE\t\(UUID().uuidString)\n")
        let failure = try fixture.readEvent(prefix: "FAIL", within: 3)
        XCTAssertEqual(failure[3], "protocol")
        _ = try fixture.readEvent(prefix: "EXIT", within: 7)
        try fixture.join(within: 2)
        XCTAssertTrue(fixture.gateHasExited)
        XCTAssertFalse(fixture.events.contains { $0.first == "EXECUTED" })
    }

    func testGuardianDeathBeforeRegistrationMakesTinyGateExit() throws {
        let fixture = try GuardianInertFixture()
        defer { fixture.cleanup() }
        let ready = try fixture.readEvent(prefix: "READY", within: 3)
        try fixture.verifyGateStillSupervisor(ready)
        try fixture.killGuardianBeforeExecution()
        try fixture.waitForGateExit(within: 3)
        try fixture.join(within: 2)
        XCTAssertTrue(fixture.gateHasExited)
        XCTAssertFalse(fixture.events.contains { $0.first == "EXECUTED" })
    }

    func testFIFOReplacementIsRejectedWithoutBlockingProviderOpen() throws {
        let directory = URL(fileURLWithPath: "/private/tmp")
            .appendingPathComponent("IPXease-Guardian-Fixture-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let provider = directory.appending(path: "never-executable-provider")
        try Data("inert provider fixture\n".utf8).write(to: provider)
        guard Darwin.chmod(provider.path, 0o700) == 0 else { throw POSIXError(.EIO) }
        let fixture = try GuardianInertFixture(providerURL: provider)
        defer { fixture.cleanup() }
        let ready = try fixture.readEvent(prefix: "READY", within: 3)
        try fixture.verifyGateStillSupervisor(ready)
        try FileManager.default.removeItem(at: provider)
        guard Darwin.mkfifo(provider.path, 0o600) == 0 else { throw POSIXError(.EIO) }
        // This deliberate Execute can reach only a FIFO, which is rejected
        // before hashing/signature/execution. No helper registration is claimed.
        try fixture.send("EXECUTE\t\(fixture.nonce)\n")
        let failure = try fixture.readEvent(prefix: "FAIL", within: 3)
        XCTAssertEqual(failure[3], "provider")
        XCTAssertEqual(failure[4], String(EINVAL))
        _ = try fixture.readEvent(prefix: "EXIT", within: 7)
        try fixture.join(within: 2)
        XCTAssertTrue(fixture.gateHasExited)
        XCTAssertFalse(fixture.events.contains { $0.first == "EXECUTED" })
    }
}

private final class GuardianInertFixture {
    let nonce = UUID().uuidString
    let process = Process()
    let input = Pipe()
    let output = Pipe()
    private var inputClosed = false
    private var pending = Data()
    private(set) var events: [[String]] = []
    private var gateIdentity: proc_bsdinfo?
    private let clock = ContinuousClock()
    private let supervisorURL: URL

    init(gateTimeout: Int = 30, providerURL: URL? = nil) throws {
        guard geteuid() != 0 else { throw XCTSkip("The supervisor deliberately rejects root.") }
        // Use the products directory of this test bundle, including custom
        // SwiftPM scratch paths and Xcode's current build layout.
        let products = Bundle(for: LocalTestGuardianInertProcessTests.self)
            .bundleURL.deletingLastPathComponent()
        supervisorURL = ProcessInfo.processInfo.environment["IPXEASE_GUARDIAN_TEST_EXECUTABLE"]
            .map { URL(fileURLWithPath: $0).resolvingSymlinksInPath() }
            ?? products.appendingPathComponent("IPXeaseLocalTestSupervisor").resolvingSymlinksInPath()
        guard FileManager.default.isExecutableFile(atPath: supervisorURL.path) else {
            throw XCTSkip("Build IPXeaseLocalTestSupervisor first or set IPXEASE_GUARDIAN_TEST_EXECUTABLE; native process tests were not run.")
        }
        let owner = try Self.identity(getpid())
        // Keep the physical spelling. Foundation rewrites existing /private
        // paths to /tmp or /var aliases; the native supervisor independently
        // requires the supplied provider path to match its realpath exactly.
        let provider = (providerURL ?? URL(fileURLWithPath: "/usr/bin/true")).path
        process.executableURL = supervisorURL
        process.arguments = [
            "--guardian", "--owner-pid", String(getpid()),
            "--owner-start-seconds", String(owner.pbi_start_tvsec),
            "--owner-start-microseconds", String(owner.pbi_start_tvusec),
            "--nonce", nonce, "--provider-sha256", String(repeating: "0", count: 64),
            "--provider-cdhash", String(repeating: "0", count: 40),
            "--gate-timeout-seconds", String(gateTimeout), "--maximum-runtime-seconds", "5",
            "--", provider, "-S", "-run-with", "exit-with-parent=on"
        ]
        process.environment = [:]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let flags = fcntl(output.fileHandleForReading.fileDescriptor, F_GETFL)
        guard flags >= 0, fcntl(output.fileHandleForReading.fileDescriptor, F_SETFL, flags | O_NONBLOCK) >= 0 else {
            throw FixtureError.observation
        }
        try process.run()
        do {
            try input.fileHandleForReading.close()
            try output.fileHandleForWriting.close()
        } catch {
            cleanup()
            throw error
        }
    }

    func verifyGateStillSupervisor(_ ready: [String]) throws {
        guard ready.count == 13, ready[1] == "1", ready[2] == nonce,
              let supervisorPID = Int32(ready[3]), supervisorPID == process.processIdentifier,
              let gatePID = Int32(ready[8]) else { throw FixtureError.protocolFailure }
        let info = try Self.identity(gatePID)
        gateIdentity = info
        XCTAssertEqual(info.pbi_ppid, UInt32(supervisorPID))
        XCTAssertEqual(info.pbi_uid, getuid())
        XCTAssertEqual(String(info.pbi_start_tvsec), ready[11])
        XCTAssertEqual(String(info.pbi_start_tvusec), ready[12])
    var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let count = path.withUnsafeMutableBufferPointer { proc_pidpath(gatePID, $0.baseAddress, UInt32($0.count)) }
        guard count > 0 else { throw FixtureError.observation }
        let actual = path.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        XCTAssertEqual(URL(fileURLWithPath: actual).resolvingSymlinksInPath(), supervisorURL)
    }

    func send(_ command: String) throws {
        guard !inputClosed else { throw FixtureError.protocolFailure }
        try input.fileHandleForWriting.write(contentsOf: Data(command.utf8))
    }
    func closeInput() {
        if !inputClosed { try? input.fileHandleForWriting.close(); inputClosed = true }
    }
    func readEvent(prefix: String, within seconds: Int64) throws -> [String] {
        let deadline = clock.now.advanced(by: .seconds(seconds))
        while clock.now < deadline {
            var bytes = [UInt8](repeating: 0, count: 1024)
            let count = bytes.withUnsafeMutableBytes { Darwin.read(output.fileHandleForReading.fileDescriptor, $0.baseAddress, $0.count) }
            if count > 0 { pending.append(contentsOf: bytes.prefix(count)) }
            else if count < 0, errno != EAGAIN, errno != EINTR { throw FixtureError.observation }
            while let newline = pending.firstIndex(of: 10) {
                let line = pending.prefix(upTo: newline)
                guard line.count < 512, let text = String(data: line, encoding: .utf8) else { throw FixtureError.protocolFailure }
                pending.removeSubrange(...newline)
                let event = text.components(separatedBy: "\t")
                events.append(event)
                guard event.count >= 3, event[1] == "1", event[2] == nonce else { throw FixtureError.protocolFailure }
                if event.first == prefix { return event }
            }
            guard pending.count < 512 else { throw FixtureError.protocolFailure }
            if count == 0, !process.isRunning { throw FixtureError.unexpectedExit }
            var entry = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
            _ = Darwin.poll(&entry, 1, 20)
        }
        throw FixtureError.timeout
    }
    func join(within seconds: Int64) throws {
        let deadline = clock.now.advanced(by: .seconds(seconds))
        while process.isRunning, clock.now < deadline {
            var entry = pollfd(fd: -1, events: 0, revents: 0)
            _ = Darwin.poll(&entry, 1, 20)
        }
        guard !process.isRunning else { throw FixtureError.timeout }
        process.waitUntilExit()
    }
    var gateHasExited: Bool {
        guard let expected = gateIdentity else { return events.contains { $0.first == "EXIT" } }
        guard let observed = try? Self.identity(Int32(expected.pbi_pid)) else { return true }
        return observed.pbi_start_tvsec != expected.pbi_start_tvsec || observed.pbi_start_tvusec != expected.pbi_start_tvusec
    }
    func killGuardianBeforeExecution() throws {
        guard gateIdentity != nil, process.isRunning,
              Darwin.kill(process.processIdentifier, SIGKILL) == 0 else { throw FixtureError.observation }
    }
    func waitForGateExit(within seconds: Int64) throws {
        let deadline = clock.now.advanced(by: .seconds(seconds))
        while !gateHasExited, clock.now < deadline {
            var entry = pollfd(fd: -1, events: 0, revents: 0)
            _ = Darwin.poll(&entry, 1, 20)
        }
        guard gateHasExited else { throw FixtureError.timeout }
    }
    func cleanup() {
        closeInput()
        if process.isRunning {
            process.terminate()
            try? join(within: 7)
            if process.isRunning { _ = Darwin.kill(process.processIdentifier, SIGKILL); try? join(within: 2) }
        }
        if let expected = gateIdentity, let observed = try? Self.identity(Int32(expected.pbi_pid)),
           observed.pbi_start_tvsec == expected.pbi_start_tvsec,
           observed.pbi_start_tvusec == expected.pbi_start_tvusec, observed.pbi_uid == getuid() {
            // Only this fixture's observed tiny gate; a provider never executes.
            _ = Darwin.kill(Int32(expected.pbi_pid), SIGKILL)
        }
        for handle in [input.fileHandleForReading, input.fileHandleForWriting, output.fileHandleForReading, output.fileHandleForWriting] {
            try? handle.close()
        }
    }
    private static func identity(_ pid: Int32) throws -> proc_bsdinfo {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { throw FixtureError.observation }
        return info
    }
    private enum FixtureError: Error { case timeout, observation, protocolFailure, unexpectedExit }
}
