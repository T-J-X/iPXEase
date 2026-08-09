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
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: StudioSpacing.medium) {
                        addFolderButton
                        discoverySafetyText
                    }
                    VStack(alignment: .leading, spacing: StudioSpacing.small) {
                        addFolderButton
                        discoverySafetyText
                    }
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
            Text("PXEase removes the saved folder grant and its discovery records. Files in the folder are never deleted.")
        }
        .onAppear(perform: refreshSourcesIfNeeded)
    }

    private var discoverySafetyHint: String {
        "Folders are scanned for ISO files. Nothing is served until a library image is prepared and validated."
    }

    private var showsAddControl: Bool {
        true
    }

    private var addFolderButton: some View {
        StudioLibrarySourcePickerButton(
            title: "Add ISO Folder…",
            systemImage: "folder.badge.plus",
            accessibilityIdentifier: addButtonIdentifier
        )
        .buttonStyle(.bordered)
    }

    private var discoverySafetyText: some View {
        Text(discoverySafetyHint)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var addButtonIdentifier: String {
        switch presentation {
        case .library: "images.isoFolders.addFolder"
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
        StudioCountedSectionHeader(
            title: "ISO source folders",
            subtitle: "Choose any number of folders to discover ISO files without moving or serving them.",
            symbol: "folder.badge.gearshape",
            count: model.librarySources.count,
            countAccessibilityLabel: "\(model.librarySources.count) configured folders"
        )
        .accessibilityIdentifier("\(managerIdentifier).optionality")
    }

    @ViewBuilder
    private var sourceListing: some View {
        if model.librarySources.isEmpty {
            Text(model.librarySourcesAreStale
                 ? "No cached ISO folders are available. The current helper state is unknown; you can continue without a source folder."
                 : "No ISO source folders are configured. Add one now or continue without one.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else if presentation == .onboarding {
            compactSourceListing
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

    private var fullSourceListing: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.medium) {
            ForEach(Array(model.librarySources.enumerated()), id: \.element.id) { index, source in
                StudioLibrarySourceRow(
                    source: source,
                    isRunning: model.isLibrarySourceOperationRunning(source.id),
                    canManage: model.canManageLibrarySources,
                    canScan: model.canRunManualScan,
                    canMoveEarlier: index > model.librarySources.startIndex,
                    canMoveLater: index < model.librarySources.index(before: model.librarySources.endIndex),
                    setEnabled: { model.setLibrarySourceEnabled(source.id, enabled: $0) },
                    setRecursive: { model.setLibrarySourceRecursive(source.id, recursive: $0) },
                    moveEarlier: { model.moveLibrarySource(source.id, by: -1) },
                    moveLater: { model.moveLibrarySource(source.id, by: 1) },
                    scan: { model.scanLibrarySource(source.id) },
                    remove: { sourcePendingRemoval = source }
                )
                if source.id != model.librarySources.last?.id {
                    Divider()
                }
            }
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
    let canMoveEarlier: Bool
    let canMoveLater: Bool
    let setEnabled: (Bool) -> Void
    let setRecursive: (Bool) -> Void
    let moveEarlier: () -> Void
    let moveLater: () -> Void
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
        .accessibilityIdentifier("librarySource.\(source.id.uuidString).enabled")
        Toggle(
            "Include subfolders",
            isOn: Binding(
                get: { source.isRecursive },
                set: { isRecursive in setRecursive(isRecursive) }
            )
        )
        .accessibilityIdentifier("librarySource.\(source.id.uuidString).recursive")
    }

    @ViewBuilder
    private var sourceActionButtons: some View {
        Button(action: moveEarlier) {
            Label("Move earlier", systemImage: "chevron.up")
                .labelStyle(.iconOnly)
        }
        .disabled(isRunning || !canManage || !canMoveEarlier)
        .help(canMoveEarlier ? "Move this folder earlier" : "This folder is already first")
        .accessibilityLabel("Move \(source.name) earlier")
        .accessibilityIdentifier("librarySource.\(source.id.uuidString).moveEarlier")
        Button(action: moveLater) {
            Label("Move later", systemImage: "chevron.down")
                .labelStyle(.iconOnly)
        }
        .disabled(isRunning || !canManage || !canMoveLater)
        .help(canMoveLater ? "Move this folder later" : "This folder is already last")
        .accessibilityLabel("Move \(source.name) later")
        .accessibilityIdentifier("librarySource.\(source.id.uuidString).moveLater")
        Button("Scan now", action: scan)
            .disabled(isRunning || !canScan || !source.isEnabled)
            .accessibilityIdentifier("librarySource.\(source.id.uuidString).scan")
        StudioLibrarySourcePickerButton(
            title: source.bookmarkIsStale ? "Repair bookmark…" : "Replace folder…",
            systemImage: "folder.badge.gearshape",
            replacingSourceID: source.id
        )
        .disabled(isRunning || !canManage)
        Button("Remove", role: .destructive, action: remove)
            .disabled(isRunning || !canManage)
            .accessibilityIdentifier("librarySource.\(source.id.uuidString).remove")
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
