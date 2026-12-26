import Darwin
import Foundation
import PXECore

/// The bounded parser result used by passive watched-folder discovery. Raw
/// evidence is deliberately transient and never crosses the catalog boundary.
struct LibrarySourceDiscoveryEvidenceExtraction: Sendable {
    let bundle: ISOEvidenceBundle
    let readByteCount: Int
}

protocol LibrarySourceDiscoveryEvidenceExtracting: Sendable {
    /// A hard upper bound enforced by the extractor for one ISO.
    var maximumReadBytes: Int { get }

    func extract(
        descriptor: Int32,
        filename: String,
        byteCount: Int64
    ) async throws -> LibrarySourceDiscoveryEvidenceExtraction
}

struct ISOEvidenceBundleDiscoveryExtractor: LibrarySourceDiscoveryEvidenceExtracting {
    let maximumReadBytes = ISOEvidenceBundleExtractor.maximumTotalReadBytes

    @concurrent
    func extract(
        descriptor: Int32,
        filename: String,
        byteCount: Int64
    ) async throws -> LibrarySourceDiscoveryEvidenceExtraction {
        try Task.checkCancellation()
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
        var readByteCount = 0
        let bundle = try ISOEvidenceBundleExtractor.extract(
            from: handle,
            filename: filename,
            byteCount: byteCount,
            readObserver: { event in
                readByteCount += event.actualByteCount
            }
        )
        try Task.checkCancellation()
        guard readByteCount >= 0, readByteCount <= maximumReadBytes else {
            throw ISOEvidenceBundleExtractor.ExtractionError.resourceLimitExceeded
        }
        return LibrarySourceDiscoveryEvidenceExtraction(
            bundle: bundle,
            readByteCount: readByteCount
        )
    }
}

protocol LibrarySourceDiscoveryInspecting: Sendable {
    func inspect(
        _ images: [DiscoveredLibraryImage],
        sourceRevision: UInt64,
        rootURL: URL,
        rootDescriptor: Int32
    ) async throws -> [DiscoveredLibraryImage]
}

/// Sequential descriptor inspection is intentional: it avoids seek storms on
/// slow disks while preserving a deterministic per-item and total read bound.
struct BoundedLibrarySourceDiscoveryInspector: LibrarySourceDiscoveryInspecting {
    static let maximumInspectedImages = 64
    static let defaultTotalReadByteLimit =
        ISOEvidenceBundleExtractor.maximumTotalReadBytes * maximumInspectedImages

    private let extractor: any LibrarySourceDiscoveryEvidenceExtracting
    private let totalReadByteLimit: Int

    init(
        extractor: any LibrarySourceDiscoveryEvidenceExtracting = ISOEvidenceBundleDiscoveryExtractor(),
        totalReadByteLimit: Int = defaultTotalReadByteLimit
    ) {
        self.extractor = extractor
        self.totalReadByteLimit = max(0, totalReadByteLimit)
    }

    @concurrent
    func inspect(
        _ images: [DiscoveredLibraryImage],
        sourceRevision: UInt64,
        rootURL: URL,
        rootDescriptor: Int32
    ) async throws -> [DiscoveredLibraryImage] {
        try Task.checkCancellation()
        let perImageReadAllowance = extractor.maximumReadBytes
        guard perImageReadAllowance > 0,
              let rootSeal = directorySeal(descriptor: rootDescriptor),
              rootPathSeal(at: rootURL) == rootSeal else {
            return images.map(markChanged)
        }

        var results = images
        var remainingReadBytes = totalReadByteLimit
        for index in results.indices {
            try Task.checkCancellation()
            guard remainingReadBytes >= perImageReadAllowance else {
                results[index].discoveryInspection = .unavailable
                continue
            }

            // A failed or changed inspection may already have read its full
            // allowance. Reserve before starting and refund only a validated
            // successful count, so those outcomes cannot bypass the total cap.
            remainingReadBytes -= perImageReadAllowance
            let outcome = try await inspectOne(
                results[index],
                sourceRevision: sourceRevision,
                rootURL: rootURL,
                rootDescriptor: rootDescriptor
            )
            switch outcome {
            case .inspected(let family, let readByteCount):
                guard readByteCount >= 0,
                      readByteCount <= perImageReadAllowance else {
                    remainingReadBytes = 0
                    results[index].discoveryInspection = .unavailable
                    continue
                }
                remainingReadBytes += perImageReadAllowance - readByteCount
                results[index].discoveryInspection = .inspected(
                    family: family,
                    sourceRevision: sourceRevision,
                    observationFingerprintSHA256: results[index].observationFingerprintSHA256
                )
            case .unavailable:
                results[index].discoveryInspection = .unavailable
            case .changed:
                results[index] = markChanged(results[index])
            }
        }

        try Task.checkCancellation()
        guard directorySeal(descriptor: rootDescriptor) == rootSeal,
              rootPathSeal(at: rootURL) == rootSeal else {
            return images.map(markChanged)
        }
        return results
    }

    private enum ItemOutcome: Sendable {
        case inspected(LibrarySourceDiscoveryFamily, readByteCount: Int)
        case unavailable
        case changed
    }

    private func inspectOne(
        _ image: DiscoveredLibraryImage,
        sourceRevision: UInt64,
        rootURL: URL,
        rootDescriptor: Int32
    ) async throws -> ItemOutcome {
        guard sourceRevision > 0,
              let relativePath = try? ManagedRelativePath(image.relativePath),
              let descriptor = openRelativeFile(relativePath, beneath: rootDescriptor) else {
            return .changed
        }
        defer { Darwin.close(descriptor) }

        guard let initialSeal = try? ReadOnlyISODescriptorVerifier.seal(
            descriptor: descriptor,
            failureMessage: "The discovered ISO is not a regular file."
        ), initialSeal.byteCount == image.byteCount,
              resourceSnapshotMatches(
                image,
                relativePath: relativePath,
                rootURL: rootURL,
                descriptorSeal: initialSeal
              ) else {
            return .changed
        }

        let extraction: LibrarySourceDiscoveryEvidenceExtraction
        do {
            extraction = try await extractor.extract(
                descriptor: descriptor,
                filename: image.filename,
                byteCount: image.byteCount
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            guard (try? ReadOnlyISODescriptorVerifier.seal(
                descriptor: descriptor,
                failureMessage: "The discovered ISO changed during inspection."
            )) == initialSeal,
                  reopenedSeal(relativePath, beneath: rootDescriptor) == initialSeal else {
                return .changed
            }
            return .unavailable
        }

        try Task.checkCancellation()
        guard (try? ReadOnlyISODescriptorVerifier.seal(
            descriptor: descriptor,
            failureMessage: "The discovered ISO changed during inspection."
        )) == initialSeal,
              reopenedSeal(relativePath, beneath: rootDescriptor) == initialSeal,
              resourceSnapshotMatches(
                image,
                relativePath: relativePath,
                rootURL: rootURL,
                descriptorSeal: initialSeal
              ) else {
            return .changed
        }
        return .inspected(
            Self.family(from: extraction.bundle),
            readByteCount: extraction.readByteCount
        )
    }

    /// Filenames, volume labels, arbitrary observed strings, model output, and
    /// recipe hints are intentionally excluded from this classifier.
    static func family(from evidence: ISOEvidenceBundle) -> LibrarySourceDiscoveryFamily {
        let windows = evidence.windowsMedia.sourcesBootWIM
            && evidence.windowsMedia.bootBCD
            && evidence.windowsMedia.bootSDI
            && evidence.windowsMedia.bootManager
        let linux = !evidence.kernelCandidates.isEmpty
            && !evidence.initrdCandidates.isEmpty

        return switch (windows, linux) {
        case (true, false): .windows
        case (false, true): .linux
        case (false, false), (true, true): .unknown
        }
    }

    private func markChanged(_ image: DiscoveredLibraryImage) -> DiscoveredLibraryImage {
        var changed = image
        changed.availability = .changed
        changed.missingSince = nil
        changed.discoveryInspection = .unavailable
        return changed
    }

    private struct DirectorySeal: Equatable, Sendable {
        let device: UInt64
        let inode: UInt64
        let mode: UInt32
    }

    private func directorySeal(descriptor: Int32) -> DirectorySeal? {
        var metadata = stat()
        guard descriptor >= 0, fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR else {
            return nil
        }
        return DirectorySeal(
            device: UInt64(metadata.st_dev),
            inode: UInt64(metadata.st_ino),
            mode: UInt32(metadata.st_mode)
        )
    }

    private func rootPathSeal(at rootURL: URL) -> DirectorySeal? {
        var metadata = stat()
        guard lstat(rootURL.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR else {
            return nil
        }
        return DirectorySeal(
            device: UInt64(metadata.st_dev),
            inode: UInt64(metadata.st_ino),
            mode: UInt32(metadata.st_mode)
        )
    }

    private func openRelativeFile(
        _ relativePath: ManagedRelativePath,
        beneath rootDescriptor: Int32
    ) -> Int32? {
        guard let filename = relativePath.components.last else { return nil }
        var currentDirectory = fcntl(rootDescriptor, F_DUPFD_CLOEXEC, 0)
        guard currentDirectory >= 0 else { return nil }
        defer { Darwin.close(currentDirectory) }

        for component in relativePath.components.dropLast() {
            let nextDirectory = openat(
                currentDirectory,
                component,
                O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
            )
            guard nextDirectory >= 0, directorySeal(descriptor: nextDirectory) != nil else {
                if nextDirectory >= 0 { Darwin.close(nextDirectory) }
                return nil
            }
            Darwin.close(currentDirectory)
            currentDirectory = nextDirectory
        }

        let descriptor = openat(
            currentDirectory,
            filename,
            O_RDONLY | O_CLOEXEC | O_NOFOLLOW
        )
        guard descriptor >= 0,
              (try? ReadOnlyISODescriptorVerifier.seal(
                descriptor: descriptor,
                failureMessage: "The discovered ISO is not a regular file."
              )) != nil else {
            if descriptor >= 0 { Darwin.close(descriptor) }
            return nil
        }
        return descriptor
    }

    private func reopenedSeal(
        _ relativePath: ManagedRelativePath,
        beneath rootDescriptor: Int32
    ) -> ReadOnlyISODescriptorVerifier.Seal? {
        guard let descriptor = openRelativeFile(relativePath, beneath: rootDescriptor) else {
            return nil
        }
        defer { Darwin.close(descriptor) }
        return try? ReadOnlyISODescriptorVerifier.seal(
            descriptor: descriptor,
            failureMessage: "The discovered ISO path changed during inspection."
        )
    }

    private func resourceSnapshotMatches(
        _ image: DiscoveredLibraryImage,
        relativePath: ManagedRelativePath,
        rootURL: URL,
        descriptorSeal: ReadOnlyISODescriptorVerifier.Seal
    ) -> Bool {
        let candidateURL = relativePath.components.reduce(rootURL) { partial, component in
            partial.appendingPathComponent(component, isDirectory: false)
        }
        guard pathSeal(at: candidateURL) == descriptorSeal,
              let values = try? candidateURL.resourceValues(forKeys: [
                .isRegularFileKey,
                .isSymbolicLinkKey,
                .isAliasFileKey,
                .fileSizeKey,
                .contentModificationDateKey,
                .fileResourceIdentifierKey,
                .volumeIdentifierKey,
              ]),
              pathSeal(at: candidateURL) == descriptorSeal,
              values.isRegularFile == true,
              values.isSymbolicLink != true,
              values.isAliasFile != true,
              values.fileSize.map(Int64.init) == image.byteCount,
              let modificationDate = values.contentModificationDate,
              samePersistedFileTimestamp(modificationDate, image.modificationDate),
              matchesPersistedIdentifier(
                image.fileResourceIdentifier,
                current: archiveIdentifier(values.fileResourceIdentifier)
              ),
              matchesPersistedIdentifier(
                image.volumeIdentifier,
                current: archiveIdentifier(values.volumeIdentifier)
              ) else {
            return false
        }
        return true
    }

    private func pathSeal(at url: URL) -> ReadOnlyISODescriptorVerifier.Seal? {
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG else {
            return nil
        }
        return ReadOnlyISODescriptorVerifier.seal(metadata: metadata)
    }

    private func archiveIdentifier(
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

    private func samePersistedFileTimestamp(_ lhs: Date, _ rhs: Date) -> Bool {
        lhs == rhs || Date(timeIntervalSince1970: lhs.timeIntervalSince1970) == rhs
    }

    private func matchesPersistedIdentifier(_ persisted: Data?, current: Data?) -> Bool {
        persisted.map { $0 == current } ?? true
    }
}
