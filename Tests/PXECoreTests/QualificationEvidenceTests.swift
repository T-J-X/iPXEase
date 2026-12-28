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
        var manifest = BootEvidenceManifest(
            captureFilter: "udp port 67",
            clientMAC: "52:54:00:12:34:58",
            terminalOutcome: "DHCP observed",
            artifacts: [validArtifact, validArtifact]
        )
        #expect(throws: QualificationEvidenceContractError.self) {
            try manifest.validate()
        }

        manifest.artifacts = [validArtifact]
        manifest.clientMAC = "not-a-mac"
        #expect(throws: QualificationEvidenceContractError.self) {
            try manifest.validate()
        }
    }

    @Test("passed records bind at least one retained boot artifact before admission")
    func emptyBootEvidenceDeniesAdmission() throws {
        let dimensions = try makeDimensions()
        var record = try makePassedRecord(dimensions: dimensions)
        let now = record.capturedAt
        let campaignID = try #require(dimensions.campaignID)
        record.bootEvidence?.artifacts = []

        #expect(throws: QualificationEvidenceContractError.self) {
            try record.validate(now: now)
        }
        #expect(!record.admits(dimensions, now: now))
        #expect(!record.admitsRoute(dimensions.routeIdentity, campaignID: campaignID, now: now))

        // A partial capture may still be retained for diagnosis.
        record.status = .inconclusive
        try record.validate(now: now)
    }

    @Test("one retained path cannot identify two different artifacts")
    func conflictingRetainedPaths() throws {
        var record = try makePassedRecord(dimensions: makeDimensions())
        var extra = try #require(record.retainedArtifacts.first)
        extra.sha256 = String(repeating: "c", count: 64)
        record.retainedArtifacts.append(extra)
        #expect(throws: QualificationEvidenceContractError.self) {
            try record.validate(now: record.capturedAt)
        }

        record.retainedArtifacts[1].relativePath = "second-capture.pcap"
        try record.validate(now: record.capturedAt)
    }

    @Test("qualification digests, commits and client addresses require ASCII hex digits")
    func rejectsUnicodeHex() throws {
        var record = try makePassedRecord(dimensions: makeDimensions())
        var dimensions = record.dimensions
        // Swift's isHexDigit accepts fullwidth digits. Exercise both the
        // expected character count and the expected UTF-8 byte count.
        for prefixLength in [63, 61] {
            dimensions.imageSHA256 = String(repeating: "1", count: prefixLength) + "１"
            #expect(throws: QualificationEvidenceContractError.self) { try dimensions.validate() }
        }
        dimensions = record.dimensions
        dimensions.sourceCommit = String(repeating: "１", count: 40)
        #expect(throws: QualificationEvidenceContractError.self) { try dimensions.validate() }
        for mac in ["５2:54:00:12:34:58", "５2:54:00:12:34:"] {
            record.bootEvidence?.clientMAC = mac
            #expect(throws: QualificationEvidenceContractError.self) {
                try record.validate(now: record.capturedAt)
            }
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

    @Test("campaign policy admits multiple families from distinct capture generations route by route")
    func multiFamilyCampaignAdmission() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let campaignID = UUID()
        let ubuntu = try campaignDimensions(
            campaignID: campaignID,
            family: .ubuntu,
            profileID: UUID(),
            imageDigest: String(repeating: "1", count: 64),
            generationID: UUID()
        )
        let windows = try campaignDimensions(
            campaignID: campaignID,
            family: .windows,
            profileID: UUID(),
            imageDigest: String(repeating: "2", count: 64),
            generationID: UUID()
        )
        let records = [
            try makePassedRecord(gate: .q0, dimensions: ubuntu, capturedAt: now.addingTimeInterval(-100)),
            try makePassedRecord(
                gate: .q1,
                dimensions: replacingGeneration(in: ubuntu, with: UUID()),
                capturedAt: now.addingTimeInterval(-90)
            ),
            try makePassedRecord(gate: .q0, dimensions: windows, capturedAt: now.addingTimeInterval(-80)),
            try makePassedRecord(
                gate: .q2,
                dimensions: replacingGeneration(in: windows, with: UUID()),
                capturedAt: now.addingTimeInterval(-70)
            ),
        ]
        let campaign = QualificationCampaignRecord(
            id: campaignID,
            displayName: "Ubuntu and Windows exact routes",
            evidenceRecordIDs: records.map(\.id),
            authorityID: "helper",
            acceptedAt: now.addingTimeInterval(-60),
            expiresAt: now.addingTimeInterval(600)
        )

        let ubuntuAdmission = try #require(QualificationCampaignAdmissionPolicy.admission(
            for: ubuntu.routeIdentity,
            publicationGenerationID: UUID(),
            records: records,
            campaigns: [campaign],
            now: now
        ))
        let windowsAdmission = try #require(QualificationCampaignAdmissionPolicy.admission(
            for: windows.routeIdentity,
            publicationGenerationID: UUID(),
            records: records,
            campaigns: [campaign],
            now: now
        ))
        #expect(ubuntuAdmission.profileID == ubuntu.profileID)
        #expect(windowsAdmission.profileID == windows.profileID)
        #expect(Set(ubuntuAdmission.captureGenerationIDs).count == 2)
        #expect(Set(windowsAdmission.captureGenerationIDs).count == 2)

        let revokedWindowsQ2 = try records[3].revoked(
            at: now.addingTimeInterval(1),
            reason: "Windows answer route withdrawn"
        )
        let afterRevocation = [records[0], records[1], records[2], revokedWindowsQ2]
        #expect(QualificationCampaignAdmissionPolicy.admission(
            for: windows.routeIdentity,
            publicationGenerationID: UUID(),
            records: afterRevocation,
            campaigns: [campaign],
            now: now.addingTimeInterval(2)
        ) == nil)
        #expect(QualificationCampaignAdmissionPolicy.admission(
            for: ubuntu.routeIdentity,
            publicationGenerationID: UUID(),
            records: afterRevocation,
            campaigns: [campaign],
            now: now.addingTimeInterval(2)
        ) != nil)
    }

    @Test("campaign policy rejects profile mode answer recipe firmware candidate and topology drift")
    func campaignDimensionMismatchMatrix() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let campaignID = UUID()
        let dimensions = try campaignDimensions(
            campaignID: campaignID,
            family: .windows,
            profileID: UUID(),
            imageDigest: String(repeating: "3", count: 64),
            generationID: UUID(),
            installMode: .automated,
            unattendedBundleSHA256: String(repeating: "4", count: 64)
        )
        let records = [
            try makePassedRecord(gate: .q0, dimensions: dimensions, capturedAt: now.addingTimeInterval(-20)),
            try makePassedRecord(gate: .q2, dimensions: dimensions, capturedAt: now.addingTimeInterval(-10)),
        ]
        let campaign = QualificationCampaignRecord(
            id: campaignID,
            displayName: "Windows Automated exact route",
            evidenceRecordIDs: records.map(\.id),
            authorityID: "helper",
            acceptedAt: now.addingTimeInterval(-5),
            expiresAt: now.addingTimeInterval(100)
        )
        #expect(QualificationCampaignAdmissionPolicy.admission(
            for: dimensions.routeIdentity,
            publicationGenerationID: UUID(),
            records: records,
            campaigns: [campaign],
            now: now
        ) != nil)

        var variants: [QualificationEvidenceDimensions] = []
        var wrong = dimensions
        wrong.imageSHA256 = String(repeating: "5", count: 64)
        variants.append(wrong)
        wrong = dimensions
        wrong.profileID = UUID()
        variants.append(wrong)
        wrong = dimensions
        wrong.installMode = .manual
        wrong.unattendedBundleSHA256 = nil
        variants.append(wrong)
        wrong = dimensions
        wrong.unattendedBundleSHA256 = String(repeating: "6", count: 64)
        variants.append(wrong)
        wrong = dimensions
        wrong.recipeManifestSHA256 = String(repeating: "7", count: 64)
        variants.append(wrong)
        wrong = dimensions
        wrong.firmware = .legacyBIOS
        variants.append(wrong)
        wrong = dimensions
        wrong.secureBoot = true
        variants.append(wrong)
        wrong = dimensions
        wrong.packageSHA256 = String(repeating: "8", count: 64)
        variants.append(wrong)
        wrong = dimensions
        wrong.toolchainSHA256 = String(repeating: "9", count: 64)
        variants.append(wrong)
        wrong = dimensions
        wrong.topologySHA256 = String(repeating: "0", count: 64)
        variants.append(wrong)
        wrong = dimensions
        wrong.driverSetSHA256 = String(repeating: "b", count: 64)
        variants.append(wrong)

        for variant in variants {
            #expect(QualificationCampaignAdmissionPolicy.admission(
                for: variant.routeIdentity,
                publicationGenerationID: UUID(),
                records: records,
                campaigns: [campaign],
                now: now
            ) == nil)
        }
        #expect(QualificationCampaignAdmissionPolicy.admission(
            for: dimensions.routeIdentity,
            publicationGenerationID: UUID(),
            records: records,
            campaigns: [campaign],
            now: campaign.expiresAt ?? now
        ) == nil)
    }

    @Test("schema-2 records reject incomplete manifests and impossible firmware tuples")
    func schemaTwoCrossFieldValidation() throws {
        let dimensions = try makeDimensions()

        var invalid = dimensions
        invalid.recipeManifestSHA256 = nil
        #expect(throws: QualificationEvidenceContractError.self) {
            try invalid.validate(requireCampaignBinding: true)
        }

        invalid = dimensions
        invalid.providerManifestSHA256 = nil
        #expect(throws: QualificationEvidenceContractError.self) {
            try invalid.validate(requireCampaignBinding: true)
        }

        invalid = dimensions
        invalid.secureBoot = true
        invalid.firmware = .legacyBIOS
        #expect(throws: QualificationEvidenceContractError.self) {
            try invalid.validate(requireCampaignBinding: true)
        }

        invalid = dimensions
        invalid.clientArchitecture = .arm64
        #expect(throws: QualificationEvidenceContractError.self) {
            try invalid.validate(requireCampaignBinding: true)
        }
    }

    @Test("Legacy BIOS admission requires a known x86 client even when the campaign matches",
          arguments: MachineArchitecture.allCases)
    func legacyClientArchitecture(_ architecture: MachineArchitecture) throws {
        var dimensions = try makeDimensions()
        dimensions.firmware = .legacyBIOS
        dimensions.clientArchitecture = architecture
        let campaignID = try #require(dimensions.campaignID)
        let q0 = try makePassedRecord(gate: .q0, dimensions: dimensions)
        let q1 = try makePassedRecord(gate: .q1, dimensions: dimensions)
        let now = q1.capturedAt
        let campaign = QualificationCampaignRecord(
            id: campaignID, displayName: "BIOS fixture", evidenceRecordIDs: [q0.id, q1.id],
            authorityID: q0.authorityID, acceptedAt: now
        )
        let supported = architecture == .x86_64 || architecture == .i386
        #expect(q0.admits(dimensions, now: now) == supported)
        #expect(q1.admitsRoute(dimensions.routeIdentity, campaignID: campaignID, now: now) == supported)
        let admission = QualificationCampaignAdmissionPolicy.admission(
            for: dimensions.routeIdentity, publicationGenerationID: UUID(),
            records: [q0, q1], campaigns: [campaign], now: now
        )
        #expect((admission != nil) == supported)
    }

    @Test("passed record binds its boot manifest to retained artifacts and capture time")
    func recordBindsBootManifest() throws {
        let dimensions = try makeDimensions()
        let capturedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let bootArtifact = QualificationEvidenceArtifact(
            relativePath: "capture.pcap",
            sha256: String(repeating: "b", count: 64),
            byteCount: 512,
            classification: .headerOnlyCapture
        )
        let unrelatedArtifact = QualificationEvidenceArtifact(
            relativePath: "serial.log",
            sha256: String(repeating: "c", count: 64),
            byteCount: 128,
            classification: .serialLog
        )
        let boot = BootEvidenceManifest(
            captureFilter: "udp port 67",
            terminalOutcome: "DHCP observed",
            artifacts: [bootArtifact],
            capturedAt: capturedAt
        )
        var record = QualificationEvidenceRecord(
            gate: .q0,
            status: .passed,
            dimensions: dimensions,
            bootEvidence: boot,
            retainedArtifacts: [unrelatedArtifact],
            authorityID: "helper",
            capturedAt: capturedAt
        )

        #expect(throws: QualificationEvidenceContractError.self) {
            try record.validate(now: capturedAt)
        }

        record.retainedArtifacts = [bootArtifact]
        try record.validate(now: capturedAt)
        record.retainedArtifacts[0].byteCount += 1
        #expect(throws: QualificationEvidenceContractError.self) {
            try record.validate(now: capturedAt)
        }

        record.retainedArtifacts = [bootArtifact]
        record.bootEvidence?.capturedAt = capturedAt.addingTimeInterval(1)
        #expect(throws: QualificationEvidenceContractError.self) {
            try record.validate(now: capturedAt.addingTimeInterval(2))
        }
    }

    private func makeDimensions() throws -> QualificationEvidenceDimensions {
        let value = String(repeating: "a", count: 64)
        let dimensions = QualificationEvidenceDimensions(
            campaignID: UUID(),
            imageFamily: .ubuntu,
            imageSHA256: value,
            imageByteCount: 4_096,
            providerID: "ubuntu",
            providerManifestSHA256: value,
            recipeID: "ubuntu-manual",
            recipeManifestSHA256: value,
            appBuild: "27.0.0+1",
            helperBuild: "27.0.0+1",
            sourceCommit: String(repeating: "1", count: 40),
            packageSHA256: value,
            appSHA256: value,
            helperSHA256: value,
            toolchainSHA256: value,
            profileID: UUID(),
            profileRevision: 1,
            profileSHA256: value,
            generationID: UUID(),
            captureGenerationManifestSHA256: value,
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
        gate: QualificationGate = .q0,
        dimensions: QualificationEvidenceDimensions,
        capturedAt: Date = Date(timeIntervalSince1970: 1_700_000_000),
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
            gate: gate,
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

    private func campaignDimensions(
        campaignID: UUID,
        family: OperatingSystemFamily,
        profileID: UUID,
        imageDigest: String,
        generationID: UUID,
        installMode: BootInstallMode = .manual,
        unattendedBundleSHA256: String? = nil
    ) throws -> QualificationEvidenceDimensions {
        let digest = String(repeating: "a", count: 64)
        let dimensions = QualificationEvidenceDimensions(
            campaignID: campaignID,
            imageFamily: family,
            imageSHA256: imageDigest,
            imageByteCount: 4_096,
            providerID: family.rawValue,
            providerManifestSHA256: digest,
            recipeID: "\(family.rawValue)-recipe",
            recipeManifestSHA256: digest,
            appBuild: "0.1.0+98",
            helperBuild: "0.1.0+98",
            sourceCommit: String(repeating: "1", count: 40),
            packageSHA256: digest,
            appSHA256: digest,
            helperSHA256: digest,
            toolchainSHA256: digest,
            profileID: profileID,
            profileRevision: 7,
            profileSHA256: digest,
            generationID: generationID,
            captureGenerationManifestSHA256: digest,
            firmware: .uefiX64,
            secureBoot: false,
            machineIdentifier: "qemu-q35-tcg",
            topologySHA256: digest,
            clientArchitecture: .x86_64,
            installMode: installMode,
            unattendedBundleSHA256: unattendedBundleSHA256
        )
        try dimensions.validate(requireCampaignBinding: true)
        return dimensions
    }

    private func replacingGeneration(
        in dimensions: QualificationEvidenceDimensions,
        with generationID: UUID
    ) -> QualificationEvidenceDimensions {
        var copy = dimensions
        copy.generationID = generationID
        copy.captureGenerationManifestSHA256 = String(repeating: "e", count: 64)
        return copy
    }
}
