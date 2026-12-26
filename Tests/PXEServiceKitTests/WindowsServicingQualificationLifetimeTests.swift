import Foundation
import Testing
@testable import PXEServiceKit

@Suite("Derived qualification absolute lifetime")
struct WindowsServicingQualificationLifetimeTests {
    @Test("preparation latency and fractional time cannot extend signed expiry")
    func preparationAndFractions() throws {
        let now = Date(timeIntervalSince1970: 1_000.75)
        #expect(try WindowsServicingQualificationLifetime.remainingSeconds(
            requestedSeconds: 60, expiresAt: 1_010, now: now) == 9.25)
        #expect(try WindowsServicingQualificationLifetime.remainingSeconds(
            requestedSeconds: 5, expiresAt: 1_010, now: now) == 5)
        #expect(try WindowsServicingQualificationLifetime.remainingSeconds(
            requestedSeconds: 60, expiresAt: 1_010, now: Date(timeIntervalSince1970: 1_005)) == 5)
    }
    @Test("late or malformed starts fail before the privileged lane is admitted")
    func expiredOrInvalid() {
        for time in [1_005.01, 1_010.0, 1_020.0] {
            #expect(throws: WindowsServicingError.invalidWorkerEvidence) {
                try WindowsServicingQualificationLifetime.remainingSeconds(
                    requestedSeconds: 60, expiresAt: 1_010, now: Date(timeIntervalSince1970: time))
            }
        }
        for requested in [0, 4, 14_401] {
            #expect(throws: WindowsServicingError.invalidSelection) {
                try WindowsServicingQualificationLifetime.remainingSeconds(
                    requestedSeconds: requested, expiresAt: 1_010, now: Date(timeIntervalSince1970: 1_000))
            }
        }
    }
}
