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
    public var byteCount: Int64
    public var expiresAt: Date
    public var alreadyMaterialized: Bool

    fileprivate init(
        reservationID: UUID = UUID(),
        key: OnDemandMediaCacheKey,
        leaseID: UUID,
        byteCount: Int64,
        expiresAt: Date,
        alreadyMaterialized: Bool
    ) {
        self.reservationID = reservationID
        self.key = key
        self.leaseID = leaseID
        self.byteCount = byteCount
        self.expiresAt = expiresAt
        self.alreadyMaterialized = alreadyMaterialized
    }
}

public struct OnDemandMediaCacheEntry: Codable, Hashable, Sendable {
    public var key: OnDemandMediaCacheKey
    public var fileName: String
    public var byteCount: Int64
    public var createdAt: Date
    public var lastAccessedAt: Date
    public var leaseIDs: Set<UUID>

    fileprivate init(
        key: OnDemandMediaCacheKey,
        fileName: String,
        byteCount: Int64,
        createdAt: Date,
        lastAccessedAt: Date,
        leaseIDs: Set<UUID>
    ) {
        self.key = key
        self.fileName = fileName
        self.byteCount = byteCount
        self.createdAt = createdAt
        self.lastAccessedAt = lastAccessedAt
        self.leaseIDs = leaseIDs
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
/// The actor serializes reservations and commits. Its journal is intentionally
/// separate from the user source and is replayed on construction. A pending
/// reservation never becomes a usable artifact; unreferenced files are removed
/// only from this exact managed root.
public actor OnDemandMediaCache {
    private enum JournalKind: String, Codable {
        case committed
        case released
        case revoked
        case removed
    }

    private struct JournalEvent: Codable {
        var kind: JournalKind
        var entry: OnDemandMediaCacheEntry?
        var key: OnDemandMediaCacheKey?
        var leaseID: UUID?
        var date: Date
    }

    private struct PersistedState: Codable {
        var version: Int
        var entries: [OnDemandMediaCacheEntry]
    }

    public static let currentVersion = 1
    public let root: URL
    public let quotaBytes: Int64

    private let availableCapacity: @Sendable (URL) throws -> Int64?
    private var entries: [OnDemandMediaCacheKey: OnDemandMediaCacheEntry]
    private var reservations: [UUID: OnDemandMediaCacheReservation] = [:]
    private var revokedLeaseIDs: Set<UUID> = []
    private var journal: [JournalEvent]
    private let stateURL: URL
    private let journalURL: URL

    public init(
        root: URL,
        quotaBytes: Int64,
        availableCapacity: @escaping @Sendable (URL) throws -> Int64? = OnDemandMediaCache.defaultAvailableCapacity
    ) throws {
        guard root.isFileURL, root.path.hasPrefix("/"), quotaBytes > 0 else {
            throw OnDemandMediaCacheError.invalid("The derived-cache root or quota is invalid.")
        }
        let canonicalRoot = root.standardizedFileURL
        try Self.createOrValidateDirectory(canonicalRoot)
        let stateURL = canonicalRoot.appendingPathComponent("state.json")
        let journalURL = canonicalRoot.appendingPathComponent("journal.json")
        self.root = canonicalRoot
        self.quotaBytes = quotaBytes
        self.availableCapacity = availableCapacity
        self.stateURL = stateURL
        self.journalURL = journalURL
        self.entries = try Self.loadState(from: stateURL)
        self.journal = try Self.loadJournal(from: journalURL)
        for event in journal {
            Self.apply(event, to: &self.entries, revokedLeaseIDs: &self.revokedLeaseIDs)
        }
        self.journal.removeAll(keepingCapacity: true)
        try Self.reconcileFiles(root: canonicalRoot, entries: self.entries)
        try Self.persistState(
            stateURL: stateURL,
            journalURL: journalURL,
            entries: self.entries,
            journal: []
        )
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
        try validate(lease: lease, key: key, now: now)
        guard byteCount > 0 else {
            throw OnDemandMediaCacheError.invalid("The derived-cache reservation size is invalid.")
        }
        if var existing = entries[key] {
            guard existing.byteCount == byteCount else {
                throw OnDemandMediaCacheError.cacheCorrupt("A cache identity was reused with a different size.")
            }
            existing.leaseIDs.insert(lease.leaseID)
            existing.lastAccessedAt = now
            entries[key] = existing
            try persist()
            return OnDemandMediaCacheReservation(
                key: key,
                leaseID: lease.leaseID,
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
        try validate(lease: lease, key: reservation.key, now: now)
        guard reservation.leaseID == lease.leaseID,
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
            leaseIDs: [lease.leaseID]
        )
        entries[reservation.key] = entry
        journal.append(JournalEvent(kind: .committed, entry: entry, key: nil, leaseID: nil, date: now))
        try persist()
        return entry
    }

    public func read(
        key: OnDemandMediaCacheKey,
        lease: LibrarySourceLease,
        now: Date = Date()
    ) throws -> Data {
        try validate(lease: lease, key: key, now: now)
        guard var entry = entries[key], entry.leaseIDs.contains(lease.leaseID) else {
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
            guard var entry = entries[key], entry.leaseIDs.remove(leaseID) != nil else { continue }
            entries[key] = entry
            journal.append(JournalEvent(kind: .released, entry: nil, key: key, leaseID: leaseID, date: now))
        }
        reservations = reservations.filter { $0.value.leaseID != leaseID }
        try persist()
    }

    public func revoke(leaseID: UUID, now: Date = Date()) throws {
        guard leaseID != PXECoreContractIdentifiers.zeroUUID else {
            throw OnDemandMediaCacheError.invalid("The source lease identity is invalid.")
        }
        revokedLeaseIDs.insert(leaseID)
        try release(leaseID: leaseID, now: now)
        journal.append(JournalEvent(kind: .revoked, entry: nil, key: nil, leaseID: leaseID, date: now))
        try persist()
    }

    public func prune(sourceID: UUID, now: Date = Date()) throws -> OnDemandMediaCachePruneResult {
        guard sourceID != PXECoreContractIdentifiers.zeroUUID else {
            throw OnDemandMediaCacheError.invalid("The source identity is invalid.")
        }
        var removedEntries = 0
        var removedBytes: Int64 = 0
        var pinned = 0
        for key in Array(entries.keys) where key.sourceID == sourceID {
            guard let entry = entries[key] else { continue }
            guard entry.leaseIDs.isEmpty else {
                pinned += 1
                continue
            }
            entries.removeValue(forKey: key)
            removedEntries += 1
            removedBytes += entry.byteCount
            journal.append(JournalEvent(kind: .removed, entry: nil, key: key, leaseID: nil, date: now))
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
            .filter { $0.leaseIDs.isEmpty }
            .sorted { $0.lastAccessedAt < $1.lastAccessedAt }
        for entry in candidates where used + required > quotaBytes {
            entries.removeValue(forKey: entry.key)
            used -= entry.byteCount
            journal.append(JournalEvent(kind: .removed, entry: nil, key: entry.key, leaseID: nil, date: now))
            let fileURL = root.appendingPathComponent(entry.fileName)
            try Self.validateEntryPath(fileURL, root: root)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try Self.validateRegularFile(fileURL)
                try FileManager.default.removeItem(at: fileURL)
            }
        }
    }

    private func persist() throws {
        let normalizedJournal = journal.count > 512 ? [] : journal
        if normalizedJournal.isEmpty { journal.removeAll(keepingCapacity: true) }
        try Self.persistState(
            stateURL: stateURL,
            journalURL: journalURL,
            entries: entries,
            journal: normalizedJournal
        )
    }

    public static func defaultAvailableCapacity(at url: URL) throws -> Int64? {
        try url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
    }

    private static func loadState(from url: URL) throws -> [OnDemandMediaCacheKey: OnDemandMediaCacheEntry] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let state = try decoder.decode(PersistedState.self, from: Data(contentsOf: url))
        guard state.version == currentVersion else {
            throw OnDemandMediaCacheError.cacheCorrupt("The derived-cache state version is unsupported.")
        }
        return Dictionary(uniqueKeysWithValues: state.entries.map { ($0.key, $0) })
    }

    private static func loadJournal(from url: URL) throws -> [JournalEvent] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([JournalEvent].self, from: Data(contentsOf: url))
    }

    private static func apply(
        _ event: JournalEvent,
        to entries: inout [OnDemandMediaCacheKey: OnDemandMediaCacheEntry],
        revokedLeaseIDs: inout Set<UUID>
    ) {
        switch event.kind {
        case .committed:
            if let entry = event.entry { entries[entry.key] = entry }
        case .released:
            guard let key = event.key, let leaseID = event.leaseID, var entry = entries[key] else { return }
            entry.leaseIDs.remove(leaseID)
            entries[key] = entry
        case .revoked:
            if let leaseID = event.leaseID { revokedLeaseIDs.insert(leaseID) }
        case .removed:
            if let key = event.key { entries.removeValue(forKey: key) }
        }
    }

    private static func persistState(
        stateURL: URL,
        journalURL: URL,
        entries: [OnDemandMediaCacheKey: OnDemandMediaCacheEntry],
        journal: [JournalEvent]
    ) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let state = PersistedState(version: currentVersion, entries: entries.values.sorted { $0.fileName < $1.fileName })
        try writeAtomically(try encoder.encode(state), to: stateURL)
        try writeAtomically(try encoder.encode(journal), to: journalURL)
    }

    private static func writeAtomically(_ data: Data, to destination: URL) throws {
        let temporary = destination.deletingLastPathComponent()
            .appendingPathComponent(temporaryFileName(for: destination))
        do {
            try data.write(to: temporary, options: [.atomic])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
            if FileManager.default.fileExists(atPath: destination.path) {
                try validateRegularFile(destination)
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: temporary, to: destination)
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
              canonical.lastPathComponent.hasPrefix("entry-") || canonical.lastPathComponent == "state.json"
                  || canonical.lastPathComponent == "journal.json" else {
            throw OnDemandMediaCacheError.cacheCorrupt("A derived-cache path escaped its managed root.")
        }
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
        let allowed = Set(entries.values.map(\.fileName) + ["state.json", "journal.json"])
        for item in try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            guard allowed.contains(item.lastPathComponent) || item.lastPathComponent.hasPrefix(".") else {
                throw OnDemandMediaCacheError.cacheCorrupt("An unexpected item exists in the derived-cache root.")
            }
            if item.lastPathComponent.hasPrefix("entry-") {
                if !allowed.contains(item.lastPathComponent) {
                    try validateRegularFile(item)
                    try FileManager.default.removeItem(at: item)
                }
            }
        }
    }

    private static func synchronize(directory: URL) throws {
        let descriptor = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else { throw OnDemandMediaCacheError.cacheCorrupt("The derived-cache directory could not be opened.") }
        defer { close(descriptor) }
        guard fsync(descriptor) == 0 else { throw OnDemandMediaCacheError.cacheCorrupt("The derived-cache directory could not be synchronized.") }
    }
}
