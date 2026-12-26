import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Signed SMB verification attempt identity")
struct WindowsSMBVerificationWorkerOutcomeTests {
    @Test("a still living exact worker prevents another attempt")
    func liveWorkerIsNotExitReceipt() {
        let worker = fixtureWorker()
        #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try worker.requireExited(inspect: { _ in worker })
        }
    }

    @Test("unknown kernel inspection cannot masquerade as physical exit")
    func unknownWorkerStateIsFatal() {
        let worker = fixtureWorker()
        #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try worker.requireExited(inspect: { _ in
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            })
        }
    }

    @Test("confirmed missing process is an exit receipt")
    func confirmedExit() throws {
        try fixtureWorker().requireExited(inspect: { _ in nil })
    }

    @Test("valid output can wait briefly for actual exit without creating another worker")
    func boundedPhysicalExitWait() async throws {
        let worker = fixtureWorker()
        let observations = WorkerExitTestObservations([worker, worker, nil])
        let clock = WorkerExitTestClock()
        try await worker.waitForExit(timeout: .milliseconds(100), clock: clock, inspect: { pid in observations.next(pid) })
        #expect(await clock.sleeps == [.milliseconds(25), .milliseconds(25)])
    }

    @Test("a surviving or uninspectable worker cannot exhaust its wait into success")
    func physicalExitWaitFailsClosed() async {
        let worker = fixtureWorker()
        let clock = WorkerExitTestClock()
        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await worker.waitForExit(timeout: .milliseconds(25), clock: clock, inspect: { _ in worker })
        }
        #expect(await clock.sleeps == [.milliseconds(25)])
        let unknownClock = WorkerExitTestClock()
        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await worker.waitForExit(timeout: .seconds(1), clock: unknownClock, inspect: { _ in
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            })
        }
        #expect(await unknownClock.sleeps.isEmpty)
    }

    @Test("a reused PID is never treated as the owned worker or signalled")
    func pidReuse() throws {
        let worker = fixtureWorker()
        let unrelated = WindowsSMBVerificationWorkerIdentity(
            processIdentifier: worker.processIdentifier,
            startTimeSeconds: worker.startTimeSeconds,
            startTimeMicroseconds: worker.startTimeMicroseconds + 1,
            ownerUserID: 502
        )
        try worker.requireExited(inspect: { _ in unrelated })
    }

    @Test("native failure remains non-secret and bound through Codable")
    func nativeFailureRoundTrip() throws {
        let request = try fixtureRequest()
        let outcome = WindowsSMBVerificationMountWorkerOutcome(
            request: request, worker: fixtureWorker(), result: nil, nativeStatus: EAUTH
        )
        let bytes = try JSONEncoder().encode(outcome)
        let decoded = try JSONDecoder().decode(WindowsSMBVerificationMountWorkerOutcome.self, from: bytes)
        try decoded.validate(for: request)
        #expect(decoded == outcome)
        #expect(decoded.result == nil)
        #expect(decoded.nativeStatus == EAUTH)
        let text = String(decoding: bytes, as: UTF8.self)
        #expect(!text.contains("password"))
        #expect(!text.contains("token"))
    }

    @Test("the production completed-command decoder rejects generic or malformed subprocess failures")
    func completedCommandMustCarryBoundOutcome() throws {
        let request = try fixtureRequest()
        let valid = WindowsSMBVerificationMountWorkerOutcome(
            request: request, worker: fixtureWorker(), result: nil, nativeStatus: EAUTH
        )
        let bytes = try JSONEncoder().encode(valid)
        let completed = CommandResult(status: 0, standardOutput: bytes, standardError: Data())
        #expect(try WindowsSMBVerificationMountWorkerOutcome.decodeCompletedCommand(completed, for: request) == valid)
        for invalid in [
            CommandResult(status: 1, standardOutput: bytes, standardError: Data()),
            CommandResult(status: 0, standardOutput: Data("{}".utf8), standardError: Data()),
            CommandResult(status: 0, standardOutput: Data(repeating: 32, count: 16 * 1_024 + 1), standardError: Data()),
        ] {
            #expect(throws: WindowsSMBPreparationFailure.self) {
                _ = try WindowsSMBVerificationMountWorkerOutcome.decodeCompletedCommand(invalid, for: request)
            }
        }
    }

    @Test("a prior attempt cannot be replayed within the same admission")
    func attemptReplay() throws {
        let first = try fixtureRequest()
        let second = try WindowsSMBVerificationMountRequest(
            admission: first.admission,
            serverAddress: first.serverAddress,
            mountPoint: first.mountPoint,
            ownerUserID: first.ownerUserID
        )
        let outcome = WindowsSMBVerificationMountWorkerOutcome(
            request: first, worker: fixtureWorker(), result: nil, nativeStatus: EAUTH
        )
        #expect(throws: WindowsSMBPreparationFailure.self) {
            try outcome.validate(for: second)
        }
    }

    @Test("another owner cannot provide a worker exit identity")
    func ownerMismatch() throws {
        let request = try fixtureRequest()
        let outcome = WindowsSMBVerificationMountWorkerOutcome(
            request: request, worker: fixtureWorker(ownerUserID: 502), result: nil, nativeStatus: EAUTH
        )
        #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try outcome.validate(for: request)
        }
    }

    @Test("failure and success evidence cannot coexist or both be missing")
    func ambiguousOutcome() throws {
        let request = try fixtureRequest()
        let success = WindowsSMBVerificationMountResult(
            sessionID: request.admission.sessionID,
            mountPoint: request.mountPoint,
            securityEvidence: .required
        )
        let both = WindowsSMBVerificationMountWorkerOutcome(
            request: request, worker: fixtureWorker(), result: success, nativeStatus: EAUTH
        )
        let neither = WindowsSMBVerificationMountWorkerOutcome(
            request: request, worker: fixtureWorker(), result: nil, nativeStatus: nil
        )
        let zeroFailure = WindowsSMBVerificationMountWorkerOutcome(
            request: request, worker: fixtureWorker(), result: nil, nativeStatus: 0
        )
        for outcome in [both, neither, zeroFailure] {
            #expect(throws: WindowsSMBPreparationFailure.self) {
                try outcome.validate(for: request)
            }
        }
    }

    @Test("successful outcome still carries exact required security evidence")
    func successAndSecurityFailure() throws {
        let request = try fixtureRequest()
        let required = WindowsSMBVerificationMountSecurityEvidence.required
        let good = WindowsSMBVerificationMountResult(
            sessionID: request.admission.sessionID, mountPoint: request.mountPoint, securityEvidence: required
        )
        try WindowsSMBVerificationMountWorkerOutcome(
            request: request, worker: fixtureWorker(), result: good, nativeStatus: nil
        ).validate(for: request)
        let weakened = WindowsSMBVerificationMountSecurityEvidence(
            protocolVersionMap: required.protocolVersionMap,
            signingRequired: false,
            signingRequiredVersions: required.signingRequiredVersions,
            sessionEncryptionRequired: required.sessionEncryptionRequired,
            shareEncryptionRequired: required.shareEncryptionRequired,
            systemConfigurationOverrideAbsent: required.systemConfigurationOverrideAbsent,
            policySHA256: required.policySHA256
        )
        let bad = WindowsSMBVerificationMountResult(
            sessionID: request.admission.sessionID, mountPoint: request.mountPoint, securityEvidence: weakened
        )
        #expect(throws: WindowsSMBPreparationFailure(stage: .negotiatedSecurity)) {
            try WindowsSMBVerificationMountWorkerOutcome(
                request: request, worker: fixtureWorker(), result: bad, nativeStatus: nil
            ).validate(for: request)
        }
    }

    private func fixtureWorker(ownerUserID: UInt32 = 501) -> WindowsSMBVerificationWorkerIdentity {
        WindowsSMBVerificationWorkerIdentity(
            processIdentifier: 33_333,
            startTimeSeconds: 1_234,
            startTimeMicroseconds: 56,
            ownerUserID: ownerUserID
        )
    }

    private func fixtureRequest() throws -> WindowsSMBVerificationMountRequest {
        let sessionID = UUID()
        let admission = try WindowsSMBSessionAdmission(
            sessionID: sessionID,
            shareName: "PXEStudio-\(sessionID.uuidString.replacingOccurrences(of: "-", with: "").lowercased())",
            principal: "_pxesmbworker",
            clientBinding: "aabbccddeeff",
            credentialReference: UUID(),
            expiresAt: Date().addingTimeInterval(300)
        )
        return try WindowsSMBVerificationMountRequest(
            admission: admission,
            serverAddress: try IPv4Address("192.168.68.107"),
            mountPoint: WindowsSMBAppVerificationContract.verificationRoot.appendingPathComponent(
                sessionID.uuidString, isDirectory: true
            ),
            ownerUserID: 501
        )
    }
}

private final class WorkerExitTestObservations: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [WindowsSMBVerificationWorkerIdentity?]

    init(_ values: [WindowsSMBVerificationWorkerIdentity?]) { self.values = values }

    func next(_ pid: Int32) -> WindowsSMBVerificationWorkerIdentity? {
        lock.withLock { values.isEmpty ? nil : values.removeFirst() }
    }
}

private actor WorkerExitTestClock: WindowsSMBReadinessClock {
    private var elapsed: Duration = .zero
    private(set) var sleeps: [Duration] = []

    func now() -> Duration { elapsed }
    func sleep(for duration: Duration) {
        sleeps.append(duration)
        elapsed += duration
    }
}
