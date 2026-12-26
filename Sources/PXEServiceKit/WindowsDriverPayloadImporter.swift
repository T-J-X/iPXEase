import CryptoKit
import Darwin
import Foundation
import PXECore

public struct WindowsDriverPayloadFile: Codable, Equatable, Sendable {
    public var filename: String
    public var byteCount: Int64
    public var sha256: String

    public init(filename: String, byteCount: Int64, sha256: String) {
        self.filename = filename
        self.byteCount = byteCount
        self.sha256 = sha256
    }
}

public struct WindowsDriverPayloadManifest: Codable, Equatable, Sendable {
    public var sourceID: UUID
    public var infFilename: String
    public var files: [WindowsDriverPayloadFile]

    public init(sourceID: UUID, infFilename: String, files: [WindowsDriverPayloadFile]) {
        self.sourceID = sourceID
        self.infFilename = infFilename
        self.files = files
    }
}

/// Copies an explicitly selected flat INF package without modifying its bytes.
/// The manifest binds managed delivery bytes; Windows still verifies package
/// signatures and device compatibility when loading and staging the driver.
public enum WindowsDriverPayloadImporter {
    public static let maximumFileBytes: Int64 = 16 * 1_024 * 1_024
    public static let maximumPackageBytes: Int64 = 32 * 1_024 * 1_024
    public static let maximumFiles = 64
    private static let maximumManifestBytes: Int64 = 64 * 1_024
    private static let manifestName = "manifest.json"

    /// The caller owns security-scoped access for the complete duration.
    public static func importDirectory(
        _ sourceURL: URL, sourceID: UUID, libraryRoot: URL
    ) throws -> WindowsDriverDeliveryReference {
        let source = try openDirectory(sourceURL)
        defer { close(source) }
        let sourceBefore = try metadata(source)
        let names = try directoryNames(source)
        try validateNames(names)
        guard names.count <= WindowsDriverBootPreparation.maximumInjectedDriverFiles else {
            throw invalid("The driver package exceeds the boot loader's \(WindowsDriverBootPreparation.maximumInjectedDriverFiles)-file delivery limit.")
        }
        let root = try openDirectory(libraryRoot)
        defer { close(root) }
        try validateManagedDirectory(root, exactPermissions: false)
        let payloads = try managedChild(root, name: "DriverPayloads", create: true)
        defer { close(payloads) }
        let stagingName = ".staging-\(UUID().uuidString.lowercased())"
        guard mkdirat(payloads, stagingName, 0o700) == 0 else { throw failure("create driver staging") }
        let staging = try managedChild(payloads, name: stagingName, create: false)
        defer { close(staging) }
        let stagingIdentity = try metadata(staging)
        var committed = false
        var copiedNames: [String] = []
        defer {
            if !committed, let current = try? namedMetadata(payloads, name: stagingName),
               let retained = try? metadata(staging),
               current.st_dev == stagingIdentity.st_dev,
               current.st_ino == stagingIdentity.st_ino,
               current.st_uid == stagingIdentity.st_uid,
               current.st_mode == stagingIdentity.st_mode,
               sameIdentity(current, retained) {
                // macOS changes a directory's link count as files are added.
                // Keep the original inode binding, but compare its current
                // named identity with the still-owned descriptor for cleanup.
                for name in copiedNames { _ = unlinkat(staging, name, 0) }
                _ = unlinkat(staging, manifestName, 0)
                _ = unlinkat(payloads, stagingName, AT_REMOVEDIR)
            }
        }
        var files: [WindowsDriverPayloadFile] = []
        var sourceIdentities: [String: stat] = [:]
        var total: Int64 = 0
        for name in names.sorted() {
            try Task.checkCancellation()
            let file = try openRegular(source, name: name, managed: false)
            defer { close(file) }
            let before = try metadata(file)
            guard before.st_size > 0, before.st_size <= maximumFileBytes else {
                throw invalid("A driver file exceeds the 16 MiB delivery limit or is empty.")
            }
            total += Int64(before.st_size)
            guard total <= maximumPackageBytes else { throw invalid("The driver package exceeds 32 MiB.") }
            let destination = openat(staging, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard destination >= 0 else { throw failure("create a managed driver file") }
            copiedNames.append(name)
            defer { close(destination) }
            try RunnerSecureFilesystem.stripExtendedACL(destination, role: "managed driver file")
            let measured = try hashAndCopy(file, to: destination, limit: maximumFileBytes)
            guard sameSnapshot(before, try metadata(file)),
                  sameSnapshot(before, try namedMetadata(source, name: name)),
                  measured.byteCount == Int64(before.st_size) else {
                throw invalid("The selected driver source changed while it was copied.")
            }
            guard fchmod(destination, 0o400) == 0 else { throw failure("seal a managed driver file") }
            try synchronizeDescriptor(destination, full: false)
            files.append(.init(filename: name, byteCount: measured.byteCount, sha256: measured.sha256))
            sourceIdentities[name] = before
        }
        let stagingURL = libraryRoot.appendingPathComponent("DriverPayloads/\(stagingName)", isDirectory: true)
        try verifyDirectoryBinding(libraryRoot, descriptor: root)
        try verifyDirectoryBinding(stagingURL, descriptor: staging)
        let inf = try validatePackage(at: stagingURL, filenames: names)
        let manifest = WindowsDriverPayloadManifest(sourceID: sourceID, infFilename: inf, files: files)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let manifestData = try encoder.encode(manifest)
        guard manifestData.count <= maximumManifestBytes else { throw invalid("The driver manifest exceeds its size limit.") }
        try writeManifest(manifestData, directory: staging)
        // Recheck the entire selected snapshot, including files copied earlier.
        guard names == (try directoryNames(source)), sameSnapshot(sourceBefore, try metadata(source)) else {
            throw invalid("The selected driver directory changed during import.")
        }
        for file in files {
            let descriptor = try openRegular(source, name: file.filename, managed: false)
            defer { close(descriptor) }
            let measured = try hashAndCopy(descriptor, to: nil, limit: maximumFileBytes)
            guard let expected = sourceIdentities[file.filename],
                  sameSnapshot(expected, try metadata(descriptor)),
                  sameSnapshot(expected, try namedMetadata(source, name: file.filename)),
                  measured.byteCount == file.byteCount, measured.sha256 == file.sha256 else {
                throw invalid("The selected driver source changed before publication.")
            }
        }
        for (name, expected) in sourceIdentities {
            guard sameSnapshot(expected, try namedMetadata(source, name: name)) else {
                throw invalid("The selected driver source changed before publication.")
            }
        }
        try verifyDirectoryBinding(sourceURL, descriptor: source)
        try verifyDirectoryBinding(libraryRoot, descriptor: root)
        try verifyDirectoryBinding(stagingURL, descriptor: staging)
        try synchronizeDescriptor(staging, full: false)
        try Task.checkCancellation()
        let destinationName = sourceID.uuidString
        let asset = BootAsset(
            kind: .metadata,
            relativePath: try ManagedRelativePath(rawValue: "DriverPayloads/\(destinationName)/\(manifestName)"),
            byteCount: Int64(manifestData.count), sha256: digest(manifestData)
        )
        let reference = WindowsDriverDeliveryReference(sourceID: sourceID, manifest: asset)
        guard renameatx_np(payloads, stagingName, payloads, destinationName, UInt32(RENAME_EXCL)) == 0 else {
            let renameError = errno
            guard renameError == EEXIST else {
                throw posixFailure("publish the driver package without replacing existing content", code: renameError)
            }
            // Repeated selections may reuse only the fully verified, identical
            // package. The existing directory is never altered or repaired.
            let existing = try resolveAndValidate(reference, libraryRoot: libraryRoot)
            guard existing == manifest else {
                throw invalid("The existing driver package differs from the selected source.")
            }
            guard names == (try directoryNames(source)),
                  sameSnapshot(sourceBefore, try metadata(source)) else {
                throw invalid("The selected driver directory changed before reuse.")
            }
            for (name, expected) in sourceIdentities {
                guard sameSnapshot(expected, try namedMetadata(source, name: name)) else {
                    throw invalid("The selected driver source changed before reuse.")
                }
            }
            try verifyDirectoryBinding(sourceURL, descriptor: source)
            try verifyDirectoryBinding(libraryRoot, descriptor: root)
            try verifyDirectoryBinding(libraryRoot.appendingPathComponent("DriverPayloads", isDirectory: true), descriptor: payloads)
            try verifyDirectoryBinding(stagingURL, descriptor: staging)
            try Task.checkCancellation()
            // Keep committed false so the defer removes only this fresh stage.
            return reference
        }
        committed = true
        try synchronizeDescriptor(payloads, full: false)
        _ = try resolveAndValidate(reference, libraryRoot: libraryRoot)
        return reference
    }

    public static func resolveAndValidate(
        _ reference: WindowsDriverDeliveryReference, libraryRoot: URL
    ) throws -> WindowsDriverPayloadManifest {
        try reference.validateForPersistence()
        let relative = "DriverPayloads/\(reference.sourceID.uuidString)/\(manifestName)"
        guard reference.manifest.kind == .metadata,
              reference.manifest.relativePath.rawValue == relative,
              let size = reference.manifest.byteCount, size > 0, size <= maximumManifestBytes,
              let expectedHash = reference.manifest.sha256, validDigest(expectedHash) else {
            throw invalid("The driver delivery reference is not a bounded managed manifest.")
        }
        let root = try openDirectory(libraryRoot)
        defer { close(root) }
        try validateManagedDirectory(root, exactPermissions: false)
        let payloads = try managedChild(root, name: "DriverPayloads", create: false)
        defer { close(payloads) }
        let directory = try managedChild(payloads, name: reference.sourceID.uuidString, create: false)
        defer { close(directory) }
        let manifestFile = try openRegular(directory, name: manifestName, managed: true)
        defer { close(manifestFile) }
        let before = try metadata(manifestFile)
        let data = try readBounded(manifestFile, limit: maximumManifestBytes)
        guard data.count == size, digest(data) == expectedHash,
              sameSnapshot(before, try metadata(manifestFile)),
              sameSnapshot(before, try namedMetadata(directory, name: manifestName)) else { throw invalid("The managed driver manifest changed.") }
        let manifest = try JSONDecoder().decode(WindowsDriverPayloadManifest.self, from: data)
        guard manifest.sourceID == reference.sourceID else { throw invalid("The driver manifest belongs to a different source.") }
        let names = manifest.files.map(\.filename)
        try validateNames(names)
        guard names.contains(manifest.infFilename),
              Set(try directoryNames(directory)) == Set(names + [manifestName]) else {
            throw invalid("The managed driver directory does not match its manifest.")
        }
        var total: Int64 = 0
        for file in manifest.files {
            try Task.checkCancellation()
            guard file.byteCount > 0, file.byteCount <= maximumFileBytes, validDigest(file.sha256) else {
                throw invalid("The driver manifest contains an invalid file declaration.")
            }
            total += file.byteCount
            guard total <= maximumPackageBytes else { throw invalid("The driver package exceeds 32 MiB.") }
            let descriptor = try openRegular(directory, name: file.filename, managed: true)
            defer { close(descriptor) }
            let before = try metadata(descriptor)
            let measured = try hashAndCopy(descriptor, to: nil, limit: maximumFileBytes)
            guard Int64(before.st_size) == file.byteCount, measured.byteCount == file.byteCount,
                  measured.sha256 == file.sha256, sameSnapshot(before, try metadata(descriptor)),
                  sameSnapshot(before, try namedMetadata(directory, name: file.filename)) else {
                throw invalid("A managed driver file no longer matches its delivered identity.")
            }
        }
        let directoryURL = libraryRoot.appendingPathComponent("DriverPayloads/\(reference.sourceID.uuidString)", isDirectory: true)
        try verifyDirectoryBinding(libraryRoot, descriptor: root)
        try verifyDirectoryBinding(directoryURL, descriptor: directory)
        guard try validatePackage(at: directoryURL, filenames: names) == manifest.infFilename else {
            throw invalid("The driver INF does not match its manifest.")
        }
        try verifyDirectoryBinding(directoryURL, descriptor: directory)
        guard sameSnapshot(before, try namedMetadata(directory, name: manifestName)) else {
            throw invalid("The managed driver manifest changed during validation.")
        }
        try Task.checkCancellation()
        return manifest
    }

    public static func validatedURL(
        file: WindowsDriverPayloadFile, reference: WindowsDriverDeliveryReference, libraryRoot: URL
    ) throws -> URL {
        let manifest = try resolveAndValidate(reference, libraryRoot: libraryRoot)
        guard manifest.files.contains(file) else { throw invalid("The requested driver file is absent from the verified package.") }
        return libraryRoot.appendingPathComponent("DriverPayloads/\(reference.sourceID.uuidString)/\(file.filename)")
    }

    private static func validatePackage(at url: URL, filenames: [String]) throws -> String {
        let inspection = try WindowsDriverInventory.inspect(url: url)
        guard inspection.disposition == .inventoryReady, inspection.records.count == 1,
              let record = inspection.records.first, record.architectures.contains(.x86_64),
              let catalog = record.catalogRelativePath, safeFilename(catalog),
              filenames.filter({ $0.lowercased().hasSuffix(".cat") }).count == 1,
              filenames.contains(where: { $0.caseInsensitiveCompare(catalog) == .orderedSame }),
              record.payloadRelativePaths.allSatisfy({ payload in
                  safeFilename(payload) && filenames.contains(where: { $0.caseInsensitiveCompare(payload) == .orderedSame })
              }) else {
            throw invalid("Select one complete, flat x64 INF package with its catalog and all referenced files.")
        }
        try validateFlatINFClosure(at: url, infFilename: record.relativePath, filenames: filenames)
        if record.relativePath == "iaStorVD.inf" {
            let required = ["iaStorVD.inf", "iaStorVD.cat", "iaStorVD.sys", "RstMwService.exe", "RstMwEventLogMsg.dll"]
            guard required.allSatisfy(filenames.contains) else { throw invalid("The selected Intel VMD package is incomplete.") }
        }
        return record.relativePath
    }

    /// Inventory supplies architecture and hardware evidence, but this bounded
    /// delivery route additionally checks copy declarations independent of their
    /// section order. It does not attempt general INF string/path expansion.
    private static func validateFlatINFClosure(at url: URL, infFilename: String, filenames: [String]) throws {
        let directory = try openDirectory(url)
        defer { close(directory) }
        let descriptor = try openRegular(directory, name: infFilename, managed: true)
        defer { close(descriptor) }
        let before = try metadata(descriptor)
        let data = try readBounded(descriptor, limit: Int64(WindowsDriverInventory.maximumINFBytes))
        guard sameSnapshot(before, try metadata(descriptor)),
              sameSnapshot(before, try namedMetadata(directory, name: infFilename)) else {
            throw invalid("The driver INF changed during closure inspection.")
        }
        let utf16 = data.starts(with: [0xFF, 0xFE]) || (data.count >= 2 && data.dropFirst().contains(0))
        guard let decoded = String(data: data, encoding: utf16 ? .utf16LittleEndian : .utf8) else {
            throw invalid("The selected driver INF has an unsupported text encoding.")
        }
        var section = ""
        var sections: [String: [String]] = [:]
        var copySections = Set<String>()
        var requiredNames = Set<String>()
        for raw in decoded.replacingOccurrences(of: "\u{FEFF}", with: "").components(separatedBy: .newlines) {
            let line = String(raw.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            if line.first == "[", line.last == "]" {
                section = String(line.dropFirst().dropLast()).lowercased()
                continue
            }
            sections[section, default: []].append(line)
            let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            if section == "sourcedisksfiles" || section.hasPrefix("sourcedisksfiles.") {
                guard parts.count == 2 else { throw invalid("A source-file declaration is not a bounded flat filename.") }
                requiredNames.insert(unquote(String(parts[0])))
            }
            if parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "copyfiles" {
                for token in parts[1].split(separator: ",", omittingEmptySubsequences: false) {
                    let value = unquote(String(token))
                    guard !value.isEmpty else { throw invalid("A driver copy declaration is empty.") }
                    if value.hasPrefix("@") { requiredNames.insert(unquote(String(value.dropFirst()))) }
                    else { copySections.insert(value.lowercased()) }
                }
            }
        }
        for copySection in copySections {
            guard let lines = sections[copySection], !lines.isEmpty else {
                throw invalid("The selected driver package has an unresolved copy section.")
            }
            for line in lines {
                guard !line.contains("=") else { throw invalid("Driver filename expansion is unsupported by the flat delivery route.") }
                let fields = line.split(separator: ",", omittingEmptySubsequences: false).map { unquote(String($0)) }
                guard let destination = fields.first, safeFilename(destination) else {
                    throw invalid("The driver copy section contains an unsafe filename.")
                }
                // INF copy rows may name an alternative source in field two.
                let source = fields.count > 1 && !fields[1].isEmpty ? fields[1] : destination
                requiredNames.insert(source)
            }
        }
        let available = Set(filenames.map { $0.lowercased() })
        guard requiredNames.allSatisfy({ safeFilename($0) && available.contains($0.lowercased()) }) else {
            throw invalid("The driver INF references a missing file, unresolved token, or unsupported nested path.")
        }
    }

    private static func unquote(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    }

    private static func validateNames(_ names: [String]) throws {
        guard names.count >= 2, names.count <= maximumFiles,
              names.allSatisfy(safeFilename), !names.contains(where: { $0.lowercased() == manifestName }),
              Set(names.map { $0.lowercased() }).count == names.count,
              names.filter({ $0.lowercased().hasSuffix(".inf") }).count == 1 else {
            throw invalid("The driver package must have safe, unique filenames and exactly one INF.")
        }
    }

    private static func safeFilename(_ name: String) -> Bool {
        guard !name.isEmpty, name.utf8.count <= 120, name.first != ".", name.last != "." else { return false }
        let base = name.split(separator: ".", maxSplits: 1).first?.uppercased() ?? ""
        let reserved = Set(["CON", "PRN", "AUX", "NUL"] + (1...9).flatMap { ["COM\($0)", "LPT\($0)"] })
        guard !reserved.contains(base) else { return false }
        return name.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [45, 46, 95].contains($0) }
    }

    private static func openDirectory(_ url: URL) throws -> Int32 {
        guard url.isFileURL, url.path.hasPrefix("/"), !url.path.contains("\0"),
              !url.pathComponents.contains("..") else { throw invalid("A driver directory must be an absolute physical path.") }
        var current = open("/", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard current >= 0 else { throw failure("open the filesystem root") }
        do {
            for name in url.pathComponents where name != "/" && name != "." {
                let next = openat(current, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
                guard next >= 0 else { throw failure("open a physical driver path component") }
                close(current)
                current = next
            }
            return current
        } catch { close(current); throw error }
    }

    private static func managedChild(_ parent: Int32, name: String, create: Bool) throws -> Int32 {
        var created = false
        if create {
            if mkdirat(parent, name, 0o700) == 0 { created = true }
            else if errno != EEXIST { throw failure("create a private driver directory") }
        }
        let descriptor = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw failure("open a private driver directory") }
        do {
            if created { try RunnerSecureFilesystem.stripExtendedACL(descriptor, role: "driver payload directory") }
            try validateManagedDirectory(descriptor, exactPermissions: true)
            return descriptor
        } catch { close(descriptor); throw error }
    }

    private static func validateManagedDirectory(_ descriptor: Int32, exactPermissions: Bool) throws {
        let info = try metadata(descriptor)
        guard info.st_mode & S_IFMT == S_IFDIR, info.st_uid == geteuid(),
              info.st_mode & 0o022 == 0,
              !exactPermissions || info.st_mode & 0o7777 == 0o700 else {
            throw invalid("Managed driver directories must be private and owned by the current operator.")
        }
        try RunnerSecureFilesystem.validateRestrictiveExtendedACL(descriptor, role: "managed driver directory")
    }

    private static func openRegular(_ parent: Int32, name: String, managed: Bool) throws -> Int32 {
        let before = try namedMetadata(parent, name: name)
        guard before.st_mode & S_IFMT == S_IFREG, before.st_nlink == 1 else { throw invalid("Driver files must be singly linked regular files.") }
        let descriptor = openat(parent, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard descriptor >= 0 else { throw failure("open a driver file read-only") }
        do {
            let after = try metadata(descriptor)
            guard sameSnapshot(before, after) else { throw invalid("A driver file changed while it was opened.") }
            if managed {
                guard after.st_uid == geteuid(), after.st_mode & 0o7777 == 0o400 else { throw invalid("A managed driver file has unexpected ownership or permissions.") }
                try RunnerSecureFilesystem.validateNoExtendedACL(descriptor, role: "managed driver file")
            }
            return descriptor
        } catch { close(descriptor); throw error }
    }

    private static func directoryNames(_ descriptor: Int32) throws -> [String] {
        let scan = openat(descriptor, ".", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard scan >= 0 else { throw failure("open driver directory enumeration") }
        guard let stream = fdopendir(scan) else { close(scan); throw failure("enumerate a driver directory") }
        defer { closedir(stream) }
        var names: [String] = []
        while true {
            errno = 0
            guard let entry = readdir(stream) else {
                guard errno == 0 else { throw failure("finish driver directory enumeration") }
                return names.sorted()
            }
            let count = Int(entry.pointee.d_namlen)
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: UInt8.self, capacity: 256) {
                    String(bytes: UnsafeBufferPointer(start: $0, count: count), encoding: .utf8)
                }
            }
            guard let name else { throw invalid("A driver filename is not valid UTF-8.") }
            if name == "." || name == ".." { continue }
            names.append(name)
            guard names.count <= maximumFiles + 1 else { throw invalid("The driver directory contains too many entries.") }
        }
    }

    private static func hashAndCopy(_ source: Int32, to destination: Int32?, limit: Int64) throws -> (byteCount: Int64, sha256: String) {
        var hasher = SHA256()
        var count: Int64 = 0
        var buffer = [UInt8](repeating: 0, count: 64 * 1_024)
        while true {
            try Task.checkCancellation()
            let bytes = buffer.withUnsafeMutableBytes { read(source, $0.baseAddress, $0.count) }
            if bytes == 0 { break }
            guard bytes > 0 else { if errno == EINTR { continue }; throw failure("read a driver file") }
            count += Int64(bytes)
            guard count <= limit else { throw invalid("A driver file grew beyond the delivery limit.") }
            let data = Data(buffer.prefix(bytes))
            hasher.update(data: data)
            if let destination { try writeAll(data, descriptor: destination) }
        }
        return (count, hasher.finalize().map { String(format: "%02x", $0) }.joined())
    }

    private static func readBounded(_ descriptor: Int32, limit: Int64) throws -> Data {
        let before = try metadata(descriptor)
        guard before.st_size > 0, before.st_size <= limit else { throw invalid("The driver manifest exceeds its delivery limit.") }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4 * 1_024)
        while true {
            let bytes = buffer.withUnsafeMutableBytes { read(descriptor, $0.baseAddress, $0.count) }
            if bytes == 0 { return data }
            guard bytes > 0 else { if errno == EINTR { continue }; throw failure("read the driver manifest") }
            guard Int64(data.count + bytes) <= limit else { throw invalid("The driver manifest grew beyond its limit.") }
            data.append(contentsOf: buffer.prefix(bytes))
        }
    }

    private static func writeManifest(_ data: Data, directory: Int32) throws {
        let descriptor = openat(directory, manifestName, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw failure("create the driver manifest") }
        defer { close(descriptor) }
        try RunnerSecureFilesystem.stripExtendedACL(descriptor, role: "driver manifest")
        try writeAll(data, descriptor: descriptor)
        guard fchmod(descriptor, 0o400) == 0 else { throw failure("seal the driver manifest") }
        try synchronizeDescriptor(descriptor, full: false)
    }

    private static func writeAll(_ data: Data, descriptor: Int32) throws {
        try data.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                let count = write(descriptor, raw.baseAddress!.advanced(by: offset), raw.count - offset)
                guard count > 0 else { if errno == EINTR { continue }; throw failure("write managed driver bytes") }
                offset += count
            }
        }
    }

    private static func metadata(_ descriptor: Int32) throws -> stat {
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { throw failure("inspect driver content") }
        return info
    }

    private static func namedMetadata(_ parent: Int32, name: String) throws -> stat {
        var info = stat()
        guard fstatat(parent, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { throw failure("inspect a driver directory entry") }
        return info
    }

    private static func verifyDirectoryBinding(_ url: URL, descriptor: Int32) throws {
        let reopened = try openDirectory(url)
        defer { close(reopened) }
        guard sameIdentity(try metadata(reopened), try metadata(descriptor)) else { throw invalid("A driver directory was replaced during the operation.") }
    }

    private static func sameIdentity(_ a: stat, _ b: stat) -> Bool {
        a.st_dev == b.st_dev && a.st_ino == b.st_ino && a.st_uid == b.st_uid && a.st_mode == b.st_mode && a.st_nlink == b.st_nlink
    }

    private static func sameSnapshot(_ a: stat, _ b: stat) -> Bool {
        sameIdentity(a, b) && a.st_size == b.st_size && a.st_mtimespec.tv_sec == b.st_mtimespec.tv_sec && a.st_mtimespec.tv_nsec == b.st_mtimespec.tv_nsec && a.st_ctimespec.tv_sec == b.st_ctimespec.tv_sec && a.st_ctimespec.tv_nsec == b.st_ctimespec.tv_nsec
    }

    private static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    private static func validDigest(_ value: String) -> Bool { value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } }
    private static func invalid(_ message: String) -> ServiceError { .invalidConfiguration(message) }
    private static func failure(_ action: String) -> ServiceError { posixFailure(action, code: errno) }
}
