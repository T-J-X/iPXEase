import SwiftUI

struct StudioWindowsSMBProfileTokenCard: View {
    @Environment(StudioAppModel.self) private var model
    let profileID: UUID

    private var presentation: StudioWindowsSMBProfileTokenPresentation? {
        model.windowsSMBTokenPresentation(for: profileID)
    }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                HStack(alignment: .top, spacing: StudioSpacing.medium) {
                    Image(systemName: presentation?.state == .ready ? "key.horizontal.fill" : "key.slash.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(presentation?.state == .ready ? StudioPalette.mint : StudioPalette.amber)
                        .frame(width: 28, height: 28)
                        .background(
                            (presentation?.state == .ready ? StudioPalette.mint : StudioPalette.amber).opacity(0.10),
                            in: RoundedRectangle(cornerRadius: StudioRadius.control, style: .continuous)
                        )
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                        Text("One-time SMB install token")
                            .font(StudioTypography.groupTitle)
                            .foregroundStyle(.primary)
                        Text(tokenDetail)
                            .font(StudioTypography.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let presentation {
                    StudioPropertyRow(
                        title: "Fingerprint",
                        value: groupedFingerprint(presentation.fingerprint),
                        monospaced: true
                    )
                    StudioPropertyRow(
                        title: presentation.state == .ready ? "Generated" : "Used",
                        value: (presentation.consumedAt ?? presentation.createdAt).formatted(
                            date: .abbreviated,
                            time: .standard
                        )
                    )
                }

                Button("Regenerate Token", systemImage: "arrow.clockwise") {
                    model.regenerateWindowsSMBToken(for: profileID)
                }
                .buttonStyle(.borderedProminent)
                .tint(StudioPalette.activeBlue)
                .help("Replace the app-lifetime one-time token for this authenticated SMB profile.")
                .accessibilityIdentifier(StudioControlID.Profiles.control("regenerateSMBToken", id: profileID))
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var tokenDetail: String {
        switch presentation?.state {
        case .ready:
            "Ready for one authenticated SMB install in this app session. Only its fingerprint is shown; the capability is never persisted or copied into the profile."
        case .consumed:
            "Used by the last authenticated SMB launch. Generate a fresh token before this profile starts another install."
        case nil:
            "No usable token is present. Generation is fail-closed and the profile cannot start an authenticated SMB transaction until you regenerate it."
        }
    }

    private func groupedFingerprint(_ fingerprint: String) -> String {
        stride(from: 0, to: fingerprint.count, by: 4).map { offset in
            let start = fingerprint.index(fingerprint.startIndex, offsetBy: offset)
            let end = fingerprint.index(start, offsetBy: min(4, fingerprint.count - offset))
            return String(fingerprint[start..<end])
        }.joined(separator: "-")
    }
}

struct StudioWindowsSMBTokenRenewalBanner: View {
    @Environment(StudioAppModel.self) private var model
    let profileID: UUID

    private var profileName: String {
        model.snapshot.profiles.first { $0.id == profileID }?.name ?? "Windows SMB profile"
    }

    var body: some View {
        HStack(spacing: StudioSpacing.medium) {
            Image(systemName: "key.slash.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(StudioPalette.amber)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Create the next SMB install token?")
                    .font(StudioTypography.groupTitle)
                    .foregroundStyle(.primary)
                Text("\(profileName) used its app-lifetime token. A new token is required before its next authenticated install.")
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: StudioSpacing.medium)
            Button("Later") {
                model.dismissWindowsSMBTokenRegeneration()
            }
            .buttonStyle(.bordered)
            .help("Dismiss this prompt without creating a token.")
            .accessibilityIdentifier(StudioControlID.Profiles.control("tokenLater", id: profileID))
            Button("Create Token") {
                model.regenerateWindowsSMBToken(for: profileID)
            }
            .buttonStyle(.borderedProminent)
            .tint(StudioPalette.activeBlue)
            .help("Create a new app-lifetime one-time token for the next authenticated SMB install.")
            .accessibilityIdentifier(StudioControlID.Profiles.control("createSMBToken", id: profileID))
        }
        .padding(StudioSpacing.medium)
        .frame(maxWidth: 680)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: StudioRadius.elevated))
        .overlay {
            RoundedRectangle(cornerRadius: StudioRadius.elevated)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.22), radius: 22, y: 10)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profiles.smbToken.renewalPrompt")
    }
}
