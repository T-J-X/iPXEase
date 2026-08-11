import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Production composition", .serialized)
@MainActor
struct ProductionCompositionTests {
    @Test("connected but unconfigured snapshots do not retain the connecting label")
    func connectedButUnconfiguredSnapshotUsesNeutralInterfaceLabel() {
        let now = Date(timeIntervalSince1970: 5)
        let presented = ProductionStudioService().adapt(
            ServiceSnapshot(state: .stopped, updatedAt: now),
            now: now
        )

        #expect(presented.connectionState == .available)
        #expect(presented.phase == .offline)
        #expect(presented.serverAddress == "Not configured")
        #expect(presented.selectedInterface == "—")
        #expect(presented.interfaceLabel == "—")
    }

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
