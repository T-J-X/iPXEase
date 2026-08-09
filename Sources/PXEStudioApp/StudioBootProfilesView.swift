import PXECore
import SwiftUI

struct StudioBootProfilesView: View {
    @Environment(StudioAppModel.self) private var model
    @State private var editorContext: StudioProfileEditorContext?
    @State private var profilePendingDeletion: StudioBootProfile?

    var body: some View {
        @Bindable var model = model

        ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.xLarge) {
                StudioPageHeader(
                    title: "Boot Profiles",
                    subtitle: "Choose what clients see and verify the generated network boot menu.",
                    symbol: StudioDestination.profiles.symbol,
                    accessibilityIdentifier: "screen.profiles"
                )

                if !model.canEditProfiles {
                    StudioNotice(
                        title: "Profiles are read-only",
                        detail: "This service connection does not expose profile mutations. Connect to the current privileged helper to edit persistent profiles.",
                        symbol: "lock.fill",
                        tint: StudioPalette.indigo
                    )
                }

                if model.snapshot.profiles.isEmpty {
                    StudioCard {
                        StudioEmptyState(
                            symbol: "list.bullet.rectangle",
                            title: "No boot profiles",
                            detail: readyImages.isEmpty
                                ? "Import and validate an ISO before a network boot entry can be published."
                                : "Ready media is available. Create the first entry in the client boot menu.",
                            actionTitle: readyImages.isEmpty ? "Import ISO" : "New Profile"
                        ) {
                            if let profile = newProfile() {
                                editorContext = StudioProfileEditorContext(profile: profile)
                            } else {
                                model.destination = .images
                                model.isShowingImporter = true
                            }
                        }
                        .disabled(
                            readyImages.isEmpty
                                ? !model.canImportImage
                                : (!model.canEditProfiles || model.isAnyProfileOperationRunning)
                        )
                    }
                    .accessibilityIdentifier("profiles.emptyState")
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: StudioSpacing.large) {
                            profileList(selection: $model.selectedProfileID)
                                .frame(minWidth: 420, maxWidth: .infinity, minHeight: 360)
                            bootMenuPreview
                                .frame(width: 310)
                        }

                        VStack(alignment: .leading, spacing: StudioSpacing.large) {
                            profileList(selection: $model.selectedProfileID)
                                .frame(minHeight: 330)
                            bootMenuPreview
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
            Button("Cancel", role: .cancel) { profilePendingDeletion = nil }
        } message: {
            Text("The profile leaves the client menu immediately. Imported media is retained.")
        }
    }

    private func profileList(selection: Binding<UUID?>) -> some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            HStack {
                Text("Client menu order").font(StudioTypography.sectionTitle)
                Spacer()
                Text("\(model.snapshot.profiles.filter(\.isEnabled).count) enabled")
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
            }

            List(selection: selection) {
                ForEach(model.snapshot.profiles) { profile in
                    profileRow(profile)
                        .tag(profile.id)
                        .contextMenu { profileCommands(profile) }
                        .moveDisabled(!model.canReorderProfiles || model.isAnyProfileOperationRunning)
                }
                .onMove { offsets, destination in
                    model.moveProfiles(fromOffsets: offsets, toOffset: destination)
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            .background { StudioSurfaceBackground(surface: .grouped) }
            .clipShape(RoundedRectangle(cornerRadius: StudioRadius.elevated, style: .continuous))

            HStack {
                Button {
                    if let profile = newProfile() {
                        editorContext = StudioProfileEditorContext(profile: profile)
                    }
                } label: {
                    Label("New Profile", systemImage: "plus")
                }
                .disabled(!model.canEditProfiles || readyImages.isEmpty)
                .help(readyImages.isEmpty
                    ? "Import and validate media before creating a profile"
                    : "Create a persistent profile from a Ready image")

            }
        }
    }

    private func profileRow(_ profile: StudioBootProfile) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: StudioSpacing.medium) {
                profileIcon(profile)
                profileDetails(profile)
                Spacer(minLength: StudioSpacing.small)
                profileStatus(profile)
                profileControls(profile)
            }

            HStack(alignment: .top, spacing: StudioSpacing.medium) {
                profileIcon(profile)
                VStack(alignment: .leading, spacing: StudioSpacing.small) {
                    profileDetails(profile)
                    HStack(spacing: StudioSpacing.small) {
                        profileStatus(profile)
                        Spacer(minLength: StudioSpacing.small)
                        profileControls(profile)
                    }
                }
            }
        }
        .padding(.vertical, StudioSpacing.xSmall)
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

    private func profileDetails(_ profile: StudioBootProfile) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: StudioSpacing.small) {
                Text(profile.name).font(StudioTypography.groupTitle)
                if profile.isDefault {
                    Label("Default", systemImage: "checkmark.circle.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(StudioPalette.mint)
                }
            }
            Text(profile.subtitle)
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text("\(profile.installMode == .manual ? "Manual" : "Automated draft") · \(profile.firmware) · \(profile.timeoutSeconds)s")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)
        }
    }

    private func profileStatus(_ profile: StudioBootProfile) -> some View {
        let validation = profileValidation(profile)
        return StudioStatusPill(
            text: validation.title,
            symbol: validation.symbol,
            color: validation.color
        )
    }

    private func profileControls(_ profile: StudioBootProfile) -> some View {
        let automationFailure = profileAutomationUnavailable(profile)
        let enablingFailure = profile.isEnabled ? nil : automationFailure
        return HStack(spacing: StudioSpacing.small) {
            Toggle(
                "Enabled",
                isOn: Binding(
                    get: { profile.isEnabled },
                    set: { model.setProfileEnabled(profile.id, enabled: $0) }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(
                !model.canEditProfiles
                    || model.isProfileOperationRunning(profile.id)
                    || model.isProfileOrderRunning
                    || enablingFailure != nil
            )
            .help(
                enablingFailure
                    ?? (model.canEditProfiles
                        ? (profile.isEnabled ? "Disable this menu entry" : "Enable this menu entry")
                        : "This service connection is read-only")
            )
            .accessibilityLabel("Enable \(profile.name)")

            Menu { profileCommands(profile) } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .frame(width: 24)
            .accessibilityLabel("More actions for \(profile.name)")
        }
    }

    @ViewBuilder
    private func profileCommands(_ profile: StudioBootProfile) -> some View {
        let automationFailure = profileAutomationUnavailable(profile)
        let enablingFailure = profile.isEnabled ? nil : automationFailure
        if !profile.isDefault {
            Button("Make Default", systemImage: "checkmark.circle") {
                model.makeDefaultProfile(profile.id)
            }
            .disabled(
                !model.canEditProfiles
                    || model.isProfileOperationRunning(profile.id)
                    || model.isProfileOrderRunning
                    || automationFailure != nil
            )
        }
        Button(profile.isEnabled ? "Disable" : "Enable", systemImage: profile.isEnabled ? "eye.slash" : "eye") {
            model.setProfileEnabled(profile.id, enabled: !profile.isEnabled)
        }
        .disabled(
            !model.canEditProfiles
                || model.isProfileOperationRunning(profile.id)
                || model.isProfileOrderRunning
                || enablingFailure != nil
        )
        .help(enablingFailure ?? (profile.isEnabled ? "Disable this menu entry" : "Enable this menu entry"))
        Divider()
        Button("Edit…", systemImage: "pencil") {
            if let core = coreProfile(profile) {
                editorContext = StudioProfileEditorContext(profile: core)
            }
        }
        .disabled(!model.canEditProfiles || model.isProfileOperationRunning(profile.id) || model.isProfileOrderRunning)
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
        .disabled(!model.canEditProfiles || model.isProfileOperationRunning(profile.id) || model.isProfileOrderRunning)
        Divider()
        Button("Delete…", systemImage: "trash", role: .destructive) {
            profilePendingDeletion = profile
        }
        .disabled(!model.canEditProfiles || model.isProfileOperationRunning(profile.id) || model.isProfileOrderRunning)
    }

    private var bootMenuPreview: some View {
        StudioCard {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("CLIENT PREVIEW")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .tracking(1.1)
                            .foregroundStyle(StudioPalette.cyan)
                        Text("Network boot menu").font(StudioTypography.groupTitle)
                    }
                    Spacer()
                    Image(systemName: "display").foregroundStyle(.secondary).accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: StudioSpacing.small) {
                    Text(StudioBrand.displayName.uppercased())
                        .font(.system(size: 17, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                    Text("Select a boot environment")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.56))
                        .padding(.bottom, StudioSpacing.xSmall)

                    if model.snapshot.profiles.filter(\.isEnabled).isEmpty {
                        Text("No validated entries")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(StudioPalette.amber)
                            .padding(.vertical, StudioSpacing.medium)
                    } else {
                        ForEach(model.snapshot.profiles.filter(\.isEnabled)) { profile in
                            HStack(spacing: StudioSpacing.small) {
                                Image(systemName: profile.isDefault ? "chevron.right" : "circle.fill")
                                    .font(.system(size: profile.isDefault ? 10 : 4, weight: .bold))
                                Text(profile.name)
                                    .font(.system(size: 11, weight: profile.isDefault ? .bold : .regular, design: .monospaced))
                                Spacer()
                            }
                            .foregroundStyle(profile.isDefault ? StudioPalette.cyan : .white.opacity(0.76))
                            .padding(.horizontal, StudioSpacing.small)
                            .padding(.vertical, 6)
                            .background(profile.isDefault ? StudioPalette.cyan.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 6))
                        }
                    }

                    Text("Booting default in \(defaultTimeout) seconds…")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.42))
                        .padding(.top, StudioSpacing.xSmall)
                }
                .padding(StudioSpacing.large)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(StudioPalette.graphite, in: RoundedRectangle(cornerRadius: StudioRadius.group, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: StudioRadius.group, style: .continuous)
                        .strokeBorder(StudioPalette.cyan.opacity(0.22))
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Preview of the generated iPXE boot menu")

                Label(
                    model.canEditProfiles
                        ? "Profile changes are committed by the privileged helper and survive restart."
                        : "This service connection is read-only.",
                    systemImage: "checkmark.shield"
                )
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var defaultTimeout: Int {
        model.snapshot.profiles.first(where: { $0.isDefault })?.timeoutSeconds ?? 8
    }

    private func profileValidation(_ profile: StudioBootProfile) -> (title: String, symbol: String, color: Color) {
        if profileAutomationUnavailable(profile) != nil {
            return ("Automation unavailable", "lock.trianglebadge.exclamationmark", StudioPalette.amber)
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

    private func profileAutomationUnavailable(_ profile: StudioBootProfile) -> String? {
        StudioProfileEditorPolicy.automationUnavailableReason(for: profile)
    }

    private var readyImages: [StudioBootImage] {
        model.snapshot.images.filter { $0.readiness == .ready }
    }

    private func newProfile() -> PXECore.BootProfile? {
        guard let image = readyImages.first else { return nil }
        return PXECore.BootProfile(
            name: image.name,
            imageID: image.id,
            isDefault: !model.snapshot.profiles.contains(where: { $0.isEnabled && $0.isDefault }),
            sortOrder: model.snapshot.profiles.count,
            timeoutSeconds: 8,
            allowedFirmware: image.supportedFirmware,
            kernelArguments: image.kernelArguments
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
            automatedInstall: profile.automatedInstall,
            revision: profile.revision,
            createdAt: profile.createdAt,
            updatedAt: profile.updatedAt
        )
    }
}

private struct StudioProfileEditorContext: Identifiable {
    let id = UUID()
    var profile: PXECore.BootProfile
}

enum StudioProfileEditorPolicy {
    static func automationUnavailableReason(for profile: StudioBootProfile) -> String? {
        guard profile.installMode == .automated else { return nil }
        return profile.automatedInstall?.adapter.availabilityHelp
            ?? "Automated installation requires a supported, hash-bound configuration adapter."
    }

    static func applyImageSelection(
        _ image: StudioBootImage,
        to profile: inout PXECore.BootProfile
    ) {
        profile.imageID = image.id
        profile.allowedFirmware = image.supportedFirmware
        profile.kernelArguments = image.kernelArguments
        if profile.installMode == .automated {
            profile.installMode = .manual
            profile.automatedInstall = nil
        }
    }
}

private struct StudioProfileEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var profile: PXECore.BootProfile
    @State private var argumentsText: String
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
        self.images = images
        self.onSave = onSave
    }

    private var selectedImage: StudioBootImage? {
        images.first { $0.id == profile.imageID }
    }

    private var canSave: Bool {
        !profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && selectedImage != nil
            && (!profile.isEnabled || selectedImage?.readiness == .ready)
            && !profile.allowedFirmware.isEmpty
            && installModeCanPersist
    }

    private var selectedImageFamily: PXECore.OperatingSystemFamily {
        switch selectedImage?.family {
        case .ubuntu: .ubuntu
        case .debian: .debian
        case .fedora: .fedora
        case .arch: .archLinux
        case .windows: .windows
        case .custom, .none: .custom
        }
    }

    private var installModeOptions: [PXECore.BootInstallModeAvailability] {
        PXECore.BootInstallCapabilityCatalog.options(for: selectedImageFamily)
    }

    private var automatedAvailability: PXECore.BootInstallModeAvailability? {
        installModeOptions.first { $0.mode == .automated }
    }

    private var installModeCanPersist: Bool {
        switch profile.installMode {
        case .manual:
            profile.automatedInstall == nil
        case .automated:
            !profile.isEnabled && profile.automatedInstall != nil
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Profile") {
                    TextField("Name", text: $profile.name)
                    Picker("Boot image", selection: $profile.imageID) {
                        ForEach(images) { image in
                            Text("\(image.presentationTitle) — \(image.metadataSummary)").tag(image.id)
                        }
                    }
                    if let selectedImage, selectedImage.readiness != .ready {
                        Label(
                            "This image is not Ready. Keep the profile disabled or choose a Ready image.",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .foregroundStyle(StudioPalette.amber)
                    }
                    Toggle("Enabled", isOn: $profile.isEnabled)
                        .disabled(profile.installMode == .automated)
                        .help(profile.installMode == .automated
                            ? (profile.automatedInstall?.adapter.availabilityHelp
                                ?? "Automated publication is unavailable for this draft.")
                            : "Advertise this profile in the client boot menu")
                    Toggle("Default client entry", isOn: $profile.isDefault)
                        .disabled(!profile.isEnabled || profile.installMode == .automated)
                    Stepper(
                        "Default timeout: \(profile.timeoutSeconds) seconds",
                        value: $profile.timeoutSeconds,
                        in: 0...300
                    )
                }

                Section("Firmware") {
                    ForEach(PXECore.FirmwareMode.allCases, id: \.self) { mode in
                        Toggle(firmwareLabel(mode), isOn: firmwareBinding(mode))
                            .disabled(!(selectedImage?.supportedFirmware.contains(mode) ?? false))
                    }
                }

                Section {
                    Picker("Mode", selection: $profile.installMode) {
                        ForEach(installModeOptions) { option in
                            Text(option.isAvailable ? option.title : "\(option.title) — unavailable")
                                .tag(option.mode)
                                .disabled(!option.isAvailable && profile.installMode != option.mode)
                        }
                    }
                    .pickerStyle(.radioGroup)
                    .accessibilityIdentifier("profiles.editor.installMode")

                    if profile.installMode == .manual {
                        Label(
                            "The client opens the validated interactive installer, live environment, or recovery flow.",
                            systemImage: "person.crop.circle"
                        )
                        .foregroundStyle(.secondary)
                    } else if let automatedAvailability {
                        Label(
                            automatedAvailability.help,
                            systemImage: automatedAvailability.isAvailable
                                ? "checkmark.shield.fill"
                                : "lock.trianglebadge.exclamationmark"
                        )
                        .foregroundStyle(automatedAvailability.isAvailable ? StudioPalette.mint : StudioPalette.amber)
                    }

                    if profile.installMode == .automated && profile.automatedInstall == nil {
                        Label(
                            "Choose Manual to save this profile. Automated mode also requires a signed, hash-bound configuration bundle selected through a supported adapter.",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .foregroundStyle(StudioPalette.amber)
                    }
                } header: {
                    Text("Installation")
                } footer: {
                    Text("Automated options appear only when their OS-specific publication, recovery, and qualification path is available. PXEase never silently falls back from Automated to Manual.")
                }

                Section {
                    TextEditor(text: $argumentsText)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 140)
                } header: {
                    Text("Kernel arguments")
                } footer: {
                    Text("One typed argument per line. Empty lines are ignored; the helper validates and renders the final iPXE script.")
                }

                if profile.customScript != nil {
                    Section {
                        Label(
                            "Custom iPXE scripts are not enabled in the production publisher. Saving removes the legacy script and keeps the typed profile fields.",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .foregroundStyle(StudioPalette.amber)
                    }
                }

                if let persistenceError {
                    Section {
                        Label(persistenceError, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(StudioPalette.amber)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Boot Profile")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        profile.name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        profile.kernelArguments = argumentsText
                            .split(whereSeparator: \.isNewline)
                            .map { String($0).trimmingCharacters(in: .whitespaces) }
                            .filter { !$0.isEmpty }
                        profile.customScript = nil
                        if profile.installMode == .manual {
                            profile.automatedInstall = nil
                        }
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
                    .disabled(!canSave || isSaving)
                }
            }
            .onChange(of: profile.imageID) { _, imageID in
                guard let image = images.first(where: { $0.id == imageID }) else { return }
                StudioProfileEditorPolicy.applyImageSelection(image, to: &profile)
                argumentsText = image.kernelArguments.joined(separator: "\n")
            }
            .onChange(of: profile.installMode) { _, mode in
                if mode == .manual {
                    profile.automatedInstall = nil
                } else {
                    profile.isEnabled = false
                    profile.isDefault = false
                }
            }
            .onChange(of: profile.isEnabled) { _, enabled in
                if !enabled { profile.isDefault = false }
            }
        }
        .frame(minWidth: 520, minHeight: 570)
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
        ScrollView {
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
                StudioPropertyRow(title: "Default", value: profile.isDefault ? "Yes" : "No")
                StudioPropertyRow(title: "Firmware", value: profile.firmware)
                StudioPropertyRow(title: "Timeout", value: "\(profile.timeoutSeconds) seconds", monospaced: true)
                StudioPropertyRow(
                    title: "Installation",
                    value: profile.installMode == .manual ? "Manual" : "Automated draft"
                )
                if profile.installMode == .automated {
                    StudioNotice(
                        title: "Automation unavailable",
                        detail: profile.automatedInstall?.adapter.availabilityHelp
                            ?? "This draft has no supported hash-bound configuration adapter.",
                        symbol: "lock.trianglebadge.exclamationmark",
                        tint: StudioPalette.amber
                    )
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
                        .disabled(!model.canEditProfiles || model.isProfileOperationRunning(profile.id) || model.isProfileOrderRunning)
                }
            }
            .padding(StudioSpacing.xLarge)
        }
    }
}
