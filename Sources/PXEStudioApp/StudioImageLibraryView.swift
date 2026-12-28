import AppKit
import PXECore
import SwiftUI

enum StudioImageLibraryControlsLayoutPolicy {
    static let wideMinimumWidth: CGFloat = 760
}

enum StudioImageLibraryTableLayoutPolicy {
    // Compare against the table's actual post-padding detail proposal. Media
    // name and readiness remain visible when the sidebar or inspector reduces
    // the room available for secondary metadata.
    static let firmwareMinimumWidth: CGFloat = 700
    static let metadataMinimumWidth: CGFloat = 1_000
}

enum StudioImageLibraryImportSelection {
    static func isoURLs(from urls: [URL]) -> [URL] {
        urls.filter { $0.pathExtension.caseInsensitiveCompare("iso") == .orderedSame }
    }
}

/// A connection can open before it has supplied a current catalog.
/// The saved names remain useful while the operator retries the read.
struct StudioCachedCatalogNotice: View {
    @Environment(StudioAppModel.self) private var model
    let controlID: String

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            Label(model.cachedCatalogHelp, systemImage: "clock.arrow.circlepath")
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if model.usesPrivilegedService, model.helperStatus != .enabled {
                SettingsLink {
                    Label("Open Settings", systemImage: "gearshape")
                }
                .accessibilityIdentifier(controlID + ".settings")
            } else {
                Button("Refresh Catalog", systemImage: "arrow.clockwise") {
                    model.reconcileServiceState()
                }
                .disabled(model.isRefreshingCachedCatalog)
                .accessibilityIdentifier(controlID)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct StudioImageLibraryView: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var searchQuery = ""
    @State private var layout: StudioImageLibraryLayout = .table
    @State private var filter: StudioImageLibraryFilter = .all
    @State private var sort: StudioImageLibrarySort = .name
    @State private var isDropTargeted = false
    @State private var selectionAnchor: UUID?
    @State private var isShowingISOFolders = false
    @State private var isShowingCompactView = false
    @State private var isShowingCompactManage = false
    @State private var imageGridAvailableWidth: CGFloat = 0

    private var filteredImages: [StudioBootImage] {
        StudioImageLibraryQuery.results(
            in: model.snapshot.images,
            searchText: searchQuery,
            filter: filter,
            sort: sort
        )
    }

    var body: some View {
        @Bindable var model = model
        let displayedImages = filteredImages
        let selectionIsHidden = !model.selectedImageIDs.isEmpty
            && !displayedImages.contains { model.selectedImageIDs.contains($0.id) }

        GeometryReader { geometry in
            VStack(alignment: .leading, spacing: 0) {
                // Keep the search field outside the native results container.
                // Replacing a Table with the no-match ScrollView must not
                // replace an inset's header or discard its field editor.
                header(
                    controlsWidth: max(0, geometry.size.width - 2 * StudioSpacing.xLarge),
                    selectionIsHidden: selectionIsHidden
                )
                    .padding(.horizontal, StudioSpacing.xLarge)
                    .padding(.top, StudioSpacing.xLarge)
                    .padding(.bottom, StudioSpacing.large)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if model.isPresentingCachedCatalog {
                    StudioCachedCatalogNotice(controlID: "images.refreshCatalog")
                        .padding(.horizontal, StudioSpacing.xLarge)
                        .padding(.bottom, StudioSpacing.medium)
                }

                GeometryReader { collectionGeometry in
                    content(
                        images: displayedImages,
                        availableWidth: max(0, collectionGeometry.size.width - 2 * StudioSpacing.xLarge)
                    )
                        // Bound the native Table to the space left by the
                        // header so its ideal height cannot expand the window.
                        .frame(
                            width: collectionGeometry.size.width,
                            height: collectionGeometry.size.height,
                            alignment: .topLeading
                        )
                }
            }
            .frame(
                width: geometry.size.width,
                height: geometry.size.height,
                alignment: .topLeading
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { dropBackground }
        .overlay { dropOverlay }
        .dropDestination(for: URL.self, isEnabled: model.canImportImage) { urls, _ in
            let isos = StudioImageLibraryImportSelection.isoURLs(from: urls)
            guard !isos.isEmpty else { return }
            // Keep drag-and-drop consistent with the multi-select importer:
            // every dropped ISO enters the ordered batch and gets progress,
            // revision-bound retries, and per-file error reporting.
            model.importImages(at: isos)
        }
        .onDropSessionUpdated { session in
            switch session.phase {
            case .entering, .active:
                isDropTargeted = model.canImportImage
            case .exiting, .ended(_), .dataTransferCompleted:
                isDropTargeted = false
            @unknown default:
                isDropTargeted = false
            }
        }
        // The drag/drop hosting wrapper can otherwise orphan the page header
        // from the main window's AX subtree on macOS 27. Make the rendered
        // page an explicit containing group and keep one stable screen marker
        // that exact-window automation and assistive technologies can reach.
        .accessibilityElement(children: .contain)
        .sheet(isPresented: Binding(
            get: { model.imageRemovalPreflight != nil },
            set: { [preflight = model.imageRemovalPreflight] isPresented in
                if !isPresented, let preflight {
                    model.cancelImageRemoval(preflight)
                }
            }
        )) {
            if let preflight = model.imageRemovalPreflight {
                let selectedRemovalImageName = model.pendingRemovalImage?.name ?? "Not reported"
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    ScrollView {
                            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Remove \(selectedRemovalImageName)?")
                                        .font(StudioTypography.sectionTitle)
                                    Text("Selected image: \(selectedRemovalImageName)")
                                        .font(.body.weight(.semibold))
                                        .lineLimit(nil)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text("Decision: \(removalDecision(for: preflight, at: context.date))")
                                        .font(.caption)
                                        .foregroundStyle(
                                            preflight.canExecute(at: context.date)
                                                ? StudioPalette.mint
                                                : StudioPalette.amber
                                        )
                                    if preflight.canExecute, !preflight.canExecute(at: context.date) {
                                        Text("This confirmation expired. Cancel this review and choose Remove Image again.")
                                            .font(.caption)
                                            .foregroundStyle(StudioPalette.amber)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("Removal scope")
                                    .font(StudioTypography.caption)
                                    .foregroundStyle(.secondary)
                                Text(removalScopeText(for: preflight.resolvedTargets))
                                    .font(StudioTypography.body)
                                    .multilineTextAlignment(.leading)
                                    .lineLimit(nil)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            VStack(alignment: .leading, spacing: StudioSpacing.small) {
                                Text("Targets")
                                    .font(StudioTypography.caption)
                                    .foregroundStyle(.secondary)

                                if preflight.resolvedTargets.isEmpty {
                                    Text("No targets resolved")
                                        .font(StudioTypography.body)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(nil)
                                        .fixedSize(horizontal: false, vertical: true)
                                } else {
                                    ForEach(Array(preflight.resolvedTargets.enumerated()), id: \.offset) { index, target in
                                        GroupBox {
                                            VStack(alignment: .leading, spacing: StudioSpacing.small) {
                                                Text("Target #\(index + 1)")
                                                    .font(StudioTypography.caption)
                                                    .foregroundStyle(.secondary)

                                                StudioPropertyRow(title: "Target", value: "\(index + 1). \(targetDisplayName(for: target.target))")
                                                StudioPropertyRow(title: "Target type", value: targetTypeLabel(target.target))
                                                StudioPropertyRow(title: "Ownership", value: target.ownership.label)
                                                StudioPropertyRow(title: "State", value: targetStateLabel(target.exists))
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                    }
                                }
                            }

                            StudioPropertyRow(title: "Referenced original", value: referencedOriginalText)
                            StudioPropertyRow(title: "Reclaimed storage", value: reclaimedStorageText)

                            VStack(alignment: .leading, spacing: StudioSpacing.small) {
                                Text("Blockers")
                                    .font(StudioTypography.caption)
                                    .foregroundStyle(.secondary)
                                if preflight.blockers.isEmpty {
                                    Text("None")
                                        .font(StudioTypography.body)
                                        .lineLimit(nil)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .foregroundStyle(.secondary)
                                } else {
                                    VStack(alignment: .leading, spacing: 2) {
                                        ForEach(preflight.blockers, id: \.self) { blocker in
                                            Text("• \(blocker)")
                                                .font(StudioTypography.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(nil)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                }
                            }

                            if model.isImageRemovalRunning(preflight.imageID) {
                                HStack(spacing: StudioSpacing.small) {
                                    ProgressView()
                                    Text("Removing…")
                                        .font(StudioTypography.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }

                            HStack(spacing: StudioSpacing.small) {
                                Button("Cancel", role: .cancel) {
                                    model.cancelImageRemoval(preflight)
                                }
                                .buttonStyle(.bordered)
                                .studioControlAvailability(
                                    model.isImageRemovalRunning(preflight.imageID)
                                        ? .disabled("Wait for the image-removal mutation to finish.")
                                        : .enabled("Close this review without removing anything.")
                                )
                                .accessibilityIdentifier(StudioControlID.Images.cancelRemoval)

                                Button("Remove Image", role: .destructive) {
                                    model.executeImageRemoval(preflight)
                                }
                                .buttonStyle(.borderedProminent)
                                .studioControlAvailability(
                                    removalExecutionAvailability(preflight, at: context.date)
                                )
                                .accessibilityIdentifier(StudioControlID.Images.confirmRemoval)
                            }
                            }
                            .padding(StudioSpacing.large)
                    }
                    .interactiveDismissDisabled(model.isImageRemovalRunning(preflight.imageID))
                    .frame(maxWidth: 740)
                }
            }
        }
        .sheet(isPresented: $model.isShowingBulkOrganizer) {
            StudioBulkOrganizationSheet()
        }
        .sheet(isPresented: $isShowingISOFolders) {
            StudioISOFoldersSheet()
                .environment(model)
        }
        .onChange(of: model.imageLocationManagerImageID) { _, newValue in
            if newValue != nil {
                openWindow(id: "image-locations")
            } else {
                dismissWindow(id: "image-locations")
            }
        }
        .task(id: model.pendingImageRevealID) {
            guard let imageID = model.pendingImageRevealID else { return }
            await Task.yield()
            guard !Task.isCancelled, model.destination == .images,
                  model.pendingImageRevealID == imageID,
                  model.snapshot.images.contains(where: { $0.id == imageID }) else { return }
            searchQuery = ""
            filter = .all
            model.selectedImageIDs = [imageID]
            model.pendingImageRevealID = nil
            model.presentInspector()
        }
    }

    @ViewBuilder
    private func content(images displayedImages: [StudioBootImage], availableWidth: CGFloat) -> some View {
        if model.snapshot.images.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    GroupBox {
                        StudioImageLibraryEmptyState()
                    }
                    .accessibilityIdentifier("images.emptyState")
                    .padding(StudioSpacing.xLarge)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("images.collection")
        } else if displayedImages.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(spacing: StudioSpacing.medium) {
                        StudioEmptyState(
                            symbol: "magnifyingglass",
                            title: "No matching images",
                            detail: "Try another name, release, architecture, or operating-system family, or show every image in your library."
                        )
                        Button("Clear Search & Filters", systemImage: "line.3.horizontal.decrease.circle") {
                            clearSearchAndFilters()
                        }
                        .buttonStyle(.glass)
                        .accessibilityIdentifier(StudioControlID.Images.clearSearchAndFilters)
                    }
                    .padding(StudioSpacing.xLarge)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("images.collection")
        } else {
            switch layout {
            case .grid:
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        imageGrid(displayedImages)
                            .padding(.horizontal, StudioSpacing.xLarge)
                            .padding(.bottom, StudioSpacing.xLarge)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .accessibilityIdentifier("images.collection")
            case .table:
                imageTable(displayedImages, availableWidth: availableWidth)
                    .padding(.horizontal, StudioSpacing.xLarge)
                    .padding(.bottom, StudioSpacing.xLarge)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .accessibilityIdentifier("images.collection")
            }
        }
    }

    private func header(controlsWidth: CGFloat, selectionIsHidden: Bool) -> some View {
        VStack(alignment: .leading, spacing: StudioSpacing.medium) {
            HStack(spacing: StudioSpacing.medium) {
                StudioPageHeader(
                    title: "Image Library",
                    subtitle: "\(model.snapshot.images.count) images · \(model.readyImageCount) ready",
                    symbol: StudioDestination.images.symbol,
                    accessibilityIdentifier: StudioControlID.Images.screen
                )
                Spacer(minLength: StudioSpacing.small)
                importButton
            }

            libraryControls(availableWidth: controlsWidth)
            if !model.selectedImageIDs.isEmpty { selectionActions }
            if selectionIsHidden {
                HStack(spacing: StudioSpacing.small) {
                    Label("Your selection is hidden by the current search or filter.", systemImage: "eye.slash")
                        .font(StudioTypography.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button("Show Selection", systemImage: "eye") {
                        clearSearchAndFilters()
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .help("Clear search and filters to show the selected images.")
                    .accessibilityIdentifier(StudioControlID.Images.showHiddenSelection)
                }
            }

            if model.isImporting, model.importBatchTotal > 0 {
                StudioISOImportProgressCard(
                    total: model.importBatchTotal,
                    completed: model.importBatchCompleted,
                    filename: model.importBatchCurrentFilename,
                    job: model.currentImportJob,
                    isCancelling: model.isCancellingImport
                )
            }

        }
    }

    private func clearSearchAndFilters() {
        searchQuery = ""
        filter = .all
    }

    private func libraryControls(availableWidth: CGFloat) -> some View {
        let isWide = availableWidth - 2 * StudioSpacing.small
            >= StudioImageLibraryControlsLayoutPolicy.wideMinimumWidth
        // Reflow the same native search field instead of selecting between two
        // independent field editors. AnyLayout preserves child identity while
        // the window, sidebar, or inspector changes the available width.
        let arrangement = isWide
            ? AnyLayout(HStackLayout(alignment: .center, spacing: StudioSpacing.small))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: StudioSpacing.small))

        return arrangement {
            StudioImageLibrarySearchField(query: $searchQuery)
            HStack(spacing: StudioSpacing.small) {
                if isWide {
                    wideFilterPicker
                    sortPicker
                    layoutPicker
                } else {
                    compactViewButton
                }
                manageSourcesButton
                if !isWide {
                    compactManageButton
                    Spacer(minLength: 0)
                    layoutPicker
                }
            }
            .fixedSize(horizontal: isWide, vertical: false)
            .frame(maxWidth: isWide ? nil : .infinity, alignment: .leading)
        }
        .controlSize(.regular)
        .padding(StudioSpacing.small)
        .background(StudioPalette.groupedSurface, in: RoundedRectangle(cornerRadius: StudioRadius.group))
    }

    private var selectionActions: some View {
        HStack(spacing: StudioSpacing.small) {
            Text("\(model.selectedImageIDs.count) selected")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Button("Details", systemImage: "info.circle") {
                model.presentInspector()
            }
            .accessibilityIdentifier("images.selection.details")
            manageLocationsButton
            organizeButton
            Menu {
                Button("Copy Image Names", systemImage: "doc.on.doc") {
                    let names = model.snapshot.images
                        .filter { model.selectedImageIDs.contains($0.id) }
                        .map(\.presentationTitle).joined(separator: "\n")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(names, forType: .string)
                }
                if let image = model.selectedImage {
                    Button("Copy SHA-256", systemImage: "number") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(image.checksum, forType: .string)
                    }
                    Divider()
                    removeSelectedButton
                }
            } label: {
                Label("Copy & More", systemImage: "doc.on.doc")
            }
            .accessibilityIdentifier("images.selection.copy")
            Spacer(minLength: 0)
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .padding(.horizontal, StudioSpacing.small)
        .frame(minHeight: 32)
    }

    private var wideFilterPicker: some View {
        Picker("Filter", selection: $filter) {
            ForEach(StudioImageLibraryFilter.allCases) { option in Text(option.rawValue).tag(option) }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .accessibilityIdentifier(StudioControlID.Images.filter)
    }

    private var sortPicker: some View {
        Picker("Sort", selection: $sort) {
            ForEach(StudioImageLibrarySort.allCases) { option in Text(option.rawValue).tag(option) }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .accessibilityIdentifier(StudioControlID.Images.sort)
    }

    private var layoutPicker: some View {
        Picker("Layout", selection: $layout) {
            ForEach(StudioImageLibraryLayout.allCases) { option in
                Label(option.title, systemImage: option.symbol).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 82)
        .accessibilityIdentifier(StudioControlID.Images.layout)
    }

    private var compactViewButton: some View {
        Button("View", systemImage: "line.3.horizontal.decrease.circle") {
            isShowingCompactView = true
        }
        .popover(isPresented: $isShowingCompactView, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                Text("View options")
                    .font(StudioTypography.sectionTitle)
                    .accessibilityIdentifier(StudioControlID.Images.compactViewPopover)

                Picker("Filter", selection: $filter) {
                    ForEach(StudioImageLibraryFilter.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier(StudioControlID.Images.filter)

                Picker("Sort", selection: $sort) {
                    ForEach(StudioImageLibrarySort.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier(StudioControlID.Images.sort)

                Picker("Layout", selection: $layout) {
                    ForEach(StudioImageLibraryLayout.allCases) { option in
                        Label(option.title, systemImage: option.symbol).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier(StudioControlID.Images.layout)

                HStack {
                    Spacer()
                    Button("Done", role: .cancel) {
                        isShowingCompactView = false
                    }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier(StudioControlID.Images.compactViewDone)
                }
            }
            .padding(StudioSpacing.large)
            .frame(width: 280, alignment: .leading)
        }
        .help("Choose the library filter, sort order, and layout")
        .accessibilityIdentifier(StudioControlID.Images.compactView)
    }

    private var manageSourcesButton: some View {
        StudioManageISOFoldersButton(action: showISOFolders)
    }

    private var compactManageButton: some View {
        Button("Manage", systemImage: "ellipsis.circle") {
            isShowingCompactManage = true
        }
        .popover(isPresented: $isShowingCompactManage, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: StudioSpacing.small) {
                Text("Manage images")
                    .font(StudioTypography.sectionTitle)
                    .accessibilityIdentifier(StudioControlID.Images.compactManagePopover)

                if !model.selectedImageIDs.isEmpty {
                    Button("Organize Selection…", systemImage: "tag") {
                        isShowingCompactManage = false
                        model.bulkImageMetadataResult = nil
                        model.isShowingBulkOrganizer = true
                    }
                    .studioControlAvailability(imageOrganizationAvailability)
                    .accessibilityIdentifier(StudioControlID.Images.organize)
                }

                if let selected = model.selectedImage {
                    Button("Image Details…", systemImage: "info.circle") {
                        isShowingCompactManage = false
                        presentDetails(for: selected)
                    }
                    .accessibilityIdentifier(StudioControlID.Images.control("detailsCompact", id: selected.id))

                    Button("Remove Image", systemImage: "trash", role: .destructive) {
                        isShowingCompactManage = false
                        model.prepareImageRemoval(for: selected.id)
                    }
                    .studioControlAvailability(imageRemovalAvailability(selected))
                    .accessibilityIdentifier(StudioControlID.Images.remove)

                    Button("Image Locations…", systemImage: "internaldrive") {
                        isShowingCompactManage = false
                        model.openImageLocationManager(for: selected.id)
                    }
                    .studioControlAvailability(imageLocationAvailability(selected))
                    .accessibilityIdentifier(StudioControlID.Images.control("locationsCompact", id: selected.id))
                }

                if model.selectedImageIDs.isEmpty {
                    Text("Select an image to view its details or manage its storage.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Divider()

                HStack {
                    Spacer()
                    Button("Done", role: .cancel) {
                        isShowingCompactManage = false
                    }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier(StudioControlID.Images.compactManageDone)
                }
            }
            .buttonStyle(.borderless)
            .padding(StudioSpacing.large)
            .frame(width: 280, alignment: .leading)
        }
        .help("Organize images and manage their storage locations or discovery folders")
        .accessibilityIdentifier(StudioControlID.Images.compactManage)
    }

    @ViewBuilder
    private var manageLocationsButton: some View {
        if let selected = model.selectedImage {
            Button("Locations…", systemImage: "internaldrive") {
                model.openImageLocationManager(for: selected.id)
            }
            .studioControlAvailability(imageLocationAvailability(selected))
            .accessibilityIdentifier(StudioControlID.Images.manageLocations)
        }
    }

    @ViewBuilder
    private var removeSelectedButton: some View {
        if let selected = model.selectedImage {
            Button("Remove Image", systemImage: "trash", role: .destructive) {
                model.prepareImageRemoval(for: selected.id)
            }
            .studioControlAvailability(imageRemovalAvailability(selected))
            .accessibilityIdentifier(StudioControlID.Images.remove)
        }
    }

    private var importButton: some View {
        Group {
            if model.isImporting {
                Button(role: .cancel) {
                    model.cancelImport()
                } label: {
                    Label(model.isCancellingImport ? "Cancelling…" : "Cancel Import", systemImage: "xmark.circle")
                }
                .buttonStyle(.bordered)
                .disabled(model.isCancellingImport)
                .help(model.isCancellingImport
                      ? "Wait for the current request and cleanup to finish. Completed imports stay in your library."
                      : "Cancel the current import and remove its uncommitted managed files")
                .accessibilityIdentifier(StudioControlID.Images.cancelImport)
            } else {
                Button {
                    model.presentImporter()
                } label: {
                    Label("Import ISO", systemImage: "plus")
                }
                .buttonStyle(.glassProminent)
                .tint(StudioPalette.primaryAction)
                .studioControlAvailability(model.importImageControlAvailability)
                .accessibilityIdentifier(StudioControlID.Images.importISO)
            }
        }
    }

    @ViewBuilder
    private var organizeButton: some View {
        if !model.selectedImageIDs.isEmpty {
            Button {
                model.bulkImageMetadataResult = nil
                model.isShowingBulkOrganizer = true
            } label: {
                Label("Organize", systemImage: "tag")
            }
            .buttonStyle(.bordered)
            .studioControlAvailability(imageOrganizationAvailability)
            .accessibilityIdentifier(StudioControlID.Images.organize)
        }
    }

    private var imageOrganizationAvailability: StudioControlAvailability {
        if model.selectedImageIDs.isEmpty { return .disabled("Select at least one image to organize.") }
        return imageOrganizationMutationAvailability
    }

    private var imageOrganizationMutationAvailability: StudioControlAvailability {
        if model.isImageMetadataOperationRunning {
            return .disabled("Wait for the current image metadata operation to finish.")
        }
        if !model.canManageImages { return .disabled(model.imageManagementHelp) }
        return .enabled("Apply categories or tags to the selected images without changing ISO bytes.")
    }

    private func imageLocationAvailability(_ image: StudioBootImage) -> StudioControlAvailability {
        if image.readiness == .importing {
            return .disabled("Wait for this image import to finish before managing its locations.")
        }
        if model.isImageLocationOperationRunning(image.id) {
            return .disabled("Wait for the current storage-location operation to finish.")
        }
        return StudioControlAvailability(
            isEnabled: model.canManageImageLocations,
            enabledHelp: model.imageLocationManagementHelp,
            disabledReason: model.imageLocationManagementHelp
        )
    }

    private func imageRemovalAvailability(_ image: StudioBootImage) -> StudioControlAvailability {
        if image.readiness == .importing {
            return .disabled("Wait for this image import to finish before reviewing removal.")
        }
        if model.isImageRemovalRunning(image.id) {
            return .disabled("Wait for the current removal preflight or mutation to finish.")
        }
        if !model.canManageImages { return .disabled(model.imageManagementHelp) }
        return .enabled("Review the exact image-removal scope before making any destructive change.")
    }

    private func showISOFolders() {
        isShowingISOFolders = true
    }

    private var referencedOriginalText: String {
        "User-owned referenced files stay in place"
    }

    private var reclaimedStorageText: String {
        "Exact size isn’t included in this preflight"
    }

    private func removalScopeText(for targets: [StudioResolvedImageRemovalTarget]) -> String {
        guard !targets.isEmpty else { return "Not reported" }
        return targets
            .map { "\(targetTypeLabel($0.target)) (\($0.ownership.label) · \(targetStateLabel($0.exists)))" }
            .joined(separator: "\n")
    }

    private func targetDisplayName(for target: String) -> String {
        targetTypeLabel(target)
    }

    private func targetTypeLabel(_ raw: String) -> String {
        let normalized = raw.lowercased()
        if normalized.hasPrefix("managedimagelocation(") {
            return "Managed ISO copy"
        }
        switch normalized {
        case "catalogrecord", "catalog_record": return "Catalog record"
        case "managedisocopy", "managed_iso_copy": return "Managed ISO copy"
        case "extractedassets", "extracted_assets": return "Extracted assets"
        default:
            let withSpaces = raw
                .replacingOccurrences(of: "_", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if withSpaces.isEmpty { return "Unknown target" }
            return String(withSpaces.prefix(1)).capitalized + withSpaces.dropFirst()
        }
    }

    private func removalDecision(
        for preflight: StudioImageRemovalPreflight,
        at date: Date
    ) -> String {
        if preflight.canExecute(at: date) { return "Allowed" }
        if preflight.canExecute { return "Expired — review again" }
        return "Blocked"
    }

    private func removalExecutionAvailability(
        _ preflight: StudioImageRemovalPreflight,
        at date: Date
    ) -> StudioControlAvailability {
        if model.isImageRemovalRunning(preflight.imageID) {
            return .disabled("Wait for the image-removal mutation to finish.")
        }
        if !preflight.canExecute {
            return .disabled(
                preflight.blockers.isEmpty
                    ? "The privileged helper blocked this removal."
                    : preflight.blockers.joined(separator: " ")
            )
        }
        if !preflight.canExecute(at: date) {
            return .disabled("This confirmation expired. Close it and request a new removal preflight.")
        }
        return .enabled("Remove only the catalog and managed targets listed in this review.")
    }

    private func targetStateLabel(_ exists: Bool) -> String {
        exists ? "Present" : "Missing"
    }

    private func imageGrid(_ displayedImages: [StudioBootImage]) -> some View {
        let columnCount = StudioWorkspaceLayoutPolicy.imageLibraryColumnCount(
            itemCount: displayedImages.count,
            availableWidth: imageGridAvailableWidth
        )
        let columns = Array(
            repeating: GridItem(
                .flexible(
                    minimum: StudioWorkspaceLayoutPolicy.imageLibraryMinimumCardWidth,
                    maximum: 420
                ),
                spacing: StudioWorkspaceLayoutPolicy.imageLibraryGridSpacing
            ),
            count: columnCount
        )

        return LazyVGrid(
            columns: columns,
            alignment: .center,
            spacing: StudioWorkspaceLayoutPolicy.imageLibraryGridSpacing
        ) {
            ForEach(displayedImages) { image in
                Button {
                    updateSelection(for: image, in: displayedImages)
                } label: {
                    StudioImageCard(image: image, isSelected: model.selectedImageIDs.contains(image.id))
                }
                .buttonStyle(.plain)
                .contextMenu { imageContextMenu(image) }
                .accessibilityIdentifier(
                    StudioControlID.Images.control("gridCard", id: image.id)
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .onGeometryChange(for: CGFloat.self) { geometry in
            geometry.size.width
        } action: { width in
            guard width.isFinite,
                  abs(imageGridAvailableWidth - width) >= 0.5 else { return }
            imageGridAvailableWidth = max(0, width)
        }
        // The workspace owns the single layout transition. A second
        // value-driven animation here races the native split-view resize and
        // makes cards visibly jump when the inspector/sidebar changes.
    }

    private func imageTable(
        _ displayedImages: [StudioBootImage],
        availableWidth: CGFloat
    ) -> some View {
        @Bindable var model = model
        let showsFirmware = availableWidth >= StudioImageLibraryTableLayoutPolicy.firmwareMinimumWidth
        let showsMetadata = availableWidth >= StudioImageLibraryTableLayoutPolicy.metadataMinimumWidth
        let secondaryColumnReservation: CGFloat = showsMetadata ? 600 : showsFirmware ? 360 : 190
        let imageIdealWidth = max(180, min(400, availableWidth - secondaryColumnReservation))
        return Table(displayedImages, selection: $model.selectedImageIDs) {
            TableColumn("Image") { image in
                Label {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(image.presentationTitle)
                            .font(StudioTypography.groupTitle)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(image.presentationTitle)
                        Text(image.metadataSummary)
                            // Native Table selection changes the row backdrop;
                            // caption2 + secondary is only borderline there.
                            // Preserve hierarchy with caption sizing while
                            // keeping the metadata legible in either state.
                            .font(StudioTypography.caption)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                } icon: {
                    Image(systemName: image.family.symbol).foregroundStyle(familyTint(image.family))
                }
            }
            .width(min: 180, ideal: imageIdealWidth)

            if showsFirmware {
                TableColumn("Firmware") { image in
                    Text(image.firmwareSummary).font(StudioTypography.caption)
                }
                .width(min: 120, ideal: 140, max: 160)
            }

            if showsMetadata {
                TableColumn("Integrity") { image in
                    Text(image.checksum).font(StudioTypography.log).lineLimit(1)
                }
                .width(min: 100, ideal: 140, max: 160)

                TableColumn("Size") { image in
                    Text(image.formattedSize).font(StudioTypography.caption.monospacedDigit())
                }
                .width(min: 80, ideal: 90, max: 100)
            }

            TableColumn("Status") { image in
                StudioStatusPill(
                    text: image.readiness.rawValue,
                    symbol: image.readiness.symbol,
                    color: StudioPalette.readinessColor(image.readiness)
                )
            }
            .width(min: 140, ideal: 140, max: 160)
        }
        .tableStyle(.inset)
        .alternatingRowBackgrounds(.disabled)
        .scrollContentBackground(.hidden)
        .background(StudioPalette.canvas)
        .contextMenu(forSelectionType: UUID.self) { targetIDs in
            if targetIDs.count == 1,
               let selected = displayedImages.first(where: { targetIDs.contains($0.id) }) {
                imageContextMenu(selected)
            } else if targetIDs.count > 1 {
                Button("Organize Selection…", systemImage: "tag") {
                    model.selectedImageIDs = targetIDs
                    model.bulkImageMetadataResult = nil
                    model.isShowingBulkOrganizer = true
                }
                .studioControlAvailability(imageOrganizationAvailability)
                .accessibilityIdentifier(StudioControlID.Images.organizeSelection)
            }
        } primaryAction: { targetIDs in
            guard targetIDs.count == 1,
                  let image = displayedImages.first(where: { targetIDs.contains($0.id) }) else { return }
            presentDetails(for: image)
        }
    }

    @ViewBuilder
    private func imageContextMenu(_ image: StudioBootImage) -> some View {
        Button("Show Details", systemImage: "info.circle") {
            presentDetails(for: image)
        }
        .help("Review this image's media details, boot readiness, and available actions.")
        .accessibilityIdentifier(StudioControlID.Images.control("inspector", id: image.id))
        Button("Organize Selection…", systemImage: "tag") {
            if !model.selectedImageIDs.contains(image.id) { model.selectedImageIDs = [image.id] }
            model.bulkImageMetadataResult = nil
            model.isShowingBulkOrganizer = true
        }
        .studioControlAvailability(imageOrganizationMutationAvailability)
        .accessibilityIdentifier(StudioControlID.Images.control("organize", id: image.id))
        Button("Manage Locations…", systemImage: "internaldrive") {
            model.selectedImageIDs = [image.id]
            model.openImageLocationManager(for: image.id)
        }
        .studioControlAvailability(imageLocationAvailability(image))
        .accessibilityIdentifier(StudioControlID.Images.control("locations", id: image.id))
        Divider()
        Button("Copy Image Name", systemImage: "doc.on.doc") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(image.presentationTitle, forType: .string)
        }
        .accessibilityIdentifier(StudioControlID.Images.control("copyName", id: image.id))
        Button("Copy SHA-256", systemImage: "number") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(image.checksum, forType: .string)
        }
        .accessibilityIdentifier(StudioControlID.Images.control("copyChecksum", id: image.id))
        Divider()
        Button("Remove Image", systemImage: "trash", role: .destructive) {
            model.prepareImageRemoval(for: image.id)
        }
        .studioControlAvailability(imageRemovalAvailability(image))
        .accessibilityIdentifier(StudioControlID.Images.control("remove", id: image.id))
    }

    private func presentDetails(for image: StudioBootImage) {
        model.selectedImageIDs = [image.id]
        model.presentInspector()
    }

    private func updateSelection(for image: StudioBootImage, in displayedImages: [StudioBootImage]) {
        let flags = NSApp.currentEvent?.modifierFlags ?? []
        if flags.contains(.shift),
           let anchor = selectionAnchor,
           let anchorIndex = displayedImages.firstIndex(where: { $0.id == anchor }),
           let targetIndex = displayedImages.firstIndex(where: { $0.id == image.id }) {
            model.selectedImageIDs.formUnion(displayedImages[min(anchorIndex, targetIndex)...max(anchorIndex, targetIndex)].map(\.id))
        } else if flags.contains(.command) {
            if model.selectedImageIDs.contains(image.id) { model.selectedImageIDs.remove(image.id) }
            else { model.selectedImageIDs.insert(image.id) }
            selectionAnchor = image.id
        } else {
            model.selectedImageIDs = [image.id]
            selectionAnchor = image.id
        }
    }

    private var dropBackground: some View {
        ZStack {
            Color.clear
            if isDropTargeted {
                StudioPalette.cyan.opacity(0.06)
                RoundedRectangle(cornerRadius: StudioRadius.elevated, style: .continuous)
                    .strokeBorder(StudioPalette.cyan, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    .padding(StudioSpacing.medium)
            }
        }
    }

    @ViewBuilder
    private var dropOverlay: some View {
        if isDropTargeted {
            Label("Drop ISO to import", systemImage: "square.and.arrow.down.fill")
                .font(StudioTypography.groupTitle)
                .foregroundStyle(StudioPalette.cyan)
                .padding(.horizontal, StudioSpacing.xLarge)
                .padding(.vertical, StudioSpacing.medium)
                .studioLiquidControl(in: Capsule(), tint: StudioPalette.cyan.opacity(0.18))
                .allowsHitTesting(false)
        }
    }
}

private struct StudioImageLibrarySearchField: View {
    @Binding var query: String

    var body: some View {
        HStack(spacing: StudioSpacing.small) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search images", text: $query)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier(StudioControlID.Images.search)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear image search")
                .help("Clear the image search text.")
                .accessibilityIdentifier(StudioControlID.Images.clearSearch)
            }
        }
        .frame(minWidth: 150, maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("images.searchControl")
    }
}

private struct StudioImageLibraryEmptyState: View {
    @Environment(StudioAppModel.self) private var model

    var body: some View {
        VStack(spacing: StudioSpacing.medium) {
            Image(systemName: "opticaldisc.fill")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(StudioPalette.cyan)
                .symbolRenderingMode(.hierarchical)
                .accessibilityHidden(true)
            Text(model.isCancellingImport ? "Finishing import cleanup"
                 : model.isImporting ? "Importing and verifying media" : "Build your boot library")
                .font(StudioTypography.sectionTitle)
            Text(model.isCancellingImport
                 ? "Waiting for the current request and cleanup to finish."
                 : model.isImporting
                 ? "IPXease is reading the selected ISO and checking its boot files."
                 : "Use Import ISO above to add installation media, or choose Source Folders to discover ISO files where they are stored.")
                .font(StudioTypography.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)

            Text("Your original files stay untouched. IPXease offers only verified media to network clients.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 180)
        .padding(StudioSpacing.page)
        .accessibilityElement(children: .contain)
    }

}

private struct StudioManageISOFoldersButton: View {
    let action: () -> Void

    var body: some View {
        Button("Source Folders…", systemImage: "folder.badge.gearshape", action: action)
            .help("Add, scan, replace, or remove read-only ISO source folders")
            .accessibilityIdentifier(StudioControlID.Images.manageSources)
    }
}

private struct StudioImageCard: View {
    let image: StudioBootImage
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topTrailing) {
                    familyTint(image.family).opacity(0.10)
                    .frame(height: 86)

                    if let artworkURL = image.artworkURL {
                        AsyncImage(url: artworkURL) { phase in
                            switch phase {
                            case .success(let artwork):
                                artwork
                                    .resizable()
                                    .scaledToFill()
                                    .overlay {
                                        StudioPalette.canvas.opacity(0.28)
                                    }
                            case .failure:
                                Color.clear
                            case .empty:
                                Color.primary.opacity(0.04)
                            @unknown default:
                                Color.clear
                            }
                        }
                        .frame(height: 86)
                        .clipped()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }

                    Image(systemName: image.family.symbol)
                        .font(.system(size: 34, weight: .medium))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(familyTint(image.family))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .zIndex(1)
                        .accessibilityHidden(true)

                    Text(image.family == .custom ? "ISO image" : image.family.rawValue)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(StudioSpacing.small)

                    if image.secureBoot {
                        Label("Secure Boot", systemImage: "checkmark.shield.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(StudioPalette.amber)
                            .padding(StudioSpacing.small)
                    }
                }

                VStack(alignment: .leading, spacing: StudioSpacing.small) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(image.presentationTitle).font(StudioTypography.groupTitle).lineLimit(1)
                        Text(image.metadataSummary)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if !image.sourceFilename.isEmpty {
                            Label(image.sourceFilename, systemImage: "opticaldisc")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                        HStack(spacing: StudioSpacing.xSmall) {
                            StudioImageCardChip(text: image.sourceKindSummary, symbol: image.isReferencedOnly ? "link" : "internaldrive")
                            StudioImageCardChip(text: image.firmwareSummary, symbol: "cpu")
                        }
                        .lineLimit(1)
                    }
                    HStack {
                        StudioStatusPill(
                            text: image.readiness.rawValue,
                            symbol: image.readiness.symbol,
                            color: StudioPalette.readinessColor(image.readiness)
                        )
                        Spacer()
                        Text(image.formattedSize).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Text(image.readinessDetail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .frame(height: 30, alignment: .topLeading)
                    Group {
                        if let qualificationDetail = image.qualificationDetail {
                            VStack(alignment: .leading, spacing: 2) {
                                Label("Client route review", systemImage: "network")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(StudioPalette.amber)
                                Text(qualificationDetail)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        } else {
                            Color.clear
                        }
                    }
                    .frame(height: 48, alignment: .topLeading)
                }
                .padding(StudioSpacing.medium)
            }
            .overlay(alignment: .topLeading) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(StudioPalette.cyan)
                        .background(.background, in: Circle())
                        .padding(StudioSpacing.small)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: StudioRadius.elevated, style: .continuous)
                    .strokeBorder(isSelected ? StudioPalette.cyan : .clear, lineWidth: 2)
            }
            .background {
                StudioSurfaceBackground(surface: .grouped)
            }
        .clipShape(RoundedRectangle(cornerRadius: StudioRadius.elevated, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: StudioRadius.elevated, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(image.presentationTitle), \(image.metadataSummary), \(image.readiness.rawValue)")
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
        .accessibilityHint("Select to inspect. Hold Command for multiple selection or Shift for a range.")
    }
}

private struct StudioImageCardChip: View {
    let text: String
    let symbol: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
    }
}

struct StudioImageInspector: View {
    @Environment(StudioAppModel.self) private var model
    @State private var isShowingProfileDraft = false
    let image: StudioBootImage

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                HStack(spacing: StudioSpacing.medium) {
                    Image(systemName: image.family.symbol)
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(familyTint(image.family))
                        .frame(width: 44, height: 44)
                        .background(familyTint(image.family).opacity(0.11), in: RoundedRectangle(cornerRadius: StudioRadius.group))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(image.presentationTitle).font(StudioTypography.sectionTitle)
                        Text(image.metadataSummary).font(StudioTypography.caption).foregroundStyle(.secondary)
                    }
                }

                if let artworkURL = image.artworkURL {
                    AsyncImage(url: artworkURL) { phase in
                        switch phase {
                        case .success(let artwork):
                            artwork
                                .resizable()
                                .scaledToFill()
                        case .failure:
                            Label("Artwork unavailable", systemImage: "photo.badge.exclamationmark")
                                .foregroundStyle(.secondary)
                        case .empty:
                            ProgressView()
                        @unknown default:
                            EmptyView()
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 100)
                    .clipShape(RoundedRectangle(cornerRadius: StudioRadius.group, style: .continuous))
                    .accessibilityLabel("Optional artwork from the source metadata")
                }

                StudioStatusPill(
                    text: image.readiness.rawValue,
                    symbol: image.readiness.symbol,
                    color: StudioPalette.readinessColor(image.readiness)
                )

                if image.readiness != .ready {
                    StudioNotice(
                        title: "Review before publishing",
                        detail: image.readinessDetail + " You can edit a disabled boot-profile draft, but IPXease keeps the source identity and readiness result authoritative.",
                        symbol: "pencil.and.list.clipboard",
                        tint: StudioPalette.amber
                    )

                }

                if (!model.isPresentingCachedCatalog && StudioImagePreparationPresentation.offersWindowsRecheck(for: image))
                    || model.managedWindowsRecheckProgress(for: image.id) != nil {
                    if let progress = model.managedWindowsRecheckProgress(for: image.id) {
                        VStack(alignment: .leading, spacing: StudioSpacing.small) {
                            HStack(spacing: StudioSpacing.small) {
                                ProgressView().controlSize(.small)
                                Text(windowsRecheckPhaseTitle(progress.phase.rawValue))
                                    .font(.callout.weight(.semibold))
                                    .accessibilityIdentifier("images.windows.recheck.progress")
                            }
                            Text("Checking the existing ISO and preparing boot files. Saved profiles keep this same image.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button(model.isCancellingManagedWindowsRecheck(image.id) ? "Cancelling Recheck…" : "Cancel Recheck", role: .cancel) {
                                model.cancelImagePreparation(for: image.id)
                            }
                            .disabled(model.isCancellingManagedWindowsRecheck(image.id))
                            .accessibilityIdentifier(StudioControlID.Images.cancelWindowsRecheck)
                        }
                    } else {
                        Button(image.readiness == .ready ? "Refresh Windows Setup Information" : "Recheck & Prepare Windows ISO", systemImage: "arrow.clockwise.circle") {
                            model.reinspectManagedWindowsImage(image.id)
                        }
                        .buttonStyle(.borderedProminent)
                        .studioControlAvailability(model.managedWindowsRecheckAvailability(for: image.id))
                        .accessibilityIdentifier(StudioControlID.Images.recheckWindows)
                        Text(image.readiness == .ready
                             ? "Check the Setup version needed for driver delivery. Your existing ISO, prepared files and profiles are retained."
                             : "Recheck the existing library copy with the current Windows inspector. Your ISO and saved profile links are retained.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Button(
                    image.readiness == .ready ? "Create Boot Profile…" : "Edit Disabled Boot Draft…",
                    systemImage: image.readiness == .ready ? "plus" : "pencil"
                ) {
                    isShowingProfileDraft = true
                }
                .buttonStyle(.borderedProminent)
                .tint(StudioPalette.primaryAction)
                .studioControlAvailability(profileDraftAvailability)
                .accessibilityIdentifier(StudioControlID.Images.profileDraft)

                if let note = image.note {
                    StudioNotice(
                        title: image.readiness == .unsupported ? "Needs review" : image.readiness.rawValue,
                        detail: note,
                        symbol: image.readiness.symbol,
                        tint: StudioPalette.readinessColor(image.readiness)
                    )
                }

                if let qualificationDetail = image.qualificationDetail {
                    StudioNotice(
                        title: "Network boot compatibility",
                        detail: StudioBootMenuPresentation.publicationExplanation(qualificationDetail),
                        symbol: "network",
                        tint: StudioPalette.amber,
                        actionTitle: "Review Boot Profiles",
                        action: { model.navigate(to: .profiles) }
                    )
                }

                StudioGemmaImageIdentificationCard(
                    imageID: image.id,
                    requestedPolicy: model.gemmaAssistanceRequestedPolicy,
                    isRunning: model.isIdentifyingImageWithGemma && model.gemmaIdentificationImageID == image.id,
                    isCancelling: model.isCancellingImageWithGemma && model.gemmaIdentificationImageID == image.id,
                    wasCancelled: model.gemmaIdentificationWasCancelled
                        && model.gemmaIdentificationImageID == image.id
                        && model.gemmaIdentificationFailure(for: image.id) != nil,
                    availability: model.gemmaImageIdentificationAvailability(for: image.id),
                    result: model.gemmaIdentificationResult(for: image.id),
                    failure: model.gemmaIdentificationFailure(for: image.id),
                    onIdentify: { model.identifyImageWithGemma(id: image.id) },
                    onCancel: { model.cancelGemmaImageIdentification() },
                    onSetupAssistant: {
                        guard model.snapshot.images.contains(where: { $0.id == image.id }) else { return }
                        model.selectedImageIDs = [image.id]
                        model.presentSetupAssistant()
                    }
                )

                if let assessment = image.assessment {
                    Divider()
                    VStack(alignment: .leading, spacing: StudioSpacing.small) {
                        HStack(spacing: StudioSpacing.small) {
                            Image(systemName: "brain.head.profile")
                                .foregroundStyle(StudioPalette.interactiveTiffany)
                                .accessibilityHidden(true)
                            Text("Recorded on-device assessment")
                                .font(StudioTypography.groupTitle)
                            Spacer()
                            Text("AI suggestion")
                                .font(StudioTypography.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text("The local model suggested these fields where deterministic checks could not identify them. They never change readiness or publication policy.")
                            .font(StudioTypography.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        StudioGemmaAssessmentDetails(assessment: assessment)
                    }
                }

                if let preparationDetail = StudioImagePreparationPresentation.detail(for: image) {
                    StudioNotice(
                        title: "Metadata pending preparation",
                        detail: preparationDetail,
                        symbol: "shippingbox.and.arrow.backward",
                        tint: StudioPalette.indigo
                    )
                    Button(StudioImagePreparationPresentation.actionTitle, systemImage: "internaldrive") {
                        model.openImageLocationManager(for: image.id)
                    }
                    .buttonStyle(.bordered)
                    .studioControlAvailability(locationPreparationAvailability)
                    .accessibilityIdentifier(StudioControlID.Images.locationPreparation)
                }

                Divider()
                StudioPropertyRow(title: "Operating system", value: image.family.rawValue)
                if let baseFamily = image.metadata["os.baseFamily"] {
                    StudioPropertyRow(title: "Base family", value: baseFamily)
                }
                StudioPropertyRow(title: "Size", value: image.formattedSize)
                StudioPropertyRow(title: "Firmware", value: image.firmwareSummary)
                Text(image.firmwareDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                StudioPropertyRow(title: "Metadata", value: image.metadataStateSummary)
                if let layout = image.metadata["partition.layout"] {
                    StudioPropertyRow(title: "Partition layout", value: layout)
                }
                if image.family == .windows {
                    if let build = image.metadata["windows.build"] {
                        StudioPropertyRow(title: "Windows build", value: build)
                    }
                    if let servicingBuild = image.metadata["windows.servicingBuild"], servicingBuild != "0" {
                        StudioPropertyRow(title: "Servicing build", value: servicingBuild)
                    }
                    if let language = image.metadata["windows.language"] {
                        StudioPropertyRow(title: "Language", value: language)
                    }
                    if let editions = image.metadata["windows.editions"] {
                        StudioPropertyRow(title: "Editions", value: editions)
                    }
                }
                StudioPropertyRow(title: "Integrity", value: image.checksum, monospaced: true)
                StudioPropertyRow(title: "Imported", value: image.importedAt.formatted(date: .abbreviated, time: .shortened))
                StudioPropertyRow(
                    title: "Source ISO",
                    value: image.sourceFilename.isEmpty ? "Not reported" : image.sourceFilename
                )
                StudioPropertyRow(
                    title: "Source mode",
                    value: image.sourceKindSummary
                )
                if let target = image.metadata["hardware.target"] {
                    StudioPropertyRow(title: "Hardware target", value: target)
                }

                if image.releaseChannelSummary != nil || image.latestReleaseSummary != nil {
                    Divider()
                    VStack(alignment: .leading, spacing: StudioSpacing.small) {
                        Text("Release source")
                            .font(StudioTypography.groupTitle)
                        if let channel = image.releaseChannelSummary {
                            StudioPropertyRow(title: "Channel", value: channel)
                        }
                        if let latest = image.latestReleaseSummary {
                            StudioPropertyRow(title: "Latest reported", value: latest)
                        }
                        if let releaseChannelURL = image.releaseChannelURL {
                            Link("Review newer release…", destination: releaseChannelURL)
                            .buttonStyle(.bordered)
                            .help("Open the explicitly supplied release source. IPXease will not replace the referenced ISO automatically.")
                            .accessibilityIdentifier(StudioControlID.Images.control("releaseSource", id: image.id))
                        }
                        Text("Review only: replacing or updating a source remains an explicit, hash-verified operation.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Divider()
                let locationState = model.imageLocationState(for: image.id)
                if let listing = locationState.value {
                    StudioPropertyRow(
                        title: "Storage",
                        value: listing.storageMode.studioTitle
                    )
                    StudioPropertyRow(title: "Locations", value: "\(listing.locations.count)")
                    StudioPropertyRow(
                        title: "Available",
                        value: "\(listing.locations.filter { $0.availability == .available }.count)"
                    )
                } else {
                    Text("Load authoritative managed and referenced storage locations on demand.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(StudioSpacing.xLarge)
        }
        .sheet(isPresented: $isShowingProfileDraft) {
            StudioProfileEditor(
                profile: StudioProfileEditorPolicy.draft(
                    for: image,
                    sortOrder: model.snapshot.profiles.count
                ),
                images: model.snapshot.images,
                saveControlAvailability: { profileID in
                    model.profileSaveControlAvailability(for: profileID)
                }
            ) { profile, completion in
                model.saveProfileFromEditor(profile, completion: completion)
            }
        }
    }

    private var profileDraftAvailability: StudioControlAvailability {
        if model.isAnyProfileOperationRunning {
            return .disabled("Wait for the current profile operation to finish.")
        }
        return model.profileEditingControlAvailability
    }

    private func windowsRecheckPhaseTitle(_ phase: String) -> String {
        switch phase {
        case "validating": "Checking ISO integrity…"
        case "inspecting": "Reading Windows installation metadata…"
        case "copying": "Preparing Windows boot files…"
        case "cataloging": "Saving preparation result…"
        default: "Rechecking Windows ISO…"
        }
    }

    private var locationPreparationAvailability: StudioControlAvailability {
        if model.isImageLocationOperationRunning(image.id) {
            return .disabled("Wait for the current storage-location operation to finish.")
        }
        return StudioControlAvailability(
            isEnabled: model.canManageImageLocations,
            enabledHelp: model.imagePreparationHelp(for: image.id),
            disabledReason: model.imagePreparationHelp(for: image.id)
        )
    }
}

enum StudioImagePreparationPresentation {
    static let actionTitle = "Review locations & Prepare…"

    static func offersWindowsRecheck(for image: StudioBootImage) -> Bool {
        image.family.coreFamily == .windows && !image.isReferencedOnly
            && (image.readiness == .actionRequired
                || (image.readiness == .ready && image.metadata["windows.bootBuild"] == nil))
    }

    static func detail(for image: StudioBootImage) -> String? {
        guard image.isReferencedOnly, image.readiness != .ready else { return nil }
        return "This user-owned ISO stays in its original folder. IPXease verifies the exact source in place and stores only the minimum reference plus disposable derived artifacts needed for PXE serving."
    }
}

struct StudioImageSelectionInspector: View {
    @Environment(StudioAppModel.self) private var model
    let images: [StudioBootImage]

    private var totalBytes: Int64 { images.reduce(0) { $0 + $1.sizeBytes } }
    private var readyCount: Int { images.filter { $0.readiness == .ready }.count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                Label("\(images.count) images selected", systemImage: "checkmark.circle.fill")
                    .font(StudioTypography.sectionTitle)
                    .foregroundStyle(StudioPalette.indigo)
                Divider()
                StudioPropertyRow(title: "Ready", value: "\(readyCount)")
                StudioPropertyRow(title: "Needs attention", value: "\(images.count - readyCount)")
                StudioPropertyRow(title: "Combined size", value: ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file))
                StudioPropertyRow(title: "Families", value: Set(images.map { $0.family.rawValue }).sorted().joined(separator: ", "))
                Button {
                    model.presentBulkOrganizer()
                } label: {
                    Label("Organize Selection…", systemImage: "tag")
                }
                .buttonStyle(.borderedProminent)
                .tint(StudioPalette.primaryAction)
                .studioControlAvailability(organizationAvailability)
                .accessibilityIdentifier(StudioControlID.Images.organize)

                StudioNotice(
                    title: "Per-image outcomes",
                    detail: "Category and tag changes return an explicit result for every selected image. ISO bytes are not modified.",
                    symbol: "checkmark.circle.fill",
                    tint: StudioPalette.indigo
                )
            }
            .padding(StudioSpacing.xLarge)
        }
    }

    private var organizationAvailability: StudioControlAvailability {
        if model.isImageMetadataOperationRunning {
            return .disabled("Wait for the current image metadata operation to finish.")
        }
        if !model.canManageImages { return .disabled(model.imageManagementHelp) }
        return .enabled("Apply categories or tags to this selection without changing ISO bytes.")
    }
}

private func familyTint(_ family: StudioImageFamily) -> Color {
    switch family {
    case .ubuntu: Color(red: 0.93, green: 0.33, blue: 0.18)
    case .debian: Color(red: 0.83, green: 0.16, blue: 0.42)
    case .fedora: Color(red: 0.20, green: 0.47, blue: 0.87)
    case .arch: StudioPalette.cyan
    case .windows: Color(red: 0.17, green: 0.56, blue: 0.96)
    case .custom: StudioPalette.indigo
    }
}
