import Darwin
import Foundation

/// Pure policy for the root helper's imported-Windows ISO handoff.
///
/// A mounted ISO's root directory carries ownership from the optical media
/// (commonly UID 0), not from the user-owned mount-point directory that it
/// covers.  Host ownership is therefore proven at the private staging root;
/// the covered media root is proven by its exact mount identity and hardened
/// read-only flags.
enum PrivilegedWindowsSMBSourceValidation {
    static let requiredMountFlags = UInt32(
        MNT_RDONLY | MNT_NODEV | MNT_NOEXEC | MNT_NOSUID | MNT_DONTBROWSE
    )

    static func permits(
        sourcePath: String,
        canonicalSourcePath: String,
        allowedRootPath: String,
        allowedRootOwner: uid_t,
        allowedRootMode: mode_t,
        sourceMode: mode_t,
        filesystemFlags: UInt32,
        mountedAt: String,
        mountedFrom: String,
        filesystemType: String,
        ownerUserID: UInt32
    ) -> Bool {
        guard ownerUserID > 0,
              sourcePath == canonicalSourcePath,
              sourcePath.hasPrefix("/"),
              allowedRootPath.hasPrefix("/"),
              URL(fileURLWithPath: canonicalSourcePath)
                .deletingLastPathComponent().standardizedFileURL.path == allowedRootPath,
              UUID(uuidString: URL(fileURLWithPath: canonicalSourcePath).lastPathComponent) != nil,
              allowedRootOwner == uid_t(ownerUserID),
              allowedRootMode & S_IFMT == S_IFDIR,
              allowedRootMode & (S_IWGRP | S_IWOTH) == 0,
              sourceMode & S_IFMT == S_IFDIR,
              filesystemFlags & requiredMountFlags == requiredMountFlags,
              mountedAt == canonicalSourcePath,
              isDiskImageDevice(mountedFrom),
              ["cd9660", "udf"].contains(filesystemType.lowercased()) else {
            return false
        }
        return true
    }

    private static func isDiskImageDevice(_ value: String) -> Bool {
        let prefix = "/dev/disk"
        guard value.hasPrefix(prefix) else { return false }
        let suffix = value.dropFirst(prefix.count)
        if suffix.allSatisfy(\.isNumber) { return !suffix.isEmpty }
        let components = suffix.split(separator: "s", omittingEmptySubsequences: false)
        return components.count == 2
            && !components[0].isEmpty
            && !components[1].isEmpty
            && components[0].allSatisfy(\.isNumber)
            && components[1].allSatisfy(\.isNumber)
    }
}

/// Selects the filesystem tree that a Windows SMB client is allowed to see.
///
/// The qualified ISO mount is already immutable. Publishing a directory of
/// POSIX symlinks to that mount is not equivalent: SMB2 exposes those links as
/// client-visible reparse points, including server-local absolute paths that a
/// Windows client cannot resolve. Keep the direct-source decision explicit and
/// validate the Setup topology before the share can be activated.
enum PrivilegedWindowsSMBPublicationSource {
    static func directSource(_ source: URL) throws -> URL {
        let standardized = source.standardizedFileURL
        try WindowsSMBClientVisibleSourceValidation.validate(at: standardized)
        return standardized
    }
}

/// Proves that the paths consumed by WinPE are real files/directories in the
/// client-visible namespace, rather than symbolic links that SMB would export
/// as reparse points.
enum WindowsSMBClientVisibleSourceValidation {
    private struct RequiredEntry {
        let relativePath: String
        let expectedType: mode_t
    }

    private static let requiredEntries: [RequiredEntry] = [
        RequiredEntry(relativePath: "setup.exe", expectedType: S_IFREG),
        RequiredEntry(relativePath: "boot", expectedType: S_IFDIR),
        RequiredEntry(relativePath: "boot/bcd", expectedType: S_IFREG),
        RequiredEntry(relativePath: "sources", expectedType: S_IFDIR),
        RequiredEntry(relativePath: "sources/install.wim", expectedType: S_IFREG),
    ]

    static func validate(at root: URL) throws {
        let standardizedRoot = root.standardizedFileURL
        let canonicalRoot = standardizedRoot.resolvingSymlinksInPath()
        var rootMetadata = stat()
        guard root.isFileURL,
              standardizedRoot.path == canonicalRoot.path,
              lstat(standardizedRoot.path, &rootMetadata) == 0,
              rootMetadata.st_mode & S_IFMT == S_IFDIR else {
            throw ServiceError.unsafePath(
                "The Windows SMB publication root is not an exact local directory."
            )
        }

        for required in requiredEntries {
            let candidate = standardizedRoot.appendingPathComponent(required.relativePath)
            var metadata = stat()
            guard lstat(candidate.path, &metadata) == 0,
                  metadata.st_mode & S_IFMT == required.expectedType,
                  required.expectedType != S_IFREG || metadata.st_size > 0 else {
                throw ServiceError.unsafePath(
                    "The Windows SMB publication contains a missing, empty, or symbolic Setup path."
                )
            }
        }
    }
}
