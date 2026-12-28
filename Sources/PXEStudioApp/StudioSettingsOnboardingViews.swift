import AppKit
import PXECore
import SwiftUI

struct StudioOnboardingView: View {
    @Environment(StudioAppModel.self) private var model
    let completion: () -> Void
    let postpone: () -> Void

    @State private var step: Int
    @State private var isShowingImageImporter = false
    private let scrollTopID = "onboarding.scrollTop"
    private let steps = StudioGuidedSetupProgress.titles

    init(
        completion: @escaping () -> Void,
        postpone: @escaping () -> Void = {}
    ) {
        self.completion = completion
        self.postpone = postpone
        _step = State(initialValue: StudioGuidedSetupProgress.normalizedStep(
            UserDefaults.standard.integer(forKey: PXEasePreferenceKeys.onboardingStep)
        ))
    }

    var body: some View {
        ZStack {
            StudioWorkspaceBackground()

            VStack(spacing: 0) {
                stepIndicator
                    .padding(.horizontal, StudioSpacing.page)
                    .padding(.top, StudioSpacing.xLarge)
                    .accessibilityIdentifier("onboarding.progress")

                GeometryReader { viewport in
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(spacing: 0) {
                                Color.clear
                                    .frame(height: 0)
                                    .id(scrollTopID)

                                currentStep
                                    .frame(
                                        maxWidth: .infinity,
                                        minHeight: viewport.size.height,
                                        alignment: .center
                                    )
                                    .id(step)
                            }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .accessibilityIdentifier("onboarding.content")
                        .onChange(of: step) { _, _ in
                            var transaction = Transaction()
                            transaction.disablesAnimations = true
                            withTransaction(transaction) {
                                proxy.scrollTo(scrollTopID, anchor: .top)
                            }
                        }
                    }
                }

                Divider()

                onboardingFooter
            }
        }
        .frame(minWidth: 680, idealWidth: 760, maxWidth: 820, minHeight: 560, idealHeight: 640, maxHeight: 720)
        .interactiveDismissDisabled()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("onboarding.step.\(step)")
        .fileImporter(
            isPresented: $isShowingImageImporter,
            allowedContentTypes: [.pxeISOImage],
            allowsMultipleSelection: false,
            onCompletion: model.handleImportResult
        )
        .onAppear {
            step = min(max(step, 0), steps.count - 1)
            UserDefaults.standard.set(step, forKey: PXEasePreferenceKeys.onboardingStep)
            model.refreshHelperStatus()
            model.reconcileServiceState()
            model.refreshNetworkInterfaces()
        }
    }

    @ViewBuilder
    private var currentStep: some View {
        switch step {
        case 0: welcomeStep
        case 1: helperStep
        case 2: networkStep
        case 3: routerStep
        case 4: storageStep
        case 5: imageStep
        case 6: profileStep
        case 7: diagnosticsStep
        default: readyStep
        }
    }

    private var onboardingFooter: some View {
        HStack {
            Button("Set Up Later") { postpone() }
                .help("Close setup without marking it complete; this step is remembered")
                .accessibilityIdentifier(StudioControlID.Onboarding.postpone)
            if step > 0 {
                Button("Back") { changeStep(to: step - 1) }
                    .help("Return to the previous setup step.")
                    .accessibilityIdentifier(StudioControlID.Onboarding.back)
            }
            Spacer()
            Text("Step \(step + 1) of \(steps.count)")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button(step == steps.count - 1 ? "Enter IPXease" : "Continue") {
                if step == steps.count - 1 { completion() }
                else { changeStep(to: step + 1) }
            }
            .buttonStyle(.borderedProminent)
            .tint(StudioPalette.primaryAction)
            .keyboardShortcut(.defaultAction)
            .studioControlAvailability(continueAvailability)
            .accessibilityIdentifier(StudioControlID.Onboarding.continueButton)
        }
        .padding(StudioSpacing.large)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("onboarding.footer")
    }

    private var stepIndicator: some View {
        VStack(spacing: StudioSpacing.small) {
            ProgressView(value: Double(step + 1), total: Double(steps.count))
            HStack {
                Text(steps[step]).font(.caption.weight(.semibold))
                Spacer()
                Text("\(step + 1) of \(steps.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Setup progress")
        .accessibilityValue("Step \(step + 1) of \(steps.count): \(steps[step])")
    }

    private var welcomeStep: some View {
        VStack(spacing: StudioSpacing.xLarge) {
            StudioApplicationIcon()
                .frame(width: 72, height: 72)
                .accessibilityHidden(true)

            VStack(spacing: 9) {
                Text("Welcome to IPXease")
                    .font(.title.weight(.semibold))
                Text("Prepare this Mac for network installation while your router continues to assign IP addresses. You can explore the app and start serving when you’re ready.")
                    .font(StudioTypography.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 560)
            }

            HStack(spacing: 24) {
                welcomeFeature("ProxyDHCP", "shield.checkered")
                welcomeFeature("Read-only media", "opticaldisc")
                welcomeFeature("Live sessions", "waveform.path.ecg")
            }

            Button("Skip Guided Setup", systemImage: "arrow.right") {
                completion()
            }
            .buttonStyle(.bordered)
            .tint(StudioPalette.cyan)
            .help("Mark setup complete without starting services or claiming readiness.")
            .accessibilityIdentifier(StudioControlID.Onboarding.skip)
        }
        .padding(StudioSpacing.section)
    }

    private var helperStep: some View {
        VStack(spacing: StudioSpacing.xLarge) {
            onboardingSymbol("lock.shield.fill", tint: StudioPalette.indigo)
            VStack(spacing: 8) {
                Text("Enable the network helper").font(.title.bold())
                Text("The helper handles network services that need administrator access. Images and profiles remain available without it. Enabling the helper does not start the server.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 560)
            }

            GroupBox {
                VStack(spacing: StudioSpacing.medium) {
                    StudioHelperApprovalControl()
                    Divider()
                    evidenceRow(
                        title: "Helper status",
                        detail: model.usesPrivilegedRunner ? model.helperStatusTitle : "Not needed for this workspace",
                        passed: helperRegistrationPassed
                    )
                    Divider()
                    evidenceRow(
                        title: "Workspace access",
                        detail: "Your local Mac account",
                        passed: true
                    )
                }
            }
            .frame(maxWidth: 580)

            Button("Refresh Helper Status", systemImage: "arrow.clockwise") {
                model.refreshHelperStatus()
                model.reconcileServiceState()
            }
            .help("Check helper approval and current service status without starting the server.")
            .accessibilityIdentifier("onboarding.helper.refresh")
        }
        .padding(StudioSpacing.section)
    }

    private var storageStep: some View {
        VStack(spacing: 24) {
            onboardingSymbol("externaldrive.badge.plus", tint: StudioPalette.indigo)
            VStack(spacing: 8) {
                Text("Protected managed storage").font(.title.bold())
                Text("IPXease keeps its catalog and managed boot assets in the user-owned application library. Referenced original ISOs remain read-only and in place.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 520)
            }

            GroupBox {
                VStack(spacing: StudioSpacing.medium) {
                    HStack(spacing: 13) {
                        Image(systemName: "folder.fill").foregroundStyle(StudioPalette.cyan)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Managed library").font(.caption).foregroundStyle(.secondary)
                            Text(model.libraryLocation).font(.callout).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        Text("System managed")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Divider()
                    evidenceRow(
                        title: "Managed library preflight",
                        detail: libraryCheck?.detail ?? "Storage has not been checked",
                        passed: libraryEvidencePassed
                    )
                    Divider()
                    StudioLibrarySourcesManager(presentation: .onboarding)
                    Divider()
                    evidenceRow(
                        title: "Crash and usage sharing",
                        detail: "Off — IPXease does not send crash or usage reports",
                        passed: true
                    )
                }
            }
            .frame(maxWidth: 560)

            Label("Source folders are read-only discovery locations. Only validated files inside the managed library can be served.", systemImage: "lock.shield.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 540)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 44)
        .padding(.vertical, StudioSpacing.large)
    }

    private var networkStep: some View {
        VStack(spacing: 22) {
            onboardingSymbol("cable.connector.horizontal", tint: StudioPalette.cyan)
            VStack(spacing: 8) {
                Text("Connect the wired network").font(.title.bold())
                Text("Select the Ethernet interface attached to the same switch as your PXE clients.")
                    .font(.callout).foregroundStyle(.secondary)
            }

            GroupBox {
                VStack(spacing: 15) {
                    Picker("Interface", selection: interfaceSelection) {
                        if model.availableInterfaces.isEmpty {
                            Text("No active wired IPv4 interface").tag("")
                        }
                        ForEach(model.availableInterfaces) { interface in
                            Text(interface.menuTitle).tag(interface.name)
                        }
                    }
                    .studioControlAvailability(networkConfigurationAvailability)
                    .accessibilityIdentifier(StudioControlID.Onboarding.interface)
                    Divider()
                    evidenceRow(
                        title: "Selected wired IPv4",
                        detail: networkEvidencePassed
                            ? "\(model.interfaceName) · \(model.serverAddress)"
                            : "No active wired IPv4 interface selected",
                        passed: networkEvidencePassed
                    )
                    Button("Refresh Interfaces") { model.refreshNetworkInterfaces() }
                        .help("Refresh the active wired IPv4 interface inventory.")
                        .accessibilityIdentifier(StudioControlID.Onboarding.refreshInterfaces)
                }
            }
            .frame(maxWidth: 560)

            Text("Wi‑Fi is not offered for production PXE service binding. Network services remain stopped until the final explicit Start action.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 520)
        }
        .padding(40)
    }

    private var routerStep: some View {
        VStack(spacing: StudioSpacing.xLarge) {
            onboardingSymbol("network.badge.shield.half.filled", tint: StudioPalette.cyan)
            VStack(spacing: 8) {
                Text("Confirm router DHCP safety").font(.title.bold())
                Text("IPXease uses ProxyDHCP only. Diagnostics must prove the router remains the sole address authority for the selected interface.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 570)
            }

            GroupBox {
                VStack(spacing: StudioSpacing.medium) {
                    HStack {
                        Label(routerCheckTitle, systemImage: routerCheckSymbol)
                            .foregroundStyle(routerCheckColor)
                        Spacer()
                        Button(routerCheck == nil ? "Run Discovery" : "Run Again") {
                            model.runDiagnostics()
                        }
                        .studioControlAvailability(networkDiagnosticsAvailability)
                        .accessibilityIdentifier(StudioControlID.Onboarding.routerDiagnostics)
                    }
                    if model.isDiagnosticsRunning {
                        ProgressView()
                            .accessibilityLabel("Router safety diagnostics running")
                    }
                    Text("A passed result is bound to the current interface, server address, port, and ProxyDHCP configuration. Changing one makes the evidence stale.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: 590)
        }
        .padding(StudioSpacing.section)
    }

    private var imageStep: some View {
        VStack(spacing: StudioSpacing.xLarge) {
            onboardingSymbol("opticaldisc.fill", tint: StudioPalette.indigo)
            VStack(spacing: 8) {
                Text("Add and verify the first image").font(.title.bold())
                Text("Add an ISO and let IPXease inspect it. Only prepared, Ready media can appear in a network boot menu. Your original file stays untouched.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 570)
            }

            GroupBox {
                VStack(spacing: StudioSpacing.medium) {
                    if model.isPresentingCachedCatalog {
                        StudioCachedCatalogNotice(controlID: "onboarding.images.refreshCatalog")
                    } else {
                        evidenceRow(
                            title: "Ready image",
                            detail: firstReadyImage?.name ?? "No verified Ready image",
                            passed: firstReadyImage != nil
                        )
                    }
                    if model.isImporting {
                        ProgressView()
                            .accessibilityLabel("Image import and verification in progress")
                        Button("Cancel Import", role: .destructive) { model.cancelImport() }
                            .help("Cancel the current import and remove uncommitted managed files.")
                            .accessibilityIdentifier(StudioControlID.Onboarding.cancelImport)
                    } else {
                        Button("Import ISO…", systemImage: "square.and.arrow.down") {
                            isShowingImageImporter = true
                        }
                        .buttonStyle(.borderedProminent)
                        .studioControlAvailability(model.importImageControlAvailability)
                        .accessibilityIdentifier(StudioControlID.Onboarding.importISO)
                    }
                }
            }
            .frame(maxWidth: 580)

            Button("Open Image Library", systemImage: "opticaldisc") {
                openWorkspace(.images)
            }
            .help("Review imported media and preparation steps in the main workspace. Guided setup remembers this step.")
            .accessibilityIdentifier("onboarding.openImageLibrary")
        }
        .padding(StudioSpacing.section)
    }

    private var profileStep: some View {
        VStack(spacing: StudioSpacing.xLarge) {
            onboardingSymbol("list.bullet.rectangle.portrait.fill", tint: StudioPalette.cyan)
            VStack(spacing: 8) {
                Text("Create the first boot profile").font(.title.bold())
                Text("A boot profile chooses how to start prepared media. Review firmware, installation options, and any drivers in Boot Profiles before enabling it.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            GroupBox {
                VStack(spacing: StudioSpacing.medium) {
                    if model.isPresentingCachedCatalog {
                        StudioCachedCatalogNotice(controlID: "onboarding.profiles.refreshCatalog")
                    } else {
                        evidenceRow(
                            title: "Enabled profile with Ready media",
                            detail: firstReadyProfile?.name ?? "No qualifying boot profile",
                            passed: firstReadyProfile != nil
                        )
                    }
                    if let image = firstReadyImage, firstReadyProfile == nil {
                        Button("Create \(image.name) Profile", systemImage: "plus") {
                            createFirstProfile(from: image)
                        }
                        .buttonStyle(.borderedProminent)
                        .studioControlAvailability(profileCreationAvailability)
                        .accessibilityIdentifier(StudioControlID.Onboarding.createProfile)
                    }
                }
            }
            .frame(maxWidth: 580)

            Button("Open Boot Profiles", systemImage: "list.bullet.rectangle") {
                openWorkspace(.profiles)
            }
            .help("Configure a profile in the main workspace. Guided setup remembers this step.")
            .accessibilityIdentifier("onboarding.openBootProfiles")
        }
        .padding(StudioSpacing.section)
    }

    private var diagnosticsStep: some View {
        VStack(spacing: StudioSpacing.xLarge) {
            onboardingSymbol("stethoscope", tint: StudioPalette.indigo)
            VStack(spacing: 8) {
                Text("Run the complete preflight").font(.title.bold())
                Text("Preflight checks the current host, network, listener ports, storage, privileged runner, and router safety evidence.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 570)
            }

            GroupBox {
                VStack(spacing: StudioSpacing.medium) {
                    evidenceRow(
                        title: "Current configuration",
                        detail: model.preflightState.title,
                        passed: model.preflightState == .passed
                    )
                    Button(model.isDiagnosticsRunning ? "Running Checks…" : "Run All Checks", systemImage: "play.fill") {
                        model.runDiagnostics()
                    }
                    .buttonStyle(.borderedProminent)
                    .studioControlAvailability(networkDiagnosticsAvailability)
                    .accessibilityIdentifier(StudioControlID.Onboarding.runDiagnostics)
                }
            }
            .frame(maxWidth: 580)
        }
        .padding(StudioSpacing.section)
    }

    private var readyStep: some View {
        VStack(spacing: StudioSpacing.large) {
            onboardingSymbol("power", tint: StudioPalette.mint)
            VStack(spacing: 8) {
                Text(model.isConfirmedOnline ? "The boot network is serving" : "Your workspace is ready to explore").font(.title.bold())
                Text("Enter IPXease now, or start the network when you’re ready. Starting services does not confirm that a PC has booted or completed an installation.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 590)
            }

            GroupBox {
                VStack(spacing: StudioSpacing.medium) {
                    readyItems
                    StudioServerToggle()
                        .accessibilityIdentifier(StudioControlID.Onboarding.server)
                    evidenceRow(
                        title: "Network status",
                        detail: model.shellStatus.title,
                        passed: model.isConfirmedOnline
                    )
                }
            }
            .frame(maxWidth: 640)

            VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                Label("Connect the client by wired Ethernet to the same switch.", systemImage: "1.circle")
                Label("Select network boot in firmware without changing router DHCP.", systemImage: "2.circle")
                Label("Follow connected PCs in Deployments & Clients.", systemImage: "3.circle")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .contain)
        }
        .padding(StudioSpacing.xLarge)
    }

    private func welcomeFeature(_ title: String, _ symbol: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.title2).foregroundStyle(StudioPalette.cyan)
                .accessibilityHidden(true)
            Text(title).font(.caption.weight(.semibold))
        }
        .frame(width: 120)
        .accessibilityElement(children: .combine)
    }

    private func onboardingSymbol(_ symbol: String, tint: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 24, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: 44, height: 44)
            .accessibilityHidden(true)
    }

    private var readyItems: some View {
        VStack(spacing: StudioSpacing.small) {
            StudioPropertyRow(title: "Interface", value: model.interfaceName, symbol: "cable.connector")
            Divider()
            StudioPropertyRow(title: "Server address", value: model.serverAddress, symbol: "number", monospaced: true)
            Divider()
            StudioPropertyRow(title: "Preflight", value: model.preflightState.title, symbol: "stethoscope")
        }
    }

    private func evidenceRow(title: String, detail: String, passed: Bool) -> some View {
        HStack(spacing: StudioSpacing.medium) {
            Image(systemName: passed ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(passed ? StudioPalette.mint : Color.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .accessibilityElement(children: .combine)
    }

    private var helperRegistrationPassed: Bool {
        !model.usesPrivilegedRunner || model.helperStatus == .enabled
    }

    private var helperEvidencePassed: Bool {
        helperRegistrationPassed
    }

    private var managementOwnerEvidence: String {
        if !model.usesPrivilegedService { return "Not required by this composition" }
        if model.hasManagementOwner { return "The current local account is the approved machine-wide owner" }
        if model.helperStatus != .enabled { return "Enable the helper before establishing ownership" }
        return "Administrator approval is required once to establish or transfer ownership"
    }

    private var networkEvidencePassed: Bool {
        !model.interfaceName.isEmpty
            && !model.serverAddress.isEmpty
            && model.availableInterfaces.contains {
                $0.name == model.interfaceName && $0.address == model.serverAddress
            }
    }

    private var firstReadyImage: StudioBootImage? {
        guard !model.isPresentingCachedCatalog else { return nil }
        return model.snapshot.images.first { $0.readiness == .ready }
    }

    private var firstReadyProfile: StudioBootProfile? {
        guard !model.isPresentingCachedCatalog else { return nil }
        return model.snapshot.profiles.first { profile in
            guard profile.isEnabled, let imageID = profile.imageID else { return false }
            return model.snapshot.images.contains { $0.id == imageID && $0.readiness == .ready }
        }
    }

    private var canAdvance: Bool {
        let prerequisitePassed = switch step {
        case 0:
            true
        case 1:
            helperEvidencePassed
        case 2:
            networkEvidencePassed
        case 3:
            model.canCompleteNetworkOnboarding
        case 4:
            libraryEvidencePassed
        case 5:
            firstReadyImage != nil
        case 6:
            firstReadyProfile != nil
        case 7:
            model.preflightState == .passed
        default:
            false
        }
        return StudioGuidedSetupProgress.canAdvance(from: step, prerequisitePassed: prerequisitePassed)
    }

    private var continueAvailability: StudioControlAvailability {
        guard !canAdvance else {
            return .enabled(step == steps.count - 1 ? "Finish guided setup and enter the workspace. Starting the server is optional." : "Continue to the next setup step.")
        }
        if model.isPresentingCachedCatalog, step == 5 || step == 6 {
            return .disabled(model.cachedCatalogHelp)
        }
        let reason = switch step {
        case 1: "Enable or approve the privileged data-plane runner before continuing."
        case 2: "Select an active wired IPv4 interface before continuing."
        case 3: "Run router DHCP safety diagnostics for the selected configuration before continuing."
        case 4: "Pass the managed-library preflight before continuing."
        case 5: "Import and verify at least one Ready image before continuing."
        case 6: "Create an enabled profile bound to Ready media before continuing."
        case 7: "Run and pass the complete current preflight before continuing."
        default: "Review the current setup step before continuing."
        }
        return .disabled(reason)
    }

    private var networkConfigurationAvailability: StudioControlAvailability {
        model.shouldOfferServerStop
            ? .disabled("Stop PXE services and wait for the daemon to report Offline before changing the interface.")
            : .enabled("Select the switch-facing wired IPv4 interface for PXE service binding.")
    }

    private var networkDiagnosticsAvailability: StudioControlAvailability {
        guard networkEvidencePassed else {
            return .disabled("Select an active wired IPv4 interface before running diagnostics.")
        }
        return model.diagnosticsControlAvailability
    }

    private var profileCreationAvailability: StudioControlAvailability {
        if model.isAnyProfileOperationRunning {
            return .disabled("Wait for the current profile operation to finish.")
        }
        return model.profileEditingControlAvailability
    }

    private func createFirstProfile(from image: StudioBootImage) {
        let now = Date()
        let profile = PXECore.BootProfile(
            name: image.name,
            imageID: image.id,
            isDefault: !model.snapshot.profiles.contains(where: { $0.isEnabled && $0.isDefault }),
            sortOrder: model.snapshot.profiles.count,
            timeoutSeconds: 8,
            allowedFirmware: image.supportedFirmware,
            kernelArguments: image.kernelArguments,
            createdAt: now,
            updatedAt: now
        )
        model.saveProfile(profile)
    }

    private var routerCheck: StudioDiagnosticCheck? {
        model.snapshot.diagnostics.first { check in
            Self.normalizedDiagnosticID(check.id) == "router-dhcp"
        }
    }

    private var libraryCheck: StudioDiagnosticCheck? {
        model.snapshot.diagnostics.first { check in
            Self.normalizedDiagnosticID(check.id) == "library"
        }
    }

    private var libraryEvidencePassed: Bool {
        libraryCheck?.status == .passed
            && model.preflightState != .stale
            && model.preflightState != .unavailable
    }

    private var routerCheckTitle: String {
        guard let routerCheck else {
            return "Router DHCP has not been checked"
        }
        return routerCheck.detail
    }

    private var routerCheckSymbol: String {
        switch routerCheck?.status {
        case .passed: "checkmark.circle.fill"
        case .failed: "xmark.circle.fill"
        case .warning: "exclamationmark.circle.fill"
        case .running: "clock.fill"
        case nil: "network"
        }
    }

    private var routerCheckColor: Color {
        guard let status = routerCheck?.status else { return .primary }
        return StudioPalette.diagnosticColor(status)
    }

    private static func normalizedDiagnosticID(_ id: String) -> String {
        let prefix = "fullPreflight-"
        return id.hasPrefix(prefix) ? String(id.dropFirst(prefix.count)) : id
    }

    private var interfaceSelection: Binding<String> {
        Binding(
            get: { model.interfaceName },
            set: { model.selectNetworkInterface($0) }
        )
    }

    private func changeStep(to newStep: Int) {
        persistStep(newStep)
    }

    private func persistStep(_ newStep: Int) {
        step = StudioGuidedSetupProgress.normalizedStep(newStep)
        UserDefaults.standard.set(step, forKey: PXEasePreferenceKeys.onboardingStep)
    }

    private func openWorkspace(_ destination: StudioDestination) {
        model.navigate(to: destination)
        postpone()
    }
}

struct StudioHelperApprovalControl: View {
    @Environment(StudioAppModel.self) private var model

    var body: some View {
        HStack(spacing: 10) {
            Label("Privileged runner", systemImage: helperSymbol)
                .foregroundStyle(model.helperStatus == .enabled ? StudioPalette.mint : Color.primary)
            Spacer()
            switch model.helperStatus {
            case .enabled:
                StudioStatusPill(text: "Enabled", symbol: "checkmark.shield.fill", color: StudioPalette.mint)
            case .requiresApproval:
                Button("Open System Settings") { model.openHelperApprovalSettings() }
                    .studioControlAvailability(
                        model.isMaintainingHelper
                            ? .disabled("Wait for privileged-helper maintenance to finish.")
                            : .enabled("Open Login Items in System Settings to approve the registered runner.")
                    )
                    .accessibilityIdentifier(StudioControlID.Helper.openApprovalSettings)
            case .notRegistered:
                if model.helperRegistrationIsInstallerManaged {
                    Text("Managed by installer")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help("Reinstall the administrator-approved local package to register or repair this runner.")
                } else {
                    Button("Register Runner") { model.requestHelperRegistration() }
                        .studioControlAvailability(
                            model.canRegisterHelper
                                ? .enabled("Register the app-managed runner without starting PXE services.")
                                : .disabled("Finish software-update or helper maintenance before registering the helper.")
                        )
                        .accessibilityIdentifier(StudioControlID.Helper.register)
                }
            case .notFound:
                Text("Unavailable")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var helperSymbol: String {
        switch model.helperStatus {
        case .enabled: "checkmark.shield.fill"
        case .requiresApproval: "exclamationmark.shield.fill"
        case .notRegistered: "lock.shield"
        case .notFound: "hammer.fill"
        }
    }
}
