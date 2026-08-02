import AppKit
import PXECore
import SwiftUI

struct StudioDownloadsSettingsView: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Form {
            Section("Download workspace") {
                LabeledContent("Installed providers", value: "\(model.downloadListing.providers.count)")
                LabeledContent(
                    "Catalog images",
                    value: "\(StudioDownloadCatalogPresentation.itemCount(in: model.downloadListing.providers))"
                )
                LabeledContent("Download history", value: "\(model.downloadListing.jobs.count)")

                Button("Open Downloads", systemImage: "arrow.down.circle", action: openDownloads)
                    .accessibilityIdentifier("settings.openDownloads")

                Text("Catalog browsing, verified downloads, automatic import choice, transfer controls, and history now live in the main Downloads workspace.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Provider configuration") {
                Text("Provider archives use a bounded signed-manifest contract, but this app build does not yet expose provider installation or direct-URL downloads. A URL alone is not accepted because PXE Studio also requires an exact size, SHA-256 value, source policy, and provenance before network transfer.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Verification policy") {
                Text("Downloads use credential-free HTTPS, bounded managed staging, strong ETag resume, exact byte counts, SHA-256 verification, and publisher-signature provenance. Unverified bytes never enter the Image Library.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .task { await model.refreshDownloads() }
    }

    private func openDownloads() {
        model.destination = .downloads
        if let window = NSApp.windows.first(where: { $0.identifier == StudioWindowIdentity.main }) {
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "main")
        }
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct StudioDownloadArtifactRow: View {
    let provider: DownloadProviderManifest
    let artifact: DownloadProviderArtifact
    let isBusy: Bool
    let authorityFailure: String?
    let onDownloadOnly: () -> Void
    let onDownloadAndImport: () -> Void

    private var disabledReason: String? {
        if artifact.requiresUserInteraction {
            return "This publisher requires an interactive browser or licence workflow."
        }
        if isBusy { return "Wait for the current download operation to finish." }
        return authorityFailure
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.medium) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: StudioSpacing.medium) {
                    titleBlock
                    Spacer(minLength: StudioSpacing.medium)
                    trustBadge
                }
                VStack(alignment: .leading, spacing: StudioSpacing.small) {
                    titleBlock
                    trustBadge
                }
            }

            Text(artifact.releaseNotes)
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: StudioSpacing.medium) {
                    provenance
                    integrity
                    sourceCount
                }
                VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                    provenance
                    integrity
                    sourceCount
                }
            }
            .font(StudioTypography.caption)

            if let recipeID = artifact.compatibleRecipeID {
                Label("Recipe hint: \(recipeID)", systemImage: "shippingbox")
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .help("This provider hint is not itself boot-readiness evidence; the imported image is validated separately.")
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: StudioSpacing.small) {
                    Spacer(minLength: 0)
                    actions
                }
                VStack(alignment: .leading, spacing: StudioSpacing.small) {
                    actions
                }
            }

            if let disabledReason {
                Label(disabledReason, systemImage: "info.circle")
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, StudioSpacing.xSmall)
        .accessibilityElement(children: .contain)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
            Text(artifact.displayName).font(StudioTypography.sectionTitle)
            Text(artifactMetadata)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    private var trustBadge: some View {
        StudioStatusPill(
            text: provider.trustTier.studioTitle,
            symbol: provider.trustTier.studioSymbol,
            color: provider.trustTier.studioColor
        )
    }

    private var provenance: some View {
        Link(destination: provider.provenance) {
            Label(provider.publisher, systemImage: "safari")
        }
        .help("Open publisher provenance")
    }

    private var integrity: some View {
        Label(
            "SHA-256 \(artifact.sha256.prefix(12))…",
            systemImage: artifact.publisherVerification.kind.studioSymbol
        )
        .help(artifact.publisherVerification.kind.studioTitle)
    }

    private var sourceCount: some View {
        Label(
            artifact.sources.count == 1 ? "1 verified source" : "\(artifact.sources.count) verified sources",
            systemImage: "point.3.connected.trianglepath.dotted"
        )
    }

    @ViewBuilder
    private var actions: some View {
        if artifact.requiresUserInteraction {
            Link("Open Publisher Site", destination: provider.provenance)
        } else {
            Button("Download Only", action: onDownloadOnly)
                .buttonStyle(.bordered)
                .disabled(disabledReason != nil)
                .help(disabledReason ?? "Verify and retain the ISO in PXE Studio's managed downloads area")
                .accessibilityIdentifier("downloads.artifact.\(artifact.id).downloadOnly")

            Button("Download & Import", action: onDownloadAndImport)
                .buttonStyle(.borderedProminent)
                .tint(StudioPalette.primaryAction)
                .disabled(disabledReason != nil)
                .help(disabledReason ?? "Verify the ISO, then import it into the managed Image Library")
                .accessibilityIdentifier("downloads.artifact.\(artifact.id).downloadAndImport")
        }
    }

    private var artifactMetadata: String {
        [
            artifact.product,
            artifact.version,
            artifact.edition,
            artifact.variant,
            artifact.architecture.studioTitle,
            ByteCountFormatter.string(fromByteCount: artifact.byteCount, countStyle: .file),
        ]
        .compactMap { $0 }
        .joined(separator: " · ")
    }
}

extension DownloadProviderTrustTier {
    var studioTitle: String {
        switch self {
        case .officialBuiltIn: "Official built-in"
        case .officialUserConfigured: "Official configured"
        case .communitySigned: "Community signed"
        case .userTrusted: "User trusted"
        }
    }

    var studioSymbol: String {
        switch self {
        case .officialBuiltIn, .officialUserConfigured: "checkmark.seal.fill"
        case .communitySigned: "signature"
        case .userTrusted: "person.badge.shield.checkmark.fill"
        }
    }

    var studioColor: Color {
        switch self {
        case .officialBuiltIn, .officialUserConfigured: StudioPalette.mint
        case .communitySigned: StudioPalette.cyan
        case .userTrusted: StudioPalette.amber
        }
    }
}

extension DownloadPublisherVerificationKind {
    var studioTitle: String {
        switch self {
        case .signedChecksumDigestPinnedByApplication: "Digest pinned from publisher-signed checksum metadata"
        case .signedChecksumManifest: "Publisher-signed checksum manifest"
        case .checksumOnly: "Publisher checksum without signature evidence"
        }
    }

    var studioSymbol: String {
        switch self {
        case .signedChecksumDigestPinnedByApplication, .signedChecksumManifest: "checkmark.seal.fill"
        case .checksumOnly: "number"
        }
    }
}

extension MachineArchitecture {
    var studioTitle: String {
        switch self {
        case .x86_64: "x86-64"
        case .arm64: "Arm64"
        case .i386: "i386"
        case .unknown: "Unknown architecture"
        }
    }
}
