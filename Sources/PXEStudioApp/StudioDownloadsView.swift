import Foundation
import PXECore
import SwiftUI

struct StudioDownloadsView: View {
    @Environment(StudioAppModel.self) private var model
    @State private var searchText = ""

    private var catalogItems: [StudioDownloadCatalogItem] {
        StudioDownloadCatalogPresentation.items(
            in: model.downloadListing.providers,
            matching: searchText
        )
    }

    private var downloadAuthorityFailure: String? {
        model.canManageDownloads ? nil : model.downloadManagementHelp
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.xLarge) {
                StudioPageHeader(
                    title: "Downloads",
                    subtitle: "Verified installation media from installed provider catalogs.",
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
                        action: refresh
                    )
                }

                catalogSection
                activitySection

                StudioNotice(
                    title: "Verification is separate from boot readiness",
                    detail: "PXE Studio downloads into private managed staging, checks the provider's exact size and SHA-256 metadata, and imports only verified bytes. An imported image is advertised to PXE clients only after its own recipe and readiness checks pass.",
                    symbol: "checkmark.shield.fill",
                    tint: StudioPalette.mint
                )
            }
            .studioContentWidth()
            .padding(StudioSpacing.xLarge)
        }
        .task { await pollDownloads() }
    }

    private var catalogSection: some View {
        StudioCard {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                StudioSectionHeader(
                    "Provider catalog",
                    subtitle: "Every version exposed by the currently installed, verified provider manifests.",
                    actionTitle: model.isRefreshingDownloads ? "Refreshing…" : "Refresh",
                    actionDisabled: model.isRefreshingDownloads,
                    action: refresh
                )

                if !model.downloadListing.providers.isEmpty {
                    TextField("Search products, versions, editions, or providers", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Search download catalog")
                        .accessibilityIdentifier("downloads.search")
                }

                if model.isRefreshingDownloads, model.downloadListing.providers.isEmpty {
                    HStack(spacing: StudioSpacing.small) {
                        ProgressView().controlSize(.small)
                        Text("Loading verified provider manifests…")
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
                        action: refresh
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
        StudioCard {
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
                                control(job, action: action, keepReusablePartial: keepReusablePartial)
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

    private func refresh() {
        model.refreshDownloads()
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
