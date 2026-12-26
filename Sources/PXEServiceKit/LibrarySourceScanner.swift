import CryptoKit
import Darwin
import Foundation
import PXECore

public enum LibrarySourceAccessError: Error, LocalizedError, Sendable, Equatable {
    case staleBookmark
    case permissionDenied
    case volumeMissing
    case unavailable(String)

    public var errorDescription: String? {
        switch self {
        case .staleBookmark: "The folder bookmark is stale and must be repaired."
        case .permissionDenied: "The selected folder is no longer accessible."
        case .volumeMissing: "The selected folder's volume is unavailable."
        case .unavailable(let message): message
        }
    }

    fileprivate var availability: LibrarySourceAvailability {
        switch self {
        case .staleBookmark: .staleBookmark
        case .permissionDenied: .permissionDenied
        case .volumeMissing: .volumeMissing
        case .unavailable: .unavailable
        }
    }

    fileprivate var code: String {
        switch self {
        case .staleBookmark: "staleBookmark"
        case .permissionDenied: "permissionDenied"
        case .volumeMissing: "volumeMissing"
        case .unavailable: "unavailable"
        }
    }
}

public protocol LibrarySourceAccessResolving: Sendable {
    func resolve(_ source: LibrarySource) throws -> ResolvedLibrarySourceAccess
}

public final class ResolvedLibrarySourceAccess: @unchecked Sendable {
    public let rootURL: URL
    public let volumeIdentifierHint: String?

    private let lock = NSLock()
    private var endAccess: (@Sendable () -> Void)?

    public init(
        rootURL: URL,
        volumeIdentifierHint: String? = nil,
        endAccess: @escaping @Sendable () -> Void = {}
    ) {
        self.rootURL = rootURL
        self.volumeIdentifierHint = volumeIdentifierHint
        self.endAccess = endAccess
    }

    public func close() {
        let endAccess = lock.withLock { () -> (@Sendable () -> Void)? in
            defer { self.endAccess = nil }
            return self.endAccess
        }
        endAccess?()
    }

    deinit { close() }
}

/// Resolves bookmarks only in the process that owns the sandbox grant. The
/// daemon persists bookmark bytes but never accepts this resolved path over XPC.
public struct FoundationLibrarySourceAccessResolver: LibrarySourceAccessResolving {
    public init() {}

    public func resolve(_ source: LibrarySource) throws -> ResolvedLibrarySourceAccess {
        var isStale = false
        let url: URL
        do {
            url = try URL(
                resolvingBookmarkData: source.bookmarkData,
                options: [.withSecurityScope, .withoutUI],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            throw LibrarySourceAccessError.volumeMissing
        } catch {
            throw LibrarySourceAccessError.unavailable(error.localizedDescription)
        }
        guard !isStale else { throw LibrarySourceAccessError.staleBookmark }
        guard url.startAccessingSecurityScopedResource() else {
            throw LibrarySourceAccessError.permissionDenied
        }
        do {
            let values = try url.resourceValues(forKeys: [.volumeIdentifierKey])
            return ResolvedLibrarySourceAccess(
                rootURL: url,
                // This is measured from the resolved bookmark target. Never
                // echo the persisted hint back as if it were live identity.
                volumeIdentifierHint: values.volumeIdentifier.map(String.init(describing:)),
                endAccess: { url.stopAccessingSecurityScopedResource() }
            )
        } catch {
            url.stopAccessingSecurityScopedResource()
            throw LibrarySourceAccessError.unavailable(
                "The selected folder volume identity could not be revalidated."
            )
        }
    }
}

public struct LibrarySourceScanner: Sendable {
    public static let maximumVisitedEntries = 32_768

    private let resolver: any LibrarySourceAccessResolving
    private let now: @Sendable () -> Date
    private let discoveryInspector: any LibrarySourceDiscoveryInspecting

    public init(
        resolver: any LibrarySourceAccessResolving = FoundationLibrarySourceAccessResolver(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.resolver = resolver
        self.now = now
        self.discoveryInspector = BoundedLibrarySourceDiscoveryInspector()
    }

    init(
        resolver: any LibrarySourceAccessResolving,
        now: @escaping @Sendable () -> Date = Date.init,
        discoveryInspector: any LibrarySourceDiscoveryInspecting
    ) {
        self.resolver = resolver
        self.now = now
        self.discoveryInspector = discoveryInspector
    }

    public func scan(
        _ source: LibrarySource,
        jobID: UUID = UUID(),
        permitOneTimeAuthorization: Bool = false
    ) async throws -> LibrarySourceScanResult {
        try source.validateForPersistence()
        let startedAt = now()
        if source.isAccessReleased {
            return failedResult(
                sourceID: source.id,
                expectedSourceRevision: source.revision,
                jobID: jobID,
                startedAt: startedAt,
                availability: .permissionDenied,
                code: "accessReleased",
                message: "This source was released. Choose the folder again before scanning."
            )
        }
        guard source.isEnabled else {
            throw LibrarySourceContractError.invalid("A disabled library source cannot be scanned.")
        }
        if source.accessPolicy == .askEveryTime && !permitOneTimeAuthorization {
            return failedResult(
                sourceID: source.id,
                expectedSourceRevision: source.revision,
                jobID: jobID,
                startedAt: startedAt,
                availability: .permissionDenied,
                code: "authorizationRequired",
                message: "This source requires a new folder authorization before scanning."
            )
        }
        let access: ResolvedLibrarySourceAccess
        do {
            access = try resolver.resolve(source)
        } catch let accessError as LibrarySourceAccessError {
            return failedResult(
                sourceID: source.id,
                expectedSourceRevision: source.revision,
                jobID: jobID,
                startedAt: startedAt,
                availability: accessError.availability,
                bookmarkWasStale: accessError == .staleBookmark,
                code: accessError.code,
                message: accessError.localizedDescription
            )
        }
        defer { access.close() }

        try Task.checkCancellation()
        let root = access.rootURL.standardizedFileURL
        let rootValues: URLResourceValues
        do {
            rootValues = try root.resourceValues(forKeys: [
                .isDirectoryKey,
                .isSymbolicLinkKey,
                .volumeIdentifierKey,
            ])
        } catch {
            return failedResult(
                sourceID: source.id,
                expectedSourceRevision: source.revision,
                jobID: jobID,
                startedAt: startedAt,
                availability: .unavailable,
                code: "rootUnavailable",
                message: error.localizedDescription
            )
        }
        guard rootValues.isDirectory == true, rootValues.isSymbolicLink != true else {
            return failedResult(
                sourceID: source.id,
                expectedSourceRevision: source.revision,
                jobID: jobID,
                startedAt: startedAt,
                availability: .unavailable,
                code: "invalidRoot",
                message: "The bookmark no longer resolves to a regular directory."
            )
        }
        if let expectedVolume = source.volumeIdentifierHint, !expectedVolume.isEmpty {
            guard let actualVolume = access.volumeIdentifierHint else {
                return failedResult(
                    sourceID: source.id,
                    expectedSourceRevision: source.revision,
                    jobID: jobID,
                    startedAt: startedAt,
                    availability: .unavailable,
                    code: "volumeIdentityUnavailable",
                    message: "The selected folder volume identity could not be revalidated."
                )
            }
            guard actualVolume == expectedVolume else {
                return failedResult(
                    sourceID: source.id,
                    expectedSourceRevision: source.revision,
                    jobID: jobID,
                    startedAt: startedAt,
                    availability: .volumeMissing,
                    code: "volumeIdentityMismatch",
                    message: "The selected folder is no longer on the authorized volume. Choose it again."
                )
            }
        }

        let rootDescriptor = open(
            root.path,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        var rootMetadata = stat()
        guard rootDescriptor >= 0,
              fstat(rootDescriptor, &rootMetadata) == 0,
              rootMetadata.st_mode & S_IFMT == S_IFDIR else {
            if rootDescriptor >= 0 { Darwin.close(rootDescriptor) }
            return failedResult(
                sourceID: source.id,
                expectedSourceRevision: source.revision,
                jobID: jobID,
                startedAt: startedAt,
                availability: .unavailable,
                code: "rootDescriptorUnavailable",
                message: "The selected directory could not be opened through a safe read-only descriptor."
            )
        }
        defer { Darwin.close(rootDescriptor) }

        let keys: [URLResourceKey] = [
            .isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .isAliasFileKey,
            .isHiddenKey, .isPackageKey,
            .fileSizeKey, .contentModificationDateKey, .fileResourceIdentifierKey, .volumeIdentifierKey,
        ]
        var enumerationFailure: String?
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, error in
                enumerationFailure = error.localizedDescription
                return false
            }
        ) else {
            return failedResult(
                sourceID: source.id,
                expectedSourceRevision: source.revision,
                jobID: jobID,
                startedAt: startedAt,
                availability: .unavailable,
                code: "enumerationUnavailable",
                message: "The selected directory could not be enumerated."
            )
        }

        var images: [DiscoveredLibraryImage] = []
        var visited = 0
        var skipped = 0
        while let candidate = enumerator.nextObject() as? URL {
            try Task.checkCancellation()
            visited += 1
            guard visited <= Self.maximumVisitedEntries else {
                return failedResult(
                    sourceID: source.id,
                    expectedSourceRevision: source.revision,
                    jobID: jobID,
                    startedAt: startedAt,
                    availability: .failed,
                    code: "entryLimitExceeded",
                    message: "The directory exceeds the \(Self.maximumVisitedEntries)-entry scan bound.",
                    visited: visited,
                    skipped: skipped
                )
            }

            let values: URLResourceValues
            do { values = try candidate.resourceValues(forKeys: Set(keys)) }
            catch {
                skipped += 1
                continue
            }
            if values.isDirectory == true {
                if !source.isRecursive || values.isSymbolicLink == true || values.isPackage == true {
                    enumerator.skipDescendants()
                }
                skipped += 1
                continue
            }
            let candidateComponents = candidate.standardizedFileURL.pathComponents
            let rootComponents = root.pathComponents
            guard candidateComponents.count > rootComponents.count,
                  candidateComponents.prefix(rootComponents.count).elementsEqual(rootComponents),
                  values.isRegularFile == true,
                  values.isSymbolicLink != true,
                  values.isAliasFile != true,
                  values.isHidden != true,
                  values.isPackage != true else {
                skipped += 1
                continue
            }
            let relativePath = candidateComponents.dropFirst(rootComponents.count).joined(separator: "/")
            let filename = candidate.lastPathComponent
            guard (try? ManagedRelativePath(relativePath)) != nil,
                  filename.lowercased().hasSuffix(".iso"),
                  Self.matchesAny(filename, patterns: source.includePatterns),
                  !Self.matchesAny(filename, patterns: source.excludePatterns),
                  let fileSize = values.fileSize, fileSize > 0,
                  let modificationDate = values.contentModificationDate else {
                skipped += 1
                continue
            }
            guard images.count < LibrarySourceScanResult.maximumImages else {
                return failedResult(
                    sourceID: source.id,
                    expectedSourceRevision: source.revision,
                    jobID: jobID,
                    startedAt: startedAt,
                    availability: .failed,
                    code: "imageLimitExceeded",
                    message: "The directory exceeds the \(LibrarySourceScanResult.maximumImages)-image scan bound.",
                    visited: visited,
                    skipped: skipped
                )
            }
            images.append(DiscoveredLibraryImage(
                id: Self.stableID(sourceID: source.id, relativePath: relativePath),
                sourceID: source.id,
                relativePath: relativePath,
                filename: filename,
                byteCount: Int64(fileSize),
                modificationDate: modificationDate,
                fileResourceIdentifier: Self.archiveIdentifier(values.fileResourceIdentifier),
                volumeIdentifier: Self.archiveIdentifier(values.volumeIdentifier),
                discoveredAt: now()
            ))
        }
        try Task.checkCancellation()
        if let enumerationFailure {
            return failedResult(
                sourceID: source.id,
                expectedSourceRevision: source.revision,
                jobID: jobID,
                startedAt: startedAt,
                availability: .unavailable,
                code: "enumerationFailed",
                message: enumerationFailure,
                visited: visited,
                skipped: skipped
            )
        }
        images.sort {
            let comparison = $0.relativePath.localizedCaseInsensitiveCompare($1.relativePath)
            return comparison == .orderedSame ? $0.id.uuidString < $1.id.uuidString : comparison == .orderedAscending
        }
        guard source.revision < UInt64(Int64.max) else {
            throw LibrarySourceContractError.invalid("The library source revision cannot advance further.")
        }
        images = try await discoveryInspector.inspect(
            images,
            sourceRevision: source.revision + 1,
            rootURL: root,
            rootDescriptor: rootDescriptor
        )
        let result = LibrarySourceScanResult(
            jobID: jobID,
            sourceID: source.id,
            expectedSourceRevision: source.revision,
            startedAt: startedAt,
            completedAt: now(),
            outcome: .completed,
            availability: .available,
            images: images,
            visitedEntryCount: visited,
            skippedEntryCount: skipped
        )
        try result.validateForPersistence()
        return result
    }

    private func failedResult(
        sourceID: UUID,
        expectedSourceRevision: UInt64,
        jobID: UUID,
        startedAt: Date,
        availability: LibrarySourceAvailability,
        bookmarkWasStale: Bool = false,
        code: String,
        message: String,
        visited: Int = 0,
        skipped: Int = 0
    ) -> LibrarySourceScanResult {
        LibrarySourceScanResult(
            jobID: jobID,
            sourceID: sourceID,
            expectedSourceRevision: expectedSourceRevision,
            startedAt: startedAt,
            completedAt: max(now(), startedAt),
            outcome: .failed,
            availability: availability,
            bookmarkWasStale: bookmarkWasStale,
            visitedEntryCount: visited,
            skippedEntryCount: skipped,
            errorCode: code,
            errorMessage: String(message.prefix(1_024))
        )
    }

    static func matchesAny(_ value: String, patterns: [String]) -> Bool {
        patterns.contains { globMatches(value.lowercased(), pattern: $0.lowercased()) }
    }

    private static func globMatches(_ value: String, pattern: String) -> Bool {
        let value = Array(value)
        let pattern = Array(pattern)
        var valueIndex = 0
        var patternIndex = 0
        var starIndex: Int?
        var starValueIndex = 0
        while valueIndex < value.count {
            if patternIndex < pattern.count,
               (pattern[patternIndex] == "?" || pattern[patternIndex] == value[valueIndex]) {
                valueIndex += 1
                patternIndex += 1
            } else if patternIndex < pattern.count, pattern[patternIndex] == "*" {
                starIndex = patternIndex
                patternIndex += 1
                starValueIndex = valueIndex
            } else if let starIndex {
                patternIndex = starIndex + 1
                starValueIndex += 1
                valueIndex = starValueIndex
            } else {
                return false
            }
        }
        while patternIndex < pattern.count, pattern[patternIndex] == "*" { patternIndex += 1 }
        return patternIndex == pattern.count
    }

    static func stableID(sourceID: UUID, relativePath: String) -> UUID {
        let digest = SHA256.hash(data: Data("\(sourceID.uuidString):\(relativePath.lowercased())".utf8))
        var bytes = Array(digest.prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    static func archiveIdentifier(_ identifier: (any NSCopying & NSSecureCoding & NSObjectProtocol)?) -> Data? {
        guard let identifier else { return nil }
        let data = try? NSKeyedArchiver.archivedData(withRootObject: identifier, requiringSecureCoding: true)
        guard let data, data.count <= 4_096 else { return nil }
        return data
    }
}
