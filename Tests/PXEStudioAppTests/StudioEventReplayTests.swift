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
