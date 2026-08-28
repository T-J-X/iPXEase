import Darwin
import Foundation
import OSLog

struct PrivilegedWindowsSMBPublicationSnapshotResult: Equatable, Sendable {
    let root: URL
    let entryCount: Int
    let logicalByteCount: Int64
}

struct PrivilegedWindowsSMBPublicationSnapshotLimits: Equatable, Sendable {
    static let production = PrivilegedWindowsSMBPublicationSnapshotLimits(
        maximumEntryCount: 65_536,
        maximumLogicalByteCount: 16 * 1_024 * 1_024 * 1_024,
        minimumFreeSpaceReserve: 2 * 1_024 * 1_024 * 1_024
    )

    let maximumEntryCount: Int
    let maximumLogicalByteCount: Int64
    let minimumFreeSpaceReserve: Int64
}

struct PrivilegedWindowsSMBPublicationSnapshotFailure: Error, Equatable, Sendable,
    CustomStringConvertible
{
    enum Stage: String, Equatable, Sendable {
        case invalidLimits = "invalid-limits"
        case sourceRootValidation = "source-root-validation"
        case destinationRootValidation = "destination-root-validation"
        case sourceEnumeration = "source-enumeration"
        case unsupportedSourceEntry = "unsupported-source-entry"
        case depthLimit = "depth-limit"
        case entryLimit = "entry-limit"
        case byteLimit = "byte-limit"
        case destinationFilesystem = "destination-filesystem"
        case freeSpace = "free-space"
        case sourceChanged = "source-changed"
        case sourceOpen = "source-open"
        case sourceRead = "source-read"
        case destinationCreate = "destination-create"
        case destinationWrite = "destination-write"
        case destinationSeal = "destination-seal"
        case finalValidation = "final-validation"
    }

    let stage: Stage
    let errnoCode: Int32?

    init(stage: Stage, errnoCode: Int32? = nil) {
        self.stage = stage
        self.errnoCode = errnoCode
    }

    var description: String {
        guard let errnoCode else { return stage.rawValue }
        return "\(stage.rawValue) errno=\(errnoCode)"
    }
}

/// Materializes the qualified optical-media tree as independent APFS files.
///
/// SMB2 exposes POSIX symbolic links as Windows reparse points, while direct
/// content reads from the UDF mount have proven unreliable through macOS smbd.
/// This bounded snapshot avoids both representations. The caller supplies one
/// empty, private, root-owned session directory and removes it on any failure.
enum PrivilegedWindowsSMBPublicationSnapshot {
    private enum EntryKind: Sendable {
        case directory
        case regularFile
    }

    private struct SourceEntry: Sendable {
        let source: URL
        let relativeComponents: [String]
        let kind: EntryKind
        let device: dev_t
        let inode: ino_t
        let byteCount: Int64
        let publicationMode: mode_t
    }

    private static let logger = Logger(
        subsystem: "dev.pxestudio.smb",
        category: "publication-snapshot"
    )
    private static let copyBufferByteCount = 4 * 1_024 * 1_024
    private static let progressIntervalBytes: Int64 = 1 * 1_024 * 1_024 * 1_024
    private static let maximumDirectoryDepth = 64

    static func create(
        from source: URL,
        at destination: URL,
        limits: PrivilegedWindowsSMBPublicationSnapshotLimits = .production
    ) async throws -> PrivilegedWindowsSMBPublicationSnapshotResult {
        let worker = Task.detached(priority: .userInitiated) {
            try createSynchronously(from: source, at: destination, limits: limits)
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    private static func createSynchronously(
        from source: URL,
        at destination: URL,
        limits: PrivilegedWindowsSMBPublicationSnapshotLimits
    ) throws -> PrivilegedWindowsSMBPublicationSnapshotResult {
        guard limits.maximumEntryCount > 0,
              limits.maximumLogicalByteCount > 0,
              limits.minimumFreeSpaceReserve >= 0 else {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(stage: .invalidLimits)
        }
        try Task.checkCancellation()

        let sourceRoot = try validateSourceRoot(source)
        let destinationRoot = try validateDestinationRoot(
            destination,
            excluding: sourceRoot
        )
        var entries: [SourceEntry] = []
        var logicalByteCount: Int64 = 0
        try enumerate(
            sourceRoot,
            relativeComponents: [],
            entries: &entries,
            logicalByteCount: &logicalByteCount,
            limits: limits
        )
        try validateDestinationCapacity(
            destinationRoot,
            logicalByteCount: logicalByteCount,
            reserve: limits.minimumFreeSpaceReserve
        )
        logger.notice(
            "Windows SMB APFS snapshot planned entries=\(entries.count, privacy: .public) bytes=\(logicalByteCount, privacy: .public)"
        )

        var buffer = [UInt8](repeating: 0, count: copyBufferByteCount)
        var copiedBytes: Int64 = 0
        var nextProgress = progressIntervalBytes
        for entry in entries {
            try Task.checkCancellation()
            let target = destinationURL(
                beneath: destinationRoot,
                components: entry.relativeComponents,
                isDirectory: entry.kind == .directory
            )
            switch entry.kind {
            case .directory:
                try createDirectory(for: entry, at: target)
            case .regularFile:
                try copyRegularFile(
                    entry,
                    to: target,
                    buffer: &buffer,
                    copiedBytes: &copiedBytes,
                    nextProgress: &nextProgress,
                    totalBytes: logicalByteCount
                )
            }
        }

        for entry in entries.reversed() where entry.kind == .directory {
            let target = destinationURL(
                beneath: destinationRoot,
                components: entry.relativeComponents,
                isDirectory: true
            )
            try sealDirectory(target)
        }

        do {
            try WindowsSMBClientVisibleSourceValidation.validate(at: destinationRoot)
        } catch {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(stage: .finalValidation)
        }
        guard copiedBytes == logicalByteCount else {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(stage: .finalValidation)
        }
        logger.notice(
            "Windows SMB APFS snapshot completed entries=\(entries.count, privacy: .public) bytes=\(copiedBytes, privacy: .public)"
        )
        return PrivilegedWindowsSMBPublicationSnapshotResult(
            root: destinationRoot,
            entryCount: entries.count,
            logicalByteCount: copiedBytes
        )
    }

    private static func validateSourceRoot(_ source: URL) throws -> URL {
        let standardized = source.standardizedFileURL
        let canonical = standardized.resolvingSymlinksInPath()
        var metadata = stat()
        guard source.isFileURL,
              standardized.path == canonical.path,
              lstat(canonical.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR else {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(
                stage: .sourceRootValidation,
                errnoCode: errno == 0 ? nil : errno
            )
        }
        return canonical
    }

    private static func validateDestinationRoot(
        _ destination: URL,
        excluding source: URL
    ) throws -> URL {
        let standardized = destination.standardizedFileURL
        let canonical = standardized.resolvingSymlinksInPath()
        var metadata = stat()
        guard destination.isFileURL,
              standardized.path == canonical.path,
              canonical.path != source.path,
              !isDescendant(canonical, of: source),
              !isDescendant(source, of: canonical),
              lstat(canonical.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == geteuid(),
              metadata.st_mode & mode_t(0o7777) == mode_t(0o700) else {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(
                stage: .destinationRootValidation,
                errnoCode: errno == 0 ? nil : errno
            )
        }
        let contents: [String]
        do {
            contents = try FileManager.default.contentsOfDirectory(atPath: canonical.path)
        } catch {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(stage: .destinationRootValidation)
        }
        guard contents.isEmpty else {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(stage: .destinationRootValidation)
        }
        return canonical
    }

    private static func enumerate(
        _ directory: URL,
        relativeComponents: [String],
        entries: inout [SourceEntry],
        logicalByteCount: inout Int64,
        limits: PrivilegedWindowsSMBPublicationSnapshotLimits
    ) throws {
        try Task.checkCancellation()
        guard relativeComponents.count < maximumDirectoryDepth else {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(stage: .depthLimit)
        }
        let children: [URL]
        do {
            children = try FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil,
                options: []
            ).sorted {
                $0.lastPathComponent.utf8.lexicographicallyPrecedes($1.lastPathComponent.utf8)
            }
        } catch {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(stage: .sourceEnumeration)
        }

        for child in children {
            try Task.checkCancellation()
            let name = child.lastPathComponent
            guard !name.isEmpty,
                  name != ".",
                  name != "..",
                  !name.contains("/"),
                  name.utf8.count <= 255 else {
                throw PrivilegedWindowsSMBPublicationSnapshotFailure(stage: .unsupportedSourceEntry)
            }
            var metadata = stat()
            guard lstat(child.path, &metadata) == 0 else {
                throw PrivilegedWindowsSMBPublicationSnapshotFailure(
                    stage: .sourceEnumeration,
                    errnoCode: errno
                )
            }
            let kind: EntryKind
            let byteCount: Int64
            switch metadata.st_mode & S_IFMT {
            case S_IFDIR:
                kind = .directory
                byteCount = 0
            case S_IFREG:
                guard metadata.st_size >= 0 else {
                    throw PrivilegedWindowsSMBPublicationSnapshotFailure(stage: .unsupportedSourceEntry)
                }
                kind = .regularFile
                byteCount = metadata.st_size
            default:
                throw PrivilegedWindowsSMBPublicationSnapshotFailure(stage: .unsupportedSourceEntry)
            }
            guard entries.count < limits.maximumEntryCount else {
                throw PrivilegedWindowsSMBPublicationSnapshotFailure(stage: .entryLimit)
            }
            let (newByteCount, overflow) = logicalByteCount.addingReportingOverflow(byteCount)
            guard !overflow, newByteCount <= limits.maximumLogicalByteCount else {
                throw PrivilegedWindowsSMBPublicationSnapshotFailure(stage: .byteLimit)
            }
            logicalByteCount = newByteCount
            let components = relativeComponents + [name]
            let entry = SourceEntry(
                source: child,
                relativeComponents: components,
                kind: kind,
                device: metadata.st_dev,
                inode: metadata.st_ino,
                byteCount: byteCount,
                publicationMode: publicationMode(
                    sourceMode: metadata.st_mode,
                    kind: kind
                )
            )
            entries.append(entry)
            if kind == .directory {
                try enumerate(
                    child,
                    relativeComponents: components,
                    entries: &entries,
                    logicalByteCount: &logicalByteCount,
                    limits: limits
                )
            }
        }
    }

    private static func validateDestinationCapacity(
        _ destination: URL,
        logicalByteCount: Int64,
        reserve: Int64
    ) throws {
        var filesystem = statfs()
        guard statfs(destination.path, &filesystem) == 0 else {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(
                stage: .destinationFilesystem,
                errnoCode: errno
            )
        }
        var typeBuffer = filesystem.f_fstypename
        let capacity = MemoryLayout.size(ofValue: typeBuffer)
        let type = withUnsafePointer(to: &typeBuffer) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: capacity) {
                String(cString: $0)
            }
        }
        guard type.lowercased() == "apfs",
              filesystem.f_flags & UInt32(MNT_LOCAL) == UInt32(MNT_LOCAL),
              filesystem.f_flags & UInt32(MNT_RDONLY) == 0 else {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(stage: .destinationFilesystem)
        }
        let (available, availableOverflow) = UInt64(filesystem.f_bavail)
            .multipliedReportingOverflow(by: UInt64(filesystem.f_bsize))
        let (required, overflow) = UInt64(logicalByteCount).addingReportingOverflow(UInt64(reserve))
        guard !availableOverflow, !overflow, available >= required else {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(stage: .freeSpace)
        }
    }

    private static func createDirectory(for entry: SourceEntry, at destination: URL) throws {
        var sourceMetadata = stat()
        guard lstat(entry.source.path, &sourceMetadata) == 0,
              sourceMetadata.st_mode & S_IFMT == S_IFDIR,
              sourceMetadata.st_dev == entry.device,
              sourceMetadata.st_ino == entry.inode else {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(stage: .sourceChanged)
        }
        guard mkdir(destination.path, mode_t(0o700)) == 0 else {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(
                stage: .destinationCreate,
                errnoCode: errno
            )
        }
        var destinationMetadata = stat()
        guard lstat(destination.path, &destinationMetadata) == 0,
              destinationMetadata.st_mode & S_IFMT == S_IFDIR,
              destinationMetadata.st_uid == geteuid(),
              destinationMetadata.st_mode & mode_t(0o7777) == mode_t(0o700) else {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(stage: .destinationCreate)
        }
    }

    private static func copyRegularFile(
        _ entry: SourceEntry,
        to destination: URL,
        buffer: inout [UInt8],
        copiedBytes: inout Int64,
        nextProgress: inout Int64,
        totalBytes: Int64
    ) throws {
        let sourceDescriptor = open(entry.source.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard sourceDescriptor >= 0 else {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(
                stage: .sourceOpen,
                errnoCode: errno
            )
        }
        var sourceOpen = true
        defer { if sourceOpen { _ = close(sourceDescriptor) } }
        var sourceMetadata = stat()
        guard fstat(sourceDescriptor, &sourceMetadata) == 0,
              sourceMetadata.st_mode & S_IFMT == S_IFREG,
              sourceMetadata.st_dev == entry.device,
              sourceMetadata.st_ino == entry.inode,
              sourceMetadata.st_size == entry.byteCount,
              publicationMode(
                  sourceMode: sourceMetadata.st_mode,
                  kind: .regularFile
              ) == entry.publicationMode else {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(stage: .sourceChanged)
        }

        let destinationDescriptor = open(
            destination.path,
            O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW,
            mode_t(0o600)
        )
        guard destinationDescriptor >= 0 else {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(
                stage: .destinationCreate,
                errnoCode: errno
            )
        }
        var destinationOpen = true
        defer { if destinationOpen { _ = close(destinationDescriptor) } }

        var fileByteCount: Int64 = 0
        while true {
            try Task.checkCancellation()
            let readCount = buffer.withUnsafeMutableBytes { rawBuffer in
                read(sourceDescriptor, rawBuffer.baseAddress, rawBuffer.count)
            }
            if readCount == 0 { break }
            guard readCount > 0 else {
                if errno == EINTR { continue }
                throw PrivilegedWindowsSMBPublicationSnapshotFailure(
                    stage: .sourceRead,
                    errnoCode: errno
                )
            }
            fileByteCount += Int64(readCount)
            var written = 0
            while written < readCount {
                try Task.checkCancellation()
                let writeCount = buffer.withUnsafeBytes { rawBuffer in
                    write(
                        destinationDescriptor,
                        rawBuffer.baseAddress?.advanced(by: written),
                        readCount - written
                    )
                }
                guard writeCount > 0 else {
                    if writeCount < 0, errno == EINTR { continue }
                    throw PrivilegedWindowsSMBPublicationSnapshotFailure(
                        stage: .destinationWrite,
                        errnoCode: errno
                    )
                }
                written += writeCount
                copiedBytes += Int64(writeCount)
                if copiedBytes >= nextProgress {
                    let reportedBytes = copiedBytes
                    logger.notice(
                        "Windows SMB APFS snapshot progress bytes=\(reportedBytes, privacy: .public) total=\(totalBytes, privacy: .public)"
                    )
                    repeat { nextProgress += progressIntervalBytes }
                    while copiedBytes >= nextProgress
                }
            }
        }
        guard fileByteCount == entry.byteCount,
              fchmod(destinationDescriptor, entry.publicationMode) == 0 else {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(
                stage: .destinationSeal,
                errnoCode: errno == 0 ? nil : errno
            )
        }
        while fsync(destinationDescriptor) != 0 {
            if errno == EINTR { continue }
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(
                stage: .destinationSeal,
                errnoCode: errno
            )
        }
        var destinationMetadata = stat()
        guard fstat(destinationDescriptor, &destinationMetadata) == 0,
              destinationMetadata.st_mode & S_IFMT == S_IFREG,
              destinationMetadata.st_uid == geteuid(),
              destinationMetadata.st_nlink == 1,
              destinationMetadata.st_size == entry.byteCount,
              destinationMetadata.st_mode & mode_t(0o7777) == entry.publicationMode else {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(stage: .destinationSeal)
        }
        let destinationCloseStatus = close(destinationDescriptor)
        destinationOpen = false
        guard destinationCloseStatus == 0 else {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(
                stage: .destinationSeal,
                errnoCode: errno
            )
        }
        let sourceCloseStatus = close(sourceDescriptor)
        sourceOpen = false
        guard sourceCloseStatus == 0 else {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(
                stage: .sourceRead,
                errnoCode: errno
            )
        }

        var finalSourceMetadata = stat()
        var finalDestinationMetadata = stat()
        guard lstat(entry.source.path, &finalSourceMetadata) == 0,
              finalSourceMetadata.st_mode & S_IFMT == S_IFREG,
              finalSourceMetadata.st_dev == entry.device,
              finalSourceMetadata.st_ino == entry.inode,
              finalSourceMetadata.st_size == entry.byteCount,
              publicationMode(
                  sourceMode: finalSourceMetadata.st_mode,
                  kind: .regularFile
              ) == entry.publicationMode,
              lstat(destination.path, &finalDestinationMetadata) == 0,
              finalDestinationMetadata.st_mode & S_IFMT == S_IFREG,
              finalDestinationMetadata.st_dev == destinationMetadata.st_dev,
              finalDestinationMetadata.st_ino == destinationMetadata.st_ino,
              finalDestinationMetadata.st_size == entry.byteCount,
              finalDestinationMetadata.st_nlink == 1,
              finalDestinationMetadata.st_uid == geteuid(),
              finalDestinationMetadata.st_mode & mode_t(0o7777) == entry.publicationMode else {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(stage: .finalValidation)
        }
    }

    /// Preserve the source execute classification while stripping every write
    /// and special-mode bit from the independent APFS copy. The session ACL
    /// later turns this immutable classification into a direct file-scoped
    /// read/execute ACE for the exact SMB role identity.
    private static func publicationMode(sourceMode: mode_t, kind: EntryKind) -> mode_t {
        switch kind {
        case .directory:
            return mode_t(0o555)
        case .regularFile:
            let executeBits = mode_t(S_IXUSR | S_IXGRP | S_IXOTH)
            return sourceMode & executeBits == 0 ? mode_t(0o444) : mode_t(0o555)
        }
    }

    private static func sealDirectory(_ directory: URL) throws {
        guard chmod(directory.path, mode_t(0o555)) == 0 else {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(
                stage: .destinationSeal,
                errnoCode: errno
            )
        }
        var metadata = stat()
        guard lstat(directory.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == geteuid(),
              metadata.st_mode & mode_t(0o7777) == mode_t(0o555) else {
            throw PrivilegedWindowsSMBPublicationSnapshotFailure(stage: .destinationSeal)
        }
    }

    private static func destinationURL(
        beneath root: URL,
        components: [String],
        isDirectory: Bool
    ) -> URL {
        components.enumerated().reduce(root) { partial, pair in
            partial.appendingPathComponent(
                pair.element,
                isDirectory: isDirectory && pair.offset == components.count - 1
            )
        }
    }

    private static func isDescendant(_ candidate: URL, of root: URL) -> Bool {
        candidate.path.hasPrefix(root.path + "/")
    }
}
