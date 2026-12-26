import CoreServices
import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Bounded filesystem event delivery", .timeLimit(.minutes(1)))
struct LibrarySourceEventStreamTests {
    @Test("event subscription paths follow the authorized descriptor through ancestor aliases")
    func physicalDeviceRelativePath() throws {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent("IPXease-event-path-\(UUID().uuidString)")
        let physical = parent.appendingPathComponent("physical/child", isDirectory: true)
        try FileManager.default.createDirectory(at: physical, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        try FileManager.default.createSymbolicLink(at: parent.appendingPathComponent("alias"),
            withDestinationURL: parent.appendingPathComponent("physical"))
        let descriptor = Darwin.open(parent.appendingPathComponent("alias/child").path,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        try #require(descriptor >= 0)
        defer { Darwin.close(descriptor) }
        #expect(LibrarySourceEventStreamFactory.eventRelativePath(rootDescriptor: descriptor, volumeRoot: parent) == "physical/child")
        #expect(LibrarySourceEventStreamFactory.eventRelativePath(rootDescriptor: descriptor, volumeRoot: physical) == "")
        #expect(LibrarySourceEventStreamFactory.eventRelativePath(rootDescriptor: descriptor,
            volumeRoot: parent.appendingPathComponent("alias")) == nil)
    }

    @Test("a real temporary folder stream observes fixture changes and drains its read-only grant")
    func realFolderStreamLifecycle() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("IPXease-event-stream-\(UUID().uuidString)", isDirectory: true)
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let original = root.appendingPathComponent("original.iso")
        let bytes = Data([11, 22, 33])
        try bytes.write(to: original)
        let access = EventAccessCounter()
        let recorder = EventDeliveryRecorder()
        // This recorder deliberately retains its first callback in the other
        // tests. The native stream case observes without holding delivery.
        await recorder.release()
        let source = LibrarySource(name: "Owned test folder", bookmarkData: Data("fixture-grant".utf8),
            folderDisplayHint: "Selected folder")
        let factory = LibrarySourceEventStreamFactory(resolver: EventFixtureResolver(root: root, access: access))
        let session = try await factory.open(source, checkpoint: nil, unfinished: false) {
            await recorder.receive($0)
        }
        do {
            #expect(session.requiresBaseline)
            #expect(access.closedCount() == 0)
            try Data([44]).write(to: root.appendingPathComponent("created.iso"))
            if session.observationMode == .eventHistory {
                try await eventWait { await recorder.batches().isEmpty == false }
                #expect(await recorder.batches().contains { $0.cursor != nil })
            } else {
                #expect(session.observationMode == .polling)
                #expect(session.captureCursor() == nil)
            }
            await session.close()
            await session.close()
            #expect(access.closedCount() == 1)
            let delivered = await recorder.batches().count
            try Data([55]).write(to: root.appendingPathComponent("after-close.iso"))
            try await Task.sleep(for: .milliseconds(300))
            #expect(await recorder.batches().count == delivered)
            #expect(try Data(contentsOf: original) == bytes)
        } catch {
            await session.close()
            throw error
        }
    }

    @Test("device cursor query uses POSIX 1970 seconds despite the CFAbsoluteTime typedef",
           arguments: [0.0, 978_307_200.0, 1_790_760_000.0])
    func posixCursorEpoch(seconds: Double) throws {
        let spy = EventTimeSpy()
        let history = UUID()
        let cursor = LibrarySourceEventStreamFactory.deviceCursor(device: 13, historyID: history,
            at: Date(timeIntervalSince1970: seconds)) { _, time in
                spy.record(time)
                return 99
            }
        #expect(spy.value() == seconds)
        #expect(cursor?.eventID == 99)
        #expect(cursor?.volumeHistoryID == history)
    }

    @Test("bursts have one pending batch and loss/root ID zero retains high water")
    func boundedCoalescingAndLoss() async throws {
        let recorder = EventDeliveryRecorder()
        let history = UUID()
        let bridge = FolderEventDeliveryBridge(historyID: history) { await recorder.receive($0) }
        do {
            eventFeed(bridge, flag: FSEventStreamEventFlags(kFSEventStreamEventFlagItemModified), id: 1)
            try await eventWait { await recorder.batches().count == 1 }
            for id in 2...1_000 {
                eventFeed(bridge, flag: FSEventStreamEventFlags(kFSEventStreamEventFlagItemModified), id: UInt64(id))
            }
            eventFeed(bridge, flag: FSEventStreamEventFlags(kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagRootChanged), id: 0)
            #expect(await recorder.batches().count == 1)
            await recorder.release()
            try await eventWait { await recorder.batches().count == 2 }
            let second = try #require(await recorder.batches().last)
            #expect(second.cursor?.eventID == 1_000)
            #expect(second.cursor?.volumeHistoryID == history)
            #expect(second.requiresBaseline)
            #expect(second.rootChanged)
            await bridge.close()
            eventFeed(bridge, flag: FSEventStreamEventFlags(kFSEventStreamEventFlagItemModified), id: 1_001)
            try await Task.sleep(for: .milliseconds(25))
            #expect(await recorder.batches().count == 2)
        } catch {
            await recorder.release()
            await bridge.close()
            throw error
        }
    }

    @Test("close waits for the physical callback task and history marker alone is passive")
    func physicalCallbackDrain() async throws {
        let recorder = EventDeliveryRecorder()
        let bridge = FolderEventDeliveryBridge(historyID: UUID()) { await recorder.receive($0) }
        eventFeed(bridge, flag: FSEventStreamEventFlags(kFSEventStreamEventFlagHistoryDone), id: 10)
        try await Task.sleep(for: .milliseconds(25))
        #expect(await recorder.batches().isEmpty)
        eventFeed(bridge, flag: FSEventStreamEventFlags(kFSEventStreamEventFlagItemCreated), id: 11)
        let closed = EventClosedFlag()
        var closeTask: Task<Void, Never>?
        do {
            try await eventWait { await recorder.batches().count == 1 }
            let task = Task { await bridge.close(); await closed.markClosed() }
            closeTask = task
            try await Task.sleep(for: .milliseconds(25))
            #expect(await closed.isClosed() == false)
            await recorder.release()
            await task.value
            #expect(await closed.isClosed())
        } catch {
            await recorder.release()
            await closeTask?.value
            await bridge.close()
            throw error
        }
    }
}

private func eventFeed(_ bridge: FolderEventDeliveryBridge, flag: FSEventStreamEventFlags, id: UInt64) {
    [flag].withUnsafeBufferPointer { flags in
        [id].withUnsafeBufferPointer { ids in
            bridge.receive(count: 1, flags: flags.baseAddress!, ids: ids.baseAddress!)
        }
    }
}
private enum EventWaitFailure: Error { case timedOut }
private func eventWait(_ condition: @escaping @Sendable () async -> Bool) async throws {
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    while ContinuousClock.now < deadline {
        if await condition() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
    throw EventWaitFailure.timedOut
}
private actor EventClosedFlag {
    private var closed = false
    func markClosed() { closed = true }
    func isClosed() -> Bool { closed }
}
private actor EventDeliveryRecorder {
    private var log: [FolderSourceEventBatch] = []
    private var waiter: CheckedContinuation<Void, Never>?
    private var released = false
    func batches() -> [FolderSourceEventBatch] { log }
    func receive(_ batch: FolderSourceEventBatch) async {
        log.append(batch)
        if log.count == 1 && !released {
            await withCheckedContinuation { waiter = $0 }
        }
    }
    func release() {
        released = true
        waiter?.resume()
        waiter = nil
    }
}

private final class EventTimeSpy: @unchecked Sendable {
    private let lock = NSLock()
    private var time: Double?
    func record(_ time: Double) { lock.withLock { self.time = time } }
    func value() -> Double? { lock.withLock { time } }
}

private struct EventFixtureResolver: LibrarySourceAccessResolving {
    let root: URL
    let access: EventAccessCounter
    func resolve(_ source: LibrarySource) throws -> ResolvedLibrarySourceAccess {
        .init(rootURL: root, endAccess: { access.didClose() })
    }
}

private final class EventAccessCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var closed = 0
    func didClose() { lock.withLock { closed += 1 } }
    func closedCount() -> Int { lock.withLock { closed } }
}
