import SwiftUI

struct StudioDevicesView: View {
    @Environment(StudioAppModel.self) private var model
    @State private var searchQuery = ""
    @State private var filter: SessionFilter = .all

    private enum SessionFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case active = "Active"
        case completed = "Completed"
        var id: String { rawValue }
    }

    private var sessions: [StudioClientSession] {
        model.snapshot.sessions.filter { session in
            let matchesSearch = searchQuery.isEmpty
                || session.deviceName.localizedCaseInsensitiveContains(searchQuery)
                || session.macAddress.localizedCaseInsensitiveContains(searchQuery)
                || session.ipAddress.localizedCaseInsensitiveContains(searchQuery)
            let matchesFilter: Bool
            switch filter {
            case .all: matchesFilter = true
            case .active: matchesFilter = ![.complete, .failed].contains(session.stage)
            case .completed: matchesFilter = [.complete, .failed].contains(session.stage)
            }
            return matchesSearch && matchesFilter
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                StudioPageHeader(
                    title: "Devices & Sessions",
                    subtitle: "Follow every client from firmware discovery to installer handoff.",
                    symbol: StudioDestination.devices.symbol
                )

                HStack {
                    TextField("Search devices, MAC, or IP", text: $searchQuery)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 320)
                    Picker("Session filter", selection: $filter) {
                        ForEach(SessionFilter.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 240)
                    Spacer()
                    if model.isOnline {
                        StudioStatusPill(
                            text: "Listening",
                            symbol: "dot.radiowaves.left.and.right",
                            color: StudioPalette.mint
                        )
                    }
                }
            }
            .padding(24)

            if sessions.isEmpty {
                StudioEmptyState(
                    symbol: "laptopcomputer.slash",
                    title: "No sessions to show",
                    detail: model.isOnline ? "A client will appear here as soon as its firmware requests network boot." : "Start the server, then choose Network Boot from a connected laptop’s firmware menu."
                )
            } else {
                sessionList
            }
        }
        .navigationTitle("Devices & Sessions")
    }

    private var sessionList: some View {
        ScrollView {
            StudioCard(padding: 0) {
                LazyVStack(spacing: 0) {
                    tableHeader
                    Divider()
                    ForEach(sessions) { session in
                        Button {
                            model.selectedSessionID = session.id
                        } label: {
                            sessionRow(session)
                                .background(model.selectedSessionID == session.id ? StudioPalette.indigo.opacity(0.1) : Color.clear)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider().padding(.leading, 58)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
    }

    private var tableHeader: some View {
        HStack {
            Text("DEVICE").frame(maxWidth: .infinity, alignment: .leading)
            Text("BOOT IMAGE").frame(width: 150, alignment: .leading)
            Text("STAGE").frame(width: 150, alignment: .leading)
            Text("RATE").frame(width: 90, alignment: .trailing)
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.tertiary)
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    private func sessionRow(_ session: StudioClientSession) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9)
                    .fill(StudioPalette.sessionColor(session.stage).opacity(0.11))
                Image(systemName: "laptopcomputer")
                    .foregroundStyle(StudioPalette.sessionColor(session.stage))
            }
            .frame(width: 34, height: 34)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(session.deviceName).font(.callout.weight(.medium))
                Text("\(session.ipAddress) · \(session.macAddress)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(session.imageName)
                .font(.caption)
                .lineLimit(2)
                .frame(width: 150, alignment: .leading)

            VStack(alignment: .leading, spacing: 5) {
                Label(session.stage.rawValue, systemImage: session.stage.symbol)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(StudioPalette.sessionColor(session.stage))
                if session.stage == .transferring {
                    if session.bytesPerSecond > 0 {
                        ProgressView(value: session.progress)
                            .tint(StudioPalette.cyan)
                            .frame(width: 126)
                    } else {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 126, alignment: .leading)
                    }
                }
            }
            .frame(width: 150, alignment: .leading)

            Text(session.bytesPerSecond > 0 ? session.formattedRate : "—")
                .font(.caption.monospacedDigit())
                .foregroundStyle(session.bytesPerSecond > 0 ? StudioPalette.cyan : Color.secondary)
                .frame(width: 90, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(session.deviceName), \(session.stage.rawValue), \(session.imageName)")
    }
}

struct StudioSessionInspector: View {
    let session: StudioClientSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 13) {
                    Image(systemName: "laptopcomputer")
                        .font(.system(size: 23, weight: .medium))
                        .foregroundStyle(StudioPalette.sessionColor(session.stage))
                        .frame(width: 52, height: 52)
                        .background(StudioPalette.sessionColor(session.stage).opacity(0.11), in: RoundedRectangle(cornerRadius: 15))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(session.deviceName).font(.title3.weight(.semibold))
                        Text(session.manufacturer).font(.caption).foregroundStyle(.secondary)
                    }
                }

                StudioStatusPill(
                    text: session.stage.rawValue,
                    symbol: session.stage.symbol,
                    color: StudioPalette.sessionColor(session.stage)
                )

                if session.stage == .transferring {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text("Transfer progress").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            if session.bytesTransferred > 0 {
                                Text(ByteCountFormatter.string(fromByteCount: session.bytesTransferred, countStyle: .file))
                                    .font(.caption.monospacedDigit())
                            }
                        }
                        if session.bytesPerSecond > 0 {
                            ProgressView(value: session.progress).tint(StudioPalette.cyan)
                        } else {
                            ProgressView().tint(StudioPalette.cyan)
                        }
                        Text(session.bytesPerSecond > 0 ? session.formattedRate : "Per-device rate unavailable")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(StudioPalette.cyan)
                    }
                }

                Divider()

                property("IP address", session.ipAddress)
                property("MAC address", session.macAddress, monospaced: true)
                property("Firmware", session.firmware)
                property("Architecture", session.architecture)
                property("Boot image", session.imageName)
                property("Started", session.startedAt.formatted(date: .omitted, time: .standard))

                Divider()

                Text("Session timeline").font(.headline)
                if session.events.isEmpty {
                    Text("No detailed events have been reported for this session.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(session.events.enumerated()), id: \.element.id) { index, event in
                    HStack(alignment: .top, spacing: 11) {
                        VStack(spacing: 0) {
                            Image(systemName: event.stage.symbol)
                                .foregroundStyle(StudioPalette.sessionColor(event.stage))
                            if index < session.events.count - 1 {
                                Rectangle()
                                    .fill(StudioPalette.sessionColor(event.stage).opacity(0.25))
                                    .frame(width: 1, height: 23)
                            }
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.message).font(.caption.weight(.medium))
                            Text(event.date.formatted(date: .omitted, time: .standard))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(22)
        }
    }

    private func property(_ title: String, _ value: String, monospaced: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(monospaced ? .caption.monospaced() : .callout).textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}
