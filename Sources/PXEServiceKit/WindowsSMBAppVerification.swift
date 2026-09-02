import CryptoKit
import Darwin
import Foundation
import OSLog
import PXECore

/// One bounded file that the signed app must read through the authenticated
/// SMB loopback mount. Expected content digests remain in the privileged
/// helper and never cross XPC.
public struct DaemonWindowsSMBReadProbeChallenge: Codable, Sendable, Equatable {
    public let probeID: UUID
    public let relativePath: String
    public let byteCount: Int64

    public init(probeID: UUID, relativePath: String, byteCount: Int64) throws {
        self.probeID = probeID
        self.relativePath = relativePath
        self.byteCount = byteCount
        try validate()
    }

    public func validate() throws {
        guard probeID != WindowsSMBAppVerificationContract.zeroUUID,
              WindowsSMBAppVerificationContract.requiredRelativePaths.contains(relativePath),
              (1...WindowsSMBAppVerificationContract.maximumProbeBytes).contains(byteCount) else {
            throw ServiceError.invalidConfiguration(
                "The Windows SMB app-attributed read challenge is invalid."
            )
        }
    }
}

/// A helper-issued, non-secret challenge for the already-running signed app.
/// The mount path is fixed beneath a root-owned verification directory and is
/// bound to the exact privileged admission.
public struct DaemonWindowsSMBVerificationChallenge: Codable, Sendable, Equatable {
    public let challengeID: UUID
    public let admission: WindowsSMBSessionAdmission
    public let serverAddress: IPv4Address
    public let mountPoint: URL
    public let readProbes: [DaemonWindowsSMBReadProbeChallenge]
    public let writeProbeRelativePath: String
    public let expiresAt: Date

    public init(
        challengeID: UUID,
        admission: WindowsSMBSessionAdmission,
        serverAddress: IPv4Address,
        mountPoint: URL,
        readProbes: [DaemonWindowsSMBReadProbeChallenge],
        writeProbeRelativePath: String,
        expiresAt: Date
    ) throws {
        self.challengeID = challengeID
        self.admission = admission
        self.serverAddress = serverAddress
        self.mountPoint = mountPoint
        self.readProbes = readProbes
        self.writeProbeRelativePath = writeProbeRelativePath
        self.expiresAt = expiresAt
        try validate()
    }

    public func validate(now: Date = Date(), permitExpired: Bool = false) throws {
        try admission.validate()
        for probe in readProbes { try probe.validate() }

        let expectedMountPoint = WindowsSMBAppVerificationContract.verificationRoot
            .appendingPathComponent(admission.sessionID.uuidString, isDirectory: true)
            .standardizedFileURL
        let expectedWriteProbe = WindowsSMBAppVerificationContract.writeProbePath(
            challengeID: challengeID
        )
        let observedPaths = readProbes.map(\.relativePath)
        let observedProbeIDs = Set(readProbes.map(\.probeID))
        guard challengeID != WindowsSMBAppVerificationContract.zeroUUID,
              mountPoint.isFileURL,
              mountPoint.standardizedFileURL.path == expectedMountPoint.path,
              observedPaths == WindowsSMBAppVerificationContract.requiredRelativePaths,
              observedProbeIDs.count == readProbes.count,
              writeProbeRelativePath == expectedWriteProbe,
              expiresAt.timeIntervalSince1970.isFinite,
              expiresAt <= admission.expiresAt,
              permitExpired || expiresAt > now else {
            throw ServiceError.invalidConfiguration(
                "The Windows SMB app-attributed verification challenge is invalid or expired."
            )
        }
    }
}

public struct DaemonWindowsSMBReadProbeProof: Codable, Sendable, Equatable {
    public let probeID: UUID
    public let relativePath: String
    public let byteCount: Int64
    public let sha256: String

    public init(
        probeID: UUID,
        relativePath: String,
        byteCount: Int64,
        sha256: String
    ) throws {
        self.probeID = probeID
        self.relativePath = relativePath
        self.byteCount = byteCount
        self.sha256 = sha256
        try validate()
    }

    public func validate() throws {
        guard probeID != WindowsSMBAppVerificationContract.zeroUUID,
              WindowsSMBAppVerificationContract.requiredRelativePaths.contains(relativePath),
              (1...WindowsSMBAppVerificationContract.maximumProbeBytes).contains(byteCount),
              WindowsSMBAppVerificationContract.isLowercaseSHA256(sha256) else {
            throw ServiceError.invalidConfiguration(
                "The Windows SMB app-attributed read proof is invalid."
            )
        }
    }
}

public struct DaemonWindowsSMBVerificationProof: Codable, Sendable, Equatable {
    public let challengeID: UUID
    public let sessionID: UUID
    public let readProofs: [DaemonWindowsSMBReadProbeProof]
    public let setupSourceReadAccessErrno: Int32
    public let writeProbeErrno: Int32

    public init(
        challengeID: UUID,
        sessionID: UUID,
        readProofs: [DaemonWindowsSMBReadProbeProof],
        setupSourceReadAccessErrno: Int32,
        writeProbeErrno: Int32
    ) throws {
        self.challengeID = challengeID
        self.sessionID = sessionID
        self.readProofs = readProofs
        self.setupSourceReadAccessErrno = setupSourceReadAccessErrno
        self.writeProbeErrno = writeProbeErrno
        try validate()
    }

    public func validate() throws {
        for proof in readProofs { try proof.validate() }
        guard challengeID != WindowsSMBAppVerificationContract.zeroUUID,
              sessionID != WindowsSMBAppVerificationContract.zeroUUID,
              readProofs.map(\.relativePath)
                == WindowsSMBAppVerificationContract.requiredRelativePaths,
              Set(readProofs.map(\.probeID)).count == readProofs.count,
              setupSourceReadAccessErrno == 0,
              WindowsSMBAppVerificationContract.acceptedWriteErrnos.contains(writeProbeErrno) else {
            throw ServiceError.invalidConfiguration(
                "The Windows SMB app-attributed verification proof is invalid."
            )
        }
    }

    public func validate(for challenge: DaemonWindowsSMBVerificationChallenge) throws {
        try validate()
        try challenge.validate()
        guard challengeID == challenge.challengeID,
              sessionID == challenge.admission.sessionID,
              readProofs.count == challenge.readProbes.count else {
            throw ServiceError.invalidConfiguration(
                "The Windows SMB verification proof is not bound to its challenge."
            )
        }
        for (proof, probe) in zip(readProofs, challenge.readProbes) {
            guard proof.probeID == probe.probeID,
                  proof.relativePath == probe.relativePath,
                  proof.byteCount == probe.byteCount else {
                throw ServiceError.invalidConfiguration(
                    "The Windows SMB verification proof does not match its read challenge."
                )
            }
        }
    }
}

public struct DaemonWindowsSMBSessionCompletePayload: Codable, Sendable, Equatable {
    public let admission: WindowsSMBSessionAdmission
    public let proof: DaemonWindowsSMBVerificationProof

    public init(
        admission: WindowsSMBSessionAdmission,
        proof: DaemonWindowsSMBVerificationProof
    ) {
        self.admission = admission
        self.proof = proof
    }

    public func validate() throws {
        try admission.validate()
        try proof.validate()
        guard admission.sessionID == proof.sessionID else {
            throw ServiceError.invalidConfiguration(
                "The Windows SMB completion is not bound to its admission."
            )
        }
    }
}

enum WindowsSMBAppVerificationContract {
    static let zeroUUID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
    static let setupExecutableRelativePath = "setup.exe"
    static let requiredRelativePaths = ["boot/bcd", setupExecutableRelativePath]
    static let maximumProbeBytes: Int64 = 64 * 1_024 * 1_024
    static let challengeLifetime: TimeInterval = 300
    static let acceptedWriteErrnos: Set<Int32> = [EROFS, EACCES, EPERM]
    /// Stable helper-log postconditions consumed by the protected Windows SMB
    /// qualification runner. The active two-phase path emits these only after
    /// topology validation, app-attributed digest proof, read-only rejection,
    /// and verification-mount cleanup have all succeeded.
    static let completedVerificationEvidenceMarkers = [
        "authenticated SMB Setup topology verified",
        "authenticated SMB Setup source read permission verified",
        "authenticated boot/BCD one-byte read verified",
        "authenticated SMB read-only write rejection verified",
    ]
    static let verificationRoot = URL(
        fileURLWithPath: "/Users/Shared/PXEase/WindowsSMB-Verify",
        isDirectory: true
    ).standardizedFileURL

    static func writeProbePath(challengeID: UUID) -> String {
        ".pxease-read-only-probe-\(challengeID.uuidString.lowercased())"
    }

    static func isLowercaseSHA256(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy {
            ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102)
        }
    }
}

enum WindowsSMBAppAttributedDetachCommandBudget {
    /// Preserve Build 95's normal Disk Arbitration command and bound first.
    static let normalDiskArbitration: Duration = .seconds(20)
    /// A force is permitted only for the exact unchanged read-only proof mount.
    static let staleReadOnlyDiskArbitrationForce: Duration = .seconds(60)
}

enum WindowsSMBAppAttributedMountObservation: Equatable, Sendable {
    case absent
    case mounted(fileSystemType: String, source: String, readOnly: Bool)
    case unavailable
}

/// Detaches the temporary verification mount from the already-running GUI
/// process that macOS attributes with Network Volumes authority. A child
/// launched by the root helper can copy the UID and bootstrap namespace, but
/// it cannot acquire this process's real login/audit context. The helper still
/// independently proves the mount is absent before publishing a credential.
struct WindowsSMBAppAttributedMountDetacher: Sendable {
    typealias MountInspector = @Sendable (String) ->
        WindowsSMBAppAttributedMountObservation

    private static let logger = Logger(
        subsystem: "dev.pxestudio.smb",
        category: "app-attributed-verification"
    )

    private let runner: any CommandRunning
    private let diskutilURL: URL
    private let mountInspector: MountInspector
    private let confirmationAttempts: Int
    private let confirmationDelay: Duration

    init(
        runner: any CommandRunning,
        diskutilURL: URL = URL(fileURLWithPath: "/usr/sbin/diskutil"),
        mountInspector: @escaping MountInspector = Self.inspectExactMountPoint,
        confirmationAttempts: Int = 50,
        confirmationDelay: Duration = .milliseconds(100)
    ) {
        self.runner = runner
        self.diskutilURL = diskutilURL.standardizedFileURL
        self.mountInspector = mountInspector
        self.confirmationAttempts = max(1, confirmationAttempts)
        self.confirmationDelay = confirmationDelay
    }

    func detach(_ challenge: DaemonWindowsSMBVerificationChallenge) async throws {
        try challenge.validate()
        guard geteuid() > 0,
              challenge.admission.principal
                == MacOSWindowsSMBRoleAccountStore.stablePrincipal,
              let sourceExpectation = try? MacOSSMBVerificationMountSourceExpectation
                .active(
                    principal: challenge.admission.principal,
                    serverAddress: challenge.serverAddress,
                    shareName: challenge.admission.shareName
                ) else {
            throw WindowsSMBSessionAdmissionFailure.requirementsRejected
        }

        let exactPath = challenge.mountPoint.standardizedFileURL.path
        let source: String
        switch mountInspector(exactPath) {
        case .absent:
            Self.logger.notice(
                "app-attributed authenticated SMB verification mount was already detached"
            )
            return
        case .unavailable:
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        case .mounted(let fileSystemType, let observedSource, let readOnly):
            guard fileSystemType == "smbfs",
                  sourceExpectation.accepts(observedSource),
                  readOnly else {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            source = observedSource
        }

        var normalStatus: Int32?
        do {
            let result = try await runner.run(
                executable: diskutilURL,
                arguments: ["unmount", exactPath],
                timeout: WindowsSMBAppAttributedDetachCommandBudget
                    .normalDiskArbitration
            )
            normalStatus = result.status
        } catch {
            Self.logger.error(
                "owner-app normal Disk Arbitration SMB verification detach did not complete"
            )
        }
        if let attempt = try await confirmDetached(
            exactPath,
            expectedSource: source,
            sourceExpectation: sourceExpectation
        ) {
            Self.logger.notice(
                "authenticated SMB verification mount detached by Build 95 owner-app Disk Arbitration commandStatus=\(normalStatus ?? -1, privacy: .public) confirmationAttempts=\(attempt, privacy: .public)"
            )
            return
        }

        // All app reads and the rejected write probe are complete, and the
        // credential has not crossed the helper boundary. Revalidate the same
        // exact read-only SMB source before using Disk Arbitration's native
        // stale-network-volume escape hatch from the real owner process.
        guard try requireExactReadOnlyMount(
            exactPath,
            expectedSource: source,
            sourceExpectation: sourceExpectation
        ) else {
            Self.logger.notice(
                "app-attributed authenticated SMB verification mount detached before force fallback"
            )
            return
        }
        var forceStatus: Int32?
        do {
            let result = try await runner.run(
                executable: diskutilURL,
                arguments: ["unmount", "force", exactPath],
                timeout: WindowsSMBAppAttributedDetachCommandBudget
                    .staleReadOnlyDiskArbitrationForce
            )
            forceStatus = result.status
        } catch {
            Self.logger.error(
                "owner-app exact read-only SMB verification force-detach did not complete"
            )
        }
        if let attempt = try await confirmDetached(
            exactPath,
            expectedSource: source,
            sourceExpectation: sourceExpectation
        ) {
            Self.logger.notice(
                "authenticated SMB verification mount force-detached by owner-app Disk Arbitration before credential publication commandStatus=\(forceStatus ?? -1, privacy: .public) confirmationAttempts=\(attempt, privacy: .public)"
            )
            return
        }

        Self.logger.error(
            "owner-app exact SMB verification detach was not confirmed normalStatus=\(normalStatus ?? -1, privacy: .public) forceStatus=\(forceStatus ?? -1, privacy: .public)"
        )
        throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
    }

    private func requireExactReadOnlyMount(
        _ exactPath: String,
        expectedSource: String,
        sourceExpectation: MacOSSMBVerificationMountSourceExpectation
    ) throws -> Bool {
        switch mountInspector(exactPath) {
        case .absent:
            return false
        case .unavailable:
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        case .mounted(let fileSystemType, let source, let readOnly):
            guard fileSystemType == "smbfs",
                  source == expectedSource,
                  sourceExpectation.accepts(source),
                  readOnly else {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            return true
        }
    }

    private func confirmDetached(
        _ exactPath: String,
        expectedSource: String,
        sourceExpectation: MacOSSMBVerificationMountSourceExpectation
    ) async throws -> Int? {
        for attempt in 1...confirmationAttempts {
            switch mountInspector(exactPath) {
            case .absent:
                return attempt
            case .unavailable:
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            case .mounted(let fileSystemType, let source, let readOnly):
                guard fileSystemType == "smbfs",
                      source == expectedSource,
                      sourceExpectation.accepts(source),
                      readOnly else {
                    throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
                }
            }
            if attempt < confirmationAttempts {
                try await Task.sleep(for: confirmationDelay)
            }
        }
        return nil
    }

    private static func inspectExactMountPoint(
        _ path: String
    ) -> WindowsSMBAppAttributedMountObservation {
        var filesystem = statfs()
        guard statfs(path, &filesystem) == 0 else {
            return errno == ENOENT ? .absent : .unavailable
        }
        var mountPointBuffer = filesystem.f_mntonname
        var sourceBuffer = filesystem.f_mntfromname
        var fileSystemTypeBuffer = filesystem.f_fstypename
        guard let observedMountPoint = fixedCString(&mountPointBuffer),
              let source = fixedCString(&sourceBuffer),
              let fileSystemType = fixedCString(&fileSystemTypeBuffer) else {
            return .unavailable
        }
        guard URL(fileURLWithPath: observedMountPoint).standardizedFileURL.path
                == path else {
            return .absent
        }
        guard !source.isEmpty, !fileSystemType.isEmpty else { return .unavailable }
        return .mounted(
            fileSystemType: fileSystemType,
            source: source,
            readOnly: filesystem.f_flags & UInt32(MNT_RDONLY) != 0
        )
    }

    private static func fixedCString<T>(_ value: inout T) -> String? {
        let capacity = MemoryLayout<T>.size
        return withUnsafePointer(to: &value) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: capacity) { characters in
                let length = strnlen(characters, capacity)
                guard length < capacity else { return nil }
                let bytes = UnsafeRawPointer(characters)
                    .assumingMemoryBound(to: UInt8.self)
                return String(
                    decoding: UnsafeBufferPointer(start: bytes, count: length),
                    as: UTF8.self
                )
            }
        }
    }
}

/// Executes in the already-running GUI process. On macOS 27 this is the
/// process attribution required by Files & Folders / Network Volumes TCC;
/// placing the implementation in ServiceKit does not change that attribution.
public enum WindowsSMBAppAttributedVerification {
    private static let logger = Logger(
        subsystem: "dev.pxestudio.smb",
        category: "app-attributed-verification"
    )

    public static func prove(
        _ challenge: DaemonWindowsSMBVerificationChallenge
    ) throws -> DaemonWindowsSMBVerificationProof {
        try challenge.validate()
        try validateExactMountedNamespace(challenge.mountPoint)

        let setupExecutable = challenge.mountPoint.appendingPathComponent(
            WindowsSMBAppVerificationContract.setupExecutableRelativePath
        )
        let setupSourceReadStatus = Darwin.access(setupExecutable.path, R_OK)
        let setupSourceReadErrno = setupSourceReadStatus == 0 ? 0 : errno
        guard setupSourceReadStatus == 0 else {
            logger.error(
                "app-attributed authenticated SMB Setup source read access denied errno=\(setupSourceReadErrno, privacy: .public)"
            )
            throw WindowsSMBPreparationFailure(stage: .setupSourceReadAccess)
        }
        logger.notice("app-attributed authenticated SMB Setup source read access verified")

        let proofs = try challenge.readProbes.map { probe in
            let file = challenge.mountPoint.appendingPathComponent(probe.relativePath)
            let digest: Data
            do {
                digest = try WindowsSMBVerificationFileDigester.digest(
                    at: file,
                    expectedByteCount: probe.byteCount,
                    noFollow: false
                )
            } catch let failure as WindowsSMBVerificationFileDigestFailure {
                if failure.errnoCode == EPERM {
                    logger.error(
                        "app-attributed network-volume read denied path=\(probe.relativePath, privacy: .public) errno=\(EPERM, privacy: .public)"
                    )
                    throw WindowsSMBPreparationFailure(stage: .networkVolumeAuthorization)
                }
                throw WindowsSMBPreparationFailure(stage: .bcdRead)
            } catch {
                throw WindowsSMBPreparationFailure(stage: .bcdRead)
            }
            return try DaemonWindowsSMBReadProbeProof(
                probeID: probe.probeID,
                relativePath: probe.relativePath,
                byteCount: probe.byteCount,
                sha256: digest.map { String(format: "%02x", $0) }.joined()
            )
        }

        let writeProbe = challenge.mountPoint.appendingPathComponent(
            challenge.writeProbeRelativePath
        )
        let descriptor = Darwin.open(
            writeProbe.path,
            O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW,
            mode_t(0o600)
        )
        guard descriptor < 0 else {
            _ = Darwin.close(descriptor)
            _ = Darwin.unlink(writeProbe.path)
            logger.error("app-attributed read-only probe unexpectedly created a file")
            throw WindowsSMBPreparationFailure(stage: .readOnlyProbe)
        }
        let writeErrno = errno
        guard WindowsSMBAppVerificationContract.acceptedWriteErrnos.contains(writeErrno) else {
            logger.error(
                "app-attributed read-only probe failed unexpectedly errno=\(writeErrno, privacy: .public)"
            )
            throw WindowsSMBPreparationFailure(stage: .readOnlyProbe)
        }

        logger.notice(
            "app-attributed authenticated SMB content proof ready files=\(proofs.count, privacy: .public) writeErrno=\(writeErrno, privacy: .public)"
        )
        return try DaemonWindowsSMBVerificationProof(
            challengeID: challenge.challengeID,
            sessionID: challenge.admission.sessionID,
            readProofs: proofs,
            setupSourceReadAccessErrno: setupSourceReadErrno,
            writeProbeErrno: writeErrno
        )
    }

    /// Completes all content checks, closes their descriptors, and detaches
    /// the temporary proof mount in this real app login/audit context before
    /// the proof is returned to the helper for independent confirmation.
    public static func proveAndDetach(
        _ challenge: DaemonWindowsSMBVerificationChallenge
    ) async throws -> DaemonWindowsSMBVerificationProof {
        let proof = try prove(challenge)
        try await WindowsSMBAppAttributedMountDetacher(
            runner: FoundationCommandRunner()
        ).detach(challenge)
        return proof
    }

    private static func validateExactMountedNamespace(_ mountPoint: URL) throws {
        var filesystem = statfs()
        guard statfs(mountPoint.path, &filesystem) == 0 else {
            throw WindowsSMBPreparationFailure(stage: .loopbackAuthentication)
        }
        var typeBuffer = filesystem.f_fstypename
        var mountBuffer = filesystem.f_mntonname
        let typeCapacity = MemoryLayout.size(ofValue: typeBuffer)
        let mountCapacity = MemoryLayout.size(ofValue: mountBuffer)
        let type = withUnsafePointer(to: &typeBuffer) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: typeCapacity) {
                String(cString: $0)
            }
        }
        let mountedAt = withUnsafePointer(to: &mountBuffer) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: mountCapacity) {
                String(cString: $0)
            }
        }
        guard type.lowercased() == "smbfs",
              URL(fileURLWithPath: mountedAt).standardizedFileURL.path
                == mountPoint.standardizedFileURL.path,
              filesystem.f_flags & UInt32(MNT_RDONLY) != 0 else {
            throw WindowsSMBPreparationFailure(stage: .loopbackAuthentication)
        }
    }
}

enum WindowsSMBVerificationFileDigestFailure: Error, Equatable {
    case operation(errno: Int32)
    case invalidFile

    var errnoCode: Int32? {
        guard case .operation(let code) = self else { return nil }
        return code
    }
}

enum WindowsSMBVerificationFileDigester {
    static func digest(
        at file: URL,
        expectedByteCount: Int64? = nil,
        noFollow: Bool
    ) throws -> Data {
        var pathMetadata = stat()
        guard lstat(file.path, &pathMetadata) == 0 else {
            throw WindowsSMBVerificationFileDigestFailure.operation(errno: errno)
        }
        guard pathMetadata.st_mode & S_IFMT == S_IFREG,
              (1...WindowsSMBAppVerificationContract.maximumProbeBytes)
                .contains(pathMetadata.st_size),
              expectedByteCount == nil || pathMetadata.st_size == expectedByteCount else {
            throw WindowsSMBVerificationFileDigestFailure.invalidFile
        }

        let flags = O_RDONLY | O_CLOEXEC | (noFollow ? O_NOFOLLOW : 0)
        let descriptor = Darwin.open(file.path, flags)
        guard descriptor >= 0 else {
            throw WindowsSMBVerificationFileDigestFailure.operation(errno: errno)
        }

        var failure: WindowsSMBVerificationFileDigestFailure?
        var hasher = SHA256()
        var total: Int64 = 0
        var descriptorMetadata = stat()
        if fstat(descriptor, &descriptorMetadata) != 0 {
            failure = .operation(errno: errno)
        } else if descriptorMetadata.st_mode & S_IFMT != S_IFREG
                    || descriptorMetadata.st_dev != pathMetadata.st_dev
                    || descriptorMetadata.st_ino != pathMetadata.st_ino
                    || descriptorMetadata.st_size != pathMetadata.st_size {
            failure = .invalidFile
        }

        var buffer = [UInt8](repeating: 0, count: 64 * 1_024)
        while failure == nil {
            let count = buffer.withUnsafeMutableBytes { bytes in
                Darwin.read(descriptor, bytes.baseAddress, bytes.count)
            }
            if count < 0 {
                if errno == EINTR { continue }
                failure = .operation(errno: errno)
                break
            }
            if count == 0 { break }
            total += Int64(count)
            if total > WindowsSMBAppVerificationContract.maximumProbeBytes {
                failure = .invalidFile
                break
            }
            buffer.withUnsafeBytes { bytes in
                hasher.update(data: Data(bytes: bytes.baseAddress!, count: count))
            }
        }

        var finalMetadata = stat()
        if failure == nil {
            if fstat(descriptor, &finalMetadata) != 0 {
                failure = .operation(errno: errno)
            } else if finalMetadata.st_dev != descriptorMetadata.st_dev
                        || finalMetadata.st_ino != descriptorMetadata.st_ino
                        || finalMetadata.st_size != descriptorMetadata.st_size
                        || total != descriptorMetadata.st_size {
                failure = .invalidFile
            }
        }
        if Darwin.close(descriptor) != 0, failure == nil {
            failure = .operation(errno: errno)
        }
        if let failure { throw failure }
        return Data(hasher.finalize())
    }
}
