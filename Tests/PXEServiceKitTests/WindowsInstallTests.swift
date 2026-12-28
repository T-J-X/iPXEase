import CryptoKit
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Exact Windows install orchestration", .serialized)
struct WindowsInstallTests {
    @Test("Windows SMB requirements reject guest and writable fallbacks")
    func windowsSMBRequirementsFailClosed() {
        #expect(throws: ServiceError.self) {
            _ = try WindowsSMBSessionRequirements(guestAccess: true)
        }
        #expect(throws: ServiceError.self) {
            _ = try WindowsSMBSessionRequirements(readOnly: false)
        }
        #expect(throws: ServiceError.self) {
            _ = try WindowsSMBSessionRequirements(signingRequired: false)
        }
        #expect(throws: ServiceError.self) {
            _ = try WindowsSMBSessionRequirements(encryptionRequired: false)
        }
        #expect(WindowsSMBSessionAdmissionFailure.providerUnavailable.localizedDescription.contains("qualified SMB2/3"))
        #expect(WindowsSMBSessionAdmissionFailure.clientConflict.localizedDescription.contains("conflicts"))
    }

    @Test("Windows SMB admission request requires a safe client binding")
    func windowsSMBAdmissionRequestRejectsUnsafeBinding() throws {
        #expect(throws: ServiceError.self) {
            _ = try WindowsSMBSessionAdmissionRequest(
                sessionID: UUID(),
                shareName: "PXEStudio-0123456789abcdef0123456789abcdef",
                serverAddress: IPv4Address("192.0.2.44"),
                clientBinding: "client/with/path",
                expiresAt: Date().addingTimeInterval(3_600)
            )
        }
    }

    @Test("admission metadata decoding re-applies policy invariants")
    func admissionDecodingRevalidatesRequirements() throws {
        let admission = try windowsAdmission(
            sessionID: UUID(),
            shareName: "PXEStudio-0123456789abcdef0123456789abcdef",
            expiresAt: Date().addingTimeInterval(3_600)
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let encoded = try encoder.encode(admission)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var requirements = try #require(object["requirements"] as? [String: Any])
        requirements["signingRequired"] = false
        object["requirements"] = requirements
        let tampered = try JSONSerialization.data(withJSONObject: object)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        #expect(throws: (any Error).self) {
            _ = try decoder.decode(WindowsSMBSessionAdmission.self, from: tampered)
        }
    }

    @Test("admission timeout cancels before external activation")
    func admissionTimeoutRollsBackBeforeActivation() async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let prepared = try await makeWindowsManager(
            fixture: fixture,
            provider: WindowsAdmissionProvider(mode: .hang),
            admissionTimeout: .milliseconds(50)
        )
        await #expect(throws: WindowsSMBSessionAdmissionFailure.providerUnavailable) {
            try await prepared.manager.prepareAdditional(
                image: prepared.image,
                serverAddress: "192.168.50.2",
                clientBinding: "windows-client-01"
            )
        }
        #expect(await prepared.smb.activeShares().isEmpty)
        #expect(await prepared.mounter.unmountedDevices.count == 1)
    }

    @Test("an elapsed admission budget never calls the provider")
    func elapsedAdmissionBudget() async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let prepared = try await makeWindowsManager(fixture: fixture, admissionTimeout: .zero)
        await #expect(throws: WindowsSMBSessionAdmissionFailure.providerUnavailable) {
            _ = try await prepared.manager.prepareAdditional(
                image: prepared.image, serverAddress: "192.0.2.2", clientBinding: "fixture"
            )
        }
        #expect(await prepared.provider.admitted.isEmpty)
        #expect(await prepared.smb.activeShares().isEmpty)
        #expect(await prepared.mounter.unmountedDevices.count == 1)
    }

    @Test("a late admission is revoked or retained exactly until Stop confirms cleanup",
          arguments: [0, 2])
    func lateAdmissionRollback(revokeFailures: Int) async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let issuedAt = Date(timeIntervalSince1970: 1_800_000_000.25)
        let prepared = try await makeWindowsManager(
            fixture: fixture,
            provider: WindowsAdmissionProvider(
                mode: .returnAfterCancellation, revokeFailuresRemaining: revokeFailures
            ),
            admissionTimeout: .milliseconds(100), now: { issuedAt }
        )
        let expected: WindowsSMBSessionAdmissionFailure =
            revokeFailures == 0 ? .providerUnavailable : .cleanupIncomplete
        await #expect(throws: expected) {
            _ = try await prepared.manager.prepareAdditional(
                image: prepared.image, serverAddress: "192.0.2.2", clientBinding: "fixture"
            )
        }
        let admissions = await prepared.provider.admitted
        try #require(admissions.count == 1)
        #expect(admissions[0].expiresAt <= issuedAt.addingTimeInterval(60))
        #expect(await prepared.manager.activeContexts().isEmpty)
        #expect(await prepared.smb.activeShares().isEmpty)
        #expect(await prepared.mounter.unmountedDevices.count == 1)
        let ledger = fixture.root.appendingPathComponent("State/windows-admissions.json")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        func retained() throws -> [WindowsSMBSessionAdmission] {
            try decoder.decode([WindowsSMBSessionAdmission].self, from: Data(contentsOf: ledger))
        }
        if revokeFailures > 0 {
            #expect(try retained() == admissions)
            await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
                try await prepared.manager.stopAll()
            }
            #expect(try retained() == admissions)
        }
        try await prepared.manager.stopAll()
        try await prepared.manager.stopAll()
        #expect(try retained().isEmpty)
        #expect(await prepared.provider.revoked == admissions)
    }

    @Test("a provider's late cleanup failure remains visible after the source preparation timeout")
    func lateProviderCleanupFailure() async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let prepared = try await makeFullPreparationWindowsManager(
            fixture: fixture,
            provider: WindowsFullPreparationProvider(cleanupFailureOnCancellation: true),
            sourcePreparationTimeout: .milliseconds(100)
        )
        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            _ = try await prepared.manager.prepareAdditional(
                image: prepared.image, serverAddress: "192.0.2.2", clientBinding: "525400600735"
            )
        }
        #expect(await prepared.manager.activeContexts().isEmpty)
        #expect(await prepared.runner.addedNames.isEmpty)
        #expect(await prepared.mounter.unmountedDevices.count == 1)
        for _ in 0..<2 {
            await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
                try await prepared.manager.stopAll()
            }
        }
        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await prepared.manager.reconcileOrphanedAdmissions()
        }
        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            _ = try await prepared.manager.prepareAdditional(
                image: prepared.image, serverAddress: "192.0.2.2", clientBinding: "525400600735"
            )
        }
        #expect(await prepared.mounter.unmountedDevices.count == 1)
        #expect(await prepared.provider.revoked.isEmpty)
    }

    @Test("another session's admission never grants rollback authority", arguments: [false, true])
    func foreignAdmissionCannotBeRevoked(late: Bool) async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let prepared = try await makeWindowsManager(
            fixture: fixture,
            provider: WindowsAdmissionProvider(mode: late ? .foreignAfterCancellation : .foreign),
            admissionTimeout: late ? .milliseconds(100) : .seconds(3)
        )
        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            _ = try await prepared.manager.prepareAdditional(
                image: prepared.image, serverAddress: "192.0.2.2", clientBinding: "fixture"
            )
        }
        #expect(await prepared.provider.admitted.count == 1)
        #expect(await prepared.manager.activeContexts().isEmpty)
        #expect(await prepared.smb.activeShares().isEmpty)
        #expect(await prepared.mounter.unmountedDevices.count == 1)
        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await prepared.manager.stopAll()
        }
        #expect(await prepared.provider.revoked.isEmpty)
        let ledger = fixture.root.appendingPathComponent("State/windows-admissions.json")
        #expect(!FileManager.default.fileExists(atPath: ledger.path))
    }

    @Test("Pending Windows cleanup stays visible during a retry without losing the live lease", arguments: [false, true])
    func liveWindowsCleanup(active: Bool) async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let prepared = try await makeWindowsManager(
            fixture: fixture,
            provider: WindowsAdmissionProvider(mode: active ? .normal : .cleanupWithProof, revokeFailuresRemaining: 1)
        )
        let coordinator = PXEServiceCoordinator(
            dnsmasq: nil, http: nil, smb: prepared.smb, windowsSessions: prepared.manager
        )
        let lease = try await coordinator.start(.init(
            proxyDHCP: .init(
                interfaceName: "fixture0", subnetNetwork: "192.0.2.0", subnetMask: "255.255.255.0",
                serverAddress: "192.0.2.2", tftpRoot: fixture.root, runsWithoutPrivileges: true
            ),
            httpProcess: .init(executableURL: fixture.root.appendingPathComponent("unused"), arguments: []),
            ownerPID: 42
        ))
        if active {
            _ = try await prepared.manager.prepareAdditional(
                image: prepared.image, serverAddress: "192.0.2.2", clientBinding: "fixture"
            )
            await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
                try await prepared.manager.stopAll()
            }
        } else {
            await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
                _ = try await prepared.manager.prepareAdditional(
                    image: prepared.image, serverAddress: "192.0.2.2", clientBinding: "fixture"
                )
            }
        }
        let snapshot = await coordinator.snapshot()
        #expect(snapshot.state == .running)
        #expect(snapshot.lease?.id == lease.id)
        #expect(snapshot.activeSMBShares.isEmpty)
        let smb = try #require(snapshot.services.first { $0.kind == .smb })
        #expect(smb.lifecycle == .failed)
        #expect(smb.healthEvidence.map(\.kind) == [.notObserved])
        #expect(smb.lastError == WindowsSMBSessionAdmissionFailure.cleanupIncomplete.localizedDescription)
        #expect(snapshot.lastError == smb.lastError)

        await prepared.provider.pauseNextRevocation()
        let retry = Task { try await prepared.manager.stopAll() }
        #expect(await prepared.provider.waitUntilRevocationStarted())
        let pending = await coordinator.snapshot()
        await prepared.provider.releaseRevocation()
        try await retry.value
        #expect(pending.services.first { $0.kind == .smb }?.lifecycle == .failed)
        let recovered = await coordinator.snapshot()
        #expect(recovered.services.first { $0.kind == .smb }?.lifecycle == .stopped)
        #expect(recovered.lastError == nil)
        #expect(recovered.lease?.id == lease.id)
        try await coordinator.stop(force: true)
        let stopped = await coordinator.snapshot()
        #expect(stopped.state == .idle)
        #expect(stopped.lastError == nil)
        #expect(await prepared.provider.revoked.count == 1)
    }

    @Test("an exact proof from a failed provider cleanup remains eligible for Stop")
    func providerCleanupWithProof() async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let prepared = try await makeWindowsManager(
            fixture: fixture,
            provider: WindowsAdmissionProvider(mode: .cleanupWithProof, revokeFailuresRemaining: 1)
        )
        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            _ = try await prepared.manager.prepareAdditional(
                image: prepared.image, serverAddress: "192.0.2.2", clientBinding: "fixture"
            )
        }
        let issued = await prepared.provider.admitted
        try #require(issued.count == 1)
        let ledger = fixture.root.appendingPathComponent("State/windows-admissions.json")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        #expect(try decoder.decode([WindowsSMBSessionAdmission].self, from: Data(contentsOf: ledger)) == issued)
        #expect(await prepared.manager.activeContexts().isEmpty)
        #expect(await prepared.provider.revoked.isEmpty)
        try await prepared.manager.stopAll()
        try await prepared.manager.stopAll()
        #expect(await prepared.provider.revoked == issued)
        #expect(try decoder.decode([WindowsSMBSessionAdmission].self, from: Data(contentsOf: ledger)).isEmpty)
    }

#if DEBUG
    @Test("An unreadable Windows ledger cannot prove cleanup by disappearing or becoming empty", arguments: [false, true])
    func unreadableWindowsRecovery(replaceWithEmpty: Bool) async throws {
        let root = try windowsTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let state = root.appendingPathComponent("State", isDirectory: true)
        try FileManager.default.createDirectory(
            at: state, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        let url = state.appendingPathComponent("windows-admissions.json")
        try Data("invalid".utf8).write(to: url, options: .atomic)
        let provider = WindowsRecoveryTestProvider()
        let runtime = DaemonServiceRuntime(
            baseRoot: root, interfaceResolver: IPv4InterfaceResolver(candidates: { [] }),
            managementPolicy: ManagementOwnerPolicy(
                store: ManagementPolicyStore(databaseURL: state.appendingPathComponent("management.sqlite3")),
                accountResolver: WindowsRuntimeTestAccount()
            ),
            windowsSMBAdmissionProvider: provider
        )
        let owner = DaemonXPCClientIdentity(processIdentifier: 613, effectiveUserIdentifier: 501)
        if replaceWithEmpty {
            let stop = DaemonXPCRequest(payload: .stop(.init(reason: "operatorRetry", gracePeriod: 1)))
            let refused = await runtime.handle(stop, client: owner)
            #expect(refused.failure?.code == "windowsSessionCleanupIncomplete")
        } else {
            #expect(try await runtime.telemetrySnapshotForTesting().state == .failed)
        }
        try FileManager.default.moveItem(at: url, to: state.appendingPathComponent("held-fixture.json"))
        if replaceWithEmpty { try Data("[]".utf8).write(to: url, options: .atomic) }

        let status = try await runtime.telemetrySnapshotForTesting()
        #expect(status.state == .failed)
        #expect(status.activeTransferCount.value == nil)
        let retry = DaemonXPCRequest(payload: .stop(.init(
            reason: "helperMaintenance", gracePeriod: 1, holdForMaintenance: true
        )))
        let blocked = await runtime.handle(retry, client: owner)
        #expect(blocked.failure?.code == "windowsSessionCleanupIncomplete")
        #expect(await provider.reconciled.isEmpty)
    }

    @Test("A saved admission requires authorized, confirmed Stop after relaunch")
    func savedWindowsAdmissionRecovery() async throws {
        let root = try windowsTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let state = root.appendingPathComponent("State", isDirectory: true)
        try FileManager.default.createDirectory(
            at: state, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        let url = state.appendingPathComponent("windows-admissions.json")
        let proof = try windowsAdmission(
            sessionID: UUID(), shareName: "PXEStudio-0123456789abcdef0123456789abcdef",
            expiresAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let saved = try encoder.encode([proof])
        try saved.write(to: url, options: [.atomic])
        let provider = WindowsRecoveryTestProvider()
        let runtime = DaemonServiceRuntime(
            baseRoot: root, interfaceResolver: IPv4InterfaceResolver(candidates: { [] }),
            managementPolicy: ManagementOwnerPolicy(
                store: ManagementPolicyStore(databaseURL: state.appendingPathComponent("management.sqlite3")),
                accountResolver: WindowsRuntimeTestAccount()
            ),
            windowsSMBAdmissionProvider: provider
        )
        let owner = DaemonXPCClientIdentity(processIdentifier: 613, effectiveUserIdentifier: 501)
        let other = DaemonXPCClientIdentity(processIdentifier: 615, effectiveUserIdentifier: 502)
        func status() async throws -> PXECore.ServiceSnapshot {
            let request = DaemonXPCRequest(payload: .snapshot(.init()))
            let response = await runtime.handle(request, client: owner)
            guard case let .snapshot(snapshot) = try response.successPayload(for: request) else {
                throw DaemonXPCContractError.kindMismatch
            }
            return snapshot
        }
        func stopRequest() -> DaemonXPCRequest {
            DaemonXPCRequest(payload: .stop(.init(reason: "operatorRetry", gracePeriod: 8)))
        }

        let initial = try await status()
        #expect(initial.state == .failed)
        #expect(initial.services.first { $0.kind == .smb }?.lifecycle == .failed)
        #expect(initial.activeTransferCount.value == nil)
        #expect(initial.statusMessage?.contains("Stop Server") == true)

        // Preserve and restore the original inode. Test the gap between
        // observing a saved admission and making the first Stop request.
        let held = state.appendingPathComponent("held-fixture.json")
        let replacement = try windowsAdmission(
            sessionID: UUID(), shareName: "PXEStudio-fedcba9876543210fedcba9876543210",
            expiresAt: Date(timeIntervalSince1970: 1_700_000_001)
        )
        let alternatives: [Data?] = [nil, Data("[]".utf8), saved, try encoder.encode([replacement])]
        for alternative in alternatives {
            try FileManager.default.moveItem(at: url, to: held)
            if let alternative { try alternative.write(to: url, options: [.atomic]) }
            let changed = try await status()
            #expect(changed.state == .failed)
            #expect(changed.activeTransferCount.value == nil)
            #expect(changed.statusMessage?.contains("evidence changed") == true)
            let blocked = await runtime.handle(stopRequest(), client: owner)
            #expect(blocked.failure?.code == "windowsSessionCleanupIncomplete")
            #expect(await provider.reconciled.isEmpty)
            if let alternative {
                #expect(try Data(contentsOf: url) == alternative)
                try FileManager.default.removeItem(at: url)
            } else {
                #expect(!FileManager.default.fileExists(atPath: url.path))
            }
            try FileManager.default.moveItem(at: held, to: url)
        }

        let denied = await runtime.handle(stopRequest(), client: other)
        #expect(denied.failure?.code == "managementOwnerMismatch")
        let start = DaemonStartPayload(interfaceName: "fixture0", address: "192.0.2.10")
        let blocked = await runtime.handle(DaemonXPCRequest(payload: .start(start)), client: owner)
        #expect(blocked.failure?.code == "windowsSessionCleanupIncomplete")
        #expect(await provider.reconciled.isEmpty)
        #expect(try Data(contentsOf: url) == saved)

        let rejected = await runtime.handle(stopRequest(), client: owner)
        #expect(rejected.failure?.code == "windowsSessionCleanupIncomplete")
        #expect(rejected.failure?.message == initial.statusMessage)
        #expect(try await status().state == .failed)
        #expect(try Data(contentsOf: url) == saved)
        await provider.accept(proof, hold: true)
        let delayed = stopRequest()
        let first = Task { await runtime.handle(delayed, client: owner) }
        for _ in 0..<400 {
            if await provider.reconciled.count == 2 { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await provider.reconciled == [proof, proof])
        let overlapping = await runtime.handle(stopRequest(), client: owner)
        #expect(overlapping.failure?.code == "busy")
        await provider.accept(proof)
        let stale = await first.value
        #expect(stale.failure?.code == "busy")
        #expect(try Data(contentsOf: url) == saved)
        #expect(try await status().state == .failed)

        let retry = stopRequest()
        let result = await runtime.handle(retry, client: owner)
        guard case let .serverStopped(stopped) = try result.successPayload(for: retry) else {
            Issue.record("Expected the authorized Stop retry to confirm recovery.")
            return
        }
        #expect(stopped.state == .stopped)
        #expect(stopped.activeTransferCount.value == 0)
        #expect(stopped.sessions.value?.isEmpty == true)
        #expect(try WindowsAdmissionRecoveryEvidence.read(in: state) == nil)
        #expect(try await status().state == .stopped)
        #expect(await provider.reconciled == [proof, proof, proof])
    }

    @Test("Admission inspection rejects duplicate proofs and leaves empty history untouched")
    func savedWindowsAdmissionInspection() throws {
        let state = try windowsTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: state) }
        let url = state.appendingPathComponent("windows-admissions.json")
        #expect(try WindowsAdmissionRecoveryEvidence.read(in: state) == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        let empty = Data("[  ]".utf8)
        try empty.write(to: url, options: [.atomic])
        #expect(try WindowsAdmissionRecoveryEvidence.read(in: state) == nil)
        #expect(try Data(contentsOf: url) == empty)
        let proof = try windowsAdmission(
            sessionID: UUID(), shareName: "PXEStudio-0123456789abcdef0123456789abcdef",
            expiresAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let duplicate = try encoder.encode([proof, proof])
        try duplicate.write(to: url, options: [.atomic])
        #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            _ = try WindowsAdmissionRecoveryEvidence.read(in: state)
        }
        #expect(try Data(contentsOf: url) == duplicate)
    }

    @Test("Stop retries the exact Windows admission retained before coordinator startup",
          arguments: [false, true])
    func retainedWindowsPreparationStop(noProof: Bool) async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let prepared = try await makeWindowsManager(
            fixture: fixture,
            provider: WindowsAdmissionProvider(
                mode: noProof ? .foreign : .cleanupWithProof,
                revokeFailuresRemaining: noProof ? 0 : 3
            )
        )
        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            _ = try await prepared.manager.prepareAdditional(
                image: prepared.image, serverAddress: "192.0.2.2", clientBinding: "fixture"
            )
        }
        // The failed startup path immediately tries stopAll before it
        // retains the manager and returns the original startup failure.
        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await prepared.manager.stopAll()
        }
        let root = fixture.root.appendingPathComponent("Runtime", isDirectory: true)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        let policy = ManagementOwnerPolicy(
            store: ManagementPolicyStore(databaseURL: root.appendingPathComponent("State/management.sqlite3")),
            accountResolver: WindowsRuntimeTestAccount()
        )
        let runtime = DaemonServiceRuntime(
            baseRoot: root,
            interfaceResolver: IPv4InterfaceResolver(candidates: { [] }),
            managementPolicy: policy
        )
        let owner = DaemonXPCClientIdentity(processIdentifier: 613, effectiveUserIdentifier: 501)
        try await runtime.retainFailedWindowsStartForTesting(prepared.manager, client: owner)
        let failed = await runtime.handle(DaemonXPCRequest(payload: .stop(.init(
            reason: "helperMaintenance", gracePeriod: 1, holdForMaintenance: true
        ))), client: owner)
        #expect(failed.failure?.code == "windowsSessionCleanupIncomplete")
        #expect(await runtime.matchesWindowsPreparationForTesting(prepared.manager, owner: owner))
        let status = DaemonXPCRequest(payload: .snapshot(.init()))
        let response = await runtime.handle(status, client: owner)
        guard case let .snapshot(snapshot) = try response.successPayload(for: status) else {
            Issue.record("Expected the retained Windows cleanup state.")
            return
        }
        #expect(snapshot.state == .failed)
        #expect(snapshot.services.first { $0.kind == .smb }?.lifecycle == .failed)
        #expect(snapshot.activeTransferCount.availability == .unavailable)
        #expect(snapshot.activeTransferCount.value == nil)
        #expect(snapshot.statusMessage?.contains("cleanup") == true)
        let start = DaemonStartPayload(interfaceName: "fixture0", address: "192.0.2.10")
        let blocked = await runtime.handle(DaemonXPCRequest(payload: .start(start)), client: owner)
        #expect(blocked.failure?.code == "windowsSessionCleanupIncomplete")

        let retry = DaemonXPCRequest(payload: .stop(.init(reason: "operatorRetry", gracePeriod: 1)))
        let result = await runtime.handle(retry, client: owner)
        if noProof {
            #expect(result.failure?.code == "windowsSessionCleanupIncomplete")
            #expect(await runtime.matchesWindowsPreparationForTesting(prepared.manager, owner: owner))
            #expect(await prepared.provider.revoked.isEmpty)
            return
        }
        guard case let .serverStopped(stopped) = try result.successPayload(for: retry) else {
            Issue.record("Expected confirmed Stop after the exact revocation succeeded.")
            return
        }
        #expect(stopped.state == .stopped)
        #expect(stopped.services.first { $0.kind == .smb }?.lifecycle == .stopped)
        #expect(stopped.activeTransferCount.value == 0)
        #expect(await runtime.matchesWindowsPreparationForTesting(nil, owner: nil))
        let issued = await prepared.provider.admitted
        try #require(issued.count == 1)
        #expect(await prepared.provider.revoked == issued)

        // A new Start reaches the injected empty interface list. No system
        // interface lookup, service identity resolution or listener is needed.
        let admitted = await runtime.handle(DaemonXPCRequest(payload: .start(start)), client: owner)
        #expect(admitted.failure?.message.contains("not active on fixture0") == true)
        #expect(await prepared.provider.revoked == issued)
    }
#endif

    @Test("A restarted manager cannot confirm Stop until every saved admission is reconciled")
    func durableAdmissionReconcilesAfterRestart() async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let provider = WindowsAdmissionProvider(revokeFailuresRemaining: 1)
        _ = try await makeWindowsManager(fixture: fixture, provider: provider)
        let admission = try windowsAdmission(
            sessionID: UUID(),
            shareName: "PXEStudio-0123456789abcdef0123456789abcdef",
            expiresAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let other = try windowsAdmission(
            sessionID: UUID(),
            shareName: "PXEStudio-fedcba9876543210fedcba9876543210",
            expiresAt: Date(timeIntervalSince1970: 1_700_000_001)
        )
        let stateRoot = fixture.root.appendingPathComponent("State", isDirectory: true)
        try FileManager.default.createDirectory(at: stateRoot, withIntermediateDirectories: true)
        let ledgerURL = stateRoot.appendingPathComponent("windows-admissions.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode([admission, other]).write(to: ledgerURL, options: [.atomic])

        let restarted = try await makeWindowsManager(fixture: fixture, provider: provider)
        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await restarted.manager.reconcileOrphanedAdmissions()
        }
        #expect(await provider.revoked == [other])
        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await restarted.manager.stopAll()
        }
        #expect(try WindowsAdmissionRecoveryEvidence.read(in: stateRoot)?.admissions == [admission])

        try await restarted.manager.reconcileOrphanedAdmissions()
        try await restarted.manager.stopAll()
        #expect(await provider.revoked == [other, admission])
        let remaining = try JSONDecoder().decode([WindowsSMBSessionAdmission].self, from: Data(contentsOf: ledgerURL))
        #expect(remaining.isEmpty)
    }

    @Test("unbound runtime preparation ignores non-Windows catalog images")
    func unboundRuntimePreparationIgnoresLinuxImages() async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        var linux = fixture.image
        linux.classification.family = .ubuntu
        linux.classification.windowsMedia = nil
        let library = fixture.root.appendingPathComponent("Library", isDirectory: true)
        let state = fixture.root.appendingPathComponent("State", isDirectory: true)
        let smb = try TemporarySMBShareManager(
            allowedRoot: library,
            ledgerURL: state.appendingPathComponent("smb-shares.json"),
            runner: WindowsSharingRunner()
        )
        let manager = try WindowsInstallSessionManager(
            libraryRoot: library,
            stateRoot: state,
            smb: smb,
            timeToLive: 60,
            qualifications: [fixture.qualification]
        )
        let contexts = try await manager.prepare(images: [linux], serverAddress: "192.168.50.2")
        #expect(contexts.isEmpty)
        #expect(await manager.activeContexts().isEmpty)
        #expect(await smb.activeShares().isEmpty)
    }

    @Test("reserved SMB identities are not externally listed before admission")
    func reservedShareRemainsInactiveUntilActivation() async throws {
        let root = try windowsTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = root.appendingPathComponent("Library", isDirectory: true)
        let source = library.appendingPathComponent("Images", isDirectory: true)
        let state = root.appendingPathComponent("State", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        let runner = WindowsSharingRunner()
        let manager = try TemporarySMBShareManager(
            allowedRoot: library,
            ledgerURL: state.appendingPathComponent("smb-shares.json"),
            runner: runner
        )
        let reservation = try await manager.reserveShare(directory: source)
        #expect(!reservation.isActive)
        #expect(await manager.activeShares().isEmpty)
        #expect(await runner.addedNames.isEmpty)
        try await manager.removeShare(named: reservation.name)
        #expect(await runner.addedNames.isEmpty)
    }

    @Test("Stop reserves an idle coordinator until local shares retire", arguments: [false, true])
    func idleShareCleanup(failFirst: Bool) async throws {
        let root = try windowsTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Source", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let runner = WindowsSharingRunner(removalFailuresRemaining: failFirst ? 1 : 0)
        let manager = try TemporarySMBShareManager(
            allowedRoot: folder, ledgerURL: root.appendingPathComponent("State/shares.json"),
            sharingExecutable: root.appendingPathComponent("unused-sharing"),
            runner: runner, canMutateExternalShares: true
        )
        let share = try await manager.createShare(directory: folder)
        let coordinator = PXEServiceCoordinator(dnsmasq: nil, http: nil, smb: manager)
        let configuration = BackendStartConfiguration(
            proxyDHCP: .init(
                interfaceName: "fixture0", subnetNetwork: "192.0.2.0", subnetMask: "255.255.255.0",
                serverAddress: "192.0.2.2", tftpRoot: root, runsWithoutPrivileges: true
            ),
            httpProcess: .init(executableURL: root.appendingPathComponent("unused"), arguments: []),
            ownerPID: 42
        )
        let (started, signal) = AsyncStream<Void>.makeStream()
        let (release, resume) = AsyncStream<Void>.makeStream()
        defer { resume.finish() }
        await runner.onNextRemoval {
            signal.yield(())
            for await _ in release { break }
        }
        let stop = Task {
            defer { signal.finish() }
            try await coordinator.stop(force: true)
        }
        var removing = false
        for await _ in started { removing = true; break }
        try #require(removing)
        #expect(await coordinator.snapshot().state == .stopping)
        await #expect(throws: ServiceError.serviceAlreadyRunning) { _ = try await coordinator.start(configuration) }
        resume.finish()
        if failFirst {
            await #expect(throws: ServiceError.self) { try await stop.value }
            #expect(await coordinator.snapshot().state == .failed)
            try await coordinator.stop(force: true)
        } else {
            try await stop.value
        }
        #expect(await runner.removedNames == [share.name])
        #expect(await coordinator.snapshot().state == .idle)
        let lease = try await coordinator.start(configuration)
        try await coordinator.stop(leaseID: lease.id)
    }

    @Test("reserved SMB records survive restart and clean up an external crash-window share")
    func reservedShareRecoversAcrossRestartAndExternalAdd() async throws {
        let root = try windowsTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = root.appendingPathComponent("Library", isDirectory: true)
        let source = library.appendingPathComponent("Images", isDirectory: true)
        let state = root.appendingPathComponent("State", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        let ledgerURL = state.appendingPathComponent("smb-shares.json")
        let runner = WindowsSharingRunner()
        let first = try TemporarySMBShareManager(
            allowedRoot: library,
            ledgerURL: ledgerURL,
            runner: runner,
            canMutateExternalShares: true
        )
        let reservation = try await first.reserveShare(directory: source)
        let persisted = try JSONDecoder().decode(
            [TemporarySMBShare].self,
            from: Data(contentsOf: ledgerURL)
        )
        #expect(persisted == [reservation])

        // Simulate a daemon dying after the external registration succeeded,
        // but before activateShare could persist isActive=true.
        _ = try await runner.run(
            executable: URL(fileURLWithPath: "/usr/sbin/sharing"),
            arguments: ["-a", source.path, "-n", reservation.name, "-S", reservation.name, "-s", "001", "-g", "000", "-E", "1", "-R", "1"],
            timeout: .seconds(15)
        )

        let restarted = try TemporarySMBShareManager(
            allowedRoot: library,
            ledgerURL: ledgerURL,
            runner: runner,
            canMutateExternalShares: true
        )
        try await restarted.cleanUpOrphans()
        #expect(await runner.removedNames == [reservation.name])
        #expect(await restarted.activeShares().isEmpty)

        // Cleanup is idempotent after the exact owned record has been
        // removed; a second restart must not recreate or remove anything.
        let secondRestart = try TemporarySMBShareManager(
            allowedRoot: library,
            ledgerURL: ledgerURL,
            runner: runner,
            canMutateExternalShares: true
        )
        try await secondRestart.cleanUpOrphans()
        #expect(await runner.removedNames == [reservation.name])
        let remaining = try JSONDecoder().decode(
            [TemporarySMBShare].self,
            from: Data(contentsOf: ledgerURL)
        )
        #expect(remaining.isEmpty)
    }

    @Test("mismatched admission is revoked before mount cleanup")
    func mismatchedAdmissionRollsBackSafely() async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let prepared = try await makeWindowsManager(
            fixture: fixture,
            provider: WindowsAdmissionProvider(mode: .wrongClient)
        )
        await #expect(throws: WindowsSMBSessionAdmissionFailure.requirementsRejected) {
            try await prepared.manager.prepare(
                images: [prepared.image],
                serverAddress: "192.168.50.2",
                clientBinding: "windows-client-01"
            )
        }
        #expect(await prepared.provider.admitted.count == 1)
        #expect(await prepared.provider.revoked.count == 1)
        #expect(await prepared.manager.activeContexts().isEmpty)
        #expect(await prepared.smb.activeShares().isEmpty)
        #expect(await prepared.mounter.unmountedDevices.count == 1)
    }

    @Test("same-image concurrent preparation admits at most one transaction")
    func concurrentPreparationReservesImage() async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let prepared = try await makeWindowsManager(fixture: fixture)
        let results = await withTaskGroup(of: Result<WindowsInstallSessionPreparationReceipt, Error>.self, returning: [Result<WindowsInstallSessionPreparationReceipt, Error>].self) { group in
            for _ in 0..<2 {
                group.addTask {
                    do {
                        return .success(try await prepared.manager.prepareAdditional(
                            image: prepared.image,
                            serverAddress: "192.168.50.2",
                            clientBinding: "windows-client-01"
                        ))
                    } catch {
                        return .failure(error)
                    }
                }
            }
            var results: [Result<WindowsInstallSessionPreparationReceipt, Error>] = []
            for await result in group { results.append(result) }
            return results
        }
        let successes = results.filter { if case .success = $0 { return true }; return false }
        #expect(successes.count == 1)
        #expect(await prepared.provider.admitted.count == 1)
        #expect(await prepared.smb.activeShares().count == 1)
        try await prepared.manager.stopAll()
    }

    @Test("stopAll invalidates admission in flight before it can publish")
    func stopAllInvalidatesInFlightPreparation() async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let prepared = try await makeWindowsManager(
            fixture: fixture,
            provider: WindowsAdmissionProvider(mode: .waitForRelease),
            admissionTimeout: .seconds(5)
        )
        let preparation = Task {
            do {
                return Result<WindowsInstallSessionPreparationReceipt, Error>.success(
                    try await prepared.manager.prepareAdditional(
                        image: prepared.image,
                        serverAddress: "192.168.50.2",
                        clientBinding: "windows-client-01"
                    )
                )
            } catch {
                return Result<WindowsInstallSessionPreparationReceipt, Error>.failure(error)
            }
        }
        await prepared.provider.waitUntilAdmissionStarted()

        // stopAll must invalidate the suspended generation even though no
        // completed session is present yet.
        try await prepared.manager.stopAll()
        await prepared.provider.releaseAdmission()

        let result = await preparation.value
        if case .success = result {
            Issue.record("An invalidated preparation published a session.")
        }
        #expect(await prepared.manager.activeContexts().isEmpty)
        #expect(await prepared.smb.activeShares().isEmpty)
        #expect(await prepared.provider.admitted.count == 1)
        #expect(await prepared.provider.revoked.count == 1)
        #expect(await prepared.mounter.unmountedDevices.count == 1)
    }

    @Test("failed selection rollback preserves an unrelated client session")
    func failedSelectionRollbackPreservesUnrelatedClient() async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let prepared = try await makeWindowsManager(fixture: fixture)
        let imageB = try makeAdditionalWindowsImage(
            basedOn: prepared.image,
            fixtureRoot: fixture.root
        )

        let receiptA = try await prepared.manager.prepareAdditional(
            image: prepared.image,
            serverAddress: "192.168.50.2",
            clientBinding: "windows-client-01"
        )
        let receiptB = try await prepared.manager.prepareAdditional(
            image: imageB,
            serverAddress: "192.168.50.2",
            clientBinding: "windows-client-02"
        )
        #expect(receiptA.newlyCreated)
        #expect(receiptB.newlyCreated)

        #expect(try await prepared.manager.rollback(receiptB))

        #expect(await prepared.manager.activeContexts() == [receiptA.context])
        #expect(await prepared.provider.revoked == [receiptB.context.admission])
        #expect(await prepared.smb.activeShares().map(\.name) == [receiptA.context.shareName])

        try await prepared.manager.stopAll()
    }

    @Test("reused session receipt never grants rollback authority")
    func reusedSessionReceiptNeverRevokesSession() async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let prepared = try await makeWindowsManager(fixture: fixture)

        let created = try await prepared.manager.prepareAdditional(
            image: prepared.image,
            serverAddress: "192.168.50.2",
            clientBinding: "windows-client-01"
        )
        let reused = try await prepared.manager.prepareAdditional(
            image: prepared.image,
            serverAddress: "192.168.50.2",
            clientBinding: "windows-client-01"
        )
        #expect(created.newlyCreated)
        #expect(!reused.newlyCreated)
        #expect(reused.context == created.context)
        #expect(reused.ownership == created.ownership)

        let didRollback = try await prepared.manager.rollback(reused)
        #expect(!didRollback)
        #expect(await prepared.manager.activeContexts() == [created.context])
        #expect(await prepared.provider.revoked.isEmpty)

        try await prepared.manager.stopAll()
    }

    @Test("stale receipt cannot revoke a replacement session")
    func staleReceiptCannotRevokeReplacement() async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let prepared = try await makeWindowsManager(fixture: fixture)

        let stale = try await prepared.manager.prepareAdditional(
            image: prepared.image,
            serverAddress: "192.168.50.2",
            clientBinding: "windows-client-01"
        )
        _ = try await prepared.manager.rollback(stale)
        let replacement = try await prepared.manager.prepareAdditional(
            image: prepared.image,
            serverAddress: "192.168.50.2",
            clientBinding: "windows-client-01"
        )
        #expect(replacement.newlyCreated)
        #expect(replacement.ownership != stale.ownership)
        let manager = prepared.manager
        #expect(!(await manager.acceptsExpiryCallback(for: stale.ownership)))
        #expect(await manager.acceptsExpiryCallback(for: replacement.ownership))
        let (release, resume) = AsyncStream<Void>.makeStream()
        let cancelled = Task {
            for await _ in release { break }
            return await manager.acceptsExpiryCallback(for: replacement.ownership)
        }
        cancelled.cancel()
        resume.finish()
        #expect(!(await cancelled.value))

        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await prepared.manager.rollback(stale)
        }
        #expect(await prepared.manager.activeContexts() == [replacement.context])
        #expect(await prepared.provider.revoked == [stale.context.admission])

        try await prepared.manager.stopAll()
    }

    @Test("rollback reconciliation makes publisher and helper match active sessions")
    func rollbackReconcilesWindowsContextProjections() async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let prepared = try await makeWindowsManager(fixture: fixture)
        let imageB = try makeAdditionalWindowsImage(
            basedOn: prepared.image,
            fixtureRoot: fixture.root
        )
        let receiptA = try await prepared.manager.prepareAdditional(
            image: prepared.image,
            serverAddress: "192.168.50.2",
            clientBinding: "windows-client-01"
        )
        let receiptB = try await prepared.manager.prepareAdditional(
            image: imageB,
            serverAddress: "192.168.50.2",
            clientBinding: "windows-client-02"
        )
        let publisher = BootScriptPublisher(
            libraryRoot: fixture.root,
            windowsPublicationContexts: [
                receiptA.context.imageID: receiptA.context,
                receiptB.context.imageID: receiptB.context,
            ]
        )
        let coordinator = PXEServiceCoordinator(
            dnsmasq: nil,
            http: nil,
            smb: prepared.smb,
            windowsSessions: prepared.manager
        )
        await coordinator.updateHelperOwnedSMBContexts([receiptA.context, receiptB.context])

        _ = try await prepared.manager.rollback(receiptB)
        let authoritative = try await DaemonServiceRuntime.reconcileWindowsPublicationContexts(
            manager: prepared.manager,
            publisher: publisher,
            coordinator: coordinator
        )

        #expect(authoritative == [receiptA.context.imageID: receiptA.context])
        #expect(await publisher.windowsPublicationContextsSnapshot() == authoritative)
        #expect(await coordinator.helperOwnedWindowsSMBSessionIdentities() == [
            receiptA.ownership.imageID: receiptA.ownership,
        ])

        try await prepared.manager.stopAll()
    }

    @Test("existing session rejects a different client binding")
    func crossClientReuseIsRejected() async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let prepared = try await makeWindowsManager(fixture: fixture)
        _ = try await prepared.manager.prepareAdditional(
            image: prepared.image,
            serverAddress: "192.168.50.2",
            clientBinding: "windows-client-01"
        )
        await #expect(throws: WindowsSMBSessionAdmissionFailure.clientConflict) {
            try await prepared.manager.prepareAdditional(
                image: prepared.image,
                serverAddress: "192.168.50.2",
                clientBinding: "windows-client-02"
            )
        }
        try await prepared.manager.stopAll()
    }

    @Test("Stop keeps unconfirmed SMB visible after publication is withdrawn", arguments: [false, true])
    func supervisedWindowsCleanup(started: Bool) async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let prepared = try await makeWindowsManager(
            fixture: fixture, provider: WindowsAdmissionProvider(revokeFailuresRemaining: 1)
        )
        let receipt = try await prepared.manager.prepareAdditional(
            image: prepared.image, serverAddress: "192.0.2.2", clientBinding: "windows-client-01"
        )
        let coordinator = PXEServiceCoordinator(
            dnsmasq: nil, http: nil, smb: prepared.smb, windowsSessions: prepared.manager
        )
        let configuration = BackendStartConfiguration(
            proxyDHCP: .init(
                interfaceName: "fixture0", subnetNetwork: "192.0.2.0", subnetMask: "255.255.255.0",
                serverAddress: "192.0.2.2", tftpRoot: fixture.root, runsWithoutPrivileges: true
            ),
            httpProcess: .init(executableURL: fixture.root.appendingPathComponent("unused"), arguments: []),
            ownerPID: 42
        )
        if started { _ = try await coordinator.start(configuration) }

        await #expect(throws: ServiceError.self) { try await coordinator.stop(force: true) }
        #expect(await prepared.manager.activeContexts().isEmpty)
        #expect(await prepared.provider.revoked.isEmpty)
        for _ in 0..<2 {
            let snapshot = await coordinator.snapshot()
            #expect(snapshot.state == .failed)
            let smb = try #require(snapshot.services.first { $0.kind == .smb })
            #expect(smb.lifecycle == .failed)
            #expect(smb.bindEndpoints.isEmpty)
            #expect(smb.lastError == WindowsSMBSessionAdmissionFailure.cleanupIncomplete.localizedDescription)
            #expect(smb.healthEvidence.map(\.kind) == [.notObserved])
        }

        if !started {
            await #expect(throws: ServiceError.busy(retryAfterMilliseconds: 2_000)) {
                _ = try await coordinator.start(configuration)
            }
            let pending = await coordinator.snapshot()
            #expect(pending.state == .failed)
            #expect(pending.lease == nil)
        }
        try await coordinator.stop(force: true)
        let stopped = await coordinator.snapshot()
        #expect(stopped.state == .idle)
        #expect(stopped.services.first { $0.kind == .smb }?.lifecycle == .stopped)
        #expect(await prepared.provider.revoked == [receipt.context.admission])
        if !started {
            let restarted = try await coordinator.start(configuration)
            try await coordinator.stop(leaseID: restarted.id)
        }
    }

    @Test("teardown is unpublishable before the first cleanup await resumes")
    func teardownImmediatelyStopsPublicationAndReuse() async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let provider = WindowsAdmissionProvider(suspendRevocation: true)
        let prepared = try await makeWindowsManager(
            fixture: fixture,
            provider: provider
        )
        let imageB = try makeAdditionalWindowsImage(
            basedOn: prepared.image,
            fixtureRoot: fixture.root
        )
        let receiptA = try await prepared.manager.prepareAdditional(
            image: prepared.image,
            serverAddress: "192.168.50.2",
            clientBinding: "windows-client-01"
        )
        let receiptB = try await prepared.manager.prepareAdditional(
            image: imageB,
            serverAddress: "192.168.50.2",
            clientBinding: "windows-client-02"
        )

        let teardown = Task {
            try await prepared.manager.rollback(receiptB)
        }
        #expect(await provider.waitUntilRevocationStarted())

        #expect(await prepared.manager.activeContexts() == [receiptA.context])
        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await prepared.manager.prepareAdditional(
                image: imageB,
                serverAddress: "192.168.50.2",
                clientBinding: "windows-client-02"
            )
        }
        let unrelatedReuse: Result<WindowsInstallSessionPreparationReceipt, Error>
        do {
            unrelatedReuse = .success(try await prepared.manager.prepareAdditional(
                image: prepared.image,
                serverAddress: "192.168.50.2",
                clientBinding: "windows-client-01"
            ))
        } catch {
            unrelatedReuse = .failure(error)
        }
        if case let .success(receipt) = unrelatedReuse {
            #expect(!receipt.newlyCreated)
            #expect(receipt.context == receiptA.context)
        } else {
            Issue.record("An unrelated active Windows session became unavailable during teardown.")
        }

        await provider.releaseRevocation()
        #expect(try await teardown.value)
        #expect(await prepared.manager.activeContexts() == [receiptA.context])

        try await prepared.manager.stopAll()
    }

    @Test("Superseded health reads are bounded and preserve Stop authority", arguments: [false, true])
    func supersededHealthRead(cancel: Bool) async throws {
        let root = URL(fileURLWithPath: "/fixture/unused", isDirectory: true)
        let smb = try TemporarySMBShareManager(
            allowedRoot: root, ledgerURL: root.appendingPathComponent("unused.json"),
            runner: WindowsSharingRunner(), canMutateExternalShares: false
        )
        let coordinator = PXEServiceCoordinator(dnsmasq: nil, http: nil, smb: smb)
        let lease = try await coordinator.start(.init(
            proxyDHCP: .init(
                interfaceName: "fixture0", subnetNetwork: "192.0.2.0", subnetMask: "255.255.255.0",
                serverAddress: "192.0.2.2", tftpRoot: root, runsWithoutPrivileges: true
            ),
            httpProcess: .init(executableURL: root.appendingPathComponent("unused"), arguments: []),
            ownerPID: 42
        ))
        let (samples, observed) = AsyncStream<Void>.makeStream()
        let (release, resume) = AsyncStream<Void>.makeStream()
        let read = Task {
            defer { observed.finish() }
            return await coordinator.snapshot {
                observed.yield(())
                for await _ in release { break }
            }
        }
        var attempts = 0
        for await _ in samples {
            attempts += 1
            if attempts <= 4 { await coordinator.updateActiveGeneration(UUID()) }
            if cancel { read.cancel() }
            resume.yield(())
        }
        resume.finish()
        let result = await read.value
        #expect(attempts == (cancel ? 1 : 3))
        #expect(result.services.first { $0.kind == .smb }?.lifecycle == .unavailable)
        #expect(result.reportedState == .degraded)
        #expect(result.lease == lease)
        #expect(result.state == .running)
        let fresh = await coordinator.snapshot()
        #expect(fresh.services.first { $0.kind == .smb }?.lifecycle == .stopped)
        #expect(fresh.reportedState == .running)
        #expect(fresh.lastError == nil)
        await #expect(throws: ServiceError.leaseRejected) { try await coordinator.stop(leaseID: UUID()) }
        try await coordinator.stop(leaseID: lease.id)
    }

    @Test("The scheduled Stop retry reaches the retained mount without cancelling itself")
    func scheduledWindowsCleanup() async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let prepared = try await makeWindowsManager(fixture: fixture)
        let receipt = try await prepared.manager.prepareAdditional(
            image: prepared.image, serverAddress: "192.0.2.2", clientBinding: "fixture"
        )
        let coordinator = PXEServiceCoordinator(
            dnsmasq: nil, http: nil, smb: prepared.smb, windowsSessions: prepared.manager
        )
        let mounter = prepared.mounter
        let (attempts, report) = AsyncStream<Bool>.makeStream()
        await mounter.onNextUnmount {
            await mounter.onNextUnmount {
                report.yield(Task.isCancelled)
                try Task.checkCancellation()
            }
            throw ServiceError.invalidConfiguration("Injected first detach failure.")
        }
        await #expect(throws: ServiceError.self) { try await coordinator.stop(force: true) }
        let deadline = ContinuousClock.now.advanced(by: .seconds(6))
        var snapshot = await coordinator.snapshot()
        while snapshot.state != .idle, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(25))
            snapshot = await coordinator.snapshot()
        }
        report.finish()
        let cancellations = await attempts.reduce(into: [Bool]()) { $0.append($1) }
        #expect(cancellations == [false])
        #expect(snapshot.state == .idle)
        #expect(snapshot.lastError == nil)
        #expect(await prepared.provider.revoked == [receipt.context.admission])
    }

    @Test("A failed detach stays visible until exact cleanup finishes", arguments: [false, true])
    func retainedWindowsDetach(otherActive: Bool) async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let prepared = try await makeWindowsManager(fixture: fixture)
        let coordinator = PXEServiceCoordinator(
            dnsmasq: nil, http: nil, smb: prepared.smb, windowsSessions: prepared.manager
        )
        let lease = try await coordinator.start(.init(
            proxyDHCP: .init(
                interfaceName: "fixture0", subnetNetwork: "192.0.2.0", subnetMask: "255.255.255.0",
                serverAddress: "192.0.2.2", tftpRoot: fixture.root, runsWithoutPrivileges: true
            ),
            httpProcess: .init(executableURL: fixture.root.appendingPathComponent("unused"), arguments: []),
            ownerPID: 42
        ))
        var survivors: [WindowsBootPublicationContext] = []
        if otherActive {
            let other = try makeAdditionalWindowsImage(basedOn: prepared.image, fixtureRoot: fixture.root)
            let receipt = try await prepared.manager.prepareAdditional(
                image: other, serverAddress: "192.0.2.2", clientBinding: "other"
            )
            survivors.append(receipt.context)
        }
        let owner = try await prepared.manager.prepareAdditional(
            image: prepared.image, serverAddress: "192.0.2.2", clientBinding: "fixture"
        )
        let healthy: ServiceComponentLifecycle = otherActive ? .running : .stopped
        for retry in [false, true] {
            let (sampled, signalSample) = AsyncStream<Void>.makeStream()
            let (releaseSample, resumeSample) = AsyncStream<Void>.makeStream()
            let earlier = Task {
                defer { signalSample.finish() }
                return await coordinator.snapshot {
                    signalSample.yield(())
                    for await _ in releaseSample { break }
                }
            }
            for await _ in sampled { break }
            defer { resumeSample.finish() }

            let (started, signal) = AsyncStream<Void>.makeStream()
            let (release, resume) = AsyncStream<Void>.makeStream()
            await prepared.mounter.onNextUnmount {
                signal.yield(())
                for await _ in release { break }
                if !retry { throw ServiceError.invalidConfiguration("Injected detach failure.") }
            }
            let cleanup = Task {
                defer { signal.finish() }
                return try await prepared.manager.rollback(owner)
            }
            for await _ in started { break }
            let pending = await coordinator.snapshot()
            resume.finish()
            #expect(pending.state == .running)
            #expect(pending.lease?.id == lease.id)
            #expect(pending.activeSMBShares == survivors.map(\.shareName))
            #expect(pending.services.first { $0.kind == .smb }?.lifecycle ==
                (retry ? .failed : (otherActive ? .running : .stopping)))
            if retry {
                #expect(try await cleanup.value)
            } else {
                await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) { try await cleanup.value }
            }
            let settled = await coordinator.snapshot()
            resumeSample.finish()
            let delayed = await earlier.value
            #expect(delayed.lease == lease)
            #expect(delayed.activeSMBShares == settled.activeSMBShares)
            #expect(delayed.lastError == settled.lastError)
            #expect(delayed.reportedState == (retry ? .running : .degraded))
            #expect(delayed.services.first { $0.kind == .smb }?.lifecycle == (retry ? healthy : .failed))
            #expect(settled.services.first { $0.kind == .smb }?.lifecycle == (retry ? healthy : .failed))
            #expect(settled.lastError == (retry ? nil : WindowsSMBSessionAdmissionFailure.cleanupIncomplete.localizedDescription))
            #expect(await prepared.manager.activeContexts() == survivors)
            #expect(await prepared.provider.revoked == [owner.context.admission])
        }
        try await coordinator.stop(force: true)
    }

    @Test("failed partial teardown stays unpublishable until exact retry completes")
    func revokeFailureStillTeardownAndRetry() async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let prepared = try await makeWindowsManager(
            fixture: fixture,
            provider: WindowsAdmissionProvider(revokeFailuresRemaining: 1)
        )
        let imageB = try makeAdditionalWindowsImage(
            basedOn: prepared.image,
            fixtureRoot: fixture.root
        )
        let receiptA = try await prepared.manager.prepareAdditional(
            image: prepared.image,
            serverAddress: "192.168.50.2",
            clientBinding: "windows-client-01"
        )
        let receiptB = try await prepared.manager.prepareAdditional(
            image: imageB,
            serverAddress: "192.168.50.2",
            clientBinding: "windows-client-02"
        )

        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await prepared.manager.rollback(receiptB)
        }
        #expect(await prepared.manager.activeContexts() == [receiptA.context])
        #expect(await prepared.smb.activeShares().map(\.name) == [receiptA.context.shareName])
        #expect(await prepared.mounter.unmountedDevices.count == 1)
        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await prepared.manager.prepareAdditional(
                image: imageB,
                serverAddress: "192.168.50.2",
                clientBinding: "windows-client-02"
            )
        }

        #expect(try await prepared.manager.rollback(receiptB))
        #expect(await prepared.manager.activeContexts() == [receiptA.context])
        #expect(await prepared.provider.revoked == [receiptB.context.admission])
        #expect(await prepared.mounter.unmountedDevices.count == 1)

        try await prepared.manager.stopAll()
    }

    @Test("expired retained sessions are excluded from publishable contexts")
    func expiredSessionsAreNotPublishable() async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let clock = LockedWindowsSessionClock(
            Date(timeIntervalSince1970: 1_700_000_000)
        )
        let prepared = try await makeWindowsManager(
            fixture: fixture,
            now: clock.now
        )
        let receipt = try await prepared.manager.prepareAdditional(
            image: prepared.image,
            serverAddress: "192.168.50.2",
            clientBinding: "windows-client-01"
        )
        #expect(await prepared.manager.activeContexts() == [receipt.context])

        clock.advance(by: 61)

        #expect(await prepared.manager.activeContexts().isEmpty)
        try await prepared.manager.stopAll()
        #expect(await prepared.provider.revoked == [receipt.context.admission])
    }

    @Test("mounted Windows metadata wins over a misleading Windows 10 filename")
    func mountedBuildMetadataClassifiesWindows11() async throws {
        let root = try windowsTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let sources = root.appendingPathComponent("sources", isDirectory: true)
        let boot = root.appendingPathComponent("boot", isDirectory: true)
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: boot, withIntermediateDirectories: true)
        try Data("boot image".utf8).write(to: sources.appendingPathComponent("boot.wim"))
        try Data("bcd".utf8).write(to: boot.appendingPathComponent("bcd"))
        try Data("BuildNumber = 26100\nBuildLab = 26100.1.amd64fre.ge_release".utf8)
            .write(to: sources.appendingPathComponent("product.ini"))

        let classification = try await BundledISOClassifier().classify(
            sourceFilename: "Windows10_22H2.iso",
            mountedAt: root
        )
        #expect(classification.family == .windows11)
        #expect(classification.displayName == "Windows 11")
        #expect(classification.version == "26100")
    }

    @Test("UTF-16 Windows metadata wins when the filename says Windows 10")
    func utf16BuildMetadataClassifiesWindows11() async throws {
        let root = try windowsTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let sources = root.appendingPathComponent("sources", isDirectory: true)
        let boot = root.appendingPathComponent("boot", isDirectory: true)
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: boot, withIntermediateDirectories: true)
        try Data("boot image".utf8).write(to: sources.appendingPathComponent("boot.wim"))
        try Data("bcd".utf8).write(to: boot.appendingPathComponent("bcd"))
        let metadata = "CurrentBuildNumber=26100\r\nBuildLabEx=26100.1742.amd64fre.ge_release\r\n"
        var utf16 = Data([0xFF, 0xFE])
        for codeUnit in metadata.utf16 {
            utf16.append(UInt8(codeUnit & 0x00FF))
            utf16.append(UInt8((codeUnit >> 8) & 0x00FF))
        }
        try utf16.write(to: sources.appendingPathComponent("product.ini"))

        let classification = try await BundledISOClassifier().classify(
            sourceFilename: "Windows10_22H2.iso",
            mountedAt: root
        )
        #expect(classification.family == .windows11)
        #expect(classification.displayName == "Windows 11")
        #expect(classification.version == "26100")
    }

    @Test("the bundled LTSC qualification is byte-exact and records WIM metadata")
    func exactQualificationCatalog() throws {
        let qualification = try #require(WindowsMediaQualificationCatalog.match(
            sha256: "4f59662a96fc1da48c1b415d6c369d08af55ddd64e8f1c84e0166d9e50405d7a",
            byteCount: 5_144_817_664
        ))
        #expect(qualification.metadata.build == 26_100)
        #expect(qualification.metadata.servicingBuild == 1_742)
        #expect(qualification.metadata.language == "en-US")
        #expect(qualification.metadata.bootIndex == 2)
        #expect(qualification.metadata.editions.count == 3)
        #expect(WindowsMediaQualificationCatalog.match(
            sha256: String(repeating: "0", count: 64),
            byteCount: qualification.isoByteCount
        ) == nil)
        let classification = qualification.classification()
        #expect(classification.version == "26100.1742")
        #expect(classification.recipeID == "org.pxestudio.windows11.ltsc2024")
        #expect(classification.requiredRelativePaths == ["boot/bcd", "boot/boot.sdi", "sources/boot.wim"])
        #expect(!classification.supportedFirmware.contains(.secureBootX64))
    }

    @Test("normalized catalog storage preserves exact Windows qualification metadata")
    func qualificationMetadataRoundTrips() async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let store = CatalogStore(catalogURL: fixture.root.appendingPathComponent("catalog.sqlite3"))
        let catalog = ImageCatalog(revision: 9, images: [fixture.image])
        try await store.save(catalog)
        let reloaded = try await store.load()
        let reloadedImage = try #require(reloaded.images.first)
        #expect(reloaded.schemaVersion == catalog.schemaVersion)
        #expect(reloaded.revision == catalog.revision)
        #expect(reloaded.images.count == catalog.images.count)
        #expect(reloadedImage.id == fixture.image.id)
        #expect(reloadedImage.importedAt == fixture.image.importedAt)
        #expect(reloadedImage.classification == fixture.image.classification)
        #expect(reloadedImage.state == fixture.image.state)
        #expect(reloadedImage.sourceIntegrity == fixture.image.sourceIntegrity)
        #expect(reloadedImage.extractedAssetIntegrity == fixture.image.extractedAssetIntegrity)
        #expect(reloaded == catalog)
    }

    @Test("the retained exact LTSC ISO imports Ready with detached, integrity-bound boot assets")
    func importsRetainedExactISO() async throws {
        guard let path = ProcessInfo.processInfo.environment["PXE_STUDIO_WINDOWS_ISO"],
              !path.isEmpty else { return }
        let source = URL(fileURLWithPath: path).standardizedFileURL
        let root = try windowsTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let libraryRoot = root.appendingPathComponent("Library", isDirectory: true)
        let mounter = SystemDiskImageMounter(
            stagingRoot: root.appendingPathComponent("ISOInspection", isDirectory: true)
        )
        let library = try ManagedLibrary(root: libraryRoot, mounter: mounter)

        let imported = try await library.importISO(
            from: source,
            options: ImportOptions(inspectMountedContents: true, minimumFreeSpaceReserve: 0)
        )
        #expect(imported.sha256 == "4f59662a96fc1da48c1b415d6c369d08af55ddd64e8f1c84e0166d9e50405d7a")
        #expect(imported.byteCount == 5_144_817_664)
        #expect(imported.statusMessage == nil)
        #expect(imported.state == .ready)
        #expect(imported.classification.recipeID == "org.pxestudio.windows11.ltsc2024")
        #expect(imported.classification.windowsMedia?.qualificationID ==
            "windows11-ltsc2024-en-us-amd64-26100.1742-f6b14814")
        #expect(imported.sourceIntegrityState == .verified)
        #expect(imported.extractedAssetIntegrityState == .verified)
        #expect(imported.extractedAssetIntegrity?.map(\.relativePath) == [
            "boot/bcd", "boot/boot.sdi", "sources/boot.wim",
        ])
        #expect(imported.extractedAssetIntegrity?.map(\.byteCount) == [
            16_384, 3_170_304, 539_092_340,
        ])
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(
            "State/iso-mount.json"
        ).path))
        let reopened = try ManagedLibrary(root: libraryRoot, mounter: nil)
        let persisted = try #require(try await reopened.catalogSnapshot().images.first)
        #expect(persisted.state == .ready)
        #expect(persisted.sha256 == imported.sha256)
        #expect(persisted.classification.windowsMedia == imported.classification.windowsMedia)
        #expect(persisted.sourceIntegrityState == .verified)
        #expect(persisted.extractedAssetIntegrity == imported.extractedAssetIntegrity)
    }

    @Test("qualified Windows assets pass readiness and render deterministic wimboot destinations")
    func qualifiedReadiness() throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let assessment = fixture.validator.assess(
            image: fixture.image,
            libraryRoot: fixture.root,
            endpoint: fixture.endpoint,
            requireRecordedIntegrity: false
        )
        #expect(assessment.isReady)
        #expect(assessment.assetIntegrity.map(\.relativePath) == ["boot/bcd", "boot/boot.sdi", "sources/boot.wim"])

        let renderedEntry = try BootImageScriptFactory.makeBootEntry(
            fixture.image,
            endpoint: fixture.endpoint,
            libraryRoot: fixture.root
        )
        let entry = try #require(renderedEntry)
        let script = try IPXEScriptRenderer.renderBootScript(endpoint: fixture.endpoint, entry: entry)
        #expect(script.contains("/runtime/wimboot"))
        #expect(script.contains("--name BCD"))
        #expect(script.contains("--name boot.sdi"))
        #expect(script.contains("--name pxease-media.iso"))
        #expect(!script.contains("--name pxease-media.iso.wim"))
        #expect(script.contains("--name boot.wim"))
        #expect(script.contains("--name install.bat"))
        #expect(script.contains("--name winpeshl.ini"))
        let mediaPosition = try #require(script.range(of: "--name pxease-media.iso")?.lowerBound)
        let bootWIMPosition = try #require(script.range(of: "--name boot.wim")?.lowerBound)
        let installScriptPosition = try #require(script.range(of: "--name install.bat")?.lowerBound)
        #expect(mediaPosition < bootWIMPosition)
        #expect(bootWIMPosition < installScriptPosition)

        var unqualified = fixture.image
        unqualified.sha256 = String(repeating: "0", count: 64)
        let rejected = fixture.validator.assess(
            image: unqualified,
            libraryRoot: fixture.root,
            endpoint: fixture.endpoint,
            requireRecordedIntegrity: false
        )
        #expect(!rejected.isReady)
        #expect(rejected.message?.contains("Exact Windows media metadata") == true)
    }

    @Test("Windows publication asset sealing snapshots wimboot and session scripts")
    func publishesSessionAssets() async throws {
        var fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let assessment = fixture.validator.assess(
            image: fixture.image,
            libraryRoot: fixture.root,
            endpoint: fixture.endpoint,
            requireRecordedIntegrity: false
        )
        #expect(assessment.isReady)
        fixture.image.sourceIntegrity = assessment.sourceIntegrity
        fixture.image.sourceIntegrityState = .verified
        fixture.image.extractedAssetIntegrity = assessment.assetIntegrity
        fixture.image.extractedAssetIntegrityState = .verified

        let admission = try windowsAdmission(
            sessionID: UUID(),
            shareName: "PXEStudio-0123456789abcdef0123456789abcdef",
            expiresAt: Date().addingTimeInterval(3_600)
        )
        let mediaBinding = try windowsMediaBindingArtifact(
            at: fixture.root.appendingPathComponent("ManualMediaBindings", isDirectory: true),
            identity: admission.sessionID
        )
        let context = WindowsBootPublicationContext(
            imageID: fixture.image.id,
            shareName: "PXEStudio-0123456789abcdef0123456789abcdef",
            admission: admission,
            serverAddress: fixture.endpoint.address,
            createdAt: Date(),
            expiresAt: Date().addingTimeInterval(3_600),
            installScript: Data("@echo off\r\nZ:\\setup.exe\r\n".utf8),
            winpeshlConfiguration: Data("[LaunchApps]\r\ninstall.bat\r\n".utf8),
            credentialHandoff: try windowsCredentialHandoff(
                sessionID: admission.sessionID,
                address: fixture.endpoint.address
            ),
            mediaBinding: mediaBinding
        )
        let wimboot = fixture.root.appendingPathComponent("wimboot")
        try Data("verified-wimboot".utf8).write(to: wimboot)
        let publisher = BootScriptPublisher(
            libraryRoot: fixture.root,
            faultInjector: { _, _ in },
            windowsWimbootURL: wimboot,
            windowsPublicationContexts: [fixture.image.id: context],
            windowsMediaQualifications: [fixture.qualification],
            publicationBlockReasonForFamily: { _ in nil }
        )
        let generation = fixture.root.appendingPathComponent("WindowsAssetSealing", isDirectory: true)
        try FileManager.default.createDirectory(at: generation, withIntermediateDirectories: true)
        let assets = try await publisher.collectWindowsPublicationAssets(
            for: fixture.image,
            context: context,
            generationRoot: generation
        )
        let sealedBatch = try Data(contentsOf: generation.appendingPathComponent(
            "Payloads/\(fixture.image.id.uuidString)/assets/session/install.bat"
        ))
        #expect(sealedBatch == context.installScript)
        #expect(assets.contains { $0.route.hasSuffix("/runtime/wimboot") })
        #expect(assets.contains { $0.route.hasSuffix("/session/pxease-media.iso") })
        #expect(assets.contains { $0.route.hasSuffix("/session/install.bat") })
        #expect(assets.contains { $0.route.hasSuffix("/session/winpeshl.ini") })
        let sealedMediaBinding = generation.appendingPathComponent(
            "Payloads/\(fixture.image.id.uuidString)/assets/session/pxease-media.iso"
        )
        #expect(try Data(contentsOf: sealedMediaBinding) == Data(contentsOf: mediaBinding.containerURL))

        let publication = try await publisher.publish(
            catalog: ImageCatalog(revision: 1, images: [fixture.image]),
            serverAddress: fixture.endpoint.address.rawValue,
            httpPort: fixture.endpoint.port
        )
        let manifest = try JSONDecoder().decode(
            BootGenerationManifest.self,
            from: Data(contentsOf: publication.generationURL.appendingPathComponent("manifest.json"))
        )
        #expect(!manifest.assets.contains {
            $0.route == "/assets/\(fixture.image.id.uuidString)/source.iso"
        })
        #expect(manifest.assets.contains {
            $0.route == "/assets/\(fixture.image.id.uuidString)/session/pxease-media.iso"
        })
        #expect(!FileManager.default.fileExists(atPath: publication.generationURL.appendingPathComponent(
            "Payloads/\(fixture.image.id.uuidString)/source.iso"
        ).path))
        let imageScript = try String(
            contentsOf: publication.generationURL.appendingPathComponent(
                "Images/\(fixture.image.id.uuidString).ipxe"
            ),
            encoding: .utf8
        )
        #expect(!imageScript.contains("/source.iso"))
        #expect(imageScript.contains("/session/pxease-media.iso"))
        #expect(!imageScript.contains("pxease-media.iso.wim"))
    }

    @Test("the system media-binding builder emits a mountable WIM-free Setup layout")
    func systemMediaBindingBuilderProducesQualifiedLocalLayout() async throws {
        let root = try windowsTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("QualifiedSource", isDirectory: true)
        let boot = source.appendingPathComponent("Boot", isDirectory: true)
        let efi = source.appendingPathComponent("Efi", isDirectory: true)
        let sources = source.appendingPathComponent("Sources", isDirectory: true)
        for directory in [boot, efi, sources] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        try Data("bcd".utf8).write(to: boot.appendingPathComponent("BCD"))
        try Data("bootx64".utf8).write(to: efi.appendingPathComponent("bootx64.efi"))
        let setupHostData = Data("qualified setup host".utf8)
        try setupHostData.write(to: sources.appendingPathComponent("SetupHost.exe"))
        try Data("excluded boot image".utf8).write(to: sources.appendingPathComponent("boot.wim"))
        try Data("excluded install image".utf8).write(to: sources.appendingPathComponent("install.wim"))
        try Data("excluded split image".utf8).write(to: sources.appendingPathComponent("install2.swm"))
        try Data("setup engine".utf8).write(to: source.appendingPathComponent("setup.exe"))

        let qualification = WindowsMediaQualification(
            isoSHA256: String(repeating: "a", count: 64),
            isoByteCount: 1,
            displayName: "Synthetic exact Windows media",
            metadata: testWindowsMetadata(),
            requiredFiles: [
                .init(
                    relativePath: "sources/setuphost.exe",
                    byteCount: Int64(setupHostData.count),
                    sha256: windowsDigest(setupHostData)
                ),
            ]
        )
        let stateRoot = root.appendingPathComponent("State", isDirectory: true)
        try FileManager.default.createDirectory(at: stateRoot, withIntermediateDirectories: true)
        let builder = SystemWindowsSetupMediaBindingBuilder(stateRoot: stateRoot)
        let artifact = try await builder.build(
            sourceRoot: source,
            qualification: qualification,
            identity: UUID()
        )
        #expect(artifact.byteCount >= 34 * 1_024)
        #expect(artifact.byteCount % 2_048 == 0)
        #expect(artifact.sha256 == windowsDigest(try Data(contentsOf: artifact.containerURL)))

        let mounter = SystemDiskImageMounter(
            stagingRoot: root.appendingPathComponent("MountedBinding", isDirectory: true)
        )
        let mounted = try await mounter.mountReadOnly(imageURL: artifact.containerURL)
        do {
            #expect(FileManager.default.fileExists(atPath: mounted.mountPoint.appendingPathComponent("Boot").path))
            #expect(FileManager.default.fileExists(atPath: mounted.mountPoint.appendingPathComponent("Efi").path))
            #expect(FileManager.default.fileExists(atPath: mounted.mountPoint.appendingPathComponent("Sources").path))
            #expect(try Data(contentsOf: mounted.mountPoint.appendingPathComponent(
                "Sources/SetupHost.exe"
            )) == setupHostData)
            let mountedSources = try FileManager.default.contentsOfDirectory(
                atPath: mounted.mountPoint.appendingPathComponent("Sources").path
            ).sorted()
            let mountedMarker = try? Data(contentsOf: mounted.mountPoint.appendingPathComponent(
                "Sources/install.wim"
            ))
            #expect(
                mountedMarker == SystemWindowsSetupMediaBindingBuilder.markerData,
                "Mounted Sources entries: \(mountedSources)"
            )
            #expect(!FileManager.default.fileExists(atPath: mounted.mountPoint.appendingPathComponent(
                "Sources/boot.wim"
            ).path))
            #expect(!FileManager.default.fileExists(atPath: mounted.mountPoint.appendingPathComponent(
                "Sources/install2.swm"
            ).path))
            try await mounter.unmount(mounted)
        } catch {
            try? await mounter.unmount(mounted)
            throw error
        }
        try builder.remove(artifact)
        #expect(!FileManager.default.fileExists(atPath: artifact.containerURL.path))
    }

    @Test("the retained exact LTSC ISO produces the qualified local Setup binding")
    func retainedExactISOProducesQualifiedLocalBinding() async throws {
        guard let path = ProcessInfo.processInfo.environment["PXE_STUDIO_WINDOWS_ISO"],
              !path.isEmpty else { return }
        let sourceISO = URL(fileURLWithPath: path).standardizedFileURL
        let qualification = try #require(WindowsMediaQualificationCatalog.builtIn.first)
        let root = try windowsTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let sourceMounter: SystemDiskImageMounter?
        let mountedSource: MountedDiskImage?
        let sourceRoot: URL
        if let mountedPath = ProcessInfo.processInfo.environment["PXE_STUDIO_WINDOWS_MOUNT"],
           !mountedPath.isEmpty {
            sourceMounter = nil
            mountedSource = nil
            sourceRoot = URL(fileURLWithPath: mountedPath, isDirectory: true).standardizedFileURL
        } else {
            let mounter = SystemDiskImageMounter(
                stagingRoot: root.appendingPathComponent("MountedSource", isDirectory: true)
            )
            let mounted = try await mounter.mountReadOnly(imageURL: sourceISO)
            sourceMounter = mounter
            mountedSource = mounted
            sourceRoot = mounted.mountPoint
        }
        do {
            try qualification.validateMountedLayout(at: sourceRoot)
            let stateRoot = root.appendingPathComponent("State", isDirectory: true)
            try FileManager.default.createDirectory(at: stateRoot, withIntermediateDirectories: true)
            let builder = SystemWindowsSetupMediaBindingBuilder(stateRoot: stateRoot)
            let artifact = try await builder.build(
                sourceRoot: sourceRoot,
                qualification: qualification,
                identity: UUID()
            )
            do {
                #expect(artifact.byteCount > 200 * 1_024 * 1_024)
                #expect(artifact.byteCount < 400 * 1_024 * 1_024)
                #expect(artifact.byteCount % 2_048 == 0)
                let bindingMounter = SystemDiskImageMounter(
                    stagingRoot: root.appendingPathComponent("MountedBinding", isDirectory: true)
                )
                let mountedBinding = try await bindingMounter.mountReadOnly(imageURL: artifact.containerURL)
                do {
                    let setupHost = mountedBinding.mountPoint.appendingPathComponent("sources/setuphost.exe")
                    #expect(try bootPublicationSHA256(of: setupHost) ==
                        "38ff494411bcf5d43d8d60924a5592e3a703aae9b2785930c058cb1c291e6f11")
                    #expect(try Data(contentsOf: mountedBinding.mountPoint.appendingPathComponent(
                        "sources/install.wim"
                    )) == SystemWindowsSetupMediaBindingBuilder.markerData)
                    #expect(!FileManager.default.fileExists(atPath: mountedBinding.mountPoint.appendingPathComponent(
                        "sources/boot.wim"
                    ).path))
                    #expect(!FileManager.default.fileExists(atPath: mountedBinding.mountPoint.appendingPathComponent(
                        "sources/install.esd"
                    ).path))
                    try await bindingMounter.unmount(mountedBinding)
                } catch {
                    try? await bindingMounter.unmount(mountedBinding)
                    throw error
                }
                try builder.remove(artifact)
            } catch {
                try? builder.remove(artifact)
                throw error
            }
            if let sourceMounter, let mountedSource {
                try await sourceMounter.unmount(mountedSource)
            }
        } catch {
            if let sourceMounter, let mountedSource {
                try? await sourceMounter.unmount(mountedSource)
            }
            throw error
        }
    }

    @Test("Local Windows setup launcher selects install media with an absolute drive root")
    func localWindowsSetupLauncherUsesAbsoluteMediaRoot() async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let wimboot = fixture.root.appendingPathComponent("wimboot")
        try Data("verified-wimboot".utf8).write(to: wimboot)
        let publisher = BootScriptPublisher(
            libraryRoot: fixture.root,
            faultInjector: { _, _ in },
            windowsWimbootURL: wimboot,
            windowsMediaQualifications: [fixture.qualification]
        )
        let generation = fixture.root.appendingPathComponent("WindowsLocalAssetSealing", isDirectory: true)
        try FileManager.default.createDirectory(at: generation, withIntermediateDirectories: true)

        let assets = try await publisher.collectWindowsLocalPublicationAssets(
            for: fixture.image,
            generationRoot: generation
        )
        let batchData = try Data(contentsOf: generation.appendingPathComponent(
            "Payloads/\(fixture.image.id.uuidString)/assets/session/install.bat"
        ))
        let batch = try #require(String(data: batchData, encoding: .utf8))

        #expect(batch.contains(#"set "PXE_SOURCE=%%D:""#))
        #expect(batch.contains(#""%PXE_SOURCE%\setup.exe""#))
        #expect(batch.contains(#"sources\install.wim"#))
        #expect(batch.contains(#"sources\install.esd"#))
        #expect(batch.contains(#"sources\install.swm"#))
        #expect(!batch.contains("/unattend:"))
        #expect(batch.contains(#" V W Y Z) do if exist "%%D:\setup.exe""#))
        #expect(!batch.contains(#" V W X Y Z) do if exist "%%D:\setup.exe""#))
        #expect(!batch.contains(#"set "PXE_SOURCE=%%D""#))
        #expect(assets.contains { $0.route.hasSuffix("/session/install.bat") })
    }

    @Test("Windows unattended publication asset sealing snapshots unattend.xml")
    func windowsUnattendedAssetSealingSnapshotsUnattend() async throws {
        var fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let assessment = fixture.validator.assess(
            image: fixture.image,
            libraryRoot: fixture.root,
            endpoint: fixture.endpoint,
            requireRecordedIntegrity: false
        )
        #expect(assessment.isReady)
        fixture.image.sourceIntegrity = assessment.sourceIntegrity
        fixture.image.sourceIntegrityState = .verified
        fixture.image.extractedAssetIntegrity = assessment.assetIntegrity
        fixture.image.extractedAssetIntegrityState = .verified

        let config = WindowsUnattendConfiguration()
        let payload = UnattendedInstallPayload.windowsUnattend(config)
        let unattendData = try #require(UnattendedPayloadSerializer.serialize(payload: payload, file: "unattend.xml"))

        let admission = try windowsAdmission(
            sessionID: UUID(),
            shareName: "PXEStudio-0123456789abcdef0123456789abcdef",
            expiresAt: Date().addingTimeInterval(3_600)
        )
        let mediaBinding = try windowsMediaBindingArtifact(
            at: fixture.root.appendingPathComponent("UnattendedMediaBindings", isDirectory: true),
            identity: admission.sessionID
        )
        let context = WindowsBootPublicationContext(
            imageID: fixture.image.id,
            shareName: "PXEStudio-0123456789abcdef0123456789abcdef",
            admission: admission,
            serverAddress: fixture.endpoint.address,
            createdAt: Date(),
            expiresAt: Date().addingTimeInterval(3_600),
            installScript: Data("@echo off\r\nif exist unattend.xml ( Z:\\setup.exe /unattend:unattend.xml ) else ( Z:\\setup.exe )\r\n".utf8),
            winpeshlConfiguration: Data("[LaunchApps]\r\ninstall.bat\r\n".utf8),
            unattendConfiguration: unattendData,
            credentialHandoff: try windowsCredentialHandoff(
                sessionID: admission.sessionID,
                address: fixture.endpoint.address
            ),
            mediaBinding: mediaBinding
        )
        let wimboot = fixture.root.appendingPathComponent("wimboot")
        try Data("verified-wimboot".utf8).write(to: wimboot)
        let publisher = BootScriptPublisher(
            libraryRoot: fixture.root,
            faultInjector: { _, _ in },
            windowsWimbootURL: wimboot,
            windowsPublicationContexts: [fixture.image.id: context],
            windowsMediaQualifications: [fixture.qualification]
        )
        let generation = fixture.root.appendingPathComponent("WindowsUnattendedAssetSealing", isDirectory: true)
        try FileManager.default.createDirectory(at: generation, withIntermediateDirectories: true)
        let assets = try await publisher.collectWindowsPublicationAssets(
            for: fixture.image,
            context: context,
            generationRoot: generation
        )
        let sealedUnattend = try Data(contentsOf: generation.appendingPathComponent(
            "Payloads/\(fixture.image.id.uuidString)/assets/session/unattend.xml"
        ))
        #expect(sealedUnattend == unattendData)
        #expect(assets.contains { $0.route.hasSuffix("/runtime/wimboot") })
        #expect(assets.contains { $0.route.hasSuffix("/session/pxease-media.iso") })
        #expect(assets.contains { $0.route.hasSuffix("/session/install.bat") })
        #expect(assets.contains { $0.route.hasSuffix("/session/winpeshl.ini") })
        #expect(assets.contains { $0.route.hasSuffix("/session/unattend.xml") })

        let profileID = UUID()
        let profileGeneration = fixture.root.appendingPathComponent("WindowsUnattendedProfileAssetSealing", isDirectory: true)
        try FileManager.default.createDirectory(at: profileGeneration, withIntermediateDirectories: true)
        let profileAssets = try await publisher.collectWindowsPublicationAssets(
            for: fixture.image,
            context: context,
            unattendedPayload: payload,
            unattendedProfileID: profileID,
            generationRoot: profileGeneration
        )
        let profileFilename = "unattend-\(profileID.uuidString).xml"
        let sealedProfileUnattend = try Data(contentsOf: profileGeneration.appendingPathComponent(
            "Payloads/\(fixture.image.id.uuidString)/assets/session/\(profileFilename)"
        ))
        #expect(sealedProfileUnattend == unattendData)
        #expect(profileAssets.contains { $0.route.hasSuffix("/session/\(profileFilename)") })

        let localGeneration = fixture.root.appendingPathComponent("WindowsUnattendedLocalAssetSealing", isDirectory: true)
        try FileManager.default.createDirectory(at: localGeneration, withIntermediateDirectories: true)
        _ = try await publisher.collectWindowsLocalPublicationAssets(
            for: fixture.image,
            unattendedPayload: payload,
            unattendedProfileID: profileID,
            generationRoot: localGeneration
        )
        let localBatchData = try Data(contentsOf: localGeneration.appendingPathComponent(
            "Payloads/\(fixture.image.id.uuidString)/assets/session/install.bat"
        ))
        let localBatch = try #require(String(data: localBatchData, encoding: .utf8))
        #expect(localBatch.contains("/unattend:%PXE_UNATTEND%"))
        #expect(localBatch.contains("X:\\unattend.xml"))
        #expect(localBatch.contains("X:\\Windows\\System32\\unattend.xml"))
        #expect(localBatch.contains("profile-bound Windows answer file"))
        #expect(localBatch.contains("/copylogs %PXE_COPY_LOGS%"))
        #expect(localBatch.contains(#"set "PXE_SETUP_EXIT_CODE=%errorlevel%""#))
        #expect(localBatch.contains("IPXease Windows Setup exit code:"))

        // Check boot entry contains unattend.xml
        let entry = try #require(try BootImageScriptFactory.makeBootEntry(
            fixture.image,
            endpoint: fixture.endpoint,
            libraryRoot: fixture.root,
            unattended: true,
            unattendedProfileID: profileID
        ))
        guard case .windows(_, let files) = entry.payload else {
            Issue.record("Expected .windows payload")
            return
        }
        #expect(files.contains { $0.destinationName == "unattend.xml" })
        #expect(files.contains { $0.source.rawValue.hasSuffix("/session/\(profileFilename)") })

        let attendedProfileID = UUID()
        let attendedFilename = "unattend-\(attendedProfileID.uuidString).xml"
        let attendedGeneration = fixture.root.appendingPathComponent(
            "WindowsAttendedProfilePolicySealing",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: attendedGeneration, withIntermediateDirectories: true)
        let attendedAssets = try await publisher.collectWindowsPublicationAssets(
            for: fixture.image,
            context: context,
            unattendedPayload: payload,
            unattendedProfileID: attendedProfileID,
            installMode: .manual,
            generationRoot: attendedGeneration
        )
        let attendedData = try Data(contentsOf: attendedGeneration.appendingPathComponent(
            "Payloads/\(fixture.image.id.uuidString)/assets/session/\(attendedFilename)"
        ))
        let attendedXML = try #require(String(data: attendedData, encoding: .utf8))
        #expect(attendedAssets.contains { $0.route.hasSuffix("/session/\(attendedFilename)") })
        #expect(!attendedXML.contains("<DiskConfiguration>"))
        #expect(!attendedXML.contains("<ImageInstall>"))
        #expect(attendedXML.contains("<Name>Admin</Name>"))

        let attendedEntry = try #require(try BootImageScriptFactory.makeBootEntry(
            fixture.image,
            endpoint: fixture.endpoint,
            libraryRoot: fixture.root,
            windowsSetupProfileID: attendedProfileID
        ))
        guard case .windows(_, let attendedFiles) = attendedEntry.payload else {
            Issue.record("Expected attended .windows payload")
            return
        }
        #expect(attendedFiles.contains { $0.destinationName == "unattend.xml" })
        #expect(attendedFiles.contains { $0.source.rawValue.hasSuffix("/session/\(attendedFilename)") })
    }

    @Test("Windows publication keeps reviewed overrides but legacy missing payloads cannot enable them", arguments: [true, false])
    func windowsPublicationFallbackKeepsOverridesOptIn(_ hasReviewedPayload: Bool) async throws {
        var fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let assessment = fixture.validator.assess(
            image: fixture.image, libraryRoot: fixture.root,
            endpoint: fixture.endpoint, requireRecordedIntegrity: false
        )
        #expect(assessment.isReady)
        fixture.image.sourceIntegrity = assessment.sourceIntegrity
        fixture.image.sourceIntegrityState = .verified
        fixture.image.extractedAssetIntegrity = assessment.assetIntegrity
        fixture.image.extractedAssetIntegrityState = .verified

        let reference = try RecipePackManifest.builtInWindowsUnattendedQualificationReference()
        let reviewed = UnattendedInstallPayload.windowsUnattend(WindowsUnattendConfiguration(
            imageName: fixture.image.classification.displayName,
            localAccountUsername: "ReviewedUser", localAccountPassword: "", autoLogon: false,
            compatibilityOverrides: WindowsCompatibilityOverrides(
                bypassTPMCheck: true, preventDeviceEncryption: true
            ),
            firstLogonCommands: ["cmd /c echo PXE_LAB_UNATTENDED_COMPLETE > C:\\reviewed-marker.txt"]
        ))
        let profile = BootProfile(
            name: "Windows default policy", imageID: fixture.image.id, isDefault: true,
            allowedFirmware: [.uefiX64], installMode: .automated,
            windowsSMBMode: .notRequired, automatedInstall: reference,
            unattendedPayload: hasReviewedPayload ? reviewed : nil
        )
        let wimboot = fixture.root.appendingPathComponent("wimboot")
        try Data("verified-wimboot".utf8).write(to: wimboot)
        let publisher = BootScriptPublisher(
            libraryRoot: fixture.root, faultInjector: { _, _ in },
            availableCapacity: { _ in 100 * 1_024 * 1_024 * 1_024 },
            recipeManifest: .builtIn, recipePackID: reference.recipePack.packID,
            recipePackVersion: reference.recipePack.version.description,
            recipePackManifestSHA256: reference.recipePackManifestSHA256,
            windowsWimbootURL: wimboot,
            windowsMediaQualifications: [fixture.qualification],
            publicationBlockReasonForFamily: { _ in nil }
        )
        let publication = try await publisher.publish(
            catalog: ImageCatalog(revision: 1, images: [fixture.image]), profiles: [profile],
            serverAddress: fixture.endpoint.address.rawValue, httpPort: fixture.endpoint.port
        )
        let sealed = try Data(contentsOf: publication.generationURL.appendingPathComponent(
            "Payloads/\(fixture.image.id.uuidString)/assets/session/unattend-\(profile.id.uuidString).xml"
        ))
        let xml = try #require(String(data: sealed, encoding: .utf8))
        if hasReviewedPayload {
            let expected = try #require(UnattendedPayloadSerializer.serialize(payload: reviewed, file: "unattend.xml"))
            #expect(sealed == expected, "Reviewed Setup flags and commands must reach the sealed publication unchanged")
        } else {
            for flag in ["BypassTPMCheck", "BypassSecureBootCheck", "BypassRAMCheck",
                         "BypassStorageCheck", "BypassCPUCheck", "PreventDeviceEncryption"] {
                #expect(!xml.contains(flag))
            }
            #expect(!xml.contains("PXE_LAB_UNATTENDED_COMPLETE"))
            #expect(!xml.contains("PXE_INSTALL_SUCCESS"))
            #expect(xml.contains("<Name>Admin</Name>"))
            #expect(!xml.contains("<AutoLogon>"))
        }
        #expect(!xml.contains("shutdown.exe /s /t 600"))
        #expect(profile.unattendedPayload == (hasReviewedPayload ? reviewed : nil))
    }

    @Test("Windows qualification capture shuts down only its exact automated guest")
    func windowsQualificationCaptureScopesGracefulShutdown() async throws {
        var fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let assessment = fixture.validator.assess(
            image: fixture.image,
            libraryRoot: fixture.root,
            endpoint: fixture.endpoint,
            requireRecordedIntegrity: false
        )
        #expect(assessment.isReady)
        fixture.image.sourceIntegrity = assessment.sourceIntegrity
        fixture.image.sourceIntegrityState = .verified
        fixture.image.extractedAssetIntegrity = assessment.assetIntegrity
        fixture.image.extractedAssetIntegrityState = .verified

        let reference = try PXECore.RecipePackManifest.builtInWindowsUnattendedQualificationReference()
        let wimboot = fixture.root.appendingPathComponent("wimboot")
        try Data("verified-wimboot".utf8).write(to: wimboot)
        let labPayload = UnattendedInstallPayload.windowsUnattend(WindowsUnattendConfiguration(
            imageName: fixture.image.classification.displayName,
            localAccountPassword: "", autoLogon: false,
            compatibilityOverrides: WindowsCompatibilityOverrides(
                bypassTPMCheck: true, bypassSecureBootCheck: true,
                bypassRAMCheck: true, bypassStorageCheck: true,
                bypassCPUCheck: true, preventDeviceEncryption: true
            ),
            firstLogonCommands: ["cmd /c echo PXE_LAB_UNATTENDED_COMPLETE > C:\\pxease-lab-installed.txt"]
        ))
        let profile = PXECore.BootProfile(
            name: "Exact Windows unattended capture",
            imageID: fixture.image.id,
            isDefault: true,
            allowedFirmware: [.uefiX64],
            installMode: .automated,
            windowsSMBMode: .notRequired,
            automatedInstall: reference,
            unattendedPayload: labPayload
        )
        let answerRelativePath =
            "Payloads/\(fixture.image.id.uuidString)/assets/session/unattend-\(profile.id.uuidString).xml"

        func publisher(
            captureImageID: UUID? = nil,
            captureProfileID: UUID? = nil
        ) -> BootScriptPublisher {
            BootScriptPublisher(
                libraryRoot: fixture.root,
                faultInjector: { _, _ in },
                recipeManifest: .builtIn,
                recipePackID: reference.recipePack.packID,
                recipePackVersion: reference.recipePack.version.description,
                recipePackManifestSHA256: reference.recipePackManifestSHA256,
                windowsWimbootURL: wimboot,
                windowsMediaQualifications: [fixture.qualification],
                publicationBlockReasonForFamily: { _ in nil },
                qualificationCaptureImageID: captureImageID,
                qualificationCaptureProfileID: captureProfileID,
                qualificationCaptureFirmware: captureImageID == nil ? nil : .uefiX64,
                qualificationCaptureSourceMode: captureImageID == nil ? nil : .notRequired
            )
        }

        let normalPublication = try await publisher().publish(
            catalog: ImageCatalog(revision: 1, images: [fixture.image]),
            profiles: [profile],
            serverAddress: fixture.endpoint.address.rawValue,
            httpPort: fixture.endpoint.port,
            minimumFreeSpaceReserve: 0
        )
        let normalAnswer = try String(
            contentsOf: normalPublication.generationURL.appendingPathComponent(answerRelativePath),
            encoding: .utf8
        )
        #expect(normalAnswer.contains("PXE_LAB_UNATTENDED_COMPLETE"))
        #expect(!normalAnswer.contains("shutdown.exe /s /t 600"))

        let capturePublication = try await publisher(
            captureImageID: fixture.image.id,
            captureProfileID: profile.id
        ).publish(
            catalog: ImageCatalog(revision: 1, images: [fixture.image]),
            profiles: [profile],
            serverAddress: fixture.endpoint.address.rawValue,
            httpPort: fixture.endpoint.port,
            minimumFreeSpaceReserve: 0
        )
        let captureAnswer = try String(
            contentsOf: capturePublication.generationURL.appendingPathComponent(answerRelativePath),
            encoding: .utf8
        )
        #expect(captureAnswer.contains("PXE_LAB_UNATTENDED_COMPLETE"))
        #expect(captureAnswer.contains("shutdown.exe /s /t 600"))
        #expect(captureAnswer.contains("PXEase unattended qualification complete"))
    }

    @Test("guest SMB admission fails closed before mounting or creating a share")
    func guestSMBAdmissionFailsClosed() async throws {
        let root = try windowsTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = root.appendingPathComponent("Library", isDirectory: true)
        let images = library.appendingPathComponent("Images", isDirectory: true)
        let mount = library.appendingPathComponent("WindowsSessions/Mounts/dmg.test/Volume", isDirectory: true)
        let state = root.appendingPathComponent("State", isDirectory: true)
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        try Data("setup".utf8).write(to: mount.appendingPathComponent("setup.exe"))

        let imageID = UUID()
        let isoData = Data("qualified-test-iso".utf8)
        let iso = images.appendingPathComponent("\(imageID.uuidString).iso")
        try isoData.write(to: iso)
        let metadata = testWindowsMetadata()
        let qualification = WindowsMediaQualification(
            isoSHA256: windowsDigest(isoData),
            isoByteCount: Int64(isoData.count),
            displayName: "Test Windows",
            metadata: metadata,
            requiredFiles: []
        )
        let image = ManagedBootImage(
            id: imageID,
            originalFilename: "test-windows.iso",
            storedFilename: "\(imageID.uuidString).iso",
            byteCount: Int64(isoData.count),
            sha256: qualification.isoSHA256,
            importedAt: Date(),
            classification: qualification.classification(),
            state: .ready
        )
        let sharingRunner = WindowsSharingRunner()
        let smb = try TemporarySMBShareManager(
            allowedRoot: library,
            ledgerURL: state.appendingPathComponent("smb-shares.json"),
            runner: sharingRunner
        )
        let mounter = WindowsFakeMounter(mountPoint: mount)
        let manager = try WindowsInstallSessionManager(
            libraryRoot: library,
            stateRoot: state,
            smb: smb,
            mounter: mounter,
            timeToLive: 60,
            qualifications: [qualification]
        )
        await #expect(throws: WindowsSMBSessionAdmissionFailure.providerUnavailable) {
            try await manager.prepare(
                images: [image],
                serverAddress: "192.168.50.2",
                clientBinding: "windows-client-01"
            )
        }
        #expect(await manager.activeContexts().isEmpty)
        #expect(await smb.activeShares().isEmpty)
        #expect(await mounter.unmountedDevices.count == 1)
        // Admission failed before activation, so the inactive reservation is
        // removed from PXEase's ledger without invoking external `sharing -r`.
        #expect(await sharingRunner.addedNames.isEmpty)
        #expect(await sharingRunner.removedNames.isEmpty)
    }

    @Test("session preparation rejects an incomplete qualified mount before creating its share")
    func incompleteQualifiedMountNeverBecomesShare() async throws {
        let root = try windowsTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = root.appendingPathComponent("Library", isDirectory: true)
        let images = library.appendingPathComponent("Images", isDirectory: true)
        let mount = library.appendingPathComponent("WindowsSessions/Mounts/incomplete/Volume", isDirectory: true)
        let state = root.appendingPathComponent("State", isDirectory: true)
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)

        let imageID = UUID()
        let isoData = Data("qualified-test-iso".utf8)
        try isoData.write(to: images.appendingPathComponent("\(imageID.uuidString).iso"))
        let qualification = WindowsMediaQualification(
            isoSHA256: windowsDigest(isoData),
            isoByteCount: Int64(isoData.count),
            displayName: "Test Windows",
            metadata: testWindowsMetadata(),
            requiredFiles: [.init(relativePath: "sources/install.wim", byteCount: 4)]
        )
        let image = ManagedBootImage(
            id: imageID,
            originalFilename: "test-windows.iso",
            storedFilename: "\(imageID.uuidString).iso",
            byteCount: Int64(isoData.count),
            sha256: qualification.isoSHA256,
            importedAt: Date(),
            classification: qualification.classification(),
            state: .ready
        )
        let smb = try TemporarySMBShareManager(
            allowedRoot: library,
            ledgerURL: state.appendingPathComponent("smb-shares.json"),
            runner: WindowsSharingRunner()
        )
        let mounter = WindowsFakeMounter(mountPoint: mount)
        let manager = try WindowsInstallSessionManager(
            libraryRoot: library,
            stateRoot: state,
            smb: smb,
            mounter: mounter,
            timeToLive: 60,
            qualifications: [qualification]
        )

        await #expect(throws: ServiceError.self) {
            try await manager.prepare(
                images: [image],
                serverAddress: "192.168.50.2",
                clientBinding: "windows-client-01"
            )
        }
        #expect(await mounter.unmountedDevices.count == 1)
        #expect(await smb.activeShares().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: state.appendingPathComponent(
            "windows-mounts/\(imageID.uuidString).json"
        ).path))
    }

    @Test("credentialed session admission binds publication and revokes before cleanup")
    func credentialedAdmissionOwnsSessionLifecycle() async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let library = fixture.root.appendingPathComponent("Library", isDirectory: true)
        let images = library.appendingPathComponent("Images", isDirectory: true)
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        let source = images.appendingPathComponent("\(fixture.image.id.uuidString).iso")
        try Data("qualified-test-iso".utf8).write(to: source)
        var image = fixture.image
        image.storedFilename = source.lastPathComponent
        image.byteCount = 18
        image.sha256 = windowsDigest(Data("qualified-test-iso".utf8))
        image.classification = fixture.qualification.classification()
        let qualification = WindowsMediaQualification(
            isoSHA256: image.sha256 ?? "",
            isoByteCount: image.byteCount,
            displayName: "Test Windows",
            metadata: testWindowsMetadata(),
            requiredFiles: []
        )
        let mount = library.appendingPathComponent("WindowsSessions/Mounts/qualified/Volume", isDirectory: true)
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        try Data("setup".utf8).write(to: mount.appendingPathComponent("setup.exe"))
        let state = fixture.root.appendingPathComponent("State", isDirectory: true)
        let runner = WindowsSharingRunner()
        let smb = try TemporarySMBShareManager(
            allowedRoot: library,
            ledgerURL: state.appendingPathComponent("smb-shares.json"),
            runner: runner
        )
        let mounter = WindowsFakeMounter(mountPoint: mount)
        let provider = WindowsAdmissionProvider()
        let manager = try WindowsInstallSessionManager(
            libraryRoot: library,
            stateRoot: state,
            smb: smb,
            mounter: mounter,
            admissionProvider: provider,
            timeToLive: 60,
            qualifications: [qualification],
            mediaBindingBuilder: WindowsFakeMediaBindingBuilder(
                root: state.appendingPathComponent("TestMediaBindings", isDirectory: true)
            )
        )

        let contexts = try await manager.prepare(
            images: [image],
            serverAddress: "192.168.50.2",
            clientBinding: "windows-client-01"
        )
        let context = try #require(contexts[image.id])
        let contextMediaBinding = try #require(context.mediaBinding)
        #expect(context.admission.shareName == context.shareName)
        #expect(context.admission.sessionID != PXECoreContractIdentifiers.zeroUUID)
        #expect(!context.installScript.contains(Data("password".utf8)))
        let installScript = try #require(String(data: context.installScript, encoding: .utf8))
        #expect(installScript.contains(#"set "PXE_SOURCE_ROOT=\\192.168.50.2\PXEStudio-"#))
        #expect(installScript.contains(#"set "PXE_INSTALL_IMAGE=%PXE_SOURCE_ROOT%\sources\install.wim""#))
        #expect(installScript.contains(#"if not exist "%PXE_SOURCE_ROOT%\setup.exe" goto media_missing"#))
        #expect(installScript.contains(#"if not exist "%PXE_SOURCE_ROOT%\boot\bcd" goto media_missing"#))
        #expect(installScript.contains(#"if exist Z:\sources\install.wim goto drive_mapping_retained"#))
        #expect(!installScript.contains(#"if not exist Z:\boot\bcd goto media_missing"#))
        #expect(installScript.contains(#"X:\PXEaseSetupLogs\PXEaseSMBSourceDiagnostic.txt"#))
        #expect(installScript.contains("protected SMB source verification"))
        #expect(!installScript.contains("controlled protected-SMB source diagnostic"))
        #expect(installScript.contains(#"cd /d X:\"#))
        #expect(installScript.contains("deviceless authenticated UNC source"))
        #expect(installScript.contains(#"if not exist X:\setup.exe goto setup_engine_missing"#))
        #expect(installScript.contains(#"X:\setup.exe /installfrom %PXE_INSTALL_IMAGE%"#))
        #expect(installScript.contains("--media pxease-media.iso"))
        #expect(!installScript.contains("--media pxease-media.iso.wim"))
        #expect(installScript.contains("--media-bytes \(contextMediaBinding.byteCount)"))
        #expect(installScript.contains("--media-sha256 \(contextMediaBinding.sha256)"))
        #expect(installScript.contains("--marker-bytes \(SystemWindowsSetupMediaBindingBuilder.markerData.count)"))
        #expect(installScript.contains("--marker-sha256 \(SystemWindowsSetupMediaBindingBuilder.markerSHA256)"))
        #expect(!installScript.contains(#"X:\sources\setup.exe"#))
        #expect(!installScript.contains(#"Z:\setup.exe"#))
        #expect(!installScript.contains("SymlinkEvaluation"))
        #expect(!installScript.contains("mklink"))
        #expect(installScript.contains(#"/copylogs %PXE_COPY_LOGS%"#))
        #expect(installScript.contains(#"set "PXE_SETUP_EXIT_CODE=%errorlevel%""#))
        #expect(installScript.contains(#"Windows Setup exited with error %PXE_SETUP_EXIT_CODE%."#))
        #expect(installScript.contains(#"> \\.\COM1 echo IPXease Windows Setup exit code:"#))
        #expect(installScript.contains(#"call :pxease_retain_setup_diagnostics"#))
        #expect(installScript.contains(#"set "PXE_DIAGNOSTIC_DESTINATION=%~1\PXEaseSetupLogs""#))
        #expect(installScript.contains(#"%PXE_DIAGNOSTIC_DESTINATION%\PXEaseSetupExitCode.txt"#))
        #expect(installScript.contains(#"WindowsBT-setupact.log"#))
        #expect(installScript.contains(#"\$WINDOWS.~BT\Sources\Panther\setuperr.log"#))
        #expect(!installScript.contains(#"exit /b %errorlevel%"#))
        let setupLaunch = try #require(installScript.range(of: #"start "" /wait X:\setup.exe"#)?.lowerBound)
        let exitCapture = try #require(installScript.range(of: #"set "PXE_SETUP_EXIT_CODE=%errorlevel%""#)?.lowerBound)
        let failurePause = try #require(
            installScript.range(of: "  pause", range: exitCapture..<installScript.endIndex)?.lowerBound
        )
        #expect(setupLaunch < exitCapture)
        #expect(exitCapture < failurePause)
        #expect(await provider.admitted.count == 1)
        #expect(await smb.activeShares().count == 1)

        try await manager.stopAll()
        #expect(await provider.revoked.count == 1)
        #expect(await smb.activeShares().isEmpty)
        #expect(await mounter.unmountedDevices.count == 1)
    }

    @Test("full-preparation providers are not activated a second time by the manager")
    func fullPreparationProviderOwnsExternalShareLifecycle() async throws {
        let fixture = try WindowsPublicationFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let prepared = try await makeFullPreparationWindowsManager(fixture: fixture)

        let contexts = try await prepared.manager.prepare(
            images: [prepared.image],
            serverAddress: "192.168.50.2",
            clientBinding: "525400600735"
        )
        let context = try #require(contexts[prepared.image.id])
        #expect(context.admission.clientBinding == "525400600735")
        #expect(context.credentialHandoff.brokerPort == 9091)
        #expect(await prepared.provider.prepared.count == 1)

        // The helper-backed provider has already activated its own share.
        // The manager's reservation remains inactive, so a second
        // `sharing -a` call would be both unnecessary and dangerous. Service
        // health projects the helper-owned session separately.
        #expect(await prepared.smb.activeShares().isEmpty)
        #expect(await prepared.runner.addedNames.isEmpty)

        try await prepared.manager.stopAll()
        #expect(await prepared.provider.revoked.count == 1)
        #expect(await prepared.smb.activeShares().isEmpty)
        #expect(await prepared.mounter.unmountedDevices.count == 1)
    }
}

private struct WindowsPublicationFixture {
    let root: URL
    let endpoint: HTTPServerEndpoint
    let qualification: WindowsMediaQualification
    var image: ManagedBootImage
    let validator: BootReadinessValidator

    init() throws {
        root = try windowsTemporaryDirectory()
        endpoint = try HTTPServerEndpoint(address: IPv4Address("192.0.2.44"), port: 8080)
        let imageID = UUID()
        let isoData = Data("small-qualified-windows-iso".utf8)
        let assets: [(String, Data)] = [
            ("boot/bcd", Data("bcd".utf8)),
            ("boot/boot.sdi", Data("sdi".utf8)),
            ("sources/boot.wim", Data("wim".utf8)),
        ]
        let iso = root.appendingPathComponent("Images/\(imageID.uuidString).iso")
        try FileManager.default.createDirectory(at: iso.deletingLastPathComponent(), withIntermediateDirectories: true)
        try isoData.write(to: iso)
        for (path, data) in assets {
            let url = root.appendingPathComponent("Assets/\(imageID.uuidString)/\(path)")
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }
        let qualification = WindowsMediaQualification(
            isoSHA256: windowsDigest(isoData),
            isoByteCount: Int64(isoData.count),
            displayName: "Test Windows 11 LTSC",
            metadata: testWindowsMetadata(),
            requiredFiles: []
        )
        self.qualification = qualification
        image = ManagedBootImage(
            id: imageID,
            originalFilename: "test-windows.iso",
            storedFilename: "\(imageID.uuidString).iso",
            byteCount: Int64(isoData.count),
            sha256: qualification.isoSHA256,
            importedAt: Date(timeIntervalSince1970: 1_700_000_000),
            classification: qualification.classification(),
            state: .ready
        )
        validator = BootReadinessValidator(windowsMediaQualifications: [qualification])
    }
}

private actor WindowsFakeMounter: DiskImageMounting {
    let mountPoint: URL
    private(set) var unmountedDevices: [String] = []

    init(mountPoint: URL) {
        self.mountPoint = mountPoint
    }

    func mountReadOnly(imageURL _: URL) async throws -> MountedDiskImage {
        MountedDiskImage(deviceIdentifier: "/dev/disk99", mountPoint: mountPoint)
    }

    private var nextUnmount: (@Sendable () async throws -> Void)?

    func onNextUnmount(_ action: @escaping @Sendable () async throws -> Void) {
        nextUnmount = action
    }

    func unmount(_ image: MountedDiskImage) async throws {
        let action = nextUnmount
        nextUnmount = nil
        try await action?()
        unmountedDevices.append(image.deviceIdentifier)
    }
}

private actor WindowsSharingRunner: CommandRunning {
    private var records: [String: (path: String, name: String)] = [:]
    private(set) var addedNames: [String] = []
    private(set) var removedNames: [String] = []
    private var removalFailuresRemaining: Int
    private var beforeRemoval: (@Sendable () async -> Void)?

    func onNextRemoval(_ body: @escaping @Sendable () async -> Void) {
        beforeRemoval = body
    }

    init(removalFailuresRemaining: Int = 0) {
        self.removalFailuresRemaining = removalFailuresRemaining
    }

    func run(executable _: URL, arguments: [String], timeout _: Duration) async throws -> CommandResult {
        if arguments.first == "-a",
           let path = value(after: "-a", in: arguments),
            let name = value(after: "-n", in: arguments) {
            records[name] = (path, name)
            addedNames.append(name)
            return CommandResult(status: 0, standardOutput: Data(), standardError: Data())
        }
        if arguments.first == "-r", let name = arguments.dropFirst().first {
            let callback = beforeRemoval
            beforeRemoval = nil
            await callback?()
            if removalFailuresRemaining > 0 {
                removalFailuresRemaining -= 1
                return CommandResult(
                    status: 1,
                    standardOutput: Data(),
                    standardError: Data("injected removal failure".utf8)
                )
            }
            records.removeValue(forKey: name)
            removedNames.append(name)
            return CommandResult(status: 0, standardOutput: Data(), standardError: Data())
        }
        if arguments == ["-l", "-f", "json"] {
            var object: [String: Any] = [:]
            for (name, record) in records {
                object[name] = [
                    "path": record.path,
                    "smb_name": record.name,
                    "smb_guest_access": 0,
                    "smb_read_only": 1,
                    "smb_sealed": 1,
                    "smb_shared": 1,
                ]
            }
            return CommandResult(
                status: 0,
                standardOutput: try JSONSerialization.data(withJSONObject: object),
                standardError: Data()
            )
        }
        return CommandResult(status: 1, standardOutput: Data(), standardError: Data("unexpected command".utf8))
    }

    private func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }
}

// Model a reply that has already committed when cancellation arrives.
// Wait for the actual signal rather than relying on a particular scheduling order.
private func waitForWindowsProviderCancellation() async throws {
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    while !Task.isCancelled && ContinuousClock.now < deadline {
        try? await Task.sleep(for: .milliseconds(2))
    }
    try #require(Task.isCancelled)
}

#if DEBUG
private actor WindowsRecoveryTestProvider: WindowsSMBSessionAdmissionProviding {
    private(set) var reconciled: [WindowsSMBSessionAdmission] = []
    private var expected: WindowsSMBSessionAdmission?
    private var held = false

    func accept(_ admission: WindowsSMBSessionAdmission, hold: Bool = false) {
        expected = admission
        held = hold
    }

    func admit(_ request: WindowsSMBSessionAdmissionRequest) async throws -> WindowsSMBSessionAdmission {
        Issue.record("Recovery must never create a session.")
        throw WindowsSMBSessionAdmissionFailure.requirementsRejected
    }

    func revoke(_ admission: WindowsSMBSessionAdmission) async throws {
        Issue.record("Recovery must not assume ownership of an earlier connection.")
        throw WindowsSMBSessionAdmissionFailure.requirementsRejected
    }

    func reconcileAndRevoke(_ admission: WindowsSMBSessionAdmission) async throws {
        reconciled.append(admission)
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while held, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        guard !held, admission == expected else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
    }
}

private struct WindowsRuntimeTestAccount: LocalAccountIdentityResolving {
    private let accountID = UUID()
    func accountIdentifier(for userIdentifier: UInt32) throws -> UUID {
        guard userIdentifier == 501 else { throw ServiceError.managementOwnerMismatch }
        return accountID
    }
}
#endif

private actor WindowsAdmissionProvider:
    WindowsSMBSessionAdmissionProviding,
    WindowsSMBSessionCredentialHandoffProviding {
    enum Mode: Sendable {
        case normal
        case wrongClient
        case hang
        case returnAfterCancellation
        case foreign
        case foreignAfterCancellation
        case cleanupWithProof
        case waitForRelease
    }
    private(set) var admitted: [WindowsSMBSessionAdmission] = []
    private(set) var revoked: [WindowsSMBSessionAdmission] = []
    private var revokeFailuresRemaining: Int
    private let mode: Mode
    private var suspendRevocation: Bool
    private var admissionStarted = false
    private var releaseAdmissionFlag = false
    private var revocationStarted = false
    private var releaseRevocationFlag = false
    private var serverAddresses: [UUID: IPv4Address] = [:]

    init(
        mode: Mode = .normal,
        revokeFailuresRemaining: Int = 0,
        suspendRevocation: Bool = false
    ) {
        self.mode = mode
        self.revokeFailuresRemaining = revokeFailuresRemaining
        self.suspendRevocation = suspendRevocation
    }

    func revoke(_ admission: WindowsSMBSessionAdmission) async throws {
        revocationStarted = true
        while suspendRevocation, !releaseRevocationFlag {
            try await Task.sleep(for: .milliseconds(5))
            try Task.checkCancellation()
        }
        if revokeFailuresRemaining > 0 {
            revokeFailuresRemaining -= 1
            throw ServiceError.commandFailed(executable: "test", status: 1, message: "injected")
        }
        revoked.append(admission)
    }

    func reconcileAndRevoke(_ admission: WindowsSMBSessionAdmission) async throws {
        try await revoke(admission)
    }

    func waitUntilAdmissionStarted() async {
        for _ in 0..<200 {
            if admissionStarted { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    func releaseAdmission() {
        releaseAdmissionFlag = true
    }

    func pauseNextRevocation() {
        revocationStarted = false
        releaseRevocationFlag = false
        suspendRevocation = true
    }

    func waitUntilRevocationStarted() async -> Bool {
        for _ in 0..<200 {
            if revocationStarted { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return revocationStarted
    }

    func releaseRevocation() {
        releaseRevocationFlag = true
    }

    func admit(_ request: WindowsSMBSessionAdmissionRequest) async throws -> WindowsSMBSessionAdmission {
        admissionStarted = true
        if mode == .returnAfterCancellation || mode == .foreignAfterCancellation {
            try await waitForWindowsProviderCancellation()
        }
        if mode == .hang {
            try await Task.sleep(for: .seconds(60))
            try Task.checkCancellation()
        }
        while mode == .waitForRelease, !releaseAdmissionFlag {
            try await Task.sleep(for: .milliseconds(10))
            try Task.checkCancellation()
        }
        let foreign = mode == .foreign || mode == .foreignAfterCancellation
        let admission = try WindowsSMBSessionAdmission(
            sessionID: foreign ? UUID() : request.sessionID,
            shareName: request.shareName,
            principal: "session-user",
            clientBinding: mode == .wrongClient ? "other-client" : request.clientBinding,
            credentialReference: UUID(),
            expiresAt: request.expiresAt
        )
        serverAddresses[request.sessionID] = request.serverAddress
        admitted.append(admission)
        if mode == .cleanupWithProof {
            throw WindowsSMBPendingSessionCleanup(admission: admission)
        }
        return admission
    }

    func createCredentialHandoff(
        for admission: WindowsSMBSessionAdmission
    ) async throws -> WindowsSMBCredentialHandoff {
        guard let address = serverAddresses[admission.sessionID] else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        return try windowsCredentialHandoff(
            sessionID: admission.sessionID,
            address: address
        )
    }

}

private actor WindowsFullPreparationProvider: WindowsSMBSessionPreparationProviding {
    private let cleanupFailureOnCancellation: Bool

    init(cleanupFailureOnCancellation: Bool = false) {
        self.cleanupFailureOnCancellation = cleanupFailureOnCancellation
    }

    private(set) var prepared: [WindowsSMBSessionAdmission] = []
    private(set) var revoked: [WindowsSMBSessionAdmission] = []

    func admit(_ request: WindowsSMBSessionAdmissionRequest) async throws -> WindowsSMBSessionAdmission {
        _ = request
        throw WindowsSMBSessionAdmissionFailure.providerUnavailable
    }

    func prepare(
        _ request: WindowsSMBSessionAdmissionRequest,
        sourceDirectory _: URL
    ) async throws -> WindowsSMBSessionProviderPreparation {
        if cleanupFailureOnCancellation {
            try await waitForWindowsProviderCancellation()
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        let admission = try WindowsSMBSessionAdmission(
            sessionID: request.sessionID,
            shareName: request.shareName,
            principal: "session-user",
            clientBinding: request.clientBinding,
            credentialReference: UUID(),
            expiresAt: request.expiresAt
        )
        let bootstrap = Data(repeating: 0x42, count: 64 * 1_024)
        let handoff = try WindowsSMBCredentialHandoff(
            sessionID: request.sessionID,
            brokerAddress: request.serverAddress,
            brokerPort: 9_091,
            oneTimeToken: String(repeating: "a", count: 64),
            tokenFingerprint: String(repeating: "b", count: 16),
            bootstrapExecutable: bootstrap,
            bootstrapSHA256: windowsDigest(bootstrap)
        )
        let result = try WindowsSMBSessionProviderPreparation(
            admission: admission,
            credentialHandoff: handoff
        )
        prepared.append(admission)
        return result
    }

    func revoke(_ admission: WindowsSMBSessionAdmission) async throws {
        revoked.append(admission)
    }

    func reconcileAndRevoke(_ admission: WindowsSMBSessionAdmission) async throws {
        revoked.append(admission)
    }
}

private struct PreparedWindowsManager {
    let manager: WindowsInstallSessionManager
    let provider: WindowsAdmissionProvider
    let smb: TemporarySMBShareManager
    let mounter: WindowsFakeMounter
    let image: ManagedBootImage
}

private struct FullPreparedWindowsManager {
    let manager: WindowsInstallSessionManager
    let provider: WindowsFullPreparationProvider
    let smb: TemporarySMBShareManager
    let runner: WindowsSharingRunner
    let mounter: WindowsFakeMounter
    let image: ManagedBootImage
}

private func makeWindowsManager(
    fixture: WindowsPublicationFixture,
    provider: WindowsAdmissionProvider = WindowsAdmissionProvider(),
    admissionTimeout: Duration = .seconds(15),
    now: @escaping @Sendable () -> Date = Date.init
) async throws -> PreparedWindowsManager {
    let library = fixture.root.appendingPathComponent("Library", isDirectory: true)
    let images = library.appendingPathComponent("Images", isDirectory: true)
    try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
    let sourceData = Data("qualified-test-iso".utf8)
    let source = images.appendingPathComponent("\(fixture.image.id.uuidString).iso")
    try sourceData.write(to: source)
    var image = fixture.image
    image.storedFilename = source.lastPathComponent
    image.byteCount = Int64(sourceData.count)
    image.sha256 = windowsDigest(sourceData)
    image.classification = fixture.qualification.classification()
    let qualification = WindowsMediaQualification(
        isoSHA256: image.sha256 ?? "",
        isoByteCount: image.byteCount,
        displayName: "Test Windows",
        metadata: testWindowsMetadata(),
        requiredFiles: []
    )
    let mount = library.appendingPathComponent("WindowsSessions/Mounts/qualified/Volume", isDirectory: true)
    try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
    try Data("setup".utf8).write(to: mount.appendingPathComponent("setup.exe"))
    let state = fixture.root.appendingPathComponent("State", isDirectory: true)
    let smb = try TemporarySMBShareManager(
        allowedRoot: library,
        ledgerURL: state.appendingPathComponent("smb-shares.json"),
        runner: WindowsSharingRunner()
    )
    let mounter = WindowsFakeMounter(mountPoint: mount)
    let manager = try WindowsInstallSessionManager(
        libraryRoot: library,
        stateRoot: state,
        smb: smb,
        mounter: mounter,
        admissionProvider: provider,
        timeToLive: 60,
        admissionTimeout: admissionTimeout,
        now: now,
        qualifications: [qualification],
        mediaBindingBuilder: WindowsFakeMediaBindingBuilder(
            root: state.appendingPathComponent("TestMediaBindings", isDirectory: true)
        )
    )
    return PreparedWindowsManager(manager: manager, provider: provider, smb: smb, mounter: mounter, image: image)
}

private final class LockedWindowsSessionClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ current: Date) {
        self.current = current
    }

    func now() -> Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func advance(by interval: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        current.addTimeInterval(interval)
    }
}

private func makeAdditionalWindowsImage(
    basedOn image: ManagedBootImage,
    fixtureRoot: URL
) throws -> ManagedBootImage {
    let imageID = UUID()
    let sourceData = Data("qualified-test-iso".utf8)
    let storedFilename = "\(imageID.uuidString).iso"
    let source = fixtureRoot
        .appendingPathComponent("Library/Images", isDirectory: true)
        .appendingPathComponent(storedFilename)
    try sourceData.write(to: source)
    return ManagedBootImage(
        id: imageID,
        originalFilename: "additional-test-windows.iso",
        storedFilename: storedFilename,
        byteCount: Int64(sourceData.count),
        sha256: windowsDigest(sourceData),
        importedAt: image.importedAt,
        classification: image.classification,
        state: image.state,
        statusMessage: image.statusMessage,
        sourceIntegrityState: image.sourceIntegrityState,
        sourceIntegrity: image.sourceIntegrity,
        extractedAssetIntegrityState: image.extractedAssetIntegrityState,
        extractedAssetIntegrity: image.extractedAssetIntegrity
    )
}

private func makeFullPreparationWindowsManager(
    fixture: WindowsPublicationFixture,
    provider: WindowsFullPreparationProvider = WindowsFullPreparationProvider(),
    sourcePreparationTimeout: Duration = .seconds(2)
) async throws -> FullPreparedWindowsManager {
    let library = fixture.root.appendingPathComponent("Library", isDirectory: true)
    let images = library.appendingPathComponent("Images", isDirectory: true)
    try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
    let sourceData = Data("qualified-test-iso".utf8)
    let source = images.appendingPathComponent("\(fixture.image.id.uuidString).iso")
    try sourceData.write(to: source)
    var image = fixture.image
    image.storedFilename = source.lastPathComponent
    image.byteCount = Int64(sourceData.count)
    image.sha256 = windowsDigest(sourceData)
    image.classification = fixture.qualification.classification()
    let qualification = WindowsMediaQualification(
        isoSHA256: image.sha256 ?? "",
        isoByteCount: image.byteCount,
        displayName: "Test Windows",
        metadata: testWindowsMetadata(),
        requiredFiles: []
    )
    let mount = library.appendingPathComponent("WindowsSessions/Mounts/qualified/Volume", isDirectory: true)
    try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
    try Data("setup".utf8).write(to: mount.appendingPathComponent("setup.exe"))
    let state = fixture.root.appendingPathComponent("State", isDirectory: true)
    let runner = WindowsSharingRunner()
    let smb = try TemporarySMBShareManager(
        allowedRoot: library,
        ledgerURL: state.appendingPathComponent("smb-shares.json"),
        runner: runner
    )
    let mounter = WindowsFakeMounter(mountPoint: mount)
    let manager = try WindowsInstallSessionManager(
        libraryRoot: library,
        stateRoot: state,
        smb: smb,
        mounter: mounter,
        admissionProvider: provider,
        timeToLive: 60,
        sourcePreparationTimeout: sourcePreparationTimeout,
        qualifications: [qualification],
        mediaBindingBuilder: WindowsFakeMediaBindingBuilder(
            root: state.appendingPathComponent("TestMediaBindings", isDirectory: true)
        )
    )
    return FullPreparedWindowsManager(
        manager: manager,
        provider: provider,
        smb: smb,
        runner: runner,
        mounter: mounter,
        image: image
    )
}

private func testWindowsMetadata() -> WindowsMediaMetadata {
    WindowsMediaMetadata(
        qualificationID: "test-windows-26100.1742",
        build: 26_100,
        servicingBuild: 1_742,
        language: "en-US",
        bootIndex: 2,
        editions: ["Test Windows 11 LTSC"]
    )
}

private func windowsDigest(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

private struct WindowsFakeMediaBindingBuilder: WindowsSetupMediaBindingBuilding {
    let root: URL

    func build(
        sourceRoot _: URL,
        qualification _: WindowsMediaQualification,
        identity: UUID
    ) async throws -> WindowsSetupMediaBindingArtifact {
        try windowsMediaBindingArtifact(at: root, identity: identity)
    }

    func remove(_ artifact: WindowsSetupMediaBindingArtifact) throws {
        let artifactRoot = artifact.containerURL.deletingLastPathComponent()
        guard artifactRoot.deletingLastPathComponent().standardizedFileURL == root.standardizedFileURL else {
            throw ServiceError.unsafePath("The synthetic Windows media-binding cleanup escaped its test root.")
        }
        if FileManager.default.fileExists(atPath: artifactRoot.path) {
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: artifactRoot.path)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o600],
                ofItemAtPath: artifact.containerURL.path
            )
            try FileManager.default.removeItem(at: artifactRoot)
        }
    }

    func cleanOrphans() throws {
        guard FileManager.default.fileExists(atPath: root.path) else { return }
        for entry in try FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: nil
        ) {
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: entry.path)
            let container = entry.appendingPathComponent("pxease-media.iso")
            if FileManager.default.fileExists(atPath: container.path) {
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: container.path)
            }
            try FileManager.default.removeItem(at: entry)
        }
    }
}

private func windowsMediaBindingArtifact(
    at root: URL,
    identity: UUID
) throws -> WindowsSetupMediaBindingArtifact {
    try FileManager.default.createDirectory(
        at: root,
        withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700]
    )
    let artifactRoot = root.appendingPathComponent(identity.uuidString, isDirectory: true)
    try FileManager.default.createDirectory(
        at: artifactRoot,
        withIntermediateDirectories: false,
        attributes: [.posixPermissions: 0o700]
    )
    let container = artifactRoot.appendingPathComponent("pxease-media.iso")
    let data = Data(repeating: 0xA5, count: 34 * 1_024)
    try data.write(to: container, options: .withoutOverwriting)
    guard chmod(container.path, 0o400) == 0,
          chmod(artifactRoot.path, 0o500) == 0 else {
        throw ServiceError.invalidConfiguration("The synthetic Windows media binding could not be sealed.")
    }
    return WindowsSetupMediaBindingArtifact(
        containerURL: container,
        byteCount: Int64(data.count),
        sha256: windowsDigest(data),
        markerByteCount: Int64(SystemWindowsSetupMediaBindingBuilder.markerData.count),
        markerSHA256: SystemWindowsSetupMediaBindingBuilder.markerSHA256
    )
}

private func windowsAdmission(
    sessionID: UUID,
    shareName: String,
    expiresAt: Date
) throws -> WindowsSMBSessionAdmission {
    try WindowsSMBSessionAdmission(
        sessionID: sessionID,
        shareName: shareName,
        principal: "pxe-session",
        clientBinding: "test-client",
        credentialReference: UUID(),
        expiresAt: expiresAt
    )
}

private func windowsCredentialHandoff(
    sessionID: UUID,
    address: IPv4Address
) throws -> WindowsSMBCredentialHandoff {
    let bootstrap = Data(repeating: 0x5A, count: 64 * 1_024)
    return try WindowsSMBCredentialHandoff(
        sessionID: sessionID,
        brokerAddress: address,
        brokerPort: 9_091,
        oneTimeToken: String(repeating: "a", count: 64),
        tokenFingerprint: String(repeating: "b", count: 16),
        bootstrapExecutable: bootstrap,
        bootstrapSHA256: windowsDigest(bootstrap)
    )
}

private func windowsTemporaryDirectory() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(
        "PXEStudio-WindowsTests-\(UUID().uuidString)",
        isDirectory: true
    )
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}
