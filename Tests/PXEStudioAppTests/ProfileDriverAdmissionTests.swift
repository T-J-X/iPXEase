import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@MainActor
@Suite("Direct profile driver admission")
struct ProfileDriverAdmissionTests {
    enum InvalidSelection: CaseIterable, Equatable, Sendable {
        case missingWinPEFacts, olderWinPE, localSource, mismatchedInventory
    }

    @Test("direct Enable and Make Default reject unsupported selected packages",
          arguments: InvalidSelection.allCases)
    func directActivationRetainsDriverRequirements(_ invalid: InvalidSelection) throws {
        let fixture = try makeFixture(invalid)
        fixture.model.setProfileEnabled(fixture.profileID, enabled: true)
        #expect(fixture.service.profileEnabledCalls.isEmpty)
        #expect(fixture.model.presentedError != nil)
        fixture.model.makeDefaultProfile(fixture.profileID)
        #expect(fixture.service.defaultProfileCalls.isEmpty)
        #expect(!fixture.model.isProfileOperationRunning(fixture.profileID))
        #expect(!fixture.model.snapshot.profiles[0].isEnabled)
    }

    @Test("an enabled unsupported package cannot start a PC test",
          arguments: InvalidSelection.allCases)
    func directStartCannotBypassDriverRequirements(_ invalid: InvalidSelection) throws {
        let fixture = try makeFixture(invalid, enabled: true)
        let availability = fixture.model.physicalPCBootAvailability(profileID: fixture.profileID)
        #expect(!availability.isEnabled)
        if invalid != .localSource {
            let expectedReason = StudioProfileWorkflowPresentation.driverDeliveryBlockReason(
                image: fixture.model.snapshot.images[0], sourceMode: .authenticatedSession,
                customization: fixture.model.snapshot.profiles[0].customization
            )
            #expect(availability.disabledReason == expectedReason)
        }
        let accepted = fixture.model.startPhysicalPCBoot(profileID: fixture.profileID)
        #expect(!accepted)
        #expect(fixture.service.startQualificationCaptureCalls == 0)
        #expect(fixture.service.startCalls == 0)
    }

    @Test("direct Disable and package removal remain available before enabling a repaired profile")
    func disablingAndRemovingRepairsSelectedPackage() async throws {
        let fixture = try makeFixture(.missingWinPEFacts, enabled: true)
        var disabled = fixture.service.initialSnapshot
        disabled.revision = 2
        disabled.profiles[0].isEnabled = false
        fixture.service.profileEnabledResults = [.success(disabled)]
        fixture.model.setProfileEnabled(fixture.profileID, enabled: false)
        try await waitForProfileOperation(fixture)
        #expect(fixture.service.profileEnabledCalls.count == 1)
        #expect(fixture.service.profileEnabledCalls[0].1 == false)
        #expect(!fixture.model.snapshot.profiles[0].isEnabled)

        var removed = disabled
        removed.revision = 3
        removed.profiles[0].customization?.windowsDriverPayload = nil
        removed.profiles[0].customization?.driverSourceID = nil
        fixture.service.upsertProfileResults = [.success(removed)]
        fixture.model.saveProfile(BootProfile(
            id: fixture.profileID, name: "Repaired profile", imageID: removed.images[0].id,
            isEnabled: false, allowedFirmware: [.uefiX64],
            windowsSMBMode: .authenticatedSession, customization: removed.profiles[0].customization
        ))
        try await waitForProfileOperation(fixture)
        #expect(fixture.service.upsertProfileCalls.count == 1)
        #expect(fixture.model.snapshot.profiles[0].customization?.windowsDriverPayload == nil)

        var enabled = removed
        enabled.revision = 4
        enabled.profiles[0].isEnabled = true
        fixture.service.profileEnabledResults = [.success(enabled)]
        fixture.model.setProfileEnabled(fixture.profileID, enabled: true)
        try await waitForProfileOperation(fixture)
        #expect(fixture.service.profileEnabledCalls.count == 2)
        #expect(fixture.model.snapshot.profiles[0].isEnabled)
        #expect(fixture.service.startQualificationCaptureCalls == 0)
    }

    private struct Fixture {
        let model: StudioAppModel
        let service: StudioServiceStub
        let profileID: UUID
    }

    private func makeFixture(_ invalid: InvalidSelection, enabled: Bool = false) throws -> Fixture {
        let imageID = UUID()
        let profileID = UUID()
        let sourceID = UUID()
        let sourceMode: WindowsSMBProfileMode = invalid == .localSource ? .notRequired : .authenticatedSession
        let reference = WindowsDriverDeliveryReference(sourceID: sourceID, manifest: BootAsset(
            kind: .metadata, relativePath: try ManagedRelativePath("DriverPayloads/\(sourceID.uuidString)/manifest.json"),
            byteCount: 128, sha256: String(repeating: "d", count: 64)
        ))
        let customization = BootInstallCustomizationProfile(
            driverSourceID: invalid == .mismatchedInventory ? UUID() : sourceID,
            windowsDriverPayload: reference
        )
        var image = StudioBootImage(
            id: imageID, name: "Prepared Windows", release: "26H2", family: .windows,
            architecture: "x86_64", sizeBytes: 1_024, readiness: .ready, secureBoot: false,
            supportedFirmware: [.uefiX64], checksum: String(repeating: "a", count: 64), importedAt: .now,
            metadata: ["windows.build": "26300", "windows.bootBuild": "26300"]
        )
        if invalid == .missingWinPEFacts { image.metadata["windows.bootBuild"] = nil }
        if invalid == .olderWinPE { image.metadata["windows.bootBuild"] = "22621" }
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.supportsProfileEditing = true
        var snapshot = StudioSnapshot.empty
        snapshot.phase = .offline
        snapshot.connectionState = .available
        snapshot.authoritativeActiveWorkCount = 0
        snapshot.revision = 1
        snapshot.images = [image]
        snapshot.profiles = [StudioBootProfile(
            id: profileID, name: "Driver profile", subtitle: "Windows", imageID: imageID,
            isEnabled: enabled, isDefault: false, timeoutSeconds: 8, firmware: "UEFI x64",
            allowedFirmware: [.uefiX64], windowsSMBMode: sourceMode, customization: customization
        )]
        service.initialSnapshot = snapshot
        let model = StudioAppModel(
            service: service, preferencesStore: VolatileStudioPreferencesStore(StudioPreferences()),
            interfaceDiscovery: { [.init(name: "en7", displayName: "Ethernet", address: "192.0.2.10")] },
            launchArguments: []
        )
        return .init(model: model, service: service, profileID: profileID)
    }

    private func waitForProfileOperation(_ fixture: Fixture) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(2))
        while fixture.model.isProfileOperationRunning(fixture.profileID) {
            guard clock.now < deadline else {
                Issue.record("The profile operation exceeded its bounded wait.")
                throw CancellationError()
            }
            await Task.yield()
        }
    }
}
