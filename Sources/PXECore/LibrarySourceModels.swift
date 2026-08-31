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

/// Controls how PXEase may reacquire a user-selected source folder.
///
/// The bookmark remains opaque capability material; the display hint is never
/// authority. `askEveryTime` keeps the source in the catalog but requires the
/// app to present the folder picker before a new scan. `persistedBookmark` is
/// the normal reopen policy after an explicit user grant.
public enum LibrarySourceAccessPolicy: String, Codable, CaseIterable, Hashable, Sendable {
    case persistedBookmark
    case askEveryTime
}

public enum LibrarySourceScanOutcome: String, Codable, CaseIterable, Hashable, Sendable {
    case completed
    case cancelled
    case failed
}

public enum DiscoveredLibraryImageAvailability: String, Codable, CaseIterable, Hashable, Sendable {
    case available
    case offline
    case missing
    case changed
    case permissionBlocked
}

/// Coarse deterministic family available to catalogue presentation for a
/// watched-folder observation. This is not a boot profile, readiness result,
/// recipe match, or unattended-install authority.
public enum LibrarySourceDiscoveryFamily: String, Codable, CaseIterable, Hashable, Sendable {
    case windows
    case linux
    case unknown
}

public enum LibrarySourceDiscoveryInspectionState: String, Codable, CaseIterable, Hashable, Sendable {
    /// No current bounded descriptor inspection is authoritative. The
    /// observation remains visible but cannot gain a family capability.
    case unavailable
    /// A bounded deterministic inspection completed and is bound to the
    /// observation fingerprint and source revision below.
    case inspected
}

/// The only discovery-inspection data persisted for a watched-folder ISO.
/// Raw descriptor bytes, evidence bundles, filenames-as-signals, model output,
/// recipes, profiles, and boot capabilities are deliberately absent.
public struct LibrarySourceDiscoveryInspection: Codable, Hashable, Sendable {
    public private(set) var state: LibrarySourceDiscoveryInspectionState
    public private(set) var family: LibrarySourceDiscoveryFamily?
    public private(set) var sourceRevision: UInt64?
    public private(set) var observationFingerprintSHA256: String?

    public static let unavailable = LibrarySourceDiscoveryInspection(
        state: .unavailable,
        family: nil,
        sourceRevision: nil,
        observationFingerprintSHA256: nil
    )

    public static func inspected(
        family: LibrarySourceDiscoveryFamily,
        sourceRevision: UInt64,
        observationFingerprintSHA256: String
    ) -> LibrarySourceDiscoveryInspection {
        LibrarySourceDiscoveryInspection(
            state: .inspected,
            family: family,
            sourceRevision: sourceRevision,
            observationFingerprintSHA256: observationFingerprintSHA256
        )
    }

    private init(
        state: LibrarySourceDiscoveryInspectionState,
        family: LibrarySourceDiscoveryFamily?,
        sourceRevision: UInt64?,
        observationFingerprintSHA256: String?
    ) {
        self.state = state
        self.family = family
        self.sourceRevision = sourceRevision
        self.observationFingerprintSHA256 = observationFingerprintSHA256
    }

    private enum CodingKeys: String, CodingKey {
        case state
        case family
        case sourceRevision
        case observationFingerprintSHA256
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            state: try values.decode(LibrarySourceDiscoveryInspectionState.self, forKey: .state),
            family: try values.decodeIfPresent(LibrarySourceDiscoveryFamily.self, forKey: .family),
            sourceRevision: try values.decodeIfPresent(UInt64.self, forKey: .sourceRevision),
            observationFingerprintSHA256: try values.decodeIfPresent(
                String.self,
                forKey: .observationFingerprintSHA256
            )
        )
        try validateShape()
    }

    public func validate(for image: DiscoveredLibraryImage) throws {
        try validateShape()
        guard state == .unavailable || observationFingerprintSHA256 == image.observationFingerprintSHA256 else {
            throw LibrarySourceContractError.invalid(
                "The discovery inspection is not bound to the observed ISO metadata."
            )
        }
    }

    private func validateShape() throws {
        switch state {
        case .unavailable:
            guard family == nil, sourceRevision == nil, observationFingerprintSHA256 == nil else {
                throw LibrarySourceContractError.invalid(
                    "An unavailable discovery inspection cannot retain classification authority."
                )
            }
        case .inspected:
            guard family != nil,
                  let sourceRevision,
                  (1...UInt64(Int64.max)).contains(sourceRevision),
                  let observationFingerprintSHA256,
                  observationFingerprintSHA256.utf8.count == 64,
                  observationFingerprintSHA256.utf8.allSatisfy({ byte in
                      (48...57).contains(byte) || (97...102).contains(byte)
                  }) else {
                throw LibrarySourceContractError.invalid(
                    "The discovery inspection binding is incomplete or invalid."
                )
            }
        }
    }
}

public enum OpaqueBookmarkGrant {
    public static let maximumBytes = 64 * 1_024

    public static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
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
    public static let maximumBookmarkBytes = OpaqueBookmarkGrant.maximumBytes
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
    public var accessPolicy: LibrarySourceAccessPolicy
    /// A released source remains in the catalog for truthful history, but its
    /// bookmark is no longer an active capability until the user relinks it.
    public var isAccessReleased: Bool
    /// The zero-based user-visible position requested for this source. A nil
    /// value keeps an existing source in place and appends a new source, which
    /// preserves compatibility with payloads produced before ordering existed.
    public var sortOrder: Int64?
    public var revision: UInt64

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
        bookmarkIsStale: Bool = false,
        accessPolicy: LibrarySourceAccessPolicy = .persistedBookmark,
        isAccessReleased: Bool = false,
        sortOrder: Int64? = nil,
        revision: UInt64 = 1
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
        self.accessPolicy = accessPolicy
        self.isAccessReleased = isAccessReleased
        self.sortOrder = sortOrder
        self.revision = revision
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, isEnabled, bookmarkData, bookmarkSHA256, folderDisplayHint
        case isRecursive, includePatterns, excludePatterns, createdAt, updatedAt
        case lastScanAttemptedAt, lastScanSucceededAt, availability, errorCode
        case errorMessage, volumeIdentifierHint, bookmarkIsStale, accessPolicy
        case isAccessReleased, sortOrder, revision
    }

    /// Decode old catalog/XPC payloads without silently turning a missing new
    /// policy field into an authority grant or a released source.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try values.decode(UUID.self, forKey: .id),
            name: try values.decode(String.self, forKey: .name),
            isEnabled: try values.decode(Bool.self, forKey: .isEnabled),
            bookmarkData: try values.decode(Data.self, forKey: .bookmarkData),
            bookmarkSHA256: try values.decode(String.self, forKey: .bookmarkSHA256),
            folderDisplayHint: try values.decode(String.self, forKey: .folderDisplayHint),
            isRecursive: try values.decode(Bool.self, forKey: .isRecursive),
            includePatterns: try values.decode([String].self, forKey: .includePatterns),
            excludePatterns: try values.decode([String].self, forKey: .excludePatterns),
            createdAt: try values.decode(Date.self, forKey: .createdAt),
            updatedAt: try values.decode(Date.self, forKey: .updatedAt),
            lastScanAttemptedAt: try values.decodeIfPresent(Date.self, forKey: .lastScanAttemptedAt),
            lastScanSucceededAt: try values.decodeIfPresent(Date.self, forKey: .lastScanSucceededAt),
            availability: try values.decode(LibrarySourceAvailability.self, forKey: .availability),
            errorCode: try values.decodeIfPresent(String.self, forKey: .errorCode),
            errorMessage: try values.decodeIfPresent(String.self, forKey: .errorMessage),
            volumeIdentifierHint: try values.decodeIfPresent(String.self, forKey: .volumeIdentifierHint),
            bookmarkIsStale: try values.decodeIfPresent(Bool.self, forKey: .bookmarkIsStale) ?? false,
            accessPolicy: try values.decodeIfPresent(LibrarySourceAccessPolicy.self, forKey: .accessPolicy)
                ?? .persistedBookmark,
            isAccessReleased: try values.decodeIfPresent(Bool.self, forKey: .isAccessReleased) ?? false,
            sortOrder: try values.decodeIfPresent(Int64.self, forKey: .sortOrder),
            revision: try values.decodeIfPresent(UInt64.self, forKey: .revision) ?? 1
        )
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
        if let sortOrder, sortOrder < 0 {
            throw LibrarySourceContractError.invalid("The source sort order is invalid.")
        }
        guard (1...UInt64(Int64.max)).contains(revision) else {
            throw LibrarySourceContractError.invalid("The source revision is invalid.")
        }
        if isAccessReleased && availability == .available {
            throw LibrarySourceContractError.invalid(
                "A released source cannot be reported as available."
            )
        }
    }

    public static func digest(_ data: Data) -> String {
        OpaqueBookmarkGrant.digest(data)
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
    public var availability: DiscoveredLibraryImageAvailability
    public var lastSeenAt: Date
    public var missingSince: Date?
    public var identity: LibrarySourceObservationIdentity?
    public var discoveryInspection: LibrarySourceDiscoveryInspection

    public init(
        id: UUID,
        sourceID: UUID,
        relativePath: String,
        filename: String,
        byteCount: Int64,
        modificationDate: Date,
        fileResourceIdentifier: Data? = nil,
        volumeIdentifier: Data? = nil,
        discoveredAt: Date = Date(),
        availability: DiscoveredLibraryImageAvailability = .available,
        lastSeenAt: Date? = nil,
        missingSince: Date? = nil,
        identity: LibrarySourceObservationIdentity? = nil,
        discoveryInspection: LibrarySourceDiscoveryInspection = .unavailable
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
        self.availability = availability
        self.lastSeenAt = lastSeenAt ?? discoveredAt
        self.missingSince = missingSince
        self.identity = identity
        self.discoveryInspection = discoveryInspection
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case sourceID
        case relativePath
        case filename
        case byteCount
        case modificationDate
        case fileResourceIdentifier
        case volumeIdentifier
        case discoveredAt
        case availability
        case lastSeenAt
        case missingSince
        case identity
        case discoveryInspection
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try values.decode(UUID.self, forKey: .id),
            sourceID: try values.decode(UUID.self, forKey: .sourceID),
            relativePath: try values.decode(String.self, forKey: .relativePath),
            filename: try values.decode(String.self, forKey: .filename),
            byteCount: try values.decode(Int64.self, forKey: .byteCount),
            modificationDate: try values.decode(Date.self, forKey: .modificationDate),
            fileResourceIdentifier: try values.decodeIfPresent(Data.self, forKey: .fileResourceIdentifier),
            volumeIdentifier: try values.decodeIfPresent(Data.self, forKey: .volumeIdentifier),
            discoveredAt: try values.decode(Date.self, forKey: .discoveredAt),
            availability: try values.decode(DiscoveredLibraryImageAvailability.self, forKey: .availability),
            lastSeenAt: try values.decode(Date.self, forKey: .lastSeenAt),
            missingSince: try values.decodeIfPresent(Date.self, forKey: .missingSince),
            identity: try values.decodeIfPresent(LibrarySourceObservationIdentity.self, forKey: .identity),
            discoveryInspection: try values.decodeIfPresent(
                LibrarySourceDiscoveryInspection.self,
                forKey: .discoveryInspection
            ) ?? .unavailable
        )
    }

    public func validateForPersistence() throws {
        guard !relativePath.isEmpty, relativePath.utf8.count <= 255,
              relativePath.lowercased().hasSuffix(".iso"),
              (try? ManagedRelativePath(relativePath))?.lastComponent == filename,
              filename.utf8.count <= 255,
              byteCount > 0 else {
            throw LibrarySourceContractError.invalid("Discovered image metadata is unsafe or invalid.")
        }
        guard (fileResourceIdentifier?.count ?? 0) <= 4_096,
              (volumeIdentifier?.count ?? 0) <= 4_096 else {
            throw LibrarySourceContractError.invalid("A discovered filesystem identifier exceeds 4 KiB.")
        }
        guard modificationDate.timeIntervalSinceReferenceDate.isFinite,
              discoveredAt.timeIntervalSinceReferenceDate.isFinite,
              lastSeenAt.timeIntervalSinceReferenceDate.isFinite,
              missingSince?.timeIntervalSinceReferenceDate.isFinite ?? true,
              lastSeenAt >= discoveredAt,
              missingSince.map({ $0 >= lastSeenAt }) ?? true,
              (availability == .missing) == (missingSince != nil) else {
            throw LibrarySourceContractError.invalid("Discovered image availability metadata is inconsistent.")
        }
        try identity?.validate(for: self)
        try discoveryInspection.validate(for: self)
    }
}

public struct LibrarySourceScanResult: Codable, Hashable, Sendable {
    public static let maximumImages = 2_048

    public var jobID: UUID
    public var sourceID: UUID
    public var expectedSourceRevision: UInt64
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
        expectedSourceRevision: UInt64 = 1,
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
        self.expectedSourceRevision = expectedSourceRevision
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
              (1...UInt64(Int64.max)).contains(expectedSourceRevision),
              visitedEntryCount >= 0, skippedEntryCount >= 0 else {
            throw LibrarySourceContractError.invalid("The source scan result is invalid or exceeds its bound.")
        }
        guard outcome == .completed || images.isEmpty else {
            throw LibrarySourceContractError.invalid("Only a completed scan may replace discovered image metadata.")
        }
        var paths: Set<String> = []
        let committedSourceRevision = expectedSourceRevision < UInt64(Int64.max)
            ? expectedSourceRevision + 1
            : nil
        for image in images {
            guard image.sourceID == sourceID, paths.insert(image.relativePath.lowercased()).inserted else {
                throw LibrarySourceContractError.invalid("The source scan contains duplicate or mismatched images.")
            }
            try image.validateForPersistence()
            if image.discoveryInspection.state == .inspected {
                guard image.discoveryInspection.sourceRevision == committedSourceRevision else {
                    throw LibrarySourceContractError.invalid(
                        "A discovery inspection must bind the revision committed by its source scan."
                    )
                }
            }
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
    public var expectedRevision: UInt64

    public init(sourceID: UUID, expectedRevision: UInt64 = 1) {
        self.sourceID = sourceID
        self.expectedRevision = expectedRevision
    }
}

public struct LibrarySourceScanCommitRequest: Codable, Hashable, Sendable {
    public var result: LibrarySourceScanResult
    public init(result: LibrarySourceScanResult) { self.result = result }
}

/// Requests disposal of PXEase-managed artifacts derived from one referenced
/// source. The source bookmark and user-owned folder are never addressed by
/// this request; only the helper-owned cache namespace for `sourceID` may be
/// removed.
public struct LibrarySourceDerivedCachePruneRequest: Codable, Hashable, Sendable {
    public var sourceID: UUID
    public var expectedSourceRevision: UInt64

    public init(sourceID: UUID, expectedSourceRevision: UInt64 = 1) {
        self.sourceID = sourceID
        self.expectedSourceRevision = expectedSourceRevision
    }

    public func validate() throws {
        guard (1...UInt64(Int64.max)).contains(expectedSourceRevision) else {
            throw LibrarySourceContractError.invalid("The derived-cache source revision is invalid.")
        }
    }
}

public struct LibrarySourceDerivedCachePruneResult: Codable, Hashable, Sendable {
    public var commandID: UUID
    public var sourceID: UUID
    public var expectedSourceRevision: UInt64
    public var prunedFileCount: Int
    public var prunedByteCount: Int64
    public var cacheWasPresent: Bool

    public init(
        commandID: UUID,
        sourceID: UUID,
        expectedSourceRevision: UInt64,
        prunedFileCount: Int,
        prunedByteCount: Int64,
        cacheWasPresent: Bool
    ) {
        self.commandID = commandID
        self.sourceID = sourceID
        self.expectedSourceRevision = expectedSourceRevision
        self.prunedFileCount = prunedFileCount
        self.prunedByteCount = prunedByteCount
        self.cacheWasPresent = cacheWasPresent
    }

    public func validate(for request: LibrarySourceDerivedCachePruneRequest) throws {
        try request.validate()
        guard sourceID == request.sourceID,
              expectedSourceRevision == request.expectedSourceRevision,
              prunedFileCount >= 0,
              prunedByteCount >= 0 else {
            throw LibrarySourceContractError.invalid("The derived-cache prune result is invalid or mismatched.")
        }
    }
}

public struct LibrarySourceListingRequest: Codable, Hashable, Sendable {
    public var sourceID: UUID?
    public var imageLimit: Int
    public static let maximumImageLimit = 2_048

    public init(sourceID: UUID? = nil, imageLimit: Int = 512) {
        self.sourceID = sourceID
        self.imageLimit = imageLimit
    }

    public func validate() throws {
        guard (1...Self.maximumImageLimit).contains(imageLimit) else {
            throw LibrarySourceContractError.invalid(
                "The requested image limit is invalid or exceeds the transport boundary."
            )
        }
    }
}

public struct LibrarySourceListing: Codable, Hashable, Sendable {
    public var sources: [LibrarySource]
    public var images: [DiscoveredLibraryImage]

    public init(sources: [LibrarySource], images: [DiscoveredLibraryImage]) {
        self.sources = sources
        self.images = images
    }

    public func validate(for request: LibrarySourceListingRequest) throws {
        let sourceIDs = sources.map(\.id)
        guard Set(sourceIDs).count == sourceIDs.count else {
            throw LibrarySourceContractError.invalid(
                "The source listing contains duplicated source metadata entries."
            )
        }
        guard images.count <= request.imageLimit else {
            throw LibrarySourceContractError.invalid(
                "The source listing exceeds the requested image limit."
            )
        }
        if let sourceID = request.sourceID {
            let badSourceFilter = sources.filter { $0.id != sourceID }
            guard badSourceFilter.isEmpty else {
                throw LibrarySourceContractError.invalid(
                    "The source listing contains metadata for a different source than requested."
                )
            }
            let disallowed = images.filter { $0.sourceID != sourceID }
            guard disallowed.isEmpty else {
                throw LibrarySourceContractError.invalid(
                    "The source listing contains images from a different source than requested."
                )
            }
        } else {
            let knownSourceIDs = Set(sources.map(\.id))
            let unreported = images.filter { !knownSourceIDs.contains($0.sourceID) }
            guard unreported.isEmpty else {
                throw LibrarySourceContractError.invalid(
                    "The source listing contains images for sources not described in listing metadata."
                )
            }
        }
    }
}


public enum ImageMetadataBulkMode: String, Codable, CaseIterable, Hashable, Sendable {
    case add
    case remove
    case replace
}

public struct ImageMetadataBulkRequest: Codable, Hashable, Sendable {
    public static let maximumTargets = 512
    public static let maximumMemberships = 4_096

    public var imageIDs: [UUID]
    public var categoryMode: ImageMetadataBulkMode?
    public var categoryIDs: [UUID]?
    public var tagMode: ImageMetadataBulkMode?
    public var tagIDs: [UUID]?

    public init(
        imageIDs: [UUID],
        categoryMode: ImageMetadataBulkMode? = nil,
        categoryIDs: [UUID]? = nil,
        tagMode: ImageMetadataBulkMode? = nil,
        tagIDs: [UUID]? = nil
    ) {
        self.imageIDs = imageIDs
        self.categoryMode = categoryMode
        self.categoryIDs = categoryIDs
        self.tagMode = tagMode
        self.tagIDs = tagIDs
    }

    public func validate() throws {
        guard !imageIDs.isEmpty,
              imageIDs.count <= Self.maximumTargets,
              Set(imageIDs).count == imageIDs.count,
              (categoryMode == nil) == (categoryIDs == nil),
              (tagMode == nil) == (tagIDs == nil),
              categoryMode != nil || tagMode != nil else {
            throw LibrarySourceContractError.invalid("The bulk image metadata request is incomplete or duplicated.")
        }
        for ids in [categoryIDs, tagIDs].compactMap({ $0 }) {
            guard ids.count <= Self.maximumMemberships, Set(ids).count == ids.count else {
                throw LibrarySourceContractError.invalid("Bulk image metadata memberships are duplicated or exceed their bound.")
            }
        }
    }
}

public enum ImageMetadataBulkTargetStatus: String, Codable, Hashable, Sendable {
    case succeeded
    case failed
}

public struct ImageMetadataBulkTargetResult: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID { imageID }
    public var imageID: UUID
    public var status: ImageMetadataBulkTargetStatus
    public var categoryCount: Int
    public var tagCount: Int
    public var message: String?

    public init(
        imageID: UUID,
        status: ImageMetadataBulkTargetStatus,
        categoryCount: Int = 0,
        tagCount: Int = 0,
        message: String? = nil
    ) {
        self.imageID = imageID
        self.status = status
        self.categoryCount = categoryCount
        self.tagCount = tagCount
        self.message = message
    }
}

public struct ImageMetadataBulkResult: Codable, Hashable, Sendable {
    public var commandID: UUID
    public var catalogRevision: UInt64
    public var outcomes: [ImageMetadataBulkTargetResult]

    public init(
        commandID: UUID,
        catalogRevision: UInt64,
        outcomes: [ImageMetadataBulkTargetResult]
    ) {
        self.commandID = commandID
        self.catalogRevision = catalogRevision
        self.outcomes = outcomes
    }

    public func validate(for request: ImageMetadataBulkRequest) throws {
        try request.validate()
        guard outcomes.map(\.imageID) == request.imageIDs,
              outcomes.allSatisfy({
                  $0.categoryCount >= 0 && $0.categoryCount <= ImageMetadataBulkRequest.maximumMemberships
                      && $0.tagCount >= 0 && $0.tagCount <= ImageMetadataBulkRequest.maximumMemberships
                      && ($0.message?.utf8.count ?? 0) <= 1_024
              }) else {
            throw LibrarySourceContractError.invalid("The bulk image metadata result does not match its request.")
        }
    }
}
