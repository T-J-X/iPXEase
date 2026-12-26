import Foundation
import PXECore
import SwiftUI

struct StudioOverviewView: View {
    static let offlineStatusDetail = "Add boot media, choose your wired network, and review readiness evidence before starting. IPXease keeps your router in charge of DHCP."

    @Environment(StudioAppModel.self) private var model
    @State private var testBootFirmware: PXECore.FirmwareMode = .uefiX64
    @State private var testBootDiskMB = 65_536
    @State private var isPresentingTestBoot = false
    @State private var isPresentingProvider = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                StudioPageHeader(
                    title: "Overview",
                    subtitle: "Your network boot workspace.",
                    symbol: StudioDestination.overview.symbol,
                    accessibilityIdentifier: "screen.overview"
                )

                StudioOverviewHero()

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: StudioSpacing.large) {
                        StudioOverviewSetupGuide()
                            .frame(minWidth: 440, maxWidth: .infinity)
                        StudioOverviewBootMenu()
                            .frame(width: 320)
                    }
                    VStack(alignment: .leading, spacing: StudioSpacing.large) {
                        StudioOverviewSetupGuide()
                        StudioOverviewBootMenu()
                    }
                }

                StudioOverviewClients()
                StudioOverviewWorkHistory()

                if !model.snapshot.activity.isEmpty {
                    StudioOverviewActivity(events: Array(model.snapshot.activity.prefix(3)))
                }

                DisclosureGroup("Service details") {
                    StudioOverviewServiceDetails()
                        .padding(.top, StudioSpacing.small)
                }
                .font(StudioTypography.caption)
                .accessibilityIdentifier("overview.serviceDetails")

                localTestClientGroup
            }
            .studioContentWidth(1_220)
            .padding(StudioSpacing.page)
        }
        .sheet(isPresented: $isPresentingTestBoot) { testBootSheet }
        .sheet(isPresented: $isPresentingProvider) {
            StudioLocalTestProviderView(workflow: model.makeLocalTestProviderWorkflow()) {
                await model.refreshLocalTestBootCapabilities()
            }
        }
    }

    private var localTestClientGroup: some View {
        DisclosureGroup("Local test client") {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                HStack {
                    Button("Set Up Provider…") { isPresentingProvider = true }
                    Button(model.isRefreshingLocalTestBootCapabilities ? "Checking…" : "Refresh Availability") {
                        Task { await model.refreshLocalTestBootCapabilities() }
                    }.disabled(model.isRefreshingLocalTestBootCapabilities)
                }
                if model.isTestClientOperationRunning {
                    ProgressView("Preparing or stopping local test client…")
                    Button("Cancel Launch") { Task { await model.stopTestBoot() } }
                        .studioControlAvailability(model.testBootStopAvailability)
                }
                if let status = model.testClientStatus, status.running || status.cleanupDetail != nil {
                    Label(status.cleanupDetail == nil ? "QEMU client running" : "Client cleanup needs attention", systemImage: "play.circle.fill")
                        .font(StudioTypography.groupTitle)
                        .foregroundStyle(StudioPalette.mint)
                    if let detail = status.cleanupDetail { Text(detail).foregroundStyle(.secondary) }
                    if let evidenceRoot = status.evidenceRoot {
                        Text(evidenceRoot)
                            .font(StudioTypography.log)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                    Button("Stop Test Client", role: .destructive) {
                        Task { await model.stopTestBoot() }
                    }
                    .studioControlAvailability(model.testBootStopAvailability)
                    .accessibilityIdentifier(StudioControlID.Overview.testBootStop)
                } else {
                    Text("Test the running boot menu with a local virtual machine. Physical client and Secure Boot checks are separate.")
                        .font(StudioTypography.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Configure Test Boot…") { isPresentingTestBoot = true }
                        .accessibilityIdentifier(StudioControlID.Overview.testBootConfigure)
                    Text(model.testBootLaunchAvailability.help)
                        .font(StudioTypography.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, StudioSpacing.small)
        }
        .font(StudioTypography.body)
        .accessibilityIdentifier("overview.testBoot")
    }

    private var testBootSheet: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.large) {
            VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                Text("Configure Test Boot")
                    .font(.title2.weight(.semibold))
                Text("Launch a local virtual machine against the running boot menu. Services must already be running. Physical client and Secure Boot checks are separate.")
                    .font(StudioTypography.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Form {
                LabeledContent("Active generation") {
                    Text(model.snapshot.activeBootMenu?.generationID?.uuidString ?? "Unavailable")
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
                Picker("Firmware", selection: $testBootFirmware) {
                    Text("UEFI (OVMF)").tag(PXECore.FirmwareMode.uefiX64)
                    Text("Legacy BIOS (SeaBIOS)").tag(PXECore.FirmwareMode.legacyBIOS)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier(StudioControlID.Overview.testBootFirmware)

                Toggle("Create a temporary 64 GB install disk", isOn: Binding(
                    get: { testBootDiskMB > 0 },
                    set: { testBootDiskMB = $0 ? 65_536 : 0 }
                ))
                .help("The test disk is removed after the client stops.")
                .accessibilityIdentifier(StudioControlID.Overview.testBootDisk)
            }
            .formStyle(.grouped)

            HStack {
                Button("Cancel", role: .cancel) {
                    isPresentingTestBoot = false
                }
                .studioControlAvailability(.enabled("Close without launching a local test client."))
                .accessibilityIdentifier(StudioControlID.Overview.testBootCancel)
                Spacer()
                Button("Launch Local QEMU Client") {
                    let firmware = testBootFirmware
                    let diskMegabytes = testBootDiskMB
                    isPresentingTestBoot = false
                    Task {
                        await model.launchTestBoot(
                            firmware: firmware,
                            diskMegabytes: diskMegabytes,
                            displayCocoa: true
                        )
                    }
                }
                .buttonStyle(.borderedProminent)
                .studioControlAvailability(
                    model.testBootLaunchAvailability(for: testBootFirmware)
                )
                .accessibilityIdentifier(StudioControlID.Overview.testBootLaunch)
            }
        }
        .padding(StudioSpacing.xLarge)
        .frame(minWidth: 480, idealWidth: 520)
    }

}


private struct StudioOverviewHero: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.studioAccessibilityOverrides) private var accessibilityOverrides

    private var nextAction: StudioOverviewNextAction {
        .resolve(
            status: model.shellStatus,
            readyImageCount: model.readyImageCount,
            hasSelectedNetwork: !model.interfaceName.isEmpty && !model.serverAddress.isEmpty,
            canImport: model.importImageControlAvailability.isEnabled,
            canRunChecks: model.diagnosticsControlAvailability.isEnabled,
            canStart: model.serverControlAvailability.isEnabled,
            workIsRunning: model.isServerCommandRunning || model.isImporting || model.isDiagnosticsRunning
        )
    }

    private var headline: String {
        switch model.shellStatus {
        case .offline:
            switch nextAction {
            case .importMedia: "Your next boot starts here"
            case .configureNetwork: "Choose where your clients connect"
            case .startServer: "Ready for your next client"
            case .runChecks: "One check before you start"
            case .openOperations: "Work is in progress"
            default: "Prepare your next boot"
            }
        case .online: "Network boot is online"
        case .starting: "Bringing boot services online"
        case .stopping: "Closing boot services safely"
        case .attention: "Let’s resolve the service issue"
        case .stale: "Refresh before your next boot"
        case .disconnected: "Reconnect your boot services"
        }
    }

    private var detail: String {
        switch model.shellStatus {
        case .offline:
            switch nextAction {
            case .importMedia: "Add an ISO, create a boot profile, and prepare your wired network."
            case .configureNetwork: "Select the Ethernet connection shared by this Mac and your clients."
            case .startServer: "Your current checks passed. Start when you’re ready to connect a client."
            case .runChecks: "Check your selected network and enabled profiles before starting services."
            case .openOperations: model.lastCommandLabel ?? "Work is in progress. Follow it in Operations."
            default: model.serverControlAvailability.help
            }
        case .online: "Clients can reach the published boot menu. Your router continues to provide DHCP."
        case .starting: model.lastCommandLabel ?? "Checking the network, boot menu, and service dependencies."
        case .stopping: "Keep IPXease open while listeners and temporary shares are closed."
        case .attention:
            model.snapshot.diagnostics.first(where: { $0.status == .failed || $0.status == .warning })?.remediation
                ?? "Review current checks to see what needs attention before retrying."
        case .stale: "The last service observation is out of date. Refresh it before relying on client activity."
        case .disconnected: "Service status is unavailable. Review the connection and network helper."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.large) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: StudioSpacing.page) {
                    identity
                        .frame(maxWidth: .infinity, alignment: .leading)
                    action
                }
                VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                    identity
                    action
                }
            }
            Divider()
            StudioOverviewMetrics()
        }
        .padding(StudioSpacing.xLarge)
        .background {
            RoundedRectangle(cornerRadius: StudioRadius.elevated, style: .continuous)
                .fill(StudioPalette.groupedSurface)
                .overlay {
                    LinearGradient(
                        colors: [
                            StudioPalette.indigo.opacity(effectiveReduceTransparency ? 0 : colorScheme == .dark ? 0.13 : 0.05),
                            .clear,
                            StudioPalette.cyan.opacity(effectiveReduceTransparency ? 0 : colorScheme == .dark ? 0.065 : 0.025),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .clipShape(RoundedRectangle(cornerRadius: StudioRadius.elevated, style: .continuous))
                }
        }
        .overlay {
            RoundedRectangle(cornerRadius: StudioRadius.elevated, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("overview.serviceStatus")
    }

    private var effectiveReduceTransparency: Bool {
        accessibilityOverrides.reduceTransparency ?? reduceTransparency
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            StudioStatusPill(
                text: model.shellStatus.title,
                symbol: model.shellStatus.symbol,
                color: StudioPalette.shellStatusColor(model.shellStatus)
            )
            Text(headline)
                .font(.system(size: 24, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            Text(detail)
                .font(StudioTypography.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 650, alignment: .leading)
        }
    }

    private var action: some View {
        Button(nextAction.title, systemImage: nextAction.symbol) {
            switch nextAction {
            case .importMedia: model.presentImporter()
            case .configureNetwork: model.navigate(to: .network)
            case .runChecks: model.runDiagnostics()
            case .reviewChecks: model.navigate(to: .diagnostics)
            case .startServer: model.toggleServer()
            case .openClients: model.navigate(to: .devices)
            case .openOperations: model.presentOperations()
            case .refreshStatus:
                model.refreshHelperStatus()
                model.reconcileServiceState()
            }
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .studioControlAvailability(actionAvailability)
        .accessibilityIdentifier("overview.nextAction")
    }

    private var actionAvailability: StudioControlAvailability {
        switch nextAction {
        case .importMedia: model.importImageControlAvailability
        case .runChecks: model.diagnosticsControlAvailability
        case .startServer: model.serverControlAvailability
        default: .enabled(nextAction.title)
        }
    }
}

private struct StudioOverviewMetrics: View {
    @Environment(StudioAppModel.self) private var model

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: StudioSpacing.large) {
                media
                profiles
                network
                clients
            }
            VStack(spacing: StudioSpacing.large) {
                HStack(alignment: .top, spacing: StudioSpacing.large) { media; profiles }
                HStack(alignment: .top, spacing: StudioSpacing.large) { network; clients }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("overview.metrics")
    }

    private var media: some View {
        StudioWorkspaceMetric(
            title: "Prepared media",
            value: "\(model.readyImageCount)",
            detail: "\(model.snapshot.images.count) in your library",
            symbol: "opticaldisc",
            availability: model.librarySourcesAreStale ? .stale : .available
        )
    }

    private var profiles: some View {
        StudioWorkspaceMetric(
            title: "Enabled profiles",
            value: "\(model.snapshot.profiles.filter(\.isEnabled).count)",
            detail: "Configured boot choices",
            symbol: "list.bullet.rectangle",
            availability: .available
        )
    }

    private var network: some View {
        StudioWorkspaceMetric(
            title: model.isConfirmedOnline ? "Serving network" : "Selected network",
            value: model.isConfirmedOnline
                ? model.snapshot.selectedInterface
                : model.interfaceName.isEmpty ? "Not selected" : model.interfaceName,
            detail: model.isConfirmedOnline
                ? model.snapshot.serverAddress
                : model.serverAddress.isEmpty ? "Choose Ethernet" : model.serverAddress,
            symbol: "cable.connector",
            availability: .available
        )
    }

    private var clients: some View {
        StudioWorkspaceMetric(
            title: "Active clients",
            value: model.presentedSessionTelemetryAvailability == .unavailable
                ? "Not observed" : model.presentedActiveSessionCountText,
            detail: model.presentedSessionTelemetryAvailability == .available
                ? "Latest observed activity" : "Open Clients for details",
            symbol: "laptopcomputer",
            availability: model.presentedSessionTelemetryAvailability
        )
    }
}

private struct StudioOverviewSetupGuide: View {
    @Environment(StudioAppModel.self) private var model

    private var serverStep: StudioOverviewServerStepPresentation {
        .resolve(status: model.shellStatus, commandAvailability: model.serverControlAvailability)
    }

    var body: some View {
        StudioOverviewCard(title: "Boot setup", symbol: "checklist") {
            GlassEffectContainer(spacing: 0) {
                VStack(spacing: 0) {
                    StudioOverviewSetupStep(
                        number: 1, title: "Boot media",
                        detail: "\(model.readyImageCount) prepared · \(model.snapshot.images.count) in library",
                        state: model.readyImageCount > 0 ? .ready : .attention
                    ) {
                        Button("Add ISO…", systemImage: "plus", action: model.presentImporter)
                            .buttonStyle(.glass)
                            .studioControlAvailability(model.importImageControlAvailability)
                            .accessibilityIdentifier("overview.setup.addMedia")
                    }
                    Divider()
                    StudioOverviewSetupStep(
                        number: 2, title: "Wired network",
                        detail: model.interfaceName.isEmpty || model.serverAddress.isEmpty
                            ? "Choose an Ethernet connection"
                            : "Selected: \(model.interfaceName) · \(model.serverAddress)",
                        state: model.interfaceName.isEmpty || model.serverAddress.isEmpty ? .attention : .ready
                    ) {
                        Button("Network…") { model.navigate(to: .network) }
                            .buttonStyle(.glass)
                            .accessibilityIdentifier(StudioControlID.Overview.readinessNetwork)
                    }
                    Divider()
                    StudioOverviewSetupStep(
                        number: 3, title: "Preflight checks",
                        detail: model.preflightState.title,
                        state: preflightState
                    ) {
                        Button(model.isDiagnosticsRunning ? "Checking…" : "Run Checks", action: model.runDiagnostics)
                            .buttonStyle(.glass)
                            .studioControlAvailability(model.diagnosticsControlAvailability)
                            .accessibilityIdentifier("overview.setup.runChecks")
                    }
                    Divider()
                    StudioOverviewSetupStep(
                        number: 4, title: serverStep.title,
                        detail: serverStep.detail,
                        state: serverStep.state
                    ) {
                        StudioServerToggle(minimumWidth: 88)
                            .accessibilityIdentifier("overview.setup.server")
                    }
                }
                .controlSize(.small)
            }
        }
        .accessibilityIdentifier("overview.readiness")
    }

    private var preflightState: OverviewReadinessState {
        switch model.preflightState {
        case .passed: .ready
        case .running: .running
        case .stale: .stale
        case .unavailable: .unavailable
        case .notRun, .needsAttention: .attention
        }
    }
}

private struct StudioOverviewSetupStep<Actions: View>: View {
    let number: Int
    let title: String
    let detail: String
    let state: OverviewReadinessState
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(alignment: .center, spacing: StudioSpacing.medium) {
            Text(number, format: .number)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
                .background(Color.primary.opacity(0.055), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(StudioTypography.groupTitle)
                Label(detail, systemImage: state.symbol)
                    .font(StudioTypography.caption)
                    .foregroundStyle(state == .ready ? AnyShapeStyle(.secondary) : AnyShapeStyle(state.color))
                    .lineLimit(2)
                    .help(detail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            actions
        }
        .padding(.vertical, StudioSpacing.small)
        .accessibilityElement(children: .contain)
    }
}

private struct StudioOverviewBootMenu: View {
    @Environment(StudioAppModel.self) private var model

    private var publication: BootMenuPublicationSnapshot? { model.snapshot.activeBootMenu }
    private var entries: [BootMenuPublicationEntry] { publication?.entries ?? [] }
    private var isCurrentObservation: Bool { model.shellStatus != .stale && model.shellStatus != .disconnected }
    private var hasPublishedMenu: Bool {
        isCurrentObservation && publication?.state == .active
            && publication?.desiredMatchesActive != false && !entries.isEmpty
    }

    private var title: String {
        guard isCurrentObservation else { return "Last published menu" }
        return switch publication?.state {
        case .active where !entries.isEmpty && publication?.desiredMatchesActive != false: "Menu published"
        case .active where publication?.desiredMatchesActive == false: "Changes waiting to publish"
        case .active: "No published boot entries"
        case .some(.none): "Build your boot menu"
        case .unavailable, nil: "Menu status unavailable"
        }
    }

    private var detail: String {
        guard isCurrentObservation else { return "Refresh service status to confirm the current client menu." }
        return switch publication?.state {
        case .active where publication?.desiredMatchesActive == false:
            "Profile settings have changed. Review profiles and publish again."
        case .active where entries.isEmpty:
            "Enabled profiles still need to pass server verification."
        case .active:
            "\(entries.count) boot choice\(entries.count == 1 ? "" : "s") in the published menu."
        case .some(.none):
            "Enable a profile to add a client boot choice."
        case .unavailable, nil:
            "Refresh service status to confirm the published menu."
        }
    }

    var body: some View {
        StudioOverviewCard(
            title: "Client boot menu", symbol: "rectangle.stack.badge.play",
            actionTitle: "Profiles", actionIdentifier: StudioControlID.Overview.publicationProfiles,
            action: { model.navigate(to: .profiles) }
        ) {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                Label(title, systemImage: hasPublishedMenu ? "checkmark.circle.fill" : "exclamationmark.circle")
                    .font(StudioTypography.groupTitle)
                    .foregroundStyle(hasPublishedMenu ? StudioPalette.mint : StudioPalette.amber)
                Text(detail)
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Label(isCurrentObservation ? "Published entries" : "Last observed entries", systemImage: "list.bullet.rectangle")
                    Spacer()
                    Text(publication == nil || publication?.state == .unavailable
                        ? "Not observed" : "\(entries.count)")
                        .monospacedDigit()
                }
                .font(StudioTypography.caption)
                if !entries.isEmpty {
                    ForEach(Array(entries.prefix(3)), id: \.id) { entry in
                        Label(entry.title, systemImage: entry.id == publication?.defaultEntryID
                            ? "star.fill" : "opticaldisc")
                            .font(StudioTypography.caption)
                            .lineLimit(1)
                    }
                }
                DisclosureGroup("Publication details") {
                    VStack(alignment: .leading, spacing: StudioSpacing.small) {
                        StudioPropertyRow(title: "Generation", value: publication?.generationID?.uuidString ?? "Not reported", symbol: "number", monospaced: true)
                        StudioPropertyRow(title: "Catalog revision", value: publication?.catalogRevision.map(String.init) ?? "Not reported", symbol: "arrow.trianglehead.2.clockwise.rotate.90", monospaced: true)
                        if let reason = publication?.reason { Text(reason).font(StudioTypography.caption) }
                    }
                    .padding(.top, StudioSpacing.small)
                }
                .font(StudioTypography.caption)
                .accessibilityIdentifier("overview.publication.details")
            }
        }
        .accessibilityIdentifier("overview.publication")
    }
}

private struct StudioOverviewClients: View {
    @Environment(StudioAppModel.self) private var model

    var body: some View {
        Group {
            if model.presentedSessionTelemetryAvailability == .available, !model.snapshot.activeSessions.isEmpty {
                StudioOverviewCard(
                    title: "Active clients", symbol: "laptopcomputer.and.arrow.down",
                    actionTitle: "All Clients", actionIdentifier: StudioControlID.Overview.deploymentsOpen,
                    action: { model.navigate(to: .devices) }
                ) {
                    ForEach(Array(model.snapshot.activeSessions.prefix(3))) { session in
                        Button {
                            model.selectedSessionID = session.id
                            model.navigate(to: .devices)
                        } label: {
                            HStack(spacing: StudioSpacing.medium) {
                                Image(systemName: session.stage.symbol).foregroundStyle(StudioPalette.sessionColor(session.stage))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(session.deviceName).font(StudioTypography.groupTitle)
                                    Text(session.ipAddress).font(StudioTypography.caption.monospaced())
                                }
                                Spacer()
                                Text(session.stage.rawValue).font(StudioTypography.status)
                            }
                            .padding(.vertical, StudioSpacing.xSmall)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(StudioControlID.Dynamic.session("inspect", id: session.id))
                    }
                }
            } else {
                HStack(spacing: StudioSpacing.medium) {
                    Image(systemName: model.presentedSessionTelemetryAvailability == .stale ? "clock.badge.exclamationmark" : "laptopcomputer")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(clientNotice)
                        .font(StudioTypography.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: StudioSpacing.small)
                    Button("Open Clients") { model.navigate(to: .devices) }
                        .buttonStyle(.borderless)
                        .font(StudioTypography.caption)
                        .accessibilityIdentifier(StudioControlID.Overview.deploymentsOpen)
                }
                .padding(.vertical, StudioSpacing.small)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("overview.deployments")
    }

    private var clientNotice: String {
        switch model.presentedSessionTelemetryAvailability {
        case .unavailable: "Client activity has not been observed."
        case .stale: "Client activity is from the last service observation."
        case .available: model.isConfirmedOnline ? "Waiting for a client on your wired network." : "No active clients in the latest observation."
        }
    }
}

private struct StudioOverviewWorkHistory: View {
    @Environment(StudioAppModel.self) private var model

    private var records: [StudioOverviewOperationSummary] {
        StudioOverviewOperationSummary.resolve(
            catalog: model.catalogOperations,
            appRequests: model.activeOperations + model.operations.history
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.medium) {
            if !records.isEmpty {
                StudioOverviewCard(
                    title: records.contains(where: { $0.state == .running })
                        ? "Work in progress"
                        : records.contains(where: { $0.state == .failed || $0.state == .attention })
                            ? "Work requiring attention" : "Recent work",
                    symbol: "clock.arrow.circlepath",
                    actionTitle: "Full History", actionIdentifier: StudioControlID.Overview.operationsOpen,
                    action: model.presentOperations
                ) {
                    if model.catalogOperationsAreStale {
                        Label("Saved history is from the last successful refresh", systemImage: "clock.badge.exclamationmark")
                            .font(StudioTypography.caption)
                            .foregroundStyle(StudioPalette.amber)
                    } else if model.catalogOperationsFailure != nil {
                        Label("Saved history is unavailable; requests from this launch are shown.", systemImage: "exclamationmark.circle")
                            .font(StudioTypography.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(records.prefix(3))) { record in
                        Button(action: model.presentOperations) {
                            StudioOverviewWorkRow(record: record)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("overview.operation.\(record.id)")
                    }
                }
            } else {
                HStack(spacing: StudioSpacing.medium) {
                    if model.isRefreshingCatalogOperations {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "clock.arrow.circlepath").foregroundStyle(.secondary)
                    }
                    Text(model.catalogOperationsFailure == nil
                        ? "Your saved work and requests from this launch appear in Operations."
                        : "Saved operation history is unavailable.")
                        .font(StudioTypography.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: StudioSpacing.small)
                    Button("Open History", action: model.presentOperations)
                        .buttonStyle(.borderless)
                        .font(StudioTypography.caption)
                        .accessibilityIdentifier(StudioControlID.Overview.operationsOpen)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("overview.operations")
        .task {
            while !Task.isCancelled {
                await model.refreshCatalogOperations()
                do { try await Task.sleep(for: model.catalogOperationsFailure == nil ? .seconds(10) : .seconds(30)) }
                catch { return }
            }
        }
    }
}

private struct StudioOverviewWorkRow: View {
    let record: StudioOverviewOperationSummary

    var body: some View {
        HStack(alignment: .top, spacing: StudioSpacing.medium) {
            Image(systemName: record.state.symbol)
                .foregroundStyle(record.state.color)
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(record.title).font(StudioTypography.groupTitle)
                Text(record.detail)
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help(record.detail)
            }
            Spacer(minLength: StudioSpacing.medium)
            VStack(alignment: .trailing, spacing: 2) {
                Text(record.state.title).font(StudioTypography.status).foregroundStyle(record.state.color)
                Text(record.updatedAt, format: .dateTime.day().month().hour().minute())
                    .font(StudioTypography.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, StudioSpacing.xSmall)
        .accessibilityElement(children: .combine)
    }
}

private struct StudioOverviewActivity: View {
    @Environment(StudioAppModel.self) private var model
    let events: [StudioActivityEvent]

    var body: some View {
        StudioOverviewCard(
            title: "Activity", symbol: "waveform.path.ecg",
            actionTitle: "Open Activity", actionIdentifier: StudioControlID.Overview.activityOpen,
            action: { model.navigate(to: .activity) }
        ) {
            ForEach(events) { event in
                HStack(alignment: .top, spacing: StudioSpacing.medium) {
                    Image(systemName: event.symbol).foregroundStyle(StudioPalette.activityColor(event.level))
                        .frame(width: 18).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.title).font(StudioTypography.groupTitle)
                        Text(event.detail).font(StudioTypography.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: StudioSpacing.medium)
                    Text(event.date, format: .dateTime.hour().minute())
                        .font(StudioTypography.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                .padding(.vertical, StudioSpacing.xSmall)
                .accessibilityElement(children: .combine)
            }
        }
        .accessibilityIdentifier("overview.activity")
    }
}

private struct StudioOverviewServiceDetails: View {
    @Environment(StudioAppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            StudioPropertyRow(
                title: "Selected network",
                value: model.interfaceName.isEmpty || model.serverAddress.isEmpty
                    ? "Not selected" : "\(model.interfaceName) · \(model.serverAddress)",
                symbol: "cable.connector", monospaced: true
            )
            StudioPropertyRow(title: "Network helper", value: model.usesPrivilegedRunner ? model.helperStatusTitle : "Not required", symbol: "checkmark.shield")
            StudioPropertyRow(title: "Service instance", value: model.snapshot.serviceInstanceID?.uuidString ?? "Not reported", symbol: "server.rack", monospaced: true)
            StudioPropertyRow(title: "Observation", value: model.snapshot.generatedAt.formatted(date: .abbreviated, time: .standard), symbol: "clock")
            Text("IPXease supplies boot metadata. Your router remains the DHCP address authority.")
                .font(StudioTypography.caption).foregroundStyle(.secondary)
        }
    }
}

private struct StudioOverviewCard<Content: View>: View {
    let title: String
    let symbol: String
    var actionTitle: String? = nil
    var actionIdentifier: String? = nil
    var action: (() -> Void)? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.medium) {
            StudioWorkspaceSectionHeader(
                title: title, symbol: symbol,
                actionTitle: actionTitle, action: action,
                actionAccessibilityIdentifier: actionIdentifier
            )
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(StudioSpacing.large)
        .background { StudioSurfaceBackground(surface: .grouped) }
        .accessibilityElement(children: .contain)
    }
}


enum StudioOverviewNextAction: Equatable, Sendable {
    case importMedia, configureNetwork, runChecks, reviewChecks, startServer, openClients, openOperations, refreshStatus

    static func resolve(
        status: StudioShellStatus,
        readyImageCount: Int,
        hasSelectedNetwork: Bool,
        canImport: Bool,
        canRunChecks: Bool,
        canStart: Bool,
        workIsRunning: Bool
    ) -> Self {
        switch status {
        case .online: return .openClients
        case .starting, .stopping: return .openOperations
        case .attention, .disconnected: return .reviewChecks
        case .stale: return .refreshStatus
        case .offline:
            if workIsRunning { return .openOperations }
            if readyImageCount == 0, canImport { return .importMedia }
            if !hasSelectedNetwork { return .configureNetwork }
            if canStart { return .startServer }
            return canRunChecks ? .runChecks : .reviewChecks
        }
    }

    var title: String {
        switch self {
        case .importMedia: "Add ISO…"
        case .configureNetwork: "Choose Network"
        case .runChecks: "Run Checks"
        case .reviewChecks: "Review Checks"
        case .startServer: "Start Server"
        case .openClients: "Open Clients"
        case .openOperations: "Open Operations"
        case .refreshStatus: "Refresh Status"
        }
    }

    var symbol: String {
        switch self {
        case .importMedia: "plus"
        case .configureNetwork: "cable.connector"
        case .runChecks, .reviewChecks: "checkmark.shield"
        case .startServer: "play.fill"
        case .openClients: "laptopcomputer"
        case .openOperations: "clock.arrow.circlepath"
        case .refreshStatus: "arrow.clockwise"
        }
    }
}

struct StudioOverviewOperationSummary: Identifiable, Equatable, Sendable {
    enum State: Equatable, Sendable {
        case running, complete, attention, failed, cancelled

        var priority: Int {
            switch self {
            case .running: 0
            case .attention, .failed: 1
            case .complete, .cancelled: 2
            }
        }
        var title: String {
            switch self {
            case .running: "In progress"
            case .complete: "Completed"
            case .attention: "Action required"
            case .failed: "Failed"
            case .cancelled: "Cancelled"
            }
        }
        var symbol: String {
            switch self {
            case .running: "clock.arrow.circlepath"
            case .complete: "checkmark.circle.fill"
            case .attention: "exclamationmark.triangle.fill"
            case .failed: "xmark.octagon.fill"
            case .cancelled: "minus.circle"
            }
        }
        var color: Color {
            switch self {
            case .running: StudioPalette.cyan
            case .complete: StudioPalette.mint
            case .attention: StudioPalette.amber
            case .failed: StudioPalette.rose
            case .cancelled: .secondary
            }
        }
    }

    let id: String
    let title: String
    let detail: String
    let updatedAt: Date
    let state: State

    static func resolve(catalog: [CatalogOperation], appRequests: [StudioOperationRecord]) -> [Self] {
        let saved = catalog.map { operation in
            let state: State = switch operation.phase {
            case .queued, .running: .running
            case .awaitingAction: .attention
            case .complete: .complete
            case .failed: .failed
            case .cancelled: .cancelled
            }
            let title: String = switch operation.kind {
            case .importImage: "Image import"
            case .prepareReferencedImage: "Image preparation"
            case .reinspectManagedWindowsImage: "Windows image preparation"
            case .removeImage: "Image removal"
            case .scanSource: "Library scan"
            case .downloadMedia: "Media download"
            case .verifyCompatibility: "Compatibility check"
            case .publishCatalog: "Boot-menu publication"
            }
            return Self(
                id: "catalog.\(operation.id.uuidString)", title: title,
                detail: operation.message.map { "Saved operation · \($0)" } ?? "Saved catalog operation",
                updatedAt: operation.updatedAt, state: state
            )
        }
        let requests = appRequests.map { operation in
            let state: State = switch operation.outcome {
            case .running: .running
            case .succeeded: .complete
            case .cancelled: .cancelled
            case .failed: .failed
            }
            let detail: String
            if case let .failed(message) = operation.outcome {
                detail = "This launch · \(message)"
            } else {
                detail = "Request from this launch"
            }
            return Self(id: "request.\(operation.id.uuidString)", title: operation.label,
                        detail: detail, updatedAt: operation.updatedAt, state: state)
        }
        return (saved + requests).sorted {
            if $0.state.priority != $1.state.priority { return $0.state.priority < $1.state.priority }
            if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
            return $0.id < $1.id
        }
    }
}

struct StudioOverviewServerStepPresentation: Equatable, Sendable {
    let title: String
    let detail: String
    let state: OverviewReadinessState

    static func resolve(
        status: StudioShellStatus,
        commandAvailability: StudioControlAvailability
    ) -> Self {
        switch status {
        case .offline:
            Self(
                title: "Start network boot",
                detail: commandAvailability.isEnabled
                    ? "Your configuration is ready. Start when you’re ready."
                    : commandAvailability.help,
                state: commandAvailability.isEnabled ? .ready : .attention
            )
        case .online:
            Self(
                title: "Manage running services",
                detail: "Boot services are running. Connect a client to begin.",
                state: .ready
            )
        case .starting:
            Self(
                title: "Starting network boot",
                detail: "Services are starting. Keep IPXease open until the result is confirmed.",
                state: .running
            )
        case .stopping:
            Self(
                title: "Stopping network boot",
                detail: "Boot services and temporary shares are closing.",
                state: .running
            )
        case .attention:
            Self(
                title: "Review service issues",
                detail: "A service needs attention. Review checks or stop services before retrying.",
                state: .attention
            )
        case .stale:
            Self(
                title: "Refresh service status",
                detail: "Service status is stale. Refresh it before relying on boot activity.",
                state: .stale
            )
        case .disconnected:
            Self(
                title: "Reconnect boot services",
                detail: "Service status is unavailable. Reconnect before relying on boot activity.",
                state: .unavailable
            )
        }
    }
}

enum OverviewReadinessState: Equatable, Sendable {
    case ready
    case attention
    case running
    case stale
    case unavailable

    var symbol: String {
        switch self {
        case .ready: "checkmark.circle.fill"
        case .attention: "exclamationmark.triangle.fill"
        case .running: "progress.indicator"
        case .stale: "clock.badge.exclamationmark"
        case .unavailable: "questionmark.circle"
        }
    }

    var color: Color {
        switch self {
        case .ready: StudioPalette.mint
        case .attention, .stale: StudioPalette.amber
        case .running: StudioPalette.cyan
        case .unavailable: .secondary
        }
    }
}
