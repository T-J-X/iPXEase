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
                StudioPageHeader(
                    title: "Downloads",
                    subtitle: "Installation media from installed catalogs, verified before use.",
                    symbol: StudioDestination.downloads.symbol,
                    accessibilityIdentifier: "screen.downloads"
                )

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

                configuredSourcesSection
                catalogSection
                activitySection

                StudioNotice(
                    title: "Verification is separate from boot readiness",
                    detail: "PXEase downloads into private managed staging, checks the provider's exact size and SHA-256 metadata, and imports only verified bytes. An imported image is advertised to PXE clients only after its own recipe and readiness checks pass.",
                    symbol: "checkmark.shield.fill",
                    tint: StudioPalette.mint
                )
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

    private var configuredSourcesSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                StudioSectionHeader(
                    "Custom sources",
                    subtitle: "Add a credential-free HTTPS ISO only with exact integrity metadata and an explicit local trust decision.",
                    actionTitle: "Add Custom Source…",
                    actionAccessibilityIdentifier: StudioControlID.Downloads.addSource,
                    actionAvailability: model.downloadManagementControlAvailability,
                    action: { isShowingSourceEditor = true }
                )

                if userTrustedProviders.isEmpty {
                    StudioEmptyState(
                        symbol: "link.badge.plus",
                        title: "No user-configured sources",
                        detail: "The built-in catalog remains available below. Add a source when you have its provenance page, exact byte count, SHA-256, and redirect hosts."
                    )
                } else {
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
                    "Provider catalog",
                    subtitle: "Every version exposed by the currently installed provider manifests.",
                    actionTitle: model.isRefreshingDownloads ? "Refreshing…" : "Refresh",
                    actionAccessibilityIdentifier: StudioControlID.Downloads.refresh,
                    actionAvailability: downloadRefreshAvailability,
                    action: refresh
                )

                if !model.downloadListing.providers.isEmpty {
                    TextField("Search products, versions, editions, or providers", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Search download catalog")
                        .accessibilityIdentifier(StudioControlID.Downloads.search)
                }

                if model.isRefreshingDownloads, model.downloadListing.providers.isEmpty {
                    HStack(spacing: StudioSpacing.small) {
                        ProgressView().controlSize(.small)
                        Text("Loading provider manifests…")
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
                    Text("Catalog revision \(model.downloadListing.revision)")
                    Spacer()
                    Text("\(catalogItems.count) of \(StudioDownloadCatalogPresentation.itemCount(in: model.downloadListing.providers)) images")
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
                    StudioEmptyState(
                        symbol: "clock.arrow.circlepath",
                        title: "No download history",
                        detail: "Choose Download Only or Download & Import from a verified catalog entry."
                    )
                } else {
                    ForEach(Array(sortedJobs.enumerated()), id: \.element.id) { index, job in
                        if index > 0 { Divider() }
                        StudioDownloadJobRow(
                            job: job,
                            isBusy: model.isDownloadOperationRunning(job.id.uuidString),
                            authorityFailure: downloadAuthorityFailure,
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
