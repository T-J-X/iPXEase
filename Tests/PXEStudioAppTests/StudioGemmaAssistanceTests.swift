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
        service.gemmaAssistanceStatusResults = [.success(status(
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

        let request = try #require(service.gemmaAssistancePolicyRequests.first)
        #expect(request.policy == .disabled)
        #expect(request.expectedRevision == 3)
        #expect(model.gemmaAssistanceStatus?.policy == .disabled)
        #expect(model.gemmaAssistanceStatus?.permitsModelInvocation == false)
        #expect(preferences.load().gemmaAssistancePolicy == .disabled)
    }

    @Test("turning off uses the last confirmed revision without another availability probe")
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
        #expect(model.gemmaAssistanceFailure?.contains("on-device Gemma assistance policy") == true)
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
        #expect(
            enabled.statusDetail
                == "The bundled Gemma model is available only for advisory ISO and source-evidence classification on this Mac. The model does not process client-session evidence. Session-failure inference and advice are unavailable in this build."
        )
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
        #expect(unavailable.statusDetail.contains("Advisory ISO and source-evidence classification is unavailable."))
        #expect(unavailable.statusDetail.contains("The bundled model is missing."))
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
        #expect(offNotConfirmed.statusDetail.contains("last reported advisory ISO and source-evidence classification on"))
        expectPass09CapabilityBoundary(offNotConfirmed.statusDetail)
    }

    @Test("Settings copy states the exact Pass 09 capability boundary")
    func settingsCapabilityCopy() {
        let copy = [
            StudioGemmaAssistancePresentation.toggleHelp,
            StudioGemmaAssistancePresentation.capabilityDetail,
            StudioGemmaAssistancePresentation.deterministicFallbackDetail,
        ]

        #expect(StudioGemmaAssistancePresentation.toggleHelp.contains("Gemma model only for advisory ISO"))
        #expect(StudioGemmaAssistancePresentation.capabilityDetail.contains("Gemma runs only for advisory ISO"))
        #expect(StudioGemmaAssistancePresentation.capabilityDetail.contains("never sets readiness"))
        #expect(StudioGemmaAssistancePresentation.deterministicFallbackDetail.contains("PXE services"))
        #expect(
            StudioGemmaAssistancePresentation.sessionFailureUnavailableDetail
                == "The model does not process client-session evidence. Session-failure inference and advice are unavailable in this build."
        )
        for text in copy {
            expectPass09CapabilityBoundary(text)
        }
    }

    private func expectPass09CapabilityBoundary(_ text: String) {
        #expect(text.localizedCaseInsensitiveContains("ISO"))
        #expect(text.localizedCaseInsensitiveContains("source-evidence"))
        #expect(text.contains(StudioGemmaAssistancePresentation.sessionFailureUnavailableDetail))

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

private struct TestTimeout: Error {}
