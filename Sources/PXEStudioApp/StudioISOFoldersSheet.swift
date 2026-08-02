import PXECore
import SwiftUI

struct StudioISOFoldersSheet: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let discoveredImages = model.sortedDiscoveredLibraryImages

        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: StudioSpacing.xLarge) {
                    StudioLibrarySourcesManager(presentation: .library)

                    Divider()

                    discoveredHeader(count: discoveredImages.count)

                    if discoveredImages.isEmpty {
                        ContentUnavailableView(
                            "No discovered ISOs",
                            systemImage: "opticaldiscdrive",
                            description: Text("Add or scan an ISO folder to discover media without serving it.")
                        )
                        .frame(maxWidth: .infinity, minHeight: 180)
                    } else {
                        ForEach(Array(discoveredImages.enumerated()), id: \.element.id) { index, image in
                            StudioDiscoveredISOFileRow(image: image)
                            if index < discoveredImages.count - 1 {
                                Divider()
                            }
                        }
                    }
                }
                .padding(StudioSpacing.xLarge)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("images.isoFolders.scroller")
            .navigationTitle("ISO Folders")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Close", action: dismiss.callAsFunction)
                        .accessibilityIdentifier("images.isoFolders.close")
                }
            }
        }
        .frame(minWidth: 680, idealWidth: 760, minHeight: 520, idealHeight: 640)
    }

    private func discoveredHeader(count: Int) -> some View {
        StudioCountedSectionHeader(
            title: "Discovered ISOs",
            subtitle: "These files are unverified discovery results. Import and validate one before it can appear in the PXE menu.",
            symbol: "opticaldiscdrive.fill",
            count: count,
            countAccessibilityLabel: "\(count) discovered ISOs"
        )
    }
}

private struct StudioDiscoveredISOFileRow: View {
    let image: StudioDiscoveredLibraryImage

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: StudioSpacing.medium) {
                fileIdentity
                Spacer(minLength: StudioSpacing.medium)
                fileStatus
            }
            VStack(alignment: .leading, spacing: StudioSpacing.small) {
                fileIdentity
                fileStatus
            }
        }
        .padding(.vertical, StudioSpacing.xSmall)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("images.discovered.\(image.id.uuidString)")
    }

    private var fileIdentity: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(image.filename)
                .font(StudioTypography.log)
            Text("\(image.sourceName) · \(image.relativePath)")
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .truncationMode(.middle)
            Text("Discovered \(image.discoveredAt.formatted(date: .numeric, time: .shortened))")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var fileStatus: some View {
        VStack(alignment: .trailing, spacing: 2) {
            StudioStatusPill(
                text: image.availability.displayTitle,
                symbol: image.availability.symbol,
                color: image.availability.color
            )
            Text(image.formattedSize)
                .font(.caption2.monospacedDigit())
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
}

private extension DiscoveredLibraryImageAvailability {
    var displayTitle: String {
        switch self {
        case .available: "Available"
        case .offline: "Offline"
        case .missing: "Missing"
        case .changed: "Changed"
        case .permissionBlocked: "Permission required"
        }
    }

    var symbol: String {
        switch self {
        case .available: "checkmark.circle.fill"
        case .offline: "externaldrive.badge.xmark"
        case .missing: "questionmark.folder.fill"
        case .changed: "arrow.triangle.2.circlepath"
        case .permissionBlocked: "lock.trianglebadge.exclamationmark.fill"
        }
    }

    var color: Color {
        switch self {
        case .available: StudioPalette.mint
        case .changed: StudioPalette.amber
        case .offline, .missing, .permissionBlocked: StudioPalette.rose
        }
    }
}
