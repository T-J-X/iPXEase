import Foundation

/// Caps both hosted and privileged capture lanes to the signed evidence's
/// absolute expiry, including time consumed by source preparation.
public enum WindowsServicingQualificationLifetime {
    public static func remainingSeconds(requestedSeconds: Int, expiresAt: Int64,
                                        now: Date = Date()) throws -> TimeInterval {
        guard (5...14_400).contains(requestedSeconds), expiresAt > 0,
              now.timeIntervalSince1970.isFinite else { throw WindowsServicingError.invalidSelection }
        let remaining = TimeInterval(expiresAt) - now.timeIntervalSince1970
        guard remaining >= 5 else { throw WindowsServicingError.invalidWorkerEvidence }
        return min(TimeInterval(requestedSeconds), remaining)
    }
}
