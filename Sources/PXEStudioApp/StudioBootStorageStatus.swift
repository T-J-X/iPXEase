import Foundation
import Observation
import PXEServiceKit

/// A presentation of the actual payload ledger, rather than original ISO sizes.
struct StudioBootStorageSummary: Equatable, Sendable {
    let measuredAt: Date
    let capacityRoot: URL
    let volume: BootPayloadStorageVolumeObservation
    let availableCapacityBytes: Int64?
    let minimumFreeSpaceReserveBytes: Int64
    let configuredCeilingBytes: Int64
    let committedPhysicalBytes: Int64
    let pendingMaximumPhysicalBytes: Int64
    let eligibleCachePhysicalBytes: Int64
    let protectedPhysicalBytes: Int64
    let budgetHeadroomBytes: Int64
    let preparationHeadroomBytes: Int64?

    init(_ status: BootPayloadStorageStatus) throws {
        let budget = status.budget
        guard budget.configuredCeilingBytes >= 0,
              budget.minimumFreeSpaceReserveBytes >= 0,
              budget.committedPhysicalBytes >= 0,
              budget.pendingMaximumPhysicalBytes >= 0,
              budget.availableCapacityBytes.map({ $0 >= 0 }) ?? true,
              budget.charges.allSatisfy({ $0.physicalBytes >= 0 && $0.pinCount >= 0 }) else {
            throw StudioBootStorageMeasurementError.invalid
        }
        measuredAt = status.measuredAt
        capacityRoot = status.capacityRoot
        volume = status.volume
        availableCapacityBytes = budget.availableCapacityBytes
        minimumFreeSpaceReserveBytes = budget.minimumFreeSpaceReserveBytes
        configuredCeilingBytes = budget.configuredCeilingBytes
        committedPhysicalBytes = budget.committedPhysicalBytes
        pendingMaximumPhysicalBytes = budget.pendingMaximumPhysicalBytes

        let eligibleCache = budget.charges.filter {
            $0.kind == .mediaCache && $0.isEvictable && $0.pinCount == 0
        }
        eligibleCachePhysicalBytes = eligibleCache.reduce(0) {
            Self.saturatingAdd($0, $1.physicalBytes)
        }
        // Prepared, active, previous and retained generations are not targets
        // of the existing source-cache prune action, even if not currently pinned.
        protectedPhysicalBytes = Self.subtractingFloor(
            budget.committedPhysicalBytes, eligibleCachePhysicalBytes
        )
        let budgetUse = Self.saturatingAdd(
            budget.committedPhysicalBytes, budget.pendingMaximumPhysicalBytes
        )
        budgetHeadroomBytes = Self.subtractingFloor(budget.configuredCeilingBytes, budgetUse)
        if let available = budget.availableCapacityBytes {
            let reserved = Self.saturatingAdd(
                budget.minimumFreeSpaceReserveBytes, budget.pendingMaximumPhysicalBytes
            )
            preparationHeadroomBytes = min(
                budgetHeadroomBytes, Self.subtractingFloor(available, reserved)
            )
        } else {
            preparationHeadroomBytes = nil
        }
    }

    var capacityIsBelowReserve: Bool {
        guard let availableCapacityBytes else { return false }
        let (reserved, overflow) = minimumFreeSpaceReserveBytes.addingReportingOverflow(
            pendingMaximumPhysicalBytes
        )
        return overflow || availableCapacityBytes < reserved
    }

    private static func saturatingAdd(_ lhs: Int64, _ rhs: Int64) -> Int64 {
        let (sum, overflow) = lhs.addingReportingOverflow(rhs)
        return overflow ? .max : sum
    }

    private static func subtractingFloor(_ lhs: Int64, _ rhs: Int64) -> Int64 {
        lhs > rhs ? lhs - rhs : 0
    }
}

private enum StudioBootStorageMeasurementError: LocalizedError {
    case invalid

    var errorDescription: String? {
        "The storage measurement was invalid. Refresh to read the current library volume."
    }
}

/// Explicit, coalesced advisory reads. A cancelled request keeps admission until
/// the underlying read returns; its late value cannot replace the last snapshot.
@MainActor
@Observable
final class StudioBootStorageMonitor {
    private var state = StudioLoadableState<StudioBootStorageSummary?>(value: nil)
    @ObservationIgnored private let load: @MainActor () async throws -> BootPayloadStorageStatus
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var isStopped = false

    init(load: @escaping @MainActor () async throws -> BootPayloadStorageStatus) {
        self.load = load
    }

    var summary: StudioBootStorageSummary? { state.value }
    var isRefreshing: Bool { state.phase.isLoading }
    var isStale: Bool { state.freshness == .stale }
    var failureMessage: String? { state.failure?.message }

    func refresh() async {
        guard !isStopped else { return }
        if let refreshTask {
            await refreshTask.value
            return
        }
        state.beginLoading()
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.refreshTask = nil }
            do {
                try Task.checkCancellation()
                let status = try await self.load()
                try Task.checkCancellation()
                let summary = try StudioBootStorageSummary(status)
                self.state.succeed(with: summary, observedAt: summary.measuredAt)
            } catch is CancellationError {
                self.state.cancelLoading()
                self.state.markStale()
            } catch {
                if Task.isCancelled {
                    self.state.cancelLoading()
                    self.state.markStale()
                } else {
                    self.state.fail(error.localizedDescription)
                }
            }
        }
        refreshTask = task
        await task.value
    }

    /// Cleanup may have changed both the ledger and volume capacity. Wait for
    /// an older read to retire before obtaining the post-cleanup measurement.
    func refreshAfterCachePrune() async {
        guard !isStopped else { return }
        state.markStale()
        if let refreshTask {
            refreshTask.cancel()
            await refreshTask.value
        }
        await refresh()
    }

    func cancelRefresh() {
        refreshTask?.cancel()
    }

    func stop() {
        isStopped = true
        cancelRefresh()
    }
}
