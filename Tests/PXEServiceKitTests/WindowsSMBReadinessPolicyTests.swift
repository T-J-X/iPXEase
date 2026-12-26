import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Condition-based protected SMB readiness", .timeLimit(.minutes(1)))
struct WindowsSMBReadinessPolicyTests {
    @Test("an already working authenticated attempt has no stabilization sleep")
    func immediateVerification() async throws {
        let clock = ReadinessTestClock()
        let calls = ReadinessTestCalls()
        let result: Int = try await WindowsSMBReadinessPolicy(clock: clock).verify(
            validateAuthority: {},
            attempt: { timeout in
                await calls.record(timeout)
                return 42
            }
        )
        #expect(result == 42)
        #expect(await calls.timeouts == [.seconds(45)])
        #expect(await clock.sleeps.isEmpty)
    }

    @Test("same-credential EAUTH probation requires a later actual success")
    func authenticationProbationThenVerification() async throws {
        let clock = ReadinessTestClock()
        let calls = ReadinessTestCalls()
        let retry = try #require(
            WindowsSMBReadinessRetryAfterCleanup.completedAttempt(nativeStatus: EAUTH)
        )
        #expect(retry.cause == .authenticationNotYetVerified)
        let result: Bool = try await WindowsSMBReadinessPolicy(clock: clock).verify(
            validateAuthority: {},
            attempt: { timeout in
                let number = await calls.record(timeout)
                if number < 3 { throw retry }
                return true
            }
        )
        #expect(result)
        #expect(await calls.timeouts.count == 3)
        #expect(await clock.sleeps == [.seconds(1), .seconds(2)])
    }

    @Test("native transport status has a distinct non-success disposition", arguments: [ECONNREFUSED, ETIMEDOUT])
    func transportProbation(nativeStatus: Int32) throws {
        let retry = try #require(
            WindowsSMBReadinessRetryAfterCleanup.completedAttempt(nativeStatus: nativeStatus)
        )
        #expect(retry.cause == .connectionNotAvailable)
    }

    @Test("permission, missing path, cancellation and unknown status are never retry tokens", arguments: [
        EPERM, EACCES, ENOENT, ECANCELED, EHOSTDOWN, EHOSTUNREACH, EIO,
        Int32(0), Int32(-128), Int32(-5999), Int32(-5998), Int32(-5997), Int32(-5996), Int32(-6602),
    ])
    func permanentNativeStatus(nativeStatus: Int32) {
        #expect(WindowsSMBReadinessRetryAfterCleanup.completedAttempt(nativeStatus: nativeStatus) == nil)
    }

    @Test("generic authentication and protected proof errors remain terminal", arguments: [
        WindowsSMBPreparationStage.loopbackAuthentication, .networkVolumeAuthorization,
        .negotiatedSecurity, .bcdRead, .setupSourceReadAccess, .readOnlyProbe,
    ])
    func genericFailureIsTerminal(stage: WindowsSMBPreparationStage) async {
        let clock = ReadinessTestClock()
        let calls = ReadinessTestCalls()
        await #expect(throws: WindowsSMBPreparationFailure(stage: stage)) {
            let _: Bool = try await WindowsSMBReadinessPolicy(clock: clock).verify(
                validateAuthority: {},
                attempt: { timeout in
                    await calls.record(timeout)
                    throw WindowsSMBPreparationFailure(stage: stage)
                }
            )
        }
        #expect(await calls.timeouts.count == 1)
        #expect(await clock.sleeps.isEmpty)
    }

    @Test("cleanup uncertainty ends probation without another attempt")
    func cleanupFailureIsTerminal() async {
        let clock = ReadinessTestClock()
        let calls = ReadinessTestCalls()
        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            let _: Bool = try await WindowsSMBReadinessPolicy(clock: clock).verify(
                validateAuthority: {},
                attempt: { timeout in
                    await calls.record(timeout)
                    throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
                }
            )
        }
        #expect(await calls.timeouts.count == 1)
        #expect(await clock.sleeps.isEmpty)
    }

    @Test("never accepted credentials stop at the cap and retain their actual last cause")
    func authenticationNeverSucceeds() async throws {
        let clock = ReadinessTestClock()
        let calls = ReadinessTestCalls()
        let retry = try #require(
            WindowsSMBReadinessRetryAfterCleanup.completedAttempt(nativeStatus: EAUTH)
        )
        let expected = WindowsSMBReadinessFailure(reason: .attemptLimit, attempts: 3, lastNativeStatus: EAUTH)
        await #expect(throws: expected) {
            let _: Bool = try await WindowsSMBReadinessPolicy(
                clock: clock, maximumAttempts: 3
            ).verify(validateAuthority: {}, attempt: { timeout in
                await calls.record(timeout)
                throw retry
            })
        }
        #expect(await calls.timeouts.count == 3)
        #expect(await clock.sleeps.count == 2)
        #expect(expected.errorDescription?.contains("80") == true)
    }

    @Test("probation cadence is capped and still permits verification after 90 seconds")
    func cappedBackoffRetainsLateReadinessWindow() async throws {
        let clock = ReadinessTestClock()
        let calls = ReadinessTestCalls()
        let retry = try #require(
            WindowsSMBReadinessRetryAfterCleanup.completedAttempt(nativeStatus: EAUTH)
        )
        let result: Bool = try await WindowsSMBReadinessPolicy(clock: clock).verify(
            validateAuthority: {},
            attempt: { timeout in
                let number = await calls.record(timeout)
                if number < 12 { throw retry }
                return true
            }
        )
        #expect(result)
        #expect(await clock.sleeps == [
            .seconds(1), .seconds(2), .seconds(4), .seconds(8),
            .seconds(15), .seconds(15), .seconds(15), .seconds(15),
            .seconds(15), .seconds(15), .seconds(15),
        ])
        #expect(await clock.now() == .seconds(120))
        #expect(await calls.timeouts.last == .seconds(15))
    }

    @Test("monotonic deadline ends retries even when the attempt cap is not reached")
    func readinessDeadline() async throws {
        let clock = ReadinessTestClock()
        let calls = ReadinessTestCalls()
        let retry = try #require(
            WindowsSMBReadinessRetryAfterCleanup.completedAttempt(nativeStatus: ECONNREFUSED)
        )
        await #expect(throws: WindowsSMBReadinessFailure(reason: .deadline, attempts: 2, lastNativeStatus: ECONNREFUSED)) {
            let _: Bool = try await WindowsSMBReadinessPolicy(
                clock: clock, budget: .seconds(2)
            ).verify(validateAuthority: {}, attempt: { timeout in
                await calls.record(timeout)
                throw retry
            })
        }
        #expect(await calls.timeouts == [.seconds(2), .seconds(1)])
        #expect(await clock.sleeps == [.seconds(1), .seconds(1)])
    }

    @Test("a later physical attempt receives only the remaining readiness allowance")
    func remainingTimeBoundsAttempt() async throws {
        let clock = ReadinessTestClock()
        let calls = ReadinessTestCalls()
        let retry = try #require(
            WindowsSMBReadinessRetryAfterCleanup.completedAttempt(nativeStatus: ETIMEDOUT)
        )
        let result: Bool = try await WindowsSMBReadinessPolicy(
            clock: clock, budget: .seconds(3), maximumAttemptDuration: .seconds(2), retryDelay: .milliseconds(500)
        ).verify(validateAuthority: {}, attempt: { timeout in
            let number = await calls.record(timeout)
            if number == 1 {
                await clock.advance(by: .milliseconds(1_500))
                throw retry
            }
            return true
        })
        #expect(result)
        #expect(await calls.timeouts == [.seconds(2), .seconds(1)])
    }

    @Test("a result arriving after the deadline is not readiness success")
    func lateSuccessIsRejected() async {
        let clock = ReadinessTestClock()
        await #expect(throws: WindowsSMBReadinessFailure(reason: .deadline, attempts: 1, lastNativeStatus: nil)) {
            let _: Bool = try await WindowsSMBReadinessPolicy(
                clock: clock, budget: .seconds(2)
            ).verify(validateAuthority: {}, attempt: { _ in
                await clock.advance(by: .seconds(2))
                return true
            })
        }
    }

    @Test("path or admission drift is checked again before any retry")
    func authorityChangesDuringProbation() async throws {
        let clock = ReadinessTestClock()
        let calls = ReadinessTestCalls()
        let authority = ReadinessTestAuthority(failAtValidation: 3)
        let retry = try #require(
            WindowsSMBReadinessRetryAfterCleanup.completedAttempt(nativeStatus: EAUTH)
        )
        await #expect(throws: WindowsSMBSessionAdmissionFailure.providerUnavailable) {
            let _: Bool = try await WindowsSMBReadinessPolicy(clock: clock).verify(
                validateAuthority: { try await authority.validate() },
                attempt: { timeout in
                    await calls.record(timeout)
                    throw retry
                }
            )
        }
        #expect(await calls.timeouts.count == 1)
    }

    @Test("expired or revoked authority prevents even the first attempt")
    func initialAuthorityFailure() async {
        let calls = ReadinessTestCalls()
        await #expect(throws: WindowsSMBSessionAdmissionFailure.providerUnavailable) {
            let _: Bool = try await WindowsSMBReadinessPolicy(clock: ReadinessTestClock()).verify(
                validateAuthority: { throw WindowsSMBSessionAdmissionFailure.providerUnavailable },
                attempt: { timeout in
                    await calls.record(timeout)
                    return true
                }
            )
        }
        #expect(await calls.timeouts.isEmpty)
    }

    @Test("cancellation during backoff does not admit another physical attempt")
    func cancellationDuringBackoff() async throws {
        let clock = ReadinessTestClock(cancelDuringSleep: true)
        let calls = ReadinessTestCalls()
        let retry = try #require(
            WindowsSMBReadinessRetryAfterCleanup.completedAttempt(nativeStatus: EAUTH)
        )
        await #expect(throws: CancellationError.self) {
            let _: Bool = try await WindowsSMBReadinessPolicy(clock: clock).verify(
                validateAuthority: {},
                attempt: { timeout in
                    await calls.record(timeout)
                    throw retry
                }
            )
        }
        #expect(await calls.timeouts.count == 1)
    }

    @Test("cancellation arriving during a clock await cannot launch or return verified", arguments: [1, 2, 3])
    func cancellationAcrossClockAwait(cancelAt: Int) async {
        let clock = CancellingReadinessTestClock(cancelAt: cancelAt)
        let calls = ReadinessTestCalls()
        let operation = Task<Bool, any Error> {
            try await WindowsSMBReadinessPolicy(clock: clock).verify(
                validateAuthority: {},
                attempt: { timeout in
                    await calls.record(timeout)
                    return true
                }
            )
        }
        await #expect(throws: CancellationError.self) { try await operation.value }
        #expect(await calls.timeouts.count == (cancelAt == 3 ? 1 : 0))
    }
}

private actor ReadinessTestClock: WindowsSMBReadinessClock {
    private var elapsed: Duration = .zero
    private let cancelDuringSleep: Bool
    private(set) var sleeps: [Duration] = []

    init(cancelDuringSleep: Bool = false) {
        self.cancelDuringSleep = cancelDuringSleep
    }

    func now() -> Duration { elapsed }

    func sleep(for duration: Duration) throws {
        sleeps.append(duration)
        if cancelDuringSleep { throw CancellationError() }
        elapsed += duration
    }

    func advance(by duration: Duration) { elapsed += duration }
}

private actor ReadinessTestCalls {
    private(set) var timeouts: [Duration] = []

    @discardableResult
    func record(_ timeout: Duration) -> Int {
        timeouts.append(timeout)
        return timeouts.count
    }
}

private actor ReadinessTestAuthority {
    private let failAtValidation: Int
    private var validations = 0

    init(failAtValidation: Int) { self.failAtValidation = failAtValidation }

    func validate() throws {
        validations += 1
        if validations >= failAtValidation {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
    }
}

private actor CancellingReadinessTestClock: WindowsSMBReadinessClock {
    private let cancelAt: Int
    private var nowCalls = 0

    init(cancelAt: Int) { self.cancelAt = cancelAt }

    func now() -> Duration {
        nowCalls += 1
        if nowCalls == cancelAt {
            withUnsafeCurrentTask { $0?.cancel() }
        }
        return .zero
    }

    func sleep(for duration: Duration) throws { try Task.checkCancellation() }
}
