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

    private struct Fixture {
        let root: URL
        let databaseURL: URL

        init() throws {
            root = FileManager.default.temporaryDirectory
                .appendingPathComponent("pxease-qualification-authority-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            databaseURL = root.appendingPathComponent("State/qualification.json")
        }

        func record() throws -> QualificationEvidenceRecord {
            let digest = String(repeating: "a", count: 64)
            let capturedAt = Date()
            let artifact = QualificationEvidenceArtifact(
                relativePath: "capture.pcap",
                sha256: String(repeating: "b", count: 64),
                byteCount: 512,
                classification: .headerOnlyCapture
            )
            let dimensions = QualificationEvidenceDimensions(
                imageSHA256: digest,
                imageByteCount: 4_096,
                providerID: "ubuntu",
                providerManifestSHA256: digest,
                recipeID: "ubuntu-manual",
                recipeManifestSHA256: digest,
                appBuild: "0.1.0+1",
                helperBuild: "0.1.0+1",
                toolchainSHA256: digest,
                generationID: UUID(),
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
                gate: .q0,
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
