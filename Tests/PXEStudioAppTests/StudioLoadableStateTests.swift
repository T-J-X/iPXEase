import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Typed feature loading state")
struct StudioLoadableStateTests {
    @Test("reload failures retain last-known truth and mark it stale")
    func retainsValueAcrossReloadFailure() {
        var state = StudioLoadableState(value: [String]())
        let observedAt = Date(timeIntervalSince1970: 100)

        state.beginLoading()
        #expect(state.phase == .loading)
        state.succeed(with: ["verified"], revision: 7, observedAt: observedAt)
        #expect(state.freshness == .current)
        #expect(state.revision == 7)

        state.beginLoading()
        #expect(state.phase == .reloading)
        state.fail("helper disconnected", at: Date(timeIntervalSince1970: 110))

        #expect(state.value == ["verified"])
        #expect(state.phase == .idle)
        #expect(state.freshness == .stale)
        #expect(state.observedAt == observedAt)
        #expect(state.failure?.message == "helper disconnected")
    }

    @Test("a first-load failure remains explicitly unavailable")
    func firstFailureIsUnavailable() {
        var state = StudioLoadableState(value: 0)
        state.beginLoading()
        state.fail("not connected")

        #expect(state.value == 0)
        #expect(state.freshness == .unavailable)
        #expect(state.observedAt == nil)
    }

    @Test("lower revisions and older same-revision observations cannot roll state back")
    func rejectsSupersededSuccess() {
        var state = StudioLoadableState(value: ["initial"])
        let currentDate = Date(timeIntervalSince1970: 200)
        let acceptedCurrent = state.succeed(
            with: ["current"],
            revision: 8,
            observedAt: currentDate
        )
        #expect(acceptedCurrent)

        let acceptedLowerRevision = state.succeed(
            with: ["lower revision"],
            revision: 7,
            observedAt: Date(timeIntervalSince1970: 300)
        )
        let acceptedOlderObservation = state.succeed(
            with: ["older observation"],
            revision: 8,
            observedAt: Date(timeIntervalSince1970: 199)
        )
        #expect(!acceptedLowerRevision)
        #expect(!acceptedOlderObservation)
        #expect(state.value == ["current"])
        #expect(state.revision == 8)
        #expect(state.observedAt == currentDate)
    }

    @Test("late completion cannot replace an unconfirmed server request or finish its successor")
    func unconfirmedServerHistory() throws {
        var tracker = StudioOperationTracker()
        let firstID = tracker.begin(.server, label: "Start")
        let first = try #require(firstID)
        tracker.finish(.server, id: first, outcome: .unconfirmed)
        let secondID = tracker.begin(.server, label: "Stop")
        let second = try #require(secondID)
        tracker.finish(.server, id: first, outcome: .succeeded)

        #expect(tracker.active[.server]?.id == second)
        let record = try #require(tracker.history.first)
        #expect(record.id == first)
        #expect(!record.isActive)
        #expect(record.outcome == .unconfirmed)
        #expect(record.outcome.detail?.contains("Refresh server status") == true)
        tracker.finish(.server, id: second, outcome: .failed("Unavailable"))
        #expect(!tracker.isActive(.server))
        #expect(tracker.history.map(\.id) == [second, first])
        #expect(tracker.history.map(\.outcome) == [.failed("Unavailable"), .unconfirmed])
        #expect(tracker.history.first?.outcome.detail == "Unavailable")
        #expect(StudioOperationOutcome.cancelled.detail == nil)
    }

    @Test("aggregate revision domains serialize unrelated target requests")
    func aggregateDomainsAreSingleFlight() {
        var tracker = StudioOperationTracker()
        let firstDownload = tracker.begin(.download("first"), label: "First")
        #expect(firstDownload != nil)
        #expect(tracker.begin(.download("second"), label: "Second") == nil)
        #expect(tracker.begin(.diagnostics, label: "Diagnostics") != nil)

        let firstProfile = tracker.begin(.profile(UUID()), label: "Profile one")
        #expect(firstProfile != nil)
        #expect(tracker.begin(.profile(UUID()), label: "Profile two") != nil)
    }
}

@Suite("Activity updates")
struct StudioActivityUpdatesTests {
    private enum Row: String, Identifiable, Sendable {
        case first, second, newest
        var id: String { rawValue }
    }

    @Test("Removal notices are session-only and exclude paths and audit messages")
    func removalNoticeScope() throws {
        var history = StudioRemovalWarningHistory()
        let copy = ResolvedImageRemovalTarget(
            target: .managedImageLocation(UUID()), ownership: .pxeStudioManaged,
            exactPath: "/fixture/private.iso", exists: true
        )
        let catalog = ResolvedImageRemovalTarget(target: .catalogRecord, ownership: .metadata, exists: true)
        for (targets, title) in [
            ([copy], "Managed copy removed from the catalog"),
            ([copy, catalog], "Image removed from the catalog"),
            ([], "Removal recorded in the catalog")
        ] {
            var audit = ImageRemovalAuditResult(
                operationID: UUID(), imageID: UUID(), removedTargets: targets, catalogRevision: 8,
                cleanupPending: false, message: "Sensitive audit details."
            )
            let command = audit.operationID
            let completed = history.record(.init(commandID: command, auditResult: audit))
            #expect(!completed)
            audit.cleanupPending = true
            let result = ImageRemovalResponse(commandID: command, auditResult: audit)
            let accepted = history.record(result)
            #expect(accepted)
            let event = try #require(history.warnings.first)
            #expect(event.id == audit.operationID)
            #expect(event.title == title)
            #expect(event.level == .warning)
            #expect(event.category == .removalNotice)
            #expect(event.accessibilityHint.contains("only during this app session"))
            #expect(!event.accessibilityValue.contains("private.iso"))
            #expect(!event.accessibilityValue.contains(audit.message))
            let repeated = history.record(result)
            #expect(!repeated)
            #expect(history.warnings.first == event)
        }
        #expect(history.warnings.count == 3)
    }

    @Test("Bounded removal notices preserve replay order and retire old snapshot entries")
    func removalNoticeLimit() throws {
        var history = StudioRemovalWarningHistory()
        var stale: [StudioActivityEvent] = []
        for index in 0..<19 {
            let operationID = UUID()
            let response = ImageRemovalResponse(commandID: operationID, auditResult: .init(
                operationID: operationID, imageID: UUID(), removedTargets: [], catalogRevision: 1,
                cleanupPending: true, message: "Fixture"
            ))
            // Move the clock backward at each receipt. Follow Newest still
            // needs receipt order, including when a service event intervenes.
            let time = Date(timeIntervalSince1970: Double(1_000 - index))
            let accepted = history.record(response, at: time)
            #expect(accepted)
            stale.insert(try #require(history.warnings.first), at: 0)
        }
        #expect(history.warnings.count == 16)
        let latest = try #require(history.warnings.first)
        func event(_ id: UUID, _ time: Date) -> StudioActivityEvent {
            StudioActivityEvent(id: id, date: time, level: .info, title: "Fixture", detail: "", symbol: "info.circle")
        }
        let ordered = [event(UUID(), .distantPast), event(UUID(), .distantFuture)]
        let replay = [event(latest.id, .now), ordered[0], ordered[0], ordered[1]] + stale
        let visible = history.merging(replay, limit: 512)
        #expect(visible.filter { $0.category == .general } == ordered)
        #expect(visible.filter { $0.category == .removalNotice } == history.warnings)
        #expect(history.merging(visible, limit: 512) == visible)
        #expect(history.merging([], limit: 512).first == latest)
        #expect(history.merging(replay, limit: 1) == [latest])
        #expect(history.merging(replay, limit: 0).isEmpty)
        #expect(history.merging([], limit: 512) == history.warnings)
    }

    @Test("Pause captures every row even with zero matches and a changing live journal")
    func pauseSnapshot() {
        var updates = StudioActivityUpdates<Row>()
        updates.setPaused(true, live: [])
        #expect(!updates.isPaused)
        let live: [Row] = [.second, .first]
        #expect(live.filter { $0 == .newest }.isEmpty)
        updates.setPaused(true, live: live)
        #expect(updates.isPaused)
        #expect(updates.source(live: []) == live)
        updates.setPaused(true, live: [.newest])
        let source = updates.source(live: [.newest])
        #expect(source == live)
        #expect(source.filter { $0 == .first } == [.first])
        updates.setPaused(false, live: [])
        #expect(!updates.isPaused)
        #expect(updates.source(live: []).isEmpty)
        #expect(updates.source(live: [.newest]) == [.newest])
        updates.setPaused(true, live: [.newest])
        #expect(updates.source(live: live) == [.newest])
    }

    @Test("Follow tracks the newest matching identity across pause, resume and filtering")
    func followTarget() {
        var updates = StudioActivityUpdates<Row>()
        #expect(updates.followTarget(in: []) == nil)
        #expect(updates.followTarget(in: [.second, .first]) == Row.second.id)
        updates.setPaused(true, live: [.second, .first])
        #expect(updates.followTarget(in: [.second]) == nil)
        updates.setPaused(false, live: [.newest, .second, .first])
        #expect(updates.followTarget(in: [.newest, .second]) == Row.newest.id)
        #expect(updates.followTarget(in: [.second]) == Row.second.id)
        updates.followsNewest = false
        #expect(updates.followTarget(in: [.newest]) == nil)
    }

    @Test("Retained rows are last known when disconnected and paused status takes precedence")
    func updateStatus() {
        var updates = StudioActivityUpdates<Row>()
        #expect(updates.status(isCurrent: true) == .updating)
        #expect(updates.status(isCurrent: false) == .lastKnown)
        updates.setPaused(true, live: [.first])
        #expect(updates.status(isCurrent: false) == .paused)
        #expect(updates.status(isCurrent: true) == .paused)
        updates.setPaused(false, live: [.second])
        #expect(updates.status(isCurrent: false) == .lastKnown)
    }
}

@Suite("Download history confirmation")
struct StudioDownloadConfirmationTests {
    @Test("a staging warning identifies only the affected job inside the library")
    func stagingRecovery() throws {
        var job = try makeCancelledJob()
        #expect(job.stagingRecoveryPath == nil)
        job.state = .failed
        job.verificationState = .failed
        job.failureCode = "stagingChanged"
        job.failureMessage = "File changed"
        try job.validate()
        #expect(StudioDownloadEvidence(job) == .failed)
        #expect(job.stagingRecoveryPath == "Support/Downloads/jobs/\(job.id.uuidString).part")
        job.stagingRelativePath = "downloads/\(job.id.uuidString.lowercased()).partial"
        try job.validate()
        #expect(job.stagingRecoveryPath == "Support/Downloads/" + job.stagingRelativePath)
        job.failureCode = "checksumMismatch"
        #expect(job.stagingRecoveryPath == nil)
        job.failureCode = "stagingChanged"
        job.stagingRelativePath = "jobs/\(UUID().uuidString).part"
        #expect(job.stagingRecoveryPath == nil)
        job.stagingRelativePath = "../outside.part"
        #expect(job.stagingRecoveryPath == nil)
    }

    @Test("spoken transfer progress waits for the last byte, even on very large downloads")
    func progressAnnouncement() throws {
        var job = try makeCancelledJob()
        job.expectedByteCount = .max
        #expect(job.progressAccessibilityValue == "0 percent")
        job.receivedByteCount = 1
        #expect(job.progressAccessibilityValue == "Less than 1 percent")
        job.receivedByteCount = .max - 1
        #expect(job.progressAccessibilityValue == "99 percent")
        job.receivedByteCount = .max
        #expect(job.progressAccessibilityValue == "100 percent")
        #expect(StudioDownloadEvidence(job) == .pending)
        job.expectedByteCount = 0
        #expect(job.progressAccessibilityValue == "Progress unavailable")
        job.expectedByteCount = 10
        job.receivedByteCount = -1
        #expect(job.progressAccessibilityValue == "Progress unavailable")
    }

    @Test("a partial or complete byte count does not promise a reusable or verified download")
    func verificationEvidence() throws {
        var job = try makeCancelledJob()
        job.completedAt = nil
        job.receivedByteCount = 4
        for state in [DownloadJobState.paused, .interrupted] {
            job.state = state
            for etag in [nil, "W/\"old\"", "\"v1\""] as [String?] {
                job.etag = etag
                #expect(StudioDownloadEvidence(job) == .partial)
            }
        }
        job.state = .downloading
        #expect(StudioDownloadEvidence(job) == .pending)
        job.receivedByteCount = job.expectedByteCount
        for state in [DownloadJobState.verifying, .interrupted] {
            job.state = state
            #expect(StudioDownloadEvidence(job) == .pending)
        }
        job.verificationState = .failed
        #expect(StudioDownloadEvidence(job) == .failed)
        job.verificationState = .verified
        #expect(StudioDownloadEvidence(job) == .failed)
        job.actualSHA256 = job.expectedSHA256
        #expect(StudioDownloadEvidence(job) == .verified)
        job.state = .queued
        job.receivedByteCount = 0
        #expect(StudioDownloadEvidence(job) == .pending)
    }

    @Test("a retry that retained an ISO needs a fresh removal confirmation")
    func changedJob() throws {
        let cancelled = try makeCancelledJob()
        var completed = cancelled
        completed.state = .completed
        completed.verificationState = .verified
        completed.actualSHA256 = completed.expectedSHA256
        completed.receivedByteCount = completed.expectedByteCount
        completed.completedRelativePath = "completed/\(completed.id.uuidString)/\(completed.filename)"
        try completed.validate()
        let listing = DownloadListing(revision: 12, jobs: [completed])
        #expect(listing.controlRequest(for: cancelled, action: .removeHistory, keepReusablePartial: false) == nil)
        #expect(DownloadListing().controlRequest(for: completed, action: .removeHistory, keepReusablePartial: false) == nil)

        let confirmed = try #require(listing.controlRequest(
            for: completed, action: .removeHistory, keepReusablePartial: false
        ))
        try confirmed.validate()
        #expect(confirmed.jobID == completed.id)
        #expect(confirmed.action == .removeHistory)
        #expect(confirmed.expectedRevision == 12)
    }

    @Test("normal controls still tolerate transfer progress within one revision")
    func activeTransfer() throws {
        var transferring = try makeCancelledJob()
        transferring.state = .downloading
        transferring.completedAt = nil
        var current = transferring
        current.receivedByteCount = 1
        try current.validate()
        let listing = DownloadListing(revision: 7, jobs: [current])
        #expect(listing.controlRequest(for: current, action: .removeHistory, keepReusablePartial: false) == nil)
        let cancel = try #require(listing.controlRequest(
            for: transferring, action: .cancel, keepReusablePartial: true
        ))
        try cancel.validate()
        #expect(cancel.jobID == transferring.id)
        #expect(cancel.keepReusablePartial)
        #expect(cancel.expectedRevision == 7)
    }

    private func makeCancelledJob() throws -> DownloadJob {
        let id = UUID()
        let now = Date(timeIntervalSince1970: 100)
        let job = DownloadJob(
            id: id, providerID: "org.example.provider", providerVersion: SemanticVersion("1.0.0")!,
            providerManifestSHA256: String(repeating: "a", count: 64), artifactID: "recovery",
            artifactDisplayName: "Recovery", filename: "recovery.iso", destinationMode: .downloadOnly,
            automaticallyImport: false, state: .cancelled, expectedByteCount: 10,
            expectedSHA256: String(repeating: "b", count: 64), stagingRelativePath: "jobs/\(id.uuidString).part",
            createdAt: now, updatedAt: now, completedAt: now
        )
        try job.validate()
        return job
    }
}

@Suite("Download catalog freshness")
struct StudioDownloadFreshnessTests {
    @Test("a regressed catalog preserves the last snapshot and reports a stale read until recovery")
    func regressedRevision() throws {
        let provider = try DownloadProviderManifest.verifiedBuiltInUbuntu()
        let accepted = DownloadListing(
            revision: 8, providers: [provider.manifest],
            providerManifestSHA256: [provider.manifest.providerID: provider.manifestSHA256]
        )
        try accepted.validate()
        var state = StudioLoadableState(value: DownloadListing())
        state.finishDownloadRefresh(accepted)
        state.beginLoading()
        state.finishDownloadRefresh(DownloadListing())

        #expect(state.phase == .idle)
        #expect(state.revision == 8)
        #expect(state.value == accepted)
        #expect(state.freshness == .stale)
        #expect(state.failure?.message.contains("Refresh") == true)

        state.beginLoading()
        state.cancelLoading()
        #expect(state.failure != nil)
        state.finishDownloadRefresh(accepted)
        #expect(state.failure == nil)
        #expect(state.freshness == .current)
    }
}
