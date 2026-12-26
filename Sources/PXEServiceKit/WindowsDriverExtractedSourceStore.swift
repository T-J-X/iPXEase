import CryptoKit
import Darwin
import Foundation
import PXECore

struct StoredWindowsDriverExtractedSource: Codable, Sendable {
    let review: WindowsDriverExtractedSourceReview
    let resultPayload: Data
    let resultSignature: Data
    let contextPayload: Data
    let contextSignature: Data
    let device: UInt64
    let inode: UInt64
}

/// Private retained, unqualified source bytes. Metadata and cleanup bind the
/// same owned directory inode; source archives never enter the target list.
final class WindowsDriverExtractedSourceStore: @unchecked Sendable {
    let root: URL
    private let device: dev_t
    private let inode: ino_t
    private let availableCapacity: @Sendable (URL) throws -> Int64?
    static let maximumReceiptBytes = 12 * 1_024 * 1_024
    init(root: URL, availableCapacity: @escaping @Sendable (URL) throws -> Int64? = {
        try $0.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
    }) throws {
        guard root.isFileURL, root == root.standardizedFileURL, root.resolvingSymlinksInPath() == root else {
            throw WindowsServicingError.unsafeSource
        }
        if mkdir(root.path, 0o700) != 0 && errno != EEXIST { throw WindowsServicingError.unsafeSource }
        var info = stat()
        guard lstat(root.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              info.st_uid == geteuid(), info.st_mode & 0o077 == 0 else { throw WindowsServicingError.unsafeSource }
        self.root = root; device = info.st_dev; inode = info.st_ino
        self.availableCapacity = availableCapacity
        try recoverDeletion()
    }
    func reviews() throws -> [StoredWindowsDriverExtractedSource] {
        let fd = try openRoot(); defer { close(fd) }
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path)
        guard names.count <= 64 else { throw WindowsServicingError.invalidOutput }
        var result: [StoredWindowsDriverExtractedSource] = []
        for name in names {
            guard let id = UUID(uuidString: name), id.uuidString == name else { continue }
            let directory = try openDirectory(fd, name: name); defer { close(directory) }
            let receipt = try read(StoredWindowsDriverExtractedSource.self, directory: directory, name: "receipt.json")
            try validate(receipt, id: id, directory: directory)
            result.append(receipt)
        }
        guard result.count <= 16 else { throw WindowsServicingError.invalidOutput }
        return result
    }
    func persist(_ value: VerifiedWindowsDriverArchiveResult,
                 interruptionCheck: @escaping @Sendable () throws -> Void = { try Task.checkCancellation() }) async throws -> StoredWindowsDriverExtractedSource {
        let parent = try openRoot(); defer { close(parent) }
        let id = value.review.id
        let name = ".staging-" + id.uuidString
        guard mkdirat(parent, name, 0o700) == 0 else { throw WindowsServicingError.unsafeSource }
        let directory = try openDirectory(parent, name: name); defer { close(directory) }
        var info = stat(); guard fstat(directory, &info) == 0 else { throw WindowsServicingError.unsafeSource }
        let record = StoredWindowsDriverExtractedSource(review: value.review,
            resultPayload: value.exchange.envelope.payload, resultSignature: value.exchange.envelope.signature,
            contextPayload: value.context.payload, contextSignature: value.context.signature,
            device: UInt64(info.st_dev), inode: UInt64(info.st_ino))
        var committed = false
        defer { if !committed { try? cleanup(record, name: name, parent: parent) } }
        try write(record, directory: directory, name: "ownership.json")
        guard let capacity = try availableCapacity(root),
            capacity >= value.review.result.files.reduce(Int64(0), { $0 + $1.byteCount }) + 10 * 1_024 * 1_024 * 1_024 else {
            throw WindowsServicingError.invalidOutput
        }
        guard mkdirat(directory, "files", 0o700) == 0 else { throw WindowsServicingError.unsafeSource }
        let files = try openDirectory(directory, name: "files"); defer { close(files) }
        for file in value.review.result.files {
            try interruptionCheck()
            let input = try WindowsDriverArchiveCoordinator.openMember(file.relativePath, directory: value.exchange.directory)
            defer { try? input.close() }
            try await copy(input, to: files, relativePath: file.relativePath, expected: file, interruptionCheck: interruptionCheck)
        }
        try write(record, directory: directory, name: "receipt.json")
        try validate(record, id: id, directory: directory)
        var existing = stat()
        guard fstatat(parent, id.uuidString, &existing, AT_SYMLINK_NOFOLLOW) != 0, errno == ENOENT,
              renameatx_np(parent, name, parent, id.uuidString, UInt32(RENAME_EXCL)) == 0,
              fsync(parent) == 0 else { throw WindowsServicingError.unsafeSource }
        committed = true; return record
    }
    func cleanupPartial(id: UUID) throws {
        let parent = try openRoot(); defer { close(parent) }
        let name = ".staging-" + id.uuidString
        let fd = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if fd < 0 && errno == ENOENT { return }
        guard fd >= 0 else { throw WindowsServicingError.unsafeSource }; defer { close(fd) }
        var marker = stat()
        if fstatat(fd, "ownership.json", &marker, AT_SYMLINK_NOFOLLOW) != 0 && errno == ENOENT {
            // No ownership receipt means only an empty just-created directory
            // can be removed; rmdir refuses any unrecorded contents.
            guard unlinkat(parent, name, AT_REMOVEDIR) == 0 else { throw WindowsServicingError.unsafeSource }
            return
        }
        let record = try read(StoredWindowsDriverExtractedSource.self, directory: fd, name: "ownership.json")
        try validate(record, id: id, directory: fd)
        try cleanup(record, name: name, parent: parent)
    }
    func verify(_ record: StoredWindowsDriverExtractedSource) async throws -> WindowsDriverSourceInspection {
        let parent = try openRoot(); defer { close(parent) }
        let directory = try openDirectory(parent, name: record.review.id.uuidString); defer { close(directory) }
        let current = try read(StoredWindowsDriverExtractedSource.self, directory: directory, name: "receipt.json")
        guard try WindowsServicingEncoding.data(current) == WindowsServicingEncoding.data(record) else { throw WindowsServicingError.sourceChanged }
        try validate(record, id: record.review.id, directory: directory)
        let files = try openDirectory(directory, name: "files")
        let handle = FileHandle(fileDescriptor: files, closeOnDealloc: true); defer { try? handle.close() }
        try validateTree(files, prefix: "", allowed: Set(record.review.result.files.map(\.relativePath)))
        for file in record.review.result.files {
            let member = try WindowsDriverArchiveCoordinator.openMember(file.relativePath, directory: handle)
            defer { try? member.close() }
            _ = try await ReadOnlyISODescriptorVerifier.verify(descriptor: member.fileDescriptor,
                expectedByteCount: file.byteCount, expectedSHA256: file.sha256, label: "retained extracted source")
        }
        let url = root.appendingPathComponent(record.review.id.uuidString + "/files", isDirectory: true)
        let inspection = try WindowsDriverInventory.inspect(url: url)
        guard Set(inspection.records.map(\.relativePath)) ==
            Set(record.review.result.files.filter { $0.relativePath.lowercased().hasSuffix(".inf") }.map(\.relativePath)) else {
            throw WindowsServicingError.invalidWorkerEvidence
        }
        return inspection
    }
    func prepareFlatPackage(_ record: StoredWindowsDriverExtractedSource, infRelativePath: String) async throws -> URL {
        _ = try await verify(record)
        guard let package = record.review.result.inventory.packages.first(where: { $0.inf.relativePath == infRelativePath }) else {
            throw WindowsServicingError.invalidSelection
        }
        let selected = [package.inf, package.catalog] + package.payload
        let infParent = (package.inf.relativePath as NSString).deletingLastPathComponent
        guard selected.count <= WindowsDriverPayloadImporter.maximumFiles,
              selected.allSatisfy({ ($0.relativePath as NSString).deletingLastPathComponent == infParent &&
                  $0.byteCount <= WindowsDriverPayloadImporter.maximumFileBytes }),
              selected.reduce(Int64(0), { $0 + $1.byteCount }) <= WindowsDriverPayloadImporter.maximumPackageBytes else {
            throw ServiceError.invalidConfiguration("This selected closure needs nested files or exceeds the flat package delivery limit. Use trusted external package preparation.")
        }
        let parent = try openRoot(); defer { close(parent) }
        let directory = try openDirectory(parent, name: record.review.id.uuidString); defer { close(directory) }
        try validate(record, id: record.review.id, directory: directory)
        let packagesName = "Packages"
        if mkdirat(directory, packagesName, 0o700) != 0 && errno != EEXIST { throw WindowsServicingError.unsafeSource }
        let packages = try openDirectory(directory, name: packagesName); defer { close(packages) }
        let name = WindowsServicingEncoding.sha256(Data(infRelativePath.utf8))
        var info = stat()
        let exists = fstatat(packages, name, &info, AT_SYMLINK_NOFOLLOW) == 0
        if !exists && errno != ENOENT { throw WindowsServicingError.unsafeSource }
        if !exists {
            let stage = ".package-" + UUID().uuidString
            guard mkdirat(packages, stage, 0o700) == 0 else { throw WindowsServicingError.unsafeSource }
            let destination = try openDirectory(packages, name: stage); defer { close(destination) }
            var committed = false
            defer {
                if !committed {
                    for file in selected { _ = unlinkat(destination, (file.relativePath as NSString).lastPathComponent, 0) }
                    _ = unlinkat(packages, stage, AT_REMOVEDIR)
                }
            }
            let source = try openDirectory(directory, name: "files")
            let handle = FileHandle(fileDescriptor: source, closeOnDealloc: true); defer { try? handle.close() }
            for file in selected {
                let member = try WindowsDriverArchiveCoordinator.openMember(file.relativePath, directory: handle); defer { try? member.close() }
                try await copy(member, to: destination, relativePath: (file.relativePath as NSString).lastPathComponent, expected: file)
            }
            guard renameatx_np(packages, stage, packages, name, UInt32(RENAME_EXCL)) == 0, fsync(packages) == 0 else { throw WindowsServicingError.unsafeSource }
            committed = true
        }
        let folder = try openDirectory(packages, name: name)
        let packageHandle = FileHandle(fileDescriptor: folder, closeOnDealloc: true); defer { try? packageHandle.close() }
        guard Set(try names(folder)) == Set(selected.map { ($0.relativePath as NSString).lastPathComponent }) else {
            throw WindowsServicingError.sourceChanged
        }
        for file in selected {
            let member = try WindowsDriverArchiveCoordinator.openMember((file.relativePath as NSString).lastPathComponent, directory: packageHandle)
            defer { try? member.close() }
            _ = try await ReadOnlyISODescriptorVerifier.verify(descriptor: member.fileDescriptor,
                expectedByteCount: file.byteCount, expectedSHA256: file.sha256, label: "exact selected flat package")
        }
        return root.appendingPathComponent(record.review.id.uuidString + "/Packages/" + name, isDirectory: true)
    }
    func discard(_ record: StoredWindowsDriverExtractedSource) throws {
        try recoverDeletion()
        let parent = try openRoot(); defer { close(parent) }
        let directory = try openDirectory(parent, name: record.review.id.uuidString); defer { close(directory) }
        try validate(record, id: record.review.id, directory: directory)
        let current = try read(StoredWindowsDriverExtractedSource.self, directory: directory, name: "receipt.json")
        guard try WindowsServicingEncoding.data(current) == WindowsServicingEncoding.data(record) else { throw WindowsServicingError.sourceChanged }
        try preflightCleanup(record, directory: directory)
        try write(record, directory: parent, name: ".deletion.json")
        try recoverDeletion()
    }
    private func recoverDeletion() throws {
        let parent = try openRoot(); defer { close(parent) }
        var marker = stat()
        if fstatat(parent, ".deletion.json", &marker, AT_SYMLINK_NOFOLLOW) != 0 && errno == ENOENT { return }
        let record = try read(StoredWindowsDriverExtractedSource.self, directory: parent, name: ".deletion.json")
        let original = record.review.id.uuidString; let tombstone = ".discard-" + original
        var a = stat(); var b = stat()
        let exists = fstatat(parent, original, &a, AT_SYMLINK_NOFOLLOW) == 0
        if !exists && errno != ENOENT { throw WindowsServicingError.unsafeSource }
        let removed = fstatat(parent, tombstone, &b, AT_SYMLINK_NOFOLLOW) == 0
        if !removed && errno != ENOENT { throw WindowsServicingError.unsafeSource }
        guard !(exists && removed) else { throw WindowsServicingError.unsafeSource }
        if exists {
            let directory = try openDirectory(parent, name: original); defer { close(directory) }
            try validate(record, id: record.review.id, directory: directory)
            let current = try read(StoredWindowsDriverExtractedSource.self, directory: directory, name: "receipt.json")
            guard try WindowsServicingEncoding.data(current) == WindowsServicingEncoding.data(record),
                  renameatx_np(parent, original, parent, tombstone, UInt32(RENAME_EXCL)) == 0,
                  fsync(parent) == 0 else { throw WindowsServicingError.unsafeSource }
        }
        if exists || removed { try cleanup(record, name: tombstone, parent: parent) }
        guard unlinkat(parent, ".deletion.json", 0) == 0, fsync(parent) == 0 else { throw WindowsServicingError.unsafeSource }
    }
    private func validate(_ record: StoredWindowsDriverExtractedSource, id: UUID, directory: Int32) throws {
        guard record.resultPayload.count <= WindowsDriverArchiveEvidence.maximumPayloadBytes,
              record.contextPayload.count <= 256 * 1_024, [64, 384].contains(record.resultSignature.count),
              [64, 384].contains(record.contextSignature.count),
              record.review.receiptSHA256 == WindowsServicingEncoding.sha256(record.resultPayload),
              try WindowsServicingEncoding.data(record.review.result) == record.resultPayload else {
            throw WindowsServicingError.invalidWorkerEvidence
        }
        let context = try JSONDecoder().decode(WindowsDriverExtractionContext.self, from: record.contextPayload)
        guard try WindowsServicingEncoding.data(context) == record.contextPayload else { throw WindowsServicingError.invalidWorkerEvidence }
        try WindowsDriverArchiveEvidence.validate(record.review.result, context: context, request: record.review.request)
        var info = stat()
        guard record.review.id == id, fstat(directory, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              info.st_uid == geteuid(), info.st_mode & 0o077 == 0,
              UInt64(info.st_dev) == record.device, UInt64(info.st_ino) == record.inode else { throw WindowsServicingError.unsafeSource }
    }
    private func cleanup(_ record: StoredWindowsDriverExtractedSource, name: String, parent: Int32) throws {
        let directory = try openDirectory(parent, name: name); defer { close(directory) }
        try validate(record, id: record.review.id, directory: directory)
        try preflightCleanup(record, directory: directory)
        try cleanupPackages(record, directory: directory)
        let filesFD = openat(directory, "files", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if filesFD >= 0 {
            defer { close(filesFD) }
            for file in record.review.result.files {
                try WindowsDriverArchiveEvidence.validatePath(file.relativePath)
                var current = dup(filesFD); guard current >= 0 else { throw WindowsServicingError.unsafeSource }
                let parts = file.relativePath.split(separator: "/").map(String.init)
                var missing = false
                for part in parts.dropLast() {
                    let next = openat(current, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                    if next < 0 && errno == ENOENT { missing = true; break }
                    guard next >= 0 else { close(current); throw WindowsServicingError.unsafeSource }
                    close(current); current = next
                }
                if !missing, let leaf = parts.last {
                    var metadata = stat()
                    if fstatat(current, leaf, &metadata, AT_SYMLINK_NOFOLLOW) == 0 {
                        guard metadata.st_mode & S_IFMT == S_IFREG, metadata.st_uid == geteuid(), metadata.st_nlink == 1,
                              unlinkat(current, leaf, 0) == 0 else { close(current); throw WindowsServicingError.unsafeSource }
                    } else if errno != ENOENT { close(current); throw WindowsServicingError.unsafeSource }
                }
                close(current)
            }
            let parents = Set(record.review.result.files.flatMap { file -> [String] in
                let parts = file.relativePath.split(separator: "/").dropLast()
                return (1...max(1, parts.count)).filter { $0 <= parts.count }.map { parts.prefix($0).joined(separator: "/") }
            })
            for path in parents.sorted(by: { $0.count > $1.count }) {
                // Every parent component is validated, and unlinkat does not
                // traverse an untrusted symlink when its parent is opened below.
                let parts = path.split(separator: "/").map(String.init)
                var current = dup(filesFD); guard current >= 0 else { throw WindowsServicingError.unsafeSource }
                var missing = false
                for part in parts.dropLast() {
                    let next = openat(current, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                    if next < 0 && errno == ENOENT { missing = true; break }
                    guard next >= 0 else { close(current); throw WindowsServicingError.unsafeSource }
                    close(current); current = next
                }
                if !missing, let leaf = parts.last, unlinkat(current, leaf, AT_REMOVEDIR) != 0 && errno != ENOENT {
                    close(current); throw WindowsServicingError.unsafeSource
                }
                close(current)
            }
            guard unlinkat(directory, "files", AT_REMOVEDIR) == 0 else { throw WindowsServicingError.unsafeSource }
        } else if errno != ENOENT { throw WindowsServicingError.unsafeSource }
        for leaf in ["receipt.json", "ownership.json"] {
            var metadata = stat()
            if fstatat(directory, leaf, &metadata, AT_SYMLINK_NOFOLLOW) == 0 {
                guard metadata.st_mode & S_IFMT == S_IFREG, metadata.st_uid == geteuid(), metadata.st_nlink == 1,
                      unlinkat(directory, leaf, 0) == 0 else { throw WindowsServicingError.unsafeSource }
            } else if errno != ENOENT { throw WindowsServicingError.unsafeSource }
        }
        guard unlinkat(parent, name, AT_REMOVEDIR) == 0, fsync(parent) == 0 else { throw WindowsServicingError.unsafeSource }
    }
    private func preflightCleanup(_ record: StoredWindowsDriverExtractedSource, directory: Int32) throws {
        guard Set(try names(directory)).isSubset(of: ["files", "Packages", "receipt.json", "ownership.json"]) else {
            throw WindowsServicingError.unsafeSource
        }
        for leaf in ["receipt.json", "ownership.json"] {
            var info = stat()
            if fstatat(directory, leaf, &info, AT_SYMLINK_NOFOLLOW) == 0 {
                guard info.st_mode & S_IFMT == S_IFREG, info.st_uid == geteuid(), info.st_nlink == 1 else { throw WindowsServicingError.unsafeSource }
            } else if errno != ENOENT { throw WindowsServicingError.unsafeSource }
        }
        let files = openat(directory, "files", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if files >= 0 {
            defer { close(files) }
            try validateTree(files, prefix: "", allowed: Set(record.review.result.files.map(\.relativePath)))
        } else if errno != ENOENT { throw WindowsServicingError.unsafeSource }
        let packages = openat(directory, "Packages", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if packages >= 0 {
            defer { close(packages) }
            let known = Dictionary(uniqueKeysWithValues: record.review.result.inventory.packages.map {
                (WindowsServicingEncoding.sha256(Data($0.inf.relativePath.utf8)), $0)
            })
            for name in try names(packages) {
                guard let package = known[name] else { throw WindowsServicingError.unsafeSource }
                let folder = try openDirectory(packages, name: name); defer { close(folder) }
                try validateTree(folder, prefix: "", allowed: Set(([package.inf, package.catalog] + package.payload)
                    .map { ($0.relativePath as NSString).lastPathComponent }))
            }
        } else if errno != ENOENT { throw WindowsServicingError.unsafeSource }
    }
    private func cleanupPackages(_ record: StoredWindowsDriverExtractedSource, directory: Int32) throws {
        let packages = openat(directory, "Packages", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if packages < 0 && errno == ENOENT { return }
        guard packages >= 0 else { throw WindowsServicingError.unsafeSource }; defer { close(packages) }
        let known = Dictionary(uniqueKeysWithValues: record.review.result.inventory.packages.map {
            (WindowsServicingEncoding.sha256(Data($0.inf.relativePath.utf8)), $0)
        })
        for name in try names(packages) {
            guard let package = known[name] else { throw WindowsServicingError.unsafeSource }
            let folder = try openDirectory(packages, name: name); defer { close(folder) }
            for file in [package.inf, package.catalog] + package.payload {
                let leaf = (file.relativePath as NSString).lastPathComponent
                if unlinkat(folder, leaf, 0) != 0 && errno != ENOENT { throw WindowsServicingError.unsafeSource }
            }
            guard unlinkat(packages, name, AT_REMOVEDIR) == 0 else { throw WindowsServicingError.unsafeSource }
        }
        guard unlinkat(directory, "Packages", AT_REMOVEDIR) == 0 else { throw WindowsServicingError.unsafeSource }
    }
    private func validateTree(_ directory: Int32, prefix: String, allowed: Set<String>) throws {
        for name in try names(directory) {
            let path = prefix.isEmpty ? name : prefix + "/" + name
            try WindowsDriverArchiveEvidence.validatePath(path)
            var info = stat()
            guard fstatat(directory, name, &info, AT_SYMLINK_NOFOLLOW) == 0, info.st_uid == geteuid(),
                  info.st_mode & 0o022 == 0 else { throw WindowsServicingError.unsafeSource }
            if info.st_mode & S_IFMT == S_IFREG {
                guard allowed.contains(path), info.st_nlink == 1 else { throw WindowsServicingError.unsafeSource }
            } else if info.st_mode & S_IFMT == S_IFDIR {
                guard allowed.contains(where: { $0.hasPrefix(path + "/") }) else { throw WindowsServicingError.unsafeSource }
                let child = try openDirectory(directory, name: name); defer { close(child) }
                try validateTree(child, prefix: path, allowed: allowed)
            } else { throw WindowsServicingError.unsafeSource }
        }
    }
    private func names(_ directory: Int32) throws -> [String] {
        let duplicate = dup(directory)
        guard duplicate >= 0 else { throw WindowsServicingError.unsafeSource }
        guard let stream = fdopendir(duplicate) else { close(duplicate); throw WindowsServicingError.unsafeSource }
        defer { closedir(stream) }
        rewinddir(stream)
        var result: [String] = []
        while let entry = readdir(stream) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) { String(cString: $0) }
            }
            if name == "." || name == ".." { continue }
            guard result.count < 4_096 else { throw WindowsServicingError.invalidOutput }
            result.append(name)
        }
        return result
    }
    private func openRoot() throws -> Int32 {
        let fd = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        var info = stat()
        guard fd >= 0 else { throw WindowsServicingError.unsafeSource }
        guard fstat(fd, &info) == 0, info.st_dev == device, info.st_ino == inode, info.st_uid == geteuid(),
              info.st_mode & 0o077 == 0 else { close(fd); throw WindowsServicingError.unsafeSource }
        return fd
    }
    private func openDirectory(_ parent: Int32, name: String) throws -> Int32 {
        let fd = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        var info = stat()
        guard fd >= 0 else { throw WindowsServicingError.unsafeSource }
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o077 == 0 else {
            close(fd); throw WindowsServicingError.unsafeSource
        }
        return fd
    }
    private func read<T: Decodable>(_ type: T.Type, directory: Int32, name: String) throws -> T {
        let fd = openat(directory, name, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw WindowsServicingError.unsafeSource }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true); defer { try? file.close() }
        let seal = try ReadOnlyISODescriptorVerifier.seal(descriptor: fd, failureMessage: "Extracted-source receipt is missing.")
        guard seal.byteCount > 0, seal.byteCount <= Self.maximumReceiptBytes, seal.ownerUserID == geteuid(),
              seal.linkCount == 1, seal.mode & 0o077 == 0 else { throw WindowsServicingError.invalidWorkerEvidence }
        let bytes = try file.read(upToCount: Self.maximumReceiptBytes + 1) ?? Data()
        guard bytes.count == seal.byteCount,
              try ReadOnlyISODescriptorVerifier.seal(descriptor: fd, failureMessage: "Extracted-source receipt changed.") == seal else {
            throw WindowsServicingError.sourceChanged
        }
        return try JSONDecoder().decode(type, from: bytes)
    }
    private func write<T: Encodable>(_ value: T, directory: Int32, name: String) throws {
        let bytes = try WindowsServicingEncoding.data(value)
        guard bytes.count <= Self.maximumReceiptBytes else { throw WindowsServicingError.invalidWorkerEvidence }
        let temporary = ".metadata-" + UUID().uuidString
        let fd = openat(directory, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o400)
        guard fd >= 0 else { throw WindowsServicingError.unsafeSource }
        var committed = false
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close(); if !committed { _ = unlinkat(directory, temporary, 0) } }
        try file.write(contentsOf: bytes)
        guard fsync(fd) == 0, renameatx_np(directory, temporary, directory, name, UInt32(RENAME_EXCL)) == 0 else {
            throw WindowsServicingError.unsafeSource
        }
        committed = true
        guard fsync(directory) == 0 else { throw WindowsServicingError.unsafeSource }
    }
    @concurrent
    private func copy(_ input: FileHandle, to directory: Int32, relativePath: String, expected: WindowsServicingFile,
                      interruptionCheck: @Sendable () throws -> Void = { try Task.checkCancellation() }) async throws {
        try WindowsDriverArchiveEvidence.validatePath(relativePath)
        let seal = try ReadOnlyISODescriptorVerifier.seal(descriptor: input.fileDescriptor, failureMessage: "Extracted member changed.")
        guard seal.byteCount == expected.byteCount else { throw WindowsServicingError.invalidOutput }
        let parts = relativePath.split(separator: "/").map(String.init)
        var parent = dup(directory); guard parent >= 0 else { throw WindowsServicingError.unsafeSource }; defer { close(parent) }
        for part in parts.dropLast() {
            if mkdirat(parent, part, 0o700) != 0 && errno != EEXIST { throw WindowsServicingError.unsafeSource }
            let next = try openDirectory(parent, name: part); close(parent); parent = next
        }
        guard let leaf = parts.last else { throw WindowsServicingError.unsafeSource }
        let fd = openat(parent, leaf, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o400)
        guard fd >= 0 else { throw WindowsServicingError.unsafeSource }; defer { close(fd) }
        var offset: Int64 = 0; var hash = SHA256(); var buffer = [UInt8](repeating: 0, count: 1_024 * 1_024)
        while offset < expected.byteCount {
            try interruptionCheck()
            let size = min(buffer.count, Int(expected.byteCount - offset))
            let count = buffer.withUnsafeMutableBytes { pread(input.fileDescriptor, $0.baseAddress, size, off_t(offset)) }
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { throw WindowsServicingError.sourceChanged }
            buffer.withUnsafeBytes { hash.update(bufferPointer: .init(start: $0.baseAddress, count: count)) }
            var written = 0
            while written < count {
                let result = buffer.withUnsafeBytes { Darwin.write(fd, $0.baseAddress!.advanced(by: written), count - written) }
                if result < 0 && errno == EINTR { continue }
                guard result > 0 else { throw WindowsServicingError.unsafeSource }; written += result
            }
            offset += Int64(count)
        }
        guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == expected.sha256,
              try ReadOnlyISODescriptorVerifier.seal(descriptor: input.fileDescriptor, failureMessage: "Extracted source changed.") == seal,
              fsync(fd) == 0, fsync(parent) == 0 else { throw WindowsServicingError.sourceChanged }
    }
}
