import AppKit
import SwiftUI

struct StudioGeneralSettingsPage: View {
    @Binding var showMenuBarItem: Bool
    let hasCompletedGuidedSetup: Bool
    let reviewGuidedSetup: () -> Void
    let openWorkspace: (StudioDestination) -> Void

    var body: some View {
        Form {
            StudioGuidedSetupSettingsSection(
                hasCompletedGuidedSetup: hasCompletedGuidedSetup,
                reviewGuidedSetup: reviewGuidedSetup,
                openWorkspace: openWorkspace
            )
            Section("App behavior") {
                Toggle("Show IPXease in the menu bar", isOn: $showMenuBarItem)
                    .accessibilityIdentifier(StudioControlID.Settings.menuBarItem)
                LabeledContent("Crash report sharing", value: "Off")
                Text("Closing the main window leaves active network services running. Use Stop or quit IPXease to stop them and clean up temporary shares.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("This build does not send crash reports.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .studioSettingsFormSurface()
    }
}

private struct StudioGuidedSetupSettingsSection: View {
    let hasCompletedGuidedSetup: Bool
    let reviewGuidedSetup: () -> Void
    let openWorkspace: (StudioDestination) -> Void

    var body: some View {
        Section("Getting started") {
            Text("Explore images and profiles before starting the network. Guided App Setup remembers where you left off.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(
                hasCompletedGuidedSetup ? "Review Guided App Setup" : "Resume Guided App Setup",
                systemImage: "list.bullet.clipboard",
                action: reviewGuidedSetup
            )
            .help("Review app setup. The server starts only when you explicitly choose Start.")
            .accessibilityIdentifier("settings.general.guidedSetup")
            Button("Open Image Library", systemImage: "opticaldisc") { openWorkspace(.images) }
                .accessibilityIdentifier("settings.general.openImageLibrary")
            Button("Open Network", systemImage: "network") { openWorkspace(.network) }
                .accessibilityIdentifier("settings.general.openNetwork")
            Button("Open Diagnostics", systemImage: "stethoscope") { openWorkspace(.diagnostics) }
                .accessibilityIdentifier("settings.general.openDiagnostics")
            Text("Press ⌘K in the main workspace to find commands, images, and boot profiles.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// Account presentation is intentionally independent of the local service
/// model. The containing Settings workspace owns navigation.
struct StudioAccountSettingsPage: View {
    let account: StudioNativeAccountShellState
    let buildInfo: StudioBuildInfo
    let openLibrarySettings: () -> Void
    let openNetworkSettings: () -> Void

    var body: some View {
        Form {
            Section("Your workspace") {
                Label("Use IPXease on this Mac", systemImage: "desktopcomputer")
                    .font(.headline)
                Text("Manage images, downloads, and boot profiles without signing in. Network boot needs the helper and a ready wired connection.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("settings.account.localWorkspace")
                HStack(spacing: StudioSpacing.small) {
                    Button(
                        "Library Settings",
                        systemImage: "externaldrive",
                        action: openLibrarySettings
                    )
                    .accessibilityIdentifier("settings.account.openLibrarySettings")
                    Button(
                        "Network Setup",
                        systemImage: "network",
                        action: openNetworkSettings
                    )
                    .accessibilityIdentifier("settings.account.openNetworkSettings")
                }
            }

            Section("Online account") {
                LabeledContent("Connection", value: account.accountStatus)
                    .accessibilityIdentifier(StudioControlID.Settings.accountConnection)
                LabeledContent("Service", value: account.serviceStatus)
                    .accessibilityIdentifier(StudioControlID.Settings.accountService)
                Text("Sign-in and purchase management are not available in this build. This does not prevent you from using the local workspace.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                DisclosureGroup("Licence details") {
                    LabeledContent("Entitlement", value: account.entitlementStatus)
                        .accessibilityIdentifier(StudioControlID.Settings.accountEntitlement)
                    LabeledContent(
                        "Recognized plan",
                        value: account.planReadout
                    )
                    .accessibilityIdentifier(StudioControlID.Settings.accountPlan)
                    LabeledContent("Licence key", value: account.maskedLicenceKey ?? "Unavailable")
                        .accessibilityIdentifier(StudioControlID.Settings.accountLicenceKey)
                }
                .accessibilityIdentifier("settings.account.licenceDetails")
            }

            Section("Installed app") {
                LabeledContent("Version", value: buildInfo.version)
                LabeledContent("Build", value: buildInfo.build)
                LabeledContent("Release channel", value: buildInfo.releaseChannel)
            }
        }
        .studioSettingsFormSurface()
    }
}

/// Read appearance and accessibility at the page that presents them. Updating
/// the binding continues through StudioAppModel's durable preference setter.
struct StudioAppearanceSettingsPage: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.studioAccessibilityOverrides) private var accessibilityOverrides
    @Binding var preference: StudioAppearancePreference
    @Binding var appIcon: StudioAppIconVariant

    private var effectiveReduceMotion: Bool {
        accessibilityOverrides.reduceMotion ?? reduceMotion
    }

    private var effectiveReduceTransparency: Bool {
        accessibilityOverrides.reduceTransparency ?? reduceTransparency
    }

    private var increasedContrast: Bool {
        accessibilityOverrides.increasedContrast ?? (contrast == .increased)
    }

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("IPXease appearance", selection: $preference) {
                    ForEach(StudioAppearancePreference.allCases) { preference in
                        Text(preference.title).tag(preference)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier(StudioControlID.Settings.appearance)

                if preference == .system {
                    Text(colorScheme == .dark ? "Following macOS Dark appearance." : "Following macOS Light appearance.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Section("App icon") {
                StudioAppIconPicker(selection: $appIcon)
                Text("Your choice appears in the Dock and throughout IPXease. It is remembered for your next launch.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section("Accessibility") {
                LabeledContent("Reduce Motion", value: effectiveReduceMotion ? "On" : "Off")
                LabeledContent("Reduce Transparency", value: effectiveReduceTransparency ? "On" : "Off")
                LabeledContent("Increase Contrast", value: increasedContrast ? "On" : "Off")
            }
            Section {
                Text("System follows the current macOS appearance. Light and Dark apply only to IPXease; accessibility settings always continue to follow macOS.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .studioSettingsFormSurface()
    }
}

private struct StudioAppIconPicker: View {
    @Binding var selection: StudioAppIconVariant

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: StudioSpacing.small),
        count: 3
    )

    var body: some View {
        LazyVGrid(columns: columns, spacing: StudioSpacing.small) {
            ForEach(StudioAppIconVariant.allCases) { variant in
                StudioAppIconChoice(
                    variant: variant,
                    isSelected: selection == variant,
                    select: { selection = variant }
                )
            }
        }
        .padding(.vertical, StudioSpacing.xSmall)
        .accessibilityIdentifier("settings.appearance.appIcon")
    }
}

private struct StudioAppIconChoice: View {
    let variant: StudioAppIconVariant
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(spacing: StudioSpacing.small) {
                StudioAppIconArtwork(variant: variant)
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                HStack(spacing: StudioSpacing.xSmall) {
                    Text(variant.title)
                        .font(.caption.weight(isSelected ? .semibold : .regular))
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(StudioPalette.primaryAction)
                        .opacity(isSelected ? 1 : 0)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(StudioSpacing.small)
            .background(
                isSelected ? StudioPalette.primaryAction.opacity(0.12) : Color.primary.opacity(0.035),
                in: .rect(cornerRadius: 12)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(
                        isSelected ? StudioPalette.primaryAction : Color.primary.opacity(0.12),
                        lineWidth: isSelected ? 2 : 1
                    )
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(variant.title) app icon")
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("settings.appearance.appIcon.\(variant.rawValue)")
    }
}

/// About receives the bounded build identity it displays and has no control
/// plane or settings-navigation dependency.
struct StudioAboutSettingsPage: View {
    let buildInfo: StudioBuildInfo

    var body: some View {
        Form {
            Section {
                HStack(alignment: .top, spacing: StudioSpacing.large) {
                    StudioApplicationIcon()
                        .frame(width: 78, height: 78)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                        Text(StudioBrand.displayName)
                            .font(StudioTypography.screenTitle)
                            .accessibilityIdentifier("settings.about.name")
                        Text("Version \(buildInfo.versionAndBuild)")
                            .font(StudioTypography.body)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("settings.about.version")
                        Link("@\(StudioBrand.githubUsername)", destination: StudioBrand.githubProfileURL)
                            .font(StudioTypography.body)
                            .accessibilityLabel("\(StudioBrand.githubUsername) on GitHub")
                            .help("Open the developer profile in your default browser")
                            .accessibilityIdentifier(StudioControlID.Settings.aboutGitHub)
                        Text("Made in \(String(StudioBrand.creationYear))")
                            .font(StudioTypography.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("settings.about.made")
                    }
                }
                .padding(.vertical, StudioSpacing.small)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("settings.about.identity")

                LabeledContent("Release channel", value: buildInfo.releaseChannel)
                LabeledContent("Platform", value: "Native SwiftUI for macOS")
                Text("A safe proxyDHCP control room for validated x86 network-boot media.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Third-party licences") {
                Text("dnsmasq · iPXE · wimboot · SwiftNIO · Sparkle")
                Text("Exact notices and licence texts are bundled in the application resources and documented in the repository.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .studioSettingsFormSurface()
    }
}
