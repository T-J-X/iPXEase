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
        MNT_RDONLY | MNT_NODEV | MNT_NOEXEC | MNT_NOSUID | MNT_DONTBROWSE | MNT_QUARANTINE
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
