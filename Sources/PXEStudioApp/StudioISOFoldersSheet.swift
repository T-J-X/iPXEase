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
                            let sourceIsEnabled = model.librarySources.first(where: {
                                $0.id == image.sourceID
                            })?.isEnabled == true
                            StudioDiscoveredISOFileRow(
                                image: image,
                                operationLabel: model.librarySourceOperationLabel(for: image.sourceID),
                                canVerify: model.canManageLibrarySources
                                    && sourceIsEnabled
                                    && (image.availability == .available || image.availability == .changed),
                                disabledHelp: verificationDisabledHelp(
                                    for: image,
                                    sourceIsEnabled: sourceIsEnabled
                                ),
                                verify: { model.reconcileLibrarySourceObservation(image.id) },
                                addReference: {
                                    model.addLibrarySourceObservationAsReference(image.id)
                                }
                            )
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
            subtitle: "Discovery never serves media. Verify Identity hashes the exact read-only file; an unmatched ISO can then be added explicitly as a user-owned reference.",
            symbol: "opticaldiscdrive.fill",
            count: count,
            countAccessibilityLabel: "\(count) discovered ISOs"
        )
    }

    private func verificationDisabledHelp(
        for image: StudioDiscoveredLibraryImage,
        sourceIsEnabled: Bool
    ) -> String {
        guard sourceIsEnabled else {
            return "Enable this ISO folder before verifying its files."
        }
        guard image.availability == .available || image.availability == .changed else {
            return "Reconnect or rescan this ISO folder before verifying the file."
        }
        return model.librarySourceManagementHelp
    }
}

private struct StudioDiscoveredISOFileRow: View {
    let image: StudioDiscoveredLibraryImage
    let operationLabel: String?
    let canVerify: Bool
    let disabledHelp: String
    let verify: () -> Void
    let addReference: () -> Void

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
        .accessibilityElement(children: .contain)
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
            StudioStatusPill(
                text: image.identityStatus.title,
                symbol: image.identityStatus.symbol,
                color: image.identityStatus.color
            )
            .padding(.top, StudioSpacing.xSmall)

            if image.identity?.state != .attached {
                if let operationLabel {
                    ProgressView(operationLabel)
                        .controlSize(.small)
                        .font(.caption)
                        .lineLimit(2)
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: StudioSpacing.small) { observationActions }
                        VStack(alignment: .trailing, spacing: StudioSpacing.small) {
                            observationActions
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var observationActions: some View {
        if image.identity?.state == .verifiedUnmatched {
            Button("Add to Library as Reference", action: addReference)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(!canVerify)
                .help(canVerify
                      ? "Create a library entry that keeps this verified ISO in its original folder. It remains Action Required and is not offered to PXE clients until validated."
                      : disabledHelp)
                .accessibilityIdentifier("images.discovered.\(image.id.uuidString).addReference")
        }
        Button(image.identity == nil ? "Verify Identity" : "Verify Again", action: verify)
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(!canVerify)
            .help(canVerify
                  ? "Hash this exact ISO and reconcile it with existing canonical images."
                  : disabledHelp)
            .accessibilityIdentifier("images.discovered.\(image.id.uuidString).verifyIdentity")
    }
}

private extension StudioDiscoveredLibraryImage {
    var identityStatus: (title: String, symbol: String, color: Color) {
        switch identity?.state {
        case .attached:
            ("Linked to canonical image", "link.circle.fill", StudioPalette.mint)
        case .verifiedUnmatched:
            ("Verified · no existing match", "checkmark.shield.fill", StudioPalette.amber)
        case .stale:
            ("Identity needs reverification", "arrow.triangle.2.circlepath.circle.fill", StudioPalette.amber)
        case nil:
            ("Identity unverified", "questionmark.diamond.fill", .secondary)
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
