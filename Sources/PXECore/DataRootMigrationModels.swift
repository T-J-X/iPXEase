import Foundation

/// The authoritative outcome of a one-shot legacy data-root migration request.
///
/// Absence is a successful, explicit observation: it allows the app to
/// initialize a fresh user-owned root. Every unsafe, active, corrupt, or
/// partially rolled-back source remains an error and must never be projected
/// as `.legacyRootAbsent`.
public enum DataRootMigrationDisposition: String, Codable, Hashable, Sendable {
    case migrated
    case legacyRootAbsent
}

public enum DataRootMigrationResultError: Error, Equatable, LocalizedError {
    case invalidTimestamp
    case invalidMigratedFiles
    case invalidMigratedDigest
    case invalidAbsentEvidence

    public var errorDescription: String? {
        switch self {
        case .invalidTimestamp:
            "The data-root migration result has an invalid timestamp."
        case .invalidMigratedFiles:
            "A completed data-root migration must identify its fixed managed database outputs."
        case .invalidMigratedDigest:
            "A completed data-root migration must contain a lowercase SHA-256 digest."
        case .invalidAbsentEvidence:
            "A legacy-root-absent result must not claim copied files or source bytes."
        }
    }
}

/// Result of the one-shot data-root migration (in-app architecture, Phase B).
/// `sourceSHA256` binds the migration to the exact legacy catalog bytes so a
/// later archive/requalification can prove which data entered the user root.
public struct DataRootMigrationResult: Codable, Hashable, Sendable {
    public var disposition: DataRootMigrationDisposition
    public var copiedFiles: [String]
    public var sourceSHA256: String
    public var migratedAt: Date

    public init(
        disposition: DataRootMigrationDisposition = .migrated,
        copiedFiles: [String],
        sourceSHA256: String,
        migratedAt: Date
    ) {
        self.disposition = disposition
        self.copiedFiles = copiedFiles
        self.sourceSHA256 = sourceSHA256
        self.migratedAt = migratedAt
    }

    public static func legacyRootAbsent(observedAt: Date = Date()) -> Self {
        Self(
            disposition: .legacyRootAbsent,
            copiedFiles: [],
            sourceSHA256: "",
            migratedAt: observedAt
        )
    }

    public func validate() throws {
        guard migratedAt.timeIntervalSinceReferenceDate.isFinite else {
            throw DataRootMigrationResultError.invalidTimestamp
        }
        switch disposition {
        case .migrated:
            let allowedFiles: Set<String> = [
                "Library/catalog.sqlite3",
                "Library/catalog.sqlite3-wal",
                "Library/catalog.sqlite3-shm",
                "State/management.sqlite3",
                "State/management.sqlite3-wal",
                "State/management.sqlite3-shm",
                "State/service-events.sqlite3",
                "State/service-events.sqlite3-wal",
                "State/service-events.sqlite3-shm",
            ]
            guard !copiedFiles.isEmpty,
                  copiedFiles.count == Set(copiedFiles).count,
                  copiedFiles.allSatisfy(allowedFiles.contains) else {
                throw DataRootMigrationResultError.invalidMigratedFiles
            }
            let digestBytes = Array(sourceSHA256.utf8)
            guard digestBytes.count == 64,
                  digestBytes.allSatisfy({
                      ($0 >= Character("0").asciiValue! && $0 <= Character("9").asciiValue!)
                          || ($0 >= Character("a").asciiValue! && $0 <= Character("f").asciiValue!)
                  }) else {
                throw DataRootMigrationResultError.invalidMigratedDigest
            }
        case .legacyRootAbsent:
            guard copiedFiles.isEmpty, sourceSHA256.isEmpty else {
                throw DataRootMigrationResultError.invalidAbsentEvidence
            }
        }
    }

    private enum CodingKeys: String, CodingKey {
        case disposition
        case copiedFiles
        case sourceSHA256
        case migratedAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        copiedFiles = try container.decode([String].self, forKey: .copiedFiles)
        sourceSHA256 = try container.decode(String.self, forKey: .sourceSHA256)
        migratedAt = try container.decode(Date.self, forKey: .migratedAt)
        if let decoded = try container.decodeIfPresent(
            DataRootMigrationDisposition.self,
            forKey: .disposition
        ) {
            disposition = decoded
            try validate()
        } else {
            // Schema-1 results had no discriminant. A non-empty fixed output
            // list is unambiguously a completed migration; an empty legacy
            // result is ambiguous and must not silently authorize fresh state.
            guard !copiedFiles.isEmpty else {
                throw DataRootMigrationResultError.invalidAbsentEvidence
            }
            disposition = .migrated
            let allowedFiles: Set<String> = [
                "Library/catalog.sqlite3",
                "Library/catalog.sqlite3-wal",
                "Library/catalog.sqlite3-shm",
                "State/management.sqlite3",
                "State/management.sqlite3-wal",
                "State/management.sqlite3-shm",
                "State/service-events.sqlite3",
                "State/service-events.sqlite3-wal",
                "State/service-events.sqlite3-shm",
            ]
            guard copiedFiles.count == Set(copiedFiles).count,
                  copiedFiles.allSatisfy(allowedFiles.contains),
                  migratedAt.timeIntervalSinceReferenceDate.isFinite else {
                throw DataRootMigrationResultError.invalidMigratedFiles
            }
        }
    }

    public func encode(to encoder: any Encoder) throws {
        try validate()
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(disposition, forKey: .disposition)
        try container.encode(copiedFiles, forKey: .copiedFiles)
        try container.encode(sourceSHA256, forKey: .sourceSHA256)
        try container.encode(migratedAt, forKey: .migratedAt)
    }
}
