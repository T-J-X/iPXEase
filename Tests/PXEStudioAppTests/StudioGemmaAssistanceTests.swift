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

    @Test("available, unavailable, and incompatible states use explicit user-facing copy")
    func statusPresentation() throws {
        let enabled = StudioGemmaAssistancePresentation.resolve(
            requestedPolicy: .enabled,
            status: status(policy: .enabled, availability: .available, revision: 2),
            isUpdating: false,
            failure: nil
        )
        #expect(enabled.statusTitle == "Available · On-device")
        #expect(enabled.statusDetail.contains("advisory"))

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
        #expect(unavailable.statusDetail == "The bundled model is missing.")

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

        let offNotConfirmed = StudioGemmaAssistancePresentation.resolve(
            requestedPolicy: .disabled,
            status: status(policy: .enabled, availability: .available, revision: 5),
            isUpdating: false,
            failure: "The service rejected the change."
        )
        #expect(offNotConfirmed.statusTitle == "Off not confirmed")
        #expect(offNotConfirmed.statusDetail.contains("last reported Gemma assistance on"))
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
