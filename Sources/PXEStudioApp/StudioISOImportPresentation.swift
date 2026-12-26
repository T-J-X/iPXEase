import Foundation
import PXECore
import SwiftUI

enum StudioISOImportPresentation {
    /// A best-effort display match, never authority for an image or a command.
    /// Retained jobs with the same basename and ambiguous matches stay hidden.
    static func activeJob(
        in jobs: [ImportJob],
        filename: String?,
        startedAfter: Date?
    ) -> ImportJob? {
        guard let filename, let startedAfter else { return nil }
        var match: ImportJob?
        for job in jobs where job.state == .running && job.sourceFilename == filename {
            guard let startedAt = job.startedAt, startedAt >= startedAfter,
                  job.completedAt == nil else { continue }
            guard match == nil else { return nil }
            match = job
        }
        return match
    }

    static func copyFraction(for job: ImportJob?) -> Double? {
        guard let job, job.phase == .copying,
              let total = job.totalBytes, total > 0,
              job.bytesCopied >= 0, job.bytesCopied <= total else { return nil }
        return Double(job.bytesCopied) / Double(total)
    }

    static func phaseTitle(_ phase: ImportPhase) -> String {
        switch phase {
        case .queued: "Waiting to begin"
        case .copying: "Copying ISO"
        case .inspecting: "Inspecting boot files"
        case .matchingRecipe: "Checking boot support"
        case .extracting: "Preparing boot assets"
        case .generatingScripts: "Saving library entry"
        case .validating: "Validating ISO"
        case .complete: "Finishing import"
        }
    }
}

struct StudioISOImportProgressCard: View {
    let total: Int
    let completed: Int
    let filename: String?
    let job: ImportJob?
    let isCancelling: Bool

    private var processed: Int { min(max(completed, 0), max(total, 0)) }

    private var title: String {
        if isCancelling { return "Cancelling import" }
        return job.map { StudioISOImportPresentation.phaseTitle($0.phase) } ?? "Importing ISO"
    }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.small) {
                HStack(spacing: StudioSpacing.medium) {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel(isCancelling ? "Import cleanup in progress" : "ISO import in progress")
                    VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                        Text(title)
                            .font(StudioTypography.caption.weight(.semibold))
                            .accessibilityIdentifier(StudioControlID.Images.importPhase)
                        if let filename {
                            Text(filename)
                                .font(StudioTypography.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(filename)
                        }
                    }
                    Spacer(minLength: 0)
                }

                if !isCancelling, let fraction = StudioISOImportPresentation.copyFraction(for: job),
                   let job, let totalBytes = job.totalBytes {
                    ProgressView(value: fraction)
                        .tint(StudioPalette.cyan)
                        .accessibilityLabel("Current ISO copy progress")
                        .accessibilityValue("\(Int(fraction * 100)) percent copied")
                        .accessibilityIdentifier(StudioControlID.Images.importCurrentFileProgress)
                    HStack {
                        Text("\(ByteCountFormatter.string(fromByteCount: job.bytesCopied, countStyle: .file)) of \(ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)) copied")
                        Spacer(minLength: 0)
                        Text("\(Int(fraction * 100))%")
                    }
                    .font(StudioTypography.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }

                Text(isCancelling
                     ? "Finishing the current request and cleaning up uncommitted files. Completed imports remain in your library."
                     : "IPXease copies and checks your media. Large ISOs can take a while; your original files stay untouched.")
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if total > 1 {
                    Text("\(processed) of \(total) files processed")
                        .font(StudioTypography.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("ISO import queue")
                }
            }
        }
        .accessibilityIdentifier("images.import.progress")
    }
}
