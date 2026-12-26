import CryptoKit
import Darwin
import Foundation
import OSLog
import PXECore

enum PrivilegedWindowsSMBTiming {
    /// Retained legacy allowance, not a mandatory hold or performance budget.
    /// The previous transaction waited 90 seconds, then allowed 45 for NetFS.
    static let shareActivationStabilizationSeconds = 90
    static let verificationAttemptTimeout: Duration = .seconds(45)
    static let verificationReadinessBudget: Duration = .seconds(
        shareActivationStabilizationSeconds + 45
    )
}

/// Actionable startup failures remain terminal; this message never opens XPC
/// admission or replaces physical process/mount recovery proof.
enum WindowsSMBStartupRecoveryFailure: Error, Equatable, Sendable, LocalizedError {
    case unidentifiedWorkerRequiresMacRestart
    case verificationWorkerExitUnconfirmed

    var errorDescription: String? {
        switch self {
        case .unidentifiedWorkerRequiresMacRestart:
            return "Windows Setup recovery cannot identify a retained verification process from this Mac startup. Restart the Mac, then reopen IPXease to complete cleanup. Restarting or reinstalling the helper alone cannot confirm that process exited. Recovery evidence is retained and helper admission stays closed."
        case .verificationWorkerExitUnconfirmed:
            return "Windows Setup recovery has not confirmed that its verification process exited. Recovery evidence is retained and helper admission stays closed. Let the process finish, then retry; if exit remains unconfirmed, restart the Mac before retrying cleanup."
        }
    }
}

public struct DaemonWindowsSMBSessionPreparePayload: Codable, Sendable, Equatable {
    public let sessionID: UUID
    public let shareName: String
    public let serverAddress: PXECore.IPv4Address
    public let clientBinding: String
    public let sourceDirectory: URL
    public let expiresAt: Date
    public let brokerPort: UInt16
    public let requirements: WindowsSMBSessionRequirements

    public init(
        request: WindowsSMBSessionAdmissionRequest,
        sourceDirectory: URL,
        brokerPort: UInt16 = 9_091
    ) {
        sessionID = request.sessionID
        shareName = request.shareName
        serverAddress = request.serverAddress
        clientBinding = request.clientBinding
        self.sourceDirectory = sourceDirectory
        expiresAt = request.expiresAt
        self.brokerPort = brokerPort
        requirements = request.requirements
    }

    public func admissionRequest() throws -> WindowsSMBSessionAdmissionRequest {
        try validate()
        return try WindowsSMBSessionAdmissionRequest(
            sessionID: sessionID,
            shareName: shareName,
            serverAddress: serverAddress,
            clientBinding: clientBinding,
            expiresAt: expiresAt,
            requirements: requirements
        )
    }

    public func validate(now: Date = Date()) throws {
        guard sourceDirectory.isFileURL,
              sourceDirectory.path.hasPrefix("/"),
              (1_024...UInt16.max).contains(brokerPort),
              WindowsSMBCredentialBrokerConfiguration.isCanonicalMACBinding(clientBinding),
              expiresAt > now,
              expiresAt.timeIntervalSince(now) <= WindowsInstallSessionManager.maximumTimeToLive else {
            throw ServiceError.invalidConfiguration("The privileged Windows SMB preparation is invalid or expired.")
        }
        try requirements.validate()
        _ = try WindowsSMBSessionAdmissionRequest(
            sessionID: sessionID,
            shareName: shareName,
            serverAddress: serverAddress,
            clientBinding: clientBinding,
            expiresAt: expiresAt,
            requirements: requirements
        )
    }
}

public struct DaemonWindowsSMBSessionPreparation: Codable, Sendable, Equatable {
    public let admission: WindowsSMBSessionAdmission
    public let credentialHandoff: WindowsSMBCredentialHandoff

    public init(
        admission: WindowsSMBSessionAdmission,
        credentialHandoff: WindowsSMBCredentialHandoff
    ) throws {
        self.admission = admission
        self.credentialHandoff = credentialHandoff
        try admission.validate()
        try credentialHandoff.validate()
        guard admission.sessionID == credentialHandoff.sessionID else {
            throw ServiceError.invalidConfiguration("The privileged Windows SMB preparation identities differ.")
        }
    }

    public func validate() throws {
        try admission.validate()
        try credentialHandoff.validate()
        guard admission.sessionID == credentialHandoff.sessionID else {
            throw ServiceError.invalidConfiguration(
                "The privileged Windows SMB preparation identities differ."
            )
        }
    }
}

public struct DaemonWindowsSMBSessionRevokePayload: Codable, Sendable, Equatable {
    public let admission: WindowsSMBSessionAdmission

    public init(admission: WindowsSMBSessionAdmission) {
        self.admission = admission
    }

    public func validate() throws { try admission.validate() }
}

struct PrivilegedWindowsSMBSessionOwner: Sendable, Equatable {
    let client: DaemonXPCClientIdentity

    init?(_ client: DaemonXPCClientIdentity) {
        guard client.processIdentifier > 0,
              client.effectiveUserIdentifier > 0,
              client.connectionGeneration != PXECoreContractIdentifiers.zeroUUID else {
            return nil
        }
        self.client = client
    }

    func matches(_ candidate: DaemonXPCClientIdentity) -> Bool {
        client == candidate
    }
}

public enum PrivilegedWindowsSMBStartupReconciliationState: Sendable, Equatable {
    case unreconciled
    case ready
    case blocked
}

typealias PrivilegedWindowsSMBRecoveryLayoutProvider = @Sendable () throws
    -> PrivilegedWindowsSMBRecoveryLayout
enum PrivilegedWindowsSMBVerificationMountRecoveryAction: Sendable, Equatable {
    case detach(expectedShareName: String)
    case proveAlreadyDetached
}
typealias PrivilegedWindowsSMBVerificationMountReconciler = @Sendable (
    _ mountPoint: URL,
    _ ownerUserID: UInt32,
    _ action: PrivilegedWindowsSMBVerificationMountRecoveryAction
) async throws -> Void
typealias PrivilegedWindowsSMBShareReconciler = @Sendable (
    _ shares: [TemporarySMBShare],
    _ publicationRoot: URL,
    _ ledgerURL: URL
) async throws -> Void
typealias PrivilegedWindowsSMBCredentialReconciler = @Sendable (
    _ publicationRoots: [URL],
    _ requiresRoleIdentity: Bool
) async throws -> Void

/// Root-owned coordinator for one exact read-only Windows source session.
/// The user process retains publication policy; this actor alone owns the
/// local role account, filesystem ACL, real SMB share, credential vault,
/// encrypted handoff broker, and their reverse-order cleanup.
public actor PrivilegedWindowsSMBSessionCoordinator {
    private static let logger = Logger(
        subsystem: "dev.pxestudio.smb",
        category: "privileged-session"
    )

    private static func makeLifecycleToken() -> UUID {
        var token = UUID()
        while token == PXECoreContractIdentifiers.zeroUUID {
            token = UUID()
        }
        return token
    }

    private struct SessionOperations: Sendable {
        let validatePathAuthority: @Sendable () throws -> Void
        let completeVerification: @Sendable (
            DaemonWindowsSMBVerificationProof
        ) async throws -> Void
        let createCredentialHandoff: @Sendable () async throws
            -> WindowsSMBCredentialHandoff
        let cancelVerification: @Sendable () async throws -> Void
        let removeShare: @Sendable () async throws -> Void
        let releaseService: @Sendable () async throws -> Void
        let revokeCredential: @Sendable () async throws -> Void
        let removeServiceRecovery: @Sendable () throws -> Void
        let cleanRuntime: @Sendable () throws -> Void
    }

    private struct OwnedSession: Sendable {
        let lifecycleToken: UUID
        let owner: PrivilegedWindowsSMBSessionOwner
        let admission: WindowsSMBSessionAdmission
        let operations: SessionOperations
    }

    private struct CleanupOperation: Sendable {
        let id: UUID
        let lifecycleToken: UUID
        let task: Task<Void, any Error>
    }

    private struct ExpiryOperation: Sendable {
        let lifecycleToken: UUID
        let task: Task<Void, Never>
    }

#if DEBUG
    struct TestingSessionOperations: Sendable {
        let validatePathAuthority: @Sendable () throws -> Void
        let completeVerification: @Sendable (
            DaemonWindowsSMBVerificationProof
        ) async throws -> Void
        let createCredentialHandoff: @Sendable () async throws
            -> WindowsSMBCredentialHandoff
        let cancelVerification: @Sendable () async throws -> Void
        let removeShare: @Sendable () async throws -> Void
        let releaseService: @Sendable () async throws -> Void
        let revokeCredential: @Sendable () async throws -> Void
        let removeServiceRecovery: @Sendable () throws -> Void
        let cleanRuntime: @Sendable () throws -> Void
    }

    enum TestingSessionLocation: Sendable {
        case pending
        case active
    }
#endif

    private enum StartupRecoveryFailurePhase: Hashable {
        case verificationWorker
        case verificationMount
        case share
        case nativeService
        case credentialAndACL
    }

    private let thirdPartyRoot: URL
    private let verificationMounterExecutable: URL
    private let smbServiceController: any WindowsSMBServiceControlling
    private let requiredEffectiveUserID: uid_t
    private let recoveryLayoutProvider: PrivilegedWindowsSMBRecoveryLayoutProvider
    private let verificationMountReconciler: PrivilegedWindowsSMBVerificationMountReconciler
    private let shareReconciler: PrivilegedWindowsSMBShareReconciler
    private let credentialReconciler: PrivilegedWindowsSMBCredentialReconciler
    private let verificationBootSessionIDProvider: @Sendable () throws -> UUID
    private var pendingSessions: [UUID: OwnedSession] = [:]
    private var sessions: [UUID: OwnedSession] = [:]
    private var expiryTasks: [UUID: ExpiryOperation] = [:]
    private var cleanupOperations: [UUID: CleanupOperation] = [:]
    private var preparationInFlight = false
    private var reconciliationInFlight = false
    private var startupReconciliationState: PrivilegedWindowsSMBStartupReconciliationState =
        .unreconciled

    public init(
        thirdPartyRoot: URL,
        verificationMounterExecutable: URL
    ) {
        let verificationWorkerExecutable = verificationMounterExecutable.standardizedFileURL
        self.thirdPartyRoot = thirdPartyRoot.standardizedFileURL
        self.verificationMounterExecutable = verificationWorkerExecutable
        self.smbServiceController = MacOSSMBServiceController()
        self.verificationBootSessionIDProvider = { try WindowsSMBVerificationBootSession.current() }
        self.requiredEffectiveUserID = 0
        self.recoveryLayoutProvider = { try PrivilegedWindowsSMBRecoveryLayout.openSystem() }
        self.verificationMountReconciler = { mountPoint, ownerUserID, action in
            let detacher = MacOSSMBVerificationMountDetacher(
                runner: FoundationCommandRunner()
            )
            switch action {
            case .detach(let expectedShareName):
                let expectation = try MacOSSMBVerificationMountSourceExpectation.recovery(
                    shareName: expectedShareName
                )
                try await detacher.detach(
                    mountPoint,
                    sourceExpectation: expectation,
                    ownerUserID: ownerUserID
                )
            case .proveAlreadyDetached:
                try detacher.requireAlreadyDetached(mountPoint)
            }
        }
        self.shareReconciler = { shares, publicationRoot, ledgerURL in
            let manager = try TemporarySMBShareManager(
                allowedRoot: publicationRoot,
                ledgerURL: ledgerURL,
                canMutateExternalShares: true
            )
            try await manager.reconcileOrphans(shares)
        }
        self.credentialReconciler = { publicationRoots, requiresRoleIdentity in
            try await MacOSLocalWindowsSMBSessionAdmissionProvider()
                .reconcileOrphanedCredentialAndACL(
                    publicationRoots: publicationRoots,
                    requiresRoleIdentity: requiresRoleIdentity
                )
        }
    }

    init(
        thirdPartyRoot: URL,
        verificationMounterExecutable: URL,
        smbServiceController: any WindowsSMBServiceControlling
    ) {
        let verificationWorkerExecutable = verificationMounterExecutable.standardizedFileURL
        self.thirdPartyRoot = thirdPartyRoot.standardizedFileURL
        self.verificationMounterExecutable = verificationWorkerExecutable
        self.smbServiceController = smbServiceController
        self.verificationBootSessionIDProvider = { try WindowsSMBVerificationBootSession.current() }
        self.requiredEffectiveUserID = 0
        self.recoveryLayoutProvider = { try PrivilegedWindowsSMBRecoveryLayout.openSystem() }
        self.verificationMountReconciler = { mountPoint, ownerUserID, action in
            let detacher = MacOSSMBVerificationMountDetacher(
                runner: FoundationCommandRunner()
            )
            switch action {
            case .detach(let expectedShareName):
                let expectation = try MacOSSMBVerificationMountSourceExpectation.recovery(
                    shareName: expectedShareName
                )
                try await detacher.detach(
                    mountPoint,
                    sourceExpectation: expectation,
                    ownerUserID: ownerUserID
                )
            case .proveAlreadyDetached:
                try detacher.requireAlreadyDetached(mountPoint)
            }
        }
        self.shareReconciler = { shares, publicationRoot, ledgerURL in
            let manager = try TemporarySMBShareManager(
                allowedRoot: publicationRoot,
                ledgerURL: ledgerURL,
                canMutateExternalShares: true
            )
            try await manager.reconcileOrphans(shares)
        }
        self.credentialReconciler = { publicationRoots, requiresRoleIdentity in
            try await MacOSLocalWindowsSMBSessionAdmissionProvider()
                .reconcileOrphanedCredentialAndACL(
                    publicationRoots: publicationRoots,
                    requiresRoleIdentity: requiresRoleIdentity
                )
        }
    }

    init(
        thirdPartyRoot: URL,
        verificationMounterExecutable: URL,
        smbServiceController: any WindowsSMBServiceControlling,
        requiredEffectiveUserID: uid_t,
        recoveryLayoutProvider: @escaping PrivilegedWindowsSMBRecoveryLayoutProvider,
        verificationMountReconciler: @escaping PrivilegedWindowsSMBVerificationMountReconciler,
        shareReconciler: @escaping PrivilegedWindowsSMBShareReconciler,
        credentialReconciler: @escaping PrivilegedWindowsSMBCredentialReconciler,
        verificationBootSessionIDProvider: @escaping @Sendable () throws -> UUID = {
            try WindowsSMBVerificationBootSession.current()
        }
    ) {
        self.thirdPartyRoot = thirdPartyRoot.standardizedFileURL
        self.verificationMounterExecutable = verificationMounterExecutable.standardizedFileURL
        self.smbServiceController = smbServiceController
        self.requiredEffectiveUserID = requiredEffectiveUserID
        self.recoveryLayoutProvider = recoveryLayoutProvider
        self.verificationMountReconciler = verificationMountReconciler
        self.shareReconciler = shareReconciler
        self.credentialReconciler = credentialReconciler
        self.verificationBootSessionIDProvider = verificationBootSessionIDProvider
    }

    public func reconciliationState() -> PrivilegedWindowsSMBStartupReconciliationState {
        startupReconciliationState
    }

    /// Reconciles every durable protected-SMB crash marker before the daemon
    /// accepts a listener connection. Admission remains blocked until this
    /// exact reverse-order transaction succeeds in full.
    public func reconcileOrphanedSessions() async throws {
        guard geteuid() == requiredEffectiveUserID,
              sessions.isEmpty,
              pendingSessions.isEmpty,
              expiryTasks.isEmpty,
              !preparationInFlight,
              !reconciliationInFlight else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }

        reconciliationInFlight = true
        startupReconciliationState = .blocked
        defer { reconciliationInFlight = false }

        do {
            let layout = try recoveryLayoutProvider()
            let snapshot = try layout.scan()
            var failedPhases: Set<StartupRecoveryFailurePhase> = []
            var unidentifiedWorkerRequiresMacRestart = false
            let bootSessionID: UUID?
            if snapshot.sessions.contains(where: { $0.verificationAttempt != nil }) {
                bootSessionID = try verificationBootSessionIDProvider()
            } else { bootSessionID = nil }
            for session in snapshot.sessions where session.verificationAttempt != nil {
                do {
                    guard let bootSessionID else {
                        throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
                    }
                    try session.requireVerificationWorkerExit(currentBootSessionID: bootSessionID)
                }
                catch {
                    failedPhases.insert(.verificationWorker)
                    if session.verificationWorkerReceipt == nil,
                       session.verificationAttempt?.bootSessionID == bootSessionID {
                        unidentifiedWorkerRequiresMacRestart = true
                        Self.logger.error(
                            "protected SMB verification worker identity is unknown on this Mac boot; helper restart cannot confirm exit; restart the Mac before retrying cleanup session=\(session.sessionID.uuidString, privacy: .public)"
                        )
                    } else {
                        Self.logger.error(
                            "protected SMB verification worker exit is unconfirmed; ownership and recovery evidence retained session=\(session.sessionID.uuidString, privacy: .public)"
                        )
                    }
                }
            }

            for session in snapshot.sessions {
                guard let mountPoint = session.verificationMountPoint else { continue }
                guard let ownerUserID = session.ownerUserID else {
                    failedPhases.insert(.verificationMount)
                    continue
                }
                let action: PrivilegedWindowsSMBVerificationMountRecoveryAction
                if let expectedShareName = session.shares.first?.name,
                   session.shares.count == 1 {
                    action = .detach(expectedShareName: expectedShareName)
                } else if session.shares.isEmpty {
                    // The share cleanup can durably clear its ledger before a
                    // later verification-directory cleanup is interrupted.
                    // With no retained share identity, recovery is authorized
                    // only to prove absence; it must not guess or unmount.
                    action = .proveAlreadyDetached
                } else {
                    failedPhases.insert(.verificationMount)
                    continue
                }
                do {
                    try layout.validatePathAuthority()
                    try await verificationMountReconciler(
                        mountPoint,
                        ownerUserID,
                        action
                    )
                    try layout.removeVerificationDirectory(
                        sessionID: session.sessionID,
                        ownerUserID: ownerUserID
                    )
                } catch {
                    failedPhases.insert(.verificationMount)
                }
            }

            for session in snapshot.sessions where !session.shares.isEmpty {
                guard let ledgerName = session.shareLedgerName,
                      let publicationRoot = session.shares.first?.directory else {
                    failedPhases.insert(.share)
                    continue
                }
                do {
                    try layout.validatePathAuthority()
                    try session.sessionDirectory?.validatePathIdentity()
                    try await shareReconciler(
                        session.shares,
                        publicationRoot,
                        layout.stateDirectory.url.appendingPathComponent(ledgerName)
                    )
                    try layout.validatePathAuthority()
                    try session.sessionDirectory?.validatePathIdentity()
                } catch {
                    failedPhases.insert(.share)
                }
            }

            for session in snapshot.sessions {
                guard let serviceRecord = session.serviceRecord else { continue }
                do {
                    try await smbServiceController.reconcileOrphanedState(
                        serviceRecord.initialSnapshot
                    )
                } catch {
                    failedPhases.insert(.nativeService)
                }
            }

            if !snapshot.sessions.isEmpty {
                let publicationDirectories = snapshot.sessions.compactMap(\.sessionDirectory)
                let requiresRoleIdentity = snapshot.sessions.contains {
                    $0.serviceRecord != nil
                        || $0.verificationMountPoint != nil
                        || $0.verificationAttempt != nil
                        || $0.shares.contains(where: \.isActive)
                }
                do {
                    try layout.validatePathAuthority()
                    for directory in publicationDirectories {
                        try directory.validatePathIdentity()
                    }
                    try await credentialReconciler(
                        publicationDirectories.map(\.url),
                        requiresRoleIdentity
                    )
                    try layout.validatePathAuthority()
                    for directory in publicationDirectories {
                        try directory.validatePathIdentity()
                    }
                } catch {
                    failedPhases.insert(.credentialAndACL)
                }
            }

            guard failedPhases.isEmpty else {
                if unidentifiedWorkerRequiresMacRestart {
                    throw WindowsSMBStartupRecoveryFailure.unidentifiedWorkerRequiresMacRestart
                }
                if failedPhases.contains(.verificationWorker) {
                    throw WindowsSMBStartupRecoveryFailure.verificationWorkerExitUnconfirmed
                }
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            try layout.removeRecoveredState(snapshot, verificationBootSessionID: bootSessionID)
            let remaining = try layout.scan()
            guard remaining.sessions.isEmpty,
                  remaining.ownerDirectories.isEmpty else {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            // An empty rescan is not sufficient evidence of durable removal:
            // an unlink can precede a failed parent fsync. Persist every
            // retained recovery container before admitting a new session.
            try layout.runtimeDirectory.synchronizeForDurability()
            try layout.stateDirectory.synchronizeForDurability()
            try layout.verificationDirectory.synchronizeForDurability()
            try layout.validatePathAuthority()
            startupReconciliationState = .ready
        } catch {
            startupReconciliationState = .blocked
            if let recovery = error as? WindowsSMBStartupRecoveryFailure {
                throw recovery
            }
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
    }

    public func beginPreparation(
        _ payload: DaemonWindowsSMBSessionPreparePayload,
        client: DaemonXPCClientIdentity,
        ownerDataRoot: URL
    ) async throws -> DaemonWindowsSMBVerificationChallenge {
        guard let owner = PrivilegedWindowsSMBSessionOwner(client),
              geteuid() == requiredEffectiveUserID,
              startupReconciliationState == .ready,
              sessions.isEmpty,
              pendingSessions.isEmpty,
              !preparationInFlight else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        let ownerUserID = client.effectiveUserIdentifier
        preparationInFlight = true
        defer { preparationInFlight = false }
        try payload.validate()
        let source = try validateSource(
            payload.sourceDirectory,
            ownerUserID: ownerUserID,
            ownerDataRoot: ownerDataRoot
        )
        let request = try payload.admissionRequest()
        let paths = try prepareRuntimeDirectories(
            sessionID: payload.sessionID,
            ownerUserID: ownerUserID
        )
        var shareManager: TemporarySMBShareManager?
        var provider: MacOSLocalWindowsSMBSessionAdmissionProvider?
        var admission: WindowsSMBSessionAdmission?
        do {
            let publicationSource: URL
            do {
                try paths.validatePathAuthority()
                Self.logger.notice("private APFS Windows SMB publication snapshot started")
                let snapshot = try await PrivilegedWindowsSMBPublicationSnapshot.create(
                    from: source,
                    at: paths.sessionRoot
                )
                try paths.validatePathAuthority()
                guard snapshot.root == paths.sessionRoot else {
                    throw PrivilegedWindowsSMBDirectoryFailure.pathReplaced
                }
                publicationSource = snapshot.root
                Self.logger.notice(
                    "private APFS Windows SMB publication snapshot ready entries=\(snapshot.entryCount, privacy: .public) bytes=\(snapshot.logicalByteCount, privacy: .public)"
                )
            } catch let cancellation as CancellationError {
                throw cancellation
            } catch let failure as PrivilegedWindowsSMBPublicationSnapshotFailure {
                Self.logger.error(
                    "private APFS Windows SMB publication snapshot failed stage=\(failure.stage.rawValue, privacy: .public) errno=\(failure.errnoCode ?? 0, privacy: .public)"
                )
                throw WindowsSMBPreparationFailure(stage: .publicationSnapshot)
            } catch {
                Self.logger.error("private APFS Windows SMB publication snapshot failed unexpectedly")
                throw WindowsSMBPreparationFailure(stage: .publicationSnapshot)
            }
            let components = try await BundledComponentLocator(
                thirdPartyRoot: thirdPartyRoot
            ).locateAndValidate()
            let executable = try Data(contentsOf: components.windowsSMBCredentialBootstrap)
            let executableHash = SHA256.hash(data: executable)
                .map { String(format: "%02x", $0) }
                .joined()
            let configuration = try WindowsSMBCredentialBrokerConfiguration(
                address: payload.serverAddress,
                port: payload.brokerPort,
                expectedClientBinding: payload.clientBinding,
                bootstrapExecutable: executable,
                bootstrapSHA256: executableHash,
                aclRoot: paths.sessionRoot
            )
            let localShareManager = try TemporarySMBShareManager(
                allowedRoot: publicationSource,
                ledgerURL: paths.ledgerURL,
                canMutateExternalShares: true
            )
            shareManager = localShareManager
            try paths.validatePathAuthority()
            _ = try await localShareManager.adoptReservation(
                named: payload.shareName,
                directory: publicationSource
            )
            let localProvider = MacOSLocalWindowsSMBSessionAdmissionProvider(
                configuration: configuration,
                verificationWorkerExecutable: verificationMounterExecutable,
                verificationJournal: paths
            )
            provider = localProvider
            let admitted = try await localProvider.admit(request)
            admission = admitted
            do {
                try paths.validatePathAuthority()
                _ = try await localShareManager.activateShare(named: payload.shareName)
            } catch {
                throw WindowsSMBPreparationFailure(stage: .shareActivation)
            }
            try await smbServiceController.acquire(
                sessionID: payload.sessionID,
                serverAddress: payload.serverAddress,
                persistInitialSnapshot: { snapshot in
                    let record = try PrivilegedWindowsSMBServiceRecoveryRecord(
                        sessionID: payload.sessionID,
                        ownerUserID: ownerUserID,
                        initialSnapshot: snapshot
                    )
                    try paths.persistServiceRecovery(record)
                }
            )
            let workerExecutable = verificationMounterExecutable
            let readiness = WindowsSMBReadinessPolicy(
                budget: PrivilegedWindowsSMBTiming.verificationReadinessBudget,
                maximumAttemptDuration: PrivilegedWindowsSMBTiming.verificationAttemptTimeout
            )
            let challenge = try await readiness.verify(
                validateAuthority: {
                    try Task.checkCancellation()
                    guard admitted.expiresAt > Date() else {
                        throw WindowsSMBSessionAdmissionFailure.providerUnavailable
                    }
                    try paths.validatePathAuthority()
                },
                observe: { event in
                    switch event {
                    case .attempt(let number, let elapsed, let timeout):
                        Self.logger.notice(
                            "protected SMB verification attempt=\(number, privacy: .public) elapsed=\(String(describing: elapsed), privacy: .public) timeout=\(String(describing: timeout), privacy: .public)"
                        )
                    case .retry(let number, let elapsed, let retry):
                        Self.logger.notice(
                            "protected SMB verification retry after confirmed worker/mount cleanup attempt=\(number, privacy: .public) elapsed=\(String(describing: elapsed), privacy: .public) cause=\(retry.cause.rawValue, privacy: .public) nativeStatus=\(retry.nativeStatus, privacy: .public)"
                        )
                    case .verified(let number, let elapsed):
                        Self.logger.notice(
                            "protected SMB mount challenge ready attempt=\(number, privacy: .public) elapsed=\(String(describing: elapsed), privacy: .public) appContentProof=pending"
                        )
                    }
                },
                attempt: { timeout in
                    try await localProvider.beginAppAttributedVerification(
                        admitted,
                        ownerUserID: ownerUserID,
                        mounterExecutable: workerExecutable,
                        attemptTimeout: timeout
                    )
                }
            )
            try paths.validatePathAuthority()
            let lifecycleToken = Self.makeLifecycleToken()
            let serviceController = smbServiceController
            let session = OwnedSession(
                lifecycleToken: lifecycleToken,
                owner: owner,
                admission: admitted,
                operations: SessionOperations(
                    validatePathAuthority: {
                        try paths.validatePathAuthority()
                    },
                    completeVerification: { proof in
                        try await localProvider.completeAppAttributedVerification(
                            admitted,
                            proof: proof
                        )
                    },
                    createCredentialHandoff: {
                        try await localProvider.createCredentialHandoff(for: admitted)
                    },
                    cancelVerification: {
                        try await localProvider.cancelAppAttributedVerification(for: admitted)
                    },
                    removeShare: {
                        try await localShareManager.removeShare(named: admitted.shareName)
                    },
                    releaseService: {
                        try await serviceController.release(sessionID: admitted.sessionID)
                    },
                    revokeCredential: {
                        try await localProvider.revoke(admitted)
                    },
                    removeServiceRecovery: {
                        try paths.removeServiceRecoveryIfPresent()
                    },
                    cleanRuntime: {
                        try paths.clean()
                    }
                )
            )
            pendingSessions[payload.sessionID] = session
            scheduleExpiry(
                sessionID: payload.sessionID,
                lifecycleToken: lifecycleToken,
                expiresAt: challenge.expiresAt
            )
            return challenge
        } catch let preparationError {
            var cleanupFailed = false
            if let admission, let provider {
                do { try await provider.cancelAppAttributedVerification(for: admission) }
                catch { cleanupFailed = true }
            }
            if let shareManager {
                do { try await shareManager.removeShare(named: payload.shareName) }
                catch { cleanupFailed = true }
            }
            // `release` is intentionally unconditional. If acquisition failed
            // while restoring launchd state, this idempotent retry completes
            // that cleanup without disturbing another session's active lease.
            do {
                try await smbServiceController.release(sessionID: payload.sessionID)
                try paths.removeServiceRecoveryIfPresent()
            } catch {
                cleanupFailed = true
            }
            // Stop native smbd before rotating away the one-transaction
            // credential so no cached authenticated session can retain it.
            if let admission, let provider {
                do { try await provider.revoke(admission) }
                catch { cleanupFailed = true }
            }
            if !cleanupFailed {
                do { try paths.clean() }
                catch { cleanupFailed = true }
            }
            if cleanupFailed {
                startupReconciliationState = .blocked
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            throw preparationError
        }
    }

    public func completePreparation(
        _ payload: DaemonWindowsSMBSessionCompletePayload,
        client: DaemonXPCClientIdentity
    ) async throws -> DaemonWindowsSMBSessionPreparation {
        try payload.validate()
        guard let session = pendingSessions[payload.admission.sessionID],
              session.owner.matches(client),
              session.admission == payload.admission else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }

        do {
            try requireCurrentPendingSession(session)
            try session.operations.validatePathAuthority()
            try requireCurrentPendingSession(session)
            try await session.operations.completeVerification(payload.proof)
            try requireCurrentPendingSession(session)
            let handoff = try await session.operations.createCredentialHandoff()
            try requireCurrentPendingSession(session)
            let result = try DaemonWindowsSMBSessionPreparation(
                admission: payload.admission,
                credentialHandoff: handoff
            )
            try promotePendingSession(session)
            return result
        } catch {
            do {
                try await clean(sessionID: payload.admission.sessionID, session: session)
            } catch {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            throw error
        }
    }

    public func revoke(
        _ payload: DaemonWindowsSMBSessionRevokePayload,
        client: DaemonXPCClientIdentity
    ) async throws {
        try payload.validate()
        guard let session = sessions[payload.admission.sessionID]
                ?? pendingSessions[payload.admission.sessionID] else {
            guard startupReconciliationState == .ready else {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            // Absence is idempotent only after durable startup reconciliation
            // has proved that no crash marker can still own an orphan.
            return
        }
        guard session.owner.matches(client),
              session.admission == payload.admission else {
            // Never report a successful revoke while a differently owned or
            // differently admitted resource still exists for this session ID.
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        try await clean(sessionID: payload.admission.sessionID, session: session)
    }

    public func stopAll(ownerClient: DaemonXPCClientIdentity) async {
        guard let owner = PrivilegedWindowsSMBSessionOwner(ownerClient) else { return }
        await stopSessions { $0.owner == owner }
    }

    public func stopAll() async {
        await stopSessions { _ in true }
    }

    private func stopSessions(
        matching predicate: (OwnedSession) -> Bool
    ) async {
        let allSessions = pendingSessions.merging(sessions) { pending, _ in pending }
        let targets = allSessions
            .filter { predicate($0.value) }
            .sorted { $0.key.uuidString < $1.key.uuidString }
        for (sessionID, session) in targets {
            try? await clean(sessionID: sessionID, session: session)
        }
    }

    private func clean(
        sessionID: UUID,
        session: OwnedSession,
        onRegistered: @escaping @Sendable () -> Void = {}
    ) async throws {
        guard let operation = registerCleanupOperation(
            for: sessionID,
            session: session
        ) else {
            return
        }
        // Registration happens before this method's first suspension. The
        // unstructured task inherits this actor (but is not a cancellation
        // child of the caller), so mutable directory handles remain isolated.
        onRegistered()
        if expiryTasks[sessionID]?.lifecycleToken == session.lifecycleToken {
            expiryTasks.removeValue(forKey: sessionID)?.task.cancel()
        }

        do {
            try await operation.task.value
        } catch {
            if retireCleanupOperation(operation, for: sessionID) {
                startupReconciliationState = .blocked
            }
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }

        guard retireCleanupOperation(operation, for: sessionID),
              removeCurrentSession(session, for: sessionID) else {
            return
        }
        startupReconciliationState = .ready
    }

    private func registerCleanupOperation(
        for sessionID: UUID,
        session: OwnedSession
    ) -> CleanupOperation? {
        guard currentSession(
            for: sessionID,
            lifecycleToken: session.lifecycleToken
        ) != nil else {
            return nil
        }
        if let existing = cleanupOperations[sessionID] {
            guard existing.lifecycleToken == session.lifecycleToken else {
                return nil
            }
            return existing
        }
        let operationID = UUID()
        let registered = CleanupOperation(
            id: operationID,
            lifecycleToken: session.lifecycleToken,
            task: Task {
                try await self.performCleanup(
                    sessionID: sessionID,
                    session: session,
                    operationID: operationID
                )
            }
        )
        cleanupOperations[sessionID] = registered
        return registered
    }

    @discardableResult
    private func retireCleanupOperation(
        _ operation: CleanupOperation,
        for sessionID: UUID
    ) -> Bool {
        guard cleanupOperations[sessionID]?.id == operation.id,
              cleanupOperations[sessionID]?.lifecycleToken == operation.lifecycleToken else {
            return false
        }
        cleanupOperations.removeValue(forKey: sessionID)
        return true
    }

    private func performCleanup(
        sessionID: UUID,
        session: OwnedSession,
        operationID: UUID
    ) async throws {
        var failed = false
        guard isCurrentCleanupOperation(
            sessionID: sessionID,
            lifecycleToken: session.lifecycleToken,
            operationID: operationID
        ) else {
            return
        }
        do { try await session.operations.cancelVerification() }
        catch { failed = true }
        guard isCurrentCleanupOperation(
            sessionID: sessionID,
            lifecycleToken: session.lifecycleToken,
            operationID: operationID
        ) else {
            return
        }
        do { try await session.operations.removeShare() }
        catch { failed = true }
        guard isCurrentCleanupOperation(
            sessionID: sessionID,
            lifecycleToken: session.lifecycleToken,
            operationID: operationID
        ) else {
            return
        }
        do { try await session.operations.releaseService() }
        catch { failed = true }
        guard isCurrentCleanupOperation(
            sessionID: sessionID,
            lifecycleToken: session.lifecycleToken,
            operationID: operationID
        ) else {
            return
        }
        do { try await session.operations.revokeCredential() }
        catch { failed = true }
        if !failed {
            guard isCurrentCleanupOperation(
                sessionID: sessionID,
                lifecycleToken: session.lifecycleToken,
                operationID: operationID
            ) else {
                return
            }
            do { try session.operations.removeServiceRecovery() }
            catch { failed = true }
        }
        if !failed {
            guard isCurrentCleanupOperation(
                sessionID: sessionID,
                lifecycleToken: session.lifecycleToken,
                operationID: operationID
            ) else {
                return
            }
            do { try session.operations.cleanRuntime() }
            catch { failed = true }
        }
        guard !failed else { throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete }
    }

    private func isCurrentCleanupOperation(
        sessionID: UUID,
        lifecycleToken: UUID,
        operationID: UUID
    ) -> Bool {
        cleanupOperations[sessionID]?.id == operationID
            && cleanupOperations[sessionID]?.lifecycleToken == lifecycleToken
            && currentSession(for: sessionID, lifecycleToken: lifecycleToken) != nil
    }

    private func currentSession(
        for sessionID: UUID,
        lifecycleToken: UUID
    ) -> OwnedSession? {
        switch (pendingSessions[sessionID], sessions[sessionID]) {
        case let (pending?, nil) where pending.lifecycleToken == lifecycleToken:
            return pending
        case let (nil, active?) where active.lifecycleToken == lifecycleToken:
            return active
        default:
            return nil
        }
    }

    private func requireCurrentPendingSession(_ session: OwnedSession) throws {
        guard startupReconciliationState == .ready,
              cleanupOperations[session.admission.sessionID] == nil,
              sessions[session.admission.sessionID] == nil,
              pendingSessions[session.admission.sessionID]?.lifecycleToken
                == session.lifecycleToken else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
    }

    private func promotePendingSession(_ session: OwnedSession) throws {
        try requireCurrentPendingSession(session)
        let sessionID = session.admission.sessionID
        pendingSessions.removeValue(forKey: sessionID)
        sessions[sessionID] = session
        scheduleExpiry(
            sessionID: sessionID,
            lifecycleToken: session.lifecycleToken,
            expiresAt: session.admission.expiresAt
        )
    }

    @discardableResult
    private func removeCurrentSession(
        _ session: OwnedSession,
        for sessionID: UUID
    ) -> Bool {
        guard currentSession(
            for: sessionID,
            lifecycleToken: session.lifecycleToken
        ) != nil else {
            return false
        }
        pendingSessions.removeValue(forKey: sessionID)
        sessions.removeValue(forKey: sessionID)
        return true
    }

#if DEBUG
    func installSessionForTesting(
        admission: WindowsSMBSessionAdmission,
        client: DaemonXPCClientIdentity,
        lifecycleToken: UUID = UUID(),
        location: TestingSessionLocation,
        operations: TestingSessionOperations
    ) throws {
        guard let owner = PrivilegedWindowsSMBSessionOwner(client),
              lifecycleToken != PXECoreContractIdentifiers.zeroUUID else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        try admission.validate()
        let session = OwnedSession(
            lifecycleToken: lifecycleToken,
            owner: owner,
            admission: admission,
            operations: SessionOperations(
                validatePathAuthority: operations.validatePathAuthority,
                completeVerification: operations.completeVerification,
                createCredentialHandoff: operations.createCredentialHandoff,
                cancelVerification: operations.cancelVerification,
                removeShare: operations.removeShare,
                releaseService: operations.releaseService,
                revokeCredential: operations.revokeCredential,
                removeServiceRecovery: operations.removeServiceRecovery,
                cleanRuntime: operations.cleanRuntime
            )
        )
        switch location {
        case .pending:
            pendingSessions[admission.sessionID] = session
            sessions.removeValue(forKey: admission.sessionID)
        case .active:
            sessions[admission.sessionID] = session
            pendingSessions.removeValue(forKey: admission.sessionID)
        }
        startupReconciliationState = .ready
    }

    func cleanupActionForTesting(
        sessionID: UUID,
        lifecycleToken: UUID
    ) -> (@Sendable () async throws -> Void)? {
        guard let session = currentSession(
            for: sessionID,
            lifecycleToken: lifecycleToken
        ) else {
            return nil
        }
        return { [self] in
            try await self.clean(sessionID: sessionID, session: session)
        }
    }

    func cleanSessionForTesting(
        sessionID: UUID,
        lifecycleToken: UUID,
        onRegistered: @escaping @Sendable () -> Void = {}
    ) async throws {
        guard let session = currentSession(
            for: sessionID,
            lifecycleToken: lifecycleToken
        ) else {
            return
        }
        try await clean(
            sessionID: sessionID,
            session: session,
            onRegistered: onRegistered
        )
    }

    func lifecycleTokenForTesting(sessionID: UUID) -> UUID? {
        switch (pendingSessions[sessionID], sessions[sessionID]) {
        case let (pending?, nil):
            return pending.lifecycleToken
        case let (nil, active?):
            return active.lifecycleToken
        default:
            return nil
        }
    }

    func isPendingForTesting(sessionID: UUID, lifecycleToken: UUID) -> Bool {
        pendingSessions[sessionID]?.lifecycleToken == lifecycleToken
            && sessions[sessionID] == nil
    }
#endif

    private func scheduleExpiry(
        sessionID: UUID,
        lifecycleToken: UUID,
        expiresAt: Date
    ) {
        expiryTasks.removeValue(forKey: sessionID)?.task.cancel()
        let delay = max(0, expiresAt.timeIntervalSinceNow)
        let task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            await self.expire(sessionID: sessionID, lifecycleToken: lifecycleToken)
        }
        expiryTasks[sessionID] = ExpiryOperation(
            lifecycleToken: lifecycleToken,
            task: task
        )
    }

    private func expire(sessionID: UUID, lifecycleToken: UUID) async {
        guard let session = currentSession(
            for: sessionID,
            lifecycleToken: lifecycleToken
        ) else {
            return
        }
        try? await clean(sessionID: sessionID, session: session)
    }

    private func validateSource(
        _ source: URL,
        ownerUserID: UInt32,
        ownerDataRoot: URL
    ) throws -> URL {
        let standardizedDataRoot = ownerDataRoot.standardizedFileURL
        let canonicalDataRoot = standardizedDataRoot.resolvingSymlinksInPath()
        guard standardizedDataRoot.path == canonicalDataRoot.path else {
            throw ServiceError.unsafePath("The Windows SMB managed-data root must not traverse a symbolic link.")
        }
        let allowedRoot = canonicalDataRoot
            .appendingPathComponent("Library/WindowsSessions/Mounts", isDirectory: true)
            .standardizedFileURL
            .resolvingSymlinksInPath()
        let standardizedSource = source.standardizedFileURL
        let canonical = standardizedSource.resolvingSymlinksInPath()
        var allowedRootMetadata = stat()
        var sourceMetadata = stat()
        var filesystem = statfs()
        guard lstat(allowedRoot.path, &allowedRootMetadata) == 0,
              lstat(standardizedSource.path, &sourceMetadata) == 0,
              statfs(standardizedSource.path, &filesystem) == 0 else {
            throw ServiceError.unsafePath("The Windows SMB source is not the caller's exact read-only managed ISO mount.")
        }

        var mountedAtBuffer = filesystem.f_mntonname
        var mountedFromBuffer = filesystem.f_mntfromname
        var filesystemTypeBuffer = filesystem.f_fstypename
        let mountedAtCapacity = MemoryLayout.size(ofValue: mountedAtBuffer)
        let mountedFromCapacity = MemoryLayout.size(ofValue: mountedFromBuffer)
        let filesystemTypeCapacity = MemoryLayout.size(ofValue: filesystemTypeBuffer)
        let mountedAt = withUnsafePointer(to: &mountedAtBuffer) { pointer in
            pointer.withMemoryRebound(
                to: CChar.self,
                capacity: mountedAtCapacity
            ) { String(cString: $0) }
        }
        let mountedFrom = withUnsafePointer(to: &mountedFromBuffer) { pointer in
            pointer.withMemoryRebound(
                to: CChar.self,
                capacity: mountedFromCapacity
            ) { String(cString: $0) }
        }
        let filesystemType = withUnsafePointer(to: &filesystemTypeBuffer) { pointer in
            pointer.withMemoryRebound(
                to: CChar.self,
                capacity: filesystemTypeCapacity
            ) { String(cString: $0) }
        }
        guard PrivilegedWindowsSMBSourceValidation.permits(
            sourcePath: standardizedSource.path,
            canonicalSourcePath: canonical.path,
            allowedRootPath: allowedRoot.path,
            allowedRootOwner: allowedRootMetadata.st_uid,
            allowedRootMode: allowedRootMetadata.st_mode,
            sourceMode: sourceMetadata.st_mode,
            filesystemFlags: filesystem.f_flags,
            mountedAt: mountedAt,
            mountedFrom: mountedFrom,
            filesystemType: filesystemType,
            ownerUserID: ownerUserID
        ) else {
            throw ServiceError.unsafePath("The Windows SMB source is not the caller's exact hardened read-only managed ISO mount.")
        }
        return canonical
    }

    private func prepareRuntimeDirectories(
        sessionID: UUID,
        ownerUserID: UInt32
    ) throws -> PrivilegedWindowsSMBRuntimeDirectories {
        do {
            return try PrivilegedWindowsSMBDirectoryAuthority.prepareRuntimeDirectories(
                sessionID: sessionID,
                ownerUserID: ownerUserID
            )
        } catch PrivilegedWindowsSMBDirectoryFailure.conflict {
            throw WindowsSMBSessionAdmissionFailure.clientConflict
        } catch {
            throw ServiceError.unsafePath(
                "The privileged Windows SMB runtime tree is not anchored beneath its exact root-owned boundary."
            )
        }
    }

}
