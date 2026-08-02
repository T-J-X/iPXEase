import CryptoKit
import Darwin
import Foundation
import PXECore

private enum DownloadManagerError: Error, LocalizedError {
    case insufficientCapacity(required: Int64, available: Int64)
    case checksumMismatch(actual: String)

    var errorDescription: String? {
        switch self {
        case .insufficientCapacity(let required, let available):
            "The download requires \(required) available bytes including staging, import copy, and reserve; \(available) bytes are available."
        case .checksumMismatch:
            "The downloaded SHA-256 does not match the provider metadata accepted for this source."
        }
    }
}

public actor DownloadManager {
    public typealias CapacityProvider = @Sendable (URL) throws -> Int64?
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
    private let seedProvider: VerifiedDownloadProvider
    private let availableCapacity: CapacityProvider
    private let minimumFreeSpaceReserve: Int64
    private var activeTasks: [UUID: Task<Void, Never>] = [:]
    private var recovered = false

    public init(
        libraryRoot: URL,
        library: ManagedLibrary,
        transport: any DownloadTransport = URLSessionDownloadTransport(),
        seedProvider: VerifiedDownloadProvider? = nil,
        minimumFreeSpaceReserve: Int64 = 512 * 1_024 * 1_024,
        availableCapacity: @escaping CapacityProvider = DownloadManager.volumeAvailableCapacity,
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
        self.seedProvider = try seedProvider ?? DownloadProviderManifest.verifiedBuiltInUbuntu()
        self.minimumFreeSpaceReserve = minimumFreeSpaceReserve
        self.availableCapacity = availableCapacity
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
        try await recoverIfNeeded()
        let listing = try await catalogStore.downloadListing()
        guard listing.revision == request.expectedRevision,
              var job = listing.jobs.first(where: { $0.id == request.jobID }) else {
            throw ServiceError.invalidConfiguration("Download state changed or the job no longer exists.")
        }
        let now = Date()
        switch request.action {
        case .pause:
            guard job.state == .queued || job.state == .preflighting || job.state == .downloading else {
                throw ServiceError.invalidConfiguration("Only queued or transferring download work can be paused.")
            }
            job.state = .paused
            job.completedAt = nil
            job.updatedAt = now
            appendEvent(.paused, "Download paused.", to: &job, at: now)
            let result = try await catalogStore.updateDownloadJob(job, advanceRevision: true)
            activeTasks[job.id]?.cancel()
            await scheduleAvailableJob()
            return result
        case .resume:
            guard job.state == .paused || job.state == .interrupted else {
                throw ServiceError.invalidConfiguration("Only paused or interrupted work can resume.")
            }
            try sanitizeReusablePartial(for: &job)
            job.state = .queued
            job.completedAt = nil
            job.failureCode = nil
            job.failureMessage = nil
            job.updatedAt = now
            appendEvent(.queued, "Download queued to resume after source revalidation.", to: &job, at: now)
            let result = try await catalogStore.updateDownloadJob(job, advanceRevision: true)
            await scheduleAvailableJob()
            return result
        case .cancel:
            guard job.state == .queued || job.state == .preflighting || job.state == .downloading ||
                    job.state == .paused || job.state == .interrupted else {
                throw ServiceError.invalidConfiguration(
                    "Only queued, transferring, paused, or interrupted download work can be cancelled."
                )
            }
            activeTasks[job.id]?.cancel()
            let mayKeep = request.keepReusablePartial &&
                job.etag.map(DownloadTransferRequest.isStrongETag) == true &&
                safeRegularFileSize(at: stagingURL(for: job)) == job.receivedByteCount
            if !mayKeep {
                try removeJobOwnedFileIfPresent(at: stagingURL(for: job))
                job.receivedByteCount = 0
                job.etag = nil
                job.lastModified = nil
            }
            job.state = .cancelled
            job.completedAt = now
            job.updatedAt = now
            appendEvent(
                .cancelled,
                mayKeep ? "Download cancelled; reusable validated partial retained." : "Download cancelled and job-owned partial removed.",
                to: &job,
                at: now
            )
            let result = try await catalogStore.updateDownloadJob(job, advanceRevision: true)
            await scheduleAvailableJob()
            return result
        case .retry:
            guard job.state == .failed || job.state == .cancelled else {
                throw ServiceError.invalidConfiguration("Only failed or cancelled download work can be retried.")
            }
            guard job.retryCount < 16 else {
                throw ServiceError.invalidConfiguration("This download reached its bounded retry limit.")
            }
            try sanitizeReusablePartial(for: &job)
            job.state = .queued
            job.verificationState = .pending
            job.actualSHA256 = nil
            job.completedAt = nil
            job.failureCode = nil
            job.failureMessage = nil
            job.updatedAt = now
            appendEvent(.queued, "Download retry queued.", to: &job, at: now)
            let result = try await catalogStore.updateDownloadJob(job, advanceRevision: true)
            await scheduleAvailableJob()
            return result
        case .removeHistory:
            guard job.state.isTerminal else {
                throw ServiceError.invalidConfiguration("Only terminal download history can be removed.")
            }
            try removeJobOwnedFileIfPresent(at: stagingURL(for: job))
            if let completedURL = completedURL(for: job) {
                try removeJobOwnedFileIfPresent(at: completedURL)
                try removeEmptyParentIfOwned(completedURL.deletingLastPathComponent(), beneath: completedDirectory)
            }
            return try await catalogStore.removeDownloadJob(id: job.id, expectedRevision: request.expectedRevision)
        }
    }

    private func recoverIfNeeded() async throws {
        guard !recovered else { return }
        recovered = true
        do {
            var listing = try await catalogStore.downloadListing()
            if !listing.providers.contains(where: {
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
                    let now = Date()
                    job.state = .interrupted
                    job.updatedAt = now
                    appendEvent(
                        .interrupted,
                        "Daemon restart interrupted active work; Resume will revalidate the source and partial file.",
                        to: &job,
                        at: now
                    )
                    _ = try await catalogStore.updateDownloadJob(job, advanceRevision: true)
                default:
                    break
                }
            }
            await scheduleAvailableJob()
        } catch {
            recovered = false
            throw error
        }
    }

    private func scheduleAvailableJob() async {
        guard activeTasks.isEmpty else { return }
        guard let listing = try? await catalogStore.downloadListing(),
              let job = listing.jobs
                .filter({ $0.state == .queued && activeTasks[$0.id] == nil })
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
        } catch is CancellationError {
            return
        } catch DownloadTransportError.cancelled {
            return
        } catch {
            await fail(jobID: jobID, error: error)
        }
    }

    private func transfer(job: inout DownloadJob, artifact: DownloadProviderArtifact) async throws {
        let destination = stagingURL(for: job)
        var lastError: Error?
        for source in artifact.orderedSources {
            try Task.checkCancellation()
            guard var current = try await catalogStore.downloadJob(id: job.id), current.state != .paused,
                  current.state != .cancelled else { return }
            job = current
            try reconcilePartialFile(for: &job, artifact: artifact)
            job.sourceID = source.id
            job.sourceURL = source.url
            job.resolvedURL = nil
            job.verificationState = .pending
            job.actualSHA256 = nil
            job.state = .downloading
            job.updatedAt = Date()
            appendEvent(.sourceSelected, "Selected \(source.displayName).", to: &job, at: job.updatedAt)
            _ = try await catalogStore.updateDownloadJob(job, advanceRevision: false)

            let allowedHosts = Set((source.allowedRedirectHosts + [source.url.host ?? ""]).map { $0.lowercased() })
            let request = DownloadTransferRequest(
                sourceURL: source.url,
                allowedRedirectHosts: allowedHosts,
                destinationURL: destination,
                expectedByteCount: artifact.byteCount,
                resumeOffset: job.receivedByteCount,
                strongETag: job.receivedByteCount > 0 ? job.etag : nil
            )
            let jobID = job.id
            do {
                let result: DownloadTransferResult
                do {
                    let transferResult = try await transport.transfer(request) { [weak self] received in
                        guard let self else { return }
                        Task { await self.recordProgress(jobID: jobID, receivedByteCount: received) }
                    }
                    try Task.checkCancellation()
                    result = transferResult
                } catch DownloadTransportError.restartRequired where job.receivedByteCount > 0 {
                    try resetPartial(for: &job, message: "The source validator changed; restarted from byte zero.")
                    _ = try await catalogStore.updateDownloadJob(job, advanceRevision: false)
                    let transferResult = try await transport.transfer(DownloadTransferRequest(
                        sourceURL: source.url,
                        allowedRedirectHosts: allowedHosts,
                        destinationURL: destination,
                        expectedByteCount: artifact.byteCount
                    )) { [weak self] received in
                        guard let self else { return }
                        Task { await self.recordProgress(jobID: jobID, receivedByteCount: received) }
                    }
                    try Task.checkCancellation()
                    result = transferResult
                }
                job.receivedByteCount = result.totalByteCount
                job.resolvedURL = result.finalURL
                job.etag = result.strongETag
                job.lastModified = result.lastModified
                job.state = .verifying
                job.updatedAt = Date()
                _ = try await catalogStore.updateDownloadJob(job, advanceRevision: false)
                let digest = try await sha256File(at: destination, expectedByteCount: artifact.byteCount)
                job.actualSHA256 = digest
                guard digest == artifact.sha256 else {
                    job.verificationState = .failed
                    try removeJobOwnedFileIfPresent(at: destination)
                    job.receivedByteCount = 0
                    job.updatedAt = Date()
                    _ = try await catalogStore.updateDownloadJob(job, advanceRevision: false)
                    throw DownloadManagerError.checksumMismatch(actual: digest)
                }
                job.verificationState = .verified
                job.updatedAt = Date()
                appendEvent(
                    .verificationPassed,
                    verificationMessage(for: artifact),
                    to: &job,
                    at: job.updatedAt
                )
                _ = try await catalogStore.updateDownloadJob(job, advanceRevision: false)
                try await finishVerified(job: &job, artifact: artifact, at: destination)
                return
            } catch is CancellationError {
                throw CancellationError()
            } catch DownloadTransportError.cancelled {
                throw DownloadTransportError.cancelled
            } catch {
                lastError = error
                job.retryCount += 1
                job.updatedAt = Date()
                appendEvent(
                    .mirrorFailed,
                    "\(source.displayName) failed; no unverified bytes entered the catalog.",
                    to: &job,
                    at: job.updatedAt
                )
                _ = try await catalogStore.updateDownloadJob(job, advanceRevision: false)
                if let transportError = error as? DownloadTransportError,
                   !transportError.permitsMirrorRetry { throw error }
            }
            current = try await catalogStore.downloadJob(id: job.id) ?? job
            job = current
        }
        throw lastError ?? ServiceError.importFailed("Every configured download source failed.")
    }

    private func finishVerified(
        job: inout DownloadJob,
        artifact: DownloadProviderArtifact,
        at stagingURL: URL
    ) async throws {
        if job.automaticallyImport {
            job.state = .importing
            job.updatedAt = Date()
            _ = try await catalogStore.updateDownloadJob(job, advanceRevision: false)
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
        _ = try await catalogStore.updateDownloadJob(job, advanceRevision: true)
    }

    private func recordProgress(jobID: UUID, receivedByteCount: Int64) async {
        guard var job = try? await catalogStore.downloadJob(id: jobID),
              job.state == .downloading,
              receivedByteCount >= job.receivedByteCount,
              receivedByteCount <= job.expectedByteCount else { return }
        job.receivedByteCount = receivedByteCount
        job.updatedAt = Date()
        _ = try? await catalogStore.updateDownloadJob(job, advanceRevision: false)
    }

    private func fail(jobID: UUID, error: Error) async {
        guard var job = try? await catalogStore.downloadJob(id: jobID),
              job.state != .paused, job.state != .cancelled else { return }
        let now = Date()
        job.state = .failed
        job.completedAt = now
        job.updatedAt = now
        job.failureCode = failureCode(for: error)
        job.failureMessage = String(error.localizedDescription.prefix(2_048))
        appendEvent(.failed, job.failureMessage ?? "Download failed.", to: &job, at: now)
        _ = try? await catalogStore.updateDownloadJob(job, advanceRevision: true)
    }

    private func transition(
        _ job: inout DownloadJob,
        to state: DownloadJobState,
        event: DownloadJobEventKind,
        message: String,
        advanceRevision: Bool
    ) async throws {
        let now = Date()
        job.state = state
        job.updatedAt = now
        appendEvent(event, message, to: &job, at: now)
        _ = try await catalogStore.updateDownloadJob(job, advanceRevision: advanceRevision)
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

    private func reconcilePartialFile(
        for job: inout DownloadJob,
        artifact: DownloadProviderArtifact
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
        if job.receivedByteCount > 0,
           (!artifact.supportsRangeRequests || job.etag.map(DownloadTransferRequest.isStrongETag) != true) {
            try resetPartial(for: &job, message: "No strong resume validator was available; restarted from byte zero.")
        }
    }

    private func sanitizeReusablePartial(for job: inout DownloadJob) throws {
        guard job.receivedByteCount > 0,
              job.etag.map(DownloadTransferRequest.isStrongETag) == true,
              safeRegularFileSize(at: stagingURL(for: job)) == job.receivedByteCount else {
            try resetPartial(for: &job, message: "Unsafe or unverifiable partial bytes were discarded before retry.")
            return
        }
    }

    private func resetPartial(for job: inout DownloadJob, message: String) throws {
        try removeJobOwnedFileIfPresent(at: stagingURL(for: job))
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

    private func safeRegularFileSize(at url: URL) -> Int64? {
        guard url.path.hasPrefix(downloadsDirectory.path + "/") else { return nil }
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == geteuid(),
              metadata.st_nlink == 1 else { return nil }
        return Int64(metadata.st_size)
    }

    private func removeJobOwnedFileIfPresent(at url: URL) throws {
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
        try FileManager.default.removeItem(at: url)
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
