import Darwin
import Foundation
import PXECore

public enum QualificationEvidenceAuthorityError: Error, LocalizedError, Equatable, Sendable {
    case invalidStore(String)
    case missingRecord(UUID)
    case missingCampaign(UUID)
    case identityConflict(UUID)

    public var errorDescription: String? {
        switch self {
        case .invalidStore(let message): message
        case .missingRecord(let id): "Qualification evidence record \(id.uuidString) does not exist."
        case .missingCampaign(let id): "Qualification campaign \(id.uuidString) does not exist."
        case .identityConflict(let id): "Qualification authority object \(id.uuidString) already exists with different content."
        }
    }
}

/// Helper-owned, durable authority for exact client qualification records.
///
/// The UI may display and request reviewed mutations, but it cannot write this
/// store or make an admission decision outside the helper authority.
/// A missing, corrupt, expired, revoked, or dimension-mismatched store never
/// admits a client path. Historical expired records remain readable for audit
/// while `admit` evaluates them against the current time.
public actor QualificationEvidenceAuthority {
    private struct State: Codable, Sendable {
        static let currentSchema = 2

        var schemaVersion: Int
        var records: [QualificationEvidenceRecord]
        var campaigns: [QualificationCampaignRecord]

        private enum CodingKeys: String, CodingKey {
            case schemaVersion, records, campaigns
        }

        init(
            schemaVersion: Int = Self.currentSchema,
            records: [QualificationEvidenceRecord],
            campaigns: [QualificationCampaignRecord]
        ) {
            self.schemaVersion = schemaVersion
            self.records = records
            self.campaigns = campaigns
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            schemaVersion = try values.decode(Int.self, forKey: .schemaVersion)
            records = try values.decode([QualificationEvidenceRecord].self, forKey: .records)
            campaigns = try values.decodeIfPresent(
                [QualificationCampaignRecord].self,
                forKey: .campaigns
            ) ?? []
        }
    }

    private static let maximumRecords = 256
    private static let maximumCampaigns = 64
    private static let maximumStoreBytes = 8 * 1024 * 1024

    public let databaseURL: URL
    private var records: [UUID: QualificationEvidenceRecord]
    private var campaigns: [UUID: QualificationCampaignRecord]

    public init(databaseURL: URL) throws {
        self.databaseURL = databaseURL.standardizedFileURL
        let loaded = try Self.load(from: self.databaseURL)
        self.records = loaded.records
        self.campaigns = loaded.campaigns
        if loaded.requiresMigration {
            try Self.persist(
                records: loaded.records,
                campaigns: loaded.campaigns,
                to: self.databaseURL
            )
        }
    }

    public func list() -> [QualificationEvidenceRecord] {
        records.values.sorted { lhs, rhs in
            if lhs.capturedAt != rhs.capturedAt { return lhs.capturedAt < rhs.capturedAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    public func listCampaigns() -> [QualificationCampaignRecord] {
        campaigns.values.sorted { lhs, rhs in
            if lhs.acceptedAt != rhs.acceptedAt { return lhs.acceptedAt < rhs.acceptedAt }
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
        guard record.schemaVersion == QualificationEvidenceRecord.currentSchema else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "New qualification acceptance requires a fully bound schema-2 record."
            )
        }
        guard record.dimensions.hasCompatibleClientFirmware else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "The qualification client architecture is unknown or incompatible with the selected firmware."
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
        var updatedRecords = records
        updatedRecords[record.id] = record
        try Self.persist(records: updatedRecords, campaigns: campaigns, to: databaseURL)
        records = updatedRecords
        return record
    }

    @discardableResult
    public func acceptCampaign(
        _ campaign: QualificationCampaignRecord,
        now: Date = Date()
    ) throws -> QualificationCampaignRecord {
        guard campaign.status == .accepted else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "Only an accepted qualification campaign can enter helper authority."
            )
        }
        try campaign.validate(now: now)
        try Self.validateCampaign(campaign, records: records, now: now)
        if let existing = campaigns[campaign.id] {
            guard existing == campaign else {
                throw QualificationEvidenceAuthorityError.identityConflict(campaign.id)
            }
            return existing
        }
        guard campaigns.count < Self.maximumCampaigns else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "The qualification authority has reached its campaign bound."
            )
        }
        let newRoutes = Set(campaign.evidenceRecordIDs.compactMap { records[$0]?.dimensions.routeIdentity })
        let overlaps = campaigns.values.contains { existing in
            guard existing.status == .accepted,
                  existing.expiresAt.map({ $0 > now }) ?? true else { return false }
            let existingRoutes = Set(existing.evidenceRecordIDs.compactMap {
                records[$0]?.dimensions.routeIdentity
            })
            return !newRoutes.isDisjoint(with: existingRoutes)
        }
        guard !overlaps else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "An active qualification campaign already owns one of these exact routes."
            )
        }
        var updatedCampaigns = campaigns
        updatedCampaigns[campaign.id] = campaign
        try Self.persist(records: records, campaigns: updatedCampaigns, to: databaseURL)
        campaigns = updatedCampaigns
        return campaign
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
        var updatedRecords = records
        updatedRecords[id] = revoked
        try Self.persist(records: updatedRecords, campaigns: campaigns, to: databaseURL)
        records = updatedRecords
        return revoked
    }

    @discardableResult
    public func revokeCampaign(
        id: UUID,
        at date: Date = Date(),
        reason: String
    ) throws -> QualificationCampaignRecord {
        guard let existing = campaigns[id] else {
            throw QualificationEvidenceAuthorityError.missingCampaign(id)
        }
        guard existing.status != .revoked else { return existing }
        let revoked = try existing.revoked(at: date, reason: reason)
        var updatedCampaigns = campaigns
        updatedCampaigns[id] = revoked
        try Self.persist(records: records, campaigns: updatedCampaigns, to: databaseURL)
        campaigns = updatedCampaigns
        return revoked
    }

    /// Returns a sealed route admission only when exactly one current campaign
    /// owns the complete required gate set. Ambiguous overlapping authority is
    /// denied rather than resolved by ordering.
    public func publicationAdmission(
        for identity: QualificationRouteIdentity,
        publicationGenerationID: UUID,
        now: Date = Date()
    ) -> QualificationPublicationAdmission? {
        QualificationCampaignAdmissionPolicy.admission(
            for: identity,
            publicationGenerationID: publicationGenerationID,
            records: Array(records.values),
            campaigns: Array(campaigns.values),
            now: now
        )
    }

    private static func persist(
        records: [UUID: QualificationEvidenceRecord],
        campaigns: [UUID: QualificationCampaignRecord],
        to databaseURL: URL
    ) throws {
        let sortedRecords = records.values.sorted { lhs, rhs in
            if lhs.capturedAt != rhs.capturedAt { return lhs.capturedAt < rhs.capturedAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        let sortedCampaigns = campaigns.values.sorted { lhs, rhs in
            if lhs.acceptedAt != rhs.acceptedAt { return lhs.acceptedAt < rhs.acceptedAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        let state = State(records: sortedRecords, campaigns: sortedCampaigns)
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
        var parentInfo = stat()
        guard lstat(parent.path, &parentInfo) == 0,
              (parentInfo.st_mode & S_IFMT) == S_IFDIR,
              parentInfo.st_uid == geteuid() else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "The qualification evidence directory is not a helper-owned directory."
            )
        }
        guard chmod(parent.path, mode_t(0o700)) == 0 else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "The qualification evidence directory could not be restricted to the helper owner."
            )
        }
        guard lstat(parent.path, &parentInfo) == 0,
              (parentInfo.st_mode & S_IFMT) == S_IFDIR,
              parentInfo.st_uid == geteuid(),
              parentInfo.st_mode & mode_t(0o7777) == mode_t(0o700) else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "The qualification evidence directory could not be verified at 0700."
            )
        }
        try writeAtomically(data, to: databaseURL)
    }

    private struct LoadedState {
        var records: [UUID: QualificationEvidenceRecord]
        var campaigns: [UUID: QualificationCampaignRecord]
        var requiresMigration: Bool
    }

    private static func load(from url: URL) throws -> LoadedState {
        let parent = url.deletingLastPathComponent()
        var parentInfo = stat()
        if lstat(parent.path, &parentInfo) != 0 {
            guard errno == ENOENT else {
                throw posixFailure("inspect the qualification evidence directory")
            }
            return LoadedState(records: [:], campaigns: [:], requiresMigration: false)
        }
        guard (parentInfo.st_mode & S_IFMT) == S_IFDIR,
              parentInfo.st_uid == geteuid(),
              parentInfo.st_mode & mode_t(0o7777) == mode_t(0o700) else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "The qualification evidence directory must be helper-owned with 0700 permissions."
            )
        }
        let directory = open(parent.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard directory >= 0 else {
            throw posixFailure("open the qualification evidence directory")
        }
        defer { close(directory) }
        let descriptor = openat(
            directory,
            url.lastPathComponent,
            O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW
        )
        if descriptor < 0 {
            guard errno == ENOENT else {
                throw posixFailure("open the qualification evidence store")
            }
            return LoadedState(records: [:], campaigns: [:], requiresMigration: false)
        }
        defer { close(descriptor) }
        let info = try validateStoreDescriptor(descriptor)
        guard info.st_size >= 0, info.st_size <= off_t(Self.maximumStoreBytes) else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "The qualification evidence store exceeds its byte bound."
            )
        }
        let data = try read(descriptor: descriptor)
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
        guard (state.schemaVersion == 1 || state.schemaVersion == State.currentSchema),
              state.records.count <= Self.maximumRecords,
              state.campaigns.count <= Self.maximumCampaigns,
              state.schemaVersion == State.currentSchema || state.campaigns.isEmpty else {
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
        var campaignResult: [UUID: QualificationCampaignRecord] = [:]
        for campaign in state.campaigns {
            try campaign.validate(now: campaign.acceptedAt)
            try validateCampaign(
                campaign,
                records: result,
                now: campaign.acceptedAt,
                requireCurrentEvidence: false
            )
            guard campaignResult.updateValue(campaign, forKey: campaign.id) == nil else {
                throw QualificationEvidenceAuthorityError.invalidStore(
                    "The qualification evidence store contains duplicate campaign identifiers."
                )
            }
        }
        return LoadedState(
            records: result,
            campaigns: campaignResult,
            requiresMigration: state.schemaVersion == 1
        )
    }

    private static func writeAtomically(_ data: Data, to databaseURL: URL) throws {
        let parent = databaseURL.deletingLastPathComponent()
        let directory = open(parent.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard directory >= 0 else {
            throw posixFailure("open the qualification evidence directory for persistence")
        }
        defer { close(directory) }

        var directoryInfo = stat()
        guard fstat(directory, &directoryInfo) == 0,
              (directoryInfo.st_mode & S_IFMT) == S_IFDIR,
              directoryInfo.st_uid == geteuid(),
              directoryInfo.st_mode & mode_t(0o7777) == mode_t(0o700) else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "The qualification evidence directory must remain helper-owned with 0700 permissions."
            )
        }

        let filename = databaseURL.lastPathComponent
        guard !filename.isEmpty,
              filename != ".",
              filename != "..",
              !filename.contains("/"),
              filename.utf8.count <= 255 else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "The qualification evidence filename is invalid."
            )
        }

        let existing = openat(
            directory,
            filename,
            O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW
        )
        if existing >= 0 {
            defer { close(existing) }
            _ = try validateStoreDescriptor(existing)
        } else if errno != ENOENT {
            throw posixFailure("inspect the existing qualification evidence store")
        }

        let temporaryName = ".\(filename).\(UUID().uuidString).tmp"
        var temporary = openat(
            directory,
            temporaryName,
            O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW,
            mode_t(0o600)
        )
        guard temporary >= 0 else {
            throw posixFailure("create the temporary qualification evidence store")
        }
        var temporaryExists = true
        defer {
            if temporary >= 0 { close(temporary) }
            if temporaryExists { unlinkat(directory, temporaryName, 0) }
        }
        guard fchmod(temporary, mode_t(0o600)) == 0 else {
            throw posixFailure("restrict the temporary qualification evidence store")
        }
        try write(data, descriptor: temporary)
        try synchronize(descriptor: temporary)
        guard close(temporary) == 0 else {
            let code = errno
            temporary = -1
            throw posixFailure("close the temporary qualification evidence store", code: code)
        }
        temporary = -1
        guard renameat(directory, temporaryName, directory, filename) == 0 else {
            throw posixFailure("atomically replace the qualification evidence store")
        }
        temporaryExists = false
        guard fsync(directory) == 0 else {
            throw posixFailure("synchronize the qualification evidence directory")
        }

        let persisted = openat(
            directory,
            filename,
            O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW
        )
        guard persisted >= 0 else {
            throw posixFailure("verify the persisted qualification evidence store")
        }
        defer { close(persisted) }
        _ = try validateStoreDescriptor(persisted)
    }

    private static func validateStoreDescriptor(_ descriptor: Int32) throws -> stat {
        var info = stat()
        guard fstat(descriptor, &info) == 0 else {
            throw posixFailure("inspect the qualification evidence store")
        }
        guard (info.st_mode & S_IFMT) == S_IFREG,
              info.st_uid == geteuid(),
              info.st_mode & mode_t(0o7777) == mode_t(0o600),
              info.st_nlink == 1 else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "The qualification evidence store must be one helper-owned regular file with 0600 permissions."
            )
        }
        return info
    }

    private static func read(descriptor: Int32) throws -> Data {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1_024)
        while true {
            let count = Darwin.read(descriptor, &buffer, buffer.count)
            if count == 0 { return data }
            if count < 0 {
                if errno == EINTR { continue }
                throw posixFailure("read the qualification evidence store")
            }
            guard data.count + count <= maximumStoreBytes else {
                throw QualificationEvidenceAuthorityError.invalidStore(
                    "The qualification evidence store exceeds its byte bound."
                )
            }
            data.append(contentsOf: buffer.prefix(count))
        }
    }

    private static func write(_ data: Data, descriptor: Int32) throws {
        try data.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            var written = 0
            while written < bytes.count {
                let count = Darwin.write(
                    descriptor,
                    base.advanced(by: written),
                    bytes.count - written
                )
                if count < 0 {
                    if errno == EINTR { continue }
                    throw posixFailure("write the qualification evidence store")
                }
                written += count
            }
        }
    }

    private static func synchronize(descriptor: Int32) throws {
        #if os(macOS)
        if fcntl(descriptor, F_FULLFSYNC) == 0 { return }
        let fullSyncError = errno
        guard fullSyncError == EINVAL || fullSyncError == ENOTSUP || fullSyncError == ENOTTY else {
            throw posixFailure("fully synchronize the qualification evidence store", code: fullSyncError)
        }
        #endif
        guard fsync(descriptor) == 0 else {
            throw posixFailure("synchronize the qualification evidence store")
        }
    }

    private static func posixFailure(
        _ operation: String,
        code: Int32 = errno
    ) -> QualificationEvidenceAuthorityError {
        .invalidStore("Could not \(operation): \(String(cString: strerror(code))).")
    }

    private static func validateCampaign(
        _ campaign: QualificationCampaignRecord,
        records: [UUID: QualificationEvidenceRecord],
        now: Date,
        requireCurrentEvidence: Bool = true
    ) throws {
        let selected = try campaign.evidenceRecordIDs.map { id -> QualificationEvidenceRecord in
            guard let record = records[id] else {
                throw QualificationEvidenceAuthorityError.missingRecord(id)
            }
            guard record.schemaVersion == QualificationEvidenceRecord.currentSchema,
                  record.dimensions.campaignID == campaign.id,
                  !requireCurrentEvidence || (
                    record.status == .passed
                        && record.dimensions.hasCompatibleClientFirmware
                        && (record.expiresAt.map({ $0 > now }) ?? true)
                  ) else {
                throw QualificationEvidenceAuthorityError.invalidStore(
                    "A qualification campaign references legacy, mismatched, incompatible, expired, or non-passed evidence."
                )
            }
            try record.validate(now: now)
            return record
        }
        guard selected.allSatisfy({
            $0.authorityID == campaign.authorityID && $0.capturedAt <= campaign.acceptedAt
        }) else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "A qualification campaign must retain one authority identity and cannot predate its evidence."
            )
        }
        let grouped = Dictionary(grouping: selected, by: { $0.dimensions.routeIdentity })
        guard !grouped.isEmpty else {
            throw QualificationEvidenceAuthorityError.invalidStore(
                "A qualification campaign has no exact route groups."
            )
        }
        for (identity, routeRecords) in grouped {
            guard let required = QualificationCampaignAdmissionPolicy.requiredGates(for: identity),
                  !required.isEmpty else {
                throw QualificationEvidenceAuthorityError.invalidStore(
                    "A qualification campaign names a family with no declared publication gate set."
                )
            }
            let counts = Dictionary(grouping: routeRecords, by: \.gate).mapValues(\.count)
            guard Set(counts.keys) == required,
                  required.allSatisfy({ counts[$0] == 1 }) else {
                throw QualificationEvidenceAuthorityError.invalidStore(
                    "A qualification campaign route must contain exactly one record for each and only each required gate."
                )
            }
        }
    }

}
