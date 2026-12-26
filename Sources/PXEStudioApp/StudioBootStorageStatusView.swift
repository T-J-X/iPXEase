import Foundation
import SwiftUI

struct StudioBootStorageStatusSection: View {
    let monitor: StudioBootStorageMonitor
    @State private var isPayloadUsageExpanded = false

    var body: some View {
        Section("Boot-preparation storage") {
            if let summary = monitor.summary {
                StudioBootStorageMetrics(
                    summary: summary, isStale: monitor.isStale,
                    isPayloadUsageExpanded: $isPayloadUsageExpanded
                )
            } else if monitor.isRefreshing {
                ProgressView("Reading library storage…")
                    .accessibilityIdentifier(StudioControlID.Settings.storageLoading)
            } else {
                Text("Refresh to measure the volume used for derived PXE payloads.")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier(StudioControlID.Settings.storageUnavailable)
            }

            if let failure = monitor.failureMessage {
                Label(failure, systemImage: "externaldrive.badge.exclamationmark")
                    .font(.caption)
                    .foregroundStyle(StudioPalette.amber)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(StudioControlID.Settings.storageFailure)
            }

            HStack(spacing: StudioSpacing.small) {
                Button("Refresh Storage", systemImage: "arrow.clockwise") {
                    Task { await monitor.refresh() }
                }
                .studioControlAvailability(
                    monitor.isRefreshing
                        ? .disabled("Wait for the current storage measurement to finish.")
                        : .enabled("Read the managed-library volume and current payload budget. This does not start PXE or remove files.")
                )
                .accessibilityIdentifier(StudioControlID.Settings.storageRefresh)
                if monitor.isRefreshing, monitor.summary != nil {
                    ProgressView().controlSize(.small)
                        .accessibilityLabel("Refreshing storage")
                }
                Spacer(minLength: 0)
            }

            Text("In Library sources below, choose Prune derived cache for a folder. Active payloads and original ISOs are preserved. Other files on this volume may also need space.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(StudioControlID.Settings.storageRecovery)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(StudioControlID.Settings.storageStatus)
        .task { await monitor.refresh() }
    }
}

private struct StudioBootStorageMetrics: View {
    let summary: StudioBootStorageSummary
    let isStale: Bool
    @Binding var isPayloadUsageExpanded: Bool

    var body: some View {
        LabeledContent("Volume", value: summary.volume.name ?? "Name unavailable")
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(StudioControlID.Settings.storageVolume)
        LabeledContent("Mount") {
            Text(summary.volume.volumeURL?.path ?? "Unknown")
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(StudioControlID.Settings.storageMount)
        LabeledContent("Volume type", value: volumeType)
        LabeledContent("Available to this app", value: bytes(summary.availableCapacityBytes))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(StudioControlID.Settings.storageAvailable)
        LabeledContent("Free-space reserve", value: bytes(summary.minimumFreeSpaceReserveBytes))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(StudioControlID.Settings.storageReserve)
        LabeledContent("Remaining preparation budget", value: bytes(summary.preparationHeadroomBytes))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(StudioControlID.Settings.storageHeadroom)

        if isStale {
            Label("Last-known measurement; refresh before preparing media.", systemImage: "clock.badge.exclamationmark")
                .font(.caption)
                .foregroundStyle(StudioPalette.amber)
                .accessibilityIdentifier(StudioControlID.Settings.storageStale)
        } else if summary.availableCapacityBytes == nil {
            Label("macOS did not report available capacity. Preparation still checks space before it starts.", systemImage: "questionmark.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else if summary.capacityIsBelowReserve {
            Label("The free-space reserve is not currently met. Free space on this volume, then refresh.", systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(StudioPalette.amber)
                .fixedSize(horizontal: false, vertical: true)
        } else if summary.budgetHeadroomBytes == 0 {
            Label("The payload budget is full. Review disposable source cache below.", systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(StudioPalette.amber)
                .fixedSize(horizontal: false, vertical: true)
        }

        Button {
            isPayloadUsageExpanded.toggle()
        } label: {
            HStack(spacing: StudioSpacing.small) {
                Image(systemName: isPayloadUsageExpanded ? "chevron.down" : "chevron.right")
                    .font(.caption.weight(.semibold))
                    .frame(width: 12)
                    .accessibilityHidden(true)
                Text("Payload usage")
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Payload usage")
        .accessibilityValue(isPayloadUsageExpanded ? "Expanded" : "Collapsed")
        .accessibilityIdentifier(StudioControlID.Settings.storageUsage)

        if isPayloadUsageExpanded {
            LabeledContent("Derived payloads", value: bytes(summary.committedPhysicalBytes))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(StudioControlID.Settings.storageCommitted)
            LabeledContent("Reserved for pending work", value: bytes(summary.pendingMaximumPhysicalBytes))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(StudioControlID.Settings.storagePending)
            LabeledContent("Payload limit", value: bytes(summary.configuredCeilingBytes))
            LabeledContent("Cache eligible for pruning", value: bytes(summary.eligibleCachePhysicalBytes))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(StudioControlID.Settings.storageEligibleCache)
            LabeledContent("Protected or retained payloads", value: bytes(summary.protectedPhysicalBytes))
            Text("These figures cover derived PXE payloads, not original ISOs or AI models. Space released can differ on shared filesystems. A new preparation must still pass its own space check.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }

        LabeledContent(isStale ? "Last measured" : "Measured") {
            Text(summary.measuredAt, format: .dateTime.month().day().hour().minute())
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(StudioControlID.Settings.storageMeasuredAt)
    }

    private var volumeType: String {
        if summary.volume.isRemovable == true { return "Removable" }
        if let isInternal = summary.volume.isInternal { return isInternal ? "Internal" : "External" }
        return "Unknown"
    }

    private func bytes(_ value: Int64?) -> String {
        value.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .binary) } ?? "Unknown"
    }
}
