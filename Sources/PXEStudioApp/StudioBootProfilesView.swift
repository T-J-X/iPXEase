import SwiftUI

struct StudioBootProfilesView: View {
    @Environment(StudioAppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                StudioPageHeader(
                    title: "Boot Profiles",
                    subtitle: "Choose what clients see and how the network boot menu behaves.",
                    symbol: StudioDestination.profiles.symbol
                )

                if !model.canEditProfiles {
                    StudioCard(padding: 14) {
                        Label(
                            "Ready images are published automatically. Persistent profile ordering and enable/disable controls are not yet available in the production helper.",
                            systemImage: "info.circle.fill"
                        )
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    }
                }

                HStack(alignment: .top, spacing: 16) {
                    profileList
                        .frame(maxWidth: .infinity)
                    bootMenuPreview
                        .frame(width: 320)
                }
            }
            .padding(24)
        }
        .navigationTitle("Boot Profiles")
    }

    private var profileList: some View {
        VStack(spacing: 13) {
            ForEach(Array(model.snapshot.profiles.enumerated()), id: \.element.id) { index, profile in
                StudioCard(padding: 16) {
                    HStack(spacing: 14) {
                        Image(systemName: profile.imageID == nil ? "internaldrive.fill" : "rectangle.stack.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(profile.isEnabled ? StudioPalette.cyan : Color.secondary)
                            .frame(width: 40, height: 40)
                            .background((profile.isEnabled ? StudioPalette.cyan : Color.secondary).opacity(0.11), in: RoundedRectangle(cornerRadius: 11))
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 7) {
                                Text(profile.name).font(.headline)
                                if profile.isDefault {
                                    Text("DEFAULT")
                                        .font(.system(size: 9, weight: .bold))
                                        .tracking(0.8)
                                        .foregroundStyle(StudioPalette.mint)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(StudioPalette.mint.opacity(0.1), in: Capsule())
                                }
                            }
                            Text(profile.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Label("\(profile.firmware) · \(profile.timeoutSeconds)s timeout", systemImage: "cpu")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }

                        Spacer()

                        VStack(spacing: 7) {
                            Button {
                                model.moveProfile(profile.id, direction: -1)
                            } label: {
                                Image(systemName: "chevron.up")
                            }
                            .buttonStyle(.borderless)
                            .disabled(!model.canEditProfiles || index == 0)
                            .help("Move earlier in boot menu")

                            Button {
                                model.moveProfile(profile.id, direction: 1)
                            } label: {
                                Image(systemName: "chevron.down")
                            }
                            .buttonStyle(.borderless)
                            .disabled(!model.canEditProfiles || index == model.snapshot.profiles.count - 1)
                            .help("Move later in boot menu")
                        }

                        Toggle(
                            "Enabled",
                            isOn: Binding(
                                get: { profile.isEnabled },
                                set: { model.setProfileEnabled(profile.id, enabled: $0) }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .disabled(!model.canEditProfiles)

                        Menu {
                            if !profile.isDefault {
                                Button("Make Default", systemImage: "checkmark.circle") {
                                    model.makeDefaultProfile(profile.id)
                                }
                            }
                            Button(profile.isEnabled ? "Disable" : "Enable", systemImage: profile.isEnabled ? "eye.slash" : "eye") {
                                model.setProfileEnabled(profile.id, enabled: !profile.isEnabled)
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .font(.title3)
                        }
                        .menuStyle(.borderlessButton)
                        .frame(width: 24)
                        .disabled(!model.canEditProfiles)
                    }
                }
            }

            Button {
                model.destination = .images
                model.isShowingImporter = true
            } label: {
                Label("Create Profile from ISO", systemImage: "plus.circle.fill")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
            }
            .buttonStyle(.bordered)
        }
    }

    private var bootMenuPreview: some View {
        StudioCard {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("CLIENT PREVIEW")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .tracking(1.2)
                            .foregroundStyle(StudioPalette.cyan)
                        Text("Network boot menu")
                            .font(.headline)
                    }
                    Spacer()
                    Image(systemName: "display")
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("PXE STUDIO")
                        .font(.system(size: 18, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                    Text("Select a boot environment")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.56))
                        .padding(.bottom, 7)

                    ForEach(model.snapshot.profiles.filter(\.isEnabled)) { profile in
                        HStack(spacing: 8) {
                            Image(systemName: profile.isDefault ? "chevron.right" : "circle.fill")
                                .font(.system(size: profile.isDefault ? 10 : 4, weight: .bold))
                            Text(profile.name)
                                .font(.system(size: 11, weight: profile.isDefault ? .bold : .regular, design: .monospaced))
                            Spacer()
                        }
                        .foregroundStyle(profile.isDefault ? StudioPalette.cyan : .white.opacity(0.76))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(profile.isDefault ? StudioPalette.cyan.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 6))
                    }

                    Text("Booting default in 8 seconds…")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.42))
                        .padding(.top, 8)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(StudioPalette.graphite, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(StudioPalette.cyan.opacity(0.22))
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Preview of the generated iPXE boot menu")

                Label(
                    model.canEditProfiles
                        ? "Menu scripts are generated from validated profiles only."
                        : "The production menu includes every image whose import state is Ready.",
                    systemImage: "checkmark.shield"
                )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
