import CryptoKit
import Darwin
import Foundation
import PXECore

private enum DownloadManagerError: Error, LocalizedError {
    case insufficientCapacity(required: Int64, available: Int64)
    case checksumMismatch(actual: String)
    case transferInterrupted

    var errorDescription: String? {
        switch self {
        case .insufficientCapacity(let required, let available):
            "The download requires \(required) available bytes including staging, import copy, and reserve; \(available) bytes are available."
        case .transferInterrupted:
            "The transfer was interrupted. Choose Retry to recheck the source and continue."
        case .checksumMismatch:
            "The downloaded SHA-256 does not match the provider metadata accepted for this source."
        }
    }
}

public actor DownloadManager {
    public typealias CapacityProvider = @Sendable (URL) throws -> Int64?
    public typealias ManagedFileRemover = @Sendable (URL) throws -> Void
    public typealias VerifiedImporter = @Sendable (
        _ stagedURL: URL,
        _ artifact: DownloadProviderArtifact,
        _ operationID: UUID
    ) async throws -> ManagedBootImage

    public let downloadsDirectory: URL
    private let jobsDirectory: URL
    private let completedDirectory: URL
    private let library: ManagedLibrary
    private let catalogStore: CatalogStore
    private let transport: any DownloadTransport
    private let verifiedImporter: VerifiedImporter
    private let seedProviders: [VerifiedDownloadProvider]
    private let availableCapacity: CapacityProvider
    private let managedFileRemover: ManagedFileRemover
    private let minimumFreeSpaceReserve: Int64
    private var activeTasks: [UUID: Task<Void, Never>] = [:]
    private var progressAttempts: [UUID: DownloadTransferAttempt] = [:]
    private var controlInFlightJobIDs: Set<UUID> = []
    private var completedControls: UInt64 = 0
    private var recoveryTask: Task<Void, Error>?
    private var recovered = false

    public init(
        libraryRoot: URL,
        library: ManagedLibrary,
        transport: any DownloadTransport = URLSessionDownloadTransport(),
        seedProvider: VerifiedDownloadProvider? = nil,
        minimumFreeSpaceReserve: Int64 = 512 * 1_024 * 1_024,
        availableCapacity: @escaping CapacityProvider = DownloadManager.volumeAvailableCapacity,
        managedFileRemover: @escaping ManagedFileRemover = { try FileManager.default.removeItem(at: $0) },
        verifiedImporter: VerifiedImporter? = nil
    ) throws {
        guard minimumFreeSpaceReserve >= 0 else {
            throw ServiceError.invalidConfiguration("The download free-space reserve cannot be negative.")
        }
        let root = libraryRoot.standardizedFileURL
        let downloads = root.appendingPathComponent("Support/Downloads", isDirectory: true)
        let jobs = downloads.appendingPathComponent("jobs", isDirectory: true)
        let completed = downloads.appendingPathComponent("completed", isDirectory: true)
        try Self.createOrValidatePrivateDirectory(downloads)
        try Self.createOrValidatePrivateDirectory(jobs)
        try Self.createOrValidatePrivateDirectory(completed)
        self.downloadsDirectory = downloads
        self.jobsDirectory = jobs
        self.completedDirectory = completed
        self.library = library
        self.catalogStore = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        self.transport = transport
        self.seedProviders = try seedProvider.map { [$0] }
            ?? DownloadProviderManifest.verifiedBuiltInOfficialCatalog()
        self.minimumFreeSpaceReserve = minimumFreeSpaceReserve
        self.availableCapacity = availableCapacity
        self.managedFileRemover = managedFileRemover
        self.verifiedImporter = verifiedImporter ?? { stagedURL, artifact, operationID in
            let input = try FileHandle(forReadingFrom: stagedURL)
            defer { try? input.close() }
            return try await library.importISO(
                fromReadOnlyFileHandle: input,
                originalFilename: artifact.filename,
                options: ImportOptions(
                    preferredDisplayName: artifact.displayName,
                    minimumFreeSpaceReserve: minimumFreeSpaceReserve
                ),
                operationID: operationID
            )
        }
    }

    public func listing() async throws -> DownloadListing {
        try await recoverIfNeeded()
        await reconcileCancelledCleanup()
        return try await catalogStore.downloadListing()
    }

    @discardableResult
    public func installUserTrustedSource(
        _ request: UserTrustedDownloadSourceInstallRequest
    ) async throws -> DownloadListing {
        do { try request.validate() }
        catch { throw ServiceError.invalidConfiguration(error.localizedDescription) }
        try await recoverIfNeeded()
        let provider: VerifiedDownloadProvider
        do { provider = try request.verifiedProvider() }
        catch { throw ServiceError.invalidConfiguration(error.localizedDescription) }
        let current = try await catalogStore.downloadListing()
        if let active = current.providers.first(where: { $0.providerID == request.providerID }) {
            guard active == provider.manifest,
                  active.version == provider.manifest.version,
                  current.providerManifestSHA256[active.providerID] == provider.manifestSHA256 else {
                throw ServiceError.invalidConfiguration(
                    "This immutable user download source identity already contains different metadata."
                )
            }
            return current
        }
        guard current.revision == request.expectedRevision else {
            throw ServiceError.invalidConfiguration("Download state changed. Refresh and try again.")
        }
        guard current.providers.count < DownloadListing.maximumProviders else {
            throw ServiceError.invalidConfiguration(
                "The bounded installed download-source limit has been reached. Remove a source and try again."
            )
        }
        return try await catalogStore.installDownloadProvider(
            provider,
            activate: true,
            expectedRevision: request.expectedRevision,
            installedAt: request.trustedAt
        )
    }

    @discardableResult
    public func removeUserTrustedSource(
        _ request: UserTrustedDownloadSourceRemovalRequest
    ) async throws -> DownloadListing {
        do { try request.validate() }
        catch { throw ServiceError.invalidConfiguration(error.localizedDescription) }
        try await recoverIfNeeded()
        return try await catalogStore.removeUserTrustedDownloadProvider(
            providerID: request.providerID,
            expectedRevision: request.expectedRevision
        )
    }

    @discardableResult
    public func createJob(
        _ request: DownloadJobCreationRequest,
        commandID: UUID
    ) async throws -> DownloadListing {
        try request.validate()
        try await recoverIfNeeded()
        let current = try await catalogStore.downloadListing()
        guard current.revision == request.expectedRevision,
              let provider = current.providers.first(where: {
                  $0.providerID == request.providerID && $0.version == request.providerVersion
              }),
              let manifestSHA256 = current.providerManifestSHA256[provider.providerID] else {
            throw ServiceError.invalidConfiguration("Download state changed or the selected provider is unavailable.")
        }
        let artifact: DownloadProviderArtifact
        do { artifact = try provider.artifact(id: request.artifactID) }
        catch { throw ServiceError.invalidConfiguration(error.localizedDescription) }
        guard !artifact.requiresUserInteraction else {
            throw ServiceError.invalidConfiguration(
                "This publisher requires an interactive browser or licence workflow and cannot be downloaded automatically."
            )
        }
        let now = Date()
        let job = DownloadJob(
            id: commandID,
            providerID: provider.providerID,
            providerVersion: provider.version,
            providerManifestSHA256: manifestSHA256,
            artifactID: artifact.id,
            artifactDisplayName: artifact.displayName,
            filename: artifact.filename,
            destinationMode: request.destinationMode,
            automaticallyImport: request.automaticallyImport,
            expectedByteCount: artifact.byteCount,
            expectedSHA256: artifact.sha256,
            stagingRelativePath: "jobs/\(commandID.uuidString).part",
            createdAt: now,
            updatedAt: now,
            events: [.init(sequence: 0, timestamp: now, kind: .queued, message: "Download queued.")]
        )
        let listing = try await catalogStore.insertDownloadJob(job, expectedRevision: request.expectedRevision)
        await scheduleAvailableJob()
        return listing
    }

    @discardableResult
    public func controlJob(_ request: DownloadJobControlRequest) async throws -> DownloadListing {
        try request.validate()
        guard controlInFlightJobIDs.insert(request.jobID).inserted else {
            throw ServiceError.invalidConfiguration("A control request is already in progress for this download.")
        }
        let outcome: Result<DownloadListing, Error>
        do {
            outcome = .success(try await applyControl(request))
        } catch {
            outcome = .failure(error)
        }
        // Release exactly once, before scheduling. A deferred second release
        // could clear a newer control that arrived while the scheduler waited.
        controlInFlightJobIDs.remove(request.jobID)
        completedControls &+= 1
        if recovered { await scheduleAvailableJob() }
        return try outcome.get()
    }

    private func applyControl(_ request: DownloadJobControlRequest) async throws -> DownloadListing {
        try await recoverIfNeeded()
        await reconcileCancelledCleanup()
        guard let observedJob = try await catalogStore.downloadJob(id: request.jobID) else {
            throw ServiceError.invalidConfiguration("The download job no longer exists.")
        }
        let stopping = request.action == .pause || request.action == .cancel
        let attempt = stopping ? progressAttempts[request.jobID] : nil
        let commit: DownloadJobControlCommit
        attempt?.beginControl()
        do {
            let observation = downloadPartialFileObservation(for: observedJob)
            if observation.state == .unsafe, request.action != .pause {
                throw ServiceError.unsafePath("The download staging path is not a private regular file.")
            }
            commit = try await catalogStore.commitDownloadJobControl(
                request,
                partial: observation,
                proposedAt: Date(),
                checkpoint: attempt?.checkpoint
            )
        } catch {
            attempt?.endControl(committed: false)
            throw error
        }
        attempt?.endControl(committed: true)
        progressAttempts.removeValue(forKey: request.jobID)
        if stopping { activeTasks[request.jobID]?.cancel() }
        var result = commit.listing
        if commit.shouldRemoveStagingFile {
            try removeJobOwnedFileIfPresent(at: stagingURL(for: commit.previousJob))
        }
        if commit.requiresHistoryRemovalFinalization {
            if let completedURL = completedURL(for: commit.previousJob) {
                try removeJobOwnedFileIfPresent(at: completedURL)
                try removeEmptyParentIfOwned(
                    completedURL.deletingLastPathComponent(),
                    beneath: completedDirectory
                )
            }
            result = try await catalogStore.removeDownloadJob(
                id: request.jobID,
                expectedRevision: request.expectedRevision
            )
        }
        return result
    }

    /// A cancelled row with zero retained bytes is the durable cleanup intent.
    /// Retrying this bounded reconciliation on reads makes transient unlink
    /// failures and process termination replayable without ever reusing bytes.
    private func reconcileCancelledCleanup() async {
        let observedControls = completedControls
        guard let listing = try? await catalogStore.downloadListing(),
              observedControls == completedControls else { return }
        // A retry may already be writing to the same path. Only the manager
        // that still sees the cancelled generation may honor cleanup intent.
        for job in listing.jobs where job.state == .cancelled && job.receivedByteCount == 0
            && activeTasks[job.id] == nil {
            let observation = downloadPartialFileObservation(for: job)
            guard observation.state != .unsafe else { continue }
            try? removeJobOwnedFileIfPresent(at: stagingURL(for: job))
        }
    }

    private func recoverIfNeeded() async throws {
        guard !recovered else { return }
        // All first callers must see the same completed recovery. In particular,
        // a second read cannot publish an empty catalog while seeds are loading.
        if let recoveryTask { return try await recoveryTask.value }
        let task = Task {
            defer { recoveryTask = nil }
            var listing = try await catalogStore.downloadListing()
            for seedProvider in seedProviders where !listing.providers.contains(where: {
                $0.providerID == seedProvider.manifest.providerID && $0.version == seedProvider.manifest.version
            }) {
                listing = try await catalogStore.installDownloadProvider(
                    seedProvider,
                    activate: true,
                    expectedRevision: listing.revision
                )
            }
            for var job in listing.jobs {
                switch job.state {
                case .preflighting, .downloading, .verifying, .importing:
                    let expectedJob = job
                    let now = Date()
                    job.state = .interrupted
                    job.updatedAt = now
                    appendEvent(
                        .interrupted,
                        "Daemon restart interrupted active work; Resume will revalidate the source and partial file.",
                        to: &job,
                        at: now
                    )
                    try await catalogStore.updateDownloadJobWithoutListing(
                        job,
                        replacing: expectedJob,
                        advanceRevision: true
                    )
                default:
                    break
                }
            }
            await scheduleAvailableJob()
            recovered = true
        }
        recoveryTask = task
        try await task.value
    }

    private func scheduleAvailableJob() async {
        guard activeTasks.isEmpty,
              let listing = try? await catalogStore.downloadListing(),
              activeTasks.isEmpty, // Another caller may have claimed the one transfer slot.
              let job = listing.jobs
                .filter({ $0.state == .queued && !controlInFlightJobIDs.contains($0.id) })
                .sorted(by: { $0.createdAt < $1.createdAt })
                .first else { return }
        let task = Task { [weak self] in
            guard let self else { return }
            await self.run(jobID: job.id)
            await self.finished(jobID: job.id)
        }
        activeTasks[job.id] = task
    }

    private func finished(jobID: UUID) async {
        activeTasks.removeValue(forKey: jobID)
        await scheduleAvailableJob()
    }

    private func run(jobID: UUID) async {
        do {
            guard var job = try await catalogStore.downloadJob(id: jobID), job.state == .queued else { return }
            guard let provider = try await catalogStore.installedDownloadProvider(
                providerID: job.providerID,
                version: job.providerVersion,
                manifestSHA256: job.providerManifestSHA256
            ) else {
                throw ServiceError.invalidConfiguration("The job's immutable provider manifest is unavailable.")
            }
            let artifact = try provider.artifact(id: job.artifactID)
            try await transition(
                &job,
                to: .preflighting,
                event: .preflightPassed,
                message: "Checking managed staging and storage capacity.",
                advanceRevision: false
            )
            try Task.checkCancellation()
            try preflight(job: job)
            try await transfer(job: &job, artifact: artifact)
        } catch is CancellationError, DownloadTransportError.cancelled {
            // A transport can end on its own. Only a control that retired
            // this task has already committed a replacement state.
            guard !Task.isCancelled else { return }
            await fail(jobID: jobID, error: DownloadManagerError.transferInterrupted)
        } catch {
            await fail(jobID: jobID, error: error)
        }
    }

    private func transfer(job: inout DownloadJob, artifact: DownloadProviderArtifact) async throws {
        let destination = stagingURL(for: job)
        var lastError: Error?
        var sources = artifact.orderedSources
        if job.receivedByteCount > 0, let index = sources.firstIndex(where: { sameSource($0, as: job) }) {
            let retained = sources.remove(at: index)
            sources.insert(retained, at: 0)
        }
        for source in sources {
            try Task.checkCancellation()
            guard var current = try await catalogStore.downloadJob(id: job.id), current.state != .paused,
                  current.state != .cancelled else { return }
            try Task.checkCancellation()
            job = current
            let expectedSourceSelectionJob = job
            try reconcilePartialFile(for: &job, artifact: artifact, source: source)
            job.sourceID = source.id
            job.sourceURL = source.url
            job.resolvedURL = nil
            job.verificationState = .pending
            job.actualSHA256 = nil
            job.state = .downloading
            job.updatedAt = Date()
            appendEvent(.sourceSelected, "Selected \(source.displayName).", to: &job, at: job.updatedAt)
            try await catalogStore.updateDownloadJobWithoutListing(
                job,
                replacing: expectedSourceSelectionJob,
                advanceRevision: false,
                allowReceivedByteCountRegression: job.receivedByteCount < expectedSourceSelectionJob.receivedByteCount
            )

            let allowedHosts = Set((source.allowedRedirectHosts + [source.url.host ?? ""]).map { $0.lowercased() })
            let request = DownloadTransferRequest(
                sourceURL: source.url,
                allowedRedirectHosts: allowedHosts,
                destinationURL: destination,
                expectedByteCount: artifact.byteCount,
                resumeOffset: job.receivedByteCount,
                strongETag: job.receivedByteCount > 0 ? job.etag : nil
            )
            do {
                let result = try await transferWithRestart(
                    request, job: &job, allowResume: artifact.supportsRangeRequests
                )
                let expectedVerificationJob = job
                job.receivedByteCount = result.totalByteCount
                job.resolvedURL = result.resolvedURLForCatalog
                job.etag = result.strongETag
                job.lastModified = result.lastModifiedForCatalog
                job.state = .verifying
                job.updatedAt = Date()
                try await catalogStore.updateDownloadJobWithoutListing(
                    job,
                    replacing: expectedVerificationJob,
                    advanceRevision: false
                )
                let digest = try await sha256File(at: destination, expectedByteCount: artifact.byteCount)
                job.actualSHA256 = digest
                guard digest == artifact.sha256 else {
                    let expectedChecksumFailureJob = job
                    job.verificationState = .failed
                    try removeJobOwnedFileIfPresent(at: destination)
                    job.receivedByteCount = 0
                    job.updatedAt = Date()
                    try await catalogStore.updateDownloadJobWithoutListing(
                        job,
                        replacing: expectedChecksumFailureJob,
                        advanceRevision: false,
                        allowReceivedByteCountRegression: true
                    )
                    throw DownloadManagerError.checksumMismatch(actual: digest)
                }
                let expectedVerificationPassedJob = job
                job.verificationState = .verified
                job.updatedAt = Date()
                appendEvent(
                    .verificationPassed,
                    verificationMessage(for: artifact),
                    to: &job,
                    at: job.updatedAt
                )
                try await catalogStore.updateDownloadJobWithoutListing(
                    job,
                    replacing: expectedVerificationPassedJob,
                    advanceRevision: false
                )
                try await finishVerified(job: &job, artifact: artifact, at: destination)
                return
            } catch is CancellationError {
                throw CancellationError()
            } catch DownloadTransportError.cancelled {
                throw DownloadTransportError.cancelled
            } catch {
                lastError = error
                let expectedMirrorFailureJob = job
                job.retryCount += 1
                job.updatedAt = Date()
                appendEvent(
                    .mirrorFailed,
                    "\(source.displayName) failed; no unverified bytes entered the catalog.",
                    to: &job,
                    at: job.updatedAt
                )
                try await catalogStore.updateDownloadJobWithoutListing(
                    job,
                    replacing: expectedMirrorFailureJob,
                    advanceRevision: false,
                    allowReceivedByteCountRegression: true
                )
                if let transportError = error as? DownloadTransportError,
                   !transportError.permitsMirrorRetry { throw error }
            }
            current = try await catalogStore.downloadJob(id: job.id) ?? job
            job = current
        }
        throw lastError ?? ServiceError.importFailed("Every configured download source failed.")
    }

    private func transferWithRestart(
        _ request: DownloadTransferRequest,
        job: inout DownloadJob,
        allowResume: Bool
    ) async throws -> DownloadTransferResult {
        try Task.checkCancellation()
        var next = request
        if request.resumeOffset > 0 {
            // Pin the original inode across the response and catalog decision.
            // The handle is released before a full replacement starts.
            let partial = try URLSessionDownloadTransport.openDestination(request)
            defer { try? partial.close() }
            do {
                return try await performTransfer(request, job: &job, allowResume: allowResume)
            } catch DownloadTransportError.restartRequired {
                let expected = job
                resetPartialMetadata(for: &job, message: "The source validator changed; restarted from byte zero.")
                try await catalogStore.updateDownloadJobWithoutListing(
                    job,
                    replacing: expected,
                    advanceRevision: false,
                    allowReceivedByteCountRegression: true
                )
                // A concurrent Pause or Cancel can win the guarded transition.
                // Never unlink before that decision, or after this task retires.
                try Task.checkCancellation()
                try removeJobOwnedFileIfPresent(at: request.destinationURL, matching: partial)
                next.resumeOffset = 0
                next.strongETag = nil
            }
        }
        return try await performTransfer(next, job: &job, allowResume: allowResume)
    }

    private func performTransfer(
        _ request: DownloadTransferRequest,
        job: inout DownloadJob,
        allowResume: Bool
    ) async throws -> DownloadTransferResult {
        guard let eventID = job.events.last?.id else {
            throw ServiceError.invalidConfiguration("Download attempt has no durable event.")
        }
        let attempt = DownloadTransferAttempt(eventID: eventID, request: request)
        let jobID = job.id
        progressAttempts[jobID] = attempt
        defer {
            if progressAttempts[jobID] === attempt {
                progressAttempts.removeValue(forKey: jobID)
            }
        }
        let progress: @Sendable (Int64) -> Void = { [weak self] received in
            guard let self else { return }
            let checkpoint = attempt.checkpoint
            Task {
                await self.recordProgress(
                    jobID: jobID,
                    attempt: attempt,
                    receivedByteCount: received,
                    strongETag: checkpoint?.byteCount == received ? checkpoint?.strongETag : nil
                )
            }
        }
        let result: DownloadTransferResult
        do {
            if allowResume, let transport = transport as? any CheckpointingDownloadTransport {
                result = try await transport.transfer(request, attempt: attempt, progress: progress)
            } else {
                result = try await transport.transfer(request, progress: progress)
            }
        } catch {
            // A delayed transport error is just as obsolete as a delayed result.
            try Task.checkCancellation()
            // A short response can end between progress reports. Carry its
            // exact prefix into the guarded mirror-failure transition. A
            // different source must still pass reconcilePartialFile.
            guard let checkpoint = attempt.checkpoint,
                  checkpoint.eventID == job.events.last?.id,
                  request.sourceURL.query == nil,
                  safeRegularFileSize(at: request.destinationURL) == checkpoint.byteCount else {
                throw error
            }
            switch error {
            case let DownloadTransportError.incomplete(expected, actual):
                guard expected == request.expectedByteCount, actual == checkpoint.byteCount else { throw error }
            default:
                // A delegate can report a raw NSError or a bridged URLError.
                let failure = error as NSError
                guard failure.domain == NSURLErrorDomain,
                      [NSURLErrorNetworkConnectionLost, NSURLErrorTimedOut, NSURLErrorNotConnectedToInternet]
                        .contains(failure.code) else { throw error }
            }
            job.receivedByteCount = checkpoint.byteCount
            job.etag = checkpoint.strongETag
            throw error
        }
        try Task.checkCancellation()
        return result
    }

    private func finishVerified(
        job: inout DownloadJob,
        artifact: DownloadProviderArtifact,
        at stagingURL: URL
    ) async throws {
        let expectedCompletionJob: DownloadJob
        if job.automaticallyImport {
            let expectedImportJob = job
            job.state = .importing
            job.updatedAt = Date()
            try await catalogStore.updateDownloadJobWithoutListing(
                job,
                replacing: expectedImportJob,
                advanceRevision: false
            )
            expectedCompletionJob = job
            let catalog = try await library.catalogSnapshot()
            if let existing = catalog.images.first(where: {
                $0.sha256 == artifact.sha256 && $0.byteCount == artifact.byteCount
            }) {
                job.imageID = existing.id
                try removeJobOwnedFileIfPresent(at: stagingURL)
                appendEvent(
                    .importCompleted,
                    "Verified content already exists in the managed library; reused its canonical image.",
                    to: &job,
                    at: Date()
                )
            } else {
                let image = try await verifiedImporter(
                    stagingURL,
                    artifact,
                    importOperationID(for: job)
                )
                guard image.sha256 == artifact.sha256, image.byteCount == artifact.byteCount else {
                    throw ServiceError.importFailed("Post-download import disagreed with verified provider metadata.")
                }
                job.imageID = image.id
                try removeJobOwnedFileIfPresent(at: stagingURL)
                appendEvent(.importCompleted, "Verified ISO imported into the managed library.", to: &job, at: Date())
            }
        } else {
            expectedCompletionJob = job
            let directory = completedDirectory.appendingPathComponent(job.id.uuidString, isDirectory: true)
            try Self.createOrValidatePrivateDirectory(directory)
            let destination = directory.appendingPathComponent(job.filename)
            guard destination.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL else {
                throw ServiceError.unsafePath("The completed download escaped its managed directory.")
            }
            if FileManager.default.fileExists(atPath: destination.path) {
                try removeJobOwnedFileIfPresent(at: destination)
            }
            try FileManager.default.moveItem(at: stagingURL, to: destination)
            job.completedRelativePath = "completed/\(job.id.uuidString)/\(job.filename)"
        }
        let now = Date()
        job.state = .completed
        job.receivedByteCount = job.expectedByteCount
        job.completedAt = now
        job.updatedAt = now
        job.failureCode = nil
        job.failureMessage = nil
        appendEvent(.completed, "Download completed with exact verified bytes.", to: &job, at: now)
        try await catalogStore.updateDownloadJobWithoutListing(
            job,
            replacing: expectedCompletionJob,
            advanceRevision: true
        )
    }

    private func recordProgress(
        jobID: UUID,
        attempt: DownloadTransferAttempt,
        receivedByteCount: Int64,
        strongETag: String?
    ) async {
        guard progressAttempts[jobID] === attempt else { return }
        _ = try? await catalogStore.recordDownloadProgress(
            jobID: jobID,
            attemptEventID: attempt.eventID,
            receivedByteCount: receivedByteCount,
            observedAt: Date(),
            strongETag: strongETag
        )
    }

    private func fail(jobID: UUID, error: Error) async {
        guard var job = try? await catalogStore.downloadJob(id: jobID),
              !Task.isCancelled, job.state != .paused, job.state != .cancelled else { return }
        let expectedJob = job
        let now = Date()
        job.state = .failed
        job.completedAt = now
        job.updatedAt = now
        job.failureCode = failureCode(for: error)
        job.failureMessage = String(error.localizedDescription.prefix(2_048))
        appendEvent(.failed, job.failureMessage ?? "Download failed.", to: &job, at: now)
        try? await catalogStore.updateDownloadJobWithoutListing(
            job,
            replacing: expectedJob,
            advanceRevision: true
        )
    }

    private func transition(
        _ job: inout DownloadJob,
        to state: DownloadJobState,
        event: DownloadJobEventKind,
        message: String,
        advanceRevision: Bool
    ) async throws {
        let expectedJob = job
        let now = Date()
        job.state = state
        job.updatedAt = now
        appendEvent(event, message, to: &job, at: now)
        try await catalogStore.updateDownloadJobWithoutListing(
            job,
            replacing: expectedJob,
            advanceRevision: advanceRevision
        )
    }

    private func preflight(job: DownloadJob) throws {
        let existing = max(0, safeRegularFileSize(at: stagingURL(for: job)) ?? 0)
        let remaining = max(0, job.expectedByteCount - existing)
        let importCopy = job.automaticallyImport ? job.expectedByteCount : 0
        let (work, overflow1) = remaining.addingReportingOverflow(importCopy)
        let (required, overflow2) = work.addingReportingOverflow(minimumFreeSpaceReserve)
        guard !overflow1, !overflow2 else {
            throw DownloadManagerError.insufficientCapacity(required: .max, available: 0)
        }
        if let available = try availableCapacity(downloadsDirectory), available < required {
            throw DownloadManagerError.insufficientCapacity(required: required, available: available)
        }
    }

    private func sameSource(_ source: DownloadProviderSource, as job: DownloadJob) -> Bool {
        guard source.id == job.sourceID, let original = job.sourceURL, source.url.query == nil,
              source.url.absoluteString.utf8.elementsEqual(original.absoluteString.utf8) else { return false }
        return job.resolvedURL.map { $0.absoluteString.utf8.elementsEqual(original.absoluteString.utf8) } ?? true
    }

    private func reconcilePartialFile(
        for job: inout DownloadJob,
        artifact: DownloadProviderArtifact,
        source: DownloadProviderSource
    ) throws {
        let actualSize = safeRegularFileSize(at: stagingURL(for: job))
        if actualSize == nil {
            job.receivedByteCount = 0
            job.etag = nil
            job.lastModified = nil
            return
        }
        guard actualSize == job.receivedByteCount, actualSize! < job.expectedByteCount else {
            try resetPartial(for: &job, message: "Partial-file metadata changed; restarted from byte zero.")
            return
        }
        if job.receivedByteCount == 0 {
            job.etag = nil
            job.lastModified = nil
        } else if !sameSource(source, as: job) {
            try resetPartial(for: &job, message: "The download source changed; restarted from byte zero.")
        } else if !artifact.supportsRangeRequests || job.etag.map(DownloadTransferRequest.isStrongETag) != true {
            try resetPartial(for: &job, message: "No strong resume validator was available; restarted from byte zero.")
        }
    }

    private func resetPartial(for job: inout DownloadJob, message: String) throws {
        try removeJobOwnedFileIfPresent(at: stagingURL(for: job))
        resetPartialMetadata(for: &job, message: message)
    }

    private func resetPartialMetadata(for job: inout DownloadJob, message: String) {
        job.receivedByteCount = 0
        job.etag = nil
        job.lastModified = nil
        job.resolvedURL = nil
        appendEvent(.restarted, message, to: &job, at: Date())
    }

    private func verificationMessage(for artifact: DownloadProviderArtifact) -> String {
        switch artifact.publisherVerification.kind {
        case .signedChecksumDigestPinnedByApplication:
            "SHA-256 matches the application-pinned digest from publisher-signed checksum metadata (\(artifact.publisherVerification.signingKeyFingerprint ?? "unknown key"))."
        case .signedChecksumManifest:
            "SHA-256 matches the verified publisher-signed checksum manifest."
        case .checksumOnly:
            "SHA-256 matches provider metadata; no publisher-signature claim is made."
        case .explicitLocalUserTrustDigest:
            "Exact size and SHA-256 match metadata explicitly trusted by the local management owner; no publisher-authenticity claim is made."
        }
    }

    /// Gives each explicit retry its own durable library-operation identity while
    /// keeping a restart of the same attempt idempotent.
    private func importOperationID(for job: DownloadJob) -> UUID {
        let digest = SHA256.hash(data: Data("download-import:\(job.id.uuidString):\(job.retryCount)".utf8))
        var bytes = Array(digest.prefix(16))
        bytes[6] = (bytes[6] & 0x0f) | 0x50
        bytes[8] = (bytes[8] & 0x3f) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    private func failureCode(for error: Error) -> String {
        switch error {
        case DownloadTransportError.redirectRejected: "redirectRejected"
        case DownloadTransportError.responseTooLarge: "responseTooLarge"
        case DownloadTransportError.restartRequired: "validatorChanged"
        case DownloadTransportError.incomplete: "truncatedResponse"
        case DownloadManagerError.insufficientCapacity: "insufficientCapacity"
        case DownloadManagerError.checksumMismatch: "checksumMismatch"
        case DownloadManagerError.transferInterrupted: "transferInterrupted"
        default: "downloadFailed"
        }
    }

    private func appendEvent(
        _ kind: DownloadJobEventKind,
        _ message: String,
        to job: inout DownloadJob,
        at timestamp: Date
    ) {
        let sequence = (job.events.map(\.sequence).max() ?? 0) + (job.events.isEmpty ? 0 : 1)
        job.events.append(.init(
            sequence: sequence,
            timestamp: timestamp,
            kind: kind,
            message: String(message.prefix(1_024))
        ))
        if job.events.count > DownloadJob.maximumEvents {
            job.events.removeFirst(job.events.count - DownloadJob.maximumEvents)
        }
    }

    private func stagingURL(for job: DownloadJob) -> URL {
        downloadsDirectory.appendingPathComponent(job.stagingRelativePath).standardizedFileURL
    }

    private func completedURL(for job: DownloadJob) -> URL? {
        job.completedRelativePath.map { downloadsDirectory.appendingPathComponent($0).standardizedFileURL }
    }

    private func downloadPartialFileObservation(for job: DownloadJob) -> DownloadPartialFileObservation {
        let url = stagingURL(for: job)
        guard url.path.hasPrefix(downloadsDirectory.path + "/") else {
            return .init(stagingRelativePath: job.stagingRelativePath, state: .unsafe)
        }
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0 else {
            return .init(
                stagingRelativePath: job.stagingRelativePath,
                state: errno == ENOENT ? .missing : .unsafe
            )
        }
        guard metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == geteuid(),
              metadata.st_nlink == 1,
              metadata.st_size >= 0 else {
            return .init(stagingRelativePath: job.stagingRelativePath, state: .unsafe)
        }
        return .init(
            stagingRelativePath: job.stagingRelativePath,
            state: .regular(byteCount: Int64(metadata.st_size))
        )
    }

    private func safeRegularFileSize(at url: URL) -> Int64? {
        guard url.path.hasPrefix(downloadsDirectory.path + "/") else { return nil }
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == geteuid(),
              metadata.st_nlink == 1 else { return nil }
        return Int64(metadata.st_size)
    }

    private func removeJobOwnedFileIfPresent(at url: URL, matching partial: FileHandle? = nil) throws {
        guard url.path.hasPrefix(downloadsDirectory.path + "/") else {
            throw ServiceError.unsafePath("The download cleanup target escaped its managed root.")
        }
        var metadata = stat()
        if lstat(url.path, &metadata) != 0 {
            guard errno == ENOENT else { throw ServiceError.importFailed("Could not inspect download cleanup state.") }
            return
        }
        guard metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == geteuid(),
              metadata.st_nlink == 1 else {
            throw ServiceError.unsafePath("Download cleanup stopped at an unsafe file.")
        }
        if let partial {
            var original = stat()
            guard fstat(partial.fileDescriptor, &original) == 0,
                  original.st_dev == metadata.st_dev, original.st_ino == metadata.st_ino else {
                throw DownloadTransportError.unsafeDestination
            }
        }
        try managedFileRemover(url)
    }

    private func removeEmptyParentIfOwned(_ url: URL, beneath root: URL) throws {
        guard url.standardizedFileURL.deletingLastPathComponent() == root.standardizedFileURL else { return }
        let contents = try FileManager.default.contentsOfDirectory(atPath: url.path)
        if contents.isEmpty { try FileManager.default.removeItem(at: url) }
    }

    private func sha256File(at url: URL, expectedByteCount: Int64) async throws -> String {
        let descriptor = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else { throw ServiceError.importFailed("Could not open the completed download for verification.") }
        defer { Darwin.close(descriptor) }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == geteuid(),
              metadata.st_nlink == 1,
              Int64(metadata.st_size) == expectedByteCount else {
            throw ServiceError.importFailed("The completed download changed before verification.")
        }
        var digest = SHA256()
        var total: Int64 = 0
        var buffer = [UInt8](repeating: 0, count: 4 * 1_024 * 1_024)
        while true {
            try Task.checkCancellation()
            let count = Darwin.read(descriptor, &buffer, buffer.count)
            if count == 0 { break }
            guard count > 0 else { throw ServiceError.importFailed("Could not read the completed download for verification.") }
            digest.update(data: Data(buffer.prefix(count)))
            total += Int64(count)
            guard total <= expectedByteCount else { throw DownloadTransportError.responseTooLarge }
        }
        guard total == expectedByteCount else {
            throw DownloadTransportError.incomplete(expected: expectedByteCount, actual: total)
        }
        return digest.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private nonisolated static func createOrValidatePrivateDirectory(_ url: URL) throws {
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: url.path) {
            try fileManager.createDirectory(
                at: url,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == geteuid(),
              (metadata.st_mode & 0o077) == 0 else {
            throw ServiceError.invalidConfiguration("The managed Downloads directory must be an owner-controlled private directory.")
        }
    }

    public nonisolated static func volumeAvailableCapacity(at url: URL) throws -> Int64? {
        try url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
    }
}
