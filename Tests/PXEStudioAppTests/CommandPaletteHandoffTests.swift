import AppKit
import Testing
@testable import PXEStudioApp

@MainActor
@Suite("Command palette sheet handoff")
struct CommandPaletteHandoffTests {
    @Test("the selected action waits for attachment to clear and executes once")
    func waitsForDetachment() async {
        let fixture = HandoffFixture()
        let handoff = fixture.makeHandoff {
            fixture.waits += 1
            if fixture.waits == 3 { fixture.attachment = .ready }
        }

        let outcome = await fixture.perform(handoff)

        #expect(outcome == .performed)
        #expect(fixture.waits == 3)
        #expect(fixture.actions == 1)
    }

    @Test("an unrelated replacement sheet cancels the selected action")
    func replacementSheet() async {
        let fixture = HandoffFixture()
        let handoff = fixture.makeHandoff {
            fixture.waits += 1
            fixture.attachment = .invalidated
        }

        let outcome = await fixture.perform(handoff)

        #expect(outcome == .cancelled)
        #expect(fixture.waits == 1)
        #expect(fixture.actions == 0)
    }

    @Test("an invalid origin never starts waiting or performs an action")
    func initiallyInvalidated() async {
        let fixture = HandoffFixture()
        fixture.attachment = .invalidated
        let handoff = fixture.makeHandoff { fixture.waits += 1 }

        let outcome = await fixture.perform(handoff)

        #expect(outcome == .cancelled)
        #expect(fixture.waits == 0)
        #expect(fixture.actions == 0)
    }

    @Test("a newer request cancels the old action even when its palette has detached")
    func requestSupersededWhileWaiting() async {
        let fixture = HandoffFixture()
        let handoff = fixture.makeHandoff {
            fixture.waits += 1
            fixture.isCurrent = false
            fixture.attachment = .ready
        }

        let outcome = await fixture.perform(handoff)

        #expect(outcome == .cancelled)
        #expect(fixture.waits == 1)
        #expect(fixture.actions == 0)
    }

    @Test("request validity is rechecked immediately before performing a ready action")
    func finalRequestRecheck() async {
        let fixture = HandoffFixture()
        fixture.attachment = .ready
        var validityChecks = 0
        let handoff = fixture.makeHandoff { fixture.waits += 1 }

        let outcome = await handoff.performWhenDetached(
            isCurrent: {
                validityChecks += 1
                return validityChecks == 1
            },
            perform: { fixture.actions += 1 }
        )

        #expect(outcome == .cancelled)
        #expect(validityChecks == 2)
        #expect(fixture.waits == 0)
        #expect(fixture.actions == 0)
    }

    @Test("cancellation wins when the attachment waiter returns ready without throwing")
    func cancellationAfterWaitReturns() async {
        let fixture = HandoffFixture()
        let handoff = fixture.makeHandoff {
            fixture.waits += 1
            fixture.attachment = .ready
            withUnsafeCurrentTask { $0?.cancel() }
        }
        let task = Task { @MainActor in await fixture.perform(handoff) }

        let outcome = await task.value

        #expect(outcome == .cancelled)
        #expect(fixture.waits == 1)
        #expect(fixture.actions == 0)
    }

    @Test("an already cancelled task cannot perform an immediately ready action")
    func cancellationBeforeStart() async {
        let fixture = HandoffFixture()
        fixture.attachment = .ready
        let handoff = fixture.makeHandoff { fixture.waits += 1 }
        let task = Task { @MainActor in await fixture.perform(handoff) }
        task.cancel()

        let outcome = await task.value

        #expect(outcome == .cancelled)
        #expect(fixture.waits == 0)
        #expect(fixture.actions == 0)
    }

    @Test("a cancelled attachment wait never performs the action")
    func cancelledWait() async {
        let fixture = HandoffFixture()
        let handoff = fixture.makeHandoff {
            fixture.waits += 1
            throw CancellationError()
        }

        let outcome = await fixture.perform(handoff)

        #expect(outcome == .cancelled)
        #expect(fixture.waits == 1)
        #expect(fixture.actions == 0)
    }

    @Test("an attached palette times out at the request bound without performing")
    func boundedTimeout() async {
        let fixture = HandoffFixture()
        let startedAt = fixture.instant
        let handoff = fixture.makeHandoff {
            fixture.waits += 1
            fixture.instant = fixture.instant.advanced(by: .milliseconds(500))
        }

        let outcome = await fixture.perform(handoff)

        #expect(outcome == .timedOut)
        #expect(fixture.waits == 4)
        #expect(startedAt.duration(to: fixture.instant) == .seconds(2))
        #expect(fixture.actions == 0)
    }

    @Test("a palette detaching after the request expires cannot resume its action")
    func detachmentAfterDeadline() async {
        let fixture = HandoffFixture()
        let handoff = fixture.makeHandoff {
            fixture.waits += 1
            fixture.instant = fixture.instant.advanced(by: .seconds(3))
            fixture.attachment = .ready
        }

        let outcome = await fixture.perform(handoff)

        #expect(outcome == .timedOut)
        #expect(fixture.waits == 1)
        #expect(fixture.actions == 0)
    }

    @Test("a consumed request cannot execute its selected action a second time")
    func consumedRequest() async {
        let fixture = HandoffFixture()
        fixture.attachment = .ready
        let handoff = fixture.makeHandoff { fixture.waits += 1 }

        let first = await fixture.perform(handoff)
        let second = await fixture.perform(handoff)

        #expect(first == .performed)
        #expect(second == .alreadyStarted)
        #expect(fixture.actions == 1)
    }

    @Test("a second caller cannot queue another action while the request is waiting")
    func inFlightRequestIsSingleUse() async throws {
        let fixture = HandoffFixture()
        let releaseWait = AsyncStream<Void>.makeStream()
        let handoff = fixture.makeHandoff {
            fixture.waits += 1
            for await _ in releaseWait.stream { break }
            fixture.attachment = .ready
        }
        var firstOutcome: StudioCommandPaletteHandoff.Outcome?
        let firstTask = Task { @MainActor in firstOutcome = await fixture.perform(handoff) }
        defer {
            firstTask.cancel()
            releaseWait.continuation.finish()
        }
        let entryDeadline = ContinuousClock.now.advanced(by: .seconds(2))
        while fixture.waits == 0, firstOutcome == nil, ContinuousClock.now < entryDeadline {
            await Task.yield()
        }
        try #require(fixture.waits == 1)

        var secondOutcome: StudioCommandPaletteHandoff.Outcome?
        let secondTask = Task { @MainActor in secondOutcome = await fixture.perform(handoff) }
        defer { secondTask.cancel() }
        let duplicateDeadline = ContinuousClock.now.advanced(by: .seconds(2))
        while secondOutcome == nil, fixture.waits == 1, ContinuousClock.now < duplicateDeadline {
            await Task.yield()
        }
        let second = try #require(secondOutcome)
        releaseWait.continuation.finish()
        let completionDeadline = ContinuousClock.now.advanced(by: .seconds(2))
        while firstOutcome == nil, ContinuousClock.now < completionDeadline { await Task.yield() }
        let first = try #require(firstOutcome)

        #expect(first == .performed)
        #expect(second == .alreadyStarted)
        #expect(fixture.waits == 1)
        #expect(fixture.actions == 1)
    }

    @Test("missing and unregistered workspaces cannot establish a native handoff")
    func unknownWorkspace() {
        let unknown = makeWindow()
        defer { unknown.close() }

        #expect(StudioCommandPaletteHandoff.attachmentState(
            originatingWindow: nil, paletteWindow: nil
        ) == .invalidated)
        #expect(StudioCommandPaletteHandoff.attachmentState(
            originatingWindow: unknown, paletteWindow: nil
        ) == .invalidated)
        #expect(StudioCommandPaletteHandoff(paletteWindow: nil) == nil)
        #expect(StudioCommandPaletteHandoff(paletteWindow: unknown) == nil)
    }

    @Test("a registered workspace with no remaining palette attachment is ready")
    func nativeDetachedWorkspace() {
        let workspace = makeWindow()
        let palette = makeWindow()
        defer { workspace.close(); palette.close() }
        StudioMainWindowFocus.register(workspace)

        #expect(StudioCommandPaletteHandoff.attachmentState(
            originatingWindow: workspace, paletteWindow: palette
        ) == .ready)
        // A supplied native window is not sufficient to create a request:
        // the factory also requires an actual, matching sheet relationship.
        #expect(StudioCommandPaletteHandoff(paletteWindow: palette) == nil)
    }

    @Test("closing the originating workspace invalidates an otherwise detached request")
    func closedWorkspace() {
        let workspace = makeWindow()
        StudioMainWindowFocus.register(workspace)
        workspace.close()

        #expect(StudioCommandPaletteHandoff.attachmentState(
            originatingWindow: workspace, paletteWindow: nil
        ) == .invalidated)
    }

    @Test("releasing the originating workspace invalidates the pending request")
    func releasedWorkspace() {
        weak var observed: NSWindow?
        autoreleasepool {
            let workspace = makeWindow()
            observed = workspace
            StudioMainWindowFocus.register(workspace)
        }

        #expect(observed == nil)
        #expect(StudioCommandPaletteHandoff.attachmentState(
            originatingWindow: observed, paletteWindow: nil
        ) == .invalidated)
    }

    private func makeWindow() -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: .init(x: 0, y: 0, width: 900, height: 620),
            styleMask: [.titled], backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        return window
    }
}

@MainActor
private final class HandoffFixture {
    var attachment = StudioCommandPaletteHandoff.AttachmentState.waiting
    var instant = ContinuousClock().now
    var isCurrent = true
    var waits = 0
    var actions = 0

    func makeHandoff(
        wait: @escaping @MainActor () async throws -> Void
    ) -> StudioCommandPaletteHandoff {
        StudioCommandPaletteHandoff(
            attachmentState: { self.attachment },
            currentTime: { self.instant },
            waitForAttachmentChange: wait
        )
    }

    func perform(_ handoff: StudioCommandPaletteHandoff) async -> StudioCommandPaletteHandoff.Outcome {
        await handoff.performWhenDetached(
            isCurrent: { self.isCurrent },
            perform: { self.actions += 1 }
        )
    }
}
