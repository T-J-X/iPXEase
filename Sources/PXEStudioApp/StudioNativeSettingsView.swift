import AppKit
import PXECore
import SwiftUI

enum StudioNativePlanReference: String, CaseIterable, Identifiable, Sendable {
    case trial
    case personal
    case pro
    case business

    var id: String { rawValue }

    var title: String {
        switch self {
        case .trial: "Trial"
        case .personal: "Personal"
        case .pro: "Pro"
        case .business: "Business"
        }
    }

    var price: String {
        switch self {
        case .trial: "14 days · no card"
        case .personal: "£99 one-time"
        case .pro: "£15 monthly · £150 annually"
        case .business: "From £749 annually"
        }
    }

    var scope: String {
        switch self {
        case .trial:
            "Begins only after future server authority confirms the first activation; IPXease does not start a local trial timer."
        case .personal:
            "Perpetual for the purchased major version, with 12 months of updates; it is not lifetime access to future majors."
        case .pro:
            "Subscription access for up to 5 Macs while the verified entitlement remains active."
        case .business:
            "Organisation-managed annual access for 10 Macs, with optional offline licensing subject to server authority."
        }
    }
}

enum StudioNativeAccountAction: String, CaseIterable, Identifiable, Sendable {
    case signInGoogle
    case signInApple
    case signInEmail
    case recognizePurchase
    case refreshEntitlement
    case activateLicence
    case viewPlans
    case changePlan
    case manageSubscription
    case cancelSubscription

    var id: String { rawValue }

    var title: String {
        switch self {
        case .signInGoogle: "Sign in with Google"
        case .signInApple: "Sign in with Apple"
        case .signInEmail: "Sign in with Email"
        case .recognizePurchase: "Recognize Purchase"
        case .refreshEntitlement: "Refresh Status"
        case .activateLicence: "Activate Licence"
        case .viewPlans: "View Plans"
        case .changePlan: "Change Plan"
        case .manageSubscription: "Manage Subscription"
        case .cancelSubscription: "Cancel Subscription"
        }
    }

    var symbol: String {
        switch self {
        case .signInGoogle: "g.circle"
        case .signInApple: "apple.logo"
        case .signInEmail: "envelope"
        case .recognizePurchase: "checkmark.seal"
        case .refreshEntitlement: "arrow.clockwise"
        case .activateLicence: "key"
        case .viewPlans: "list.bullet.rectangle"
        case .changePlan: "arrow.left.arrow.right"
        case .manageSubscription: "person.crop.circle"
        case .cancelSubscription: "xmark.circle"
        }
    }

    var controlID: String {
        switch self {
        case .signInGoogle: StudioControlID.Settings.accountSignInGoogle
        case .signInApple: StudioControlID.Settings.accountSignInApple
        case .signInEmail: StudioControlID.Settings.accountSignInEmail
        case .recognizePurchase: StudioControlID.Settings.accountRecognizePurchase
        case .refreshEntitlement: StudioControlID.Settings.accountRefresh
        case .activateLicence: StudioControlID.Settings.accountActivate
        case .viewPlans: StudioControlID.Settings.accountViewPlans
        case .changePlan: StudioControlID.Settings.accountChangePlan
        case .manageSubscription: StudioControlID.Settings.accountManageSubscription
        case .cancelSubscription: StudioControlID.Settings.accountCancelSubscription
        }
    }

    var unavailableReason: String {
        switch self {
        case .signInGoogle:
            "Google sign-in is unavailable in this build."
        case .signInApple:
            "Apple sign-in is unavailable in this build."
        case .signInEmail:
            "Email sign-in is unavailable in this build."
        case .recognizePurchase:
            "The account service is unavailable. Purchases cannot be verified."
        case .refreshEntitlement:
            "The account service is unavailable. Licence status cannot be refreshed."
        case .activateLicence:
            "Licence activation is unavailable in this build."
        case .viewPlans:
            "Online plan selection is unavailable in this build."
        case .changePlan:
            "Changing plans requires an active account connection."
        case .manageSubscription:
            "Managing a subscription requires an active account connection."
        case .cancelSubscription:
            "Cancelling a subscription requires an active account connection and confirmation."
        }
    }
}

struct StudioNativeAccountShellState: Equatable, Sendable {
    let accountStatus = "Not connected"
    let serviceStatus = "Account services unavailable"
    let entitlementStatus = "Not verified"
    let recognizedPlan: StudioNativePlanReference? = nil
    var planReadout: String { recognizedPlan?.title ?? "No verified plan" }
    let maskedLicenceKey: String? = nil

    static let unavailable = Self()

    func availability(for action: StudioNativeAccountAction) -> StudioControlAvailability {
        .disabled(action.unavailableReason)
    }
}

struct StudioSettingsView: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(PXEasePreferenceKeys.hasCompletedOnboarding) private var hasCompletedOnboarding = false
    @AppStorage(PXEasePreferenceKeys.onboardingStep) private var onboardingStep = 0
    @State private var selection: SettingsSection = .general
    @FocusState private var focusedSection: SettingsSection?
    @State private var hoveredSection: SettingsSection?
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var isConfirmingHelperRemoval = false
    @State private var reportCopyStatus: String?
    @State private var recipePackPendingRemoval: PXECore.RecipePackRecord?
    @State private var isConfirmingRecipeRollback = false
    @State private var isShowingRecipeAuthoring = false
    @State private var recipeAuthoring = StudioRecipeAuthoringModel()
    @State private var recipeSigning: StudioRecipeSigningWorkflow?
    private let buildInfo = StudioBuildInfo()

    enum SettingsSection: String, CaseIterable, Identifiable {
        case general
        case account
        case storage
        case appearance
        case aiFeatures
        case network
        case downloads
        case recipes
        case security
        case updates
        case advanced
        case about

        var id: String { rawValue }

        var title: String {
            switch self {
            case .general: "General"
            case .account: "Account & Licence"
            case .storage: "Storage"
            case .aiFeatures: "AI features"
            case .network: "Network"
            case .downloads: "Downloads"
            case .recipes: "Recipe Packs"
            case .security: "Security"
            case .updates: "Updates"
            case .appearance: "Appearance"
            case .advanced: "Advanced"
            case .about: "About & Legal"
            }
        }

        var symbol: String {
            switch self {
            case .general: "gearshape"
            case .account: "person.crop.circle"
            case .storage: "externaldrive"
            case .aiFeatures: "sparkles"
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

        static func moved(from section: Self, offset: Int) -> Self {
            guard let currentIndex = allCases.firstIndex(of: section) else { return section }
            let proposedIndex = currentIndex + offset
            let nextIndex = min(
                max(allCases.startIndex, proposedIndex),
                allCases.index(before: allCases.endIndex)
            )
            return allCases[nextIndex]
        }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List {
                Section {
                    settingsRow(.general)
                    settingsRow(.account)
                    settingsRow(.storage)
                    settingsRow(.appearance)
                    settingsRow(.aiFeatures)
                } header: {
                    StudioSidebarSectionHeader("Application")
                }
                Section {
                    settingsRow(.network)
                    settingsRow(.downloads)
                    settingsRow(.recipes)
                    settingsRow(.security)
                } header: {
                    StudioSidebarSectionHeader("Boot service")
                }
                Section {
                    settingsRow(.updates)
                    settingsRow(.advanced)
                    settingsRow(.about)
                } header: {
                    StudioSidebarSectionHeader("Support")
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .background {
                StudioSidebarChromeSurface(tintOpacity: 0.82)
                    .ignoresSafeArea()
            }
            .tint(StudioPalette.accessibleActiveFill)
            .onMoveCommand(perform: moveSettingsSelection)
            .environment(\.controlSize, .regular)
            .navigationSplitViewColumnWidth(min: 220, ideal: 224, max: 248)
            .accessibilityIdentifier("settings.sidebar")
        } detail: {
            Group {
                switch selection {
                case .general: generalSettings
                case .account:
                    StudioAccountSettingsPage(
                        account: .unavailable,
                        buildInfo: buildInfo,
                        openLibrarySettings: { selection = .storage },
                        openNetworkSettings: { selection = .network }
                    )
                case .storage: storageSettings
                case .aiFeatures: aiFeaturesSettings
                case .network: networkSettings
                case .downloads: StudioDownloadsSettingsView()
                case .recipes: recipeSettings
                case .security: securitySettings
                case .updates: updateSettings
                case .appearance:
                    StudioAppearanceSettingsPage(
                        preference: binding(\.appearancePreference),
                        appIcon: binding(\.appIconPreference)
                    )
                case .advanced: advancedSettings
                case .about: StudioAboutSettingsPage(buildInfo: buildInfo)
                }
            }
            .scrollContentBackground(.hidden)
            .background(StudioPalette.canvas)
            .environment(\.controlSize, .regular)
            .navigationTitle(selection.title)
        }
        .navigationSplitViewStyle(.balanced)
        .groupBoxStyle(StudioControlRoomGroupBoxStyle())
        // Keep system-owned Settings chrome visible. Hiding this background on
        // macOS 27 beta makes the automatic Show Sidebar item enter the
        // traffic-light exclusion region after the sidebar collapses.
        .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
        .background {
            ZStack {
                StudioWorkspaceBackground()
                StudioSettingsUnifiedToolbarBridge()
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
        }
        .alert(
            "IPXease couldn’t complete that action",
            isPresented: Binding(
                get: { model.presentedError != nil },
                set: { if !$0 { model.presentedError = nil } }
            )
        ) {
            Button("Open Diagnostics") {
                model.presentedError = nil
                openWorkspace(.diagnostics)
            }
            .accessibilityIdentifier("settings.alert.openDiagnostics")
            Button("OK", role: .cancel) { model.presentedError = nil }
                .accessibilityIdentifier(StudioControlID.Settings.alertOK)
        } message: {
            Text(model.presentedError ?? "Unknown error")
        }
    }

    private var generalSettings: some View {
        StudioGeneralSettingsPage(
            showMenuBarItem: binding(\.showMenuBarItem),
            hasCompletedGuidedSetup: hasCompletedOnboarding,
            reviewGuidedSetup: showGuidedAppSetup,
            openWorkspace: openWorkspace
        )
    }

    private var storageSettings: some View {
        Form {
            Section("Managed library") {
                LabeledContent("Configured location") {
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
                LabeledContent("Ownership", value: "Managed by IPXease")
            }

            StudioBootStorageStatusSection(monitor: model.bootStorage)

            Section("Library sources") {
                StudioLibrarySourcesManager(presentation: .settings)
            }
            windowsDriverSourcesSection
            StudioLibraryOrganizationSettings()
            Section {
                Text("Managed boot files stay in this location. Add Library Sources to find ISOs on other drives while keeping your originals in place.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .studioSettingsFormSurface()
    }

    private var windowsDriverSourcesSection: some View {
        Section("Windows driver sources") {
            Text("Add extracted INF folders in Drivers to review packages, including RST/VMD. To deliver a package, select its folder in a Windows boot profile; IPXease verifies the copied bytes and Windows checks signatures and device compatibility. Original files remain intact.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if model.isRefreshingWindowsDriverSources, model.windowsDriverSources.isEmpty {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Loading driver-source inventory…")
                        .foregroundStyle(.secondary)
                }
            } else if model.windowsDriverSources.isEmpty {
                ContentUnavailableView(
                    "No reviewed driver sources",
                    systemImage: "cpu",
                    description: Text(model.windowsDriverSourceFailure ?? "Open Drivers and choose Add Driver Source… to inspect an extracted folder containing INF packages.")
                )
            } else {
                ForEach(model.windowsDriverSources) { source in
                    windowsDriverSourceRow(source)
                }
                if model.windowsDriverSourcesAreStale,
                   let failure = model.windowsDriverSourceFailure {
                    Label("Showing last-known inventory: \(failure)", systemImage: "clock.badge.exclamationmark")
                        .font(.caption)
                        .foregroundStyle(StudioPalette.amber)
                }
            }

            HStack {
                Button("Open Drivers", systemImage: "cpu") { openWorkspace(.drivers) }
                    .accessibilityIdentifier(StudioControlID.Settings.openDrivers)
                Button("Refresh") { model.refreshWindowsDriverSources() }
                    .studioControlAvailability(
                        model.isRefreshingWindowsDriverSources
                            ? .disabled("Wait for the driver-source refresh to finish.")
                            : .enabled("Refresh the read-only driver-source inventory.")
                    )
                    .accessibilityIdentifier(StudioControlID.Settings.driverRefresh)
                Spacer()
                Text("Read-only")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("settings.windowsDriverSources")
        .onAppear { model.refreshWindowsDriverSources() }
    }

    private func windowsDriverSourceRow(
        _ source: PXECore.WindowsDriverSourceRecord
    ) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: StudioSpacing.small) {
                StudioPropertyRow(title: "Source", value: source.sourceName)
                StudioPropertyRow(title: "Kind", value: source.sourceKind.rawValue)
                StudioPropertyRow(title: "Disposition", value: source.disposition.rawValue)
                StudioPropertyRow(title: "INF records", value: "\(source.infRecordCount)")
                StudioPropertyRow(title: "Executables", value: "\(source.executableRecordCount)")
                StudioPropertyRow(title: "Architectures", value: "\(source.architectureCount)")
                StudioPropertyRow(title: "Hardware IDs", value: "\(source.hardwareIDCount)")
                StudioPropertyRow(title: "Digest", value: String(source.sourceSHA256.prefix(16)) + "…")
                StudioPropertyRow(title: "Display hint", value: source.displayHint)
                Label(
                    source.disposition == .requiresExtraction
                        ? "Extract this package first, then choose the folder containing its INF and companion files in the boot profile."
                        : "Inventory records are advisory. Explicit profile package selection binds the bytes delivered to Windows PE and Setup; compatibility is checked by Windows.",
                    systemImage: "lock.shield"
                )
                .font(.caption)
                .foregroundStyle(StudioPalette.amber)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, StudioSpacing.small)
        } label: {
            HStack(spacing: StudioSpacing.small) {
                Image(systemName: source.disposition == .inventoryReady ? "checkmark.shield" : "lock.shield")
                    .foregroundStyle(source.disposition == .inventoryReady ? StudioPalette.mint : StudioPalette.amber)
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.sourceName)
                        .font(.body.weight(.semibold))
                    Text("\(source.sourceKind.rawValue) · \(source.disposition.rawValue)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: StudioSpacing.small)
                Text("\(source.infRecordCount) INF")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("settings.windowsDriverSource.\(source.id.uuidString)")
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
                .studioControlAvailability(networkConfigurationAvailability)
                .accessibilityIdentifier(StudioControlID.Settings.networkInterface)
                TextField("IPv4 address", text: binding(\.serverAddress))
                    .font(.body.monospaced())
                    .studioControlAvailability(networkConfigurationAvailability)
                    .accessibilityIdentifier(StudioControlID.Settings.networkAddress)
                TextField("HTTP port", value: binding(\.httpPort), format: .number.grouping(.never))
                    .font(.body.monospaced())
                    .studioControlAvailability(networkConfigurationAvailability)
                    .accessibilityIdentifier(StudioControlID.Settings.networkHTTPPort)
                LabeledContent("Address allocation", value: "Router only (ProxyDHCP)")
            }

            Section("Connection guidance") {
                LabeledContent("Service status", value: model.shellStatus.title)
                    .accessibilityIdentifier("settings.network.serviceStatus")
                if model.shouldOfferServerStop {
                    Label(networkBindingLockDetail, systemImage: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("settings.network.bindingLockReason")
                } else if model.availableInterfaces.isEmpty {
                    Label("Connect Ethernet, then refresh to choose a wired interface.", systemImage: "cable.connector.slash")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("Your router assigns IP addresses. IPXease provides network boot through proxyDHCP.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: StudioSpacing.small) {
                    Button("Refresh", systemImage: "arrow.clockwise") {
                        model.refreshNetworkInterfaces()
                        model.reconcileServiceState()
                    }
                    .help("Refresh wired interfaces and service observations.")
                    .accessibilityIdentifier("settings.network.refresh")
                    Button("Open Network", systemImage: "network") {
                        openWorkspace(.network)
                    }
                    .help("Review services and preflight checks in the main workspace.")
                    .accessibilityIdentifier("settings.network.openWorkspace")
                }
                Button("Open Diagnostics", systemImage: "stethoscope") {
                    openWorkspace(.diagnostics)
                }
                .accessibilityIdentifier("settings.network.openDiagnostics")
            }
        }
        .studioSettingsFormSurface()
    }

    private var recipeSettings: some View {
        Form {
            Section("Create a Linux recipe") {
                Text("Define exact media paths, validate a script preview, and save a draft. The editor offers explicit local signing, exact-archive approval and inactive installation. Activation and client qualification remain separate actions.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Open Recipe Editor…", action: openRecipeEditor)
                    .accessibilityIdentifier("settings.recipes.author")
            }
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
                        description: Text(model.recipePackFailure ?? "Refresh to check for installed packs. Browse the bundled recipe catalog below.")
                    )
                } else {
                    ForEach(model.recipePackListing.records) { record in
                        recipePackRow(record)
                    }
                }
            }

            Section("Bundled recipe catalog") {
                Text("Every bundled recipe is shown here, including detection-only derivatives. A recipe's local tier is not a client-boot qualification claim.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                ForEach(PXECore.BootRecipeManifest.builtIn.recipes.sorted { lhs, rhs in
                    if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
                    return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
                }) { recipe in
                    bundledRecipeRow(recipe)
                }
            }

            Section("Unattended installation bundles") {
                if let reference = try? PXECore.RecipePackManifest.builtInUbuntuAutomatedInstallReference() {
                    VStack(alignment: .leading, spacing: StudioSpacing.small) {
                        HStack(spacing: StudioSpacing.small) {
                            Image(systemName: "checkmark.shield.fill")
                                .foregroundStyle(StudioPalette.mint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Ubuntu unattended")
                                    .font(.body.weight(.semibold))
                                Text("Ubuntu autoinstall · signed NoCloud support bundle")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("Available")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(StudioPalette.mint)
                        }
                        StudioPropertyRow(
                            title: "Recipe pack",
                            value: "\(reference.recipePack.packID) @ \(reference.recipePack.version)"
                        )
                        StudioPropertyRow(
                            title: "Bundle",
                            value: "\(reference.bundleAsset.relativePath.rawValue) · \(ByteCountFormatter.string(fromByteCount: reference.bundleAsset.byteCount, countStyle: .file))"
                        )
                        StudioPropertyRow(
                            title: "Manifest",
                            value: reference.recipePackManifestSHA256
                        )
                        Label(
                            "Selectable by the Ubuntu Automated boot-profile route; the reference is hash-bound and the payload remains in the signed recipe pack.",
                            systemImage: "lock.shield"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, StudioSpacing.xSmall)
                } else {
                    Label(
                        "Ubuntu unattended support bundle is unavailable in this app build.",
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(StudioPalette.amber)
                }
            }

            Section("Management") {
                HStack {
                    Button("Install Signed Pack…") { chooseRecipePack() }
                        .studioControlAvailability(model.recipePackManagementControlAvailability)
                        .accessibilityIdentifier(StudioControlID.Settings.recipeInstall)
                    Button("Refresh") { model.refreshRecipePacks() }
                        .studioControlAvailability(
                            model.isRecipePackDomainBusy
                                ? .disabled("Wait for the current recipe-pack operation to finish.")
                                : .enabled("Refresh the installed and previous recipe-pack listing.")
                        )
                        .accessibilityIdentifier(StudioControlID.Settings.recipeRefresh)
                    if model.recipePackListing.previous != nil {
                        Button("Roll Back…", role: .destructive) { isConfirmingRecipeRollback = true }
                            .studioControlAvailability(recipePackOperationAvailability("rollback",
                                help: "Review activation of the recorded previous signed pack.",
                                requiresOffline: localRecipeRollbackRequiresOffline))
                            .accessibilityIdentifier(StudioControlID.Settings.recipeRollback)
                    }
                    Spacer()
                    Text("Revision \(model.recipePackListing.revision)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Text("IPXease accepts only bounded declarative packs whose canonical manifest, publisher signature, compatibility range, fixtures, and support-asset hashes all verify. Activating a pack republishes boot scripts and demotes images that no longer satisfy an exact Ready recipe.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .studioSettingsFormSurface()
        .onAppear { model.refreshRecipePacks() }
        .sheet(isPresented: $isShowingRecipeAuthoring) {
            if let recipeSigning {
                StudioRecipeAuthoringView(session: recipeAuthoring, signing: recipeSigning)
            }
        }
        .confirmationDialog(
            "Roll back the active recipe pack?",
            isPresented: $isConfirmingRecipeRollback,
            titleVisibility: .visible
        ) {
            Button("Roll Back Recipe Pack", role: .destructive) {
                isConfirmingRecipeRollback = false
                model.rollbackRecipePack()
            }
            .studioControlAvailability(recipePackOperationAvailability("rollback",
                help: "Restore the recorded previous pack under its current trust.",
                requiresOffline: localRecipeRollbackRequiresOffline))
            .accessibilityIdentifier(StudioControlID.Settings.recipeRollbackConfirm)
            Button("Cancel", role: .cancel) { isConfirmingRecipeRollback = false }
                .accessibilityIdentifier(StudioControlID.Settings.recipeRollbackCancel)
        } message: {
            Text("IPXease will activate the recorded previous signed pack, republish boot scripts, and reevaluate image readiness against exact recipe identities.")
        }
        .confirmationDialog(
            "Remove this installed recipe pack?",
            isPresented: Binding(
                get: { recipePackPendingRemoval != nil },
                set: { if !$0 { recipePackPendingRemoval = nil } }
            ),
            titleVisibility: .visible,
            presenting: recipePackPendingRemoval
        ) { record in
            Button("Remove \(record.packID)", role: .destructive) {
                recipePackPendingRemoval = nil
                model.removeRecipePack(record)
            }
            .accessibilityIdentifier(StudioControlID.Settings.recipeRemovalConfirm)
            Button("Cancel", role: .cancel) { recipePackPendingRemoval = nil }
                .accessibilityIdentifier(StudioControlID.Settings.recipeRemovalCancel)
        } message: { record in
            Text("Version \(record.version.description) will be removed from the installed-pack history. The active pack and imported media are retained.")
        }
    }

    private func bundledRecipeRow(_ recipe: PXECore.BootRecipe) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: StudioSpacing.small) {
                StudioPropertyRow(title: "Family", value: recipe.family.rawValue)
                StudioPropertyRow(title: "Boot strategy", value: recipe.strategy.rawValue)
                StudioPropertyRow(
                    title: "Firmware",
                    value: recipe.supportedFirmware.map(\.rawValue).joined(separator: ", ")
                )
                StudioPropertyRow(title: "Source strategy", value: recipe.installationSourceStrategy.rawValue)
                StudioPropertyRow(title: "Local tier", value: recipe.readinessTier.rawValue)
                if let reason = PXECore.BootClientPublicationPolicy.blockReason(for: recipe.family) {
                    StudioNotice(
                        title: "Client publication gated",
                        detail: reason.serviceMessage,
                        symbol: "lock.shield",
                        tint: StudioPalette.amber
                    )
                }
                if let notes = recipe.notes, !notes.isEmpty {
                    Text(notes)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !recipe.limitations.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Limitations")
                            .font(.caption.weight(.semibold))
                        ForEach(recipe.limitations, id: \.self) { limitation in
                            Text("• \(limitation)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .padding(.top, StudioSpacing.small)
        } label: {
            HStack(spacing: StudioSpacing.small) {
                Image(systemName: recipe.readinessTier == .ready ? "checkmark.seal" : "eye")
                    .foregroundStyle(recipe.readinessTier == .ready ? StudioPalette.mint : StudioPalette.amber)
                VStack(alignment: .leading, spacing: 2) {
                    Text(recipe.displayName)
                        .font(.body.weight(.semibold))
                    Text("\(recipe.family.rawValue) · \(recipe.readinessTier.rawValue)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: StudioSpacing.small)
                Text(recipe.id)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .accessibilityIdentifier("settings.recipe.\(recipe.id)")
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

            Text(verbatim: record.releaseNotes)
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
                        .studioControlAvailability(recipePackOperationAvailability(record.id, help: "Activate this exact signed pack under its current trust and reevaluate media readiness.", requiresOffline: LocalRecipePackScope.isLocal(record.packID)))
                        .accessibilityIdentifier(StudioControlID.Settings.recipe("activate", id: record.id))
                    Button("Remove…", role: .destructive) { recipePackPendingRemoval = record }
                        .studioControlAvailability(recipePackOperationAvailability(record.id, help: "Review removal of this inactive installed recipe pack."))
                        .accessibilityIdentifier(StudioControlID.Settings.recipe("remove", id: record.id))
                } else if record.state == .previous {
                    Button("Roll Back…") { isConfirmingRecipeRollback = true }
                        .studioControlAvailability(recipePackOperationAvailability("rollback", help: "Review activation of the recorded previous signed pack.", requiresOffline: localRecipeRollbackRequiresOffline))
                        .accessibilityIdentifier(StudioControlID.Settings.recipeRollback)
                }
            }
            .font(.caption)
            if LocalRecipePackScope.isLocal(record.packID) {
                Button("Review Local Trust…", action: openRecipeEditor)
                    .help("List current exact-archive approvals in the editor, then explicitly review, revoke or trust the same installed archive again.")
                    .accessibilityIdentifier("settings.recipes.trust.\(record.id)")
                Text("Custom recipes remain experimental. Approval is scoped to the exact signed archive and key; it does not qualify media or start PXE.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, StudioSpacing.xSmall)
    }

    private var securitySettings: some View {
        Form {
            Section("Network helper") {
                LabeledContent("Status", value: model.helperStatusTitle)
                StudioHelperApprovalControl()
                Text("The helper handles network work that needs administrator access. Enabling it or opening IPXease does not start the server.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Refresh Helper Status", systemImage: "arrow.clockwise") {
                    model.refreshHelperStatus()
                    model.reconcileServiceState()
                }
                .help("Check approval and current service status without starting the network.")
                .accessibilityIdentifier("settings.security.refreshHelper")
                if model.helperStatus == .enabled && !model.helperRegistrationIsInstallerManaged {
                    HStack {
                        Button("Repair Registration") { model.repairHelper() }
                            .studioControlAvailability(helperRepairAvailability)
                            .accessibilityIdentifier(StudioControlID.Settings.helperRepair)
                        Button("Remove Privileged Runner", role: .destructive) {
                            isConfirmingHelperRemoval = true
                        }
                        .studioControlAvailability(helperRemovalAvailability)
                        .accessibilityIdentifier(StudioControlID.Settings.helperRemove)
                    }
                }
                if model.helperStatus == .enabled && model.helperRegistrationIsInstallerManaged {
                    Text("This helper was installed with IPXease. To repair it, stop network services and reinstall the paired IPXease installer package.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
            Section("Workspace access") {
                Text("Manage images and boot profiles using your local Mac account. Online sign-in is not required for the local workspace.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Text("Account")
                    Spacer()
                    Text("Your local Mac account")
                        .foregroundStyle(StudioPalette.mint)
                }
            }
            Section("Network safety") {
                Label("ProxyDHCP only", systemImage: "checkmark.shield.fill")
                Label("Managed-library content root", systemImage: "folder.badge.gearshape")
                Label("Explicit Start and Stop", systemImage: "power")
            }
            Section {
                DisclosureGroup("Technical details") {
                    LabeledContent("Helper lifecycle", value: model.helperLifecycleDescription)
                    LabeledContent("Service mode", value: model.serviceModeDescription)
                }
            }
        }
        .studioSettingsFormSurface()
        .confirmationDialog(
            "Remove the privileged runner?",
            isPresented: $isConfirmingHelperRemoval,
            titleVisibility: .visible
        ) {
            Button("Remove Runner", role: .destructive) { model.unregisterHelper() }
                .studioControlAvailability(helperRemovalAvailability)
                .accessibilityIdentifier(StudioControlID.Settings.helperRemovalConfirm)
            Button("Cancel", role: .cancel) {
                isConfirmingHelperRemoval = false
            }
            .accessibilityIdentifier(StudioControlID.Settings.helperRemovalCancel)
        } message: {
            Text("IPXease will unregister the stopped runner. The in-process catalog, managed library, profiles, and imported images are retained.")
        }
    }

    private var updateSettings: some View {
        Form {
            Section("Secure updates") {
                LabeledContent("Update status", value: model.updateState.title)
                LabeledContent("Release channel", value: buildInfo.updateChannelLabel)
                LabeledContent("Current version", value: buildInfo.version)
                LabeledContent("Build", value: buildInfo.build)
                LabeledContent("HTTPS feed", value: model.updateConfiguration.feedHost ?? "Not configured")
                Button("Check for Updates…") { model.checkForUpdates() }
                    .buttonStyle(.borderedProminent)
                    .studioControlAvailability(model.updateCheckControlAvailability)
                    .accessibilityIdentifier(StudioControlID.Settings.updateCheck)
                if model.canRetryUpdateInstallation {
                    Button("Retry Safe Installation") { model.retryUpdateInstallation() }
                        .help("Confirm the privileged service is stopped, then resume the paused installation.")
                        .accessibilityIdentifier(StudioControlID.Settings.updateRetry)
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
        .studioSettingsFormSurface()
    }

    private var aiFeaturesSettings: some View {
        let presentation = StudioGemmaAssistancePresentation.resolve(
            requestedPolicy: model.gemmaAssistanceRequestedPolicy,
            status: model.gemmaAssistanceStatus,
            isUpdating: model.isUpdatingGemmaAssistance,
            failure: model.gemmaAssistanceFailure
        )
        let setupAvailability = StudioSystemSetupAdviceGenerator().availability

        return Form {
            Section("Media recognition") {
                Toggle("AI-assisted media recognition", isOn: Binding(
                    get: { model.isGemmaAssistanceRequested },
                    set: { model.setGemmaAssistanceRequested($0) }
                ))
                .help(StudioGemmaAssistancePresentation.toggleHelp)
                .accessibilityLabel("AI-assisted media recognition")
                .accessibilityValue(model.isGemmaAssistanceRequested ? "On" : "Off")
                .accessibilityHint(StudioGemmaAssistancePresentation.toggleHelp)
                .accessibilityIdentifier(StudioControlID.Settings.gemmaAssistance)

                LabeledContent("Local model") {
                    Label(presentation.statusTitle, systemImage: presentation.symbol)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Local model status: \(presentation.statusTitle)")
                .accessibilityHint(presentation.statusDetail)
                .accessibilityIdentifier(StudioControlID.Settings.gemmaStatus)

                Text(presentation.statusDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier(StudioControlID.Settings.gemmaStatusDetail)
            }

            Section("Setup Assistant") {
                Text("Choose media, review setup checks, and create a disabled profile draft for the Profile Editor. Guided setup works without AI.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                LabeledContent("Apple on-device advice") {
                    Label(setupAvailability.title, systemImage: setupAvailability.isAvailable ? "sparkles" : "info.circle")
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Setup Assistant advice: \(setupAvailability.title)")
                .accessibilityHint(setupAvailability.detail)
                .accessibilityIdentifier("settings.aiFeatures.setupAssistantStatus")
                Text(setupAvailability.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("settings.aiFeatures.setupAssistantStatusDetail")
                Button("Open Setup Assistant", systemImage: "sparkles") {
                    Task { @MainActor in
                        activateMainWorkspace()
                        await Task.yield()
                        model.presentSetupAssistant()
                    }
                }
                .help("Open guided setup in the main workspace. Advice is generated only when you request it.")
                .accessibilityIdentifier("settings.aiFeatures.openSetupAssistant")
            }

            Section("Privacy and scope") {
                Label("Private, on-device suggestions", systemImage: "lock.shield")
                    .font(.headline)
                Text("The local model helps recognize ISO media separately from Setup Assistant. Optional Apple on-device advice explains verified setup facts on this Mac. Neither feature starts services or publishes a profile.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                DisclosureGroup("How assistance works") {
                    Text(StudioGemmaAssistancePresentation.capabilityDetail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(StudioGemmaAssistancePresentation.deterministicFallbackDetail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("settings.aiFeatures.details")
            }
        }
        .studioSettingsFormSurface()
    }

    private var advancedSettings: some View {
        Form {
            Section("Diagnostics") {
                LabeledContent("Service logging", value: "Default")
                VStack(alignment: .leading, spacing: StudioSpacing.small) {
                    Button("Copy Support Summary", systemImage: "doc.on.doc") {
                        copyReport(model.supportSummary(build: buildInfo), confirming: .summary)
                    }
                    .help("Copy app version, build, status and counts only.")
                    .accessibilityHint("Excludes names, addresses, paths and log text.")
                    .accessibilityIdentifier(StudioControlID.Settings.copySupportSummary)
                    Text("Includes app version, build, status and counts. Excludes names, addresses, paths and log text.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: StudioSpacing.small) {
                    Button("Copy Diagnostics and Activity") { copyDetailedReport() }
                        .studioControlAvailability(diagnosticCopyAvailability)
                        .accessibilityIdentifier(StudioControlID.Settings.copyDiagnostics)
                    Text("This detailed report can include addresses, file paths and device details. Review it before sharing.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let reportCopyStatus {
                    Text(reportCopyStatus)
                        .font(.callout)
                        .accessibilityIdentifier(StudioControlID.Settings.reportCopyStatus)
                }
            }
            Section("Onboarding") {
                Button(hasCompletedOnboarding ? "Review Guided App Setup" : "Resume Guided App Setup", action: showGuidedAppSetup)
                .help("Open guided app setup. The profile Setup Assistant is available separately under AI features.")
                .accessibilityIdentifier(StudioControlID.Settings.onboarding)
            }
            Section("Service adapter") {
                LabeledContent("Current mode", value: model.serviceModeDescription)
                LabeledContent("Snapshot revision", value: "\(model.snapshot.revision)")
            }
        }
        .studioSettingsFormSurface()
        .onDisappear { reportCopyStatus = nil }
    }

    private func settingsRow(_ section: SettingsSection) -> some View {
        let isSelected = selection == section
        let isHovered = hoveredSection == section
        let selectedForeground = colorScheme == .dark ? Color.white : StudioPalette.activeBlue
        let inactiveIcon = colorScheme == .dark
            ? Color.white.opacity(0.82)
            : StudioPalette.activeBlue
        let visualState: StudioSidebarRowVisualState = isSelected
            ? .selected
            : isHovered ? .hovered : .inactive

        return Button {
            selection = section
            focusedSection = section
        } label: {
            Label {
                Text(section.title)
            } icon: {
                Image(systemName: section.symbol)
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(
                        isSelected
                            ? selectedForeground
                            : isHovered ? StudioPalette.interactiveTiffany : inactiveIcon
                    )
                    .frame(width: 18)
            }
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(
                    isSelected
                        ? selectedForeground
                        : isHovered ? StudioPalette.interactiveTiffany : Color.primary
                )
                .padding(.horizontal, StudioSpacing.medium)
                .padding(.vertical, 7)
                .background { StudioSidebarRowBackground(state: visualState) }
                .contentShape(
                    RoundedRectangle(cornerRadius: StudioRadius.button, style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .focused($focusedSection, equals: section)
        .listRowInsets(.init(
            top: 2,
            leading: StudioSpacing.small,
            bottom: 2,
            trailing: StudioSpacing.small
        ))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .help(section.title)
        .accessibilityLabel(section.title)
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(StudioControlID.Settings.section(section.id))
        .onHover { isHovering in
            hoveredSection = isHovering ? section : nil
        }
    }

    private func moveSettingsSelection(_ direction: MoveCommandDirection) {
        let nextSection = switch direction {
        case .up: SettingsSection.moved(from: selection, offset: -1)
        case .down: SettingsSection.moved(from: selection, offset: 1)
        default: selection
        }
        guard nextSection != selection else { return }
        selection = nextSection
        focusedSection = nextSection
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
        .studioSettingsFormSurface()
    }

    private func copyDetailedReport() {
        let report = StudioDetailedReport.combined(
            preflight: model.preflightState,
            diagnostics: model.snapshot.diagnostics,
            activity: model.snapshot.activity
        )
        copyReport(report, confirming: .detailed)
    }

    private func copyReport(_ text: String, confirming action: StudioReportClipboard.Confirmation) {
        let copied = StudioReportClipboard.copy(text, confirming: action)
        reportCopyStatus = copied ? action.rawValue : StudioReportClipboard.failureMessage
    }

    private func binding<Value>(_ keyPath: ReferenceWritableKeyPath<StudioAppModel, Value>) -> Binding<Value> {
        Binding(get: { model[keyPath: keyPath] }, set: { model[keyPath: keyPath] = $0 })
    }

    private var interfaceSelection: Binding<String> {
        Binding(get: { model.interfaceName }, set: { model.selectNetworkInterface($0) })
    }

    private var networkConfigurationAvailability: StudioControlAvailability {
        model.shouldOfferServerStop
            ? .disabled(networkBindingLockDetail)
            : .enabled("Change the wired interface or local bind endpoint and invalidate prior preflight evidence.")
    }

    private var networkBindingLockDetail: String {
        let hasObservedRunningService = model.snapshot.services.contains {
            model.presentedServiceAvailability(for: $0) == .available
                && [.running, .starting, .stopping].contains($0.lifecycle)
        }
        if hasObservedRunningService {
            return "Stop PXE services in Network before changing this connection."
        }
        return "Service status is unconfirmed. Refresh observations before changing this connection. If it remains unavailable, open Diagnostics."
    }

    private func openWorkspace(_ destination: StudioDestination) {
        model.navigate(to: destination)
        activateMainWorkspace()
    }

    private func showGuidedAppSetup() {
        activateMainWorkspace()
        if hasCompletedOnboarding { onboardingStep = 0 }
        hasCompletedOnboarding = false
        model.isShowingOnboarding = true
    }

    private func activateMainWorkspace() {
        if !StudioMainWindowFocus.activateExistingWorkspace() {
            openWindow(id: "main")
            NSApp.activate()
        }
    }

    private func openRecipeEditor() {
        if recipeSigning == nil {
            recipeSigning = model.makeLocalRecipeSigningWorkflow(session: recipeAuthoring)
        }
        isShowingRecipeAuthoring = true
    }

    private var localRecipeRollbackRequiresOffline: Bool {
        [model.recipePackListing.active, model.recipePackListing.previous]
            .compactMap { $0 }.contains { LocalRecipePackScope.isLocal($0.packID) }
    }

    private func recipePackOperationAvailability(
        _ targetID: String,
        help: String,
        requiresOffline: Bool = false
    ) -> StudioControlAvailability {
        if model.isRecipePackOperationRunning(targetID) {
            return .disabled("Wait for the current recipe-pack operation to finish.")
        }
        if !model.canManageRecipePacks { return .disabled(model.recipePackManagementHelp) }
        if requiresOffline && (model.snapshot.phase != .offline || model.activeWorkCount != 0) {
            return .disabled("Stop PXE and wait for active preparation before activating or rolling back a local recipe.")
        }
        return .enabled(help)
    }

    private var helperRepairAvailability: StudioControlAvailability {
        model.canRepairHelper
            ? .enabled("Re-register the stopped app-managed helper.")
            : .disabled("Stop services and wait for active work, updates, and helper maintenance before repair.")
    }

    private var helperRemovalAvailability: StudioControlAvailability {
        model.canUnregisterHelper
            ? .enabled("Review removal of the stopped app-managed helper.")
            : .disabled("Stop services and wait for active work, updates, and helper maintenance before removal.")
    }

    private var diagnosticCopyAvailability: StudioControlAvailability {
        model.snapshot.diagnostics.isEmpty && model.snapshot.activity.isEmpty
            ? .disabled("No diagnostic or activity evidence is available to copy.")
            : .enabled("Copy all diagnostics and activity. Review addresses, paths and device details before sharing.")
    }

    private func chooseRecipePack() {
        guard let window = NSApp.mainWindow ?? NSApp.windows.first(where: { $0.canBecomeMain }) else { return }
        let panel = NSOpenPanel()
        panel.title = "Install signed recipe pack"
        panel.message = "Choose a bounded .pxerecipepack archive. It will be verified before installation."
        panel.allowedContentTypes = [StudioRecipePackDocument.contentType]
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

extension StudioDetailedReport {
    /// Only the explicit detailed action includes recovery instructions and event text.
    static func combined(
        preflight: StudioPreflightState,
        diagnostics: [StudioDiagnosticCheck],
        activity: [StudioActivityEvent]
    ) -> String {
        let checks = diagnostics.map { check in
            "[\(check.status.rawValue)] \(check.title): \(check.detail)"
                + (check.remediation.map { "\nRemediation: \($0)" } ?? "")
        }
        let events = activity.map { event in
            "[Activity] [\(event.reportTimestamp)] [\(event.level.rawValue)] \(event.title): \(event.detail)"
        }
        return text(preflight: preflight, diagnostics: checks, activity: events)
    }
}

/// Keep the Settings window in unified native toolbar chrome so SwiftUI's
/// single system-owned NavigationSplitView toggle remains aligned with the
/// traffic lights on macOS 27. This bridge owns no button, action, hit target,
/// or accessibility element.
private struct StudioSettingsUnifiedToolbarBridge: NSViewRepresentable {
    func makeNSView(context: Context) -> StudioSettingsUnifiedToolbarView {
        StudioSettingsUnifiedToolbarView(frame: .zero)
    }

    func updateNSView(_ nsView: StudioSettingsUnifiedToolbarView, context: Context) {
        nsView.applyToolbarStyle()
    }
}

@MainActor
private final class StudioSettingsUnifiedToolbarView: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        setAccessibilityElement(false)
        applyToolbarStyle()
    }

    func applyToolbarStyle() {
        guard let window, window.toolbarStyle != .unified else { return }
        window.toolbarStyle = .unified
    }
}

extension View {
    func studioSettingsFormSurface() -> some View {
        formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(StudioPalette.canvas)
    }
}
