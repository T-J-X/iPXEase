import Foundation
import Testing
@testable import PXEServiceKit

struct BootPayloadStorageBudgetTests {
    @Test("pending fallback reservations share the dynamic free-space floor")
    func pendingReservationsCannotOvercommitFreeSpace() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PXEStorageBudget-\(UUID().uuidString)", isDirectory: true)
        let budget = try BootPayloadStorageBudget(
            capacityRoot: root,
            configuredCeilingBytes: 64,
            minimumFreeSpaceReserveBytes: 10,
            availableCapacity: { _ in 25 }
        )
        let first = try await budget.reserve(
            ownerID: "cache",
            chargeID: "first",
            kind: .mediaCache,
            maximumPhysicalBytes: 8
        )
        let error = await #expect(throws: BootPayloadStorageBudgetError.self) {
            try await budget.reserve(
                ownerID: "publication",
                chargeID: "second",
                kind: .preparedGeneration,
                maximumPhysicalBytes: 8
            )
        }
        #expect(error == .capacityExceeded)
        budget.cancel(first)
    }

    @Test("shared roots reject conflicting limits and charge-kind aliasing")
    func configurationAndKindCannotAlias() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PXESharedStorageBudget-\(UUID().uuidString)", isDirectory: true)
        _ = try BootPayloadStorageBudget.shared(
            for: root,
            configuredCeilingBytes: 1_024,
            minimumFreeSpaceReserveBytes: 128
        )
        #expect(throws: BootPayloadStorageBudgetError.self) {
            try BootPayloadStorageBudget.shared(
                for: root,
                configuredCeilingBytes: 2_048,
                minimumFreeSpaceReserveBytes: 128
            )
        }

        let budget = try BootPayloadStorageBudget(
            capacityRoot: root,
            configuredCeilingBytes: 1_024,
            minimumFreeSpaceReserveBytes: 0,
            availableCapacity: { _ in 1_024 }
        )
        try budget.registerCommittedValidator(ownerID: "owner") { _, _ in true }
        budget.upsertCharge(try BootPayloadStorageCharge(
            ownerID: "owner",
            chargeID: "same",
            kind: .mediaCache,
            physicalBytes: 1,
            lastAccessedAt: .distantPast,
            pinCount: 0,
            isEvictable: false
        ))
        await #expect(throws: BootPayloadStorageBudgetError.self) {
            try await budget.reserve(
                ownerID: "owner",
                chargeID: "same",
                kind: .preparedGeneration,
                maximumPhysicalBytes: 1
            )
        }
    }
}
