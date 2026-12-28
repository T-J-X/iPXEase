import Foundation
import PXECore
import SQLite3

enum DownloadPartialFileState: Equatable, Sendable {
    case missing
    case regular(byteCount: Int64)
    case unsafe
}

struct DownloadPartialFileObservation: Equatable, Sendable {
    var stagingRelativePath: String
    var state: DownloadPartialFileState

    var regularFileByteCount: Int64? {
        guard case .regular(let byteCount) = state else { return nil }
        return byteCount
    }
}

struct DownloadJobControlCommit: Sendable {
    var listing: DownloadListing
    var previousJob: DownloadJob
    var shouldRemoveStagingFile: Bool
    var requiresHistoryRemovalFinalization: Bool
}

extension CatalogStore {
    public func downloadListing() throws -> DownloadListing {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return DownloadListing() }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            return try readDownloadListing(from: database)
        }
    }

    public func downloadJob(id: UUID) throws -> DownloadJob? {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return nil }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            return try readDownloadJob(id: id, from: database)
        }
    }

    public func installedDownloadProvider(
        providerID: String,
        version: SemanticVersion,
        manifestSHA256: String
    ) throws -> DownloadProviderManifest? {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return nil }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            let sql = """
                SELECT manifest_json FROM download_provider
                WHERE provider_id = ? AND version = ? AND manifest_sha256 = ?
                """
            var manifest: DownloadProviderManifest?
            try withStatement(
                sql,
                database: database,
                context: "read an immutable download provider",
                operation: .read
            ) { statement in
                guard bind(providerID, at: 1, to: statement) == SQLITE_OK,
                      bind(version.description, at: 2, to: statement) == SQLITE_OK,
                      bind(manifestSHA256, at: 3, to: statement) == SQLITE_OK else {
                    throw currentSQLiteError(database, context: "bind an immutable download provider", operation: .read)
                }
                switch sqlite3_step(statement) {
                case SQLITE_DONE:
                    return
                case SQLITE_ROW:
                    guard let canonical = data(at: 0, from: statement),
                          canonical.count <= DownloadProviderArchive.maximumCanonicalManifestBytes,
                          DownloadProviderVerifier.sha256(canonical) == manifestSHA256 else {
                        throw ServiceError.catalogCorrupt("An immutable download-provider manifest is invalid.")
                    }
                    let decoded = try DownloadProviderCanonicalizer.decode(canonical)
                    guard try DownloadProviderCanonicalizer.encode(decoded) == canonical,
                          decoded.providerID == providerID,
                          decoded.version == version else {
                        throw ServiceError.catalogCorrupt("An immutable download-provider row disagrees with its manifest.")
                    }
                    manifest = decoded
                    guard sqlite3_step(statement) == SQLITE_DONE else {
                        throw ServiceError.catalogCorrupt("An immutable download-provider identity is duplicated.")
                    }
                default:
                    throw currentSQLiteError(database, context: "read an immutable download provider", operation: .read)
                }
            }
            return manifest
        }
    }

    @discardableResult
    public func installDownloadProvider(
        _ provider: VerifiedDownloadProvider,
        activate: Bool,
        expectedRevision: UInt64,
        installedAt: Date = Date()
    ) throws -> DownloadListing {
        guard expectedRevision <= UInt64(Int64.max),
              installedAt.timeIntervalSince1970.isFinite,
              DownloadProviderVerifier.sha256(provider.canonicalManifest) == provider.manifestSHA256,
              try DownloadProviderCanonicalizer.decode(provider.canonicalManifest) == provider.manifest,
              try DownloadProviderCanonicalizer.encode(provider.manifest) == provider.canonicalManifest else {
            throw ServiceError.invalidConfiguration("Only an exact verified download provider can be installed.")
        }
        if provider.manifest.trustTier == .userTrusted {
            guard provider.signatureAlgorithm == .none,
                  provider.keyID == DownloadProviderVerifier.explicitLocalUserTrustKeyID else {
                throw ServiceError.invalidConfiguration(
                    "A user-trusted provider must use the bounded explicit-local-trust acceptance path."
                )
            }
            do { try provider.manifest.validateExplicitLocalUserTrustedSource() }
            catch { throw ServiceError.invalidConfiguration(error.localizedDescription) }
        }
        try prepareForRelationalMutation()
        return try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }

            let existingDigest = try downloadProviderDigest(
                providerID: provider.manifest.providerID,
                version: provider.manifest.version,
                in: database
            )
            if let existingDigest {
                guard existingDigest == provider.manifestSHA256 else {
                    throw ServiceError.invalidConfiguration(
                        "Download-provider versions are immutable; this version already has different canonical bytes."
                    )
                }
                let activeVersion = try activeDownloadProviderVersion(
                    providerID: provider.manifest.providerID,
                    in: database
                )
                if !activate || activeVersion == provider.manifest.version {
                    let listing = try readDownloadListing(from: database)
                    try execute("COMMIT", on: database, operation: .write)
                    committed = true
                    return listing
                }
            }
            try requireDownloadRevision(expectedRevision, in: database)
            var changed = false
            if existingDigest == nil {
                try insertDownloadProvider(provider, installedAt: installedAt, into: database)
                changed = true
            }
            if activate {
                changed = try activateDownloadProvider(
                    providerID: provider.manifest.providerID,
                    version: provider.manifest.version,
                    activatedAt: installedAt,
                    in: database
                ) || changed
            }
            if changed { try advanceDownloadRevision(in: database) }
            let listing = try readDownloadListing(from: database)
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return listing
        }
    }

    @discardableResult
    public func removeUserTrustedDownloadProvider(
        providerID: String,
        expectedRevision: UInt64
    ) throws -> DownloadListing {
        guard providerID.hasPrefix(UserTrustedDownloadSourceInstallRequest.providerIDPrefix),
              expectedRevision <= UInt64(Int64.max) else {
            throw ServiceError.invalidConfiguration("The user download source removal request is invalid.")
        }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            let metadataSQL = """
                SELECT trust_tier, lifecycle_state FROM download_provider
                WHERE provider_id = ?
                """
            var lifecycleState: String?
            try withStatement(
                metadataSQL,
                database: database,
                context: "inspect a user download source",
                operation: .read
            ) { statement in
                guard bind(providerID, at: 1, to: statement) == SQLITE_OK else {
                    throw currentSQLiteError(database, context: "bind a user download source", operation: .read)
                }
                guard sqlite3_step(statement) == SQLITE_ROW,
                      text(at: 0, from: statement) == DownloadProviderTrustTier.userTrusted.rawValue,
                      let state = text(at: 1, from: statement),
                      (state == "active" || state == "installed"),
                      sqlite3_step(statement) == SQLITE_DONE else {
                    throw ServiceError.invalidConfiguration(
                        "The selected user-trusted download source does not exist."
                    )
                }
                lifecycleState = state
            }

            if lifecycleState == "installed" {
                let listing = try readDownloadListing(from: database)
                try execute("COMMIT", on: database, operation: .write)
                committed = true
                return listing
            }
            try requireDownloadRevision(expectedRevision, in: database)

            let referenceSQL = "SELECT count(*) FROM download_job WHERE provider_id = ?"
            try withStatement(
                referenceSQL,
                database: database,
                context: "inspect user download source history",
                operation: .read
            ) { statement in
                guard bind(providerID, at: 1, to: statement) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_ROW,
                      sqlite3_column_int64(statement, 0) == 0,
                      sqlite3_step(statement) == SQLITE_DONE else {
                    throw ServiceError.invalidConfiguration(
                        "Remove this source's download jobs and history before removing the source."
                    )
                }
            }

            try withStatement(
                "UPDATE download_provider SET lifecycle_state = 'installed', activated_at = NULL WHERE provider_id = ? AND trust_tier = 'userTrusted' AND lifecycle_state = 'active'",
                database: database,
                context: "remove a user download source",
                operation: .write
            ) { statement in
                guard bind(providerID, at: 1, to: statement) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_DONE,
                      sqlite3_changes(database) == 1 else {
                    throw currentSQLiteError(database, context: "remove a user download source", operation: .write)
                }
            }
            try pruneInactiveUserTrustedProviders(retaining: providerID, in: database)
            try advanceDownloadRevision(in: database)
            let listing = try readDownloadListing(from: database)
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return listing
        }
    }

    private func pruneInactiveUserTrustedProviders(
        retaining providerID: String,
        in database: OpaquePointer
    ) throws {
        // Retain the just-removed row plus the 63 most recent inactive rows so
        // an immediate helper-restart replay can prove that removal already
        // committed without permitting unbounded tombstone growth.
        let sql = """
            DELETE FROM download_provider
            WHERE (provider_id, version) IN (
                SELECT provider.provider_id, provider.version
                FROM download_provider AS provider
                WHERE provider.trust_tier = 'userTrusted'
                  AND provider.lifecycle_state = 'installed'
                  AND provider.provider_id != ?
                  AND NOT EXISTS (
                      SELECT 1 FROM download_job AS job
                      WHERE job.provider_id = provider.provider_id
                        AND job.provider_version = provider.version
                  )
                ORDER BY provider.installed_at DESC, provider.provider_id DESC, provider.version DESC
                LIMIT -1 OFFSET 63
            )
            """
        try withStatement(
            sql,
            database: database,
            context: "bound inactive user download sources",
            operation: .write
        ) { statement in
            guard bind(providerID, at: 1, to: statement) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(
                    database,
                    context: "bound inactive user download sources",
                    operation: .write
                )
            }
        }
    }

    @discardableResult
    public func insertDownloadJob(
        _ job: DownloadJob,
        expectedRevision: UInt64
    ) throws -> DownloadListing {
        try job.validate()
        guard job.state == .queued, job.events.count == 1,
              job.events.first?.kind == .queued else {
            throw ServiceError.invalidConfiguration("A new download job must begin in the queued state.")
        }
        try prepareForRelationalMutation()
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            try requireDownloadRevision(expectedRevision, in: database)
            guard try readDownloadJob(id: job.id, from: database) == nil else {
                throw ServiceError.invalidConfiguration("The download job already exists.")
            }
            try requireDownloadProvider(
                providerID: job.providerID,
                version: job.providerVersion,
                manifestSHA256: job.providerManifestSHA256,
                in: database
            )
            try writeDownloadJob(job, insert: true, into: database)
            try advanceDownloadRevision(in: database)
            let listing = try readDownloadListing(from: database)
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return listing
        }
    }

    /// Internal job progress is serialized by DownloadManager. Progress-only
    /// writes can preserve the user-control revision so a pause request does not
    /// race every buffered network chunk.
    @discardableResult
    public func updateDownloadJob(
        _ job: DownloadJob,
        advanceRevision: Bool
    ) throws -> DownloadListing {
        guard let listing = try updateDownloadJob(
            job,
            advanceRevision: advanceRevision,
            replacing: nil,
            allowReceivedByteCountRegression: false,
            returnListing: true
        ) else {
            throw ServiceError.catalogCorrupt("A download mutation did not return its authoritative listing.")
        }
        return listing
    }

    /// Internal transfer-state persistence does not need to reconstruct every
    /// provider, job, and event merely to discard the resulting listing.
    public func updateDownloadJobWithoutListing(
        _ job: DownloadJob,
        advanceRevision: Bool
    ) throws {
        _ = try updateDownloadJob(
            job,
            advanceRevision: advanceRevision,
            replacing: nil,
            allowReceivedByteCountRegression: false,
            returnListing: false
        )
    }

    /// Applies a full-row transfer mutation only while the durable state and
    /// latest event still match the snapshot it replaces.
    /// Progress-only writes do not append events, so their latest byte count is
    /// merged rather than overwritten by an otherwise-current transition.
    @discardableResult
    func updateDownloadJob(
        _ job: DownloadJob,
        replacing expectedJob: DownloadJob,
        advanceRevision: Bool,
        allowReceivedByteCountRegression: Bool = false
    ) throws -> DownloadListing {
        guard let listing = try updateDownloadJob(
            job,
            advanceRevision: advanceRevision,
            replacing: expectedJob,
            allowReceivedByteCountRegression: allowReceivedByteCountRegression,
            returnListing: true
        ) else {
            throw ServiceError.catalogCorrupt("A guarded download mutation did not return its authoritative listing.")
        }
        return listing
    }

    func updateDownloadJobWithoutListing(
        _ job: DownloadJob,
        replacing expectedJob: DownloadJob,
        advanceRevision: Bool,
        allowReceivedByteCountRegression: Bool = false
    ) throws {
        _ = try updateDownloadJob(
            job,
            advanceRevision: advanceRevision,
            replacing: expectedJob,
            allowReceivedByteCountRegression: allowReceivedByteCountRegression,
            returnListing: false
        )
    }

    /// Commits only monotonic progress for the exact latest durable attempt
    /// event. A pause, cancel, retry, mirror change, or resumed generation adds
    /// a new event, so an already queued callback becomes a no-op atomically in
    /// SQLite instead of rewriting a stale full job row.
    func recordDownloadProgress(
        jobID: UUID,
        attemptEventID: UUID,
        receivedByteCount: Int64,
        observedAt: Date,
        strongETag: String? = nil
    ) throws -> Bool {
        guard receivedByteCount >= 0, observedAt.timeIntervalSince1970.isFinite,
              strongETag.map(DownloadTransferRequest.isStrongETag) ?? true else {
            throw ServiceError.invalidConfiguration("Download progress metadata is invalid.")
        }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            let sql = """
                UPDATE download_job
                SET received_byte_count = ?1, updated_at = MAX(updated_at, ?2), etag = COALESCE(?5, etag)
                WHERE id = ?3
                  AND state = 'downloading'
                  AND received_byte_count < ?1
                  AND ?1 <= expected_byte_count
                  AND (?5 IS NULL OR (?1 < expected_byte_count AND (etag IS NULL OR etag = ?5)))
                  AND (
                      SELECT id FROM download_job_event
                      WHERE job_id = download_job.id
                      ORDER BY length(sequence) DESC, sequence DESC
                      LIMIT 1
                  ) = ?4
                """
            return try withStatement(
                sql,
                database: database,
                context: "record guarded download progress",
                operation: .write
            ) { statement in
                guard sqlite3_bind_int64(statement, 1, receivedByteCount) == SQLITE_OK,
                      bind(observedAt, at: 2, to: statement) == SQLITE_OK,
                      bind(jobID.uuidString, at: 3, to: statement) == SQLITE_OK,
                      bind(attemptEventID.uuidString, at: 4, to: statement) == SQLITE_OK,
                      bind(strongETag, at: 5, to: statement) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_DONE else {
                    throw currentSQLiteError(
                        database,
                        context: "record guarded download progress",
                        operation: .write
                    )
                }
                let changeCount = sqlite3_changes(database)
                guard changeCount == 0 || changeCount == 1 else {
                    throw ServiceError.catalogCorrupt("A download progress update matched duplicate jobs.")
                }
                return changeCount == 1
            }
        }
    }

    /// Applies a user control to the latest durable job inside the same
    /// revision-checked transaction. The caller's filesystem observation is
    /// used only after its immutable staging path is matched to that latest row.
    func commitDownloadJobControl(
        _ request: DownloadJobControlRequest,
        partial observation: DownloadPartialFileObservation,
        proposedAt: Date,
        checkpoint: DownloadResumeCheckpoint? = nil
    ) throws -> DownloadJobControlCommit {
        do { try request.validate() }
        catch { throw ServiceError.invalidConfiguration(error.localizedDescription) }
        guard proposedAt.timeIntervalSince1970.isFinite else {
            throw ServiceError.invalidConfiguration("Download control metadata is invalid.")
        }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            try requireDownloadRevision(request.expectedRevision, in: database)
            guard var job = try readDownloadJob(id: request.jobID, from: database) else {
                throw ServiceError.invalidConfiguration("The download job no longer exists.")
            }
            guard observation.stagingRelativePath == job.stagingRelativePath else {
                throw ServiceError.invalidConfiguration("Immutable download-job staging identity changed.")
            }
            let previousJob = job
            if request.action == .pause || (request.action == .cancel && request.keepReusablePartial),
               let checkpoint, job.state == .downloading, job.events.last?.id == checkpoint.eventID,
               checkpoint.byteCount > 0, checkpoint.byteCount >= job.receivedByteCount,
               checkpoint.byteCount < job.expectedByteCount, observation.regularFileByteCount == checkpoint.byteCount,
               DownloadTransferRequest.isStrongETag(checkpoint.strongETag),
               job.etag.map({ $0.utf8.elementsEqual(checkpoint.strongETag.utf8) }) ?? true {
                job.receivedByteCount = checkpoint.byteCount
                job.etag = checkpoint.strongETag
            }
            let now = max(proposedAt, job.updatedAt)
            var shouldRemoveStagingFile = false
            var removeHistory = false

            switch request.action {
            case .pause:
                guard job.state == .queued || job.state == .preflighting || job.state == .downloading else {
                    throw ServiceError.invalidConfiguration("Only queued or transferring download work can be paused.")
                }
                job.state = .paused
                job.completedAt = nil
                job.updatedAt = now
                try appendDownloadJobEvent(.paused, "Download paused.", at: now, to: &job)
            case .resume:
                guard job.state == .paused || job.state == .interrupted else {
                    throw ServiceError.invalidConfiguration("Only paused or interrupted work can resume.")
                }
                if !downloadPartialIsReusable(job: job, observation: observation) {
                    discardDownloadPartialMetadata(from: &job)
                    shouldRemoveStagingFile = true
                    try appendDownloadJobEvent(
                        .restarted,
                        "Unsafe or unverifiable partial bytes were discarded before retry.",
                        at: now,
                        to: &job
                    )
                }
                job.state = .queued
                // An interrupted import may have verified an earlier file.
                // A queued transfer has to establish its own digest.
                job.verificationState = .pending
                job.actualSHA256 = nil
                job.completedAt = nil
                job.failureCode = nil
                job.failureMessage = nil
                job.updatedAt = now
                try appendDownloadJobEvent(
                    .queued,
                    "Download queued to resume after source revalidation.",
                    at: now,
                    to: &job
                )
            case .cancel:
                guard job.state == .queued || job.state == .preflighting || job.state == .downloading ||
                        job.state == .paused || job.state == .interrupted else {
                    throw ServiceError.invalidConfiguration(
                        "Only queued, transferring, paused, or interrupted download work can be cancelled."
                    )
                }
                let mayKeep = request.keepReusablePartial &&
                    downloadPartialIsReusable(job: job, observation: observation)
                if !mayKeep {
                    discardDownloadPartialMetadata(from: &job)
                    job.verificationState = .pending
                    job.actualSHA256 = nil
                    shouldRemoveStagingFile = true
                }
                job.state = .cancelled
                job.completedAt = now
                job.failureCode = nil
                job.failureMessage = nil
                job.updatedAt = now
                try appendDownloadJobEvent(
                    .cancelled,
                    mayKeep
                        ? "Download cancelled; reusable validated partial retained."
                        : "Download cancelled; job-owned partial cleanup requested.",
                    at: now,
                    to: &job
                )
            case .retry:
                guard job.state == .failed || job.state == .cancelled else {
                    throw ServiceError.invalidConfiguration("Only failed or cancelled download work can be retried.")
                }
                guard job.retryCount < 16 else {
                    throw ServiceError.invalidConfiguration("This download reached its bounded retry limit.")
                }
                if !downloadPartialIsReusable(job: job, observation: observation) {
                    discardDownloadPartialMetadata(from: &job)
                    shouldRemoveStagingFile = true
                    try appendDownloadJobEvent(
                        .restarted,
                        "Unsafe or unverifiable partial bytes were discarded before retry.",
                        at: now,
                        to: &job
                    )
                }
                job.state = .queued
                job.verificationState = .pending
                job.actualSHA256 = nil
                job.completedAt = nil
                job.failureCode = nil
                job.failureMessage = nil
                job.updatedAt = now
                try appendDownloadJobEvent(.queued, "Download retry queued.", at: now, to: &job)
            case .removeHistory:
                guard job.state.isTerminal else {
                    throw ServiceError.invalidConfiguration("Only terminal download history can be removed.")
                }
                shouldRemoveStagingFile = true
                removeHistory = true
            }

            if !removeHistory {
                try job.validate()
                try writeDownloadJob(job, insert: false, into: database)
                try advanceDownloadRevision(in: database)
            }
            let listing = try readDownloadListing(from: database)
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return DownloadJobControlCommit(
                listing: listing,
                previousJob: previousJob,
                shouldRemoveStagingFile: shouldRemoveStagingFile,
                requiresHistoryRemovalFinalization: removeHistory
            )
        }
    }

    private func updateDownloadJob(
        _ job: DownloadJob,
        advanceRevision: Bool,
        replacing expectedJob: DownloadJob?,
        allowReceivedByteCountRegression: Bool,
        returnListing: Bool
    ) throws -> DownloadListing? {
        try job.validate()
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            guard let stored = try readDownloadJob(id: job.id, from: database) else {
                throw ServiceError.invalidConfiguration("The download job does not exist.")
            }
            guard stored.providerID == job.providerID,
                  stored.providerVersion == job.providerVersion,
                  stored.providerManifestSHA256 == job.providerManifestSHA256,
                  stored.artifactID == job.artifactID,
                  stored.filename.utf8.elementsEqual(job.filename.utf8),
                  stored.expectedByteCount == job.expectedByteCount,
                  stored.expectedSHA256 == job.expectedSHA256,
                  stored.stagingRelativePath == job.stagingRelativePath else {
                throw ServiceError.invalidConfiguration("Immutable download-job identity changed.")
            }
            var committedJob = job
            if let expectedJob {
                guard expectedJob.id == job.id,
                      stored.state == expectedJob.state,
                      let expectedEventID = expectedJob.events.last?.id,
                      stored.events.last?.id == expectedEventID,
                      job.events.contains(where: { $0.id == expectedEventID }) else {
                    throw ServiceError.invalidConfiguration(
                        "Download state changed while applying the requested transition. Refresh and try again."
                    )
                }
                if !allowReceivedByteCountRegression,
                   stored.receivedByteCount > committedJob.receivedByteCount {
                    committedJob.receivedByteCount = stored.receivedByteCount
                }
                committedJob.updatedAt = max(committedJob.updatedAt, stored.updatedAt)
                try committedJob.validate()
            }
            try writeDownloadJob(committedJob, insert: false, into: database)
            if advanceRevision { try advanceDownloadRevision(in: database) }
            let listing = returnListing ? try readDownloadListing(from: database) : nil
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return listing
        }
    }

    @discardableResult
    public func removeDownloadJob(id: UUID, expectedRevision: UInt64) throws -> DownloadListing {
        try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            try requireDownloadRevision(expectedRevision, in: database)
            guard let job = try readDownloadJob(id: id, from: database), job.state.isTerminal else {
                throw ServiceError.invalidConfiguration("Only terminal download history can be removed.")
            }
            try deleteDownloadJob(id: id, from: database)
            try advanceDownloadRevision(in: database)
            let listing = try readDownloadListing(from: database)
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return listing
        }
    }

    private func readDownloadListing(from database: OpaquePointer) throws -> DownloadListing {
        let revision = try downloadRevision(in: database)
        let providerRecords = try readActiveDownloadProviders(from: database)
        var providers: [DownloadProviderManifest] = []
        var digests: [String: String] = [:]
        for record in providerRecords {
            guard digests.updateValue(record.manifestSHA256, forKey: record.manifest.providerID) == nil else {
                throw ServiceError.catalogCorrupt("An active download provider identity is duplicated.")
            }
            providers.append(record.manifest)
        }
        let jobs = try readDownloadJobs(from: database, limit: DownloadListing.maximumJobs)
        let listing = DownloadListing(
            revision: revision,
            providers: providers,
            providerManifestSHA256: digests,
            jobs: jobs
        )
        do { try listing.validate() }
        catch { throw ServiceError.catalogCorrupt("Stored download state is invalid: \(error.localizedDescription)") }
        return listing
    }

    private func readActiveDownloadProviders(
        from database: OpaquePointer
    ) throws -> [(manifest: DownloadProviderManifest, manifestSHA256: String)] {
        let sql = """
            SELECT provider_id, version, manifest_sha256, publisher, provenance,
                   trust_tier, manifest_json
            FROM download_provider
            WHERE lifecycle_state = 'active'
            ORDER BY provider_id
            LIMIT \(DownloadListing.maximumProviders + 1)
            """
        var result: [(manifest: DownloadProviderManifest, manifestSHA256: String)] = []
        try withStatement(sql, database: database, context: "read active download providers", operation: .read) { statement in
            while true {
                switch sqlite3_step(statement) {
                case SQLITE_ROW:
                    guard result.count < DownloadListing.maximumProviders,
                          let providerID = text(at: 0, from: statement),
                          let versionText = text(at: 1, from: statement),
                          let version = SemanticVersion(versionText),
                          let manifestSHA256 = text(at: 2, from: statement),
                          let publisher = text(at: 3, from: statement),
                          let provenance = text(at: 4, from: statement),
                          let trustText = text(at: 5, from: statement),
                          let trustTier = DownloadProviderTrustTier(rawValue: trustText),
                          let manifestData = data(at: 6, from: statement),
                          DownloadProviderVerifier.sha256(manifestData) == manifestSHA256 else {
                        throw ServiceError.catalogCorrupt("An active download-provider record is invalid.")
                    }
                    let manifest: DownloadProviderManifest
                    do { manifest = try DownloadProviderCanonicalizer.decode(manifestData) }
                    catch { throw ServiceError.catalogCorrupt("An active download-provider manifest cannot be decoded.") }
                    guard try DownloadProviderCanonicalizer.encode(manifest) == manifestData,
                          manifest.providerID == providerID,
                          manifest.version == version,
                          manifest.publisher == publisher,
                          manifest.provenance.absoluteString == provenance,
                          manifest.trustTier == trustTier else {
                        throw ServiceError.catalogCorrupt("An active download-provider row disagrees with its manifest.")
                    }
                    result.append((manifest, manifestSHA256))
                case SQLITE_DONE: return
                default:
                    throw currentSQLiteError(database, context: "read active download providers", operation: .read)
                }
            }
        }
        return result
    }

    private func readDownloadJobs(from database: OpaquePointer, limit: Int) throws -> [DownloadJob] {
        let sql = """
            SELECT id FROM download_job
            ORDER BY updated_at DESC, id
            LIMIT \(limit + 1)
            """
        var result: [DownloadJob] = []
        try withStatement(sql, database: database, context: "list download jobs", operation: .read) { statement in
            while true {
                switch sqlite3_step(statement) {
                case SQLITE_ROW:
                    guard result.count < limit,
                          let idText = text(at: 0, from: statement),
                          let id = UUID(uuidString: idText),
                          let job = try readDownloadJob(id: id, from: database) else {
                        throw ServiceError.catalogCorrupt("The download-job history exceeds its bound or has an invalid identity.")
                    }
                    result.append(job)
                case SQLITE_DONE: return
                default: throw currentSQLiteError(database, context: "list download jobs", operation: .read)
                }
            }
        }
        return result
    }

    // These columns become cleanup targets. Reading as C strings can
    // truncate an embedded NUL or repair malformed bytes before validation.
    static func downloadPathText(at index: Int32, from statement: OpaquePointer) throws -> String? {
        let type = sqlite3_column_type(statement, index)
        guard type != SQLITE_NULL else { return nil }
        let count = Int(sqlite3_column_bytes(statement, index))
        guard type == SQLITE_TEXT, (1...1_024).contains(count),
              let bytes = sqlite3_column_text(statement, index),
              let value = String(validating: UnsafeBufferPointer(start: bytes, count: count), as: UTF8.self),
              !value.utf8.contains(0) else {
            throw ServiceError.catalogCorrupt("A stored download path is invalid.")
        }
        return value
    }

    private func readDownloadJob(id: UUID, from database: OpaquePointer) throws -> DownloadJob? {
        let sql = """
            SELECT provider_id, provider_version, provider_manifest_sha256, artifact_id,
                   artifact_display_name, filename, destination_mode, automatically_import,
                   state, verification_state, expected_byte_count, received_byte_count,
                   expected_sha256, actual_sha256, source_id, source_url, resolved_url,
                   etag, last_modified, retry_count, staging_relative_path,
                   completed_relative_path, canonical_image_id, created_at, updated_at,
                   completed_at, failure_code, failure_message
            FROM download_job WHERE id = ?
            """
        var job: DownloadJob?
        try withStatement(sql, database: database, context: "read a download job", operation: .read) { statement in
            guard sqlite3_bind_text(statement, 1, id.uuidString, -1, sqliteTransient) == SQLITE_OK else {
                throw currentSQLiteError(database, context: "bind a download job", operation: .read)
            }
            switch sqlite3_step(statement) {
            case SQLITE_DONE: return
            case SQLITE_ROW:
                guard let providerID = text(at: 0, from: statement),
                      let providerVersionText = text(at: 1, from: statement),
                      let providerVersion = SemanticVersion(providerVersionText),
                      let providerDigest = text(at: 2, from: statement),
                      let artifactID = text(at: 3, from: statement),
                      let artifactName = text(at: 4, from: statement),
                      let filename = try Self.downloadPathText(at: 5, from: statement),
                      let destinationText = text(at: 6, from: statement),
                      let destination = DownloadDestinationMode(rawValue: destinationText),
                      let stateText = text(at: 8, from: statement),
                      let state = DownloadJobState(rawValue: stateText),
                      let verificationText = text(at: 9, from: statement),
                      let verification = DownloadVerificationState(rawValue: verificationText),
                      let expectedSHA256 = text(at: 12, from: statement),
                      let stagingPath = try Self.downloadPathText(at: 20, from: statement) else {
                    throw ServiceError.catalogCorrupt("A download-job row is invalid.")
                }
                let sourceURL = try decodedHTTPSURL(text(at: 15, from: statement), field: "download source")
                let resolvedURL = try decodedHTTPSURL(text(at: 16, from: statement), field: "download redirect")
                let imageID: UUID?
                if let imageText = text(at: 22, from: statement) {
                    guard let decoded = UUID(uuidString: imageText) else {
                        throw ServiceError.catalogCorrupt("A download job has an invalid image reference.")
                    }
                    imageID = decoded
                } else { imageID = nil }
                let events = try readDownloadJobEvents(jobID: id, from: database)
                let decoded = DownloadJob(
                    id: id,
                    providerID: providerID,
                    providerVersion: providerVersion,
                    providerManifestSHA256: providerDigest,
                    artifactID: artifactID,
                    artifactDisplayName: artifactName,
                    filename: filename,
                    destinationMode: destination,
                    automaticallyImport: sqlite3_column_int(statement, 7) == 1,
                    state: state,
                    verificationState: verification,
                    expectedByteCount: sqlite3_column_int64(statement, 10),
                    receivedByteCount: sqlite3_column_int64(statement, 11),
                    expectedSHA256: expectedSHA256,
                    actualSHA256: text(at: 13, from: statement),
                    sourceID: text(at: 14, from: statement),
                    sourceURL: sourceURL,
                    resolvedURL: resolvedURL,
                    etag: text(at: 17, from: statement),
                    lastModified: text(at: 18, from: statement),
                    retryCount: Int(sqlite3_column_int64(statement, 19)),
                    stagingRelativePath: stagingPath,
                    completedRelativePath: try Self.downloadPathText(at: 21, from: statement),
                    imageID: imageID,
                    createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 23)),
                    updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 24)),
                    completedAt: date(at: 25, from: statement),
                    failureCode: text(at: 26, from: statement),
                    failureMessage: text(at: 27, from: statement),
                    events: events
                )
                do { try decoded.validate() }
                catch { throw ServiceError.catalogCorrupt("A stored download job is invalid: \(error.localizedDescription)") }
                job = decoded
                guard sqlite3_step(statement) == SQLITE_DONE else {
                    throw ServiceError.catalogCorrupt("A download job identity is duplicated.")
                }
            default: throw currentSQLiteError(database, context: "read a download job", operation: .read)
            }
        }
        return job
    }

    private func readDownloadJobEvents(jobID: UUID, from database: OpaquePointer) throws -> [DownloadJobEvent] {
        let sql = """
            SELECT id, sequence, timestamp, kind, message
            FROM download_job_event WHERE job_id = ?
            ORDER BY length(sequence), sequence
            LIMIT \(DownloadJob.maximumEvents + 1)
            """
        var events: [DownloadJobEvent] = []
        try withStatement(sql, database: database, context: "read download history", operation: .read) { statement in
            guard sqlite3_bind_text(statement, 1, jobID.uuidString, -1, sqliteTransient) == SQLITE_OK else {
                throw currentSQLiteError(database, context: "bind download history", operation: .read)
            }
            while true {
                switch sqlite3_step(statement) {
                case SQLITE_ROW:
                    guard events.count < DownloadJob.maximumEvents,
                          let idText = text(at: 0, from: statement), let id = UUID(uuidString: idText),
                          let sequenceText = text(at: 1, from: statement), let sequence = UInt64(sequenceText),
                          let kindText = text(at: 3, from: statement), let kind = DownloadJobEventKind(rawValue: kindText),
                          let message = text(at: 4, from: statement) else {
                        throw ServiceError.catalogCorrupt("A download history event is invalid or exceeds its bound.")
                    }
                    events.append(.init(
                        id: id,
                        sequence: sequence,
                        timestamp: Date(timeIntervalSince1970: sqlite3_column_double(statement, 2)),
                        kind: kind,
                        message: message
                    ))
                case SQLITE_DONE: return
                default: throw currentSQLiteError(database, context: "read download history", operation: .read)
                }
            }
        }
        return events
    }

    private func insertDownloadProvider(
        _ provider: VerifiedDownloadProvider,
        installedAt: Date,
        into database: OpaquePointer
    ) throws {
        let sql = """
            INSERT INTO download_provider(
                provider_id, version, manifest_sha256, publisher, provenance, trust_tier,
                signature_algorithm, key_id, lifecycle_state, manifest_json,
                artifact_count, installed_at, activated_at
            ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, 'installed', ?, ?, ?, NULL)
            """
        try withStatement(sql, database: database, context: "install a download provider", operation: .write) { statement in
            guard bind(provider.manifest.providerID, at: 1, to: statement) == SQLITE_OK,
                  bind(provider.manifest.version.description, at: 2, to: statement) == SQLITE_OK,
                  bind(provider.manifestSHA256, at: 3, to: statement) == SQLITE_OK,
                  bind(provider.manifest.publisher, at: 4, to: statement) == SQLITE_OK,
                  bind(provider.manifest.provenance.absoluteString, at: 5, to: statement) == SQLITE_OK,
                  bind(provider.manifest.trustTier.rawValue, at: 6, to: statement) == SQLITE_OK,
                  bind(provider.signatureAlgorithm.rawValue, at: 7, to: statement) == SQLITE_OK,
                  bind(provider.keyID, at: 8, to: statement) == SQLITE_OK,
                  bind(provider.canonicalManifest, at: 9, to: statement) == SQLITE_OK,
                  sqlite3_bind_int64(statement, 10, Int64(provider.manifest.artifacts.count)) == SQLITE_OK,
                  bind(installedAt, at: 11, to: statement) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "install a download provider", operation: .write)
            }
        }
    }

    private func activateDownloadProvider(
        providerID: String,
        version: SemanticVersion,
        activatedAt: Date,
        in database: OpaquePointer
    ) throws -> Bool {
        let current = try activeDownloadProviderVersion(providerID: providerID, in: database)
        if current == version { return false }
        guard try downloadProviderDigest(providerID: providerID, version: version, in: database) != nil else {
            throw ServiceError.invalidConfiguration("The download-provider activation target does not exist.")
        }
        try withStatement(
            "UPDATE download_provider SET lifecycle_state = 'installed', activated_at = NULL WHERE provider_id = ? AND lifecycle_state = 'previous'",
            database: database,
            context: "retire a previous download provider",
            operation: .write
        ) { statement in
            guard bind(providerID, at: 1, to: statement) == SQLITE_OK, sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "retire a previous download provider", operation: .write)
            }
        }
        if let current {
            try withStatement(
                "UPDATE download_provider SET lifecycle_state = 'previous', activated_at = NULL WHERE provider_id = ? AND version = ?",
                database: database,
                context: "retain a previous download provider",
                operation: .write
            ) { statement in
                guard bind(providerID, at: 1, to: statement) == SQLITE_OK,
                      bind(current.description, at: 2, to: statement) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_DONE else {
                    throw currentSQLiteError(database, context: "retain a previous download provider", operation: .write)
                }
            }
        }
        try withStatement(
            "UPDATE download_provider SET lifecycle_state = 'active', activated_at = ? WHERE provider_id = ? AND version = ?",
            database: database,
            context: "activate a download provider",
            operation: .write
        ) { statement in
            guard bind(activatedAt, at: 1, to: statement) == SQLITE_OK,
                  bind(providerID, at: 2, to: statement) == SQLITE_OK,
                  bind(version.description, at: 3, to: statement) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE,
                  sqlite3_changes(database) == 1 else {
                throw currentSQLiteError(database, context: "activate a download provider", operation: .write)
            }
        }
        return true
    }

    private func writeDownloadJob(_ job: DownloadJob, insert: Bool, into database: OpaquePointer) throws {
        if insert {
            let sql = """
                INSERT INTO download_job(
                    id, provider_id, provider_version, provider_manifest_sha256, artifact_id,
                    artifact_display_name, filename, destination_mode, automatically_import, state,
                    verification_state, expected_byte_count, received_byte_count, expected_sha256,
                    actual_sha256, source_id, source_url, resolved_url, etag, last_modified,
                    retry_count, staging_relative_path, completed_relative_path, canonical_image_id,
                    created_at, updated_at, completed_at, failure_code, failure_message
                ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """
            try withStatement(sql, database: database, context: "insert a download job", operation: .write) { statement in
                try bindDownloadJob(job, to: statement, includeIdentity: true, database: database)
            }
        } else {
            let sql = """
                UPDATE download_job SET
                    artifact_display_name = ?, filename = ?, destination_mode = ?, automatically_import = ?,
                    state = ?, verification_state = ?, received_byte_count = ?, actual_sha256 = ?,
                    source_id = ?, source_url = ?, resolved_url = ?, etag = ?, last_modified = ?,
                    retry_count = ?, completed_relative_path = ?, canonical_image_id = ?, updated_at = ?,
                    completed_at = ?, failure_code = ?, failure_message = ?
                WHERE id = ?
                """
            try withStatement(sql, database: database, context: "update a download job", operation: .write) { statement in
                let values: [String?] = [
                    job.artifactDisplayName, job.filename, job.destinationMode.rawValue,
                    job.state.rawValue, job.verificationState.rawValue, job.actualSHA256,
                    job.sourceID, redactedURL(job.sourceURL)?.absoluteString,
                    redactedURL(job.resolvedURL)?.absoluteString, job.etag, job.lastModified,
                    job.completedRelativePath, job.imageID?.uuidString, job.failureCode, job.failureMessage,
                ]
                guard bind(values[0], at: 1, to: statement) == SQLITE_OK,
                      bind(values[1], at: 2, to: statement) == SQLITE_OK,
                      bind(values[2], at: 3, to: statement) == SQLITE_OK,
                      sqlite3_bind_int(statement, 4, job.automaticallyImport ? 1 : 0) == SQLITE_OK,
                      bind(values[3], at: 5, to: statement) == SQLITE_OK,
                      bind(values[4], at: 6, to: statement) == SQLITE_OK,
                      sqlite3_bind_int64(statement, 7, job.receivedByteCount) == SQLITE_OK,
                      bind(values[5], at: 8, to: statement) == SQLITE_OK,
                      bind(values[6], at: 9, to: statement) == SQLITE_OK,
                      bind(values[7], at: 10, to: statement) == SQLITE_OK,
                      bind(values[8], at: 11, to: statement) == SQLITE_OK,
                      bind(values[9], at: 12, to: statement) == SQLITE_OK,
                      bind(values[10], at: 13, to: statement) == SQLITE_OK,
                      sqlite3_bind_int64(statement, 14, Int64(job.retryCount)) == SQLITE_OK,
                      bind(values[11], at: 15, to: statement) == SQLITE_OK,
                      bind(values[12], at: 16, to: statement) == SQLITE_OK,
                      bind(job.updatedAt, at: 17, to: statement) == SQLITE_OK,
                      bind(job.completedAt, at: 18, to: statement) == SQLITE_OK,
                      bind(values[13], at: 19, to: statement) == SQLITE_OK,
                      bind(values[14], at: 20, to: statement) == SQLITE_OK,
                      bind(job.id.uuidString, at: 21, to: statement) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_DONE,
                      sqlite3_changes(database) == 1 else {
                    throw currentSQLiteError(database, context: "update a download job", operation: .write)
                }
            }
        }
        try replaceDownloadJobEvents(job, in: database)
    }

    private func bindDownloadJob(
        _ job: DownloadJob,
        to statement: OpaquePointer,
        includeIdentity: Bool,
        database: OpaquePointer
    ) throws {
        precondition(includeIdentity)
        let sourceURL = redactedURL(job.sourceURL)?.absoluteString
        let resolvedURL = redactedURL(job.resolvedURL)?.absoluteString
        guard bind(job.id.uuidString, at: 1, to: statement) == SQLITE_OK,
              bind(job.providerID, at: 2, to: statement) == SQLITE_OK,
              bind(job.providerVersion.description, at: 3, to: statement) == SQLITE_OK,
              bind(job.providerManifestSHA256, at: 4, to: statement) == SQLITE_OK,
              bind(job.artifactID, at: 5, to: statement) == SQLITE_OK,
              bind(job.artifactDisplayName, at: 6, to: statement) == SQLITE_OK,
              bind(job.filename, at: 7, to: statement) == SQLITE_OK,
              bind(job.destinationMode.rawValue, at: 8, to: statement) == SQLITE_OK,
              sqlite3_bind_int(statement, 9, job.automaticallyImport ? 1 : 0) == SQLITE_OK,
              bind(job.state.rawValue, at: 10, to: statement) == SQLITE_OK,
              bind(job.verificationState.rawValue, at: 11, to: statement) == SQLITE_OK,
              sqlite3_bind_int64(statement, 12, job.expectedByteCount) == SQLITE_OK,
              sqlite3_bind_int64(statement, 13, job.receivedByteCount) == SQLITE_OK,
              bind(job.expectedSHA256, at: 14, to: statement) == SQLITE_OK,
              bind(job.actualSHA256, at: 15, to: statement) == SQLITE_OK,
              bind(job.sourceID, at: 16, to: statement) == SQLITE_OK,
              bind(sourceURL, at: 17, to: statement) == SQLITE_OK,
              bind(resolvedURL, at: 18, to: statement) == SQLITE_OK,
              bind(job.etag, at: 19, to: statement) == SQLITE_OK,
              bind(job.lastModified, at: 20, to: statement) == SQLITE_OK,
              sqlite3_bind_int64(statement, 21, Int64(job.retryCount)) == SQLITE_OK,
              bind(job.stagingRelativePath, at: 22, to: statement) == SQLITE_OK,
              bind(job.completedRelativePath, at: 23, to: statement) == SQLITE_OK,
              bind(job.imageID?.uuidString, at: 24, to: statement) == SQLITE_OK,
              bind(job.createdAt, at: 25, to: statement) == SQLITE_OK,
              bind(job.updatedAt, at: 26, to: statement) == SQLITE_OK,
              bind(job.completedAt, at: 27, to: statement) == SQLITE_OK,
              bind(job.failureCode, at: 28, to: statement) == SQLITE_OK,
              bind(job.failureMessage, at: 29, to: statement) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "insert a download job", operation: .write)
        }
    }

    private func replaceDownloadJobEvents(_ job: DownloadJob, in database: OpaquePointer) throws {
        try withStatement(
            "DELETE FROM download_job_event WHERE job_id = ?",
            database: database,
            context: "replace download history",
            operation: .write
        ) { statement in
            guard bind(job.id.uuidString, at: 1, to: statement) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "replace download history", operation: .write)
            }
        }
        let sql = """
            INSERT INTO download_job_event(id, job_id, sequence, timestamp, kind, message)
            VALUES(?, ?, ?, ?, ?, ?)
            """
        try withStatement(sql, database: database, context: "write download history", operation: .write) { statement in
            for event in job.events.sorted(by: { $0.sequence < $1.sequence }) {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
                guard bind(event.id.uuidString, at: 1, to: statement) == SQLITE_OK,
                      bind(job.id.uuidString, at: 2, to: statement) == SQLITE_OK,
                      bind(String(event.sequence), at: 3, to: statement) == SQLITE_OK,
                      bind(event.timestamp, at: 4, to: statement) == SQLITE_OK,
                      bind(event.kind.rawValue, at: 5, to: statement) == SQLITE_OK,
                      bind(event.message, at: 6, to: statement) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_DONE else {
                    throw currentSQLiteError(database, context: "write download history", operation: .write)
                }
            }
        }
    }

    private func downloadProviderDigest(
        providerID: String,
        version: SemanticVersion,
        in database: OpaquePointer
    ) throws -> String? {
        try optionalRecordText(
            "SELECT manifest_sha256 FROM download_provider WHERE provider_id = ? AND version = ?",
            first: providerID,
            second: version.description,
            database: database,
            field: "download-provider digest"
        )
    }

    private func activeDownloadProviderVersion(
        providerID: String,
        in database: OpaquePointer
    ) throws -> SemanticVersion? {
        guard let text = try optionalRecordText(
            "SELECT version FROM download_provider WHERE provider_id = ? AND lifecycle_state = 'active'",
            first: providerID,
            database: database,
            field: "active download-provider version"
        ) else { return nil }
        guard let version = SemanticVersion(text) else {
            throw ServiceError.catalogCorrupt("An active download-provider version is invalid.")
        }
        return version
    }

    private func requireDownloadProvider(
        providerID: String,
        version: SemanticVersion,
        manifestSHA256: String,
        in database: OpaquePointer
    ) throws {
        guard try downloadProviderDigest(providerID: providerID, version: version, in: database) == manifestSHA256 else {
            throw ServiceError.invalidConfiguration("The selected immutable download provider is unavailable.")
        }
    }

    private func downloadPartialIsReusable(
        job: DownloadJob,
        observation: DownloadPartialFileObservation
    ) -> Bool {
        job.receivedByteCount > 0 && job.receivedByteCount < job.expectedByteCount &&
            job.etag.map(DownloadTransferRequest.isStrongETag) == true &&
            observation.regularFileByteCount == job.receivedByteCount
    }

    private func discardDownloadPartialMetadata(from job: inout DownloadJob) {
        job.receivedByteCount = 0
        job.etag = nil
        job.lastModified = nil
        job.resolvedURL = nil
    }

    private func appendDownloadJobEvent(
        _ kind: DownloadJobEventKind,
        _ message: String,
        at timestamp: Date,
        to job: inout DownloadJob
    ) throws {
        let sequence: UInt64
        if let maximum = job.events.map(\.sequence).max() {
            let advanced = maximum.addingReportingOverflow(1)
            guard !advanced.overflow, advanced.partialValue <= UInt64(Int64.max) else {
                throw ServiceError.invalidConfiguration("Download history reached its sequence limit.")
            }
            sequence = advanced.partialValue
        } else {
            sequence = 0
        }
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

    private func downloadRevision(in database: OpaquePointer) throws -> UInt64 {
        let text = try recordText(
            "SELECT revision FROM download_state WHERE singleton = ?",
            value: "1",
            database: database,
            field: "download revision"
        )
        guard let revision = UInt64(text), String(revision) == text else {
            throw ServiceError.catalogCorrupt("The download revision is invalid.")
        }
        return revision
    }

    private func requireDownloadRevision(_ expected: UInt64, in database: OpaquePointer) throws {
        guard try downloadRevision(in: database) == expected else {
            throw ServiceError.invalidConfiguration("Download state changed. Refresh and try again.")
        }
    }

    private func advanceDownloadRevision(in database: OpaquePointer) throws {
        let current = try downloadRevision(in: database)
        guard current < UInt64(Int64.max) else {
            throw ServiceError.invalidConfiguration("The download revision cannot advance further.")
        }
        try withStatement(
            "UPDATE download_state SET revision = ? WHERE singleton = 1 AND revision = ?",
            database: database,
            context: "advance the download revision",
            operation: .write
        ) { statement in
            guard bind(String(current + 1), at: 1, to: statement) == SQLITE_OK,
                  bind(String(current), at: 2, to: statement) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE,
                  sqlite3_changes(database) == 1 else {
                throw currentSQLiteError(database, context: "advance the download revision", operation: .write)
            }
        }
    }

    private func deleteDownloadJob(id: UUID, from database: OpaquePointer) throws {
        try withStatement(
            "DELETE FROM download_job WHERE id = ?",
            database: database,
            context: "remove download history",
            operation: .write
        ) { statement in
            guard bind(id.uuidString, at: 1, to: statement) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE,
                  sqlite3_changes(database) == 1 else {
                throw currentSQLiteError(database, context: "remove download history", operation: .write)
            }
        }
    }

    private func decodedHTTPSURL(_ text: String?, field: String) throws -> URL? {
        guard let text else { return nil }
        guard let url = URL(string: text),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "https",
              components.host != nil,
              components.user == nil,
              components.password == nil,
              components.fragment == nil else {
            throw ServiceError.catalogCorrupt("A stored \(field) URL is invalid.")
        }
        return url
    }

    private func redactedURL(_ url: URL?) -> URL? {
        guard let url, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        components.user = nil
        components.password = nil
        components.query = nil
        components.fragment = nil
        return components.url
    }

    private func optionalRecordText(
        _ sql: String,
        first: String,
        second: String? = nil,
        database: OpaquePointer,
        field: String
    ) throws -> String? {
        var result: String?
        try withStatement(sql, database: database, context: "read \(field)", operation: .read) { statement in
            guard bind(first, at: 1, to: statement) == SQLITE_OK,
                  second.map({ bind($0, at: 2, to: statement) == SQLITE_OK }) ?? true else {
                throw currentSQLiteError(database, context: "bind \(field)", operation: .read)
            }
            switch sqlite3_step(statement) {
            case SQLITE_DONE: return
            case SQLITE_ROW:
                guard let value = text(at: 0, from: statement), sqlite3_step(statement) == SQLITE_DONE else {
                    throw ServiceError.catalogCorrupt("A stored \(field) is invalid or duplicated.")
                }
                result = value
            default: throw currentSQLiteError(database, context: "read \(field)", operation: .read)
            }
        }
        return result
    }

    private func recordText(
        _ sql: String,
        value: String,
        database: OpaquePointer,
        field: String
    ) throws -> String {
        guard let result = try optionalRecordText(
            sql,
            first: value,
            database: database,
            field: field
        ) else {
            throw ServiceError.catalogCorrupt("The stored \(field) is missing.")
        }
        return result
    }

    private func withStatement<Result>(
        _ sql: String,
        database: OpaquePointer,
        context: String,
        operation: DatabaseOperation,
        _ body: (OpaquePointer) throws -> Result
    ) throws -> Result {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(database, context: context, operation: operation)
        }
        defer { sqlite3_finalize(statement) }
        return try body(statement)
    }
}
