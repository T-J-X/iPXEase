import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Scoped Windows hardware-test catalogue")
struct WindowsCaptureCatalogueTests {
    @Test("test catalogue retains only the requested profile and invents no admissions")
    func publishesOnlyExplicitTestScope() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let publisher = fixture.publisher()
        let publication = try await publisher.publishQualificationCaptureCatalogue(
            catalog: fixture.catalog,
            profiles: [fixture.profile],
            serverAddress: "192.0.2.80",
            httpPort: 8080
        )
        let manifest = try JSONDecoder().decode(
            BootGenerationManifest.self,
            from: Data(contentsOf: publication.generationURL.appendingPathComponent("manifest.json"))
        )
        #expect(manifest.publicationKind == .catalogue)
        #expect(manifest.profileIDs == [fixture.profile.id])
        #expect(manifest.imageIDs == [fixture.image.id])
        #expect(manifest.qualificationAdmissions == [])
        #expect(manifest.qualificationRequiredProfileIDs == [])
        let entries = try #require(manifest.catalogueSnapshot?.entries)
        #expect(entries.count == 1)
        #expect(entries.first?.title == "Test: \(fixture.profile.name)")
        #expect(entries.first?.subtitle == fixture.image.classification.version)
        #expect(entries.first?.allowedFirmware == [.uefiX64])
        #expect(manifest.assets.isEmpty)
    }

    @Test("ordinary catalogue entry remains forbidden for capture publishers")
    func normalCatalogueCannotBypassCaptureScope() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let publisher = fixture.publisher()
        await #expect(throws: ServiceError.self) {
            try await publisher.publishCatalogue(
                catalog: fixture.catalog, profiles: [fixture.profile],
                serverAddress: "192.0.2.80", httpPort: 8080
            )
        }
    }

    @Test("a different profile and an expanded catalogue cannot enter test scope")
    func rejectsExpandedOrDifferentScope() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let publisher = fixture.publisher()
        var other = fixture.profile
        other.id = UUID()
        await #expect(throws: ServiceError.self) {
            try await publisher.publishQualificationCaptureCatalogue(
                catalog: fixture.catalog, profiles: [other],
                serverAddress: "192.0.2.80", httpPort: 8080
            )
        }
        await #expect(throws: ServiceError.self) {
            try await publisher.publishQualificationCaptureCatalogue(
                catalog: fixture.catalog, profiles: [fixture.profile, other],
                serverAddress: "192.0.2.80", httpPort: 8080
            )
        }
        await #expect(throws: ServiceError.self) {
            try await publisher.publishPreparedSelection(
                catalog: fixture.catalog, profile: other,
                catalogueGenerationID: UUID(), capabilityRoute: "/unused",
                clientBinding: "001122334455", serverAddress: "192.0.2.80", httpPort: 8080
            )
        }
    }

    @Test("test catalogue requires an explicitly scoped publisher")
    func rejectsMissingCaptureAuthority() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let publisher = BootScriptPublisher(libraryRoot: fixture.root, faultInjector: { _, _ in })
        await #expect(throws: ServiceError.self) {
            try await publisher.publishQualificationCaptureCatalogue(
                catalog: fixture.catalog, profiles: [fixture.profile],
                serverAddress: "192.0.2.80", httpPort: 8080
            )
        }
    }

    private struct Fixture {
        let root: URL
        let image: ManagedBootImage
        let profile: BootProfile
        var catalog: ImageCatalog { ImageCatalog(revision: 1, images: [image]) }

        init() throws {
            root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
                .appendingPathComponent("IPXeaseCaptureCatalogue-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
            let id = UUID()
            // Metadata mechanics only: no source ISO or qualification record is
            // installed or exercised by this fixture.
            let qualification = WindowsMediaQualification(
                isoSHA256: String(repeating: "a", count: 64), isoByteCount: 1_024,
                displayName: "Windows metadata fixture",
                metadata: WindowsMediaMetadata(
                    qualificationID: "metadata-only-fixture", build: 26_100,
                    servicingBuild: 1, language: "en-US", bootIndex: 2,
                    editions: ["Windows metadata fixture"]
                ), requiredFiles: []
            )
            image = ManagedBootImage(
                id: id, originalFilename: "metadata-fixture.iso", storedFilename: "\(id.uuidString).iso",
                byteCount: qualification.isoByteCount, sha256: qualification.isoSHA256,
                importedAt: Date(timeIntervalSince1970: 1_700_000_000),
                classification: qualification.classification(), state: .ready
            )
            profile = BootProfile(
                name: "Explicit hardware test", imageID: id, isDefault: true,
                allowedFirmware: [.legacyBIOS, .uefiX64]
            )
        }

        func publisher() -> BootScriptPublisher {
            BootScriptPublisher(
                libraryRoot: root, faultInjector: { _, _ in },
                qualificationCaptureImageID: image.id,
                qualificationCaptureProfileID: profile.id,
                qualificationCaptureFirmware: .uefiX64,
                qualificationCaptureSourceMode: .authenticatedSession
            )
        }

        func remove() { try? FileManager.default.removeItem(at: root) }
    }
}
