import CoreFoundation
import Foundation
import PXECore
import SQLite3
import Testing
@testable import PXEServiceKit

/// Schema 26 changes reader capability only. Fixtures retain the real schema
/// 25 DDL, populated through operator APIs, and compare every persisted cell.
@Suite("Managed Windows reinspection catalog reader migration", .timeLimit(.minutes(1)))
struct ManagedWindowsCatalogMigrationTests {
    @Test("schema 25 preserves all operator rows, DDL, bookmarks and source media")
    func preservesPredecessor() async throws {
        let fixture = try await ManagedWindowsMigrationFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let before = try ManagedWindowsMigrationSQL.snapshot(fixture.url)
        try #require(before.version == 25)
        for table in ["canonical_image", "image_location", "boot_profile", "catalog_operation",
                      "client_session", "client_session_event", "library_source",
                      "discovered_library_image", "source_observation_identity",
                      "source_observation_reconciliation_receipt", "windows_driver_source",
                      "library_source_reconciler", "library_source_scan_generation", "library_source_scan_item"] {
            try #require(before.tables[table]?.isEmpty == false, "The fixture must exercise \(table).")
        }
        let store = CatalogStore(catalogURL: fixture.url)
        let catalog = try await store.load()
        let metadata = try await store.catalogMetadataSnapshot()
        let after = try ManagedWindowsMigrationSQL.snapshot(fixture.url)

        #expect(after.version == CatalogStore.databaseSchemaVersion)
        #expect(after.preTrustSchema == before.schema)
        #expect(after.preTrustTables == before.tables)
        #expect(catalog == fixture.catalog)
        #expect(metadata == fixture.metadata)
        #expect(try await store.listLibrarySources() == fixture.sources)
        #expect(try await store.listImageLocations(for: fixture.imageID) == fixture.locations)
        #expect(try await store.listDiscoveredLibraryImages(sourceID: fixture.sourceID) == fixture.observations)
        #expect(try await store.sourceReconciliationCheckpoint(sourceID: fixture.sourceID) == fixture.checkpoint)
        #expect(try ManagedWindowsMigrationSQL.snapshot(fixture.backupURL) == before)
        #expect(try Data(contentsOf: fixture.userMedia) == fixture.userMediaBytes)
        #expect(try ManagedWindowsMigrationSQL.scalar(fixture.url, "SELECT count(*) FROM pragma_foreign_key_check") == 0)
    }

    @Test("reopening is idempotent and new durable operation writes survive reopening")
    func idempotenceAndNewOperationRoundTrip() async throws {
        let fixture = try await ManagedWindowsMigrationFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let store = CatalogStore(catalogURL: fixture.url)
        _ = try await store.load()
        let migrated = try ManagedWindowsMigrationSQL.snapshot(fixture.url)
        let backupBytes = try Data(contentsOf: fixture.backupURL)
        for _ in 0..<3 {
            _ = try await CatalogStore(catalogURL: fixture.url).load()
        }
        #expect(try ManagedWindowsMigrationSQL.snapshot(fixture.url) == migrated)
        #expect(try Data(contentsOf: fixture.backupURL) == backupBytes)

        let time = managedWindowsMigrationTime.addingTimeInterval(10)
        var operation = CatalogOperation(kind: .reinspectManagedWindowsImage, imageID: fixture.imageID,
            requestedAt: time, updatedAt: time, message: "Read-only Windows metadata inspection")
        _ = try await store.applyCatalogMetadataMutation(.upsertOperation(operation))
        #expect(try await CatalogStore(catalogURL: fixture.url).catalogOperation(id: operation.id) == operation)
        operation.phase = .complete
        operation.updatedAt = time.addingTimeInterval(1)
        operation.completedAt = operation.updatedAt
        operation.progressCompleted = 1
        operation.progressTotal = 1
        _ = try await store.applyCatalogMetadataMutation(.upsertOperation(operation))
        let reopened = CatalogStore(catalogURL: fixture.url)
        let metadata = try await reopened.catalogMetadataSnapshot()
        #expect(metadata.operations.contains(operation))
        #expect(Set(metadata.operations.map(\.id)).isSuperset(of: Set(fixture.metadata.operations.map(\.id))))
        #expect(metadata.profiles == fixture.metadata.profiles)
        #expect(try await reopened.listLibrarySources() == fixture.sources)
        #expect(try Data(contentsOf: fixture.backupURL) == backupBytes)
        #expect(try ManagedWindowsMigrationSQL.scalar(fixture.url,
            "SELECT count(*) FROM catalog_operation WHERE kind = 'reinspectManagedWindowsImage'") == 1)
    }

    @Test("an interrupted reader migration retains schema 25 and its original backup")
    func failureIsAtomicAndRecoverable() async throws {
        let fixture = try await ManagedWindowsMigrationFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let before = try ManagedWindowsMigrationSQL.snapshot(fixture.url)
        let failing = CatalogStore(catalogURL: fixture.url, failMigrationToVersion: 26)
        let error = await #expect(throws: ServiceError.self) { _ = try await failing.load() }
        #expect(error == .importFailed("Injected catalog migration failure."))
        #expect(try ManagedWindowsMigrationSQL.snapshot(fixture.url) == before)
        #expect(try ManagedWindowsMigrationSQL.snapshot(fixture.backupURL) == before)
        let backupBytes = try Data(contentsOf: fixture.backupURL)
        let recovered = CatalogStore(catalogURL: fixture.url)
        #expect(try await recovered.load() == fixture.catalog)
        let after = try ManagedWindowsMigrationSQL.snapshot(fixture.url)
        #expect(after.version == CatalogStore.databaseSchemaVersion)
        #expect(after.preTrustSchema == before.schema)
        #expect(after.preTrustTables == before.tables)
        #expect(try Data(contentsOf: fixture.backupURL) == backupBytes)
    }

    @Test("an unsupported schema 25 layout is refused before backup or migration", arguments: [
        "CREATE TABLE unreviewed_operator_data(value BLOB); INSERT INTO unreviewed_operator_data VALUES(X'00ff');",
        "CREATE INDEX unreviewed_operation_index ON catalog_operation(kind);",
        "CREATE TRIGGER unreviewed_operation_trigger AFTER INSERT ON catalog_operation BEGIN SELECT 1; END;",
        "ALTER TABLE catalog_operation ADD COLUMN unreviewed_authority BLOB;",
    ])
    func rejectsChangedPredecessor(_ mutation: String) async throws {
        let fixture = try await ManagedWindowsMigrationFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        try ManagedWindowsMigrationSQL.execute(fixture.url, mutation)
        let before = try ManagedWindowsMigrationSQL.snapshot(fixture.url)
        let error = await #expect(throws: ServiceError.self) {
            _ = try await CatalogStore(catalogURL: fixture.url).load()
        }
        guard let error, case .catalogCorrupt = error else {
            Issue.record("Changed schema 25 must fail as catalog corruption.")
            return
        }
        #expect(try ManagedWindowsMigrationSQL.snapshot(fixture.url) == before)
        #expect(!FileManager.default.fileExists(atPath: fixture.backupURL.path))
    }

    @Test("the incoming app declares its current integer reader independently of the catalog document schema")
    func incomingReaderDeclarationMatchesMigration() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/App/Info.plist"))
        let decoded = try PropertyListSerialization.propertyList(from: data, format: nil)
        let plist = try #require(decoded as? [String: Any])
        let reader = try #require(plist["IPXeaseCatalogSchemaVersion"] as? NSNumber)
        #expect(CFGetTypeID(reader) != CFBooleanGetTypeID())
        #expect(reader.int32Value == CatalogStore.databaseSchemaVersion)
        #expect(reader.int32Value >= 26)
        #expect(ImageCatalog.currentSchemaVersion != reader.intValue)
        // The actual native old-reader rejection and unchanged-byte witness
        // remain in test-product-migration-native.py's reader-25/version-26 row.
    }
}

private let managedWindowsMigrationTime = Date(timeIntervalSince1970: 1_800_000_000)

private struct ManagedWindowsMigrationFixture {
    let root: URL
    let url: URL
    let imageID: UUID
    let sourceID: UUID
    let catalog: ImageCatalog
    let metadata: CatalogMetadataSnapshot
    let sources: [LibrarySource]
    let locations: ImageLocationListing
    let observations: [DiscoveredLibraryImage]
    let checkpoint: FolderReconciliationCheckpoint?
    let userMedia: URL
    let userMediaBytes: Data

    var backupURL: URL {
        root.appendingPathComponent("catalog.sqlite3.pre-migration-v25-to-v\(CatalogStore.databaseSchemaVersion)")
    }

    static func make() async throws -> Self {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ManagedWindowsCatalogMigration-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        do {
            let url = root.appendingPathComponent("catalog.sqlite3")
            let time = managedWindowsMigrationTime
            let imageID = UUID()
            let image = ManagedBootImage(id: imageID, originalFilename: "retained.iso",
                storedFilename: "\(imageID.uuidString).iso", byteCount: 1_024, sha256: String(repeating: "a", count: 64),
                importedAt: time,
                classification: .init(family: .ubuntu, displayName: "Retained image", version: "24.04.2",
                    architecture: .x86_64, supportedFirmware: [.bios, .uefiX64],
                    observedFirmware: [.bios, .uefiX64], requiredRelativePaths: ["casper/vmlinuz", "casper/initrd"],
                    recipeID: "org.pxestudio.ubuntu.lts", kernelArguments: ["ip=dhcp", "boot=casper"], detectedBaseFamily: .ubuntu),
                state: .ready, sourceIntegrityState: .verified,
                sourceIntegrity: .init(byteCount: 1_024, sha256: String(repeating: "a", count: 64), verifiedAt: time),
                extractedAssetIntegrityState: .verified,
                extractedAssetIntegrity: [.init(relativePath: "casper/initrd", byteCount: 12, sha256: String(repeating: "b", count: 64))])
            let store = CatalogStore(catalogURL: url)
            try await store.save(ImageCatalog(revision: 41, images: [image]))
            let source = LibrarySource(name: "Retained original source", bookmarkData: Data([0x00, 0xff, 0x10, 0x80]),
                folderDisplayHint: "Selected original folder", createdAt: time, updatedAt: time, accessPolicy: .persistedBookmark)
            try await store.upsertLibrarySource(source)
            let observation = DiscoveredLibraryImage(id: UUID(), sourceID: source.id, relativePath: "Original.iso",
                filename: "Original.iso", byteCount: image.byteCount, modificationDate: time,
                fileResourceIdentifier: Data([0xff, 0x00]), volumeIdentifier: Data([0x80, 0x01]), discoveredAt: time)
            try await store.commitLibrarySourceScan(.init(sourceID: source.id, startedAt: time,
                completedAt: time, outcome: .completed, availability: .available, images: [observation]))
            _ = try await store.commitLibrarySourceObservationReconciliation(.init(sourceID: source.id,
                observationID: observation.id, expectedSourceRevision: 2, bookmarkData: Data([0x00, 0x01, 0xff])),
                commandID: UUID(), observationFingerprintSHA256: observation.observationFingerprintSHA256,
                contentSHA256: image.sha256, verifiedByteCount: image.byteCount, verifiedAt: time)
            let provider = CatalogProvider(id: "org.pxestudio.migration26.provider", name: "Retained provider", kind: .downloadCatalog,
                manifestURL: URL(string: "https://example.invalid/catalog.json")!, manifestSHA256: String(repeating: "b", count: 64),
                trustState: .verified, createdAt: time, updatedAt: time)
            let recipe = CatalogRecipe(id: "org.pxestudio.migration26.recipe", version: "1.0.0", displayName: "Retained recipe",
                providerID: provider.id, family: .ubuntu, releaseConstraint: "24.04.x", architecture: .x86_64,
                strategy: .linuxKernel, secureBootPolicy: .supported, provenanceURL: URL(string: "https://example.invalid/recipe.json")!,
                manifestSHA256: String(repeating: "c", count: 64), trustState: .verified, installedAt: time, updatedAt: time)
            let profile = BootProfile(name: "Retained disabled draft", imageID: image.id, isEnabled: false,
                allowedFirmware: [.legacyBIOS, .uefiX64], kernelArguments: ["ip=dhcp", "quiet"],
                customScript: "echo retained reviewed draft", createdAt: time, updatedAt: time)
            let session = ClientSession(client: .init(macAddress: try MACAddress("02:00:00:00:00:26")),
                startedAt: time, stage: .discovered, imageID: image.id, profileID: profile.id,
                events: [.init(sequence: 1, timestamp: time, stage: .discovered, message: "Retained event")])
            let evidence = CompatibilityEvidence(imageID: image.id, recipeID: recipe.id, providerID: provider.id,
                kind: .manualReview, state: .passed, capturedAt: time, notes: "Retained fixture evidence")
            let category = ImageCategory(name: "Retained category", createdAt: time, updatedAt: time)
            let tag = ImageTag(name: "Retained tag", createdAt: time, updatedAt: time)
            let driver = WindowsDriverSourceRecord(sourceKind: .extractedDirectory, sourceName: "Retained VMD source",
                displayHint: "Selected driver directory", sourceSHA256: String(repeating: "d", count: 64),
                sourceByteCount: 128, disposition: .inventoryReady, infRecordCount: 1,
                architectureCount: 1, hardwareIDCount: 1, inspectedAt: time, createdAt: time, updatedAt: time)
            let mutations: [CatalogMetadataMutation] = [.upsertProvider(provider), .upsertRecipe(recipe), .upsertProfile(profile),
                .upsertSession(session), .upsertEvidence(evidence), .upsertCategory(category), .upsertTag(tag),
                .setImageCategories(imageID: image.id, categoryIDs: [category.id]),
                .setImageTags(imageID: image.id, tagIDs: [tag.id]), .upsertWindowsDriverSource(driver)]
            for mutation in mutations { _ = try await store.applyCatalogMetadataMutation(mutation) }
            let oldKinds: [CatalogOperationKind] = [.importImage, .prepareReferencedImage, .removeImage,
                .scanSource, .downloadMedia, .verifyCompatibility, .publishCatalog]
            for kind in oldKinds {
                let operation = CatalogOperation(kind: kind, phase: .complete, imageID: image.id,
                    requestedAt: time, updatedAt: time, completedAt: time,
                    progressCompleted: 1, progressTotal: 1, message: "Retained \(kind.rawValue)")
                _ = try await store.applyCatalogMetadataMutation(.upsertOperation(operation))
            }
            let currentSources = try await store.listLibrarySources()
            let currentSource = try #require(currentSources.first { $0.id == source.id })
            let authority = try FolderSourceAuthority(source: currentSource, volumeIdentifier: nil, rootDevice: 7, rootFileID: 26)
            let generation = FolderScanGeneration(authority: authority,
                processedThrough: .init(volumeHistoryID: UUID(), eventID: 26), startedAt: time)
            _ = try await store.beginSourceGeneration(generation)
            _ = try await store.appendSourcePage(.init(generationID: generation.id, sequence: 0, images: [observation],
                progress: .init(visitedEntries: 1, discoveredImages: 1), isLast: true))
            _ = try await store.finishSourceGeneration(generation.id, currentAuthority: authority, completedAt: time)
            // Retain both the committed listing and an independent in-flight
            // staging row. A reader-capability migration must preserve both.
            let completedSources = try await store.listLibrarySources()
            let completedSource = try #require(completedSources.first { $0.id == source.id })
            let pendingAuthority = try FolderSourceAuthority(source: completedSource,
                volumeIdentifier: nil, rootDevice: 7, rootFileID: 26)
            let pendingGeneration = FolderScanGeneration(authority: pendingAuthority,
                processedThrough: .init(volumeHistoryID: UUID(), eventID: 27), startedAt: time)
            _ = try await store.beginSourceGeneration(pendingGeneration)
            _ = try await store.appendSourcePage(.init(generationID: pendingGeneration.id, sequence: 0,
                images: [observation], progress: .init(visitedEntries: 1, discoveredImages: 1), isLast: false))
            let catalog = try await store.load()
            let metadata = try await store.catalogMetadataSnapshot()
            let sources = try await store.listLibrarySources()
            let locations = try await store.listImageLocations(for: image.id)
            let observations = try await store.listDiscoveredLibraryImages(sourceID: source.id)
            let checkpoint = try await store.sourceReconciliationCheckpoint(sourceID: source.id)
            // The schema 26 DDL is byte-identical to 25. Retain all objects and
            // rows, and mark this predecessor before exercising its migration.
            try ManagedWindowsMigrationSQL.execute(url, "DROP TABLE local_recipe_trust_approval; DROP TABLE local_recipe_trust_state; PRAGMA user_version = 25; PRAGMA wal_checkpoint(TRUNCATE);")
            let userMedia = root.appendingPathComponent("user-owned-original.iso")
            let userMediaBytes = Data([0xff, 0x00, 0x31, 0x7e])
            try userMediaBytes.write(to: userMedia)
            return Self(root: root, url: url, imageID: image.id, sourceID: source.id, catalog: catalog,
                metadata: metadata, sources: sources, locations: locations, observations: observations,
                checkpoint: checkpoint, userMedia: userMedia, userMediaBytes: userMediaBytes)
        } catch {
            try? FileManager.default.removeItem(at: root)
            throw error
        }
    }
}

private struct ManagedWindowsMigrationSnapshot: Equatable {
    let version: Int64
    let schema: [[ManagedWindowsMigrationCell]]
    let tables: [String: [Data]]

    // Reader 28 adds only reviewed exact-archive trust objects. All prior
    // DDL and cell bytes remain compared without a normalized model round trip.
    var preTrustSchema: [[ManagedWindowsMigrationCell]] {
        schema.filter { row in
            guard row.count > 2, case .textBytes(let table) = row[2] else { return true }
            return table != Data("local_recipe_trust_state".utf8)
                && table != Data("local_recipe_trust_approval".utf8)
        }
    }
    var preTrustTables: [String: [Data]] {
        tables.filter { $0.key != "local_recipe_trust_state" && $0.key != "local_recipe_trust_approval" }
    }
}

private enum ManagedWindowsMigrationCell: Codable, Equatable {
    case null
    case integer(Int64)
    case realBits(UInt64)
    case textBytes(Data)
    case blob(Data)
}

private enum ManagedWindowsMigrationSQL {
    static func execute(_ url: URL, _ sql: String) throws {
        try withDatabase(url, flags: SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX) { database in
            guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else { throw error(database) }
        }
    }

    static func scalar(_ url: URL, _ sql: String) throws -> Int64 {
        try withDatabase(url, flags: SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX) { database in
            guard case .integer(let value)? = try rows(sql, database: database).first?.first else { throw ProbeError.missingValue }
            return value
        }
    }

    static func snapshot(_ url: URL) throws -> ManagedWindowsMigrationSnapshot {
        try withDatabase(url, flags: SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX) { database in
            guard sqlite3_exec(database, "BEGIN", nil, nil, nil) == SQLITE_OK else { throw error(database) }
            defer { _ = sqlite3_exec(database, "ROLLBACK", nil, nil, nil) }
            guard case .integer(let version)? = try rows("PRAGMA user_version", database: database).first?.first else {
                throw ProbeError.missingValue
            }
            let schema = try rows("SELECT type, name, tbl_name, sql FROM sqlite_schema ORDER BY type, name", database: database)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            var tables: [String: [Data]] = [:]
            for row in schema {
                guard case .textBytes(let kind) = row[0], kind == Data("table".utf8),
                      case .textBytes(let nameBytes) = row[1], let name = String(data: nameBytes, encoding: .utf8) else { continue }
                let escaped = name.replacingOccurrences(of: "\"", with: "\"\"")
                tables[name] = try rows("SELECT * FROM \"\(escaped)\"", database: database)
                    .map { try encoder.encode($0) }.sorted { $0.lexicographicallyPrecedes($1) }
            }
            return ManagedWindowsMigrationSnapshot(version: version, schema: schema, tables: tables)
        }
    }

    private static func withDatabase<T>(_ url: URL, flags: Int32, body: (OpaquePointer) throws -> T) throws -> T {
        var database: OpaquePointer?
        let status = sqlite3_open_v2(url.path, &database, flags, nil)
        guard status == SQLITE_OK, let database else {
            if let database { sqlite3_close_v2(database) }
            throw ProbeError.sqlite("Open failed (\(status))")
        }
        defer { sqlite3_close_v2(database) }
        sqlite3_busy_timeout(database, 1_000)
        return try body(database)
    }

    private static func rows(_ sql: String, database: OpaquePointer) throws -> [[ManagedWindowsMigrationCell]] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw error(database) }
        defer { sqlite3_finalize(statement) }
        var result: [[ManagedWindowsMigrationCell]] = []
        var status = sqlite3_step(statement)
        while status == SQLITE_ROW {
            var row: [ManagedWindowsMigrationCell] = []
            for column in 0..<sqlite3_column_count(statement) {
                switch sqlite3_column_type(statement, column) {
                case SQLITE_NULL: row.append(.null)
                case SQLITE_INTEGER: row.append(.integer(sqlite3_column_int64(statement, column)))
                case SQLITE_FLOAT: row.append(.realBits(sqlite3_column_double(statement, column).bitPattern))
                case SQLITE_TEXT: row.append(.textBytes(bytes(statement, column)))
                case SQLITE_BLOB: row.append(.blob(bytes(statement, column)))
                default: throw ProbeError.missingValue
                }
            }
            result.append(row)
            guard result.count <= 250_000 else { throw ProbeError.sqlite("Fixture row bound exceeded") }
            status = sqlite3_step(statement)
        }
        guard status == SQLITE_DONE else { throw error(database) }
        return result
    }

    private static func bytes(_ statement: OpaquePointer, _ column: Int32) -> Data {
        let size = Int(sqlite3_column_bytes(statement, column))
        guard size > 0, let pointer = sqlite3_column_blob(statement, column) else { return Data() }
        return Data(bytes: pointer, count: size)
    }

    private static func error(_ database: OpaquePointer) -> ProbeError { .sqlite(String(cString: sqlite3_errmsg(database))) }
    private enum ProbeError: Error { case sqlite(String), missingValue }
}
