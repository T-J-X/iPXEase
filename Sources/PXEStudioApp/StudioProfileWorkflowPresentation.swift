import Foundation
import PXECore

struct StudioProfileAuthorityReviewPresentation: Equatable {
    let readiness: StudioImageReadiness?
    let currentDetail: String
    let savedNotes: [String]
}

struct StudioProfileDriverPresentation: Equatable {
    let title: String
    let detail: String
    let isAttached: Bool
}

/// Presentation only. These choices never grant source, publication or
/// service-start authority, and never rewrite the operator's saved draft.
@MainActor
enum StudioProfileWorkflowPresentation {
    static func deletionMessage(name: String, isDefault: Bool) -> String {
        let defaultChange = isDefault
            ? " The first remaining enabled profile, if any, becomes the saved default."
            : ""
        return "This removes “\(name)” from your saved profiles. Imported media is retained.\(defaultChange) "
            + "Clients may still see the previous menu until the server publishes a new one."
    }

    static func authorityReview(
        image: StudioBootImage?,
        customization: BootInstallCustomizationProfile
    ) -> StudioProfileAuthorityReviewPresentation {
        .init(
            readiness: image?.readiness,
            currentDetail: image.map {
                $0.readiness == .ready
                    ? "The image is prepared. Network boot is checked separately when you start a profile."
                    : $0.readinessDetail
            } ?? "Select an imported image to review its current preparation status.",
            savedNotes: customization.blockedReasons
        )
    }

    static func drivers(
        customization: BootInstallCustomizationProfile?,
        sources: [WindowsDriverSourceRecord]
    ) -> StudioProfileDriverPresentation {
        if let reference = customization?.windowsDriverPayload {
            let source = sources.first { $0.id == reference.sourceID }
            return .init(
                title: source.map { "Driver package: \($0.sourceName)" } ?? "Driver package attached",
                detail: "The prepared package is selected for this profile. Windows checks its signature and device match when loading it.",
                isAttached: true
            )
        }
        if let sourceID = customization?.driverSourceID {
            let source = sources.first { $0.id == sourceID }
            return .init(
                title: source.map { "\($0.sourceName): inventory only" } ?? "Driver inventory only",
                detail: "An inventory does not deliver driver files. Choose the extracted package folder below to attach its files to this profile.",
                isAttached: false
            )
        }
        return .init(
            title: "No driver package attached",
            detail: "Drivers are optional. Attach a package if Windows Setup needs a storage or network driver for your PC.",
            isAttached: false
        )
    }

    static func driverDeliveryBlockReason(
        image: StudioBootImage?,
        sourceMode: WindowsSMBProfileMode,
        customization: BootInstallCustomizationProfile?
    ) -> String? {
        guard let reference = customization?.windowsDriverPayload else { return nil }
        if let sourceID = customization?.driverSourceID, sourceID != reference.sourceID {
            return "The driver package and inventory selection differ. Remove the package, then choose its folder again."
        }
        return driverDeliveryRequirement(image: image, sourceMode: sourceMode)
    }

    static func driverDeliveryRequirement(
        image: StudioBootImage?, sourceMode: WindowsSMBProfileMode
    ) -> String? {
        // A Setup refresh preserves the installed Windows version.
        guard let image, image.family.coreFamily == .windows,
              let installedBuildText = image.metadata["windows.build"],
              let installedBuild = Int(installedBuildText), (22_000...Int(UInt32.max)).contains(installedBuild) else {
            return "Driver delivery requires an inspected Windows 11 installation image. Choose a Windows 11 ISO or remove this package."
        }
        if image.readiness == .ready, !image.isReferencedOnly,
           image.metadata["windows.bootBuild"] == nil {
            return "This ISO needs updated Setup information before drivers can be delivered. Open it in Image Library and choose Refresh Windows Setup Information, then reopen this profile. Your ISO and driver package are retained."
        }
        guard let buildText = image.metadata["windows.bootBuild"],
              let build = Int(buildText), (26_100...Int(UInt32.max)).contains(build) else {
            return "Driver delivery needs a verified Windows Setup and WinPE version from Windows 11 24H2 or later. Choose an inspected installer with that version or remove this package."
        }
        guard sourceMode == .authenticatedSession else {
            return "Driver delivery requires the protected network installer. Change Windows source access or remove this package."
        }
        return nil
    }

    /// These are advisory comparisons with the current image. Display labels,
    /// saved draft notes and a signed adapter do not verify an answer file.
    static func windowsUnattendedReview(
        image: StudioBootImage?, mode: BootInstallMode, payload: UnattendedInstallPayload?
    ) -> String? {
        guard mode == .automated else { return nil }
        guard let image else {
            guard case .windowsUnattend? = payload else { return nil }
            return "Select the Windows image again before reviewing unattended setup."
        }
        guard image.family.coreFamily == .windows else { return nil }
        guard image.readiness == .ready, !image.isReferencedOnly else {
            return "Prepare the Windows image, then review the unattended edition and language. You can keep a disabled draft."
        }
        guard case let .windowsUnattend(settings)? = payload else {
            return "Review and save the Windows answer settings before relying on unattended setup."
        }
        guard let editions = WindowsSetupEditions.names(in: image.metadata) else {
            return "The exact edition list is unavailable. Refresh Image Library or choose Manual to select an edition in Setup."
        }
        guard !settings.imageName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              editions.contains(where: { $0.utf8.elementsEqual(settings.imageName.utf8) }) else {
            return "This name does not match the inspected edition list. Refresh status if Choose Edition is unavailable, or use Manual to decide in Setup."
        }
        guard let language = StudioWindowsSetupSelection.Source.inspectedLanguage(
            image.metadata["windows.language"]
        ) else {
            return "Check the Setup display language. The inspected language is unavailable."
        }
        if language.caseInsensitiveCompare(settings.uiLanguage) != .orderedSame {
            return "The Setup display language differs from the ISO. Check language support or use the inspected language in the editor."
        }
        return nil
    }

    static func windowsNextStep(
        profile: StudioBootProfile,
        image: StudioBootImage?,
        current: StudioPhysicalPCBootPresentation
    ) -> StudioPhysicalPCBootPresentation {
        guard let image, image.readiness == .ready,
              current.action != .stopServer else { return current }
        if profile.installMode != .manual || profile.windowsSMBMode != .authenticatedSession {
            return .init(
                title: "Choose network installation settings",
                detail: "For an attended PC test, select Manual installation and Provider-managed authenticated SMB in Edit Profile. You choose the target disk in Windows Setup.",
                action: .editProfile
            )
        }
        if let reason = StudioBootMenuPresentation.configurationUnavailableReason(
            for: profile, images: [image]
        ) {
            return .init(title: "Review profile settings", detail: reason, action: .editProfile)
        }
        if !image.supportedFirmware.contains(.uefiX64) || !profile.allowedFirmware.contains(.uefiX64) {
            return .init(
                title: "Choose UEFI x64",
                detail: "This attended PC test needs an image prepared for UEFI x64 and that firmware selected in Edit Profile.",
                action: .editProfile
            )
        }
        if let reason = driverDeliveryBlockReason(
            image: image, sourceMode: profile.windowsSMBMode, customization: profile.customization
        ) {
            return .init(title: "Review the driver package", detail: reason, action: .editProfile)
        }
        return current
    }
}
