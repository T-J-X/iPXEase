import Foundation
import SwiftUI

enum StudioLibrarySourcesPresentation {
    case library
    case settings
    case onboarding

    var showsHeading: Bool { self != .settings }
    var visibleCompactSourceCount: Int { self == .onboarding ? 2 : .max }
}

struct StudioLibrarySourcesManager: View {
    @Environment(StudioAppModel.self) private var model
    let presentation: StudioLibrarySourcesPresentation

    @State private var sourcePendingRemoval: StudioLibrarySource?
    @State private var libraryRowsExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.medium) {
            if presentation.showsHeading {
                sourceHeading
            }

            if model.librarySourcesAreStale, let failure = model.librarySourceFailure {
                staleSourceNotice(failure)
            }

            sourceListing

            if showsAddControl {
                HStack(alignment: .firstTextBaseline, spacing: StudioSpacing.medium) {
                    StudioLibrarySourcePickerButton(
                        title: "Add ISO Folder…",
                        systemImage: "folder.badge.plus",
                        accessibilityIdentifier: addButtonIdentifier
                    )
                    .buttonStyle(.bordered)

                    Text(discoverySafetyHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !model.canManageLibrarySources {
                Label(model.librarySourceManagementHelp, systemImage: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(managerIdentifier)
        .confirmationDialog(
            "Remove this ISO folder?",
            isPresented: Binding(
                get: { sourcePendingRemoval != nil },
                set: { if !$0 { sourcePendingRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Remove ISO Folder", role: .destructive, action: removePendingSource)
            Button("Cancel", role: .cancel) { sourcePendingRemoval = nil }
        } message: {
            Text("PXE Studio removes the saved folder grant and its discovery records. Files in the folder are never deleted.")
        }
        .onAppear(perform: refreshSourcesIfNeeded)
    }

    private var discoverySafetyHint: String {
        "Folders are scanned for ISO files. Nothing is served until an image is imported and validated."
    }

    private var showsAddControl: Bool {
        presentation != .library || !model.snapshot.images.isEmpty
    }

    private var addButtonIdentifier: String {
        switch presentation {
        case .library: "images.addSourceFolder"
        case .settings: "settings.librarySources.addFolder"
        case .onboarding: "onboarding.addSourceFolder"
        }
    }

    private var managerIdentifier: String {
        switch presentation {
        case .library: "images.sources"
        case .settings: "settings.librarySources"
        case .onboarding: "onboarding.librarySources"
        }
    }

    private var sourceHeading: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
            HStack {
                Label("ISO source folders", systemImage: "folder.badge.gearshape")
                    .font(StudioTypography.sectionTitle)
                Spacer()
                Text(model.librarySources.count, format: .number)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("\(model.librarySources.count) configured folders")
            }
            Text("Choose any number of folders to discover ISO files without moving or serving them.")
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var sourceListing: some View {
        if model.librarySources.isEmpty {
            Text(model.librarySourcesAreStale
                 ? "No cached ISO folders are available. The current helper state is unknown."
                 : "No ISO source folders are configured. Add one now or continue without one.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else if presentation == .onboarding {
            compactSourceListing
        } else if presentation == .library {
            DisclosureGroup(isExpanded: $libraryRowsExpanded) {
                fullSourceListing
                    .padding(.top, StudioSpacing.small)
            } label: {
                Text("Manage \(model.librarySources.count) configured \(model.librarySources.count == 1 ? "folder" : "folders")")
                    .font(.callout.weight(.semibold))
            }
        } else {
            fullSourceListing
        }
    }

    private var compactSourceListing: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            ForEach(model.librarySources.prefix(presentation.visibleCompactSourceCount)) { source in
                HStack(spacing: StudioSpacing.small) {
                    Image(systemName: source.availability == .available
                          ? "checkmark.circle.fill"
                          : "folder.fill")
                        .foregroundStyle(source.availability.toneColor)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(source.name).font(.callout.weight(.semibold))
                        Text(source.folderDisplayHint)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 0)
                    Text(source.availability.displayTitle)
                        .font(.caption)
                        .foregroundStyle(source.availability.toneColor)
                }
                .accessibilityElement(children: .combine)
            }

            let hiddenCount = model.librarySources.count - presentation.visibleCompactSourceCount
            if hiddenCount > 0 {
                Text("\(hiddenCount) more configured \(hiddenCount == 1 ? "folder" : "folders")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var fullSourceListing: some View {
        let rows = VStack(alignment: .leading, spacing: StudioSpacing.medium) {
            ForEach(model.librarySources) { source in
                StudioLibrarySourceRow(
                    source: source,
                    isRunning: model.isLibrarySourceOperationRunning(source.id),
                    canManage: model.canManageLibrarySources,
                    canScan: model.canRunManualScan,
                    setEnabled: { model.setLibrarySourceEnabled(source.id, enabled: $0) },
                    setRecursive: { model.setLibrarySourceRecursive(source.id, recursive: $0) },
                    scan: { model.scanLibrarySource(source.id) },
                    remove: { sourcePendingRemoval = source }
                )
                if source.id != model.librarySources.last?.id {
                    Divider()
                }
            }
        }

        if presentation == .library, model.librarySources.count > 2 {
            ScrollView {
                rows
            }
            .frame(maxHeight: 310)
        } else {
            rows
        }
    }

    private func staleSourceNotice(_ failure: StudioLibrarySourceFailure) -> some View {
        VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
            Label("Showing the last known folder listing", systemImage: "clock.badge.exclamationmark")
                .font(.callout.weight(.semibold))
                .foregroundStyle(StudioPalette.amber)
            Text(failure.message).font(.caption)
            Text(failure.recoverySuggestion)
                .font(.caption)
                .foregroundStyle(.secondary)
            if failure.isRetryable {
                Button("Retry source refresh") {
                    model.refreshLibrarySources(presentsError: true)
                }
                .disabled(model.isRefreshingLibrarySources)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func removePendingSource() {
        if let sourcePendingRemoval {
            model.removeLibrarySource(sourcePendingRemoval.id)
        }
        sourcePendingRemoval = nil
    }

    private func refreshSourcesIfNeeded() {
        guard !model.isRefreshingLibrarySources,
              !model.isLibrarySourceDomainBusy else { return }
        model.refreshLibrarySources()
    }

}

private struct StudioLibrarySourceRow: View {
    let source: StudioLibrarySource
    let isRunning: Bool
    let canManage: Bool
    let canScan: Bool
    let setEnabled: (Bool) -> Void
    let setRecursive: (Bool) -> Void
    let scan: () -> Void
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            HStack {
                Text(source.name).font(.headline)
                Spacer()
                StudioStatusPill(
                    text: availabilityTitle,
                    symbol: source.availability == .available
                        ? "checkmark.seal.fill"
                        : "exclamationmark.triangle.fill",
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
            if let errorCode = source.errorCode, !errorCode.isEmpty {
                Text("Error code: \(errorCode)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: StudioSpacing.large) {
                    sourceToggles
                }
                VStack(alignment: .leading, spacing: StudioSpacing.small) {
                    sourceToggles
                }
            }
            .toggleStyle(.switch)
            .disabled(isRunning || !canManage)

            Text(source.isRecursive
                 ? "Scans safe regular ISO files in this folder and its subfolders."
                 : "Scans ISO files immediately inside this folder only.")
                .font(.caption2)
                .foregroundStyle(.secondary)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: StudioSpacing.small) {
                    sourceActionButtons
                }
                VStack(alignment: .leading, spacing: StudioSpacing.small) {
                    sourceActionButtons
                }
            }
            .buttonStyle(.bordered)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("librarySource.\(source.id.uuidString)")
    }

    @ViewBuilder
    private var sourceToggles: some View {
        Toggle(
            "Scan source",
            isOn: Binding(
                get: { source.isEnabled },
                set: { isEnabled in setEnabled(isEnabled) }
            )
        )
        Toggle(
            "Include subfolders",
            isOn: Binding(
                get: { source.isRecursive },
                set: { isRecursive in setRecursive(isRecursive) }
            )
        )
    }

    @ViewBuilder
    private var sourceActionButtons: some View {
        Button("Scan now", action: scan)
            .disabled(isRunning || !canScan || !source.isEnabled)
        StudioLibrarySourcePickerButton(
            title: source.bookmarkIsStale ? "Repair bookmark…" : "Replace folder…",
            systemImage: "folder.badge.gearshape",
            replacingSourceID: source.id
        )
        .disabled(isRunning || !canManage)
        Button("Remove", role: .destructive, action: remove)
            .disabled(isRunning || !canManage)
    }

    private var availabilityTitle: String {
        source.availability.displayTitle
    }
}

private extension StudioLibrarySourceAvailability {
    var displayTitle: String {
        switch self {
        case .unknown: "Not scanned"
        case .available: "Available"
        case .unavailable: "Unavailable"
        case .staleBookmark: "Repair needed"
        case .permissionDenied: "Permission needed"
        case .volumeMissing: "Volume missing"
        case .failed: "Scan failed"
        }
    }
}
