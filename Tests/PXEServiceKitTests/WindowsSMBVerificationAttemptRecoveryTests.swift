import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Durable signed SMB verification ownership", .timeLimit(.minutes(1)))
struct WindowsSMBVerificationAttemptRecoveryTests {
    @Test("unknown worker remains blocked through a newly constructed helper on the same boot")
    func helperRestartIsNotWorkerExit() async throws {
        let fixture = try VerificationJournalFixture()
        defer { fixture.cleanUp() }
        let record = try fixture.makeAttempt()
        try fixture.paths.persistVerificationAttempt(record)
        let before = try Data(contentsOf: fixture.markerURL)
        for _ in 0..<2 {
            let coordinator = fixture.makeCoordinator(currentBootSessionID: fixture.bootSessionID)
            await #expect(throws: WindowsSMBStartupRecoveryFailure.unidentifiedWorkerRequiresMacRestart) {
                try await coordinator.reconcileOrphanedSessions()
            }
            #expect(WindowsSMBStartupRecoveryFailure.unidentifiedWorkerRequiresMacRestart.localizedDescription.contains("Restart the Mac"))
            #expect(!WindowsSMBSessionAdmissionFailure.cleanupIncomplete.localizedDescription.contains("will retry cleanup"))
            #expect(await coordinator.reconciliationState() == .blocked)
            let snapshot = try fixture.layout.scan()
            #expect(snapshot.sessions.count == 1)
            #expect(snapshot.sessions.first?.verificationAttempt == record)
            #expect(try Data(contentsOf: fixture.markerURL) == before)
            #expect(FileManager.default.fileExists(atPath: fixture.ownedPayload.path))
        }
        try fixture.requireOriginalUnchanged()
    }

    @Test("actual kernel boot change releases unknown ownership only through full recovery")
    func hostRebootStillRequiresCleanup() async throws {
        let fixture = try VerificationJournalFixture()
        defer { fixture.cleanUp() }
        let record = try fixture.makeAttempt()
        try fixture.paths.persistVerificationAttempt(record)
        let newBoot = UUID()
        let snapshot = try fixture.layout.scan()
        let session = try #require(snapshot.sessions.first)
        try session.requireVerificationWorkerExit(currentBootSessionID: newBoot)
        #expect(FileManager.default.fileExists(atPath: fixture.markerURL.path))
        #expect(FileManager.default.fileExists(atPath: fixture.ownedPayload.path))
        let coordinator = fixture.makeCoordinator(currentBootSessionID: newBoot)
        try await coordinator.reconcileOrphanedSessions()
        #expect(await coordinator.reconciliationState() == .ready)
        #expect(try fixture.layout.scan().sessions.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: fixture.markerURL.path))
        #expect(!FileManager.default.fileExists(atPath: fixture.ownedPayload.path))
        try fixture.requireOriginalUnchanged()
    }

    @Test("same-boot known living worker prevents removal of durable evidence and owned payload")
    func knownLiveWorkerBlocksCleanup() throws {
        let fixture = try VerificationJournalFixture()
        defer { fixture.cleanUp() }
        let record = try fixture.makeAttempt()
        let worker = fixture.makeWorker()
        try fixture.paths.persistVerificationAttempt(record)
        try fixture.paths.persistVerificationWorkerReceipt(.init(attempt: record, worker: worker))
        let snapshot = try fixture.layout.scan()
        #expect(snapshot.sessions.first?.verificationWorkerReceipt?.worker == worker)
        #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try fixture.layout.removeRecoveredState(
                snapshot, verificationBootSessionID: fixture.bootSessionID,
                inspectVerificationWorker: { _ in worker }
            )
        }
        #expect(FileManager.default.fileExists(atPath: fixture.markerURL.path))
        #expect(FileManager.default.fileExists(atPath: fixture.ownedPayload.path))
        try fixture.requireOriginalUnchanged()
    }

    @Test("exact exited worker permits journal cleanup with source preservation")
    func knownExitedWorkerCleanup() throws {
        let fixture = try VerificationJournalFixture()
        defer { fixture.cleanUp() }
        let record = try fixture.makeAttempt()
        let worker = fixture.makeWorker()
        let receipt = try PrivilegedWindowsSMBVerificationWorkerReceipt(attempt: record, worker: worker)
        try fixture.paths.persistVerificationAttempt(record)
        try fixture.paths.persistVerificationWorkerReceipt(receipt)
        let snapshot = try fixture.layout.scan()
        let session = try #require(snapshot.sessions.first)
        try session.requireVerificationWorkerExit(currentBootSessionID: fixture.bootSessionID, inspect: { _ in nil })
        try fixture.layout.removeRecoveredState(
            snapshot, verificationBootSessionID: fixture.bootSessionID,
            inspectVerificationWorker: { _ in nil }
        )
        #expect(try fixture.layout.scan().sessions.isEmpty)
        try fixture.requireOriginalUnchanged()
    }

    @Test("a nonce mismatch cannot be attached to the retained attempt")
    func receiptMismatchIsRejected() throws {
        let fixture = try VerificationJournalFixture()
        defer { fixture.cleanUp() }
        let actual = try fixture.makeAttempt()
        let stale = try fixture.makeAttempt()
        try fixture.paths.persistVerificationAttempt(actual)
        let receipt = try PrivilegedWindowsSMBVerificationWorkerReceipt(attempt: stale, worker: fixture.makeWorker())
        #expect(throws: PrivilegedWindowsSMBDirectoryFailure.pathReplaced) {
            try fixture.paths.persistVerificationWorkerReceipt(receipt)
        }
        try fixture.writeStateFile(named: actual.workerFilename, data: JSONEncoder().encode(receipt))
        #expect(throws: PrivilegedWindowsSMBDirectoryFailure.self) { _ = try fixture.layout.scan() }
        #expect(FileManager.default.fileExists(atPath: fixture.markerURL.path))
        try fixture.requireOriginalUnchanged()
    }

    @Test("receipt without its initial marker stays blocked and retained")
    func orphanReceipt() throws {
        let fixture = try VerificationJournalFixture()
        defer { fixture.cleanUp() }
        let record = try fixture.makeAttempt()
        let receipt = try PrivilegedWindowsSMBVerificationWorkerReceipt(attempt: record, worker: fixture.makeWorker())
        try fixture.writeStateFile(named: record.workerFilename, data: JSONEncoder().encode(receipt))
        #expect(throws: PrivilegedWindowsSMBDirectoryFailure.self) { _ = try fixture.layout.scan() }
        #expect(FileManager.default.fileExists(atPath: fixture.paths.stateDirectory.url.appendingPathComponent(record.workerFilename).path))
    }

    @Test("unsafe or malformed companions are retained rather than interpreted as missing", arguments: [
        "invalidJSON", "wrongMode", "hardlink", "symlink", "fifo",
    ])
    func malformedCompanion(mutation: String) throws {
        let fixture = try VerificationJournalFixture()
        defer { fixture.cleanUp() }
        let record = try fixture.makeAttempt()
        switch mutation {
        case "invalidJSON": try fixture.writeStateFile(named: record.filename, data: Data("{".utf8))
        case "wrongMode":
            try fixture.paths.persistVerificationAttempt(record)
            try #require(chmod(fixture.markerURL.path, 0o644) == 0)
        case "hardlink":
            try fixture.paths.persistVerificationAttempt(record)
            try #require(link(fixture.markerURL.path, fixture.containerURL.appendingPathComponent("duplicate-marker").path) == 0)
        case "symlink":
            try #require(symlink(fixture.originalSource.path, fixture.markerURL.path) == 0)
        case "fifo":
            try #require(mkfifo(fixture.markerURL.path, 0o600) == 0)
        default: throw ServiceError.invalidConfiguration("Unexpected journal-test mutation.")
        }
        #expect(throws: (any Error).self) { _ = try fixture.layout.scan() }
        #expect(throws: (any Error).self) { _ = try fixture.paths.hasVerificationAttempt() }
        #expect(FileManager.default.fileExists(atPath: fixture.markerURL.path))
        try fixture.requireOriginalUnchanged()
    }

    @Test("runtime cleanup cannot erase an in-flight or uncertain worker marker")
    func broadCleanupCannotEraseOwnership() throws {
        let fixture = try VerificationJournalFixture()
        defer { fixture.cleanUp() }
        try fixture.paths.persistVerificationAttempt(fixture.makeAttempt())
        #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) { try fixture.paths.clean() }
        #expect(FileManager.default.fileExists(atPath: fixture.markerURL.path))
        #expect(FileManager.default.fileExists(atPath: fixture.ownedPayload.path))
    }

    @Test("missing boot identity is not a host reboot receipt")
    func missingBootIdentityCannotReleaseWorker() throws {
        let fixture = try VerificationJournalFixture()
        defer { fixture.cleanUp() }
        let record = try fixture.makeAttempt()
        #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try record.requireWorkerExit(receipt: nil, currentBootSessionID: PXECoreContractIdentifiers.zeroUUID)
        }
    }
}

private final class VerificationJournalFixture: @unchecked Sendable {
    let containerURL: URL
    let originalSource: URL
    let ownedPayload: URL
    let pxeRoot: PrivilegedWindowsSMBDirectoryHandle
    let paths: PrivilegedWindowsSMBRuntimeDirectories
    let layout: PrivilegedWindowsSMBRecoveryLayout
    let sessionID = UUID()
    let bootSessionID = UUID()
    let ownerUserID: UInt32
    private let originalBytes = Data("synthetic read-only source".utf8)
    private let originalIdentity: stat

    var markerURL: URL {
        paths.stateDirectory.url.appendingPathComponent("\(sessionID.uuidString).verification-attempt.json")
    }

    init() throws {
        containerURL = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("ipxease-verification-journal-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: containerURL, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let anchor = try PrivilegedWindowsSMBDirectoryHandle.openTrustedAnchor(
            at: containerURL, expectedOwnerID: geteuid(), expectedGroupID: getegid()
        )
        pxeRoot = try anchor.openOrCreateSecureDirectory(
            named: "PXEase", ownerID: geteuid(), groupID: getegid(), permissions: mode_t(0o711)
        )
        if geteuid() > 0 { ownerUserID = UInt32(geteuid()) }
        else if let account = getpwnam("daemon"), account.pointee.pw_uid > 0 { ownerUserID = account.pointee.pw_uid }
        else { throw ServiceError.invalidConfiguration("A synthetic owner account is required.") }
        paths = try PrivilegedWindowsSMBDirectoryAuthority.prepareRuntimeDirectories(
            in: pxeRoot, sessionID: sessionID, ownerUserID: ownerUserID,
            privilegedOwnerID: geteuid(), privilegedGroupID: getegid()
        )
        layout = try PrivilegedWindowsSMBRecoveryLayout.open(
            in: pxeRoot, privilegedOwnerID: geteuid(), privilegedGroupID: getegid()
        )
        ownedPayload = paths.sessionRoot.appendingPathComponent("setup.exe")
        try Data("owned synthetic publication".utf8).write(to: ownedPayload)
        originalSource = containerURL.appendingPathComponent("original.iso")
        try originalBytes.write(to: originalSource)
        var metadata = stat()
        guard lstat(originalSource.path, &metadata) == 0 else { throw ServiceError.invalidConfiguration("Missing synthetic source.") }
        originalIdentity = metadata
    }

    func makeAttempt() throws -> PrivilegedWindowsSMBVerificationAttemptRecord {
        try .init(sessionID: sessionID, attemptID: UUID(), ownerUserID: ownerUserID, bootSessionID: bootSessionID)
    }

    func makeWorker() -> WindowsSMBVerificationWorkerIdentity {
        .init(processIdentifier: 33_333, startTimeSeconds: 1_234, startTimeMicroseconds: 56, ownerUserID: ownerUserID)
    }

    func makeCoordinator(currentBootSessionID: UUID) -> PrivilegedWindowsSMBSessionCoordinator {
        PrivilegedWindowsSMBSessionCoordinator(
            thirdPartyRoot: containerURL, verificationMounterExecutable: containerURL.appendingPathComponent("unused"),
            smbServiceController: VerificationJournalTestServiceController(),
            requiredEffectiveUserID: geteuid(), recoveryLayoutProvider: { self.layout },
            verificationMountReconciler: { _, _, _ in }, shareReconciler: { _, _, _ in }, credentialReconciler: { _, _ in },
            verificationBootSessionIDProvider: { currentBootSessionID }
        )
    }

    func writeStateFile(named name: String, data: Data) throws {
        try paths.stateDirectory.createExclusiveRegularFile(
            named: name, data: data, ownerID: geteuid(), groupID: getegid(), permissions: mode_t(0o600),
            maximumByteCount: PrivilegedWindowsSMBVerificationJournal.maximumRecordBytes
        )
    }

    func requireOriginalUnchanged() throws {
        var actual = stat()
        try #require(lstat(originalSource.path, &actual) == 0)
        #expect(actual.st_dev == originalIdentity.st_dev)
        #expect(actual.st_ino == originalIdentity.st_ino)
        #expect(actual.st_size == originalIdentity.st_size)
        #expect(actual.st_mtimespec.tv_sec == originalIdentity.st_mtimespec.tv_sec)
        #expect(actual.st_mtimespec.tv_nsec == originalIdentity.st_mtimespec.tv_nsec)
        #expect(try Data(contentsOf: originalSource) == originalBytes)
    }

    func cleanUp() { try? FileManager.default.removeItem(at: containerURL) }
}

private actor VerificationJournalTestServiceController: WindowsSMBServiceControlling {
    func acquire(sessionID: UUID, serverAddress: IPv4Address, persistInitialSnapshot: @Sendable (MacOSSMBServiceSnapshot) throws -> Void) async throws {}
    func release(sessionID: UUID) async throws {}
    func reconcileOrphanedState(_ snapshot: MacOSSMBServiceSnapshot) async throws {}
}
