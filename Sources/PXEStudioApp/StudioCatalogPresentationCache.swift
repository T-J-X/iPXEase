import Foundation

struct StudioCatalogPresentationCacheRecord: Codable, Equatable, Sendable {
    static let schemaVersion = 1

    var schemaVersion = Self.schemaVersion
    var savedAt: Date
    var images: [StudioBootImage]
    var profiles: [StudioBootProfile]
}

/// A presentation-only cache for the first app frame. It never contains
/// service state, credentials, publication authority, or qualification
/// receipts. The helper's first authoritative snapshot always replaces it.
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
        record.schemaVersion == StudioCatalogPresentationCacheRecord.schemaVersion,
        record.savedAt <= Date().addingTimeInterval(60),
        record.savedAt >= Date().addingTimeInterval(-30 * 24 * 60 * 60),
        !record.images.isEmpty || !record.profiles.isEmpty else {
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
        if let lastSavedRecord,
           record.schemaVersion == lastSavedRecord.schemaVersion,
           images == lastSavedRecord.images,
           profiles == lastSavedRecord.profiles {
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
