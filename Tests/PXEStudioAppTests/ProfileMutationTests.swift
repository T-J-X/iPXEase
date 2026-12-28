import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@MainActor
@Suite("Persistent boot profile controls")
struct ProfileMutationTests {
    @Test("save availability follows live preparation and order blockers without writing a draft",
          arguments: [StudioOperationKey.imagePreparation(UUID()), .profileOrder])
    func saveAvailabilityFollowsLiveBlocker(_ operationKey: StudioOperationKey) throws {
        let service = StudioServiceStub()
        var initial = StudioSnapshot.empty
        configureFreshProfileAuthority(&initial)
        service.initialSnapshot = initial
        service.supportsProfileEditing = true
        let model = authorizedProfileModel(service: service)
        let draft = BootProfile(name: "Unsaved disabled draft", imageID: UUID(), isEnabled: false)
        #expect(model.profileSaveControlAvailability(for: draft.id).isEnabled)

        let startedOperationID = model.operations.begin(operationKey, label: "Working")
        let operationID = try #require(startedOperationID)
        let availability = model.profileSaveControlAvailability(for: draft.id)
        #expect(!availability.isEnabled)
        let expectedReason = operationKey == .profileOrder
            ? "Wait for the client-menu order update to finish before saving."
            : "Wait for the current image preparation to finish."
        #expect(availability.disabledReason == expectedReason)

        var didSave: Bool?
        var failureMessage: String?
        model.saveProfileFromEditor(draft) { succeeded, blockingReason in
            didSave = succeeded
            failureMessage = StudioProfileEditorPersistencePresentation.failureMessage(
                blockingReason: blockingReason
            )
        }
        #expect(didSave == false)
        #expect(failureMessage == expectedReason)
        #expect(model.presentedError == nil)
        #expect(service.upsertProfileCalls.isEmpty)
        #expect(service.profileEnabledCalls.isEmpty)
        #expect(service.defaultProfileCalls.isEmpty)
        #expect(service.startCalls == 0)
        #expect(model.snapshot.profiles == initial.profiles)
        #expect(!draft.isEnabled)

        model.operations.finish(operationKey, id: operationID, outcome: .succeeded)
        #expect(model.profileSaveControlAvailability(for: draft.id).isEnabled)
        #expect(service.upsertProfileCalls.isEmpty, "Clearing a blocker must not automatically save or publish a draft")
        #expect(model.snapshot.profiles == initial.profiles)
    }

    @Test("save availability blocks only the profile currently being updated")
    func saveAvailabilityPreservesIndependentProfileEditing() throws {
        let service = StudioServiceStub()
        configureFreshProfileAuthority(&service.initialSnapshot)
        service.supportsProfileEditing = true
        let model = authorizedProfileModel(service: service)
        let profileID = UUID()
        let startedOperationID = model.operations.begin(.profile(profileID), label: "Updating")
        let operationID = try #require(startedOperationID)

        #expect(!model.profileSaveControlAvailability(for: profileID).isEnabled)
        #expect(model.profileSaveControlAvailability(for: UUID()).isEnabled)
        #expect(model.profilePersistenceControlAvailability.isEnabled)
        var didSave: Bool?
        var failureMessage: String?
        model.saveProfileFromEditor(BootProfile(id: profileID, name: "Busy draft", imageID: UUID(), isEnabled: false)) { succeeded, blockingReason in
            didSave = succeeded
            failureMessage = StudioProfileEditorPersistencePresentation.failureMessage(
                blockingReason: blockingReason
            )
        }
        #expect(didSave == false)
        #expect(failureMessage == "Wait for this boot profile's current update to finish before saving.")
        #expect(service.upsertProfileCalls.isEmpty)

        model.operations.finish(.profile(profileID), id: operationID, outcome: .succeeded)
        #expect(model.profileSaveControlAvailability(for: profileID).isEnabled)
        #expect(service.upsertProfileCalls.isEmpty)
    }

    @Test("a failed save does not mistake its own pending operation for a new blocker")
    func saveFailureKeepsAnHonestDraftMessage() async {
        let service = StudioServiceStub()
        configureFreshProfileAuthority(&service.initialSnapshot)
        service.supportsProfileEditing = true
        service.upsertProfileResults = [.failure(StudioProfileTestError.rejected)]
        let model = authorizedProfileModel(service: service)
        let draft = BootProfile(name: "Rejected disabled draft", imageID: UUID(), isEnabled: false)
        var callbackObservedActiveSave = false
        var failureMessage: String?

        model.saveProfileFromEditor(draft) { succeeded, blockingReason in
            #expect(!succeeded)
            callbackObservedActiveSave = model.isProfileOperationRunning(draft.id)
            failureMessage = StudioProfileEditorPersistencePresentation.failureMessage(
                blockingReason: blockingReason
            )
        }
        await waitForProfileCommand(model)

        #expect(callbackObservedActiveSave)
        #expect(failureMessage == "The profile could not be saved. Your draft remains open; try again.")
        #expect(model.presentedError?.contains("rejected") == true)
        #expect(model.profileSaveControlAvailability(for: draft.id).isEnabled)
        #expect(service.upsertProfileCalls == [draft])
        #expect(service.profileEnabledCalls.isEmpty)
        #expect(service.defaultProfileCalls.isEmpty)
        #expect(model.snapshot.profiles.isEmpty)
    }

    @Test("an admitted save reports a blocker that appears before its failed RPC completes")
    func saveFailureReadsCurrentBlockerAfterAdmission() async throws {
        let service = StudioServiceStub()
        configureFreshProfileAuthority(&service.initialSnapshot)
        service.supportsProfileEditing = true
        let model = authorizedProfileModel(service: service)
        let draft = BootProfile(name: "Interrupted disabled draft", imageID: UUID(), isEnabled: false)
        var pendingResponse: CheckedContinuation<StudioSnapshot, any Error>?
        service.upsertProfileHandler = { _ in
            try await withCheckedThrowingContinuation { continuation in
                pendingResponse = continuation
            }
        }
        defer { pendingResponse?.resume(throwing: StudioProfileTestError.rejected) }
        var didSave: Bool?
        var failureMessage: String?
        #expect(model.profileSaveControlAvailability(for: draft.id).isEnabled)

        model.saveProfileFromEditor(draft) { succeeded, blockingReason in
            didSave = succeeded
            failureMessage = StudioProfileEditorPersistencePresentation.failureMessage(
                blockingReason: blockingReason
            )
        }
        let requestDeadline = ContinuousClock.now.advanced(by: .seconds(2))
        while pendingResponse == nil, didSave == nil, ContinuousClock.now < requestDeadline {
            await Task.yield()
        }
        let response = try #require(pendingResponse)
        #expect(service.upsertProfileCalls == [draft])
        #expect(model.isProfileOperationRunning(draft.id))
        let preparationKey = StudioOperationKey.imagePreparation(UUID())
        let startedPreparationID = model.operations.begin(preparationKey, label: "Preparing image")
        let preparationID = try #require(startedPreparationID)
        defer { model.operations.finish(preparationKey, id: preparationID, outcome: .succeeded) }
        pendingResponse = nil
        response.resume(throwing: StudioProfileTestError.rejected)
        for _ in 0..<1_000 where model.isProfileOperationRunning(draft.id) {
            await Task.yield()
        }

        #expect(didSave == false)
        #expect(failureMessage == "Wait for the current image preparation to finish.")
        #expect(model.snapshot.profiles.isEmpty)
        #expect(service.profileEnabledCalls.isEmpty)
        #expect(service.defaultProfileCalls.isEmpty)
        #expect(service.startCalls == 0)
        #expect(!model.profileSaveControlAvailability(for: draft.id).isEnabled)
        model.operations.finish(preparationKey, id: preparationID, outcome: .succeeded)
        #expect(model.profileSaveControlAvailability(for: draft.id).isEnabled)
        #expect(service.upsertProfileCalls == [draft], "Recovery must not automatically retry a save")
    }

    @Test("bounded catalog pages are collected without hiding later profiles")
    func paginatedProfilesAreCollected() async throws {
        let imageID = UUID()
        let profiles = (0..<9).map { index in
            BootProfile(name: "Profile \(index)", imageID: imageID)
        }
        let service = ProductionStudioService()
        var requestedOffsets: [Int] = []

        let collected = try await service.collectCatalogProfiles { request in
            let offset = request.cursor?.offset ?? 0
            requestedOffsets.append(offset)
            let values = Array(profiles.dropFirst(offset).prefix(request.limit))
            let nextOffset = offset + values.count
            return CatalogMetadataPage(
                revision: 7,
                values: .profiles(values),
                nextCursor: nextOffset < profiles.count ? CatalogMetadataCursor(
                    kind: .profiles,
                    revision: 7,
                    offset: nextOffset
                ) : nil
            )
        }

        #expect(collected == profiles)
        #expect(requestedOffsets == [0, 4, 8])
    }

    @Test("enabled and default controls replace app state with the daemon response")
    func profileControlsUseAuthoritativeResponse() async throws {
        let profileID = UUID(uuidString: "C3CF52CD-DAA0-4EDC-A40A-9B0B916670EF")!
        let imageID = UUID(uuidString: "6B132F3B-420C-443C-8B2B-32E6B858E75B")!
        var initial = StudioSnapshot.empty
        configureFreshProfileAuthority(&initial)
        initial.profiles = [StudioBootProfile(
            id: profileID,
            name: "Ubuntu",
            subtitle: "Ubuntu 24.04",
            imageID: imageID,
            isEnabled: true,
            isDefault: true,
            timeoutSeconds: 8,
            firmware: "uefiX64"
        )]
        var disabled = initial
        disabled.profiles[0].isEnabled = false
        disabled.profiles[0].isDefault = false
        disabled.revision = 2
        var madeDefault = initial
        madeDefault.revision = 3

        let service = StudioServiceStub()
        service.initialSnapshot = initial
        service.supportsProfileEditing = true
        service.profileEnabledResults = [.success(disabled)]
        service.defaultProfileResults = [.success(madeDefault)]
        let model = authorizedProfileModel(service: service)

        model.setProfileEnabled(profileID, enabled: false)
        await waitForProfileCommand(model)
        #expect(service.profileEnabledCalls.count == 1)
        #expect(service.profileEnabledCalls[0].0 == profileID)
        #expect(service.profileEnabledCalls[0].1 == false)
        #expect(model.snapshot.profiles == disabled.profiles)
        #expect(model.snapshot.revision == disabled.revision)

        model.makeDefaultProfile(profileID)
        await waitForProfileCommand(model)
        #expect(service.defaultProfileCalls == [profileID])
        #expect(model.snapshot.profiles == madeDefault.profiles)
        #expect(model.snapshot.revision == madeDefault.revision)
    }

    @Test("failed profile writes retain prior app state and surface the error")
    func profileFailureDoesNotBecomeLocalState() async {
        let profileID = UUID()
        var initial = StudioSnapshot.empty
        configureFreshProfileAuthority(&initial)
        initial.profiles = [StudioBootProfile(
            id: profileID,
            name: "Debian",
            subtitle: "Debian 13",
            imageID: UUID(),
            isEnabled: true,
            isDefault: false,
            timeoutSeconds: 8,
            firmware: "legacyBIOS"
        )]
        let service = StudioServiceStub()
        service.initialSnapshot = initial
        service.supportsProfileEditing = true
        service.profileEnabledResults = [.failure(StudioProfileTestError.rejected)]
        let model = authorizedProfileModel(service: service)

        model.setProfileEnabled(profileID, enabled: false)
        await waitForProfileCommand(model)
        #expect(model.snapshot.profiles == initial.profiles)
        #expect(model.snapshot.revision == initial.revision)
        #expect(model.presentedError?.contains("rejected") == true)
    }

    enum ProfileChange: CaseIterable, Sendable { case renamed, madeDefault, replaced, removed }

    @Test("a profile changed during delete confirmation must be reviewed again", arguments: ProfileChange.allCases)
    func staleDeletion(_ change: ProfileChange) async {
        let reviewed = deletionTarget("Reviewed")
        var current = reviewed
        switch change {
        case .renamed:
            current.name = "Renamed"
            current.revision += 1
        case .madeDefault:
            current.isEnabled = true
            current.isDefault = true
            current.revision += 1
        case .replaced:
            current.imageID = UUID()
            current.createdAt = reviewed.createdAt.addingTimeInterval(1)
        case .removed:
            break
        }
        let service = StudioServiceStub()
        configureFreshProfileAuthority(&service.initialSnapshot)
        service.initialSnapshot.profiles = change == .removed ? [] : [current]
        service.supportsProfileEditing = true
        let model = authorizedProfileModel(service: service)
        model.deleteProfile(reviewed)
        await waitForProfileCommand(model)
        #expect(service.removeProfileCalls.isEmpty)
        #expect(model.presentedError?.contains("Review") == true)
        #expect(model.snapshot.profiles == service.initialSnapshot.profiles)
    }

    @Test("an unconfirmed deletion cannot report success", arguments: [false, true])
    func unconfirmedDeletion(olderReply: Bool) async {
        let reviewed = deletionTarget("Reviewed")
        let service = StudioServiceStub()
        configureFreshProfileAuthority(&service.initialSnapshot)
        service.initialSnapshot.profiles = [reviewed]
        service.initialSnapshot.revision = 5
        service.supportsProfileEditing = true
        var reply = service.initialSnapshot
        reply.revision = olderReply ? 4 : 6
        if olderReply { reply.profiles = [] }
        service.removeProfileResults = [.success(reply)]
        let model = authorizedProfileModel(service: service)
        model.deleteProfile(reviewed)
        await waitForProfileCommand(model)
        #expect(service.removeProfileCalls == [.init(id: reviewed.id, expectedRevision: reviewed.revision)])
        #expect(model.snapshot.profiles == [reviewed])
        #expect(model.presentedError?.contains("confirm") == true)
        #expect(model.operations.history.first?.outcome == .failed(model.presentedError ?? ""))
    }

    @Test("deleting a saved profile preserves other selection and independently published entries")
    func confirmedDeletionKeepsPublishedMenuSeparate() async {
        let first = deletionTarget("First")
        let selected = deletionTarget("Selected")
        let reviewed = deletionTarget("Reviewed")
        let service = StudioServiceStub()
        configureFreshProfileAuthority(&service.initialSnapshot)
        service.initialSnapshot.profiles = [first, selected, reviewed]
        service.supportsProfileEditing = true
        var reply = service.initialSnapshot
        reply.revision += 1
        reply.profiles.removeLast()
        reply.activeBootMenu = .init(
            state: .active, generationID: UUID(),
            entries: [.init(id: "old", profileID: reviewed.id, imageID: reviewed.imageID,
                            title: reviewed.name, allowedFirmware: [.uefiX64], scriptPath: "boot/old.ipxe")],
            desiredMatchesActive: false
        )
        service.removeProfileResults = [.success(reply)]
        let model = authorizedProfileModel(service: service)
        model.selectedProfileID = selected.id
        model.deleteProfile(reviewed)
        await waitForProfileCommand(model)
        #expect(model.operations.history.first?.outcome == .succeeded)
        #expect(model.selectedProfileID == selected.id)
        #expect(model.snapshot.profiles == [first, selected])
        #expect(model.snapshot.activeBootMenu?.entries.first?.profileID == reviewed.id)
        #expect(model.snapshot.activeBootMenu?.desiredMatchesActive == false)
    }

    private func deletionTarget(_ name: String) -> StudioBootProfile {
        StudioBootProfile(id: UUID(), name: name, subtitle: "Test", imageID: UUID(),
                          isEnabled: false, isDefault: false, timeoutSeconds: 8, firmware: "UEFI x64")
    }

    @Test("profile CRUD and reorder use revision-bound daemon mutations")
    func profileCRUDAndOrderingUseDaemon() async throws {
        let imageID = UUID()
        let firstID = UUID()
        let secondID = UUID()
        var initial = StudioSnapshot.empty
        configureFreshProfileAuthority(&initial)
        initial.profiles = [
            StudioBootProfile(
                id: firstID,
                name: "First",
                subtitle: "Ubuntu",
                imageID: imageID,
                isEnabled: true,
                isDefault: true,
                timeoutSeconds: 8,
                firmware: "uefiX64",
                revision: 3
            ),
            StudioBootProfile(
                id: secondID,
                name: "Second",
                subtitle: "Ubuntu recovery",
                imageID: imageID,
                isEnabled: true,
                isDefault: false,
                timeoutSeconds: 5,
                firmware: "legacyBIOS",
                sortOrder: 1,
                revision: 7
            ),
        ]
        var reordered = initial
        reordered.profiles.reverse()
        var saved = initial
        saved.profiles[0].name = "Renamed"
        var deleted = initial
        deleted.profiles.removeLast()

        let service = StudioServiceStub()
        service.initialSnapshot = initial
        service.supportsProfileEditing = true
        service.reorderProfileResults = [.success(reordered)]
        service.upsertProfileResults = [.success(saved)]
        service.removeProfileResults = [.success(deleted)]
        let model = authorizedProfileModel(service: service)

        model.moveProfile(firstID, direction: 1)
        await waitForProfileCommand(model)
        #expect(service.reorderProfileCalls.count == 1)
        #expect(service.reorderProfileCalls[0].entries.map(\.id) == [secondID, firstID])
        #expect(service.reorderProfileCalls[0].entries.map(\.expectedRevision) == [7, 3])
        #expect(model.snapshot.profiles == reordered.profiles)

        let core = BootProfile(
            id: firstID,
            name: "Renamed",
            imageID: imageID,
            revision: 3
        )
        model.saveProfile(core)
        await waitForProfileCommand(model)
        #expect(service.upsertProfileCalls == [core])
        #expect(model.snapshot.profiles == saved.profiles)

        model.deleteProfile(initial.profiles[1])
        await waitForProfileCommand(model)
        #expect(service.removeProfileCalls == [.init(id: secondID, expectedRevision: 7)])
        #expect(model.snapshot.profiles == deleted.profiles)
    }

    @Test("image changes clear stale automation bindings and unavailable drafts remain explicit")
    func automationEditorPolicy() throws {
        let firstImageID = UUID(uuidString: "7c000000-0000-0000-0000-000000000001")!
        let secondImage = StudioBootImage(
            id: UUID(uuidString: "7c000000-0000-0000-0000-000000000002")!,
            name: "Ubuntu replacement",
            release: "24.04.4",
            family: .ubuntu,
            architecture: "x86-64",
            sizeBytes: 4_294_967_296,
            readiness: .ready,
            secureBoot: false,
            supportedFirmware: [.uefiX64],
            kernelArguments: ["ip=dhcp", "boot=casper"],
            checksum: String(repeating: "a", count: 64),
            importedAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
        let reference = AutomatedInstallConfigurationReference(
            adapter: .ubuntuAutoinstall,
            recipePack: .init(
                packID: "org.example.ubuntu",
                version: SemanticVersion("1.0.0")!
            ),
            recipePackManifestSHA256: String(repeating: "b", count: 64),
            bundleAsset: .init(
                relativePath: try ManagedRelativePath("automation/ubuntu.pxebundle"),
                byteCount: 4_096,
                sha256: String(repeating: "c", count: 64)
            )
        )
        var profile = BootProfile(
            name: "Automated draft",
            imageID: firstImageID,
            isEnabled: false,
            isDefault: false,
            installMode: .automated,
            automatedInstall: reference
        )

        StudioProfileEditorPolicy.applyImageSelection(secondImage, to: &profile)

        #expect(profile.imageID == secondImage.id)
        #expect(profile.allowedFirmware == secondImage.supportedFirmware)
        #expect(profile.kernelArguments == secondImage.kernelArguments)
        #expect(profile.installMode == .manual)
        #expect(profile.automatedInstall == nil)
        #expect(profile.customization?.family == .ubuntu)
        #expect(profile.customization?.release == secondImage.release)
        #expect(profile.customization?.architecture == .x86_64)
        #expect(profile.customization?.blockedReasons.isEmpty == true)

        let studioDraft = StudioBootProfile(
            id: profile.id,
            name: profile.name,
            subtitle: "Ubuntu",
            imageID: firstImageID,
            isEnabled: false,
            isDefault: false,
            timeoutSeconds: 8,
            firmware: "uefiX64",
            installMode: .automated,
            automatedInstall: reference
        )
        #expect(StudioProfileEditorPolicy.automationUnavailableReason(for: studioDraft) == nil)
        var manual = studioDraft
        manual.installMode = .manual
        manual.automatedInstall = nil
        #expect(StudioProfileEditorPolicy.automationUnavailableReason(for: manual) == nil)
    }

    @Test("Gemma pre-fills a reviewed recipe recommendation while signed import remains the unlock")
    func gemmaAutomationRecommendationDoesNotQualifyTheImage() throws {
        var image = StudioBootImage(
            id: UUID(uuidString: "7c000000-0000-0000-0000-000000000008")!,
            name: "Ubuntu candidate",
            release: "24.04.4",
            family: .ubuntu,
            architecture: "x86-64",
            sizeBytes: 4_294_967_296,
            readiness: .actionRequired,
            secureBoot: false,
            supportedFirmware: [.uefiX64],
            kernelArguments: ["ip=dhcp", "boot=casper"],
            checksum: String(repeating: "8", count: 64),
            importedAt: Date(timeIntervalSince1970: 1_800_000_008),
            assessment: GemmaAssessmentSummary(
                suggestedProfile: "ubuntu-casper",
                suggestedRecipeID: "org.pxestudio.ubuntu.lts",
                bootFramework: .casper,
                deploymentStyle: .serverInstaller,
                confidence: 0.96,
                requiresUserReview: false,
                modelIdentity: "0123456789abcdef"
            )
        )

        let advisory = StudioProfileEditorPolicy.automatedInstallRecommendation(for: image)
        #expect(advisory?.recipeID == "org.pxestudio.ubuntu.lts")
        #expect(advisory?.suggestedProfile == "ubuntu-casper")
        #expect(advisory?.modelIdentity == "0123456789abcdef")
        #expect(advisory?.isExactSignedMatch == false)
        #expect(StudioProfileEditorPolicy.automatedInstallReference(for: image) == nil)

        image.readiness = .ready
        #expect(StudioProfileEditorPolicy.automatedInstallReference(for: image) == nil)
        #expect(
            StudioProfileEditorPolicy.automatedInstallRecommendation(for: image)?
                .isExactSignedMatch == false
        )

        image.recipeID = "org.pxestudio.ubuntu.lts"
        let exactReference = StudioProfileEditorPolicy.automatedInstallReference(for: image)
        let expectedReference = try RecipePackManifest.builtInUbuntuAutomatedInstallReference()
        #expect(exactReference == expectedReference)
        #expect(
            StudioProfileEditorPolicy.automatedInstallRecommendation(for: image)?
                .isExactSignedMatch == true
        )

        image.family = .fedora
        #expect(StudioProfileEditorPolicy.automatedInstallReference(for: image) == nil)
        #expect(StudioProfileEditorPolicy.automatedInstallRecommendation(for: image) == nil)
    }

    @Test("action-required images create editable disabled boot drafts")
    func actionRequiredImageCreatesDisabledDraft() {
        let image = StudioBootImage(
            id: UUID(uuidString: "7c000000-0000-0000-0000-000000000003")!,
            name: "CachyOS review image",
            release: "rolling",
            family: .arch,
            architecture: "x86-64",
            sizeBytes: 2_048,
            readiness: .actionRequired,
            secureBoot: false,
            supportedFirmware: [.legacyBIOS, .uefiX64],
            kernelArguments: ["archisobasedir=arch", "ip=dhcp"],
            checksum: String(repeating: "d", count: 64),
            importedAt: Date(timeIntervalSince1970: 1_800_000_003),
            note: "Detection-only derivative"
        )

        let draft = StudioProfileEditorPolicy.draft(for: image, sortOrder: 4)

        #expect(draft.imageID == image.id)
        #expect(draft.isEnabled == false)
        #expect(draft.isDefault == false)
        #expect(draft.sortOrder == 4)
        #expect(draft.allowedFirmware == image.supportedFirmware)
        #expect(draft.kernelArguments == image.kernelArguments)
        #expect(draft.customization?.family == .archLinux)
        #expect(draft.customization?.sourceMode == .managedCopy)
        #expect(draft.customization?.blockedReasons == ["Detection-only derivative"])
        #expect(draft.customization?.warnings.contains("Draft values are not support evidence and cannot unlock publication.") == true)
    }

    @Test("new profile drafts default to client-decides hardware routing")
    func profileDraftDefaultsToClientDecides() {
        let image = StudioBootImage(
            id: UUID(),
            name: "Linux installer",
            release: "24.04",
            family: .ubuntu,
            architecture: "x86_64",
            sizeBytes: 1,
            readiness: .ready,
            secureBoot: false,
            firmwareModes: ["BIOS + UEFI"],
            supportedFirmware: [.legacyBIOS, .uefiX64],
            checksum: String(repeating: "a", count: 64),
            importedAt: Date(),
            sourceFilename: "ubuntu.iso"
        )

        let draft = StudioProfileEditorPolicy.draft(for: image, sortOrder: 0)

        #expect(draft.customization?.hardwareTarget == .clientDecides)
    }

    @Test("profile drafts fall back to the on-device assessment suggestions")
    func draftFallsBackToAssessmentSuggestions() {
        let image = StudioBootImage(
            id: UUID(uuidString: "7c000000-0000-0000-0000-000000000006")!,
            name: "CachyOS suggested image",
            release: "rolling",
            family: .custom,
            architecture: "unknown",
            sizeBytes: 4_096,
            readiness: .actionRequired,
            secureBoot: false,
            supportedFirmware: [],
            kernelArguments: [],
            checksum: String(repeating: "f", count: 64),
            importedAt: Date(timeIntervalSince1970: 1_800_000_006),
            assessment: GemmaAssessmentSummary(
                suggestedFamily: .archLinux,
                suggestedArchitecture: .x86_64,
                suggestedFirmwareModes: [.uefiX64, .legacyBIOS],
                suggestedKernelArguments: ["archisobasedir=arch", "ip=dhcp"],
                suggestedEdition: "rolling",
                bootFramework: .systemdBoot,
                deploymentStyle: .live,
                confidence: 0.92,
                requiresUserReview: false,
                filledFields: ["family", "architecture", "kernelArguments", "observedFirmware"],
                modelIdentity: "gemma-2b"
            )
        )

        let draft = StudioProfileEditorPolicy.draft(for: image, sortOrder: 6)
        let firmwareIntent = draft.customization?.firmwareIntent

        #expect(draft.allowedFirmware == [.uefiX64, .legacyBIOS])
        #expect(draft.kernelArguments == ["archisobasedir=arch", "ip=dhcp"])
        #expect(draft.customization?.family == PXECore.OperatingSystemFamily.archLinux)
        #expect(draft.customization?.architecture == PXECore.MachineArchitecture.x86_64)
        #expect(draft.customization?.edition == "rolling")
        #expect(firmwareIntent == [PXECore.FirmwareMode.uefiX64, PXECore.FirmwareMode.legacyBIOS])
    }

    @Test("deterministic draft values win over the assessment suggestions")
    func deterministicDraftValuesWinOverAssessment() {
        let image = StudioBootImage(
            id: UUID(uuidString: "7c000000-0000-0000-0000-000000000007")!,
            name: "Ubuntu review image",
            release: "24.04",
            family: .ubuntu,
            architecture: "x86_64",
            sizeBytes: 4_096,
            readiness: .actionRequired,
            secureBoot: false,
            supportedFirmware: [.uefiX64],
            kernelArguments: ["autoinstall"],
            checksum: String(repeating: "0", count: 64),
            importedAt: Date(timeIntervalSince1970: 1_800_000_007),
            assessment: GemmaAssessmentSummary(
                suggestedFamily: .fedora,
                suggestedArchitecture: .arm64,
                suggestedFirmwareModes: [.legacyBIOS],
                suggestedKernelArguments: ["nomodeset"],
                suggestedEdition: "Server",
                bootFramework: .casper,
                deploymentStyle: .serverInstaller,
                confidence: 0.9,
                requiresUserReview: true,
                filledFields: ["family", "architecture", "kernelArguments", "observedFirmware"],
                modelIdentity: "gemma-2b"
            )
        )

        let draft = StudioProfileEditorPolicy.draft(for: image, sortOrder: 7)

        // The deterministic tier is authoritative for everything it resolved;
        // the assessment fills only the gaps (edition has no deterministic
        // value on this record, so the suggestion carries it).
        #expect(draft.allowedFirmware == [.uefiX64])
        #expect(draft.kernelArguments == ["autoinstall"])
        #expect(draft.customization?.family == PXECore.OperatingSystemFamily.ubuntu)
        #expect(draft.customization?.architecture == PXECore.MachineArchitecture.x86_64)
        #expect(draft.customization?.edition == "Server")
    }

    @Test("Action Required drafts can record firmware intent without enabling publication")
    func actionRequiredFirmwareDraftPolicy() {
        let image = StudioBootImage(
            id: UUID(uuidString: "7c000000-0000-0000-0000-000000000004")!,
            name: "Windows review image",
            release: "11",
            family: .windows,
            architecture: "x86-64",
            sizeBytes: 4_096,
            readiness: .actionRequired,
            secureBoot: false,
            supportedFirmware: [],
            kernelArguments: [],
            checksum: String(repeating: "e", count: 64),
            importedAt: Date(timeIntervalSince1970: 1_800_000_004)
        )

        for mode in PXECore.FirmwareMode.allCases {
            #expect(StudioProfileEditorPolicy.isFirmwareModeSelectable(
                mode,
                image: image,
                profileEnabled: false
            ))
            #expect(!StudioProfileEditorPolicy.isFirmwareModeSelectable(
                mode,
                image: image,
                profileEnabled: true
            ))
        }

        #expect(StudioProfileEditorPolicy.automatedInstallReference(for: image) != nil)
        #expect(!StudioProfileEditorPolicy.automatedInstallManifestOptions(for: image).isEmpty)
    }

    @Test("explicit Windows lab configuration stays bounded and round-trips in attended profiles")
    func windowsEditorDefaultsAreExplicitAndPersistent() throws {
        let configuration = StudioProfileEditorPolicy.windowsLabUnattendConfiguration(
            imageName: "Windows 11 Enterprise"
        )

        #expect(configuration.imageName == "Windows 11 Enterprise")
        #expect(configuration.productKey == nil)
        #expect(configuration.localAccountUsername == "Admin")
        #expect(configuration.localAccountFullName == "Administrator")
        #expect(configuration.localAccountPassword.isEmpty)
        #expect(configuration.hideEULAPage)
        #expect(configuration.hideLocalAccountScreen)
        #expect(configuration.hideOnlineAccountScreens)
        #expect(configuration.hideWirelessSetupInOOBE)
        #expect(configuration.protectYourPC == 3)
        #expect(!configuration.autoLogon)

        let overrides = try #require(configuration.compatibilityOverrides)
        #expect(overrides.bypassTPMCheck)
        #expect(overrides.bypassSecureBootCheck)
        #expect(overrides.bypassRAMCheck)
        #expect(overrides.bypassStorageCheck)
        #expect(overrides.bypassCPUCheck)
        #expect(overrides.preventDeviceEncryption)
        #expect(configuration.firstLogonCommands == [
            "cmd /c echo PXE_LAB_UNATTENDED_COMPLETE > C:\\pxease-lab-installed.txt",
        ])

        let profile = BootProfile(
            name: "Attended Windows",
            imageID: UUID(),
            isEnabled: false,
            isDefault: false,
            installMode: .manual,
            unattendedPayload: .windowsUnattend(configuration)
        )
        let encoded = try JSONEncoder().encode(profile)
        let decoded = try JSONDecoder().decode(BootProfile.self, from: encoded)

        #expect(decoded.installMode == .manual)
        #expect(decoded.automatedInstall == nil)
        #expect(decoded.unattendedPayload == .windowsUnattend(configuration))
    }

    @Test("attended and unattended mode changes preserve reviewed Windows Setup options")
    func windowsModeChangesPreserveReviewedSetup() throws {
        let reference = try RecipePackManifest.builtInWindowsUnattendedQualificationReference()
        var configuration = StudioProfileEditorPolicy.windowsLabUnattendConfiguration(
            imageName: "Windows 11 Enterprise"
        )
        configuration.hideEULAPage = false
        configuration.hideWirelessSetupInOOBE = false
        configuration.autoLogon = true
        configuration.compatibilityOverrides?.bypassTPMCheck = false

        var profile = BootProfile(
            name: "Reviewed Windows",
            imageID: UUID(),
            isEnabled: true,
            isDefault: true,
            installMode: .automated,
            automatedInstall: reference,
            unattendedPayload: .windowsUnattend(configuration)
        )

        #expect(StudioProfileEditorPolicy.applyInstallationMode(
            .manual,
            to: &profile,
            imageFamily: .windows,
            imageName: configuration.imageName,
            automatedReference: reference
        ))
        #expect(profile.installMode == .manual)
        #expect(profile.automatedInstall == nil)
        #expect(profile.unattendedPayload == .windowsUnattend(configuration))

        #expect(StudioProfileEditorPolicy.applyInstallationMode(
            .automated,
            to: &profile,
            imageFamily: .windows,
            imageName: configuration.imageName,
            automatedReference: reference
        ))
        #expect(profile.installMode == .automated)
        #expect(profile.automatedInstall == reference)
        #expect(!profile.isEnabled)
        #expect(!profile.isDefault)
        #expect(profile.unattendedPayload == .windowsUnattend(configuration))

        let unchanged = profile
        #expect(!StudioProfileEditorPolicy.applyInstallationMode(
            .automated,
            to: &profile,
            imageFamily: .windows,
            imageName: configuration.imageName,
            automatedReference: nil
        ))
        #expect(profile == unchanged)
    }

    @Test("next client menu excludes backend-ready unqualified profiles across every family")
    func clientMenuEligibilityProjection() {
        let windowsID = UUID(uuidString: "8A000000-0000-0000-0000-000000000001")!
        let ubuntuID = UUID(uuidString: "8A000000-0000-0000-0000-000000000002")!
        let eligibleID = UUID(uuidString: "8A000000-0000-0000-0000-000000000005")!
        let windowsProfile = StudioBootProfile(
            id: UUID(uuidString: "8A000000-0000-0000-0000-000000000003")!,
            name: "Windows candidate",
            subtitle: "Windows 11 LTSC",
            imageID: windowsID,
            isEnabled: true,
            isDefault: true,
            timeoutSeconds: 15,
            firmware: "uefiX64",
            sortOrder: 0,
            allowedFirmware: [.uefiX64]
        )
        let ubuntuProfile = StudioBootProfile(
            id: UUID(uuidString: "8A000000-0000-0000-0000-000000000004")!,
            name: "Ubuntu installer",
            subtitle: "Ubuntu 24.04.4",
            imageID: ubuntuID,
            isEnabled: true,
            isDefault: false,
            timeoutSeconds: 9,
            firmware: "legacyBIOS + uefiX64",
            sortOrder: 1,
            allowedFirmware: [.legacyBIOS, .uefiX64]
        )
        let eligibleProfile = StudioBootProfile(
            id: UUID(uuidString: "8A000000-0000-0000-0000-000000000006")!,
            name: "Qualified expert image",
            subtitle: "Reviewed custom path",
            imageID: eligibleID,
            isEnabled: true,
            isDefault: false,
            timeoutSeconds: 7,
            firmware: "uefiX64",
            sortOrder: 2,
            allowedFirmware: [.uefiX64]
        )
        let images = [
            StudioBootImage(
                id: windowsID,
                name: "Windows 11 LTSC",
                release: "26100.1742",
                family: .windows,
                architecture: "x86-64",
                sizeBytes: 5_144_817_664,
                readiness: .ready,
                secureBoot: false,
                supportedFirmware: [.uefiX64],
                checksum: String(repeating: "a", count: 64),
                importedAt: Date(timeIntervalSince1970: 1_800_000_000)
            ),
            StudioBootImage(
                id: ubuntuID,
                name: "Ubuntu 24.04.4",
                release: "24.04.4",
                family: .ubuntu,
                architecture: "x86-64",
                sizeBytes: 4_294_967_296,
                readiness: .ready,
                secureBoot: false,
                supportedFirmware: [.legacyBIOS, .uefiX64],
                checksum: String(repeating: "b", count: 64),
                importedAt: Date(timeIntervalSince1970: 1_800_000_001)
            ),
            StudioBootImage(
                id: eligibleID,
                name: "Qualified expert image",
                release: "Reviewed",
                family: .custom,
                architecture: "x86-64",
                sizeBytes: 1_048_576,
                readiness: .ready,
                secureBoot: false,
                supportedFirmware: [.uefiX64],
                checksum: String(repeating: "c", count: 64),
                importedAt: Date(timeIntervalSince1970: 1_800_000_002)
            ),
        ]

        let projection = StudioBootMenuPresentation.projection(
            profiles: [eligibleProfile, ubuntuProfile, windowsProfile],
            images: images
        )
        let entries = projection.entries

        #expect(entries.isEmpty)
        #expect(projection.effectiveDefaultProfileID == nil)
        #expect(images.first?.readiness == .ready)
        #expect(StudioBootMenuPresentation.publicationUnavailableReason(
            for: windowsProfile,
            images: images
        )?.contains("Q2") == true)
        #expect(StudioBootMenuPresentation.publicationUnavailableReason(
            for: ubuntuProfile,
            images: images
        )?.contains("Q0/Q1") == true)
        #expect(StudioBootMenuPresentation.publicationUnavailableReason(
            for: eligibleProfile,
            images: images
        )?.contains("qualification") == true)
    }

    @Test("ready profile settings can be configured while client publication is independently gated")
    func configurationAndPublicationRemainIndependent() {
        for family in [StudioImageFamily.ubuntu, .windows, .custom] {
            let image = StudioBootImage(
                id: UUID(), name: "Verified media", release: "1", family: family,
                architecture: "x86-64", sizeBytes: 1_048_576,
                readiness: .ready, secureBoot: false, supportedFirmware: [.uefiX64],
                checksum: String(repeating: "a", count: 64), importedAt: .now
            )
            let profile = StudioBootProfile(
                id: UUID(), name: "Saved preference", subtitle: "Manual installation",
                imageID: image.id, isEnabled: false, isDefault: false,
                timeoutSeconds: 8, firmware: "UEFI", allowedFirmware: [.uefiX64]
            )

            #expect(StudioBootMenuPresentation.configurationUnavailableReason(
                for: profile, images: [image]
            ) == nil)
            #expect(StudioBootMenuPresentation.publicationUnavailableReason(
                for: profile, images: [image]
            ) != nil)
            let configuredProjection = StudioBootMenuPresentation.projection(profiles: [profile], images: [image])
            #expect(configuredProjection.configurationUnavailableReason(for: profile.id) == nil)
            #expect(configuredProjection.unavailableReason(for: profile.id) != nil)

            var unreadyImage = image
            unreadyImage.readiness = .actionRequired
            #expect(StudioBootMenuPresentation.configurationUnavailableReason(
                for: profile, images: [unreadyImage]
            ) != nil)
            let unreadyProjection = StudioBootMenuPresentation.projection(profiles: [profile], images: [unreadyImage])
            #expect(unreadyProjection.configurationUnavailableReason(for: profile.id) != nil)
            #expect(unreadyProjection.unavailableReason(for: profile.id)
                == unreadyProjection.configurationUnavailableReason(for: profile.id))

            var incompatibleProfile = profile
            incompatibleProfile.allowedFirmware = [.legacyBIOS]
            #expect(StudioBootMenuPresentation.configurationUnavailableReason(
                for: incompatibleProfile, images: [image]
            ) != nil)

            var customScriptProfile = profile
            customScriptProfile.customScript = "#!ipxe\nexit"
            #expect(StudioBootMenuPresentation.configurationUnavailableReason(
                for: customScriptProfile, images: [image]
            ) != nil)

            var guestProfile = profile
            guestProfile.windowsSMBMode = .guestLabNonQualifying
            #expect(StudioBootMenuPresentation.configurationUnavailableReason(
                for: guestProfile, images: [image]
            ) != nil)

            var missingAutomationProfile = profile
            missingAutomationProfile.installMode = .automated
            #expect(StudioBootMenuPresentation.configurationUnavailableReason(
                for: missingAutomationProfile, images: [image]
            ) != nil)

            for blockedProfile in [incompatibleProfile, customScriptProfile, guestProfile, missingAutomationProfile] {
                let blockedProjection = StudioBootMenuPresentation.projection(profiles: [blockedProfile], images: [image])
                #expect(blockedProjection.configurationUnavailableReason(for: blockedProfile.id)
                    == StudioBootMenuPresentation.configurationUnavailableReason(for: blockedProfile, images: [image]))
                #expect(blockedProjection.unavailableReason(for: blockedProfile.id)
                    == blockedProjection.configurationUnavailableReason(for: blockedProfile.id))
            }
        }
    }

    @Test("next client menu keeps BIOS and UEFI defaults independent")
    func clientMenuFirmwareBranches() {
        let biosID = UUID(uuidString: "8A000000-0000-0000-0000-000000000010")!
        let uefiID = UUID(uuidString: "8A000000-0000-0000-0000-000000000011")!
        let sharedID = UUID(uuidString: "8A000000-0000-0000-0000-000000000012")!
        let bios = StudioBootProfile(
            id: biosID,
            name: "Legacy recovery",
            subtitle: "BIOS",
            imageID: UUID(),
            isEnabled: true,
            isDefault: true,
            timeoutSeconds: 8,
            firmware: "legacyBIOS",
            allowedFirmware: [.legacyBIOS]
        )
        let uefi = StudioBootProfile(
            id: uefiID,
            name: "UEFI installer",
            subtitle: "UEFI",
            imageID: UUID(),
            isEnabled: true,
            isDefault: true,
            timeoutSeconds: 8,
            firmware: "uefiX64",
            sortOrder: 1,
            allowedFirmware: [.uefiX64]
        )
        let shared = StudioBootProfile(
            id: sharedID,
            name: "Fallback",
            subtitle: "Both",
            imageID: UUID(),
            isEnabled: true,
            isDefault: false,
            timeoutSeconds: 8,
            firmware: "legacyBIOS + uefiX64",
            sortOrder: 2,
            allowedFirmware: [.legacyBIOS, .uefiX64]
        )
        let projection = StudioBootMenuProjection(
            entries: [
                StudioBootMenuEntry(profile: bios, isDefault: true),
                StudioBootMenuEntry(profile: uefi, isDefault: true),
                StudioBootMenuEntry(profile: shared, isDefault: false),
            ],
            unavailableReasons: [:],
            effectiveDefaultProfileID: biosID
        )

        let biosEntries = projection.entries(for: .legacyBIOS)
        let uefiEntries = projection.entries(for: .uefiX64)

        #expect(biosEntries.map { $0.id } == [biosID, sharedID])
        #expect(uefiEntries.map { $0.id } == [uefiID, sharedID])
        #expect(biosEntries.first?.isDefault == true)
        #expect(uefiEntries.first?.isDefault == true)
        #expect(biosEntries.first?.id == biosID)
        #expect(uefiEntries.first?.id == uefiID)
    }
}

@MainActor
private func waitForProfileCommand(_ model: StudioAppModel) async {
    for _ in 0..<1_000 where model.isPerformingCommand {
        await Task.yield()
    }
}

private let profileAuthorityObservedAt = Date(timeIntervalSince1970: 10_000)

private func configureFreshProfileAuthority(_ snapshot: inout StudioSnapshot) {
    snapshot.connectionState = .available
    snapshot.generatedAt = profileAuthorityObservedAt
    snapshot.staleAfter = 30
}

@MainActor
private func authorizedProfileModel(service: StudioServiceStub) -> StudioAppModel {
    let model = StudioAppModel(
        service: service,
        currentDate: { profileAuthorityObservedAt.addingTimeInterval(1) }
    )
    model.helperStatus = .enabled
    model.hasManagementOwner = true
    return model
}

private enum StudioProfileTestError: LocalizedError {
    case rejected
    var errorDescription: String? { "Profile update rejected" }
}
