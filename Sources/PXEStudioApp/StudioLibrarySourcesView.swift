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
    @State private var sourcePendingRelease: StudioLibrarySource?

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.medium) {
            if presentation.showsHeading {
                sourceHeading
            }

            if model.librarySourcesAreStale, let failure = model.librarySourceFailure {
                staleSourceNotice(failure)
            }

            if let notice = model.librarySourceCacheNotice {
                Label(notice, systemImage: "trash.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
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
        .accessibilityLabel("ISO source folders")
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
                .studioControlAvailability(sourceConfirmationAvailability(sourcePendingRemoval))
                .accessibilityIdentifier(StudioControlID.LibrarySources.removalConfirm)
            Button("Cancel", role: .cancel) { sourcePendingRemoval = nil }
                .accessibilityIdentifier(StudioControlID.LibrarySources.removalCancel)
        } message: {
            Text("PXEase removes the saved folder grant and its discovery records. Files in the folder are never deleted.")
        }
        .confirmationDialog(
            "Release access to this folder?",
            isPresented: Binding(
                get: { sourcePendingRelease != nil },
                set: { if !$0 { sourcePendingRelease = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Release Folder Access", role: .destructive, action: releasePendingSource)
                .studioControlAvailability(sourceConfirmationAvailability(sourcePendingRelease))
                .accessibilityIdentifier(StudioControlID.LibrarySources.releaseConfirm)
            Button("Cancel", role: .cancel) { sourcePendingRelease = nil }
                .accessibilityIdentifier(StudioControlID.LibrarySources.releaseCancel)
        } message: {
            Text("PXEase stops using this folder and keeps its catalog history. The source is not deleted; choose it again to relink.")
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
        case .library: StudioControlID.LibrarySources.addLibraryFolder
        case .settings: StudioControlID.LibrarySources.addSettingsFolder
        case .onboarding: StudioControlID.LibrarySources.addOnboardingFolder
        }
    }

    private var managerIdentifier: String {
        switch presentation {
        case .library: StudioControlID.LibrarySources.libraryManager
        case .settings: StudioControlID.LibrarySources.settingsManager
        case .onboarding: StudioControlID.LibrarySources.onboardingManager
        }
    }

    private var retryIdentifier: String {
        switch presentation {
        case .library: StudioControlID.LibrarySources.retryLibraryRefresh
        case .settings: StudioControlID.LibrarySources.retrySettingsRefresh
        case .onboarding: StudioControlID.LibrarySources.retryOnboardingRefresh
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
                    managementHelp: model.librarySourceManagementHelp,
                    canMoveEarlier: index > model.librarySources.startIndex,
                    canMoveLater: index < model.librarySources.index(before: model.librarySources.endIndex),
                    setEnabled: { model.setLibrarySourceEnabled(source.id, enabled: $0) },
                    setRecursive: { model.setLibrarySourceRecursive(source.id, recursive: $0) },
                    setAccessPolicy: { model.setLibrarySourceAccessPolicy(source.id, policy: $0) },
                    setPatterns: { include, exclude in
                        model.setLibrarySourcePatterns(
                            source.id,
                            includePatterns: include,
                            excludePatterns: exclude
                        )
                    },
                    moveEarlier: { model.moveLibrarySource(source.id, by: -1) },
                    moveLater: { model.moveLibrarySource(source.id, by: 1) },
                    scan: { model.scanLibrarySource(source.id) },
                    pruneCache: { model.pruneLibrarySourceDerivedCache(source.id) },
                    release: { sourcePendingRelease = source },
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
                .studioControlAvailability(
                    model.isRefreshingLibrarySources
                        ? .disabled("Wait for the source-folder refresh to finish.")
                        : .enabled("Retry the current source-folder listing through the privileged helper.")
                )
                .accessibilityIdentifier(retryIdentifier)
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

    private func releasePendingSource() {
        if let sourcePendingRelease {
            model.releaseLibrarySource(sourcePendingRelease.id)
        }
        sourcePendingRelease = nil
    }

    private func refreshSourcesIfNeeded() {
        guard !model.isRefreshingLibrarySources,
              !model.isLibrarySourceDomainBusy else { return }
        model.refreshLibrarySources()
    }

    private func sourceConfirmationAvailability(
        _ source: StudioLibrarySource?
    ) -> StudioControlAvailability {
        guard let source else { return .disabled("The selected source is no longer available.") }
        if model.isLibrarySourceOperationRunning(source.id) {
            return .disabled("Wait for the current operation on this source folder to finish.")
        }
        return StudioControlAvailability(
            isEnabled: model.canManageLibrarySources,
            enabledHelp: "Apply the reviewed change without deleting any user-owned ISO file.",
            disabledReason: model.librarySourceManagementHelp
        )
    }

}

private struct StudioLibrarySourceRow: View {
    let source: StudioLibrarySource
    let isRunning: Bool
    let canManage: Bool
    let canScan: Bool
    let managementHelp: String
    let canMoveEarlier: Bool
    let canMoveLater: Bool
    let setEnabled: (Bool) -> Void
    let setRecursive: (Bool) -> Void
    let setAccessPolicy: (StudioLibrarySourceAccessPolicy) -> Void
    let setPatterns: ([String], [String]) -> Void
    let moveEarlier: () -> Void
    let moveLater: () -> Void
    let scan: () -> Void
    let pruneCache: () -> Void
    let release: () -> Void
    let remove: () -> Void

    @State private var isPatternEditorExpanded = false
    @State private var includePatternsText: String
    @State private var excludePatternsText: String
    @State private var patternError: String?

    init(
        source: StudioLibrarySource,
        isRunning: Bool,
        canManage: Bool,
        canScan: Bool,
        managementHelp: String,
        canMoveEarlier: Bool,
        canMoveLater: Bool,
        setEnabled: @escaping (Bool) -> Void,
        setRecursive: @escaping (Bool) -> Void,
        setAccessPolicy: @escaping (StudioLibrarySourceAccessPolicy) -> Void,
        setPatterns: @escaping ([String], [String]) -> Void,
        moveEarlier: @escaping () -> Void,
        moveLater: @escaping () -> Void,
        scan: @escaping () -> Void,
        pruneCache: @escaping () -> Void,
        release: @escaping () -> Void,
        remove: @escaping () -> Void
    ) {
        self.source = source
        self.isRunning = isRunning
        self.canManage = canManage
        self.canScan = canScan
        self.managementHelp = managementHelp
        self.canMoveEarlier = canMoveEarlier
        self.canMoveLater = canMoveLater
        self.setEnabled = setEnabled
        self.setRecursive = setRecursive
        self.setAccessPolicy = setAccessPolicy
        self.setPatterns = setPatterns
        self.moveEarlier = moveEarlier
        self.moveLater = moveLater
        self.scan = scan
        self.pruneCache = pruneCache
        self.release = release
        self.remove = remove
        _includePatternsText = State(initialValue: source.includePatterns.joined(separator: "\n"))
        _excludePatternsText = State(initialValue: source.excludePatterns.joined(separator: "\n"))
    }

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
            .studioControlAvailability(
                mutationAvailability("Change this source folder's scan policy.")
            )

            Text(source.isRecursive
                 ? "Scans safe regular ISO files in this folder and its subfolders."
                 : "Scans ISO files immediately inside this folder only.")
                .font(.caption2)
                .foregroundStyle(.secondary)

            DisclosureGroup("File patterns", isExpanded: $isPatternEditorExpanded) {
                patternEditor
            }
            .font(.caption.weight(.semibold))
            .studioControlAvailability(
                mutationAvailability("Edit bounded filename include and exclude patterns.")
            )
            .accessibilityIdentifier(StudioControlID.LibrarySources.control("patterns", id: source.id))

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
        .accessibilityIdentifier(StudioControlID.LibrarySources.row(id: source.id))
        .onChange(of: source.revision) { _, _ in
            includePatternsText = source.includePatterns.joined(separator: "\n")
            excludePatternsText = source.excludePatterns.joined(separator: "\n")
            patternError = nil
        }
    }

    private var patternEditor: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            Text("One filename pattern per line. * and ? are supported; paths and character classes are rejected.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            TextField("Include patterns (for example, *.iso)", text: $includePatternsText, axis: .vertical)
                .lineLimit(1...3)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier(StudioControlID.LibrarySources.control("includePatterns", id: source.id))

            TextField("Exclude patterns (optional)", text: $excludePatternsText, axis: .vertical)
                .lineLimit(1...3)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier(StudioControlID.LibrarySources.control("excludePatterns", id: source.id))

            if let patternError {
                Label(patternError, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(StudioPalette.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: StudioSpacing.small) {
                Button("Save patterns", action: savePatterns)
                    .buttonStyle(.bordered)
                    .studioControlAvailability(
                        mutationAvailability("Validate and save these bounded filename patterns.")
                    )
                    .accessibilityIdentifier(StudioControlID.LibrarySources.control("savePatterns", id: source.id))
                Text("Scan now to apply the new patterns.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.top, StudioSpacing.xSmall)
    }

    private func savePatterns() {
        guard let parsed = StudioLibrarySourcePatternPresentation.parse(
            includeText: includePatternsText,
            excludeText: excludePatternsText
        ) else {
            patternError = StudioLibrarySourcePatternPresentation.validationError(
                includeText: includePatternsText,
                excludeText: excludePatternsText
            )
            return
        }
        patternError = nil
        setPatterns(parsed.include, parsed.exclude)
        isPatternEditorExpanded = false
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
        .accessibilityIdentifier(StudioControlID.LibrarySources.control("enabled", id: source.id))
        Toggle(
            "Include subfolders",
            isOn: Binding(
                get: { source.isRecursive },
                set: { isRecursive in setRecursive(isRecursive) }
            )
        )
        .accessibilityIdentifier(StudioControlID.LibrarySources.control("recursive", id: source.id))
        Toggle(
            "Ask Every Time",
            isOn: Binding(
                get: { source.accessPolicy == .askEveryTime },
                set: { asksEveryTime in
                    setAccessPolicy(asksEveryTime ? .askEveryTime : .persistedBookmark)
                }
            )
        )
        .accessibilityIdentifier(StudioControlID.LibrarySources.control("askEveryTime", id: source.id))
    }

    @ViewBuilder
    private var sourceActionButtons: some View {
        Button(action: moveEarlier) {
            Label("Move earlier", systemImage: "chevron.up")
                .labelStyle(.iconOnly)
        }
        .studioControlAvailability(
            conditionalMutationAvailability(
                canMoveEarlier,
                unavailableReason: "This folder is already first.",
                enabledHelp: "Move this folder earlier in deterministic scan order."
            )
        )
        .accessibilityLabel("Move \(source.name) earlier")
        .accessibilityIdentifier(StudioControlID.LibrarySources.control("moveEarlier", id: source.id))
        Button(action: moveLater) {
            Label("Move later", systemImage: "chevron.down")
                .labelStyle(.iconOnly)
        }
        .studioControlAvailability(
            conditionalMutationAvailability(
                canMoveLater,
                unavailableReason: "This folder is already last.",
                enabledHelp: "Move this folder later in deterministic scan order."
            )
        )
        .accessibilityLabel("Move \(source.name) later")
        .accessibilityIdentifier(StudioControlID.LibrarySources.control("moveLater", id: source.id))
        if source.accessPolicy == .askEveryTime {
            StudioLibrarySourcePickerButton(
                title: "Authorize & scan…",
                systemImage: "person.badge.key",
                replacingSourceID: source.id
            )
            .studioControlAvailability(
                sourceUseAvailability(
                    requiresScanAuthority: false,
                    enabledHelp: "Authorize this Ask Every Time source and run one bounded scan."
                )
            )
            .accessibilityIdentifier(StudioControlID.LibrarySources.control("authorizeAndScan", id: source.id))
        } else {
            Button("Scan now", action: scan)
                .studioControlAvailability(
                    sourceUseAvailability(
                        requiresScanAuthority: true,
                        enabledHelp: "Scan this enabled folder for safe regular ISO files now."
                    )
                )
                .accessibilityIdentifier(StudioControlID.LibrarySources.control("scan", id: source.id))
        }
        StudioLibrarySourcePickerButton(
            title: source.bookmarkIsStale ? "Repair bookmark…" : "Replace folder…",
            systemImage: "folder.badge.gearshape",
            replacingSourceID: source.id
        )
        .studioControlAvailability(mutationAvailability("Choose a replacement folder for this source identity."))
        Button("Release access", role: .destructive, action: release)
            .studioControlAvailability(
                conditionalMutationAvailability(
                    !source.isAccessReleased,
                    unavailableReason: "Access to this folder has already been released.",
                    enabledHelp: "Review release of this folder grant while retaining catalog history."
                )
            )
            .accessibilityIdentifier(StudioControlID.LibrarySources.control("release", id: source.id))
        Button("Prune derived cache", action: pruneCache)
            .studioControlAvailability(mutationAvailability("Remove only disposable discovery cache derived from this folder."))
            .accessibilityIdentifier(StudioControlID.LibrarySources.control("pruneCache", id: source.id))
        Button("Remove", role: .destructive, action: remove)
            .studioControlAvailability(mutationAvailability("Review removal of this folder grant and its discovery records."))
            .accessibilityIdentifier(StudioControlID.LibrarySources.control("remove", id: source.id))
    }

    private var availabilityTitle: String {
        source.availability.displayTitle
    }

    private func mutationAvailability(_ enabledHelp: String) -> StudioControlAvailability {
        if isRunning { return .disabled("Wait for the current operation on this source folder to finish.") }
        if !canManage { return .disabled(managementHelp) }
        return .enabled(enabledHelp)
    }

    private func conditionalMutationAvailability(
        _ condition: Bool,
        unavailableReason: String,
        enabledHelp: String
    ) -> StudioControlAvailability {
        let base = mutationAvailability(enabledHelp)
        guard base.isEnabled else { return base }
        return condition ? base : .disabled(unavailableReason)
    }

    private func sourceUseAvailability(
        requiresScanAuthority: Bool,
        enabledHelp: String
    ) -> StudioControlAvailability {
        if isRunning { return .disabled("Wait for the current operation on this source folder to finish.") }
        if requiresScanAuthority, !canScan { return .disabled(managementHelp) }
        if !requiresScanAuthority, !canManage { return .disabled(managementHelp) }
        if !source.isEnabled { return .disabled("Enable scanning for this source before using it.") }
        if source.isAccessReleased { return .disabled("Replace or reauthorize this folder before scanning it.") }
        return .enabled(enabledHelp)
    }
}

enum StudioLibrarySourcePatternPresentation {
    // The daemon remains authoritative and validates the same bounded contract.
    // Keep the UI cap local so malformed text is rejected before an XPC request.
    private static let maximumPatterns = 32

    static func parse(
        includeText: String,
        excludeText: String
    ) -> (include: [String], exclude: [String])? {
        guard validationError(includeText: includeText, excludeText: excludeText) == nil else {
            return nil
        }
        return (
            patterns(from: includeText),
            patterns(from: excludeText)
        )
    }

    static func validationError(
        includeText: String,
        excludeText: String
    ) -> String? {
        let include = patterns(from: includeText)
        let exclude = patterns(from: excludeText)
        guard !include.isEmpty else { return "At least one include pattern is required." }
        guard include.count + exclude.count <= maximumPatterns else {
            return "Use no more than \(maximumPatterns) patterns per folder."
        }
        for pattern in include + exclude {
            guard pattern.utf8.count <= 255 else {
                return "Each pattern must be 255 bytes or fewer."
            }
            guard !pattern.contains(where: { "/\\[]".contains($0) }) else {
                return "Patterns support filename literals, * and ? only."
            }
        }
        return nil
    }

    private static func patterns(from text: String) -> [String] {
        var seen = Set<String>()
        return text
            .split(whereSeparator: { $0 == "\n" || $0 == "," })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .filter { seen.insert($0).inserted }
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
