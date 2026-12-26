import Foundation
import PXECore

/// Owns all observation jobs and grants. One physical scan may run at a time;
/// cancellation does not release that admission until its task actually exits.
/// The only side effects are discovery metadata and observation checkpoints.
public actor LibrarySourceReconciler {
    public struct Timing: Sendable {
        public let eventDebounce: Duration
        public let pollingInterval: Duration
        public let retryInterval: Duration
        public init(eventDebounce: Duration = .milliseconds(250), pollingInterval: Duration = .seconds(30),
                    retryInterval: Duration = .seconds(5)) {
            self.eventDebounce = eventDebounce
            self.pollingInterval = pollingInterval
            self.retryInterval = retryInterval
        }
    }
    private enum Reason: Sendable { case initial, manual, event, poll }
    private struct Demand: Sendable {
        let id: UUID
        let reason: Reason
        let authorization: FolderOneTimeAuthorization?
    }
    private struct Entry {
        var source: LibrarySource
        var phase: FolderReconciliationPhase
        var session: (any FolderSourceEventSession)?
        var observerEpoch: UUID?
        var needsReopen = true
        var dirtyToken: UUID?
        var demand: Demand?
        var progress = FolderScanProgress()
        var lastReceipt: FolderScanCompletionReceipt?
        var detail: String?
        var failureCount = 0
        var timer: Task<Void, Never>?
        var timerID: UUID?
    }
    private struct Job: Sendable {
        let source: LibrarySource
        let demand: Demand
        let lifecycleEpoch: UUID
        let observerEpoch: UUID
        let session: (any FolderSourceEventSession)?
        let dirtyToken: UUID?
        let opensSession: Bool
    }
    private enum Outcome: Sendable {
        case completed(FolderScanCompletionReceipt)
        case quiet(FolderScanCompletionReceipt?)
        case cancelled
        case failed(String, LibrarySourceScanResult?)
    }

    private let backend: any FolderReconciliationBackend
    private let scanner: any FolderGenerationScanning
    private let events: any FolderSourceEventOpening
    private let timing: Timing
    private let now: @Sendable () -> Date
    private var entries: [UUID: Entry] = [:]
    private var order: [UUID] = []
    private var ready: [UUID] = []
    private var running = false
    private var drainCount = 0
    private var lifecycleEpoch = UUID()
    private var transitionID: UUID?
    private var active: Job?
    private var worker: Task<Void, Never>?
    private var consumedOneTime: [UUID: Date] = [:]

    public init(backend: any FolderReconciliationBackend,
                scanner: any FolderGenerationScanning = LibrarySourcePagedScanner(),
                events: any FolderSourceEventOpening = LibrarySourceEventStreamFactory(),
                timing: Timing = .init(), now: @escaping @Sendable () -> Date = Date.init) {
        self.backend = backend
        self.scanner = scanner
        self.events = events
        self.timing = timing
        self.now = now
    }

    public func start() async throws {
        guard !running else { return }
        guard worker == nil, drainCount == 0 else { throw ServiceError.busy(retryAfterMilliseconds: 250) }
        let transition = UUID()
        transitionID = transition
        try await start(transition: transition)
    }

    private func start(transition: UUID) async throws {
        let sources = try await backend.sources()
        guard transitionID == transition, !running, worker == nil, drainCount == 0 else { return }
        lifecycleEpoch = UUID()
        running = true
        entries.removeAll()
        ready.removeAll()
        order = sources.map(\.id)
        for source in sources {
            let phase: FolderReconciliationPhase = !source.isEnabled ? .disabled :
                (source.isAccessReleased || source.accessPolicy == .askEveryTime ? .authorizationRequired : .queued)
            entries[source.id] = Entry(source: source, phase: phase)
            if phase == .queued { enqueue(sourceID: source.id, reason: .initial) }
        }
        pump()
    }

    /// Call only after a successful committed configuration transaction. A
    /// cancelled or failed draft must never reach this method. It drains the old
    /// revision before opening the replacement, including removed sources.
    public func reloadCommittedSources() async throws {
        let transition = UUID()
        transitionID = transition
        await stopInternal(suspended: false)
        guard transitionID == transition else { return }
        try await start(transition: transition)
    }

    public func suspend() async {
        transitionID = nil
        await stopInternal(suspended: true)
    }

    public func stop() async {
        transitionID = nil
        await stopInternal(suspended: false)
    }

    private func stopInternal(suspended: Bool) async {
        drainCount += 1
        defer { drainCount -= 1 }
        running = false
        let stopEpoch = UUID()
        lifecycleEpoch = stopEpoch
        ready.removeAll()
        let task = worker
        task?.cancel()
        let sessions = entries.values.compactMap(\.session)
        for id in order {
            entries[id]?.timer?.cancel()
            entries[id]?.timer = nil
            entries[id]?.timerID = nil
            entries[id]?.demand = nil
            entries[id]?.observerEpoch = nil
            entries[id]?.session = nil
            entries[id]?.needsReopen = true
            let phase: FolderReconciliationPhase = active?.source.id == id ? .cancelling :
                (suspended ? .suspended : staticPhase(entries[id]?.source))
            entries[id]?.phase = phase
        }
        for session in sessions { await session.close() }
        // The active job may own a stream still opening. Its install fence
        // closes that stream before the worker can finish.
        await task?.value
        guard worker == nil, lifecycleEpoch == stopEpoch else { return }
        for id in order {
            let phase: FolderReconciliationPhase = suspended ? .suspended : staticPhase(entries[id]?.source)
            entries[id]?.phase = phase
        }
    }

    private func staticPhase(_ source: LibrarySource?) -> FolderReconciliationPhase {
        guard let source, source.isEnabled else { return .disabled }
        return source.isAccessReleased || source.accessPolicy == .askEveryTime ? .authorizationRequired : .idle
    }

    public func statuses() -> [FolderSourceReconciliationStatus] {
        order.compactMap { id in
            guard let entry = entries[id] else { return nil }
            let generationID = active?.source.id == id ? active?.demand.id : entry.demand?.id
            return .init(sourceID: id, sourceRevision: entry.source.revision, phase: entry.phase,
                observationMode: entry.session?.observationMode ?? .none,
                generationID: generationID, progress: entry.progress,
                lastCompletedAt: entry.lastReceipt?.completedAt ?? entry.source.lastScanSucceededAt,
                lastReceipt: entry.lastReceipt, detail: entry.detail)
        }
    }

    /// Passive DB snapshot. It never resolves a bookmark or authorizes a scan.
    public func observationPage(sourceID: UUID, revision: UInt64, cursor: FolderObservationPageCursor? = nil,
                                query: String = "", limit: Int = 256) async throws -> FolderObservationPage {
        try await backend.page(sourceID: sourceID, revision: revision, cursor: cursor, query: query, limit: limit)
    }

    /// Verify/Add change catalog metadata without changing the filesystem grant.
    /// Read the committed source; a caller-provided revision is only a lower
    /// bound, never authority. Preserve the stream, cursor and dirty event hints.
    /// This does not start observation or mint an Ask Every Time authorization.
    @discardableResult
    public func synchronizeCommittedObservationRevision(sourceID: UUID, minimumRevision: UInt64) async throws -> Bool {
        guard minimumRevision > 0 else {
            throw LibrarySourceContractError.invalid("The committed folder revision is invalid.")
        }
        guard running, entries[sourceID] != nil else { return false }
        let epoch = lifecycleEpoch
        do {
            try Task.checkCancellation()
            let sources = try await backend.sources()
            try Task.checkCancellation()
            guard running, lifecycleEpoch == epoch, var entry = entries[sourceID] else { return false }
            guard let committed = sources.first(where: { $0.id == sourceID }),
                  committed.revision >= minimumRevision else {
                throw LibrarySourceContractError.invalid("The committed folder settings must be refreshed.")
            }
            // A newer worker receipt may have arrived while the passive read
            // was suspended. Never replace it with an older snapshot.
            guard committed.revision > entry.source.revision else {
                return entry.source.revision >= minimumRevision
            }
            try committed.validateForPersistence()
            guard Self.sameFilesystemConfiguration(entry.source, committed) else {
                throw LibrarySourceContractError.invalid("The folder authorization or scan settings changed. Apply its saved settings again.")
            }
            entry.source = committed
            entry.detail = nil
            if active?.source.id == sourceID {
                let wasCancelling = entry.phase == .cancelling
                entry.phase = .cancelling
                entry.detail = "The saved catalog changed; the previous scan is releasing its resources."
                // Keep admission until finished(). A persistent source gets a
                // new generation after exit; its existing stream stays open.
                if committed.accessPolicy == .persistedBookmark, !wasCancelling {
                    entry.dirtyToken = entry.dirtyToken ?? UUID()
                }
                entries[sourceID] = entry
                worker?.cancel()
            } else {
                if let demand = entry.demand {
                    if demand.authorization != nil {
                        // Its exact revision grant cannot transfer to a new
                        // generation, even when bookmark bytes are unchanged.
                        entry.demand = nil
                        ready.removeAll { $0 == sourceID }
                        entry.phase = .authorizationRequired
                        entry.detail = "The saved catalog changed. Choose the folder again to authorize a new scan."
                    } else {
                        entry.demand = .init(id: UUID(), reason: demand.reason, authorization: nil)
                    }
                }
                entries[sourceID] = entry
            }
            return true
        } catch {
            if running, lifecycleEpoch == epoch {
                entries[sourceID]?.detail = "The saved ISO result is retained. Refresh this folder to reconnect its observation: \(String(error.localizedDescription.prefix(160)))"
            }
            throw error
        }
    }

    /// Matches FolderSourceAuthority's fingerprint inputs exactly. Name, order
    /// and catalog observation timestamps do not enlarge filesystem authority.
    private static func sameFilesystemConfiguration(_ old: LibrarySource, _ new: LibrarySource) -> Bool {
        old.id == new.id && old.bookmarkSHA256 == new.bookmarkSHA256 && old.isEnabled == new.isEnabled &&
            old.isRecursive == new.isRecursive && old.includePatterns == new.includePatterns &&
            old.excludePatterns == new.excludePatterns && old.accessPolicy == new.accessPolicy &&
            old.isAccessReleased == new.isAccessReleased && old.volumeIdentifierHint == new.volumeIdentifierHint
    }

    public func refresh(sourceID: UUID, expectedRevision: UInt64,
                        oneTimeAuthorization: FolderOneTimeAuthorization? = nil) async throws -> FolderReconciliationRequestReceipt {
        try Task.checkCancellation()
        let requestEpoch = lifecycleEpoch
        if let entry = entries[sourceID], entry.source.revision != expectedRevision {
            try await synchronizeCommittedObservationRevision(sourceID: sourceID, minimumRevision: expectedRevision)
        }
        try Task.checkCancellation()
        // A passive catalog await cannot carry an old manual request/grant
        // across Suspend, Stop, wake or a replacement configuration reload.
        guard lifecycleEpoch == requestEpoch else { throw CancellationError() }
        guard running, var entry = entries[sourceID], entry.source.revision == expectedRevision,
              entry.source.isEnabled, !entry.source.isAccessReleased else {
            throw LibrarySourceContractError.invalid("The folder configuration changed. Refresh its saved settings first.")
        }
        let source = entry.source
        if source.accessPolicy == .askEveryTime {
            guard let authorization = oneTimeAuthorization else { throw LibrarySourceAccessError.permissionDenied }
            try authorization.requireMatches(source, now: now())
            consumedOneTime = consumedOneTime.filter { now().timeIntervalSince($0.value) <= 300 }
            guard consumedOneTime[authorization.generationID] == nil, active?.source.id != sourceID,
                  entry.demand == nil else { throw ServiceError.busy(retryAfterMilliseconds: 250) }
            consumedOneTime[authorization.generationID] = authorization.grantedAt
        } else if oneTimeAuthorization != nil {
            throw LibrarySourceContractError.invalid("A one-time folder grant cannot authorize a background source.")
        }
        if let current = active, current.source.id == sourceID {
            guard entry.phase != .cancelling else { throw ServiceError.busy(retryAfterMilliseconds: 250) }
            return .init(sourceID: sourceID, sourceRevision: current.source.revision,
                         generationID: current.demand.id, disposition: .coalesced)
        }
        if let demand = entry.demand {
            return .init(sourceID: sourceID, sourceRevision: source.revision, generationID: demand.id, disposition: .coalesced)
        }
        entry.timer?.cancel()
        entry.timer = nil
        entry.timerID = nil
        entry.demand = .init(id: oneTimeAuthorization?.generationID ?? UUID(), reason: .manual, authorization: oneTimeAuthorization)
        entry.phase = .queued
        entry.detail = nil
        entry.progress = .init()
        entries[sourceID] = entry
        if !ready.contains(sourceID) { ready.append(sourceID) }
        let id = entry.demand!.id
        pump()
        return .init(sourceID: sourceID, sourceRevision: source.revision, generationID: id, disposition: .scheduled)
    }

    /// Acceptance is immediate; status remains cancelling until physical exit.
    /// Returning false for a stale receipt cannot cancel any replacement job.
    @discardableResult
    public func cancel(sourceID: UUID, sourceRevision: UInt64, generationID: UUID) -> Bool {
        guard var entry = entries[sourceID], entry.source.revision == sourceRevision else { return false }
        if let job = active, job.source.id == sourceID, job.source.revision == sourceRevision, job.demand.id == generationID {
            entry.phase = .cancelling
            entry.dirtyToken = nil
            entry.detail = "Cancelling; the folder scan is releasing its resources."
            entries[sourceID] = entry
            worker?.cancel()
            return true
        }
        guard entry.demand?.id == generationID else { return false }
        entry.demand = nil
        entry.dirtyToken = nil
        entry.phase = staticPhase(entry.source)
        entries[sourceID] = entry
        ready.removeAll { $0 == sourceID }
        schedulePollingIfNeeded(sourceID)
        return true
    }

    private func enqueue(sourceID: UUID, reason: Reason) {
        guard running, var entry = entries[sourceID], entry.source.isEnabled, !entry.source.isAccessReleased,
              entry.source.accessPolicy == .persistedBookmark else { return }
        guard entry.demand == nil, active?.source.id != sourceID else { return }
        entry.demand = .init(id: UUID(), reason: reason, authorization: nil)
        entry.phase = .queued
        entry.progress = .init()
        entry.detail = nil
        entry.timer?.cancel()
        entry.timer = nil
        entry.timerID = nil
        entries[sourceID] = entry
        if !ready.contains(sourceID) { ready.append(sourceID) }
    }

    private func pump() {
        guard running, worker == nil, active == nil else { return }
        while !ready.isEmpty {
            let id = ready.removeFirst()
            guard var entry = entries[id], let demand = entry.demand else { continue }
            entry.demand = nil
            let observerEpoch = entry.needsReopen ? UUID() : (entry.observerEpoch ?? UUID())
            entry.observerEpoch = observerEpoch
            entry.phase = entry.needsReopen ? .opening : .scanning
            let job = Job(source: entry.source, demand: demand, lifecycleEpoch: lifecycleEpoch,
                observerEpoch: observerEpoch, session: entry.session, dirtyToken: entry.dirtyToken,
                opensSession: entry.needsReopen)
            entries[id] = entry
            active = job
            worker = Task { [self] in
                let outcome = await perform(job)
                await finished(job, outcome: outcome)
            }
            return
        }
    }

    private func isCurrent(_ job: Job) -> Bool {
        running && lifecycleEpoch == job.lifecycleEpoch && active?.demand.id == job.demand.id &&
            entries[job.source.id]?.source.revision == job.source.revision && entries[job.source.id]?.phase != .cancelling
    }

    private func install(_ session: any FolderSourceEventSession, for job: Job) -> Bool {
        guard isCurrent(job), entries[job.source.id]?.observerEpoch == job.observerEpoch,
              entries[job.source.id]?.needsReopen == true else { return false }
        entries[job.source.id]?.session = session
        entries[job.source.id]?.needsReopen = false
        entries[job.source.id]?.phase = .scanning
        return true
    }

    private func receive(_ batch: FolderSourceEventBatch, sourceID: UUID, observerEpoch: UUID) async {
        guard running, var entry = entries[sourceID], entry.observerEpoch == observerEpoch,
              entry.source.accessPolicy == .persistedBookmark, !entry.source.isAccessReleased else { return }
        entry.dirtyToken = UUID()
        if batch.requiresBaseline { entry.needsReopen = true }
        if batch.rootChanged {
            entry.needsReopen = true
            if active?.source.id == sourceID {
                entry.phase = .cancelling
                worker?.cancel()
            }
        }
        entries[sourceID] = entry
        if active?.source.id != sourceID, entry.demand == nil {
            schedule(sourceID: sourceID, after: timing.eventDebounce, reason: .event)
        }
    }

    private func perform(_ job: Job) async -> Outcome {
        var session = job.session
        let startedAt = now()
        do {
            try Task.checkCancellation()
            guard isCurrent(job) else { throw CancellationError() }
            // Recover after a missed/failed post-commit notification. This is
            // one passive catalog read per job; it cannot grant folder access.
            try await synchronizeCommittedObservationRevision(sourceID: job.source.id, minimumRevision: job.source.revision)
            guard isCurrent(job) else { throw CancellationError() }
            try job.demand.authorization?.requireMatches(job.source, now: now())
            if job.source.accessPolicy == .persistedBookmark, job.opensSession {
                if let old = session {
                    entries[job.source.id]?.session = nil
                    await old.close()
                }
                let checkpoint = try await backend.checkpoint(sourceID: job.source.id)
                let unfinished = try await backend.runningGeneration(sourceID: job.source.id) != nil
                let opened = try await events.open(job.source, checkpoint: checkpoint, unfinished: unfinished) { [weak self] batch in
                    await self?.receive(batch, sourceID: job.source.id, observerEpoch: job.observerEpoch)
                }
                guard install(opened, for: job) else { await opened.close(); throw CancellationError() }
                session = opened
                if job.demand.reason == .initial, !opened.requiresBaseline,
                   entries[job.source.id]?.dirtyToken == job.dirtyToken {
                    return .quiet(checkpoint?.receipt)
                }
            }
            try Task.checkCancellation()
            guard isCurrent(job) else { throw CancellationError() }
            let capturedCursor = session?.captureCursor()
            let backend = self.backend
            let liveSession = session
            let summary = try await scanner.scan(job.source, generationID: job.demand.id,
                permitOneTimeAuthorization: job.demand.authorization != nil,
                onBegin: { [weak self] authority, at in
                    guard let self else { throw CancellationError() }
                    try await self.requireCurrent(job)
                    if let liveSession {
                        let expected = liveSession.authority
                        guard expected.bookmarkSHA256 == authority.bookmarkSHA256,
                              expected.configurationSHA256 == authority.configurationSHA256,
                              expected.volumeIdentifier == authority.volumeIdentifier,
                              expected.rootDevice == authority.rootDevice, expected.rootFileID == authority.rootFileID else {
                            throw LibrarySourceAccessError.unavailable("The folder changed before its scan began.")
                        }
                    }
                    _ = try await Self.withAdmissionRetry {
                        try await backend.begin(.init(id: job.demand.id, authority: authority,
                            processedThrough: capturedCursor, startedAt: at), oneTime: job.demand.authorization != nil)
                    }
                }, onPage: { [weak self] page in
                    guard let self else { throw CancellationError() }
                    try await self.requireCurrent(job)
                    _ = try await Self.withAdmissionRetry { try await backend.append(page) }
                    await self.updateProgress(page.progress, for: job)
                })
            try Task.checkCancellation()
            guard isCurrent(job) else { throw CancellationError() }
            let receipt = try await Self.withAdmissionRetry {
                try await backend.finish(job.demand.id, authority: summary.authority, at: summary.completedAt)
            }
            // A concurrent Cancel arriving after atomic completion cannot
            // retract a successful receipt; publish that committed fact.
            return .completed(receipt)
        } catch {
            // onBegin can have committed before the scanner throws. Abort is
            // idempotent and does not retract a terminal completion receipt.
            let backend = self.backend
            let cancelled = error is CancellationError || Task.isCancelled || !isCurrent(job)
            let cleanup = Task {
                try? await Self.withAdmissionRetry {
                    try await backend.abort(job.demand.id, reason: cancelled ? .cancelled : .failed)
                }
            }
            await cleanup.value
            if cancelled { return .cancelled }
            let detail = String(error.localizedDescription.prefix(200))
            if let accessError = error as? LibrarySourceAccessError {
                let availability: LibrarySourceAvailability
                let code: String
                switch accessError {
                case .staleBookmark: availability = .staleBookmark; code = "staleBookmark"
                case .permissionDenied: availability = .permissionDenied; code = "permissionDenied"
                case .volumeMissing: availability = .volumeMissing; code = "volumeMissing"
                case .unavailable: availability = .unavailable; code = "unavailable"
                }
                let result = LibrarySourceScanResult(jobID: job.demand.id, sourceID: job.source.id,
                    expectedSourceRevision: job.source.revision, startedAt: startedAt, completedAt: max(startedAt, now()),
                    outcome: .failed, availability: availability, bookmarkWasStale: availability == .staleBookmark,
                    errorCode: code, errorMessage: detail)
                do {
                    try await Self.withAdmissionRetry { try await backend.recordFailure(result) }
                    return .failed(detail, result)
                } catch { return .failed(detail + " Its catalog status could not be committed.", nil) }
            }
            return .failed(detail, nil)
        }
    }

    private func requireCurrent(_ job: Job) throws {
        try Task.checkCancellation()
        guard isCurrent(job) else { throw CancellationError() }
    }
    private func updateProgress(_ progress: FolderScanProgress, for job: Job) {
        guard active?.demand.id == job.demand.id else { return }
        entries[job.source.id]?.progress = progress
    }

    private func finished(_ job: Job, outcome: Outcome) async {
        guard active?.demand.id == job.demand.id else { return }
        // This is reached after the scanner and all cleanup physically returned.
        guard var entry = entries[job.source.id] else {
            active = nil
            worker = nil
            pump()
            return
        }
        let sameRevision = entry.source.revision == job.source.revision
        if sameRevision {
            switch outcome {
            case .completed(let receipt):
                entry.source.revision = receipt.sourceRevision
                entry.source.availability = .available
                entry.source.lastScanAttemptedAt = receipt.completedAt
                entry.source.lastScanSucceededAt = receipt.completedAt
                entry.lastReceipt = receipt
                entry.progress = receipt.progress
                entry.phase = staticPhase(entry.source)
                entry.detail = nil
                entry.failureCount = 0
                if entry.dirtyToken == job.dirtyToken { entry.dirtyToken = nil }
            case .quiet(let receipt):
                entry.lastReceipt = receipt
                entry.phase = .idle
                entry.detail = nil
                entry.failureCount = 0
            case .cancelled:
                entry.phase = staticPhase(entry.source)
                entry.detail = "The folder scan was cancelled; the last committed listing is retained."
            case .failed(let detail, let failure):
                if let failure {
                    entry.source.revision += 1
                    entry.source.availability = failure.availability
                    entry.source.lastScanAttemptedAt = failure.completedAt
                    entry.source.bookmarkIsStale = failure.bookmarkWasStale
                }
                entry.phase = failure == nil ? .failed : .offline
                entry.detail = detail
                entry.failureCount = min(entry.failureCount + 1, 6)
                entry.needsReopen = true
                entry.observerEpoch = nil
            }
            entries[job.source.id] = entry
        } else {
            // A targeted metadata synchronization cancelled the old authority.
            // Its physical exit must clear Cancelling without discarding the
            // still-valid stream/cursor or overwriting the committed source.
            if case .completed(let receipt) = outcome, receipt.sourceRevision <= entry.source.revision {
                entry.lastReceipt = receipt
                entry.progress = receipt.progress
            }
            entry.phase = staticPhase(entry.source)
            entry.detail = nil
            entries[job.source.id] = entry
        }
        if case .failed = outcome, sameRevision {
            if let session = entries[job.source.id]?.session {
                entries[job.source.id]?.session = nil
                await session.close()
            }
        }
        active = nil
        worker = nil
        guard running, lifecycleEpoch == job.lifecycleEpoch else { return }
        if case .failed = outcome, sameRevision {
            let failures = entries[job.source.id]?.failureCount ?? 1
            let delay = min(timing.retryInterval * (1 << max(0, failures - 1)), .seconds(300))
            schedule(sourceID: job.source.id, after: delay, reason: .poll)
        } else if entries[job.source.id]?.dirtyToken != nil, job.source.accessPolicy == .persistedBookmark {
            enqueue(sourceID: job.source.id, reason: .event)
        } else {
            schedulePollingIfNeeded(job.source.id)
        }
        pump()
    }

    private func schedulePollingIfNeeded(_ sourceID: UUID) {
        guard let entry = entries[sourceID], entry.source.accessPolicy == .persistedBookmark,
              entry.session?.observationMode == .polling else { return }
        // Starts after physical completion, preventing perpetual overlap when a
        // full traversal takes longer than the polling interval.
        schedule(sourceID: sourceID, after: timing.pollingInterval, reason: .poll)
    }

    private func schedule(sourceID: UUID, after duration: Duration, reason: Reason) {
        guard running, var entry = entries[sourceID], entry.source.isEnabled, !entry.source.isAccessReleased,
              entry.source.accessPolicy == .persistedBookmark, entry.demand == nil, entry.timer == nil else { return }
        let timerID = UUID()
        let epoch = lifecycleEpoch
        entry.timerID = timerID
        entry.timer = Task { [weak self] in
            do { try await Task.sleep(for: duration) } catch { return }
            await self?.timerFired(sourceID: sourceID, timerID: timerID, epoch: epoch, reason: reason)
        }
        entries[sourceID] = entry
    }

    private func timerFired(sourceID: UUID, timerID: UUID, epoch: UUID, reason: Reason) {
        guard running, lifecycleEpoch == epoch, entries[sourceID]?.timerID == timerID else { return }
        entries[sourceID]?.timer = nil
        entries[sourceID]?.timerID = nil
        enqueue(sourceID: sourceID, reason: reason)
        pump()
    }

    /// Bounded retries for existing mutation admission; no new authority is
    /// invented. Cancellation fences run before every durable page/finish call.
    private static func withAdmissionRetry<T: Sendable>(
        _ operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        for attempt in 0..<8 {
            try Task.checkCancellation()
            do { return try await operation() }
            catch ServiceError.busy(let delay) where attempt < 7 {
                try await Task.sleep(for: .milliseconds(min(max(delay, 25), 250)))
            }
        }
        throw ServiceError.busy(retryAfterMilliseconds: 250)
    }
}
