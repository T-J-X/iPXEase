import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Qualification capture operator lifecycle", .serialized)
@MainActor
struct QualificationCaptureLifecycleTests {
    private func captureFixture() -> (StudioServiceStub, StudioSnapshot, UUID, UUID) {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        let imageID = UUID()
        let profileID = UUID()
        var offline = StudioSnapshot.empty
        offline.phase = .offline
        offline.revision = 1
        offline.connectionState = .available
        offline.authoritativeActiveWorkCount = 0
        offline.sessionTelemetryAvailability = .available
        offline.images = [StudioBootImage(
            id: imageID,
            name: "Inspected Windows media",
            release: "Current",
            family: .windows,
            architecture: "x86_64",
            sizeBytes: 1_024,
            readiness: .ready,
            secureBoot: false,
            supportedFirmware: [.uefiX64],
            checksum: String(repeating: "a", count: 64),
            importedAt: Date()
        )]
        offline.profiles = [StudioBootProfile(
            id: profileID,
            name: "Attended PC install",
            subtitle: "Windows",
            imageID: imageID,
            isEnabled: true,
            isDefault: true,
            timeoutSeconds: 5,
            firmware: "UEFI x64",
            allowedFirmware: [.uefiX64],
            windowsSMBMode: .authenticatedSession
        )]
        offline.diagnostics = [StudioDiagnosticCheck(
            id: "router-dhcp",
            title: "Router DHCP authority",
            detail: "Existing router remains authoritative.",
            remediation: nil,
            symbol: "network",
            status: .passed
        )]
        service.supportsProfileEditing = true
        return (service, offline, imageID, profileID)
    }

    @Test("an explicit PC test keeps Stop available and termination drains the service", arguments: [false, true])
    func captureRetainsOperatorStopAndTermination(automaticClientDiscovery: Bool) async throws {
        let (service, initial, imageID, profileID) = captureFixture()
        var offline = initial
        if automaticClientDiscovery {
            var emptyCatalog = offline
            emptyCatalog.profiles = []
            service.initialSnapshot = emptyCatalog
            var savedDraft = offline
            savedDraft.revision = 2
            savedDraft.profiles[0].isEnabled = false
            savedDraft.profiles[0].isDefault = false
            service.upsertProfileHandler = { _ in
                service.initialSnapshot = savedDraft
                return savedDraft
            }
            offline.revision = 3
            service.profileEnabledResults = [.success(offline)]
        } else {
            service.initialSnapshot = offline
        }
        var online = offline
        online.phase = .online
        online.revision = 4
        service.diagnosticHandler = {
            service.initialSnapshot = online
            return offline
        }
        var stopped = offline
        stopped.revision = 5
        service.stopResults = [.success(stopped)]

        let model = StudioAppModel(
            service: service,
            preferencesStore: VolatileStudioPreferencesStore(StudioPreferences()),
            interfaceDiscovery: {
                [StudioNetworkInterface(name: "en7", displayName: "Ethernet", address: "192.0.2.10")]
            },
            launchArguments: automaticClientDiscovery ? [] : [
                "IPXease", "-PXEaseQualificationCapture", imageID.uuidString,
                "uefi", "en7", "192.0.2.10", "9090", "14400",
                profileID.uuidString, "authenticated", "client=001122334455"
            ]
        )

        if automaticClientDiscovery {
            // Exercise the same new disabled draft and enable operation the
            // profile editor submits, without engineering launch arguments.
            model.saveProfile(PXECore.BootProfile(
                id: profileID,
                name: "Attended PC install",
                imageID: imageID,
                isEnabled: false,
                allowedFirmware: [.uefiX64],
                windowsSMBMode: .authenticatedSession
            ))
            try await waitForProfileOperation(model, profileID: profileID)
            #expect(service.upsertProfileCalls.count == 1)
            #expect(model.physicalPCBootPresentation(profileID: profileID).action == .enableProfile)
            model.setProfileEnabled(profileID, enabled: true)
            try await waitForProfileOperation(model, profileID: profileID)
            #expect(service.profileEnabledCalls.count == 1)
            #expect(model.physicalPCBootPresentation(profileID: profileID).action == .tryOnPC)
            #expect(StudioBootMenuPresentation.projection(
                profiles: model.snapshot.profiles, images: model.snapshot.images
            ).unavailableReason(for: profileID) != nil)
            service.initialSnapshot = offline
            #expect(model.physicalPCBootAvailability(profileID: profileID).isEnabled)
            let accepted = model.startPhysicalPCBoot(profileID: profileID)
            #expect(accepted)
        }

        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(2))
        while model.isDiagnosticsRunning || model.isServerCommandRunning {
            guard clock.now < deadline else {
                _ = await model.stopForApplicationTermination()
                Issue.record("The bounded capture did not finish startup.")
                return
            }
            await Task.yield()
        }

        #expect(service.startQualificationCaptureCalls == 1)
        let expectedMode: StudioQualificationEvidence = automaticClientDiscovery ? .silent : .record
        #expect(service.qualificationEvidenceModes == [expectedMode])
        #expect(StudioQualificationEvidence.current == .silent)
        let request = try #require(service.qualificationCaptureRequests.first)
        let expectedBinding: String? = automaticClientDiscovery ? nil : "001122334455"
        #expect(request.clientBinding == expectedBinding)
        #expect(request.imageID == imageID)
        #expect(request.profileID == profileID)
        #expect(request.firmware == .uefiX64)
        #expect(request.windowsSMBMode == .authenticatedSession)
        #expect(request.configuration.interfaceName == "en7")
        #expect(request.configuration.address == "192.0.2.10")
        #expect(service.startCalls == 0)
        #expect(model.isQualificationCaptureRunning)
        #expect(model.canToggleServer)
        #expect(model.serverToggleTitle == "Stop Server")
        #expect(model.serverToggleHelp.contains("Stop PXE services"))
        #expect(model.windowsSMBTokenPresentation(for: profileID)?.state == .consumed)

        let terminationMayProceed = await model.stopForApplicationTermination()

        #expect(terminationMayProceed)
        #expect(service.stopCalls == 1)
        #expect(service.prepareForTerminationCalls == 1)
        #expect(model.snapshot.phase == .offline)
        #expect(!model.isQualificationCaptureRunning)

        // A later ordinary run cannot inherit the old capture or its Stop marker.
        var subsequent = online
        subsequent.revision = stopped.revision + 1
        subsequent.generatedAt = Date()
        #expect(model.applySnapshot(subsequent))
        #expect(!model.isQualificationCaptureRunning)
    }

    @Test("a fresh heartbeat keeps the same candidate checks without extending their deadline")
    func equivalentQualificationHeartbeat() {
        let (_, initial, _, _) = captureFixture()
        var accepted = initial
        var refreshed = initial
        refreshed.serviceInstanceID = UUID()
        let now = initial.generatedAt.addingTimeInterval(0.25)
        refreshed.generatedAt = now
        #expect(StudioAppModel.retainsQualificationChecks(from: accepted, in: refreshed, at: now))
        accepted.serviceInstanceID = refreshed.serviceInstanceID
        #expect(StudioAppModel.retainsQualificationChecks(from: accepted, in: refreshed, at: now))
        let late = initial.generatedAt.addingTimeInterval(initial.staleAfter + 1)
        var changed = refreshed
        changed.generatedAt = late
        #expect(!StudioAppModel.retainsQualificationChecks(from: accepted, in: changed, at: late))
        changed = refreshed
        changed.serviceInstanceID = UUID()
        #expect(!StudioAppModel.retainsQualificationChecks(from: accepted, in: changed, at: now))
        changed = refreshed
        changed.revision += 1
        #expect(!StudioAppModel.retainsQualificationChecks(from: accepted, in: changed, at: now))
        changed = accepted
        changed.diagnostics[0].status = .failed
        #expect(!StudioAppModel.retainsQualificationChecks(from: accepted, in: changed, at: now))
    }

    enum RejectedPreflight: CaseIterable, Sendable {
        case online, degraded, superseded, otherInstance, disabledProfile, sleep, failedRequest
    }

    @Test("rejected PC preflight keeps the unused SMB token", arguments: RejectedPreflight.allCases)
    func rejectedPreflightPreservesToken(reason: RejectedPreflight) async throws {
        let (service, initial, _, profileID) = captureFixture()
        var offline = initial
        offline.revision = 2
        offline.serviceInstanceID = UUID()
        service.initialSnapshot = offline
        let model = StudioAppModel(
            service: service,
            preferencesStore: VolatileStudioPreferencesStore(StudioPreferences()),
            interfaceDiscovery: {
                [StudioNetworkInterface(name: "en7", displayName: "Ethernet", address: "192.0.2.10")]
            },
            launchArguments: []
        )
        service.diagnosticHandler = { [weak model, weak service] in
            var report = offline
            report.revision = 3
            switch reason {
            case .online: report.phase = .online
            case .degraded: report.phase = .degraded
            case .superseded: report.revision = 1
            case .otherInstance: report.serviceInstanceID = UUID()
            case .disabledProfile: report.profiles[0].isEnabled = false
            case .sleep: model?.handleSystemSleep()
            case .failedRequest: throw StudioServiceStub.StubError.unimplemented
            }
            // A regression must fail on the unwanted request, without entering
            // the readiness polling loop in the synthetic service.
            var online = offline
            online.revision = 4
            online.phase = .online
            service?.initialSnapshot = online
            return report
        }
        #expect(model.windowsSMBTokenPresentation(for: profileID)?.state == .ready)
        let accepted = model.startPhysicalPCBoot(profileID: profileID)
        try #require(accepted)
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(2))
        while model.isDiagnosticsRunning || model.isServerCommandRunning {
            guard clock.now < deadline else {
                Issue.record("Rejected PC preflight did not finish within its bounded wait.")
                return
            }
            await Task.yield()
        }
        #expect(service.diagnosticCalls == 1)
        #expect(service.startQualificationCaptureCalls == 0)
        #expect(service.startCalls == 0)
        #expect(model.windowsSMBTokenPresentation(for: profileID)?.state == .ready)
        #expect(!model.isQualificationCaptureRunning)
        #expect(!model.snapshot.diagnostics.contains { $0.status == .running })
    }

    @Test("a failed PC preflight retires an earlier ordinary Start approval")
    func rejectedPCPreflightDoesNotRestoreStart() async throws {
        let (service, offline, _, profileID) = captureFixture()
        service.initialSnapshot = offline
        service.diagnosticResults = [
            .success(offline), .failure(StudioServiceStub.StubError.unimplemented), .success(offline),
        ]
        let model = StudioAppModel(
            service: service,
            preferencesStore: VolatileStudioPreferencesStore(StudioPreferences()),
            interfaceDiscovery: {
                [StudioNetworkInterface(name: "en7", displayName: "Ethernet", address: "192.0.2.10")]
            },
            launchArguments: []
        )
        func waitForChecks() async throws {
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: .seconds(2))
            while model.isDiagnosticsRunning || model.isServerCommandRunning {
                guard clock.now < deadline else { throw CancellationError() }
                await Task.yield()
            }
        }
        model.runDiagnostics()
        try await waitForChecks()
        try #require(model.canToggleServer)
        try #require(model.startPhysicalPCBoot(profileID: profileID))
        try await waitForChecks()
        #expect(!model.canToggleServer)
        try #require(model.applySnapshot(offline))
        #expect(!model.canToggleServer)
        #expect(service.startQualificationCaptureCalls == 0)
        #expect(model.windowsSMBTokenPresentation(for: profileID)?.state == .ready)
        model.runDiagnostics()
        try await waitForChecks()
        #expect(service.diagnosticCalls == 3)
        #expect(model.canToggleServer)
    }

    private func waitForProfileOperation(_ model: StudioAppModel, profileID: UUID) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(2))
        while model.isProfileOperationRunning(profileID) {
            guard clock.now < deadline else {
                Issue.record("The profile save or enable operation exceeded its bounded wait.")
                throw CancellationError()
            }
            await Task.yield()
        }
    }
}
