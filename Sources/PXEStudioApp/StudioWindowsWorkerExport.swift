import AppKit
import CryptoKit
import Darwin
import Foundation

struct StudioWindowsWorkerExportReceipt: Equatable, Sendable {
    let directory: URL
    let fileCount: Int
    let totalBytes: Int64
}

enum StudioWindowsWorkerExportError: Error, LocalizedError {
    case invalidPackage
    case invalidDestination
    case destinationExists
    case changedFile
    case io(String)

    var errorDescription: String? {
        switch self {
        case .invalidPackage:
            "The bundled Windows worker could not be verified. Reinstall the current IPXease app before exporting it."
        case .invalidDestination:
            "Choose a new folder inside a directly accessible local folder. Symbolic links are not supported."
        case .destinationExists:
            "That folder already exists. Choose a new name to preserve its contents."
        case .changedFile:
            "A file or folder changed during export. Choose a new destination and try again."
        case .io(let detail):
            "The Windows worker could not be exported. \(detail)"
        }
    }
}

/// An explicit file-panel action only. This copies reviewed own-code source and
/// guides; it does not install, run, enrol, trust, or provision a Windows worker.
@MainActor
enum StudioWindowsWorkerExportPanel {
    static func export(bundle: Bundle = .main) throws -> StudioWindowsWorkerExportReceipt? {
        guard let resources = bundle.resourceURL else {
            throw StudioWindowsWorkerExportError.invalidPackage
        }
        let panel = NSSavePanel()
        panel.title = "Export Windows Worker"
        panel.message = "Choose a name for a new folder. It will contain the Windows worker files and setup guides."
        panel.nameFieldStringValue = "IPXease Windows Worker"
        panel.canCreateDirectories = true
        panel.isExtensionHidden = true
        guard panel.runModal() == .OK, let destination = panel.url else { return nil }
        let acquired = destination.startAccessingSecurityScopedResource()
        defer { if acquired { destination.stopAccessingSecurityScopedResource() } }
        return try StudioWindowsWorkerExport.export(
            packageRoot: resources.appendingPathComponent("WindowsWorker", isDirectory: true),
            expectedManifestSHA256: StudioWindowsWorkerBundleIdentity.manifestSHA256,
            to: destination
        )
    }
}

/// All paths in the manifest are compared with this fixed list before they can
/// become filesystem names. Source bytes are bounded and fully verified before
/// any destination is created. Files are copied through pinned directory/file
/// descriptors and re-read before an exclusive rename publishes the new folder.
enum StudioWindowsWorkerExport {
    static let manifestName = "WindowsServicingWorker.source-manifest.json"
    static let workerNames: Set<String> = [
        "WindowsServicingWorker.ps1", "WindowsServicingWorker.cs",
        "WindowsServicingWorker.Tests.ps1", "WindowsServicingWorker.README.md",
        "WindowsDriverSourceExtractionWorker.ps1", "WindowsDriverSourceExtractionWorker.cs",
        "WindowsDriverSourceExtractionWorker.Tests.ps1", "WindowsDriverSourceExtractionWorker.Fixtures.cs",
        "WindowsDriverSourceExtractionWorker.README.md", "worker-config.example.json"
    ]
    static let maximumManifestBytes: Int64 = 64 * 1_024
    static let maximumFileBytes: Int64 = 2 * 1_024 * 1_024
    static let maximumPackageBytes: Int64 = 8 * 1_024 * 1_024

    private struct Manifest: Decodable {
        let schemaVersion: Int
        let files: [Entry]
        struct Entry: Decodable {
            let path: String
            let byteCount: Int64
            let sha256: String
        }
    }

    static func export(
        packageRoot: URL, expectedManifestSHA256: String, to destination: URL
    ) throws -> StudioWindowsWorkerExportReceipt {
        guard isDigest(expectedManifestSHA256) else {
            throw StudioWindowsWorkerExportError.invalidPackage
        }
        let package = try openDirectory(packageRoot)
        defer { Darwin.close(package) }
        let source = Darwin.openat(package, "Scripts", O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard source >= 0 else { throw StudioWindowsWorkerExportError.invalidPackage }
        defer { Darwin.close(source) }
        let manifestData = try read(source, name: manifestName, maximumBytes: maximumManifestBytes)
        guard digest(manifestData) == expectedManifestSHA256,
              let manifest = try? JSONDecoder().decode(Manifest.self, from: manifestData),
              manifest.schemaVersion == 1,
              manifest.files.count == workerNames.count,
              Set(manifest.files.map(\.path)) == Set(workerNames.map { "Scripts/" + $0 }) else {
            throw StudioWindowsWorkerExportError.invalidPackage
        }
        var verified: [(String, Data)] = [(manifestName, manifestData)]
        var totalBytes = Int64(manifestData.count)
        for entry in manifest.files.sorted(by: { $0.path < $1.path }) {
            // Strip only the already-checked constant prefix, never normalize a
            // manifest-supplied path or accept an additional directory component.
            let name = String(entry.path.dropFirst("Scripts/".count))
            guard entry.byteCount > 0, entry.byteCount <= maximumFileBytes,
                  isDigest(entry.sha256), workerNames.contains(name) else {
                throw StudioWindowsWorkerExportError.invalidPackage
            }
            let bytes = try read(source, name: name, maximumBytes: entry.byteCount)
            guard bytes.count == entry.byteCount, digest(bytes) == entry.sha256 else {
                throw StudioWindowsWorkerExportError.invalidPackage
            }
            totalBytes += entry.byteCount
            guard totalBytes <= maximumPackageBytes else { throw StudioWindowsWorkerExportError.invalidPackage }
            verified.append((name, bytes))
        }
        let components = try pathComponents(destination)
        guard let finalName = components.last else { throw StudioWindowsWorkerExportError.invalidDestination }
        let parentURL = destination.deletingLastPathComponent()
        let parent = try openDirectory(parentURL)
        defer { Darwin.close(parent) }
        var existing = stat()
        if Darwin.fstatat(parent, finalName, &existing, AT_SYMLINK_NOFOLLOW) == 0 {
            throw StudioWindowsWorkerExportError.destinationExists
        }
        guard errno == ENOENT else { throw ioError() }
        let parentIdentity = try directoryIdentity(parent)
        let stagingName = ".ipxease-worker-export-" + UUID().uuidString
        guard Darwin.mkdirat(parent, stagingName, 0o700) == 0 else { throw ioError() }
        let staging = Darwin.openat(parent, stagingName, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard staging >= 0 else {
            // No directory identity was acquired; do not remove an unverified path.
            throw StudioWindowsWorkerExportError.changedFile
        }
        defer { Darwin.close(staging) }
        let ownedIdentity = try directoryIdentity(staging)
        var published = false
        var scripts: Int32 = -1
        var ownedScriptsIdentity: DirectoryIdentity?
        defer {
            if !published {
                // Clean only this invocation's verified, descriptor-owned files.
                // A replaced directory name is never treated as our cleanup target.
                if scripts >= 0 {
                    for (name, _) in verified { _ = Darwin.unlinkat(scripts, name, 0) }
                    if let identity = ownedScriptsIdentity,
                       sameDirectory(parent: staging, name: "Scripts", identity: identity) {
                        _ = Darwin.unlinkat(staging, "Scripts", AT_REMOVEDIR)
                    }
                }
                if sameDirectory(parent: parent, name: stagingName, identity: ownedIdentity) {
                    _ = Darwin.unlinkat(parent, stagingName, AT_REMOVEDIR)
                }
            }
            if scripts >= 0 { Darwin.close(scripts) }
        }
        guard Darwin.mkdirat(staging, "Scripts", 0o700) == 0 else { throw ioError() }
        scripts = Darwin.openat(staging, "Scripts", O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard scripts >= 0 else { throw StudioWindowsWorkerExportError.changedFile }
        let scriptsIdentity = try directoryIdentity(scripts)
        ownedScriptsIdentity = scriptsIdentity
        for (name, bytes) in verified { try write(bytes, in: scripts, name: name) }
        for (name, bytes) in verified {
            guard try read(scripts, name: name, maximumBytes: Int64(bytes.count)) == bytes else {
                throw StudioWindowsWorkerExportError.changedFile
            }
        }
        guard sameDirectory(parent: staging, name: "Scripts", identity: scriptsIdentity),
              sameDirectory(parent: parent, name: stagingName, identity: ownedIdentity),
              try currentDirectory(parentURL, matches: parentIdentity) else {
            throw StudioWindowsWorkerExportError.changedFile
        }
        guard fsync(scripts) == 0, fsync(staging) == 0 else { throw ioError() }
        guard Darwin.renameatx_np(parent, stagingName, parent, finalName, UInt32(RENAME_EXCL)) == 0 else {
            if errno == EEXIST { throw StudioWindowsWorkerExportError.destinationExists }
            throw ioError()
        }
        // The rename never replaces another folder/file. Recheck the actual
        // published namespace and copied bytes before returning an export receipt.
        published = true
        guard sameDirectory(parent: parent, name: finalName, identity: ownedIdentity),
              sameDirectory(parent: staging, name: "Scripts", identity: scriptsIdentity),
              try currentDirectory(parentURL, matches: parentIdentity) else {
            throw StudioWindowsWorkerExportError.changedFile
        }
        for (name, bytes) in verified {
            guard try read(scripts, name: name, maximumBytes: Int64(bytes.count)) == bytes else {
                throw StudioWindowsWorkerExportError.changedFile
            }
        }
        guard fsync(parent) == 0 else { throw ioError() }
        return StudioWindowsWorkerExportReceipt(directory: destination, fileCount: verified.count, totalBytes: totalBytes)
    }

    private struct DirectoryIdentity: Equatable {
        let device: dev_t
        let inode: ino_t
        let mode: mode_t
        let owner: uid_t
        let group: gid_t
        init(_ info: stat) {
            device = info.st_dev; inode = info.st_ino; mode = info.st_mode
            owner = info.st_uid; group = info.st_gid
        }
    }

    private static func pathComponents(_ url: URL) throws -> [String] {
        guard url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost",
              url.path.hasPrefix("/"), !url.path.utf8.contains(0) else {
            throw StudioWindowsWorkerExportError.invalidDestination
        }
        let parts = url.path.split(separator: "/").map(String.init)
        guard parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && $0.utf8.count <= 255 }) else {
            throw StudioWindowsWorkerExportError.invalidDestination
        }
        return parts
    }

    private static func openDirectory(_ url: URL) throws -> Int32 {
        let components = try pathComponents(url)
        var current = Darwin.open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard current >= 0 else { throw ioError() }
        do {
            for part in components {
                let next = Darwin.openat(current, part, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
                guard next >= 0 else { throw StudioWindowsWorkerExportError.invalidDestination }
                Darwin.close(current); current = next
            }
            return current
        } catch { Darwin.close(current); throw error }
    }

    private static func directoryIdentity(_ descriptor: Int32) throws -> DirectoryIdentity {
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else {
            throw StudioWindowsWorkerExportError.changedFile
        }
        return DirectoryIdentity(info)
    }

    private static func sameDirectory(parent: Int32, name: String, identity: DirectoryIdentity) -> Bool {
        var info = stat()
        return Darwin.fstatat(parent, name, &info, AT_SYMLINK_NOFOLLOW) == 0 &&
            info.st_mode & S_IFMT == S_IFDIR && DirectoryIdentity(info) == identity
    }

    private static func currentDirectory(_ url: URL, matches identity: DirectoryIdentity) throws -> Bool {
        let current = try openDirectory(url)
        defer { Darwin.close(current) }
        return try directoryIdentity(current) == identity
    }

    private static func read(_ parent: Int32, name: String, maximumBytes: Int64) throws -> Data {
        let descriptor = Darwin.openat(parent, name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { throw StudioWindowsWorkerExportError.invalidPackage }
        defer { Darwin.close(descriptor) }
        var before = stat()
        guard fstat(descriptor, &before) == 0, before.st_mode & S_IFMT == S_IFREG,
              before.st_nlink == 1, before.st_size > 0, before.st_size <= maximumBytes else {
            throw StudioWindowsWorkerExportError.invalidPackage
        }
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while result.count <= maximumBytes {
            let count = buffer.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
            if count < 0, errno == EINTR { continue }
            guard count >= 0 else { throw ioError() }
            if count == 0 { break }
            result.append(contentsOf: buffer.prefix(count))
        }
        var after = stat(), named = stat()
        guard result.count == before.st_size, result.count <= maximumBytes,
              fstat(descriptor, &after) == 0,
              Darwin.fstatat(parent, name, &named, AT_SYMLINK_NOFOLLOW) == 0,
              sameFile(before, after), sameFile(after, named) else {
            throw StudioWindowsWorkerExportError.changedFile
        }
        return result
    }

    private static func sameFile(_ first: stat, _ second: stat) -> Bool {
        first.st_dev == second.st_dev && first.st_ino == second.st_ino && first.st_mode == second.st_mode &&
        first.st_uid == second.st_uid && first.st_gid == second.st_gid && first.st_nlink == second.st_nlink &&
        first.st_size == second.st_size && first.st_mtimespec.tv_sec == second.st_mtimespec.tv_sec &&
        first.st_mtimespec.tv_nsec == second.st_mtimespec.tv_nsec &&
        first.st_ctimespec.tv_sec == second.st_ctimespec.tv_sec && first.st_ctimespec.tv_nsec == second.st_ctimespec.tv_nsec
    }

    private static func write(_ bytes: Data, in parent: Int32, name: String) throws {
        let descriptor = Darwin.openat(parent, name, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw ioError() }
        defer { Darwin.close(descriptor) }
        try bytes.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let count = Darwin.write(descriptor, buffer.baseAddress!.advanced(by: offset), buffer.count - offset)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { throw ioError() }
                offset += count
            }
        }
        guard fsync(descriptor) == 0 else { throw ioError() }
    }

    private static func digest(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    private static func isDigest(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    private static func ioError() -> StudioWindowsWorkerExportError {
        .io(String(cString: strerror(errno)))
    }
}
