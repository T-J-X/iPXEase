import CryptoKit
import Foundation

/// A device-history cursor is a scheduling hint, never filesystem authority.
public struct FolderEventCursor: Codable, Hashable, Sendable {
    public let volumeHistoryID: UUID
    public let eventID: UInt64

    public init(volumeHistoryID: UUID, eventID: UInt64) {
        self.volumeHistoryID = volumeHistoryID
        self.eventID = eventID
    }

    private enum CodingKeys: String, CodingKey { case volumeHistoryID, eventID }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        volumeHistoryID = try values.decode(UUID.self, forKey: .volumeHistoryID)
        let decimal = try values.decode(String.self, forKey: .eventID)
        guard let parsed = UInt64(decimal), String(parsed) == decimal else {
            throw LibrarySourceContractError.invalid("The persisted folder event ID is not a canonical UInt64.")
        }
        eventID = parsed
        try validate()
    }

    public func encode(to encoder: Encoder) throws {
        try validate()
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(volumeHistoryID, forKey: .volumeHistoryID)
        try values.encode(String(eventID), forKey: .eventID)
    }

    public func validate() throws {
        guard eventID > 0, eventID < UInt64.max else {
            throw LibrarySourceContractError.invalid("The folder event cursor is invalid.")
        }
    }
}

/// Bound to the selected bookmark/configuration and the live read-only root.
/// No absolute path or bookmark bytes are transported in a scan checkpoint.
public struct FolderSourceAuthority: Codable, Hashable, Sendable {
    public let sourceID: UUID
    public let sourceRevision: UInt64
    public let bookmarkSHA256: String
    public let configurationSHA256: String
    public let volumeIdentifier: String?
    public let rootDevice: UInt64
    public let rootFileID: UInt64

    public init(source: LibrarySource, volumeIdentifier: String?, rootDevice: UInt64, rootFileID: UInt64) throws {
        try source.validateForPersistence()
        self.sourceID = source.id
        self.sourceRevision = source.revision
        self.bookmarkSHA256 = source.bookmarkSHA256
        self.configurationSHA256 = try Self.configurationFingerprint(source)
        self.volumeIdentifier = volumeIdentifier
        self.rootDevice = rootDevice
        self.rootFileID = rootFileID
        try validate()
    }

    public func validate() throws {
        guard sourceRevision > 0, sourceRevision < UInt64(Int64.max), rootFileID > 0,
              (volumeIdentifier?.utf8.count ?? 0) <= 4_096 else {
            throw LibrarySourceContractError.invalid("The folder scan authority is invalid.")
        }
        for hash in [bookmarkSHA256, configurationSHA256] {
            guard hash.utf8.count == 64, hash.utf8.allSatisfy({
                (48...57).contains($0) || (97...102).contains($0)
            }) else { throw LibrarySourceContractError.invalid("The folder authority hash is invalid.") }
        }
    }

    public func requireMatches(_ source: LibrarySource) throws {
        try validate()
        try source.validateForPersistence()
        guard source.id == sourceID, source.revision == sourceRevision,
              source.bookmarkSHA256 == bookmarkSHA256,
              try Self.configurationFingerprint(source) == configurationSHA256,
              source.isEnabled, !source.isAccessReleased,
              source.volumeIdentifierHint.map({ $0.isEmpty || $0 == volumeIdentifier }) ?? true else {
            throw LibrarySourceContractError.invalid("The folder changed during reconciliation. Refresh and scan again.")
        }
    }

    private static func configurationFingerprint(_ source: LibrarySource) throws -> String {
        struct Configuration: Encodable {
            let sourceID: UUID
            let bookmark: String
            let enabled: Bool
            let recursive: Bool
            let includes: [String]
            let excludes: [String]
            let accessPolicy: LibrarySourceAccessPolicy
            let released: Bool
            let volume: String?
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(Configuration(
            sourceID: source.id, bookmark: source.bookmarkSHA256, enabled: source.isEnabled,
            recursive: source.isRecursive, includes: source.includePatterns, excludes: source.excludePatterns,
            accessPolicy: source.accessPolicy, released: source.isAccessReleased, volume: source.volumeIdentifierHint
        ))
        return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }
}

public struct FolderScanProgress: Codable, Hashable, Sendable {
    public let visitedEntries: Int64
    public let skippedEntries: Int64
    public let discoveredImages: Int64

    public init(visitedEntries: Int64 = 0, skippedEntries: Int64 = 0, discoveredImages: Int64 = 0) {
        self.visitedEntries = visitedEntries
        self.skippedEntries = skippedEntries
        self.discoveredImages = discoveredImages
    }

    public func validate() throws {
        guard visitedEntries >= 0, skippedEntries >= 0, discoveredImages >= 0,
              skippedEntries <= visitedEntries, discoveredImages <= visitedEntries - skippedEntries else {
            throw LibrarySourceContractError.invalid("The folder scan progress is invalid.")
        }
    }

    public func requireAdvances(_ prior: Self, pageImageCount: Int) throws {
        try validate()
        guard visitedEntries >= prior.visitedEntries, skippedEntries >= prior.skippedEntries,
              discoveredImages >= prior.discoveredImages,
              discoveredImages - prior.discoveredImages == Int64(pageImageCount) else {
            throw LibrarySourceContractError.invalid("The folder scan progress moved backwards or lost observations.")
        }
    }
}

public struct FolderScanPage: Codable, Hashable, Sendable {
    public static let maximumImages = 256
    public static let maximumEncodedBytes = 2 * 1_024 * 1_024
    public let generationID: UUID
    public let sequence: UInt64
    public let images: [DiscoveredLibraryImage]
    public let progress: FolderScanProgress
    public let isLast: Bool

    public init(generationID: UUID, sequence: UInt64, images: [DiscoveredLibraryImage],
                progress: FolderScanProgress, isLast: Bool) {
        self.generationID = generationID
        self.sequence = sequence
        self.images = images
        self.progress = progress
        self.isLast = isLast
    }

    public func validatedBytes(authority: FolderSourceAuthority) throws -> Data {
        try authority.validate()
        try progress.validate()
        guard sequence < UInt64(Int64.max), images.count <= Self.maximumImages else {
            throw LibrarySourceContractError.invalid("The folder scan page exceeds its bound.")
        }
        var paths: Set<String> = []
        var identifiers: Set<UUID> = []
        for image in images {
            try image.validateForPersistence()
            guard image.sourceID == authority.sourceID, identifiers.insert(image.id).inserted,
                  paths.insert(image.relativePath.lowercased()).inserted,
                  image.availability == .available || image.availability == .changed,
                  image.discoveryInspection.state != .inspected ||
                    image.discoveryInspection.sourceRevision == authority.sourceRevision + 1 else {
                throw LibrarySourceContractError.invalid("The folder scan page contains invalid observations.")
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(self)
        guard bytes.count <= Self.maximumEncodedBytes else {
            throw LibrarySourceContractError.invalid("The folder scan page exceeds 2 MiB.")
        }
        return bytes
    }
}

public enum FolderScanTerminalReason: String, Codable, Hashable, Sendable {
    case cancelled, failed, interrupted
}

public struct FolderScanGeneration: Codable, Hashable, Sendable {
    public let id: UUID
    public let authority: FolderSourceAuthority
    public let processedThrough: FolderEventCursor?
    public let startedAt: Date
    public var nextPageSequence: UInt64
    public var lastPageSHA256: String?
    public var progress: FolderScanProgress
    public var traversalComplete: Bool

    public init(id: UUID = UUID(), authority: FolderSourceAuthority, processedThrough: FolderEventCursor?,
                startedAt: Date = Date()) {
        self.id = id
        self.authority = authority
        self.processedThrough = processedThrough
        self.startedAt = startedAt
        self.nextPageSequence = 0
        self.lastPageSHA256 = nil
        self.progress = .init()
        self.traversalComplete = false
    }

    public func validate() throws {
        try authority.validate()
        try processedThrough?.validate()
        try progress.validate()
        guard startedAt.timeIntervalSince1970.isFinite,
              nextPageSequence <= UInt64(Int64.max),
              !traversalComplete || nextPageSequence > 0 else {
            throw LibrarySourceContractError.invalid("The folder scan generation is invalid.")
        }
        if let lastPageSHA256 {
            guard lastPageSHA256.count == 64, lastPageSHA256.utf8.allSatisfy({
                (48...57).contains($0) || (97...102).contains($0)
            }) else { throw LibrarySourceContractError.invalid("The folder page digest is invalid.") }
        }
        guard (nextPageSequence == 0) == (lastPageSHA256 == nil) else {
            throw LibrarySourceContractError.invalid("The folder page acknowledgement is incomplete.")
        }
    }
}

public struct FolderScanCompletionReceipt: Codable, Hashable, Sendable {
    public let generationID: UUID
    public let sourceID: UUID
    public let sourceRevision: UInt64
    public let progress: FolderScanProgress
    public let processedThrough: FolderEventCursor?
    public let completedAt: Date

    public init(generationID: UUID, sourceID: UUID, sourceRevision: UInt64, progress: FolderScanProgress,
                processedThrough: FolderEventCursor?, completedAt: Date) {
        self.generationID = generationID
        self.sourceID = sourceID
        self.sourceRevision = sourceRevision
        self.progress = progress
        self.processedThrough = processedThrough
        self.completedAt = completedAt
    }

    public func validate() throws {
        try progress.validate()
        try processedThrough?.validate()
        guard sourceRevision > 1, sourceRevision <= UInt64(Int64.max), completedAt.timeIntervalSince1970.isFinite else {
            throw LibrarySourceContractError.invalid("The folder completion receipt is invalid.")
        }
    }
}

public struct FolderReconciliationCheckpoint: Codable, Hashable, Sendable {
    public let authority: FolderSourceAuthority
    public let receipt: FolderScanCompletionReceipt

    public init(authority: FolderSourceAuthority, receipt: FolderScanCompletionReceipt) throws {
        self.authority = authority
        self.receipt = receipt
        try validate()
    }

    public func validate() throws {
        try authority.validate()
        try receipt.validate()
        guard receipt.sourceID == authority.sourceID, receipt.sourceRevision == authority.sourceRevision + 1 else {
            throw LibrarySourceContractError.invalid("The folder checkpoint authority does not match its receipt.")
        }
    }

    /// Continuation requires the committed revision and a freshly measured root
    /// on the same device-history lineage. The coordinator must additionally
    /// force a baseline for dropped/root-change events or unfinished staging.
    public func canContinueEventHistory(source: LibrarySource, liveAuthority: FolderSourceAuthority,
                                        volumeHistoryID: UUID) throws -> Bool {
        try validate()
        try liveAuthority.requireMatches(source)
        return source.accessPolicy == .persistedBookmark && receipt.sourceRevision == source.revision &&
            authority.sourceID == liveAuthority.sourceID && authority.bookmarkSHA256 == liveAuthority.bookmarkSHA256 &&
            authority.configurationSHA256 == liveAuthority.configurationSHA256 &&
            authority.volumeIdentifier == liveAuthority.volumeIdentifier && authority.rootDevice == liveAuthority.rootDevice &&
            authority.rootFileID == liveAuthority.rootFileID && receipt.processedThrough?.volumeHistoryID == volumeHistoryID
    }
}

public struct FolderObservationPageCursor: Codable, Hashable, Sendable {
    public let sourceID: UUID
    public let sourceRevision: UInt64
    public let query: String
    public let relativePath: String
    public let observationID: UUID
    public let isMissing: Bool

    public init(sourceID: UUID, sourceRevision: UInt64, query: String, relativePath: String,
                observationID: UUID, isMissing: Bool) {
        self.sourceID = sourceID
        self.sourceRevision = sourceRevision
        self.query = query
        self.relativePath = relativePath
        self.observationID = observationID
        self.isMissing = isMissing
    }
}

public struct FolderObservationPage: Codable, Hashable, Sendable {
    public let sourceID: UUID
    public let sourceRevision: UInt64
    public let images: [DiscoveredLibraryImage]
    public let totalCount: Int64
    public let nextCursor: FolderObservationPageCursor?

    public init(sourceID: UUID, sourceRevision: UInt64, images: [DiscoveredLibraryImage],
                totalCount: Int64, nextCursor: FolderObservationPageCursor?) {
        self.sourceID = sourceID
        self.sourceRevision = sourceRevision
        self.images = images
        self.totalCount = totalCount
        self.nextCursor = nextCursor
    }
}
