import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Overlapping service event refreshes")
@MainActor
struct StudioEventReplayTests {
    private let journal = UUID()

    private func page(
        _ sequence: UInt64,
        in id: UUID? = nil,
        discontinuity: ServiceEventReplayDiscontinuity = .none
    ) -> ServiceEventPage {
        let id = id ?? journal
        let event = ServiceEvent(sequence: sequence, timestamp: .now, payload: .stateChanged(.running))
        return ServiceEventPage(
            journalID: id, events: [event], cursor: .init(journalID: id, afterSequence: sequence),
            oldestAvailableSequence: sequence, latestSequence: sequence, hasMore: false,
            discontinuity: discontinuity
        )
    }

    @Test("A late reply cannot rewind a newer cursor or restore a retired journal")
    func lateReply() async throws {
        let replay = StudioEventReplay()
        var seen: [UInt64] = []
        try await replay.synchronize(fetchPage: { request in
            #expect(request.cursor == nil)
            try await replay.synchronize(fetchPage: { _ in page(5) }) { page, _ in
                seen.append(page.cursor.afterSequence)
            }
            return page(1, in: UUID())
        }) { page, _ in
            seen.append(page.cursor.afterSequence)
        }
        #expect(seen == [5])
        try await replay.synchronize(fetchPage: { request in
            #expect(request.cursor == ServiceEventCursor(journalID: journal, afterSequence: 5))
            return page(6)
        }) { page, _ in
            seen.append(page.cursor.afterSequence)
        }
        #expect(seen == [5, 6])
    }

    @Test("Only the current failed fetch may clear best-effort history")
    func lateFailure() async throws {
        let replay = StudioEventReplay()
        var clears = 0
        try await replay.synchronize(fetchPage: { _ in
            try await replay.synchronize(fetchPage: { _ in page(5) }) { _, _ in }
            throw CancellationError()
        }, resetOnFailure: { clears += 1 }) { _, _ in
            Issue.record("A failed fetch cannot deliver a page")
        }
        #expect(clears == 0)
        do {
            try await replay.synchronize(fetchPage: { request in
                #expect(request.cursor?.afterSequence == 5)
                throw CancellationError()
            }, resetOnFailure: { clears += 1 }) { _, _ in
                Issue.record("Cancellation cannot deliver a page")
            }
            Issue.record("The current fetch must report cancellation")
        } catch is CancellationError {}
        #expect(clears == 1)
        try await replay.synchronize(fetchPage: { request in
            #expect(request.cursor == nil)
            return page(1)
        }) { _, _ in }
    }

    @Test("Malformed replies never replace a committed cursor")
    func malformedReply() async throws {
        let replay = StudioEventReplay()
        try await replay.synchronize(fetchPage: { _ in page(2) }) { _, _ in }
        do {
            try await replay.synchronize(fetchPage: { _ in page(1) }) { _, _ in
                Issue.record("Rewound cursor reached the projection")
            }
            Issue.record("An invalid response must fail")
        } catch is ServiceEventContractError {}
        let replacement = UUID()
        try await replay.synchronize(fetchPage: { request in
            #expect(request.cursor == ServiceEventCursor(journalID: journal, afterSequence: 2))
            return page(1, in: replacement, discontinuity: .journalReset)
        }) { page, _ in
            #expect(page.discontinuity == .journalReset)
        }
        try await replay.synchronize(fetchPage: { request in
            #expect(request.cursor == ServiceEventCursor(journalID: replacement, afterSequence: 1))
            return page(4, in: replacement, discontinuity: .retentionGap)
        }) { page, _ in
            #expect(page.discontinuity == .retentionGap)
        }
    }

    @Test("A newer refresh can take over between pages without losing the first page")
    func overlappingContinuation() async throws {
        let replay = StudioEventReplay()
        let limit = UInt64(ServiceEventListingRequest.maximumLimit)
        let entries = (1...limit).map { page($0).events[0] }
        var seen: [UInt64] = []
        try await replay.synchronize(fetchPage: { request in
            if request.cursor == nil {
                return .init(
                    journalID: journal, events: entries,
                    cursor: .init(journalID: journal, afterSequence: limit),
                    oldestAvailableSequence: 1, latestSequence: limit + 1, hasMore: true
                )
            }
            try await replay.synchronize(fetchPage: { replacement in
                #expect(replacement.cursor == request.cursor)
                return page(limit + 1)
            }) { page, _ in
                seen.append(page.cursor.afterSequence)
            }
            return page(limit + 1)
        }) { page, _ in
            seen.append(page.cursor.afterSequence)
        }
        #expect(seen == [limit, limit + 1])
    }

    @Test("New appends during a full replay do not discard the completed window")
    func movingTail() async throws {
        let replay = StudioEventReplay()
        var delivered = 0
        var pages = 0
        var resets = 0
        let fetch: @MainActor (ServiceEventListingRequest) async -> ServiceEventPage = { request in
            pages += 1
            let latest: UInt64 = pages == 1 ? 4_096 : 4_097
            let start = (request.cursor?.afterSequence ?? 0) + 1
            let end = min(latest, start + UInt64(request.limit) - 1)
            return .init(
                journalID: journal,
                events: (start...end).map { page($0).events[0] },
                cursor: .init(journalID: journal, afterSequence: end),
                oldestAvailableSequence: latest - 4_095, latestSequence: latest, hasMore: end < latest
            )
        }
        try await replay.synchronize(fetchPage: fetch, resetOnFailure: { resets += 1 }) { page, _ in
            delivered += page.events.count
        }
        #expect(pages == 128)
        #expect(delivered == 4_096)
        #expect(resets == 0)
        try await replay.synchronize(fetchPage: fetch) { page, request in
            #expect(request.cursor?.afterSequence == 4_096)
            delivered += page.events.count
        }
        #expect(delivered == 4_097)
        #expect(pages == 129)
    }

    @Test("A replacement during a full replay continues next poll without discarding valid activity",
          arguments: [1, 127])
    func replacementDuringReplay(oldPages: Int) async throws {
        let replay = StudioEventReplay()
        let replacement = UUID()
        let latest: UInt64 = 4_096
        var requests = 0
        var clears = 0
        var seen: [UInt64] = []
        let fetch: @MainActor (ServiceEventListingRequest) async -> ServiceEventPage = { request in
            requests += 1
            let id = requests > oldPages ? replacement : journal
            let reset = request.cursor.map { $0.journalID != id } ?? false
            let start = reset ? 1 : (request.cursor?.afterSequence ?? 0) + 1
            let end = min(latest, start + UInt64(request.limit) - 1)
            return .init(
                journalID: id, events: (start...end).map { page($0, in: id).events[0] },
                cursor: .init(journalID: id, afterSequence: end),
                oldestAvailableSequence: 1, latestSequence: latest, hasMore: end < latest,
                discontinuity: reset ? .journalReset : .none
            )
        }
        let consume: @MainActor (ServiceEventPage, ServiceEventListingRequest) -> Void = { page, _ in
            if page.discontinuity == .journalReset { seen.removeAll() }
            seen.append(contentsOf: page.events.map(\.sequence))
        }
        try await replay.synchronize(fetchPage: fetch, resetOnFailure: { clears += 1 }, consume: consume)
        #expect(requests == 128)
        let last = UInt64((128 - oldPages) * ServiceEventListingRequest.maximumLimit)
        #expect(seen == Array(1...last))
        try await replay.synchronize(fetchPage: { request in
            if requests == 128 {
                #expect(request.cursor == ServiceEventCursor(journalID: replacement, afterSequence: last))
            }
            return await fetch(request)
        }, resetOnFailure: { clears += 1 }, consume: consume)
        #expect(requests == 128 + oldPages)
        #expect(seen == Array(1...latest))
        #expect(clears == 0)
    }

    @Test("An oversized window from a single journal still fails at the page limit")
    func oversizedWindow() async throws {
        let replay = StudioEventReplay()
        var requests = 0
        var clears = 0
        do {
            try await replay.synchronize(fetchPage: { request in
                requests += 1
                let start = (request.cursor?.afterSequence ?? 0) + 1
                let end = start + UInt64(request.limit) - 1
                return .init(
                    journalID: journal, events: (start...end).map { page($0).events[0] },
                    cursor: .init(journalID: journal, afterSequence: end),
                    oldestAvailableSequence: 1, latestSequence: 4_097, hasMore: true
                )
            }, resetOnFailure: { clears += 1 }) { _, _ in }
            Issue.record("An oversized window cannot finish within the journal retention limit.")
        } catch is ServiceEventContractError {}
        #expect(requests == 128)
        #expect(clears == 1)
    }

    @Test("A failed overlapping fetch cannot clear a replacement committed while it waited")
    func retiredCursorFailure() async throws {
        let replay = StudioEventReplay()
        let replacement = UUID()
        try await replay.synchronize(fetchPage: { _ in page(9) }) { _, _ in }
        let (started, didStart) = AsyncStream<Void>.makeStream()
        let (release, resume) = AsyncStream<Void>.makeStream()
        var follower: Task<Void, Error>?
        var seen: [UInt64] = []
        try await replay.synchronize(fetchPage: { request in
            follower = Task { @MainActor in
                try await replay.synchronize(fetchPage: { pending in
                    #expect(pending.cursor == request.cursor)
                    didStart.yield(())
                    for await _ in release { break }
                    throw CancellationError()
                }, resetOnFailure: { seen.removeAll() }) { _, _ in
                    Issue.record("A failed fetch cannot deliver a page.")
                }
            }
            for await _ in started { break }
            return page(1, in: replacement, discontinuity: .journalReset)
        }) { page, _ in
            seen.append(page.cursor.afterSequence)
        }
        resume.finish()
        didStart.finish()
        do { try await follower?.value } catch {
            Issue.record("An obsolete fetch failure reached the current refresh.")
        }
        #expect(seen == [1])
        try await replay.synchronize(fetchPage: { request in
            #expect(request.cursor == ServiceEventCursor(journalID: replacement, afterSequence: 1))
            return page(2, in: replacement)
        }) { page, _ in
            seen.append(page.cursor.afterSequence)
        }
        #expect(seen == [1, 2])
    }

    @Test("An overlapping poll cannot starve an earlier valid reply while it waits")
    func progressWhileWaiting() async throws {
        let replay = StudioEventReplay()
        var seen: [UInt64] = []
        let (started, didStart) = AsyncStream<Void>.makeStream()
        let (release, resume) = AsyncStream<Void>.makeStream()
        var follower: Task<Void, Error>?
        try await replay.synchronize(fetchPage: { _ in
            follower = Task { @MainActor in
                try await replay.synchronize(fetchPage: { request in
                    if request.cursor == nil {
                        didStart.yield(())
                        for await _ in release { break }
                        return page(2)
                    }
                    #expect(request.cursor?.afterSequence == 1)
                    return page(2)
                }) { page, _ in
                    seen.append(page.cursor.afterSequence)
                }
            }
            for await _ in started { break }
            return page(1)
        }) { page, _ in
            seen.append(page.cursor.afterSequence)
        }
        #expect(seen == [1])
        resume.yield(())
        resume.finish()
        didStart.finish()
        try await follower?.value
        #expect(seen == [1, 2])
    }
}

@Suite("Overlapping service status reads")
@MainActor
struct StudioStatusReadOrderTests {
    private enum Failure: Error { case unavailable }

    @Test("A retired status read cannot reset its replacement", arguments: [false, true])
    func retiredStatusRead(interrupted: Bool) async {
        let first = NSObject()
        let replacement = NSObject()
        var current = first
        var resets = 0
        await #expect(throws: CancellationError.self) {
            _ = try await StudioStatusReadOrder.readCurrentStatus(
                current: { current }, reconnect: { resets += 1 }
            ) { source -> Int in
                #expect(source === first)
                current = replacement
                if interrupted {
                    throw NSError(domain: NSCocoaErrorDomain, code: CocoaError.Code.xpcConnectionInterrupted.rawValue)
                }
                return 1
            }
        }
        #expect(current === replacement)
        #expect(resets == 0)
    }

    @Test("A passive read cannot return a superseded reply, but a cancelled rival leaves it current")
    func overlappingStatusReads() async throws {
        let order = StudioStatusReadOrder()
        await #expect(throws: CancellationError.self) {
            _ = try await order.perform { _ in
                _ = try await order.perform { _ in 2 }
                return 1
            }
        }
        let recovered = try await order.perform { _ in
            await #expect(throws: CancellationError.self) {
                try await order.perform { _ -> Void in throw CancellationError() }
            }
            return 3
        }
        #expect(recovered == 3)
    }

    @Test("The heartbeat retry also ignores failure from a replaced client")
    func retiredRetryFailure() async {
        let first = NSObject()
        var current = first
        var resets = 0
        await #expect(throws: CancellationError.self) {
            _ = try await StudioStatusReadOrder.readCurrentStatus(
                current: { current },
                reconnect: {
                    resets += 1
                    current = NSObject()
                }
            ) { source -> Int in
                if source !== first { current = NSObject() }
                throw NSError(domain: NSCocoaErrorDomain, code: CocoaError.Code.xpcConnectionInvalid.rawValue)
            }
        }
        #expect(resets == 1)
    }

    @Test("Only a current transport interruption permits a single heartbeat retry")
    func currentStatusRetry() async throws {
        let first = NSObject()
        var current = first
        var resets = 0
        let read = try await StudioStatusReadOrder.readCurrentStatus(
            current: { current },
            reconnect: {
                resets += 1
                current = NSObject()
            }
        ) { source in
            if source === first {
                throw NSError(domain: NSCocoaErrorDomain, code: CocoaError.Code.xpcConnectionInterrupted.rawValue)
            }
            return 2
        }
        #expect(read.source === current)
        #expect(read.response == 2)
        #expect(resets == 1)
        await #expect(throws: CancellationError.self) {
            _ = try await StudioStatusReadOrder.readCurrentStatus(
                current: { current }, reconnect: { resets += 1 }
            ) { _ -> Int in
                throw CancellationError()
            }
        }
        #expect(resets == 1)
    }

    @Test("A failed newer request retires a late reply or error", arguments: [false, true])
    func failedNewestRead(lateFailure: Bool) async throws {
        let order = StudioStatusReadOrder()
        do {
            _ = try await order.perform { older -> Int in
                await #expect(throws: Failure.self) {
                    try await order.perform { _ -> Void in
                        // A pending read alone cannot discard the last useful answer.
                        try order.check(older)
                        throw Failure.unavailable
                    }
                }
                #expect(throws: CancellationError.self) { try order.check(older) }
                if lateFailure { throw Failure.unavailable }
                return 1
            }
            Issue.record("A later failure must suppress an earlier reply")
        } catch is CancellationError {}
        let next = try await order.perform { _ in 3 }
        #expect(next == 3)
    }

    @Test("A command retires every pending read and allows the next refresh")
    func commandRetiresPending() async throws {
        let order = StudioStatusReadOrder()
        do {
            _ = try await order.perform { first in
                await #expect(throws: CancellationError.self) {
                    _ = try await order.perform { second in
                        order.retirePending()
                        #expect(order.settled == second)
                        return 2
                    }
                }
                #expect(throws: CancellationError.self) { try order.check(first) }
                return 1
            }
            Issue.record("A completed command must supersede both reads")
        } catch is CancellationError {}
        let fresh = try await order.perform { _ in 4 }
        #expect(fresh == 4)
    }

    @Test("Cancelling a caller during a reply cannot publish or suppress another read")
    func cancelledCaller() async throws {
        let order = StudioStatusReadOrder()
        let result = try await order.perform { _ in
            await Task { @MainActor () -> Void in
                await #expect(throws: CancellationError.self) {
                    _ = try await order.perform { _ in
                        withUnsafeCurrentTask { $0?.cancel() }
                        return 2
                    }
                }
            }.value
            return 1
        }
        #expect(result == 1)
    }

    @Test("A current connection gets one retry at most and only for transport errors")
    func retryLimit() async {
        for (domain, code, retryable) in [
            (NSCocoaErrorDomain, CocoaError.Code.xpcConnectionInterrupted.rawValue, true),
            (NSCocoaErrorDomain, CocoaError.Code.xpcConnectionInvalid.rawValue, true),
            (NSCocoaErrorDomain, CocoaError.Code.xpcConnectionReplyInvalid.rawValue, true),
            (NSCocoaErrorDomain, CocoaError.Code.fileReadNoPermission.rawValue, false),
            ("test.service", CocoaError.Code.xpcConnectionInterrupted.rawValue, false),
        ] {
            var current = NSObject()
            var resets = 0
            var attempts = 0
            do {
                _ = try await StudioStatusReadOrder.readCurrentStatus(
                    current: { current },
                    reconnect: {
                        resets += 1
                        current = NSObject()
                    }
                ) { _ -> Int in
                    attempts += 1
                    guard attempts <= 2 else { return -1 }
                    throw NSError(domain: domain, code: code)
                }
                Issue.record("A persistent status failure must reach the caller")
            } catch {
                #expect((error as NSError).domain == domain)
                #expect((error as NSError).code == code)
            }
            #expect(resets == (retryable ? 1 : 0))
            #expect(attempts == resets + 1)
        }
    }
}
