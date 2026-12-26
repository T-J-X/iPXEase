import Foundation
import SwiftUI

/// Requests only. The presenter closes this sheet and performs the action from
/// its onDismiss callback, so another sheet never competes with the palette.
enum StudioCommandPaletteAction: Equatable {
    case navigate(StudioDestination)
    case importISO
    case showOperations
    case runDiagnostics
    case openImage(UUID)
    case openProfile(UUID)
    case openSettings
    case createBootProfile
}

enum StudioCommandPaletteSection: String, CaseIterable, Identifiable {
    case quickActions
    case destinations
    case images
    case profiles

    var id: String { rawValue }

    var title: String {
        switch self {
        case .quickActions: "Quick Actions"
        case .destinations: "Destinations"
        case .images: "Images"
        case .profiles: "Profiles"
        }
    }
}

struct StudioCommandPaletteEntry: Identifiable, Equatable {
    let id: String
    let section: StudioCommandPaletteSection
    let title: String
    let subtitle: String
    let symbol: String
    let action: StudioCommandPaletteAction
    let availability: StudioControlAvailability
    let normalizedTitle: String
    let normalizedSearchText: String

    init(
        id: String,
        section: StudioCommandPaletteSection,
        title: String,
        subtitle: String,
        symbol: String,
        action: StudioCommandPaletteAction,
        availability: StudioControlAvailability,
        keywords: String = ""
    ) {
        self.id = id
        self.section = section
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.action = action
        self.availability = availability
        normalizedTitle = StudioCommandPaletteSearch.normalize(title)
        normalizedSearchText = StudioCommandPaletteSearch.normalize(
            "\(title) \(subtitle) \(section.title) \(keywords)"
        )
    }
}

struct StudioCommandPaletteResultSection: Identifiable, Equatable {
    let section: StudioCommandPaletteSection
    var entries: [StudioCommandPaletteEntry]
    var id: String { section.id }
}

struct StudioCommandPaletteSearchResult: Equatable {
    let sections: [StudioCommandPaletteResultSection]
    let totalCount: Int
    var entries: [StudioCommandPaletteEntry] { sections.flatMap(\.entries) }
}

enum StudioCommandPaletteSearch {
    // All search stays inside a bounded, already loaded catalog snapshot.
    static let maximumCatalogEntriesPerKind = 1_000
    static let maximumVisibleResults = 80

    static func normalize(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    static func results(
        for query: String,
        in entries: [StudioCommandPaletteEntry],
        limit: Int = maximumVisibleResults
    ) -> StudioCommandPaletteSearchResult {
        let normalizedQuery = normalize(query)
        let terms = normalizedQuery.split(separator: " ").map(String.init)
        let matches = entries.enumerated().compactMap { offset, entry -> (Int, Int, StudioCommandPaletteEntry)? in
            guard terms.allSatisfy({ entry.normalizedSearchText.contains($0) }) else { return nil }
            let rank: Int
            if normalizedQuery.isEmpty || entry.normalizedTitle == normalizedQuery {
                rank = 0
            } else if entry.normalizedTitle.hasPrefix(normalizedQuery) {
                rank = 1
            } else if terms.allSatisfy({ entry.normalizedTitle.contains($0) }) {
                rank = 2
            } else {
                rank = 3
            }
            return (rank, offset, entry)
        }.sorted { lhs, rhs in
            lhs.0 == rhs.0 ? lhs.1 < rhs.1 : lhs.0 < rhs.0
        }

        // The best matching section comes first. Keep its rows together, with
        // stable identities and the original catalog order for equal matches.
        var sections: [StudioCommandPaletteResultSection] = []
        for (_, _, entry) in matches.prefix(max(0, limit)) {
            if let index = sections.firstIndex(where: { $0.section == entry.section }) {
                sections[index].entries.append(entry)
            } else {
                sections.append(.init(section: entry.section, entries: [entry]))
            }
        }
        return StudioCommandPaletteSearchResult(sections: sections, totalCount: matches.count)
    }

    static func nextSelection(
        in entries: [StudioCommandPaletteEntry],
        currentID: String?,
        direction: Int
    ) -> String? {
        let available = entries.filter { $0.availability.isEnabled }
        guard !available.isEmpty else { return nil }
        guard let index = available.firstIndex(where: { $0.id == currentID }) else {
            return direction < 0 ? available.last?.id : available.first?.id
        }
        let offset = direction < 0 ? -1 : 1
        return available[(index + offset + available.count) % available.count].id
    }

    static func catalog(
        images: [StudioBootImage],
        profiles: [StudioBootProfile],
        importAvailability: StudioControlAvailability,
        diagnosticsAvailability: StudioControlAvailability,
        profileCreationAvailability: StudioControlAvailability
    ) -> [StudioCommandPaletteEntry] {
        var entries: [StudioCommandPaletteEntry] = [
            .init(id: "import", section: .quickActions, title: "Import ISO", subtitle: "Add installation media to your image library", symbol: "square.and.arrow.down", action: .importISO, availability: importAvailability, keywords: "add media disk image"),
            .init(id: "createProfile", section: .quickActions, title: "Create Boot Profile", subtitle: "Choose media and plan an installation", symbol: "sparkles", action: .createBootProfile, availability: profileCreationAvailability, keywords: "new profile setup assistant deployment"),
            .init(id: "diagnostics", section: .quickActions, title: "Run Checks", subtitle: "Check your network and server configuration", symbol: "stethoscope", action: .runDiagnostics, availability: diagnosticsAvailability, keywords: "diagnostics preflight verify"),
            .init(id: "operations", section: .quickActions, title: "Operations", subtitle: "Review current work and recent results", symbol: "arrow.trianglehead.2.clockwise", action: .showOperations, availability: .enabled("Show imports, downloads and other ongoing work."), keywords: "progress tasks jobs transfers"),
        ]
        entries += StudioDestination.allCases.map { destination in
            .init(id: "destination.\(destination.id)", section: .destinations, title: destination.title, subtitle: "Open \(destination.title)", symbol: destination.symbol, action: .navigate(destination), availability: .enabled("Open \(destination.title)."), keywords: destination.rawValue)
        }
        entries.append(.init(id: "settings", section: .destinations, title: "Settings", subtitle: "Appearance, permissions and preferences", symbol: "gearshape", action: .openSettings, availability: .enabled("Open IPXease settings."), keywords: "helper security general configuration"))
        entries += images.prefix(maximumCatalogEntriesPerKind).sorted {
            $0.presentationTitle.localizedStandardCompare($1.presentationTitle) == .orderedAscending
        }.map { image in
            .init(id: "image.\(image.id.uuidString.lowercased())", section: .images, title: image.presentationTitle, subtitle: "\(image.metadataSummary) · \(image.readiness.rawValue)", symbol: "opticaldisc", action: .openImage(image.id), availability: .enabled("Open this image in the library."), keywords: "\(image.name) \(image.sourceFilename) \(image.family.rawValue)")
        }
        entries += profiles.prefix(maximumCatalogEntriesPerKind).sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }.map { profile in
            .init(id: "profile.\(profile.id.uuidString.lowercased())", section: .profiles, title: profile.name, subtitle: "\(profile.subtitle) · \(profile.isEnabled ? "Enabled" : "Disabled")", symbol: "list.bullet.rectangle.portrait", action: .openProfile(profile.id), availability: .enabled("Open this saved boot profile."), keywords: "\(profile.firmwareDisplay) boot install")
        }
        return entries
    }
}

private struct StudioCommandPaletteInputs: Equatable {
    let images: [StudioBootImage]
    let profiles: [StudioBootProfile]
    let importAvailability: StudioControlAvailability
    let diagnosticsAvailability: StudioControlAvailability
    let profileCreationAvailability: StudioControlAvailability
}

struct StudioCommandPaletteView: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var selectedEntryID: String?
    @State private var entries: [StudioCommandPaletteEntry] = []
    @State private var results = StudioCommandPaletteSearchResult(sections: [], totalCount: 0)

    let perform: (StudioCommandPaletteAction) -> Void

    var body: some View {
        let inputs = StudioCommandPaletteInputs(
            images: Array(model.snapshot.images.prefix(StudioCommandPaletteSearch.maximumCatalogEntriesPerKind)),
            profiles: Array(model.snapshot.profiles.prefix(StudioCommandPaletteSearch.maximumCatalogEntriesPerKind)),
            importAvailability: model.importImageControlAvailability,
            diagnosticsAvailability: model.diagnosticsControlAvailability,
            profileCreationAvailability: model.isAnyProfileOperationRunning
                ? .disabled("Wait for the current profile operation to finish.")
                : model.profileEditingControlAvailability
        )

        VStack(spacing: 0) {
            StudioCommandPaletteHeader(
                query: $query,
                move: moveSelection,
                submit: activateSelection,
                close: { dismiss() }
            )
            .padding(StudioSpacing.large)

            Divider()

            StudioCommandPaletteResults(
                sections: results.sections,
                query: query,
                selectedEntryID: selectedEntryID,
                select: { selectedEntryID = $0 },
                activate: activate
            )

            Divider()

            StudioCommandPaletteFooter(
                visibleCount: results.entries.count,
                totalCount: results.totalCount
            )
        }
        .frame(width: 680, height: 510)
        .background(StudioPalette.canvas)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("palette.sheet")
        .onChange(of: inputs, initial: true) { _, inputs in
            entries = StudioCommandPaletteSearch.catalog(
                images: inputs.images,
                profiles: inputs.profiles,
                importAvailability: inputs.importAvailability,
                diagnosticsAvailability: inputs.diagnosticsAvailability,
                profileCreationAvailability: inputs.profileCreationAvailability
            )
            refreshResults(resetSelection: false)
        }
        .onChange(of: query) { _, _ in refreshResults(resetSelection: true) }
        .onKeyPress(.upArrow) { moveSelection(-1); return .handled }
        .onKeyPress(.downArrow) { moveSelection(1); return .handled }
        .onKeyPress(.return) { activateSelection(); return .handled }
        .onKeyPress(.escape) { dismiss(); return .handled }
    }

    private func refreshResults(resetSelection: Bool) {
        results = StudioCommandPaletteSearch.results(for: query, in: entries)
        let visible = results.entries
        if resetSelection || !visible.contains(where: { $0.id == selectedEntryID && $0.availability.isEnabled }) {
            selectedEntryID = visible.first(where: { $0.availability.isEnabled })?.id
        }
    }

    private func moveSelection(_ direction: Int) {
        selectedEntryID = StudioCommandPaletteSearch.nextSelection(
            in: results.entries,
            currentID: selectedEntryID,
            direction: direction
        )
    }

    private func activateSelection() {
        guard let entry = results.entries.first(where: { $0.id == selectedEntryID }) else { return }
        activate(entry)
    }

    private func activate(_ entry: StudioCommandPaletteEntry) {
        guard entries.contains(where: { $0.id == entry.id && $0.availability.isEnabled }) else { return }
        perform(entry.action)
    }
}

private struct StudioCommandPaletteHeader: View {
    @Binding var query: String
    @FocusState private var isSearchFocused: Bool
    let move: (Int) -> Void
    let submit: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.medium) {
            HStack {
                Text("Command Palette").font(StudioTypography.sectionTitle)
                Spacer()
                Button("Close", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("Close command palette")
                    .accessibilityIdentifier("palette.close")
            }
            HStack(spacing: StudioSpacing.medium) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Search commands, images and profiles", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($isSearchFocused)
                    .onSubmit(submit)
                    .onKeyPress(.upArrow) { move(-1); return .handled }
                    .onKeyPress(.downArrow) { move(1); return .handled }
                    .accessibilityLabel("Search commands, images and profiles")
                    .accessibilityIdentifier("palette.search")
                if !query.isEmpty {
                    Button("Clear search", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("palette.search.clear")
                }
            }
        }
        .padding(StudioSpacing.large)
        .studioLiquidControl(in: RoundedRectangle(cornerRadius: StudioRadius.elevated), tint: .clear)
        .task { isSearchFocused = true }
    }
}

private struct StudioCommandPaletteResults: View {
    let sections: [StudioCommandPaletteResultSection]
    let query: String
    let selectedEntryID: String?
    let select: (String) -> Void
    let activate: (StudioCommandPaletteEntry) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: StudioSpacing.small) {
                    if sections.isEmpty {
                        ContentUnavailableView.search(text: query)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, StudioSpacing.section)
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("palette.empty")
                    }
                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                            Text(section.section.title)
                                .font(StudioTypography.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, StudioSpacing.medium)
                                .padding(.top, StudioSpacing.small)
                            ForEach(section.entries) { entry in
                                StudioCommandPaletteRow(
                                    entry: entry,
                                    isSelected: selectedEntryID == entry.id,
                                    action: { activate(entry) }
                                )
                                .id(entry.id)
                                .onHover { hovering in
                                    if hovering, entry.availability.isEnabled { select(entry.id) }
                                }
                            }
                        }
                    }
                }
                .padding(StudioSpacing.small)
            }
            .onChange(of: selectedEntryID) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("palette.results")
    }
}

private struct StudioCommandPaletteRow: View {
    let entry: StudioCommandPaletteEntry
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: StudioSpacing.medium) {
                Image(systemName: entry.symbol)
                    .font(.system(size: 16, weight: .medium))
                    .frame(width: 26)
                    .foregroundStyle(entry.availability.isEnabled ? StudioPalette.interactiveSky : Color.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.title).font(StudioTypography.body.weight(.medium))
                    Text(entry.availability.disabledReason ?? entry.subtitle)
                        .font(StudioTypography.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: StudioSpacing.small)
                if !entry.availability.isEnabled {
                    Image(systemName: "lock.fill").foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                } else if isSelected {
                    Image(systemName: "return").foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, StudioSpacing.medium)
            .padding(.vertical, StudioSpacing.small)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(isSelected ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: StudioRadius.control))
        }
        .buttonStyle(.plain)
        .disabled(!entry.availability.isEnabled)
        .help(entry.availability.help)
        .accessibilityLabel(entry.title)
        .accessibilityValue(entry.availability.disabledReason ?? entry.subtitle)
        .accessibilityHint(entry.availability.help)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("palette.result.\(entry.id)")
    }
}

private struct StudioCommandPaletteFooter: View {
    let visibleCount: Int
    let totalCount: Int

    var body: some View {
        HStack(spacing: StudioSpacing.medium) {
            Text("↑ ↓ to choose · Return to open · Esc to close")
                .foregroundStyle(.secondary)
            Spacer()
            Text(visibleCount < totalCount ? "\(visibleCount) of \(totalCount) results · Refine search" : "\(totalCount) results")
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .font(StudioTypography.caption)
        .padding(.horizontal, StudioSpacing.large)
        .padding(.vertical, StudioSpacing.medium)
    }
}
