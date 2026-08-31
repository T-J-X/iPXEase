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
        // `generation` proves that the caller holds current source authority;
        // it is deliberately not byte identity. A source settings/scan
        // revision must not duplicate an already verified immutable ISO.
        let identity = "\(sourceID.uuidString.lowercased())\n\(relativePath)\n\(contentSHA256)"
        return SHA256.hash(data: Data(identity.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    fileprivate var legacyStorageName: String {
        let identity = "\(sourceID.uuidString.lowercased())\n\(generation)\n\(relativePath)\n\(contentSHA256)"
        return SHA256.hash(data: Data(identity.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.sourceID == rhs.sourceID
            && lhs.relativePath == rhs.relativePath
            && lhs.contentSHA256 == rhs.contentSHA256
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(sourceID)
        hasher.combine(relativePath)
        hasher.combine(contentSHA256)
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

public struct OnDemandMediaCacheRetention: Codable, Hashable, Sendable {
    public let id: UUID
    public let sessionID: UUID
    public let expiresAt: Date

    fileprivate init(
        id: UUID = UUID(),
        sessionID: UUID,
        expiresAt: Date
    ) {
        self.id = id
        self.sessionID = sessionID
        self.expiresAt = expiresAt
    }
}

public struct OnDemandMediaCacheFileSeal: Codable, Hashable, Sendable {
    public let device: UInt64
    public let inode: UInt64
    public let byteCount: Int64
    public let ownerUserID: UInt32
    public let permissions: UInt32
    public let modificationSeconds: Int64
    public let modificationNanoseconds: Int64
    public let statusChangeSeconds: Int64
    public let statusChangeNanoseconds: Int64

    fileprivate init(metadata: stat) {
        device = UInt64(metadata.st_dev)
        inode = UInt64(metadata.st_ino)
        byteCount = Int64(metadata.st_size)
        ownerUserID = UInt32(metadata.st_uid)
        permissions = UInt32(metadata.st_mode & mode_t(0o7777))
        modificationSeconds = Int64(metadata.st_mtimespec.tv_sec)
        modificationNanoseconds = Int64(metadata.st_mtimespec.tv_nsec)
        statusChangeSeconds = Int64(metadata.st_ctimespec.tv_sec)
        statusChangeNanoseconds = Int64(metadata.st_ctimespec.tv_nsec)
    }
}

public struct OnDemandMediaCacheStorageAdmission: Hashable, Sendable {
    public let key: OnDemandMediaCacheKey
    public let byteCount: Int64
    fileprivate let reservation: BootPayloadStorageReservation

    fileprivate init(
        key: OnDemandMediaCacheKey,
        byteCount: Int64,
        reservation: BootPayloadStorageReservation
    ) {
        self.key = key
        self.byteCount = byteCount
        self.reservation = reservation
    }
}

public struct OnDemandMediaCacheHit: Sendable, Equatable {
    public let fileURL: URL
    public let entry: OnDemandMediaCacheEntry
    public let retention: OnDemandMediaCacheRetention

    fileprivate init(
        fileURL: URL,
        entry: OnDemandMediaCacheEntry,
        retention: OnDemandMediaCacheRetention
    ) {
        self.fileURL = fileURL
        self.entry = entry
        self.retention = retention
    }
}

public struct OnDemandMediaCacheEntry: Codable, Hashable, Sendable {
    public var key: OnDemandMediaCacheKey
    public var fileName: String
    public var byteCount: Int64
    public var createdAt: Date
    public var lastAccessedAt: Date
    public var leaseBindings: [UUID: OnDemandMediaCacheLeaseBinding]
    public var retentionBindings: [UUID: OnDemandMediaCacheRetention]
    public var integritySeal: OnDemandMediaCacheFileSeal?

    public var leaseIDs: Set<UUID> { Set(leaseBindings.keys) }
    public var retentionIDs: Set<UUID> { Set(retentionBindings.keys) }
    public var pinCount: Int { leaseBindings.count + retentionBindings.count }

    fileprivate init(
        key: OnDemandMediaCacheKey,
        fileName: String,
        byteCount: Int64,
        createdAt: Date,
        lastAccessedAt: Date,
        leaseBindings: [UUID: OnDemandMediaCacheLeaseBinding],
        retentionBindings: [UUID: OnDemandMediaCacheRetention] = [:],
        integritySeal: OnDemandMediaCacheFileSeal? = nil
    ) {
        self.key = key
        self.fileName = fileName
        self.byteCount = byteCount
        self.createdAt = createdAt
        self.lastAccessedAt = lastAccessedAt
        self.leaseBindings = leaseBindings
        self.retentionBindings = retentionBindings
        self.integritySeal = integritySeal
    }

    private enum CodingKeys: String, CodingKey {
        case key, fileName, byteCount, createdAt, lastAccessedAt, leaseBindings
        case retentionBindings, integritySeal
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        key = try values.decode(OnDemandMediaCacheKey.self, forKey: .key)
        fileName = try values.decode(String.self, forKey: .fileName)
        byteCount = try values.decode(Int64.self, forKey: .byteCount)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        lastAccessedAt = try values.decode(Date.self, forKey: .lastAccessedAt)
        leaseBindings = try values.decode(
            [UUID: OnDemandMediaCacheLeaseBinding].self,
            forKey: .leaseBindings
        )
        retentionBindings = try values.decodeIfPresent(
            [UUID: OnDemandMediaCacheRetention].self,
            forKey: .retentionBindings
        ) ?? [:]
        integritySeal = try values.decodeIfPresent(
            OnDemandMediaCacheFileSeal.self,
            forKey: .integritySeal
        )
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

public struct OnDemandMediaCacheMaterialization: Sendable, Equatable {
    public let entry: OnDemandMediaCacheEntry
    public let reusedExactIdentity: Bool

    fileprivate init(entry: OnDemandMediaCacheEntry, reusedExactIdentity: Bool) {
        self.entry = entry
        self.reusedExactIdentity = reusedExactIdentity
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

    public static let currentVersion = 4
    public let root: URL
    public let quotaBytes: Int64
    public let minimumFreeSpaceReserveBytes: Int64
    public nonisolated let storageBudget: BootPayloadStorageBudget

    private let availableCapacity: @Sendable (URL) throws -> Int64?
    private let persistenceHook: @Sendable (OnDemandMediaCachePersistenceBoundary) throws -> Void
    private let integrityVerificationObserver: @Sendable (Int) -> Void
    private let storageOwnerID: String
    private var entries: [OnDemandMediaCacheKey: OnDemandMediaCacheEntry]
    private var reservations: [UUID: OnDemandMediaCacheReservation] = [:]
    private var revokedLeaseIDs: Set<UUID> = []
    private var verifiedSeals: [OnDemandMediaCacheKey: OnDemandMediaCacheFileSeal] = [:]
    private var storageHandlersRegistered = false
    private let stateURL: URL

    public init(
        root: URL,
        quotaBytes: Int64,
        minimumFreeSpaceReserveBytes: Int64 = 0,
        availableCapacity: @escaping @Sendable (URL) throws -> Int64? = OnDemandMediaCache.defaultAvailableCapacity,
        persistenceHook: @escaping @Sendable (OnDemandMediaCachePersistenceBoundary) throws -> Void = { _ in },
        storageBudget: BootPayloadStorageBudget? = nil,
        integrityVerificationObserver: @escaping @Sendable (Int) -> Void = { _ in }
    ) throws {
        guard root.isFileURL, root.path.hasPrefix("/"), quotaBytes > 0,
              minimumFreeSpaceReserveBytes >= 0 else {
            throw OnDemandMediaCacheError.invalid("The derived-cache root or quota is invalid.")
        }
        let canonicalRoot = root.standardizedFileURL
        try Self.createOrValidateDirectory(canonicalRoot)
        let stateURL = canonicalRoot.appendingPathComponent("state.json")
        var persisted = try Self.loadState(from: stateURL)
        if persisted.version == 2 {
            try Self.discardLegacyCacheArtifacts(root: canonicalRoot, state: persisted)
            persisted = PersistedState(
                version: Self.currentVersion,
                entries: [],
                reservations: [],
                revokedLeaseIDs: persisted.revokedLeaseIDs
            )
            try Self.persistState(
                stateURL: stateURL,
                entries: [:],
                reservations: [:],
                revokedLeaseIDs: Set(persisted.revokedLeaseIDs),
                persistenceHook: persistenceHook
            )
        }
        var restoredEntries = Dictionary(uniqueKeysWithValues: persisted.entries.map { ($0.key, $0) })
        var restoredReservations = Dictionary(uniqueKeysWithValues: persisted.reservations.map { ($0.reservationID, $0) })
        let restoredRevocations = Set(persisted.revokedLeaseIDs)
        let selectedStorageBudget = try storageBudget ?? BootPayloadStorageBudget(
            capacityRoot: canonicalRoot,
            configuredCeilingBytes: quotaBytes,
            minimumFreeSpaceReserveBytes: minimumFreeSpaceReserveBytes,
            availableCapacity: availableCapacity
        )
        let selectedStorageOwnerID = "media-cache:\(canonicalRoot.path)"
        let swept = Self.sweepExpired(
            now: Date(),
            entries: &restoredEntries,
            reservations: &restoredReservations
        )
        try Self.reconcileFiles(root: canonicalRoot, entries: restoredEntries)
        let storageCharges = try restoredEntries.values.map { entry in
            try BootPayloadStorageCharge(
                ownerID: selectedStorageOwnerID,
                chargeID: entry.key.storageIdentifier,
                kind: .mediaCache,
                physicalBytes: BootPayloadStorageBudget.allocatedByteCount(
                    of: canonicalRoot.appendingPathComponent(entry.fileName)
                ),
                lastAccessedAt: entry.lastAccessedAt,
                pinCount: entry.pinCount,
                isEvictable: entry.pinCount == 0
            )
        }
        try selectedStorageBudget.replaceCharges(
            ownerID: selectedStorageOwnerID,
            with: storageCharges
        )
        self.root = canonicalRoot
        self.quotaBytes = quotaBytes
        self.minimumFreeSpaceReserveBytes = minimumFreeSpaceReserveBytes
        self.availableCapacity = availableCapacity
        self.persistenceHook = persistenceHook
        self.integrityVerificationObserver = integrityVerificationObserver
        self.storageBudget = selectedStorageBudget
        self.storageOwnerID = selectedStorageOwnerID
        self.stateURL = stateURL
        self.entries = restoredEntries
        self.reservations = restoredReservations
        self.revokedLeaseIDs = restoredRevocations
        if swept || persisted.version != Self.currentVersion {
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
            if existing.key.generation != key.generation {
                guard lease.contentSHA256 == key.contentSHA256 else {
                    throw OnDemandMediaCacheError.invalid(
                        "Cross-generation cache reuse requires an exact lease content identity."
                    )
                }
            }
            try validateExistingEntryIntegrity(&existing)
            existing.leaseBindings[lease.leaseID] = OnDemandMediaCacheLeaseBinding(lease: lease)
            existing.lastAccessedAt = now
            entries[key] = existing
            try persist()
            updateStorageCharge(for: existing)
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
        if let available = try availableCapacity(root) {
            let (required, overflow) = byteCount.addingReportingOverflow(minimumFreeSpaceReserveBytes)
            guard !overflow, available >= required else {
                throw OnDemandMediaCacheError.insufficientDiskSpace
            }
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

    /// Retains an exact helper-owned cache object without consulting or
    /// reopening its original source. A process restart performs one lazy
    /// digest verification for this selected object; subsequent hot hits use
    /// the exact persisted/current file seal and read no payload bytes.
    public func retainIfPresent(
        key: OnDemandMediaCacheKey,
        byteCount: Int64,
        sessionID: UUID,
        lifetime: TimeInterval = 2 * 60 * 60,
        now: Date = Date()
    ) throws -> OnDemandMediaCacheHit? {
        guard byteCount > 0,
              sessionID != PXECoreContractIdentifiers.zeroUUID,
              lifetime >= 60,
              lifetime <= 2 * 60 * 60 else {
            throw OnDemandMediaCacheError.invalid(
                "The derived-cache retention request is invalid."
            )
        }
        try sweepExpiredIfNeeded(at: now)
        guard var entry = entries[key] else { return nil }
        guard entry.byteCount == byteCount else {
            throw OnDemandMediaCacheError.cacheCorrupt(
                "A cache identity was reused with a different size."
            )
        }
        try validateExistingEntryIntegrity(&entry)
        let retention = OnDemandMediaCacheRetention(
            sessionID: sessionID,
            expiresAt: now.addingTimeInterval(lifetime)
        )
        entry.retentionBindings[retention.id] = retention
        entry.lastAccessedAt = now
        entries[key] = entry
        try persist()
        updateStorageCharge(for: entry)
        return OnDemandMediaCacheHit(
            fileURL: root.appendingPathComponent(entry.fileName),
            entry: entry,
            retention: retention
        )
    }

    /// Obtains the shared physical-storage token before a cold caller opens or
    /// reads source media. The token accounts conservative copy fallback and
    /// may first evict an exact unpinned LRU artifact through its owner.
    public func preflightMaterialization(
        key: OnDemandMediaCacheKey,
        byteCount: Int64,
        now: Date = Date()
    ) async throws -> OnDemandMediaCacheStorageAdmission {
        guard byteCount > 0 else {
            throw OnDemandMediaCacheError.invalid(
                "The derived-cache preflight size is invalid."
            )
        }
        try ensureStorageHandlers()
        try sweepExpiredIfNeeded(at: now)
        try evictUnpinnedBytes(required: byteCount, now: now)
        let maximumPhysicalBytes = try Self.conservativePhysicalReservation(
            for: byteCount
        )
        let reservation = try await storageBudget.reserve(
            ownerID: storageOwnerID,
            chargeID: key.storageIdentifier,
            kind: .mediaCache,
            maximumPhysicalBytes: maximumPhysicalBytes,
            now: now
        )
        return OnDemandMediaCacheStorageAdmission(
            key: key,
            byteCount: byteCount,
            reservation: reservation
        )
    }

    public nonisolated func cancelStorageAdmission(
        _ admission: OnDemandMediaCacheStorageAdmission
    ) {
        storageBudget.cancel(admission.reservation)
    }

    /// Performs reservation and descriptor materialization as one actor-isolated
    /// transaction. Concurrent requests for the same exact key therefore copy
    /// at most once: the waiter reuses the committed entry after its digest is
    /// revalidated instead of racing a second reservation into the same path.
    @discardableResult
    public func materialize(
        key: OnDemandMediaCacheKey,
        sourceFile: FileHandle,
        lease: LibrarySourceLease,
        byteCount: Int64,
        storageAdmission proposedAdmission: OnDemandMediaCacheStorageAdmission? = nil,
        now: Date = Date()
    ) async throws -> OnDemandMediaCacheMaterialization {
        let admission: OnDemandMediaCacheStorageAdmission
        if let proposedAdmission {
            admission = proposedAdmission
        } else {
            admission = try await preflightMaterialization(
                key: key,
                byteCount: byteCount,
                now: now
            )
        }
        guard admission.key == key, admission.byteCount == byteCount else {
            storageBudget.cancel(admission.reservation)
            throw OnDemandMediaCacheError.invalid(
                "The derived-cache storage admission does not match the materialization."
            )
        }
        do {
            let reservation = try reserve(
                key: key,
                lease: lease,
                byteCount: byteCount,
                now: now
            )
            let entry = try commit(
                reservation,
                sourceFile: sourceFile,
                lease: lease,
                now: now
            )
            let physicalBytes = try BootPayloadStorageBudget.allocatedByteCount(
                of: root.appendingPathComponent(entry.fileName)
            )
            try storageBudget.commit(
                admission.reservation,
                actualPhysicalBytes: physicalBytes,
                lastAccessedAt: now,
                pinCount: entry.pinCount,
                isEvictable: entry.pinCount == 0
            )
            return OnDemandMediaCacheMaterialization(
                entry: entry,
                reusedExactIdentity: reservation.alreadyMaterialized
            )
        } catch {
            storageBudget.cancel(admission.reservation)
            throw error
        }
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
        let seal = try Self.fileSeal(
            at: destination,
            expectedByteCount: Int64(data.count)
        )
        let entry = OnDemandMediaCacheEntry(
            key: reservation.key,
            fileName: fileName,
            byteCount: Int64(data.count),
            createdAt: now,
            lastAccessedAt: now,
            leaseBindings: [lease.leaseID: OnDemandMediaCacheLeaseBinding(lease: lease)],
            integritySeal: seal
        )
        entries[reservation.key] = entry
        verifiedSeals[reservation.key] = seal
        try persist()
        updateStorageCharge(for: entry)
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
        let seal = try Self.fileSeal(
            at: destination,
            expectedByteCount: reservation.byteCount
        )
        let entry = OnDemandMediaCacheEntry(
            key: reservation.key,
            fileName: fileName,
            byteCount: reservation.byteCount,
            createdAt: now,
            lastAccessedAt: now,
            leaseBindings: [lease.leaseID: OnDemandMediaCacheLeaseBinding(lease: lease)],
            integritySeal: seal
        )
        entries[reservation.key] = entry
        verifiedSeals[reservation.key] = seal
        try persist()
        updateStorageCharge(for: entry)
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
            updateStorageCharge(for: entry)
        }
        reservations = reservations.filter { $0.value.leaseID != leaseID }
        try persist()
    }

    public func releaseRetention(
        _ retentionID: UUID,
        now: Date = Date()
    ) throws {
        guard retentionID != PXECoreContractIdentifiers.zeroUUID else {
            throw OnDemandMediaCacheError.invalid(
                "The cache retention identity is invalid."
            )
        }
        for key in entries.keys {
            guard var entry = entries[key],
                  entry.retentionBindings.removeValue(forKey: retentionID) != nil else {
                continue
            }
            entry.lastAccessedAt = now
            entries[key] = entry
            updateStorageCharge(for: entry)
        }
        try persist()
    }

    public func releaseSession(sessionID: UUID, now: Date = Date()) throws {
        guard sessionID != PXECoreContractIdentifiers.zeroUUID else {
            throw OnDemandMediaCacheError.invalid("The source session identity is invalid.")
        }
        for key in entries.keys {
            guard var entry = entries[key] else { continue }
            entry.leaseBindings = entry.leaseBindings.filter { $0.value.sessionID != sessionID }
            entry.retentionBindings = entry.retentionBindings.filter {
                $0.value.sessionID != sessionID
            }
            entries[key] = entry
            updateStorageCharge(for: entry)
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
            updateStorageCharge(for: entry)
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
            guard entry.pinCount == 0 else {
                pinned += 1
                continue
            }
            entries.removeValue(forKey: key)
            verifiedSeals.removeValue(forKey: key)
            storageBudget.releaseCharge(
                ownerID: storageOwnerID,
                chargeID: key.storageIdentifier
            )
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
        for entry in entries.values { updateStorageCharge(for: entry) }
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
            let retainedCacheBindings = entry.retentionBindings.filter {
                $0.value.expiresAt > now
            }
            guard retained.count != entry.leaseBindings.count
                    || retainedCacheBindings.count != entry.retentionBindings.count else {
                continue
            }
            entry.leaseBindings = retained
            entry.retentionBindings = retainedCacheBindings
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

    /// Reopen is metadata-only so daemon start never hashes every cached ISO.
    /// The first selected object is digested once; exact same-runtime seal hits
    /// then avoid all payload reads until filesystem identity metadata drifts.
    private func validateExistingEntryIntegrity(
        _ entry: inout OnDemandMediaCacheEntry
    ) throws {
        let fileURL = root.appendingPathComponent(entry.fileName)
        try Self.validateEntryPath(fileURL, root: root)
        try Self.validateRegularFile(fileURL)
        let descriptor = open(fileURL.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            throw OnDemandMediaCacheError.cacheCorrupt("A derived-cache entry could not be opened safely.")
        }
        defer { close(descriptor) }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_nlink == 1,
              metadata.st_size == entry.byteCount else {
            throw OnDemandMediaCacheError.cacheCorrupt("A derived-cache entry changed size or type.")
        }
        let currentSeal = OnDemandMediaCacheFileSeal(metadata: metadata)
        if entry.integritySeal == currentSeal,
           verifiedSeals[entry.key] == currentSeal {
            return
        }
        guard lseek(descriptor, 0, SEEK_SET) == 0 else {
            throw OnDemandMediaCacheError.cacheCorrupt(
                "A derived-cache entry could not be positioned for verification."
            )
        }
        var hasher = SHA256()
        var buffer = [UInt8](repeating: 0, count: 4 * 1_024 * 1_024)
        while true {
            let count = buffer.withUnsafeMutableBytes { bytes in
                Darwin.read(descriptor, bytes.baseAddress, bytes.count)
            }
            if count == 0 { break }
            guard count > 0 else {
                if errno == EINTR { continue }
                throw OnDemandMediaCacheError.cacheCorrupt("A derived-cache entry could not be verified.")
            }
            integrityVerificationObserver(count)
            buffer.withUnsafeBytes { bytes in
                hasher.update(bufferPointer: UnsafeRawBufferPointer(rebasing: bytes.prefix(count)))
            }
        }
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        guard digest == entry.key.contentSHA256 else {
            throw OnDemandMediaCacheError.cacheCorrupt("A derived-cache entry failed its exact identity check.")
        }
        entry.integritySeal = currentSeal
        verifiedSeals[entry.key] = currentSeal
    }

    private func ensureStorageHandlers() throws {
        guard !storageHandlersRegistered else { return }
        try storageBudget.registerEvictor(ownerID: storageOwnerID) { [weak self] chargeID in
            guard let self else { return false }
            return await self.evictStorageCharge(chargeID)
        }
        try storageBudget.registerCommittedValidator(
            ownerID: storageOwnerID
        ) { [weak self] chargeID, kind in
            guard let self else { return false }
            return await self.validateCommittedStorageCharge(
                chargeID,
                kind: kind
            )
        }
        storageHandlersRegistered = true
    }

    private func validateCommittedStorageCharge(
        _ chargeID: String,
        kind: BootPayloadStorageKind
    ) -> Bool {
        guard kind == .mediaCache,
              let key = entries.keys.first(where: {
                  $0.storageIdentifier == chargeID
              }),
              var entry = entries[key] else {
            return false
        }
        do {
            try validateExistingEntryIntegrity(&entry)
            entries[key] = entry
            try persist()
            updateStorageCharge(for: entry)
            return true
        } catch {
            return false
        }
    }

    private func evictStorageCharge(_ chargeID: String) -> Bool {
        guard let key = entries.keys.first(where: {
            $0.storageIdentifier == chargeID
        }), let entry = entries[key], entry.pinCount == 0 else {
            return false
        }
        let fileURL = root.appendingPathComponent(entry.fileName)
        do {
            try Self.validateEntryPath(fileURL, root: root)
            try Self.validateRegularFile(fileURL)
            try FileManager.default.removeItem(at: fileURL)
            entries.removeValue(forKey: key)
            verifiedSeals.removeValue(forKey: key)
            try persist()
            return true
        } catch {
            return false
        }
    }

    private func updateStorageCharge(for entry: OnDemandMediaCacheEntry) {
        let fileURL = root.appendingPathComponent(entry.fileName)
        let physicalBytes = (try? BootPayloadStorageBudget.allocatedByteCount(of: fileURL))
            ?? ((try? Self.conservativePhysicalReservation(for: entry.byteCount))
                ?? entry.byteCount)
        guard let charge = try? BootPayloadStorageCharge(
            ownerID: storageOwnerID,
            chargeID: entry.key.storageIdentifier,
            kind: .mediaCache,
            physicalBytes: physicalBytes,
            lastAccessedAt: entry.lastAccessedAt,
            pinCount: entry.pinCount,
            isEvictable: entry.pinCount == 0
        ) else { return }
        storageBudget.upsertCharge(charge)
    }

    private func evictUnpinnedBytes(required: Int64, now: Date) throws {
        var used = entries.values.reduce(Int64(0)) { $0 + $1.byteCount }
        guard used + required > quotaBytes else { return }
        let candidates = entries.values
            .filter { $0.pinCount == 0 }
            .sorted { $0.lastAccessedAt < $1.lastAccessedAt }
        for entry in candidates where used + required > quotaBytes {
            entries.removeValue(forKey: entry.key)
            verifiedSeals.removeValue(forKey: entry.key)
            storageBudget.releaseCharge(
                ownerID: storageOwnerID,
                chargeID: entry.key.storageIdentifier
            )
            used -= entry.byteCount
            let fileURL = root.appendingPathComponent(entry.fileName)
            try Self.validateEntryPath(fileURL, root: root)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try Self.validateRegularFile(fileURL)
                try FileManager.default.removeItem(at: fileURL)
            }
        }
    }

    private static func conservativePhysicalReservation(
        for logicalByteCount: Int64
    ) throws -> Int64 {
        guard logicalByteCount > 0 else {
            throw OnDemandMediaCacheError.invalid(
                "The derived-cache physical reservation is invalid."
            )
        }
        let block: Int64 = 4_096
        let (adjusted, overflow) = logicalByteCount.addingReportingOverflow(block - 1)
        guard !overflow else { throw OnDemandMediaCacheError.quotaExceeded }
        return (adjusted / block) * block
    }

    private static func fileSeal(
        at url: URL,
        expectedByteCount: Int64
    ) throws -> OnDemandMediaCacheFileSeal {
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == geteuid(),
              metadata.st_nlink == 1,
              metadata.st_size == expectedByteCount,
              metadata.st_mode & mode_t(0o022) == 0 else {
            throw OnDemandMediaCacheError.cacheCorrupt(
                "A derived-cache entry could not be sealed safely."
            )
        }
        return OnDemandMediaCacheFileSeal(metadata: metadata)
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
        guard state.version == currentVersion || state.version == 3 || state.version == 2 else {
            throw OnDemandMediaCacheError.cacheCorrupt("The derived-cache state version is unsupported.")
        }
        return state
    }

    /// Version 2 included mutable source revision in artifact names. The
    /// namespace is helper-owned and rebuildable, so migration invalidates it
    /// in place after proving every removed item has the exact managed form.
    private static func discardLegacyCacheArtifacts(
        root: URL,
        state: PersistedState
    ) throws {
        let expectedFiles = Set(state.entries.map {
            "entry-\($0.key.legacyStorageName).bin"
        })
        for entry in state.entries {
            guard entry.fileName == "entry-\(entry.key.legacyStorageName).bin" else {
                throw OnDemandMediaCacheError.cacheCorrupt(
                    "A legacy derived-cache entry name does not match its identity."
                )
            }
        }
        for item in try FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: nil
        ) {
            let name = item.lastPathComponent
            if name == "state.json" {
                try validateRegularFile(item)
                continue
            }
            guard expectedFiles.contains(name) || isManagedTemporaryName(name) else {
                throw OnDemandMediaCacheError.cacheCorrupt(
                    "An unexpected item exists in the legacy derived-cache root."
                )
            }
            try validateRegularFile(item)
            try FileManager.default.removeItem(at: item)
        }
        try synchronize(directory: root)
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
