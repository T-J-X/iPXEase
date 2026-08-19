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
    /// enough for the largest staged bootstrap. The daemon additionally caps
    /// the total sealed payload at 64 MiB.
    public static let maximumEntryByteCount: Int64 = 16 * 1_048_576

    public struct Entry: Codable, Hashable, Sendable {
        public var relativePath: String
        public var sha256: String
        public var byteCount: Int64

        public init(relativePath: String, sha256: String, byteCount: Int64) throws {
            guard !relativePath.isEmpty,
                  relativePath.utf8.count <= 255,
                  !relativePath.hasPrefix("/"),
                  !relativePath.contains("\\"),
                  !relativePath.contains("\0"),
                  relativePath.split(separator: "/").allSatisfy({ $0 != "." && $0 != ".." }) else {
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
    }

    public var schemaVersion: Int
    public var entries: [Entry]

    public init(schemaVersion: Int = 1, entries: [Entry]) {
        self.schemaVersion = schemaVersion
        self.entries = entries
    }

    public func entry(forPath path: String) -> Entry? {
        var clean = path
        while clean.hasPrefix("/") || clean.hasPrefix("\\") {
            clean.removeFirst()
        }
        return entries.first {
            $0.relativePath == path || $0.relativePath == clean || $0.relativePath.caseInsensitiveCompare(clean) == .orderedSame
        }
    }

    public var totalPayloadBytes: Int64 {
        entries.reduce(0) { $0 + $1.byteCount }
    }
}

public enum MiniTFTPPayloadError: Error, Equatable, Sendable {
    case unsafeManifestPath(String)
    case invalidManifestDigest(String)
    case invalidManifestByteCount(String)
    case duplicateManifestPath(String)
    case manifestFileUnreadable(String)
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
        guard manifest.schemaVersion == 1 else {
            throw MiniTFTPPayloadError.manifestFileUnreadable("Unsupported payload manifest schema.")
        }
        var seen = Set<String>()
        for entry in manifest.entries {
            guard seen.insert(entry.relativePath).inserted else {
                throw MiniTFTPPayloadError.duplicateManifestPath(entry.relativePath)
            }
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
