import AppKit
import PXECore
import SwiftUI

struct StudioDevicesView: View {
    @Environment(StudioAppModel.self) private var model
    @State private var searchQuery = ""
    @State private var stateFilter: SessionStateFilter = .all
    @State private var runFilter: DeploymentRunFilter = .all
    @State private var profileFilter: OptionalIdentityFilter = .all
    @State private var imageFilter: OptionalIdentityFilter = .all
    @State private var timeFilter: SessionTimeFilter = .all
    @State private var sortOrder: [KeyPathComparator<StudioClientSession>] = [
        KeyPathComparator(\StudioClientSession.startedAt, order: .reverse)
    ]

    private enum SessionStateFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case active = "Active"
        case completed = "Completed"
        case failed = "Failed"
        case ended = "Ended"

        var id: String { rawValue }
    }

    private enum SessionTimeFilter: String, CaseIterable, Identifiable {
        case all = "Any time"
        case hour = "Last hour"
        case day = "Last 24 hours"
        case week = "Last 7 days"

        var id: String { rawValue }

        var interval: TimeInterval? {
            switch self {
            case .all: nil
            case .hour: 3_600
            case .day: 86_400
            case .week: 604_800
            }
        }
    }

    private enum DeploymentRunFilter: Hashable {
        case all
        case run(PXECore.DeploymentRunIdentity)
        case unreported
    }

    private enum OptionalIdentityFilter: Hashable {
        case all
        case identity(UUID)
        case unreported
    }

    private struct IdentityOption: Identifiable {
        let id: UUID
        let name: String
    }

    private var displayedSessions: [StudioClientSession] {
        let cutoff = timeFilter.interval.map { Date().addingTimeInterval(-$0) }
        return model.snapshot.sessions.filter { session in
            matchesSearch(session)
                && matchesState(session)
                && matchesRun(session)
                && matchesIdentity(session.profileID, filter: profileFilter)
                && matchesIdentity(session.imageID, filter: imageFilter)
                && cutoff.map { session.lastSeen >= $0 } ?? true
        }
        .sorted(using: sortOrder)
    }

    private var completeRuns: [PXECore.DeploymentRunIdentity] {
        var newestObservation: [PXECore.DeploymentRunIdentity: Date] = [:]
        for session in model.snapshot.sessions {
            guard let run = session.completeDeploymentRun else { continue }
            newestObservation[run] = max(newestObservation[run] ?? .distantPast, session.lastSeen)
        }
        return newestObservation
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return runStableID(lhs.key) < runStableID(rhs.key)
            }
            .map(\.key)
    }

    private var profileOptions: [IdentityOption] {
        identityOptions(id: \.profileID, name: \.profileName)
    }

    private var imageOptions: [IdentityOption] {
        identityOptions(id: \.imageID, name: \.imageName)
    }

    private var hasActiveFilters: Bool {
        !searchQuery.isEmpty
            || stateFilter != .all
            || runFilter != .all
            || profileFilter != .all
            || imageFilter != .all
            || timeFilter != .all
    }

    var body: some View {
        @Bindable var model = model

        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                StudioPageHeader(
                    title: "Deployments & Clients",
                    subtitle: "Follow client boot progress, results, and transfers on your wired network.",
                    symbol: StudioDestination.devices.symbol,
                    accessibilityIdentifier: "screen.deployments"
                )

                StudioDeploymentActions()
                runHeader

                if !model.snapshot.sessions.isEmpty, let notice = telemetryNotice {
                    notice
                }

                if !model.snapshot.sessions.isEmpty {
                    summaryStrip
                    filterBar
                }
            }
            .padding(.horizontal, StudioSpacing.xLarge)
            .padding(.top, StudioSpacing.large)
            .padding(.bottom, StudioSpacing.medium)

            if model.snapshot.sessions.isEmpty {
                emptyHistory
            } else {
                Table(displayedSessions, selection: $model.selectedSessionID, sortOrder: $sortOrder) {
                    TableColumn("Client", value: \.deviceName) { session in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(session.deviceName)
                                .font(StudioTypography.groupTitle)
                                .lineLimit(1)
                            Text("\(session.macAddress) · \(session.ipAddress)")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Text("\(session.firmware) · \(session.architecture)")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .width(min: 170, ideal: 220)

                    TableColumn("Deployment run", value: \.deploymentRunLabel) { session in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(session.deploymentRunLabel)
                                .font(.caption.monospaced())
                                .lineLimit(1)
                            Text(runServiceLabel(session.deploymentRun))
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .width(min: 118, ideal: 145)

                    TableColumn("Profile / image", value: \.profileName) { session in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(session.profileName)
                                .font(StudioTypography.caption)
                                .lineLimit(1)
                            Text(session.imageName)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .width(min: 115, ideal: 150)

                    TableColumn("State", value: \.stageSortValue) { session in
                        VStack(alignment: .leading, spacing: 2) {
                            Label(session.stage.rawValue, systemImage: session.stage.symbol)
                                .font(StudioTypography.caption)
                                .foregroundStyle(StudioPalette.sessionColor(session.stage))
                            Text(session.resultLabel)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .width(min: 105, ideal: 130)

                    TableColumn("Transfer", value: \.bytesTransferred) { session in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(transferRateText(session))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(session.bytesPerSecond == nil ? .secondary : StudioPalette.cyan)
                            Text(transferredBytesText(session))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .width(min: 90, ideal: 110)

                    TableColumn("Observed", value: \.startedAt) { session in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(session.startedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption.monospacedDigit())
                            Text("Last \(session.lastSeen.formatted(date: .omitted, time: .shortened)) · \(elapsedText(session))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .width(min: 120, ideal: 145)
                }
                .overlay {
                    if displayedSessions.isEmpty {
                        ContentUnavailableView(
                            "No matching deployments",
                            systemImage: "line.3.horizontal.decrease.circle",
                            description: Text("Change or reset the current search and identity filters.")
                        )
                        .accessibilityIdentifier("deployments.noMatches")
                    }
                }
                .tableStyle(.inset)
                .alternatingRowBackgrounds(.disabled)
                .scrollContentBackground(.hidden)
                .background(StudioPalette.canvas)
                .contextMenu(forSelectionType: UUID.self) { targetIDs in
                    if targetIDs.count == 1,
                       let session = displayedSessions.first(where: { targetIDs.contains($0.id) }) {
                        Button("Copy Redacted Evidence", systemImage: "doc.on.doc") {
                            StudioSessionClipboard.copyRedactedEvidence(
                                session,
                                telemetryAvailability: model.presentedSessionTelemetryAvailability
                            )
                        }
                        .accessibilityIdentifier(StudioControlID.Dynamic.session("copyEvidence", id: session.id))

                        Button("Copy MAC Address", systemImage: "network") {
                            StudioSessionClipboard.copy(session.macAddress)
                        }
                        .accessibilityIdentifier(StudioControlID.Dynamic.session("copyMAC", id: session.id))

                        if session.ipAddress != "Awaiting address" {
                            Button("Copy IP Address", systemImage: "doc.on.clipboard") {
                                StudioSessionClipboard.copy(session.ipAddress)
                            }
                            .accessibilityIdentifier(StudioControlID.Dynamic.session("copyIP", id: session.id))
                        }

                        Divider()

                        Button("Show Details", systemImage: "info.circle") {
                            model.selectedSessionID = session.id
                            model.presentInspector()
                        }
                        .help("Review this client's observed boot progress and available evidence.")
                        .accessibilityIdentifier(StudioControlID.Dynamic.session("inspect", id: session.id))
                    }
                } primaryAction: { targetIDs in
                    guard targetIDs.count == 1,
                          let sessionID = targetIDs.first else { return }
                    model.selectedSessionID = sessionID
                    model.presentInspector()
                }
                .padding(.horizontal, StudioSpacing.xLarge)
                .padding(.bottom, StudioSpacing.xLarge)
                .accessibilityIdentifier("deployments.table")
            }
        }
        // The toolbar-hosted searchable wrapper can otherwise collapse the
        // page header into the detail host's AX element on macOS 27. Preserve
        // one containing boundary so the visible screen marker and controls
        // remain descendants of the exact main window.
        .accessibilityElement(children: .contain)
        .searchable(
            text: $searchQuery,
            placement: .toolbar,
            prompt: "Search client, address, profile, image, or identity"
        )
        .accessibilityIdentifier(StudioControlID.Deployments.search)
    }

    private var runHeader: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: StudioSpacing.large) {
                        runHeaderColumn("Server", model.shellStatus.title, detail: "Current service status")
                        runHeaderColumn("Connection", interfaceText, detail: model.isConfirmedOnline ? "Running wired binding" : "Selected locally")
                        runHeaderColumn("Client observations", telemetryAvailabilityText, detail: telemetryObservedText)
                    }
                    VStack(alignment: .leading, spacing: StudioSpacing.small) {
                        runHeaderColumn("Server", model.shellStatus.title, detail: "Current service status")
                        runHeaderColumn("Connection", interfaceText, detail: model.isConfirmedOnline ? "Running wired binding" : "Selected locally")
                        runHeaderColumn("Client observations", telemetryAvailabilityText, detail: telemetryObservedText)
                    }
                }
                DisclosureGroup("Publication and service details") {
                    VStack(alignment: .leading, spacing: StudioSpacing.small) {
                        LabeledContent("Service identity", value: serviceIdentityText)
                        let publication = model.presentedBootMenu.currentPublication
                        LabeledContent("Active publication", value: activeGenerationText(publication))
                        Text(activePublicationDetail(publication))
                        Text("Client observations come from the selected wired network. IPXease does not scan the LAN.")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .textSelection(.enabled)
                    .padding(.top, StudioSpacing.small)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("deployments.runHeader")
    }

    private func runHeaderColumn(_ title: String, _ value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.weight(.medium))
                .lineLimit(1)
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var telemetryNotice: StudioNotice? {
        if model.snapshot.connectionState == .unavailable {
            return StudioNotice(
                title: "Helper connection unavailable",
                detail: model.snapshot.statusMessage ?? "Live helper state cannot be confirmed. Retained observations are not presented as live.",
                symbol: "bolt.slash",
                tint: StudioPalette.rose
            )
        }
        switch model.presentedSessionTelemetryAvailability {
        case .available:
            return nil
        case .stale:
            return StudioNotice(
                title: "Client telemetry is stale",
                detail: model.snapshot.sessionTelemetryMessage
                    ?? "This is retained authoritative history, not a live client view.",
                symbol: "clock.badge.exclamationmark",
                tint: StudioPalette.amber
            )
        case .unavailable:
            return StudioNotice(
                title: "Client telemetry unavailable",
                detail: model.snapshot.sessionTelemetryMessage
                    ?? "The daemon did not provide authoritative session evidence. Unavailable is not a zero count.",
                symbol: "questionmark.circle",
                tint: StudioPalette.rose
            )
        }
    }

    private var summaryStrip: some View {
        let active = model.snapshot.sessions.filter(\.isActive).count
        let completed = model.snapshot.sessions.filter { $0.stage == .complete }.count
        let failed = model.snapshot.sessions.filter { $0.stage == .failed }.count
        let ended = model.snapshot.sessions.filter { !$0.isActive && ![.complete, .failed].contains($0.stage) }.count

        return GroupBox {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: StudioSpacing.section) {
                    summaryValue("Active", model.presentedSessionTelemetryAvailability == .available ? String(active) : "—")
                    summaryValue("Completed", String(completed))
                    summaryValue("Failed", String(failed))
                    summaryValue("Ended / expired", String(ended))
                    summaryValue("Runs", String(completeRuns.count))
                    summaryValue("Transfer rate", aggregateTransferRateText)
                }
                Grid(alignment: .leading, horizontalSpacing: StudioSpacing.section, verticalSpacing: StudioSpacing.small) {
                    GridRow {
                        summaryValue("Active", model.presentedSessionTelemetryAvailability == .available ? String(active) : "—")
                        summaryValue("Completed", String(completed))
                        summaryValue("Failed", String(failed))
                    }
                    GridRow {
                        summaryValue("Ended / expired", String(ended))
                        summaryValue("Runs", String(completeRuns.count))
                        summaryValue("Transfer rate", aggregateTransferRateText)
                    }
                }
            }
        }
        .accessibilityIdentifier("deployments.summary")
    }

    private func summaryValue(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.callout.monospacedDigit().weight(.medium)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var filterBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: StudioSpacing.small) {
                statePicker(segmented: true)
                runPicker
                profilePicker
                imagePicker
                timePicker
                resetFiltersButton
            }
            VStack(alignment: .leading, spacing: StudioSpacing.small) {
                statePicker(segmented: false)
                HStack(spacing: StudioSpacing.small) {
                    runPicker
                    profilePicker
                    imagePicker
                    timePicker
                    resetFiltersButton
                }
            }
        }
        .accessibilityIdentifier("deployments.filters")
    }

    @ViewBuilder
    private func statePicker(segmented: Bool) -> some View {
        if segmented {
            Picker("State", selection: $stateFilter) {
                ForEach(SessionStateFilter.allCases) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 360)
            .accessibilityLabel("Deployment state")
            .accessibilityIdentifier(StudioControlID.Deployments.stateFilter)
        } else {
            Picker("State", selection: $stateFilter) {
                ForEach(SessionStateFilter.allCases) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .accessibilityLabel("Deployment state")
            .accessibilityIdentifier(StudioControlID.Deployments.stateFilter)
        }
    }

    private var runPicker: some View {
        Picker("Run", selection: $runFilter) {
            Text("All runs").tag(DeploymentRunFilter.all)
            ForEach(completeRuns, id: \.self) { run in
                Text(runLabel(run)).tag(DeploymentRunFilter.run(run))
            }
            if model.snapshot.sessions.contains(where: { $0.completeDeploymentRun == nil }) {
                Text("Run identity not reported").tag(DeploymentRunFilter.unreported)
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier(StudioControlID.Deployments.runFilter)
    }

    private var profilePicker: some View {
        Picker("Profile", selection: $profileFilter) {
            Text("All profiles").tag(OptionalIdentityFilter.all)
            ForEach(profileOptions) { option in
                Text(option.name).tag(OptionalIdentityFilter.identity(option.id))
            }
            if model.snapshot.sessions.contains(where: { $0.profileID == nil }) {
                Text("Profile not reported").tag(OptionalIdentityFilter.unreported)
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier(StudioControlID.Deployments.profileFilter)
    }

    private var imagePicker: some View {
        Picker("Image", selection: $imageFilter) {
            Text("All images").tag(OptionalIdentityFilter.all)
            ForEach(imageOptions) { option in
                Text(option.name).tag(OptionalIdentityFilter.identity(option.id))
            }
            if model.snapshot.sessions.contains(where: { $0.imageID == nil }) {
                Text("Image not reported").tag(OptionalIdentityFilter.unreported)
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier(StudioControlID.Deployments.imageFilter)
    }

    private var timePicker: some View {
        Picker("Observed", selection: $timeFilter) {
            ForEach(SessionTimeFilter.allCases) { filter in
                Text(filter.rawValue).tag(filter)
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier(StudioControlID.Deployments.timeFilter)
    }

    @ViewBuilder
    private var resetFiltersButton: some View {
        if hasActiveFilters {
            Button("Reset", systemImage: "arrow.counterclockwise") {
                resetFilters()
            }
            .help("Clear every deployment search and filter.")
            .accessibilityIdentifier(StudioControlID.Deployments.resetFilters)
        }
    }

    private var emptyHistory: some View {
        ScrollView {
            StudioDeploymentEmptyState(
                symbol: emptyHistorySymbol,
                title: emptyHistoryTitle,
                detail: emptyHistoryDetail,
                isOnline: model.isConfirmedOnline,
                onOpenNetwork: { model.navigate(to: .network) },
                onOpenActivity: { model.navigate(to: .activity) }
            )
            .padding(StudioSpacing.xLarge)
        }
        .accessibilityIdentifier("deployments.empty")
    }

    private var emptyHistoryTitle: String {
        switch model.presentedSessionTelemetryAvailability {
        case .unavailable: "Client telemetry unavailable"
        case .stale: "No retained sessions"
        case .available: model.isConfirmedOnline ? "Waiting for network-boot clients" : "No deployments yet"
        }
    }

    private var emptyHistorySymbol: String {
        model.presentedSessionTelemetryAvailability == .unavailable
            ? "questionmark.circle"
            : "laptopcomputer.slash"
    }

    private var emptyHistoryDetail: String {
        if let reason = model.snapshot.sessionTelemetryMessage { return reason }
        if model.presentedSessionTelemetryAvailability == .unavailable {
            return "Client activity cannot be confirmed yet. Review the helper and network setup to restore observations."
        }
        if model.isConfirmedOnline {
            return "A session appears after a client on the selected wired interface requests network boot. IPXease does not scan the LAN."
        }
        return "Select a wired interface and run preflight in Network & Services. Then start the server and choose network boot on a client."
    }

    private var serviceIdentityText: String {
        model.snapshot.serviceInstanceID?.uuidString.lowercased() ?? "Instance identity not reported"
    }

    private var interfaceText: String {
        if !model.isConfirmedOnline {
            let interface = model.interfaceName.isEmpty ? "Choose Ethernet" : model.interfaceName
            let address = model.serverAddress.isEmpty ? "Address not configured" : model.serverAddress
            return "\(interface) · \(address)"
        }
        return "\(model.snapshot.selectedInterface) · \(model.snapshot.serverAddress)"
    }

    private func activeGenerationText(_ menu: BootMenuPublicationSnapshot?) -> String {
        guard let menu else { return "Not reported" }
        switch menu.state {
        case .active:
            return menu.generationID.map { "Generation \($0.uuidString.prefix(8))" } ?? "Generation identity unavailable"
        case .none: return "No Active generation"
        case .unavailable: return "Publication unavailable"
        }
    }

    private func activePublicationDetail(_ menu: BootMenuPublicationSnapshot?) -> String {
        guard let menu, menu.state == .active else {
            return "Refresh service status to check the published menu."
        }
        if menu.desiredMatchesActive == false {
            return "Desired catalog differs from Active."
        }
        if let revision = menu.catalogRevision {
            return "Catalog revision \(revision) · \(menu.entries.count) entries"
        }
        return "Catalog revision not reported · \(menu.entries.count) entries"
    }

    private var telemetryAvailabilityText: String {
        switch model.presentedSessionTelemetryAvailability {
        case .available: "Current"
        case .stale: "Stale history"
        case .unavailable: "Unavailable"
        }
    }

    private var telemetryObservedText: String {
        guard let observedAt = model.snapshot.sessionTelemetryObservedAt else {
            return "No observation time reported"
        }
        return observedAt.formatted(date: .abbreviated, time: .standard)
    }

    private var aggregateTransferRateText: String {
        guard model.snapshot.connectionState == .available,
              model.snapshot.throughputTelemetryAvailability == .available else {
            return "—"
        }
        return model.snapshot.currentThroughputText
    }

    private func matchesSearch(_ session: StudioClientSession) -> Bool {
        guard !searchQuery.isEmpty else { return true }
        let values = [
            session.deviceName,
            session.manufacturer,
            session.macAddress,
            session.ipAddress,
            session.profileName,
            session.imageName,
            session.id.uuidString,
            session.imageID?.uuidString,
            session.profileID?.uuidString,
            session.deploymentRun?.serviceInstanceID.uuidString,
            session.deploymentRun?.publicationGenerationID?.uuidString,
        ].compactMap { $0 }
        return values.contains { $0.localizedCaseInsensitiveContains(searchQuery) }
    }

    private func matchesState(_ session: StudioClientSession) -> Bool {
        switch stateFilter {
        case .all: true
        case .active: session.isActive
        case .completed: session.stage == .complete
        case .failed: session.stage == .failed
        case .ended: !session.isActive && ![.complete, .failed].contains(session.stage)
        }
    }

    private func matchesRun(_ session: StudioClientSession) -> Bool {
        switch runFilter {
        case .all: true
        case .run(let run): session.completeDeploymentRun == run
        case .unreported: session.completeDeploymentRun == nil
        }
    }

    private func matchesIdentity(_ id: UUID?, filter: OptionalIdentityFilter) -> Bool {
        switch filter {
        case .all: true
        case .identity(let expected): id == expected
        case .unreported: id == nil
        }
    }

    private func identityOptions(
        id: KeyPath<StudioClientSession, UUID?>,
        name: KeyPath<StudioClientSession, String>
    ) -> [IdentityOption] {
        var names: [UUID: String] = [:]
        for session in model.snapshot.sessions {
            guard let identity = session[keyPath: id] else { continue }
            names[identity] = session[keyPath: name]
        }
        return names
            .map(IdentityOption.init(id:name:))
            .sorted {
                let comparison = $0.name.localizedStandardCompare($1.name)
                return comparison == .orderedSame
                    ? $0.id.uuidString < $1.id.uuidString
                    : comparison == .orderedAscending
            }
    }

    private func resetFilters() {
        searchQuery = ""
        stateFilter = .all
        runFilter = .all
        profileFilter = .all
        imageFilter = .all
        timeFilter = .all
    }

    private func runLabel(_ run: PXECore.DeploymentRunIdentity) -> String {
        guard let generationID = run.publicationGenerationID,
              let revision = run.catalogRevision else { return "Incomplete run identity" }
        return "Gen \(generationID.uuidString.prefix(8)) · r\(revision)"
    }

    private func runStableID(_ run: PXECore.DeploymentRunIdentity) -> String {
        "\(run.serviceInstanceID.uuidString)-\(run.publicationGenerationID?.uuidString ?? "none")-\(run.catalogRevision.map(String.init) ?? "none")"
    }

    private func runServiceLabel(_ run: PXECore.DeploymentRunIdentity?) -> String {
        guard let run else { return "Service instance not reported" }
        return "Service \(run.serviceInstanceID.uuidString.prefix(8))"
    }

    private func transferRateText(_ session: StudioClientSession) -> String {
        guard model.presentedSessionTelemetryAvailability == .available,
              let bytesPerSecond = session.bytesPerSecond else { return "Rate unavailable" }
        return bytesPerSecond > 0 ? session.formattedRate : "No active transfer"
    }

    private func transferredBytesText(_ session: StudioClientSession) -> String {
        session.bytesTransferred > 0
            ? ByteCountFormatter.string(fromByteCount: session.bytesTransferred, countStyle: .file)
            : "No bytes recorded"
    }

    private func elapsedText(_ session: StudioClientSession) -> String {
        let seconds = max(0, Int((session.endedAt ?? session.lastSeen).timeIntervalSince(session.startedAt)))
        if seconds >= 3_600 { return "\(seconds / 3_600)h \((seconds % 3_600) / 60)m" }
        if seconds >= 60 { return "\(seconds / 60)m \(seconds % 60)s" }
        return "\(seconds)s"
    }
}

struct StudioSessionInspector: View {
    @Environment(StudioAppModel.self) private var model
    let session: StudioClientSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                inspectorHeader

                if model.presentedSessionTelemetryAvailability != .available {
                    StudioNotice(
                        title: model.presentedSessionTelemetryAvailability == .stale
                            ? "Retained session evidence"
                            : "Session telemetry unavailable",
                        detail: model.snapshot.sessionTelemetryMessage
                            ?? "This inspector is not presenting the selected session as live.",
                        symbol: "clock.badge.exclamationmark",
                        tint: StudioPalette.amber
                    )
                }

                if session.stage == .failed {
                    StudioNotice(
                        title: "Boot failed",
                        detail: session.events.last?.message
                            ?? "The service did not report deterministic failure detail for this session.",
                        symbol: "xmark.octagon.fill",
                        tint: StudioPalette.rose,
                        actionTitle: "Open Diagnostics",
                        action: { model.navigate(to: .diagnostics) },
                        actionAccessibilityIdentifier: StudioControlID.Dynamic.session(
                            "openDiagnostics",
                            id: session.id
                        )
                    )
                } else if session.resultLabel == "Ended" {
                    StudioNotice(
                        title: "Session ended without a terminal result",
                        detail: "Ended is not presented as completed or failed. Review the event evidence and telemetry availability.",
                        symbol: "stop.circle",
                        tint: StudioPalette.amber
                    )
                }

                identitySection
                transferSection

                if let insight = session.failureInsight {
                    advisoryInsight(insight)
                }

                timelineSection

                Button("Copy Redacted Evidence", systemImage: "doc.on.doc") {
                    StudioSessionClipboard.copyRedactedEvidence(
                        session,
                        telemetryAvailability: model.presentedSessionTelemetryAvailability
                    )
                }
                .accessibilityIdentifier(StudioControlID.Dynamic.session("copyEvidence", id: session.id))
            }
            .padding(StudioSpacing.xLarge)
        }
        .accessibilityIdentifier("deployments.inspector")
    }

    private var inspectorHeader: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            HStack(alignment: .top, spacing: StudioSpacing.small) {
                Image(systemName: "laptopcomputer")
                    .font(.title3)
                    .foregroundStyle(StudioPalette.sessionColor(session.stage))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.deviceName).font(StudioTypography.sectionTitle)
                    Text(session.manufacturer).font(StudioTypography.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            StudioStatusPill(
                text: "\(session.stage.rawValue) · \(session.resultLabel)",
                symbol: session.stage.symbol,
                color: StudioPalette.sessionColor(session.stage)
            )
        }
    }

    private var identitySection: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            Text("Authoritative identity").font(StudioTypography.sectionTitle)
            StudioPropertyRow(title: "Session", value: session.id.uuidString.lowercased(), monospaced: true)
            StudioPropertyRow(title: "Deployment run", value: session.deploymentRunLabel, monospaced: true)
            StudioPropertyRow(
                title: "Service instance",
                value: session.deploymentRun?.serviceInstanceID.uuidString.lowercased() ?? "Not reported",
                monospaced: true
            )
            StudioPropertyRow(
                title: "Publication generation",
                value: session.deploymentRun?.publicationGenerationID?.uuidString.lowercased() ?? "Not reported",
                monospaced: true
            )
            StudioPropertyRow(
                title: "Catalog revision",
                value: session.deploymentRun?.catalogRevision.map(String.init) ?? "Not reported",
                monospaced: true
            )
            Divider()
            StudioPropertyRow(title: "IP address", value: session.ipAddress, monospaced: true)
            StudioPropertyRow(title: "MAC address", value: session.macAddress, monospaced: true)
            StudioPropertyRow(title: "Firmware", value: session.firmware)
            StudioPropertyRow(title: "Architecture", value: session.architecture)
            StudioPropertyRow(title: "Profile", value: session.profileName)
            StudioPropertyRow(
                title: "Profile ID",
                value: session.profileID?.uuidString.lowercased() ?? "Not reported",
                monospaced: true
            )
            StudioPropertyRow(title: "Boot image", value: session.imageName)
            StudioPropertyRow(
                title: "Image ID",
                value: session.imageID?.uuidString.lowercased() ?? "Not reported",
                monospaced: true
            )
            StudioPropertyRow(
                title: "Started",
                value: session.startedAt.formatted(date: .abbreviated, time: .standard),
                monospaced: true
            )
            StudioPropertyRow(
                title: session.endedAt == nil ? "Last observed" : "Ended",
                value: (session.endedAt ?? session.lastSeen).formatted(date: .abbreviated, time: .standard),
                monospaced: true
            )
        }
    }

    private var transferSection: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            Text("Transfer evidence").font(StudioTypography.sectionTitle)
            StudioPropertyRow(
                title: "Transferred",
                value: session.bytesTransferred > 0
                    ? ByteCountFormatter.string(fromByteCount: session.bytesTransferred, countStyle: .file)
                    : "No bytes recorded",
                monospaced: true
            )
            StudioPropertyRow(
                title: "Current rate",
                value: session.bytesPerSecond.map { $0 > 0 ? session.formattedRate : "No active transfer" }
                    ?? "Unavailable",
                monospaced: true
            )
            if session.stage == .transferring, session.isActive {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Transfer is active; total size and deterministic progress are unavailable")
                Text("IPXease has no authoritative total-byte contract for this client, so progress remains indeterminate.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func advisoryInsight(_ insight: PXECore.GemmaFailureVerdict) -> some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            HStack {
                Label("AI diagnosis", systemImage: "brain.head.profile")
                    .font(StudioTypography.groupTitle)
                Spacer()
                Text("AI-suggested")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(StudioPalette.interactiveTiffany)
            }
            Text("Advisory on-device interpretation only. It never changes session, recipe, campaign, or publication authority.")
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            StudioPropertyRow(title: "Boot stage", value: StudioSessionInsightPresentation.stageTitle(insight.stage))
            if let failureClass = insight.failureClass, !failureClass.isEmpty {
                StudioPropertyRow(title: "Failure class", value: failureClass)
            }
            if let probableCause = insight.probableCause, !probableCause.isEmpty {
                StudioPropertyRow(title: "Likely cause", value: probableCause)
            }
            if let suggestion = insight.suggestion, !suggestion.isEmpty {
                StudioPropertyRow(title: "Suggestion", value: suggestion)
            }
            ForEach(Array(insight.remediations.enumerated()), id: \.offset) { _, remediation in
                Label(
                    StudioSessionInsightPresentation.remediationTitle(remediation),
                    systemImage: "wrench.and.screwdriver"
                )
                .font(StudioTypography.caption)
            }
            if let explanation = insight.explanation, !explanation.isEmpty {
                StudioPropertyRow(title: "Explanation", value: explanation)
            }
        }
        .padding(StudioSpacing.medium)
        .background(
            StudioPalette.interactiveTiffany.opacity(0.06),
            in: RoundedRectangle(cornerRadius: StudioRadius.group, style: .continuous)
        )
    }

    private var timelineSection: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            Text("Session timeline").font(StudioTypography.sectionTitle)
            if session.events.isEmpty {
                Text("Detailed events are unavailable for this bounded snapshot. The absence of events is not proof that no network activity occurred.")
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(session.events.enumerated()), id: \.element.id) { index, event in
                HStack(alignment: .top, spacing: StudioSpacing.small) {
                    VStack(spacing: 0) {
                        Image(systemName: event.stage.symbol)
                            .foregroundStyle(StudioPalette.sessionColor(event.stage))
                        if index < session.events.count - 1 {
                            Rectangle()
                                .fill(StudioPalette.sessionColor(event.stage).opacity(0.24))
                                .frame(width: 1, height: 28)
                        }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.message).font(StudioTypography.caption)
                        Text(event.date.formatted(date: .abbreviated, time: .standard))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct StudioDeploymentActions: View {
    @Environment(StudioAppModel.self) private var model

    var body: some View {
        HStack(spacing: StudioSpacing.small) {
            Button("Refresh", systemImage: "arrow.clockwise", action: model.reconcileServiceState)
                .buttonStyle(.glass)
                .help("Refresh observed client and service state without starting the server.")
                .accessibilityIdentifier("deployments.refresh")
            Button("Network & Services", systemImage: "network") { model.navigate(to: .network) }
                .buttonStyle(.glass)
                .accessibilityIdentifier("deployments.networkSetup")
            Spacer(minLength: StudioSpacing.small)
            if !model.snapshot.sessions.isEmpty {
                Text("\(model.snapshot.sessions.count) recorded \(model.snapshot.sessions.count == 1 ? "session" : "sessions")")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct StudioDeploymentEmptyState: View {
    let symbol: String
    let title: String
    let detail: String
    let isOnline: Bool
    let onOpenNetwork: () -> Void
    let onOpenActivity: () -> Void

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                Label(title, systemImage: symbol)
                    .font(StudioTypography.sectionTitle)
                Text(detail)
                    .font(StudioTypography.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: StudioSpacing.small) { actions }
                    VStack(alignment: .leading, spacing: StudioSpacing.small) { actions }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(StudioSpacing.small)
        }
    }

    @ViewBuilder
    private var actions: some View {
        Button(isOnline ? "Review Network Status" : "Review Network Setup", systemImage: "network", action: onOpenNetwork)
            .buttonStyle(.glassProminent)
            .accessibilityIdentifier("deployments.openNetwork")
        Button("Open Activity", systemImage: "waveform.path", action: onOpenActivity)
            .buttonStyle(.glass)
            .accessibilityIdentifier("deployments.openActivity")
    }
}

private enum StudioSessionClipboard {
    static func copy(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }

    static func copyRedactedEvidence(
        _ session: StudioClientSession,
        telemetryAvailability: StudioObservationAvailability
    ) {
        let eventLines = session.events.map {
            "[\(evidenceTimestamp($0.date))] \($0.stage.rawValue): \($0.message)"
        }
        let lines = [
            "IPXease client-session evidence (network identity redacted)",
            "Telemetry: \(telemetryAvailabilityText(telemetryAvailability))",
            "Session ID: \(session.id.uuidString.lowercased())",
            "Client address: [redacted]",
            "Firmware: \(session.firmware)",
            "Architecture: \(session.architecture)",
            "Deployment run: \(session.deploymentRunLabel)",
            "Service instance: \(session.deploymentRun?.serviceInstanceID.uuidString.lowercased() ?? "not reported")",
            "Publication generation: \(session.deploymentRun?.publicationGenerationID?.uuidString.lowercased() ?? "not reported")",
            "Catalog revision: \(session.deploymentRun?.catalogRevision.map(String.init) ?? "not reported")",
            "Profile ID: \(session.profileID?.uuidString.lowercased() ?? "not reported")",
            "Image ID: \(session.imageID?.uuidString.lowercased() ?? "not reported")",
            "Stage: \(session.stage.rawValue)",
            "Result: \(session.resultLabel)",
            "Started: \(evidenceTimestamp(session.startedAt))",
            "Ended: \(session.endedAt.map(evidenceTimestamp) ?? "not ended")",
            "Bytes transferred: \(session.bytesTransferred)",
        ] + eventLines
        copy(lines.joined(separator: "\n"))
    }

    private static func evidenceTimestamp(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    private static func telemetryAvailabilityText(_ availability: StudioObservationAvailability) -> String {
        switch availability {
        case .available: "available"
        case .stale: "stale"
        case .unavailable: "unavailable"
        }
    }
}

/// Presentation mapping for the structured Gemma boot-failure diagnosis.
/// AI-suggested; the deterministic session record stays authoritative.
enum StudioSessionInsightPresentation {
    static func stageTitle(_ stage: PXECore.GemmaBootStage) -> String {
        switch stage {
        case .unknown: "Unknown stage"
        case .dhcp: "DHCP"
        case .tftp: "TFTP"
        case .http: "HTTP"
        case .ipxeScript: "iPXE script"
        case .kernelFetch: "Kernel fetch"
        case .initrdFetch: "Initrd fetch"
        case .kernelHandoff: "Kernel handoff"
        case .initramfs: "Initramfs"
        case .rootfsDiscovery: "Rootfs discovery"
        case .installerStage: "Installer stage"
        case .postInstallReboot: "Post-install reboot"
        }
    }

    static func remediationTitle(_ remediation: PXECore.GemmaRankedRemediation) -> String {
        let confidence = remediation.confidence.formatted(.percent.precision(.fractionLength(0)))
        return "\(remediation.description) · \(confidence)"
    }
}
