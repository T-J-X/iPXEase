import Darwin
import Foundation
import PXECore

public struct FolderScanSummary: Sendable {
    public let generationID: UUID
    public let authority: FolderSourceAuthority
    public let progress: FolderScanProgress
    public let startedAt: Date
    public let completedAt: Date
}

/// Owns one complete traversal and one balanced read-only grant. The callback
/// must durably acknowledge each page before traversal proceeds. A crash safely
/// restarts from the root; directory offsets are never persisted as authority.
public struct LibrarySourcePagedScanner: Sendable {
    public static let maximumVisitedEntriesPerPage = 512
    private let resolver: any LibrarySourceAccessResolving
    private let now: @Sendable () -> Date
    private let discoveryInspector: any LibrarySourceDiscoveryInspecting
    private let beforeOpeningISO: @Sendable (String) throws -> Void

    public init(resolver: any LibrarySourceAccessResolving = FoundationLibrarySourceAccessResolver(),
                now: @escaping @Sendable () -> Date = Date.init) {
        self.resolver = resolver
        self.now = now
        self.discoveryInspector = BoundedLibrarySourceDiscoveryInspector()
        self.beforeOpeningISO = { _ in }
    }

    init(resolver: any LibrarySourceAccessResolving, now: @escaping @Sendable () -> Date = Date.init,
         discoveryInspector: any LibrarySourceDiscoveryInspecting,
         beforeOpeningISO: @escaping @Sendable (String) throws -> Void = { _ in }) {
        self.resolver = resolver
        self.now = now
        self.discoveryInspector = discoveryInspector
        self.beforeOpeningISO = beforeOpeningISO
    }

    @concurrent
    public func scan(
        _ source: LibrarySource, generationID: UUID = UUID(),
        permitOneTimeAuthorization: Bool = false,
        onBegin: @escaping @Sendable (FolderSourceAuthority, Date) async throws -> Void,
        onPage: @escaping @Sendable (FolderScanPage) async throws -> Void
    ) async throws -> FolderScanSummary {
        try source.validateForPersistence()
        try Task.checkCancellation()
        guard source.isEnabled, !source.isAccessReleased else {
            throw LibrarySourceAccessError.permissionDenied
        }
        guard source.accessPolicy == .persistedBookmark || permitOneTimeAuthorization else {
            throw LibrarySourceAccessError.permissionDenied
        }
        let access = try resolver.resolve(source)
        defer { access.close() }
        let root = access.rootURL.standardizedFileURL
        let descriptor = open(root.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else { throw LibrarySourceAccessError.unavailable("The folder could not be opened read-only.") }
        defer { Darwin.close(descriptor) }
        var rootMetadata = stat()
        guard fstat(descriptor, &rootMetadata) == 0, rootMetadata.st_mode & S_IFMT == S_IFDIR else {
            throw LibrarySourceAccessError.unavailable("The bookmark no longer resolves to a directory.")
        }
        let authority = try FolderSourceAuthority(
            source: source, volumeIdentifier: access.volumeIdentifierHint,
            rootDevice: UInt64(UInt32(bitPattern: rootMetadata.st_dev)), rootFileID: UInt64(rootMetadata.st_ino)
        )
        try authority.requireMatches(source)
        try requireRootStillBound(root: root, descriptor: descriptor, initial: rootMetadata)
        let startedAt = now()
        try await onBegin(authority, startedAt)
        try Task.checkCancellation()
        try requireRootStillBound(root: root, descriptor: descriptor, initial: rootMetadata)

        let first = try FolderScanDirectory(descriptor: openat(descriptor, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW), relativePath: "")
        var directories = [first]
        var images: [DiscoveredLibraryImage] = []
        var encodedEstimate = 0
        var visited: Int64 = 0
        var skipped: Int64 = 0
        var discovered: Int64 = 0
        var priorPageVisited: Int64 = 0
        var sequence: UInt64 = 0
        var remainingInspections = BoundedLibrarySourceDiscoveryInspector.maximumInspectedImages

        func sendPage(isLast: Bool) async throws {
            try Task.checkCancellation()
            try requireRootStillBound(root: root, descriptor: descriptor, initial: rootMetadata)
            var inspected = images
            let inspectionCount = min(remainingInspections, inspected.count)
            if inspectionCount > 0 {
                let prefix = try await discoveryInspector.inspect(
                    Array(inspected.prefix(inspectionCount)), sourceRevision: source.revision + 1,
                    rootURL: root, rootDescriptor: descriptor
                )
                guard prefix.count == inspectionCount else {
                    throw LibrarySourceAccessError.unavailable("The discovery inspection returned an incomplete page.")
                }
                inspected.replaceSubrange(0..<inspectionCount, with: prefix)
                remainingInspections -= inspectionCount
            }
            let page = FolderScanPage(
                generationID: generationID, sequence: sequence, images: inspected,
                progress: .init(visitedEntries: visited, skippedEntries: skipped, discoveredImages: discovered), isLast: isLast
            )
            _ = try page.validatedBytes(authority: authority)
            try requireRootStillBound(root: root, descriptor: descriptor, initial: rootMetadata)
            try await onPage(page)
            try Task.checkCancellation()
            try requireRootStillBound(root: root, descriptor: descriptor, initial: rootMetadata)
            guard sequence < UInt64(Int64.max) - 1 else {
                throw LibrarySourceAccessError.unavailable("The folder scan page counter cannot advance further.")
            }
            sequence += 1
            images.removeAll(keepingCapacity: true)
            encodedEstimate = 0
            priorPageVisited = visited
            await Task.yield()
        }

        while let directory = directories.last {
            try Task.checkCancellation()
            guard let name = try directory.nextName() else {
                directories.removeLast()
                continue
            }
            if name == "." || name == ".." { continue }
            guard visited < Int64.max else { throw LibrarySourceAccessError.unavailable("The folder entry counter overflowed.") }
            visited += 1
            let relativePath = directory.relativePath.isEmpty ? name : directory.relativePath + "/" + name
            var metadata = stat()
            guard fstatat(directory.descriptor, name, &metadata, AT_SYMLINK_NOFOLLOW) == 0 else {
                throw LibrarySourceAccessError.unavailable("A folder entry became unavailable during traversal. Scan again.")
            }
            let kind = metadata.st_mode & S_IFMT
            if name.hasPrefix(".") || kind == S_IFLNK || (kind != S_IFDIR && kind != S_IFREG) {
                skipped += 1
            } else if kind == S_IFDIR {
                skipped += 1
                if source.isRecursive, relativePath.utf8.count <= 249 {
                    let url = root.appendingPathComponent(relativePath, isDirectory: true)
                    let values = try url.resourceValues(forKeys: [.isHiddenKey, .isPackageKey, .isAliasFileKey])
                    if values.isHidden != true, values.isPackage != true, values.isAliasFile != true {
                        let child = openat(directory.descriptor, name, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
                        guard child >= 0 else { throw LibrarySourceAccessError.unavailable("A subfolder became inaccessible. Scan again.") }
                        var actual = stat()
                        guard fstat(child, &actual) == 0, actual.st_mode & S_IFMT == S_IFDIR,
                              actual.st_dev == metadata.st_dev, actual.st_ino == metadata.st_ino else {
                            Darwin.close(child)
                            throw LibrarySourceAccessError.unavailable("A subfolder changed during traversal. Scan again.")
                        }
                        guard actual.st_dev == rootMetadata.st_dev else {
                            Darwin.close(child)
                            throw LibrarySourceAccessError.unavailable("Choose a nested mounted volume as its own source folder.")
                        }
                        directories.append(try FolderScanDirectory(descriptor: child, relativePath: relativePath))
                    }
                }
            } else if name.lowercased().hasSuffix(".iso"),
                      LibrarySourceScanner.matchesAny(name, patterns: source.includePatterns),
                      !LibrarySourceScanner.matchesAny(name, patterns: source.excludePatterns),
                      relativePath.utf8.count <= 255, (try? ManagedRelativePath(relativePath)) != nil, metadata.st_size > 0 {
                try beforeOpeningISO(relativePath)
                let image = try observeFile(source: source, root: root, directory: directory,
                                            name: name, relativePath: relativePath, expected: metadata)
                if let image {
                    let estimate = try JSONEncoder().encode(image).count
                    // Leave room for JSON framing and bounded parser metadata.
                    if !images.isEmpty, encodedEstimate + estimate > FolderScanPage.maximumEncodedBytes - 131_072 {
                        // This entry was visited but is not acknowledged until
                        // the next page. Prior progress must remain consistent.
                        visited -= 1
                        try await sendPage(isLast: false)
                        visited += 1
                    }
                    images.append(image)
                    encodedEstimate += estimate
                    discovered += 1
                } else { skipped += 1 }
            } else { skipped += 1 }

            if images.count >= FolderScanPage.maximumImages || visited - priorPageVisited >= Int64(Self.maximumVisitedEntriesPerPage) {
                try await sendPage(isLast: false)
            }
        }
        // Even an exact page-boundary traversal has a final empty acknowledgement.
        // Only that end marker permits atomic missing-file reconciliation.
        try await sendPage(isLast: true)
        return .init(generationID: generationID, authority: authority,
                     progress: .init(visitedEntries: visited, skippedEntries: skipped, discoveredImages: discovered),
                     startedAt: startedAt, completedAt: max(now(), startedAt))
    }

    private func observeFile(source: LibrarySource, root: URL, directory: FolderScanDirectory,
                             name: String, relativePath: String, expected: stat) throws -> DiscoveredLibraryImage? {
        let descriptor = openat(directory.descriptor, name, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else { throw LibrarySourceAccessError.unavailable("An ISO became inaccessible during discovery.") }
        defer { Darwin.close(descriptor) }
        var actual = stat()
        guard fstat(descriptor, &actual) == 0, actual.st_mode & S_IFMT == S_IFREG,
              sameFile(actual, expected), actual.st_size > 0 else {
            throw LibrarySourceAccessError.unavailable("An ISO changed during discovery. Scan again.")
        }
        let url = root.appendingPathComponent(relativePath)
        var pathBefore = stat()
        guard lstat(url.path, &pathBefore) == 0, sameFile(actual, pathBefore) else {
            throw LibrarySourceAccessError.unavailable("The ISO path no longer names the observed descriptor.")
        }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .isAliasFileKey,
            .isHiddenKey, .isPackageKey, .fileResourceIdentifierKey, .volumeIdentifierKey])
        var rebound = stat()
        var pathAfter = stat()
        guard lstat(url.path, &pathAfter) == 0, sameFile(actual, pathAfter), fstatat(directory.descriptor, name, &rebound, AT_SYMLINK_NOFOLLOW) == 0, sameFile(actual, rebound),
              values.isRegularFile == true, values.isSymbolicLink != true else {
            throw LibrarySourceAccessError.unavailable("An ISO path changed during discovery. Scan again.")
        }
        guard values.isAliasFile != true, values.isHidden != true, values.isPackage != true else { return nil }
        let image = DiscoveredLibraryImage(
            id: LibrarySourceScanner.stableID(sourceID: source.id, relativePath: relativePath),
            sourceID: source.id, relativePath: relativePath, filename: name, byteCount: actual.st_size,
            modificationDate: Date(timeIntervalSince1970: Double(actual.st_mtimespec.tv_sec) + Double(actual.st_mtimespec.tv_nsec) / 1_000_000_000),
            fileResourceIdentifier: LibrarySourceScanner.archiveIdentifier(values.fileResourceIdentifier),
            volumeIdentifier: LibrarySourceScanner.archiveIdentifier(values.volumeIdentifier), discoveredAt: now()
        )
        try image.validateForPersistence()
        return image
    }

    private func requireRootStillBound(root: URL, descriptor: Int32, initial: stat) throws {
        var descriptorMetadata = stat()
        var pathMetadata = stat()
        guard fstat(descriptor, &descriptorMetadata) == 0, lstat(root.path, &pathMetadata) == 0,
              pathMetadata.st_mode & S_IFMT == S_IFDIR,
              descriptorMetadata.st_dev == initial.st_dev, descriptorMetadata.st_ino == initial.st_ino,
              pathMetadata.st_dev == initial.st_dev, pathMetadata.st_ino == initial.st_ino else {
            throw LibrarySourceAccessError.unavailable("The authorized folder changed during traversal. Choose it again.")
        }
    }

    private func sameFile(_ lhs: stat, _ rhs: stat) -> Bool {
        lhs.st_dev == rhs.st_dev && lhs.st_ino == rhs.st_ino && lhs.st_size == rhs.st_size &&
        (lhs.st_mode & S_IFMT) == (rhs.st_mode & S_IFMT) &&
        lhs.st_mtimespec.tv_sec == rhs.st_mtimespec.tv_sec && lhs.st_mtimespec.tv_nsec == rhs.st_mtimespec.tv_nsec
    }
}

/// Confined to one scan invocation; owns the descriptor passed to fdopendir.
private final class FolderScanDirectory {
    private let stream: UnsafeMutablePointer<DIR>
    let relativePath: String
    var descriptor: Int32 { dirfd(stream) }

    init(descriptor: Int32, relativePath: String) throws {
        guard descriptor >= 0 else { throw LibrarySourceAccessError.unavailable("A directory descriptor could not be duplicated.") }
        guard let stream = fdopendir(descriptor) else {
            Darwin.close(descriptor)
            throw LibrarySourceAccessError.unavailable("A directory could not be enumerated read-only.")
        }
        self.stream = stream
        self.relativePath = relativePath
    }

    func nextName() throws -> String? {
        errno = 0
        guard let entry = readdir(stream) else {
            guard errno == 0 else { throw LibrarySourceAccessError.unavailable("Folder enumeration was interrupted.") }
            return nil
        }
        let count = Int(entry.pointee.d_namlen)
        guard count > 0, count <= 255 else { throw LibrarySourceAccessError.unavailable("A folder entry has an invalid name.") }
        let value = withUnsafePointer(to: &entry.pointee.d_name) {
            $0.withMemoryRebound(to: UInt8.self, capacity: 256) {
                String(bytes: UnsafeBufferPointer(start: $0, count: count), encoding: .utf8)
            }
        }
        guard let value else { throw LibrarySourceAccessError.unavailable("A folder entry name cannot be represented safely.") }
        return value
    }

    deinit { closedir(stream) }
}
