import Foundation
import Testing
import PXECore
@testable import PXEServiceKit

@Suite("Gemma assistance runtime gate")
struct GemmaAssistanceControllerTests {
    private let identity = String(repeating: "b", count: 64)

    @Test("the unconfirmed default makes zero model calls")
    func unconfirmedDefaultMakesZeroCalls() async throws {
        let classifier = CountingClassifier()
        let controller = GemmaAssistanceController(
            classifier: classifier,
            modelProbe: { .available(modelIdentity: String(repeating: "b", count: 64)) }
        )

        #expect(try await controller.classify(bundle()) == nil)
        #expect(try await controller.interpretSessionFailure(
            stageReached: "tftp",
            errorDescriptions: ["timeout"],
            kernelOutputExcerpt: nil,
            initrdOutputExcerpt: nil,
            profileDisplayName: "Test"
        ) == nil)
        #expect(controller.modelIdentity == nil)
        #expect(classifier.counts == .init(classifications: 0, failureInterpretations: 0))
    }

    @Test("passive policy status leaves unknown readiness and its revision unchanged")
    func passivePolicyStatusDoesNotProbePayload() async throws {
        let classifier = CountingClassifier()
        let probe = ModelProbeCounter(identity: identity)
        let controller = GemmaAssistanceController(
            classifier: classifier, modelProbe: { probe.result() }
        )
        let first = try await controller.policyStatus()
        let repeated = try await controller.policyStatus()
        #expect(first == repeated)
        #expect(first.policy == .disabled)
        #expect(first.availability == .unknown)
        #expect(first.revision == 1)
        #expect(first.modelIdentity == nil)
        #expect(!first.permitsModelInvocation)
        #expect(probe.calls == 0)
        #expect(try await controller.classify(bundle()) == nil)
        #expect(classifier.counts == .init(classifications: 0, failureInterpretations: 0))

        let enabled = try await controller.setPolicy(.init(
            policy: .enabled, expectedRevision: first.revision
        ))
        #expect(enabled.permitsModelInvocation)
        #expect(probe.calls == 1, "Explicit enable must still verify the model payload.")
        let observedEnabled = try await controller.policyStatus()
        #expect(observedEnabled == enabled)
        #expect(probe.calls == 1)

        let disabled = try await controller.setPolicy(.init(
            policy: .disabled, expectedRevision: enabled.revision
        ))
        let observedDisabled = try await controller.policyStatus()
        #expect(observedDisabled == disabled)
        #expect(!observedDisabled.permitsModelInvocation)
        #expect(probe.calls == 1)
    }

    @Test("enable and disable atomically control both model entry points")
    func policyControlsBothEntryPoints() async throws {
        let classifier = CountingClassifier()
        let probe = ModelProbeCounter(identity: identity)
        let controller = GemmaAssistanceController(
            classifier: classifier,
            modelProbe: { probe.result() }
        )
        let observed = try await controller.status()
        #expect(observed.policy == .disabled)
        #expect(observed.availability == .available)
        #expect(controller.modelIdentity == nil)

        let enabled = try await controller.setPolicy(.init(
            policy: .enabled,
            expectedRevision: observed.revision
        ))
        #expect(enabled.permitsModelInvocation)
        #expect(controller.modelIdentity == identity)
        #expect(controller.advisoryExecutionBinding == GemmaAdvisoryExecutionBinding(
            permitsModelInvocation: true,
            assistanceStatusRevision: enabled.revision,
            modelIdentitySHA256: identity
        ))

        #expect(await controller.classify(
            bundle(),
            boundTo: controller.advisoryExecutionBinding
        ) == .invokedAbstained)
        _ = try await controller.interpretSessionFailure(
            stageReached: nil,
            errorDescriptions: [],
            kernelOutputExcerpt: nil,
            initrdOutputExcerpt: nil,
            profileDisplayName: nil
        )
        #expect(classifier.counts == .init(classifications: 1, failureInterpretations: 1))

        let disabled = try await controller.setPolicy(.init(
            policy: .disabled,
            expectedRevision: enabled.revision
        ))
        #expect(!disabled.permitsModelInvocation)
        #expect(probe.calls == 2, "turning off must not wait for or invoke the model probe")
        #expect(controller.modelIdentity == nil)
        #expect(controller.advisoryExecutionBinding.permitsModelInvocation == false)
        #expect(controller.advisoryExecutionBinding.assistanceStatusRevision == disabled.revision)
        #expect(try await controller.classify(bundle()) == nil)
        #expect(try await controller.interpretSessionFailure(
            stageReached: nil,
            errorDescriptions: [],
            kernelOutputExcerpt: nil,
            initrdOutputExcerpt: nil,
            profileDisplayName: nil
        ) == nil)
        #expect(classifier.counts == .init(classifications: 1, failureInterpretations: 1))
    }

    @Test("a gate change before controller entry is not admitted and never invokes the model")
    func staleBindingBeforeControllerEntryIsNotAdmitted() async throws {
        let classifier = CountingClassifier()
        let controller = GemmaAssistanceController(
            classifier: classifier,
            modelProbe: { .available(modelIdentity: String(repeating: "b", count: 64)) }
        )
        let observed = try await controller.status()
        let enabled = try await controller.setPolicy(.init(
            policy: .enabled,
            expectedRevision: observed.revision
        ))
        let admittedBinding = controller.advisoryExecutionBinding

        _ = try await controller.setPolicy(.init(
            policy: .disabled,
            expectedRevision: enabled.revision
        ))
        let execution = await controller.classify(
            bundle(),
            boundTo: admittedBinding
        )

        #expect(execution == .notAdmitted)
        #expect(!execution.modelWasInvoked)
        #expect(classifier.counts == .init(classifications: 0, failureInterpretations: 0))
    }

    @Test("an already-cancelled bound request is not invoked")
    func cancelledBoundRequestIsNotInvoked() async throws {
        let classifier = CountingClassifier()
        let controller = GemmaAssistanceController(
            classifier: classifier,
            modelProbe: { .available(modelIdentity: String(repeating: "b", count: 64)) }
        )
        let observed = try await controller.status()
        _ = try await controller.setPolicy(.init(
            policy: .enabled,
            expectedRevision: observed.revision
        ))
        let admittedBinding = controller.advisoryExecutionBinding

        let execution = await Task {
            withUnsafeCurrentTask { task in task?.cancel() }
            return await controller.classify(bundle(), boundTo: admittedBinding)
        }.value

        #expect(execution == .notInvoked)
        #expect(!execution.modelWasInvoked)
        #expect(classifier.counts.classifications == 0)
    }

    @Test("an untyped classifier is unavailable to the bound audit path")
    func untypedClassifierFailsClosedWithoutChangingLegacyBehavior() async throws {
        let classifier = UntypedCountingClassifier()
        let controller = GemmaAssistanceController(
            classifier: classifier,
            modelProbe: { .available(modelIdentity: String(repeating: "b", count: 64)) }
        )
        let observed = try await controller.status()
        _ = try await controller.setPolicy(.init(
            policy: .enabled,
            expectedRevision: observed.revision
        ))

        let execution = await controller.classify(
            bundle(),
            boundTo: controller.advisoryExecutionBinding
        )

        #expect(execution == .notInvoked)
        #expect(!execution.modelWasInvoked)
        #expect(classifier.calls == 0)
        #expect(try await controller.classify(bundle()) == nil)
        #expect(classifier.calls == 1)
    }

    @Test("an underlying physical capacity refusal is not counted as invocation")
    func underlyingCapacityRefusalIsBeforeInvocation() async throws {
        let classifier = CapacityRefusingClassifier()
        let controller = GemmaAssistanceController(
            classifier: classifier,
            modelProbe: { .available(modelIdentity: String(repeating: "b", count: 64)) }
        )
        let observed = try await controller.status()
        _ = try await controller.setPolicy(.init(
            policy: .enabled,
            expectedRevision: observed.revision
        ))

        let execution = await controller.classify(
            bundle(),
            boundTo: controller.advisoryExecutionBinding
        )

        #expect(execution == .capacityBeforeInvocation)
        #expect(!execution.modelWasInvoked)
        #expect(classifier.calls == 1)
    }

    @Test("unavailable and incompatible payloads stay fail closed when enabled")
    func nonAvailablePayloadsMakeZeroCalls() async throws {
        for probe in [
            GemmaAssistanceModelProbeResult.unavailable(),
            .incompatible(),
        ] {
            let classifier = CountingClassifier()
            let controller = GemmaAssistanceController(
                classifier: classifier,
                modelProbe: { probe }
            )
            let observed = try await controller.status()
            let enabled = try await controller.setPolicy(.init(
                policy: .enabled,
                expectedRevision: observed.revision
            ))

            #expect(!enabled.permitsModelInvocation)
            #expect(controller.modelIdentity == nil)
            #expect(try await controller.classify(bundle()) == nil)
            #expect(classifier.counts.classifications == 0)
        }
    }

    @Test("the default locator reports a missing payload as unavailable")
    func missingPayloadUnavailable() async throws {
        let classifier = CountingClassifier()
        let controller = GemmaAssistanceController(
            classifier: classifier,
            locator: GemmaModelLocator(resourceRoot: nil)
        )

        let status = try await controller.status()

        #expect(status.availability == .unavailable)
        #expect(status.policy == .disabled)
        #expect(!status.permitsModelInvocation)
        #expect(classifier.counts.classifications == 0)
    }

    @Test("stale mutations are rejected without changing the gate")
    func staleMutationRejected() async throws {
        let classifier = CountingClassifier()
        let controller = GemmaAssistanceController(
            classifier: classifier,
            modelProbe: { .available(modelIdentity: String(repeating: "b", count: 64)) }
        )
        let status = try await controller.status()

        await #expect(throws: GemmaAssistanceContractError.revisionMismatch(
            expected: status.revision - 1,
            actual: status.revision
        )) {
            try await controller.setPolicy(.init(
                policy: .enabled,
                expectedRevision: status.revision - 1
            ))
        }
        #expect(controller.modelIdentity == nil)
        #expect(classifier.counts.classifications == 0)
    }

    @Test("turning off cancels in-flight work and discards its result")
    func disablingCancelsInFlightWork() async throws {
        let classifier = CancellationAwareClassifier()
        let controller = GemmaAssistanceController(
            classifier: classifier,
            modelProbe: { .available(modelIdentity: String(repeating: "b", count: 64)) }
        )
        let observed = try await controller.status()
        let enabled = try await controller.setPolicy(.init(
            policy: .enabled,
            expectedRevision: observed.revision
        ))
        let evidence = bundle()
        let admittedBinding = controller.advisoryExecutionBinding
        let inference = Task {
            await controller.classify(evidence, boundTo: admittedBinding)
        }
        try await waitUntil { classifier.hasStarted }

        _ = try await controller.setPolicy(.init(
            policy: .disabled,
            expectedRevision: enabled.revision
        ))

        #expect(await inference.value == .invokedResultInvalidated)
        #expect(classifier.calls == 1)
        #expect(classifier.wasCancelled)
        #expect(controller.modelIdentity == nil)
    }

    @Test("one non-cooperative inference keeps the global slot bounded until it physically returns")
    func nonCooperativeInferenceKeepsOneBoundedSlot() async throws {
        let classifier = SuspendedControllerClassifier()
        let controller = GemmaAssistanceController(
            classifier: classifier,
            modelProbe: { .available(modelIdentity: String(repeating: "b", count: 64)) }
        )
        let observed = try await controller.status()
        let enabled = try await controller.setPolicy(.init(
            policy: .enabled,
            expectedRevision: observed.revision
        ))
        let first = Task {
            try await controller.classify(bundle())
        }
        await classifier.waitUntilInvoked()

        await #expect(throws: GemmaClassificationError.inferenceCapacityUnavailable) {
            try await controller.interpretSessionFailure(
                stageReached: "http",
                errorDescriptions: ["failed"],
                kernelOutputExcerpt: nil,
                initrdOutputExcerpt: nil,
                profileDisplayName: nil
            )
        }
        let contendedExecution = await controller.classify(
            bundle(),
            boundTo: controller.advisoryExecutionBinding
        )
        #expect(contendedExecution == .capacityBeforeInvocation)
        #expect(!contendedExecution.modelWasInvoked)
        #expect(await classifier.invocationCount() == 1)

        let disabled = try await controller.setPolicy(.init(
            policy: .disabled,
            expectedRevision: enabled.revision
        ))
        #expect(!disabled.permitsModelInvocation)
        let reenabled = try await controller.setPolicy(.init(
            policy: .enabled,
            expectedRevision: disabled.revision
        ))
        #expect(reenabled.revision != enabled.revision)
        await #expect(throws: GemmaClassificationError.inferenceCapacityUnavailable) {
            try await controller.classify(bundle())
        }
        #expect(await classifier.invocationCount() == 1)

        await classifier.release()
        #expect(try await first.value == nil)
        _ = try await controller.classify(bundle())
        #expect(await classifier.invocationCount() == 2)
    }

    private func bundle() -> ISOEvidenceBundle {
        ISOEvidenceBundle(
            filename: "test.iso",
            volumeLabel: "TEST",
            iso9660: true,
            elTorito: .init(bios: true, uefi: true),
            efiFiles: [],
            interestingFiles: [:],
            observedStrings: []
        )
    }

    private func waitUntil(
        timeout: Duration = .seconds(2),
        condition: @escaping @Sendable () -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while !condition() {
            if clock.now >= deadline { throw TestTimeout() }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}

private struct GemmaInvocationCounts: Equatable, Sendable {
    var classifications: Int
    var failureInterpretations: Int
}

private final class CountingClassifier: GemmaPhysicalExecutionClassifying, @unchecked Sendable {
    private let lock = NSLock()
    private var storage = GemmaInvocationCounts(classifications: 0, failureInterpretations: 0)

    var counts: GemmaInvocationCounts {
        lock.withLock { storage }
    }

    func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
        lock.withLock { storage.classifications += 1 }
        return nil
    }

    func classifyWithPhysicalExecution(
        _ bundle: ISOEvidenceBundle
    ) async -> GemmaPhysicalExecutionOutcome<GemmaEvidenceVerdict> {
        lock.withLock { storage.classifications += 1 }
        return .invokedAbstained
    }

    func interpretSessionFailure(
        stageReached: String?,
        errorDescriptions: [String],
        kernelOutputExcerpt: String?,
        initrdOutputExcerpt: String?,
        profileDisplayName: String?
    ) async throws -> GemmaFailureVerdict? {
        lock.withLock { storage.failureInterpretations += 1 }
        return nil
    }

    func interpretSessionFailureWithPhysicalExecution(
        stageReached: String?,
        errorDescriptions: [String],
        kernelOutputExcerpt: String?,
        initrdOutputExcerpt: String?,
        profileDisplayName: String?
    ) async -> GemmaPhysicalExecutionOutcome<GemmaFailureVerdict> {
        lock.withLock { storage.failureInterpretations += 1 }
        return .invokedAbstained
    }
}

private final class UntypedCountingClassifier: GemmaEvidenceClassifying, @unchecked Sendable {
    private let lock = NSLock()
    private var invocationCount = 0

    var calls: Int { lock.withLock { invocationCount } }

    func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
        lock.withLock { invocationCount += 1 }
        return nil
    }
}

private final class CancellationAwareClassifier:
    GemmaPhysicalExecutionClassifying,
    @unchecked Sendable
{
    private let lock = NSLock()
    private var started = false
    private var cancelled = false
    private var invocationCount = 0

    var hasStarted: Bool { lock.withLock { started } }
    var wasCancelled: Bool { lock.withLock { cancelled } }
    var calls: Int { lock.withLock { invocationCount } }

    func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
        try await runClassification()
        return nil
    }

    func classifyWithPhysicalExecution(
        _ bundle: ISOEvidenceBundle
    ) async -> GemmaPhysicalExecutionOutcome<GemmaEvidenceVerdict> {
        do {
            try await runClassification()
            return .invokedAbstained
        } catch is CancellationError {
            return .invokedCancelled
        } catch {
            return .invokedFailure(error)
        }
    }

    func interpretSessionFailureWithPhysicalExecution(
        stageReached: String?,
        errorDescriptions: [String],
        kernelOutputExcerpt: String?,
        initrdOutputExcerpt: String?,
        profileDisplayName: String?
    ) async -> GemmaPhysicalExecutionOutcome<GemmaFailureVerdict> {
        .notInvoked(.preflightFailed, error: nil)
    }

    private func runClassification() async throws {
        lock.withLock {
            started = true
            invocationCount += 1
        }
        do {
            try await Task.sleep(for: .seconds(30))
        } catch is CancellationError {
            lock.withLock { cancelled = true }
            throw CancellationError()
        }
    }
}

private final class CapacityRefusingClassifier:
    GemmaPhysicalExecutionClassifying,
    @unchecked Sendable
{
    private let lock = NSLock()
    private var invocationCount = 0

    var calls: Int { lock.withLock { invocationCount } }

    func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
        lock.withLock { invocationCount += 1 }
        throw GemmaClassificationError.inferenceCapacityUnavailable
    }

    func classifyWithPhysicalExecution(
        _ bundle: ISOEvidenceBundle
    ) async -> GemmaPhysicalExecutionOutcome<GemmaEvidenceVerdict> {
        lock.withLock { invocationCount += 1 }
        return .notInvoked(
            .capacityUnavailable,
            error: GemmaClassificationError.inferenceCapacityUnavailable
        )
    }

    func interpretSessionFailureWithPhysicalExecution(
        stageReached: String?,
        errorDescriptions: [String],
        kernelOutputExcerpt: String?,
        initrdOutputExcerpt: String?,
        profileDisplayName: String?
    ) async -> GemmaPhysicalExecutionOutcome<GemmaFailureVerdict> {
        .notInvoked(.capacityUnavailable, error: nil)
    }
}

private actor SuspendedControllerClassifier: GemmaPhysicalExecutionClassifying {
    private var calls = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var releaseContinuation: CheckedContinuation<Void, Never>?
    private var released = false

    func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
        calls += 1
        let capturedWaiters = waiters
        waiters.removeAll(keepingCapacity: true)
        capturedWaiters.forEach { $0.resume() }
        if !released {
            await withCheckedContinuation { continuation in
                releaseContinuation = continuation
            }
        }
        return nil
    }

    func classifyWithPhysicalExecution(
        _ bundle: ISOEvidenceBundle
    ) async -> GemmaPhysicalExecutionOutcome<GemmaEvidenceVerdict> {
        do {
            guard let verdict = try await classify(bundle) else {
                return .invokedAbstained
            }
            return .invokedSuccess(verdict)
        } catch is CancellationError {
            return .invokedCancelled
        } catch {
            return .invokedFailure(error)
        }
    }

    func interpretSessionFailureWithPhysicalExecution(
        stageReached: String?,
        errorDescriptions: [String],
        kernelOutputExcerpt: String?,
        initrdOutputExcerpt: String?,
        profileDisplayName: String?
    ) async -> GemmaPhysicalExecutionOutcome<GemmaFailureVerdict> {
        .notInvoked(.preflightFailed, error: nil)
    }

    func waitUntilInvoked() async {
        guard calls == 0 else { return }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func release() {
        guard !released else { return }
        released = true
        let continuation = releaseContinuation
        releaseContinuation = nil
        continuation?.resume()
    }

    func invocationCount() -> Int { calls }
}

private final class ModelProbeCounter: @unchecked Sendable {
    private let lock = NSLock()
    private let identity: String
    private var invocationCount = 0

    init(identity: String) {
        self.identity = identity
    }

    var calls: Int { lock.withLock { invocationCount } }

    func result() -> GemmaAssistanceModelProbeResult {
        lock.withLock { invocationCount += 1 }
        return .available(modelIdentity: identity)
    }
}

private struct TestTimeout: Error {}
