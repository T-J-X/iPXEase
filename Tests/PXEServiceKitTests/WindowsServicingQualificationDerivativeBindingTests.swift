import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Windows servicing capture derivative facts")
struct WindowsServicingQualificationDerivativeBindingTests {
    @Test("binding keeps original ISO and WIM facts separate from the serviced output")
    func keepsOriginalInputIdentity() throws {
        let candidate = try makeCandidate()
        let binding = try WindowsServicingQualificationDerivativeBinding(candidate: candidate)
        #expect(binding.candidateID == candidate.id)
        #expect(binding.imageID == candidate.manifest.scope.imageID)
        #expect(binding.profileID == candidate.manifest.scope.profileID)
        #expect(binding.catalogRevision == 17)
        #expect(binding.profileRevision == 4)
        #expect(binding.sourceImageSHA256 == digest("a"))
        #expect(binding.sourceImageByteCount == 4_096)
        #expect(binding.inputWIMSHA256 == digest("b"))
        #expect(binding.inputWIMByteCount == 512)
        #expect(binding.outputWIMSHA256 == digest("c"))
        #expect(binding.outputWIMByteCount == 768)
        #expect(binding.inputWIMSHA256 != binding.outputWIMSHA256)
        #expect(binding.manifestSHA256 == (try WindowsServicingEncoding.digest(candidate.manifest)))
        #expect(binding.receiptSHA256 == WindowsServicingEncoding.sha256(candidate.workerResultPayload))
        try binding.validate(reference: .init(id: candidate.id, expectedOutputSHA256: candidate.output.sha256,
            expectedReceiptSHA256: candidate.receiptSHA256))
    }

    @Test("binding encoding is deterministic, roundtrips, and carries facts without resource paths")
    func stableFactsOnlyIdentity() throws {
        let binding = try WindowsServicingQualificationDerivativeBinding(candidate: makeCandidate())
        let data = try WindowsServicingEncoding.data(binding)
        #expect(try JSONDecoder().decode(WindowsServicingQualificationDerivativeBinding.self, from: data) == binding)
        #expect(try binding.identitySHA256 == WindowsServicingEncoding.sha256(data))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == Set([
            "candidateID", "imageID", "profileID", "catalogRevision", "profileRevision",
            "sourceImageSHA256", "sourceImageByteCount", "inputWIMSHA256", "inputWIMByteCount",
            "outputWIMSHA256", "outputWIMByteCount", "manifestSHA256", "receiptSHA256", "workerPublicKeySHA256"
        ]))
    }

    @Test("original input mutation and mismatched candidate output or receipt are rejected",
          arguments: ["id", "manifest", "input-before", "input-after", "output", "payload", "receipt", "input-path", "output-path", "schema"])
    func rejectsInconsistentCandidate(_ reason: String) throws {
        var candidate = try makeCandidate()
        let receipt = candidate.receipt
        switch reason {
        case "id": candidate = replacing(candidate, id: UUID())
        case "manifest": candidate = try makeCandidate(mutateReceipt: { $0.challenge.manifestSHA256 = digest("f") })
        case "input-before": candidate = try makeCandidate(mutateReceipt: { $0.inputSHA256Before = digest("f") })
        case "input-after": candidate = try makeCandidate(mutateReceipt: { $0.inputSHA256After = digest("f") })
        case "output": candidate = replacing(candidate, output: .init(relativePath: "derived.wim", byteCount: 768, sha256: digest("f")))
        case "payload": candidate = replacing(candidate, workerResultPayload: Data("changed payload".utf8))
        case "receipt": candidate = replacing(candidate, receiptSHA256: digest("f"))
        case "input-path": candidate = try makeCandidate(mutateManifest: { $0.input.relativePath = "boot.wim" })
        case "output-path": candidate = try makeCandidate(mutateReceipt: { $0.output.relativePath = "original.wim" })
        case "schema": candidate = try makeCandidate(mutateManifest: { $0.schemaVersion = 0 })
        default: Issue.record("Unknown inconsistency fixture")
        }
        #expect(receipt.inputSHA256Before == receipt.inputSHA256After)
        #expect(throws: (any Error).self) { _ = try WindowsServicingQualificationDerivativeBinding(candidate: candidate) }
    }

    @Test("old missing fields, noncanonical digests and invalid bounds cannot self-attest a binding",
          arguments: ["old-source", "old-profile", "zero-id", "uppercase", "short-hash", "source-zero", "source-limit", "input-zero", "input-limit", "output-limit", "same-output", "profile-zero", "profile-limit", "catalog-limit"])
    func rejectsMalformedDecodedBinding(_ reason: String) throws {
        let binding = try WindowsServicingQualificationDerivativeBinding(candidate: makeCandidate())
        var object = try #require(try JSONSerialization.jsonObject(with: WindowsServicingEncoding.data(binding)) as? [String: Any])
        switch reason {
        case "old-source": object.removeValue(forKey: "sourceImageSHA256")
        case "old-profile": object.removeValue(forKey: "profileRevision")
        case "zero-id": object["imageID"] = PXECoreContractIdentifiers.zeroUUID.uuidString
        case "uppercase": object["outputWIMSHA256"] = digest("C")
        case "short-hash": object["receiptSHA256"] = "abc"
        case "source-zero": object["sourceImageByteCount"] = 0
        case "source-limit": object["sourceImageByteCount"] = Int64(64 * 1_024 * 1_024 * 1_024) + 1
        case "input-zero": object["inputWIMByteCount"] = 0
        case "input-limit": object["inputWIMByteCount"] = WindowsServicingPreparation.maximumWIMBytes + 1
        case "output-limit": object["outputWIMByteCount"] = WindowsServicingPreparation.maximumWIMBytes + 1
        case "same-output": object["outputWIMSHA256"] = binding.inputWIMSHA256
        case "profile-zero": object["profileRevision"] = 0
        case "profile-limit": object["profileRevision"] = NSNumber(value: UInt64(Int64.max) + 1)
        case "catalog-limit": object["catalogRevision"] = NSNumber(value: UInt64(Int64.max) + 1)
        default: Issue.record("Unknown malformed fixture")
        }
        let malformed = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: (any Error).self) {
            let decoded = try JSONDecoder().decode(WindowsServicingQualificationDerivativeBinding.self, from: malformed)
            try decoded.validate()
            _ = try decoded.identitySHA256
        }
    }

    @Test("identity changes for exact output, receipt, profile, source and worker bindings",
          arguments: ["output", "output-bytes", "receipt", "profile", "source", "source-bytes", "catalog", "input", "worker"])
    func identityTracksExactFacts(_ reason: String) throws {
        let original = try WindowsServicingQualificationDerivativeBinding(candidate: makeCandidate())
        let candidate: WindowsServicingCandidateReview
        switch reason {
        case "output": candidate = try makeCandidate(mutateReceipt: { $0.output.sha256 = digest("f") })
        case "output-bytes": candidate = try makeCandidate(mutateReceipt: { $0.output.byteCount += 1 })
        case "receipt": candidate = try makeCandidate(mutateReceipt: { $0.contextSHA256 = digest("f") })
        case "profile": candidate = try makeCandidate(mutateManifest: { $0.scope.sourceProfileRevision += 1 })
        case "source": candidate = try makeCandidate(mutateManifest: { $0.scope.sourceImageSHA256 = digest("f") })
        case "source-bytes": candidate = try makeCandidate(mutateManifest: { $0.scope.sourceImageByteCount += 1 })
        case "catalog": candidate = try makeCandidate(mutateManifest: { $0.scope.catalogRevision += 1 })
        case "input": candidate = try makeCandidate(mutateManifest: { $0.input.sha256 = digest("f") })
        case "worker": candidate = replacing(try makeCandidate(), workerPublicKeySHA256: digest("f"))
        default: throw FixtureFailure.unknownVariant
        }
        let changed = try WindowsServicingQualificationDerivativeBinding(candidate: candidate)
        #expect(try changed.identitySHA256 != original.identitySHA256)
    }

    @Test("reference cannot substitute a different derivative, output or receipt",
          arguments: ["id", "output", "receipt", "uppercase", "zero-id"])
    func referenceConsistency(_ reason: String) throws {
        let candidate = try makeCandidate()
        let binding = try WindowsServicingQualificationDerivativeBinding(candidate: candidate)
        let reference = WindowsServicingQualificationCandidateReference(
            id: reason == "zero-id" ? PXECoreContractIdentifiers.zeroUUID : reason == "id" ? UUID() : candidate.id,
            expectedOutputSHA256: reason == "uppercase" ? digest("C") : reason == "output" ? digest("f") : candidate.output.sha256,
            expectedReceiptSHA256: reason == "receipt" ? digest("f") : candidate.receiptSHA256)
        #expect(throws: (any Error).self) { try binding.validate(reference: reference) }
    }

    private func digest(_ character: Character) -> String { String(repeating: String(character), count: 64) }

    /// Fully in-memory unsigned fixtures. Successful fact construction is not
    /// worker signature verification, WIM inspection or qualification evidence.
    private func makeCandidate(mutateManifest: (inout WindowsServicingManifest) -> Void = { _ in },
                               mutateReceipt: (inout WindowsServicingWorkerResult) -> Void = { _ in }) throws -> WindowsServicingCandidateReview {
        let candidateID = UUID(uuidString: "10000000-0000-0000-0000-000000000001")!
        let scope = WindowsServicingScope(imageID: UUID(uuidString: "20000000-0000-0000-0000-000000000001")!,
            profileID: UUID(uuidString: "30000000-0000-0000-0000-000000000001")!, catalogRevision: 17,
            generationID: UUID(uuidString: "40000000-0000-0000-0000-000000000001")!, hardwareEvidenceSHA256: digest("d"),
            sourceImageSHA256: digest("a"), sourceImageByteCount: 4_096, sourceProfileRevision: 4,
            hardwareEvidenceReviewedAt: 1_700_000_000, hardwareEvidenceExpiresAt: 1_700_003_600,
            target: .init(architecture: .x86_64, operatingSystem: "Synthetic Windows x64", hardwareIDs: ["PCI\\VEN_ABCD&DEV_1234"]))
        let target = WindowsServicingWIMTarget(index: 2, architecture: .x86_64, build: 26_100, servicingBuild: 1,
            edition: "WindowsPE", imageName: "Synthetic Setup", installationType: "WindowsPE")
        var manifest = WindowsServicingManifest(jobID: candidateID, scope: scope,
            input: .init(relativePath: "input.wim", byteCount: 512, sha256: digest("b")), target: target, packages: [])
        mutateManifest(&manifest)
        var receipt = WindowsServicingWorkerResult(challenge: .init(jobID: candidateID,
            nonce: UUID(uuidString: "50000000-0000-0000-0000-000000000001")!, manifestSHA256: try WindowsServicingEncoding.digest(manifest)),
            contextSHA256: digest("e"), inputSHA256Before: manifest.input.sha256, inputSHA256After: manifest.input.sha256,
            output: .init(relativePath: "derived.wim", byteCount: 768, sha256: digest("c")),
            target: manifest.target, signers: [], installedDrivers: [], logs: [])
        mutateReceipt(&receipt)
        let payload = try WindowsServicingEncoding.data(receipt)
        return WindowsServicingCandidateReview(id: candidateID, manifest: manifest, receipt: receipt, output: receipt.output,
            receiptSHA256: WindowsServicingEncoding.sha256(payload), workerPublicKeySHA256: digest("d"),
            workerResultPayload: payload, workerResultSignature: Data(), workerContextPayload: Data(), workerContextSignature: Data())
    }

    private func replacing(_ candidate: WindowsServicingCandidateReview, id: UUID? = nil,
                           output: WindowsServicingFile? = nil, receiptSHA256: String? = nil,
                           workerPublicKeySHA256: String? = nil, workerResultPayload: Data? = nil) -> WindowsServicingCandidateReview {
        WindowsServicingCandidateReview(id: id ?? candidate.id, manifest: candidate.manifest, receipt: candidate.receipt,
            output: output ?? candidate.output, receiptSHA256: receiptSHA256 ?? candidate.receiptSHA256,
            workerPublicKeySHA256: workerPublicKeySHA256 ?? candidate.workerPublicKeySHA256,
            workerResultPayload: workerResultPayload ?? candidate.workerResultPayload,
            workerResultSignature: candidate.workerResultSignature, workerContextPayload: candidate.workerContextPayload,
            workerContextSignature: candidate.workerContextSignature)
    }
    private enum FixtureFailure: Error { case unknownVariant }
}
