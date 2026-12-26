import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("On-demand Gemma readiness authority")
struct GemmaOnDemandReadinessTests {
    private let identity = String(repeating: "e", count: 64)

    @Test("restoring saved On keeps policy unknown and performs no model work")
    func restoredOnRemainsUnverified() async throws {
        let probe = OnDemandReadinessProbe(answer: .available(modelIdentity: identity))
        let classifier = OnDemandCountingClassifier()
        let controller = GemmaAssistanceController(classifier: classifier, modelProbe: { await probe.result() })
        let restored = try await restoreOn(controller)
        let repeated = try await controller.policyStatus()
        let restoredAgain = try await controller.restoreRequestedPolicy(.init(
            policy: .enabled, expectedRevision: restored.revision
        ))
        #expect(restored.policy == .enabled)
        #expect(restored.availability == .unknown)
        #expect(restored.modelIdentity == nil)
        #expect(!restored.permitsModelInvocation)
        #expect(repeated == restored)
        #expect(restoredAgain == restored)
        #expect(!controller.advisoryExecutionBinding.permitsModelInvocation)
        #expect(await probe.calls == 0)
        #expect(await classifier.calls == 0)
    }

    @Test("operator preparation returns the exact verified revision and repeated use does not re-probe")
    func operatorPreparationBindsVerifiedIdentity() async throws {
        let probe = OnDemandReadinessProbe(answer: .available(modelIdentity: identity))
        let classifier = OnDemandCountingClassifier()
        let controller = GemmaAssistanceController(classifier: classifier, modelProbe: { await probe.result() })
        let restored = try await restoreOn(controller)
        let binding = try #require(try await controller.prepareAdvisoryExecutionBinding())
        let status = try await controller.policyStatus()
        #expect(binding == controller.advisoryExecutionBinding)
        #expect(binding.permitsModelInvocation)
        #expect(binding.assistanceStatusRevision == restored.revision + 1)
        #expect(binding.modelIdentitySHA256 == identity)
        #expect(status.availability == .available)
        #expect(status.revision == binding.assistanceStatusRevision)
        let repeated = try await controller.prepareAdvisoryExecutionBinding()
        #expect(repeated == binding)
        #expect(await probe.calls == 1)
        #expect(await classifier.calls == 0, "Readiness must not invoke inference.")
        #expect(await controller.classify(bundle(), boundTo: binding) == .invokedAbstained)
        #expect(await classifier.calls == 1)
        let disabled = try await controller.setPolicy(.init(policy: .disabled, expectedRevision: status.revision))
        #expect(!disabled.permitsModelInvocation)
        #expect(await controller.classify(bundle(), boundTo: binding) == .notAdmitted)
        #expect(try await controller.prepareAdvisoryExecutionBinding() == nil)
        #expect(await probe.calls == 1)
        #expect(await classifier.calls == 1)
    }

    @Test("the explicit public classification entry prepares readiness on demand")
    func explicitClassificationPreparesReadiness() async throws {
        let probe = OnDemandReadinessProbe(answer: .available(modelIdentity: identity))
        let classifier = OnDemandCountingClassifier()
        let controller = GemmaAssistanceController(classifier: classifier, modelProbe: { await probe.result() })
        _ = try await restoreOn(controller)
        #expect(try await controller.classify(bundle()) == nil)
        #expect(await probe.calls == 1)
        #expect(await classifier.calls == 1)
    }

    @Test("disable during a suspended probe prevents a late verified binding")
    func disableWinsDuringProbe() async throws {
        let probe = OnDemandReadinessProbe(answer: .available(modelIdentity: identity), suspendFirst: true)
        let classifier = OnDemandCountingClassifier()
        let controller = GemmaAssistanceController(classifier: classifier, modelProbe: { await probe.result() })
        let restored = try await restoreOn(controller)
        let pending = Task { try await controller.prepareAdvisoryExecutionBinding() }
        defer { pending.cancel(); Task { await probe.release() } }
        try await waitUntilStarted(probe)
        let disabled = try await controller.setPolicy(.init(policy: .disabled, expectedRevision: restored.revision))
        await probe.release()
        #expect(try await pending.value == nil)
        #expect(try await controller.policyStatus() == disabled)
        #expect(!controller.advisoryExecutionBinding.permitsModelInvocation)
        #expect(await probe.calls == 1)
        #expect(await classifier.calls == 0)
    }

    @Test("disable then re-enable cannot grant the old suspended operation a new permission")
    func changedPermissionInvalidatesOldPreparation() async throws {
        let probe = OnDemandReadinessProbe(answer: .available(modelIdentity: identity), suspendFirst: true)
        let classifier = OnDemandCountingClassifier()
        let controller = GemmaAssistanceController(classifier: classifier, modelProbe: { await probe.result() })
        let restored = try await restoreOn(controller)
        let pending = Task { try await controller.prepareAdvisoryExecutionBinding() }
        defer { pending.cancel(); Task { await probe.release() } }
        try await waitUntilStarted(probe)
        let disabled = try await controller.setPolicy(.init(policy: .disabled, expectedRevision: restored.revision))
        let reenabled = try await controller.restoreRequestedPolicy(.init(policy: .enabled, expectedRevision: disabled.revision))
        await probe.release()
        #expect(try await pending.value == nil)
        #expect(try await controller.policyStatus() == reenabled)
        #expect(!reenabled.permitsModelInvocation)
        #expect(await classifier.calls == 0)
        let fresh = try #require(try await controller.prepareAdvisoryExecutionBinding())
        #expect(fresh.assistanceStatusRevision == reenabled.revision + 1)
        #expect(await probe.calls == 2)
    }

    @Test("cancellation after the probe starts leaves policy and unknown availability unchanged")
    func cancelledProbeCannotCommitReadiness() async throws {
        let probe = OnDemandReadinessProbe(answer: .available(modelIdentity: identity), suspendFirst: true)
        let classifier = OnDemandCountingClassifier()
        let controller = GemmaAssistanceController(classifier: classifier, modelProbe: { await probe.result() })
        let restored = try await restoreOn(controller)
        let pending = Task { try await controller.prepareAdvisoryExecutionBinding() }
        defer { pending.cancel(); Task { await probe.release() } }
        try await waitUntilStarted(probe)
        pending.cancel()
        await probe.release()
        await #expect(throws: CancellationError.self) { try await pending.value }
        #expect(try await controller.policyStatus() == restored)
        #expect(await classifier.calls == 0)
    }

    @Test("already-cancelled preparation performs no payload work")
    func cancellationBeforePreparationSkipsProbe() async throws {
        let probe = OnDemandReadinessProbe(answer: .available(modelIdentity: identity))
        let gate = OnDemandEntryGate()
        let controller = GemmaAssistanceController(classifier: OnDemandCountingClassifier(), modelProbe: { await probe.result() })
        _ = try await restoreOn(controller)
        let pending = Task {
            await gate.wait()
            return try await controller.prepareAdvisoryExecutionBinding()
        }
        pending.cancel()
        await gate.release()
        await #expect(throws: CancellationError.self) { try await pending.value }
        #expect(await probe.calls == 0)
    }

    @Test("another authoritative status revision invalidates the original probe admission")
    func changedStatusRevisionInvalidatesPreparation() async throws {
        let probe = OnDemandReadinessProbe(answer: .available(modelIdentity: identity), suspendFirst: true)
        let controller = GemmaAssistanceController(classifier: OnDemandCountingClassifier(), modelProbe: { await probe.result() })
        _ = try await restoreOn(controller)
        let pending = Task { try await controller.prepareAdvisoryExecutionBinding() }
        defer { pending.cancel(); Task { await probe.release() } }
        try await waitUntilStarted(probe)
        let independentlyVerified = try await controller.status()
        await probe.release()
        #expect(try await pending.value == nil)
        #expect(try await controller.policyStatus() == independentlyVerified)
        #expect(independentlyVerified.permitsModelInvocation)
        #expect(await probe.calls == 2)
    }

    @Test("unavailable, incompatible and unknown payloads do not produce admission", arguments: [
        GemmaAssistanceModelProbeResult.unavailable(),
        .incompatible(),
        .unknown()
    ])
    func unverifiedPayloadCannotProduceBinding(_ answer: GemmaAssistanceModelProbeResult) async throws {
        let probe = OnDemandReadinessProbe(answer: answer)
        let classifier = OnDemandCountingClassifier()
        let controller = GemmaAssistanceController(classifier: classifier, modelProbe: { await probe.result() })
        _ = try await restoreOn(controller)
        #expect(try await controller.prepareAdvisoryExecutionBinding() == nil)
        let status = try await controller.policyStatus()
        #expect(status.policy == .enabled)
        #expect(status.availability == answer.availability)
        #expect(status.modelIdentity == nil)
        #expect(!status.permitsModelInvocation)
        #expect(!controller.advisoryExecutionBinding.permitsModelInvocation)
        #expect(await classifier.calls == 0)
    }

    @Test("a malformed claimed model identity cannot change unknown authority")
    func malformedIdentityFailsClosed() async throws {
        let probe = OnDemandReadinessProbe(answer: .available(modelIdentity: "not-a-sha256"))
        let controller = GemmaAssistanceController(classifier: OnDemandCountingClassifier(), modelProbe: { await probe.result() })
        let restored = try await restoreOn(controller)
        await #expect(throws: GemmaAssistanceContractError.self) {
            try await controller.prepareAdvisoryExecutionBinding()
        }
        #expect(try await controller.policyStatus() == restored)
        #expect(!controller.advisoryExecutionBinding.permitsModelInvocation)
    }

    @Test("stale saved-policy restoration is rejected without a probe or gate change")
    func staleRestoreIsRejected() async throws {
        let probe = OnDemandReadinessProbe(answer: .available(modelIdentity: identity))
        let controller = GemmaAssistanceController(classifier: OnDemandCountingClassifier(), modelProbe: { await probe.result() })
        let restored = try await restoreOn(controller)
        await #expect(throws: GemmaAssistanceContractError.revisionMismatch(expected: 1, actual: restored.revision)) {
            try await controller.restoreRequestedPolicy(.init(policy: .disabled, expectedRevision: 1))
        }
        #expect(try await controller.policyStatus() == restored)
        #expect(await probe.calls == 0)
    }

    private func restoreOn(_ controller: GemmaAssistanceController) async throws -> GemmaAssistanceStatus {
        let observed = try await controller.policyStatus()
        return try await controller.restoreRequestedPolicy(.init(policy: .enabled, expectedRevision: observed.revision))
    }

    private func bundle() -> ISOEvidenceBundle {
        ISOEvidenceBundle(filename: "operator.iso", volumeLabel: "TEST", iso9660: true,
                          elTorito: .init(bios: false, uefi: true), efiFiles: [], interestingFiles: [:], observedStrings: [])
    }

    private func waitUntilStarted(_ probe: OnDemandReadinessProbe) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(2)
        while await probe.calls == 0 {
            guard clock.now < deadline else { throw OnDemandProbeTimeout() }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}

private actor OnDemandReadinessProbe {
    let answer: GemmaAssistanceModelProbeResult
    let suspendFirst: Bool
    private(set) var calls = 0
    private var released = false
    private var continuation: CheckedContinuation<Void, Never>?
    init(answer: GemmaAssistanceModelProbeResult, suspendFirst: Bool = false) {
        self.answer = answer
        self.suspendFirst = suspendFirst
    }
    func result() async -> GemmaAssistanceModelProbeResult {
        calls += 1
        if suspendFirst, calls == 1, !released {
            await withCheckedContinuation { continuation = $0 }
        }
        return answer
    }
    func release() {
        released = true
        continuation?.resume()
        continuation = nil
    }
}

private actor OnDemandCountingClassifier: GemmaPhysicalExecutionClassifying {
    private(set) var calls = 0
    func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
        calls += 1
        return nil
    }
    func classifyWithPhysicalExecution(_ bundle: ISOEvidenceBundle) async -> GemmaPhysicalExecutionOutcome<GemmaEvidenceVerdict> {
        calls += 1
        return .invokedAbstained
    }
    func interpretSessionFailureWithPhysicalExecution(stageReached: String?, errorDescriptions: [String], kernelOutputExcerpt: String?,
                                                      initrdOutputExcerpt: String?, profileDisplayName: String?) async -> GemmaPhysicalExecutionOutcome<GemmaFailureVerdict> {
        .notInvoked(.preflightFailed, error: nil)
    }
}

private actor OnDemandEntryGate {
    private var released = false
    private var continuation: CheckedContinuation<Void, Never>?
    func wait() async {
        guard !released else { return }
        await withCheckedContinuation { continuation = $0 }
    }
    func release() {
        released = true
        continuation?.resume()
        continuation = nil
    }
}

private struct OnDemandProbeTimeout: Error {}
