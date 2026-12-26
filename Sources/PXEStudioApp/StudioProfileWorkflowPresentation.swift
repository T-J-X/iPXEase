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
        if let image, image.family.coreFamily == .windows,
           image.readiness == .ready, !image.isReferencedOnly,
           image.metadata["windows.bootBuild"] == nil {
            return "This ISO needs updated Setup information before drivers can be delivered. Open it in Image Library and choose Refresh Windows Setup Information, then reopen this profile. Your ISO and driver package are retained."
        }
        guard let image, image.family.coreFamily == .windows,
              let installedBuildText = image.metadata["windows.build"],
              let installedBuild = Int(installedBuildText), (22_000...Int(UInt32.max)).contains(installedBuild),
              let buildText = image.metadata["windows.bootBuild"],
              let build = Int(buildText), (26_100...Int(UInt32.max)).contains(build) else {
            return "Driver delivery needs a verified Windows Setup and WinPE version from Windows 11 24H2 or later. Choose an inspected installer with that version or remove this package."
        }
        guard sourceMode == .authenticatedSession else {
            return "Driver delivery requires the protected network installer. Change Windows source access or remove this package."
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
