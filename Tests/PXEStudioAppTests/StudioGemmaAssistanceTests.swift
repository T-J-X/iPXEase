import Foundation
import Testing
import PXECore
@testable import PXEStudioApp

@Suite("Gemma Settings policy", .serialized)
@MainActor
struct StudioGemmaAssistanceTests {
    private let identity = String(repeating: "c", count: 64)

    @Test("a persisted off request crosses the typed service contract")
    func persistedOffRequestReachesService() async throws {
        let service = StudioServiceStub()
        service.gemmaAssistancePolicyStatusResults = [.success(status(
            policy: .enabled,
            availability: .available,
            revision: 3
        ))]
        service.gemmaAssistancePolicyResults = [.success(status(
            policy: .disabled,
            availability: .available,
            revision: 4
        ))]
        let preferences = VolatileStudioPreferencesStore(.init(
            gemmaAssistancePolicy: .disabled
        ))
        let model = StudioAppModel(
            service: service,
            preferencesStore: preferences,
            interfaceDiscovery: { [] }
        )

        model.synchronizeGemmaAssistancePolicy()
        try await waitUntil { !model.isUpdatingGemmaAssistance }

        #expect(service.gemmaAssistancePolicyStatusCalls == 1)
        #expect(service.gemmaAssistanceStatusCalls == 0)
        let request = try #require(service.gemmaAssistancePolicyRequests.first)
        #expect(request.policy == .disabled)
        #expect(request.expectedRevision == 3)
        #expect(model.gemmaAssistanceStatus?.policy == .disabled)
        #expect(model.gemmaAssistanceStatus?.permitsModelInvocation == false)
        #expect(preferences.load().gemmaAssistancePolicy == .disabled)
    }

    @Test("cold persisted off observes policy without checking model readiness; enabling still checks")
    func coldOffIsPassiveAndExplicitEnableChecksReadiness() async throws {
        let service = StudioServiceStub()
        service.gemmaAssistancePolicyStatusResults = [.success(status(
            policy: .disabled, availability: .unknown, revision: 1
        ))]
        service.gemmaAssistanceStatusResults = [.success(status(
            policy: .disabled, availability: .available, revision: 2
        ))]
        service.gemmaAssistancePolicyResults = [.success(status(
            policy: .enabled, availability: .available, revision: 3
        ))]
        let preferences = VolatileStudioPreferencesStore(.init(
            gemmaAssistancePolicy: .disabled
        ))
        let model = StudioAppModel(
            service: service, preferencesStore: preferences, interfaceDiscovery: { [] }
        )

        model.synchronizeGemmaAssistancePolicy()
        try await waitUntil { !model.isUpdatingGemmaAssistance }
        #expect(service.gemmaAssistancePolicyStatusCalls == 1)
        #expect(service.gemmaAssistanceStatusCalls == 0)
        #expect(service.gemmaAssistancePolicyRequests.isEmpty)
        #expect(model.gemmaAssistanceStatus?.policy == .disabled)
        #expect(model.gemmaAssistanceStatus?.availability == .unknown)
        #expect(model.gemmaAssistanceStatus?.permitsModelInvocation == false)
        #expect(model.gemmaAssistanceFailure == nil)

        model.setGemmaAssistanceRequested(true)
        try await waitUntil { !model.isUpdatingGemmaAssistance }
        #expect(service.gemmaAssistancePolicyStatusCalls == 1)
        #expect(service.gemmaAssistanceStatusCalls == 1)
        #expect(service.gemmaAssistancePolicyRequests.count == 1)
        #expect(service.gemmaAssistancePolicyRequests.first?.expectedRevision == 2)
        #expect(service.gemmaAssistancePolicyRequests.first?.policy == .enabled)
        #expect(model.gemmaAssistanceStatus?.permitsModelInvocation == true)
        #expect(preferences.load().gemmaAssistancePolicy == .enabled)
    }

    @Test("unverified availability still presents a confirmed off policy honestly")
    func unverifiedOffPresentation() {
        let presentation = StudioGemmaAssistancePresentation.resolve(
            requestedPolicy: .disabled,
            status: status(policy: .disabled, availability: .unknown, revision: 1),
            isUpdating: false,
            failure: nil
        )
        #expect(presentation.statusTitle == "Off · Model not checked")
        #expect(presentation.statusDetail.contains("AI-assisted media recognition is off."))
        #expect(presentation.statusDetail.contains("Turn it on, then choose Identify with AI"))
        #expect(presentation.statusDetail.contains("You can still import media and use IPXease."))
    }

    @Test("turning off observes the current revision without another readiness probe")
    func turningOffUsesConfirmedRevision() async throws {
        let service = StudioServiceStub()
        service.gemmaAssistanceStatusResults = [.success(status(
            policy: .enabled,
            availability: .available,
            revision: 8
        ))]
        let preferences = VolatileStudioPreferencesStore(.init())
        let model = StudioAppModel(
            service: service,
            preferencesStore: preferences,
            interfaceDiscovery: { [] }
        )
        model.synchronizeGemmaAssistancePolicy()
        try await waitUntil { !model.isUpdatingGemmaAssistance }
        #expect(model.gemmaAssistanceStatus?.policy == .enabled)

        service.gemmaAssistancePolicyStatusResults = [.success(status(
            policy: .enabled, availability: .available, revision: 8
        ))]
        service.gemmaAssistancePolicyResults = [.success(status(
            policy: .disabled,
            availability: .available,
            revision: 9
        ))]
        model.setGemmaAssistanceRequested(false)
        try await waitUntil { !model.isUpdatingGemmaAssistance }

        #expect(service.gemmaAssistancePolicyRequests.last?.expectedRevision == 8)
        #expect(model.gemmaAssistanceStatus?.policy == .disabled)
        #expect(model.gemmaAssistanceFailure == nil)
        #expect(preferences.load().gemmaAssistancePolicy == .disabled)
    }

    @Test("default-On launch restores permission without checking the model")
    func defaultOnLaunchRemainsPassive() async throws {
        let service = StudioServiceStub()
        service.gemmaAssistancePolicyStatusResults = [.success(status(
            policy: .disabled, availability: .unknown, revision: 1
        ))]
        service.gemmaAssistanceRestoreResults = [.success(status(
            policy: .enabled, availability: .unknown, revision: 2
        ))]
        let model = StudioAppModel(
            service: service, preferencesStore: VolatileStudioPreferencesStore(.init()), interfaceDiscovery: { [] }
        )
        defer { model.handleSystemSleep() }
        model.startHeartbeatLoop()
        try await waitUntil { !model.isUpdatingGemmaAssistance }
        #expect(model.isGemmaAssistanceRequested)
        #expect(model.gemmaAssistanceStatus?.policy == .enabled)
        #expect(model.gemmaAssistanceStatus?.availability == .unknown)
        #expect(model.gemmaAssistanceStatus?.permitsModelInvocation == false)
        #expect(service.gemmaAssistancePolicyStatusCalls == 1)
        #expect(service.gemmaAssistanceStatusCalls == 0)
        #expect(service.gemmaAssistancePolicyRequests.isEmpty)
        #expect(service.gemmaAssistanceRestoreRequests.first?.expectedRevision == 1)
        #expect(model.gemmaAssistanceFailure == nil)
    }

    @Test("post-use passive status reports verified availability without another active read")
    func postUseStatusIsPassive() async throws {
        let service = StudioServiceStub()
        service.gemmaAssistancePolicyStatusResults = [
            .success(status(policy: .disabled, availability: .unknown, revision: 1)),
            .success(status(policy: .enabled, availability: .available, revision: 3))
        ]
        service.gemmaAssistanceRestoreResults = [.success(status(
            policy: .enabled, availability: .unknown, revision: 2
        ))]
        let model = StudioAppModel(service: service, preferencesStore: VolatileStudioPreferencesStore(.init()), interfaceDiscovery: { [] })
        model.restoreSavedGemmaAssistancePolicy()
        try await waitUntil { !model.isUpdatingGemmaAssistance }
        await model.refreshGemmaAssistancePolicyStatusAfterUse()
        #expect(model.gemmaAssistanceStatus?.availability == .available)
        #expect(model.gemmaAssistanceStatus?.revision == 3)
        #expect(service.gemmaAssistanceStatusCalls == 0)
        #expect(service.gemmaAssistancePolicyRequests.isEmpty)
    }

    @Test("older or inconsistent same-revision post-use status cannot replace current authority", arguments: [UInt64(1), UInt64(2)])
    func stalePostUseStatusIsDiscarded(_ observedRevision: UInt64) async throws {
        let service = StudioServiceStub()
        service.gemmaAssistancePolicyStatusResults = [
            .success(status(policy: .disabled, availability: .unknown, revision: 1)),
            .success(status(policy: .enabled, availability: .available, revision: observedRevision))
        ]
        service.gemmaAssistanceRestoreResults = [.success(status(policy: .enabled, availability: .unknown, revision: 2))]
        let model = StudioAppModel(service: service, preferencesStore: VolatileStudioPreferencesStore(.init()), interfaceDiscovery: { [] })
        model.restoreSavedGemmaAssistancePolicy()
        try await waitUntil { !model.isUpdatingGemmaAssistance }
        await model.refreshGemmaAssistancePolicyStatusAfterUse()
        #expect(model.gemmaAssistanceStatus?.availability == .unknown)
        #expect(model.gemmaAssistanceStatus?.revision == 2)
        #expect(model.gemmaAssistanceFailure == nil)
        #expect(service.gemmaAssistanceStatusCalls == 0)
    }

    @Test("a delayed post-use status cannot restore On or hide a newer Off error")
    func delayedPostUseStatusPreservesNewPolicyError() async throws {
        let service = StudioServiceStub()
        service.gemmaAssistancePolicyStatusResults = [.success(status(
            policy: .disabled, availability: .unknown, revision: 1
        ))]
        service.gemmaAssistanceRestoreResults = [.success(status(
            policy: .enabled, availability: .unknown, revision: 2
        ))]
        let model = StudioAppModel(service: service, preferencesStore: VolatileStudioPreferencesStore(.init()), interfaceDiscovery: { [] })
        model.restoreSavedGemmaAssistancePolicy()
        try await waitUntil { !model.isUpdatingGemmaAssistance }
        let gate = GemmaPassiveStatusGate()
        let enabledUnknown = status(policy: .enabled, availability: .unknown, revision: 2)
        let enabledVerified = status(policy: .enabled, availability: .available, revision: 3)
        service.gemmaAssistancePolicyStatusHandler = { call in
            if call == 2 {
                await gate.wait()
                return enabledVerified
            }
            return enabledUnknown
        }
        service.gemmaAssistancePolicyResults = [.failure(StudioServiceStub.StubError.unimplemented)]
        let delayed = Task { await model.refreshGemmaAssistancePolicyStatusAfterUse() }
        defer { delayed.cancel(); Task { await gate.release() } }
        try await waitUntil { service.gemmaAssistancePolicyStatusCalls == 2 }
        model.setGemmaAssistanceRequested(false)
        try await waitUntil { !model.isUpdatingGemmaAssistance }
        let newerError = try #require(model.gemmaAssistanceFailure)
        await gate.release()
        await delayed.value
        #expect(!model.isGemmaAssistanceRequested)
        #expect(model.gemmaAssistanceStatus?.availability == .unknown)
        #expect(model.gemmaAssistanceStatus?.revision == 2)
        #expect(model.gemmaAssistanceFailure == newerError)
        #expect(service.gemmaAssistanceStatusCalls == 0)
    }

    @Test("cancelled passive post-use status cannot replace the last observation")
    func cancelledPostUseStatusIsDiscarded() async throws {
        let service = StudioServiceStub()
        service.gemmaAssistancePolicyStatusResults = [.success(status(policy: .disabled, availability: .unknown, revision: 1))]
        service.gemmaAssistanceRestoreResults = [.success(status(policy: .enabled, availability: .unknown, revision: 2))]
        let model = StudioAppModel(service: service, preferencesStore: VolatileStudioPreferencesStore(.init()), interfaceDiscovery: { [] })
        model.restoreSavedGemmaAssistancePolicy()
        try await waitUntil { !model.isUpdatingGemmaAssistance }
        let gate = GemmaPassiveStatusGate()
        let verified = status(policy: .enabled, availability: .available, revision: 3)
        service.gemmaAssistancePolicyStatusHandler = { _ in await gate.wait(); return verified }
        let delayed = Task { await model.refreshGemmaAssistancePolicyStatusAfterUse() }
        defer { delayed.cancel(); Task { await gate.release() } }
        try await waitUntil { service.gemmaAssistancePolicyStatusCalls == 2 }
        delayed.cancel()
        await gate.release()
        await delayed.value
        #expect(model.gemmaAssistanceStatus?.availability == .unknown)
        #expect(model.gemmaAssistanceStatus?.revision == 2)
    }

    @Test("an unavailable service is presented honestly and remains fail closed")
    func unavailableServiceFailsClosed() async throws {
        let service = StudioServiceStub()
        service.gemmaAssistanceStatusResults = [
            .failure(StudioServiceError.gemmaAssistanceUnavailable),
        ]
        let model = StudioAppModel(
            service: service,
            preferencesStore: VolatileStudioPreferencesStore(.init()),
            interfaceDiscovery: { [] }
        )

        model.synchronizeGemmaAssistancePolicy()
        try await waitUntil { !model.isUpdatingGemmaAssistance }

        #expect(model.gemmaAssistanceStatus == nil)
        #expect(model.gemmaAssistanceFailure?.contains("could not confirm") == true)
        #expect(model.gemmaAssistanceFailure?.contains("on-device AI assistance policy") == true)
    }

    @Test("enabled presentation exposes only advisory ISO and source-evidence classification")
    func enabledPresentation() {
        let enabled = StudioGemmaAssistancePresentation.resolve(
            requestedPolicy: .enabled,
            status: status(policy: .enabled, availability: .available, revision: 2),
            isUpdating: false,
            failure: nil
        )

        #expect(enabled.statusTitle == "Available · On-device")
        #expect(enabled.symbol == "checkmark.circle")
        #expect(enabled.statusDetail.contains("ISO identification on request"))
        #expect(enabled.statusDetail.contains("Review any suggestions"))
        expectPass09CapabilityBoundary(enabled.statusDetail)
    }

    @Test("disabled presentation keeps deterministic checks and PXE services available")
    func disabledPresentation() {
        let disabled = StudioGemmaAssistancePresentation.resolve(
            requestedPolicy: .disabled,
            status: status(policy: .disabled, availability: .available, revision: 3),
            isUpdating: false,
            failure: nil
        )

        #expect(disabled.statusTitle == "Available · Off")
        #expect(disabled.symbol == "pause.circle")
        #expect(disabled.statusDetail.contains("Deterministic checks and PXE services continue."))
        expectPass09CapabilityBoundary(disabled.statusDetail)
    }

    @Test("updating presentation never advertises session-failure advice")
    func updatingPresentation() {
        let turningOn = StudioGemmaAssistancePresentation.resolve(
            requestedPolicy: .enabled,
            status: status(policy: .disabled, availability: .available, revision: 4),
            isUpdating: true,
            failure: "A stale failure must not replace the in-flight state."
        )
        let turningOff = StudioGemmaAssistancePresentation.resolve(
            requestedPolicy: .disabled,
            status: status(policy: .enabled, availability: .available, revision: 5),
            isUpdating: true,
            failure: nil
        )

        #expect(turningOn.statusTitle == "Turning on…")
        #expect(turningOff.statusTitle == "Turning off…")
        #expect(turningOn.statusDetail == turningOff.statusDetail)
        #expect(turningOn.symbol == "arrow.trianglehead.2.clockwise.rotate.90")
        expectPass09CapabilityBoundary(turningOn.statusDetail)
    }

    @Test("unavailable presentation names the bounded feature and rejects session processing")
    func unavailablePresentation() throws {
        let unavailableStatus = GemmaAssistanceStatus(
            policy: .enabled,
            availability: .unavailable,
            detail: "The bundled model is missing.",
            revision: 3
        )
        try unavailableStatus.validate()
        let unavailable = StudioGemmaAssistancePresentation.resolve(
            requestedPolicy: .enabled,
            status: unavailableStatus,
            isUpdating: false,
            failure: nil
        )
        #expect(unavailable.statusTitle == "Model unavailable")
        #expect(unavailable.symbol == "exclamationmark.triangle")
        #expect(unavailable.statusDetail.contains("Media recognition is unavailable."))
        #expect(unavailable.statusDetail.contains("The bundled model is missing."))
        #expect(unavailable.statusDetail.contains("You can still use deterministic checks."))
        expectPass09CapabilityBoundary(unavailable.statusDetail)
    }

    @Test("incompatible and unconfirmed states remain fail closed")
    func failClosedPresentation() throws {
        let incompatibleStatus = GemmaAssistanceStatus(
            policy: .enabled,
            availability: .incompatible,
            detail: "This model cannot run on the current runtime.",
            revision: 4
        )
        try incompatibleStatus.validate()
        let incompatible = StudioGemmaAssistancePresentation.resolve(
            requestedPolicy: .enabled,
            status: incompatibleStatus,
            isUpdating: false,
            failure: nil
        )
        #expect(incompatible.statusTitle == "Model incompatible")
        #expect(incompatible.statusDetail.contains("current runtime"))
        expectPass09CapabilityBoundary(incompatible.statusDetail)

        let offNotConfirmed = StudioGemmaAssistancePresentation.resolve(
            requestedPolicy: .disabled,
            status: status(policy: .enabled, availability: .available, revision: 5),
            isUpdating: false,
            failure: "The service rejected the change."
        )
        #expect(offNotConfirmed.statusTitle == "Off not confirmed")
        #expect(offNotConfirmed.statusDetail.contains("last reported media recognition on"))
        expectPass09CapabilityBoundary(offNotConfirmed.statusDetail)
    }

    @Test("Settings copy states the exact Pass 09 capability boundary")
    func settingsCapabilityCopy() {
        let copy = [
            StudioGemmaAssistancePresentation.toggleHelp,
            StudioGemmaAssistancePresentation.capabilityDetail,
            StudioGemmaAssistancePresentation.deterministicFallbackDetail,
        ]

        #expect(StudioGemmaAssistancePresentation.toggleHelp.contains("ISO media on request"))
        #expect(StudioGemmaAssistancePresentation.capabilityDetail.contains("ISO media and source evidence"))
        #expect(StudioGemmaAssistancePresentation.capabilityDetail.contains("never set readiness"))
        #expect(StudioGemmaAssistancePresentation.deterministicFallbackDetail.contains("PXE services"))
        #expect(
            StudioGemmaAssistancePresentation.sessionFailureUnavailableDetail
                == "Media recognition does not use client-session data."
        )
        let sessionScopeStatements = copy.filter {
            $0.contains(StudioGemmaAssistancePresentation.sessionFailureUnavailableDetail)
        }
        #expect(sessionScopeStatements.count == 1)
        #expect(StudioGemmaAssistancePresentation.capabilityDetail.contains(
            StudioGemmaAssistancePresentation.sessionFailureUnavailableDetail
        ))
        for text in copy {
            expectPass09CapabilityBoundary(text)
        }
    }

    private func expectPass09CapabilityBoundary(_ text: String) {
        #expect(!text.contains("Session-failure inference and advice are unavailable in this build."))

        let forbiddenClaims = [
            "boot-failure suggestions",
            "boot-failure evidence",
            "failureInsight",
            "suppliedSuggestion",
            "modelApplied",
            "processes client-session evidence",
            "session-failure suggestions",
        ]
        for claim in forbiddenClaims {
            #expect(!text.localizedCaseInsensitiveContains(claim))
        }
    }

    private func status(
        policy: GemmaAssistancePolicy,
        availability: GemmaModelAvailability,
        revision: UInt64
    ) -> GemmaAssistanceStatus {
        GemmaAssistanceStatus(
            policy: policy,
            availability: availability,
            modelIdentity: availability == .available ? identity : nil,
            detail: availability == .available ? nil : "Model status unavailable.",
            revision: revision
        )
    }

    private func waitUntil(
        timeout: Duration = .seconds(2),
        condition: @escaping @MainActor () -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while !condition() {
            if clock.now >= deadline { throw TestTimeout() }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}

private actor GemmaPassiveStatusGate {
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

private struct TestTimeout: Error {}
