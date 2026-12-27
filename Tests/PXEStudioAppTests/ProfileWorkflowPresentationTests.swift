import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Profile workflow presentation")
@MainActor
struct ProfileWorkflowPresentationTests {
    enum InvalidChoice: CaseIterable, Sendable {
        case unsupportedFirmware, localSource, customScript
    }
    @Test("current Ready state supersedes earlier draft warnings without changing saved metadata")
    func currentReadinessAndSavedNotesRemainSeparate() throws {
        let image = makeImage()
        let asset = BootAsset(kind: .metadata, relativePath: try ManagedRelativePath("Assets/old/settings.json"),
                              byteCount: 12, sha256: String(repeating: "b", count: 64))
        let customization = BootInstallCustomizationProfile(
            release: "Unknown release", assets: [asset],
            blockedReasons: ["This image was Action Required when the draft was created."]
        )
        let review = StudioProfileWorkflowPresentation.authorityReview(image: image, customization: customization)
        #expect(review.readiness == .ready)
        #expect(!review.currentDetail.contains("Action Required"))
        #expect(review.savedNotes == customization.blockedReasons)
        let saved = try StudioProfileDraftRules.customizationForPersistence(
            customization, assetPathsText: asset.relativePath.rawValue, driverSourceText: nil
        )
        #expect(saved == customization)
    }

    @Test("a current image failure remains visible independently of earlier notes")
    func currentFailureIsNotHidden() {
        var image = makeImage()
        image.readiness = .actionRequired
        image.note = "The source identity could not be verified."
        let review = StudioProfileWorkflowPresentation.authorityReview(
            image: image, customization: .init(blockedReasons: ["Earlier draft note"])
        )
        #expect(review.readiness == .actionRequired)
        #expect(review.currentDetail == image.readinessDetail)
        #expect(review.savedNotes == ["Earlier draft note"])
    }

    @Test("disabled profiles repair invalid settings before Enable", arguments: InvalidChoice.allCases)
    func repairPrecedesEnable(_ invalidChoice: InvalidChoice) {
        let image = makeImage()
        var profile = makeProfile(image: image)
        switch invalidChoice {
        case .unsupportedFirmware: profile.allowedFirmware.append(.legacyBIOS)
        case .localSource: profile.windowsSMBMode = .notRequired
        case .customScript: profile.customScript = "#!ipxe"
        }
        let result = StudioProfileWorkflowPresentation.windowsNextStep(
            profile: profile, image: image,
            current: .init(title: "Enable this profile", detail: "Saved", action: .enableProfile)
        )
        #expect(result.action == .editProfile)
    }

    @Test("valid disabled profiles retain Enable without granting normal publication")
    func enabledIntentDoesNotGrantQualification() {
        let image = makeImage()
        var profile = makeProfile(image: image)
        let result = StudioProfileWorkflowPresentation.windowsNextStep(
            profile: profile, image: image,
            current: .init(title: "Enable this profile", detail: "Saved", action: .enableProfile)
        )
        #expect(result.action == .enableProfile)
        profile.isEnabled = true
        #expect(StudioBootMenuPresentation.projection(profiles: [profile], images: [image]).entries.isEmpty)
        #expect(StudioBootMenuPresentation.projection(profiles: [profile], images: [image]).unavailableReason(for: profile.id) != nil)
    }

    @Test("prepared files and an inventory alone have different attachment states")
    func inventoryIsNotDelivery() throws {
        let sourceID = UUID()
        let inventoryOnly = BootInstallCustomizationProfile(driverSourceID: sourceID)
        #expect(!StudioProfileWorkflowPresentation.drivers(customization: inventoryOnly, sources: []).isAttached)
        let attached = try makeDriverCustomization(sourceID: sourceID)
        #expect(StudioProfileWorkflowPresentation.drivers(customization: attached, sources: []).isAttached)
    }

    @Test("executing WinPE facts govern driver delivery and missing facts stay blocked")
    func winPECapabilityDoesNotUseInstalledOSBuild() throws {
        var image = makeImage()
        let customization = try makeDriverCustomization()
        image.metadata["windows.bootBuild"] = "22621"
        #expect(StudioProfileWorkflowPresentation.driverDeliveryBlockReason(
            image: image, sourceMode: .authenticatedSession, customization: customization
        ) != nil)
        image.metadata["windows.bootBuild"] = nil
        let missingFacts = StudioProfileWorkflowPresentation.driverDeliveryBlockReason(
            image: image, sourceMode: .authenticatedSession, customization: customization
        )
        #expect(missingFacts?.contains("Refresh Windows Setup Information") == true)
        image.metadata["windows.bootBuild"] = "26100"
        #expect(StudioProfileWorkflowPresentation.driverDeliveryBlockReason(
            image: image, sourceMode: .authenticatedSession, customization: customization
        ) == nil)
        image.metadata["windows.build"] = "22631"
        #expect(StudioProfileWorkflowPresentation.driverDeliveryBlockReason(
            image: image, sourceMode: .authenticatedSession, customization: customization
        ) == nil)
        image.metadata["windows.build"] = "19045"
        #expect(StudioProfileWorkflowPresentation.driverDeliveryBlockReason(
            image: image, sourceMode: .authenticatedSession, customization: customization
        ) != nil)
        image.metadata["windows.build"] = "26300"
        image.metadata["windows.bootBuild"] = String(UInt64(UInt32.max) + 1)
        #expect(StudioProfileWorkflowPresentation.driverDeliveryBlockReason(
            image: image, sourceMode: .authenticatedSession, customization: customization
        ) != nil)
        image.metadata["windows.bootBuild"] = "26100"
        image.metadata["windows.build"] = String(UInt64(UInt32.max) + 1)
        #expect(StudioProfileWorkflowPresentation.driverDeliveryBlockReason(
            image: image, sourceMode: .authenticatedSession, customization: customization
        ) != nil)
        image.metadata["windows.build"] = "26300"
        #expect(StudioProfileWorkflowPresentation.driverDeliveryBlockReason(
            image: image, sourceMode: .notRequired, customization: customization
        ) != nil)
    }

    @Test("unsupported selected packages remain removable and retainable as disabled drafts")
    func unsupportedPackageCanBeRemovedOrSavedAsDraft() throws {
        var image = makeImage()
        image.metadata["windows.bootBuild"] = nil
        var customization = try makeDriverCustomization()
        let profile = BootProfile(name: "Saved draft", imageID: image.id, isEnabled: false,
                                  allowedFirmware: [.uefiX64], customization: customization)
        let saved = try StudioProfileDraftRules.profileForPersistence(
            profile, image: image, argumentsText: "", customScriptDraftEnabled: false,
            customScriptText: "", customization: customization,
            windowsPasswordRequested: false, updatedAt: .now
        )
        #expect(saved.customization?.windowsDriverPayload == customization.windowsDriverPayload)
        customization.windowsDriverPayload = nil
        customization.driverSourceID = nil
        #expect(StudioProfileWorkflowPresentation.driverDeliveryBlockReason(
            image: image, sourceMode: .authenticatedSession, customization: customization
        ) == nil)
    }

    @Test("PC guidance reserves boot instructions for current Online evidence while retaining Stop")
    func pcBootGuidanceUsesCurrentServerStatus() {
        let now = Date(timeIntervalSince1970: 20_000)
        let image = makeImage()
        var profile = makeProfile(image: image)
        profile.isEnabled = true
        let service = StudioServiceStub()
        service.initialSnapshot.images = [image]
        service.initialSnapshot.profiles = [profile]
        let model = StudioAppModel(
            service: service,
            preferencesStore: VolatileStudioPreferencesStore(StudioPreferences()),
            interfaceDiscovery: { [.init(name: "en7", displayName: "Ethernet", address: "192.0.2.10")] },
            currentDate: { now },
            launchArguments: []
        )
        model.snapshot.staleAfter = 15
        let cases: [(StudioServerPhase, StudioObservationAvailability, TimeInterval, StudioShellStatus)] = [
            (.starting, .available, 0, .starting),
            (.stopping, .available, 0, .stopping),
            (.degraded, .available, 0, .attention),
            (.online, .stale, 0, .stale),
            (.online, .unavailable, 0, .disconnected),
            (.online, .available, 16, .stale),
            (.online, .available, 15, .online),
        ]
        for (phase, connection, age, expected) in cases {
            model.snapshot.phase = phase
            model.snapshot.connectionState = connection
            model.snapshot.generatedAt = now.addingTimeInterval(-age)
            let guidance = model.physicalPCBootPresentation(profileID: profile.id)
            #expect(guidance.action == .stopServer)
            #expect(guidance.title == (expected == .online ? "Server is running" : expected.title))
            #expect(guidance.detail.contains("IPv4 network boot") == (expected == .online))
        }
        #expect(service.startCalls == 0)
        #expect(service.startQualificationCaptureCalls == 0)
        #expect(service.stopCalls == 0)
    }

    private func makeImage() -> StudioBootImage {
        StudioBootImage(id: UUID(), name: "Windows 11 IoT", release: "26H2", family: .windows,
                        architecture: "x86_64", sizeBytes: 1_024, readiness: .ready, secureBoot: false,
                        supportedFirmware: [.uefiX64], checksum: String(repeating: "a", count: 64),
                        importedAt: .now, metadata: ["windows.build": "26300", "windows.bootBuild": "26300"])
    }

    private func makeProfile(image: StudioBootImage) -> StudioBootProfile {
        StudioBootProfile(id: UUID(), name: "Attended install", subtitle: "Windows", imageID: image.id,
                          isEnabled: false, isDefault: false, timeoutSeconds: 8, firmware: "UEFI x64",
                          allowedFirmware: [.uefiX64], windowsSMBMode: .authenticatedSession)
    }

    private func makeDriverCustomization(sourceID: UUID = UUID()) throws -> BootInstallCustomizationProfile {
        .init(driverSourceID: sourceID, windowsDriverPayload: .init(
            sourceID: sourceID,
            manifest: .init(kind: .metadata,
                            relativePath: try ManagedRelativePath("DriverPayloads/\(sourceID.uuidString)/manifest.json"),
                            byteCount: 128, sha256: String(repeating: "d", count: 64))
        ))
    }
}
