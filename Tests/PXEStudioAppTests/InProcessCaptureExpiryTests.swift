import Foundation
import PXEServiceKit
import Testing
@testable import PXEStudioApp

@Suite("Composite hardware-test lifetime")
@MainActor
struct InProcessCaptureExpiryTests {
    @Test("expiry executes cleanup once and releases the run ownership")
    func expiresOnce() async throws {
        let lifetime = InProcessCaptureExpiry()
        var expirations = 0
        try lifetime.arm(until: ContinuousClock().now.advanced(by: .milliseconds(5))) {
            expirations += 1
        }
        do {
            try await waitUntil { !lifetime.isArmed }
            #expect(expirations == 1)
        } catch {
            await lifetime.cancelAndJoin()
            throw error
        }
    }

    @Test("Stop cancels a future expiry and permits a new bounded run")
    func cancelsSleepingExpiry() async throws {
        let lifetime = InProcessCaptureExpiry()
        var expirations = 0
        try lifetime.arm(until: ContinuousClock().now.advanced(by: .seconds(60))) {
            expirations += 1
        }
        await lifetime.cancelAndJoin()
        #expect(!lifetime.isArmed)
        #expect(expirations == 0)
        try lifetime.arm(until: ContinuousClock().now.advanced(by: .milliseconds(5))) {
            expirations += 1
        }
        do {
            try await waitUntil { !lifetime.isArmed }
            #expect(expirations == 1)
        } catch {
            await lifetime.cancelAndJoin()
            throw error
        }
    }

    @Test("Stop joins expiry cleanup that has already begun before allowing another run")
    func joinsPhysicalExpiryCleanup() async throws {
        let lifetime = InProcessCaptureExpiry()
        let gate = CleanupGate()
        var events: [String] = []
        var joinStarted = false
        var joined = false
        var joinTask: Task<Void, Never>?
        defer { gate.release(); joinTask?.cancel() }
        try lifetime.arm(until: ContinuousClock().now.advanced(by: .milliseconds(5))) {
            events.append("cleanup-start")
            await gate.wait()
            events.append("cleanup-finish")
        }
        do {
            try await waitUntil { gate.isWaiting }
            joinTask = Task {
                joinStarted = true
                await lifetime.cancelAndJoin()
                joined = true
            }
            try await waitUntil { joinStarted }
            #expect(lifetime.isArmed)
            #expect(!joined)
            #expect(throws: ServiceError.self) {
                try lifetime.arm(until: ContinuousClock().now) {
                    events.append("incorrect-replacement")
                }
            }
            gate.release()
            try await waitUntil { joined }
            await joinTask?.value
            #expect(!lifetime.isArmed)
            #expect(events == ["cleanup-start", "cleanup-finish"])
        } catch {
            gate.release()
            await lifetime.cancelAndJoin()
            await joinTask?.value
            throw error
        }
    }

    private func waitUntil(condition: @MainActor () -> Bool) async throws {
        let deadline = ContinuousClock().now.advanced(by: .seconds(2))
        while !condition() {
            guard ContinuousClock().now < deadline else { throw Timeout() }
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    private struct Timeout: Error {}

    @MainActor
    private final class CleanupGate {
        private var continuation: CheckedContinuation<Void, Never>?
        var isWaiting: Bool { continuation != nil }

        func wait() async {
            await withCheckedContinuation { continuation = $0 }
        }

        func release() {
            let pending = continuation
            continuation = nil
            pending?.resume()
        }
    }
}
