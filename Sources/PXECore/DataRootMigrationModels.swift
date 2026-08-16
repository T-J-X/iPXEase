import Foundation

/// Result of the one-shot data-root migration (in-app architecture, Phase B).
/// `sourceSHA256` binds the migration to the exact legacy catalog bytes so a
/// later archive/requalification can prove which data entered the user root.
public struct DataRootMigrationResult: Codable, Hashable, Sendable {
    public var copiedFiles: [String]
    public var sourceSHA256: String
    public var migratedAt: Date

    public init(copiedFiles: [String], sourceSHA256: String, migratedAt: Date) {
        self.copiedFiles = copiedFiles
        self.sourceSHA256 = sourceSHA256
        self.migratedAt = migratedAt
    }
}
