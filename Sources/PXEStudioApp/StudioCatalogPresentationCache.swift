#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif
import Foundation
import PXECore

struct StudioCatalogPresentationCacheRecord: Codable, Equatable, Sendable {
    static let schemaVersion = 2

    var schemaVersion = Self.schemaVersion
    var savedAt: Date
    private var imageRows: [ImageRow]
    private var profileRows: [ProfileRow]

    var images: [StudioBootImage] { imageRows.map(\.presentation) }
    var profiles: [StudioBootProfile] { profileRows.map(\.presentation) }

    var canPresent: Bool {
        (!imageRows.isEmpty || !profileRows.isEmpty)
            && Set(imageRows.map(\.id)).count == imageRows.count
            && Set(profileRows.map(\.id)).count == profileRows.count
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, savedAt
        case imageRows = "images"
        case profileRows = "profiles"
    }

    init(savedAt: Date, images: [StudioBootImage], profiles: [StudioBootProfile]) {
        self.savedAt = savedAt
        imageRows = images.map(ImageRow.init)
        profileRows = profiles.map(ProfileRow.init)
    }

    func hasSameCatalog(as other: Self) -> Bool {
        schemaVersion == other.schemaVersion && imageRows == other.imageRows && profileRows == other.profileRows
    }

    // Both schema versions decode through the same display fields. Keep
    // command lines, source paths, arbitrary metadata and notes out of the
    // first frame. A display name can still be derived from a filename.
    private struct ImageRow: Codable, Equatable, Sendable {
        let id: UUID
        let name: String
        let release: String
        let family: StudioImageFamily
        let recipeID: String?
        let architecture: String
        let sizeBytes: Int64
        let readiness: StudioImageReadiness
        let secureBoot: Bool
        let firmwareModes: [String]
        let supportedFirmware: [PXECore.FirmwareMode]
        let checksum: String
        let importedAt: Date
        let edition: String?
        let isReferencedOnly: Bool

        init(_ image: StudioBootImage) {
            id = image.id
            name = image.name
            release = image.release
            family = image.family
            recipeID = image.recipeID
            architecture = image.architecture
            sizeBytes = image.sizeBytes
            readiness = image.readiness
            secureBoot = image.secureBoot
            firmwareModes = image.firmwareModes
            supportedFirmware = image.supportedFirmware
            checksum = image.checksum
            importedAt = image.importedAt
            edition = image.edition
            isReferencedOnly = image.isReferencedOnly
        }

        var presentation: StudioBootImage {
            StudioBootImage(
                id: id, name: name, release: release, family: family, recipeID: recipeID,
                architecture: architecture, sizeBytes: sizeBytes, readiness: readiness,
                secureBoot: secureBoot, firmwareModes: firmwareModes, supportedFirmware: supportedFirmware,
                checksum: checksum, importedAt: importedAt, edition: edition, isReferencedOnly: isReferencedOnly
            )
        }
    }

    // This allowlist is also the decoder for v1. Never restore an answer file,
    // script, boot arguments or customization into a first-frame profile.
    private struct ProfileRow: Codable, Equatable, Sendable {
        let id: UUID
        let name: String
        let subtitle: String
        let imageID: UUID?
        let isEnabled: Bool
        let isDefault: Bool
        let timeoutSeconds: Int
        let firmware: String
        let sortOrder: Int
        let allowedFirmware: [PXECore.FirmwareMode]
        let installMode: PXECore.BootInstallMode
        let windowsSMBMode: PXECore.WindowsSMBProfileMode
        let revision: UInt64
        let createdAt: Date
        let updatedAt: Date

        init(_ profile: StudioBootProfile) {
            id = profile.id
            name = profile.name
            subtitle = profile.subtitle
            imageID = profile.imageID
            isEnabled = profile.isEnabled
            isDefault = profile.isDefault
            timeoutSeconds = profile.timeoutSeconds
            firmware = profile.firmware
            sortOrder = profile.sortOrder
            allowedFirmware = profile.allowedFirmware
            installMode = profile.installMode
            windowsSMBMode = profile.windowsSMBMode
            revision = profile.revision
            createdAt = profile.createdAt
            updatedAt = profile.updatedAt
        }

        var presentation: StudioBootProfile {
            StudioBootProfile(
                id: id, name: name, subtitle: subtitle, imageID: imageID,
                isEnabled: isEnabled, isDefault: isDefault, timeoutSeconds: timeoutSeconds,
                firmware: firmware, sortOrder: sortOrder, allowedFirmware: allowedFirmware,
                installMode: installMode, windowsSMBMode: windowsSMBMode,
                revision: revision, createdAt: createdAt, updatedAt: updatedAt
            )
        }
    }
}

/// Presentation rows for the first app frame. They cannot authorize
/// publication, indicate live service health or supply installer settings.
/// A fresh snapshot replaces the rows before the operator can edit them.
actor StudioCatalogPresentationCache {
    nonisolated let fileURL: URL
    // Renew an unchanged, actively observed catalog well before load's
    // thirty-day expiration without rewriting it on every status heartbeat.
    nonisolated static let renewalInterval: TimeInterval = 24 * 60 * 60
    private let fileManager: FileManager
    private static let maximumBytes = 8 * 1_024 * 1_024
    private var lastSavedRecord: StudioCatalogPresentationCacheRecord?

    init(
        fileURL: URL = StudioCatalogPresentationCache.defaultFileURL,
        fileManager: FileManager = .default
    ) {
        self.fileURL = fileURL
        self.fileManager = fileManager
    }

    nonisolated static var defaultFileURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PXEase", isDirectory: true)
            // Keep the v1 location so a normal successful save replaces legacy bytes.
            .appendingPathComponent("catalog-presentation-v1.plist", isDirectory: false)
    }

    // Pin the app's own cache folder. Its system-managed ancestors may
    // include links such as /var on macOS.
    private nonisolated func openDirectory(createIfMissing: Bool) -> Int32? {
        let name = fileURL.lastPathComponent
        guard fileURL.isFileURL, !fileURL.path.utf8.contains(0),
              !name.isEmpty, name != ".", name != "..", !name.contains("/") else { return nil }
        let folder = fileURL.deletingLastPathComponent()
        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        var directory = open(folder.path, flags)
        if directory < 0, errno == ENOENT, createIfMissing {
            do {
                try fileManager.createDirectory(
                    at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
                )
            } catch { return nil }
            directory = open(folder.path, flags)
        }
        guard directory >= 0 else { return nil }
        var info = stat()
        guard fstat(directory, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o022 == 0 else {
            _ = close(directory)
            return nil
        }
        return directory
    }

    private static func isCacheFile(_ item: stat) -> Bool {
        item.st_mode & S_IFMT == S_IFREG && item.st_uid == geteuid()
            && item.st_nlink == 1 && item.st_mode & 0o022 == 0
    }

    private nonisolated func acceptsEntry(in directory: Int32, allowMissing: Bool) -> Bool {
        var item = stat()
        guard fstatat(directory, fileURL.lastPathComponent, &item, AT_SYMLINK_NOFOLLOW) == 0 else {
            return allowMissing && errno == ENOENT
        }
        return Self.isCacheFile(item)
    }

    private nonisolated func readData(in directory: Int32) -> Data? {
        // An atomic replacement can retire the entry during lookup or
        // after open. Retry once under the same pinned directory.
        for _ in 0..<2 {
            guard acceptsEntry(in: directory, allowMissing: false) else { continue }
            let file = openat(directory, fileURL.lastPathComponent, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard file >= 0 else { return nil }
            defer { _ = close(file) }
            var item = stat()
            guard fstat(file, &item) == 0 else { return nil }
            if item.st_nlink == 0 { continue }
            guard Self.isCacheFile(item), item.st_size > 0, item.st_size <= Self.maximumBytes else { return nil }
            let handle = FileHandle(fileDescriptor: file, closeOnDealloc: false)
            let expected = Int(item.st_size)
            guard var data = try? handle.read(upToCount: expected + 1) else { return nil }
            while data.count < expected {
                guard let chunk = try? handle.read(upToCount: expected - data.count + 1),
                      !chunk.isEmpty else { return nil }
                data.append(chunk)
            }
            return data.count == expected ? data : nil
        }
        return nil
    }

    nonisolated func load() -> StudioCatalogPresentationCacheRecord? {
        guard let directory = openDirectory(createIfMissing: false) else { return nil }
        defer { _ = close(directory) }
        guard let data = readData(in: directory),
              let record = try? PropertyListDecoder().decode(StudioCatalogPresentationCacheRecord.self, from: data),
              record.schemaVersion == 1 || record.schemaVersion == StudioCatalogPresentationCacheRecord.schemaVersion,
              record.savedAt <= Date().addingTimeInterval(60),
              record.savedAt >= Date().addingTimeInterval(-30 * 24 * 60 * 60),
              record.canPresent else { return nil }
        return record
    }

    func save(images: [StudioBootImage], profiles: [StudioBootProfile], at date: Date) {
        let record = StudioCatalogPresentationCacheRecord(
            savedAt: date,
            images: images,
            profiles: profiles
        )
        guard record != lastSavedRecord else { return }
        if let lastSavedRecord, record.hasSameCatalog(as: lastSavedRecord) {
            let elapsed = date.timeIntervalSince(lastSavedRecord.savedAt)
            if elapsed >= 0, elapsed < Self.renewalInterval { return }
        }
        guard let directory = openDirectory(createIfMissing: true) else { return }
        defer { _ = close(directory) }
        do {
            let data = try PropertyListEncoder().encode(record)
            guard data.count <= Self.maximumBytes else { return }

            // Set permissions on the new descriptor before writing private
            // data. The destination name might refer to a different file.
            let temporary = ".catalog-" + UUID().uuidString
            let flags = O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC
            let file = openat(directory, temporary, flags, mode_t(0o600))
            guard file >= 0 else { return }
            let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
            var published = false
            defer { if !published { _ = unlinkat(directory, temporary, 0) } }
            guard fchmod(file, mode_t(0o600)) == 0 else { return }
            try handle.write(contentsOf: data)
            try handle.close()
            guard acceptsEntry(in: directory, allowMissing: true),
                  renameat(directory, temporary, directory, fileURL.lastPathComponent) == 0 else { return }
            published = true
            lastSavedRecord = record
        } catch {
            // First paint remains an optimization. Cache failures must never
            // alter authoritative helper state or interrupt the application.
        }
    }
}
