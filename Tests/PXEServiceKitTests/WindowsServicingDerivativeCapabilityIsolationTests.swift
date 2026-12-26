import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Derivative catalogue capability isolation")
struct WindowsServicingDerivativeCapabilityIsolationTests {
    private let refused = ServiceError.invalidConfiguration(
        "An unqualified derived Windows generation needs its exact active verified capture authority.")

    @Test("the real ordinary capability reader refuses a derivative-bearing Active catalogue")
    func ordinaryReaderCannotTakeCaptureCapability() async throws {
        let fixture = try Fixture(derivative: true)
        defer { fixture.remove() }
        // First prove the private manifest is a readable, selectable fixture;
        // refusal below must come from capture authority, not corrupt metadata.
        let selected = try fixture.store.activeCatalogueSelection(token: fixture.token,
            verificationCache: BootPublicationVerificationCache())
        #expect(selected.generationID == fixture.generationID)
        #expect(selected.entry.profile?.profileID == fixture.profile.id)
        let publisher = BootScriptPublisher(libraryRoot: fixture.root, faultInjector: { _, _ in })
        await #expect(throws: refused) {
            _ = try await publisher.activeCatalogueEntry(catalogueGenerationID: fixture.generationID,
                capabilityToken: fixture.token)
        }
        try fixture.assertUnchanged()
    }

    @Test("ordinary prepared-selection use refuses before reading media or creating another generation")
    func ordinaryPreparationCannotReuseCaptureCapability() async throws {
        let fixture = try Fixture(derivative: true)
        defer { fixture.remove() }
        let publisher = BootScriptPublisher(libraryRoot: fixture.root, faultInjector: { _, _ in })
        await #expect(throws: refused) {
            _ = try await publisher.publishPreparedSelection(catalog: fixture.catalog, profile: fixture.profile,
                catalogueGenerationID: fixture.generationID, capabilityRoute: fixture.capabilityRoute,
                clientBinding: "020000000037", serverAddress: "192.0.2.80", httpPort: 8080)
        }
        try fixture.assertUnchanged()
        #expect(!FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("Images").path))
        #expect(!FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("Assets").path))
    }

    @Test("the same real reader accepts an ordinary schema-6 catalogue without derivative authority")
    func ordinaryCatalogueRemainsReadable() async throws {
        let fixture = try Fixture(derivative: false)
        defer { fixture.remove() }
        let publisher = BootScriptPublisher(libraryRoot: fixture.root, faultInjector: { _, _ in })
        let entry = try await publisher.activeCatalogueEntry(catalogueGenerationID: fixture.generationID,
            capabilityToken: fixture.token)
        #expect(entry.profile?.profileID == fixture.profile.id)
        #expect(entry.selectionCapability?.token == fixture.token)
        try fixture.assertUnchanged()
    }

    /// Exclusively owned private metadata, with no ISO/WIM, real key, signer,
    /// token authority, worker or service. It intentionally creates no media
    /// paths: a successful source read/preparation would be a regression.
    private struct Fixture {
        let root: URL
        let store: BootPublicationStore
        let generationID: UUID
        let token: String
        let capabilityRoute: String
        let profile: BootProfile
        let catalog: ImageCatalog
        let originalManifest: Data
        let originalDigest: Data

        init(derivative: Bool) throws {
            let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
                .appendingPathComponent("IPXeaseDerivativeCapability-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700])
            let generationID = UUID()
            let store = try BootPublicationStore(libraryRoot: root)
            var staging: URL?
            do {
                let binding = try Self.binding()
                let token = String(repeating: "1", count: 64)
                let capability = try BootCatalogueSelectionCapability(generationID: generationID, token: token)
                let profile = BootProfile(id: binding.profileID, name: "Synthetic derivative test",
                    imageID: binding.imageID, isEnabled: true, isDefault: true, allowedFirmware: [.uefiX64],
                    windowsSMBMode: .authenticatedSession, revision: binding.profileRevision)
                let coreImage = BootImage(id: binding.imageID, displayName: "Synthetic Windows",
                    sourceFilename: "never-created.iso", sha256: binding.sourceImageSHA256,
                    byteCount: binding.sourceImageByteCount,
                    operatingSystem: .init(family: .windows, name: "Synthetic Windows", architecture: .x86_64),
                    status: .ready, relativeISOPath: try ManagedRelativePath("Images/never-created.iso"),
                    supportedFirmware: [.uefiX64])
                let media = try BootCatalogueVerifiedMediaIdentity(managedImage: coreImage)
                let reference = try BootCatalogueProfileReference(profile: profile, image: coreImage, media: media)
                let entry = try BootCatalogueEntry(profile: reference, title: "Synthetic test", cacheState: .unloaded,
                    selectionCapability: capability)
                let catalogue = try BootCatalogueSnapshot(generationID: generationID, revision: 1, entries: [entry])
                let fallback = Data("#!ipxe\nexit\n".utf8)
                let scriptPath = "Profiles/selection-\(token).ipxe"
                let manifest = BootGenerationManifest(schemaVersion: 6, generationID: generationID,
                    operationID: nil, createdAt: Date(), catalogSchemaVersion: ImageCatalog.currentSchemaVersion,
                    catalogRevision: binding.catalogRevision, catalogSHA256: String(repeating: "a", count: 64),
                    endpoint: try HTTPServerEndpoint(address: IPv4Address("192.0.2.80"), port: 8080),
                    imageIDs: [binding.imageID], profileIDs: [binding.profileID], menuEntries: [],
                    menuDefaultEntryID: nil, menuTimeoutMilliseconds: 5_000, publicationKind: .catalogue,
                    qualificationRequiredProfileIDs: [], qualificationAdmissions: [], catalogueSnapshot: catalogue,
                    windowsServicingDerivative: derivative ? binding : nil,
                    scripts: [BootGenerationScript(route: "/\(capability.selectionPath.rawValue)",
                        relativePath: scriptPath, byteCount: fallback.count,
                        sha256: WindowsServicingEncoding.sha256(fallback))], assets: [])
                let manifestData = try WindowsServicingEncoding.data(manifest)
                let digestData = Data((WindowsServicingEncoding.sha256(manifestData) + "\n").utf8)
                try store.prepareRoots()
                let stage = try store.createStagingDirectory(generationID: generationID)
                staging = stage
                let scripts = stage.appendingPathComponent("Profiles", isDirectory: true)
                try FileManager.default.createDirectory(at: scripts, withIntermediateDirectories: false,
                    attributes: [.posixPermissions: 0o700])
                try Self.writeImmutable(fallback, to: stage.appendingPathComponent(scriptPath))
                try Self.writeImmutable(manifestData, to: stage.appendingPathComponent(BootPublicationStore.manifestFilename))
                try Self.writeImmutable(digestData, to: stage.appendingPathComponent(BootPublicationStore.manifestDigestFilename))
                guard chmod(scripts.path, 0o550) == 0 else { throw FixtureError.filesystem }
                guard chmod(stage.path, 0o500) == 0 else { throw FixtureError.filesystem }
                _ = try store.commit(stagingURL: stage, generationID: generationID)
                staging = nil
                try store.grantDataPlaneAccess(to: generationID)
                try store.replacePointer(named: BootPublicationStore.activePointerName, with: generationID)
                let image = ManagedBootImage(id: binding.imageID, originalFilename: "never-created.iso",
                    storedFilename: "never-created.iso", byteCount: binding.sourceImageByteCount,
                    sha256: binding.sourceImageSHA256, importedAt: Date(),
                    classification: ISOClassification(family: .windows11, displayName: "Synthetic Windows",
                        architecture: .x86_64, supportedFirmware: [.uefiX64], requiredRelativePaths: ["sources/boot.wim"]),
                    state: .ready, extractedAssetIntegrity: [ExtractedAssetIntegrityRecord(
                        relativePath: "sources/boot.wim", byteCount: binding.inputWIMByteCount, sha256: binding.inputWIMSHA256)])
                self.root = root; self.store = store; self.generationID = generationID; self.token = token
                capabilityRoute = "/" + capability.selectionPath.rawValue
                self.profile = profile; catalog = ImageCatalog(revision: binding.catalogRevision, images: [image])
                originalManifest = manifestData; originalDigest = digestData
            } catch {
                if let staging { try? store.removeStagingDirectory(at: staging) }
                try? store.removeGeneration(at: store.generationURL(for: generationID))
                try? FileManager.default.removeItem(at: root)
                throw error
            }
        }

        func assertUnchanged() throws {
            #expect(try store.pointerState().active == generationID)
            let generation = store.generationURL(for: generationID)
            #expect(try Data(contentsOf: generation.appendingPathComponent(BootPublicationStore.manifestFilename)) == originalManifest)
            #expect(try Data(contentsOf: generation.appendingPathComponent(BootPublicationStore.manifestDigestFilename)) == originalDigest)
            let names = try FileManager.default.contentsOfDirectory(atPath: store.generationsRoot.path)
            #expect(names == [generationID.uuidString.lowercased()])
        }

        func remove() {
            try? store.removeGeneration(at: store.generationURL(for: generationID))
            try? FileManager.default.removeItem(at: root)
        }

        private static func writeImmutable(_ data: Data, to url: URL) throws {
            try data.write(to: url, options: .withoutOverwriting)
            guard chmod(url.path, 0o440) == 0 else { throw FixtureError.filesystem }
        }

        private static func binding() throws -> WindowsServicingQualificationDerivativeBinding {
            let fields: [String: Any] = [
                "candidateID": "01111111-1111-4111-8111-111111111111",
                "imageID": "02222222-2222-4222-8222-222222222222",
                "profileID": "03333333-3333-4333-8333-333333333333",
                "catalogRevision": 7, "profileRevision": 4,
                "sourceImageSHA256": String(repeating: "a", count: 64), "sourceImageByteCount": 4_096,
                "inputWIMSHA256": String(repeating: "b", count: 64), "inputWIMByteCount": 512,
                "outputWIMSHA256": String(repeating: "c", count: 64), "outputWIMByteCount": 768,
                "manifestSHA256": String(repeating: "d", count: 64), "receiptSHA256": String(repeating: "e", count: 64),
                "workerPublicKeySHA256": String(repeating: "f", count: 64)
            ]
            let binding = try JSONDecoder().decode(WindowsServicingQualificationDerivativeBinding.self,
                from: JSONSerialization.data(withJSONObject: fields))
            try binding.validate()
            return binding
        }
    }
    private enum FixtureError: Error { case filesystem }
}
