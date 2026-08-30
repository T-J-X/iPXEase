import PXECore
import SwiftUI
import UniformTypeIdentifiers

struct StudioDriverSourcesView: View {
    @Environment(StudioAppModel.self) private var model
    @State private var isShowingPicker = false
    @State private var searchText = ""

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
                    subtitle: "Reference driver folders in place, review exact matches, and resolve conflicts before a client chooses a path.",
                    symbol: StudioDestination.drivers.symbol,
                    accessibilityIdentifier: "screen.drivers"
                )

                StudioNotice(
                    title: "Client decides",
                    detail: "PXEase does not guess Intel, AMD, VST, RST, or VMD from a label. The client reports its hardware, then the exact signed package and architecture are reviewed. No match or multiple matches stops the path with an explanation.",
                    symbol: "person.2.wave.2",
                    tint: StudioPalette.cyan
                )

                if let failure = model.windowsDriverSourceFailure,
                   !model.windowsDriverSources.isEmpty {
                    StudioNotice(
                        title: "Showing the last-known driver inventory",
                        detail: failure,
                        symbol: "clock.badge.exclamationmark",
                        tint: StudioPalette.amber,
                        actionTitle: "Refresh",
                        action: model.refreshWindowsDriverSources,
                        actionAccessibilityIdentifier: StudioControlID.Drivers.refresh,
                        actionAvailability: driverRefreshAvailability
                    )
                }

                sourceInventoryCard
            }
            .studioContentWidth()
            .padding(StudioSpacing.xLarge)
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
        .accessibilityIdentifier("screen.drivers")
    }

    private var sourceInventoryCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.large) {
                StudioSectionHeader(
                    "Reference sources",
                    subtitle: "The original folder remains user-owned and read-only. PXEase stores bounded identity and inventory facts only.",
                    actionTitle: "Add Driver Source…",
                    actionAccessibilityIdentifier: StudioControlID.Drivers.addSource,
                    actionAvailability: model.windowsDriverSourceControlAvailability,
                    action: { isShowingPicker = true }
                )

                if model.isRefreshingWindowsDriverSources && model.windowsDriverSources.isEmpty {
                    HStack(spacing: StudioSpacing.small) {
                        ProgressView().controlSize(.small)
                        Text("Loading driver inventory…")
                            .foregroundStyle(.secondary)
                    }
                } else if filteredSources.isEmpty {
                    StudioEmptyState(
                        symbol: "cpu",
                        title: model.windowsDriverSources.isEmpty ? "No driver sources yet" : "No matching sources",
                        detail: model.windowsDriverSources.isEmpty
                            ? "Add an extracted INF folder. ZIP/EXE extraction, trust verification, and WinPE servicing remain explicitly gated until the supported Windows worker qualifies them."
                            : "Try a different source name or clear the search."
                    )
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(filteredSources) { source in
                            StudioDriverSourceCard(source: source)
                            if source.id != filteredSources.last?.id { Divider().padding(.vertical, StudioSpacing.medium) }
                        }
                    }
                }

                Label(
                    "Adding a source does not automatically select or inject a driver. A future attended or unattended Windows flow must bind exact HWID, architecture, OS, catalog, payload, signature, and session policy.",
                    systemImage: "lock.shield"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityIdentifier("drivers.sourceInventory")
    }

    private var driverRefreshAvailability: StudioControlAvailability {
        model.isRefreshingWindowsDriverSources
            ? .disabled("Wait for the current driver-source refresh to finish.")
            : model.windowsDriverSourceControlAvailability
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

    private var isReady: Bool { source.disposition == .inventoryReady }

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpacing.medium) {
            HStack(alignment: .top, spacing: StudioSpacing.medium) {
                Image(systemName: isReady ? "checkmark.shield" : "lock.shield")
                    .font(.title2)
                    .foregroundStyle(isReady ? StudioPalette.mint : StudioPalette.amber)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text(source.sourceName)
                        .font(.headline)
                    Text("Reference in place · \(source.sourceKind.rawValue)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: StudioSpacing.small)
                Text(isReady ? "Inventory ready" : source.disposition.rawValue)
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

            if source.disposition == .requiresExtraction {
                StudioNotice(
                    title: "Extraction required",
                    detail: "This package cannot be browsed or injected from the macOS host. Use the bounded Windows worker to extract and verify it before it can enter a driver catalog.",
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
                    "Client match is still pending: exact hardware ID, architecture, OS constraints, catalog closure, and worker trust must agree.",
                    systemImage: "person.2.badge.gearshape"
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
