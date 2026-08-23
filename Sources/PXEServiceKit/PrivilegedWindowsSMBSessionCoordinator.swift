import CryptoKit
import Darwin
import Foundation
import PXECore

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
    private struct ActiveSession: Sendable {
        let ownerUserID: UInt32
        let provider: MacOSLocalWindowsSMBSessionAdmissionProvider
        let shareManager: TemporarySMBShareManager
        let admission: WindowsSMBSessionAdmission
        let stagingRoot: URL
        let ledgerURL: URL
    }

    private let thirdPartyRoot: URL
    private let runtimeRoot = URL(
        fileURLWithPath: "/private/var/run/PXEase/WindowsSMB",
        isDirectory: true
    )
    private var sessions: [UUID: ActiveSession] = [:]
    private var expiryTasks: [UUID: Task<Void, Never>] = [:]

    public init(thirdPartyRoot: URL) {
        self.thirdPartyRoot = thirdPartyRoot.standardizedFileURL
    }

    public func prepare(
        _ payload: DaemonWindowsSMBSessionPreparePayload,
        ownerUserID: UInt32,
        ownerDataRoot: URL
    ) async throws -> DaemonWindowsSMBSessionPreparation {
        guard geteuid() == 0, ownerUserID > 0, sessions[payload.sessionID] == nil else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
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
            try stageReadOnlyView(from: source, at: paths.sessionRoot)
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
                allowedRoot: paths.sessionRoot,
                ledgerURL: paths.ledgerURL,
                canMutateExternalShares: true
            )
            shareManager = localShareManager
            _ = try await localShareManager.adoptReservation(
                named: payload.shareName,
                directory: paths.sessionRoot
            )
            let localProvider = MacOSLocalWindowsSMBSessionAdmissionProvider(
                configuration: configuration
            )
            provider = localProvider
            let admitted = try await localProvider.admit(request)
            admission = admitted
            _ = try await localShareManager.activateShare(named: payload.shareName)
            try await localProvider.verifyActiveShare(admitted)
            let handoff = try await localProvider.createCredentialHandoff(for: admitted)
            let result = try DaemonWindowsSMBSessionPreparation(
                admission: admitted,
                credentialHandoff: handoff
            )
            sessions[payload.sessionID] = ActiveSession(
                ownerUserID: ownerUserID,
                provider: localProvider,
                shareManager: localShareManager,
                admission: admitted,
                stagingRoot: paths.sessionRoot,
                ledgerURL: paths.ledgerURL
            )
            scheduleExpiry(sessionID: payload.sessionID, expiresAt: payload.expiresAt)
            return result
        } catch {
            if let shareManager { try? await shareManager.removeShare(named: payload.shareName) }
            if let admission, let provider { try? await provider.revoke(admission) }
            try? FileManager.default.removeItem(at: paths.sessionRoot)
            try? FileManager.default.removeItem(at: paths.ledgerURL)
            throw error
        }
    }

    public func revoke(
        _ payload: DaemonWindowsSMBSessionRevokePayload,
        ownerUserID: UInt32
    ) async throws {
        try payload.validate()
        guard let session = sessions[payload.admission.sessionID],
              session.ownerUserID == ownerUserID,
              session.admission == payload.admission else {
            // An absent exact session is idempotently clean. Never adopt or
            // delete a differently owned share/account from caller input.
            return
        }
        try await clean(sessionID: payload.admission.sessionID, session: session)
    }

    public func stopAll(ownerUserID: UInt32? = nil) async {
        let targets = sessions
            .filter { ownerUserID == nil || $0.value.ownerUserID == ownerUserID }
            .sorted { $0.key.uuidString < $1.key.uuidString }
        for (sessionID, session) in targets {
            try? await clean(sessionID: sessionID, session: session)
        }
    }

    private func clean(sessionID: UUID, session: ActiveSession) async throws {
        expiryTasks.removeValue(forKey: sessionID)?.cancel()
        var failed = false
        do { try await session.shareManager.removeShare(named: session.admission.shareName) }
        catch { failed = true }
        do { try await session.provider.revoke(session.admission) }
        catch { failed = true }
        do {
            if FileManager.default.fileExists(atPath: session.stagingRoot.path) {
                try FileManager.default.removeItem(at: session.stagingRoot)
            }
            if FileManager.default.fileExists(atPath: session.ledgerURL.path) {
                try FileManager.default.removeItem(at: session.ledgerURL)
            }
        } catch { failed = true }
        if !failed { sessions.removeValue(forKey: sessionID) }
        guard !failed else { throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete }
    }

    private func scheduleExpiry(sessionID: UUID, expiresAt: Date) {
        let delay = max(0, expiresAt.timeIntervalSinceNow)
        expiryTasks[sessionID] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self,
                  let session = await self.sessions[sessionID] else { return }
            try? await self.clean(sessionID: sessionID, session: session)
        }
    }

    private func validateSource(
        _ source: URL,
        ownerUserID: UInt32,
        ownerDataRoot: URL
    ) throws -> URL {
        let canonicalDataRoot = ownerDataRoot.standardizedFileURL.resolvingSymlinksInPath()
        let allowedRoot = canonicalDataRoot
            .appendingPathComponent("Library/WindowsSessions/Mounts", isDirectory: true)
            .standardizedFileURL
            .resolvingSymlinksInPath()
        let canonical = source.standardizedFileURL.resolvingSymlinksInPath()
        let prefix = allowedRoot.path.hasSuffix("/") ? allowedRoot.path : allowedRoot.path + "/"
        var metadata = stat()
        var filesystem = statfs()
        guard canonical.path.hasPrefix(prefix),
              lstat(canonical.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == uid_t(ownerUserID),
              statfs(canonical.path, &filesystem) == 0,
              filesystem.f_flags & UInt32(MNT_RDONLY) != 0 else {
            throw ServiceError.unsafePath("The Windows SMB source is not the caller's exact read-only managed ISO mount.")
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

    private func stageReadOnlyView(from source: URL, at destination: URL) throws {
        let entries = try FileManager.default.contentsOfDirectory(
            at: source,
            includingPropertiesForKeys: nil,
            options: []
        )
        guard !entries.isEmpty, entries.count <= 512 else {
            throw ServiceError.invalidConfiguration("The Windows ISO root has an invalid bounded entry count.")
        }
        for entry in entries {
            let name = entry.lastPathComponent
            guard name != ".", name != "..", !name.contains("/") else {
                throw ServiceError.unsafePath("The Windows ISO contains an unsafe root entry.")
            }
            var metadata = stat()
            guard lstat(entry.path, &metadata) == 0,
                  metadata.st_mode & S_IFMT != S_IFLNK else {
                throw ServiceError.unsafePath("The Windows ISO contains an unexpected symbolic link.")
            }
            try FileManager.default.createSymbolicLink(
                at: destination.appendingPathComponent(name),
                withDestinationURL: entry
            )
        }
    }
}
