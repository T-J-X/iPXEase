import CryptoKit
import Darwin
import Foundation
import PXECore

/// Captured only after the provider installs the fresh role account and ACL.
/// Retrying must never turn an issued, changed, expired or different session
/// into fresh authorization. The hash remains helper-private and is not logged.
struct WindowsSMBFreshVerificationCredentialBinding: Sendable {
    let admission: WindowsSMBSessionAdmission
    private let serverAddress: String
    private let passwordSHA256: Data
    private let roleIdentity: MacOSWindowsSMBRoleAccountIdentity

    init(
        admission: WindowsSMBSessionAdmission,
        serverAddress: String,
        password: String,
        roleIdentity: MacOSWindowsSMBRoleAccountIdentity
    ) {
        self.admission = admission
        self.serverAddress = serverAddress
        passwordSHA256 = Data(SHA256.hash(data: Data(password.utf8)))
        self.roleIdentity = roleIdentity
    }

    func validate(
        admission: WindowsSMBSessionAdmission,
        record: WindowsSMBCredentialVault.Record,
        retainedRoleIdentity: MacOSWindowsSMBRoleAccountIdentity?,
        observedRoleIdentity: MacOSWindowsSMBRoleAccountIdentity?,
        hasRetainedGrants: Bool,
        now: Date = Date()
    ) throws {
        guard self.admission == admission,
              admission.expiresAt > now,
              record.principal == admission.principal,
              record.shareName == admission.shareName,
              record.serverAddress == serverAddress,
              record.clientBinding == admission.clientBinding,
              record.expiresAt == admission.expiresAt,
              record.token == nil,
              record.claimedClientPublicKey == nil,
              WindowsSMBWireContract.constantTimeEqual(
                Data(SHA256.hash(data: Data(record.password.utf8))), passwordSHA256
              ),
              retainedRoleIdentity == roleIdentity,
              observedRoleIdentity == roleIdentity,
              hasRetainedGrants else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
    }
}

/// A retry token is produced only after a completed signed NetFS attempt and
/// confirmed exact worker/mount cleanup. EAUTH is probation, not evidence that
/// authentication will eventually work. All other errors remain terminal.
struct WindowsSMBReadinessRetryAfterCleanup: Error, Sendable, Equatable {
    enum Cause: String, Sendable {
        case connectionNotAvailable
        case authenticationNotYetVerified
    }

    let nativeStatus: Int32
    let cause: Cause

    static func completedAttempt(nativeStatus: Int32) -> Self? {
        switch nativeStatus {
        case ECONNREFUSED, ETIMEDOUT:
            Self(nativeStatus: nativeStatus, cause: .connectionNotAvailable)
        case EAUTH:
            Self(nativeStatus: nativeStatus, cause: .authenticationNotYetVerified)
        default:
            nil
        }
    }
}

protocol WindowsSMBReadinessClock: Sendable {
    func now() async -> Duration
    func sleep(for duration: Duration) async throws
}

struct WindowsSMBContinuousReadinessClock: WindowsSMBReadinessClock {
    private let origin = ContinuousClock().now

    func now() async -> Duration {
        origin.duration(to: ContinuousClock().now)
    }

    func sleep(for duration: Duration) async throws {
        try await Task.sleep(for: duration)
    }
}

struct WindowsSMBReadinessFailure: Error, LocalizedError, Sendable, Equatable {
    enum Reason: String, Sendable {
        case deadline
        case attemptLimit
    }

    let reason: Reason
    let attempts: Int
    let lastNativeStatus: Int32?

    var errorDescription: String? {
        let cause = lastNativeStatus.map { " Last NetFS status: \($0)." } ?? ""
        return "The protected Windows source was not verified before the \(reason.rawValue) limit after \(attempts) attempt(s).\(cause) Preparation requires rollback; no client credential was issued."
    }
}

enum WindowsSMBReadinessEvent: Sendable, Equatable {
    case attempt(number: Int, elapsed: Duration, timeout: Duration)
    case retry(number: Int, elapsed: Duration, cause: WindowsSMBReadinessRetryAfterCleanup)
    case verified(number: Int, elapsed: Duration)
}

/// Reuses the real verification operation; it never creates a weaker probe or
/// treats elapsed time, a listening port, or an authentication error as success.
struct WindowsSMBReadinessPolicy: Sendable {
    let clock: any WindowsSMBReadinessClock
    let budget: Duration
    let maximumAttemptDuration: Duration
    let retryDelay: Duration
    let maximumRetryDelay: Duration
    let maximumAttempts: Int
    private let minimumAttemptDuration: Duration = .milliseconds(100)

    init(
        clock: any WindowsSMBReadinessClock = WindowsSMBContinuousReadinessClock(),
        budget: Duration = .seconds(135),
        maximumAttemptDuration: Duration = .seconds(45),
        retryDelay: Duration = .seconds(1),
        maximumRetryDelay: Duration = .seconds(15),
        maximumAttempts: Int = 12
    ) {
        self.clock = clock
        self.budget = budget
        self.maximumAttemptDuration = maximumAttemptDuration
        self.retryDelay = retryDelay
        self.maximumRetryDelay = maximumRetryDelay
        self.maximumAttempts = maximumAttempts
    }

    func verify<Result: Sendable>(
        validateAuthority: @Sendable () async throws -> Void,
        observe: @Sendable (WindowsSMBReadinessEvent) -> Void = { _ in },
        attempt: @Sendable (Duration) async throws -> Result
    ) async throws -> Result {
        guard budget > .zero, budget <= .seconds(135),
              maximumAttemptDuration >= minimumAttemptDuration,
              maximumAttemptDuration <= .seconds(45),
              retryDelay > .zero, retryDelay <= .seconds(5),
              maximumRetryDelay >= retryDelay, maximumRetryDelay <= .seconds(15),
              (1...12).contains(maximumAttempts) else {
            throw ServiceError.invalidConfiguration("The protected SMB readiness policy is invalid.")
        }
        let start = await clock.now()
        let deadline = start + budget
        var attempts = 0
        var lastNativeStatus: Int32?
        var nextRetryDelay = retryDelay
        while true {
            try Task.checkCancellation()
            try await validateAuthority()
            let now = await clock.now()
            try Task.checkCancellation()
            let remaining = deadline - now
            guard remaining >= minimumAttemptDuration else {
                throw WindowsSMBReadinessFailure(
                    reason: .deadline, attempts: attempts, lastNativeStatus: lastNativeStatus
                )
            }
            guard attempts < maximumAttempts else {
                throw WindowsSMBReadinessFailure(
                    reason: .attemptLimit, attempts: attempts, lastNativeStatus: lastNativeStatus
                )
            }
            attempts += 1
            let timeout = min(maximumAttemptDuration, remaining)
            observe(.attempt(number: attempts, elapsed: now - start, timeout: timeout))
            do {
                try Task.checkCancellation()
                let result = try await attempt(timeout)
                try Task.checkCancellation()
                try await validateAuthority()
                let completed = await clock.now()
                try Task.checkCancellation()
                guard completed < deadline else {
                    throw WindowsSMBReadinessFailure(
                        reason: .deadline, attempts: attempts, lastNativeStatus: lastNativeStatus
                    )
                }
                observe(.verified(number: attempts, elapsed: completed - start))
                return result
            } catch let retry as WindowsSMBReadinessRetryAfterCleanup {
                try Task.checkCancellation()
                try await validateAuthority()
                lastNativeStatus = retry.nativeStatus
                let completed = await clock.now()
                try Task.checkCancellation()
                observe(.retry(number: attempts, elapsed: completed - start, cause: retry))
                guard completed < deadline else {
                    throw WindowsSMBReadinessFailure(
                        reason: .deadline, attempts: attempts, lastNativeStatus: lastNativeStatus
                    )
                }
                guard attempts < maximumAttempts else {
                    throw WindowsSMBReadinessFailure(
                        reason: .attemptLimit, attempts: attempts, lastNativeStatus: lastNativeStatus
                    )
                }
                try await clock.sleep(for: min(nextRetryDelay, deadline - completed))
                nextRetryDelay = min(nextRetryDelay + nextRetryDelay, maximumRetryDelay)
            }
        }
    }
}
