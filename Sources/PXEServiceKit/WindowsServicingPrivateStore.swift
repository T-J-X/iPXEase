import CryptoKit
import Darwin
import Foundation

/// One private, unprivileged namespace. Fixed-name writes are atomic and fsynced;
/// no source path or existing-library asset can become a cleanup target.
final class WindowsServicingPrivateStore: @unchecked Sendable {
    let root: URL
    let staging: URL
    private let lock = NSLock()
    private let device: dev_t
    private let inode: ino_t
    private let availableCapacity: @Sendable (URL) throws -> Int64?
    private struct CandidateOwnership: Codable {
        let candidate: WindowsServicingCandidateReview
        let device: UInt64
        let inode: UInt64
    }
    private struct StageOwnership: Codable {
        let jobID: UUID
        let manifestSHA256: String
        let device: UInt64
        let inode: UInt64
    }
    private struct CandidateDeletion: Codable {
        let id: UUID
        let device: UInt64
        let inode: UInt64
        let receiptSHA256: String
    }
    init(root: URL, availableCapacity: @escaping @Sendable (URL) throws -> Int64? = {
        try $0.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
    }) throws {
        guard root.isFileURL, root == root.standardizedFileURL, root.resolvingSymlinksInPath() == root else {
            throw WindowsServicingError.unsafeSource
        }
        if !FileManager.default.fileExists(atPath: root.path) {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        }
        var info = stat()
        guard lstat(root.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR, info.st_uid == geteuid(),
              info.st_mode & 0o077 == 0 else { throw WindowsServicingError.unsafeSource }
        self.root = root; device = info.st_dev; inode = info.st_ino
        self.availableCapacity = availableCapacity
        staging = root.appendingPathComponent("Staging", isDirectory: true)
        for name in ["Staging", "Candidates"] {
            let child = root.appendingPathComponent(name, isDirectory: true)
            if mkdir(child.path, 0o700) != 0 && errno != EEXIST { throw WindowsServicingError.unsafeSource }
            var childInfo = stat()
            guard lstat(child.path, &childInfo) == 0, childInfo.st_mode & S_IFMT == S_IFDIR,
                  childInfo.st_uid == geteuid(), childInfo.st_mode & 0o077 == 0 else { throw WindowsServicingError.unsafeSource }
        }
        try recoverPendingCandidateDeletion()
    }
    func read<T: Decodable>(_ type: T.Type, name: String) throws -> T? {
        try lock.withLock {
            try validateName(name)
            let dir = try openRoot(); defer { close(dir) }
            let fd = openat(dir, name, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
            if fd < 0 && errno == ENOENT { return nil }
            guard fd >= 0 else { throw WindowsServicingError.unsafeSource }
            let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true); defer { try? file.close() }
            let seal = try ReadOnlyISODescriptorVerifier.seal(descriptor: fd, failureMessage: "The servicing receipt is not regular.")
            guard seal.ownerUserID == geteuid(), seal.mode & 0o077 == 0, seal.linkCount == 1,
                  seal.byteCount > 0, seal.byteCount <= 4 * 1_024 * 1_024 else { throw WindowsServicingError.invalidWorkerEvidence }
            let bytes = try file.readToEnd() ?? Data()
            guard bytes.count == seal.byteCount,
                  try ReadOnlyISODescriptorVerifier.seal(descriptor: fd, failureMessage: "The servicing receipt changed.") == seal else {
                throw WindowsServicingError.sourceChanged
            }
            return try JSONDecoder().decode(type, from: bytes)
        }
    }
    func write<T: Encodable>(_ value: T, name: String) throws { try writeBytes(WindowsServicingEncoding.data(value), name: name) }
    func writeBytes(_ bytes: Data, name: String) throws {
        try lock.withLock {
            try validateName(name); guard bytes.count <= 4 * 1_024 * 1_024 else { throw WindowsServicingError.invalidWorkerEvidence }
            let dir = try openRoot(); defer { close(dir) }
            var old = stat()
            if fstatat(dir, name, &old, AT_SYMLINK_NOFOLLOW) == 0 {
                guard old.st_mode & S_IFMT == S_IFREG, old.st_uid == geteuid(), old.st_nlink == 1,
                      old.st_mode & 0o077 == 0 else { throw WindowsServicingError.unsafeSource }
            } else if errno != ENOENT { throw WindowsServicingError.unsafeSource }
            let temporary = ".write-" + UUID().uuidString
            let fd = openat(dir, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard fd >= 0 else { throw WindowsServicingError.unsafeSource }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            var committed = false
            defer { try? handle.close(); if !committed { _ = unlinkat(dir, temporary, 0) } }
            try handle.write(contentsOf: bytes)
            guard fsync(fd) == 0, renameat(dir, temporary, dir, name) == 0 else { throw WindowsServicingError.unsafeSource }
            committed = true
            guard fsync(dir) == 0 else { throw WindowsServicingError.unsafeSource }
        }
    }
    func openReadOnly(_ url: URL) throws -> FileHandle {
        guard url.path.hasPrefix(root.path + "/"), url.resolvingSymlinksInPath() == url else { throw WindowsServicingError.unsafeSource }
        let dir = try openRoot(); defer { close(dir) }
        let parts = url.path.dropFirst(root.path.count + 1).split(separator: "/").map(String.init)
        var parent = dup(dir); guard parent >= 0 else { throw WindowsServicingError.unsafeSource }
        defer { close(parent) }
        for part in parts.dropLast() {
            try validateName(part)
            let next = openat(parent, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard next >= 0 else { throw WindowsServicingError.unsafeSource }
            close(parent); parent = next
        }
        guard let final = parts.last else { throw WindowsServicingError.unsafeSource }
        try validateName(final)
        let file = openat(parent, final, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard file >= 0 else { throw WindowsServicingError.unsafeSource }
        return FileHandle(fileDescriptor: file, closeOnDealloc: true)
    }
    func persistCandidate(_ result: WindowsServicingDerivedCandidate,
                          interruptionCheck: @escaping @Sendable () throws -> Void = { try Task.checkCancellation() }) async throws -> WindowsServicingCandidateReview {
        let rootFD = try openRoot(); defer { close(rootFD) }
        let candidates = root.appendingPathComponent("Candidates", isDirectory: true)
        let name = ".candidate-" + result.manifest.jobID.uuidString
        let stage = candidates.appendingPathComponent(name, isDirectory: true)
        guard mkdir(stage.path, 0o700) == 0 else { throw WindowsServicingError.unsafeSource }
        var initialStage = stat()
        let stageFD = open(stage.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard stageFD >= 0, fstat(stageFD, &initialStage) == 0 else { throw WindowsServicingError.unsafeSource }
        var committed = false
        defer {
            if !committed { try? cleanupStage(path: stage, descriptor: stageFD, initial: initialStage) }
            close(stageFD)
        }
        let stageOwnership = StageOwnership(jobID: result.manifest.jobID,
            manifestSHA256: try WindowsServicingEncoding.digest(result.manifest),
            device: UInt64(initialStage.st_dev), inode: UInt64(initialStage.st_ino))
        let ownershipFD = openat(stageFD, "ownership.json", O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o400)
        guard ownershipFD >= 0 else { throw WindowsServicingError.unsafeSource }
        let ownershipHandle = FileHandle(fileDescriptor: ownershipFD, closeOnDealloc: true)
        try ownershipHandle.write(contentsOf: WindowsServicingEncoding.data(stageOwnership))
        try ownershipHandle.synchronize(); try ownershipHandle.close()
        guard fsync(stageFD) == 0 else { throw WindowsServicingError.unsafeSource }
        guard let available = try availableCapacity(candidates),
              available >= result.receipt.output.byteCount + 10 * 1_024 * 1_024 * 1_024 else { throw WindowsServicingError.invalidOutput }
        try await copy(result.outputWIM, to: stage.appendingPathComponent("derived.wim"), file: result.receipt.output, interruptionCheck: interruptionCheck)
        let review = WindowsServicingCandidateReview(id: result.manifest.jobID, manifest: result.manifest,
            receipt: result.receipt, output: result.receipt.output,
            receiptSHA256: WindowsServicingEncoding.sha256(result.workerResultEnvelope.payload),
            workerPublicKeySHA256: result.workerPublicKeySHA256,
            workerResultPayload: result.workerResultEnvelope.payload, workerResultSignature: result.workerResultEnvelope.signature,
            workerContextPayload: result.workerContextEnvelope.payload, workerContextSignature: result.workerContextEnvelope.signature)
        for file in result.receipt.logs {
            guard ["dism.log", "driver-verification.json"].contains(file.relativePath),
                  let handle = result.logs[file.relativePath] else { throw WindowsServicingError.invalidOutput }
            try await copy(handle, to: stage.appendingPathComponent(file.relativePath), file: file, interruptionCheck: interruptionCheck)
        }
        var info = stat()
        guard lstat(stage.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { throw WindowsServicingError.unsafeSource }
        let receipt = CandidateOwnership(candidate: review, device: UInt64(info.st_dev), inode: UInt64(info.st_ino))
        let bytes = try WindowsServicingEncoding.data(receipt)
        let receiptFD = open(stage.appendingPathComponent("receipt.json").path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o400)
        guard receiptFD >= 0 else { throw WindowsServicingError.unsafeSource }
        let handle = FileHandle(fileDescriptor: receiptFD, closeOnDealloc: true)
        defer { try? handle.close() }
        try handle.write(contentsOf: bytes); try handle.synchronize()
        let destination = candidates.appendingPathComponent(result.manifest.jobID.uuidString, isDirectory: true)
        let finalRootFD = try openRoot(); close(finalRootFD)
        var finalStage = stat()
        guard lstat(stage.path, &finalStage) == 0, finalStage.st_dev == initialStage.st_dev,
              finalStage.st_ino == initialStage.st_ino else { throw WindowsServicingError.unsafeSource }
        guard !FileManager.default.fileExists(atPath: destination.path), rename(stage.path, destination.path) == 0 else { throw WindowsServicingError.unsafeSource }
        committed = true
        let parentFD = open(candidates.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard parentFD >= 0 else { throw WindowsServicingError.unsafeSource }
        defer { close(parentFD) }; guard fsync(parentFD) == 0 else { throw WindowsServicingError.unsafeSource }
        return review
    }
    private func cleanupStage(path: URL, descriptor: Int32, initial: stat) throws {
        var named = stat(); var retained = stat()
        guard lstat(path.path, &named) == 0, fstat(descriptor, &retained) == 0,
              named.st_dev == initial.st_dev, named.st_ino == initial.st_ino,
              retained.st_dev == initial.st_dev, retained.st_ino == initial.st_ino,
              named.st_mode & S_IFMT == S_IFDIR, named.st_uid == geteuid(),
              Set(try FileManager.default.contentsOfDirectory(atPath: path.path))
                .isSubset(of: ["derived.wim", "receipt.json", "ownership.json", "dism.log", "driver-verification.json"]) else {
            throw WindowsServicingError.unsafeSource
        }
        for name in ["derived.wim", "receipt.json", "ownership.json", "dism.log", "driver-verification.json"] {
            var leaf = stat()
            if fstatat(descriptor, name, &leaf, AT_SYMLINK_NOFOLLOW) != 0 {
                if errno == ENOENT { continue }
                throw WindowsServicingError.unsafeSource
            }
            guard leaf.st_mode & S_IFMT == S_IFREG, leaf.st_uid == geteuid(), leaf.st_nlink == 1,
                  unlinkat(descriptor, name, 0) == 0 else { throw WindowsServicingError.unsafeSource }
        }
        guard rmdir(path.path) == 0 else { throw WindowsServicingError.unsafeSource }
    }
    func cleanupPendingCandidateStage(jobID: UUID, expectedManifestSHA256: String) throws {
        let stage = root.appendingPathComponent("Candidates/.candidate-\(jobID.uuidString)", isDirectory: true)
        let descriptor = open(stage.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if descriptor < 0 && errno == ENOENT { return }
        guard descriptor >= 0 else { throw WindowsServicingError.unsafeSource }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o077 == 0 else { throw WindowsServicingError.unsafeSource }
        let marker = openat(descriptor, "ownership.json", O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        if marker < 0 && errno == ENOENT {
            // A crash between exclusive mkdir and the first marker can leave
            // only an empty directory; rmdir cannot delete user files.
            guard (try FileManager.default.contentsOfDirectory(atPath: stage.path)).isEmpty,
                  rmdir(stage.path) == 0 else { throw WindowsServicingError.unsafeSource }
            return
        }
        guard marker >= 0 else { throw WindowsServicingError.unsafeSource }
        let handle = FileHandle(fileDescriptor: marker, closeOnDealloc: true); defer { try? handle.close() }
        let seal = try ReadOnlyISODescriptorVerifier.seal(descriptor: marker, failureMessage: "Candidate-stage ownership is missing.")
        guard seal.byteCount > 0, seal.byteCount <= 16 * 1_024, seal.ownerUserID == geteuid(),
              seal.mode & 0o077 == 0 else { throw WindowsServicingError.unsafeSource }
        let ownership = try JSONDecoder().decode(StageOwnership.self, from: handle.readToEnd() ?? Data())
        guard ownership.jobID == jobID, ownership.manifestSHA256 == expectedManifestSHA256,
              ownership.device == UInt64(info.st_dev), ownership.inode == UInt64(info.st_ino) else { throw WindowsServicingError.unsafeSource }
        try cleanupStage(path: stage, descriptor: descriptor, initial: info)
    }
    func hasPendingCandidateStage(jobID: UUID) -> Bool {
        var info = stat()
        return lstat(root.appendingPathComponent("Candidates/.candidate-\(jobID.uuidString)").path, &info) == 0
    }
    func candidateReceipts() throws -> [WindowsServicingCandidateReview] {
        let candidates = root.appendingPathComponent("Candidates", isDirectory: true)
        let names = try FileManager.default.contentsOfDirectory(atPath: candidates.path)
        guard names.count <= 128 else { throw WindowsServicingError.invalidOutput }
        var found: [WindowsServicingCandidateReview] = []
        for name in names {
            guard let id = UUID(uuidString: name), id.uuidString == name else { continue }
            let path = candidates.appendingPathComponent(name, isDirectory: true)
            let file = try openReadOnly(path.appendingPathComponent("receipt.json")); defer { try? file.close() }
            let seal = try ReadOnlyISODescriptorVerifier.seal(descriptor: file.fileDescriptor, failureMessage: "Candidate receipt is missing.")
            guard seal.byteCount > 0, seal.byteCount <= 1_024 * 1_024 else { throw WindowsServicingError.invalidOutput }
            let ownership = try JSONDecoder().decode(CandidateOwnership.self, from: file.readToEnd() ?? Data())
            var info = stat()
            guard ownership.candidate.id == id, lstat(path.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
                  info.st_uid == geteuid(), info.st_mode & 0o077 == 0, ownership.device == UInt64(info.st_dev),
                  ownership.inode == UInt64(info.st_ino) else { throw WindowsServicingError.invalidOutput }
            found.append(ownership.candidate)
        }
        return found
    }
    func removeCandidate(id: UUID) throws {
        try recoverPendingCandidateDeletion()
        let path = root.appendingPathComponent("Candidates/\(id.uuidString)", isDirectory: true)
        let receiptHandle = try openReadOnly(path.appendingPathComponent("receipt.json")); defer { try? receiptHandle.close() }
        let seal = try ReadOnlyISODescriptorVerifier.seal(descriptor: receiptHandle.fileDescriptor, failureMessage: "Candidate receipt is missing.")
        guard seal.byteCount > 0, seal.byteCount <= 1_024 * 1_024 else { throw WindowsServicingError.unsafeSource }
        let receiptBytes = try receiptHandle.readToEnd() ?? Data()
        guard receiptBytes.count == seal.byteCount,
              try ReadOnlyISODescriptorVerifier.seal(descriptor: receiptHandle.fileDescriptor, failureMessage: "Candidate receipt changed.") == seal else {
            throw WindowsServicingError.sourceChanged
        }
        let receipt = try JSONDecoder().decode(CandidateOwnership.self, from: receiptBytes)
        var info = stat()
        guard receipt.candidate.id == id, lstat(path.path, &info) == 0,
              info.st_mode & S_IFMT == S_IFDIR, info.st_uid == geteuid(), info.st_mode & 0o077 == 0,
              UInt64(info.st_dev) == receipt.device, UInt64(info.st_ino) == receipt.inode,
              Set(try FileManager.default.contentsOfDirectory(atPath: path.path)) == ["derived.wim", "receipt.json", "ownership.json", "dism.log", "driver-verification.json"] else {
            throw WindowsServicingError.unsafeSource
        }
        // Record exact ownership before removing visibility. The separate
        // intent survives deletion of receipt.json and resumes partial cleanup.
        try write(CandidateDeletion(id: id, device: receipt.device, inode: receipt.inode,
            receiptSHA256: WindowsServicingEncoding.sha256(receiptBytes)), name: "candidate-deletion.json")
        try recoverPendingCandidateDeletion()
    }
    func recoverPendingCandidateDeletion() throws {
        guard let intent = try read(CandidateDeletion.self, name: "candidate-deletion.json") else { return }
        guard intent.device > 0, intent.inode > 0, WindowsServicingEncoding.isDigest(intent.receiptSHA256) else {
            throw WindowsServicingError.unsafeSource
        }
        let rootFD = try openRoot(); defer { close(rootFD) }
        let parent = openat(rootFD, "Candidates", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard parent >= 0 else { throw WindowsServicingError.unsafeSource }; defer { close(parent) }
        let original = intent.id.uuidString
        let tombstone = ".discard-" + original
        var originalInfo = stat(); var removedInfo = stat()
        let hasOriginal = fstatat(parent, original, &originalInfo, AT_SYMLINK_NOFOLLOW) == 0
        if !hasOriginal && errno != ENOENT { throw WindowsServicingError.unsafeSource }
        let hasRemoved = fstatat(parent, tombstone, &removedInfo, AT_SYMLINK_NOFOLLOW) == 0
        if !hasRemoved && errno != ENOENT { throw WindowsServicingError.unsafeSource }
        guard !(hasOriginal && hasRemoved) else { throw WindowsServicingError.unsafeSource }
        if hasOriginal {
            try validateDeletionDirectory(originalInfo, intent: intent)
            let receipt = try openReadOnly(root.appendingPathComponent("Candidates/\(original)/receipt.json"))
            defer { try? receipt.close() }
            let receiptSeal = try ReadOnlyISODescriptorVerifier.seal(descriptor: receipt.fileDescriptor,
                failureMessage: "Candidate deletion receipt is missing.")
            guard receiptSeal.byteCount > 0, receiptSeal.byteCount <= 1_024 * 1_024 else {
                throw WindowsServicingError.unsafeSource
            }
            let bytes = try receipt.readToEnd() ?? Data()
            guard bytes.count == receiptSeal.byteCount, WindowsServicingEncoding.sha256(bytes) == intent.receiptSHA256,
                  try ReadOnlyISODescriptorVerifier.seal(descriptor: receipt.fileDescriptor,
                    failureMessage: "Candidate deletion receipt changed.") == receiptSeal,
                  renameat(parent, original, parent, tombstone) == 0, fsync(parent) == 0 else {
                throw WindowsServicingError.unsafeSource
            }
        }
        if hasOriginal || hasRemoved {
            let directory = openat(parent, tombstone, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard directory >= 0 else { throw WindowsServicingError.unsafeSource }; defer { close(directory) }
            var info = stat()
            guard fstat(directory, &info) == 0 else { throw WindowsServicingError.unsafeSource }
            try validateDeletionDirectory(info, intent: intent)
            let path = root.appendingPathComponent("Candidates/\(tombstone)", isDirectory: true)
            let names = try FileManager.default.contentsOfDirectory(atPath: path.path)
            let allowed = Set(["derived.wim", "receipt.json", "ownership.json", "dism.log", "driver-verification.json"])
            guard Set(names).isSubset(of: allowed) else { throw WindowsServicingError.unsafeSource }
            // Validate every remaining entry before unlinking any of them.
            for name in names {
                var leaf = stat()
                guard fstatat(directory, name, &leaf, AT_SYMLINK_NOFOLLOW) == 0,
                      leaf.st_mode & S_IFMT == S_IFREG, leaf.st_uid == geteuid(), leaf.st_nlink == 1 else {
                    throw WindowsServicingError.unsafeSource
                }
            }
            for name in names {
                guard unlinkat(directory, name, 0) == 0 else { throw WindowsServicingError.unsafeSource }
            }
            var named = stat()
            guard fstatat(parent, tombstone, &named, AT_SYMLINK_NOFOLLOW) == 0,
                  named.st_dev == info.st_dev, named.st_ino == info.st_ino,
                  unlinkat(parent, tombstone, AT_REMOVEDIR) == 0, fsync(parent) == 0 else {
                throw WindowsServicingError.unsafeSource
            }
        }
        // If both directories are absent, a prior cleanup reached rmdir and
        // only this durable intent remains. No existing source is adopted.
        guard unlinkat(rootFD, "candidate-deletion.json", 0) == 0, fsync(rootFD) == 0 else {
            throw WindowsServicingError.unsafeSource
        }
    }
    private func validateDeletionDirectory(_ info: stat, intent: CandidateDeletion) throws {
        guard info.st_mode & S_IFMT == S_IFDIR, info.st_uid == geteuid(), info.st_mode & 0o077 == 0,
              UInt64(info.st_dev) == intent.device, UInt64(info.st_ino) == intent.inode else {
            throw WindowsServicingError.unsafeSource
        }
    }
    private func openRoot() throws -> Int32 {
        let descriptor = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw WindowsServicingError.unsafeSource }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0, metadata.st_dev == device, metadata.st_ino == inode,
              metadata.st_uid == geteuid(), metadata.st_mode & 0o077 == 0 else {
            close(descriptor); throw WindowsServicingError.unsafeSource
        }
        return descriptor
    }
    private func validateName(_ name: String) throws {
        guard !name.isEmpty, name != ".", name != "..", name.utf8.count <= 128,
              name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-._".contains($0)) }) else {
            throw WindowsServicingError.unsafeSource
        }
    }
    @concurrent
    private func copy(_ input: FileHandle, to url: URL, file: WindowsServicingFile,
                      interruptionCheck: @Sendable () throws -> Void) async throws {
        let initial = try ReadOnlyISODescriptorVerifier.seal(descriptor: input.fileDescriptor, failureMessage: "Derived output changed.")
        guard initial.byteCount == file.byteCount else { throw WindowsServicingError.invalidOutput }
        let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o400)
        guard fd >= 0 else { throw WindowsServicingError.unsafeSource }; defer { close(fd) }
        var offset: Int64 = 0; var hash = SHA256(); var bytes = [UInt8](repeating: 0, count: 4 * 1_024 * 1_024)
        while offset < file.byteCount {
            try interruptionCheck()
            let requested = min(bytes.count, Int(file.byteCount - offset))
            let count = bytes.withUnsafeMutableBytes { pread(input.fileDescriptor, $0.baseAddress, requested, off_t(offset)) }
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { throw WindowsServicingError.invalidOutput }
            bytes.withUnsafeBytes { hash.update(bufferPointer: .init(start: $0.baseAddress, count: count)) }
            var written = 0
            while written < count {
                let size = bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress!.advanced(by: written), count - written) }
                if size < 0 && errno == EINTR { continue }
                guard size > 0 else { throw WindowsServicingError.unsafeSource }; written += size
            }
            offset += Int64(count)
        }
        guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == file.sha256,
              try ReadOnlyISODescriptorVerifier.seal(descriptor: input.fileDescriptor, failureMessage: "Derived output changed.") == initial,
              fsync(fd) == 0 else { throw WindowsServicingError.invalidOutput }
    }
}
