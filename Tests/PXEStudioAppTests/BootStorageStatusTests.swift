import Foundation
import PXECore
import Testing
@testable import PXEServiceKit
@testable import PXEStudioApp

@MainActor
@Suite("Boot-preparation storage status", .timeLimit(.minutes(1)))
struct BootStorageStatusTests {
    @Test("headroom subtracts pending work and preserves the free-space reserve")
    func headroomUsesBothLimits() throws {
        let volumeLimited = try StudioBootStorageSummary(storageStatus(
            available: 15, reserve: 10, ceiling: 64, committed: 20, pending: 3
        ))
        #expect(volumeLimited.budgetHeadroomBytes == 41)
        #expect(volumeLimited.preparationHeadroomBytes == 2)
        #expect(!volumeLimited.capacityIsBelowReserve)

        let quotaLimited = try StudioBootStorageSummary(storageStatus(
            available: 100, reserve: 10, ceiling: 64, committed: 60, pending: 3
        ))
        #expect(quotaLimited.preparationHeadroomBytes == 1)
        let belowReserve = try StudioBootStorageSummary(storageStatus(
            available: 12, reserve: 10, ceiling: 64, committed: 20, pending: 3
        ))
        #expect(belowReserve.preparationHeadroomBytes == 0)
        #expect(belowReserve.capacityIsBelowReserve)
    }

    @Test("unknown capacity remains unknown, independently of known zero capacity")
    func unknownIsNotZero() throws {
        let unknown = try StudioBootStorageSummary(storageStatus(available: nil))
        let full = try StudioBootStorageSummary(storageStatus(available: 0))
        #expect(unknown.availableCapacityBytes == nil)
        #expect(unknown.preparationHeadroomBytes == nil)
        #expect(!unknown.capacityIsBelowReserve)
        #expect(full.availableCapacityBytes == 0)
        #expect(full.preparationHeadroomBytes == 0)
        #expect(full.capacityIsBelowReserve)
    }

    @Test("pruning estimates include only evictable unpinned media-cache charges")
    func protectedPayloadsAreNotCleanupTargets() throws {
        let specifications: [(BootPayloadStorageKind, Int64, Int, Bool)] = [
            (.mediaCache, 5, 0, true),
            (.mediaCache, 7, 1, true),
            (.mediaCache, 2, 0, false),
            (.preparedGeneration, 4, 0, true),
            (.activeGeneration, 9, 1, false),
            (.previousGeneration, 3, 1, false),
            (.retainedGeneration, 11, 0, false),
        ]
        let charges = try specifications.enumerated().map { index, item in
            try BootPayloadStorageCharge(
                ownerID: "test-cache", chargeID: "charge-\(index)", kind: item.0,
                physicalBytes: item.1, lastAccessedAt: .distantPast,
                pinCount: item.2, isEvictable: item.3
            )
        }
        let summary = try StudioBootStorageSummary(storageStatus(committed: 41, charges: charges))
        #expect(summary.eligibleCachePhysicalBytes == 5)
        #expect(summary.protectedPhysicalBytes == 36)
    }

    @Test("overflow cannot turn exhausted preparation space into positive headroom")
    func overflowingUseIsExhausted() throws {
        let summary = try StudioBootStorageSummary(storageStatus(
            available: .max, reserve: 10, ceiling: .max, committed: .max, pending: .max
        ))
        #expect(summary.budgetHeadroomBytes == 0)
        #expect(summary.preparationHeadroomBytes == 0)
        #expect(summary.capacityIsBelowReserve)
    }

    @Test("invalid negative measurements are rejected instead of rendered as zero")
    func invalidMeasurementIsRejected() {
        #expect(throws: (any Error).self) {
            try StudioBootStorageSummary(storageStatus(available: -1))
        }
    }

    @Test("an unavailable read retains the last measurement as stale and recovery replaces it")
    func failureRetainsLastKnownMeasurement() async {
        var read = 0
        let monitor = StudioBootStorageMonitor {
            read += 1
            if read == 2 { throw BootPayloadStorageStatusError.storageUnavailable }
            return storageStatus(available: read == 1 ? 50 : nil, measuredAt: Date(timeIntervalSince1970: Double(read)))
        }
        await monitor.refresh()
        let first = monitor.summary
        await monitor.refresh()
        #expect(monitor.summary == first)
        #expect(monitor.isStale)
        #expect(monitor.failureMessage?.contains("Reconnect") == true)
        await monitor.refresh()
        #expect(!monitor.isStale)
        #expect(monitor.failureMessage == nil)
        #expect(monitor.summary?.availableCapacityBytes == nil)
        #expect(monitor.summary?.measuredAt == Date(timeIntervalSince1970: 3))
    }

    @Test("overlapping storage refreshes share one underlying read")
    func concurrentRefreshesAreCoalesced() async throws {
        let gate = StorageReadGate()
        let monitor = StudioBootStorageMonitor(load: gate.read)
        var finished = 0
        var secondEntered = false
        let first = Task { await monitor.refresh(); finished += 1 }
        let second = Task { secondEntered = true; await monitor.refresh(); finished += 1 }
        defer {
            gate.resolveAll(with: storageStatus())
            first.cancel()
            second.cancel()
            monitor.stop()
        }
        try #require(await boundedWait { gate.calls == 1 && secondEntered })
        #expect(monitor.isRefreshing)
        #expect(gate.calls == 1)
        gate.resolve(1, with: storageStatus())
        try #require(await boundedWait { finished == 2 })
        await first.value
        await second.value
        #expect(!monitor.isRefreshing)
        #expect(monitor.summary != nil)
    }

    @Test("cancelled uncooperative reads retain admission and cannot publish late values")
    func cancellationSuppressesLateValues() async throws {
        let gate = StorageReadGate()
        var loads = 0
        let original = storageStatus(available: 40, measuredAt: Date(timeIntervalSince1970: 1))
        let late = storageStatus(available: 50, measuredAt: Date(timeIntervalSince1970: 2))
        let monitor = StudioBootStorageMonitor {
            loads += 1
            if loads == 1 { return original }
            return try await gate.read()
        }
        await monitor.refresh()
        var finished = 0
        let first = Task { await monitor.refresh(); finished += 1 }
        var secondEntered = false
        let second = Task { secondEntered = true; await monitor.refresh(); finished += 1 }
        defer {
            gate.resolveAll(with: late)
            first.cancel()
            second.cancel()
            monitor.stop()
        }
        try #require(await boundedWait { gate.calls == 1 && secondEntered })
        monitor.cancelRefresh()
        #expect(monitor.isRefreshing)
        #expect(loads == 2)
        gate.resolve(1, with: late)
        try #require(await boundedWait { finished == 2 })
        #expect(monitor.summary?.measuredAt == original.measuredAt)
        #expect(monitor.isStale)
        #expect(monitor.failureMessage == nil)
    }

    @Test("post-prune refresh waits for an old read to retire before measuring again")
    func postPruneReadCannotReusePrePruneCapacity() async throws {
        let gate = StorageReadGate()
        let monitor = StudioBootStorageMonitor(load: gate.read)
        var firstFinished = false
        var pruneFinished = false
        let first = Task { await monitor.refresh(); firstFinished = true }
        var afterPrune: Task<Void, Never>?
        var followUpEntered = false
        defer {
            gate.resolveAll(with: storageStatus())
            first.cancel()
            afterPrune?.cancel()
            monitor.stop()
        }
        try #require(await boundedWait { gate.calls == 1 })
        afterPrune = Task {
            followUpEntered = true
            await monitor.refreshAfterCachePrune()
            pruneFinished = true
        }
        try #require(await boundedWait { followUpEntered })
        gate.resolve(1, with: storageStatus(available: 12))
        try #require(await boundedWait { gate.calls == 2 })
        #expect(monitor.summary == nil)
        gate.resolve(2, with: storageStatus(available: 40))
        try #require(await boundedWait { firstFinished && pruneFinished })
        #expect(monitor.summary?.availableCapacityBytes == 40)
        #expect(!monitor.isStale)
    }

    @Test("storage inspection works with the runner unregistered and does not start or mutate the workspace")
    func readIsIndependentOfRunnerAdmission() async {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.requiresEnabledRunner = true
        service.bootPayloadStorageStatusHandler = { storageStatus() }
        let preferences = StoragePreferencesStore()
        let model = StudioAppModel(service: service, preferencesStore: preferences)
        model.helperStatus = .notRegistered
        model.hasManagementOwner = false
        let before = model.snapshot
        await model.bootStorage.refresh()
        #expect(model.bootStorage.summary != nil)
        #expect(service.bootPayloadStorageStatusCalls == 1)
        #expect(service.startCalls == 0)
        #expect(service.stopCalls == 0)
        #expect(service.refreshSnapshotCalls == 0)
        #expect(service.listLibrarySourcesCalls == 0)
        #expect(model.snapshot.revision == before.revision)
        #expect(model.snapshot.phase == before.phase)
        #expect(model.snapshot.connectionState == before.connectionState)
        #expect(model.snapshot.generatedAt == before.generatedAt)
        #expect(model.snapshot.images == before.images)
        #expect(model.snapshot.profiles == before.profiles)
        #expect(model.operations.history.isEmpty)
        #expect(preferences.saves == 0)
        #expect(model.presentedError == nil)
    }

    @Test("existing source-cache pruning refreshes storage without weakening mutation admission")
    func sourcePruneRefreshesStorage() async throws {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        var capacity: Int64 = 20
        service.bootPayloadStorageStatusHandler = { storageStatus(available: capacity) }
        let bookmark = Data("bookmark".utf8)
        let source = StudioLibrarySource(
            name: "Install Media", isEnabled: true, bookmarkData: bookmark,
            bookmarkSHA256: LibrarySource.digest(bookmark), folderDisplayHint: "Install Media"
        )
        service.librarySourceCachePruneResults = [.success(.init(
            commandID: UUID(), sourceID: source.id, expectedSourceRevision: source.revision,
            prunedFileCount: 2, prunedByteCount: 42, cacheWasPresent: true
        ))]
        let model = StudioAppModel(service: service, preferencesStore: StoragePreferencesStore())
        model.librarySources = [source]
        await model.bootStorage.refresh()
        capacity = 40
        model.pruneLibrarySourceDerivedCache(source.id)
        defer { model.bootStorage.stop() }
        try #require(await boundedWait {
            service.bootPayloadStorageStatusCalls == 2 && !model.bootStorage.isRefreshing
        })
        #expect(service.prunedLibrarySourceCaches.map(\.id) == [source.id])
        #expect(model.bootStorage.summary?.availableCapacityBytes == 40)
        #expect(service.startCalls == 0)
        #expect(model.presentedError == nil)
    }

    @Test("source-cache mutation stays blocked without retained service authority")
    func mutationAuthorityIsPreserved() {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = true
        let bookmark = Data("bookmark".utf8)
        let source = StudioLibrarySource(
            name: "Install Media", isEnabled: true, bookmarkData: bookmark,
            bookmarkSHA256: LibrarySource.digest(bookmark), folderDisplayHint: "Install Media"
        )
        let model = StudioAppModel(service: service, preferencesStore: StoragePreferencesStore())
        model.helperStatus = .notRegistered
        model.librarySources = [source]
        model.pruneLibrarySourceDerivedCache(source.id)
        #expect(service.prunedLibrarySourceCaches.isEmpty)
        #expect(service.bootPayloadStorageStatusCalls == 0)
        #expect(model.operations.history.isEmpty)
        #expect(model.presentedError != nil)
    }

    @Test("termination prevents a queued post-prune refresh from starting new work")
    func stopRetiresAndPreventsFollowUp() async throws {
        let gate = StorageReadGate()
        let monitor = StudioBootStorageMonitor(load: gate.read)
        var finished = 0
        let first = Task { await monitor.refresh(); finished += 1 }
        var followUp: Task<Void, Never>?
        var followUpEntered = false
        defer {
            monitor.stop()
            gate.resolveAll(with: storageStatus())
            first.cancel()
            followUp?.cancel()
        }
        try #require(await boundedWait { gate.calls == 1 })
        followUp = Task {
            followUpEntered = true
            await monitor.refreshAfterCachePrune()
            finished += 1
        }
        try #require(await boundedWait { followUpEntered })
        monitor.stop()
        gate.resolve(1, with: storageStatus())
        try #require(await boundedWait { finished == 2 })
        await monitor.refresh()
        #expect(gate.calls == 1)
        #expect(monitor.summary == nil)
    }
}

private func storageStatus(
    available: Int64? = 50,
    reserve: Int64 = 10,
    ceiling: Int64 = 64,
    committed: Int64 = 0,
    pending: Int64 = 0,
    charges: [BootPayloadStorageCharge] = [],
    measuredAt: Date = Date(timeIntervalSince1970: 1)
) -> BootPayloadStorageStatus {
    BootPayloadStorageStatus(
        measuredAt: measuredAt,
        capacityRoot: URL(fileURLWithPath: "/Volumes/Test Storage/Library"),
        volume: .init(volumeURL: URL(fileURLWithPath: "/Volumes/Test Storage"), name: "Test Storage",
                      uuid: "fixture-volume", isInternal: false, isRemovable: true),
        budget: .init(
            configuredCeilingBytes: ceiling, minimumFreeSpaceReserveBytes: reserve,
            committedPhysicalBytes: committed, pendingMaximumPhysicalBytes: pending,
            availableCapacityBytes: available, charges: charges
        )
    )
}

@MainActor
private final class StorageReadGate {
    private(set) var calls = 0
    private var continuations: [Int: CheckedContinuation<BootPayloadStorageStatus, any Error>] = [:]

    func read() async throws -> BootPayloadStorageStatus {
        calls += 1
        let call = calls
        // Intentionally ignores cancellation until physical completion.
        return try await withCheckedThrowingContinuation { continuations[call] = $0 }
    }

    func resolve(_ call: Int, with value: BootPayloadStorageStatus) {
        continuations.removeValue(forKey: call)?.resume(returning: value)
    }

    func resolveAll(with value: BootPayloadStorageStatus) {
        let pending = continuations.values
        continuations.removeAll()
        for continuation in pending { continuation.resume(returning: value) }
    }
}

@MainActor
private final class StoragePreferencesStore: StudioPreferencesStoring {
    private(set) var saves = 0
    func load() -> StudioPreferences { StudioPreferences() }
    func save(_ preferences: StudioPreferences) { saves += 1 }
}

@MainActor
private func boundedWait(_ condition: @MainActor () -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(2))
    while !condition(), clock.now < deadline {
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}
