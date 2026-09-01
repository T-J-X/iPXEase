import AppKit
import PXECore
import SwiftUI

enum StudioImageLibraryControlsLayoutPolicy {
    // The complete wide row includes selection-only organize, remove, and
    // location actions. Conditional controls must not shrink the candidate's
    // fit authority and make ViewThatFits change branches when selection
    // changes. The documented 1,420-point window therefore keeps the compact
    // controls. The 1,728-point large workspace supplies at least 1,400
    // content points and proves the complete one-selection action set fits.
    static let wideMinimumWidth: CGFloat = 1_400
}

enum StudioImageLibraryImportSelection {
    static func isoURLs(from urls: [URL]) -> [URL] {
        urls.filter { $0.pathExtension.caseInsensitiveCompare("iso") == .orderedSame }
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

        GeometryReader { geometry in
            content
                // Reserve the page chrome as a real top inset instead of
                // asking a native Table to negotiate a sibling's height.
                .safeAreaInset(edge: .top, spacing: 0) {
                    header
                        .padding(.horizontal, StudioSpacing.xLarge)
                        .padding(.top, StudioSpacing.xLarge)
                        .padding(.bottom, StudioSpacing.large)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                // A macOS 27 Table can report an ideal height larger than the
                // compact window and expand the surrounding split view. Bind
                // it to this exact detail proposal so only its rows scroll.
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
            set: { isPresented in
                if !isPresented,
                   let preflight = model.imageRemovalPreflight,
                   !model.isImageRemovalRunning(preflight.imageID) {
                    model.cancelImageRemoval()
                }
            }
        )) {
            if let preflight = model.imageRemovalPreflight {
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
                                    if !model.isImageRemovalRunning(preflight.imageID) {
                                        model.cancelImageRemoval()
                                    }
                                }
                                .buttonStyle(.bordered)
                                .studioControlAvailability(
                                    model.isImageRemovalRunning(preflight.imageID)
                                        ? .disabled("Wait for the image-removal mutation to finish.")
                                        : .enabled("Close this review without removing anything.")
                                )
                                .accessibilityIdentifier(StudioControlID.Images.cancelRemoval)

                                Button("Remove Image", role: .destructive) {
                                    model.executeImageRemoval()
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
    }

    @ViewBuilder
    private var content: some View {
        let displayedImages = filteredImages

        if model.snapshot.images.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    GroupBox {
                        StudioImageLibraryEmptyState(manageSources: showISOFolders)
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
                    StudioEmptyState(
                        symbol: "magnifyingglass",
                        title: "No matching images",
                        detail: "Clear the filter or try another name, release, architecture, or operating-system family."
                    )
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
                imageTable(displayedImages)
                    .padding(.horizontal, StudioSpacing.xLarge)
                    .padding(.bottom, StudioSpacing.xLarge)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .accessibilityIdentifier("images.collection")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.large) {
            StudioPageHeader(
                title: "Image Library",
                subtitle: "Validated operating-system media and generated boot assets.",
                symbol: StudioDestination.images.symbol,
                accessibilityIdentifier: StudioControlID.Images.screen
            )
            // Keep search out of title/toolbar negotiation. This dedicated row
            // remains stable while the right inspector opens, closes, or the
            // window crosses the compact breakpoint.
            HStack {
                imageSearchField
                Spacer(minLength: 0)
            }

            if model.isImporting, model.importBatchTotal > 0 {
                GroupBox {
                    VStack(alignment: .leading, spacing: StudioSpacing.small) {
                        HStack {
                            Label("Importing ISO batch", systemImage: "arrow.down.doc")
                                .font(StudioTypography.caption.weight(.semibold))
                            Spacer()
                            Text("\(min(model.importBatchCompleted, model.importBatchTotal))/\(model.importBatchTotal)")
                                .font(StudioTypography.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        ProgressView(
                            value: Double(min(model.importBatchCompleted, model.importBatchTotal)),
                            total: Double(model.importBatchTotal)
                        )
                        .tint(StudioPalette.cyan)
                        .accessibilityLabel("ISO batch import progress")
                        .accessibilityValue("\(min(model.importBatchCompleted, model.importBatchTotal)) of \(model.importBatchTotal)")
                        if let filename = model.importBatchCurrentFilename {
                            Text(filename)
                                .font(StudioTypography.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
                .accessibilityIdentifier("images.import.progress")
            }

            if !model.snapshot.images.isEmpty {
                libraryControls
            }
        }
    }

    private var imageSearchField: some View {
        HStack(spacing: StudioSpacing.small) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search images", text: $searchQuery)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier(StudioControlID.Images.search)
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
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
        .frame(width: 280)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("images.searchControl")
    }

    private var libraryControls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: StudioSpacing.small) {
                wideFilterPicker
                sortPicker
                Spacer(minLength: StudioSpacing.small)
                layoutPicker
                organizeButton
                removeSelectedButton
                manageLocationsButton
                manageSourcesButton
                importButton
            }
            .frame(
                minWidth: StudioImageLibraryControlsLayoutPolicy.wideMinimumWidth,
                alignment: .leading
            )

            HStack(alignment: .center, spacing: StudioSpacing.small) {
                compactViewButton
                Spacer(minLength: 0)
                compactManageButton
                importButton
            }
        }
    }

    private var wideFilterPicker: some View {
        Picker("Filter", selection: $filter) {
            ForEach(StudioImageLibraryFilter.allCases) { option in Text(option.rawValue).tag(option) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier(StudioControlID.Images.filter)
    }

    private var sortPicker: some View {
        Picker("Sort", selection: $sort) {
            ForEach(StudioImageLibrarySort.allCases) { option in Text(option.rawValue).tag(option) }
        }
        .pickerStyle(.menu)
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

                Button("Source Folders…", systemImage: "folder.badge.gearshape") {
                    isShowingCompactManage = false
                    showISOFolders()
                }
                .help("Add, scan, replace, or remove read-only ISO source folders")
                .accessibilityIdentifier(StudioControlID.Images.manageSources)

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
                    Label("Cancel Import", systemImage: "xmark.circle")
                }
                .buttonStyle(.bordered)
                .help("Cancel the current import and remove its uncommitted managed files")
                .accessibilityIdentifier(StudioControlID.Images.cancelImport)
            } else {
                Button {
                    model.presentImporter()
                } label: {
                    Label("Import ISO", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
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

    private var selectedRemovalImageName: String {
        model.pendingRemovalImage?.name ?? "Not reported"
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

    private func imageTable(_ displayedImages: [StudioBootImage]) -> some View {
        @Bindable var model = model
        return Table(displayedImages, selection: $model.selectedImageIDs) {
            TableColumn("Image") { image in
                Label {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(image.presentationTitle).font(StudioTypography.groupTitle)
                        Text(image.metadataSummary)
                            // Native Table selection changes the row backdrop;
                            // caption2 + secondary is only borderline there.
                            // Preserve hierarchy with caption sizing while
                            // keeping the metadata legible in either state.
                            .font(StudioTypography.caption)
                            .foregroundStyle(.primary)
                    }
                } icon: {
                    Image(systemName: image.family.symbol).foregroundStyle(familyTint(image.family))
                }
            }
            .width(min: 180, ideal: 260)

            TableColumn("Firmware") { image in
                Text(image.firmwareSummary).font(StudioTypography.caption)
            }
            .width(min: 120, ideal: 170)

            TableColumn("Integrity") { image in
                Text(image.checksum).font(StudioTypography.log).lineLimit(1)
            }
            .width(min: 100, ideal: 140)

            TableColumn("Size") { image in
                Text(image.formattedSize).font(StudioTypography.caption.monospacedDigit())
            }
            .width(min: 80, ideal: 90)

            TableColumn("Status") { image in
                StudioStatusPill(
                    text: image.readiness.rawValue,
                    symbol: image.readiness.symbol,
                    color: StudioPalette.readinessColor(image.readiness)
                )
            }
            .width(min: 120, ideal: 140)
        }
        .contextMenu {
            if let selected = model.selectedImage {
                imageContextMenu(selected)
            } else if model.selectedImageIDs.count > 1 {
                Button("Organize Selection…", systemImage: "tag") {
                    model.bulkImageMetadataResult = nil
                    model.isShowingBulkOrganizer = true
                }
                .studioControlAvailability(imageOrganizationAvailability)
                .accessibilityIdentifier(StudioControlID.Images.organizeSelection)
            }
        }
    }

    @ViewBuilder
    private func imageContextMenu(_ image: StudioBootImage) -> some View {
        Button("Show in Inspector", systemImage: "sidebar.trailing") {
            model.selectedImageIDs = [image.id]
            model.isInspectorPresented = true
        }
        .studioControlAvailability(
            model.inspectorFitsCurrentWindow
                ? .enabled("Show this image in the stable right-side inspector.")
                : .disabled("Increase the window width before opening the right-side inspector.")
        )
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
        Button("Remove Image", systemImage: "trash", role: .destructive) {
            model.prepareImageRemoval(for: image.id)
        }
        .studioControlAvailability(imageRemovalAvailability(image))
        .accessibilityIdentifier(StudioControlID.Images.control("remove", id: image.id))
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

private struct StudioImageLibraryEmptyState: View {
    @Environment(StudioAppModel.self) private var model
    let manageSources: () -> Void

    var body: some View {
        VStack(spacing: StudioSpacing.medium) {
            Image(systemName: "opticaldisc.fill")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(StudioPalette.cyan)
                .symbolRenderingMode(.hierarchical)
                .accessibilityHidden(true)
            Text(model.isImporting ? "Importing and verifying media" : "Build your boot library")
                .font(StudioTypography.sectionTitle)
            Text(model.isImporting
                 ? "The helper is copying the selected ISO into managed storage and validating its boot recipe."
                 : "Import an ISO to read that source, or add a read-only folder source to discover its ISO files in place. PXEase does not take ownership of the original folder tree.")
                .font(StudioTypography.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: StudioSpacing.small) {
                    primaryAction
                    manageSourcesAction
                }
                VStack(spacing: StudioSpacing.small) {
                    primaryAction
                    manageSourcesAction
                }
            }

            Text("Discovered files remain unserved until you explicitly add them to the library, prepare them, and validate them.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 180)
        .padding(StudioSpacing.page)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var primaryAction: some View {
        if model.isImporting {
            Button("Cancel Import", role: .cancel, action: model.cancelImport)
                .buttonStyle(.borderedProminent)
                .tint(StudioPalette.primaryAction)
                .help("Cancel the current import and remove uncommitted managed files.")
                .accessibilityIdentifier(StudioControlID.Images.cancelImport)
        } else {
            Button("Import ISO", systemImage: "square.and.arrow.down") {
                model.presentImporter()
            }
            .buttonStyle(.borderedProminent)
            .tint(StudioPalette.primaryAction)
            .studioControlAvailability(model.importImageControlAvailability)
            .accessibilityIdentifier(StudioControlID.Images.importISO)
        }
    }

    private var manageSourcesAction: some View {
        StudioManageISOFoldersButton(action: manageSources)
            .buttonStyle(.bordered)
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
                        detail: image.readinessDetail + " You can edit a disabled boot-profile draft, but PXEase keeps the source identity and readiness result authoritative.",
                        symbol: "pencil.and.list.clipboard",
                        tint: StudioPalette.amber
                    )

                    Button("Edit disabled boot draft…", systemImage: "pencil") {
                        isShowingProfileDraft = true
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(StudioPalette.primaryAction)
                    .studioControlAvailability(profileDraftAvailability)
                    .accessibilityIdentifier(StudioControlID.Images.profileDraft)
                }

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
                        title: "Client route review",
                        detail: qualificationDetail,
                        symbol: "network",
                        tint: StudioPalette.amber
                    )
                }

                if let assessment = image.assessment {
                    Divider()
                    VStack(alignment: .leading, spacing: StudioSpacing.small) {
                        HStack(spacing: StudioSpacing.small) {
                            Image(systemName: "brain.head.profile")
                                .foregroundStyle(StudioPalette.interactiveTiffany)
                                .accessibilityHidden(true)
                            Text("On-device assessment")
                                .font(StudioTypography.groupTitle)
                            Spacer()
                            Text("Gemma advisory")
                                .font(StudioTypography.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text("The on-device Gemma tier suggested these fields where the deterministic scanner abstained. They never change readiness or publication policy.")
                            .font(StudioTypography.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let family = assessment.suggestedFamily {
                            StudioPropertyRow(title: "Suggested family", value: suggestedFamilyTitle(family))
                        }
                        if let architecture = assessment.suggestedArchitecture {
                            StudioPropertyRow(
                                title: "Suggested architecture",
                                value: architecture.rawValue.replacingOccurrences(of: "_", with: "-")
                            )
                        }
                        if assessment.bootFramework != .unknown {
                            StudioPropertyRow(title: "Boot framework", value: assessment.bootFramework.rawValue)
                        }
                        if assessment.deploymentStyle != .unknown {
                            StudioPropertyRow(title: "Deployment style", value: assessment.deploymentStyle.rawValue)
                        }
                        if let modes = assessment.suggestedFirmwareModes, !modes.isEmpty {
                            StudioPropertyRow(
                                title: "Suggested firmware",
                                value: modes.map(\.rawValue).joined(separator: " + ")
                            )
                        }
                        if let arguments = assessment.suggestedKernelArguments, !arguments.isEmpty {
                            StudioPropertyRow(
                                title: "Suggested kernel arguments",
                                value: arguments.joined(separator: " ")
                            )
                        }
                        if let edition = assessment.suggestedEdition, !edition.isEmpty {
                            StudioPropertyRow(title: "Suggested edition", value: edition)
                        }
                        if let profile = assessment.suggestedProfile, !profile.isEmpty {
                            StudioPropertyRow(title: "Suggested profile", value: profile)
                        }
                        if let recipeID = assessment.suggestedRecipeID, !recipeID.isEmpty {
                            StudioPropertyRow(title: "Likely signed recipe", value: recipeID)
                            StudioNotice(
                                title: "Recipe recommendation only",
                                detail: "Gemma identified a likely route. Automatic installation remains locked until deterministic import verifies the exact signed recipe pack and configuration-bundle hashes.",
                                symbol: "brain.head.profile",
                                tint: StudioPalette.interactiveTiffany
                            )
                        }
                        if let explanation = assessment.explanation, !explanation.isEmpty {
                            StudioPropertyRow(title: "Explanation", value: explanation)
                        }
                        if let evidence = assessment.evidence, !evidence.isEmpty {
                            StudioPropertyRow(title: "Evidence", value: evidence)
                        }
                        StudioPropertyRow(
                            title: "Confidence",
                            value: assessment.confidence.formatted(.percent.precision(.fractionLength(0)))
                        )
                        if assessment.requiresUserReview {
                            StudioNotice(
                                title: "Suggested fields need review",
                                detail: "Confidence or compatibility is below the apply threshold for this capability. Treat the suggestion as a hint and confirm it before publishing.",
                                symbol: "exclamationmark.triangle",
                                tint: StudioPalette.amber
                            )
                        }
                        if let modelIdentity = assessment.modelIdentity, !modelIdentity.isEmpty {
                            StudioPropertyRow(
                                title: "Model payload",
                                value: "\(modelIdentity.prefix(12))…"
                            )
                        }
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
                            .help("Open the explicitly supplied release source. PXEase will not replace the referenced ISO automatically.")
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
                images: model.snapshot.images
            ) { profile, completion in
                model.saveProfile(profile, completion: completion)
            }
        }
    }

    private var profileDraftAvailability: StudioControlAvailability {
        if model.isAnyProfileOperationRunning {
            return .disabled("Wait for the current profile operation to finish.")
        }
        return model.profileEditingControlAvailability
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

    static func detail(for image: StudioBootImage) -> String? {
        guard image.isReferencedOnly, image.readiness != .ready else { return nil }
        return "This user-owned ISO stays in its original folder. PXEase verifies the exact source in place and stores only the minimum reference plus disposable derived artifacts needed for PXE serving."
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
                    model.bulkImageMetadataResult = nil
                    model.isShowingBulkOrganizer = true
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

private func suggestedFamilyTitle(_ family: PXECore.OperatingSystemFamily) -> String {
    switch family {
    case .ubuntu: "Ubuntu"
    case .debian: "Debian"
    case .fedora: "Fedora"
    case .archLinux: "Arch Linux"
    case .windows: "Windows"
    case .custom: "Custom"
    case .unknown: "Unknown"
    }
}
