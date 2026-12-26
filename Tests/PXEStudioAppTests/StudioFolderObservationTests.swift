import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Folder settings and bounded browsing", .timeLimit(.minutes(1)))
@MainActor
struct StudioFolderObservationTests {
    @Test("draft editing and Cancel perform no durable write or scan")
    func editsAreLocal() async throws {
        try await withFolderUIFixture { fixture in
            var draft = StudioFolderSourceDraft(source: fixture.source)
            draft.isRecursive = true
            draft.includeText = "*.iso\nserver*.iso"
            #expect(draft.hasChanges)
            #expect(fixture.service.upsertedLibrarySources.isEmpty)
            #expect(fixture.probe.reloads == 0)
            draft = StudioFolderSourceDraft(source: fixture.source)
            #expect(!draft.hasChanges)
            #expect(fixture.service.upsertedLibrarySources.isEmpty)
            #expect(fixture.service.committedLibrarySourceScans.isEmpty)
        }
    }

    @Test("Apply validates and submits one exact materialized source then reloads observation")
    func applyOneAtomicSource() async throws {
        try await withFolderUIFixture { fixture in
            var draft = StudioFolderSourceDraft(source: fixture.source)
            draft.name = "Reviewed folder"
            draft.isRecursive = true
            draft.excludeText = "scratch*.iso"
            let expected = try draft.materialized(current: fixture.source, at: folderUITime)
            let saved = try await fixture.model.applyFolderSourceDraft(draft)
            #expect(fixture.service.upsertedLibrarySources == [expected])
            #expect(saved.revision == 2)
            #expect(fixture.probe.reloads == 1)
            #expect(fixture.service.committedLibrarySourceScans.isEmpty)
            #expect(fixture.service.startCalls == 0)
            #expect(fixture.probe.refreshRequests.isEmpty)
        }
    }

    @Test("background metadata revisions rebase without changing bookmarks or losing operator edits")
    func observationRevisionRebase() throws {
        let source = folderUISource()
        var draft = StudioFolderSourceDraft(source: source)
        draft.isRecursive = true
        var current = source
        current.revision = 9
        current.lastScanSucceededAt = folderUITime
        current.availability = .available
        let materialized = try draft.materialized(current: current, at: folderUITime)
        #expect(materialized.revision == 9)
        #expect(materialized.bookmarkData == source.bookmarkData)
        #expect(materialized.bookmarkSHA256 == source.bookmarkSHA256)
        #expect(materialized.createdAt == source.createdAt)
        #expect(materialized.lastScanSucceededAt == folderUITime)
        #expect(materialized.isRecursive)
        #expect(draft.hasChanges)
    }

    @Test("a changed saved configuration or invalid patterns fail before Save and do not reopen watchers")
    func staleOrInvalidDraft() async throws {
        try await withFolderUIFixture { fixture in
            var draft = StudioFolderSourceDraft(source: fixture.source)
            draft.name = "Unsaved edit"
            var changed = fixture.source
            changed.isRecursive = true
            changed.revision += 1
            fixture.model.librarySources = [changed]
            await #expect(throws: LibrarySourceContractError.self) { try await fixture.model.applyFolderSourceDraft(draft) }
            draft = StudioFolderSourceDraft(source: changed)
            draft.includeText = "folder/*.iso"
            await #expect(throws: LibrarySourceContractError.self) { try await fixture.model.applyFolderSourceDraft(draft) }
            #expect(fixture.service.upsertedLibrarySources.isEmpty)
            #expect(fixture.probe.reloads == 0)
        }
    }

    @Test("a changed volume authority pin is rejected rather than rebased as observation metadata")
    func changedVolumePinRequiresReview() throws {
        let source = folderUISource()
        var draft = StudioFolderSourceDraft(source: source)
        draft.isRecursive = true
        var current = source
        current.revision += 1
        current.volumeIdentifierHint = "replacement-volume"
        #expect(!draft.savedConfigurationMatches(current))
        #expect(throws: LibrarySourceContractError.self) { try draft.materialized(current: current, at: folderUITime) }
    }

    @Test("failed Apply retains the committed listing and the submitted draft")
    func failedApplyPreservesDraft() async throws {
        try await withFolderUIFixture { fixture in
            fixture.service.librarySourceUpsertHandler = { _ in throw FolderUITestFailure.denied }
            var draft = StudioFolderSourceDraft(source: fixture.source)
            draft.name = "Keep this unsaved edit"
            let before = draft
            await #expect(throws: FolderUITestFailure.self) { try await fixture.model.applyFolderSourceDraft(draft) }
            #expect(draft == before)
            #expect(fixture.model.librarySources == [fixture.source])
            #expect(fixture.probe.reloads == 0)
        }
    }

    @Test("query/request/source/revision fences discard late success and late failure")
    func latePageReceipts() {
        let source = folderUISource()
        var window = StudioFolderPageWindow()
        let old = window.first(sourceID: source.id, revision: 1, query: "old")
        let current = window.first(sourceID: source.id, revision: 1, query: "new")
        let didAcceptOldPage = window.accept(folderUIPage(old), for: old)
        #expect(!didAcceptOldPage)
        #expect(window.page == nil && window.isLoading)
        let didRecordOldFailure = window.fail("late failure", for: old)
        #expect(!didRecordOldFailure)
        let didAcceptCurrentPage = window.accept(folderUIPage(current), for: current)
        #expect(didAcceptCurrentPage)
        #expect(window.query == "new")
        #expect(!window.isLoading)
        let changed = window.first(sourceID: source.id, revision: 2, query: "new")
        let didAcceptChangedPage = window.accept(folderUIPage(current), for: changed)
        #expect(!didAcceptChangedPage)
        #expect(window.page?.sourceRevision == 1)
        #expect(window.failure != nil)
    }

    @Test("failed first requests retain rows but cannot navigate another source or query")
    func failedFirstCannotAdoptRetainedNavigation() throws {
        let source = folderUISource()
        var window = StudioFolderPageWindow()
        let first = window.first(sourceID: source.id, revision: 1, query: "original")
        let didAcceptFirstPage = window.accept(folderUIPage(first, nextIndex: 1), for: first)
        #expect(didAcceptFirstPage)
        let nextCandidate = window.next()
        let next = try #require(nextCandidate)
        let didAcceptNextPage = window.accept(folderUIPage(next, nextIndex: 2), for: next)
        #expect(didAcceptNextPage)
        let retained = window.page
        let otherSource = window.first(sourceID: UUID(), revision: 1, query: "original")
        let didRecordOtherSourceFailure = window.fail("other folder is offline", for: otherSource)
        #expect(didRecordOtherSourceFailure)
        #expect(window.page == retained)
        #expect(!window.isCurrentContext && !window.canGoNext && !window.canGoPrevious)
        let unavailableNext = window.next()
        let unavailablePrevious = window.previous()
        #expect(unavailableNext == nil && unavailablePrevious == nil)
        let otherQuery = window.first(sourceID: source.id, revision: 1, query: "new search")
        let didRecordOtherQueryFailure = window.fail("search could not load", for: otherQuery)
        #expect(didRecordOtherQueryFailure)
        #expect(window.page == retained)
        #expect(!window.isCurrentContext && !window.canGoNext && !window.canGoPrevious)
        let retryCandidate = window.retry()
        let retry = try #require(retryCandidate)
        let didAcceptRetryPage = window.accept(folderUIPage(retry, nextIndex: 1), for: retry)
        #expect(didAcceptRetryPage)
        #expect(window.query == "new search" && window.pageNumber == 1)
        #expect(window.isCurrentContext && window.canGoNext && !window.canGoPrevious)
    }

    @Test("page navigation retains one image page and at most 32 earlier cursors")
    func boundedPageNavigation() throws {
        let source = folderUISource()
        var window = StudioFolderPageWindow()
        let first = window.first(sourceID: source.id, revision: 1)
        let didAcceptFirstPage = window.accept(folderUIPage(first, nextIndex: 1), for: first)
        #expect(didAcceptFirstPage)
        for index in 1...100 {
            let requestCandidate = window.next()
            let request = try #require(requestCandidate)
            let didAcceptRequestPage = window.accept(folderUIPage(request, nextIndex: index + 1), for: request)
            #expect(didAcceptRequestPage)
            #expect(window.previousCursors.count <= 32)
            #expect(window.page?.images.count == 1)
        }
        #expect(window.pageNumber == 101)
        for _ in 0..<32 {
            let requestCandidate = window.previous()
            let request = try #require(requestCandidate)
            let didAcceptRequestPage = window.accept(folderUIPage(request), for: request)
            #expect(didAcceptRequestPage)
        }
        #expect(!window.canGoPrevious)
        #expect(window.pageNumber == 69)
        let reset = window.first(sourceID: source.id, revision: 1)
        let didAcceptResetPage = window.accept(folderUIPage(reset), for: reset)
        #expect(didAcceptResetPage)
        #expect(window.previousCursors.isEmpty)
        #expect(window.pageNumber == 1)
    }

    @Test("failed navigation retains the committed page; retry commits navigation only once")
    func retryRetainsCommittedPage() throws {
        let source = folderUISource()
        var window = StudioFolderPageWindow()
        let first = window.first(sourceID: source.id, revision: 1)
        let didAcceptFirstPage = window.accept(folderUIPage(first, nextIndex: 1), for: first)
        #expect(didAcceptFirstPage)
        let prior = window.page
        let nextCandidate = window.next()
        let next = try #require(nextCandidate)
        let didRecordNextFailure = window.fail("temporary read failure", for: next)
        #expect(didRecordNextFailure)
        #expect(window.page == prior && window.pageNumber == 1)
        let retryCandidate = window.retry()
        let retry = try #require(retryCandidate)
        let didAcceptRetryPage = window.accept(folderUIPage(retry, nextIndex: 2), for: retry)
        #expect(didAcceptRetryPage)
        #expect(window.pageNumber == 2)
        #expect(window.previousCursors.count == 1)
    }

    @Test("physical page reads serialize and a cancelled late read cannot replace the current query")
    func physicalPageReadRetention() async throws {
        try await withFolderUIFixture { fixture in
            fixture.probe.holdPages = [1]
            fixture.model.browseFolderSource(fixture.source.id, query: "old")
            try await folderUIWait { fixture.probe.pageRequests.count == 1 }
            fixture.model.browseFolderSource(fixture.source.id, query: "new")
            try await Task.sleep(for: .milliseconds(25))
            #expect(fixture.probe.pageRequests.count == 1)
            fixture.probe.releasePage(1)
            try await folderUIWait { fixture.model.folderPageWindow.query == "new" && !fixture.model.folderPageWindow.isLoading }
            #expect(fixture.probe.pageRequests.count == 2)
            #expect(fixture.probe.maximumPageReads == 1)
        }
    }

    @Test("First page after a failed new search retains the requested search intent")
    func firstPageKeepsFailedSearchIntent() async throws {
        try await withFolderUIFixture { fixture in
            fixture.model.browseFolderSource(fixture.source.id, query: "prior search")
            try await folderUIWait { !fixture.model.folderPageWindow.isLoading && fixture.probe.pageRequests.count == 1 }
            fixture.probe.failedPages = [2]
            fixture.model.browseFolderSource(fixture.source.id, query: "requested search")
            try await folderUIWait { fixture.model.folderPageWindow.failure != nil }
            #expect(fixture.model.folderPageWindow.query == "prior search")
            #expect(fixture.model.folderPageWindow.request?.query == "requested search")
            fixture.model.firstFolderPage()
            try await folderUIWait { !fixture.model.folderPageWindow.isLoading && fixture.probe.pageRequests.count == 3 }
            #expect(fixture.probe.pageRequests.last?.query == "requested search")
            #expect(fixture.model.folderPageWindow.query == "requested search")
            #expect(fixture.model.folderPageWindow.pageNumber == 1)
        }
    }

    @Test("a committed revision change fences retained navigation while watcher reload is held")
    func commitFencesOldPageDuringReload() async throws {
        try await withFolderUIFixture { fixture in
            fixture.probe.pageNextIndices[1] = 1
            fixture.model.browseFolderSource(fixture.source.id, query: "retained search")
            try await folderUIWait { fixture.model.canGoNextFolderPage }
            fixture.probe.holdReload = true
            var draft = StudioFolderSourceDraft(source: fixture.source)
            draft.isRecursive = true
            var finished = false
            var savedResult: Result<StudioLibrarySource, any Error>?
            let save = Task { @MainActor in
                do { savedResult = .success(try await fixture.model.applyFolderSourceDraft(draft)) }
                catch { savedResult = .failure(error) }
                finished = true
            }
            defer { fixture.probe.releaseAll(); save.cancel() }
            try await folderUIWait { fixture.probe.reloads == 1 }
            #expect(fixture.model.librarySources.first?.revision == 2)
            #expect(fixture.model.folderPageWindow.page?.sourceRevision == 1)
            #expect(!fixture.model.folderPageMatchesCommittedSource)
            #expect(!fixture.model.canGoNextFolderPage && !fixture.model.canGoPreviousFolderPage)
            fixture.model.nextFolderPage()
            fixture.model.previousFolderPage()
            #expect(fixture.probe.pageRequests.count == 1)
            fixture.model.retryFolderPage()
            try await folderUIWait { fixture.probe.pageRequests.count == 2 && !fixture.model.folderPageWindow.isLoading }
            #expect(fixture.probe.pageRequests.last?.sourceRevision == 2)
            #expect(fixture.probe.pageRequests.last?.query == "retained search")
            fixture.probe.releaseReload()
            try await folderUIWait { finished }
            let saved = try #require(savedResult).get()
            #expect(saved.revision == 2)
        }
    }

    @Test("manual refresh and Cancel carry saved revision and actual generation without legacy scan commits")
    func manualRequestAndCancelBinding() async throws {
        try await withFolderUIFixture { fixture in
            let generation = UUID()
            fixture.probe.statuses = [.init(sourceID: fixture.source.id, sourceRevision: fixture.source.revision,
                phase: .scanning, generationID: generation)]
            await fixture.model.refreshFolderObservationStatus()
            fixture.model.scanLibrarySource(fixture.source.id)
            try await folderUIWait { fixture.probe.refreshRequests.count == 1 && !fixture.model.isScanningLibrarySource }
            fixture.model.cancelFolderSourceScan(fixture.source.id)
            try await folderUIWait { fixture.probe.cancelRequests.count == 1 }
            #expect(fixture.probe.refreshRequests[0].revision == 1)
            #expect(fixture.probe.refreshRequests[0].oneTime == nil)
            #expect(fixture.probe.cancelRequests[0].revision == 1)
            #expect(fixture.probe.cancelRequests[0].generationID == generation)
            #expect(fixture.service.committedLibrarySourceScans.isEmpty)
            #expect(fixture.service.startCalls == 0)
        }
    }

    @Test("explicit picker replacement binds AskEveryTime to the saved receipt revision")
    func pickerGrantUsesSavedRevision() async throws {
        try await withFolderUIFixture { fixture in
            var prior = fixture.source
            prior.accessPolicy = .askEveryTime
            prior.revision = 4
            fixture.model.librarySources = [prior]
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("IPXease-picker-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            fixture.model.upsertLibrarySource(from: folder, replacing: prior.id)
            try await folderUIWait { fixture.probe.refreshRequests.count == 1 && !fixture.model.isScanningLibrarySource }
            let request = fixture.probe.refreshRequests[0]
            #expect(request.sourceID == prior.id && request.revision == 5)
            let grant = try #require(request.oneTime)
            #expect(grant.sourceRevision == 5)
            #expect(grant.bookmarkSHA256 == fixture.service.upsertedLibrarySources[0].bookmarkSHA256)
            #expect(fixture.probe.reloads == 1)
            #expect(fixture.service.committedLibrarySourceScans.isEmpty)
        }
    }

    @Test("a slow save does not renew the original five-minute explicit picker permission")
    func pickerFreshnessIsCapturedAtHandoff() async throws {
        let clock = FolderUIClock(time: folderUITime)
        try await withFolderUIFixture(clock: clock) { fixture in
            var prior = fixture.source
            prior.accessPolicy = .askEveryTime
            fixture.model.librarySources = [prior]
            fixture.service.librarySourceUpsertHandler = { incoming in
                clock.advance(600)
                var saved = incoming
                saved.revision += 1
                return .init(sources: [saved], discoveredImages: [])
            }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("IPXease-slow-picker-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            fixture.model.upsertLibrarySource(from: folder, replacing: prior.id)
            try await folderUIWait { fixture.probe.refreshRequests.count == 1 && !fixture.model.isScanningLibrarySource }
            let grant = try #require(fixture.probe.refreshRequests[0].oneTime)
            let saved = try #require(fixture.model.librarySources.first)
            #expect(grant.grantedAt == folderUITime)
            #expect(grant.sourceRevision == saved.revision)
            #expect(throws: LibrarySourceContractError.self) { try grant.requireMatches(saved.asCore(), now: clock.now()) }
        }
    }

    @Test("volume changes during desired sleep cannot reopen workers before wake")
    func volumeEventsRemainSuspended() async throws {
        try await withFolderUIFixture { fixture in
            fixture.model.startFolderObservation()
            try await folderUIWait { fixture.probe.starts == 1 }
            fixture.model.handleSystemSleep()
            try await folderUIWait { fixture.probe.suspends == 1 }
            fixture.model.refreshFolderObservationForVolumeChange()
            fixture.model.refreshFolderObservationForVolumeChange()
            try await Task.sleep(for: .milliseconds(25))
            #expect(fixture.probe.reloads == 0)
            fixture.model.handleSystemWake()
            try await folderUIWait { fixture.probe.reloads == 1 }
            #expect(fixture.service.startCalls == 0)
        }
    }

    @Test("late lifecycle completion and direct requests cannot create new page reads during quit")
    func quitFencesLatePageWork() async throws {
        try await withFolderUIFixture { fixture in
            fixture.model.browseFolderSource(fixture.source.id)
            try await folderUIWait { !fixture.model.folderPageWindow.isLoading && fixture.model.folderPageWindow.page != nil }
            fixture.probe.holdStart = true
            fixture.model.startFolderObservation()
            try await folderUIWait { fixture.probe.starts == 1 }
            fixture.probe.statuses = [.init(sourceID: fixture.source.id, sourceRevision: 2, phase: .idle)]
            var replacement = fixture.source
            replacement.revision = 2
            fixture.service.librarySourceListingResults = [.success(.init(sources: [replacement], discoveredImages: []))]
            let quit = FolderUITerminationWaiter(model: fixture.model)
            defer { fixture.probe.releaseAll(); quit.cancel() }
            do {
                try await Task.sleep(for: .milliseconds(25))
                fixture.model.browseFolderSource(fixture.source.id, query: "late request")
                fixture.probe.releaseStart()
                #expect(try await quit.wait())
                #expect(fixture.probe.pageRequests.count == 1)
                #expect(fixture.service.listLibrarySourcesCalls == 0)
                #expect(fixture.probe.stops == 1)
            } catch {
                fixture.probe.releaseAll()
                quit.cancel()
                throw error
            }
        }
    }

    @Test("quit retains a cancelled physical page read until the worker has actually returned")
    func quitJoinsPhysicalPageRead() async throws {
        try await withFolderUIFixture { fixture in
            fixture.probe.holdPages = [1]
            fixture.model.browseFolderSource(fixture.source.id)
            try await folderUIWait { fixture.probe.pageRequests.count == 1 }
            let quit = FolderUITerminationWaiter(model: fixture.model)
            defer { fixture.probe.releaseAll(); quit.cancel() }
            do {
                try await Task.sleep(for: .milliseconds(25))
                #expect(fixture.probe.stops == 0)
                fixture.model.browseFolderSource(fixture.source.id, query: "after quit")
                #expect(fixture.probe.pageRequests.count == 1)
                fixture.probe.releasePage(1)
                #expect(try await quit.wait())
                #expect(fixture.probe.stops == 1)
                #expect(fixture.model.folderPageWindow.page == nil)
            } catch {
                fixture.probe.releaseAll()
                quit.cancel()
                throw error
            }
        }
    }

    @Test("picker completion after quit cannot admit its one-time scan")
    func quitFencesDelayedPickerAdmission() async throws {
        try await withFolderUIFixture { fixture in
            var prior = fixture.source
            prior.accessPolicy = .askEveryTime
            fixture.model.librarySources = [prior]
            fixture.probe.holdReload = true
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("IPXease-quitting-picker-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            fixture.model.upsertLibrarySource(from: folder, replacing: prior.id)
            try await folderUIWait { fixture.probe.reloads == 1 }
            let quit = FolderUITerminationWaiter(model: fixture.model)
            defer { fixture.probe.releaseAll(); quit.cancel() }
            do {
                try await Task.sleep(for: .milliseconds(25))
                fixture.probe.releaseReload()
                #expect(try await quit.wait())
                try await folderUIWait { !fixture.model.isScanningLibrarySource }
                #expect(fixture.probe.refreshRequests.isEmpty)
                #expect(fixture.probe.stops == 1)
            } catch {
                fixture.probe.releaseAll()
                quit.cancel()
                throw error
            }
        }
    }

    @Test("sleep completion precedes wake reload and watcher startup never starts PXE")
    func lifecycleSerializesPhysicalSuspend() async throws {
        try await withFolderUIFixture { fixture in
            fixture.model.startFolderObservation()
            try await folderUIWait { fixture.probe.starts == 1 }
            fixture.probe.holdSuspend = true
            fixture.model.handleSystemSleep()
            try await folderUIWait { fixture.probe.suspends == 1 }
            fixture.model.handleSystemWake()
            try await Task.sleep(for: .milliseconds(25))
            #expect(fixture.probe.reloads == 0)
            fixture.probe.releaseSuspend()
            try await folderUIWait { fixture.probe.reloads == 1 }
            #expect(fixture.service.startCalls == 0)
            #expect(fixture.service.gemmaImageIdentificationRequests.isEmpty)
        }
    }
}

private let folderUITime = Date(timeIntervalSince1970: 1_790_760_000)
private enum FolderUITestFailure: Error { case denied, waitTimedOut }
private func folderUISource() -> StudioLibrarySource {
    StudioLibrarySource(core: PXECore.LibrarySource(name: "Saved folder", bookmarkData: Data("read-only-grant".utf8),
        folderDisplayHint: "Selected folder", createdAt: folderUITime, updatedAt: folderUITime))
}
private func folderUIPage(_ request: StudioFolderPageRequest, nextIndex: Int? = nil) -> FolderObservationPage {
    let image = DiscoveredLibraryImage(id: UUID(), sourceID: request.sourceID, relativePath: "file.iso", filename: "file.iso",
        byteCount: 100, modificationDate: folderUITime, discoveredAt: folderUITime)
    let next = nextIndex.map { FolderObservationPageCursor(sourceID: request.sourceID, sourceRevision: request.sourceRevision,
        query: request.query, relativePath: "file-\($0).iso", observationID: UUID(), isMissing: false) }
    return .init(sourceID: request.sourceID, sourceRevision: request.sourceRevision, images: [image], totalCount: 102, nextCursor: next)
}
@MainActor
private func folderUIWait(_ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    while ContinuousClock.now < deadline {
        if condition() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
    throw FolderUITestFailure.waitTimedOut
}
@MainActor
private struct FolderUIFixture {
    let source: StudioLibrarySource
    let service: StudioServiceStub
    let probe: FolderUIServiceProbe
    let model: StudioAppModel
}
@MainActor
private func withFolderUIFixture(clock: FolderUIClock? = nil, _ body: (FolderUIFixture) async throws -> Void) async throws {
    let service = StudioServiceStub()
    service.requiresEnabledHelper = false
    let source = folderUISource()
    service.librarySourceUpsertHandler = { incoming in
        var saved = incoming
        saved.revision += 1
        return .init(sources: [saved], discoveredImages: [])
    }
    let probe = FolderUIServiceProbe()
    let model = StudioAppModel(service: service, folderObservationService: probe, currentDate: { clock?.now() ?? folderUITime })
    model.librarySources = [source]
    let fixture = FolderUIFixture(source: source, service: service, probe: probe, model: model)
    do {
        try await body(fixture)
    } catch {
        let original = error
        // Teardown has its own bounded completion wait even when production
        // cancellation/drain is broken; a cooperative suite timeout is not enough.
        do { try await folderUIStop(model: model, probe: probe) }
        catch { Issue.record("Folder fixture teardown failed: \(error)") }
        throw original
    }
    try await folderUIStop(model: model, probe: probe)
}

@MainActor
private func folderUIStop(model: StudioAppModel, probe: FolderUIServiceProbe) async throws {
    probe.releaseAll()
    let stop = FolderUITerminationWaiter(model: model)
    defer { probe.releaseAll(); stop.cancel() }
    _ = try await stop.wait()
}

/// Poll an owned completion latch, never await an unstructured task value that
/// could be trapped behind a deliberately uncooperative physical fixture.
@MainActor
private final class FolderUITerminationWaiter {
    private var operation: Task<Void, Never>?
    private(set) var result: Bool?
    init(model: StudioAppModel) {
        operation = Task { @MainActor [weak self] in
            let result = await model.stopForApplicationTermination()
            self?.result = result
        }
    }
    func wait() async throws -> Bool {
        try await folderUIWait { result != nil }
        guard let result else { throw FolderUITestFailure.waitTimedOut }
        return result
    }
    func cancel() { operation?.cancel() }
}

@MainActor
private final class FolderUIServiceProbe: StudioFolderReconciliationServicing {
    struct Refresh { let sourceID: UUID; let revision: UInt64; let oneTime: FolderOneTimeAuthorization? }
    struct Cancel { let sourceID: UUID; let revision: UInt64; let generationID: UUID }
    var starts = 0
    var reloads = 0
    var suspends = 0
    var stops = 0
    var statuses: [FolderSourceReconciliationStatus] = []
    var refreshRequests: [Refresh] = []
    var cancelRequests: [Cancel] = []
    var pageRequests: [StudioFolderPageRequest] = []
    var holdPages: Set<Int> = []
    var failedPages: Set<Int> = []
    var pageNextIndices: [Int: Int] = [:]
    var holdSuspend = false
    var holdStart = false
    var holdReload = false
    private var pageWaiters: [Int: CheckedContinuation<Void, Never>] = [:]
    private var suspendWaiter: CheckedContinuation<Void, Never>?
    private var startWaiter: CheckedContinuation<Void, Never>?
    private var reloadWaiter: CheckedContinuation<Void, Never>?
    private var activePageReads = 0
    private(set) var maximumPageReads = 0
    func startFolderObservation() async throws {
        starts += 1
        if holdStart { await withCheckedContinuation { startWaiter = $0 } }
    }
    func reloadCommittedFolderSources() async throws {
        reloads += 1
        if holdReload { await withCheckedContinuation { reloadWaiter = $0 } }
    }
    func suspendFolderObservation() async {
        suspends += 1
        if holdSuspend { await withCheckedContinuation { suspendWaiter = $0 } }
    }
    func stopFolderObservation() async { stops += 1 }
    func folderObservationStatuses() async -> [FolderSourceReconciliationStatus] { statuses }
    func refreshFolderSource(sourceID: UUID, revision: UInt64, oneTime: FolderOneTimeAuthorization?) async throws -> FolderReconciliationRequestReceipt {
        refreshRequests.append(.init(sourceID: sourceID, revision: revision, oneTime: oneTime))
        return .init(sourceID: sourceID, sourceRevision: revision, generationID: oneTime?.generationID ?? UUID(), disposition: .scheduled)
    }
    func cancelFolderSource(sourceID: UUID, revision: UInt64, generationID: UUID) async -> Bool {
        cancelRequests.append(.init(sourceID: sourceID, revision: revision, generationID: generationID))
        return true
    }
    func folderObservationPage(sourceID: UUID, revision: UInt64, cursor: FolderObservationPageCursor?, query: String, limit: Int) async throws -> FolderObservationPage {
        let request = StudioFolderPageRequest(id: UUID(), sourceID: sourceID, sourceRevision: revision, query: query, cursor: cursor, navigation: .first)
        pageRequests.append(request)
        activePageReads += 1
        maximumPageReads = max(maximumPageReads, activePageReads)
        defer { activePageReads -= 1 }
        let index = pageRequests.count
        if holdPages.contains(index) { await withCheckedContinuation { pageWaiters[index] = $0 } }
        if failedPages.contains(index) { throw FolderUITestFailure.denied }
        return folderUIPage(request, nextIndex: pageNextIndices[index])
    }
    func releasePage(_ index: Int) { pageWaiters.removeValue(forKey: index)?.resume() }
    func releaseStart() { startWaiter?.resume(); startWaiter = nil; holdStart = false }
    func releaseReload() { reloadWaiter?.resume(); reloadWaiter = nil; holdReload = false }
    func releaseSuspend() { suspendWaiter?.resume(); suspendWaiter = nil; holdSuspend = false }
    func releaseAll() {
        holdPages.removeAll()
        let continuations = Array(pageWaiters.values)
        pageWaiters.removeAll()
        for continuation in continuations { continuation.resume() }
        releaseStart()
        releaseReload()
        releaseSuspend()
    }
}

/// Locked synchronous time injection lets a delayed Save advance wall time
/// without violating the model's @Sendable clock contract.
private final class FolderUIClock: @unchecked Sendable {
    private let lock = NSLock()
    private var time: Date
    init(time: Date) { self.time = time }
    func now() -> Date { lock.withLock { time } }
    func advance(_ seconds: TimeInterval) { lock.withLock { time = time.addingTimeInterval(seconds) } }
}
