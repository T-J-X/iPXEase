import Foundation
import Testing
@testable import PXEServiceKit

struct BootPayloadStorageBudgetTests {
    @Test("unknown capacity denies admission when a free-space reserve is configured")
    func unknownCapacityFailsClosedForPositiveReserve() async throws {
        let budget = try BootPayloadStorageBudget(
            capacityRoot: FileManager.default.temporaryDirectory,
            configuredCeilingBytes: 64,
            minimumFreeSpaceReserveBytes: 1,
            availableCapacity: { _ in nil }
        )

        let error = await #expect(throws: BootPayloadStorageBudgetError.self) {
            try await budget.reserve(
                ownerID: "cache",
                chargeID: "unknown-capacity",
                kind: .mediaCache,
                maximumPhysicalBytes: 1
            )
        }
        #expect(error == .capacityExceeded)
    }

    @Test("unknown capacity denies without evicting committed payloads")
    func unknownCapacityDoesNotTriggerEviction() async throws {
        let counter = BootPayloadStorageEvictionCounter()
        let budget = try BootPayloadStorageBudget(
            capacityRoot: FileManager.default.temporaryDirectory,
            configuredCeilingBytes: 64,
            minimumFreeSpaceReserveBytes: 1,
            availableCapacity: { _ in nil }
        )
        try budget.registerEvictor(ownerID: "cache") { _ in
            await counter.recordEviction()
            return true
        }
        budget.upsertCharge(try BootPayloadStorageCharge(
            ownerID: "cache",
            chargeID: "committed",
            kind: .mediaCache,
            physicalBytes: 1,
            lastAccessedAt: .distantPast,
            pinCount: 0,
            isEvictable: true
        ))

        let error = await #expect(throws: BootPayloadStorageBudgetError.self) {
            try await budget.reserve(
                ownerID: "publication",
                chargeID: "unknown-capacity",
                kind: .preparedGeneration,
                maximumPhysicalBytes: 1
            )
        }
        #expect(error == .capacityExceeded)
        #expect(await counter.evictionCount == 0)
    }

    @Test("unknown capacity remains usable when no free-space reserve is configured")
    func unknownCapacityAllowsExplicitZeroReserve() async throws {
        let budget = try BootPayloadStorageBudget(
            capacityRoot: FileManager.default.temporaryDirectory,
            configuredCeilingBytes: 64,
            minimumFreeSpaceReserveBytes: 0,
            availableCapacity: { _ in nil }
        )

        let reservation = try await budget.reserve(
            ownerID: "cache",
            chargeID: "zero-reserve",
            kind: .mediaCache,
            maximumPhysicalBytes: 1
        )
        budget.cancel(reservation)
    }

    @Test("nil important-usage capacity falls back to same-volume statfs")
    func nilImportantUsageCapacityUsesFilesystemFallback() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PXEStorageFallback-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let available = BootPayloadStorageBudget.trustworthyAvailableCapacity(
            at: root,
            importantUsageCapacity: nil
        )
        #expect(available != nil)
        #expect(available ?? 0 > 0)
        #expect(BootPayloadStorageBudget.trustworthyAvailableCapacity(
            at: root.appendingPathComponent("missing"),
            importantUsageCapacity: nil
        ) == nil)
        #expect(BootPayloadStorageBudget.trustworthyAvailableCapacity(
            at: root,
            importantUsageCapacity: 123
        ) == 123)
        #expect(BootPayloadStorageBudget.availableByteCount(
            blocks: UInt64(Int64.max) + 1,
            blockSize: 1
        ) == nil)
    }

    @Test("configured ceiling still bounds reservations with ample capacity")
    func configuredCeilingCannotBeExceeded() async throws {
        let budget = try BootPayloadStorageBudget(
            capacityRoot: FileManager.default.temporaryDirectory,
            configuredCeilingBytes: 10,
            minimumFreeSpaceReserveBytes: 0,
            availableCapacity: { _ in Int64.max }
        )
        let first = try await budget.reserve(
            ownerID: "cache",
            chargeID: "first-ceiling-charge",
            kind: .mediaCache,
            maximumPhysicalBytes: 6
        )

        let error = await #expect(throws: BootPayloadStorageBudgetError.self) {
            try await budget.reserve(
                ownerID: "publication",
                chargeID: "second-ceiling-charge",
                kind: .preparedGeneration,
                maximumPhysicalBytes: 5
            )
        }
        #expect(error == .capacityExceeded)
        budget.cancel(first)
    }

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

private actor BootPayloadStorageEvictionCounter {
    private(set) var evictionCount = 0

    func recordEviction() {
        evictionCount += 1
    }
}
