import CryptoKit
import Darwin
import Foundation
import OSLog
import PXECore

enum PrivilegedWindowsSMBTiming {
    /// macOS publishes a newly registered share and refreshes account/ACL
    /// authorization asynchronously. Keep that exact protected share alive
    /// before the helper's first authenticated NetFS verification mount.
    static let shareActivationStabilizationSeconds = 90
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
typealias PrivilegedWindowsSMBVerificationMountReconciler = @Sendable (
    _ mountPoint: URL,
    _ ownerUserID: UInt32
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

    private struct OwnedSession: Sendable {
        let owner: PrivilegedWindowsSMBSessionOwner
        let provider: MacOSLocalWindowsSMBSessionAdmissionProvider
        let shareManager: TemporarySMBShareManager
        let admission: WindowsSMBSessionAdmission
        let runtimeDirectories: PrivilegedWindowsSMBRuntimeDirectories
    }

    private enum StartupRecoveryFailurePhase: Hashable {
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
    private var pendingSessions: [UUID: OwnedSession] = [:]
    private var sessions: [UUID: OwnedSession] = [:]
    private var expiryTasks: [UUID: Task<Void, Never>] = [:]
    private var preparationInFlight = false
    private var reconciliationInFlight = false
    private var startupReconciliationState: PrivilegedWindowsSMBStartupReconciliationState =
        .unreconciled

    public init(
        thirdPartyRoot: URL,
        verificationMounterExecutable: URL
    ) {
        self.thirdPartyRoot = thirdPartyRoot.standardizedFileURL
        self.verificationMounterExecutable = verificationMounterExecutable.standardizedFileURL
        self.smbServiceController = MacOSSMBServiceController()
        self.requiredEffectiveUserID = 0
        self.recoveryLayoutProvider = { try PrivilegedWindowsSMBRecoveryLayout.openSystem() }
        self.verificationMountReconciler = { mountPoint, ownerUserID in
            try await MacOSSMBVerificationMountDetacher(
                runner: FoundationCommandRunner()
            ).detach(mountPoint, ownerUserID: ownerUserID)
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
        self.thirdPartyRoot = thirdPartyRoot.standardizedFileURL
        self.verificationMounterExecutable = verificationMounterExecutable.standardizedFileURL
        self.smbServiceController = smbServiceController
        self.requiredEffectiveUserID = 0
        self.recoveryLayoutProvider = { try PrivilegedWindowsSMBRecoveryLayout.openSystem() }
        self.verificationMountReconciler = { mountPoint, ownerUserID in
            try await MacOSSMBVerificationMountDetacher(
                runner: FoundationCommandRunner()
            ).detach(mountPoint, ownerUserID: ownerUserID)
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
        credentialReconciler: @escaping PrivilegedWindowsSMBCredentialReconciler
    ) {
        self.thirdPartyRoot = thirdPartyRoot.standardizedFileURL
        self.verificationMounterExecutable = verificationMounterExecutable.standardizedFileURL
        self.smbServiceController = smbServiceController
        self.requiredEffectiveUserID = requiredEffectiveUserID
        self.recoveryLayoutProvider = recoveryLayoutProvider
        self.verificationMountReconciler = verificationMountReconciler
        self.shareReconciler = shareReconciler
        self.credentialReconciler = credentialReconciler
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

            for session in snapshot.sessions {
                guard let mountPoint = session.verificationMountPoint else { continue }
                guard let ownerUserID = session.ownerUserID else {
                    failedPhases.insert(.verificationMount)
                    continue
                }
                do {
                    try layout.validatePathAuthority()
                    try await verificationMountReconciler(mountPoint, ownerUserID)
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
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            try layout.removeRecoveredState(snapshot)
            let remaining = try layout.scan()
            guard remaining.sessions.isEmpty,
                  remaining.ownerDirectories.isEmpty else {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            startupReconciliationState = .ready
        } catch {
            startupReconciliationState = .blocked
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
                configuration: configuration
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
            Self.logger.notice(
                "APFS snapshot SMB share stabilization started seconds=\(PrivilegedWindowsSMBTiming.shareActivationStabilizationSeconds, privacy: .public)"
            )
            try await Task.sleep(
                for: .seconds(PrivilegedWindowsSMBTiming.shareActivationStabilizationSeconds)
            )
            Self.logger.notice("APFS snapshot SMB share stabilization completed")
            let challenge = try await localProvider.beginAppAttributedVerification(
                admitted,
                ownerUserID: ownerUserID,
                mounterExecutable: verificationMounterExecutable
            )
            try paths.validatePathAuthority()
            pendingSessions[payload.sessionID] = OwnedSession(
                owner: owner,
                provider: localProvider,
                shareManager: localShareManager,
                admission: admitted,
                runtimeDirectories: paths
            )
            scheduleExpiry(sessionID: payload.sessionID, expiresAt: challenge.expiresAt)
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
            try session.runtimeDirectories.validatePathAuthority()
            try await session.provider.completeAppAttributedVerification(
                payload.admission,
                proof: payload.proof
            )
            let handoff = try await session.provider.createCredentialHandoff(
                for: payload.admission
            )
            let result = try DaemonWindowsSMBSessionPreparation(
                admission: payload.admission,
                credentialHandoff: handoff
            )
            pendingSessions.removeValue(forKey: payload.admission.sessionID)
            sessions[payload.admission.sessionID] = session
            scheduleExpiry(
                sessionID: payload.admission.sessionID,
                expiresAt: payload.admission.expiresAt
            )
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

    private func clean(sessionID: UUID, session: OwnedSession) async throws {
        expiryTasks.removeValue(forKey: sessionID)?.cancel()
        var failed = false
        do { try await session.provider.cancelAppAttributedVerification(for: session.admission) }
        catch { failed = true }
        do { try await session.shareManager.removeShare(named: session.admission.shareName) }
        catch { failed = true }
        do { try await smbServiceController.release(sessionID: sessionID) }
        catch { failed = true }
        do { try await session.provider.revoke(session.admission) }
        catch { failed = true }
        if !failed {
            do { try session.runtimeDirectories.removeServiceRecoveryIfPresent() }
            catch { failed = true }
        }
        if !failed {
            do { try session.runtimeDirectories.clean() }
            catch { failed = true }
        }
        if !failed {
            pendingSessions.removeValue(forKey: sessionID)
            sessions.removeValue(forKey: sessionID)
            startupReconciliationState = .ready
        } else {
            startupReconciliationState = .blocked
        }
        guard !failed else { throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete }
    }

    private func scheduleExpiry(sessionID: UUID, expiresAt: Date) {
        expiryTasks.removeValue(forKey: sessionID)?.cancel()
        let delay = max(0, expiresAt.timeIntervalSinceNow)
        expiryTasks[sessionID] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            await self.expire(sessionID: sessionID)
        }
    }

    private func expire(sessionID: UUID) async {
        guard let session = pendingSessions[sessionID] ?? sessions[sessionID] else { return }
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
