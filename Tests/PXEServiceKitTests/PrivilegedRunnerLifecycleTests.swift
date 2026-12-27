import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Privileged runner lifecycle", .serialized)
struct PrivilegedRunnerLifecycleTests {
    private let now = Date(timeIntervalSince1970: 2_000_000_000)

    private var owner: DaemonXPCClientIdentity {
        identity(pid: 41_001, uid: 501, generation: 1)
    }

    private var replacementConnection: DaemonXPCClientIdentity {
        identity(pid: 41_001, uid: 501, generation: 2)
    }

    private var foreignProcess: DaemonXPCClientIdentity {
        identity(pid: 41_002, uid: 501, generation: 3)
    }

    private var foreignAccount: DaemonXPCClientIdentity {
        identity(pid: 41_003, uid: 502, generation: 4)
    }

    private var account: DaemonUserAccount {
        DaemonUserAccount(userName: "operator", groupName: "staff")
    }

    private var context: RunnerClientContext {
        context(home: URL(
            fileURLWithPath: "/Users/operator",
            isDirectory: true
        ))
    }

    private func identity(
        pid: Int32,
        uid: UInt32,
        generation: UInt8
    ) -> DaemonXPCClientIdentity {
        DaemonXPCClientIdentity(
            processIdentifier: pid,
            effectiveUserIdentifier: uid,
            connectionGeneration: UUID(uuid: (
                0, 0, 0, 0, 0, 0, 0, 0,
                0, 0, 0, 0, 0, 0, 0, generation
            ))
        )
    }

    private func context(home: URL) -> RunnerClientContext {
        RunnerClientContext(
            userIdentifier: owner.effectiveUserIdentifier,
            primaryGroupIdentifier: 20,
            account: account,
            homeDirectory: home
        )
    }

    private func startPayload() -> DaemonStartPayload {
        DaemonStartPayload(
            interfaceName: "en0",
            address: "192.0.2.2",
            httpPort: 8_080,
            proxyModeOnly: true,
            qualificationCapture: nil,
            proxyDHCPHostedByRunner: false,
            hostsProxyDHCPForUserAccount: account
        )
    }

    private func miniTFTPPayload(
        context: RunnerClientContext
    ) throws -> DaemonMiniTFTPPayloadInstall {
        DaemonMiniTFTPPayloadInstall(
            manifest: MiniTFTPPayloadManifest(entries: [
                try .init(
                    relativePath: "undionly.kpxe",
                    sha256: String(repeating: "a", count: 64),
                    byteCount: 1
                ),
                try .init(
                    relativePath: "snponly-unsigned.efi",
                    sha256: String(repeating: "b", count: 64),
                    byteCount: 1
                ),
            ]),
            payloadRoot: context.miniTFTPPayloadRoot
        )
    }

    private func request(
        _ payload: DaemonXPCRequestPayload,
        at date: Date
    ) -> DaemonXPCRequest {
        DaemonXPCRequest(
            issuedAt: date,
            deadline: date.addingTimeInterval(60),
            payload: payload
        )
    }

    private func expectedTeardownFailure(
        reason: String,
        component: String,
        cause: ServiceError
    ) -> ServiceError {
        .commandFailed(
            executable: "privileged runner teardown",
            status: -1,
            message: "\(reason) \(component): \(cause.localizedDescription)"
        )
    }

    @Test("Start launches only exact account-bound proxy-DHCP and projects no control plane")
    func exactStartAndPureProjection() async throws {
        let fixture = Fixture(initializedAt: now)

        let snapshot = try await fixture.lifecycle.start(
            startPayload(),
            client: owner,
            resolvedClientContext: context,
            at: now
        )

        let proxyState = await fixture.proxy.state()
        #expect(proxyState.startCount == 1)
        #expect(proxyState.stopCount == 0)
        #expect(proxyState.running)
        #expect(proxyState.configurations.count == 1)
        let configuration = try #require(proxyState.configurations.first)
        #expect(configuration.interfaceName == "en0")
        #expect(configuration.serverAddress == "192.0.2.2")
        #expect(configuration.subnetNetwork == "192.0.2.0")
        #expect(configuration.runtimeFileOwnerUserIdentifier == 501)
        #expect(configuration.dropsToUserAccount?.userName == "operator")
        #expect(configuration.dropsToUserAccount?.groupName == "staff")
        let rendered = try configuration.renderedDNSMasqConfiguration()
        #expect(rendered.contains("port=0\n"))
        #expect(rendered.contains("user=operator\n"))
        #expect(rendered.contains("group=staff\n"))
        #expect(rendered.contains("dhcp-range=192.0.2.0,proxy,255.255.255.0\n"))
        #expect(!rendered.contains("enable-tftp"))
        #expect(!rendered.contains("dhcp-authoritative"))

        #expect(PrivilegedRunnerLifecycle.handledKinds == [
            .snapshot, .start, .stop, .heartbeat,
            .localTestClientBridgeCapabilities, .prepareLocalTestClientBridge,
            .registerLocalTestClientBridge, .revokeLocalTestClientBridge, .localTestClientBridgeStatus,
            .launchTestClient, .stopTestClient, .testClientStatus,
            .installMiniTFTPPayload, .clearMiniTFTPPayload,
        ])
        #expect(snapshot.state == .running)
        #expect(snapshot.configuration == nil)
        #expect(snapshot.images.isEmpty)
        #expect(snapshot.profiles.isEmpty)
        #expect(snapshot.sessions.availability == .unavailable)
        #expect(snapshot.sessions.value == nil)
        #expect(snapshot.importJobs.isEmpty)
        #expect(snapshot.diagnostics.isEmpty)
        #expect(snapshot.throughput.availability == .unavailable)
        #expect(snapshot.activeTransferCount.availability == .unavailable)
        #expect(snapshot.activeBootMenu == nil)
        #expect(Set(snapshot.services.map(\.kind)) == [.proxyDHCP, .tftp])
        #expect(snapshot.services.allSatisfy { $0.activeGeneration == nil })
    }

    @Test("poisoned legacy and current databases are neither opened nor changed")
    func poisonedDatabasesAreOutsideRunnerLifecycle() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(
            "privileged-runner-poison-\(UUID().uuidString)",
            isDirectory: true
        )
        defer { try? FileManager.default.removeItem(at: home) }
        let poisonedContext = context(home: home)
        let root = poisonedContext.dataRoot
        let library = root.appendingPathComponent("Library", isDirectory: true)
        let state = root.appendingPathComponent("State", isDirectory: true)
        try FileManager.default.createDirectory(
            at: library,
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: state,
            withIntermediateDirectories: true
        )
        let poisonedFiles = [
            root.appendingPathComponent("catalog.sqlite3"),
            library.appendingPathComponent("catalog.sqlite3"),
            state.appendingPathComponent("management.sqlite3"),
            state.appendingPathComponent("service-events.sqlite3"),
            state.appendingPathComponent("qualification-evidence.json"),
        ]
        for (index, file) in poisonedFiles.enumerated() {
            try Data([0, 255, UInt8(index), 127, 0]).write(to: file)
        }
        let originalBytes = try poisonedFiles.map { try Data(contentsOf: $0) }
        let fixture = Fixture(initializedAt: now)

        _ = try await fixture.lifecycle.start(
            startPayload(),
            client: owner,
            resolvedClientContext: poisonedContext,
            at: now
        )
        let snapshot = try await fixture.lifecycle.snapshot(
            client: owner,
            at: now.addingTimeInterval(1)
        )

        #expect(snapshot.state == .running)
        #expect(snapshot.images.isEmpty)
        #expect(snapshot.profiles.isEmpty)
        #expect(snapshot.diagnostics.isEmpty)
        for (index, file) in poisonedFiles.enumerated() {
            #expect(try Data(contentsOf: file) == originalBytes[index])
        }
    }

    @Test("full XPC identity owns Start Snapshot Stop heartbeat and mini-TFTP")
    func fullConnectionIdentityOwnsLifecycle() async throws {
        let fixture = Fixture(initializedAt: now)
        _ = try await fixture.lifecycle.start(
            startPayload(),
            client: owner,
            resolvedClientContext: context,
            at: now
        )

        await #expect(throws: ServiceError.serviceAlreadyRunning) {
            _ = try await fixture.lifecycle.start(
                startPayload(),
                client: owner,
                resolvedClientContext: context,
                at: now.addingTimeInterval(1)
            )
        }
        for client in [replacementConnection, foreignProcess, foreignAccount] {
            await #expect(throws: ServiceError.leaseRejected) {
                _ = try await fixture.lifecycle.start(
                    startPayload(),
                    client: client,
                    resolvedClientContext: context,
                    at: now.addingTimeInterval(1)
                )
            }
            await #expect(throws: ServiceError.leaseRejected) {
                _ = try await fixture.lifecycle.snapshot(
                    client: client,
                    at: now.addingTimeInterval(1)
                )
            }
            await #expect(throws: ServiceError.leaseRejected) {
                _ = try await fixture.lifecycle.stop(
                    .init(reason: "foreign stop"),
                    client: client,
                    at: now.addingTimeInterval(1)
                )
            }
        }
        await #expect(throws: ServiceError.leaseRejected) {
            _ = try await fixture.lifecycle.heartbeat(
                .init(processIdentifier: owner.processIdentifier),
                client: replacementConnection,
                at: now.addingTimeInterval(1)
            )
        }
        await #expect(throws: ServiceError.leaseRejected) {
            _ = try await fixture.lifecycle.installMiniTFTPPayload(
                miniTFTPPayload(context: context),
                client: replacementConnection,
                resolvedClientContext: context,
                at: now.addingTimeInterval(1)
            )
        }
        await #expect(throws: ServiceError.leaseRejected) {
            try await fixture.lifecycle.clearMiniTFTPPayload(
                client: replacementConnection,
                at: now.addingTimeInterval(1)
            )
        }

        let exactSnapshot = try await fixture.lifecycle.snapshot(
            client: owner,
            at: now.addingTimeInterval(1)
        )
        #expect(exactSnapshot.state == .running)
        let stopped = try await fixture.lifecycle.stop(
            .init(reason: "owner stop"),
            client: owner,
            at: now.addingTimeInterval(2)
        )
        #expect(stopped.state == .stopped)
        #expect((await fixture.proxy.state()).startCount == 1)
    }

    @Test("heartbeat validates claimed PID and expires into complete teardown with or without a clock shift",
          arguments: [false, true])
    func heartbeatAndExpiry(clockShift: Bool) async throws {
        let clock = RunnerLeaseTestClock()
        let fixture = Fixture(leaseTimeToLive: 5, initializedAt: now, leaseNow: clock.read)
        _ = try await fixture.lifecycle.start(
            startPayload(),
            client: owner,
            resolvedClientContext: context,
            at: now
        )

        await #expect(throws: ServiceError.leaseRejected) {
            _ = try await fixture.lifecycle.heartbeat(
                .init(processIdentifier: owner.processIdentifier + 1),
                client: owner,
                at: now.addingTimeInterval(1)
            )
        }
        clock.advance(seconds: 1)
        let alive = try await fixture.lifecycle.heartbeat(
            .init(processIdentifier: owner.processIdentifier),
            client: owner,
            at: now.addingTimeInterval(clockShift ? 3_600 : 1)
        )
        #expect(alive.state == .running)

        clock.advance(seconds: clockShift ? 5 : 6)
        await #expect(throws: ServiceError.leaseRejected) {
            _ = try await fixture.lifecycle.heartbeat(
                .init(processIdentifier: owner.processIdentifier),
                client: owner,
                at: now.addingTimeInterval(clockShift ? -3_600 : 7)
            )
        }
        let stopped = try await fixture.lifecycle.snapshot(
            client: replacementConnection,
            at: now.addingTimeInterval(clockShift ? -3_600 : 7)
        )
        #expect(stopped.state == .stopped)
        #expect((await fixture.proxy.state()).stopCount == 1)
        #expect((await fixture.miniTFTP.state()).clearCount == 1)
    }

    @Test("mini-TFTP install clear and observation remain owner-bound")
    func miniTFTPProjectionAndAuthority() async throws {
        let fixture = Fixture(initializedAt: now)
        _ = try await fixture.lifecycle.start(
            startPayload(),
            client: owner,
            resolvedClientContext: context,
            at: now
        )
        let payload = try miniTFTPPayload(context: context)
        let receipt = try await fixture.lifecycle.installMiniTFTPPayload(
            payload,
            client: owner,
            resolvedClientContext: context,
            at: now.addingTimeInterval(1)
        )
        #expect(receipt.boundPort == 69)
        #expect(receipt.entryCount == 2)

        let running = try await fixture.lifecycle.snapshot(
            client: owner,
            at: now.addingTimeInterval(1)
        )
        let tftp = try #require(running.services.first { $0.kind == .tftp })
        #expect(tftp.lifecycle == .running)
        #expect(tftp.processIdentifier == 52_001)
        #expect(tftp.bindEndpoints.map(\.port) == [69])

        await #expect(throws: ServiceError.leaseRejected) {
            _ = try await fixture.lifecycle.installMiniTFTPPayload(
                payload,
                client: replacementConnection,
                resolvedClientContext: context,
                at: now.addingTimeInterval(2)
            )
        }
        await #expect(throws: ServiceError.leaseRejected) {
            try await fixture.lifecycle.clearMiniTFTPPayload(
                client: replacementConnection,
                at: now.addingTimeInterval(2)
            )
        }
        try await fixture.lifecycle.clearMiniTFTPPayload(
            client: owner,
            at: now.addingTimeInterval(2)
        )
        let cleared = try await fixture.lifecycle.snapshot(
            client: owner,
            at: now.addingTimeInterval(2)
        )
        #expect(cleared.services.first { $0.kind == .tftp }?.lifecycle == .stopped)
    }

    @Test("Test Boot launch is disabled and stop/status expose no process or evidence")
    func testBootIsExplicitlyDisabled() async throws {
        let fixture = Fixture(initializedAt: now)
        let launch = request(.launchTestClient(.init(
            interfaceName: "en0",
            firmware: .uefiX64,
            captureImageID: nil
        )), at: now)
        let launchResponse = await fixture.lifecycle.handle(
            launch,
            client: owner,
            resolvedClientContext: nil,
            now: now
        )
        #expect(launchResponse.failure?.code == "invalidRequest")
        #expect(launchResponse.failure?.message.contains(
            PrivilegedRunnerLifecycle.testBootUnavailableReason
        ) == true)

        let stop = request(.stopTestClient(.init()), at: now)
        let stopResponse = await fixture.lifecycle.handle(
            stop,
            client: owner,
            resolvedClientContext: nil,
            now: now
        )
        guard case .testClientStopped(let stopped) = try stopResponse.successPayload(
            for: stop
        ) else {
            Issue.record("expected disabled Test Boot stop projection")
            return
        }
        assertDisabledTestBoot(stopped)

        let status = request(.testClientStatus(.init()), at: now)
        let statusResponse = await fixture.lifecycle.handle(
            status,
            client: owner,
            resolvedClientContext: nil,
            now: now
        )
        guard case .testClientStatus(let observed) = try statusResponse.successPayload(
            for: status
        ) else {
            Issue.record("expected disabled Test Boot status projection")
            return
        }
        assertDisabledTestBoot(observed)
        #expect((await fixture.proxy.state()).startCount == 0)
        #expect((await fixture.miniTFTP.state()).installCount == 0)
    }

    @Test("concurrent and repeated internal teardown is idempotent")
    func teardownIsIdempotent() async throws {
        let fixture = Fixture(initializedAt: now)
        _ = try await fixture.lifecycle.start(
            startPayload(),
            client: owner,
            resolvedClientContext: context,
            at: now
        )
        _ = try await fixture.lifecycle.installMiniTFTPPayload(
            miniTFTPPayload(context: context),
            client: owner,
            resolvedClientContext: context,
            at: now.addingTimeInterval(1)
        )

        async let first: Void = fixture.lifecycle.shutdown(
            at: now.addingTimeInterval(2)
        )
        async let second: Void = fixture.lifecycle.shutdown(
            at: now.addingTimeInterval(2)
        )
        _ = try await (first, second)
        try await fixture.lifecycle.shutdown(at: now.addingTimeInterval(3))

        #expect((await fixture.proxy.state()).stopCount == 1)
        #expect((await fixture.miniTFTP.state()).clearCount == 1)
        let stopped = try await fixture.lifecycle.snapshot(
            client: replacementConnection,
            at: now.addingTimeInterval(3)
        )
        #expect(stopped.state == .stopped)
    }

    @Test("failed explicit Stop remains bound to the exact owner and retries cleanly")
    func explicitStopFailureRetainsExactOwner() async throws {
        let injectedFailure = ServiceError.commandFailed(
            executable: "dnsmasq",
            status: 9,
            message: "injected stop refusal"
        )
        let fixture = Fixture(
            stopFailure: injectedFailure,
            initializedAt: now
        )
        _ = try await fixture.lifecycle.start(
            startPayload(),
            client: owner,
            resolvedClientContext: context,
            at: now
        )

        let firstReason = "retryable explicit stop"
        await #expect(throws: expectedTeardownFailure(
            reason: firstReason,
            component: "proxy-DHCP",
            cause: injectedFailure
        )) {
            _ = try await fixture.lifecycle.stop(
                .init(reason: firstReason),
                client: owner,
                at: now.addingTimeInterval(1)
            )
        }
        let degraded = try await fixture.lifecycle.snapshot(
            client: owner,
            at: now.addingTimeInterval(1)
        )
        #expect(degraded.state == .degraded)
        #expect(degraded.services.first {
            $0.kind == .proxyDHCP
        }?.lifecycle == .failed)

        for client in [replacementConnection, foreignAccount] {
            await #expect(throws: ServiceError.leaseRejected) {
                _ = try await fixture.lifecycle.snapshot(
                    client: client,
                    at: now.addingTimeInterval(2)
                )
            }
            await #expect(throws: ServiceError.leaseRejected) {
                _ = try await fixture.lifecycle.stop(
                    .init(reason: "foreign retry"),
                    client: client,
                    at: now.addingTimeInterval(2)
                )
            }
            await #expect(throws: ServiceError.leaseRejected) {
                _ = try await fixture.lifecycle.start(
                    startPayload(),
                    client: client,
                    resolvedClientContext: context,
                    at: now.addingTimeInterval(2)
                )
            }
        }
        await #expect(throws: ServiceError.serviceAlreadyRunning) {
            _ = try await fixture.lifecycle.start(
                startPayload(),
                client: owner,
                resolvedClientContext: context,
                at: now.addingTimeInterval(2)
            )
        }
        await #expect(throws: ServiceError.leaseRejected) {
            _ = try await fixture.lifecycle.installMiniTFTPPayload(
                miniTFTPPayload(context: context),
                client: owner,
                resolvedClientContext: context,
                at: now.addingTimeInterval(2)
            )
        }

        await fixture.proxy.setStopFailure(nil)
        let stopped = try await fixture.lifecycle.stop(
            .init(reason: "exact-owner retry"),
            client: owner,
            at: now.addingTimeInterval(3)
        )
        #expect(stopped.state == .stopped)
        #expect((await fixture.proxy.state()).stopCount == 2)

        let restarted = try await fixture.lifecycle.start(
            startPayload(),
            client: replacementConnection,
            resolvedClientContext: context,
            at: now.addingTimeInterval(4)
        )
        #expect(restarted.state == .running)
        try await fixture.lifecycle.shutdown(at: now.addingTimeInterval(5))
    }

    @Test("disconnect failure admits only replacement cleanup for the canonical UID")
    func exactDisconnectInvalidationFailsClosed() async throws {
        let injectedFailure = ServiceError.commandFailed(
            executable: "dnsmasq",
            status: 9,
            message: "injected stop refusal"
        )
        let fixture = Fixture(
            stopFailure: injectedFailure,
            initializedAt: now
        )
        _ = try await fixture.lifecycle.start(
            startPayload(),
            client: owner,
            resolvedClientContext: context,
            at: now
        )

        await fixture.lifecycle.stopIfOwnerDisconnected(
            replacementConnection,
            at: now.addingTimeInterval(1)
        )
        #expect((await fixture.proxy.state()).stopCount == 0)
        #expect(try await fixture.lifecycle.snapshot(
            client: owner,
            at: now.addingTimeInterval(1)
        ).state == .running)

        await fixture.lifecycle.stopIfOwnerDisconnected(
            owner,
            at: now.addingTimeInterval(2)
        )
        #expect((await fixture.proxy.state()).stopCount == 1)

        // The invalidated generation is denied even though it has the same UID.
        await #expect(throws: ServiceError.leaseRejected) {
            _ = try await fixture.lifecycle.snapshot(
                client: owner,
                at: now.addingTimeInterval(2)
            )
        }
        let replacementSnapshot = try await fixture.lifecycle.snapshot(
            client: replacementConnection,
            at: now.addingTimeInterval(2)
        )
        #expect(replacementSnapshot.state == .degraded)
        #expect(replacementSnapshot.services.first {
            $0.kind == .proxyDHCP
        }?.lifecycle == .failed)

        await #expect(throws: ServiceError.leaseRejected) {
            _ = try await fixture.lifecycle.snapshot(
                client: foreignAccount,
                at: now.addingTimeInterval(2)
            )
        }
        await #expect(throws: ServiceError.leaseRejected) {
            _ = try await fixture.lifecycle.stop(
                .init(reason: "foreign UID cleanup"),
                client: foreignAccount,
                at: now.addingTimeInterval(2)
            )
        }
        await #expect(throws: ServiceError.serviceAlreadyRunning) {
            _ = try await fixture.lifecycle.start(
                startPayload(),
                client: replacementConnection,
                resolvedClientContext: context,
                at: now.addingTimeInterval(2)
            )
        }
        await #expect(throws: ServiceError.leaseRejected) {
            _ = try await fixture.lifecycle.start(
                startPayload(),
                client: foreignAccount,
                resolvedClientContext: context,
                at: now.addingTimeInterval(2)
            )
        }
        await #expect(throws: ServiceError.leaseRejected) {
            _ = try await fixture.lifecycle.installMiniTFTPPayload(
                miniTFTPPayload(context: context),
                client: replacementConnection,
                resolvedClientContext: context,
                at: now.addingTimeInterval(2)
            )
        }
        await #expect(throws: ServiceError.leaseRejected) {
            try await fixture.lifecycle.clearMiniTFTPPayload(
                client: replacementConnection,
                at: now.addingTimeInterval(2)
            )
        }
        #expect((await fixture.proxy.state()).startCount == 1)

        await fixture.proxy.setStopFailure(nil)
        let stopped = try await fixture.lifecycle.stop(
            .init(reason: "replacement cleanup retry"),
            client: replacementConnection,
            at: now.addingTimeInterval(3)
        )
        #expect(stopped.state == .stopped)
        let recovered = try await fixture.lifecycle.snapshot(
            client: foreignAccount,
            at: now.addingTimeInterval(3)
        )
        #expect(recovered.state == .stopped)
        #expect((await fixture.proxy.state()).stopCount == 2)
        await #expect(throws: ServiceError.leaseRejected) {
            _ = try await fixture.lifecycle.heartbeat(
                .init(processIdentifier: replacementConnection.processIdentifier),
                client: replacementConnection,
                at: now.addingTimeInterval(3)
            )
        }
    }

    @Test("shutdown retries a throwing mini-TFTP Stop without a false stopped state")
    func shutdownRetriesMiniTFTPFailure() async throws {
        let injectedFailure = ServiceError.commandFailed(
            executable: "mini-TFTP",
            status: 5,
            message: "injected clear refusal"
        )
        let fixture = Fixture(
            miniTFTPClearFailure: injectedFailure,
            initializedAt: now
        )
        _ = try await fixture.lifecycle.start(
            startPayload(),
            client: owner,
            resolvedClientContext: context,
            at: now
        )
        _ = try await fixture.lifecycle.installMiniTFTPPayload(
            miniTFTPPayload(context: context),
            client: owner,
            resolvedClientContext: context,
            at: now.addingTimeInterval(1)
        )

        let shutdownReason = "The privileged runner is shutting down."
        await #expect(throws: expectedTeardownFailure(
            reason: shutdownReason,
            component: "mini-TFTP",
            cause: injectedFailure
        )) {
            try await fixture.lifecycle.shutdown(
                at: now.addingTimeInterval(2)
            )
        }
        let degraded = try await fixture.lifecycle.snapshot(
            client: owner,
            at: now.addingTimeInterval(2)
        )
        #expect(degraded.state == .degraded)
        #expect(degraded.services.first {
            $0.kind == .tftp
        }?.lifecycle == .running)
        #expect((await fixture.miniTFTP.state()).running)
        await #expect(throws: ServiceError.leaseRejected) {
            _ = try await fixture.lifecycle.snapshot(
                client: replacementConnection,
                at: now.addingTimeInterval(2)
            )
        }

        await fixture.miniTFTP.setClearFailure(nil)
        try await fixture.lifecycle.shutdown(at: now.addingTimeInterval(3))
        try await fixture.lifecycle.shutdown(at: now.addingTimeInterval(4))
        let stopped = try await fixture.lifecycle.snapshot(
            client: replacementConnection,
            at: now.addingTimeInterval(4)
        )
        #expect(stopped.state == .stopped)
        #expect((await fixture.proxy.state()).stopCount == 2)
        #expect((await fixture.miniTFTP.state()).clearCount == 2)
    }

    @Test("failed Start tears down once and retains no owner")
    func failedStartCleansUp() async throws {
        let fixture = Fixture(
            startFailure: .commandFailed(
                executable: "dnsmasq",
                status: 78,
                message: "injected startup failure"
            ),
            initializedAt: now
        )

        await #expect(throws: ServiceError.self) {
            _ = try await fixture.lifecycle.start(
                startPayload(),
                client: owner,
                resolvedClientContext: context,
                at: now
            )
        }
        let proxyState = await fixture.proxy.state()
        #expect(proxyState.startCount == 1)
        #expect(proxyState.stopCount == 1)
        #expect(!proxyState.running)
        #expect((await fixture.miniTFTP.state()).clearCount == 1)
        let stopped = try await fixture.lifecycle.snapshot(
            client: replacementConnection,
            at: now.addingTimeInterval(1)
        )
        #expect(stopped.state == .stopped)
    }

    @Test("a retired Start observation cannot replace the next owner's lease or stop its child",
          arguments: [1, 2], [false, true])
    func retiredStartObservation(read: Int, failed: Bool) async throws {
        let gate = StartGate()
        let fixture = Fixture(initializedAt: now, observation: { sample in
            guard await gate.pause(on: read), failed else { return sample }
            return SupervisedProcessObservation(
                processIdentifier: nil, isRunning: false, terminationStatus: 1,
                capturedOutput: "", observedAt: sample.observedAt
            )
        })
        let first = Task {
            try await fixture.lifecycle.start(
                startPayload(), client: owner, resolvedClientContext: context, at: now
            )
        }
        try await gate.waitForPause()
        _ = try await fixture.lifecycle.stop(.init(reason: "replace"), client: owner, at: now)
        _ = try await fixture.lifecycle.start(
            startPayload(), client: foreignProcess, resolvedClientContext: context, at: now
        )
        await gate.resume()
        await #expect(throws: CancellationError.self) { _ = try await first.value }

        let renewed = try await fixture.lifecycle.heartbeat(
            .init(processIdentifier: foreignProcess.processIdentifier), client: foreignProcess, at: now
        )
        #expect(renewed.state == .running)
        #expect((await fixture.proxy.state()).stopCount == 1)
        #expect((await fixture.miniTFTP.state()).clearCount == 1)
        await #expect(throws: ServiceError.leaseRejected) {
            _ = try await fixture.lifecycle.snapshot(client: owner, at: now)
        }
    }

    @Test("cancelled or expired startup observations never publish a running lease",
          arguments: [1, 2], [false, true])
    func invalidatedStartObservation(read: Int, cancelled: Bool) async throws {
        let gate = StartGate()
        let clock = RunnerLeaseTestClock()
        let fixture = Fixture(
            leaseTimeToLive: 5, initializedAt: now, leaseNow: clock.read,
            observation: { sample in
                _ = await gate.pause(on: read)
                return sample
            }
        )
        let first = Task {
            try await fixture.lifecycle.start(
                startPayload(), client: owner, resolvedClientContext: context, at: now
            )
        }
        try await gate.waitForPause()
        if cancelled { first.cancel() } else { clock.advance(seconds: 5) }
        await gate.resume()
        if cancelled {
            await #expect(throws: CancellationError.self) { _ = try await first.value }
        } else {
            await #expect(throws: ServiceError.leaseRejected) { _ = try await first.value }
        }
        let proxy = await fixture.proxy.state()
        #expect(!proxy.running)
        #expect(proxy.stopCount == 1)
        let state = try await fixture.lifecycle.snapshot(client: replacementConnection, at: now)
        #expect(state.state == .stopped)
    }

    @Test("Stop during launch reserves cleanup even when a driver throws after starting its child",
          arguments: [false, true])
    func stopDuringLaunch(lateFailure: Bool) async throws {
        let gate = StartGate()
        let fixture = Fixture(initializedAt: now, launch: { proxy, configuration in
            let paused = await gate.pause(on: 1)
            try await proxy.start(configuration)
            if paused, lateFailure { throw ServiceError.commandTimedOut(executable: "test driver") }
        })
        let first = Task {
            try await fixture.lifecycle.start(
                startPayload(), client: owner, resolvedClientContext: context, at: now
            )
        }
        try await gate.waitForPause()
        await #expect(throws: ServiceError.busy(retryAfterMilliseconds: 250)) {
            _ = try await fixture.lifecycle.stop(.init(reason: "interrupt"), client: owner, at: now)
        }
        await #expect(throws: ServiceError.leaseRejected) {
            _ = try await fixture.lifecycle.start(
                startPayload(), client: foreignProcess, resolvedClientContext: context, at: now
            )
        }
        await gate.resume()
        if lateFailure {
            await #expect(throws: ServiceError.commandTimedOut(executable: "test driver")) { _ = try await first.value }
        } else {
            await #expect(throws: CancellationError.self) { _ = try await first.value }
        }

        let proxy = await fixture.proxy.state()
        #expect(!proxy.running)
        #expect(proxy.stopCount == 2)
        let replacement = try await fixture.lifecycle.start(
            startPayload(), client: foreignProcess, resolvedClientContext: context, at: now
        )
        #expect(replacement.state == .running)
    }

    @Test("late launch cleanup failure retains only the disconnected owner's replacement authority")
    func disconnectedLaunchCleanup() async throws {
        let gate = StartGate()
        let fixture = Fixture(initializedAt: now, launch: { proxy, configuration in
            _ = await gate.pause(on: 1)
            try await proxy.start(configuration)
        })
        let first = Task {
            try await fixture.lifecycle.start(
                startPayload(), client: owner, resolvedClientContext: context, at: now
            )
        }
        try await gate.waitForPause()
        await fixture.lifecycle.stopIfOwnerDisconnected(owner, at: now)
        await fixture.proxy.setStopFailure(.commandTimedOut(executable: "test driver"))
        await gate.resume()
        await #expect(throws: ServiceError.self) { _ = try await first.value }
        let state = try await fixture.lifecycle.snapshot(client: replacementConnection, at: now)
        #expect(state.state == .degraded)
        for denied in [owner, foreignAccount] {
            await #expect(throws: ServiceError.leaseRejected) {
                _ = try await fixture.lifecycle.stop(.init(reason: "denied"), client: denied, at: now)
            }
        }
        await fixture.proxy.setStopFailure(nil)
        let stopped = try await fixture.lifecycle.stop(
            .init(reason: "retry"), client: replacementConnection, at: now
        )
        #expect(stopped.state == .stopped)
        #expect(!(await fixture.proxy.state()).running)
    }

    enum PayloadInterruption: CaseIterable, Sendable {
        case beforeInstall, afterInstall, failedInstall, beforeClear
    }

    @Test("Stop drains an interrupted payload change before admitting a replacement",
          arguments: PayloadInterruption.allCases)
    func interruptedPayload(_ pause: PayloadInterruption) async throws {
        let gate = StartGate()
        let fixture = Fixture(initializedAt: now, payloadStep: { step in
            let target: PayloadStep = switch pause {
            case .beforeInstall: .installing
            case .afterInstall, .failedInstall: .installed
            case .beforeClear: .clearing
            }
            if step == target, await gate.pause(on: 1), pause == .failedInstall {
                throw ServiceError.commandTimedOut(executable: "test payload")
            }
        })
        _ = try await fixture.lifecycle.start(
            startPayload(), client: owner, resolvedClientContext: context, at: now
        )
        let payload = try miniTFTPPayload(context: context)
        if pause == .beforeClear {
            _ = try await fixture.lifecycle.installMiniTFTPPayload(
                payload, client: owner, resolvedClientContext: context, at: now
            )
        }
        let first = Task {
            if pause == .beforeClear {
                try await fixture.lifecycle.clearMiniTFTPPayload(client: owner, at: now)
            } else {
                _ = try await fixture.lifecycle.installMiniTFTPPayload(
                    payload, client: owner, resolvedClientContext: context, at: now
                )
            }
        }
        try await gate.waitForPause()
        for _ in 0..<2 {
            await #expect(throws: ServiceError.busy(retryAfterMilliseconds: 250)) {
                _ = try await fixture.lifecycle.stop(.init(reason: "interrupt"), client: owner, at: now)
            }
        }
        await #expect(throws: ServiceError.leaseRejected) {
            _ = try await fixture.lifecycle.start(
                startPayload(), client: foreignProcess, resolvedClientContext: context, at: now
            )
        }
        await gate.resume()
        await #expect(throws: CancellationError.self) { try await first.value }
        let retired = await fixture.miniTFTP.state()
        #expect(!retired.running)
        #expect(retired.clearCount == (pause == .beforeClear ? 2 : 1))
        _ = try await fixture.lifecycle.start(
            startPayload(), client: foreignProcess, resolvedClientContext: context, at: now
        )
        _ = try await fixture.lifecycle.installMiniTFTPPayload(
            payload, client: foreignProcess, resolvedClientContext: context, at: now
        )
        #expect((await fixture.miniTFTP.state()).running)
        try await fixture.lifecycle.clearMiniTFTPPayload(client: foreignProcess, at: now)
        #expect(!(await fixture.miniTFTP.state()).running)
    }

    enum InstallationFailure: CaseIterable, Sendable { case expired, cancelled, driver }

    @Test("a cancelled, expired or failed install cannot leave an unclaimed listener",
          arguments: InstallationFailure.allCases)
    func invalidPayloadCompletion(_ failure: InstallationFailure) async throws {
        let gate = StartGate()
        let clock = RunnerLeaseTestClock()
        let refused = ServiceError.commandTimedOut(executable: "test payload")
        let fixture = Fixture(leaseTimeToLive: 5, initializedAt: now, leaseNow: clock.read, payloadStep: { step in
            if step == .installed, await gate.pause(on: 1), failure == .driver { throw refused }
        })
        _ = try await fixture.lifecycle.start(
            startPayload(), client: owner, resolvedClientContext: context, at: now
        )
        let first = Task {
            try await fixture.lifecycle.installMiniTFTPPayload(
                miniTFTPPayload(context: context), client: owner, resolvedClientContext: context, at: now
            )
        }
        try await gate.waitForPause()
        if failure == .expired { clock.advance(seconds: 5) }
        if failure == .cancelled { first.cancel() }
        await gate.resume()
        switch failure {
        case .expired:
            await #expect(throws: ServiceError.leaseRejected) { _ = try await first.value }
        case .cancelled:
            await #expect(throws: CancellationError.self) { _ = try await first.value }
        case .driver:
            await #expect(throws: refused) { _ = try await first.value }
        }
        #expect(!(await fixture.miniTFTP.state()).running)
        #expect((await fixture.miniTFTP.state()).clearCount == 1)
    }

    @Test("an interrupted payload cleanup failure retains replacement-only cleanup authority")
    func disconnectedPayloadCleanup() async throws {
        let gate = StartGate()
        let fixture = Fixture(
            miniTFTPClearFailure: .commandTimedOut(executable: "test payload"),
            initializedAt: now, payloadStep: { step in
                if step == .installing { _ = await gate.pause(on: 1) }
            }
        )
        _ = try await fixture.lifecycle.start(
            startPayload(), client: owner, resolvedClientContext: context, at: now
        )
        let first = Task {
            try await fixture.lifecycle.installMiniTFTPPayload(
                miniTFTPPayload(context: context), client: owner, resolvedClientContext: context, at: now
            )
        }
        try await gate.waitForPause()
        await fixture.lifecycle.stopIfOwnerDisconnected(owner, at: now)
        await gate.resume()
        await #expect(throws: ServiceError.self) { _ = try await first.value }
        let state = try await fixture.lifecycle.snapshot(client: replacementConnection, at: now)
        #expect(state.state == .degraded)
        for denied in [owner, foreignAccount] {
            await #expect(throws: ServiceError.leaseRejected) {
                _ = try await fixture.lifecycle.stop(.init(reason: "denied"), client: denied, at: now)
            }
        }
        await fixture.miniTFTP.setClearFailure(nil)
        let stopped = try await fixture.lifecycle.stop(
            .init(reason: "retry"), client: replacementConnection, at: now
        )
        #expect(stopped.state == .stopped)
        #expect(!(await fixture.miniTFTP.state()).running)
    }

    @Test("only one payload change can run while the current owner renews and retries")
    func serializePayloadChanges() async throws {
        let gate = StartGate()
        let fixture = Fixture(initializedAt: now, payloadStep: { step in
            if step == .installing { _ = await gate.pause(on: 1) }
        })
        _ = try await fixture.lifecycle.start(
            startPayload(), client: owner, resolvedClientContext: context, at: now
        )
        let payload = try miniTFTPPayload(context: context)
        let first = Task {
            try await fixture.lifecycle.installMiniTFTPPayload(
                payload, client: owner, resolvedClientContext: context, at: now
            )
        }
        try await gate.waitForPause()
        await #expect(throws: ServiceError.busy(retryAfterMilliseconds: 250)) {
            _ = try await fixture.lifecycle.installMiniTFTPPayload(
                payload, client: owner, resolvedClientContext: context, at: now
            )
        }
        await #expect(throws: ServiceError.busy(retryAfterMilliseconds: 250)) {
            try await fixture.lifecycle.clearMiniTFTPPayload(client: owner, at: now)
        }
        _ = try await fixture.lifecycle.heartbeat(
            .init(processIdentifier: owner.processIdentifier), client: owner, at: now
        )
        await gate.resume()
        _ = try await first.value
        #expect((await fixture.miniTFTP.state()).installCount == 1)
        let refusal = ServiceError.commandTimedOut(executable: "test payload")
        await fixture.miniTFTP.setClearFailure(refusal)
        await #expect(throws: refusal) {
            try await fixture.lifecycle.clearMiniTFTPPayload(client: owner, at: now)
        }
        await fixture.miniTFTP.setClearFailure(nil)
        try await fixture.lifecycle.clearMiniTFTPPayload(client: owner, at: now)
        #expect(!(await fixture.miniTFTP.state()).running)
        #expect((await fixture.proxy.state()).running)
    }

    private func assertDisabledTestBoot(_ status: TestClientStatus) {
        #expect(!status.running)
        #expect(status.qemuPID == nil)
        #expect(status.evidenceRoot == nil)
        #expect(status.startedAt == nil)
        #expect(status.serialTail == PrivilegedRunnerLifecycle.testBootUnavailableReason)
    }
}

private final class RunnerLeaseTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var instant = ContinuousClock.now

    func read() -> ContinuousClock.Instant { lock.withLock { instant } }
    func advance(seconds: Int) {
        lock.withLock { instant = instant.advanced(by: .seconds(seconds)) }
    }
}

/// Hold exactly one mock callback across actor reentrancy. A driver may finish
/// despite cancellation, so release is explicit and both waits are bounded.
private actor StartGate {
    private var calls = 0
    private var paused = false
    private var released = false

    func pause(on call: Int) async -> Bool {
        calls += 1
        guard calls == call else { return false }
        paused = true
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while !released && ContinuousClock.now < deadline { await Task.yield() }
        #expect(released, "The test did not release the pending driver callback.")
        return true
    }

    func waitForPause() async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while !paused && ContinuousClock.now < deadline { await Task.yield() }
        try #require(paused)
    }

    func resume() { released = true }
}

private enum PayloadStep: Sendable { case installing, installed, clearing }

private struct Fixture {
    let proxy: ProxyDHCPDriverSpy
    let miniTFTP: MiniTFTPDriverSpy
    let lifecycle: PrivilegedRunnerLifecycle

    init(
        leaseTimeToLive: TimeInterval = 30,
        startFailure: ServiceError? = nil,
        stopFailure: ServiceError? = nil,
        miniTFTPClearFailure: ServiceError? = nil,
        initializedAt: Date,
        leaseNow: @escaping @Sendable () -> ContinuousClock.Instant = { .now },
        launch: (@Sendable (ProxyDHCPDriverSpy, ProxyDHCPConfiguration) async throws -> Void)? = nil,
        payloadStep: @escaping @Sendable (PayloadStep) async throws -> Void = { _ in },
        observation: @escaping @Sendable (SupervisedProcessObservation) async -> SupervisedProcessObservation = { $0 }
    ) {
        let proxy = ProxyDHCPDriverSpy(
            startFailure: startFailure,
            stopFailure: stopFailure
        )
        let miniTFTP = MiniTFTPDriverSpy(
            clearFailure: miniTFTPClearFailure
        )
        self.proxy = proxy
        self.miniTFTP = miniTFTP
        self.lifecycle = PrivilegedRunnerLifecycle(
            proxyDHCP: PrivilegedRunnerProxyDHCPDriver(
                start: { configuration in
                    if let launch { try await launch(proxy, configuration) }
                    else { try await proxy.start(configuration) }
                },
                stop: {
                    try await proxy.stop()
                },
                observation: { date in
                    let sample = await proxy.observation(at: date)
                    return await observation(sample)
                }
            ),
            miniTFTP: PrivilegedRunnerMiniTFTPDriver(
                install: { payload, ownerUserIdentifier, date in
                    try await payloadStep(.installing)
                    let receipt = try await miniTFTP.install(
                        payload,
                        ownerUserIdentifier: ownerUserIdentifier,
                        at: date
                    )
                    try await payloadStep(.installed)
                    return receipt
                },
                clear: { date in
                    try await payloadStep(.clearing)
                    try await miniTFTP.clear(at: date)
                },
                observation: { date in
                    await miniTFTP.observation(at: date)
                }
            ),
            interfaceResolver: IPv4InterfaceResolver(candidates: {
                [IPv4InterfaceCandidate(
                    name: "en0",
                    address: "192.0.2.2",
                    netmask: "255.255.255.0",
                    isUp: true,
                    isRunning: true,
                    isLoopback: false,
                    linkKind: .ethernet
                )]
            }),
            leaseTimeToLive: leaseTimeToLive,
            instanceID: UUID(uuid: (
                1, 1, 1, 1, 1, 1, 1, 1,
                1, 1, 1, 1, 1, 1, 1, 1
            )),
            initializedAt: initializedAt,
            leaseNow: leaseNow
        )
    }
}

private actor ProxyDHCPDriverSpy {
    struct State: Sendable {
        var configurations: [ProxyDHCPConfiguration]
        var startCount: Int
        var stopCount: Int
        var running: Bool
    }

    private var configurations: [ProxyDHCPConfiguration] = []
    private var stopCount = 0
    private var running = false
    private var startFailure: ServiceError?
    private var stopFailure: ServiceError?

    init(startFailure: ServiceError?, stopFailure: ServiceError?) {
        self.startFailure = startFailure
        self.stopFailure = stopFailure
    }

    func start(_ configuration: ProxyDHCPConfiguration) throws {
        configurations.append(configuration)
        if let startFailure { throw startFailure }
        running = true
    }

    func stop() throws {
        stopCount += 1
        if let stopFailure { throw stopFailure }
        running = false
    }

    func observation(at date: Date) -> SupervisedProcessObservation {
        SupervisedProcessObservation(
            processIdentifier: running ? 51_001 : nil,
            isRunning: running,
            terminationStatus: running ? nil : 0,
            capturedOutput: "",
            observedAt: date
        )
    }

    func setStopFailure(_ failure: ServiceError?) {
        stopFailure = failure
    }

    func state() -> State {
        State(
            configurations: configurations,
            startCount: configurations.count,
            stopCount: stopCount,
            running: running
        )
    }
}

private actor MiniTFTPDriverSpy {
    struct State: Sendable {
        var installCount: Int
        var clearCount: Int
        var running: Bool
    }

    private var installCount = 0
    private var clearCount = 0
    private var running = false
    private var lastTransitionAt = Date(timeIntervalSince1970: 0)
    private var clearFailure: ServiceError?

    init(clearFailure: ServiceError?) {
        self.clearFailure = clearFailure
    }

    func install(
        _ payload: DaemonMiniTFTPPayloadInstall,
        ownerUserIdentifier: UInt32,
        at date: Date
    ) throws -> MiniTFTPPayloadInstallResult {
        guard ownerUserIdentifier == 501 else {
            throw ServiceError.leaseRejected
        }
        installCount += 1
        running = true
        lastTransitionAt = date
        return MiniTFTPPayloadInstallResult(
            boundPort: 69,
            entryCount: payload.manifest.entries.count,
            totalPayloadBytes: payload.manifest.totalPayloadBytes
        )
    }

    func clear(at date: Date) throws {
        clearCount += 1
        if let clearFailure { throw clearFailure }
        running = false
        lastTransitionAt = date
    }

    func setClearFailure(_ failure: ServiceError?) {
        clearFailure = failure
    }

    func observation(at date: Date) -> PrivilegedRunnerMiniTFTPObservation {
        PrivilegedRunnerMiniTFTPObservation(
            lifecycle: running ? .running : .stopped,
            processIdentifier: running ? 52_001 : nil,
            boundPort: running ? 69 : nil,
            observedAt: date,
            lastTransitionAt: lastTransitionAt,
            lastError: nil
        )
    }

    func state() -> State {
        State(
            installCount: installCount,
            clearCount: clearCount,
            running: running
        )
    }
}

extension PrivilegedRunnerLifecycleTests {
    @Test("a preflight snapshot cannot tear down a child that finished starting")
    func delayedPreflightSnapshot() async throws {
        let launch = StartGate()
        let read = StartGate()
        let fixture = Fixture(initializedAt: now, launch: { proxy, configuration in
            _ = await launch.pause(on: 1)
            try await proxy.start(configuration)
        }, observation: { sample in
            _ = await read.pause(on: 1)
            return sample
        })
        let starting = Task {
            try await fixture.lifecycle.start(
                startPayload(), client: owner, resolvedClientContext: context, at: now
            )
        }
        try await launch.waitForPause()
        let pending = Task { try await fixture.lifecycle.snapshot(client: owner, at: now) }
        try await read.waitForPause()
        await launch.resume()
        let started = try await starting.value
        await read.resume()
        #expect(started.state == .running)
        await #expect(throws: CancellationError.self) { _ = try await pending.value }
        let renewed = try await fixture.lifecycle.heartbeat(
            .init(processIdentifier: owner.processIdentifier), client: owner, at: now
        )
        #expect(renewed.state == .running)
        #expect((await fixture.proxy.state()).stopCount == 0)
        #expect((await fixture.miniTFTP.state()).clearCount == 0)
    }

    enum PendingProjection: CaseIterable, Sendable {
        case snapshot, heartbeat, stop
    }

    @Test("a retired response never describes a replacement, even for the same client",
          arguments: PendingProjection.allCases, [false, true])
    func retiredProjection(operation: PendingProjection, sameClient: Bool) async throws {
        let gate = StartGate()
        let fixture = Fixture(initializedAt: now, observation: { sample in
            _ = await gate.pause(on: 3)
            return sample
        })
        _ = try await fixture.lifecycle.start(
            startPayload(), client: owner, resolvedClientContext: context, at: now
        )
        let pending = Task {
            switch operation {
            case .snapshot:
                try await fixture.lifecycle.snapshot(client: owner, at: now)
            case .heartbeat:
                try await fixture.lifecycle.heartbeat(
                    .init(processIdentifier: owner.processIdentifier), client: owner, at: now
                )
            case .stop:
                try await fixture.lifecycle.stop(.init(reason: "replace"), client: owner, at: now)
            }
        }
        try await gate.waitForPause()
        if operation != .stop {
            _ = try await fixture.lifecycle.stop(.init(reason: "replace"), client: owner, at: now)
        }
        let replacement = sameClient ? owner : foreignProcess
        _ = try await fixture.lifecycle.start(
            startPayload(), client: replacement, resolvedClientContext: context, at: now
        )
        await gate.resume()
        await #expect(throws: CancellationError.self) { _ = try await pending.value }
        let renewed = try await fixture.lifecycle.heartbeat(
            .init(processIdentifier: replacement.processIdentifier), client: replacement, at: now
        )
        #expect(renewed.state == .running)
        #expect((await fixture.proxy.state()).stopCount == 1)
        #expect((await fixture.miniTFTP.state()).clearCount == 1)
    }

    @Test("a suspended read rechecks the current deadline and respects a concurrent renewal",
          arguments: [false, true], [false, true])
    func projectedLeaseExpiry(heartbeat: Bool, renew: Bool) async throws {
        let clock = RunnerLeaseTestClock()
        let gate = StartGate()
        let fixture = Fixture(
            leaseTimeToLive: 5, initializedAt: now, leaseNow: clock.read,
            observation: { sample in
                _ = await gate.pause(on: 3)
                return sample
            }
        )
        _ = try await fixture.lifecycle.start(
            startPayload(), client: owner, resolvedClientContext: context, at: now
        )
        clock.advance(seconds: 4)
        let pending = Task {
            if heartbeat {
                return try await fixture.lifecycle.heartbeat(
                    .init(processIdentifier: owner.processIdentifier), client: owner, at: now
                )
            }
            return try await fixture.lifecycle.snapshot(client: owner, at: now)
        }
        try await gate.waitForPause()
        if heartbeat { clock.advance(seconds: 4) }
        if renew {
            _ = try await fixture.lifecycle.heartbeat(
                .init(processIdentifier: owner.processIdentifier), client: owner, at: now
            )
        }
        clock.advance(seconds: 1)
        await gate.resume()
        if renew {
            #expect(try await pending.value.state == .running)
            #expect((await fixture.proxy.state()).stopCount == 0)
            #expect((await fixture.miniTFTP.state()).clearCount == 0)
        } else {
            await #expect(throws: ServiceError.leaseRejected) { _ = try await pending.value }
            #expect((await fixture.proxy.state()).stopCount == 1)
            #expect((await fixture.miniTFTP.state()).clearCount == 1)
            let stopped = try await fixture.lifecycle.snapshot(client: replacementConnection, at: now)
            #expect(stopped.state == .stopped)
        }
    }

    @Test("an overlapping renewal keeps the original observation revision", arguments: [false, true])
    func projectionRevisionDuringRenewal(starting: Bool) async throws {
        let gate = StartGate()
        let fixture = Fixture(initializedAt: now, observation: { sample in
            _ = await gate.pause(on: starting ? 2 : 3)
            return sample
        })
        let pending = Task {
            let started = try await fixture.lifecycle.start(
                startPayload(), client: owner, resolvedClientContext: context, at: now
            )
            if starting { return started }
            return try await fixture.lifecycle.heartbeat(
                .init(processIdentifier: owner.processIdentifier), client: owner, at: now
            )
        }
        try await gate.waitForPause()
        let latest = try await fixture.lifecycle.heartbeat(
            .init(processIdentifier: owner.processIdentifier), client: owner, at: now.addingTimeInterval(1)
        )
        await gate.resume()
        let earlier = try await pending.value
        #expect(earlier.state == .running)
        #expect(latest.state == .running)
        #expect(earlier.revision < latest.revision)
        #expect((await fixture.proxy.state()).stopCount == 0)
    }

    @Test("a current child exit still tears down and preserves an explicit Stop retry", arguments: [false, true])
    func projectedChildExit(failed: Bool) async throws {
        let fixture = Fixture(
            stopFailure: failed ? .invalidConfiguration("injected stop failure") : nil,
            initializedAt: now,
            observation: { sample in
                guard sample.observedAt > now else { return sample }
                return SupervisedProcessObservation(
                    processIdentifier: nil, isRunning: false, terminationStatus: 1,
                    capturedOutput: "", observedAt: sample.observedAt
                )
            }
        )
        _ = try await fixture.lifecycle.start(
            startPayload(), client: owner, resolvedClientContext: context, at: now
        )
        let observed = try await fixture.lifecycle.snapshot(client: owner, at: now.addingTimeInterval(1))
        #expect(observed.state == (failed ? .degraded : .stopped))
        #expect((await fixture.proxy.state()).stopCount == 1)
        if failed {
            await #expect(throws: ServiceError.leaseRejected) {
                _ = try await fixture.lifecycle.stop(.init(reason: "foreign"), client: foreignProcess, at: now)
            }
            await fixture.proxy.setStopFailure(nil)
        }
        async let first = fixture.lifecycle.stop(.init(reason: "retry"), client: owner, at: now.addingTimeInterval(2))
        async let second = fixture.lifecycle.stop(.init(reason: "retry"), client: owner, at: now.addingTimeInterval(2))
        let (firstResult, secondResult) = try await (first, second)
        #expect(firstResult.state == .stopped)
        #expect(secondResult.state == .stopped)
        #expect((await fixture.proxy.state()).stopCount == (failed ? 2 : 1))
        #expect((await fixture.miniTFTP.state()).clearCount == (failed ? 2 : 1))
    }

    @Test("an observed proxy exit keeps pending payload cleanup visible to its owner",
          arguments: [false, true])
    func projectedChildExitDuringInstall(clearFails: Bool) async throws {
        let gate = StartGate()
        let fixture = Fixture(
            miniTFTPClearFailure: clearFails ? .commandTimedOut(executable: "test payload") : nil,
            initializedAt: now,
            payloadStep: { step in
                if step == .installed { _ = await gate.pause(on: 1) }
            },
            observation: { sample in
                guard sample.observedAt > now else { return sample }
                return SupervisedProcessObservation(
                    processIdentifier: nil, isRunning: false, terminationStatus: 1,
                    capturedOutput: "", observedAt: sample.observedAt
                )
            }
        )
        _ = try await fixture.lifecycle.start(
            startPayload(), client: owner, resolvedClientContext: context, at: now
        )
        let installing = Task {
            try await fixture.lifecycle.installMiniTFTPPayload(
                miniTFTPPayload(context: context), client: owner, resolvedClientContext: context, at: now
            )
        }
        try await gate.waitForPause()
        let observed = try? await fixture.lifecycle.snapshot(client: owner, at: now.addingTimeInterval(1))
        #expect(observed?.state == .stopping)
        await #expect(throws: ServiceError.leaseRejected) {
            _ = try await fixture.lifecycle.snapshot(client: foreignProcess, at: now)
        }
        await #expect(throws: ServiceError.busy(retryAfterMilliseconds: 250)) {
            _ = try await fixture.lifecycle.stop(.init(reason: "waiting"), client: owner, at: now)
        }
        await gate.resume()
        if clearFails {
            await #expect(throws: ServiceError.self) { _ = try await installing.value }
            let degraded = try await fixture.lifecycle.snapshot(client: owner, at: now)
            #expect(degraded.state == .degraded)
            await fixture.miniTFTP.setClearFailure(nil)
            _ = try await fixture.lifecycle.stop(.init(reason: "retry"), client: owner, at: now)
        } else {
            await #expect(throws: CancellationError.self) { _ = try await installing.value }
        }
        let stopped = try await fixture.lifecycle.snapshot(client: foreignProcess, at: now)
        #expect(stopped.state == .stopped)
        #expect(!(await fixture.miniTFTP.state()).running)
    }
}
