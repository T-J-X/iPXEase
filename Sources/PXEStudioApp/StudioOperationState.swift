import Foundation
import PXECore

enum StudioOperationDomain: String, CaseIterable, Sendable {
    case server
    case imageImport
    case imagePreparation
    case imageRemoval
    case imageLocation
    case download
    case recipePack
    case managementOwner
    case librarySource
    case windowsDriverSource
    case diagnostics
    case taxonomy
    case imageMetadata
    case profile
    case testClient
    case update
    case legacy

    var allowsConcurrentTargets: Bool {
        switch self {
        case .imageRemoval, .imageLocation, .profile:
            true
        default:
            false
        }
    }
}

enum StudioOperationKey: Hashable, Sendable {
    case server
    case imageImport
    case imagePreparation(UUID)
    case imageRemoval(UUID)
    case imageLocation(UUID)
    case download(String)
    case recipePack(String)
    case managementOwner
    case librarySource(UUID)
    case windowsDriverSource(UUID)
    case diagnostics
    case taxonomy(UUID)
    case imageMetadata
    case profile(UUID)
    case profileOrder
    case testClient
    case updateAuthorization
    case legacy

    var domain: StudioOperationDomain {
        switch self {
        case .server: .server
        case .imageImport: .imageImport
        case .imagePreparation: .imagePreparation
        case .imageRemoval: .imageRemoval
        case .imageLocation: .imageLocation
        case .download: .download
        case .recipePack: .recipePack
        case .managementOwner: .managementOwner
        case .librarySource: .librarySource
        case .windowsDriverSource: .windowsDriverSource
        case .diagnostics: .diagnostics
        case .taxonomy: .taxonomy
        case .imageMetadata: .imageMetadata
        case .profile, .profileOrder: .profile
        case .testClient: .testClient
        case .updateAuthorization: .update
        case .legacy: .legacy
        }
    }
}

enum StudioOperationOutcome: Equatable, Sendable {
    case running
    case succeeded
    case unconfirmed
    case cancelled
    case failed(String)

    var detail: String? {
        switch self {
        case .unconfirmed:
            "Status monitoring paused during this request. Refresh server status in Network & Services before retrying."
        case .failed(let message): message
        case .running, .succeeded, .cancelled: nil
        }
    }
}

struct StudioOperationRecord: Identifiable, Equatable, Sendable {
    let id: UUID
    let key: StudioOperationKey
    let label: String
    let startedAt: Date
    var updatedAt: Date
    var outcome: StudioOperationOutcome

    var isActive: Bool { outcome == .running }
}

struct StudioOperationTracker: Sendable {
    private(set) var active: [StudioOperationKey: StudioOperationRecord] = [:]
    private(set) var history: [StudioOperationRecord] = []
    static let maximumHistoryCount = 50

    var activeRecords: [StudioOperationRecord] {
        active.values.sorted { $0.startedAt < $1.startedAt }
    }

    var mostRecentActiveLabel: String? {
        active.values.max(by: { $0.updatedAt < $1.updatedAt })?.label
    }

    mutating func begin(
        _ key: StudioOperationKey,
        label: String,
        at date: Date = Date()
    ) -> UUID? {
        guard active[key] == nil,
              key.domain.allowsConcurrentTargets || !hasActiveOperation(in: key.domain) else {
            return nil
        }
        let id = UUID()
        active[key] = StudioOperationRecord(
            id: id,
            key: key,
            label: label,
            startedAt: date,
            updatedAt: date,
            outcome: .running
        )
        return id
    }

    mutating func finish(
        _ key: StudioOperationKey,
        id: UUID,
        outcome: StudioOperationOutcome,
        at date: Date = Date()
    ) {
        guard var record = active[key], record.id == id else { return }
        active[key] = nil
        record.updatedAt = date
        record.outcome = outcome
        history.insert(record, at: 0)
        if history.count > Self.maximumHistoryCount {
            history.removeLast(history.count - Self.maximumHistoryCount)
        }
    }

    func isActive(_ key: StudioOperationKey) -> Bool {
        active[key] != nil
    }

    func hasActiveOperation(in domain: StudioOperationDomain) -> Bool {
        active.keys.contains { $0.domain == domain }
    }
}

extension DownloadListing {
    func controlRequest(
        for job: DownloadJob,
        action: DownloadJobControlAction,
        keepReusablePartial: Bool
    ) -> DownloadJobControlRequest? {
        // A retry can complete under the same job ID while confirmation is open.
        // Only remove the exact terminal job reviewed, using this listing's revision.
        if action == .removeHistory {
            guard job.state.isTerminal, jobs.contains(job) else { return nil }
        }
        return DownloadJobControlRequest(
            jobID: job.id,
            action: action,
            keepReusablePartial: keepReusablePartial,
            expectedRevision: revision
        )
    }
}
