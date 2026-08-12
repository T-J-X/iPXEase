import Foundation
import Testing
@testable import PXECore

@Suite("Referenced image preparation contracts")
struct ReferencedImagePreparationModelTests {
    private let imageID = UUID(uuidString: "C1000000-0000-0000-0000-000000000001")!
    private let referencedLocationID = UUID(uuidString: "C1000000-0000-0000-0000-000000000002")!
    private let managedLocationID = UUID(uuidString: "C1000000-0000-0000-0000-000000000003")!
    private let sourceID = UUID(uuidString: "C1000000-0000-0000-0000-000000000004")!
    private let observationID = UUID(uuidString: "C1000000-0000-0000-0000-000000000005")!
    private let profileID = UUID(uuidString: "C1000000-0000-0000-0000-000000000006")!
    private let fingerprint = String(repeating: "a", count: 64)
    private let contentSHA256 = String(repeating: "b", count: 64)

    @Test("request is descriptor-bound, pathless, normalized, and Codable")
    func requestShapeAndRoundTrip() throws {
        let request = request(preferredDisplayName: "  Ubuntu Server  ")
        try request.validate()
        #expect(request.createInitialProfile)
        #expect(request.preferredDisplayName == "Ubuntu Server")

        let data = try JSONEncoder().encode(request)
        #expect(try JSONDecoder().decode(ReferencedImagePreparationRequest.self, from: data) == request)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == Set([
            "imageID",
            "referencedLocationID",
            "expectedCatalogRevision",
            "sourceID",
            "observationID",
            "expectedSourceRevision",
            "observationFingerprintSHA256",
            "expectedSHA256",
            "expectedByteCount",
            "createInitialProfile",
            "preferredDisplayName",
        ]))
        let json = String(decoding: data, as: UTF8.self)
        #expect(!json.contains("bookmark"))
        #expect(!json.contains("absolutePath"))
    }

    @Test("request validates identifiers, revisions, evidence, size, and display name")
    func requestValidation() throws {
        let valid = request()
        try valid.validate()

        var invalid = valid
        invalid.imageID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
        #expect(throws: ReferencedImagePreparationContractError.self) { try invalid.validate() }

        invalid = valid
        invalid.expectedCatalogRevision = 0
        #expect(throws: ReferencedImagePreparationContractError.self) { try invalid.validate() }

        invalid = valid
        invalid.expectedSourceRevision = UInt64(Int64.max)
        #expect(throws: ReferencedImagePreparationContractError.self) { try invalid.validate() }

        invalid = valid
        invalid.observationFingerprintSHA256 = String(repeating: "A", count: 64)
        #expect(throws: ReferencedImagePreparationContractError.self) { try invalid.validate() }

        invalid = valid
        invalid.expectedSHA256 = String(repeating: "0", count: 63)
        #expect(throws: ReferencedImagePreparationContractError.self) { try invalid.validate() }

        invalid = valid
        invalid.expectedByteCount = 0
        #expect(throws: ReferencedImagePreparationContractError.self) { try invalid.validate() }

        invalid = valid
        invalid.preferredDisplayName = String(repeating: "x", count: 121)
        #expect(throws: ReferencedImagePreparationContractError.self) { try invalid.validate() }

        invalid = valid
        invalid.preferredDisplayName = "Ubuntu\nServer"
        #expect(throws: ReferencedImagePreparationContractError.self) { try invalid.validate() }

        invalid = valid
        invalid.preferredDisplayName = " Ubuntu Server "
        #expect(throws: ReferencedImagePreparationContractError.self) { try invalid.validate() }
    }

    @Test("result proves exact managed-copy identity, revisions, status, and profile")
    func resultBinding() throws {
        let request = request()
        let commandID = UUID()
        let result = result(commandID: commandID, request: request)
        try result.validate(commandID: commandID, for: request)

        let roundTrip = try JSONDecoder().decode(
            ReferencedImagePreparationResult.self,
            from: JSONEncoder().encode(result)
        )
        #expect(roundTrip == result)

        var invalid = result
        invalid.commandID = UUID()
        #expect(throws: ReferencedImagePreparationContractError.self) {
            try invalid.validate(commandID: commandID, for: request)
        }

        invalid = result
        invalid.referencedLocationID = UUID()
        #expect(throws: ReferencedImagePreparationContractError.self) {
            try invalid.validate(commandID: commandID, for: request)
        }

        invalid = result
        invalid.managedLocationID = referencedLocationID
        #expect(throws: ReferencedImagePreparationContractError.self) {
            try invalid.validate(commandID: commandID, for: request)
        }

        invalid = result
        invalid.sourceRevision += 1
        #expect(throws: ReferencedImagePreparationContractError.self) {
            try invalid.validate(commandID: commandID, for: request)
        }

        invalid = result
        invalid.catalogRevision += 1
        #expect(throws: ReferencedImagePreparationContractError.self) {
            try invalid.validate(commandID: commandID, for: request)
        }

        invalid = result
        invalid.contentSHA256 = String(repeating: "c", count: 64)
        #expect(throws: ReferencedImagePreparationContractError.self) {
            try invalid.validate(commandID: commandID, for: request)
        }

        invalid = result
        invalid.storedFilename = "../ubuntu.iso"
        #expect(throws: ReferencedImagePreparationContractError.self) {
            try invalid.validate(commandID: commandID, for: request)
        }

        invalid = result
        invalid.status = .importing
        #expect(throws: ReferencedImagePreparationContractError.self) {
            try invalid.validate(commandID: commandID, for: request)
        }

        invalid = result
        invalid.profileID = nil
        #expect(throws: ReferencedImagePreparationContractError.self) {
            try invalid.validate(commandID: commandID, for: request)
        }
    }

    @Test("non-Ready commits cannot claim a boot profile")
    func actionRequiredProfileBinding() throws {
        var request = request()
        request.createInitialProfile = false
        var result = result(commandID: UUID(), request: request)
        result.status = .actionRequired
        result.profileID = nil
        try result.validate(commandID: result.commandID, for: request)

        result.profileID = profileID
        #expect(throws: ReferencedImagePreparationContractError.self) {
            try result.validate(commandID: result.commandID, for: request)
        }

        result.status = .ready
        #expect(throws: ReferencedImagePreparationContractError.self) {
            try result.validate(commandID: result.commandID, for: request)
        }
    }

    @Test("reference-in-place receipts forbid managed claims and round-trip")
    func referenceInPlaceBindingAndRoundTrip() throws {
        let request = request()
        let commandID = UUID()
        let result = ReferencedImagePreparationResult(
            commandID: commandID,
            imageID: request.imageID,
            referencedLocationID: request.referencedLocationID,
            managedLocationID: ReferencedImagePreparationResult.referenceOnlyManagedLocationID,
            sourceID: request.sourceID,
            observationID: request.observationID,
            sourceRevision: request.expectedSourceRevision,
            observationFingerprintSHA256: request.observationFingerprintSHA256,
            contentSHA256: request.expectedSHA256,
            verifiedByteCount: request.expectedByteCount,
            storedFilename: "",
            catalogRevision: request.expectedCatalogRevision,
            status: .actionRequired,
            storageMode: .referenceInPlace
        )
        try result.validate(commandID: commandID, for: request)
        let roundTrip = try JSONDecoder().decode(
            ReferencedImagePreparationResult.self,
            from: JSONEncoder().encode(result)
        )
        #expect(roundTrip == result)

        var invalid = result
        invalid.storageMode = .managedCopy
        #expect(throws: ReferencedImagePreparationContractError.self) {
            try invalid.validate(commandID: commandID, for: request)
        }

        var legacyData = try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(self.result(commandID: commandID, request: request))
        ) as! [String: Any]
        legacyData.removeValue(forKey: "storageMode")
        let legacyBytes = try JSONSerialization.data(withJSONObject: legacyData)
        let legacyRoundTrip = try JSONDecoder().decode(
            ReferencedImagePreparationResult.self,
            from: legacyBytes
        )
        #expect(legacyRoundTrip.storageMode == .managedCopy)
    }

    @Test("catalog operation kinds expose preparation separately from generic import")
    func preparationOperationKind() {
        #expect(CatalogOperationKind.prepareReferencedImage.rawValue == "prepareReferencedImage")
        #expect(CatalogOperationKind.allCases.contains(.prepareReferencedImage))
    }

    @Test("catalog publication receipts remain retryable after a durable metadata commit")
    func publicationOperationKindAndRetryShape() throws {
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        let operation = CatalogOperation(
            id: UUID(),
            kind: .publishCatalog,
            phase: .awaitingAction,
            requestedAt: now,
            updatedAt: now.addingTimeInterval(1),
            progressCompleted: 1,
            progressTotal: 2,
            message: "Catalog committed; publication retry pending.",
            failureCode: "publicationRetryPending",
            isRetryable: true
        )
        try operation.validateForPersistence()
        #expect(operation.kind.rawValue == "publishCatalog")
        #expect(operation.phase == .awaitingAction)
        #expect(operation.isRetryable)
        #expect(CatalogOperationKind.allCases.contains(.publishCatalog))
    }

    private func request(preferredDisplayName: String? = nil) -> ReferencedImagePreparationRequest {
        ReferencedImagePreparationRequest(
            imageID: imageID,
            referencedLocationID: referencedLocationID,
            expectedCatalogRevision: 17,
            sourceID: sourceID,
            observationID: observationID,
            expectedSourceRevision: 9,
            observationFingerprintSHA256: fingerprint,
            expectedSHA256: contentSHA256,
            expectedByteCount: 6_655_619_072,
            preferredDisplayName: preferredDisplayName
        )
    }

    private func result(
        commandID: UUID,
        request: ReferencedImagePreparationRequest
    ) -> ReferencedImagePreparationResult {
        ReferencedImagePreparationResult(
            commandID: commandID,
            imageID: request.imageID,
            referencedLocationID: request.referencedLocationID,
            managedLocationID: managedLocationID,
            sourceID: request.sourceID,
            observationID: request.observationID,
            sourceRevision: request.expectedSourceRevision,
            observationFingerprintSHA256: request.observationFingerprintSHA256,
            contentSHA256: request.expectedSHA256,
            verifiedByteCount: request.expectedByteCount,
            storedFilename: "ubuntu-24.04-live-server-amd64.iso",
            catalogRevision: request.expectedCatalogRevision + 1,
            status: .ready,
            profileID: profileID
        )
    }
}
