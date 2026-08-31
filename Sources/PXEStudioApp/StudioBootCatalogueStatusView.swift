import PXECore
import SwiftUI

enum StudioBootCatalogueStatusSource {
    /// The native pane displays only the exact catalogue carried by the
    /// immutable Active publication. Flat menu rows and desired profiles are
    /// never used as a fallback because neither contains cache truth.
    static func resolve(
        _ publication: PXECore.BootMenuPublicationSnapshot?
    ) -> PXECore.BootCatalogueSnapshot? {
        guard let publication,
              publication.state == .active,
              let generationID = publication.generationID,
              let catalogRevision = publication.catalogRevision,
              let catalogue = publication.catalogue,
              catalogue.generationID == generationID,
              catalogue.revision == catalogRevision else {
            return nil
        }
        return catalogue
    }
}

struct StudioBootCatalogueRowPresentation: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let category: BootCatalogueCategory
    let statusTitle: String
    let statusDetail: String
    let statusSymbol: String
    let isSelectable: Bool
    let isDefault: Bool

    var accessibilityIdentifier: String {
        "bootCatalogue.entry.\(id)"
    }

    var accessibilityLabel: String {
        "\(title), \(category.title), \(statusTitle)"
    }

    init(entry: BootCatalogueEntry) {
        id = entry.id
        title = entry.title
        category = entry.category
        statusTitle = entry.cacheState.title
        statusDetail = entry.statusDetail
        isSelectable = entry.isSelectable
        isDefault = entry.isDefault

        let provenance: String
        switch entry.origin {
        case .discovery:
            provenance = "Discovered media · not admitted"
        case .profile(let profile):
            let source = switch profile.media.authority {
            case .managedLibrary: "Managed library"
            case .attachedSource: "Attached folder"
            }
            let profileState = profile.isEnabled ? "Enabled profile" : "Disabled profile"
            provenance = "\(profileState) · \(source)"
        }
        subtitle = [entry.subtitle, provenance]
            .compactMap { value in
                guard let value,
                      !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    return nil
                }
                return value
            }
            .joined(separator: " · ")

        statusSymbol = switch entry.cacheState {
        case .loaded: "checkmark.circle.fill"
        case .unloaded: "arrow.down.circle"
        case .preparing: "clock.arrow.circlepath"
        case .unavailable: "exclamationmark.triangle.fill"
        }
    }
}

struct StudioBootCatalogueSectionPresentation: Identifiable, Equatable, Sendable {
    let category: BootCatalogueCategory
    let rows: [StudioBootCatalogueRowPresentation]

    var id: BootCatalogueCategory { category }
}

struct StudioBootCataloguePresentation: Equatable, Sendable {
    let sections: [StudioBootCatalogueSectionPresentation]
    let summary: String
    let detail: String

    init(catalogue: BootCatalogueSnapshot) {
        sections = catalogue.sections.map { section in
            StudioBootCatalogueSectionPresentation(
                category: section.category,
                rows: section.entries.map(StudioBootCatalogueRowPresentation.init)
            )
        }
        let selectable = catalogue.entries.filter(\.isSelectable).count
        let unavailable = catalogue.entries.count - selectable
        let preparing = catalogue.entries.filter {
            if case .preparing = $0.cacheState { return true }
            return false
        }.count
        summary = "\(catalogue.entries.count) entries · \(selectable) selectable · \(unavailable) unavailable"
        detail = preparing == 0
            ? "Loaded and Unloaded are exact cache truth. Selecting an Unloaded profile prepares it on demand."
            : "\(preparing) profile\(preparing == 1 ? " is" : "s are") preparing. Unavailable rows remain visible with their reason."
    }
}

/// Native, keyboard-navigable and VoiceOver-labelled status presentation for
/// the same immutable catalogue shown to iPXE clients. It is intentionally
/// informational: preparation authority remains on the client selection route.
struct StudioBootCatalogueStatusView: View {
    let catalogue: BootCatalogueSnapshot
    @State private var selectedEntryID: String?

    private var presentation: StudioBootCataloguePresentation {
        StudioBootCataloguePresentation(catalogue: catalogue)
    }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(presentation.summary)
                        .font(StudioTypography.caption.weight(.semibold))
                    Text(presentation.detail)
                        .font(StudioTypography.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                List(selection: $selectedEntryID) {
                    ForEach(presentation.sections) { section in
                        Section(section.category.title) {
                            if section.rows.isEmpty {
                                Text("No entries")
                                    .foregroundStyle(.secondary)
                                    .accessibilityLabel("No \(section.category.title) entries")
                            } else {
                                ForEach(section.rows) { row in
                                    catalogueRow(row)
                                        .tag(row.id)
                                }
                            }
                        }
                    }
                }
                .listStyle(.inset)
                .frame(minHeight: 280)
                .accessibilityIdentifier("bootCatalogue.status.list")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Label("Client catalogue status", systemImage: "list.bullet.rectangle")
                .font(StudioTypography.groupTitle)
        }
        .accessibilityIdentifier("bootCatalogue.status")
    }

    private func catalogueRow(_ row: StudioBootCatalogueRowPresentation) -> some View {
        HStack(alignment: .top, spacing: StudioSpacing.medium) {
            Image(systemName: row.statusSymbol)
                .foregroundStyle(row.isSelectable ? StudioPalette.cyan : StudioPalette.amber)
                .frame(width: 18)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: StudioSpacing.small) {
                    Text(row.title)
                        .font(StudioTypography.body.weight(.semibold))
                    if row.isDefault {
                        Text("Default")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(StudioPalette.mint)
                    }
                }
                if !row.subtitle.isEmpty {
                    Text(row.subtitle)
                        .font(StudioTypography.caption)
                        .foregroundStyle(.secondary)
                }
                Text(row.statusDetail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: StudioSpacing.small)

            Text(row.statusTitle)
                .font(StudioTypography.caption.weight(.semibold))
                .foregroundStyle(row.isSelectable ? .primary : .secondary)
        }
        .padding(.vertical, StudioSpacing.xSmall)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(row.accessibilityLabel)
        .accessibilityValue(row.statusDetail)
        .accessibilityHint(
            row.isSelectable
                ? "This is client-menu status. Select the entry from an iPXE client to continue."
                : "This entry is disabled. \(row.statusDetail)"
        )
        .accessibilityIdentifier(row.accessibilityIdentifier)
        .help(row.statusDetail)
    }
}
