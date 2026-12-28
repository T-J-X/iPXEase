import Foundation
import PXECore
import SQLite3
import Testing
@testable import PXEServiceKit

@Suite("Durable download-provider catalog")
struct DownloadProviderCatalogTests {
    @Test("A persisted download keeps its own exact paths across a catalog reopen")
    func retainedPathBinding() async throws {
        let root = try downloadCatalogDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("catalog.sqlite3")
        let store = CatalogStore(catalogURL: url)
        let provider = try DownloadProviderManifest.verifiedBuiltInUbuntu()
        let artifact = try provider.manifest.artifact(id: "ubuntu-24.04.4-desktop-amd64")
        let installed = try await store.installDownloadProvider(provider, activate: true, expectedRevision: 0)
        let id = UUID()
        let created = Date(timeIntervalSince1970: 1_780_000_100)
        let job = DownloadJob(
            id: id, providerID: provider.manifest.providerID, providerVersion: provider.manifest.version,
            providerManifestSHA256: provider.manifestSHA256, artifactID: artifact.id,
            artifactDisplayName: artifact.displayName, filename: artifact.filename,
            destinationMode: .downloadOnly, automaticallyImport: false,
            expectedByteCount: artifact.byteCount, expectedSHA256: artifact.sha256,
            stagingRelativePath: "jobs/\(id.uuidString).part", createdAt: created, updatedAt: created,
            events: [.init(sequence: 0, timestamp: created, kind: .queued, message: "Download queued.")]
        )
        _ = try await store.insertDownloadJob(job, expectedRevision: installed.revision)

        func changeRow(_ statement: String) throws {
            var database: OpaquePointer?
            let opened = sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READWRITE, nil)
            defer { sqlite3_close_v2(database) }
            try #require(opened == SQLITE_OK)
            try #require(sqlite3_exec(database, statement, nil, nil, nil) == SQLITE_OK)
            try #require(sqlite3_changes(database) == 1)
        }

        for mutation in [
            "staging_relative_path = 'jobs/\(UUID().uuidString).part'",
            "completed_relative_path = 'completed/\(id.uuidString)/other.iso'",
            "staging_relative_path = staging_relative_path || char(0) || 'tail'",
            "filename = CAST(filename AS BLOB)"
        ] {
            try changeRow("UPDATE download_job SET \(mutation)")
            let reopened = CatalogStore(catalogURL: url)
            await #expect(throws: ServiceError.self) { _ = try await reopened.downloadJob(id: id) }
            await #expect(throws: ServiceError.self) { _ = try await reopened.downloadListing() }
            try changeRow("""
                UPDATE download_job SET staging_relative_path = 'jobs/\(id.uuidString).part',
                    completed_relative_path = NULL, filename = CAST(filename AS TEXT)
                """)
            #expect(try await reopened.downloadJob(id: id) == job)
        }

        var historical = job
        historical.stagingRelativePath = "downloads/\(id.uuidString.lowercased()).partial"
        try changeRow("UPDATE download_job SET staging_relative_path = '\(historical.stagingRelativePath)'")
        let migrated = CatalogStore(catalogURL: url)
        #expect(try await migrated.downloadJob(id: id) == historical)
        #expect(try await migrated.downloadListing().jobs == [historical])
    }

    @Test("provider and resumable job history are immutable, revisioned, and restart-stable")
    func providerAndJobLifecycle() async throws {
        let root = try downloadCatalogDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let databaseURL = root.appendingPathComponent("catalog.sqlite3")
        let store = CatalogStore(catalogURL: databaseURL)
        let provider = try DownloadProviderManifest.verifiedBuiltInUbuntu()
        let artifact = try provider.manifest.artifact(id: "ubuntu-24.04.4-desktop-amd64")

        let installed = try await store.installDownloadProvider(
            provider,
            activate: true,
            expectedRevision: 0,
            installedAt: Date(timeIntervalSince1970: 1_780_000_000)
        )
        #expect(installed.revision == 1)
        #expect(installed.providers == [provider.manifest])
        #expect(installed.providerManifestSHA256[provider.manifest.providerID] == provider.manifestSHA256)

        let idempotent = try await store.installDownloadProvider(
            provider,
            activate: true,
            expectedRevision: 1
        )
        #expect(idempotent.revision == 1)

        let jobID = UUID(uuidString: "44000000-0000-0000-0000-000000000001")!
        let createdAt = Date(timeIntervalSince1970: 1_780_000_100)
        var job = DownloadJob(
            id: jobID,
            providerID: provider.manifest.providerID,
            providerVersion: provider.manifest.version,
            providerManifestSHA256: provider.manifestSHA256,
            artifactID: artifact.id,
            artifactDisplayName: artifact.displayName,
            filename: artifact.filename,
            destinationMode: .managedLibrary,
            automaticallyImport: true,
            expectedByteCount: artifact.byteCount,
            expectedSHA256: artifact.sha256,
            stagingRelativePath: "jobs/\(jobID.uuidString).part",
            createdAt: createdAt,
            updatedAt: createdAt,
            events: [.init(
                id: UUID(uuidString: "44000000-0000-0000-0000-000000000002")!,
                sequence: 0,
                timestamp: createdAt,
                kind: .queued,
                message: "Download queued."
            )]
        )
        let inserted = try await store.insertDownloadJob(job, expectedRevision: 1)
        #expect(inserted.revision == 2)
        #expect(inserted.jobs == [job])

        var renamed = job
        renamed.filename = "different.iso"
        await #expect(throws: ServiceError.self) {
            _ = try await store.updateDownloadJob(renamed, advanceRevision: false)
        }

        job.state = .downloading
        job.receivedByteCount = 8 * 1_024 * 1_024
        job.sourceID = artifact.sources[0].id
        job.sourceURL = artifact.sources[0].url
        job.resolvedURL = artifact.sources[0].url
        job.etag = "\"ubuntu-24.04.4\""
        job.updatedAt = createdAt.addingTimeInterval(1)
        job.events.append(.init(
            id: UUID(uuidString: "44000000-0000-0000-0000-000000000003")!,
            sequence: 1,
            timestamp: job.updatedAt,
            kind: .sourceSelected,
            message: "Canonical releases selected."
        ))
        let progress = try await store.updateDownloadJob(job, advanceRevision: false)
        #expect(progress.revision == 2)
        #expect(progress.jobs.first?.receivedByteCount == job.receivedByteCount)

        job.state = .paused
        job.updatedAt = createdAt.addingTimeInterval(2)
        job.events.append(.init(
            id: UUID(uuidString: "44000000-0000-0000-0000-000000000004")!,
            sequence: 2,
            timestamp: job.updatedAt,
            kind: .paused,
            message: "Download paused with a strong ETag."
        ))
        let paused = try await store.updateDownloadJob(job, advanceRevision: true)
        #expect(paused.revision == 3)

        let reopened = try await CatalogStore(catalogURL: databaseURL).downloadListing()
        #expect(reopened == paused)

        job.state = .cancelled
        job.completedAt = createdAt.addingTimeInterval(3)
        job.updatedAt = job.completedAt!
        job.events.append(.init(
            id: UUID(uuidString: "44000000-0000-0000-0000-000000000005")!,
            sequence: 3,
            timestamp: job.updatedAt,
            kind: .cancelled,
            message: "Download cancelled."
        ))
        let cancelled = try await store.updateDownloadJob(job, advanceRevision: true)
        #expect(cancelled.revision == 4)
        let removed = try await store.removeDownloadJob(id: jobID, expectedRevision: 4)
        #expect(removed.revision == 5)
        #expect(removed.jobs.isEmpty)
    }

    @Test("job creation rejects stale revisions and provider digest substitution")
    func staleAndSubstitutedJob() async throws {
        let root = try downloadCatalogDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        let provider = try DownloadProviderManifest.verifiedBuiltInUbuntu()
        let artifact = try provider.manifest.artifact(id: "ubuntu-24.04.4-desktop-amd64")
        _ = try await store.installDownloadProvider(provider, activate: true, expectedRevision: 0)

        func candidate(digest: String) -> DownloadJob {
            let id = UUID()
            return DownloadJob(
                id: id,
                providerID: provider.manifest.providerID,
                providerVersion: provider.manifest.version,
                providerManifestSHA256: digest,
                artifactID: artifact.id,
                artifactDisplayName: artifact.displayName,
                filename: artifact.filename,
                destinationMode: .downloadOnly,
                automaticallyImport: false,
                expectedByteCount: artifact.byteCount,
                expectedSHA256: artifact.sha256,
                stagingRelativePath: "jobs/\(id.uuidString).part",
                events: [.init(sequence: 0, kind: .queued, message: "Download queued.")]
            )
        }
        await #expect(throws: ServiceError.self) {
            _ = try await store.insertDownloadJob(candidate(digest: provider.manifestSHA256), expectedRevision: 0)
        }
        await #expect(throws: ServiceError.self) {
            _ = try await store.insertDownloadJob(candidate(digest: String(repeating: "a", count: 64)), expectedRevision: 1)
        }
    }
}

private func downloadCatalogDirectory() throws -> URL {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("PXEStudioDownloadCatalogTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}
