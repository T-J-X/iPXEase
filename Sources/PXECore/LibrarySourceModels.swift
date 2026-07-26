import CryptoKit
import Foundation

public enum LibrarySourceAvailability: String, Codable, CaseIterable, Hashable, Sendable {
    case unknown
    case available
    case unavailable
    case staleBookmark
    case permissionDenied
    case volumeMissing
    case failed
}

public enum LibrarySourceScanOutcome: String, Codable, CaseIterable, Hashable, Sendable {
    case completed
    case cancelled
    case failed
}

public enum LibrarySourceContractError: Error, LocalizedError, Sendable, Equatable {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): message
        }
    }
}

/// A user-selected folder grant. `folderDisplayHint` is presentation-only and
/// must never be used as filesystem authority by the daemon.
public struct LibrarySource: Codable, Identifiable, Hashable, Sendable {
    public static let maximumBookmarkBytes = 64 * 1_024
    public static let maximumPatterns = 32

    public var id: UUID
    public var name: String
    public var isEnabled: Bool
    public var bookmarkData: Data
    public var bookmarkSHA256: String
    public var folderDisplayHint: String
    public var isRecursive: Bool
    public var includePatterns: [String]
    public var excludePatterns: [String]
    public var createdAt: Date
    public var updatedAt: Date
    public var lastScanAttemptedAt: Date?
    public var lastScanSucceededAt: Date?
    public var availability: LibrarySourceAvailability
    public var errorCode: String?
    public var errorMessage: String?
    public var volumeIdentifierHint: String?
    public var bookmarkIsStale: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool = true,
        bookmarkData: Data,
        bookmarkSHA256: String? = nil,
        folderDisplayHint: String,
        isRecursive: Bool = false,
        includePatterns: [String] = ["*.iso"],
        excludePatterns: [String] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        lastScanAttemptedAt: Date? = nil,
        lastScanSucceededAt: Date? = nil,
        availability: LibrarySourceAvailability = .unknown,
        errorCode: String? = nil,
        errorMessage: String? = nil,
        volumeIdentifierHint: String? = nil,
        bookmarkIsStale: Bool = false
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.bookmarkData = bookmarkData
        self.bookmarkSHA256 = bookmarkSHA256 ?? Self.digest(bookmarkData)
        self.folderDisplayHint = folderDisplayHint
        self.isRecursive = isRecursive
        self.includePatterns = includePatterns
        self.excludePatterns = excludePatterns
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastScanAttemptedAt = lastScanAttemptedAt
        self.lastScanSucceededAt = lastScanSucceededAt
        self.availability = availability
        self.errorCode = errorCode
        self.errorMessage = errorMessage
        self.volumeIdentifierHint = volumeIdentifierHint
        self.bookmarkIsStale = bookmarkIsStale
    }

    public func validateForPersistence() throws {
        try Self.validateText(name, field: "source name", maximumBytes: 120, required: true)
        guard !bookmarkData.isEmpty, bookmarkData.count <= Self.maximumBookmarkBytes else {
            throw LibrarySourceContractError.invalid("The source bookmark is empty or exceeds 64 KiB.")
        }
        guard bookmarkSHA256 == Self.digest(bookmarkData) else {
            throw LibrarySourceContractError.invalid("The source bookmark digest does not match its opaque bytes.")
        }
        try Self.validateText(folderDisplayHint, field: "folder display hint", maximumBytes: 512, required: true)
        guard !isRecursive else {
            throw LibrarySourceContractError.invalid("Recursive source scans are not enabled in this release.")
        }
        try Self.validatePatterns(includePatterns, field: "include")
        try Self.validatePatterns(excludePatterns, field: "exclude")
        guard !includePatterns.isEmpty else {
            throw LibrarySourceContractError.invalid("At least one include pattern is required.")
        }
        if let errorCode {
            try Self.validateText(errorCode, field: "source error code", maximumBytes: 128, required: false)
        }
        if let errorMessage {
            try Self.validateText(errorMessage, field: "source error message", maximumBytes: 1_024, required: false)
        }
        if let volumeIdentifierHint {
            try Self.validateText(
                volumeIdentifierHint,
                field: "volume identifier hint",
                maximumBytes: 512,
                required: false
            )
        }
    }

    public static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func validatePatterns(_ patterns: [String], field: String) throws {
        guard patterns.count <= maximumPatterns else {
            throw LibrarySourceContractError.invalid("Too many source \(field) patterns were supplied.")
        }
        for pattern in patterns {
            try validateText(pattern, field: "\(field) pattern", maximumBytes: 255, required: true)
            guard !pattern.contains("/"), !pattern.contains("\\"),
                  !pattern.contains("["), !pattern.contains("]") else {
                throw LibrarySourceContractError.invalid(
                    "Source patterns support filename literals, * and ? only."
                )
            }
        }
    }

    private static func validateText(
        _ value: String,
        field: String,
        maximumBytes: Int,
        required: Bool
    ) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!required || !trimmed.isEmpty), value.utf8.count <= maximumBytes,
              !value.contains("\0"), !value.contains("\r"), !value.contains("\n") else {
            throw LibrarySourceContractError.invalid("The \(field) is invalid or too long.")
        }
    }
}

/// Metadata discovered under a source. It deliberately contains no absolute path.
public struct DiscoveredLibraryImage: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var sourceID: UUID
    public var relativePath: String
    public var filename: String
    public var byteCount: Int64
    public var modificationDate: Date
    public var fileResourceIdentifier: Data?
    public var volumeIdentifier: Data?
    public var discoveredAt: Date

    public init(
        id: UUID,
        sourceID: UUID,
        relativePath: String,
        filename: String,
        byteCount: Int64,
        modificationDate: Date,
        fileResourceIdentifier: Data? = nil,
        volumeIdentifier: Data? = nil,
        discoveredAt: Date = Date()
    ) {
        self.id = id
        self.sourceID = sourceID
        self.relativePath = relativePath
        self.filename = filename
        self.byteCount = byteCount
        self.modificationDate = modificationDate
        self.fileResourceIdentifier = fileResourceIdentifier
        self.volumeIdentifier = volumeIdentifier
        self.discoveredAt = discoveredAt
    }

    public func validateForPersistence() throws {
        guard !relativePath.isEmpty, relativePath == filename,
              relativePath.utf8.count <= 255,
              !relativePath.contains("/"), !relativePath.contains("\\"),
              relativePath != ".", relativePath != "..",
              !relativePath.hasPrefix("."),
              relativePath.lowercased().hasSuffix(".iso"),
              byteCount > 0 else {
            throw LibrarySourceContractError.invalid("Discovered image metadata is unsafe or invalid.")
        }
        guard (fileResourceIdentifier?.count ?? 0) <= 4_096,
              (volumeIdentifier?.count ?? 0) <= 4_096 else {
            throw LibrarySourceContractError.invalid("A discovered filesystem identifier exceeds 4 KiB.")
        }
    }
}

public struct LibrarySourceScanResult: Codable, Hashable, Sendable {
    public static let maximumImages = 2_048

    public var jobID: UUID
    public var sourceID: UUID
    public var startedAt: Date
    public var completedAt: Date
    public var outcome: LibrarySourceScanOutcome
    public var availability: LibrarySourceAvailability
    public var bookmarkWasStale: Bool
    public var images: [DiscoveredLibraryImage]
    public var visitedEntryCount: Int
    public var skippedEntryCount: Int
    public var errorCode: String?
    public var errorMessage: String?

    public init(
        jobID: UUID = UUID(),
        sourceID: UUID,
        startedAt: Date,
        completedAt: Date = Date(),
        outcome: LibrarySourceScanOutcome,
        availability: LibrarySourceAvailability,
        bookmarkWasStale: Bool = false,
        images: [DiscoveredLibraryImage] = [],
        visitedEntryCount: Int = 0,
        skippedEntryCount: Int = 0,
        errorCode: String? = nil,
        errorMessage: String? = nil
    ) {
        self.jobID = jobID
        self.sourceID = sourceID
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.outcome = outcome
        self.availability = availability
        self.bookmarkWasStale = bookmarkWasStale
        self.images = images
        self.visitedEntryCount = visitedEntryCount
        self.skippedEntryCount = skippedEntryCount
        self.errorCode = errorCode
        self.errorMessage = errorMessage
    }

    public func validateForPersistence() throws {
        guard completedAt >= startedAt, images.count <= Self.maximumImages,
              visitedEntryCount >= 0, skippedEntryCount >= 0 else {
            throw LibrarySourceContractError.invalid("The source scan result is invalid or exceeds its bound.")
        }
        guard outcome == .completed || images.isEmpty else {
            throw LibrarySourceContractError.invalid("Only a completed scan may replace discovered image metadata.")
        }
        var paths: Set<String> = []
        for image in images {
            guard image.sourceID == sourceID, paths.insert(image.relativePath.lowercased()).inserted else {
                throw LibrarySourceContractError.invalid("The source scan contains duplicate or mismatched images.")
            }
            try image.validateForPersistence()
        }
        if let errorCode, errorCode.utf8.count > 128 {
            throw LibrarySourceContractError.invalid("The source scan error code is too long.")
        }
        if let errorMessage, errorMessage.utf8.count > 1_024 {
            throw LibrarySourceContractError.invalid("The source scan error message is too long.")
        }
    }
}

public struct LibrarySourceUpsertRequest: Codable, Hashable, Sendable {
    public var source: LibrarySource
    public init(source: LibrarySource) { self.source = source }
}

public struct LibrarySourceRemovalRequest: Codable, Hashable, Sendable {
    public var sourceID: UUID
    public init(sourceID: UUID) { self.sourceID = sourceID }
}

public struct LibrarySourceScanCommitRequest: Codable, Hashable, Sendable {
    public var result: LibrarySourceScanResult
    public init(result: LibrarySourceScanResult) { self.result = result }
}

public struct LibrarySourceListingRequest: Codable, Hashable, Sendable {
    public var sourceID: UUID?
    public var imageLimit: Int

    public init(sourceID: UUID? = nil, imageLimit: Int = 512) {
        self.sourceID = sourceID
        self.imageLimit = imageLimit
    }
}

public struct LibrarySourceListing: Codable, Hashable, Sendable {
    public var sources: [LibrarySource]
    public var images: [DiscoveredLibraryImage]

    public init(sources: [LibrarySource], images: [DiscoveredLibraryImage]) {
        self.sources = sources
        self.images = images
    }
}
