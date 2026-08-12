import CryptoKit
import Darwin
import Foundation
import PXECore

public enum OnDemandMediaCacheError: Error, LocalizedError, Equatable, Sendable {
    case invalid(String)
    case quotaExceeded
    case insufficientDiskSpace
    case leaseExpired
    case leaseRevoked
    case cacheCorrupt(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): message
        case .quotaExceeded: "The derived media cache quota is exhausted."
        case .insufficientDiskSpace: "The derived media cache does not have enough free disk space."
        case .leaseExpired: "The source lease has expired."
        case .leaseRevoked: "The source lease has been revoked."
        case .cacheCorrupt(let message): message
        }
    }
}

/// An opaque, path-free key for a rebuildable derived artifact.
public struct OnDemandMediaCacheKey: Codable, Hashable, Sendable {
    public var sourceID: UUID
    public var generation: UInt64
    public var relativePath: String
    public var contentSHA256: String

    public init(
        sourceID: UUID,
        generation: UInt64,
        relativePath: String,
        contentSHA256: String
    ) throws {
        guard sourceID != PXECoreContractIdentifiers.zeroUUID,
              (1..<UInt64(Int64.max)).contains(generation),
              !relativePath.isEmpty,
              relativePath.utf8.count <= 1_024,
              !relativePath.contains("\\"),
              !relativePath.split(separator: "/").contains(where: { $0 == "" || $0 == "." || $0 == ".." }) else {
            throw OnDemandMediaCacheError.invalid("The derived-cache key path or identity is invalid.")
        }
        guard contentSHA256.utf8.count == 64,
              contentSHA256.utf8.allSatisfy({ byte in
                  (byte >= 48 && byte <= 57) || (byte >= 97 && byte <= 102)
              }) else {
            throw OnDemandMediaCacheError.invalid("The derived-cache key is not a lowercase SHA-256 digest.")
        }
        self.sourceID = sourceID
        self.generation = generation
        self.relativePath = relativePath
        self.contentSHA256 = contentSHA256
    }

    fileprivate var storageName: String {
        let identity = "\(sourceID.uuidString.lowercased())\n\(generation)\n\(relativePath)\n\(contentSHA256)"
        return SHA256.hash(data: Data(identity.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    public var storageIdentifier: String { storageName }
}

public struct OnDemandMediaCacheReservation: Codable, Hashable, Sendable {
    public var reservationID: UUID
    public var key: OnDemandMediaCacheKey
    public var leaseID: UUID
    public var sessionID: UUID
    public var byteCount: Int64
    public var expiresAt: Date
    public var alreadyMaterialized: Bool

    fileprivate init(
        reservationID: UUID = UUID(),
        key: OnDemandMediaCacheKey,
        leaseID: UUID,
        sessionID: UUID,
        byteCount: Int64,
        expiresAt: Date,
        alreadyMaterialized: Bool
    ) {
        self.reservationID = reservationID
        self.key = key
        self.leaseID = leaseID
        self.sessionID = sessionID
        self.byteCount = byteCount
        self.expiresAt = expiresAt
        self.alreadyMaterialized = alreadyMaterialized
    }
}

public struct OnDemandMediaCacheLeaseBinding: Codable, Hashable, Sendable {
    public var leaseID: UUID
    public var sessionID: UUID
    public var expiresAt: Date

    fileprivate init(lease: LibrarySourceLease) {
        self.leaseID = lease.leaseID
        self.sessionID = lease.sessionID
        self.expiresAt = lease.expiresAt
    }
}

public struct OnDemandMediaCacheEntry: Codable, Hashable, Sendable {
    public var key: OnDemandMediaCacheKey
    public var fileName: String
    public var byteCount: Int64
    public var createdAt: Date
    public var lastAccessedAt: Date
    public var leaseBindings: [UUID: OnDemandMediaCacheLeaseBinding]

    public var leaseIDs: Set<UUID> { Set(leaseBindings.keys) }

    fileprivate init(
        key: OnDemandMediaCacheKey,
        fileName: String,
        byteCount: Int64,
        createdAt: Date,
        lastAccessedAt: Date,
        leaseBindings: [UUID: OnDemandMediaCacheLeaseBinding]
    ) {
        self.key = key
        self.fileName = fileName
        self.byteCount = byteCount
        self.createdAt = createdAt
        self.lastAccessedAt = lastAccessedAt
        self.leaseBindings = leaseBindings
    }
}

public struct OnDemandMediaCachePruneResult: Codable, Hashable, Sendable {
    public var removedEntryCount: Int
    public var removedByteCount: Int64
    public var retainedPinnedEntryCount: Int

    fileprivate init(
        removedEntryCount: Int,
        removedByteCount: Int64,
        retainedPinnedEntryCount: Int
    ) {
        self.removedEntryCount = removedEntryCount
        self.removedByteCount = removedByteCount
        self.retainedPinnedEntryCount = retainedPinnedEntryCount
    }
}

/// A bounded, helper-owned cache for derived/session artifacts.
///
public enum OnDemandMediaCachePersistenceBoundary: String, Sendable {
    case beforeTemporaryWrite
    case afterTemporaryFileSync
    case afterStateReplace
    case afterEntryReplaceBeforeCheckpoint
}

/// The actor serializes reservations and commits. Its single checkpoint is the
/// authority for entries, lease/session bindings, reservations, and revocations.
/// A pending reservation never becomes a usable artifact; unreferenced files are
/// removed only from this exact managed root after strict ownership validation.
public actor OnDemandMediaCache {
    private struct PersistedState: Codable {
        var version: Int
        var entries: [OnDemandMediaCacheEntry]
        var reservations: [OnDemandMediaCacheReservation]
        var revokedLeaseIDs: [UUID]
    }

    public static let currentVersion = 2
    public let root: URL
    public let quotaBytes: Int64

    private let availableCapacity: @Sendable (URL) throws -> Int64?
    private let persistenceHook: @Sendable (OnDemandMediaCachePersistenceBoundary) throws -> Void
    private var entries: [OnDemandMediaCacheKey: OnDemandMediaCacheEntry]
    private var reservations: [UUID: OnDemandMediaCacheReservation] = [:]
    private var revokedLeaseIDs: Set<UUID> = []
    private let stateURL: URL

    public init(
        root: URL,
        quotaBytes: Int64,
        availableCapacity: @escaping @Sendable (URL) throws -> Int64? = OnDemandMediaCache.defaultAvailableCapacity,
        persistenceHook: @escaping @Sendable (OnDemandMediaCachePersistenceBoundary) throws -> Void = { _ in }
    ) throws {
        guard root.isFileURL, root.path.hasPrefix("/"), quotaBytes > 0 else {
            throw OnDemandMediaCacheError.invalid("The derived-cache root or quota is invalid.")
        }
        let canonicalRoot = root.standardizedFileURL
        try Self.createOrValidateDirectory(canonicalRoot)
        let stateURL = canonicalRoot.appendingPathComponent("state.json")
        let persisted = try Self.loadState(from: stateURL)
        var restoredEntries = Dictionary(uniqueKeysWithValues: persisted.entries.map { ($0.key, $0) })
        var restoredReservations = Dictionary(uniqueKeysWithValues: persisted.reservations.map { ($0.reservationID, $0) })
        let restoredRevocations = Set(persisted.revokedLeaseIDs)
        self.root = canonicalRoot
        self.quotaBytes = quotaBytes
        self.availableCapacity = availableCapacity
        self.persistenceHook = persistenceHook
        self.stateURL = stateURL
        let swept = Self.sweepExpired(
            now: Date(),
            entries: &restoredEntries,
            reservations: &restoredReservations
        )
        try Self.reconcileFiles(root: canonicalRoot, entries: restoredEntries)
        self.entries = restoredEntries
        self.reservations = restoredReservations
        self.revokedLeaseIDs = restoredRevocations
        if swept {
            try Self.persistState(
                stateURL: stateURL,
                entries: restoredEntries,
                reservations: restoredReservations,
                revokedLeaseIDs: restoredRevocations,
                persistenceHook: persistenceHook
            )
        }
    }

    public func snapshot() -> [OnDemandMediaCacheEntry] {
        entries.values.sorted {
            if $0.lastAccessedAt == $1.lastAccessedAt { return $0.fileName < $1.fileName }
            return $0.lastAccessedAt < $1.lastAccessedAt
        }
    }

    public func reserve(
        key: OnDemandMediaCacheKey,
        lease: LibrarySourceLease,
        byteCount: Int64,
        now: Date = Date()
    ) throws -> OnDemandMediaCacheReservation {
        try sweepExpiredIfNeeded(at: now)
        try validate(lease: lease, key: key, now: now)
        guard byteCount > 0 else {
            throw OnDemandMediaCacheError.invalid("The derived-cache reservation size is invalid.")
        }
        if var existing = entries[key] {
            guard existing.byteCount == byteCount else {
                throw OnDemandMediaCacheError.cacheCorrupt("A cache identity was reused with a different size.")
            }
            existing.leaseBindings[lease.leaseID] = OnDemandMediaCacheLeaseBinding(lease: lease)
            existing.lastAccessedAt = now
            entries[key] = existing
            try persist()
            return OnDemandMediaCacheReservation(
                key: key,
                leaseID: lease.leaseID,
                sessionID: lease.sessionID,
                byteCount: byteCount,
                expiresAt: lease.expiresAt,
                alreadyMaterialized: true
            )
        }

        try evictUnpinnedBytes(required: byteCount, now: now)
        let reserved = entries.values.reduce(Int64(0)) { $0 + $1.byteCount }
            + reservations.values.reduce(Int64(0)) { $0 + $1.byteCount }
        guard reserved <= quotaBytes, byteCount <= quotaBytes - reserved else {
            throw OnDemandMediaCacheError.quotaExceeded
        }
        if let available = try availableCapacity(root), available < byteCount {
            throw OnDemandMediaCacheError.insufficientDiskSpace
        }
        let reservation = OnDemandMediaCacheReservation(
            key: key,
            leaseID: lease.leaseID,
            sessionID: lease.sessionID,
            byteCount: byteCount,
            expiresAt: lease.expiresAt,
            alreadyMaterialized: false
        )
        reservations[reservation.reservationID] = reservation
        try persist()
        return reservation
    }

    @discardableResult
    public func commit(
        _ reservation: OnDemandMediaCacheReservation,
        data: Data,
        lease: LibrarySourceLease,
        now: Date = Date()
    ) throws -> OnDemandMediaCacheEntry {
        try sweepExpiredIfNeeded(at: now)
        try validate(lease: lease, key: reservation.key, now: now)
        guard reservation.leaseID == lease.leaseID,
              reservation.sessionID == lease.sessionID,
              reservation.expiresAt == lease.expiresAt,
              reservation.byteCount == Int64(data.count) else {
            throw OnDemandMediaCacheError.invalid("The derived-cache reservation is not bound to its lease.")
        }
        if reservation.alreadyMaterialized, let existing = entries[reservation.key] {
            reservations.removeValue(forKey: reservation.reservationID)
            return existing
        }
        guard reservations.removeValue(forKey: reservation.reservationID) != nil else {
            throw OnDemandMediaCacheError.invalid("The derived-cache reservation is missing or was replayed.")
        }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard digest == reservation.key.contentSHA256 else {
            try persist()
            throw OnDemandMediaCacheError.invalid("The derived-cache bytes do not match the requested identity.")
        }
        let fileName = "entry-\(reservation.key.storageName).bin"
        let destination = root.appendingPathComponent(fileName)
        try Self.validateEntryPath(destination, root: root)
        if FileManager.default.fileExists(atPath: destination.path) {
            try Self.validateRegularFile(destination)
            throw OnDemandMediaCacheError.cacheCorrupt("A cache entry already occupies the derived identity.")
        }
        let temporary = root.appendingPathComponent(Self.temporaryFileName(for: destination))
        do {
            try data.write(to: temporary, options: [.atomic])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
            try FileManager.default.moveItem(at: temporary, to: destination)
            try Self.synchronize(directory: root)
            try persistenceHook(.afterEntryReplaceBeforeCheckpoint)
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            try? persist()
            throw error
        }
        let entry = OnDemandMediaCacheEntry(
            key: reservation.key,
            fileName: fileName,
            byteCount: Int64(data.count),
            createdAt: now,
            lastAccessedAt: now,
            leaseBindings: [lease.leaseID: OnDemandMediaCacheLeaseBinding(lease: lease)]
        )
        entries[reservation.key] = entry
        try persist()
        return entry
    }

    /// Commits a verified read-only descriptor without materializing its bytes
    /// in the caller. This is the production publication lane for a leased
    /// source: the cache owns the derived file, while the supplied descriptor
    /// remains read-only and is never converted into a path authority.
    @discardableResult
    public func commit(
        _ reservation: OnDemandMediaCacheReservation,
        sourceFile: FileHandle,
        lease: LibrarySourceLease,
        now: Date = Date()
    ) throws -> OnDemandMediaCacheEntry {
        try sweepExpiredIfNeeded(at: now)
        try validate(lease: lease, key: reservation.key, now: now)
        guard reservation.leaseID == lease.leaseID,
              reservation.sessionID == lease.sessionID,
              reservation.expiresAt == lease.expiresAt else {
            throw OnDemandMediaCacheError.invalid("The derived-cache reservation is not bound to its lease.")
        }
        if reservation.alreadyMaterialized, let existing = entries[reservation.key] {
            reservations.removeValue(forKey: reservation.reservationID)
            return existing
        }
        guard reservations.removeValue(forKey: reservation.reservationID) != nil else {
            throw OnDemandMediaCacheError.invalid("The derived-cache reservation is missing or was replayed.")
        }

        var sourceMetadata = stat()
        let descriptor = sourceFile.fileDescriptor
        let descriptorFlags = fcntl(descriptor, F_GETFL)
        guard descriptor >= 0,
              descriptorFlags >= 0,
              descriptorFlags & O_ACCMODE == O_RDONLY,
              fstat(descriptor, &sourceMetadata) == 0,
              sourceMetadata.st_mode & S_IFMT == S_IFREG,
              sourceMetadata.st_nlink == 1,
              sourceMetadata.st_size == reservation.byteCount else {
            try persist()
            throw OnDemandMediaCacheError.invalid("The leased source descriptor is not the reserved regular file.")
        }
        let fileName = "entry-\(reservation.key.storageName).bin"
        let destination = root.appendingPathComponent(fileName)
        try Self.validateEntryPath(destination, root: root)
        if FileManager.default.fileExists(atPath: destination.path) {
            try Self.validateRegularFile(destination)
            throw OnDemandMediaCacheError.cacheCorrupt("A cache entry already occupies the derived identity.")
        }
        let temporary = root.appendingPathComponent(Self.temporaryFileName(for: destination))
        var temporaryDescriptor: Int32 = -1
        do {
            sourceFile.seek(toFileOffset: 0)
            temporaryDescriptor = open(
                temporary.path,
                O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW,
                mode_t(0o600)
            )
            guard temporaryDescriptor >= 0 else {
                throw OnDemandMediaCacheError.cacheCorrupt("The derived-cache temporary file could not be created.")
            }
            var hasher = SHA256()
            var copied: Int64 = 0
            while let chunk = try sourceFile.read(upToCount: 4 * 1_024 * 1_024), !chunk.isEmpty {
                hasher.update(data: chunk)
                var offset = 0
                try chunk.withUnsafeBytes { rawBuffer in
                    while offset < rawBuffer.count {
                        let result = write(
                            temporaryDescriptor,
                            rawBuffer.baseAddress!.advanced(by: offset),
                            rawBuffer.count - offset
                        )
                        guard result > 0 else {
                            if result < 0, errno == EINTR { continue }
                            throw OnDemandMediaCacheError.cacheCorrupt("The derived-cache temporary file could not be written.")
                        }
                        offset += result
                    }
                }
                copied += Int64(chunk.count)
            }
            guard copied == reservation.byteCount else {
                throw OnDemandMediaCacheError.invalid("The leased source changed size during cache materialization.")
            }
            var finalSourceMetadata = stat()
            guard fstat(descriptor, &finalSourceMetadata) == 0,
                  ReadOnlyISODescriptorVerifier.seal(metadata: finalSourceMetadata)
                    == ReadOnlyISODescriptorVerifier.seal(metadata: sourceMetadata) else {
                throw OnDemandMediaCacheError.invalid("The leased source changed during cache materialization.")
            }
            let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
            guard digest == reservation.key.contentSHA256 else {
                throw OnDemandMediaCacheError.invalid("The derived-cache bytes do not match the requested identity.")
            }
            guard fsync(temporaryDescriptor) == 0 else {
                throw OnDemandMediaCacheError.cacheCorrupt("The derived-cache temporary file could not be synchronized.")
            }
            guard close(temporaryDescriptor) == 0 else {
                temporaryDescriptor = -1
                throw OnDemandMediaCacheError.cacheCorrupt("The derived-cache temporary file could not be closed.")
            }
            temporaryDescriptor = -1
            guard rename(temporary.path, destination.path) == 0 else {
                throw OnDemandMediaCacheError.cacheCorrupt("The derived-cache entry could not be promoted.")
            }
            try Self.synchronize(directory: root)
            try persistenceHook(.afterEntryReplaceBeforeCheckpoint)
        } catch {
            if temporaryDescriptor >= 0 { close(temporaryDescriptor) }
            try? FileManager.default.removeItem(at: temporary)
            try? persist()
            throw error
        }
        let entry = OnDemandMediaCacheEntry(
            key: reservation.key,
            fileName: fileName,
            byteCount: reservation.byteCount,
            createdAt: now,
            lastAccessedAt: now,
            leaseBindings: [lease.leaseID: OnDemandMediaCacheLeaseBinding(lease: lease)]
        )
        entries[reservation.key] = entry
        try persist()
        return entry
    }

    public func read(
        key: OnDemandMediaCacheKey,
        lease: LibrarySourceLease,
        now: Date = Date()
    ) throws -> Data {
        try sweepExpiredIfNeeded(at: now)
        try validate(lease: lease, key: key, now: now)
        guard var entry = entries[key],
              entry.leaseBindings[lease.leaseID]?.sessionID == lease.sessionID else {
            throw OnDemandMediaCacheError.invalid("The derived-cache entry is not pinned to this lease.")
        }
        let fileURL = root.appendingPathComponent(entry.fileName)
        try Self.validateEntryPath(fileURL, root: root)
        try Self.validateRegularFile(fileURL)
        let data = try Data(contentsOf: fileURL, options: [.mappedIfSafe])
        guard Int64(data.count) == entry.byteCount,
              SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == key.contentSHA256 else {
            throw OnDemandMediaCacheError.cacheCorrupt("A derived-cache entry failed its identity check.")
        }
        entry.lastAccessedAt = now
        entries[key] = entry
        try persist()
        return data
    }

    public func release(leaseID: UUID, now: Date = Date()) throws {
        guard leaseID != PXECoreContractIdentifiers.zeroUUID else {
            throw OnDemandMediaCacheError.invalid("The source lease identity is invalid.")
        }
        for key in entries.keys {
            guard var entry = entries[key], entry.leaseBindings.removeValue(forKey: leaseID) != nil else { continue }
            entries[key] = entry
        }
        reservations = reservations.filter { $0.value.leaseID != leaseID }
        try persist()
    }

    public func releaseSession(sessionID: UUID, now: Date = Date()) throws {
        guard sessionID != PXECoreContractIdentifiers.zeroUUID else {
            throw OnDemandMediaCacheError.invalid("The source session identity is invalid.")
        }
        for key in entries.keys {
            guard var entry = entries[key] else { continue }
            entry.leaseBindings = entry.leaseBindings.filter { $0.value.sessionID != sessionID }
            entries[key] = entry
        }
        reservations = reservations.filter { $0.value.sessionID != sessionID }
        try persist()
    }

    public func revoke(leaseID: UUID, now: Date = Date()) throws {
        guard leaseID != PXECoreContractIdentifiers.zeroUUID else {
            throw OnDemandMediaCacheError.invalid("The source lease identity is invalid.")
        }
        revokedLeaseIDs.insert(leaseID)
        for key in entries.keys {
            guard var entry = entries[key] else { continue }
            entry.leaseBindings.removeValue(forKey: leaseID)
            entries[key] = entry
        }
        reservations = reservations.filter { $0.value.leaseID != leaseID }
        try persist()
    }

    public func sweepExpired(at now: Date = Date()) throws {
        try sweepExpiredIfNeeded(at: now)
    }

    public func prune(sourceID: UUID, now: Date = Date()) throws -> OnDemandMediaCachePruneResult {
        guard sourceID != PXECoreContractIdentifiers.zeroUUID else {
            throw OnDemandMediaCacheError.invalid("The source identity is invalid.")
        }
        try sweepExpiredIfNeeded(at: now)
        var removedEntries = 0
        var removedBytes: Int64 = 0
        var pinned = 0
        for key in Array(entries.keys) where key.sourceID == sourceID {
            guard let entry = entries[key] else { continue }
            guard entry.leaseBindings.isEmpty else {
                pinned += 1
                continue
            }
            entries.removeValue(forKey: key)
            removedEntries += 1
            removedBytes += entry.byteCount
            let fileURL = root.appendingPathComponent(entry.fileName)
            try Self.validateEntryPath(fileURL, root: root)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try Self.validateRegularFile(fileURL)
                try FileManager.default.removeItem(at: fileURL)
            }
        }
        try persist()
        return OnDemandMediaCachePruneResult(
            removedEntryCount: removedEntries,
            removedByteCount: removedBytes,
            retainedPinnedEntryCount: pinned
        )
    }

    private func sweepExpiredIfNeeded(at now: Date) throws {
        guard Self.sweepExpired(
            now: now,
            entries: &entries,
            reservations: &reservations
        ) else { return }
        try persist()
    }

    private static func sweepExpired(
        now: Date,
        entries: inout [OnDemandMediaCacheKey: OnDemandMediaCacheEntry],
        reservations: inout [UUID: OnDemandMediaCacheReservation]
    ) -> Bool {
        var changed = false
        for key in Array(entries.keys) {
            guard var entry = entries[key] else { continue }
            let retained = entry.leaseBindings.filter { $0.value.expiresAt > now }
            guard retained.count != entry.leaseBindings.count else { continue }
            entry.leaseBindings = retained
            entries[key] = entry
            changed = true
        }
        let retainedReservations = reservations.filter { $0.value.expiresAt > now }
        if retainedReservations.count != reservations.count {
            reservations = retainedReservations
            changed = true
        }
        return changed
    }

    private func validate(
        lease: LibrarySourceLease,
        key: OnDemandMediaCacheKey,
        now: Date
    ) throws {
        if revokedLeaseIDs.contains(lease.leaseID) { throw OnDemandMediaCacheError.leaseRevoked }
        do {
            try lease.validate(at: now)
        } catch let error as LibrarySourceContractError {
            if lease.isRevoked { throw OnDemandMediaCacheError.leaseRevoked }
            if lease.isExpired(at: now) { throw OnDemandMediaCacheError.leaseExpired }
            throw OnDemandMediaCacheError.invalid(error.localizedDescription)
        }
        guard lease.sourceID == key.sourceID, lease.generation == key.generation else {
            throw OnDemandMediaCacheError.invalid("The cache key is not bound to the source lease generation.")
        }
        if let contentSHA256 = lease.contentSHA256, contentSHA256 != key.contentSHA256 {
            throw OnDemandMediaCacheError.invalid("The cache key is not bound to the lease content identity.")
        }
    }

    private func evictUnpinnedBytes(required: Int64, now: Date) throws {
        var used = entries.values.reduce(Int64(0)) { $0 + $1.byteCount }
        guard used + required > quotaBytes else { return }
        let candidates = entries.values
            .filter { $0.leaseBindings.isEmpty }
            .sorted { $0.lastAccessedAt < $1.lastAccessedAt }
        for entry in candidates where used + required > quotaBytes {
            entries.removeValue(forKey: entry.key)
            used -= entry.byteCount
            let fileURL = root.appendingPathComponent(entry.fileName)
            try Self.validateEntryPath(fileURL, root: root)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try Self.validateRegularFile(fileURL)
                try FileManager.default.removeItem(at: fileURL)
            }
        }
    }

    private func persist() throws {
        try Self.persistState(
            stateURL: stateURL,
            entries: entries,
            reservations: reservations,
            revokedLeaseIDs: revokedLeaseIDs,
            persistenceHook: persistenceHook
        )
    }

    public static func defaultAvailableCapacity(at url: URL) throws -> Int64? {
        try url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
    }

    private static func persistState(
        stateURL: URL,
        entries: [OnDemandMediaCacheKey: OnDemandMediaCacheEntry],
        reservations: [UUID: OnDemandMediaCacheReservation],
        revokedLeaseIDs: Set<UUID>,
        persistenceHook: @escaping @Sendable (OnDemandMediaCachePersistenceBoundary) throws -> Void
    ) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let state = PersistedState(
            version: currentVersion,
            entries: entries.values.sorted { $0.fileName < $1.fileName },
            reservations: reservations.values.sorted { $0.reservationID.uuidString < $1.reservationID.uuidString },
            revokedLeaseIDs: revokedLeaseIDs.sorted { $0.uuidString < $1.uuidString }
        )
        try writeAtomically(
            try encoder.encode(state),
            to: stateURL,
            persistenceHook: persistenceHook
        )
    }

    private static func loadState(from url: URL) throws -> PersistedState {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return PersistedState(version: currentVersion, entries: [], reservations: [], revokedLeaseIDs: [])
        }
        try validateRegularFile(url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let state = try decoder.decode(PersistedState.self, from: Data(contentsOf: url))
        guard state.version == currentVersion else {
            throw OnDemandMediaCacheError.cacheCorrupt("The derived-cache state version is unsupported.")
        }
        return state
    }

    private static func writeAtomically(
        _ data: Data,
        to destination: URL,
        persistenceHook: @escaping @Sendable (OnDemandMediaCachePersistenceBoundary) throws -> Void
    ) throws {
        let temporary = destination.deletingLastPathComponent()
            .appendingPathComponent(temporaryFileName(for: destination))
        do {
            try persistenceHook(.beforeTemporaryWrite)
            try data.write(to: temporary)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
            try synchronize(file: temporary)
            try persistenceHook(.afterTemporaryFileSync)
            if FileManager.default.fileExists(atPath: destination.path) {
                try validateRegularFile(destination)
            }
            guard rename(temporary.path, destination.path) == 0 else {
                throw OnDemandMediaCacheError.cacheCorrupt("The derived-cache checkpoint could not be atomically replaced.")
            }
            try persistenceHook(.afterStateReplace)
            try synchronize(directory: destination.deletingLastPathComponent())
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }

    @usableFromInline
    internal static func temporaryFileName(for destination: URL, token: UUID = UUID()) -> String {
        ".\(destination.lastPathComponent).\(token.uuidString).tmp"
    }

    private static func createOrValidateDirectory(_ directory: URL) throws {
        if !FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        }
        var info = stat()
        guard lstat(directory.path, &info) == 0,
              info.st_mode & S_IFMT == S_IFDIR,
              info.st_uid == geteuid(),
              info.st_mode & mode_t(0o022) == 0 else {
            throw OnDemandMediaCacheError.cacheCorrupt("The derived-cache root is not a private managed directory.")
        }
    }

    private static func validateEntryPath(_ url: URL, root: URL) throws {
        let canonical = url.standardizedFileURL
        guard canonical.deletingLastPathComponent() == root.standardizedFileURL,
              (canonical.lastPathComponent.hasPrefix("entry-") || canonical.lastPathComponent == "state.json") else {
            throw OnDemandMediaCacheError.cacheCorrupt("A derived-cache path escaped its managed root.")
        }
    }

    private static func isValidEntryFileName(_ name: String) -> Bool {
        guard name.hasPrefix("entry-"), name.hasSuffix(".bin") else { return false }
        let digest = name.dropFirst("entry-".count).dropLast(".bin".count)
        return digest.count == 64 && digest.allSatisfy { character in
            (character >= "0" && character <= "9") || (character >= "a" && character <= "f")
        }
    }

    private static func validateEntryFileName(
        _ fileName: String,
        for key: OnDemandMediaCacheKey
    ) throws {
        guard fileName == "entry-\(key.storageName).bin", isValidEntryFileName(fileName) else {
            throw OnDemandMediaCacheError.cacheCorrupt("A derived-cache entry name does not match its identity.")
        }
    }

    private static func isManagedTemporaryName(_ name: String) -> Bool {
        guard name.hasPrefix("."), name.hasSuffix(".tmp") else { return false }
        let components = name.split(separator: ".", omittingEmptySubsequences: true)
        guard components.count >= 3,
              components.last == "tmp",
              UUID(uuidString: String(components[components.count - 2])) != nil else {
            return false
        }
        let destination = components.dropLast(2).joined(separator: ".")
        return destination == "state.json" || isValidEntryFileName(destination)
    }

    private static func validateRegularFile(_ url: URL) throws {
        var info = stat()
        guard lstat(url.path, &info) == 0,
              info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == geteuid(),
              info.st_mode & mode_t(0o022) == 0 else {
            throw OnDemandMediaCacheError.cacheCorrupt("A derived-cache entry changed type, owner, or mode.")
        }
    }

    private static func reconcileFiles(
        root: URL,
        entries: [OnDemandMediaCacheKey: OnDemandMediaCacheEntry]
    ) throws {
        var allowed = Set(entries.values.map(\.fileName) + ["state.json"])
        for entry in entries.values {
            try validateEntryFileName(entry.fileName, for: entry.key)
            let fileURL = root.appendingPathComponent(entry.fileName)
            guard FileManager.default.fileExists(atPath: fileURL.path) else {
                throw OnDemandMediaCacheError.cacheCorrupt("A durable cache entry is missing its artifact.")
            }
            try validateRegularFile(fileURL)
        }
        for item in try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            let name = item.lastPathComponent
            if name == "state.json" {
                try validateRegularFile(item)
                continue
            }
            if allowed.remove(name) != nil {
                continue
            }
            if isValidEntryFileName(name) || isManagedTemporaryName(name) {
                try validateRegularFile(item)
                try FileManager.default.removeItem(at: item)
                continue
            }
            throw OnDemandMediaCacheError.cacheCorrupt("An unexpected item exists in the derived-cache root.")
        }
    }

    private static func synchronize(file: URL) throws {
        let descriptor = open(file.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else { throw OnDemandMediaCacheError.cacheCorrupt("The derived-cache file could not be opened.") }
        defer { close(descriptor) }
        guard fsync(descriptor) == 0 else { throw OnDemandMediaCacheError.cacheCorrupt("The derived-cache file could not be synchronized.") }
    }

    private static func synchronize(directory: URL) throws {
        let descriptor = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else { throw OnDemandMediaCacheError.cacheCorrupt("The derived-cache directory could not be opened.") }
        defer { close(descriptor) }
        guard fsync(descriptor) == 0 else { throw OnDemandMediaCacheError.cacheCorrupt("The derived-cache directory could not be synchronized.") }
    }
}
