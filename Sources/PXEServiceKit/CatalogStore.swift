import Darwin
import CryptoKit
import Foundation
import PXECore
import SQLite3

private final class CatalogSchemaLockRegistry: @unchecked Sendable {
    private let registryLock = NSLock()
    private var locksByPath: [String: NSLock] = [:]

    func lock(for catalogURL: URL) -> NSLock {
        let path = catalogURL.standardizedFileURL.path
        registryLock.lock()
        defer { registryLock.unlock() }
        if let existing = locksByPath[path] {
            return existing
        }
        let created = NSLock()
        locksByPath[path] = created
        return created
    }
}

struct CanonicalImageContentIdentity: Equatable, Sendable {
    let id: UUID
    let byteCount: Int64
    let sha256: String
}

struct ImageLocationAttachmentPreflight: Equatable, Sendable {
    let revision: UInt64
    let canonicalImage: CanonicalImageContentIdentity
    let locationCount: Int
    let bookmarkAlreadyAttached: Bool
}

struct ImageLocationPrimaryCandidate: Equatable, Sendable {
    let revision: UInt64
    let canonicalImage: CanonicalImageContentIdentity
    let location: PXECore.ImageLocationDisclosure
}

/// Internal authority retained by the helper while a referenced ISO is copied.
/// Bookmark bytes never cross the XPC boundary; the managed-library workflow
/// receives this value only after the catalog has rebound the public request to
/// the exact current source observation and referenced location.
struct ReferencedImagePreparationPreflight: Equatable, Sendable {
    let catalogRevision: UInt64
    let canonicalImage: ManagedBootImage
    let referencedLocation: PXECore.ImageLocation
    let source: PXECore.LibrarySource
    let observation: PXECore.DiscoveredLibraryImage
}

struct ReferencedImagePreparationCatalogMutation: Equatable, Sendable {
    let request: PXECore.ReferencedImagePreparationRequest
    let expectedBookmarkSHA256: String
    let preparedImage: ManagedBootImage
    let managedLocationID: UUID
    let managedCopyCreatedAt: Date
}

struct ReferencedImagePreparationCatalogCommit: Equatable, Sendable {
    let catalog: ImageCatalog
    let managedLocation: PXECore.ImageLocation
    let profileID: UUID?
}

private struct ReferencedImagePreparationEvidence: Equatable, Sendable {
    let source: PXECore.LibrarySource
    let observation: PXECore.DiscoveredLibraryImage
    let location: PXECore.ImageLocation
}

enum LibrarySourceObservationReconciliationPreflight: Equatable, Sendable {
    case verify(
        source: PXECore.LibrarySource,
        observation: PXECore.DiscoveredLibraryImage,
        observationFingerprintSHA256: String
    )
    case replay(LibrarySourceObservationReconciliationReplay)
}

struct LibrarySourceObservationReconciliationReplay: Equatable, Sendable {
    let result: PXECore.LibrarySourceObservationReconciliationResult
    let commitDecidedAt: Date
}

private struct LibrarySourceObservationReconciliationReceipt: Equatable, Sendable {
    let commandID: UUID
    let sourceID: UUID
    let observationID: UUID
    let expectedSourceRevision: UInt64
    let bookmarkSHA256: String
    let intent: PXECore.LibrarySourceObservationReconciliationIntent
    let admissionEvidence: PXECore.LibrarySourceObservationAdmissionEvidence?
    let result: PXECore.LibrarySourceObservationReconciliationResult
    let commitDecidedAt: Date
}

private struct LibrarySourceObservationReconciliationReceiptPayload: Codable, Equatable, Sendable {
    static let currentFormatVersion = 1

    let formatVersion: Int
    let result: PXECore.LibrarySourceObservationReconciliationResult
    let commitDecidedAt: Date

    init(
        result: PXECore.LibrarySourceObservationReconciliationResult,
        commitDecidedAt: Date
    ) {
        formatVersion = Self.currentFormatVersion
        self.result = result
        self.commitDecidedAt = commitDecidedAt
    }
}

enum LibrarySourceObservationReconciliationError: Error, LocalizedError, Equatable, Sendable {
    case duplicateCommand

    var errorDescription: String? {
        "The command identifier is already bound to a different source-observation request."
    }
}

enum ImageRemovalCatalogMutation: Equatable, Sendable {
    case none
    case aggregateManagedCopy(imageID: UUID, locationIDs: Set<UUID>)
    case selectiveManagedCopy(imageID: UUID, locationID: UUID)
}

/// Durable metadata storage for the managed image library.
///
/// ISO bytes and extracted assets remain ordinary files in the managed library.
/// SQLite stores normalized, authoritative catalog metadata. Schema 1 and 2
/// databases used a Codable document blob; schema 3 migrated that document once
/// and removed the blob table. Schema 4 adds durable boot-profile policy and
/// ordering. Schema 5 adds revision-bound source reconciliation state without
/// reintroducing a second source of truth. Schema 6 adds immutable trusted
/// recipe-pack versions with one transactional active/previous pair and the
/// exact signed pack identity used to validate each canonical image. Schema 7
/// adds verified download providers plus durable resumable job history. Schema 8
/// persists exact qualified Windows-media metadata in normalized catalog rows.
/// Schema 9 adds a manual-by-default unattended-install profile foundation that
/// stores only signed configuration-bundle identity and digests, never payloads.
/// Schema 10 records explicit local-user trust without mislabelling that bounded
/// acceptance path as a publisher signature. Schema 11 records verified source
/// observation identity separately from canonical images and referenced
/// locations so discovery alone never promotes unverified media, plus bounded
/// immutable command receipts for exact replay after a daemon restart. Schema
/// 12 admits an explicitly selected verified observation as a referenced-only,
/// Action Required canonical image while binding that intent and its prior
/// evidence into the same durable command namespace. Schema 13 adds a stable,
/// user-controlled order for watched ISO source folders. Schema 14 persists the
/// bounded, advisory partition-layout inspection for canonical media. Schema 15
/// persists bounded observed BIOS/UEFI loader facts separately from validated
/// firmware support. Schema 16 persists owner-gated, bounded Windows
/// driver-source inventory summaries without retaining source authority or
/// enabling extraction/injection. Schema 23 binds retained client sessions to
/// the helper-issued local service instance and immutable publication that
/// admitted them, without retroactively grouping legacy sessions. Schema 24
/// persists revision-bound watched-folder family inspection separately from
/// canonical deterministic and bounded advisory presentation metadata.
public actor CatalogStore {
    public let catalogURL: URL

    static let databaseSchemaVersion: Int32 = 28
    private static let maximumCatalogBytes = 64 * 1_024 * 1_024
    private static let maximumCatalogImages = 10_000
    private static let maximumChildRecordsPerImage = 4_096
    private static let maximumNormalizedRecords = 250_000
    private static let maximumSourceObservationReceipts = 10_000
    private static let nilUUID = UUID(
        uuidString: "00000000-0000-0000-0000-000000000000"
    )!
    private static let schemaMigrationLocks = CatalogSchemaLockRegistry()
    private static let legacyFilename = "catalog.json"
    private static let legacyBackupFilename = "catalog.json.migrated-backup"
    private static let librarySourceProjection = """
        id, name, enabled, bookmark, bookmark_sha256, folder_display_hint, recursive,
        include_patterns, exclude_patterns, created_at, updated_at, last_scan_attempted_at,
        last_scan_succeeded_at, availability, error_code, error_message,
        volume_identifier_hint, bookmark_is_stale, revision, sort_order
        , access_policy, access_released
        """
    private static let discoveredImageProjection = """
        observation.id, observation.source_id, observation.relative_path,
        observation.filename, observation.byte_count, observation.modification_date,
        observation.file_resource_identifier, observation.volume_identifier,
        observation.discovered_at, observation.availability,
        observation.last_seen_at, observation.missing_since,
        observation.discovery_inspection_state, observation.discovery_family,
        observation.discovery_source_revision,
        observation.discovery_observation_fingerprint_sha256,
        identity.observation_fingerprint_sha256, identity.state,
        identity.content_sha256, identity.verified_byte_count, identity.verified_at,
        identity.matched_canonical_image_id, identity.image_location_id
        """
    private static let discoveredImageIdentityJoin = """
        FROM discovered_library_image AS observation
        LEFT JOIN source_observation_identity AS identity
          ON identity.observation_id = observation.id
        """

    private struct LibrarySourceOrderRecord {
        let id: UUID
        let sortOrder: Int64?
        let revision: UInt64
    }

    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let failMigrationToVersion: Int32?
    private let failCatalogReadAfterRows: Int?
    private let failSourceObservationReceiptInsertion: Bool
    let metadataRecordLimit: Int64

    public init(catalogURL: URL) {
        self.catalogURL = catalogURL
        self.failMigrationToVersion = nil
        self.failCatalogReadAfterRows = nil
        self.failSourceObservationReceiptInsertion = false
        self.metadataRecordLimit = 10_000
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    init(catalogURL: URL, failMigrationToVersion: Int32) {
        self.catalogURL = catalogURL
        self.failMigrationToVersion = failMigrationToVersion
        self.failCatalogReadAfterRows = nil
        self.failSourceObservationReceiptInsertion = false
        self.metadataRecordLimit = 10_000
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    init(catalogURL: URL, failCatalogReadAfterRows: Int) {
        self.catalogURL = catalogURL
        self.failMigrationToVersion = nil
        self.failCatalogReadAfterRows = failCatalogReadAfterRows
        self.failSourceObservationReceiptInsertion = false
        self.metadataRecordLimit = 10_000
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    init(catalogURL: URL, metadataRecordLimit: Int64) {
        self.catalogURL = catalogURL
        self.failMigrationToVersion = nil
        self.failCatalogReadAfterRows = nil
        self.failSourceObservationReceiptInsertion = false
        self.metadataRecordLimit = max(1, metadataRecordLimit)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    init(catalogURL: URL, failSourceObservationReceiptInsertion: Bool) {
        self.catalogURL = catalogURL
        self.failMigrationToVersion = nil
        self.failCatalogReadAfterRows = nil
        self.failSourceObservationReceiptInsertion = failSourceObservationReceiptInsertion
        self.metadataRecordLimit = 10_000
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    /// Validates a private migration snapshot through the catalog's complete
    /// supported migration chain. The caller supplies the version observed
    /// before validation so an unversioned or concurrently replaced database
    /// cannot be admitted as legacy catalog state.
    func validateDataRootMigrationAuthority(
        expectedUserVersion: Int32
    ) throws {
        guard expectedUserVersion > 0,
              expectedUserVersion <= Self.databaseSchemaVersion else {
            throw ServiceError.catalogCorrupt(
                "Unsupported SQLite catalog migration schema version \(expectedUserVersion)."
            )
        }
        try withDatabase(allowCreate: false) { database in
            guard try scalarInt32(
                "PRAGMA user_version",
                on: database,
                operation: .read
            ) == expectedUserVersion else {
                throw ServiceError.catalogCorrupt(
                    "The private catalog migration snapshot changed schema version."
                )
            }
            try configureAndMigrate(database, operation: .read)
        }
    }

    public func load() throws -> ImageCatalog {
        let fileManager = FileManager.default
        let legacyURL = legacyCatalogURL
        let databaseExists = fileManager.fileExists(atPath: catalogURL.path)
        let legacyExists = legacyURL.map { fileManager.fileExists(atPath: $0.path) } ?? false

        // Preserve the old read-only behavior for a brand-new library: merely
        // requesting a snapshot does not create metadata files.
        guard databaseExists || legacyExists else { return ImageCatalog() }

        // Decode before creating a database so a corrupt legacy file is never
        // hidden behind a newly-created empty SQLite catalog.
        let predecodedLegacy: ImageCatalog?
        if !databaseExists, let legacyURL, legacyExists {
            predecodedLegacy = try decodeLegacyCatalog(at: legacyURL)
        } else {
            predecodedLegacy = nil
        }

        var migratedLegacy = false
        let catalog = try withDatabase(allowCreate: legacyExists) { database in
            try configureAndMigrate(database, operation: .read)
            if let predecodedLegacy {
                try writeNormalizedCatalog(
                    predecodedLegacy,
                    revisionPolicy: .legacyImportIntoEmptyCatalog,
                    to: database
                )
                migratedLegacy = true
                return predecodedLegacy
            }
            let current = try readNormalizedCatalog(from: database)
            if current != ImageCatalog() || !legacyExists {
                return current
            }

            let legacy: ImageCatalog?
            if let predecodedLegacy {
                legacy = predecodedLegacy
            } else if let legacyURL, legacyExists {
                // This also recovers an interrupted migration that created the
                // SQLite schema but did not commit the legacy record.
                legacy = try decodeLegacyCatalog(at: legacyURL)
            } else {
                legacy = nil
            }

            guard let legacy else { return ImageCatalog() }
            try writeNormalizedCatalog(
                legacy,
                revisionPolicy: .legacyImportIntoEmptyCatalog,
                to: database
            )
            migratedLegacy = true
            return legacy
        }

        if migratedLegacy, let legacyURL {
            archiveMigratedLegacyCatalog(at: legacyURL)
        }
        return catalog
    }

    public func save(_ catalog: ImageCatalog) throws {
        try persistNormalizedCatalog(catalog, revisionPolicy: .initialOrNext)
    }

    func saveAfterImageRemoval(
        _ catalog: ImageCatalog,
        mutation: ImageRemovalCatalogMutation
    ) throws {
        switch mutation {
        case .selectiveManagedCopy(let imageID, let locationID):
            try persistSelectiveManagedCopyRemoval(
                catalog,
                imageID: imageID,
                locationID: locationID
            )
        case .none, .aggregateManagedCopy:
            try persistNormalizedCatalog(
                catalog,
                imageRemovalMutation: mutation,
                revisionPolicy: .exactNext
            )
        }
    }

    private func persistNormalizedCatalog(
        _ catalog: ImageCatalog,
        imageRemovalMutation: ImageRemovalCatalogMutation = .none,
        revisionPolicy: CatalogRevisionWritePolicy
    ) throws {
        guard catalog.schemaVersion == ImageCatalog.currentSchemaVersion else {
            throw ServiceError.catalogCorrupt(
                "Unsupported catalog document schema version \(catalog.schemaVersion)."
            )
        }
        // A direct writer must not strand or silently replace a legacy catalog.
        // ManagedLibrary normally loads before mutating, but CatalogStore's
        // public API preserves the same migration guarantee on its own.
        try prepareForRelationalMutation()
        try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
            try writeNormalizedCatalog(
                catalog,
                imageRemovalMutation: imageRemovalMutation,
                revisionPolicy: revisionPolicy,
                to: database
            )
        }
    }

    private func persistSelectiveManagedCopyRemoval(
        _ catalog: ImageCatalog,
        imageID: UUID,
        locationID: UUID
    ) throws {
        guard catalog.schemaVersion == ImageCatalog.currentSchemaVersion else {
            throw ServiceError.catalogCorrupt(
                "Unsupported catalog document schema version \(catalog.schemaVersion)."
            )
        }
        try validateCatalogForPersistence(catalog)
        guard catalog.images.contains(where: { $0.id == imageID }), catalog.revision > 0 else {
            throw ServiceError.invalidConfiguration(
                "Selective managed-copy deletion lost its canonical catalog identity."
            )
        }

        try prepareForRelationalMutation()
        try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }

            let currentRevision = try catalogRevision(in: database)
            guard currentRevision < UInt64(Int64.max), catalog.revision == currentRevision + 1 else {
                throw ServiceError.invalidConfiguration(
                    "The image catalog changed before this selective deletion was committed. Refresh and try again."
                )
            }

            let updateSQL = """
                UPDATE image_location
                SET availability = 'missing', verified_at = NULL
                WHERE id = ? AND canonical_image_id = ?
                    AND ownership = 'managed' AND is_primary = 0 AND availability = 'available'
                """
            var update: OpaquePointer?
            guard sqlite3_prepare_v2(database, updateSQL, -1, &update, nil) == SQLITE_OK,
                  let update else {
                throw currentSQLiteError(
                    database,
                    context: "prepare selective managed-copy removal",
                    operation: .write
                )
            }
            guard bind(locationID.uuidString, at: 1, to: update) == SQLITE_OK,
                  bind(imageID.uuidString, at: 2, to: update) == SQLITE_OK,
                  sqlite3_step(update) == SQLITE_DONE else {
                sqlite3_finalize(update)
                throw currentSQLiteError(
                    database,
                    context: "record selective managed-copy removal",
                    operation: .write
                )
            }
            sqlite3_finalize(update)
            guard sqlite3_changes(database) == 1 else {
                throw ServiceError.invalidConfiguration(
                    "The selected managed image location changed before deletion was committed."
                )
            }

            let primarySQL = """
                SELECT count(*)
                FROM image_location
                WHERE canonical_image_id = ? AND id <> ? AND is_primary = 1
                    AND ownership = 'managed' AND availability = 'available'
                """
            var primary: OpaquePointer?
            guard sqlite3_prepare_v2(database, primarySQL, -1, &primary, nil) == SQLITE_OK,
                  let primary else {
                throw currentSQLiteError(
                    database,
                    context: "prepare retained managed primary verification",
                    operation: .read
                )
            }
            guard bind(imageID.uuidString, at: 1, to: primary) == SQLITE_OK,
                  bind(locationID.uuidString, at: 2, to: primary) == SQLITE_OK,
                  sqlite3_step(primary) == SQLITE_ROW else {
                sqlite3_finalize(primary)
                throw currentSQLiteError(
                    database,
                    context: "verify retained managed primary",
                    operation: .read
                )
            }
            let retainedPrimaryCount = sqlite3_column_int(primary, 0)
            guard sqlite3_step(primary) == SQLITE_DONE else {
                sqlite3_finalize(primary)
                throw currentSQLiteError(
                    database,
                    context: "finish retained managed primary verification",
                    operation: .read
                )
            }
            sqlite3_finalize(primary)
            guard retainedPrimaryCount == 1 else {
                throw ServiceError.invalidConfiguration(
                    "Selective managed-copy deletion did not preserve an available managed primary."
                )
            }

            guard try bumpCatalogRevision(in: database) == catalog.revision else {
                throw ServiceError.catalogCorrupt(
                    "Selective managed-copy deletion advanced the catalog to an unexpected revision."
                )
            }
            try execute("COMMIT", on: database, operation: .write)
            committed = true
        }
    }

    // MARK: - Referenced-image preparation

    /// Resolves the exact helper-held bookmark authority for an admitted,
    /// referenced-only ISO. This is intentionally internal: bookmark bytes
    /// must never enter an XPC response or UI model.
    func referencedImagePreparationPreflight(
        _ request: PXECore.ReferencedImagePreparationRequest
    ) throws -> ReferencedImagePreparationPreflight {
        try request.validate()
        guard FileManager.default.fileExists(atPath: catalogURL.path) else {
            throw ServiceError.invalidConfiguration("The referenced canonical image does not exist.")
        }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            var committed = false
            try execute("BEGIN", on: database, operation: .read)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .read) } }
            let preflight = try requireReferencedImagePreparationPreflight(
                request,
                in: database
            )
            try execute("COMMIT", on: database, operation: .read)
            committed = true
            return preflight
        }
    }

    /// Atomically promotes a referenced-only canonical image after its exact
    /// bytes have been copied, inspected, and validated in managed storage.
    /// The referenced location remains intact as a secondary location; generic
    /// catalog saves continue to reject this ownership transition.
    func commitReferencedImagePreparation(
        _ mutation: ReferencedImagePreparationCatalogMutation,
        deadline: Date = .distantFuture,
        precommitValidation: @Sendable () throws -> Void = {},
        commitDecisionClock: @Sendable () -> Date = Date.init
    ) throws -> ReferencedImagePreparationCatalogCommit {
        try validateReferencedImagePreparationMutation(mutation)
        guard deadline.timeIntervalSinceReferenceDate.isFinite else {
            throw ServiceError.invalidConfiguration(
                "The referenced-image preparation deadline is invalid."
            )
        }
        guard FileManager.default.fileExists(atPath: catalogURL.path) else {
            throw ServiceError.invalidConfiguration("The referenced canonical image does not exist.")
        }

        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            guard Date() <= deadline else { throw DaemonXPCContractError.deadlineExceeded }

            let authority = try requireReferencedImagePreparationPreflight(
                mutation.request,
                in: database
            )
            guard authority.referencedLocation.bookmarkSHA256 == mutation.expectedBookmarkSHA256,
                  authority.canonicalImage.id == mutation.preparedImage.id,
                  authority.canonicalImage.originalFilename == mutation.preparedImage.originalFilename,
                  authority.canonicalImage.importedAt == mutation.preparedImage.importedAt else {
                throw ServiceError.invalidConfiguration(
                    "The referenced ISO authority or canonical identity changed while its managed copy was prepared."
                )
            }

            let sortOrder = try canonicalImageSortOrder(
                mutation.request.imageID,
                in: database
            )
            let demoteSQL = """
                UPDATE image_location SET is_primary = 0
                WHERE canonical_image_id = ? AND is_primary = 1
                  AND ownership = 'referenced'
                """
            var demote: OpaquePointer?
            guard sqlite3_prepare_v2(database, demoteSQL, -1, &demote, nil) == SQLITE_OK,
                  let demote else {
                throw currentSQLiteError(
                    database,
                    context: "prepare referenced primary demotion",
                    operation: .write
                )
            }
            guard bind(mutation.request.imageID.uuidString, at: 1, to: demote) == SQLITE_OK,
                  sqlite3_step(demote) == SQLITE_DONE else {
                sqlite3_finalize(demote)
                throw currentSQLiteError(
                    database,
                    context: "demote the referenced primary",
                    operation: .write
                )
            }
            sqlite3_finalize(demote)
            guard sqlite3_changes(database) == 1 else {
                throw ServiceError.invalidConfiguration(
                    "The referenced-only image no longer has one exact referenced primary."
                )
            }

            guard let storedFilename = mutation.preparedImage.storedFilename else {
                throw ServiceError.invalidConfiguration(
                    "The prepared image is missing its managed ISO filename."
                )
            }
            try insertManagedLocation(
                id: mutation.managedLocationID,
                canonicalImageID: mutation.request.imageID,
                storedFilename: storedFilename,
                isPrimary: true,
                createdAt: mutation.managedCopyCreatedAt,
                into: database
            )
            try upsertCanonicalImage(
                mutation.preparedImage,
                sortOrder: sortOrder,
                into: database
            )
            try replaceImageChildren(for: mutation.preparedImage, in: database)
            if mutation.request.createInitialProfile {
                try ensureInitialProfile(for: mutation.preparedImage, in: database)
            }

            let profileID = try soleBootProfileID(
                for: mutation.request.imageID,
                in: database
            )
            if mutation.preparedImage.state == .ready,
               mutation.request.createInitialProfile,
               profileID == nil {
                throw ServiceError.catalogCorrupt(
                    "The prepared Ready image did not receive its requested initial boot profile."
                )
            }
            if !mutation.request.createInitialProfile, profileID != nil {
                throw ServiceError.catalogCorrupt(
                    "Referenced-image preparation created an unrequested boot profile."
                )
            }
            try requireNormalizedCatalogRecordBound(in: database)

            let catalogRevision = try bumpCatalogRevision(in: database)
            guard catalogRevision == mutation.request.expectedCatalogRevision + 1 else {
                throw ServiceError.catalogCorrupt(
                    "Referenced-image preparation advanced the catalog to an unexpected revision."
                )
            }
            let catalog = try readNormalizedCatalog(from: database)
            let persistedImage = catalog.images.first(where: {
                $0.id == mutation.request.imageID
            })
            guard catalog.revision == catalogRevision,
                  persistedImage == mutation.preparedImage else {
                var mismatches: [String] = []
                if catalog.revision != catalogRevision { mismatches.append("revision") }
                if let persistedImage {
                    if persistedImage.originalFilename != mutation.preparedImage.originalFilename {
                        mismatches.append("original filename")
                    }
                    if persistedImage.storedFilename != mutation.preparedImage.storedFilename {
                        mismatches.append("stored filename")
                    }
                    if persistedImage.importedAt != mutation.preparedImage.importedAt {
                        mismatches.append("import time")
                    }
                    if persistedImage.classification != mutation.preparedImage.classification {
                        mismatches.append("classification")
                    }
                    if persistedImage.state != mutation.preparedImage.state {
                        mismatches.append("state")
                    }
                    if persistedImage.statusMessage != mutation.preparedImage.statusMessage {
                        mismatches.append("status message")
                    }
                    if persistedImage.sourceIntegrityState != mutation.preparedImage.sourceIntegrityState
                        || persistedImage.sourceIntegrity != mutation.preparedImage.sourceIntegrity {
                        mismatches.append("source integrity")
                    }
                    if persistedImage.extractedAssetIntegrityState
                        != mutation.preparedImage.extractedAssetIntegrityState
                        || persistedImage.extractedAssetIntegrity
                            != mutation.preparedImage.extractedAssetIntegrity {
                        mismatches.append("asset integrity")
                    }
                } else {
                    mismatches.append("canonical image")
                }
                throw ServiceError.catalogCorrupt(
                    "The prepared canonical image could not be read back exactly before commit"
                        + (mismatches.isEmpty ? "." : ": \(mismatches.joined(separator: ", ")).")
                )
            }
            let managedLocation = try readImageLocation(
                id: mutation.managedLocationID,
                imageID: mutation.request.imageID,
                from: database
            )
            guard managedLocation.ownership == .managed,
                  managedLocation.storedFilename == storedFilename,
                  managedLocation.availability == .available,
                  managedLocation.isPrimary else {
                throw ServiceError.catalogCorrupt(
                    "The prepared managed image location could not be read back exactly before commit."
                )
            }

            try Task.checkCancellation()
            try precommitValidation()
            try Task.checkCancellation()
            let retainedEvidence = try requireReferencedImagePreparationEvidence(
                mutation.request,
                in: database
            )
            var expectedRetainedLocation = authority.referencedLocation
            expectedRetainedLocation.isPrimary = false
            guard retainedEvidence.source == authority.source,
                  retainedEvidence.observation == authority.observation,
                  retainedEvidence.location == expectedRetainedLocation,
                  retainedEvidence.location.bookmarkSHA256 == mutation.expectedBookmarkSHA256 else {
                throw ServiceError.invalidConfiguration(
                    "The referenced ISO evidence changed before managed preparation could commit."
                )
            }
            try Task.checkCancellation()
            let commitDecidedAt = commitDecisionClock()
            guard commitDecidedAt.timeIntervalSinceReferenceDate.isFinite else {
                throw ServiceError.invalidConfiguration(
                    "The referenced-image preparation commit decision time is invalid."
                )
            }
            guard commitDecidedAt <= deadline else {
                throw DaemonXPCContractError.deadlineExceeded
            }
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return ReferencedImagePreparationCatalogCommit(
                catalog: catalog,
                managedLocation: managedLocation,
                profileID: profileID
            )
        }
    }

    /// Exact durable evidence used by operation-journal recovery. A later
    /// catalog revision is acceptable, but the managed primary identity, path,
    /// digest, byte count, and retained referenced location must still match.
    func referencedImagePreparationCommitIsVisible(
        imageID: UUID,
        referencedLocationID: UUID,
        managedLocationID: UUID,
        storedFilename: String,
        sha256: String,
        byteCount: Int64,
        minimumCatalogRevision: UInt64
    ) throws -> Bool {
        guard imageID != Self.nilUUID,
              referencedLocationID != Self.nilUUID,
              managedLocationID != Self.nilUUID,
              referencedLocationID != managedLocationID,
              isSafeISOFilename(storedFilename),
              Self.isLowercaseSHA256(sha256),
              byteCount > 0,
              (1...UInt64(Int64.max)).contains(minimumCatalogRevision) else {
            throw ServiceError.invalidConfiguration(
                "Referenced-image preparation commit evidence is invalid."
            )
        }
        guard FileManager.default.fileExists(atPath: catalogURL.path) else {
            throw ServiceError.catalogCorrupt(
                "The image catalog disappeared while preparation commit evidence was being read."
            )
        }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            var committed = false
            try execute("BEGIN", on: database, operation: .read)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .read) } }
            let revision = try catalogRevision(in: database)
            guard revision >= minimumCatalogRevision else {
                try execute("COMMIT", on: database, operation: .read)
                committed = true
                return false
            }

            let managedCount = try referencedPreparationManagedEvidenceCount(
                imageID: imageID,
                managedLocationID: managedLocationID,
                storedFilename: storedFilename,
                sha256: sha256,
                byteCount: byteCount,
                in: database
            )
            let referencedCount = try referencedPreparationRetainedLocationCount(
                imageID: imageID,
                referencedLocationID: referencedLocationID,
                in: database
            )
            try execute("COMMIT", on: database, operation: .read)
            committed = true
            return managedCount == 1 && referencedCount == 1
        }
    }

    private func requireReferencedImagePreparationPreflight(
        _ request: PXECore.ReferencedImagePreparationRequest,
        in database: OpaquePointer
    ) throws -> ReferencedImagePreparationPreflight {
        let revision = try catalogRevision(in: database)
        guard revision == request.expectedCatalogRevision else {
            throw ServiceError.invalidConfiguration(
                "The image catalog changed before referenced-image preparation began. Refresh and try again."
            )
        }
        let evidence = try requireReferencedImagePreparationEvidence(request, in: database)
        let catalog = try readNormalizedCatalog(from: database)
        guard catalog.revision == revision,
              let canonicalImage = catalog.images.first(where: { $0.id == request.imageID }),
              canonicalImage.sha256 == request.expectedSHA256,
              canonicalImage.byteCount == request.expectedByteCount else {
            throw ServiceError.invalidConfiguration(
                "The referenced canonical image no longer matches the selected content identity."
            )
        }
        let listing = try readImageLocationListing(for: request.imageID, from: database)
        guard listing.revision == revision,
              listing.locations.count < PXECore.ImageLocationDisclosureListing.maximumLocations,
              listing.locations.allSatisfy({ $0.ownership == .referenced }),
              listing.locations.first(where: { $0.id == request.referencedLocationID })
                == evidence.location else {
            throw ServiceError.invalidConfiguration(
                "The canonical image is no longer referenced-only or has no room for a managed copy."
            )
        }
        try requireUnpreparedReferencedImageShape(canonicalImage, in: database)
        guard try soleBootProfileID(for: request.imageID, in: database) == nil else {
            throw ServiceError.invalidConfiguration(
                "A referenced-only image with an existing boot profile cannot be prepared implicitly."
            )
        }
        return ReferencedImagePreparationPreflight(
            catalogRevision: revision,
            canonicalImage: canonicalImage,
            referencedLocation: evidence.location,
            source: evidence.source,
            observation: evidence.observation
        )
    }

    private func requireReferencedImagePreparationEvidence(
        _ request: PXECore.ReferencedImagePreparationRequest,
        in database: OpaquePointer
    ) throws -> ReferencedImagePreparationEvidence {
        let source = try librarySourceForReconciliation(request.sourceID, in: database)
        guard source.revision == request.expectedSourceRevision else {
            throw ServiceError.invalidConfiguration(
                "The ISO folder changed before referenced-image preparation could commit. Refresh and try again."
            )
        }
        let observation = try discoveredImageForReconciliation(
            request.observationID,
            sourceID: request.sourceID,
            in: database
        )
        try requireReconcileable(source: source, observation: observation)
        guard observation.observationFingerprintSHA256 == request.observationFingerprintSHA256,
              observation.byteCount == request.expectedByteCount,
              let identity = observation.identity,
              identity.state == .attached,
              identity.observationFingerprintSHA256 == request.observationFingerprintSHA256,
              identity.contentSHA256 == request.expectedSHA256,
              identity.verifiedByteCount == request.expectedByteCount,
              identity.canonicalImageID == request.imageID,
              identity.imageLocationID == request.referencedLocationID else {
            throw ServiceError.invalidConfiguration(
                "The source observation no longer has the exact attached identity selected for preparation. Verify it again."
            )
        }
        let location = try readImageLocation(
            id: request.referencedLocationID,
            imageID: request.imageID,
            from: database
        )
        do { try location.validateForPersistence() }
        catch {
            throw ServiceError.catalogCorrupt(
                "The selected referenced image location has invalid bookmark authority."
            )
        }
        guard location.ownership == .referenced,
              location.storedFilename == nil,
              location.bookmarkData != nil,
              location.bookmarkSHA256 != nil,
              location.availability == .available else {
            throw ServiceError.invalidConfiguration(
                "The selected referenced ISO is not currently available with valid bookmark authority."
            )
        }
        return ReferencedImagePreparationEvidence(
            source: source,
            observation: observation,
            location: location
        )
    }

    private func requireUnpreparedReferencedImageShape(
        _ image: ManagedBootImage,
        in database: OpaquePointer
    ) throws {
        let classification = image.classification
        guard image.storedFilename == nil,
              image.state == .actionRequired,
              classification.family == .unknown,
              classification.version == nil,
              classification.architecture == .unknown,
              classification.supportedFirmware.isEmpty,
              classification.observedFirmware?.isEmpty != false,
              classification.requiredRelativePaths.isEmpty,
              classification.recipeID == nil,
              classification.kernelArguments == nil,
              classification.recipePackID == nil,
              classification.recipePackVersion == nil,
              classification.recipePackManifestSHA256 == nil,
              classification.windowsMedia == nil,
              image.sourceIntegrityState == nil,
              image.sourceIntegrity == nil,
              image.extractedAssetIntegrityState == nil,
              image.extractedAssetIntegrity == nil else {
            throw ServiceError.invalidConfiguration(
                "Only the exact unprepared, referenced-only Action Required image shape can enter managed preparation."
            )
        }
        let sql = """
            SELECT
                (SELECT count(*) FROM image_firmware WHERE canonical_image_id = ?) +
                (SELECT count(*) FROM image_observed_firmware WHERE canonical_image_id = ?) +
                (SELECT count(*) FROM image_required_path WHERE canonical_image_id = ?) +
                (SELECT count(*) FROM image_kernel_argument WHERE canonical_image_id = ?) +
                (SELECT count(*) FROM image_asset_integrity WHERE canonical_image_id = ?)
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(
                database,
                context: "prepare unprepared referenced-image child count",
                operation: .read
            )
        }
        defer { sqlite3_finalize(statement) }
        for index in 1...5 {
            guard bind(image.id.uuidString, at: Int32(index), to: statement) == SQLITE_OK else {
                throw currentSQLiteError(
                    database,
                    context: "bind unprepared referenced-image child count",
                    operation: .read
                )
            }
        }
        guard sqlite3_step(statement) == SQLITE_ROW else {
            throw currentSQLiteError(
                database,
                context: "read unprepared referenced-image child count",
                operation: .read
            )
        }
        let childCount = sqlite3_column_int64(statement, 0)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(
                database,
                context: "finish unprepared referenced-image child count",
                operation: .read
            )
        }
        guard childCount == 0 else {
            throw ServiceError.catalogCorrupt(
                "An unprepared referenced image contains boot or integrity child records."
            )
        }
    }

    private func validateReferencedImagePreparationMutation(
        _ mutation: ReferencedImagePreparationCatalogMutation
    ) throws {
        try mutation.request.validate()
        guard Self.isLowercaseSHA256(mutation.expectedBookmarkSHA256),
              mutation.managedLocationID != Self.nilUUID,
              mutation.managedLocationID != mutation.request.referencedLocationID,
              mutation.managedCopyCreatedAt.timeIntervalSinceReferenceDate.isFinite,
              mutation.preparedImage.id == mutation.request.imageID,
              mutation.preparedImage.sha256 == mutation.request.expectedSHA256,
              mutation.preparedImage.byteCount == mutation.request.expectedByteCount,
              mutation.preparedImage.state != .importing,
              mutation.preparedImage.state != .failed,
              let storedFilename = mutation.preparedImage.storedFilename,
              isSafeISOFilename(storedFilename),
              mutation.preparedImage.sourceIntegrityState == .verified,
              let sourceIntegrity = mutation.preparedImage.sourceIntegrity,
              sourceIntegrity.byteCount == mutation.request.expectedByteCount,
              sourceIntegrity.sha256 == mutation.request.expectedSHA256,
              sourceIntegrity.verifiedAt.timeIntervalSinceReferenceDate.isFinite else {
            throw ServiceError.invalidConfiguration(
                "The prepared managed image is not exactly bound to the requested verified content."
            )
        }
        if let preferredDisplayName = mutation.request.preferredDisplayName {
            guard mutation.preparedImage.classification.displayName == preferredDisplayName else {
                throw ServiceError.invalidConfiguration(
                    "The prepared image did not retain the requested display name."
                )
            }
        }
        if mutation.preparedImage.state == .ready {
            guard mutation.preparedImage.extractedAssetIntegrityState == .verified,
                  mutation.preparedImage.extractedAssetIntegrity != nil else {
                throw ServiceError.invalidConfiguration(
                    "A prepared Ready image requires verified extracted-asset integrity."
                )
            }
        }
        try validateCatalogForPersistence(ImageCatalog(
            revision: mutation.request.expectedCatalogRevision + 1,
            images: [mutation.preparedImage]
        ))
    }

    private func canonicalImageSortOrder(
        _ imageID: UUID,
        in database: OpaquePointer
    ) throws -> Int {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "SELECT sort_order FROM canonical_image WHERE id = ?",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement else {
            throw currentSQLiteError(
                database,
                context: "prepare canonical image order",
                operation: .read
            )
        }
        defer { sqlite3_finalize(statement) }
        guard bind(imageID.uuidString, at: 1, to: statement) == SQLITE_OK else {
            throw currentSQLiteError(
                database,
                context: "bind canonical image order",
                operation: .read
            )
        }
        switch sqlite3_step(statement) {
        case SQLITE_ROW:
            let value = sqlite3_column_int64(statement, 0)
            guard value >= 0,
                  value < Int64(Self.maximumCatalogImages),
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw ServiceError.catalogCorrupt("A canonical image has an invalid sort order.")
            }
            return Int(value)
        case SQLITE_DONE:
            throw ServiceError.invalidConfiguration("The referenced canonical image does not exist.")
        default:
            throw currentSQLiteError(
                database,
                context: "read canonical image order",
                operation: .read
            )
        }
    }

    private func soleBootProfileID(
        for imageID: UUID,
        in database: OpaquePointer
    ) throws -> UUID? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "SELECT id FROM boot_profile WHERE canonical_image_id = ? ORDER BY id LIMIT 2",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement else {
            throw currentSQLiteError(
                database,
                context: "prepare canonical image profile identity",
                operation: .read
            )
        }
        defer { sqlite3_finalize(statement) }
        guard bind(imageID.uuidString, at: 1, to: statement) == SQLITE_OK else {
            throw currentSQLiteError(
                database,
                context: "bind canonical image profile identity",
                operation: .read
            )
        }
        switch sqlite3_step(statement) {
        case SQLITE_DONE:
            return nil
        case SQLITE_ROW:
            guard let idText = text(at: 0, from: statement),
                  let id = UUID(uuidString: idText),
                  id != Self.nilUUID,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw ServiceError.catalogCorrupt(
                    "A canonical image has an invalid or ambiguous boot-profile identity."
                )
            }
            return id
        default:
            throw currentSQLiteError(
                database,
                context: "read canonical image profile identity",
                operation: .read
            )
        }
    }

    private func referencedPreparationManagedEvidenceCount(
        imageID: UUID,
        managedLocationID: UUID,
        storedFilename: String,
        sha256: String,
        byteCount: Int64,
        in database: OpaquePointer
    ) throws -> Int32 {
        let sql = """
            SELECT count(*)
            FROM canonical_image AS image
            JOIN image_location AS location
              ON location.canonical_image_id = image.id
            WHERE image.id = ?
              AND image.content_sha256 = ?
              AND image.byte_count = ?
              AND location.id = ?
              AND location.ownership = 'managed'
              AND location.stored_filename = ?
              AND location.availability = 'available'
              AND location.is_primary = 1
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(
                database,
                context: "prepare referenced-image managed commit evidence",
                operation: .read
            )
        }
        defer { sqlite3_finalize(statement) }
        guard bind(imageID.uuidString, at: 1, to: statement) == SQLITE_OK,
              bind(sha256, at: 2, to: statement) == SQLITE_OK,
              sqlite3_bind_int64(statement, 3, byteCount) == SQLITE_OK,
              bind(managedLocationID.uuidString, at: 4, to: statement) == SQLITE_OK,
              bind(storedFilename, at: 5, to: statement) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW else {
            throw currentSQLiteError(
                database,
                context: "read referenced-image managed commit evidence",
                operation: .read
            )
        }
        let count = sqlite3_column_int(statement, 0)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(
                database,
                context: "finish referenced-image managed commit evidence",
                operation: .read
            )
        }
        return count
    }

    private func requireNormalizedCatalogRecordBound(in database: OpaquePointer) throws {
        let count = try scalarInt64(
            """
            SELECT
                (SELECT count(*) FROM canonical_image) +
                (SELECT count(*) FROM image_location) +
                (SELECT count(*) FROM image_firmware) +
                (SELECT count(*) FROM image_required_path) +
                (SELECT count(*) FROM image_kernel_argument) +
                (SELECT count(*) FROM image_asset_integrity) +
                (SELECT count(*) FROM image_observation) +
                (SELECT count(*) FROM source_observation_identity) +
                (SELECT count(*) FROM source_observation_reconciliation_receipt)
            """,
            on: database,
            operation: .read
        )
        guard count >= 0, count <= Int64(Self.maximumNormalizedRecords) else {
            throw ServiceError.invalidConfiguration(
                "Referenced-image preparation would exceed the normalized catalog record limit."
            )
        }
    }

    private func referencedPreparationRetainedLocationCount(
        imageID: UUID,
        referencedLocationID: UUID,
        in database: OpaquePointer
    ) throws -> Int32 {
        let sql = """
            SELECT count(*) FROM image_location
            WHERE id = ? AND canonical_image_id = ?
              AND ownership = 'referenced'
              AND stored_filename IS NULL
              AND bookmark IS NOT NULL
              AND bookmark_sha256 IS NOT NULL
              AND is_primary = 0
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(
                database,
                context: "prepare retained referenced-image commit evidence",
                operation: .read
            )
        }
        defer { sqlite3_finalize(statement) }
        guard bind(referencedLocationID.uuidString, at: 1, to: statement) == SQLITE_OK,
              bind(imageID.uuidString, at: 2, to: statement) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW else {
            throw currentSQLiteError(
                database,
                context: "read retained referenced-image commit evidence",
                operation: .read
            )
        }
        let count = sqlite3_column_int(statement, 0)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(
                database,
                context: "finish retained referenced-image commit evidence",
                operation: .read
            )
        }
        return count
    }

    private func isSafeISOFilename(_ filename: String) -> Bool {
        !filename.isEmpty
            && filename.utf8.count <= 255
            && !filename.contains("\0")
            && !filename.contains("\r")
            && !filename.contains("\n")
            && URL(fileURLWithPath: filename).lastPathComponent == filename
            && filename != "."
            && filename != ".."
            && filename.lowercased().hasSuffix(".iso")
    }

    // MARK: - Image locations

    public func listImageLocations(for imageID: UUID) throws -> PXECore.ImageLocationListing {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else {
            throw ServiceError.invalidConfiguration("The canonical image does not exist.")
        }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            var committed = false
            try execute("BEGIN", on: database, operation: .read)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .read) } }
            let listing = try readImageLocationListing(for: imageID, from: database)
            try execute("COMMIT", on: database, operation: .read)
            committed = true
            return listing
        }
    }

    func listImageLocationDisclosures(
        for imageID: UUID
    ) throws -> PXECore.ImageLocationDisclosureListing {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else {
            throw ServiceError.invalidConfiguration("The canonical image does not exist.")
        }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            var committed = false
            try execute("BEGIN", on: database, operation: .read)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .read) } }
            let listing = try readImageLocationDisclosureListing(for: imageID, from: database)
            try execute("COMMIT", on: database, operation: .read)
            committed = true
            return listing
        }
    }

    func managedRemovalCommitIsVisible(
        imageID: UUID,
        expectedCatalogRevision: UInt64?,
        locationIDs: Set<UUID>,
        requireAvailableManagedPrimary: Bool
    ) throws -> Bool {
        guard !locationIDs.isEmpty,
              locationIDs.count <= PXECore.ImageLocationDisclosureListing.maximumLocations else {
            throw ServiceError.invalidConfiguration(
                "Managed-removal commit evidence has an invalid exact-location scope."
            )
        }
        guard FileManager.default.fileExists(atPath: catalogURL.path) else {
            throw ServiceError.catalogCorrupt(
                "The image catalog disappeared while managed-removal commit evidence was being read."
            )
        }

        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            var committed = false
            try execute("BEGIN", on: database, operation: .read)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .read) } }

            let revision = try catalogRevision(in: database)
            if let expectedCatalogRevision, revision < expectedCatalogRevision {
                try execute("COMMIT", on: database, operation: .read)
                committed = true
                return false
            }

            let locationSQL = """
                SELECT ownership, availability, is_primary
                FROM image_location
                WHERE id = ? AND canonical_image_id = ?
                """
            var location: OpaquePointer?
            guard sqlite3_prepare_v2(database, locationSQL, -1, &location, nil) == SQLITE_OK,
                  let location else {
                throw currentSQLiteError(
                    database,
                    context: "prepare managed-removal commit evidence",
                    operation: .read
                )
            }
            defer { sqlite3_finalize(location) }

            var visible = true
            for locationID in locationIDs.sorted(by: { $0.uuidString < $1.uuidString }) {
                sqlite3_reset(location)
                sqlite3_clear_bindings(location)
                guard bind(locationID.uuidString, at: 1, to: location) == SQLITE_OK,
                      bind(imageID.uuidString, at: 2, to: location) == SQLITE_OK else {
                    throw currentSQLiteError(
                        database,
                        context: "bind managed-removal commit evidence",
                        operation: .read
                    )
                }
                let step = sqlite3_step(location)
                if step == SQLITE_DONE {
                    visible = false
                    break
                }
                guard step == SQLITE_ROW,
                      let ownership = text(at: 0, from: location),
                      let availability = text(at: 1, from: location) else {
                    throw currentSQLiteError(
                        database,
                        context: "read managed-removal commit evidence",
                        operation: .read
                    )
                }
                let isPrimary = sqlite3_column_int(location, 2) != 0
                guard sqlite3_step(location) == SQLITE_DONE else {
                    throw currentSQLiteError(
                        database,
                        context: "finish managed-removal commit evidence",
                        operation: .read
                    )
                }
                let allowedOwnership = requireAvailableManagedPrimary
                    ? ownership == PXECore.ImageLocationOwnership.managed.rawValue
                    : ownership == PXECore.ImageLocationOwnership.managed.rawValue
                        || ownership == PXECore.ImageLocationOwnership.legacyHybrid.rawValue
                if !allowedOwnership
                    || availability != PXECore.ImageLocationAvailability.missing.rawValue
                    || (requireAvailableManagedPrimary && isPrimary) {
                    visible = false
                    break
                }
            }

            if visible, requireAvailableManagedPrimary {
                let primarySQL = """
                    SELECT count(*)
                    FROM image_location
                    WHERE canonical_image_id = ? AND is_primary = 1
                        AND ownership = 'managed' AND availability = 'available'
                    """
                var primary: OpaquePointer?
                guard sqlite3_prepare_v2(database, primarySQL, -1, &primary, nil) == SQLITE_OK,
                      let primary else {
                    throw currentSQLiteError(
                        database,
                        context: "prepare retained-primary commit evidence",
                        operation: .read
                    )
                }
                guard bind(imageID.uuidString, at: 1, to: primary) == SQLITE_OK,
                      sqlite3_step(primary) == SQLITE_ROW else {
                    sqlite3_finalize(primary)
                    throw currentSQLiteError(
                        database,
                        context: "read retained-primary commit evidence",
                        operation: .read
                    )
                }
                let count = sqlite3_column_int(primary, 0)
                guard sqlite3_step(primary) == SQLITE_DONE else {
                    sqlite3_finalize(primary)
                    throw currentSQLiteError(
                        database,
                        context: "finish retained-primary commit evidence",
                        operation: .read
                    )
                }
                sqlite3_finalize(primary)
                visible = count == 1
            }

            try execute("COMMIT", on: database, operation: .read)
            committed = true
            return visible
        }
    }

    func imageLocationAttachmentPreflight(
        for imageID: UUID,
        bookmarkSHA256: String
    ) throws -> ImageLocationAttachmentPreflight {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else {
            throw ServiceError.invalidConfiguration("The canonical image does not exist.")
        }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            var committed = false
            try execute("BEGIN", on: database, operation: .read)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .read) } }
            let revision = try catalogRevision(in: database)
            let canonicalImage = try readCanonicalImageContentIdentity(imageID, from: database)
            let sql = """
                SELECT count(*),
                       coalesce(sum(CASE WHEN bookmark_sha256 = ? THEN 1 ELSE 0 END), 0)
                FROM image_location
                WHERE canonical_image_id = ?
                """
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
                  let statement else {
                throw currentSQLiteError(
                    database,
                    context: "prepare image-location attachment preflight",
                    operation: .read
                )
            }
            defer { sqlite3_finalize(statement) }
            guard bind(bookmarkSHA256, at: 1, to: statement) == SQLITE_OK,
                  bind(imageID.uuidString, at: 2, to: statement) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_ROW else {
                throw currentSQLiteError(
                    database,
                    context: "read image-location attachment preflight",
                    operation: .read
                )
            }
            let locationCount = Int(sqlite3_column_int64(statement, 0))
            let duplicateCount = sqlite3_column_int64(statement, 1)
            guard sqlite3_step(statement) == SQLITE_DONE,
                  locationCount > 0,
                  locationCount <= Self.maximumChildRecordsPerImage,
                  duplicateCount >= 0,
                  duplicateCount <= Int64(locationCount) else {
                throw ServiceError.catalogCorrupt(
                    "The image-location attachment preflight returned invalid catalog state."
                )
            }
            try execute("COMMIT", on: database, operation: .read)
            committed = true
            return ImageLocationAttachmentPreflight(
                revision: revision,
                canonicalImage: canonicalImage,
                locationCount: locationCount,
                bookmarkAlreadyAttached: duplicateCount > 0
            )
        }
    }

    func imageLocationPrimaryCandidate(
        id: UUID,
        imageID: UUID
    ) throws -> ImageLocationPrimaryCandidate {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else {
            throw ServiceError.invalidConfiguration("The canonical image does not exist.")
        }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            var committed = false
            try execute("BEGIN", on: database, operation: .read)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .read) } }
            let revision = try catalogRevision(in: database)
            let canonicalImage = try readCanonicalImageContentIdentity(imageID, from: database)
            let location = try readImageLocation(id: id, imageID: imageID, from: database)
            let disclosure = PXECore.ImageLocationDisclosure(location)
            try disclosure.validateForTransport()
            try execute("COMMIT", on: database, operation: .read)
            committed = true
            return ImageLocationPrimaryCandidate(
                revision: revision,
                canonicalImage: canonicalImage,
                location: disclosure
            )
        }
    }

    public func attachImageLocation(
        _ location: PXECore.ImageLocation,
        expectedRevision: UInt64
    ) throws -> PXECore.ImageLocationListing {
        try location.validateForPersistence()
        guard location.ownership == .referenced else {
            throw ServiceError.invalidConfiguration(
                "Managed locations can only be created by a verified managed-library workflow; "
                + "represent hybrid storage with separate managed and referenced locations."
            )
        }
        guard !location.isPrimary else {
            throw ServiceError.invalidConfiguration(
                "Attach a location as secondary, then explicitly select it as primary."
            )
        }
        try prepareForRelationalMutation()
        return try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            try requireCatalogRevision(expectedRevision, in: database)
            guard try imageLocationCount(
                for: location.canonicalImageID,
                in: database
            ) < PXECore.ImageLocationDisclosureListing.maximumLocations else {
                throw ServiceError.invalidConfiguration(
                    "This canonical image already has the maximum number of manageable locations."
                )
            }

            let sql = """
                INSERT INTO image_location(
                    id, canonical_image_id, ownership, stored_filename, bookmark, bookmark_sha256,
                    volume_identifier_hint, availability, is_primary, verified_at, created_at
                ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?)
                """
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
                  let statement else {
                throw currentSQLiteError(database, context: "prepare an image location", operation: .write)
            }
            defer { sqlite3_finalize(statement) }
            guard bind(location.id.uuidString, at: 1, to: statement) == SQLITE_OK,
                  bind(location.canonicalImageID.uuidString, at: 2, to: statement) == SQLITE_OK,
                  bind(location.ownership.rawValue, at: 3, to: statement) == SQLITE_OK,
                  bind(location.storedFilename, at: 4, to: statement) == SQLITE_OK,
                  bind(location.bookmarkData, at: 5, to: statement) == SQLITE_OK,
                  bind(location.bookmarkSHA256, at: 6, to: statement) == SQLITE_OK,
                  bind(location.volumeIdentifierHint, at: 7, to: statement) == SQLITE_OK,
                  bind(location.availability.rawValue, at: 8, to: statement) == SQLITE_OK,
                  bind(location.verifiedAt, at: 9, to: statement) == SQLITE_OK,
                  bind(location.createdAt, at: 10, to: statement) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "attach an image location", operation: .write)
            }
            _ = try bumpCatalogRevision(in: database)
            let listing = try readImageLocationListing(for: location.canonicalImageID, from: database)
            try listing.disclosure().validate()
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return listing
        }
    }

    public func detachImageLocation(
        id: UUID,
        from imageID: UUID,
        expectedRevision: UInt64
    ) throws -> PXECore.ImageLocationListing {
        try prepareForRelationalMutation()
        return try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            try requireCatalogRevision(expectedRevision, in: database)
            let prior = try readImageLocation(id: id, imageID: imageID, from: database)
            guard !prior.hasManagedCopy else {
                throw ServiceError.invalidConfiguration(
                    "Managed-copy metadata can only change through the exact managed-removal workflow."
                )
            }
            guard !prior.isPrimary else {
                throw ServiceError.invalidConfiguration(
                    "Select another managed primary before detaching the current primary location."
                )
            }

            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(
                database,
                "DELETE FROM image_location WHERE id = ? AND canonical_image_id = ?",
                -1,
                &statement,
                nil
            ) == SQLITE_OK, let statement else {
                throw currentSQLiteError(database, context: "prepare image-location detachment", operation: .write)
            }
            defer { sqlite3_finalize(statement) }
            guard bind(id.uuidString, at: 1, to: statement) == SQLITE_OK,
                  bind(imageID.uuidString, at: 2, to: statement) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE,
                  sqlite3_changes(database) == 1 else {
                throw currentSQLiteError(database, context: "detach an image location", operation: .write)
            }
            _ = try bumpCatalogRevision(in: database)
            let listing = try readImageLocationListing(for: imageID, from: database)
            try listing.disclosure().validate()
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return listing
        }
    }

    public func setPrimaryImageLocation(
        id: UUID,
        for imageID: UUID,
        expectedRevision: UInt64
    ) throws -> PXECore.ImageLocationListing {
        try prepareForRelationalMutation()
        return try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            try requireCatalogRevision(expectedRevision, in: database)
            let selected = try readImageLocation(id: id, imageID: imageID, from: database)
            guard selected.storedFilename != nil,
                  selected.availability == .available else {
                throw ServiceError.invalidConfiguration(
                    "The compatibility primary location must be an available managed copy."
                )
            }
            guard !selected.isPrimary else {
                throw ServiceError.invalidConfiguration("The selected image location is already primary.")
            }

            var unset: OpaquePointer?
            guard sqlite3_prepare_v2(
                database,
                "UPDATE image_location SET is_primary = 0 WHERE canonical_image_id = ? AND is_primary = 1",
                -1,
                &unset,
                nil
            ) == SQLITE_OK, let unset else {
                throw currentSQLiteError(database, context: "prepare primary image-location replacement", operation: .write)
            }
            guard bind(imageID.uuidString, at: 1, to: unset) == SQLITE_OK,
                  sqlite3_step(unset) == SQLITE_DONE,
                  sqlite3_changes(database) == 1 else {
                sqlite3_finalize(unset)
                throw currentSQLiteError(database, context: "unset the primary image location", operation: .write)
            }
            sqlite3_finalize(unset)

            var set: OpaquePointer?
            guard sqlite3_prepare_v2(
                database,
                "UPDATE image_location SET is_primary = 1 WHERE id = ? AND canonical_image_id = ?",
                -1,
                &set,
                nil
            ) == SQLITE_OK, let set else {
                throw currentSQLiteError(database, context: "prepare the new primary image location", operation: .write)
            }
            defer { sqlite3_finalize(set) }
            guard bind(id.uuidString, at: 1, to: set) == SQLITE_OK,
                  bind(imageID.uuidString, at: 2, to: set) == SQLITE_OK,
                  sqlite3_step(set) == SQLITE_DONE,
                  sqlite3_changes(database) == 1 else {
                throw currentSQLiteError(database, context: "set the primary image location", operation: .write)
            }
            _ = try bumpCatalogRevision(in: database)
            let listing = try readImageLocationListing(for: imageID, from: database)
            try listing.disclosure().validate()
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return listing
        }
    }

    private func requireCatalogRevision(_ expectedRevision: UInt64, in database: OpaquePointer) throws {
        guard expectedRevision <= UInt64(Int64.max) else {
            throw ServiceError.invalidConfiguration("The expected image catalog revision is invalid.")
        }
        let currentRevision = try catalogRevision(in: database)
        guard currentRevision == expectedRevision else {
            throw ServiceError.invalidConfiguration(
                "The image catalog changed before the location mutation was committed. Refresh and try again."
            )
        }
    }

    private func canonicalImageDisplayName(_ imageID: UUID, in database: OpaquePointer) throws -> String {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "SELECT display_name FROM canonical_image WHERE id = ?",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare canonical image identity", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard bind(imageID.uuidString, at: 1, to: statement) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind canonical image identity", operation: .read)
        }
        guard sqlite3_step(statement) == SQLITE_ROW,
              let displayName = text(at: 0, from: statement),
              !displayName.isEmpty,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw ServiceError.invalidConfiguration("The canonical image does not exist or is invalid.")
        }
        return displayName
    }

    private func readCanonicalImageContentIdentity(
        _ imageID: UUID,
        from database: OpaquePointer
    ) throws -> CanonicalImageContentIdentity {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "SELECT content_sha256, byte_count FROM canonical_image WHERE id = ?",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement else {
            throw currentSQLiteError(
                database,
                context: "prepare canonical image content identity",
                operation: .read
            )
        }
        defer { sqlite3_finalize(statement) }
        guard bind(imageID.uuidString, at: 1, to: statement) == SQLITE_OK else {
            throw currentSQLiteError(
                database,
                context: "bind canonical image content identity",
                operation: .read
            )
        }
        guard sqlite3_step(statement) == SQLITE_ROW,
              let sha256 = text(at: 0, from: statement),
              sha256.count == 64,
              sha256.utf8.allSatisfy({ ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102) }),
              sqlite3_column_int64(statement, 1) > 0 else {
            throw ServiceError.invalidConfiguration(
                "The canonical image does not exist or has an invalid content identity."
            )
        }
        let byteCount = sqlite3_column_int64(statement, 1)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(
                database,
                context: "finish canonical image content identity",
                operation: .read
            )
        }
        return CanonicalImageContentIdentity(
            id: imageID,
            byteCount: byteCount,
            sha256: sha256
        )
    }

    private func readImageLocationDisclosureListing(
        for imageID: UUID,
        from database: OpaquePointer
    ) throws -> PXECore.ImageLocationDisclosureListing {
        let revision = try catalogRevision(in: database)
        let displayName = try canonicalImageDisplayName(imageID, in: database)
        let sql = """
            SELECT id, canonical_image_id, ownership, stored_filename,
                   volume_identifier_hint, availability, is_primary, verified_at, created_at
            FROM image_location
            WHERE canonical_image_id = ?
            ORDER BY is_primary DESC, created_at, id
            LIMIT \(PXECore.ImageLocationDisclosureListing.maximumLocations + 1)
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(database, context: "prepare disclosed image locations", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard bind(imageID.uuidString, at: 1, to: statement) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind disclosed image locations", operation: .read)
        }

        var locations: [PXECore.ImageLocationDisclosure] = []
        try readRows(from: statement, database: database, context: "read disclosed image locations") {
            guard locations.count < PXECore.ImageLocationDisclosureListing.maximumLocations,
                  let idText = text(at: 0, from: statement),
                  let id = UUID(uuidString: idText),
                  let canonicalIDText = text(at: 1, from: statement),
                  let canonicalID = UUID(uuidString: canonicalIDText),
                  let ownershipText = text(at: 2, from: statement),
                  let ownership = PXECore.ImageLocationOwnership(rawValue: ownershipText),
                  let availabilityText = text(at: 5, from: statement),
                  let availability = PXECore.ImageLocationAvailability(rawValue: availabilityText) else {
                throw ServiceError.catalogCorrupt(
                    "A disclosed image location has an invalid identity or exceeds the transport bound."
                )
            }
            let location = PXECore.ImageLocationDisclosure(
                id: id,
                canonicalImageID: canonicalID,
                ownership: ownership,
                storedFilename: text(at: 3, from: statement),
                volumeIdentifierHint: text(at: 4, from: statement),
                availability: availability,
                isPrimary: sqlite3_column_int(statement, 6) == 1,
                verifiedAt: date(at: 7, from: statement),
                createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 8))
            )
            try location.validateForTransport()
            locations.append(location)
        }
        let listing = PXECore.ImageLocationDisclosureListing(
            revision: revision,
            canonicalImageID: imageID,
            canonicalDisplayName: displayName,
            locations: locations
        )
        try listing.validate()
        return listing
    }

    private func readImageLocationListing(
        for imageID: UUID,
        from database: OpaquePointer
    ) throws -> PXECore.ImageLocationListing {
        let revision = try catalogRevision(in: database)
        let displayName = try canonicalImageDisplayName(imageID, in: database)
        let sql = """
            SELECT id, canonical_image_id, ownership, stored_filename, bookmark, bookmark_sha256,
                   volume_identifier_hint, availability, is_primary, verified_at, created_at
            FROM image_location
            WHERE canonical_image_id = ?
            ORDER BY is_primary DESC, created_at, id
            LIMIT \(Self.maximumChildRecordsPerImage + 1)
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(database, context: "prepare image locations", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard bind(imageID.uuidString, at: 1, to: statement) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind image locations", operation: .read)
        }

        var locations: [PXECore.ImageLocation] = []
        try readRows(from: statement, database: database, context: "read image locations") {
            guard locations.count < Self.maximumChildRecordsPerImage else {
                throw ServiceError.catalogCorrupt("A canonical image exceeds the location-count safety limit.")
            }
            locations.append(try decodeImageLocation(from: statement))
        }
        guard !locations.isEmpty,
              locations.filter(\.isPrimary).count == 1,
              locations[0].isPrimary else {
            throw ServiceError.catalogCorrupt(
                "A canonical image must have exactly one ordered primary location."
            )
        }
        return PXECore.ImageLocationListing(
            revision: revision,
            canonicalImageID: imageID,
            canonicalDisplayName: displayName,
            locations: locations
        )
    }

    private func readImageLocation(
        id: UUID,
        imageID: UUID,
        from database: OpaquePointer
    ) throws -> PXECore.ImageLocation {
        let sql = """
            SELECT id, canonical_image_id, ownership, stored_filename, bookmark, bookmark_sha256,
                   volume_identifier_hint, availability, is_primary, verified_at, created_at
            FROM image_location
            WHERE id = ? AND canonical_image_id = ?
            LIMIT 1
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(database, context: "prepare the selected image location", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard bind(id.uuidString, at: 1, to: statement) == SQLITE_OK,
              bind(imageID.uuidString, at: 2, to: statement) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind the selected image location", operation: .read)
        }
        let status = sqlite3_step(statement)
        guard status == SQLITE_ROW else {
            if status != SQLITE_DONE {
                throw currentSQLiteError(database, context: "read the selected image location", operation: .read)
            }
            throw ServiceError.invalidConfiguration(
                "The selected image location does not belong to the canonical image."
            )
        }
        let location = try decodeImageLocation(from: statement)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "finish reading the selected image location", operation: .read)
        }
        return location
    }

    private func imageLocationCount(
        for imageID: UUID,
        in database: OpaquePointer
    ) throws -> Int {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "SELECT count(*) FROM image_location WHERE canonical_image_id = ?",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare image-location count", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard bind(imageID.uuidString, at: 1, to: statement) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW else {
            throw currentSQLiteError(database, context: "read image-location count", operation: .read)
        }
        let count = Int(sqlite3_column_int64(statement, 0))
        guard count >= 0, sqlite3_step(statement) == SQLITE_DONE else {
            throw ServiceError.catalogCorrupt("The image-location count is invalid.")
        }
        return count
    }

    private func decodeImageLocation(from statement: OpaquePointer) throws -> PXECore.ImageLocation {
        guard let idText = text(at: 0, from: statement), let id = UUID(uuidString: idText),
              let imageIDText = text(at: 1, from: statement),
              let imageID = UUID(uuidString: imageIDText),
              let ownershipText = text(at: 2, from: statement),
              let ownership = PXECore.ImageLocationOwnership(rawValue: ownershipText),
              let availabilityText = text(at: 7, from: statement),
              let availability = PXECore.ImageLocationAvailability(rawValue: availabilityText) else {
            throw ServiceError.catalogCorrupt("An image location has an invalid identity or state.")
        }
        let location = PXECore.ImageLocation(
            id: id,
            canonicalImageID: imageID,
            ownership: ownership,
            storedFilename: text(at: 3, from: statement),
            bookmarkData: data(at: 4, from: statement),
            bookmarkSHA256: text(at: 5, from: statement),
            volumeIdentifierHint: text(at: 6, from: statement),
            availability: availability,
            isPrimary: sqlite3_column_int(statement, 8) == 1,
            verifiedAt: date(at: 9, from: statement),
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 10))
        )
        do {
            try location.validateForPersistence()
        } catch {
            throw ServiceError.catalogCorrupt(
                "Stored image-location metadata is invalid: \(error.localizedDescription)"
            )
        }
        return location
    }

    // MARK: - Library sources

    public func listLibrarySources() throws -> [PXECore.LibrarySource] {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return [] }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            return try readLibrarySources(from: database)
        }
    }

    public func upsertLibrarySource(_ source: PXECore.LibrarySource) throws {
        try source.validateForPersistence()
        try prepareForRelationalMutation()
        try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
            let includePatterns = try encoder.encode(source.includePatterns)
            let excludePatterns = try encoder.encode(source.excludePatterns)
            guard includePatterns.count <= 8_192, excludePatterns.count <= 8_192 else {
                throw LibrarySourceContractError.invalid("Encoded source patterns exceed 8 KiB.")
            }
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }

            let priorBookmarkDigest = try librarySourceBookmarkDigest(source.id, in: database)
            let currentRevision = try librarySourceRevision(source.id, in: database)
            let priorOrder = try librarySourceOrderRecords(in: database)
            let storedRevision: UInt64
            if let currentRevision {
                guard currentRevision == source.revision else {
                    throw ServiceError.invalidConfiguration(
                        "The library source changed before this edit was committed. Refresh and try again."
                    )
                }
                guard currentRevision < UInt64(Int64.max) else {
                    throw ServiceError.invalidConfiguration("The library source revision cannot advance further.")
                }
                storedRevision = currentRevision + 1
            } else {
                guard source.revision == 1 else {
                    throw ServiceError.invalidConfiguration("A new library source must begin at revision 1.")
                }
                storedRevision = 1
            }

            var orderedSourceIDs = priorOrder.map(\.id)
            let priorPosition = orderedSourceIDs.firstIndex(of: source.id)
            orderedSourceIDs.removeAll { $0 == source.id }
            let requestedPosition: Int
            if let sortOrder = source.sortOrder {
                requestedPosition = Int(min(sortOrder, Int64(orderedSourceIDs.count)))
            } else if let priorPosition {
                requestedPosition = min(priorPosition, orderedSourceIDs.count)
            } else {
                requestedPosition = orderedSourceIDs.count
            }
            orderedSourceIDs.insert(source.id, at: requestedPosition)

            let sql = """
                INSERT INTO library_source(
                    id, name, enabled, bookmark, bookmark_sha256, folder_display_hint, recursive,
                    include_patterns, exclude_patterns, created_at, updated_at, last_scan_attempted_at,
                    last_scan_succeeded_at, availability, error_code, error_message,
                    volume_identifier_hint, bookmark_is_stale, revision, sort_order,
                    access_policy, access_released
                ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    name = excluded.name,
                    enabled = excluded.enabled,
                    bookmark = excluded.bookmark,
                    bookmark_sha256 = excluded.bookmark_sha256,
                    folder_display_hint = excluded.folder_display_hint,
                    recursive = excluded.recursive,
                    include_patterns = excluded.include_patterns,
                    exclude_patterns = excluded.exclude_patterns,
                    updated_at = excluded.updated_at,
                    last_scan_attempted_at = excluded.last_scan_attempted_at,
                    last_scan_succeeded_at = excluded.last_scan_succeeded_at,
                    availability = excluded.availability,
                    error_code = excluded.error_code,
                    error_message = excluded.error_message,
                    volume_identifier_hint = excluded.volume_identifier_hint,
                    bookmark_is_stale = excluded.bookmark_is_stale,
                    revision = excluded.revision,
                    sort_order = excluded.sort_order,
                    access_policy = excluded.access_policy,
                    access_released = excluded.access_released
                """
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
                throw currentSQLiteError(database, context: "prepare a library source write", operation: .write)
            }
            defer { sqlite3_finalize(statement) }
            guard sqlite3_bind_text(statement, 1, source.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 2, source.name, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_int(statement, 3, source.isEnabled ? 1 : 0) == SQLITE_OK,
                  bind(source.bookmarkData, at: 4, to: statement) == SQLITE_OK,
                  sqlite3_bind_text(statement, 5, source.bookmarkSHA256, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 6, source.folderDisplayHint, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_int(statement, 7, source.isRecursive ? 1 : 0) == SQLITE_OK,
                  bind(includePatterns, at: 8, to: statement) == SQLITE_OK,
                  bind(excludePatterns, at: 9, to: statement) == SQLITE_OK,
                  sqlite3_bind_double(statement, 10, source.createdAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_double(statement, 11, source.updatedAt.timeIntervalSince1970) == SQLITE_OK,
                  bind(source.lastScanAttemptedAt, at: 12, to: statement) == SQLITE_OK,
                  bind(source.lastScanSucceededAt, at: 13, to: statement) == SQLITE_OK,
                  sqlite3_bind_text(statement, 14, source.availability.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  bind(source.errorCode, at: 15, to: statement) == SQLITE_OK,
                  bind(source.errorMessage, at: 16, to: statement) == SQLITE_OK,
                  bind(source.volumeIdentifierHint, at: 17, to: statement) == SQLITE_OK,
                  sqlite3_bind_int(statement, 18, source.bookmarkIsStale ? 1 : 0) == SQLITE_OK,
                  sqlite3_bind_int64(statement, 19, Int64(storedRevision)) == SQLITE_OK,
                  sqlite3_bind_int64(statement, 20, Int64(requestedPosition)) == SQLITE_OK,
                  sqlite3_bind_text(statement, 21, source.accessPolicy.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_int(statement, 22, source.isAccessReleased ? 1 : 0) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "write a library source", operation: .write)
            }
            if currentRevision != nil {
                if !source.isEnabled || source.availability == .unknown
                    || priorBookmarkDigest != source.bookmarkSHA256 {
                    try markDiscoveredImagesUnavailable(
                        sourceID: source.id,
                        availability: .offline,
                        database: database
                    )
                } else {
                    try clearDiscoveredImageInspections(sourceID: source.id, database: database)
                }
            }
            try persistLibrarySourceOrder(
                orderedSourceIDs,
                priorOrder: priorOrder,
                movedSourceID: source.id,
                changedAt: source.updatedAt,
                in: database
            )
            try execute("COMMIT", on: database, operation: .write)
            committed = true
        }
    }

    @discardableResult
    public func removeLibrarySource(id: UUID, expectedRevision: UInt64) throws -> Bool {
        guard (1...UInt64(Int64.max)).contains(expectedRevision) else {
            throw LibrarySourceContractError.invalid("The source removal revision is invalid.")
        }
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return false }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            let priorOrder = try librarySourceOrderRecords(in: database)
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(
                database,
                "DELETE FROM library_source WHERE id = ? AND revision = ?",
                -1,
                &statement,
                nil
            ) == SQLITE_OK,
                  let statement else {
                throw currentSQLiteError(database, context: "prepare source removal", operation: .write)
            }
            defer { sqlite3_finalize(statement) }
            guard sqlite3_bind_text(statement, 1, id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_int64(statement, 2, Int64(expectedRevision)) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "remove a library source", operation: .write)
            }
            let removed = sqlite3_changes(database) == 1
            if !removed, try sourceExists(id, in: database) {
                throw ServiceError.invalidConfiguration(
                    "The library source changed before it was removed. Refresh and try again."
                )
            }
            if removed {
                try persistLibrarySourceOrder(
                    priorOrder.map(\.id).filter { $0 != id },
                    priorOrder: priorOrder,
                    movedSourceID: id,
                    changedAt: Date(),
                    in: database
                )
            }
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return removed
        }
    }

    // MARK: - Durable, bounded folder scan generations

    /// Staging never changes visible source observations. A replacement
    /// generation safely abandons an interrupted traversal rather than trusting
    /// a serialized directory offset after a crash or filesystem change.
    public func beginSourceGeneration(
        _ generation: PXECore.FolderScanGeneration,
        permitOneTimeAuthorization: Bool = false
    ) throws -> PXECore.FolderScanGeneration {
        try generation.validate()
        guard generation.nextPageSequence == 0, !generation.traversalComplete,
              generation.progress == .init() else {
            throw ServiceError.invalidConfiguration("A new folder generation must start at its root.")
        }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            let source = try librarySourceForReconciliation(generation.authority.sourceID, in: database)
            try generation.authority.requireMatches(source)
            guard source.accessPolicy == .persistedBookmark || permitOneTimeAuthorization else {
                throw ServiceError.invalidConfiguration("Authorize this folder before scanning.")
            }
            if let existing = try readSourceGeneration(generation.id, in: database) {
                guard existing.state == "running", existing.value.authority == generation.authority,
                      existing.value.processedThrough == generation.processedThrough,
                      existing.value.startedAt == generation.startedAt else {
                    throw ServiceError.invalidConfiguration("This folder generation identity is already in use.")
                }
                try execute("COMMIT", on: database, operation: .write)
                committed = true
                return existing.value
            }
            try prepareBindStep(
                "DELETE FROM library_source_scan_item WHERE generation_id IN (SELECT generation_id FROM library_source_scan_generation WHERE source_id = ? AND state = 'running')",
                binding: { bind(source.id.uuidString, at: 1, to: $0) == SQLITE_OK },
                context: "discard interrupted folder staging", in: database
            )
            try prepareBindStep(
                "UPDATE library_source_scan_generation SET state = 'interrupted' WHERE source_id = ? AND state = 'running'",
                binding: { bind(source.id.uuidString, at: 1, to: $0) == SQLITE_OK },
                context: "interrupt prior folder traversal", in: database
            )
            let payload = try encodeFolderRecord(generation)
            try prepareBindStep(
                "INSERT INTO library_source_scan_generation(generation_id, source_id, state, started_at, generation_json, receipt_json) VALUES(?, ?, 'running', ?, ?, NULL)",
                binding: {
                    bind(generation.id.uuidString, at: 1, to: $0) == SQLITE_OK &&
                    bind(source.id.uuidString, at: 2, to: $0) == SQLITE_OK &&
                    bind(generation.startedAt, at: 3, to: $0) == SQLITE_OK &&
                    bind(payload, at: 4, to: $0) == SQLITE_OK
                }, context: "begin folder generation", in: database
            )
            try pruneSourceGenerations(source.id, in: database)
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return generation
        }
    }

    public func appendSourcePage(_ page: PXECore.FolderScanPage) throws -> PXECore.FolderScanGeneration {
        try Task.checkCancellation()
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            guard let record = try readSourceGeneration(page.generationID, in: database), record.state == "running" else {
                throw ServiceError.invalidConfiguration("This folder generation is no longer running.")
            }
            var generation = record.value
            let source = try librarySourceForReconciliation(generation.authority.sourceID, in: database)
            try generation.authority.requireMatches(source)
            let bytes = try page.validatedBytes(authority: generation.authority)
            let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            if generation.nextPageSequence > 0, page.sequence == generation.nextPageSequence - 1 {
                guard digest == generation.lastPageSHA256 else {
                    throw ServiceError.invalidConfiguration("A replayed folder page differs from its acknowledgement.")
                }
                try execute("COMMIT", on: database, operation: .write)
                committed = true
                return generation
            }
            guard page.sequence == generation.nextPageSequence, !generation.traversalComplete else {
                throw ServiceError.invalidConfiguration("The folder page is out of order or traversal has ended.")
            }
            try page.progress.requireAdvances(generation.progress, pageImageCount: page.images.count)
            for image in page.images {
                try Task.checkCancellation()
                let payload = try encodeFolderRecord(image)
                guard payload.count <= 65_536 else { throw ServiceError.invalidConfiguration("The folder observation exceeds its bound.") }
                let identity = folderFilesystemIdentity(image)
                try prepareBindStep(
                    "INSERT INTO library_source_scan_item(generation_id, observation_id, relative_path, relative_path_key, filesystem_identity_sha256, payload) VALUES(?, ?, ?, ?, ?, ?)",
                    binding: {
                        bind(generation.id.uuidString, at: 1, to: $0) == SQLITE_OK &&
                        bind(image.id.uuidString, at: 2, to: $0) == SQLITE_OK &&
                        bind(image.relativePath, at: 3, to: $0) == SQLITE_OK &&
                        bind(image.relativePath.lowercased(), at: 4, to: $0) == SQLITE_OK &&
                        bind(identity, at: 5, to: $0) == SQLITE_OK &&
                        bind(payload, at: 6, to: $0) == SQLITE_OK
                    }, context: "stage folder observation", in: database
                )
            }
            generation.nextPageSequence += 1
            generation.lastPageSHA256 = digest
            generation.progress = page.progress
            generation.traversalComplete = page.isLast
            try writeSourceGeneration(generation, in: database)
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return generation
        }
    }

    /// Observations, missing rows, source revision, completion receipt and event
    /// cutoff commit together. Events beyond this captured cutoff remain pending
    /// in the coordinator and must request a subsequent generation.
    public func finishSourceGeneration(
        _ generationID: UUID,
        currentAuthority: PXECore.FolderSourceAuthority,
        completedAt: Date = Date()
    ) throws -> PXECore.FolderScanCompletionReceipt {
        try currentAuthority.validate()
        try Task.checkCancellation()
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            guard let record = try readSourceGeneration(generationID, in: database),
                  record.value.authority == currentAuthority else {
                throw ServiceError.invalidConfiguration("The folder generation authority has changed.")
            }
            if record.state == "completed", let receipt = record.receipt {
                try execute("COMMIT", on: database, operation: .write)
                committed = true
                return receipt
            }
            let generation = record.value
            guard record.state == "running", generation.traversalComplete,
                  completedAt.timeIntervalSince1970.isFinite, completedAt >= generation.startedAt else {
                throw ServiceError.invalidConfiguration("Only a complete, current folder traversal may replace observations.")
            }
            let source = try librarySourceForReconciliation(currentAuthority.sourceID, in: database)
            try currentAuthority.requireMatches(source)
            var stagedCount: Int64 = 0
            var countStatement: OpaquePointer?
            guard sqlite3_prepare_v2(database, "SELECT count(*) FROM library_source_scan_item WHERE generation_id = ?", -1, &countStatement, nil) == SQLITE_OK,
                  let countStatement else { throw currentSQLiteError(database, context: "count folder staging", operation: .write) }
            defer { sqlite3_finalize(countStatement) }
            guard bind(generationID.uuidString, at: 1, to: countStatement) == SQLITE_OK,
                  sqlite3_step(countStatement) == SQLITE_ROW else { throw currentSQLiteError(database, context: "count folder staging", operation: .write) }
            stagedCount = sqlite3_column_int64(countStatement, 0)
            guard sqlite3_step(countStatement) == SQLITE_DONE, stagedCount == generation.progress.discoveredImages else {
                throw ServiceError.catalogCorrupt("The folder generation staging is incomplete.")
            }
            var latestSeen: OpaquePointer?
            guard sqlite3_prepare_v2(database, "SELECT COALESCE(MAX(last_seen_at), 0) FROM discovered_library_image WHERE source_id = ?", -1, &latestSeen, nil) == SQLITE_OK,
                  let latestSeen else { throw currentSQLiteError(database, context: "check folder completion time", operation: .write) }
            defer { sqlite3_finalize(latestSeen) }
            guard bind(source.id.uuidString, at: 1, to: latestSeen) == SQLITE_OK,
                  sqlite3_step(latestSeen) == SQLITE_ROW else { throw currentSQLiteError(database, context: "read folder completion time", operation: .write) }
            let lastObservationAt = sqlite3_column_double(latestSeen, 0)
            guard completedAt.timeIntervalSince1970 >= lastObservationAt, sqlite3_step(latestSeen) == SQLITE_DONE else {
                throw ServiceError.invalidConfiguration("The system clock moved before the previous folder observation. Scan again when its timestamp can advance.")
            }
            try markUnseenDiscoveredImagesMissing(sourceID: source.id, missingSince: completedAt, database: database)
            var rows: OpaquePointer?
            guard sqlite3_prepare_v2(database, "SELECT observation_id, relative_path, relative_path_key, filesystem_identity_sha256, payload FROM library_source_scan_item WHERE generation_id = ? ORDER BY relative_path COLLATE NOCASE", -1, &rows, nil) == SQLITE_OK,
                  let rows else { throw currentSQLiteError(database, context: "read complete folder staging", operation: .write) }
            defer { sqlite3_finalize(rows) }
            guard bind(generationID.uuidString, at: 1, to: rows) == SQLITE_OK else { throw currentSQLiteError(database, context: "bind complete folder staging", operation: .write) }
            try readRows(from: rows, database: database, context: "reconcile complete folder staging") {
                try Task.checkCancellation()
                guard let payload = data(at: 4, from: rows), payload.count <= 65_536 else {
                    throw ServiceError.catalogCorrupt("The staged folder observation is invalid.")
                }
                let image = try JSONDecoder().decode(PXECore.DiscoveredLibraryImage.self, from: payload)
                try image.validateForPersistence()
                guard image.sourceID == source.id, image.discoveredAt <= completedAt, image.lastSeenAt <= completedAt,
                      text(at: 0, from: rows) == image.id.uuidString,
                      text(at: 1, from: rows) == image.relativePath,
                      text(at: 2, from: rows) == image.relativePath.lowercased(),
                      text(at: 3, from: rows) == folderFilesystemIdentity(image) else {
                    throw ServiceError.catalogCorrupt("The staged folder observation has an invalid source or timestamp.")
                }
                let priorAtPath = try storedDiscoveredImage(sourceID: source.id, relativePath: image.relativePath, database: database)
                let prior: PXECore.DiscoveredLibraryImage?
                if let priorAtPath { prior = priorAtPath }
                else { prior = try uniqueRenamedFolderObservation(image, generationID: generationID, in: database) }
                try reconcileDiscoveredImage(image, seenAt: completedAt, into: database, priorOverride: prior)
            }
            try prepareBindStep(
                "UPDATE library_source SET updated_at = ?, last_scan_attempted_at = ?, last_scan_succeeded_at = ?, availability = 'available', error_code = NULL, error_message = NULL, bookmark_is_stale = 0, revision = revision + 1 WHERE id = ? AND revision = ?",
                binding: {
                    bind(completedAt, at: 1, to: $0) == SQLITE_OK && bind(generation.startedAt, at: 2, to: $0) == SQLITE_OK &&
                    bind(completedAt, at: 3, to: $0) == SQLITE_OK && bind(source.id.uuidString, at: 4, to: $0) == SQLITE_OK &&
                    bind(Int64(source.revision), at: 5, to: $0) == SQLITE_OK
                }, context: "commit folder source revision", in: database
            )
            guard sqlite3_changes(database) == 1 else { throw ServiceError.invalidConfiguration("The folder changed before completion.") }
            let receipt = PXECore.FolderScanCompletionReceipt(
                generationID: generationID, sourceID: source.id, sourceRevision: source.revision + 1,
                progress: generation.progress, processedThrough: generation.processedThrough, completedAt: completedAt
            )
            let receiptBytes = try encodeFolderRecord(receipt)
            let authorityBytes = try encodeFolderRecord(currentAuthority)
            try prepareBindStep(
                "INSERT INTO library_source_reconciler(source_id, authority_json, receipt_json) VALUES(?, ?, ?) ON CONFLICT(source_id) DO UPDATE SET authority_json = excluded.authority_json, receipt_json = excluded.receipt_json",
                binding: {
                    bind(source.id.uuidString, at: 1, to: $0) == SQLITE_OK && bind(authorityBytes, at: 2, to: $0) == SQLITE_OK &&
                    bind(receiptBytes, at: 3, to: $0) == SQLITE_OK
                }, context: "commit folder cursor and receipt", in: database
            )
            try prepareBindStep(
                "UPDATE library_source_scan_generation SET state = 'completed', receipt_json = ? WHERE generation_id = ? AND state = 'running'",
                binding: { bind(receiptBytes, at: 1, to: $0) == SQLITE_OK && bind(generationID.uuidString, at: 2, to: $0) == SQLITE_OK },
                context: "complete folder generation", in: database
            )
            try deleteFolderStaging(generationID, in: database)
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return receipt
        }
    }

    public func abortSourceGeneration(_ generationID: UUID, reason: PXECore.FolderScanTerminalReason) throws {
        try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            guard let record = try readSourceGeneration(generationID, in: database) else {
                throw ServiceError.invalidConfiguration("This folder generation does not exist.")
            }
            if record.state == "running" {
                try prepareBindStep(
                    "UPDATE library_source_scan_generation SET state = ? WHERE generation_id = ? AND state = 'running'",
                    binding: { bind(reason.rawValue, at: 1, to: $0) == SQLITE_OK && bind(generationID.uuidString, at: 2, to: $0) == SQLITE_OK },
                    context: "abort folder generation", in: database
                )
                try deleteFolderStaging(generationID, in: database)
            }
            // A completed receipt remains immutable; replaying Abort cannot
            // retract the snapshot or advance its cursor.
            try execute("COMMIT", on: database, operation: .write)
            committed = true
        }
    }

    public func runningSourceGeneration(sourceID: UUID) throws -> PXECore.FolderScanGeneration? {
        try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, "SELECT generation_id FROM library_source_scan_generation WHERE source_id = ? AND state = 'running'", -1, &statement, nil) == SQLITE_OK,
                  let statement else { throw currentSQLiteError(database, context: "read unfinished folder traversal", operation: .read) }
            defer { sqlite3_finalize(statement) }
            guard bind(sourceID.uuidString, at: 1, to: statement) == SQLITE_OK else { throw currentSQLiteError(database, context: "bind unfinished folder traversal", operation: .read) }
            switch sqlite3_step(statement) {
            case SQLITE_DONE: return nil
            case SQLITE_ROW:
                guard let text = text(at: 0, from: statement), let id = UUID(uuidString: text),
                      sqlite3_step(statement) == SQLITE_DONE,
                      let record = try readSourceGeneration(id, in: database), record.state == "running" else {
                    throw ServiceError.catalogCorrupt("The unfinished folder generation identity is invalid.")
                }
                return record.value
            default: throw currentSQLiteError(database, context: "read unfinished folder traversal", operation: .read)
            }
        }
    }

    public func sourceGeneration(_ generationID: UUID) throws -> PXECore.FolderScanGeneration? {
        try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            return try readSourceGeneration(generationID, in: database)?.value
        }
    }

    public func sourceReconciliationCheckpoint(sourceID: UUID) throws -> PXECore.FolderReconciliationCheckpoint? {
        try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, "SELECT authority_json, receipt_json FROM library_source_reconciler WHERE source_id = ?", -1, &statement, nil) == SQLITE_OK,
                  let statement else { throw currentSQLiteError(database, context: "read folder completion", operation: .read) }
            defer { sqlite3_finalize(statement) }
            guard bind(sourceID.uuidString, at: 1, to: statement) == SQLITE_OK else { throw currentSQLiteError(database, context: "bind folder completion", operation: .read) }
            switch sqlite3_step(statement) {
            case SQLITE_DONE: return nil
            case SQLITE_ROW:
                guard let authorityBytes = data(at: 0, from: statement), authorityBytes.count <= 65_536,
                      let bytes = data(at: 1, from: statement), bytes.count <= 65_536 else { throw ServiceError.catalogCorrupt("The folder completion receipt is invalid.") }
                let authority = try JSONDecoder().decode(PXECore.FolderSourceAuthority.self, from: authorityBytes)
                let receipt = try JSONDecoder().decode(PXECore.FolderScanCompletionReceipt.self, from: bytes)
                guard receipt.sourceID == sourceID, sqlite3_step(statement) == SQLITE_DONE else { throw ServiceError.catalogCorrupt("The folder completion receipt source is invalid.") }
                return try PXECore.FolderReconciliationCheckpoint(authority: authority, receipt: receipt)
            default: throw currentSQLiteError(database, context: "read folder completion", operation: .read)
            }
        }
    }

    public func sourceObservationPage(
        sourceID: UUID, expectedSourceRevision: UInt64,
        cursor: PXECore.FolderObservationPageCursor? = nil, query: String = "", limit: Int = 256
    ) throws -> PXECore.FolderObservationPage {
        guard (1...256).contains(limit), query.utf8.count <= 255,
              !query.unicodeScalars.contains(where: { $0.value == 0 }),
              expectedSourceRevision > 0, expectedSourceRevision <= UInt64(Int64.max) else {
            throw ServiceError.invalidConfiguration("The folder page request exceeds its bound.")
        }
        if let cursor {
            guard cursor.sourceID == sourceID, cursor.sourceRevision == expectedSourceRevision, cursor.query == query,
                  (try? PXECore.ManagedRelativePath(cursor.relativePath)) != nil, cursor.relativePath.utf8.count <= 255 else {
                throw ServiceError.invalidConfiguration("The folder page cursor belongs to another query or revision.")
            }
        }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            var committed = false
            try execute("BEGIN", on: database, operation: .read)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .read) } }
            guard try librarySourceRevision(sourceID, in: database) == expectedSourceRevision else {
                throw ServiceError.invalidConfiguration("The folder changed. Refresh its image page.")
            }
            var count: OpaquePointer?
            guard sqlite3_prepare_v2(database, "SELECT count(*) FROM discovered_library_image WHERE source_id = ? AND (? = '' OR instr(lower(relative_path), lower(?)) > 0)", -1, &count, nil) == SQLITE_OK,
                  let count else { throw currentSQLiteError(database, context: "count folder page results", operation: .read) }
            defer { sqlite3_finalize(count) }
            guard bind(sourceID.uuidString, at: 1, to: count) == SQLITE_OK && bind(query, at: 2, to: count) == SQLITE_OK &&
                  bind(query, at: 3, to: count) == SQLITE_OK, sqlite3_step(count) == SQLITE_ROW else {
                throw currentSQLiteError(database, context: "read folder page count", operation: .read)
            }
            let total = sqlite3_column_int64(count, 0)
            guard total >= 0, sqlite3_step(count) == SQLITE_DONE else { throw ServiceError.catalogCorrupt("The folder page count is invalid.") }
            let continuation = cursor == nil ? "" : """
                AND ((observation.availability = 'missing') > ? OR
                     ((observation.availability = 'missing') = ? AND
                      (observation.relative_path COLLATE NOCASE > ? OR
                       (observation.relative_path = ? COLLATE NOCASE AND observation.id > ?))))
                """
            let sql = """
                SELECT \(Self.discoveredImageProjection) \(Self.discoveredImageIdentityJoin)
                WHERE observation.source_id = ? AND (? = '' OR instr(lower(observation.relative_path), lower(?)) > 0)
                \(continuation)
                ORDER BY observation.availability = 'missing', observation.relative_path COLLATE NOCASE, observation.id
                LIMIT ?
                """
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
                throw currentSQLiteError(database, context: "read folder observation page", operation: .read)
            }
            defer { sqlite3_finalize(statement) }
            guard bind(sourceID.uuidString, at: 1, to: statement) == SQLITE_OK && bind(query, at: 2, to: statement) == SQLITE_OK &&
                  bind(query, at: 3, to: statement) == SQLITE_OK else { throw currentSQLiteError(database, context: "bind folder page query", operation: .read) }
            var limitIndex: Int32 = 4
            if let cursor {
                guard sqlite3_bind_int(statement, 4, cursor.isMissing ? 1 : 0) == SQLITE_OK &&
                      sqlite3_bind_int(statement, 5, cursor.isMissing ? 1 : 0) == SQLITE_OK &&
                      bind(cursor.relativePath, at: 6, to: statement) == SQLITE_OK && bind(cursor.relativePath, at: 7, to: statement) == SQLITE_OK &&
                      bind(cursor.observationID.uuidString, at: 8, to: statement) == SQLITE_OK else { throw currentSQLiteError(database, context: "bind folder page continuation", operation: .read) }
                limitIndex = 9
            }
            guard sqlite3_bind_int(statement, limitIndex, Int32(limit + 1)) == SQLITE_OK else { throw currentSQLiteError(database, context: "bind folder page bound", operation: .read) }
            var images: [PXECore.DiscoveredLibraryImage] = []
            try readRows(from: statement, database: database, context: "decode folder page") {
                guard images.count <= limit else { throw ServiceError.catalogCorrupt("The folder page exceeds its bound.") }
                images.append(try decodeDiscoveredImage(from: statement))
            }
            let hasMore = images.count > limit
            if hasMore { images.removeLast() }
            let next = hasMore ? images.last.map {
                PXECore.FolderObservationPageCursor(sourceID: sourceID, sourceRevision: expectedSourceRevision, query: query,
                    relativePath: $0.relativePath, observationID: $0.id, isMissing: $0.availability == .missing)
            } : nil
            try execute("COMMIT", on: database, operation: .read)
            committed = true
            return .init(sourceID: sourceID, sourceRevision: expectedSourceRevision, images: images, totalCount: total, nextCursor: next)
        }
    }

    private func encodeFolderRecord<T: Encodable>(_ record: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(record)
    }

    private func readSourceGeneration(_ id: UUID, in database: OpaquePointer) throws -> (
        value: PXECore.FolderScanGeneration, state: String, receipt: PXECore.FolderScanCompletionReceipt?
    )? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT source_id, state, generation_json, receipt_json FROM library_source_scan_generation WHERE generation_id = ?", -1, &statement, nil) == SQLITE_OK,
              let statement else { throw currentSQLiteError(database, context: "read folder generation", operation: .read) }
        defer { sqlite3_finalize(statement) }
        guard bind(id.uuidString, at: 1, to: statement) == SQLITE_OK else { throw currentSQLiteError(database, context: "bind folder generation", operation: .read) }
        switch sqlite3_step(statement) {
        case SQLITE_DONE: return nil
        case SQLITE_ROW:
            guard let sourceID = text(at: 0, from: statement), let state = text(at: 1, from: statement),
                  ["running", "completed", "cancelled", "failed", "interrupted"].contains(state),
                  let bytes = data(at: 2, from: statement), bytes.count <= 65_536 else { throw ServiceError.catalogCorrupt("The folder generation record is invalid.") }
            let generation = try JSONDecoder().decode(PXECore.FolderScanGeneration.self, from: bytes)
            try generation.validate()
            guard generation.id == id, generation.authority.sourceID.uuidString == sourceID else { throw ServiceError.catalogCorrupt("The folder generation identity is invalid.") }
            let receipt: PXECore.FolderScanCompletionReceipt?
            if let bytes = data(at: 3, from: statement) {
                guard bytes.count <= 65_536 else { throw ServiceError.catalogCorrupt("The folder receipt exceeds its bound.") }
                receipt = try JSONDecoder().decode(PXECore.FolderScanCompletionReceipt.self, from: bytes)
                try receipt?.validate()
                guard receipt?.generationID == id, receipt?.sourceID == generation.authority.sourceID,
                      receipt?.sourceRevision == generation.authority.sourceRevision + 1,
                      receipt?.progress == generation.progress, receipt?.processedThrough == generation.processedThrough,
                      (receipt?.completedAt ?? .distantPast) >= generation.startedAt else {
                    throw ServiceError.catalogCorrupt("The folder receipt does not match its generation.")
                }
            } else { receipt = nil }
            guard (state == "completed") == (receipt != nil), state != "completed" || generation.traversalComplete,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw ServiceError.catalogCorrupt("The folder generation terminal state is inconsistent.")
            }
            return (generation, state, receipt)
        default: throw currentSQLiteError(database, context: "read folder generation", operation: .read)
        }
    }

    private func writeSourceGeneration(_ generation: PXECore.FolderScanGeneration, in database: OpaquePointer) throws {
        try generation.validate()
        let payload = try encodeFolderRecord(generation)
        try prepareBindStep(
            "UPDATE library_source_scan_generation SET generation_json = ? WHERE generation_id = ? AND state = 'running'",
            binding: { bind(payload, at: 1, to: $0) == SQLITE_OK && bind(generation.id.uuidString, at: 2, to: $0) == SQLITE_OK },
            context: "acknowledge folder page", in: database
        )
        guard sqlite3_changes(database) == 1 else { throw ServiceError.invalidConfiguration("The folder generation changed before acknowledgement.") }
    }

    private func deleteFolderStaging(_ id: UUID, in database: OpaquePointer) throws {
        try prepareBindStep("DELETE FROM library_source_scan_item WHERE generation_id = ?",
            binding: { bind(id.uuidString, at: 1, to: $0) == SQLITE_OK }, context: "discard folder staging", in: database)
    }

    private func pruneSourceGenerations(_ sourceID: UUID, in database: OpaquePointer) throws {
        try prepareBindStep(
            "DELETE FROM library_source_scan_generation WHERE generation_id IN (SELECT generation_id FROM library_source_scan_generation WHERE source_id = ? AND state != 'running' ORDER BY started_at DESC, generation_id DESC LIMIT -1 OFFSET 32)",
            binding: { bind(sourceID.uuidString, at: 1, to: $0) == SQLITE_OK }, context: "bound folder generation history", in: database)
    }

    private func folderFilesystemIdentity(_ image: PXECore.DiscoveredLibraryImage) -> String? {
        guard let file = image.fileResourceIdentifier, !file.isEmpty,
              let volume = image.volumeIdentifier, !volume.isEmpty else { return nil }
        var bytes = Data()
        for value in [volume, file] {
            var length = UInt64(value.count).bigEndian
            withUnsafeBytes(of: &length) { bytes.append(contentsOf: $0) }
            bytes.append(value)
        }
        return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    private func unusedFolderObservationID(proposed: UUID, in database: OpaquePointer) throws -> UUID {
        var candidate = proposed
        for _ in 0..<8 {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, "SELECT 1 FROM discovered_library_image WHERE id = ?", -1, &statement, nil) == SQLITE_OK,
                  let statement else { throw currentSQLiteError(database, context: "check folder observation ID ownership", operation: .read) }
            let result: Int32
            if bind(candidate.uuidString, at: 1, to: statement) == SQLITE_OK { result = sqlite3_step(statement) }
            else { result = SQLITE_ERROR }
            sqlite3_finalize(statement)
            if result == SQLITE_DONE { return candidate }
            guard result == SQLITE_ROW else { throw currentSQLiteError(database, context: "read folder observation ID ownership", operation: .read) }
            candidate = UUID()
        }
        throw ServiceError.invalidConfiguration("A new folder observation identity could not be allocated safely.")
    }

    private func uniqueRenamedFolderObservation(
        _ image: PXECore.DiscoveredLibraryImage, generationID: UUID, in database: OpaquePointer
    ) throws -> PXECore.DiscoveredLibraryImage? {
        guard let identity = folderFilesystemIdentity(image) else { return nil }
        var statement: OpaquePointer?
        let sql = """
            SELECT \(Self.discoveredImageProjection) \(Self.discoveredImageIdentityJoin)
            WHERE observation.source_id = ? AND observation.file_resource_identifier = ? AND observation.volume_identifier = ?
              AND NOT EXISTS (SELECT 1 FROM library_source_scan_item AS staged WHERE staged.generation_id = ? AND staged.relative_path = observation.relative_path COLLATE NOCASE)
              AND (SELECT count(*) FROM library_source_scan_item WHERE generation_id = ? AND filesystem_identity_sha256 = ?) = 1
            LIMIT 2
            """
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw currentSQLiteError(database, context: "check renamed folder identity", operation: .read) }
        defer { sqlite3_finalize(statement) }
        guard bind(image.sourceID.uuidString, at: 1, to: statement) == SQLITE_OK && bind(image.fileResourceIdentifier, at: 2, to: statement) == SQLITE_OK &&
              bind(image.volumeIdentifier, at: 3, to: statement) == SQLITE_OK && bind(generationID.uuidString, at: 4, to: statement) == SQLITE_OK &&
              bind(generationID.uuidString, at: 5, to: statement) == SQLITE_OK && bind(identity, at: 6, to: statement) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind renamed folder identity", operation: .read)
        }
        let first = sqlite3_step(statement)
        if first == SQLITE_DONE { return nil }
        guard first == SQLITE_ROW else { throw currentSQLiteError(database, context: "read renamed folder identity", operation: .read) }
        let prior = try decodeDiscoveredImage(from: statement)
        switch sqlite3_step(statement) {
        case SQLITE_DONE: return prior
        case SQLITE_ROW: return nil // Ambiguous hard links never rebind automatically.
        default: throw currentSQLiteError(database, context: "finish renamed folder identity", operation: .read)
        }
    }


    public func commitLibrarySourceScan(_ result: PXECore.LibrarySourceScanResult) throws {
        try result.validateForPersistence()
        guard FileManager.default.fileExists(atPath: catalogURL.path) else {
            throw ServiceError.invalidConfiguration("The library source does not exist.")
        }
        try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }

            guard try librarySourceRevision(result.sourceID, in: database) == result.expectedSourceRevision else {
                throw ServiceError.invalidConfiguration(
                    "The library source changed while this scan was running. Refresh and scan again."
                )
            }
            guard result.expectedSourceRevision < UInt64(Int64.max) else {
                throw ServiceError.invalidConfiguration("The library source revision cannot advance further.")
            }
            let sourceSQL = """
                UPDATE library_source SET
                    updated_at = ?,
                    last_scan_attempted_at = ?,
                    last_scan_succeeded_at = CASE WHEN ? = 1 THEN ? ELSE last_scan_succeeded_at END,
                    availability = ?, error_code = ?, error_message = ?, bookmark_is_stale = ?,
                    revision = revision + 1
                WHERE id = ? AND revision = ?
                """
            var sourceStatement: OpaquePointer?
            guard sqlite3_prepare_v2(database, sourceSQL, -1, &sourceStatement, nil) == SQLITE_OK,
                  let sourceStatement else {
                throw currentSQLiteError(database, context: "prepare source scan state", operation: .write)
            }
            defer { sqlite3_finalize(sourceStatement) }
            let succeeded = result.outcome == .completed
            guard sqlite3_bind_double(sourceStatement, 1, result.completedAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_double(sourceStatement, 2, result.startedAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_int(sourceStatement, 3, succeeded ? 1 : 0) == SQLITE_OK,
                  bind(succeeded ? result.completedAt : nil, at: 4, to: sourceStatement) == SQLITE_OK,
                  sqlite3_bind_text(sourceStatement, 5, result.availability.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  bind(result.errorCode, at: 6, to: sourceStatement) == SQLITE_OK,
                  bind(result.errorMessage, at: 7, to: sourceStatement) == SQLITE_OK,
                  sqlite3_bind_int(sourceStatement, 8, result.bookmarkWasStale ? 1 : 0) == SQLITE_OK,
                  sqlite3_bind_text(sourceStatement, 9, result.sourceID.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_int64(sourceStatement, 10, Int64(result.expectedSourceRevision)) == SQLITE_OK,
                  sqlite3_step(sourceStatement) == SQLITE_DONE,
                  sqlite3_changes(database) == 1 else {
                throw currentSQLiteError(database, context: "record source scan state", operation: .write)
            }

            if succeeded {
                try markUnseenDiscoveredImagesMissing(
                    sourceID: result.sourceID,
                    missingSince: result.completedAt,
                    database: database
                )
                for image in result.images {
                    try reconcileDiscoveredImage(image, seenAt: result.completedAt, into: database)
                }
            } else if result.outcome == .failed {
                try markDiscoveredImagesUnavailable(
                    sourceID: result.sourceID,
                    availability: discoveryAvailability(for: result.availability),
                    database: database
                )
            }
            try execute("COMMIT", on: database, operation: .write)
            committed = true
        }
    }

    func librarySourceObservationReconciliationPreflight(
        _ request: PXECore.LibrarySourceObservationReconciliationRequest,
        commandID: UUID
    ) throws -> LibrarySourceObservationReconciliationPreflight {
        try request.validate()
        guard FileManager.default.fileExists(atPath: catalogURL.path) else {
            throw ServiceError.invalidConfiguration("The library source does not exist.")
        }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            var committed = false
            try execute("BEGIN", on: database, operation: .read)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .read) } }
            if let receipt = try sourceObservationReconciliationReceipt(
                commandID: commandID,
                in: database
            ) {
                try requireReceipt(receipt, matches: request)
                try execute("COMMIT", on: database, operation: .read)
                committed = true
                return .replay(.init(
                    result: receipt.result,
                    commitDecidedAt: receipt.commitDecidedAt
                ))
            }
            let source = try librarySourceForReconciliation(request.sourceID, in: database)
            guard source.revision == request.expectedSourceRevision else {
                throw ServiceError.invalidConfiguration(
                    "The library source changed before observation verification began. Refresh and try again."
                )
            }
            let observation = try discoveredImageForReconciliation(
                request.observationID,
                sourceID: request.sourceID,
                in: database
            )
            try requireReconcileable(source: source, observation: observation)
            try requireAdmissionEvidence(request, matches: observation)
            let preflight = LibrarySourceObservationReconciliationPreflight.verify(
                source: source,
                observation: observation,
                observationFingerprintSHA256: observation.observationFingerprintSHA256
            )
            try execute("COMMIT", on: database, operation: .read)
            committed = true
            return preflight
        }
    }

    func commitLibrarySourceObservationReconciliation(
        _ request: PXECore.LibrarySourceObservationReconciliationRequest,
        commandID: UUID,
        observationFingerprintSHA256: String,
        contentSHA256: String?,
        verifiedByteCount: Int64,
        verifiedAt: Date,
        classification: ISOClassification = ISOClassification(family: .unknown, displayName: ""),
        deadline: Date = .distantFuture,
        precommitValidation: @Sendable () throws -> Void = {},
        commitDecisionClock: @Sendable () -> Date = Date.init
    ) throws -> LibrarySourceObservationReconciliationReplay {
        try request.validate()
        guard Self.isLowercaseSHA256(observationFingerprintSHA256),
              contentSHA256 == nil || Self.isLowercaseSHA256(contentSHA256!),
              verifiedByteCount > 0,
              verifiedAt.timeIntervalSinceReferenceDate.isFinite,
              deadline.timeIntervalSinceReferenceDate.isFinite else {
            throw ServiceError.invalidConfiguration(
                "The verified source-observation evidence is invalid."
            )
        }
        // A missing content digest is only legal on the metadata-fast path.
        guard contentSHA256 != nil || request.preferMetadataVerification else {
            throw ServiceError.invalidConfiguration(
                "The verified source-observation evidence is invalid."
            )
        }
        guard FileManager.default.fileExists(atPath: catalogURL.path) else {
            throw ServiceError.invalidConfiguration("The library source does not exist.")
        }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            guard Date() <= deadline else { throw DaemonXPCContractError.deadlineExceeded }

            if let receipt = try sourceObservationReconciliationReceipt(
                commandID: commandID,
                in: database
            ) {
                try requireReceipt(receipt, matches: request)
                try execute("COMMIT", on: database, operation: .write)
                committed = true
                return .init(
                    result: receipt.result,
                    commitDecidedAt: receipt.commitDecidedAt
                )
            }

            let source = try librarySourceForReconciliation(request.sourceID, in: database)
            let observation = try discoveredImageForReconciliation(
                request.observationID,
                sourceID: request.sourceID,
                in: database
            )
            try requireReconcileable(source: source, observation: observation)
            try requireAdmissionEvidence(request, matches: observation)
            guard observation.observationFingerprintSHA256 == observationFingerprintSHA256,
                  observation.byteCount == verifiedByteCount else {
                throw ServiceError.invalidConfiguration(
                    "The discovered ISO changed while its bytes were being verified. Scan and try again."
                )
            }

            guard source.revision == request.expectedSourceRevision else {
                throw ServiceError.invalidConfiguration(
                    "The library source changed before observation reconciliation was committed."
                )
            }

            let contentMatch = contentSHA256.flatMap {
                try? matchingCanonicalImageID(
                    contentSHA256: $0,
                    byteCount: verifiedByteCount,
                    in: database
                )
            }
            var canonicalImageID: UUID? = contentMatch
            let disposition: PXECore.LibrarySourceObservationReconciliationDisposition
            let imageLocationID: UUID?
            if request.intent == .verifyOnly,
               let contentSHA256,
               let pendingIdentity = observation.identity,
               pendingIdentity.state == .pendingVerification,
               let pendingImageID = pendingIdentity.canonicalImageID {
                // The metadata-fast card upgrades in place with the exact
                // digest and the mounted-evidence classification; when the
                // bytes already match another canonical image, the pending
                // card folds into it instead of duplicating.
                let upgrade = try upgradePendingReferencedImage(
                    pendingImageID: pendingImageID,
                    observation: observation,
                    source: source,
                    request: request,
                    contentSHA256: contentSHA256,
                    verifiedByteCount: verifiedByteCount,
                    verifiedAt: verifiedAt,
                    classification: classification,
                    matchingImageID: contentMatch,
                    in: database
                )
                canonicalImageID = upgrade.canonicalImageID
                imageLocationID = upgrade.imageLocationID
                disposition = upgrade.disposition
                try persistObservationIdentity(
                    observationID: observation.id,
                    state: .attached,
                    observationFingerprintSHA256: observationFingerprintSHA256,
                    contentSHA256: contentSHA256,
                    verifiedByteCount: verifiedByteCount,
                    verifiedAt: verifiedAt,
                    canonicalImageID: upgrade.canonicalImageID,
                    imageLocationID: upgrade.imageLocationID,
                    in: database
                )
            } else if let canonicalImageID {
                let locationID = try attachOrReuseReconciledLocation(
                    observation: observation,
                    source: source,
                    canonicalImageID: canonicalImageID,
                    request: request,
                    verifiedAt: verifiedAt,
                    in: database
                )
                try persistObservationIdentity(
                    observationID: observation.id,
                    state: contentSHA256 == nil ? .pendingVerification : .attached,
                    observationFingerprintSHA256: observationFingerprintSHA256,
                    contentSHA256: contentSHA256,
                    verifiedByteCount: verifiedByteCount,
                    verifiedAt: verifiedAt,
                    canonicalImageID: canonicalImageID,
                    imageLocationID: locationID,
                    in: database
                )
                disposition = .attached
                imageLocationID = locationID
            } else if request.intent == .verifyOnly {
                try persistObservationIdentity(
                    observationID: observation.id,
                    state: .verifiedUnmatched,
                    observationFingerprintSHA256: observationFingerprintSHA256,
                    contentSHA256: contentSHA256,
                    verifiedByteCount: verifiedByteCount,
                    verifiedAt: verifiedAt,
                    canonicalImageID: nil,
                    imageLocationID: nil,
                    in: database
                )
                disposition = .verifiedUnmatched
                imageLocationID = nil
            } else {
                let admitted = try insertReferencedCanonicalImage(
                    observation: observation,
                    source: source,
                    request: request,
                    contentSHA256: contentSHA256,
                    verifiedByteCount: verifiedByteCount,
                    verifiedAt: verifiedAt,
                    classification: classification,
                    in: database
                )
                canonicalImageID = admitted.canonicalImageID
                try persistObservationIdentity(
                    observationID: observation.id,
                    state: contentSHA256 == nil ? .pendingVerification : .attached,
                    observationFingerprintSHA256: observationFingerprintSHA256,
                    contentSHA256: contentSHA256,
                    verifiedByteCount: verifiedByteCount,
                    verifiedAt: verifiedAt,
                    canonicalImageID: admitted.canonicalImageID,
                    imageLocationID: admitted.locationID,
                    in: database
                )
                disposition = .admittedReferenced
                imageLocationID = admitted.locationID
            }

            let sourceRevision = try advanceLibrarySourceRevision(
                request.sourceID,
                expectedRevision: request.expectedSourceRevision,
                updatedAt: verifiedAt,
                in: database
            )
            let catalogRevision = try bumpCatalogRevision(in: database)
            let result = PXECore.LibrarySourceObservationReconciliationResult(
                commandID: commandID,
                sourceID: request.sourceID,
                observationID: request.observationID,
                sourceRevision: sourceRevision,
                observationFingerprintSHA256: observationFingerprintSHA256,
                contentSHA256: contentSHA256,
                verifiedByteCount: verifiedByteCount,
                verifiedAt: verifiedAt,
                disposition: disposition,
                canonicalImageID: canonicalImageID,
                imageLocationID: imageLocationID,
                catalogRevision: catalogRevision
            )
            try result.validate(commandID: commandID, for: request)
            try Task.checkCancellation()
            try precommitValidation()
            try Task.checkCancellation()
            let commitDecidedAt = commitDecisionClock()
            guard commitDecidedAt.timeIntervalSinceReferenceDate.isFinite else {
                throw ServiceError.invalidConfiguration(
                    "The source-observation commit decision time is invalid."
                )
            }
            guard commitDecidedAt <= deadline else {
                throw DaemonXPCContractError.deadlineExceeded
            }
            try persistSourceObservationReconciliationReceipt(
                request: request,
                result: result,
                commitDecidedAt: commitDecidedAt,
                in: database
            )
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return .init(result: result, commitDecidedAt: commitDecidedAt)
        }
    }

    public func listDiscoveredLibraryImages(
        sourceID: UUID? = nil,
        limit: Int = 512
    ) throws -> [PXECore.DiscoveredLibraryImage] {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return [] }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            return try readDiscoveredImages(sourceID: sourceID, limit: limit, from: database)
        }
    }

    // MARK: - Trusted recipe packs

    public func listLocalRecipeTrust() throws -> LocalRecipeTrustListing {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return .init() }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            return try readLocalRecipeTrustListing(from: database)
        }
    }

    /// Only an explicit approval request can create a scope. Reproduction and
    /// signature validation run against revisions read under the writer lock.
    public func approveLocalRecipeTrust(
        _ request: LocalRecipeTrustApprovalRequest,
        context: RecipePackVerificationContext,
        commandID: UUID = UUID(), approvedAt: Date = Date()
    ) throws -> LocalRecipeTrustMutationResult {
        try request.validate()
        guard commandID != Self.nilUUID, approvedAt.timeIntervalSince1970.isFinite,
              FileManager.default.fileExists(atPath: catalogURL.path) else {
            throw LocalRecipeTrustError.invalidApproval
        }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            let current = try readLocalRecipeTrustListing(from: database)
            let packs = try readRecipePackListing(from: database)
            let approval = try LocalRecipeTrustValidation.approval(for: request,
                currentRecipePacks: packs, currentTrust: current,
                context: context, approvedAt: approvedAt)
            let archive = request.signedCandidate.archive
            let manifest = try RecipePackCanonicalizer.decode(archive.canonicalManifest)
            var alreadyApproved = false
            for retained in current.approvals where !retained.isRevoked {
                if try retained.matches(archive, manifest: manifest),
                   retained.publicKey == approval.publicKey {
                    alreadyApproved = true
                    break
                }
            }
            if !alreadyApproved {
                guard current.approvals.count < 1_024 else { throw LocalRecipeTrustError.capacityExceeded }
                try insertLocalRecipeTrustApproval(approval, in: database)
                try advanceLocalRecipeTrustRevision(from: current.revision, in: database)
            }
            try Task.checkCancellation()
            let listing = try readLocalRecipeTrustListing(from: database)
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return .init(listing: listing)
        }
    }

    public func revokeLocalRecipeTrust(
        _ request: LocalRecipeTrustRevocationRequest,
        commandID: UUID = UUID(), revokedAt: Date = Date()
    ) throws -> LocalRecipeTrustMutationResult {
        try request.validate()
        guard commandID != Self.nilUUID, revokedAt.timeIntervalSince1970.isFinite,
              FileManager.default.fileExists(atPath: catalogURL.path) else {
            throw LocalRecipeTrustError.invalidApproval
        }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            let current = try readLocalRecipeTrustListing(from: database)
            guard current.revision == request.expectedTrustRevision,
                  try recipePackRevision(in: database) == request.expectedRecipePackRevision else {
                throw LocalRecipeTrustError.staleReview
            }
            guard let approval = current.approvals.first(where: { $0.id == request.approvalID }) else {
                throw LocalRecipeTrustError.invalidApproval
            }
            if !approval.isRevoked {
                guard revokedAt >= approval.approvedAt else { throw LocalRecipeTrustError.invalidApproval }
                try executeBound("UPDATE local_recipe_trust_approval SET revoked_at = ? WHERE id = ? AND revoked_at IS NULL",
                    on: database, context: "revoke an exact local recipe approval") { statement in
                    bind(revokedAt, at: 1, to: statement) == SQLITE_OK
                        && bind(approval.id.uuidString, at: 2, to: statement) == SQLITE_OK
                }
                guard sqlite3_changes(database) == 1 else { throw LocalRecipeTrustError.staleReview }
                try advanceLocalRecipeTrustRevision(from: current.revision, in: database)
            }
            try Task.checkCancellation()
            let listing = try readLocalRecipeTrustListing(from: database)
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return .init(listing: listing)
        }
    }

    func reapproveLocalRecipeTrust(
        _ request: LocalRecipeTrustReapprovalRequest,
        authority: LocalRecipeArchiveAuthority,
        commandID: UUID = UUID(), approvedAt: Date = Date()
    ) throws -> LocalRecipeTrustMutationResult {
        try request.validate()
        guard commandID != Self.nilUUID, FileManager.default.fileExists(atPath: catalogURL.path) else {
            throw LocalRecipeTrustError.invalidApproval
        }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            let current = try readLocalRecipeTrustListing(from: database)
            guard authority.trustRevision == current.revision else { throw LocalRecipeTrustError.staleReview }
            let packs = try readRecipePackListing(from: database)
            let approval = try LocalRecipeTrustValidation.reapproval(request, archive: authority.archive,
                currentRecipePacks: packs, currentTrust: current,
                context: authority.context, approvedAt: approvedAt)
            let stored = try readStoredRecipePackManifest(packID: approval.packID, version: approval.version, from: database)
            guard stored.manifestSHA256 == approval.manifestSHA256,
                  try RecipePackCanonicalizer.encode(stored.manifest) == authority.archive.canonicalManifest else {
                throw LocalRecipeTrustError.staleReview
            }
            let alreadyApproved = current.approvals.contains {
                !$0.isRevoked && $0.pack == approval.pack && $0.archiveSHA256 == approval.archiveSHA256
                    && $0.publicKeyFingerprintSHA256 == approval.publicKeyFingerprintSHA256
            }
            if !alreadyApproved {
                guard current.approvals.count < 1_024 else { throw LocalRecipeTrustError.capacityExceeded }
                try insertLocalRecipeTrustApproval(approval, in: database)
                try advanceLocalRecipeTrustRevision(from: current.revision, in: database)
            }
            try Task.checkCancellation()
            try authority.revalidate()
            try Task.checkCancellation()
            let listing = try readLocalRecipeTrustListing(from: database)
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return .init(listing: listing)
        }
    }

    private func insertLocalRecipeTrustApproval(_ approval: LocalRecipeTrustApproval,
                                               in database: OpaquePointer) throws {
        try approval.validate()
        let sql = """
            INSERT INTO local_recipe_trust_approval(id, pack_id, version, manifest_sha256, archive_sha256,
                publisher_id, key_id, public_key, public_key_fingerprint_sha256, approved_at, revoked_at)
            VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL)
            """
        try executeBound(sql, on: database, context: "approve an exact local recipe archive") { statement in
            bind(approval.id.uuidString, at: 1, to: statement) == SQLITE_OK
                && bind(approval.packID, at: 2, to: statement) == SQLITE_OK
                && bind(approval.version.description, at: 3, to: statement) == SQLITE_OK
                && bind(approval.manifestSHA256, at: 4, to: statement) == SQLITE_OK
                && bind(approval.archiveSHA256, at: 5, to: statement) == SQLITE_OK
                && bind(approval.publisherID, at: 6, to: statement) == SQLITE_OK
                && bind(approval.keyID, at: 7, to: statement) == SQLITE_OK
                && bind(approval.publicKey, at: 8, to: statement) == SQLITE_OK
                && bind(approval.publicKeyFingerprintSHA256, at: 9, to: statement) == SQLITE_OK
                && bind(approval.approvedAt, at: 10, to: statement) == SQLITE_OK
        }
    }

    private func executeBound(_ sql: String, on database: OpaquePointer, context: String,
                              binding: (OpaquePointer) -> Bool) throws {
        try prepareBindStep(sql, binding: binding, context: context, in: database)
    }

    private func readLocalRecipeTrustListing(from database: OpaquePointer) throws -> LocalRecipeTrustListing {
        var state: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT singleton, revision FROM local_recipe_trust_state", -1, &state, nil) == SQLITE_OK,
              let state else { throw currentSQLiteError(database, context: "read local recipe trust revision", operation: .read) }
        defer { sqlite3_finalize(state) }
        guard sqlite3_step(state) == SQLITE_ROW, sqlite3_column_int64(state, 0) == 1,
              sqlite3_column_type(state, 1) == SQLITE_INTEGER,
              sqlite3_column_int64(state, 1) >= 0 else {
            throw ServiceError.catalogCorrupt("The local recipe trust revision is invalid.")
        }
        let revision = UInt64(sqlite3_column_int64(state, 1))
        guard sqlite3_step(state) == SQLITE_DONE else {
            throw ServiceError.catalogCorrupt("The local recipe trust revision is duplicated.")
        }
        let sql = """
            SELECT id, pack_id, version, manifest_sha256, archive_sha256, publisher_id, key_id,
                public_key, public_key_fingerprint_sha256, approved_at, revoked_at
            FROM local_recipe_trust_approval ORDER BY approved_at, id
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "read local recipe approvals", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        var approvals: [LocalRecipeTrustApproval] = []
        try readRows(from: statement, database: database, context: "read local recipe approvals") {
            guard approvals.count < 1_024,
                  [0, 1, 2, 3, 4, 5, 6, 8].allSatisfy({ sqlite3_column_type(statement, Int32($0)) == SQLITE_TEXT }),
                  let idText = text(at: 0, from: statement), let id = UUID(uuidString: idText),
                  idText == id.uuidString,
                  let packID = text(at: 1, from: statement), let versionText = text(at: 2, from: statement),
                  let version = SemanticVersion(versionText), let manifestSHA = text(at: 3, from: statement),
                  let archiveSHA = text(at: 4, from: statement), let publisher = text(at: 5, from: statement),
                  let keyID = text(at: 6, from: statement),
                  sqlite3_column_type(statement, 7) == SQLITE_BLOB, sqlite3_column_bytes(statement, 7) == 32,
                  let publicKey = data(at: 7, from: statement), let fingerprint = text(at: 8, from: statement),
                  [SQLITE_INTEGER, SQLITE_FLOAT].contains(sqlite3_column_type(statement, 9)),
                  let approvedAt = date(at: 9, from: statement) else {
                throw ServiceError.catalogCorrupt("A local recipe approval row is invalid.")
            }
            let revokedAt = date(at: 10, from: statement)
            guard sqlite3_column_type(statement, 10) == SQLITE_NULL
                    || ([SQLITE_INTEGER, SQLITE_FLOAT].contains(sqlite3_column_type(statement, 10)) && revokedAt != nil) else {
                throw ServiceError.catalogCorrupt("A local recipe revocation date is invalid.")
            }
            let approval = LocalRecipeTrustApproval(id: id, pack: .init(packID: packID, version: version),
                manifestSHA256: manifestSHA, archiveSHA256: archiveSHA, publisherID: publisher,
                keyID: keyID, publicKey: publicKey, approvedAt: approvedAt, revokedAt: revokedAt)
            do {
                try approval.validate()
                guard approval.publicKeyFingerprintSHA256 == fingerprint else { throw LocalRecipeTrustError.invalidApproval }
            } catch { throw ServiceError.catalogCorrupt("A persisted local recipe approval has invalid scope or identity.") }
            approvals.append(approval)
        }
        let result = LocalRecipeTrustListing(revision: revision, approvals: approvals)
        do { try result.validate() }
        catch { throw ServiceError.catalogCorrupt("The local recipe approval history is invalid.") }
        return result
    }

    private func advanceLocalRecipeTrustRevision(from current: UInt64, in database: OpaquePointer) throws {
        guard current < UInt64(Int64.max) else { throw LocalRecipeTrustError.staleReview }
        try executeBound("UPDATE local_recipe_trust_state SET revision = ? WHERE singleton = 1 AND revision = ?",
            on: database, context: "advance local recipe trust revision") { statement in
            sqlite3_bind_int64(statement, 1, Int64(current + 1)) == SQLITE_OK
                && sqlite3_bind_int64(statement, 2, Int64(current)) == SQLITE_OK
        }
        guard sqlite3_changes(database) == 1 else { throw LocalRecipeTrustError.staleReview }
    }

    public func validateActiveLocalRecipeUse(_ authority: LocalRecipeArchiveAuthority,
                                            expectedRecipePackRevision: UInt64) throws {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { throw LocalRecipeTrustError.staleReview }
        try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            var committed = false
            try execute("BEGIN DEFERRED", on: database, operation: .read)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .read) } }
            try requireRecipePackRevision(expectedRecipePackRevision, in: database)
            let manifest = try RecipePackCanonicalizer.decode(authority.archive.canonicalManifest)
            guard let active = try recipePackTarget(state: .active, in: database),
                  active.packID == manifest.packID, active.version == manifest.version else {
                throw LocalRecipeTrustError.staleReview
            }
            try requireLocalRecipeArchive(authority, packID: manifest.packID, version: manifest.version,
                                          requireInstalled: true, in: database)
            try Task.checkCancellation()
            try authority.revalidate()
            try execute("COMMIT", on: database, operation: .read)
            committed = true
        }
    }

    private func requireLocalRecipeArchive(_ authority: LocalRecipeArchiveAuthority?,
                                          packID: String, version: SemanticVersion,
                                          requireInstalled: Bool,
                                          in database: OpaquePointer) throws {
        guard LocalRecipePackScope.isLocal(packID) else { return }
        guard let authority else { throw LocalRecipeTrustError.approvalRequired }
        let trust = try readLocalRecipeTrustListing(from: database)
        guard trust.revision == authority.trustRevision else { throw LocalRecipeTrustError.staleReview }
        let verified = try LocalRecipeTrustValidation.approved(authority.archive,
            currentTrust: trust, context: authority.context)
        guard verified.manifest.packID == packID, verified.manifest.version == version else {
            throw LocalRecipeTrustError.staleReview
        }
        if requireInstalled {
            let stored = try readStoredRecipePackManifest(packID: packID, version: version, from: database)
            guard stored.manifest == verified.manifest, stored.manifestSHA256 == verified.manifestSHA256 else {
                throw LocalRecipeTrustError.staleReview
            }
        }
        try Task.checkCancellation()
        try authority.revalidate()
        try Task.checkCancellation()
    }

    public func listRecipePacks() throws -> RecipePackListing {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return RecipePackListing() }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            return try readRecipePackListing(from: database)
        }
    }

    public func activeRecipePackManifest() throws -> (manifest: RecipePackManifest, manifestSHA256: String)? {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return nil }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            guard let target = try recipePackTarget(state: .active, in: database) else { return nil }
            return try readStoredRecipePackManifest(
                packID: target.packID,
                version: target.version,
                from: database
            )
        }
    }

    @discardableResult
    public func installRecipePack(
        _ pack: VerifiedRecipePack,
        activateAfterInstall: Bool,
        expectedRevision: UInt64,
        commandID: UUID = UUID(),
        installedAt: Date = Date(),
        localTrustAuthority: LocalRecipeArchiveAuthority? = nil
    ) throws -> RecipePackMutationResult {
        guard expectedRevision <= UInt64(Int64.max),
              installedAt.timeIntervalSince1970.isFinite else {
            throw ServiceError.invalidConfiguration("The recipe-pack install request is invalid.")
        }
        guard RecipePackVerifier.sha256(pack.canonicalManifest) == pack.manifestSHA256,
              try RecipePackCanonicalizer.decode(pack.canonicalManifest) == pack.manifest,
              try RecipePackCanonicalizer.encode(pack.manifest) == pack.canonicalManifest else {
            throw ServiceError.invalidConfiguration("Only a verified canonical recipe pack can be installed.")
        }
        try prepareForRelationalMutation()
        return try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            try requireRecipePackRevision(expectedRevision, in: database)
            try requireLocalRecipeArchive(localTrustAuthority, packID: pack.manifest.packID,
                version: pack.manifest.version, requireInstalled: false, in: database)
            if LocalRecipePackScope.isLocal(pack.manifest.packID) {
                guard let localTrustAuthority,
                      localTrustAuthority.archive.canonicalManifest == pack.canonicalManifest,
                      localTrustAuthority.archive.manifestSHA256 == pack.manifestSHA256,
                      localTrustAuthority.archive.signatureAlgorithm == pack.signatureAlgorithm,
                      localTrustAuthority.archive.keyID == pack.keyID,
                      localTrustAuthority.archive.signature == pack.signature,
                      localTrustAuthority.archive.assets == pack.assets else { throw LocalRecipeTrustError.staleReview }
            }

            var changed = false
            if let existingDigest = try recipePackDigest(
                packID: pack.manifest.packID,
                version: pack.manifest.version,
                in: database
            ) {
                guard existingDigest == pack.manifestSHA256 else {
                    throw ServiceError.invalidConfiguration(
                        "Recipe-pack versions are immutable; this version already has different canonical bytes."
                    )
                }
            } else {
                try insertRecipePack(pack, installedAt: installedAt, into: database)
                changed = true
            }

            var demotedImageIDs: [UUID] = []
            if activateAfterInstall {
                let activation = try activateRecipePackVersion(
                    packID: pack.manifest.packID,
                    version: pack.manifest.version,
                    activatedAt: installedAt,
                    in: database
                )
                changed = changed || activation.changed
                demotedImageIDs = activation.demotedImageIDs
            }
            if changed { try advanceRecipePackRevision(in: database) }
            let listing = try readRecipePackListing(from: database)
            try Task.checkCancellation()
            try localTrustAuthority?.revalidate()
            try Task.checkCancellation()
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return RecipePackMutationResult(
                commandID: commandID,
                listing: listing,
                demotedImageIDs: demotedImageIDs
            )
        }
    }

    @discardableResult
    public func activateRecipePack(
        _ request: RecipePackActivationRequest,
        commandID: UUID = UUID(),
        activatedAt: Date = Date(),
        localTrustAuthority: LocalRecipeArchiveAuthority? = nil
    ) throws -> RecipePackMutationResult {
        try request.validate()
        guard activatedAt.timeIntervalSince1970.isFinite,
              FileManager.default.fileExists(atPath: catalogURL.path) else {
            throw ServiceError.invalidConfiguration("The recipe-pack activation target does not exist.")
        }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            try requireRecipePackRevision(request.expectedRevision, in: database)
            try requireLocalRecipeArchive(localTrustAuthority, packID: request.packID,
                version: request.version, requireInstalled: true, in: database)
            let activation = try activateRecipePackVersion(
                packID: request.packID,
                version: request.version,
                activatedAt: activatedAt,
                in: database
            )
            if activation.changed { try advanceRecipePackRevision(in: database) }
            let listing = try readRecipePackListing(from: database)
            try Task.checkCancellation()
            try localTrustAuthority?.revalidate()
            try Task.checkCancellation()
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return RecipePackMutationResult(
                commandID: commandID,
                listing: listing,
                demotedImageIDs: activation.demotedImageIDs
            )
        }
    }

    @discardableResult
    public func rollbackRecipePack(
        _ request: RecipePackRollbackRequest,
        commandID: UUID = UUID(),
        activatedAt: Date = Date(),
        localTrustAuthority: LocalRecipeArchiveAuthority? = nil
    ) throws -> RecipePackMutationResult {
        try request.validate()
        guard activatedAt.timeIntervalSince1970.isFinite,
              FileManager.default.fileExists(atPath: catalogURL.path) else {
            throw ServiceError.invalidConfiguration("No previous recipe pack is available for rollback.")
        }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            try requireRecipePackRevision(request.expectedRevision, in: database)
            guard let active = try recipePackTarget(state: .active, in: database),
                  let previous = try recipePackTarget(state: .previous, in: database) else {
                throw ServiceError.invalidConfiguration("No previous recipe pack is available for rollback.")
            }
            try requireLocalRecipeArchive(localTrustAuthority, packID: previous.packID,
                version: previous.version, requireInstalled: true, in: database)
            let stored = try readStoredRecipePackManifest(
                packID: previous.packID,
                version: previous.version,
                from: database
            )
            try setRecipePackState(packID: previous.packID, version: previous.version, state: .installed, at: nil, in: database)
            try setRecipePackState(packID: active.packID, version: active.version, state: .previous, at: nil, in: database)
            try setRecipePackState(
                packID: previous.packID,
                version: previous.version,
                state: .active,
                at: activatedAt,
                in: database
            )
            let demoted = try projectActiveRecipes(
                stored.manifest.recipes,
                packID: stored.manifest.packID,
                packVersion: previous.version,
                manifestSHA256: stored.manifestSHA256,
                provenance: stored.manifest.provenance,
                at: activatedAt,
                in: database
            )
            try advanceRecipePackRevision(in: database)
            let listing = try readRecipePackListing(from: database)
            try Task.checkCancellation()
            try localTrustAuthority?.revalidate()
            try Task.checkCancellation()
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return RecipePackMutationResult(commandID: commandID, listing: listing, demotedImageIDs: demoted)
        }
    }

    @discardableResult
    public func removeRecipePack(
        _ request: RecipePackRemovalRequest,
        commandID: UUID = UUID()
    ) throws -> RecipePackMutationResult {
        try request.validate()
        guard FileManager.default.fileExists(atPath: catalogURL.path) else {
            throw ServiceError.invalidConfiguration("The recipe-pack version does not exist.")
        }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            try requireRecipePackRevision(request.expectedRevision, in: database)
            guard let state = try recipePackState(
                packID: request.packID,
                version: request.version,
                in: database
            ) else {
                throw ServiceError.invalidConfiguration("The recipe-pack version does not exist.")
            }
            guard state == .installed else {
                throw ServiceError.invalidConfiguration(
                    state == .active
                        ? "The active recipe pack cannot be removed. Activate another verified version first."
                        : "The rollback recipe pack cannot be removed. Activate another verified version first."
                )
            }
            var referenceStatement: OpaquePointer?
            let referenceSQL = """
                SELECT COUNT(*) FROM canonical_image
                WHERE recipe_pack_id = ? AND recipe_pack_version = ?
                """
            guard sqlite3_prepare_v2(database, referenceSQL, -1, &referenceStatement, nil) == SQLITE_OK,
                  let referenceStatement,
                  bind(request.packID, at: 1, to: referenceStatement) == SQLITE_OK,
                  bind(request.version.description, at: 2, to: referenceStatement) == SQLITE_OK,
                  sqlite3_step(referenceStatement) == SQLITE_ROW else {
                if let referenceStatement { sqlite3_finalize(referenceStatement) }
                throw currentSQLiteError(database, context: "inspect recipe-pack image references", operation: .read)
            }
            let referenceCount = sqlite3_column_int64(referenceStatement, 0)
            guard sqlite3_step(referenceStatement) == SQLITE_DONE else {
                sqlite3_finalize(referenceStatement)
                throw currentSQLiteError(database, context: "finish recipe-pack image references", operation: .read)
            }
            sqlite3_finalize(referenceStatement)
            guard referenceCount == 0 else {
                throw ServiceError.invalidConfiguration(
                    "The recipe pack is still referenced by \(referenceCount) catalog image(s). Revalidate those images before removal."
                )
            }
            var automationStatement: OpaquePointer?
            let automationSQL = """
                SELECT COUNT(*) FROM boot_profile
                WHERE automation_pack_id = ? AND automation_pack_version = ?
                """
            guard sqlite3_prepare_v2(database, automationSQL, -1, &automationStatement, nil) == SQLITE_OK,
                  let automationStatement,
                  bind(request.packID, at: 1, to: automationStatement) == SQLITE_OK,
                  bind(request.version.description, at: 2, to: automationStatement) == SQLITE_OK,
                  sqlite3_step(automationStatement) == SQLITE_ROW else {
                if let automationStatement { sqlite3_finalize(automationStatement) }
                throw currentSQLiteError(
                    database,
                    context: "inspect recipe-pack automated-install references",
                    operation: .read
                )
            }
            let automationReferenceCount = sqlite3_column_int64(automationStatement, 0)
            guard sqlite3_step(automationStatement) == SQLITE_DONE else {
                sqlite3_finalize(automationStatement)
                throw currentSQLiteError(
                    database,
                    context: "finish recipe-pack automated-install references",
                    operation: .read
                )
            }
            sqlite3_finalize(automationStatement)
            guard automationReferenceCount == 0 else {
                throw ServiceError.invalidConfiguration(
                    "The recipe pack is still referenced by \(automationReferenceCount) automated-install profile(s). Remove those references before removal."
                )
            }
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(
                database,
                "DELETE FROM recipe_pack WHERE pack_id = ? AND version = ?",
                -1,
                &statement,
                nil
            ) == SQLITE_OK, let statement,
                  bind(request.packID, at: 1, to: statement) == SQLITE_OK,
                  bind(request.version.description, at: 2, to: statement) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE,
                  sqlite3_changes(database) == 1 else {
                if let statement { sqlite3_finalize(statement) }
                throw currentSQLiteError(database, context: "remove a recipe pack", operation: .write)
            }
            sqlite3_finalize(statement)
            try advanceRecipePackRevision(in: database)
            let listing = try readRecipePackListing(from: database)
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            return RecipePackMutationResult(commandID: commandID, listing: listing)
        }
    }

    private func readRecipePackListing(from database: OpaquePointer) throws -> RecipePackListing {
        let revision = try recipePackRevision(in: database)
        let sql = """
            SELECT pack_id, version, manifest_sha256, publisher_id, provenance,
                   trust_policy, signature_algorithm, key_id, lifecycle_state,
                   recipe_count, asset_count, asset_bytes, release_notes, installed_at, activated_at
            FROM recipe_pack
            ORDER BY CASE lifecycle_state WHEN 'active' THEN 0 WHEN 'previous' THEN 1 ELSE 2 END,
                     installed_at DESC, pack_id, version
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "read recipe packs", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        var records: [RecipePackRecord] = []
        try readRows(from: statement, database: database, context: "read recipe packs") {
            guard records.count < 1_024,
                  let packID = text(at: 0, from: statement),
                  let versionText = text(at: 1, from: statement),
                  let version = SemanticVersion(versionText),
                  let digest = text(at: 2, from: statement),
                  let publisherID = text(at: 3, from: statement),
                  let provenance = text(at: 4, from: statement),
                  let trustText = text(at: 5, from: statement),
                  let trust = RecipePackTrustPolicy(rawValue: trustText),
                  let signatureText = text(at: 6, from: statement),
                  let signature = RecipePackSignatureAlgorithm(rawValue: signatureText),
                  let keyID = text(at: 7, from: statement),
                  let stateText = text(at: 8, from: statement),
                  let state = RecipePackLifecycleState(rawValue: stateText) else {
                throw ServiceError.catalogCorrupt("A recipe-pack record is invalid.")
            }
            let recipeCount = Int(sqlite3_column_int64(statement, 9))
            let assetCount = Int(sqlite3_column_int64(statement, 10))
            let assetBytes = sqlite3_column_int64(statement, 11)
            guard let releaseNotes = text(at: 12, from: statement),
                  recipeCount > 0, assetCount >= 0, assetBytes >= 0 else {
                throw ServiceError.catalogCorrupt("Recipe-pack counts or release notes are invalid.")
            }
            records.append(RecipePackRecord(
                packID: packID,
                version: version,
                manifestSHA256: digest,
                publisherID: publisherID,
                provenance: provenance,
                trustPolicy: trust,
                signatureAlgorithm: signature,
                keyID: keyID,
                state: state,
                recipeCount: recipeCount,
                supportAssetCount: assetCount,
                supportAssetBytes: assetBytes,
                releaseNotes: releaseNotes,
                installedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 13)),
                activatedAt: date(at: 14, from: statement)
            ))
        }
        let listing = RecipePackListing(revision: revision, records: records)
        do { try listing.validate() }
        catch { throw ServiceError.catalogCorrupt("Stored recipe-pack lifecycle state is invalid: \(error)") }
        return listing
    }

    private func insertRecipePack(
        _ pack: VerifiedRecipePack,
        installedAt: Date,
        into database: OpaquePointer
    ) throws {
        let assetBytes = pack.assets.reduce(Int64(0)) { $0 + Int64($1.data.count) }
        let sql = """
            INSERT INTO recipe_pack(
                pack_id, version, manifest_sha256, publisher_id, provenance, trust_policy,
                signature_algorithm, key_id, lifecycle_state, manifest_json, recipe_count,
                asset_count, asset_bytes, release_notes, installed_at, activated_at
            ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, 'installed', ?, ?, ?, ?, ?, ?, NULL)
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare a recipe-pack install", operation: .write)
        }
        defer { sqlite3_finalize(statement) }
        guard bind(pack.manifest.packID, at: 1, to: statement) == SQLITE_OK,
              bind(pack.manifest.version.description, at: 2, to: statement) == SQLITE_OK,
              bind(pack.manifestSHA256, at: 3, to: statement) == SQLITE_OK,
              bind(pack.manifest.publisherID, at: 4, to: statement) == SQLITE_OK,
              bind(pack.manifest.provenance, at: 5, to: statement) == SQLITE_OK,
              bind(pack.manifest.trustPolicy.rawValue, at: 6, to: statement) == SQLITE_OK,
              bind(pack.signatureAlgorithm.rawValue, at: 7, to: statement) == SQLITE_OK,
              bind(pack.keyID, at: 8, to: statement) == SQLITE_OK,
              bind(pack.canonicalManifest, at: 9, to: statement) == SQLITE_OK,
              bind(Int64(pack.manifest.recipes.count), at: 10, to: statement) == SQLITE_OK,
              bind(Int64(pack.assets.count), at: 11, to: statement) == SQLITE_OK,
              bind(assetBytes, at: 12, to: statement) == SQLITE_OK,
              bind(pack.manifest.releaseNotes, at: 13, to: statement) == SQLITE_OK,
              bind(installedAt, at: 14, to: statement) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "install a recipe pack", operation: .write)
        }

        let assetSQL = """
            INSERT INTO recipe_pack_asset(pack_id, version, relative_path, byte_count, sha256)
            VALUES(?, ?, ?, ?, ?)
            """
        for descriptor in pack.manifest.supportAssets {
            var assetStatement: OpaquePointer?
            guard sqlite3_prepare_v2(database, assetSQL, -1, &assetStatement, nil) == SQLITE_OK,
                  let assetStatement else {
                throw currentSQLiteError(database, context: "prepare recipe-pack asset metadata", operation: .write)
            }
            defer { sqlite3_finalize(assetStatement) }
            guard bind(pack.manifest.packID, at: 1, to: assetStatement) == SQLITE_OK,
                  bind(pack.manifest.version.description, at: 2, to: assetStatement) == SQLITE_OK,
                  bind(descriptor.relativePath.rawValue, at: 3, to: assetStatement) == SQLITE_OK,
                  bind(descriptor.byteCount, at: 4, to: assetStatement) == SQLITE_OK,
                  bind(descriptor.sha256, at: 5, to: assetStatement) == SQLITE_OK,
                  sqlite3_step(assetStatement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "write recipe-pack asset metadata", operation: .write)
            }
        }
    }

    private func activateRecipePackVersion(
        packID: String,
        version: SemanticVersion,
        activatedAt: Date,
        in database: OpaquePointer
    ) throws -> (changed: Bool, demotedImageIDs: [UUID]) {
        let targetState = try recipePackState(packID: packID, version: version, in: database)
        guard targetState != nil else {
            throw ServiceError.invalidConfiguration("The recipe-pack activation target does not exist.")
        }
        if targetState == .active { return (false, []) }
        let stored = try readStoredRecipePackManifest(packID: packID, version: version, from: database)
        let oldActive = try recipePackTarget(state: .active, in: database)
        if let oldActive, oldActive.packID == packID {
            guard oldActive.version < version else {
                throw ServiceError.invalidConfiguration(
                    "Use the explicit rollback action to reactivate an older recipe-pack version."
                )
            }
            guard stored.manifest.supersedes == RecipePackVersionReference(
                packID: oldActive.packID,
                version: oldActive.version
            ) else {
                throw ServiceError.invalidConfiguration(
                    "This recipe-pack version does not declare the active version as its exact predecessor."
                )
            }
        }
        if let oldPrevious = try recipePackTarget(state: .previous, in: database) {
            try setRecipePackState(
                packID: oldPrevious.packID,
                version: oldPrevious.version,
                state: .installed,
                at: nil,
                in: database
            )
        }
        if let oldActive {
            try setRecipePackState(
                packID: oldActive.packID,
                version: oldActive.version,
                state: .installed,
                at: nil,
                in: database
            )
        }
        try setRecipePackState(packID: packID, version: version, state: .active, at: activatedAt, in: database)
        if let oldActive {
            try setRecipePackState(
                packID: oldActive.packID,
                version: oldActive.version,
                state: .previous,
                at: nil,
                in: database
            )
        }
        let demoted = try projectActiveRecipes(
            stored.manifest.recipes,
            packID: stored.manifest.packID,
            packVersion: version,
            manifestSHA256: stored.manifestSHA256,
            provenance: stored.manifest.provenance,
            at: activatedAt,
            in: database
        )
        return (true, demoted)
    }

    private func projectActiveRecipes(
        _ recipes: [BootRecipe],
        packID: String,
        packVersion: SemanticVersion,
        manifestSHA256: String,
        provenance: String,
        at date: Date,
        in database: OpaquePointer
    ) throws -> [UUID] {
        try execute("UPDATE boot_recipe SET enabled = 0, updated_at = \(date.timeIntervalSince1970)", on: database, operation: .write)
        let provenanceURL: String? = {
            guard provenance.utf8.count <= 2_048,
                  let components = URLComponents(string: provenance),
                  components.scheme?.lowercased() == "https",
                  components.host?.isEmpty == false,
                  components.user == nil,
                  components.password == nil,
                  components.fragment == nil else { return nil }
            return provenance
        }()
        let sql = """
            INSERT INTO boot_recipe(
                id, version, display_name, provider_id, os_family, release_constraint,
                architecture, strategy, secure_boot_policy, provenance_url,
                manifest_sha256, trust_state, enabled, installed_at, updated_at
            ) VALUES(?, ?, ?, NULL, ?, ?, ?, ?, ?, ?, ?, 'verified', ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                version = excluded.version, display_name = excluded.display_name,
                provider_id = NULL, os_family = excluded.os_family,
                release_constraint = excluded.release_constraint,
                architecture = excluded.architecture, strategy = excluded.strategy,
                secure_boot_policy = excluded.secure_boot_policy,
                provenance_url = excluded.provenance_url,
                manifest_sha256 = excluded.manifest_sha256, trust_state = 'verified',
                enabled = excluded.enabled, updated_at = excluded.updated_at
            """
        for recipe in recipes {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
                throw currentSQLiteError(database, context: "prepare active recipe projection", operation: .write)
            }
            defer { sqlite3_finalize(statement) }
            let releases = recipe.validatedReleasePatterns.isEmpty
                ? nil
                : recipe.validatedReleasePatterns.joined(separator: ",")
            guard bind(recipe.id, at: 1, to: statement) == SQLITE_OK,
                  bind(packVersion.description, at: 2, to: statement) == SQLITE_OK,
                  bind(recipe.displayName, at: 3, to: statement) == SQLITE_OK,
                  bind(recipe.family.rawValue, at: 4, to: statement) == SQLITE_OK,
                  bind(releases, at: 5, to: statement) == SQLITE_OK,
                  bind(recipe.architectures.map(\.rawValue).joined(separator: ","), at: 6, to: statement) == SQLITE_OK,
                  bind(recipe.strategy.rawValue, at: 7, to: statement) == SQLITE_OK,
                  bind(recipe.secureBootPolicy.rawValue, at: 8, to: statement) == SQLITE_OK,
                  bind(provenanceURL, at: 9, to: statement) == SQLITE_OK,
                  bind(manifestSHA256, at: 10, to: statement) == SQLITE_OK,
                  sqlite3_bind_int(statement, 11, recipe.readinessTier == .ready ? 1 : 0) == SQLITE_OK,
                  bind(date, at: 12, to: statement) == SQLITE_OK,
                  bind(date, at: 13, to: statement) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "project an active recipe", operation: .write)
            }
        }
        return try demoteImagesInvalidated(
            by: recipes,
            packID: packID,
            packVersion: packVersion,
            manifestSHA256: manifestSHA256,
            at: date,
            in: database
        )
    }

    private func demoteImagesInvalidated(
        by recipes: [BootRecipe],
        packID: String,
        packVersion: SemanticVersion,
        manifestSHA256: String,
        at date: Date,
        in database: OpaquePointer
    ) throws -> [UUID] {
        let byID = Dictionary(uniqueKeysWithValues: recipes.map { ($0.id, $0) })
        let sql = """
            SELECT id, recipe_id, os_family, release, architecture,
                   recipe_pack_id, recipe_pack_version, recipe_pack_manifest_sha256
            FROM canonical_image WHERE state = 'ready'
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "inspect images for recipe-pack activation", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        var demoted: [UUID] = []
        try readRows(from: statement, database: database, context: "inspect images for recipe-pack activation") {
            guard let idText = text(at: 0, from: statement), let id = UUID(uuidString: idText) else {
                throw ServiceError.catalogCorrupt("A ready image has an invalid identity.")
            }
            let boundPackID = text(at: 5, from: statement)
            let boundPackVersion = text(at: 6, from: statement)
            let boundManifestSHA256 = text(at: 7, from: statement)
            let hasPackBinding = boundPackID != nil || boundPackVersion != nil || boundManifestSHA256 != nil
            let packBindingMatches = !hasPackBinding || (
                boundPackID == packID &&
                boundPackVersion == packVersion.description &&
                boundManifestSHA256 == manifestSHA256
            )
            guard packBindingMatches,
                  let recipeID = text(at: 1, from: statement),
                  let recipe = byID[recipeID],
                  recipe.readinessTier == .ready,
                  let family = text(at: 2, from: statement), family == recipe.family.rawValue,
                  let release = text(at: 3, from: statement), recipe.validatedReleasePatterns.contains(release),
                  let architecture = text(at: 4, from: statement),
                  recipe.architectures.contains(where: { $0.rawValue == architecture }) else {
                demoted.append(id)
                return
            }
        }
        guard !demoted.isEmpty else { return [] }
        let updateSQL = """
            UPDATE canonical_image SET
                state = 'actionRequired',
                status_message = 'The active recipe pack no longer validates this image.',
                recommendation = 'Re-run validation against the active recipe pack before publishing.',
                updated_at = ?
            WHERE id = ? AND state = 'ready'
            """
        for id in demoted {
            var update: OpaquePointer?
            guard sqlite3_prepare_v2(database, updateSQL, -1, &update, nil) == SQLITE_OK, let update else {
                throw currentSQLiteError(database, context: "prepare recipe-invalidated image demotion", operation: .write)
            }
            defer { sqlite3_finalize(update) }
            guard bind(date, at: 1, to: update) == SQLITE_OK,
                  bind(id.uuidString, at: 2, to: update) == SQLITE_OK,
                  sqlite3_step(update) == SQLITE_DONE,
                  sqlite3_changes(database) == 1 else {
                throw currentSQLiteError(database, context: "demote a recipe-invalidated image", operation: .write)
            }
        }
        guard try scalarInt64(
            "SELECT CAST(revision AS INTEGER) FROM catalog_metadata WHERE singleton = 1",
            on: database,
            operation: .read
        ) < Int64.max else {
            throw ServiceError.invalidConfiguration("The image catalog revision cannot advance further.")
        }
        try execute(
            "UPDATE catalog_metadata SET revision = CAST(CAST(revision AS INTEGER) + 1 AS TEXT), updated_at = \(date.timeIntervalSince1970) WHERE singleton = 1",
            on: database,
            operation: .write
        )
        return demoted
    }

    private func recipePackRevision(in database: OpaquePointer) throws -> UInt64 {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "SELECT revision FROM recipe_pack_state WHERE singleton = 1",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "read recipe-pack revision", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW,
              let value = text(at: 0, from: statement),
              let revision = UInt64(value),
              revision <= UInt64(Int64.max),
              sqlite3_step(statement) == SQLITE_DONE else {
            throw ServiceError.catalogCorrupt("The recipe-pack revision is invalid.")
        }
        return revision
    }

    private func requireRecipePackRevision(_ expected: UInt64, in database: OpaquePointer) throws {
        guard try recipePackRevision(in: database) == expected else {
            throw ServiceError.invalidConfiguration(
                "Recipe packs changed before this operation was committed. Refresh and try again."
            )
        }
    }

    private func advanceRecipePackRevision(in database: OpaquePointer) throws {
        let current = try recipePackRevision(in: database)
        guard current < UInt64(Int64.max) else {
            throw ServiceError.invalidConfiguration("The recipe-pack revision cannot advance further.")
        }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "UPDATE recipe_pack_state SET revision = ? WHERE singleton = 1 AND revision = ?",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare recipe-pack revision", operation: .write)
        }
        defer { sqlite3_finalize(statement) }
        guard bind(String(current + 1), at: 1, to: statement) == SQLITE_OK,
              bind(String(current), at: 2, to: statement) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE,
              sqlite3_changes(database) == 1 else {
            throw currentSQLiteError(database, context: "advance recipe-pack revision", operation: .write)
        }
    }

    private func recipePackDigest(
        packID: String,
        version: SemanticVersion,
        in database: OpaquePointer
    ) throws -> String? {
        try recipePackTextColumn(
            "manifest_sha256",
            packID: packID,
            version: version,
            in: database
        )
    }

    private func recipePackState(
        packID: String,
        version: SemanticVersion,
        in database: OpaquePointer
    ) throws -> RecipePackLifecycleState? {
        guard let value = try recipePackTextColumn(
            "lifecycle_state",
            packID: packID,
            version: version,
            in: database
        ) else { return nil }
        guard let state = RecipePackLifecycleState(rawValue: value) else {
            throw ServiceError.catalogCorrupt("A recipe-pack lifecycle state is invalid.")
        }
        return state
    }

    private func recipePackTextColumn(
        _ column: String,
        packID: String,
        version: SemanticVersion,
        in database: OpaquePointer
    ) throws -> String? {
        guard ["manifest_sha256", "lifecycle_state"].contains(column) else {
            throw ServiceError.catalogCorrupt("An internal recipe-pack query is invalid.")
        }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "SELECT \(column) FROM recipe_pack WHERE pack_id = ? AND version = ?",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement,
              bind(packID, at: 1, to: statement) == SQLITE_OK,
              bind(version.description, at: 2, to: statement) == SQLITE_OK else {
            if let statement { sqlite3_finalize(statement) }
            throw currentSQLiteError(database, context: "query a recipe-pack version", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        switch sqlite3_step(statement) {
        case SQLITE_ROW:
            guard let value = text(at: 0, from: statement), sqlite3_step(statement) == SQLITE_DONE else {
                throw ServiceError.catalogCorrupt("A recipe-pack version is duplicated or invalid.")
            }
            return value
        case SQLITE_DONE: return nil
        default: throw currentSQLiteError(database, context: "query a recipe-pack version", operation: .read)
        }
    }

    private func recipePackTarget(
        state: RecipePackLifecycleState,
        in database: OpaquePointer
    ) throws -> (packID: String, version: SemanticVersion)? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "SELECT pack_id, version FROM recipe_pack WHERE lifecycle_state = ?",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement,
              bind(state.rawValue, at: 1, to: statement) == SQLITE_OK else {
            if let statement { sqlite3_finalize(statement) }
            throw currentSQLiteError(database, context: "query recipe-pack lifecycle state", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        switch sqlite3_step(statement) {
        case SQLITE_ROW:
            guard let packID = text(at: 0, from: statement),
                  let versionText = text(at: 1, from: statement),
                  let version = SemanticVersion(versionText),
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw ServiceError.catalogCorrupt("Recipe-pack lifecycle ownership is ambiguous.")
            }
            return (packID, version)
        case SQLITE_DONE: return nil
        default: throw currentSQLiteError(database, context: "query recipe-pack lifecycle state", operation: .read)
        }
    }

    private func readStoredRecipePackManifest(
        packID: String,
        version: SemanticVersion,
        from database: OpaquePointer
    ) throws -> (manifest: RecipePackManifest, manifestSHA256: String) {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "SELECT manifest_json, manifest_sha256 FROM recipe_pack WHERE pack_id = ? AND version = ?",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement,
              bind(packID, at: 1, to: statement) == SQLITE_OK,
              bind(version.description, at: 2, to: statement) == SQLITE_OK else {
            if let statement { sqlite3_finalize(statement) }
            throw currentSQLiteError(database, context: "read a recipe-pack manifest", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW,
              let bytes = data(at: 0, from: statement),
              let digest = text(at: 1, from: statement),
              RecipePackVerifier.sha256(bytes) == digest,
              let manifest = try? RecipePackCanonicalizer.decode(bytes),
              (try? RecipePackCanonicalizer.encode(manifest)) == bytes,
              manifest.packID == packID,
              manifest.version == version,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw ServiceError.catalogCorrupt("A stored recipe-pack manifest is missing, altered, or non-canonical.")
        }
        return (manifest, digest)
    }

    private func setRecipePackState(
        packID: String,
        version: SemanticVersion,
        state: RecipePackLifecycleState,
        at date: Date?,
        in database: OpaquePointer
    ) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "UPDATE recipe_pack SET lifecycle_state = ?, activated_at = ? WHERE pack_id = ? AND version = ?",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement,
              bind(state.rawValue, at: 1, to: statement) == SQLITE_OK,
              bind(state == .active ? date : nil, at: 2, to: statement) == SQLITE_OK,
              bind(packID, at: 3, to: statement) == SQLITE_OK,
              bind(version.description, at: 4, to: statement) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE,
              sqlite3_changes(database) == 1 else {
            if let statement { sqlite3_finalize(statement) }
            throw currentSQLiteError(database, context: "change recipe-pack lifecycle state", operation: .write)
        }
        sqlite3_finalize(statement)
    }

    func prepareForRelationalMutation() throws {
        if !FileManager.default.fileExists(atPath: catalogURL.path),
           let legacyURL = legacyCatalogURL,
           FileManager.default.fileExists(atPath: legacyURL.path) {
            _ = try load()
        }
        do {
            try FileManager.default.createDirectory(
                at: catalogURL.deletingLastPathComponent(),
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            throw ServiceError.importFailed("Could not create the catalog directory: \(error.localizedDescription)")
        }
    }

    private func readLibrarySources(from database: OpaquePointer) throws -> [PXECore.LibrarySource] {
        let sql = """
            SELECT \(Self.librarySourceProjection)
            FROM library_source
            ORDER BY CASE WHEN sort_order IS NULL THEN 1 ELSE 0 END,
                     sort_order, name COLLATE NOCASE, id
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "read library sources", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        var result: [PXECore.LibrarySource] = []
        try readRows(from: statement, database: database, context: "read library sources") {
            result.append(try decodeLibrarySource(from: statement))
        }
        return result
    }

    private func decodeLibrarySource(from statement: OpaquePointer) throws -> PXECore.LibrarySource {
        guard let idText = text(at: 0, from: statement), let id = UUID(uuidString: idText),
              let name = text(at: 1, from: statement),
              let bookmark = data(at: 3, from: statement),
              let bookmarkSHA256 = text(at: 4, from: statement),
              let displayHint = text(at: 5, from: statement),
              let includeData = data(at: 7, from: statement),
              let excludeData = data(at: 8, from: statement),
              let availabilityText = text(at: 13, from: statement),
              let availability = PXECore.LibrarySourceAvailability(rawValue: availabilityText) else {
            throw ServiceError.catalogCorrupt("A library source record is invalid.")
        }
        let includePatterns: [String]
        let excludePatterns: [String]
        do {
            includePatterns = try decoder.decode([String].self, from: includeData)
            excludePatterns = try decoder.decode([String].self, from: excludeData)
        } catch {
            throw ServiceError.catalogCorrupt("Library source patterns cannot be decoded.")
        }
        let source = PXECore.LibrarySource(
            id: id,
            name: name,
            isEnabled: sqlite3_column_int(statement, 2) == 1,
            bookmarkData: bookmark,
            bookmarkSHA256: bookmarkSHA256,
            folderDisplayHint: displayHint,
            isRecursive: sqlite3_column_int(statement, 6) == 1,
            includePatterns: includePatterns,
            excludePatterns: excludePatterns,
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 9)),
            updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 10)),
            lastScanAttemptedAt: date(at: 11, from: statement),
            lastScanSucceededAt: date(at: 12, from: statement),
            availability: availability,
            errorCode: text(at: 14, from: statement),
            errorMessage: text(at: 15, from: statement),
            volumeIdentifierHint: text(at: 16, from: statement),
            bookmarkIsStale: sqlite3_column_int(statement, 17) == 1,
            accessPolicy: PXECore.LibrarySourceAccessPolicy(rawValue: text(at: 20, from: statement) ?? "")
                ?? .persistedBookmark,
            isAccessReleased: sqlite3_column_int(statement, 21) == 1,
            sortOrder: sqlite3_column_type(statement, 19) == SQLITE_NULL
                ? nil
                : sqlite3_column_int64(statement, 19),
            revision: UInt64(sqlite3_column_int64(statement, 18))
        )
        do { try source.validateForPersistence() }
        catch {
            throw ServiceError.catalogCorrupt(
                "A stored library source violates its contract: \(error.localizedDescription)"
            )
        }
        return source
    }

    private func sourceExists(_ id: UUID, in database: OpaquePointer) throws -> Bool {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT 1 FROM library_source WHERE id = ?", -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(database, context: "find a library source", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, id.uuidString, -1, sqliteTransient) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind a library source identifier", operation: .read)
        }
        switch sqlite3_step(statement) {
        case SQLITE_ROW:
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "find a library source", operation: .read)
            }
            return true
        case SQLITE_DONE: return false
        default: throw currentSQLiteError(database, context: "find a library source", operation: .read)
        }
    }

    private func librarySourceRevision(_ id: UUID, in database: OpaquePointer) throws -> UInt64? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "SELECT revision FROM library_source WHERE id = ?",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "read a library source revision", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, id.uuidString, -1, sqliteTransient) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind a library source revision", operation: .read)
        }
        switch sqlite3_step(statement) {
        case SQLITE_ROW:
            let revision = sqlite3_column_int64(statement, 0)
            guard revision > 0, sqlite3_step(statement) == SQLITE_DONE else {
                throw ServiceError.catalogCorrupt("A library source revision is invalid.")
            }
            return UInt64(revision)
        case SQLITE_DONE:
            return nil
        default:
            throw currentSQLiteError(database, context: "read a library source revision", operation: .read)
        }
    }

    private func librarySourceOrderRecords(
        in database: OpaquePointer
    ) throws -> [LibrarySourceOrderRecord] {
        let sql = """
            SELECT id, sort_order, revision
            FROM library_source
            ORDER BY CASE WHEN sort_order IS NULL THEN 1 ELSE 0 END,
                     sort_order, name COLLATE NOCASE, id
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(database, context: "read library source order", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        var records: [LibrarySourceOrderRecord] = []
        try readRows(from: statement, database: database, context: "read library source order") {
            guard let idText = text(at: 0, from: statement),
                  let id = UUID(uuidString: idText) else {
                throw ServiceError.catalogCorrupt("A library source order has an invalid identity.")
            }
            let sortOrder = sqlite3_column_type(statement, 1) == SQLITE_NULL
                ? nil
                : sqlite3_column_int64(statement, 1)
            let revision = sqlite3_column_int64(statement, 2)
            guard sortOrder.map({ $0 >= 0 }) ?? true, revision > 0 else {
                throw ServiceError.catalogCorrupt("A library source order or revision is invalid.")
            }
            records.append(LibrarySourceOrderRecord(
                id: id,
                sortOrder: sortOrder,
                revision: UInt64(revision)
            ))
        }
        return records
    }

    private func persistLibrarySourceOrder(
        _ orderedSourceIDs: [UUID],
        priorOrder: [LibrarySourceOrderRecord],
        movedSourceID: UUID,
        changedAt: Date,
        in database: OpaquePointer
    ) throws {
        let priorByID = Dictionary(uniqueKeysWithValues: priorOrder.map { ($0.id, $0) })
        for (position, sourceID) in orderedSourceIDs.enumerated() where sourceID != movedSourceID {
            guard let prior = priorByID[sourceID] else {
                throw ServiceError.catalogCorrupt("A library source disappeared while its order was updated.")
            }
            let desiredOrder = Int64(position)
            guard prior.sortOrder != desiredOrder else { continue }
            guard prior.revision < UInt64(Int64.max) else {
                throw ServiceError.invalidConfiguration(
                    "The library source revision cannot advance further."
                )
            }
            var statement: OpaquePointer?
            let sql = """
                UPDATE library_source
                SET sort_order = ?, updated_at = MAX(updated_at, ?), revision = revision + 1
                WHERE id = ? AND revision = ?
                """
            guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
                  let statement else {
                throw currentSQLiteError(database, context: "prepare library source ordering", operation: .write)
            }
            defer { sqlite3_finalize(statement) }
            guard sqlite3_bind_int64(statement, 1, desiredOrder) == SQLITE_OK,
                  sqlite3_bind_double(statement, 2, changedAt.timeIntervalSince1970) == SQLITE_OK,
                  bind(sourceID.uuidString, at: 3, to: statement) == SQLITE_OK,
                  sqlite3_bind_int64(statement, 4, Int64(prior.revision)) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE,
                  sqlite3_changes(database) == 1 else {
                throw currentSQLiteError(database, context: "update library source ordering", operation: .write)
            }
            try clearDiscoveredImageInspections(sourceID: sourceID, database: database)
        }
    }

    private func librarySourceBookmarkDigest(_ id: UUID, in database: OpaquePointer) throws -> String? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "SELECT bookmark_sha256 FROM library_source WHERE id = ?",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "read a library source bookmark digest", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, id.uuidString, -1, sqliteTransient) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind a library source bookmark digest", operation: .read)
        }
        switch sqlite3_step(statement) {
        case SQLITE_ROW:
            guard let digest = text(at: 0, from: statement), sqlite3_step(statement) == SQLITE_DONE else {
                throw ServiceError.catalogCorrupt("A library source bookmark digest is invalid.")
            }
            return digest
        case SQLITE_DONE:
            return nil
        default:
            throw currentSQLiteError(database, context: "read a library source bookmark digest", operation: .read)
        }
    }

    private static func isLowercaseSHA256(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy {
            ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102)
        }
    }

    private func sourceObservationReconciliationReceipt(
        commandID: UUID,
        in database: OpaquePointer
    ) throws -> LibrarySourceObservationReconciliationReceipt? {
        let sql = """
            SELECT command_id, source_id, observation_id, expected_source_revision,
                   bookmark_sha256, request_intent,
                   expected_observation_fingerprint_sha256, expected_content_sha256,
                   expected_verified_byte_count, result_json, commit_decided_at
            FROM source_observation_reconciliation_receipt WHERE command_id = ?
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(
                database,
                context: "prepare source-observation replay receipt",
                operation: .read
            )
        }
        defer { sqlite3_finalize(statement) }
        guard bind(commandID.uuidString, at: 1, to: statement) == SQLITE_OK else {
            throw currentSQLiteError(
                database,
                context: "bind source-observation replay receipt",
                operation: .read
            )
        }
        switch sqlite3_step(statement) {
        case SQLITE_DONE:
            return nil
        case SQLITE_ROW:
            guard let commandText = text(at: 0, from: statement),
                  let storedCommandID = UUID(uuidString: commandText),
                  storedCommandID == commandID,
                  let sourceText = text(at: 1, from: statement),
                  let sourceID = UUID(uuidString: sourceText),
                  let observationText = text(at: 2, from: statement),
                  let observationID = UUID(uuidString: observationText),
                  sqlite3_column_type(statement, 3) != SQLITE_NULL,
                  sqlite3_column_int64(statement, 3) > 0,
                  let bookmarkSHA256 = text(at: 4, from: statement),
                  Self.isLowercaseSHA256(bookmarkSHA256),
                  let intentText = text(at: 5, from: statement),
                  let intent = PXECore.LibrarySourceObservationReconciliationIntent(rawValue: intentText),
                  let resultData = data(at: 9, from: statement),
                  !resultData.isEmpty,
                  resultData.count <= 64 * 1_024,
                  sqlite3_column_type(statement, 10) != SQLITE_NULL else {
                throw ServiceError.catalogCorrupt(
                    "A source-observation reconciliation receipt is invalid."
                )
            }
            let admissionEvidence: PXECore.LibrarySourceObservationAdmissionEvidence?
            let admissionTypes = (6...8).map { sqlite3_column_type(statement, Int32($0)) }
            if admissionTypes.allSatisfy({ $0 == SQLITE_NULL }) {
                admissionEvidence = nil
            } else if admissionTypes.allSatisfy({ $0 != SQLITE_NULL }),
                      let observationFingerprintSHA256 = text(at: 6, from: statement),
                      let contentSHA256 = text(at: 7, from: statement) {
                let evidence = PXECore.LibrarySourceObservationAdmissionEvidence(
                    observationFingerprintSHA256: observationFingerprintSHA256,
                    contentSHA256: contentSHA256,
                    verifiedByteCount: sqlite3_column_int64(statement, 8)
                )
                do {
                    try evidence.validate()
                } catch {
                    throw ServiceError.catalogCorrupt(
                        "A source-observation reconciliation receipt has invalid admission evidence."
                    )
                }
                admissionEvidence = evidence
            } else {
                throw ServiceError.catalogCorrupt(
                    "A source-observation reconciliation receipt has incomplete admission evidence."
                )
            }
            guard (intent == .verifyOnly && admissionEvidence == nil)
                    || (intent == .addReference && admissionEvidence != nil) else {
                throw ServiceError.catalogCorrupt(
                    "A source-observation reconciliation receipt has inconsistent admission intent."
                )
            }
            let expectedSourceRevision = UInt64(sqlite3_column_int64(statement, 3))
            let indexedCommitDecidedAtSeconds = sqlite3_column_double(statement, 10)
            guard indexedCommitDecidedAtSeconds.isFinite else {
                throw ServiceError.catalogCorrupt(
                    "A source-observation reconciliation receipt has an invalid decision time."
                )
            }
            let result: PXECore.LibrarySourceObservationReconciliationResult
            let commitDecidedAt: Date
            do {
                let receiptDecoder = JSONDecoder()
                if let payload = try? receiptDecoder.decode(
                    LibrarySourceObservationReconciliationReceiptPayload.self,
                    from: resultData
                ) {
                    guard payload.formatVersion == LibrarySourceObservationReconciliationReceiptPayload.currentFormatVersion,
                          payload.commitDecidedAt.timeIntervalSinceReferenceDate.isFinite,
                          payload.commitDecidedAt.timeIntervalSince1970
                            == indexedCommitDecidedAtSeconds else {
                        throw ServiceError.catalogCorrupt(
                            "A source-observation reconciliation receipt has inconsistent decision time evidence."
                        )
                    }
                    result = payload.result
                    commitDecidedAt = payload.commitDecidedAt
                } else {
                    // Schema 11 initially persisted only the result using a
                    // millisecond date strategy. Keep those local receipts
                    // replayable while new payloads retain exact Date values.
                    let legacyDecoder = JSONDecoder()
                    legacyDecoder.dateDecodingStrategy = .millisecondsSince1970
                    result = try legacyDecoder.decode(
                        PXECore.LibrarySourceObservationReconciliationResult.self,
                        from: resultData
                    )
                    commitDecidedAt = Date(
                        timeIntervalSince1970: indexedCommitDecidedAtSeconds
                    )
                }
                try result.identity.validateForPersistence()
            } catch {
                if let serviceError = error as? ServiceError {
                    throw serviceError
                }
                throw ServiceError.catalogCorrupt(
                    "A source-observation reconciliation receipt result cannot be decoded."
                )
            }
            guard result.commandID == commandID,
                  result.sourceID == sourceID,
                  result.observationID == observationID,
                  result.sourceRevision == expectedSourceRevision + 1,
                  (1...UInt64(Int64.max)).contains(result.catalogRevision),
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw ServiceError.catalogCorrupt(
                    "A source-observation reconciliation receipt is not internally bound."
                )
            }
            return LibrarySourceObservationReconciliationReceipt(
                commandID: commandID,
                sourceID: sourceID,
                observationID: observationID,
                expectedSourceRevision: expectedSourceRevision,
                bookmarkSHA256: bookmarkSHA256,
                intent: intent,
                admissionEvidence: admissionEvidence,
                result: result,
                commitDecidedAt: commitDecidedAt
            )
        default:
            throw currentSQLiteError(
                database,
                context: "read source-observation replay receipt",
                operation: .read
            )
        }
    }

    private func requireReceipt(
        _ receipt: LibrarySourceObservationReconciliationReceipt,
        matches request: PXECore.LibrarySourceObservationReconciliationRequest
    ) throws {
        guard receipt.sourceID == request.sourceID,
              receipt.observationID == request.observationID,
              receipt.expectedSourceRevision == request.expectedSourceRevision,
              receipt.bookmarkSHA256 == request.bookmarkSHA256,
              receipt.intent == request.intent,
              receipt.admissionEvidence == request.admissionEvidence else {
            throw LibrarySourceObservationReconciliationError.duplicateCommand
        }
        do {
            try receipt.result.validate(commandID: receipt.commandID, for: request)
        } catch {
            throw ServiceError.catalogCorrupt(
                "A source-observation reconciliation receipt result does not match its request."
            )
        }
    }

    private func persistSourceObservationReconciliationReceipt(
        request: PXECore.LibrarySourceObservationReconciliationRequest,
        result: PXECore.LibrarySourceObservationReconciliationResult,
        commitDecidedAt: Date,
        in database: OpaquePointer
    ) throws {
        if failSourceObservationReceiptInsertion {
            throw ServiceError.catalogCorrupt(
                "Injected source-observation reconciliation receipt failure."
            )
        }
        let resultData: Data
        do {
            let receiptEncoder = JSONEncoder()
            receiptEncoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            resultData = try receiptEncoder.encode(
                LibrarySourceObservationReconciliationReceiptPayload(
                    result: result,
                    commitDecidedAt: commitDecidedAt
                )
            )
        } catch {
            throw ServiceError.catalogCorrupt(
                "The source-observation reconciliation receipt could not be encoded."
            )
        }
        guard !resultData.isEmpty, resultData.count <= 64 * 1_024 else {
            throw ServiceError.catalogCorrupt(
                "The source-observation reconciliation receipt exceeds its size limit."
            )
        }
        let sql = """
            INSERT INTO source_observation_reconciliation_receipt(
                command_id, source_id, observation_id, expected_source_revision,
                bookmark_sha256, request_intent,
                expected_observation_fingerprint_sha256, expected_content_sha256,
                expected_verified_byte_count, result_json, commit_decided_at
            ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(
                database,
                context: "prepare source-observation reconciliation receipt",
                operation: .write
            )
        }
        defer { sqlite3_finalize(statement) }
        guard bind(result.commandID.uuidString, at: 1, to: statement) == SQLITE_OK,
              bind(request.sourceID.uuidString, at: 2, to: statement) == SQLITE_OK,
              bind(request.observationID.uuidString, at: 3, to: statement) == SQLITE_OK,
              sqlite3_bind_int64(statement, 4, Int64(request.expectedSourceRevision)) == SQLITE_OK,
              bind(request.bookmarkSHA256, at: 5, to: statement) == SQLITE_OK,
              bind(request.intent.rawValue, at: 6, to: statement) == SQLITE_OK,
              bind(request.admissionEvidence?.observationFingerprintSHA256, at: 7, to: statement) == SQLITE_OK,
              bind(request.admissionEvidence?.contentSHA256, at: 8, to: statement) == SQLITE_OK,
              bind(request.admissionEvidence?.verifiedByteCount, at: 9, to: statement) == SQLITE_OK,
              bind(resultData, at: 10, to: statement) == SQLITE_OK,
              sqlite3_bind_double(statement, 11, commitDecidedAt.timeIntervalSince1970) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(
                database,
                context: "persist source-observation reconciliation receipt",
                operation: .write
            )
        }
        try execute(
            """
            DELETE FROM source_observation_reconciliation_receipt
            WHERE command_id IN (
                SELECT command_id FROM source_observation_reconciliation_receipt
                ORDER BY commit_decided_at DESC, command_id DESC
                LIMIT -1 OFFSET \(Self.maximumSourceObservationReceipts)
            )
            """,
            on: database,
            operation: .write
        )
    }

    private func librarySourceForReconciliation(
        _ sourceID: UUID,
        in database: OpaquePointer
    ) throws -> PXECore.LibrarySource {
        let sql = "SELECT \(Self.librarySourceProjection) FROM library_source WHERE id = ?"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(
                database,
                context: "prepare a library source for reconciliation",
                operation: .read
            )
        }
        defer { sqlite3_finalize(statement) }
        guard bind(sourceID.uuidString, at: 1, to: statement) == SQLITE_OK else {
            throw currentSQLiteError(
                database,
                context: "bind a library source for reconciliation",
                operation: .read
            )
        }
        switch sqlite3_step(statement) {
        case SQLITE_DONE:
            throw ServiceError.invalidConfiguration("The library source does not exist.")
        case SQLITE_ROW:
            break
        default:
            throw currentSQLiteError(
                database,
                context: "read a library source for reconciliation",
                operation: .read
            )
        }
        let source = try decodeLibrarySource(from: statement)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw ServiceError.catalogCorrupt(
                "A library source identifier resolves to more than one row."
            )
        }
        return source
    }

    private func discoveredImageForReconciliation(
        _ observationID: UUID,
        sourceID: UUID,
        in database: OpaquePointer
    ) throws -> PXECore.DiscoveredLibraryImage {
        let sql = """
            SELECT \(Self.discoveredImageProjection)
            \(Self.discoveredImageIdentityJoin)
            WHERE observation.id = ? AND observation.source_id = ?
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(
                database,
                context: "prepare source-observation reconciliation",
                operation: .read
            )
        }
        defer { sqlite3_finalize(statement) }
        guard bind(observationID.uuidString, at: 1, to: statement) == SQLITE_OK,
              bind(sourceID.uuidString, at: 2, to: statement) == SQLITE_OK else {
            throw currentSQLiteError(
                database,
                context: "bind source-observation reconciliation",
                operation: .read
            )
        }
        switch sqlite3_step(statement) {
        case SQLITE_ROW:
            let observation = try decodeDiscoveredImage(from: statement)
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw ServiceError.catalogCorrupt(
                    "A source-observation identifier resolves to more than one row."
                )
            }
            return observation
        case SQLITE_DONE:
            throw ServiceError.invalidConfiguration(
                "The discovered ISO does not exist for this library source."
            )
        default:
            throw currentSQLiteError(
                database,
                context: "read source-observation reconciliation",
                operation: .read
            )
        }
    }

    private func requireReconcileable(
        source: PXECore.LibrarySource,
        observation: PXECore.DiscoveredLibraryImage
    ) throws {
        guard source.isEnabled, !source.bookmarkIsStale,
              observation.availability == .available || observation.availability == .changed else {
            throw ServiceError.invalidConfiguration(
                "The discovered ISO is not currently available for verification."
            )
        }
    }

    private func requireAdmissionEvidence(
        _ request: PXECore.LibrarySourceObservationReconciliationRequest,
        matches observation: PXECore.DiscoveredLibraryImage
    ) throws {
        guard request.intent == .addReference else { return }
        if request.preferMetadataVerification {
            // Metadata-fast admission: the reference attaches from the folder
            // metadata; the full-hash verification upgrades it later.
            if let expected = request.admissionEvidence {
                guard expected.observationFingerprintSHA256 == observation.observationFingerprintSHA256,
                      expected.contentSHA256 == nil,
                      expected.verifiedByteCount == observation.byteCount else {
                    throw ServiceError.invalidConfiguration(
                        "The discovered ISO metadata no longer matches the admission evidence."
                    )
                }
            }
            return
        }
        guard let expected = request.admissionEvidence,
              let identity = observation.identity,
              identity.state == .verifiedUnmatched,
              identity.canonicalImageID == nil,
              identity.imageLocationID == nil,
              identity.observationFingerprintSHA256 == expected.observationFingerprintSHA256,
              identity.contentSHA256 == expected.contentSHA256,
              identity.verifiedByteCount == expected.verifiedByteCount,
              identity.observationFingerprintSHA256 == observation.observationFingerprintSHA256,
              identity.verifiedByteCount == observation.byteCount else {
            throw ServiceError.invalidConfiguration(
                "The discovered ISO no longer has the exact verified unmatched identity selected for admission. Verify it again."
            )
        }
    }

    private func matchingCanonicalImageID(
        contentSHA256: String,
        byteCount: Int64,
        in database: OpaquePointer
    ) throws -> UUID? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "SELECT id, byte_count FROM canonical_image WHERE content_sha256 = ?",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare canonical content matching", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard bind(contentSHA256, at: 1, to: statement) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind canonical content matching", operation: .read)
        }
        switch sqlite3_step(statement) {
        case SQLITE_ROW:
            guard let idText = text(at: 0, from: statement),
                  let id = UUID(uuidString: idText) else {
                throw ServiceError.catalogCorrupt(
                    "Canonical content identity resolves to an invalid or duplicated image."
                )
            }
            let storedByteCount = sqlite3_column_int64(statement, 1)
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw ServiceError.catalogCorrupt(
                    "Canonical content identity resolves to an invalid or duplicated image."
                )
            }
            guard storedByteCount == byteCount else {
                throw ServiceError.catalogCorrupt(
                    "Canonical content identity has a conflicting byte count."
                )
            }
            return id
        case SQLITE_DONE:
            return nil
        default:
            throw currentSQLiteError(database, context: "match canonical content", operation: .read)
        }
    }

    private func insertReferencedCanonicalImage(
        observation: PXECore.DiscoveredLibraryImage,
        source: PXECore.LibrarySource,
        request: PXECore.LibrarySourceObservationReconciliationRequest,
        contentSHA256: String?,
        verifiedByteCount: Int64,
        verifiedAt: Date,
        classification: ISOClassification,
        in database: OpaquePointer
    ) throws -> (canonicalImageID: UUID, locationID: UUID) {
        let imageCount = try scalarInt64(
            "SELECT count(*) FROM canonical_image",
            on: database,
            operation: .read
        )
        guard imageCount >= 0, imageCount < Int64(Self.maximumCatalogImages) else {
            throw ServiceError.invalidConfiguration(
                "The image library has reached its canonical image limit."
            )
        }
        let canonicalImageID = UUID()
        let locationID = UUID()
        let filenameStem = URL(fileURLWithPath: observation.filename)
            .deletingPathExtension()
            .lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let displayName = filenameStem.isEmpty ? observation.filename : filenameStem
        // Schema 13 admission gate: the referenced card is persisted with no
        // identity binding yet, so only the reference and display name are
        // recorded; boot claims are withheld until the identity-backed
        // verification upgrade. The pending content verification is surfaced
        // honestly in the status message.
        let pendingVerification = contentSHA256 == nil
        let classification = admissionClassification(
            classification,
            displayName: displayName,
            sourceName: source.name,
            pendingVerification: pendingVerification
        )
        let image = ManagedBootImage(
            id: canonicalImageID,
            originalFilename: observation.filename,
            storedFilename: nil,
            byteCount: verifiedByteCount,
            sha256: contentSHA256,
            importedAt: verifiedAt,
            classification: classification,
            state: .actionRequired,
            statusMessage: pendingVerification
                ? "Added from \(source.name). Verification pending - the exact content hash runs in the background."
                : "Added from \(source.name)."
        )
        try upsertCanonicalImage(image, sortOrder: Int(imageCount), into: database)
        try replaceImageChildren(for: image, in: database)
        try insertReferencedLocation(
            id: locationID,
            canonicalImageID: canonicalImageID,
            bookmarkData: request.bookmarkData,
            bookmarkSHA256: request.bookmarkSHA256,
            volumeIdentifierHint: source.volumeIdentifierHint,
            isPrimary: true,
            verifiedAt: verifiedAt,
            createdAt: verifiedAt,
            into: database
        )
        return (canonicalImageID, locationID)
    }

    /// Schema 13 admission gate: the referenced card is persisted with no
    /// identity binding yet (the identity row lands later in this same
    /// transaction), so the persisted shape carries no boot claims — family,
    /// architecture, firmware, kernel arguments, recipe, and integrity
    /// fields stay unknown/absent; only the reference and display name are
    /// recorded. The in-session assessment is unaffected; the identity-backed
    /// verification upgrade re-persists the mounted-evidence classification.
    private func admissionClassification(
        _ classification: ISOClassification,
        displayName fallbackDisplayName: String,
        sourceName: String,
        pendingVerification: Bool
    ) -> ISOClassification {
        ISOClassification(
            family: .unknown,
            displayName: classification.displayName.isEmpty
                ? fallbackDisplayName
                : classification.displayName,
            version: nil,
            architecture: .unknown,
            supportedFirmware: [],
            observedFirmware: nil,
            requiredRelativePaths: [],
            recommendation: pendingVerification
                ? "Added from \(sourceName). Full content verification is pending; the reference is attached from the folder metadata."
                : classification.recommendation,
            recipeID: nil,
            kernelArguments: nil,
            recipePackID: nil,
            recipePackVersion: nil,
            recipePackManifestSHA256: nil,
            windowsMedia: nil,
            partitionLayout: nil,
            detectedBaseFamily: nil,
            gemmaAssessment: normalizedPersistableAssessment(
                classification.gemmaAssessment
            )
        )
    }

    /// Identity-backed claim persistence: the verification upgrade binds the
    /// exact digest to the pending card, so the mounted-evidence
    /// classification may be persisted — schema 13 permits boot claims once
    /// a pendingVerification/attached identity is bound to the card (the
    /// identity row commits in the same transaction).
    private func upgradeClassification(
        _ classification: ISOClassification,
        displayName fallbackDisplayName: String
    ) -> ISOClassification {
        ISOClassification(
            family: classification.family,
            displayName: classification.displayName.isEmpty
                ? fallbackDisplayName
                : classification.displayName,
            version: classification.version,
            architecture: classification.architecture,
            supportedFirmware: classification.supportedFirmware,
            observedFirmware: classification.observedFirmware,
            requiredRelativePaths: classification.requiredRelativePaths,
            recommendation: classification.recommendation,
            recipeID: classification.recipeID,
            kernelArguments: classification.kernelArguments,
            recipePackID: classification.recipePackID,
            recipePackVersion: classification.recipePackVersion,
            recipePackManifestSHA256: classification.recipePackManifestSHA256,
            windowsMedia: classification.windowsMedia,
            partitionLayout: classification.partitionLayout,
            detectedBaseFamily: classification.detectedBaseFamily,
            gemmaAssessment: normalizedPersistableAssessment(
                classification.gemmaAssessment
            )
        )
    }

    private func normalizedPersistableAssessment(
        _ assessment: PXECore.GemmaAssessmentSummary?
    ) -> PXECore.GemmaAssessmentSummary? {
        GemmaVerdictEnrichment.assessment(
            fromPersistedData: GemmaVerdictEnrichment.persistedAssessmentData(
                for: assessment
            )
        )
    }

    private struct PendingReferencedImageRow {
        let contentSHA256: String?
        let byteCount: Int64
        let sortOrder: Int
        let importedAt: Date
    }

    private func readPendingReferencedImageRow(
        _ imageID: UUID,
        in database: OpaquePointer
    ) throws -> PendingReferencedImageRow {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "SELECT content_sha256, byte_count, sort_order, imported_at FROM canonical_image WHERE id = ?",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare pending referenced image read", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard bind(imageID.uuidString, at: 1, to: statement) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind pending referenced image read", operation: .read)
        }
        switch sqlite3_step(statement) {
        case SQLITE_ROW:
            let row = PendingReferencedImageRow(
                contentSHA256: text(at: 0, from: statement),
                byteCount: sqlite3_column_int64(statement, 1),
                sortOrder: Int(sqlite3_column_int(statement, 2)),
                importedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 3))
            )
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw ServiceError.catalogCorrupt(
                    "A pending referenced image resolved to more than one row."
                )
            }
            return row
        case SQLITE_DONE:
            throw ServiceError.catalogCorrupt(
                "A pendingVerification identity references a missing canonical image."
            )
        default:
            throw currentSQLiteError(database, context: "read pending referenced image", operation: .read)
        }
    }

    /// The metadata-fast (pendingVerification) card upgrade: the full content
    /// verification binds the exact digest and the mounted-evidence
    /// classification to the same canonical image, or folds the pending card
    /// into an existing canonical image when the exact bytes already match.
    private func upgradePendingReferencedImage(
        pendingImageID: UUID,
        observation: PXECore.DiscoveredLibraryImage,
        source: PXECore.LibrarySource,
        request: PXECore.LibrarySourceObservationReconciliationRequest,
        contentSHA256: String,
        verifiedByteCount: Int64,
        verifiedAt: Date,
        classification: ISOClassification,
        matchingImageID: UUID?,
        in database: OpaquePointer
    ) throws -> (canonicalImageID: UUID, imageLocationID: UUID?, disposition: PXECore.LibrarySourceObservationReconciliationDisposition) {
        let pendingRow = try readPendingReferencedImageRow(pendingImageID, in: database)
        guard pendingRow.contentSHA256 == nil else {
            throw ServiceError.catalogCorrupt(
                "A pendingVerification identity references a fully-hashed canonical image."
            )
        }
        guard pendingRow.byteCount == verifiedByteCount else {
            throw ServiceError.invalidConfiguration(
                "The referenced ISO changed after its metadata-fast admission. Re-scan the ISO folder and verify again."
            )
        }
        if let matchingImageID {
            let locationID = try attachOrReuseReconciledLocation(
                observation: observation,
                source: source,
                canonicalImageID: matchingImageID,
                request: request,
                verifiedAt: verifiedAt,
                in: database
            )
            try deleteCanonicalImage(pendingImageID, from: database)
            return (matchingImageID, locationID, .attached)
        }
        let filenameStem = URL(fileURLWithPath: observation.filename)
            .deletingPathExtension()
            .lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let displayName = filenameStem.isEmpty ? observation.filename : filenameStem
        let effectiveClassification = upgradeClassification(
            classification,
            displayName: displayName
        )
        let image = ManagedBootImage(
            id: pendingImageID,
            originalFilename: observation.filename,
            storedFilename: nil,
            byteCount: verifiedByteCount,
            sha256: contentSHA256,
            importedAt: pendingRow.importedAt,
            classification: effectiveClassification,
            state: .actionRequired,
            statusMessage: "Added from \(source.name)."
        )
        try upsertCanonicalImage(image, sortOrder: pendingRow.sortOrder, into: database)
        try replaceImageChildren(for: image, in: database)
        return (pendingImageID, observation.identity?.imageLocationID, .upgradedVerification)
    }

    private func replayAttachedLocationIsValid(
        _ identity: PXECore.LibrarySourceObservationIdentity,
        bookmarkSHA256: String,
        in database: OpaquePointer
    ) throws -> Bool {
        guard let canonicalImageID = identity.canonicalImageID,
              let imageLocationID = identity.imageLocationID else { return false }
        let sql = """
            SELECT count(*) FROM image_location
            WHERE id = ? AND canonical_image_id = ? AND ownership = 'referenced'
              AND bookmark_sha256 = ?
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(database, context: "prepare attached reconciliation replay", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard bind(imageLocationID.uuidString, at: 1, to: statement) == SQLITE_OK,
              bind(canonicalImageID.uuidString, at: 2, to: statement) == SQLITE_OK,
              bind(bookmarkSHA256, at: 3, to: statement) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW else {
            throw currentSQLiteError(database, context: "read attached reconciliation replay", operation: .read)
        }
        let count = sqlite3_column_int(statement, 0)
        guard sqlite3_step(statement) == SQLITE_DONE, count == 0 || count == 1 else {
            throw ServiceError.catalogCorrupt("An attached reconciliation location is duplicated.")
        }
        return count == 1
    }

    private func attachOrReuseReconciledLocation(
        observation: PXECore.DiscoveredLibraryImage,
        source: PXECore.LibrarySource,
        canonicalImageID: UUID,
        request: PXECore.LibrarySourceObservationReconciliationRequest,
        verifiedAt: Date,
        in database: OpaquePointer
    ) throws -> UUID {
        let preferredID: UUID?
        if observation.identity?.canonicalImageID == canonicalImageID {
            preferredID = observation.identity?.imageLocationID
        } else {
            preferredID = nil
        }
        let reusableID = try reusableReferencedLocationID(
            preferredID: preferredID,
            observationID: observation.id,
            canonicalImageID: canonicalImageID,
            bookmarkSHA256: request.bookmarkSHA256,
            in: database
        )
        if let reusableID {
            let sql = """
                UPDATE image_location SET
                    bookmark = ?, bookmark_sha256 = ?, volume_identifier_hint = ?,
                    availability = 'available', verified_at = ?
                WHERE id = ? AND canonical_image_id = ?
                  AND ownership = 'referenced'
                """
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
                  let statement else {
                throw currentSQLiteError(
                    database,
                    context: "prepare reconciled image-location reuse",
                    operation: .write
                )
            }
            defer { sqlite3_finalize(statement) }
            guard bind(request.bookmarkData, at: 1, to: statement) == SQLITE_OK,
                  bind(request.bookmarkSHA256, at: 2, to: statement) == SQLITE_OK,
                  bind(source.volumeIdentifierHint, at: 3, to: statement) == SQLITE_OK,
                  sqlite3_bind_double(statement, 4, verifiedAt.timeIntervalSince1970) == SQLITE_OK,
                  bind(reusableID.uuidString, at: 5, to: statement) == SQLITE_OK,
                  bind(canonicalImageID.uuidString, at: 6, to: statement) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE,
                  sqlite3_changes(database) == 1 else {
                throw currentSQLiteError(
                    database,
                    context: "reuse a reconciled image location",
                    operation: .write
                )
            }
            try promoteReconciledReferencedPrimaryIfNeeded(
                locationID: reusableID,
                canonicalImageID: canonicalImageID,
                verifiedAt: verifiedAt,
                in: database
            )
            return reusableID
        }

        guard try imageLocationCount(for: canonicalImageID, in: database)
                < PXECore.ImageLocationDisclosureListing.maximumLocations else {
            throw ServiceError.invalidConfiguration(
                "This canonical image already has the maximum number of manageable locations."
            )
        }
        let locationID = UUID()
        try insertReferencedLocation(
            id: locationID,
            canonicalImageID: canonicalImageID,
            bookmarkData: request.bookmarkData,
            bookmarkSHA256: request.bookmarkSHA256,
            volumeIdentifierHint: source.volumeIdentifierHint,
            isPrimary: false,
            verifiedAt: verifiedAt,
            createdAt: verifiedAt,
            into: database
        )
        try promoteReconciledReferencedPrimaryIfNeeded(
            locationID: locationID,
            canonicalImageID: canonicalImageID,
            verifiedAt: verifiedAt,
            in: database
        )
        return locationID
    }

    /// A reconciled verification must become the primary reference when the
    /// current primary is a referenced location that is unavailable or was
    /// verified earlier (for example it belongs to a previous source
    /// generation). The referenced-image preparation flow requires the
    /// observation's location to be the primary, so a stale referenced
    /// primary would otherwise block readiness forever with no UI to promote
    /// it. Managed primaries are never demoted by reconciliation and demoted
    /// references are retained for audit.
    private func promoteReconciledReferencedPrimaryIfNeeded(
        locationID: UUID,
        canonicalImageID: UUID,
        verifiedAt: Date,
        in database: OpaquePointer
    ) throws {
        var statement: OpaquePointer?
        let sql = """
            SELECT id, ownership, availability, verified_at
            FROM image_location
            WHERE canonical_image_id = ? AND is_primary = 1
            """
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(database, context: "read the reconciled primary", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard bind(canonicalImageID.uuidString, at: 1, to: statement) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind the reconciled primary", operation: .read)
        }
        let status = sqlite3_step(statement)
        guard status == SQLITE_DONE || status == SQLITE_ROW else {
            throw currentSQLiteError(database, context: "read the reconciled primary", operation: .read)
        }
        var shouldPromote = false
        if status == SQLITE_ROW {
            let primaryID = sqlite3_column_text(statement, 0).map { String(cString: $0) }
            let ownership = sqlite3_column_text(statement, 1).map { String(cString: $0) }
            let availability = sqlite3_column_text(statement, 2).map { String(cString: $0) }
            let primaryVerifiedAt = sqlite3_column_double(statement, 3)
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw ServiceError.catalogCorrupt("The canonical image has more than one primary location.")
            }
            guard primaryID != locationID.uuidString else { return }
            shouldPromote = ownership == "referenced"
                && (availability != "available"
                    || primaryVerifiedAt < verifiedAt.timeIntervalSince1970)
        }
        guard shouldPromote else { return }
        var unset: OpaquePointer?
        let unsetSQL = """
            UPDATE image_location SET is_primary = 0
            WHERE canonical_image_id = ? AND is_primary = 1
            """
        guard sqlite3_prepare_v2(database, unsetSQL, -1, &unset, nil) == SQLITE_OK,
              let unset else {
            throw currentSQLiteError(database, context: "unset the stale reconciled primary", operation: .write)
        }
        defer { sqlite3_finalize(unset) }
        guard bind(canonicalImageID.uuidString, at: 1, to: unset) == SQLITE_OK,
              sqlite3_step(unset) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "unset the stale reconciled primary", operation: .write)
        }

        var set: OpaquePointer?
        let setSQL = """
            UPDATE image_location SET is_primary = 1
            WHERE id = ? AND canonical_image_id = ?
            """
        guard sqlite3_prepare_v2(database, setSQL, -1, &set, nil) == SQLITE_OK,
              let set else {
            throw currentSQLiteError(database, context: "promote the reconciled primary", operation: .write)
        }
        defer { sqlite3_finalize(set) }
        guard bind(locationID.uuidString, at: 1, to: set) == SQLITE_OK,
              bind(canonicalImageID.uuidString, at: 2, to: set) == SQLITE_OK,
              sqlite3_step(set) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "promote the reconciled primary", operation: .write)
        }
    }

    private func insertReferencedLocation(
        id: UUID,
        canonicalImageID: UUID,
        bookmarkData: Data,
        bookmarkSHA256: String,
        volumeIdentifierHint: String?,
        isPrimary: Bool,
        verifiedAt: Date,
        createdAt: Date,
        into database: OpaquePointer
    ) throws {
        let sql = """
            INSERT INTO image_location(
                id, canonical_image_id, ownership, stored_filename, bookmark, bookmark_sha256,
                volume_identifier_hint, availability, is_primary, verified_at, created_at
            ) VALUES(?, ?, 'referenced', NULL, ?, ?, ?, 'available', ?, ?, ?)
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(
                database,
                context: "prepare a referenced image location",
                operation: .write
            )
        }
        defer { sqlite3_finalize(statement) }
        guard bind(id.uuidString, at: 1, to: statement) == SQLITE_OK,
              bind(canonicalImageID.uuidString, at: 2, to: statement) == SQLITE_OK,
              bind(bookmarkData, at: 3, to: statement) == SQLITE_OK,
              bind(bookmarkSHA256, at: 4, to: statement) == SQLITE_OK,
              bind(volumeIdentifierHint, at: 5, to: statement) == SQLITE_OK,
              sqlite3_bind_int(statement, 6, isPrimary ? 1 : 0) == SQLITE_OK,
              sqlite3_bind_double(statement, 7, verifiedAt.timeIntervalSince1970) == SQLITE_OK,
              sqlite3_bind_double(statement, 8, createdAt.timeIntervalSince1970) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(
                database,
                context: "write a referenced image location",
                operation: .write
            )
        }
    }

    private func reusableReferencedLocationID(
        preferredID: UUID?,
        observationID: UUID,
        canonicalImageID: UUID,
        bookmarkSHA256: String,
        in database: OpaquePointer
    ) throws -> UUID? {
        if let preferredID {
            var preferred: OpaquePointer?
            let sql = """
                SELECT id FROM image_location
                WHERE id = ? AND canonical_image_id = ?
                  AND ownership = 'referenced'
                """
            guard sqlite3_prepare_v2(database, sql, -1, &preferred, nil) == SQLITE_OK,
                  let preferred else {
                throw currentSQLiteError(database, context: "prepare linked image-location reuse", operation: .read)
            }
            defer { sqlite3_finalize(preferred) }
            guard bind(preferredID.uuidString, at: 1, to: preferred) == SQLITE_OK,
                  bind(canonicalImageID.uuidString, at: 2, to: preferred) == SQLITE_OK else {
                throw currentSQLiteError(database, context: "bind linked image-location reuse", operation: .read)
            }
            if sqlite3_step(preferred) == SQLITE_ROW {
                guard sqlite3_step(preferred) == SQLITE_DONE else {
                    throw ServiceError.catalogCorrupt("A linked image location is duplicated.")
                }
                return preferredID
            }
        }

        let sql = """
            SELECT location.id
            FROM image_location AS location
            WHERE location.canonical_image_id = ?
              AND location.ownership = 'referenced'
              AND location.bookmark_sha256 = ?
              AND NOT EXISTS (
                  SELECT 1 FROM source_observation_identity AS identity
                  WHERE identity.image_location_id = location.id
                    AND identity.observation_id != ?
              )
            ORDER BY location.created_at, location.id
            LIMIT 1
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(database, context: "prepare matching image-location reuse", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard bind(canonicalImageID.uuidString, at: 1, to: statement) == SQLITE_OK,
              bind(bookmarkSHA256, at: 2, to: statement) == SQLITE_OK,
              bind(observationID.uuidString, at: 3, to: statement) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind matching image-location reuse", operation: .read)
        }
        switch sqlite3_step(statement) {
        case SQLITE_ROW:
            guard let idText = text(at: 0, from: statement),
                  let id = UUID(uuidString: idText),
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw ServiceError.catalogCorrupt("A reusable image-location identifier is invalid.")
            }
            return id
        case SQLITE_DONE:
            return nil
        default:
            throw currentSQLiteError(database, context: "find a reusable image location", operation: .read)
        }
    }

    private func persistObservationIdentity(
        observationID: UUID,
        state: PXECore.LibrarySourceObservationIdentityState,
        observationFingerprintSHA256: String,
        contentSHA256: String?,
        verifiedByteCount: Int64,
        verifiedAt: Date,
        canonicalImageID: UUID?,
        imageLocationID: UUID?,
        in database: OpaquePointer
    ) throws {
        let identity = PXECore.LibrarySourceObservationIdentity(
            state: state,
            observationFingerprintSHA256: observationFingerprintSHA256,
            contentSHA256: contentSHA256,
            verifiedByteCount: verifiedByteCount,
            verifiedAt: verifiedAt,
            canonicalImageID: canonicalImageID,
            imageLocationID: imageLocationID
        )
        try identity.validateForPersistence()
        let sql = """
            INSERT INTO source_observation_identity(
                observation_id, observation_fingerprint_sha256, state, content_sha256,
                verified_byte_count, verified_at, matched_canonical_image_id, image_location_id
            ) VALUES(?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(observation_id) DO UPDATE SET
                observation_fingerprint_sha256 = excluded.observation_fingerprint_sha256,
                state = excluded.state,
                content_sha256 = excluded.content_sha256,
                verified_byte_count = excluded.verified_byte_count,
                verified_at = excluded.verified_at,
                matched_canonical_image_id = excluded.matched_canonical_image_id,
                image_location_id = excluded.image_location_id
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(database, context: "prepare source-observation identity", operation: .write)
        }
        defer { sqlite3_finalize(statement) }
        guard bind(observationID.uuidString, at: 1, to: statement) == SQLITE_OK,
              bind(observationFingerprintSHA256, at: 2, to: statement) == SQLITE_OK,
              bind(state.rawValue, at: 3, to: statement) == SQLITE_OK,
              bind(contentSHA256, at: 4, to: statement) == SQLITE_OK,
              sqlite3_bind_int64(statement, 5, verifiedByteCount) == SQLITE_OK,
              sqlite3_bind_double(statement, 6, verifiedAt.timeIntervalSince1970) == SQLITE_OK,
              bind(canonicalImageID?.uuidString, at: 7, to: statement) == SQLITE_OK,
              bind(imageLocationID?.uuidString, at: 8, to: statement) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "persist source-observation identity", operation: .write)
        }
    }

    private func advanceLibrarySourceRevision(
        _ sourceID: UUID,
        expectedRevision: UInt64,
        updatedAt: Date,
        in database: OpaquePointer
    ) throws -> UInt64 {
        let nextRevision = expectedRevision + 1
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "UPDATE library_source SET revision = ?, updated_at = ? WHERE id = ? AND revision = ?",
            -1,
            &statement,
            nil
        ) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare source reconciliation revision", operation: .write)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_int64(statement, 1, Int64(nextRevision)) == SQLITE_OK,
              sqlite3_bind_double(statement, 2, updatedAt.timeIntervalSince1970) == SQLITE_OK,
              bind(sourceID.uuidString, at: 3, to: statement) == SQLITE_OK,
              sqlite3_bind_int64(statement, 4, Int64(expectedRevision)) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE,
              sqlite3_changes(database) == 1 else {
            throw ServiceError.invalidConfiguration(
                "The library source changed before observation reconciliation was committed."
            )
        }
        try clearDiscoveredImageInspections(sourceID: sourceID, database: database)
        return nextRevision
    }

    private func markUnseenDiscoveredImagesMissing(
        sourceID: UUID,
        missingSince: Date,
        database: OpaquePointer
    ) throws {
        try propagateLinkedLocationAvailability(
            sourceID: sourceID,
            availability: .missing,
            preserveAlreadyMissing: false,
            database: database
        )
        let sql = """
            UPDATE discovered_library_image
            SET availability = 'missing',
                missing_since = COALESCE(missing_since, ?),
                discovery_inspection_state = 'unavailable',
                discovery_family = NULL,
                discovery_source_revision = NULL,
                discovery_observation_fingerprint_sha256 = NULL
            WHERE source_id = ?
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare missing source observations", operation: .write)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_double(statement, 1, missingSince.timeIntervalSince1970) == SQLITE_OK,
              sqlite3_bind_text(statement, 2, sourceID.uuidString, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "mark missing source observations", operation: .write)
        }
    }

    private func markDiscoveredImagesUnavailable(
        sourceID: UUID,
        availability: PXECore.DiscoveredLibraryImageAvailability,
        database: OpaquePointer
    ) throws {
        let linkedAvailability: PXECore.ImageLocationAvailability = switch availability {
        case .available: .available
        case .offline: .offline
        case .missing: .missing
        case .changed: .changed
        case .permissionBlocked: .permissionBlocked
        }
        try propagateLinkedLocationAvailability(
            sourceID: sourceID,
            availability: linkedAvailability,
            preserveAlreadyMissing: true,
            database: database
        )
        let sql = """
            UPDATE discovered_library_image
            SET availability = ?,
                missing_since = NULL,
                discovery_inspection_state = 'unavailable',
                discovery_family = NULL,
                discovery_source_revision = NULL,
                discovery_observation_fingerprint_sha256 = NULL
            WHERE source_id = ? AND availability != 'missing'
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare unavailable source observations", operation: .write)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, availability.rawValue, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_text(statement, 2, sourceID.uuidString, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "mark unavailable source observations", operation: .write)
        }
    }

    private func propagateLinkedLocationAvailability(
        sourceID: UUID,
        availability: PXECore.ImageLocationAvailability,
        preserveAlreadyMissing: Bool,
        database: OpaquePointer
    ) throws {
        let missingClause = preserveAlreadyMissing ? "AND observation.availability != 'missing'" : ""
        let sql = """
            UPDATE image_location
            SET availability = ?
            WHERE id IN (
                SELECT identity.image_location_id
                FROM source_observation_identity AS identity
                JOIN discovered_library_image AS observation
                  ON observation.id = identity.observation_id
                WHERE observation.source_id = ?
                  AND identity.image_location_id IS NOT NULL
                  \(missingClause)
            )
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(
                database,
                context: "prepare linked image-location availability",
                operation: .write
            )
        }
        defer { sqlite3_finalize(statement) }
        guard bind(availability.rawValue, at: 1, to: statement) == SQLITE_OK,
              bind(sourceID.uuidString, at: 2, to: statement) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(
                database,
                context: "propagate linked image-location availability",
                operation: .write
            )
        }
    }

    private func discoveryAvailability(
        for sourceAvailability: PXECore.LibrarySourceAvailability
    ) -> PXECore.DiscoveredLibraryImageAvailability {
        switch sourceAvailability {
        case .permissionDenied, .staleBookmark:
            .permissionBlocked
        case .unknown, .available, .unavailable, .volumeMissing, .failed:
            .offline
        }
    }

    private func clearDiscoveredImageInspections(
        sourceID: UUID,
        database: OpaquePointer
    ) throws {
        let sql = """
            UPDATE discovered_library_image
            SET discovery_inspection_state = 'unavailable',
                discovery_family = NULL,
                discovery_source_revision = NULL,
                discovery_observation_fingerprint_sha256 = NULL
            WHERE source_id = ?
              AND discovery_inspection_state != 'unavailable'
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(
                database,
                context: "prepare discovery-inspection invalidation",
                operation: .write
            )
        }
        defer { sqlite3_finalize(statement) }
        guard bind(sourceID.uuidString, at: 1, to: statement) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(
                database,
                context: "invalidate stale discovery inspection",
                operation: .write
            )
        }
    }

    private func reconcileDiscoveredImage(
        _ image: PXECore.DiscoveredLibraryImage,
        seenAt: Date,
        into database: OpaquePointer,
        priorOverride: PXECore.DiscoveredLibraryImage? = nil
    ) throws {
        let prior = try priorOverride ?? storedDiscoveredImage(
            sourceID: image.sourceID,
            relativePath: image.relativePath,
            database: database
        )
        // Path-derived scanner IDs can be retained at a new path after a
        // rename. Reusing the old name must not overwrite that retained row.
        // This normalization also protects the legacy publication adapter.
        var image = image
        let ownedID: UUID
        if let prior { ownedID = prior.id }
        else { ownedID = try unusedFolderObservationID(proposed: image.id, in: database) }
        if ownedID != image.id {
            image.id = ownedID
            image.identity = nil
            image.discoveryInspection = .unavailable
        }
        if let prior, prior.relativePath != image.relativePath {
            image.availability = .changed
            image.identity = nil
            image.discoveryInspection = .unavailable
        }
        try image.validateForPersistence()
        let availability: PXECore.DiscoveredLibraryImageAvailability
        let isUnchanged: Bool
        let inspection: PXECore.LibrarySourceDiscoveryInspection
        if image.availability == .changed {
            availability = .changed
            isUnchanged = false
            inspection = .unavailable
        } else if let prior,
           prior.observationFingerprintSHA256 == image.observationFingerprintSHA256 {
            availability = .available
            isUnchanged = true
            inspection = image.discoveryInspection
        } else if prior != nil {
            availability = .changed
            isUnchanged = false
            inspection = .unavailable
        } else {
            availability = .available
            isUnchanged = false
            inspection = image.discoveryInspection
        }
        let sql = """
            INSERT INTO discovered_library_image(
                id, source_id, relative_path, filename, byte_count, modification_date,
                file_resource_identifier, volume_identifier, discovered_at, availability,
                last_seen_at, missing_since, discovery_inspection_state, discovery_family,
                discovery_source_revision, discovery_observation_fingerprint_sha256
            ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                relative_path = excluded.relative_path,
                filename = excluded.filename,
                byte_count = excluded.byte_count,
                modification_date = excluded.modification_date,
                file_resource_identifier = excluded.file_resource_identifier,
                volume_identifier = excluded.volume_identifier,
                availability = excluded.availability,
                last_seen_at = excluded.last_seen_at,
                missing_since = NULL,
                discovery_inspection_state = excluded.discovery_inspection_state,
                discovery_family = excluded.discovery_family,
                discovery_source_revision = excluded.discovery_source_revision,
                discovery_observation_fingerprint_sha256 =
                    excluded.discovery_observation_fingerprint_sha256
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare discovered image metadata", operation: .write)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, image.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_text(statement, 2, image.sourceID.uuidString, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_text(statement, 3, image.relativePath, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_text(statement, 4, image.filename, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_int64(statement, 5, image.byteCount) == SQLITE_OK,
              sqlite3_bind_double(statement, 6, image.modificationDate.timeIntervalSince1970) == SQLITE_OK,
              bind(image.fileResourceIdentifier, at: 7, to: statement) == SQLITE_OK,
              bind(image.volumeIdentifier, at: 8, to: statement) == SQLITE_OK,
              sqlite3_bind_double(statement, 9, image.discoveredAt.timeIntervalSince1970) == SQLITE_OK,
              sqlite3_bind_text(statement, 10, availability.rawValue, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_double(statement, 11, seenAt.timeIntervalSince1970) == SQLITE_OK,
              bind(inspection.state.rawValue, at: 12, to: statement) == SQLITE_OK,
              bind(inspection.family?.rawValue, at: 13, to: statement) == SQLITE_OK,
              bind(inspection.sourceRevision.map(Int64.init), at: 14, to: statement) == SQLITE_OK,
              bind(inspection.observationFingerprintSHA256, at: 15, to: statement) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "write discovered image metadata", operation: .write)
        }
        if isUnchanged {
            try restoreSeenObservationLocationAvailability(image.id, in: database)
        } else if prior != nil {
            try markObservationIdentityStale(image.id, in: database)
        }
    }

    private func restoreSeenObservationLocationAvailability(
        _ observationID: UUID,
        in database: OpaquePointer
    ) throws {
        let sql = """
            UPDATE image_location
            SET availability = CASE (
                SELECT state FROM source_observation_identity
                WHERE observation_id = ?
            ) WHEN 'attached' THEN 'available' ELSE 'changed' END
            WHERE id = (
                SELECT image_location_id FROM source_observation_identity
                WHERE observation_id = ? AND state IN ('attached', 'stale')
            )
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(database, context: "prepare linked location restoration", operation: .write)
        }
        defer { sqlite3_finalize(statement) }
        guard bind(observationID.uuidString, at: 1, to: statement) == SQLITE_OK,
              bind(observationID.uuidString, at: 2, to: statement) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "restore a linked image location", operation: .write)
        }
    }

    private func markObservationIdentityStale(
        _ observationID: UUID,
        in database: OpaquePointer
    ) throws {
        var location: OpaquePointer?
        let locationSQL = """
            UPDATE image_location SET availability = 'changed'
            WHERE id = (
                SELECT image_location_id FROM source_observation_identity
                WHERE observation_id = ?
            )
            """
        guard sqlite3_prepare_v2(database, locationSQL, -1, &location, nil) == SQLITE_OK,
              let location else {
            throw currentSQLiteError(database, context: "prepare stale linked location", operation: .write)
        }
        guard bind(observationID.uuidString, at: 1, to: location) == SQLITE_OK,
              sqlite3_step(location) == SQLITE_DONE else {
            sqlite3_finalize(location)
            throw currentSQLiteError(database, context: "mark a linked location changed", operation: .write)
        }
        sqlite3_finalize(location)

        var identity: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "UPDATE source_observation_identity SET state = 'stale' WHERE observation_id = ?",
            -1,
            &identity,
            nil
        ) == SQLITE_OK, let identity else {
            throw currentSQLiteError(database, context: "prepare stale observation identity", operation: .write)
        }
        defer { sqlite3_finalize(identity) }
        guard bind(observationID.uuidString, at: 1, to: identity) == SQLITE_OK,
              sqlite3_step(identity) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "mark observation identity stale", operation: .write)
        }
        try downgradeOrphanedReferencedImageClaims(observationID: observationID, in: database)
    }

    /// Schema 13: classification claims on a referenced-only card require an
    /// active (pendingVerification/attached) identity binding. When the last
    /// active binding goes stale, the recorded family verdict is downgraded
    /// back to unknown instead of leaving the catalog blocked on the next
    /// load's boot-claims check.
    private func downgradeOrphanedReferencedImageClaims(
        observationID: UUID,
        in database: OpaquePointer
    ) throws {
        let now = Date().timeIntervalSince1970
        let claimsSQL = """
            UPDATE canonical_image
            SET os_family = 'unknown',
                architecture = 'unknown',
                recipe_id = NULL,
                recipe_pack_id = NULL,
                recipe_pack_version = NULL,
                recipe_pack_manifest_sha256 = NULL,
                windows_media_json = NULL,
                partition_layout = NULL,
                detected_base_family = NULL,
                gemma_assessment_json = NULL,
                source_integrity_state = NULL,
                source_integrity_byte_count = NULL,
                source_integrity_sha256 = NULL,
                source_integrity_verified_at = NULL,
                extracted_integrity_state = NULL,
                extracted_integrity_present = 0,
                kernel_arguments_present = 0,
                updated_at = ?
            WHERE id = (
                SELECT matched_canonical_image_id FROM source_observation_identity
                WHERE observation_id = ?
            )
              AND NOT EXISTS (
                SELECT 1 FROM source_observation_identity AS active
                WHERE active.matched_canonical_image_id = canonical_image.id
                  AND active.state IN ('pendingVerification', 'attached')
              )
            """
        var claims: OpaquePointer?
        guard sqlite3_prepare_v2(database, claimsSQL, -1, &claims, nil) == SQLITE_OK,
              let claims else {
            throw currentSQLiteError(database, context: "prepare orphaned referenced-claims downgrade", operation: .write)
        }
        defer { sqlite3_finalize(claims) }
        guard sqlite3_bind_double(claims, 1, now) == SQLITE_OK,
              sqlite3_bind_text(claims, 2, observationID.uuidString, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_step(claims) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "downgrade orphaned referenced-image claims", operation: .write)
        }

        for table in [
            "image_firmware",
            "image_observed_firmware",
            "image_required_path",
            "image_kernel_argument",
            "image_asset_integrity",
        ] {
            var children: OpaquePointer?
            guard sqlite3_prepare_v2(
                database,
                "DELETE FROM \(table) WHERE canonical_image_id = (SELECT matched_canonical_image_id FROM source_observation_identity WHERE observation_id = ?) AND NOT EXISTS (SELECT 1 FROM source_observation_identity AS active WHERE active.matched_canonical_image_id = \(table).canonical_image_id AND active.state IN ('pendingVerification', 'attached'))",
                -1,
                &children,
                nil
            ) == SQLITE_OK, let children else {
                throw currentSQLiteError(database, context: "prepare orphaned referenced-claims child removal", operation: .write)
            }
            defer { sqlite3_finalize(children) }
            guard sqlite3_bind_text(children, 1, observationID.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_step(children) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "remove orphaned referenced-image claim children", operation: .write)
            }
        }
    }

    private func storedDiscoveredImage(
        sourceID: UUID,
        relativePath: String,
        database: OpaquePointer
    ) throws -> PXECore.DiscoveredLibraryImage? {
        let sql = """
            SELECT \(Self.discoveredImageProjection)
            \(Self.discoveredImageIdentityJoin)
            WHERE observation.source_id = ? AND observation.relative_path = ? COLLATE NOCASE
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "read a source observation", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, sourceID.uuidString, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_text(statement, 2, relativePath, -1, sqliteTransient) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind a source observation", operation: .read)
        }
        switch sqlite3_step(statement) {
        case SQLITE_ROW:
            let image = try decodeDiscoveredImage(from: statement)
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw ServiceError.catalogCorrupt("A source path resolves to more than one observation.")
            }
            return image
        case SQLITE_DONE:
            return nil
        default:
            throw currentSQLiteError(database, context: "read a source observation", operation: .read)
        }
    }

    private func readDiscoveredImages(
        sourceID: UUID?,
        limit: Int,
        from database: OpaquePointer
    ) throws -> [PXECore.DiscoveredLibraryImage] {
        let boundedLimit = max(1, min(limit, PXECore.LibrarySourceScanResult.maximumImages))
        let sql: String
        if sourceID == nil {
            sql = """
                SELECT \(Self.discoveredImageProjection)
                \(Self.discoveredImageIdentityJoin)
                ORDER BY observation.availability = 'missing',
                         observation.relative_path COLLATE NOCASE, observation.id LIMIT ?
                """
        } else {
            sql = """
                SELECT \(Self.discoveredImageProjection)
                \(Self.discoveredImageIdentityJoin)
                WHERE observation.source_id = ?
                ORDER BY observation.availability = 'missing',
                         observation.relative_path COLLATE NOCASE, observation.id LIMIT ?
                """
        }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "read discovered images", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        var limitIndex: Int32 = 1
        if let sourceID {
            guard sqlite3_bind_text(statement, 1, sourceID.uuidString, -1, sqliteTransient) == SQLITE_OK else {
                throw currentSQLiteError(database, context: "bind a discovered source", operation: .read)
            }
            limitIndex = 2
        }
        guard sqlite3_bind_int(statement, limitIndex, Int32(boundedLimit)) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind a discovered image limit", operation: .read)
        }
        var result: [PXECore.DiscoveredLibraryImage] = []
        try readRows(from: statement, database: database, context: "read discovered images") {
            result.append(try decodeDiscoveredImage(from: statement))
        }
        return result
    }

    private func decodeDiscoveredImage(
        from statement: OpaquePointer
    ) throws -> PXECore.DiscoveredLibraryImage {
        guard let idText = text(at: 0, from: statement), let id = UUID(uuidString: idText),
              let sourceText = text(at: 1, from: statement), let storedSourceID = UUID(uuidString: sourceText),
              let relativePath = text(at: 2, from: statement),
              let filename = text(at: 3, from: statement),
              let availabilityText = text(at: 9, from: statement),
              let availability = PXECore.DiscoveredLibraryImageAvailability(rawValue: availabilityText),
              let inspectionStateText = text(at: 12, from: statement),
              let inspectionState = PXECore.LibrarySourceDiscoveryInspectionState(
                rawValue: inspectionStateText
              ) else {
            throw ServiceError.catalogCorrupt("Discovered image metadata has an invalid identity or availability.")
        }
        let discoveryInspection: PXECore.LibrarySourceDiscoveryInspection
        switch inspectionState {
        case .unavailable:
            guard (13...15).allSatisfy({
                sqlite3_column_type(statement, Int32($0)) == SQLITE_NULL
            }) else {
                throw ServiceError.catalogCorrupt(
                    "An unavailable discovery inspection retains classification authority."
                )
            }
            discoveryInspection = .unavailable
        case .inspected:
            guard let familyText = text(at: 13, from: statement),
                  let family = PXECore.LibrarySourceDiscoveryFamily(rawValue: familyText),
                  sqlite3_column_type(statement, 14) == SQLITE_INTEGER,
                  sqlite3_column_int64(statement, 14) > 0,
                  let fingerprint = text(at: 15, from: statement) else {
                throw ServiceError.catalogCorrupt(
                    "A persisted discovery inspection is incomplete."
                )
            }
            discoveryInspection = .inspected(
                family: family,
                sourceRevision: UInt64(sqlite3_column_int64(statement, 14)),
                observationFingerprintSHA256: fingerprint
            )
        }
        let identity: PXECore.LibrarySourceObservationIdentity?
        if sqlite3_column_type(statement, 17) == SQLITE_NULL {
            guard (16...22).allSatisfy({ sqlite3_column_type(statement, Int32($0)) == SQLITE_NULL }) else {
                throw ServiceError.catalogCorrupt(
                    "A source-observation identity row is incomplete."
                )
            }
            identity = nil
        } else {
            guard let fingerprint = text(at: 16, from: statement),
                  let stateText = text(at: 17, from: statement),
                  let state = PXECore.LibrarySourceObservationIdentityState(rawValue: stateText),
                  sqlite3_column_type(statement, 19) != SQLITE_NULL,
                  sqlite3_column_type(statement, 20) != SQLITE_NULL else {
                throw ServiceError.catalogCorrupt("A source-observation identity row is invalid.")
            }
            // Nil for the metadata-fast pending-verification identity.
            let contentSHA256 = text(at: 18, from: statement)
            let canonicalImageID: UUID?
            if let canonicalText = text(at: 21, from: statement) {
                guard let parsed = UUID(uuidString: canonicalText) else {
                    throw ServiceError.catalogCorrupt(
                        "A source-observation canonical identifier is invalid."
                    )
                }
                canonicalImageID = parsed
            } else {
                canonicalImageID = nil
            }
            let imageLocationID: UUID?
            if let locationText = text(at: 22, from: statement) {
                guard let parsed = UUID(uuidString: locationText) else {
                    throw ServiceError.catalogCorrupt(
                        "A source-observation location identifier is invalid."
                    )
                }
                imageLocationID = parsed
            } else {
                imageLocationID = nil
            }
            identity = PXECore.LibrarySourceObservationIdentity(
                state: state,
                observationFingerprintSHA256: fingerprint,
                contentSHA256: contentSHA256,
                verifiedByteCount: sqlite3_column_int64(statement, 19),
                verifiedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 20)),
                canonicalImageID: canonicalImageID,
                imageLocationID: imageLocationID
            )
        }
        let image = PXECore.DiscoveredLibraryImage(
            id: id,
            sourceID: storedSourceID,
            relativePath: relativePath,
            filename: filename,
            byteCount: sqlite3_column_int64(statement, 4),
            modificationDate: Date(timeIntervalSince1970: sqlite3_column_double(statement, 5)),
            fileResourceIdentifier: data(at: 6, from: statement),
            volumeIdentifier: data(at: 7, from: statement),
            discoveredAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 8)),
            availability: availability,
            lastSeenAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 10)),
            missingSince: date(at: 11, from: statement),
            identity: identity,
            discoveryInspection: discoveryInspection
        )
        do { try image.validateForPersistence() }
        catch {
            throw ServiceError.catalogCorrupt("Stored discovered image metadata is invalid: \(error.localizedDescription)")
        }
        return image
    }

    func bind(_ data: Data?, at index: Int32, to statement: OpaquePointer) -> Int32 {
        guard let data else { return sqlite3_bind_null(statement, index) }
        return data.withUnsafeBytes { bytes in
            sqlite3_bind_blob(statement, index, bytes.baseAddress, Int32(bytes.count), sqliteTransient)
        }
    }

    func bind(_ value: String?, at index: Int32, to statement: OpaquePointer) -> Int32 {
        guard let value else { return sqlite3_bind_null(statement, index) }
        return sqlite3_bind_text(statement, index, value, -1, sqliteTransient)
    }

    func bind(_ date: Date?, at index: Int32, to statement: OpaquePointer) -> Int32 {
        guard let date else { return sqlite3_bind_null(statement, index) }
        return sqlite3_bind_double(statement, index, date.timeIntervalSince1970)
    }

    func bind(_ value: Int64?, at index: Int32, to statement: OpaquePointer) -> Int32 {
        guard let value else { return sqlite3_bind_null(statement, index) }
        return sqlite3_bind_int64(statement, index, value)
    }

    func text(at index: Int32, from statement: OpaquePointer) -> String? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL,
              let bytes = sqlite3_column_text(statement, index) else { return nil }
        return String(cString: bytes)
    }

    func data(at index: Int32, from statement: OpaquePointer) -> Data? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL else { return nil }
        let count = Int(sqlite3_column_bytes(statement, index))
        guard count >= 0 else { return nil }
        if count == 0 { return Data() }
        guard let bytes = sqlite3_column_blob(statement, index) else { return nil }
        return Data(bytes: bytes, count: count)
    }

    func date(at index: Int32, from statement: OpaquePointer) -> Date? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL else { return nil }
        return Date(timeIntervalSince1970: sqlite3_column_double(statement, index))
    }

    /// A Stop must account for sessions older than the bounded history page.
    /// Read the live catalog, including its WAL, without creating or migrating it.
    func hasUnendedClientSessions() throws -> Bool {
        var info = stat()
        guard lstat(catalogURL.path, &info) == 0 else {
            if errno == ENOENT { return false }
            throw ServiceError.catalogCorrupt("Could not inspect the session catalog.")
        }
        guard info.st_mode & S_IFMT == S_IFREG else {
            throw ServiceError.catalogCorrupt("The session catalog must be a regular file.")
        }
        // SQLite's NOFOLLOW also rejects aliases in the parent path, such
        // as /var on macOS. Resolve the parent only. The database itself
        // must still be the regular file we inspected.
        guard let parent = realpath(catalogURL.deletingLastPathComponent().path, nil) else {
            throw ServiceError.catalogCorrupt("Could not resolve the session catalog directory.")
        }
        defer { free(parent) }
        let path = String(cString: parent) + "/" + catalogURL.lastPathComponent
        var database: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX | SQLITE_OPEN_NOFOLLOW
        let status = sqlite3_open_v2(path, &database, flags, nil)
        guard status == SQLITE_OK, let database else {
            if let database { sqlite3_close_v2(database) }
            throw ServiceError.catalogCorrupt("Could not open the session catalog for reading.")
        }
        defer { sqlite3_close_v2(database) }
        sqlite3_busy_timeout(database, 5_000)
        try execute("BEGIN DEFERRED", on: database, operation: .read)
        defer { sqlite3_exec(database, "ROLLBACK", nil, nil, nil) }
        guard try scalarInt32("PRAGMA user_version", on: database, operation: .read) == Self.databaseSchemaVersion else {
            throw ServiceError.catalogCorrupt("Cannot confirm sessions for this catalog version.")
        }
        let result = try scalarInt32(
            """
            SELECT CASE
                WHEN EXISTS (SELECT 1 FROM client_session LIMIT 1 OFFSET \(metadataRecordLimit)) THEN -1
                ELSE EXISTS (SELECT 1 FROM client_session WHERE ended_at IS NULL)
            END
            """,
            on: database, operation: .read
        )
        guard result >= 0 else {
            throw ServiceError.catalogCorrupt("The session catalog exceeds its record limit.")
        }
        var current = stat()
        guard lstat(catalogURL.path, &current) == 0,
              current.st_dev == info.st_dev, current.st_ino == info.st_ino,
              lstat(path, &current) == 0,
              current.st_dev == info.st_dev, current.st_ino == info.st_ino else {
            throw ServiceError.catalogCorrupt("The session catalog changed during the Stop check.")
        }
        return result == 1
    }

    // MARK: - Database lifecycle

    enum DatabaseOperation {
        case read
        case write
    }

    func withDatabase<Result>(
        allowCreate: Bool,
        _ body: (OpaquePointer) throws -> Result
    ) throws -> Result {
        try rejectSymbolicLinkIfPresent(at: catalogURL)

        var database: OpaquePointer?
        var flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        if allowCreate { flags |= SQLITE_OPEN_CREATE }
        let status = sqlite3_open_v2(catalogURL.path, &database, flags, nil)
        guard status == SQLITE_OK, let database else {
            let message = database.map { String(cString: sqlite3_errmsg($0)) } ?? "SQLite could not open the file."
            if let database { sqlite3_close_v2(database) }
            throw sqliteError(code: status, message: message, context: "open the catalog", operation: .read)
        }
        defer { sqlite3_close_v2(database) }

        sqlite3_extended_result_codes(database, 1)
        sqlite3_busy_timeout(database, 5_000)
        guard chmod(catalogURL.path, S_IRUSR | S_IWUSR) == 0 else {
            throw ServiceError.importFailed("Could not restrict the catalog database permissions.")
        }
        return try body(database)
    }

    func configureAndMigrate(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        // Multiple CatalogStore actors can open the same fresh database during
        // daemon startup or tests. Serialize version discovery and the complete
        // migration chain so no connection acts on a pre-lock user_version.
        let schemaMigrationLock = Self.schemaMigrationLocks.lock(for: catalogURL)
        schemaMigrationLock.lock()
        defer { schemaMigrationLock.unlock() }

        try execute("PRAGMA foreign_keys = ON", on: database, operation: operation)
        try verifyIntegrity(of: database)

        let version = try scalarInt32("PRAGMA user_version", on: database, operation: .read)
        guard version >= 0, version <= Self.databaseSchemaVersion else {
            throw ServiceError.catalogCorrupt(
                "Unsupported SQLite catalog schema version \(version); this build supports \(Self.databaseSchemaVersion)."
            )
        }

        if version == 24 {
            // Refuse unsupported layouts before backup or persistent PRAGMAs.
            // The migration repeats this check while holding SQLite's writer
            // lock, so another connection cannot alter the accepted layout.
            try verifySchemaTwentyFourBeforeMigration(in: database)
        }
        if version == 25 {
            // Schema 26 adds a durable operation kind, not a new storage
            // layout. Bind the exact supported predecessor before creating
            // its backup or changing persistent database PRAGMAs.
            try verifySchemaTwentyFiveBeforeMigration(in: database)
        }
        if version == 26 {
            // Metadata-only Windows refresh receipts have a new recovery
            // contract. Refuse unsupported predecessors before the backup.
            try verifySchemaTwentySixBeforeMigration(in: database)
        }
        if version == 27 {
            try verifySchemaTwentySevenBeforeMigration(in: database)
        }

        if version > 0, version < Self.databaseSchemaVersion {
            try createPreMigrationBackup(of: database, fromVersion: version)
        }

        // Configure durability before the first schema/data transaction. WAL is
        // persistent; FULL sync protects both WAL commits and checkpoints. The
        // backup above is taken before any persistent migration-side PRAGMA.
        try execute("PRAGMA journal_mode = WAL", on: database, operation: operation)
        try execute("PRAGMA synchronous = FULL", on: database, operation: operation)
        try execute("PRAGMA wal_autocheckpoint = 1000", on: database, operation: operation)

        var migratedVersion = version
        if migratedVersion == 0 {
            guard try userTableCount(in: database) == 0 else {
                throw ServiceError.catalogCorrupt(
                    "The catalog is an unversioned SQLite database containing unknown tables."
                )
            }
            try migrateFromVersionZero(database, operation: operation)
            migratedVersion = 1
        }
        if migratedVersion == 1 {
            try migrateFromVersionOne(database, operation: operation)
            migratedVersion = 2
        }
        if migratedVersion == 2 {
            try migrateFromVersionTwo(database, operation: operation)
            migratedVersion = 3
        }
        if migratedVersion == 3 {
            try migrateFromVersionThree(database, operation: operation)
            migratedVersion = 4
        }
        if migratedVersion == 4 {
            try migrateFromVersionFour(database, operation: operation)
            migratedVersion = 5
        }
        if migratedVersion == 5 {
            try migrateFromVersionFive(database, operation: operation)
            migratedVersion = 6
        }
        if migratedVersion == 6 {
            try migrateFromVersionSix(database, operation: operation)
            migratedVersion = 7
        }
        if migratedVersion == 7 {
            try migrateFromVersionSeven(database, operation: operation)
            migratedVersion = 8
        }
        if migratedVersion == 8 {
            try migrateFromVersionEight(database, operation: operation)
            migratedVersion = 9
        }
        if migratedVersion == 9 {
            try migrateFromVersionNine(database, operation: operation)
            migratedVersion = 10
        }
        if migratedVersion == 10 {
            try migrateFromVersionTen(database, operation: operation)
            migratedVersion = 11
        }
        if migratedVersion == 11 {
            try migrateFromVersionEleven(database, operation: operation)
            migratedVersion = 12
        }
        if migratedVersion == 12 {
            try migrateFromVersionTwelve(database, operation: operation)
            migratedVersion = 13
        }
        if migratedVersion == 13 {
            try migrateFromVersionThirteen(database, operation: operation)
            migratedVersion = 14
        }
        if migratedVersion == 14 {
            try migrateFromVersionFourteen(database, operation: operation)
            migratedVersion = 15
        }
        if migratedVersion == 15 {
            try migrateFromVersionFifteen(database, operation: operation)
            migratedVersion = 16
        }
        if migratedVersion == 16 {
            try migrateFromVersionSixteen(database, operation: operation)
            migratedVersion = 17
        }
        if migratedVersion == 17 {
            try migrateFromVersionSeventeen(database, operation: operation)
            migratedVersion = 18
        }
        if migratedVersion == 18 {
            try migrateFromVersionEighteen(database, operation: operation)
            migratedVersion = 19
        }
        if migratedVersion == 19 {
            try migrateFromVersionNineteen(database, operation: operation)
            migratedVersion = 20
        }
        if migratedVersion == 20 {
            try migrateFromVersionTwenty(database, operation: operation)
            migratedVersion = 21
        }
        if migratedVersion == 21 {
            try migrateFromVersionTwentyOne(database, operation: operation)
            migratedVersion = 22
        }
        if migratedVersion == 22 {
            try migrateFromVersionTwentyTwo(database, operation: operation)
            migratedVersion = 23
        }
        if migratedVersion == 23 {
            try migrateFromVersionTwentyThree(database, operation: operation)
            migratedVersion = 24
        }
        if migratedVersion == 24 {
            try migrateFromVersionTwentyFour(database, operation: operation)
            migratedVersion = 25
        }
        if migratedVersion == 25 {
            try migrateFromVersionTwentyFive(database, operation: operation)
            migratedVersion = 26
        }
        if migratedVersion == 26 {
            try migrateFromVersionTwentySix(database, operation: operation)
            migratedVersion = 27
        }
        if migratedVersion == 27 {
            try migrateFromVersionTwentySeven(database, operation: operation)
            migratedVersion = 28
        }
        guard migratedVersion == Self.databaseSchemaVersion else {
            throw ServiceError.catalogCorrupt(
                "No migration is available from SQLite schema version \(migratedVersion)."
            )
        }

        try verifyExpectedSchema(in: database)
    }

    private func createPreMigrationBackup(
        of sourceDatabase: OpaquePointer,
        fromVersion: Int32
    ) throws {
        let backupURL = catalogURL.deletingLastPathComponent().appendingPathComponent(
            "\(catalogURL.lastPathComponent).pre-migration-v\(fromVersion)-to-v\(Self.databaseSchemaVersion)"
        )
        let fileManager = FileManager.default
        try rejectSymbolicLinkIfPresent(at: backupURL)
        var existingMetadata = stat()
        if lstat(backupURL.path, &existingMetadata) == 0 {
            try validatePreMigrationBackup(at: backupURL, expectedVersion: fromVersion)
            return
        }
        guard errno == ENOENT else {
            throw ServiceError.importFailed("Could not inspect the pre-migration catalog backup.")
        }

        let descriptor = Darwin.open(
            backupURL.path,
            O_CREAT | O_EXCL | O_RDWR | O_NOFOLLOW,
            S_IRUSR | S_IWUSR
        )
        guard descriptor >= 0 else {
            throw ServiceError.importFailed("Could not securely create the pre-migration catalog backup.")
        }
        guard Darwin.close(descriptor) == 0 else {
            try? fileManager.removeItem(at: backupURL)
            throw ServiceError.importFailed("Could not close the pre-migration catalog backup.")
        }

        var destination: OpaquePointer?
        let openStatus = sqlite3_open_v2(
            backupURL.path,
            &destination,
            SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX,
            nil
        )
        guard openStatus == SQLITE_OK, let destination else {
            let message = destination.map { String(cString: sqlite3_errmsg($0)) } ?? "SQLite could not create the backup."
            if let destination { sqlite3_close_v2(destination) }
            try? fileManager.removeItem(at: backupURL)
            throw ServiceError.importFailed("Could not create the pre-migration catalog backup: \(message).")
        }

        var completed = false
        defer {
            sqlite3_close_v2(destination)
            if !completed { try? fileManager.removeItem(at: backupURL) }
        }
        guard let backup = sqlite3_backup_init(destination, "main", sourceDatabase, "main") else {
            throw ServiceError.importFailed(
                "Could not initialise the pre-migration catalog backup: \(String(cString: sqlite3_errmsg(destination)))."
            )
        }
        let stepStatus = sqlite3_backup_step(backup, -1)
        let finishStatus = sqlite3_backup_finish(backup)
        guard stepStatus == SQLITE_DONE, finishStatus == SQLITE_OK else {
            throw ServiceError.importFailed(
                "Could not complete the pre-migration catalog backup: \(String(cString: sqlite3_errmsg(destination)))."
            )
        }
        // sqlite3_backup copies the source header's WAL mode. A retained backup
        // must remain independently readable without mutable -wal/-shm sidecars.
        try execute("PRAGMA journal_mode = DELETE", on: destination, operation: .write)
        guard sqlite3_db_cacheflush(destination) == SQLITE_OK else {
            throw ServiceError.importFailed("Could not flush the pre-migration catalog backup.")
        }
        completed = true
    }

    private func validatePreMigrationBackup(at url: URL, expectedVersion: Int32) throws {
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == geteuid(),
              (metadata.st_mode & 0o777) == (S_IRUSR | S_IWUSR) else {
            throw ServiceError.catalogCorrupt(
                "The pre-migration catalog backup is not an owner-controlled 0600 regular file."
            )
        }

        var database: OpaquePointer?
        // Older retained backups may carry a WAL-mode header. Immutable URI
        // mode validates their checkpointed main database without creating or
        // trusting mutable sidecar files beside the evidence artifact.
        let immutableURI = url.absoluteString + "?immutable=1"
        let status = sqlite3_open_v2(
            immutableURI,
            &database,
            SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX | SQLITE_OPEN_URI,
            nil
        )
        guard status == SQLITE_OK, let database else {
            let message = database.map { String(cString: sqlite3_errmsg($0)) } ?? "SQLite could not open the backup."
            if let database { sqlite3_close_v2(database) }
            throw ServiceError.catalogCorrupt("The pre-migration catalog backup is invalid: \(message).")
        }
        defer { sqlite3_close_v2(database) }
        sqlite3_extended_result_codes(database, 1)
        sqlite3_busy_timeout(database, 5_000)
        try verifyIntegrity(of: database)
        guard try scalarInt32("PRAGMA user_version", on: database, operation: .read) == expectedVersion else {
            throw ServiceError.catalogCorrupt("The pre-migration catalog backup has an unexpected schema version.")
        }
    }

    private func migrateFromVersionZero(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN EXCLUSIVE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        try execute(
            """
            CREATE TABLE catalog_state (
                singleton INTEGER PRIMARY KEY NOT NULL CHECK (singleton = 1),
                catalog_schema_version INTEGER NOT NULL CHECK (catalog_schema_version > 0),
                revision TEXT NOT NULL CHECK (length(revision) > 0),
                payload BLOB NOT NULL,
                updated_at REAL NOT NULL
            ) WITHOUT ROWID
            """,
            on: database,
            operation: operation
        )
        try execute(
            "PRAGMA user_version = 1",
            on: database,
            operation: operation
        )
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private func migrateFromVersionOne(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN EXCLUSIVE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        try execute(
            """
            CREATE TABLE library_source (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                name TEXT NOT NULL CHECK (length(name) BETWEEN 1 AND 120),
                enabled INTEGER NOT NULL CHECK (enabled IN (0, 1)),
                bookmark BLOB NOT NULL CHECK (length(bookmark) BETWEEN 1 AND 65536),
                bookmark_sha256 TEXT NOT NULL CHECK (length(bookmark_sha256) = 64),
                folder_display_hint TEXT NOT NULL CHECK (length(folder_display_hint) BETWEEN 1 AND 512),
                recursive INTEGER NOT NULL CHECK (recursive IN (0, 1)),
                include_patterns BLOB NOT NULL CHECK (length(include_patterns) BETWEEN 2 AND 8192),
                exclude_patterns BLOB NOT NULL CHECK (length(exclude_patterns) BETWEEN 2 AND 8192),
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                last_scan_attempted_at REAL,
                last_scan_succeeded_at REAL,
                availability TEXT NOT NULL CHECK (
                    availability IN ('unknown', 'available', 'unavailable', 'staleBookmark',
                                     'permissionDenied', 'volumeMissing', 'failed')
                ),
                error_code TEXT CHECK (error_code IS NULL OR length(error_code) <= 128),
                error_message TEXT CHECK (error_message IS NULL OR length(error_message) <= 1024),
                volume_identifier_hint TEXT CHECK (
                    volume_identifier_hint IS NULL OR length(volume_identifier_hint) <= 512
                ),
                bookmark_is_stale INTEGER NOT NULL CHECK (bookmark_is_stale IN (0, 1))
            ) WITHOUT ROWID
            """,
            on: database,
            operation: operation
        )
        try execute(
            "CREATE UNIQUE INDEX library_source_bookmark_digest ON library_source(bookmark_sha256)",
            on: database,
            operation: operation
        )
        try execute(
            """
            CREATE TABLE discovered_library_image (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                source_id TEXT NOT NULL,
                relative_path TEXT NOT NULL CHECK (length(relative_path) BETWEEN 1 AND 255),
                filename TEXT NOT NULL CHECK (length(filename) BETWEEN 1 AND 255),
                byte_count INTEGER NOT NULL CHECK (byte_count > 0),
                modification_date REAL NOT NULL,
                file_resource_identifier BLOB CHECK (
                    file_resource_identifier IS NULL OR length(file_resource_identifier) <= 4096
                ),
                volume_identifier BLOB CHECK (
                    volume_identifier IS NULL OR length(volume_identifier) <= 4096
                ),
                discovered_at REAL NOT NULL,
                FOREIGN KEY(source_id) REFERENCES library_source(id) ON DELETE CASCADE
            ) WITHOUT ROWID
            """,
            on: database,
            operation: operation
        )
        try execute(
            """
            CREATE UNIQUE INDEX discovered_library_image_source_path
            ON discovered_library_image(source_id, relative_path COLLATE NOCASE)
            """,
            on: database,
            operation: operation
        )
        try execute(
            "CREATE INDEX discovered_library_image_filename ON discovered_library_image(filename COLLATE NOCASE)",
            on: database,
            operation: operation
        )
        if failMigrationToVersion == 2 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 2", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private func migrateFromVersionTwo(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN EXCLUSIVE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        let legacyCatalog = try readLegacyCatalogState(from: database)

        let schemaStatements = [
            """
            CREATE TABLE catalog_metadata (
                singleton INTEGER PRIMARY KEY NOT NULL CHECK (singleton = 1),
                document_schema_version INTEGER NOT NULL CHECK (document_schema_version > 0),
                revision TEXT NOT NULL CHECK (length(revision) > 0),
                updated_at REAL NOT NULL
            ) WITHOUT ROWID
            """,
            """
            CREATE TABLE canonical_image (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                content_sha256 TEXT NOT NULL CHECK (length(content_sha256) = 64),
                original_filename TEXT NOT NULL CHECK (length(original_filename) BETWEEN 1 AND 255),
                byte_count INTEGER NOT NULL CHECK (byte_count > 0),
                sort_order INTEGER NOT NULL CHECK (sort_order >= 0),
                imported_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                os_family TEXT NOT NULL,
                display_name TEXT NOT NULL CHECK (length(display_name) BETWEEN 1 AND 255),
                release TEXT CHECK (release IS NULL OR length(release) <= 128),
                architecture TEXT NOT NULL,
                state TEXT NOT NULL CHECK (
                    state IN ('importing', 'ready', 'actionRequired', 'unsupported', 'failed')
                ),
                status_message TEXT CHECK (status_message IS NULL OR length(status_message) <= 4096),
                recommendation TEXT CHECK (recommendation IS NULL OR length(recommendation) <= 4096),
                recipe_id TEXT CHECK (recipe_id IS NULL OR length(recipe_id) <= 255),
                source_integrity_state TEXT CHECK (
                    source_integrity_state IS NULL OR
                    source_integrity_state IN ('unverified', 'verified', 'failed')
                ),
                source_integrity_byte_count INTEGER,
                source_integrity_sha256 TEXT CHECK (
                    source_integrity_sha256 IS NULL OR length(source_integrity_sha256) = 64
                ),
                source_integrity_verified_at REAL,
                extracted_integrity_state TEXT CHECK (
                    extracted_integrity_state IS NULL OR
                    extracted_integrity_state IN ('unverified', 'verified', 'failed')
                ),
                extracted_integrity_present INTEGER NOT NULL CHECK (extracted_integrity_present IN (0, 1)),
                kernel_arguments_present INTEGER NOT NULL CHECK (kernel_arguments_present IN (0, 1)),
                recipe_pack_id TEXT CHECK (
                    recipe_pack_id IS NULL OR length(recipe_pack_id) BETWEEN 1 AND 255
                ),
                recipe_pack_version TEXT CHECK (
                    recipe_pack_version IS NULL OR length(recipe_pack_version) BETWEEN 5 AND 128
                ),
                recipe_pack_manifest_sha256 TEXT CHECK (
                    recipe_pack_manifest_sha256 IS NULL OR length(recipe_pack_manifest_sha256) = 64
                ),
                windows_media_json BLOB CHECK (
                    windows_media_json IS NULL OR length(windows_media_json) BETWEEN 2 AND 65536
                ),
                partition_layout TEXT CHECK (
                    partition_layout IS NULL OR partition_layout IN ('gpt', 'mbr', 'hybrid', 'unknown')
                )
            ) WITHOUT ROWID
            """,
            "CREATE UNIQUE INDEX canonical_image_content_sha256 ON canonical_image(content_sha256)",
            "CREATE INDEX canonical_image_display_name ON canonical_image(display_name COLLATE NOCASE, id)",
            """
            CREATE TABLE image_location (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                canonical_image_id TEXT NOT NULL,
                ownership TEXT NOT NULL CHECK (ownership IN ('managed', 'referenced', 'hybrid')),
                stored_filename TEXT CHECK (stored_filename IS NULL OR length(stored_filename) BETWEEN 1 AND 255),
                bookmark BLOB CHECK (bookmark IS NULL OR length(bookmark) BETWEEN 1 AND 65536),
                bookmark_sha256 TEXT CHECK (bookmark_sha256 IS NULL OR length(bookmark_sha256) = 64),
                volume_identifier_hint TEXT CHECK (
                    volume_identifier_hint IS NULL OR length(volume_identifier_hint) <= 512
                ),
                availability TEXT NOT NULL CHECK (
                    availability IN ('available', 'offline', 'missing', 'changed', 'permissionBlocked')
                ),
                is_primary INTEGER NOT NULL CHECK (is_primary IN (0, 1)),
                verified_at REAL,
                created_at REAL NOT NULL,
                FOREIGN KEY(canonical_image_id) REFERENCES canonical_image(id) ON DELETE CASCADE
            ) WITHOUT ROWID
            """,
            "CREATE INDEX image_location_canonical ON image_location(canonical_image_id, created_at, id)",
            "CREATE UNIQUE INDEX image_location_managed_filename ON image_location(stored_filename) WHERE stored_filename IS NOT NULL",
            "CREATE UNIQUE INDEX image_location_primary ON image_location(canonical_image_id) WHERE is_primary = 1",
            """
            CREATE TABLE image_firmware (
                canonical_image_id TEXT NOT NULL,
                firmware TEXT NOT NULL,
                PRIMARY KEY(canonical_image_id, firmware),
                FOREIGN KEY(canonical_image_id) REFERENCES canonical_image(id) ON DELETE CASCADE
            ) WITHOUT ROWID
            """,
            """
            CREATE TABLE image_observed_firmware (
                canonical_image_id TEXT NOT NULL,
                firmware TEXT NOT NULL CHECK (firmware IN ('bios', 'uefiX64')),
                PRIMARY KEY(canonical_image_id, firmware),
                FOREIGN KEY(canonical_image_id) REFERENCES canonical_image(id) ON DELETE CASCADE
            ) WITHOUT ROWID
            """,
            """
            CREATE TABLE image_required_path (
                canonical_image_id TEXT NOT NULL,
                ordinal INTEGER NOT NULL CHECK (ordinal >= 0),
                relative_path TEXT NOT NULL CHECK (length(relative_path) BETWEEN 1 AND 1024),
                PRIMARY KEY(canonical_image_id, ordinal),
                UNIQUE(canonical_image_id, relative_path),
                FOREIGN KEY(canonical_image_id) REFERENCES canonical_image(id) ON DELETE CASCADE
            ) WITHOUT ROWID
            """,
            """
            CREATE TABLE image_kernel_argument (
                canonical_image_id TEXT NOT NULL,
                ordinal INTEGER NOT NULL CHECK (ordinal >= 0),
                argument TEXT NOT NULL CHECK (length(argument) BETWEEN 1 AND 4096),
                PRIMARY KEY(canonical_image_id, ordinal),
                FOREIGN KEY(canonical_image_id) REFERENCES canonical_image(id) ON DELETE CASCADE
            ) WITHOUT ROWID
            """,
            """
            CREATE TABLE image_asset_integrity (
                canonical_image_id TEXT NOT NULL,
                relative_path TEXT NOT NULL CHECK (length(relative_path) BETWEEN 1 AND 1024),
                byte_count INTEGER NOT NULL CHECK (byte_count >= 0),
                sha256 TEXT NOT NULL CHECK (length(sha256) = 64),
                PRIMARY KEY(canonical_image_id, relative_path),
                FOREIGN KEY(canonical_image_id) REFERENCES canonical_image(id) ON DELETE CASCADE
            ) WITHOUT ROWID
            """,
            """
            CREATE TABLE image_observation (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                canonical_image_id TEXT,
                source_id TEXT,
                kind TEXT NOT NULL CHECK (length(kind) BETWEEN 1 AND 64),
                observed_at REAL NOT NULL,
                original_filename TEXT CHECK (original_filename IS NULL OR length(original_filename) <= 255),
                stored_filename TEXT CHECK (stored_filename IS NULL OR length(stored_filename) <= 255),
                content_sha256 TEXT CHECK (content_sha256 IS NULL OR length(content_sha256) = 64),
                byte_count INTEGER CHECK (byte_count IS NULL OR byte_count >= 0),
                state TEXT CHECK (state IS NULL OR length(state) <= 64),
                message TEXT CHECK (message IS NULL OR length(message) <= 4096),
                FOREIGN KEY(canonical_image_id) REFERENCES canonical_image(id) ON DELETE SET NULL,
                FOREIGN KEY(source_id) REFERENCES library_source(id) ON DELETE SET NULL
            ) WITHOUT ROWID
            """,
            "CREATE INDEX image_observation_image_time ON image_observation(canonical_image_id, observed_at DESC)",
            """
            CREATE TABLE catalog_operation (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                kind TEXT NOT NULL CHECK (length(kind) BETWEEN 1 AND 64),
                phase TEXT NOT NULL CHECK (length(phase) BETWEEN 1 AND 64),
                canonical_image_id TEXT,
                requested_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                completed_at REAL,
                progress_completed INTEGER NOT NULL DEFAULT 0 CHECK (progress_completed >= 0),
                progress_total INTEGER CHECK (progress_total IS NULL OR progress_total >= 0),
                message TEXT CHECK (message IS NULL OR length(message) <= 4096),
                failure_code TEXT CHECK (failure_code IS NULL OR length(failure_code) <= 128),
                retryable INTEGER NOT NULL DEFAULT 0 CHECK (retryable IN (0, 1)),
                FOREIGN KEY(canonical_image_id) REFERENCES canonical_image(id) ON DELETE SET NULL
            ) WITHOUT ROWID
            """,
            "CREATE INDEX catalog_operation_updated ON catalog_operation(updated_at DESC, id)",
            """
            CREATE TABLE boot_profile (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                canonical_image_id TEXT NOT NULL,
                name TEXT NOT NULL CHECK (length(name) BETWEEN 1 AND 120),
                enabled INTEGER NOT NULL CHECK (enabled IN (0, 1)),
                is_default INTEGER NOT NULL CHECK (is_default IN (0, 1)),
                custom_script TEXT CHECK (custom_script IS NULL OR length(custom_script) <= 65536),
                customization_json TEXT CHECK (customization_json IS NULL OR length(customization_json) <= 262144),
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                FOREIGN KEY(canonical_image_id) REFERENCES canonical_image(id) ON DELETE CASCADE
            ) WITHOUT ROWID
            """,
            "CREATE UNIQUE INDEX boot_profile_name ON boot_profile(name COLLATE NOCASE)",
            "CREATE UNIQUE INDEX boot_profile_default ON boot_profile(is_default) WHERE is_default = 1",
            """
            CREATE TABLE boot_profile_firmware (
                profile_id TEXT NOT NULL,
                firmware TEXT NOT NULL,
                PRIMARY KEY(profile_id, firmware),
                FOREIGN KEY(profile_id) REFERENCES boot_profile(id) ON DELETE CASCADE
            ) WITHOUT ROWID
            """,
            """
            CREATE TABLE boot_profile_kernel_argument (
                profile_id TEXT NOT NULL,
                ordinal INTEGER NOT NULL CHECK (ordinal >= 0),
                argument TEXT NOT NULL CHECK (length(argument) BETWEEN 1 AND 4096),
                PRIMARY KEY(profile_id, ordinal),
                FOREIGN KEY(profile_id) REFERENCES boot_profile(id) ON DELETE CASCADE
            ) WITHOUT ROWID
            """,
            """
            CREATE TABLE client_session (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                mac_address TEXT NOT NULL CHECK (length(mac_address) BETWEEN 11 AND 32),
                ip_address TEXT,
                host_name TEXT CHECK (host_name IS NULL OR length(host_name) <= 255),
                architecture TEXT NOT NULL,
                firmware TEXT,
                vendor TEXT CHECK (vendor IS NULL OR length(vendor) <= 255),
                started_at REAL NOT NULL,
                ended_at REAL,
                stage TEXT NOT NULL,
                canonical_image_id TEXT,
                profile_id TEXT,
                bytes_transferred INTEGER NOT NULL CHECK (bytes_transferred >= 0),
                error_description TEXT CHECK (error_description IS NULL OR length(error_description) <= 4096),
                FOREIGN KEY(canonical_image_id) REFERENCES canonical_image(id) ON DELETE SET NULL,
                FOREIGN KEY(profile_id) REFERENCES boot_profile(id) ON DELETE SET NULL
            ) WITHOUT ROWID
            """,
            "CREATE INDEX client_session_started ON client_session(started_at DESC, id)",
            """
            CREATE TABLE client_session_event (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                session_id TEXT NOT NULL,
                sequence TEXT NOT NULL CHECK (length(sequence) > 0),
                timestamp REAL NOT NULL,
                stage TEXT NOT NULL,
                message TEXT NOT NULL CHECK (length(message) BETWEEN 1 AND 4096),
                UNIQUE(session_id, sequence),
                FOREIGN KEY(session_id) REFERENCES client_session(id) ON DELETE CASCADE
            ) WITHOUT ROWID
            """,
            """
            CREATE TABLE boot_recipe (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) BETWEEN 1 AND 255),
                version TEXT NOT NULL CHECK (length(version) BETWEEN 1 AND 64),
                display_name TEXT NOT NULL CHECK (length(display_name) BETWEEN 1 AND 255),
                provider_id TEXT,
                os_family TEXT NOT NULL,
                release_constraint TEXT,
                architecture TEXT NOT NULL,
                strategy TEXT NOT NULL,
                secure_boot_policy TEXT NOT NULL,
                provenance_url TEXT,
                manifest_sha256 TEXT NOT NULL CHECK (length(manifest_sha256) = 64),
                trust_state TEXT NOT NULL,
                enabled INTEGER NOT NULL CHECK (enabled IN (0, 1)),
                installed_at REAL NOT NULL,
                updated_at REAL NOT NULL
            ) WITHOUT ROWID
            """,
            """
            CREATE TABLE media_provider (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) BETWEEN 1 AND 255),
                name TEXT NOT NULL CHECK (length(name) BETWEEN 1 AND 255),
                kind TEXT NOT NULL,
                manifest_url TEXT,
                manifest_sha256 TEXT CHECK (manifest_sha256 IS NULL OR length(manifest_sha256) = 64),
                trust_state TEXT NOT NULL,
                enabled INTEGER NOT NULL CHECK (enabled IN (0, 1)),
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL
            ) WITHOUT ROWID
            """,
            """
            CREATE TABLE compatibility_evidence (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                canonical_image_id TEXT,
                recipe_id TEXT,
                provider_id TEXT,
                kind TEXT NOT NULL,
                state TEXT NOT NULL,
                artifact_path TEXT CHECK (artifact_path IS NULL OR length(artifact_path) <= 2048),
                artifact_sha256 TEXT CHECK (artifact_sha256 IS NULL OR length(artifact_sha256) = 64),
                captured_at REAL NOT NULL,
                expires_at REAL,
                notes TEXT CHECK (notes IS NULL OR length(notes) <= 4096),
                FOREIGN KEY(canonical_image_id) REFERENCES canonical_image(id) ON DELETE SET NULL,
                FOREIGN KEY(recipe_id) REFERENCES boot_recipe(id) ON DELETE SET NULL,
                FOREIGN KEY(provider_id) REFERENCES media_provider(id) ON DELETE SET NULL
            ) WITHOUT ROWID
            """,
            "CREATE INDEX compatibility_evidence_image ON compatibility_evidence(canonical_image_id, captured_at DESC)",
            """
            CREATE TABLE image_category (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                parent_id TEXT,
                name TEXT NOT NULL CHECK (length(name) BETWEEN 1 AND 120),
                sort_order INTEGER NOT NULL,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                UNIQUE(parent_id, name COLLATE NOCASE),
                FOREIGN KEY(parent_id) REFERENCES image_category(id) ON DELETE SET NULL
            ) WITHOUT ROWID
            """,
            """
            CREATE TABLE image_category_membership (
                canonical_image_id TEXT NOT NULL,
                category_id TEXT NOT NULL,
                created_at REAL NOT NULL,
                PRIMARY KEY(canonical_image_id, category_id),
                FOREIGN KEY(canonical_image_id) REFERENCES canonical_image(id) ON DELETE CASCADE,
                FOREIGN KEY(category_id) REFERENCES image_category(id) ON DELETE CASCADE
            ) WITHOUT ROWID
            """,
            """
            CREATE TABLE image_tag (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                name TEXT NOT NULL COLLATE NOCASE CHECK (length(name) BETWEEN 1 AND 64),
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                UNIQUE(name)
            ) WITHOUT ROWID
            """,
            """
            CREATE TABLE image_tag_membership (
                canonical_image_id TEXT NOT NULL,
                tag_id TEXT NOT NULL,
                created_at REAL NOT NULL,
                PRIMARY KEY(canonical_image_id, tag_id),
                FOREIGN KEY(canonical_image_id) REFERENCES canonical_image(id) ON DELETE CASCADE,
                FOREIGN KEY(tag_id) REFERENCES image_tag(id) ON DELETE CASCADE
            ) WITHOUT ROWID
            """,
        ]
        for sql in schemaStatements {
            try execute(sql, on: database, operation: operation)
        }

        try insertMigratedCatalog(legacyCatalog ?? ImageCatalog(), into: database)
        try execute("DROP TABLE catalog_state", on: database, operation: operation)
        if failMigrationToVersion == 3 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 3", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private func migrateFromVersionThree(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN EXCLUSIVE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        try execute(
            "ALTER TABLE boot_profile ADD COLUMN sort_order INTEGER NOT NULL DEFAULT 0 CHECK (sort_order >= 0 AND sort_order < 10000)",
            on: database,
            operation: operation
        )
        try execute(
            "ALTER TABLE boot_profile ADD COLUMN timeout_seconds INTEGER NOT NULL DEFAULT 8 CHECK (timeout_seconds BETWEEN 0 AND 300)",
            on: database,
            operation: operation
        )
        try execute(
            "ALTER TABLE boot_profile ADD COLUMN revision TEXT NOT NULL DEFAULT '1' CHECK (length(revision) > 0)",
            on: database,
            operation: operation
        )
        try execute(
            """
            UPDATE boot_profile
            SET sort_order = (
                SELECT count(*)
                FROM boot_profile AS earlier
                WHERE earlier.is_default > boot_profile.is_default
                   OR (
                       earlier.is_default = boot_profile.is_default
                       AND (
                           earlier.name COLLATE NOCASE < boot_profile.name COLLATE NOCASE
                           OR (
                               earlier.name COLLATE NOCASE = boot_profile.name COLLATE NOCASE
                               AND earlier.id < boot_profile.id
                           )
                       )
                   )
            )
            """,
            on: database,
            operation: operation
        )
        try execute(
            "CREATE INDEX boot_profile_order ON boot_profile(sort_order, name COLLATE NOCASE, id)",
            on: database,
            operation: operation
        )
        if failMigrationToVersion == 4 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 4", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private func migrateFromVersionFour(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN EXCLUSIVE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        try execute(
            "ALTER TABLE library_source ADD COLUMN revision INTEGER NOT NULL DEFAULT 1 CHECK (revision BETWEEN 1 AND 9223372036854775807)",
            on: database,
            operation: operation
        )
        try execute(
            "ALTER TABLE discovered_library_image ADD COLUMN availability TEXT NOT NULL DEFAULT 'available' CHECK (availability IN ('available', 'offline', 'missing', 'changed', 'permissionBlocked'))",
            on: database,
            operation: operation
        )
        try execute(
            "ALTER TABLE discovered_library_image ADD COLUMN last_seen_at REAL NOT NULL DEFAULT 0",
            on: database,
            operation: operation
        )
        try execute(
            "ALTER TABLE discovered_library_image ADD COLUMN missing_since REAL",
            on: database,
            operation: operation
        )
        try execute(
            "UPDATE discovered_library_image SET last_seen_at = discovered_at",
            on: database,
            operation: operation
        )
        try execute(
            "CREATE INDEX discovered_library_image_availability ON discovered_library_image(source_id, availability, relative_path COLLATE NOCASE)",
            on: database,
            operation: operation
        )
        if failMigrationToVersion == 5 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 5", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private func migrateFromVersionFive(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN EXCLUSIVE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        let canonicalColumns = try columnNames("canonical_image", in: database)
        var statements: [String] = []
        if !canonicalColumns.contains("recipe_pack_id") {
            statements.append(
                """
                ALTER TABLE canonical_image ADD COLUMN recipe_pack_id TEXT
                    CHECK (recipe_pack_id IS NULL OR length(recipe_pack_id) BETWEEN 1 AND 255)
                """
            )
        }
        if !canonicalColumns.contains("recipe_pack_version") {
            statements.append(
                """
                ALTER TABLE canonical_image ADD COLUMN recipe_pack_version TEXT
                    CHECK (recipe_pack_version IS NULL OR length(recipe_pack_version) BETWEEN 5 AND 128)
                """
            )
        }
        if !canonicalColumns.contains("recipe_pack_manifest_sha256") {
            statements.append(
                """
                ALTER TABLE canonical_image ADD COLUMN recipe_pack_manifest_sha256 TEXT
                    CHECK (recipe_pack_manifest_sha256 IS NULL OR length(recipe_pack_manifest_sha256) = 64)
                """
            )
        }
        statements.append(contentsOf: [
            """
            CREATE TABLE recipe_pack_state (
                singleton INTEGER PRIMARY KEY NOT NULL CHECK (singleton = 1),
                revision TEXT NOT NULL CHECK (length(revision) > 0)
            ) WITHOUT ROWID
            """,
            "INSERT INTO recipe_pack_state(singleton, revision) VALUES(1, '0')",
            """
            CREATE TABLE recipe_pack (
                pack_id TEXT NOT NULL CHECK (length(pack_id) BETWEEN 1 AND 255),
                version TEXT NOT NULL CHECK (length(version) BETWEEN 5 AND 128),
                manifest_sha256 TEXT NOT NULL CHECK (length(manifest_sha256) = 64),
                publisher_id TEXT NOT NULL CHECK (length(publisher_id) BETWEEN 1 AND 255),
                provenance TEXT NOT NULL CHECK (length(provenance) BETWEEN 1 AND 2048),
                trust_policy TEXT NOT NULL CHECK (trust_policy IN ('bundledApplicationSeal', 'pinnedPublisherKey')),
                signature_algorithm TEXT NOT NULL CHECK (signature_algorithm IN ('applicationBundleSeal', 'ed25519')),
                key_id TEXT NOT NULL CHECK (length(key_id) BETWEEN 1 AND 255),
                lifecycle_state TEXT NOT NULL CHECK (lifecycle_state IN ('installed', 'previous', 'active')),
                manifest_json BLOB NOT NULL CHECK (length(manifest_json) BETWEEN 1 AND 1048576),
                recipe_count INTEGER NOT NULL CHECK (recipe_count BETWEEN 1 AND 512),
                asset_count INTEGER NOT NULL CHECK (asset_count BETWEEN 0 AND 256),
                asset_bytes INTEGER NOT NULL CHECK (asset_bytes BETWEEN 0 AND 67108864),
                release_notes TEXT NOT NULL CHECK (length(release_notes) BETWEEN 1 AND 16384),
                installed_at REAL NOT NULL,
                activated_at REAL,
                PRIMARY KEY(pack_id, version)
            ) WITHOUT ROWID
            """,
            "CREATE UNIQUE INDEX recipe_pack_manifest_digest ON recipe_pack(manifest_sha256)",
            "CREATE UNIQUE INDEX recipe_pack_one_active ON recipe_pack(lifecycle_state) WHERE lifecycle_state = 'active'",
            "CREATE UNIQUE INDEX recipe_pack_one_previous ON recipe_pack(lifecycle_state) WHERE lifecycle_state = 'previous'",
            "CREATE INDEX recipe_pack_listing ON recipe_pack(lifecycle_state DESC, installed_at DESC, pack_id, version)",
            """
            CREATE TABLE recipe_pack_asset (
                pack_id TEXT NOT NULL,
                version TEXT NOT NULL,
                relative_path TEXT NOT NULL CHECK (length(relative_path) BETWEEN 1 AND 2048),
                byte_count INTEGER NOT NULL CHECK (byte_count BETWEEN 1 AND 16777216),
                sha256 TEXT NOT NULL CHECK (length(sha256) = 64),
                PRIMARY KEY(pack_id, version, relative_path),
                FOREIGN KEY(pack_id, version) REFERENCES recipe_pack(pack_id, version) ON DELETE CASCADE
            ) WITHOUT ROWID
            """,
        ])
        for statement in statements {
            try execute(statement, on: database, operation: operation)
        }
        if failMigrationToVersion == 6 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 6", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private func migrateFromVersionSix(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN EXCLUSIVE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        let statements = [
            """
            CREATE TABLE download_state (
                singleton INTEGER PRIMARY KEY NOT NULL CHECK (singleton = 1),
                revision TEXT NOT NULL CHECK (length(revision) > 0)
            ) WITHOUT ROWID
            """,
            "INSERT INTO download_state(singleton, revision) VALUES(1, '0')",
            """
            CREATE TABLE download_provider (
                provider_id TEXT NOT NULL CHECK (length(provider_id) BETWEEN 1 AND 255),
                version TEXT NOT NULL CHECK (length(version) BETWEEN 5 AND 128),
                manifest_sha256 TEXT NOT NULL CHECK (length(manifest_sha256) = 64),
                publisher TEXT NOT NULL CHECK (length(publisher) BETWEEN 1 AND 255),
                provenance TEXT NOT NULL CHECK (length(provenance) BETWEEN 1 AND 2048),
                trust_tier TEXT NOT NULL CHECK (
                    trust_tier IN ('officialBuiltIn', 'officialUserConfigured', 'communitySigned', 'userTrusted')
                ),
                signature_algorithm TEXT NOT NULL CHECK (
                    signature_algorithm IN ('applicationBundleSeal', 'ed25519')
                ),
                key_id TEXT NOT NULL CHECK (length(key_id) BETWEEN 1 AND 255),
                lifecycle_state TEXT NOT NULL CHECK (lifecycle_state IN ('installed', 'previous', 'active')),
                manifest_json BLOB NOT NULL CHECK (length(manifest_json) BETWEEN 1 AND 1048576),
                artifact_count INTEGER NOT NULL CHECK (artifact_count BETWEEN 1 AND 512),
                installed_at REAL NOT NULL,
                activated_at REAL,
                PRIMARY KEY(provider_id, version)
            ) WITHOUT ROWID
            """,
            "CREATE UNIQUE INDEX download_provider_manifest_digest ON download_provider(manifest_sha256)",
            "CREATE UNIQUE INDEX download_provider_one_active ON download_provider(provider_id) WHERE lifecycle_state = 'active'",
            "CREATE UNIQUE INDEX download_provider_one_previous ON download_provider(provider_id) WHERE lifecycle_state = 'previous'",
            "CREATE INDEX download_provider_listing ON download_provider(lifecycle_state, provider_id, version)",
            """
            CREATE TABLE download_job (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                provider_id TEXT NOT NULL,
                provider_version TEXT NOT NULL,
                provider_manifest_sha256 TEXT NOT NULL CHECK (length(provider_manifest_sha256) = 64),
                artifact_id TEXT NOT NULL CHECK (length(artifact_id) BETWEEN 1 AND 255),
                artifact_display_name TEXT NOT NULL CHECK (length(artifact_display_name) BETWEEN 1 AND 255),
                filename TEXT NOT NULL CHECK (length(filename) BETWEEN 1 AND 255),
                destination_mode TEXT NOT NULL CHECK (destination_mode IN ('managedLibrary', 'downloadOnly')),
                automatically_import INTEGER NOT NULL CHECK (automatically_import IN (0, 1)),
                state TEXT NOT NULL CHECK (
                    state IN ('queued', 'preflighting', 'downloading', 'paused', 'verifying',
                              'completed', 'importing', 'failed', 'cancelled', 'interrupted')
                ),
                verification_state TEXT NOT NULL CHECK (verification_state IN ('pending', 'verified', 'failed')),
                expected_byte_count INTEGER NOT NULL CHECK (expected_byte_count > 0),
                received_byte_count INTEGER NOT NULL CHECK (received_byte_count >= 0),
                expected_sha256 TEXT NOT NULL CHECK (length(expected_sha256) = 64),
                actual_sha256 TEXT CHECK (actual_sha256 IS NULL OR length(actual_sha256) = 64),
                source_id TEXT CHECK (source_id IS NULL OR length(source_id) BETWEEN 1 AND 128),
                source_url TEXT CHECK (source_url IS NULL OR length(source_url) <= 2048),
                resolved_url TEXT CHECK (resolved_url IS NULL OR length(resolved_url) <= 2048),
                etag TEXT CHECK (etag IS NULL OR length(etag) <= 512),
                last_modified TEXT CHECK (last_modified IS NULL OR length(last_modified) <= 128),
                retry_count INTEGER NOT NULL CHECK (retry_count BETWEEN 0 AND 16),
                staging_relative_path TEXT NOT NULL CHECK (length(staging_relative_path) BETWEEN 1 AND 1024),
                completed_relative_path TEXT CHECK (
                    completed_relative_path IS NULL OR length(completed_relative_path) BETWEEN 1 AND 1024
                ),
                canonical_image_id TEXT,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                completed_at REAL,
                failure_code TEXT CHECK (failure_code IS NULL OR length(failure_code) <= 128),
                failure_message TEXT CHECK (failure_message IS NULL OR length(failure_message) <= 2048),
                FOREIGN KEY(provider_id, provider_version)
                    REFERENCES download_provider(provider_id, version) ON DELETE RESTRICT,
                FOREIGN KEY(canonical_image_id) REFERENCES canonical_image(id) ON DELETE SET NULL
            ) WITHOUT ROWID
            """,
            "CREATE INDEX download_job_listing ON download_job(updated_at DESC, id)",
            "CREATE INDEX download_job_state ON download_job(state, updated_at, id)",
            """
            CREATE TABLE download_job_event (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                job_id TEXT NOT NULL,
                sequence TEXT NOT NULL CHECK (length(sequence) > 0),
                timestamp REAL NOT NULL,
                kind TEXT NOT NULL,
                message TEXT NOT NULL CHECK (length(message) BETWEEN 1 AND 1024),
                UNIQUE(job_id, sequence),
                FOREIGN KEY(job_id) REFERENCES download_job(id) ON DELETE CASCADE
            ) WITHOUT ROWID
            """,
            "CREATE INDEX download_job_event_order ON download_job_event(job_id, sequence)",
        ]
        for statement in statements {
            try execute(statement, on: database, operation: operation)
        }
        if failMigrationToVersion == 7 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 7", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private func migrateFromVersionSeven(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN EXCLUSIVE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        if !(try columnNames("canonical_image", in: database).contains("windows_media_json")) {
            try execute(
                """
                ALTER TABLE canonical_image ADD COLUMN windows_media_json BLOB
                    CHECK (windows_media_json IS NULL OR length(windows_media_json) BETWEEN 2 AND 65536)
                """,
                on: database,
                operation: operation
            )
        }
        if failMigrationToVersion == 8 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 8", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private func migrateFromVersionEight(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN EXCLUSIVE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        let profileColumns = try columnNames("boot_profile", in: database)
        if !profileColumns.contains("install_mode") {
            try execute(
                "ALTER TABLE boot_profile ADD COLUMN install_mode TEXT NOT NULL DEFAULT 'manual' CHECK (install_mode IN ('manual', 'automated'))",
                on: database,
                operation: operation
            )
        }
        if !profileColumns.contains("automation_adapter") {
            try execute(
                "ALTER TABLE boot_profile ADD COLUMN automation_adapter TEXT",
                on: database,
                operation: operation
            )
        }
        if !profileColumns.contains("automation_pack_id") {
            try execute(
                "ALTER TABLE boot_profile ADD COLUMN automation_pack_id TEXT CHECK (automation_pack_id IS NULL OR length(automation_pack_id) BETWEEN 1 AND 255)",
                on: database,
                operation: operation
            )
        }
        if !profileColumns.contains("automation_pack_version") {
            try execute(
                "ALTER TABLE boot_profile ADD COLUMN automation_pack_version TEXT CHECK (automation_pack_version IS NULL OR length(automation_pack_version) BETWEEN 1 AND 64)",
                on: database,
                operation: operation
            )
        }
        if !profileColumns.contains("automation_pack_manifest_sha256") {
            try execute(
                "ALTER TABLE boot_profile ADD COLUMN automation_pack_manifest_sha256 TEXT CHECK (automation_pack_manifest_sha256 IS NULL OR length(automation_pack_manifest_sha256) = 64)",
                on: database,
                operation: operation
            )
        }
        if !profileColumns.contains("automation_bundle_path") {
            try execute(
                "ALTER TABLE boot_profile ADD COLUMN automation_bundle_path TEXT CHECK (automation_bundle_path IS NULL OR length(automation_bundle_path) BETWEEN 1 AND 1024)",
                on: database,
                operation: operation
            )
        }
        if !profileColumns.contains("automation_bundle_byte_count") {
            try execute(
                "ALTER TABLE boot_profile ADD COLUMN automation_bundle_byte_count INTEGER CHECK (automation_bundle_byte_count IS NULL OR automation_bundle_byte_count > 0)",
                on: database,
                operation: operation
            )
        }
        if !profileColumns.contains("automation_bundle_sha256") {
            try execute(
                "ALTER TABLE boot_profile ADD COLUMN automation_bundle_sha256 TEXT CHECK (automation_bundle_sha256 IS NULL OR length(automation_bundle_sha256) = 64)",
                on: database,
                operation: operation
            )
        }
        if failMigrationToVersion == 9 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 9", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private func migrateFromVersionNine(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        // SQLite cannot widen an existing CHECK constraint in place. Rebuild
        // only the provider table while foreign-key enforcement is temporarily
        // disabled, then verify every relationship before committing.
        try execute("PRAGMA foreign_keys = OFF", on: database, operation: operation)
        defer { try? execute("PRAGMA foreign_keys = ON", on: database, operation: .write) }

        var committed = false
        try execute("BEGIN EXCLUSIVE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        try execute(
            """
            CREATE TABLE download_provider_v10 (
                provider_id TEXT NOT NULL CHECK (length(provider_id) BETWEEN 1 AND 255),
                version TEXT NOT NULL CHECK (length(version) BETWEEN 5 AND 128),
                manifest_sha256 TEXT NOT NULL CHECK (length(manifest_sha256) = 64),
                publisher TEXT NOT NULL CHECK (length(publisher) BETWEEN 1 AND 255),
                provenance TEXT NOT NULL CHECK (length(provenance) BETWEEN 1 AND 2048),
                trust_tier TEXT NOT NULL CHECK (
                    trust_tier IN ('officialBuiltIn', 'officialUserConfigured', 'communitySigned', 'userTrusted')
                ),
                signature_algorithm TEXT NOT NULL CHECK (
                    signature_algorithm IN ('none', 'applicationBundleSeal', 'ed25519')
                ),
                key_id TEXT NOT NULL CHECK (length(key_id) BETWEEN 1 AND 255),
                lifecycle_state TEXT NOT NULL CHECK (lifecycle_state IN ('installed', 'previous', 'active')),
                manifest_json BLOB NOT NULL CHECK (length(manifest_json) BETWEEN 1 AND 1048576),
                artifact_count INTEGER NOT NULL CHECK (artifact_count BETWEEN 1 AND 512),
                installed_at REAL NOT NULL,
                activated_at REAL,
                CHECK (
                    (trust_tier = 'officialBuiltIn'
                        AND signature_algorithm = 'applicationBundleSeal'
                        AND key_id = 'application-bundle')
                    OR (trust_tier IN ('officialUserConfigured', 'communitySigned')
                        AND signature_algorithm = 'ed25519')
                    OR (trust_tier = 'userTrusted'
                        AND signature_algorithm = 'none'
                        AND key_id = 'explicit-local-user-trust')
                ),
                PRIMARY KEY(provider_id, version)
            ) WITHOUT ROWID
            """,
            on: database,
            operation: operation
        )
        try execute(
            """
            INSERT INTO download_provider_v10(
                provider_id, version, manifest_sha256, publisher, provenance,
                trust_tier, signature_algorithm, key_id, lifecycle_state,
                manifest_json, artifact_count, installed_at, activated_at
            )
            SELECT provider_id, version, manifest_sha256, publisher, provenance,
                   trust_tier,
                   CASE WHEN trust_tier = 'userTrusted'
                        AND signature_algorithm = 'ed25519'
                        AND key_id = 'explicit-local-user-trust'
                        THEN 'none'
                        ELSE signature_algorithm
                   END,
                   key_id, lifecycle_state,
                   manifest_json, artifact_count, installed_at, activated_at
            FROM download_provider
            """,
            on: database,
            operation: operation
        )
        try execute("DROP TABLE download_provider", on: database, operation: operation)
        try execute(
            "ALTER TABLE download_provider_v10 RENAME TO download_provider",
            on: database,
            operation: operation
        )
        for statement in [
            "CREATE UNIQUE INDEX download_provider_manifest_digest ON download_provider(manifest_sha256)",
            "CREATE UNIQUE INDEX download_provider_one_active ON download_provider(provider_id) WHERE lifecycle_state = 'active'",
            "CREATE UNIQUE INDEX download_provider_one_previous ON download_provider(provider_id) WHERE lifecycle_state = 'previous'",
            "CREATE INDEX download_provider_listing ON download_provider(lifecycle_state, provider_id, version)",
        ] {
            try execute(statement, on: database, operation: operation)
        }
        guard try scalarInt32(
            "SELECT count(*) FROM pragma_foreign_key_check",
            on: database,
            operation: .read
        ) == 0 else {
            throw ServiceError.catalogCorrupt("SQLite schema 10 migration produced an invalid relationship.")
        }
        if failMigrationToVersion == 10 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 10", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private func migrateFromVersionTen(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN IMMEDIATE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        try execute(
            """
            CREATE TABLE source_observation_identity (
                observation_id TEXT PRIMARY KEY NOT NULL CHECK (length(observation_id) = 36),
                observation_fingerprint_sha256 TEXT NOT NULL CHECK (
                    length(observation_fingerprint_sha256) = 64
                    AND lower(observation_fingerprint_sha256) = observation_fingerprint_sha256
                    AND observation_fingerprint_sha256 NOT GLOB '*[^0-9a-f]*'
                ),
                state TEXT NOT NULL CHECK (state IN ('verifiedUnmatched', 'attached', 'stale')),
                content_sha256 TEXT NOT NULL CHECK (
                    length(content_sha256) = 64
                    AND lower(content_sha256) = content_sha256
                    AND content_sha256 NOT GLOB '*[^0-9a-f]*'
                ),
                verified_byte_count INTEGER NOT NULL CHECK (verified_byte_count > 0),
                verified_at REAL NOT NULL,
                matched_canonical_image_id TEXT CHECK (
                    matched_canonical_image_id IS NULL OR length(matched_canonical_image_id) = 36
                ),
                image_location_id TEXT UNIQUE CHECK (
                    image_location_id IS NULL OR length(image_location_id) = 36
                ),
                FOREIGN KEY(observation_id) REFERENCES discovered_library_image(id) ON DELETE CASCADE,
                FOREIGN KEY(matched_canonical_image_id) REFERENCES canonical_image(id) ON DELETE SET NULL,
                FOREIGN KEY(image_location_id) REFERENCES image_location(id) ON DELETE SET NULL,
                CHECK (
                    (state = 'verifiedUnmatched'
                        AND matched_canonical_image_id IS NULL
                        AND image_location_id IS NULL)
                    OR (state = 'attached'
                        AND matched_canonical_image_id IS NOT NULL
                        AND image_location_id IS NOT NULL)
                    OR (state = 'stale'
                        AND ((matched_canonical_image_id IS NULL AND image_location_id IS NULL)
                            OR (matched_canonical_image_id IS NOT NULL AND image_location_id IS NOT NULL)))
                )
            ) WITHOUT ROWID
            """,
            on: database,
            operation: operation
        )
        try execute(
            """
            CREATE TABLE source_observation_reconciliation_receipt (
                command_id TEXT PRIMARY KEY NOT NULL CHECK (length(command_id) = 36),
                source_id TEXT NOT NULL CHECK (length(source_id) = 36),
                observation_id TEXT NOT NULL CHECK (length(observation_id) = 36),
                expected_source_revision INTEGER NOT NULL CHECK (
                    expected_source_revision > 0
                    AND expected_source_revision < 9223372036854775807
                ),
                bookmark_sha256 TEXT NOT NULL CHECK (
                    length(bookmark_sha256) = 64
                    AND lower(bookmark_sha256) = bookmark_sha256
                    AND bookmark_sha256 NOT GLOB '*[^0-9a-f]*'
                ),
                result_json BLOB NOT NULL CHECK (
                    length(result_json) > 0 AND length(result_json) <= 65536
                ),
                commit_decided_at REAL NOT NULL
            ) WITHOUT ROWID
            """,
            on: database,
            operation: operation
        )
        try execute(
            "CREATE INDEX source_observation_reconciliation_receipt_time ON source_observation_reconciliation_receipt(commit_decided_at, command_id)",
            on: database,
            operation: operation
        )
        try execute(
            "CREATE INDEX source_observation_identity_content_match ON source_observation_identity(content_sha256, verified_byte_count, state)",
            on: database,
            operation: operation
        )
        try execute(
            "CREATE INDEX source_observation_identity_canonical ON source_observation_identity(matched_canonical_image_id, state) WHERE matched_canonical_image_id IS NOT NULL",
            on: database,
            operation: operation
        )
        try createSourceObservationDeleteTriggers(database, operation: operation)
        if failMigrationToVersion == 11 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 11", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private func createSourceObservationDeleteTriggers(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        // Clear both sides of the paired attachment before SET NULL runs. This
        // preserves the strict row shape while deletion leaves the observation's
        // old verification evidence available for a later explicit recheck.
        try execute(
            """
            CREATE TRIGGER source_observation_identity_location_delete
            BEFORE DELETE ON image_location
            FOR EACH ROW BEGIN
                UPDATE source_observation_identity
                SET state = 'stale', matched_canonical_image_id = NULL, image_location_id = NULL
                WHERE image_location_id = OLD.id;
            END
            """,
            on: database,
            operation: operation
        )
        try execute(
            """
            CREATE TRIGGER source_observation_identity_canonical_delete
            BEFORE DELETE ON canonical_image
            FOR EACH ROW BEGIN
                UPDATE source_observation_identity
                SET state = 'stale', matched_canonical_image_id = NULL, image_location_id = NULL
                WHERE matched_canonical_image_id = OLD.id;
            END
            """,
            on: database,
            operation: operation
        )
    }

    private func migrateFromVersionEleven(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN IMMEDIATE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        for statement in [
            """
            ALTER TABLE source_observation_reconciliation_receipt
            ADD COLUMN request_intent TEXT NOT NULL DEFAULT 'verifyOnly'
                CHECK (request_intent IN ('verifyOnly', 'addReference'))
            """,
            """
            ALTER TABLE source_observation_reconciliation_receipt
            ADD COLUMN expected_observation_fingerprint_sha256 TEXT
                CHECK (expected_observation_fingerprint_sha256 IS NULL
                    OR length(expected_observation_fingerprint_sha256) = 64)
            """,
            """
            ALTER TABLE source_observation_reconciliation_receipt
            ADD COLUMN expected_content_sha256 TEXT
                CHECK (expected_content_sha256 IS NULL OR length(expected_content_sha256) = 64)
            """,
            """
            ALTER TABLE source_observation_reconciliation_receipt
            ADD COLUMN expected_verified_byte_count INTEGER
                CHECK (expected_verified_byte_count IS NULL OR expected_verified_byte_count > 0)
            """,
        ] {
            try execute(statement, on: database, operation: operation)
        }
        if failMigrationToVersion == 12 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 12", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private func migrateFromVersionTwelve(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN IMMEDIATE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        try execute(
            """
            ALTER TABLE library_source
            ADD COLUMN sort_order INTEGER NOT NULL DEFAULT 0 CHECK (sort_order >= 0)
            """,
            on: database,
            operation: operation
        )
        try execute(
            """
            WITH ordered AS (
                SELECT id, ROW_NUMBER() OVER (ORDER BY name COLLATE NOCASE, id) - 1 AS position
                FROM library_source
            )
            UPDATE library_source
            SET sort_order = (
                SELECT position FROM ordered WHERE ordered.id = library_source.id
            )
            """,
            on: database,
            operation: operation
        )
        if failMigrationToVersion == 13 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 13", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private func migrateFromVersionThirteen(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN IMMEDIATE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        if !(try columnNames("canonical_image", in: database).contains("partition_layout")) {
            try execute(
                """
                ALTER TABLE canonical_image
                ADD COLUMN partition_layout TEXT
                    CHECK (partition_layout IS NULL OR partition_layout IN ('gpt', 'mbr', 'hybrid', 'unknown'))
                """,
                on: database,
                operation: operation
            )
        }
        if failMigrationToVersion == 14 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 14", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private func migrateFromVersionFourteen(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN IMMEDIATE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        try execute(
            """
            CREATE TABLE IF NOT EXISTS image_observed_firmware (
                canonical_image_id TEXT NOT NULL,
                firmware TEXT NOT NULL CHECK (firmware IN ('bios', 'uefiX64')),
                PRIMARY KEY(canonical_image_id, firmware),
                FOREIGN KEY(canonical_image_id) REFERENCES canonical_image(id) ON DELETE CASCADE
            ) WITHOUT ROWID
            """,
            on: database,
            operation: operation
        )
        if failMigrationToVersion == 15 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 15", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private func migrateFromVersionFifteen(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN IMMEDIATE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        try execute(
            """
            CREATE TABLE IF NOT EXISTS windows_driver_source (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                source_kind TEXT NOT NULL CHECK (source_kind IN ('extractedDirectory', 'selfExtractingExecutable')),
                source_name TEXT NOT NULL CHECK (length(source_name) BETWEEN 1 AND 255),
                display_hint TEXT NOT NULL CHECK (length(display_hint) BETWEEN 1 AND 512),
                source_sha256 TEXT NOT NULL CHECK (
                    length(source_sha256) = 64
                    AND lower(source_sha256) = source_sha256
                    AND source_sha256 NOT GLOB '*[^0-9a-f]*'
                ),
                source_byte_count INTEGER NOT NULL CHECK (source_byte_count > 0),
                disposition TEXT NOT NULL CHECK (disposition IN ('inventoryReady', 'requiresExtraction', 'noDriverINF')),
                inf_record_count INTEGER NOT NULL CHECK (inf_record_count BETWEEN 0 AND 1024),
                executable_record_count INTEGER NOT NULL CHECK (executable_record_count BETWEEN 0 AND 1024),
                architecture_count INTEGER NOT NULL CHECK (architecture_count BETWEEN 0 AND 64),
                hardware_id_count INTEGER NOT NULL CHECK (hardware_id_count BETWEEN 0 AND 16384),
                inspected_at REAL NOT NULL,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                revision INTEGER NOT NULL CHECK (revision > 0),
                CHECK (source_kind != 'selfExtractingExecutable' OR disposition = 'requiresExtraction'),
                CHECK (disposition != 'noDriverINF' OR inf_record_count = 0),
                CHECK (inspected_at <= updated_at)
            ) WITHOUT ROWID
            """,
            on: database,
            operation: operation
        )
        try execute(
            "CREATE INDEX windows_driver_source_updated ON windows_driver_source(updated_at DESC, id)",
            on: database,
            operation: operation
        )
        if failMigrationToVersion == 16 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 16", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private func migrateFromVersionSixteen(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN IMMEDIATE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        try execute(
            """
            ALTER TABLE library_source
            ADD COLUMN access_policy TEXT NOT NULL DEFAULT 'persistedBookmark'
                CHECK (access_policy IN ('persistedBookmark', 'askEveryTime'))
            """,
            on: database,
            operation: operation
        )
        try execute(
            """
            ALTER TABLE library_source
            ADD COLUMN access_released INTEGER NOT NULL DEFAULT 0
                CHECK (access_released IN (0, 1))
            """,
            on: database,
            operation: operation
        )
        if failMigrationToVersion == 17 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 17", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private func migrateFromVersionSeventeen(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN IMMEDIATE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        let profileColumns = try columnNames("boot_profile", in: database)
        if !profileColumns.contains("customization_json") {
            try execute(
                "ALTER TABLE boot_profile ADD COLUMN customization_json TEXT CHECK (customization_json IS NULL OR length(customization_json) <= 262144)",
                on: database,
                operation: operation
            )
        }
        if failMigrationToVersion == 18 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 18", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    /// Schema 18 -> 19: canonical_image.content_sha256 becomes nullable so the
    /// metadata-fast referenced admission (pendingVerification) can persist a
    /// canonical image whose exact content digest is not yet known. SQLite
    /// cannot drop a column constraint in place, so the table is rebuilt.
    private func migrateFromVersionEighteen(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        // The table rebuilds DROP the legacy tables; with foreign keys
        // enabled the DROP cascades into image_location and the identity
        // rows. PRAGMA foreign_keys is a no-op inside a transaction, so it
        // is toggled around the migration's transaction.
        try execute("PRAGMA foreign_keys = OFF", on: database, operation: operation)
        var committed = false
        defer {
            if !committed { try? execute("PRAGMA foreign_keys = ON", on: database, operation: .write) }
        }
        try execute("BEGIN IMMEDIATE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        // SQLite reparses triggers on RENAME. Neither trigger can reference
        // the identity table during the gap between its DROP and replacement.
        try execute("DROP TRIGGER source_observation_identity_location_delete", on: database, operation: operation)
        try execute("DROP TRIGGER source_observation_identity_canonical_delete", on: database, operation: operation)
        try execute("DROP INDEX IF EXISTS canonical_image_display_name", on: database, operation: operation)
        try execute("DROP INDEX IF EXISTS canonical_image_content_sha256", on: database, operation: operation)
        try execute(
            """
            CREATE TABLE canonical_image_v19 (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                content_sha256 TEXT CHECK (
                    content_sha256 IS NULL OR
                    (length(content_sha256) = 64 AND lower(content_sha256) = content_sha256)
                ),
                original_filename TEXT NOT NULL CHECK (length(original_filename) BETWEEN 1 AND 255),
                byte_count INTEGER NOT NULL CHECK (byte_count > 0),
                sort_order INTEGER NOT NULL CHECK (sort_order >= 0),
                imported_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                os_family TEXT NOT NULL,
                display_name TEXT NOT NULL CHECK (length(display_name) BETWEEN 1 AND 255),
                release TEXT CHECK (release IS NULL OR length(release) <= 128),
                architecture TEXT NOT NULL,
                state TEXT NOT NULL CHECK (
                    state IN ('importing', 'ready', 'actionRequired', 'unsupported', 'failed')
                ),
                status_message TEXT CHECK (status_message IS NULL OR length(status_message) <= 4096),
                recommendation TEXT CHECK (recommendation IS NULL OR length(recommendation) <= 4096),
                recipe_id TEXT CHECK (recipe_id IS NULL OR length(recipe_id) <= 255),
                source_integrity_state TEXT CHECK (
                    source_integrity_state IS NULL OR
                    source_integrity_state IN ('unverified', 'verified', 'failed')
                ),
                source_integrity_byte_count INTEGER,
                source_integrity_sha256 TEXT CHECK (
                    source_integrity_sha256 IS NULL OR length(source_integrity_sha256) = 64
                ),
                source_integrity_verified_at REAL,
                extracted_integrity_state TEXT CHECK (
                    extracted_integrity_state IS NULL OR
                    extracted_integrity_state IN ('unverified', 'verified', 'failed')
                ),
                extracted_integrity_present INTEGER NOT NULL CHECK (extracted_integrity_present IN (0, 1)),
                kernel_arguments_present INTEGER NOT NULL CHECK (kernel_arguments_present IN (0, 1)),
                recipe_pack_id TEXT CHECK (
                    recipe_pack_id IS NULL OR length(recipe_pack_id) BETWEEN 1 AND 255
                ),
                recipe_pack_version TEXT CHECK (
                    recipe_pack_version IS NULL OR length(recipe_pack_version) BETWEEN 5 AND 128
                ),
                recipe_pack_manifest_sha256 TEXT CHECK (
                    recipe_pack_manifest_sha256 IS NULL OR length(recipe_pack_manifest_sha256) = 64
                ),
                windows_media_json BLOB CHECK (
                    windows_media_json IS NULL OR length(windows_media_json) BETWEEN 2 AND 65536
                ),
                partition_layout TEXT CHECK (
                    partition_layout IS NULL OR partition_layout IN ('gpt', 'mbr', 'hybrid', 'unknown')
                )
            ) WITHOUT ROWID
            """,
            on: database,
            operation: operation
        )
        try execute(
            """
            INSERT INTO canonical_image_v19 SELECT * FROM canonical_image
            """,
            on: database,
            operation: operation
        )
        try execute("DROP TABLE canonical_image", on: database, operation: operation)
        try execute(
            "ALTER TABLE canonical_image_v19 RENAME TO canonical_image",
            on: database,
            operation: operation
        )
        try execute(
            "CREATE UNIQUE INDEX canonical_image_content_sha256 ON canonical_image(content_sha256)",
            on: database,
            operation: operation
        )
        try execute(
            "CREATE INDEX canonical_image_display_name ON canonical_image(display_name COLLATE NOCASE, id)",
            on: database,
            operation: operation
        )
        // The identity table also requires a nullable content digest and the
        // pendingVerification state for the metadata-fast admission; rebuild it
        // with the same column order so the copy is positional.
        try execute(
            "DROP INDEX IF EXISTS source_observation_identity_content_match",
            on: database,
            operation: operation
        )
        try execute(
            "DROP INDEX IF EXISTS source_observation_identity_canonical",
            on: database,
            operation: operation
        )
        try execute(
            """
            CREATE TABLE source_observation_identity_v19 (
                observation_id TEXT PRIMARY KEY NOT NULL CHECK (length(observation_id) = 36),
                observation_fingerprint_sha256 TEXT NOT NULL CHECK (
                    length(observation_fingerprint_sha256) = 64
                    AND lower(observation_fingerprint_sha256) = observation_fingerprint_sha256
                    AND observation_fingerprint_sha256 NOT GLOB '*[^0-9a-f]*'
                ),
                state TEXT NOT NULL CHECK (
                    state IN ('verifiedUnmatched', 'pendingVerification', 'attached', 'stale')
                ),
                content_sha256 TEXT CHECK (
                    content_sha256 IS NULL OR (
                        length(content_sha256) = 64
                        AND lower(content_sha256) = content_sha256
                        AND content_sha256 NOT GLOB '*[^0-9a-f]*'
                    )
                ),
                verified_byte_count INTEGER NOT NULL CHECK (verified_byte_count > 0),
                verified_at REAL NOT NULL,
                matched_canonical_image_id TEXT CHECK (
                    matched_canonical_image_id IS NULL OR length(matched_canonical_image_id) = 36
                ),
                image_location_id TEXT UNIQUE CHECK (
                    image_location_id IS NULL OR length(image_location_id) = 36
                ),
                FOREIGN KEY(observation_id) REFERENCES discovered_library_image(id) ON DELETE CASCADE,
                FOREIGN KEY(matched_canonical_image_id) REFERENCES canonical_image(id) ON DELETE SET NULL,
                FOREIGN KEY(image_location_id) REFERENCES image_location(id) ON DELETE SET NULL,
                CHECK (
                    (state = 'verifiedUnmatched'
                        AND matched_canonical_image_id IS NULL
                        AND image_location_id IS NULL)
                    OR (state IN ('pendingVerification', 'attached')
                        AND matched_canonical_image_id IS NOT NULL
                        AND image_location_id IS NOT NULL)
                    OR (state = 'stale'
                        AND ((matched_canonical_image_id IS NULL AND image_location_id IS NULL)
                            OR (matched_canonical_image_id IS NOT NULL AND image_location_id IS NOT NULL)))
                )
            ) WITHOUT ROWID
            """,
            on: database,
            operation: operation
        )
        try execute(
            """
            INSERT INTO source_observation_identity_v19 SELECT * FROM source_observation_identity
            """,
            on: database,
            operation: operation
        )
        try execute("DROP TABLE source_observation_identity", on: database, operation: operation)
        try execute(
            "ALTER TABLE source_observation_identity_v19 RENAME TO source_observation_identity",
            on: database,
            operation: operation
        )
        try createSourceObservationDeleteTriggers(database, operation: operation)
        try execute(
            "CREATE INDEX source_observation_identity_content_match ON source_observation_identity(content_sha256, verified_byte_count, state)",
            on: database,
            operation: operation
        )
        try execute(
            "CREATE INDEX source_observation_identity_canonical ON source_observation_identity(matched_canonical_image_id, state) WHERE matched_canonical_image_id IS NOT NULL",
            on: database,
            operation: operation
        )
        // The table swaps run with enforcement disabled. Check the resulting
        // relationships while the original tables can still be recovered.
        guard try scalarInt32(
            "SELECT EXISTS(SELECT 1 FROM pragma_foreign_key_check)",
            on: database,
            operation: .read
        ) == 0 else {
            throw ServiceError.catalogCorrupt("SQLite schema 19 migration found an invalid relationship.")
        }
        if failMigrationToVersion == 19 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 19", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
        try execute("PRAGMA foreign_keys = ON", on: database, operation: operation)
    }

    /// Schema 20: `client_session.failure_insight` — the structured
    /// on-device boot-failure diagnosis (JSON-encoded `GemmaFailureVerdict`)
    /// produced by the daemon's session lifecycle for failed sessions.
    private func migrateFromVersionNineteen(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN EXCLUSIVE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        try execute(
            "ALTER TABLE client_session ADD COLUMN failure_insight TEXT",
            on: database,
            operation: operation
        )
        if failMigrationToVersion == 20 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 20", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
        try execute("PRAGMA foreign_keys = ON", on: database, operation: operation)
    }

    /// Schema 21: persist the Windows source-access policy on each boot
    /// profile. Older builds carried this value in memory but omitted it from
    /// the normalized catalog, so a restart silently restored the
    /// authenticated-session default.
    private func migrateFromVersionTwenty(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN EXCLUSIVE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        let profileColumns = try columnNames("boot_profile", in: database)
        if !profileColumns.contains("windows_smb_mode") {
            try execute(
                "ALTER TABLE boot_profile ADD COLUMN windows_smb_mode TEXT NOT NULL DEFAULT 'authenticatedSession' CHECK (windows_smb_mode IN ('authenticatedSession', 'notRequired', 'guestLabNonQualifying'))",
                on: database,
                operation: operation
            )
        }
        if failMigrationToVersion == 21 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 21", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    /// Schema 22: persist the typed Windows/OS setup payload edited on each
    /// boot profile. The domain model and editor already retained this value
    /// in memory, but schema 21 silently discarded it at every app restart.
    private func migrateFromVersionTwentyOne(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN EXCLUSIVE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        let profileColumns = try columnNames("boot_profile", in: database)
        if !profileColumns.contains("unattended_payload_json") {
            try execute(
                "ALTER TABLE boot_profile ADD COLUMN unattended_payload_json TEXT CHECK (unattended_payload_json IS NULL OR length(unattended_payload_json) BETWEEN 1 AND 262144)",
                on: database,
                operation: operation
            )
        }
        if failMigrationToVersion == 22 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 22", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    /// Schema 23: retain the complete versioned deployment-run identity issued
    /// by the helper for each client session. Existing rows remain NULL and are
    /// deliberately not grouped by inferred timing or network attributes.
    private func migrateFromVersionTwentyTwo(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN EXCLUSIVE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }
        let sessionColumns = try columnNames("client_session", in: database)
        if !sessionColumns.contains("deployment_run_identity") {
            try execute(
                "ALTER TABLE client_session ADD COLUMN deployment_run_identity TEXT CHECK (deployment_run_identity IS NULL OR length(deployment_run_identity) BETWEEN 1 AND 4096)",
                on: database,
                operation: operation
            )
        }
        if failMigrationToVersion == 23 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 23", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    /// Schema 24: retain only a coarse deterministic watched-folder family
    /// bound to the exact observation/revision, plus independently nullable
    /// canonical deterministic and bounded advisory presentation metadata.
    private func migrateFromVersionTwentyThree(
        _ database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN EXCLUSIVE", on: database, operation: operation)
        defer {
            if !committed { try? execute("ROLLBACK", on: database, operation: .write) }
        }

        try execute(
            """
            ALTER TABLE canonical_image
            ADD COLUMN detected_base_family TEXT CHECK (
                detected_base_family IS NULL OR detected_base_family IN (
                    'ubuntu', 'debian', 'fedora', 'archLinux', 'custom',
                    'windows10', 'windows11', 'unknown'
                )
            )
            """,
            on: database,
            operation: operation
        )
        try execute(
            """
            ALTER TABLE canonical_image
            ADD COLUMN gemma_assessment_json BLOB CHECK (
                gemma_assessment_json IS NULL OR length(gemma_assessment_json) BETWEEN 2 AND 16384
            )
            """,
            on: database,
            operation: operation
        )
        try execute(
            """
            ALTER TABLE discovered_library_image
            ADD COLUMN discovery_inspection_state TEXT NOT NULL DEFAULT 'unavailable'
                CHECK (discovery_inspection_state IN ('unavailable', 'inspected'))
            """,
            on: database,
            operation: operation
        )
        try execute(
            """
            ALTER TABLE discovered_library_image
            ADD COLUMN discovery_family TEXT CHECK (
                discovery_family IS NULL OR discovery_family IN ('windows', 'linux', 'unknown')
            )
            """,
            on: database,
            operation: operation
        )
        try execute(
            """
            ALTER TABLE discovered_library_image
            ADD COLUMN discovery_source_revision INTEGER CHECK (
                discovery_source_revision IS NULL OR
                discovery_source_revision BETWEEN 1 AND 9223372036854775807
            )
            """,
            on: database,
            operation: operation
        )
        try execute(
            """
            ALTER TABLE discovered_library_image
            ADD COLUMN discovery_observation_fingerprint_sha256 TEXT
                CHECK (
                    discovery_observation_fingerprint_sha256 IS NULL OR (
                        length(discovery_observation_fingerprint_sha256) = 64
                        AND lower(discovery_observation_fingerprint_sha256)
                            = discovery_observation_fingerprint_sha256
                        AND discovery_observation_fingerprint_sha256 NOT GLOB '*[^0-9a-f]*'
                    )
                )
                CHECK (
                    (discovery_inspection_state = 'unavailable'
                        AND discovery_family IS NULL
                        AND discovery_source_revision IS NULL
                        AND discovery_observation_fingerprint_sha256 IS NULL)
                    OR
                    (discovery_inspection_state = 'inspected'
                        AND discovery_family IS NOT NULL
                        AND discovery_source_revision IS NOT NULL
                        AND discovery_observation_fingerprint_sha256 IS NOT NULL)
                )
            """,
            on: database,
            operation: operation
        )
        if failMigrationToVersion == 24 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 24", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private static let folderGenerationTables: Set<String> = [
        "library_source_reconciler", "library_source_scan_generation", "library_source_scan_item",
    ]

    /// Exact additive DDL is checked independently from the preserved v24
    /// manifest. Both supported historical v24 lineages remain accepted; no
    /// runtime-generated schema digest is learned or trusted.
    private static let folderGenerationSchema: [String: String] = [
        "library_source_reconciler": """
            CREATE TABLE library_source_reconciler (
                source_id TEXT PRIMARY KEY NOT NULL CHECK (length(source_id) = 36),
                authority_json BLOB NOT NULL CHECK (length(authority_json) BETWEEN 1 AND 65536),
                receipt_json BLOB NOT NULL CHECK (length(receipt_json) BETWEEN 1 AND 65536),
                FOREIGN KEY(source_id) REFERENCES library_source(id) ON DELETE CASCADE
            ) WITHOUT ROWID
            """,
        "library_source_scan_generation": """
            CREATE TABLE library_source_scan_generation (
                generation_id TEXT PRIMARY KEY NOT NULL CHECK (length(generation_id) = 36),
                source_id TEXT NOT NULL CHECK (length(source_id) = 36),
                state TEXT NOT NULL CHECK (state IN ('running', 'completed', 'cancelled', 'failed', 'interrupted')),
                started_at REAL NOT NULL,
                generation_json BLOB NOT NULL CHECK (length(generation_json) BETWEEN 1 AND 65536),
                receipt_json BLOB CHECK (receipt_json IS NULL OR length(receipt_json) BETWEEN 1 AND 65536),
                FOREIGN KEY(source_id) REFERENCES library_source(id) ON DELETE CASCADE,
                CHECK ((state = 'completed') = (receipt_json IS NOT NULL))
            ) WITHOUT ROWID
            """,
        "library_source_scan_item": """
            CREATE TABLE library_source_scan_item (
                generation_id TEXT NOT NULL CHECK (length(generation_id) = 36),
                observation_id TEXT NOT NULL CHECK (length(observation_id) = 36),
                relative_path TEXT NOT NULL CHECK (length(relative_path) BETWEEN 1 AND 255),
                relative_path_key TEXT NOT NULL CHECK (length(relative_path_key) BETWEEN 1 AND 1024),
                filesystem_identity_sha256 TEXT CHECK (filesystem_identity_sha256 IS NULL OR (
                    length(filesystem_identity_sha256) = 64 AND
                    filesystem_identity_sha256 NOT GLOB '*[^0-9a-f]*'
                )),
                payload BLOB NOT NULL CHECK (length(payload) BETWEEN 1 AND 65536),
                PRIMARY KEY(generation_id, relative_path_key),
                FOREIGN KEY(generation_id) REFERENCES library_source_scan_generation(generation_id) ON DELETE CASCADE
            ) WITHOUT ROWID
            """,
        "library_source_one_running_generation": """
            CREATE UNIQUE INDEX library_source_one_running_generation
            ON library_source_scan_generation(source_id) WHERE state = 'running'
            """,
        "library_source_generation_history": """
            CREATE INDEX library_source_generation_history
            ON library_source_scan_generation(source_id, started_at DESC, generation_id)
            """,
        "library_source_scan_item_identity": """
            CREATE UNIQUE INDEX library_source_scan_item_identity
            ON library_source_scan_item(generation_id, observation_id)
            """,
        "library_source_scan_item_filesystem": """
            CREATE INDEX library_source_scan_item_filesystem
            ON library_source_scan_item(generation_id, filesystem_identity_sha256)
            """,
    ]

    private func migrateFromVersionTwentyFour(
        _ database: OpaquePointer, operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN EXCLUSIVE", on: database, operation: operation)
        defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
        try verifySchemaTwentyFourBeforeMigration(in: database)
        for name in Self.folderGenerationTables.sorted() {
            try execute(Self.folderGenerationSchema[name]!, on: database, operation: operation)
        }
        for name in Set(Self.folderGenerationSchema.keys).subtracting(Self.folderGenerationTables).sorted() {
            try execute(Self.folderGenerationSchema[name]!, on: database, operation: operation)
        }
        if failMigrationToVersion == 25 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 25", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private func migrateFromVersionTwentyFive(
        _ database: OpaquePointer, operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN EXCLUSIVE", on: database, operation: operation)
        defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
        try verifySchemaTwentyFiveBeforeMigration(in: database)
        // catalog_operation.kind has always used a bounded TEXT CHECK, not
        // an enum allowlist. Preserve its DDL and every operator row exactly.
        // The reader-version barrier prevents older apps from decoding the
        // newly introduced reinspectManagedWindowsImage raw value.
        if failMigrationToVersion == 26 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 26", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private func verifySchemaTwentyFiveBeforeMigration(in database: OpaquePointer) throws {
        guard try scalarInt32("PRAGMA user_version", on: database, operation: .read) == 25 else {
            throw ServiceError.catalogCorrupt("SQLite schema v25 changed before its reader-capability migration.")
        }
        // Structural verification is deliberately read-only. The ordinary
        // open verifier can repair orphaned referenced-image claims; that
        // repair must happen only after the immutable predecessor backup and
        // reader-version commit, never in this migration preflight.
        try verifyFolderGenerationSchema(in: database)
        try verifySupportedSchemaTwentyFourProjection(in: database)
    }

    private func migrateFromVersionTwentySix(
        _ database: OpaquePointer, operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN EXCLUSIVE", on: database, operation: operation)
        defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
        try verifySchemaTwentySixBeforeMigration(in: database)
        // Keep all DDL and operator rows unchanged. The integer reader barrier
        // prevents Build 123 from opening state whose metadata-only refresh
        // journal cannot be recovered by its one-new-asset-target validator.
        if failMigrationToVersion == 27 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 27", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private static let localRecipeTrustTables: Set<String> = [
        "local_recipe_trust_state", "local_recipe_trust_approval",
    ]

    private static let localRecipeTrustSchema: [String: String] = [
        "local_recipe_trust_state": """
            CREATE TABLE local_recipe_trust_state (
                singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
                revision INTEGER NOT NULL CHECK (typeof(revision) = 'integer' AND revision >= 0)
            )
            """,
        "local_recipe_trust_approval": """
            CREATE TABLE local_recipe_trust_approval (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                pack_id TEXT NOT NULL CHECK (length(pack_id) BETWEEN 1 AND 255),
                version TEXT NOT NULL CHECK (length(version) BETWEEN 1 AND 255),
                manifest_sha256 TEXT NOT NULL CHECK (length(manifest_sha256) = 64 AND manifest_sha256 NOT GLOB '*[^0-9a-f]*'),
                archive_sha256 TEXT NOT NULL CHECK (length(archive_sha256) = 64 AND archive_sha256 NOT GLOB '*[^0-9a-f]*'),
                publisher_id TEXT NOT NULL CHECK (publisher_id = 'org.ipxease.local.authoring'),
                key_id TEXT NOT NULL CHECK (length(key_id) BETWEEN 1 AND 128),
                public_key BLOB NOT NULL CHECK (typeof(public_key) = 'blob' AND length(public_key) = 32),
                public_key_fingerprint_sha256 TEXT NOT NULL CHECK (length(public_key_fingerprint_sha256) = 64 AND public_key_fingerprint_sha256 NOT GLOB '*[^0-9a-f]*'),
                approved_at REAL NOT NULL,
                revoked_at REAL,
                CHECK (revoked_at IS NULL OR revoked_at >= approved_at)
            )
            """,
        "local_recipe_trust_live_archive": """
            CREATE UNIQUE INDEX local_recipe_trust_live_archive
            ON local_recipe_trust_approval(pack_id, version, archive_sha256, public_key_fingerprint_sha256)
            WHERE revoked_at IS NULL
            """,
    ]

    private func migrateFromVersionTwentySeven(
        _ database: OpaquePointer, operation: DatabaseOperation
    ) throws {
        var committed = false
        try execute("BEGIN EXCLUSIVE", on: database, operation: operation)
        defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
        try verifySchemaTwentySevenBeforeMigration(in: database)
        for name in Self.localRecipeTrustTables.sorted() {
            try execute(Self.localRecipeTrustSchema[name]!, on: database, operation: operation)
        }
        try execute(Self.localRecipeTrustSchema["local_recipe_trust_live_archive"]!, on: database, operation: operation)
        try execute("INSERT INTO local_recipe_trust_state(singleton, revision) VALUES(1, 0)",
            on: database, operation: operation)
        if failMigrationToVersion == 28 {
            throw ServiceError.importFailed("Injected catalog migration failure.")
        }
        try execute("PRAGMA user_version = 28", on: database, operation: operation)
        try execute("COMMIT", on: database, operation: operation)
        committed = true
    }

    private func verifySchemaTwentySevenBeforeMigration(in database: OpaquePointer) throws {
        guard try scalarInt32("PRAGMA user_version", on: database, operation: .read) == 27 else {
            throw ServiceError.catalogCorrupt("SQLite schema v27 changed before its local recipe approval migration.")
        }
        // Read-only exact predecessor verification precedes backup and WAL.
        try verifyFolderGenerationSchema(in: database)
        try verifySupportedSchemaTwentyFourProjection(in: database)
    }

    private func verifyLocalRecipeTrustSchema(in database: OpaquePointer) throws {
        let sql = """
            SELECT type, name, tbl_name, sql FROM sqlite_schema
            WHERE tbl_name IN ('local_recipe_trust_state', 'local_recipe_trust_approval')
            ORDER BY name
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "verify local recipe trust DDL", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        var names = Set<String>()
        var sawPrimaryIndex = false
        try readRows(from: statement, database: database, context: "read local recipe trust DDL") {
            guard let type = text(at: 0, from: statement), let name = text(at: 1, from: statement),
                  let table = text(at: 2, from: statement) else {
                throw ServiceError.catalogCorrupt("A local recipe trust schema object is unnamed.")
            }
            if name == "sqlite_autoindex_local_recipe_trust_approval_1" {
                guard !sawPrimaryIndex, type == "index", table == "local_recipe_trust_approval",
                      sqlite3_column_type(statement, 3) == SQLITE_NULL else {
                    throw ServiceError.catalogCorrupt("The local recipe approval primary index is invalid.")
                }
                sawPrimaryIndex = true
                return
            }
            guard let actualSQL = text(at: 3, from: statement),
                  let expected = Self.localRecipeTrustSchema[name],
                  names.insert(name).inserted,
                  (Self.localRecipeTrustTables.contains(name) ? type == "table" && table == name
                    : type == "index" && table == "local_recipe_trust_approval"),
                  try canonicalCatalogSchemaTokens(actualSQL) == canonicalCatalogSchemaTokens(expected) else {
                throw ServiceError.catalogCorrupt("SQLite schema v28 has an unexpected local recipe trust object or constraint.")
            }
        }
        guard names == Set(Self.localRecipeTrustSchema.keys), sawPrimaryIndex else {
            throw ServiceError.catalogCorrupt("SQLite schema v28 is missing a local recipe trust object.")
        }
        _ = try readLocalRecipeTrustListing(from: database)
    }

    private func verifySchemaTwentySixBeforeMigration(in database: OpaquePointer) throws {
        guard try scalarInt32("PRAGMA user_version", on: database, operation: .read) == 26 else {
            throw ServiceError.catalogCorrupt("SQLite schema v26 changed before its reader-capability migration.")
        }
        // These checks are read-only; ordinary reconciliation happens only
        // after the preserved predecessor and reader-version commit.
        try verifyFolderGenerationSchema(in: database)
        try verifySupportedSchemaTwentyFourProjection(in: database)
    }

    private func verifySchemaTwentyFourBeforeMigration(in database: OpaquePointer) throws {
        guard try scalarInt32("PRAGMA user_version", on: database, operation: .read) == 24,
              try scalarInt32(
                """
                SELECT count(*) FROM sqlite_schema
                WHERE tbl_name IN ('library_source_reconciler', 'library_source_scan_generation', 'library_source_scan_item')
                """,
                on: database,
                operation: .read
              ) == 0 else {
            throw ServiceError.catalogCorrupt(
                "SQLite schema v24 contains unexpected folder-generation objects or changed version."
            )
        }
        try verifySupportedSchemaTwentyFourProjection(in: database)
    }

    private func verifyFolderGenerationSchema(in database: OpaquePointer) throws {
        let sql = """
            SELECT name, sql FROM sqlite_schema
            WHERE tbl_name IN ('library_source_reconciler', 'library_source_scan_generation', 'library_source_scan_item')
            ORDER BY name
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "verify folder generation DDL", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        var names: Set<String> = []
        try readRows(from: statement, database: database, context: "read folder generation DDL") {
            guard let name = text(at: 0, from: statement), let sql = text(at: 1, from: statement),
                  let expected = Self.folderGenerationSchema[name], names.insert(name).inserted,
                  try canonicalCatalogSchemaTokens(sql) == canonicalCatalogSchemaTokens(expected) else {
                throw ServiceError.catalogCorrupt("SQLite schema v25 has an unexpected folder-generation object or constraint.")
            }
        }
        guard names == Set(Self.folderGenerationSchema.keys) else {
            throw ServiceError.catalogCorrupt("SQLite schema v25 is missing a folder-generation object.")
        }
    }


    // MARK: - Catalog records

    private func readLegacyCatalogState(from database: OpaquePointer) throws -> ImageCatalog? {
        let sql = "SELECT singleton, catalog_schema_version, revision, payload FROM catalog_state ORDER BY singleton"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "read the catalog", operation: .read)
        }
        defer { sqlite3_finalize(statement) }

        let firstStep = sqlite3_step(statement)
        if firstStep == SQLITE_DONE { return nil }
        guard firstStep == SQLITE_ROW else {
            throw currentSQLiteError(database, context: "read the catalog", operation: .read)
        }

        guard sqlite3_column_int(statement, 0) == 1 else {
            throw ServiceError.catalogCorrupt("The catalog singleton key is invalid.")
        }
        let storedSchemaVersion = Int(sqlite3_column_int(statement, 1))
        guard let revisionBytes = sqlite3_column_text(statement, 2) else {
            throw ServiceError.catalogCorrupt("The catalog revision is missing.")
        }
        let storedRevisionText = String(cString: revisionBytes)
        guard let storedRevision = UInt64(storedRevisionText) else {
            throw ServiceError.catalogCorrupt("The catalog revision is invalid.")
        }

        let payloadCount = Int(sqlite3_column_bytes(statement, 3))
        guard payloadCount > 0, payloadCount <= Self.maximumCatalogBytes,
              let payloadBytes = sqlite3_column_blob(statement, 3) else {
            throw ServiceError.catalogCorrupt("The catalog payload is empty or exceeds the safety limit.")
        }
        let payload = Data(bytes: payloadBytes, count: payloadCount)

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw ServiceError.catalogCorrupt("The catalog contains more than one state record.")
        }

        var catalog: ImageCatalog
        do {
            catalog = try decoder.decode(ImageCatalog.self, from: payload)
        } catch {
            throw ServiceError.catalogCorrupt("The catalog payload cannot be decoded: \(error.localizedDescription)")
        }
        guard catalog.schemaVersion == ImageCatalog.currentSchemaVersion,
              catalog.schemaVersion == storedSchemaVersion else {
            throw ServiceError.catalogCorrupt(
                "Unsupported or inconsistent catalog document schema version \(catalog.schemaVersion)."
            )
        }
        guard catalog.revision == storedRevision else {
            throw ServiceError.catalogCorrupt("The catalog revision metadata does not match its payload.")
        }
        for index in catalog.images.indices {
            catalog.images[index].classification.normalizeMountedWindowsIdentity()
        }
        return catalog
    }

    private func readNormalizedCatalog(from database: OpaquePointer) throws -> ImageCatalog {
        var metadataStatement: OpaquePointer?
        let metadataSQL = "SELECT document_schema_version, revision FROM catalog_metadata WHERE singleton = 1"
        guard sqlite3_prepare_v2(database, metadataSQL, -1, &metadataStatement, nil) == SQLITE_OK,
              let metadataStatement else {
            throw currentSQLiteError(database, context: "prepare normalized catalog metadata", operation: .read)
        }
        defer { sqlite3_finalize(metadataStatement) }
        let metadataStep = sqlite3_step(metadataStatement)
        guard metadataStep == SQLITE_ROW,
              sqlite3_column_int(metadataStatement, 0) == ImageCatalog.currentSchemaVersion,
              let revisionText = text(at: 1, from: metadataStatement),
              let revision = UInt64(revisionText),
              sqlite3_step(metadataStatement) == SQLITE_DONE else {
            throw ServiceError.catalogCorrupt("Normalized catalog metadata is invalid.")
        }

        let imageSQL = """
            SELECT image.id, image.content_sha256, image.original_filename, location.stored_filename,
                   image.byte_count, image.imported_at, image.os_family, image.display_name,
                   image.release, image.architecture, image.state, image.status_message,
                   image.recommendation, image.recipe_id, image.source_integrity_state,
                   image.source_integrity_byte_count, image.source_integrity_sha256,
                   image.source_integrity_verified_at, image.extracted_integrity_state,
                   image.extracted_integrity_present, image.kernel_arguments_present,
                   image.recipe_pack_id, image.recipe_pack_version, image.recipe_pack_manifest_sha256,
                   image.windows_media_json, image.partition_layout,
                   image.detected_base_family, image.gemma_assessment_json
            FROM canonical_image AS image
            JOIN image_location AS location
              ON location.canonical_image_id = image.id AND location.is_primary = 1
            ORDER BY image.sort_order, image.id
            LIMIT \(Self.maximumCatalogImages + 1)
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, imageSQL, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare normalized catalog images", operation: .read)
        }
        defer { sqlite3_finalize(statement) }

        var images: [ManagedBootImage] = []
        try readRows(
            from: statement,
            database: database,
            context: "read normalized catalog images",
            failAfterRows: failCatalogReadAfterRows
        ) {
            guard images.count < Self.maximumCatalogImages else {
                throw ServiceError.catalogCorrupt("The normalized catalog exceeds the image-count safety limit.")
            }
            guard let idText = text(at: 0, from: statement), let id = UUID(uuidString: idText),
                  let originalFilename = text(at: 2, from: statement),
                  let familyText = text(at: 6, from: statement),
                  let family = OperatingSystemFamily(rawValue: familyText),
                  let displayName = text(at: 7, from: statement),
                  let architectureText = text(at: 9, from: statement),
                  let architecture = ImageArchitecture(rawValue: architectureText),
                  let stateText = text(at: 10, from: statement),
                  let state = ManagedImageState(rawValue: stateText) else {
                throw ServiceError.catalogCorrupt("A normalized canonical image row is invalid.")
            }
            let sha256 = text(at: 1, from: statement)
            let sourceState: IntegrityVerificationState?
            if let sourceStateText = text(at: 14, from: statement) {
                guard let decoded = IntegrityVerificationState(rawValue: sourceStateText) else {
                    throw ServiceError.catalogCorrupt("A normalized source-integrity state is invalid.")
                }
                sourceState = decoded
            } else {
                sourceState = nil
            }
            let extractedState: IntegrityVerificationState?
            if let extractedStateText = text(at: 18, from: statement) {
                guard let decoded = IntegrityVerificationState(rawValue: extractedStateText) else {
                    throw ServiceError.catalogCorrupt("A normalized asset-integrity state is invalid.")
                }
                extractedState = decoded
            } else {
                extractedState = nil
            }
            let sourceIntegrity: SourceIntegrityRecord?
            let sourceFields = [
                sqlite3_column_type(statement, 15),
                sqlite3_column_type(statement, 16),
                sqlite3_column_type(statement, 17),
            ]
            if sourceFields.allSatisfy({ $0 != SQLITE_NULL }), let integritySHA = text(at: 16, from: statement) {
                sourceIntegrity = SourceIntegrityRecord(
                    byteCount: sqlite3_column_int64(statement, 15),
                    sha256: integritySHA,
                    verifiedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 17))
                )
            } else if sourceFields.allSatisfy({ $0 == SQLITE_NULL }) {
                sourceIntegrity = nil
            } else {
                throw ServiceError.catalogCorrupt("A normalized source-integrity record is incomplete.")
            }

            let kernelArguments = try readOrderedStrings(
                table: "image_kernel_argument",
                valueColumn: "argument",
                imageID: id,
                from: database
            )
            let extractedIntegrity = try readExtractedAssetIntegrity(for: id, from: database)
            let recipePackID = text(at: 21, from: statement)
            let recipePackVersion = text(at: 22, from: statement)
            let recipePackManifestSHA256 = text(at: 23, from: statement)
            guard validRecipePackBinding(
                packID: recipePackID,
                version: recipePackVersion,
                manifestSHA256: recipePackManifestSHA256
            ) else {
                throw ServiceError.catalogCorrupt("A normalized recipe-pack image binding is invalid.")
            }
            let windowsMedia = try decodeWindowsMediaMetadata(data(at: 24, from: statement), family: family)
            let partitionLayout: ISOPartitionLayout?
            if let partitionLayoutText = text(at: 25, from: statement) {
                guard let decoded = ISOPartitionLayout(rawValue: partitionLayoutText) else {
                    throw ServiceError.catalogCorrupt("A normalized partition-layout value is invalid.")
                }
                partitionLayout = decoded
            } else {
                partitionLayout = nil
            }
            let detectedBaseFamily: OperatingSystemFamily?
            if let detectedBaseFamilyText = text(at: 26, from: statement) {
                guard let decoded = OperatingSystemFamily(rawValue: detectedBaseFamilyText) else {
                    throw ServiceError.catalogCorrupt(
                        "A normalized detected base-family value is invalid."
                    )
                }
                detectedBaseFamily = decoded
            } else {
                detectedBaseFamily = nil
            }
            let gemmaAssessmentData: Data?
            let gemmaAssessmentByteCount = Int(sqlite3_column_bytes(statement, 27))
            if sqlite3_column_type(statement, 27) == SQLITE_BLOB,
               (2...GemmaVerdictEnrichment.maximumPersistedAssessmentBytes)
                .contains(gemmaAssessmentByteCount),
               let bytes = sqlite3_column_blob(statement, 27) {
                gemmaAssessmentData = Data(bytes: bytes, count: gemmaAssessmentByteCount)
            } else {
                gemmaAssessmentData = nil
            }
            let gemmaAssessment = GemmaVerdictEnrichment.assessment(
                fromPersistedData: gemmaAssessmentData
            )
            let observedFirmwareRows = try readObservedFirmware(for: id, from: database)
            let observedFirmware: Set<FirmwareKind>? = observedFirmwareRows.isEmpty
                ? nil
                : Set(observedFirmwareRows)
            var classification = ISOClassification(
                family: family,
                displayName: displayName,
                version: text(at: 8, from: statement),
                architecture: architecture,
                supportedFirmware: Set(try readFirmware(for: id, from: database)),
                observedFirmware: observedFirmware,
                requiredRelativePaths: try readOrderedStrings(
                    table: "image_required_path",
                    valueColumn: "relative_path",
                    imageID: id,
                    from: database
                ),
                recommendation: text(at: 12, from: statement),
                recipeID: text(at: 13, from: statement),
                kernelArguments: sqlite3_column_int(statement, 20) == 1 ? kernelArguments : nil,
                recipePackID: recipePackID,
                recipePackVersion: recipePackVersion,
                recipePackManifestSHA256: recipePackManifestSHA256,
                windowsMedia: windowsMedia,
                partitionLayout: partitionLayout,
                detectedBaseFamily: detectedBaseFamily,
                gemmaAssessment: gemmaAssessment
            )
            classification.normalizeMountedWindowsIdentity()
            images.append(ManagedBootImage(
                id: id,
                originalFilename: originalFilename,
                storedFilename: text(at: 3, from: statement),
                byteCount: sqlite3_column_int64(statement, 4),
                sha256: sha256,
                importedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 5)),
                classification: classification,
                state: state,
                statusMessage: text(at: 11, from: statement),
                sourceIntegrityState: sourceState,
                sourceIntegrity: sourceIntegrity,
                extractedAssetIntegrityState: extractedState,
                extractedAssetIntegrity: sqlite3_column_int(statement, 19) == 1 ? extractedIntegrity : nil
            ))
        }
        return ImageCatalog(revision: revision, images: images)
    }

    private enum CatalogRevisionWritePolicy: Equatable {
        case legacyImportIntoEmptyCatalog
        case initialOrNext
        case exactNext
    }

    private func writeNormalizedCatalog(
        _ catalog: ImageCatalog,
        imageRemovalMutation: ImageRemovalCatalogMutation = .none,
        revisionPolicy: CatalogRevisionWritePolicy,
        to database: OpaquePointer
    ) throws {
        try validateCatalogForPersistence(catalog)
        var committed = false
        try execute("BEGIN IMMEDIATE", on: database, operation: .write)
        defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
        let existingIDs = Set(try canonicalImageIDs(in: database))
        let currentRevision = try catalogRevision(in: database)
        let isUninitializedCatalog = currentRevision == 0 && existingIDs.isEmpty
        let acceptsRevision = switch revisionPolicy {
        case .legacyImportIntoEmptyCatalog:
            isUninitializedCatalog && catalog.revision <= UInt64(Int64.max)
        case .initialOrNext where isUninitializedCatalog:
            catalog.revision > 0 && catalog.revision <= UInt64(Int64.max)
        case .initialOrNext, .exactNext:
            currentRevision < UInt64(Int64.max)
                && catalog.revision == currentRevision + 1
        }
        guard acceptsRevision else {
            throw ServiceError.invalidConfiguration(
                "The image catalog changed before this save was committed. Refresh and try again."
            )
        }
        try upsertCatalogMetadata(catalog, into: database)

        let retainedIDs = Set(catalog.images.map(\.id))
        for existingID in existingIDs where !retainedIDs.contains(existingID) {
            try deleteCanonicalImage(existingID, from: database)
        }
        for (sortOrder, image) in catalog.images.enumerated() {
            try upsertCanonicalImage(image, sortOrder: sortOrder, into: database)
            try upsertPrimaryManagedLocation(for: image, into: database)
            try replaceImageChildren(for: image, in: database)
            if !existingIDs.contains(image.id) {
                try ensureInitialProfile(for: image, in: database)
            }
        }
        if case .selectiveManagedCopy = imageRemovalMutation {
            throw ServiceError.invalidConfiguration(
                "Selective managed-copy deletion must use its bounded relational transaction."
            )
        }
        if case .aggregateManagedCopy(let imageID, let locationIDs) = imageRemovalMutation {
            for locationID in locationIDs {
                var statement: OpaquePointer?
                let sql = """
                    UPDATE image_location
                    SET availability = 'missing', verified_at = NULL
                    WHERE id = ? AND canonical_image_id = ?
                        AND ownership IN ('managed', 'hybrid')
                    """
                guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
                      let statement else {
                    throw currentSQLiteError(
                        database,
                        context: "prepare removed image-location state",
                        operation: .write
                    )
                }
                guard bind(locationID.uuidString, at: 1, to: statement) == SQLITE_OK,
                      bind(imageID.uuidString, at: 2, to: statement) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_DONE else {
                    sqlite3_finalize(statement)
                    throw currentSQLiteError(
                        database,
                        context: "record removed image-location state",
                        operation: .write
                    )
                }
                sqlite3_finalize(statement)
                guard sqlite3_changes(database) == 1 else {
                    throw ServiceError.invalidConfiguration(
                        "The selected managed image location changed before deletion was committed."
                    )
                }
            }
        }
        try execute("COMMIT", on: database, operation: .write)
        committed = true
    }

    private func insertMigratedCatalog(_ catalog: ImageCatalog, into database: OpaquePointer) throws {
        try validateCatalogForPersistence(catalog, allowDuplicateContent: true)
        try upsertCatalogMetadata(catalog, into: database)

        var groups: [String: [ManagedBootImage]] = [:]
        var hashOrder: [String] = []
        for image in catalog.images {
            guard let digest = image.sha256?.lowercased() else {
                // Pending-verification images are not yet publishable and
                // carry no canonical digest to group on.
                continue
            }
            if groups[digest] == nil { hashOrder.append(digest) }
            groups[digest, default: []].append(image)
        }
        for (sortOrder, digest) in hashOrder.enumerated() {
            guard let candidates = groups[digest] else { continue }
            // The v1/v2 catalog array was the only stable ordering contract.
            // Preserve its first occurrence as the canonical identity so a
            // migration never changes a surviving image ID unnecessarily.
            let ordered = candidates
            guard let primary = ordered.first,
                  ordered.allSatisfy({ $0.byteCount == primary.byteCount }) else {
                throw ServiceError.catalogCorrupt("Duplicate content hashes have conflicting byte counts.")
            }
            try upsertCanonicalImage(primary, sortOrder: sortOrder, into: database)
            for (index, observed) in ordered.enumerated() {
                guard let storedFilename = observed.storedFilename else {
                    throw ServiceError.catalogCorrupt(
                        "A legacy catalog image is missing its managed ISO filename."
                    )
                }
                try insertManagedLocation(
                    id: observed.id,
                    canonicalImageID: primary.id,
                    storedFilename: storedFilename,
                    isPrimary: index == 0,
                    createdAt: observed.importedAt,
                    into: database
                )
                try insertMigrationObservation(observed, canonicalImageID: primary.id, into: database)
            }
            try replaceImageChildren(for: primary, in: database)
            try ensureSchemaThreeInitialProfile(for: primary, in: database)
        }
    }

    private func validateCatalogForPersistence(
        _ catalog: ImageCatalog,
        allowDuplicateContent: Bool = false
    ) throws {
        guard catalog.schemaVersion == ImageCatalog.currentSchemaVersion else {
            throw ServiceError.catalogCorrupt(
                "Unsupported catalog document schema version \(catalog.schemaVersion)."
            )
        }
        guard catalog.images.count <= Self.maximumCatalogImages else {
            throw ServiceError.importFailed("The catalog exceeds the image-count safety limit.")
        }
        guard catalog.revision <= UInt64(Int64.max) else {
            throw ServiceError.invalidConfiguration("The image catalog revision is invalid or exhausted.")
        }
        let encodedCatalog: Data
        do {
            encodedCatalog = try encoder.encode(catalog)
        } catch {
            throw ServiceError.importFailed("The catalog could not be encoded for safety validation.")
        }
        guard encodedCatalog.count <= Self.maximumCatalogBytes else {
            throw ServiceError.importFailed("The catalog exceeds the encoded-size safety limit.")
        }
        var ids = Set<UUID>()
        var digests = Set<String>()
        var normalizedRecordCount = 0
        for image in catalog.images {
            let digest = image.sha256?.lowercased()
            let managedFilenameIsValid: Bool
            if let storedFilename = image.storedFilename {
                managedFilenameIsValid = !storedFilename.isEmpty
                    && storedFilename.utf8.count <= 255
                    && URL(fileURLWithPath: storedFilename).lastPathComponent == storedFilename
            } else {
                // Referenced-only cards mirror schema 13: they must stay
                // actionRequired, but an identity-backed referenced card may
                // record the filename/mounted-evidence classification (family,
                // architecture, firmware rows). The identity exemption lives
                // in the SQLite layer, which every load passes through; this
                // model-level rule only pins the bootability boundary.
                managedFilenameIsValid = image.state == .actionRequired
            }
            let childCounts = [
                image.classification.supportedFirmware.count,
                image.classification.observedFirmware?.count ?? 0,
                image.classification.requiredRelativePaths.count,
                image.classification.kernelArguments?.count ?? 0,
                image.extractedAssetIntegrity?.count ?? 0,
            ]
            guard childCounts.allSatisfy({ $0 <= Self.maximumChildRecordsPerImage }) else {
                throw ServiceError.importFailed("A catalog image exceeds the child-record safety limit.")
            }
            let imageRecordCount = 2 + childCounts.reduce(0, +)
            guard normalizedRecordCount <= Self.maximumNormalizedRecords - imageRecordCount else {
                throw ServiceError.importFailed("The catalog exceeds the normalized-record safety limit.")
            }
            normalizedRecordCount += imageRecordCount
            guard ids.insert(image.id).inserted,
                  image.byteCount > 0,
                  digest.map({ $0.count == 64 && $0.utf8.allSatisfy({ ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102) }) }) != false,
                  !image.originalFilename.isEmpty, image.originalFilename.utf8.count <= 255,
                  managedFilenameIsValid,
                  !image.classification.displayName.isEmpty,
                  image.classification.displayName.utf8.count <= 255 else {
                throw ServiceError.importFailed("The catalog contains invalid canonical image metadata.")
            }
            if !allowDuplicateContent, let digest,
               !digests.insert(digest).inserted {
                throw ServiceError.importFailed("The catalog contains duplicate canonical image content.")
            }
            guard validRecipePackBinding(
                packID: image.classification.recipePackID,
                version: image.classification.recipePackVersion,
                manifestSHA256: image.classification.recipePackManifestSHA256
            ) else {
                throw ServiceError.importFailed("The catalog contains an invalid recipe-pack image binding.")
            }
            guard validWindowsMediaMetadata(
                image.classification.windowsMedia,
                family: image.classification.family
            ) else {
                throw ServiceError.importFailed("The catalog contains invalid Windows-media metadata.")
            }
            if let windowsMedia = image.classification.windowsMedia {
                guard let encoded = try? encoder.encode(windowsMedia), encoded.count <= 65_536 else {
                    throw ServiceError.importFailed("The catalog Windows-media metadata exceeds its safety limit.")
                }
            }
        }
    }

    private func validRecipePackBinding(
        packID: String?,
        version: String?,
        manifestSHA256: String?
    ) -> Bool {
        let fields = [packID, version, manifestSHA256]
        if fields.allSatisfy({ $0 == nil }) { return true }
        guard let packID, let version, let manifestSHA256,
              packID != ".", packID != "..", packID.utf8.count <= 255,
              packID.utf8.allSatisfy({
                  (48...57).contains($0) || (65...90).contains($0) ||
                  (97...122).contains($0) || $0 == 46 || $0 == 45 || $0 == 95
              }),
              SemanticVersion(version) != nil,
              manifestSHA256.count == 64,
              manifestSHA256.utf8.allSatisfy({
                  (48...57).contains($0) || (97...102).contains($0)
              }) else {
            return false
        }
        return true
    }

    // Profile saves and image reads must agree on the current inspection
    // record. A plausible boot build alone cannot validate the rest of it.
    func decodeWindowsMediaMetadata(
        _ data: Data?, family: OperatingSystemFamily
    ) throws -> WindowsMediaMetadata? {
        guard let data else { return nil }
        let media: WindowsMediaMetadata
        do {
            media = try decoder.decode(WindowsMediaMetadata.self, from: data)
        } catch {
            throw ServiceError.catalogCorrupt("Normalized Windows-media metadata cannot be decoded.")
        }
        guard validWindowsMediaMetadata(media, family: family) else {
            throw ServiceError.catalogCorrupt("Normalized Windows-media metadata is invalid.")
        }
        return media
    }

    private func validWindowsMediaMetadata(
        _ metadata: WindowsMediaMetadata?,
        family: OperatingSystemFamily
    ) -> Bool {
        guard let metadata else { return true }
        guard family == .windows10 || family == .windows11,
              !metadata.qualificationID.isEmpty,
              metadata.qualificationID.utf8.count <= 255,
              metadata.build > 0,
              metadata.servicingBuild >= 0,
              !metadata.language.isEmpty,
              metadata.language.utf8.count <= 32,
              metadata.bootIndex > 0,
              !metadata.editions.isEmpty,
              metadata.editions.count <= 64,
              metadata.editions.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 255 }) else {
            return false
        }
        return true
    }

    private func upsertCatalogMetadata(_ catalog: ImageCatalog, into database: OpaquePointer) throws {
        let sql = """
            INSERT INTO catalog_metadata(singleton, document_schema_version, revision, updated_at)
            VALUES(1, ?, ?, ?)
            ON CONFLICT(singleton) DO UPDATE SET
                document_schema_version = excluded.document_schema_version,
                revision = excluded.revision,
                updated_at = excluded.updated_at
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare normalized catalog metadata", operation: .write)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_int(statement, 1, Int32(catalog.schemaVersion)) == SQLITE_OK,
              sqlite3_bind_text(statement, 2, String(catalog.revision), -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_double(statement, 3, Date().timeIntervalSince1970) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "write normalized catalog metadata", operation: .write)
        }
    }

    private func upsertCanonicalImage(
        _ image: ManagedBootImage,
        sortOrder: Int,
        into database: OpaquePointer
    ) throws {
        let canonicalColumns = try columnNames("canonical_image", in: database)
        let persistsSchemaTwentyFourMetadata = canonicalColumns.contains("detected_base_family")
            && canonicalColumns.contains("gemma_assessment_json")
        let sql: String
        if persistsSchemaTwentyFourMetadata {
            sql = """
                INSERT INTO canonical_image(
                    id, content_sha256, original_filename, byte_count, sort_order, imported_at, updated_at,
                    os_family, display_name, release, architecture, state, status_message, recommendation,
                    recipe_id, source_integrity_state, source_integrity_byte_count, source_integrity_sha256,
                    source_integrity_verified_at, extracted_integrity_state, extracted_integrity_present,
                    kernel_arguments_present, recipe_pack_id, recipe_pack_version,
                    recipe_pack_manifest_sha256, windows_media_json, partition_layout,
                    detected_base_family, gemma_assessment_json
                ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    content_sha256 = excluded.content_sha256,
                    original_filename = excluded.original_filename,
                    byte_count = excluded.byte_count,
                    sort_order = excluded.sort_order,
                    imported_at = excluded.imported_at,
                    updated_at = excluded.updated_at,
                    os_family = excluded.os_family,
                    display_name = excluded.display_name,
                    release = excluded.release,
                    architecture = excluded.architecture,
                    state = excluded.state,
                    status_message = excluded.status_message,
                    recommendation = excluded.recommendation,
                    recipe_id = excluded.recipe_id,
                    source_integrity_state = excluded.source_integrity_state,
                    source_integrity_byte_count = excluded.source_integrity_byte_count,
                    source_integrity_sha256 = excluded.source_integrity_sha256,
                    source_integrity_verified_at = excluded.source_integrity_verified_at,
                    extracted_integrity_state = excluded.extracted_integrity_state,
                    extracted_integrity_present = excluded.extracted_integrity_present,
                    kernel_arguments_present = excluded.kernel_arguments_present,
                    recipe_pack_id = excluded.recipe_pack_id,
                    recipe_pack_version = excluded.recipe_pack_version,
                    recipe_pack_manifest_sha256 = excluded.recipe_pack_manifest_sha256,
                    windows_media_json = excluded.windows_media_json,
                    partition_layout = excluded.partition_layout,
                    detected_base_family = excluded.detected_base_family,
                    gemma_assessment_json = excluded.gemma_assessment_json
                """
        } else {
            // During a deployed v2 catalog's v2 -> v3 data normalization the
            // schema-24 ALTER transaction has not run yet. Preserve that exact
            // historical shape so a failed v23 -> v24 migration rolls back all
            // six new columns atomically.
            sql = """
                INSERT INTO canonical_image(
                    id, content_sha256, original_filename, byte_count, sort_order, imported_at, updated_at,
                    os_family, display_name, release, architecture, state, status_message, recommendation,
                    recipe_id, source_integrity_state, source_integrity_byte_count, source_integrity_sha256,
                    source_integrity_verified_at, extracted_integrity_state, extracted_integrity_present,
                    kernel_arguments_present, recipe_pack_id, recipe_pack_version,
                    recipe_pack_manifest_sha256, windows_media_json, partition_layout
                ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    content_sha256 = excluded.content_sha256,
                    original_filename = excluded.original_filename,
                    byte_count = excluded.byte_count,
                    sort_order = excluded.sort_order,
                    imported_at = excluded.imported_at,
                    updated_at = excluded.updated_at,
                    os_family = excluded.os_family,
                    display_name = excluded.display_name,
                    release = excluded.release,
                    architecture = excluded.architecture,
                    state = excluded.state,
                    status_message = excluded.status_message,
                    recommendation = excluded.recommendation,
                    recipe_id = excluded.recipe_id,
                    source_integrity_state = excluded.source_integrity_state,
                    source_integrity_byte_count = excluded.source_integrity_byte_count,
                    source_integrity_sha256 = excluded.source_integrity_sha256,
                    source_integrity_verified_at = excluded.source_integrity_verified_at,
                    extracted_integrity_state = excluded.extracted_integrity_state,
                    extracted_integrity_present = excluded.extracted_integrity_present,
                    kernel_arguments_present = excluded.kernel_arguments_present,
                    recipe_pack_id = excluded.recipe_pack_id,
                    recipe_pack_version = excluded.recipe_pack_version,
                    recipe_pack_manifest_sha256 = excluded.recipe_pack_manifest_sha256,
                    windows_media_json = excluded.windows_media_json,
                    partition_layout = excluded.partition_layout
                """
        }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare a normalized canonical image", operation: .write)
        }
        defer { sqlite3_finalize(statement) }
        let sourceIntegrity = image.sourceIntegrity
        let windowsMediaJSON = try image.classification.windowsMedia.map { try encoder.encode($0) }
        let gemmaAssessmentJSON = GemmaVerdictEnrichment.persistedAssessmentData(
            for: image.classification.gemmaAssessment
        )
        let schemaTwentyFourBindingsOK = !persistsSchemaTwentyFourMetadata || (
            bind(image.classification.detectedBaseFamily?.rawValue, at: 28, to: statement) == SQLITE_OK
                && bind(gemmaAssessmentJSON, at: 29, to: statement) == SQLITE_OK
        )
        guard sqlite3_bind_text(statement, 1, image.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
              bind(image.sha256?.lowercased(), at: 2, to: statement) == SQLITE_OK,
              sqlite3_bind_text(statement, 3, image.originalFilename, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_int64(statement, 4, image.byteCount) == SQLITE_OK,
              sqlite3_bind_int64(statement, 5, Int64(sortOrder)) == SQLITE_OK,
              sqlite3_bind_double(statement, 6, image.importedAt.timeIntervalSince1970) == SQLITE_OK,
              sqlite3_bind_double(statement, 7, Date().timeIntervalSince1970) == SQLITE_OK,
              sqlite3_bind_text(statement, 8, image.classification.family.rawValue, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_text(statement, 9, image.classification.displayName, -1, sqliteTransient) == SQLITE_OK,
              bind(image.classification.version, at: 10, to: statement) == SQLITE_OK,
              sqlite3_bind_text(statement, 11, image.classification.architecture.rawValue, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_text(statement, 12, image.state.rawValue, -1, sqliteTransient) == SQLITE_OK,
              bind(image.statusMessage, at: 13, to: statement) == SQLITE_OK,
              bind(image.classification.recommendation, at: 14, to: statement) == SQLITE_OK,
              bind(image.classification.recipeID, at: 15, to: statement) == SQLITE_OK,
              bind(image.sourceIntegrityState?.rawValue, at: 16, to: statement) == SQLITE_OK,
              bind(sourceIntegrity?.byteCount, at: 17, to: statement) == SQLITE_OK,
              bind(sourceIntegrity?.sha256, at: 18, to: statement) == SQLITE_OK,
              bind(sourceIntegrity?.verifiedAt, at: 19, to: statement) == SQLITE_OK,
              bind(image.extractedAssetIntegrityState?.rawValue, at: 20, to: statement) == SQLITE_OK,
              sqlite3_bind_int(statement, 21, image.extractedAssetIntegrity == nil ? 0 : 1) == SQLITE_OK,
              sqlite3_bind_int(statement, 22, image.classification.kernelArguments == nil ? 0 : 1) == SQLITE_OK,
              bind(image.classification.recipePackID, at: 23, to: statement) == SQLITE_OK,
              bind(image.classification.recipePackVersion, at: 24, to: statement) == SQLITE_OK,
              bind(image.classification.recipePackManifestSHA256, at: 25, to: statement) == SQLITE_OK,
              bind(windowsMediaJSON, at: 26, to: statement) == SQLITE_OK,
              bind(image.classification.partitionLayout?.rawValue, at: 27, to: statement) == SQLITE_OK,
              schemaTwentyFourBindingsOK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "write a normalized canonical image", operation: .write)
        }
    }

    private func upsertPrimaryManagedLocation(for image: ManagedBootImage, into database: OpaquePointer) throws {
        guard let storedFilename = image.storedFilename else {
            let sql = """
                SELECT count(*)
                FROM image_location AS primary_location
                WHERE primary_location.canonical_image_id = ?
                  AND primary_location.is_primary = 1
                  AND primary_location.ownership = 'referenced'
                  AND primary_location.stored_filename IS NULL
                  AND NOT EXISTS (
                      SELECT 1 FROM image_location AS managed
                      WHERE managed.canonical_image_id = primary_location.canonical_image_id
                        AND managed.ownership IN ('managed', 'hybrid')
                  )
                """
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
                  let statement else {
                throw currentSQLiteError(
                    database,
                    context: "prepare referenced primary preservation",
                    operation: .read
                )
            }
            defer { sqlite3_finalize(statement) }
            guard bind(image.id.uuidString, at: 1, to: statement) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_ROW else {
                throw currentSQLiteError(
                    database,
                    context: "read referenced primary preservation",
                    operation: .read
                )
            }
            let count = sqlite3_column_int(statement, 0)
            guard sqlite3_step(statement) == SQLITE_DONE, count == 1 else {
                throw ServiceError.invalidConfiguration(
                    "A referenced-only canonical image must retain its exact referenced primary location."
                )
            }
            return
        }
        var matched: OpaquePointer?
        let matchedSQL = """
            SELECT id FROM image_location
            WHERE canonical_image_id = ? AND stored_filename = ? AND ownership IN ('managed', 'hybrid')
            ORDER BY is_primary DESC, created_at, id
            LIMIT 2
            """
        guard sqlite3_prepare_v2(database, matchedSQL, -1, &matched, nil) == SQLITE_OK,
              let matched else {
            throw currentSQLiteError(database, context: "prepare compatible primary image location", operation: .read)
        }
        guard bind(image.id.uuidString, at: 1, to: matched) == SQLITE_OK,
              bind(storedFilename, at: 2, to: matched) == SQLITE_OK else {
            sqlite3_finalize(matched)
            throw currentSQLiteError(database, context: "bind compatible primary image location", operation: .read)
        }
        let matchedStep = sqlite3_step(matched)
        let matchedID: String?
        if matchedStep == SQLITE_ROW {
            matchedID = text(at: 0, from: matched)
            guard matchedID != nil, sqlite3_step(matched) == SQLITE_DONE else {
                sqlite3_finalize(matched)
                throw ServiceError.catalogCorrupt("A managed image filename resolves to multiple locations.")
            }
        } else if matchedStep == SQLITE_DONE {
            matchedID = nil
        } else {
            sqlite3_finalize(matched)
            throw currentSQLiteError(database, context: "read compatible primary image location", operation: .read)
        }
        sqlite3_finalize(matched)

        if let matchedID {
            var unset: OpaquePointer?
            let unsetSQL = """
                UPDATE image_location SET is_primary = 0
                WHERE canonical_image_id = ? AND id <> ? AND is_primary = 1
                """
            guard sqlite3_prepare_v2(database, unsetSQL, -1, &unset, nil) == SQLITE_OK,
                  let unset else {
                throw currentSQLiteError(database, context: "prepare primary image location", operation: .write)
            }
            guard bind(image.id.uuidString, at: 1, to: unset) == SQLITE_OK,
                  bind(matchedID, at: 2, to: unset) == SQLITE_OK,
                  sqlite3_step(unset) == SQLITE_DONE else {
                sqlite3_finalize(unset)
                throw currentSQLiteError(database, context: "replace primary image location", operation: .write)
            }
            sqlite3_finalize(unset)

            var select: OpaquePointer?
            guard sqlite3_prepare_v2(
                database,
                "UPDATE image_location SET is_primary = 1 WHERE id = ? AND canonical_image_id = ?",
                -1,
                &select,
                nil
            ) == SQLITE_OK, let select else {
                throw currentSQLiteError(database, context: "prepare selected primary image location", operation: .write)
            }
            defer { sqlite3_finalize(select) }
            guard bind(matchedID, at: 1, to: select) == SQLITE_OK,
                  bind(image.id.uuidString, at: 2, to: select) == SQLITE_OK,
                  sqlite3_step(select) == SQLITE_DONE,
                  sqlite3_changes(database) == 1 else {
                throw currentSQLiteError(database, context: "select primary image location", operation: .write)
            }
            return
        }

        var primary: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "SELECT id, ownership FROM image_location WHERE canonical_image_id = ? AND is_primary = 1",
            -1,
            &primary,
            nil
        ) == SQLITE_OK, let primary else {
            throw currentSQLiteError(database, context: "prepare existing primary image location", operation: .read)
        }
        guard bind(image.id.uuidString, at: 1, to: primary) == SQLITE_OK else {
            sqlite3_finalize(primary)
            throw currentSQLiteError(database, context: "bind existing primary image location", operation: .read)
        }
        let primaryStep = sqlite3_step(primary)
        let primaryID: String?
        let primaryOwnership: String?
        if primaryStep == SQLITE_ROW {
            primaryID = text(at: 0, from: primary)
            primaryOwnership = text(at: 1, from: primary)
            guard primaryID != nil,
                  primaryOwnership != nil,
                  sqlite3_step(primary) == SQLITE_DONE else {
                sqlite3_finalize(primary)
                throw ServiceError.catalogCorrupt("A canonical image has multiple primary locations.")
            }
        } else if primaryStep == SQLITE_DONE {
            primaryID = nil
            primaryOwnership = nil
        } else {
            sqlite3_finalize(primary)
            throw currentSQLiteError(database, context: "read existing primary image location", operation: .read)
        }
        sqlite3_finalize(primary)

        if let primaryID {
            guard primaryOwnership == ImageLocationOwnership.managed.rawValue
                    || primaryOwnership == ImageLocationOwnership.legacyHybrid.rawValue else {
                throw ServiceError.invalidConfiguration(
                    "A referenced-only canonical image requires an explicit preparation workflow before it can gain a managed ISO path."
                )
            }
            var rename: OpaquePointer?
            guard sqlite3_prepare_v2(
                database,
                "UPDATE image_location SET stored_filename = ? WHERE id = ? AND canonical_image_id = ?",
                -1,
                &rename,
                nil
            ) == SQLITE_OK, let rename else {
                throw currentSQLiteError(database, context: "prepare primary image filename", operation: .write)
            }
            defer { sqlite3_finalize(rename) }
            guard bind(storedFilename, at: 1, to: rename) == SQLITE_OK,
                  bind(primaryID, at: 2, to: rename) == SQLITE_OK,
                  bind(image.id.uuidString, at: 3, to: rename) == SQLITE_OK,
                  sqlite3_step(rename) == SQLITE_DONE,
                  sqlite3_changes(database) == 1 else {
                throw currentSQLiteError(database, context: "update primary image filename", operation: .write)
            }
            return
        }

        try insertManagedLocation(
            id: image.id,
            canonicalImageID: image.id,
            storedFilename: storedFilename,
            isPrimary: true,
            createdAt: image.importedAt,
            into: database
        )
    }

    private func insertManagedLocation(
        id: UUID,
        canonicalImageID: UUID,
        storedFilename: String,
        isPrimary: Bool,
        createdAt: Date,
        into database: OpaquePointer
    ) throws {
        let sql = """
            INSERT INTO image_location(
                id, canonical_image_id, ownership, stored_filename, bookmark, bookmark_sha256,
                volume_identifier_hint, availability, is_primary, verified_at, created_at
            ) VALUES(?, ?, 'managed', ?, NULL, NULL, NULL, 'available', ?, NULL, ?)
            ON CONFLICT(id) DO UPDATE SET
                ownership = excluded.ownership,
                stored_filename = excluded.stored_filename,
                bookmark = NULL,
                bookmark_sha256 = NULL,
                volume_identifier_hint = NULL,
                availability = excluded.availability,
                is_primary = excluded.is_primary,
                verified_at = NULL
            WHERE image_location.canonical_image_id = excluded.canonical_image_id
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare a managed image location", operation: .write)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, id.uuidString, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_text(statement, 2, canonicalImageID.uuidString, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_text(statement, 3, storedFilename, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_int(statement, 4, isPrimary ? 1 : 0) == SQLITE_OK,
              sqlite3_bind_double(statement, 5, createdAt.timeIntervalSince1970) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "write a managed image location", operation: .write)
        }
        guard sqlite3_changes(database) == 1 else {
            throw ServiceError.catalogCorrupt(
                "A managed image-location identifier belongs to another canonical image."
            )
        }
    }

    private func insertMigrationObservation(
        _ image: ManagedBootImage,
        canonicalImageID: UUID,
        into database: OpaquePointer
    ) throws {
        guard let storedFilename = image.storedFilename else {
            throw ServiceError.catalogCorrupt(
                "A legacy catalog observation is missing its managed ISO filename."
            )
        }
        let sql = """
            INSERT INTO image_observation(
                id, canonical_image_id, source_id, kind, observed_at, original_filename,
                stored_filename, content_sha256, byte_count, state, message
            ) VALUES(?, ?, NULL, 'legacyCatalogMigration', ?, ?, ?, ?, ?, ?, ?)
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare a migration observation", operation: .write)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, image.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_text(statement, 2, canonicalImageID.uuidString, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_double(statement, 3, image.importedAt.timeIntervalSince1970) == SQLITE_OK,
              sqlite3_bind_text(statement, 4, image.originalFilename, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_bind_text(statement, 5, storedFilename, -1, sqliteTransient) == SQLITE_OK,
              bind(image.sha256?.lowercased(), at: 6, to: statement) == SQLITE_OK,
              sqlite3_bind_int64(statement, 7, image.byteCount) == SQLITE_OK,
              sqlite3_bind_text(statement, 8, image.state.rawValue, -1, sqliteTransient) == SQLITE_OK,
              bind(image.statusMessage, at: 9, to: statement) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "write a migration observation", operation: .write)
        }
    }

    private func replaceImageChildren(for image: ManagedBootImage, in database: OpaquePointer) throws {
        try replaceFirmware(image.classification.supportedFirmware, for: image.id, in: database)
        try replaceObservedFirmware(image.classification.observedFirmware ?? [], for: image.id, in: database)
        try replaceOrderedStrings(
            image.classification.requiredRelativePaths,
            table: "image_required_path",
            valueColumn: "relative_path",
            imageID: image.id,
            in: database
        )
        try replaceOrderedStrings(
            image.classification.kernelArguments ?? [],
            table: "image_kernel_argument",
            valueColumn: "argument",
            imageID: image.id,
            in: database
        )
        try replaceExtractedAssetIntegrity(image.extractedAssetIntegrity ?? [], for: image.id, in: database)
    }

    private func replaceFirmware(
        _ firmware: Set<FirmwareKind>,
        for imageID: UUID,
        in database: OpaquePointer
    ) throws {
        try deleteChildren(table: "image_firmware", imageID: imageID, from: database)
        let sql = "INSERT INTO image_firmware(canonical_image_id, firmware) VALUES(?, ?)"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare image firmware", operation: .write)
        }
        defer { sqlite3_finalize(statement) }
        for value in firmware.sorted(by: { $0.rawValue < $1.rawValue }) {
            guard sqlite3_reset(statement) == SQLITE_OK,
                  sqlite3_clear_bindings(statement) == SQLITE_OK,
                  sqlite3_bind_text(statement, 1, imageID.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 2, value.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "write image firmware", operation: .write)
            }
        }
    }

    private func replaceObservedFirmware(
        _ firmware: Set<FirmwareKind>,
        for imageID: UUID,
        in database: OpaquePointer
    ) throws {
        try deleteChildren(table: "image_observed_firmware", imageID: imageID, from: database)
        let sql = "INSERT INTO image_observed_firmware(canonical_image_id, firmware) VALUES(?, ?)"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare observed image firmware", operation: .write)
        }
        defer { sqlite3_finalize(statement) }
        for value in firmware where value == .bios || value == .uefiX64 {
            guard sqlite3_reset(statement) == SQLITE_OK,
                  sqlite3_clear_bindings(statement) == SQLITE_OK,
                  sqlite3_bind_text(statement, 1, imageID.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 2, value.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "write observed image firmware", operation: .write)
            }
        }
    }

    private func replaceOrderedStrings(
        _ values: [String],
        table: String,
        valueColumn: String,
        imageID: UUID,
        in database: OpaquePointer
    ) throws {
        try deleteChildren(table: table, imageID: imageID, from: database)
        let sql = "INSERT INTO \(table)(canonical_image_id, ordinal, \(valueColumn)) VALUES(?, ?, ?)"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare normalized image child", operation: .write)
        }
        defer { sqlite3_finalize(statement) }
        for (ordinal, value) in values.enumerated() {
            guard sqlite3_reset(statement) == SQLITE_OK,
                  sqlite3_clear_bindings(statement) == SQLITE_OK,
                  sqlite3_bind_text(statement, 1, imageID.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_int64(statement, 2, Int64(ordinal)) == SQLITE_OK,
                  sqlite3_bind_text(statement, 3, value, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "write normalized image child", operation: .write)
            }
        }
    }

    private func replaceExtractedAssetIntegrity(
        _ records: [ExtractedAssetIntegrityRecord],
        for imageID: UUID,
        in database: OpaquePointer
    ) throws {
        try deleteChildren(table: "image_asset_integrity", imageID: imageID, from: database)
        let sql = "INSERT INTO image_asset_integrity(canonical_image_id, relative_path, byte_count, sha256) VALUES(?, ?, ?, ?)"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare image asset integrity", operation: .write)
        }
        defer { sqlite3_finalize(statement) }
        for record in records {
            guard sqlite3_reset(statement) == SQLITE_OK,
                  sqlite3_clear_bindings(statement) == SQLITE_OK,
                  sqlite3_bind_text(statement, 1, imageID.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 2, record.relativePath, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_int64(statement, 3, record.byteCount) == SQLITE_OK,
                  sqlite3_bind_text(statement, 4, record.sha256.lowercased(), -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "write image asset integrity", operation: .write)
            }
        }
    }

    private func readFirmware(for imageID: UUID, from database: OpaquePointer) throws -> [FirmwareKind] {
        var statement: OpaquePointer?
        let sql = "SELECT firmware FROM image_firmware WHERE canonical_image_id = ? ORDER BY firmware " +
            "LIMIT \(Self.maximumChildRecordsPerImage + 1)"
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "read image firmware", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, imageID.uuidString, -1, sqliteTransient) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind image firmware", operation: .read)
        }
        var result: [FirmwareKind] = []
        try readRows(from: statement, database: database, context: "read image firmware") {
            guard result.count < Self.maximumChildRecordsPerImage else {
                throw ServiceError.catalogCorrupt("Image firmware exceeds the child-record safety limit.")
            }
            guard let rawValue = text(at: 0, from: statement), let value = FirmwareKind(rawValue: rawValue) else {
                throw ServiceError.catalogCorrupt("A normalized image firmware record is invalid.")
            }
            result.append(value)
        }
        return result
    }

    private func readObservedFirmware(for imageID: UUID, from database: OpaquePointer) throws -> [FirmwareKind] {
        var statement: OpaquePointer?
        let sql = "SELECT firmware FROM image_observed_firmware WHERE canonical_image_id = ? ORDER BY firmware " +
            "LIMIT \(Self.maximumChildRecordsPerImage + 1)"
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "read observed image firmware", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, imageID.uuidString, -1, sqliteTransient) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind observed image firmware", operation: .read)
        }
        var result: [FirmwareKind] = []
        try readRows(from: statement, database: database, context: "read observed image firmware") {
            guard result.count < Self.maximumChildRecordsPerImage else {
                throw ServiceError.catalogCorrupt("Observed image firmware exceeds the child-record safety limit.")
            }
            guard let rawValue = text(at: 0, from: statement),
                  let value = FirmwareKind(rawValue: rawValue),
                  value == .bios || value == .uefiX64 else {
                throw ServiceError.catalogCorrupt("A normalized observed image firmware record is invalid.")
            }
            result.append(value)
        }
        return result
    }

    private func readOrderedStrings(
        table: String,
        valueColumn: String,
        imageID: UUID,
        from database: OpaquePointer
    ) throws -> [String] {
        var statement: OpaquePointer?
        let sql = "SELECT \(valueColumn) FROM \(table) WHERE canonical_image_id = ? ORDER BY ordinal " +
            "LIMIT \(Self.maximumChildRecordsPerImage + 1)"
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "read normalized image child", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, imageID.uuidString, -1, sqliteTransient) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind normalized image child", operation: .read)
        }
        var result: [String] = []
        try readRows(from: statement, database: database, context: "read normalized image child") {
            guard result.count < Self.maximumChildRecordsPerImage else {
                throw ServiceError.catalogCorrupt("An image exceeds the child-record safety limit.")
            }
            guard let value = text(at: 0, from: statement) else {
                throw ServiceError.catalogCorrupt("A normalized image child record is invalid.")
            }
            result.append(value)
        }
        return result
    }

    private func readExtractedAssetIntegrity(
        for imageID: UUID,
        from database: OpaquePointer
    ) throws -> [ExtractedAssetIntegrityRecord] {
        var statement: OpaquePointer?
        let sql = """
            SELECT relative_path, byte_count, sha256 FROM image_asset_integrity
            WHERE canonical_image_id = ? ORDER BY relative_path
            LIMIT \(Self.maximumChildRecordsPerImage + 1)
            """
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "read image asset integrity", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, imageID.uuidString, -1, sqliteTransient) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind image asset integrity", operation: .read)
        }
        var result: [ExtractedAssetIntegrityRecord] = []
        try readRows(from: statement, database: database, context: "read image asset integrity") {
            guard result.count < Self.maximumChildRecordsPerImage else {
                throw ServiceError.catalogCorrupt("Image asset integrity exceeds the child-record safety limit.")
            }
            guard let relativePath = text(at: 0, from: statement), let sha256 = text(at: 2, from: statement) else {
                throw ServiceError.catalogCorrupt("A normalized image asset-integrity record is invalid.")
            }
            result.append(ExtractedAssetIntegrityRecord(
                relativePath: relativePath,
                byteCount: sqlite3_column_int64(statement, 1),
                sha256: sha256
            ))
        }
        return result
    }

    private func canonicalImageIDs(in database: OpaquePointer) throws -> [UUID] {
        var statement: OpaquePointer?
        let sql = "SELECT id FROM canonical_image LIMIT \(Self.maximumCatalogImages + 1)"
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(database, context: "read canonical image identities", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        var result: [UUID] = []
        try readRows(from: statement, database: database, context: "read canonical image identities") {
            guard result.count < Self.maximumCatalogImages else {
                throw ServiceError.catalogCorrupt("The normalized catalog exceeds the image-count safety limit.")
            }
            guard let text = text(at: 0, from: statement), let id = UUID(uuidString: text) else {
                throw ServiceError.catalogCorrupt("A canonical image identity is invalid.")
            }
            result.append(id)
        }
        return result
    }

    private func deleteCanonicalImage(_ id: UUID, from database: OpaquePointer) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "DELETE FROM canonical_image WHERE id = ?", -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(database, context: "prepare canonical image deletion", operation: .write)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, id.uuidString, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "delete a canonical image", operation: .write)
        }
    }

    private func deleteChildren(table: String, imageID: UUID, from database: OpaquePointer) throws {
        var statement: OpaquePointer?
        let sql = "DELETE FROM \(table) WHERE canonical_image_id = ?"
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare normalized child replacement", operation: .write)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, imageID.uuidString, -1, sqliteTransient) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "replace normalized image children", operation: .write)
        }
    }

    // MARK: - Legacy JSON migration

    private var legacyCatalogURL: URL? {
        guard catalogURL.lastPathComponent != Self.legacyFilename else { return nil }
        return catalogURL.deletingLastPathComponent().appendingPathComponent(Self.legacyFilename)
    }

    private func decodeLegacyCatalog(at url: URL) throws -> ImageCatalog {
        do {
            try rejectSymbolicLinkIfPresent(at: url)
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0,
                  metadata.st_mode & S_IFMT == S_IFREG,
                  metadata.st_size > 0,
                  metadata.st_size <= Self.maximumCatalogBytes else {
                throw ServiceError.catalogCorrupt(
                    "The legacy JSON catalog is not a regular file or exceeds the size safety limit."
                )
            }
            let data = try Data(contentsOf: url, options: [.mappedIfSafe])
            var catalog = try decoder.decode(ImageCatalog.self, from: data)
            guard catalog.schemaVersion == ImageCatalog.currentSchemaVersion else {
                throw ServiceError.catalogCorrupt(
                    "Unsupported legacy catalog schema version \(catalog.schemaVersion)."
                )
            }
            do {
                try validateCatalogForPersistence(catalog, allowDuplicateContent: true)
            } catch {
                throw ServiceError.catalogCorrupt("The legacy JSON catalog violates catalog safety limits.")
            }
            for index in catalog.images.indices {
                catalog.images[index].classification.normalizeMountedWindowsIdentity()
            }
            return catalog
        } catch let error as ServiceError {
            throw error
        } catch {
            throw ServiceError.catalogCorrupt("The legacy JSON catalog cannot be decoded: \(error.localizedDescription)")
        }
    }

    private func archiveMigratedLegacyCatalog(at legacyURL: URL) {
        let fileManager = FileManager.default
        var backupURL = legacyURL.deletingLastPathComponent().appendingPathComponent(Self.legacyBackupFilename)
        if fileManager.fileExists(atPath: backupURL.path) {
            backupURL = legacyURL.deletingLastPathComponent()
                .appendingPathComponent("\(Self.legacyBackupFilename)-\(UUID().uuidString)")
        }
        // The SQLite transaction is already durable. A failed rename leaves the
        // original JSON in place as an additional backup; it is never preferred
        // over a populated SQLite catalog on subsequent loads.
        try? fileManager.moveItem(at: legacyURL, to: backupURL)
    }

    // MARK: - SQLite validation helpers

    private func verifyIntegrity(of database: OpaquePointer) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "PRAGMA quick_check(1)", -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(database, context: "check catalog integrity", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW,
              let resultBytes = sqlite3_column_text(statement, 0),
              String(cString: resultBytes) == "ok",
              sqlite3_step(statement) == SQLITE_DONE else {
            throw ServiceError.catalogCorrupt("SQLite integrity checking failed.")
        }
    }

    private static let referencedOnlyClaimViolationSQL = """
        SELECT count(*)
        FROM canonical_image AS image
        JOIN image_location AS location
          ON location.canonical_image_id = image.id AND location.is_primary = 1
        WHERE location.ownership = 'referenced'
          AND NOT EXISTS (
            SELECT 1 FROM source_observation_identity AS identity
            WHERE identity.matched_canonical_image_id = image.id
              AND identity.state IN ('pendingVerification', 'attached')
          )
          AND (
            image.state != 'actionRequired'
            OR image.os_family != 'unknown'
            OR image.architecture != 'unknown'
            OR image.recipe_id IS NOT NULL
            OR image.recipe_pack_id IS NOT NULL
            OR image.recipe_pack_version IS NOT NULL
            OR image.recipe_pack_manifest_sha256 IS NOT NULL
            OR image.windows_media_json IS NOT NULL
            OR image.partition_layout IS NOT NULL
            OR image.detected_base_family IS NOT NULL
            OR image.gemma_assessment_json IS NOT NULL
            OR image.source_integrity_state IS NOT NULL
            OR image.source_integrity_byte_count IS NOT NULL
            OR image.source_integrity_sha256 IS NOT NULL
            OR image.source_integrity_verified_at IS NOT NULL
            OR image.extracted_integrity_state IS NOT NULL
            OR image.extracted_integrity_present != 0
            OR image.kernel_arguments_present != 0
            OR EXISTS (SELECT 1 FROM image_firmware WHERE canonical_image_id = image.id)
            OR EXISTS (SELECT 1 FROM image_observed_firmware WHERE canonical_image_id = image.id)
            OR EXISTS (SELECT 1 FROM image_required_path WHERE canonical_image_id = image.id)
            OR EXISTS (SELECT 1 FROM image_kernel_argument WHERE canonical_image_id = image.id)
            OR EXISTS (SELECT 1 FROM image_asset_integrity WHERE canonical_image_id = image.id)
            OR EXISTS (SELECT 1 FROM boot_profile WHERE canonical_image_id = image.id)
          )
        """

    private func referencedOnlyClaimViolationCount(in database: OpaquePointer) throws -> Int32 {
        try scalarInt32(
            Self.referencedOnlyClaimViolationSQL,
            on: database,
            operation: .read
        )
    }

    /// Schema 13 self-healing: referenced-only cards with no active
    /// (pendingVerification/attached) identity binding may not carry boot
    /// claims. Orphaned claims are downgraded to the legal minimal shape —
    /// display name + actionRequired — so the catalog loads instead of
    /// surfacing catalogCorrupt; the identity-backed verification upgrade or
    /// preparation re-records the classification later.
    @discardableResult
    private func downgradeUnidentifiedReferencedImageClaims(
        in database: OpaquePointer
    ) throws -> Int {
        let offendingIDsSQL = Self.referencedOnlyClaimViolationSQL.replacingOccurrences(
            of: "SELECT count(*)",
            with: "SELECT image.id"
        )
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, offendingIDsSQL, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(
                database,
                context: "prepare unidentified referenced-claim downgrade",
                operation: .read
            )
        }
        var offendingIDs: [String] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let id = text(at: 0, from: statement) {
                offendingIDs.append(id)
            }
        }
        sqlite3_finalize(statement)
        guard !offendingIDs.isEmpty else { return 0 }

        var committed = false
        try execute("BEGIN IMMEDIATE", on: database, operation: .write)
        defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
        let now = Date().timeIntervalSince1970
        let updateSQL = """
            UPDATE canonical_image
            SET os_family = 'unknown',
                architecture = 'unknown',
                recipe_id = NULL,
                recipe_pack_id = NULL,
                recipe_pack_version = NULL,
                recipe_pack_manifest_sha256 = NULL,
                windows_media_json = NULL,
                partition_layout = NULL,
                detected_base_family = NULL,
                gemma_assessment_json = NULL,
                source_integrity_state = NULL,
                source_integrity_byte_count = NULL,
                source_integrity_sha256 = NULL,
                source_integrity_verified_at = NULL,
                extracted_integrity_state = NULL,
                extracted_integrity_present = 0,
                kernel_arguments_present = 0,
                updated_at = ?
            WHERE id = ?
            """
        for imageID in offendingIDs {
            try prepareBindStep(
                updateSQL,
                binding: { handle in
                    sqlite3_bind_double(handle, 1, now) == SQLITE_OK
                        && sqlite3_bind_text(handle, 2, imageID, -1, sqliteTransient) == SQLITE_OK
                },
                context: "downgrade unidentified referenced-image claims",
                in: database
            )
        }
        for table in [
            "image_firmware",
            "image_observed_firmware",
            "image_required_path",
            "image_kernel_argument",
            "image_asset_integrity",
            "boot_profile",
        ] {
            for imageID in offendingIDs {
                try prepareBindStep(
                    "DELETE FROM \(table) WHERE canonical_image_id = ?",
                    binding: { handle in
                        sqlite3_bind_text(handle, 1, imageID, -1, sqliteTransient) == SQLITE_OK
                    },
                    context: "remove unidentified referenced-image claim children",
                    in: database
                )
            }
        }
        try execute("COMMIT", on: database, operation: .write)
        committed = true
        return offendingIDs.count
    }

    private func prepareBindStep(
        _ sql: String,
        binding: (OpaquePointer) -> Bool,
        context: String,
        in database: OpaquePointer
    ) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(database, context: "prepare \(context)", operation: .write)
        }
        defer { sqlite3_finalize(statement) }
        guard binding(statement), sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: context, operation: .write)
        }
    }

    private func verifyExpectedSchema(in database: OpaquePointer) throws {
        let expectedColumns: [String: Set<String>] = [
            "catalog_metadata": ["singleton", "document_schema_version", "revision", "updated_at"],
            "canonical_image": [
                "id", "content_sha256", "original_filename", "byte_count", "sort_order", "imported_at",
                "updated_at", "os_family", "display_name", "release", "architecture", "state",
                "status_message", "recommendation", "recipe_id", "source_integrity_state",
                "source_integrity_byte_count", "source_integrity_sha256", "source_integrity_verified_at",
                "extracted_integrity_state", "extracted_integrity_present", "kernel_arguments_present",
                "recipe_pack_id", "recipe_pack_version", "recipe_pack_manifest_sha256", "windows_media_json",
                "partition_layout", "detected_base_family", "gemma_assessment_json",
            ],
            "image_location": [
                "id", "canonical_image_id", "ownership", "stored_filename", "bookmark", "bookmark_sha256",
                "volume_identifier_hint", "availability", "is_primary", "verified_at", "created_at",
            ],
            "image_firmware": ["canonical_image_id", "firmware"],
            "image_observed_firmware": ["canonical_image_id", "firmware"],
            "image_required_path": ["canonical_image_id", "ordinal", "relative_path"],
            "image_kernel_argument": ["canonical_image_id", "ordinal", "argument"],
            "image_asset_integrity": ["canonical_image_id", "relative_path", "byte_count", "sha256"],
            "image_observation": [
                "id", "canonical_image_id", "source_id", "kind", "observed_at", "original_filename",
                "stored_filename", "content_sha256", "byte_count", "state", "message",
            ],
            "catalog_operation": [
                "id", "kind", "phase", "canonical_image_id", "requested_at", "updated_at", "completed_at",
                "progress_completed", "progress_total", "message", "failure_code", "retryable",
            ],
            "boot_profile": [
                "id", "canonical_image_id", "name", "enabled", "is_default", "custom_script", "customization_json", "created_at", "updated_at",
                "sort_order", "timeout_seconds", "revision", "install_mode", "automation_adapter",
                "automation_pack_id", "automation_pack_version", "automation_pack_manifest_sha256",
                "automation_bundle_path", "automation_bundle_byte_count", "automation_bundle_sha256", "windows_smb_mode",
                "unattended_payload_json",
            ],
            "boot_profile_firmware": ["profile_id", "firmware"],
            "boot_profile_kernel_argument": ["profile_id", "ordinal", "argument"],
            "client_session": [
                "id", "mac_address", "ip_address", "host_name", "architecture", "firmware", "vendor", "started_at",
                "ended_at", "stage", "canonical_image_id", "profile_id", "bytes_transferred", "error_description",
                "failure_insight", "deployment_run_identity",
            ],
            "client_session_event": ["id", "session_id", "sequence", "timestamp", "stage", "message"],
            "boot_recipe": [
                "id", "version", "display_name", "provider_id", "os_family", "release_constraint", "architecture",
                "strategy", "secure_boot_policy", "provenance_url", "manifest_sha256", "trust_state", "enabled",
                "installed_at", "updated_at",
            ],
            "media_provider": [
                "id", "name", "kind", "manifest_url", "manifest_sha256", "trust_state", "enabled", "created_at", "updated_at",
            ],
            "compatibility_evidence": [
                "id", "canonical_image_id", "recipe_id", "provider_id", "kind", "state", "artifact_path",
                "artifact_sha256", "captured_at", "expires_at", "notes",
            ],
            "image_category": ["id", "parent_id", "name", "sort_order", "created_at", "updated_at"],
            "image_category_membership": ["canonical_image_id", "category_id", "created_at"],
            "image_tag": ["id", "name", "created_at", "updated_at"],
            "image_tag_membership": ["canonical_image_id", "tag_id", "created_at"],
            "recipe_pack_state": ["singleton", "revision"],
            "recipe_pack": [
                "pack_id", "version", "manifest_sha256", "publisher_id", "provenance",
                "trust_policy", "signature_algorithm", "key_id", "lifecycle_state",
                "manifest_json", "recipe_count", "asset_count", "asset_bytes",
                "release_notes", "installed_at", "activated_at",
            ],
            "recipe_pack_asset": ["pack_id", "version", "relative_path", "byte_count", "sha256"],
            "local_recipe_trust_state": ["singleton", "revision"],
            "local_recipe_trust_approval": ["id", "pack_id", "version", "manifest_sha256", "archive_sha256",
                "publisher_id", "key_id", "public_key", "public_key_fingerprint_sha256", "approved_at", "revoked_at"],
            "download_state": ["singleton", "revision"],
            "download_provider": [
                "provider_id", "version", "manifest_sha256", "publisher", "provenance",
                "trust_tier", "signature_algorithm", "key_id", "lifecycle_state",
                "manifest_json", "artifact_count", "installed_at", "activated_at",
            ],
            "download_job": [
                "id", "provider_id", "provider_version", "provider_manifest_sha256", "artifact_id",
                "artifact_display_name", "filename", "destination_mode", "automatically_import", "state",
                "verification_state", "expected_byte_count", "received_byte_count", "expected_sha256",
                "actual_sha256", "source_id", "source_url", "resolved_url", "etag", "last_modified",
                "retry_count", "staging_relative_path", "completed_relative_path", "canonical_image_id",
                "created_at", "updated_at", "completed_at", "failure_code", "failure_message",
            ],
            "download_job_event": ["id", "job_id", "sequence", "timestamp", "kind", "message"],
            "library_source": [
                "id", "name", "enabled", "bookmark", "bookmark_sha256", "folder_display_hint",
                "recursive", "include_patterns", "exclude_patterns", "created_at", "updated_at",
                "last_scan_attempted_at", "last_scan_succeeded_at", "availability", "error_code",
                "error_message", "volume_identifier_hint", "bookmark_is_stale", "revision", "sort_order",
                "access_policy", "access_released",
            ],
            "discovered_library_image": [
                "id", "source_id", "relative_path", "filename", "byte_count", "modification_date",
                "file_resource_identifier", "volume_identifier", "discovered_at", "availability",
                "last_seen_at", "missing_since", "discovery_inspection_state", "discovery_family",
                "discovery_source_revision", "discovery_observation_fingerprint_sha256",
            ],
            "source_observation_identity": [
                "observation_id", "observation_fingerprint_sha256", "state", "content_sha256",
                "verified_byte_count", "verified_at", "matched_canonical_image_id", "image_location_id",
            ],
            "source_observation_reconciliation_receipt": [
                "command_id", "source_id", "observation_id", "expected_source_revision",
                "bookmark_sha256", "result_json", "commit_decided_at", "request_intent",
                "expected_observation_fingerprint_sha256", "expected_content_sha256",
                "expected_verified_byte_count",
            ],
            "library_source_reconciler": ["source_id", "authority_json", "receipt_json"],
            "library_source_scan_generation": ["generation_id", "source_id", "state", "started_at", "generation_json", "receipt_json"],
            "library_source_scan_item": ["generation_id", "observation_id", "relative_path", "relative_path_key", "filesystem_identity_sha256", "payload"],
            "windows_driver_source": [
                "id", "source_kind", "source_name", "display_hint", "source_sha256",
                "source_byte_count", "disposition", "inf_record_count", "executable_record_count",
                "architecture_count", "hardware_id_count", "inspected_at", "created_at", "updated_at",
                "revision",
            ],
        ]
        for (table, columns) in expectedColumns {
            guard try tableExists(table, in: database), try columnNames(table, in: database) == columns else {
                throw ServiceError.catalogCorrupt("SQLite schema 13 has an incomplete \(table) table.")
            }
        }
        try verifyExactPersistedSchemaInventory(
            expectedUserTables: Set(expectedColumns.keys),
            in: database
        )
        guard !(try tableExists("catalog_state", in: database)),
              try indexExists("canonical_image_content_sha256", in: database),
              try indexExists("image_location_primary", in: database),
              try indexExists("image_observation_image_time", in: database),
              try indexExists("catalog_operation_updated", in: database),
              try indexExists("boot_profile_order", in: database),
              try indexExists("library_source_bookmark_digest", in: database),
              try indexExists("discovered_library_image_source_path", in: database),
              try indexExists("discovered_library_image_filename", in: database),
              try indexExists("discovered_library_image_availability", in: database),
              try indexExists("source_observation_identity_content_match", in: database),
              try indexExists("source_observation_identity_canonical", in: database),
              try indexExists("source_observation_reconciliation_receipt_time", in: database),
              try indexExists("windows_driver_source_updated", in: database),
              try triggerExists("source_observation_identity_location_delete", in: database),
              try triggerExists("source_observation_identity_canonical_delete", in: database),
              try indexExists("recipe_pack_manifest_digest", in: database),
              try indexExists("recipe_pack_one_active", in: database),
              try indexExists("recipe_pack_one_previous", in: database),
              try indexExists("recipe_pack_listing", in: database),
              try indexExists("download_provider_manifest_digest", in: database),
              try indexExists("download_provider_one_active", in: database),
              try indexExists("download_provider_one_previous", in: database),
              try indexExists("download_provider_listing", in: database),
              try indexExists("download_job_listing", in: database),
              try indexExists("download_job_state", in: database),
              try indexExists("download_job_event_order", in: database) else {
            throw ServiceError.catalogCorrupt("SQLite schema 13 is missing a required table, index, or trigger.")
        }
        guard try scalarInt32(
            "SELECT count(*) FROM catalog_metadata",
            on: database,
            operation: .read
        ) == 1 else {
            throw ServiceError.catalogCorrupt("SQLite schema 13 must contain exactly one catalog metadata row.")
        }
        guard try scalarInt32(
            "SELECT count(*) - count(DISTINCT sort_order) FROM library_source",
            on: database,
            operation: .read
        ) == 0,
        try scalarInt32(
            """
            SELECT count(*) FROM library_source AS source
            WHERE source.sort_order != (
                SELECT count(*) FROM library_source AS preceding
                WHERE preceding.sort_order < source.sort_order
            )
            """,
            on: database,
            operation: .read
        ) == 0 else {
            throw ServiceError.catalogCorrupt(
                "SQLite schema 13 contains a duplicated or non-contiguous library source order."
            )
        }
        guard try scalarInt32(
            """
            SELECT count(*) FROM canonical_image AS image
            WHERE (SELECT count(*) FROM image_location AS location
                   WHERE location.canonical_image_id = image.id AND location.is_primary = 1) != 1
            """,
            on: database,
            operation: .read
        ) == 0,
        try scalarInt32(
            """
            SELECT count(*)
            FROM image_location AS location
            JOIN canonical_image AS image ON image.id = location.canonical_image_id
            WHERE (location.ownership = 'managed' AND (location.stored_filename IS NULL OR location.bookmark IS NOT NULL OR location.bookmark_sha256 IS NOT NULL))
               OR (location.ownership = 'referenced' AND (location.stored_filename IS NOT NULL OR location.bookmark IS NULL OR location.bookmark_sha256 IS NULL))
               OR (location.ownership = 'hybrid' AND (location.stored_filename IS NULL OR location.bookmark IS NULL OR location.bookmark_sha256 IS NULL))
               OR (location.is_primary = 1 AND location.stored_filename IS NULL AND (
                    location.ownership != 'referenced'
                    OR image.state != 'actionRequired'
                    OR EXISTS (
                        SELECT 1 FROM image_location AS managed
                        WHERE managed.canonical_image_id = image.id
                          AND managed.ownership IN ('managed', 'hybrid')
                    )
               ))
            """,
            on: database,
            operation: .read
        ) == 0 else {
            throw ServiceError.catalogCorrupt("SQLite schema 13 contains an invalid image-location ownership shape.")
        }
        // Schema 13: referenced-only cards may not carry boot claims without
        // an active (pendingVerification/attached) identity binding. Orphaned
        // claims — left behind by source removal (the observation cascade),
        // legacy migration, or save round-trips — self-heal to the legal
        // minimal shape (display name + actionRequired) instead of blocking
        // every load with catalogCorrupt. Anything the downgrade cannot
        // clear still fails closed.
        if try referencedOnlyClaimViolationCount(in: database) != 0 {
            try downgradeUnidentifiedReferencedImageClaims(in: database)
        }
        guard try referencedOnlyClaimViolationCount(in: database) == 0 else {
            throw ServiceError.catalogCorrupt(
                "SQLite schema 13 contains boot claims for a referenced-only canonical image."
            )
        }
        guard try scalarInt32(
            """
            SELECT count(*) FROM boot_profile
            WHERE revision = ''
               OR revision GLOB '*[^0-9]*'
               OR (length(revision) > 1 AND substr(revision, 1, 1) = '0')
               OR length(revision) > 19
               OR (length(revision) = 19 AND revision > '9223372036854775807')
               OR CAST(revision AS INTEGER) < 1
               OR (is_default = 1 AND enabled = 0)
               OR (install_mode = 'manual' AND (
                    automation_adapter IS NOT NULL
                    OR automation_pack_id IS NOT NULL
                    OR automation_pack_version IS NOT NULL
                    OR automation_pack_manifest_sha256 IS NOT NULL
                    OR automation_bundle_path IS NOT NULL
                    OR automation_bundle_byte_count IS NOT NULL
                    OR automation_bundle_sha256 IS NOT NULL
               ))
               OR (install_mode = 'automated' AND (
                    automation_adapter IS NULL
                    OR automation_pack_id IS NULL
                    OR automation_pack_version IS NULL
                    OR automation_pack_manifest_sha256 IS NULL
                    OR automation_bundle_path IS NULL
                    OR automation_bundle_byte_count IS NULL
                    OR automation_bundle_sha256 IS NULL
               ))
               OR (automation_adapter IS NOT NULL AND automation_adapter NOT IN (
                    'ubuntuAutoinstall', 'debianPreseed', 'fedoraKickstart', 'ignition', 'windowsUnattend'
               ))
               OR (automation_pack_manifest_sha256 IS NOT NULL AND (
                    length(automation_pack_manifest_sha256) != 64
                    OR lower(automation_pack_manifest_sha256) != automation_pack_manifest_sha256
                    OR automation_pack_manifest_sha256 GLOB '*[^0-9a-f]*'
               ))
               OR (automation_bundle_sha256 IS NOT NULL AND (
                    length(automation_bundle_sha256) != 64
                    OR lower(automation_bundle_sha256) != automation_bundle_sha256
                    OR automation_bundle_sha256 GLOB '*[^0-9a-f]*'
               ))
               OR windows_smb_mode NOT IN ('authenticatedSession', 'notRequired', 'guestLabNonQualifying')
               OR (unattended_payload_json IS NOT NULL AND length(unattended_payload_json) NOT BETWEEN 1 AND 262144)
               OR automation_bundle_byte_count > 16777216
            """,
            on: database,
            operation: .read
        ) == 0,
        try scalarInt32(
            """
            SELECT CASE
                WHEN (SELECT count(*) FROM boot_profile WHERE enabled = 1) = 0
                    THEN (SELECT count(*) FROM boot_profile WHERE is_default = 1)
                ELSE ABS((SELECT count(*) FROM boot_profile WHERE enabled = 1 AND is_default = 1) - 1)
            END
            """,
            on: database,
            operation: .read
        ) == 0 else {
            throw ServiceError.catalogCorrupt(
                "SQLite schema 13 contains an invalid boot profile default, revision, or install mode."
            )
        }
        guard try scalarInt32(
            """
            SELECT CASE
                WHEN count(*) = 0 THEN 0
                WHEN min(sort_order) = 0
                 AND max(sort_order) = count(*) - 1
                 AND count(DISTINCT sort_order) = count(*) THEN 0
                ELSE 1
            END
            FROM boot_profile
            """,
            on: database,
            operation: .read
        ) == 0 else {
            throw ServiceError.catalogCorrupt("SQLite schema 6 contains a non-contiguous boot profile order.")
        }
        guard try scalarInt32(
            """
            SELECT count(*)
            FROM library_source
            WHERE revision < 1 OR revision > 9223372036854775807
            """,
            on: database,
            operation: .read
        ) == 0 else {
            throw ServiceError.catalogCorrupt("SQLite schema 6 contains an invalid library source revision.")
        }
        guard try scalarInt32(
            """
            SELECT count(*)
            FROM discovered_library_image
            WHERE last_seen_at < discovered_at
               OR (availability = 'missing') != (missing_since IS NOT NULL)
               OR (missing_since IS NOT NULL AND missing_since < last_seen_at)
            """,
            on: database,
            operation: .read
        ) == 0 else {
            throw ServiceError.catalogCorrupt("SQLite schema 6 contains inconsistent source observation state.")
        }
        guard try scalarInt32(
            """
            SELECT count(*)
            FROM discovered_library_image AS observation
            JOIN library_source AS source ON source.id = observation.source_id
            WHERE (observation.discovery_inspection_state = 'unavailable' AND (
                    observation.discovery_family IS NOT NULL
                    OR observation.discovery_source_revision IS NOT NULL
                    OR observation.discovery_observation_fingerprint_sha256 IS NOT NULL
                  ))
               OR (observation.discovery_inspection_state = 'inspected' AND (
                    observation.discovery_family IS NULL
                    OR observation.discovery_source_revision IS NULL
                    OR observation.discovery_source_revision != source.revision
                    OR observation.discovery_observation_fingerprint_sha256 IS NULL
                    OR length(observation.discovery_observation_fingerprint_sha256) != 64
                    OR lower(observation.discovery_observation_fingerprint_sha256)
                        != observation.discovery_observation_fingerprint_sha256
                    OR observation.discovery_observation_fingerprint_sha256 GLOB '*[^0-9a-f]*'
                  ))
            """,
            on: database,
            operation: .read
        ) == 0 else {
            throw ServiceError.catalogCorrupt(
                "SQLite schema 24 contains stale or malformed discovery-inspection authority."
            )
        }
        guard try scalarInt32(
            """
            SELECT count(*)
            FROM source_observation_identity AS identity
            JOIN discovered_library_image AS observation
              ON observation.id = identity.observation_id
            LEFT JOIN canonical_image AS image
              ON image.id = identity.matched_canonical_image_id
            LEFT JOIN image_location AS location
              ON location.id = identity.image_location_id
            WHERE length(identity.observation_fingerprint_sha256) != 64
               OR lower(identity.observation_fingerprint_sha256) != identity.observation_fingerprint_sha256
               OR identity.observation_fingerprint_sha256 GLOB '*[^0-9a-f]*'
               OR length(identity.content_sha256) != 64
               OR lower(identity.content_sha256) != identity.content_sha256
               OR identity.content_sha256 GLOB '*[^0-9a-f]*'
               OR identity.verified_byte_count < 1
               OR (identity.state != 'stale'
                   AND identity.verified_byte_count != observation.byte_count)
               OR (identity.matched_canonical_image_id IS NOT NULL AND (
                    image.id IS NULL
                    OR location.id IS NULL
                    OR location.canonical_image_id != image.id
                    OR location.ownership != 'referenced'
                    OR image.content_sha256 != identity.content_sha256
                    OR image.byte_count != identity.verified_byte_count
               ))
            """,
            on: database,
            operation: .read
        ) == 0 else {
            throw ServiceError.catalogCorrupt(
                "SQLite schema 13 contains inconsistent source-observation identity state."
            )
        }
        guard try scalarInt32(
            """
            SELECT count(*) FROM source_observation_reconciliation_receipt
            WHERE length(command_id) != 36
               OR length(source_id) != 36
               OR length(observation_id) != 36
               OR expected_source_revision < 1
               OR expected_source_revision >= 9223372036854775807
               OR length(bookmark_sha256) != 64
               OR lower(bookmark_sha256) != bookmark_sha256
               OR bookmark_sha256 GLOB '*[^0-9a-f]*'
               OR request_intent NOT IN ('verifyOnly', 'addReference')
               OR (request_intent = 'verifyOnly' AND (
                    expected_observation_fingerprint_sha256 IS NOT NULL
                    OR expected_content_sha256 IS NOT NULL
                    OR expected_verified_byte_count IS NOT NULL
               ))
               OR (request_intent = 'addReference' AND (
                    expected_observation_fingerprint_sha256 IS NULL
                    OR length(expected_observation_fingerprint_sha256) != 64
                    OR lower(expected_observation_fingerprint_sha256) != expected_observation_fingerprint_sha256
                    OR expected_observation_fingerprint_sha256 GLOB '*[^0-9a-f]*'
                    OR expected_verified_byte_count IS NULL
                    OR expected_verified_byte_count < 1
                    OR (expected_content_sha256 IS NOT NULL AND (
                        length(expected_content_sha256) != 64
                        OR lower(expected_content_sha256) != expected_content_sha256
                        OR expected_content_sha256 GLOB '*[^0-9a-f]*'
                    ))
               ))
               OR typeof(result_json) != 'blob'
               OR length(result_json) < 1
               OR length(result_json) > 65536
            """,
            on: database,
            operation: .read
        ) == 0,
        try scalarInt32(
            "SELECT count(*) FROM source_observation_reconciliation_receipt",
            on: database,
            operation: .read
        ) <= Int32(Self.maximumSourceObservationReceipts) else {
            throw ServiceError.catalogCorrupt(
                "SQLite schema 13 contains invalid or excessive source-observation replay receipts."
            )
        }
        guard try scalarInt32(
            "SELECT count(*) FROM recipe_pack_state",
            on: database,
            operation: .read
        ) == 1,
        try scalarInt32(
            """
            SELECT count(*) FROM recipe_pack_state
            WHERE revision = ''
               OR revision GLOB '*[^0-9]*'
               OR (length(revision) > 1 AND substr(revision, 1, 1) = '0')
               OR length(revision) > 19
               OR (length(revision) = 19 AND revision > '9223372036854775807')
            """,
            on: database,
            operation: .read
        ) == 0,
        try scalarInt32(
            "SELECT count(*) FROM recipe_pack WHERE lifecycle_state = 'active'",
            on: database,
            operation: .read
        ) <= 1,
        try scalarInt32(
            "SELECT count(*) FROM recipe_pack WHERE lifecycle_state = 'previous'",
            on: database,
            operation: .read
        ) <= 1 else {
                throw ServiceError.catalogCorrupt("SQLite catalog contains inconsistent recipe-pack lifecycle state.")
        }
        guard try scalarInt32("SELECT count(*) FROM download_state", on: database, operation: .read) == 1,
              try scalarInt32(
                """
                SELECT count(*) FROM download_state
                WHERE revision = ''
                   OR revision GLOB '*[^0-9]*'
                   OR (length(revision) > 1 AND substr(revision, 1, 1) = '0')
                   OR length(revision) > 19
                   OR (length(revision) = 19 AND revision > '9223372036854775807')
                """,
                on: database,
                operation: .read
              ) == 0,
              try scalarInt32(
                """
                SELECT count(*) FROM (
                    SELECT provider_id FROM download_provider
                    WHERE lifecycle_state = 'active'
                    GROUP BY provider_id HAVING count(*) > 1
                )
                """,
                on: database,
                operation: .read
              ) == 0,
              try scalarInt32(
                """
                SELECT count(*) FROM (
                    SELECT provider_id FROM download_provider
                    WHERE lifecycle_state = 'previous'
                    GROUP BY provider_id HAVING count(*) > 1
                )
                """,
                on: database,
                operation: .read
              ) == 0,
              try scalarInt32(
                """
                SELECT count(*) FROM download_provider
                WHERE NOT (
                    (trust_tier = 'officialBuiltIn'
                        AND signature_algorithm = 'applicationBundleSeal'
                        AND key_id = 'application-bundle')
                    OR (trust_tier IN ('officialUserConfigured', 'communitySigned')
                        AND signature_algorithm = 'ed25519')
                    OR (trust_tier = 'userTrusted'
                        AND signature_algorithm = 'none'
                        AND key_id = 'explicit-local-user-trust')
                )
                """,
                on: database,
                operation: .read
              ) == 0,
              try scalarInt32(
                """
                SELECT count(*) FROM download_job
                WHERE received_byte_count > expected_byte_count
                   OR (failure_code IS NULL) != (failure_message IS NULL)
                   OR (state = 'failed') != (failure_code IS NOT NULL)
                   OR (state IN ('completed', 'failed', 'cancelled')) != (completed_at IS NOT NULL)
                   OR (automatically_import = 1 AND destination_mode != 'managedLibrary')
                """,
                on: database,
                operation: .read
              ) == 0 else {
            throw ServiceError.catalogCorrupt("SQLite schema 13 contains inconsistent download state.")
        }
        guard try scalarInt64(
            "SELECT count(*) FROM canonical_image",
            on: database,
            operation: .read
        ) <= Int64(Self.maximumCatalogImages) else {
            throw ServiceError.catalogCorrupt("The normalized catalog exceeds the image-count safety limit.")
        }
        guard try scalarInt32(
            """
            SELECT count(*) FROM windows_driver_source
            WHERE length(source_sha256) != 64
               OR lower(source_sha256) != source_sha256
               OR source_sha256 GLOB '*[^0-9a-f]*'
               OR source_byte_count <= 0
               OR inf_record_count NOT BETWEEN 0 AND 1024
               OR executable_record_count NOT BETWEEN 0 AND 1024
               OR architecture_count NOT BETWEEN 0 AND 64
               OR hardware_id_count NOT BETWEEN 0 AND 16384
               OR revision <= 0
               OR inspected_at < created_at
               OR inspected_at > updated_at
               OR (source_kind = 'selfExtractingExecutable' AND disposition != 'requiresExtraction')
               OR (disposition = 'noDriverINF' AND inf_record_count != 0)
            """,
            on: database,
            operation: .read
        ) == 0,
        try scalarInt64(
            "SELECT count(*) FROM windows_driver_source",
            on: database,
            operation: .read
        ) <= Int64(Self.maximumNormalizedRecords) else {
            throw ServiceError.catalogCorrupt("SQLite contains an invalid or excessive Windows driver-source inventory.")
        }
        guard try scalarInt32(
            """
            SELECT count(*)
            FROM canonical_image AS image
            LEFT JOIN image_location AS location
              ON location.canonical_image_id = image.id AND location.is_primary = 1
            WHERE location.id IS NULL
            """,
            on: database,
            operation: .read
        ) == 0 else {
            throw ServiceError.catalogCorrupt("A canonical image is missing its primary location.")
        }
        guard try scalarInt32(
            """
            SELECT count(*) FROM canonical_image
            WHERE (recipe_pack_id IS NULL) != (recipe_pack_version IS NULL)
               OR (recipe_pack_id IS NULL) != (recipe_pack_manifest_sha256 IS NULL)
            """,
            on: database,
            operation: .read
        ) == 0 else {
            throw ServiceError.catalogCorrupt("A canonical image has an incomplete recipe-pack binding.")
        }
        let normalizedRecordCount = try scalarInt64(
            """
            SELECT
                (SELECT count(*) FROM canonical_image) +
                (SELECT count(*) FROM image_location) +
                (SELECT count(*) FROM image_firmware) +
                (SELECT count(*) FROM image_required_path) +
                (SELECT count(*) FROM image_kernel_argument) +
                (SELECT count(*) FROM image_asset_integrity) +
                (SELECT count(*) FROM image_observation) +
                (SELECT count(*) FROM source_observation_identity) +
                (SELECT count(*) FROM source_observation_reconciliation_receipt)
            """,
            on: database,
            operation: .read
        )
        guard normalizedRecordCount >= 0,
              normalizedRecordCount <= Int64(Self.maximumNormalizedRecords) else {
            throw ServiceError.catalogCorrupt("The normalized catalog exceeds the record-count safety limit.")
        }
        guard try scalarInt32(
            """
            SELECT count(*) FROM (
                SELECT canonical_image_id FROM image_firmware
                    GROUP BY canonical_image_id HAVING count(*) > \(Self.maximumChildRecordsPerImage)
                UNION ALL
                SELECT canonical_image_id FROM image_required_path
                    GROUP BY canonical_image_id HAVING count(*) > \(Self.maximumChildRecordsPerImage)
                UNION ALL
                SELECT canonical_image_id FROM image_kernel_argument
                    GROUP BY canonical_image_id HAVING count(*) > \(Self.maximumChildRecordsPerImage)
                UNION ALL
                SELECT canonical_image_id FROM image_asset_integrity
                    GROUP BY canonical_image_id HAVING count(*) > \(Self.maximumChildRecordsPerImage)
                UNION ALL
                SELECT canonical_image_id FROM image_location
                    GROUP BY canonical_image_id HAVING count(*) > \(PXECore.ImageLocationDisclosureListing.maximumLocations)
            )
            """,
            on: database,
            operation: .read
        ) == 0 else {
            throw ServiceError.catalogCorrupt("A canonical image exceeds the child-record safety limit.")
        }
        guard try scalarInt32(
            "SELECT count(*) FROM pragma_foreign_key_list('discovered_library_image') " +
            "WHERE \"table\" = 'library_source' AND \"from\" = 'source_id' AND on_delete = 'CASCADE'",
            on: database,
            operation: .read
        ) == 1,
        try scalarInt32(
            "SELECT count(*) FROM pragma_foreign_key_list('source_observation_identity') " +
            "WHERE \"table\" = 'discovered_library_image' AND \"from\" = 'observation_id' AND on_delete = 'CASCADE'",
            on: database,
            operation: .read
        ) == 1,
        try scalarInt32(
            "SELECT count(*) FROM pragma_foreign_key_list('source_observation_identity') " +
            "WHERE \"table\" = 'canonical_image' AND \"from\" = 'matched_canonical_image_id' AND on_delete = 'SET NULL'",
            on: database,
            operation: .read
        ) == 1,
        try scalarInt32(
            "SELECT count(*) FROM pragma_foreign_key_list('source_observation_identity') " +
            "WHERE \"table\" = 'image_location' AND \"from\" = 'image_location_id' AND on_delete = 'SET NULL'",
            on: database,
            operation: .read
        ) == 1,
        try scalarInt32(
            """
            SELECT count(*) FROM pragma_index_list('source_observation_identity') AS index_list
            WHERE index_list."unique" = 1
              AND (SELECT group_concat(name, ',') FROM pragma_index_info(index_list.name)) = 'image_location_id'
            """,
            on: database,
            operation: .read
        ) == 1 else {
            throw ServiceError.catalogCorrupt("SQLite schema 13 is missing source-observation ownership constraints.")
        }
        guard try scalarInt32(
            "SELECT count(*) FROM pragma_foreign_key_list('source_observation_reconciliation_receipt')",
            on: database,
            operation: .read
        ) == 0 else {
            throw ServiceError.catalogCorrupt(
                "SQLite schema 13 replay receipts must not depend on mutable catalog rows."
            )
        }
        guard try scalarInt32("SELECT count(*) FROM pragma_foreign_key_check", on: database, operation: .read) == 0 else {
            throw ServiceError.catalogCorrupt("SQLite source records violate foreign-key ownership.")
        }
        try validateMetadataBounds(in: database, operation: .read)
    }

    private enum CatalogSchemaTokenTag: UInt8 {
        case word = 1
        case stringLiteral = 2
        case quotedIdentifier = 3
        case number = 4
        case symbol = 5
    }

    private struct CatalogSchemaToken: Equatable {
        let tag: CatalogSchemaTokenTag
        let value: String
    }

    private enum CatalogSchemaManifestField {
        case text(String)
        case integer(Int64)
        case floatingPointBits(UInt64)
        case tokens([CatalogSchemaToken])
    }

    private func appendCatalogSchemaUInt64(
        _ value: UInt64,
        to data: inout Data
    ) {
        var bigEndian = value.bigEndian
        withUnsafeBytes(of: &bigEndian) { bytes in
            data.append(contentsOf: bytes)
        }
    }

    private func catalogSchemaManifestPayload(
        for field: CatalogSchemaManifestField
    ) -> (tag: UInt8, bytes: Data) {
        switch field {
        case .text(let value):
            return (1, Data(value.utf8))
        case .integer(let value):
            var bytes = Data()
            appendCatalogSchemaUInt64(UInt64(bitPattern: value), to: &bytes)
            return (2, bytes)
        case .floatingPointBits(let value):
            var bytes = Data()
            appendCatalogSchemaUInt64(value, to: &bytes)
            return (3, bytes)
        case .tokens(let tokens):
            var bytes = Data()
            appendCatalogSchemaUInt64(UInt64(tokens.count), to: &bytes)
            for token in tokens {
                bytes.append(token.tag.rawValue)
                let valueBytes = Data(token.value.utf8)
                appendCatalogSchemaUInt64(UInt64(valueBytes.count), to: &bytes)
                bytes.append(valueBytes)
            }
            return (4, bytes)
        }
    }

    private func catalogSchemaManifestRecord(
        kind: String,
        fields: [CatalogSchemaManifestField?]
    ) -> Data {
        var record = Data()
        record.append(0x52)
        let kindBytes = Data(kind.utf8)
        appendCatalogSchemaUInt64(UInt64(kindBytes.count), to: &record)
        record.append(kindBytes)
        appendCatalogSchemaUInt64(UInt64(fields.count), to: &record)
        for field in fields {
            guard let field else {
                record.append(0)
                appendCatalogSchemaUInt64(0, to: &record)
                continue
            }
            record.append(1)
            let payload = catalogSchemaManifestPayload(for: field)
            record.append(payload.tag)
            appendCatalogSchemaUInt64(UInt64(payload.bytes.count), to: &record)
            record.append(payload.bytes)
        }
        return record
    }

    private func catalogSchemaManifest(records: [Data]) -> Data {
        var manifest = Data([0x50, 0x58, 0x45, 0x43, 0x53, 0x4d, 0x02])
        let ordered = records.sorted { left, right in
            left.lexicographicallyPrecedes(right)
        }
        appendCatalogSchemaUInt64(UInt64(ordered.count), to: &manifest)
        for record in ordered {
            appendCatalogSchemaUInt64(UInt64(record.count), to: &manifest)
            manifest.append(record)
        }
        return manifest
    }

    /// Schema v23 is an operational contract, not merely a collection of
    /// required names. This inventory binds every persisted schema object,
    /// table flag/column, index key/collation/order/origin/partial bit, and
    /// foreign-key action. Canonical SQL tokens make comments irrelevant while
    /// preserving string literals as data rather than executable authority.
    /// Typed, length-prefixed binary framing keeps token, field, and record
    /// boundaries injective even when persisted SQL contains control bytes.
    private func verifyExactPersistedSchemaInventory(
        expectedUserTables: Set<String>,
        in database: OpaquePointer
    ) throws {
        guard try catalogSchemaObjectNames(
            type: "table",
            namePredicate: "name NOT LIKE 'sqlite_%'",
            in: database
        ) == expectedUserTables,
        try catalogSchemaObjectNames(
            type: "view",
            namePredicate: "1",
            in: database
        ).isEmpty,
        try catalogSchemaObjectNames(
            type: "trigger",
            namePredicate: "1",
            in: database
        ) == [
            "source_observation_identity_location_delete",
            "source_observation_identity_canonical_delete",
        ],
        try catalogSchemaObjectNames(
            type: "table",
            namePredicate: "name LIKE 'sqlite_%'",
            in: database
        ).isEmpty else {
            throw ServiceError.catalogCorrupt(
                "SQLite catalog schema v24 contains an unexpected table, view, trigger, or internal table."
            )
        }

        try verifyFolderGenerationSchema(in: database)
        try verifySupportedSchemaTwentyFourProjection(in: database)
    }

    private func verifySupportedSchemaTwentyFourProjection(in database: OpaquePointer) throws {
        let reader = try scalarInt32("PRAGMA user_version", on: database, operation: .read)
        if reader < 28 {
            guard try scalarInt32("SELECT count(*) FROM sqlite_schema WHERE tbl_name IN ('local_recipe_trust_state', 'local_recipe_trust_approval')",
                on: database, operation: .read) == 0 else {
                throw ServiceError.catalogCorrupt("A predecessor catalog contains unreviewed local recipe trust objects.")
            }
        } else {
            try verifyLocalRecipeTrustSchema(in: database)
        }
        let manifest = try catalogPersistedSchemaManifest(in: database)
        let digest = SHA256.hash(data: manifest).map {
            String(format: "%02x", $0)
        }.joined()
        // These are the preserved v24 manifest digests before the exact v25
        // additive objects above are projected out. The second is the deployed schema-v2 lineage:
        // those catalogs predate several library-source column CHECK clauses,
        // and the additive migrations intentionally preserve that SQLite DDL.
        // Both inventories are closed-world manifests; no third layout is
        // accepted merely because it has the expected names or columns.
        let expectedDigests: Set<String> = [
            "aa4893903a861e8b04369403dac5c78363a1865faa2dd38abf66e4540bbec59a",
            "846d8bf26c8532a225e820b346ae15bb4a5b3a92a00a032bc27eb8a5c51f2c15",
        ]
        guard expectedDigests.contains(digest) else {
            throw ServiceError.catalogCorrupt(
                "SQLite catalog schema v24 inventory digest is invalid (observed \(digest))."
            )
        }
    }

    private func catalogSchemaObjectNames(
        type: String,
        namePredicate: String,
        in database: OpaquePointer
    ) throws -> Set<String> {
        var statement: OpaquePointer?
        let sql = "SELECT name FROM sqlite_schema WHERE type = ? AND \(namePredicate)"
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement,
              sqlite3_bind_text(statement, 1, type, -1, sqliteTransient) == SQLITE_OK else {
            throw currentSQLiteError(
                database,
                context: "prepare exact catalog schema inventory",
                operation: .read
            )
        }
        defer { sqlite3_finalize(statement) }
        var names: Set<String> = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                guard sqlite3_column_type(statement, 0) == SQLITE_TEXT,
                      let bytes = sqlite3_column_text(statement, 0),
                      names.insert(String(cString: bytes)).inserted else {
                    throw ServiceError.catalogCorrupt(
                        "SQLite catalog schema v24 contains an invalid object name."
                    )
                }
            case SQLITE_DONE:
                return names
            default:
                throw currentSQLiteError(
                    database,
                    context: "read exact catalog schema inventory",
                    operation: .read
                )
            }
        }
    }

    private func catalogPersistedSchemaManifest(
        in database: OpaquePointer
    ) throws -> Data {
        var records: [Data] = []
        do {
            var schemaStatement: OpaquePointer?
            guard sqlite3_prepare_v2(
                database,
                "SELECT type, name, tbl_name, sql FROM sqlite_schema WHERE tbl_name NOT IN ('library_source_reconciler', 'library_source_scan_generation', 'library_source_scan_item', 'local_recipe_trust_state', 'local_recipe_trust_approval') ORDER BY type, name, tbl_name",
                -1,
                &schemaStatement,
                nil
            ) == SQLITE_OK,
            let schemaStatement else {
                throw currentSQLiteError(
                    database,
                    context: "prepare persisted catalog schema objects",
                    operation: .read
                )
            }
            defer { sqlite3_finalize(schemaStatement) }
            try readRows(from: schemaStatement, database: database, context: "read persisted catalog schema objects") {
                guard sqlite3_column_type(schemaStatement, 0) == SQLITE_TEXT,
                      sqlite3_column_type(schemaStatement, 1) == SQLITE_TEXT,
                      sqlite3_column_type(schemaStatement, 2) == SQLITE_TEXT,
                      let typeBytes = sqlite3_column_text(schemaStatement, 0),
                      let nameBytes = sqlite3_column_text(schemaStatement, 1),
                      let tableBytes = sqlite3_column_text(schemaStatement, 2) else {
                    throw ServiceError.catalogCorrupt(
                        "SQLite catalog schema v24 contains an unnamed persisted object."
                    )
                }
                let sqlTokens: CatalogSchemaManifestField?
                if sqlite3_column_type(schemaStatement, 3) == SQLITE_NULL {
                    sqlTokens = nil
                } else {
                    guard sqlite3_column_type(schemaStatement, 3) == SQLITE_TEXT,
                          let sqlBytes = sqlite3_column_text(schemaStatement, 3) else {
                        throw ServiceError.catalogCorrupt(
                            "SQLite catalog schema v24 contains invalid persisted SQL."
                        )
                    }
                    sqlTokens = .tokens(try canonicalCatalogSchemaTokens(
                        String(cString: sqlBytes)
                    ))
                }
                records.append(catalogSchemaManifestRecord(kind: "schema", fields: [
                    .text(String(cString: typeBytes)),
                    .text(String(cString: nameBytes)),
                    .text(String(cString: tableBytes)),
                    sqlTokens,
                ]))
            }
        }

        records.append(contentsOf: try catalogSchemaQueryRecords(
            kind: "table-list",
            sql: """
                SELECT name, type, ncol, wr, strict
                FROM pragma_table_list
                WHERE schema = 'main' AND name NOT IN ('library_source_reconciler', 'library_source_scan_generation', 'library_source_scan_item', 'local_recipe_trust_state', 'local_recipe_trust_approval')
                ORDER BY name
                """,
            binding: nil,
            in: database
        ))
        let tableRows = try catalogSchemaQueryRecords(
            kind: "table-name",
            sql: """
                SELECT name
                FROM pragma_table_list
                WHERE schema = 'main' AND type = 'table' AND name <> 'sqlite_schema'
                  AND name NOT IN ('library_source_reconciler', 'library_source_scan_generation', 'library_source_scan_item', 'local_recipe_trust_state', 'local_recipe_trust_approval')
                ORDER BY name
                """,
            binding: nil,
            in: database
        )
        let tableNames = try catalogSchemaTableNames(in: database).subtracting(Self.folderGenerationTables.union(Self.localRecipeTrustTables))
        records.append(contentsOf: tableRows)
        for table in tableNames.sorted() {
            records.append(contentsOf: try catalogSchemaQueryRecords(
                kind: "table-xinfo:\(table)",
                sql: """
                    SELECT cid, name, type, \"notnull\", dflt_value, pk, hidden
                    FROM pragma_table_xinfo(?)
                    ORDER BY cid
                    """,
                binding: table,
                in: database
            ))
            records.append(contentsOf: try catalogSchemaQueryRecords(
                kind: "foreign-key:\(table)",
                sql: """
                    SELECT id, seq, \"table\", \"from\", \"to\", on_update, on_delete, match
                    FROM pragma_foreign_key_list(?)
                    ORDER BY id, seq
                    """,
                binding: table,
                in: database
            ))
            let indexes = try catalogSchemaIndexNames(for: table, in: database)
            records.append(contentsOf: try catalogSchemaQueryRecords(
                kind: "index-list:\(table)",
                sql: """
                    SELECT name, \"unique\", origin, partial
                    FROM pragma_index_list(?)
                    ORDER BY name
                    """,
                binding: table,
                in: database
            ))
            for index in indexes.sorted() {
                records.append(contentsOf: try catalogSchemaQueryRecords(
                    kind: "index-xinfo:\(table):\(index)",
                    sql: """
                        SELECT seqno, cid, name, \"desc\", coll, key
                        FROM pragma_index_xinfo(?)
                        ORDER BY seqno
                        """,
                    binding: index,
                    in: database
                ))
            }
        }
        return catalogSchemaManifest(records: records)
    }

    private func catalogSchemaTableNames(
        in database: OpaquePointer
    ) throws -> Set<String> {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "SELECT name FROM pragma_table_list WHERE schema = 'main' AND type = 'table' AND name <> 'sqlite_schema'",
            -1,
            &statement,
            nil
        ) == SQLITE_OK,
        let statement else {
            throw currentSQLiteError(database, context: "prepare catalog table inventory", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        var names: Set<String> = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                guard sqlite3_column_type(statement, 0) == SQLITE_TEXT,
                      let bytes = sqlite3_column_text(statement, 0),
                      names.insert(String(cString: bytes)).inserted else {
                    throw ServiceError.catalogCorrupt(
                        "SQLite catalog schema v24 contains an invalid table-list name."
                    )
                }
            case SQLITE_DONE:
                return names
            default:
                throw currentSQLiteError(database, context: "read catalog table inventory", operation: .read)
            }
        }
    }

    private func catalogSchemaIndexNames(
        for table: String,
        in database: OpaquePointer
    ) throws -> Set<String> {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "SELECT name FROM pragma_index_list(?)",
            -1,
            &statement,
            nil
        ) == SQLITE_OK,
        let statement,
        sqlite3_bind_text(statement, 1, table, -1, sqliteTransient) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "prepare catalog index inventory", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        var names: Set<String> = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                guard sqlite3_column_type(statement, 0) == SQLITE_TEXT,
                      let bytes = sqlite3_column_text(statement, 0),
                      names.insert(String(cString: bytes)).inserted else {
                    throw ServiceError.catalogCorrupt(
                        "SQLite catalog schema v24 contains an invalid index name."
                    )
                }
            case SQLITE_DONE:
                return names
            default:
                throw currentSQLiteError(database, context: "read catalog index inventory", operation: .read)
            }
        }
    }

    private func catalogSchemaQueryRecords(
        kind: String,
        sql: String,
        binding: String?,
        in database: OpaquePointer
    ) throws -> [Data] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(database, context: "prepare catalog schema detail", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        if let binding {
            guard sqlite3_bind_text(statement, 1, binding, -1, sqliteTransient) == SQLITE_OK else {
                throw currentSQLiteError(database, context: "bind catalog schema detail", operation: .read)
            }
        }
        var result: [Data] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                var fields: [CatalogSchemaManifestField?] = []
                for column in 0..<sqlite3_column_count(statement) {
                    switch sqlite3_column_type(statement, column) {
                    case SQLITE_NULL:
                        fields.append(nil)
                    case SQLITE_INTEGER:
                        fields.append(.integer(sqlite3_column_int64(statement, column)))
                    case SQLITE_FLOAT:
                        fields.append(.floatingPointBits(
                            sqlite3_column_double(statement, column).bitPattern
                        ))
                    case SQLITE_TEXT:
                        guard let bytes = sqlite3_column_text(statement, column) else {
                            throw ServiceError.catalogCorrupt(
                                "SQLite catalog schema v24 contains invalid text metadata."
                            )
                        }
                        fields.append(.text(String(cString: bytes)))
                    default:
                        throw ServiceError.catalogCorrupt(
                            "SQLite catalog schema v24 contains unsupported metadata."
                        )
                    }
                }
                result.append(catalogSchemaManifestRecord(
                    kind: kind,
                    fields: fields
                ))
            case SQLITE_DONE:
                return result
            default:
                throw currentSQLiteError(database, context: "read catalog schema detail", operation: .read)
            }
        }
    }

    private func canonicalCatalogSchemaTokens(_ sql: String) throws -> [CatalogSchemaToken] {
        let bytes = Array(sql.utf8)
        var index = 0
        var tokens: [CatalogSchemaToken] = []
        func isIdentifierStart(_ byte: UInt8) -> Bool {
            byte == 95 || byte == 36
                || (byte >= 65 && byte <= 90)
                || (byte >= 97 && byte <= 122)
        }
        func isIdentifierContinuation(_ byte: UInt8) -> Bool {
            isIdentifierStart(byte) || (byte >= 48 && byte <= 57)
        }
        while index < bytes.count {
            let byte = bytes[index]
            if byte == 32 || byte == 9 || byte == 10 || byte == 13 {
                index += 1
                continue
            }
            if byte == 45, index + 1 < bytes.count, bytes[index + 1] == 45 {
                index += 2
                while index < bytes.count, bytes[index] != 10 { index += 1 }
                continue
            }
            if byte == 47, index + 1 < bytes.count, bytes[index + 1] == 42 {
                index += 2
                var terminated = false
                while index + 1 < bytes.count {
                    if bytes[index] == 42, bytes[index + 1] == 47 {
                        index += 2
                        terminated = true
                        break
                    }
                    index += 1
                }
                guard terminated else {
                    throw ServiceError.catalogCorrupt(
                        "SQLite catalog schema v24 contains an unterminated comment."
                    )
                }
                continue
            }
            if byte == 39 {
                index += 1
                var value: [UInt8] = []
                var terminated = false
                while index < bytes.count {
                    if bytes[index] == 39 {
                        if index + 1 < bytes.count, bytes[index + 1] == 39 {
                            value.append(39)
                            index += 2
                            continue
                        }
                        index += 1
                        terminated = true
                        break
                    }
                    value.append(bytes[index])
                    index += 1
                }
                guard terminated else {
                    throw ServiceError.catalogCorrupt(
                        "SQLite catalog schema v24 contains an unterminated string."
                    )
                }
                tokens.append(.init(
                    tag: .stringLiteral,
                    value: String(decoding: value, as: UTF8.self)
                ))
                continue
            }
            if byte == 34 || byte == 96 || byte == 91 {
                let terminator: UInt8 = byte == 91 ? 93 : byte
                index += 1
                var value: [UInt8] = []
                var terminated = false
                while index < bytes.count {
                    if bytes[index] == terminator {
                        if terminator != 93,
                           index + 1 < bytes.count,
                           bytes[index + 1] == terminator {
                            value.append(terminator)
                            index += 2
                            continue
                        }
                        index += 1
                        terminated = true
                        break
                    }
                    value.append(bytes[index])
                    index += 1
                }
                guard terminated else {
                    throw ServiceError.catalogCorrupt(
                        "SQLite catalog schema v24 contains an unterminated identifier."
                    )
                }
                tokens.append(.init(
                    tag: .quotedIdentifier,
                    value: String(decoding: value, as: UTF8.self).lowercased()
                ))
                continue
            }
            if isIdentifierStart(byte) {
                let start = index
                index += 1
                while index < bytes.count, isIdentifierContinuation(bytes[index]) {
                    index += 1
                }
                tokens.append(.init(
                    tag: .word,
                    value: String(decoding: bytes[start..<index], as: UTF8.self).lowercased()
                ))
                continue
            }
            if byte >= 48, byte <= 57 {
                let start = index
                index += 1
                while index < bytes.count,
                      (bytes[index] >= 48 && bytes[index] <= 57)
                        || bytes[index] == 46 {
                    index += 1
                }
                tokens.append(.init(
                    tag: .number,
                    value: String(decoding: bytes[start..<index], as: UTF8.self)
                ))
                continue
            }
            if index + 1 < bytes.count {
                let pair = String(decoding: bytes[index...index + 1], as: UTF8.self)
                if ["<=", ">=", "!=", "<>", "==", "||", "<<", ">>"].contains(pair) {
                    tokens.append(.init(tag: .symbol, value: pair))
                    index += 2
                    continue
                }
            }
            tokens.append(.init(
                tag: .symbol,
                value: String(decoding: [byte], as: UTF8.self)
            ))
            index += 1
        }
        return tokens
    }

    private func tableExists(_ name: String, in database: OpaquePointer) throws -> Bool {
        var statement: OpaquePointer?
        let sql = "SELECT 1 FROM sqlite_schema WHERE type = 'table' AND name = ?"
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "verify a catalog table", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, name, -1, sqliteTransient) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind a catalog table name", operation: .read)
        }
        switch sqlite3_step(statement) {
        case SQLITE_ROW:
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "verify a catalog table", operation: .read)
            }
            return true
        case SQLITE_DONE: return false
        default: throw currentSQLiteError(database, context: "verify a catalog table", operation: .read)
        }
    }

    private func indexExists(_ name: String, in database: OpaquePointer) throws -> Bool {
        var statement: OpaquePointer?
        let sql = "SELECT 1 FROM sqlite_schema WHERE type = 'index' AND name = ?"
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "verify a catalog index", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, name, -1, sqliteTransient) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind a catalog index name", operation: .read)
        }
        switch sqlite3_step(statement) {
        case SQLITE_ROW:
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "verify a catalog index", operation: .read)
            }
            return true
        case SQLITE_DONE: return false
        default: throw currentSQLiteError(database, context: "verify a catalog index", operation: .read)
        }
    }

    private func triggerExists(_ name: String, in database: OpaquePointer) throws -> Bool {
        var statement: OpaquePointer?
        let sql = "SELECT 1 FROM sqlite_schema WHERE type = 'trigger' AND name = ?"
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw currentSQLiteError(database, context: "verify a catalog trigger", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, name, -1, sqliteTransient) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind a catalog trigger name", operation: .read)
        }
        switch sqlite3_step(statement) {
        case SQLITE_ROW:
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "verify a catalog trigger", operation: .read)
            }
            return true
        case SQLITE_DONE:
            return false
        default:
            throw currentSQLiteError(database, context: "verify a catalog trigger", operation: .read)
        }
    }

    private func columnNames(_ table: String, in database: OpaquePointer) throws -> Set<String> {
        var statement: OpaquePointer?
        let sql = "SELECT name FROM pragma_table_info(?)"
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "inspect catalog columns", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_text(statement, 1, table, -1, sqliteTransient) == SQLITE_OK else {
            throw currentSQLiteError(database, context: "bind a catalog column lookup", operation: .read)
        }
        var result: Set<String> = []
        try readRows(from: statement, database: database, context: "inspect catalog columns") {
            guard let bytes = sqlite3_column_text(statement, 0) else {
                throw ServiceError.catalogCorrupt("A catalog column has no name.")
            }
            result.insert(String(cString: bytes))
        }
        return result
    }

    private func userTableCount(in database: OpaquePointer) throws -> Int {
        let sql = "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name NOT LIKE 'sqlite_%'"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "inspect the catalog schema", operation: .read)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else {
            throw currentSQLiteError(database, context: "inspect the catalog schema", operation: .read)
        }
        let count = Int(sqlite3_column_int(statement, 0))
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "inspect the catalog schema", operation: .read)
        }
        return count
    }

    private func scalarInt32(
        _ sql: String,
        on database: OpaquePointer,
        operation: DatabaseOperation
    ) throws -> Int32 {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "read catalog metadata", operation: operation)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else {
            throw currentSQLiteError(database, context: "read catalog metadata", operation: operation)
        }
        let value = sqlite3_column_int(statement, 0)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "read catalog metadata", operation: operation)
        }
        return value
    }

    func scalarInt64(
        _ sql: String,
        on database: OpaquePointer,
        operation: DatabaseOperation
    ) throws -> Int64 {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "read catalog metadata", operation: operation)
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else {
            throw currentSQLiteError(database, context: "read catalog metadata", operation: operation)
        }
        let value = sqlite3_column_int64(statement, 0)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw currentSQLiteError(database, context: "read catalog metadata", operation: operation)
        }
        return value
    }

    func readRows(
        from statement: OpaquePointer,
        database: OpaquePointer,
        context: String,
        failAfterRows: Int? = nil,
        _ body: () throws -> Void
    ) throws {
        var rowsRead = 0
        while true {
            if let failAfterRows, rowsRead >= failAfterRows {
                throw ServiceError.catalogCorrupt("Injected normalized catalog read failure.")
            }
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                try body()
                rowsRead += 1
            case SQLITE_DONE:
                return
            default:
                throw currentSQLiteError(database, context: context, operation: .read)
            }
        }
    }

    func execute(
        _ sql: String,
        on database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        let status = sqlite3_exec(database, sql, nil, nil, nil)
        guard status == SQLITE_OK else {
            throw currentSQLiteError(database, context: "execute catalog database operation", operation: operation)
        }
    }

    private func rejectSymbolicLinkIfPresent(at url: URL) throws {
        var info = stat()
        if lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFLNK {
            throw ServiceError.catalogCorrupt("The catalog database path is a symbolic link.")
        }
    }

    func currentSQLiteError(
        _ database: OpaquePointer,
        context: String,
        operation: DatabaseOperation
    ) -> ServiceError {
        sqliteError(
            code: sqlite3_extended_errcode(database),
            message: String(cString: sqlite3_errmsg(database)),
            context: context,
            operation: operation
        )
    }

    private func sqliteError(
        code: Int32,
        message: String,
        context: String,
        operation: DatabaseOperation
    ) -> ServiceError {
        let primaryCode = code & 0xFF
        if operation == .read || primaryCode == SQLITE_CORRUPT || primaryCode == SQLITE_NOTADB || primaryCode == SQLITE_SCHEMA {
            return .catalogCorrupt("Could not \(context): \(message) (SQLite \(code)).")
        }
        return .importFailed("Could not \(context): \(message) (SQLite \(code)).")
    }
}

let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
