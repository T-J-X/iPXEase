import Foundation
import PXECore

public struct WindowsBootPublicationContext: Sendable, Equatable {
    public var imageID: UUID
    public var shareName: String
    public var admission: WindowsSMBSessionAdmission
    public var serverAddress: PXECore.IPv4Address
    public var createdAt: Date
    public var expiresAt: Date
    public var installScript: Data
    public var winpeshlConfiguration: Data

    public init(
        imageID: UUID,
        shareName: String,
        admission: WindowsSMBSessionAdmission,
        serverAddress: PXECore.IPv4Address,
        createdAt: Date,
        expiresAt: Date,
        installScript: Data,
        winpeshlConfiguration: Data
    ) {
        self.imageID = imageID
        self.shareName = shareName
        self.admission = admission
        self.serverAddress = serverAddress
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.installScript = installScript
        self.winpeshlConfiguration = winpeshlConfiguration
    }
}

/// Owns the complete lifetime of each Windows installer source capability:
/// exact managed ISO -> private read-only mount -> opaque authenticated,
/// encrypted/read-only SMB share -> deterministic WinPE startup files. The
/// credentialed session admission is intentionally fail-closed until a
/// target-compatible worker can provision and revoke one-time credentials;
/// service stop, lease expiry, and daemon restart retain bounded cleanup paths.
public actor WindowsInstallSessionManager {
    private struct ActiveSession: Sendable {
        var context: WindowsBootPublicationContext
        var mountedImage: MountedDiskImage
        var ledger: DiskImageMountLedger
        var shareRemoved: Bool
        var admissionRevoked: Bool
        var mountDetached: Bool
    }

    public static let defaultTimeToLive: TimeInterval = 12 * 60 * 60
    public static let maximumTimeToLive: TimeInterval = 24 * 60 * 60

    private let libraryRoot: URL
    private let imagesRoot: URL
    private let stateRoot: URL
    private let smb: TemporarySMBShareManager
    private let admissionProvider: any WindowsSMBSessionAdmissionProviding
    private let mounter: any DiskImageMounting
    private let timeToLive: TimeInterval
    private let now: @Sendable () -> Date
    private let qualifications: [WindowsMediaQualification]
    private var sessions: [UUID: ActiveSession] = [:]
    private var expiryTasks: [UUID: Task<Void, Never>] = [:]

    public init(
        libraryRoot: URL,
        stateRoot: URL,
        smb: TemporarySMBShareManager,
        mounter: (any DiskImageMounting)? = nil,
        admissionProvider: any WindowsSMBSessionAdmissionProviding = UnavailableWindowsSMBSessionAdmissionProvider(),
        timeToLive: TimeInterval = WindowsInstallSessionManager.defaultTimeToLive,
        now: @escaping @Sendable () -> Date = Date.init,
        qualifications: [WindowsMediaQualification] = WindowsMediaQualificationCatalog.builtIn
    ) throws {
        guard libraryRoot.isFileURL, stateRoot.isFileURL,
              (60...Self.maximumTimeToLive).contains(timeToLive) else {
            throw ServiceError.invalidConfiguration("The Windows install-session lifetime or root is invalid.")
        }
        self.libraryRoot = libraryRoot.standardizedFileURL
        self.imagesRoot = self.libraryRoot.appendingPathComponent("Images", isDirectory: true)
        self.stateRoot = stateRoot.standardizedFileURL
        self.smb = smb
        self.admissionProvider = admissionProvider
        self.timeToLive = timeToLive
        self.now = now
        self.qualifications = qualifications
        self.mounter = mounter ?? SystemDiskImageMounter(
            stagingRoot: self.libraryRoot.appendingPathComponent("WindowsSessions/Mounts", isDirectory: true)
        )
    }

    public func prepare(
        images: [ManagedBootImage],
        serverAddress: String
    ) async throws -> [UUID: WindowsBootPublicationContext] {
        guard sessions.isEmpty else {
            throw ServiceError.serviceAlreadyRunning
        }
        let address = try PXECore.IPv4Address(serverAddress)
        let windows = images
            .filter { image in
                image.state == .ready &&
                    (image.classification.family == .windows10 || image.classification.family == .windows11)
            }
            .sorted { $0.id.uuidString < $1.id.uuidString }
        guard windows.count <= 16 else {
            throw ServiceError.invalidConfiguration("At most 16 Windows install sessions may be prepared at once.")
        }
        do {
            for image in windows {
                try await prepare(image: image, serverAddress: address)
            }
        } catch {
            let preparationError = error
            do {
                try await stopAll()
            } catch let cleanupError {
                throw ServiceError.commandFailed(
                    executable: "Windows install-session preparation",
                    status: -1,
                    message: "Preparation failed: \(preparationError.localizedDescription). Cleanup failed: \(cleanupError.localizedDescription)"
                )
            }
            throw preparationError
        }
        return Dictionary(uniqueKeysWithValues: sessions.map { ($0.key, $0.value.context) })
    }

    public func activeContexts() -> [WindowsBootPublicationContext] {
        sessions.values.map(\.context).sorted { $0.imageID.uuidString < $1.imageID.uuidString }
    }

    public func prepareAdditional(
        image: ManagedBootImage,
        serverAddress: String
    ) async throws -> WindowsBootPublicationContext {
        if let existing = sessions[image.id]?.context { return existing }
        guard sessions.count < 16 else {
            throw ServiceError.invalidConfiguration("At most 16 Windows install sessions may be prepared at once.")
        }
        let address = try PXECore.IPv4Address(serverAddress)
        try await prepare(image: image, serverAddress: address)
        guard let context = sessions[image.id]?.context else {
            throw ServiceError.invalidConfiguration("The Windows install session was not retained after preparation.")
        }
        return context
    }

    public func stopAll() async throws {
        var failures: [String] = []
        for imageID in sessions.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
            do {
                try await stop(imageID: imageID)
            } catch {
                failures.append("\(imageID.uuidString): \(error.localizedDescription)")
            }
        }
        guard failures.isEmpty else {
            throw ServiceError.commandFailed(
                executable: "Windows install-session cleanup",
                status: -1,
                message: failures.joined(separator: " ")
            )
        }
    }

    public static func cleanUpOrphanedMounts(
        libraryRoot: URL,
        stateRoot: URL
    ) async throws {
        let ledgerRoot = stateRoot.appendingPathComponent("windows-mounts", isDirectory: true)
        guard FileManager.default.fileExists(atPath: ledgerRoot.path) else { return }
        let entries = try FileManager.default.contentsOfDirectory(
            at: ledgerRoot,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        guard entries.count <= 128 else {
            throw ServiceError.invalidConfiguration("The Windows mount-recovery ledger exceeds its bounded entry count.")
        }
        let imagesRoot = libraryRoot.appendingPathComponent("Images", isDirectory: true)
        for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard entry.pathExtension == "json",
                  UUID(uuidString: entry.deletingPathExtension().lastPathComponent) != nil else {
                throw ServiceError.invalidConfiguration("The Windows mount-recovery directory contains an unexpected entry.")
            }
            let ledger = try DiskImageMountLedger(ledgerURL: entry, allowedImagesRoot: imagesRoot)
            try await ledger.cleanOrphan()
        }
    }

    private func prepare(
        image: ManagedBootImage,
        serverAddress: PXECore.IPv4Address
    ) async throws {
        guard image.classification.windowsMedia != nil,
              image.classification.recipeID == "org.pxestudio.windows11.ltsc2024",
              let qualification = qualifications.first(where: {
                  $0.isoSHA256 == image.sha256 &&
                      $0.isoByteCount == image.byteCount &&
                      $0.metadata == image.classification.windowsMedia
              }) else {
            throw ServiceError.invalidConfiguration("Windows sessions require an exact bundled media qualification.")
        }
        let expectedFilename = image.id.uuidString + ".iso"
        guard let storedFilename = image.storedFilename,
              storedFilename == expectedFilename else {
            throw ServiceError.unsafePath("The qualified Windows ISO does not use its managed image identity.")
        }
        let imageURL = imagesRoot.appendingPathComponent(storedFilename)
        let ledgerRoot = stateRoot.appendingPathComponent("windows-mounts", isDirectory: true)
        try FileManager.default.createDirectory(
            at: ledgerRoot,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: ledgerRoot.path)
        let ledger = try DiskImageMountLedger(
            ledgerURL: ledgerRoot.appendingPathComponent("\(image.id.uuidString).json"),
            allowedImagesRoot: imagesRoot
        )
        try ledger.recordProvisional(imageURL: imageURL)
        let mounted: MountedDiskImage
        do {
            mounted = try await mounter.mountReadOnly(imageURL: imageURL)
        } catch {
            try? await ledger.cleanOrphan(awaitProvisionalAttachment: false)
            throw error
        }
        do {
            try ledger.recordAttached(imageURL: imageURL, mounted: mounted)
        } catch {
            let preparationError = error
            if let cleanupFailure = await rollbackMountedPreparation(mounted, ledger: ledger) {
                throw ServiceError.commandFailed(
                    executable: "Windows install-session preparation",
                    status: -1,
                    message: "Mount-ledger recording failed: \(preparationError.localizedDescription). "
                        + "Mount cleanup failed: \(cleanupFailure)"
                )
            }
            throw preparationError
        }
        do {
            try qualification.validateMountedLayout(at: mounted.mountPoint)
        } catch {
            let validationError = error
            if let cleanupFailure = await rollbackMountedPreparation(mounted, ledger: ledger) {
                throw ServiceError.commandFailed(
                    executable: "Windows install-session preparation",
                    status: -1,
                    message: "Mounted-media validation failed: \(validationError.localizedDescription). "
                        + "Mount cleanup failed: \(cleanupFailure)"
                )
            }
            throw validationError
        }

        let share: TemporarySMBShare
        do {
            share = try await smb.createShare(directory: mounted.mountPoint)
        } catch {
            let shareError = error
            if let cleanupFailure = await rollbackMountedPreparation(mounted, ledger: ledger) {
                throw ServiceError.commandFailed(
                    executable: "Windows install-session preparation",
                    status: -1,
                    message: "SMB creation failed: \(shareError.localizedDescription). "
                        + "Mount cleanup failed: \(cleanupFailure)"
                )
            }
            throw shareError
        }

        let createdAt = now()
        let requestedExpiry = createdAt.addingTimeInterval(timeToLive)
        let sessionID = UUID()
        let admission: WindowsSMBSessionAdmission
        do {
            admission = try await admissionProvider.admit(
                sessionID: sessionID,
                shareName: share.name,
                serverAddress: serverAddress,
                clientBinding: nil,
                expiresAt: requestedExpiry
            )
            guard admission.sessionID == sessionID,
                  admission.shareName == share.name,
                  admission.expiresAt > createdAt,
                  admission.expiresAt <= requestedExpiry else {
                throw ServiceError.invalidConfiguration(
                    "The SMB admission provider returned an unbound or overlong session admission."
                )
            }
        } catch {
            let admissionError = error
            var cleanupErrors: [String] = []
            do { try await smb.removeShare(named: share.name) } catch { cleanupErrors.append(error.localizedDescription) }
            if let cleanupFailure = await rollbackMountedPreparation(mounted, ledger: ledger) {
                cleanupErrors.append(cleanupFailure)
            }
            if cleanupErrors.isEmpty { throw admissionError }
            throw ServiceError.commandFailed(
                executable: "Windows SMB session admission",
                status: -1,
                message: "Admission failed: \(admissionError.localizedDescription). Cleanup failed: \(cleanupErrors.joined(separator: " "))"
            )
        }
        let context = try Self.publicationContext(
            imageID: image.id,
            shareName: share.name,
            admission: admission,
            serverAddress: serverAddress,
            createdAt: createdAt,
            expiresAt: admission.expiresAt
        )
        sessions[image.id] = ActiveSession(
            context: context,
            mountedImage: mounted,
            ledger: ledger,
            shareRemoved: false,
            admissionRevoked: false,
            mountDetached: false
        )
        scheduleExpiry(imageID: image.id, expiresAt: admission.expiresAt)
    }

    private func rollbackMountedPreparation(
        _ mounted: MountedDiskImage,
        ledger: DiskImageMountLedger
    ) async -> String? {
        do {
            try await mounter.unmount(mounted)
            try ledger.clear()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private func stop(imageID: UUID, cancelExpiryTask: Bool = true) async throws {
        guard var session = sessions[imageID] else { return }
        if cancelExpiryTask { expiryTasks.removeValue(forKey: imageID)?.cancel() }
        if !session.admissionRevoked {
            try await admissionProvider.revoke(session.context.admission)
            session.admissionRevoked = true
            sessions[imageID] = session
        }
        if !session.shareRemoved {
            try await smb.removeShare(named: session.context.shareName)
            session.shareRemoved = true
            sessions[imageID] = session
        }
        if !session.mountDetached {
            try await mounter.unmount(session.mountedImage)
            session.mountDetached = true
            sessions[imageID] = session
        }
        try session.ledger.clear()
        sessions.removeValue(forKey: imageID)
        if !cancelExpiryTask { expiryTasks.removeValue(forKey: imageID) }
    }

    private func scheduleExpiry(imageID: UUID, expiresAt: Date) {
        let delay = max(0, expiresAt.timeIntervalSince(now()))
        expiryTasks[imageID] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await self?.expireOrRetry(imageID: imageID)
        }
    }

    private func expireOrRetry(imageID: UUID) async {
        do {
            try await stop(imageID: imageID, cancelExpiryTask: false)
        } catch {
            guard sessions[imageID] != nil else { return }
            expiryTasks[imageID] = Task { [weak self] in
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { return }
                await self?.expireOrRetry(imageID: imageID)
            }
        }
    }

    private nonisolated static func publicationContext(
        imageID: UUID,
        shareName: String,
        admission: WindowsSMBSessionAdmission,
        serverAddress: PXECore.IPv4Address,
        createdAt: Date,
        expiresAt: Date
    ) throws -> WindowsBootPublicationContext {
        guard shareName.hasPrefix("PXEStudio-"),
              shareName.utf8.count == "PXEStudio-".utf8.count + 32,
              shareName.dropFirst("PXEStudio-".count).allSatisfy({ $0.isHexDigit && !$0.isUppercase }) else {
            throw ServiceError.invalidConfiguration("The Windows session share name is not an opaque PXEase capability.")
        }
        guard admission.shareName == shareName,
              admission.sessionID != PXECoreContractIdentifiers.zeroUUID,
              admission.expiresAt > createdAt,
              admission.expiresAt <= expiresAt else {
            throw ServiceError.invalidConfiguration("The Windows publication admission is not bound to its share and lifetime.")
        }
        let unc = "\\\\\(serverAddress.rawValue)\\\(shareName)"
        let batch = [
            "@echo off",
            "setlocal",
            "wpeinit",
            "for /l %%A in (1,1,30) do (",
            "  echo PXEase requires an authenticated session-scoped SMB credential.",
            "  ping -n 2 127.0.0.1 >nul",
            ")",
            "echo PXEase could not reach the read-only Windows setup share at \(unc).",
            "echo Check the trusted LAN connection, then restart this boot entry.",
            "pause",
            "wpeutil reboot",
            "exit /b 1",
            ":media_ready",
            "if exist Z:\\setup.exe goto launch_setup",
            "echo The Windows setup share is connected but setup.exe is missing.",
            "pause",
            "wpeutil reboot",
            "exit /b 2",
            ":launch_setup",
            "Z:\\setup.exe",
            "if errorlevel 1 (",
            "  echo Windows Setup exited with error %errorlevel%.",
            "  pause",
            ")",
            "exit /b %errorlevel%",
            "",
        ].joined(separator: "\r\n")
        let winpeshl = [
            "[LaunchApps]",
            "install.bat",
            "",
        ].joined(separator: "\r\n")
        return WindowsBootPublicationContext(
            imageID: imageID,
            shareName: shareName,
            admission: admission,
            serverAddress: serverAddress,
            createdAt: createdAt,
            expiresAt: expiresAt,
            installScript: Data(batch.utf8),
            winpeshlConfiguration: Data(winpeshl.utf8)
        )
    }

}
