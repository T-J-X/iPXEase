import CryptoKit
import Foundation
import PXECore
import SQLite3
import Testing
@testable import PXEServiceKit

@Test("SQLite catalog round-trips metadata with a durable versioned schema")
func SQLiteCatalogRoundTrip() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let store = CatalogStore(catalogURL: databaseURL)
    let expected = ImageCatalog(revision: 7, images: [catalogTestImage()])

    try await store.save(expected)
    #expect(try await store.load() == expected)

    let header = try Data(contentsOf: databaseURL).prefix(16)
    #expect(header == Data("SQLite format 3\0".utf8))
    try expectCurrentCatalogSchema(at: databaseURL)
    #expect(try SQLiteCatalogProbe.text(at: databaseURL, sql: "PRAGMA journal_mode")?.lowercased() == "wal")
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'catalog_state'"
    ) == 0)
    for table in [
        "catalog_metadata", "canonical_image", "image_location", "image_observation",
        "library_source", "catalog_operation", "boot_profile", "client_session",
        "boot_recipe", "media_provider", "compatibility_evidence", "image_category", "image_tag",
        "recipe_pack_state", "recipe_pack", "recipe_pack_asset",
        "discovered_library_image", "source_observation_identity",
        "source_observation_reconciliation_receipt", "image_observed_firmware",
        "windows_driver_source",
    ] {
        #expect(try SQLiteCatalogProbe.int(
            at: databaseURL,
            sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = '\(table)'"
        ) == 1)
    }
    let permissions = try FileManager.default.attributesOfItem(atPath: databaseURL.path)[.posixPermissions] as? NSNumber
    #expect(permissions?.intValue == 0o600)
}

@Test("observed firmware facts round-trip without becoming validated support")
func observedFirmwareRoundTrip() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    var image = catalogTestImage()
    image.state = .actionRequired
    image.classification.observedFirmware = [.bios, .uefiX64]
    image.classification.supportedFirmware = []
    let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))

    try await store.save(ImageCatalog(revision: 1, images: [image]))
    let loaded = try #require(try await store.load().images.first)
    #expect(loaded.classification.observedFirmware == [.bios, .uefiX64])
    #expect(loaded.classification.supportedFirmware.isEmpty)
}

@Test("schema 24 round-trips deterministic lineage and bounded advisory metadata independently")
func schemaTwentyFourCanonicalMetadataRoundTripAndAdvisoryFailure() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    var image = catalogTestImage()
    image.classification.detectedBaseFamily = .archLinux
    image.classification.gemmaAssessment = advisoryAssessmentFixture()
    let store = CatalogStore(catalogURL: databaseURL)
    try await store.save(ImageCatalog(revision: 1, images: [image]))

    let reopened = CatalogStore(catalogURL: databaseURL)
    let roundTripped = try #require(try await reopened.load().images.first)
    #expect(roundTripped.classification.detectedBaseFamily == .archLinux)
    #expect(roundTripped.classification.gemmaAssessment == advisoryAssessmentFixture())
    #expect(roundTripped == image)

    // A bounded but structurally invalid advisory blob is discarded without
    // changing deterministic/canonical fields or preventing catalog reload.
    try SQLiteCatalogProbe.execute(
        at: databaseURL,
        sql: "UPDATE canonical_image SET gemma_assessment_json = X'7b7d' WHERE id = '\(image.id.uuidString)'"
    )
    let afterMalformedAdvisory = try #require(
        try await CatalogStore(catalogURL: databaseURL).load().images.first
    )
    var canonicalExpected = image
    canonicalExpected.classification.gemmaAssessment = nil
    #expect(afterMalformedAdvisory == canonicalExpected)
    #expect(afterMalformedAdvisory.classification.detectedBaseFamily == .archLinux)

    // Deterministic enum corruption remains strict and cannot be converted
    // into advisory absence.
    try SQLiteCatalogProbe.execute(
        at: databaseURL,
        sql: """
            PRAGMA ignore_check_constraints = ON;
            UPDATE canonical_image SET detected_base_family = 'not-a-family'
            WHERE id = '\(image.id.uuidString)';
            PRAGMA ignore_check_constraints = OFF;
            """
    )
    await expectCatalogCorrupt {
        _ = try await CatalogStore(catalogURL: databaseURL).load()
    }
}

@Test("schema 16 driver-source migration rolls back and recovers")
func catalogSchemaSixteenDriverSourceMigrationRollbackAndRecovery() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 16, images: [catalogTestImage()])
    try createExactCatalogSchemaTwo(at: databaseURL, catalog: expected)

    let failing = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 16)
    await #expect(throws: ServiceError.self) { _ = try await failing.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 15)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'windows_driver_source'"
    ) == 0)

    let recovered = CatalogStore(catalogURL: databaseURL)
    #expect(try await recovered.load() == expected)
    try expectCurrentCatalogSchema(at: databaseURL)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'windows_driver_source'"
    ) == 1)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'index' AND name = 'windows_driver_source_updated'"
    ) == 1)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('library_source') WHERE name = 'access_policy'"
    ) == 1)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('library_source') WHERE name = 'access_released'"
    ) == 1)
    #expect(try SQLiteCatalogProbe.text(
        at: databaseURL,
        sql: "SELECT dflt_value FROM pragma_table_info('library_source') WHERE name = 'access_policy'"
    ) == "'persistedBookmark'")
    #expect(try SQLiteCatalogProbe.text(
        at: databaseURL,
        sql: "SELECT dflt_value FROM pragma_table_info('library_source') WHERE name = 'access_released'"
    ) == "0")
}

@Test("schema 15 observed firmware migration rolls back and recovers")
func catalogSchemaFifteenObservedFirmwareMigrationRollbackAndRecovery() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 15, images: [catalogTestImage()])
    try createExactCatalogSchemaTwo(at: databaseURL, catalog: expected)

    let failing = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 15)
    await #expect(throws: ServiceError.self) { _ = try await failing.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 14)

    let recovered = CatalogStore(catalogURL: databaseURL)
    #expect(try await recovered.load() == expected)
    try expectCurrentCatalogSchema(at: databaseURL)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'image_observed_firmware'"
    ) == 1)
}

@Test("catalog schema 1 migrates through schema 13 with a retained pre-migration backup")
func catalogSchemaOneMigratesToThirteen() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    try createExactCatalogSchemaOne(at: databaseURL)

    let store = CatalogStore(catalogURL: databaseURL)
    #expect(try await store.listLibrarySources().isEmpty)
    try expectCurrentCatalogSchema(at: databaseURL)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'catalog_state'"
    ) == 0)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'library_source'"
    ) == 1)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'index' AND name = 'discovered_library_image_source_path'"
    ) == 1)
    let backupURL = preMigrationBackupURL(for: databaseURL, fromVersion: 1)
    #expect(FileManager.default.fileExists(atPath: backupURL.path))
    #expect(try SQLiteCatalogProbe.int(at: backupURL, sql: "PRAGMA user_version") == 1)
    let backupPermissions = try FileManager.default.attributesOfItem(atPath: backupURL.path)[.posixPermissions] as? NSNumber
    #expect(backupPermissions?.intValue == 0o600)
}

@Test("a failed schema 2 migration rolls back its tables and version")
func catalogSchemaTwoMigrationRollback() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    try createExactCatalogSchemaOne(at: databaseURL)

    let failingStore = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 2)
    await #expect(throws: ServiceError.self) { _ = try await failingStore.listLibrarySources() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 1)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'library_source'"
    ) == 0)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'discovered_library_image'"
    ) == 0)

    let recoveryStore = CatalogStore(catalogURL: databaseURL)
    #expect(try await recoveryStore.listLibrarySources().isEmpty)
    try expectCurrentCatalogSchema(at: databaseURL)
}

@Test("catalog schema 2 upgrades byte-preserving metadata into schema 13 normalized rows")
func catalogSchemaTwoMigratesToThirteen() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 29, images: [catalogTestImage()])
    try createExactCatalogSchemaTwo(at: databaseURL, catalog: expected)
    let originalPayload = try SQLiteCatalogProbe.data(
        at: databaseURL,
        sql: "SELECT payload FROM catalog_state WHERE singleton = 1"
    )

    let store = CatalogStore(catalogURL: databaseURL)
    #expect(try await store.load() == expected)
    try expectCurrentCatalogSchema(at: databaseURL)
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "SELECT count(*) FROM canonical_image") == 1)
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "SELECT count(*) FROM image_observation") == 1)

    let backupURL = preMigrationBackupURL(for: databaseURL, fromVersion: 2)
    #expect(FileManager.default.fileExists(atPath: backupURL.path))
    #expect(try SQLiteCatalogProbe.int(at: backupURL, sql: "PRAGMA user_version") == 2)
    #expect(try SQLiteCatalogProbe.data(
        at: backupURL,
        sql: "SELECT payload FROM catalog_state WHERE singleton = 1"
    ) == originalPayload)
}

@Test("a failed schema 3 migration rolls back every normalized table and keeps its backup")
func catalogSchemaThreeMigrationRollback() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 3, images: [catalogTestImage()])
    try createExactCatalogSchemaTwo(at: databaseURL, catalog: expected)

    let failingStore = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 3)
    await #expect(throws: ServiceError.self) { _ = try await failingStore.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 2)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'catalog_state'"
    ) == 1)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'canonical_image'"
    ) == 0)
    #expect(FileManager.default.fileExists(atPath: preMigrationBackupURL(for: databaseURL, fromVersion: 2).path))

    let recoveredStore = CatalogStore(catalogURL: databaseURL)
    #expect(try await recoveredStore.load() == expected)
    try expectCurrentCatalogSchema(at: databaseURL)
}

@Test("a failed schema 4 migration preserves schema 3 and recovery keeps profile policy")
func catalogSchemaFourMigrationRollbackAndRecovery() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 4, images: [catalogTestImage()])
    try createExactCatalogSchemaTwo(at: databaseURL, catalog: expected)

    let failingStore = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 4)
    await #expect(throws: ServiceError.self) { _ = try await failingStore.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 3)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('boot_profile') WHERE name = 'sort_order'"
    ) == 0)

    let recovered = CatalogStore(catalogURL: databaseURL)
    #expect(try await recovered.load() == expected)
    try expectCurrentCatalogSchema(at: databaseURL)
    #expect(FileManager.default.fileExists(
        atPath: preMigrationBackupURL(for: databaseURL, fromVersion: 3).path
    ))
    let profiles = try await recovered.catalogMetadataSnapshot().profiles
    let profile = try #require(profiles.first)
    #expect(profile.sortOrder == 0)
    #expect(profile.timeoutSeconds == 8)
    #expect(profile.revision == 1)
}

@Test("a failed schema 5 migration preserves schema 4 and recovery adds source reconciliation state")
func catalogSchemaFiveMigrationRollbackAndRecovery() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 5, images: [catalogTestImage()])
    try createExactCatalogSchemaTwo(at: databaseURL, catalog: expected)

    let failingStore = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 5)
    await #expect(throws: ServiceError.self) { _ = try await failingStore.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 4)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('library_source') WHERE name = 'revision'"
    ) == 0)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('discovered_library_image') WHERE name = 'availability'"
    ) == 0)

    let recovered = CatalogStore(catalogURL: databaseURL)
    #expect(try await recovered.load() == expected)
    try expectCurrentCatalogSchema(at: databaseURL)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('library_source') WHERE name = 'revision'"
    ) == 1)
    #expect(FileManager.default.fileExists(
        atPath: preMigrationBackupURL(for: databaseURL, fromVersion: 4).path
    ))
}

@Test("a failed schema 6 migration preserves schema 5 and recovery adds recipe-pack lifecycle state")
func catalogSchemaSixMigrationRollbackAndRecovery() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 6, images: [catalogTestImage()])
    try createExactCatalogSchemaTwo(at: databaseURL, catalog: expected)

    let failingStore = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 6)
    await #expect(throws: ServiceError.self) { _ = try await failingStore.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 5)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'recipe_pack'"
    ) == 0)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'recipe_pack_state'"
    ) == 0)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('canonical_image') WHERE name = 'recipe_pack_id'"
    ) == 1)

    let recovered = CatalogStore(catalogURL: databaseURL)
    #expect(try await recovered.load() == expected)
    try expectCurrentCatalogSchema(at: databaseURL)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM recipe_pack_state WHERE singleton = 1 AND revision = '0'"
    ) == 1)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'recipe_pack_asset'"
    ) == 1)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('canonical_image') WHERE name LIKE 'recipe_pack_%'"
    ) == 3)
    #expect(FileManager.default.fileExists(
        atPath: preMigrationBackupURL(for: databaseURL, fromVersion: 5).path
    ))
}

@Test("a failed schema 7 migration preserves schema 6 and recovery adds durable download state")
func catalogSchemaSevenMigrationRollbackAndRecovery() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 7, images: [catalogTestImage()])
    try createExactCatalogSchemaTwo(at: databaseURL, catalog: expected)

    let schemaSixStore = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 7)
    await #expect(throws: ServiceError.self) { _ = try await schemaSixStore.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 6)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'download_provider'"
    ) == 0)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'download_job'"
    ) == 0)

    let recovered = CatalogStore(catalogURL: databaseURL)
    #expect(try await recovered.load() == expected)
    try expectCurrentCatalogSchema(at: databaseURL)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM download_state WHERE singleton = 1 AND revision = '0'"
    ) == 1)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name = 'download_job_event'"
    ) == 1)
    #expect(FileManager.default.fileExists(
        atPath: preMigrationBackupURL(for: databaseURL, fromVersion: 6).path
    ))
}

@Test("a failed schema 8 migration preserves schema 7 and recovery commits Windows metadata storage")
func catalogSchemaEightMigrationRollbackAndRecovery() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 8, images: [catalogTestImage()])
    try createExactCatalogSchemaTwo(at: databaseURL, catalog: expected)

    let schemaSevenStore = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 8)
    await #expect(throws: ServiceError.self) { _ = try await schemaSevenStore.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 7)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('canonical_image') WHERE name = 'windows_media_json'"
    ) == 1)

    let recovered = CatalogStore(catalogURL: databaseURL)
    #expect(try await recovered.load() == expected)
    try expectCurrentCatalogSchema(at: databaseURL)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('canonical_image') WHERE name = 'windows_media_json'"
    ) == 1)
    #expect(FileManager.default.fileExists(
        atPath: preMigrationBackupURL(for: databaseURL, fromVersion: 7).path
    ))
}

@Test("a failed schema 9 migration preserves schema 8 and recovery defaults profiles to manual")
func catalogSchemaNineMigrationRollbackAndRecovery() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 9, images: [catalogTestImage()])
    try createExactCatalogSchemaTwo(at: databaseURL, catalog: expected)

    let schemaEightStore = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 9)
    await #expect(throws: ServiceError.self) { _ = try await schemaEightStore.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 8)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('boot_profile') WHERE name = 'install_mode'"
    ) == 0)

    let recovered = CatalogStore(catalogURL: databaseURL)
    #expect(try await recovered.load() == expected)
    try expectCurrentCatalogSchema(at: databaseURL)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('boot_profile') WHERE name = 'install_mode'"
    ) == 1)
    let profile = try #require((try await recovered.catalogMetadataSnapshot()).profiles.first)
    #expect(profile.installMode == .manual)
    #expect(profile.automatedInstall == nil)
    #expect(FileManager.default.fileExists(
        atPath: preMigrationBackupURL(for: databaseURL, fromVersion: 8).path
    ))
}

@Test("schema 10 converts legacy local trust without breaking linked download history")
func catalogSchemaTenMigrationPreservesLocalTrustAndJobs() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 10, images: [catalogTestImage()])
    try createExactCatalogSchemaTwo(at: databaseURL, catalog: expected)

    // Stop the normal migration chain at the exact historical schema so the
    // fixture exercises the persisted v9 trust envelope rather than a mock.
    let schemaNineBuilder = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 10)
    await #expect(throws: ServiceError.self) { _ = try await schemaNineBuilder.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 9)

    let sourceID = UUID(uuidString: "71000000-0000-0000-0000-000000000001")!
    let request = UserTrustedDownloadSourceInstallRequest(
        sourceID: sourceID,
        displayName: "Legacy local source",
        sourceURL: URL(string: "https://downloads.example/legacy.iso")!,
        provenanceURL: URL(string: "https://downloads.example/releases/legacy")!,
        exactByteCount: 4_096,
        sha256: String(repeating: "a", count: 64),
        allowedRedirectHosts: ["downloads.example"],
        architecture: .x86_64,
        family: .custom,
        trustedAt: Date(timeIntervalSince1970: 1_800_000_000),
        confirmsLocalUserTrust: true,
        expectedRevision: 0
    )
    let provider = try request.verifiedProvider()
    let artifact = try #require(provider.manifest.artifacts.first)
    let manifestHex = provider.canonicalManifest.map { String(format: "%02x", $0) }.joined()
    let jobID = UUID(uuidString: "71000000-0000-0000-0000-000000000002")!
    try SQLiteCatalogProbe.execute(
        at: databaseURL,
        sql: """
            PRAGMA foreign_keys = ON;
            INSERT INTO download_provider(
                provider_id, version, manifest_sha256, publisher, provenance,
                trust_tier, signature_algorithm, key_id, lifecycle_state,
                manifest_json, artifact_count, installed_at, activated_at
            ) VALUES(
                '\(provider.manifest.providerID)', '\(provider.manifest.version)',
                '\(provider.manifestSHA256)', '\(provider.manifest.publisher)',
                '\(provider.manifest.provenance.absoluteString)', 'userTrusted', 'ed25519',
                'explicit-local-user-trust', 'active', X'\(manifestHex)', 1,
                1800000000, 1800000000
            );
            INSERT INTO download_job(
                id, provider_id, provider_version, provider_manifest_sha256,
                artifact_id, artifact_display_name, filename, destination_mode,
                automatically_import, state, verification_state, expected_byte_count,
                received_byte_count, expected_sha256, actual_sha256, source_id,
                source_url, resolved_url, etag, last_modified, retry_count,
                staging_relative_path, completed_relative_path, canonical_image_id,
                created_at, updated_at, completed_at, failure_code, failure_message
            ) VALUES(
                '\(jobID.uuidString)', '\(provider.manifest.providerID)',
                '\(provider.manifest.version)', '\(provider.manifestSHA256)',
                '\(artifact.id)', '\(artifact.displayName)', '\(artifact.filename)',
                'downloadOnly', 0, 'queued', 'pending', \(artifact.byteCount), 0,
                '\(artifact.sha256)', NULL, NULL, NULL, NULL, NULL, NULL, 0,
                'downloads/\(jobID.uuidString.lowercased()).partial',
                NULL, NULL, 1800000000, 1800000000, NULL, NULL, NULL
            );
            """
    )

    let failingMigration = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 10)
    await #expect(throws: ServiceError.self) { _ = try await failingMigration.downloadListing() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 9)
    #expect(try SQLiteCatalogProbe.text(
        at: databaseURL,
        sql: "SELECT signature_algorithm FROM download_provider WHERE provider_id = '\(provider.manifest.providerID)'"
    ) == "ed25519")
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "SELECT count(*) FROM download_job") == 1)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'index' AND name LIKE 'download_provider_%'"
    ) == 4)

    let recovered = CatalogStore(catalogURL: databaseURL)
    let listing = try await recovered.downloadListing()
    try expectCurrentCatalogSchema(at: databaseURL)
    #expect(try SQLiteCatalogProbe.text(
        at: databaseURL,
        sql: "SELECT signature_algorithm FROM download_provider WHERE provider_id = '\(provider.manifest.providerID)'"
    ) == "none")
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_foreign_key_check"
    ) == 0)
    #expect(listing.providers.contains(where: { $0.providerID == provider.manifest.providerID }))
    #expect(listing.jobs.map(\.id) == [jobID])
    #expect(FileManager.default.fileExists(
        atPath: preMigrationBackupURL(for: databaseURL, fromVersion: 9).path
    ))
}

@Test("schema 11 migration is additive, rollback-safe, constrained, and reopenable")
func catalogSchemaElevenMigrationRollbackAndRecovery() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 11, images: [catalogTestImage()])
    try createExactCatalogSchemaTwo(at: databaseURL, catalog: expected)

    // Build the exact historical v10 catalog using the real migration chain,
    // then prove an injected v11 failure rolls back every additive object.
    let versionTenBuilder = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 11)
    await #expect(throws: ServiceError.self) { _ = try await versionTenBuilder.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 10)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE name LIKE 'source_observation_identity%'"
    ) == 0)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE name LIKE 'source_observation_reconciliation_receipt%'"
    ) == 0)

    let failingMigration = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 11)
    await #expect(throws: ServiceError.self) { _ = try await failingMigration.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 10)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE name LIKE 'source_observation_identity%'"
    ) == 0)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE name LIKE 'source_observation_reconciliation_receipt%'"
    ) == 0)
    let backupURL = preMigrationBackupURL(for: databaseURL, fromVersion: 10)
    #expect(FileManager.default.fileExists(atPath: backupURL.path))
    #expect(try SQLiteCatalogProbe.int(at: backupURL, sql: "PRAGMA user_version") == 10)

    let recovered = CatalogStore(catalogURL: databaseURL)
    #expect(try await recovered.load() == expected)
    try expectCurrentCatalogSchema(at: databaseURL)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('source_observation_identity')"
    ) == 8)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('source_observation_reconciliation_receipt')"
    ) == 11)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_foreign_key_list('source_observation_reconciliation_receipt')"
    ) == 0)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'index' AND name = 'source_observation_reconciliation_receipt_time'"
    ) == 1)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'index' AND name IN ('source_observation_identity_content_match', 'source_observation_identity_canonical')"
    ) == 2)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM sqlite_schema WHERE type = 'trigger' AND name LIKE 'source_observation_identity_%_delete'"
    ) == 2)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_foreign_key_list('source_observation_identity')"
    ) == 3)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_foreign_key_list('source_observation_identity') WHERE on_delete = 'SET NULL'"
    ) == 2)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_foreign_key_list('source_observation_identity') WHERE on_delete = 'CASCADE'"
    ) == 1)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_index_list('source_observation_identity') WHERE \"unique\" = 1"
    ) >= 1)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_foreign_key_check"
    ) == 0)

    let reopened = CatalogStore(catalogURL: databaseURL)
    #expect(try await reopened.load() == expected)
}

@Test("schema 12 receipt binding migration is additive, rollback-safe, and reopenable")
func catalogSchemaTwelveMigrationRollbackAndRecovery() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 12, images: [catalogTestImage()])
    try createExactCatalogSchemaTwo(at: databaseURL, catalog: expected)

    let versionElevenBuilder = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 12)
    await #expect(throws: ServiceError.self) { _ = try await versionElevenBuilder.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 11)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('source_observation_reconciliation_receipt')"
    ) == 7)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('source_observation_reconciliation_receipt') WHERE name = 'request_intent'"
    ) == 0)

    let failingMigration = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 12)
    await #expect(throws: ServiceError.self) { _ = try await failingMigration.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 11)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('source_observation_reconciliation_receipt')"
    ) == 7)
    let backupURL = preMigrationBackupURL(for: databaseURL, fromVersion: 11)
    #expect(FileManager.default.fileExists(atPath: backupURL.path))
    #expect(try SQLiteCatalogProbe.int(at: backupURL, sql: "PRAGMA user_version") == 11)

    let recovered = CatalogStore(catalogURL: databaseURL)
    #expect(try await recovered.load() == expected)
    try expectCurrentCatalogSchema(at: databaseURL)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('source_observation_reconciliation_receipt')"
    ) == 11)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('source_observation_reconciliation_receipt') WHERE name IN ('request_intent', 'expected_observation_fingerprint_sha256', 'expected_content_sha256', 'expected_verified_byte_count')"
    ) == 4)

    let reopened = CatalogStore(catalogURL: databaseURL)
    #expect(try await reopened.load() == expected)
}

@Test("schema 13 source ordering migration is deterministic, rollback-safe, and reopenable")
func catalogSchemaThirteenSourceOrderMigrationRollbackAndRecovery() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 13, images: [catalogTestImage()])
    try createExactCatalogSchemaTwo(at: databaseURL, catalog: expected)

    let versionTwelveBuilder = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 13)
    await #expect(throws: ServiceError.self) { _ = try await versionTwelveBuilder.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 12)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('library_source') WHERE name = 'sort_order'"
    ) == 0)

    let alphaBookmark = Data("schema-12-alpha".utf8)
    let zuluBookmark = Data("schema-12-zulu".utf8)
    func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
    try SQLiteCatalogProbe.execute(
        at: databaseURL,
        sql: """
            INSERT INTO library_source(
                id, name, enabled, bookmark, bookmark_sha256, folder_display_hint,
                recursive, include_patterns, exclude_patterns, created_at, updated_at,
                last_scan_attempted_at, last_scan_succeeded_at, availability,
                error_code, error_message, volume_identifier_hint, bookmark_is_stale, revision
            ) VALUES(
                '13000000-0000-0000-0000-000000000001', 'Zulu', 1,
                X'\(hex(zuluBookmark))', '\(LibrarySource.digest(zuluBookmark))', 'Zulu',
                0, X'5b222a2e69736f225d', X'5b5d', 1900000000, 1900000000,
                NULL, NULL, 'unknown', NULL, NULL, NULL, 0, 1
            );
            INSERT INTO library_source(
                id, name, enabled, bookmark, bookmark_sha256, folder_display_hint,
                recursive, include_patterns, exclude_patterns, created_at, updated_at,
                last_scan_attempted_at, last_scan_succeeded_at, availability,
                error_code, error_message, volume_identifier_hint, bookmark_is_stale, revision
            ) VALUES(
                '13000000-0000-0000-0000-000000000002', 'Alpha', 1,
                X'\(hex(alphaBookmark))', '\(LibrarySource.digest(alphaBookmark))', 'Alpha',
                0, X'5b222a2e69736f225d', X'5b5d', 1900000000, 1900000000,
                NULL, NULL, 'unknown', NULL, NULL, NULL, 0, 1
            );
            """
    )

    let failingMigration = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 13)
    await #expect(throws: ServiceError.self) { _ = try await failingMigration.listLibrarySources() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 12)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('library_source') WHERE name = 'sort_order'"
    ) == 0)
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "SELECT count(*) FROM library_source") == 2)
    let backupURL = preMigrationBackupURL(for: databaseURL, fromVersion: 12)
    #expect(FileManager.default.fileExists(atPath: backupURL.path))
    #expect(try SQLiteCatalogProbe.int(at: backupURL, sql: "PRAGMA user_version") == 12)

    let recovered = CatalogStore(catalogURL: databaseURL)
    let migratedSources = try await recovered.listLibrarySources()
    try expectCurrentCatalogSchema(at: databaseURL)
    #expect(migratedSources.map(\.name) == ["Alpha", "Zulu"])
    #expect(migratedSources.map(\.sortOrder) == [0, 1])
    #expect(migratedSources.map(\.revision) == [1, 1])
    #expect(try await recovered.load() == expected)

    let reopened = CatalogStore(catalogURL: databaseURL)
    #expect(try await reopened.listLibrarySources() == migratedSources)
}

@Test("schema 20 client-session failure-insight migration is additive, rollback-safe, and reopenable")
func catalogSchemaTwentySessionInsightMigrationRollbackAndRecovery() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 13, images: [catalogTestImage()])
    try createExactCatalogSchemaTwo(at: databaseURL, catalog: expected)

    let versionNineteenBuilder = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 20)
    await #expect(throws: ServiceError.self) { _ = try await versionNineteenBuilder.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 19)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('client_session') WHERE name = 'failure_insight'"
    ) == 0)

    // A schema-19 session row survives the upgrade untouched.
    try SQLiteCatalogProbe.execute(
        at: databaseURL,
        sql: """
            INSERT INTO client_session(
                id, mac_address, ip_address, host_name, architecture, firmware, vendor,
                started_at, ended_at, stage, canonical_image_id, profile_id,
                bytes_transferred, error_description
            ) VALUES(
                '19000000-0000-0000-0000-000000000001', '02:00:00:00:00:19', NULL, NULL,
                'x86_64', NULL, NULL, 1900000000, 1900000001, 'discovered', NULL, NULL, 0, NULL
            );
            """
    )
    let failingMigration = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 20)
    await #expect(throws: ServiceError.self) { _ = try await failingMigration.listLibrarySources() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 19)

    let recovered = CatalogStore(catalogURL: databaseURL)
    _ = try await recovered.listLibrarySources()
    try expectCurrentCatalogSchema(at: databaseURL)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('client_session') WHERE name = 'failure_insight'"
    ) == 1)
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "SELECT count(*) FROM client_session") == 1)

    // The structured insight round-trips through the schema-20 column.
    let verdict = GemmaFailureVerdict(
        stage: .tftp,
        failureClass: "noBoot",
        probableCause: "The client never requested a boot script.",
        confidence: 0.4
    )
    let session = ClientSession(
        client: ClientIdentity(macAddress: try MACAddress("02:00:00:00:00:20")),
        startedAt: Date(timeIntervalSince1970: 1_900_000_001),
        stage: .failed,
        failureInsight: verdict
    )
    _ = try await recovered.applyCatalogMetadataMutation(.upsertSession(session))
    let roundTripped = try #require(
        try await recovered.catalogMetadataSnapshot().sessions.first { $0.id == session.id }
    )
    #expect(roundTripped.failureInsight == verdict)
}

@Test("schema 22 setup-payload migration is additive, rollback-safe, and reopenable")
func catalogSchemaTwentyTwoSetupPayloadMigrationRollbackAndRecovery() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 22, images: [catalogTestImage()])
    try createExactCatalogSchemaTwo(at: databaseURL, catalog: expected)

    let versionTwentyOneBuilder = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 22)
    await #expect(throws: ServiceError.self) { _ = try await versionTwentyOneBuilder.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 21)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('boot_profile') WHERE name = 'unattended_payload_json'"
    ) == 0)

    let failingMigration = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 22)
    await #expect(throws: ServiceError.self) { _ = try await failingMigration.listLibrarySources() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 21)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('boot_profile') WHERE name = 'unattended_payload_json'"
    ) == 0)
    let backupURL = preMigrationBackupURL(for: databaseURL, fromVersion: 21)
    #expect(FileManager.default.fileExists(atPath: backupURL.path))
    #expect(try SQLiteCatalogProbe.int(at: backupURL, sql: "PRAGMA user_version") == 21)

    let recovered = CatalogStore(catalogURL: databaseURL)
    _ = try await recovered.listLibrarySources()
    try expectCurrentCatalogSchema(at: databaseURL)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('boot_profile') WHERE name = 'unattended_payload_json'"
    ) == 1)
}

@Test("schema 23 deployment-run identity migration is additive, rollback-safe, and reopenable")
func catalogSchemaTwentyThreeDeploymentRunMigrationRollbackAndRecovery() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 23, images: [catalogTestImage()])
    try createExactCatalogSchemaTwo(at: databaseURL, catalog: expected)

    let versionTwentyTwoBuilder = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 23)
    await #expect(throws: ServiceError.self) { _ = try await versionTwentyTwoBuilder.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 22)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('client_session') WHERE name = 'deployment_run_identity'"
    ) == 0)

    let failingMigration = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 23)
    await #expect(throws: ServiceError.self) { _ = try await failingMigration.listLibrarySources() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 22)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('client_session') WHERE name = 'deployment_run_identity'"
    ) == 0)
    let backupURL = preMigrationBackupURL(for: databaseURL, fromVersion: 22)
    #expect(FileManager.default.fileExists(atPath: backupURL.path))
    #expect(try SQLiteCatalogProbe.int(at: backupURL, sql: "PRAGMA user_version") == 22)

    let recovered = CatalogStore(catalogURL: databaseURL)
    _ = try await recovered.listLibrarySources()
    try expectCurrentCatalogSchema(at: databaseURL)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_table_info('client_session') WHERE name = 'deployment_run_identity'"
    ) == 1)

    let deploymentRun = DeploymentRunIdentity(
        serviceInstanceID: UUID(uuidString: "23000000-0000-0000-0000-000000000001")!,
        publicationGenerationID: UUID(uuidString: "23000000-0000-0000-0000-000000000002")!,
        catalogRevision: 23
    )
    let session = ClientSession(
        client: ClientIdentity(macAddress: try MACAddress("02:00:00:00:00:23")),
        startedAt: Date(timeIntervalSince1970: 2_300_000_000),
        deploymentRun: deploymentRun
    )
    _ = try await recovered.applyCatalogMetadataMutation(.upsertSession(session))
    let roundTripped = try #require(
        try await recovered.catalogMetadataSnapshot().sessions.first { $0.id == session.id }
    )
    #expect(roundTripped.deploymentRun == deploymentRun)
}

@Test("schema 24 discovery and advisory migration is atomic, nullable, and reopenable")
func catalogSchemaTwentyFourMigrationRollbackAndRecovery() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 24, images: [catalogTestImage()])
    try createExactCatalogSchemaTwo(at: databaseURL, catalog: expected)

    let versionTwentyThreeBuilder = CatalogStore(
        catalogURL: databaseURL,
        failMigrationToVersion: 24
    )
    await #expect(throws: ServiceError.self) {
        _ = try await versionTwentyThreeBuilder.load()
    }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 23)
    for (table, column) in [
        ("canonical_image", "detected_base_family"),
        ("canonical_image", "gemma_assessment_json"),
        ("discovered_library_image", "discovery_inspection_state"),
        ("discovered_library_image", "discovery_family"),
        ("discovered_library_image", "discovery_source_revision"),
        ("discovered_library_image", "discovery_observation_fingerprint_sha256"),
    ] {
        #expect(try SQLiteCatalogProbe.int(
            at: databaseURL,
            sql: "SELECT count(*) FROM pragma_table_info('\(table)') WHERE name = '\(column)'"
        ) == 0)
    }

    let failingMigration = CatalogStore(catalogURL: databaseURL, failMigrationToVersion: 24)
    await #expect(throws: ServiceError.self) {
        _ = try await failingMigration.listLibrarySources()
    }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 23)
    let backupURL = preMigrationBackupURL(for: databaseURL, fromVersion: 23)
    #expect(FileManager.default.fileExists(atPath: backupURL.path))
    #expect(try SQLiteCatalogProbe.int(at: backupURL, sql: "PRAGMA user_version") == 23)

    let recovered = CatalogStore(catalogURL: databaseURL)
    #expect(try await recovered.load() == expected)
    try expectCurrentCatalogSchema(at: databaseURL)
    #expect(try SQLiteCatalogProbe.text(
        at: databaseURL,
        sql: "SELECT detected_base_family FROM canonical_image LIMIT 1"
    ) == nil)
    #expect(try SQLiteCatalogProbe.data(
        at: databaseURL,
        sql: "SELECT gemma_assessment_json FROM canonical_image LIMIT 1"
    ) == nil)
}

@Test("schema 11 rejects malformed identity checks, orphan foreign keys, and duplicate locations")
func catalogSchemaElevenIdentityConstraintsRejectInvalidRows() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let store = CatalogStore(catalogURL: databaseURL)
    let canonical = catalogTestImage()
    try await store.save(ImageCatalog(revision: 1, images: [canonical]))

    let source = LibrarySource(
        id: UUID(uuidString: "A1000000-0000-0000-0000-000000000001")!,
        name: "Constraint source",
        bookmarkData: Data("constraint-source-bookmark".utf8),
        folderDisplayHint: "/Volumes/Constraint Source",
        createdAt: Date(timeIntervalSince1970: 1_860_000_000),
        updatedAt: Date(timeIntervalSince1970: 1_860_000_000)
    )
    let first = DiscoveredLibraryImage(
        id: UUID(uuidString: "A1000000-0000-0000-0000-000000000002")!,
        sourceID: source.id,
        relativePath: "First.iso",
        filename: "First.iso",
        byteCount: canonical.byteCount,
        modificationDate: Date(timeIntervalSince1970: 1_860_000_001),
        discoveredAt: Date(timeIntervalSince1970: 1_860_000_002)
    )
    let second = DiscoveredLibraryImage(
        id: UUID(uuidString: "A1000000-0000-0000-0000-000000000003")!,
        sourceID: source.id,
        relativePath: "Second.iso",
        filename: "Second.iso",
        byteCount: canonical.byteCount,
        modificationDate: Date(timeIntervalSince1970: 1_860_000_001),
        discoveredAt: Date(timeIntervalSince1970: 1_860_000_002)
    )
    try await store.upsertLibrarySource(source)
    try await store.commitLibrarySourceScan(.init(
        sourceID: source.id,
        startedAt: Date(timeIntervalSince1970: 1_860_000_003),
        completedAt: Date(timeIntervalSince1970: 1_860_000_003),
        outcome: .completed,
        availability: .available,
        images: [first, second]
    ))
    let referenced = ImageLocation(
        id: UUID(uuidString: "A1000000-0000-0000-0000-000000000004")!,
        canonicalImageID: canonical.id,
        ownership: .referenced,
        bookmarkData: Data("constraint-file-bookmark".utf8),
        availability: .available,
        isPrimary: false,
        verifiedAt: Date(timeIntervalSince1970: 1_860_000_004),
        createdAt: Date(timeIntervalSince1970: 1_860_000_004)
    )
    _ = try await store.attachImageLocation(referenced, expectedRevision: 1)
    guard let digest = canonical.sha256 else {
        Issue.record("The schema-11 fixture image must carry a canonical digest.")
        return
    }

    expectSQLiteRejection {
        try SQLiteCatalogProbe.execute(
            at: databaseURL,
            sql: """
                PRAGMA foreign_keys = ON;
                INSERT INTO source_observation_identity VALUES(
                    '\(first.id.uuidString)', '\(first.observationFingerprintSHA256)',
                    'verifiedUnmatched', '\(digest.uppercased())', \(first.byteCount),
                    1860000004, NULL, NULL
                );
                """
        )
    }
    expectSQLiteRejection {
        try SQLiteCatalogProbe.execute(
            at: databaseURL,
            sql: """
                PRAGMA foreign_keys = ON;
                INSERT INTO source_observation_identity VALUES(
                    '\(first.id.uuidString)', '\(first.observationFingerprintSHA256)',
                    'attached', '\(digest)', \(first.byteCount), 1860000004, NULL, NULL
                );
                """
        )
    }
    expectSQLiteRejection {
        try SQLiteCatalogProbe.execute(
            at: databaseURL,
            sql: """
                PRAGMA foreign_keys = ON;
                INSERT INTO source_observation_identity VALUES(
                    '\(UUID().uuidString)', '\(first.observationFingerprintSHA256)',
                    'verifiedUnmatched', '\(digest)', \(first.byteCount),
                    1860000004, NULL, NULL
                );
                """
        )
    }

    try SQLiteCatalogProbe.execute(
        at: databaseURL,
        sql: """
            PRAGMA foreign_keys = ON;
            INSERT INTO source_observation_identity VALUES(
                '\(first.id.uuidString)', '\(first.observationFingerprintSHA256)',
                'attached', '\(digest)', \(first.byteCount), 1860000004,
                '\(canonical.id.uuidString)', '\(referenced.id.uuidString)'
            );
            """
    )
    expectSQLiteRejection {
        try SQLiteCatalogProbe.execute(
            at: databaseURL,
            sql: """
                PRAGMA foreign_keys = ON;
                INSERT INTO source_observation_identity VALUES(
                    '\(second.id.uuidString)', '\(second.observationFingerprintSHA256)',
                    'attached', '\(digest)', \(second.byteCount), 1860000004,
                    '\(canonical.id.uuidString)', '\(referenced.id.uuidString)'
                );
                """
        )
    }

    let listed = try await store.listDiscoveredLibraryImages(sourceID: source.id)
    #expect(listed.first(where: { $0.id == first.id })?.identity?.imageLocationID == referenced.id)
    #expect(listed.first(where: { $0.id == second.id })?.identity == nil)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM pragma_foreign_key_check"
    ) == 0)
}

@Test("referenced admission is atomic, pathless, replayable, and intent bound")
func referencedAdmissionIsAtomicPathlessAndReplayable() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let store = CatalogStore(catalogURL: databaseURL)
    let source = LibrarySource(
        id: UUID(uuidString: "C2000000-0000-0000-0000-000000000001")!,
        name: "Referenced media",
        bookmarkData: Data("referenced-source-bookmark".utf8),
        folderDisplayHint: "/Volumes/Referenced Media",
        createdAt: Date(timeIntervalSince1970: 1_870_000_000),
        updatedAt: Date(timeIntervalSince1970: 1_870_000_000)
    )
    let observation = DiscoveredLibraryImage(
        id: UUID(uuidString: "C2000000-0000-0000-0000-000000000002")!,
        sourceID: source.id,
        relativePath: "Linux/Unmanaged.iso",
        filename: "Unmanaged.iso",
        byteCount: 8_192,
        modificationDate: Date(timeIntervalSince1970: 1_870_000_001),
        discoveredAt: Date(timeIntervalSince1970: 1_870_000_002)
    )
    let scanTime = Date(timeIntervalSince1970: 1_870_000_003)
    try await store.upsertLibrarySource(source)
    try await store.commitLibrarySourceScan(.init(
        sourceID: source.id,
        startedAt: scanTime,
        completedAt: scanTime,
        outcome: .completed,
        availability: .available,
        images: [observation]
    ))

    let bookmark = Data("referenced-iso-bookmark".utf8)
    let digest = String(repeating: "c", count: 64)
    let verificationRequest = LibrarySourceObservationReconciliationRequest(
        sourceID: source.id,
        observationID: observation.id,
        expectedSourceRevision: 2,
        bookmarkData: bookmark
    )
    let verificationCommandID = UUID(uuidString: "C2000000-0000-0000-0000-000000000003")!
    guard case .verify(_, _, let fingerprint) = try await store
        .librarySourceObservationReconciliationPreflight(
            verificationRequest,
            commandID: verificationCommandID
        ) else {
        Issue.record("The initial verification unexpectedly replayed a receipt")
        return
    }
    let verified = try await store.commitLibrarySourceObservationReconciliation(
        verificationRequest,
        commandID: verificationCommandID,
        observationFingerprintSHA256: fingerprint,
        contentSHA256: digest,
        verifiedByteCount: observation.byteCount,
        verifiedAt: scanTime.addingTimeInterval(1)
    )
    #expect(verified.result.disposition == .verifiedUnmatched)
    #expect(verified.result.sourceRevision == 3)
    #expect(verified.result.catalogRevision == 1)

    let admissionRequest = LibrarySourceObservationReconciliationRequest(
        sourceID: source.id,
        observationID: observation.id,
        expectedSourceRevision: verified.result.sourceRevision,
        bookmarkData: bookmark,
        intent: .addReference,
        admissionEvidence: .init(identity: verified.result.identity)
    )
    let admissionCommandID = UUID(uuidString: "C2000000-0000-0000-0000-000000000004")!
    guard case .verify = try await store.librarySourceObservationReconciliationPreflight(
        admissionRequest,
        commandID: admissionCommandID
    ) else {
        Issue.record("The initial admission unexpectedly replayed a receipt")
        return
    }

    await #expect(throws: CatalogAdmissionProbeError.abort) {
        _ = try await store.commitLibrarySourceObservationReconciliation(
            admissionRequest,
            commandID: admissionCommandID,
            observationFingerprintSHA256: fingerprint,
            contentSHA256: digest,
            verifiedByteCount: observation.byteCount,
            verifiedAt: scanTime.addingTimeInterval(2),
            precommitValidation: { throw CatalogAdmissionProbeError.abort }
        )
    }
    #expect((try await store.load()).images.isEmpty)
    #expect(try await store.listLibrarySources().first?.revision == 3)
    #expect(
        try await store.listDiscoveredLibraryImages(sourceID: source.id).first?.identity
            == verified.result.identity
    )
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "SELECT count(*) FROM image_location") == 0)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM source_observation_reconciliation_receipt"
    ) == 1)

    let admitted = try await store.commitLibrarySourceObservationReconciliation(
        admissionRequest,
        commandID: admissionCommandID,
        observationFingerprintSHA256: fingerprint,
        contentSHA256: digest,
        verifiedByteCount: observation.byteCount,
        verifiedAt: scanTime.addingTimeInterval(3)
    )
    #expect(admitted.result.disposition == .admittedReferenced)
    #expect(admitted.result.sourceRevision == 4)
    #expect(admitted.result.catalogRevision == 2)
    let imageID = try #require(admitted.result.canonicalImageID)
    let locationID = try #require(admitted.result.imageLocationID)
    let catalog = try await store.load()
    #expect(catalog.revision == 2)
    let image = try #require(catalog.images.first(where: { $0.id == imageID }))
    #expect(image.originalFilename == observation.filename)
    #expect(image.storedFilename == nil)
    #expect(image.byteCount == observation.byteCount)
    #expect(image.sha256 == digest)
    #expect(image.state == .actionRequired)
    #expect(image.classification.family == .unknown)
    #expect(image.classification.recipeID == nil)
    #expect(image.classification.supportedFirmware.isEmpty)
    #expect(image.classification.requiredRelativePaths.isEmpty)
    #expect(image.classification.kernelArguments == nil)
    #expect(image.sourceIntegrity == nil)
    #expect(image.extractedAssetIntegrity == nil)

    var invalidPromotion = catalog
    invalidPromotion.revision += 1
    invalidPromotion.images[0].storedFilename = "must-require-explicit-preparation.iso"
    await #expect(throws: ServiceError.self) {
        try await store.save(invalidPromotion)
    }
    #expect(try await store.load() == catalog)

    let locations = try await store.listImageLocations(for: imageID)
    #expect(locations.revision == 2)
    #expect(locations.storageMode == .referenced)
    #expect(locations.locations.count == 1)
    let location = try #require(locations.locations.first)
    #expect(location.id == locationID)
    #expect(location.ownership == .referenced)
    #expect(location.storedFilename == nil)
    #expect(location.bookmarkData == bookmark)
    #expect(location.bookmarkSHA256 == admissionRequest.bookmarkSHA256)
    #expect(location.isPrimary)
    #expect(location.availability == .available)

    let attachedObservation = try #require(
        try await store.listDiscoveredLibraryImages(sourceID: source.id).first
    )
    #expect(attachedObservation.identity == admitted.result.identity)
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "SELECT count(*) FROM boot_profile") == 0)
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "SELECT count(*) FROM image_firmware") == 0)
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "SELECT count(*) FROM image_required_path") == 0)
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "SELECT count(*) FROM image_kernel_argument") == 0)
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "SELECT count(*) FROM image_observation") == 0)
    #expect(try SQLiteCatalogProbe.int(
        at: databaseURL,
        sql: "SELECT count(*) FROM image_location WHERE ownership = 'referenced' AND stored_filename IS NULL AND is_primary = 1"
    ) == 1)
    #expect(try SQLiteCatalogProbe.text(
        at: databaseURL,
        sql: "SELECT request_intent FROM source_observation_reconciliation_receipt WHERE command_id = '\(admissionCommandID.uuidString)'"
    ) == "addReference")
    #expect(try SQLiteCatalogProbe.text(
        at: databaseURL,
        sql: "SELECT expected_content_sha256 FROM source_observation_reconciliation_receipt WHERE command_id = '\(admissionCommandID.uuidString)'"
    ) == digest)

    let replay = try await CatalogStore(catalogURL: databaseURL)
        .commitLibrarySourceObservationReconciliation(
            admissionRequest,
            commandID: admissionCommandID,
            observationFingerprintSHA256: fingerprint,
            contentSHA256: digest,
            verifiedByteCount: observation.byteCount,
            verifiedAt: scanTime.addingTimeInterval(300)
        )
    #expect(replay == admitted)
    #expect(try await store.listLibrarySources().first?.revision == 4)
    #expect((try await store.load()).revision == 2)

    var collision = admissionRequest
    collision.admissionEvidence?.contentSHA256 = String(repeating: "d", count: 64)
    await #expect(throws: LibrarySourceObservationReconciliationError.duplicateCommand) {
        _ = try await store.librarySourceObservationReconciliationPreflight(
            collision,
            commandID: admissionCommandID
        )
    }
}

@Test("a fresh verification promotes the reconciled reference over a stale referenced primary")
func freshVerificationPromotesReconciledPrimary() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let store = CatalogStore(catalogURL: databaseURL)
    let source = LibrarySource(
        id: UUID(uuidString: "C3000000-0000-0000-0000-000000000001")!,
        name: "First generation",
        bookmarkData: Data("first-generation-bookmark".utf8),
        folderDisplayHint: "/Volumes/First Generation",
        createdAt: Date(timeIntervalSince1970: 1_870_000_000),
        updatedAt: Date(timeIntervalSince1970: 1_870_000_000)
    )
    let observation = DiscoveredLibraryImage(
        id: UUID(uuidString: "C3000000-0000-0000-0000-000000000002")!,
        sourceID: source.id,
        relativePath: "Linux/Unmanaged.iso",
        filename: "Unmanaged.iso",
        byteCount: 8_192,
        modificationDate: Date(timeIntervalSince1970: 1_870_000_001),
        discoveredAt: Date(timeIntervalSince1970: 1_870_000_002)
    )
    let scanTime = Date(timeIntervalSince1970: 1_870_000_003)
    try await store.upsertLibrarySource(source)
    try await store.commitLibrarySourceScan(.init(
        sourceID: source.id,
        startedAt: scanTime,
        completedAt: scanTime,
        outcome: .completed,
        availability: .available,
        images: [observation]
    ))

    let bookmark = Data("referenced-iso-bookmark".utf8)
    let digest = String(repeating: "c", count: 64)
    let verificationRequest = LibrarySourceObservationReconciliationRequest(
        sourceID: source.id,
        observationID: observation.id,
        expectedSourceRevision: 2,
        bookmarkData: bookmark
    )
    let verificationCommandID = UUID(uuidString: "C3000000-0000-0000-0000-000000000003")!
    guard case .verify(_, _, let fingerprint) = try await store
        .librarySourceObservationReconciliationPreflight(
            verificationRequest,
            commandID: verificationCommandID
        ) else {
        Issue.record("The initial verification unexpectedly replayed a receipt")
        return
    }
    let verified = try await store.commitLibrarySourceObservationReconciliation(
        verificationRequest,
        commandID: verificationCommandID,
        observationFingerprintSHA256: fingerprint,
        contentSHA256: digest,
        verifiedByteCount: observation.byteCount,
        verifiedAt: scanTime.addingTimeInterval(1)
    )
    let admissionRequest = LibrarySourceObservationReconciliationRequest(
        sourceID: source.id,
        observationID: observation.id,
        expectedSourceRevision: verified.result.sourceRevision,
        bookmarkData: bookmark,
        intent: .addReference,
        admissionEvidence: .init(identity: verified.result.identity)
    )
    let admissionCommandID = UUID(uuidString: "C3000000-0000-0000-0000-000000000004")!
    guard case .verify = try await store.librarySourceObservationReconciliationPreflight(
        admissionRequest,
        commandID: admissionCommandID
    ) else {
        Issue.record("The initial admission unexpectedly replayed a receipt")
        return
    }
    let admitted = try await store.commitLibrarySourceObservationReconciliation(
        admissionRequest,
        commandID: admissionCommandID,
        observationFingerprintSHA256: fingerprint,
        contentSHA256: digest,
        verifiedByteCount: observation.byteCount,
        verifiedAt: scanTime.addingTimeInterval(3)
    )
    #expect(admitted.result.disposition == .admittedReferenced)
    let imageID = try #require(admitted.result.canonicalImageID)
    let locationID = try #require(admitted.result.imageLocationID)

    // A second source generation re-observes the same bytes with a new
    // bookmark. The reconciled verification attaches to a NEW location that
    // must become primary: the old primary reference was verified earlier and
    // would otherwise block referenced-image preparation forever.
    let secondSource = LibrarySource(
        id: UUID(uuidString: "C3000000-0000-0000-0000-000000000010")!,
        name: "Second generation",
        bookmarkData: Data("second-generation-bookmark".utf8),
        folderDisplayHint: "/Volumes/Second Generation",
        createdAt: Date(timeIntervalSince1970: 1_870_000_100),
        updatedAt: Date(timeIntervalSince1970: 1_870_000_100)
    )
    let secondObservation = DiscoveredLibraryImage(
        id: UUID(uuidString: "C3000000-0000-0000-0000-000000000011")!,
        sourceID: secondSource.id,
        relativePath: "Linux/Unmanaged.iso",
        filename: "Unmanaged.iso",
        byteCount: 8_192,
        modificationDate: Date(timeIntervalSince1970: 1_870_000_101),
        discoveredAt: Date(timeIntervalSince1970: 1_870_000_102)
    )
    try await store.upsertLibrarySource(secondSource)
    try await store.commitLibrarySourceScan(.init(
        sourceID: secondSource.id,
        startedAt: scanTime.addingTimeInterval(100),
        completedAt: scanTime.addingTimeInterval(100),
        outcome: .completed,
        availability: .available,
        images: [secondObservation]
    ))
    let secondRequest = LibrarySourceObservationReconciliationRequest(
        sourceID: secondSource.id,
        observationID: secondObservation.id,
        expectedSourceRevision: 2,
        bookmarkData: Data("second-generation-iso-bookmark".utf8)
    )
    let secondCommandID = UUID(uuidString: "C3000000-0000-0000-0000-000000000012")!
    guard case .verify(_, _, let secondFingerprint) = try await store
        .librarySourceObservationReconciliationPreflight(
            secondRequest,
            commandID: secondCommandID
        ) else {
        Issue.record("The second-generation verification unexpectedly replayed a receipt")
        return
    }
    let attached = try await store.commitLibrarySourceObservationReconciliation(
        secondRequest,
        commandID: secondCommandID,
        observationFingerprintSHA256: secondFingerprint,
        contentSHA256: digest,
        verifiedByteCount: secondObservation.byteCount,
        verifiedAt: scanTime.addingTimeInterval(200)
    )
    #expect(attached.result.disposition == .attached)
    let freshLocationID = try #require(attached.result.imageLocationID)
    #expect(freshLocationID != locationID)

    let listing = try await store.listImageLocations(for: imageID)
    #expect(listing.locations.count == 2)
    let fresh = try #require(listing.locations.first { $0.id == freshLocationID })
    #expect(fresh.isPrimary)
    #expect(fresh.availability == .available)
    let stale = try #require(listing.locations.first { $0.id == locationID })
    #expect(!stale.isPrimary)
    #expect(stale.availability == .available)
    let attachedObservation = try #require(
        try await store.listDiscoveredLibraryImages(sourceID: secondSource.id).first
    )
    #expect(attachedObservation.identity?.imageLocationID == freshLocationID)
}

@Test("referenced-image preparation promotes exactly once and retains user-owned authority")
func referencedImagePreparationPromotesExactlyAndRetainsReference() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let fixture = try await makeReferencedImagePreparationFixture(
        databaseURL: root.appendingPathComponent("catalog.sqlite3")
    )
    let preflight = try await fixture.store.referencedImagePreparationPreflight(fixture.request)
    #expect(preflight.catalogRevision == fixture.request.expectedCatalogRevision)
    #expect(preflight.canonicalImage.id == fixture.request.imageID)
    #expect(preflight.referencedLocation.id == fixture.request.referencedLocationID)
    #expect(preflight.referencedLocation.bookmarkData == fixture.bookmark)
    #expect(preflight.source.id == fixture.request.sourceID)
    #expect(preflight.observation.id == fixture.request.observationID)

    let managedLocationID = UUID(uuidString: "C3000000-0000-0000-0000-000000000006")!
    let prepared = preparedCatalogImage(from: preflight.canonicalImage)
    let commit = try await fixture.store.commitReferencedImagePreparation(.init(
        request: fixture.request,
        expectedBookmarkSHA256: try #require(preflight.referencedLocation.bookmarkSHA256),
        preparedImage: prepared,
        managedLocationID: managedLocationID,
        managedCopyCreatedAt: Date(timeIntervalSince1970: 1_880_000_006)
    ))

    #expect(commit.catalog.revision == fixture.request.expectedCatalogRevision + 1)
    #expect(commit.catalog.images.first(where: { $0.id == fixture.request.imageID }) == prepared)
    #expect(commit.managedLocation.id == managedLocationID)
    #expect(commit.managedLocation.ownership == .managed)
    #expect(commit.managedLocation.storedFilename == prepared.storedFilename)
    #expect(commit.managedLocation.isPrimary)
    #expect(commit.profileID != nil)
    #expect(try await fixture.store.listLibrarySources().first?.revision == fixture.request.expectedSourceRevision)

    let locations = try await fixture.store.listImageLocations(for: fixture.request.imageID)
    #expect(locations.revision == fixture.request.expectedCatalogRevision + 1)
    #expect(locations.storageMode == .hybrid)
    #expect(locations.locations.map(\.id) == [managedLocationID, fixture.request.referencedLocationID])
    let retainedReference = try #require(
        locations.locations.first(where: { $0.id == fixture.request.referencedLocationID })
    )
    #expect(retainedReference.ownership == .referenced)
    #expect(retainedReference.bookmarkData == fixture.bookmark)
    #expect(retainedReference.bookmarkSHA256 == preflight.referencedLocation.bookmarkSHA256)
    #expect(!retainedReference.isPrimary)
    #expect(retainedReference.createdAt == preflight.referencedLocation.createdAt)
    #expect(retainedReference.verifiedAt == preflight.referencedLocation.verifiedAt)

    let snapshot = try await fixture.store.catalogMetadataSnapshot()
    #expect(snapshot.profiles.map(\.id) == [commit.profileID].compactMap { $0 })
    #expect(snapshot.profiles.first?.imageID == fixture.request.imageID)
    #expect(snapshot.profiles.first?.installMode == .manual)
    #expect(try SQLiteCatalogProbe.int(
        at: fixture.databaseURL,
        sql: "SELECT count(*) FROM image_firmware WHERE canonical_image_id = '\(fixture.request.imageID.uuidString)'"
    ) == 3)
    #expect(try SQLiteCatalogProbe.int(
        at: fixture.databaseURL,
        sql: "SELECT count(*) FROM image_required_path WHERE canonical_image_id = '\(fixture.request.imageID.uuidString)'"
    ) == 2)
    #expect(try SQLiteCatalogProbe.int(
        at: fixture.databaseURL,
        sql: "SELECT count(*) FROM image_asset_integrity WHERE canonical_image_id = '\(fixture.request.imageID.uuidString)'"
    ) == 2)

    #expect(try await fixture.store.referencedImagePreparationCommitIsVisible(
        imageID: fixture.request.imageID,
        referencedLocationID: fixture.request.referencedLocationID,
        managedLocationID: managedLocationID,
        storedFilename: try #require(prepared.storedFilename),
        sha256: prepared.sha256 ?? "",
        byteCount: prepared.byteCount,
        minimumCatalogRevision: commit.catalog.revision
    ))
    #expect(!(try await fixture.store.referencedImagePreparationCommitIsVisible(
        imageID: fixture.request.imageID,
        referencedLocationID: fixture.request.referencedLocationID,
        managedLocationID: managedLocationID,
        storedFilename: "different.iso",
        sha256: prepared.sha256 ?? "",
        byteCount: prepared.byteCount,
        minimumCatalogRevision: commit.catalog.revision
    )))
    #expect(!(try await fixture.store.referencedImagePreparationCommitIsVisible(
        imageID: fixture.request.imageID,
        referencedLocationID: fixture.request.referencedLocationID,
        managedLocationID: managedLocationID,
        storedFilename: try #require(prepared.storedFilename),
        sha256: String(repeating: "d", count: 64),
        byteCount: prepared.byteCount,
        minimumCatalogRevision: commit.catalog.revision
    )))
}

@Test("referenced-image preparation can leave a Ready image without an unrequested profile")
func referencedImagePreparationCanSkipInitialProfile() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let fixture = try await makeReferencedImagePreparationFixture(
        databaseURL: root.appendingPathComponent("catalog.sqlite3")
    )
    var request = fixture.request
    request.createInitialProfile = false
    let preflight = try await fixture.store.referencedImagePreparationPreflight(request)
    let commit = try await fixture.store.commitReferencedImagePreparation(.init(
        request: request,
        expectedBookmarkSHA256: try #require(preflight.referencedLocation.bookmarkSHA256),
        preparedImage: preparedCatalogImage(from: preflight.canonicalImage),
        managedLocationID: UUID(uuidString: "C3000000-0000-0000-0000-000000000009")!,
        managedCopyCreatedAt: Date(timeIntervalSince1970: 1_880_000_009)
    ))
    #expect(commit.profileID == nil)
    #expect((try await fixture.store.catalogMetadataSnapshot()).profiles.isEmpty)
    #expect(commit.catalog.images.first?.state == .ready)
}

@Test("referenced-image preparation rolls back cancellation and final deadline failure")
func referencedImagePreparationRollsBackCancellationAndDeadline() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let fixture = try await makeReferencedImagePreparationFixture(
        databaseURL: root.appendingPathComponent("catalog.sqlite3")
    )
    let preflight = try await fixture.store.referencedImagePreparationPreflight(fixture.request)
    let prepared = preparedCatalogImage(from: preflight.canonicalImage)
    let managedLocationID = UUID(uuidString: "C3000000-0000-0000-0000-000000000007")!
    let mutation = ReferencedImagePreparationCatalogMutation(
        request: fixture.request,
        expectedBookmarkSHA256: try #require(preflight.referencedLocation.bookmarkSHA256),
        preparedImage: prepared,
        managedLocationID: managedLocationID,
        managedCopyCreatedAt: Date(timeIntervalSince1970: 1_880_000_007)
    )
    let unchangedCatalog = try await fixture.store.load()
    let unchangedLocations = try await fixture.store.listImageLocations(for: fixture.request.imageID)

    await #expect(throws: CatalogPreparationProbeError.abort) {
        _ = try await fixture.store.commitReferencedImagePreparation(
            mutation,
            precommitValidation: { throw CatalogPreparationProbeError.abort }
        )
    }
    #expect(try await fixture.store.load() == unchangedCatalog)
    #expect(try await fixture.store.listImageLocations(for: fixture.request.imageID) == unchangedLocations)
    #expect((try await fixture.store.catalogMetadataSnapshot()).profiles.isEmpty)

    let deadline = Date(timeIntervalSince1970: 2_000_000_000)
    await #expect(throws: DaemonXPCContractError.deadlineExceeded) {
        _ = try await fixture.store.commitReferencedImagePreparation(
            mutation,
            deadline: deadline,
            commitDecisionClock: { deadline.addingTimeInterval(1) }
        )
    }
    #expect(try await fixture.store.load() == unchangedCatalog)
    #expect(try await fixture.store.listImageLocations(for: fixture.request.imageID) == unchangedLocations)
    #expect((try await fixture.store.catalogMetadataSnapshot()).profiles.isEmpty)

    let committed = try await fixture.store.commitReferencedImagePreparation(mutation)
    #expect(committed.catalog.revision == unchangedCatalog.revision + 1)
    #expect(committed.profileID != nil)
}

@Test("referenced-image preparation rejects stale source observation evidence atomically")
func referencedImagePreparationRejectsStaleEvidence() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let fixture = try await makeReferencedImagePreparationFixture(
        databaseURL: root.appendingPathComponent("catalog.sqlite3")
    )
    let validPreflight = try await fixture.store.referencedImagePreparationPreflight(fixture.request)
    var staleRequest = fixture.request
    staleRequest.observationFingerprintSHA256 = String(repeating: "e", count: 64)
    await #expect(throws: ServiceError.self) {
        _ = try await fixture.store.referencedImagePreparationPreflight(staleRequest)
    }

    var changedSource = validPreflight.source
    changedSource.updatedAt = changedSource.updatedAt.addingTimeInterval(1)
    try await fixture.store.upsertLibrarySource(changedSource)
    let prepared = preparedCatalogImage(from: validPreflight.canonicalImage)
    await #expect(throws: ServiceError.self) {
        _ = try await fixture.store.commitReferencedImagePreparation(.init(
            request: fixture.request,
            expectedBookmarkSHA256: try #require(validPreflight.referencedLocation.bookmarkSHA256),
            preparedImage: prepared,
            managedLocationID: UUID(uuidString: "C3000000-0000-0000-0000-000000000008")!,
            managedCopyCreatedAt: Date(timeIntervalSince1970: 1_880_000_008)
        ))
    }
    #expect((try await fixture.store.load()).revision == fixture.request.expectedCatalogRevision)
    let locations = try await fixture.store.listImageLocations(for: fixture.request.imageID)
    #expect(locations.storageMode == .referenced)
    #expect(locations.locations.map(\.id) == [fixture.request.referencedLocationID])
    #expect((try await fixture.store.catalogMetadataSnapshot()).profiles.isEmpty)
}

@Test("a symbolic-link migration backup is rejected before schema mutation")
func symbolicLinkMigrationBackupIsRejected() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    try createExactCatalogSchemaTwo(
        at: databaseURL,
        catalog: ImageCatalog(revision: 3, images: [catalogTestImage()])
    )
    let targetURL = root.appendingPathComponent("untrusted-backup-target")
    let sentinel = Data("do-not-overwrite".utf8)
    try sentinel.write(to: targetURL)
    try FileManager.default.createSymbolicLink(
        at: preMigrationBackupURL(for: databaseURL, fromVersion: 2),
        withDestinationURL: targetURL
    )

    let store = CatalogStore(catalogURL: databaseURL)
    await expectCatalogCorrupt { _ = try await store.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version") == 2)
    #expect(try Data(contentsOf: targetURL) == sentinel)
}

@Test("schema 3 reconciles duplicate content without losing managed locations")
func catalogSchemaThreeDuplicateReconciliation() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let first = catalogTestImage()
    let second = catalogTestImage(
        id: UUID(uuidString: "2DA14B02-E6D6-45E4-B580-16187C1566B4")!,
        storedFilename: "duplicate.iso"
    )
    try createExactCatalogSchemaTwo(
        at: databaseURL,
        catalog: ImageCatalog(revision: 8, images: [first, second])
    )

    let store = CatalogStore(catalogURL: databaseURL)
    let migrated = try await store.load()
    #expect(migrated.revision == 8)
    #expect(migrated.images == [first])
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "SELECT count(*) FROM canonical_image") == 1)
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "SELECT count(*) FROM image_location") == 2)
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "SELECT count(*) FROM image_observation") == 2)

    let locations = try await store.listImageLocations(for: first.id)
    #expect(locations.revision == 8)
    #expect(locations.storageMode == .managed)
    #expect(locations.locations.map(\.id) == [first.id, second.id])
    #expect(locations.locations.map(\.storedFilename) == [first.storedFilename, second.storedFilename])
    #expect(locations.locations.map(\.isPrimary) == [true, false])
}

@Test("image locations attach and detach transactionally without changing legacy image projection")
func imageLocationAttachDetachContract() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let externalFile = root.appendingPathComponent("user-owned.iso")
    try Data("user-owned".utf8).write(to: externalFile)
    let store = CatalogStore(catalogURL: databaseURL)
    let image = catalogTestImage()
    try await store.save(ImageCatalog(revision: 1, images: [image]))

    let bookmark = Data("opaque-security-scoped-bookmark".utf8)
    let referenced = PXECore.ImageLocation(
        canonicalImageID: image.id,
        ownership: .referenced,
        bookmarkData: bookmark,
        volumeIdentifierHint: "External Media",
        createdAt: Date(timeIntervalSince1970: 1_700_000_100)
    )
    let attached = try await store.attachImageLocation(referenced, expectedRevision: 1)
    #expect(attached.revision == 2)
    #expect(attached.storageMode == .hybrid)
    #expect(attached.locations.map(\.id) == [image.id, referenced.id])
    #expect(try await store.load() == ImageCatalog(revision: 2, images: [image]))

    let stale = PXECore.ImageLocation(
        canonicalImageID: image.id,
        ownership: .managed,
        storedFilename: "stale.iso"
    )
    await #expect(throws: ServiceError.self) {
        _ = try await store.attachImageLocation(stale, expectedRevision: 1)
    }
    #expect(try await store.listImageLocations(for: image.id) == attached)
    await #expect(throws: ServiceError.self) {
        try await store.save(ImageCatalog(revision: 2, images: []))
    }
    #expect(try await store.listImageLocations(for: image.id) == attached)

    let detached = try await store.detachImageLocation(
        id: referenced.id,
        from: image.id,
        expectedRevision: 2
    )
    #expect(detached.revision == 3)
    #expect(detached.storageMode == .managed)
    #expect(detached.locations.map(\.id) == [image.id])
    #expect(FileManager.default.fileExists(atPath: externalFile.path))

    await #expect(throws: ServiceError.self) {
        _ = try await store.detachImageLocation(id: image.id, from: image.id, expectedRevision: 3)
    }
    #expect(try await store.listImageLocations(for: image.id) == detached)
}

@Test("a selected managed primary survives a later legacy catalog save")
func imageLocationPrimarySurvivesCatalogSave() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let image = catalogTestImage()
    let secondary = catalogTestImage(
        id: UUID(uuidString: "110B3A0C-9B1C-483F-BD34-85082BDF87A9")!,
        storedFilename: "alternate-managed.iso",
        sha256: image.sha256 ?? ""
    )
    try createExactCatalogSchemaTwo(
        at: databaseURL,
        catalog: ImageCatalog(revision: 1, images: [image, secondary])
    )
    let store = CatalogStore(catalogURL: databaseURL)
    _ = try await store.load()
    let selected = try await store.setPrimaryImageLocation(
        id: secondary.id,
        for: image.id,
        expectedRevision: 1
    )
    #expect(selected.revision == 2)
    #expect(selected.locations.map(\.id) == [secondary.id, image.id])

    var projected = try await store.load()
    #expect(projected.revision == 2)
    #expect(projected.images[0].storedFilename == secondary.storedFilename)
    projected.revision = 3
    projected.images[0].statusMessage = "Legacy projection updated."
    try await store.save(projected)

    let reopened = try await CatalogStore(catalogURL: databaseURL).listImageLocations(for: image.id)
    #expect(reopened.revision == 3)
    #expect(reopened.locations.map(\.id) == [secondary.id, image.id])
    #expect(reopened.locations.filter(\.isPrimary).first?.storedFilename == secondary.storedFilename)
}

@Test("managed primary selection verifies current canonical bytes before committing")
func managedPrimarySelectionVerifiesCurrentBytes() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let libraryRoot = root.appendingPathComponent("Library", isDirectory: true)
    let library = try ManagedLibrary(root: libraryRoot, mounter: nil)
    let canonicalBytes = Data((0..<1_024).map { UInt8(truncatingIfNeeded: $0 &* 13) })
    let digest = SHA256.hash(data: canonicalBytes)
        .map { String(format: "%02x", $0) }
        .joined()
    let primary = catalogTestImage(sha256: digest)
    let secondary = catalogTestImage(
        id: UUID(uuidString: "E0121974-AE4B-44B3-A0AA-788544B92183")!,
        storedFilename: "alternate-managed.iso",
        sha256: digest
    )
    let databaseURL = libraryRoot.appendingPathComponent("catalog.sqlite3")
    try createExactCatalogSchemaTwo(
        at: databaseURL,
        catalog: ImageCatalog(revision: 1, images: [primary, secondary])
    )
    let primaryURL = libraryRoot.appendingPathComponent(
        "Images/\(try #require(primary.storedFilename))"
    )
    let secondaryURL = libraryRoot.appendingPathComponent(
        "Images/\(try #require(secondary.storedFilename))"
    )
    try canonicalBytes.write(to: primaryURL)
    var tampered = canonicalBytes
    tampered[tampered.startIndex] ^= 0xFF
    try tampered.write(to: secondaryURL)

    await #expect(throws: ServiceError.importFailed(
        "The managed primary copy SHA-256 does not match the canonical image."
    )) {
        _ = try await library.setPrimaryImageLocation(.init(
            imageID: primary.id,
            locationID: secondary.id,
            expectedRevision: 1
        ))
    }
    var unchanged = try await CatalogStore(catalogURL: databaseURL)
        .listImageLocations(for: primary.id)
    #expect(unchanged.revision == 1)
    #expect(unchanged.locations.first?.id == primary.id)

    try canonicalBytes.write(to: secondaryURL)
    let selected = try await library.setPrimaryImageLocation(.init(
        imageID: primary.id,
        locationID: secondary.id,
        expectedRevision: 1
    ))
    #expect(selected.revision == 2)
    #expect(selected.locations.first?.id == secondary.id)
    unchanged = try await CatalogStore(catalogURL: databaseURL)
        .listImageLocations(for: primary.id)
    #expect(unchanged.locations.first?.id == secondary.id)
}

@Test("a location ID collision cannot reassign another image's location")
func imageLocationIDCannotMoveAcrossCanonicalImages() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let store = CatalogStore(catalogURL: databaseURL)
    let first = catalogTestImage()
    let second = catalogTestImage(
        id: UUID(uuidString: "C5EF86D3-4B30-4E32-A61A-99A5F91673B2")!,
        storedFilename: "second.iso",
        sha256: String(repeating: "b", count: 64)
    )
    try await store.save(ImageCatalog(revision: 1, images: [first]))
    let collidingReference = PXECore.ImageLocation(
        id: second.id,
        canonicalImageID: first.id,
        ownership: .referenced,
        bookmarkData: Data("collision-bookmark".utf8)
    )
    _ = try await store.attachImageLocation(collidingReference, expectedRevision: 1)

    await expectCatalogCorrupt {
        try await store.save(ImageCatalog(revision: 3, images: [first, second]))
    }
    #expect(try await store.load() == ImageCatalog(revision: 2, images: [first]))
    let listing = try await store.listImageLocations(for: first.id)
    #expect(listing.locations.contains { $0.id == second.id && $0.ownership == .referenced })
}

@Test("concurrent first writers cannot both overwrite the initial catalog")
func concurrentInitialCatalogWritersSerializeRevisionTruth() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let first = ImageCatalog(revision: 1, images: [catalogTestImage()])
    let second = ImageCatalog(revision: 1, images: [catalogTestImage(
        id: UUID(uuidString: "3D73E669-4B4A-408E-89FD-B0451101D4C2")!,
        storedFilename: "concurrent.iso",
        sha256: String(repeating: "c", count: 64)
    )])

    let outcomes = await withTaskGroup(of: Bool.self, returning: [Bool].self) { group in
        group.addTask {
            do {
                try await CatalogStore(catalogURL: databaseURL).save(first)
                return true
            } catch {
                return false
            }
        }
        group.addTask {
            do {
                try await CatalogStore(catalogURL: databaseURL).save(second)
                return true
            } catch {
                return false
            }
        }
        var values: [Bool] = []
        for await value in group { values.append(value) }
        return values
    }
    #expect(outcomes.filter { $0 }.count == 1)
    let committed = try await CatalogStore(catalogURL: databaseURL).load()
    #expect(committed == first || committed == second)
}

@Test("image-location conflicts and malformed ownership shapes fail closed")
func imageLocationConflictsFailClosed() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let store = CatalogStore(catalogURL: databaseURL)
    let image = catalogTestImage()
    try await store.save(ImageCatalog(revision: 1, images: [image]))

    let conflict = PXECore.ImageLocation(
        canonicalImageID: image.id,
        ownership: .managed,
        storedFilename: image.storedFilename
    )
    await #expect(throws: ServiceError.self) {
        _ = try await store.attachImageLocation(conflict, expectedRevision: 1)
    }
    #expect(try await store.listImageLocations(for: image.id).revision == 1)

    let malformed = PXECore.ImageLocation(
        canonicalImageID: image.id,
        ownership: .referenced,
        storedFilename: "must-not-be-managed.iso",
        bookmarkData: Data("bookmark".utf8)
    )
    await #expect(throws: ImageLocationContractError.self) {
        _ = try await store.attachImageLocation(malformed, expectedRevision: 1)
    }
    #expect(try await store.listImageLocations(for: image.id).locations.count == 1)

    let hybrid = PXECore.ImageLocation(
        canonicalImageID: image.id,
        ownership: .legacyHybrid,
        storedFilename: "unsupported-hybrid.iso",
        bookmarkData: Data("hybrid-bookmark".utf8)
    )
    await #expect(throws: ServiceError.self) {
        _ = try await store.attachImageLocation(hybrid, expectedRevision: 1)
    }
    #expect(try await store.listImageLocations(for: image.id).revision == 1)

    try SQLiteCatalogProbe.execute(
        at: databaseURL,
        sql: "UPDATE image_location SET stored_filename = NULL WHERE is_primary = 1"
    )
    await expectCatalogCorrupt { _ = try await store.load() }
}

@Test("legacy JSON catalog migrates once without discarding its backup")
func legacyJSONCatalogMigration() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let legacyURL = root.appendingPathComponent("catalog.json")
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 12, images: [catalogTestImage()])
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    try encoder.encode(expected).write(to: legacyURL, options: .atomic)

    let store = CatalogStore(catalogURL: databaseURL)
    #expect(try await store.load() == expected)
    #expect(FileManager.default.fileExists(atPath: databaseURL.path))
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("catalog.json.migrated-backup").path))
    #expect(!FileManager.default.fileExists(atPath: legacyURL.path))

    // A later write/read uses SQLite, not the archived snapshot.
    var updated = expected
    updated.revision = 13
    try await store.save(updated)
    #expect(try await store.load() == updated)
}

@Test("corrupt legacy JSON is not hidden behind a new empty database")
func corruptLegacyCatalogDoesNotCreateSQLite() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let legacyURL = root.appendingPathComponent("catalog.json")
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    try Data("not-json".utf8).write(to: legacyURL)
    let store = CatalogStore(catalogURL: databaseURL)

    await expectCatalogCorrupt { _ = try await store.load() }
    #expect(!FileManager.default.fileExists(atPath: databaseURL.path))
    #expect(try Data(contentsOf: legacyURL) == Data("not-json".utf8))
}

@Test("invalid SQLite bytes and unsupported schema versions are rejected")
func corruptAndFutureSQLiteCatalogsAreRejected() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }

    let corruptURL = root.appendingPathComponent("corrupt.sqlite3")
    try Data("not-a-sqlite-database".utf8).write(to: corruptURL)
    let corruptStore = CatalogStore(catalogURL: corruptURL)
    await expectCatalogCorrupt { _ = try await corruptStore.load() }

    let futureURL = root.appendingPathComponent("future.sqlite3")
    try SQLiteCatalogProbe.execute(at: futureURL, sql: "PRAGMA user_version = 99")
    let futureStore = CatalogStore(catalogURL: futureURL)
    await expectCatalogCorrupt { _ = try await futureStore.load() }
    #expect(try SQLiteCatalogProbe.int(at: futureURL, sql: "PRAGMA user_version") == 99)
}

@Test("tampered normalized SQLite rows are reported as catalog corruption")
func tamperedNormalizedSQLiteRowIsRejected() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let store = CatalogStore(catalogURL: databaseURL)
    try await store.save(ImageCatalog(revision: 1, images: [catalogTestImage()]))

    try SQLiteCatalogProbe.execute(
        at: databaseURL,
        sql: "UPDATE canonical_image SET os_family = 'tampered'"
    )
    await expectCatalogCorrupt { _ = try await store.load() }
}

@Test("missing normalized metadata and primary locations fail closed")
func missingNormalizedAuthoritativeRowsAreRejected() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }

    let metadataURL = root.appendingPathComponent("metadata.sqlite3")
    let metadataStore = CatalogStore(catalogURL: metadataURL)
    try await metadataStore.save(ImageCatalog(revision: 1, images: [catalogTestImage()]))
    try SQLiteCatalogProbe.execute(at: metadataURL, sql: "DELETE FROM catalog_metadata")
    await expectCatalogCorrupt { _ = try await metadataStore.load() }
    #expect(try SQLiteCatalogProbe.int(at: metadataURL, sql: "SELECT count(*) FROM canonical_image") == 1)

    let locationURL = root.appendingPathComponent("location.sqlite3")
    let locationStore = CatalogStore(catalogURL: locationURL)
    try await locationStore.save(ImageCatalog(revision: 2, images: [catalogTestImage()]))
    try SQLiteCatalogProbe.execute(at: locationURL, sql: "UPDATE image_location SET is_primary = 0")
    await expectCatalogCorrupt { _ = try await locationStore.load() }
    #expect(try SQLiteCatalogProbe.int(at: locationURL, sql: "SELECT count(*) FROM canonical_image") == 1)
}

@Test("a mid-stream normalized read failure cannot become a destructive partial snapshot")
func normalizedReadFailureDoesNotReturnPartialCatalog() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let expected = ImageCatalog(revision: 9, images: [
        catalogTestImage(),
        catalogTestImage(
            id: UUID(uuidString: "2DA14B02-E6D6-45E4-B580-16187C1566B4")!,
            storedFilename: "second.iso",
            sha256: String(repeating: "b", count: 64)
        ),
    ])
    let writer = CatalogStore(catalogURL: databaseURL)
    try await writer.save(expected)

    let failingReader = CatalogStore(catalogURL: databaseURL, failCatalogReadAfterRows: 1)
    await expectCatalogCorrupt { _ = try await failingReader.load() }
    #expect(try SQLiteCatalogProbe.int(at: databaseURL, sql: "SELECT count(*) FROM canonical_image") == 2)
    #expect(try await writer.load() == expected)
}

@Test("catalog record bounds reject pathological fan-out without changing committed state")
func catalogRecordBoundsPreserveCommittedState() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let store = CatalogStore(catalogURL: databaseURL)
    let committed = ImageCatalog(revision: 41, images: [catalogTestImage()])
    try await store.save(committed)

    var oversizedImage = catalogTestImage()
    oversizedImage.classification.requiredRelativePaths = (0...4_096).map { "assets/\($0)" }
    let oversized = ImageCatalog(revision: 42, images: [oversizedImage])
    await #expect(throws: ServiceError.self) { try await store.save(oversized) }
    #expect(try await store.load() == committed)
}

@Test("a rejected document schema leaves the last committed catalog intact")
func rejectedCatalogSavePreservesCommittedState() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let store = CatalogStore(catalogURL: databaseURL)
    let committed = ImageCatalog(revision: 41, images: [catalogTestImage()])
    try await store.save(committed)

    let unsupported = ImageCatalog(schemaVersion: 999, revision: 42, images: [])
    await expectCatalogCorrupt { try await store.save(unsupported) }
    #expect(try await store.load() == committed)
}

@Test("an empty catalog snapshot remains a read-only operation")
func emptyCatalogLoadDoesNotCreateDatabase() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let store = CatalogStore(catalogURL: databaseURL)

    #expect(try await store.load() == ImageCatalog())
    #expect(!FileManager.default.fileExists(atPath: databaseURL.path))
}

@Test("managed library stores ISO bytes as files and metadata in SQLite")
func managedLibraryKeepsISOBytesOutOfDatabase() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let sourceURL = root.appendingPathComponent("custom-linux.iso")
    let payload = Data(repeating: 0xA5, count: 1_024 * 1_024)
    try payload.write(to: sourceURL)
    let libraryRoot = root.appendingPathComponent("Library", isDirectory: true)
    let library = try ManagedLibrary(root: libraryRoot, mounter: nil)

    let image = try await library.importISO(
        from: sourceURL,
        options: ImportOptions(inspectMountedContents: false, minimumFreeSpaceReserve: 0)
    )
    let storedISO = libraryRoot.appendingPathComponent(
        "Images/\(try #require(image.storedFilename))"
    )
    let databaseURL = libraryRoot.appendingPathComponent("catalog.sqlite3")
    #expect(try Data(contentsOf: storedISO) == payload)
    #expect(FileManager.default.fileExists(atPath: databaseURL.path))
    #expect(!FileManager.default.fileExists(atPath: libraryRoot.appendingPathComponent("catalog.json").path))
    let databaseSize = try databaseURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? .max
    #expect(databaseSize < payload.count / 2)
}

@Test("every normalized metadata family round-trips through a reopened catalog")
func normalizedMetadataFamiliesRoundTripAcrossReopen() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let image = catalogTestImage()
    let store = CatalogStore(catalogURL: databaseURL)
    try await store.save(ImageCatalog(revision: 1, images: [image]))
    for profile in try await store.catalogMetadataSnapshot().profiles {
        _ = try await store.applyCatalogMetadataMutation(.removeProfile(.init(
            id: profile.id,
            expectedRevision: profile.revision
        )))
    }

    let createdAt = Date(timeIntervalSince1970: 1_800_000_000)
    let provider = PXECore.CatalogProvider(
        id: "org.pxestudio.provider.ubuntu",
        name: "Ubuntu release catalog",
        kind: .downloadCatalog,
        manifestURL: URL(string: "https://example.invalid/ubuntu/catalog.json")!,
        manifestSHA256: String(repeating: "a", count: 64),
        trustState: .verified,
        createdAt: createdAt,
        updatedAt: createdAt
    )
    let recipe = PXECore.CatalogRecipe(
        id: "org.pxestudio.recipe.ubuntu",
        version: "1.0.0",
        displayName: "Ubuntu LTS",
        providerID: provider.id,
        family: .ubuntu,
        releaseConstraint: "24.04.x",
        architecture: .x86_64,
        strategy: .linuxKernel,
        secureBootPolicy: .supported,
        provenanceURL: URL(string: "https://example.invalid/ubuntu/recipe.json")!,
        manifestSHA256: String(repeating: "b", count: 64),
        trustState: .verified,
        installedAt: createdAt,
        updatedAt: createdAt
    )
    let profile = PXECore.BootProfile(
        id: UUID(uuidString: "14F7908F-3387-4C2A-A9F6-58540DF63B13")!,
        name: "Ubuntu default",
        imageID: image.id,
        isEnabled: false,
        isDefault: false,
        allowedFirmware: [.legacyBIOS, .uefiX64],
        kernelArguments: ["ip=dhcp", "boot=casper"],
        customScript: "set mirror https://example.invalid/ubuntu",
        createdAt: createdAt,
        updatedAt: createdAt
    )
    let session = PXECore.ClientSession(
        id: UUID(uuidString: "488CF4F6-B272-451F-83D1-2EC0664A753B")!,
        client: PXECore.ClientIdentity(
            macAddress: try PXECore.MACAddress("02:00:00:00:00:01"),
            ipAddress: try PXECore.IPv4Address("192.0.2.42"),
            hostName: "lab-client",
            architecture: .x86_64,
            firmware: .uefiX64,
            vendor: "QEMU"
        ),
        startedAt: createdAt,
        endedAt: createdAt.addingTimeInterval(3),
        stage: .completed,
        imageID: image.id,
        profileID: profile.id,
        bytesTransferred: 4_096,
        events: [
            .init(
                id: UUID(uuidString: "A6602089-3685-46CB-9D71-EFF0D29CD3A1")!,
                sequence: 1,
                timestamp: createdAt,
                stage: .discovered,
                message: "Client discovered"
            ),
            .init(
                id: UUID(uuidString: "DD94AC49-85DD-41C1-9071-BE7C839F02E1")!,
                sequence: UInt64.max,
                timestamp: createdAt.addingTimeInterval(3),
                stage: .completed,
                message: "Installer started"
            ),
        ]
    )
    let operation = PXECore.CatalogOperation(
        id: UUID(uuidString: "8311C036-A115-4D85-B34A-3832E7D4F55B")!,
        kind: .verifyCompatibility,
        phase: .complete,
        imageID: image.id,
        requestedAt: createdAt,
        updatedAt: createdAt.addingTimeInterval(2),
        completedAt: createdAt.addingTimeInterval(2),
        progressCompleted: 1,
        progressTotal: 1,
        message: "Virtual boot passed"
    )
    let evidence = PXECore.CompatibilityEvidence(
        id: UUID(uuidString: "50F2139C-F9A1-401E-8F99-38D11FD9A858")!,
        imageID: image.id,
        recipeID: recipe.id,
        providerID: provider.id,
        kind: .virtualBoot,
        state: .passed,
        artifactRelativePath: "Evidence/ubuntu/qemu.log",
        artifactSHA256: String(repeating: "c", count: 64),
        capturedAt: createdAt,
        expiresAt: createdAt.addingTimeInterval(86_400),
        notes: "UEFI boot reached the installer."
    )
    let rootCategory = PXECore.ImageCategory(
        id: UUID(uuidString: "EB078918-7869-42B0-AFB1-72047A4A57E7")!,
        name: "Linux",
        createdAt: createdAt,
        updatedAt: createdAt
    )
    let childCategory = PXECore.ImageCategory(
        id: UUID(uuidString: "04DB5760-9917-4084-B6F9-2F18A100E7D1")!,
        parentID: rootCategory.id,
        name: "Ubuntu",
        sortOrder: 1,
        createdAt: createdAt,
        updatedAt: createdAt
    )
    let tag = PXECore.ImageTag(
        id: UUID(uuidString: "90279B77-535E-440A-8569-F60376BE676F")!,
        name: "lab-ready",
        createdAt: createdAt,
        updatedAt: createdAt
    )

    for mutation in [
        PXECore.CatalogMetadataMutation.upsertProvider(provider),
        .upsertRecipe(recipe),
        .upsertProfile(profile),
        .upsertSession(session),
        .upsertOperation(operation),
        .upsertEvidence(evidence),
        .upsertCategory(rootCategory),
        .upsertCategory(childCategory),
        .upsertTag(tag),
        .setImageCategories(imageID: image.id, categoryIDs: [childCategory.id]),
        .setImageTags(imageID: image.id, tagIDs: [tag.id]),
    ] {
        _ = try await store.applyCatalogMetadataMutation(mutation)
    }

    let first = try await store.catalogMetadataSnapshot()
    #expect(first.operations == [operation])
    #expect(first.profiles == [profile])
    #expect(first.sessions == [session])
    #expect(first.recipes == [recipe])
    #expect(first.providers == [provider])
    #expect(first.evidence == [evidence])
    #expect(Set(first.categories) == [rootCategory, childCategory])
    #expect(first.tags == [tag])
    #expect(first.categoryMemberships.map(\.categoryID) == [childCategory.id])
    #expect(first.tagMemberships.map(\.tagID) == [tag.id])

    let reopened = CatalogStore(catalogURL: databaseURL)
    #expect(try await reopened.catalogMetadataSnapshot() == first)
}

@Test("metadata mutations enforce references, default uniqueness, cycles, and transactional rollback")
func normalizedMetadataMutationContractsAreTransactional() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let image = catalogTestImage()
    let store = CatalogStore(catalogURL: databaseURL)
    try await store.save(ImageCatalog(revision: 1, images: [image]))
    for profile in try await store.catalogMetadataSnapshot().profiles {
        _ = try await store.applyCatalogMetadataMutation(.removeProfile(.init(
            id: profile.id,
            expectedRevision: profile.revision
        )))
    }
    let timestamp = Date(timeIntervalSince1970: 1_800_000_100)
    let first = PXECore.BootProfile(
        name: "First",
        imageID: image.id,
        isDefault: true,
        createdAt: timestamp,
        updatedAt: timestamp
    )
    let second = PXECore.BootProfile(
        name: "Second",
        imageID: image.id,
        isDefault: true,
        createdAt: timestamp,
        updatedAt: timestamp.addingTimeInterval(1)
    )
    _ = try await store.applyCatalogMetadataMutation(.upsertProfile(first))
    _ = try await store.applyCatalogMetadataMutation(.upsertProfile(second))
    let profiles = try await store.catalogMetadataSnapshot().profiles
    #expect(profiles.filter(\.isDefault).map(\.id) == [second.id])
    #expect(profiles.first(where: { $0.id == first.id })?.isDefault == false)

    let rootCategory = PXECore.ImageCategory(name: "Root", createdAt: timestamp, updatedAt: timestamp)
    let childCategory = PXECore.ImageCategory(
        parentID: rootCategory.id,
        name: "Child",
        createdAt: timestamp,
        updatedAt: timestamp
    )
    _ = try await store.applyCatalogMetadataMutation(.upsertCategory(rootCategory))
    _ = try await store.applyCatalogMetadataMutation(.upsertCategory(childCategory))
    var cyclicRoot = rootCategory
    cyclicRoot.parentID = childCategory.id
    await #expect(throws: ServiceError.self) {
        _ = try await store.applyCatalogMetadataMutation(.upsertCategory(cyclicRoot))
    }

    let invalidProfile = PXECore.BootProfile(name: "Missing image", imageID: UUID())
    await #expect(throws: ServiceError.self) {
        _ = try await store.applyCatalogMetadataMutation(.upsertProfile(invalidProfile))
    }
    let afterFailures = try await CatalogStore(catalogURL: databaseURL).catalogMetadataSnapshot()
    #expect(afterFailures.profiles.count == 2)
    #expect(afterFailures.categories.first(where: { $0.id == rootCategory.id })?.parentID == nil)
}

@Suite("Windows driver delivery at profile save")
struct WindowsDriverProfileSaveTests {
    enum ProfileSelection: CaseIterable, Sendable {
        case supported, disabled, inventoryOnly, missingBootBuild, olderWinPE, windows10
        case localSource, mismatchedInventory, changedAfterReview, invalidMedia
    }

    @Test("the catalog rechecks enabled package delivery before replacing a default",
          arguments: ProfileSelection.allCases)
    func selectedPackageAtSave(_ selection: ProfileSelection) async throws {
        let root = try makeCatalogTestDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("catalog.sqlite3")
        let store = CatalogStore(catalogURL: url)
        var facts = WindowsMediaMetadata(
            qualificationID: "driver-save-fixture", build: 26_300, servicingBuild: 9_457,
            language: "en-US", bootIndex: 2, editions: ["Windows 11 Enterprise"], bootBuild: 26_100
        )
        switch selection {
        case .disabled, .inventoryOnly, .missingBootBuild: facts.bootBuild = nil
        case .olderWinPE: facts.bootBuild = 22_621
        case .windows10: facts.build = 19_045
        default: break
        }
        let imageID = UUID()
        let image = ManagedBootImage(
            id: imageID, originalFilename: "fixture.iso", storedFilename: "\(imageID.uuidString).iso",
            byteCount: 1_024, sha256: String(repeating: "a", count: 64), importedAt: Date(),
            classification: ISOClassification(
                family: selection == .windows10 ? .windows10 : .windows11, displayName: "Fixture Windows",
                architecture: .x86_64, supportedFirmware: [.uefiX64], windowsMedia: facts
            ), state: .ready
        )
        try await store.save(ImageCatalog(revision: 1, images: [image]))
        let original = BootProfile(
            name: "Existing default", imageID: imageID, isDefault: true, allowedFirmware: [.uefiX64]
        )
        _ = try await store.applyCatalogMetadataMutation(.upsertProfile(original))
        let source = UUID()
        let payload = WindowsDriverDeliveryReference(sourceID: source, manifest: .init(
            kind: .metadata, relativePath: try ManagedRelativePath("DriverPayloads/\(source.uuidString)/manifest.json"),
            byteCount: 128, sha256: String(repeating: "d", count: 64)
        ))
        let enabled = selection != .disabled
        let profile = BootProfile(
            name: "Review package", imageID: imageID, isEnabled: enabled, isDefault: enabled,
            allowedFirmware: [.uefiX64], windowsSMBMode: selection == .localSource ? .notRequired : .authenticatedSession,
            customization: .init(
                driverSourceID: selection == .mismatchedInventory ? UUID() : source,
                windowsDriverPayload: selection == .inventoryOnly ? nil : payload
            )
        )
        if selection == .changedAfterReview {
            var changed = try await store.load()
            changed.revision += 1
            changed.images[0].classification.windowsMedia?.bootBuild = nil
            try await store.save(changed)
        }
        let before = try await store.catalogMetadataSnapshot().profiles
        let revision = try await store.load().revision
        if selection == .invalidMedia {
            // The executing version still looks suitable, but the catalog
            // reader rejects an empty edition list. A write must agree.
            facts.editions = []
            let bytes = try JSONEncoder().encode(facts).map { String(format: "%02x", $0) }.joined()
            try SQLiteCatalogProbe.execute(
                at: url, sql: "UPDATE canonical_image SET windows_media_json = X'\(bytes)' WHERE id = '\(imageID.uuidString)'"
            )
            await #expect(throws: ServiceError.self) { _ = try await store.load() }
        }
        switch selection {
        case .supported, .disabled, .inventoryOnly:
            _ = try await store.applyCatalogMetadataMutation(.upsertProfile(profile))
            let after = try await store.catalogMetadataSnapshot().profiles
            let saved = try #require(after.first { $0.id == profile.id })
            #expect(saved.isEnabled == enabled)
            #expect(saved.isDefault == enabled)
            #expect(saved.customization == profile.customization)
        default:
            await #expect(throws: ServiceError.self) {
                try await store.applyCatalogMetadataMutation(.upsertProfile(profile))
            }
            let reopened = CatalogStore(catalogURL: url)
            #expect(try await reopened.catalogMetadataSnapshot().profiles == before)
            let retained = try SQLiteCatalogProbe.int(at: url, sql: "SELECT revision FROM catalog_metadata")
            #expect(UInt64(retained) == revision)
        }
    }
}

@Test("boot profile CRUD, conflicts, defaults, and order survive reopen")
func persistentBootProfileContracts() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let image = catalogTestImage()
    let store = CatalogStore(catalogURL: databaseURL)
    try await store.save(ImageCatalog(revision: 1, images: [image]))

    let initial = try #require((try await store.catalogMetadataSnapshot()).profiles.first)
    var edited = initial
    edited.name = "Primary install"
    edited.timeoutSeconds = 17
    edited.allowedFirmware = [.uefiX64]
    edited.kernelArguments = ["ip=dhcp", "boot=casper", "quiet"]
    edited.windowsSMBMode = .notRequired
    edited.unattendedPayload = .windowsUnattend(PXECore.WindowsUnattendConfiguration(
        imageName: "Windows 11 IoT Enterprise LTSC 2024",
        localAccountUsername: "PXEAdmin",
        localAccountPassword: "",
        compatibilityOverrides: PXECore.WindowsCompatibilityOverrides(
            bypassTPMCheck: false,
            bypassSecureBootCheck: true,
            bypassRAMCheck: false,
            bypassStorageCheck: false,
            bypassCPUCheck: false,
            preventDeviceEncryption: true
        ),
        firstLogonCommands: []
    ))
    edited.customization = PXECore.BootInstallCustomizationProfile(
        displayName: "Primary install draft",
        notes: "Owner review required.",
        family: .ubuntu,
        release: "24.04",
        architecture: .x86_64,
        firmwareIntent: [.uefiX64],
        secureBootIntent: .unspecified,
        sourceMode: .managedCopy,
        observedFacts: [PXECore.BootMetadataFact(
            key: "partition.layout",
            value: "gpt",
            origin: .observed,
            source: "mounted-media-parser",
            parserVersion: "parser-1"
        )],
        blockedReasons: ["Q1 evidence is still open."]
    )
    edited.updatedAt = edited.updatedAt.addingTimeInterval(1)
    _ = try await store.applyCatalogMetadataMutation(.upsertProfile(edited))

    let afterEdit = try #require((try await store.catalogMetadataSnapshot()).profiles.first)
    #expect(afterEdit.name == "Primary install")
    #expect(afterEdit.timeoutSeconds == 17)
    #expect(afterEdit.allowedFirmware == [.uefiX64])
    #expect(afterEdit.kernelArguments == ["ip=dhcp", "boot=casper", "quiet"])
    #expect(afterEdit.windowsSMBMode == .notRequired)
    #expect(afterEdit.unattendedPayload == edited.unattendedPayload)
    #expect(afterEdit.customization?.displayName == "Primary install draft")
    #expect(afterEdit.customization?.observedFacts.first?.origin == .observed)
    #expect(afterEdit.revision == initial.revision + 1)
    await #expect(throws: ServiceError.self) {
        _ = try await store.applyCatalogMetadataMutation(.upsertProfile(edited))
    }

    let second = PXECore.BootProfile(
        name: "Recovery",
        imageID: image.id,
        isDefault: true,
        sortOrder: 1,
        timeoutSeconds: 5,
        allowedFirmware: [.legacyBIOS],
        kernelArguments: ["ip=dhcp", "boot=casper"]
    )
    _ = try await store.applyCatalogMetadataMutation(.upsertProfile(second))
    let beforeOrder = try await store.catalogMetadataSnapshot().profiles
    let currentSecond = try #require(beforeOrder.first(where: { $0.id == second.id }))
    let currentFirst = try #require(beforeOrder.first(where: { $0.id == initial.id }))
    #expect(currentSecond.isDefault)
    #expect(!currentFirst.isDefault)

    let order = PXECore.BootProfileOrder(entries: [currentSecond, currentFirst].map {
        .init(id: $0.id, expectedRevision: $0.revision)
    })
    _ = try await store.applyCatalogMetadataMutation(.reorderProfiles(order))
    let reordered = try await store.catalogMetadataSnapshot().profiles
    #expect(reordered.map(\.id) == [second.id, initial.id])
    #expect(reordered.map(\.sortOrder) == [0, 1])
    await #expect(throws: ServiceError.self) {
        _ = try await store.applyCatalogMetadataMutation(.reorderProfiles(order))
    }

    let persistedSecond = try #require(reordered.first(where: { $0.id == second.id }))
    let persistedFirst = try #require(reordered.first(where: { $0.id == initial.id }))
    await #expect(throws: ServiceError.self) {
        _ = try await store.applyCatalogMetadataMutation(.removeProfile(.init(
            id: second.id,
            expectedRevision: currentSecond.revision
        )))
    }
    _ = try await store.applyCatalogMetadataMutation(.removeProfile(.init(
        id: second.id,
        expectedRevision: persistedSecond.revision
    )))
    let reopened = try await CatalogStore(catalogURL: databaseURL).catalogMetadataSnapshot().profiles
    let survivor = try #require(reopened.first)
    #expect(reopened.count == 1)
    #expect(survivor.id == initial.id)
    #expect(survivor.sortOrder == 0)
    #expect(survivor.isDefault)
    #expect(survivor.customization?.notes == "Owner review required.")
    #expect(survivor.unattendedPayload == edited.unattendedPayload)
    // The survivor both moves to order zero and becomes the replacement default.
    #expect(survivor.revision == persistedFirst.revision + 2)
}

@Test("automated profiles require an OS-compatible active signed bundle at every mutation")
func automatedInstallProfileFoundationPersistsFailClosed() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let store = CatalogStore(catalogURL: databaseURL)

    let bundleData = Data("opaque-test-configuration-bundle".utf8)
    let bundlePath = try PXECore.ManagedRelativePath("automation/ubuntu/config.pxebundle")
    let bundleDescriptor = PXECore.RecipePackSupportAsset(
        relativePath: bundlePath,
        byteCount: Int64(bundleData.count),
        sha256: PXECore.RecipePackVerifier.sha256(bundleData)
    )
    var manifest = PXECore.RecipePackManifest.builtInCore
    manifest.supportAssets = [bundleDescriptor]
    let canonicalManifest = try PXECore.RecipePackCanonicalizer.encode(manifest)
    let manifestSHA256 = PXECore.RecipePackVerifier.sha256(canonicalManifest)
    let archive = PXECore.RecipePackArchive(
        canonicalManifest: canonicalManifest,
        manifestSHA256: manifestSHA256,
        signatureAlgorithm: .applicationBundleSeal,
        keyID: "application-bundle",
        signature: Data(),
        assets: [.init(relativePath: bundlePath, data: bundleData)]
    )
    let verifiedPack = try PXECore.RecipePackVerifier.verify(
        archive,
        trustStore: .init(),
        context: .init(
            appVersion: PXECore.SemanticVersion("0.1.0")!,
            bundledManifestDigests: [manifest.packID: manifestSHA256]
        )
    )
    _ = try await store.installRecipePack(
        verifiedPack,
        activateAfterInstall: true,
        expectedRevision: 0
    )

    var image = catalogTestImage()
    image.classification.recipePackID = manifest.packID
    image.classification.recipePackVersion = manifest.version.description
    image.classification.recipePackManifestSHA256 = manifestSHA256
    try await store.save(ImageCatalog(revision: 1, images: [image]))

    let reference = PXECore.AutomatedInstallConfigurationReference(
        adapter: .ubuntuAutoinstall,
        recipePack: .init(packID: manifest.packID, version: manifest.version),
        recipePackManifestSHA256: manifestSHA256,
        bundleAsset: bundleDescriptor
    )
    var draft = try #require((try await store.catalogMetadataSnapshot()).profiles.first)
    draft.isEnabled = false
    draft.isDefault = false
    draft.installMode = .automated
    draft.automatedInstall = reference
    draft.updatedAt = draft.updatedAt.addingTimeInterval(1)
    _ = try await store.applyCatalogMetadataMutation(.upsertProfile(draft))

    let persisted = try #require((try await CatalogStore(
        catalogURL: databaseURL
    ).catalogMetadataSnapshot()).profiles.first)
    #expect(persisted.installMode == .automated)
    #expect(persisted.automatedInstall == reference)
    #expect(!persisted.isEnabled)

    var enabled = persisted
    enabled.isEnabled = true
    enabled.isDefault = true
    enabled.updatedAt = enabled.updatedAt.addingTimeInterval(1)
    _ = try await store.applyCatalogMetadataMutation(.upsertProfile(enabled))
    let enabledPersisted = try #require(
        (try await store.catalogMetadataSnapshot()).profiles.first
    )
    #expect(enabledPersisted.isEnabled)
    #expect(enabledPersisted.isDefault)
    #expect(enabledPersisted.automatedInstall == reference)

    var wrongFamily = enabledPersisted
    wrongFamily.automatedInstall?.adapter = .windowsUnattend
    wrongFamily.updatedAt = wrongFamily.updatedAt.addingTimeInterval(1)
    await #expect(throws: ServiceError.self) {
        _ = try await store.applyCatalogMetadataMutation(.upsertProfile(wrongFamily))
    }

    var wrongDigest = enabledPersisted
    wrongDigest.automatedInstall?.bundleAsset.sha256 = String(repeating: "f", count: 64)
    wrongDigest.updatedAt = wrongDigest.updatedAt.addingTimeInterval(1)
    await #expect(throws: ServiceError.self) {
        _ = try await store.applyCatalogMetadataMutation(.upsertProfile(wrongDigest))
    }

    #expect(try await store.catalogMetadataSnapshot().profiles == [enabledPersisted])
}

@Test("enabled profiles reject non-publishable firmware without partial persistence")
func enabledProfilePublicationPolicyIsTransactional() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    var image = catalogTestImage()
    image.classification.supportedFirmware = [.uefiX64]
    let store = CatalogStore(catalogURL: databaseURL)
    try await store.save(ImageCatalog(revision: 1, images: [image]))

    let original = try #require((try await store.catalogMetadataSnapshot()).profiles.first)
    var invalid = original
    invalid.allowedFirmware = [.legacyBIOS]
    invalid.updatedAt = invalid.updatedAt.addingTimeInterval(1)
    await #expect(throws: ServiceError.self) {
        _ = try await store.applyCatalogMetadataMutation(.upsertProfile(invalid))
    }

    let retained = try #require((try await store.catalogMetadataSnapshot()).profiles.first)
    #expect(retained == original)
}

@Test("bulk category and tag mutations return ordered per-image outcomes and keep partial success")
func bulkImageMetadataPerTargetOutcomes() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let first = catalogTestImage()
    let second = catalogTestImage(
        id: UUID(uuidString: "E4C52C11-D9F7-4C45-86AF-A148628D0C78")!,
        sha256: String(repeating: "b", count: 64)
    )
    let store = CatalogStore(catalogURL: databaseURL)
    try await store.save(ImageCatalog(revision: 1, images: [first, second]))
    let category = PXECore.ImageCategory(name: "Gaming")
    let tag = PXECore.ImageTag(name: "Lab")
    _ = try await store.applyCatalogMetadataMutation(.upsertCategory(category))
    _ = try await store.applyCatalogMetadataMutation(.upsertTag(tag))
    let missing = UUID()
    let request = PXECore.ImageMetadataBulkRequest(
        imageIDs: [first.id, missing, second.id],
        categoryMode: .add,
        categoryIDs: [category.id],
        tagMode: .replace,
        tagIDs: [tag.id]
    )

    let result = try await store.applyImageMetadataBulk(request, commandID: UUID())
    try result.validate(for: request)
    #expect(result.outcomes.map(\.imageID) == request.imageIDs)
    #expect(result.outcomes.map(\.status) == [.succeeded, .failed, .succeeded])
    #expect(result.outcomes[1].message?.localizedCaseInsensitiveContains("does not exist") == true)

    let snapshot = try await store.catalogMetadataSnapshot()
    #expect(Set(snapshot.categoryMemberships.map(\.imageID)) == Set([first.id, second.id]))
    #expect(Set(snapshot.categoryMemberships.map(\.categoryID)) == Set([category.id]))
    #expect(Set(snapshot.tagMemberships.map(\.imageID)) == Set([first.id, second.id]))
    #expect(Set(snapshot.tagMemberships.map(\.tagID)) == Set([tag.id]))
}

@Test("metadata pages are ordered, revision pinned, and bounded")
func normalizedMetadataPaginationContract() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let image = catalogTestImage()
    let store = CatalogStore(catalogURL: databaseURL)
    try await store.save(ImageCatalog(revision: 1, images: [image]))
    for profile in try await store.catalogMetadataSnapshot().profiles {
        _ = try await store.applyCatalogMetadataMutation(.removeProfile(.init(
            id: profile.id,
            expectedRevision: profile.revision
        )))
    }

    let timestamp = Date(timeIntervalSince1970: 1_800_000_150)
    for index in (0..<10).reversed() {
        let profile = PXECore.BootProfile(
            name: String(format: "Profile %02d", index),
            imageID: image.id,
            createdAt: timestamp,
            updatedAt: timestamp
        )
        let receipt = try await store.applyCatalogMetadataMutation(.upsertProfile(profile))
        #expect(receipt.kind == .profiles)
        #expect(receipt.recordIdentifier == profile.id.uuidString)
        #expect(receipt.action == .upsert)
    }

    var cursor: PXECore.CatalogMetadataCursor?
    var names: [String] = []
    var pageRevisions: Set<UInt64> = []
    repeat {
        let page = try await store.catalogMetadataPage(.init(
            kind: .profiles,
            limit: 4,
            cursor: cursor
        ))
        guard case .profiles(let profiles) = page.values else {
            Issue.record("Expected a boot profile page")
            return
        }
        #expect(profiles.count <= 4)
        names.append(contentsOf: profiles.map(\.name))
        pageRevisions.insert(page.revision)
        cursor = page.nextCursor
    } while cursor != nil

    #expect(names == (0..<10).map { String(format: "Profile %02d", $0) })
    #expect(pageRevisions.count == 1)

    let firstPage = try await store.catalogMetadataPage(.init(kind: .profiles, limit: 4))
    let staleCursor = try #require(firstPage.nextCursor)
    let added = PXECore.BootProfile(
        name: "Profile 10",
        imageID: image.id,
        createdAt: timestamp,
        updatedAt: timestamp
    )
    _ = try await store.applyCatalogMetadataMutation(.upsertProfile(added))
    await #expect(throws: ServiceError.self) {
        _ = try await store.catalogMetadataPage(.init(
            kind: .profiles,
            limit: 4,
            cursor: staleCursor
        ))
    }
}

@Test("Stop sees an open session beyond the 256 most recent catalog records")
func unendedClientSessionOutsideHistory() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let store = CatalogStore(catalogURL: databaseURL)
    #expect(try await store.hasUnendedClientSessions() == false)
    #expect(!FileManager.default.fileExists(atPath: databaseURL.path))

    try await store.save(ImageCatalog(revision: 1))
    try SQLiteCatalogProbe.execute(at: databaseURL, sql: """
        WITH RECURSIVE rows(n) AS (VALUES(0) UNION ALL SELECT n + 1 FROM rows WHERE n < 256)
        INSERT INTO client_session(id, mac_address, architecture, started_at, ended_at, stage, bytes_transferred)
        SELECT printf('00000000-0000-4000-8000-%012d', n),
               printf('02:00:00:00:%02X:%02X', n / 256, n % 256),
               'x86_64', 1000 + n, CASE WHEN n > 0 THEN 1001 + n END, 'discovered', 0
        FROM rows
        """)
    let page = try await store.recentClientSessions(limit: 256)
    #expect(page.count == 256)
    #expect(page.allSatisfy { $0.endedAt != nil })
    #expect(try await store.hasUnendedClientSessions())
    #expect(try SQLiteCatalogProbe.int(at: databaseURL,
        sql: "SELECT count(*) FROM client_session WHERE ended_at IS NULL") == 1)

    try SQLiteCatalogProbe.execute(at: databaseURL, sql: "UPDATE client_session SET ended_at = 1001 WHERE ended_at IS NULL")
    #expect(try await store.hasUnendedClientSessions() == false)
    #expect(try await store.recentClientSessions(limit: 256) == page)
    let tooSmall = CatalogStore(catalogURL: databaseURL, metadataRecordLimit: 256)
    await #expect(throws: ServiceError.self) { try await tooSmall.hasUnendedClientSessions() }
}

@Test("session events use a separate scoped metadata page")
func normalizedSessionEventPaginationContract() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let image = catalogTestImage()
    let store = CatalogStore(catalogURL: databaseURL)
    try await store.save(ImageCatalog(revision: 1, images: [image]))
    let timestamp = Date(timeIntervalSince1970: 1_800_000_175)
    let session = PXECore.ClientSession(
        client: .init(macAddress: try PXECore.MACAddress("02:00:00:00:00:03")),
        startedAt: timestamp,
        stage: .tftpBootstrap,
        imageID: image.id,
        events: (0..<5).map { index in
            PXECore.ClientSessionEvent(
                sequence: UInt64(index),
                timestamp: timestamp.addingTimeInterval(TimeInterval(index)),
                stage: .tftpBootstrap,
                message: "Event \(index)"
            )
        }
    )
    _ = try await store.applyCatalogMetadataMutation(.upsertSession(session))

    let sessionPage = try await store.catalogMetadataPage(.init(kind: .sessions, limit: 2))
    guard case .sessions(let summaries) = sessionPage.values else {
        Issue.record("Expected a client session summary page")
        return
    }
    #expect(summaries.map(\.id) == [session.id])

    let eventPage = try await store.catalogMetadataPage(.init(
        kind: .sessionEvents,
        limit: 2,
        scopeID: session.id
    ))
    guard case .sessionEvents(let events) = eventPage.values else {
        Issue.record("Expected a client session event page")
        return
    }
    #expect(events.map(\.sequence) == [0, 1])
    #expect(eventPage.nextCursor?.scopeID == session.id)
}

@Test("canonical image deletion applies declared cascades without leaving invalid metadata")
func normalizedMetadataImageDeletionCascadesAndRetainsHistory() async throws {
    let root = try makeCatalogTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let databaseURL = root.appendingPathComponent("catalog.sqlite3")
    let image = catalogTestImage()
    let store = CatalogStore(catalogURL: databaseURL)
    try await store.save(ImageCatalog(revision: 1, images: [image]))
    let timestamp = Date(timeIntervalSince1970: 1_800_000_200)
    let profile = PXECore.BootProfile(name: "Temporary", imageID: image.id, createdAt: timestamp, updatedAt: timestamp)
    let session = PXECore.ClientSession(
        client: .init(macAddress: try PXECore.MACAddress("02:00:00:00:00:02")),
        startedAt: timestamp,
        stage: .installerStarted,
        imageID: image.id,
        profileID: profile.id
    )
    let evidence = PXECore.CompatibilityEvidence(
        imageID: image.id,
        kind: .manualReview,
        state: .passed,
        capturedAt: timestamp
    )
    let tag = PXECore.ImageTag(name: "temporary", createdAt: timestamp, updatedAt: timestamp)
    _ = try await store.applyCatalogMetadataMutation(.upsertProfile(profile))
    _ = try await store.applyCatalogMetadataMutation(.upsertSession(session))
    _ = try await store.applyCatalogMetadataMutation(.upsertEvidence(evidence))
    _ = try await store.applyCatalogMetadataMutation(.upsertTag(tag))
    _ = try await store.applyCatalogMetadataMutation(.setImageTags(imageID: image.id, tagIDs: [tag.id]))

    let revisionAfterMetadata = try await store.load().revision
    try await store.save(ImageCatalog(revision: revisionAfterMetadata + 1, images: []))
    let snapshot = try await CatalogStore(catalogURL: databaseURL).catalogMetadataSnapshot()
    #expect(snapshot.profiles.isEmpty)
    #expect(snapshot.tagMemberships.isEmpty)
    #expect(snapshot.sessions.count == 1)
    #expect(snapshot.sessions[0].imageID == nil)
    #expect(snapshot.sessions[0].profileID == nil)
    #expect(snapshot.evidence.count == 1)
    #expect(snapshot.evidence[0].imageID == nil)
}

private func catalogTestImage(
    id: UUID = UUID(uuidString: "7B8FDC52-08D9-4F0B-8F92-2CC57DAED48D")!,
    storedFilename: String? = nil,
    sha256: String = String(repeating: "a", count: 64)
) -> ManagedBootImage {
    return ManagedBootImage(
        id: id,
        originalFilename: "ubuntu-24.04.2.iso",
        storedFilename: storedFilename ?? "\(id.uuidString).iso",
        byteCount: 1_024,
        sha256: sha256,
        importedAt: Date(timeIntervalSince1970: 1_700_000_000),
        classification: ISOClassification(
            family: .ubuntu,
            displayName: "Ubuntu 24.04.2 LTS",
            version: "24.04.2",
            architecture: .x86_64,
            supportedFirmware: [.bios, .uefiX64, .secureBootX64],
            requiredRelativePaths: ["casper/vmlinuz", "casper/initrd"],
            recipeID: "org.pxestudio.ubuntu.lts",
            kernelArguments: ["ip=dhcp", "boot=casper"]
        ),
        state: .ready
    )
}

private func advisoryAssessmentFixture() -> GemmaAssessmentSummary {
    GemmaAssessmentSummary(
        suggestedFamily: .ubuntu,
        suggestedArchitecture: .x86_64,
        suggestedFirmwareModes: [.legacyBIOS, .uefiX64],
        suggestedKernelArguments: ["autoinstall", "quiet"],
        suggestedEdition: "Server",
        explanation: "The bounded evidence matches Ubuntu server media.",
        evidence: "casper kernel and initrd",
        suggestedProfile: "Ubuntu Server",
        suggestedRecipeID: "org.pxestudio.ubuntu.lts",
        bootFramework: .casper,
        deploymentStyle: .serverInstaller,
        confidence: 0.95,
        requiresUserReview: true,
        filledFields: [],
        modelIdentity: String(repeating: "b", count: 64)
    )
}

private func expectCatalogCorrupt(_ operation: () async throws -> Void) async {
    do {
        try await operation()
        Issue.record("Expected ServiceError.catalogCorrupt")
    } catch let error as ServiceError {
        guard case .catalogCorrupt = error else {
            Issue.record("Expected catalogCorrupt, received \(error)")
            return
        }
    } catch {
        Issue.record("Expected ServiceError.catalogCorrupt, received \(error)")
    }
}

private func expectSQLiteRejection(_ operation: () throws -> Void) {
    do {
        try operation()
        Issue.record("Expected SQLite to reject an invalid schema-11 identity row")
    } catch {
        // The exact extended SQLite code is deliberately not part of the
        // contract; CHECK, foreign-key, and uniqueness failures all fail closed.
    }
}

private struct ReferencedImagePreparationFixture {
    let databaseURL: URL
    let store: CatalogStore
    let request: ReferencedImagePreparationRequest
    let bookmark: Data
}

private func makeReferencedImagePreparationFixture(
    databaseURL: URL
) async throws -> ReferencedImagePreparationFixture {
    let store = CatalogStore(catalogURL: databaseURL)
    let source = LibrarySource(
        id: UUID(uuidString: "C3000000-0000-0000-0000-000000000001")!,
        name: "Preparation source",
        bookmarkData: Data("preparation-source-bookmark".utf8),
        folderDisplayHint: "/Volumes/Preparation",
        createdAt: Date(timeIntervalSince1970: 1_880_000_000),
        updatedAt: Date(timeIntervalSince1970: 1_880_000_000)
    )
    let observation = DiscoveredLibraryImage(
        id: UUID(uuidString: "C3000000-0000-0000-0000-000000000002")!,
        sourceID: source.id,
        relativePath: "Linux/ubuntu-24.04.2-live-server-amd64.iso",
        filename: "ubuntu-24.04.2-live-server-amd64.iso",
        byteCount: 16_384,
        modificationDate: Date(timeIntervalSince1970: 1_880_000_001),
        discoveredAt: Date(timeIntervalSince1970: 1_880_000_002)
    )
    let scanTime = Date(timeIntervalSince1970: 1_880_000_003)
    try await store.upsertLibrarySource(source)
    try await store.commitLibrarySourceScan(.init(
        sourceID: source.id,
        startedAt: scanTime,
        completedAt: scanTime,
        outcome: .completed,
        availability: .available,
        images: [observation]
    ))

    let bookmark = Data("preparation-iso-bookmark".utf8)
    let digest = String(repeating: "c", count: 64)
    let verificationRequest = LibrarySourceObservationReconciliationRequest(
        sourceID: source.id,
        observationID: observation.id,
        expectedSourceRevision: 2,
        bookmarkData: bookmark
    )
    let verificationCommandID = UUID(uuidString: "C3000000-0000-0000-0000-000000000003")!
    guard case .verify(_, _, let fingerprint) = try await store
        .librarySourceObservationReconciliationPreflight(
            verificationRequest,
            commandID: verificationCommandID
        ) else {
        throw CatalogPreparationProbeError.unexpectedReplay
    }
    let verified = try await store.commitLibrarySourceObservationReconciliation(
        verificationRequest,
        commandID: verificationCommandID,
        observationFingerprintSHA256: fingerprint,
        contentSHA256: digest,
        verifiedByteCount: observation.byteCount,
        verifiedAt: scanTime.addingTimeInterval(1)
    )
    let admissionRequest = LibrarySourceObservationReconciliationRequest(
        sourceID: source.id,
        observationID: observation.id,
        expectedSourceRevision: verified.result.sourceRevision,
        bookmarkData: bookmark,
        intent: .addReference,
        admissionEvidence: .init(identity: verified.result.identity)
    )
    let admitted = try await store.commitLibrarySourceObservationReconciliation(
        admissionRequest,
        commandID: UUID(uuidString: "C3000000-0000-0000-0000-000000000004")!,
        observationFingerprintSHA256: fingerprint,
        contentSHA256: digest,
        verifiedByteCount: observation.byteCount,
        verifiedAt: scanTime.addingTimeInterval(2)
    )
    let imageID = try #require(admitted.result.canonicalImageID)
    let locationID = try #require(admitted.result.imageLocationID)
    return ReferencedImagePreparationFixture(
        databaseURL: databaseURL,
        store: store,
        request: ReferencedImagePreparationRequest(
            imageID: imageID,
            referencedLocationID: locationID,
            expectedCatalogRevision: admitted.result.catalogRevision,
            sourceID: source.id,
            observationID: observation.id,
            expectedSourceRevision: admitted.result.sourceRevision,
            observationFingerprintSHA256: fingerprint,
            expectedSHA256: digest,
            expectedByteCount: observation.byteCount
        ),
        bookmark: bookmark
    )
}

private func preparedCatalogImage(from admitted: ManagedBootImage) -> ManagedBootImage {
    var image = admitted
    image.storedFilename = "prepared-ubuntu.iso"
    image.classification = ISOClassification(
        family: .ubuntu,
        displayName: "Ubuntu 24.04.2 LTS",
        version: "24.04.2",
        architecture: .x86_64,
        supportedFirmware: [.bios, .uefiX64, .secureBootX64],
        requiredRelativePaths: ["casper/vmlinuz", "casper/initrd"],
        recipeID: "org.pxestudio.ubuntu.lts",
        kernelArguments: ["ip=dhcp", "boot=casper"]
    )
    image.state = .ready
    image.statusMessage = nil
    image.sourceIntegrityState = .verified
    image.sourceIntegrity = SourceIntegrityRecord(
        byteCount: admitted.byteCount,
        sha256: admitted.sha256 ?? "",
        verifiedAt: Date(timeIntervalSince1970: 1_880_000_004)
    )
    image.extractedAssetIntegrityState = .verified
    image.extractedAssetIntegrity = [
        ExtractedAssetIntegrityRecord(
            relativePath: "casper/initrd",
            byteCount: 4_096,
            sha256: String(repeating: "a", count: 64)
        ),
        ExtractedAssetIntegrityRecord(
            relativePath: "casper/vmlinuz",
            byteCount: 8_192,
            sha256: String(repeating: "b", count: 64)
        ),
    ]
    return image
}

private enum CatalogAdmissionProbeError: Error {
    case abort
}

private enum CatalogPreparationProbeError: Error {
    case abort
    case unexpectedReplay
}

private enum SQLiteCatalogProbe {
    static func execute(at url: URL, sql: String) throws {
        let database = try open(url)
        defer { sqlite3_close_v2(database) }
        guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else {
            throw ProbeError.sqlite(String(cString: sqlite3_errmsg(database)))
        }
    }

    static func int(at url: URL, sql: String) throws -> Int32 {
        let database = try open(url)
        defer { sqlite3_close_v2(database) }
        let statement = try prepare(sql, database: database)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { throw ProbeError.noRow }
        return sqlite3_column_int(statement, 0)
    }

    static func text(at url: URL, sql: String) throws -> String? {
        let database = try open(url)
        defer { sqlite3_close_v2(database) }
        let statement = try prepare(sql, database: database)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { throw ProbeError.noRow }
        guard let value = sqlite3_column_text(statement, 0) else { return nil }
        return String(cString: value)
    }

    static func data(at url: URL, sql: String) throws -> Data? {
        let database = try open(url)
        defer { sqlite3_close_v2(database) }
        let statement = try prepare(sql, database: database)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { throw ProbeError.noRow }
        guard sqlite3_column_type(statement, 0) != SQLITE_NULL else { return nil }
        let count = Int(sqlite3_column_bytes(statement, 0))
        guard count > 0, let bytes = sqlite3_column_blob(statement, 0) else { return Data() }
        return Data(bytes: bytes, count: count)
    }

    static func insertCatalogState(at url: URL, catalog: ImageCatalog) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        let payload = try encoder.encode(catalog)
        let database = try open(url)
        defer { sqlite3_close_v2(database) }
        let statement = try prepare(
            "INSERT INTO catalog_state(singleton, catalog_schema_version, revision, payload, updated_at) VALUES(1, ?, ?, ?, ?)",
            database: database
        )
        defer { sqlite3_finalize(statement) }
        guard sqlite3_bind_int(statement, 1, Int32(catalog.schemaVersion)) == SQLITE_OK,
              sqlite3_bind_text(statement, 2, String(catalog.revision), -1, sqliteTransientForCatalogTests) == SQLITE_OK else {
            throw ProbeError.sqlite(String(cString: sqlite3_errmsg(database)))
        }
        let bindStatus = payload.withUnsafeBytes {
            sqlite3_bind_blob(statement, 3, $0.baseAddress, Int32($0.count), sqliteTransientForCatalogTests)
        }
        guard bindStatus == SQLITE_OK,
              sqlite3_bind_double(statement, 4, Date(timeIntervalSince1970: 1_700_000_001).timeIntervalSince1970) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE else {
            throw ProbeError.sqlite(String(cString: sqlite3_errmsg(database)))
        }
    }

    private static func open(_ url: URL) throws -> OpaquePointer {
        var database: OpaquePointer?
        let status = sqlite3_open_v2(
            url.path,
            &database,
            SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX,
            nil
        )
        guard status == SQLITE_OK, let database else {
            if let database { sqlite3_close_v2(database) }
            throw ProbeError.sqlite("open failed with SQLite status \(status)")
        }
        return database
    }

    private static func prepare(_ sql: String, database: OpaquePointer) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw ProbeError.sqlite(String(cString: sqlite3_errmsg(database)))
        }
        return statement
    }

    private enum ProbeError: Error {
        case sqlite(String)
        case noRow
    }
}

private func makeCatalogTestDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("PXECatalogStoreTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func createExactCatalogSchemaOne(at url: URL) throws {
    try SQLiteCatalogProbe.execute(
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

private func createExactCatalogSchemaTwo(at url: URL, catalog: ImageCatalog) throws {
    try createExactCatalogSchemaOne(at: url)
    try SQLiteCatalogProbe.execute(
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
    try SQLiteCatalogProbe.insertCatalogState(at: url, catalog: catalog)
}

private func preMigrationBackupURL(for databaseURL: URL, fromVersion: Int32) -> URL {
    databaseURL.deletingLastPathComponent().appendingPathComponent(
        "\(databaseURL.lastPathComponent).pre-migration-v\(fromVersion)-to-v\(CatalogStore.databaseSchemaVersion)"
    )
}

private func expectCurrentCatalogSchema(at databaseURL: URL) throws {
    #expect(
        try SQLiteCatalogProbe.int(at: databaseURL, sql: "PRAGMA user_version")
            == CatalogStore.databaseSchemaVersion
    )
}

private let sqliteTransientForCatalogTests = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
