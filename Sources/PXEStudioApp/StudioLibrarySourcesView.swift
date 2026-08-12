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
            Button("Cancel", role: .cancel) { sourcePendingRemoval = nil }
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
            Button("Cancel", role: .cancel) { sourcePendingRelease = nil }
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
            .disabled(isRunning || !canManage)

            Text(source.isRecursive
                 ? "Scans safe regular ISO files in this folder and its subfolders."
                 : "Scans ISO files immediately inside this folder only.")
                .font(.caption2)
                .foregroundStyle(.secondary)

            DisclosureGroup("File patterns", isExpanded: $isPatternEditorExpanded) {
                patternEditor
            }
            .font(.caption.weight(.semibold))
            .disabled(isRunning || !canManage)
            .accessibilityIdentifier("librarySource.\(source.id.uuidString).patterns")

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
                .accessibilityIdentifier("librarySource.\(source.id.uuidString).includePatterns")

            TextField("Exclude patterns (optional)", text: $excludePatternsText, axis: .vertical)
                .lineLimit(1...3)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("librarySource.\(source.id.uuidString).excludePatterns")

            if let patternError {
                Label(patternError, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(StudioPalette.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: StudioSpacing.small) {
                Button("Save patterns", action: savePatterns)
                    .buttonStyle(.bordered)
                    .disabled(isRunning || !canManage)
                    .accessibilityIdentifier("librarySource.\(source.id.uuidString).savePatterns")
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
        .accessibilityIdentifier("librarySource.\(source.id.uuidString).enabled")
        Toggle(
            "Include subfolders",
            isOn: Binding(
                get: { source.isRecursive },
                set: { isRecursive in setRecursive(isRecursive) }
            )
        )
        .accessibilityIdentifier("librarySource.\(source.id.uuidString).recursive")
        Toggle(
            "Ask Every Time",
            isOn: Binding(
                get: { source.accessPolicy == .askEveryTime },
                set: { asksEveryTime in
                    setAccessPolicy(asksEveryTime ? .askEveryTime : .persistedBookmark)
                }
            )
        )
        .accessibilityIdentifier("librarySource.\(source.id.uuidString).askEveryTime")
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
        if source.accessPolicy == .askEveryTime {
            StudioLibrarySourcePickerButton(
                title: "Authorize & scan…",
                systemImage: "person.badge.key",
                replacingSourceID: source.id
            )
            .disabled(isRunning || !canManage || !source.isEnabled || source.isAccessReleased)
            .accessibilityIdentifier("librarySource.\(source.id.uuidString).authorizeAndScan")
        } else {
            Button("Scan now", action: scan)
                .disabled(isRunning || !canScan || !source.isEnabled || source.isAccessReleased)
                .accessibilityIdentifier("librarySource.\(source.id.uuidString).scan")
        }
        StudioLibrarySourcePickerButton(
            title: source.bookmarkIsStale ? "Repair bookmark…" : "Replace folder…",
            systemImage: "folder.badge.gearshape",
            replacingSourceID: source.id
        )
        .disabled(isRunning || !canManage)
        Button("Release access", role: .destructive, action: release)
            .disabled(isRunning || !canManage || source.isAccessReleased)
            .accessibilityIdentifier("librarySource.\(source.id.uuidString).release")
        Button("Prune derived cache", action: pruneCache)
            .disabled(isRunning || !canManage)
            .accessibilityIdentifier("librarySource.\(source.id.uuidString).pruneCache")
        Button("Remove", role: .destructive, action: remove)
            .disabled(isRunning || !canManage)
            .accessibilityIdentifier("librarySource.\(source.id.uuidString).remove")
    }

    private var availabilityTitle: String {
        source.availability.displayTitle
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
