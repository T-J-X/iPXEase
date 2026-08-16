import Foundation
import Testing
@testable import PXECore

@Suite("Library source-observation identity contracts")
struct SourceObservationIdentityModelTests {
    private let sourceID = UUID(uuidString: "B1000000-0000-0000-0000-000000000001")!
    private let observationID = UUID(uuidString: "B1000000-0000-0000-0000-000000000002")!
    private let imageID = UUID(uuidString: "B1000000-0000-0000-0000-000000000003")!
    private let locationID = UUID(uuidString: "B1000000-0000-0000-0000-000000000004")!
    private let timestamp = Date(timeIntervalSince1970: 2_000_200_000)
    private let contentSHA256 = String(repeating: "a", count: 64)

    @Test("observation fingerprints are deterministic and bind every redacted metadata field")
    func fingerprintBinding() {
        let original = observation()
        let fingerprint = original.observationFingerprintSHA256
        #expect(observation().observationFingerprintSHA256 == fingerprint)
        #expect(fingerprint == "90b1e21a656d95133d0a862441e8f9abe077827b5f468bd9925c48abea2c644b")
        #expect(fingerprint.utf8.count == 64)

        var changes: [DiscoveredLibraryImage] = []
        var changed = original
        changed.sourceID = UUID()
        changes.append(changed)
        changed = original
        changed.id = UUID()
        changes.append(changed)
        changed = original
        changed.relativePath = "Linux/server.iso"
        changes.append(changed)
        changed = original
        changed.filename = "server.iso"
        changes.append(changed)
        changed = original
        changed.byteCount += 1
        changes.append(changed)
        changed = original
        changed.modificationDate.addTimeInterval(1)
        changes.append(changed)
        changed = original
        changed.fileResourceIdentifier = Data([0x10, 0x21])
        changes.append(changed)
        changed = original
        changed.volumeIdentifier = Data([0x30, 0x41])
        changes.append(changed)

        #expect(changes.allSatisfy { $0.observationFingerprintSHA256 != fingerprint })
    }

    @Test("current identities bind the observation while stale identities retain old evidence")
    func identityStateShapeAndBinding() throws {
        let current = observation()
        let unmatched = LibrarySourceObservationIdentity(
            state: .verifiedUnmatched,
            observationFingerprintSHA256: current.observationFingerprintSHA256,
            contentSHA256: contentSHA256,
            verifiedByteCount: current.byteCount,
            verifiedAt: timestamp
        )
        try unmatched.validate(for: current)

        let attached = LibrarySourceObservationIdentity(
            state: .attached,
            observationFingerprintSHA256: current.observationFingerprintSHA256,
            contentSHA256: contentSHA256,
            verifiedByteCount: current.byteCount,
            verifiedAt: timestamp,
            canonicalImageID: imageID,
            imageLocationID: locationID
        )
        try attached.validate(for: current)

        var wrongCurrentFingerprint = unmatched
        wrongCurrentFingerprint.observationFingerprintSHA256 = String(repeating: "b", count: 64)
        #expect(throws: LibrarySourceContractError.self) {
            try wrongCurrentFingerprint.validate(for: current)
        }

        var wrongCurrentSize = unmatched
        wrongCurrentSize.verifiedByteCount += 1
        #expect(throws: LibrarySourceContractError.self) {
            try wrongCurrentSize.validate(for: current)
        }

        let stale = LibrarySourceObservationIdentity(
            state: .stale,
            observationFingerprintSHA256: String(repeating: "b", count: 64),
            contentSHA256: contentSHA256,
            verifiedByteCount: current.byteCount + 1,
            verifiedAt: timestamp,
            canonicalImageID: imageID,
            imageLocationID: locationID
        )
        try stale.validate(for: current)

        var incompleteStale = stale
        incompleteStale.imageLocationID = nil
        #expect(throws: LibrarySourceContractError.self) {
            try incompleteStale.validate(for: current)
        }

        var uppercaseDigest = unmatched
        uppercaseDigest.contentSHA256 = String(repeating: "A", count: 64)
        #expect(throws: LibrarySourceContractError.self) {
            try uppercaseDigest.validate(for: current)
        }
    }

    @Test("bookmark and source-revision boundaries are exact and client shape is minimal")
    func requestBoundariesAndShape() throws {
        let maximumBookmark = Data(repeating: 0x5A, count: OpaqueBookmarkGrant.maximumBytes)
        let lowerBoundary = LibrarySourceObservationReconciliationRequest(
            sourceID: sourceID,
            observationID: observationID,
            expectedSourceRevision: 1,
            bookmarkData: maximumBookmark
        )
        try lowerBoundary.validate()
        #expect(lowerBoundary.bookmarkSHA256 == OpaqueBookmarkGrant.digest(maximumBookmark))

        let upperBoundary = LibrarySourceObservationReconciliationRequest(
            sourceID: sourceID,
            observationID: observationID,
            expectedSourceRevision: UInt64(Int64.max) - 1,
            bookmarkData: Data([0x01])
        )
        try upperBoundary.validate()

        let oversized = LibrarySourceObservationReconciliationRequest(
            sourceID: sourceID,
            observationID: observationID,
            expectedSourceRevision: 1,
            bookmarkData: Data(repeating: 0x5A, count: OpaqueBookmarkGrant.maximumBytes + 1)
        )
        #expect(throws: LibrarySourceContractError.self) { try oversized.validate() }

        var badDigest = upperBoundary
        badDigest.bookmarkSHA256 = String(repeating: "0", count: 64)
        #expect(throws: LibrarySourceContractError.self) { try badDigest.validate() }

        var exhaustedRevision = upperBoundary
        exhaustedRevision.expectedSourceRevision = UInt64(Int64.max)
        #expect(throws: LibrarySourceContractError.self) { try exhaustedRevision.validate() }

        var zeroRevision = upperBoundary
        zeroRevision.expectedSourceRevision = 0
        #expect(throws: LibrarySourceContractError.self) { try zeroRevision.validate() }

        let encoded = try JSONEncoder().encode(lowerBoundary)
        let object = try #require(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        #expect(Set(object.keys) == Set([
            "sourceID",
            "observationID",
            "expectedSourceRevision",
            "bookmarkData",
            "bookmarkSHA256",
            "intent",
            "preferMetadataVerification",
        ]))
        let json = String(decoding: encoded, as: UTF8.self)
        #expect(!json.contains("absolutePath"))
        #expect(!json.contains("contentSHA256"))
        #expect(!json.contains("canonicalImageID"))
        #expect(!json.contains("imageLocationID"))
    }

    @Test("results prove command, observation, revision, evidence, and disposition")
    func resultBinding() throws {
        let request = reconciliationRequest()
        let commandID = UUID()
        let result = LibrarySourceObservationReconciliationResult(
            commandID: commandID,
            sourceID: sourceID,
            observationID: observationID,
            sourceRevision: request.expectedSourceRevision + 1,
            observationFingerprintSHA256: observation().observationFingerprintSHA256,
            contentSHA256: contentSHA256,
            verifiedByteCount: observation().byteCount,
            verifiedAt: timestamp,
            disposition: .attached,
            canonicalImageID: imageID,
            imageLocationID: locationID,
            catalogRevision: UInt64(Int64.max)
        )
        try result.validate(commandID: commandID, for: request)
        #expect(result.identity.state == .attached)

        var wrongCommand = result
        wrongCommand.commandID = UUID()
        #expect(throws: LibrarySourceContractError.self) {
            try wrongCommand.validate(commandID: commandID, for: request)
        }

        var wrongObservation = result
        wrongObservation.observationID = UUID()
        #expect(throws: LibrarySourceContractError.self) {
            try wrongObservation.validate(commandID: commandID, for: request)
        }

        var wrongRevision = result
        wrongRevision.sourceRevision = request.expectedSourceRevision
        #expect(throws: LibrarySourceContractError.self) {
            try wrongRevision.validate(commandID: commandID, for: request)
        }

        var incompleteAttachment = result
        incompleteAttachment.imageLocationID = nil
        #expect(throws: LibrarySourceContractError.self) {
            try incompleteAttachment.validate(commandID: commandID, for: request)
        }

        var zeroCatalogRevision = result
        zeroCatalogRevision.catalogRevision = 0
        #expect(throws: LibrarySourceContractError.self) {
            try zeroCatalogRevision.validate(commandID: commandID, for: request)
        }

        var unmatched = result
        unmatched.disposition = .verifiedUnmatched
        unmatched.canonicalImageID = nil
        unmatched.imageLocationID = nil
        try unmatched.validate(commandID: commandID, for: request)
        #expect(unmatched.identity.state == .verifiedUnmatched)
    }

    @Test("referenced admission requires prior verification evidence and binds the committed result")
    func referencedAdmissionBinding() throws {
        let currentObservation = observation()
        let evidence = LibrarySourceObservationAdmissionEvidence(
            observationFingerprintSHA256: currentObservation.observationFingerprintSHA256,
            contentSHA256: contentSHA256,
            verifiedByteCount: currentObservation.byteCount
        )
        let request = LibrarySourceObservationReconciliationRequest(
            sourceID: sourceID,
            observationID: observationID,
            expectedSourceRevision: 7,
            bookmarkData: Data([0x01, 0x02, 0x03]),
            intent: .addReference,
            admissionEvidence: evidence
        )
        try request.validate()

        var missingEvidence = request
        missingEvidence.admissionEvidence = nil
        #expect(throws: LibrarySourceContractError.self) { try missingEvidence.validate() }

        var verifyOnlyWithEvidence = request
        verifyOnlyWithEvidence.intent = .verifyOnly
        #expect(throws: LibrarySourceContractError.self) { try verifyOnlyWithEvidence.validate() }

        var invalidEvidence = request
        invalidEvidence.admissionEvidence?.verifiedByteCount = 0
        #expect(throws: LibrarySourceContractError.self) { try invalidEvidence.validate() }

        let commandID = UUID()
        let admitted = LibrarySourceObservationReconciliationResult(
            commandID: commandID,
            sourceID: sourceID,
            observationID: observationID,
            sourceRevision: request.expectedSourceRevision + 1,
            observationFingerprintSHA256: evidence.observationFingerprintSHA256,
            contentSHA256: evidence.contentSHA256,
            verifiedByteCount: evidence.verifiedByteCount,
            verifiedAt: timestamp,
            disposition: .admittedReferenced,
            canonicalImageID: imageID,
            imageLocationID: locationID,
            catalogRevision: 1
        )
        try admitted.validate(commandID: commandID, for: request)
        #expect(admitted.identity.state == .attached)

        var wrongEvidenceResult = admitted
        wrongEvidenceResult.contentSHA256 = String(repeating: "b", count: 64)
        #expect(throws: LibrarySourceContractError.self) {
            try wrongEvidenceResult.validate(commandID: commandID, for: request)
        }

        var unmatchedResult = admitted
        unmatchedResult.disposition = .verifiedUnmatched
        unmatchedResult.canonicalImageID = nil
        unmatchedResult.imageLocationID = nil
        #expect(throws: LibrarySourceContractError.self) {
            try unmatchedResult.validate(commandID: commandID, for: request)
        }

        #expect(throws: LibrarySourceContractError.self) {
            try admitted.validate(commandID: commandID, for: reconciliationRequest())
        }
    }

    @Test("optional identity round-trips without adding bookmark authority to observations")
    func identityRoundTripAndRedaction() throws {
        var discovered = observation()
        discovered.identity = LibrarySourceObservationIdentity(
            state: .attached,
            observationFingerprintSHA256: discovered.observationFingerprintSHA256,
            contentSHA256: contentSHA256,
            verifiedByteCount: discovered.byteCount,
            verifiedAt: timestamp,
            canonicalImageID: imageID,
            imageLocationID: locationID
        )
        try discovered.validateForPersistence()
        let data = try JSONEncoder().encode(discovered)
        let decoded = try JSONDecoder().decode(DiscoveredLibraryImage.self, from: data)
        let json = String(decoding: data, as: UTF8.self)
        #expect(decoded == discovered)
        #expect(!json.contains("bookmarkData"))
        #expect(!json.contains("bookmarkSHA256"))
        #expect(!json.contains("absolutePath"))

        let legacy = observation()
        let legacyData = try JSONEncoder().encode(legacy)
        #expect(try JSONDecoder().decode(DiscoveredLibraryImage.self, from: legacyData).identity == nil)
    }

    private func observation() -> DiscoveredLibraryImage {
        DiscoveredLibraryImage(
            id: observationID,
            sourceID: sourceID,
            relativePath: "Linux/desktop.iso",
            filename: "desktop.iso",
            byteCount: 4_294_967_296,
            modificationDate: timestamp.addingTimeInterval(-10),
            fileResourceIdentifier: Data([0x10, 0x20]),
            volumeIdentifier: Data([0x30, 0x40]),
            discoveredAt: timestamp.addingTimeInterval(-5),
            lastSeenAt: timestamp
        )
    }

    private func reconciliationRequest() -> LibrarySourceObservationReconciliationRequest {
        LibrarySourceObservationReconciliationRequest(
            sourceID: sourceID,
            observationID: observationID,
            expectedSourceRevision: 7,
            bookmarkData: Data([0x01, 0x02, 0x03])
        )
    }
}
