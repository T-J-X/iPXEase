import CryptoKit
import Foundation
import PXECore
import SQLite3
import Testing
@testable import PXEServiceKit

/// These fixtures use the real migration chain and operator mutation APIs.
/// Later additive objects are removed to capture an exact v24 input;
/// the separate frozen old-reader probe qualifies that input with real v24 code.
@Suite("Source-watch catalog migration", .timeLimit(.minutes(1)))
struct SourceWatchCatalogMigrationTests {
    @Test("both supported v24 lineages preserve every original table and typed row", arguments: SourceWatchCatalogLineage.allCases)
    func allOriginalDataSurvivesUpgrade(_ lineage: SourceWatchCatalogLineage) async throws {
        let fixture = try await SourceWatchMigrationFixture.make(lineage: lineage)
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let before = try SourceWatchMigrationSQL.snapshot(at: fixture.url)
        try #require(before.version == 24)
        try #require(before.tables.count == 34)
        for table in ["canonical_image", "image_location", "boot_profile", "catalog_operation",
                      "library_source", "discovered_library_image", "source_observation_identity",
                      "source_observation_reconciliation_receipt"] {
            try #require(before.tables[table]?.isEmpty == false, "The preservation fixture must exercise \(table).")
        }
        let store = CatalogStore(catalogURL: fixture.url)

        let catalog = try await store.load()
        let metadata = try await store.catalogMetadataSnapshot()
        let sources = try await store.listLibrarySources()
        let locations = try await store.listImageLocations(for: fixture.image.id)
        let observations = try await store.listDiscoveredLibraryImages(sourceID: fixture.sourceID)
        let after = try SourceWatchMigrationSQL.snapshot(at: fixture.url, excludingTables: sourceWatchAddedTables)

        #expect(after.version == Int64(CatalogStore.databaseSchemaVersion))
        #expect(after.schema == before.schema)
        #expect(after.tables == before.tables)
        #expect(catalog == fixture.catalog)
        #expect(metadata == fixture.metadata)
        #expect(sources == fixture.sources)
        #expect(locations == fixture.locations)
        #expect(observations == fixture.observations)
        #expect(sources.first { $0.id == fixture.sourceID }?.bookmarkData == fixture.sourceBookmark)
        #expect(locations.locations.first { $0.ownership == .referenced }?.bookmarkData == fixture.fileBookmark)
        #expect(try Data(contentsOf: fixture.userMedia) == fixture.userMediaBytes)
        #expect(try SourceWatchMigrationSQL.scalar(at: fixture.url, sql: "SELECT count(*) FROM pragma_foreign_key_check") == 0)
        #expect(try SourceWatchMigrationSQL.scalar(at: fixture.url, sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name IN ('library_source_reconciler', 'library_source_scan_generation', 'library_source_scan_item')") == 3)
        let backup = try SourceWatchMigrationSQL.snapshot(at: fixture.backupURL)
        #expect(backup == before)
    }

    @Test("schema25 reopening is idempotent and retains the immutable preupgrade backup", arguments: SourceWatchCatalogLineage.allCases)
    func repeatedOpenDoesNotMigrateOrRewriteData(_ lineage: SourceWatchCatalogLineage) async throws {
        let fixture = try await SourceWatchMigrationFixture.make(lineage: lineage)
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        _ = try await CatalogStore(catalogURL: fixture.url).load()
        let afterFirstOpen = try SourceWatchMigrationSQL.snapshot(at: fixture.url)
        let backupBytes = try Data(contentsOf: fixture.backupURL)

        for _ in 0..<3 {
            let reopened = CatalogStore(catalogURL: fixture.url)
            #expect(try await reopened.load() == fixture.catalog)
            #expect(try await reopened.catalogMetadataSnapshot() == fixture.metadata)
            #expect(try await reopened.listLibrarySources() == fixture.sources)
        }

        #expect(try SourceWatchMigrationSQL.snapshot(at: fixture.url) == afterFirstOpen)
        #expect(try Data(contentsOf: fixture.backupURL) == backupBytes)
    }

    @Test("unsupported v24 projections are refused before catalog mutation", arguments: SourceWatchCatalogLineage.allCases, SourceWatchMalformedProjection.allCases)
    func unknownProjectionCannotBePromotedToTwentyFive(
        _ lineage: SourceWatchCatalogLineage,
        _ mutation: SourceWatchMalformedProjection
    ) async throws {
        let fixture = try await SourceWatchMigrationFixture.make(lineage: lineage)
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        try SourceWatchMigrationSQL.execute(at: fixture.url, sql: mutation.sql)
        let before = try SourceWatchMigrationSQL.snapshot(at: fixture.url)
        let priorGenerationObjectCount = try SourceWatchMigrationSQL.scalar(
            at: fixture.url,
            sql: "SELECT count(*) FROM sqlite_schema WHERE name LIKE 'library_source_scan_%' OR name = 'library_source_reconciler'"
        )

        let error = await #expect(throws: ServiceError.self) {
            _ = try await CatalogStore(catalogURL: fixture.url).load()
        }

        guard let error, case .catalogCorrupt = error else {
            Issue.record("Unsupported v24 projection must fail as catalog corruption.")
            return
        }
        #expect(try SourceWatchMigrationSQL.snapshot(at: fixture.url) == before)
        #expect(try SourceWatchMigrationSQL.scalar(at: fixture.url, sql: "PRAGMA user_version") == 24)
        #expect(try SourceWatchMigrationSQL.scalar(at: fixture.url, sql: "SELECT count(*) FROM sqlite_schema WHERE name LIKE 'library_source_scan_%' OR name = 'library_source_reconciler'") == priorGenerationObjectCount)
    }

    @Test("failed24-to25 migration rolls all new objects back while preserving all old data", arguments: SourceWatchCatalogLineage.allCases)
    func migrationFailureIsAtomicAndRecoverable(_ lineage: SourceWatchCatalogLineage) async throws {
        let fixture = try await SourceWatchMigrationFixture.make(lineage: lineage)
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let before = try SourceWatchMigrationSQL.snapshot(at: fixture.url)
        let failing = CatalogStore(catalogURL: fixture.url, failMigrationToVersion: 25)

        let error = await #expect(throws: ServiceError.self) { _ = try await failing.load() }

        #expect(error == .importFailed("Injected catalog migration failure."))
        #expect(try SourceWatchMigrationSQL.snapshot(at: fixture.url) == before)
        #expect(try SourceWatchMigrationSQL.snapshot(at: fixture.backupURL) == before)
        #expect(try SourceWatchMigrationSQL.scalar(at: fixture.url, sql: "SELECT count(*) FROM sqlite_schema WHERE name IN ('library_source_reconciler', 'library_source_scan_generation', 'library_source_scan_item', 'library_source_one_running_generation', 'library_source_generation_history', 'library_source_scan_item_identity', 'library_source_scan_item_filesystem')") == 0)

        let recovered = CatalogStore(catalogURL: fixture.url)
        #expect(try await recovered.load() == fixture.catalog)
        #expect(try await recovered.catalogMetadataSnapshot() == fixture.metadata)
        let after = try SourceWatchMigrationSQL.snapshot(at: fixture.url, excludingTables: sourceWatchAddedTables)
        #expect(after.schema == before.schema)
        #expect(after.tables == before.tables)
        #expect(after.version == Int64(CatalogStore.databaseSchemaVersion))
    }

    @Test("normal operator and watch writes work after migration and survive reopening", arguments: SourceWatchCatalogLineage.allCases)
    func newWritesRemainUsable(_ lineage: SourceWatchCatalogLineage) async throws {
        let fixture = try await SourceWatchMigrationFixture.make(lineage: lineage)
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let store = CatalogStore(catalogURL: fixture.url)
        _ = try await store.load()
        let profile = sourceWatchNewProfile(imageID: fixture.image.id)
        let operation = sourceWatchNewOperation(imageID: fixture.image.id)
        let source = sourceWatchNewSource()
        _ = try await store.applyCatalogMetadataMutation(.upsertProfile(profile))
        _ = try await store.applyCatalogMetadataMutation(.upsertOperation(operation))
        try await store.upsertLibrarySource(source)
        let authority = try FolderSourceAuthority(source: source, volumeIdentifier: nil, rootDevice: 7, rootFileID: 42)
        let cursor = FolderEventCursor(volumeHistoryID: UUID(), eventID: 42)
        let generation = FolderScanGeneration(authority: authority, processedThrough: cursor, startedAt: sourceWatchMigrationTime)
        _ = try await store.beginSourceGeneration(generation)
        let observed = DiscoveredLibraryImage(id: UUID(), sourceID: source.id, relativePath: "After upgrade.iso",
            filename: "After upgrade.iso", byteCount: 1, modificationDate: sourceWatchMigrationTime,
            discoveredAt: sourceWatchMigrationTime)
        _ = try await store.appendSourcePage(.init(generationID: generation.id, sequence: 0,
            images: [observed], progress: .init(visitedEntries: 1, discoveredImages: 1), isLast: true))
        let receipt = try await store.finishSourceGeneration(generation.id, currentAuthority: authority, completedAt: sourceWatchMigrationTime)

        let reopened = CatalogStore(catalogURL: fixture.url)
        let metadata = try await reopened.catalogMetadataSnapshot()
        #expect(metadata.profiles.contains { $0.id == profile.id && $0.name == profile.name })
        #expect(metadata.operations.contains(operation))
        #expect(Set(metadata.profiles.map(\.id)).isSuperset(of: Set(fixture.metadata.profiles.map(\.id))))
        #expect(try await reopened.listLibrarySources().contains { $0.id == source.id && $0.bookmarkData == source.bookmarkData })
        #expect(try await reopened.sourceReconciliationCheckpoint(sourceID: source.id)?.receipt == receipt)
        #expect(try await reopened.listDiscoveredLibraryImages(sourceID: source.id).map(\.id) == [observed.id])
        #expect(try SourceWatchMigrationSQL.scalar(at: fixture.url, sql: "PRAGMA user_version") == Int64(CatalogStore.databaseSchemaVersion))
        #expect(try SourceWatchMigrationSQL.scalar(at: fixture.url, sql: "SELECT count(*) FROM pragma_foreign_key_check") == 0)
    }

    @Test("a preupgrade backup omits later writes and is never silently restored", arguments: SourceWatchCatalogLineage.allCases)
    func backupIsAnExplicitLossyRecoveryBoundary(_ lineage: SourceWatchCatalogLineage) async throws {
        let fixture = try await SourceWatchMigrationFixture.make(lineage: lineage)
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let store = CatalogStore(catalogURL: fixture.url)
        _ = try await store.load()
        let backupBeforeWrites = try SourceWatchMigrationSQL.snapshot(at: fixture.backupURL)
        let backupBytes = try Data(contentsOf: fixture.backupURL)
        let profile = sourceWatchNewProfile(imageID: fixture.image.id)
        let operation = sourceWatchNewOperation(imageID: fixture.image.id)
        let source = sourceWatchNewSource()
        _ = try await store.applyCatalogMetadataMutation(.upsertProfile(profile))
        _ = try await store.applyCatalogMetadataMutation(.upsertOperation(operation))
        try await store.upsertLibrarySource(source)
        let retainedTwentyFive = try SourceWatchMigrationSQL.snapshot(at: fixture.url)

        #expect(try SourceWatchMigrationSQL.snapshot(at: fixture.backupURL) == backupBeforeWrites)
        #expect(try Data(contentsOf: fixture.backupURL) == backupBytes)
        #expect(try SourceWatchMigrationSQL.scalar(at: fixture.backupURL, sql: "PRAGMA user_version") == 24)
        #expect(try SourceWatchMigrationSQL.scalar(at: fixture.backupURL, sql: "SELECT count(*) FROM boot_profile WHERE id = '\(profile.id.uuidString)'") == 0)
        #expect(try SourceWatchMigrationSQL.scalar(at: fixture.backupURL, sql: "SELECT count(*) FROM library_source WHERE id = '\(source.id.uuidString)'") == 0)
        #expect(try SourceWatchMigrationSQL.scalar(at: fixture.backupURL, sql: "SELECT count(*) FROM catalog_operation WHERE id = '\(operation.id.uuidString)'") == 0)
        let reopened = CatalogStore(catalogURL: fixture.url)
        let metadata = try await reopened.catalogMetadataSnapshot()
        #expect(metadata.profiles.contains { $0.id == profile.id })
        #expect(metadata.operations.contains(operation))
        #expect(try await reopened.listLibrarySources().contains { $0.id == source.id })
        #expect(try SourceWatchMigrationSQL.snapshot(at: fixture.url) == retainedTwentyFive)
        // No file copy or implicit downgrade is performed. The separate real
        // v24-reader probe must refuse this retained v25 fixture.
    }
}

enum SourceWatchCatalogLineage: String, CaseIterable, Sendable {
    case fresh
    case historicalSchemaTwo
}

enum SourceWatchMalformedProjection: String, CaseIterable, Sendable {
    case unknownTable
    case unknownIndex
    case unknownTrigger
    case unknownColumn
    case reservedGenerationTable

    var sql: String {
        switch self {
        case .unknownTable: "CREATE TABLE unreviewed_operator_data (value BLOB NOT NULL); INSERT INTO unreviewed_operator_data VALUES(X'00ff');"
        case .unknownIndex: "CREATE INDEX unreviewed_source_index ON library_source(name);"
        case .unknownTrigger: "CREATE TRIGGER unreviewed_source_trigger AFTER INSERT ON library_source BEGIN SELECT 1; END;"
        case .unknownColumn: "ALTER TABLE library_source ADD COLUMN unreviewed_authority BLOB;"
        case .reservedGenerationTable: "CREATE TABLE library_source_reconciler (source_id TEXT PRIMARY KEY, authority_json BLOB, receipt_json BLOB);"
        }
    }
}

private let sourceWatchAddedTables: Set<String> = ["library_source_reconciler", "library_source_scan_generation", "library_source_scan_item", "local_recipe_trust_state", "local_recipe_trust_approval"]
private let sourceWatchMigrationTime = Date(timeIntervalSince1970: 1_800_000_000)

private func sourceWatchNewProfile(imageID: UUID) -> BootProfile {
    BootProfile(name: "After upgrade disabled draft", imageID: imageID, isEnabled: false,
        allowedFirmware: [.uefiX64], kernelArguments: ["quiet"], customScript: "echo reviewed draft",
        createdAt: sourceWatchMigrationTime, updatedAt: sourceWatchMigrationTime)
}

private func sourceWatchNewOperation(imageID: UUID) -> CatalogOperation {
    CatalogOperation(kind: .scanSource, phase: .complete, imageID: imageID,
        requestedAt: sourceWatchMigrationTime, updatedAt: sourceWatchMigrationTime,
        completedAt: sourceWatchMigrationTime, progressCompleted: 1, progressTotal: 1,
        message: "Post-upgrade operator action")
}

private func sourceWatchNewSource() -> LibrarySource {
    LibrarySource(name: "After upgrade source", bookmarkData: Data([0x01, 0xff, 0x00, 0x7e]),
        folderDisplayHint: "Reviewed source", createdAt: sourceWatchMigrationTime, updatedAt: sourceWatchMigrationTime)
}

private struct SourceWatchMigrationFixture {
    let root: URL
    let url: URL
    let catalog: ImageCatalog
    let metadata: CatalogMetadataSnapshot
    let sources: [LibrarySource]
    let locations: ImageLocationListing
    let observations: [DiscoveredLibraryImage]
    let image: ManagedBootImage
    let sourceID: UUID
    let sourceBookmark: Data
    let fileBookmark: Data
    let userMedia: URL
    let userMediaBytes: Data

    var backupURL: URL { url.deletingLastPathComponent().appendingPathComponent("catalog.sqlite3.pre-migration-v24-to-v\(CatalogStore.databaseSchemaVersion)") }

    static func make(lineage: SourceWatchCatalogLineage) async throws -> Self {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("SourceWatchMigration-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        do {
            let url = root.appendingPathComponent("catalog.sqlite3")
            let imageID = UUID()
            let image = ManagedBootImage(id: imageID, originalFilename: "ubuntu-original.iso",
                storedFilename: "\(imageID.uuidString).iso", byteCount: 1_024, sha256: String(repeating: "a", count: 64),
                importedAt: sourceWatchMigrationTime,
                classification: .init(family: .ubuntu, displayName: "Retained Ubuntu", version: "24.04.2",
                    architecture: .x86_64, supportedFirmware: [.bios, .uefiX64],
                    observedFirmware: [.bios, .uefiX64], requiredRelativePaths: ["casper/vmlinuz", "casper/initrd"],
                    recipeID: "org.pxestudio.ubuntu.lts", kernelArguments: ["ip=dhcp", "boot=casper"], detectedBaseFamily: .ubuntu),
                state: .ready,
                sourceIntegrityState: .verified,
                sourceIntegrity: .init(byteCount: 1_024, sha256: String(repeating: "a", count: 64), verifiedAt: sourceWatchMigrationTime),
                extractedAssetIntegrityState: .verified,
                extractedAssetIntegrity: [.init(relativePath: "casper/initrd", byteCount: 12, sha256: String(repeating: "b", count: 64))])
            let expected = ImageCatalog(revision: 41, images: [image])
            if lineage == .historicalSchemaTwo { try sourceWatchCreateHistoricalSchemaTwo(at: url, catalog: expected) }
            let store = CatalogStore(catalogURL: url)
            if lineage == .fresh { try await store.save(expected) } else { _ = try await store.load() }
            let sourceBookmark = Data([0x00, 0x10, 0xff, 0x7f, 0x80])
            let fileBookmark = Data([0xff, 0x00, 0x10, 0x01, 0x80])
            let source = LibrarySource(name: "Original persisted source", bookmarkData: sourceBookmark,
                folderDisplayHint: "Selected original folder", createdAt: sourceWatchMigrationTime,
                updatedAt: sourceWatchMigrationTime, accessPolicy: .persistedBookmark)
            try await store.upsertLibrarySource(source)
            let observation = DiscoveredLibraryImage(id: UUID(), sourceID: source.id, relativePath: "Original.iso", filename: "Original.iso",
                byteCount: image.byteCount, modificationDate: sourceWatchMigrationTime, fileResourceIdentifier: Data([0x10, 0xff]),
                volumeIdentifier: Data([0x20, 0x00]), discoveredAt: sourceWatchMigrationTime)
            try await store.commitLibrarySourceScan(.init(sourceID: source.id, startedAt: sourceWatchMigrationTime,
                completedAt: sourceWatchMigrationTime, outcome: .completed, availability: .available, images: [observation]))
            _ = try await store.commitLibrarySourceObservationReconciliation(.init(sourceID: source.id,
                observationID: observation.id, expectedSourceRevision: 2, bookmarkData: fileBookmark), commandID: UUID(),
                observationFingerprintSHA256: observation.observationFingerprintSHA256,
                contentSHA256: image.sha256, verifiedByteCount: image.byteCount, verifiedAt: sourceWatchMigrationTime)
            let released = LibrarySource(name: "Original explicit access policy", isEnabled: false,
                bookmarkData: Data([0x31, 0x00, 0xff]), folderDisplayHint: "Second original folder",
                createdAt: sourceWatchMigrationTime, updatedAt: sourceWatchMigrationTime, accessPolicy: .askEveryTime)
            try await store.upsertLibrarySource(released)
            let provider = CatalogProvider(id: "org.pxestudio.migration.provider", name: "Retained provider", kind: .downloadCatalog,
                manifestURL: URL(string: "https://example.invalid/catalog.json")!, manifestSHA256: String(repeating: "b", count: 64),
                trustState: .verified, createdAt: sourceWatchMigrationTime, updatedAt: sourceWatchMigrationTime)
            let recipe = CatalogRecipe(id: "org.pxestudio.migration.recipe", version: "1.0.0", displayName: "Retained recipe",
                providerID: provider.id, family: .ubuntu, releaseConstraint: "24.04.x", architecture: .x86_64,
                strategy: .linuxKernel, secureBootPolicy: .supported, provenanceURL: URL(string: "https://example.invalid/recipe.json")!,
                manifestSHA256: String(repeating: "c", count: 64), trustState: .verified,
                installedAt: sourceWatchMigrationTime, updatedAt: sourceWatchMigrationTime)
            let profile = BootProfile(name: "Original disabled reviewed draft", imageID: image.id, isEnabled: false,
                allowedFirmware: [.legacyBIOS, .uefiX64], kernelArguments: ["ip=dhcp", "quiet"],
                customScript: "echo original reviewed draft", createdAt: sourceWatchMigrationTime, updatedAt: sourceWatchMigrationTime)
            let session = ClientSession(client: .init(macAddress: try MACAddress("02:00:00:00:00:24")),
                startedAt: sourceWatchMigrationTime, stage: .discovered, imageID: image.id, profileID: profile.id,
                events: [.init(sequence: 1, timestamp: sourceWatchMigrationTime, stage: .discovered, message: "Retained event")])
            let operation = CatalogOperation(kind: .verifyCompatibility, phase: .complete, imageID: image.id,
                requestedAt: sourceWatchMigrationTime, updatedAt: sourceWatchMigrationTime,
                completedAt: sourceWatchMigrationTime, progressCompleted: 1, progressTotal: 1, message: "Retained operation")
            let evidence = CompatibilityEvidence(imageID: image.id, recipeID: recipe.id, providerID: provider.id,
                kind: .manualReview, state: .passed, capturedAt: sourceWatchMigrationTime, notes: "Retained fixture evidence")
            let category = ImageCategory(name: "Retained category", createdAt: sourceWatchMigrationTime, updatedAt: sourceWatchMigrationTime)
            let tag = ImageTag(name: "Retained tag", createdAt: sourceWatchMigrationTime, updatedAt: sourceWatchMigrationTime)
            for mutation in [CatalogMetadataMutation.upsertProvider(provider), .upsertRecipe(recipe), .upsertProfile(profile),
                .upsertSession(session), .upsertOperation(operation), .upsertEvidence(evidence), .upsertCategory(category),
                .upsertTag(tag), .setImageCategories(imageID: image.id, categoryIDs: [category.id]),
                .setImageTags(imageID: image.id, tagIDs: [tag.id])] {
                _ = try await store.applyCatalogMetadataMutation(mutation)
            }
            let catalog = try await store.load()
            let metadata = try await store.catalogMetadataSnapshot()
            let sources = try await store.listLibrarySources()
            let locations = try await store.listImageLocations(for: image.id)
            let observations = try await store.listDiscoveredLibraryImages(sourceID: source.id)
            // Exactly the existing FolderScanGenerationTests fixture route:
            // retain real normalized v24 DDL, remove only the additive v25 set.
            try SourceWatchMigrationSQL.execute(at: url, sql: "DROP TABLE local_recipe_trust_approval; DROP TABLE local_recipe_trust_state; DROP TABLE library_source_scan_item; DROP TABLE library_source_scan_generation; DROP TABLE library_source_reconciler; PRAGMA user_version = 24; PRAGMA wal_checkpoint(TRUNCATE);")
            let userMedia = root.appendingPathComponent("user-owned-original.iso")
            let userMediaBytes = Data([0xff, 0x00, 0x31, 0x7e])
            try userMediaBytes.write(to: userMedia)
            return Self(root: root, url: url, catalog: catalog, metadata: metadata, sources: sources, locations: locations,
                observations: observations, image: image, sourceID: source.id, sourceBookmark: sourceBookmark,
                fileBookmark: fileBookmark, userMedia: userMedia, userMediaBytes: userMediaBytes)
        } catch {
            try? FileManager.default.removeItem(at: root)
            throw error
        }
    }
}

private struct SourceWatchCatalogSQLSnapshot: Equatable, Sendable {
    let version: Int64
    let schema: [[SourceWatchSQLCell]]
    let tables: [String: [Data]]
}

private enum SourceWatchSQLCell: Codable, Equatable, Sendable {
    case null
    case integer(Int64)
    case realBits(UInt64)
    case textBytes(Data)
    case blob(Data)
}

private enum SourceWatchMigrationSQL {
    static func execute(at url: URL, sql: String) throws {
        try withDatabase(url, flags: SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX) { database in
            guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else { throw error(database) }
        }
    }

    static func scalar(at url: URL, sql: String) throws -> Int64 {
        try withDatabase(url, flags: SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX) { database in
            let rows = try readRows(sql, database: database)
            guard case .integer(let value)? = rows.first?.first else { throw SourceWatchMigrationProbeError.missingValue }
            return value
        }
    }

    static func snapshot(at url: URL, excludingTables: Set<String> = []) throws -> SourceWatchCatalogSQLSnapshot {
        try withDatabase(url, flags: SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX) { database in
            guard sqlite3_exec(database, "BEGIN", nil, nil, nil) == SQLITE_OK else { throw error(database) }
            defer { _ = sqlite3_exec(database, "ROLLBACK", nil, nil, nil) }
            let versionRows = try readRows("PRAGMA user_version", database: database)
            guard case .integer(let version)? = versionRows.first?.first else { throw SourceWatchMigrationProbeError.missingValue }
            let allSchema = try readRows("SELECT type, name, tbl_name, sql FROM sqlite_schema ORDER BY type, name", database: database)
            let schema = allSchema.filter { row in
                guard case .textBytes(let table) = row[2], let name = String(data: table, encoding: .utf8) else { return false }
                return !excludingTables.contains(name)
            }
            var tables: [String: [Data]] = [:]
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            for row in schema {
                guard case .textBytes(let kind) = row[0], kind == Data("table".utf8),
                      case .textBytes(let nameBytes) = row[1], let table = String(data: nameBytes, encoding: .utf8) else { continue }
                let escaped = table.replacingOccurrences(of: "\"", with: "\"\"")
                let rows = try readRows("SELECT * FROM \"\(escaped)\"", database: database)
                tables[table] = try rows.map { try encoder.encode($0) }.sorted { $0.lexicographicallyPrecedes($1) }
            }
            return SourceWatchCatalogSQLSnapshot(version: version, schema: schema, tables: tables)
        }
    }

    static func insertCatalogState(at url: URL, catalog: ImageCatalog) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        let payload = try encoder.encode(catalog)
        let hex = payload.map { String(format: "%02x", $0) }.joined()
        try execute(at: url, sql: "INSERT INTO catalog_state(singleton, catalog_schema_version, revision, payload, updated_at) VALUES(1, \(catalog.schemaVersion), '\(catalog.revision)', X'\(hex)', 1800000000)")
    }

    private static func withDatabase<T>(_ url: URL, flags: Int32, body: (OpaquePointer) throws -> T) throws -> T {
        var database: OpaquePointer?
        let status = sqlite3_open_v2(url.path, &database, flags, nil)
        guard status == SQLITE_OK, let database else {
            if let database { sqlite3_close_v2(database) }
            throw SourceWatchMigrationProbeError.sqlite("open failed (\(status))")
        }
        defer { sqlite3_close_v2(database) }
        sqlite3_busy_timeout(database, 1_000)
        return try body(database)
    }

    private static func readRows(_ sql: String, database: OpaquePointer) throws -> [[SourceWatchSQLCell]] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw error(database) }
        defer { sqlite3_finalize(statement) }
        var rows: [[SourceWatchSQLCell]] = []
        var status = sqlite3_step(statement)
        while status == SQLITE_ROW {
            var row: [SourceWatchSQLCell] = []
            for column in 0..<sqlite3_column_count(statement) {
                switch sqlite3_column_type(statement, column) {
                case SQLITE_NULL: row.append(.null)
                case SQLITE_INTEGER: row.append(.integer(sqlite3_column_int64(statement, column)))
                case SQLITE_FLOAT: row.append(.realBits(sqlite3_column_double(statement, column).bitPattern))
                case SQLITE_TEXT: row.append(.textBytes(bytes(statement, column: column)))
                case SQLITE_BLOB: row.append(.blob(bytes(statement, column: column)))
                default: throw SourceWatchMigrationProbeError.missingValue
                }
            }
            rows.append(row)
            guard rows.count <= 250_000 else { throw SourceWatchMigrationProbeError.sqlite("Fixture row bound exceeded") }
            status = sqlite3_step(statement)
        }
        guard status == SQLITE_DONE else { throw error(database) }
        return rows
    }

    private static func bytes(_ statement: OpaquePointer, column: Int32) -> Data {
        let size = Int(sqlite3_column_bytes(statement, column))
        guard size > 0, let bytes = sqlite3_column_blob(statement, column) else { return Data() }
        return Data(bytes: bytes, count: size)
    }

    private static func error(_ database: OpaquePointer) -> SourceWatchMigrationProbeError {
        .sqlite(String(cString: sqlite3_errmsg(database)))
    }
}

private enum SourceWatchMigrationProbeError: Error {
    case sqlite(String)
    case missingValue
}

private func sourceWatchCreateHistoricalSchemaOne(at url: URL) throws {
    try SourceWatchMigrationSQL.execute(
        at: url,
        sql: """
            CREATE TABLE catalog_state (
                singleton INTEGER PRIMARY KEY NOT NULL CHECK (singleton = 1),
                catalog_schema_version INTEGER NOT NULL CHECK (catalog_schema_version > 0),
                revision TEXT NOT NULL CHECK (length(revision) > 0),
                payload BLOB NOT NULL,
                updated_at REAL NOT NULL
            ) WITHOUT ROWID;
            PRAGMA user_version = 1;
            """
    )
}

private func sourceWatchCreateHistoricalSchemaTwo(at url: URL, catalog: ImageCatalog) throws {
    try sourceWatchCreateHistoricalSchemaOne(at: url)
    try SourceWatchMigrationSQL.execute(
        at: url,
        sql: """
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
                availability TEXT NOT NULL,
                error_code TEXT,
                error_message TEXT,
                volume_identifier_hint TEXT,
                bookmark_is_stale INTEGER NOT NULL CHECK (bookmark_is_stale IN (0, 1))
            ) WITHOUT ROWID;
            CREATE UNIQUE INDEX library_source_bookmark_digest ON library_source(bookmark_sha256);
            CREATE TABLE discovered_library_image (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) = 36),
                source_id TEXT NOT NULL,
                relative_path TEXT NOT NULL CHECK (length(relative_path) BETWEEN 1 AND 255),
                filename TEXT NOT NULL CHECK (length(filename) BETWEEN 1 AND 255),
                byte_count INTEGER NOT NULL CHECK (byte_count > 0),
                modification_date REAL NOT NULL,
                file_resource_identifier BLOB,
                volume_identifier BLOB,
                discovered_at REAL NOT NULL,
                FOREIGN KEY(source_id) REFERENCES library_source(id) ON DELETE CASCADE
            ) WITHOUT ROWID;
            CREATE UNIQUE INDEX discovered_library_image_source_path
                ON discovered_library_image(source_id, relative_path COLLATE NOCASE);
            CREATE INDEX discovered_library_image_filename
                ON discovered_library_image(filename COLLATE NOCASE);
            PRAGMA user_version = 2;
            """
    )
    try SourceWatchMigrationSQL.insertCatalogState(at: url, catalog: catalog)
}
