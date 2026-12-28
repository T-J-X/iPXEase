import Foundation
import PXECore
import SwiftUI

enum StudioDownloadActionHelp {
    static let pause = "Pause this download. Resume will check whether saved bytes can be reused."
    static let cancel = "Cancel this transfer and retain a reusable partial file when safe."
    static let retry = "Retry this download. Saved bytes are reused only after validation."
    static let resume = "Continue from saved bytes if the file and source still match. Otherwise start again."
}

struct StudioDownloadEvidenceLabel: View {
    let job: DownloadJob

    var body: some View {
        let status = StudioDownloadEvidence(job)
        switch status {
        case .verified:
            Label(status.rawValue, systemImage: "checkmark.shield.fill")
                .foregroundStyle(StudioPalette.mint)
        case .failed:
            Label(status.rawValue, systemImage: "exclamationmark.shield.fill")
                .foregroundStyle(StudioPalette.rose)
        case .partial:
            Label(status.rawValue, systemImage: "arrow.clockwise")
                .foregroundStyle(.secondary)
        case .pending:
            Label(status.rawValue, systemImage: "shield")
                .foregroundStyle(.secondary)
        }
    }
}

struct StudioDownloadJobRow: View {
    let job: DownloadJob
    let isBusy: Bool
    let authorityFailure: String?
    let isRevealingFile: Bool
    let imageRevealAvailability: StudioControlAvailability
    let onShowInFinder: () -> Void
    let onShowInLibrary: () -> Void
    let onControl: (DownloadJobControlAction, Bool) -> Void

    private var controlsDisabledReason: String? {
        if isBusy { return "Wait for the current operation on this download to finish." }
        return authorityFailure
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.medium) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: StudioSpacing.medium) {
                    titleBlock
                    Spacer(minLength: StudioSpacing.medium)
                    stateBadge
                }
                VStack(alignment: .leading, spacing: StudioSpacing.small) {
                    titleBlock
                    stateBadge
                }
            }

            if job.shouldShowProgress {
                ProgressView(
                    value: Double(job.receivedByteCount),
                    total: Double(max(job.expectedByteCount, 1))
                )
                .accessibilityLabel("Download progress")
                .accessibilityValue(job.progressAccessibilityValue)
                Text("\(job.receivedSizeTitle) of \(job.expectedSizeTitle)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            if let failure = job.failureMessage {
                Label(failure, systemImage: "exclamationmark.triangle.fill")
                    .font(StudioTypography.caption)
                    .foregroundStyle(StudioPalette.rose)
                    .fixedSize(horizontal: false, vertical: true)
                if let path = job.stagingRecoveryPath {
                    VStack(alignment: .leading, spacing: StudioSpacing.small) {
                        Text("If the file is still present, move it outside the library before choosing Retry or Remove History.")
                        Text(verbatim: path)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .accessibilityLabel("Staging path in the library")
                            .accessibilityValue(path)
                    }
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            } else if let latest = job.events.last?.message {
                Text(latest)
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: StudioSpacing.medium) {
                    evidence
                    Spacer(minLength: StudioSpacing.medium)
                    controls
                }
                VStack(alignment: .leading, spacing: StudioSpacing.small) {
                    evidence
                    controls
                }
            }
            .font(StudioTypography.caption)

            if let reason = controlsDisabledReason, job.hasAvailableControl {
                Label(reason, systemImage: "info.circle")
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, StudioSpacing.xSmall)
        .accessibilityElement(children: .contain)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
            Text(job.artifactDisplayName).font(StudioTypography.sectionTitle)
            Text("\(job.destinationTitle) · Updated \(job.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var stateBadge: some View {
        StudioStatusPill(
            text: job.state.studioTitle,
            symbol: job.state.studioSymbol,
            color: job.state.studioColor
        )
    }

    @ViewBuilder
    private var evidence: some View {
        StudioDownloadEvidenceLabel(job: job)

        if let host = job.resolvedURL?.host ?? job.sourceURL?.host {
            Label(host, systemImage: "network")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var controls: some View {
        switch job.state {
        case .queued, .preflighting, .downloading:
            Button("Pause") { onControl(.pause, false) }
                .studioControlAvailability(controlAvailability(StudioDownloadActionHelp.pause))
                .accessibilityIdentifier(controlIdentifier("pause"))
            Button("Cancel", role: .destructive) { onControl(.cancel, true) }
                .studioControlAvailability(controlAvailability(StudioDownloadActionHelp.cancel))
                .accessibilityIdentifier(controlIdentifier("cancel"))
        case .verifying, .importing:
            Text(job.state == .verifying ? "Checking SHA-256…" : "Importing into Image Library…")
                .foregroundStyle(.secondary)
        case .paused, .interrupted:
            Button("Resume") { onControl(.resume, false) }
                .studioControlAvailability(controlAvailability(StudioDownloadActionHelp.resume))
                .accessibilityIdentifier(controlIdentifier("resume"))
            Button("Cancel", role: .destructive) { onControl(.cancel, true) }
                .studioControlAvailability(controlAvailability(StudioDownloadActionHelp.cancel))
                .accessibilityIdentifier(controlIdentifier("cancel"))
        case .failed, .cancelled:
            Button("Retry") { onControl(.retry, false) }
                .studioControlAvailability(controlAvailability(StudioDownloadActionHelp.retry))
                .accessibilityIdentifier(controlIdentifier("retry"))
            Button("Remove History", role: .destructive) { onControl(.removeHistory, false) }
                .studioControlAvailability(controlAvailability("Review and confirm removal of this job history."))
                .accessibilityIdentifier(controlIdentifier("removeHistory"))
        case .completed:
            if job.destinationMode == .downloadOnly, job.completedRelativePath != nil {
                Button("Show in Finder", systemImage: "folder") { onShowInFinder() }
                    .studioControlAvailability(isRevealingFile
                        ? .disabled("Wait for the retained file location to be checked.")
                        : .enabled("Find this retained Download Only ISO without importing or serving it."))
                    .accessibilityIdentifier(controlIdentifier("showInFinder"))
            }
            if job.imageID != nil {
                Button("Show in Library", systemImage: "opticaldisc") { onShowInLibrary() }
                    .studioControlAvailability(imageRevealAvailability)
                    .accessibilityIdentifier(controlIdentifier("showInLibrary"))
            }
            Button("Remove History", role: .destructive) { onControl(.removeHistory, false) }
                .studioControlAvailability(controlAvailability("Review and confirm removal of this job history and any retained Download Only ISO."))
                .accessibilityIdentifier(controlIdentifier("removeHistory"))
        }
    }

    private func controlAvailability(_ enabledHelp: String) -> StudioControlAvailability {
        controlsDisabledReason.map(StudioControlAvailability.disabled)
            ?? .enabled(enabledHelp)
    }

    private func controlIdentifier(_ operation: String) -> String {
        StudioControlID.Downloads.job(operation, id: job.id)
    }
}

extension DownloadJob {
    var destinationTitle: String {
        if automaticallyImport { return "Download and import" }
        return switch destinationMode {
        case .managedLibrary: "Managed library"
        case .downloadOnly: "Retain verified download"
        }
    }

    var shouldShowProgress: Bool {
        !state.isTerminal || state == .completed
    }

    var receivedSizeTitle: String {
        ByteCountFormatter.string(fromByteCount: receivedByteCount, countStyle: .file)
    }

    var expectedSizeTitle: String {
        ByteCountFormatter.string(fromByteCount: expectedByteCount, countStyle: .file)
    }

    var hasAvailableControl: Bool {
        state != .verifying && state != .importing
    }
}

extension DownloadJobState {
    var studioTitle: String {
        switch self {
        case .queued: "Queued"
        case .preflighting: "Checking space"
        case .downloading: "Downloading"
        case .paused: "Paused"
        case .verifying: "Verifying"
        case .completed: "Completed"
        case .importing: "Importing"
        case .failed: "Failed"
        case .cancelled: "Cancelled"
        case .interrupted: "Interrupted"
        }
    }

    var studioSymbol: String {
        switch self {
        case .queued: "clock"
        case .preflighting: "internaldrive"
        case .downloading: "arrow.down.circle.fill"
        case .paused: "pause.circle.fill"
        case .verifying: "checkmark.shield"
        case .completed: "checkmark.circle.fill"
        case .importing: "square.and.arrow.down.fill"
        case .failed: "xmark.octagon.fill"
        case .cancelled: "slash.circle"
        case .interrupted: "exclamationmark.triangle.fill"
        }
    }

    var studioColor: Color {
        switch self {
        case .completed: StudioPalette.mint
        case .failed: StudioPalette.rose
        case .cancelled, .interrupted: StudioPalette.amber
        case .preflighting, .downloading, .verifying, .importing: StudioPalette.cyan
        case .queued, .paused: .secondary
        }
    }
}
