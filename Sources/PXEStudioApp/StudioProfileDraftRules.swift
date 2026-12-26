import Foundation
import PXECore

enum StudioProfileDraftRules {
    static func enabledControlAvailability(
        for profile: BootProfile,
        image: StudioBootImage?,
        automationUnavailableReason: String?,
        isSaving: Bool
    ) -> StudioControlAvailability {
        if isSaving { return .disabled("Wait for the profile save to finish.") }
        if profile.isEnabled {
            return .enabled("Disable this profile to remove it from the client menu or repair its draft settings.")
        }
        if let automationUnavailableReason { return .disabled(automationUnavailableReason) }
        if profile.windowsSMBMode == .guestLabNonQualifying {
            return .disabled("Guest SMB is a visible lab-only draft and cannot be enabled for client publication.")
        }
        if image?.readiness != .ready {
            return .disabled("Keep this profile disabled until media verification reports the selected image Ready.")
        }
        return .enabled("Enable this profile in your catalog. The server checks network boot eligibility before publication.")
    }

    static func firmwareControlAvailability(
        _ mode: FirmwareMode,
        for profile: BootProfile,
        image: StudioBootImage?,
        isSaving: Bool,
        modeLabel: String
    ) -> StudioControlAvailability {
        if isSaving { return .disabled("Wait for the profile save to finish.") }
        if profile.allowedFirmware.contains(mode) {
            return .enabled("Remove \(modeLabel) from this profile. Select at least one firmware mode before saving.")
        }
        guard let image else {
            return .disabled("Select an imported boot image before choosing firmware modes.")
        }
        guard StudioProfileEditorPolicy.isFirmwareModeSelectable(
            mode, image: image, profileEnabled: profile.isEnabled
        ) else {
            return .disabled(profile.isEnabled
                ? "The verified image does not support \(modeLabel). Disable the profile to record draft intent without publishing it."
                : "The selected image does not support \(modeLabel).")
        }
        return .enabled(profile.isEnabled
            ? "Offer this verified profile to \(modeLabel) clients."
            : "Record \(modeLabel) as draft intent; disabled drafts are not published.")
    }

    /// Materialize exactly the editable values submitted by Save, then reuse
    /// the domain contract. A disabled draft does not require a Ready image.
    static func profileForPersistence(
        _ draft: BootProfile,
        image: StudioBootImage?,
        argumentsText: String,
        customScriptDraftEnabled: Bool,
        customScriptText: String,
        customization: BootInstallCustomizationProfile,
        assetPathsText: String? = nil,
        driverSourceText: String? = nil,
        windowsPasswordRequested: Bool,
        updatedAt: Date
    ) throws -> BootProfile {
        guard let image, image.id == draft.imageID else {
            throw CatalogMetadataContractError.invalid("Select an imported boot image before saving.")
        }
        guard !draft.allowedFirmware.isEmpty else {
            throw CatalogMetadataContractError.invalid("Select at least one firmware mode, including for a disabled draft.")
        }
        if draft.isEnabled {
            guard image.readiness == .ready else {
                throw CatalogMetadataContractError.invalid("Disable the profile or wait until media verification reports the image Ready.")
            }
            guard Set(draft.allowedFirmware).isSubset(of: Set(image.supportedFirmware)) else {
                throw CatalogMetadataContractError.invalid("The enabled profile includes firmware that the selected image has not validated. Disable it to retain draft intent.")
            }
        }
        let script = customScriptText.trimmingCharacters(in: .whitespacesAndNewlines)
        if customScriptDraftEnabled {
            guard !draft.isEnabled else {
                throw CatalogMetadataContractError.invalid("Custom iPXE scripts can be saved only as disabled drafts in this release.")
            }
            guard !script.isEmpty else {
                throw CatalogMetadataContractError.invalid("Enter the custom iPXE draft or turn off custom-script mode.")
            }
        }

        var profile = draft
        profile.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.kernelArguments = argumentsText.split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        profile.customScript = customScriptDraftEnabled ? script : nil
        if profile.installMode == .manual { profile.automatedInstall = nil }
        if image.family.coreFamily == .windows {
            if profile.unattendedPayload == nil {
                profile.unattendedPayload = .windowsUnattend(
                    StudioProfileEditorPolicy.windowsDefaultUnattendConfiguration(imageName: image.presentationTitle)
                )
            }
            if windowsPasswordRequested,
               case let .windowsUnattend(configuration)? = profile.unattendedPayload,
               configuration.localAccountPassword.isEmpty {
                throw CatalogMetadataContractError.invalid("Enter the requested local-account password or turn off password creation.")
            }
        } else if profile.installMode == .manual {
            profile.unattendedPayload = nil
        }
        profile.customization = try customizationForPersistence(
            customization,
            assetPathsText: assetPathsText,
            driverSourceText: driverSourceText
        )
        profile.updatedAt = updatedAt
        try profile.validateForPersistence()
        return profile
    }

    static func customizationForPersistence(
        _ draft: BootInstallCustomizationProfile,
        assetPathsText: String?,
        driverSourceText: String?
    ) throws -> BootInstallCustomizationProfile {
        // Earlier draft notes are historical metadata. Readiness is checked on the live image.
        var customization = draft
        if let assetPathsText,
           assetPathsText != draft.assets.map({ $0.relativePath.rawValue }).joined(separator: "\n") {
            var existingByPath = Dictionary(grouping: draft.assets, by: { $0.relativePath.rawValue })
            // CR/LF cannot occur inside a managed path. Other Unicode line
            // separators are valid path characters and must remain intact.
            let lines = assetPathsText.split(whereSeparator: { $0 == "\n" || $0 == "\r" || $0 == "\r\n" })
                .map(String.init)
                .filter { existingByPath[$0] != nil || !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            guard lines.count <= 256 else {
                throw CatalogMetadataContractError.invalid("Keep the draft to at most 256 boot asset paths.")
            }
            customization.assets = try lines.enumerated().map { index, rawLine in
                // Existing paths may legitimately contain leading or trailing
                // spaces. Preserve their exact spelling before normalizing a
                // newly edited path, so an untouched Save cannot move assets.
                let line = existingByPath[rawLine] != nil
                    ? rawLine : rawLine.trimmingCharacters(in: .whitespaces)
                let path: ManagedRelativePath
                do {
                    path = try ManagedRelativePath(line)
                } catch {
                    throw CatalogMetadataContractError.invalid("Boot asset path \(index + 1) must be a safe relative path inside the image. Correct it before saving.")
                }
                if var existing = existingByPath[line], !existing.isEmpty {
                    let asset = existing.removeFirst()
                    existingByPath[line] = existing
                    return asset
                }
                return BootAsset(kind: .other, relativePath: path)
            }
        }
        if let driverSourceText {
            let value = driverSourceText.trimmingCharacters(in: .whitespacesAndNewlines)
            if value.isEmpty {
                customization.driverSourceID = nil
            } else {
                guard let identifier = UUID(uuidString: value) else {
                    throw CatalogMetadataContractError.invalid("Enter a valid driver source ID, or clear the optional field before saving.")
                }
                customization.driverSourceID = identifier
            }
        }
        try customization.validateForPersistence()
        return customization
    }

    static func selectImage(
        _ image: StudioBootImage,
        profile: inout BootProfile,
        windowsPasswordRequested: inout Bool
    ) {
        StudioProfileEditorPolicy.applyImageSelection(image, to: &profile)
        profile.unattendedPayload = image.family.coreFamily == .windows
            ? .windowsUnattend(StudioProfileEditorPolicy.windowsDefaultUnattendConfiguration(imageName: image.presentationTitle))
            : nil
        windowsPasswordRequested = false
        if image.family.coreFamily != .windows {
            // This field is hidden for other families; discard a Windows-only
            // guest restriction rather than leave an unrecoverable UI blocker.
            profile.windowsSMBMode = .authenticatedSession
        }
    }
}
