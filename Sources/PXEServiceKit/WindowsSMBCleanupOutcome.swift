import Foundation

/// Collects independent cleanup failures without short-circuiting later
/// security-sensitive steps. Callers can remove an ACL, account, broker, and
/// runtime state even when an earlier operation fails.
struct WindowsSMBCleanupOutcome {
    private(set) var failed = false

    mutating func attempt(_ operation: () throws -> Void) {
        do { try operation() }
        catch { failed = true }
    }

    mutating func recordFailure() { failed = true }

    func requireComplete() throws {
        guard !failed else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
    }
}
