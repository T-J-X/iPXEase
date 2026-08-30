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
            "Begins only after future server authority confirms the first activation; PXEase does not start a local trial timer."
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
        case .recognizePurchase: "Recognize Website Purchase"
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
            "Google sign-in is not configured by the website account service."
        case .signInApple:
            "Apple sign-in is not configured by the website account service."
        case .signInEmail:
            "Native email sign-in requires the reviewed OAuth runtime and redirect registration."
        case .recognizePurchase:
            "Website purchases cannot be recognized until an authenticated native entitlement projection is enabled."
        case .refreshEntitlement:
            "There is no enabled native account or licence refresh service."
        case .activateLicence:
            "Licence activation requires the reviewed native activation service and verification-key contract."
        case .viewPlans:
            "No approved website origin is configured for the plans handoff."
        case .changePlan:
            "Plan changes require an authoritative server capability and fresh-auth review."
        case .manageSubscription:
            "Subscription management requires an authenticated, allowlisted server handoff."
        case .cancelSubscription:
            "Cancellation requires the authoritative server preview and confirmation ceremony."
        }
    }
}

struct StudioNativeAccountShellState: Equatable, Sendable {
    let accountStatus = "Not connected"
    let serviceStatus = "Account services unavailable"
    let entitlementStatus = "Not verified"
    let recognizedPlan: StudioNativePlanReference? = nil
    let maskedLicenceKey: String? = nil

    static let unavailable = Self()

    func availability(for action: StudioNativeAccountAction) -> StudioControlAvailability {
        .disabled(action.unavailableReason)
    }
}

struct StudioSettingsView: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.studioAccessibilityOverrides) private var accessibilityOverrides
    @AppStorage(PXEasePreferenceKeys.hasCompletedOnboarding) private var hasCompletedOnboarding = false
    @AppStorage(PXEasePreferenceKeys.onboardingStep) private var onboardingStep = 0
    @State private var selection: SettingsSection = .general
    @FocusState private var focusedSection: SettingsSection?
    @State private var hoveredSection: SettingsSection?
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var isConfirmingHelperRemoval = false
    @State private var recipePackPendingRemoval: PXECore.RecipePackRecord?
    @State private var isConfirmingRecipeRollback = false
    private let buildInfo = StudioBuildInfo()

    private var effectiveReduceMotion: Bool {
        accessibilityOverrides.reduceMotion ?? reduceMotion
    }

    private var effectiveReduceTransparency: Bool {
        accessibilityOverrides.reduceTransparency ?? reduceTransparency
    }

    private var increasedContrast: Bool {
        accessibilityOverrides.increasedContrast ?? (contrast == .increased)
    }

    enum SettingsSection: String, CaseIterable, Identifiable {
        case general
        case account
        case storage
        case appearance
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
                case .account: accountSettings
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
            .scrollContentBackground(.hidden)
            .background(StudioPalette.canvas)
            .environment(\.controlSize, .regular)
            .navigationTitle(selection.title)
        }
        .navigationSplitViewStyle(.balanced)
        .toolbar(removing: .sidebarToggle)
        .groupBoxStyle(StudioControlRoomGroupBoxStyle())
        // Keep system-owned Settings chrome visible. Hiding this background on
        // macOS 27 beta makes the automatic Show Sidebar item enter the
        // traffic-light exclusion region after the sidebar collapses.
        .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
        .background {
            ZStack {
                StudioWorkspaceBackground()
                StudioSettingsStandardSidebarToolbarItem(
                    columnVisibility: $columnVisibility
                )
            }
        }
        .alert(
            "PXEase couldn’t complete that action",
            isPresented: Binding(
                get: { model.presentedError != nil },
                set: { if !$0 { model.presentedError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { model.presentedError = nil }
                .accessibilityIdentifier(StudioControlID.Settings.alertOK)
        } message: {
            Text(model.presentedError ?? "Unknown error")
        }
    }

    private var generalSettings: some View {
        Form {
            Section("App behavior") {
                Toggle("Show PXEase in the menu bar", isOn: binding(\.showMenuBarItem))
                    .accessibilityIdentifier(StudioControlID.Settings.menuBarItem)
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
        .studioSettingsFormSurface()
    }

    private var accountSettings: some View {
        let account = StudioNativeAccountShellState.unavailable

        return Form {
            Section("Account") {
                LabeledContent("Connection", value: account.accountStatus)
                    .accessibilityIdentifier(StudioControlID.Settings.accountConnection)
                LabeledContent("Service", value: account.serviceStatus)
                    .accessibilityIdentifier(StudioControlID.Settings.accountService)
                Text("PXEase has no enabled native sign-in service. It cannot recognize a website purchase or infer account access from a browser return.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: StudioSpacing.small) {
                    accountActionButton(.signInGoogle, account: account)
                    accountActionButton(.signInApple, account: account)
                    accountActionButton(.signInEmail, account: account)
                }
            }

            Section("Licence & entitlement") {
                LabeledContent("Entitlement", value: account.entitlementStatus)
                    .accessibilityIdentifier(StudioControlID.Settings.accountEntitlement)
                LabeledContent(
                    "Recognized plan",
                    value: account.recognizedPlan?.title ?? "No recognized website entitlement"
                )
                .accessibilityIdentifier(StudioControlID.Settings.accountPlan)
                LabeledContent(
                    "Licence key",
                    value: account.maskedLicenceKey ?? "Unavailable"
                )
                .accessibilityIdentifier(StudioControlID.Settings.accountLicenceKey)

                Text("No plan is assumed. Trial begins only from future server authority, and PXEase never stores or asks for a full licence key in this unavailable state.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: StudioSpacing.small) {
                    accountActionButton(.recognizePurchase, account: account)
                    accountActionButton(.refreshEntitlement, account: account)
                    accountActionButton(.activateLicence, account: account)
                }
            }

            Section("Website plan guide") {
                ForEach(StudioNativePlanReference.allCases) { plan in
                    LabeledContent(plan.title) {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(plan.price)
                            Text(plan.scope)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 390, alignment: .trailing)
                        }
                    }
                }

                Text("Plan information is reference-only. Checkout and account handoff remain unavailable until an approved website origin and authenticated native service are configured.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: StudioSpacing.small) {
                    accountActionButton(.viewPlans, account: account)
                    accountActionButton(.changePlan, account: account)
                }
            }

            Section("Subscription") {
                LabeledContent("Management", value: "Unavailable")
                Text("Business billing is managed by the organisation unless a future verified organisation context grants authority.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: StudioSpacing.small) {
                    accountActionButton(.manageSubscription, account: account)
                    accountActionButton(.cancelSubscription, account: account)
                }
            }

            Section("Installed app") {
                LabeledContent("Version", value: buildInfo.version)
                LabeledContent("Build", value: buildInfo.build)
                LabeledContent("Release channel", value: buildInfo.releaseChannel)
                Text("These values describe this local application build only; they do not prove an account, purchase, entitlement, update right, or subscription.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .studioSettingsFormSurface()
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
            windowsDriverSourcesSection
            StudioLibraryOrganizationSettings()
            Section {
                Text("Changing the managed-library location is not part of the current helper contract. PXEase never serves files outside this library.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .studioSettingsFormSurface()
    }

    private var windowsDriverSourcesSection: some View {
        Section("Windows driver sources") {
            Text("Review-only inventory summaries for RST/VMD and extracted INF folders. PXEase stores no path authority here and does not extract, inject, or publish these sources.")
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
                    description: Text(model.windowsDriverSourceFailure ?? "Add a bounded source review in a future WinPE workflow.")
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
                        ? "Extraction is not implemented; this source cannot be used for injection."
                        : "Inventory facts are advisory until a qualified WinPE workflow binds them to a target.",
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
                TextField("HTTP port", value: binding(\.httpPort), format: .number)
                    .font(.body.monospaced())
                    .studioControlAvailability(networkConfigurationAvailability)
                    .accessibilityIdentifier(StudioControlID.Settings.networkHTTPPort)
                LabeledContent("Address allocation", value: "Router only (ProxyDHCP)")
            }

            Section {
                Label(
                    model.shouldOfferServerStop ? "Binding settings are locked until every service is offline." : "ProxyDHCP is the only supported addressing mode.",
                    systemImage: model.shouldOfferServerStop ? "lock.fill" : "checkmark.shield.fill"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .studioSettingsFormSurface()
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
                            .studioControlAvailability(model.recipePackManagementControlAvailability)
                            .accessibilityIdentifier(StudioControlID.Settings.recipeRollback)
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
        .studioSettingsFormSurface()
        .onAppear { model.refreshRecipePacks() }
        .confirmationDialog(
            "Roll back the active recipe pack?",
            isPresented: $isConfirmingRecipeRollback,
            titleVisibility: .visible
        ) {
            Button("Roll Back Recipe Pack", role: .destructive) {
                isConfirmingRecipeRollback = false
                model.rollbackRecipePack()
            }
            .accessibilityIdentifier(StudioControlID.Settings.recipeRollbackConfirm)
            Button("Cancel", role: .cancel) { isConfirmingRecipeRollback = false }
                .accessibilityIdentifier(StudioControlID.Settings.recipeRollbackCancel)
        } message: {
            Text("PXEase will activate the recorded previous signed pack, republish boot scripts, and reevaluate image readiness against exact recipe identities.")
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
                        .studioControlAvailability(recipePackOperationAvailability(record.id, help: "Activate this exact signed pack and republish against its recipe identities."))
                        .accessibilityIdentifier(StudioControlID.Settings.recipe("activate", id: record.id))
                    Button("Remove…", role: .destructive) { recipePackPendingRemoval = record }
                        .studioControlAvailability(recipePackOperationAvailability(record.id, help: "Review removal of this inactive installed recipe pack."))
                        .accessibilityIdentifier(StudioControlID.Settings.recipe("remove", id: record.id))
                } else if record.state == .previous {
                    Button("Roll Back…") { isConfirmingRecipeRollback = true }
                        .studioControlAvailability(recipePackOperationAvailability("rollback", help: "Review activation of the recorded previous signed pack."))
                        .accessibilityIdentifier(StudioControlID.Settings.recipeRollback)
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
                LabeledContent("Lifecycle", value: model.helperLifecycleDescription)
                LabeledContent("Service mode", value: model.serviceModeDescription)
                StudioHelperApprovalControl()
                Text("Registration and server start are separate explicit actions. Launching the GUI never opens a listener.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if model.helperStatus == .enabled && !model.helperRegistrationIsInstallerManaged {
                    HStack {
                        Button("Repair Registration") { model.repairHelper() }
                            .studioControlAvailability(helperRepairAvailability)
                            .accessibilityIdentifier(StudioControlID.Settings.helperRepair)
                        Button("Remove Privileged Helper", role: .destructive) {
                            isConfirmingHelperRemoval = true
                        }
                        .studioControlAvailability(helperRemovalAvailability)
                        .accessibilityIdentifier(StudioControlID.Settings.helperRemove)
                    }
                }
                if model.helperStatus == .enabled && model.helperRegistrationIsInstallerManaged {
                    Text("This local helper is owned by the administrator-approved package. Reinstall the package to repair it; stop the helper before using the package uninstall command.")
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
            Section("Management owner") {
                Text("PXEase uses in-process local user management for library, catalog, and boot profiles.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Text("Authority")
                    Spacer()
                    Text("Local User Account")
                        .foregroundStyle(StudioPalette.mint)
                }
            }
            Section("Network safety") {
                Label("ProxyDHCP only", systemImage: "checkmark.shield.fill")
                Label("Managed-library content root", systemImage: "folder.badge.gearshape")
                Label("Explicit Start and Stop", systemImage: "power")
            }
        }
        .studioSettingsFormSurface()
        .confirmationDialog(
            "Remove the privileged helper?",
            isPresented: $isConfirmingHelperRemoval,
            titleVisibility: .visible
        ) {
            Button("Remove Helper", role: .destructive) { model.unregisterHelper() }
                .studioControlAvailability(helperRemovalAvailability)
                .accessibilityIdentifier(StudioControlID.Settings.helperRemovalConfirm)
            Button("Cancel", role: .cancel) {
                isConfirmingHelperRemoval = false
            }
            .accessibilityIdentifier(StudioControlID.Settings.helperRemovalCancel)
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

    private var appearanceSettings: some View {
        Form {
            Section("Appearance") {
                Picker("PXEase appearance", selection: binding(\.appearancePreference)) {
                    ForEach(StudioAppearancePreference.allCases) { preference in
                        Text(preference.title).tag(preference)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier(StudioControlID.Settings.appearance)

                LabeledContent("Current appearance", value: colorScheme == .dark ? "Dark" : "Light")
                LabeledContent("Policy", value: model.appearancePreference.title)
            }
            Section("Accessibility") {
                LabeledContent("Reduce Motion", value: effectiveReduceMotion ? "On" : "Off")
                LabeledContent("Reduce Transparency", value: effectiveReduceTransparency ? "On" : "Off")
                LabeledContent("Increase Contrast", value: increasedContrast ? "On" : "Off")
            }
            Section {
                Text("System follows the current macOS appearance. Light and Dark apply only to PXEase; accessibility settings always continue to follow macOS.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .studioSettingsFormSurface()
    }

    private var advancedSettings: some View {
        Form {
            Section("Diagnostics") {
                LabeledContent("Service logging", value: "Helper-managed default")
                Button("Copy Diagnostic Summary") { copyDiagnosticSummary() }
                    .studioControlAvailability(diagnosticCopyAvailability)
                    .accessibilityIdentifier(StudioControlID.Settings.copyDiagnostics)
            }
            Section("Onboarding") {
                Button(hasCompletedOnboarding ? "Show Setup Assistant Again" : "Resume Setup Assistant") {
                    if hasCompletedOnboarding { onboardingStep = 0 }
                    hasCompletedOnboarding = false
                    model.isShowingOnboarding = true
                }
                .help("Open the resumable setup assistant without starting services automatically.")
                .accessibilityIdentifier(StudioControlID.Settings.onboarding)
            }
            Section("Power Features") {
                Toggle("Enable Advanced Mode", isOn: Binding(
                    get: { model.isAdvancedModeEnabled },
                    set: { model.isAdvancedModeEnabled = $0 }
                ))
                .accessibilityIdentifier(StudioControlID.Settings.advancedMode)
                Text("Enables authoritative first-party Swift DHCP server options, raw capture diagnostic lanes, and power-user network overrides.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Service adapter") {
                LabeledContent("Current mode", value: model.serviceModeDescription)
                LabeledContent("Snapshot revision", value: "\(model.snapshot.revision)")
            }
        }
        .studioSettingsFormSurface()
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
                            .accessibilityIdentifier(StudioControlID.Settings.aboutGitHub)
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
        .studioSettingsFormSurface()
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

    private func accountActionButton(
        _ action: StudioNativeAccountAction,
        account: StudioNativeAccountShellState
    ) -> some View {
        Button(action.title, systemImage: action.symbol) {
            model.presentedError = action.unavailableReason
        }
        .studioControlAvailability(account.availability(for: action))
        .accessibilityIdentifier(action.controlID)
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

    private var networkConfigurationAvailability: StudioControlAvailability {
        model.shouldOfferServerStop
            ? .disabled("Stop PXE services and wait for the daemon to report Offline before changing its binding.")
            : .enabled("Change the wired interface or local bind endpoint and invalidate prior preflight evidence.")
    }

    private func recipePackOperationAvailability(
        _ targetID: String,
        help: String
    ) -> StudioControlAvailability {
        if model.isRecipePackOperationRunning(targetID) {
            return .disabled("Wait for the current recipe-pack operation to finish.")
        }
        if !model.canManageRecipePacks { return .disabled(model.recipePackManagementHelp) }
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
            : .enabled("Copy the current diagnostic and activity summary to the clipboard.")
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

/// macOS 27 beta currently moves SwiftUI's private NavigationSplitView
/// sidebar item into the traffic-light exclusion region when the Settings
/// sidebar collapses. AppKit explicitly guarantees that a left titlebar
/// accessory is placed adjacent to, and to the right of, the traffic lights,
/// so use that documented integration gap for this one window action.
private struct StudioSettingsStandardSidebarToolbarItem: NSViewRepresentable {
    @Binding var columnVisibility: NavigationSplitViewVisibility

    func makeNSView(context: Context) -> StudioSettingsToolbarRepairView {
        let view = StudioSettingsToolbarRepairView(frame: .zero)
        configure(view)
        return view
    }

    func updateNSView(_ nsView: StudioSettingsToolbarRepairView, context: Context) {
        configure(nsView)
        nsView.repairToolbarIfNeeded()
    }

    private func configure(_ view: StudioSettingsToolbarRepairView) {
        let binding = $columnVisibility
        view.configure(
            sidebarIsVisible: columnVisibility != .detailOnly,
            toggle: {
                binding.wrappedValue = binding.wrappedValue == .detailOnly
                    ? .all
                    : .detailOnly
            }
        )
    }
}

@MainActor
private final class StudioSettingsToolbarRepairView: NSView {
    private weak var installedWindow: NSWindow?
    private var accessoryController: StudioSettingsSidebarAccessoryController?
    private var isRepairing = false
    private var sidebarIsVisible = true
    private var toggle: (@MainActor () -> Void)?

    func configure(
        sidebarIsVisible: Bool,
        toggle: @escaping @MainActor () -> Void
    ) {
        self.sidebarIsVisible = sidebarIsVisible
        self.toggle = toggle
        accessoryController?.configure(
            sidebarIsVisible: sidebarIsVisible,
            toggle: toggle
        )
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        repairToolbarIfNeeded()
    }

    func repairToolbarIfNeeded() {
        guard !isRepairing, let window else { return }
        isRepairing = true
        defer { isRepairing = false }

        // On macOS 27, leading titlebar accessories in the preference style
        // occupy a separate row above the traffic lights. Unified chrome keeps
        // this window action in the same native titlebar row as the standard
        // window controls.
        if window.toolbarStyle != .unified {
            window.toolbarStyle = .unified
        }

        let controller: StudioSettingsSidebarAccessoryController
        if installedWindow === window, let accessoryController {
            controller = accessoryController
        } else if let existing = window.titlebarAccessoryViewControllers.first(where: {
            $0 is StudioSettingsSidebarAccessoryController
        }) as? StudioSettingsSidebarAccessoryController {
            controller = existing
            accessoryController = existing
            installedWindow = window
        } else {
            let newController = StudioSettingsSidebarAccessoryController()
            window.addTitlebarAccessoryViewController(newController)
            controller = newController
            accessoryController = newController
            installedWindow = window
        }
        if let toggle {
            controller.configure(
                sidebarIsVisible: sidebarIsVisible,
                toggle: toggle
            )
        }
    }

}

@MainActor
private final class StudioSettingsSidebarAccessoryController: NSTitlebarAccessoryViewController {
    private let button = NSButton()
    private var sidebarIsVisible = true
    private var toggle: (@MainActor () -> Void)?

    override func loadView() {
        layoutAttribute = .left

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 44, height: 52))
        button.translatesAutoresizingMaskIntoConstraints = false
        button.bezelStyle = .toolbar
        button.image = NSImage(
            systemSymbolName: "sidebar.leading",
            accessibilityDescription: nil
        )
        button.imagePosition = .imageOnly
        button.target = self
        button.action = #selector(toggleSidebar(_:))
        button.toolTip = "Hide Sidebar"
        button.identifier = NSUserInterfaceItemIdentifier(StudioControlID.Settings.sidebar)
        button.setAccessibilityIdentifier(StudioControlID.Settings.sidebar)
        button.setAccessibilityLabel("Hide Sidebar")
        button.setAccessibilityValue("Expanded")
        container.addSubview(button)
        NSLayoutConstraint.activate([
            button.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            button.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            button.widthAnchor.constraint(equalToConstant: 32),
            button.heightAnchor.constraint(equalToConstant: 32),
        ])
        view = container
    }

    @objc private func toggleSidebar(_ sender: NSButton) {
        guard let toggle else { return }
        toggle()
        sidebarIsVisible.toggle()
        refreshState()
    }

    func configure(
        sidebarIsVisible: Bool,
        toggle: @escaping @MainActor () -> Void
    ) {
        self.sidebarIsVisible = sidebarIsVisible
        self.toggle = toggle
        refreshState()
    }

    private func refreshState() {
        guard isViewLoaded else { return }
        let label = sidebarIsVisible ? "Hide Sidebar" : "Show Sidebar"
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.setAccessibilityValue(sidebarIsVisible ? "Expanded" : "Collapsed")
    }
}

private extension View {
    func studioSettingsFormSurface() -> some View {
        formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(StudioPalette.canvas)
    }
}
