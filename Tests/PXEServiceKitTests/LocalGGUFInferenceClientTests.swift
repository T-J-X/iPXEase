import Darwin
import Foundation
import PXECore
import Synchronization
import Testing
@testable import PXEServiceKit

struct LocalGGUFInferenceClientTests {
    @Test("A correlated result is returned only after the inference child exits")
    func successfulResponseAndReap() async throws {
        let fixture = try RunnerFixture(events: [.invoking, .result])
        defer { fixture.remove() }
        let client = fixture.client()
        let outcome = try await runBounded(client)
        guard case .invokedSuccess(let response) = outcome else {
            Issue.record("Expected a physically invoked response, got \(outcome)")
            return
        }
        #expect(response == RunnerFixture.response)
        let received = try LocalModelRunnerRequest.decodeLine(Data(contentsOf: fixture.requestURL))
        #expect(received.evidenceJSON == evidenceJSON)
        #expect(received.providerIdentitySHA256 == LocalModelRunnerContract.providerIdentitySHA256)
        try fixture.expectReaped()
    }

    @Test("A foreign nonce cannot authorize the physical invocation marker")
    func foreignMarkerRejected() async throws {
        let fixture = try RunnerFixture(events: [.invoking], foreignNonce: true)
        defer { fixture.remove() }
        let outcome = try await runBounded(fixture.client())
        #expect(!outcome.modelWasInvoked)
        guard case .notInvoked(.preflightFailed, _) = outcome else {
            Issue.record("Expected a rejected foreign marker")
            return
        }
        try fixture.expectReaped()
    }

    @Test("A crash retains a buffered invocation marker through EOF")
    func crashAfterMarker() async throws {
        let fixture = try RunnerFixture(events: [.invoking], suffix: "exit 7")
        defer { fixture.remove() }
        let outcome = try await runBounded(fixture.client())
        guard case .invokedFailure = outcome else {
            Issue.record("Expected the crash to retain physical invocation")
            return
        }
        try fixture.expectReaped()
    }

    @Test("The child's hard-watchdog exit preserves timeout truth", arguments: [false, true])
    func childWatchdogExit(invoked: Bool) async throws {
        let fixture = try RunnerFixture(events: invoked ? [.invoking] : [], suffix: "exit 124")
        defer { fixture.remove() }
        let outcome = try await runBounded(fixture.client())
        #expect(outcome.modelWasInvoked == invoked)
        switch outcome {
        case .invokedTimedOut where invoked, .notInvoked(.timedOutBeforeStart, _) where !invoked: break
        default: Issue.record("Watchdog exit did not retain the physical timeout disposition")
        }
        try fixture.expectReaped()
    }

    @Test("A writer retained after child exit cannot hang output drainage")
    func retainedWriterAfterExit() async throws {
        // This bounded fixture deliberately violates the production child's
        // no-fork contract. Its inherited writer exits on its own in 0.6 s.
        let fixture = try RunnerFixture(events: [.invoking, .result], suffix: "/bin/sleep 0.6 &\nexit 0")
        defer { fixture.remove() }
        let outcome = try await runBounded(fixture.client())
        guard case .invokedFailure = outcome else {
            Issue.record("A retained output writer must fail after the bounded drain")
            return
        }
        try fixture.expectReaped()
    }

    @Test("Cancellation before a marker is non-invocation and reaps a TERM-resistant child")
    func cancelBeforeMarker() async throws {
        let fixture = try RunnerFixture(events: [], suffix: RunnerFixture.keepRunning)
        defer { fixture.remove() }
        let probe = OutcomeProbe()
        let client = fixture.client()
        let task = Task { probe.finish(await client.generateWithPhysicalExecution(prompt: evidenceJSON, maxNewTokens: 96)) }
        defer { task.cancel() }
        try await fixture.waitUntilReady()
        task.cancel()
        let outcome = try await probe.wait()
        guard case .notInvoked(.cancelledBeforeStart, _) = outcome else {
            Issue.record("Expected cancellation before physical invocation")
            return
        }
        try fixture.expectReaped()
    }

    @Test("Busy requests do not queue and cancellation retains invocation until reap")
    func nonqueueingAndCancellation() async throws {
        let admission = LocalGGUFProcessAdmission()
        let busy = try RunnerFixture(events: [.invoking], suffix: RunnerFixture.keepRunning)
        let next = try RunnerFixture(events: [.invoking, .result])
        defer { busy.remove(); next.remove() }
        let firstClient = busy.client(admission: admission)
        let nextClient = next.client(admission: admission)
        let probe = OutcomeProbe()
        let task = Task { probe.finish(await firstClient.generateWithPhysicalExecution(prompt: evidenceJSON, maxNewTokens: 96)) }
        defer { task.cancel() }
        try await busy.waitUntilReady()
        let refused = await nextClient.generateWithPhysicalExecution(prompt: evidenceJSON, maxNewTokens: 96)
        guard case .notInvoked(.capacityUnavailable, _) = refused else {
            Issue.record("Expected nonqueueing capacity rejection")
            return
        }
        #expect(!FileManager.default.fileExists(atPath: next.readyURL.path))
        task.cancel()
        await firstClient.unload()
        let cancelled = try await probe.wait()
        guard case .invokedCancelled = cancelled else {
            Issue.record("Expected cancellation with the marker retained")
            return
        }
        try busy.expectReaped()
        let resumed = try await runBounded(nextClient)
        #expect(resumed.modelWasInvoked)
        guard case .invokedSuccess = resumed else { Issue.record("Reservation was not released after reap"); return }
    }

    @Test("A hard deadline kills and reaps a TERM-resistant invoked child")
    func deadlineAfterInvocation() async throws {
        let fixture = try RunnerFixture(events: [.invoking], suffix: RunnerFixture.keepRunning)
        defer { fixture.remove() }
        let outcome = try await runBounded(fixture.client(duration: .milliseconds(400)))
        guard case .invokedTimedOut = outcome else {
            Issue.record("Expected physical deadline outcome")
            return
        }
        try fixture.expectReaped()
    }

    @Test("Oversized output fails closed while preserving a prior marker")
    func oversizedOutput() async throws {
        let fixture = try RunnerFixture(events: [.invoking], suffix: "printf '%17000s' ''")
        defer { fixture.remove() }
        let outcome = try await runBounded(fixture.client())
        guard case .invokedFailure = outcome else {
            Issue.record("Expected the oversized event to fail after invocation")
            return
        }
        try fixture.expectReaped()
    }

    @Test("Invalid evidence or token bounds do not launch a child", arguments: [0, 97])
    func invalidRequestBeforeLaunch(tokens: Int) async throws {
        let fixture = try RunnerFixture(events: [.invoking, .result])
        defer { fixture.remove() }
        let outcome = await fixture.client().generateWithPhysicalExecution(prompt: evidenceJSON, maxNewTokens: tokens)
        #expect(!outcome.modelWasInvoked)
        #expect(!FileManager.default.fileExists(atPath: fixture.readyURL.path))
    }

    @Test("Stream framing preserves a marker after a preceding malformed frame")
    func malformedFrameDoesNotHideBufferedMarker() throws {
        let request = LocalModelRunnerRequest(nonce: RunnerFixture.nonce, evidenceJSON: evidenceJSON)
        let marker = LocalModelRunnerEvent(requestID: request.requestID, nonce: request.nonce, sequence: 1, kind: .invoking)
        var stream = try LocalGGUFEventStream(request: request)
        #expect(throws: (any Error).self) {
            try stream.append(Data("malformed\n".utf8) + marker.encodedLine())
        }
        #expect(stream.modelWasInvoked)
        #expect(throws: LocalModelRunnerProtocolError.missingTerminalEvent) { try stream.finish() }
    }

    @Test("Partial frames never manufacture invocation")
    func incompleteMarker() throws {
        let request = LocalModelRunnerRequest(nonce: RunnerFixture.nonce, evidenceJSON: evidenceJSON)
        let marker = LocalModelRunnerEvent(requestID: request.requestID, nonce: request.nonce, sequence: 1, kind: .invoking)
        var stream = try LocalGGUFEventStream(request: request)
        try stream.append(Data(try marker.encodedLine().dropLast()))
        #expect(!stream.modelWasInvoked)
        #expect(throws: (any Error).self) { try stream.finish() }
    }
}

private let evidenceJSON = #"{"filename":"ubuntu.iso","volumeLabel":"Ubuntu","iso9660":true,"elTorito":{"bios":true,"uefi":true},"efiFiles":[],"interestingFiles":{},"observedStrings":["ID=ubuntu"]}"#

private final class OutcomeProbe: Sendable {
    private let result = Mutex<GemmaPhysicalExecutionOutcome<String>?>(nil)
    func finish(_ value: GemmaPhysicalExecutionOutcome<String>) { result.withLock { $0 = value } }
    func wait() async throws -> GemmaPhysicalExecutionOutcome<String> {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(4))
        while result.withLock({ $0 == nil }), clock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        return try #require(result.withLock { $0 }, "The fixture inference did not complete within its bounded deadline")
    }
}

private func runBounded(_ client: LocalGGUFInferenceClient) async throws -> GemmaPhysicalExecutionOutcome<String> {
    let probe = OutcomeProbe()
    let task = Task { probe.finish(await client.generateWithPhysicalExecution(prompt: evidenceJSON, maxNewTokens: 96)) }
    defer { task.cancel() }
    return try await probe.wait()
}

private struct RunnerFixture: Sendable {
    static let nonce = String(repeating: "a", count: 64)
    static let response = #"{"family":"ubuntu","architecture":"x86_64","confidence":0.95}"#
    // No subprocess inherits these pipes. Ignore TERM to exercise the parent's
    // escalation, then let its exact-child SIGKILL end the shell.
    static let keepRunning = "while :; do :; done"
    let root: URL
    let runnerURL: URL
    let requestURL: URL
    let readyURL: URL
    let pidURL: URL
    let requestID: UUID

    init(events: [LocalModelRunnerEventKind], foreignNonce: Bool = false, suffix: String = "exit 0") throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("PXEaseLocalRunner-\(UUID().uuidString)", isDirectory: true)
        runnerURL = root.appendingPathComponent("runner")
        requestURL = root.appendingPathComponent("request.json")
        readyURL = root.appendingPathComponent("ready")
        pidURL = root.appendingPathComponent("pid")
        requestID = UUID()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let eventURL = root.appendingPathComponent("events")
        var bytes = Data()
        for (index, kind) in events.enumerated() {
            bytes.append(try LocalModelRunnerEvent(
                requestID: requestID, nonce: foreignNonce ? String(repeating: "b", count: 64) : Self.nonce,
                sequence: UInt64(index + 1), kind: kind,
                response: kind == .result ? Self.response : nil
            ).encodedLine())
        }
        try bytes.write(to: eventURL)
        let script = """
        #!/bin/sh
        trap '' TERM
        printf '%s\\n' "$$" > '\(pidURL.path)'
        IFS= read -r request
        printf '%s\\n' "$request" > '\(requestURL.path)'
        /bin/cat '\(eventURL.path)'
        printf ready > '\(readyURL.path)'
        \(suffix)
        """
        try Data(script.utf8).write(to: runnerURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: runnerURL.path)
    }

    func client(duration: Duration = .seconds(2), admission: LocalGGUFProcessAdmission = LocalGGUFProcessAdmission()) -> LocalGGUFInferenceClient {
        let id = requestID
        return LocalGGUFInferenceClient(
            fixtureRunnerURL: runnerURL, providerIdentity: LocalModelRunnerContract.providerIdentitySHA256,
            maximumGenerationDuration: duration, admission: admission,
            requestIdentity: { (id, Self.nonce) }
        )
    }

    func waitUntilReady() async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(2))
        while !FileManager.default.fileExists(atPath: readyURL.path), clock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(FileManager.default.fileExists(atPath: readyURL.path), "The fixture child did not reach its controlled wait")
    }

    func expectReaped() throws {
        let value = try String(contentsOf: pidURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        let pid = try #require(Int32(value))
        errno = 0
        #expect(Darwin.kill(pid, 0) == -1 && errno == ESRCH, "The inference outcome must follow actual child reap")
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
}
