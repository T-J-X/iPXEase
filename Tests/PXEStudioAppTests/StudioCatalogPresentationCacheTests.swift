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
