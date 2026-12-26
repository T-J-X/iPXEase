import CryptoKit
import Darwin
import Foundation
import PXECore

/// Configurable real OpenSSH/SFTP transport. It never installs or discovers a
/// worker, changes host-key trust, runs a shell locally, or supplies credentials.
/// Remote command text consists only of a fixed entrypoint, fixed action and
/// validated UUID/SHA fields. Media paths and manifest data are uploaded files.
actor SSHWindowsDriverArchiveExtractionAdapter: WindowsDriverArchiveWorkerAdapting {
    private struct Session: Sendable {
        var challenge: WindowsServicingWorkerChallenge
        var root: URL
        var pinFile: URL
        var contextEnvelope: WindowsServicingSignedEnvelope?
        var ownership: StagingOwnership
        var completionConfirmed = false
    }
    private struct StagingOwnership: Codable, Sendable {
        let version: Int
        let challenge: WindowsServicingWorkerChallenge
        let device: UInt64
        let inode: UInt64
        let pinSHA256: String
    }
    private struct DownloadTarget: Sendable {
        let url: URL
        let device: UInt64
        let inode: UInt64
        let maximumBytes: Int64
    }
    private let configuration: SSHWindowsServicingWorkerConfiguration
    private let key: WindowsServicingWorkerVerificationKey
    private let runner: any CommandRunningWithStandardInput
    private var sessions: [UUID: Session] = [:]
    private static let remoteRoot = "C:/ProgramData/IPXease/Servicing/jobs"
    private static let remoteEntrypoint = "C:/ProgramData/IPXease/Servicing/WindowsDriverSourceExtractionWorker.ps1"

    public init(
        configuration: SSHWindowsServicingWorkerConfiguration,
        publicKey: Data, signatureAlgorithm: WindowsServicingWorkerSignatureAlgorithm,
        runner: any CommandRunningWithStandardInput = FoundationCommandRunner(maximumCapturedBytes: 6 * 1_024 * 1_024 + 1)
    ) throws {
        guard configuration.hostAlias.range(of: "^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$", options: .regularExpression) != nil,
              configuration.reviewedKnownHosts.isFileURL,
              WindowsServicingEncoding.isDigest(configuration.knownHostsSHA256),
              WindowsServicingEncoding.isDigest(configuration.enrolledWorkerPublicKeySHA256),
              configuration.privateStagingRoot.isFileURL,
              configuration.privateStagingRoot.path.utf8.count <= 2_048,
              !configuration.privateStagingRoot.path.contains("%"),
              !configuration.privateStagingRoot.path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw SSHWindowsServicingError.invalidConfiguration
        }
        try Self.requirePrivateDirectory(configuration.privateStagingRoot)
        guard WindowsServicingEncoding.sha256(publicKey) == configuration.enrolledWorkerPublicKeySHA256 else { throw WindowsServicingError.invalidWorkerEvidence }
        key = try WindowsServicingWorkerVerificationKey(data: publicKey, algorithm: signatureAlgorithm)
        self.configuration = configuration; self.runner = runner
    }

    public func authenticate(_ challenge: WindowsServicingWorkerChallenge) async throws -> WindowsServicingSignedEnvelope {
        try Self.validate(challenge)
        guard sessions[challenge.jobID] == nil else { throw WindowsServicingError.busy }
        let root = configuration.privateStagingRoot.appendingPathComponent(challenge.jobID.uuidString, isDirectory: true)
        // Exclusive creation: an old job or unowned path is never adopted here.
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700])
        let rootFD = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        var info = stat()
        guard rootFD >= 0, fstat(rootFD, &info) == 0, info.st_uid == geteuid(),
              info.st_mode & 0o077 == 0 else {
            if rootFD >= 0 { close(rootFD) }
            throw WindowsServicingError.unsafeSource
        }
        var committed = false
        defer {
            if !committed { try? Self.removeFailedAuthenticationRoot(root, descriptor: rootFD, identity: info) }
            close(rootFD)
        }
        let pin = root.appendingPathComponent("reviewed-known-hosts")
        try await copyKnownHostPin(to: pin)
        let ownership = StagingOwnership(version: 1, challenge: challenge, device: UInt64(info.st_dev), inode: UInt64(info.st_ino),
            pinSHA256: configuration.knownHostsSHA256)
        try Self.validateStagingRoot(root, ownership: ownership)
        try Self.writePrivate(try WindowsServicingEncoding.data(ownership), to: root.appendingPathComponent("transport-ownership.json"))
        let result = try await runSSH(action: "Authenticate", challenge: challenge, pin: pin, timeout: .seconds(90))
        let envelope = try Self.envelope(result)
        try Self.validateStagingRoot(root, ownership: ownership)
        // Signature/tool compatibility is verified independently by coordinator
        // before it calls service or allows any source transfer.
        sessions[challenge.jobID] = Session(challenge: challenge, root: root, pinFile: pin, contextEnvelope: envelope, ownership: ownership)
        committed = true
        return envelope
    }

    private static func removeFailedAuthenticationRoot(_ root: URL, descriptor: Int32, identity: stat) throws {
        var named = stat()
        guard lstat(root.path, &named) == 0, named.st_dev == identity.st_dev, named.st_ino == identity.st_ino,
              named.st_uid == geteuid(), named.st_mode & S_IFMT == S_IFDIR else { throw WindowsServicingError.unsafeSource }
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path)
        guard Set(names).isSubset(of: ["reviewed-known-hosts", "transport-ownership.json"]) else {
            throw WindowsServicingError.unsafeSource
        }
        for name in names {
            var leaf = stat()
            guard fstatat(descriptor, name, &leaf, AT_SYMLINK_NOFOLLOW) == 0, leaf.st_mode & S_IFMT == S_IFREG,
                  leaf.st_uid == geteuid(), leaf.st_nlink == 1 else { throw WindowsServicingError.unsafeSource }
        }
        for name in names {
            guard unlinkat(descriptor, name, 0) == 0 else { throw WindowsServicingError.unsafeSource }
        }
        guard lstat(root.path, &named) == 0, named.st_dev == identity.st_dev, named.st_ino == identity.st_ino,
              rmdir(root.path) == 0 else { throw WindowsServicingError.unsafeSource }
    }
    private static func validateStagingRoot(_ root: URL, ownership: StagingOwnership) throws {
        try requirePrivateDirectory(root)
        var info = stat()
        guard lstat(root.path, &info) == 0, UInt64(info.st_dev) == ownership.device,
              UInt64(info.st_ino) == ownership.inode else { throw WindowsServicingError.unsafeSource }
    }

    func extract(_ job: PreparedWindowsDriverArchive, context: WindowsDriverExtractionContext) async throws -> WindowsDriverArchiveExchange {
        guard let session = sessions[job.request.jobID], session.contextEnvelope != nil,
              session.challenge == context.challenge, session.challenge == job.challenge else {
            throw WindowsServicingError.invalidWorkerEvidence
        }
        try Self.validateStagingRoot(session.root, ownership: session.ownership)
        try await job.reverify()
        let deadline = Date(timeIntervalSince1970: TimeInterval(min(job.request.expiresAt, context.expiresAt)))
        let required = job.request.input.byteCount + 10 * 1_024 * 1_024 * 1_024
        guard let free = try session.root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                .volumeAvailableCapacityForImportantUsage, free >= required else {
            throw ServiceError.importFailed("Free space is required for the bounded extracted source and ten-GiB reserve.")
        }
        let archive = session.root.appendingPathComponent(job.request.input.relativePath)
        try await Self.copy(job.source, to: archive, expected: job.request.input, deadline: deadline)
        let request = session.root.appendingPathComponent("extraction-request.json")
        try Self.writePrivate(try WindowsServicingEncoding.data(job.request), to: request)
        let remote = Self.remoteRoot + "/" + job.request.jobID.uuidString
        try await runSFTP(commands: [
            "put " + (try Self.quote(archive.path)) + " " + (try Self.quote(remote + "/" + job.request.input.relativePath)),
            "put " + (try Self.quote(request.path)) + " " + (try Self.quote(remote + "/extraction-request.json"))
        ], pin: session.pinFile, timeout: .seconds(1_800))
        try Self.validateStagingRoot(session.root, ownership: session.ownership)
        try await job.reverify()
        let raw = try await runSSH(action: "Extract", challenge: session.challenge, pin: session.pinFile, timeout: .seconds(1_800))
        let envelope = try Self.envelope(raw, maximumPayload: WindowsDriverArchiveEvidence.maximumPayloadBytes)
        // Independently verify before any dynamic path, count or length becomes
        // a download plan. SSH success alone does not grant receipt authority.
        guard key.verify(envelope.signature, payload: envelope.payload) else { throw WindowsServicingError.invalidWorkerEvidence }
        let result = try JSONDecoder().decode(WindowsDriverArchiveExtractionResult.self, from: envelope.payload)
        guard try WindowsServicingEncoding.data(result) == envelope.payload else { throw WindowsServicingError.invalidWorkerEvidence }
        try WindowsDriverArchiveEvidence.validate(result, context: context, request: job.request)
        try Self.validateStagingRoot(session.root, ownership: session.ownership)
        guard let freeForOutput = try session.root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage,
            freeForOutput >= result.files.reduce(Int64(0), { $0 + $1.byteCount }) + 10 * 1_024 * 1_024 * 1_024 else {
            throw WindowsServicingError.invalidOutput
        }
        let directory = session.root.appendingPathComponent("extracted", isDirectory: true)
        guard mkdir(directory.path, 0o700) == 0 else { throw WindowsServicingError.unsafeSource }
        var identities: [DownloadTarget] = []
        var commands: [String] = []
        for file in result.files.sorted(by: { $0.relativePath < $1.relativePath }) {
            try WindowsDriverArchiveEvidence.validatePath(file.relativePath)
            let url = directory.appendingPathComponent(file.relativePath)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard fd >= 0 else { throw WindowsServicingError.unsafeSource }
            var info = stat()
            let valid = fstat(fd, &info) == 0 && info.st_mode & S_IFMT == S_IFREG && info.st_nlink == 1 && info.st_uid == geteuid()
            close(fd); guard valid else { throw WindowsServicingError.unsafeSource }
            identities.append(.init(url: url, device: UInt64(info.st_dev), inode: UInt64(info.st_ino), maximumBytes: file.byteCount))
            commands.append("get " + (try Self.quote(remote + "/extracted/" + file.relativePath)) + " " + (try Self.quote(url.path)))
        }
        try await runBoundedDownload(commands: commands, pin: session.pinFile, targets: identities)
        try Self.validateStagingRoot(session.root, ownership: session.ownership)
        let rootFD = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard rootFD >= 0 else { throw WindowsServicingError.unsafeSource }
        let handle = FileHandle(fileDescriptor: rootFD, closeOnDealloc: true)
        var returned = false; defer { if !returned { try? handle.close() } }
        for (file, expected) in zip(result.files.sorted(by: { $0.relativePath < $1.relativePath }), identities) {
            let member = try WindowsDriverArchiveCoordinator.openMember(file.relativePath, directory: handle)
            defer { try? member.close() }
            let seal = try ReadOnlyISODescriptorVerifier.seal(descriptor: member.fileDescriptor, failureMessage: "Extracted file changed.")
            guard seal.device == expected.device, seal.inode == expected.inode, seal.byteCount == file.byteCount,
                  fchmod(member.fileDescriptor, 0o400) == 0 else { throw WindowsServicingError.invalidOutput }
        }
        returned = true
        return .init(envelope: envelope, directory: handle, directoryURL: directory)
    }

    public func requestCancellation(_ challenge: WindowsServicingWorkerChallenge) async {
        guard let session = sessions[challenge.jobID], session.challenge == challenge else { return }
        guard (try? Self.validateStagingRoot(session.root, ownership: session.ownership)) != nil else { return }
        _ = try? await runSSH(action: "Cancel", challenge: challenge, pin: session.pinFile, timeout: .seconds(15))
    }

    public func physicalCompletion(_ challenge: WindowsServicingWorkerChallenge) async throws -> WindowsServicingSignedEnvelope {
        guard var session = sessions[challenge.jobID], session.challenge == challenge else { throw WindowsServicingError.invalidWorkerEvidence }
        try Self.validateStagingRoot(session.root, ownership: session.ownership)
        let result = try await runSSH(action: "Completion", challenge: challenge, pin: session.pinFile, timeout: .seconds(150))
        let envelope = try Self.envelope(result)
        try Self.validateStagingRoot(session.root, ownership: session.ownership)
        // This is transport state only. Coordinator must verify the signed
        // physical-completion payload before release or cleanup is authorized.
        session.completionConfirmed = true
        sessions[challenge.jobID] = session
        return envelope
    }

    /// Restores only transport authority for cleanup of an exact private
    /// receipt. It cannot resend input or start servicing after a restart.
    public func restoreRetained(_ challenge: WindowsServicingWorkerChallenge) async throws {
        try Self.validate(challenge)
        if let existing = sessions[challenge.jobID] {
            guard existing.challenge == challenge else { throw WindowsServicingError.invalidWorkerEvidence }
            try Self.validateStagingRoot(existing.root, ownership: existing.ownership)
            return
        }
        let root = configuration.privateStagingRoot.appendingPathComponent(challenge.jobID.uuidString, isDirectory: true)
        let pin = root.appendingPathComponent("reviewed-known-hosts")
        var ownership: StagingOwnership
        if !FileManager.default.fileExists(atPath: root.path) {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            try await copyKnownHostPin(to: pin)
            var metadata = stat()
            guard lstat(root.path, &metadata) == 0 else { throw WindowsServicingError.unsafeSource }
            ownership = .init(version: 1, challenge: challenge, device: UInt64(metadata.st_dev), inode: UInt64(metadata.st_ino),
                pinSHA256: configuration.knownHostsSHA256)
            try Self.writePrivate(try WindowsServicingEncoding.data(ownership), to: root.appendingPathComponent("transport-ownership.json"))
        } else {
            try Self.requirePrivateDirectory(root)
            let file = try Self.openReadOnly(root.appendingPathComponent("transport-ownership.json")); defer { try? file.close() }
            let seal = try ReadOnlyISODescriptorVerifier.seal(descriptor: file.fileDescriptor, failureMessage: "Transport ownership receipt is missing.")
            guard seal.byteCount > 0, seal.byteCount <= 16 * 1_024, seal.ownerUserID == geteuid(), seal.mode & 0o077 == 0 else {
                throw WindowsServicingError.invalidWorkerEvidence
            }
            ownership = try JSONDecoder().decode(StagingOwnership.self, from: file.readToEnd() ?? Data())
            var metadata = stat()
            guard ownership.version == 1, ownership.challenge == challenge,
                  ownership.pinSHA256 == configuration.knownHostsSHA256,
                  lstat(root.path, &metadata) == 0, UInt64(metadata.st_dev) == ownership.device,
                  UInt64(metadata.st_ino) == ownership.inode else { throw WindowsServicingError.invalidWorkerEvidence }
        }
        let pinFile = try Self.openReadOnly(pin); defer { try? pinFile.close() }
        _ = try await ReadOnlyISODescriptorVerifier.verify(descriptor: pinFile.fileDescriptor,
            expectedSHA256: configuration.knownHostsSHA256, label: "retained reviewed host-key pin")
        try Self.validateStagingRoot(root, ownership: ownership)
        sessions[challenge.jobID] = Session(challenge: challenge, root: root, pinFile: pin, contextEnvelope: nil, ownership: ownership)
    }

    /// Local staging cleanup is explicit and must follow the coordinator's
    /// authenticated completion/decision. Borrowed output handles survive an
    /// unlink, but callers should first import the unqualified derived candidate.
    public func discardLocalStaging(jobID: UUID, verifiedCompletion: VerifiedWindowsServicingPhysicalCompletion) throws {
        guard let session = sessions[jobID], session.completionConfirmed,
              verifiedCompletion.workerPublicKeySHA256 == configuration.enrolledWorkerPublicKeySHA256,
              verifiedCompletion.completion.challenge == session.challenge,
              verifiedCompletion.completion.activeMountCount == 0 else {
            throw WindowsServicingError.invalidWorkerEvidence
        }
        try Self.requirePrivateDirectory(session.root)
        var metadata = stat()
        guard lstat(session.root.path, &metadata) == 0, UInt64(metadata.st_dev) == session.ownership.device,
              UInt64(metadata.st_ino) == session.ownership.inode else { throw WindowsServicingError.unsafeSource }
        guard session.root.deletingLastPathComponent() == configuration.privateStagingRoot.standardizedFileURL,
              session.root.lastPathComponent == jobID.uuidString else { throw WindowsServicingError.unsafeSource }
        try FileManager.default.removeItem(at: session.root)
        sessions.removeValue(forKey: jobID)
    }

    private func runSSH(action: String, challenge: WindowsServicingWorkerChallenge, pin: URL, timeout: Duration) async throws -> CommandResult {
        try Self.validate(challenge)
        guard ["Authenticate", "Extract", "Cancel", "Completion"].contains(action) else { throw SSHWindowsServicingError.invalidConfiguration }
        let command = "pwsh.exe -NoProfile -NonInteractive -File " + Self.remoteEntrypoint
            + " -Action " + action + " -JobID " + challenge.jobID.uuidString
            + " -Nonce " + challenge.nonce.uuidString + " -ManifestSHA256 " + challenge.manifestSHA256
        let result = try await runner.run(executable: URL(fileURLWithPath: "/usr/bin/ssh"),
            arguments: sshOptions(pin: pin) + ["-T", configuration.hostAlias, command], timeout: timeout)
        guard result.status == 0 else {
            if action == "Completion" { throw SSHWindowsServicingError.completionUnconfirmed }
            throw action == "Authenticate" ? SSHWindowsServicingError.authenticationFailed : SSHWindowsServicingError.workerUnavailable
        }
        return result
    }
    private func runSFTP(commands: [String], pin: URL, timeout: Duration) async throws {
        let bytes = Data((commands.joined(separator: "\n") + "\n").utf8)
        guard bytes.count <= 4 * 1_024 * 1_024 else { throw SSHWindowsServicingError.transferFailed }
        let result = try await runner.run(executable: URL(fileURLWithPath: "/usr/bin/sftp"),
            arguments: sshOptions(pin: pin) + ["-b", "-", configuration.hostAlias], standardInput: bytes, timeout: timeout)
        guard result.status == 0 else { throw SSHWindowsServicingError.transferFailed }
    }
    private func runBoundedDownload(commands: [String], pin: URL, targets: [DownloadTarget]) async throws {
        let physical = Task { try await self.runSFTP(commands: commands, pin: pin, timeout: .seconds(1_800)) }
        let monitor = Task {
            do {
                while true {
                    try Task.checkCancellation()
                    for target in targets {
                        var metadata = stat()
                        guard lstat(target.url.path, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFREG,
                              UInt64(bitPattern: Int64(metadata.st_dev)) == target.device, UInt64(metadata.st_ino) == target.inode,
                              metadata.st_uid == geteuid(), metadata.st_nlink == 1,
                              metadata.st_size >= 0, metadata.st_size <= target.maximumBytes else {
                            physical.cancel(); return true
                        }
                    }
                    try await Task.sleep(for: .milliseconds(100))
                }
            } catch { return false }
        }
        do {
            try await withTaskCancellationHandler { try await physical.value } onCancel: { physical.cancel() }
            monitor.cancel()
            if await monitor.value { throw WindowsServicingError.invalidOutput }
        } catch {
            monitor.cancel()
            if await monitor.value { throw WindowsServicingError.invalidOutput }
            throw error
        }
        // Cancellation joins the physical local SFTP process. Remote servicing
        // still requires its separate authenticated completion before release.
    }
    private func sshOptions(pin: URL) -> [String] {
        let quotedPin = "\"" + pin.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        return ["-oBatchMode=yes", "-oStrictHostKeyChecking=yes", "-oUserKnownHostsFile=" + quotedPin,
         "-oGlobalKnownHostsFile=/dev/null", "-oUpdateHostKeys=no", "-oVerifyHostKeyDNS=no",
         "-oControlMaster=no", "-oControlPath=none", "-oForwardAgent=no", "-oClearAllForwardings=yes",
         "-oPermitLocalCommand=no", "-oRequestTTY=no",
         "-oConnectTimeout=10", "-oConnectionAttempts=1", "-oNumberOfPasswordPrompts=0", "-oLogLevel=ERROR"]
    }
    private func copyKnownHostPin(to destination: URL) async throws {
        let handle = try Self.openReadOnly(configuration.reviewedKnownHosts)
        defer { try? handle.close() }
        let initial = try ReadOnlyISODescriptorVerifier.seal(descriptor: handle.fileDescriptor, failureMessage: "Host-key pin is not regular.")
        guard (1...128 * 1_024).contains(initial.byteCount), initial.ownerUserID == geteuid(),
              initial.mode & 0o022 == 0 else { throw SSHWindowsServicingError.invalidConfiguration }
        let verification = try await ReadOnlyISODescriptorVerifier.verify(descriptor: handle.fileDescriptor,
            expectedByteCount: initial.byteCount, expectedSHA256: configuration.knownHostsSHA256, label: "reviewed SSH host-key pin")
        let data = try handle.readToEnd() ?? Data()
        guard Int64(data.count) == initial.byteCount, WindowsServicingEncoding.sha256(data) == configuration.knownHostsSHA256,
              try ReadOnlyISODescriptorVerifier.seal(descriptor: handle.fileDescriptor, failureMessage: "Host-key pin changed.") == verification.seal else {
            throw SSHWindowsServicingError.invalidConfiguration
        }
        try Self.writePrivate(data, to: destination)
    }
    private static func validate(_ challenge: WindowsServicingWorkerChallenge) throws {
        guard challenge.jobID != PXECoreContractIdentifiers.zeroUUID, challenge.nonce != PXECoreContractIdentifiers.zeroUUID,
              WindowsServicingEncoding.isDigest(challenge.manifestSHA256) else { throw WindowsServicingError.invalidWorkerEvidence }
    }
    private static func quote(_ value: String) throws -> String {
        guard !value.contains("\n"), !value.contains("\r"), !value.contains("\0") else { throw WindowsServicingError.unsafeSource }
        return "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
    private static func envelope(_ result: CommandResult, maximumPayload: Int = 256 * 1_024) throws -> WindowsServicingSignedEnvelope {
        guard result.standardOutput.count <= 6 * 1_024 * 1_024,
              let values = try JSONSerialization.jsonObject(with: result.standardOutput) as? [String: String],
              Set(values.keys) == ["payload", "signature"],
              let payload = values["payload"].flatMap({ Data(base64Encoded: $0) }), payload.count <= maximumPayload,
              let signature = values["signature"].flatMap({ Data(base64Encoded: $0) }), [64, 384].contains(signature.count) else {
            throw WindowsServicingError.invalidWorkerEvidence
        }
        return .init(payload: payload, signature: signature)
    }
    private static func wireEnvelope(_ value: WindowsServicingSignedEnvelope) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["payload": value.payload.base64EncodedString(), "signature": value.signature.base64EncodedString()], options: [.sortedKeys])
    }
    private static func requirePrivateDirectory(_ root: URL) throws {
        var metadata = stat()
        guard root.isFileURL, root.standardizedFileURL == root,
              lstat(root.path, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == geteuid(), metadata.st_mode & 0o077 == 0,
              root.resolvingSymlinksInPath() == root else { throw WindowsServicingError.unsafeSource }
    }
    private static func openReadOnly(_ url: URL) throws -> FileHandle {
        let descriptor = open(url.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw WindowsServicingError.unsafeSource }
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }
    private static func writePrivate(_ data: Data, to url: URL) throws {
        let descriptor = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o400)
        guard descriptor >= 0 else { throw WindowsServicingError.unsafeSource }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        try handle.write(contentsOf: data); try handle.synchronize()
    }
    @concurrent
    private static func copy(_ input: FileHandle, to url: URL, expected: WindowsServicingFile, deadline: Date) async throws {
        let output = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o400)
        guard output >= 0 else { throw WindowsServicingError.unsafeSource }
        defer { close(output) }
        var offset: Int64 = 0
        var buffer = [UInt8](repeating: 0, count: 4 * 1_024 * 1_024)
        var digest = SHA256()
        while offset < expected.byteCount {
            try WindowsServicingEncoding.check(deadline)
            let requested = min(buffer.count, Int(expected.byteCount - offset))
            let count = buffer.withUnsafeMutableBytes { pread(input.fileDescriptor, $0.baseAddress, requested, off_t(offset)) }
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { throw WindowsServicingError.sourceChanged }
            buffer.withUnsafeBytes { digest.update(bufferPointer: UnsafeRawBufferPointer(start: $0.baseAddress, count: count)) }
            var written = 0
            while written < count {
                let size = buffer.withUnsafeBytes { write(output, $0.baseAddress!.advanced(by: written), count - written) }
                if size < 0, errno == EINTR { continue }
                guard size > 0 else { throw WindowsServicingError.unsafeSource }
                written += size
            }
            offset += Int64(count)
        }
        guard digest.finalize().map({ String(format: "%02x", $0) }).joined() == expected.sha256,
              fsync(output) == 0 else { throw WindowsServicingError.sourceChanged }
    }
}
