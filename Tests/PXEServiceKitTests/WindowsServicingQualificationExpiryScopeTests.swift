import Foundation
import Testing
@testable import PXEServiceKit

@Suite("Qualification expiry remains bound to its original run")
struct WindowsServicingQualificationExpiryScopeTests {
    private static let connectionID = UUID(uuidString: "01111111-1111-4111-8111-111111111111")!
    private static let replacementConnectionID = UUID(uuidString: "02222222-2222-4222-8222-222222222222")!
    private static let leaseID = UUID(uuidString: "03333333-3333-4333-8333-333333333333")!
    private static let replacementLeaseID = UUID(uuidString: "04444444-4444-4444-8444-444444444444")!
    private static let generation: UInt64 = 7
    private static let owner = DaemonXPCClientIdentity(processIdentifier: 8_001,
        effectiveUserIdentifier: 501, connectionGeneration: connectionID)

    @Test("the current owner, capture owner, exact lease and generation admit expiry cleanup")
    func exactCurrentScope() {
        let scope = DaemonQualificationCaptureExpiryScope(owner: Self.owner,
            leaseID: Self.leaseID, stopGeneration: Self.generation)
        #expect(scope.matches(owner: Self.owner, captureOwner: Self.owner,
            leaseID: Self.leaseID, stopGeneration: Self.generation, isCancelled: false))
    }

    enum StaleState: String, CaseIterable, Sendable {
        case replacementLease, olderGeneration, newerGeneration
        case replacementOwnerConnection, replacementCaptureConnection, reusedPIDByDifferentUID
        case cancelledTimer, missingOwner, missingCaptureOwner, missingLease
    }

    @Test("a delayed expiry cannot stop a replacement or unowned run", arguments: StaleState.allCases)
    func delayedExpiryRefusesDifferentScope(_ state: StaleState) {
        let scope = DaemonQualificationCaptureExpiryScope(owner: Self.owner,
            leaseID: Self.leaseID, stopGeneration: Self.generation)
        var owner: DaemonXPCClientIdentity? = Self.owner
        var captureOwner: DaemonXPCClientIdentity? = Self.owner
        var leaseID: UUID? = Self.leaseID
        var generation = Self.generation
        var cancelled = false
        let replacementConnection = DaemonXPCClientIdentity(processIdentifier: Self.owner.processIdentifier,
            effectiveUserIdentifier: Self.owner.effectiveUserIdentifier,
            connectionGeneration: Self.replacementConnectionID)
        switch state {
        case .replacementLease: leaseID = Self.replacementLeaseID
        case .olderGeneration: generation -= 1
        case .newerGeneration: generation += 1
        case .replacementOwnerConnection: owner = replacementConnection
        case .replacementCaptureConnection: captureOwner = replacementConnection
        case .reusedPIDByDifferentUID:
            owner = DaemonXPCClientIdentity(processIdentifier: Self.owner.processIdentifier,
                effectiveUserIdentifier: 502, connectionGeneration: Self.connectionID)
        case .cancelledTimer: cancelled = true
        case .missingOwner: owner = nil
        case .missingCaptureOwner: captureOwner = nil
        case .missingLease: leaseID = nil
        }
        #expect(!scope.matches(owner: owner, captureOwner: captureOwner,
            leaseID: leaseID, stopGeneration: generation, isCancelled: cancelled))
    }
}
