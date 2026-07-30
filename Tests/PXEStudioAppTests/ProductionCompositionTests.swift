import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Production composition", .serialized)
@MainActor
struct ProductionCompositionTests {
    @Test("full-preflight findings preserve stable diagnostic IDs")
    func fullPreflightFindingsPreserveIDs() {
        let now = Date(timeIntervalSince1970: 10)
        let backend = ServiceSnapshot(
            state: .stopped,
            diagnostics: [
                DiagnosticReport(
                    kind: .fullPreflight,
                    status: .warning,
                    summary: "Preflight completed with warnings.",
                    findings: [
                        DiagnosticFinding(
                            id: "router-dhcp",
                            severity: .information,
                            title: "Router DHCP",
                            detail: "Cached lease check passed.",
                            remediation: nil
                        ),
                        DiagnosticFinding(
                            id: "library",
                            severity: .error,
                            title: "Managed library",
                            detail: "Managed library is read only.",
                            remediation: "Open a writable folder."
                        )
                    ]
                )
            ],
            updatedAt: now
        )
        let service = ProductionStudioService()
        let presented = service.adapt(backend, now: now)

        #expect(presented.diagnostics.contains(where: { $0.id == "router-dhcp" }))
        #expect(presented.diagnostics.contains(where: { $0.id == "library" }))
        #expect(presented.diagnostics.first(where: { $0.id == "router-dhcp" })?.title == "Router DHCP")
        #expect(presented.diagnostics.first(where: { $0.id == "fullPreflight-router-dhcp" }) == nil)
    }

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
