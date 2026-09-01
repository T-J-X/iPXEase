import Foundation
import PXECore
import SwiftUI

struct StudioOverviewView: View {
    static let offlineStatusDetail = "Review current readiness evidence, then advertise only boot entries backed by the immutable Active publication. PXEase never replaces router DHCP."

    @Environment(StudioAppModel.self) private var model
    @State private var testBootFirmware: PXECore.FirmwareMode = .uefiX64
    @State private var testBootDiskMB = 65_536
    @State private var isPresentingTestBoot = false

    private var blockers: [StudioDiagnosticCheck] {
        model.snapshot.diagnostics
            .filter { $0.status == .failed || $0.status == .warning }
            .sorted { $0.status.priority < $1.status.priority }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.xLarge) {
                StudioPageHeader(
                    title: "Overview",
                    subtitle: "Readiness, immutable publication, live deployments, and current blockers.",
                    symbol: StudioDestination.overview.symbol,
                    accessibilityIdentifier: "screen.overview"
                )

                serviceStatus

                if let blocker = blockers.first {
                    StudioNotice(
                        title: blocker.title,
                        detail: blocker.remediation ?? blocker.detail,
                        symbol: blocker.status == .failed
                            ? "xmark.octagon.fill"
                            : "exclamationmark.triangle.fill",
                        tint: StudioPalette.diagnosticColor(blocker.status),
                        actionTitle: "Open Diagnostics",
                        action: { model.navigate(to: .diagnostics) },
                        actionAccessibilityIdentifier: StudioControlID.Overview.blockerDiagnostics
                    )
                }

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: StudioSpacing.large) {
                        readinessGroup.frame(maxWidth: .infinity)
                        publicationGroup.frame(width: 370)
                    }
                    VStack(alignment: .leading, spacing: StudioSpacing.large) {
                        readinessGroup
                        publicationGroup
                    }
                }

                liveDeploymentsGroup

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: StudioSpacing.large) {
                        operationsGroup.frame(maxWidth: .infinity)
                        localTestClientGroup.frame(maxWidth: .infinity)
                    }
                    VStack(alignment: .leading, spacing: StudioSpacing.large) {
                        operationsGroup
                        localTestClientGroup
                    }
                }

                recentActivityGroup
            }
            .studioContentWidth(1_220)
            .padding(StudioSpacing.xLarge)
        }
        .sheet(isPresented: $isPresentingTestBoot) {
            testBootSheet
        }
    }

    private var serviceStatus: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: StudioSpacing.large) {
                serviceStatusIdentity
                Spacer(minLength: StudioSpacing.large)
                serviceStatusEvidence
            }
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                serviceStatusIdentity
                Divider()
                serviceStatusEvidence
            }
        }
        .padding(.vertical, StudioSpacing.medium)
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityIdentifier("overview.serviceStatus")
    }

    private var serviceStatusIdentity: some View {
        HStack(alignment: .top, spacing: StudioSpacing.medium) {
            StudioStatusPill(
                text: model.shellStatus.title,
                symbol: model.shellStatus.symbol,
                color: StudioPalette.shellStatusColor(model.shellStatus)
            )
            VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                Text(statusHeadline)
                    .font(.title3.weight(.semibold))
                Text(statusDetail)
                    .font(StudioTypography.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 640, alignment: .leading)
            }
        }
    }

    private var serviceStatusEvidence: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
            Label(model.snapshot.interfaceLabel, systemImage: "cable.connector")
                .lineLimit(2)
            if let instanceID = model.snapshot.serviceInstanceID {
                Label(instanceID.uuidString, systemImage: "server.rack")
                    .monospaced()
                    .textSelection(.enabled)
            } else {
                Label("Service instance not reported", systemImage: "questionmark.circle")
                    .foregroundStyle(.secondary)
            }
            Text("Snapshot \(model.snapshot.revision) · \(model.snapshot.generatedAt.formatted(date: .abbreviated, time: .standard))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .font(StudioTypography.caption)
        .accessibilityElement(children: .combine)
    }

    private var readinessGroup: some View {
        StudioOverviewGroup(
            title: "Boot readiness",
            subtitle: "Each gate remains independently authoritative.",
            symbol: "checklist",
            actionTitle: "Open Network",
            actionIdentifier: StudioControlID.Overview.readinessNetwork
        ) {
            model.navigate(to: .network)
        } content: {
            VStack(spacing: 0) {
                readinessRow(
                    title: "Privileged data-plane runner",
                    value: model.usesPrivilegedRunner ? model.helperStatusTitle : "Not required",
                    state: helperReadiness
                )
                Divider()
                readinessRow(
                    title: "Switch-facing interface",
                    value: interfaceReadinessValue,
                    state: interfaceReadiness
                )
                Divider()
                readinessRow(
                    title: "Boot media",
                    value: "\(model.readyImageCount) ready · \(model.snapshot.images.count) in library",
                    state: model.readyImageCount > 0 ? .ready : .attention
                )
                Divider()
                readinessRow(
                    title: "Preflight",
                    value: preflightValue,
                    state: preflightReadiness
                )
            }
        }
        .accessibilityIdentifier("overview.readiness")
    }

    private var publicationGroup: some View {
        let publication = model.snapshot.activeBootMenu
        return StudioOverviewGroup(
            title: "Active publication",
            subtitle: "Read from the immutable Active generation.",
            symbol: "rectangle.stack.badge.play",
            actionTitle: "Open Profiles",
            actionIdentifier: StudioControlID.Overview.publicationProfiles
        ) {
            model.navigate(to: .profiles)
        } content: {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                publicationStatus(publication)

                if let generationID = publication?.generationID {
                    StudioPropertyRow(
                        title: "Generation",
                        value: generationID.uuidString,
                        symbol: "number",
                        monospaced: true
                    )
                } else {
                    StudioPropertyRow(
                        title: "Generation",
                        value: "Not reported",
                        symbol: "questionmark.circle"
                    )
                }
                StudioPropertyRow(
                    title: "Catalog revision",
                    value: publication?.catalogRevision.map(String.init) ?? "Not reported",
                    symbol: "arrow.trianglehead.2.clockwise.rotate.90",
                    monospaced: true
                )
                StudioPropertyRow(
                    title: "Entries",
                    value: publication.map { "\($0.entries.count)" } ?? "Unavailable",
                    symbol: "list.bullet.rectangle"
                )
                StudioPropertyRow(
                    title: "Desired matches Active",
                    value: publicationMatchValue(publication),
                    symbol: "equal.circle"
                )
            }
        }
        .accessibilityIdentifier("overview.publication")
    }

    private var liveDeploymentsGroup: some View {
        StudioOverviewGroup(
            title: "Live deployments",
            subtitle: deploymentSubtitle,
            symbol: "laptopcomputer.and.arrow.down",
            actionTitle: "Open Deployments",
            actionIdentifier: StudioControlID.Overview.deploymentsOpen
        ) {
            model.navigate(to: .devices)
        } content: {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                HStack(spacing: StudioSpacing.xLarge) {
                    evidenceValue(
                        title: "Active clients",
                        value: model.presentedActiveSessionCountText,
                        availability: model.presentedSessionTelemetryAvailability
                    )
                    Divider().frame(height: 34)
                    evidenceValue(
                        title: model.presentedTransferMetricTitle,
                        value: model.presentedTransferMetricValue,
                        availability: model.protectedWindowsSMBIsReady
                            ? .available
                            : model.presentedThroughputTelemetryAvailability
                    )
                    Divider().frame(height: 34)
                    evidenceValue(
                        title: "Active operations",
                        value: model.presentedActiveWorkCount.map(String.init) ?? availabilityText(
                            model.presentedActiveTransferTelemetryAvailability
                        ),
                        availability: model.presentedActiveTransferTelemetryAvailability
                    )
                    Spacer(minLength: 0)
                }

                Divider()

                switch model.presentedSessionTelemetryAvailability {
                case .unavailable:
                    telemetryUnavailable(
                        title: "Client telemetry unavailable",
                        detail: model.snapshot.sessionTelemetryMessage
                            ?? "The daemon has not supplied authoritative client-session evidence."
                    )
                case .stale:
                    telemetryUnavailable(
                        title: "Client telemetry stale",
                        detail: "Retained sessions are context only. Reconnect before treating them as live."
                    )
                case .available:
                    if model.snapshot.activeSessions.isEmpty {
                        telemetryUnavailable(
                            title: "No active clients",
                            detail: model.isConfirmedOnline
                                ? "The service is online and awaiting a client on the selected wired interface."
                                : "Start the service only after readiness and publication evidence are current."
                        )
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(model.snapshot.activeSessions.prefix(5).enumerated()), id: \.element.id) { index, session in
                                if index > 0 { Divider() }
                                Button {
                                    model.selectedSessionID = session.id
                                    model.navigate(to: .devices)
                                } label: {
                                    deploymentRow(session)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier(
                                    StudioControlID.Dynamic.session("inspect", id: session.id)
                                )
                                .accessibilityHint("Open this client in Deployments & Clients.")
                            }
                        }
                    }
                }
            }
        }
        .accessibilityIdentifier("overview.deployments")
    }

    private var operationsGroup: some View {
        let operations = model.activeOperations.isEmpty
            ? Array(model.operations.history.prefix(4))
            : Array(model.activeOperations.prefix(4))
        return StudioOverviewGroup(
            title: model.activeOperations.isEmpty ? "Recent operations" : "Active operations",
            subtitle: model.activeOperations.isEmpty
                ? "Completed app-side command history."
                : "Commands still owned by this app session.",
            symbol: "clock.arrow.circlepath",
            actionTitle: "Show All",
            actionIdentifier: StudioControlID.Overview.operationsOpen
        ) {
            model.presentOperations()
        } content: {
            if operations.isEmpty {
                telemetryUnavailable(
                    title: "No operations yet",
                    detail: "Imports, diagnostics, publication, and service commands appear here when invoked."
                )
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(operations.enumerated()), id: \.element.id) { index, operation in
                        if index > 0 { Divider() }
                        HStack(spacing: StudioSpacing.medium) {
                            Image(systemName: operation.isActive ? "progress.indicator" : operationSymbol(operation.outcome))
                                .foregroundStyle(operationColor(operation.outcome))
                                .frame(width: 18)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(operation.label).font(StudioTypography.groupTitle)
                                Text(operation.updatedAt.formatted(date: .abbreviated, time: .standard))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: StudioSpacing.small)
                            Text(operationOutcomeTitle(operation.outcome))
                                .font(StudioTypography.status)
                                .foregroundStyle(operationColor(operation.outcome))
                        }
                        .padding(.vertical, StudioSpacing.small)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .accessibilityIdentifier("overview.operations")
    }

    private var localTestClientGroup: some View {
        StudioOverviewGroup(
            title: "Local test client",
            subtitle: "Uses the running immutable Active generation; it never starts or republishes services.",
            symbol: "display.and.arrow.down"
        ) {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                if let status = model.testClientStatus, status.running {
                    Label("QEMU client running", systemImage: "play.circle.fill")
                        .font(StudioTypography.groupTitle)
                        .foregroundStyle(StudioPalette.mint)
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
                    Text(model.testBootLaunchAvailability.help)
                        .font(StudioTypography.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Configure Test Boot…") {
                        isPresentingTestBoot = true
                    }
                    .studioControlAvailability(model.testBootLaunchAvailability)
                    .accessibilityIdentifier(StudioControlID.Overview.testBootConfigure)
                }
            }
        }
        .accessibilityIdentifier("overview.testBoot")
    }

    private var recentActivityGroup: some View {
        StudioOverviewGroup(
            title: "Recent activity",
            subtitle: "Latest daemon and library events; timestamps are absolute.",
            symbol: "waveform.path.ecg.rectangle",
            actionTitle: "Open Activity",
            actionIdentifier: StudioControlID.Overview.activityOpen
        ) {
            model.navigate(to: .activity)
        } content: {
            if model.snapshot.activity.isEmpty {
                telemetryUnavailable(
                    title: "No activity reported",
                    detail: "The current service snapshot contains no activity events."
                )
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(model.snapshot.activity.prefix(5).enumerated()), id: \.element.id) { index, event in
                        if index > 0 { Divider() }
                        HStack(alignment: .top, spacing: StudioSpacing.medium) {
                            Image(systemName: event.symbol)
                                .foregroundStyle(StudioPalette.activityColor(event.level))
                                .frame(width: 18)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(event.title).font(StudioTypography.groupTitle)
                                    Spacer(minLength: StudioSpacing.medium)
                                    Text(event.date.formatted(date: .abbreviated, time: .standard))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Text(event.detail)
                                    .font(StudioTypography.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .padding(.vertical, StudioSpacing.small)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .accessibilityIdentifier("overview.activity")
    }

    private var testBootSheet: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.large) {
            VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                Text("Configure Test Boot")
                    .font(.title2.weight(.semibold))
                Text("This launches only a local QEMU client against the already-running immutable Active generation. It does not start services, republish a menu, qualify a physical laptop, or provide Secure Boot proof.")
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
                .studioControlAvailability(model.testBootLaunchAvailability)
                .accessibilityIdentifier(StudioControlID.Overview.testBootFirmware)

                Toggle("Create a 64 GB install disk", isOn: Binding(
                    get: { testBootDiskMB > 0 },
                    set: { testBootDiskMB = $0 ? 65_536 : 0 }
                ))
                .studioControlAvailability(model.testBootLaunchAvailability)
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

    private func readinessRow(
        title: String,
        value: String,
        state: OverviewReadinessState
    ) -> some View {
        HStack(spacing: StudioSpacing.medium) {
            Image(systemName: state.symbol)
                .foregroundStyle(state.color)
                .frame(width: 18)
                .accessibilityHidden(true)
            Text(title)
                .font(StudioTypography.groupTitle)
            Spacer(minLength: StudioSpacing.medium)
            Text(value)
                .font(StudioTypography.caption)
                .foregroundStyle(state.color)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, StudioSpacing.small)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(value)")
    }

    private func publicationStatus(
        _ publication: PXECore.BootMenuPublicationSnapshot?
    ) -> some View {
        let presentation = StudioActiveBootMenuPresentation.resolve(publication)
        let state: OverviewReadinessState = switch presentation.state {
        case .active where publication?.desiredMatchesActive != false: .ready
        case .active: .attention
        case .none: .attention
        case .unavailable: .unavailable
        }
        return HStack(alignment: .top, spacing: StudioSpacing.medium) {
            Image(systemName: state.symbol)
                .foregroundStyle(state.color)
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(presentation.title).font(StudioTypography.groupTitle)
                Text(presentation.detail)
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func evidenceValue(
        title: String,
        value: String,
        availability: StudioObservationAvailability
    ) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(StudioTypography.metric)
                .foregroundStyle(availabilityColor(availability))
        }
        .accessibilityElement(children: .combine)
    }

    private func deploymentRow(_ session: StudioClientSession) -> some View {
        HStack(spacing: StudioSpacing.medium) {
            Image(systemName: session.stage.symbol)
                .foregroundStyle(StudioPalette.sessionColor(session.stage))
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.deviceName).font(StudioTypography.groupTitle)
                Text("\(session.macAddress) · \(session.ipAddress)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: StudioSpacing.medium)
            VStack(alignment: .trailing, spacing: 2) {
                Text(session.stage.rawValue)
                    .font(StudioTypography.status)
                    .foregroundStyle(StudioPalette.sessionColor(session.stage))
                Text(session.lastSeen.formatted(date: .omitted, time: .standard))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, StudioSpacing.small)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func telemetryUnavailable(title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: StudioSpacing.medium) {
            Image(systemName: "info.circle")
                .foregroundStyle(.secondary)
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(StudioTypography.groupTitle)
                Text(detail)
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, StudioSpacing.small)
        .accessibilityElement(children: .combine)
    }

    private var helperReadiness: OverviewReadinessState {
        if !model.usesPrivilegedRunner { return .ready }
        return switch model.helperStatus {
        case .enabled: .ready
        case .requiresApproval, .notRegistered: .attention
        case .notFound: .unavailable
        }
    }

    private var interfaceReadiness: OverviewReadinessState {
        if model.snapshot.connectionState == .unavailable { return .unavailable }
        if model.snapshot.connectionState == .stale { return .stale }
        return model.interfaceName.isEmpty || model.serverAddress.isEmpty ? .attention : .ready
    }

    private var interfaceReadinessValue: String {
        if model.snapshot.connectionState == .unavailable { return "Service evidence unavailable" }
        if model.snapshot.connectionState == .stale { return "Service evidence stale" }
        guard !model.interfaceName.isEmpty, !model.serverAddress.isEmpty else {
            return "Select an active wired IPv4 interface"
        }
        return "\(model.interfaceName) · \(model.serverAddress)"
    }

    private var preflightReadiness: OverviewReadinessState {
        switch model.preflightState {
        case .passed: .ready
        case .running: .running
        case .stale: .stale
        case .unavailable: .unavailable
        case .notRun, .needsAttention: .attention
        }
    }

    private var preflightValue: String {
        if model.preflightState == .needsAttention {
            return "\(blockers.count) check\(blockers.count == 1 ? "" : "s") need attention"
        }
        return model.preflightState.title
    }

    private var deploymentSubtitle: String {
        switch model.presentedSessionTelemetryAvailability {
        case .available: model.isConfirmedOnline ? "Current daemon-reported client activity." : "Latest authoritative session snapshot."
        case .stale: "Retained client activity; not live."
        case .unavailable: "No authoritative client-session observation is available."
        }
    }

    private var statusHeadline: String {
        switch model.shellStatus {
        case .disconnected: "Privileged service disconnected"
        case .stale: "Service evidence is stale"
        case .offline: "Ready for an explicit start"
        case .starting: "Validating and starting services"
        case .online: "Boot services are online"
        case .stopping: "Closing services safely"
        case .attention: "A service needs attention"
        }
    }

    private var statusDetail: String {
        switch model.shellStatus {
        case .disconnected:
            model.serviceObservationNotice
                ?? "PXEase cannot confirm listeners, active work, or cleanup. Reconnect before any mutation."
        case .stale:
            model.serviceObservationNotice
                ?? "Last-known values remain visible for context, but stale evidence is never presented as live."
        case .offline:
            Self.offlineStatusDetail
        case .starting:
            model.lastCommandLabel ?? "PXEase is checking interface, ports, publication, and service dependencies."
        case .online:
            "Serving the immutable Active publication on \(model.snapshot.serverAddress) through \(model.snapshot.interfaceLabel)."
        case .stopping:
            "Listeners and temporary shares are being closed in the protected transaction order."
        case .attention:
            "Open Diagnostics for current evidence and supported remediation before retrying."
        }
    }

    private func publicationMatchValue(_ publication: PXECore.BootMenuPublicationSnapshot?) -> String {
        switch publication?.desiredMatchesActive {
        case true: "Yes"
        case false: "No — republish required"
        case nil: "Not reported"
        }
    }

    private func availabilityText(_ availability: StudioObservationAvailability) -> String {
        switch availability {
        case .available: "Available"
        case .stale: "Stale"
        case .unavailable: "Unavailable"
        }
    }

    private func availabilityColor(_ availability: StudioObservationAvailability) -> Color {
        switch availability {
        case .available: .primary
        case .stale: StudioPalette.amber
        case .unavailable: .secondary
        }
    }

    private func operationSymbol(_ outcome: StudioOperationOutcome) -> String {
        switch outcome {
        case .running: "progress.indicator"
        case .succeeded: "checkmark.circle.fill"
        case .cancelled: "minus.circle.fill"
        case .failed: "xmark.octagon.fill"
        }
    }

    private func operationColor(_ outcome: StudioOperationOutcome) -> Color {
        switch outcome {
        case .running: StudioPalette.cyan
        case .succeeded: StudioPalette.mint
        case .cancelled: .secondary
        case .failed: StudioPalette.rose
        }
    }

    private func operationOutcomeTitle(_ outcome: StudioOperationOutcome) -> String {
        switch outcome {
        case .running: "Running"
        case .succeeded: "Complete"
        case .cancelled: "Cancelled"
        case .failed: "Failed"
        }
    }
}

private enum OverviewReadinessState {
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

private struct StudioOverviewGroup<Content: View>: View {
    let title: String
    let subtitle: String
    let symbol: String
    let actionTitle: String?
    let actionIdentifier: String?
    let action: (() -> Void)?
    @ViewBuilder let content: Content

    init(
        title: String,
        subtitle: String,
        symbol: String,
        actionTitle: String? = nil,
        actionIdentifier: String? = nil,
        action: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.actionTitle = actionTitle
        self.actionIdentifier = actionIdentifier
        self.action = action
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.medium) {
            HStack(alignment: .top, spacing: StudioSpacing.medium) {
                Image(systemName: symbol)
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(StudioTypography.sectionTitle)
                    Text(subtitle)
                        .font(StudioTypography.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: StudioSpacing.medium)
                if let actionTitle, let action {
                    let button = Button(actionTitle, action: action)
                        .buttonStyle(.borderless)
                        .studioControlAvailability(.enabled(actionTitle))
                    if let actionIdentifier {
                        button.accessibilityIdentifier(actionIdentifier)
                    } else {
                        button
                    }
                }
            }
            Divider()
            content
        }
        .padding(StudioSpacing.large)
        .background(StudioPalette.groupedSurface)
        .clipShape(RoundedRectangle(cornerRadius: StudioRadius.group, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: StudioRadius.group, style: .continuous)
                .strokeBorder(.separator.opacity(0.65), lineWidth: 1)
        }
    }
}
