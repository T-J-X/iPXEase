import Charts
import Foundation
import SwiftUI

struct StudioOverviewView: View {
    @Environment(StudioAppModel.self) private var model

    private let metricColumns = [GridItem(.adaptive(minimum: 180), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                StudioPageHeader(
                    title: "Overview",
                    subtitle: "Your network boot environment at a glance.",
                    symbol: StudioDestination.overview.symbol
                )

                serverHero

                LazyVGrid(columns: metricColumns, alignment: .leading, spacing: 14) {
                    StudioMetricCard(
                        title: "Ready images",
                        value: "\(model.readyImageCount)",
                        detail: "\(model.snapshot.images.count) total in library",
                        symbol: "square.stack.3d.up.fill",
                        tint: StudioPalette.indigo
                    )
                    StudioMetricCard(
                        title: "Active clients",
                        value: "\(model.snapshot.activeSessions.count)",
                        detail: model.isOnline ? "Live PXE sessions" : "Starts with the server",
                        symbol: "laptopcomputer.and.arrow.down",
                        tint: StudioPalette.cyan
                    )
                    StudioMetricCard(
                        title: "Current throughput",
                        value: currentThroughput,
                        detail: model.activeWorkCount == 1 ? "1 active operation" : "\(model.activeWorkCount) active operations",
                        symbol: "arrow.up.arrow.down.circle.fill",
                        tint: StudioPalette.mint
                    )
                    StudioMetricCard(
                        title: "Managed storage",
                        value: ByteCountFormatter.string(fromByteCount: model.snapshot.libraryBytes, countStyle: .file),
                        detail: "Original media + boot assets",
                        symbol: "externaldrive.fill",
                        tint: StudioPalette.amber
                    )
                }

                HStack(alignment: .top, spacing: 16) {
                    throughputCard
                        .frame(maxWidth: .infinity)
                    activeSessionsCard
                        .frame(width: 340)
                }

                recentActivity
            }
            .padding(24)
        }
        .background(Color.clear)
        .navigationTitle("Overview")
    }

    private var currentThroughput: String {
        let value = model.snapshot.throughput.last?.megabytesPerSecond ?? 0
        return value < 0.1 ? "—" : String(format: "%.1f MB/s", value)
    }

    private var serverHero: some View {
        StudioCard(padding: 0) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 9) {
                        StudioLiveDot(isLive: model.isOnline)
                        Text(model.snapshot.phase.title.uppercased())
                            .font(.caption.weight(.bold))
                            .tracking(1.3)
                            .foregroundStyle(StudioPalette.phaseColor(model.snapshot.phase))
                    }

                    VStack(alignment: .leading, spacing: 7) {
                        Text(model.isOnline ? "The network is ready to boot." : "Bring your boot network online.")
                            .font(.system(size: 29, weight: .bold, design: .rounded))
                            .fixedSize(horizontal: false, vertical: true)
                        Text(
                            model.isOnline
                                ? "PXE Studio is advertising signed boot options without replacing your router’s DHCP service."
                                : "Preflight the wired interface, then safely advertise your Linux and Windows installers."
                        )
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 490, alignment: .leading)
                    }

                    HStack(spacing: 13) {
                        StudioServerToggle()
                        Label(model.snapshot.interfaceLabel, systemImage: "cable.connector")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(26)
                .frame(maxWidth: .infinity, alignment: .leading)

                StudioNetworkConstellation(
                    isOnline: model.isOnline,
                    sessions: model.snapshot.activeSessions
                )
                .frame(width: 390, height: 236)
                .clipped()
            }
            .background {
                LinearGradient(
                    colors: [StudioPalette.indigo.opacity(0.08), StudioPalette.cyan.opacity(0.03), .clear],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }

    private var throughputCard: some View {
        StudioCard {
            VStack(alignment: .leading, spacing: 16) {
                StudioSectionHeader("Network throughput", subtitle: "Last three minutes · HTTP boot assets")

                Chart(model.snapshot.throughput) { point in
                    AreaMark(
                        x: .value("Time", point.date),
                        y: .value("Megabytes per second", point.megabytesPerSecond)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(
                        .linearGradient(
                            colors: [StudioPalette.cyan.opacity(0.34), StudioPalette.indigo.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    LineMark(
                        x: .value("Time", point.date),
                        y: .value("Megabytes per second", point.megabytesPerSecond)
                    )
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(StudioPalette.cyan)
                }
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                        AxisGridLine().foregroundStyle(Color.primary.opacity(0.07))
                        AxisValueLabel {
                            if let rate = value.as(Double.self) {
                                Text("\(rate, specifier: "%.0f")")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .frame(height: 180)
                .accessibilityLabel("Network throughput chart")
                .accessibilityValue(currentThroughput)
            }
        }
    }

    private var activeSessionsCard: some View {
        StudioCard {
            VStack(alignment: .leading, spacing: 14) {
                StudioSectionHeader("Live sessions", subtitle: model.isOnline ? "Clients seen on this subnet" : "Server is offline")

                if model.snapshot.activeSessions.isEmpty {
                    StudioEmptyState(
                        symbol: "laptopcomputer.slash",
                        title: "No active clients",
                        detail: model.isOnline ? "Waiting for a device to request network boot." : "Start the server to discover PXE clients."
                    )
                    .frame(minHeight: 178)
                } else {
                    ForEach(model.snapshot.activeSessions.prefix(3)) { session in
                        Button {
                            model.selectedSessionID = session.id
                            model.destination = .devices
                        } label: {
                            HStack(spacing: 11) {
                                Image(systemName: session.stage.symbol)
                                    .foregroundStyle(StudioPalette.sessionColor(session.stage))
                                    .frame(width: 20)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(session.deviceName)
                                        .font(.callout.weight(.medium))
                                    Text(session.stage.rawValue)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if session.stage == .transferring {
                                    Text(session.bytesPerSecond > 0 ? session.formattedRate : "In progress")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(StudioPalette.cyan)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if session.id != model.snapshot.activeSessions.prefix(3).last?.id {
                            Divider()
                        }
                    }
                    Spacer(minLength: 2)
                }
            }
            .frame(minHeight: 220, alignment: .top)
        }
    }

    private var recentActivity: some View {
        StudioCard {
            VStack(alignment: .leading, spacing: 14) {
                StudioSectionHeader("Recent activity", subtitle: "Important server and library events", actionTitle: "View all") {
                    model.destination = .activity
                }

                ForEach(model.snapshot.activity.prefix(4)) { event in
                    HStack(spacing: 12) {
                        Image(systemName: event.symbol)
                            .foregroundStyle(StudioPalette.activityColor(event.level))
                            .frame(width: 22)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.title).font(.callout.weight(.medium))
                            Text(event.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Text(event.date, style: .relative)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

private struct StudioNetworkConstellation: View {
    let isOnline: Bool
    let sessions: [StudioClientSession]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion || !isOnline)) { timeline in
            Canvas { context, size in
                let center = CGPoint(x: size.width * 0.52, y: size.height * 0.52)
                let nodes = [
                    CGPoint(x: size.width * 0.18, y: size.height * 0.28),
                    CGPoint(x: size.width * 0.84, y: size.height * 0.22),
                    CGPoint(x: size.width * 0.83, y: size.height * 0.76),
                    CGPoint(x: size.width * 0.24, y: size.height * 0.82)
                ]

                for (index, node) in nodes.enumerated() {
                    var path = Path()
                    path.move(to: center)
                    path.addLine(to: node)
                    context.stroke(path, with: .color(StudioPalette.cyan.opacity(isOnline ? 0.34 : 0.12)), lineWidth: 1)

                    if isOnline, index < max(1, sessions.count), !reduceMotion {
                        let time = timeline.date.timeIntervalSinceReferenceDate
                        let progress = (time * 0.34 + Double(index) * 0.21).truncatingRemainder(dividingBy: 1)
                        let point = CGPoint(
                            x: center.x + (node.x - center.x) * progress,
                            y: center.y + (node.y - center.y) * progress
                        )
                        context.fill(Path(ellipseIn: CGRect(x: point.x - 2.5, y: point.y - 2.5, width: 5, height: 5)), with: .color(StudioPalette.cyan))
                    }

                    let nodeColor = index < sessions.count && isOnline ? StudioPalette.mint : StudioPalette.indigo
                    context.fill(Path(ellipseIn: CGRect(x: node.x - 8, y: node.y - 8, width: 16, height: 16)), with: .color(nodeColor.opacity(0.18)))
                    context.stroke(Path(ellipseIn: CGRect(x: node.x - 5, y: node.y - 5, width: 10, height: 10)), with: .color(nodeColor.opacity(0.8)), lineWidth: 1.5)
                }

                context.fill(Path(ellipseIn: CGRect(x: center.x - 31, y: center.y - 31, width: 62, height: 62)), with: .color(StudioPalette.indigo.opacity(0.13)))
                context.stroke(Path(ellipseIn: CGRect(x: center.x - 24, y: center.y - 24, width: 48, height: 48)), with: .color(StudioPalette.cyan.opacity(0.7)), lineWidth: 1.5)
                context.draw(
                    Text("PXE").font(.caption.bold()).foregroundStyle(StudioPalette.cyan),
                    at: center
                )
            }
        }
        .overlay(alignment: .bottomTrailing) {
            Text(isOnline ? "LIVE TOPOLOGY" : "TOPOLOGY STANDBY")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .tracking(1.1)
                .foregroundStyle(.tertiary)
                .padding(14)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Network constellation")
        .accessibilityValue(isOnline ? "Server connected to \(sessions.count) active clients" : "Server offline")
    }
}
