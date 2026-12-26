import Darwin
import Foundation
import PXECore
import PXEServiceKit
import Testing
@testable import PXEStudioApp

@Suite("Completed download file authority")
@MainActor
struct CompletedDownloadAccessTests {
    enum InvalidJob: CaseIterable {
        case unknownID, downloading, unverified, imported, wrongJobDirectory, traversal
    }

    enum UnsafeFile: CaseIterable {
        case missing, changedSize, symlink, hardlink, directory, writableByOthers, fifo
    }

    @Test("an exact completed job discloses its private retained ISO")
    func completedFile() throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }

        let url = try InProcessStudioService.completedDownloadFileURL(
            for: fixture.job.id, in: .init(jobs: [fixture.job]), baseRoot: fixture.root
        )

        #expect(url == fixture.file)
        #expect(try Data(contentsOf: url) == fixture.bytes)
    }

    @Test("job state and exact identity cannot authorize a different retained path", arguments: InvalidJob.allCases)
    func invalidJob(_ change: InvalidJob) throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        var job = fixture.job
        var requestedID = job.id
        switch change {
        case .unknownID: requestedID = UUID()
        case .downloading:
            job.state = .downloading
            job.completedAt = nil
        case .unverified:
            job.verificationState = .pending
            job.actualSHA256 = nil
        case .imported:
            job.destinationMode = .managedLibrary
            job.automaticallyImport = true
        case .wrongJobDirectory:
            job.completedRelativePath = "completed/\(UUID().uuidString)/\(job.filename)"
        case .traversal:
            job.completedRelativePath = "completed/../../outside.iso"
        }

        #expect(throws: (any Error).self) {
            try InProcessStudioService.completedDownloadFileURL(
                for: requestedID, in: .init(jobs: [job]), baseRoot: fixture.root
            )
        }
    }

    @Test("missing, changed and non-private retained files cannot be revealed", arguments: UnsafeFile.allCases)
    func unsafeFile(_ change: UnsafeFile) throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let manager = FileManager.default
        switch change {
        case .missing: try manager.removeItem(at: fixture.file)
        case .changedSize: try Data([1, 2]).write(to: fixture.file)
        case .symlink:
            try manager.removeItem(at: fixture.file)
            try manager.createSymbolicLink(at: fixture.file, withDestinationURL: fixture.outsideFile)
        case .hardlink:
            try manager.linkItem(at: fixture.file, to: fixture.parent.appendingPathComponent("second-link.iso"))
        case .directory:
            try manager.removeItem(at: fixture.file)
            try manager.createDirectory(at: fixture.file, withIntermediateDirectories: false)
        case .writableByOthers:
            try manager.setAttributes([.posixPermissions: 0o666], ofItemAtPath: fixture.file.path)
        case .fifo:
            try manager.removeItem(at: fixture.file)
            try #require(mkfifo(fixture.file.path, 0o600) == 0)
        }

        #expect(throws: (any Error).self) {
            try InProcessStudioService.completedDownloadFileURL(
                for: fixture.job.id, in: .init(jobs: [fixture.job]), baseRoot: fixture.root
            )
        }
    }

    @Test("directory aliases cannot substitute an external file with the same name")
    func intermediateSymlink() throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let jobDirectory = fixture.file.deletingLastPathComponent()
        let substitute = fixture.parent.appendingPathComponent("substitute", isDirectory: true)
        try FileManager.default.moveItem(at: jobDirectory, to: substitute)
        try FileManager.default.createSymbolicLink(at: jobDirectory, withDestinationURL: substitute)

        #expect(throws: (any Error).self) {
            try InProcessStudioService.completedDownloadFileURL(
                for: fixture.job.id, in: .init(jobs: [fixture.job]), baseRoot: fixture.root
            )
        }
    }

    @Test("a shared Downloads directory does not gain local file authority")
    func unsafeDirectoryPermissions() throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let downloads = fixture.root.appendingPathComponent("Library/Support/Downloads")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: downloads.path)

        #expect(throws: (any Error).self) {
            try InProcessStudioService.completedDownloadFileURL(
                for: fixture.job.id, in: .init(jobs: [fixture.job]), baseRoot: fixture.root
            )
        }
    }

    @Test("the local facade rechecks retained history before every file disclosure")
    func facadeUsesCurrentCatalog() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let state = fixture.root.appendingPathComponent("State", isDirectory: true)
        try FileManager.default.createDirectory(
            at: state, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        try Data("{}".utf8).write(to: state.appendingPathComponent("data-root-migration.json"))
        let runner = UnavailableRunner()
        let service = InProcessStudioService(baseRoot: fixture.root, runner: runner)
        let initial = try await service.listDownloads()
        let provider = try #require(initial.providers.first)
        let artifact = try #require(provider.artifacts.first)
        var completed = fixture.job
        completed.providerID = provider.providerID
        completed.providerVersion = provider.version
        completed.providerManifestSHA256 = try #require(initial.providerManifestSHA256[provider.providerID])
        completed.artifactID = artifact.id
        var queued = completed
        queued.state = .queued
        queued.verificationState = .pending
        queued.receivedByteCount = 0
        queued.actualSHA256 = nil
        queued.completedAt = nil
        queued.completedRelativePath = nil
        queued.events = [.init(sequence: 0, kind: .queued, message: "Queued fixture.")]
        completed.events = queued.events
        let store = CatalogStore(catalogURL: fixture.root.appendingPathComponent("Library/catalog.sqlite3"))
        _ = try await store.insertDownloadJob(queued, expectedRevision: initial.revision)
        let committed = try await store.updateDownloadJob(completed, advanceRevision: true)

        let url = try await service.completedDownloadFileURL(for: completed.id)
        #expect(url == fixture.file)
        _ = try await store.removeDownloadJob(id: completed.id, expectedRevision: committed.revision)

        await #expect(throws: (any Error).self) {
            try await service.completedDownloadFileURL(for: completed.id)
        }
        #expect(FileManager.default.fileExists(atPath: fixture.file.path))
        #expect(runner.calls.isEmpty)
    }

    @Test("the legacy facade does not infer authority from an arbitrary job UUID")
    func legacyFacadeUnavailable() async {
        let service: any StudioServiceFacade = ProductionStudioService()
        await #expect(throws: StudioServiceError.self) {
            try await service.completedDownloadFileURL(for: UUID())
        }
    }

    private struct Fixture {
        let parent: URL
        let root: URL
        let file: URL
        let outsideFile: URL
        let bytes = Data([42])
        let job: DownloadJob

        init() throws {
            parent = FileManager.default.temporaryDirectory
                .appendingPathComponent("pxease-download-access-\(UUID().uuidString)", isDirectory: true)
            root = parent.appendingPathComponent("workspace", isDirectory: true)
            let id = UUID()
            let now = Date()
            job = DownloadJob(
                id: id,
                providerID: "org.example.provider",
                providerVersion: SemanticVersion("1.0.0")!,
                providerManifestSHA256: String(repeating: "a", count: 64),
                artifactID: "recovery",
                artifactDisplayName: "Recovery installer",
                filename: "recovery.iso",
                destinationMode: .downloadOnly,
                automaticallyImport: false,
                state: .completed,
                verificationState: .verified,
                expectedByteCount: 1,
                receivedByteCount: 1,
                expectedSHA256: String(repeating: "b", count: 64),
                actualSHA256: String(repeating: "b", count: 64),
                stagingRelativePath: "jobs/\(id.uuidString).part",
                completedRelativePath: "completed/\(id.uuidString)/recovery.iso",
                createdAt: now,
                updatedAt: now,
                completedAt: now
            )
            file = root.appendingPathComponent("Library/Support/Downloads/\(job.completedRelativePath!)")
            outsideFile = parent.appendingPathComponent("outside.iso")
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            var directory = root
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            for component in ["Library", "Support", "Downloads", "completed", id.uuidString] {
                directory.appendPathComponent(component, isDirectory: true)
                try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            }
            try bytes.write(to: file)
            try bytes.write(to: outsideFile)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }

        func cleanup() { try? FileManager.default.removeItem(at: parent) }
    }
}

@MainActor
private final class UnavailableRunner: PrivilegedRunnerServicing {
    var calls: [String] = []

    func start(
        configuration: StudioServerConfiguration,
        hostsProxyDHCPForUserAccount: DaemonUserAccount?
    ) async throws -> StudioSnapshot {
        calls.append("start")
        throw StudioServiceError.helperUnavailable
    }

    func stop() async throws -> StudioSnapshot {
        calls.append("stop")
        throw StudioServiceError.helperUnavailable
    }

    func installMiniTFTPPayload(manifest: MiniTFTPPayloadManifest, payloadRoot: URL) async throws -> MiniTFTPPayloadInstallResult {
        calls.append("install")
        throw StudioServiceError.helperUnavailable
    }

    func refreshSnapshot() async throws -> StudioSnapshot {
        calls.append("refresh")
        throw StudioServiceError.helperUnavailable
    }

    func prepareDataRoot(at targetRoot: URL) async throws -> DataRootMigrationDisposition {
        calls.append("prepareRoot")
        throw StudioServiceError.helperUnavailable
    }

    func launchTestClient(interfaceName: String, firmware: FirmwareMode, diskMegabytes: Int, displayCocoa: Bool) async throws -> TestClientStatus {
        calls.append("testClient")
        throw StudioServiceError.helperUnavailable
    }

    func stopTestClient() async throws -> TestClientStatus { throw StudioServiceError.helperUnavailable }
    func testClientStatus() async throws -> TestClientStatus { throw StudioServiceError.helperUnavailable }
    func heartbeat() async throws -> StudioSnapshot { throw StudioServiceError.helperUnavailable }
    func prepareForApplicationTermination() {}
}
