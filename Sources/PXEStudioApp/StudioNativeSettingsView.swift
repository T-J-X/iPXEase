import AppKit
import PXECore
import SwiftUI

struct StudioSettingsView: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @AppStorage("PXEStudio.hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @AppStorage("PXEStudio.onboardingStep") private var onboardingStep = 0
    @State private var selection: SettingsSection = .general
    @State private var isConfirmingHelperRemoval = false
    @State private var sourcePendingRemoval: StudioLibrarySource?
    private let buildInfo = StudioBuildInfo()

    private enum SettingsSection: String, CaseIterable, Identifiable {
        case general = "General"
        case storage = "Storage"
        case network = "Network"
        case downloads = "Downloads"
        case recipes = "Recipe Packs"
        case security = "Security"
        case updates = "Updates"
        case appearance = "Appearance"
        case advanced = "Advanced"
        case about = "About & Licences"

        var id: String { rawValue }

        var symbol: String {
            switch self {
            case .general: "gearshape"
            case .storage: "externaldrive"
            case .network: "network"
            case .downloads: "arrow.down.circle"
            case .recipes: "shippingbox"
            case .security: "lock.shield"
            case .updates: "arrow.trianglehead.2.clockwise.rotate.90"
            case .appearance: "circle.lefthalf.filled"
            case .advanced: "slider.horizontal.3"
            case .about: "info.circle"
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Application") {
                    settingsRow(.general)
                    settingsRow(.storage)
                    settingsRow(.appearance)
                }
                Section("Boot service") {
                    settingsRow(.network)
                    settingsRow(.downloads)
                    settingsRow(.recipes)
                    settingsRow(.security)
                }
                Section("Support") {
                    settingsRow(.updates)
                    settingsRow(.advanced)
                    settingsRow(.about)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 220)
        } detail: {
            Group {
                switch selection {
                case .general: generalSettings
                case .storage: storageSettings
                case .network: networkSettings
                case .downloads: downloadsSettings
                case .recipes: recipeSettings
                case .security: securitySettings
                case .updates: updateSettings
                case .appearance: appearanceSettings
                case .advanced: advancedSettings
                case .about: aboutSettings
                }
            }
            .navigationTitle(selection.rawValue)
        }
        .navigationSplitViewStyle(.balanced)
        .confirmationDialog(
            "Remove this library source?",
            isPresented: Binding(
                get: { sourcePendingRemoval != nil },
                set: { if !$0 { sourcePendingRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Remove Source", role: .destructive) {
                if let sourcePendingRemoval {
                    model.removeLibrarySource(sourcePendingRemoval.id)
                }
                sourcePendingRemoval = nil
            }
            Button("Cancel", role: .cancel) { sourcePendingRemoval = nil }
        } message: {
            Text("PXE Studio removes the saved folder grant and discovered-source records. It does not delete files in the folder.")
        }
    }

    private var generalSettings: some View {
        Form {
            Section("App behavior") {
                Toggle("Show PXE Studio in the menu bar", isOn: binding(\.showMenuBarItem))
                LabeledContent("Crash diagnostics", value: "Off · not configured")
                Text("Closing the main window keeps the menu-bar service running. Quitting PXE Studio stops all listeners and temporary shares.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Unavailable capability") {
                Text("Anonymous crash sharing stays off until a production privacy policy, transport, retention policy, and explicit consent flow exist.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var storageSettings: some View {
        Form {
            Section("Managed library") {
                LabeledContent("Location") {
                    Text(model.libraryLocation)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
                LabeledContent("Stored images") {
                    Text(ByteCountFormatter.string(fromByteCount: model.snapshot.libraryBytes, countStyle: .file))
                        .monospacedDigit()
                }
                LabeledContent("Ownership", value: "Managed by privileged helper")
            }

            Section("Library sources") {
                if model.librarySourcesAreStale, let failure = model.librarySourceFailure {
                    VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                        Label("Showing the last known source listing", systemImage: "clock.badge.exclamationmark")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(StudioPalette.amber)
                        Text(failure.message)
                            .font(.caption)
                        Text(failure.recoverySuggestion)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if failure.isRetryable {
                            Button("Retry source refresh") { model.refreshLibrarySources() }
                                .disabled(model.isRefreshingLibrarySources)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                if model.librarySources.isEmpty {
                    Text(model.librarySourcesAreStale
                         ? "No cached library sources are available. The current helper state is unknown."
                         : "No library source directories are configured.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.librarySources) { source in
                        VStack(alignment: .leading, spacing: StudioSpacing.small) {
                            HStack {
                                Text(source.name).font(.headline)
                                Spacer()
                                StudioStatusPill(
                                    text: source.availability.rawValue,
                                    symbol: source.availability == .available ? "checkmark.seal.fill" : "exclamationmark.triangle.fill",
                                    color: source.availability.toneColor
                                )
                            }
                            Text(source.folderDisplayHint)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if let errorMessage = source.errorMessage, !errorMessage.isEmpty {
                                Text(errorMessage)
                                    .font(.caption)
                                    .foregroundStyle(StudioPalette.rose)
                            }
                            if let code = source.errorCode {
                                Text("Error code: \(code)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            HStack(spacing: StudioSpacing.large) {
                                Toggle("Scan source", isOn: Binding(
                                    get: { source.isEnabled },
                                    set: { model.setLibrarySourceEnabled(source.id, enabled: $0) }
                                ))
                                Toggle("Include subfolders", isOn: Binding(
                                    get: { source.isRecursive },
                                    set: { model.setLibrarySourceRecursive(source.id, recursive: $0) }
                                ))
                            }
                            .toggleStyle(.switch)
                            .disabled(model.isLibrarySourceOperationRunning(source.id))
                            Text(source.isRecursive
                                 ? "Reconciliation includes safe regular ISO files in subfolders."
                                 : "Reconciliation is limited to ISO files immediately inside this folder.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            HStack {
                                Button("Scan now") { model.scanLibrarySource(source.id) }
                                    .disabled(model.isLibrarySourceOperationRunning(source.id) || !model.canRunManualScan || !source.isEnabled)
                                Button(source.bookmarkIsStale ? "Repair bookmark" : "Replace folder") {
                                    chooseLibrarySourceFolder(replacing: source.id)
                                }
                                .disabled(model.isLibrarySourceOperationRunning(source.id))
                                Button("Remove", role: .destructive) { sourcePendingRemoval = source }
                                    .disabled(model.isLibrarySourceOperationRunning(source.id))
                            }
                            .buttonStyle(.bordered)
                        }
                        Divider()
                    }
                }
                Button("Add library source…") {
                    chooseLibrarySourceFolder()
                }
                .disabled(!model.usesPrivilegedService || !model.canBeginPrivilegedOperation)
            }
            StudioLibraryOrganizationSettings()
            Section {
                Text("Changing the managed-library location is not part of the current helper contract. PXE Studio never serves files outside this library.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { model.refreshLibrarySources() }
    }

    private var networkSettings: some View {
        Form {
            Section("Server binding") {
                Picker("Interface", selection: interfaceSelection) {
                    if model.availableInterfaces.isEmpty {
                        Text("No active wired IPv4 interface").tag("")
                    }
                    ForEach(model.availableInterfaces) { interface in
                        Text(interface.menuTitle).tag(interface.name)
                    }
                }
                TextField("IPv4 address", text: binding(\.serverAddress)).font(.body.monospaced())
                TextField("HTTP port", value: binding(\.httpPort), format: .number).font(.body.monospaced())
                LabeledContent("Address allocation", value: "Router only (ProxyDHCP)")
            }
            .disabled(model.isOnline)

            Section {
                Label(
                    model.isOnline ? "Binding settings are locked while the server is online." : "ProxyDHCP is the only supported addressing mode.",
                    systemImage: model.isOnline ? "lock.fill" : "checkmark.shield.fill"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var downloadsSettings: some View {
        Form {
            Section("Official images") {
                if let failure = model.downloadFailure,
                   !model.downloadListing.providers.isEmpty {
                    Label("Showing last-known download data: \(failure)", systemImage: "clock.badge.exclamationmark")
                        .font(.caption)
                        .foregroundStyle(StudioPalette.amber)
                }
                if model.isRefreshingDownloads, model.downloadListing.providers.isEmpty {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("Loading signed provider manifests…").foregroundStyle(.secondary)
                    }
                } else if model.downloadListing.providers.isEmpty {
                    ContentUnavailableView(
                        "Official downloads unavailable",
                        systemImage: "arrow.down.circle",
                        description: Text(model.downloadFailure ?? "Enable the helper, establish the management owner, and refresh.")
                    )
                } else {
                    ForEach(model.downloadListing.providers, id: \.providerID) { provider in
                        ForEach(provider.artifacts) { artifact in
                            downloadArtifactRow(provider: provider, artifact: artifact)
                        }
                    }
                }
            }

            Section("Activity") {
                if model.downloadListing.jobs.isEmpty {
                    Text("No download history yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.downloadListing.jobs.sorted(by: { $0.createdAt > $1.createdAt })) { job in
                        downloadJobRow(job)
                    }
                }
            }

            Section("Verification policy") {
                HStack {
                    Button("Refresh") { model.refreshDownloads() }
                        .disabled(model.isRefreshingDownloads)
                    if model.isRefreshingDownloads {
                        ProgressView().controlSize(.small)
                    }
                    Spacer()
                    Text("Revision \(model.downloadListing.revision)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Text("Downloads use credential-free HTTPS, bounded managed staging, strong ETag resume, exact byte counts, SHA-256 verification, and publisher-signature provenance. Unverified bytes never enter the Image Library.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .task {
            await model.refreshDownloads()
            while !Task.isCancelled {
                let hasActiveWork = model.downloadListing.jobs.contains { !$0.state.isTerminal && $0.state != .paused }
                try? await Task.sleep(for: .seconds(hasActiveWork ? 1 : 5))
                guard !Task.isCancelled else { return }
                await model.refreshDownloads()
            }
        }
    }

    @ViewBuilder
    private func downloadArtifactRow(
        provider: PXECore.DownloadProviderManifest,
        artifact: PXECore.DownloadProviderArtifact
    ) -> some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                    Text(artifact.displayName).font(StudioTypography.sectionTitle)
                    Text("\(artifact.architecture.rawValue) · \(ByteCountFormatter.string(fromByteCount: artifact.byteCount, countStyle: .file))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Label("Official", systemImage: "checkmark.seal.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(StudioPalette.mint)
            }

            Text(artifact.releaseNotes)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            HStack {
                Text(provider.publisher)
                Text("SHA-256 \(artifact.sha256.prefix(12))…")
                    .font(.caption.monospaced())
                if let licenseURL = artifact.licenseURL {
                    Link("Licence", destination: licenseURL)
                }
                Spacer()
                Button("Download Only") {
                    model.createDownload(provider: provider, artifact: artifact, automaticallyImport: false)
                }
                Button("Download & Import") {
                    model.createDownload(provider: provider, artifact: artifact, automaticallyImport: true)
                }
                .buttonStyle(.borderedProminent)
            }
            .font(.caption)
            .disabled(model.isDownloadOperationRunning(artifact.id) || artifact.requiresUserInteraction)
        }
        .padding(.vertical, StudioSpacing.xSmall)
    }

    @ViewBuilder
    private func downloadJobRow(_ job: PXECore.DownloadJob) -> some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                    Text(job.artifactDisplayName).font(StudioTypography.sectionTitle)
                    Text(job.destinationMode == .managedLibrary ? "Managed library" : "Download only")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(downloadStateTitle(job.state))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(downloadStateColor(job.state))
            }

            if !job.state.isTerminal || job.state == .completed {
                ProgressView(
                    value: Double(job.receivedByteCount),
                    total: Double(max(job.expectedByteCount, 1))
                )
                .accessibilityLabel("Download progress")
                Text("\(ByteCountFormatter.string(fromByteCount: job.receivedByteCount, countStyle: .file)) of \(ByteCountFormatter.string(fromByteCount: job.expectedByteCount, countStyle: .file))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            if let failure = job.failureMessage {
                Label(failure, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(StudioPalette.amber)
            } else if let latest = job.events.last?.message {
                Text(latest)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                if job.verificationState == .verified {
                    Label("SHA-256 verified", systemImage: "checkmark.shield.fill")
                        .foregroundStyle(StudioPalette.mint)
                } else if job.receivedByteCount > 0, let etag = job.etag {
                    Label("Resumable \(etag)", systemImage: "arrow.clockwise")
                        .lineLimit(1)
                }
                Spacer()
                downloadControls(job)
            }
            .font(.caption)
        }
        .padding(.vertical, StudioSpacing.xSmall)
    }

    @ViewBuilder
    private func downloadControls(_ job: PXECore.DownloadJob) -> some View {
        Group {
            switch job.state {
            case .queued, .preflighting, .downloading:
                Button("Pause") { model.controlDownload(job, action: .pause) }
                Button("Cancel", role: .destructive) {
                    model.controlDownload(job, action: .cancel, keepReusablePartial: true)
                }
            case .verifying, .importing:
                Text("Finalizing verified content…")
                    .foregroundStyle(.secondary)
            case .paused, .interrupted:
                Button("Resume") { model.controlDownload(job, action: .resume) }
                Button("Cancel", role: .destructive) {
                    model.controlDownload(job, action: .cancel, keepReusablePartial: true)
                }
            case .failed, .cancelled:
                Button("Retry") { model.controlDownload(job, action: .retry) }
                Button("Remove History", role: .destructive) {
                    model.controlDownload(job, action: .removeHistory)
                }
            case .completed:
                Button("Remove History", role: .destructive) {
                    model.controlDownload(job, action: .removeHistory)
                }
            }
        }
        .disabled(model.isDownloadOperationRunning(job.id.uuidString))
    }

    private func downloadStateTitle(_ state: PXECore.DownloadJobState) -> String {
        switch state {
        case .preflighting: "Checking space"
        case .downloading: "Downloading"
        case .verifying: "Verifying"
        case .importing: "Importing"
        default: state.rawValue.capitalized
        }
    }

    private func downloadStateColor(_ state: PXECore.DownloadJobState) -> Color {
        switch state {
        case .completed: StudioPalette.mint
        case .failed, .cancelled, .interrupted: StudioPalette.amber
        default: .secondary
        }
    }

    private var recipeSettings: some View {
        Form {
            Section("Installed packs") {
                if let failure = model.recipePackFailure,
                   !model.recipePackListing.records.isEmpty {
                    Label("Showing last-known recipe packs: \(failure)", systemImage: "clock.badge.exclamationmark")
                        .font(.caption)
                        .foregroundStyle(StudioPalette.amber)
                }
                if model.isRefreshingRecipePacks, model.recipePackListing.records.isEmpty {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("Loading verified recipe packs…").foregroundStyle(.secondary)
                    }
                } else if model.recipePackListing.records.isEmpty {
                    ContentUnavailableView(
                        "No recipe packs available",
                        systemImage: "shippingbox",
                        description: Text(model.recipePackFailure ?? "Enable the helper and establish the management owner, then refresh.")
                    )
                } else {
                    ForEach(model.recipePackListing.records) { record in
                        recipePackRow(record)
                    }
                }
            }

            Section("Management") {
                HStack {
                    Button("Install Signed Pack…") { chooseRecipePack() }
                        .disabled(model.helperStatus != .enabled || !model.canBeginPrivilegedOperation)
                    Button("Refresh") { model.refreshRecipePacks() }
                        .disabled(model.isRefreshingRecipePacks)
                    if model.recipePackListing.previous != nil {
                        Button("Roll Back", role: .destructive) { model.rollbackRecipePack() }
                            .disabled(model.isRecipePackOperationRunning("rollback"))
                    }
                    Spacer()
                    Text("Revision \(model.recipePackListing.revision)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Text("PXE Studio accepts only bounded declarative packs whose canonical manifest, publisher signature, compatibility range, fixtures, and support-asset hashes all verify. Activating a pack republishes boot scripts and demotes images that no longer satisfy an exact Ready recipe.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { model.refreshRecipePacks() }
    }

    @ViewBuilder
    private func recipePackRow(_ record: PXECore.RecipePackRecord) -> some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                    Text(record.packID).font(StudioTypography.sectionTitle)
                    Text("Version \(record.version.description) · \(record.publisherID)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(record.state.rawValue.capitalized)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(record.state == .active ? StudioPalette.mint : .secondary)
            }

            Text(record.releaseNotes)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            HStack {
                Label("\(record.recipeCount) recipes", systemImage: "list.bullet.rectangle")
                Label(record.trustPolicy == .pinnedPublisherKey ? "Pinned Ed25519" : "Application sealed", systemImage: "checkmark.seal.fill")
                if record.supportAssetCount > 0 {
                    Label(
                        ByteCountFormatter.string(fromByteCount: record.supportAssetBytes, countStyle: .file),
                        systemImage: "doc.zipper"
                    )
                }
                Spacer()
                if record.state == .installed {
                    Button("Activate") { model.activateRecipePack(record) }
                        .disabled(model.isRecipePackOperationRunning(record.id) || !model.canBeginPrivilegedOperation)
                    Button("Remove", role: .destructive) { model.removeRecipePack(record) }
                        .disabled(model.isRecipePackOperationRunning(record.id) || !model.canBeginPrivilegedOperation)
                } else if record.state == .previous {
                    Button("Roll Back") { model.rollbackRecipePack() }
                        .disabled(model.isRecipePackOperationRunning("rollback") || !model.canBeginPrivilegedOperation)
                }
            }
            .font(.caption)
        }
        .padding(.vertical, StudioSpacing.xSmall)
    }

    private var securitySettings: some View {
        Form {
            Section("Privileged helper") {
                LabeledContent("Status", value: model.helperStatusTitle)
                LabeledContent("Service mode", value: model.serviceModeDescription)
                StudioHelperApprovalControl()
                Text("Registration and server start are separate explicit actions. Launching the GUI never opens a listener.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if model.helperStatus == .enabled {
                    HStack {
                        Button("Repair Registration") { model.repairHelper() }
                            .disabled(!model.canRepairHelper)
                            .help(model.canRepairHelper ? "Re-register the stopped helper" : "Stop services and wait for all active work before repair")
                        Button("Remove Privileged Helper", role: .destructive) {
                            isConfirmingHelperRemoval = true
                        }
                        .disabled(!model.canUnregisterHelper)
                        .help(model.canUnregisterHelper ? "Unregister the stopped helper" : "Stop services and wait for all active work before removal")
                    }
                }
                if let operationTitle = model.helperOperationTitle {
                    Label(
                        operationTitle,
                        systemImage: model.isMaintainingHelper ? "progress.indicator" : "exclamationmark.triangle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(
                        model.helperOperationState == .awaitingApproval
                            ? StudioPalette.amber
                            : .secondary
                    )
                }
            }
            Section("Management owner") {
                Text("Claim a machine-wide management owner before running privileged catalog mutations.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Text("Status")
                    Spacer()
                    Text(model.hasManagementOwner ? "Established" : "Not established")
                        .foregroundStyle(
                            model.hasManagementOwner
                                ? StudioPalette.mint
                                : StudioPalette.amber
                        )
                }
                Button(model.hasManagementOwner ? "Reclaim management owner" : "Claim management owner") {
                    model.claimManagementOwner()
                }
                .disabled(!model.usesPrivilegedService || model.helperStatus != .enabled || model.isClaimingManagementOwner || !model.canBeginPrivilegedOperation)
                .help(model.helperStatus != .enabled ? "Enable and approve the privileged helper first." : "Establish local machine ownership for destructive operations.")
            }
            Section("Network safety") {
                Label("ProxyDHCP only", systemImage: "checkmark.shield.fill")
                Label("Managed-library content root", systemImage: "folder.badge.gearshape")
                Label("Explicit Start and Stop", systemImage: "power")
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(
            "Remove the privileged helper?",
            isPresented: $isConfirmingHelperRemoval,
            titleVisibility: .visible
        ) {
            Button("Remove Helper", role: .destructive) { model.unregisterHelper() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("PXE Studio will unregister the stopped helper. Your managed library and imported images are retained.")
        }
    }

    private var updateSettings: some View {
        Form {
            Section("Secure updates") {
                LabeledContent("Update checks", value: model.updateState.title)
                LabeledContent("Release channel", value: buildInfo.releaseChannel)
                LabeledContent("Current version", value: buildInfo.version)
                LabeledContent("Build", value: buildInfo.build)
                if let feedHost = model.updateConfiguration.feedHost {
                    LabeledContent("HTTPS feed", value: feedHost)
                }
                Button("Check for Updates…") { model.checkForUpdates() }
                    .disabled(!model.canCheckForUpdates)
                    .help(model.updateCheckHelp)
                if model.canRetryUpdateInstallation {
                    Button("Retry Safe Installation") { model.retryUpdateInstallation() }
                        .help("Confirm the privileged service is stopped, then resume the paused installation.")
                }
                if let detail = model.updateState.detail {
                    Label(detail, systemImage: "exclamationmark.shield")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                Text(model.updateConfiguration.isConfigured
                    ? "Sparkle verifies each archive's Ed25519 signature from the HTTPS appcast. PXE services and active work must stop before a check can proceed."
                    : "Update checks remain disabled until a production HTTPS appcast and Ed25519 public key are configured. Active services must stop before the app and helper are replaced.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var appearanceSettings: some View {
        Form {
            Section("System appearance") {
                LabeledContent("Current appearance", value: colorScheme == .dark ? "Dark" : "Light")
                LabeledContent("Reduce Motion", value: reduceMotion ? "On" : "Off")
                LabeledContent("Reduce Transparency", value: reduceTransparency ? "On" : "Off")
                LabeledContent("Increase Contrast", value: contrast == .increased ? "On" : "Off")
            }
            Section {
                Text("PXE Studio follows macOS appearance and accessibility settings. Change them in System Settings → Appearance or Accessibility.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var advancedSettings: some View {
        Form {
            Section("Diagnostics") {
                LabeledContent("Service logging", value: "Helper-managed default")
                Button("Copy Diagnostic Summary") { copyDiagnosticSummary() }
            }
            Section("Onboarding") {
                Button(hasCompletedOnboarding ? "Show Setup Assistant Again" : "Resume Setup Assistant") {
                    if hasCompletedOnboarding { onboardingStep = 0 }
                    hasCompletedOnboarding = false
                    model.isShowingOnboarding = true
                }
            }
            Section("Service adapter") {
                LabeledContent("Current mode", value: model.serviceModeDescription)
                LabeledContent("Snapshot revision", value: "\(model.snapshot.revision)")
            }
        }
        .formStyle(.grouped)
    }

    private var aboutSettings: some View {
        Form {
            Section("PXE Studio") {
                LabeledContent("Version", value: buildInfo.versionAndBuild)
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
        .formStyle(.grouped)
    }

    private func settingsRow(_ section: SettingsSection) -> some View {
        Label(section.rawValue, systemImage: section.symbol).tag(section)
    }

    private func futureContractSettings(title: String, detail: String, symbol: String) -> some View {
        Form {
            Section {
                VStack(spacing: StudioSpacing.medium) {
                    Image(systemName: symbol)
                        .font(.system(size: 28, weight: .medium))
                        .foregroundStyle(StudioPalette.indigo)
                        .accessibilityHidden(true)
                    Text(title).font(StudioTypography.sectionTitle)
                    Text(detail)
                        .font(StudioTypography.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 460)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, StudioSpacing.section)
            }
        }
        .formStyle(.grouped)
    }

    private func copyDiagnosticSummary() {
        let checks = model.snapshot.diagnostics.map { "[\($0.status.rawValue)] \($0.title): \($0.detail)" }
        let activity = model.snapshot.activity.map { "[Activity] \($0.title): \($0.detail)" }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString((checks + activity).joined(separator: "\n"), forType: .string)
    }

    private func binding<Value>(_ keyPath: ReferenceWritableKeyPath<StudioAppModel, Value>) -> Binding<Value> {
        Binding(get: { model[keyPath: keyPath] }, set: { model[keyPath: keyPath] = $0 })
    }

    private var interfaceSelection: Binding<String> {
        Binding(get: { model.interfaceName }, set: { model.selectNetworkInterface($0) })
    }

    private func chooseLibrarySourceFolder(replacing sourceID: UUID? = nil) {
        guard let window = NSApp.mainWindow ?? NSApp.windows.first(where: { $0.canBecomeMain }) else { return }
        let panel = NSOpenPanel()
        panel.title = sourceID == nil ? "Choose library source folder" : "Choose replacement source folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.resolvesAliases = true
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let folderURL = panel.url else { return }
            model.upsertLibrarySource(from: folderURL, replacing: sourceID)
        }
    }

    private func chooseRecipePack() {
        guard let window = NSApp.mainWindow ?? NSApp.windows.first(where: { $0.canBecomeMain }) else { return }
        let panel = NSOpenPanel()
        panel.title = "Install signed recipe pack"
        panel.message = "Choose a bounded .pxerecipepack archive. It will be verified before installation."
        panel.allowedContentTypes = [.pxeRecipePack]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = true
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            model.installRecipePack(from: url)
        }
    }
}
