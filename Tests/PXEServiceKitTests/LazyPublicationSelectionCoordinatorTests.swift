import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Lazy publication selection lifecycle", .serialized)
struct LazyPublicationSelectionCoordinatorTests {
    @Test("prepared generation ownership counts reuse and releases exactly once per selection")
    func preparedGenerationOwnershipIsCounted() {
        let sharedGenerationID = UUID()
        var ownership = LazyPublicationPreparedGenerationOwnership()

        ownership.recordRetain(sharedGenerationID)
        ownership.recordRetain(sharedGenerationID)
        let firstRetirement = ownership.consumeRetirement(sharedGenerationID)
        let secondRetirement = ownership.consumeRetirement(sharedGenerationID)
        let duplicateRetirement = ownership.consumeRetirement(sharedGenerationID)
        #expect(firstRetirement)
        #expect(secondRetirement)
        #expect(!duplicateRetirement)
        #expect(ownership.isEmpty)
    }

    @Test("stop drain preserves the exact count for every prepared generation")
    func preparedGenerationOwnershipDrainIsExact() {
        let first = UUID()
        let second = UUID()
        var ownership = LazyPublicationPreparedGenerationOwnership()

        ownership.recordRetain(first)
        ownership.recordRetain(first)
        ownership.recordRetain(second)
        let drained = Dictionary(uniqueKeysWithValues: ownership.drain().map {
            ($0.generationID, $0.count)
        })

        #expect(drained[first] == 2)
        #expect(drained[second] == 1)
        #expect(ownership.isEmpty)
    }

    @Test("expired loaded selections retire their exact prepared generation")
    func expiryRetiresExactPreparedGeneration() async throws {
        let clock = LockedLazyPublicationClock()
        let recorder = LazyPublicationRetirementRecorder()
        let preparedGenerationID = UUID()
        let coordinator = try LazyPublicationSelectionCoordinator(
            maximumTrackedSelections: 2,
            terminalLifetime: 60,
            now: clock.now,
            preparation: { _, _ in
                try Self.loadedResult(generationID: preparedGenerationID)
            },
            retirement: { retirement in
                await recorder.record(retirement)
            }
        )
        let first = try Self.request(index: 1)

        do {
            _ = await coordinator.outcome(for: first, clientBinding: Self.clientBinding(1))
            _ = try await Self.waitForLoaded(
                coordinator,
                request: first,
                clientBinding: Self.clientBinding(1)
            )

            clock.advance(by: 61)
            let second = try Self.request(index: 2)
            _ = await coordinator.outcome(for: second, clientBinding: Self.clientBinding(2))

            let retirement = try #require((await recorder.snapshot()).first)
            #expect(retirement.catalogueGenerationID == first.catalogueGenerationID)
            #expect(retirement.capabilityToken == first.capabilityToken)
            #expect(retirement.clientBinding == Self.clientBinding(1))
            #expect(retirement.preparedGenerationID == preparedGenerationID)
            #expect(retirement.removesSelectionState)
            await coordinator.invalidateSelections()
        } catch {
            await coordinator.invalidateSelections()
            throw error
        }
    }

    @Test("capacity eviction retires the oldest terminal selection")
    func capacityEvictionRetiresOldestTerminalSelection() async throws {
        let clock = LockedLazyPublicationClock()
        let recorder = LazyPublicationRetirementRecorder()
        let firstGenerationID = UUID()
        let secondGenerationID = UUID()
        let preparation = SequencedLazyPublicationPreparation(results: [
            try Self.loadedResult(generationID: firstGenerationID),
            try Self.loadedResult(generationID: secondGenerationID),
        ])
        let coordinator = try LazyPublicationSelectionCoordinator(
            maximumTrackedSelections: 1,
            terminalLifetime: 3_600,
            now: clock.now,
            preparation: { request, binding in
                await preparation.next(request: request, clientBinding: binding)
            },
            retirement: { retirement in
                await recorder.record(retirement)
            }
        )
        let first = try Self.request(index: 3)
        let second = try Self.request(index: 4)

        do {
            _ = await coordinator.outcome(for: first, clientBinding: Self.clientBinding(3))
            _ = try await Self.waitForLoaded(
                coordinator,
                request: first,
                clientBinding: Self.clientBinding(3)
            )
            clock.advance(by: 1)
            _ = await coordinator.outcome(for: second, clientBinding: Self.clientBinding(4))

            let retirement = try #require((await recorder.snapshot()).first)
            #expect(retirement.capabilityToken == first.capabilityToken)
            #expect(retirement.preparedGenerationID == firstGenerationID)
            #expect(retirement.removesSelectionState)
            await coordinator.invalidateSelections()
        } catch {
            await coordinator.invalidateSelections()
            throw error
        }
    }

    @Test("blocked capacity retirement reserves strict admission authority")
    func blockedCapacityRetirementReservesAdmissionAuthority() async throws {
        let retirementGate = LazyPublicationVoidGate()
        let recorder = LazyPublicationRetirementRecorder()
        let firstGenerationID = UUID()
        let secondGenerationID = UUID()
        let preparation = SequencedLazyPublicationPreparation(results: [
            try Self.loadedResult(generationID: firstGenerationID),
            try Self.loadedResult(generationID: secondGenerationID),
        ])
        let coordinator = try LazyPublicationSelectionCoordinator(
            maximumConcurrentPreparations: 1,
            maximumStartsPerMinutePerClient: 1,
            maximumTrackedSelections: 1,
            preparation: { request, binding in
                await preparation.next(request: request, clientBinding: binding)
            },
            retirement: { retirement in
                await recorder.record(retirement)
                await retirementGate.wait()
            }
        )
        let first = try Self.request(index: 20)
        let admitted = try Self.request(index: 21)
        let reentrant = try Self.request(index: 22)
        let admittedBinding = Self.clientBinding(21)

        var admission: Task<PXECore.BootCatalogueSelectionOutcome, Never>?
        do {
            _ = await coordinator.outcome(for: first, clientBinding: Self.clientBinding(20))
            _ = try await Self.waitForLoaded(
                coordinator,
                request: first,
                clientBinding: Self.clientBinding(20)
            )

            let admissionTask = Task {
                await coordinator.outcome(for: admitted, clientBinding: admittedBinding)
            }
            admission = admissionTask
            try await Self.waitForGate(retirementGate)

            let reserved = await coordinator.snapshot()
            #expect(reserved.preparingCount == 1)
            #expect(reserved.trackedSelectionCount == 1)
            let blockedRetirement = try #require((await recorder.snapshot()).first)
            #expect(blockedRetirement.preparedGenerationID == firstGenerationID)

            let concurrent = await coordinator.outcome(
                for: reentrant,
                clientBinding: admittedBinding
            )
            #expect(concurrent == .unavailable(
                reason: "The preparation queue is busy. Return to the catalogue and retry."
            ))
            #expect(await preparation.count == 1)

            await retirementGate.resume()
            #expect(await admissionTask.value == .preparing(retryAfterSeconds: 2))
            _ = try await Self.waitForLoaded(
                coordinator,
                request: admitted,
                clientBinding: admittedBinding
            )

            let terminal = await coordinator.snapshot()
            #expect(terminal.preparingCount == 0)
            #expect(terminal.loadedCount == 1)
            #expect(terminal.trackedSelectionCount == 1)
            #expect(await preparation.count == 2)
            let rateLimited = await coordinator.outcome(
                for: reentrant,
                clientBinding: admittedBinding
            )
            #expect(rateLimited == .unavailable(
                reason: "Too many preparations were requested for this client. Retry shortly."
            ))

            await coordinator.invalidateSelections()
            let retiredGenerationIDs = await recorder.snapshot().compactMap(\.preparedGenerationID)
            #expect(retiredGenerationIDs == [firstGenerationID, secondGenerationID])
        } catch {
            await retirementGate.resume()
            admission?.cancel()
            if let admission { _ = await admission.value }
            await coordinator.invalidateSelections()
            throw error
        }
    }

    @Test("late completion releases its pin without removing a replacement selection")
    func lateCompletionPreservesReplacementSelection() async throws {
        let recorder = LazyPublicationRetirementRecorder()
        let firstGenerationID = UUID()
        let secondGenerationID = UUID()
        let firstResult = try Self.loadedResult(generationID: firstGenerationID)
        let firstGate = LazyPublicationResultGate()
        let preparation = SequencedLazyPublicationPreparation(
            results: [try Self.loadedResult(generationID: secondGenerationID)],
            firstGate: firstGate
        )
        let coordinator = try LazyPublicationSelectionCoordinator(
            maximumTrackedSelections: 2,
            terminalLifetime: 60,
            preparation: { request, binding in
                await preparation.next(request: request, clientBinding: binding)
            },
            retirement: { retirement in
                await recorder.record(retirement)
            }
        )
        let request = try Self.request(index: 5)
        let binding = Self.clientBinding(5)

        do {
            _ = await coordinator.outcome(for: request, clientBinding: binding)
            try await Self.waitForGate(firstGate)
            await coordinator.invalidateSelections()

            _ = await coordinator.outcome(for: request, clientBinding: binding)
            _ = try await Self.waitForLoaded(
                coordinator,
                request: request,
                clientBinding: binding
            )
            await firstGate.resume(with: firstResult)

            let lateRetirement = try await Self.waitForRetirement(
                recorder,
                preparedGenerationID: firstGenerationID
            )
            #expect(!lateRetirement.removesSelectionState)
            let snapshot = await coordinator.snapshot()
            #expect(snapshot.loadedCount == 1)
            #expect(snapshot.trackedSelectionCount == 1)

            await coordinator.invalidateSelections()
            let finalRetirement = try await Self.waitForRetirement(
                recorder,
                preparedGenerationID: secondGenerationID
            )
            #expect(finalRetirement.removesSelectionState)
        } catch {
            await coordinator.invalidateSelections()
            await firstGate.resume(with: firstResult)
            throw error
        }
    }

    @Test("a key cannot be recreated while its asynchronous retirement is in flight")
    func retirementBlocksSameKeyRecreation() async throws {
        let clock = LockedLazyPublicationClock()
        let retirementGate = LazyPublicationVoidGate()
        let preparation = SequencedLazyPublicationPreparation(results: [
            try Self.loadedResult(generationID: UUID()),
            try Self.loadedResult(generationID: UUID()),
        ])
        let coordinator = try LazyPublicationSelectionCoordinator(
            maximumTrackedSelections: 2,
            terminalLifetime: 60,
            now: clock.now,
            preparation: { request, binding in
                await preparation.next(request: request, clientBinding: binding)
            },
            retirement: { _ in
                await retirementGate.wait()
            }
        )
        let first = try Self.request(index: 6)
        let firstBinding = Self.clientBinding(6)
        var trigger: Task<PXECore.BootCatalogueSelectionOutcome, Never>?
        do {
            _ = await coordinator.outcome(for: first, clientBinding: firstBinding)
            _ = try await Self.waitForLoaded(
                coordinator,
                request: first,
                clientBinding: firstBinding
            )

            clock.advance(by: 61)
            let second = try Self.request(index: 7)
            let triggerTask = Task {
                await coordinator.outcome(for: second, clientBinding: Self.clientBinding(7))
            }
            trigger = triggerTask
            try await Self.waitForGate(retirementGate)

            let concurrent = await coordinator.outcome(
                for: first,
                clientBinding: firstBinding
            )
            #expect(concurrent == .preparing(retryAfterSeconds: 1))
            #expect(await preparation.count == 1)

            await retirementGate.resume()
            _ = await triggerTask.value
            try await Self.waitForPreparationCount(preparation, expected: 2)
            #expect(await preparation.count == 2)
            await coordinator.invalidateSelections()
        } catch {
            await retirementGate.resume()
            trigger?.cancel()
            if let trigger { _ = await trigger.value }
            await coordinator.invalidateSelections()
            throw error
        }
    }

    @Test("more than eight expired selections retire without exhausting tracking")
    func repeatedExpiredSelectionsRemainBounded() async throws {
        let clock = LockedLazyPublicationClock()
        let recorder = LazyPublicationRetirementRecorder()
        let coordinator = try LazyPublicationSelectionCoordinator(
            maximumTrackedSelections: 2,
            terminalLifetime: 60,
            now: clock.now,
            preparation: { _, _ in
                try Self.loadedResult(generationID: UUID())
            },
            retirement: { retirement in
                await recorder.record(retirement)
            }
        )

        do {
            for index in 10..<19 {
                let request = try Self.request(index: index)
                let binding = Self.clientBinding(index)
                let first = await coordinator.outcome(for: request, clientBinding: binding)
                guard case .preparing = first else {
                    Issue.record("Selection \(index) did not enter preparation: \(first)")
                    throw LazyPublicationTestFailure.unexpectedOutcome
                }
                _ = try await Self.waitForLoaded(
                    coordinator,
                    request: request,
                    clientBinding: binding
                )
                clock.advance(by: 61)
            }
            await coordinator.invalidateSelections()

            let retirements = await recorder.snapshot().filter {
                $0.preparedGenerationID != nil
            }
            #expect(retirements.count == 9)
            #expect(Set(retirements.compactMap(\.preparedGenerationID)).count == 9)
            #expect(retirements.allSatisfy { $0.removesSelectionState })
            let snapshot = await coordinator.snapshot()
            #expect(snapshot.trackedSelectionCount == 0)
        } catch {
            await coordinator.invalidateSelections()
            throw error
        }
    }

    private static func waitForLoaded(
        _ coordinator: LazyPublicationSelectionCoordinator,
        request: LazyPublicationControlRequest,
        clientBinding: String
    ) async throws -> PXECore.BootCatalogueSelectionOutcome {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while true {
            try Task.checkCancellation()
            let outcome = await coordinator.outcome(
                for: request,
                clientBinding: clientBinding
            )
            switch outcome {
            case .loaded:
                return outcome
            case .unavailable:
                Issue.record("Selection became unavailable while waiting for loading: \(outcome)")
                throw LazyPublicationTestFailure.unexpectedOutcome
            case .preparing:
                try await waitForProgress(until: deadline)
            }
        }
    }

    private static func waitForGate(_ gate: LazyPublicationResultGate) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while true {
            try Task.checkCancellation()
            if await gate.hasWaiter { return }
            try await waitForProgress(until: deadline)
        }
    }

    private static func waitForGate(_ gate: LazyPublicationVoidGate) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while true {
            try Task.checkCancellation()
            if await gate.hasWaiter { return }
            try await waitForProgress(until: deadline)
        }
    }

    private static func waitForPreparationCount(
        _ preparation: SequencedLazyPublicationPreparation,
        expected: Int
    ) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while true {
            try Task.checkCancellation()
            if await preparation.count == expected { return }
            try await waitForProgress(until: deadline)
        }
    }

    private static func waitForRetirement(
        _ recorder: LazyPublicationRetirementRecorder,
        preparedGenerationID: UUID
    ) async throws -> LazyPublicationSelectionRetirement {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while true {
            try Task.checkCancellation()
            if let value = await recorder.snapshot().first(where: {
                $0.preparedGenerationID == preparedGenerationID
            }) {
                return value
            }
            try await waitForProgress(until: deadline)
        }
    }

    private static func waitForProgress(until deadline: ContinuousClock.Instant) async throws {
        try Task.checkCancellation()
        let clock = ContinuousClock()
        guard clock.now < deadline else { throw LazyPublicationTestFailure.timedOut }
        try await clock.sleep(
            until: min(clock.now.advanced(by: .milliseconds(1)), deadline)
        )
    }

    private static func request(index: Int) throws -> LazyPublicationControlRequest {
        try LazyPublicationControlRequest(
            catalogueGenerationID: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!,
            capabilityToken: String(format: "%064x", index),
            clientAddress: "192.0.2.\((index % 200) + 1)"
        )
    }

    private static func clientBinding(_ index: Int) -> String {
        String(format: "%012x", index)
    }

    private static func loadedResult(
        generationID: UUID
    ) throws -> LazyPublicationPreparationResult {
        .loaded(
            generationID: generationID,
            identity: try PXECore.BootCataloguePayloadIdentity(
                profileID: UUID(uuidString: "20000000-0000-0000-0000-000000000001")!,
                profileRevision: 1,
                imageID: UUID(uuidString: "30000000-0000-0000-0000-000000000001")!,
                sourceContentSHA256: String(repeating: "a", count: 64),
                preparedPayloadSHA256: String(repeating: "b", count: 64)
            ),
            bootScriptPath: try PXECore.ManagedRelativePath("boot/selection.ipxe")
        )
    }
}

private enum LazyPublicationTestFailure: Error {
    case timedOut
    case unexpectedOutcome
}

private final class LockedLazyPublicationClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value = Date(timeIntervalSince1970: 1_000)

    func now() -> Date {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func advance(by interval: TimeInterval) {
        lock.lock()
        value = value.addingTimeInterval(interval)
        lock.unlock()
    }
}

private actor LazyPublicationRetirementRecorder {
    private var values: [LazyPublicationSelectionRetirement] = []

    func record(_ value: LazyPublicationSelectionRetirement) {
        values.append(value)
    }

    func snapshot() -> [LazyPublicationSelectionRetirement] {
        values
    }
}

private actor LazyPublicationResultGate {
    private var continuation: CheckedContinuation<LazyPublicationPreparationResult, Never>?
    private var queued: LazyPublicationPreparationResult?

    var hasWaiter: Bool { continuation != nil }

    func wait() async -> LazyPublicationPreparationResult {
        if let queued {
            self.queued = nil
            return queued
        }
        return await withCheckedContinuation { continuation = $0 }
    }

    func resume(with result: LazyPublicationPreparationResult) {
        if let continuation {
            self.continuation = nil
            continuation.resume(returning: result)
        } else {
            queued = result
        }
    }
}

private actor LazyPublicationVoidGate {
    private var continuation: CheckedContinuation<Void, Never>?
    private var isOpen = false

    var hasWaiter: Bool { continuation != nil }

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { continuation = $0 }
    }

    func resume() {
        isOpen = true
        if let continuation {
            self.continuation = nil
            continuation.resume()
        }
    }
}

private actor SequencedLazyPublicationPreparation {
    private var results: [LazyPublicationPreparationResult]
    private let firstGate: LazyPublicationResultGate?
    private var invocationCount = 0

    var count: Int { invocationCount }

    init(
        results: [LazyPublicationPreparationResult],
        firstGate: LazyPublicationResultGate? = nil
    ) {
        self.results = results
        self.firstGate = firstGate
    }

    func next(
        request _: LazyPublicationControlRequest,
        clientBinding _: String
    ) async -> LazyPublicationPreparationResult {
        invocationCount += 1
        if invocationCount == 1, let firstGate {
            return await firstGate.wait()
        }
        guard !results.isEmpty else {
            return .unavailable(reason: "The test preparation sequence was exhausted.")
        }
        return results.removeFirst()
    }
}
