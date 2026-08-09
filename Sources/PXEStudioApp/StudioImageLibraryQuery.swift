import Foundation

enum StudioImageLibraryLayout: String, CaseIterable, Identifiable, Sendable {
    case grid
    case table

    var id: String { rawValue }
    var symbol: String { self == .grid ? "square.grid.2x2" : "tablecells" }
    var title: String { self == .grid ? "Grid" : "Table" }
}

enum StudioImageLibraryFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All images"
    case ready = "Ready"
    case attention = "Needs attention"

    var id: String { rawValue }
}

enum StudioImageLibrarySort: String, CaseIterable, Identifiable, Sendable {
    case name = "Name"
    case newest = "Newest import"
    case size = "Size"
    case readiness = "Readiness"

    var id: String { rawValue }
}

enum StudioImageLibraryQuery {
    static func results(
        in images: [StudioBootImage],
        searchText: String,
        filter: StudioImageLibraryFilter,
        sort: StudioImageLibrarySort
    ) -> [StudioBootImage] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return images
            .filter { image in
                matchesSearch(image, query: query) && matchesFilter(image, filter: filter)
            }
            .sorted { orderedBefore($0, $1, sort: sort) }
    }

    private static func matchesSearch(_ image: StudioBootImage, query: String) -> Bool {
        guard !query.isEmpty else { return true }
        return image.presentationTitle.localizedCaseInsensitiveContains(query)
            || image.sourceFilename.localizedCaseInsensitiveContains(query)
            || (image.edition?.localizedCaseInsensitiveContains(query) ?? false)
            || image.release.localizedCaseInsensitiveContains(query)
            || image.family.rawValue.localizedCaseInsensitiveContains(query)
            || image.architecture.localizedCaseInsensitiveContains(query)
            || image.metadata.values.contains(where: { $0.localizedCaseInsensitiveContains(query) })
        }

    private static func matchesFilter(
        _ image: StudioBootImage,
        filter: StudioImageLibraryFilter
    ) -> Bool {
        switch filter {
        case .all:
            true
        case .ready:
            image.readiness == .ready
        case .attention:
            image.readiness != .ready
        }
    }

    private static func orderedBefore(
        _ first: StudioBootImage,
        _ second: StudioBootImage,
        sort: StudioImageLibrarySort
    ) -> Bool {
        switch sort {
        case .name:
            let comparison = first.presentationTitle.localizedStandardCompare(second.presentationTitle)
            if comparison != .orderedSame { return comparison == .orderedAscending }
        case .newest:
            if first.importedAt != second.importedAt { return first.importedAt > second.importedAt }
        case .size:
            if first.sizeBytes != second.sizeBytes { return first.sizeBytes > second.sizeBytes }
        case .readiness:
            let comparison = first.readiness.rawValue.localizedStandardCompare(second.readiness.rawValue)
            if comparison != .orderedSame { return comparison == .orderedAscending }
        }
        return first.id.uuidString < second.id.uuidString
    }
}
