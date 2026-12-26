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

    @Test("heartbeat validates claimed PID and expires into complete teardown")
    func heartbeatAndExpiry() async throws {
        let fixture = Fixture(leaseTimeToLive: 5, initializedAt: now)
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
        let alive = try await fixture.lifecycle.heartbeat(
            .init(processIdentifier: owner.processIdentifier),
            client: owner,
            at: now.addingTimeInterval(1)
        )
        #expect(alive.state == .running)

        await #expect(throws: ServiceError.leaseRejected) {
            _ = try await fixture.lifecycle.heartbeat(
                .init(processIdentifier: owner.processIdentifier),
                client: owner,
                at: now.addingTimeInterval(7)
            )
        }
        let stopped = try await fixture.lifecycle.snapshot(
            client: replacementConnection,
            at: now.addingTimeInterval(7)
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

    private func assertDisabledTestBoot(_ status: TestClientStatus) {
        #expect(!status.running)
        #expect(status.qemuPID == nil)
        #expect(status.evidenceRoot == nil)
        #expect(status.startedAt == nil)
        #expect(status.serialTail == PrivilegedRunnerLifecycle.testBootUnavailableReason)
    }
}

private struct Fixture {
    let proxy: ProxyDHCPDriverSpy
    let miniTFTP: MiniTFTPDriverSpy
    let lifecycle: PrivilegedRunnerLifecycle

    init(
        leaseTimeToLive: TimeInterval = 30,
        startFailure: ServiceError? = nil,
        stopFailure: ServiceError? = nil,
        miniTFTPClearFailure: ServiceError? = nil,
        initializedAt: Date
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
                    try await proxy.start(configuration)
                },
                stop: {
                    try await proxy.stop()
                },
                observation: { date in
                    await proxy.observation(at: date)
                }
            ),
            miniTFTP: PrivilegedRunnerMiniTFTPDriver(
                install: { payload, ownerUserIdentifier, date in
                    try await miniTFTP.install(
                        payload,
                        ownerUserIdentifier: ownerUserIdentifier,
                        at: date
                    )
                },
                clear: { date in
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
            initializedAt: initializedAt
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
