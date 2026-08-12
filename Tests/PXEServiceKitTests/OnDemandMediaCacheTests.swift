import CryptoKit
import Foundation
import Testing
@testable import PXECore
@testable import PXEServiceKit

struct OnDemandMediaCacheTests {
    @Test("bounded derived cache commits, reads, and replays its journal")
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
        await #expect(throws: OnDemandMediaCacheError.self) {
            try await reopened.read(
                key: releasedKey,
                lease: releasedLease,
                now: releasedLease.issuedAt.addingTimeInterval(3)
            )
        }
        await #expect(throws: OnDemandMediaCacheError.self) {
            try await reopened.read(
                key: revokedKey,
                lease: revokedLease,
                now: revokedLease.issuedAt.addingTimeInterval(3)
            )
        }
        #expect((await reopened.snapshot()).count == 3)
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

    @Test("cache identities and temporary names remain distinct under concurrent inputs")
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
        #expect(first.storageIdentifier != fourth.storageIdentifier)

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
        generation: UInt64 = 1
    ) throws -> LibrarySourceLease {
        let issuedAt = Date(timeIntervalSince1970: 1_900_000_000)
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
            generation: generation,
            issuedAt: issuedAt,
            lifetime: 60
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
