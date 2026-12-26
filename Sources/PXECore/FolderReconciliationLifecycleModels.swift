import Foundation

public enum FolderObservationMode: String, Codable, Hashable, Sendable {
    case none, eventHistory, polling
}

public enum FolderReconciliationPhase: String, Codable, Hashable, Sendable {
    case disabled, authorizationRequired, queued, opening, scanning, cancelling
    case idle, offline, failed, suspended
}

/// Passive operator state. Progress has no known denominator; completion alone
/// changes the last committed listing. This is never boot/readiness authority.
public struct FolderSourceReconciliationStatus: Hashable, Sendable {
    public let sourceID: UUID
    public let sourceRevision: UInt64
    public let phase: FolderReconciliationPhase
    public let observationMode: FolderObservationMode
    public let generationID: UUID?
    public let progress: FolderScanProgress
    public let lastCompletedAt: Date?
    public let lastReceipt: FolderScanCompletionReceipt?
    public let detail: String?

    public init(sourceID: UUID, sourceRevision: UInt64, phase: FolderReconciliationPhase,
                observationMode: FolderObservationMode = .none, generationID: UUID? = nil,
                progress: FolderScanProgress = .init(), lastCompletedAt: Date? = nil,
                lastReceipt: FolderScanCompletionReceipt? = nil, detail: String? = nil) {
        self.sourceID = sourceID
        self.sourceRevision = sourceRevision
        self.phase = phase
        self.observationMode = observationMode
        self.generationID = generationID
        self.progress = progress
        self.lastCompletedAt = lastCompletedAt
        self.lastReceipt = lastReceipt
        self.detail = detail
    }
}

public enum FolderReconciliationRequestDisposition: String, Hashable, Sendable {
    case scheduled, coalesced
}

/// Identifies the actual worker (including coalescing), not a UI request nonce.
/// Cancel must present this revision and ID, so a stale row cannot cancel a
/// later generation. Page request tokens remain owned by the UI.
public struct FolderReconciliationRequestReceipt: Hashable, Sendable {
    public let sourceID: UUID
    public let sourceRevision: UInt64
    public let generationID: UUID
    public let disposition: FolderReconciliationRequestDisposition

    public init(sourceID: UUID, sourceRevision: UInt64, generationID: UUID,
                disposition: FolderReconciliationRequestDisposition) {
        self.sourceID = sourceID
        self.sourceRevision = sourceRevision
        self.generationID = generationID
        self.disposition = disposition
    }
}

/// Ephemeral permission produced only by an explicit fresh folder-picker grant
/// after saving that bookmark. It cannot be persisted or restored at launch.
/// The app is the authority boundary; the generation ID is consumed once.
public struct FolderOneTimeAuthorization: Hashable, Sendable {
    public let generationID: UUID
    public let sourceID: UUID
    public let sourceRevision: UInt64
    public let bookmarkSHA256: String
    public let grantedAt: Date

    public init(source: LibrarySource, grantedAt: Date = Date(), generationID: UUID = UUID()) {
        self.generationID = generationID
        self.sourceID = source.id
        self.sourceRevision = source.revision
        self.bookmarkSHA256 = source.bookmarkSHA256
        self.grantedAt = grantedAt
    }

    public func requireMatches(_ source: LibrarySource, now: Date) throws {
        let age = now.timeIntervalSince(grantedAt)
        guard source.id == sourceID, source.revision == sourceRevision,
              source.bookmarkSHA256 == bookmarkSHA256, source.accessPolicy == .askEveryTime,
              source.isEnabled, !source.isAccessReleased, age.isFinite, age >= 0, age <= 300 else {
            throw LibrarySourceContractError.invalid("Select the folder again to authorize this one scan.")
        }
    }
}
