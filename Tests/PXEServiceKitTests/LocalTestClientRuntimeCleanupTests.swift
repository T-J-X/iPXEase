import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Hosted Local Test Boot cleanup")
struct LocalTestClientRuntimeCleanupTests {
    @Test("server Stop reaches the owned client independently of a held mutation")
    func stopBypassesHeldMutation() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let client = fixture.runtime.inProcessClientIdentity
        _ = try await fixture.policy.claimInitialOwner(operationID: UUID(), proof: Data([1]), client: client)
        try await fixture.runtime.beginHeldMutationForTesting()
        let request = DaemonXPCRequest(payload: .stop(.init(reason: "Inert cleanup regression")))
        let stop = Task { await fixture.runtime.handle(request, client: client) }
        do {
            try await waitUntil { await fixture.launcher.stopCalls == 1 }
            #expect(await fixture.runtime.mutationWaiterCountForTesting() == 0)
            await fixture.launcher.release()
            let response = await stop.value
            #expect(response.failure == nil)
            await fixture.runtime.endHeldMutationForTesting()
        } catch {
            await fixture.launcher.release()
            await fixture.runtime.endHeldMutationForTesting()
            stop.cancel()
            _ = await stop.value
            throw error
        }
    }

    @Test("shutdown surfaces physical client cleanup failure and permits an explicit retry")
    func shutdownRetainsCleanupFailure() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        await fixture.launcher.release()
        await fixture.launcher.setFailure(true)
        await #expect(throws: ServiceError.self) { try await fixture.runtime.shutdown() }
        #expect(await fixture.launcher.stopCalls == 1)
        await fixture.launcher.setFailure(false)
        try await fixture.runtime.shutdown()
        #expect(await fixture.launcher.stopCalls == 2)
    }

    @Test("client cleanup has bounded admission even when ordinary mutation slots are full")
    func clientStopBypassesOrdinarySaturation() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let client = fixture.runtime.inProcessClientIdentity
        _ = try await fixture.policy.claimInitialOwner(operationID: UUID(), proof: Data([1]), client: client)
        try await fixture.runtime.beginHeldMutationForTesting()
        let mutations = (0..<6).map { _ in Task {
            await fixture.runtime.handle(DaemonXPCRequest(payload: .launchTestClient(
                .init(interfaceName: "en7", firmware: .uefiX64, captureImageID: nil))), client: client)
        } }
        var cleanups: [Task<DaemonXPCResponse, Never>] = []
        do {
            try await waitUntil { await fixture.runtime.mutationWaiterCountForTesting() == 6 }
            for expectedCalls in 1...2 {
                cleanups.append(Task { await fixture.runtime.handle(DaemonXPCRequest(
                    payload: .stopTestClient(.init())), client: client) })
                try await waitUntil { await fixture.launcher.stopCalls == expectedCalls }
            }
            let overflow = await fixture.runtime.handle(DaemonXPCRequest(
                payload: .stopTestClient(.init())), client: client)
            #expect(overflow.failure?.code == "busy")
            #expect(await fixture.launcher.stopCalls == 2)
            await fixture.launcher.release()
            for cleanup in cleanups { #expect(await cleanup.value.failure == nil) }
            for mutation in mutations { mutation.cancel() }
            await fixture.runtime.endHeldMutationForTesting()
            for mutation in mutations { _ = await mutation.value }
        } catch {
            await fixture.launcher.release()
            for mutation in mutations { mutation.cancel() }
            await fixture.runtime.endHeldMutationForTesting()
            for mutation in mutations { _ = await mutation.value }
            for cleanup in cleanups { cleanup.cancel(); _ = await cleanup.value }
            throw error
        }
    }

    private func waitUntil(_ predicate: () async -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !(await predicate()) {
            guard ContinuousClock.now < deadline else { throw FixtureFailure.timedOut }
            try await Task.sleep(for: .milliseconds(1))
        }
    }
    private enum FixtureFailure: Error { case timedOut }
    private struct Fixture: Sendable {
        let root: URL
        let policy: ManagementOwnerPolicy
        let launcher: InertLauncher
        let runtime: DaemonServiceRuntime
        init() throws {
            root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
                .appendingPathComponent("IPXeaseLocalCleanupFixture-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            policy = ManagementOwnerPolicy(store: ManagementPolicyStore(
                databaseURL: root.appendingPathComponent("State/management.sqlite3")),
                verifier: Verifier(), accountResolver: Accounts())
            launcher = InertLauncher()
            runtime = DaemonServiceRuntime(baseRoot: root, managementPolicy: policy,
                localTestClientLauncher: launcher)
        }
        func remove() { try? FileManager.default.removeItem(at: root) }
    }
    private struct Verifier: ManagementAuthorizationVerifying {
        func verifyInitialOwnerProof(_ proof: Data, callerUserIdentifier: UInt32) throws -> String {
            guard proof == Data([1]) else { throw ServiceError.managementOwnerMismatch }
            return "inert-local-test-cleanup-proof"
        }
    }
    private struct Accounts: LocalAccountIdentityResolving {
        func accountIdentifier(for userIdentifier: UInt32) throws -> UUID {
            guard userIdentifier == geteuid() else { throw ServiceError.managementOwnerMismatch }
            return UUID(uuidString: "6C8D6E13-DA69-49F0-8CCE-9C97B360D88A")!
        }
    }
    private actor InertLauncher: LocalTestClientLaunching {
        private(set) var stopCalls = 0
        private var failure = false
        private var released = false
        private var continuations: [CheckedContinuation<Void, Never>] = []
        func launch(payload: DaemonTestClientLaunchPayload, authority: ValidatedLocalTestClientAuthority,
                    checks: LocalTestClientAuthorityChecks) throws -> TestClientStatus {
            throw ServiceError.invalidConfiguration("This cleanup fixture never launches a client.")
        }
        func stop(reason: String) async throws -> TestClientStatus {
            stopCalls += 1
            if !released { await withCheckedContinuation { continuations.append($0) } }
            if failure { throw ServiceError.invalidConfiguration("Injected physical cleanup failure") }
            return TestClientStatus(running: false)
        }
        func status() -> TestClientStatus { TestClientStatus(running: false) }
        func capabilities() -> LocalTestBootCapabilities { .unavailable("Inert cleanup fixture") }
        func setFailure(_ value: Bool) { failure = value }
        func release() {
            released = true
            let held = continuations; continuations.removeAll()
            for continuation in held { continuation.resume() }
        }
    }
}
