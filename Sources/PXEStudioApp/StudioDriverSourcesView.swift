import PXECore
import SwiftUI
import UniformTypeIdentifiers

struct StudioDriverSourcesView: View {
    @Environment(StudioAppModel.self) private var model
    @State private var isShowingPicker = false
    @State private var isShowingWindowsPreparation = false
    @State private var isShowingDriverArchiveExtraction = false
    @State private var windowsPreparation: StudioWindowsServicingWorkflow?
    @State private var searchText = ""
    @State private var pendingRemovalSource: WindowsDriverSourceRecord?
    @State private var isShowingRemovalPrompt = false

    private var filteredSources: [WindowsDriverSourceRecord] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return model.windowsDriverSources }
        return model.windowsDriverSources.filter {
            [$0.sourceName, $0.displayHint, $0.sourceKind.rawValue, $0.disposition.rawValue]
                .joined(separator: " ")
                .localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: StudioSpacing.xLarge) {
                StudioPageHeader(
                    title: "Drivers",
                    subtitle: "Review Windows driver folders and their saved boot-profile selections.",
                    symbol: StudioDestination.drivers.symbol,
                    accessibilityIdentifier: "screen.drivers"
                )

                if let failure = model.windowsDriverSourceFailure,
                   !model.windowsDriverSources.isEmpty {
                    StudioNotice(
                        title: "Showing the last-known driver inventory",
                        detail: failure,
                        symbol: "clock.badge.exclamationmark",
                        tint: StudioPalette.amber
                    )
                }

                sourceInventoryCard

                GroupBox("Offline Windows preparation") {
                    VStack(alignment: .leading, spacing: StudioSpacing.small) {
                        Text("Use a reviewed Windows worker to create a separate boot WIM candidate.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Text("Select a prepared Windows profile with its attached flat driver package, review imported hardware inventory, then approve a preparation plan. Worker enrollment and signature checks are separate from actual PC boot testing.")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("Open Windows Preparation…", systemImage: "pc") {
                            if windowsPreparation == nil { windowsPreparation = model.makeWindowsServicingWorkflow() }
                            isShowingWindowsPreparation = true
                        }
                        .accessibilityIdentifier("drivers.windowsPreparation.open")
                        Button("Extract Driver Archive…", systemImage: "archivebox") {
                            if windowsPreparation == nil { windowsPreparation = model.makeWindowsServicingWorkflow() }
                            isShowingDriverArchiveExtraction = true
                        }
                        .accessibilityIdentifier("drivers.archiveExtraction.open")
                        Text("Review ZIP or CAB archives with the enrolled worker. Vendor EXE installers require trusted external extraction before choosing their prepared INF/CAT folder.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                StudioNotice(
                    title: "Review before deployment",
                    detail: "Adding a folder inventories its drivers. To deliver a package, edit a Windows boot profile and choose its extracted driver package folder under Windows drivers. Windows checks its signature and device match when loading it; inventory alone does not establish compatibility.",
                    symbol: "info.circle",
                    tint: StudioPalette.cyan
                )
            }
            .studioContentWidth()
            .padding(StudioSpacing.xLarge)
        }
        .sheet(isPresented: $isShowingWindowsPreparation) {
            if let windowsPreparation { StudioWindowsServicingView(workflow: windowsPreparation) }
        }
        .sheet(isPresented: $isShowingDriverArchiveExtraction) {
            if let windowsPreparation { StudioWindowsDriverArchiveExtractionView(workflow: windowsPreparation) }
        }
        .searchable(text: $searchText, placement: .toolbar, prompt: "Search sources")
        .accessibilityIdentifier(StudioControlID.Drivers.search)
        .task { await model.refreshWindowsDriverSources() }
        .fileImporter(
            isPresented: $isShowingPicker,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false,
            onCompletion: handleSelection
        )
        .alert(
            "Remove driver inventory entry?",
            isPresented: $isShowingRemovalPrompt,
            presenting: pendingRemovalSource
        ) { source in
            Button("Remove from Inventory", role: .destructive) {
                pendingRemovalSource = nil
                Task { await model.removeWindowsDriverSource(source) }
            }
            Button("Cancel", role: .cancel) { pendingRemovalSource = nil }
        } message: { source in
            Text("Remove \(source.sourceName) from the recorded inventory. Original files and prepared driver packages will remain intact.")
        }
        .accessibilityIdentifier("screen.drivers")
    }

    private var sourceInventoryCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                StudioSectionHeader(
                    "Driver folders",
                    subtitle: "Add an extracted folder containing Windows INF packages.",
                    actionTitle: model.removingWindowsDriverSourceID != nil
                        ? "Removing Entry…"
                        : (model.isAddingWindowsDriverSource ? "Inspecting Source…" : "Add Driver Source…"),
                    actionAccessibilityIdentifier: StudioControlID.Drivers.addSource,
                    actionAvailability: model.windowsDriverSourceControlAvailability,
                    action: { isShowingPicker = true }
                )

                if model.isAddingWindowsDriverSource {
                    HStack(spacing: StudioSpacing.small) {
                        ProgressView().controlSize(.small)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(model.removingWindowsDriverSourceID == nil ? "Inspecting driver folder…" : "Removing inventory entry…")
                                .font(.body.weight(.medium))
                            Text(model.removingWindowsDriverSourceID == nil
                                ? "Checking packages and hardware IDs. You can continue using \(StudioBrand.displayName)."
                                : "Confirming the inventory change. Original driver files remain intact.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("drivers.inspectionProgress")
                } else if !model.canManageWindowsDriverSources,
                          !model.isRefreshingWindowsDriverSources {
                    VStack(alignment: .leading, spacing: StudioSpacing.small) {
                        Label(model.windowsDriverSourceManagementHelp, systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if model.usesPrivilegedService,
                           model.helperStatus != .enabled || !model.hasManagementOwner {
                            SettingsLink {
                                Label("Open Settings", systemImage: "gearshape")
                            }
                            .help("Approve the helper in General, then authorize management access in Security.")
                            .accessibilityIdentifier("drivers.openSettings")
                        }
                    }
                }

                if model.isRefreshingWindowsDriverSources && model.windowsDriverSources.isEmpty {
                    HStack(spacing: StudioSpacing.small) {
                        ProgressView().controlSize(.small)
                        Text("Loading driver inventory…")
                            .foregroundStyle(.secondary)
                    }
                } else if filteredSources.isEmpty {
                    StudioEmptyState(
                        symbol: "cpu",
                        title: model.windowsDriverSources.isEmpty
                            ? (model.windowsDriverSourceFailure == nil ? "Add your first driver folder" : "Driver inventory unavailable")
                            : "No matching sources",
                        detail: model.windowsDriverSources.isEmpty
                            ? (model.windowsDriverSourceFailure
                                ?? "Choose a folder containing extracted INF driver packages. Extract ZIP or EXE packages before adding them.")
                            : "Try a different source name or clear the search."
                    )
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(filteredSources) { source in
                            let links = model.driverProfileLinks(for: source.id)
                            StudioDriverSourceCard(
                                source: source,
                                linkedProfiles: links,
                                removalAvailability: removalAvailability(for: links),
                                openProfile: { profileID in
                                    model.destination = .profiles
                                    model.selectedProfileID = profileID
                                },
                                openProfiles: { model.destination = .profiles },
                                removeSource: {
                                    pendingRemovalSource = source
                                    isShowingRemovalPrompt = true
                                }
                            )
                            if source.id != filteredSources.last?.id { Divider().padding(.vertical, StudioSpacing.medium) }
                        }
                    }
                }

                HStack {
                    Text("\(model.windowsDriverSources.count) driver \(model.windowsDriverSources.count == 1 ? "folder" : "folders")")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Refresh", systemImage: "arrow.clockwise") {
                        model.refreshWindowsDriverSources()
                    }
                    .studioControlAvailability(driverRefreshAvailability)
                    .accessibilityIdentifier(StudioControlID.Drivers.refresh)
                }
            }
        }
        .accessibilityIdentifier("drivers.sourceInventory")
    }

    private var driverRefreshAvailability: StudioControlAvailability {
        if model.isRefreshingWindowsDriverSources {
            return .disabled("Wait for the current driver-source refresh to finish.")
        }
        let sourceAvailability = model.windowsDriverSourceControlAvailability
        return sourceAvailability.isEnabled
            ? .enabled("Refresh the current driver-source inventory.")
            : sourceAvailability
    }

    private func removalAvailability(
        for links: [StudioWindowsDriverSourcePresentation.ProfileLink]?
    ) -> StudioControlAvailability {
        guard let links else { return .disabled(StudioAppModel.driverProfileLinksPending) }
        guard links.isEmpty else {
            return .disabled("Remove this source's driver selection or reference from its linked boot profiles first.")
        }
        let availability = model.windowsDriverSourceControlAvailability
        return availability.isEnabled
            ? .enabled("Remove only this inventory entry. Original files and prepared driver packages remain intact.")
            : availability
    }

    private func handleSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            model.inspectAndAddWindowsDriverSource(from: url)
        case .failure(let error):
            guard (error as NSError).code != NSUserCancelledError else { return }
            model.presentedError = "Could not choose that driver folder: \(error.localizedDescription)"
        }
    }
}

private struct StudioDriverSourceCard: View {
    let source: WindowsDriverSourceRecord
    let linkedProfiles: [StudioWindowsDriverSourcePresentation.ProfileLink]?
    let removalAvailability: StudioControlAvailability
    let openProfile: (UUID) -> Void
    let openProfiles: () -> Void
    let removeSource: () -> Void
    @State private var showsDetails = false

    private var isReady: Bool { source.disposition == .inventoryReady }

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.medium) {
            HStack(alignment: .top, spacing: StudioSpacing.medium) {
                Image(systemName: isReady ? "list.bullet.rectangle" : "exclamationmark.triangle")
                    .font(.title2)
                    .foregroundStyle(isReady ? StudioPalette.mint : StudioPalette.amber)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text(source.sourceName)
                        .font(.headline)
                    Text(StudioWindowsDriverSourcePresentation.sourceKind(source.sourceKind))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: StudioSpacing.small)
                Text(StudioWindowsDriverSourcePresentation.disposition(source.disposition))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isReady ? StudioPalette.mint : StudioPalette.amber)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], alignment: .leading, spacing: StudioSpacing.small) {
                StudioDriverFact(label: "INF packages", value: "\(source.infRecordCount)", symbol: "doc.text")
                StudioDriverFact(label: "Architectures", value: "\(source.architectureCount)", symbol: "cpu")
                StudioDriverFact(label: "Hardware IDs", value: "\(source.hardwareIDCount)", symbol: "link")
                StudioDriverFact(label: "Executables", value: "\(source.executableRecordCount)", symbol: "shippingbox")
            }

            StudioPropertyRow(title: "Source", value: source.displayHint, symbol: "folder")
            StudioPropertyRow(title: "Digest", value: String(source.sourceSHA256.prefix(20)) + "…", symbol: "number")

            if let linkedProfiles {
                StudioDriverSourceProfileLinks(
                    sourceID: source.id, links: linkedProfiles,
                    openProfile: openProfile, openProfiles: openProfiles
                )
            } else {
                Text(StudioAppModel.driverProfileLinksPending)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Open Boot Profiles", systemImage: "rectangle.stack", action: openProfiles)
                    .help("Use the refresh or connection options in Boot Profiles to check driver usage.")
                    .accessibilityIdentifier("drivers.source.\(source.id.uuidString).openProfiles")
            }

            HStack(spacing: StudioSpacing.medium) {
                Button(showsDetails ? "Hide Details" : "Show Details", systemImage: showsDetails ? "chevron.up" : "chevron.down") {
                    showsDetails.toggle()
                }
                .accessibilityIdentifier("drivers.source.\(source.id.uuidString).details")
                Spacer()
                Button("Remove from Inventory…", systemImage: "minus.circle", action: removeSource)
                    .studioControlAvailability(removalAvailability)
                    .accessibilityIdentifier("drivers.source.\(source.id.uuidString).remove")
            }

            if showsDetails { StudioDriverSourceDetails(source: source) }

            if source.disposition == .requiresExtraction {
                StudioNotice(
                    title: "Extraction required",
                        detail: "Extract this package first, then add the folder containing its INF files.",
                    symbol: "exclamationmark.triangle",
                    tint: StudioPalette.amber
                )
            } else if source.disposition == .noDriverINF {
                StudioNotice(
                    title: "No INF package found",
                    detail: "The source is retained for review but cannot satisfy a driver request until a supported INF catalog is discovered.",
                    symbol: "questionmark.folder",
                    tint: StudioPalette.amber
                )
            } else {
                Label(
                    "Inventory records do not verify signatures or client compatibility. Windows checks the selected package when loading it.",
                    systemImage: "info.circle"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("drivers.source.\(source.id.uuidString)")
    }
}

private struct StudioDriverFact: View {
    let label: String
    let value: String
    let symbol: String

    var body: some View {
        HStack(spacing: StudioSpacing.small) {
            Image(systemName: symbol)
                .foregroundStyle(StudioPalette.cyan)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(value)
                    .font(.body.weight(.semibold).monospacedDigit())
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct StudioDriverSourceProfileLinks: View {
    let sourceID: UUID
    let links: [StudioWindowsDriverSourcePresentation.ProfileLink]
    let openProfile: (UUID) -> Void
    let openProfiles: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            if links.isEmpty {
                Text("Not used by any saved boot profile")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Open Boot Profiles", systemImage: "rectangle.stack", action: openProfiles)
                    .help("Edit a Windows profile and choose its extracted driver package folder.")
                    .accessibilityIdentifier("drivers.source.\(sourceID.uuidString).openProfiles")
            } else {
                Text("Linked boot profiles")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(links) { link in
                    Button {
                        openProfile(link.id)
                    } label: {
                        HStack {
                            Label(link.name, systemImage: link.hasPreparedPackage ? "cpu.fill" : "link")
                            Spacer()
                            Text(link.detail).font(.caption).foregroundStyle(.secondary)
                            Image(systemName: "arrow.up.forward")
                        }
                    }
                    .accessibilityIdentifier("drivers.source.\(sourceID.uuidString).profile.\(link.id.uuidString)")
                }
            }
        }
    }
}

private struct StudioDriverSourceDetails: View {
    let source: WindowsDriverSourceRecord

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.small) {
            LabeledContent("Last inspected") {
                Text(source.inspectedAt, format: .dateTime.day().month().year().hour().minute())
            }
            LabeledContent("Recorded source size") {
                Text(source.sourceByteCount, format: .byteCount(style: .file))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("Inventory SHA-256").font(.caption).foregroundStyle(.secondary)
                Text(source.sourceSHA256).font(.caption.monospaced()).textSelection(.enabled)
            }
            Text("This recorded summary does not reopen the original folder. To inspect changed files, choose the folder again. Attaching a package to a profile separately verifies all delivered bytes.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("drivers.source.\(source.id.uuidString).metadata")
    }
}
