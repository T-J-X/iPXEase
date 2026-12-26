import Foundation
import PXEServiceKit
import Testing
@testable import PXEStudioApp

@Suite("Privileged action capabilities", .serialized)
@MainActor
struct ActionCapabilityTests {
    enum MissingAuthority: String, CaseIterable {
        case helper
        case connection
        case owner
    }

    @Test(
        "each privileged authority condition disables and guards import and diagnostics",
        arguments: MissingAuthority.allCases
    )
    func missingAuthorityFailsClosed(_ missing: MissingAuthority) async {
        let service = StudioServiceStub()
        service.supportsProfileEditing = true
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        service.initialSnapshot = initial
        let model = StudioAppModel(service: service)
        model.helperStatus = .enabled
        model.snapshot.connectionState = .available
        model.hasManagementOwner = true

        switch missing {
        case .helper:
            model.helperStatus = .notRegistered
        case .connection:
            model.snapshot.connectionState = .stale
            service.refreshSnapshotHandler = {
                var refreshed = initial
                refreshed.connectionState = .stale
                return refreshed
            }
        case .owner:
            model.hasManagementOwner = false
        }

        #expect(!model.canImportImage)
        #expect(!model.canRunDiagnostics)
        #expect(!model.canManageLibrarySources)
        #expect(!model.canManageDownloads)
        #expect(!model.canEditProfiles)

        model.importImage(at: URL(fileURLWithPath: "/tmp/blocked-\(missing.rawValue).iso"))
        model.runDiagnostics()
        await Task.yield()

        #expect(service.importedURLs.isEmpty)
        #expect(service.diagnosticCalls == 0)
        #expect(model.presentedError != nil)
    }

    @Test("a non-privileged composition does not invent helper or owner requirements")
    func nonPrivilegedCompositionBypassesHelperAuthority() {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        let model = StudioAppModel(service: service)
        model.helperStatus = .notFound
        model.snapshot.connectionState = .unavailable
        model.hasManagementOwner = false

        #expect(model.canImportImage)
        #expect(model.canRunDiagnostics)
    }

    @Test("in-process catalog operations remain local while Start and Test Boot require the runner")
    func inProcessCapabilitiesSplitControlPlaneFromRunner() {
        let now = Date(timeIntervalSince1970: 9_000)
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.requiresEnabledRunner = true
        service.supportsProfileEditing = true
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        initial.generatedAt = now
        initial.staleAfter = 30
        initial.services = StudioServiceKind.allCases.map {
            StudioServiceState(
                kind: $0,
                lifecycle: .stopped,
                processIdentifier: nil,
                bindEndpoints: [],
                observedAt: now,
                lastTransitionAt: now,
                lastError: nil,
                activeGeneration: nil,
                healthEvidence: [],
                observationAvailability: .available
            )
        }
        service.initialSnapshot = initial
        let model = StudioAppModel(
            service: service,
            clientOnlyTestBootLauncherAvailable: true,
            interfaceDiscovery: {
                [StudioNetworkInterface(name: "en0", displayName: "Ethernet", address: "192.168.50.21")]
            },
            currentDate: { now.addingTimeInterval(1) }
        )
        model.helperStatus = .notRegistered

        #expect(model.canImportImage)
        #expect(model.canManageImages)
        #expect(model.canManageLibrarySources)
        #expect(model.canEditProfiles)
        #expect(!model.canToggleServer)
        #expect(model.serverToggleHelp.contains("data-plane runner"))
        #expect(model.testBootLaunchAvailability.help.contains("data-plane runner"))

        model.helperStatus = .enabled

        #expect(model.serverToggleHelp.contains("preflight"))
        #expect(model.canImportImage)
        #expect(model.canEditProfiles)
    }

    @Test("missing in-process runner degrades only runner evidence and keeps local control-plane access")
    func missingRunnerPreservesLocalControlPlaneTruth() {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.requiresEnabledRunner = true
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        initial.phase = .offline
        service.initialSnapshot = initial
        let model = StudioAppModel(
            service: service,
            helperRegistration: ActionHelperServiceStub(status: .notRegistered)
        )

        model.refreshHelperStatus()

        #expect(model.snapshot.connectionState == .available)
        #expect(model.snapshot.phase == .degraded)
        #expect(model.canManageImages)
        #expect(model.snapshot.services
            .filter { $0.kind == .proxyDHCP || $0.kind == .tftp }
            .allSatisfy { $0.observationAvailability == .unavailable })
        #expect(model.snapshot.diagnostics
            .first { $0.id == "helper" }?.title == "Privileged data-plane runner")
    }

    @Test("fully authorized fresh evidence enables and executes privileged positive paths")
    func fullyAuthorizedPositivePath() async {
        let observedAt = Date(timeIntervalSince1970: 10_000)
        let service = StudioServiceStub()
        service.supportsProfileEditing = true
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        initial.generatedAt = observedAt
        initial.staleAfter = 30
        service.initialSnapshot = initial
        service.importImageHandler = { _ in
            var imported = initial
            imported.revision = 1
            imported.generatedAt = observedAt.addingTimeInterval(1)
            return imported
        }
        service.diagnosticHandler = {
            var diagnosed = initial
            diagnosed.revision = 2
            diagnosed.generatedAt = observedAt.addingTimeInterval(2)
            return diagnosed
        }
        let model = StudioAppModel(service: service, currentDate: { observedAt.addingTimeInterval(3) })
        model.helperStatus = .enabled
        model.hasManagementOwner = true

        #expect(model.canImportImage)
        #expect(model.canRunDiagnostics)
        #expect(model.canManageLibrarySources)
        #expect(model.canManageDownloads)
        #expect(model.canEditProfiles)

        model.importImage(at: URL(fileURLWithPath: "/tmp/authorized.iso"))
        await waitUntil { !model.isImporting }
        model.runDiagnostics()
        await waitUntil { !model.isDiagnosticsRunning }

        #expect(service.importedURLs.count == 1)
        #expect(service.diagnosticCalls == 1)
    }

    @Test("batch import processes every selected ISO and preserves successful results")
    func batchImportProcessesEverySelection() async {
        let observedAt = Date(timeIntervalSince1970: 15_000)
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        initial.generatedAt = observedAt
        initial.staleAfter = 30
        service.initialSnapshot = initial
        var revision: UInt64 = 0
        service.importImageHandler = { _ in
            revision += 1
            var imported = initial
            imported.revision = Int(revision)
            imported.generatedAt = observedAt.addingTimeInterval(TimeInterval(revision))
            return imported
        }
        let model = StudioAppModel(
            service: service,
            currentDate: { observedAt.addingTimeInterval(3) }
        )
        let urls = [
            URL(fileURLWithPath: "/tmp/ubuntu.iso"),
            URL(fileURLWithPath: "/tmp/windows.iso"),
            URL(fileURLWithPath: "/tmp/ubuntu.iso"),
        ]

        model.importImages(at: urls)
        await waitUntil { !model.isImporting }

        #expect(service.importedURLs == Array(urls.prefix(2)))
        #expect(model.presentedError == nil)
        #expect(model.snapshot.revision == 2)
    }

    @Test("drag selection keeps every ISO and ignores non-media drops")
    func dragSelectionKeepsEveryISO() {
        let urls = [
            URL(fileURLWithPath: "/tmp/first.ISO"),
            URL(fileURLWithPath: "/tmp/readme.txt"),
            URL(fileURLWithPath: "/tmp/second.iso"),
        ]

        #expect(
            StudioImageLibraryImportSelection.isoURLs(from: urls)
                == [urls[0], urls[2]]
        )
    }

    @Test("expired connection evidence fails closed even when cached state says available")
    func expiredConnectionEvidenceFailsClosed() {
        let observedAt = Date(timeIntervalSince1970: 20_000)
        let service = StudioServiceStub()
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        initial.generatedAt = observedAt
        initial.staleAfter = 15
        service.initialSnapshot = initial
        let model = StudioAppModel(service: service, currentDate: { observedAt.addingTimeInterval(16) })
        model.helperStatus = .enabled
        model.hasManagementOwner = true

        #expect(!model.canImportImage)
        #expect(!model.canRunDiagnostics)
        #expect(!model.canManageLibrarySources)
        #expect(!model.canManageDownloads)
    }

    @Test("helper-unavailable mutation failure invalidates cached connection authority")
    func helperFailureInvalidatesAuthority() async {
        let observedAt = Date(timeIntervalSince1970: 30_000)
        let service = StudioServiceStub()
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        initial.generatedAt = observedAt
        service.initialSnapshot = initial
        service.importImageHandler = { _ in throw StudioServiceError.helperUnavailable }
        let model = StudioAppModel(service: service, currentDate: { observedAt })
        model.helperStatus = .enabled
        model.hasManagementOwner = true

        model.importImage(at: URL(fileURLWithPath: "/tmp/disconnected.iso"))
        await waitUntil { !model.isImporting }

        #expect(model.snapshot.connectionState == .unavailable)
        #expect(!model.canImportImage)
        #expect(model.presentedError?.contains("privileged helper") == true)
    }

    @Test("import refreshes authority after picker delay before daemon mutation")
    func importRefreshesAuthorityAfterPickerDelay() async {
        let observedAt = Date(timeIntervalSince1970: 40_000)
        let service = StudioServiceStub()
        service.supportsProfileEditing = true
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        initial.generatedAt = observedAt
        initial.staleAfter = 15
        service.initialSnapshot = initial
        service.refreshSnapshotHandler = {
            var refreshed = initial
            refreshed.revision = 1
            refreshed.generatedAt = observedAt.addingTimeInterval(20)
            return refreshed
        }
        service.importImageHandler = { _ in
            var imported = initial
            imported.revision = 2
            imported.generatedAt = observedAt.addingTimeInterval(21)
            return imported
        }

        let model = StudioAppModel(
            service: service,
            currentDate: { observedAt.addingTimeInterval(20) }
        )
        model.helperStatus = .enabled
        model.hasManagementOwner = true

        // The picker returned after the original evidence lease expired. The
        // mutation is allowed to proceed only after the fresh snapshot below.
        model.importImage(at: URL(fileURLWithPath: "/tmp/picker-delayed.iso"))
        await waitUntil { !model.isImporting }

        #expect(service.refreshSnapshotCalls == 1)
        #expect(service.importedURLs.count == 1)
        #expect(model.presentedError == nil)
    }

    private func waitUntil(
        timeout: Duration = .seconds(2),
        condition: @escaping @MainActor () -> Bool
    ) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while !condition() {
            guard clock.now < deadline else {
                Issue.record("Timed out waiting for privileged operation")
                return
            }
            await Task.yield()
        }
    }
}

@MainActor
private final class ActionHelperServiceStub: HelperServiceManaging {
    var status: HelperRegistrationStatus

    init(status: HelperRegistrationStatus) {
        self.status = status
    }

    func register() throws { status = .enabled }
    func unregister() async throws { status = .notRegistered }
}
