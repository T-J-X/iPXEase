import SwiftUI

struct StudioImageLibraryView: View {
    @Environment(StudioAppModel.self) private var model
    @State private var searchQuery = ""
    @State private var layout: LibraryLayout = .grid
    @State private var isDropTargeted = false
    @State private var pendingRemoval: StudioBootImage?

    private enum LibraryLayout: String, CaseIterable, Identifiable {
        case grid
        case list

        var id: String { rawValue }
        var symbol: String { self == .grid ? "square.grid.2x2" : "list.bullet" }
    }

    private var filteredImages: [StudioBootImage] {
        guard !searchQuery.isEmpty else { return model.snapshot.images }
        return model.snapshot.images.filter {
            $0.name.localizedCaseInsensitiveContains(searchQuery)
                || $0.release.localizedCaseInsensitiveContains(searchQuery)
                || $0.family.rawValue.localizedCaseInsensitiveContains(searchQuery)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 24)
                .padding(.top, 24)
                .padding(.bottom, 18)

            if model.snapshot.images.isEmpty {
                StudioCard {
                    StudioEmptyState(
                        symbol: "opticaldisc.fill",
                        title: "Build your boot library",
                        detail: "Drop an Ubuntu, Debian, Fedora, Arch, Windows 10, or Windows 11 ISO here. PXE Studio will inspect it before advertising anything.",
                        actionTitle: "Import ISO"
                    ) { model.isShowingImporter = true }
                }
                .padding(24)
            } else if filteredImages.isEmpty {
                StudioEmptyState(
                    symbol: "magnifyingglass",
                    title: "No matching images",
                    detail: "Try another name, release, or operating-system family."
                )
            } else {
                ScrollView {
                    Group {
                        switch layout {
                        case .grid: grid
                        case .list: list
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                }
            }
        }
        .background {
            ZStack {
                Color.clear
                if isDropTargeted {
                    StudioPalette.cyan.opacity(0.08)
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(StudioPalette.cyan, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                        .padding(12)
                }
            }
        }
        .overlay {
            if isDropTargeted {
                Label("Drop ISO to import", systemImage: "square.and.arrow.down.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(StudioPalette.cyan)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 14)
                    .studioLiquidControl(in: Capsule(), tint: StudioPalette.cyan.opacity(0.2))
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let iso = urls.first(where: { $0.pathExtension.lowercased() == "iso" }) else { return false }
            model.importImage(at: iso)
            return true
        } isTargeted: { isDropTargeted = $0 }
        .confirmationDialog(
            "Remove \(pendingRemoval?.name ?? "image")?",
            isPresented: Binding(
                get: { pendingRemoval != nil },
                set: { if !$0 { pendingRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Remove Image", role: .destructive) {
                guard let image = pendingRemoval else { return }
                model.selectedImageID = image.id
                pendingRemoval = nil
                model.removeSelectedImage()
            }
            Button("Cancel", role: .cancel) { pendingRemoval = nil }
        } message: {
            Text("The managed ISO and extracted boot assets will be removed. This cannot be undone.")
        }
        .navigationTitle("Image Library")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 18) {
            StudioPageHeader(
                title: "Image Library",
                subtitle: "Validated operating-system media and generated boot assets.",
                symbol: StudioDestination.images.symbol
            )

            HStack(spacing: 12) {
                TextField("Search images", text: $searchQuery)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 310)
                    .accessibilityLabel("Search boot images")

                Spacer()

                Picker("Layout", selection: $layout) {
                    ForEach(LibraryLayout.allCases) { option in
                        Image(systemName: option.symbol)
                            .tag(option)
                            .accessibilityLabel(option.rawValue.capitalized)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 82)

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

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 238, maximum: 320), spacing: 16)], spacing: 16) {
            ForEach(filteredImages) { image in
                Button {
                    model.selectedImageID = image.id
                } label: {
                    StudioImageCard(image: image, isSelected: model.selectedImageID == image.id)
                }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Show Details") { model.selectedImageID = image.id }
                        Divider()
                        Button("Remove Image", role: .destructive) {
                            pendingRemoval = image
                        }
                    }
            }
        }
    }

    private var list: some View {
        StudioCard(padding: 0) {
            LazyVStack(spacing: 0) {
                HStack {
                    Text("IMAGE").frame(maxWidth: .infinity, alignment: .leading)
                    Text("FIRMWARE").frame(width: 130, alignment: .leading)
                    Text("SIZE").frame(width: 90, alignment: .trailing)
                    Text("STATUS").frame(width: 120, alignment: .trailing)
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)

                Divider()

                ForEach(filteredImages) { image in
                    Button {
                        model.selectedImageID = image.id
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: image.family.symbol)
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(familyTint(image.family))
                                .frame(width: 30, height: 30)
                                .background(familyTint(image.family).opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(image.name).font(.callout.weight(.medium))
                                Text(image.release).font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Text(image.firmwareSummary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 130, alignment: .leading)
                            Text(image.formattedSize)
                                .font(.caption.monospacedDigit())
                                .frame(width: 90, alignment: .trailing)
                            StudioStatusPill(
                                text: image.readiness.rawValue,
                                symbol: image.readiness.symbol,
                                color: StudioPalette.readinessColor(image.readiness)
                            )
                            .frame(width: 120, alignment: .trailing)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .background(model.selectedImageID == image.id ? StudioPalette.indigo.opacity(0.11) : Color.clear)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider().padding(.leading, 58)
                }
            }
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
                        colors: [familyTint(image.family).opacity(0.28), StudioPalette.graphite.opacity(0.42)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(height: 126)

                    Image(systemName: image.family.symbol)
                        .font(.system(size: 48, weight: .medium))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.white.opacity(0.92))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityHidden(true)

                    if image.secureBoot {
                        Label("Secure Boot", systemImage: "checkmark.shield.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(.black.opacity(0.24), in: Capsule())
                            .padding(10)
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(image.name)
                            .font(.headline)
                            .lineLimit(1)
                        Text("\(image.release) · \(image.architecture)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        StudioStatusPill(
                            text: image.readiness.rawValue,
                            symbol: image.readiness.symbol,
                            color: StudioPalette.readinessColor(image.readiness)
                        )
                        Spacer()
                        Text(image.formattedSize)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(16)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(isSelected ? StudioPalette.cyan : .clear, lineWidth: 2)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
        .accessibilityHint("Select to show image details")
    }
}

struct StudioImageInspector: View {
    @Environment(StudioAppModel.self) private var model
    let image: StudioBootImage
    @State private var confirmsRemoval = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [familyTint(image.family).opacity(0.3), StudioPalette.indigo.opacity(0.08)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: image.family.symbol)
                        .font(.system(size: 42, weight: .medium))
                        .foregroundStyle(familyTint(image.family))
                }
                .frame(height: 112)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 5) {
                    Text(image.name).font(.title2.weight(.semibold))
                    Text("\(image.release) · \(image.architecture)")
                        .font(.callout).foregroundStyle(.secondary)
                }

                StudioStatusPill(
                    text: image.readiness.rawValue,
                    symbol: image.readiness.symbol,
                    color: StudioPalette.readinessColor(image.readiness)
                )

                if let note = image.note {
                    Text(note)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(StudioPalette.amber.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                }

                Divider()

                inspectorRow("Operating system", image.family.rawValue)
                inspectorRow("Size", image.formattedSize)
                inspectorRow("Firmware", image.firmwareSummary)
                inspectorRow("SHA-256", image.checksum, monospaced: true)
                inspectorRow("Imported", image.importedAt.formatted(date: .abbreviated, time: .shortened))

                Divider()

                Button("Remove Image", role: .destructive) { confirmsRemoval = true }
                    .disabled(model.isPerformingCommand)
            }
            .padding(22)
        }
        .confirmationDialog(
            "Remove \(image.name)?",
            isPresented: $confirmsRemoval,
            titleVisibility: .visible
        ) {
            Button("Remove Image", role: .destructive) { model.removeSelectedImage() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The managed ISO and extracted boot assets will be removed. This cannot be undone.")
        }
    }

    private func inspectorRow(_ title: String, _ value: String, monospaced: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value)
                .font(monospaced ? .caption.monospaced() : .callout)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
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
