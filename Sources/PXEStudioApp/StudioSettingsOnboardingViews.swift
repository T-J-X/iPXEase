import AppKit
import PXECore
import SwiftUI

struct StudioOnboardingView: View {
    private enum NavigationDirection {
        case forward
        case backward
    }

    @Environment(StudioAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let completion: () -> Void
    let postpone: () -> Void

    @State private var step: Int
    @State private var isShowingImageImporter = false
    @State private var navigationDirection: NavigationDirection = .forward
    private let scrollTopID = "onboarding.scrollTop"
    private let steps = [
        "Welcome",
        "Helper",
        "Wired network",
        "Router safety",
        "Storage & privacy",
        "First image",
        "Boot profile",
        "Diagnostics",
        "Start & boot",
    ]

    init(
        completion: @escaping () -> Void,
        postpone: @escaping () -> Void = {}
    ) {
        self.completion = completion
        self.postpone = postpone
        _step = State(initialValue: UserDefaults.standard.integer(forKey: PXEasePreferenceKeys.onboardingStep))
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

                                ZStack {
                                    currentStep
                                        .frame(
                                            maxWidth: .infinity,
                                            minHeight: viewport.size.height,
                                            alignment: .center
                                        )
                                        .transition(stepTransition)
                                        .id(step)
                                }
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

    private var stepTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        let insertionEdge: Edge = navigationDirection == .forward ? .trailing : .leading
        let removalEdge: Edge = navigationDirection == .forward ? .leading : .trailing
        return .asymmetric(
            insertion: .move(edge: insertionEdge).combined(with: .opacity),
            removal: .move(edge: removalEdge).combined(with: .opacity)
        )
    }

    private var onboardingFooter: some View {
        HStack {
            Button("Set Up Later") { postpone() }
                .help("Close setup without marking it complete; this step is remembered")
                .accessibilityIdentifier("onboarding.postpone")
            if step > 0 {
                Button("Back") { changeStep(to: step - 1) }
                    .accessibilityIdentifier("onboarding.back")
            }
            Spacer()
            Text("Step \(step + 1) of \(steps.count)")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button(step == steps.count - 1 ? "Enter PXEase" : "Continue") {
                if step == steps.count - 1 { completion() }
                else { changeStep(to: step + 1) }
            }
            .buttonStyle(.borderedProminent)
            .tint(StudioPalette.primaryAction)
            .keyboardShortcut(.defaultAction)
            .disabled(!canAdvance)
            .accessibilityIdentifier("onboarding.continue")
        }
        .padding(StudioSpacing.large)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("onboarding.footer")
    }

    private var stepIndicator: some View {
        VStack(spacing: StudioSpacing.small) {
            HStack(spacing: 7) {
                ForEach(steps.indices, id: \.self) { index in
                    ZStack {
                        Circle()
                            .fill(index <= step ? StudioPalette.indigo : Color.secondary.opacity(0.14))
                        if index < step {
                            Image(systemName: "checkmark")
                                .font(.caption2.bold())
                                .foregroundStyle(.white)
                        } else {
                            Text("\(index + 1)")
                                .font(.caption2.bold())
                                .foregroundStyle(index <= step ? Color.white : Color.secondary)
                        }
                    }
                    .frame(width: 24, height: 24)
                    if index < steps.count - 1 {
                        Rectangle()
                            .fill(index < step ? StudioPalette.indigo : Color.secondary.opacity(0.16))
                            .frame(maxWidth: .infinity, maxHeight: 1)
                    }
                }
            }
            Text(steps[step])
                .font(.caption.weight(.semibold))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Setup progress")
        .accessibilityValue("Step \(step + 1) of \(steps.count): \(steps[step])")
    }

    private var welcomeStep: some View {
        VStack(spacing: StudioSpacing.xLarge) {
            ZStack {
                Circle()
                    .fill(StudioPalette.indigo.opacity(0.12))
                    .frame(width: 98, height: 98)
                Circle()
                    .stroke(StudioPalette.cyan.opacity(0.45), lineWidth: 1)
                    .frame(width: 76, height: 76)
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 36, weight: .medium))
                    .foregroundStyle(
                        LinearGradient(colors: [StudioPalette.indigo, StudioPalette.cyan], startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
            }
            .accessibilityHidden(true)

            VStack(spacing: 9) {
                Text("Welcome to PXEase")
                    .font(.title.weight(.semibold))
                Text("Turn this Mac into a safe, beautiful network boot host—without replacing your router or hiding what is happening.")
                    .font(StudioTypography.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 560)
            }

            HStack(spacing: 24) {
                welcomeFeature("ProxyDHCP", "shield.checkered")
                welcomeFeature("Signed boot paths", "checkmark.seal")
                welcomeFeature("Live sessions", "waveform.path.ecg")
            }
        }
        .padding(StudioSpacing.section)
    }

    private var helperStep: some View {
        VStack(spacing: StudioSpacing.xLarge) {
            onboardingSymbol("lock.shield.fill", tint: StudioPalette.indigo)
            VStack(spacing: 8) {
                Text("Verify the privileged helper").font(.title.bold())
                Text("The signed helper owns listeners, the system library, and privileged cleanup. Registration never starts PXE services.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 560)
            }

            StudioCard {
                VStack(spacing: StudioSpacing.medium) {
                    StudioHelperApprovalControl()
                    Divider()
                    evidenceRow(
                        title: "Registration evidence",
                        detail: model.usesPrivilegedService ? model.helperStatusTitle : "Not required by this composition",
                        passed: helperRegistrationPassed
                    )
                    Divider()
                    evidenceRow(
                        title: "Management owner",
                        detail: managementOwnerEvidence,
                        passed: !model.usesPrivilegedService || model.hasManagementOwner
                    )
                    if model.usesPrivilegedService && !model.hasManagementOwner {
                        Button("Claim Management Owner", systemImage: "person.badge.key.fill") {
                            model.claimManagementOwner()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.helperStatus != .enabled || model.isClaimingManagementOwner)
                    }
                }
            }
            .frame(maxWidth: 580)
        }
        .padding(StudioSpacing.section)
    }

    private var storageStep: some View {
        VStack(spacing: 24) {
            onboardingSymbol("externaldrive.badge.plus", tint: StudioPalette.indigo)
            VStack(spacing: 8) {
                Text("Protected managed storage").font(.title.bold())
                Text("The privileged helper keeps original ISOs, extracted bootstrap assets, checksums, and its catalog inside one controlled system library.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 520)
            }

            StudioCard {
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
                        detail: "Off — this build exposes no external telemetry transport",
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

            StudioCard {
                VStack(spacing: 15) {
                    Picker("Interface", selection: interfaceSelection) {
                        if model.availableInterfaces.isEmpty {
                            Text("No active wired IPv4 interface").tag("")
                        }
                        ForEach(model.availableInterfaces) { interface in
                            Text(interface.menuTitle).tag(interface.name)
                        }
                    }
                    Divider()
                    evidenceRow(
                        title: "Selected wired IPv4",
                        detail: networkEvidencePassed
                            ? "\(model.interfaceName) · \(model.serverAddress)"
                            : "No active wired IPv4 interface selected",
                        passed: networkEvidencePassed
                    )
                    Button("Refresh Interfaces") { model.refreshNetworkInterfaces() }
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
                Text("PXEase uses ProxyDHCP only. Diagnostics must prove the router remains the sole address authority for the selected interface.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 570)
            }

            StudioCard {
                VStack(spacing: StudioSpacing.medium) {
                    HStack {
                        Label(routerCheckTitle, systemImage: routerCheckSymbol)
                            .foregroundStyle(routerCheckColor)
                        Spacer()
                        Button(routerCheck == nil ? "Run Discovery" : "Run Again") {
                            model.runDiagnostics()
                        }
                        .disabled(!model.canRunDiagnostics || !networkEvidencePassed)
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
                Text("A media file counts only after the helper imports it, verifies its integrity, and resolves an exact supported boot recipe.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 570)
            }

            StudioCard {
                VStack(spacing: StudioSpacing.medium) {
                    evidenceRow(
                        title: "Ready image",
                        detail: firstReadyImage?.name ?? "No verified Ready image",
                        passed: firstReadyImage != nil
                    )
                    if model.isImporting {
                        ProgressView()
                            .accessibilityLabel("Image import and verification in progress")
                        Button("Cancel Import", role: .destructive) { model.cancelImport() }
                    } else {
                        Button("Import ISO…", systemImage: "square.and.arrow.down") {
                            isShowingImageImporter = true
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!model.canImportImage)
                    }
                }
            }
            .frame(maxWidth: 580)
        }
        .padding(StudioSpacing.section)
    }

    private var profileStep: some View {
        VStack(spacing: StudioSpacing.xLarge) {
            onboardingSymbol("list.bullet.rectangle.portrait.fill", tint: StudioPalette.cyan)
            VStack(spacing: 8) {
                Text("Create the first boot profile").font(.title.bold())
                Text("The helper publishes only enabled profiles whose selected image remains Ready.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            StudioCard {
                VStack(spacing: StudioSpacing.medium) {
                    evidenceRow(
                        title: "Enabled profile with Ready media",
                        detail: firstReadyProfile?.name ?? "No qualifying boot profile",
                        passed: firstReadyProfile != nil
                    )
                    if let image = firstReadyImage, firstReadyProfile == nil {
                        Button("Create \(image.name) Profile", systemImage: "plus") {
                            createFirstProfile(from: image)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!model.canEditProfiles || model.isAnyProfileOperationRunning)
                    }
                }
            }
            .frame(maxWidth: 580)
        }
        .padding(StudioSpacing.section)
    }

    private var diagnosticsStep: some View {
        VStack(spacing: StudioSpacing.xLarge) {
            onboardingSymbol("stethoscope", tint: StudioPalette.indigo)
            VStack(spacing: 8) {
                Text("Run the complete preflight").font(.title.bold())
                Text("Preflight checks the current host, network, listener ports, storage, helper, and router safety evidence.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 570)
            }

            StudioCard {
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
                    .disabled(!model.canRunDiagnostics || !networkEvidencePassed)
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
                Text(model.isConfirmedOnline ? "The boot network is serving" : "Start the boot network").font(.title.bold())
                Text("Starting proves only that current listeners and publication are live. The client checklist does not claim Qualified or Physical Boot Observed.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 590)
            }

            StudioCard {
                VStack(spacing: StudioSpacing.medium) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            readyItems
                        }
                        VStack(spacing: 12) {
                            readyItems
                        }
                    }
                    StudioServerToggle()
                    evidenceRow(
                        title: "Serving evidence",
                        detail: model.shellStatus.title,
                        passed: model.isConfirmedOnline
                    )
                }
            }
            .frame(maxWidth: 640)

            VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                Label("Connect the client by wired Ethernet to the same switch.", systemImage: "1.circle")
                Label("Select network boot in firmware without changing router DHCP.", systemImage: "2.circle")
                Label("Watch Devices & Sessions for real DHCP, TFTP, HTTP, and installer evidence.", systemImage: "3.circle")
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
            .font(.system(size: 30, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: 70, height: 70)
            .background(tint.opacity(0.11), in: Circle())
            .accessibilityHidden(true)
    }

    private func readyItem(_ title: String, _ value: String, _ symbol: String) -> some View {
        StudioCard(padding: 14) {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .foregroundStyle(StudioPalette.cyan)
                    .accessibilityHidden(true)
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.callout.weight(.semibold)).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var readyItems: some View {
        readyItem("Interface", model.interfaceName, "cable.connector")
        readyItem("Server address", model.serverAddress, "number")
        readyItem("Preflight", model.preflightState.title, "stethoscope")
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
        !model.usesPrivilegedService || model.helperStatus == .enabled
    }

    private var helperEvidencePassed: Bool {
        helperRegistrationPassed && (!model.usesPrivilegedService || model.hasManagementOwner)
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
        model.snapshot.images.first { $0.readiness == .ready }
    }

    private var firstReadyProfile: StudioBootProfile? {
        model.snapshot.profiles.first { profile in
            guard profile.isEnabled, let imageID = profile.imageID else { return false }
            return model.snapshot.images.contains { $0.id == imageID && $0.readiness == .ready }
        }
    }

    private var canAdvance: Bool {
        switch step {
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
            model.isConfirmedOnline
        }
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
            return model.usesPrivilegedService && model.helperStatus != .enabled
                ? "Approve the helper to check router DHCP"
                : "Router DHCP has not been checked"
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
        navigationDirection = newStep >= step ? .forward : .backward
        if reduceMotion { persistStep(newStep) }
        else {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.88)) { persistStep(newStep) }
        }
    }

    private func persistStep(_ newStep: Int) {
        step = newStep
        UserDefaults.standard.set(newStep, forKey: PXEasePreferenceKeys.onboardingStep)
    }
}

struct StudioHelperApprovalControl: View {
    @Environment(StudioAppModel.self) private var model

    var body: some View {
        HStack(spacing: 10) {
            Label("Privileged helper", systemImage: helperSymbol)
                .foregroundStyle(model.helperStatus == .enabled ? StudioPalette.mint : Color.primary)
            Spacer()
            switch model.helperStatus {
            case .enabled:
                StudioStatusPill(text: "Enabled", symbol: "checkmark.shield.fill", color: StudioPalette.mint)
            case .requiresApproval:
                Button("Open System Settings") { model.openHelperApprovalSettings() }
                    .disabled(model.isMaintainingHelper)
            case .notRegistered:
                if model.helperRegistrationIsInstallerManaged {
                    Text("Managed by installer")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help("Reinstall the administrator-approved local package to register or repair this helper.")
                } else {
                    Button("Register Helper") { model.requestHelperRegistration() }
                        .disabled(!model.canRegisterHelper)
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
