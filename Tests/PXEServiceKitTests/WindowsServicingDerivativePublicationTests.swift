import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Unqualified Windows derivative generation authority")
struct WindowsServicingDerivativePublicationTests {
    @Test("ordinary publication and rollback cannot reuse a derivative-bearing generation")
    func normalReaderHasNoCaptureAuthority() throws {
        let binding = try facts()
        let manifest = try generation(binding: binding)
        #expect(throws: ServiceError.self) {
            try BootScriptPublisher.validateWindowsDerivativeManifestAuthority(manifest, verifiedCaptureBinding: nil)
        }
        let normal = try generation(binding: binding, kind: .normal)
        #expect(throws: ServiceError.self) {
            try BootScriptPublisher.validateWindowsDerivativeManifestAuthority(normal, verifiedCaptureBinding: binding)
        }
    }

    @Test("capture needs the exact binding and serviced WIM bytes, with no campaign admission")
    func exactCaptureBinding() throws {
        let binding = try facts()
        let manifest = try generation(binding: binding)
        try BootScriptPublisher.validateWindowsDerivativeManifestAuthority(manifest, verifiedCaptureBinding: binding)
        let foreign = try facts(output: String(repeating: "f", count: 64))
        #expect(throws: ServiceError.self) {
            try BootScriptPublisher.validateWindowsDerivativeManifestAuthority(manifest, verifiedCaptureBinding: foreign)
        }
        let wrongWIM = try generation(binding: binding, outputSHA256: binding.inputWIMSHA256)
        #expect(throws: WindowsServicingError.invalidOutput) {
            try BootScriptPublisher.validateWindowsDerivativeManifestAuthority(wrongWIM, verifiedCaptureBinding: binding)
        }
    }

    @Test("schema 5 readers refuse the new derivative identity while legacy normal generations stay readable")
    func readerCompatibility() throws {
        let derivative = try generation(binding: facts())
        #expect(throws: ServiceError.self) { try derivative.requireReaderSupport([2, 3, 4, 5]) }
        try derivative.requireReaderSupport(BootGenerationManifest.supportedSchemaVersions)
        let predecessor = try generation(binding: nil, kind: .normal, schema: 5)
        try predecessor.requireReaderSupport([2, 3, 4, 5])
        try predecessor.requireReaderSupport(BootGenerationManifest.supportedSchemaVersions)
        try BootScriptPublisher.validateWindowsDerivativeManifestAuthority(predecessor, verifiedCaptureBinding: nil)
    }

    @Test("a derivative binding cannot be smuggled into a predecessor schema")
    func predecessorSchemaCannotCarryDerivative() throws {
        let malformed = try generation(binding: facts(), schema: 5)
        #expect(throws: ServiceError.self) {
            try malformed.requireReaderSupport(BootGenerationManifest.supportedSchemaVersions)
        }
    }

    @Test("larger derived WIMs reserve the increase and smaller WIMs retain conservative capacity")
    func derivedSnapshotCapacity() throws {
        let binding = try facts()
        let image = ManagedBootImage(id: binding.imageID, originalFilename: "synthetic.iso",
            storedFilename: "synthetic.iso", byteCount: binding.sourceImageByteCount,
            sha256: binding.sourceImageSHA256, importedAt: Date(),
            classification: ISOClassification(family: .windows11, displayName: "Synthetic Windows",
                architecture: .x86_64, supportedFirmware: [.uefiX64], requiredRelativePaths: ["sources/boot.wim"]),
            state: .ready, extractedAssetIntegrity: [ExtractedAssetIntegrityRecord(
                relativePath: "sources/boot.wim", byteCount: binding.inputWIMByteCount, sha256: binding.inputWIMSHA256)])
        let catalog = ImageCatalog(revision: binding.catalogRevision, images: [image])
        let original = try BootScriptPublisher.worstCaseSnapshotByteCount(for: catalog)
        #expect(try BootScriptPublisher.worstCaseSnapshotByteCount(for: catalog,
            windowsServicingDerivative: binding) == original + 256)
        #expect(try BootScriptPublisher.worstCaseSnapshotByteCount(for: catalog,
            windowsServicingDerivative: facts(outputBytes: 256)) == original)
        let unrelated = ImageCatalog(revision: binding.catalogRevision + 1, images: [image])
        #expect(throws: ServiceError.self) {
            try BootScriptPublisher.worstCaseSnapshotByteCount(for: unrelated, windowsServicingDerivative: binding)
        }
    }

    private func facts(output: String = String(repeating: "c", count: 64), outputBytes: Int64 = 768) throws -> WindowsServicingQualificationDerivativeBinding {
        let payload: [String: Any] = [
            "candidateID": "01111111-1111-4111-8111-111111111111",
            "imageID": "02222222-2222-4222-8222-222222222222",
            "profileID": "03333333-3333-4333-8333-333333333333",
            "catalogRevision": 7, "profileRevision": 4,
            "sourceImageSHA256": String(repeating: "a", count: 64), "sourceImageByteCount": 4_096,
            "inputWIMSHA256": String(repeating: "b", count: 64), "inputWIMByteCount": 512,
            "outputWIMSHA256": output, "outputWIMByteCount": outputBytes,
            "manifestSHA256": String(repeating: "d", count: 64),
            "receiptSHA256": String(repeating: "e", count: 64),
            "workerPublicKeySHA256": String(repeating: "f", count: 64)
        ]
        let binding = try JSONDecoder().decode(WindowsServicingQualificationDerivativeBinding.self,
            from: JSONSerialization.data(withJSONObject: payload))
        try binding.validate()
        return binding
    }

    private func generation(binding: WindowsServicingQualificationDerivativeBinding?,
        kind: BootGenerationKind = .qualificationCapture, schema: Int = 6,
        outputSHA256: String? = nil) throws -> BootGenerationManifest {
        BootGenerationManifest(schemaVersion: schema, generationID: UUID(), operationID: nil,
            createdAt: Date(), catalogSchemaVersion: ImageCatalog.currentSchemaVersion,
            catalogRevision: binding?.catalogRevision ?? 7, catalogSHA256: String(repeating: "a", count: 64),
            endpoint: try HTTPServerEndpoint(address: IPv4Address("192.0.2.80"), port: 8080),
            imageIDs: binding.map { [$0.imageID] } ?? [], profileIDs: binding.map { [$0.profileID] } ?? [],
            menuEntries: [], menuDefaultEntryID: nil, menuTimeoutMilliseconds: 5_000,
            publicationKind: kind, qualificationRequiredProfileIDs: [], qualificationAdmissions: [],
            catalogueSnapshot: nil, windowsServicingDerivative: binding, scripts: [],
            assets: binding.map { [BootGenerationAsset(
                route: "/assets/\($0.imageID.uuidString)/sources/boot.wim",
                relativePath: "Payloads/\($0.imageID.uuidString)/assets/sources/boot.wim",
                byteCount: $0.outputWIMByteCount, sha256: outputSHA256 ?? $0.outputWIMSHA256)] } ?? [])
    }
}
