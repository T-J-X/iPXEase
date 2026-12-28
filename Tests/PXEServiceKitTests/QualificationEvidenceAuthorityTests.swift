import Foundation
import Testing
import PXECore
@testable import PXEServiceKit

@Suite("Helper qualification evidence authority")
struct QualificationEvidenceAuthorityTests {
    @Test("acceptance persists and admits only the exact tuple")
    func acceptancePersistsExactTuple() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let record = try fixture.record()
        let authority = try QualificationEvidenceAuthority(databaseURL: fixture.databaseURL)

        _ = try await authority.accept(record)
        #expect(await authority.admittedRecord(for: .q0, dimensions: record.dimensions) == record)

        var changed = record.dimensions
        changed.firmware = .legacyBIOS
        #expect(await authority.admittedRecord(for: .q0, dimensions: changed) == nil)

        let reopened = try QualificationEvidenceAuthority(databaseURL: fixture.databaseURL)
        let persisted = try #require(await reopened.list().first)
        #expect(persisted.id == record.id)
        #expect(persisted.dimensions == record.dimensions)
    }

    @Test("Incompatible legacy BIOS evidence stays readable but cannot be accepted or published")
    func incompatibleHistoricalClient() async throws {
        struct HistoricalState: Encodable {
            let schemaVersion = 2
            let records: [QualificationEvidenceRecord]
            let campaigns: [QualificationCampaignRecord]
        }
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        var records = try [fixture.record(gate: .q0), fixture.record(gate: .q1)]
        for index in records.indices {
            records[index].dimensions.firmware = .legacyBIOS
            records[index].dimensions.clientArchitecture = .arm64
        }
        let campaign = QualificationCampaignRecord(
            id: fixture.campaignID, displayName: "Historical BIOS fixture",
            evidenceRecordIDs: records.map(\.id), authorityID: "helper"
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        let parent = fixture.databaseURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: parent.path)
        let history = HistoricalState(records: records, campaigns: [campaign])
        let bytes = try encoder.encode(history)
        try bytes.write(to: fixture.databaseURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fixture.databaseURL.path)

        let authority = try QualificationEvidenceAuthority(databaseURL: fixture.databaseURL)
        let stored = try #require(await authority.list().first { $0.gate == .q0 })
        let accepted = try #require(await authority.listCampaigns().first)
        #expect(accepted.id == campaign.id)
        #expect(await authority.admittedRecord(for: .q0, dimensions: stored.dimensions) == nil)
        #expect(await authority.publicationAdmission(
            for: stored.dimensions.routeIdentity, publicationGenerationID: UUID()
        ) == nil)
        await #expect(throws: QualificationEvidenceAuthorityError.self) {
            _ = try await authority.accept(stored)
        }
        await #expect(throws: QualificationEvidenceAuthorityError.self) {
            _ = try await authority.acceptCampaign(accepted)
        }
        #expect(try Data(contentsOf: fixture.databaseURL) == bytes)
    }

    @Test("revocation persists and immediately denies admission")
    func revocationPersists() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let record = try fixture.record()
        let authority = try QualificationEvidenceAuthority(databaseURL: fixture.databaseURL)
        _ = try await authority.accept(record)

        let revoked = try await authority.revoke(id: record.id, reason: "Publication generation changed")
        #expect(revoked.status == .revoked)
        #expect(await authority.admittedRecord(for: .q0, dimensions: record.dimensions) == nil)

        let reopened = try QualificationEvidenceAuthority(databaseURL: fixture.databaseURL)
        #expect(await reopened.list().first?.revocationReason == "Publication generation changed")
    }

    @Test("corrupt or duplicate state fails closed")
    func corruptStateFailsClosed() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxease-qualification-authority-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let databaseURL = root.appendingPathComponent("qualification.json")
        try Data("not-json".utf8).write(to: databaseURL)

        #expect(throws: QualificationEvidenceAuthorityError.self) {
            _ = try QualificationEvidenceAuthority(databaseURL: databaseURL)
        }
    }

    @Test("campaign admits exact route across real capture generations and revocation removes it")
    func campaignAdmissionAcrossCaptureGenerations() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let authority = try QualificationEvidenceAuthority(databaseURL: fixture.databaseURL)
        let firstGeneration = UUID()
        let secondGeneration = UUID()
        let q0 = try fixture.record(gate: .q0, generationID: firstGeneration)
        let q1 = try fixture.record(gate: .q1, generationID: secondGeneration)
        _ = try await authority.accept(q0)
        _ = try await authority.accept(q1)
        let campaign = QualificationCampaignRecord(
            id: fixture.campaignID,
            displayName: "Ubuntu Manual campaign",
            evidenceRecordIDs: [q0.id, q1.id],
            authorityID: "helper"
        )
        _ = try await authority.acceptCampaign(campaign)

        let publicationGenerationID = UUID()
        let admission = try #require(await authority.publicationAdmission(
            for: q0.dimensions.routeIdentity,
            publicationGenerationID: publicationGenerationID
        ))
        #expect(admission.publicationGenerationID == publicationGenerationID)
        #expect(Set(admission.captureGenerationIDs) == [firstGeneration, secondGeneration])
        #expect(Set(admission.evidenceRecordIDs) == [q0.id, q1.id])

        var wrongMode = q0.dimensions
        wrongMode.installMode = .automated
        wrongMode.unattendedBundleSHA256 = String(repeating: "f", count: 64)
        #expect(await authority.publicationAdmission(
            for: wrongMode.routeIdentity,
            publicationGenerationID: UUID()
        ) == nil)

        _ = try await authority.revoke(id: q1.id, reason: "Q1 route withdrawn")
        #expect(await authority.publicationAdmission(
            for: q0.dimensions.routeIdentity,
            publicationGenerationID: UUID()
        ) == nil)
    }

    @Test("schema-1 migration preserves legacy exact authority without inventing a campaign")
    func schemaOneMigrationIsFailClosed() async throws {
        struct LegacyState: Encodable {
            var schemaVersion = 1
            var records: [QualificationEvidenceRecord]
        }

        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        var legacy = try fixture.record()
        legacy.schemaVersion = 1
        legacy.dimensions.campaignID = nil
        legacy.dimensions.imageFamily = nil
        legacy.dimensions.sourceCommit = nil
        legacy.dimensions.packageSHA256 = nil
        legacy.dimensions.appSHA256 = nil
        legacy.dimensions.helperSHA256 = nil
        legacy.dimensions.profileID = nil
        legacy.dimensions.profileRevision = nil
        legacy.dimensions.profileSHA256 = nil
        legacy.dimensions.captureGenerationManifestSHA256 = nil
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .millisecondsSince1970
        try FileManager.default.createDirectory(
            at: fixture.databaseURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o700],
            ofItemAtPath: fixture.databaseURL.deletingLastPathComponent().path
        )
        try encoder.encode(LegacyState(records: [legacy])).write(to: fixture.databaseURL)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: fixture.databaseURL.path
        )

        let authority = try QualificationEvidenceAuthority(databaseURL: fixture.databaseURL)
        #expect(await authority.listCampaigns().isEmpty)
        #expect(await authority.list().first?.schemaVersion == 1)
        #expect(await authority.admittedRecord(for: .q0, dimensions: legacy.dimensions) != nil)
        await #expect(throws: QualificationEvidenceAuthorityError.self) {
            _ = try await authority.accept(legacy)
        }

        let object = try #require(
            JSONSerialization.jsonObject(with: Data(contentsOf: fixture.databaseURL)) as? [String: Any]
        )
        #expect(object["schemaVersion"] as? Int == 2)
        #expect((object["campaigns"] as? [Any])?.isEmpty == true)
    }

    @Test("authority rejects a store whose owner-only mode was weakened")
    func rejectsPermissiveStoreMode() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let authority = try QualificationEvidenceAuthority(databaseURL: fixture.databaseURL)
        _ = try await authority.accept(fixture.record())
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o644],
            ofItemAtPath: fixture.databaseURL.path
        )

        #expect(throws: QualificationEvidenceAuthorityError.self) {
            _ = try QualificationEvidenceAuthority(databaseURL: fixture.databaseURL)
        }
    }

    @Test("failed durable replacement does not mutate actor authority")
    func persistenceFailureRollsBackMemory() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let authority = try QualificationEvidenceAuthority(databaseURL: fixture.databaseURL)
        let first = try fixture.record(gate: .q0)
        let second = try fixture.record(gate: .q1)
        _ = try await authority.accept(first)

        try FileManager.default.removeItem(at: fixture.databaseURL)
        try FileManager.default.createDirectory(at: fixture.databaseURL, withIntermediateDirectories: false)
        await #expect(throws: QualificationEvidenceAuthorityError.self) {
            _ = try await authority.accept(second)
        }

        #expect(await authority.list() == [first])
    }

    private struct Fixture {
        let root: URL
        let databaseURL: URL
        let campaignID = UUID()
        let profileID = UUID()

        init() throws {
            root = FileManager.default.temporaryDirectory
                .appendingPathComponent("pxease-qualification-authority-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            databaseURL = root.appendingPathComponent("State/qualification.json")
        }

        func record(
            gate: QualificationGate = .q0,
            generationID: UUID = UUID()
        ) throws -> QualificationEvidenceRecord {
            let digest = String(repeating: "a", count: 64)
            let capturedAt = Date()
            let artifact = QualificationEvidenceArtifact(
                relativePath: "capture.pcap",
                sha256: String(repeating: "b", count: 64),
                byteCount: 512,
                classification: .headerOnlyCapture
            )
            let dimensions = QualificationEvidenceDimensions(
                campaignID: campaignID,
                imageFamily: .ubuntu,
                imageSHA256: digest,
                imageByteCount: 4_096,
                providerID: "ubuntu",
                providerManifestSHA256: digest,
                recipeID: "ubuntu-manual",
                recipeManifestSHA256: digest,
                appBuild: "0.1.0+1",
                helperBuild: "0.1.0+1",
                sourceCommit: String(repeating: "1", count: 40),
                packageSHA256: digest,
                appSHA256: digest,
                helperSHA256: digest,
                toolchainSHA256: digest,
                profileID: profileID,
                profileRevision: 1,
                profileSHA256: digest,
                generationID: generationID,
                captureGenerationManifestSHA256: digest,
                firmware: .uefiX64,
                secureBoot: false,
                machineIdentifier: "qemu-q35-tcg",
                topologySHA256: digest,
                clientArchitecture: .x86_64,
                installMode: .manual
            )
            let bootEvidence = BootEvidenceManifest(
                captureFilter: "udp port 67 or udp port 68",
                clientMAC: "52:54:00:12:34:58",
                terminalOutcome: "Q0 proxy response observed",
                artifacts: [artifact],
                capturedAt: capturedAt
            )
            let record = QualificationEvidenceRecord(
                gate: gate,
                status: .passed,
                dimensions: dimensions,
                bootEvidence: bootEvidence,
                retainedArtifacts: [artifact],
                authorityID: "helper",
                capturedAt: capturedAt,
                expiresAt: capturedAt.addingTimeInterval(3_600)
            )
            try record.validate(now: capturedAt)
            return record
        }
    }
}
