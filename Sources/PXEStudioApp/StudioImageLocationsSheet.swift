import Foundation
import PXECore
import SwiftUI

struct StudioImageLocationsSheet: View {
    @Environment(StudioAppModel.self) private var model
    let image: StudioBootImage

    @State private var isShowingReferencePicker = false
    @State private var pickerError: String?
    @State private var pendingDetachment: PXECore.ImageLocationDisclosure?

    private var state: StudioLoadableState<PXECore.ImageLocationDisclosureListing?> {
        model.imageLocationState(for: image.id)
    }

    private var listing: PXECore.ImageLocationDisclosureListing? {
        state.value
    }

    private var isWorking: Bool {
        state.phase.isLoading || model.isImageLocationOperationRunning(image.id)
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Image Locations")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", action: model.closeImageLocationManager)
                            .keyboardShortcut(.cancelAction)
                            .accessibilityIdentifier("images.locations.close")
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button("Refresh", systemImage: "arrow.clockwise") {
                            model.refreshImageLocations(for: image.id, presentsError: true)
                        }
                        .disabled(isWorking || !model.canManageImageLocations)
                        .help("Reload authoritative image-location state from the privileged helper")
                        .accessibilityIdentifier("images.locations.refresh")
                    }
                }
        }
        .frame(minWidth: 520, idealWidth: 680, minHeight: 460, idealHeight: 620)
        .fileImporter(
            isPresented: $isShowingReferencePicker,
            allowedContentTypes: [.pxeISOImage],
            allowsMultipleSelection: false,
            onCompletion: handleReferenceSelection
        )
        .confirmationDialog(
            "Detach this referenced ISO?",
            isPresented: Binding(
                get: { pendingDetachment != nil },
                set: { if !$0 { pendingDetachment = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Detach Reference", role: .destructive, action: detachPendingReference)
            Button("Cancel", role: .cancel) { pendingDetachment = nil }
        } message: {
            Text(detachmentMessage)
        }
        .alert(
            "Couldn’t choose that ISO",
            isPresented: Binding(
                get: { pickerError != nil },
                set: { if !$0 { pickerError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { pickerError = nil }
        } message: {
            Text(pickerError ?? "The ISO selection could not be read.")
        }
        .onAppear {
            if listing == nil, model.canManageImageLocations {
                model.refreshImageLocations(for: image.id)
            }
        }
        .accessibilityIdentifier("images.locations.sheet")
    }

    @ViewBuilder
    private var content: some View {
        if let listing {
            locationList(listing)
        } else if state.phase.isLoading {
            ProgressView("Loading image locations…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("images.locations.loading")
        } else {
            ContentUnavailableView {
                Label("Locations Unavailable", systemImage: "externaldrive.badge.exclamationmark")
            } description: {
                Text(state.failure?.message ?? model.imageLocationManagementHelp)
            } actions: {
                Button("Retry") {
                    model.refreshImageLocations(for: image.id, presentsError: true)
                }
                .disabled(!model.canManageImageLocations)
            }
            .accessibilityIdentifier("images.locations.unavailable")
        }
    }

    private func locationList(
        _ listing: PXECore.ImageLocationDisclosureListing
    ) -> some View {
        List {
            Section("Summary") {
                LabeledContent("Image", value: listing.canonicalDisplayName)
                LabeledContent("Storage", value: listing.storageMode.studioTitle)
                LabeledContent("Locations", value: "\(listing.locations.count)")
                LabeledContent(
                    "Available",
                    value: "\(listing.locations.filter { $0.availability == .available }.count)"
                )
            }

            if let failure = state.failure {
                Section("Last Refresh") {
                    StudioNotice(
                        title: "Showing last-known locations",
                        detail: failure.message,
                        symbol: "exclamationmark.arrow.trianglehead.2.clockwise.rotate.90",
                        tint: StudioPalette.amber
                    )
                    Button("Retry") {
                        model.refreshImageLocations(for: image.id, presentsError: true)
                    }
                    .disabled(isWorking || !model.canManageImageLocations)
                }
            }

            Section("Recorded Locations") {
                ForEach(listing.locations) { location in
                    locationRow(location, totalCount: listing.locations.count)
                }
            }

            Section("Add a Reference") {
                Button("Attach Referenced ISO…", systemImage: "link.badge.plus") {
                    isShowingReferencePicker = true
                }
                .disabled(isWorking || !model.canManageImageLocations)
                .help(model.imageLocationManagementHelp)
                .accessibilityIdentifier("images.locations.attach")

                Text(
                    "PXE Studio first verifies the selected file’s exact size and SHA-256. "
                    + "It stores a read-only reference without copying or deleting the file. "
                    + "PXE boot continues to use the managed primary copy."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            if listing.locations.contains(where: { $0.ownership == .legacyHybrid }) {
                Section("Legacy Locations") {
                    StudioNotice(
                        title: "Normalization required",
                        detail: "A legacy combined location stays read-only until managed and referenced ownership are separated safely.",
                        symbol: "exclamationmark.triangle.fill",
                        tint: StudioPalette.amber
                    )
                }
            }
        }
        .listStyle(.inset)
        .accessibilityIdentifier("images.locations.list")
    }

    private func locationRow(
        _ location: PXECore.ImageLocationDisclosure,
        totalCount: Int
    ) -> some View {
        HStack(alignment: .top, spacing: StudioSpacing.medium) {
            Image(systemName: ownershipSymbol(location.ownership))
                .font(.title3)
                .foregroundStyle(ownershipTint(location.ownership))
                .frame(width: 24)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                HStack(spacing: StudioSpacing.small) {
                    Text(locationTitle(location))
                        .font(.body.weight(.semibold))
                        .lineLimit(2)
                    if location.isPrimary {
                        Text("Primary")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(StudioPalette.cyan)
                            .accessibilityIdentifier("imageLocation.\(location.id.uuidString).primary")
                    }
                }
                Text(ownershipTitle(location.ownership))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Label(
                    availabilityTitle(location.availability),
                    systemImage: availabilitySymbol(location.availability)
                )
                .font(.caption)
                .foregroundStyle(availabilityTint(location.availability))
                .accessibilityIdentifier("imageLocation.\(location.id.uuidString).status")
                if let verifiedAt = location.verifiedAt {
                    Text("Verified \(verifiedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: StudioSpacing.small)

            if location.ownership != .legacyHybrid,
               (location.ownership == .referenced || (!location.isPrimary && location.hasManagedCopy)) {
                Menu("Location Actions", systemImage: "ellipsis.circle") {
                    if location.ownership == .referenced {
                        Button("Detach Reference…", systemImage: "link.badge.minus", role: .destructive) {
                            pendingDetachment = location
                        }
                        .accessibilityIdentifier("imageLocation.\(location.id.uuidString).detach")
                    }
                    if !location.isPrimary, location.hasManagedCopy {
                        Button("Use as Primary Managed Copy", systemImage: "checkmark.circle") {
                            model.setPrimaryImageLocation(location.id, for: image.id)
                        }
                        .disabled(
                            location.availability != .available
                                || !model.canSelectPrimaryImageLocation
                                || isWorking
                        )
                        .help(primarySelectionHelp(for: location))
                        .accessibilityIdentifier("imageLocation.\(location.id.uuidString).makePrimary")
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(isWorking || !model.canManageImageLocations)
                .accessibilityIdentifier("imageLocation.\(location.id.uuidString).actions")
            }
        }
        .padding(.vertical, StudioSpacing.xSmall)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("imageLocation.\(location.id.uuidString)")
        .accessibilityHint(locationAccessibilityHint(location, totalCount: totalCount))
    }

    private func handleReferenceSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else {
                pickerError = "No ISO was selected."
                return
            }
            model.attachReferencedImageLocation(from: url, to: image.id)
        case .failure(let error):
            let nsError = error as NSError
            guard nsError.code != NSUserCancelledError else { return }
            pickerError = error.localizedDescription
        }
    }

    private func detachPendingReference() {
        guard let pendingDetachment else { return }
        self.pendingDetachment = nil
        model.detachImageLocation(pendingDetachment.id, from: image.id)
    }

    private var detachmentMessage: String {
        guard let pendingDetachment, let listing else {
            return "The original ISO stays where it is and will not be deleted."
        }
        let remaining = max(0, listing.locations.count - 1)
        let locationName = locationTitle(pendingDetachment)
        return "PXE Studio will forget \(locationName) for “\(image.name)”. "
            + "The original ISO stays where it is and will not be deleted. "
            + "\(remaining) other \(remaining == 1 ? "location remains" : "locations remain") recorded."
    }

    private func locationTitle(_ location: PXECore.ImageLocationDisclosure) -> String {
        if let storedFilename = location.storedFilename { return storedFilename }
        if let hint = location.volumeIdentifierHint, !hint.isEmpty { return hint }
        return "Referenced ISO"
    }

    private func locationAccessibilityHint(
        _ location: PXECore.ImageLocationDisclosure,
        totalCount: Int
    ) -> String {
        var parts = [ownershipTitle(location.ownership), availabilityTitle(location.availability)]
        if location.isPrimary { parts.append("Primary managed copy") }
        if location.ownership == .referenced {
            parts.append("Detaching preserves the user-owned file; \(max(0, totalCount - 1)) other locations remain")
        }
        return parts.joined(separator: ". ")
    }

    private func primarySelectionHelp(
        for location: PXECore.ImageLocationDisclosure
    ) -> String {
        guard location.availability == .available else {
            return "Only an available, verified managed copy can become primary."
        }
        return model.primaryImageLocationHelp
    }

    private func ownershipTitle(_ ownership: PXECore.ImageLocationOwnership) -> String {
        switch ownership {
        case .managed: "PXE Studio-managed copy"
        case .referenced: "User-owned referenced ISO"
        case .legacyHybrid: "Legacy combined managed and referenced location"
        }
    }

    private func ownershipSymbol(_ ownership: PXECore.ImageLocationOwnership) -> String {
        switch ownership {
        case .managed: "internaldrive.fill"
        case .referenced: "externaldrive.fill.badge.checkmark"
        case .legacyHybrid: "externaldrive.fill.badge.exclamationmark"
        }
    }

    private func ownershipTint(_ ownership: PXECore.ImageLocationOwnership) -> Color {
        switch ownership {
        case .managed: StudioPalette.indigo
        case .referenced: StudioPalette.cyan
        case .legacyHybrid: StudioPalette.amber
        }
    }

    private func availabilityTitle(_ availability: PXECore.ImageLocationAvailability) -> String {
        switch availability {
        case .available: "Available"
        case .offline: "Volume offline"
        case .missing: "Missing"
        case .changed: "Changed — verify again"
        case .permissionBlocked: "Permission blocked"
        }
    }

    private func availabilitySymbol(_ availability: PXECore.ImageLocationAvailability) -> String {
        switch availability {
        case .available: "checkmark.circle.fill"
        case .offline: "externaldrive.badge.xmark"
        case .missing: "questionmark.folder.fill"
        case .changed: "exclamationmark.triangle.fill"
        case .permissionBlocked: "lock.fill"
        }
    }

    private func availabilityTint(_ availability: PXECore.ImageLocationAvailability) -> Color {
        switch availability {
        case .available: StudioPalette.mint
        case .offline, .changed: StudioPalette.amber
        case .missing, .permissionBlocked: StudioPalette.rose
        }
    }
}

extension PXECore.ImageStorageMode {
    var studioTitle: String {
        switch self {
        case .managed: "Managed"
        case .referenced: "Referenced"
        case .hybrid: "Hybrid"
        }
    }
}
