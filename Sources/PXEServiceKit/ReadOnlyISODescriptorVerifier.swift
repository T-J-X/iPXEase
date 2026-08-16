import CryptoKit
import Darwin
import Foundation
import PXECore

/// Verifies immutable ISO content without doing multi-gigabyte hashing on an
/// actor's executor. Callers retain ownership of every descriptor they pass.
nonisolated struct ReadOnlyISODescriptorVerifier: Sendable {
    struct Seal: Equatable, Sendable {
        let device: UInt64
        let inode: UInt64
        let byteCount: Int64
        let mode: UInt32
        let ownerUserID: UInt32
        let ownerGroupID: UInt32
        let linkCount: UInt64
        let flags: UInt32
        let modifiedSeconds: Int64
        let modifiedNanoseconds: Int64
        let changedSeconds: Int64
        let changedNanoseconds: Int64
    }

    struct Verification: Equatable, Sendable {
        /// Nil only for the metadata-fast verification path
        /// (`verifySourceObservationMetadata`): the reference attaches from
        /// the folder metadata and the full hash upgrades it later.
        let sha256: String?
        let byteCount: Int64
        let seal: Seal
    }

    typealias ChunkObserver = @Sendable (Int64) -> Void

    private struct SourceResourceSnapshot: Equatable, Sendable {
        let seal: Seal
        let modificationDate: Date
        let fileResourceIdentifier: Data?
        let volumeIdentifier: Data?
    }

    private static let chunkByteCount = 4 * 1_024 * 1_024

    /// Hashes the exact read-only regular descriptor from offset zero without
    /// observing or changing its shared open-file-description offset.
    @concurrent
    static func verify(
        descriptor: Int32,
        expectedByteCount: Int64? = nil,
        expectedSHA256: String? = nil,
        label: String,
        expectationName: String = "canonical image",
        chunkObserver: ChunkObserver? = nil
    ) async throws -> Verification {
        let flags = fcntl(descriptor, F_GETFL)
        guard descriptor >= 0, flags >= 0, flags & O_ACCMODE == O_RDONLY else {
            throw ServiceError.importFailed(
                "The \(label) must be supplied through a read-only file handle."
            )
        }

        var initialMetadata = stat()
        guard fstat(descriptor, &initialMetadata) == 0,
              initialMetadata.st_mode & S_IFMT == S_IFREG else {
            throw ServiceError.importFailed("The \(label) is not a regular file.")
        }
        let initialSeal = seal(metadata: initialMetadata)
        guard initialSeal.byteCount >= 0 else {
            throw ServiceError.importFailed("The \(label) has an invalid size.")
        }
        if let expectedByteCount {
            guard expectedByteCount >= 0, initialSeal.byteCount == expectedByteCount else {
                throw ServiceError.importFailed(
                    "The \(label) size does not match the \(expectationName)."
                )
            }
        }

        var hasher = SHA256()
        var consumed: Int64 = 0
        var buffer = [UInt8](repeating: 0, count: chunkByteCount)
        while consumed < initialSeal.byteCount {
            try Task.checkCancellation()
            let requested = Int(min(
                Int64(chunkByteCount),
                initialSeal.byteCount - consumed
            ))
            let count = try read(
                descriptor: descriptor,
                into: &buffer,
                byteCount: requested,
                offset: consumed,
                label: label
            )
            guard count > 0 else {
                throw ServiceError.importFailed(
                    "The \(label) became shorter while it was being verified."
                )
            }
            buffer.withUnsafeBytes { bytes in
                hasher.update(bufferPointer: UnsafeRawBufferPointer(
                    start: bytes.baseAddress,
                    count: count
                ))
            }
            consumed += Int64(count)
            chunkObserver?(consumed)
        }

        try Task.checkCancellation()
        let trailingCount = try read(
            descriptor: descriptor,
            into: &buffer,
            byteCount: 1,
            offset: initialSeal.byteCount,
            label: label
        )
        guard trailingCount == 0 else {
            throw ServiceError.importFailed(
                "The \(label) grew while it was being verified."
            )
        }

        var finalMetadata = stat()
        guard fstat(descriptor, &finalMetadata) == 0,
              seal(metadata: finalMetadata) == initialSeal else {
            throw ServiceError.importFailed(
                "The \(label) changed while it was being verified."
            )
        }

        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        if let expectedSHA256 {
            guard digest == expectedSHA256 else {
                throw ServiceError.importFailed(
                    "The \(label) SHA-256 does not match the \(expectationName)."
                )
            }
        }
        return Verification(
            sha256: digest,
            byteCount: consumed,
            seal: initialSeal
        )
    }

    /// Resolves a security-scoped bookmark and proves that it names the exact
    /// descriptor being verified, rather than merely another file with the
    /// same bytes.
    @concurrent
    static func verifySecurityScopedFileBookmark(
        descriptor: Int32,
        bookmarkData: Data,
        expectedByteCount: Int64? = nil,
        expectedSHA256: String? = nil,
        label: String,
        bookmarkLabel: String,
        expectationName: String = "canonical image",
        staleRecoveryInstruction: String,
        chunkObserver: ChunkObserver? = nil
    ) async throws -> Verification {
        let bookmarkedURL = try resolveBookmark(
            bookmarkData,
            label: bookmarkLabel,
            staleRecoveryInstruction: staleRecoveryInstruction
        )
        guard bookmarkedURL.startAccessingSecurityScopedResource() else {
            throw ServiceError.importFailed(
                "The \(bookmarkLabel) bookmark no longer grants read access."
            )
        }
        defer { bookmarkedURL.stopAccessingSecurityScopedResource() }

        let bookmarkedDescriptor = open(
            bookmarkedURL.path,
            O_RDONLY | O_CLOEXEC | O_NOFOLLOW
        )
        guard bookmarkedDescriptor >= 0 else {
            throw ServiceError.importFailed(
                "The \(bookmarkLabel) bookmark does not resolve to a safe regular file."
            )
        }
        defer { close(bookmarkedDescriptor) }

        let bookmarkedSeal = try seal(
            descriptor: bookmarkedDescriptor,
            failureMessage: "The \(bookmarkLabel) bookmark does not resolve to a regular file."
        )
        let passedSeal = try seal(
            descriptor: descriptor,
            failureMessage: "The \(label) is not a regular file."
        )
        guard bookmarkedSeal == passedSeal else {
            throw ServiceError.importFailed(
                "The \(bookmarkLabel) bookmark does not identify the verified file descriptor."
            )
        }

        let verification = try await verify(
            descriptor: descriptor,
            expectedByteCount: expectedByteCount,
            expectedSHA256: expectedSHA256,
            label: label,
            expectationName: expectationName,
            chunkObserver: chunkObserver
        )
        guard verification.seal == bookmarkedSeal,
              try seal(
                  descriptor: bookmarkedDescriptor,
                  failureMessage: "The \(bookmarkLabel) bookmark target disappeared during verification."
              ) == bookmarkedSeal else {
            throw ServiceError.importFailed(
                "The \(bookmarkLabel) bookmark does not identify the verified file descriptor."
            )
        }
        return verification
    }

    /// Binds an observed source entry to all three authorities used by the
    /// import flow: the folder-relative open, the selected-file bookmark, and
    /// the caller's descriptor. The persisted observation fingerprint is
    /// checked before and after hashing.
    @concurrent
    static func verifySourceObservation(
        descriptor: Int32,
        source: PXECore.LibrarySource,
        observation: PXECore.DiscoveredLibraryImage,
        fileBookmarkData: Data,
        expectedSHA256: String? = nil,
        label: String = "source-observed ISO",
        chunkObserver: ChunkObserver? = nil
    ) async throws -> Verification {
        let initialResourceSnapshot = try sourceObservationAuthoritySnapshot(
            descriptor: descriptor,
            source: source,
            observation: observation,
            fileBookmarkData: fileBookmarkData,
            label: label
        )
        let verification = try await verify(
            descriptor: descriptor,
            expectedByteCount: observation.byteCount,
            expectedSHA256: expectedSHA256,
            label: label,
            expectationName: "saved source observation",
            chunkObserver: chunkObserver
        )
        let finalResourceSnapshot = try sourceObservationAuthoritySnapshot(
            descriptor: descriptor,
            source: source,
            observation: observation,
            fileBookmarkData: fileBookmarkData,
            label: label
        )
        guard verification.seal == initialResourceSnapshot.seal,
              finalResourceSnapshot == initialResourceSnapshot else {
            throw ServiceError.importFailed(
                "The source-observed ISO changed identity or metadata while it was being verified."
            )
        }
        return verification
    }

    /// Metadata-fast verification (folder-source fast path): proves the
    /// descriptor's authority seal and byte count only - no multi-gigabyte
    /// content hash. The returned verification carries a nil digest; the full
    /// hash upgrades the observation later.
    static func verifySourceObservationMetadata(
        descriptor: Int32,
        source: PXECore.LibrarySource,
        observation: PXECore.DiscoveredLibraryImage,
        fileBookmarkData: Data,
        label: String = "source-observed ISO"
    ) throws -> Verification {
        let initialSnapshot = try sourceObservationAuthoritySnapshot(
            descriptor: descriptor,
            source: source,
            observation: observation,
            fileBookmarkData: fileBookmarkData,
            label: label
        )
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              Int64(metadata.st_size) == observation.byteCount else {
            throw ServiceError.importFailed(
                "The source-observed ISO is not the exact regular file the folder scan recorded."
            )
        }
        let finalSnapshot = try sourceObservationAuthoritySnapshot(
            descriptor: descriptor,
            source: source,
            observation: observation,
            fileBookmarkData: fileBookmarkData,
            label: label
        )
        guard finalSnapshot == initialSnapshot else {
            throw ServiceError.importFailed(
                "The source-observed ISO changed identity or metadata while it was being inspected."
            )
        }
        return Verification(
            sha256: nil,
            byteCount: observation.byteCount,
            seal: initialSnapshot.seal
        )
    }

    /// Reopens every persisted authority and compares it with the descriptor
    /// seal produced by the completed hash. This is intentionally synchronous
    /// so a catalog transaction can invoke it immediately before COMMIT.
    static func revalidateSourceObservation(
        descriptor: Int32,
        source: PXECore.LibrarySource,
        observation: PXECore.DiscoveredLibraryImage,
        fileBookmarkData: Data,
        expectedSeal: Seal,
        label: String = "source-observed ISO"
    ) throws {
        let snapshot = try stableSourceObservationAuthoritySnapshot(
            descriptor: descriptor,
            source: source,
            observation: observation,
            fileBookmarkData: fileBookmarkData,
            label: label,
            changedMessage: "The source-observed ISO changed after its bytes were verified. Scan and try again."
        )
        guard snapshot.seal == expectedSeal else {
            throw ServiceError.importFailed(
                "The source-observed ISO changed after its bytes were verified. Scan and try again."
            )
        }
    }

    /// Proves that the source-folder traversal, selected-file bookmark, and
    /// caller-supplied read-only descriptor all identify one stable observed
    /// file before a separate copy-and-hash pipeline begins. The returned seal
    /// must be passed back to `revalidateSourceObservation` immediately before
    /// the catalog commit.
    static func verifySourceObservationAuthority(
        descriptor: Int32,
        source: PXECore.LibrarySource,
        observation: PXECore.DiscoveredLibraryImage,
        fileBookmarkData: Data,
        label: String = "source-observed ISO"
    ) throws -> Seal {
        try stableSourceObservationAuthoritySnapshot(
            descriptor: descriptor,
            source: source,
            observation: observation,
            fileBookmarkData: fileBookmarkData,
            label: label,
            changedMessage: "The source-observed ISO changed while its access authority was being verified."
        ).seal
    }

    private static func stableSourceObservationAuthoritySnapshot(
        descriptor: Int32,
        source: PXECore.LibrarySource,
        observation: PXECore.DiscoveredLibraryImage,
        fileBookmarkData: Data,
        label: String,
        changedMessage: String
    ) throws -> SourceResourceSnapshot {
        let initialSnapshot = try sourceObservationAuthoritySnapshot(
            descriptor: descriptor,
            source: source,
            observation: observation,
            fileBookmarkData: fileBookmarkData,
            label: label
        )
        let finalSnapshot = try sourceObservationAuthoritySnapshot(
            descriptor: descriptor,
            source: source,
            observation: observation,
            fileBookmarkData: fileBookmarkData,
            label: label
        )
        guard finalSnapshot == initialSnapshot else {
            throw ServiceError.importFailed(changedMessage)
        }
        return initialSnapshot
    }

    private static func sourceObservationAuthoritySnapshot(
        descriptor: Int32,
        source: PXECore.LibrarySource,
        observation: PXECore.DiscoveredLibraryImage,
        fileBookmarkData: Data,
        label: String
    ) throws -> SourceResourceSnapshot {
        do {
            try source.validateForPersistence()
            try observation.validateForPersistence()
        } catch {
            throw ServiceError.importFailed(
                "The saved source observation is invalid and cannot be verified."
            )
        }
        guard source.id == observation.sourceID else {
            throw ServiceError.importFailed(
                "The saved source observation does not belong to this source."
            )
        }
        let relativePath: PXECore.ManagedRelativePath
        do {
            relativePath = try PXECore.ManagedRelativePath(observation.relativePath)
        } catch {
            throw ServiceError.importFailed(
                "The saved source observation contains an unsafe relative path."
            )
        }

        let sourceURL = try resolveBookmark(
            source.bookmarkData,
            label: "ISO source folder",
            staleRecoveryInstruction: "Choose the source folder again."
        )
        guard sourceURL.startAccessingSecurityScopedResource() else {
            throw ServiceError.importFailed(
                "The ISO source folder bookmark no longer grants read access."
            )
        }
        defer { sourceURL.stopAccessingSecurityScopedResource() }

        let fileURL = try resolveBookmark(
            fileBookmarkData,
            label: "selected source ISO",
            staleRecoveryInstruction: "Choose the ISO again."
        )
        guard fileURL.startAccessingSecurityScopedResource() else {
            throw ServiceError.importFailed(
                "The selected source ISO bookmark no longer grants read access."
            )
        }
        defer { fileURL.stopAccessingSecurityScopedResource() }

        let sourceRootDescriptor = open(
            sourceURL.path,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard sourceRootDescriptor >= 0,
              isDirectory(descriptor: sourceRootDescriptor) else {
            if sourceRootDescriptor >= 0 { close(sourceRootDescriptor) }
            throw ServiceError.importFailed(
                "The ISO source folder bookmark does not resolve to a safe directory."
            )
        }
        defer { close(sourceRootDescriptor) }

        let helperDescriptor = try openRelativeFile(
            relativePath,
            beneath: sourceRootDescriptor
        )
        defer { close(helperDescriptor) }

        let bookmarkedDescriptor = open(
            fileURL.path,
            O_RDONLY | O_CLOEXEC | O_NOFOLLOW
        )
        guard bookmarkedDescriptor >= 0 else {
            throw ServiceError.importFailed(
                "The selected source ISO bookmark does not resolve to a safe regular file."
            )
        }
        defer { close(bookmarkedDescriptor) }

        let helperSeal = try seal(
            descriptor: helperDescriptor,
            failureMessage: "The saved source-relative ISO is not a regular file."
        )
        let bookmarkedSeal = try seal(
            descriptor: bookmarkedDescriptor,
            failureMessage: "The selected source ISO bookmark is not a regular file."
        )
        let passedSeal = try seal(
            descriptor: descriptor,
            failureMessage: "The \(label) is not a regular file."
        )
        guard helperSeal == bookmarkedSeal, helperSeal == passedSeal else {
            throw ServiceError.importFailed(
                "The source-relative ISO, selected bookmark, and verified descriptor do not identify the same file."
            )
        }

        let candidateURL = relativePath.components.reduce(sourceURL) {
            $0.appendingPathComponent($1, isDirectory: false)
        }
        let resourceSnapshot = try sourceResourceSnapshot(
            at: candidateURL,
            matching: helperSeal
        )
        try require(
            resourceSnapshot,
            matches: observation
        )
        return resourceSnapshot
    }

    static func seal(
        descriptor: Int32,
        failureMessage: String
    ) throws -> Seal {
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG else {
            throw ServiceError.importFailed(failureMessage)
        }
        return seal(metadata: metadata)
    }

    static func seal(metadata: stat) -> Seal {
        Seal(
            device: UInt64(metadata.st_dev),
            inode: UInt64(metadata.st_ino),
            byteCount: Int64(metadata.st_size),
            mode: UInt32(metadata.st_mode),
            ownerUserID: UInt32(metadata.st_uid),
            ownerGroupID: UInt32(metadata.st_gid),
            linkCount: UInt64(metadata.st_nlink),
            flags: UInt32(metadata.st_flags),
            modifiedSeconds: Int64(metadata.st_mtimespec.tv_sec),
            modifiedNanoseconds: Int64(metadata.st_mtimespec.tv_nsec),
            changedSeconds: Int64(metadata.st_ctimespec.tv_sec),
            changedNanoseconds: Int64(metadata.st_ctimespec.tv_nsec)
        )
    }

    private static func read(
        descriptor: Int32,
        into buffer: inout [UInt8],
        byteCount: Int,
        offset: Int64,
        label: String
    ) throws -> Int {
        while true {
            let result = buffer.withUnsafeMutableBytes { bytes in
                Darwin.pread(descriptor, bytes.baseAddress, byteCount, off_t(offset))
            }
            if result >= 0 { return result }
            if errno == EINTR { continue }
            throw ServiceError.importFailed(
                "The \(label) could not be read safely."
            )
        }
    }

    private static func resolveBookmark(
        _ bookmarkData: Data,
        label: String,
        staleRecoveryInstruction: String
    ) throws -> URL {
        var bookmarkIsStale = false
        let url: URL
        do {
            url = try URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withSecurityScope, .withoutUI],
                relativeTo: nil,
                bookmarkDataIsStale: &bookmarkIsStale
            )
        } catch {
            throw ServiceError.importFailed(
                "The \(label) bookmark could not be resolved safely."
            )
        }
        guard !bookmarkIsStale else {
            throw ServiceError.importFailed(
                "The \(label) bookmark is stale. \(staleRecoveryInstruction)"
            )
        }
        return url
    }

    private static func isDirectory(descriptor: Int32) -> Bool {
        var metadata = stat()
        return fstat(descriptor, &metadata) == 0
            && metadata.st_mode & S_IFMT == S_IFDIR
    }

    private static func openRelativeFile(
        _ relativePath: PXECore.ManagedRelativePath,
        beneath rootDescriptor: Int32
    ) throws -> Int32 {
        let components = relativePath.components
        guard let filename = components.last else {
            throw ServiceError.importFailed(
                "The saved source observation contains an empty relative path."
            )
        }

        var currentDirectory = fcntl(rootDescriptor, F_DUPFD_CLOEXEC, 0)
        guard currentDirectory >= 0 else {
            throw ServiceError.importFailed(
                "The ISO source folder could not be traversed safely."
            )
        }
        defer { close(currentDirectory) }

        for component in components.dropLast() {
            let nextDirectory = openat(
                currentDirectory,
                component,
                O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
            )
            guard nextDirectory >= 0, isDirectory(descriptor: nextDirectory) else {
                if nextDirectory >= 0 { close(nextDirectory) }
                throw ServiceError.importFailed(
                    "The saved source observation crosses an unsafe directory component."
                )
            }
            close(currentDirectory)
            currentDirectory = nextDirectory
        }

        let descriptor = openat(
            currentDirectory,
            filename,
            O_RDONLY | O_CLOEXEC | O_NOFOLLOW
        )
        guard descriptor >= 0 else {
            throw ServiceError.importFailed(
                "The saved source-relative ISO could not be opened safely."
            )
        }
        do {
            _ = try seal(
                descriptor: descriptor,
                failureMessage: "The saved source-relative ISO is not a regular file."
            )
            return descriptor
        } catch {
            close(descriptor)
            throw error
        }
    }

    private static func sourceResourceSnapshot(
        at candidateURL: URL,
        matching descriptorSeal: Seal
    ) throws -> SourceResourceSnapshot {
        let firstPathSeal = try pathSeal(at: candidateURL)
        guard firstPathSeal == descriptorSeal else {
            throw ServiceError.importFailed(
                "The saved source-relative path no longer identifies the opened ISO."
            )
        }

        let values: URLResourceValues
        do {
            values = try candidateURL.resourceValues(forKeys: [
                .isRegularFileKey,
                .isSymbolicLinkKey,
                .isAliasFileKey,
                .fileSizeKey,
                .contentModificationDateKey,
                .fileResourceIdentifierKey,
                .volumeIdentifierKey,
            ])
        } catch {
            throw ServiceError.importFailed(
                "The saved source-relative ISO metadata could not be read safely."
            )
        }

        let secondPathSeal = try pathSeal(at: candidateURL)
        guard secondPathSeal == descriptorSeal,
              values.isRegularFile == true,
              values.isSymbolicLink == false,
              values.isAliasFile == false,
              values.fileSize.map(Int64.init) == descriptorSeal.byteCount,
              let modificationDate = values.contentModificationDate else {
            throw ServiceError.importFailed(
                "The saved source-relative ISO is a symlink, alias, or changed file."
            )
        }
        return SourceResourceSnapshot(
            seal: descriptorSeal,
            modificationDate: modificationDate,
            fileResourceIdentifier: archiveIdentifier(values.fileResourceIdentifier),
            volumeIdentifier: archiveIdentifier(values.volumeIdentifier)
        )
    }

    private static func pathSeal(at url: URL) throws -> Seal {
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG else {
            throw ServiceError.importFailed(
                "The saved source-relative path is not a safe regular file."
            )
        }
        return seal(metadata: metadata)
    }

    private static func archiveIdentifier(
        _ identifier: (any NSCopying & NSSecureCoding & NSObjectProtocol)?
    ) -> Data? {
        guard let identifier else { return nil }
        let data = try? NSKeyedArchiver.archivedData(
            withRootObject: identifier,
            requiringSecureCoding: true
        )
        guard let data, data.count <= 4_096 else { return nil }
        return data
    }

    private static func require(
        _ snapshot: SourceResourceSnapshot,
        matches observation: PXECore.DiscoveredLibraryImage
    ) throws {
        guard snapshot.seal.byteCount == observation.byteCount,
              samePersistedFileTimestamp(
                  snapshot.modificationDate,
                  observation.modificationDate
              ),
              matchesPersistedIdentifier(
                  observation.fileResourceIdentifier,
                  current: snapshot.fileResourceIdentifier
              ),
              matchesPersistedIdentifier(
                  observation.volumeIdentifier,
                  current: snapshot.volumeIdentifier
              ) else {
            throw ServiceError.importFailed(
                "The source ISO no longer matches its saved observation fingerprint."
            )
        }
    }

    private static func samePersistedFileTimestamp(_ lhs: Date, _ rhs: Date) -> Bool {
        // Foundation can retain more precision than SQLite's Double transport.
        // Compare the live value directly for an in-memory observation, then
        // through the exact persistence conversion for a catalog round-trip.
        lhs == rhs || Date(timeIntervalSince1970: lhs.timeIntervalSince1970) == rhs
    }

    private static func matchesPersistedIdentifier(
        _ persisted: Data?,
        current: Data?
    ) -> Bool {
        persisted.map { $0 == current } ?? true
    }
}
