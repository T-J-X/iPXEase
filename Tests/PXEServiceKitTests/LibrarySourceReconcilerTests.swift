import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Owned folder observation lifecycle", .timeLimit(.minutes(1)))
struct LibrarySourceReconcilerTests {
    @Test("sources serialize physical scans and pages publish only on completion")
    func singleWorkerAndAtomicity() async throws {
        try await withWatchFixture(sourceCount: 2) { fixture in
            try await fixture.reconciler.start()
            try await watchWait { await fixture.scanner.starts().count == 1 }
            let first = try #require(await fixture.scanner.starts().first)
            #expect(try await fixture.store.listLibrarySources().allSatisfy { $0.revision == 1 })
            await fixture.scanner.release(first.id)
            try await watchWait { await fixture.scanner.starts().count == 2 }
            let second = try #require(await fixture.scanner.starts().last)
            #expect(first.sourceID != second.sourceID)
            #expect(await fixture.scanner.maximumConcurrent() == 1)
            await fixture.scanner.release(second.id)
            try await watchWait { try await fixture.store.listLibrarySources().allSatisfy { $0.revision == 2 } }
            #expect(await fixture.scanner.maximumConcurrent() == 1)
        }
    }

    @Test("Cancel retains admission until an uncooperative physical worker exits")
    func cancellationKeepsPhysicalAdmission() async throws {
        try await withWatchFixture(sourceCount: 2) { fixture in
            try await fixture.reconciler.start()
            try await watchWait { await fixture.scanner.starts().count == 1 }
            let first = try #require(await fixture.scanner.starts().first)
            #expect(await fixture.reconciler.cancel(sourceID: first.sourceID, sourceRevision: 1, generationID: first.id))
            #expect(await fixture.reconciler.statuses().first { $0.sourceID == first.sourceID }?.phase == .cancelling)
            await #expect(throws: ServiceError.self) {
                try await fixture.reconciler.refresh(sourceID: first.sourceID, expectedRevision: 1)
            }
            try await Task.sleep(for: .milliseconds(50))
            #expect(await fixture.scanner.starts().count == 1)
            #expect(try await fixture.store.listLibrarySources().first { $0.id == first.sourceID }?.revision == 1)
            await fixture.scanner.release(first.id)
            try await watchWait { await fixture.scanner.starts().count == 2 }
            let receipt = try await fixture.reconciler.refresh(sourceID: first.sourceID, expectedRevision: 1)
            #expect(receipt.generationID != first.id)
            #expect(await fixture.reconciler.cancel(sourceID: first.sourceID, sourceRevision: 1, generationID: first.id) == false)
            #expect(await fixture.reconciler.statuses().first { $0.sourceID == first.sourceID }?.generationID == receipt.generationID)
        }
    }

    @Test("events during a traversal coalesce to one later generation and preserve the start cutoff")
    func coalescingAndCursorCutoff() async throws {
        try await withWatchFixture { fixture in
            try await fixture.reconciler.start()
            try await watchWait { await fixture.scanner.starts().count == 1 }
            let first = try #require(await fixture.scanner.starts().first)
            let session = try #require(await fixture.events.latest(sourceID: first.sourceID))
            for id in 2...400 { await session.emit(eventID: UInt64(id)) }
            #expect(await fixture.scanner.starts().count == 1)
            await fixture.scanner.release(first.id)
            try await watchWait { await fixture.scanner.starts().count == 2 }
            #expect(try await fixture.store.sourceReconciliationCheckpoint(sourceID: first.sourceID)?.receipt.processedThrough?.eventID == 1)
            let second = try #require(await fixture.scanner.starts().last)
            await fixture.scanner.release(second.id)
            try await watchWait { try await fixture.store.sourceReconciliationCheckpoint(sourceID: first.sourceID)?.receipt.processedThrough?.eventID == 400 }
            try await Task.sleep(for: .milliseconds(50))
            #expect(await fixture.scanner.starts().count == 2)
            #expect(await fixture.scanner.maximumConcurrent() == 1)
        }
    }

    @Test("manual refresh coalesces to the actual generation and stale cancellation is rejected")
    func typedCoalescingReceipt() async throws {
        try await withWatchFixture { fixture in
            try await fixture.reconciler.start()
            try await watchWait { await fixture.scanner.starts().count == 1 }
            let first = try #require(await fixture.scanner.starts().first)
            let receipt = try await fixture.reconciler.refresh(sourceID: first.sourceID, expectedRevision: 1)
            #expect(receipt.disposition == .coalesced)
            #expect(receipt.generationID == first.id)
            #expect(await fixture.reconciler.cancel(sourceID: first.sourceID, sourceRevision: 2, generationID: first.id) == false)
            await fixture.scanner.release(first.id)
            try await watchWait { await fixture.reconciler.statuses().first?.sourceRevision == 2 }
            let replacement = try await fixture.reconciler.refresh(sourceID: first.sourceID, expectedRevision: 2)
            #expect(replacement.generationID != first.id)
            #expect(await fixture.reconciler.cancel(sourceID: first.sourceID, sourceRevision: 1, generationID: first.id) == false)
        }
    }

    @Test("AskEveryTime stays passive at launch/status/page and consumes only one explicit generation")
    func explicitGrantOnly() async throws {
        try await withWatchFixture(accessPolicy: .askEveryTime) { fixture in
            let source = fixture.sources[0]
            try await fixture.reconciler.start()
            #expect(await fixture.reconciler.statuses().first?.phase == .authorizationRequired)
            _ = try await fixture.reconciler.observationPage(sourceID: source.id, revision: source.revision)
            #expect(await fixture.events.openCount() == 0)
            #expect(await fixture.scanner.starts().isEmpty)
            await #expect(throws: LibrarySourceAccessError.self) {
                try await fixture.reconciler.refresh(sourceID: source.id, expectedRevision: source.revision)
            }
            let grant = FolderOneTimeAuthorization(source: source, grantedAt: watchTime)
            let receipt = try await fixture.reconciler.refresh(sourceID: source.id, expectedRevision: source.revision, oneTimeAuthorization: grant)
            #expect(receipt.generationID == grant.generationID)
            try await watchWait { await fixture.scanner.starts().count == 1 }
            await fixture.scanner.release(grant.generationID)
            try await watchWait { await fixture.reconciler.statuses().first?.sourceRevision == 2 }
            #expect(await fixture.reconciler.statuses().first?.phase == .authorizationRequired)
            #expect(await fixture.events.openCount() == 0)
            await #expect(throws: LibrarySourceContractError.self) {
                try await fixture.reconciler.refresh(sourceID: source.id, expectedRevision: 2, oneTimeAuthorization: grant)
            }
            await fixture.reconciler.suspend()
            try await fixture.reconciler.start()
            #expect(await fixture.scanner.starts().count == 1)
            #expect(await fixture.events.openCount() == 0)
        }
    }

    @Test("released and disabled sources never resolve or scan automatically")
    func unavailableAuthorityStaysPassive() async throws {
        try await withWatchFixture(sourceCount: 2, released: true) { fixture in
            var disabled = fixture.sources[1]
            disabled.isEnabled = false
            try await fixture.store.upsertLibrarySource(disabled)
            try await fixture.reconciler.start()
            #expect(await fixture.events.openCount() == 0)
            #expect(await fixture.scanner.starts().isEmpty)
            let statuses = await fixture.reconciler.statuses()
            #expect(statuses.first { $0.sourceID == fixture.sources[0].id }?.phase == .authorizationRequired)
            #expect(statuses.first { $0.sourceID == disabled.id }?.phase == .disabled)
        }
    }

    @Test("sleep drains physical ownership; unchanged wake resumes history without an extra baseline")
    func sleepWakeHistoryAndStaleCallbacks() async throws {
        try await withWatchFixture { fixture in
            try await fixture.reconciler.start()
            try await watchWait { await fixture.scanner.starts().count == 1 }
            let first = try #require(await fixture.scanner.starts().first)
            await fixture.scanner.release(first.id)
            try await watchWait { await fixture.reconciler.statuses().first?.sourceRevision == 2 }
            let oldSession = try #require(await fixture.events.latest(sourceID: first.sourceID))
            await fixture.reconciler.suspend()
            #expect(oldSession.closedCount() == 1)
            try await fixture.reconciler.start()
            try await watchWait { await fixture.events.openCount() == 2 }
            try await watchWait { await fixture.reconciler.statuses().first?.phase == .idle }
            await oldSession.emit(eventID: 900)
            try await Task.sleep(for: .milliseconds(50))
            #expect(await fixture.scanner.starts().count == 1)
            let resumed = try #require(await fixture.events.latest(sourceID: first.sourceID))
            await resumed.emit(eventID: 901)
            try await watchWait { await fixture.scanner.starts().count == 2 }
        }
    }

    @Test("changed history and interrupted durable staging require a fresh root generation")
    func changedHistoryAndRestart() async throws {
        try await withWatchFixture { fixture in
            let source = fixture.sources[0]
            let interrupted = FolderScanGeneration(authority: try watchAuthority(source), processedThrough: nil, startedAt: watchTime)
            _ = try await fixture.store.beginSourceGeneration(interrupted)
            try await fixture.reconciler.start()
            try await watchWait { await fixture.scanner.starts().count == 1 }
            let first = try #require(await fixture.scanner.starts().first)
            #expect(first.id != interrupted.id)
            await fixture.scanner.release(first.id)
            try await watchWait { await fixture.reconciler.statuses().first?.sourceRevision == 2 }
            await fixture.reconciler.suspend()
            await fixture.events.replaceHistory()
            try await fixture.reconciler.start()
            try await watchWait { await fixture.scanner.starts().count == 2 }
        }
    }

    @Test("offline failure preserves observations and last success, then reconnect commits a new generation")
    func offlineAndReconnect() async throws {
        try await withWatchFixture { fixture in
            let source = fixture.sources[0]
            let old = watchImage(sourceID: source.id)
            try await fixture.store.commitLibrarySourceScan(.init(sourceID: source.id, startedAt: watchTime.addingTimeInterval(-10),
                completedAt: watchTime.addingTimeInterval(-10), outcome: .completed, availability: .available, images: [old]))
            await fixture.events.failNextOpen(.volumeMissing)
            try await fixture.reconciler.start()
            try await watchWait { await fixture.reconciler.statuses().first?.phase == .offline }
            let saved = try #require(try await fixture.store.listLibrarySources().first)
            #expect(saved.revision == 3)
            #expect(saved.lastScanSucceededAt == watchTime.addingTimeInterval(-10))
            let rows = try await fixture.store.listDiscoveredLibraryImages(sourceID: source.id)
            #expect(rows.count == 1)
            #expect(rows.first?.availability == .offline)
            #expect(try await fixture.store.sourceReconciliationCheckpoint(sourceID: source.id) == nil)
            _ = try await fixture.reconciler.refresh(sourceID: source.id, expectedRevision: 3)
            try await watchWait { await fixture.scanner.starts().count == 1 }
            let resumed = try #require(await fixture.scanner.starts().last)
            await fixture.scanner.release(resumed.id)
            try await watchWait { try await fixture.store.listLibrarySources().first?.revision == 4 }
            #expect(try await fixture.store.listDiscoveredLibraryImages(sourceID: source.id).first?.availability == .missing)
        }
    }

    @Test("dropped/root-change signals reopen safely and do not clear dirty demand")
    func rootChangeAndOverflow() async throws {
        try await withWatchFixture { fixture in
            try await fixture.reconciler.start()
            try await watchWait { await fixture.scanner.starts().count == 1 }
            let first = try #require(await fixture.scanner.starts().first)
            let session = try #require(await fixture.events.latest(sourceID: first.sourceID))
            await session.emit(eventID: 0, baseline: true, rootChanged: true)
            #expect(await fixture.reconciler.statuses().first?.phase == .cancelling)
            try await Task.sleep(for: .milliseconds(25))
            #expect(await fixture.scanner.starts().count == 1)
            await fixture.scanner.release(first.id)
            try await watchWait { await fixture.scanner.starts().count == 2 }
            #expect(session.closedCount() == 1)
            #expect(await fixture.events.openCount() == 2)
            #expect(try await fixture.store.listLibrarySources().first?.revision == 1)
        }
    }

    @Test("polling is truthful and scheduled only after physical completion")
    func unsupportedHistoryPolling() async throws {
        try await withWatchFixture(mode: .polling, polling: .milliseconds(25)) { fixture in
            try await fixture.reconciler.start()
            try await watchWait { await fixture.scanner.starts().count == 1 }
            #expect(await fixture.reconciler.statuses().first?.observationMode == .polling)
            try await Task.sleep(for: .milliseconds(80))
            #expect(await fixture.scanner.starts().count == 1)
            let first = try #require(await fixture.scanner.starts().first)
            await fixture.scanner.release(first.id)
            try await watchWait { await fixture.scanner.starts().count == 2 }
            #expect(await fixture.scanner.maximumConcurrent() == 1)
            #expect(try await fixture.store.sourceReconciliationCheckpoint(sourceID: first.sourceID)?.receipt.processedThrough == nil)
        }
    }

    @Test("mutation admission retry exhaustion is bounded and cannot publish false offline state")
    func boundedAdmissionFailure() async throws {
        try await withWatchFixture { fixture in
            await fixture.backend.rejectBegins(count: 100)
            try await fixture.reconciler.start()
            try await watchWait { await fixture.reconciler.statuses().first?.phase == .failed }
            #expect(await fixture.backend.beginAttempts() == 8)
            #expect(await fixture.scanner.starts().isEmpty)
            #expect(try await fixture.store.listLibrarySources().first?.revision == 1)
            #expect(try await fixture.store.listLibrarySources().first?.availability == .unknown)
            #expect(try await fixture.store.sourceReconciliationCheckpoint(sourceID: fixture.sources[0].id) == nil)
        }
    }

    @Test("configuration replacement drains old revision before scanning the committed new one")
    func committedConfigurationReload() async throws {
        try await withWatchFixture { fixture in
            try await fixture.reconciler.start()
            try await watchWait { await fixture.scanner.starts().count == 1 }
            let first = try #require(await fixture.scanner.starts().first)
            var source = fixture.sources[0]
            source.isRecursive = true
            try await fixture.store.upsertLibrarySource(source)
            let completion = WatchCompletionLatch()
            let reload = Task {
                do { try await fixture.reconciler.reloadCommittedSources(); await completion.complete() }
                catch { await completion.complete(error: error) }
            }
            do {
                try await watchWait { await fixture.reconciler.statuses().first?.phase == .cancelling }
                #expect(await fixture.scanner.starts().count == 1)
                await fixture.scanner.release(first.id)
                try await watchWait { await completion.isComplete() }
                try await completion.requireSuccess()
                reload.cancel()
                try await watchWait { await fixture.scanner.starts().count == 2 }
                #expect(await fixture.scanner.maximumConcurrent() == 1)
                #expect(await fixture.scanner.starts().last?.sourceRevision == 2)
                #expect(try await fixture.store.sourceReconciliationCheckpoint(sourceID: source.id) == nil)
            } catch {
                reload.cancel()
                await fixture.scanner.releaseAll()
                try? await watchWait { await completion.isComplete() }
                throw error
            }
        }
    }

    @Test("committed removal or released access drains the physical worker and rejects late callbacks", arguments: [true, false])
    func committedRemovalOrReleaseDrainsWorker(_ remove: Bool) async throws {
        try await withWatchFixture { fixture in
            let sourceID = fixture.sources[0].id
            await fixture.scanner.setImages([watchImage(sourceID: sourceID)], sourceID: sourceID)
            try await fixture.reconciler.start()
            try await watchWait { await fixture.scanner.starts().count == 1 }
            let first = try #require(await fixture.scanner.starts().first)
            let session = try #require(await fixture.events.latest(sourceID: sourceID))
            await fixture.scanner.release(first.id)
            try await watchWait { await fixture.reconciler.statuses().first?.sourceRevision == 2 }
            let observations = try await fixture.store.listDiscoveredLibraryImages(sourceID: sourceID)
            let checkpoint = try #require(try await fixture.store.sourceReconciliationCheckpoint(sourceID: sourceID))
            let next = try await fixture.reconciler.refresh(sourceID: sourceID, expectedRevision: 2)
            try await watchWait { await fixture.scanner.starts().count == 2 }
            if remove {
                #expect(try await fixture.store.removeLibrarySource(id: sourceID, expectedRevision: 2))
            } else {
                var source = try #require(try await fixture.store.listLibrarySources().first)
                source.isAccessReleased = true
                source.availability = .permissionDenied
                try await fixture.store.upsertLibrarySource(source)
            }
            let completion = WatchCompletionLatch()
            let reload = Task {
                do { try await fixture.reconciler.reloadCommittedSources(); await completion.complete() }
                catch { await completion.complete(error: error) }
            }
            do {
                try await watchWait { await fixture.reconciler.statuses().first?.phase == .cancelling }
                await session.emit(eventID: 99, baseline: true, rootChanged: true)
                #expect(await fixture.scanner.starts().count == 2)
                #expect(await completion.isComplete() == false)
                await fixture.scanner.release(next.generationID)
                try await watchWait { await completion.isComplete() }
                try await completion.requireSuccess()
                reload.cancel()
                await session.emit(eventID: 100, baseline: true, rootChanged: true)
                try await Task.sleep(for: .milliseconds(30))
                #expect(await fixture.scanner.starts().count == 2)
                #expect(await fixture.scanner.maximumConcurrent() == 1)
                #expect(await fixture.events.openCount() == 1)
                #expect(session.closedCount() == 1)
                #expect(try await fixture.store.runningSourceGeneration(sourceID: sourceID) == nil)
                if remove {
                    #expect(await fixture.reconciler.statuses().isEmpty)
                    #expect(try await fixture.store.listLibrarySources().isEmpty)
                    #expect(try await fixture.store.listDiscoveredLibraryImages(sourceID: sourceID).isEmpty)
                    #expect(try await fixture.store.sourceReconciliationCheckpoint(sourceID: sourceID) == nil)
                } else {
                    let saved = try #require(try await fixture.store.listLibrarySources().first)
                    #expect(saved.isAccessReleased && saved.revision == 3)
                    #expect(saved.bookmarkData == fixture.sources[0].bookmarkData)
                    #expect(await fixture.reconciler.statuses().first?.phase == .authorizationRequired)
                    #expect(try await fixture.store.listDiscoveredLibraryImages(sourceID: sourceID) == observations)
                    #expect(try await fixture.store.sourceReconciliationCheckpoint(sourceID: sourceID) == checkpoint)
                    await #expect(throws: LibrarySourceContractError.self) {
                        try await fixture.reconciler.refresh(sourceID: sourceID, expectedRevision: saved.revision)
                    }
                }
            } catch {
                reload.cancel()
                await fixture.scanner.releaseAll()
                try? await watchWait { await completion.isComplete() }
                throw error
            }
        }
    }

    @Test("Verify and Add advance observer revision while retaining watch cursor and reference identity")
    func verifyAndReferenceContinueSameWatch() async throws {
        try await withWatchFixture { fixture in
            let sourceID = fixture.sources[0].id
            let image = watchImage(sourceID: sourceID)
            await fixture.scanner.setImages([image], sourceID: sourceID)
            try await fixture.reconciler.start()
            try await watchWait { await fixture.scanner.starts().count == 1 }
            let first = try #require(await fixture.scanner.starts().first)
            let session = try #require(await fixture.events.latest(sourceID: sourceID))
            await fixture.scanner.release(first.id)
            try await watchWait { await fixture.reconciler.statuses().first?.sourceRevision == 2 }
            let checkpoint = try #require(try await fixture.store.sourceReconciliationCheckpoint(sourceID: sourceID))
            let verified = try await watchVerify(fixture, sourceID: sourceID, observationID: image.id)
            #expect(verified.sourceRevision == 3 && verified.disposition == .verifiedUnmatched)
            #expect(try await fixture.reconciler.synchronizeCommittedObservationRevision(sourceID: sourceID, minimumRevision: 3))
            let reference = try await watchAddReference(fixture, sourceID: sourceID, observationID: image.id)
            #expect(reference.sourceRevision == 4 && reference.disposition == .admittedReferenced)
            #expect(try await fixture.reconciler.synchronizeCommittedObservationRevision(sourceID: sourceID, minimumRevision: 4))
            #expect(await fixture.events.openCount() == 1 && session.closedCount() == 0)
            #expect(session.captureCursor() == checkpoint.receipt.processedThrough)
            #expect(try await fixture.store.sourceReconciliationCheckpoint(sourceID: sourceID) == checkpoint)
            let status = try #require(await fixture.reconciler.statuses().first)
            #expect(status.sourceRevision == 4 && status.lastReceipt == checkpoint.receipt)
            #expect(status.observationMode == .eventHistory)
            let next = try await fixture.reconciler.refresh(sourceID: sourceID, expectedRevision: 4)
            try await watchWait { await fixture.scanner.starts().count == 2 }
            #expect(await fixture.scanner.starts().last?.sourceRevision == 4)
            await fixture.scanner.release(next.generationID)
            try await watchWait { await fixture.reconciler.statuses().first?.sourceRevision == 5 }
            let retained = try #require(try await fixture.store.listDiscoveredLibraryImages(sourceID: sourceID).first)
            #expect(retained.identity == reference.identity)
            #expect(try await fixture.store.listLibrarySources().first?.bookmarkData == fixture.sources[0].bookmarkData)
            #expect(await fixture.events.openCount() == 1 && session.closedCount() == 0)
        }
    }

    @Test("a missed commit notification is repaired by the next manual refresh without reopening the watch")
    func refreshRecoversMissedMetadataNotification() async throws {
        try await withWatchFixture { fixture in
            let id = fixture.sources[0].id
            let image = watchImage(sourceID: id)
            await fixture.scanner.setImages([image], sourceID: id)
            try await fixture.reconciler.start()
            try await watchWait { await fixture.scanner.starts().count == 1 }
            let first = try #require(await fixture.scanner.starts().first)
            await fixture.scanner.release(first.id)
            try await watchWait { await fixture.reconciler.statuses().first?.sourceRevision == 2 }
            _ = try await watchVerify(fixture, sourceID: id, observationID: image.id)
            #expect(await fixture.reconciler.statuses().first?.sourceRevision == 2)
            let next = try await fixture.reconciler.refresh(sourceID: id, expectedRevision: 3)
            #expect(next.sourceRevision == 3)
            try await watchWait { await fixture.scanner.starts().count == 2 }
            #expect(await fixture.scanner.starts().last?.sourceRevision == 3)
            #expect(await fixture.events.openCount() == 1)
        }
    }

    @Test("metadata changes cancel stale scans until physical exit, preserving dirty events and cursor")
    func metadataRevisionCancelsThenResumesAfterPhysicalExit() async throws {
        try await withWatchFixture { fixture in
            let id = fixture.sources[0].id
            let image = watchImage(sourceID: id)
            await fixture.scanner.setImages([image], sourceID: id)
            try await fixture.reconciler.start()
            try await watchWait { await fixture.scanner.starts().count == 1 }
            let first = try #require(await fixture.scanner.starts().first)
            await fixture.scanner.release(first.id)
            try await watchWait { await fixture.reconciler.statuses().first?.sourceRevision == 2 }
            let checkpoint = try #require(try await fixture.store.sourceReconciliationCheckpoint(sourceID: id))
            let session = try #require(await fixture.events.latest(sourceID: id))
            let second = try await fixture.reconciler.refresh(sourceID: id, expectedRevision: 2)
            try await watchWait { await fixture.scanner.starts().count == 2 }
            await session.emit(eventID: 73)
            _ = try await watchVerify(fixture, sourceID: id, observationID: image.id)
            try await fixture.reconciler.synchronizeCommittedObservationRevision(sourceID: id, minimumRevision: 3)
            #expect(await fixture.reconciler.statuses().first?.phase == .cancelling)
            #expect(await fixture.reconciler.cancel(sourceID: id, sourceRevision: 2, generationID: second.generationID) == false)
            try await Task.sleep(for: .milliseconds(30))
            #expect(await fixture.scanner.starts().count == 2)
            #expect(try await fixture.store.sourceReconciliationCheckpoint(sourceID: id) == checkpoint)
            #expect(session.closedCount() == 0)
            #expect(await fixture.events.openCount() == 1)
            await fixture.scanner.release(second.generationID)
            try await watchWait { await fixture.scanner.starts().count == 3 }
            let resumed = try #require(await fixture.scanner.starts().last)
            #expect(resumed.sourceRevision == 3 && resumed.id != second.generationID)
            #expect(await fixture.scanner.maximumConcurrent() == 1)
            await fixture.scanner.release(resumed.id)
            try await watchWait { await fixture.reconciler.statuses().first?.sourceRevision == 4 }
            #expect(try await fixture.store.sourceReconciliationCheckpoint(sourceID: id)?.receipt.processedThrough?.eventID == 73)
            #expect(await fixture.events.openCount() == 1 && session.closedCount() == 0)
        }
    }

    @Test("queued Ask Every Time grants expire on metadata revision and cannot transfer to a new generation")
    func metadataRevisionDoesNotTransferOneTimeGrant() async throws {
        try await withWatchFixture(sourceCount: 2, accessPolicy: .askEveryTime) { fixture in
            try await fixture.reconciler.start()
            let first = fixture.sources[0]
            let second = fixture.sources[1]
            let firstGrant = FolderOneTimeAuthorization(source: first, grantedAt: watchTime)
            _ = try await fixture.reconciler.refresh(sourceID: first.id, expectedRevision: 1, oneTimeAuthorization: firstGrant)
            try await watchWait { await fixture.scanner.starts().count == 1 }
            let oldGrant = FolderOneTimeAuthorization(source: second, grantedAt: watchTime)
            _ = try await fixture.reconciler.refresh(sourceID: second.id, expectedRevision: 1, oneTimeAuthorization: oldGrant)
            // A metadata-only saved revision is sufficient to revoke the
            // queued grant; no bookmark resolution or automatic scan follows.
            try await fixture.store.upsertLibrarySource(second)
            try await fixture.reconciler.synchronizeCommittedObservationRevision(sourceID: second.id, minimumRevision: 2)
            let status = try #require(await fixture.reconciler.statuses().first { $0.sourceID == second.id })
            #expect(status.sourceRevision == 2 && status.phase == .authorizationRequired && status.generationID == nil)
            await fixture.scanner.release(firstGrant.generationID)
            try await watchWait { await fixture.reconciler.statuses().first { $0.sourceID == first.id }?.sourceRevision == 2 }
            try await Task.sleep(for: .milliseconds(30))
            #expect(await fixture.scanner.starts().count == 1)
            #expect(await fixture.events.openCount() == 0)
            await #expect(throws: LibrarySourceContractError.self) {
                try await fixture.reconciler.refresh(sourceID: second.id, expectedRevision: 2, oneTimeAuthorization: oldGrant)
            }
            let current = try #require(try await fixture.store.listLibrarySources().first { $0.id == second.id })
            let fresh = FolderOneTimeAuthorization(source: current, grantedAt: watchTime)
            _ = try await fixture.reconciler.refresh(sourceID: second.id, expectedRevision: 2, oneTimeAuthorization: fresh)
            try await watchWait { await fixture.scanner.starts().count == 2 }
            #expect(await fixture.scanner.starts().last?.id == fresh.generationID)
        }
    }

    @Test("targeted synchronization cannot silently rebase changed filesystem authority", arguments: ["bookmark", "enabled", "recursive", "includes", "excludes", "policy", "released", "volume"])
    func metadataSyncRejectsChangedAuthority(_ field: String) async throws {
        try await withWatchFixture { fixture in
            try await fixture.reconciler.start()
            try await watchWait { await fixture.scanner.starts().count == 1 }
            var changed = try #require(try await fixture.store.listLibrarySources().first)
            switch field {
            case "bookmark": changed.bookmarkData = Data("replacement".utf8); changed.bookmarkSHA256 = LibrarySource.digest(changed.bookmarkData)
            case "enabled": changed.isEnabled = false
            case "recursive": changed.isRecursive = true
            case "includes": changed.includePatterns = ["only*.iso"]
            case "excludes": changed.excludePatterns = ["private*.iso"]
            case "policy": changed.accessPolicy = .askEveryTime
            case "released": changed.isAccessReleased = true; changed.availability = .permissionDenied
            case "volume": changed.volumeIdentifierHint = "replacement-volume"
            default: Issue.record("Unknown authority fixture"); return
            }
            try await fixture.store.upsertLibrarySource(changed)
            await #expect(throws: LibrarySourceContractError.self) {
                try await fixture.reconciler.synchronizeCommittedObservationRevision(sourceID: changed.id, minimumRevision: 2)
            }
            #expect(await fixture.reconciler.statuses().first?.sourceRevision == 1)
            #expect(await fixture.events.openCount() == 1)
        }
    }

    @Test("a delayed passive snapshot cannot downgrade a newer synchronized revision")
    func lateSnapshotDoesNotDowngradeRevision() async throws {
        try await withWatchFixture { fixture in
            let id = fixture.sources[0].id
            let image = watchImage(sourceID: id)
            await fixture.scanner.setImages([image], sourceID: id)
            try await fixture.reconciler.start()
            try await watchWait { await fixture.scanner.starts().count == 1 }
            let first = try #require(await fixture.scanner.starts().first)
            await fixture.scanner.release(first.id)
            try await watchWait { await fixture.reconciler.statuses().first?.sourceRevision == 2 }
            await fixture.backend.holdNextSourceRead()
            let done = WatchCompletionLatch()
            let reading = Task {
                do {
                    #expect(try await fixture.reconciler.synchronizeCommittedObservationRevision(sourceID: id, minimumRevision: 2))
                } catch { Issue.record("The delayed metadata synchronization failed: \(error)") }
                await done.complete()
            }
            do {
                try await watchWait { await fixture.backend.isSourceReadHeld() }
                _ = try await watchVerify(fixture, sourceID: id, observationID: image.id)
                try await fixture.reconciler.synchronizeCommittedObservationRevision(sourceID: id, minimumRevision: 3)
                await fixture.backend.releaseSourceRead()
                try await watchWait { await done.isComplete() }
                reading.cancel()
                #expect(await fixture.reconciler.statuses().first?.sourceRevision == 3)
                #expect(await fixture.events.openCount() == 1)
                _ = try await fixture.reconciler.refresh(sourceID: id, expectedRevision: 3)
                try await watchWait { await fixture.scanner.starts().count == 2 }
                #expect(await fixture.scanner.starts().last?.sourceRevision == 3)
            } catch {
                reading.cancel()
                await fixture.backend.releaseSourceRead()
                throw error
            }
        }
    }

    @Test("a pending manual revision read cannot carry an Ask grant across restart or caller cancellation", arguments: [true, false])
    func pendingRefreshCannotCrossLifecycleEpoch(_ restart: Bool) async throws {
        try await withWatchFixture(accessPolicy: .askEveryTime) { fixture in
            try await fixture.reconciler.start()
            let id = fixture.sources[0].id
            try await fixture.store.upsertLibrarySource(fixture.sources[0])
            let current = try #require(try await fixture.store.listLibrarySources().first)
            #expect(current.revision == 2)
            let grant = FolderOneTimeAuthorization(source: current, grantedAt: watchTime)
            await fixture.backend.holdNextSourceRead()
            let completion = WatchCompletionLatch()
            let requesting = Task {
                do {
                    _ = try await fixture.reconciler.refresh(sourceID: id, expectedRevision: 2, oneTimeAuthorization: grant)
                    Issue.record("A pre-suspend manual request consumed its one-time grant after Start.")
                    await completion.complete()
                } catch { await completion.complete(error: error) }
            }
            do {
                try await watchWait { await fixture.backend.isSourceReadHeld() }
                if restart {
                    await fixture.reconciler.suspend()
                    try await fixture.reconciler.start()
                    #expect(await fixture.reconciler.statuses().first?.sourceRevision == 2)
                } else { requesting.cancel() }
                await fixture.backend.releaseSourceRead()
                try await watchWait { await completion.isComplete() }
                requesting.cancel()
                #expect(await completion.failedWithCancellation())
                #expect(await fixture.scanner.starts().isEmpty)
                #expect(await fixture.events.openCount() == 0)
                let status = try #require(await fixture.reconciler.statuses().first)
                #expect(status.phase == .authorizationRequired && status.generationID == nil)
                // The stale caller did not consume it. A distinct explicit
                // operator request can still use the fresh exact revision grant.
                let accepted = try await fixture.reconciler.refresh(sourceID: id, expectedRevision: 2, oneTimeAuthorization: grant)
                #expect(accepted.generationID == grant.generationID)
                try await watchWait { await fixture.scanner.starts().count == 1 }
            } catch {
                requesting.cancel()
                await fixture.backend.releaseSourceRead()
                throw error
            }
        }
    }
}

private let watchTime = Date(timeIntervalSince1970: 1_790_760_000)
private enum WatchWaitFailure: Error { case timedOut }
private func watchWait(_ condition: @escaping @Sendable () async throws -> Bool) async throws {
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    while ContinuousClock.now < deadline {
        if try await condition() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
    throw WatchWaitFailure.timedOut
}

private func watchAuthority(_ source: LibrarySource) throws -> FolderSourceAuthority {
    try .init(source: source, volumeIdentifier: "test-volume", rootDevice: 13, rootFileID: 42)
}
private func watchImage(sourceID: UUID) -> DiscoveredLibraryImage {
    .init(id: UUID(), sourceID: sourceID, relativePath: "retained.iso", filename: "retained.iso", byteCount: 100,
        modificationDate: watchTime.addingTimeInterval(-20), fileResourceIdentifier: Data("retained-file".utf8),
        volumeIdentifier: Data("test-volume".utf8), discoveredAt: watchTime.addingTimeInterval(-10),
        lastSeenAt: watchTime.addingTimeInterval(-10))
}

private func watchVerify(_ fixture: WatchFixture, sourceID: UUID, observationID: UUID) async throws -> LibrarySourceObservationReconciliationResult {
    let source = try #require(try await fixture.store.listLibrarySources().first { $0.id == sourceID })
    let observation = try #require(try await fixture.store.listDiscoveredLibraryImages(sourceID: sourceID).first { $0.id == observationID })
    return try await fixture.store.commitLibrarySourceObservationReconciliation(
        .init(sourceID: sourceID, observationID: observationID, expectedSourceRevision: source.revision,
            bookmarkData: Data("read-only-file-grant".utf8)), commandID: UUID(),
        observationFingerprintSHA256: observation.observationFingerprintSHA256,
        contentSHA256: String(repeating: "b", count: 64), verifiedByteCount: observation.byteCount,
        verifiedAt: watchTime.addingTimeInterval(1)
    ).result
}

private func watchAddReference(_ fixture: WatchFixture, sourceID: UUID, observationID: UUID) async throws -> LibrarySourceObservationReconciliationResult {
    let source = try #require(try await fixture.store.listLibrarySources().first { $0.id == sourceID })
    let observation = try #require(try await fixture.store.listDiscoveredLibraryImages(sourceID: sourceID).first { $0.id == observationID })
    let identity = try #require(observation.identity)
    return try await fixture.store.commitLibrarySourceObservationReconciliation(
        .init(sourceID: sourceID, observationID: observationID, expectedSourceRevision: source.revision,
            bookmarkData: Data("read-only-file-grant".utf8), intent: .addReference, admissionEvidence: .init(identity: identity)), commandID: UUID(),
        observationFingerprintSHA256: observation.observationFingerprintSHA256,
        contentSHA256: identity.contentSHA256, verifiedByteCount: observation.byteCount,
        verifiedAt: watchTime.addingTimeInterval(2)
    ).result
}

private struct WatchFixture: Sendable {
    let root: URL
    let store: CatalogStore
    let backend: WatchBackend
    let scanner: WatchScanner
    let events: WatchEvents
    let reconciler: LibrarySourceReconciler
    let sources: [LibrarySource]
}
private func withWatchFixture(sourceCount: Int = 1, accessPolicy: LibrarySourceAccessPolicy = .persistedBookmark,
                              released: Bool = false, mode: FolderObservationMode = .eventHistory,
                              polling: Duration = .seconds(3600),
                              _ body: @Sendable (WatchFixture) async throws -> Void) async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("IPXease-folder-watch-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
    var sources: [LibrarySource] = []
    for index in 0..<sourceCount {
        let source = LibrarySource(name: "Source \(index)", bookmarkData: Data("bookmark-\(index)".utf8),
            folderDisplayHint: "Selected folder", createdAt: watchTime, updatedAt: watchTime,
            volumeIdentifierHint: "test-volume", accessPolicy: accessPolicy, isAccessReleased: released)
        try await store.upsertLibrarySource(source)
        sources.append(source)
    }
    let backend = WatchBackend(store: store)
    let scanner = WatchScanner()
    let events = WatchEvents(mode: mode)
    let reconciler = LibrarySourceReconciler(backend: backend, scanner: scanner, events: events,
        timing: .init(eventDebounce: .milliseconds(5), pollingInterval: polling, retryInterval: .seconds(3600)), now: { watchTime })
    let fixture = WatchFixture(root: root, store: store, backend: backend, scanner: scanner,
        events: events, reconciler: reconciler, sources: sources)
    do {
        try await body(fixture)
        await backend.releaseSourceRead()
        await scanner.releaseAll()
        try await watchStopBounded(reconciler, scanner: scanner)
        try FileManager.default.removeItem(at: root)
    } catch {
        // Even a failed expected-start assertion releases every retained
        // continuation before waiting for owned task/FD/grant cleanup.
        await backend.releaseSourceRead()
        await scanner.releaseAll()
        do {
            try await watchStopBounded(reconciler, scanner: scanner)
            try? FileManager.default.removeItem(at: root)
        } catch {
            // Preserve the owned temporary DB when physical teardown did not
            // return. A timeout is a test failure, never cleanup evidence.
            Issue.record("Folder observation fixture teardown did not physically finish within its bound.")
        }
        throw error
    }
}

private actor WatchCompletionLatch {
    private var done = false
    private var error: (any Error)?
    func complete(error: (any Error)? = nil) { self.error = error; done = true }
    func isComplete() -> Bool { done }
    func failedWithCancellation() -> Bool { done && error is CancellationError }
    func requireSuccess() throws {
        guard done else { throw WatchWaitFailure.timedOut }
        if let error { throw error }
    }
}

private func watchStopBounded(_ reconciler: LibrarySourceReconciler, scanner: WatchScanner) async throws {
    await scanner.releaseAll()
    let completion = WatchCompletionLatch()
    let task = Task { await reconciler.stop(); await completion.complete() }
    do {
        try await watchWait { await completion.isComplete() }
        task.cancel()
    } catch {
        task.cancel()
        await scanner.releaseAll()
        throw error
    }
}

private actor WatchBackend: FolderReconciliationBackend {
    let store: CatalogStore
    private var rejects = 0
    private var attempts = 0
    private var holdsNextRead = false
    private var sourceRead: CheckedContinuation<Void, Never>?
    func rejectBegins(count: Int) { rejects = count }
    func beginAttempts() -> Int { attempts }
    init(store: CatalogStore) { self.store = store }
    func holdNextSourceRead() { holdsNextRead = true }
    func isSourceReadHeld() -> Bool { sourceRead != nil }
    func releaseSourceRead() { sourceRead?.resume(); sourceRead = nil; holdsNextRead = false }
    func sources() async throws -> [LibrarySource] {
        let snapshot = try await store.listLibrarySources()
        if holdsNextRead {
            holdsNextRead = false
            await withCheckedContinuation { sourceRead = $0 }
        }
        return snapshot
    }
    func checkpoint(sourceID: UUID) async throws -> FolderReconciliationCheckpoint? { try await store.sourceReconciliationCheckpoint(sourceID: sourceID) }
    func runningGeneration(sourceID: UUID) async throws -> FolderScanGeneration? { try await store.runningSourceGeneration(sourceID: sourceID) }
    func begin(_ generation: FolderScanGeneration, oneTime: Bool) async throws -> FolderScanGeneration {
        attempts += 1
        if rejects > 0 { rejects -= 1; throw ServiceError.busy(retryAfterMilliseconds: 25) }
        return try await store.beginSourceGeneration(generation, permitOneTimeAuthorization: oneTime)
    }
    func append(_ page: FolderScanPage) async throws -> FolderScanGeneration { try await store.appendSourcePage(page) }
    func finish(_ id: UUID, authority: FolderSourceAuthority, at: Date) async throws -> FolderScanCompletionReceipt {
        try await store.finishSourceGeneration(id, currentAuthority: authority, completedAt: at)
    }
    func abort(_ id: UUID, reason: FolderScanTerminalReason) async throws { try await store.abortSourceGeneration(id, reason: reason) }
    func recordFailure(_ result: LibrarySourceScanResult) async throws { try await store.commitLibrarySourceScan(result) }
    func page(sourceID: UUID, revision: UInt64, cursor: FolderObservationPageCursor?, query: String, limit: Int) async throws -> FolderObservationPage {
        try await store.sourceObservationPage(sourceID: sourceID, expectedSourceRevision: revision, cursor: cursor, query: query, limit: limit)
    }
}

private actor WatchScanner: FolderGenerationScanning {
    struct Start: Sendable { let id: UUID; let sourceID: UUID; let sourceRevision: UInt64 }
    private var log: [Start] = []
    private var retained: [UUID: CheckedContinuation<Void, Never>] = [:]
    private var allowAll = false
    private var concurrent = 0
    private var maximum = 0
    private var images: [UUID: [DiscoveredLibraryImage]] = [:]
    func setImages(_ images: [DiscoveredLibraryImage], sourceID: UUID) { self.images[sourceID] = images }
    func starts() -> [Start] { log }
    func maximumConcurrent() -> Int { maximum }
    func release(_ id: UUID) { retained.removeValue(forKey: id)?.resume() }
    func releaseAll() {
        allowAll = true
        let values = Array(retained.values)
        retained.removeAll()
        for continuation in values { continuation.resume() }
    }
    func scan(_ source: LibrarySource, generationID: UUID, permitOneTimeAuthorization: Bool,
              onBegin: @escaping @Sendable (FolderSourceAuthority, Date) async throws -> Void,
              onPage: @escaping @Sendable (FolderScanPage) async throws -> Void) async throws -> FolderScanSummary {
        try Task.checkCancellation()
        let authority = try watchAuthority(source)
        try await onBegin(authority, watchTime)
        concurrent += 1
        maximum = max(maximum, concurrent)
        defer { concurrent -= 1 }
        // Deliberately ignores cancellation until the physical fixture exits.
        await withCheckedContinuation { continuation in
            log.append(.init(id: generationID, sourceID: source.id, sourceRevision: source.revision))
            if allowAll { continuation.resume() } else { retained[generationID] = continuation }
        }
        try Task.checkCancellation()
        let discovered = images[source.id] ?? []
        let progress = FolderScanProgress(visitedEntries: Int64(discovered.count), discoveredImages: Int64(discovered.count))
        try await onPage(.init(generationID: generationID, sequence: 0, images: discovered, progress: progress, isLast: true))
        return .init(generationID: generationID, authority: authority, progress: progress,
                     startedAt: watchTime, completedAt: watchTime)
    }
}

private actor WatchEvents: FolderSourceEventOpening {
    private let mode: FolderObservationMode
    private var historyID = UUID()
    private var sessions: [UUID: [WatchSession]] = [:]
    private var opens = 0
    private var nextFailure: LibrarySourceAccessError?
    init(mode: FolderObservationMode) { self.mode = mode }
    func openCount() -> Int { opens }
    func latest(sourceID: UUID) -> WatchSession? { sessions[sourceID]?.last }
    func failNextOpen(_ failure: LibrarySourceAccessError) { nextFailure = failure }
    func replaceHistory() { historyID = UUID() }
    func open(_ source: LibrarySource, checkpoint: FolderReconciliationCheckpoint?, unfinished: Bool,
              onEvent: @escaping @Sendable (FolderSourceEventBatch) async -> Void) async throws -> any FolderSourceEventSession {
        opens += 1
        if let nextFailure { self.nextFailure = nil; throw nextFailure }
        let authority = try watchAuthority(source)
        let continuation = try checkpoint?.canContinueEventHistory(source: source, liveAuthority: authority, volumeHistoryID: historyID) ?? false
        let session = WatchSession(authority: authority, historyID: historyID, mode: mode,
            requiresBaseline: unfinished || !continuation || mode == .polling, handler: onEvent)
        sessions[source.id, default: []].append(session)
        return session
    }
}

/// A test-owned lock protects synchronous cursor snapshots and close counts.
private final class WatchSession: FolderSourceEventSession, @unchecked Sendable {
    let authority: FolderSourceAuthority
    let observationMode: FolderObservationMode
    let requiresBaseline: Bool
    private let historyID: UUID
    private let handler: @Sendable (FolderSourceEventBatch) async -> Void
    private let lock = NSLock()
    private var cursorID: UInt64 = 1
    private var closes = 0
    init(authority: FolderSourceAuthority, historyID: UUID, mode: FolderObservationMode,
         requiresBaseline: Bool, handler: @escaping @Sendable (FolderSourceEventBatch) async -> Void) {
        self.authority = authority; self.historyID = historyID
        self.observationMode = mode; self.requiresBaseline = requiresBaseline; self.handler = handler
    }
    func captureCursor() -> FolderEventCursor? {
        guard observationMode == .eventHistory else { return nil }
        return lock.withLock { .init(volumeHistoryID: historyID, eventID: cursorID) }
    }
    func close() async { lock.withLock { if closes == 0 { closes = 1 } } }
    func closedCount() -> Int { lock.withLock { closes } }
    func emit(eventID: UInt64, baseline: Bool = false, rootChanged: Bool = false) async {
        if eventID > 0 { lock.withLock { cursorID = max(cursorID, eventID) } }
        await handler(.init(cursor: eventID > 0 ? .init(volumeHistoryID: historyID, eventID: eventID) : nil,
                            requiresBaseline: baseline, rootChanged: rootChanged))
    }
}
