import CryptoKit
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Verified resumable downloads")
struct DownloadManagerTests {
    @Test("verified download-only bytes complete with provenance and durable history")
    func verifiedDownloadOnly() async throws {
        let fixture = try DownloadFixture()
        defer { fixture.cleanup() }
        let transport = ScriptedDownloadTransport(bytes: fixture.bytes, steps: [.success(etag: "\"fixture-v1\"")])
        let manager = try fixture.manager(transport: transport)
        let initial = try await manager.listing()

        _ = try await manager.createJob(.init(
            providerID: fixture.provider.manifest.providerID,
            providerVersion: fixture.provider.manifest.version,
            artifactID: fixture.artifact.id,
            destinationMode: .downloadOnly,
            automaticallyImport: false,
            expectedRevision: initial.revision
        ), commandID: fixture.jobID)

        let completed = try await waitForDownload(manager, id: fixture.jobID, state: .completed)
        #expect(completed.verificationState == .verified)
        #expect(completed.actualSHA256 == fixture.artifact.sha256)
        #expect(completed.receivedByteCount == Int64(fixture.bytes.count))
        #expect(completed.events.contains(where: { $0.kind == .verificationPassed }))
        let relative = try #require(completed.completedRelativePath)
        let downloaded = fixture.libraryRoot.appendingPathComponent("Support/Downloads/\(relative)")
        #expect(try Data(contentsOf: downloaded) == fixture.bytes)
        #expect((await transport.requests()).count == 1)

        let reopened = try DownloadManager(
            libraryRoot: fixture.libraryRoot,
            library: fixture.library,
            transport: transport,
            seedProvider: fixture.provider,
            minimumFreeSpaceReserve: 0,
            availableCapacity: { _ in .max }
        )
        #expect(try await reopened.listing().jobs.first(where: { $0.id == fixture.jobID }) == completed)
    }

    @Test("strong ETag resume appends an exact byte range")
    func strongValidatorResume() async throws {
        let fixture = try DownloadFixture()
        defer { fixture.cleanup() }
        let transport = ScriptedDownloadTransport(bytes: fixture.bytes, steps: [.success(etag: "\"fixture-v1\"")])
        let manager = try fixture.manager(transport: transport)
        let initial = try await manager.listing()
        let store = CatalogStore(catalogURL: fixture.libraryRoot.appendingPathComponent("catalog.sqlite3"))
        let prefixCount = fixture.bytes.count / 3
        let partialURL = fixture.libraryRoot.appendingPathComponent(
            "Support/Downloads/jobs/\(fixture.jobID.uuidString).part"
        )
        try Data(fixture.bytes.prefix(prefixCount)).write(to: partialURL)
        let now = Date()
        var job = fixture.job(state: .queued, at: now)
        _ = try await store.insertDownloadJob(job, expectedRevision: initial.revision)
        job.state = .paused
        job.receivedByteCount = Int64(prefixCount)
        job.etag = "\"fixture-v1\""
        job.sourceID = fixture.artifact.sources[0].id
        job.sourceURL = fixture.artifact.sources[0].url
        job.updatedAt = now.addingTimeInterval(1)
        job.events.append(.init(sequence: 1, timestamp: job.updatedAt, kind: .paused, message: "Paused."))
        let paused = try await store.updateDownloadJob(job, advanceRevision: true)

        _ = try await manager.controlJob(.init(
            jobID: fixture.jobID,
            action: .resume,
            expectedRevision: paused.revision
        ))
        _ = try await waitForDownload(manager, id: fixture.jobID, state: .completed)
        let request = try #require((await transport.requests()).first)
        #expect(request.resumeOffset == Int64(prefixCount))
        #expect(request.strongETag == "\"fixture-v1\"")
    }

    @Test("changed validator restarts from zero instead of mixing representations")
    func validatorChangeRestarts() async throws {
        let fixture = try DownloadFixture()
        defer { fixture.cleanup() }
        let transport = ScriptedDownloadTransport(bytes: fixture.bytes, steps: [
            .failure(DownloadTransportError.restartRequired),
            .success(etag: "\"fixture-v2\""),
        ])
        let manager = try fixture.manager(transport: transport)
        let initial = try await manager.listing()
        let store = CatalogStore(catalogURL: fixture.libraryRoot.appendingPathComponent("catalog.sqlite3"))
        let prefixCount = fixture.bytes.count / 4
        let partialURL = fixture.libraryRoot.appendingPathComponent(
            "Support/Downloads/jobs/\(fixture.jobID.uuidString).part"
        )
        try Data(fixture.bytes.prefix(prefixCount)).write(to: partialURL)
        let now = Date()
        var job = fixture.job(state: .queued, at: now)
        _ = try await store.insertDownloadJob(job, expectedRevision: initial.revision)
        job.state = .paused
        job.receivedByteCount = Int64(prefixCount)
        job.etag = "\"fixture-v1\""
        job.updatedAt = now.addingTimeInterval(1)
        job.events.append(.init(sequence: 1, timestamp: job.updatedAt, kind: .paused, message: "Paused."))
        let paused = try await store.updateDownloadJob(job, advanceRevision: true)

        _ = try await manager.controlJob(.init(
            jobID: fixture.jobID,
            action: .resume,
            expectedRevision: paused.revision
        ))
        let completed = try await waitForDownload(manager, id: fixture.jobID, state: .completed)
        let requests = await transport.requests()
        #expect(requests.map(\.resumeOffset) == [Int64(prefixCount), 0])
        #expect(completed.events.contains(where: { $0.kind == .restarted }))
    }

    @Test("mirror fallback succeeds without admitting the first source's bytes")
    func mirrorFallback() async throws {
        let fixture = try DownloadFixture(includeMirror: true)
        defer { fixture.cleanup() }
        let transport = ScriptedDownloadTransport(bytes: fixture.bytes, steps: [
            .failure(DownloadTransportError.invalidResponse("fixture mirror unavailable")),
            .success(etag: "\"fixture-v1\""),
        ])
        let manager = try fixture.manager(transport: transport)
        let initial = try await manager.listing()
        _ = try await manager.createJob(.init(
            providerID: fixture.provider.manifest.providerID,
            providerVersion: fixture.provider.manifest.version,
            artifactID: fixture.artifact.id,
            destinationMode: .downloadOnly,
            automaticallyImport: false,
            expectedRevision: initial.revision
        ), commandID: fixture.jobID)
        let completed = try await waitForDownload(manager, id: fixture.jobID, state: .completed)
        #expect(completed.retryCount == 1)
        #expect(completed.events.contains(where: { $0.kind == .mirrorFailed }))
        #expect((await transport.requests()).map(\.sourceURL.host) == ["primary.example", "mirror.example"])
    }

    @Test("checksum mismatch and low capacity fail without import or retained unverified bytes")
    func checksumAndCapacityFailures() async throws {
        let wrong = try DownloadFixture(expectedDigest: String(repeating: "a", count: 64))
        defer { wrong.cleanup() }
        let wrongTransport = ScriptedDownloadTransport(bytes: wrong.bytes, steps: [.success(etag: "\"fixture-v1\"")])
        let wrongManager = try wrong.manager(transport: wrongTransport)
        let wrongInitial = try await wrongManager.listing()
        _ = try await wrongManager.createJob(.init(
            providerID: wrong.provider.manifest.providerID,
            providerVersion: wrong.provider.manifest.version,
            artifactID: wrong.artifact.id,
            destinationMode: .managedLibrary,
            automaticallyImport: true,
            expectedRevision: wrongInitial.revision
        ), commandID: wrong.jobID)
        let failed = try await waitForDownload(wrongManager, id: wrong.jobID, state: .failed)
        #expect(failed.imageID == nil)
        #expect(failed.verificationState == .failed)
        #expect(failed.actualSHA256 != nil)
        #expect(failed.failureCode == "checksumMismatch")
        #expect((try await wrong.library.catalogSnapshot()).images.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: wrong.partialURL.path))

        let low = try DownloadFixture()
        defer { low.cleanup() }
        let lowTransport = ScriptedDownloadTransport(bytes: low.bytes, steps: [.success(etag: "\"unused\"")])
        let lowManager = try DownloadManager(
            libraryRoot: low.libraryRoot,
            library: low.library,
            transport: lowTransport,
            seedProvider: low.provider,
            minimumFreeSpaceReserve: 512,
            availableCapacity: { _ in 16 }
        )
        let lowInitial = try await lowManager.listing()
        _ = try await lowManager.createJob(.init(
            providerID: low.provider.manifest.providerID,
            providerVersion: low.provider.manifest.version,
            artifactID: low.artifact.id,
            destinationMode: .downloadOnly,
            automaticallyImport: false,
            expectedRevision: lowInitial.revision
        ), commandID: low.jobID)
        let capacityFailure = try await waitForDownload(lowManager, id: low.jobID, state: .failed)
        #expect(capacityFailure.failureCode == "insufficientCapacity")
        #expect((await lowTransport.requests()).isEmpty)
    }

    @Test("restart interrupts active work and preserves only strong-validator partials")
    func restartRecovery() async throws {
        let fixture = try DownloadFixture()
        defer { fixture.cleanup() }
        let store = CatalogStore(catalogURL: fixture.libraryRoot.appendingPathComponent("catalog.sqlite3"))
        var listing = try await store.downloadListing()
        listing = try await store.installDownloadProvider(
            fixture.provider,
            activate: true,
            expectedRevision: listing.revision
        )
        let prefixCount = fixture.bytes.count / 5
        let downloadsDirectory = fixture.libraryRoot.appendingPathComponent("Support/Downloads", isDirectory: true)
        let jobsDirectory = fixture.partialURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: jobsDirectory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: downloadsDirectory.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: jobsDirectory.path)
        try Data(fixture.bytes.prefix(prefixCount)).write(to: fixture.partialURL)
        let now = Date()
        var job = fixture.job(state: .queued, at: now)
        listing = try await store.insertDownloadJob(job, expectedRevision: listing.revision)
        job.state = .downloading
        job.receivedByteCount = Int64(prefixCount)
        job.etag = "\"fixture-v1\""
        job.updatedAt = now.addingTimeInterval(1)
        _ = try await store.updateDownloadJob(job, advanceRevision: false)

        let transport = ScriptedDownloadTransport(bytes: fixture.bytes, steps: [])
        let manager = try fixture.manager(transport: transport)
        let recovered = try #require(try await manager.listing().jobs.first)

        #expect(recovered.state == .interrupted)
        #expect(recovered.receivedByteCount == Int64(prefixCount))
        #expect(recovered.etag == "\"fixture-v1\"")
        #expect(recovered.events.last?.kind == .interrupted)
        #expect(try await manager.listing().revision == listing.revision + 1)
    }

    @Test("a paused job resumes against its exact retained provider after provider activation changes")
    func immutableProviderResume() async throws {
        let fixture = try DownloadFixture()
        defer { fixture.cleanup() }
        let transport = ScriptedDownloadTransport(bytes: fixture.bytes, steps: [
            .waitForCancellationWithDelayedCleanup,
            .success(etag: "\"fixture-v1\""),
        ])
        let manager = try fixture.manager(transport: transport)
        var listing = try await manager.listing()
        listing = try await manager.createJob(.init(
            providerID: fixture.provider.manifest.providerID,
            providerVersion: fixture.provider.manifest.version,
            artifactID: fixture.artifact.id,
            destinationMode: .downloadOnly,
            automaticallyImport: false,
            expectedRevision: listing.revision
        ), commandID: fixture.jobID)
        _ = try await waitForDownload(manager, id: fixture.jobID, state: .downloading)
        listing = try await manager.controlJob(.init(
            jobID: fixture.jobID,
            action: .pause,
            expectedRevision: listing.revision
        ))

        var replacementManifest = fixture.provider.manifest
        replacementManifest.version = SemanticVersion("2.0.0")!
        replacementManifest.releaseNotes = "Replacement provider version."
        let canonical = try DownloadProviderCanonicalizer.encode(replacementManifest)
        let replacement = try DownloadProviderVerifier.verify(
            .init(
                canonicalManifest: canonical,
                manifestSHA256: DownloadProviderVerifier.sha256(canonical),
                signatureAlgorithm: .applicationBundleSeal,
                keyID: "application-bundle",
                signature: Data()
            ),
            context: .init(bundledManifestDigests: [
                replacementManifest.providerID: DownloadProviderVerifier.sha256(canonical),
            ])
        )
        let store = CatalogStore(catalogURL: fixture.libraryRoot.appendingPathComponent("catalog.sqlite3"))
        listing = try await store.installDownloadProvider(
            replacement,
            activate: true,
            expectedRevision: listing.revision
        )
        #expect(listing.providers.first?.version == replacementManifest.version)

        _ = try await manager.controlJob(.init(
            jobID: fixture.jobID,
            action: .resume,
            expectedRevision: listing.revision
        ))
        let completed = try await waitForDownload(manager, id: fixture.jobID, state: .completed)

        #expect(completed.providerVersion == fixture.provider.manifest.version)
        #expect(completed.providerManifestSHA256 == fixture.provider.manifestSHA256)
        #expect(completed.verificationState == .verified)
        #expect(await transport.maximumActiveTransfers() == 1)
    }

    @Test("late progress from a paused attempt cannot update its resumed generation")
    func staleProgressCannotCrossResumeGeneration() async throws {
        let fixture = try DownloadFixture()
        defer { fixture.cleanup() }
        let transport = ScriptedDownloadTransport(bytes: fixture.bytes, steps: [
            .waitForCancellationRetainingProgress,
            .waitForReleaseThenSuccess(etag: "\"fixture-v1\""),
        ])
        let manager = try fixture.manager(transport: transport)
        var listing = try await manager.listing()
        listing = try await manager.createJob(.init(
            providerID: fixture.provider.manifest.providerID,
            providerVersion: fixture.provider.manifest.version,
            artifactID: fixture.artifact.id,
            destinationMode: .downloadOnly,
            automaticallyImport: false,
            expectedRevision: listing.revision
        ), commandID: fixture.jobID)
        _ = try await waitForDownload(manager, id: fixture.jobID, state: .downloading)
        listing = try await manager.controlJob(.init(
            jobID: fixture.jobID,
            action: .pause,
            expectedRevision: listing.revision
        ))
        _ = try await manager.controlJob(.init(
            jobID: fixture.jobID,
            action: .resume,
            expectedRevision: listing.revision
        ))
        _ = try await waitForDownload(manager, id: fixture.jobID, state: .downloading)

        #expect(await transport.emitRetainedProgress(Int64(fixture.bytes.count - 1)) == 1)
        try await Task.sleep(for: .milliseconds(250))
        let resumed = try #require(try await manager.listing().jobs.first(where: {
            $0.id == fixture.jobID
        }))
        #expect(resumed.receivedByteCount == 0)

        await transport.releaseWaitingTransfer()
        let completed = try await waitForDownload(manager, id: fixture.jobID, state: .completed)
        #expect(completed.receivedByteCount == Int64(fixture.bytes.count))
        #expect(await transport.maximumActiveTransfers() == 1)
    }

    @Test("progress and control transitions reject stale durable attempts atomically")
    func progressPersistenceUsesLatestDurableAttemptEvent() async throws {
        let fixture = try DownloadFixture()
        defer { fixture.cleanup() }
        let store = CatalogStore(catalogURL: fixture.libraryRoot.appendingPathComponent("catalog.sqlite3"))
        var listing = try await store.downloadListing()
        listing = try await store.installDownloadProvider(
            fixture.provider,
            activate: true,
            expectedRevision: listing.revision
        )
        let startedAt = Date()
        var job = fixture.job(state: .queued, at: startedAt)
        listing = try await store.insertDownloadJob(job, expectedRevision: listing.revision)
        let queuedJob = job
        job.state = .downloading
        job.updatedAt = startedAt.addingTimeInterval(1)
        job.events.append(.init(
            sequence: 1,
            timestamp: job.updatedAt,
            kind: .sourceSelected,
            message: "Selected the first durable attempt."
        ))
        try await store.updateDownloadJobWithoutListing(
            job,
            replacing: queuedJob,
            advanceRevision: false
        )
        let firstAttemptJob = job
        let firstAttemptEventID = try #require(job.events.last?.id)
        #expect(try await store.recordDownloadProgress(
            jobID: job.id,
            attemptEventID: firstAttemptEventID,
            receivedByteCount: 128,
            observedAt: startedAt.addingTimeInterval(2)
        ))
        let pauseCommit = try await store.commitDownloadJobControl(
            .init(jobID: job.id, action: .pause, expectedRevision: listing.revision),
            partial: .init(
                stagingRelativePath: job.stagingRelativePath,
                state: .regular(byteCount: 128)
            ),
            proposedAt: startedAt.addingTimeInterval(3)
        )
        var stored = try #require(try await store.downloadJob(id: job.id))
        #expect(stored.state == .paused)
        #expect(stored.receivedByteCount == 128)
        #expect(stored.events.map(\.kind) == [.queued, .sourceSelected, .paused])
        #expect(pauseCommit.listing.revision == listing.revision + 1)
        #expect(try await store.recordDownloadProgress(
            jobID: job.id,
            attemptEventID: firstAttemptEventID,
            receivedByteCount: 256,
            observedAt: startedAt.addingTimeInterval(4)
        ) == false)

        var staleCompletion = firstAttemptJob
        staleCompletion.state = .completed
        staleCompletion.verificationState = .verified
        staleCompletion.receivedByteCount = staleCompletion.expectedByteCount
        staleCompletion.actualSHA256 = staleCompletion.expectedSHA256
        staleCompletion.completedAt = startedAt.addingTimeInterval(5)
        staleCompletion.updatedAt = staleCompletion.completedAt!
        staleCompletion.events.append(.init(
            sequence: 2,
            timestamp: staleCompletion.updatedAt,
            kind: .completed,
            message: "Stale completion."
        ))
        await #expect(throws: ServiceError.self) {
            try await store.updateDownloadJobWithoutListing(
                staleCompletion,
                replacing: firstAttemptJob,
                advanceRevision: true
            )
        }
        stored = try #require(try await store.downloadJob(id: job.id))
        #expect(stored.state == .paused)
        #expect(stored.receivedByteCount == 128)
        #expect(stored.events.map(\.kind) == [.queued, .sourceSelected, .paused])

        job = stored
        job.state = .downloading
        job.completedAt = nil
        job.updatedAt = startedAt.addingTimeInterval(6)
        job.events.append(.init(
            sequence: 3,
            timestamp: job.updatedAt,
            kind: .sourceSelected,
            message: "Selected the resumed durable attempt."
        ))
        try await store.updateDownloadJobWithoutListing(
            job,
            replacing: stored,
            advanceRevision: false
        )
        let resumedAttemptEventID = try #require(job.events.last?.id)
        #expect(try await store.recordDownloadProgress(
            jobID: job.id,
            attemptEventID: firstAttemptEventID,
            receivedByteCount: 200,
            observedAt: startedAt.addingTimeInterval(7)
        ) == false)
        #expect(try await store.recordDownloadProgress(
            jobID: job.id,
            attemptEventID: resumedAttemptEventID,
            receivedByteCount: 300,
            observedAt: startedAt.addingTimeInterval(8)
        ))

        let resumedJob = job
        var verifyingJob = job
        verifyingJob.state = .verifying
        verifyingJob.receivedByteCount = verifyingJob.expectedByteCount
        verifyingJob.updatedAt = startedAt.addingTimeInterval(9)
        try await store.updateDownloadJobWithoutListing(
            verifyingJob,
            replacing: resumedJob,
            advanceRevision: false
        )
        await #expect(throws: ServiceError.self) {
            try await store.commitDownloadJobControl(
                .init(
                    jobID: job.id,
                    action: .pause,
                    expectedRevision: pauseCommit.listing.revision
                ),
                partial: .init(
                    stagingRelativePath: job.stagingRelativePath,
                    state: .regular(byteCount: verifyingJob.expectedByteCount)
                ),
                proposedAt: startedAt.addingTimeInterval(10)
            )
        }
        stored = try #require(try await store.downloadJob(id: job.id))
        #expect(stored.state == .verifying)
        #expect(stored.receivedByteCount == verifyingJob.expectedByteCount)
        #expect(stored.events.map(\.id) == verifyingJob.events.map(\.id))

        var completedJob = verifyingJob
        completedJob.state = .completed
        completedJob.verificationState = .verified
        completedJob.actualSHA256 = completedJob.expectedSHA256
        completedJob.completedAt = startedAt.addingTimeInterval(11)
        completedJob.updatedAt = completedJob.completedAt!
        completedJob.events.append(.init(
            sequence: 4,
            timestamp: completedJob.updatedAt,
            kind: .completed,
            message: "Completed."
        ))
        listing = try await store.updateDownloadJob(
            completedJob,
            replacing: verifyingJob,
            advanceRevision: true
        )
        await #expect(throws: ServiceError.self) {
            try await store.commitDownloadJobControl(
                .init(jobID: job.id, action: .cancel, expectedRevision: listing.revision),
                partial: .init(
                    stagingRelativePath: job.stagingRelativePath,
                    state: .regular(byteCount: completedJob.expectedByteCount)
                ),
                proposedAt: startedAt.addingTimeInterval(12)
            )
        }
        stored = try #require(try await store.downloadJob(id: job.id))
        #expect(stored.state == .completed)
        #expect(stored.events.map(\.id) == completedJob.events.map(\.id))
    }

    @Test("a committed resume is scheduled even when its first cleanup attempt fails")
    func cleanupFailureDoesNotStrandResumedWork() async throws {
        let fixture = try DownloadFixture()
        defer { fixture.cleanup() }
        let remover = OneShotFailingFileRemover()
        let transport = ScriptedDownloadTransport(
            bytes: fixture.bytes,
            steps: [.success(etag: "\"fixture-v1\"")]
        )
        let manager = try fixture.manager(
            transport: transport,
            managedFileRemover: { try remover.remove($0) }
        )
        var listing = try await manager.listing()
        let prefix = fixture.bytes.prefix(fixture.bytes.count / 8)
        try Data(prefix).write(to: fixture.partialURL)
        let store = CatalogStore(catalogURL: fixture.libraryRoot.appendingPathComponent("catalog.sqlite3"))
        let startedAt = Date()
        var job = fixture.job(state: .queued, at: startedAt)
        listing = try await store.insertDownloadJob(job, expectedRevision: listing.revision)
        job.state = .paused
        job.updatedAt = startedAt.addingTimeInterval(1)
        job.events.append(.init(
            sequence: 1,
            timestamp: job.updatedAt,
            kind: .paused,
            message: "Paused before cleanup retry."
        ))
        listing = try await store.updateDownloadJob(job, advanceRevision: true)

        await #expect(throws: InjectedDownloadCleanupFailure.self) {
            try await manager.controlJob(.init(
                jobID: job.id,
                action: .resume,
                expectedRevision: listing.revision
            ))
        }
        let completed = try await waitForDownload(manager, id: job.id, state: .completed)
        #expect(completed.receivedByteCount == completed.expectedByteCount)
        #expect(remover.callCount >= 2)
    }

    @Test("history removal remains replayable when completed-file cleanup fails")
    func historyRemovalCleanupFailurePreservesDurableHistory() async throws {
        let fixture = try DownloadFixture()
        defer { fixture.cleanup() }
        let remover = OneShotFailingFileRemover()
        let transport = ScriptedDownloadTransport(
            bytes: fixture.bytes,
            steps: [.success(etag: "\"fixture-v1\"")]
        )
        let manager = try fixture.manager(
            transport: transport,
            managedFileRemover: { try remover.remove($0) }
        )
        var listing = try await manager.listing()
        listing = try await manager.createJob(.init(
            providerID: fixture.provider.manifest.providerID,
            providerVersion: fixture.provider.manifest.version,
            artifactID: fixture.artifact.id,
            destinationMode: .downloadOnly,
            automaticallyImport: false,
            expectedRevision: listing.revision
        ), commandID: fixture.jobID)
        let completed = try await waitForDownload(manager, id: fixture.jobID, state: .completed)
        let completedRelativePath = try #require(completed.completedRelativePath)
        let completedURL = fixture.libraryRoot.appendingPathComponent(
            "Support/Downloads/\(completedRelativePath)"
        )
        listing = try await manager.listing()

        await #expect(throws: InjectedDownloadCleanupFailure.self) {
            try await manager.controlJob(.init(
                jobID: completed.id,
                action: .removeHistory,
                expectedRevision: listing.revision
            ))
        }
        let retained = try await manager.listing()
        #expect(retained.revision == listing.revision)
        #expect(retained.jobs.contains(where: { $0.id == completed.id }))
        #expect(FileManager.default.fileExists(atPath: completedURL.path))

        let removed = try await manager.controlJob(.init(
            jobID: completed.id,
            action: .removeHistory,
            expectedRevision: retained.revision
        ))
        #expect(!removed.jobs.contains(where: { $0.id == completed.id }))
        #expect(!FileManager.default.fileExists(atPath: completedURL.path))
        #expect(remover.callCount == 2)
    }

    @Test("cancel cleanup is retried from durable zero-byte intent after failure")
    func cancelCleanupFailureIsReconciledOnListing() async throws {
        let fixture = try DownloadFixture()
        defer { fixture.cleanup() }
        let remover = OneShotFailingFileRemover()
        let manager = try fixture.manager(
            transport: ScriptedDownloadTransport(bytes: fixture.bytes, steps: []),
            managedFileRemover: { try remover.remove($0) }
        )
        var listing = try await manager.listing()
        let prefix = Data(fixture.bytes.prefix(fixture.bytes.count / 8))
        try prefix.write(to: fixture.partialURL)
        let store = CatalogStore(catalogURL: fixture.libraryRoot.appendingPathComponent("catalog.sqlite3"))
        let startedAt = Date()
        var job = fixture.job(state: .queued, at: startedAt)
        listing = try await store.insertDownloadJob(job, expectedRevision: listing.revision)
        job.state = .paused
        job.receivedByteCount = Int64(prefix.count)
        job.updatedAt = startedAt.addingTimeInterval(1)
        job.events.append(.init(
            sequence: 1,
            timestamp: job.updatedAt,
            kind: .paused,
            message: "Paused before cancellation."
        ))
        listing = try await store.updateDownloadJob(job, advanceRevision: true)

        await #expect(throws: InjectedDownloadCleanupFailure.self) {
            try await manager.controlJob(.init(
                jobID: job.id,
                action: .cancel,
                expectedRevision: listing.revision
            ))
        }
        #expect(FileManager.default.fileExists(atPath: fixture.partialURL.path))

        let reconciled = try await manager.listing()
        let cancelled = try #require(reconciled.jobs.first(where: { $0.id == job.id }))
        #expect(cancelled.state == .cancelled)
        #expect(cancelled.receivedByteCount == 0)
        #expect(cancelled.events.last?.message.contains("cleanup requested") == true)
        #expect(!FileManager.default.fileExists(atPath: fixture.partialURL.path))
        #expect(remover.callCount == 2)
    }

    @Test("one-at-a-time scheduling keeps a second job queued until cancellation releases the lane")
    func boundedConcurrencyAndCancellation() async throws {
        let fixture = try DownloadFixture()
        defer { fixture.cleanup() }
        let transport = ScriptedDownloadTransport(bytes: fixture.bytes, steps: [
            .waitForCancellation,
            .success(etag: "\"fixture-v1\""),
        ])
        let manager = try fixture.manager(transport: transport)
        var listing = try await manager.listing()
        listing = try await manager.createJob(.init(
            providerID: fixture.provider.manifest.providerID,
            providerVersion: fixture.provider.manifest.version,
            artifactID: fixture.artifact.id,
            destinationMode: .downloadOnly,
            automaticallyImport: false,
            expectedRevision: listing.revision
        ), commandID: fixture.jobID)
        let secondID = UUID(uuidString: "55000000-0000-0000-0000-000000000002")!
        listing = try await manager.createJob(.init(
            providerID: fixture.provider.manifest.providerID,
            providerVersion: fixture.provider.manifest.version,
            artifactID: fixture.artifact.id,
            destinationMode: .downloadOnly,
            automaticallyImport: false,
            expectedRevision: listing.revision
        ), commandID: secondID)

        _ = try await waitForDownload(manager, id: fixture.jobID, state: .downloading)
        #expect(try await manager.listing().jobs.first(where: { $0.id == secondID })?.state == .queued)
        listing = try await manager.controlJob(.init(
            jobID: fixture.jobID,
            action: .cancel,
            expectedRevision: listing.revision
        ))
        let second = try await waitForDownload(manager, id: secondID, state: .completed)

        #expect(listing.jobs.first(where: { $0.id == fixture.jobID })?.state == .cancelled)
        #expect(second.verificationState == .verified)
        #expect(await transport.maximumActiveTransfers() == 1)
    }

    @Test("automatic import runs only after verification and reuses duplicate canonical bytes")
    func verifiedAutomaticImportAndDuplicateReuse() async throws {
        let fixture = try DownloadFixture()
        defer { fixture.cleanup() }
        let source = fixture.root.appendingPathComponent("fixture.iso")
        try fixture.bytes.write(to: source)
        let existing = try await fixture.library.importISO(from: source, operationID: UUID())
        let transport = ScriptedDownloadTransport(bytes: fixture.bytes, steps: [
            .success(etag: "\"fixture-v1\""),
        ])
        let manager = try fixture.manager(transport: transport)
        let initial = try await manager.listing()
        _ = try await manager.createJob(.init(
            providerID: fixture.provider.manifest.providerID,
            providerVersion: fixture.provider.manifest.version,
            artifactID: fixture.artifact.id,
            destinationMode: .managedLibrary,
            automaticallyImport: true,
            expectedRevision: initial.revision
        ), commandID: fixture.jobID)
        let completed = try await waitForDownload(manager, id: fixture.jobID, state: .completed)
        let catalog = try await fixture.library.catalogSnapshot()

        #expect(completed.verificationState == .verified)
        #expect(completed.imageID == existing.id)
        #expect(completed.events.contains(where: { $0.kind == .importCompleted }))
        #expect(catalog.images.map(\.id) == [existing.id])
        #expect(!FileManager.default.fileExists(atPath: fixture.partialURL.path))
    }

    @Test("verified automatic import crosses the managed-library boundary and records its image")
    func verifiedAutomaticImport() async throws {
        let fixture = try DownloadFixture()
        defer { fixture.cleanup() }
        let transport = ScriptedDownloadTransport(bytes: fixture.bytes, steps: [
            .success(etag: "\"fixture-v1\""),
        ])
        let manager = try fixture.manager(transport: transport)
        let initial = try await manager.listing()
        _ = try await manager.createJob(.init(
            providerID: fixture.provider.manifest.providerID,
            providerVersion: fixture.provider.manifest.version,
            artifactID: fixture.artifact.id,
            destinationMode: .managedLibrary,
            automaticallyImport: true,
            expectedRevision: initial.revision
        ), commandID: fixture.jobID)
        let completed = try await waitForDownload(manager, id: fixture.jobID, state: .completed)
        let catalog = try await fixture.library.catalogSnapshot()
        let image = try #require(catalog.images.first)

        #expect(catalog.images.count == 1)
        #expect(completed.imageID == image.id)
        #expect(image.sha256 == fixture.artifact.sha256)
        #expect(image.byteCount == fixture.artifact.byteCount)
        #expect(image.sourceIntegrityState == .verified)
        #expect(completed.events.contains(where: { $0.kind == .verificationPassed }))
        #expect(completed.events.contains(where: { $0.kind == .importCompleted }))
    }

    @Test("a corrupt mirror is discarded before a later mirror supplies exact bytes")
    func checksumMirrorDisagreement() async throws {
        let fixture = try DownloadFixture(includeMirror: true)
        defer { fixture.cleanup() }
        let corrupt = Data(repeating: 0xff, count: fixture.bytes.count)
        let transport = ScriptedDownloadTransport(bytes: fixture.bytes, steps: [
            .successBytes(corrupt, etag: "\"corrupt\""),
            .success(etag: "\"fixture-v1\""),
        ])
        let manager = try fixture.manager(transport: transport)
        let initial = try await manager.listing()
        _ = try await manager.createJob(.init(
            providerID: fixture.provider.manifest.providerID,
            providerVersion: fixture.provider.manifest.version,
            artifactID: fixture.artifact.id,
            destinationMode: .downloadOnly,
            automaticallyImport: false,
            expectedRevision: initial.revision
        ), commandID: fixture.jobID)
        let completed = try await waitForDownload(manager, id: fixture.jobID, state: .completed)

        #expect(completed.retryCount == 1)
        #expect(completed.actualSHA256 == fixture.artifact.sha256)
        #expect(completed.events.contains(where: { $0.kind == .mirrorFailed }))
        #expect((await transport.requests()).count == 2)
    }
}

private actor ScriptedDownloadTransport: DownloadTransport {
    enum Step: @unchecked Sendable {
        case success(etag: String?)
        case successBytes(Data, etag: String?)
        case failure(any Error)
        case waitForCancellation
        case waitForCancellationWithDelayedCleanup
        case waitForCancellationRetainingProgress
        case waitForReleaseThenSuccess(etag: String?)
    }

    private var steps: [Step]
    private var observed: [DownloadTransferRequest] = []
    private let bytes: Data
    private var activeTransfers = 0
    private var maximumActive = 0
    private var retainedProgressCallbacks: [@Sendable (Int64) -> Void] = []
    private var waitingTransferReleased = false

    init(bytes: Data, steps: [Step]) {
        self.bytes = bytes
        self.steps = steps
    }

    func requests() -> [DownloadTransferRequest] { observed }
    func maximumActiveTransfers() -> Int { maximumActive }
    func emitRetainedProgress(_ receivedByteCount: Int64) -> Int {
        for callback in retainedProgressCallbacks {
            callback(receivedByteCount)
        }
        return retainedProgressCallbacks.count
    }
    func releaseWaitingTransfer() { waitingTransferReleased = true }

    func transfer(
        _ request: DownloadTransferRequest,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> DownloadTransferResult {
        try request.validate()
        observed.append(request)
        activeTransfers += 1
        maximumActive = max(maximumActive, activeTransfers)
        defer { activeTransfers -= 1 }
        guard !steps.isEmpty else { throw DownloadTransportError.invalidResponse("No scripted response.") }
        let step = steps.removeFirst()
        switch step {
        case .failure(let error): throw error
        case .waitForCancellation:
            while true {
                try Task.checkCancellation()
                try await Task.sleep(for: .milliseconds(10))
            }
        case .waitForCancellationWithDelayedCleanup:
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1))
            }
            await Task.detached {
                try? await Task.sleep(for: .milliseconds(250))
            }.value
            throw CancellationError()
        case .waitForCancellationRetainingProgress:
            retainedProgressCallbacks.append(progress)
            while true {
                try Task.checkCancellation()
                try await Task.sleep(for: .milliseconds(1))
            }
        case .waitForReleaseThenSuccess(let etag):
            while !waitingTransferReleased {
                try Task.checkCancellation()
                try await Task.sleep(for: .milliseconds(1))
            }
            waitingTransferReleased = false
            return try write(bytes, for: request, etag: etag, progress: progress)
        case .success(let etag):
            return try write(bytes, for: request, etag: etag, progress: progress)
        case .successBytes(let suppliedBytes, let etag):
            return try write(suppliedBytes, for: request, etag: etag, progress: progress)
        }
    }

    private func write(
        _ suppliedBytes: Data,
        for request: DownloadTransferRequest,
        etag: String?,
        progress: @escaping @Sendable (Int64) -> Void
    ) throws -> DownloadTransferResult {
            if request.resumeOffset == 0 {
                try suppliedBytes.write(to: request.destinationURL)
            } else {
                let handle = try FileHandle(forWritingTo: request.destinationURL)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: suppliedBytes.dropFirst(Int(request.resumeOffset)))
            }
            progress(Int64(suppliedBytes.count))
            return DownloadTransferResult(
                finalURL: request.sourceURL,
                totalByteCount: Int64(suppliedBytes.count),
                strongETag: etag,
                lastModified: "Wed, 29 Jul 2026 12:00:00 GMT"
            )
    }
}

private struct DownloadFixture {
    let root: URL
    let libraryRoot: URL
    let library: ManagedLibrary
    let provider: VerifiedDownloadProvider
    let artifact: DownloadProviderArtifact
    let bytes: Data
    let jobID = UUID(uuidString: "55000000-0000-0000-0000-000000000001")!

    var partialURL: URL {
        libraryRoot.appendingPathComponent("Support/Downloads/jobs/\(jobID.uuidString).part")
    }

    init(includeMirror: Bool = false, expectedDigest: String? = nil) throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PXEStudioDownloadManagerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        libraryRoot = root.appendingPathComponent("Library", isDirectory: true)
        library = try ManagedLibrary(root: libraryRoot, mounter: nil)
        bytes = Data((0..<196_613).map { UInt8($0 % 251) })
        let digest = expectedDigest ?? SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        var manifest = DownloadProviderManifest.builtInUbuntu
        manifest.providerID = "org.pxestudio.fixture-downloads"
        manifest.displayName = "Fixture official images"
        manifest.publisher = "Fixture Publisher"
        manifest.artifacts[0].id = "fixture.iso"
        manifest.artifacts[0].displayName = "Fixture ISO"
        manifest.artifacts[0].filename = "fixture.iso"
        manifest.artifacts[0].byteCount = Int64(bytes.count)
        manifest.artifacts[0].sha256 = digest
        manifest.artifacts[0].sources = [
            .init(
                id: "primary",
                displayName: "Primary fixture",
                url: URL(string: "https://primary.example/fixture.iso")!,
                allowedRedirectHosts: ["primary.example"]
            ),
        ]
        if includeMirror {
            manifest.artifacts[0].sources.append(.init(
                id: "mirror",
                displayName: "Mirror fixture",
                url: URL(string: "https://mirror.example/fixture.iso")!,
                allowedRedirectHosts: ["mirror.example"],
                priority: 1
            ))
        }
        let canonical = try DownloadProviderCanonicalizer.encode(manifest)
        let archive = DownloadProviderArchive(
            canonicalManifest: canonical,
            manifestSHA256: DownloadProviderVerifier.sha256(canonical),
            signatureAlgorithm: .applicationBundleSeal,
            keyID: "application-bundle",
            signature: Data()
        )
        provider = try DownloadProviderVerifier.verify(
            archive,
            context: .init(bundledManifestDigests: [manifest.providerID: archive.manifestSHA256])
        )
        artifact = try provider.manifest.artifact(id: "fixture.iso")
    }

    func manager(
        transport: ScriptedDownloadTransport,
        managedFileRemover: DownloadManager.ManagedFileRemover? = nil
    ) throws -> DownloadManager {
        return try DownloadManager(
            libraryRoot: libraryRoot,
            library: library,
            transport: transport,
            seedProvider: provider,
            minimumFreeSpaceReserve: 0,
            availableCapacity: { _ in .max },
            managedFileRemover: managedFileRemover ?? { try FileManager.default.removeItem(at: $0) }
        )
    }

    func job(state: DownloadJobState, at date: Date) -> DownloadJob {
        DownloadJob(
            id: jobID,
            providerID: provider.manifest.providerID,
            providerVersion: provider.manifest.version,
            providerManifestSHA256: provider.manifestSHA256,
            artifactID: artifact.id,
            artifactDisplayName: artifact.displayName,
            filename: artifact.filename,
            destinationMode: .downloadOnly,
            automaticallyImport: false,
            state: state,
            expectedByteCount: artifact.byteCount,
            expectedSHA256: artifact.sha256,
            stagingRelativePath: "jobs/\(jobID.uuidString).part",
            createdAt: date,
            updatedAt: date,
            events: [.init(sequence: 0, timestamp: date, kind: .queued, message: "Queued.")]
        )
    }

    func cleanup() { try? FileManager.default.removeItem(at: root) }
}

private struct InjectedDownloadCleanupFailure: Error {}

private final class OneShotFailingFileRemover: @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0

    var callCount: Int {
        lock.withLock { calls }
    }

    func remove(_ url: URL) throws {
        let shouldFail = lock.withLock {
            calls += 1
            return calls == 1
        }
        if shouldFail { throw InjectedDownloadCleanupFailure() }
        try FileManager.default.removeItem(at: url)
    }
}

private func waitForDownload(
    _ manager: DownloadManager,
    id: UUID,
    state: DownloadJobState
) async throws -> DownloadJob {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(15))
    var lastObserved: DownloadJob?
    while clock.now < deadline {
        if let job = try await manager.listing().jobs.first(where: { $0.id == id }) {
            lastObserved = job
            if job.state == state { return job }
            if job.state.isTerminal {
                throw ServiceError.importFailed(
                    "Download reached terminal state \(job.state.rawValue) while waiting for \(state.rawValue): " +
                    (job.failureMessage ?? "no failure detail")
                )
            }
        }
        try await Task.sleep(for: .milliseconds(10))
    }
    let observed = lastObserved.map {
        " Last observed state: \($0.state.rawValue); events: " +
        $0.events.suffix(3).map { "\($0.kind.rawValue)=\($0.message)" }.joined(separator: " | ")
    } ?? " The job was not present in the listing."
    throw ServiceError.importFailed("Timed out waiting for download state \(state.rawValue).\(observed)")
}
