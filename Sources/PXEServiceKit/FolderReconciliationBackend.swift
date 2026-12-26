import Foundation
import PXECore

/// Production implementations must use the control-plane mutation admission and
/// owner authorization. The coordinator never opens a CatalogStore directly.
public protocol FolderReconciliationBackend: Sendable {
    func sources() async throws -> [LibrarySource]
    func checkpoint(sourceID: UUID) async throws -> FolderReconciliationCheckpoint?
    func runningGeneration(sourceID: UUID) async throws -> FolderScanGeneration?
    func begin(_ generation: FolderScanGeneration, oneTime: Bool) async throws -> FolderScanGeneration
    func append(_ page: FolderScanPage) async throws -> FolderScanGeneration
    func finish(_ id: UUID, authority: FolderSourceAuthority, at: Date) async throws -> FolderScanCompletionReceipt
    func abort(_ id: UUID, reason: FolderScanTerminalReason) async throws
    func recordFailure(_ result: LibrarySourceScanResult) async throws
    func page(sourceID: UUID, revision: UInt64, cursor: FolderObservationPageCursor?,
              query: String, limit: Int) async throws -> FolderObservationPage
}

public protocol FolderGenerationScanning: Sendable {
    func scan(_ source: LibrarySource, generationID: UUID, permitOneTimeAuthorization: Bool,
              onBegin: @escaping @Sendable (FolderSourceAuthority, Date) async throws -> Void,
              onPage: @escaping @Sendable (FolderScanPage) async throws -> Void) async throws -> FolderScanSummary
}

extension LibrarySourcePagedScanner: FolderGenerationScanning {}

/// A bounded batch is a scheduling hint. No callback path is used as authority.
public struct FolderSourceEventBatch: Hashable, Sendable {
    public let cursor: FolderEventCursor?
    public let requiresBaseline: Bool
    public let rootChanged: Bool
    public init(cursor: FolderEventCursor?, requiresBaseline: Bool = false, rootChanged: Bool = false) {
        self.cursor = cursor
        self.requiresBaseline = requiresBaseline
        self.rootChanged = rootChanged
    }
    public func merging(_ other: Self) -> Self {
        let cursor: FolderEventCursor?
        if let a = self.cursor, let b = other.cursor, a.volumeHistoryID == b.volumeHistoryID {
            cursor = a.eventID >= b.eventID ? a : b
        } else { cursor = other.cursor ?? self.cursor }
        return Self(cursor: cursor,
                    requiresBaseline: requiresBaseline || other.requiresBaseline ||
                        (self.cursor != nil && other.cursor != nil && self.cursor?.volumeHistoryID != other.cursor?.volumeHistoryID),
                    rootChanged: rootChanged || other.rootChanged)
    }
}

public protocol FolderSourceEventSession: Sendable {
    var authority: FolderSourceAuthority { get }
    var observationMode: FolderObservationMode { get }
    var requiresBaseline: Bool { get }
    /// A snapshot captured before traversal. Events received later remain dirty.
    func captureCursor() -> FolderEventCursor?
    /// Returns only after callback delivery and the security grant have drained.
    func close() async
}

public protocol FolderSourceEventOpening: Sendable {
    func open(_ source: LibrarySource, checkpoint: FolderReconciliationCheckpoint?, unfinished: Bool,
              onEvent: @escaping @Sendable (FolderSourceEventBatch) async -> Void) async throws -> any FolderSourceEventSession
}

/// App-hosted only: this cannot enlarge the privileged XPC protocol.
public struct RuntimeFolderReconciliationBackend: FolderReconciliationBackend {
    private let runtime: DaemonServiceRuntime
    private let client: DaemonXPCClientIdentity
    public init(runtime: DaemonServiceRuntime, client: DaemonXPCClientIdentity) {
        self.runtime = runtime
        self.client = client
    }
    public func sources() async throws -> [LibrarySource] { try await runtime.hostedFolderSources(client: client) }
    public func checkpoint(sourceID: UUID) async throws -> FolderReconciliationCheckpoint? {
        try await runtime.hostedFolderCheckpoint(sourceID: sourceID, client: client)
    }
    public func runningGeneration(sourceID: UUID) async throws -> FolderScanGeneration? {
        try await runtime.hostedFolderRunningGeneration(sourceID: sourceID, client: client)
    }
    public func begin(_ generation: FolderScanGeneration, oneTime: Bool) async throws -> FolderScanGeneration {
        try await runtime.hostedFolderBegin(generation, oneTime: oneTime, client: client)
    }
    public func append(_ page: FolderScanPage) async throws -> FolderScanGeneration {
        try await runtime.hostedFolderAppend(page, client: client)
    }
    public func finish(_ id: UUID, authority: FolderSourceAuthority, at: Date) async throws -> FolderScanCompletionReceipt {
        try await runtime.hostedFolderFinish(id, authority: authority, at: at, client: client)
    }
    public func abort(_ id: UUID, reason: FolderScanTerminalReason) async throws {
        try await runtime.hostedFolderAbort(id, reason: reason, client: client)
    }
    public func recordFailure(_ result: LibrarySourceScanResult) async throws {
        try await runtime.hostedFolderFailure(result, client: client)
    }
    public func page(sourceID: UUID, revision: UInt64, cursor: FolderObservationPageCursor?,
                     query: String, limit: Int) async throws -> FolderObservationPage {
        try await runtime.hostedFolderPage(sourceID: sourceID, revision: revision, cursor: cursor,
                                         query: query, limit: limit, client: client)
    }
}
