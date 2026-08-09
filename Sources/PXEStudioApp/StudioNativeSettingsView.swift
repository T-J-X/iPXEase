import AppKit
import PXECore
import SwiftUI

struct StudioSettingsView: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @AppStorage(PXEasePreferenceKeys.hasCompletedOnboarding) private var hasCompletedOnboarding = false
    @AppStorage(PXEasePreferenceKeys.onboardingStep) private var onboardingStep = 0
    @State private var selection: SettingsSection = .general
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var toolbarSafeAreaInset: CGFloat = 52
    @State private var isConfirmingHelperRemoval = false
    private let buildInfo = StudioBuildInfo()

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
        NavigationSplitView(columnVisibility: $columnVisibility) {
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
            .environment(\.controlSize, .regular)
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 220)
            .accessibilityIdentifier("settings.sidebar")
            .overlay(alignment: .topTrailing) {
                if columnVisibility != .detailOnly {
                    settingsSidebarToggle
                        .padding(.trailing, StudioSpacing.medium)
                        .offset(y: -toolbarSafeAreaInset + 26)
                }
            }
        } detail: {
            Group {
                switch selection {
                case .general: generalSettings
                case .storage: storageSettings
                case .network: networkSettings
                case .downloads: StudioDownloadsSettingsView()
                case .recipes: recipeSettings
                case .security: securitySettings
                case .updates: updateSettings
                case .appearance: appearanceSettings
                case .advanced: advancedSettings
                case .about: aboutSettings
                }
            }
            .environment(\.controlSize, .regular)
            .navigationTitle(selection.rawValue)
        }
        .navigationSplitViewStyle(.balanced)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .toolbar(removing: .sidebarToggle)
        .background {
            StudioSettingsToolbarConfiguration(refreshToken: selection.rawValue)
        }
        .overlay(alignment: .topLeading) {
            if columnVisibility == .detailOnly {
                settingsSidebarToggle
                    .frame(width: 112, alignment: .trailing)
                    .padding(.top, StudioSpacing.small)
                    .padding(.trailing, StudioSpacing.medium)
                    .offset(y: -toolbarSafeAreaInset + 18)
            }
        }
        .onGeometryChange(for: CGFloat.self) { geometry in
            geometry.safeAreaInsets.top
        } action: { inset in
            guard inset > 0, abs(toolbarSafeAreaInset - inset) >= 0.5 else { return }
            toolbarSafeAreaInset = inset
        }
        .alert(
            "PXEase couldn’t complete that action",
            isPresented: Binding(
                get: { model.presentedError != nil },
                set: { if !$0 { model.presentedError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { model.presentedError = nil }
        } message: {
            Text(model.presentedError ?? "Unknown error")
        }
    }

    private var settingsSidebarToggle: some View {
        Button {
            let handled = NSApp.sendAction(
                #selector(NSSplitViewController.toggleSidebar(_:)),
                to: nil,
                from: nil
            )
            if !handled {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.24, extraBounce: 0)) {
                    columnVisibility = columnVisibility == .detailOnly ? .all : .detailOnly
                }
            }
        } label: {
            Image(systemName: "sidebar.leading")
                .font(.system(size: 15, weight: .medium))
                .frame(width: 36, height: 36)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .studioLiquidControl(
            in: Circle(),
            tint: StudioPalette.interactiveTiffany.opacity(0.05),
            interactive: true
        )
        .help(columnVisibility == .detailOnly ? "Show Sidebar" : "Hide Sidebar")
        .accessibilityLabel(columnVisibility == .detailOnly ? "Show Sidebar" : "Hide Sidebar")
        .accessibilityIdentifier("settings.toolbar.sidebar")
        .accessibilityValue(columnVisibility == .detailOnly ? "Collapsed" : "Expanded")
    }

    private var generalSettings: some View {
        Form {
            Section("App behavior") {
                Toggle("Show PXEase in the menu bar", isOn: binding(\.showMenuBarItem))
                LabeledContent("Crash diagnostics", value: "Off · not configured")
                Text("Closing the main window keeps the menu-bar service running. Quitting PXEase stops all listeners and temporary shares.")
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

            Section("Library sources") {
                StudioLibrarySourcesManager(presentation: .settings)
            }
            StudioLibraryOrganizationSettings()
            Section {
                Text("Changing the managed-library location is not part of the current helper contract. PXEase never serves files outside this library.")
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
                LabeledContent("Address allocation", value: "Router only (ProxyDHCP)")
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

    private var recipeSettings: some View {
        Form {
            Section("Installed packs") {
                if let failure = model.recipePackFailure,
                   !model.recipePackListing.records.isEmpty {
                    Label("Showing last-known recipe packs: \(failure)", systemImage: "clock.badge.exclamationmark")
                        .font(.caption)
                        .foregroundStyle(StudioPalette.amber)
                }
                if model.isRefreshingRecipePacks, model.recipePackListing.records.isEmpty {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("Loading verified recipe packs…").foregroundStyle(.secondary)
                    }
                } else if model.recipePackListing.records.isEmpty {
                    ContentUnavailableView(
                        "No recipe packs available",
                        systemImage: "shippingbox",
                        description: Text(model.recipePackFailure ?? "Enable the helper and establish the management owner, then refresh.")
                    )
                } else {
                    ForEach(model.recipePackListing.records) { record in
                        recipePackRow(record)
                    }
                }
            }

            Section("Management") {
                HStack {
                    Button("Install Signed Pack…") { chooseRecipePack() }
                        .disabled(model.helperStatus != .enabled || !model.canBeginPrivilegedOperation)
                    Button("Refresh") { model.refreshRecipePacks() }
                        .disabled(model.isRefreshingRecipePacks)
                    if model.recipePackListing.previous != nil {
                        Button("Roll Back", role: .destructive) { model.rollbackRecipePack() }
                            .disabled(model.isRecipePackOperationRunning("rollback"))
                    }
                    Spacer()
                    Text("Revision \(model.recipePackListing.revision)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Text("PXEase accepts only bounded declarative packs whose canonical manifest, publisher signature, compatibility range, fixtures, and support-asset hashes all verify. Activating a pack republishes boot scripts and demotes images that no longer satisfy an exact Ready recipe.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { model.refreshRecipePacks() }
    }

    @ViewBuilder
    private func recipePackRow(_ record: PXECore.RecipePackRecord) -> some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                    Text(record.packID).font(StudioTypography.sectionTitle)
                    Text("Version \(record.version.description) · \(record.publisherID)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(record.state.rawValue.capitalized)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(record.state == .active ? StudioPalette.mint : .secondary)
            }

            Text(record.releaseNotes)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            HStack {
                Label("\(record.recipeCount) recipes", systemImage: "list.bullet.rectangle")
                Label(record.trustPolicy == .pinnedPublisherKey ? "Pinned Ed25519" : "Application sealed", systemImage: "checkmark.seal.fill")
                if record.supportAssetCount > 0 {
                    Label(
                        ByteCountFormatter.string(fromByteCount: record.supportAssetBytes, countStyle: .file),
                        systemImage: "doc.zipper"
                    )
                }
                Spacer()
                if record.state == .installed {
                    Button("Activate") { model.activateRecipePack(record) }
                        .disabled(model.isRecipePackOperationRunning(record.id) || !model.canBeginPrivilegedOperation)
                    Button("Remove", role: .destructive) { model.removeRecipePack(record) }
                        .disabled(model.isRecipePackOperationRunning(record.id) || !model.canBeginPrivilegedOperation)
                } else if record.state == .previous {
                    Button("Roll Back") { model.rollbackRecipePack() }
                        .disabled(model.isRecipePackOperationRunning("rollback") || !model.canBeginPrivilegedOperation)
                }
            }
            .font(.caption)
        }
        .padding(.vertical, StudioSpacing.xSmall)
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
                    HStack {
                        Button("Repair Registration") { model.repairHelper() }
                            .disabled(!model.canRepairHelper)
                            .help(model.canRepairHelper ? "Re-register the stopped helper" : "Stop services and wait for all active work before repair")
                        Button("Remove Privileged Helper", role: .destructive) {
                            isConfirmingHelperRemoval = true
                        }
                        .disabled(!model.canUnregisterHelper)
                        .help(model.canUnregisterHelper ? "Unregister the stopped helper" : "Stop services and wait for all active work before removal")
                    }
                }
                if let operationTitle = model.helperOperationTitle {
                    Label(
                        operationTitle,
                        systemImage: model.isMaintainingHelper ? "progress.indicator" : "exclamationmark.triangle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(
                        model.helperOperationState == .awaitingApproval
                            ? StudioPalette.amber
                            : .secondary
                    )
                }
            }
            Section("Management owner") {
                Text("Claim a machine-wide management owner before running privileged catalog mutations.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Text("Status")
                    Spacer()
                    Text(model.hasManagementOwner ? "Established" : "Not established")
                        .foregroundStyle(
                            model.hasManagementOwner
                                ? StudioPalette.mint
                                : StudioPalette.amber
                        )
                }
                Button(model.hasManagementOwner ? "Reclaim management owner" : "Claim management owner") {
                    model.claimManagementOwner()
                }
                .disabled(!model.usesPrivilegedService || model.helperStatus != .enabled || model.isClaimingManagementOwner || !model.canBeginPrivilegedOperation)
                .help(model.helperStatus != .enabled ? "Enable and approve the privileged helper first." : "Establish local machine ownership for destructive operations.")
            }
            Section("Network safety") {
                Label("ProxyDHCP only", systemImage: "checkmark.shield.fill")
                Label("Managed-library content root", systemImage: "folder.badge.gearshape")
                Label("Explicit Start and Stop", systemImage: "power")
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(
            "Remove the privileged helper?",
            isPresented: $isConfirmingHelperRemoval,
            titleVisibility: .visible
        ) {
            Button("Remove Helper", role: .destructive) { model.unregisterHelper() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("PXEase will unregister the stopped helper. Your managed library and imported images are retained.")
        }
    }

    private var updateSettings: some View {
        Form {
            Section("Secure updates") {
                LabeledContent("Update checks", value: model.updateState.title)
                LabeledContent("Release channel", value: buildInfo.releaseChannel)
                LabeledContent("Current version", value: buildInfo.version)
                LabeledContent("Build", value: buildInfo.build)
                if let feedHost = model.updateConfiguration.feedHost {
                    LabeledContent("HTTPS feed", value: feedHost)
                }
                Button("Check for Updates…") { model.checkForUpdates() }
                    .disabled(!model.canCheckForUpdates)
                    .help(model.updateCheckHelp)
                if model.canRetryUpdateInstallation {
                    Button("Retry Safe Installation") { model.retryUpdateInstallation() }
                        .help("Confirm the privileged service is stopped, then resume the paused installation.")
                }
                if let detail = model.updateState.detail {
                    Label(detail, systemImage: "exclamationmark.shield")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                Text(model.updateConfiguration.isConfigured
                    ? "Sparkle verifies each archive's Ed25519 signature from the HTTPS appcast. PXE services and active work must stop before a check can proceed."
                    : "Update checks remain disabled until a production HTTPS appcast and Ed25519 public key are configured. Active services must stop before the app and helper are replaced.")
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
                LabeledContent("Reduce Transparency", value: reduceTransparency ? "On" : "Off")
                LabeledContent("Increase Contrast", value: contrast == .increased ? "On" : "Off")
            }
            Section {
                Text("PXEase follows macOS appearance and accessibility settings. Change them in System Settings → Appearance or Accessibility.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var advancedSettings: some View {
        Form {
            Section("Diagnostics") {
                LabeledContent("Service logging", value: "Helper-managed default")
                Button("Copy Diagnostic Summary") { copyDiagnosticSummary() }
            }
            Section("Onboarding") {
                Button(hasCompletedOnboarding ? "Show Setup Assistant Again" : "Resume Setup Assistant") {
                    if hasCompletedOnboarding { onboardingStep = 0 }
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
            Section {
                HStack(alignment: .top, spacing: StudioSpacing.large) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 78, height: 78)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                        Text(StudioBrand.displayName)
                            .font(StudioTypography.screenTitle)
                            .accessibilityIdentifier("settings.about.name")
                        Text("Version \(buildInfo.versionAndBuild)")
                            .font(StudioTypography.body)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("settings.about.version")
                        Link("@\(StudioBrand.githubUsername)", destination: StudioBrand.githubProfileURL)
                            .font(StudioTypography.body)
                            .accessibilityLabel("\(StudioBrand.githubUsername) on GitHub")
                            .help("Open the developer profile in your default browser")
                            .accessibilityIdentifier("settings.about.github")
                        Text("Made in \(StudioBrand.creationYear)")
                            .font(StudioTypography.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("settings.about.made")
                    }
                }
                .padding(.vertical, StudioSpacing.small)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("settings.about.identity")

                LabeledContent("Release channel", value: buildInfo.releaseChannel)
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
        Label(section.rawValue, systemImage: section.symbol)
            .tag(section)
            .accessibilityIdentifier("settings.section.\(section.rawValue)")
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

    private func chooseRecipePack() {
        guard let window = NSApp.mainWindow ?? NSApp.windows.first(where: { $0.canBecomeMain }) else { return }
        let panel = NSOpenPanel()
        panel.title = "Install signed recipe pack"
        panel.message = "Choose a bounded .pxerecipepack archive. It will be verified before installation."
        panel.allowedContentTypes = [.pxeRecipePack]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = true
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            model.installRecipePack(from: url)
        }
    }
}

private final class StudioSettingsToolbarConfigurationView: NSView {
    private weak var observedToolbar: NSToolbar?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        configureToolbar()
    }

    override func layout() {
        super.layout()
        configureToolbar()
    }

    func configureToolbar() {
        guard let toolbar = window?.toolbar else { return }
        if observedToolbar !== toolbar {
            observedToolbar = toolbar
            NotificationCenter.default.removeObserver(self)
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(toolbarWillAddItem(_:)),
                name: NSToolbar.willAddItemNotification,
                object: toolbar
            )
        }
        removeAutomaticSidebarToggle()
    }

    func removeAutomaticSidebarToggle() {
        guard let toolbar = window?.toolbar else { return }
        while let index = toolbar.items.firstIndex(where: {
            $0.itemIdentifier.rawValue.contains("navigationSplitView.toggleSidebar")
        }) {
            toolbar.removeItem(at: index)
        }
    }

    @objc private func toolbarWillAddItem(_ notification: Notification) {
        guard let toolbar = notification.object as? NSToolbar,
              toolbar === observedToolbar else { return }
        perform(#selector(removeAutomaticSidebarToggleAfterInsertion), with: nil, afterDelay: 0)
    }

    @objc private func removeAutomaticSidebarToggleAfterInsertion() {
        removeAutomaticSidebarToggle()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }
}

private struct StudioSettingsToolbarConfiguration: NSViewRepresentable {
    let refreshToken: String

    func makeNSView(context: Context) -> NSView {
        StudioSettingsToolbarConfigurationView(frame: .zero)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        _ = refreshToken
        (nsView as? StudioSettingsToolbarConfigurationView)?.configureToolbar()
    }
}
