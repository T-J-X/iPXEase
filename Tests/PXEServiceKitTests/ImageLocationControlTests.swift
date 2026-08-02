import CryptoKit
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Managed image-location controls")
struct ImageLocationControlTests {
    @Test("a descriptor-verified reference persists and detaches without deleting user bytes")
    func descriptorVerifiedReferencePersistsAndDetachesSafely() async throws {
        let fixture = try await ImageLocationControlFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }

        let referenceURL = fixture.parentRoot.appendingPathComponent("User ISOs/ubuntu-reference.iso")
        try FileManager.default.createDirectory(
            at: referenceURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try fixture.canonicalBytes.write(to: referenceURL)
        let reference = try FileHandle(forReadingFrom: referenceURL)
        defer { try? reference.close() }
        try reference.seek(toOffset: 7)

        let locationID = UUID(uuidString: "4820F58F-CB2D-42E2-BC5D-56F2ECA37241")!
        let bookmark = try imageLocationControlBookmark(for: referenceURL)
        let verifiedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let attached = try await fixture.library.attachReferencedImageLocation(
            fromReadOnlyFileHandle: reference,
            request: ImageLocationAttachmentRequest(
                imageID: fixture.image.id,
                expectedRevision: 1,
                originalFilename: referenceURL.lastPathComponent,
                bookmarkData: bookmark,
                volumeIdentifierHint: "External Media · ubuntu-reference.iso"
            ),
            locationID: locationID,
            verifiedAt: verifiedAt
        )

        #expect(try reference.offset() == 7)
        #expect(attached.revision == 2)
        #expect(attached.canonicalImageID == fixture.image.id)
        #expect(attached.storageMode == .hybrid)
        #expect(attached.locations.map(\.id) == [fixture.image.id, locationID])
        let disclosedReference = try #require(attached.locations.last)
        #expect(disclosedReference.ownership == .referenced)
        #expect(disclosedReference.storedFilename == nil)
        #expect(disclosedReference.volumeIdentifierHint == "External Media · ubuntu-reference.iso")
        #expect(disclosedReference.verifiedAt == verifiedAt)
        #expect(!disclosedReference.isPrimary)

        let rawStore = CatalogStore(catalogURL: fixture.catalogURL)
        let rawAttached = try await rawStore.listImageLocations(for: fixture.image.id)
        let persistedReference = try #require(rawAttached.locations.first { $0.id == locationID })
        #expect(persistedReference.bookmarkData == bookmark)
        #expect(persistedReference.bookmarkSHA256 == OpaqueBookmarkGrant.digest(bookmark))

        let reopenedLibrary = try ManagedLibrary(root: fixture.libraryRoot, mounter: nil)
        #expect(try await reopenedLibrary.imageLocations(for: fixture.image.id) == attached)

        let detached = try await reopenedLibrary.detachReferencedImageLocation(
            ImageLocationDetachmentRequest(
                imageID: fixture.image.id,
                locationID: locationID,
                expectedRevision: attached.revision
            )
        )
        #expect(detached.revision == 3)
        #expect(detached.storageMode == .managed)
        #expect(detached.locations.map(\.id) == [fixture.image.id])
        #expect(FileManager.default.fileExists(atPath: referenceURL.path))
        #expect(try Data(contentsOf: referenceURL) == fixture.canonicalBytes)

        let reopenedDetached = try await CatalogStore(catalogURL: fixture.catalogURL)
            .listImageLocations(for: fixture.image.id)
        #expect(reopenedDetached.revision == 3)
        #expect(reopenedDetached.locations.map(\.id) == [fixture.image.id])
    }

    @Test("size and digest mismatches do not mutate location revision")
    func descriptorMismatchesFailWithoutRevisionMutation() async throws {
        let fixture = try await ImageLocationControlFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }

        var wrongDigestBytes = fixture.canonicalBytes
        wrongDigestBytes[wrongDigestBytes.startIndex] ^= 0xFF
        let wrongDigestURL = fixture.parentRoot.appendingPathComponent("same-size-wrong-digest.iso")
        try wrongDigestBytes.write(to: wrongDigestURL)
        let wrongDigestHandle = try FileHandle(forReadingFrom: wrongDigestURL)
        defer { try? wrongDigestHandle.close() }

        await #expect(throws: ServiceError.importFailed(
            "The referenced ISO SHA-256 does not match the canonical image."
        )) {
            _ = try await fixture.library.attachReferencedImageLocation(
                fromReadOnlyFileHandle: wrongDigestHandle,
                request: ImageLocationAttachmentRequest(
                    imageID: fixture.image.id,
                    expectedRevision: 1,
                    originalFilename: wrongDigestURL.lastPathComponent,
                    bookmarkData: try imageLocationControlBookmark(for: wrongDigestURL)
                ),
                locationID: UUID()
            )
        }
        var unchanged = try await fixture.library.imageLocations(for: fixture.image.id)
        #expect(unchanged.revision == 1)
        #expect(unchanged.locations.map(\.id) == [fixture.image.id])

        let wrongSizeURL = fixture.parentRoot.appendingPathComponent("wrong-size.iso")
        try (fixture.canonicalBytes + Data([0x00])).write(to: wrongSizeURL)
        let wrongSizeHandle = try FileHandle(forReadingFrom: wrongSizeURL)
        defer { try? wrongSizeHandle.close() }

        await #expect(throws: ServiceError.importFailed(
            "The referenced ISO size does not match the canonical image."
        )) {
            _ = try await fixture.library.attachReferencedImageLocation(
                fromReadOnlyFileHandle: wrongSizeHandle,
                request: ImageLocationAttachmentRequest(
                    imageID: fixture.image.id,
                    expectedRevision: 1,
                    originalFilename: wrongSizeURL.lastPathComponent,
                    bookmarkData: try imageLocationControlBookmark(for: wrongSizeURL)
                ),
                locationID: UUID()
            )
        }
        unchanged = try await fixture.library.imageLocations(for: fixture.image.id)
        #expect(unchanged.revision == 1)
        #expect(unchanged.storageMode == .managed)
        #expect(unchanged.locations.map(\.id) == [fixture.image.id])

        let durable = try await CatalogStore(catalogURL: fixture.catalogURL)
            .listImageLocations(for: fixture.image.id)
        #expect(durable.revision == 1)
        #expect(durable.locations.map(\.id) == [fixture.image.id])
    }

    @Test("the persisted bookmark must identify the verified descriptor")
    func bookmarkIdentityMustMatchVerifiedDescriptor() async throws {
        let fixture = try await ImageLocationControlFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }

        let selectedURL = fixture.parentRoot.appendingPathComponent("selected.iso")
        let unrelatedURL = fixture.parentRoot.appendingPathComponent("unrelated.iso")
        try fixture.canonicalBytes.write(to: selectedURL)
        try fixture.canonicalBytes.write(to: unrelatedURL)
        let selectedHandle = try FileHandle(forReadingFrom: selectedURL)
        defer { try? selectedHandle.close() }

        await #expect(throws: ServiceError.importFailed(
            "The referenced ISO bookmark does not identify the verified file descriptor."
        )) {
            _ = try await fixture.library.attachReferencedImageLocation(
                fromReadOnlyFileHandle: selectedHandle,
                request: ImageLocationAttachmentRequest(
                    imageID: fixture.image.id,
                    expectedRevision: 1,
                    originalFilename: selectedURL.lastPathComponent,
                    bookmarkData: try imageLocationControlBookmark(for: unrelatedURL)
                ),
                locationID: UUID()
            )
        }

        let unchanged = try await fixture.library.imageLocations(for: fixture.image.id)
        #expect(unchanged.revision == 1)
        #expect(unchanged.locations.map(\.id) == [fixture.image.id])
    }

    @Test("the location disclosure bound rejects attachment overflow without committing")
    func locationBoundRejectsOverflowWithoutCommit() async throws {
        let fixture = try await ImageLocationControlFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let store = CatalogStore(catalogURL: fixture.catalogURL)
        var revision: UInt64 = 1

        for index in 1..<ImageLocationDisclosureListing.maximumLocations {
            let result = try await store.attachImageLocation(
                ImageLocation(
                    id: imageLocationControlUUID(index),
                    canonicalImageID: fixture.image.id,
                    ownership: .referenced,
                    bookmarkData: Data("bounded-bookmark-\(index)".utf8),
                    volumeIdentifierHint: "Reference \(index)"
                ),
                expectedRevision: revision
            )
            revision = result.revision
        }

        let atLimit = try await store.listImageLocations(for: fixture.image.id)
        #expect(atLimit.locations.count == ImageLocationDisclosureListing.maximumLocations)
        #expect(atLimit.revision == revision)

        await #expect(throws: ServiceError.self) {
            _ = try await store.attachImageLocation(
                ImageLocation(
                    canonicalImageID: fixture.image.id,
                    ownership: .referenced,
                    bookmarkData: Data("overflow-bookmark".utf8)
                ),
                expectedRevision: revision
            )
        }
        let unchanged = try await store.listImageLocations(for: fixture.image.id)
        #expect(unchanged.revision == atLimit.revision)
        #expect(unchanged.locations == atLimit.locations)
    }
}

private struct ImageLocationControlFixture {
    var parentRoot: URL
    var libraryRoot: URL
    var catalogURL: URL
    var library: ManagedLibrary
    var image: ManagedBootImage
    var canonicalBytes: Data

    static func make() async throws -> Self {
        let parentRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("PXEImageLocationControlTests-\(UUID().uuidString)", isDirectory: true)
        let libraryRoot = parentRoot.appendingPathComponent("Library", isDirectory: true)
        let library = try ManagedLibrary(root: libraryRoot, mounter: nil)
        let imageID = UUID(uuidString: "54CC5E55-7A7F-41D9-B65C-68480DCE4C98")!
        let canonicalBytes = Data((0..<32_768).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        let managedURL = libraryRoot.appendingPathComponent("Images/\(imageID.uuidString).iso")
        try canonicalBytes.write(to: managedURL)
        let image = ManagedBootImage(
            id: imageID,
            originalFilename: "ubuntu-canonical.iso",
            storedFilename: managedURL.lastPathComponent,
            byteCount: Int64(canonicalBytes.count),
            sha256: imageLocationControlSHA256(canonicalBytes),
            importedAt: Date(timeIntervalSince1970: 1_700_000_000),
            classification: .unknown,
            state: .unsupported,
            statusMessage: "Test fixture"
        )
        let catalogURL = libraryRoot.appendingPathComponent("catalog.sqlite3")
        try await CatalogStore(catalogURL: catalogURL)
            .save(ImageCatalog(revision: 1, images: [image]))
        return Self(
            parentRoot: parentRoot,
            libraryRoot: libraryRoot,
            catalogURL: catalogURL,
            library: library,
            image: image,
            canonicalBytes: canonicalBytes
        )
    }
}

private func imageLocationControlSHA256(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

private func imageLocationControlBookmark(for url: URL) throws -> Data {
    try url.bookmarkData(
        options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
        includingResourceValuesForKeys: nil,
        relativeTo: nil
    )
}

private func imageLocationControlUUID(_ value: Int) -> UUID {
    UUID(uuidString: String(format: "B0000000-0000-0000-0000-%012x", value))!
}
