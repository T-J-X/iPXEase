import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Profile readiness state separation (SW01)", .serialized)
@MainActor
struct ProfileReadinessStateSeparationTests {

    // MARK: - Authority Review Model Projection

    @Test("live Ready image supersedes earlier draft warnings without altering saved metadata")
    func liveReadySupersedesEarlierWarnings() throws {
        let image = makeImage(readiness: .ready)
        let asset = BootAsset(
            kind: .metadata,
            relativePath: try ManagedRelativePath("Assets/old/settings.json"),
            byteCount: 12,
            sha256: String(repeating: "b", count: 64)
        )
        let historicalBlockers = [
            "This image was Action Required when the draft was created.",
            "Missing WinPE boot files at creation time.",
            "Driver package identity needs review."
        ]
        let customization = BootInstallCustomizationProfile(
            release: "Windows 11 26H2",
            assets: [asset],
            blockedReasons: historicalBlockers
        )

        let review = StudioProfileWorkflowPresentation.authorityReview(
            image: image,
            customization: customization
        )

        // 1. Current readiness is strictly Ready
        #expect(review.readiness == .ready)

        // 2. Current detail does NOT project stale Action Required warning
        #expect(!review.currentDetail.contains("Action Required"))
        #expect(!review.currentDetail.contains("Missing WinPE"))
        #expect(review.currentDetail.contains("The image is prepared"))

        // 3. Historical saved notes retain the original record untouched
        #expect(review.savedNotes == historicalBlockers)

        // Exercise the same Ready-image path as Save, including asset metadata.
        let saved = try StudioProfileDraftRules.profileForPersistence(
            BootProfile(name: "Saved draft", imageID: image.id, isEnabled: false, allowedFirmware: [.uefiX64]),
            image: image,
            argumentsText: "",
            customScriptDraftEnabled: false,
            customScriptText: "",
            customization: customization,
            assetPathsText: asset.relativePath.rawValue,
            windowsPasswordRequested: false,
            updatedAt: .now
        )
        #expect(saved.customization?.blockedReasons == historicalBlockers)
        #expect(saved.customization?.assets == [asset])
    }

    @Test("live image failure remains visibly projected regardless of saved draft notes")
    func liveImageFailureRemainsVisible() {
        var image = makeImage(readiness: .actionRequired)
        let failureNote = "Source ISO checksum validation failed (SHA-256 mismatch)."
        image.note = failureNote

        let historicalBlockers = ["Unrelated note from yesterday."]
        let customization = BootInstallCustomizationProfile(blockedReasons: historicalBlockers)

        let review = StudioProfileWorkflowPresentation.authorityReview(
            image: image,
            customization: customization
        )

        // Current failure is prominently reported
        #expect(review.readiness == .actionRequired)
        #expect(review.currentDetail.contains(failureNote) || review.currentDetail == image.readinessDetail)

        // Historical notes remain segregated in savedNotes
        #expect(review.savedNotes == historicalBlockers)
    }

    @Test("live importing state is accurately presented without blocker attribution")
    func liveImportingStateProjection() {
        let image = makeImage(readiness: .importing)
        let customization = BootInstallCustomizationProfile(
            blockedReasons: ["Old draft warning from previous build."]
        )

        let review = StudioProfileWorkflowPresentation.authorityReview(
            image: image,
            customization: customization
        )

        #expect(review.readiness == .importing)
        #expect(review.currentDetail == image.readinessDetail)
        #expect(review.savedNotes == ["Old draft warning from previous build."])
    }

    @Test("live unsupported state reflects unsupported media status")
    func liveUnsupportedStateProjection() {
        let image = makeImage(readiness: .unsupported)
        let review = StudioProfileWorkflowPresentation.authorityReview(
            image: image,
            customization: .init()
        )

        #expect(review.readiness == .unsupported)
        #expect(review.currentDetail == image.readinessDetail)
        #expect(review.savedNotes.isEmpty)
    }

    @Test("nil image accurately prompts operator to select an imported image")
    func nilImagePromptsSelection() {
        let review = StudioProfileWorkflowPresentation.authorityReview(
            image: nil,
            customization: .init(blockedReasons: ["Draft notes"])
        )

        #expect(review.readiness == nil)
        #expect(review.currentDetail.contains("Select an imported image"))
        #expect(review.savedNotes == ["Draft notes"])
    }

    // MARK: - Profile Draft Persistence & Validation Rules

    @Test("saving enabled profile requires live image to be Ready")
    func savingEnabledProfileRequiresReadyImage() throws {
        let unreadyImage = makeImage(readiness: .actionRequired)
        let profile = BootProfile(
            name: "Production Windows",
            imageID: unreadyImage.id,
            isEnabled: true,
            allowedFirmware: [.uefiX64]
        )

        #expect(throws: CatalogMetadataContractError.self) {
            try StudioProfileDraftRules.profileForPersistence(
                profile,
                image: unreadyImage,
                argumentsText: "",
                customScriptDraftEnabled: false,
                customScriptText: "",
                customization: .init(),
                windowsPasswordRequested: false,
                updatedAt: .now
            )
        }
    }

    @Test("saving disabled profile draft is admitted even when live image is unready")
    func savingDisabledDraftAdmittedOnUnreadyImage() throws {
        let unreadyImage = makeImage(readiness: .actionRequired)
        let draftProfile = BootProfile(
            name: "Draft Windows",
            imageID: unreadyImage.id,
            isEnabled: false,
            allowedFirmware: [.uefiX64]
        )

        let saved = try StudioProfileDraftRules.profileForPersistence(
            draftProfile,
            image: unreadyImage,
            argumentsText: "quiet\nconsole=tty0",
            customScriptDraftEnabled: false,
            customScriptText: "",
            customization: .init(),
            windowsPasswordRequested: false,
            updatedAt: .now
        )

        #expect(saved.name == "Draft Windows")
        #expect(!saved.isEnabled)
        #expect(saved.kernelArguments == ["quiet", "console=tty0"])
    }

    @Test("saving profile rejects missing image reference")
    func savingProfileRejectsMissingImage() {
        let profile = BootProfile(
            name: "Orphan Profile",
            imageID: UUID(),
            isEnabled: false,
            allowedFirmware: [.uefiX64]
        )

        #expect(throws: CatalogMetadataContractError.self) {
            try StudioProfileDraftRules.profileForPersistence(
                profile,
                image: nil,
                argumentsText: "",
                customScriptDraftEnabled: false,
                customScriptText: "",
                customization: .init(),
                windowsPasswordRequested: false,
                updatedAt: .now
            )
        }
    }

    @Test("saving profile requires at least one allowed firmware mode")
    func savingProfileRequiresAllowedFirmware() {
        let image = makeImage(readiness: .ready)
        let profile = BootProfile(
            name: "No Firmware Profile",
            imageID: image.id,
            isEnabled: false,
            allowedFirmware: []
        )

        #expect(throws: CatalogMetadataContractError.self) {
            try StudioProfileDraftRules.profileForPersistence(
                profile,
                image: image,
                argumentsText: "",
                customScriptDraftEnabled: false,
                customScriptText: "",
                customization: .init(),
                windowsPasswordRequested: false,
                updatedAt: .now
            )
        }
    }

    @Test("custom iPXE scripts can be saved only as disabled drafts")
    func customScriptOnlyAllowedInDisabledDraft() throws {
        let image = makeImage(readiness: .ready)
        let enabledProfile = BootProfile(
            name: "Script Profile",
            imageID: image.id,
            isEnabled: true,
            allowedFirmware: [.uefiX64]
        )

        #expect(throws: CatalogMetadataContractError.self) {
            try StudioProfileDraftRules.profileForPersistence(
                enabledProfile,
                image: image,
                argumentsText: "",
                customScriptDraftEnabled: true,
                customScriptText: "#!ipxe\nchain boot.ipxe",
                customization: .init(),
                windowsPasswordRequested: false,
                updatedAt: .now
            )
        }

        // When disabled, saving custom script succeeds
        let disabledProfile = BootProfile(
            name: "Script Profile",
            imageID: image.id,
            isEnabled: false,
            allowedFirmware: [.uefiX64]
        )
        let saved = try StudioProfileDraftRules.profileForPersistence(
            disabledProfile,
            image: image,
            argumentsText: "",
            customScriptDraftEnabled: true,
            customScriptText: "#!ipxe\nchain boot.ipxe",
            customization: .init(),
            windowsPasswordRequested: false,
            updatedAt: .now
        )
        #expect(saved.customScript == "#!ipxe\nchain boot.ipxe")
    }

    // MARK: - Helpers

    private func makeImage(readiness: StudioImageReadiness) -> StudioBootImage {
        StudioBootImage(
            id: UUID(),
            name: "Windows 11 IoT Enterprise",
            release: "26H2",
            family: .windows,
            architecture: "x86_64",
            sizeBytes: 5_368_709_120,
            readiness: readiness,
            secureBoot: true,
            supportedFirmware: [.uefiX64],
            checksum: String(repeating: "e", count: 64),
            importedAt: .now,
            metadata: [
                "windows.build": "26300",
                "windows.bootBuild": "26300"
            ]
        )
    }
}
