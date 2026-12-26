import Foundation
import PXECore
import SwiftUI

struct StudioDownloadsView: View {
    @Environment(StudioAppModel.self) private var model
    @State private var searchText = ""
    @State private var isShowingSourceEditor = false
    @State private var sourcePendingRemoval: DownloadProviderManifest?
    @State private var historyPendingRemoval: DownloadJob?

    private var catalogItems: [StudioDownloadCatalogItem] {
        StudioDownloadCatalogPresentation.items(
            in: model.downloadListing.providers,
            matching: searchText
        )
    }

    private var downloadAuthorityFailure: String? {
        model.canManageDownloads ? nil : model.downloadManagementHelp
    }

    private var userTrustedProviders: [DownloadProviderManifest] {
        model.downloadListing.providers.filter {
            $0.trustTier == .userTrusted
                && $0.providerID.hasPrefix(UserTrustedDownloadSourceInstallRequest.providerIDPrefix)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.xLarge) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: StudioSpacing.large) {
                        pageHeader
                        Spacer(minLength: StudioSpacing.medium)
                        addSourceButton
                    }
                    VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                        pageHeader
                        addSourceButton
                    }
                }

                if let failure = model.downloadFailure,
                   !model.downloadListing.providers.isEmpty {
                    StudioNotice(
                        title: "Showing the last known catalog",
                        detail: failure,
                        symbol: "clock.badge.exclamationmark",
                        tint: StudioPalette.amber,
                        actionTitle: "Retry",
                        action: refresh,
                        actionAccessibilityIdentifier: StudioControlID.Downloads.refresh,
                        actionAvailability: downloadRefreshAvailability
                    )
                }

                if StudioDownloadCatalogPresentation.hasActiveTransfer(in: model.downloadListing.jobs) {
                    activitySection
                }
                catalogSection
                if !userTrustedProviders.isEmpty {
                    configuredSourcesSection
                }
                if !StudioDownloadCatalogPresentation.hasActiveTransfer(in: model.downloadListing.jobs) {
                    activitySection
                }

                DisclosureGroup("How download verification works") {
                    Text("IPXease checks the exact size and SHA-256 before importing a download. Custom sources require your explicit trust. Imported images appear in client boot menus only after their separate preparation and readiness checks pass.")
                        .font(StudioTypography.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, StudioSpacing.small)
                }
                .font(StudioTypography.caption)
            }
            .studioContentWidth()
            .padding(StudioSpacing.xLarge)
        }
        .task { await pollDownloads() }
        .sheet(isPresented: $isShowingSourceEditor) {
            StudioUserTrustedDownloadSourceEditor(
                expectedRevision: model.downloadListing.revision,
                onSave: model.installUserTrustedDownloadSource
            )
        }
        .confirmationDialog(
            "Remove custom source?",
            isPresented: Binding(
                get: { sourcePendingRemoval != nil },
                set: { if !$0 { sourcePendingRemoval = nil } }
            ),
            titleVisibility: .visible,
            presenting: sourcePendingRemoval
        ) { provider in
            Button("Remove Source", role: .destructive) {
                remove(provider)
            }
            .accessibilityIdentifier(StudioControlID.Downloads.confirmSourceRemoval)
            Button("Cancel", role: .cancel) { sourcePendingRemoval = nil }
                .accessibilityIdentifier(StudioControlID.Downloads.cancelSourceRemoval)
        } message: { provider in
            Text(StudioDownloadDestructiveCopy.sourceRemovalMessage(for: provider))
        }
        .confirmationDialog(
            "Remove download history?",
            isPresented: Binding(
                get: { historyPendingRemoval != nil },
                set: { if !$0 { historyPendingRemoval = nil } }
            ),
            titleVisibility: .visible,
            presenting: historyPendingRemoval
        ) { job in
            Button(
                StudioDownloadDestructiveCopy.historyRemovalTitle(for: job),
                role: .destructive
            ) {
                historyPendingRemoval = nil
                control(job, action: .removeHistory, keepReusablePartial: false)
            }
            .accessibilityIdentifier(StudioControlID.Downloads.confirmHistoryRemoval)
            Button("Cancel", role: .cancel) { historyPendingRemoval = nil }
                .accessibilityIdentifier(StudioControlID.Downloads.cancelHistoryRemoval)
        } message: { job in
            Text(StudioDownloadDestructiveCopy.historyRemovalMessage(for: job))
        }
    }

    private var pageHeader: some View {
        StudioPageHeader(
            title: "Downloads",
            subtitle: "Find installation media, verify it, and add it to your library.",
            symbol: StudioDestination.downloads.symbol,
            accessibilityIdentifier: "screen.downloads"
        )
    }

    private var addSourceButton: some View {
        Button("Add Custom Source…", systemImage: "link.badge.plus") {
            isShowingSourceEditor = true
        }
        .buttonStyle(.glass)
        .studioControlAvailability(model.downloadManagementControlAvailability)
        .accessibilityIdentifier(StudioControlID.Downloads.addSource)
    }

    private var configuredSourcesSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                StudioSectionHeader(
                    "Custom sources",
                    subtitle: "Sources you have added and explicitly trusted."
                )

                ForEach(Array(userTrustedProviders.enumerated()), id: \.element.providerID) { index, provider in
                    if index > 0 { Divider() }
                    StudioUserTrustedDownloadSourceRow(
                        provider: provider,
                        isReferencedByHistory: model.downloadListing.jobs.contains {
                            $0.providerID == provider.providerID
                        },
                        isBusy: model.isDownloadOperationRunning(
                            "source-remove:\(provider.providerID)"
                        ),
                        authorityFailure: downloadAuthorityFailure,
                        onRemove: { sourcePendingRemoval = provider }
                    )
                }

                if let downloadAuthorityFailure {
                    Label(downloadAuthorityFailure, systemImage: "info.circle")
                        .font(StudioTypography.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var catalogSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                StudioSectionHeader(
                    "Installation media",
                    subtitle: "Browse the available catalog or add a custom source.",
                    actionTitle: model.isRefreshingDownloads ? "Refreshing…" : "Refresh",
                    actionAccessibilityIdentifier: StudioControlID.Downloads.refresh,
                    actionAvailability: downloadRefreshAvailability,
                    action: refresh
                )

                if !model.downloadListing.providers.isEmpty {
                    TextField("Search installation media", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Search download catalog")
                        .accessibilityIdentifier(StudioControlID.Downloads.search)
                }

                if model.isRefreshingDownloads, model.downloadListing.providers.isEmpty {
                    HStack(spacing: StudioSpacing.small) {
                        ProgressView().controlSize(.small)
                        Text("Loading installation media…")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 150)
                } else if model.downloadListing.providers.isEmpty {
                    StudioEmptyState(
                        symbol: "arrow.down.circle",
                        title: "Download catalog unavailable",
                        detail: model.downloadFailure
                            ?? "Enable the helper, establish the management owner, and refresh the catalog.",
                        actionTitle: "Refresh",
                        action: refresh,
                        actionAccessibilityIdentifier: StudioControlID.Downloads.refresh,
                        actionAvailability: downloadRefreshAvailability
                    )
                } else if catalogItems.isEmpty {
                    StudioEmptyState(
                        symbol: "magnifyingglass",
                        title: "No matching media",
                        detail: "Try another product, version, edition, architecture, or provider name."
                    )
                } else {
                    ForEach(Array(catalogItems.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { Divider() }
                        StudioDownloadArtifactRow(
                            provider: item.provider,
                            artifact: item.artifact,
                            isBusy: model.isDownloadOperationRunning(item.artifact.id),
                            authorityFailure: downloadAuthorityFailure,
                            onDownloadOnly: { queue(item, automaticallyImport: false) },
                            onDownloadAndImport: { queue(item, automaticallyImport: true) }
                        )
                    }
                }

                HStack {
                    Text("\(catalogItems.count) of \(StudioDownloadCatalogPresentation.itemCount(in: model.downloadListing.providers)) images")
                    Spacer()
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
    }

    private var activitySection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                StudioSectionHeader(
                    "Downloads & history",
                    subtitle: "Current transfers and retained provenance from previous jobs."
                )

                if model.downloadListing.jobs.isEmpty {
                    Label("Your downloads appear here after you choose media from the catalog.", systemImage: "clock.arrow.circlepath")
                        .font(StudioTypography.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(Array(sortedJobs.enumerated()), id: \.element.id) { index, job in
                        if index > 0 { Divider() }
                        StudioDownloadJobRow(
                            job: job,
                            isBusy: model.isDownloadOperationRunning(job.id.uuidString),
                            authorityFailure: downloadAuthorityFailure,
                            isRevealingFile: model.revealingDownloadIDs.contains(job.id),
                            imageRevealAvailability: model.downloadedImageRevealAvailability(for: job.id),
                            onShowInFinder: {
                                Task { await model.showCompletedDownloadInFinder(job.id) }
                            },
                            onShowInLibrary: { model.showDownloadedImageInLibrary(job.id) },
                            onControl: { action, keepReusablePartial in
                                if action == .removeHistory {
                                    historyPendingRemoval = job
                                } else {
                                    control(job, action: action, keepReusablePartial: keepReusablePartial)
                                }
                            }
                        )
                    }
                }
            }
        }
    }

    private var sortedJobs: [DownloadJob] {
        model.downloadListing.jobs.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    private var downloadRefreshAvailability: StudioControlAvailability {
        model.isRefreshingDownloads
            ? .disabled("Wait for the current catalog refresh to finish.")
            : .enabled("Refresh provider manifests, transfer state, and retained download history.")
    }

    private func refresh() {
        model.refreshDownloads()
    }

    private func remove(_ provider: DownloadProviderManifest) {
        sourcePendingRemoval = nil
        Task { @MainActor in
            _ = await model.removeUserTrustedDownloadSource(providerID: provider.providerID)
        }
    }

    private func queue(_ item: StudioDownloadCatalogItem, automaticallyImport: Bool) {
        model.createDownload(
            provider: item.provider,
            artifact: item.artifact,
            automaticallyImport: automaticallyImport
        )
    }

    private func control(
        _ job: DownloadJob,
        action: DownloadJobControlAction,
        keepReusablePartial: Bool
    ) {
        model.controlDownload(
            job,
            action: action,
            keepReusablePartial: keepReusablePartial
        )
    }

    private func pollDownloads() async {
        await model.refreshDownloads()
        while !Task.isCancelled {
            let interval: Duration = StudioDownloadCatalogPresentation.hasActiveTransfer(
                in: model.downloadListing.jobs
            ) ? .seconds(1) : .seconds(5)
            try? await Task.sleep(for: interval)
            guard !Task.isCancelled else { return }
            await model.refreshDownloads()
        }
    }
}

enum StudioDownloadDestructiveCopy {
    static func sourceRemovalMessage(for provider: DownloadProviderManifest) -> String {
        "\(provider.displayName) will leave the catalog. Imported images are retained. This source cannot be removed until its history is cleared; removing Download Only history also deletes that job's retained ISO file."
    }

    static func historyRemovalTitle(for job: DownloadJob) -> String {
        job.completedRelativePath == nil ? "Remove History" : "Delete ISO & Remove History"
    }

    static func historyRemovalMessage(for job: DownloadJob) -> String {
        if job.completedRelativePath != nil {
            return "This permanently deletes the verified Download Only ISO retained for \(job.artifactDisplayName) and removes its history. Any separately imported Image Library item is retained."
        }
        return "This removes the \(job.artifactDisplayName) job record and any job-owned partial file. Any imported Image Library item is retained."
    }
}

struct StudioDownloadCatalogItem: Identifiable, Sendable {
    let provider: DownloadProviderManifest
    let artifact: DownloadProviderArtifact

    var id: String { "\(provider.providerID)/\(artifact.id)" }
}

enum StudioDownloadCatalogPresentation {
    static func items(
        in providers: [DownloadProviderManifest],
        matching query: String
    ) -> [StudioDownloadCatalogItem] {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return providers
            .flatMap { provider in
                provider.artifacts.map {
                    StudioDownloadCatalogItem(provider: provider, artifact: $0)
                }
            }
            .filter { item in
                guard !normalizedQuery.isEmpty else { return true }
                let searchable = [
                    item.provider.displayName,
                    item.provider.publisher,
                    item.artifact.displayName,
                    item.artifact.product,
                    item.artifact.version,
                    item.artifact.edition,
                    item.artifact.variant,
                    item.artifact.architecture.rawValue,
                    item.artifact.family.rawValue,
                ].compactMap { $0 }
                return searchable.contains {
                    $0.localizedCaseInsensitiveContains(normalizedQuery)
                }
            }
            .sorted { lhs, rhs in
                let providerOrder = lhs.provider.displayName.localizedStandardCompare(rhs.provider.displayName)
                if providerOrder != .orderedSame { return providerOrder == .orderedAscending }
                let productOrder = lhs.artifact.product.localizedStandardCompare(rhs.artifact.product)
                if productOrder != .orderedSame { return productOrder == .orderedAscending }
                let versionOrder = lhs.artifact.version.compare(
                    rhs.artifact.version,
                    options: [.caseInsensitive, .numeric]
                )
                if versionOrder != .orderedSame { return versionOrder == .orderedDescending }
                return lhs.artifact.displayName.localizedStandardCompare(rhs.artifact.displayName) == .orderedAscending
            }
    }

    static func itemCount(in providers: [DownloadProviderManifest]) -> Int {
        providers.reduce(into: 0) { count, provider in
            count += provider.artifacts.count
        }
    }

    static func hasActiveTransfer(in jobs: [DownloadJob]) -> Bool {
        jobs.contains { job in
            switch job.state {
            case .queued, .preflighting, .downloading, .verifying, .importing:
                true
            case .paused, .completed, .failed, .cancelled, .interrupted:
                false
            }
        }
    }
}
