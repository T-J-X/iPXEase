import Foundation
import SwiftUI
import PXECore

extension StudioLibrarySourceAvailability {
    var toneColor: Color {
        switch self {
        case .available: StudioPalette.mint
        case .staleBookmark: StudioPalette.amber
        case .permissionDenied, .volumeMissing, .failed, .unavailable: StudioPalette.rose
        case .unknown: .secondary
        }
    }
}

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

    @State private var sourcePendingRemoval: StudioDialogReview<StudioLibrarySource>?
    @State private var sourcePendingRelease: StudioDialogReview<StudioLibrarySource>?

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

            if let notice = model.folderObservationNotice {
                Label(notice, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if presentation != .onboarding, let sourceID = model.folderBrowserSourceID {
                StudioFolderObservationBrowser(sourceID: sourceID)
                    .id(sourceID)
            }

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
            isPresented: StudioDialogReview.isPresented($sourcePendingRemoval),
            titleVisibility: .visible,
            presenting: sourcePendingRemoval?.presentation
        ) { review in
            Button("Remove ISO Folder", role: .destructive) {
                review.finish($sourcePendingRemoval) { model.removeLibrarySource($0) }
            }
            .studioControlAvailability(sourceConfirmationAvailability(review.value))
            .accessibilityIdentifier(StudioControlID.LibrarySources.removalConfirm)
            Button("Cancel", role: .cancel) { review.finish($sourcePendingRemoval) }
                .accessibilityIdentifier(StudioControlID.LibrarySources.removalCancel)
        } message: { _ in
            Text("IPXease removes the saved folder grant and its discovery records. Files in the folder are never deleted.")
        }
        .confirmationDialog(
            "Release access to this folder?",
            isPresented: StudioDialogReview.isPresented($sourcePendingRelease),
            titleVisibility: .visible,
            presenting: sourcePendingRelease?.presentation
        ) { review in
            Button("Release Folder Access", role: .destructive) {
                review.finish($sourcePendingRelease) { model.releaseLibrarySource($0) }
            }
            .studioControlAvailability(sourceConfirmationAvailability(review.value))
            .accessibilityIdentifier(StudioControlID.LibrarySources.releaseConfirm)
            Button("Cancel", role: .cancel) { review.finish($sourcePendingRelease) }
                .accessibilityIdentifier(StudioControlID.LibrarySources.releaseCancel)
        } message: { _ in
            Text("IPXease stops using this folder and keeps its catalog history. The source is not deleted; choose it again to relink.")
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
                StudioLibrarySourceRow(source: source, index: index,
                    sourceCount: model.librarySources.count,
                    release: { sourcePendingRelease = .init(source) },
                    remove: { sourcePendingRemoval = .init(source) })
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
                        : .enabled("Reload the saved source folders.")
                )
                .accessibilityIdentifier(retryIdentifier)
            }
        }
        .accessibilityElement(children: .combine)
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
        if let reason = model.librarySourceReviewFailure(source) { return .disabled(reason) }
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
    @Environment(StudioAppModel.self) private var model
    let source: StudioLibrarySource
    let index: Int
    let sourceCount: Int
    let release: () -> Void
    let remove: () -> Void
    @State private var draft: StudioFolderSourceDraft
    @State private var settingsExpanded = false
    @State private var isApplying = false
    @State private var draftError: String?

    init(source: StudioLibrarySource, index: Int, sourceCount: Int,
         release: @escaping () -> Void, remove: @escaping () -> Void) {
        self.source = source
        self.index = index
        self.sourceCount = sourceCount
        self.release = release
        self.remove = remove
        _draft = State(initialValue: StudioFolderSourceDraft(source: source))
    }
    private var status: FolderSourceReconciliationStatus? { model.folderObservationStatuses[source.id] }
    private var hasActiveScan: Bool {
        status.map { [.queued, .opening, .scanning, .cancelling].contains($0.phase) } ?? false
    }
    private var canChangeSavedSource: Bool {
        !draft.hasChanges && !isApplying && model.canManageLibrarySources && !model.isLibrarySourceOperationRunning(source.id)
    }
    private var phaseTitle: String {
        guard let status else { return source.availability.displayTitle }
        switch status.phase {
        case .disabled: return "Scanning off"
        case .authorizationRequired: return "Permission on request"
        case .queued: return "Queued"
        case .opening: return "Opening folder"
        case .scanning: return "Scanning"
        case .cancelling: return "Cancelling"
        case .idle: return status.observationMode == .eventHistory ? "Watching" : "Waiting"
        case .offline: return "Folder unavailable"
        case .failed: return "Scan needs attention"
        case .suspended: return "Paused for sleep"
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            HStack(alignment: .firstTextBaseline) {
                Label(source.name, systemImage: "folder.fill").font(.headline)
                Spacer(minLength: 8)
                Text(phaseTitle).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
            Text(source.folderDisplayHint).font(.caption).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle)
            if hasActiveScan {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(status?.phase == .cancelling ? "Releasing folder resources…" :
                        "\(status?.progress.visitedEntries ?? 0) entries checked · \(status?.progress.discoveredImages ?? 0) ISO files")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(StudioControlID.LibrarySources.control("scanProgress", id: source.id))
            } else if let completed = status?.lastCompletedAt ?? source.lastScanSucceededAt {
                HStack(spacing: 3) {
                    Text("Last completed").font(.caption2)
                    Text(completed, style: .relative).font(.caption2)
                }.foregroundStyle(.secondary)
            }
            if let status, status.observationMode == .polling {
                Text("This drive uses periodic rescans.").font(.caption2).foregroundStyle(.secondary)
            }
            if let detail = status?.detail ?? source.errorMessage, !detail.isEmpty {
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Button {
                settingsExpanded.toggle()
            } label: {
                HStack(spacing: StudioSpacing.small) {
                    Image(systemName: settingsExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.semibold))
                        .frame(width: 12)
                        .accessibilityHidden(true)
                    Text("Folder settings")
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Folder settings")
            .accessibilityValue(settingsExpanded ? "Expanded" : "Collapsed")
            .accessibilityIdentifier(StudioControlID.LibrarySources.control("settings", id: source.id))

            if settingsExpanded {
                VStack(alignment: .leading, spacing: StudioSpacing.small) {
                    TextField("Folder name", text: $draft.name).textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier(StudioControlID.LibrarySources.control("name", id: source.id))
                    // One editable control tree at every window size.
                    Toggle("Scan this folder", isOn: $draft.isEnabled)
                        .accessibilityIdentifier(StudioControlID.LibrarySources.control("enabled", id: source.id))
                    Toggle("Include subfolders", isOn: $draft.isRecursive)
                        .accessibilityIdentifier(StudioControlID.LibrarySources.control("recursive", id: source.id))
                    Picker("Folder access", selection: $draft.accessPolicy) {
                        Text("Remember this folder").tag(StudioLibrarySourceAccessPolicy.persistedBookmark)
                        Text("Ask Every Time").tag(StudioLibrarySourceAccessPolicy.askEveryTime)
                    }
                    .accessibilityIdentifier(StudioControlID.LibrarySources.control("accessPolicy", id: source.id))
                    Text("Remembered folders can update automatically. Ask Every Time permits one scan after you select the folder.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Text("Include patterns").font(.caption.weight(.semibold))
                    TextEditor(text: $draft.includeText).font(.caption.monospaced()).frame(height: 66)
                        .accessibilityIdentifier(StudioControlID.LibrarySources.control("includePatterns", id: source.id))
                    Text("Exclude patterns").font(.caption.weight(.semibold))
                    TextEditor(text: $draft.excludeText).font(.caption.monospaced()).frame(height: 66)
                        .accessibilityIdentifier(StudioControlID.LibrarySources.control("excludePatterns", id: source.id))
                    Text("One filename pattern per line; * and ? are supported. Settings take effect after Apply.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if !draft.savedConfigurationMatches(source) {
                        Text("The saved settings changed. Cancel to load them before applying your edits.")
                            .font(.caption).foregroundStyle(StudioPalette.amber)
                    }
                    if let draftError {
                        Text(draftError).font(.caption).foregroundStyle(StudioPalette.amber)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack {
                        Button(isApplying ? "Applying…" : "Apply", action: applyDraft)
                            .buttonStyle(.borderedProminent)
                            .disabled(!draft.hasChanges || isApplying || !model.canManageLibrarySources)
                            .accessibilityIdentifier(StudioControlID.LibrarySources.control("apply", id: source.id))
                        Button("Cancel") {
                            draft = StudioFolderSourceDraft(source: source)
                            draftError = nil
                        }
                        .disabled(isApplying || (!draft.hasChanges && draftError == nil))
                        .accessibilityIdentifier(StudioControlID.LibrarySources.control("cancelDraft", id: source.id))
                    }
                    if !model.canManageLibrarySources {
                        Text(model.librarySourceManagementHelp).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .disabled(isApplying)
                .padding(.top, StudioSpacing.small)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), alignment: .leading)], alignment: .leading, spacing: 8) {
                if hasActiveScan {
                    Button("Cancel scan") { model.cancelFolderSourceScan(source.id) }
                        .disabled(status?.phase == .cancelling)
                        .accessibilityIdentifier(StudioControlID.LibrarySources.control("cancelScan", id: source.id))
                } else if source.accessPolicy == .askEveryTime {
                    StudioLibrarySourcePickerButton(title: "Authorize & scan…", systemImage: "person.badge.key", replacingSourceID: source.id)
                        .disabled(!canChangeSavedSource || !source.isEnabled || source.isAccessReleased)
                        .accessibilityIdentifier(StudioControlID.LibrarySources.control("authorizeAndScan", id: source.id))
                } else {
                    Button("Scan now") { model.scanLibrarySource(source.id) }
                        .disabled(!canChangeSavedSource || !model.canRunManualScan || !source.isEnabled || source.isAccessReleased)
                        .accessibilityIdentifier(StudioControlID.LibrarySources.control("scan", id: source.id))
                }
                Button("Browse ISO files") { model.browseFolderSource(source.id) }
                    .disabled(!model.supportsFolderObservation)
                    .accessibilityIdentifier(StudioControlID.LibrarySources.control("browse", id: source.id))
                StudioLibrarySourcePickerButton(title: "Reconnect folder…", systemImage: "folder.badge.gearshape", replacingSourceID: source.id)
                    .disabled(!canChangeSavedSource)
                Button("Move earlier") { model.moveLibrarySource(source.id, by: -1) }
                    .disabled(!canChangeSavedSource || index == 0)
                    .accessibilityIdentifier(StudioControlID.LibrarySources.control("moveEarlier", id: source.id))
                Button("Move later") { model.moveLibrarySource(source.id, by: 1) }
                    .disabled(!canChangeSavedSource || index + 1 == sourceCount)
                    .accessibilityIdentifier(StudioControlID.LibrarySources.control("moveLater", id: source.id))
                Button("Prune derived cache") { model.pruneLibrarySourceDerivedCache(source.id) }
                    .disabled(!canChangeSavedSource)
                    .help("Remove disposable discovery and unpinned derived PXE cache for this folder. Active payloads and source ISOs are preserved.")
                    .accessibilityIdentifier(StudioControlID.LibrarySources.control("pruneCache", id: source.id))
                Button("Release access", role: .destructive, action: release).disabled(!canChangeSavedSource || source.isAccessReleased)
                    .accessibilityIdentifier(StudioControlID.LibrarySources.control("release", id: source.id))
                Button("Remove", role: .destructive, action: remove).disabled(!canChangeSavedSource)
                    .accessibilityIdentifier(StudioControlID.LibrarySources.control("remove", id: source.id))
            }.buttonStyle(.bordered)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(StudioControlID.LibrarySources.row(id: source.id))
        .onChange(of: source.revision) { _, _ in
            if !draft.hasChanges && !isApplying { draft = StudioFolderSourceDraft(source: source) }
        }
    }
    private func applyDraft() {
        isApplying = true
        draftError = nil
        let submittedDraft = draft
        Task { @MainActor in
            defer { isApplying = false }
            do { draft = StudioFolderSourceDraft(source: try await model.applyFolderSourceDraft(submittedDraft)) }
            catch { draftError = error.localizedDescription }
        }
    }
}

private struct StudioFolderObservationBrowser: View {
    @Environment(StudioAppModel.self) private var model
    let sourceID: UUID
    @State private var query = ""
    private var window: StudioFolderPageWindow { model.folderPageWindow }
    private var source: StudioLibrarySource? { model.librarySources.first { $0.id == sourceID } }
    private var canUsePage: Bool {
        !window.isLoading && window.isCurrentContext && window.page?.sourceID == sourceID && window.page?.sourceRevision == source?.revision &&
            source?.isEnabled == true && source?.isAccessReleased == false && model.canManageLibrarySources
    }
    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            HStack {
                Label("ISO files in \(source?.name ?? "selected folder")", systemImage: "opticaldisc").font(.headline)
                Spacer(minLength: 8)
                Button("Close") { model.closeFolderBrowser() }
            }
            TextField("Search filenames or paths", text: $query)
                .textFieldStyle(.roundedBorder)
                .onSubmit { model.browseFolderSource(sourceID, query: query) }
                .accessibilityIdentifier("librarySources.browser.search")
            HStack {
                Button("Search") { model.browseFolderSource(sourceID, query: query) }
                Button("First page") { model.firstFolderPage() }
                if window.isLoading { ProgressView().controlSize(.small) }
            }.buttonStyle(.bordered)
            if let failure = window.failure {
                Text(failure).font(.caption).foregroundStyle(StudioPalette.amber)
                Button("Retry page") { model.retryFolderPage() }
            }
            if let page = window.page {
                let pageSourceName = model.librarySources.first { $0.id == page.sourceID }?.name ?? "Retained folder"
                let summary: LocalizedStringKey = page.totalCount == 1
                    ? "1 ISO file in \(pageSourceName) · Page \(window.pageNumber)"
                    : "\(page.totalCount) ISO files in \(pageSourceName) · Page \(window.pageNumber)"
                Text(summary)
                    .font(.caption).foregroundStyle(.secondary)
                if window.isLoading || !model.folderPageMatchesCommittedSource {
                    Text("Showing retained results from the previous selection while this request is unresolved.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if page.images.isEmpty {
                    Text(window.query.isEmpty ? "No ISO files have been recorded for this folder." : "No ISO files match this search.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(page.images, id: \.id) { image in
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: "opticaldisc").foregroundStyle(.secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(image.filename).font(.callout.weight(.medium))
                                        Text(image.relativePath).font(.caption2).foregroundStyle(.secondary)
                                            .lineLimit(2).truncationMode(.middle)
                                        Text(image.availability.rawValue.capitalized).font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 8)
                                    VStack(alignment: .trailing, spacing: 4) {
                                        Button("Verify") { model.reconcileLibrarySourceObservation(image.id) }
                                            .disabled(!canUsePage || !isAvailable(image))
                                        if image.identity == nil {
                                            Button("Add to Library") { model.fastAddLibrarySourceObservationAsReference(image.id) }
                                                .disabled(!canUsePage || !isAvailable(image))
                                        } else if image.identity?.state == .verifiedUnmatched {
                                            Button("Add reference") { model.addLibrarySourceObservationAsReference(image.id) }
                                                .disabled(!canUsePage || !isAvailable(image))
                                        }
                                    }.buttonStyle(.bordered).controlSize(.small)
                                }
                                .accessibilityElement(children: .contain)
                                Divider()
                            }
                        }
                    }.frame(minHeight: 140, maxHeight: 360)
                }
                HStack {
                    Button("Previous") { model.previousFolderPage() }.disabled(!model.canGoPreviousFolderPage)
                    Button("Next") { model.nextFolderPage() }.disabled(!model.canGoNextFolderPage)
                    Spacer(minLength: 8)
                    Text("Up to 256 files per page").font(.caption2).foregroundStyle(.secondary)
                }.buttonStyle(.bordered)
            } else if window.isLoading {
                Label("Loading ISO records…", systemImage: "clock").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(StudioSpacing.medium)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityIdentifier("librarySources.browser")
    }
    private func isAvailable(_ image: DiscoveredLibraryImage) -> Bool {
        image.availability == .available || image.availability == .changed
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
