import Foundation
import PXECore

/// An explicit selection of one retained derivative and its exact receipt.
/// These decoded facts do not authorize reading, capture or publication.
public struct WindowsServicingQualificationCandidateReference: Codable, Hashable, Sendable {
    public let id: UUID
    public let expectedOutputSHA256: String
    public let expectedReceiptSHA256: String

    public init(id: UUID, expectedOutputSHA256: String, expectedReceiptSHA256: String) {
        self.id = id
        self.expectedOutputSHA256 = expectedOutputSHA256
        self.expectedReceiptSHA256 = expectedReceiptSHA256
    }

    public func validate() throws {
        guard id != PXECoreContractIdentifiers.zeroUUID,
              WindowsServicingEncoding.isDigest(expectedOutputSHA256),
              WindowsServicingEncoding.isDigest(expectedReceiptSHA256) else {
            throw WindowsServicingError.invalidSelection
        }
    }
}

/// Immutable facts for a capture cache or evidence record. The original ISO,
/// original input WIM and newly serviced output remain separate identities.
/// Construction checks record consistency, not worker signatures or current
/// source authority. Only readiness can create VerifiedWindowsServicingCandidate
/// after authenticating the receipt and retaining current read-only descriptors.
public struct WindowsServicingQualificationDerivativeBinding: Codable, Hashable, Sendable {
    public let candidateID: UUID
    public let imageID: UUID
    public let profileID: UUID
    public let catalogRevision: UInt64
    public let profileRevision: UInt64
    public let sourceImageSHA256: String
    public let sourceImageByteCount: Int64
    public let inputWIMSHA256: String
    public let inputWIMByteCount: Int64
    public let outputWIMSHA256: String
    public let outputWIMByteCount: Int64
    public let manifestSHA256: String
    public let receiptSHA256: String
    public let workerPublicKeySHA256: String

    public init(candidate: WindowsServicingCandidateReview) throws {
        let manifest = candidate.manifest
        let receipt = candidate.receipt
        let manifestDigest = try WindowsServicingEncoding.digest(manifest)
        guard manifest.schemaVersion == 1,
              candidate.id == manifest.jobID,
              receipt.challenge.jobID == manifest.jobID,
              receipt.challenge.nonce != PXECoreContractIdentifiers.zeroUUID,
              receipt.challenge.manifestSHA256 == manifestDigest,
              manifest.input.relativePath == "input.wim",
              candidate.output.relativePath == "derived.wim",
              candidate.output == receipt.output,
              receipt.inputSHA256Before == manifest.input.sha256,
              receipt.inputSHA256After == manifest.input.sha256,
              receipt.target == manifest.target,
              !candidate.workerResultPayload.isEmpty,
              candidate.workerResultPayload.count <= 256 * 1_024,
              try WindowsServicingEncoding.data(receipt) == candidate.workerResultPayload,
              candidate.receiptSHA256 == WindowsServicingEncoding.sha256(candidate.workerResultPayload) else {
            throw WindowsServicingError.invalidWorkerEvidence
        }
        candidateID = candidate.id
        imageID = manifest.scope.imageID
        profileID = manifest.scope.profileID
        catalogRevision = manifest.scope.catalogRevision
        profileRevision = manifest.scope.sourceProfileRevision
        sourceImageSHA256 = manifest.scope.sourceImageSHA256
        sourceImageByteCount = manifest.scope.sourceImageByteCount
        inputWIMSHA256 = manifest.input.sha256
        inputWIMByteCount = manifest.input.byteCount
        outputWIMSHA256 = candidate.output.sha256
        outputWIMByteCount = candidate.output.byteCount
        manifestSHA256 = manifestDigest
        receiptSHA256 = candidate.receiptSHA256
        workerPublicKeySHA256 = candidate.workerPublicKeySHA256
        try validate()
    }

    public func validate() throws {
        guard [candidateID, imageID, profileID].allSatisfy({ $0 != PXECoreContractIdentifiers.zeroUUID }),
              catalogRevision <= UInt64(Int64.max),
              (1...UInt64(Int64.max)).contains(profileRevision),
              (1...Int64(64 * 1_024 * 1_024 * 1_024)).contains(sourceImageByteCount),
              (1...WindowsServicingPreparation.maximumWIMBytes).contains(inputWIMByteCount),
              (1...WindowsServicingPreparation.maximumWIMBytes).contains(outputWIMByteCount),
              [sourceImageSHA256, inputWIMSHA256, outputWIMSHA256, manifestSHA256,
               receiptSHA256, workerPublicKeySHA256].allSatisfy(WindowsServicingEncoding.isDigest),
              inputWIMSHA256 != outputWIMSHA256 else {
            throw WindowsServicingError.invalidSelection
        }
    }

    /// Confirms that a decoded binding is still the exact explicitly selected
    /// candidate. Descriptor and signature checks remain a separate authority.
    public func validate(reference: WindowsServicingQualificationCandidateReference) throws {
        try validate()
        try reference.validate()
        guard candidateID == reference.id,
              outputWIMSHA256 == reference.expectedOutputSHA256,
              receiptSHA256 == reference.expectedReceiptSHA256 else {
            throw WindowsServicingError.invalidSelection
        }
    }

    public var identitySHA256: String {
        get throws {
            try validate()
            return try WindowsServicingEncoding.digest(self)
        }
    }
}
