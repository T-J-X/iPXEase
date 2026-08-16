import CryptoKit
import Foundation

public enum LibrarySourceObservationIdentityState: String, Codable, CaseIterable, Hashable, Sendable {
    case verifiedUnmatched
    /// Metadata-fast admission: the reference is attached from the folder
    /// metadata; the full content hash upgrades the state to `.attached`.
    case pendingVerification
    case attached
    case stale
}

public struct LibrarySourceObservationIdentity: Codable, Hashable, Sendable {
    public var state: LibrarySourceObservationIdentityState
    public var observationFingerprintSHA256: String
    /// Nil only for the metadata-fast pending-verification state.
    public var contentSHA256: String?
    public var verifiedByteCount: Int64
    public var verifiedAt: Date
    public var canonicalImageID: UUID?
    public var imageLocationID: UUID?

    public init(
        state: LibrarySourceObservationIdentityState,
        observationFingerprintSHA256: String,
        contentSHA256: String?,
        verifiedByteCount: Int64,
        verifiedAt: Date,
        canonicalImageID: UUID? = nil,
        imageLocationID: UUID? = nil
    ) {
        self.state = state
        self.observationFingerprintSHA256 = observationFingerprintSHA256
        self.contentSHA256 = contentSHA256
        self.verifiedByteCount = verifiedByteCount
        self.verifiedAt = verifiedAt
        self.canonicalImageID = canonicalImageID
        self.imageLocationID = imageLocationID
    }

    public func validateForPersistence() throws {
        try validateLibrarySourceObservationSHA256(
            observationFingerprintSHA256,
            field: "observation fingerprint"
        )
        if let contentSHA256 {
            try validateLibrarySourceObservationSHA256(contentSHA256, field: "content digest")
        }
        guard verifiedByteCount > 0,
              verifiedAt.timeIntervalSinceReferenceDate.isFinite,
              canonicalImageID != librarySourceObservationNilUUID,
              imageLocationID != librarySourceObservationNilUUID else {
            throw LibrarySourceContractError.invalid(
                "The source-observation verification evidence is invalid."
            )
        }

        switch state {
        case .verifiedUnmatched:
            guard canonicalImageID == nil, imageLocationID == nil else {
                throw LibrarySourceContractError.invalid(
                    "An unmatched source observation cannot identify a catalog image or location."
                )
            }
        case .pendingVerification, .attached:
            guard canonicalImageID != nil, imageLocationID != nil else {
                throw LibrarySourceContractError.invalid(
                    "An attached source observation must identify its catalog image and location."
                )
            }
        case .stale:
            guard (canonicalImageID == nil) == (imageLocationID == nil) else {
                throw LibrarySourceContractError.invalid(
                    "Stale source-observation catalog identifiers must be retained as a complete pair."
                )
            }
        }
    }

    public func validate(for observation: DiscoveredLibraryImage) throws {
        try validateForPersistence()
        guard state == .stale || (
            observationFingerprintSHA256 == observation.observationFingerprintSHA256
                && verifiedByteCount == observation.byteCount
        ) else {
            throw LibrarySourceContractError.invalid(
                "Current source-observation identity evidence is not bound to the discovered file metadata."
            )
        }
    }
}

public enum LibrarySourceObservationReconciliationDisposition: String, Codable, CaseIterable, Hashable, Sendable {
    case verifiedUnmatched
    case attached
    case admittedReferenced
    /// A metadata-fast (pendingVerification) referenced card was upgraded in
    /// place by the full content verification: the exact digest and the
    /// classification now bind the same canonical image.
    case upgradedVerification
}

public enum LibrarySourceObservationReconciliationIntent: String, Codable, CaseIterable, Hashable, Sendable {
    /// Verify the exact observed bytes and attach only when their canonical
    /// content identity already exists.
    case verifyOnly
    /// Explicitly admit verified unmatched bytes as a referenced-only,
    /// non-bootable canonical record when no matching identity exists.
    case addReference
}

public struct LibrarySourceObservationAdmissionEvidence: Codable, Hashable, Sendable {
    public var observationFingerprintSHA256: String
    /// Content digest of the exact ISO bytes. Nil only for the metadata-fast
    /// admission path (`preferMetadataVerification`): the reference attaches
    /// from the folder metadata and the full hash upgrades it later.
    public var contentSHA256: String?
    public var verifiedByteCount: Int64

    public init(
        observationFingerprintSHA256: String,
        contentSHA256: String?,
        verifiedByteCount: Int64
    ) {
        self.observationFingerprintSHA256 = observationFingerprintSHA256
        self.contentSHA256 = contentSHA256
        self.verifiedByteCount = verifiedByteCount
    }

    public init(identity: LibrarySourceObservationIdentity) {
        self.init(
            observationFingerprintSHA256: identity.observationFingerprintSHA256,
            contentSHA256: identity.contentSHA256,
            verifiedByteCount: identity.verifiedByteCount
        )
    }

    public func validate() throws {
        try validateLibrarySourceObservationSHA256(
            observationFingerprintSHA256,
            field: "admission observation fingerprint"
        )
        if let contentSHA256 {
            try validateLibrarySourceObservationSHA256(
                contentSHA256,
                field: "admission content digest"
            )
        }
        guard verifiedByteCount > 0 else {
            throw LibrarySourceContractError.invalid(
                "The source-observation admission byte count is invalid."
            )
        }
    }

}

public struct LibrarySourceObservationReconciliationRequest: Codable, Hashable, Sendable {
    public static let maximumBookmarkBytes = OpaqueBookmarkGrant.maximumBytes

    public var sourceID: UUID
    public var observationID: UUID
    public var expectedSourceRevision: UInt64
    public var bookmarkData: Data
    public var bookmarkSHA256: String
    public var intent: LibrarySourceObservationReconciliationIntent
    public var admissionEvidence: LibrarySourceObservationAdmissionEvidence?
    /// Optional for compatibility with older clients; production source
    /// observation handoffs issue this short-lived descriptor-bound lease.
    public var sourceLease: LibrarySourceLease?
    /// Metadata-fast admission: attach the referenced image from the folder
    /// metadata (authority seal + byte count) without the multi-gigabyte
    /// content hash. The observation commits as pendingVerification and the
    /// full hash upgrades it later.
    public var preferMetadataVerification: Bool

    public init(
        sourceID: UUID,
        observationID: UUID,
        expectedSourceRevision: UInt64,
        bookmarkData: Data,
        bookmarkSHA256: String? = nil,
        intent: LibrarySourceObservationReconciliationIntent = .verifyOnly,
        admissionEvidence: LibrarySourceObservationAdmissionEvidence? = nil,
        sourceLease: LibrarySourceLease? = nil,
        preferMetadataVerification: Bool = false
    ) {
        self.sourceID = sourceID
        self.observationID = observationID
        self.expectedSourceRevision = expectedSourceRevision
        self.bookmarkData = bookmarkData
        self.bookmarkSHA256 = bookmarkSHA256 ?? OpaqueBookmarkGrant.digest(bookmarkData)
        self.intent = intent
        self.admissionEvidence = admissionEvidence
        self.sourceLease = sourceLease
        self.preferMetadataVerification = preferMetadataVerification
    }

    private enum CodingKeys: String, CodingKey {
        case sourceID, observationID, expectedSourceRevision, bookmarkData
        case bookmarkSHA256, intent, admissionEvidence, sourceLease
        case preferMetadataVerification
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sourceID = try container.decode(UUID.self, forKey: .sourceID)
        observationID = try container.decode(UUID.self, forKey: .observationID)
        expectedSourceRevision = try container.decode(UInt64.self, forKey: .expectedSourceRevision)
        bookmarkData = try container.decode(Data.self, forKey: .bookmarkData)
        bookmarkSHA256 = try container.decodeIfPresent(String.self, forKey: .bookmarkSHA256)
            ?? OpaqueBookmarkGrant.digest(bookmarkData)
        intent = try container.decodeIfPresent(LibrarySourceObservationReconciliationIntent.self, forKey: .intent)
            ?? .verifyOnly
        admissionEvidence = try container.decodeIfPresent(
            LibrarySourceObservationAdmissionEvidence.self,
            forKey: .admissionEvidence
        )
        sourceLease = try container.decodeIfPresent(LibrarySourceLease.self, forKey: .sourceLease)
        preferMetadataVerification = try container.decodeIfPresent(Bool.self, forKey: .preferMetadataVerification)
            ?? false
    }

    public func validate() throws {
        guard sourceID != librarySourceObservationNilUUID,
              observationID != librarySourceObservationNilUUID,
              (1..<UInt64(Int64.max)).contains(expectedSourceRevision) else {
            throw LibrarySourceContractError.invalid(
                "The expected source-observation revision is invalid."
            )
        }
        guard !bookmarkData.isEmpty,
              bookmarkData.count <= Self.maximumBookmarkBytes,
              bookmarkSHA256 == OpaqueBookmarkGrant.digest(bookmarkData) else {
            throw LibrarySourceContractError.invalid(
                "The source-observation bookmark is empty, oversized, or has an invalid digest."
            )
        }
        if let sourceLease {
            try sourceLease.validate()
            guard sourceLease.sourceID == sourceID,
                  sourceLease.sourceRevision == expectedSourceRevision,
                  sourceLease.observationID == observationID,
                  sourceLease.bookmarkSHA256 == bookmarkSHA256 else {
                throw LibrarySourceContractError.invalid(
                    "The source lease is not bound to this observation request."
                )
            }
            if let admissionEvidence {
                guard sourceLease.observationFingerprintSHA256 == admissionEvidence.observationFingerprintSHA256,
                      sourceLease.contentSHA256 == nil || sourceLease.contentSHA256 == admissionEvidence.contentSHA256,
                      sourceLease.verifiedByteCount == admissionEvidence.verifiedByteCount else {
                    throw LibrarySourceContractError.invalid(
                        "The source lease is not bound to the admission evidence."
                    )
                }
            }
        }
        switch intent {
        case .verifyOnly:
            guard admissionEvidence == nil else {
                throw LibrarySourceContractError.invalid(
                    "Identity admission evidence is not valid for a verify-only request."
                )
            }
        case .addReference:
            if preferMetadataVerification {
                // Metadata-fast admission: the evidence carries the folder
                // metadata binding (fingerprint + byte count) without a
                // content digest; the full hash upgrades it later.
                guard let admissionEvidence,
                      admissionEvidence.contentSHA256 == nil else {
                    throw LibrarySourceContractError.invalid(
                        "Metadata-fast admission requires metadata-only admission evidence."
                    )
                }
                try admissionEvidence.validate()
            } else {
                guard let admissionEvidence else {
                    throw LibrarySourceContractError.invalid(
                        "Adding a referenced image requires the exact prior verification evidence."
                    )
                }
                try admissionEvidence.validate()
            }
        }
    }

    /// Current descriptor mutation/publication lanes require the short-lived
    /// capability. Decoding remains optional so historical catalog/replay
    /// records can still be inspected without silently gaining authority.
    public func validateForCurrentMutation() throws {
        try validate()
        guard sourceLease != nil else {
            throw LibrarySourceContractError.invalid(
                "Current source-observation mutation requires a source lease."
            )
        }
    }
}

public struct LibrarySourceObservationReconciliationResult: Codable, Hashable, Sendable {
    public var commandID: UUID
    public var sourceID: UUID
    public var observationID: UUID
    public var sourceRevision: UInt64
    public var observationFingerprintSHA256: String
    /// Nil only for the metadata-fast admission (pendingVerification).
    public var contentSHA256: String?
    public var verifiedByteCount: Int64
    public var verifiedAt: Date
    public var disposition: LibrarySourceObservationReconciliationDisposition
    public var canonicalImageID: UUID?
    public var imageLocationID: UUID?
    public var catalogRevision: UInt64

    public init(
        commandID: UUID,
        sourceID: UUID,
        observationID: UUID,
        sourceRevision: UInt64,
        observationFingerprintSHA256: String,
        contentSHA256: String?,
        verifiedByteCount: Int64,
        verifiedAt: Date,
        disposition: LibrarySourceObservationReconciliationDisposition,
        canonicalImageID: UUID? = nil,
        imageLocationID: UUID? = nil,
        catalogRevision: UInt64
    ) {
        self.commandID = commandID
        self.sourceID = sourceID
        self.observationID = observationID
        self.sourceRevision = sourceRevision
        self.observationFingerprintSHA256 = observationFingerprintSHA256
        self.contentSHA256 = contentSHA256
        self.verifiedByteCount = verifiedByteCount
        self.verifiedAt = verifiedAt
        self.disposition = disposition
        self.canonicalImageID = canonicalImageID
        self.imageLocationID = imageLocationID
        self.catalogRevision = catalogRevision
    }

    public var identity: LibrarySourceObservationIdentity {
        let state: LibrarySourceObservationIdentityState = switch disposition {
            case .verifiedUnmatched: .verifiedUnmatched
            case .attached, .admittedReferenced, .upgradedVerification: .attached
        }
        return LibrarySourceObservationIdentity(
            state: state,
            observationFingerprintSHA256: observationFingerprintSHA256,
            contentSHA256: contentSHA256,
            verifiedByteCount: verifiedByteCount,
            verifiedAt: verifiedAt,
            canonicalImageID: canonicalImageID,
            imageLocationID: imageLocationID
        )
    }

    public func validate(
        commandID expectedCommandID: UUID,
        for request: LibrarySourceObservationReconciliationRequest
    ) throws {
        try request.validate()
        guard commandID == expectedCommandID,
              sourceID == request.sourceID,
              observationID == request.observationID,
              sourceRevision == request.expectedSourceRevision + 1,
              (1...UInt64(Int64.max)).contains(catalogRevision) else {
            throw LibrarySourceContractError.invalid(
                "The source-observation reconciliation result is not bound to its request."
            )
        }
        try identity.validateForPersistence()
        switch request.intent {
        case .verifyOnly:
            guard disposition != .admittedReferenced else {
                throw LibrarySourceContractError.invalid(
                    "A verify-only request cannot create a referenced canonical image."
                )
            }
        case .addReference:
            guard disposition == .attached || disposition == .admittedReferenced else {
                throw LibrarySourceContractError.invalid(
                    "The referenced-image admission result is not bound to its verified evidence."
                )
            }
            if let evidence = request.admissionEvidence {
                guard evidence.observationFingerprintSHA256 == observationFingerprintSHA256,
                      evidence.contentSHA256 == contentSHA256,
                      evidence.verifiedByteCount == verifiedByteCount else {
                    throw LibrarySourceContractError.invalid(
                        "The referenced-image admission result is not bound to its verified evidence."
                    )
                }
            } else {
                guard request.preferMetadataVerification,
                      contentSHA256 == nil else {
                    throw LibrarySourceContractError.invalid(
                        "The referenced-image admission result is not bound to its verified evidence."
                    )
                }
            }
        }
    }
}

public extension DiscoveredLibraryImage {
    /// A stable digest of the filesystem metadata that was actually observed.
    /// The versioned, length-delimited encoding avoids path and identifier
    /// ambiguity without disclosing an absolute filesystem path.
    var observationFingerprintSHA256: String {
        var encoder = LibrarySourceObservationFingerprintEncoder()
        encoder.append(Data("dev.pxestudio.library-source-observation.v1".utf8), tag: 0)
        encoder.append(Data(sourceID.uuidString.lowercased().utf8), tag: 1)
        encoder.append(Data(id.uuidString.lowercased().utf8), tag: 2)
        encoder.append(Data(relativePath.utf8), tag: 3)
        encoder.append(Data(filename.utf8), tag: 4)
        encoder.append(UInt64(bitPattern: byteCount), tag: 5)
        encoder.append(modificationDate.timeIntervalSince1970.bitPattern, tag: 6)
        encoder.append(fileResourceIdentifier, tag: 7)
        encoder.append(volumeIdentifier, tag: 8)
        return SHA256.hash(data: encoder.data)
            .map { String(format: "%02x", $0) }
            .joined()
    }
}

private struct LibrarySourceObservationFingerprintEncoder {
    private(set) var data = Data()

    mutating func append(_ value: Data, tag: UInt8) {
        data.append(tag)
        data.append(1)
        appendLength(value.count)
        data.append(value)
    }

    mutating func append(_ value: Data?, tag: UInt8) {
        data.append(tag)
        guard let value else {
            data.append(0)
            return
        }
        data.append(1)
        appendLength(value.count)
        data.append(value)
    }

    mutating func append(_ value: UInt64, tag: UInt8) {
        data.append(tag)
        var encoded = value.bigEndian
        Swift.withUnsafeBytes(of: &encoded) { data.append(contentsOf: $0) }
    }

    private mutating func appendLength(_ value: Int) {
        var encoded = UInt64(value).bigEndian
        Swift.withUnsafeBytes(of: &encoded) { data.append(contentsOf: $0) }
    }
}

private func validateLibrarySourceObservationSHA256(
    _ value: String,
    field: String
) throws {
    guard value.utf8.count == 64,
          value.utf8.allSatisfy({ byte in
              (byte >= 48 && byte <= 57) || (byte >= 97 && byte <= 102)
          }) else {
        throw LibrarySourceContractError.invalid(
            "The source-observation \(field) is not a lowercase SHA-256 digest."
        )
    }
}

private let librarySourceObservationNilUUID = UUID(
    uuidString: "00000000-0000-0000-0000-000000000000"
)!
