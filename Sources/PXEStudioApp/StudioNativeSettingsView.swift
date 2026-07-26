import AppKit
import SwiftUI

struct StudioSettingsView: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @AppStorage("PXEStudio.hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @State private var selection: SettingsSection? = .general
    @State private var automaticallyCheckForUpdates = false
    @State private var sendAnonymousDiagnostics = false
    @State private var updateChannel = "Stable"
    @State private var verboseLogging = false

    private enum SettingsSection: String, CaseIterable, Identifiable {
        case general = "General"
        case storage = "Storage"
        case network = "Network"
        case downloads = "Downloads"
        case recipes = "Recipe Packs"
        case security = "Security"
        case updates = "Updates"
        case appearance = "Appearance"
        case advanced = "Advanced"
        case about = "About & Licences"

        var id: String { rawValue }

        var symbol: String {
            switch self {
            case .general: "gearshape"
            case .storage: "externaldrive"
            case .network: "network"
            case .downloads: "arrow.down.circle"
            case .recipes: "shippingbox"
            case .security: "lock.shield"
            case .updates: "arrow.trianglehead.2.clockwise.rotate.90"
            case .appearance: "circle.lefthalf.filled"
            case .advanced: "slider.horizontal.3"
            case .about: "info.circle"
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Application") {
                    settingsRow(.general)
                    settingsRow(.storage)
                    settingsRow(.appearance)
                }
                Section("Boot service") {
                    settingsRow(.network)
                    settingsRow(.downloads)
                    settingsRow(.recipes)
                    settingsRow(.security)
                }
                Section("Support") {
                    settingsRow(.updates)
                    settingsRow(.advanced)
                    settingsRow(.about)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 220)
        } detail: {
            Group {
                switch selection ?? .general {
                case .general: generalSettings
                case .storage: storageSettings
                case .network: networkSettings
                case .downloads: downloadsSettings
                case .recipes: recipeSettings
                case .security: securitySettings
                case .updates: updateSettings
                case .appearance: appearanceSettings
                case .advanced: advancedSettings
                case .about: aboutSettings
                }
            }
            .navigationTitle((selection ?? .general).rawValue)
        }
        .navigationSplitViewStyle(.balanced)
    }

    private var generalSettings: some View {
        Form {
            Section("App behavior") {
                Toggle("Show PXE Studio in the menu bar", isOn: binding(\.showMenuBarItem))
                Toggle("Share anonymous crash diagnostics", isOn: $sendAnonymousDiagnostics)
                    .disabled(true)
                    .help("A production telemetry contract and consent flow are not configured")
                Text("Closing the main window keeps the menu-bar service running. Quitting PXE Studio stops all listeners and temporary shares.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Unavailable capability") {
                Text("Anonymous crash sharing stays off until a production privacy policy, transport, retention policy, and explicit consent flow exist.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var storageSettings: some View {
        Form {
            Section("Managed library") {
                LabeledContent("Location") {
                    Text(model.libraryLocation)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
                LabeledContent("Stored images") {
                    Text(ByteCountFormatter.string(fromByteCount: model.snapshot.libraryBytes, countStyle: .file))
                        .monospacedDigit()
                }
                LabeledContent("Ownership", value: "Managed by privileged helper")
            }
            Section {
                Text("Changing the managed-library location is not part of the current helper contract. PXE Studio never serves files outside this library.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var networkSettings: some View {
        Form {
            Section("Server binding") {
                Picker("Interface", selection: interfaceSelection) {
                    if model.availableInterfaces.isEmpty {
                        Text("No active wired IPv4 interface").tag("")
                    }
                    ForEach(model.availableInterfaces) { interface in
                        Text(interface.menuTitle).tag(interface.name)
                    }
                }
                TextField("IPv4 address", text: binding(\.serverAddress)).font(.body.monospaced())
                TextField("HTTP port", value: binding(\.httpPort), format: .number).font(.body.monospaced())
                Toggle("ProxyDHCP only", isOn: binding(\.proxyModeOnly))
                    .disabled(true)
                    .help("Full DHCP mode is intentionally unsupported")
            }
            .disabled(model.isOnline)

            Section {
                Label(
                    model.isOnline ? "Binding settings are locked while the server is online." : "ProxyDHCP is the only supported addressing mode.",
                    systemImage: model.isOnline ? "lock.fill" : "checkmark.shield.fill"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var downloadsSettings: some View {
        futureContractSettings(
            title: "ISO downloads are not available",
            detail: "No provider, catalogue, credential, queue, bandwidth, verification, or licence-acceptance contract exists in the current backend. Import media you already possess from Image Library.",
            symbol: "arrow.down.circle"
        )
    }

    private var recipeSettings: some View {
        futureContractSettings(
            title: "Recipe packs are bundled and read-only",
            detail: "The current service exposes validated bundled recipes only. Remote packs, refresh schedules, trust roots, and enable/disable controls require future signed backend contracts.",
            symbol: "shippingbox"
        )
    }

    private var securitySettings: some View {
        Form {
            Section("Privileged helper") {
                LabeledContent("Status", value: model.helperStatusTitle)
                LabeledContent("Service mode", value: model.serviceModeDescription)
                StudioHelperApprovalControl()
                Text("Registration and server start are separate explicit actions. Launching the GUI never opens a listener.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if model.helperStatus == .enabled {
                    Button("Remove Privileged Helper", role: .destructive) { model.unregisterHelper() }
                        .disabled(!model.canUnregisterHelper)
                        .help(model.canUnregisterHelper ? "Unregister the stopped helper" : "Stop services and wait for all active work before removal")
                }
            }
            Section("Network safety") {
                Label("ProxyDHCP only", systemImage: "checkmark.shield.fill")
                Label("Managed-library content root", systemImage: "folder.badge.gearshape")
                Label("Explicit Start and Stop", systemImage: "power")
            }
        }
        .formStyle(.grouped)
    }

    private var updateSettings: some View {
        Form {
            Section("Secure updates") {
                Toggle("Automatically check for updates", isOn: $automaticallyCheckForUpdates)
                    .disabled(true)
                    .help("A signed production appcast is not configured")
                Picker("Update channel", selection: $updateChannel) {
                    Text("Stable").tag("Stable")
                    Text("Preview").tag("Preview")
                }
                .disabled(true)
                LabeledContent("Current version", value: "0.1.0 (Prototype)")
                Button("Check for Updates…") {}
                    .disabled(true)
                    .help("A signed production appcast and EdDSA key are not configured")
            }
            Section {
                Text("Update checks remain disabled until a production HTTPS appcast and EdDSA public key are configured. Active services must stop before the app and helper are replaced.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var appearanceSettings: some View {
        Form {
            Section("System appearance") {
                LabeledContent("Current appearance", value: colorScheme == .dark ? "Dark" : "Light")
                LabeledContent("Reduce Motion", value: reduceMotion ? "On" : "Off")
                LabeledContent("Reduce Transparency", value: reduceTransparency || StudioVisualEnvironment.forceReduceTransparency ? "On" : "Off")
                LabeledContent("Increase Contrast", value: contrast == .increased || StudioVisualEnvironment.forceIncreaseContrast ? "On" : "Off")
            }
            Section {
                Text("PXE Studio follows macOS appearance and accessibility settings. Change them in System Settings → Appearance or Accessibility.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var advancedSettings: some View {
        Form {
            Section("Diagnostics") {
                Toggle("Verbose service logging", isOn: $verboseLogging)
                    .disabled(true)
                    .help("A persistent logging-level contract is not available")
                Button("Copy Diagnostic Summary") { copyDiagnosticSummary() }
            }
            Section("Onboarding") {
                Button("Show Setup Assistant Again") {
                    hasCompletedOnboarding = false
                    model.isShowingOnboarding = true
                }
            }
            Section("Service adapter") {
                LabeledContent("Current mode", value: model.serviceModeDescription)
                LabeledContent("Snapshot revision", value: "\(model.snapshot.revision)")
            }
        }
        .formStyle(.grouped)
    }

    private var aboutSettings: some View {
        Form {
            Section("PXE Studio") {
                LabeledContent("Version", value: "0.1.0 (Prototype)")
                LabeledContent("Platform", value: "Native SwiftUI for macOS")
                Text("A safe proxyDHCP control room for validated x86 network-boot media.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Third-party licences") {
                Text("dnsmasq · iPXE · wimboot · SwiftNIO · Sparkle")
                Text("Exact notices and licence texts are bundled in the application resources and documented in the repository.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func settingsRow(_ section: SettingsSection) -> some View {
        Label(section.rawValue, systemImage: section.symbol).tag(section as SettingsSection?)
    }

    private func futureContractSettings(title: String, detail: String, symbol: String) -> some View {
        Form {
            Section {
                VStack(spacing: StudioSpacing.medium) {
                    Image(systemName: symbol)
                        .font(.system(size: 28, weight: .medium))
                        .foregroundStyle(StudioPalette.indigo)
                        .accessibilityHidden(true)
                    Text(title).font(StudioTypography.sectionTitle)
                    Text(detail)
                        .font(StudioTypography.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 460)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, StudioSpacing.section)
            }
        }
        .formStyle(.grouped)
    }

    private func copyDiagnosticSummary() {
        let checks = model.snapshot.diagnostics.map { "[\($0.status.rawValue)] \($0.title): \($0.detail)" }
        let activity = model.snapshot.activity.map { "[Activity] \($0.title): \($0.detail)" }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString((checks + activity).joined(separator: "\n"), forType: .string)
    }

    private func binding<Value>(_ keyPath: ReferenceWritableKeyPath<StudioAppModel, Value>) -> Binding<Value> {
        Binding(get: { model[keyPath: keyPath] }, set: { model[keyPath: keyPath] = $0 })
    }

    private var interfaceSelection: Binding<String> {
        Binding(get: { model.interfaceName }, set: { model.selectNetworkInterface($0) })
    }
}
