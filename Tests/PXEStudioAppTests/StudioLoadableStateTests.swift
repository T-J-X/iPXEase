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
