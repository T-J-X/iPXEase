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

        _ = try await controller.classify(bundle())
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
        let inference = Task {
            try await controller.classify(evidence)
        }
        try await waitUntil { classifier.hasStarted }

        _ = try await controller.setPolicy(.init(
            policy: .disabled,
            expectedRevision: enabled.revision
        ))

        #expect(try await inference.value == nil)
        #expect(classifier.calls == 1)
        #expect(classifier.wasCancelled)
        #expect(controller.modelIdentity == nil)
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

private final class CountingClassifier: GemmaEvidenceClassifying, @unchecked Sendable {
    private let lock = NSLock()
    private var storage = GemmaInvocationCounts(classifications: 0, failureInterpretations: 0)

    var counts: GemmaInvocationCounts {
        lock.withLock { storage }
    }

    func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
        lock.withLock { storage.classifications += 1 }
        return nil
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
}

private final class CancellationAwareClassifier: GemmaEvidenceClassifying, @unchecked Sendable {
    private let lock = NSLock()
    private var started = false
    private var cancelled = false
    private var invocationCount = 0

    var hasStarted: Bool { lock.withLock { started } }
    var wasCancelled: Bool { lock.withLock { cancelled } }
    var calls: Int { lock.withLock { invocationCount } }

    func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
        lock.withLock {
            started = true
            invocationCount += 1
        }
        do {
            try await Task.sleep(for: .seconds(30))
            return nil
        } catch is CancellationError {
            lock.withLock { cancelled = true }
            throw CancellationError()
        }
    }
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
