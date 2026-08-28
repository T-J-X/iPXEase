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
        let ownerUserID: UInt32
        let provider: MacOSLocalWindowsSMBSessionAdmissionProvider
        let shareManager: TemporarySMBShareManager
        let admission: WindowsSMBSessionAdmission
        let runtimeRoot: URL
        let ledgerURL: URL
    }

    private let thirdPartyRoot: URL
    private let verificationMounterExecutable: URL
    private let smbServiceController: any WindowsSMBServiceControlling
    private let runtimeRoot = URL(
        fileURLWithPath: "/Users/Shared/PXEase/WindowsSMB",
        isDirectory: true
    )
    private var pendingSessions: [UUID: OwnedSession] = [:]
    private var sessions: [UUID: OwnedSession] = [:]
    private var expiryTasks: [UUID: Task<Void, Never>] = [:]
    private var preparationInFlight = false

    public init(
        thirdPartyRoot: URL,
        verificationMounterExecutable: URL
    ) {
        self.thirdPartyRoot = thirdPartyRoot.standardizedFileURL
        self.verificationMounterExecutable = verificationMounterExecutable.standardizedFileURL
        self.smbServiceController = MacOSSMBServiceController()
    }

    init(
        thirdPartyRoot: URL,
        verificationMounterExecutable: URL,
        smbServiceController: any WindowsSMBServiceControlling
    ) {
        self.thirdPartyRoot = thirdPartyRoot.standardizedFileURL
        self.verificationMounterExecutable = verificationMounterExecutable.standardizedFileURL
        self.smbServiceController = smbServiceController
    }

    public func beginPreparation(
        _ payload: DaemonWindowsSMBSessionPreparePayload,
        ownerUserID: UInt32,
        ownerDataRoot: URL
    ) async throws -> DaemonWindowsSMBVerificationChallenge {
        guard geteuid() == 0,
              ownerUserID > 0,
              sessions.isEmpty,
              pendingSessions.isEmpty,
              !preparationInFlight else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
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
                Self.logger.notice("private APFS Windows SMB publication snapshot started")
                let snapshot = try await PrivilegedWindowsSMBPublicationSnapshot.create(
                    from: source,
                    at: paths.sessionRoot
                )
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
                _ = try await localShareManager.activateShare(named: payload.shareName)
            } catch {
                throw WindowsSMBPreparationFailure(stage: .shareActivation)
            }
            try await smbServiceController.acquire(
                sessionID: payload.sessionID,
                serverAddress: payload.serverAddress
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
            pendingSessions[payload.sessionID] = OwnedSession(
                ownerUserID: ownerUserID,
                provider: localProvider,
                shareManager: localShareManager,
                admission: admitted,
                runtimeRoot: paths.sessionRoot,
                ledgerURL: paths.ledgerURL
            )
            scheduleExpiry(sessionID: payload.sessionID, expiresAt: challenge.expiresAt)
            return challenge
        } catch {
            if let admission, let provider {
                try? await provider.cancelAppAttributedVerification(for: admission)
            }
            if let shareManager { try? await shareManager.removeShare(named: payload.shareName) }
            // `release` is intentionally unconditional. If acquisition failed
            // while restoring launchd state, this idempotent retry completes
            // that cleanup without disturbing another session's active lease.
            try? await smbServiceController.release(sessionID: payload.sessionID)
            // Stop native smbd before rotating away the one-transaction
            // credential so no cached authenticated session can retain it.
            if let admission, let provider { try? await provider.revoke(admission) }
            try? FileManager.default.removeItem(at: paths.sessionRoot)
            try? FileManager.default.removeItem(at: paths.ledgerURL)
            throw error
        }
    }

    public func completePreparation(
        _ payload: DaemonWindowsSMBSessionCompletePayload,
        ownerUserID: UInt32
    ) async throws -> DaemonWindowsSMBSessionPreparation {
        try payload.validate()
        guard let session = pendingSessions[payload.admission.sessionID],
              session.ownerUserID == ownerUserID,
              session.admission == payload.admission else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }

        do {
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
        ownerUserID: UInt32
    ) async throws {
        try payload.validate()
        guard let session = sessions[payload.admission.sessionID]
                ?? pendingSessions[payload.admission.sessionID],
              session.ownerUserID == ownerUserID,
              session.admission == payload.admission else {
            // An absent exact session is idempotently clean. Never adopt or
            // delete a differently owned share/account from caller input.
            return
        }
        try await clean(sessionID: payload.admission.sessionID, session: session)
    }

    public func stopAll(ownerUserID: UInt32? = nil) async {
        let allSessions = pendingSessions.merging(sessions) { pending, _ in pending }
        let targets = allSessions
            .filter { ownerUserID == nil || $0.value.ownerUserID == ownerUserID }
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
        do {
            if FileManager.default.fileExists(atPath: session.runtimeRoot.path) {
                try FileManager.default.removeItem(at: session.runtimeRoot)
            }
            if FileManager.default.fileExists(atPath: session.ledgerURL.path) {
                try FileManager.default.removeItem(at: session.ledgerURL)
            }
        } catch { failed = true }
        if !failed {
            pendingSessions.removeValue(forKey: sessionID)
            sessions.removeValue(forKey: sessionID)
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
    ) throws -> (sessionRoot: URL, ledgerURL: URL) {
        try secureDirectory(runtimeRoot, permissions: 0o711)
        let ownerRoot = runtimeRoot.appendingPathComponent(String(ownerUserID), isDirectory: true)
        try secureDirectory(ownerRoot, permissions: 0o711)
        let stateRoot = runtimeRoot.appendingPathComponent(".state", isDirectory: true)
        try secureDirectory(stateRoot, permissions: 0o700)
        let sessionRoot = ownerRoot.appendingPathComponent(sessionID.uuidString, isDirectory: true)
        guard !FileManager.default.fileExists(atPath: sessionRoot.path) else {
            throw WindowsSMBSessionAdmissionFailure.clientConflict
        }
        try FileManager.default.createDirectory(
            at: sessionRoot,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        return (
            sessionRoot,
            stateRoot.appendingPathComponent("\(sessionID.uuidString).json")
        )
    }

    private func secureDirectory(_ url: URL, permissions: Int) throws {
        var metadata = stat()
        if lstat(url.path, &metadata) == 0 {
            guard metadata.st_mode & S_IFMT == S_IFDIR, metadata.st_uid == 0 else {
                throw ServiceError.unsafePath("The privileged Windows SMB runtime root is unsafe.")
            }
        } else {
            guard errno == ENOENT else {
                throw ServiceError.invalidConfiguration("The privileged Windows SMB runtime root cannot be inspected.")
            }
            try FileManager.default.createDirectory(
                at: url,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: permissions]
            )
        }
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
    }

}
