import CryptoKit
import Foundation

/// The sealed read-only payload the mini-TFTP runner serves (design Phase C).
/// The manifest is the complete serve boundary: every entry is hash-bound and
/// the runner refuses any path that is not an exact manifest entry. The
/// payload bytes are staged by the app and verified against this manifest
/// before the runner binds the privileged TFTP port.
public struct MiniTFTPPayloadManifest: Codable, Hashable, Sendable {
    /// Matches the app-side staging guard: bundled bootstraps (undionly.kpxe,
    /// ipxe-unsigned.efi, …) exceed 1 MiB, so the per-entry cap must be large
    /// enough for the largest staged bootstrap.
    public static let maximumEntryByteCount: Int64 = 16 * 1_048_576
    /// The complete sealed payload is bounded independently of entry count.
    public static let maximumTotalPayloadByteCount: Int64 = 64 * 1_048_576

    public struct Entry: Codable, Hashable, Sendable {
        public var relativePath: String
        public var sha256: String
        public var byteCount: Int64

        private enum CodingKeys: String, CodingKey {
            case relativePath
            case sha256
            case byteCount
        }

        public init(relativePath: String, sha256: String, byteCount: Int64) throws {
            guard Self.isSafeRelativePath(relativePath) else {
                throw MiniTFTPPayloadError.unsafeManifestPath(relativePath)
            }
            guard sha256.count == 64,
                  sha256.utf8.allSatisfy({ ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102) }) else {
                throw MiniTFTPPayloadError.invalidManifestDigest(relativePath)
            }
            guard byteCount >= 0, byteCount <= MiniTFTPPayloadManifest.maximumEntryByteCount else {
                throw MiniTFTPPayloadError.invalidManifestByteCount(relativePath)
            }
            self.relativePath = relativePath
            self.sha256 = sha256
            self.byteCount = byteCount
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            try self.init(
                relativePath: container.decode(String.self, forKey: .relativePath),
                sha256: container.decode(String.self, forKey: .sha256),
                byteCount: container.decode(Int64.self, forKey: .byteCount)
            )
        }

        public func validate() throws {
            _ = try Self(
                relativePath: relativePath,
                sha256: sha256,
                byteCount: byteCount
            )
        }

        fileprivate static func isSafeRelativePath(_ path: String) -> Bool {
            guard !path.isEmpty,
                  path.utf8.count <= 255,
                  !path.hasPrefix("/"),
                  !path.contains("\\"),
                  !path.contains("\0") else {
                return false
            }
            return path.split(separator: "/", omittingEmptySubsequences: false)
                .allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
        }
    }

    public var schemaVersion: Int
    public var entries: [Entry]

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case entries
    }

    public init(schemaVersion: Int = 1, entries: [Entry]) {
        self.schemaVersion = schemaVersion
        self.entries = entries
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            schemaVersion: try container.decode(Int.self, forKey: .schemaVersion),
            entries: try container.decode([Entry].self, forKey: .entries)
        )
        try validate()
    }

    public func validate() throws {
        _ = try validatedTotalPayloadBytes()
    }

    public func validatedTotalPayloadBytes() throws -> Int64 {
        guard schemaVersion == 1 else {
            throw MiniTFTPPayloadError.manifestFileUnreadable(
                "Unsupported payload manifest schema."
            )
        }
        var seen = Set<String>()
        var total: Int64 = 0
        for entry in entries {
            try entry.validate()
            let lookupKey = Self.lookupKey(for: entry.relativePath)
            guard seen.insert(lookupKey).inserted else {
                throw MiniTFTPPayloadError.duplicateManifestPath(entry.relativePath)
            }
            let (next, overflow) = total.addingReportingOverflow(entry.byteCount)
            guard !overflow, next <= Self.maximumTotalPayloadByteCount else {
                throw MiniTFTPPayloadError.manifestPayloadTooLarge
            }
            total = next
        }
        return total
    }

    public func entry(forPath path: String) -> Entry? {
        var clean = path
        while clean.hasPrefix("/") {
            clean.removeFirst()
        }
        guard Entry.isSafeRelativePath(clean) else { return nil }
        let lookupKey = Self.lookupKey(for: clean)
        return entries.first {
            Self.lookupKey(for: $0.relativePath) == lookupKey
        }
    }

    /// Invalid manifests report the maximum integer so non-throwing legacy
    /// safety-limit checks continue to fail closed without arithmetic traps.
    public var totalPayloadBytes: Int64 {
        (try? validatedTotalPayloadBytes()) ?? Int64.max
    }

    private static func lookupKey(for path: String) -> String {
        path.lowercased()
    }
}

public enum MiniTFTPPayloadError: Error, Equatable, Sendable {
    case unsafeManifestPath(String)
    case invalidManifestDigest(String)
    case invalidManifestByteCount(String)
    case duplicateManifestPath(String)
    case manifestPayloadTooLarge
    case manifestFileUnreadable(String)
    case payloadRootInvalid
    case payloadDirectoryInvalid(String)
    case payloadFileInvalid(String)
    case payloadFileMissing(String)
    case payloadHashMismatch(String)
    case payloadByteCountMismatch(String)
}

/// The runner's receipt for a sealed payload installation.
public struct MiniTFTPPayloadInstallResult: Codable, Hashable, Sendable {
    public var boundPort: UInt16
    public var entryCount: Int
    public var totalPayloadBytes: Int64

    public init(boundPort: UInt16, entryCount: Int, totalPayloadBytes: Int64) {
        self.boundPort = boundPort
        self.entryCount = entryCount
        self.totalPayloadBytes = totalPayloadBytes
    }
}

/// Verifies a staged payload directory against the manifest: every entry must
/// exist with the exact digest and byte count. Extra files in the directory
/// are ignored at this layer (the serve boundary is the manifest, not the
/// directory listing); the runner only ever resolves manifest entries.
public enum MiniTFTPPayloadVerifier {
    public static func verify(
        payloadRoot: URL,
        manifest: MiniTFTPPayloadManifest
    ) throws {
        try manifest.validate()
        for entry in manifest.entries {
            let fileURL = payloadRoot.appendingPathComponent(entry.relativePath)
            guard FileManager.default.fileExists(atPath: fileURL.path) else {
                throw MiniTFTPPayloadError.payloadFileMissing(entry.relativePath)
            }
            let values = try fileURL.resourceValues(forKeys: [.fileSizeKey])
            guard let size = values.fileSize, Int64(size) == entry.byteCount else {
                throw MiniTFTPPayloadError.payloadByteCountMismatch(entry.relativePath)
            }
            guard try sha256Hex(of: fileURL) == entry.sha256 else {
                throw MiniTFTPPayloadError.payloadHashMismatch(entry.relativePath)
            }
        }
    }

    private static func sha256Hex(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
