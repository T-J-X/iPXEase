import Foundation
import PXECore
import SwiftUI

/// Hosts the image-location manager inside the dedicated `image-locations`
/// window scene. The manager is intentionally not presented as a sheet: see
/// the comment in IPXeaseApp for the AppKit constraint-cycle failure mode.
struct StudioImageLocationsWindowContent: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        Group {
            if let image = model.imageLocationManagerImage {
                StudioImageLocationsSheet(image: image)
                    .environment(model)
            } else {
                ContentUnavailableView {
                    Label("Image Locations", systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text("Select an image in the library to manage its locations.")
                }
            }
        }
        .onChange(of: model.imageLocationManagerImageID) { _, newValue in
            if newValue == nil {
                dismissWindow(id: "image-locations")
            }
        }
    }
}

struct StudioImageLocationsSheet: View {
    @Environment(StudioAppModel.self) private var model
    let image: StudioBootImage

    private struct DetachmentReview: Sendable {
        let location: PXECore.ImageLocationDisclosure
        let listing: PXECore.ImageLocationDisclosureListing
    }

    @State private var isShowingReferencePicker = false
    @State private var pickerError: String?
    @State private var pendingDetachment: StudioDialogReview<DetachmentReview>?
    @State private var pendingPreparation: StudioDialogReview<StudioImagePreparationCandidate>?
    /// Snapshot-tick-stable copy of the preparation candidate. The live
    /// derivation reads the per-tick library snapshot; caching it here keeps
    /// the sheet body from re-deriving and re-laying out on every snapshot
    /// revision, which previously churned the window's constraint pass.
    @State private var preparationCandidate: StudioImagePreparationCandidate?

    private var state: StudioLoadableState<PXECore.ImageLocationDisclosureListing?> {
        model.imageLocationState(for: image.id)
    }

    private var listing: PXECore.ImageLocationDisclosureListing? {
        state.value
    }

    private var isLocationWorking: Bool {
        state.phase.isLoading || model.isImageLocationOperationRunning(image.id)
    }

    private var isPreparing: Bool {
        model.imagePreparationState(for: image.id) == .running
    }

    private var isWorking: Bool {
        isLocationWorking || isPreparing
    }

    private var managedCopyRemovalPresentation: StudioManagedCopyRemovalPresentation? {
        guard let preflight = model.managedCopyRemovalConfirmation,
              preflight.imageID == image.id,
              let consequence = preflight.managedCopyConsequence else { return nil }
        return StudioManagedCopyRemovalPresentation(
            preflight: preflight,
            consequence: consequence
        )
    }

    private var managedCopyRemovalPresentationBinding: Binding<StudioManagedCopyRemovalPresentation?> {
        Binding(
            get: { managedCopyRemovalPresentation },
            set: { [preflight = managedCopyRemovalPresentation?.preflight] presentation in
                if presentation == nil, let preflight {
                    model.cancelManagedCopyRemoval(preflight)
                }
            }
        )
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Image Locations")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", action: model.closeImageLocationManager)
                            .keyboardShortcut(.cancelAction)
                            .accessibilityIdentifier(StudioControlID.ImageLocations.close)
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button("Refresh", systemImage: "arrow.clockwise") {
                            model.refreshImageLocations(for: image.id, presentsError: true)
                        }
                        .studioControlAvailability(locationMutationAvailability(
                            enabledHelp: "Reload this image’s saved locations."
                        ))
                        .accessibilityIdentifier(StudioControlID.ImageLocations.refresh)
                    }
                }
        }
        .frame(minWidth: 520, idealWidth: 680, minHeight: 420, idealHeight: 540, maxHeight: 560)
        .fileImporter(
            isPresented: $isShowingReferencePicker,
            allowedContentTypes: [.pxeISOImage],
            allowsMultipleSelection: false,
            onCompletion: handleReferenceSelection
        )
        .sheet(item: managedCopyRemovalPresentationBinding) { presentation in
            StudioManagedCopyRemovalConfirmationSheet(
                preflight: presentation.preflight,
                consequence: presentation.consequence
            )
            .environment(model)
        }
        .confirmationDialog(
            "Detach this referenced ISO?",
            isPresented: StudioDialogReview.isPresented($pendingDetachment),
            titleVisibility: .visible,
            presenting: pendingDetachment?.presentation
        ) { review in
            Button("Detach Reference", role: .destructive) {
                review.finish($pendingDetachment) { model.detachImageLocation($0.location, from: $0.listing) }
            }
            .accessibilityIdentifier(StudioControlID.ImageLocations.detachConfirm)
            Button("Cancel", role: .cancel) { review.finish($pendingDetachment) }
                .accessibilityIdentifier(StudioControlID.ImageLocations.detachCancel)
        } message: { review in
            Text(detachmentMessage(for: review.value))
        }
        .confirmationDialog(
            "Prepare this image for PXE?",
            isPresented: StudioDialogReview.isPresented($pendingPreparation),
            titleVisibility: .visible,
            presenting: pendingPreparation?.presentation
        ) { review in
            Button("Prepare for PXE") {
                review.finish($pendingPreparation) { candidate in
                    // Let SwiftUI dismiss the dialog before swapping progress content.
                    Task { @MainActor in
                        await Task.yield()
                        guard pendingPreparation == nil else { return }
                        model.prepareReferencedImage(candidate)
                        preparationCandidate = model.imagePreparationCandidate(for: image.id)
                    }
                }
            }
            .accessibilityIdentifier(StudioControlID.ImageLocations.prepareStart)
            Button("Cancel", role: .cancel) { review.finish($pendingPreparation) }
                .accessibilityIdentifier(StudioControlID.ImageLocations.prepareCancel)
        } message: { review in
            Text(
                "IPXease will verify \(review.value.filename) in \(review.value.sourceName) and create temporary PXE files. The original ISO stays untouched. Check for Ready status and a published menu entry before booting a client."
            )
        }
        .alert(
            "Couldn’t choose that ISO",
            isPresented: Binding(
                get: { pickerError != nil },
                set: { if !$0 { pickerError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { pickerError = nil }
                .accessibilityIdentifier(StudioControlID.ImageLocations.pickerErrorOK)
        } message: {
            Text(pickerError ?? "The ISO selection could not be read.")
        }
        .onAppear {
            preparationCandidate = model.imagePreparationCandidate(for: image.id)
            if listing == nil, model.canManageImageLocations {
                model.refreshImageLocations(for: image.id)
            }
        }
        .onChange(of: state.phase) {
            // Re-derive the candidate after each explicit refresh settles so
            // availability changes are reflected exactly once per operation.
            preparationCandidate = model.imagePreparationCandidate(for: image.id)
        }
        .onChange(of: model.imagePreparationState(for: image.id)) {
            preparationCandidate = model.imagePreparationCandidate(for: image.id)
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
                .studioControlAvailability(locationMutationAvailability(
                    enabledHelp: "Retry loading authoritative image-location state."
                ))
                .accessibilityIdentifier(StudioControlID.ImageLocations.retry)
            }
            .accessibilityIdentifier("images.locations.unavailable")
        }
    }

    private func locationList(
        _ listing: PXECore.ImageLocationDisclosureListing
    ) -> some View {
        let managedLocations = listing.locations.filter(\.hasManagedCopy)
        let referencedLocations = listing.locations.filter(\.hasReferencedFile)
        return List {
            Section("Summary") {
                LabeledContent("Image", value: listing.canonicalDisplayName)
                LabeledContent("Storage", value: listing.storageMode.studioTitle)
                LabeledContent(
                    "Primary source",
                    value: listing.locations.first(where: \.isPrimary).map {
                        "\($0.studioTitle) · \($0.availability.studioTitle)"
                    } ?? "Unavailable"
                )
                LabeledContent(
                    "Managed copies",
                    value: "\(managedLocations.filter { $0.availability == .available }.count) available · "
                        + "\(managedLocations.count) recorded"
                )
                LabeledContent(
                    "Referenced files",
                    value: "\(referencedLocations.filter { $0.availability == .available }.count) available · "
                        + "\(referencedLocations.count) recorded"
                )
            }

            if isLocationWorking {
                Section {
                    HStack(spacing: StudioSpacing.small) {
                        ProgressView()
                            .controlSize(.small)
                        Text(
                            model.imageLocationOperationLabel(for: image.id)
                                ?? (state.phase.isLoading
                                    ? "Refreshing image locations…"
                                    : "Updating image locations…")
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("images.locations.mutationProgress")
                }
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
                    .studioControlAvailability(locationMutationAvailability(
                        enabledHelp: "Replace the last-known listing with a fresh authoritative location snapshot."
                    ))
                    .accessibilityIdentifier(StudioControlID.ImageLocations.retry)
                }
            }

            if preparationCandidate != nil
                || model.imagePreparationState(for: image.id) != .idle {
                Section("Prepare for PXE") {
                    imagePreparationContent(candidate: preparationCandidate)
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
                .studioControlAvailability(locationMutationAvailability(
                    enabledHelp: "Choose an ISO to verify and attach as a read-only user-owned reference."
                ))
                .accessibilityIdentifier(StudioControlID.ImageLocations.attach)

                Text(
                    "IPXease first verifies the selected file’s exact size and SHA-256. "
                    + "It stores a read-only reference without copying or deleting the file. "
                    + "A referenced-only primary remains Action Required and is not served until preparation completes. "
                    + "Preparation is available only while the exact linked ISO Folder observation remains verified and available."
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

    @ViewBuilder
    private func imagePreparationContent(
        candidate: StudioImagePreparationCandidate?
    ) -> some View {
        switch model.imagePreparationState(for: image.id) {
        case .idle:
            if let candidate {
                preparationPrompt(candidate)
            }
        case .running:
            // Stable single-layout composition: ViewThatFits re-proposes its
            // candidates during the window constraint pass, which destabilizes
            // the sheet while progress state ticks.
            HStack(alignment: .top, spacing: StudioSpacing.medium) {
                preparationProgress
                Spacer(minLength: StudioSpacing.medium)
                cancelPreparationButton
            }
            .accessibilityIdentifier("images.locations.prepare.progress")
        case .awaitingRefresh:
            StudioNotice(
                title: "Preparation completed",
                detail: "Boot readiness is still unconfirmed. Refresh the service status to check this image.",
                symbol: "clock.arrow.circlepath",
                tint: StudioPalette.amber,
                actionTitle: "Refresh Status",
                action: { model.reconcileServiceState() },
                actionAccessibilityIdentifier: "images.locations.prepare.refreshStatus"
            )
            .accessibilityIdentifier("images.locations.prepare.awaitingRefresh")
        case .ready:
            StudioNotice(
                title: "Image is Ready",
                detail: "The service reports this image as Ready. If the server is running, check Operations for pending publication retries before booting a client.",
                symbol: "checkmark.seal.fill",
                tint: StudioPalette.mint
            )
            .accessibilityIdentifier("images.locations.prepare.ready")
        case .blocked(let detail):
            preparationResultNotice(
                title: "Image needs attention",
                detail: detail,
                symbol: "exclamationmark.triangle.fill",
                tint: StudioPalette.amber,
                candidate: candidate
            )
            .accessibilityIdentifier("images.locations.prepare.blocked")
        case .cancelled:
            preparationResultNotice(
                title: "Preparation cancelled",
                detail: "IPXease stopped waiting for the image check. Refresh status and image locations before retrying.",
                symbol: "stop.circle",
                tint: StudioPalette.amber,
                candidate: candidate
            )
            .accessibilityIdentifier("images.locations.prepare.cancelled")
        case .failed(let detail):
            preparationResultNotice(
                title: "Preparation failed",
                detail: detail,
                symbol: "xmark.octagon.fill",
                tint: StudioPalette.rose,
                candidate: candidate
            )
            .accessibilityIdentifier("images.locations.prepare.failed")
            Text("For storage limits or disposable-cache cleanup, open Settings → Storage, then refresh before retrying.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("images.locations.prepare.storageHelp")
        }
    }

    private func preparationPrompt(
        _ candidate: StudioImagePreparationCandidate
    ) -> some View {
        // Stable single-layout composition (see imagePreparationContent).
        HStack(alignment: .top, spacing: StudioSpacing.medium) {
            preparationPromptText(candidate)
            Spacer(minLength: StudioSpacing.medium)
            prepareButton(candidate)
        }
        .accessibilityIdentifier("images.locations.prepare.prompt")
    }

    private func preparationPromptText(
        _ candidate: StudioImagePreparationCandidate
    ) -> some View {
        VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
            Text("Verify the ISO in place")
                .font(.body.weight(.semibold))
            Text(
                "IPXease checks \(candidate.filename) where it is and creates temporary PXE files. The original ISO stays untouched."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var preparationAvailability: StudioControlAvailability {
        let help = model.imagePreparationHelp(candidateIsAvailable: true)
        return StudioControlAvailability(
            isEnabled: model.canStartReferencedImagePreparation,
            enabledHelp: help,
            disabledReason: help
        )
    }

    private func prepareButton(
        _ candidate: StudioImagePreparationCandidate
    ) -> some View {
        Button("Prepare for PXE", systemImage: "shippingbox.and.arrow.backward") {
            pendingPreparation = .init(candidate)
        }
        .buttonStyle(.borderedProminent)
        .studioControlAvailability(preparationAvailability)
        .accessibilityIdentifier(StudioControlID.ImageLocations.prepareStart)
    }

    private var preparationProgress: some View {
        HStack(alignment: .top, spacing: StudioSpacing.small) {
            ProgressView()
                .controlSize(.small)
            VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                Text(model.imagePreparationOperationLabel(for: image.id) ?? "Verifying the referenced source…")
                    .font(.callout.weight(.medium))
                Text("Verifying and preparing disposable PXE artifacts can take several minutes. The original ISO is not modified.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var cancelPreparationButton: some View {
        Button("Cancel", role: .cancel) {
            model.cancelImagePreparation(for: image.id)
        }
        .accessibilityIdentifier(StudioControlID.ImageLocations.prepareCancel)
    }

    private func preparationResultNotice(
        title: String,
        detail: String,
        symbol: String,
        tint: Color,
        candidate: StudioImagePreparationCandidate?
    ) -> some View {
        StudioNotice(
            title: title,
            detail: detail,
            symbol: symbol,
            tint: tint,
            actionTitle: candidate == nil ? nil : "Retry…",
            action: candidate.map { candidate in
                { pendingPreparation = .init(candidate) }
            },
            actionAccessibilityIdentifier: StudioControlID.ImageLocations.prepareRetry,
            actionAvailability: preparationAvailability
        )
    }

    private func locationRow(
        _ location: PXECore.ImageLocationDisclosure,
        totalCount: Int
    ) -> some View {
        Group {
            if hasLocationActions(location) {
                // Stable single-layout composition (see imagePreparationContent).
                HStack(alignment: .top, spacing: StudioSpacing.medium) {
                    locationIdentity(location)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    locationActions(location)
                }
            } else {
                locationIdentity(location)
            }
        }
        .padding(.vertical, StudioSpacing.xSmall)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("imageLocation.\(location.id.uuidString)")
        .accessibilityHint(locationAccessibilityHint(location, totalCount: totalCount))
    }

    private func locationIdentity(_ location: PXECore.ImageLocationDisclosure) -> some View {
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
                        Text(location.hasManagedCopy ? "Primary managed copy" : "Primary reference")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(StudioPalette.cyan)
                            .accessibilityIdentifier("imageLocation.\(location.id.uuidString).primary")
                    }
                }
                Text(ownershipTitle(location.ownership))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Label(
                    StudioImageLocationStatusPresentation.title(for: location),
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
        }
    }

    private func hasLocationActions(_ location: PXECore.ImageLocationDisclosure) -> Bool {
        (location.ownership == .referenced && !location.isPrimary)
            || (!location.isPrimary && location.hasManagedCopy && location.ownership != .legacyHybrid)
    }

    private func locationActions(_ location: PXECore.ImageLocationDisclosure) -> some View {
        Menu("Location Actions", systemImage: "ellipsis.circle") {
            if location.ownership == .referenced, !location.isPrimary {
                Button("Detach Reference…", systemImage: "link.badge.minus", role: .destructive) {
                    guard let listing, listing.locations.contains(location) else { return }
                    pendingDetachment = .init(DetachmentReview(location: location, listing: listing))
                }
                .accessibilityIdentifier(StudioControlID.ImageLocations.location("detach", id: location.id))
            }
            if !location.isPrimary, location.hasManagedCopy {
                Button("Use as Primary Managed Copy", systemImage: "checkmark.circle") {
                    model.setPrimaryImageLocation(location.id, for: image.id)
                }
                .studioControlAvailability(primarySelectionAvailability(for: location))
                .accessibilityIdentifier(StudioControlID.ImageLocations.location("makePrimary", id: location.id))
            }
            if model.canDeleteManagedCopy(location) {
                Divider()
                Button("Delete Managed Copy…", systemImage: "trash", role: .destructive) {
                    model.prepareManagedCopyRemoval(location.id, from: image.id)
                }
                .accessibilityIdentifier(StudioControlID.ImageLocations.location("deleteManagedCopy", id: location.id))
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .studioControlAvailability(locationMutationAvailability(
            enabledHelp: "Manage this recorded image location."
        ))
        .accessibilityIdentifier(StudioControlID.ImageLocations.location("actions", id: location.id))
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

    private func detachmentMessage(for pendingDetachment: DetachmentReview) -> String {
        let listing = pendingDetachment.listing
        let remainingLocations = listing.locations.filter { $0.id != pendingDetachment.location.id }
        let managedCopies = remainingLocations.filter(\.hasManagedCopy).count
        let availableManagedCopies = remainingLocations.filter {
            $0.hasManagedCopy && $0.availability == .available
        }.count
        let referencedFiles = remainingLocations.filter(\.hasReferencedFile).count
        let locationName = locationTitle(pendingDetachment.location)
        let primaryDetail = remainingLocations.first(where: \.isPrimary).map {
            " PXE boot continues to use \($0.studioTitle) (\($0.availability.studioTitle))."
        } ?? ""
        return "IPXease will forget \(locationName) for “\(listing.canonicalDisplayName)”. "
            + "The original ISO stays where it is and will not be deleted. "
            + "\(remainingLocations.count) \(remainingLocations.count == 1 ? "location remains" : "locations remain") recorded: "
            + "\(managedCopies) managed \(managedCopies == 1 ? "copy" : "copies") "
            + "(\(availableManagedCopies) available) and "
            + "\(referencedFiles) referenced \(referencedFiles == 1 ? "file" : "files")."
            + primaryDetail
    }

    private func locationTitle(_ location: PXECore.ImageLocationDisclosure) -> String {
        location.studioTitle
    }

    private func locationAccessibilityHint(
        _ location: PXECore.ImageLocationDisclosure,
        totalCount: Int
    ) -> String {
        var parts = [
            ownershipTitle(location.ownership),
            StudioImageLocationStatusPresentation.title(for: location),
        ]
        if location.isPrimary {
            parts.append(location.hasManagedCopy ? "Primary managed copy" : "Primary referenced source")
        }
        if location.ownership == .referenced, !location.isPrimary {
            parts.append("Detaching preserves the user-owned file; \(max(0, totalCount - 1)) other locations remain")
        }
        return parts.joined(separator: ". ")
    }

    private func primarySelectionAvailability(
        for location: PXECore.ImageLocationDisclosure
    ) -> StudioControlAvailability {
        guard location.availability == .available else {
            return .disabled("Only an available, verified managed copy can become primary.")
        }
        if isWorking {
            return .disabled("Wait for the current image-location or preparation operation to finish.")
        }
        return StudioControlAvailability(
            isEnabled: model.canSelectPrimaryImageLocation,
            enabledHelp: model.primaryImageLocationHelp,
            disabledReason: model.primaryImageLocationHelp
        )
    }

    private func locationMutationAvailability(
        enabledHelp: String
    ) -> StudioControlAvailability {
        if isPreparing {
            return .disabled("Wait for the current referenced-image preparation to finish.")
        }
        if state.phase.isLoading {
            return .disabled("Wait for the authoritative image-location refresh to finish.")
        }
        if model.isImageLocationOperationRunning(image.id) {
            return .disabled(model.imageLocationOperationLabel(for: image.id)
                ?? "Wait for the current image-location operation to finish.")
        }
        guard model.canManageImageLocations else {
            return .disabled(model.imageLocationManagementHelp)
        }
        return .enabled(enabledHelp)
    }

    private func ownershipTitle(_ ownership: PXECore.ImageLocationOwnership) -> String {
        ownership.studioTitle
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

private struct StudioManagedCopyRemovalPresentation: Identifiable {
    let preflight: StudioImageRemovalPreflight
    let consequence: PXECore.ManagedCopyRemovalConsequence

    var id: UUID {
        preflight.confirmationToken ?? consequence.affectedLocation.id
    }
}

private struct StudioManagedCopyRemovalConfirmationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(StudioAppModel.self) private var model
    @AccessibilityFocusState private var isNoticeFocused: Bool

    let preflight: StudioImageRemovalPreflight
    let consequence: PXECore.ManagedCopyRemovalConsequence

    private var isWorking: Bool {
        model.isImageLocationOperationRunning(preflight.imageID)
    }

    private var affectedFilename: String {
        consequence.affectedLocation.storedFilename ?? consequence.affectedLocation.studioTitle
    }

    private var retainedBootCopy: PXECore.ImageLocationDisclosure? {
        consequence.remainingLocations.first(where: \.isPrimary)
    }

    private var reclaimedSize: String {
        ByteCountFormatter.string(
            fromByteCount: consequence.reclaimedByteCount,
            countStyle: .file
        )
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            NavigationStack {
                List {
                    Section("Review") {
                        StudioNotice(
                            title: "Only this managed ISO file will be deleted",
                            detail: "User-owned referenced originals are untouched. The deleted copy remains recorded as Missing.",
                            symbol: "trash.circle.fill",
                            tint: StudioPalette.rose
                        )
                        .accessibilityFocused($isNoticeFocused)

                        LabeledContent("Image", value: consequence.canonicalDisplayName)
                            .accessibilityIdentifier("images.locations.managedCopyRemoval.canonicalImage")
                        LabeledContent("Managed ISO file", value: affectedFilename)
                            .accessibilityIdentifier("images.locations.managedCopyRemoval.affectedFilename")
                        LabeledContent("Space reclaimed", value: reclaimedSize)
                            .accessibilityIdentifier("images.locations.managedCopyRemoval.reclaimedBytes")

                        if let expiresAt = preflight.expiresAt {
                            LabeledContent(
                                "Confirmation valid until",
                                value: expiresAt.formatted(date: .omitted, time: .standard)
                            )
                            .accessibilityIdentifier("images.locations.managedCopyRemoval.expiresAt")
                        }

                        if let retainedBootCopy {
                            LabeledContent(
                                "Boot copy retained",
                                value: retainedBootCopy.studioTitle
                                    + " · \(retainedBootCopy.ownership.studioTitle)"
                                    + " · \(StudioImageLocationStatusPresentation.title(for: retainedBootCopy))"
                            )
                            .accessibilityIdentifier("images.locations.managedCopyRemoval.bootCopy")
                        }
                    }

                    Section("Confirm deletion") {
                        if !preflight.canExecute(at: context.date) {
                            StudioNotice(
                                title: "Confirmation expired",
                                detail: "Return to Image Locations and choose Delete Managed Copy again.",
                                symbol: "clock.badge.exclamationmark",
                                tint: StudioPalette.amber
                            )
                            .accessibilityIdentifier("images.locations.managedCopyRemoval.expired")
                        }

                        HStack(spacing: StudioSpacing.medium) {
                            Button(
                                preflight.canExecute(at: context.date) ? "Cancel" : "Review Locations",
                                role: .cancel,
                                action: cancel
                            )
                            .keyboardShortcut(.cancelAction)
                            .studioControlAvailability(isWorking
                                ? .disabled("Wait for managed-copy deletion to finish.")
                                : .enabled("Cancel deletion and return to Image Locations."))
                            .accessibilityIdentifier(StudioControlID.ImageLocations.managedRemovalCancel)

                            Spacer(minLength: StudioSpacing.medium)

                            if isWorking {
                                ProgressView("Deleting managed copy…")
                                    .controlSize(.small)
                            }

                            Button(
                                "Delete Managed Copy",
                                role: .destructive,
                                action: { model.executeManagedCopyRemoval(preflight) }
                            )
                            .buttonStyle(.borderedProminent)
                            .studioControlAvailability(removalAvailability(at: context.date))
                            .accessibilityIdentifier(StudioControlID.ImageLocations.managedRemovalExecute)
                        }
                    }

                    Section("Remaining locations (\(consequence.remainingLocations.count))") {
                        ForEach(consequence.remainingLocations) { location in
                            StudioManagedCopyRemovalLocationRow(location: location)
                        }
                    }
                }
                .listStyle(.inset)
                .navigationTitle("Delete Managed Copy")
            }
        }
        .frame(minWidth: 560, idealWidth: 720, minHeight: 420, idealHeight: 540, maxHeight: 560)
        .interactiveDismissDisabled(isWorking)
        .onAppear {
            isNoticeFocused = true
        }
        .accessibilityIdentifier("images.locations.managedCopyRemoval.confirmation")
    }

    private func cancel() {
        guard !isWorking, model.managedCopyRemovalConfirmation == preflight else { return }
        model.cancelManagedCopyRemoval(preflight)
        dismiss()
    }

    private func removalAvailability(at date: Date) -> StudioControlAvailability {
        if isWorking {
            return .disabled("Managed-copy deletion is already in progress.")
        }
        guard preflight.canExecute(at: date) else {
            return .disabled("This confirmation expired. Return to Image Locations and request a new removal preflight.")
        }
        return .enabled("Delete only this IPXease-managed ISO copy and preserve every user-owned referenced original.")
    }
}

private struct StudioManagedCopyRemovalLocationRow: View {
    let location: PXECore.ImageLocationDisclosure

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
            HStack(spacing: StudioSpacing.small) {
                Text(location.studioTitle)
                    .font(.callout.weight(.medium))
                    .lineLimit(2)
                if location.isPrimary {
                    Text("Primary")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(StudioPalette.cyan)
                }
            }
            Text(
                "\(location.ownership.studioTitle) · "
                    + StudioImageLocationStatusPresentation.title(for: location)
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(
            "imageLocation.managedCopyRemoval.remaining.\(location.id.uuidString)"
        )
    }
}

enum StudioImageLocationStatusPresentation {
    static func title(
        for location: PXECore.ImageLocationDisclosure
    ) -> String {
        if location.ownership == .referenced, location.isPrimary,
           location.availability == .available {
            return "Available — preparation required"
        }
        return switch (location.ownership, location.availability) {
        case (.referenced, .changed):
            "Changed — detach and reattach"
        case (.referenced, .permissionBlocked):
            "Permission needed — detach and reattach"
        case (.managed, .changed):
            "Changed — restore or reimport"
        case (.managed, .permissionBlocked):
            "Managed copy access blocked"
        default:
            location.availability.studioTitle
        }
    }
}

private extension PXECore.ImageLocationDisclosure {
    var studioTitle: String {
        if let storedFilename { return storedFilename }
        if let volumeIdentifierHint, !volumeIdentifierHint.isEmpty { return volumeIdentifierHint }
        return "Referenced ISO"
    }
}

private extension PXECore.ImageLocationOwnership {
    var studioTitle: String {
        switch self {
        case .managed: "IPXease-managed copy"
        case .referenced: "User-owned referenced ISO"
        case .legacyHybrid: "Legacy combined managed and referenced location"
        }
    }
}

private extension PXECore.ImageLocationAvailability {
    var studioTitle: String {
        switch self {
        case .available: "Available"
        case .offline: "Volume offline"
        case .missing: "Missing"
        case .changed: "Changed since verification"
        case .permissionBlocked: "Access denied"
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
