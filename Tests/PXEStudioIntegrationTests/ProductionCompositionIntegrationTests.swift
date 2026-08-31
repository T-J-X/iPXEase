import Testing
@testable import PXEStudioApp

@Suite("Production composition integration", .serialized)
@MainActor
struct ProductionCompositionIntegrationTests {
    @Test("legacy environment switches cannot select fixture composition")
    func legacyEnvironmentSwitchesAreIgnored() {
        // The in-process control plane is the only application composition.
        // Historical environment values cannot reactivate the retired lane.
        let inProcessEnvironments = [
            [String: String](),
            ["PXE_STUDIO_DEMO_MODE": "1"],
            ["PXE_STUDIO_SERVICE_MODE": "local"],
            ["PXE_STUDIO_SERVICE_MODE": "production"],
            ["CONFIGURATION": "Debug"],
            ["CONFIGURATION": "Release"],
            ["PXEASE_IN_PROCESS": "0"],
            ["PXEASE_XPC_LANE": "1"],
        ]

        for environment in inProcessEnvironments {
            let service = StudioServiceEnvironment.makeDefault(environment: environment)
            #expect(service is InProcessStudioService)
            #expect(!service.requiresEnabledHelper)
            #expect(service.initialSnapshot.images.isEmpty)
            #expect(service.initialSnapshot.sessions.isEmpty)
            #expect(service.initialSnapshot.throughput.isEmpty)
        }
    }
}
