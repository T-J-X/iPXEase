import Foundation
import PXECore
import Testing

@Suite("Data-root migration result contract")
struct DataRootMigrationContractTests {
    private let digest = String(repeating: "a", count: 64)

    @Test("explicit absent disposition round-trips without migration evidence")
    func absentRoundTrip() throws {
        let result = PXECore.DataRootMigrationResult.legacyRootAbsent(
            observedAt: Date(timeIntervalSinceReferenceDate: 42)
        )
        let decoded = try JSONDecoder().decode(
            PXECore.DataRootMigrationResult.self,
            from: JSONEncoder().encode(result)
        )
        #expect(decoded == result)
        try decoded.validate()
    }

    @Test("schema-1 migrated evidence remains decodable and validates its digest")
    func schemaOneMigrationDecodes() throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "copiedFiles": [
                "Library/catalog.sqlite3",
                "Library/catalog.sqlite3-wal",
            ],
            "sourceSHA256": digest,
            "migratedAt": 42.0,
        ])
        let decoded = try JSONDecoder().decode(
            PXECore.DataRootMigrationResult.self,
            from: data
        )
        #expect(decoded.disposition == .migrated)
        try decoded.validate()
    }

    @Test("ambiguous schema-1 empty evidence never becomes absence")
    func schemaOneEmptyEvidenceFailsClosed() throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "copiedFiles": [],
            "sourceSHA256": "",
            "migratedAt": 42.0,
        ])
        #expect(throws: DataRootMigrationResultError.self) {
            _ = try JSONDecoder().decode(
                PXECore.DataRootMigrationResult.self,
                from: data
            )
        }
    }

    @Test("schema-1 migration cannot bypass SHA-256 validation")
    func schemaOneInvalidDigestFailsClosed() throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "copiedFiles": ["Library/catalog.sqlite3"],
            "sourceSHA256": "not-a-digest",
            "migratedAt": 42.0,
        ])
        #expect(throws: DataRootMigrationResultError.self) {
            _ = try JSONDecoder().decode(
                PXECore.DataRootMigrationResult.self,
                from: data
            )
        }
    }

    @Test("historical peer evidence still requires its fixed base database")
    func schemaOneOrphanPeerFailsClosed() throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "copiedFiles": ["Library/catalog.sqlite3-wal"],
            "sourceSHA256": digest,
            "migratedAt": 42.0,
        ])
        #expect(throws: DataRootMigrationResultError.self) {
            _ = try JSONDecoder().decode(
                PXECore.DataRootMigrationResult.self,
                from: data
            )
        }
    }

    @Test("absence cannot carry copied files or source bytes")
    func inconsistentAbsentEvidenceFailsClosed() {
        let result = PXECore.DataRootMigrationResult(
            disposition: .legacyRootAbsent,
            copiedFiles: ["Library/catalog.sqlite3"],
            sourceSHA256: digest,
            migratedAt: Date()
        )
        #expect(throws: DataRootMigrationResultError.self) {
            try result.validate()
        }
        #expect(throws: DataRootMigrationResultError.self) {
            _ = try JSONEncoder().encode(result)
        }
    }
}
