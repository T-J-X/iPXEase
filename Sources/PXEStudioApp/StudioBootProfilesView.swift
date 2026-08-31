import PXECore
import SwiftUI

struct StudioBootProfilesView: View {
    @Environment(StudioAppModel.self) private var model
    @State private var editorContext: StudioProfileEditorContext?
    @State private var profilePendingDeletion: StudioBootProfile?
    @State private var hoveredProfileID: UUID?

    var body: some View {
        @Bindable var model = model
        let menuProjection = StudioBootMenuPresentation.projection(
            profiles: model.snapshot.profiles,
            images: model.snapshot.images
        )

        return ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.xLarge) {
                StudioPageHeader(
                    title: "Profiles",
                    subtitle: "Create install profiles and review the generated client menu.",
                    symbol: StudioDestination.profiles.symbol,
                    accessibilityIdentifier: "screen.profiles"
                )

                if model.snapshot.connectionState != .available,
                   !model.snapshot.profiles.isEmpty {
                    StudioNotice(
                        title: "Profiles loaded · verification catching up",
                        detail: "PXEase displayed the last local catalog immediately. Enabled state and profile settings are visible now; publication and service authority remain pending until the helper refresh completes.",
                        symbol: "arrow.trianglehead.2.clockwise.rotate.90",
                        tint: StudioPalette.cyan
                    )
                }

                if let selectedAuthenticatedSMBProfile {
                    StudioWindowsSMBProfileTokenCard(
                        profileID: selectedAuthenticatedSMBProfile.id
                    )
                    .accessibilityIdentifier("profiles.smbToken.selectedProfile")
                }

                if !model.canEditProfiles {
                    StudioNotice(
                        title: "Profiles are read-only",
                        detail: "This service connection does not expose profile mutations. Connect to the current privileged helper to edit persistent profiles.",
                        symbol: "lock.fill",
                        tint: StudioPalette.indigo
                    )
                }

                if model.snapshot.profiles.isEmpty {
                    GroupBox {
                        VStack(spacing: StudioSpacing.medium) {
                            ContentUnavailableView(
                                "No boot profiles",
                                systemImage: "list.bullet.rectangle",
                                description: Text(
                                    profileCreationImages.isEmpty
                                        ? "Import media before creating a profile. Draft creation and daemon publication remain separate operations."
                                        : "Create a profile and choose Manual or Automated explicitly in the editor."
                                )
                            )
                            if profileCreationImages.isEmpty {
                                Button("Import ISO", systemImage: "plus") {
                                    model.navigate(to: .images)
                                    model.presentImporter()
                                }
                                .buttonStyle(.borderedProminent)
                                .studioControlAvailability(model.importImageControlAvailability)
                                .accessibilityIdentifier(StudioControlID.Profiles.importImage)
                            } else {
                                Button("Create Profile", systemImage: "plus") {
                                    if let profile = newProfile() {
                                        editorContext = StudioProfileEditorContext(profile: profile)
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .studioControlAvailability(profileCreationAvailability)
                                .accessibilityIdentifier(StudioControlID.Profiles.create)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, StudioSpacing.large)
                    }
                    .accessibilityIdentifier("profiles.emptyState")
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: StudioSpacing.large) {
                            profileList(selection: $model.selectedProfileID, projection: menuProjection)
                                .frame(minWidth: 420, maxWidth: .infinity, minHeight: 360)
                            bootMenuPreview(menuProjection)
                                .frame(width: 310)
                        }

                        VStack(alignment: .leading, spacing: StudioSpacing.large) {
                            profileList(selection: $model.selectedProfileID, projection: menuProjection)
                                .frame(minHeight: 330)
                            bootMenuPreview(menuProjection)
                        }
                    }
                }
            }
            .studioContentWidth()
            .padding(StudioSpacing.xLarge)
        }
        .sheet(item: $editorContext) { context in
            StudioProfileEditor(
                profile: context.profile,
                images: model.snapshot.images.filter {
                    $0.readiness == .ready || $0.id == context.profile.imageID
                }
            ) { profile, completion in
                model.saveProfile(profile, completion: completion)
            }
        }
        .confirmationDialog(
            "Delete this boot profile?",
            isPresented: Binding(
                get: { profilePendingDeletion != nil },
                set: { if !$0 { profilePendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Profile", role: .destructive) {
                if let profilePendingDeletion {
                    model.deleteProfile(profilePendingDeletion)
                }
                profilePendingDeletion = nil
            }
            .accessibilityIdentifier(StudioControlID.Profiles.confirmDelete)
            Button("Cancel", role: .cancel) { profilePendingDeletion = nil }
                .accessibilityIdentifier(StudioControlID.Profiles.cancelDelete)
        } message: {
            Text("The profile leaves the client menu immediately. Imported media is retained.")
        }
    }

    private func profileList(
        selection: Binding<UUID?>,
        projection: StudioBootMenuProjection
    ) -> some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            HStack {
                Text("Client menu order").font(StudioTypography.sectionTitle)
                Spacer()
                Text("\(projection.entries.count) eligible · \(enabledProfileCount) enabled")
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
            }

            ScrollView {
                LazyVStack(spacing: 2) {
                ForEach(model.snapshot.profiles) { profile in
                        profileRow(
                            profile,
                            selection: selection,
                            projection: projection
                        )
                        .contextMenu { profileCommands(profile, projection: projection) }
                        .help(profileReorderAvailability.help)
                        .accessibilityHint(profileReorderAvailability.help)
                }
                }
                .padding(StudioSpacing.xSmall)
            }
            .background(
                StudioPalette.groupedSurface,
                in: RoundedRectangle(cornerRadius: StudioRadius.group, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: StudioRadius.group, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            }
            .accessibilityIdentifier(StudioControlID.Profiles.list)

            HStack {
                Button("Create Profile", systemImage: "plus") {
                    if let profile = newProfile() {
                        editorContext = StudioProfileEditorContext(profile: profile)
                    }
                }
                .studioControlAvailability(profileCreationAvailability)
                .accessibilityIdentifier(StudioControlID.Profiles.create)

            }
        }
    }

    private func profileRow(
        _ profile: StudioBootProfile,
        selection: Binding<UUID?>,
        projection: StudioBootMenuProjection
    ) -> some View {
        let isSelected = selection.wrappedValue == profile.id
        let visualState: StudioSidebarRowVisualState = isSelected
            ? .selected
            : hoveredProfileID == profile.id ? .hovered : .inactive

        return HStack(spacing: StudioSpacing.small) {
            Button {
                selection.wrappedValue = profile.id
            } label: {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: StudioSpacing.medium) {
                        profileIcon(profile)
                        profileDetails(profile, projection: projection)
                        Spacer(minLength: StudioSpacing.small)
                        profileStatus(profile, projection: projection)
                    }

                    HStack(alignment: .top, spacing: StudioSpacing.medium) {
                        profileIcon(profile)
                        VStack(alignment: .leading, spacing: StudioSpacing.small) {
                            profileDetails(profile, projection: projection)
                            profileStatus(profile, projection: projection)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(profile.name)
            .accessibilityValue(isSelected ? "Selected" : "Not selected")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityIdentifier(
                StudioControlID.Profiles.control("select", id: profile.id)
            )

            profileControls(profile, projection: projection)
        }
        .padding(.horizontal, StudioSpacing.medium)
        .padding(.vertical, StudioSpacing.small)
        .background { StudioContentRowBackground(state: visualState) }
        .contentShape(RoundedRectangle(cornerRadius: StudioRadius.group, style: .continuous))
        .onHover { isHovering in
            hoveredProfileID = isHovering ? profile.id : nil
        }
        .foregroundStyle(.primary)
        .zIndex(isSelected ? 1 : 0)
        .accessibilityElement(children: .contain)
    }

    private func profileIcon(_ profile: StudioBootProfile) -> some View {
        Image(systemName: profile.imageID == nil ? "internaldrive.fill" : "rectangle.stack.fill")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(profile.isEnabled ? StudioPalette.cyan : Color.secondary)
            .frame(width: 32, height: 32)
            .background(
                (profile.isEnabled ? StudioPalette.cyan : Color.secondary).opacity(0.1),
                in: RoundedRectangle(cornerRadius: StudioRadius.control)
            )
            .accessibilityHidden(true)
    }

    private func profileDetails(
        _ profile: StudioBootProfile,
        projection: StudioBootMenuProjection
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: StudioSpacing.small) {
                Text(profile.name).font(StudioTypography.groupTitle)
                if projection.effectiveDefaultProfileID == profile.id {
                    Label("Next menu default", systemImage: "checkmark.circle.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(StudioPalette.mint)
                } else if profile.isDefault {
                    Label("Configured default", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(StudioPalette.amber)
                        .help("This configured default is waiting for current client-menu validation.")
                }
            }
            Text(profile.subtitle)
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let reason = projection.unavailableReason(for: profile.id) {
                Label("Qualification pending", systemImage: "checkmark.circle.badge.questionmark")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(StudioPalette.amber)
                    .help(reason)
                    .lineLimit(1)
            }
            Text("\(profile.installMode == .manual ? "Manual" : "Automated") · \(profile.firmwareDisplay) · \(profile.timeoutSeconds)s")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)
            if let target = profile.customization?.hardwareTarget {
                Label(target.title, systemImage: "cpu")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func profileStatus(
        _ profile: StudioBootProfile,
        projection: StudioBootMenuProjection
    ) -> some View {
        let validation = profileValidation(profile, projection: projection)
        return StudioStatusPill(
            text: validation.title,
            symbol: validation.symbol,
            color: validation.color
        )
    }

    private func profileControls(
        _ profile: StudioBootProfile,
        projection: StudioBootMenuProjection
    ) -> some View {
        let publicationFailure = projection.unavailableReason(for: profile.id)
        let enablingFailure = profile.isEnabled ? nil : publicationFailure
        return HStack(spacing: StudioSpacing.small) {
            Toggle(
                "",
                isOn: Binding(
                    get: { profile.isEnabled },
                    set: { model.setProfileEnabled(profile.id, enabled: $0) }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .tint(StudioPalette.activeBlue)
            .controlSize(.small)
            .studioControlAvailability(
                profileOperationAvailability(
                    profile,
                    additionalFailure: enablingFailure,
                    enabledHelp: profile.isEnabled ? "Disable this client-menu entry." : "Enable this client-menu entry."
                )
            )
            .accessibilityLabel("Enable \(profile.name)")
            .accessibilityIdentifier(StudioControlID.Profiles.control("enabled", id: profile.id))

            Menu { profileCommands(profile, projection: projection) } label: {
                Label("Profile actions", systemImage: "ellipsis.circle")
                    .labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton)
            .frame(width: 32)
            .accessibilityLabel("More actions for \(profile.name)")
            .help("Profile actions")
            .accessibilityIdentifier(StudioControlID.Profiles.control("menu", id: profile.id))
        }
    }

    @ViewBuilder
    private func profileCommands(
        _ profile: StudioBootProfile,
        projection: StudioBootMenuProjection
    ) -> some View {
        let publicationFailure = projection.unavailableReason(for: profile.id)
        let enablingFailure = profile.isEnabled ? nil : publicationFailure
        if !profile.isDefault {
            Button("Make Default", systemImage: "checkmark.circle") {
                model.makeDefaultProfile(profile.id)
            }
            .studioControlAvailability(
                profileOperationAvailability(
                    profile,
                    additionalFailure: publicationFailure,
                    enabledHelp: "Use this eligible entry as the default in the next published client menu."
                )
            )
            .accessibilityIdentifier(StudioControlID.Profiles.control("makeDefault", id: profile.id))
        }
        if isAuthenticatedWindowsSMBProfile(profile) {
            Button("Regenerate SMB Install Token", systemImage: "key.horizontal.fill") {
                model.regenerateWindowsSMBToken(for: profile.id)
            }
            .studioControlAvailability(
                profileOperationAvailability(
                    profile,
                    enabledHelp: "Replace the protected SMB install token for this profile."
                )
            )
            .accessibilityIdentifier(StudioControlID.Profiles.control("regenerateSMBToken", id: profile.id))
            Divider()
        }
        Button(profile.isEnabled ? "Disable" : "Enable", systemImage: profile.isEnabled ? "eye.slash" : "eye") {
            model.setProfileEnabled(profile.id, enabled: !profile.isEnabled)
        }
        .studioControlAvailability(
            profileOperationAvailability(
                profile,
                additionalFailure: enablingFailure,
                enabledHelp: profile.isEnabled ? "Disable this client-menu entry." : "Enable this client-menu entry."
            )
        )
        .accessibilityIdentifier(StudioControlID.Profiles.control("toggle", id: profile.id))
        Divider()
        Button("Move Earlier", systemImage: "arrow.up") {
            model.moveProfile(profile.id, direction: -1)
        }
        .studioControlAvailability(profileMoveAvailability(profile, direction: -1))
        .accessibilityIdentifier(StudioControlID.Profiles.control("moveEarlier", id: profile.id))
        Button("Move Later", systemImage: "arrow.down") {
            model.moveProfile(profile.id, direction: 1)
        }
        .studioControlAvailability(profileMoveAvailability(profile, direction: 1))
        .accessibilityIdentifier(StudioControlID.Profiles.control("moveLater", id: profile.id))
        Divider()
        Button("Edit…", systemImage: "pencil") {
            if let core = coreProfile(profile) {
                editorContext = StudioProfileEditorContext(profile: core)
            }
        }
        .studioControlAvailability(profileContentOperationAvailability(profile, operation: "edit"))
        .accessibilityIdentifier(StudioControlID.Profiles.control("edit", id: profile.id))
        Button("Duplicate…", systemImage: "plus.square.on.square") {
            if var copy = coreProfile(profile) {
                copy.id = UUID()
                copy.name = "Copy of \(copy.name)"
                copy.isDefault = false
                copy.sortOrder = model.snapshot.profiles.count
                copy.revision = 1
                copy.createdAt = Date()
                copy.updatedAt = copy.createdAt
                editorContext = StudioProfileEditorContext(profile: copy)
            }
        }
        .studioControlAvailability(profileContentOperationAvailability(profile, operation: "duplicate"))
        .accessibilityIdentifier(StudioControlID.Profiles.control("duplicate", id: profile.id))
        Divider()
        Button("Delete…", systemImage: "trash", role: .destructive) {
            profilePendingDeletion = profile
        }
        .studioControlAvailability(profileContentOperationAvailability(profile, operation: "delete"))
        .accessibilityIdentifier(StudioControlID.Profiles.control("delete", id: profile.id))
    }

    private func bootMenuPreview(_ projection: StudioBootMenuProjection) -> some View {
        VStack(alignment: .leading, spacing: StudioSpacing.large) {
            activeClientMenuCard
            if let catalogue = StudioBootCatalogueStatusSource.resolve(
                model.snapshot.activeBootMenu
            ) {
                StudioBootCatalogueStatusView(catalogue: catalogue)
            }
            nextEligiblePlanCard(projection)
        }
    }

    private var activeClientMenuCard: some View {
        let presentation = StudioActiveBootMenuPresentation.resolve(model.snapshot.activeBootMenu)
        return GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(presentation.title)
                            .font(StudioTypography.groupTitle)
                            .accessibilityIdentifier("profiles.activeClientMenu.title")
                        Text("Immutable daemon publication")
                            .font(StudioTypography.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: presentation.state == .active ? "antenna.radiowaves.left.and.right" : "questionmark.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }

                Text(presentation.detail)
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if presentation.entries.isEmpty {
                    Text(presentation.state == .none ? "No entries are currently advertised." : "No immutable entries are available to display.")
                        .font(StudioTypography.body.monospaced().weight(.medium))
                        .foregroundStyle(.primary)
                        .padding(.vertical, StudioSpacing.small)
                } else {
                    VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                        ForEach(presentation.entries, id: \.id) { entry in
                            let isDefault = entry.id == presentation.defaultEntryID
                            HStack(spacing: StudioSpacing.small) {
                                Image(systemName: isDefault ? "chevron.right" : "circle.fill")
                                    .font(.system(size: isDefault ? 10 : 4, weight: .bold))
                                Text(entry.title)
                                    .font(.system(size: 11, weight: isDefault ? .bold : .regular, design: .monospaced))
                                Spacer()
                                Text(entry.allowedFirmware.map(\.rawValue).joined(separator: ", "))
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                            .foregroundStyle(isDefault ? StudioPalette.mint : .primary)
                            .padding(.vertical, StudioSpacing.xSmall)
                        }
                    }
                }

                if presentation.desiredMatchesActive == false {
                    Label(
                        "Desired settings differ from this on-wire generation. Publish again before treating the menu as current.",
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(StudioTypography.caption)
                    .foregroundStyle(StudioPalette.amber)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .background(
            StudioPalette.groupedSurface,
            in: RoundedRectangle(cornerRadius: StudioRadius.group, style: .continuous)
        )
        .accessibilityIdentifier("profiles.activeClientMenu")
        .accessibilityElement(children: .contain)
    }

    private func nextEligiblePlanCard(_ projection: StudioBootMenuProjection) -> some View {
        let timeout = projection.entries.first(where: \.isDefault)?.profile.timeoutSeconds ?? 8
        return GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Network boot entries").font(StudioTypography.groupTitle)
                        Text("Desired catalog · not active until publication")
                            .font(StudioTypography.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "display").foregroundStyle(.secondary).accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                    ForEach(PXECore.FirmwareMode.allCases, id: \.self) { mode in
                        let entries = projection.entries(for: mode)
                        VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                            Text(mode == .legacyBIOS ? "LEGACY BIOS" : "UEFI X86-64")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            if entries.isEmpty {
                                Label("No compatible entry · local boot fallback", systemImage: "arrow.uturn.backward.circle")
                                    .font(StudioTypography.caption)
                                    .foregroundStyle(StudioPalette.amber)
                            } else {
                                ForEach(entries) { entry in
                                    HStack(spacing: StudioSpacing.small) {
                                        Image(systemName: entry.isDefault ? "chevron.right" : "circle.fill")
                                            .font(.system(size: entry.isDefault ? 10 : 4, weight: .bold))
                                        Text(entry.profile.name)
                                            .font(.system(size: 11, weight: entry.isDefault ? .bold : .regular, design: .monospaced))
                                        Spacer()
                                    }
                                    .foregroundStyle(entry.isDefault ? StudioPalette.cyan : .primary)
                                    .padding(.vertical, StudioSpacing.xSmall)
                                }
                            }
                        }
                    }

                    Text(
                        projection.entries.isEmpty
                            ? "Returning to local boot in \(timeout) seconds…"
                            : "Preferred default in \(timeout) seconds…"
                    )
                        .font(StudioTypography.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, StudioSpacing.xSmall)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Eligible entries planned for the next iPXE publication, separated by firmware")

                Label(
                    model.canEditProfiles
                        ? "BIOS and UEFI menus are generated at publish time; an incompatible branch returns to local boot. The live menu changes only after the privileged helper publishes it."
                        : "This service connection is read-only.",
                    systemImage: "checkmark.shield"
                )
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func profileValidation(
        _ profile: StudioBootProfile,
        projection: StudioBootMenuProjection
    ) -> (title: String, symbol: String, color: Color) {
        if projection.unavailableReason(for: profile.id) != nil {
            return profile.isEnabled
                ? ("Enabled · verify", "checkmark.circle.fill", StudioPalette.amber)
                : ("Verification needed", "checkmark.circle.badge.questionmark", StudioPalette.amber)
        }
        guard let imageID = profile.imageID else {
            return ("Built in", "internaldrive", StudioPalette.cyan)
        }
        guard let image = model.snapshot.images.first(where: { $0.id == imageID }) else {
            return ("Missing image", "xmark.octagon.fill", StudioPalette.rose)
        }
        switch image.readiness {
        case .ready: return ("Ready", "checkmark.circle.fill", StudioPalette.mint)
        case .actionRequired: return ("Review", "exclamationmark.triangle.fill", StudioPalette.amber)
        case .importing: return ("Verifying", "clock.fill", StudioPalette.cyan)
        case .unsupported: return ("Unsupported", "nosign", StudioPalette.rose)
        }
    }

    private var enabledProfileCount: Int {
        model.snapshot.profiles.filter(\.isEnabled).count
    }

    private var profileCreationAvailability: StudioControlAvailability {
        if profileCreationImages.isEmpty { return .disabled("Import media before creating a boot profile.") }
        if model.isAnyProfileOperationRunning { return .disabled("Wait for the current profile operation to finish.") }
        return model.profileEditingControlAvailability
    }

    private var profileReorderAvailability: StudioControlAvailability {
        if model.isProfileOrderRunning {
            return .disabled("Wait for the current client-menu order update to finish.")
        }
        if model.isAnyProfileOperationRunning {
            return .disabled("Wait for the current profile operation to finish before reordering entries.")
        }
        guard model.canReorderProfiles else {
            return .disabled(model.profileEditingHelp)
        }
        return .enabled("Move this profile to change the desired client-menu order. Publication remains a separate daemon-authoritative operation.")
    }

    private func profileMoveAvailability(
        _ profile: StudioBootProfile,
        direction: Int
    ) -> StudioControlAvailability {
        let baseAvailability = profileReorderAvailability
        guard baseAvailability.isEnabled else { return baseAvailability }
        guard let index = model.snapshot.profiles.firstIndex(where: { $0.id == profile.id }) else {
            return .disabled("This profile is no longer present in the authoritative catalog.")
        }
        let destination = index + direction
        guard model.snapshot.profiles.indices.contains(destination) else {
            return .disabled(direction < 0
                ? "This profile is already first in the desired client-menu order."
                : "This profile is already last in the desired client-menu order.")
        }
        return .enabled(direction < 0
            ? "Move this profile one place earlier in the desired client-menu order."
            : "Move this profile one place later in the desired client-menu order.")
    }

    private func profileOperationAvailability(
        _ profile: StudioBootProfile,
        additionalFailure: String? = nil,
        enabledHelp: String
    ) -> StudioControlAvailability {
        if model.isProfileOperationRunning(profile.id) {
            return .disabled("Wait for the current operation on this profile to finish.")
        }
        if model.isProfileOrderRunning {
            return .disabled("Wait for the client-menu order update to finish.")
        }
        if let additionalFailure { return .disabled(additionalFailure) }
        if !model.canEditProfiles { return .disabled(model.profileEditingHelp) }
        return .enabled(enabledHelp)
    }

    private func profileContentOperationAvailability(
        _ profile: StudioBootProfile,
        operation: String
    ) -> StudioControlAvailability {
        let verb = switch operation {
        case "edit": "edited"
        case "duplicate": "duplicated"
        case "delete": "deleted"
        default: "changed"
        }
        guard coreProfile(profile) != nil else {
            return .disabled("The built-in local-boot entry cannot be \(verb).")
        }
        return profileOperationAvailability(
            profile,
            enabledHelp: "\(operation.capitalized) this persistent boot profile."
        )
    }

    private var selectedAuthenticatedSMBProfile: StudioBootProfile? {
        guard let selectedProfileID = model.selectedProfileID,
              let profile = model.snapshot.profiles.first(where: { $0.id == selectedProfileID }),
              isAuthenticatedWindowsSMBProfile(profile) else { return nil }
        return profile
    }

    private func isAuthenticatedWindowsSMBProfile(_ profile: StudioBootProfile) -> Bool {
        guard profile.windowsSMBMode == .authenticatedSession,
              let imageID = profile.imageID else { return false }
        return model.snapshot.images.first(where: { $0.id == imageID })?.family.coreFamily == .windows
    }

    private var profileCreationImages: [StudioBootImage] {
        model.snapshot.images.filter {
            $0.readiness == .ready || $0.readiness == .actionRequired
        }
    }

    private func newProfile() -> PXECore.BootProfile? {
        guard let image = profileCreationImages.first else { return nil }
        return newProfile(for: image, mode: .manual)
    }

    private func newProfile(
        for image: StudioBootImage,
        mode: PXECore.BootInstallMode
    ) -> PXECore.BootProfile {
        let isReady = image.readiness == .ready
        return PXECore.BootProfile(
            name: "\(image.name) — Profile",
            imageID: image.id,
            isEnabled: isReady,
            isDefault: isReady
                && !model.snapshot.profiles.contains(where: { $0.isEnabled && $0.isDefault }),
            sortOrder: model.snapshot.profiles.count,
            timeoutSeconds: 8,
            allowedFirmware: StudioProfileEditorPolicy.suggestedFirmware(for: image),
            kernelArguments: StudioProfileEditorPolicy.suggestedKernelArguments(for: image),
            installMode: mode,
            // Windows profiles start in the Rufus-style local-media lane. The
            // authenticated SMB route remains an explicit choice in the
            // separate Source access tab for the Q2 network transaction.
            windowsSMBMode: image.family.coreFamily == .windows ? .notRequired : .authenticatedSession,
            automatedInstall: mode == .automated
                ? StudioProfileEditorPolicy.automatedInstallReference(for: image)
                : nil,
            unattendedPayload: image.family.coreFamily == .windows
                ? .windowsUnattend(StudioProfileEditorPolicy.windowsLabUnattendConfiguration(imageName: image.presentationTitle))
                : nil,
            customization: StudioProfileEditorPolicy.customizationDraft(for: image)
        )
    }

    private func coreProfile(_ profile: StudioBootProfile) -> PXECore.BootProfile? {
        guard let imageID = profile.imageID else { return nil }
        return PXECore.BootProfile(
            id: profile.id,
            name: profile.name,
            imageID: imageID,
            isEnabled: profile.isEnabled,
            isDefault: profile.isDefault,
            sortOrder: profile.sortOrder,
            timeoutSeconds: profile.timeoutSeconds,
            allowedFirmware: profile.allowedFirmware,
            kernelArguments: profile.kernelArguments,
            customScript: profile.customScript,
            installMode: profile.installMode,
            windowsSMBMode: profile.windowsSMBMode,
            automatedInstall: profile.automatedInstall,
            unattendedPayload: profile.unattendedPayload,
            customization: profile.customization,
            revision: profile.revision,
            createdAt: profile.createdAt,
            updatedAt: profile.updatedAt
        )
    }
}

struct StudioBootMenuEntry: Identifiable, Hashable, Sendable {
    var profile: StudioBootProfile
    var isDefault: Bool

    var id: UUID { profile.id }
}

struct StudioBootMenuProjection: Hashable, Sendable {
    var entries: [StudioBootMenuEntry]
    var unavailableReasons: [UUID: String]
    var effectiveDefaultProfileID: UUID?

    func unavailableReason(for profileID: UUID) -> String? {
        unavailableReasons[profileID]
    }

    /// Returns the deterministic menu branch for one firmware family. The
    /// renderer applies this same compatibility filter at publication time;
    /// keeping the preview branch-specific prevents a configured default from
    /// being presented as valid to an incompatible client.
    func entries(for firmware: PXECore.FirmwareMode) -> [StudioBootMenuEntry] {
        let compatible = entries.filter { $0.profile.allowedFirmware.contains(firmware) }
        let defaultID = compatible.first(where: { $0.profile.isDefault })?.id ?? compatible.first?.id
        return compatible.map {
            StudioBootMenuEntry(profile: $0.profile, isDefault: $0.id == defaultID)
        }
    }
}

enum StudioBootMenuPresentation {
    static func projection(
        profiles: [StudioBootProfile],
        images: [StudioBootImage]
    ) -> StudioBootMenuProjection {
        let imagesByID = images.reduce(into: [UUID: StudioBootImage]()) {
            $0[$1.id] = $1
        }
        let unavailableReasons = profiles.reduce(into: [UUID: String]()) { result, profile in
            if let reason = publicationUnavailableReason(for: profile, imagesByID: imagesByID) {
                result[profile.id] = reason
            }
        }
        let eligible = profiles
            .filter { $0.isEnabled && unavailableReasons[$0.id] == nil }
            .sorted {
                if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
                let nameOrder = $0.name.localizedCaseInsensitiveCompare($1.name)
                if nameOrder != .orderedSame { return nameOrder == .orderedAscending }
                return $0.id.uuidString < $1.id.uuidString
            }
        let effectiveDefaultID = eligible.first(where: \.isDefault)?.id ?? eligible.first?.id
        return StudioBootMenuProjection(
            entries: eligible.map {
                StudioBootMenuEntry(profile: $0, isDefault: $0.id == effectiveDefaultID)
            },
            unavailableReasons: unavailableReasons,
            effectiveDefaultProfileID: effectiveDefaultID
        )
    }

    static func entries(
        profiles: [StudioBootProfile],
        images: [StudioBootImage]
    ) -> [StudioBootMenuEntry] {
        projection(profiles: profiles, images: images).entries
    }

    static func publicationUnavailableReason(
        for profile: StudioBootProfile,
        images: [StudioBootImage]
    ) -> String? {
        let imagesByID = images.reduce(into: [UUID: StudioBootImage]()) {
            $0[$1.id] = $1
        }
        return publicationUnavailableReason(for: profile, imagesByID: imagesByID)
    }

    private static func publicationUnavailableReason(
        for profile: StudioBootProfile,
        imagesByID: [UUID: StudioBootImage]
    ) -> String? {
        if let automationReason = StudioProfileEditorPolicy.automationUnavailableReason(for: profile) {
            return automationReason
        }
        guard profile.customScript == nil else {
            return "Custom iPXE scripts are not enabled in the production client menu."
        }
        guard let imageID = profile.imageID,
              let image = imagesByID[imageID] else {
            return "The profile does not resolve to a current boot image."
        }
        if let block = PXECore.BootClientPublicationPolicy.blockReason(for: image.family.coreFamily) {
            return block.serviceMessage
        }
        guard image.readiness == .ready else {
            return image.readinessDetail
        }
        guard !profile.allowedFirmware.isEmpty,
              Set(profile.allowedFirmware).isSubset(of: Set(image.supportedFirmware)) else {
            return "The profile enables firmware that the image has not validated."
        }
        return nil
    }
}

private struct StudioProfileEditorContext: Identifiable {
    let id = UUID()
    var profile: PXECore.BootProfile
}

struct StudioAutomatedInstallRecommendation: Equatable {
    let recipeID: String
    let displayName: String
    let suggestedProfile: String?
    let confidence: Double
    let modelIdentity: String?
    let isExactSignedMatch: Bool
}

enum StudioProfileEditorPolicy {
    /// Firmware modes for a profile draft: the deterministic validated set
    /// when present, otherwise the on-device assessment's suggestion. The
    /// draft is a disabled starting point; the operator confirms before the
    /// image is Ready and the profile can be enabled.
    static func suggestedFirmware(for image: StudioBootImage?) -> [PXECore.FirmwareMode] {
        guard let image else { return [] }
        if !image.supportedFirmware.isEmpty { return image.supportedFirmware }
        return image.assessment?.suggestedFirmwareModes ?? []
    }

    /// Kernel arguments for a profile draft: the deterministic list when
    /// present, otherwise the on-device assessment's suggestion filtered to
    /// safe iPXE tokens. The persistence gate re-validates every argument.
    static func suggestedKernelArguments(for image: StudioBootImage?) -> [String] {
        guard let image else { return [] }
        if !image.kernelArguments.isEmpty { return image.kernelArguments }
        return (image.assessment?.suggestedKernelArguments ?? [])
            .filter(IPXEScriptRenderer.isSafeKernelArgument)
    }

    static func customizationDraft(for image: StudioBootImage?) -> PXECore.BootInstallCustomizationProfile {
        guard let image else { return .init() }
        let assessment = image.assessment
        let deterministicFamily = image.family.coreFamily
        let family = (deterministicFamily == .custom || deterministicFamily == .unknown)
            ? (assessment?.suggestedFamily ?? deterministicFamily)
            : deterministicFamily
        let resolvedArchitecture = PXECore.MachineArchitecture(
            rawValue: image.architecture.replacingOccurrences(of: "-", with: "_")
        )
        let architecture: PXECore.MachineArchitecture
        if let resolvedArchitecture, resolvedArchitecture != .unknown {
            architecture = resolvedArchitecture
        } else {
            architecture = assessment?.suggestedArchitecture ?? resolvedArchitecture ?? .unknown
        }
        let facts = image.metadata.keys.sorted().compactMap { key -> PXECore.BootMetadataFact? in
            guard let value = image.metadata[key], !value.isEmpty else { return nil }
            return PXECore.BootMetadataFact(
                key: key,
                value: value,
                origin: .observed,
                source: "catalog.image-metadata",
                parserVersion: "legacy-normalized-v1"
            )
        }
        return PXECore.BootInstallCustomizationProfile(
            displayName: image.presentationTitle,
            family: family,
            baseFamily: image.metadata["os.baseFamily"].flatMap(PXECore.OperatingSystemFamily.init(rawValue:)),
            release: image.release,
            edition: image.edition ?? assessment?.suggestedEdition,
            language: image.metadata["windows.language"],
            architecture: architecture,
            hardwareTarget: image.metadata["hardware.target"].flatMap(PXECore.BootHardwareTarget.init(rawValue:))
                ?? .clientDecides,
            partitionLayout: image.metadata["partition.layout"],
            firmwareIntent: suggestedFirmware(for: image),
            secureBootIntent: image.secureBoot ? .required : .unspecified,
            sourceMode: image.isReferencedOnly ? .referencedInPlace : .managedCopy,
            observedFacts: facts,
            blockedReasons: image.readiness == .ready ? [] : [image.readinessDetail],
            warnings: ["Draft values are not support evidence and cannot unlock publication."]
        )
    }

    static func windowsLabCompatibilityOverrides() -> PXECore.WindowsCompatibilityOverrides {
        PXECore.WindowsCompatibilityOverrides(
            bypassTPMCheck: true,
            bypassSecureBootCheck: true,
            bypassRAMCheck: true,
            bypassStorageCheck: true,
            bypassCPUCheck: true,
            preventDeviceEncryption: true
        )
    }

    static func windowsLabUnattendConfiguration(
        imageName: String? = nil
    ) -> PXECore.WindowsUnattendConfiguration {
        PXECore.WindowsUnattendConfiguration(
            imageName: imageName ?? "Windows 11 IoT Enterprise LTSC 2024",
            localAccountUsername: "Admin",
            localAccountFullName: "Administrator",
            localAccountPassword: "",
            autoLogon: false,
            compatibilityOverrides: windowsLabCompatibilityOverrides(),
            firstLogonCommands: [
                "cmd /c echo PXE_LAB_UNATTENDED_COMPLETE > C:\\pxease-lab-installed.txt"
            ]
        )
    }

    /// Applies the explicit attended/unattended choice without discarding the
    /// bounded Windows Setup fields shared by both modes. The signed adapter
    /// remains mandatory for unattended mode; a missing reference leaves the
    /// draft unchanged instead of silently falling back or fabricating one.
    @discardableResult
    static func applyInstallationMode(
        _ mode: PXECore.BootInstallMode,
        to profile: inout PXECore.BootProfile,
        imageFamily: PXECore.OperatingSystemFamily,
        imageName: String?,
        automatedReference: PXECore.AutomatedInstallConfigurationReference?
    ) -> Bool {
        switch mode {
        case .manual:
            profile.installMode = .manual
            profile.automatedInstall = nil
            if imageFamily == .windows {
                if profile.unattendedPayload == nil {
                    profile.unattendedPayload = .windowsUnattend(
                        windowsLabUnattendConfiguration(imageName: imageName)
                    )
                }
            } else {
                profile.unattendedPayload = nil
            }
            return true

        case .automated:
            guard let automatedReference else { return false }
            profile.installMode = .automated
            profile.automatedInstall = automatedReference
            profile.isEnabled = false
            profile.isDefault = false
            if imageFamily == .windows, profile.unattendedPayload == nil {
                profile.unattendedPayload = .windowsUnattend(
                    windowsLabUnattendConfiguration(imageName: imageName)
                )
            }
            return true
        }
    }

    static func draft(
        for image: StudioBootImage,
        sortOrder: Int
    ) -> PXECore.BootProfile {
        PXECore.BootProfile(
            name: "\(image.presentationTitle) draft",
            imageID: image.id,
            isEnabled: false,
            isDefault: false,
            sortOrder: sortOrder,
            timeoutSeconds: 8,
            allowedFirmware: suggestedFirmware(for: image),
            kernelArguments: suggestedKernelArguments(for: image),
            customization: customizationDraft(for: image)
        )
    }

    static func automationUnavailableReason(for profile: StudioBootProfile) -> String? {
        guard profile.installMode == .automated else { return nil }
        guard let reference = profile.automatedInstall else {
            return "Automated installation requires a supported, hash-bound configuration adapter."
        }
        return reference.adapter.isConfigurationAvailable ? nil : reference.adapter.availabilityHelp
    }

    static func automatedInstallManifestOptions(
        for image: StudioBootImage?
    ) -> [PXECore.AutomatedInstallConfigurationReference] {
        guard let image else { return [] }
        // Windows has a schema-valid, profile-bound answer-file adapter for
        // every imported image. Readiness still gates enabled/publication
        // claims, but must not hide the unattended editor from an image that
        // is still being verified.
        if image.family.coreFamily != .windows, image.readiness != .ready {
            return []
        }
        guard let reference = automatedInstallReference(for: image) else { return [] }
        return [reference]
    }

    static func automatedInstallManifestTitle(
        _ reference: PXECore.AutomatedInstallConfigurationReference
    ) -> String {
        "\(reference.adapter.displayName) · \(reference.recipePack.packID) \(reference.recipePack.version)"
    }

    /// Resolves automation from deterministic import facts only. Every
    /// imported Windows image receives the same schema-valid answer-file
    /// adapter; Gemma may annotate the imported image, but never creates the
    /// adapter or unlocks client publication by itself.
    static func automatedInstallReference(
        for image: StudioBootImage?
    ) -> PXECore.AutomatedInstallConfigurationReference? {
        guard let image else { return nil }
        if image.family.coreFamily != .windows, image.readiness != .ready {
            return nil
        }
        do {
            return try PXECore.RecipePackManifest.builtInAutomatedInstallReference(
                for: image.family.coreFamily,
                recipeID: image.recipeID
            )
        } catch {
            return nil
        }
    }

    /// Projects the host-mapped Gemma recipe suggestion into the editor. It
    /// can guide and pre-fill the reviewed choice, but `isExactSignedMatch`
    /// stays false until deterministic import has bound the same recipe ID.
    static func automatedInstallRecommendation(
        for image: StudioBootImage?
    ) -> StudioAutomatedInstallRecommendation? {
        guard let image,
              let assessment = image.assessment,
              let recipeID = assessment.suggestedRecipeID,
              assessment.suggestedFamily == nil
                || assessment.suggestedFamily == image.family.coreFamily,
              PXECore.GemmaConfidenceTier.tier(
                for: assessment.confidence,
                target: .recommendedProfile
              ) == .highConfidence,
              (try? PXECore.RecipePackManifest.builtInAutomatedInstallReference(
                for: image.family.coreFamily,
                recipeID: recipeID
              )) != nil else {
            return nil
        }
        let displayName = PXECore.BootRecipeManifest.builtIn.recipes
            .first(where: { $0.id == recipeID })?.displayName ?? recipeID
        return StudioAutomatedInstallRecommendation(
            recipeID: recipeID,
            displayName: displayName,
            suggestedProfile: assessment.suggestedProfile,
            confidence: assessment.confidence,
            modelIdentity: assessment.modelIdentity,
            isExactSignedMatch: image.readiness == .ready && image.recipeID == recipeID
        )
    }

    /// Action Required media may have no validated firmware projection yet.
    /// Let a disabled draft record the operator's intended target modes, but
    /// never let those draft values become an enabled/publication claim.
    static func isFirmwareModeSelectable(
        _ mode: PXECore.FirmwareMode,
        image: StudioBootImage?,
        profileEnabled: Bool
    ) -> Bool {
        guard let image else { return false }
        if !profileEnabled, image.readiness != .ready {
            return true
        }
        return image.supportedFirmware.contains(mode)
    }

    static func applyImageSelection(
        _ image: StudioBootImage,
        to profile: inout PXECore.BootProfile
    ) {
        profile.imageID = image.id
        profile.allowedFirmware = image.supportedFirmware
        profile.kernelArguments = image.kernelArguments
        profile.customization = customizationDraft(for: image)
        if profile.installMode == .automated {
            profile.installMode = .manual
            profile.automatedInstall = nil
        }
    }
}

struct StudioCustomizationDraftSections: View {
    @Binding var draft: PXECore.BootInstallCustomizationProfile
    let image: StudioBootImage?
    @State private var driverSourceText: String

    init(
        draft: Binding<PXECore.BootInstallCustomizationProfile>,
        image: StudioBootImage?
    ) {
        self._draft = draft
        self.image = image
        self._driverSourceText = State(initialValue: draft.wrappedValue.driverSourceID?.uuidString ?? "")
    }

    var body: some View {
        Section {
            TextField("Display name", text: $draft.displayName)
                .accessibilityIdentifier(StudioControlID.Profiles.Editor.Customization.displayName)
            TextEditor(text: $draft.notes)
                .frame(minHeight: 70)
                .accessibilityLabel("Customization notes")
                .accessibilityIdentifier(StudioControlID.Profiles.Editor.Customization.notes)
            Picker("Family intent", selection: familyBinding()) {
                Text("Unspecified").tag(PXECore.OperatingSystemFamily.unknown)
                ForEach(PXECore.OperatingSystemFamily.allCases, id: \.self) { family in
                    Text(family.rawValue).tag(family)
                }
            }
            .accessibilityIdentifier(StudioControlID.Profiles.Editor.Customization.family)
            Picker("Base family", selection: baseFamilyBinding()) {
                Text("Unspecified").tag(PXECore.OperatingSystemFamily.unknown)
                ForEach(PXECore.OperatingSystemFamily.allCases, id: \.self) { family in
                    Text(family.rawValue).tag(family)
                }
            }
            .accessibilityIdentifier(StudioControlID.Profiles.Editor.Customization.baseFamily)
            TextField("Release", text: optionalBinding(\PXECore.BootInstallCustomizationProfile.release))
                .accessibilityIdentifier(StudioControlID.Profiles.Editor.Customization.release)
            TextField("Edition", text: optionalBinding(\PXECore.BootInstallCustomizationProfile.edition))
                .accessibilityIdentifier(StudioControlID.Profiles.Editor.Customization.edition)
            TextField("Language", text: optionalBinding(\PXECore.BootInstallCustomizationProfile.language))
                .accessibilityIdentifier(StudioControlID.Profiles.Editor.Customization.language)
            Picker("Architecture", selection: $draft.architecture) {
                ForEach(PXECore.MachineArchitecture.allCases, id: \.self) { architecture in
                    Text(architecture.rawValue).tag(architecture)
                }
            }
            .accessibilityIdentifier(StudioControlID.Profiles.Editor.Customization.architecture)
            TextField("Observed partition layout", text: optionalBinding(\PXECore.BootInstallCustomizationProfile.partitionLayout))
                .accessibilityIdentifier(StudioControlID.Profiles.Editor.Customization.partitionLayout)
        } header: {
            Text("Image and installation metadata")
        } footer: {
            Text("Observed facts are retained with provenance. Hardware target is routing intent for exact driver selection; it never becomes support evidence by itself.")
        }

        Section {
            Picker("Source mode", selection: $draft.sourceMode) {
                Text("Managed copy").tag(PXECore.BootInstallSourceMode.managedCopy)
                Text("Reference in place").tag(PXECore.BootInstallSourceMode.referencedInPlace)
                Text("Derived session").tag(PXECore.BootInstallSourceMode.derivedSession)
            }
            .accessibilityIdentifier(StudioControlID.Profiles.Editor.Customization.sourceMode)
            Picker("Secure Boot intent", selection: $draft.secureBootIntent) {
                Text("Unspecified").tag(PXECore.BootSecureBootIntent.unspecified)
                Text("Required").tag(PXECore.BootSecureBootIntent.required)
                Text("Not required").tag(PXECore.BootSecureBootIntent.notRequired)
            }
            .accessibilityIdentifier(StudioControlID.Profiles.Editor.Customization.secureBootIntent)
            ForEach(PXECore.FirmwareMode.allCases, id: \.self) { mode in
                Toggle(firmwareLabel(mode), isOn: firmwareBinding(mode))
                    .accessibilityIdentifier(
                        StudioControlID.Profiles.Editor.Customization.firmware("enabled", mode: mode)
                    )
                TextField(
                    "\(firmwareLabel(mode)) branch arguments",
                    text: branchArgumentsBinding(mode)
                )
                .accessibilityIdentifier(
                    StudioControlID.Profiles.Editor.Customization.firmware("arguments", mode: mode)
                )
            }
            TextField("Driver source ID (optional)", text: $driverSourceText)
                .accessibilityIdentifier(StudioControlID.Profiles.Editor.Customization.driverSourceID)
                .onChange(of: driverSourceText) { _, value in
                    draft.driverSourceID = UUID(uuidString: value.trimmingCharacters(in: .whitespacesAndNewlines))
                }
        } header: {
            Text("Source, firmware, and drivers")
        } footer: {
            Text("Driver association is an exact catalog identity, not a vendor or generation label. The referenced source remains read-only.")
        }

        Section {
            TextEditor(text: assetPathsBinding())
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 90)
                .accessibilityLabel("Boot asset paths")
                .accessibilityIdentifier(StudioControlID.Profiles.Editor.Customization.assetPaths)
            if draft.assets.isEmpty {
                Text("No boot assets selected in this draft.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(draft.assets) { asset in
                    Label("\(asset.kind.rawValue): \(asset.relativePath.rawValue)", systemImage: "shippingbox")
                        .font(.caption)
                }
            }
            Toggle("Keep an unqualified recipe draft", isOn: recipeDraftBinding())
                .accessibilityIdentifier(StudioControlID.Profiles.Editor.Customization.recipeDraftEnabled)
            if draft.recipeDraft != nil {
                TextField("Recipe draft ID", text: recipeIdentifierBinding())
                    .accessibilityIdentifier(StudioControlID.Profiles.Editor.Customization.recipeDraftID)
                TextEditor(text: recipeNotesBinding())
                    .frame(minHeight: 60)
                    .accessibilityLabel("Recipe draft notes")
                    .accessibilityIdentifier(StudioControlID.Profiles.Editor.Customization.recipeDraftNotes)
                Picker("Recipe validity", selection: recipeValidityBinding()) {
                    ForEach(PXECore.RecipeReadinessTier.allCases, id: \.self) { tier in
                        Text(tier.rawValue).tag(tier)
                    }
                }
                .accessibilityIdentifier(StudioControlID.Profiles.Editor.Customization.recipeValidity)
            }
        } header: {
            Text("Assets and recipe draft")
        } footer: {
            Text("One relative asset path per line. Recipe drafts are never equivalent to a verified recipe pack.")
        }

        Section("Authoritative review") {
            if let image {
                Label("Image readiness remains \(image.readiness.rawValue)", systemImage: image.readiness.symbol)
                    .foregroundStyle(StudioPalette.readinessColor(image.readiness))
            }
            ForEach(draft.blockedReasons, id: \.self) { reason in
                Label(reason, systemImage: "lock.trianglebadge.exclamationmark")
                    .foregroundStyle(StudioPalette.amber)
            }
            ForEach(draft.warnings, id: \.self) { warning in
                Label(warning, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            }
            if !draft.observedFacts.isEmpty {
                DisclosureGroup("Observed facts (\(draft.observedFacts.count))") {
                    ForEach(draft.observedFacts) { fact in
                        Text("\(fact.key): \(fact.value) · \(fact.source) \(fact.parserVersion)")
                            .font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityIdentifier(
                    StudioControlID.Profiles.Editor.Customization.observedFacts
                )
            }
        }
    }

    private func optionalBinding(_ keyPath: WritableKeyPath<PXECore.BootInstallCustomizationProfile, String?>) -> Binding<String> {
        Binding(
            get: { draft[keyPath: keyPath] ?? "" },
            set: { draft[keyPath: keyPath] = $0.isEmpty ? nil : $0 }
        )
    }

    private func familyBinding() -> Binding<PXECore.OperatingSystemFamily> {
        Binding(
            get: { draft.family ?? .unknown },
            set: { draft.family = $0 == .unknown ? nil : $0 }
        )
    }

    private func baseFamilyBinding() -> Binding<PXECore.OperatingSystemFamily> {
        Binding(
            get: { draft.baseFamily ?? .unknown },
            set: { draft.baseFamily = $0 == .unknown ? nil : $0 }
        )
    }

    private func firmwareBinding(_ mode: PXECore.FirmwareMode) -> Binding<Bool> {
        Binding(
            get: { draft.firmwareIntent.contains(mode) },
            set: { enabled in
                if enabled {
                    if !draft.firmwareIntent.contains(mode) { draft.firmwareIntent.append(mode) }
                } else {
                    draft.firmwareIntent.removeAll { $0 == mode }
                }
                draft.firmwareIntent.sort { $0.rawValue < $1.rawValue }
            }
        )
    }

    private func branchArgumentsBinding(_ mode: PXECore.FirmwareMode) -> Binding<String> {
        Binding(
            get: { draft.firmwareBranches.first(where: { $0.firmware == mode })?.kernelArguments.joined(separator: " ") ?? "" },
            set: { value in
                let arguments = value.split(whereSeparator: \.isWhitespace).map(String.init).filter { !$0.isEmpty }
                draft.firmwareBranches.removeAll { $0.firmware == mode }
                if !arguments.isEmpty {
                    draft.firmwareBranches.append(.init(firmware: mode, kernelArguments: arguments))
                    draft.firmwareBranches.sort { $0.firmware.rawValue < $1.firmware.rawValue }
                }
            }
        )
    }

    private func assetPathsBinding() -> Binding<String> {
        Binding(
            get: { draft.assets.map { $0.relativePath.rawValue }.joined(separator: "\n") },
            set: { value in
                draft.assets = value.split(whereSeparator: \.isNewline).compactMap { line in
                    guard let path = try? PXECore.ManagedRelativePath(String(line).trimmingCharacters(in: .whitespaces)) else { return nil }
                    return PXECore.BootAsset(kind: .other, relativePath: path)
                }
            }
        )
    }

    private func recipeDraftBinding() -> Binding<Bool> {
        Binding(
            get: { draft.recipeDraft != nil },
            set: { enabled in
                draft.recipeDraft = enabled ? (draft.recipeDraft ?? .init()) : nil
            }
        )
    }

    private func recipeIdentifierBinding() -> Binding<String> {
        Binding(
            get: { draft.recipeDraft?.identifier ?? "" },
            set: { draft.recipeDraft?.identifier = $0.isEmpty ? nil : $0 }
        )
    }

    private func recipeNotesBinding() -> Binding<String> {
        Binding(
            get: { draft.recipeDraft?.notes ?? "" },
            set: { draft.recipeDraft?.notes = $0 }
        )
    }

    private func recipeValidityBinding() -> Binding<PXECore.RecipeReadinessTier> {
        Binding(
            get: { draft.recipeDraft?.validity ?? .actionRequired },
            set: { draft.recipeDraft?.validity = $0 }
        )
    }

    private func firmwareLabel(_ mode: PXECore.FirmwareMode) -> String {
        switch mode {
        case .legacyBIOS: "Legacy BIOS"
        case .uefiX64: "UEFI x86-64"
        }
    }
}

struct StudioProfileEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var profile: PXECore.BootProfile
    @State private var argumentsText: String
    @State private var customScriptDraftEnabled: Bool
    @State private var customScriptText: String
    @State private var customization: PXECore.BootInstallCustomizationProfile
    @State private var windowsPasswordEnabled: Bool
    @State private var isSaving = false
    @State private var persistenceError: String?
    let images: [StudioBootImage]
    let onSave: (PXECore.BootProfile, @escaping (Bool) -> Void) -> Void

    init(
        profile: PXECore.BootProfile,
        images: [StudioBootImage],
        onSave: @escaping (PXECore.BootProfile, @escaping (Bool) -> Void) -> Void
    ) {
        _profile = State(initialValue: profile)
        _argumentsText = State(initialValue: profile.kernelArguments.joined(separator: "\n"))
        _customScriptDraftEnabled = State(initialValue: profile.customScript != nil)
        _customScriptText = State(initialValue: profile.customScript ?? "")
        self.images = images
        self.onSave = onSave
        _customization = State(initialValue: profile.customization ?? StudioProfileEditorPolicy.customizationDraft(for: images.first { $0.id == profile.imageID }))
        let hasWindowsPassword: Bool
        if case let .windowsUnattend(configuration)? = profile.unattendedPayload {
            hasWindowsPassword = !configuration.localAccountPassword.isEmpty
        } else {
            hasWindowsPassword = false
        }
        _windowsPasswordEnabled = State(initialValue: hasWindowsPassword)
    }

    private var selectedImage: StudioBootImage? {
        images.first { $0.id == profile.imageID }
    }

    private var automationUnavailableReason: String? {
        guard profile.installMode == .automated else { return nil }
        guard let reference = profile.automatedInstall else {
            return "Unattended installation requires the bundled, hash-bound configuration adapter."
        }
        guard reference.adapter.isConfigurationAvailable else {
            return reference.adapter.availabilityHelp
        }
        guard reference == selectedAutomatedReference else {
            return "This imported image does not have the matching hash-bound configuration record."
        }
        return nil
    }

    private var canSave: Bool {
        !profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && selectedImage != nil
            && (!profile.isEnabled || selectedImage?.readiness == .ready)
            && (!profile.isEnabled || !profile.allowedFirmware.isEmpty)
            && (!customScriptDraftEnabled || !profile.isEnabled)
            && (!customScriptDraftEnabled || !customScriptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            && automationUnavailableReason == nil
            && (!windowsPasswordEnabled || !windowsConfiguration().localAccountPassword.isEmpty)
            && (!windowsProductKeyEnabled || windowsProductKeyIsValid)
            && (!windowsPostInstallEnabled || !windowsPostInstallCommand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            && (
                profile.windowsSMBMode == .authenticatedSession
                    || profile.windowsSMBMode == .notRequired
                    || !profile.isEnabled
            )
            && installModeCanPersist
    }

    private var selectedImageFamily: PXECore.OperatingSystemFamily {
        selectedImage?.family.coreFamily ?? .custom
    }

    private var installationModeAutomatedTitle: String {
        automatedAvailability?.title ?? "Unattended"
    }

    private var windowsSetupModeHelp: String {
        profile.installMode == .manual
            ? "Attended Windows Setup remains operator-driven, with the same compatibility switches and local-account defaults available for this test profile."
            : "Unattended Windows Setup uses these same compatibility switches and local-account defaults for repeatable testing."
    }

    private var installModeOptions: [PXECore.BootInstallModeAvailability] {
        PXECore.BootInstallCapabilityCatalog.options(for: selectedImageFamily)
    }

    private var automatedAvailability: PXECore.BootInstallModeAvailability? {
        installModeOptions.first { $0.mode == .automated }
    }

    private var selectedAutomatedReference: PXECore.AutomatedInstallConfigurationReference? {
        StudioProfileEditorPolicy.automatedInstallManifestOptions(for: selectedImage).first
    }

    private var selectedAutomatedRecommendation: StudioAutomatedInstallRecommendation? {
        StudioProfileEditorPolicy.automatedInstallRecommendation(for: selectedImage)
    }

    private var automatedSelectionIsAvailable: Bool {
        automatedAvailability?.isAvailable == true && selectedAutomatedReference != nil
    }

    private var automatedDraftSelectionIsAllowed: Bool {
        automatedSelectionIsAvailable
    }

    private var automatedAvailabilityHelp: String {
        guard automatedAvailability?.isAvailable == true else {
            return automatedAvailability?.help
                ?? "No automated-install adapter is available for this operating-system family."
        }
        guard selectedAutomatedReference != nil else {
            if let recommendation = selectedAutomatedRecommendation {
                return "Gemma suggests \(recommendation.displayName). The choice is pre-filled for review, but Automated unlocks only after import confirms the exact signed recipe and bundle hashes."
            }
            return "This imported image must finish deterministic media verification before Unattended can be enabled."
        }
        return automatedAvailability?.help ?? "A verified automated-install route is available."
    }

    private var installationModeBinding: Binding<PXECore.BootInstallMode> {
        Binding(
            get: { profile.installMode },
            set: { mode in
                guard mode != .automated || automatedDraftSelectionIsAllowed else { return }
                StudioProfileEditorPolicy.applyInstallationMode(
                    mode,
                    to: &profile,
                    imageFamily: selectedImageFamily,
                    imageName: selectedImage?.presentationTitle,
                    automatedReference: selectedAutomatedReference
                )
            }
        )
    }

    private func windowsConfiguration() -> PXECore.WindowsUnattendConfiguration {
        if case let .windowsUnattend(configuration)? = profile.unattendedPayload {
            return configuration
        }
        return StudioProfileEditorPolicy.windowsLabUnattendConfiguration(
            imageName: selectedImage?.presentationTitle
        )
    }

    private func windowsOverrideBinding(
        _ keyPath: WritableKeyPath<PXECore.WindowsCompatibilityOverrides, Bool>
    ) -> Binding<Bool> {
        Binding(
            get: {
                guard let overrides = windowsConfiguration().compatibilityOverrides else { return false }
                return overrides[keyPath: keyPath]
            },
            set: { enabled in
                var configuration = windowsConfiguration()
                var overrides = configuration.compatibilityOverrides
                    ?? StudioProfileEditorPolicy.windowsLabCompatibilityOverrides()
                overrides[keyPath: keyPath] = enabled
                configuration.compatibilityOverrides = overrides
                profile.unattendedPayload = .windowsUnattend(configuration)
            }
        )
    }

    private func windowsFieldBinding<Value>(
        _ keyPath: WritableKeyPath<PXECore.WindowsUnattendConfiguration, Value>
    ) -> Binding<Value> {
        Binding(
            get: { windowsConfiguration()[keyPath: keyPath] },
            set: { value in
                var configuration = windowsConfiguration()
                configuration[keyPath: keyPath] = value
                profile.unattendedPayload = .windowsUnattend(configuration)
            }
        )
    }

    private var windowsPasswordBinding: Binding<Bool> {
        Binding(
            get: { windowsPasswordEnabled },
            set: { enabled in
                windowsPasswordEnabled = enabled
                if !enabled {
                    var configuration = windowsConfiguration()
                    configuration.localAccountPassword = ""
                    profile.unattendedPayload = .windowsUnattend(configuration)
                }
            }
        )
    }

    private var windowsProductKeyEnabled: Bool {
        guard let productKey = windowsConfiguration().productKey else { return false }
        return !productKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var windowsProductKeyIsValid: Bool {
        guard let productKey = windowsConfiguration().productKey else { return true }
        let compact = productKey
            .replacingOccurrences(of: "-", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        return compact.count == 25 && compact.allSatisfy { $0.isNumber || ("A"..."Z").contains($0) }
    }

    private var windowsProductKeyToggleBinding: Binding<Bool> {
        Binding(
            get: { windowsProductKeyEnabled },
            set: { enabled in
                var configuration = windowsConfiguration()
                if enabled {
                    configuration.productKey = configuration.productKey ?? ""
                } else {
                    configuration.productKey = nil
                }
                profile.unattendedPayload = .windowsUnattend(configuration)
            }
        )
    }

    private var windowsProductKeyTextBinding: Binding<String> {
        Binding(
            get: { windowsConfiguration().productKey ?? "" },
            set: { value in
                var configuration = windowsConfiguration()
                configuration.productKey = value
                profile.unattendedPayload = .windowsUnattend(configuration)
            }
        )
    }

    private var windowsPostInstallEnabled: Bool {
        !windowsConfiguration().firstLogonCommands.isEmpty
    }

    private var windowsPostInstallCommand: String {
        windowsConfiguration().firstLogonCommands.first ?? ""
    }

    private var windowsPostInstallToggleBinding: Binding<Bool> {
        Binding(
            get: { windowsPostInstallEnabled },
            set: { enabled in
                var configuration = windowsConfiguration()
                if enabled {
                    if configuration.firstLogonCommands.isEmpty {
                        configuration.firstLogonCommands = [
                            "cmd /c echo PXE_WINDOWS_POST_INSTALL_COMPLETE > C:\\pxease-post-install.txt"
                        ]
                    }
                } else {
                    configuration.firstLogonCommands = []
                }
                profile.unattendedPayload = .windowsUnattend(configuration)
            }
        )
    }

    private var windowsPostInstallCommandBinding: Binding<String> {
        Binding(
            get: { windowsPostInstallCommand },
            set: { value in
                var configuration = windowsConfiguration()
                if configuration.firstLogonCommands.isEmpty {
                    configuration.firstLogonCommands = [value]
                } else {
                    configuration.firstLogonCommands[0] = value
                }
                profile.unattendedPayload = .windowsUnattend(configuration)
            }
        )
    }

    private var installModeCanPersist: Bool {
        switch profile.installMode {
        case .manual:
            profile.automatedInstall == nil
        case .automated:
            profile.automatedInstall != nil
        }
    }

    private func hardwareTargetBinding() -> Binding<PXECore.BootHardwareTarget> {
        Binding(
            get: { customization.hardwareTarget ?? .clientDecides },
            set: { customization.hardwareTarget = $0 }
        )
    }

    @ViewBuilder
    private var windowsSetupOptionsSection: some View {
        if selectedImageFamily == .windows {
            GroupBox {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text("Local account")
                            .frame(width: 150, alignment: .trailing)
                            .foregroundStyle(.secondary)
                        TextField("Admin", text: windowsFieldBinding(\.localAccountUsername))
                            .textContentType(.username)
                            .frame(minWidth: 220, maxWidth: 360)
                            .accessibilityIdentifier(StudioControlID.Profiles.Editor.Windows.accountUsername)
                    }

                    Label(
                        windowsPasswordEnabled
                            ? "The local account password is separate from, and never used as, an SMB credential."
                            : "This local account uses a blank password; PXEase never uses it as an SMB credential.",
                        systemImage: "person.badge.key"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text("Password")
                            .frame(width: 150, alignment: .trailing)
                            .foregroundStyle(.secondary)
                        Toggle("Use a local account password", isOn: windowsPasswordBinding)
                            .toggleStyle(.switch)
                            .accessibilityIdentifier(StudioControlID.Profiles.Editor.Windows.passwordEnabled)
                    }
                    if windowsPasswordEnabled {
                        HStack(alignment: .firstTextBaseline, spacing: 16) {
                            Text("Password value")
                                .frame(width: 150, alignment: .trailing)
                                .foregroundStyle(.secondary)
                            SecureField("Local account password", text: windowsFieldBinding(\.localAccountPassword))
                                .frame(minWidth: 220, maxWidth: 360)
                                .accessibilityIdentifier(StudioControlID.Profiles.Editor.Windows.password)
                        }
                        Label(
                            "This password belongs only to the Windows answer-file profile; it is never a Windows SMB session credential.",
                            systemImage: "lock.shield"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text("Product key")
                            .frame(width: 150, alignment: .trailing)
                            .foregroundStyle(.secondary)
                        Toggle("Provide a Windows product key", isOn: windowsProductKeyToggleBinding)
                            .toggleStyle(.switch)
                            .accessibilityIdentifier(StudioControlID.Profiles.Editor.Windows.productKeyEnabled)
                    }
                    if windowsProductKeyEnabled {
                        HStack(alignment: .firstTextBaseline, spacing: 16) {
                            Text("Key value")
                                .frame(width: 150, alignment: .trailing)
                                .foregroundStyle(.secondary)
                            SecureField("XXXXX-XXXXX-XXXXX-XXXXX-XXXXX", text: windowsProductKeyTextBinding)
                                .frame(minWidth: 280, maxWidth: 420)
                                .accessibilityIdentifier(StudioControlID.Profiles.Editor.Windows.productKey)
                        }
                        if !windowsProductKeyIsValid {
                            Label(
                                "Enter a 25-character Windows key, with or without hyphens.",
                                systemImage: "exclamationmark.triangle.fill"
                            )
                            .font(.caption)
                            .foregroundStyle(StudioPalette.amber)
                        }
                    } else {
                        Label(
                            "Default: skip the product-key page, equivalent to selecting “I don't have a product key.”",
                            systemImage: "checkmark.shield"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    Divider()

                    Text("Rufus-style Setup options")
                        .font(.headline)
                    Text(windowsSetupModeHelp)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(minimum: 220), alignment: .leading),
                            GridItem(.flexible(minimum: 220), alignment: .leading)
                        ],
                        alignment: .leading,
                        spacing: 8
                    ) {
                        Toggle("Hide EULA page", isOn: windowsFieldBinding(\.hideEULAPage))
                            .accessibilityIdentifier(StudioControlID.Profiles.Editor.Windows.hideEULA)
                        Toggle("Hide local-account page", isOn: windowsFieldBinding(\.hideLocalAccountScreen))
                            .accessibilityIdentifier(StudioControlID.Profiles.Editor.Windows.hideLocalAccount)
                        Toggle("Hide online-account pages", isOn: windowsFieldBinding(\.hideOnlineAccountScreens))
                            .accessibilityIdentifier(StudioControlID.Profiles.Editor.Windows.hideOnlineAccounts)
                        Toggle("Hide wireless setup", isOn: windowsFieldBinding(\.hideWirelessSetupInOOBE))
                            .accessibilityIdentifier(StudioControlID.Profiles.Editor.Windows.hideWireless)
                        Toggle("Enable automatic logon", isOn: windowsFieldBinding(\.autoLogon))
                            .accessibilityIdentifier(StudioControlID.Profiles.Editor.Windows.autoLogon)
                        Toggle("Skip TPM requirement", isOn: windowsOverrideBinding(\.bypassTPMCheck))
                            .accessibilityIdentifier(StudioControlID.Profiles.Editor.Windows.bypassTPM)
                        Toggle("Skip Secure Boot requirement", isOn: windowsOverrideBinding(\.bypassSecureBootCheck))
                            .accessibilityIdentifier(StudioControlID.Profiles.Editor.Windows.bypassSecureBoot)
                        Toggle("Skip minimum RAM requirement", isOn: windowsOverrideBinding(\.bypassRAMCheck))
                            .accessibilityIdentifier(StudioControlID.Profiles.Editor.Windows.bypassRAM)
                        Toggle("Skip storage requirement", isOn: windowsOverrideBinding(\.bypassStorageCheck))
                            .accessibilityIdentifier(StudioControlID.Profiles.Editor.Windows.bypassStorage)
                        Toggle("Skip CPU requirement", isOn: windowsOverrideBinding(\.bypassCPUCheck))
                            .accessibilityIdentifier(StudioControlID.Profiles.Editor.Windows.bypassCPU)
                        Toggle("Prevent device encryption", isOn: windowsOverrideBinding(\.preventDeviceEncryption))
                            .accessibilityIdentifier(StudioControlID.Profiles.Editor.Windows.preventDeviceEncryption)
                    }
                    .toggleStyle(.switch)

                    Divider()

                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text("After install")
                            .frame(width: 150, alignment: .trailing)
                            .foregroundStyle(.secondary)
                        Toggle("Run a post-install command once", isOn: windowsPostInstallToggleBinding)
                            .toggleStyle(.switch)
                            .accessibilityIdentifier(StudioControlID.Profiles.Editor.Windows.postInstallEnabled)
                    }
                    if windowsPostInstallEnabled {
                        HStack(alignment: .firstTextBaseline, spacing: 16) {
                            Text("Command")
                                .frame(width: 150, alignment: .trailing)
                                .foregroundStyle(.secondary)
                            TextField("cmd /c echo ...", text: windowsPostInstallCommandBinding)
                                .font(.system(.body, design: .monospaced))
                                .frame(minWidth: 360, maxWidth: .infinity)
                                .accessibilityIdentifier(StudioControlID.Profiles.Editor.Windows.postInstallCommand)
                        }
                        Label(
                            "Runs once at the first local-account logon and is retained in the profile-bound answer file. It is not an SMB credential or a publication claim.",
                            systemImage: "terminal"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    Label(
                        "Rufus/iVentoy-style compatibility switches apply to both attended and unattended Windows test profiles. They do not prove or replace the authenticated SMB Q2 network route.",
                        systemImage: "lock.trianglebadge.exclamationmark"
                    )
                    .font(.caption)
                    .foregroundStyle(StudioPalette.amber)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Profile") {
                    TextField("Name", text: $profile.name)
                        .accessibilityIdentifier(StudioControlID.Profiles.Editor.name)
                    Picker("Boot image", selection: $profile.imageID) {
                        ForEach(images) { image in
                            Text("\(image.presentationTitle) — \(image.metadataSummary)").tag(image.id)
                        }
                    }
                    .accessibilityIdentifier(StudioControlID.Profiles.Editor.image)
                    Picker("Hardware target", selection: hardwareTargetBinding()) {
                        ForEach(PXECore.BootHardwareTarget.allCases, id: \.self) { target in
                            Text(target.title).tag(target)
                        }
                    }
                    .accessibilityIdentifier(StudioControlID.Profiles.Editor.hardwareTarget)
                    if let target = customization.hardwareTarget {
                        Label(target.detail, systemImage: target == .clientDecides ? "person.2.wave.2" : "cpu")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let selectedImage, selectedImage.readiness != .ready {
                        Label(
                            "This image is still being verified. Keep the profile disabled until its import checks finish.",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .foregroundStyle(StudioPalette.amber)
                    }
                    Toggle("Enabled", isOn: $profile.isEnabled)
                        .toggleStyle(.switch)
                        .tint(StudioPalette.activeBlue)
                        .studioControlAvailability(profileEnabledAvailability)
                        .accessibilityIdentifier(StudioControlID.Profiles.Editor.enabled)
                    Toggle("Default client entry", isOn: $profile.isDefault)
                        .toggleStyle(.switch)
                        .tint(StudioPalette.activeBlue)
                        .studioControlAvailability(defaultEntryAvailability)
                        .accessibilityIdentifier(StudioControlID.Profiles.Editor.defaultEntry)
                    Stepper(
                        "Default timeout: \(profile.timeoutSeconds) seconds",
                        value: $profile.timeoutSeconds,
                        in: 0...300
                    )
                    .accessibilityIdentifier(StudioControlID.Profiles.Editor.timeout)
                }

                StudioCustomizationDraftSections(
                    draft: $customization,
                    image: selectedImage
                )

                Section("Firmware") {
                    ForEach(PXECore.FirmwareMode.allCases, id: \.self) { mode in
                        Toggle(firmwareLabel(mode), isOn: firmwareBinding(mode))
                            .toggleStyle(.switch)
                            .tint(StudioPalette.activeBlue)
                            .studioControlAvailability(firmwareAvailability(mode))
                            .accessibilityIdentifier(StudioControlID.Profiles.Editor.firmware(mode))
                    }
                    if let selectedImage, selectedImage.readiness != .ready {
                        Label(
                            "Firmware choices are stored as disabled draft intent only. They do not validate the image or make it publishable.",
                            systemImage: "lock.trianglebadge.exclamationmark"
                        )
                        .foregroundStyle(StudioPalette.amber)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Section {
                    Picker("Installation mode", selection: installationModeBinding) {
                        Text("Manual").tag(PXECore.BootInstallMode.manual)
                        Text(installationModeAutomatedTitle)
                            .tag(PXECore.BootInstallMode.automated)
                    }
                        .pickerStyle(.segmented)
                        .tint(StudioPalette.activeBlue)
                        .frame(maxWidth: 320)
                        .studioControlAvailability(installationModeAvailability)
                        .accessibilityIdentifier(StudioControlID.Profiles.Editor.installMode)

                    Text(
                        profile.installMode == .automated
                            ? "Unattended — the client installs without interactive prompts using the selected verified configuration."
                            : (selectedImageFamily == .windows
                                ? "Manual — the client opens Windows WinPE/Setup for operator-driven installation."
                                : "Manual — the client opens the interactive installer or live environment.")
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    if profile.installMode == .manual {
                        Label(
                            selectedImageFamily == .windows
                                ? (profile.windowsSMBMode == .notRequired
                                    ? "Attended Windows profile: Setup remains interactive and uses the local ISO/VM source without SMB."
                                    : "Attended Windows profile: Setup remains interactive and the network source uses provider-managed authenticated SMB.")
                                : "The client opens the validated interactive installer, live environment, or recovery flow.",
                            systemImage: "person.crop.circle"
                        )
                        .foregroundStyle(.secondary)
                    } else if automatedAvailability != nil {
                        Label(
                            automatedAvailabilityHelp,
                            systemImage: automatedSelectionIsAvailable
                                ? "checkmark.shield.fill"
                                : "lock.trianglebadge.exclamationmark"
                        )
                        .foregroundStyle(automatedSelectionIsAvailable ? StudioPalette.mint : StudioPalette.amber)
                    }

                    windowsSetupOptionsSection

                    if let recommendation = selectedAutomatedRecommendation {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(
                                "Gemma recommends \(recommendation.displayName)",
                                systemImage: "brain.head.profile"
                            )
                            .foregroundStyle(StudioPalette.interactiveTiffany)
                            Text(
                                "AI-suggested · \(recommendation.confidence.formatted(.percent.precision(.fractionLength(0)))) confidence"
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            if let suggestedProfile = recommendation.suggestedProfile,
                               !suggestedProfile.isEmpty {
                                Text("Model profile: \(suggestedProfile)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Label(
                                recommendation.isExactSignedMatch
                                    ? "Confirmed by the imported image's exact signed recipe identity."
                                    : "Review prefill only — signed recipe-pack and configuration hashes must still match before Automatic unlocks.",
                                systemImage: recommendation.isExactSignedMatch
                                    ? "checkmark.shield.fill"
                                    : "lock.trianglebadge.exclamationmark"
                            )
                            .font(.caption)
                            .foregroundStyle(
                                recommendation.isExactSignedMatch
                                    ? StudioPalette.mint
                                    : StudioPalette.amber
                            )
                            if let modelIdentity = recommendation.modelIdentity,
                               !modelIdentity.isEmpty {
                                Text("Model payload: \(modelIdentity.prefix(12))…")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    if profile.installMode == .automated && profile.automatedInstall == nil {
                        Label(
                            "Unattended mode uses the bundled, hash-bound configuration for this imported image. Client publication is verified separately.",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .foregroundStyle(StudioPalette.amber)
                    }
                    if profile.installMode == .automated {
                        let manifests = StudioProfileEditorPolicy.automatedInstallManifestOptions(for: selectedImage)
                        Picker("Configuration manifest", selection: Binding(
                            get: { profile.automatedInstall },
                            set: { profile.automatedInstall = $0 }
                        )) {
                            Text("Select a manifest").tag(Optional<PXECore.AutomatedInstallConfigurationReference>.none)
                            ForEach(manifests, id: \.self) { manifest in
                                Text(StudioProfileEditorPolicy.automatedInstallManifestTitle(manifest))
                                    .tag(Optional(manifest))
                            }
                        }
                        .pickerStyle(.menu)
                        .accessibilityIdentifier(StudioControlID.Profiles.Editor.automatedManifest)
                        if let manifest = profile.automatedInstall {
                            Text("Exact bundle: \(manifest.bundleAsset.relativePath.rawValue) · SHA-256 \(manifest.bundleAsset.sha256.prefix(12))…")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Installation")
                } footer: {
                    Text("Unattended options are available for supported imported media. Client publication is verified separately, and PXEase never silently falls back to Manual.")
                }

                if selectedImageFamily == .windows {
                    Section {
                        TabView {
                            Tab("Policy", systemImage: "checkmark.shield") {
                                VStack(alignment: .leading, spacing: 8) {
                                    Label(
                                        "WinPE/Setup source policy",
                                        systemImage: "checkmark.shield"
                                    )
                                    Text("Choose whether this user's Windows source is local or network-backed. The qualified network route uses a provider-managed, one-time credential bound to this client and a read-only per-session ACL. Static credentials are never stored in the profile.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    if profile.windowsSMBMode == .authenticatedSession {
                                        Label("Network source selected: authenticated SMB is required for PXE/Q2.", systemImage: "checkmark.shield.fill")
                                            .foregroundStyle(StudioPalette.mint)
                                    } else {
                                        Label("Local source selected: this profile does not request an SMB credential.", systemImage: "externaldrive.fill")
                                            .foregroundStyle(StudioPalette.interactiveTiffany)
                                    }
                                    Label("The Windows local account above is independent from this source-access choice.", systemImage: "person.crop.circle.badge.checkmark")
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }

                            Tab("Source access", systemImage: "externaldrive.connected.to.line.below") {
                                VStack(alignment: .leading, spacing: 12) {
                                    GroupBox {
                                        VStack(alignment: .leading, spacing: 8) {
                                            Picker("Source access", selection: $profile.windowsSMBMode) {
                                                ForEach(PXECore.WindowsSMBProfileMode.allCases, id: \.self) { mode in
                                                    Text(mode.displayName).tag(mode)
                                                }
                                            }
                                            .pickerStyle(.menu)
                                            .frame(maxWidth: 420, alignment: .leading)
                                            .accessibilityIdentifier(StudioControlID.Profiles.Editor.windowsSourceAccess)
                                            Text(profile.windowsSMBMode.help)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.vertical, 2)
                                    }

                                    if profile.windowsSMBMode != .authenticatedSession {
                                        Label(
                                            profile.windowsSMBMode == .guestLabNonQualifying
                                                ? "Lab-only guest/no-password mode. The profile is forced disabled and cannot satisfy Q2."
                                                : "Local-source mode: no SMB credential is requested; the Windows ISO/VM source is used instead for this Rufus-style test.",
                                            systemImage: profile.windowsSMBMode == .guestLabNonQualifying
                                                ? "exclamationmark.shield.fill"
                                                : "externaldrive.fill"
                                        )
                                        .foregroundStyle(
                                            profile.windowsSMBMode == .guestLabNonQualifying
                                                ? StudioPalette.amber
                                                : StudioPalette.interactiveTiffany
                                        )
                                        .fixedSize(horizontal: false, vertical: true)
                                    } else {
                                        Label(
                                            "Credential: provider-managed at client admission. No static password field is exposed here.",
                                            systemImage: "key.fill"
                                        )
                                        .foregroundStyle(StudioPalette.mint)
                                    }
                                }
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 235, alignment: .topLeading)
                        .accessibilityIdentifier(StudioControlID.Profiles.Editor.windowsSourceTabs)
                    } header: {
                        Text("Windows source access")
                    } footer: {
                        Text("For Rufus-style attended and unattended Windows testing, choose Local source and use the ISO/VM directly without SMB. For the separate Q2 network transaction, choose Provider-managed authenticated SMB. The local Windows account and SMB credential are separate.")
                    }
                }

                Section {
                    TextEditor(text: $argumentsText)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 140)
                        .accessibilityLabel("Kernel arguments")
                        .accessibilityIdentifier(StudioControlID.Profiles.Editor.kernelArguments)
                } header: {
                    Text("Kernel arguments")
                } footer: {
                    Text("One typed argument per line. Empty lines are ignored; the helper validates and renders the final iPXE script.")
                }

                Section {
                    Toggle("Use custom iPXE script (draft)", isOn: Binding(
                        get: { customScriptDraftEnabled },
                        set: { enabled in
                            customScriptDraftEnabled = enabled
                            if enabled { profile.isEnabled = false }
                        }
                    ))
                    .accessibilityIdentifier(StudioControlID.Profiles.Editor.customScriptEnabled)
                    if customScriptDraftEnabled {
                        TextEditor(text: $customScriptText)
                            .font(.system(.body, design: .monospaced))
                            .frame(minHeight: 150)
                            .accessibilityLabel("Custom iPXE script draft")
                            .accessibilityIdentifier(StudioControlID.Profiles.Editor.customScript)
                        Label(
                            "Stored as an explicit disabled draft. The production publisher rejects custom scripts until their escaping, asset binding, and Q2 qualification path are complete.",
                            systemImage: "lock.trianglebadge.exclamationmark"
                        )
                        .foregroundStyle(StudioPalette.amber)
                    }
                } header: {
                    Text("Custom boot")
                } footer: {
                    Text("Custom boot is visible and editable for experimentation, but it cannot be enabled or advertised by the current fail-closed client publisher.")
                }

                if let persistenceError {
                    Section {
                        Label(persistenceError, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(StudioPalette.amber)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background { StudioWorkspaceBackground() }
            .tint(StudioPalette.activeBlue)
            .studioControlAvailability(editorFormAvailability)
            .accessibilityIdentifier(StudioControlID.Profiles.Editor.form)
            .navigationTitle("Boot Profile")
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .studioControlAvailability(isSaving
                            ? .disabled("Wait for the profile save to finish before closing the editor.")
                            : .enabled("Discard unsaved profile edits and close the editor."))
                        .accessibilityIdentifier(StudioControlID.Profiles.Editor.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        profile.name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        profile.kernelArguments = argumentsText
                            .split(whereSeparator: \.isNewline)
                            .map { String($0).trimmingCharacters(in: .whitespaces) }
                            .filter { !$0.isEmpty }
                        let trimmedCustomScript = customScriptText.trimmingCharacters(in: .whitespacesAndNewlines)
                        profile.customScript = customScriptDraftEnabled && !trimmedCustomScript.isEmpty
                            ? trimmedCustomScript
                            : nil
                        if profile.installMode == .manual {
                            profile.automatedInstall = nil
                            // Windows Setup options are shared by attended and
                            // unattended profiles. Preserve the Windows
                            // answer-file configuration when switching back to
                            // attended mode. Schema-21 profiles lost this field
                            // on restart, so saving one also materializes the
                            // exact defaults currently shown by the editor.
                            if selectedImageFamily == .windows,
                               profile.unattendedPayload == nil {
                                profile.unattendedPayload = .windowsUnattend(
                                    StudioProfileEditorPolicy.windowsLabUnattendConfiguration(
                                        imageName: selectedImage?.presentationTitle
                                    )
                                )
                            } else if selectedImageFamily != .windows {
                                profile.unattendedPayload = nil
                            }
                        } else if selectedImageFamily == .windows,
                                  profile.unattendedPayload == nil {
                            profile.unattendedPayload = .windowsUnattend(
                                StudioProfileEditorPolicy.windowsLabUnattendConfiguration(
                                    imageName: selectedImage?.presentationTitle
                                )
                            )
                        }
                        profile.customization = customization
                        profile.updatedAt = Date()
                        persistenceError = nil
                        isSaving = true
                        onSave(profile) { succeeded in
                            isSaving = false
                            if succeeded {
                                dismiss()
                            } else {
                                persistenceError = "The profile was not saved. Review the reported error and try again."
                            }
                        }
                    }
                    .studioControlAvailability(saveAvailability)
                    .accessibilityIdentifier(StudioControlID.Profiles.Editor.save)
                }
            }
            .onChange(of: profile.imageID) { _, imageID in
                guard let image = images.first(where: { $0.id == imageID }) else { return }
                StudioProfileEditorPolicy.applyImageSelection(image, to: &profile)
                profile.unattendedPayload = selectedImageFamily == .windows
                    ? .windowsUnattend(StudioProfileEditorPolicy.windowsLabUnattendConfiguration(imageName: image.presentationTitle))
                    : nil
                customization = profile.customization
                    ?? StudioProfileEditorPolicy.customizationDraft(for: image)
                argumentsText = image.kernelArguments.joined(separator: "\n")
            }
            .onChange(of: profile.windowsSMBMode) { _, mode in
                if mode == .guestLabNonQualifying {
                    profile.isEnabled = false
                    profile.isDefault = false
                }
            }
            .onChange(of: profile.isEnabled) { _, enabled in
                if !enabled { profile.isDefault = false }
            }
        }
        .frame(minWidth: 760, minHeight: 720)
        .interactiveDismissDisabled(isSaving)
    }

    private func firmwareBinding(_ mode: PXECore.FirmwareMode) -> Binding<Bool> {
        Binding(
            get: { profile.allowedFirmware.contains(mode) },
            set: { enabled in
                if enabled {
                    if !profile.allowedFirmware.contains(mode) { profile.allowedFirmware.append(mode) }
                } else {
                    profile.allowedFirmware.removeAll { $0 == mode }
                }
                profile.allowedFirmware.sort { $0.rawValue < $1.rawValue }
            }
        )
    }

    private var profileEnabledAvailability: StudioControlAvailability {
        if isSaving { return .disabled("Wait for the profile save to finish.") }
        if let automationUnavailableReason { return .disabled(automationUnavailableReason) }
        if profile.windowsSMBMode == .guestLabNonQualifying {
            return .disabled("Guest SMB is a visible lab-only draft and cannot be enabled for client publication.")
        }
        if selectedImage?.readiness != .ready {
            return .disabled("Keep this profile disabled until deterministic media verification reports the selected image Ready.")
        }
        return .enabled(profile.installMode == .automated
            ? "Advertise this exact hash-bound unattended profile in the client boot menu."
            : "Advertise this profile in the client boot menu.")
    }

    private var defaultEntryAvailability: StudioControlAvailability {
        if isSaving { return .disabled("Wait for the profile save to finish.") }
        guard profile.isEnabled else {
            return .disabled("Enable this qualified profile before making it the default client entry.")
        }
        if let automationUnavailableReason { return .disabled(automationUnavailableReason) }
        if profile.windowsSMBMode == .guestLabNonQualifying {
            return .disabled("A guest-SMB lab draft cannot become the default client entry.")
        }
        return .enabled("Use this enabled profile as the configured default client entry.")
    }

    private func firmwareAvailability(
        _ mode: PXECore.FirmwareMode
    ) -> StudioControlAvailability {
        if isSaving { return .disabled("Wait for the profile save to finish.") }
        guard let selectedImage else {
            return .disabled("Select an imported boot image before choosing firmware modes.")
        }
        guard StudioProfileEditorPolicy.isFirmwareModeSelectable(
            mode,
            image: selectedImage,
            profileEnabled: profile.isEnabled
        ) else {
            return .disabled(profile.isEnabled
                ? "The verified image does not support \(firmwareLabel(mode)). Disable the profile to record draft intent without publishing it."
                : "The selected image does not support \(firmwareLabel(mode)).")
        }
        return .enabled(profile.isEnabled
            ? "Offer this verified profile to \(firmwareLabel(mode)) clients."
            : "Record \(firmwareLabel(mode)) as draft intent; disabled drafts are not published.")
    }

    private var installationModeAvailability: StudioControlAvailability {
        if isSaving { return .disabled("Wait for the profile save to finish.") }
        if !automatedDraftSelectionIsAllowed, profile.installMode != .automated {
            return .disabled(automatedAvailabilityHelp)
        }
        return .enabled(profile.installMode == .automated
            ? "Switch between Manual and the exact signed unattended adapter bound to this image."
            : "Choose Manual or the exact signed unattended adapter bound to this image.")
    }

    private var editorFormAvailability: StudioControlAvailability {
        isSaving
            ? .disabled("Wait for the profile save to finish before changing another field.")
            : .enabled("Edit this local profile draft. Changes take effect only after Save succeeds through the privileged helper.")
    }

    private var saveAvailability: StudioControlAvailability {
        if isSaving { return .disabled("The profile save is already in progress.") }
        let trimmedName = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedName.isEmpty { return .disabled("Enter a profile name before saving.") }
        guard let selectedImage else {
            return .disabled("Select an imported boot image before saving.")
        }
        if profile.isEnabled, selectedImage.readiness != .ready {
            return .disabled("Disable the profile or wait until deterministic media verification reports the image Ready.")
        }
        if profile.isEnabled, profile.allowedFirmware.isEmpty {
            return .disabled("Select at least one supported firmware mode for an enabled profile.")
        }
        if customScriptDraftEnabled, profile.isEnabled {
            return .disabled("Custom iPXE scripts can be saved only as disabled drafts in this release.")
        }
        if customScriptDraftEnabled,
           customScriptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .disabled("Enter the custom iPXE draft or turn off custom-script mode.")
        }
        if let automationUnavailableReason { return .disabled(automationUnavailableReason) }
        if windowsPasswordEnabled, windowsConfiguration().localAccountPassword.isEmpty {
            return .disabled("Enter the requested local-account password or turn off password creation.")
        }
        if windowsProductKeyEnabled, !windowsProductKeyIsValid {
            return .disabled("Enter a valid Windows product key or turn off product-key entry.")
        }
        if windowsPostInstallEnabled,
           windowsPostInstallCommand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .disabled("Enter the requested post-install command or turn off that step.")
        }
        if profile.windowsSMBMode == .guestLabNonQualifying, profile.isEnabled {
            return .disabled("Guest SMB is a non-qualifying lab draft and cannot be saved as enabled.")
        }
        if !installModeCanPersist {
            return .disabled("Resolve the selected installation-mode requirements before saving.")
        }
        guard canSave else {
            return .disabled("Resolve the remaining highlighted profile requirements before saving.")
        }
        return .enabled("Save this profile through the privileged helper and refresh authoritative profile state.")
    }

    private func firmwareLabel(_ mode: PXECore.FirmwareMode) -> String {
        switch mode {
        case .legacyBIOS: "Legacy BIOS"
        case .uefiX64: "UEFI x86-64"
        }
    }
}

struct StudioProfileInspector: View {
    @Environment(StudioAppModel.self) private var model
    let profile: StudioBootProfile

    private var image: StudioBootImage? {
        guard let imageID = profile.imageID else { return nil }
        return model.snapshot.images.first { $0.id == imageID }
    }

    var body: some View {
        let projection = StudioBootMenuPresentation.projection(
            profiles: model.snapshot.profiles,
            images: model.snapshot.images
        )
        let publicationFailure = projection.unavailableReason(for: profile.id)

        return ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                Label(profile.name, systemImage: profile.imageID == nil ? "internaldrive.fill" : "rectangle.stack.fill")
                    .font(StudioTypography.sectionTitle)
                    .foregroundStyle(StudioPalette.cyan)
                Text(profile.subtitle).font(StudioTypography.caption).foregroundStyle(.secondary)
                StudioStatusPill(
                    text: profile.isEnabled && publicationFailure != nil
                        ? "Enabled · qualification pending"
                        : (profile.isEnabled ? "Enabled" : "Disabled"),
                    symbol: profile.isEnabled && publicationFailure != nil
                        ? "network"
                        : (profile.isEnabled ? "eye.fill" : "eye.slash.fill"),
                    color: profile.isEnabled && publicationFailure != nil
                        ? StudioPalette.amber
                        : (profile.isEnabled ? StudioPalette.mint : .secondary)
                )
                Divider()
                StudioPropertyRow(title: "Configured default", value: profile.isDefault ? "Yes" : "No")
                StudioPropertyRow(
                    title: "Next client default",
                    value: projection.effectiveDefaultProfileID == profile.id ? "Yes" : "No"
                )
                StudioPropertyRow(title: "Firmware", value: profile.firmware)
                StudioPropertyRow(title: "Timeout", value: "\(profile.timeoutSeconds) seconds", monospaced: true)
                StudioPropertyRow(
                    title: "Installation",
                    value: profile.installMode == .manual ? "Manual" : "Automated"
                )
                if profile.installMode == .automated {
                    StudioNotice(
                        title: profile.automatedInstall == nil ? "Automation manifest needed" : "Automation manifest",
                        detail: profile.automatedInstall.map {
                            "Selected \(StudioProfileEditorPolicy.automatedInstallManifestTitle($0)); the exact signed bundle is bound to this profile. Client publication remains a separate qualification gate."
                        } ?? "Select an exact signed, hash-bound configuration manifest for this imported image.",
                        symbol: profile.automatedInstall == nil ? "doc.badge.ellipsis" : "checkmark.shield.fill",
                        tint: profile.automatedInstall == nil ? StudioPalette.amber : StudioPalette.mint
                    )
                }
                if image?.family.coreFamily == .windows,
                   profile.windowsSMBMode == .authenticatedSession {
                    StudioWindowsSMBProfileTokenCard(profileID: profile.id)
                }
                if let publicationFailure {
                    StudioNotice(
                        title: "Enabled; qualification still required",
                        detail: publicationFailure,
                        symbol: "checkmark.circle.badge.questionmark",
                        tint: StudioPalette.amber
                    )
                    Button("Run Preflight Checks", systemImage: "checkmark.shield") {
                        model.destination = .diagnostics
                        model.runDiagnostics()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(StudioPalette.activeBlue)
                    .studioControlAvailability(StudioControlAvailability(
                        isEnabled: model.canRunDiagnostics,
                        enabledHelp: "Verify the current helper, interface, media, and publication prerequisites. A live Windows SMB install remains the Q2 proof.",
                        disabledReason: model.diagnosticsActionHelp
                    ))
                    .accessibilityIdentifier(StudioControlID.Profiles.control("runPreflight", id: profile.id))
                }
                StudioPropertyRow(title: "Image", value: image?.name ?? (profile.imageID == nil ? "Local disk" : "Missing"))
                StudioPropertyRow(title: "Image readiness", value: image?.readiness.rawValue ?? (profile.imageID == nil ? "Built in" : "Unavailable"))
                StudioNotice(
                    title: "Daemon-owned profile",
                    detail: "Enabled and default changes are validated and committed by the privileged helper.",
                    symbol: "checkmark.shield.fill",
                    tint: StudioPalette.indigo
                )
                if !profile.isDefault {
                    Button("Make Default") { model.makeDefaultProfile(profile.id) }
                        .studioControlAvailability(makeDefaultAvailability(
                            publicationFailure: publicationFailure
                        ))
                        .accessibilityIdentifier(StudioControlID.Profiles.control("makeDefault", id: profile.id))
                }
            }
            .padding(StudioSpacing.xLarge)
        }
    }

    private func makeDefaultAvailability(
        publicationFailure: String?
    ) -> StudioControlAvailability {
        if model.isProfileOperationRunning(profile.id) {
            return .disabled("Wait for the current operation on this profile to finish.")
        }
        if model.isProfileOrderRunning {
            return .disabled("Wait for the client-menu order update to finish.")
        }
        if let publicationFailure { return .disabled(publicationFailure) }
        if !model.canEditProfiles { return .disabled(model.profileEditingHelp) }
        return .enabled("Make this qualified enabled profile the configured default client entry.")
    }
}
