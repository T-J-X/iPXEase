import AppKit
import PXECore
import SwiftUI

struct StudioDownloadsSettingsView: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var requestID = UUID()

    var body: some View {
        Form {
            Section("Download workspace") {
                downloadStatus
                if let listing = model.downloadSettingsListing {
                    LabeledContent("Installed providers", value: "\(listing.providers.count)")
                    LabeledContent(
                        "Catalog images",
                        value: "\(StudioDownloadCatalogPresentation.itemCount(in: listing.providers))"
                    )
                    LabeledContent("Download history", value: "\(listing.jobs.count)")
                }

                Button("Open Downloads", systemImage: "arrow.down.circle", action: openDownloads)
                    .accessibilityIdentifier(StudioControlID.Settings.openDownloads)

                Text("Catalog browsing, verified downloads, automatic import choice, transfer controls, and history now live in the main Downloads workspace.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Provider configuration") {
                Text("Use Add Custom Source in Downloads to configure a direct HTTPS ISO. IPXease requires provenance, exact byte size, SHA-256, architecture, and an explicit redirect allowlist; a URL alone is never accepted.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Verification policy") {
                Text("Downloads use HTTPS without credentials. Resume checks the saved file size and requires a matching strong ETag from the source. If either check fails, the download starts again. IPXease checks the final byte count and SHA-256 before import. For a custom source, verify the publisher independently.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .task(id: requestID) { await model.refreshDownloadsForSettings() }
    }

    @ViewBuilder
    private var downloadStatus: some View {
        let hasCounts = model.downloadsHaveUsableSnapshot
        let availability = model.downloadSettingsRefreshAvailability
        if model.isRefreshingDownloads {
            ProgressView(hasCounts ? "Refreshing last-known download counts…" : "Loading download catalog…")
                .controlSize(.small)
                .accessibilityIdentifier(StudioControlID.Settings.downloadStatus)
        } else if let failure = model.downloadFailure {
            StudioNotice(
                title: hasCounts ? "Showing last-known download counts" : "Download catalog unavailable",
                detail: failure,
                symbol: "exclamationmark.triangle",
                tint: StudioPalette.amber,
                actionTitle: "Retry",
                action: {
                    if model.downloadSettingsRefreshAvailability.isEnabled { requestID = UUID() }
                },
                actionAccessibilityIdentifier: StudioControlID.Settings.retryDownloads,
                actionAvailability: availability
            )
        } else if !hasCounts {
            Text(availability.disabledReason ?? "Waiting for the download catalog…")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(StudioControlID.Settings.downloadStatus)
        }
    }

    private func openDownloads() {
        model.navigate(to: .downloads)
        if !StudioMainWindowFocus.activateExistingWorkspace() {
            openWindow(id: "main")
            NSApp.activate()
        }
    }
}

struct StudioUserTrustedDownloadSourceRow: View {
    let provider: DownloadProviderManifest
    let isReferencedByHistory: Bool
    let isBusy: Bool
    let authorityFailure: String?
    let onRemove: () -> Void

    private var artifact: DownloadProviderArtifact? { provider.artifacts.first }
    private var source: DownloadProviderSource? { artifact?.sources.first }

    private var removalFailure: String? {
        if isReferencedByHistory {
            return "Remove all download jobs and history for this source before removing the source."
        }
        if isBusy { return "Wait for the current source operation to finish." }
        return authorityFailure
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.medium) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: StudioSpacing.medium) {
                    titleBlock
                    Spacer(minLength: StudioSpacing.medium)
                    StudioStatusPill(
                        text: "Local trust only",
                        symbol: "person.badge.shield.checkmark.fill",
                        color: StudioPalette.amber
                    )
                }
                VStack(alignment: .leading, spacing: StudioSpacing.small) {
                    titleBlock
                    StudioStatusPill(
                        text: "Local trust only",
                        symbol: "person.badge.shield.checkmark.fill",
                        color: StudioPalette.amber
                    )
                }
            }

            Text("Exact size and SHA-256 are enforced. Publisher identity and authenticity are not verified by IPXease for this source.")
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: StudioSpacing.medium) { sourceDetails }
                VStack(alignment: .leading, spacing: StudioSpacing.xSmall) { sourceDetails }
            }
            .font(StudioTypography.caption)

            HStack {
                if let removalFailure {
                    Label(removalFailure, systemImage: "info.circle")
                        .font(StudioTypography.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: StudioSpacing.small)
                Button("Remove Source…", role: .destructive, action: onRemove)
                    .studioControlAvailability(
                        removalFailure.map(StudioControlAvailability.disabled)
                            ?? .enabled("Remove this user-configured source after confirmation.")
                    )
                    .accessibilityIdentifier(
                        StudioControlID.Downloads.source("remove", id: provider.providerID)
                    )
            }
        }
        .padding(.vertical, StudioSpacing.xSmall)
        .accessibilityElement(children: .contain)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
            Text(provider.displayName).font(StudioTypography.sectionTitle)
            Text(artifact?.filename ?? provider.providerID)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var sourceDetails: some View {
        if let source {
            Label(source.url.host ?? "HTTPS source", systemImage: "link")
                .help(source.url.absoluteString)
        }
        Link(destination: provider.provenance) {
            Label("Provenance", systemImage: "doc.text.magnifyingglass")
        }
        .accessibilityIdentifier(
            StudioControlID.Downloads.source("provenance", id: provider.providerID)
        )
        if let artifact {
            Label(
                "SHA-256 \(artifact.sha256.prefix(12))…",
                systemImage: "number"
            )
            Label(
                ByteCountFormatter.string(fromByteCount: artifact.byteCount, countStyle: .file),
                systemImage: "externaldrive"
            )
        }
    }
}

struct StudioUserTrustedDownloadSourceEditor: View {
    @Environment(\.dismiss) private var dismiss

    @State private var displayName = ""
    @State private var sourceURLText = ""
    @State private var provenanceURLText = ""
    @State private var filename = ""
    @State private var exactByteCountText = ""
    @State private var sha256 = ""
    @State private var redirectHostsText = ""
    @State private var architecture: MachineArchitecture = .x86_64
    @State private var family: OperatingSystemFamily = .custom
    @State private var supportsRangeRequests = true
    @State private var confirmsLocalUserTrust = false
    @State private var attemptedSave = false
    @State private var isSaving = false
    @State private var validationMessage: String?

    let expectedRevision: UInt64
    let onSave: @MainActor (UserTrustedDownloadSourceInstallRequest) async -> Bool

    private var selectableArchitectures: [MachineArchitecture] {
        MachineArchitecture.allCases.filter { $0 != .unknown }
    }

    private var selectableFamilies: [OperatingSystemFamily] {
        OperatingSystemFamily.allCases.filter { $0 != .unknown }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("ISO source") {
                    TextField("Display name", text: $displayName)
                        .accessibilityIdentifier(StudioControlID.Downloads.SourceEditor.name)
                    TextField("Direct HTTPS ISO URL", text: $sourceURLText)
                        .accessibilityIdentifier(StudioControlID.Downloads.SourceEditor.url)
                    TextField("HTTPS provenance page", text: $provenanceURLText)
                        .accessibilityIdentifier(StudioControlID.Downloads.SourceEditor.provenance)
                    TextField("Filename override (optional)", text: $filename)
                        .accessibilityIdentifier(StudioControlID.Downloads.SourceEditor.filename)
                    Text("URLs must be credential-free HTTPS without query strings or fragments. The source must resolve to an ISO filename unless an override is supplied.")
                        .font(StudioTypography.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Integrity") {
                    TextField("Exact byte count", text: $exactByteCountText)
                        .font(.body.monospacedDigit())
                        .accessibilityIdentifier(StudioControlID.Downloads.SourceEditor.byteCount)
                    TextField("SHA-256 (64 lowercase hexadecimal characters)", text: $sha256)
                        .font(.body.monospaced())
                        .accessibilityIdentifier(StudioControlID.Downloads.SourceEditor.sha256)
                    TextField("Allowed redirect hosts (comma or line separated)", text: $redirectHostsText)
                        .accessibilityIdentifier(StudioControlID.Downloads.SourceEditor.redirectHosts)
                    Text("The source host must be present in the explicit redirect allowlist. Add a CDN host only when you have verified that redirect target.")
                        .font(StudioTypography.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Media") {
                    Picker("Architecture", selection: $architecture) {
                        ForEach(selectableArchitectures, id: \.self) { value in
                            Text(value.studioTitle).tag(value)
                        }
                    }
                    .accessibilityIdentifier(StudioControlID.Downloads.SourceEditor.architecture)
                    Picker("Operating system", selection: $family) {
                        ForEach(selectableFamilies, id: \.self) { value in
                            Text(value.studioTitle).tag(value)
                        }
                    }
                    .accessibilityIdentifier(StudioControlID.Downloads.SourceEditor.operatingSystem)
                    Toggle("Source supports safe range requests", isOn: $supportsRangeRequests)
                        .accessibilityIdentifier(StudioControlID.Downloads.SourceEditor.rangeRequests)
                }

                Section("Explicit local trust") {
                    Label(
                        "IPXease will verify the downloaded bytes against the size and SHA-256 you enter. It cannot establish that those values came from the software publisher.",
                        systemImage: "exclamationmark.shield.fill"
                    )
                    .foregroundStyle(StudioPalette.amber)
                    Toggle(
                        "I trust this source, provenance page, exact size, digest, and redirect policy",
                        isOn: $confirmsLocalUserTrust
                    )
                    .accessibilityIdentifier(StudioControlID.Downloads.SourceEditor.trustConfirmation)
                }

                if attemptedSave, let validationMessage {
                    Section {
                        Label(validationMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(StudioPalette.amber)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Add Custom Source")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .studioControlAvailability(
                            isSaving
                                ? .disabled("Wait for the source mutation to finish.")
                                : .enabled("Close without adding a source.")
                        )
                        .accessibilityIdentifier(StudioControlID.Downloads.SourceEditor.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Adding…" : "Add Source") { submit() }
                        .studioControlAvailability(sourceSaveAvailability)
                        .accessibilityIdentifier(StudioControlID.Downloads.SourceEditor.add)
                }
            }
            .onChange(of: sourceURLText) { oldValue, newValue in
                seedRedirectHost(from: newValue, replacingHostFrom: oldValue)
            }
        }
        .frame(minWidth: 540, idealWidth: 640, minHeight: 560, idealHeight: 680)
        .interactiveDismissDisabled(isSaving)
    }

    private func submit() {
        attemptedSave = true
        do {
            let request = try makeRequest()
            validationMessage = nil
            isSaving = true
            Task { @MainActor in
                let succeeded = await onSave(request)
                isSaving = false
                if succeeded { dismiss() }
            }
        } catch {
            validationMessage = error.localizedDescription
        }
    }

    private var sourceSaveAvailability: StudioControlAvailability {
        if isSaving { return .disabled("Wait for the source mutation to finish.") }
        if !confirmsLocalUserTrust {
            return .disabled("Confirm the explicit local-trust statement before adding this source.")
        }
        return .enabled("Validate the fields and add this exact source to the local catalog.")
    }

    private func makeRequest() throws -> UserTrustedDownloadSourceInstallRequest {
        let sourceText = sourceURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        let provenanceText = provenanceURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let sourceURL = URL(string: sourceText),
              let provenanceURL = URL(string: provenanceText),
              let exactByteCount = Int64(exactByteCountText.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw StudioUserTrustedSourceFormError.invalidURLOrSize
        }
        let hosts = redirectHostsText
            .components(separatedBy: CharacterSet(charactersIn: ",\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        let request = UserTrustedDownloadSourceInstallRequest(
            displayName: displayName.trimmingCharacters(in: .whitespacesAndNewlines),
            sourceURL: sourceURL,
            provenanceURL: provenanceURL,
            filename: filename.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            exactByteCount: exactByteCount,
            sha256: sha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            allowedRedirectHosts: hosts,
            architecture: architecture,
            family: family,
            supportsRangeRequests: supportsRangeRequests,
            confirmsLocalUserTrust: confirmsLocalUserTrust,
            expectedRevision: expectedRevision
        )
        try request.validate()
        return request
    }

    private func seedRedirectHost(from newURLText: String, replacingHostFrom oldURLText: String) {
        guard let newHost = URL(string: newURLText)?.host?.lowercased() else { return }
        let oldHost = URL(string: oldURLText)?.host?.lowercased()
        let current = redirectHostsText.trimmingCharacters(in: .whitespacesAndNewlines)
        if current.isEmpty || current == oldHost {
            redirectHostsText = newHost
        }
    }
}

private enum StudioUserTrustedSourceFormError: LocalizedError {
    case invalidURLOrSize

    var errorDescription: String? {
        switch self {
        case .invalidURLOrSize:
            "Enter valid HTTPS source and provenance URLs plus the ISO's exact byte count."
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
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

            DisclosureGroup("Release & verification details") {
                VStack(alignment: .leading, spacing: StudioSpacing.small) {
                    Text(verbatim: StudioBrand.displayDownloadNotes(artifact.releaseNotes, from: provider.trustTier))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    provenance
                    integrity
                    sourceCount
                    if let recipeID = artifact.compatibleRecipeID {
                        Label("Recipe hint: \(recipeID)", systemImage: "shippingbox")
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("downloads.recipeHint.\(recipeID)")
                            .help("This provider hint is not itself boot-readiness evidence; the imported image is validated separately.")
                    }
                }
                .padding(.top, StudioSpacing.small)
            }
            .font(StudioTypography.caption)
            .accessibilityIdentifier(StudioControlID.Downloads.artifact("details", id: artifact.id, provider: provider))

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
        .accessibilityLabel("Open verification source for \(artifact.displayName)")
        .accessibilityIdentifier(
            StudioControlID.Downloads.artifact("provenance", id: artifact.id, provider: provider)
        )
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
            artifact.sources.count == 1 ? "1 download endpoint" : "\(artifact.sources.count) download endpoints",
            systemImage: "point.3.connected.trianglepath.dotted"
        )
    }

    @ViewBuilder
    private var actions: some View {
        if artifact.requiresUserInteraction {
            Link("Open Publisher Site", destination: provider.provenance)
                .accessibilityLabel("Open Publisher Site for \(artifact.displayName)")
                .accessibilityIdentifier(
                    StudioControlID.Downloads.artifact("publisher", id: artifact.id, provider: provider)
                )
        } else {
            Button("Download Only", action: onDownloadOnly)
                .accessibilityLabel("Download Only, \(artifact.displayName)")
                .buttonStyle(.glass)
                .studioControlAvailability(
                    disabledReason.map(StudioControlAvailability.disabled)
                        ?? .enabled("Verify and retain the ISO in IPXease's managed downloads area.")
                )
                .accessibilityIdentifier(
                    StudioControlID.Downloads.artifact("downloadOnly", id: artifact.id, provider: provider)
                )

            Button("Download & Import", action: onDownloadAndImport)
                .accessibilityLabel("Download and Import, \(artifact.displayName)")
                .buttonStyle(.glassProminent)
                .tint(StudioPalette.primaryAction)
                .studioControlAvailability(
                    disabledReason.map(StudioControlAvailability.disabled)
                        ?? .enabled("Verify the ISO, then import it into the managed Image Library.")
                )
                .accessibilityIdentifier(
                    StudioControlID.Downloads.artifact("downloadAndImport", id: artifact.id, provider: provider)
                )
        }
    }

    private var artifactMetadata: String {
        [
            artifact.edition,
            artifact.variant == artifact.architecture.studioTitle ? nil : artifact.variant,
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
        case .explicitLocalUserTrustDigest: "Exact digest accepted under explicit local trust"
        }
    }

    var studioSymbol: String {
        switch self {
        case .signedChecksumDigestPinnedByApplication, .signedChecksumManifest: "checkmark.seal.fill"
        case .checksumOnly: "number"
        case .explicitLocalUserTrustDigest: "person.badge.shield.checkmark"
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

extension OperatingSystemFamily {
    var studioTitle: String {
        switch self {
        case .ubuntu: "Ubuntu"
        case .debian: "Debian"
        case .fedora: "Fedora"
        case .archLinux: "Arch Linux"
        case .windows: "Windows"
        case .custom: "Custom / other"
        case .unknown: "Unknown"
        }
    }
}
