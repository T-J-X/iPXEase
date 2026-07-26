import AppKit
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
        .searchable(text: $searchQuery, placement: .toolbar, prompt: "Search images")
        .background(dropBackground)
        .overlay { dropOverlay }
        .dropDestination(for: URL.self) { urls, _ in
            guard let iso = urls.first(where: { $0.pathExtension.lowercased() == "iso" }) else { return false }
            model.importImage(at: iso)
            return true
        } isTargeted: { isDropTargeted = $0 }
        .confirmationDialog(
            "Remove \(model.pendingRemovalImage?.name ?? "image")?",
            isPresented: Binding(
                get: { model.imageRemovalPreflight != nil },
                set: { if !$0 { model.cancelImageRemoval() } }
            ),
            titleVisibility: .visible
        ) {
            if let preflight = model.imageRemovalPreflight, preflight.canExecute {
                Button("Remove Image", role: .destructive) {
                    model.executeImageRemoval()
                }
            }
            Button("Cancel", role: .cancel) { model.cancelImageRemoval() }
        } message: {
            if let preflight = model.imageRemovalPreflight {
                VStack(alignment: .leading, spacing: StudioSpacing.small) {
                    Text("The managed ISO and extracted boot assets will be removed. Profiles that depend on this image may stop being ready. This cannot be undone.")
                    if preflight.canExecute {
                        Text("Resolved targets:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(preflight.resolvedTargets, id: \.self) { target in
                            Text("• \(target.target) · \(target.ownership.label) · " + (target.exists ? "present" : "missing"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("Removal is blocked:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(preflight.blockers, id: \.self) { blocker in
                            Text("• \(blocker)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                Text("Preparing image removal.")
            }
        }
        .navigationTitle("Image Library")
    }

    @ViewBuilder
    private var content: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.large) {
            if model.snapshot.images.isEmpty {
                StudioCard {
                    StudioEmptyState(
                        symbol: "opticaldisc.fill",
                        title: "Build your boot library",
                        detail: "Drop a supported Linux or Windows ISO here. PXE Studio inspects it before advertising anything.",
                        actionTitle: "Import ISO"
                    ) { model.isShowingImporter = true }
                }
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

            if !model.sortedDiscoveredLibraryImages.isEmpty {
                discoveredImageSection
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.large) {
            StudioPageHeader(
                title: "Image Library",
                subtitle: "Validated operating-system media and generated boot assets.",
                symbol: StudioDestination.images.symbol
            )

            HStack(spacing: StudioSpacing.small) {
                Picker("Filter", selection: $filter) {
                    ForEach(ImageFilter.allCases) { option in Text(option.rawValue).tag(option) }
                }
                .frame(width: 160)

                Picker("Sort", selection: $sort) {
                    ForEach(ImageSort.allCases) { option in Text(option.rawValue).tag(option) }
                }
                .frame(width: 150)

                Spacer(minLength: StudioSpacing.small)

                Picker("Layout", selection: $layout) {
                    ForEach(LibraryLayout.allCases) { option in
                        Label(option.title, systemImage: option.symbol).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 86)

                Button {
                    model.isShowingImporter = true
                } label: {
                    Label(model.isImporting ? "Importing…" : "Import ISO", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .tint(StudioPalette.indigo)
                .disabled(model.isImporting)
            }
        }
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
                Button("Bulk removal is unavailable") {}
                    .disabled(true)
            }
        }
    }

    @ViewBuilder
    private func imageContextMenu(_ image: StudioBootImage) -> some View {
        Button("Show in Inspector", systemImage: "sidebar.trailing") {
            model.selectedImageIDs = [image.id]
            model.isInspectorPresented = true
        }
        Divider()
        Button("Remove Image", systemImage: "trash", role: .destructive) {
            model.prepareImageRemoval(for: image.id)
        }
        .disabled(model.isPerformingCommand || image.readiness == .importing)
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
                            Text(image.formattedSize).font(.caption2.monospacedDigit())
                            Text(image.modificationDate.formatted(date: .numeric, time: .shortened))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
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
                    .disabled(model.isPerformingCommand || image.readiness == .importing)
                    .help(image.readiness == .importing ? "Wait for import and verification to finish" : "Remove managed media and extracted boot assets")
            }
            .padding(StudioSpacing.xLarge)
        }
    }
}

struct StudioImageSelectionInspector: View {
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
                StudioNotice(
                    title: "Bulk actions unavailable",
                    detail: "The current service contract supports single-image removal only. Multi-selection is available for inspection and future integration surfaces.",
                    symbol: "info.circle.fill",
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
