import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Privileged Windows SMB crash recovery", .serialized)
struct PrivilegedWindowsSMBRecoveryTests {
    @Test("unreconciled startup state rejects admission before touching runtime")
    func unreconciledStateRejectsAdmission() async throws {
        let fixture = try SMBRecoveryFixture(name: "unreconciled")
        defer { fixture.cleanUp() }
        let recorder = SMBRecoveryEventRecorder()
        let coordinator = makeCoordinator(fixture: fixture, recorder: recorder)
        let sessionID = UUID()
        let request = try WindowsSMBSessionAdmissionRequest(
            sessionID: sessionID,
            shareName: fixture.makeShare(
                sessionID: sessionID,
                directory: fixture.containerURL
            ).name,
            serverAddress: try IPv4Address("192.168.68.107"),
            clientBinding: "525400600754",
            expiresAt: Date().addingTimeInterval(600),
            requirements: .required
        )
        let payload = DaemonWindowsSMBSessionPreparePayload(
            request: request,
            sourceDirectory: fixture.containerURL
        )
        let client = DaemonXPCClientIdentity(
            processIdentifier: 42,
            effectiveUserIdentifier: fixture.ownerUserID,
            connectionGeneration: UUID()
        )

        await #expect(throws: WindowsSMBSessionAdmissionFailure.providerUnavailable) {
            try await coordinator.beginPreparation(
                payload,
                client: client,
                ownerDataRoot: fixture.containerURL
            )
        }

        #expect(await coordinator.reconciliationState() == .unreconciled)
        #expect(await recorder.values.isEmpty)
        #expect(try fixture.layout.scan().sessions.isEmpty)
    }

    @Test(
        "startup reconciliation covers every durable crash phase in reverse order",
        arguments: SMBRecoveryCrashPhase.allCases
    )
    func reconcilesEveryCrashPhase(_ phase: SMBRecoveryCrashPhase) async throws {
        let fixture = try SMBRecoveryFixture(name: "phase-\(phase.rawValue)")
        defer { fixture.cleanUp() }
        let sessionID = UUID()
        _ = try fixture.prepareCrash(sessionID: sessionID, through: phase)
        let recorder = SMBRecoveryEventRecorder()
        let coordinator = makeCoordinator(fixture: fixture, recorder: recorder)

        #expect(await coordinator.reconciliationState() == .unreconciled)
        try await coordinator.reconcileOrphanedSessions()

        #expect(await coordinator.reconciliationState() == .ready)
        #expect(await recorder.values == phase.expectedEvents)
        let remaining = try fixture.layout.scan()
        #expect(remaining.sessions.isEmpty)
        #expect(remaining.ownerDirectories.isEmpty)
        #expect(try fixture.layout.stateDirectory.entries(maximumCount: 1).isEmpty)
        #expect(try fixture.layout.verificationDirectory.entries(maximumCount: 1).isEmpty)
    }

    @Test("a failed cleanup retains records, blocks absent revoke, and retries idempotently")
    func cleanupFailureRetainsRecordsAndRetries() async throws {
        let fixture = try SMBRecoveryFixture(name: "retry")
        defer { fixture.cleanUp() }
        let sessionID = UUID()
        let prepared = try fixture.prepareCrash(sessionID: sessionID, through: .verification)
        let recorder = SMBRecoveryEventRecorder()
        let gate = SMBRecoveryOneShotFailure()
        let service = SMBRecoveryServiceController(recorder: recorder)
        let coordinator = PrivilegedWindowsSMBSessionCoordinator(
            thirdPartyRoot: fixture.containerURL,
            verificationMounterExecutable: fixture.containerURL.appendingPathComponent("unused"),
            smbServiceController: service,
            requiredEffectiveUserID: geteuid(),
            recoveryLayoutProvider: { fixture.layout },
            verificationMountReconciler: { _, _ in
                await recorder.append(.mount)
            },
            shareReconciler: { _, _, _ in
                await recorder.append(.share)
                if await gate.consumeFailure() {
                    await recorder.append(.injectedFailure)
                    throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
                }
            },
            credentialReconciler: { _, _ in
                await recorder.append(.credential)
            }
        )

        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await coordinator.reconcileOrphanedSessions()
        }
        #expect(await coordinator.reconciliationState() == .blocked)
        #expect(await recorder.values == [
            .mount, .share, .injectedFailure, .service, .credential,
        ])
        #expect(FileManager.default.fileExists(atPath: prepared.paths.sessionRoot.path))
        #expect(FileManager.default.fileExists(atPath: prepared.paths.ledgerURL.path))
        #expect(FileManager.default.fileExists(
            atPath: prepared.paths.stateDirectory.url
                .appendingPathComponent(prepared.paths.serviceRecoveryLedgerName).path
        ))
        #expect(!FileManager.default.fileExists(
            atPath: fixture.layout.verificationDirectory.url
                .appendingPathComponent(sessionID.uuidString).path
        ))
        let retained = try fixture.layout.scan()
        #expect(retained.sessions.count == 1)
        #expect(retained.sessions.first?.shareLedgerName != nil)
        #expect(retained.sessions.first?.serviceLedgerName != nil)

        let admission = try WindowsSMBSessionAdmission(
            sessionID: sessionID,
            shareName: try #require(prepared.share?.name),
            principal: MacOSWindowsSMBRoleAccountStore.stablePrincipal,
            clientBinding: "525400600754",
            credentialReference: UUID(),
            expiresAt: Date().addingTimeInterval(600)
        )
        let client = DaemonXPCClientIdentity(
            processIdentifier: 42,
            effectiveUserIdentifier: fixture.ownerUserID,
            connectionGeneration: UUID()
        )
        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await coordinator.revoke(
                DaemonWindowsSMBSessionRevokePayload(admission: admission),
                client: client
            )
        }

        await recorder.reset()
        try await coordinator.reconcileOrphanedSessions()
        #expect(await coordinator.reconciliationState() == .ready)
        #expect(await recorder.values == [.share, .service, .credential])
        #expect(try fixture.layout.scan().sessions.isEmpty)
    }

    @Test(
        "malformed, symlinked, wrong-mode, and multiply-linked journals fail closed",
        arguments: SMBRecoveryMalformedJournal.allCases
    )
    func rejectsMalformedJournal(_ malformed: SMBRecoveryMalformedJournal) async throws {
        let fixture = try SMBRecoveryFixture(name: "malformed-\(malformed.rawValue)")
        defer { fixture.cleanUp() }
        let sessionID = UUID()
        let ledgerName = "\(sessionID.uuidString).json"
        let target = fixture.containerURL.appendingPathComponent("sentinel")
        try Data("keep".utf8).write(to: target)

        switch malformed {
        case .invalidJSON:
            try fixture.writeStateFile(named: ledgerName, data: Data("{".utf8))
        case .symbolicLink:
            try FileManager.default.createSymbolicLink(
                at: fixture.layout.stateDirectory.url.appendingPathComponent(ledgerName),
                withDestinationURL: target
            )
        case .wrongMode:
            try fixture.writeStateFile(named: ledgerName, data: Data("[]".utf8))
            #expect(chmod(
                fixture.layout.stateDirectory.url.appendingPathComponent(ledgerName).path,
                mode_t(0o644)
            ) == 0)
        case .multipleLinks:
            try fixture.writeStateFile(named: ledgerName, data: Data("[]".utf8))
            try FileManager.default.linkItem(
                at: fixture.layout.stateDirectory.url.appendingPathComponent(ledgerName),
                to: fixture.layout.stateDirectory.url.appendingPathComponent(
                    "\(UUID().uuidString).json"
                )
            )
        }

        let recorder = SMBRecoveryEventRecorder()
        let coordinator = makeCoordinator(fixture: fixture, recorder: recorder)
        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await coordinator.reconcileOrphanedSessions()
        }
        #expect(await coordinator.reconciliationState() == .blocked)
        #expect(await recorder.values.isEmpty)
        #expect(try Data(contentsOf: target) == Data("keep".utf8))
    }

    @Test("share path and durable owner disagreement is rejected before cleanup effects")
    func rejectsCrossRecordUIDAndPathMismatch() async throws {
        let fixture = try SMBRecoveryFixture(name: "uid-path")
        defer { fixture.cleanUp() }
        let sessionID = UUID()
        let paths = try fixture.makeRuntime(sessionID: sessionID)
        let wrongDirectory = paths.sessionRoot
            .deletingLastPathComponent()
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let share = fixture.makeShare(sessionID: sessionID, directory: wrongDirectory)
        try fixture.writeShareLedger([share], paths: paths)

        let recorder = SMBRecoveryEventRecorder()
        let coordinator = makeCoordinator(fixture: fixture, recorder: recorder)
        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await coordinator.reconcileOrphanedSessions()
        }
        #expect(await coordinator.reconciliationState() == .blocked)
        #expect(await recorder.values.isEmpty)
        #expect(FileManager.default.fileExists(atPath: paths.sessionRoot.path))
    }

    @Test("cross-record owner UID disagreement is rejected before cleanup effects")
    func rejectsCrossRecordUIDMismatch() async throws {
        let fixture = try SMBRecoveryFixture(name: "uid-mismatch")
        defer { fixture.cleanUp() }
        let sessionID = UUID()
        let paths = try fixture.makeRuntime(sessionID: sessionID)
        let share = fixture.makeShare(sessionID: sessionID, directory: paths.sessionRoot)
        try fixture.writeShareLedger([share], paths: paths)
        try paths.persistServiceRecovery(PrivilegedWindowsSMBServiceRecoveryRecord(
            sessionID: sessionID,
            ownerUserID: try fixture.alternateOwnerUserID(),
            initialSnapshot: .init(wasLoaded: false, disabledState: .disabled)
        ))
        let recorder = SMBRecoveryEventRecorder()
        let coordinator = makeCoordinator(fixture: fixture, recorder: recorder)

        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await coordinator.reconcileOrphanedSessions()
        }

        #expect(await coordinator.reconciliationState() == .blocked)
        #expect(await recorder.values.isEmpty)
        #expect(FileManager.default.fileExists(atPath: paths.ledgerURL.path))
        #expect(FileManager.default.fileExists(
            atPath: paths.stateDirectory.url
                .appendingPathComponent(paths.serviceRecoveryLedgerName).path
        ))
    }

    @Test("an unexpected snapshot symlink blocks deletion and preserves the recovery ledger")
    func snapshotSymlinkFailsClosedBeforeDeletion() async throws {
        let fixture = try SMBRecoveryFixture(name: "snapshot-symlink")
        defer { fixture.cleanUp() }
        let sessionID = UUID()
        let prepared = try fixture.prepareCrash(sessionID: sessionID, through: .share)
        let sentinel = fixture.containerURL.appendingPathComponent("snapshot-sentinel")
        try Data("keep".utf8).write(to: sentinel)
        let planted = prepared.paths.sessionRoot.appendingPathComponent("planted-link")
        try FileManager.default.createSymbolicLink(
            at: planted,
            withDestinationURL: sentinel
        )
        let recorder = SMBRecoveryEventRecorder()
        let coordinator = makeCoordinator(fixture: fixture, recorder: recorder)

        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await coordinator.reconcileOrphanedSessions()
        }

        #expect(await coordinator.reconciliationState() == .blocked)
        #expect(await recorder.values == [.share, .credential])
        #expect(try Data(contentsOf: sentinel) == Data("keep".utf8))
        #expect(FileManager.default.fileExists(atPath: planted.path))
        #expect(FileManager.default.fileExists(atPath: prepared.paths.ledgerURL.path))
        #expect(try fixture.layout.scan().sessions.count == 1)
    }

    @Test("verification ownership is validated after detach and retains recovery records")
    func rejectsWrongVerificationOwnershipAfterDetach() async throws {
        let fixture = try SMBRecoveryFixture(name: "verification-owner")
        defer { fixture.cleanUp() }
        let alternateOwner = try fixture.alternateOwnerUserID()
        let sessionID = UUID()
        let paths = try fixture.makeRuntime(
            sessionID: sessionID,
            ownerUserID: alternateOwner
        )
        let share = fixture.makeShare(sessionID: sessionID, directory: paths.sessionRoot)
        try fixture.writeShareLedger([share], paths: paths)
        try paths.persistServiceRecovery(PrivilegedWindowsSMBServiceRecoveryRecord(
            sessionID: sessionID,
            ownerUserID: alternateOwner,
            initialSnapshot: .init(wasLoaded: false, disabledState: .disabled)
        ))
        _ = try fixture.layout.verificationDirectory.createExclusiveSecureDirectory(
            named: sessionID.uuidString,
            ownerID: geteuid(),
            groupID: getegid(),
            permissions: mode_t(0o700)
        )
        let recorder = SMBRecoveryEventRecorder()
        let coordinator = makeCoordinator(fixture: fixture, recorder: recorder)

        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await coordinator.reconcileOrphanedSessions()
        }

        #expect(await coordinator.reconciliationState() == .blocked)
        #expect(await recorder.values == [.mount, .share, .service, .credential])
        #expect(try fixture.layout.scan().sessions.count == 1)
        #expect(FileManager.default.fileExists(
            atPath: fixture.layout.verificationDirectory.url
                .appendingPathComponent(sessionID.uuidString).path
        ))
    }

    @Test("ancestor replacement blocks recovery without touching the replacement")
    func ancestorReplacementCannotRedirectRecovery() async throws {
        let fixture = try SMBRecoveryFixture(name: "ancestor")
        defer { fixture.cleanUp() }
        _ = try fixture.prepareCrash(sessionID: UUID(), through: .share)
        let moved = fixture.containerURL.appendingPathComponent("PXEase-moved", isDirectory: true)
        try FileManager.default.moveItem(at: fixture.pxeRoot.url, to: moved)
        try FileManager.default.createDirectory(
            at: fixture.pxeRoot.url,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        let sentinel = fixture.pxeRoot.url.appendingPathComponent("attacker-sentinel")
        try Data("keep".utf8).write(to: sentinel)
        let recorder = SMBRecoveryEventRecorder()
        let coordinator = makeCoordinator(fixture: fixture, recorder: recorder)

        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await coordinator.reconcileOrphanedSessions()
        }

        #expect(await coordinator.reconciliationState() == .blocked)
        #expect(await recorder.values.isEmpty)
        #expect(try Data(contentsOf: sentinel) == Data("keep".utf8))
        #expect(!FileManager.default.fileExists(
            atPath: fixture.pxeRoot.url.appendingPathComponent("WindowsSMB").path
        ))
    }

    private func makeCoordinator(
        fixture: SMBRecoveryFixture,
        recorder: SMBRecoveryEventRecorder
    ) -> PrivilegedWindowsSMBSessionCoordinator {
        PrivilegedWindowsSMBSessionCoordinator(
            thirdPartyRoot: fixture.containerURL,
            verificationMounterExecutable: fixture.containerURL.appendingPathComponent("unused"),
            smbServiceController: SMBRecoveryServiceController(recorder: recorder),
            requiredEffectiveUserID: geteuid(),
            recoveryLayoutProvider: { fixture.layout },
            verificationMountReconciler: { _, _ in
                await recorder.append(.mount)
            },
            shareReconciler: { _, _, _ in
                await recorder.append(.share)
            },
            credentialReconciler: { _, _ in
                await recorder.append(.credential)
            }
        )
    }
}

enum SMBRecoveryCrashPhase: Int, CaseIterable, Sendable {
    case runtime
    case share
    case service
    case verification

    var expectedEvents: [SMBRecoveryEvent] {
        switch self {
        case .runtime: [.credential]
        case .share: [.share, .credential]
        case .service: [.share, .service, .credential]
        case .verification: [.mount, .share, .service, .credential]
        }
    }
}

enum SMBRecoveryMalformedJournal: String, CaseIterable, Sendable {
    case invalidJSON
    case symbolicLink
    case wrongMode
    case multipleLinks
}

private enum SMBRecoveryFixtureError: Error {
    case accountUnavailable
}

private struct SMBRecoveryPreparedCrash {
    let paths: PrivilegedWindowsSMBRuntimeDirectories
    let share: TemporarySMBShare?
}

private final class SMBRecoveryFixture: @unchecked Sendable {
    let containerURL: URL
    let anchor: PrivilegedWindowsSMBDirectoryHandle
    let pxeRoot: PrivilegedWindowsSMBDirectoryHandle
    let layout: PrivilegedWindowsSMBRecoveryLayout
    let ownerUserID: UInt32
    let ownerGroupID: gid_t

    init(name: String) throws {
        containerURL = FileManager.default.temporaryDirectory
            .resolvingSymlinksInPath()
            .appendingPathComponent(
                "pxease-smb-recovery-\(name)-\(UUID().uuidString)",
                isDirectory: true
            )
        try FileManager.default.createDirectory(
            at: containerURL,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        anchor = try PrivilegedWindowsSMBDirectoryHandle.openTrustedAnchor(
            at: containerURL,
            expectedOwnerID: geteuid(),
            expectedGroupID: getegid()
        )
        pxeRoot = try anchor.openOrCreateSecureDirectory(
            named: "PXEase",
            ownerID: geteuid(),
            groupID: getegid(),
            permissions: mode_t(0o711)
        )
        layout = try PrivilegedWindowsSMBRecoveryLayout.open(
            in: pxeRoot,
            privilegedOwnerID: geteuid(),
            privilegedGroupID: getegid()
        )
        if geteuid() > 0, let account = getpwuid(geteuid()) {
            ownerUserID = UInt32(geteuid())
            ownerGroupID = account.pointee.pw_gid
        } else if let account = getpwnam("daemon"), account.pointee.pw_uid > 0 {
            ownerUserID = UInt32(account.pointee.pw_uid)
            ownerGroupID = account.pointee.pw_gid
        } else {
            throw SMBRecoveryFixtureError.accountUnavailable
        }
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: containerURL)
    }

    func prepareCrash(
        sessionID: UUID,
        through phase: SMBRecoveryCrashPhase
    ) throws -> SMBRecoveryPreparedCrash {
        let paths = try makeRuntime(sessionID: sessionID)
        try Data("snapshot".utf8).write(
            to: paths.sessionRoot.appendingPathComponent("setup.exe")
        )
        var share: TemporarySMBShare?
        if phase.rawValue >= SMBRecoveryCrashPhase.share.rawValue {
            let preparedShare = makeShare(
                sessionID: sessionID,
                directory: paths.sessionRoot,
                isActive: phase.rawValue >= SMBRecoveryCrashPhase.service.rawValue
            )
            try writeShareLedger([preparedShare], paths: paths)
            share = preparedShare
        }
        if phase.rawValue >= SMBRecoveryCrashPhase.service.rawValue {
            try paths.persistServiceRecovery(PrivilegedWindowsSMBServiceRecoveryRecord(
                sessionID: sessionID,
                ownerUserID: ownerUserID,
                initialSnapshot: .init(wasLoaded: false, disabledState: .disabled)
            ))
        }
        if phase == .verification {
            _ = try layout.verificationDirectory.createExclusiveSecureDirectory(
                named: sessionID.uuidString,
                ownerID: uid_t(ownerUserID),
                groupID: ownerGroupID,
                permissions: mode_t(0o700)
            )
        }
        return SMBRecoveryPreparedCrash(paths: paths, share: share)
    }

    func makeRuntime(
        sessionID: UUID,
        ownerUserID: UInt32? = nil
    ) throws -> PrivilegedWindowsSMBRuntimeDirectories {
        try PrivilegedWindowsSMBDirectoryAuthority.prepareRuntimeDirectories(
            in: pxeRoot,
            sessionID: sessionID,
            ownerUserID: ownerUserID ?? self.ownerUserID,
            privilegedOwnerID: geteuid(),
            privilegedGroupID: getegid()
        )
    }

    func makeShare(
        sessionID: UUID,
        directory: URL,
        isActive: Bool = true
    ) -> TemporarySMBShare {
        TemporarySMBShare(
            name: "PXEStudio-" + sessionID.uuidString
                .replacingOccurrences(of: "-", with: "")
                .lowercased(),
            directory: directory,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            isActive: isActive
        )
    }

    func writeShareLedger(
        _ shares: [TemporarySMBShare],
        paths: PrivilegedWindowsSMBRuntimeDirectories
    ) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try writeStateFile(named: paths.ledgerName, data: encoder.encode(shares))
    }

    func writeStateFile(named name: String, data: Data) throws {
        try layout.stateDirectory.createExclusiveRegularFile(
            named: name,
            data: data,
            ownerID: geteuid(),
            groupID: getegid(),
            permissions: mode_t(0o600),
            maximumByteCount: PrivilegedWindowsSMBRecoveryLayout.maximumLedgerByteCount
        )
    }

    func alternateOwnerUserID() throws -> UInt32 {
        for name in ["daemon", "nobody", "_spotlight"] {
            if let account = getpwnam(name),
               account.pointee.pw_uid > 0,
               account.pointee.pw_uid != uid_t(ownerUserID) {
                return UInt32(account.pointee.pw_uid)
            }
        }
        throw SMBRecoveryFixtureError.accountUnavailable
    }
}

enum SMBRecoveryEvent: Sendable, Equatable {
    case mount
    case share
    case service
    case credential
    case injectedFailure
}

private actor SMBRecoveryEventRecorder {
    private(set) var values: [SMBRecoveryEvent] = []

    func append(_ event: SMBRecoveryEvent) {
        values.append(event)
    }

    func reset() {
        values.removeAll()
    }
}

private actor SMBRecoveryOneShotFailure {
    private var pending = true

    func consumeFailure() -> Bool {
        defer { pending = false }
        return pending
    }
}

private actor SMBRecoveryServiceController: WindowsSMBServiceControlling {
    let recorder: SMBRecoveryEventRecorder

    init(recorder: SMBRecoveryEventRecorder) {
        self.recorder = recorder
    }

    func acquire(
        sessionID _: UUID,
        serverAddress _: IPv4Address,
        persistInitialSnapshot: @Sendable (MacOSSMBServiceSnapshot) throws -> Void
    ) async throws {
        try persistInitialSnapshot(.init(wasLoaded: false, disabledState: .disabled))
    }

    func release(sessionID _: UUID) async throws {}

    func reconcileOrphanedState(_: MacOSSMBServiceSnapshot) async throws {
        await recorder.append(.service)
    }
}
