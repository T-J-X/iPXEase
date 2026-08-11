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

    @Test("configured to unconfigured transitions clear all network presentation fields")
    func configuredToUnconfiguredTransitionClearsNetworkPresentation() throws {
        let configuredAt = Date(timeIntervalSince1970: 10)
        let unconfiguredAt = Date(timeIntervalSince1970: 11)
        let configuration = try ServerConfiguration(
            interfaceName: "en7",
            subnet: try IPv4Subnet(cidr: "192.168.68.0/24"),
            serverAddress: try IPv4Address("192.168.68.107"),
            libraryRootPath: "/tmp/PXE-library",
            tftpRootPath: "/tmp/PXE-tftp"
        )
        let service = ProductionStudioService()

        let configured = service.presentAndStore(
            ServiceSnapshot(
                state: .running,
                configuration: configuration,
                updatedAt: configuredAt
            ),
            now: configuredAt
        )
        #expect(configured.serverAddress == "192.168.68.107")
        #expect(configured.selectedInterface == "en7")
        #expect(configured.interfaceLabel == "en7")

        let reset = service.presentAndStore(
            ServiceSnapshot(state: .stopped, configuration: nil, updatedAt: unconfiguredAt),
            now: unconfiguredAt
        )
        #expect(reset.serverAddress == "Not configured")
        #expect(reset.selectedInterface == "—")
        #expect(reset.interfaceLabel == "—")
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
