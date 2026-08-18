import Testing
@testable import PXEStudioApp

@Suite("Production composition integration", .serialized)
@MainActor
struct ProductionCompositionIntegrationTests {
    @Test("legacy environment switches cannot select fixture composition")
    func legacyEnvironmentSwitchesAreIgnored() {
        // Phase A/B flip: the in-process control plane is the default lane;
        // only the explicit PXEASE_XPC_LANE=1 opt-out selects the XPC lane.
        let inProcessEnvironments = [
            [String: String](),
            ["PXE_STUDIO_DEMO_MODE": "1"],
            ["PXE_STUDIO_SERVICE_MODE": "local"],
            ["PXE_STUDIO_SERVICE_MODE": "production"],
            ["CONFIGURATION": "Debug"],
            ["CONFIGURATION": "Release"],
        ]

        for environment in inProcessEnvironments {
            let service = StudioServiceEnvironment.makeDefault(environment: environment)
            #expect(service is InProcessStudioService)
            #expect(!service.requiresEnabledHelper)
            #expect(service.initialSnapshot.images.isEmpty)
            #expect(service.initialSnapshot.sessions.isEmpty)
            #expect(service.initialSnapshot.throughput.isEmpty)
        }

        let xpcService = StudioServiceEnvironment.makeDefault(
            environment: [StudioServiceEnvironment.xpcLaneEnvironmentKey: "1"]
        )
        #expect(xpcService is ProductionStudioService)
        #expect(xpcService.requiresEnabledHelper)
    }
}
