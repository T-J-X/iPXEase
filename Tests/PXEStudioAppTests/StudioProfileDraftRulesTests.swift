import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@MainActor
@Suite("Profile editor persistence and image transitions")
struct StudioProfileDraftRulesTests {
    enum InvalidDraft: CaseIterable, Equatable, Sendable {
        case noFirmware, emptyName, oversizedName, unsafeArgument, tooManyArguments
        case oversizedNotes, invalidRevision, disabledDefault
    }

    enum WindowsDefaultEntryPoint: CaseIterable, Equatable, Sendable {
        case configuration, persistenceFallback, imageSelection, manualMode, automatedMode
    }

    enum WindowsOverride: Int, CaseIterable, Sendable {
        case tpm, secureBoot, ram, storage, cpu, deviceEncryption

        var keyPath: WritableKeyPath<WindowsCompatibilityOverrides, Bool> {
            switch self {
            case .tpm: \.bypassTPMCheck
            case .secureBoot: \.bypassSecureBootCheck
            case .ram: \.bypassRAMCheck
            case .storage: \.bypassStorageCheck
            case .cpu: \.bypassCPUCheck
            case .deviceEncryption: \.preventDeviceEncryption
            }
        }
    }

    @Test("ordinary Windows draft defaults never opt into lab overrides", arguments: WindowsDefaultEntryPoint.allCases)
    func ordinaryWindowsDefaultsRequireExplicitOverrides(_ entryPoint: WindowsDefaultEntryPoint) throws {
        let image = makeImage(family: .windows)
        var draft = BootProfile(name: "Ordinary Windows", imageID: image.id, isEnabled: false)
        let configuration: WindowsUnattendConfiguration
        switch entryPoint {
        case .configuration:
            configuration = StudioProfileEditorPolicy.windowsDefaultUnattendConfiguration(imageName: image.presentationTitle)
        case .persistenceFallback:
            draft = try prepare(draft, image: image)
            guard case let .windowsUnattend(payload)? = draft.unattendedPayload else {
                Issue.record("Save must materialize the ordinary Windows defaults")
                return
            }
            configuration = payload
        case .imageSelection:
            var passwordRequested = false
            StudioProfileDraftRules.selectImage(image, profile: &draft, windowsPasswordRequested: &passwordRequested)
            guard case let .windowsUnattend(payload)? = draft.unattendedPayload else {
                Issue.record("Selecting Windows media must materialize its ordinary defaults")
                return
            }
            configuration = payload
        case .manualMode, .automatedMode:
            let reference = try RecipePackManifest.builtInWindowsUnattendedQualificationReference()
            #expect(StudioProfileEditorPolicy.applyInstallationMode(
                entryPoint == .manualMode ? .manual : .automated,
                to: &draft, imageFamily: .windows, imageName: image.presentationTitle,
                automatedReference: reference
            ))
            guard case let .windowsUnattend(payload)? = draft.unattendedPayload else {
                Issue.record("Choosing an installation mode must materialize ordinary Windows defaults")
                return
            }
            configuration = payload
        }

        #expect(configuration.imageName == image.presentationTitle)
        #expect(configuration.compatibilityOverrides == WindowsCompatibilityOverrides())
        #expect(configuration.firstLogonCommands.isEmpty)
        #expect(configuration.localAccountUsername == "Admin")
        #expect(configuration.localAccountPassword.isEmpty)
        #expect(!configuration.autoLogon)
    }

    @Test("enabling one override in a legacy nil-override payload leaves every other flag off", arguments: WindowsOverride.allCases)
    func oneWindowsOverrideDoesNotEnableOthers(_ selected: WindowsOverride) throws {
        var configuration = StudioProfileEditorPolicy.windowsDefaultUnattendConfiguration()
        configuration.compatibilityOverrides = nil
        configuration.firstLogonCommands = ["cmd /c echo reviewed"]
        StudioProfileEditorPolicy.applyWindowsCompatibilityOverride(
            selected.keyPath, enabled: true, to: &configuration
        )
        let overrides = try #require(configuration.compatibilityOverrides)
        let flags = [
            overrides.bypassTPMCheck, overrides.bypassSecureBootCheck,
            overrides.bypassRAMCheck, overrides.bypassStorageCheck,
            overrides.bypassCPUCheck, overrides.preventDeviceEncryption,
        ]
        #expect(flags.enumerated().allSatisfy { $0.element == ($0.offset == selected.rawValue) })
        #expect(configuration.firstLogonCommands == ["cmd /c echo reviewed"])
    }

    @Test("requested empty product keys remain editable while validity stays a separate Save prerequisite")
    func productKeyRequestDoesNotDisappearBeforeEntry() throws {
        let image = makeImage(family: .windows)
        var configuration = StudioProfileEditorPolicy.windowsDefaultUnattendConfiguration(imageName: image.presentationTitle)
        #expect(!StudioProfileEditorPolicy.isWindowsProductKeyRequested(in: configuration))
        #expect(StudioProfileEditorPolicy.isValidWindowsProductKey(configuration.productKey))

        configuration.productKey = ""
        #expect(StudioProfileEditorPolicy.isWindowsProductKeyRequested(in: configuration), "The requested key field must stay visible before the first character is typed")
        #expect(!StudioProfileEditorPolicy.isValidWindowsProductKey(configuration.productKey))
        configuration.productKey = "AAAAA-BBBBB-CCCCC-DDDDD-EEEEE"
        #expect(StudioProfileEditorPolicy.isWindowsProductKeyRequested(in: configuration))
        #expect(StudioProfileEditorPolicy.isValidWindowsProductKey(configuration.productKey))
        var draft = BootProfile(
            name: "Reviewed product key", imageID: image.id, isEnabled: false,
            unattendedPayload: .windowsUnattend(configuration)
        )
        let saved = try prepare(draft, image: image)
        #expect(saved.unattendedPayload == .windowsUnattend(configuration))

        configuration.productKey = nil
        #expect(!StudioProfileEditorPolicy.isWindowsProductKeyRequested(in: configuration))
        #expect(StudioProfileEditorPolicy.isValidWindowsProductKey(configuration.productKey))
        draft.unattendedPayload = .windowsUnattend(configuration)
        let cleared = try prepare(draft, image: image)
        #expect(cleared.unattendedPayload == .windowsUnattend(configuration))
    }

    @Test("an enabled profile can always be disabled to repair readiness or automation")
    func existingEnabledProfileCanBeDisabled() {
        let image = makeImage(readiness: .actionRequired)
        var draft = BootProfile(name: "Needs repair", imageID: image.id, isEnabled: true)
        #expect(StudioProfileDraftRules.enabledControlAvailability(
            for: draft, image: image, automationUnavailableReason: "Adapter unavailable", isSaving: false
        ).isEnabled)
        #expect(!StudioProfileDraftRules.enabledControlAvailability(
            for: draft, image: image, automationUnavailableReason: nil, isSaving: true
        ).isEnabled)

        draft.isEnabled = false
        #expect(!StudioProfileDraftRules.enabledControlAvailability(
            for: draft, image: image, automationUnavailableReason: nil, isSaving: false
        ).isEnabled)
        let ready = makeImage(readiness: .ready)
        #expect(!StudioProfileDraftRules.enabledControlAvailability(
            for: draft, image: ready, automationUnavailableReason: "Adapter unavailable", isSaving: false
        ).isEnabled)
        #expect(StudioProfileDraftRules.enabledControlAvailability(
            for: draft, image: ready, automationUnavailableReason: nil, isSaving: false
        ).isEnabled)
    }

    @Test("checked unsupported firmware can be removed without allowing unsupported additions")
    func selectedFirmwareCanBeRemovedToRecoverValidDraft() throws {
        let image = makeImage(readiness: .ready, supportedFirmware: [.uefiX64])
        var draft = BootProfile(
            name: "Firmware repair", imageID: image.id, isEnabled: true,
            allowedFirmware: [.legacyBIOS, .uefiX64]
        )
        #expect(throws: CatalogMetadataContractError.self) { try prepare(draft, image: image) }
        #expect(StudioProfileDraftRules.firmwareControlAvailability(
            .legacyBIOS, for: draft, image: image, isSaving: false, modeLabel: "Legacy BIOS"
        ).isEnabled)
        #expect(!StudioProfileDraftRules.firmwareControlAvailability(
            .legacyBIOS, for: draft, image: image, isSaving: true, modeLabel: "Legacy BIOS"
        ).isEnabled)

        draft.allowedFirmware.removeAll { $0 == .legacyBIOS }
        #expect(!StudioProfileDraftRules.firmwareControlAvailability(
            .legacyBIOS, for: draft, image: image, isSaving: false, modeLabel: "Legacy BIOS"
        ).isEnabled)
        let repaired = try prepare(draft, image: image)
        #expect(repaired.allowedFirmware == [.uefiX64])
        #expect(repaired.isEnabled)
    }

    @Test("Save rejects the exact domain-invalid draft before persistence", arguments: InvalidDraft.allCases)
    func invalidDraftHasActionableFailure(_ invalid: InvalidDraft) throws {
        let image = makeImage()
        var draft = BootProfile(name: "Disabled draft", imageID: image.id, isEnabled: false)
        var arguments = "ip=dhcp"
        var customization = StudioProfileEditorPolicy.customizationDraft(for: image)
        switch invalid {
        case .noFirmware: draft.allowedFirmware = []
        case .emptyName: draft.name = " \n "
        case .oversizedName: draft.name = String(repeating: "é", count: 61)
        case .unsafeArgument: arguments = "ip=dhcp\n;"
        case .tooManyArguments: arguments = Array(repeating: "ip=dhcp", count: 65).joined(separator: "\n")
        case .oversizedNotes: customization.notes = String(repeating: "a", count: 8_193)
        case .invalidRevision: draft.revision = 0
        case .disabledDefault: draft.isDefault = true
        }

        let error = #expect(throws: CatalogMetadataContractError.self) {
            try prepare(draft, image: image, arguments: arguments, customization: customization)
        }
        let reason = try #require(error?.errorDescription)
        #expect(!reason.isEmpty)
        if invalid == .noFirmware { #expect(reason.contains("firmware mode")) }
    }

    @Test("a disabled unready-image draft remains saveable without qualification")
    func incompleteImageDraftPreservesIntentAndAuthority() throws {
        let image = makeImage(readiness: .actionRequired, supportedFirmware: [])
        let draft = BootProfile(
            name: "  Reviewed draft  ", imageID: image.id,
            isEnabled: false, isDefault: false, allowedFirmware: [.legacyBIOS], revision: 7
        )
        let saved = try prepare(draft, image: image, arguments: "  ip=dhcp  \n\n boot=casper ")

        #expect(saved.name == "Reviewed draft")
        #expect(saved.kernelArguments == ["ip=dhcp", "boot=casper"])
        #expect(saved.id == draft.id)
        #expect(saved.revision == 7)
        #expect(saved.createdAt == draft.createdAt)
        #expect(!saved.isEnabled)
        #expect(!saved.isDefault)
        #expect(saved.allowedFirmware == [.legacyBIOS])
        #expect(image.readiness == .actionRequired)
        #expect(image.supportedFirmware.isEmpty)
        #expect(draft.name == "  Reviewed draft  ", "Validation must not mutate the unsaved editor state")
        try saved.validateForPersistence()
    }

    @Test("enabled intent cannot advertise a firmware its Ready image has not validated")
    func enabledFirmwareMismatchRemainsBlocked() throws {
        let image = makeImage(readiness: .ready, supportedFirmware: [.uefiX64])
        var draft = BootProfile(name: "Mismatch", imageID: image.id, allowedFirmware: [.legacyBIOS])
        #expect(throws: CatalogMetadataContractError.self) { try prepare(draft, image: image) }

        draft.isEnabled = false
        let saved = try prepare(draft, image: image)
        #expect(!saved.isEnabled)
        #expect(saved.allowedFirmware == [.legacyBIOS])
    }

    @Test("Windows to Linux clears invisible password and guest-source restrictions")
    func windowsToLinuxRecoversEditableDraft() throws {
        let linux = makeImage(readiness: .ready)
        var configuration = StudioProfileEditorPolicy.windowsLabUnattendConfiguration()
        configuration.localAccountPassword = "fixture-only"
        var draft = BootProfile(
            name: "Cross-family draft", imageID: UUID(), isEnabled: false,
            windowsSMBMode: .guestLabNonQualifying,
            unattendedPayload: .windowsUnattend(configuration), revision: 4
        )
        let originalID = draft.id
        var passwordRequested = true

        StudioProfileDraftRules.selectImage(linux, profile: &draft, windowsPasswordRequested: &passwordRequested)

        #expect(draft.imageID == linux.id)
        #expect(draft.id == originalID)
        #expect(draft.revision == 4)
        #expect(!passwordRequested)
        #expect(draft.unattendedPayload == nil)
        #expect(draft.windowsSMBMode == .authenticatedSession)
        #expect(draft.customization?.family == .ubuntu)
        let saved = try prepare(draft, image: linux, passwordRequested: passwordRequested)
        #expect(!saved.isEnabled)
        #expect(!saved.isDefault)
        #expect(saved.unattendedPayload == nil)
        draft.isEnabled = true
        let enabled = try prepare(draft, image: linux, passwordRequested: passwordRequested)
        #expect(enabled.isEnabled, "The discarded guest policy must not leave an invisible enablement blocker")
        #expect(enabled.windowsSMBMode == .authenticatedSession)
    }

    @Test("hidden Windows password state cannot block a non-Windows draft")
    func stalePasswordRequestDoesNotBlockLinux() throws {
        let image = makeImage()
        let draft = BootProfile(name: "Linux draft", imageID: image.id, isEnabled: false)
        let saved = try prepare(draft, image: image, passwordRequested: true)
        #expect(saved.unattendedPayload == nil)
        #expect(!saved.isEnabled)
    }

    @Test("Windows defaults respect the edition and observed fact byte limits", arguments: [255, 256, 4_096, 4_097])
    func windowsEditionDraftBounds(_ bytes: Int) throws {
        var image = makeImage(family: .windows)
        // Each full name occupies 250 UTF-8 bytes plus the two-byte separator.
        var names = (0..<(bytes / 252)).map { String(repeating: "é", count: 123) + String(1000 + $0) }
        names.append(String(repeating: "X", count: bytes % 252))
        WindowsSetupEditions.record(names, in: &image.metadata)
        let joined = try #require(image.metadata["windows.editions"])
        #expect(joined.utf8.count == bytes)
        image.edition = joined
        image.metadata["windows.language"] = "fr-FR"

        let draft = StudioProfileEditorPolicy.draft(for: image, sortOrder: 0)
        var customization = try #require(draft.customization)
        let saved = try prepare(draft, image: image, customization: customization)
        #expect(!saved.isEnabled)
        #expect(saved.customization?.edition == (bytes <= 255 ? joined : nil))
        let facts = try #require(saved.customization?.observedFacts)
        #expect(!facts.contains { $0.key == "windows.editionUTF8Lengths" })
        #expect(facts.first { $0.key == "windows.editions" }?.value == (bytes <= 4_096 ? joined : nil))
        #expect(facts.first { $0.key == "windows.language" }?.value == "fr-FR")
        #expect(WindowsSetupEditions.names(in: image.metadata) == names)

        customization.edition = "Reviewed edition"
        let edited = try prepare(draft, image: image, customization: customization)
        #expect(edited.customization?.edition == "Reviewed edition")
        customization.edition = String(repeating: "é", count: 128)
        #expect(throws: CatalogMetadataContractError.self) {
            try prepare(draft, image: image, customization: customization)
        }
    }

    @Test("changing Windows media resets its password request while preserving the reviewed source policy")
    func windowsToWindowsKeepsSourceChoice() throws {
        let image = makeImage(family: .windows)
        var draft = BootProfile(
            name: "Windows draft", imageID: UUID(), isEnabled: false,
            windowsSMBMode: .authenticatedSession
        )
        var passwordRequested = true
        StudioProfileDraftRules.selectImage(image, profile: &draft, windowsPasswordRequested: &passwordRequested)
        #expect(!passwordRequested)
        #expect(draft.windowsSMBMode == .authenticatedSession)
        guard case let .windowsUnattend(configuration)? = draft.unattendedPayload else {
            Issue.record("Changing Windows media must materialize the Setup configuration shown by the editor")
            return
        }
        #expect(configuration.localAccountPassword.isEmpty)
        let saved = try prepare(draft, image: image, passwordRequested: passwordRequested)
        #expect(saved.unattendedPayload == .windowsUnattend(configuration))
        #expect(throws: CatalogMetadataContractError.self) {
            try prepare(draft, image: image, passwordRequested: true)
        }
    }

    @Test("Save retains reviewed attended Windows options and materializes disabled custom-script intent")
    func reviewedPayloadAndCustomScriptRoundTrip() throws {
        let image = makeImage(family: .windows)
        var configuration = StudioProfileEditorPolicy.windowsLabUnattendConfiguration()
        configuration.localAccountUsername = "ReviewedUser"
        configuration.compatibilityOverrides?.bypassTPMCheck = false
        let draft = BootProfile(
            name: "Reviewed Windows", imageID: image.id, isEnabled: false,
            unattendedPayload: .windowsUnattend(configuration)
        )
        let saved = try StudioProfileDraftRules.profileForPersistence(
            draft, image: image, argumentsText: "ip=dhcp",
            customScriptDraftEnabled: true, customScriptText: "  #!ipxe\nexit  ",
            customization: StudioProfileEditorPolicy.customizationDraft(for: image),
            windowsPasswordRequested: false, updatedAt: draft.updatedAt
        )
        #expect(saved.customScript == "#!ipxe\nexit")
        #expect(saved.unattendedPayload == .windowsUnattend(configuration))
        #expect(saved.installMode == .manual)
        #expect(saved.automatedInstall == nil)
        #expect(!saved.isEnabled)
        try saved.validateForPersistence()
        let roundTripped = try JSONDecoder().decode(BootProfile.self, from: JSONEncoder().encode(saved))
        #expect(roundTripped.unattendedPayload == .windowsUnattend(configuration))
    }

    @Test("editing an automated Ubuntu draft preserves its exact reviewed NoCloud payload")
    func automatedUbuntuPayloadRoundTrip() throws {
        let image = makeImage()
        let reference = try RecipePackManifest.builtInUbuntuAutomatedInstallReference()
        let payload = UnattendedInstallPayload.ubuntuNoCloud(NoCloudUbuntuAutoinstall(
            locale: "en_GB.UTF-8", keyboard: "gb", timezone: "Europe/London",
            storageIntent: .keepPartitionsIfPossible,
            users: [UserAccountDefinition(username: "ReviewedUser", fullName: "Reviewed User")],
            additionalPackages: ["openssh-server"]
        ))
        let draft = BootProfile(
            name: "Ubuntu automation", imageID: image.id, isEnabled: false,
            installMode: .automated, automatedInstall: reference,
            unattendedPayload: payload, revision: 6
        )
        let saved = try prepare(draft, image: image)
        #expect(saved.unattendedPayload == payload)
        #expect(saved.automatedInstall == reference)
        #expect(saved.installMode == .automated)
        #expect(saved.revision == 6)
        #expect(!saved.isEnabled)
        let roundTripped = try JSONDecoder().decode(BootProfile.self, from: JSONEncoder().encode(saved))
        #expect(roundTripped.unattendedPayload == payload)
    }

    @Test("editing asset paths preserves unchanged exact records and does not transfer trust to a new path")
    func assetEditsRetainOnlyMatchingMetadata() throws {
        let image = makeImage()
        let kernel = BootAsset(
            kind: .kernel, relativePath: try ManagedRelativePath("casper/vmlinuz"),
            byteCount: 8_192, sha256: String(repeating: "b", count: 64)
        )
        let initrd = BootAsset(
            kind: .initrd, relativePath: try ManagedRelativePath("casper/initrd"),
            byteCount: 16_384, sha256: String(repeating: "c", count: 64)
        )
        var customization = StudioProfileEditorPolicy.customizationDraft(for: image)
        customization.assets = [kernel, initrd]
        customization.driverSourceID = UUID()
        let draft = BootProfile(name: "Asset draft", imageID: image.id, isEnabled: false, customization: customization)
        let saved = try StudioProfileDraftRules.profileForPersistence(
            draft, image: image, argumentsText: "ip=dhcp", customScriptDraftEnabled: false,
            customScriptText: "", customization: customization,
            assetPathsText: "casper/initrd\n\n casper/vmlinuz \nboot/new.img",
            driverSourceText: customization.driverSourceID?.uuidString,
            windowsPasswordRequested: false, updatedAt: draft.updatedAt
        )
        let assets = try #require(saved.customization?.assets)
        #expect(Array(assets.prefix(2)) == [initrd, kernel])
        let added = try #require(assets.last)
        #expect(added.relativePath.rawValue == "boot/new.img")
        #expect(added.kind == .other)
        #expect(added.byteCount == nil)
        #expect(added.sha256 == nil)
        #expect(added.id != kernel.id && added.id != initrd.id)
        #expect(saved.customization?.driverSourceID == customization.driverSourceID)
        #expect(draft.customization == customization)
        #expect(!saved.isEnabled)
    }

    @Test("invalid asset or driver editing text fails the whole Save without dropping prior metadata", arguments: [true, false])
    func invalidMetadataRemainsTransactional(invalidAsset: Bool) throws {
        let image = makeImage()
        var customization = StudioProfileEditorPolicy.customizationDraft(for: image)
        customization.assets = [BootAsset(
            kind: .kernel, relativePath: try ManagedRelativePath("boot/kernel"),
            byteCount: 12, sha256: String(repeating: "d", count: 64)
        )]
        let driverID = UUID()
        customization.driverSourceID = driverID
        let draft = BootProfile(name: "Metadata draft", imageID: image.id, isEnabled: false, customization: customization)
        let assetText = invalidAsset ? "boot/kernel\n../outside.iso" : "boot/kernel"
        let driverText = invalidAsset ? driverID.uuidString : "not-a-driver-id"

        let error = #expect(throws: CatalogMetadataContractError.self) {
            try StudioProfileDraftRules.profileForPersistence(
                draft, image: image, argumentsText: "", customScriptDraftEnabled: false,
                customScriptText: "", customization: customization,
                assetPathsText: assetText, driverSourceText: driverText,
                windowsPasswordRequested: false, updatedAt: draft.updatedAt
            )
        }
        let reason = try #require(error?.errorDescription)
        #expect(reason.contains(invalidAsset ? "Boot asset path 2" : "driver source ID"))
        #expect(draft.customization == customization)
    }

    @Test("clearing optional metadata is deliberate and a repeated existing path retains each exact asset")
    func metadataClearingAndRepeatedRecords() throws {
        let path = try ManagedRelativePath("boot/shared.img")
        let first = BootAsset(kind: .kernel, relativePath: path, byteCount: 12, sha256: String(repeating: "d", count: 64))
        let second = BootAsset(kind: .metadata, relativePath: path, byteCount: 12, sha256: String(repeating: "d", count: 64))
        var draft = BootInstallCustomizationProfile(assets: [first, second], driverSourceID: UUID())
        let unchanged = try StudioProfileDraftRules.customizationForPersistence(
            draft, assetPathsText: "boot/shared.img\nboot/shared.img", driverSourceText: draft.driverSourceID?.uuidString
        )
        #expect(unchanged == draft)

        let cleared = try StudioProfileDraftRules.customizationForPersistence(
            draft, assetPathsText: " \n ", driverSourceText: " \n "
        )
        #expect(cleared.assets.isEmpty)
        #expect(cleared.driverSourceID == nil)
        #expect(draft.assets == [first, second])
        #expect(draft.driverSourceID != nil)
        draft.notes = "Unrelated metadata survives"
        let edited = try StudioProfileDraftRules.customizationForPersistence(
            draft, assetPathsText: "boot/new.img", driverSourceText: draft.driverSourceID?.uuidString
        )
        #expect(edited.notes == draft.notes)
        #expect(edited.assets.first?.id != first.id)
        #expect(edited.assets.first?.sha256 == nil)
        #expect(edited.assets.first?.byteCount == nil)
    }

    @Test("domain-valid spaces and Unicode separators preserve exact trusted asset records")
    func existingAssetWhitespaceIsNotNormalizedAway() throws {
        let trailingSpace = BootAsset(
            kind: .kernel, relativePath: try ManagedRelativePath("boot/kernel "),
            byteCount: 12, sha256: String(repeating: "d", count: 64)
        )
        let spaceOnly = BootAsset(
            kind: .metadata, relativePath: try ManagedRelativePath(" "),
            byteCount: 4, sha256: String(repeating: "e", count: 64)
        )
        let unicodeSeparators = try ["boot/\u{2028}kernel", "boot/\u{0085}kernel"].map {
            BootAsset(
                kind: .kernel, relativePath: try ManagedRelativePath($0),
                byteCount: 12, sha256: String(repeating: "f", count: 64)
            )
        }
        let draft = BootInstallCustomizationProfile(assets: [trailingSpace, spaceOnly] + unicodeSeparators)
        let originalText = draft.assets.map { $0.relativePath.rawValue }.joined(separator: "\n")
        let saved = try StudioProfileDraftRules.customizationForPersistence(
            draft, assetPathsText: originalText, driverSourceText: nil
        )
        #expect(saved.assets == draft.assets)
        let edited = try StudioProfileDraftRules.customizationForPersistence(
            draft, assetPathsText: originalText + "\nboot/added", driverSourceText: nil
        )
        #expect(Array(edited.assets.prefix(draft.assets.count)) == draft.assets)
        #expect(edited.assets.last?.relativePath.rawValue == "boot/added")
    }

    private func prepare(
        _ draft: BootProfile,
        image: StudioBootImage,
        arguments: String = "ip=dhcp",
        customization: BootInstallCustomizationProfile? = nil,
        passwordRequested: Bool = false
    ) throws -> BootProfile {
        try StudioProfileDraftRules.profileForPersistence(
            draft, image: image, argumentsText: arguments,
            customScriptDraftEnabled: false, customScriptText: "",
            customization: customization ?? StudioProfileEditorPolicy.customizationDraft(for: image),
            windowsPasswordRequested: passwordRequested, updatedAt: draft.updatedAt
        )
    }

    private func makeImage(
        family: StudioImageFamily = .ubuntu,
        readiness: StudioImageReadiness = .actionRequired,
        supportedFirmware: [FirmwareMode] = [.uefiX64]
    ) -> StudioBootImage {
        StudioBootImage(
            id: UUID(), name: "Installer", release: "Test", family: family,
            architecture: "x86-64", sizeBytes: 1, readiness: readiness, secureBoot: false,
            supportedFirmware: supportedFirmware, checksum: String(repeating: "a", count: 64), importedAt: Date()
        )
    }
}
