import Darwin
import Foundation
import PXECore

public enum QualificationEvidenceAuthorityError: Error, LocalizedError, Equatable, Sendable {
    case invalidStore(String)
    case missingRecord(UUID)
    case identityConflict(UUID)

    public var errorDescription: String? {
        switch self {
        case .invalidStore(let message): message
        case .missingRecord(let id): "Qualification evidence record \(id.uuidString) does not exist."
        case .identityConflict(let id): "Qualification evidence record \(id.uuidString) already exists with different content."
        }
    }
}

/// Helper-owned, durable authority for exact client qualification records.
///
/// The UI may display this authority, but it cannot create or revoke records.
/// A missing, corrupt, expired, revoked, or dimension-mismatched store never
/// admits a client path. Historical expired records remain readable for audit
/// while `admit` evaluates them against the current time.
public actor QualificationEvidenceAuthority {
    private struct State: Codable, Sendable {
        static let currentSchema = 1

        var schemaVersion: Int
        var records: [QualificationEvidenceRecord]
    }

    private static let maximumRecords = 256
    private static let maximumStoreBytes = 8 * 1024 * 1024

    public let databaseURL: URL
    private var records: [UUID: QualificationEvidenceRecord]

    public init(databaseURL: URL) throws {
        self.databaseURL = databaseURL.standardizedFileURL
        self.records = try Self.load(from: self.databaseURL)
    }

    public func list() -> [QualificationEvidenceRecord] {
        records.values.sorted { lhs, rhs in
            if lhs.capturedAt != rhs.capturedAt { return lhs.capturedAt < rhs.capturedAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    public func admittedRecord(
        for gate: QualificationGate,
        dimensions: QualificationEvidenceDimensions,
        now: Date = Date()
    ) -> QualificationEvidenceRecord? {
        records.values.first {
            $0.gate == gate && $0.admits(dimensions, now: now)
        }
    }

    @discardableResult
    public func accept(_ record: QualificationEvidenceRecord, now: Date = Date()) throws -> QualificationEvidenceRecord {
        guard record.status == .passed else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "Only a passed qualification record can be accepted by the helper authority."
            )
        }
        try record.validate(now: now)
        if let existing = records[record.id] {
            guard existing == record else {
                throw QualificationEvidenceAuthorityError.identityConflict(record.id)
            }
            return existing
        }
        guard records.count < Self.maximumRecords else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "The qualification evidence authority has reached its record bound."
            )
        }
        records[record.id] = record
        try persist()
        return record
    }

    @discardableResult
    public func revoke(
        id: UUID,
        at date: Date = Date(),
        reason: String
    ) throws -> QualificationEvidenceRecord {
        guard let existing = records[id] else {
            throw QualificationEvidenceAuthorityError.missingRecord(id)
        }
        guard existing.status != .revoked else { return existing }
        let revoked = try existing.revoked(at: date, reason: reason)
        records[id] = revoked
        try persist()
        return revoked
    }

    private func persist() throws {
        let state = State(
            schemaVersion: State.currentSchema,
            records: list()
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .millisecondsSince1970
        let data = try encoder.encode(state)
        guard data.count <= Self.maximumStoreBytes else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "The qualification evidence authority exceeds its byte bound."
            )
        }
        let parent = databaseURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        guard chmod(parent.path, mode_t(0o700)) == 0 else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "The qualification evidence directory could not be restricted to the helper owner."
            )
        }
        var parentInfo = stat()
        guard lstat(parent.path, &parentInfo) == 0,
              (parentInfo.st_mode & S_IFMT) == S_IFDIR,
              parentInfo.st_uid == geteuid(),
              parentInfo.st_mode & mode_t(0o077) == 0 else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "The qualification evidence directory is not a private helper-owned directory."
            )
        }
        try data.write(to: databaseURL, options: .atomic)
        guard chmod(databaseURL.path, mode_t(0o600)) == 0 else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "The qualification evidence authority could not restrict its store permissions."
            )
        }
    }

    private static func load(from url: URL) throws -> [UUID: QualificationEvidenceRecord] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        var info = stat()
        guard lstat(url.path, &info) == 0,
              (info.st_mode & S_IFMT) == S_IFREG else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "The qualification evidence store must be a regular file."
            )
        }
        guard info.st_size >= 0, info.st_size <= off_t(Self.maximumStoreBytes) else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "The qualification evidence store exceeds its byte bound."
            )
        }
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        let state: State
        do {
            state = try decoder.decode(State.self, from: data)
        } catch {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "The qualification evidence store is corrupt or unreadable."
            )
        }
        guard state.schemaVersion == State.currentSchema,
              state.records.count <= Self.maximumRecords else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "The qualification evidence store schema or record bound is unsupported."
            )
        }
        var result: [UUID: QualificationEvidenceRecord] = [:]
        for record in state.records {
            try record.validate(now: record.capturedAt)
            guard result.updateValue(record, forKey: record.id) == nil else {
                throw QualificationEvidenceAuthorityError.invalidStore(
                    "The qualification evidence store contains duplicate record identifiers."
                )
            }
        }
        return result
    }
}
