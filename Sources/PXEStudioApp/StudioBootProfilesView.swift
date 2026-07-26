import SwiftUI

struct StudioBootProfilesView: View {
    @Environment(StudioAppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.xLarge) {
                StudioPageHeader(
                    title: "Boot Profiles",
                    subtitle: "Choose what clients see and verify the generated network boot menu.",
                    symbol: StudioDestination.profiles.symbol
                )

                if !model.canEditProfiles {
                    StudioNotice(
                        title: "Profiles are read-only",
                        detail: "The production helper publishes Ready images automatically. Persistent ordering, enable/disable, edit, duplicate, and delete contracts are not available yet.",
                        symbol: "lock.fill",
                        tint: StudioPalette.indigo
                    )
                }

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
            .studioContentWidth()
            .padding(StudioSpacing.xLarge)
        }
        .navigationTitle("Boot Profiles")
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

            if model.snapshot.profiles.isEmpty {
                StudioCard {
                    StudioEmptyState(
                        symbol: "list.bullet.rectangle",
                        title: "No boot profiles",
                        detail: "Import and validate an ISO before a network boot entry can be published.",
                        actionTitle: "Import ISO"
                    ) {
                        model.destination = .images
                        model.isShowingImporter = true
                    }
                }
            } else {
                List(selection: selection) {
                    ForEach(model.snapshot.profiles) { profile in
                        profileRow(profile)
                            .tag(profile.id)
                            .contextMenu { profileCommands(profile) }
                            .moveDisabled(!model.canEditProfiles)
                    }
                    .onMove { offsets, destination in
                        model.moveProfiles(fromOffsets: offsets, toOffset: destination)
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .background(StudioSurfaceBackground(surface: .grouped))
                .clipShape(RoundedRectangle(cornerRadius: StudioRadius.elevated, style: .continuous))
            }

            Button {
                model.destination = .images
                model.isShowingImporter = true
            } label: {
                Label("Import ISO for a Profile", systemImage: "plus")
            }
            .help("Import and validate media; profile creation depends on the service contract")
        }
    }

    private func profileRow(_ profile: StudioBootProfile) -> some View {
        HStack(spacing: StudioSpacing.medium) {
            Image(systemName: profile.imageID == nil ? "internaldrive.fill" : "rectangle.stack.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(profile.isEnabled ? StudioPalette.cyan : Color.secondary)
                .frame(width: 32, height: 32)
                .background((profile.isEnabled ? StudioPalette.cyan : Color.secondary).opacity(0.1), in: RoundedRectangle(cornerRadius: StudioRadius.control))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: StudioSpacing.small) {
                    Text(profile.name).font(StudioTypography.groupTitle)
                    if profile.isDefault {
                        Label("Default", systemImage: "checkmark.circle.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(StudioPalette.mint)
                    }
                }
                Text(profile.subtitle).font(StudioTypography.caption).foregroundStyle(.secondary).lineLimit(1)
                Text("\(profile.firmware) · \(profile.timeoutSeconds)s")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }

            Spacer(minLength: StudioSpacing.small)

            StudioStatusPill(
                text: profileValidation(profile).title,
                symbol: profileValidation(profile).symbol,
                color: profileValidation(profile).color
            )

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
            .disabled(!model.canEditProfiles)
            .help(model.canEditProfiles ? (profile.isEnabled ? "Disable this menu entry" : "Enable this menu entry") : "Persistent profile editing is unavailable in the production helper")

            Menu { profileCommands(profile) } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .frame(width: 24)
        }
        .padding(.vertical, StudioSpacing.xSmall)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func profileCommands(_ profile: StudioBootProfile) -> some View {
        if !profile.isDefault {
            Button("Make Default", systemImage: "checkmark.circle") {
                model.makeDefaultProfile(profile.id)
            }
            .disabled(!model.canEditProfiles)
        }
        Button(profile.isEnabled ? "Disable" : "Enable", systemImage: profile.isEnabled ? "eye.slash" : "eye") {
            model.setProfileEnabled(profile.id, enabled: !profile.isEnabled)
        }
        .disabled(!model.canEditProfiles)
        Divider()
        Button("Duplicate", systemImage: "plus.square.on.square") {}.disabled(true)
        Button("Edit…", systemImage: "pencil") {}.disabled(true)
        Button("Delete", systemImage: "trash", role: .destructive) {}.disabled(true)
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
                    Text("PXE STUDIO")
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
                        ? "Preview changes are local until a persistent profile contract is available."
                        : "Production publishes every image whose import state is Ready.",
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
                StudioPropertyRow(title: "Image", value: image?.name ?? (profile.imageID == nil ? "Local disk" : "Missing"))
                StudioPropertyRow(title: "Image readiness", value: image?.readiness.rawValue ?? (profile.imageID == nil ? "Built in" : "Unavailable"))
                StudioNotice(
                    title: model.canEditProfiles ? "Local preview editing" : "Read-only production profile",
                    detail: model.canEditProfiles
                        ? "Ordering, default, and enablement changes affect only the inert local preview."
                        : "Persistent profile mutation is not part of the current helper contract.",
                    symbol: model.canEditProfiles ? "hammer.fill" : "lock.fill",
                    tint: StudioPalette.indigo
                )
                if !profile.isDefault {
                    Button("Make Default") { model.makeDefaultProfile(profile.id) }
                        .disabled(!model.canEditProfiles)
                }
            }
            .padding(StudioSpacing.xLarge)
        }
    }
}
