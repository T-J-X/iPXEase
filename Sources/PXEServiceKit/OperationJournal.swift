import CryptoKit
import Darwin
import Foundation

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

public enum LibraryOperationKind: String, Codable, Hashable, Sendable {
    case importImage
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

    public init(
        role: LibraryOperationTargetRole,
        originalPath: String,
        stagedPath: String,
        identity: LibraryOperationTargetIdentity
    ) {
        self.role = role
        self.originalPath = originalPath
        self.stagedPath = stagedPath
        self.identity = identity
    }

    public static func capture(
        role: LibraryOperationTargetRole,
        originalURL: URL,
        stagedURL: URL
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
            identity: try LibraryOperationTargetIdentity.capture(at: original)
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
    /// True only when the publisher has durably proved that both retained
    /// generations serve immutable generation-local payloads rather than live
    /// files beneath Library/Images or Library/Assets.
    public var payloadsAreSelfContained: Bool

    public init(
        generationID: UUID,
        previousGenerationID: UUID? = nil,
        payloadsAreSelfContained: Bool = false
    ) {
        self.generationID = generationID
        self.previousGenerationID = previousGenerationID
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

public struct LibraryOperationRecord: Codable, Hashable, Sendable, Identifiable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var id: UUID
    public var kind: LibraryOperationKind
    public var imageID: UUID
    public var sourceFilename: String?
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

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        id: UUID,
        kind: LibraryOperationKind,
        imageID: UUID,
        sourceFilename: String? = nil,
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
    }

    public var isPostCommit: Bool {
        catalogRevision != nil
    }
}

public actor LibraryOperationJournal {
    public let catalogStore: CatalogStore
    private var loadTask: Task<[UUID: LibraryOperationRecord], Error>!
    
    public init(catalogStore: CatalogStore) {
        self.catalogStore = catalogStore
        self.loadTask = Task {
            let loaded = try await catalogStore.loadOperations()
            try Self.validateRecords(loaded)
            return loaded
        }
    }

    private func getRecords() async throws -> [UUID: LibraryOperationRecord] {
        return try await loadTask.value
    }
    
    private func updateRecords(_ records: [UUID: LibraryOperationRecord]) {
        self.loadTask = Task { records }
    }

    public func record(_ operationID: UUID) async throws -> LibraryOperationRecord? {
        try await getRecords()[operationID]
    }

    public func records(includeTerminal: Bool = true) async throws -> [LibraryOperationRecord] {
        try await getRecords().values
            .filter { includeTerminal || !$0.stage.isTerminal }
            .sorted { lhs, rhs in
                lhs.requestedAt == rhs.requestedAt
                    ? lhs.id.uuidString < rhs.id.uuidString
                    : lhs.requestedAt < rhs.requestedAt
            }
    }

    public func begin(_ record: LibraryOperationRecord) async throws {
        try Self.validate(record)
        var records = try await getRecords()
        guard records[record.id] == nil else {
            throw LibraryOperationJournalError.duplicateOperation(record.id)
        }
        records = try await compactTerminalRecordsIfNeeded(records: records)
        guard records.count < 4_096 else {
            throw LibraryOperationJournalError.invalidRecord(
                "The operation journal reached its bounded record limit."
            )
        }
        records[record.id] = record
        try await persistResolvingOutcome(records)
    }

    @discardableResult
    public func setPreparedTargets(
        _ operationID: UUID,
        targets: [LibraryOperationTarget],
        reservedCapacityBytes: Int64? = nil,
        expectedCatalogRevision: UInt64? = nil,
        at date: Date = Date()
    ) async throws -> LibraryOperationRecord {
        var records = try await getRecords()
        guard var record = records[operationID] else {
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
        records[operationID] = record
        try await persistResolvingOutcome(records)
        return record
    }

    @discardableResult
    public func updateCapacityReservation(
        _ operationID: UUID,
        reservedCapacityBytes: Int64,
        at date: Date = Date()
    ) async throws -> LibraryOperationRecord {
        var records = try await getRecords()
        guard var record = records[operationID] else {
            throw LibraryOperationJournalError.missingOperation(operationID)
        }
        guard record.kind == .importImage,
              record.stage == .requested || record.stage == .staged || record.stage == .validated,
              reservedCapacityBytes >= 0 else {
            throw LibraryOperationJournalError.invalidRecord(
                "Import capacity can only be updated before the catalog commit."
            )
        }
        record.reservedCapacityBytes = reservedCapacityBytes
        record.updatedAt = max(date, record.updatedAt)
        records[operationID] = record
        try await persistResolvingOutcome(records)
        return record
    }

    @discardableResult
    public func transition(
        _ operationID: UUID,
        to nextStage: LibraryOperationStage,
        at date: Date = Date(),
        targets: [LibraryOperationTarget]? = nil,
        catalogRevision: UInt64? = nil,
        publicationReceipt: LibraryOperationPublicationReceipt? = nil,
        message: String? = nil
    ) async throws -> LibraryOperationRecord {
        var records = try await getRecords()
        guard var record = records[operationID] else {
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
        if let publicationReceipt { record.publicationReceipt = publicationReceipt }
        record.stage = nextStage
        record.updatedAt = max(date, record.updatedAt)
        record.history.append(LibraryOperationStageEvent(
            stage: nextStage,
            occurredAt: record.updatedAt,
            message: message
        ))
        if nextStage != .failed { record.lastFailure = nil }
        records[operationID] = record
        try await persistResolvingOutcome(records)
        return record
    }

    @discardableResult
    public func recordPublication(
        _ operationID: UUID,
        receipt: LibraryOperationPublicationReceipt,
        at date: Date = Date()
    ) async throws -> LibraryOperationRecord {
        try await transition(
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
    ) async throws -> LibraryOperationRecord {
        var records = try await getRecords()
        guard var record = records[operationID] else {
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
        records[operationID] = record
        try await persistResolvingOutcome(records)
        return record
    }

    @discardableResult
    public func noteRetry(
        _ operationID: UUID,
        message: String,
        at date: Date = Date()
    ) async throws -> LibraryOperationRecord {
        var records = try await getRecords()
        guard var record = records[operationID] else {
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
        records[operationID] = record
        try await persistResolvingOutcome(records)
        return record
    }

    public func compactTerminalRecords(keepingMostRecent limit: Int = 1_024) async throws {
        var records = try await getRecords()
        let boundedLimit = max(0, min(limit, 2_048))
        let terminal = records.values
            .filter { $0.stage.isTerminal }
            .sorted { lhs, rhs in
                lhs.updatedAt == rhs.updatedAt
                    ? lhs.id.uuidString > rhs.id.uuidString
                    : lhs.updatedAt > rhs.updatedAt
            }
        for record in terminal.dropFirst(boundedLimit) {
            records.removeValue(forKey: record.id)
        }
        try await persistResolvingOutcome(records)
    }

    private func compactTerminalRecordsIfNeeded(records: [UUID: LibraryOperationRecord]) async throws -> [UUID: LibraryOperationRecord] {
        var newRecords = records
        guard newRecords.count >= 3_072 else { return newRecords }
        let terminal = newRecords.values
            .filter { $0.stage.isTerminal }
            .sorted { lhs, rhs in
                lhs.updatedAt == rhs.updatedAt
                    ? lhs.id.uuidString > rhs.id.uuidString
                    : lhs.updatedAt > rhs.updatedAt
            }
        for record in terminal.dropFirst(1_024) {
            newRecords.removeValue(forKey: record.id)
        }
        return newRecords
    }

    private func persist(_ records: [UUID: LibraryOperationRecord]) async throws {
        try Self.validateRecords(records)
        try await catalogStore.overwriteOperations(records)
        updateRecords(records)
    }

    /// Atomic replacement can fail after `rename(2)` has changed the visible
    /// inode but before directory durability is confirmed. Never restore only
    /// the actor's old cache in that outcome-unknown window: reload the exact
    /// on-disk state, then fail-stop so callers reconcile before another effect.
    private func persistResolvingOutcome(_ records: [UUID: LibraryOperationRecord]) async throws {
        do {
            try await persist(records)
        } catch {
            let originalMessage = error.localizedDescription
            do {
                let reloaded = try await catalogStore.loadOperations()
                try Self.validateRecords(reloaded)
                updateRecords(reloaded)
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
        if crossedPublication, record.publicationRequired,
           record.kind == .removeImage, !record.targets.isEmpty,
           record.publicationReceipt?.payloadsAreSelfContained != true {
            throw LibraryOperationJournalError.invalidRecord(
                "A published destructive operation is missing self-contained retained-payload proof."
            )
        }
        guard record.targets.allSatisfy({
            $0.originalPath.hasPrefix("/") && $0.stagedPath.hasPrefix("/")
                && !$0.identity.sha256.isEmpty && $0.identity.byteCount >= 0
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

