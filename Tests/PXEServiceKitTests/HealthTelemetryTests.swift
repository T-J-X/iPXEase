import CryptoKit
import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Test("one child exit marks only that child failed")
func singleChildFailureEvidence() async throws {
    let root = try healthTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }

    let executable = root.appendingPathComponent("long-running-child")
    try Data("#!/bin/sh\nexec /bin/sleep 60\n".utf8).write(to: executable)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)

    let tftpRoot = root.appendingPathComponent("TFTP", isDirectory: true)
    try FileManager.default.createDirectory(at: tftpRoot, withIntermediateDirectories: true)
    try Data("bootstrap".utf8).write(to: tftpRoot.appendingPathComponent("undionly.kpxe"))
    try Data("bootstrap".utf8).write(to: tftpRoot.appendingPathComponent("snponly-unsigned.efi"))
        try FileManager.default.setAttributes([.posixPermissions: 0o550], ofItemAtPath: tftpRoot.path)
    for name in ["undionly.kpxe", "snponly-unsigned.efi"] {
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o440],
            ofItemAtPath: tftpRoot.appendingPathComponent(name).path
        )
    }

    let dnsmasq = DNSMasqSupervisor(
        executableURL: executable,
        configurationURL: root.appendingPathComponent("dnsmasq.conf"),
        runner: SuccessfulHealthCommandRunner()
    )
    let http = ChildProcessSupervisor()
    let smb = try TemporarySMBShareManager(
        allowedRoot: root,
        ledgerURL: root.appendingPathComponent("shares.json"),
        runner: SuccessfulHealthCommandRunner()
    )
    let coordinator = PXEServiceCoordinator(
        dnsmasq: dnsmasq,
        http: http,
        smb: smb,
        leaseTimeToLive: 30
    )
    let proxy = ProxyDHCPConfiguration(
        interfaceName: "en7",
        subnetNetwork: "192.168.50.0",
        subnetMask: "255.255.255.0",
        serverAddress: "192.168.50.2",
        httpPort: 8080,
        tftpRoot: tftpRoot
    )

    let initialGeneration = UUID()
    _ = try await coordinator.start(BackendStartConfiguration(
        proxyDHCP: proxy,
        httpProcess: ChildProcessConfiguration(executableURL: executable, arguments: []),
        ownerPID: 42,
        activeGeneration: initialGeneration.uuidString.lowercased()
    ))

    let running = await coordinator.snapshot()
    #expect(running.activeGeneration == initialGeneration.uuidString.lowercased())
    #expect(running.services.allSatisfy { $0.activeGeneration == initialGeneration.uuidString.lowercased() })
    let replacementGeneration = UUID()
    await coordinator.updateActiveGeneration(replacementGeneration)
    let republished = await coordinator.snapshot()
    #expect(republished.activeGeneration == replacementGeneration.uuidString.lowercased())
    #expect(republished.services.allSatisfy { $0.activeGeneration == replacementGeneration.uuidString.lowercased() })
    let httpPID = try #require(running.services.first(where: { $0.kind == .http })?.processIdentifier)
    #expect(running.services.first(where: { $0.kind == .proxyDHCP })?.lifecycle == .running)
    #expect(running.services.first(where: { $0.kind == .tftp })?.lifecycle == .running)
    #expect(kill(httpPID, SIGKILL) == 0)

    var failed = await coordinator.snapshot()
    for _ in 0..<40 where failed.state != .failed {
        try await Task.sleep(for: .milliseconds(50))
        failed = await coordinator.snapshot()
    }

    #expect(failed.state == .failed)
    #expect(failed.services.filter { $0.lifecycle == .failed }.map(\.kind) == [.http])
    #expect(failed.services.first(where: { $0.kind == .proxyDHCP })?.lifecycle == .stopped)
    #expect(failed.services.first(where: { $0.kind == .tftp })?.lifecycle == .stopped)
    #expect(failed.services.first(where: { $0.kind == .http })?.lastError?.contains("exited unexpectedly") == true)
    #expect(failed.services.first(where: { $0.kind == .http })?.healthEvidence.contains(where: { $0.kind == .processExited }) == true)

    try? await coordinator.shutdown()
}

@Test("externally hosted mini-TFTP is attributed to the helper PID")
func externalMiniTFTPOwnershipEvidence() async throws {
    let root = try healthTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let smb = try TemporarySMBShareManager(
        allowedRoot: root,
        ledgerURL: root.appendingPathComponent("shares.json"),
        runner: SuccessfulHealthCommandRunner()
    )
    let coordinator = PXEServiceCoordinator(dnsmasq: nil, http: nil, smb: smb)
    let proxy = ProxyDHCPConfiguration(
        interfaceName: "en7",
        subnetNetwork: "192.168.50.0",
        subnetMask: "255.255.255.0",
        serverAddress: "192.168.50.2",
        httpPort: 8080,
        tftpRoot: root,
        runsWithoutPrivileges: true
    )
    _ = try await coordinator.start(BackendStartConfiguration(
        proxyDHCP: proxy,
        httpProcess: ChildProcessConfiguration(
            executableURL: URL(fileURLWithPath: "/usr/bin/true"),
            arguments: []
        ),
        ownerPID: 42
    ))

    try await coordinator.observeExternalTFTPBound(
        processIdentifier: 7_331,
        boundPort: 69
    )
    let running = await coordinator.snapshot()
    let tftp = try #require(running.services.first { $0.kind == .tftp })
    #expect(tftp.lifecycle == .running)
    #expect(tftp.processIdentifier == 7_331)
    #expect(tftp.healthEvidence.last?.summary.contains("privileged runner") == true)
    #expect(running.services.first { $0.kind == .proxyDHCP }?.processIdentifier == nil)

    try await coordinator.shutdown()
}

@Test("WinPE-ready protected SMB is projected into app health and revoked on stop")
func protectedWindowsSMBHealthProjection() async throws {
    let root = try healthTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let smb = try TemporarySMBShareManager(
        allowedRoot: root,
        ledgerURL: root.appendingPathComponent("shares.json"),
        runner: SuccessfulHealthCommandRunner()
    )
    let coordinator = PXEServiceCoordinator(dnsmasq: nil, http: nil, smb: smb)
    let context = try healthWindowsSMBContext()
    await coordinator.updateHelperOwnedSMBContexts([context])
    let proxy = ProxyDHCPConfiguration(
        interfaceName: "en7",
        subnetNetwork: "192.168.50.0",
        subnetMask: "255.255.255.0",
        serverAddress: "192.168.50.2",
        httpPort: 9_090,
        tftpRoot: root,
        runsWithoutPrivileges: true
    )

    _ = try await coordinator.start(BackendStartConfiguration(
        proxyDHCP: proxy,
        httpProcess: ChildProcessConfiguration(
            executableURL: URL(fileURLWithPath: "/usr/bin/true"),
            arguments: []
        ),
        ownerPID: 42
    ))

    let running = await coordinator.snapshot()
    #expect(running.activeSMBShares == [context.shareName])
    let smbRunning = try #require(running.services.first { $0.kind == .smb })
    #expect(smbRunning.lifecycle == .running)
    #expect(Set(smbRunning.bindEndpoints.map(\.port)) == Set([445, 9_091]))
    #expect(smbRunning.bindEndpoints.allSatisfy { $0.transport == .tcp })
    #expect(smbRunning.healthEvidence.contains {
        $0.summary.contains("native SMB daemon lease")
    })
    #expect(smbRunning.healthEvidence.contains {
        $0.summary.contains("IPXease-owned protected share/lease")
    })
    #expect(smbRunning.healthEvidence.contains {
        $0.summary.contains("credential broker is available")
    })
    #expect(smbRunning.healthEvidence.last?.kind == .protectedWindowsSMBReady)
    #expect(smbRunning.healthEvidence.last?.summary.contains(
        "signed/encrypted read-only SMB3 verification complete"
    ) == true)
    #expect(!smbRunning.healthEvidence.contains {
        $0.summary.contains("no owned SMB shares")
    })

    try await coordinator.stop(force: true)
    let stopped = await coordinator.snapshot()
    #expect(stopped.activeSMBShares.isEmpty)
    let smbStopped = try #require(stopped.services.first { $0.kind == .smb })
    #expect(smbStopped.lifecycle == .stopped)
    #expect(smbStopped.bindEndpoints.isEmpty)
    #expect(smbStopped.healthEvidence.last?.summary.contains(
        "share leases and credential brokers are revoked"
    ) == true)
}

@Test("daemon snapshot reports stopped service evidence without inventing session or rate telemetry")
func daemonHealthTelemetryContract() async throws {
    let root = try healthTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let runtime = DaemonServiceRuntime(baseRoot: root.appendingPathComponent("not-created"))
    await runtime.disableSensitiveReadAuthorizationForTesting()
    let request = DaemonXPCRequest(payload: .snapshot(.init()))
    let response = await runtime.handle(
        request,
        client: DaemonXPCClientIdentity(processIdentifier: 71, effectiveUserIdentifier: 501)
    )
    guard case .snapshot(let snapshot) = try response.successPayload(for: request) else {
        Issue.record("Expected a typed snapshot response")
        return
    }

    #expect(Date().timeIntervalSince(snapshot.updatedAt) < 1)
    #expect(snapshot.services.map(\.kind) == ServiceComponentKind.allCases)
    #expect(snapshot.services.allSatisfy { $0.lifecycle == .stopped })
    #expect(snapshot.services.allSatisfy { $0.observedAt >= $0.lastTransitionAt })
    #expect(snapshot.services.allSatisfy { $0.activeGeneration == nil })
    #expect(snapshot.sessions.availability == .unavailable)
    #expect(snapshot.sessions.value == nil)
    #expect(snapshot.throughput.availability == .unavailable)
    #expect(snapshot.activeTransferCount.availability == .available)
    #expect(snapshot.activeTransferCount.value == 0)
}

@Test("diagnostics publish to the same durable replay stream as snapshot revisions")
func diagnosticsPublishDurableEvents() async throws {
    let root = try healthTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let runtime = DaemonServiceRuntime(
        baseRoot: root,
        diagnosticEngine: DiagnosticEngine(
            runner: SuccessfulHealthCommandRunner(),
            ipconfigURL: root.appendingPathComponent("unavailable-ipconfig")
        )
    )
    await runtime.disableSensitiveReadAuthorizationForTesting()
    let client = DaemonXPCClientIdentity(processIdentifier: 72, effectiveUserIdentifier: 501)
    let diagnosticRequest = DaemonXPCRequest(
        payload: .diagnostics(.init(selectedInterface: nil, address: nil, httpPort: 8_080))
    )
    let diagnosticResponse = await runtime.handle(diagnosticRequest, client: client)
    guard case .success(.diagnosticsCompleted(let snapshot)) = diagnosticResponse.result,
          let report = snapshot.diagnostics.first else {
        Issue.record("Expected a diagnostic snapshot")
        return
    }

    let listingRequest = DaemonXPCRequest(payload: .listServiceEvents(.init()))
    let listingResponse = await runtime.handle(listingRequest, client: client)
    guard case .success(.serviceEventsListed(let page)) = listingResponse.result else {
        Issue.record("Expected a service-event replay page")
        return
    }
    #expect(page.events.contains { event in
        guard case .diagnosticCompleted(let replayed) = event.payload else { return false }
        return replayed == report
    })
    #expect(page.events.contains { event in
        guard case .snapshotChanged(let revision) = event.payload else { return false }
        return revision == 1
    })

    let reopened = DaemonServiceRuntime(baseRoot: root)
    await reopened.disableSensitiveReadAuthorizationForTesting()
    let reopenedRequest = DaemonXPCRequest(payload: .listServiceEvents(.init()))
    let reopenedResponse = await reopened.handle(reopenedRequest, client: client)
    guard case .success(.serviceEventsListed(let reopenedPage)) = reopenedResponse.result else {
        Issue.record("Expected the durable event stream after restart")
        return
    }
    #expect(reopenedPage == page)
}

private struct HeldPreflightRunner: CommandRunning {
    let entered: AsyncStream<Void>.Continuation
    let resume: AsyncStream<Void>

    func run(executable _: URL, arguments: [String], timeout _: Duration) async throws -> CommandResult {
        // Fail at the version probe, before any config file or child is created.
        #expect(arguments == ["--version"])
        entered.yield(())
        for await _ in resume { break }
        throw ServiceError.invalidConfiguration("Held preflight")
    }
}

@Test("Stop owns cleanup until an interrupted preflight returns", arguments: [false, true])
func stopDuringStartup(shutdown: Bool) async throws {
    let root = URL(fileURLWithPath: "/fixture/unused", isDirectory: true)
    let (entry, entered) = AsyncStream<Void>.makeStream()
    let (resume, release) = AsyncStream<Void>.makeStream()
    defer { release.finish() }
    let dns = DNSMasqSupervisor(
        executableURL: root.appendingPathComponent("unused"), configurationURL: root.appendingPathComponent("unused.conf"),
        runner: HeldPreflightRunner(entered: entered, resume: resume)
    )
    let smb = try TemporarySMBShareManager(
        allowedRoot: root, ledgerURL: root.appendingPathComponent("unused.json"),
        runner: SuccessfulHealthCommandRunner(), canMutateExternalShares: false
    )
    let coordinator = PXEServiceCoordinator(dnsmasq: dns, http: nil, smb: smb)
    let startup = Task {
        defer { entered.finish() }
        return try await coordinator.start(.init(
            proxyDHCP: .init(
                interfaceName: "fixture0", subnetNetwork: "192.0.2.0", subnetMask: "255.255.255.0",
                serverAddress: "192.0.2.2", tftpRoot: root, runsWithoutPrivileges: true
            ),
            httpProcess: .init(executableURL: root.appendingPathComponent("unused"), arguments: []),
            ownerPID: 42, activeGeneration: "pending"
        ))
    }
    var reached = false
    for await _ in entry { reached = true; break }
    try #require(reached)
    let stop = Task {
        if shutdown { try await coordinator.shutdown(maximumAttempts: 1) }
        else { try await coordinator.stop(force: true) }
    }
    let deadline = ContinuousClock.now.advanced(by: .seconds(2))
    var during = await coordinator.snapshot()
    while during.state == .starting, ContinuousClock.now < deadline {
        await Task.yield()
        during = await coordinator.snapshot()
    }
    #expect(during.state == .stopping)
    release.finish()
    await #expect(throws: ServiceError.invalidConfiguration("Held preflight")) { _ = try await startup.value }
    try await stop.value
    let stopped = await coordinator.snapshot()
    #expect(stopped.state == .idle)
    #expect(stopped.lease == nil)
    #expect(stopped.activeGeneration == nil)
    #expect(stopped.lastError == nil)
    #expect(stopped.services.allSatisfy { $0.lifecycle == .stopped })
}

private actor SuccessfulHealthCommandRunner: CommandRunning {
    func run(executable _: URL, arguments _: [String], timeout _: Duration) async throws -> CommandResult {
        CommandResult(status: 0, standardOutput: Data("ok".utf8), standardError: Data())
    }
}

private func healthTemporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("pxe-health-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func healthWindowsSMBContext() throws -> WindowsBootPublicationContext {
    let sessionID = UUID()
    let shareName = "PXEStudio-0123456789abcdef0123456789abcdef"
    let serverAddress = try IPv4Address("192.168.50.2")
    let createdAt = Date()
    let expiresAt = createdAt.addingTimeInterval(3_600)
    let admission = try WindowsSMBSessionAdmission(
        sessionID: sessionID,
        shareName: shareName,
        principal: "pxe-session",
        clientBinding: "525400600a55",
        credentialReference: UUID(),
        expiresAt: expiresAt
    )
    let bootstrap = Data(repeating: 0x5A, count: 64 * 1_024)
    let bootstrapSHA256 = SHA256.hash(data: bootstrap)
        .map { String(format: "%02x", $0) }
        .joined()
    let handoff = try WindowsSMBCredentialHandoff(
        sessionID: sessionID,
        brokerAddress: serverAddress,
        brokerPort: 9_091,
        oneTimeToken: String(repeating: "a", count: 64),
        tokenFingerprint: String(repeating: "b", count: 16),
        bootstrapExecutable: bootstrap,
        bootstrapSHA256: bootstrapSHA256
    )
    return WindowsBootPublicationContext(
        imageID: UUID(),
        shareName: shareName,
        admission: admission,
        serverAddress: serverAddress,
        createdAt: createdAt,
        expiresAt: expiresAt,
        installScript: Data(),
        winpeshlConfiguration: Data(),
        credentialHandoff: handoff
    )
}
