import AppKit
import PXECore
import SwiftUI

struct StudioImageLibraryView: View {
    @Environment(StudioAppModel.self) private var model
    @State private var searchQuery = ""
    @State private var layout: LibraryLayout = .grid
    @State private var filter: ImageFilter = .all
    @State private var sort: ImageSort = .name
    @State private var isDropTargeted = false
    @State private var selectionAnchor: UUID?

    private enum LibraryLayout: String, CaseIterable, Identifiable {
        case grid
        case table

        var id: String { rawValue }
        var symbol: String { self == .grid ? "square.grid.2x2" : "tablecells" }
        var title: String { self == .grid ? "Grid" : "Table" }
    }

    private enum ImageFilter: String, CaseIterable, Identifiable {
        case all = "All images"
        case ready = "Ready"
        case attention = "Needs attention"

        var id: String { rawValue }
    }

    private enum ImageSort: String, CaseIterable, Identifiable {
        case name = "Name"
        case newest = "Newest import"
        case size = "Size"
        case readiness = "Readiness"

        var id: String { rawValue }
    }

    private var filteredImages: [StudioBootImage] {
        model.snapshot.images
            .filter { image in
                let matchesSearch = searchQuery.isEmpty
                    || image.name.localizedCaseInsensitiveContains(searchQuery)
                    || image.release.localizedCaseInsensitiveContains(searchQuery)
                    || image.family.rawValue.localizedCaseInsensitiveContains(searchQuery)
                    || image.architecture.localizedCaseInsensitiveContains(searchQuery)
                let matchesFilter: Bool
                switch filter {
                case .all: matchesFilter = true
                case .ready: matchesFilter = image.readiness == .ready
                case .attention: matchesFilter = image.readiness != .ready
                }
                return matchesSearch && matchesFilter
            }
            .sorted { first, second in
                switch sort {
                case .name: first.name.localizedStandardCompare(second.name) == .orderedAscending
                case .newest: first.importedAt > second.importedAt
                case .size: first.sizeBytes > second.sizeBytes
                case .readiness: first.readiness.rawValue < second.readiness.rawValue
                }
            }
    }

    var body: some View {
        @Bindable var model = model

        VStack(spacing: 0) {
            header
                .padding(.horizontal, StudioSpacing.xLarge)
                .padding(.top, StudioSpacing.xLarge)
                .padding(.bottom, StudioSpacing.large)

            content
        }
        .background(dropBackground)
        .overlay { dropOverlay }
        .dropDestination(for: URL.self) { urls, _ in
            guard model.canImportImage,
                  let iso = urls.first(where: { $0.pathExtension.lowercased() == "iso" }) else {
                return false
            }
            model.importImage(at: iso)
            return true
        } isTargeted: { isDropTargeted = $0 }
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
                StudioCard {
                    ScrollView {
                        VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Remove \(selectedRemovalImageName)?")
                                    .font(StudioTypography.sectionTitle)
                                Text("Selected image: \(selectedRemovalImageName)")
                                    .font(.body.weight(.semibold))
                                    .lineLimit(nil)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("Decision: \(removalDecision(for: preflight))")
                                    .font(.caption)
                                    .foregroundStyle(
                                        preflight.canExecute && preflight.blockers.isEmpty
                                            ? StudioPalette.mint
                                            : StudioPalette.amber
                                    )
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
                                        StudioCard(padding: StudioSpacing.medium) {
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
                                .disabled(model.isImageRemovalRunning(preflight.imageID))

                                Button("Remove Image", role: .destructive) {
                                    model.executeImageRemoval()
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(model.isImageRemovalRunning(preflight.imageID) || !preflight.canExecute || !preflight.blockers.isEmpty)
                            }
                        }
                        .padding(StudioSpacing.large)
                    }
                }
                .interactiveDismissDisabled(model.isImageRemovalRunning(preflight.imageID))
                .frame(maxWidth: 740)
            }
        }
        .sheet(isPresented: $model.isShowingBulkOrganizer) {
            StudioBulkOrganizationSheet()
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.snapshot.images.isEmpty || filteredImages.isEmpty {
            ScrollView {
                contentStack
            }
        } else {
            contentStack
        }
    }

    private var contentStack: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.large) {
            if model.snapshot.images.isEmpty {
                StudioCard {
                    StudioImageLibraryEmptyState()
                }
                .accessibilityIdentifier("images.emptyState")
                .padding(StudioSpacing.xLarge)
            } else if filteredImages.isEmpty {
                StudioEmptyState(
                    symbol: "magnifyingglass",
                    title: "No matching images",
                    detail: "Clear the filter or try another name, release, architecture, or operating-system family."
                )
            } else {
                switch layout {
                case .grid:
                    ScrollView {
                        imageGrid
                            .padding(.horizontal, StudioSpacing.xLarge)
                            .padding(.bottom, StudioSpacing.xLarge)
                    }
                case .table:
                    imageTable
                        .padding(.horizontal, StudioSpacing.xLarge)
                        .padding(.bottom, StudioSpacing.xLarge)
                }
            }

            sourceSection

            if !model.sortedDiscoveredLibraryImages.isEmpty {
                discoveredImageSection
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.large) {
            StudioPageHeader(
                title: "Image Library",
                subtitle: "Validated operating-system media and generated boot assets.",
                symbol: StudioDestination.images.symbol,
                accessibilityIdentifier: "screen.images"
            )

            if !model.snapshot.images.isEmpty {
                libraryControls
            }
        }
    }

    private var libraryControls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: StudioSpacing.small) {
                searchField
                filterPicker
                sortPicker
                Spacer(minLength: StudioSpacing.small)
                layoutPicker
                organizeButton
                importButton
            }
            HStack(alignment: .center, spacing: StudioSpacing.small) {
                searchField
                filterPicker
                sortPicker
                layoutPicker
                organizeButton
                importButton
            }
            VStack(alignment: .leading, spacing: StudioSpacing.small) {
                searchField
                HStack(spacing: StudioSpacing.small) {
                    filterPicker
                    sortPicker
                    layoutPicker
                }
                HStack(spacing: StudioSpacing.small) {
                    organizeButton
                    importButton
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var searchField: some View {
        TextField("Search images", text: $searchQuery)
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel("Search images")
            .frame(minWidth: 170)
    }

    private var filterPicker: some View {
        Picker("Filter", selection: $filter) {
            ForEach(ImageFilter.allCases) { option in Text(option.rawValue).tag(option) }
        }
        .frame(width: 160)
    }

    private var sortPicker: some View {
        Picker("Sort", selection: $sort) {
            ForEach(ImageSort.allCases) { option in Text(option.rawValue).tag(option) }
        }
        .frame(width: 160)
    }

    private var layoutPicker: some View {
        Picker("Layout", selection: $layout) {
            ForEach(LibraryLayout.allCases) { option in
                Label(option.title, systemImage: option.symbol).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 118)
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
            } else {
                Button {
                    model.isShowingImporter = true
                } label: {
                    Label("Import ISO", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .tint(StudioPalette.primaryAction)
                .disabled(!model.canImportImage)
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
            .disabled(model.isImageMetadataOperationRunning || !model.canBeginPrivilegedOperation)
            .help("Apply categories or tags to the selected images")
        }
    }

    private var referencedOriginalText: String {
        "Not reported"
    }

    private var reclaimedStorageText: String {
        "Not reported"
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
        switch raw.lowercased() {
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

    private func removalDecision(for preflight: StudioImageRemovalPreflight) -> String {
        preflight.canExecute && preflight.blockers.isEmpty ? "Allowed" : "Blocked"
    }

    private func targetStateLabel(_ exists: Bool) -> String {
        exists ? "Present" : "Missing"
    }

    private var imageGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 300), spacing: StudioSpacing.medium)], spacing: StudioSpacing.medium) {
            ForEach(filteredImages) { image in
                Button {
                    updateSelection(for: image)
                } label: {
                    StudioImageCard(image: image, isSelected: model.selectedImageIDs.contains(image.id))
                }
                .buttonStyle(.plain)
                .contextMenu { imageContextMenu(image) }
            }
        }
    }

    private var imageTable: some View {
        @Bindable var model = model
        return Table(filteredImages, selection: $model.selectedImageIDs) {
            TableColumn("Image") { image in
                Label {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(image.name).font(StudioTypography.groupTitle)
                        Text("\(image.release) · \(image.architecture)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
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
                .disabled(!model.canBeginPrivilegedOperation)
            }
        }
    }

    @ViewBuilder
    private func imageContextMenu(_ image: StudioBootImage) -> some View {
        Button("Show in Inspector", systemImage: "sidebar.trailing") {
            model.selectedImageIDs = [image.id]
            model.isInspectorPresented = true
        }
        Button("Organize Selection…", systemImage: "tag") {
            if !model.selectedImageIDs.contains(image.id) { model.selectedImageIDs = [image.id] }
            model.bulkImageMetadataResult = nil
            model.isShowingBulkOrganizer = true
        }
        .disabled(!model.canBeginPrivilegedOperation)
        Divider()
        Button("Remove Image", systemImage: "trash", role: .destructive) {
            model.prepareImageRemoval(for: image.id)
        }
        .disabled(model.isImageRemovalRunning(image.id) || !model.canBeginPrivilegedOperation || image.readiness == .importing)
    }

    private var discoveredImageSection: some View {
        StudioCard {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                HStack {
                    Text("Discovered source images")
                        .font(StudioTypography.sectionTitle)
                    StudioStatusPill(
                        text: "Unverified",
                        symbol: "exclamationmark.triangle.fill",
                        color: StudioPalette.amber
                    )
                }

                Text("Discovered files are not managed catalog entries and cannot be served until imported.")
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)

                Divider()

                ForEach(model.sortedDiscoveredLibraryImages) { image in
                    HStack(spacing: StudioSpacing.medium) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(image.filename).font(StudioTypography.log)
                            Text("\(image.sourceName) · \(image.relativePath)")
                                .font(StudioTypography.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Text("Discovered \(image.discoveredAt.formatted(date: .numeric, time: .shortened))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 1) {
                            StudioStatusPill(
                                text: discoveredAvailabilityTitle(image.availability),
                                symbol: discoveredAvailabilitySymbol(image.availability),
                                color: discoveredAvailabilityColor(image.availability)
                            )
                            Text(image.formattedSize).font(.caption2.monospacedDigit())
                            Text(image.modificationDate.formatted(date: .numeric, time: .shortened))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            if let missingSince = image.missingSince {
                                Text("Missing since \(missingSince.formatted(date: .numeric, time: .shortened))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, StudioSpacing.xSmall)
                    Divider()
                }
            }
            .padding(StudioSpacing.medium)
        }
        .padding(.horizontal, StudioSpacing.xLarge)
        .padding(.bottom, StudioSpacing.xLarge)
    }

    private var sourceSection: some View {
        StudioCard {
            StudioLibrarySourcesManager(presentation: .library)
                .padding(StudioSpacing.medium)
        }
        .padding(.horizontal, StudioSpacing.xLarge)
        .padding(.bottom, StudioSpacing.xLarge)
    }

    private func discoveredAvailabilityTitle(_ value: PXECore.DiscoveredLibraryImageAvailability) -> String {
        switch value {
        case .available: "Available"
        case .offline: "Offline"
        case .missing: "Missing"
        case .changed: "Changed"
        case .permissionBlocked: "Permission required"
        }
    }

    private func discoveredAvailabilitySymbol(_ value: PXECore.DiscoveredLibraryImageAvailability) -> String {
        switch value {
        case .available: "checkmark.circle.fill"
        case .offline: "externaldrive.badge.xmark"
        case .missing: "questionmark.folder.fill"
        case .changed: "arrow.triangle.2.circlepath"
        case .permissionBlocked: "lock.trianglebadge.exclamationmark.fill"
        }
    }

    private func discoveredAvailabilityColor(_ value: PXECore.DiscoveredLibraryImageAvailability) -> Color {
        switch value {
        case .available: StudioPalette.mint
        case .changed: StudioPalette.amber
        case .offline, .missing, .permissionBlocked: StudioPalette.rose
        }
    }

    private func updateSelection(for image: StudioBootImage) {
        let flags = NSApp.currentEvent?.modifierFlags ?? []
        if flags.contains(.shift),
           let anchor = selectionAnchor,
           let anchorIndex = filteredImages.firstIndex(where: { $0.id == anchor }),
           let targetIndex = filteredImages.firstIndex(where: { $0.id == image.id }) {
            model.selectedImageIDs.formUnion(filteredImages[min(anchorIndex, targetIndex)...max(anchorIndex, targetIndex)].map(\.id))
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
                 : "Import a supported Linux or Windows ISO, or add a folder to discover ISO files without serving them.")
                .font(StudioTypography.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: StudioSpacing.small) {
                    primaryAction
                    addFolderAction
                }
                VStack(spacing: StudioSpacing.small) {
                    primaryAction
                    addFolderAction
                }
            }

            Text("Discovered files remain unverified and unserved until you import and validate them.")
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
        } else {
            Button("Import ISO", systemImage: "square.and.arrow.down") {
                model.isShowingImporter = true
            }
            .buttonStyle(.borderedProminent)
            .tint(StudioPalette.primaryAction)
            .disabled(!model.canImportImage)
            .accessibilityIdentifier("images.importISO")
        }
    }

    private var addFolderAction: some View {
        StudioLibrarySourcePickerButton(
            title: "Add ISO Folder…",
            systemImage: "folder.badge.plus",
            accessibilityIdentifier: "images.addSourceFolder"
        )
        .buttonStyle(.bordered)
    }
}

private struct StudioImageCard: View {
    let image: StudioBootImage
    let isSelected: Bool

    var body: some View {
        StudioCard(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topTrailing) {
                    LinearGradient(
                        colors: [familyTint(image.family).opacity(0.22), StudioPalette.graphite.opacity(0.30)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(height: 86)

                    Image(systemName: image.family.symbol)
                        .font(.system(size: 34, weight: .medium))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityHidden(true)

                    if image.secureBoot {
                        Label("Secure Boot", systemImage: "checkmark.shield.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(.black.opacity(0.25), in: Capsule())
                            .padding(StudioSpacing.small)
                    }
                }

                VStack(alignment: .leading, spacing: StudioSpacing.small) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(image.name).font(StudioTypography.groupTitle).lineLimit(1)
                        Text("\(image.release) · \(image.architecture)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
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
        }
        .contentShape(RoundedRectangle(cornerRadius: StudioRadius.elevated, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(image.name), \(image.release), \(image.readiness.rawValue)")
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
        .accessibilityHint("Select to inspect. Hold Command for multiple selection or Shift for a range.")
    }
}

struct StudioImageInspector: View {
    @Environment(StudioAppModel.self) private var model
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
                        Text(image.name).font(StudioTypography.sectionTitle)
                        Text("\(image.release) · \(image.architecture)").font(StudioTypography.caption).foregroundStyle(.secondary)
                    }
                }

                StudioStatusPill(
                    text: image.readiness.rawValue,
                    symbol: image.readiness.symbol,
                    color: StudioPalette.readinessColor(image.readiness)
                )

                if let note = image.note {
                    StudioNotice(
                        title: image.readiness == .unsupported ? "Not advertised" : image.readiness.rawValue,
                        detail: note,
                        symbol: image.readiness.symbol,
                        tint: StudioPalette.readinessColor(image.readiness)
                    )
                }

                Divider()
                StudioPropertyRow(title: "Operating system", value: image.family.rawValue)
                StudioPropertyRow(title: "Size", value: image.formattedSize)
                StudioPropertyRow(title: "Firmware", value: image.firmwareSummary)
                StudioPropertyRow(title: "Integrity", value: image.checksum, monospaced: true)
                StudioPropertyRow(title: "Imported", value: image.importedAt.formatted(date: .abbreviated, time: .shortened))
                StudioPropertyRow(title: "Provenance", value: "Not reported by current service contract")

                Divider()
                Button("Remove Image", role: .destructive) { model.prepareImageRemoval(for: image.id) }
                    .disabled(model.isImageRemovalRunning(image.id) || !model.canBeginPrivilegedOperation || image.readiness == .importing)
                    .help(image.readiness == .importing ? "Wait for import and verification to finish" : "Remove managed media and extracted boot assets")
            }
            .padding(StudioSpacing.xLarge)
        }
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
                .disabled(model.isImageMetadataOperationRunning || !model.canBeginPrivilegedOperation)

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
