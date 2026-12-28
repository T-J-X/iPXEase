import PXECore
import SwiftUI

struct StudioOperationsView: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private var historyPresentation: StudioOperationHistoryPresentation {
        .resolve(
            hasUsableSnapshot: model.catalogOperationsHaveUsableSnapshot,
            isStale: model.catalogOperationsAreStale,
            failure: model.catalogOperationsFailure
        ).includingDownloads(
            hasUsableSnapshot: model.downloadsHaveUsableSnapshot,
            failure: model.downloadFailure
        )
    }

    private var durableDownloads: [DownloadJob] {
        model.downloadListing.jobs
            .filter { $0.state != .completed }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    private var completedDownloads: [DownloadJob] {
        model.downloadListing.jobs
            .filter { $0.state == .completed }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    private var activeCatalogOperations: [CatalogOperation] {
        model.catalogOperations
            .filter { $0.phase == .queued || $0.phase == .running }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    private var attentionCatalogOperations: [CatalogOperation] {
        model.catalogOperations
            .filter { $0.phase == .failed || $0.phase == .awaitingAction }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    private var catalogOperationHistory: [CatalogOperation] {
        model.catalogOperations
            .filter { $0.phase == .complete || $0.phase == .cancelled }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    private var daemonImportJobs: [ImportJob] {
        model.snapshot.importJobs.sorted {
            ($0.completedAt ?? $0.startedAt ?? .distantPast)
                > ($1.completedAt ?? $1.startedAt ?? .distantPast)
        }
    }

    private var failedAppRequests: [StudioOperationRecord] {
        model.operations.history.filter {
            if case .failed = $0.outcome { return true }
            return false
        }
    }

    private var completedAppRequests: [StudioOperationRecord] {
        model.operations.history.filter {
            if case .failed = $0.outcome { return false }
            return true
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if historyPresentation == .initialLoading {
                    Section("Operation history") {
                        HStack(spacing: StudioSpacing.small) {
                            ProgressView().controlSize(.small)
                            Text("Loading operation history…")
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityIdentifier("operations.catalog.loading")
                    }
                }
                if let failure = model.downloadFailure {
                    Section("Download status") {
                        StudioNotice(
                            title: model.downloadListing.jobs.isEmpty
                                ? "Download history unavailable"
                                : "Showing last-known downloads",
                            detail: failure,
                            symbol: "exclamationmark.triangle",
                            tint: StudioPalette.amber,
                            actionTitle: "Open Downloads",
                            action: {
                                dismiss()
                                Task { @MainActor in
                                    await Task.yield()
                                    model.navigate(to: .downloads)
                                }
                            }
                        )
                    }
                }

                if let failure = model.catalogOperationsFailure {
                    Section("Catalog data status") {
                        StudioNotice(
                            title: model.catalogOperationsAreStale
                                ? "Showing last-known catalog operation history"
                                : "Catalog operation history is unavailable",
                            detail: failure,
                            symbol: "exclamationmark.triangle",
                            tint: StudioPalette.amber,
                            actionTitle: "Refresh operation history",
                            action: { Task { await model.refreshCatalogOperations() } },
                            actionAccessibilityIdentifier: "operations.catalog.retry",
                            actionAvailability: model.isRefreshingCatalogOperations
                                ? .disabled("Wait for the current operation-history refresh to finish.")
                                : .enabled("Refresh durable catalog operation history.")
                        )
                    }
                } else if historyPresentation == .refreshNeeded {
                    Section("Operation history status") {
                        StudioNotice(
                            title: "Operation history needs a refresh",
                            detail: "These are the last-known records. Refresh to check the current state.",
                            symbol: "clock.badge.exclamationmark",
                            tint: StudioPalette.amber,
                            actionTitle: "Refresh operation history",
                            action: { Task { await model.refreshCatalogOperations() } },
                            actionAccessibilityIdentifier: "operations.catalog.retry",
                            actionAvailability: model.isRefreshingCatalogOperations
                                ? .disabled("Wait for the current operation-history refresh to finish.")
                                : .enabled("Refresh saved operation history.")
                        )
                    }
                }

                if !activeCatalogOperations.isEmpty {
                    Section("Active durable operations") {
                        ForEach(activeCatalogOperations) { operation in
                            catalogOperationRow(operation)
                        }
                    }
                }

                if !attentionCatalogOperations.isEmpty {
                    Section("Durable operations requiring attention") {
                        ForEach(attentionCatalogOperations) { operation in
                            catalogOperationRow(operation)
                        }
                    }
                }

                if !daemonImportJobs.isEmpty {
                    Section("Image imports") {
                        ForEach(daemonImportJobs) { job in
                            importJobRow(job)
                        }
                    }
                }

                if !model.activeOperations.isEmpty {
                    Section("App requests — this launch") {
                        ForEach(model.activeOperations) { operation in
                            operationRow(operation)
                        }
                    }
                }

                if !durableDownloads.isEmpty {
                    Section("Downloads") {
                        ForEach(durableDownloads) { job in
                            downloadRow(job)
                        }
                    }
                }

                if !completedDownloads.isEmpty {
                    Section("Completed downloads") {
                        ForEach(completedDownloads) { job in
                            downloadRow(job)
                        }
                    }
                }

                if !failedAppRequests.isEmpty {
                    Section("App request failures — this launch") {
                        ForEach(failedAppRequests) { operation in
                            operationRow(operation)
                        }
                    }
                }

                if !catalogOperationHistory.isEmpty {
                    Section("Durable operation history") {
                        ForEach(catalogOperationHistory) { operation in
                            catalogOperationRow(operation)
                        }
                    }
                }

                if !completedAppRequests.isEmpty {
                    Section("Recent app requests — this launch") {
                        ForEach(completedAppRequests) { operation in
                            operationRow(operation)
                        }
                    }
                }
            }
            .overlay {
                if historyPresentation == .ready,
                   model.activeOperations.isEmpty,
                   durableDownloads.isEmpty,
                   completedDownloads.isEmpty,
                   model.operations.history.isEmpty,
                   model.catalogOperations.isEmpty,
                   model.catalogOperationsFailure == nil,
                   model.downloadFailure == nil,
                   daemonImportJobs.isEmpty {
                    StudioEmptyState(
                        symbol: "clock.arrow.circlepath",
                        title: "No operations yet",
                        detail: "Durable imports, downloads, catalog operations, and app requests appear here.",
                        detailColor: colorScheme == .dark ? .white : .black
                    )
                }
            }
            .navigationTitle("Operations")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Refresh", systemImage: "arrow.clockwise") {
                        Task {
                            await model.refreshCatalogOperations()
                            guard !Task.isCancelled else { return }
                            await model.refreshDownloads()
                        }
                    }
                    .studioControlAvailability(
                        model.isRefreshingCatalogOperations || model.isRefreshingDownloads
                            ? .disabled("Wait for the current history refresh to finish.")
                            : .enabled("Refresh operation history and downloads without changing active work.")
                    )
                    .accessibilityIdentifier("operations.refresh")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                        .help("Close Operations. Active work continues.")
                        .accessibilityIdentifier(StudioControlID.Operations.done)
                }
            }
        }
        .frame(minWidth: 680, minHeight: 520)
        .task { await pollOperations() }
    }

    private func operationRow(_ operation: StudioOperationRecord) -> some View {
        HStack(alignment: .top, spacing: StudioSpacing.medium) {
            Image(systemName: operation.outcome.symbol)
                .foregroundStyle(operation.outcome.color)
                .frame(width: 24)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                HStack {
                    Text(operation.label).font(.body.weight(.semibold))
                    Spacer()
                    Text(operation.outcome.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(operation.outcome.color)
                }
                Text(operation.key.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Text("Requested by IPXease")
                    Spacer()
                    Text(operation.updatedAt.formatted(date: .abbreviated, time: .shortened))
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)

                if let message = operation.outcome.detail {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(StudioPalette.amber)
                        .fixedSize(horizontal: false, vertical: true)

                    if let destination = recoveryDestination(for: operation.key) {
                        workflowButton(destination)
                    }
                }

                if operation.key == .imageImport, operation.isActive {
                    Button("Cancel Import", role: .destructive) { model.cancelImport() }
                        .font(.caption)
                        .help("Cancel the active app-requested import and remove uncommitted managed files.")
                        .accessibilityIdentifier(
                            StudioControlID.Operations.appRequest("cancel", id: operation.id)
                        )
                }
            }
        }
        .padding(.vertical, StudioSpacing.xSmall)
        .accessibilityElement(children: .contain)
    }

    private func catalogOperationRow(_ operation: CatalogOperation) -> some View {
        HStack(alignment: .top, spacing: StudioSpacing.medium) {
            Image(systemName: operation.phase.symbol)
                .foregroundStyle(operation.phase.color)
                .frame(width: 24)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                HStack {
                    Text(operation.kind.title).font(.body.weight(.semibold))
                    Spacer()
                    Text(operation.phase.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(operation.phase.color)
                }
                Text(operation.imageID.map { "Image \($0.uuidString)" } ?? "Catalog operation")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let total = operation.progressTotal, total > 0 {
                    ProgressView(
                        value: Double(operation.progressCompleted),
                        total: Double(total)
                    )
                    .accessibilityLabel("\(operation.kind.title) progress")
                }

                if let message = operation.message {
                    Text(message)
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let failureCode = operation.failureCode {
                    Text("Failure code: \(failureCode)")
                        .font(.caption.monospaced())
                        .foregroundStyle(StudioPalette.amber)
                }
                HStack {
                    Text("Correlation \(operation.id.uuidString)")
                    Spacer()
                    Text(operation.updatedAt.formatted(date: .abbreviated, time: .shortened))
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)

                if operation.phase == .failed, operation.isRetryable {
                    Text("Review the source workflow to resolve the issue and retry.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if operation.phase == .failed || operation.phase == .awaitingAction {
                    workflowButton(recoveryDestination(for: operation.kind))
                }
            }
        }
        .padding(.vertical, StudioSpacing.xSmall)
        .accessibilityElement(children: .contain)
    }

    private func importJobRow(_ job: ImportJob) -> some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            HStack {
                Text(job.sourceFilename).font(.body.weight(.semibold))
                Spacer()
                Text(job.state.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(job.state.color)
            }
            ProgressView(value: job.progress)
                .accessibilityLabel("Import progress")
            Text("Phase: \(job.phase.rawValue)")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let detail = job.errorDescription ?? job.message {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(job.state == .failed ? StudioPalette.amber : .secondary)
            }
            HStack {
                Text("Correlation \(job.id.uuidString)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
                Spacer()
                if job.state == .running, model.isImporting {
                    Button("Cancel Import", role: .destructive) { model.cancelImport() }
                        .font(.caption)
                        .help("Cancel the active daemon import and remove uncommitted managed files.")
                        .accessibilityIdentifier(
                            StudioControlID.Operations.importJob("cancel", id: job.id)
                        )
                }
            }
        }
        .padding(.vertical, StudioSpacing.xSmall)
        .accessibilityElement(children: .contain)
    }

    private func downloadRow(_ job: DownloadJob) -> some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            HStack {
                Text(job.artifactDisplayName).font(.body.weight(.semibold))
                Spacer()
                Text(job.state.rawValue.capitalized)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(job.failureMessage == nil ? StudioPalette.cyan : StudioPalette.amber)
            }
            ProgressView(
                value: Double(job.receivedByteCount),
                total: Double(max(job.expectedByteCount, 1))
            )
            .accessibilityLabel("Download progress")
            .accessibilityValue(job.progressAccessibilityValue)
            StudioDownloadEvidenceLabel(job: job)
                .font(.caption)
            Text("\(ByteCountFormatter.string(fromByteCount: job.receivedByteCount, countStyle: .file)) of \(ByteCountFormatter.string(fromByteCount: job.expectedByteCount, countStyle: .file))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)

            if let failureMessage = job.failureMessage {
                Label(failureMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(StudioPalette.amber)
            }

            if job.state == .completed {
                workflowButton(.downloads)
            }

            HStack {
                Text("Updated \(job.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                downloadActions(job)
            }
        }
        .padding(.vertical, StudioSpacing.xSmall)
    }

    @ViewBuilder
    private func downloadActions(_ job: DownloadJob) -> some View {
        Group {
            switch job.state {
            case .queued, .preflighting, .downloading:
                Button("Pause") { model.controlDownload(job, action: .pause) }
                    .studioControlAvailability(downloadActionAvailability(job, help: StudioDownloadActionHelp.pause))
                    .accessibilityIdentifier(StudioControlID.Operations.download("pause", id: job.id))
                Button("Cancel", role: .destructive) {
                    model.controlDownload(job, action: .cancel, keepReusablePartial: true)
                }
                .studioControlAvailability(downloadActionAvailability(job, help: StudioDownloadActionHelp.cancel))
                .accessibilityIdentifier(StudioControlID.Operations.download("cancel", id: job.id))
            case .paused, .interrupted:
                Button("Resume") { model.controlDownload(job, action: .resume) }
                    .studioControlAvailability(downloadActionAvailability(job, help: StudioDownloadActionHelp.resume))
                    .accessibilityIdentifier(StudioControlID.Operations.download("resume", id: job.id))
                Button("Cancel", role: .destructive) {
                    model.controlDownload(job, action: .cancel, keepReusablePartial: true)
                }
                .studioControlAvailability(downloadActionAvailability(job, help: StudioDownloadActionHelp.cancel))
                .accessibilityIdentifier(StudioControlID.Operations.download("cancel", id: job.id))
            case .failed, .cancelled:
                Button("Retry") { model.controlDownload(job, action: .retry) }
                    .studioControlAvailability(downloadActionAvailability(job, help: StudioDownloadActionHelp.retry))
                    .accessibilityIdentifier(StudioControlID.Operations.download("retry", id: job.id))
            case .verifying, .importing, .completed:
                EmptyView()
            }
        }
        .font(.caption)
    }

    private func downloadActionAvailability(
        _ job: DownloadJob,
        help: String
    ) -> StudioControlAvailability {
        if model.isDownloadOperationRunning(job.id.uuidString) {
            return .disabled("Wait for the current operation on this download to finish.")
        }
        if !model.canManageDownloads { return .disabled(model.downloadManagementHelp) }
        return .enabled(help)
    }

    private func pollOperations() async {
        var nextHistoryRefresh = ContinuousClock.now
        while !Task.isCancelled {
            // Durable history is paginated. It need not be read at the faster
            // transfer-progress cadence, especially after a failed refresh.
            if ContinuousClock.now >= nextHistoryRefresh {
                await model.refreshCatalogOperations()
                let delay: Duration = model.catalogOperationsFailure != nil
                    ? .seconds(30)
                    : activeCatalogOperations.isEmpty ? .seconds(15) : .seconds(5)
                nextHistoryRefresh = .now.advanced(by: delay)
            }
            guard !Task.isCancelled else { return }
            await model.refreshDownloads()
            guard !Task.isCancelled else { return }
            let hasActiveWork = (!model.catalogOperationsAreStale && !activeCatalogOperations.isEmpty)
                || !model.activeOperations.isEmpty
                || StudioDownloadCatalogPresentation.hasActiveTransfer(in: model.downloadListing.jobs)
            do {
                try await Task.sleep(for: model.downloadFailure != nil
                    ? .seconds(15) : hasActiveWork ? .seconds(1) : .seconds(5))
            } catch {
                return
            }
        }
    }

    private func workflowButton(_ destination: StudioDestination) -> some View {
        Button("Open \(destination.title)", systemImage: "arrow.up.forward") {
            dismiss()
            Task { @MainActor in
                await Task.yield()
                model.navigate(to: destination)
            }
        }
        .font(.caption)
        .help("Open the workflow that owns this operation.")
    }

    private func recoveryDestination(for kind: CatalogOperationKind) -> StudioDestination {
        switch kind {
        case .downloadMedia: .downloads
        case .publishCatalog: .profiles
        case .importImage, .prepareReferencedImage, .reinspectManagedWindowsImage,
             .removeImage, .scanSource, .verifyCompatibility: .images
        }
    }

    private func recoveryDestination(for key: StudioOperationKey) -> StudioDestination? {
        switch key {
        case .imageImport, .imagePreparation, .imageRemoval, .imageLocation,
             .librarySource, .taxonomy, .imageMetadata: .images
        case .download: .downloads
        case .profile, .profileOrder: .profiles
        case .diagnostics: .diagnostics
        case .server: .network
        case .testClient: .devices
        case .windowsDriverSource: .drivers
        case .recipePack, .managementOwner, .updateAuthorization, .legacy: nil
        }
    }
}

private extension StudioOperationKey {
    var summary: String {
        switch self {
        case .server: "Server lifecycle"
        case .imageImport: "Managed image import"
        case .imagePreparation(let id): "Prepare image \(id.uuidString)"
        case .imageRemoval(let id): "Image \(id.uuidString)"
        case .imageLocation(let id): "Image locations \(id.uuidString)"
        case .download(let id): "Download \(id)"
        case .recipePack(let id): "Recipe pack \(id)"
        case .managementOwner: "Management ownership"
        case .librarySource(let id): "Library source \(id.uuidString)"
        case .windowsDriverSource(let id): "Driver source \(id.uuidString)"
        case .diagnostics: "Diagnostics"
        case .taxonomy(let id): "Library metadata \(id.uuidString)"
        case .imageMetadata: "Bulk image metadata"
        case .profile(let id): "Boot profile \(id.uuidString)"
        case .profileOrder: "Boot profile order"
        case .testClient: "Local test client"
        case .updateAuthorization: "Software update authorization"
        case .legacy: "Protected application work"
        }
    }
}

private extension StudioOperationOutcome {
    var title: String {
        switch self {
        case .running: "Running"
        case .succeeded: "Completed"
        case .unconfirmed: "Unconfirmed"
        case .cancelled: "Cancelled"
        case .failed: "Failed"
        }
    }

    var symbol: String {
        switch self {
        case .running: "clock.arrow.circlepath"
        case .succeeded: "checkmark.circle.fill"
        case .unconfirmed: "questionmark.circle"
        case .cancelled: "xmark.circle"
        case .failed: "exclamationmark.triangle.fill"
        }
    }

    var color: Color {
        switch self {
        case .running: StudioPalette.cyan
        case .succeeded: StudioPalette.mint
        case .cancelled: .secondary
        case .unconfirmed, .failed: StudioPalette.amber
        }
    }
}

private extension CatalogOperationKind {
    var title: String {
        switch self {
        case .importImage: "Image import"
        case .prepareReferencedImage: "Referenced image preparation"
        case .reinspectManagedWindowsImage: "Windows image preparation"
        case .removeImage: "Image removal"
        case .scanSource: "Library scan"
        case .downloadMedia: "Media download"
        case .verifyCompatibility: "Compatibility verification"
        case .publishCatalog: "Boot-menu publication"
        }
    }
}

private extension CatalogOperationPhase {
    var title: String {
        switch self {
        case .queued: "Queued"
        case .running: "Running"
        case .awaitingAction: "Action required"
        case .complete: "Completed"
        case .failed: "Failed"
        case .cancelled: "Cancelled"
        }
    }

    var symbol: String {
        switch self {
        case .queued: "clock"
        case .running: "clock.arrow.circlepath"
        case .awaitingAction: "exclamationmark.triangle.fill"
        case .complete: "checkmark.circle.fill"
        case .failed: "xmark.octagon.fill"
        case .cancelled: "nosign"
        }
    }

    var color: Color {
        switch self {
        case .queued, .running: StudioPalette.cyan
        case .awaitingAction, .cancelled: StudioPalette.amber
        case .complete: StudioPalette.mint
        case .failed: StudioPalette.rose
        }
    }
}

private extension ImportJobState {
    var title: String {
        switch self {
        case .queued: "Queued"
        case .running: "Running"
        case .succeeded: "Completed"
        case .failed: "Failed"
        case .cancelled: "Cancelled"
        }
    }

    var color: Color {
        switch self {
        case .queued, .running: StudioPalette.cyan
        case .succeeded: StudioPalette.mint
        case .failed: StudioPalette.rose
        case .cancelled: StudioPalette.amber
        }
    }
}
