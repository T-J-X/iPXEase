import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Studio catalog presentation cache")
struct StudioCatalogPresentationCacheTests {
    @Test("cached images and profiles restore without publication authority")
    func roundTripsPresentationCatalog() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxease-catalog-cache-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let cacheURL = root.appendingPathComponent("catalog.plist")
        let cache = StudioCatalogPresentationCache(fileURL: cacheURL)
        let image = sampleImage()
        let profile = sampleProfile(imageID: image.id)

        await cache.save(images: [image], profiles: [profile], at: Date())
        let restored = try #require(cache.load())

        #expect(restored.images == [image])
        #expect(restored.profiles == [profile])
        let attributes = try FileManager.default.attributesOfItem(atPath: cacheURL.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }

    @Test("unchanged heartbeats are coalesced while the cache timestamp is renewed")
    func coalescesUnchangedCatalogAndRenewsTimestamp() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxease-catalog-cache-renew-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let cacheURL = root.appendingPathComponent("catalog.plist")
        let cache = StudioCatalogPresentationCache(fileURL: cacheURL)
        let image = sampleImage()
        let profile = sampleProfile(imageID: image.id)
        let initialDate = Date().addingTimeInterval(-2 * 24 * 60 * 60)

        await cache.save(images: [image], profiles: [profile], at: initialDate)
        let originalBytes = try Data(contentsOf: cacheURL)
        await cache.save(
            images: [image], profiles: [profile], at: initialDate.addingTimeInterval(10)
        )
        #expect(try Data(contentsOf: cacheURL) == originalBytes)
        #expect(try #require(cache.load()).savedAt == initialDate)

        let renewedDate = initialDate.addingTimeInterval(24 * 60 * 60)
        await cache.save(images: [image], profiles: [profile], at: renewedDate)
        let renewed = try #require(cache.load())
        #expect(renewed.savedAt == renewedDate)
        #expect(renewed.images == [image])
        #expect(renewed.profiles == [profile])
    }

    @Test("catalog edits and clearing the catalog persist before timestamp renewal")
    func changedAndEmptyCatalogsPersistImmediately() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxease-catalog-cache-change-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let cacheURL = root.appendingPathComponent("catalog.plist")
        let cache = StudioCatalogPresentationCache(fileURL: cacheURL)
        let image = sampleImage()
        var profile = sampleProfile(imageID: image.id)
        let initialDate = Date().addingTimeInterval(-60)
        await cache.save(images: [image], profiles: [profile], at: initialDate)

        profile.name = "Changed profile"
        let editedDate = initialDate.addingTimeInterval(10)
        await cache.save(images: [image], profiles: [profile], at: editedDate)
        let edited = try #require(cache.load())
        #expect(edited.savedAt == editedDate)
        #expect(edited.profiles == [profile])

        let clearedDate = initialDate.addingTimeInterval(20)
        await cache.save(images: [], profiles: [], at: clearedDate)
        let cleared = try PropertyListDecoder().decode(
            StudioCatalogPresentationCacheRecord.self,
            from: Data(contentsOf: cacheURL)
        )
        #expect(cleared.savedAt == clearedDate)
        #expect(cleared.images.isEmpty)
        #expect(cleared.profiles.isEmpty)
        #expect(cache.load() == nil, "A deleted catalog must not restore its prior presentation.")
    }

    @Test("a backwards clock adjustment refreshes the persisted timestamp")
    func backwardsTimestampIsNotCoalesced() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxease-catalog-cache-clock-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = StudioCatalogPresentationCache(fileURL: root.appendingPathComponent("catalog.plist"))
        let image = sampleImage()
        let initialDate = Date()
        await cache.save(images: [image], profiles: [], at: initialDate)

        let adjustedDate = initialDate.addingTimeInterval(-120)
        await cache.save(images: [image], profiles: [], at: adjustedDate)
        #expect(try #require(cache.load()).savedAt == adjustedDate)
    }

    @Test("a symbolic cache path is rejected")
    func rejectsSymbolicCachePath() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxease-catalog-cache-link-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let target = root.appendingPathComponent("target.plist")
        try Data("not a catalog".utf8).write(to: target)
        let cacheURL = root.appendingPathComponent("catalog.plist")
        try FileManager.default.createSymbolicLink(at: cacheURL, withDestinationURL: target)
        let cache = StudioCatalogPresentationCache(fileURL: cacheURL)

        #expect(cache.load() == nil)
        await cache.save(
            images: [sampleImage()],
            profiles: [],
            at: Date()
        )
        #expect(try Data(contentsOf: target) == Data("not a catalog".utf8))
    }

    private func sampleImage() -> StudioBootImage {
        StudioBootImage(
            id: UUID(),
            name: "Windows qualification image",
            release: "24H2",
            family: .windows,
            architecture: "x86_64",
            sizeBytes: 5_000_000_000,
            readiness: .ready,
            secureBoot: false,
            checksum: String(repeating: "a", count: 64),
            importedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
    }

    private func sampleProfile(imageID: UUID) -> StudioBootProfile {
        StudioBootProfile(
            id: UUID(),
            name: "ATTENDED_SMB",
            subtitle: "Windows qualification",
            imageID: imageID,
            isEnabled: true,
            isDefault: false,
            timeoutSeconds: 8,
            firmware: "UEFI x86-64",
            windowsSMBMode: .authenticatedSession
        )
    }
}
