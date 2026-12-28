import Foundation
import PXECore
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
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let target = root.appendingPathComponent("target.plist")
        let original = StudioCatalogPresentationCache(fileURL: target)
        let image = sampleImage()
        await original.save(images: [image], profiles: [], at: Date())
        #expect(try #require(original.load()).images == [image])
        let originalBytes = try Data(contentsOf: target)
        let cacheURL = root.appendingPathComponent("catalog.plist")
        try FileManager.default.createSymbolicLink(at: cacheURL, withDestinationURL: target)
        let destination = try FileManager.default.destinationOfSymbolicLink(atPath: cacheURL.path)
        let cache = StudioCatalogPresentationCache(fileURL: cacheURL)

        #expect(cache.load() == nil)
        await cache.save(
            images: [sampleImage()],
            profiles: [],
            at: Date()
        )
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: cacheURL.path) == destination)
        #expect(try Data(contentsOf: target) == originalBytes)
        #expect(cache.load() == nil)

        // A dangling link must not be mistaken for an unused cache name.
        try FileManager.default.removeItem(at: target)
        await cache.save(images: [image], profiles: [], at: Date())
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: cacheURL.path) == destination)
        #expect(!FileManager.default.fileExists(atPath: target.path))
    }

    @Test("a link to the cache directory cannot redirect reads or saves")
    func rejectsLinkedCacheDirectory() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? files.removeItem(at: root) }
        let folder = root.appendingPathComponent("Library", isDirectory: true)
        let target = folder.appendingPathComponent("catalog.plist")
        let original = StudioCatalogPresentationCache(fileURL: target)
        let image = sampleImage()
        await original.save(images: [image], profiles: [], at: Date())
        #expect(try #require(original.load()).images == [image])
        let bytes = try Data(contentsOf: target)
        let link = root.appendingPathComponent("Linked", isDirectory: true)
        try files.createSymbolicLink(at: link, withDestinationURL: folder)
        let destination = try files.destinationOfSymbolicLink(atPath: link.path)
        let redirected = StudioCatalogPresentationCache(fileURL: link.appendingPathComponent("catalog.plist"))
        #expect(redirected.load() == nil)
        await redirected.save(images: [sampleImage()], profiles: [], at: Date())
        #expect(try Data(contentsOf: target) == bytes)
        #expect(try files.destinationOfSymbolicLink(atPath: link.path) == destination)

        let absent = StudioCatalogPresentationCache(fileURL: link.appendingPathComponent("absent.plist"))
        await absent.save(images: [image], profiles: [], at: Date())
        #expect(try files.contentsOfDirectory(atPath: folder.path) == ["catalog.plist"])

        // A normal user cache can have a system-provided alias farther up the path.
        let nested = StudioCatalogPresentationCache(fileURL: link.appendingPathComponent("App/catalog.plist"))
        await nested.save(images: [image], profiles: [], at: Date())
        #expect(try #require(nested.load()).images == [image])
    }

    @Test("shared or multiply linked storage is ignored and can be retried after repair")
    func requiresOwnerControlledStorage() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? files.removeItem(at: root) }
        try files.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let folder = root.appendingPathComponent("Cache", isDirectory: true)
        let entry = folder.appendingPathComponent("catalog.plist")
        let alias = folder.appendingPathComponent("linked.plist")
        let cache = StudioCatalogPresentationCache(fileURL: entry)
        let image = sampleImage()
        let replacement = sampleImage()
        let now = Date()
        await cache.save(images: [image], profiles: [], at: now)
        let bytes = try Data(contentsOf: entry)
        try files.linkItem(at: entry, to: alias)
        #expect(cache.load() == nil)
        await cache.save(images: [replacement], profiles: [], at: now)
        #expect(try Data(contentsOf: entry) == bytes)
        #expect(try Data(contentsOf: alias) == bytes)
        try files.removeItem(at: alias)

        for (item, mode, restored) in [(folder, 0o770, 0o700), (entry, 0o660, 0o600)] {
            try files.setAttributes([.posixPermissions: mode], ofItemAtPath: item.path)
            #expect(cache.load() == nil)
            await cache.save(images: [replacement], profiles: [], at: now)
            #expect(try Data(contentsOf: entry) == bytes)
            let attributes = try files.attributesOfItem(atPath: item.path)
            #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == mode)
            try files.setAttributes([.posixPermissions: restored], ofItemAtPath: item.path)
        }
        await cache.save(images: [replacement], profiles: [], at: now)
        #expect(try #require(cache.load()).images == [replacement])
        #expect(try files.contentsOfDirectory(atPath: folder.path) == ["catalog.plist"])
    }

    @Test("invalid cache entries leave the catalog unavailable until safe storage returns")
    func invalidEntriesAllowRecovery() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: root) }
        let entry = root.appendingPathComponent("catalog.plist")
        let cache = StudioCatalogPresentationCache(fileURL: entry)
        let image = sampleImage()
        let now = Date()
        try Data("invalid".utf8).write(to: entry)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: entry.path)
        #expect(cache.load() == nil)
        let handle = try FileHandle(forWritingTo: entry)
        try handle.truncate(atOffset: 8 * 1_024 * 1_024 + 1)
        try handle.close()
        #expect(cache.load() == nil)

        try files.removeItem(at: entry)
        try files.createDirectory(at: entry, withIntermediateDirectories: false)
        await cache.save(images: [image], profiles: [], at: now)
        #expect(cache.load() == nil)
        #expect(try files.contentsOfDirectory(atPath: entry.path).isEmpty)
        #expect(try files.contentsOfDirectory(atPath: root.path) == ["catalog.plist"])

        try files.removeItem(at: entry)
        await cache.save(images: [image], profiles: [], at: now)
        #expect(try #require(cache.load()).images == [image])
        #expect(try files.contentsOfDirectory(atPath: root.path) == ["catalog.plist"])
    }

    @Test("the cache encodes only profile display fields, including disabled drafts")
    func savesDisplayFieldsOnly() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = StudioCatalogPresentationCache(fileURL: root.appendingPathComponent("catalog.plist"))
        let image = sampleImage()
        let now = Date()
        var visible = sampleProfile(imageID: image.id)
        visible.isDefault = true
        visible.sortOrder = 3
        visible.allowedFirmware = [.uefiX64]
        visible.installMode = .automated
        visible.revision = 7
        var windows = visible
        windows.unattendedPayload = windowsFixture()
        let digest = String(repeating: "a", count: 64)
        let version = PXECore.SemanticVersion("1.0.0")
        windows.automatedInstall = .init(
            adapter: .windowsUnattend,
            recipePack: .init(packID: "fixture", version: try #require(version)),
            recipePackManifestSHA256: digest,
            bundleAsset: .init(relativePath: try .init(rawValue: "fixture.xml"), byteCount: 1, sha256: digest)
        )
        windows.customScript = "fixture-script"
        windows.kernelArguments = ["fixture-argument"]
        windows.customization = .init(notes: "fixture-note")

        var disabled = sampleProfile(imageID: image.id)
        disabled.isEnabled = false
        var draft = disabled
        draft.unattendedPayload = .ubuntuNoCloud(.init(
            locale: "en_US", keyboard: "us", timezone: "UTC",
            users: [.init(
                username: "fixture", passwordHandle: .init(label: "fixture-label", keychainIdentifier: "fixture-id")
            )]
        ))

        await cache.save(images: [image], profiles: [windows, draft], at: now)
        let data = try Data(contentsOf: cache.fileURL)
        let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        let rows = try #require(plist["profiles"] as? [[String: Any]])
        let privateFields = ["unattendedPayload", "automatedInstall", "kernelArguments", "customScript", "customization"]
        #expect(rows.count == 2)
        for row in rows {
            #expect(Set(row.keys).isDisjoint(with: privateFields))
        }
        #expect(try #require(cache.load()).profiles == [visible, disabled])

        windows.customScript = "another-fixture"
        await cache.save(images: [image], profiles: [windows, draft], at: now.addingTimeInterval(10))
        #expect(try Data(contentsOf: cache.fileURL) == data)
    }

    @Test("image rows exclude arguments, source paths, notes, arbitrary metadata and assessment")
    func savesImageDisplayFieldsOnly() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = StudioCatalogPresentationCache(fileURL: root.appendingPathComponent("catalog.plist"))
        var visible = sampleImage()
        visible.recipeID = "fixture"
        visible.firmwareModes = ["UEFI x64"]
        visible.supportedFirmware = [.uefiX64]
        visible.edition = "Example"
        visible.isReferencedOnly = true
        var image = visible
        image.kernelArguments = ["fixture-argument"]
        image.sourceFilename = "/fixture/folder/source.iso"
        image.note = "fixture-note"
        image.qualificationNote = "fixture-qualification"
        image.metadata = ["windows.bootBuild": "fixture-build", "fixture-path": "/fixture/location"]

        let now = Date()
        await cache.save(images: [image], profiles: [], at: now)
        let data = try Data(contentsOf: cache.fileURL)
        let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        let row = try #require((plist["images"] as? [[String: Any]])?.first)
        let allowed: Set<String> = [
            "id", "name", "release", "family", "recipeID", "architecture", "sizeBytes",
            "readiness", "secureBoot", "firmwareModes", "supportedFirmware", "checksum",
            "importedAt", "edition", "isReferencedOnly"
        ]
        #expect(Set(row.keys) == allowed)
        #expect(try #require(cache.load()).images == [visible])

        image.kernelArguments = []
        image.metadata = [:]
        await cache.save(images: [image], profiles: [], at: now.addingTimeInterval(1))
        #expect(try Data(contentsOf: cache.fileURL) == data)
    }

    @Test("duplicate catalog identities cannot seed the first frame")
    func rejectsDuplicateIdentities() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = StudioCatalogPresentationCache(fileURL: root.appendingPathComponent("catalog.plist"))
        let image = sampleImage()
        let profile = sampleProfile(imageID: image.id)
        await cache.save(images: [image, image], profiles: [profile], at: Date())
        #expect(cache.load() == nil)
        await cache.save(images: [image], profiles: [profile, profile], at: Date())
        #expect(cache.load() == nil)
        await cache.save(images: [image], profiles: [profile], at: Date())
        #expect(try #require(cache.load()).images == [image])
    }

    @Test("legacy settings are ignored on read and replaced on the next save")
    func legacyRowsAreDisplayOnly() async throws {
        struct LegacyRecord: Encodable {
            let schemaVersion = 1
            let savedAt: Date
            let images: [StudioBootImage]
            let profiles: [StudioBootProfile]
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = StudioCatalogPresentationCache(fileURL: root.appendingPathComponent("catalog.plist"))
        let image = sampleImage()
        var visible = sampleProfile(imageID: image.id)
        visible.isEnabled = false
        var draft = visible
        draft.unattendedPayload = windowsFixture()
        let now = Date()
        var legacyImage = image
        legacyImage.note = "fixture-note"
        legacyImage.qualificationNote = "fixture-qualification"
        legacyImage.sourceFilename = "/fixture/source.iso"
        legacyImage.metadata["fixture"] = "fixture-metadata"
        legacyImage.kernelArguments = ["fixture-argument"]
        let legacy = LegacyRecord(savedAt: now, images: [legacyImage], profiles: [draft])
        let data = try PropertyListEncoder().encode(legacy)
        try data.write(to: cache.fileURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: cache.fileURL.path)

        #expect(try #require(cache.load()).profiles == [visible])
        #expect(try #require(cache.load()).images == [image])
        #expect(try Data(contentsOf: cache.fileURL) == data)
        await cache.save(images: [legacyImage], profiles: [draft], at: now)
        let updated = try Data(contentsOf: cache.fileURL)
        let attributes = try FileManager.default.attributesOfItem(atPath: cache.fileURL.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        let plist = try #require(try PropertyListSerialization.propertyList(from: updated, format: nil) as? [String: Any])
        #expect(plist["schemaVersion"] as? Int == 2)
        let row = try #require((plist["profiles"] as? [[String: Any]])?.first)
        #expect(!row.keys.contains("unattendedPayload"))
        let updatedImage = try #require((plist["images"] as? [[String: Any]])?.first)
        #expect(Set(updatedImage.keys).isDisjoint(with: [
            "kernelArguments", "metadata", "note", "qualificationNote", "sourceFilename", "assessment"
        ]))
    }

    private func windowsFixture() -> PXECore.UnattendedInstallPayload {
        .windowsUnattend(.init(
            imageName: "Fixture", productKey: "fixture-product", localAccountUsername: "fixture-user",
            localAccountPassword: "fixture-value", autoLogon: false, firstLogonCommands: ["fixture-action"]
        ))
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
