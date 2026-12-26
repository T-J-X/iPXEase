import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Windows driver source removal")
struct WindowsDriverSourceRemovalTests {
    @Test("saved profiles protect both source references and prepared payload identities", arguments: ["reference", "payload", "both"])
    func linkedProfilesCannotLoseTheirInventory(linkKind: String) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try await fixture.prepareCatalog()
        var customization = BootInstallCustomizationProfile(family: .windows)
        if linkKind != "payload" { customization.driverSourceID = fixture.source.id }
        if linkKind != "reference" {
            customization.windowsDriverPayload = try fixture.payloadReference()
        }
        let profile = BootProfile(
            name: "Disabled driver draft", imageID: fixture.image.id, isEnabled: false,
            customization: customization
        )
        _ = try await fixture.store.applyCatalogMetadataMutation(.upsertProfile(profile))
        let before = try await fixture.store.catalogMetadataSnapshot()
        let revisionBefore = try await fixture.store.load().revision

        await #expect(throws: ServiceError.self) {
            _ = try await fixture.store.applyCatalogMetadataMutation(.removeWindowsDriverSource(
                .init(id: fixture.source.id, expectedRevision: fixture.source.revision)
            ))
        }

        let after = try await fixture.store.catalogMetadataSnapshot()
        #expect(after.windowsDriverSources == before.windowsDriverSources)
        #expect(after.profiles == before.profiles)
        #expect(try await fixture.store.load().revision == revisionBefore)

        _ = try await fixture.store.applyCatalogMetadataMutation(.removeProfile(
            .init(id: profile.id, expectedRevision: profile.revision)
        ))
        _ = try await fixture.store.applyCatalogMetadataMutation(.removeWindowsDriverSource(
            .init(id: fixture.source.id, expectedRevision: fixture.source.revision)
        ))
        #expect(try await fixture.store.catalogMetadataSnapshot().windowsDriverSources.isEmpty)
    }

    @Test("unlinked removal deletes metadata only and preserves source and prepared bytes")
    func unusedSourceRemovalPreservesFiles() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try await fixture.prepareCatalog()
        let sourceFolder = fixture.root.appendingPathComponent("selected-source", isDirectory: true)
        let preparedFolder = fixture.root.appendingPathComponent("DriverPayloads/\(fixture.source.id.uuidString)", isDirectory: true)
        for directory in [sourceFolder, preparedFolder] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let original = sourceFolder.appendingPathComponent("driver.sys")
        let prepared = preparedFolder.appendingPathComponent("driver.sys")
        let originalBytes = Data([0x10, 0x20, 0x30])
        let preparedBytes = Data([0x40, 0x50, 0x60])
        try originalBytes.write(to: original)
        try preparedBytes.write(to: prepared)
        let originalAttributes = try FileManager.default.attributesOfItem(atPath: original.path)
        let preparedAttributes = try FileManager.default.attributesOfItem(atPath: prepared.path)
        let originalInode = try #require(originalAttributes[.systemFileNumber] as? NSNumber)
        let preparedInode = try #require(preparedAttributes[.systemFileNumber] as? NSNumber)
        let profilesBefore = try await fixture.store.catalogMetadataSnapshot().profiles

        let receipt = try await fixture.store.applyCatalogMetadataMutation(.removeWindowsDriverSource(
            .init(id: fixture.source.id, expectedRevision: fixture.source.revision)
        ))

        #expect(receipt.action == .remove)
        #expect(receipt.kind == .windowsDriverSources)
        let after = try await fixture.store.catalogMetadataSnapshot()
        #expect(after.windowsDriverSources.isEmpty)
        #expect(after.profiles == profilesBefore)
        #expect(try Data(contentsOf: original) == originalBytes)
        #expect(try Data(contentsOf: prepared) == preparedBytes)
        let retainedOriginalAttributes = try FileManager.default.attributesOfItem(atPath: original.path)
        let retainedPreparedAttributes = try FileManager.default.attributesOfItem(atPath: prepared.path)
        let retainedOriginalInode = try #require(retainedOriginalAttributes[.systemFileNumber] as? NSNumber)
        let retainedPreparedInode = try #require(retainedPreparedAttributes[.systemFileNumber] as? NSNumber)
        #expect(retainedOriginalInode == originalInode)
        #expect(retainedPreparedInode == preparedInode)
        let reopened = CatalogStore(catalogURL: fixture.root.appendingPathComponent("catalog.sqlite3"))
        #expect(try await reopened.catalogMetadataSnapshot().windowsDriverSources.isEmpty)
    }

    @Test("stale deletion revision preserves the latest source record")
    func staleRevisionCannotRemoveNewInspection() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try await fixture.prepareCatalog()
        var updated = fixture.source
        updated.displayHint = "New inspection"
        _ = try await fixture.store.applyCatalogMetadataMutation(.upsertWindowsDriverSource(updated))
        let before = try await fixture.store.catalogMetadataSnapshot().windowsDriverSources
        #expect(before.first?.revision == 2)

        await #expect(throws: ServiceError.self) {
            _ = try await fixture.store.applyCatalogMetadataMutation(.removeWindowsDriverSource(
                .init(id: fixture.source.id, expectedRevision: fixture.source.revision)
            ))
        }

        #expect(try await fixture.store.catalogMetadataSnapshot().windowsDriverSources == before)
    }

    private struct Fixture {
        let root: URL
        let store: CatalogStore
        let image: ManagedBootImage
        let source: WindowsDriverSourceRecord

        init() throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent("ipxease-driver-removal-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
            let imageID = UUID()
            image = ManagedBootImage(
                id: imageID, originalFilename: "synthetic.iso", storedFilename: "\(imageID.uuidString).iso",
                byteCount: 1_024, sha256: String(repeating: "a", count: 64), importedAt: Date(timeIntervalSince1970: 1_700_000_000),
                classification: ISOClassification(
                    family: .ubuntu, displayName: "Synthetic catalog fixture", version: "24.04.2",
                    architecture: .x86_64, supportedFirmware: [.uefiX64], requiredRelativePaths: [],
                    recipeID: nil, kernelArguments: []
                ), state: .ready
            )
            source = WindowsDriverSourceRecord(
                sourceKind: .extractedDirectory, sourceName: "Synthetic drivers", displayHint: "Owned fixture",
                sourceSHA256: String(repeating: "b", count: 64), sourceByteCount: 1_024,
                disposition: .inventoryReady, infRecordCount: 1, architectureCount: 1, hardwareIDCount: 1,
                inspectedAt: Date(timeIntervalSince1970: 1_700_000_001),
                createdAt: Date(timeIntervalSince1970: 1_700_000_001),
                updatedAt: Date(timeIntervalSince1970: 1_700_000_001)
            )
        }

        func prepareCatalog() async throws {
            try await store.save(ImageCatalog(revision: 1, images: [image]))
            _ = try await store.applyCatalogMetadataMutation(.upsertWindowsDriverSource(source))
        }

        func payloadReference() throws -> WindowsDriverDeliveryReference {
            .init(sourceID: source.id, manifest: .init(
                kind: .metadata,
                relativePath: try ManagedRelativePath("DriverPayloads/\(source.id.uuidString)/manifest.json"),
                byteCount: 128, sha256: String(repeating: "c", count: 64)
            ))
        }

        func remove() { try? FileManager.default.removeItem(at: root) }
    }
}
