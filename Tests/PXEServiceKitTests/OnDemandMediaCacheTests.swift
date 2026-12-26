import CryptoKit
import Foundation
import Testing
@testable import PXECore
@testable import PXEServiceKit

private enum CachePersistenceTestError: Error, Equatable {
    case interrupted
}

private final class PersistenceFaultPlan: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: OnDemandMediaCachePersistenceBoundary?

    func failNext(_ boundary: OnDemandMediaCachePersistenceBoundary) {
        lock.lock()
        pending = boundary
        lock.unlock()
    }

    func hook(_ boundary: OnDemandMediaCachePersistenceBoundary) throws {
        lock.lock()
        defer { lock.unlock() }
        guard pending == boundary else { return }
        pending = nil
        throw CachePersistenceTestError.interrupted
    }
}

private final class IntegrityReadCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func add(_ count: Int) { lock.withLock { value += count } }
    func snapshot() -> Int { lock.withLock { value } }
}

struct OnDemandMediaCacheTests {
    @Test("selected cache object hashes once after restart and hot hits read no payload bytes")
    func sealBackedHotHit() async throws {
        let root = try makeCacheDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let bytes = Data(repeating: 0x6B, count: 256 * 1_024)
        var lease = try leaseFixture(
            byteCount: Int64(bytes.count),
            observationID: UUID()
        )
        let key = try cacheKey(
            for: bytes,
            sourceID: lease.sourceID,
            generation: lease.generation
        )
        lease.contentSHA256 = key.contentSHA256
        let initial = try OnDemandMediaCache(root: root, quotaBytes: 2 * 1_024 * 1_024)
        let reservation = try await initial.reserve(
            key: key,
            lease: lease,
            byteCount: Int64(bytes.count)
        )
        _ = try await initial.commit(reservation, data: bytes, lease: lease)
        let hot = try #require(try await initial.retainIfPresent(
            key: key,
            byteCount: Int64(bytes.count),
            sessionID: UUID()
        ))
        try await initial.releaseRetention(hot.retention.id)

        let counter = IntegrityReadCounter()
        let reopened = try OnDemandMediaCache(
            root: root,
            quotaBytes: 2 * 1_024 * 1_024,
            integrityVerificationObserver: { counter.add($0) }
        )
        let first = try #require(try await reopened.retainIfPresent(
            key: key,
            byteCount: Int64(bytes.count),
            sessionID: UUID()
        ))
        #expect(counter.snapshot() == bytes.count)
        let second = try #require(try await reopened.retainIfPresent(
            key: key,
            byteCount: Int64(bytes.count),
            sessionID: UUID()
        ))
        #expect(counter.snapshot() == bytes.count)
        try await reopened.releaseRetention(first.retention.id)
        try await reopened.releaseRetention(second.retention.id)

        let descriptor = open(first.fileURL.path, O_WRONLY | O_CLOEXEC | O_NOFOLLOW)
        #expect(descriptor >= 0)
        if descriptor >= 0 {
            _ = pwrite(descriptor, [UInt8(0x00)], 1, 0)
            close(descriptor)
        }
        await #expect(throws: OnDemandMediaCacheError.self) {
            try await reopened.retainIfPresent(
                key: key,
                byteCount: Int64(bytes.count),
                sessionID: UUID()
            )
        }
    }

    @Test("bounded derived cache commits, reads, and reopens its checkpoint")
    func commitReadAndReplay() async throws {
        let root = try makeCacheDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let bytes = Data("derived-boot-script".utf8)
        let lease = try leaseFixture(byteCount: Int64(bytes.count), observationID: UUID())
        let key = try cacheKey(for: bytes, sourceID: lease.sourceID, generation: lease.generation)
        let cache = try OnDemandMediaCache(root: root, quotaBytes: 1_024 * 1_024)
        let reservation = try await cache.reserve(
            key: key,
            lease: lease,
            byteCount: Int64(bytes.count),
            now: lease.issuedAt.addingTimeInterval(1)
        )
        _ = try await cache.commit(
            reservation,
            data: bytes,
            lease: lease,
            now: lease.issuedAt.addingTimeInterval(2)
        )
        #expect(try await cache.read(
            key: key,
            lease: lease,
            now: lease.issuedAt.addingTimeInterval(3)
        ) == bytes)

        let releasedBytes = Data("released-derived-asset".utf8)
        let releasedLease = try leaseFixture(
            byteCount: Int64(releasedBytes.count),
            observationID: UUID()
        )
        let releasedKey = try cacheKey(
            for: releasedBytes,
            sourceID: releasedLease.sourceID,
            generation: releasedLease.generation,
            path: "released.iso"
        )
        let releasedReservation = try await cache.reserve(
            key: releasedKey,
            lease: releasedLease,
            byteCount: Int64(releasedBytes.count),
            now: releasedLease.issuedAt
        )
        _ = try await cache.commit(
            releasedReservation,
            data: releasedBytes,
            lease: releasedLease,
            now: releasedLease.issuedAt.addingTimeInterval(1)
        )
        try await cache.release(
            leaseID: releasedLease.leaseID,
            now: releasedLease.issuedAt.addingTimeInterval(2)
        )

        let revokedBytes = Data("revoked-derived-asset".utf8)
        let revokedLease = try leaseFixture(
            byteCount: Int64(revokedBytes.count),
            observationID: UUID()
        )
        let revokedKey = try cacheKey(
            for: revokedBytes,
            sourceID: revokedLease.sourceID,
            generation: revokedLease.generation,
            path: "revoked.iso"
        )
        let revokedReservation = try await cache.reserve(
            key: revokedKey,
            lease: revokedLease,
            byteCount: Int64(revokedBytes.count),
            now: revokedLease.issuedAt
        )
        _ = try await cache.commit(
            revokedReservation,
            data: revokedBytes,
            lease: revokedLease,
            now: revokedLease.issuedAt.addingTimeInterval(1)
        )
        try await cache.revoke(
            leaseID: revokedLease.leaseID,
            now: revokedLease.issuedAt.addingTimeInterval(2)
        )

        let reopened = try OnDemandMediaCache(root: root, quotaBytes: 1_024 * 1_024)
        #expect(try await reopened.read(
            key: key,
            lease: lease,
            now: lease.issuedAt.addingTimeInterval(4)
        ) == bytes)
        let releasedError = await #expect(throws: OnDemandMediaCacheError.self) {
            try await reopened.read(
                key: releasedKey,
                lease: releasedLease,
                now: releasedLease.issuedAt.addingTimeInterval(3)
            )
        }
        #expect(releasedError == .invalid("The derived-cache entry is not pinned to this lease."))
        let revokedError = await #expect(throws: OnDemandMediaCacheError.self) {
            try await reopened.read(
                key: revokedKey,
                lease: revokedLease,
                now: revokedLease.issuedAt.addingTimeInterval(3)
            )
        }
        #expect(revokedError == .leaseRevoked)
        for index in 0..<520 {
            try await reopened.release(
                leaseID: revokedLease.leaseID,
                now: revokedLease.issuedAt.addingTimeInterval(TimeInterval(10 + index))
            )
        }
        let secondReopen = try OnDemandMediaCache(root: root, quotaBytes: 1_024 * 1_024)
        let thirdReopen = try OnDemandMediaCache(root: root, quotaBytes: 1_024 * 1_024)
        let secondReopenError = await #expect(throws: OnDemandMediaCacheError.self) {
            try await secondReopen.read(
                key: revokedKey,
                lease: revokedLease,
                now: revokedLease.issuedAt.addingTimeInterval(600)
            )
        }
        #expect(secondReopenError == .leaseRevoked)
        let thirdReopenError = await #expect(throws: OnDemandMediaCacheError.self) {
            try await thirdReopen.read(
                key: revokedKey,
                lease: revokedLease,
                now: revokedLease.issuedAt.addingTimeInterval(601)
            )
        }
        #expect(thirdReopenError == .leaseRevoked)
        #expect((await reopened.snapshot()).count == 3)
    }

    @Test("descriptor-backed commit streams a read-only source into the owned cache")
    func descriptorBackedCommit() async throws {
        let root = try makeCacheDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let bytes = Data(repeating: 0x5A, count: 128 * 1_024)
        let source = root.deletingLastPathComponent().appendingPathComponent("source-\(UUID().uuidString).iso")
        defer { try? FileManager.default.removeItem(at: source) }
        try bytes.write(to: source)
        let lease = try leaseFixture(byteCount: Int64(bytes.count), observationID: UUID())
        let key = try cacheKey(for: bytes, sourceID: lease.sourceID, generation: lease.generation)
        let cache = try OnDemandMediaCache(root: root.appendingPathComponent("cache", isDirectory: true), quotaBytes: Int64(bytes.count) * 2)
        let reservation = try await cache.reserve(key: key, lease: lease, byteCount: Int64(bytes.count), now: lease.issuedAt)
        let sourceHandle = try FileHandle(forReadingFrom: source)
        defer { try? sourceHandle.close() }
        let entry = try await cache.commit(
            reservation,
            sourceFile: sourceHandle,
            lease: lease,
            now: lease.issuedAt.addingTimeInterval(1)
        )
        #expect(entry.byteCount == Int64(bytes.count))
        #expect(try await cache.read(key: key, lease: lease, now: lease.issuedAt.addingTimeInterval(2)) == bytes)
        #expect(try Data(contentsOf: source) == bytes)

        let writableKey = try cacheKey(
            for: bytes,
            sourceID: lease.sourceID,
            generation: lease.generation,
            path: "writable-source.iso"
        )
        let writableReservation = try await cache.reserve(
            key: writableKey,
            lease: lease,
            byteCount: Int64(bytes.count),
            now: lease.issuedAt.addingTimeInterval(3)
        )
        let writableHandle = try FileHandle(forWritingTo: source)
        defer { try? writableHandle.close() }
        await #expect(throws: OnDemandMediaCacheError.self) {
            try await cache.commit(
                writableReservation,
                sourceFile: writableHandle,
                lease: lease,
                now: lease.issuedAt.addingTimeInterval(4)
            )
        }
    }

    @Test("managed-library publication wrapper releases and prunes only owned cache bytes")
    func managedLibraryPublicationWrapperLifecycle() async throws {
        let root = try makeCacheDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let libraryRoot = root.appendingPathComponent("Library", isDirectory: true)
        let storage = try DeterministicManagedLibraryStorage(root: libraryRoot)
        let library = try storage.makeLibrary()
        #expect(library.bootPayloadStorageBudget === storage.budget)
        #expect(storage.budget.minimumFreeSpaceReserveBytes == BootPayloadStorageBudget.defaultMinimumFreeSpaceReserveBytes)
        let imagesDirectory = await library.imagesDirectory
        let bytes = Data("managed-publication-source".utf8)
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let imageID = UUID()
        let storedFilename = "\(imageID.uuidString).iso"
        try bytes.write(to: imagesDirectory.appendingPathComponent(storedFilename))
        var lease = try leaseFixture(byteCount: Int64(bytes.count), observationID: UUID())
        lease.contentSHA256 = digest
        let image = ManagedBootImage(
            id: imageID,
            originalFilename: storedFilename,
            storedFilename: storedFilename,
            byteCount: Int64(bytes.count),
            sha256: digest,
            importedAt: lease.issuedAt,
            classification: .unknown,
            state: .actionRequired
        )
        let projectedURL = try await library.preparePublicationSourceFile(image: image, lease: lease)
        #expect(try Data(contentsOf: projectedURL) == bytes)
        #expect(projectedURL.path.hasPrefix(library.sourceCacheDirectory.path + "/"))
        try await library.releaseSourceLease(lease.leaseID)
        let prune = try await library.pruneLibrarySourceDerivedCache(
            .init(sourceID: lease.sourceID, expectedSourceRevision: lease.sourceRevision),
            commandID: UUID()
        )
        #expect(prune.prunedByteCount >= Int64(bytes.count))
        #expect(!FileManager.default.fileExists(atPath: projectedURL.path))
        #expect(try Data(contentsOf: imagesDirectory.appendingPathComponent(storedFilename)) == bytes)
    }

    @Test("an injected storage budget cannot charge a different managed library root")
    func managedLibraryRejectsWrongBudgetRoot() throws {
        let root = try makeCacheDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let libraryRoot = root.appendingPathComponent("Library", isDirectory: true)
        let storage = try DeterministicManagedLibraryStorage(
            root: root.appendingPathComponent("OtherLibrary", isDirectory: true)
        )

        #expect(throws: ServiceError.self) {
            _ = try ManagedLibrary(
                root: libraryRoot, mounter: nil,
                availableCapacity: DeterministicManagedLibraryStorage.availableCapacity,
                storageBudget: storage.budget
            )
        }
        #expect(!FileManager.default.fileExists(atPath: libraryRoot.path))
    }

    @Test("the unchanged default free-space floor rejects even one new byte at exactly 10 GiB")
    func defaultReserveBoundaryFailsClosed() async throws {
        let root = try makeCacheDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let budget = try BootPayloadStorageBudget(
            capacityRoot: root,
            availableCapacity: { _ in BootPayloadStorageBudget.defaultMinimumFreeSpaceReserveBytes }
        )

        let error = await #expect(throws: BootPayloadStorageBudgetError.self) {
            try await budget.reserve(
                ownerID: "cache", chargeID: "default-reserve-boundary",
                kind: .mediaCache, maximumPhysicalBytes: 1
            )
        }

        #expect(error == .capacityExceeded)
    }

    @Test("cache rejects tampered bytes and enforces release and revocation")
    func tamperReleaseAndRevoke() async throws {
        let root = try makeCacheDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let bytes = Data("derived-asset".utf8)
        let lease = try leaseFixture(byteCount: Int64(bytes.count), observationID: UUID())
        let key = try cacheKey(for: bytes, sourceID: lease.sourceID, generation: lease.generation)
        let cache = try OnDemandMediaCache(root: root, quotaBytes: 1_024 * 1_024)
        let reservation = try await cache.reserve(key: key, lease: lease, byteCount: Int64(bytes.count), now: lease.issuedAt)
        let entry = try await cache.commit(reservation, data: bytes, lease: lease, now: lease.issuedAt.addingTimeInterval(1))
        try Data("tampered".utf8).write(to: root.appendingPathComponent(entry.fileName))
        await #expect(throws: OnDemandMediaCacheError.self) {
            try await cache.read(key: key, lease: lease, now: lease.issuedAt.addingTimeInterval(2))
        }

        try await cache.release(leaseID: lease.leaseID, now: lease.issuedAt.addingTimeInterval(3))
        await #expect(throws: OnDemandMediaCacheError.self) {
            try await cache.read(key: key, lease: lease, now: lease.issuedAt.addingTimeInterval(4))
        }

        let secondBytes = Data("second".utf8)
        let secondLease = try leaseFixture(byteCount: Int64(secondBytes.count), observationID: UUID())
        let secondKey = try cacheKey(for: secondBytes, sourceID: secondLease.sourceID, generation: secondLease.generation)
        let secondReservation = try await cache.reserve(key: secondKey, lease: secondLease, byteCount: Int64(secondBytes.count), now: secondLease.issuedAt)
        _ = try await cache.commit(secondReservation, data: secondBytes, lease: secondLease, now: secondLease.issuedAt.addingTimeInterval(1))
        try await cache.revoke(leaseID: secondLease.leaseID, now: secondLease.issuedAt.addingTimeInterval(2))
        await #expect(throws: OnDemandMediaCacheError.self) {
            try await cache.read(key: secondKey, lease: secondLease, now: secondLease.issuedAt.addingTimeInterval(3))
        }
    }

    @Test("cache quota evicts only unpinned least-recently-used entries")
    func quotaAndLRU() async throws {
        let root = try makeCacheDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let first = Data("1234".utf8)
        let second = Data("5678".utf8)
        let firstLease = try leaseFixture(byteCount: 4, observationID: UUID(), generation: 1)
        let secondLease = try leaseFixture(byteCount: 4, observationID: UUID(), generation: 1)
        let firstKey = try cacheKey(for: first, sourceID: firstLease.sourceID, generation: 1, path: "a.bin")
        let secondKey = try cacheKey(for: second, sourceID: secondLease.sourceID, generation: 1, path: "b.bin")
        let cache = try OnDemandMediaCache(root: root, quotaBytes: 4)
        let firstReservation = try await cache.reserve(key: firstKey, lease: firstLease, byteCount: 4, now: firstLease.issuedAt)
        _ = try await cache.commit(firstReservation, data: first, lease: firstLease, now: firstLease.issuedAt.addingTimeInterval(1))
        try await cache.release(leaseID: firstLease.leaseID, now: firstLease.issuedAt.addingTimeInterval(2))
        let secondReservation = try await cache.reserve(key: secondKey, lease: secondLease, byteCount: 4, now: secondLease.issuedAt)
        _ = try await cache.commit(secondReservation, data: second, lease: secondLease, now: secondLease.issuedAt.addingTimeInterval(1))
        let snapshot = await cache.snapshot()
        #expect(snapshot.map(\.key) == [secondKey])
    }

    @Test("cache fails closed before writing when the capacity worker reports disk full")
    func diskFull() async throws {
        let root = try makeCacheDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let bytes = Data("not-written".utf8)
        let lease = try leaseFixture(byteCount: Int64(bytes.count), observationID: UUID())
        let key = try cacheKey(for: bytes, sourceID: lease.sourceID, generation: lease.generation)
        let cache = try OnDemandMediaCache(
            root: root,
            quotaBytes: 1_024,
            availableCapacity: { _ in 0 }
        )
        await #expect(throws: OnDemandMediaCacheError.self) {
            _ = try await cache.reserve(key: key, lease: lease, byteCount: Int64(bytes.count), now: lease.issuedAt)
        }
        #expect((await cache.snapshot()).isEmpty)
    }

    @Test("cache identities deduplicate scan revisions while temporary names remain distinct")
    func distinctStorageAndTemporaryNames() async throws {
        let bytes = Data("same-size".utf8)
        let lease = try leaseFixture(byteCount: Int64(bytes.count), observationID: UUID())
        let first = try cacheKey(for: bytes, sourceID: lease.sourceID, generation: 1, path: "one.iso")
        let second = try cacheKey(for: bytes, sourceID: lease.sourceID, generation: 1, path: "two.iso")
        #expect(first.storageIdentifier != second.storageIdentifier)

        let otherSource = UUID(uuidString: "5CE5F567-167A-43E8-898A-91F217E205E0")!
        let third = try cacheKey(for: bytes, sourceID: otherSource, generation: 1, path: "one.iso")
        #expect(first.storageIdentifier != third.storageIdentifier)
        let fourth = try cacheKey(for: bytes, sourceID: lease.sourceID, generation: 2, path: "one.iso")
        #expect(first.storageIdentifier == fourth.storageIdentifier)
        #expect(first == fourth)

        let destination = URL(fileURLWithPath: "/private/tmp/cache-state.json")
        let firstTemporary = OnDemandMediaCache.temporaryFileName(
            for: destination,
            token: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!
        )
        let secondTemporary = OnDemandMediaCache.temporaryFileName(
            for: destination,
            token: UUID(uuidString: "10000000-0000-0000-0000-000000000002")!
        )
        #expect(firstTemporary != secondTemporary)
        #expect(firstTemporary.contains("cache-state.json"))

        #expect(throws: OnDemandMediaCacheError.self) {
            _ = try OnDemandMediaCacheKey(
                sourceID: PXECoreContractIdentifiers.zeroUUID,
                generation: 1,
                relativePath: "one.iso",
                contentSHA256: first.contentSHA256
            )
        }
        let root = try makeCacheDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = try OnDemandMediaCache(root: root, quotaBytes: 1_024)
        let firstReservation = try await cache.reserve(
            key: first,
            lease: lease,
            byteCount: Int64(bytes.count),
            now: lease.issuedAt
        )
        let secondReservation = try await cache.reserve(
            key: second,
            lease: lease,
            byteCount: Int64(bytes.count),
            now: lease.issuedAt
        )
        let concurrentEntries = try await withThrowingTaskGroup(
            of: OnDemandMediaCacheEntry.self,
            returning: [OnDemandMediaCacheEntry].self
        ) { group in
            group.addTask {
                try await cache.commit(
                    firstReservation,
                    data: bytes,
                    lease: lease,
                    now: lease.issuedAt.addingTimeInterval(1)
                )
            }
            group.addTask {
                try await cache.commit(
                    secondReservation,
                    data: bytes,
                    lease: lease,
                    now: lease.issuedAt.addingTimeInterval(1)
                )
            }
            var entries: [OnDemandMediaCacheEntry] = []
            for try await entry in group {
                entries.append(entry)
            }
            return entries
        }
        #expect(concurrentEntries.count == 2)
        #expect(Set(concurrentEntries.map(\.fileName)).count == 2)
        #expect(
            try FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: nil
            ).filter { $0.lastPathComponent.hasSuffix(".tmp") }.isEmpty
        )
        await #expect(throws: OnDemandMediaCacheError.self) {
            try await cache.release(leaseID: PXECoreContractIdentifiers.zeroUUID)
        }
        await #expect(throws: OnDemandMediaCacheError.self) {
            try await cache.revoke(leaseID: PXECoreContractIdentifiers.zeroUUID)
        }
    }

    @Test("expired and disconnected sessions are swept before quota and prune decisions")
    func expiryAndSessionSweep() async throws {
        let root = try makeCacheDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let bytes = Data("expiring-asset".utf8)
        let issuedAt = Date(timeIntervalSince1970: 1_900_000_000)
        let lease = try leaseFixture(
            byteCount: Int64(bytes.count),
            observationID: UUID(),
            issuedAt: issuedAt,
            lifetime: 10
        )
        let key = try cacheKey(for: bytes, sourceID: lease.sourceID, generation: lease.generation)
        let cache = try OnDemandMediaCache(root: root, quotaBytes: Int64(bytes.count))
        let reservation = try await cache.reserve(key: key, lease: lease, byteCount: Int64(bytes.count), now: issuedAt)
        _ = try await cache.commit(reservation, data: bytes, lease: lease, now: issuedAt.addingTimeInterval(1))
        try await cache.sweepExpired(at: issuedAt.addingTimeInterval(11))
        #expect((await cache.snapshot()).first?.leaseIDs.isEmpty == true)
        let pruned = try await cache.prune(sourceID: lease.sourceID, now: issuedAt.addingTimeInterval(12))
        #expect(pruned.removedEntryCount == 1)

        let sessionLease = try leaseFixture(
            byteCount: Int64(bytes.count),
            observationID: UUID(),
            issuedAt: issuedAt.addingTimeInterval(20),
            lifetime: 30
        )
        let sessionKey = try cacheKey(
            for: bytes,
            sourceID: sessionLease.sourceID,
            generation: sessionLease.generation,
            path: "session.iso"
        )
        let sessionReservation = try await cache.reserve(
            key: sessionKey,
            lease: sessionLease,
            byteCount: Int64(bytes.count),
            now: sessionLease.issuedAt
        )
        _ = try await cache.commit(
            sessionReservation,
            data: bytes,
            lease: sessionLease,
            now: sessionLease.issuedAt.addingTimeInterval(1)
        )
        try await cache.releaseSession(
            sessionID: sessionLease.sessionID,
            now: sessionLease.issuedAt.addingTimeInterval(2)
        )
        let reopened = try OnDemandMediaCache(root: root, quotaBytes: Int64(bytes.count))
        #expect((await reopened.snapshot()).first?.leaseIDs.isEmpty == true)
    }

    @Test("only validated cache artifacts and temporary files are recovered as orphans")
    func orphanRecovery() async throws {
        let root = try makeCacheDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let orphan = root.appendingPathComponent("entry-\(String(repeating: "a", count: 64)).bin")
        try Data("orphan".utf8).write(to: orphan)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: orphan.path)
        let temporary = root.appendingPathComponent(
            OnDemandMediaCache.temporaryFileName(
                for: root.appendingPathComponent("state.json"),
                token: UUID(uuidString: "20000000-0000-0000-0000-000000000001")!
            )
        )
        try Data("temporary".utf8).write(to: temporary)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
        _ = try OnDemandMediaCache(root: root, quotaBytes: 1_024)
        #expect(!FileManager.default.fileExists(atPath: orphan.path))
        #expect(!FileManager.default.fileExists(atPath: temporary.path))
    }

    @Test("checkpoint interruptions leave a coherent state for reopen and expiry sweep")
    func persistenceBoundaries() async throws {
        let root = try makeCacheDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let plan = PersistenceFaultPlan()
        let bytes = Data("checkpoint".utf8)
        let lease = try leaseFixture(byteCount: Int64(bytes.count), observationID: UUID())
        let key = try cacheKey(for: bytes, sourceID: lease.sourceID, generation: lease.generation)
        let cache = try OnDemandMediaCache(
            root: root,
            quotaBytes: 1_024,
            persistenceHook: plan.hook
        )

        plan.failNext(.beforeTemporaryWrite)
        let firstError = await #expect(throws: CachePersistenceTestError.self) {
            _ = try await cache.reserve(key: key, lease: lease, byteCount: Int64(bytes.count), now: lease.issuedAt)
        }
        #expect(firstError == .interrupted)
        #expect((await cache.snapshot()).isEmpty)

        plan.failNext(.afterTemporaryFileSync)
        let secondError = await #expect(throws: CachePersistenceTestError.self) {
            _ = try await cache.reserve(key: key, lease: lease, byteCount: Int64(bytes.count), now: lease.issuedAt)
        }
        #expect(secondError == .interrupted)
        #expect(
            try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
                .filter { $0.lastPathComponent.hasSuffix(".tmp") }.isEmpty
        )

        plan.failNext(.afterStateReplace)
        let thirdError = await #expect(throws: CachePersistenceTestError.self) {
            _ = try await cache.reserve(key: key, lease: lease, byteCount: Int64(bytes.count), now: lease.issuedAt)
        }
        #expect(thirdError == .interrupted)
        let reopened = try OnDemandMediaCache(root: root, quotaBytes: 1_024)
        try await reopened.sweepExpired(at: lease.expiresAt.addingTimeInterval(1))
        let replacementLease = try leaseFixture(
            byteCount: Int64(bytes.count),
            observationID: UUID(),
            issuedAt: lease.expiresAt.addingTimeInterval(1)
        )
        let replacementKey = try cacheKey(
            for: bytes,
            sourceID: replacementLease.sourceID,
            generation: replacementLease.generation,
            path: "replacement.iso"
        )
        _ = try await reopened.reserve(
            key: replacementKey,
            lease: replacementLease,
            byteCount: Int64(bytes.count),
            now: replacementLease.issuedAt
        )
    }

    @Test("an interrupted entry replacement is recovered as a managed orphan")
    func interruptedEntryReplacement() async throws {
        let root = try makeCacheDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let plan = PersistenceFaultPlan()
        let bytes = Data("orphan-after-entry-move".utf8)
        let lease = try leaseFixture(byteCount: Int64(bytes.count), observationID: UUID())
        let key = try cacheKey(for: bytes, sourceID: lease.sourceID, generation: lease.generation)
        let cache = try OnDemandMediaCache(root: root, quotaBytes: 1_024, persistenceHook: plan.hook)
        let reservation = try await cache.reserve(
            key: key,
            lease: lease,
            byteCount: Int64(bytes.count),
            now: lease.issuedAt
        )
        plan.failNext(.afterEntryReplaceBeforeCheckpoint)
        let error = await #expect(throws: CachePersistenceTestError.self) {
            _ = try await cache.commit(
                reservation,
                data: bytes,
                lease: lease,
                now: lease.issuedAt.addingTimeInterval(1)
            )
        }
        #expect(error == .interrupted)
        let entryURL = root.appendingPathComponent("entry-\(key.storageIdentifier).bin")
        #expect(FileManager.default.fileExists(atPath: entryURL.path))
        let reopened = try OnDemandMediaCache(root: root, quotaBytes: 1_024)
        #expect(!FileManager.default.fileExists(atPath: entryURL.path))
        #expect((await reopened.snapshot()).isEmpty)
    }

    @Test("lease diagnostics identify the rejected digest field")
    func diagnosticNamesField() throws {
        let source = LibrarySource(
            id: UUID(uuidString: "4CE5F567-167A-43E8-898A-91F217E205E0")!,
            name: "Reference",
            bookmarkData: Data("opaque-bookmark".utf8),
            folderDisplayHint: "Reference"
        )
        let observation = DiscoveredLibraryImage(
            id: UUID(),
            sourceID: source.id,
            relativePath: "boot.iso",
            filename: "boot.iso",
            byteCount: 1,
            modificationDate: Date(timeIntervalSince1970: 1_900_000_000)
        )
        var lease = try LibrarySourceLease.issue(
            source: source,
            observation: observation,
            bookmarkSHA256: String(repeating: "a", count: 64),
            generation: 1,
            issuedAt: Date(timeIntervalSince1970: 1_900_000_000),
            lifetime: 30
        )
        lease.observationFingerprintSHA256 = "not-a-digest"
        let error = #expect(throws: LibrarySourceContractError.self) {
            try lease.validate(at: Date(timeIntervalSince1970: 1_900_000_001))
        }
        #expect(error?.localizedDescription.contains("observation") == true)
    }

    private func makeCacheDirectory() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PXEOnDemandMediaCacheTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func leaseFixture(
        byteCount: Int64,
        observationID: UUID,
        generation: UInt64 = 1,
        issuedAt: Date = Date().addingTimeInterval(-1),
        lifetime: TimeInterval = 60,
        sessionID: UUID = UUID()
    ) throws -> LibrarySourceLease {
        let source = LibrarySource(
            id: UUID(uuidString: "4CE5F567-167A-43E8-898A-91F217E205E0")!,
            name: "Reference",
            bookmarkData: Data("opaque-bookmark".utf8),
            folderDisplayHint: "Reference"
        )
        let observation = DiscoveredLibraryImage(
            id: observationID,
            sourceID: source.id,
            relativePath: "derived.iso",
            filename: "derived.iso",
            byteCount: byteCount,
            modificationDate: issuedAt
        )
        return try LibrarySourceLease.issue(
            source: source,
            observation: observation,
            bookmarkSHA256: String(repeating: "a", count: 64),
            sessionID: sessionID,
            generation: generation,
            issuedAt: issuedAt,
            lifetime: lifetime
        )
    }

    private func cacheKey(
        for data: Data,
        sourceID: UUID,
        generation: UInt64,
        path: String = "derived.iso"
    ) throws -> OnDemandMediaCacheKey {
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return try OnDemandMediaCacheKey(
            sourceID: sourceID,
            generation: generation,
            relativePath: path,
            contentSHA256: digest
        )
    }
}
