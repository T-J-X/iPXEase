import CryptoKit
import Darwin
import Foundation
import PXECore

private enum DownloadManagerError: Error, LocalizedError {
    case insufficientCapacity(required: Int64, available: Int64)
    case checksumMismatch(actual: String)
    case transferInterrupted
    case stagingChanged

    var errorDescription: String? {
        switch self {
        case .insufficientCapacity(let required, let available):
            "The download requires \(required) available bytes including staging, import copy, and reserve; \(available) bytes are available."
        case .stagingChanged:
            "The staged download changed. Check the job’s staging file before retrying."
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
    // Pin the managed parents for this manager's lifetime. A same-name
    // replacement can have the same owner and permissions as the original.
    private var directoryPins: [String: FileHandle] = [:]
    private var completedSeals: [UUID: ReadOnlyISODescriptorVerifier.Seal] = [:]
    private struct PendingPartialRemoval {
        let eventID: UUID
        let seal: ReadOnlyISODescriptorVerifier.Seal
    }
    private var pendingPartialRemovals: [UUID: PendingPartialRemoval] = [:]
    private let library: ManagedLibrary
    private let catalogStore: CatalogStore
    private let transport: any DownloadTransport
    typealias DescriptorImporter = @Sendable (
        FileHandle, URL, DownloadProviderArtifact, UUID
    ) async throws -> ManagedBootImage
    private let verifiedImporter: DescriptorImporter
    private let seedProviders: [VerifiedDownloadProvider]
    private let availableCapacity: CapacityProvider
    private let managedFileRemover: ManagedFileRemover?
    private let minimumFreeSpaceReserve: Int64
    private var activeTasks: [UUID: Task<Void, Never>] = [:]
    private var progressAttempts: [UUID: DownloadTransferAttempt] = [:]
    private var controlInFlightJobIDs: Set<UUID> = []
    private var completedControls: UInt64 = 0
    private var schedulingReadID: UUID?
    private var attemptedQueueEvents: [UUID: UUID] = [:]
    private var hasUnconfirmedQueuedWork = false
    private var recoveryTask: Task<Void, Error>?
    private var recovered = false

    public init(
        libraryRoot: URL,
        library: ManagedLibrary,
        transport: any DownloadTransport = URLSessionDownloadTransport(),
        seedProvider: VerifiedDownloadProvider? = nil,
        minimumFreeSpaceReserve: Int64 = 512 * 1_024 * 1_024,
        availableCapacity: @escaping CapacityProvider = DownloadManager.volumeAvailableCapacity,
        managedFileRemover: ManagedFileRemover? = nil,
        verifiedImporter: VerifiedImporter? = nil
    ) throws {
        try self.init(
            libraryRoot: libraryRoot, library: library, transport: transport, seedProvider: seedProvider,
            minimumFreeSpaceReserve: minimumFreeSpaceReserve, availableCapacity: availableCapacity,
            managedFileRemover: managedFileRemover,
            descriptorImporter: { input, stagedURL, artifact, operationID in
                if let verifiedImporter {
                    return try await verifiedImporter(stagedURL, artifact, operationID)
                }
                return try await library.importISO(
                    fromReadOnlyFileHandle: input,
                    originalFilename: artifact.filename,
                    options: ImportOptions(
                        preferredDisplayName: artifact.displayName,
                        minimumFreeSpaceReserve: minimumFreeSpaceReserve
                    ),
                    operationID: operationID,
                    expectedDownload: artifact
                )
            }
        )
    }

    // Native importers read the same descriptor we hashed, even after a
    // suspension. The public URL-based injection point remains available.
    init(
        libraryRoot: URL,
        library: ManagedLibrary,
        transport: any DownloadTransport,
        seedProvider: VerifiedDownloadProvider? = nil,
        minimumFreeSpaceReserve: Int64 = 512 * 1_024 * 1_024,
        availableCapacity: @escaping CapacityProvider = DownloadManager.volumeAvailableCapacity,
        managedFileRemover: ManagedFileRemover? = nil,
        descriptorImporter: @escaping DescriptorImporter
    ) throws {
        guard minimumFreeSpaceReserve >= 0 else {
            throw ServiceError.invalidConfiguration("The download free-space reserve cannot be negative.")
        }
        let root = libraryRoot.standardizedFileURL
        let downloads = root.appendingPathComponent("Support/Downloads", isDirectory: true)
        let jobs = downloads.appendingPathComponent("jobs", isDirectory: true)
        let completed = downloads.appendingPathComponent("completed", isDirectory: true)
        if !FileManager.default.fileExists(atPath: downloads.path) {
            try FileManager.default.createDirectory(
                at: downloads, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
        }
        for directory in [downloads, jobs, completed] {
            guard let pin = try Self.checkedDirectory(directory, create: true) else {
                throw ServiceError.invalidConfiguration("Could not prepare the private Downloads folders.")
            }
            directoryPins[directory.path] = pin
        }
        let legacy = downloads.appendingPathComponent("downloads", isDirectory: true)
        directoryPins[legacy.path] = try? Self.checkedDirectory(legacy, create: false)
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
        self.verifiedImporter = descriptorImporter
    }

    /// This observation cannot start recovery or dispatch a queued job.
    /// Keep maintenance out while a cancelled writer retires and while the
    /// scheduler is between jobs or cannot resolve a queued event.
    var hasUnsettledWork: Bool {
        recoveryTask != nil || schedulingReadID != nil || !activeTasks.isEmpty
            || !controlInFlightJobIDs.isEmpty || !attemptedQueueEvents.isEmpty || hasUnconfirmedQueuedWork
    }

    public func listing() async throws -> DownloadListing {
        try await recoverIfNeeded()
        await reconcileCancelledCleanup()
        // A scheduling read can fail after enqueue commits. Only a read
        // started for that same outstanding request may satisfy it.
        let pending = schedulingReadID
        let listing = try await catalogStore.downloadListing()
        if let pending { finishSchedulingRead(id: pending, listing: listing) }
        return listing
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
        guard downloadPartialFileObservation(for: job).state == .missing else {
            throw ServiceError.unsafePath("Move the unexpected file out of download staging before creating this job.")
        }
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
        await reconcileCancelledCleanup(applying: request.jobID)
        guard let observedJob = try await catalogStore.downloadJob(id: request.jobID) else {
            throw ServiceError.invalidConfiguration("The download job no longer exists.")
        }
        // Hash before the revision-checked transaction, then recheck the
        // descriptor and path before unlinking. A filename is not ownership.
        let completed = request.action == .removeHistory ? try await verifiedCompletion(for: observedJob) : nil
        let stopping = request.action == .pause || request.action == .cancel
        let attempt = stopping ? progressAttempts[request.jobID] : nil
        let commit: DownloadJobControlCommit
        let partial: StagedFile?
        attempt?.beginControl()
        do {
            let observation = downloadPartialFileObservation(for: observedJob)
            // A failed identity check is durable. Retry and Remove History
            // must not later discard someone else's replacement file.
            if observedJob.failureCode == "stagingChanged", observation.state != .missing {
                throw ServiceError.unsafePath("Move the unexpected file out of download staging before continuing.")
            }
            if observation.state == .unsafe, request.action != .pause {
                throw ServiceError.unsafePath("The download staging path is not a private regular file.")
            }
            if request.action != .pause, observedJob.state != .completed,
               let count = observation.regularFileByteCount {
                guard observedJob.state != .cancelled || observedJob.receivedByteCount > 0 else {
                    throw ServiceError.unsafePath("Move the unexpected file out of cancelled download staging first.")
                }
                let file = try StagedFile(at: stagingURL(for: observedJob), expectedByteCount: count)
                guard hasTransferEvidence(for: observedJob) || matchesPendingRemoval(file, for: observedJob) else {
                    throw ServiceError.unsafePath("Move the unexpected file out of download staging before continuing.")
                }
                partial = file
            } else {
                partial = nil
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
        if request.action != .pause { pendingPartialRemovals.removeValue(forKey: request.jobID) }
        if commit.shouldRemoveStagingFile, let partial {
            // Resume and Retry clear the byte count before attempting cleanup.
            // Keep authority for that exact file if the first unlink fails.
            if let next = result.jobs.first(where: { $0.id == request.jobID }),
               next.state == .queued || next.state == .cancelled, let eventID = next.events.last?.id {
                pendingPartialRemovals[request.jobID] = PendingPartialRemoval(eventID: eventID, seal: partial.seal)
            }
            try partial.requireCurrent()
            try removeJobOwnedFileIfPresent(at: partial.url, matching: partial.input)
            pendingPartialRemovals.removeValue(forKey: request.jobID)
        }
        if commit.requiresHistoryRemovalFinalization {
            if let completed {
                guard completed.url == completedURL(for: commit.previousJob) else {
                    throw ServiceError.unsafePath("The completed download path changed.")
                }
                try completed.requireCurrent()
                try removeJobOwnedFileIfPresent(at: completed.url, matching: completed.input)
                try removeEmptyParentIfOwned(completed.url.deletingLastPathComponent())
            }
            result = try await catalogStore.removeDownloadJob(
                id: request.jobID,
                expectedRevision: request.expectedRevision
            )
            directoryPins.removeValue(forKey: completedDirectory.appendingPathComponent(request.jobID.uuidString).path)
            completedSeals.removeValue(forKey: request.jobID)
        }
        return result
    }

    /// A zero-byte cancellation records intent, not file identity. Only a
    /// matching observation from this manager can authorize a cleanup retry.
    /// After a restart, preserve unexpected files for the operator to move.
    private func reconcileCancelledCleanup(applying jobID: UUID? = nil) async {
        guard !pendingPartialRemovals.isEmpty else { return }
        let observedControls = completedControls
        guard let listing = try? await catalogStore.downloadListing(),
              observedControls == completedControls else { return }
        // A retry may already be writing to the same path. Only the manager
        // that still sees the cancelled generation may honor cleanup intent.
        for job in listing.jobs where job.state == .cancelled && job.receivedByteCount == 0
            && activeTasks[job.id] == nil && (job.id == jobID || !controlInFlightJobIDs.contains(job.id)) {
            guard let receipt = pendingPartialRemovals[job.id], receipt.eventID == job.events.last?.id else { continue }
            let observation = downloadPartialFileObservation(for: job)
            if observation.state == .missing { pendingPartialRemovals.removeValue(forKey: job.id) }
            guard let count = observation.regularFileByteCount else { continue }
            do {
                let file = try StagedFile(at: stagingURL(for: job), expectedByteCount: count)
                guard file.seal == receipt.seal else { continue }
                try file.requireCurrent()
                try removeJobOwnedFileIfPresent(at: file.url, matching: file.input)
                pendingPartialRemovals.removeValue(forKey: job.id)
            } catch { continue }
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
        guard activeTasks.isEmpty else { return }
        let id = UUID()
        schedulingReadID = id
        guard let listing = try? await catalogStore.downloadListing() else { return }
        finishSchedulingRead(id: id, listing: listing)
    }

    private func finishSchedulingRead(id: UUID, listing: DownloadListing) {
        guard schedulingReadID == id else { return }
        schedulingReadID = nil
        guard activeTasks.isEmpty else { return }
        // If the catalog could neither claim nor fail a queued event, do
        // not dispatch it in a tight loop. A new Resume or Retry event is
        // independently eligible. Keep only the bounded current queue.
        // A queued row needs a matching event. Only an explicit control can
        // retire an unresolved row or give it a new queue event.
        let pending = listing.jobs.filter { $0.state == .queued }
        let queued = pending.filter { $0.events.last?.kind == .queued }
        hasUnconfirmedQueuedWork = pending.count != queued.count
        attemptedQueueEvents = attemptedQueueEvents.filter { id, event in
            queued.contains { $0.id == id && $0.events.last?.id == event }
        }
        guard let job = queued
                .filter({ !controlInFlightJobIDs.contains($0.id) && $0.events.last?.id != attemptedQueueEvents[$0.id] })
                .min(by: { $0.createdAt < $1.createdAt }),
              let eventID = job.events.last?.id else { return }
        attemptedQueueEvents[job.id] = eventID
        let task = Task { [weak self] in
            guard let self else { return }
            await self.run(jobID: job.id, queuedEventID: eventID)
            await self.finished(jobID: job.id)
        }
        activeTasks[job.id] = task
    }

    private func finished(jobID: UUID) async {
        activeTasks.removeValue(forKey: jobID)
        await scheduleAvailableJob()
    }

    private func run(jobID: UUID, queuedEventID: UUID) async {
        var unclaimedEvent: UUID? = queuedEventID
        do {
            guard var job = try await catalogStore.downloadJob(id: jobID), job.state == .queued,
                  job.events.last?.kind == .queued, job.events.last?.id == queuedEventID else { return }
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
            unclaimedEvent = nil
            try Task.checkCancellation()
            try preflight(job: job)
            try await transfer(job: &job, artifact: artifact)
        } catch is CancellationError, DownloadTransportError.cancelled {
            // A transport can end on its own. Only a control that retired
            // this task has already committed a replacement state.
            guard !Task.isCancelled else { return }
            await fail(jobID: jobID, error: DownloadManagerError.transferInterrupted, unclaimedEvent: unclaimedEvent)
        } catch {
            await fail(jobID: jobID, error: error, unclaimedEvent: unclaimedEvent)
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
                guard try privateParent(of: destination) != nil else { throw DownloadManagerError.stagingChanged }
                let staging = try StagedFile(at: destination, expectedByteCount: artifact.byteCount)
                defer { try? staging.input.close() }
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
                let digest = try await staging.digest()
                job.actualSHA256 = digest
                guard digest == artifact.sha256 else {
                    let expectedChecksumFailureJob = job
                    job.verificationState = .failed
                    try removeJobOwnedFileIfPresent(at: destination, matching: staging.input)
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
                try await finishVerified(job: &job, artifact: artifact, staging: staging)
                return
            } catch DownloadManagerError.stagingChanged {
                throw DownloadManagerError.stagingChanged
            } catch is CancellationError {
                throw CancellationError()
            } catch DownloadTransportError.cancelled {
                throw DownloadTransportError.cancelled
            } catch {
                // Local import or publication failures cannot be repaired by
                // downloading the same verified bytes from another mirror.
                guard job.verificationState != .verified else { throw error }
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
        guard try privateParent(of: request.destinationURL) != nil else { throw DownloadManagerError.stagingChanged }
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
        staging: StagedFile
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
            try staging.requireCurrent()
            let image: ManagedBootImage
            let message: String
            do {
                if let existing = catalog.images.first(where: {
                    $0.sha256 == artifact.sha256 && $0.byteCount == artifact.byteCount
                }) {
                    try await library.requireDownloadDuplicate(existing)
                    image = existing
                    message = "Verified content already exists in the managed library; reused its canonical image."
                } else {
                    image = try await verifiedImporter(staging.input, staging.url, artifact, importOperationID(for: job))
                    message = "Verified ISO imported into the managed library."
                }
            } catch {
                try staging.requireCurrent()
                throw error
            }
            try staging.requireCurrent()
            guard image.sha256 == artifact.sha256, image.byteCount == artifact.byteCount else {
                throw ServiceError.importFailed("Post-download import disagreed with verified provider metadata.")
            }
            try removeJobOwnedFileIfPresent(at: staging.url, matching: staging.input)
            job.imageID = image.id
            appendEvent(.importCompleted, message, to: &job, at: Date())
        } else {
            expectedCompletionJob = job
            let directory = completedDirectory.appendingPathComponent(job.id.uuidString, isDirectory: true)
            let destination = directory.appendingPathComponent(job.filename)
            guard destination.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL else {
                throw ServiceError.unsafePath("The completed download escaped its managed directory.")
            }
            try staging.requireCurrent()
            guard let source = try privateParent(of: staging.url),
                  let target = try privateParent(of: destination, create: true) else {
                throw DownloadManagerError.stagingChanged
            }
            guard renameatx_np(
                source.fileDescriptor, staging.url.lastPathComponent,
                target.fileDescriptor, destination.lastPathComponent, UInt32(RENAME_EXCL)
            ) == 0 else {
                throw ServiceError.importFailed("Could not move the verified download to a new, unused destination.")
            }
            completedSeals[job.id] = try staging.requireMovedFile(at: destination)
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

    private func fail(jobID: UUID, error: Error, unclaimedEvent: UUID?) async {
        guard var job = try? await catalogStore.downloadJob(id: jobID),
              !Task.isCancelled, job.state != .paused, !job.state.isTerminal else { return }
        if let unclaimedEvent {
            guard job.state == .queued, job.events.last?.kind == .queued,
                  job.events.last?.id == unclaimedEvent else { return }
        } else if job.state == .queued { return }
        let expectedJob = job
        let now = Date()
        job.state = .failed
        job.completedAt = now
        job.updatedAt = now
        job.failureCode = failureCode(for: error)
        if job.failureCode == "stagingChanged" {
            job.verificationState = .failed
            job.actualSHA256 = nil
        }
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
        guard try privateParent(of: stagingURL(for: job), create: true) != nil else {
            throw DownloadManagerError.stagingChanged
        }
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

    private func hasTransferEvidence(for job: DownloadJob) -> Bool {
        // Pause, preflight and interruption do not write bytes. An earlier
        // source selection stops counting when a new queue entry is recorded.
        job.receivedByteCount > 0 || job.events.last(where: {
            $0.kind == .queued || $0.kind == .sourceSelected
        })?.kind == .sourceSelected
    }

    private func matchesPendingRemoval(_ file: StagedFile, for job: DownloadJob) -> Bool {
        guard let receipt = pendingPartialRemovals[job.id] else { return false }
        return receipt.eventID == job.events.last(where: { $0.kind == .queued })?.id && receipt.seal == file.seal
    }

    private func reconcilePartialFile(
        for job: inout DownloadJob,
        artifact: DownloadProviderArtifact,
        source: DownloadProviderSource
    ) throws {
        let observation = downloadPartialFileObservation(for: job)
        if observation.state == .unsafe { throw DownloadManagerError.stagingChanged }
        guard let actualSize = observation.regularFileByteCount else {
            pendingPartialRemovals.removeValue(forKey: job.id)
            job.receivedByteCount = 0
            job.etag = nil
            job.lastModified = nil
            return
        }
        if !hasTransferEvidence(for: job) {
            let file = try StagedFile(at: stagingURL(for: job), expectedByteCount: actualSize)
            guard matchesPendingRemoval(file, for: job) else { throw DownloadManagerError.stagingChanged }
            try file.requireCurrent()
            try removeJobOwnedFileIfPresent(at: file.url, matching: file.input)
            pendingPartialRemovals.removeValue(forKey: job.id)
            return
        }
        guard actualSize == job.receivedByteCount, actualSize < job.expectedByteCount else {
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
        case DownloadManagerError.stagingChanged: "stagingChanged"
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
        do {
            guard try privateParent(of: url) != nil else {
                return .init(stagingRelativePath: job.stagingRelativePath, state: .missing)
            }
        } catch {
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
        guard (try? privateParent(of: url)) != nil else { return nil }
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == geteuid(),
              metadata.st_nlink == 1 else { return nil }
        return Int64(metadata.st_size)
    }

    private func removeJobOwnedFileIfPresent(at url: URL, matching partial: FileHandle? = nil) throws {
        guard let parent = try privateParent(of: url) else { return }
        var metadata = stat()
        if fstatat(parent.fileDescriptor, url.lastPathComponent, &metadata, AT_SYMLINK_NOFOLLOW) != 0 {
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
        if let managedFileRemover {
            try managedFileRemover(url)
        } else if unlinkat(parent.fileDescriptor, url.lastPathComponent, 0) != 0, errno != ENOENT {
            throw ServiceError.importFailed("Could not remove the managed download.")
        }
    }

    private func verifiedCompletion(for job: DownloadJob) async throws -> StagedFile? {
        guard let url = completedURL(for: job), try privateParent(of: url) != nil else { return nil }
        var metadata = stat()
        if lstat(url.path, &metadata) != 0, errno == ENOENT { return nil }
        guard job.state == .completed, !job.automaticallyImport,
              job.verificationState == .verified, job.actualSHA256 == job.expectedSHA256,
              let file = try? StagedFile(at: url, expectedByteCount: job.expectedByteCount),
              completedSeals[job.id].map({ $0 == file.seal }) ?? true,
              try await file.digest() == job.expectedSHA256 else {
            throw ServiceError.unsafePath("Move the unexpected file out of the completed download folder first.")
        }
        return file
    }

    private func removeEmptyParentIfOwned(_ directory: URL) throws {
        guard directory.deletingLastPathComponent().path == completedDirectory.path,
              let root = directoryPins[completedDirectory.path],
              let pin = directoryPins[directory.path],
              try Self.checkedDirectory(directory, matching: pin, create: false) != nil else { return }
        // Never enumerate then recursively delete. A sibling can appear at any time.
        if unlinkat(root.fileDescriptor, directory.lastPathComponent, AT_REMOVEDIR) != 0,
           errno != ENOENT, errno != ENOTEMPTY, errno != EEXIST {
            throw ServiceError.importFailed("Could not remove the empty completed download folder.")
        }
    }

    /// Keep the inode alive until the final move or cleanup. Recheck the
    /// complete seal after suspending so in-place changes are caught too.
    private struct StagedFile: Sendable {
        let url: URL
        let input: FileHandle
        let seal: ReadOnlyISODescriptorVerifier.Seal

        init(at url: URL, expectedByteCount: Int64) throws {
            let fd = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
            guard fd >= 0 else { throw DownloadManagerError.stagingChanged }
            var metadata = stat()
            guard fstat(fd, &metadata) == 0,
                  metadata.st_mode & S_IFMT == S_IFREG, metadata.st_uid == geteuid(),
                  metadata.st_nlink == 1, Int64(metadata.st_size) == expectedByteCount else {
                Darwin.close(fd)
                throw DownloadManagerError.stagingChanged
            }
            self.url = url
            self.input = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            self.seal = ReadOnlyISODescriptorVerifier.seal(metadata: metadata)
        }

        func digest() async throws -> String {
            let result: ReadOnlyISODescriptorVerifier.Verification
            do {
                result = try await ReadOnlyISODescriptorVerifier.verify(
                    descriptor: input.fileDescriptor, expectedByteCount: seal.byteCount, label: "staged download"
                )
            } catch {
                try requireCurrent()
                throw error
            }
            try requireCurrent()
            guard result.seal == seal, let digest = result.sha256 else { throw DownloadManagerError.stagingChanged }
            return digest
        }

        func requireCurrent() throws {
            try Task.checkCancellation()
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0,
                  ReadOnlyISODescriptorVerifier.seal(metadata: metadata) == seal else {
                throw DownloadManagerError.stagingChanged
            }
        }

        func requireMovedFile(at destination: URL) throws -> ReadOnlyISODescriptorVerifier.Seal {
            // A rename can update ctime. Check identity, size and mtime.
            var metadata = stat()
            guard lstat(destination.path, &metadata) == 0 else { throw DownloadManagerError.stagingChanged }
            let moved = ReadOnlyISODescriptorVerifier.seal(metadata: metadata)
            guard moved.device == seal.device, moved.inode == seal.inode, moved.linkCount == 1,
                  moved.byteCount == seal.byteCount, moved.ownerUserID == seal.ownerUserID,
                  moved.mode == seal.mode, moved.modifiedSeconds == seal.modifiedSeconds,
                  moved.modifiedNanoseconds == seal.modifiedNanoseconds else { throw DownloadManagerError.stagingChanged }
            return moved
        }
    }

    /// Only preflight and publication can create a missing child. Observation
    /// and cleanup must not recreate folders moved away by the operator.
    private func privateParent(of url: URL, create: Bool = false) throws -> FileHandle? {
        let folder = url.deletingLastPathComponent()
        let legacy = downloadsDirectory.appendingPathComponent("downloads", isDirectory: true)
        var parents = [downloadsDirectory]
        if folder.deletingLastPathComponent().path == completedDirectory.path,
           UUID(uuidString: folder.lastPathComponent)?.uuidString == folder.lastPathComponent {
            parents.append(completedDirectory)
        } else if folder.path != jobsDirectory.path && folder.path != legacy.path {
            throw ServiceError.unsafePath("The download path escaped its managed directory.")
        }
        parents.append(folder)
        for directory in parents {
            guard let pin = try Self.checkedDirectory(
                directory, matching: directoryPins[directory.path], create: create && directory.path != downloadsDirectory.path
            ) else { return nil }
            directoryPins[directory.path] = pin
        }
        return directoryPins[folder.path]
    }

    private nonisolated static func checkedDirectory(
        _ url: URL, matching pin: FileHandle? = nil, create: Bool
    ) throws -> FileHandle? {
        let unsafe = ServiceError.unsafePath("The managed download folder changed or is no longer private.")
        var metadata = stat()
        if lstat(url.path, &metadata) != 0 {
            guard errno == ENOENT else { throw unsafe }
            guard create else { return nil }
            guard mkdir(url.path, 0o700) == 0 else { throw unsafe }
            return try checkedDirectory(url, create: false)
        }
        guard metadata.st_mode & S_IFMT == S_IFDIR, metadata.st_uid == geteuid(),
              metadata.st_mode & 0o077 == 0 else { throw unsafe }
        let handle: FileHandle
        if let pin {
            handle = pin
        } else {
            let fd = Darwin.open(url.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
            guard fd >= 0 else { throw unsafe }
            handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        }
        var original = stat()
        guard fstat(handle.fileDescriptor, &original) == 0,
              original.st_dev == metadata.st_dev, original.st_ino == metadata.st_ino else { throw unsafe }
        return handle
    }

    public nonisolated static func volumeAvailableCapacity(at url: URL) throws -> Int64? {
        try url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
    }
}
