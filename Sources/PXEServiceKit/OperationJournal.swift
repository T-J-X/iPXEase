import CryptoKit
import Darwin
import Foundation
import PXECore

public enum LibraryOperationStage: String, Codable, CaseIterable, Hashable, Sendable {
    case requested
    case staged
    case validated
    case catalogCommitted
    case publicationPending
    case published
    case cleanupPending
    case complete
    case failed

    public var isTerminal: Bool { self == .complete || self == .failed }
}

public enum LibraryOperationTerminalDisposition: String, Codable, Hashable, Sendable {
    case cancelled
}

public enum LibraryOperationKind: String, Codable, Hashable, Sendable {
    case importImage
    case prepareReferencedImage
    case reinspectManagedWindowsImage
    case removeImage
}

public enum LibraryOperationTargetRole: String, Codable, Hashable, Sendable {
    case managedISO
    case extractedAssets
}

public enum LibraryOperationTargetType: String, Codable, Hashable, Sendable {
    case regularFile
    case directory
}

public enum LibraryOperationJournalError: Error, LocalizedError, Equatable, Sendable {
    case invalidRecord(String)
    case duplicateOperation(UUID)
    case missingOperation(UUID)
    case invalidTransition(from: LibraryOperationStage, to: LibraryOperationStage)
    case unsafeTarget(String)
    case targetChanged(String)
    case corruptJournal(String)
    case persistenceFailed(String)

    public var errorDescription: String? {
        switch self {
        case let .invalidRecord(message): message
        case let .duplicateOperation(id): "Operation \(id.uuidString) is already journaled."
        case let .missingOperation(id): "Operation \(id.uuidString) is not journaled."
        case let .invalidTransition(from, to):
            "The library operation cannot transition from \(from.rawValue) to \(to.rawValue)."
        case let .unsafeTarget(message): message
        case let .targetChanged(message): message
        case let .corruptJournal(message): message
        case let .persistenceFailed(message): message
        }
    }
}

public struct LibraryOperationTargetIdentity: Codable, Hashable, Sendable {
    public var deviceIdentifier: UInt64
    public var inode: UInt64
    public var type: LibraryOperationTargetType
    public var byteCount: Int64
    public var sha256: String

    public init(
        deviceIdentifier: UInt64,
        inode: UInt64,
        type: LibraryOperationTargetType,
        byteCount: Int64,
        sha256: String
    ) {
        self.deviceIdentifier = deviceIdentifier
        self.inode = inode
        self.type = type
        self.byteCount = byteCount
        self.sha256 = sha256
    }

    fileprivate static func capture(at url: URL) throws -> Self {
        let candidate = try validatedLocalURL(url)
        var before = stat()
        guard lstat(candidate.path, &before) == 0 else {
            throw LibraryOperationJournalError.unsafeTarget(
                "The journal target cannot be inspected: \(candidate.path)."
            )
        }
        let format = before.st_mode & S_IFMT
        let targetType: LibraryOperationTargetType
        let digest: String
        let byteCount: Int64
        switch format {
        case S_IFREG:
            targetType = .regularFile
            byteCount = Int64(before.st_size)
            digest = try fileDigest(at: candidate)
        case S_IFDIR:
            targetType = .directory
            let manifest = try directoryManifest(at: candidate)
            byteCount = manifest.byteCount
            digest = manifest.digest
        default:
            throw LibraryOperationJournalError.unsafeTarget(
                "The journal target must be a regular file or directory: \(candidate.path)."
            )
        }

        var after = stat()
        guard lstat(candidate.path, &after) == 0,
              before.st_dev == after.st_dev,
              before.st_ino == after.st_ino,
              before.st_mode == after.st_mode,
              before.st_size == after.st_size else {
            throw LibraryOperationJournalError.targetChanged(
                "The journal target changed while its identity was captured: \(candidate.path)."
            )
        }
        return Self(
            deviceIdentifier: UInt64(before.st_dev),
            inode: UInt64(before.st_ino),
            type: targetType,
            byteCount: byteCount,
            sha256: digest
        )
    }

    /// Captures the stable filesystem identity of a regular file whose bytes
    /// were hashed by the caller while they were written. This avoids reading a
    /// multi-gigabyte ISO again only to bind the journal target to the digest
    /// that the copy pipeline has already established.
    fileprivate static func captureRegularFileMetadata(
        at url: URL,
        byteCount: Int64,
        sha256: String
    ) throws -> Self {
        let candidate = try validatedLocalURL(url)
        guard byteCount > 0,
              sha256.utf8.count == 64,
              sha256.utf8.allSatisfy({ byte in
                  (byte >= 48 && byte <= 57) || (byte >= 97 && byte <= 102)
              }) else {
            throw LibraryOperationJournalError.invalidRecord(
                "A pre-hashed regular-file target requires a positive size and lowercase SHA-256."
            )
        }
        var before = stat()
        guard lstat(candidate.path, &before) == 0,
              before.st_mode & S_IFMT == S_IFREG,
              Int64(before.st_size) == byteCount else {
            throw LibraryOperationJournalError.unsafeTarget(
                "The pre-hashed journal target is not the expected regular file: \(candidate.path)."
            )
        }
        var after = stat()
        guard lstat(candidate.path, &after) == 0,
              before.st_dev == after.st_dev,
              before.st_ino == after.st_ino,
              before.st_mode == after.st_mode,
              before.st_size == after.st_size else {
            throw LibraryOperationJournalError.targetChanged(
                "The pre-hashed journal target changed while its filesystem identity was captured: \(candidate.path)."
            )
        }
        return Self(
            deviceIdentifier: UInt64(before.st_dev),
            inode: UInt64(before.st_ino),
            type: .regularFile,
            byteCount: byteCount,
            sha256: sha256
        )
    }

    private static func validatedLocalURL(_ url: URL) throws -> URL {
        let candidate = url.standardizedFileURL
        guard candidate.isFileURL, candidate.path.hasPrefix("/") else {
            throw LibraryOperationJournalError.unsafeTarget("A journal target must use an absolute local path.")
        }
        return candidate
    }

    private static func fileDigest(at url: URL) throws -> String {
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: url)
        } catch {
            throw LibraryOperationJournalError.unsafeTarget(
                "The journal target cannot be opened for hashing: \(url.path)."
            )
        }
        defer { try? handle.close() }
        var hasher = SHA256()
        do {
            while let data = try handle.read(upToCount: 4 * 1_024 * 1_024), !data.isEmpty {
                hasher.update(data: data)
            }
        } catch {
            throw LibraryOperationJournalError.targetChanged(
                "The journal target could not be hashed consistently: \(url.path)."
            )
        }
        return hexadecimal(hasher.finalize())
    }

    private static func directoryManifest(at root: URL) throws -> (byteCount: Int64, digest: String) {
        var entries: [DirectoryManifestEntry] = []
        var totalBytes: Int64 = 0
        try appendDirectoryEntries(root: root, directory: root, entries: &entries, totalBytes: &totalBytes)
        let data: Data
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            data = try encoder.encode(entries)
        } catch {
            throw LibraryOperationJournalError.unsafeTarget("The directory target manifest could not be encoded.")
        }
        return (totalBytes, hexadecimal(SHA256.hash(data: data)))
    }

    private static func appendDirectoryEntries(
        root: URL,
        directory: URL,
        entries: inout [DirectoryManifestEntry],
        totalBytes: inout Int64
    ) throws {
        let children: [URL]
        do {
            children = try FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil,
                options: []
            ).sorted { $0.lastPathComponent < $1.lastPathComponent }
        } catch {
            throw LibraryOperationJournalError.unsafeTarget(
                "The directory target cannot be enumerated: \(directory.path)."
            )
        }
        let rootPrefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        for child in children {
            let candidate = child.standardizedFileURL
            guard candidate.path.hasPrefix(rootPrefix) else {
                throw LibraryOperationJournalError.unsafeTarget("A directory target entry escaped its root.")
            }
            let relativePath = String(candidate.path.dropFirst(rootPrefix.count))
            var info = stat()
            guard lstat(candidate.path, &info) == 0 else {
                throw LibraryOperationJournalError.targetChanged(
                    "A directory target entry disappeared during inspection: \(relativePath)."
                )
            }
            switch info.st_mode & S_IFMT {
            case S_IFDIR:
                entries.append(DirectoryManifestEntry(path: relativePath, type: .directory, byteCount: 0, sha256: nil))
                try appendDirectoryEntries(
                    root: root,
                    directory: candidate,
                    entries: &entries,
                    totalBytes: &totalBytes
                )
            case S_IFREG:
                let size = Int64(info.st_size)
                let (newTotal, overflow) = totalBytes.addingReportingOverflow(size)
                guard !overflow else {
                    throw LibraryOperationJournalError.unsafeTarget("The directory target exceeds the supported size.")
                }
                totalBytes = newTotal
                entries.append(DirectoryManifestEntry(
                    path: relativePath,
                    type: .regularFile,
                    byteCount: size,
                    sha256: try fileDigest(at: candidate)
                ))
            default:
                throw LibraryOperationJournalError.unsafeTarget(
                    "The directory target contains a link or unsupported entry: \(relativePath)."
                )
            }
        }
    }

    private static func hexadecimal<D: Sequence>(_ digest: D) -> String where D.Element == UInt8 {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    private struct DirectoryManifestEntry: Codable {
        var path: String
        var type: LibraryOperationTargetType
        var byteCount: Int64
        var sha256: String?
    }
}

public struct LibraryOperationTarget: Codable, Hashable, Sendable {
    public var role: LibraryOperationTargetRole
    public var originalPath: String
    public var stagedPath: String
    public var identity: LibraryOperationTargetIdentity
    public var imageLocationID: UUID?

    public init(
        role: LibraryOperationTargetRole,
        originalPath: String,
        stagedPath: String,
        identity: LibraryOperationTargetIdentity,
        imageLocationID: UUID? = nil
    ) {
        self.role = role
        self.originalPath = originalPath
        self.stagedPath = stagedPath
        self.identity = identity
        self.imageLocationID = imageLocationID
    }

    public static func capture(
        role: LibraryOperationTargetRole,
        originalURL: URL,
        stagedURL: URL,
        imageLocationID: UUID? = nil
    ) throws -> Self {
        let original = originalURL.standardizedFileURL
        let staged = stagedURL.standardizedFileURL
        guard original.isFileURL, staged.isFileURL,
              original.path.hasPrefix("/"), staged.path.hasPrefix("/") else {
            throw LibraryOperationJournalError.unsafeTarget(
                "Operation targets must use absolute local paths."
            )
        }
        return Self(
            role: role,
            originalPath: original.path,
            stagedPath: staged.path,
            identity: try LibraryOperationTargetIdentity.capture(at: original),
            imageLocationID: imageLocationID
        )
    }

    static func capturePrehashedRegularFile(
        role: LibraryOperationTargetRole,
        originalURL: URL,
        stagedURL: URL,
        byteCount: Int64,
        sha256: String,
        imageLocationID: UUID? = nil
    ) throws -> Self {
        let original = originalURL.standardizedFileURL
        let staged = stagedURL.standardizedFileURL
        guard original.isFileURL, staged.isFileURL,
              original.path.hasPrefix("/"), staged.path.hasPrefix("/") else {
            throw LibraryOperationJournalError.unsafeTarget(
                "Operation targets must use absolute local paths."
            )
        }
        return Self(
            role: role,
            originalPath: original.path,
            stagedPath: staged.path,
            identity: try LibraryOperationTargetIdentity.captureRegularFileMetadata(
                at: original,
                byteCount: byteCount,
                sha256: sha256
            ),
            imageLocationID: imageLocationID
        )
    }

    public func verifyCurrentTarget(at url: URL) throws {
        let candidate = url.standardizedFileURL
        guard candidate.path == originalPath || candidate.path == stagedPath else {
            throw LibraryOperationJournalError.unsafeTarget(
                "A retry attempted to use a path that is not recorded in the operation journal."
            )
        }
        let current = try LibraryOperationTargetIdentity.capture(at: candidate)
        guard current == identity else {
            throw LibraryOperationJournalError.targetChanged(
                "The operation target no longer matches its recorded inode and digest: \(candidate.path)."
            )
        }
    }

    /// Verifies the inode/type/size portion of a pre-hashed target after an
    /// atomic rename. A later readiness assessment independently re-hashes any
    /// ISO that can become bootable.
    func verifyCurrentTargetMetadata(at url: URL) throws {
        let candidate = url.standardizedFileURL
        guard candidate.path == originalPath || candidate.path == stagedPath else {
            throw LibraryOperationJournalError.unsafeTarget(
                "A retry attempted to use a path that is not recorded in the operation journal."
            )
        }
        guard identity.type == .regularFile else {
            throw LibraryOperationJournalError.invalidRecord(
                "Metadata-only target verification is valid only for a pre-hashed regular file."
            )
        }
        let current = try LibraryOperationTargetIdentity.captureRegularFileMetadata(
            at: candidate,
            byteCount: identity.byteCount,
            sha256: identity.sha256
        )
        guard current == identity else {
            throw LibraryOperationJournalError.targetChanged(
                "The operation target no longer matches its recorded inode and size: \(candidate.path)."
            )
        }
    }
}

public struct LibraryOperationFailure: Codable, Hashable, Sendable {
    public var message: String
    public var occurredAt: Date
    public var isRetriable: Bool

    public init(message: String, occurredAt: Date = Date(), isRetriable: Bool) {
        self.message = message
        self.occurredAt = occurredAt
        self.isRetriable = isRetriable
    }
}

public struct LibraryOperationPublicationReceipt: Codable, Hashable, Sendable {
    public var generationID: UUID
    public var previousGenerationID: UUID?
    /// Exact catalog revision rendered into this immutable generation when the
    /// publisher reports it. Optional preserves decoding of existing journals.
    public var catalogRevision: UInt64?
    /// True only when the publisher has durably proved that both retained
    /// generations serve immutable generation-local payloads rather than live
    /// files beneath Library/Images or Library/Assets.
    public var payloadsAreSelfContained: Bool

    public init(
        generationID: UUID,
        previousGenerationID: UUID? = nil,
        catalogRevision: UInt64? = nil,
        payloadsAreSelfContained: Bool = false
    ) {
        self.generationID = generationID
        self.previousGenerationID = previousGenerationID
        self.catalogRevision = catalogRevision
        self.payloadsAreSelfContained = payloadsAreSelfContained
    }
}

public struct LibraryOperationStageEvent: Codable, Hashable, Sendable {
    public var stage: LibraryOperationStage
    public var occurredAt: Date
    public var message: String?

    public init(stage: LibraryOperationStage, occurredAt: Date, message: String? = nil) {
        self.stage = stage
        self.occurredAt = occurredAt
        self.message = message
    }
}

/// The existing source is evidence only, never a rollback/deletion target.
/// Result fingerprints distinguish an in-place preparation commit from the
/// image record that already existed before the operation began.
public struct ManagedWindowsReinspectionJournalBinding: Codable, Hashable, Sendable {
    public var source: LibraryOperationTarget
    public var requestedCatalogRevision: UInt64
    public var inspectionSHA256: String?
    public var assetIntegritySHA256: String?
    /// Nil preserves the original preparation wire format. A metadata refresh
    /// owns no cleanup paths; existing boot files are evidence only.
    public var metadataRefresh: Bool?
    public var originalInspectionSHA256: String?
    public var originalAssetIntegritySHA256: String?
    public var preservedAssets: LibraryOperationTarget?

    public init(
        source: LibraryOperationTarget, requestedCatalogRevision: UInt64,
        metadataRefresh: Bool? = nil, originalInspectionSHA256: String? = nil,
        originalAssetIntegritySHA256: String? = nil, preservedAssets: LibraryOperationTarget? = nil
    ) {
        self.source = source
        self.requestedCatalogRevision = requestedCatalogRevision
        self.inspectionSHA256 = nil
        self.assetIntegritySHA256 = nil
        self.metadataRefresh = metadataRefresh
        self.originalInspectionSHA256 = originalInspectionSHA256
        self.originalAssetIntegritySHA256 = originalAssetIntegritySHA256
        self.preservedAssets = preservedAssets
    }
}

public struct LibraryOperationRecord: Codable, Hashable, Sendable, Identifiable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var id: UUID
    public var kind: LibraryOperationKind
    public var imageID: UUID
    public var sourceFilename: String?
    /// Binds an adoption-style preparation to the exact user-owned location
    /// that authorized it. This location is metadata only and is never a
    /// destructive filesystem target.
    public var referencedLocationID: UUID?
    /// Stable digest of the validated preparation request. It prevents a
    /// daemon restart from replaying one command identifier for different
    /// source/observation authority.
    public var requestFingerprintSHA256: String?
    /// Bookmark-free public request and exact committed response form a
    /// restart-safe replay receipt for preparation commands.
    public var referencedImagePreparationRequest: PXECore.ReferencedImagePreparationRequest?
    public var referencedImagePreparationResult: PXECore.ReferencedImagePreparationResult?
    public var managedWindowsReinspection: ManagedWindowsReinspectionJournalBinding?
    public var stage: LibraryOperationStage
    public var requestedAt: Date
    public var updatedAt: Date
    public var history: [LibraryOperationStageEvent]
    public var targets: [LibraryOperationTarget]
    public var workingPaths: [String]
    public var publicationRequired: Bool
    public var catalogRecordRemovalRequested: Bool
    public var expectedCatalogRevision: UInt64?
    public var catalogRevision: UInt64?
    public var publicationReceipt: LibraryOperationPublicationReceipt?
    public var reservedCapacityBytes: Int64
    public var lastFailure: LibraryOperationFailure?
    /// An additive terminal marker keeps the durable stage backward-decodable:
    /// older binaries see a safe pre-commit failure, while newer binaries can
    /// distinguish user cancellation from an operational failure.
    public var terminalDisposition: LibraryOperationTerminalDisposition?

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        id: UUID,
        kind: LibraryOperationKind,
        imageID: UUID,
        sourceFilename: String? = nil,
        referencedLocationID: UUID? = nil,
        requestFingerprintSHA256: String? = nil,
        referencedImagePreparationRequest: PXECore.ReferencedImagePreparationRequest? = nil,
        referencedImagePreparationResult: PXECore.ReferencedImagePreparationResult? = nil,
        managedWindowsReinspection: ManagedWindowsReinspectionJournalBinding? = nil,
        targets: [LibraryOperationTarget] = [],
        workingPaths: [String] = [],
        publicationRequired: Bool = false,
        catalogRecordRemovalRequested: Bool = false,
        expectedCatalogRevision: UInt64? = nil,
        catalogRevision: UInt64? = nil,
        publicationReceipt: LibraryOperationPublicationReceipt? = nil,
        reservedCapacityBytes: Int64 = 0,
        requestedAt: Date = Date()
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.kind = kind
        self.imageID = imageID
        self.sourceFilename = sourceFilename
        self.referencedLocationID = referencedLocationID
        self.requestFingerprintSHA256 = requestFingerprintSHA256
        self.referencedImagePreparationRequest = referencedImagePreparationRequest
        self.referencedImagePreparationResult = referencedImagePreparationResult
        self.managedWindowsReinspection = managedWindowsReinspection
        self.stage = .requested
        self.requestedAt = requestedAt
        self.updatedAt = requestedAt
        self.history = [LibraryOperationStageEvent(stage: .requested, occurredAt: requestedAt)]
        self.targets = targets
        self.workingPaths = workingPaths
        self.publicationRequired = publicationRequired
        self.catalogRecordRemovalRequested = catalogRecordRemovalRequested
        self.expectedCatalogRevision = expectedCatalogRevision
        self.catalogRevision = catalogRevision
        self.publicationReceipt = publicationReceipt
        self.reservedCapacityBytes = max(0, reservedCapacityBytes)
        self.lastFailure = nil
        self.terminalDisposition = nil
    }

    public var isPostCommit: Bool {
        catalogRevision != nil
    }

    static func preparationRequestFingerprint(
        _ request: PXECore.ReferencedImagePreparationRequest
    ) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let encoded = try encoder.encode(request)
        return SHA256.hash(data: encoded).map { String(format: "%02x", $0) }.joined()
    }
}

public actor LibraryOperationJournal {
    public let journalURL: URL
    private let ownerUserID: uid_t
    private var recordsByID: [UUID: LibraryOperationRecord]

    public init(journalURL: URL) throws {
        let canonical = journalURL.standardizedFileURL
        guard canonical.isFileURL, canonical.path.hasPrefix("/"), !canonical.lastPathComponent.isEmpty else {
            throw LibraryOperationJournalError.invalidRecord(
                "The operation journal requires an absolute local file path."
            )
        }
        let owner = geteuid()
        self.journalURL = canonical
        self.ownerUserID = owner
        self.recordsByID = try LibraryOperationJournalPersistence.load(from: canonical, ownerUserID: owner)
        try Self.validateRecords(recordsByID)
    }

    public func record(_ operationID: UUID) -> LibraryOperationRecord? {
        recordsByID[operationID]
    }

    public func records(includeTerminal: Bool = true) -> [LibraryOperationRecord] {
        recordsByID.values
            .filter { includeTerminal || !$0.stage.isTerminal }
            .sorted { lhs, rhs in
                lhs.requestedAt == rhs.requestedAt
                    ? lhs.id.uuidString < rhs.id.uuidString
                    : lhs.requestedAt < rhs.requestedAt
            }
    }

    public func begin(_ record: LibraryOperationRecord) throws {
        try Self.validate(record)
        guard recordsByID[record.id] == nil else {
            throw LibraryOperationJournalError.duplicateOperation(record.id)
        }
        compactTerminalRecordsIfNeeded()
        guard recordsByID.count < 4_096 else {
            throw LibraryOperationJournalError.invalidRecord(
                "The operation journal reached its bounded record limit."
            )
        }
        recordsByID[record.id] = record
        try persistResolvingOutcome()
    }

    @discardableResult
    public func setPreparedTargets(
        _ operationID: UUID,
        targets: [LibraryOperationTarget],
        reservedCapacityBytes: Int64? = nil,
        expectedCatalogRevision: UInt64? = nil,
        at date: Date = Date()
    ) throws -> LibraryOperationRecord {
        guard var record = recordsByID[operationID] else {
            throw LibraryOperationJournalError.missingOperation(operationID)
        }
        guard record.stage == .requested || record.stage == .staged else {
            throw LibraryOperationJournalError.invalidRecord(
                "Exact targets can only be prepared before staging begins."
            )
        }
        record.targets = targets
        if let reservedCapacityBytes { record.reservedCapacityBytes = max(0, reservedCapacityBytes) }
        if let expectedCatalogRevision { record.expectedCatalogRevision = expectedCatalogRevision }
        record.updatedAt = max(date, record.updatedAt)
        recordsByID[operationID] = record
        try persistResolvingOutcome()
        return record
    }

    @discardableResult
    public func updateCapacityReservation(
        _ operationID: UUID,
        reservedCapacityBytes: Int64,
        at date: Date = Date()
    ) throws -> LibraryOperationRecord {
        guard var record = recordsByID[operationID] else {
            throw LibraryOperationJournalError.missingOperation(operationID)
        }
        guard record.kind == .importImage || record.kind == .prepareReferencedImage
                || record.kind == .reinspectManagedWindowsImage,
              record.stage == .requested || record.stage == .staged || record.stage == .validated,
              reservedCapacityBytes >= 0 else {
            throw LibraryOperationJournalError.invalidRecord(
                "Managed-media capacity can only be updated before the catalog commit."
            )
        }
        record.reservedCapacityBytes = reservedCapacityBytes
        record.updatedAt = max(date, record.updatedAt)
        recordsByID[operationID] = record
        try persistResolvingOutcome()
        return record
    }

    @discardableResult
    func recordManagedWindowsReinspectionEvidence(
        _ operationID: UUID,
        inspectionSHA256: String,
        assetIntegritySHA256: String,
        at date: Date = Date()
    ) throws -> LibraryOperationRecord {
        guard var record = recordsByID[operationID],
              record.kind == .reinspectManagedWindowsImage,
              record.stage == .staged,
              var binding = record.managedWindowsReinspection,
              binding.inspectionSHA256 == nil, binding.assetIntegritySHA256 == nil else {
            throw LibraryOperationJournalError.invalidRecord(
                "Reinspection evidence can only be bound once before its catalog commit."
            )
        }
        binding.inspectionSHA256 = inspectionSHA256
        binding.assetIntegritySHA256 = assetIntegritySHA256
        record.managedWindowsReinspection = binding
        record.updatedAt = max(date, record.updatedAt)
        try Self.validate(record)
        recordsByID[operationID] = record
        try persistResolvingOutcome()
        return record
    }

    /// Advances the expected catalog revision after a bounded pre-commit
    /// rebase. Targets are already sealed by this point, so changing the
    /// revision must not reopen or replace them.
    @discardableResult
    public func updateExpectedCatalogRevision(
        _ operationID: UUID,
        expectedCatalogRevision: UInt64,
        at date: Date = Date()
    ) throws -> LibraryOperationRecord {
        guard var record = recordsByID[operationID] else {
            throw LibraryOperationJournalError.missingOperation(operationID)
        }
        guard record.stage == .validated else {
            throw LibraryOperationJournalError.invalidRecord(
                "The expected catalog revision can only be rebased before catalog commit."
            )
        }
        record.expectedCatalogRevision = expectedCatalogRevision
        record.updatedAt = max(date, record.updatedAt)
        recordsByID[operationID] = record
        try persistResolvingOutcome()
        return record
    }

    @discardableResult
    public func transition(
        _ operationID: UUID,
        to nextStage: LibraryOperationStage,
        at date: Date = Date(),
        targets: [LibraryOperationTarget]? = nil,
        catalogRevision: UInt64? = nil,
        referencedImagePreparationResult: PXECore.ReferencedImagePreparationResult? = nil,
        publicationReceipt: LibraryOperationPublicationReceipt? = nil,
        message: String? = nil
    ) throws -> LibraryOperationRecord {
        guard var record = recordsByID[operationID] else {
            throw LibraryOperationJournalError.missingOperation(operationID)
        }
        guard Self.canTransition(from: record.stage, to: nextStage),
              !(nextStage == .failed && record.isPostCommit) else {
            throw LibraryOperationJournalError.invalidTransition(from: record.stage, to: nextStage)
        }
        if nextStage == .catalogCommitted, catalogRevision == nil, record.catalogRevision == nil {
            throw LibraryOperationJournalError.invalidRecord(
                "A catalog-committed stage requires the durable catalog revision."
            )
        }
        if let targets { record.targets = targets }
        if let catalogRevision { record.catalogRevision = catalogRevision }
        if let referencedImagePreparationResult {
            record.referencedImagePreparationResult = referencedImagePreparationResult
        }
        if let publicationReceipt { record.publicationReceipt = publicationReceipt }
        record.stage = nextStage
        record.updatedAt = max(date, record.updatedAt)
        record.history.append(LibraryOperationStageEvent(
            stage: nextStage,
            occurredAt: record.updatedAt,
            message: message
        ))
        if nextStage != .failed {
            record.lastFailure = nil
            record.terminalDisposition = nil
        }
        recordsByID[operationID] = record
        try persistResolvingOutcome()
        return record
    }

    @discardableResult
    public func recordPublication(
        _ operationID: UUID,
        receipt: LibraryOperationPublicationReceipt,
        at date: Date = Date()
    ) throws -> LibraryOperationRecord {
        try transition(
            operationID,
            to: .published,
            at: date,
            publicationReceipt: receipt,
            message: "Boot generation \(receipt.generationID.uuidString) was activated."
        )
    }

    @discardableResult
    public func recordFailure(
        _ operationID: UUID,
        message: String,
        at date: Date = Date()
    ) throws -> LibraryOperationRecord {
        guard var record = recordsByID[operationID] else {
            throw LibraryOperationJournalError.missingOperation(operationID)
        }
        guard !record.stage.isTerminal else {
            throw LibraryOperationJournalError.invalidTransition(from: record.stage, to: .failed)
        }
        let postCommit = record.isPostCommit
        if postCommit, record.stage == .catalogCommitted {
            record.stage = .publicationPending
            record.history.append(LibraryOperationStageEvent(
                stage: .publicationPending,
                occurredAt: max(date, record.updatedAt),
                message: "Catalog commit is durable; publication will be retried."
            ))
        } else if !postCommit {
            guard Self.canTransition(from: record.stage, to: .failed) else {
                throw LibraryOperationJournalError.invalidTransition(from: record.stage, to: .failed)
            }
            record.stage = .failed
            record.history.append(LibraryOperationStageEvent(
                stage: .failed,
                occurredAt: max(date, record.updatedAt),
                message: message
            ))
        }
        record.updatedAt = max(date, record.updatedAt)
        record.lastFailure = LibraryOperationFailure(
            message: String(message.prefix(4_096)),
            occurredAt: record.updatedAt,
            isRetriable: postCommit
        )
        record.terminalDisposition = nil
        recordsByID[operationID] = record
        try persistResolvingOutcome()
        return record
    }

    @discardableResult
    public func recordCancellation(
        _ operationID: UUID,
        message: String = "The operation was cancelled before commit.",
        at date: Date = Date()
    ) throws -> LibraryOperationRecord {
        guard var record = recordsByID[operationID] else {
            throw LibraryOperationJournalError.missingOperation(operationID)
        }
        guard !record.stage.isTerminal,
              !record.isPostCommit,
              Self.canTransition(from: record.stage, to: .failed) else {
            throw LibraryOperationJournalError.invalidTransition(from: record.stage, to: .failed)
        }
        record.stage = .failed
        record.updatedAt = max(date, record.updatedAt)
        record.history.append(LibraryOperationStageEvent(
            stage: .failed,
            occurredAt: record.updatedAt,
            message: message
        ))
        record.lastFailure = LibraryOperationFailure(
            message: String(message.prefix(4_096)),
            occurredAt: record.updatedAt,
            isRetriable: false
        )
        record.terminalDisposition = .cancelled
        recordsByID[operationID] = record
        try persistResolvingOutcome()
        return record
    }

    @discardableResult
    public func noteRetry(
        _ operationID: UUID,
        message: String,
        at date: Date = Date()
    ) throws -> LibraryOperationRecord {
        guard var record = recordsByID[operationID] else {
            throw LibraryOperationJournalError.missingOperation(operationID)
        }
        guard !record.stage.isTerminal else {
            throw LibraryOperationJournalError.invalidTransition(from: record.stage, to: record.stage)
        }
        record.updatedAt = max(date, record.updatedAt)
        record.lastFailure = LibraryOperationFailure(
            message: String(message.prefix(4_096)),
            occurredAt: record.updatedAt,
            isRetriable: true
        )
        recordsByID[operationID] = record
        try persistResolvingOutcome()
        return record
    }

    public func compactTerminalRecords(keepingMostRecent limit: Int = 1_024) throws {
        let boundedLimit = max(0, min(limit, 2_048))
        let terminal = recordsByID.values
            .filter { $0.stage.isTerminal }
            .sorted { lhs, rhs in
                lhs.updatedAt == rhs.updatedAt
                    ? lhs.id.uuidString > rhs.id.uuidString
                    : lhs.updatedAt > rhs.updatedAt
            }
        for record in terminal.dropFirst(boundedLimit) {
            recordsByID.removeValue(forKey: record.id)
        }
        try persistResolvingOutcome()
    }

    private func compactTerminalRecordsIfNeeded() {
        guard recordsByID.count >= 3_072 else { return }
        let terminal = recordsByID.values
            .filter { $0.stage.isTerminal }
            .sorted { lhs, rhs in
                lhs.updatedAt == rhs.updatedAt
                    ? lhs.id.uuidString > rhs.id.uuidString
                    : lhs.updatedAt > rhs.updatedAt
            }
        for record in terminal.dropFirst(1_024) {
            recordsByID.removeValue(forKey: record.id)
        }
    }

    private func persist() throws {
        try Self.validateRecords(recordsByID)
        try LibraryOperationJournalPersistence.persist(
            recordsByID,
            to: journalURL,
            ownerUserID: ownerUserID
        )
    }

    /// Atomic replacement can fail after `rename(2)` has changed the visible
    /// inode but before directory durability is confirmed. Never restore only
    /// the actor's old cache in that outcome-unknown window: reload the exact
    /// on-disk state, then fail-stop so callers reconcile before another effect.
    private func persistResolvingOutcome() throws {
        do {
            try persist()
        } catch {
            let originalMessage = error.localizedDescription
            do {
                let reloaded = try LibraryOperationJournalPersistence.load(
                    from: journalURL,
                    ownerUserID: ownerUserID
                )
                try Self.validateRecords(reloaded)
                recordsByID = reloaded
                throw LibraryOperationJournalError.persistenceFailed(
                    "Operation-journal durability was not confirmed; the visible state was reloaded and mutations are fail-stopped: \(originalMessage)"
                )
            } catch let reloadError as LibraryOperationJournalError {
                if case .persistenceFailed = reloadError { throw reloadError }
                throw LibraryOperationJournalError.persistenceFailed(
                    "Operation-journal durability is unknown and reload failed; mutations are fail-stopped: \(originalMessage) Reload: \(reloadError.localizedDescription)"
                )
            } catch {
                throw LibraryOperationJournalError.persistenceFailed(
                    "Operation-journal durability is unknown and reload failed; mutations are fail-stopped: \(originalMessage) Reload: \(error.localizedDescription)"
                )
            }
        }
    }

    private static func validateRecords(_ records: [UUID: LibraryOperationRecord]) throws {
        for (id, record) in records {
            guard id == record.id else {
                throw LibraryOperationJournalError.corruptJournal(
                    "An operation journal key does not match its record identifier."
                )
            }
            try validate(record)
        }
    }

    private static func validate(_ record: LibraryOperationRecord) throws {
        guard record.schemaVersion == LibraryOperationRecord.currentSchemaVersion,
              record.reservedCapacityBytes >= 0,
              record.history.first?.stage == .requested,
              record.history.last?.stage == record.stage,
              record.updatedAt >= record.requestedAt,
              record.history.allSatisfy({ $0.occurredAt >= record.requestedAt }) else {
            throw LibraryOperationJournalError.invalidRecord(
                "A library operation record has invalid schema, time, capacity, or stage history."
            )
        }
        for (current, next) in zip(record.history, record.history.dropFirst()) {
            guard canTransition(from: current.stage, to: next.stage),
                  next.occurredAt >= current.occurredAt else {
                throw LibraryOperationJournalError.invalidRecord(
                    "A library operation record contains an invalid historical transition."
                )
            }
        }
        let crossedCatalogCommit = record.history.contains { $0.stage == .catalogCommitted }
        if crossedCatalogCommit, record.catalogRevision == nil {
            throw LibraryOperationJournalError.invalidRecord(
                "A post-commit operation record is missing its catalog revision."
            )
        }
        let crossedPublication = record.history.contains { $0.stage == .published }
        if crossedPublication, record.publicationRequired,
           record.publicationReceipt == nil {
            throw LibraryOperationJournalError.invalidRecord(
                "A published operation is missing its generation receipt."
            )
        }
        if record.terminalDisposition == .cancelled,
           (record.stage != .failed || record.isPostCommit || record.lastFailure?.isRetriable != false) {
            throw LibraryOperationJournalError.invalidRecord(
                "A cancelled operation must be a non-retriable pre-commit terminal record."
            )
        }
        if crossedPublication, record.publicationRequired,
           record.kind == .removeImage, !record.targets.isEmpty,
           record.publicationReceipt?.payloadsAreSelfContained != true {
            throw LibraryOperationJournalError.invalidRecord(
                "A published destructive operation is missing self-contained retained-payload proof."
            )
        }
        switch record.kind {
        case .prepareReferencedImage:
            guard record.managedWindowsReinspection == nil,
                  record.referencedLocationID != nil,
                  let request = record.referencedImagePreparationRequest,
                  (try? request.validate()) != nil,
                  request.imageID == record.imageID,
                  request.referencedLocationID == record.referencedLocationID,
                  let fingerprint = record.requestFingerprintSHA256,
                  fingerprint.utf8.count == 64,
                  fingerprint.utf8.allSatisfy({ byte in
                      (byte >= 48 && byte <= 57) || (byte >= 97 && byte <= 102)
                  }),
                  (try? LibraryOperationRecord.preparationRequestFingerprint(request)) == fingerprint,
                  !record.catalogRecordRemovalRequested else {
                throw LibraryOperationJournalError.invalidRecord(
                    "A referenced-image preparation is missing its exact request binding."
                )
            }
            if !record.targets.isEmpty
                || record.history.contains(where: { $0.stage == .staged }) {
                let managedTargets = record.targets.filter { $0.role == .managedISO }
                guard managedTargets.count == 1,
                      managedTargets[0].imageLocationID != nil else {
                    throw LibraryOperationJournalError.invalidRecord(
                        "A staged referenced-image preparation requires one exact managed location target."
                    )
                }
            }
            if let result = record.referencedImagePreparationResult {
                guard let managedTarget = record.targets.first(where: { $0.role == .managedISO }),
                      (try? result.validate(commandID: record.id, for: request)) != nil,
                      record.catalogRevision == result.catalogRevision,
                      result.managedLocationID == managedTarget.imageLocationID,
                      result.storedFilename
                          == URL(fileURLWithPath: managedTarget.stagedPath).lastPathComponent,
                      result.contentSHA256 == managedTarget.identity.sha256,
                      result.verifiedByteCount == managedTarget.identity.byteCount else {
                    throw LibraryOperationJournalError.invalidRecord(
                        "A referenced-image preparation has an invalid or target-mismatched durable result receipt."
                    )
                }
            }
            if crossedCatalogCommit,
               record.referencedImagePreparationResult == nil {
                throw LibraryOperationJournalError.invalidRecord(
                    "A committed referenced-image preparation is missing its durable result receipt."
                )
            }
        case .reinspectManagedWindowsImage:
            guard let binding = record.managedWindowsReinspection,
                  binding.requestedCatalogRevision > 0,
                  binding.requestedCatalogRevision < UInt64.max,
                  record.expectedCatalogRevision == binding.requestedCatalogRevision + 1,
                  binding.source.role == .managedISO,
                  binding.source.identity.type == .regularFile,
                  binding.source.identity.byteCount > 0,
                  Self.isDigest(binding.source.identity.sha256),
                  binding.source.originalPath.hasPrefix("/"),
                  binding.source.originalPath == binding.source.stagedPath,
                  URL(fileURLWithPath: binding.source.originalPath).lastPathComponent == record.imageID.uuidString + ".iso",
                  binding.source.imageLocationID == nil,
                  record.referencedLocationID == nil,
                  record.requestFingerprintSHA256 == nil,
                  record.referencedImagePreparationRequest == nil,
                  record.referencedImagePreparationResult == nil,
                  !record.catalogRecordRemovalRequested,
                  !record.publicationRequired,
                  record.targets.count <= 1,
                  record.targets.allSatisfy({ $0.role == .extractedAssets && $0.identity.type == .directory }),
                  binding.inspectionSHA256.map(Self.isDigest) ?? true,
                  binding.assetIntegritySHA256.map(Self.isDigest) ?? true else {
                throw LibraryOperationJournalError.invalidRecord(
                    "A managed Windows reinspection has invalid read-only source or result bindings."
                )
            }
            if binding.metadataRefresh == true {
                guard record.targets.isEmpty, record.workingPaths.isEmpty,
                      binding.originalInspectionSHA256.map(Self.isDigest) == true,
                      binding.originalAssetIntegritySHA256.map(Self.isDigest) == true,
                      let assets = binding.preservedAssets,
                      assets.role == .extractedAssets, assets.identity.type == .directory,
                      assets.identity.byteCount >= 0,
                      assets.originalPath.hasPrefix("/"), assets.originalPath == assets.stagedPath,
                      URL(fileURLWithPath: assets.originalPath).lastPathComponent == record.imageID.uuidString,
                      assets.imageLocationID == nil, Self.isDigest(assets.identity.sha256) else {
                    throw LibraryOperationJournalError.invalidRecord(
                        "A Windows metadata refresh cannot own existing assets or cleanup paths."
                    )
                }
            } else {
                guard binding.originalInspectionSHA256 == nil,
                      binding.originalAssetIntegritySHA256 == nil, binding.preservedAssets == nil else {
                    throw LibraryOperationJournalError.invalidRecord("Preparation cannot carry metadata-refresh authority.")
                }
            }
            if record.history.contains(where: { $0.stage == .validated }) {
                let resultPreservesTargets = binding.metadataRefresh == true
                    ? (record.targets.isEmpty
                       && binding.inspectionSHA256 != binding.originalInspectionSHA256
                       && binding.assetIntegritySHA256 == binding.originalAssetIntegritySHA256)
                    : record.targets.count == 1
                guard binding.inspectionSHA256 != nil,
                      binding.assetIntegritySHA256 != nil,
                      resultPreservesTargets else {
                    throw LibraryOperationJournalError.invalidRecord(
                        "A validated Windows reinspection is missing its exact result evidence."
                    )
                }
            }
        case .importImage, .removeImage:
            guard record.managedWindowsReinspection == nil,
                  record.referencedLocationID == nil,
                  record.requestFingerprintSHA256 == nil,
                  record.referencedImagePreparationRequest == nil,
                  record.referencedImagePreparationResult == nil else {
                throw LibraryOperationJournalError.invalidRecord(
                    "Only referenced-image preparation may carry source-location request bindings."
                )
            }
        }
        guard record.targets.allSatisfy({
            $0.originalPath.hasPrefix("/") && $0.stagedPath.hasPrefix("/")
                && !$0.identity.sha256.isEmpty && $0.identity.byteCount >= 0
                && ($0.imageLocationID == nil || $0.role == .managedISO)
        }) else {
            throw LibraryOperationJournalError.invalidRecord(
                "A library operation contains an incomplete exact-target identity."
            )
        }
        guard record.workingPaths.allSatisfy({ $0.hasPrefix("/") }) else {
            throw LibraryOperationJournalError.invalidRecord(
                "A library operation contains a non-absolute working path."
            )
        }
    }

    private static func isDigest(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy {
            (48...57).contains($0) || (97...102).contains($0)
        }
    }

    private static func canTransition(
        from current: LibraryOperationStage,
        to next: LibraryOperationStage
    ) -> Bool {
        switch (current, next) {
        case (.requested, .staged), (.requested, .cleanupPending), (.requested, .failed),
             (.staged, .validated), (.staged, .cleanupPending), (.staged, .failed),
             (.validated, .catalogCommitted), (.validated, .cleanupPending), (.validated, .failed),
             (.catalogCommitted, .publicationPending),
             (.publicationPending, .published),
             (.published, .cleanupPending), (.published, .complete),
             (.cleanupPending, .complete), (.cleanupPending, .failed):
            true
        default:
            false
        }
    }
}

private enum LibraryOperationJournalPersistence {
    private static let schemaVersion = 1
    private static let maximumByteCount = 4 * 1_024 * 1_024

    private struct Document: Codable {
        var schemaVersion: Int
        var records: [LibraryOperationRecord]
    }

    static func load(from journalURL: URL, ownerUserID: uid_t) throws -> [UUID: LibraryOperationRecord] {
        let directoryURL = journalURL.deletingLastPathComponent()
        let directory = open(directoryURL.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        if directory < 0, errno == ENOENT { return [:] }
        guard directory >= 0 else { throw posixError("open the operation-journal directory") }
        defer { close(directory) }
        try validateDirectory(descriptor: directory, ownerUserID: ownerUserID)
        let descriptor = openat(
            directory,
            journalURL.lastPathComponent,
            O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW
        )
        if descriptor < 0, errno == ENOENT { return [:] }
        guard descriptor >= 0 else { throw posixError("open the operation journal") }
        defer { close(descriptor) }
        try validate(descriptor: descriptor, ownerUserID: ownerUserID)
        let data = try read(descriptor: descriptor)
        let document: Document
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .millisecondsSince1970
            document = try decoder.decode(Document.self, from: data)
        } catch {
            throw LibraryOperationJournalError.corruptJournal(
                "The durable library operation journal is not valid JSON: \(error.localizedDescription)"
            )
        }
        guard document.schemaVersion == schemaVersion,
              document.records.count <= 4_096 else {
            throw LibraryOperationJournalError.corruptJournal(
                "The durable library operation journal has an unsupported schema or record count."
            )
        }
        var records: [UUID: LibraryOperationRecord] = [:]
        for record in document.records {
            guard records.updateValue(record, forKey: record.id) == nil else {
                throw LibraryOperationJournalError.corruptJournal(
                    "The durable library operation journal contains duplicate identifiers."
                )
            }
        }
        return records
    }

    static func persist(
        _ records: [UUID: LibraryOperationRecord],
        to journalURL: URL,
        ownerUserID: uid_t
    ) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let document = Document(
            schemaVersion: schemaVersion,
            records: records.values.sorted { $0.id.uuidString < $1.id.uuidString }
        )
        let data: Data
        do {
            data = try encoder.encode(document)
        } catch {
            throw LibraryOperationJournalError.persistenceFailed(
                "The operation journal could not be encoded: \(error.localizedDescription)"
            )
        }
        guard data.count <= maximumByteCount else {
            throw LibraryOperationJournalError.persistenceFailed(
                "The operation journal exceeds its durable size limit."
            )
        }

        let directoryURL = journalURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        } catch {
            throw LibraryOperationJournalError.persistenceFailed(
                "The operation-journal directory could not be created: \(error.localizedDescription)"
            )
        }
        let directory = open(directoryURL.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard directory >= 0 else { throw posixError("open the operation-journal directory") }
        defer { close(directory) }
        try validateDirectory(descriptor: directory, ownerUserID: ownerUserID)

        let existing = openat(
            directory,
            journalURL.lastPathComponent,
            O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW
        )
        if existing >= 0 {
            defer { close(existing) }
            try validate(descriptor: existing, ownerUserID: ownerUserID)
        } else if errno != ENOENT {
            throw posixError("inspect the existing operation journal")
        }

        let temporaryName = ".\(journalURL.lastPathComponent).\(UUID().uuidString).tmp"
        var temporary = openat(
            directory,
            temporaryName,
            O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW,
            S_IRUSR | S_IWUSR
        )
        guard temporary >= 0 else { throw posixError("create the temporary operation journal") }
        var temporaryExists = true
        defer {
            if temporary >= 0 { close(temporary) }
            if temporaryExists { unlinkat(directory, temporaryName, 0) }
        }
        guard fchmod(temporary, S_IRUSR | S_IWUSR) == 0 else {
            throw posixError("set private operation-journal permissions")
        }
        try write(data, descriptor: temporary)
        try synchronize(descriptor: temporary)
        guard close(temporary) == 0 else {
            let code = errno
            temporary = -1
            throw posixError("close the temporary operation journal", code: code)
        }
        temporary = -1
        guard renameat(directory, temporaryName, directory, journalURL.lastPathComponent) == 0 else {
            throw posixError("atomically replace the operation journal")
        }
        temporaryExists = false
        guard fsync(directory) == 0 else { throw posixError("synchronize the operation-journal directory") }

        let persisted = openat(
            directory,
            journalURL.lastPathComponent,
            O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW
        )
        guard persisted >= 0 else { throw posixError("verify the persisted operation journal") }
        defer { close(persisted) }
        try validate(descriptor: persisted, ownerUserID: ownerUserID)
    }

    private static func validate(descriptor: Int32, ownerUserID: uid_t) throws {
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { throw posixError("inspect the operation journal") }
        guard info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == ownerUserID,
              info.st_mode & mode_t(0o7777) == mode_t(S_IRUSR | S_IWUSR),
              info.st_nlink == 1 else {
            throw LibraryOperationJournalError.corruptJournal(
                "The operation journal must be a single owner-controlled regular file with 0600 permissions."
            )
        }
        errno = 0
        guard let accessControlList = acl_get_fd_np(descriptor, ACL_TYPE_EXTENDED) else {
            guard errno == ENOENT || errno == ENOTSUP else {
                throw posixError("inspect the operation-journal access-control list")
            }
            return
        }
        defer { acl_free(UnsafeMutableRawPointer(accessControlList)) }
        throw LibraryOperationJournalError.corruptJournal(
            "The operation journal must not contain an extended access-control list."
        )
    }

    private static func validateDirectory(descriptor: Int32, ownerUserID: uid_t) throws {
        var info = stat()
        guard fstat(descriptor, &info) == 0 else {
            throw posixError("inspect the operation-journal directory")
        }
        guard info.st_mode & S_IFMT == S_IFDIR,
              info.st_uid == ownerUserID,
              info.st_mode & mode_t(0o022) == 0 else {
            throw LibraryOperationJournalError.corruptJournal(
                "The operation-journal directory must be owner-controlled and not group/world writable."
            )
        }
    }

    private static func read(descriptor: Int32) throws -> Data {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 8_192)
        while true {
            let count = buffer.withUnsafeMutableBytes { bytes in
                Darwin.read(descriptor, bytes.baseAddress, bytes.count)
            }
            if count == 0 { return data }
            if count < 0 {
                if errno == EINTR { continue }
                throw posixError("read the operation journal")
            }
            guard data.count + count <= maximumByteCount else {
                throw LibraryOperationJournalError.corruptJournal(
                    "The operation journal exceeds its durable size limit."
                )
            }
            data.append(contentsOf: buffer.prefix(count))
        }
    }

    private static func write(_ data: Data, descriptor: Int32) throws {
        try data.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            var written = 0
            while written < bytes.count {
                let count = Darwin.write(descriptor, base.advanced(by: written), bytes.count - written)
                if count < 0 {
                    if errno == EINTR { continue }
                    throw posixError("write the operation journal")
                }
                written += count
            }
        }
    }

    private static func synchronize(descriptor: Int32) throws {
        if fcntl(descriptor, F_FULLFSYNC) == 0 { return }
        let fullSyncError = errno
        guard fullSyncError == EINVAL || fullSyncError == ENOTSUP || fullSyncError == ENOTTY else {
            throw posixError("fully synchronize the operation journal", code: fullSyncError)
        }
        guard fsync(descriptor) == 0 else { throw posixError("synchronize the operation journal") }
    }

    private static func posixError(_ operation: String, code: Int32 = errno) -> LibraryOperationJournalError {
        LibraryOperationJournalError.persistenceFailed(
            "Could not \(operation): \(String(cString: strerror(code)))."
        )
    }
}
