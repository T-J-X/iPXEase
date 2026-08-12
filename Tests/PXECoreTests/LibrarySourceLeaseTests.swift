import Foundation
import Testing
@testable import PXECore

struct LibrarySourceLeaseTests {
    private let sourceID = UUID(uuidString: "4CE5F567-167A-43E8-898A-91F217E205E0")!

    @Test("source leases bind identity, lifetime, and revocation")
    func leaseLifecycle() throws {
        let issuedAt = Date(timeIntervalSince1970: 1_900_000_000)
        let source = LibrarySource(
            id: sourceID,
            name: "Reference",
            bookmarkData: Data("opaque-bookmark".utf8),
            folderDisplayHint: "Reference"
        )
        let observation = DiscoveredLibraryImage(
            id: UUID(uuidString: "40F339F8-5E31-4818-B1A9-7796C6949D97")!,
            sourceID: sourceID,
            relativePath: "Images/boot.iso",
            filename: "boot.iso",
            byteCount: 4_096,
            modificationDate: issuedAt
        )
        let bookmarkDigest = String(repeating: "a", count: 64)
        let lease = try LibrarySourceLease.issue(
            source: source,
            observation: observation,
            bookmarkSHA256: bookmarkDigest,
            generation: 3,
            issuedAt: issuedAt,
            lifetime: 30
        )
        try lease.validateBinding(
            sourceID: source.id,
            sourceRevision: source.revision,
            observationID: observation.id,
            bookmarkSHA256: bookmarkDigest,
            observationFingerprintSHA256: observation.observationFingerprintSHA256,
            byteCount: observation.byteCount,
            at: issuedAt.addingTimeInterval(1)
        )
        #expect(lease.isActive(at: issuedAt.addingTimeInterval(1)))
        #expect(lease.isExpired(at: issuedAt.addingTimeInterval(30)))
        #expect(throws: LibrarySourceContractError.self) {
            try lease.validate(at: issuedAt.addingTimeInterval(30))
        }

        var revoked = lease
        try revoked.revoke(at: issuedAt.addingTimeInterval(2))
        #expect(revoked.isRevoked)
        #expect(throws: LibrarySourceContractError.self) {
            try revoked.validate(at: issuedAt.addingTimeInterval(3))
        }

        let decoded = try JSONDecoder().decode(
            LibrarySourceLease.self,
            from: JSONEncoder().encode(lease)
        )
        #expect(decoded == lease)

        for field in ["lease", "session", "source", "observation"] {
            var invalid = lease
            switch field {
            case "lease": invalid.leaseID = PXECoreContractIdentifiers.zeroUUID
            case "session": invalid.sessionID = PXECoreContractIdentifiers.zeroUUID
            case "source": invalid.sourceID = PXECoreContractIdentifiers.zeroUUID
            default: invalid.observationID = PXECoreContractIdentifiers.zeroUUID
            }
            #expect(throws: LibrarySourceContractError.self) {
                try invalid.validate(at: issuedAt.addingTimeInterval(1))
            }
        }
    }

    @Test("source lease rejects mismatched observation and excessive lifetime")
    func leaseBindingFailures() throws {
        let issuedAt = Date(timeIntervalSince1970: 1_900_000_000)
        let source = LibrarySource(
            id: sourceID,
            name: "Reference",
            bookmarkData: Data("opaque-bookmark".utf8),
            folderDisplayHint: "Reference"
        )
        let observation = DiscoveredLibraryImage(
            id: UUID(),
            sourceID: sourceID,
            relativePath: "boot.iso",
            filename: "boot.iso",
            byteCount: 4_096,
            modificationDate: issuedAt
        )
        #expect(throws: LibrarySourceContractError.self) {
            try LibrarySourceLease.issue(
                source: source,
                observation: observation,
                bookmarkSHA256: String(repeating: "a", count: 64),
                generation: 1,
                issuedAt: issuedAt,
                lifetime: LibrarySourceLease.maximumLifetime + 1
            )
        }
        let lease = try LibrarySourceLease.issue(
            source: source,
            observation: observation,
            bookmarkSHA256: String(repeating: "a", count: 64),
            generation: 1,
            issuedAt: issuedAt,
            lifetime: 30
        )
        #expect(throws: LibrarySourceContractError.self) {
            try lease.validateBinding(
                sourceID: source.id,
                sourceRevision: source.revision,
                observationID: UUID(),
                bookmarkSHA256: lease.bookmarkSHA256,
                observationFingerprintSHA256: observation.observationFingerprintSHA256,
                byteCount: observation.byteCount,
                at: issuedAt.addingTimeInterval(1)
            )
        }
    }
}
