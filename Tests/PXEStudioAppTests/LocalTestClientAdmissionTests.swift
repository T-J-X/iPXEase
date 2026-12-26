import Foundation
import PXECore
import Testing
@testable import PXEServiceKit
@testable import PXEStudioApp

@Suite("Local Test Boot physical launch admission")
struct LocalTestClientAdmissionTests {
    @Test("Stop and a cancelled launch retain admission until noncooperative verification returns")
    func cancelRetainsPhysicalWorker() async throws {
        let gate = VerificationGate()
        let bridge = StudioLocalTestClientBridge(
            prepare: { _ in throw Failure.unexpected },
            register: { _ in throw Failure.unexpected },
            revoke: { reference in
                LocalTestClientBridgeStatus(sessionID: reference.sessionID,
                    bridgeID: reference.bridgeID, state: .stopped)
            }, status: { _ in throw Failure.unexpected })
        let launcher = StudioLocalTestClientSession(provider: { throw Failure.unexpected }, bridge: bridge,
            resourcesRoot: URL(fileURLWithPath: "/unused-synthetic-root"),
            guardian: InertGuardian(), qmp: InertQMP(),
            providerValidationOverride: { _ in try await gate.wait() })
        let authority = makeAuthority()
        let payload = DaemonTestClientLaunchPayload(interfaceName: "en7", firmware: .uefiX64, captureImageID: nil)
        let checks = LocalTestClientAuthorityChecks(validate: {}, activateScope: { _, _ in }, revokeScope: { _ in })
        let launch = Task { try await launcher.launch(payload: payload, authority: authority, checks: checks) }
        let stopped = Completion()
        var stop: Task<Void, Never>?
        do {
            try await waitUntil { await gate.isWaiting }
            launch.cancel()
            stop = Task { _ = try? await launcher.stop(reason: "Synthetic Stop"); await stopped.finish() }
            try await waitUntil { await launcher.phaseForTesting == .stopping }
            await #expect(throws: ServiceError.self) {
                _ = try await launcher.launch(payload: payload, authority: makeAuthority(), checks: checks)
            }
            #expect(await stopped.finished == false)
            await gate.release()
            _ = await launch.result
            await stop?.value
            #expect(await stopped.finished)
            #expect(await launcher.phaseForTesting == .idle)
        } catch {
            await gate.release(); launch.cancel()
            _ = await launch.result; await stop?.value
            throw error
        }
    }

    @Test("capture-only requests cannot enter the ordinary local client launcher")
    func captureIsSeparate() async {
        let launcher = StudioLocalTestClientSession(provider: { throw Failure.unexpected },
            bridge: StudioLocalTestClientBridge(prepare: { _ in throw Failure.unexpected },
                register: { _ in throw Failure.unexpected }, revoke: { _ in throw Failure.unexpected },
                status: { _ in throw Failure.unexpected }), resourcesRoot: URL(fileURLWithPath: "/unused"),
            guardian: InertGuardian(), qmp: InertQMP())
        let payload = DaemonTestClientLaunchPayload(interfaceName: "en7", firmware: .uefiX64, captureImageID: UUID())
        await #expect(throws: ServiceError.self) {
            _ = try await launcher.launch(payload: payload, authority: makeAuthority(),
                checks: LocalTestClientAuthorityChecks(validate: {}, activateScope: { _, _ in }, revokeScope: { _ in }))
        }
        #expect(await launcher.phaseForTesting == .idle)
    }

    @Test("Stop fences late bridge and tiny guardian replies after the worker drains", arguments: [false, true])
    func lateRepliesCannotLeaveResources(guardianLate: Bool) async throws {
        let root = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
            .appendingPathComponent("IPXLT-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: root) }
        let gate = LateReplyGate()
        let helper = LateBridge(gate: guardianLate ? nil : gate)
        let supervisor = LateGuardian(gate: guardianLate ? gate : nil)
        let provider = syntheticProvider()
        let launcher = StudioLocalTestClientSession(provider: { throw Failure.unexpected },
            bridge: StudioLocalTestClientBridge(prepare: { try await helper.prepare($0) },
                register: { _ in throw Failure.unexpected }, revoke: { await helper.revoke($0) },
                status: { _ in throw Failure.unexpected }), resourcesRoot: root,
            guardian: supervisor, qmp: InertQMP(), providerValidationOverride: { _ in provider },
            resourcesFactoryOverride: { id, provider, firmware, disk in
                try LocalTestClientResources(baseRoot: root, sessionID: id, provider: provider,
                    firmware: firmware, diskMegabytes: disk, availableBytes: 20 * 1_024 * 1_024 * 1_024)
            })
        let checks = LocalTestClientAuthorityChecks(validate: {}, activateScope: { _, _ in }, revokeScope: { _ in })
        let launch = Task {
            try await launcher.launch(payload: DaemonTestClientLaunchPayload(interfaceName: "en7", firmware: .legacyBIOS, captureImageID: nil),
                authority: makeAuthority(firmware: .legacyBIOS), checks: checks)
        }
        var stop: Task<TestClientStatus, Error>?
        do {
            try await waitUntil { await gate.isWaiting }
            stop = Task { try await launcher.stop(reason: "Synthetic late-reply Stop") }
            try await waitUntil {
                let revocations = await helper.revocations
                let stops = await supervisor.stops
                return revocations >= 1 && stops >= 1
            }
            #expect(await launcher.phaseForTesting == .stopping)
            await gate.release()
            _ = await launch.result
            try await waitUntil { await launcher.phaseForTesting == .idle }
            let result = try await stop!.value
            #expect(!result.running)
            #expect(result.cleanupDetail == nil)
            #expect(await helper.active == false)
            #expect(await supervisor.active == false)
            #expect(await helper.revocations >= 2)
            #expect(await supervisor.stops >= 2)
        } catch {
            await gate.release(); launch.cancel(); stop?.cancel()
            _ = await launch.result
            _ = await stop?.result
            _ = try? await launcher.stop(reason: "Synthetic fixture cleanup")
            throw error
        }
    }

    private func syntheticProvider() -> ValidatedLocalTestClientProvider {
        let source = LocalTestClientProvider(manifestURL: URL(fileURLWithPath: "/fixture/manifest"),
            expectedManifestSHA256: String(repeating: "a", count: 64),
            trustedGuardianURL: URL(fileURLWithPath: "/fixture/guardian"),
            trustedGuardianSHA256: String(repeating: "b", count: 64),
            trustedGuardianCodeDirectoryHashHex: String(repeating: "c", count: 40))
        return ValidatedLocalTestClientProvider(providerIdentitySHA256: String(repeating: "a", count: 64),
            executableURL: URL(fileURLWithPath: "/fixture/qemu-system-x86_64"),
            executableSHA256: String(repeating: "b", count: 64), codeDirectoryHashHex: String(repeating: "c", count: 40),
            guardianURL: source.trustedGuardianURL, guardianSHA256: source.trustedGuardianSHA256,
            guardianCodeDirectoryHashHex: source.trustedGuardianCodeDirectoryHashHex,
            version: "11.1.2", machine: "pc-q35-11.1", hostArchitecture: "arm64",
            biosURL: URL(fileURLWithPath: "/fixture/bios.bin"), networkROMURL: URL(fileURLWithPath: "/fixture/network.rom"),
            networkROMSHA256: String(repeating: "d", count: 64), uefiCodeURL: nil,
            uefiVariablesTemplateURL: nil, uefiVariablesTemplateSHA256: nil, selectedFirmware: .legacyBIOS, source: source)
    }

    private actor LateReplyGate {
        private var continuation: CheckedContinuation<Void, Never>?
        private var released = false
        var isWaiting: Bool { continuation != nil }
        func wait() async { if !released { await withCheckedContinuation { continuation = $0 } } }
        func release() { released = true; let pending = continuation; continuation = nil; pending?.resume() }
    }
    private actor LateBridge {
        let gate: LateReplyGate?
        private(set) var active = false
        private(set) var revocations = 0
        init(gate: LateReplyGate?) { self.gate = gate }
        func prepare(_ request: LocalTestClientBridgePrepareRequest) async -> LocalTestClientBridgeGrant {
            await gate?.wait()
            active = true
            let id = UUID()
            return LocalTestClientBridgeGrant(sessionID: request.sessionID, bridgeID: id, launchNonce: UUID(),
                deploymentRun: request.deploymentRun, network: request.network, runnerInstanceID: UUID(),
                runnerLeaseID: UUID(), lifecycleGeneration: 1, canonicalMAC: "02:00:00:00:00:37",
                endpointPath: "/private/tmp/IPXease-LocalTestBridge-\(id.uuidString)/ethernet.sock",
                maximumFrameBytes: 1518, expiresAt: Date().addingTimeInterval(120))
        }
        func revoke(_ reference: LocalTestClientBridgeReference) -> LocalTestClientBridgeStatus {
            revocations += 1; active = false
            return LocalTestClientBridgeStatus(sessionID: reference.sessionID, bridgeID: reference.bridgeID, state: .stopped)
        }
    }
    private actor LateGuardian: LocalTestClientGuardianDriving {
        let gate: LateReplyGate?
        private(set) var active = false
        private(set) var stops = 0
        init(gate: LateReplyGate?) { self.gate = gate }
        func prepare(_ request: LocalTestGuardianLaunch) async -> LocalTestGuardianReady {
            await gate?.wait(); active = true
            return LocalTestGuardianReady(nonce: request.nonce,
                guardian: .init(processIdentifier: 1001, parentProcessIdentifier: 123, effectiveUserIdentifier: 501,
                    startTimeSeconds: 1, startTimeMicroseconds: 2, executablePath: "/fixture/guardian"),
                gatedChild: .init(processIdentifier: 1002, parentProcessIdentifier: 1001, effectiveUserIdentifier: 501,
                    startTimeSeconds: 1, startTimeMicroseconds: 3, executablePath: "/fixture/guardian"))
        }
        func execute(nonce: UUID) throws { throw Failure.unexpected }
        func stop() { stops += 1; active = false }
        func isRunning() -> Bool { active }
    }

    private func makeAuthority(firmware: FirmwareMode = .uefiX64) -> ValidatedLocalTestClientAuthority {
        ValidatedLocalTestClientAuthority(sessionID: UUID(),
            owner: DaemonXPCClientIdentity(processIdentifier: 123, effectiveUserIdentifier: 501),
            deploymentRun: DeploymentRunIdentity(serviceInstanceID: UUID(), publicationGenerationID: UUID(), catalogRevision: 1),
            localLeaseID: UUID(), interfaceBinding: IPv4InterfaceBinding(interfaceName: "en7", address: "192.0.2.80",
                network: "192.0.2.0", netmask: "255.255.255.0", prefixLength: 24),
            httpPort: 8080, firmware: firmware, stopGeneration: 1, maximumRuntimeSeconds: 120)
    }
    private func waitUntil(_ predicate: () async -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !(await predicate()) {
            guard ContinuousClock.now < deadline else { throw Failure.timeout }
            try await Task.sleep(for: .milliseconds(1))
        }
    }
    private enum Failure: Error { case unexpected, timeout }
    private actor Completion { private(set) var finished = false; func finish() { finished = true } }
    private actor VerificationGate {
        private var continuation: CheckedContinuation<Void, Never>?
        private var released = false
        var isWaiting: Bool { continuation != nil }
        func wait() async throws -> ValidatedLocalTestClientProvider {
            if released { throw CancellationError() }
            await withCheckedContinuation { continuation = $0 }
            throw CancellationError()
        }
        func release() { released = true; let held = continuation; continuation = nil; held?.resume() }
    }
    private actor InertGuardian: LocalTestClientGuardianDriving {
        func prepare(_ launch: LocalTestGuardianLaunch) throws -> LocalTestGuardianReady { throw Failure.unexpected }
        func execute(nonce: UUID) throws { throw Failure.unexpected }
        func stop() {}
        func isRunning() -> Bool { false }
    }
    private actor InertQMP: LocalTestClientQMPDriving {
        func connect(socketURL: URL, expectedProcessIdentifier: Int32, onVerifiedSocket: @Sendable (LocalTestQMPSocketIdentity) throws -> Void) throws { throw Failure.unexpected }
        func resumeAndVerifyRunning() throws { throw Failure.unexpected }
        func quit() {}
        func close() {}
    }
}
