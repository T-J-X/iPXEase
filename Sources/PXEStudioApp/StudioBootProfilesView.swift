import PXECore
import PXEServiceKit
import SwiftUI
import UniformTypeIdentifiers

enum StudioBootMenuPanel: String, CaseIterable, Identifiable, Sendable {
    case preview = "Preview"
    case published = "Published"
    var id: String { rawValue }
}

private typealias MenuPanel = StudioBootMenuPanel

struct StudioBootProfilesView: View {
    @Environment(StudioAppModel.self) private var model
    @State private var editorContext: StudioProfileEditorContext?
    @State private var profilePendingDeletion: StudioDialogReview<StudioBootProfile>?
    @State private var hoveredProfileID: UUID?
    @State private var searchText = ""
    @State private var profileFilter: ProfileFilter = .all
    @State private var menuPanel: MenuPanel = .published
    @State private var isShowingMenuPreview = false
    @State private var assistantDraft: PXECore.BootProfile?
    @State private var assistantRequestsImport = false
    @State private var assistantWorkflowDestination: StudioDestination?
    @State private var profilePendingPCBoot: StudioBootProfile?

    private enum ProfileFilter: String, CaseIterable, Identifiable {
        case all = "All Profiles"
        case enabled = "Enabled"
        case disabled = "Disabled"
        var id: String { rawValue }
    }

    private var displayedProfiles: [StudioBootProfile] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.snapshot.profiles.filter { profile in
            (query.isEmpty || "\(profile.name) \(profile.subtitle) \(profile.firmwareDisplay)"
                .localizedCaseInsensitiveContains(query))
                && (profileFilter == .all || (profileFilter == .enabled ? profile.isEnabled : !profile.isEnabled))
        }
    }

    var body: some View {
        @Bindable var model = model
        let menuProjection = model.bootProfilePlan

        return GeometryReader { geometry in
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                HStack(spacing: StudioSpacing.medium) {
                    StudioPageHeader(
                        title: "Boot Profiles",
                        subtitle: "\(model.snapshot.profiles.count) profiles · \(enabledProfileCount) enabled",
                        symbol: StudioDestination.profiles.symbol,
                        accessibilityIdentifier: "screen.profiles"
                    )
                    Spacer(minLength: StudioSpacing.small)
                    Button("Setup Assistant", systemImage: "sparkles") {
                        model.presentSetupAssistant()
                    }
                    .buttonStyle(.glass)
                    .help("Plan a deployment and review a disabled profile draft.")
                    .accessibilityIdentifier("profiles.setupAssistant")
                    Button("New Profile", systemImage: "plus") {
                        if let profile = newProfile() {
                            editorContext = StudioProfileEditorContext(profile: profile)
                        }
                    }
                    .buttonStyle(.glassProminent)
                    .studioControlAvailability(profileCreationAvailability)
                    .accessibilityIdentifier(StudioControlID.Profiles.create)
                }

                profileCommandStrip(
                    availableWidth: max(
                        0,
                        geometry.size.width - 2 * StudioSpacing.xLarge - 2 * StudioSpacing.small
                    ),
                    showsPreviewButton: !model.isInspectorVisibleInWorkspace || model.snapshot.profiles.isEmpty
                )

                if !model.isPresentingCachedCatalog, model.snapshot.connectionState != .available,
                   !model.snapshot.profiles.isEmpty {
                    Label("Showing saved profiles while server status refreshes", systemImage: "arrow.trianglehead.2.clockwise.rotate.90")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !model.canEditProfiles {
                    StudioSectionContainer {
                        VStack(alignment: .leading, spacing: StudioSpacing.small) {
                            Label("Profile editing needs attention", systemImage: "info.circle")
                                .font(StudioTypography.groupTitle)
                            Text(model.profileEditingHelp)
                                .font(StudioTypography.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            if model.usesPrivilegedService,
                               model.helperStatus != .enabled || !model.hasManagementOwner {
                                SettingsLink {
                                    Label("Open Settings", systemImage: "gearshape")
                                }
                                .help("Approve the helper in General, then authorize management access in Security.")
                                .accessibilityIdentifier("profiles.openSettings")
                            } else if model.usesPrivilegedService || menuProjection == nil {
                                Button(model.usesPrivilegedService ? "Refresh Connection" : "Refresh Catalog", systemImage: "arrow.clockwise") {
                                    model.reconcileServiceState()
                                }
                                .accessibilityIdentifier("profiles.refreshConnection")
                                .disabled(model.isRefreshingCachedCatalog)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                if model.snapshot.profiles.isEmpty {
                    StudioSectionContainer {
                        VStack(spacing: StudioSpacing.medium) {
                            ContentUnavailableView(
                                "No boot profiles",
                                systemImage: "list.bullet.rectangle",
                                description: Text(
                                    profileCreationImages.isEmpty
                                        ? "Add an installation ISO, then choose how clients should boot it."
                                        : "Choose your image, firmware, and installation options to create a profile."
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
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, StudioSpacing.large)
                    }
                } else {
                    VStack(alignment: .leading, spacing: StudioSpacing.small) {
                        if let menuProjection { selectedProfileNextStep(projection: menuProjection) }
                        profileList(selection: $model.selectedProfileID, projection: menuProjection)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .padding(StudioSpacing.xLarge)
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        }
        .sheet(isPresented: $model.isShowingSetupAssistant, onDismiss: {
            if assistantRequestsImport {
                assistantRequestsImport = false
                model.navigate(to: .images)
                model.presentImporter()
            } else if let draft = assistantDraft {
                assistantDraft = nil
                editorContext = StudioProfileEditorContext(profile: draft)
            } else if let destination = assistantWorkflowDestination {
                assistantWorkflowDestination = nil
                model.navigate(to: destination)
            }
        }) {
            StudioSetupAssistantView(
                onReviewDraft: { draft in
                    assistantDraft = draft
                    model.isShowingSetupAssistant = false
                },
                onImportMedia: {
                    assistantRequestsImport = true
                    model.isShowingSetupAssistant = false
                },
                onOpenWorkflow: { destination in
                    assistantWorkflowDestination = destination
                    model.isShowingSetupAssistant = false
                }
            )
            .environment(model)
        }
        .sheet(item: $editorContext) { context in
            StudioProfileEditor(
                profile: context.profile,
                images: model.snapshot.images.filter {
                    $0.readiness == .ready || $0.id == context.profile.imageID
                },
                saveControlAvailability: { profileID in
                    model.profileSaveControlAvailability(for: profileID)
                }
            ) { profile, completion in
                model.saveProfileFromEditor(profile, completion: completion)
            }
        }
        .sheet(item: $profilePendingPCBoot) { profile in
            StudioPhysicalPCBootSheet(profileID: profile.id)
                .environment(model)
        }
        .confirmationDialog(
            "Delete this boot profile?",
            isPresented: StudioDialogReview.isPresented($profilePendingDeletion),
            titleVisibility: .visible,
            presenting: profilePendingDeletion?.presentation
        ) { review in
            Button("Delete Profile", role: .destructive) {
                review.finish($profilePendingDeletion) { model.deleteProfile($0) }
            }
            .accessibilityIdentifier(StudioControlID.Profiles.confirmDelete)
            Button("Cancel", role: .cancel) { review.finish($profilePendingDeletion) }
                .accessibilityIdentifier(StudioControlID.Profiles.cancelDelete)
        } message: { review in
            Text(verbatim: StudioProfileWorkflowPresentation.deletionMessage(
                name: review.value.name, isDefault: review.value.isDefault
            ))
        }
        .task(id: model.pendingProfileRevealID) {
            guard let profileID = model.pendingProfileRevealID else { return }
            await Task.yield()
            guard !Task.isCancelled, model.destination == .profiles,
                  model.pendingProfileRevealID == profileID,
                  model.snapshot.profiles.contains(where: { $0.id == profileID }) else { return }
            searchText = ""
            profileFilter = .all
            model.selectedProfileID = profileID
            model.pendingProfileRevealID = nil
            model.presentInspector()
        }
    }

    private func profileCommandStrip(availableWidth: CGFloat, showsPreviewButton: Bool) -> some View {
        // Use the actual post-padding detail width, including space taken by
        // the sidebar and inspector, rather than the overall window width.
        let usesStackedLayout = availableWidth < 600
        let layout = usesStackedLayout
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: StudioSpacing.small))
            : AnyLayout(HStackLayout(spacing: StudioSpacing.small))

        // Keep one search field and one action group alive while resizing.
        // Avoid separate ViewThatFits branches for the active field editor.
        return layout {
            profileSearchField
            HStack(spacing: StudioSpacing.small) {
                profileFilterPicker
                Spacer(minLength: 0)
                    .frame(width: usesStackedLayout ? nil : 0)
                profileDetailsButton
                if showsPreviewButton { menuPreviewButton }
            }
            .fixedSize(horizontal: !usesStackedLayout, vertical: false)
        }
        .padding(StudioSpacing.small)
        .background(StudioPalette.groupedSurface, in: RoundedRectangle(cornerRadius: StudioRadius.group))
    }

    private var profileSearchField: some View {
        HStack(spacing: StudioSpacing.small) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search profiles", text: $searchText)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Search boot profiles")
                .accessibilityIdentifier("profiles.search")
        }
        .frame(minWidth: 150, maxWidth: .infinity)
    }

    private var profileFilterPicker: some View {
        Picker("Show profiles", selection: $profileFilter) {
            ForEach(ProfileFilter.allCases) { filter in
                Text(filter.rawValue).tag(filter)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .accessibilityIdentifier("profiles.filter")
    }

    private var profileDetailsButton: some View {
        Button("Details", systemImage: "info.circle") {
            model.presentInspector()
        }
        .studioControlAvailability(
            model.selectedProfile == nil
                ? .disabled("Select a profile to review its settings and deployment requirements.")
                : .enabled("Review the selected profile, installation mode, and deployment requirements.")
        )
        .accessibilityIdentifier("profiles.details")
    }

    private var menuPreviewButton: some View {
        Button("Client Menu", systemImage: "display") {
            isShowingMenuPreview = true
        }
        .popover(isPresented: $isShowingMenuPreview) {
            StudioBootMenuPreviewView()
                .frame(width: 340, height: 500)
        }
        .accessibilityIdentifier("profiles.menuPreview")
    }

    @ViewBuilder
    private func selectedProfileNextStep(projection: StudioBootMenuProjection) -> some View {
        if let profile = model.selectedProfile, profile.imageID != nil {
            let reason = projection.configurationUnavailableReason(for: profile.id)
            let image = model.snapshot.images.first { $0.id == profile.imageID }
            if image?.family.coreFamily == .windows {
                windowsProfileNextStep(profile)
            } else {
            HStack(alignment: .top, spacing: StudioSpacing.small) {
                Image(systemName: reason == nil ? "checkmark.circle" : "exclamationmark.triangle")
                    .foregroundStyle(reason == nil ? StudioPalette.mint : StudioPalette.amber)
                VStack(alignment: .leading, spacing: 3) {
                    Text(reason == nil ? "Profile settings ready" : "\(profile.name) needs attention")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Text(reason ?? "The server verifies the complete client route before publication.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .help(reason ?? "Run Preflight to inspect the current network boot prerequisites.")
                }
                Spacer(minLength: 0)
                if reason != nil, image == nil || image?.readiness != .ready {
                    Button("Review Media", systemImage: "opticaldisc") {
                        if let imageID = profile.imageID { model.selectedImageIDs = [imageID] }
                        model.navigate(to: .images)
                    }
                    .accessibilityIdentifier("profiles.reviewMedia")
                } else if reason != nil {
                    Button("Edit Profile", systemImage: "pencil") {
                        if let core = coreProfile(profile) {
                            editorContext = StudioProfileEditorContext(profile: core)
                        }
                    }
                    .studioControlAvailability(profileContentOperationAvailability(profile, operation: "edit"))
                    .accessibilityIdentifier("profiles.resolveSettings")
                } else {
                    if image?.family.coreFamily == .windows {
                        Button("Try on a PC", systemImage: "laptopcomputer.and.arrow.down") {
                            profilePendingPCBoot = profile
                        }
                        .studioControlAvailability(model.physicalPCBootAvailability(profileID: profile.id))
                        .accessibilityIdentifier(StudioControlID.Profiles.control("tryOnPC", id: profile.id))
                    } else {
                        Button("Run Checks", systemImage: "checkmark.shield") {
                            model.navigate(to: .diagnostics)
                            model.runDiagnostics()
                        }
                        .studioControlAvailability(model.diagnosticsControlAvailability)
                        .accessibilityIdentifier("profiles.checkPublication")
                    }
                }
            }
            .buttonStyle(.borderless)
            .padding(StudioSpacing.medium)
            .background(StudioPalette.groupedSurface, in: RoundedRectangle(cornerRadius: StudioRadius.group))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("profiles.nextStep")
            }
        }
    }

    private func windowsProfileNextStep(_ profile: StudioBootProfile) -> some View {
        let image = model.snapshot.images.first { $0.id == profile.imageID }
        let step = StudioProfileWorkflowPresentation.windowsNextStep(
            profile: profile, image: image,
            current: model.physicalPCBootPresentation(profileID: profile.id)
        )
        return VStack(alignment: .leading, spacing: StudioSpacing.small) {
            Label(step.title, systemImage: step.action == .tryOnPC ? "checkmark.circle" : "info.circle")
                .font(.caption.weight(.semibold))
                .foregroundStyle(step.action == .tryOnPC ? StudioPalette.mint : StudioPalette.amber)
            Text(step.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            switch step.action {
            case .tryOnPC:
                Button("Try on a PC", systemImage: "laptopcomputer.and.arrow.down") { profilePendingPCBoot = profile }
                    .buttonStyle(.borderedProminent)
                    .studioControlAvailability(model.physicalPCBootAvailability(profileID: profile.id))
                    .accessibilityIdentifier(StudioControlID.Profiles.control("tryOnPC", id: profile.id))
            case .enableProfile:
                Button("Enable Profile", systemImage: "eye") { model.setProfileEnabled(profile.id, enabled: true) }
                    .studioControlAvailability(profileOperationAvailability(profile, enabledHelp: "Enable the saved profile for a PC installation."))
            case .prepareMedia:
                Button("Prepare ISO", systemImage: "opticaldisc") {
                    if let imageID = profile.imageID { model.selectedImageIDs = [imageID] }
                    model.navigate(to: .images)
                }
            case .editProfile:
                Button("Edit Profile", systemImage: "pencil") {
                    if let core = coreProfile(profile) { editorContext = StudioProfileEditorContext(profile: core) }
                }
                .studioControlAvailability(profileContentOperationAvailability(profile, operation: "edit"))
            case .selectNetwork:
                Button("Choose Ethernet", systemImage: "network") { model.navigate(to: .network) }
            case .refreshHelper:
                Button("Refresh Helper", systemImage: "arrow.clockwise") { model.reconcileServiceState() }
            case .regenerateToken:
                Button("Refresh Access", systemImage: "key.horizontal.fill") { model.regenerateWindowsSMBToken(for: profile.id) }
            case .stopServer:
                Button("Stop Server", systemImage: "stop.fill") { model.toggleServer() }
                    .disabled(!model.canToggleServer)
            case .wait:
                EmptyView()
            }
            Divider()
            let drivers = StudioProfileWorkflowPresentation.drivers(
                customization: profile.customization, sources: model.windowsDriverSources
            )
            Label(drivers.title, systemImage: drivers.isAttached ? "cpu.fill" : "cpu")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button(drivers.isAttached ? "Edit Driver Package…" : "Attach Drivers…", systemImage: "folder.badge.plus") {
                if let core = coreProfile(profile) { editorContext = StudioProfileEditorContext(profile: core) }
            }
            .studioControlAvailability(profileContentOperationAvailability(profile, operation: "edit"))
            .accessibilityIdentifier(StudioControlID.Profiles.control("editDrivers", id: profile.id))
        }
        .padding(StudioSpacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StudioPalette.groupedSurface, in: RoundedRectangle(cornerRadius: StudioRadius.group))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profiles.nextStep")
    }

    private func profileList(
        selection: Binding<UUID?>,
        projection: StudioBootMenuProjection?
    ) -> some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            HStack {
                Text("\(displayedProfiles.count) profiles").font(StudioTypography.caption.weight(.medium))
                Spacer()
                Text("Ordered for the client menu")
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
            }

            ScrollView {
                LazyVStack(spacing: 2) {
                ForEach(displayedProfiles) { profile in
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
            .overlay {
                if displayedProfiles.isEmpty {
                    ContentUnavailableView {
                        Label("No matching profiles", systemImage: "magnifyingglass")
                    } description: {
                        Text("Change the search or reset the state filter.")
                    } actions: {
                        Button("Reset Filters") {
                            searchText = ""
                            profileFilter = .all
                        }
                    }
                }
            }
        }
    }

    private func profileRow(
        _ profile: StudioBootProfile,
        selection: Binding<UUID?>,
        projection: StudioBootMenuProjection?
    ) -> some View {
        let isSelected = selection.wrappedValue == profile.id
        let visualState: StudioSidebarRowVisualState = isSelected
            ? .selected
            : hoveredProfileID == profile.id ? .hovered : .inactive

        return HStack(spacing: StudioSpacing.small) {
            Button {
                selection.wrappedValue = profile.id
            } label: {
                HStack(spacing: StudioSpacing.medium) {
                    profileIcon(profile)
                    profileDetails(profile, projection: projection)
                    Spacer(minLength: StudioSpacing.small)
                    if profile.imageID != nil,
                       let reason = projection?.configurationUnavailableReason(for: profile.id) {
                        Image(systemName: "exclamationmark.triangle")
                            .foregroundStyle(StudioPalette.amber)
                            .help(reason)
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
        .frame(minHeight: 44)
        .padding(.vertical, 6)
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
        projection: StudioBootMenuProjection?
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: StudioSpacing.small) {
                Text(profile.name)
                    .font(StudioTypography.groupTitle)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(profile.name)
                if profile.isDefault {
                    Image(systemName: "star.fill")
                        .font(.caption2)
                        .foregroundStyle(StudioPalette.cyan)
                        .help("Your preferred default is saved. The server validates the next published menu.")
                        .accessibilityLabel("Configured default")
                }
            }
            Text("\(profile.subtitle) · \(profile.installMode == .manual ? "Manual" : "Automated") · \(profile.firmwareDisplay)")
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func profileControls(
        _ profile: StudioBootProfile,
        projection: StudioBootMenuProjection?
    ) -> some View {
        let enablingFailure = profile.isEnabled
            ? nil
            : (projection?.configurationUnavailableReason(for: profile.id)
               ?? StudioProfileWorkflowPresentation.driverDeliveryBlockReason(
                   image: model.snapshot.images.first { $0.id == profile.imageID },
                   sourceMode: profile.windowsSMBMode, customization: profile.customization
               ))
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
                    enabledHelp: profile.isEnabled ? "Disable this profile." : "Enable this profile in your catalog. The server checks network boot eligibility before publication."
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
        projection: StudioBootMenuProjection?
    ) -> some View {
        let configurationFailure = projection?.configurationUnavailableReason(for: profile.id)
            ?? StudioProfileWorkflowPresentation.driverDeliveryBlockReason(
                image: model.snapshot.images.first { $0.id == profile.imageID },
                sourceMode: profile.windowsSMBMode, customization: profile.customization
            )
        let enablingFailure = profile.isEnabled ? nil : configurationFailure
        if !profile.isDefault {
            Button("Make Default", systemImage: "checkmark.circle") {
                model.makeDefaultProfile(profile.id)
            }
            .studioControlAvailability(
                profileOperationAvailability(
                    profile,
                    additionalFailure: configurationFailure,
                    enabledHelp: "Enable this profile and save it as your preferred default. The server checks network boot eligibility before publication."
                )
            )
            .accessibilityIdentifier(StudioControlID.Profiles.control("makeDefault", id: profile.id))
        }
        if isAuthenticatedWindowsSMBProfile(profile) {
            Button("Try on a PC…", systemImage: "laptopcomputer.and.arrow.down") {
                profilePendingPCBoot = profile
            }
            .studioControlAvailability(physicalPCBootControlAvailability(profile))
            .accessibilityIdentifier(StudioControlID.Profiles.control("tryOnPCMenu", id: profile.id))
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
                enabledHelp: profile.isEnabled ? "Disable this profile." : "Enable this profile in your catalog. The server checks network boot eligibility before publication."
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
            profilePendingDeletion = .init(profile)
        }
        .studioControlAvailability(profileContentOperationAvailability(profile, operation: "delete"))
        .accessibilityIdentifier(StudioControlID.Profiles.control("delete", id: profile.id))
    }

    private func bootMenuPreview(_ projection: StudioBootMenuProjection) -> some View {
        StudioBootMenuPreviewView()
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

    private func physicalPCBootControlAvailability(_ profile: StudioBootProfile) -> StudioControlAvailability {
        let availability = model.physicalPCBootAvailability(profileID: profile.id)
        guard availability.isEnabled else { return availability }
        if let reason = StudioProfileWorkflowPresentation.driverDeliveryBlockReason(
            image: model.snapshot.images.first { $0.id == profile.imageID },
            sourceMode: profile.windowsSMBMode, customization: profile.customization
        ) { return .disabled(reason) }
        return availability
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
            // New network profiles select the protected installer source.
            // Editing an existing profile retains its saved source choice.
            windowsSMBMode: .authenticatedSession,
            automatedInstall: mode == .automated
                ? StudioProfileEditorPolicy.automatedInstallReference(for: image)
                : nil,
            unattendedPayload: image.family.coreFamily == .windows
                ? .windowsUnattend(StudioProfileEditorPolicy.windowsDefaultUnattendConfiguration(imageName: image.presentationTitle))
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

struct StudioBootMenuPreviewView: View {
    @Environment(StudioAppModel.self) private var model
    @State private var menuPanel: StudioBootMenuPanel = .published

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                Picker("Client menu view", selection: $menuPanel) {
                    ForEach(StudioBootMenuPanel.allCases) { panel in
                        Text(panel.rawValue).tag(panel)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("profiles.menuPanel")

                switch menuPanel {
                case .published:
                    let presentation = model.presentedBootMenu
                    activeClientMenuCard(presentation)
                    if let catalogue = StudioBootCatalogueStatusSource.resolve(presentation.currentPublication) {
                        DisclosureGroup("Media cache status") {
                            StudioBootCatalogueStatusView(catalogue: catalogue)
                        }
                        .font(.caption)
                    }
                case .preview:
                    if let projection = model.bootProfilePlan {
                        nextEligiblePlanCard(projection)
                    } else {
                        Label("Refresh the catalog to preview the planned menu.", systemImage: "arrow.clockwise")
                    }
                }
            }
            .padding(StudioSpacing.large)
        }
    }

    private func activeClientMenuCard(_ presentation: StudioActiveBootMenuPresentation) -> some View {
        StudioSectionContainer {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(presentation.title)
                            .font(StudioTypography.groupTitle)
                            .accessibilityIdentifier("profiles.activeClientMenu.title")
                        if presentation.currentPublication != nil {
                            Text("Reported by the server")
                                .font(StudioTypography.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Image(systemName: presentation.state == .active ? "antenna.radiowaves.left.and.right" : "questionmark.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }

                Group {
                    if presentation.state == .unavailable {
                        Text(presentation.detail)
                    } else if presentation.state == .active {
                        Text("\(presentation.entries.count) published boot choice\(presentation.entries.count == 1 ? "" : "s")")
                    } else {
                        Text("The server has not reported a published menu. Run Preflight before starting a deployment.")
                    }
                }
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

                if presentation.entries.isEmpty {
                    Button("Open Network", systemImage: "network") { model.navigate(to: .network) }
                        .accessibilityIdentifier("profiles.openNetwork")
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
                        "Saved profile settings differ from the published menu. Check Network before deploying.",
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(StudioTypography.caption)
                    .foregroundStyle(StudioPalette.amber)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityIdentifier("profiles.activeClientMenu")
        .accessibilityElement(children: .contain)
    }

    private func nextEligiblePlanCard(_ projection: StudioBootMenuProjection) -> some View {
        let timeout = projection.entries.first(where: \.isDefault)?.profile.timeoutSeconds ?? 8
        return StudioSectionContainer {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Planned client menu").font(StudioTypography.groupTitle)
                        Text("Planned menu · updates after server publication")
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
                                Label("Server verification required", systemImage: "checkmark.shield")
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
                            ? "\(model.snapshot.profiles.filter(\.isEnabled).count) enabled in your catalog. The server confirms eligible entries when it publishes."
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
                        ? "The server offers only entries verified for each client's firmware. Changes take effect after the server publishes a new menu."
                        : model.profileEditingHelp,
                    systemImage: "checkmark.shield"
                )
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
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
    // Configuration permits editing local intent; publication adds client
    // qualification. Never use publication-only reasons to lock these actions.
    var configurationUnavailableReasons: [UUID: String] = [:]
    var effectiveDefaultProfileID: UUID?

    func unavailableReason(for profileID: UUID) -> String? {
        unavailableReasons[profileID]
    }

    func configurationUnavailableReason(for profileID: UUID) -> String? {
        configurationUnavailableReasons[profileID]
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
    static func publicationExplanation(_ detail: String) -> String {
        let explanations: [(PXECore.BootClientPublicationBlockReason, String)] = [
            (.ubuntuQ0Q1EvidenceRequired,
             "Ubuntu network boot requires a verified complete client route. The server checks this before offering the image to PCs. Review Boot Profiles and Preflight for the current result."),
            (.windowsQ2EvidenceRequired,
             "Windows network boot requires a verified Windows PE boot and installer connection. The server checks this before offering the image to PCs. Review Boot Profiles and Preflight for the current result."),
            (.familyQualificationEvidenceRequired,
             "The server checks this image's complete network boot route before offering it to PCs. Review Boot Profiles and Preflight for the current result."),
        ]
        return explanations.reduce(detail) { result, explanation in
            result.replacingOccurrences(of: explanation.0.serviceMessage, with: explanation.1)
        }
    }

    /// Local enabled/default intent can be saved once media and profile
    /// configuration are valid. Client qualification is checked separately
    /// when the service publishes the network menu.
    static func configurationUnavailableReason(
        for profile: StudioBootProfile,
        images: [StudioBootImage]
    ) -> String? {
        let imagesByID = images.reduce(into: [UUID: StudioBootImage]()) {
            $0[$1.id] = $1
        }
        return configurationUnavailableReason(for: profile, imagesByID: imagesByID)
    }

    static func projection(
        profiles: [StudioBootProfile],
        images: [StudioBootImage]
    ) -> StudioBootMenuProjection {
        let imagesByID = images.reduce(into: [UUID: StudioBootImage]()) {
            $0[$1.id] = $1
        }
        var configurationUnavailableReasons: [UUID: String] = [:]
        let unavailableReasons = profiles.reduce(into: [UUID: String]()) { result, profile in
            let configurationReason = configurationUnavailableReason(for: profile, imagesByID: imagesByID)
            if let configurationReason {
                configurationUnavailableReasons[profile.id] = configurationReason
            }
            if let reason = publicationUnavailableReason(
                for: profile,
                imagesByID: imagesByID,
                configurationReason: configurationReason
            ) {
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
            configurationUnavailableReasons: configurationUnavailableReasons,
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
        return publicationUnavailableReason(
            for: profile,
            imagesByID: imagesByID,
            configurationReason: configurationUnavailableReason(for: profile, imagesByID: imagesByID)
        )
    }

    private static func publicationUnavailableReason(
        for profile: StudioBootProfile,
        imagesByID: [UUID: StudioBootImage],
        configurationReason: String?
    ) -> String? {
        if let configurationReason { return configurationReason }
        guard let imageID = profile.imageID, let image = imagesByID[imageID] else { return nil }
        return PXECore.BootClientPublicationPolicy.blockReason(for: image.family.coreFamily)?.serviceMessage
    }

    private static func configurationUnavailableReason(
        for profile: StudioBootProfile,
        imagesByID: [UUID: StudioBootImage]
    ) -> String? {
        if let automationReason = StudioProfileEditorPolicy.automationUnavailableReason(for: profile) {
            return automationReason
        }
        guard profile.customScript == nil else {
            return "Custom iPXE scripts are not enabled in the production client menu."
        }
        guard profile.windowsSMBMode != .guestLabNonQualifying else {
            return "Guest SMB profiles can be saved only as disabled drafts. Choose protected SMB or local media before enabling this profile."
        }
        guard let imageID = profile.imageID,
              let image = imagesByID[imageID] else {
            return "The profile does not resolve to a current boot image."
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

private struct StudioPhysicalPCBootSheet: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let profileID: UUID

    private var availability: StudioControlAvailability {
        model.physicalPCBootAvailability(profileID: profileID)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.large) {
            Label("Try on a PC", systemImage: "laptopcomputer.and.arrow.down")
                .font(.title2.weight(.semibold))
            Text(model.snapshot.profiles.first(where: { $0.id == profileID })?.name ?? "Windows installation")
                .font(.headline)

            GroupBox {
                VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                    Label("\(model.interfaceName) · \(model.serverAddress)", systemImage: "network")
                        .font(.body.monospaced())
                    Text("Connect the PC to the same wired network. After starting, choose IPv4 network boot on the PC and select this profile from its menu.")
                        .fixedSize(horizontal: false, vertical: true)
                    Text("IPXease detects the PC and prepares its protected Windows source when you select the profile. Preflight runs before the server starts.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Label("Windows Setup stays interactive. You choose the target disk on the PC.", systemImage: "cursorarrow.click")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Text("This starts one profile for a first hardware test, for up to four hours. Compatibility is confirmed by the result on your PC. Stop Server closes the installation source and network services.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if !availability.isEnabled {
                Label(availability.help, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(StudioPalette.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier(StudioControlID.PhysicalPC.cancel)
                Spacer()
                Button("Start Network Installation", systemImage: "play.fill") {
                    if model.startPhysicalPCBoot(profileID: profileID) { dismiss() }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .studioControlAvailability(availability)
                .accessibilityIdentifier(StudioControlID.PhysicalPC.start)
            }
        }
        .padding(StudioSpacing.xLarge)
        .frame(width: 520)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(StudioControlID.PhysicalPC.sheet)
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
        // Only seed defaults that fit the customization contract. Keep the
        // complete inspected list on the image for search and Setup choices.
        var edition = image.edition ?? assessment?.suggestedEdition
        if deterministicFamily == .windows, (edition?.utf8.count ?? 0) > 255 { edition = nil }
        let facts = image.metadata.keys.sorted().compactMap { key -> PXECore.BootMetadataFact? in
            guard let value = image.metadata[key], !value.isEmpty else { return nil }
            if deterministicFamily == .windows {
                if key == "windows.editionUTF8Lengths" { return nil }
                if key == "windows.editions", value.utf8.count > 4_096 { return nil }
            }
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
            edition: edition,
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

    /// Ordinary drafts keep compatibility changes opt-in. Qualification-only
    /// defaults remain in the explicitly named lab helper below.
    static func windowsDefaultUnattendConfiguration(
        imageName: String? = nil
    ) -> PXECore.WindowsUnattendConfiguration {
        PXECore.WindowsUnattendConfiguration(
            imageName: imageName ?? "Windows 11 IoT Enterprise LTSC 2024",
            localAccountUsername: "Admin",
            localAccountFullName: "Administrator",
            localAccountPassword: "",
            autoLogon: false,
            compatibilityOverrides: PXECore.WindowsCompatibilityOverrides(),
            firstLogonCommands: []
        )
    }

    static func applyWindowsCompatibilityOverride(
        _ keyPath: WritableKeyPath<PXECore.WindowsCompatibilityOverrides, Bool>,
        enabled: Bool,
        to configuration: inout PXECore.WindowsUnattendConfiguration
    ) {
        var overrides = configuration.compatibilityOverrides
            ?? PXECore.WindowsCompatibilityOverrides()
        overrides[keyPath: keyPath] = enabled
        configuration.compatibilityOverrides = overrides
    }

    static func isWindowsProductKeyRequested(
        in configuration: PXECore.WindowsUnattendConfiguration
    ) -> Bool {
        configuration.productKey != nil
    }

    static func isValidWindowsProductKey(_ productKey: String?) -> Bool {
        guard let productKey else { return true }
        let compact = productKey
            .replacingOccurrences(of: "-", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        return compact.count == 25 && compact.allSatisfy { $0.isNumber || ("A"..."Z").contains($0) }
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
                        windowsDefaultUnattendConfiguration(imageName: imageName)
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
                    windowsDefaultUnattendConfiguration(imageName: imageName)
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
    @Binding var assetPathsText: String
    @Binding var driverSourceText: String
    let image: StudioBootImage?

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
            if image?.family.coreFamily != .windows {
                TextField("Driver source ID (optional)", text: $driverSourceText)
                    .accessibilityIdentifier(StudioControlID.Profiles.Editor.Customization.driverSourceID)
            }
        } header: {
            Text("Source, firmware, and drivers")
        } footer: {
            Text("Driver association is an exact catalog identity, not a vendor or generation label. The referenced source remains read-only.")
        }

        Section {
            TextEditor(text: $assetPathsText)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 90)
                .accessibilityLabel("Boot asset paths")
                .accessibilityIdentifier(StudioControlID.Profiles.Editor.Customization.assetPaths)
            if draft.assets.isEmpty {
                Text("No existing asset records.")
                    .foregroundStyle(.secondary)
            } else {
                Text("Existing asset records")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
            Text("One relative asset path per line. Save applies path changes; unchanged asset records are preserved. Recipe drafts are never equivalent to a verified recipe pack.")
        }

        Section("Current image checks") {
            let review = StudioProfileWorkflowPresentation.authorityReview(image: image, customization: draft)
            if let readiness = review.readiness {
                Label("Image readiness: \(readiness.rawValue)", systemImage: readiness.symbol)
                    .foregroundStyle(StudioPalette.readinessColor(readiness))
            }
            Text(review.currentDetail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            let displayNotes = review.savedNotes
            if !displayNotes.isEmpty || !draft.warnings.isEmpty {
                DisclosureGroup("Earlier draft notes (\(displayNotes.count + draft.warnings.count))") {
                    Text("These notes were saved with this draft. Current image checks above determine its preparation status.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(Array(displayNotes.enumerated()), id: \.offset) { _, reason in
                        Text(reason).font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(Array(draft.warnings.enumerated()), id: \.offset) { _, warning in
                        Text(warning).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("profiles.editor.review.savedNotes")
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

enum StudioProfileEditorPersistencePresentation {
    static func failureMessage(blockingReason: String?) -> String {
        blockingReason ?? "The profile could not be saved. Your draft remains open; try again."
    }
}

struct StudioProfileEditor: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var profile: PXECore.BootProfile
    @State private var argumentsText: String
    @State private var customScriptDraftEnabled: Bool
    @State private var customScriptText: String
    @State private var customization: PXECore.BootInstallCustomizationProfile
    @State private var assetPathsText: String
    @State private var driverSourceText: String
    @State private var windowsPasswordEnabled: Bool
    @State private var windowsSetupNotice: String?
    @State private var isSaving = false
    @State private var persistenceError: String?
    @State private var isShowingDriverPicker = false
    @State private var driverImportTask: Task<Void, Never>?
    @State private var driverImportFailure: String?
    let images: [StudioBootImage]
    let saveControlAvailability: @MainActor (UUID) -> StudioControlAvailability
    let onSave: (PXECore.BootProfile, @escaping (Bool, String?) -> Void) -> Void

    init(
        profile: PXECore.BootProfile,
        images: [StudioBootImage],
        saveControlAvailability: @escaping @MainActor (UUID) -> StudioControlAvailability,
        onSave: @escaping (PXECore.BootProfile, @escaping (Bool, String?) -> Void) -> Void
    ) {
        _profile = State(initialValue: profile)
        _argumentsText = State(initialValue: profile.kernelArguments.joined(separator: "\n"))
        _customScriptDraftEnabled = State(initialValue: profile.customScript != nil)
        _customScriptText = State(initialValue: profile.customScript ?? "")
        self.images = images
        self.saveControlAvailability = saveControlAvailability
        self.onSave = onSave
        let customization = profile.customization
            ?? StudioProfileEditorPolicy.customizationDraft(for: images.first { $0.id == profile.imageID })
        _customization = State(initialValue: customization)
        _assetPathsText = State(initialValue: customization.assets.map { $0.relativePath.rawValue }.joined(separator: "\n"))
        _driverSourceText = State(initialValue: customization.driverSourceID?.uuidString ?? "")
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
                return "AI suggests \(recommendation.displayName). The choice is pre-filled for review, but Automated unlocks only after import confirms the exact signed recipe and bundle hashes."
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
        return StudioProfileEditorPolicy.windowsDefaultUnattendConfiguration(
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
                StudioProfileEditorPolicy.applyWindowsCompatibilityOverride(
                    keyPath, enabled: enabled, to: &configuration
                )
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
        StudioProfileEditorPolicy.isWindowsProductKeyRequested(in: windowsConfiguration())
    }

    private var windowsProductKeyIsValid: Bool {
        StudioProfileEditorPolicy.isValidWindowsProductKey(windowsConfiguration().productKey)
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

    private var windowsSetupEditInProgress: Bool {
        isSaving || driverImportTask != nil || isShowingDriverPicker
            || model.isAddingWindowsDriverSource || model.isImporting || model.isPreparingReferencedImage
    }

    private func chooseWindowsSetup(
        _ choice: StudioWindowsSetupSelection.Choice, from selection: StudioWindowsSetupSelection
    ) {
        var draft = profile
        guard !windowsSetupEditInProgress, selection.apply(
            choice, to: &draft,
            current: model.windowsSetupSource(for: profile.imageID),
            defaults: { windowsConfiguration() }
        ) else {
            windowsSetupNotice = "The image or draft changed. Check the current settings and choose again."
            return
        }
        profile.unattendedPayload = draft.unattendedPayload
        windowsSetupNotice = nil
    }

    @ViewBuilder
    private var windowsSourceOptions: some View {
        let settings = windowsConfiguration()
        let selection = StudioWindowsSetupSelection(
            source: model.windowsSetupSource(for: profile.imageID), profile: profile
        )
        VStack(alignment: .leading, spacing: 8) {
            if profile.installMode == .automated {
                Text("Windows edition").font(.headline)
                Text(verbatim: settings.imageName.isEmpty ? "No edition selected" : settings.imageName)
                    .fixedSize(horizontal: false, vertical: true)
                if let selection, !selection.source.editions.isEmpty {
                    let editions = selection.source.editions
                    Menu("Choose Edition") {
                        ForEach(editions.indices, id: \.self) { index in
                            Button {
                                chooseWindowsSetup(.edition(index), from: selection)
                            } label: {
                                Text(verbatim: editions[index])
                            }
                            .disabled(editions[index].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    .disabled(windowsSetupEditInProgress)
                    .accessibilityValue(Text(verbatim: settings.imageName))
                    .accessibilityIdentifier(StudioControlID.Profiles.Editor.Windows.edition)
                }
            }

            Text("Setup display language").font(.headline)
            Text(verbatim: settings.uiLanguage.isEmpty ? "No language selected" : settings.uiLanguage)
                .fixedSize(horizontal: false, vertical: true)
            if let selection, let language = selection.source.language {
                if language.caseInsensitiveCompare(settings.uiLanguage) != .orderedSame {
                    Button("Use \(language) from the ISO") {
                        chooseWindowsSetup(.displayLanguage, from: selection)
                    }
                    .disabled(windowsSetupEditInProgress)
                    .accessibilityIdentifier(StudioControlID.Profiles.Editor.Windows.useImageLanguage)
                }
            } else {
                Text("Refresh status and check that the prepared Windows ISO has an inspected language.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Both Manual and Unattended use this language. Changing it keeps the keyboard and regional settings.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let windowsSetupNotice {
                Label(windowsSetupNotice, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(StudioPalette.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var windowsSetupOptionsSection: some View {
        if selectedImageFamily == .windows {
            GroupBox {
                VStack(alignment: .leading, spacing: 14) {
                    windowsSourceOptions
                    Divider()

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
                            ? "This password belongs to the Windows login account. Network source access is managed separately."
                            : "This local account uses a blank password; IPXease never uses it as an SMB credential.",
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
                        "Compatibility options apply to both manual and unattended Windows installation. Network installation also requires a protected source under Windows source access.",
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
        let currentSaveAvailability = saveAvailability

        return NavigationStack {
            Form {
                if !isSaving, let reason = currentSaveAvailability.disabledReason {
                    Section("Before saving") {
                        Label(reason, systemImage: "info.circle")
                            .foregroundStyle(StudioPalette.amber)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier(StudioControlID.Profiles.Editor.saveBlocker)
                    }
                }

                Section("Profile") {
                    TextField("Name", text: $profile.name)
                        .accessibilityIdentifier(StudioControlID.Profiles.Editor.name)
                    Picker("Boot image", selection: $profile.imageID) {
                        ForEach(images) { image in
                            Text(image.presentationTitle)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .tag(image.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .accessibilityIdentifier(StudioControlID.Profiles.Editor.image)
                    if let selectedImage {
                        Text(selectedImage.metadataSummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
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

                if selectedImageFamily == .windows {
                    windowsDriverSection
                }

                StudioCustomizationDraftSections(
                    draft: $customization,
                    assetPathsText: $assetPathsText,
                    driverSourceText: $driverSourceText,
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
                            ? "Unattended uses this profile’s settings. The server verifies publication separately."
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
                                    ? "Local installer: Setup remains interactive and requires the ISO attached to the PC or VM."
                                    : "Network installer: Setup remains interactive and IPXease supplies a protected installation source.")
                                : "The client opens the validated interactive installer, live environment, or recovery flow.",
                            systemImage: "person.crop.circle"
                        )
                        .foregroundStyle(.secondary)
                    } else if let review = StudioProfileWorkflowPresentation.windowsUnattendedReview(
                        image: model.snapshot.images.first(where: { $0.id == profile.imageID }),
                        mode: profile.installMode, payload: profile.unattendedPayload
                    ) {
                        Label(review, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(StudioPalette.amber)
                            .fixedSize(horizontal: false, vertical: true)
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
                                "AI recommends \(recommendation.displayName)",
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
                    Text("Unattended options are available for supported imported media. Client publication is verified separately, and IPXease never silently falls back to Manual.")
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
                                        Label("Network installer selected: IPXease manages protected source access for each PC.", systemImage: "checkmark.shield.fill")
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
                                                ? "Guest access is a disabled lab draft and cannot be offered to network clients."
                                                : "Local installer: attach the Windows ISO directly to the PC or VM before booting this profile.",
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
                                            "IPXease creates temporary access credentials when the PC connects.",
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
                        Text("Choose Provider-managed authenticated SMB to install over the network. Local source requires the ISO attached directly to the PC or VM. Windows login settings are separate from installation-source access.")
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
                            "You can save this script for later editing. Running custom scripts from the boot menu is not available yet.",
                            systemImage: "lock.trianglebadge.exclamationmark"
                        )
                        .foregroundStyle(StudioPalette.amber)
                    }
                } header: {
                    Text("Custom boot")
                } footer: {
                    Text("Custom scripts are saved as disabled drafts and stay out of the client boot menu.")
                }

                if let persistenceError {
                    Section {
                        Label(persistenceError, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(StudioPalette.amber)
                            .accessibilityIdentifier(StudioControlID.Profiles.Editor.saveError)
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
                        let availability = saveAvailability
                        guard availability.isEnabled else {
                            persistenceError = availability.disabledReason
                            return
                        }
                        do {
                            profile = try profileForPersistence()
                        } catch {
                            persistenceError = error.localizedDescription
                            return
                        }
                        persistenceError = nil
                        isSaving = true
                        onSave(profile) { succeeded, blockingReason in
                            isSaving = false
                            if succeeded {
                                dismiss()
                            } else {
                                persistenceError = StudioProfileEditorPersistencePresentation.failureMessage(
                                    blockingReason: blockingReason
                                )
                            }
                        }
                    }
                    .studioControlAvailability(currentSaveAvailability)
                    .accessibilityIdentifier(StudioControlID.Profiles.Editor.save)
                }
            }
            .onChange(of: profile.installMode) { _, _ in windowsSetupNotice = nil }
            .onChange(of: profile.imageID) { _, imageID in
                windowsSetupNotice = nil
                guard let image = images.first(where: { $0.id == imageID }) else { return }
                StudioProfileDraftRules.selectImage(
                    image,
                    profile: &profile,
                    windowsPasswordRequested: &windowsPasswordEnabled
                )
                customization = profile.customization
                    ?? StudioProfileEditorPolicy.customizationDraft(for: image)
                assetPathsText = customization.assets.map { $0.relativePath.rawValue }.joined(separator: "\n")
                driverSourceText = customization.driverSourceID?.uuidString ?? ""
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
        // Native sheet chrome sits outside this scrolling viewport. Leave room
        // for its title and persistent Cancel/Save actions at the minimum window.
        .frame(
            minWidth: 720, idealWidth: 760, maxWidth: 840,
            minHeight: 420, idealHeight: 480, maxHeight: 500
        )
        .interactiveDismissDisabled(isSaving)
        .fileImporter(
            isPresented: $isShowingDriverPicker,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first { prepareDriverPackage(url) }
            case .failure(let error):
                driverImportFailure = error.localizedDescription
            }
        }
        .onDisappear { driverImportTask?.cancel() }
    }

    private func prepareDriverPackage(_ url: URL) {
        guard driverImportTask == nil else { return }
        let admittedImageID = profile.imageID
        driverImportFailure = nil
        driverImportTask = Task { @MainActor in
            defer { driverImportTask = nil }
            do {
                let reference = try await model.importWindowsDriverPayload(from: url)
                try Task.checkCancellation()
                guard profile.imageID == admittedImageID, selectedImageFamily == .windows else { return }
                customization.windowsDriverPayload = reference
                customization.driverSourceID = reference.sourceID
                driverSourceText = reference.sourceID.uuidString
            } catch is CancellationError {
                return
            } catch {
                driverImportFailure = error.localizedDescription
            }
        }
    }

    private func reviewExtractedDriverPackage(_ handoff: StudioExtractedDriverPackageHandoff) {
        guard driverImportTask == nil else { return }
        let admittedIdentity = extractedDriverPackageDraftIdentity
        let admittedDraft: PXECore.BootProfile
        do { admittedDraft = try admittedIdentity.materialized(at: Date()) }
        catch { driverImportFailure = error.localizedDescription; return }
        guard let admittedCustomization = admittedDraft.customization,
              handoff.matchesCurrentBindings(snapshot: model.snapshot, draft: admittedDraft) else {
            driverImportFailure = "The saved profile or image changed. Review the extracted package again from Drivers."
            return
        }
        driverImportFailure = nil
        driverImportTask = Task { @MainActor in
            defer { driverImportTask = nil }
            do {
                let reference = try await model.importExtractedWindowsDriverPayload(handoff)
                try Task.checkCancellation()
                guard model.pendingExtractedDriverPackageHandoff?.id == handoff.id,
                      handoff.matchesCurrentBindings(snapshot: model.snapshot, draft: admittedDraft),
                      extractedDriverPackageDraftIdentity == admittedIdentity else {
                    throw WindowsServicingError.sourceChanged
                }
                // Keep the asset identities created by the single admitted
                // materialization; Save will reuse them for untouched paths.
                customization = admittedCustomization
                customization.windowsDriverPayload = reference
                customization.driverSourceID = reference.sourceID
                driverSourceText = reference.sourceID.uuidString
                model.dismissExtractedDriverPackageHandoff(handoff.id)
            } catch is CancellationError { return }
            catch { driverImportFailure = error.localizedDescription }
        }
    }

    private var windowsDriverSection: some View {
        let info = StudioProfileWorkflowPresentation.drivers(
            customization: customization, sources: model.windowsDriverSources
        )
        let requirement = StudioProfileWorkflowPresentation.driverDeliveryRequirement(
            image: selectedImage, sourceMode: profile.windowsSMBMode
        )
        let blocked = StudioProfileWorkflowPresentation.driverDeliveryBlockReason(
            image: selectedImage, sourceMode: profile.windowsSMBMode, customization: customization
        )
        return Section("Windows drivers") {
            if let handoff = model.pendingExtractedDriverPackageHandoff, handoff.savedProfile.id == profile.id {
                Text("Prepared extracted package: \(handoff.selection.infRelativePath)")
                    .font(.body.weight(.medium))
                Text("Review the exact retained closure before attaching it to this unsaved draft. Save and Enable remain separate; extraction does not establish signed-driver or hardware compatibility.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Review Prepared Driver Package", systemImage: "checklist") { reviewExtractedDriverPackage(handoff) }
                    .disabled(driverImportTask != nil || isSaving)
                    .accessibilityIdentifier("profiles.editor.windows.reviewExtractedPackage")
                Button("Dismiss Prepared Package", role: .cancel) { model.dismissExtractedDriverPackageHandoff(handoff.id) }
                    .disabled(driverImportTask != nil || isSaving)
                    .accessibilityIdentifier("profiles.editor.windows.dismissExtractedPackage")
            }
            Label(info.title, systemImage: info.isAttached ? "cpu.fill" : "cpu")
            Text(info.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if customization.windowsDriverPayload != nil {
                Button("Remove Driver Package", systemImage: "minus.circle") {
                    customization.windowsDriverPayload = nil
                    customization.driverSourceID = nil
                    driverSourceText = ""
                    driverImportFailure = nil
                }
                .accessibilityIdentifier(StudioControlID.Profiles.Editor.Windows.removeDrivers)
            }
            Button(driverImportTask == nil ? "Choose Driver Package Folder…" : "Preparing Drivers…", systemImage: "folder.badge.plus") {
                isShowingDriverPicker = true
            }
            .disabled(driverImportTask != nil || model.isAddingWindowsDriverSource
                      || model.isRefreshingWindowsDriverSources || (profile.isEnabled && requirement != nil))
            .accessibilityIdentifier(StudioControlID.Profiles.Editor.Windows.chooseDrivers)
            Text("Choose the extracted x64 package folder. For Intel VMD, choose the VMD folder containing iaStorVD.inf and its companion files. Save attaches the prepared package to this profile.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let reason = blocked ?? (profile.isEnabled ? requirement : nil) {
                Label(reason, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(StudioPalette.amber)
                    .fixedSize(horizontal: false, vertical: true)
                Text("You can remove the package or disable this profile to retain it as a draft.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let driverImportFailure {
                Label(driverImportFailure, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(StudioPalette.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task { await model.refreshWindowsDriverSources() }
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
        if !profile.isEnabled, let reason = StudioProfileWorkflowPresentation.driverDeliveryBlockReason(
            image: selectedImage, sourceMode: profile.windowsSMBMode, customization: customization
        ) { return .disabled(reason) }
        return StudioProfileDraftRules.enabledControlAvailability(
            for: profile, image: selectedImage,
            automationUnavailableReason: automationUnavailableReason, isSaving: isSaving
        )
    }

    private var defaultEntryAvailability: StudioControlAvailability {
        if isSaving { return .disabled("Wait for the profile save to finish.") }
        guard profile.isEnabled else {
            return .disabled("Enable this profile before making it the default client entry.")
        }
        if let reason = StudioProfileWorkflowPresentation.driverDeliveryBlockReason(
            image: selectedImage, sourceMode: profile.windowsSMBMode, customization: customization
        ) { return .disabled(reason) }
        if let automationUnavailableReason { return .disabled(automationUnavailableReason) }
        if profile.windowsSMBMode == .guestLabNonQualifying {
            return .disabled("A guest-SMB lab draft cannot become the default client entry.")
        }
        return .enabled("Save this enabled profile as your preferred default. The server checks network boot eligibility before publication.")
    }

    private func firmwareAvailability(
        _ mode: PXECore.FirmwareMode
    ) -> StudioControlAvailability {
        StudioProfileDraftRules.firmwareControlAvailability(
            mode, for: profile, image: selectedImage,
            isSaving: isSaving, modeLabel: firmwareLabel(mode)
        )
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
        if driverImportTask != nil {
            return .disabled("Wait for the selected driver package to finish preparing before changing another field.")
        }
        return isSaving
            ? .disabled("Wait for the profile save to finish before changing another field.")
            : .enabled("Edit this local profile draft. Changes take effect only after Save succeeds.")
    }

    private var saveAvailability: StudioControlAvailability {
        if driverImportTask != nil { return .disabled("Wait for the selected driver package to finish preparing before saving.") }
        if isSaving { return .disabled("The profile save is already in progress.") }
        if profile.isEnabled, let reason = StudioProfileWorkflowPresentation.driverDeliveryBlockReason(
            image: selectedImage, sourceMode: profile.windowsSMBMode, customization: customization
        ) { return .disabled(reason) }
        let persistenceAvailability = saveControlAvailability(profile.id)
        guard persistenceAvailability.isEnabled else { return persistenceAvailability }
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
        if selectedImageFamily == .windows,
           windowsPasswordEnabled, windowsConfiguration().localAccountPassword.isEmpty {
            return .disabled("Enter the requested local-account password or turn off password creation.")
        }
        if selectedImageFamily == .windows, windowsProductKeyEnabled, !windowsProductKeyIsValid {
            return .disabled("Enter a valid Windows product key or turn off product-key entry.")
        }
        if selectedImageFamily == .windows, windowsPostInstallEnabled,
           windowsPostInstallCommand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .disabled("Enter the requested post-install command or turn off that step.")
        }
        if profile.windowsSMBMode == .guestLabNonQualifying, profile.isEnabled {
            return .disabled("Guest SMB is a non-qualifying lab draft and cannot be saved as enabled.")
        }
        if !installModeCanPersist {
            return .disabled("Resolve the selected installation-mode requirements before saving.")
        }
        do {
            _ = try profileForPersistence()
        } catch {
            return .disabled(error.localizedDescription)
        }
        return persistenceAvailability
    }

    private var extractedDriverPackageDraftIdentity: StudioExtractedDriverPackageDraftIdentity {
        .init(profile: profile, image: selectedImage, argumentsText: argumentsText,
            customScriptDraftEnabled: customScriptDraftEnabled, customScriptText: customScriptText,
            customization: customization, assetPathsText: assetPathsText, driverSourceText: driverSourceText,
            windowsPasswordRequested: windowsPasswordEnabled)
    }

    private func profileForPersistence(at reviewDate: Date = Date()) throws -> PXECore.BootProfile {
        try StudioProfileDraftRules.profileForPersistence(
            profile,
            image: selectedImage,
            argumentsText: argumentsText,
            customScriptDraftEnabled: customScriptDraftEnabled,
            customScriptText: customScriptText,
            customization: customization,
            assetPathsText: assetPathsText,
            driverSourceText: driverSourceText,
            windowsPasswordRequested: windowsPasswordEnabled,
            updatedAt: reviewDate
        )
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
    @State private var isShowingPCBoot = false
    let profile: StudioBootProfile

    private var image: StudioBootImage? {
        guard let imageID = profile.imageID else { return nil }
        return model.snapshot.images.first { $0.id == imageID }
    }

    var body: some View {
        if let projection = model.bootProfilePlan {
            profileDetails(projection)
        } else {
            StudioNotice(
                title: profile.name,
                detail: "Refresh the catalog to review the saved installation settings.",
                symbol: "arrow.clockwise", tint: StudioPalette.indigo
            )
            .padding(StudioSpacing.xLarge)
        }
    }

    private func profileDetails(_ projection: StudioBootMenuProjection) -> some View {
        let publicationFailure = projection.unavailableReason(for: profile.id)

        return ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                Label(profile.name, systemImage: profile.imageID == nil ? "internaldrive.fill" : "rectangle.stack.fill")
                    .font(StudioTypography.sectionTitle)
                    .foregroundStyle(StudioPalette.cyan)
                Text(profile.subtitle).font(StudioTypography.caption).foregroundStyle(.secondary)
                StudioStatusPill(
                    text: profile.isEnabled ? "Enabled" : "Disabled",
                    symbol: profile.isEnabled ? "eye.fill" : "eye.slash.fill",
                    color: profile.isEnabled ? StudioPalette.mint : .secondary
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
                if profile.automatedInstall != nil,
                   let review = StudioProfileWorkflowPresentation.windowsUnattendedReview(
                       image: image, mode: profile.installMode, payload: profile.unattendedPayload
                   ) {
                    StudioNotice(
                        title: "Review unattended Windows Setup", detail: review,
                        symbol: "exclamationmark.triangle.fill", tint: StudioPalette.amber
                    )
                } else if profile.installMode == .automated {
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
                if image?.family.coreFamily == .windows, profile.installMode == .manual {
                    let nextStep = StudioProfileWorkflowPresentation.windowsNextStep(
                        profile: profile, image: image,
                        current: model.physicalPCBootPresentation(profileID: profile.id)
                    )
                    StudioNotice(
                        title: nextStep.title,
                        detail: nextStep.detail,
                        symbol: nextStep.action == .tryOnPC ? "desktopcomputer" : "arrow.right.circle",
                        tint: nextStep.action == .tryOnPC ? StudioPalette.mint : StudioPalette.amber
                    )
                    if nextStep.action == .tryOnPC {
                        Button("Try on a PC", systemImage: "desktopcomputer") { isShowingPCBoot = true }
                            .buttonStyle(.borderedProminent)
                            .tint(StudioPalette.activeBlue)
                            .studioControlAvailability(model.physicalPCBootAvailability(profileID: profile.id))
                            .accessibilityIdentifier(StudioControlID.Profiles.control("tryOnPCInspector", id: profile.id))
                    } else {
                        Button("Open Boot Profiles", systemImage: "rectangle.stack") {
                            model.selectedProfileID = profile.id
                            model.navigate(to: .profiles)
                        }
                    }
                } else if let publicationFailure {
                    StudioNotice(
                        title: "Server verifies network boot",
                        detail: StudioBootMenuPresentation.publicationExplanation(publicationFailure),
                        symbol: "checkmark.circle.badge.questionmark",
                        tint: StudioPalette.amber
                    )
                    Button("Run Preflight Checks", systemImage: "checkmark.shield") {
                        model.navigate(to: .diagnostics)
                        model.runDiagnostics()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(StudioPalette.activeBlue)
                    .studioControlAvailability(StudioControlAvailability(
                        isEnabled: model.canRunDiagnostics,
                        enabledHelp: "Check the connection, interface, media, and network boot prerequisites.",
                        disabledReason: model.diagnosticsActionHelp
                    ))
                    .accessibilityIdentifier(StudioControlID.Profiles.control("runPreflight", id: profile.id))
                }
                StudioPropertyRow(title: "Image", value: image?.name ?? (profile.imageID == nil ? "Local disk" : "Missing"))
                StudioPropertyRow(title: "Image readiness", value: image?.readiness.rawValue ?? (profile.imageID == nil ? "Built in" : "Unavailable"))
                if image?.family.coreFamily == .windows {
                    let drivers = StudioProfileWorkflowPresentation.drivers(
                        customization: profile.customization, sources: model.windowsDriverSources
                    )
                    StudioPropertyRow(title: "Windows drivers", value: drivers.title)
                    Text(drivers.detail).font(.caption).foregroundStyle(.secondary)
                }
                StudioNotice(
                    title: "Saved profile settings",
                    detail: "Enabled and default choices are saved in your catalog. The server verifies compatibility before offering the profile to network clients.",
                    symbol: "checkmark.shield.fill",
                    tint: StudioPalette.indigo
                )
                if !profile.isDefault {
                    Button("Make Default") { model.makeDefaultProfile(profile.id) }
                        .studioControlAvailability(makeDefaultAvailability)
                        .accessibilityIdentifier(StudioControlID.Profiles.control("makeDefault", id: profile.id))
                }
            }
            .padding(StudioSpacing.xLarge)
        }
        .sheet(isPresented: $isShowingPCBoot) {
            StudioPhysicalPCBootSheet(profileID: profile.id)
        }
    }

    private var makeDefaultAvailability: StudioControlAvailability {
        if model.isProfileOperationRunning(profile.id) {
            return .disabled("Wait for the current operation on this profile to finish.")
        }
        if model.isProfileOrderRunning {
            return .disabled("Wait for the client-menu order update to finish.")
        }
        if let reason = StudioBootMenuPresentation.configurationUnavailableReason(
            for: profile, images: model.snapshot.images
        ) { return .disabled(reason) }
        if let reason = StudioProfileWorkflowPresentation.driverDeliveryBlockReason(
            image: image, sourceMode: profile.windowsSMBMode, customization: profile.customization
        ) { return .disabled(reason) }
        if !model.canEditProfiles { return .disabled(model.profileEditingHelp) }
        return .enabled("Enable this profile and save it as your preferred default. Network boot eligibility is checked before publication.")
    }
}
