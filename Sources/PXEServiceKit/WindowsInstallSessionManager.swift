import Darwin
import Foundation
import PXECore

public struct WindowsBootPublicationContext: Codable, Sendable, Equatable {
    public var imageID: UUID
    public var shareName: String
    public var admission: WindowsSMBSessionAdmission
    public var serverAddress: PXECore.IPv4Address
    public var createdAt: Date
    public var expiresAt: Date
    public var installScript: Data
    public var winpeshlConfiguration: Data
    public var unattendConfiguration: Data?
    public var credentialHandoff: WindowsSMBCredentialHandoff
    public var mediaBinding: WindowsSetupMediaBindingArtifact?

    public init(
        imageID: UUID,
        shareName: String,
        admission: WindowsSMBSessionAdmission,
        serverAddress: PXECore.IPv4Address,
        createdAt: Date,
        expiresAt: Date,
        installScript: Data,
        winpeshlConfiguration: Data,
        unattendConfiguration: Data? = nil,
        credentialHandoff: WindowsSMBCredentialHandoff,
        mediaBinding: WindowsSetupMediaBindingArtifact? = nil
    ) {
        self.imageID = imageID
        self.shareName = shareName
        self.admission = admission
        self.serverAddress = serverAddress
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.installScript = installScript
        self.winpeshlConfiguration = winpeshlConfiguration
        self.unattendConfiguration = unattendConfiguration
        self.credentialHandoff = credentialHandoff
        self.mediaBinding = mediaBinding
    }
}

/// Non-secret, exact ownership identity for one manager-retained Windows
/// install session. The complete admission is retained so rollback cannot
/// authorize cleanup from an image ID or client binding alone.
public struct WindowsInstallSessionOwnershipIdentity: Sendable, Equatable {
    public let imageID: UUID
    public let admission: WindowsSMBSessionAdmission

    init(context: WindowsBootPublicationContext) {
        self.imageID = context.imageID
        self.admission = context.admission
    }
}

/// Proof returned by an additional-session preparation. A reused session is
/// represented explicitly and never grants cleanup authority to its caller.
public struct WindowsInstallSessionPreparationReceipt: Sendable, Equatable {
    public let context: WindowsBootPublicationContext
    public let newlyCreated: Bool
    public let ownership: WindowsInstallSessionOwnershipIdentity

    init(context: WindowsBootPublicationContext, newlyCreated: Bool) {
        self.context = context
        self.newlyCreated = newlyCreated
        self.ownership = WindowsInstallSessionOwnershipIdentity(context: context)
    }
}

/// Owns the complete lifetime of each Windows installer source capability:
/// exact managed ISO -> private read-only mount -> opaque authenticated,
/// encrypted/read-only SMB share -> deterministic WinPE startup files. The
/// credentialed session admission is intentionally fail-closed until a
/// target-compatible worker can provision and revoke one-time credentials;
/// service stop, lease expiry, and daemon restart retain bounded cleanup paths.
public actor WindowsInstallSessionManager {
    private enum SessionLifecycle: Sendable, Equatable {
        case active
        case tearingDown
        case cleanupFailed
    }

    private struct ActiveSession: Sendable {
        var context: WindowsBootPublicationContext
        var mountedImage: MountedDiskImage
        var ledger: DiskImageMountLedger
        var lifecycle: SessionLifecycle
        var shareRemoved: Bool
        var admissionRevoked: Bool
        var mountDetached: Bool
        var mediaBindingRemoved: Bool
    }

    public static let defaultTimeToLive: TimeInterval = 12 * 60 * 60
    public static let maximumTimeToLive: TimeInterval = 24 * 60 * 60

    private let libraryRoot: URL
    private let imagesRoot: URL
    private let stateRoot: URL
    private let smb: TemporarySMBShareManager
    private let admissionProvider: any WindowsSMBSessionAdmissionProviding
    private let mounter: any DiskImageMounting
    private let mediaBindingBuilder: any WindowsSetupMediaBindingBuilding
    private let timeToLive: TimeInterval
    private let now: @Sendable () -> Date
    private let qualifications: [WindowsMediaQualification]
    private let admissionLedgerURL: URL
    private var sessions: [UUID: ActiveSession] = [:]
    private var expiryTasks: [UUID: Task<Void, Never>] = [:]
    private var teardownInFlight: Set<UUID> = []
    private var inFlightBindings: [UUID: String] = [:]
    private var inFlightGenerations: [UUID: UInt64] = [:]
    private var lifecycleGeneration: UInt64 = 0
    private var durableAdmissions: [UUID: WindowsSMBSessionAdmission] = [:]
    private var preparationRollbacks: [UUID: (admission: WindowsSMBSessionAdmission, inFlight: Bool)] = [:]
    // No session UUID alone can establish cleanup authority. An explicit
    // provider failure without a matching proof needs provider-side recovery.
    private var providerRecoveryRequired = false
    private var batchPreparationInFlight = false
    private let admissionTimeout: Duration
    private let sourcePreparationTimeout: Duration

    public init(
        libraryRoot: URL,
        stateRoot: URL,
        smb: TemporarySMBShareManager,
        mounter: (any DiskImageMounting)? = nil,
        admissionProvider: any WindowsSMBSessionAdmissionProviding = UnavailableWindowsSMBSessionAdmissionProvider(),
        timeToLive: TimeInterval = WindowsInstallSessionManager.defaultTimeToLive,
        admissionTimeout: Duration = .seconds(15),
        sourcePreparationTimeout: Duration = .seconds(600),
        now: @escaping @Sendable () -> Date = Date.init,
        qualifications: [WindowsMediaQualification] = WindowsMediaQualificationCatalog.builtIn,
        mediaBindingBuilder: (any WindowsSetupMediaBindingBuilding)? = nil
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
        self.admissionTimeout = admissionTimeout
        self.sourcePreparationTimeout = sourcePreparationTimeout
        self.admissionLedgerURL = self.stateRoot.appendingPathComponent("windows-admissions.json")
        self.mounter = mounter ?? SystemDiskImageMounter(
            stagingRoot: self.libraryRoot.appendingPathComponent("WindowsSessions/Mounts", isDirectory: true)
        )
        self.mediaBindingBuilder = mediaBindingBuilder
            ?? SystemWindowsSetupMediaBindingBuilder(stateRoot: self.stateRoot)
    }

    public static func readyWindowsImagesRequiringClientBinding(
        from images: [ManagedBootImage]
    ) -> [ManagedBootImage] {
        images
            .filter { image in
                image.state == .ready &&
                    (image.classification.family == .windows10 || image.classification.family == .windows11)
            }
            .sorted { $0.id.uuidString < $1.id.uuidString }
    }

    public func prepare(
        images: [ManagedBootImage],
        serverAddress _: String
    ) async throws -> [UUID: WindowsBootPublicationContext] {
        // An unbound daemon start is never an admission point.  Windows
        // publication needs a client binding, so leave those images
        // Action Required until the explicit client-bound route is invoked.
        // In particular, a Linux-only or mixed catalog must still be able to
        // start its non-Windows publication path without guessing a client or
        // provisioning an externally reachable session.
        return [:]
    }

    /// Preparation is deliberately client-bound. Starting the daemon does not
    /// guess a Windows client or publish a share that any LAN client could use.
    public func prepare(
        images: [ManagedBootImage],
        serverAddress: String,
        clientBinding: String
    ) async throws -> [UUID: WindowsBootPublicationContext] {
        try requireProviderRecoveryComplete()
        guard sessions.isEmpty, !batchPreparationInFlight else {
            throw ServiceError.serviceAlreadyRunning
        }
        batchPreparationInFlight = true
        defer { batchPreparationInFlight = false }
        let address = try PXECore.IPv4Address(serverAddress)
        let windows = Self.readyWindowsImagesRequiringClientBinding(from: images)
        guard windows.count <= 16 else {
            throw ServiceError.invalidConfiguration("At most 16 Windows install sessions may be prepared at once.")
        }
        do {
            for image in windows {
                try await prepare(image: image, serverAddress: address, clientBinding: clientBinding)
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
        return Dictionary(uniqueKeysWithValues: activeContexts().map { ($0.imageID, $0) })
    }

    public func activeContexts() -> [WindowsBootPublicationContext] {
        let currentTime = now()
        return sessions.values
            .filter { $0.lifecycle == .active && $0.context.expiresAt > currentTime }
            .map(\.context)
            .sorted { $0.imageID.uuidString < $1.imageID.uuidString }
    }

    /// Observe publication and cleanup together. Unpublishing a session
    /// precedes teardown and does not prove that its resources are gone.
    func serviceObservation() -> (
        contexts: [WindowsBootPublicationContext], cleanupUnconfirmed: Bool, cleanupInProgress: Bool
    ) {
        let failedCleanup = providerRecoveryRequired || !preparationRollbacks.isEmpty
            || sessions.values.contains { $0.lifecycle == .cleanupFailed }
        return (activeContexts(), failedCleanup, !teardownInFlight.isEmpty)
    }

    public func prepareAdditional(
        image: ManagedBootImage,
        serverAddress _: String
    ) async throws -> WindowsInstallSessionPreparationReceipt {
        throw WindowsSMBSessionAdmissionFailure.providerUnavailable
    }

    public func prepareAdditional(
        image: ManagedBootImage,
        serverAddress: String,
        clientBinding: String
    ) async throws -> WindowsInstallSessionPreparationReceipt {
        try requireProviderRecoveryComplete()
        if let retained = sessions[image.id] {
            guard retained.lifecycle == .active else {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            let existing = retained.context
            guard existing.expiresAt > now() else {
                do {
                    try await stop(imageID: image.id)
                } catch {
                    throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
                }
                throw WindowsSMBSessionAdmissionFailure.providerUnavailable
            }
            guard existing.admission.clientBinding == clientBinding else {
                throw WindowsSMBSessionAdmissionFailure.clientConflict
            }
            return WindowsInstallSessionPreparationReceipt(
                context: existing,
                newlyCreated: false
            )
        }
        if batchPreparationInFlight || inFlightBindings[image.id] != nil {
            throw WindowsSMBSessionAdmissionFailure.clientConflict
        }
        guard sessions.count < 16 else {
            throw ServiceError.invalidConfiguration("At most 16 Windows install sessions may be prepared at once.")
        }
        let address = try PXECore.IPv4Address(serverAddress)
        try await prepare(image: image, serverAddress: address, clientBinding: clientBinding)
        guard let retained = sessions[image.id] else {
            throw ServiceError.invalidConfiguration("The Windows install session was not retained after preparation.")
        }
        guard retained.lifecycle == .active else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        guard retained.context.expiresAt > now() else {
            do {
                try await stop(imageID: image.id)
            } catch {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        return WindowsInstallSessionPreparationReceipt(
            context: retained.context,
            newlyCreated: true
        )
    }

    /// Rolls back only a session created by this exact receipt. Reused-session
    /// receipts carry no cleanup authority, and a stale receipt cannot revoke
    /// a replacement session retained under the same image ID.
    @discardableResult
    public func rollback(
        _ receipt: WindowsInstallSessionPreparationReceipt
    ) async throws -> Bool {
        guard receipt.ownership == WindowsInstallSessionOwnershipIdentity(context: receipt.context) else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        guard receipt.newlyCreated else { return false }
        guard let session = sessions[receipt.ownership.imageID] else { return false }
        guard session.context == receipt.context,
              WindowsInstallSessionOwnershipIdentity(context: session.context) == receipt.ownership else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        try await stop(imageID: receipt.ownership.imageID)
        return true
    }

    public func stopAll() async throws {
        // Invalidate preparations that are suspended at an await boundary.
        // They must re-check this generation before any external activation
        // or publication. The operation then owns and rolls back its exact
        // mount/share/admission resources before returning to its caller.
        lifecycleGeneration &+= 1
        var failures: [String] = []
        for imageID in sessions.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
            do {
                try await stop(imageID: imageID)
            } catch {
                failures.append("\(imageID.uuidString): \(error.localizedDescription)")
            }
        }
        // A failed preparation has no active image session. Retry only the
        // exact admissions whose rollback this manager already owns.
        for rollback in Array(preparationRollbacks.values) {
            do { try await revokePreparation(rollback.admission) }
            catch { failures.append("admission-rollback") }
        }
        // Failed startup reconciliation can retain a proof without an
        // active image session or an in-memory preparation rollback.
        guard failures.isEmpty, preparationRollbacks.isEmpty, durableAdmissions.isEmpty,
              !providerRecoveryRequired else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
    }

    /// Reconciles only non-secret admission proofs left by a previous daemon
    /// instance. The provider owns durable credential expiry and makes this
    /// operation idempotent; PXEase retains failures for the next retry.
    public func reconcileOrphanedAdmissions() async throws {
        try requireProviderRecoveryComplete()
        guard let evidence = try WindowsAdmissionRecoveryEvidence.read(in: stateRoot) else { return }
        let records = evidence.admissions
        durableAdmissions = Dictionary(uniqueKeysWithValues: records.map { ($0.sessionID, $0) })
        var remaining: [UUID: WindowsSMBSessionAdmission] = [:]
        for admission in records {
            do {
                try await admissionProvider.reconcileAndRevoke(admission)
            } catch {
                remaining[admission.sessionID] = admission
            }
        }
        try evidence.requireCurrent()
        durableAdmissions = remaining
        try persistAdmissions()
        for admission in records where remaining[admission.sessionID] == nil
            && preparationRollbacks[admission.sessionID]?.admission == admission {
            preparationRollbacks.removeValue(forKey: admission.sessionID)
        }
        guard remaining.isEmpty else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
    }

    public static func cleanUpOrphanedMounts(
        libraryRoot: URL,
        stateRoot: URL
    ) async throws {
        let ledgerRoot = stateRoot.appendingPathComponent("windows-mounts", isDirectory: true)
        if FileManager.default.fileExists(atPath: ledgerRoot.path) {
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
        try SystemWindowsSetupMediaBindingBuilder(stateRoot: stateRoot).cleanOrphans()
    }

    private func prepare(
        image: ManagedBootImage,
        serverAddress: PXECore.IPv4Address,
        clientBinding: String
    ) async throws {
        guard inFlightBindings[image.id] == nil else {
            throw WindowsSMBSessionAdmissionFailure.clientConflict
        }
        let preparationGeneration = lifecycleGeneration
        inFlightBindings[image.id] = clientBinding
        inFlightGenerations[image.id] = preparationGeneration
        defer {
            inFlightBindings.removeValue(forKey: image.id)
            inFlightGenerations.removeValue(forKey: image.id)
        }
        try checkPreparationIsCurrent(imageID: image.id, generation: preparationGeneration)
        guard image.classification.recipeID == "org.pxestudio.windows11.ltsc2024"
                || image.classification.recipeID == PXECore.BootRecipeManifest.inspectedWindowsRecipeID,
              let qualification = WindowsMediaQualificationResolver.resolve(
                  image: image, historicalQualifications: qualifications
              ) else {
            throw ServiceError.invalidConfiguration("Windows sessions require source-bound Windows media inspection or an exact bundled qualification.")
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
        var mediaBinding: WindowsSetupMediaBindingArtifact?
        do {
            mounted = try await mounter.mountReadOnly(imageURL: imageURL)
        } catch {
            try? await ledger.cleanOrphan(awaitProvisionalAttachment: false)
            throw error
        }
        do {
            try checkPreparationIsCurrent(imageID: image.id, generation: preparationGeneration)
        } catch {
            _ = await rollbackMountedPreparation(mounted, ledger: ledger)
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

        var share: TemporarySMBShare?
        do {
            // Reserve ownership before admission. The external share remains
            // absent until the client/ACL provider has accepted this request.
            let reserved = try await smb.reserveShare(directory: mounted.mountPoint)
            share = reserved
            try checkPreparationIsCurrent(imageID: image.id, generation: preparationGeneration)
        } catch {
            let shareError = error
            // A reservation is itself a durable owned record. If the
            // lifecycle was invalidated immediately after reserveShare,
            // remove that exact reservation before detaching its mount.
            if let share {
                try? await smb.removeShare(named: share.name)
            }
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
        guard let share else {
            throw ServiceError.invalidConfiguration("The Windows session reservation was not retained.")
        }

        let createdAt = now()
        // The recovery ledger writes ISO 8601 whole seconds. Request that
        // exact expiry from the helper without extending the configured TTL.
        let requestedExpiry = Date(timeIntervalSince1970:
            createdAt.addingTimeInterval(timeToLive).timeIntervalSince1970.rounded(.down)
        )
        let sessionID = UUID()
        let admission: WindowsSMBSessionAdmission
        var providerPreparation: WindowsSMBSessionProviderPreparation?
        var admittedCandidate: WindowsSMBSessionAdmission?
        do {
            let request = try WindowsSMBSessionAdmissionRequest(
                sessionID: sessionID,
                shareName: share.name,
                serverAddress: serverAddress,
                clientBinding: clientBinding,
                expiresAt: requestedExpiry
            )
            let resolved = try await resolveAdmission(request, sourceDirectory: mounted.mountPoint)
            admission = resolved.admission
            providerPreparation = resolved.preparation
            // A provider cannot transfer rollback authority for another session.
            guard admission.sessionID == request.sessionID,
                  durableAdmissions[admission.sessionID] == nil else {
                providerRecoveryRequired = true
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            admittedCandidate = admission
            // Even a timed-out or invalidated operation can return an issued
            // admission. Retain its non-secret proof until exact rollback succeeds.
            durableAdmissions[admission.sessionID] = admission
            try persistAdmissions()
            try checkPreparationIsCurrent(imageID: image.id, generation: preparationGeneration)
            if let failure = resolved.failure { throw failure }
            guard admission.shareName == share.name,
                  admission.clientBinding == clientBinding,
                  admission.requirements == request.requirements,
                  admission.expiresAt > createdAt,
                  admission.expiresAt <= requestedExpiry else {
                throw WindowsSMBSessionAdmissionFailure.requirementsRejected
            }
            try admission.validate()
        } catch {
            let admissionError = error
            let cleanupErrors = await rollbackPreparation(
                mounted: mounted,
                ledger: ledger,
                shareName: share.name,
                admission: admittedCandidate
            )
            if cleanupErrors.isEmpty { throw admissionError }
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        do {
            // Persist the non-secret proof before external activation. A crash
            // after activation can therefore be reconciled by a new manager.
            durableAdmissions[admission.sessionID] = admission
            try persistAdmissions()
            try checkPreparationIsCurrent(imageID: image.id, generation: preparationGeneration)
            let credentialHandoff: WindowsSMBCredentialHandoff
            if let providerPreparation {
                // Full-preparation providers have already activated and
                // verified the exact helper-owned share. Activating the
                // manager's inactive reservation here would register the
                // same opaque name a second time against the mounted ISO.
                credentialHandoff = providerPreparation.credentialHandoff
            } else {
                _ = try await smb.activateShare(named: share.name)
                if let verifier = admissionProvider as? any WindowsSMBSessionAdmissionVerifying {
                    try await verifier.verifyActiveShare(admission)
                }
                guard let handoffProvider = admissionProvider as? any WindowsSMBSessionCredentialHandoffProviding else {
                    throw WindowsSMBSessionAdmissionFailure.providerUnavailable
                }
                credentialHandoff = try await handoffProvider.createCredentialHandoff(for: admission)
            }
            try checkPreparationIsCurrent(imageID: image.id, generation: preparationGeneration)
            mediaBinding = try await mediaBindingBuilder.build(
                sourceRoot: mounted.mountPoint,
                qualification: qualification,
                identity: sessionID
            )
            try checkPreparationIsCurrent(imageID: image.id, generation: preparationGeneration)
            guard let mediaBinding else {
                throw ServiceError.invalidConfiguration("The Windows Setup media binding was not retained.")
            }
            let context = try Self.publicationContext(
                imageID: image.id,
                shareName: share.name,
                admission: admission,
                serverAddress: serverAddress,
                createdAt: createdAt,
                expiresAt: admission.expiresAt,
                credentialHandoff: credentialHandoff,
                mediaBinding: mediaBinding
            )
            try checkPreparationIsCurrent(imageID: image.id, generation: preparationGeneration)
            sessions[image.id] = ActiveSession(
                context: context,
                mountedImage: mounted,
                ledger: ledger,
                lifecycle: .active,
                shareRemoved: false,
                admissionRevoked: false,
                mountDetached: false,
                mediaBindingRemoved: false
            )
            scheduleExpiry(WindowsInstallSessionOwnershipIdentity(context: context))
        } catch {
            let cleanupErrors = await rollbackPreparation(
                mounted: mounted,
                ledger: ledger,
                shareName: share.name,
                admission: admission,
                mediaBinding: mediaBinding
            )
            if !cleanupErrors.isEmpty {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            throw error
        }
    }

    private func requireProviderRecoveryComplete() throws {
        guard !providerRecoveryRequired else { throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete }
    }

    private func checkPreparationIsCurrent(imageID: UUID, generation: UInt64) throws {
        try Task.checkCancellation()
        try requireProviderRecoveryComplete()
        guard lifecycleGeneration == generation,
              inFlightGenerations[imageID] == generation else {
            throw PreparationInvalidated()
        }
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
            return "mount-cleanup"
        }
    }

    private func resolveAdmission(
        _ request: WindowsSMBSessionAdmissionRequest,
        sourceDirectory: URL
    ) async throws -> (
        admission: WindowsSMBSessionAdmission,
        preparation: WindowsSMBSessionProviderPreparation?,
        failure: WindowsSMBSessionAdmissionFailure?
    ) {
        typealias Candidate = (
            admission: WindowsSMBSessionAdmission,
            preparation: WindowsSMBSessionProviderPreparation?
        )
        let preparer = admissionProvider as? any WindowsSMBSessionPreparationProviding
        let timeout = preparer == nil ? admissionTimeout : sourcePreparationTimeout
        try Task.checkCancellation()
        guard timeout > .zero else { throw WindowsSMBSessionAdmissionFailure.providerUnavailable }
        let started = ContinuousClock.now
        do {
            return try await withThrowingTaskGroup(of: Candidate?.self) { group in
                group.addTask { [admissionProvider] in
                    try Task.checkCancellation()
                    guard started.duration(to: .now) < timeout else {
                        throw WindowsSMBSessionAdmissionFailure.providerUnavailable
                    }
                    if let preparer {
                        let result = try await preparer.prepare(request, sourceDirectory: sourceDirectory)
                        return (result.admission, result)
                    }
                    if let source = admissionProvider as? any WindowsSMBSourceSessionAdmissionProviding {
                        return (try await source.admit(request, sourceDirectory: sourceDirectory), nil)
                    }
                    return (try await admissionProvider.admit(request), nil)
                }
                group.addTask {
                    // Signal the deadline without throwing away the other child's
                    // result. Cancellation also requires the same cleanup path.
                    try? await Task.sleep(for: timeout)
                    return nil
                }
                guard let first = try await group.next() else {
                    throw WindowsSMBSessionAdmissionFailure.providerUnavailable
                }
                group.cancelAll()
                if let first {
                    let timedOut = started.duration(to: .now) >= timeout
                    return (first.admission, timedOut ? nil : first.preparation, timedOut ? .providerUnavailable : nil)
                }
                // Structured concurrency already waits for this child. Consume
                // its result so a racing success can be revoked, and a provider's
                // cleanup failure remains visible to the operator.
                guard let remaining = try await group.next(), let late = remaining else {
                    throw WindowsSMBSessionAdmissionFailure.providerUnavailable
                }
                return (late.admission, nil, .providerUnavailable)
            }
        } catch let pending as WindowsSMBPendingSessionCleanup {
            // Treat an already issued proof as rollback-only, even on timeout.
            return (pending.admission, nil, .cleanupIncomplete)
        } catch let failure as WindowsSMBSessionAdmissionFailure {
            if failure == .cleanupIncomplete { providerRecoveryRequired = true }
            throw failure
        } catch let failure as WindowsSMBPreparationFailure {
            throw failure
        } catch {
            // Provider-specific diagnostics never cross the XPC boundary.
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
    }

    private func revokePreparation(_ admission: WindowsSMBSessionAdmission) async throws {
        let id = admission.sessionID
        guard durableAdmissions[id] == admission, preparationRollbacks[id]?.inFlight != true else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        preparationRollbacks[id] = (admission, true)
        defer { preparationRollbacks[id]?.inFlight = false }
        try await admissionProvider.revoke(admission)
        guard durableAdmissions[id] == admission else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        durableAdmissions.removeValue(forKey: id)
        do {
            try persistAdmissions()
        } catch {
            durableAdmissions[id] = admission
            throw error
        }
        preparationRollbacks.removeValue(forKey: id)
    }

    private func rollbackPreparation(
        mounted: MountedDiskImage,
        ledger: DiskImageMountLedger,
        shareName: String,
        admission: WindowsSMBSessionAdmission?,
        mediaBinding: WindowsSetupMediaBindingArtifact? = nil
    ) async -> [String] {
        var errors: [String] = []
        if let admission {
            do { try await revokePreparation(admission) }
            catch { errors.append("revoke") }
        }
        var shareRemoved = false
        do {
            try await smb.removeShare(named: shareName)
            shareRemoved = true
        } catch {
            errors.append("share")
        }
        if let mediaBinding {
            do { try mediaBindingBuilder.remove(mediaBinding) } catch { errors.append("media-binding") }
        }
        // Never detach a mount while its externally registered share is still
        // present. A failed share phase remains ledgered for retry.
        guard shareRemoved else { return errors }
        do { try await mounter.unmount(mounted) } catch { errors.append("unmount") }
        if !errors.contains("unmount") {
            do { try ledger.clear() } catch { errors.append("ledger") }
        }
        return errors
    }

    private func persistAdmissions() throws {
        let directory = admissionLedgerURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.writeAdmissions(Array(durableAdmissions.values), to: admissionLedgerURL)
    }

    fileprivate static func writeAdmissions(_ records: [WindowsSMBSessionAdmission], to admissionLedgerURL: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(records.sorted { $0.sessionID.uuidString < $1.sessionID.uuidString })
            .write(to: admissionLedgerURL, options: [.atomic, .completeFileProtectionUnlessOpen])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: admissionLedgerURL.path)
    }

    private func stop(imageID: UUID, cancelExpiryTask: Bool = true) async throws {
        guard var session = sessions[imageID] else { return }
        guard teardownInFlight.insert(imageID).inserted else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        defer { teardownInFlight.remove(imageID) }
        if session.lifecycle == .active {
            session.lifecycle = .tearingDown
            sessions[imageID] = session
        }
        if cancelExpiryTask { expiryTasks.removeValue(forKey: imageID)?.cancel() }
        var failures: [String] = []
        if !session.admissionRevoked {
            do {
                try await admissionProvider.revoke(session.context.admission)
                let previousAdmission = durableAdmissions[session.context.admission.sessionID]
                durableAdmissions.removeValue(forKey: session.context.admission.sessionID)
                do {
                    try persistAdmissions()
                    session.admissionRevoked = true
                } catch {
                    if let previousAdmission {
                        durableAdmissions[session.context.admission.sessionID] = previousAdmission
                    }
                    failures.append("admission-ledger")
                }
            } catch {
                failures.append("revoke")
            }
            // Preserve failure across retry awaits until this exact session retires.
            if !session.admissionRevoked { session.lifecycle = .cleanupFailed }
            sessions[imageID] = session
        }
        if !session.shareRemoved {
            do {
                try await smb.removeShare(named: session.context.shareName)
                session.shareRemoved = true
                sessions[imageID] = session
            } catch {
                failures.append("share")
            }
        }
        if session.shareRemoved, !session.mountDetached {
            do {
                try await mounter.unmount(session.mountedImage)
                session.mountDetached = true
                sessions[imageID] = session
            } catch {
                failures.append("unmount")
            }
        } else if !session.shareRemoved {
            failures.append("mount-preserved")
        }
        if !session.mediaBindingRemoved {
            if let mediaBinding = session.context.mediaBinding {
                do {
                    try mediaBindingBuilder.remove(mediaBinding)
                    session.mediaBindingRemoved = true
                    sessions[imageID] = session
                } catch {
                    failures.append("media-binding")
                }
            } else {
                failures.append("media-binding-missing")
            }
        }
        if session.admissionRevoked,
           session.shareRemoved,
           session.mountDetached,
           session.mediaBindingRemoved {
            do {
                try session.ledger.clear()
                sessions.removeValue(forKey: imageID)
                if !cancelExpiryTask { expiryTasks.removeValue(forKey: imageID) }
            } catch {
                failures.append("ledger")
            }
        } else if !session.shareRemoved {
            failures.append("ledger-preserved")
        }
        guard failures.isEmpty else {
            sessions[imageID]?.lifecycle = .cleanupFailed
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
    }

    private func scheduleExpiry(_ ownership: WindowsInstallSessionOwnershipIdentity) {
        let delay = max(0, ownership.admission.expiresAt.timeIntervalSince(now()))
        expiryTasks[ownership.imageID] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await self?.expireOrRetry(ownership)
        }
    }

    // A wake-up may already be queued on this actor when rollback cancels it.
    // The same image can now belong to a different admission.
    func acceptsExpiryCallback(for ownership: WindowsInstallSessionOwnershipIdentity) -> Bool {
        guard !Task.isCancelled, let session = sessions[ownership.imageID] else { return false }
        return WindowsInstallSessionOwnershipIdentity(context: session.context) == ownership
    }

    private func expireOrRetry(_ ownership: WindowsInstallSessionOwnershipIdentity) async {
        guard acceptsExpiryCallback(for: ownership) else { return }
        do {
            try await stop(imageID: ownership.imageID, cancelExpiryTask: false)
        } catch {
            guard acceptsExpiryCallback(for: ownership) else { return }
            expiryTasks[ownership.imageID] = Task { [weak self] in
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { return }
                await self?.expireOrRetry(ownership)
            }
        }
    }

    private nonisolated static func publicationContext(
        imageID: UUID,
        shareName: String,
        admission: WindowsSMBSessionAdmission,
        serverAddress: PXECore.IPv4Address,
        createdAt: Date,
        expiresAt: Date,
        credentialHandoff: WindowsSMBCredentialHandoff,
        mediaBinding: WindowsSetupMediaBindingArtifact
    ) throws -> WindowsBootPublicationContext {
        guard shareName.hasPrefix("PXEStudio-"),
              shareName.utf8.count == "PXEStudio-".utf8.count + 32,
              shareName.dropFirst("PXEStudio-".count).allSatisfy({ $0.isHexDigit && !$0.isUppercase }) else {
            throw ServiceError.invalidConfiguration("The Windows session share name is not an opaque IPXease capability.")
        }
        guard admission.shareName == shareName,
              admission.sessionID != PXECoreContractIdentifiers.zeroUUID,
              admission.expiresAt > createdAt,
              admission.expiresAt <= expiresAt else {
            throw ServiceError.invalidConfiguration("The Windows publication admission is not bound to its share and lifetime.")
        }
        try credentialHandoff.validate()
        guard credentialHandoff.sessionID == admission.sessionID,
              credentialHandoff.brokerAddress == serverAddress else {
            throw ServiceError.invalidConfiguration("The Windows credential handoff is not bound to this admitted source.")
        }
        guard mediaBinding.byteCount >= 34 * 1_024,
              mediaBinding.byteCount <= SystemWindowsSetupMediaBindingBuilder.maximumContainerByteCount,
              mediaBinding.byteCount % 2_048 == 0,
              mediaBinding.sha256.count == 64,
              mediaBinding.sha256.allSatisfy({ $0.isHexDigit && !$0.isUppercase }),
              mediaBinding.markerByteCount == Int64(SystemWindowsSetupMediaBindingBuilder.markerData.count),
              mediaBinding.markerSHA256 == SystemWindowsSetupMediaBindingBuilder.markerSHA256 else {
            throw ServiceError.invalidConfiguration("The Windows Setup media binding is not canonical.")
        }
        let batch = [
            "@echo off",
            "setlocal",
            "wpeinit",
            "set \"PXE_BOOTSTRAP=%~dp0pxease-winpe-bootstrap.exe\"",
            "if not exist \"%PXE_BOOTSTRAP%\" set \"PXE_BOOTSTRAP=pxease-winpe-bootstrap.exe\"",
            "if not exist \"%PXE_BOOTSTRAP%\" goto handoff_failed",
            "\"%PXE_BOOTSTRAP%\" --host \(credentialHandoff.brokerAddress.rawValue) --port \(credentialHandoff.brokerPort) --session \(admission.sessionID.uuidString) --token \(credentialHandoff.oneTimeToken) --binding \(admission.clientBinding) --server \(serverAddress.rawValue) --share \(shareName) --drive Z: --media \(SystemWindowsSetupMediaBindingBuilder.virtualFilename) --media-bytes \(mediaBinding.byteCount) --media-sha256 \(mediaBinding.sha256) --marker-bytes \(mediaBinding.markerByteCount) --marker-sha256 \(mediaBinding.markerSHA256)",
            "if errorlevel 1 goto handoff_failed",
            "if not exist X:\\PXEaseSetupLogs\\PXEaseSMBSourceDiagnostic.txt goto diagnostic_missing",
            "mode COM1: BAUD=115200 PARITY=n DATA=8 STOP=1 >nul 2>&1",
            "> \\\\.\\COM1 echo ===== IPXease protected SMB source verification ===== 2>nul",
            "type X:\\PXEaseSetupLogs\\PXEaseSMBSourceDiagnostic.txt > \\\\.\\COM1 2>nul",
            "> \\\\.\\COM1 echo ===== IPXease end protected SMB source verification ===== 2>nul",
            "set \"PXE_SOURCE_ROOT=\\\\\(serverAddress.rawValue)\\\(shareName)\"",
            "set \"PXE_INSTALL_IMAGE=%PXE_SOURCE_ROOT%\\sources\\install.wim\"",
            "if not exist \"%PXE_INSTALL_IMAGE%\" goto media_missing",
            "if not exist \"%PXE_SOURCE_ROOT%\\setup.exe\" goto media_missing",
            "if not exist \"%PXE_SOURCE_ROOT%\\boot\\bcd\" goto media_missing",
            "if exist Z:\\sources\\install.wim goto drive_mapping_retained",
            "if not exist X:\\setup.exe goto setup_engine_missing",
            "goto launch_setup",
            ":handoff_failed",
            "echo IPXease rejected or could not complete the protected one-time SMB handoff.",
            "echo --- Diagnostic: attempting to list Z:\\ ---",
            "dir Z:\\ 2>&1",
            "pause",
            "wpeutil reboot",
            "exit /b 1",
            ":diagnostic_missing",
            "echo The protected-SMB source verification did not complete.",
            "pause",
            "wpeutil reboot",
            "exit /b 4",
            ":drive_mapping_retained",
            "echo IPXease refused to start Windows Setup while the temporary Z: source redirection remained visible.",
            "type X:\\PXEaseSetupLogs\\PXEaseSMBSourceDiagnostic.txt",
            "pause",
            "wpeutil reboot",
            "exit /b 5",
            ":media_missing",
            "echo The authenticated read-only Windows source is missing required Setup files.",
            "type X:\\PXEaseSetupLogs\\PXEaseSMBSourceDiagnostic.txt",
            "pause",
            "wpeutil reboot",
            "exit /b 2",
            ":setup_engine_missing",
            "echo The signed Windows Setup engine is missing from the qualified boot WIM.",
            "pause",
            "wpeutil reboot",
            "exit /b 3",
            ":launch_setup",
            "cd /d X:\\",
            "echo IPXease launching local Windows Setup with a deviceless authenticated UNC source; temporary Z: mapping is detached.",
        ] + WindowsSetupDiagnosticsBatch.preparationLines + [
            "set \"PXE_UNATTEND=\"",
            "for %%F in (X:\\unattend.xml X:\\Windows\\System32\\unattend.xml) do if exist \"%%F\" set \"PXE_UNATTEND=%%F\"",
            "if defined PXE_UNATTEND (",
            "  start \"\" /wait X:\\setup.exe /installfrom %PXE_INSTALL_IMAGE% /unattend:%PXE_UNATTEND% \(WindowsSetupDiagnosticsBatch.copyLogsArgument)",
            ") else (",
            "  start \"\" /wait X:\\setup.exe /installfrom %PXE_INSTALL_IMAGE% \(WindowsSetupDiagnosticsBatch.copyLogsArgument)",
            ")",
        ] + WindowsSetupDiagnosticsBatch.completionLines
        let batchScript = batch.joined(separator: "\r\n")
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
            installScript: Data(batchScript.utf8),
            winpeshlConfiguration: Data(winpeshl.utf8),
            credentialHandoff: credentialHandoff,
            mediaBinding: mediaBinding
        )
    }

}

private struct PreparationInvalidated: Error, Sendable {}

/// A persisted admission is evidence for the provider to check. Only that
/// provider may decide whether this authenticated connection can revoke it.
struct WindowsAdmissionRecoveryEvidence: Sendable, Equatable {
    let admissions: [WindowsSMBSessionAdmission]
    private let stateRoot: URL
    private let device: dev_t
    private let inode: ino_t
    private let contents: Data

    /// Reading status must never create State, rewrite a ledger or contact a
    /// provider. An absent ledger and the manager's empty array are healthy.
    static func read(in stateRoot: URL) throws -> Self? {
        let failure = WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        let directory = open(stateRoot.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        if directory < 0, errno == ENOENT { return nil }
        guard directory >= 0 else { throw failure }
        defer { close(directory) }
        let fd = openat(directory, "windows-admissions.json", O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW)
        if fd < 0, errno == ENOENT { return nil }
        guard fd >= 0 else { throw failure }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == geteuid(), info.st_nlink == 1, info.st_mode & 0o022 == 0,
              info.st_size > 0, info.st_size <= 1_048_576,
              let data = try? file.read(upToCount: Int(info.st_size) + 1),
              data.count == Int(info.st_size) else { throw failure }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let records = try? decoder.decode([WindowsSMBSessionAdmission].self, from: data),
              Set(records.map(\.sessionID)).count == records.count else { throw failure }
        guard !records.isEmpty else { return nil }
        return Self(admissions: records, stateRoot: stateRoot, device: info.st_dev, inode: info.st_ino, contents: data)
    }

    func requireCurrent() throws {
        guard try Self.read(in: stateRoot) == self else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
    }

    /// The caller revalidates both the Stop and its authorization after the
    /// last suspension. A delayed reply cannot retire replacement evidence.
    func retireAfterConfirmation() throws {
        try requireCurrent()
        do {
            try WindowsInstallSessionManager.writeAdmissions(
                [], to: stateRoot.appendingPathComponent("windows-admissions.json")
            )
        } catch {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
    }
}
