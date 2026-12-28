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

    nonisolated func load() -> StudioCatalogPresentationCacheRecord? {
        guard let values = try? fileURL.resourceValues(forKeys: [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .fileSizeKey
        ]),
        values.isRegularFile == true,
        values.isSymbolicLink != true,
        let byteCount = values.fileSize,
        byteCount > 0,
        byteCount <= 8 * 1_024 * 1_024,
        let data = try? Data(contentsOf: fileURL, options: .mappedIfSafe),
        let record = try? PropertyListDecoder().decode(
            StudioCatalogPresentationCacheRecord.self,
            from: data
        ),
        record.schemaVersion == 1 || record.schemaVersion == StudioCatalogPresentationCacheRecord.schemaVersion,
        record.savedAt <= Date().addingTimeInterval(60),
        record.savedAt >= Date().addingTimeInterval(-30 * 24 * 60 * 60),
        record.canPresent else {
            return nil
        }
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
        do {
            let directory = fileURL.deletingLastPathComponent()
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            let values = try? fileURL.resourceValues(forKeys: [.isSymbolicLinkKey])
            guard values?.isSymbolicLink != true else { return }
            let data = try PropertyListEncoder().encode(record)
            guard data.count <= 8 * 1_024 * 1_024 else { return }
            try data.write(to: fileURL, options: .atomic)
            try fileManager.setAttributes(
                [.posixPermissions: 0o600],
                ofItemAtPath: fileURL.path
            )
            lastSavedRecord = record
        } catch {
            // First paint remains an optimization. Cache failures must never
            // alter authoritative helper state or interrupt the application.
        }
    }
}
