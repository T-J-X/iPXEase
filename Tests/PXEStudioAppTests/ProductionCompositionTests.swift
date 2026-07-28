import Testing
@testable import PXEStudioApp

@Suite("Production composition", .serialized)
@MainActor
struct ProductionCompositionTests {
    @Test("all ordinary environment variants select the production service")
    func ordinaryCompositionIsAlwaysProduction() {
        let environments = [
            [String: String](),
            ["PXE_STUDIO_DEMO_MODE": "1"],
            ["PXE_STUDIO_SERVICE_MODE": "local"],
            ["PXE_STUDIO_SERVICE_MODE": "production"],
            ["CONFIGURATION": "Release"],
        ]

        for environment in environments {
            let service = StudioServiceEnvironment.makeDefault(environment: environment)
            #expect(service is ProductionStudioService)
            #expect(service.requiresEnabledHelper)
            #expect(service.initialSnapshot.images.isEmpty)
            #expect(service.initialSnapshot.sessions.isEmpty)
            #expect(service.initialSnapshot.throughput.isEmpty)
        }
    }
}
