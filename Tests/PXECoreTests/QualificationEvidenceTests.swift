import Foundation
import Testing
@testable import PXECore

@Suite("Qualification evidence authority")
struct QualificationEvidenceTests {
    @Test("passed evidence admits only the exact dimension tuple")
    func exactAdmission() throws {
        let dimensions = try makeDimensions()
        let record = try makePassedRecord(dimensions: dimensions)

        #expect(record.admits(dimensions))
        var changed = dimensions
        changed.imageSHA256 = String(repeating: "b", count: 64)
        #expect(!record.admits(changed))
    }

    @Test("passed evidence requires retained boot proof and artifacts")
    func passedRequiresProof() throws {
        let dimensions = try makeDimensions()
        let invalid = QualificationEvidenceRecord(
            gate: .q0,
            status: .passed,
            dimensions: dimensions,
            authorityID: "helper"
        )

        #expect(throws: QualificationEvidenceContractError.self) {
            try invalid.validate()
        }
    }

    @Test("expiry and revocation deny admission")
    func expiryAndRevocation() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let dimensions = try makeDimensions()
        let expired = try makePassedRecord(
            dimensions: dimensions,
            capturedAt: now.addingTimeInterval(-20),
            expiresAt: now.addingTimeInterval(-1)
        )
        #expect(!expired.admits(dimensions, now: now))

        let current = try makePassedRecord(dimensions: dimensions, capturedAt: now, expiresAt: now.addingTimeInterval(60))
        let revoked = try current.revoked(at: now.addingTimeInterval(1), reason: "Firmware dbx changed")
        #expect(!revoked.admits(dimensions, now: now.addingTimeInterval(2)))
    }

    @Test("boot manifests reject traversal, duplicate paths, and malformed MACs")
    func bootManifestBounds() throws {
        let artifact = QualificationEvidenceArtifact(
            relativePath: "../capture.pcap",
            sha256: String(repeating: "a", count: 64),
            byteCount: 10,
            classification: .headerOnlyCapture
        )
        let traversal = BootEvidenceManifest(
            captureFilter: "udp port 67",
            clientMAC: "52:54:00:12:34:58",
            terminalOutcome: "DHCP observed",
            artifacts: [artifact]
        )
        #expect(throws: QualificationEvidenceContractError.self) {
            try traversal.validate()
        }

        let validArtifact = QualificationEvidenceArtifact(
            relativePath: "capture.pcap",
            sha256: String(repeating: "a", count: 64),
            byteCount: 10,
            classification: .headerOnlyCapture
        )
        let duplicate = BootEvidenceManifest(
            captureFilter: "udp port 67",
            clientMAC: "not-a-mac",
            terminalOutcome: "DHCP observed",
            artifacts: [validArtifact, validArtifact]
        )
        #expect(throws: QualificationEvidenceContractError.self) {
            try duplicate.validate()
        }
    }

    @Test("codable round trip preserves exact dimensions and status")
    func roundTrip() throws {
        let record = try makePassedRecord(dimensions: makeDimensions())
        let data = try JSONEncoder().encode(record)
        let decoded = try JSONDecoder().decode(QualificationEvidenceRecord.self, from: data)
        try decoded.validate()
        #expect(decoded == record)
    }

    private func makeDimensions() throws -> QualificationEvidenceDimensions {
        let value = String(repeating: "a", count: 64)
        let dimensions = QualificationEvidenceDimensions(
            imageSHA256: value,
            imageByteCount: 4_096,
            providerID: "ubuntu",
            providerManifestSHA256: value,
            recipeID: "ubuntu-manual",
            recipeManifestSHA256: value,
            appBuild: "27.0.0+1",
            helperBuild: "27.0.0+1",
            toolchainSHA256: value,
            generationID: UUID(),
            firmware: .uefiX64,
            secureBoot: false,
            machineIdentifier: "qemu-q35-tcg",
            topologySHA256: value,
            clientArchitecture: .x86_64,
            installMode: .manual
        )
        try dimensions.validate()
        return dimensions
    }

    private func makePassedRecord(
        dimensions: QualificationEvidenceDimensions,
        capturedAt: Date = Date(timeIntervalSince1970: 1_900_000_000),
        expiresAt: Date? = nil
    ) throws -> QualificationEvidenceRecord {
        let artifact = QualificationEvidenceArtifact(
            relativePath: "capture.pcap",
            sha256: String(repeating: "b", count: 64),
            byteCount: 512,
            classification: .headerOnlyCapture
        )
        let boot = BootEvidenceManifest(
            captureFilter: "udp port 67 or udp port 68",
            clientMAC: "52:54:00:12:34:58",
            terminalOutcome: "DHCP observed",
            artifacts: [artifact],
            capturedAt: capturedAt
        )
        let record = QualificationEvidenceRecord(
            gate: .q0,
            status: .passed,
            dimensions: dimensions,
            bootEvidence: boot,
            retainedArtifacts: [artifact],
            authorityID: "helper",
            capturedAt: capturedAt,
            expiresAt: expiresAt
        )
        try record.validate(now: capturedAt)
        return record
    }
}
