import Foundation

public enum ReferencedImagePreparationContractError: Error, LocalizedError, Sendable, Equatable {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): message
        }
    }
}

/// Immutable authority and identity evidence for copying an already admitted,
/// referenced-only ISO into PXEase's managed library.
///
/// The source bookmark and absolute path are deliberately excluded. The app
/// resolves its existing source authority and transfers only a read-only file
/// descriptor over the dedicated XPC method.
public struct ReferencedImagePreparationRequest: Codable, Hashable, Sendable {
    public static let maximumPreferredDisplayNameBytes = 120

    public var imageID: UUID
    public var referencedLocationID: UUID
    public var expectedCatalogRevision: UInt64
    public var sourceID: UUID
    public var observationID: UUID
    public var expectedSourceRevision: UInt64
    public var observationFingerprintSHA256: String
    /// Nil only for a pending-verification identity (metadata-fast admission);
    /// the full hash must exist before preparation proceeds.
    public var expectedSHA256: String?
    public var expectedByteCount: Int64
    public var createInitialProfile: Bool
    public var preferredDisplayName: String?
    public var sourceLease: LibrarySourceLease?

    public init(
        imageID: UUID,
        referencedLocationID: UUID,
        expectedCatalogRevision: UInt64,
        sourceID: UUID,
        observationID: UUID,
        expectedSourceRevision: UInt64,
        observationFingerprintSHA256: String,
        expectedSHA256: String?,
        expectedByteCount: Int64,
        createInitialProfile: Bool = true,
        preferredDisplayName: String? = nil,
        sourceLease: LibrarySourceLease? = nil
    ) {
        self.imageID = imageID
        self.referencedLocationID = referencedLocationID
        self.expectedCatalogRevision = expectedCatalogRevision
        self.sourceID = sourceID
        self.observationID = observationID
        self.expectedSourceRevision = expectedSourceRevision
        self.observationFingerprintSHA256 = observationFingerprintSHA256
        self.expectedSHA256 = expectedSHA256
        self.expectedByteCount = expectedByteCount
        self.createInitialProfile = createInitialProfile
        self.sourceLease = sourceLease
        if let preferredDisplayName {
            let normalized = preferredDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
            self.preferredDisplayName = normalized.isEmpty ? nil : normalized
        } else {
            self.preferredDisplayName = nil
        }
    }

    public func validate() throws {
        guard imageID != referencedImagePreparationNilUUID,
              referencedLocationID != referencedImagePreparationNilUUID,
              sourceID != referencedImagePreparationNilUUID,
              observationID != referencedImagePreparationNilUUID else {
            throw ReferencedImagePreparationContractError.invalid(
                "The referenced-image preparation identifiers are invalid."
            )
        }
        guard (1..<UInt64(Int64.max)).contains(expectedCatalogRevision),
              (1..<UInt64(Int64.max)).contains(expectedSourceRevision) else {
            throw ReferencedImagePreparationContractError.invalid(
                "The referenced-image preparation revisions are invalid."
            )
        }
        try validateReferencedImagePreparationDigest(
            observationFingerprintSHA256,
            field: "source-observation fingerprint"
        )
        if let expectedSHA256 {
            try validateReferencedImagePreparationDigest(
                expectedSHA256,
                field: "expected content digest"
            )
        }
        guard expectedByteCount > 0 else {
            throw ReferencedImagePreparationContractError.invalid(
                "The referenced-image preparation byte count is invalid."
            )
        }
        if let preferredDisplayName {
            let normalized = preferredDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !preferredDisplayName.isEmpty,
                  preferredDisplayName == normalized,
                  preferredDisplayName.utf8.count <= Self.maximumPreferredDisplayNameBytes,
                  !preferredDisplayName.contains("\0"),
                  !preferredDisplayName.contains("\r"),
                  !preferredDisplayName.contains("\n") else {
                throw ReferencedImagePreparationContractError.invalid(
                    "The preferred image display name is invalid or too long."
                )
            }
        }
        if let sourceLease {
            try sourceLease.validate()
            guard sourceLease.sourceID == sourceID,
                  sourceLease.sourceRevision == expectedSourceRevision,
                  sourceLease.observationID == observationID,
                  sourceLease.observationFingerprintSHA256 == observationFingerprintSHA256,
                  sourceLease.contentSHA256 == nil || sourceLease.contentSHA256 == expectedSHA256,
                  sourceLease.verifiedByteCount == expectedByteCount else {
                throw ReferencedImagePreparationContractError.invalid(
                    "The source lease is not bound to the referenced-image evidence."
                )
            }
        }
    }

    /// Current descriptor mutation/publication lanes require the short-lived
    /// capability. Decoding remains optional so historical replay records can
    /// still be inspected without silently gaining authority.
    public func validateForCurrentMutation() throws {
        try validate()
        guard sourceLease != nil else {
            throw ReferencedImagePreparationContractError.invalid(
                "Current referenced-image preparation requires a source lease."
            )
        }
    }
}

public enum ReferencedImagePreparationStorageMode: String, Codable, Hashable, Sendable {
    /// The historical, explicitly requested workflow that creates a managed
    /// copy and promotes it in the catalog.
    case managedCopy

    /// The current workflow: the user-owned source remains the primary
    /// reference and PXEase retains only disposable derived/session artifacts.
    case referenceInPlace
}

/// Proof that the exact referenced ISO was admitted for either the explicit
/// managed-copy workflow or the current reference-in-place workflow. This
/// result contains no absolute path or bookmark data.
public struct ReferencedImagePreparationResult: Codable, Hashable, Sendable {
    public static let referenceOnlyManagedLocationID = UUID(
        uuidString: "00000000-0000-0000-0000-000000000000"
    )!

    public var commandID: UUID
    public var imageID: UUID
    public var referencedLocationID: UUID
    public var managedLocationID: UUID
    public var sourceID: UUID
    public var observationID: UUID
    public var sourceRevision: UInt64
    public var observationFingerprintSHA256: String
    /// Nil only for a pending-verification identity (metadata-fast admission).
    public var contentSHA256: String?
    public var verifiedByteCount: Int64
    public var storedFilename: String
    public var catalogRevision: UInt64
    public var status: BootImageStatus
    public var profileID: UUID?
    public var storageMode: ReferencedImagePreparationStorageMode

    public init(
        commandID: UUID,
        imageID: UUID,
        referencedLocationID: UUID,
        managedLocationID: UUID,
        sourceID: UUID,
        observationID: UUID,
        sourceRevision: UInt64,
        observationFingerprintSHA256: String,
        contentSHA256: String?,
        verifiedByteCount: Int64,
        storedFilename: String,
        catalogRevision: UInt64,
        status: BootImageStatus,
        profileID: UUID? = nil,
        storageMode: ReferencedImagePreparationStorageMode = .managedCopy
    ) {
        self.commandID = commandID
        self.imageID = imageID
        self.referencedLocationID = referencedLocationID
        self.managedLocationID = managedLocationID
        self.sourceID = sourceID
        self.observationID = observationID
        self.sourceRevision = sourceRevision
        self.observationFingerprintSHA256 = observationFingerprintSHA256
        self.contentSHA256 = contentSHA256
        self.verifiedByteCount = verifiedByteCount
        self.storedFilename = storedFilename
        self.catalogRevision = catalogRevision
        self.status = status
        self.profileID = profileID
        self.storageMode = storageMode
    }

    private enum CodingKeys: String, CodingKey {
        case commandID, imageID, referencedLocationID, managedLocationID
        case sourceID, observationID, sourceRevision, observationFingerprintSHA256
        case contentSHA256, verifiedByteCount, storedFilename, catalogRevision
        case status, profileID, storageMode
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.commandID = try values.decode(UUID.self, forKey: .commandID)
        self.imageID = try values.decode(UUID.self, forKey: .imageID)
        self.referencedLocationID = try values.decode(UUID.self, forKey: .referencedLocationID)
        self.managedLocationID = try values.decode(UUID.self, forKey: .managedLocationID)
        self.sourceID = try values.decode(UUID.self, forKey: .sourceID)
        self.observationID = try values.decode(UUID.self, forKey: .observationID)
        self.sourceRevision = try values.decode(UInt64.self, forKey: .sourceRevision)
        self.observationFingerprintSHA256 = try values.decode(String.self, forKey: .observationFingerprintSHA256)
        self.contentSHA256 = try values.decode(String.self, forKey: .contentSHA256)
        self.verifiedByteCount = try values.decode(Int64.self, forKey: .verifiedByteCount)
        self.storedFilename = try values.decode(String.self, forKey: .storedFilename)
        self.catalogRevision = try values.decode(UInt64.self, forKey: .catalogRevision)
        self.status = try values.decode(BootImageStatus.self, forKey: .status)
        self.profileID = try values.decodeIfPresent(UUID.self, forKey: .profileID)
        self.storageMode = try values.decodeIfPresent(
            ReferencedImagePreparationStorageMode.self,
            forKey: .storageMode
        ) ?? .managedCopy
    }

    public func validate(
        commandID expectedCommandID: UUID,
        for request: ReferencedImagePreparationRequest
    ) throws {
        try request.validate()
        guard commandID == expectedCommandID,
              imageID == request.imageID,
              referencedLocationID == request.referencedLocationID,
              sourceID == request.sourceID,
              observationID == request.observationID,
              sourceRevision == request.expectedSourceRevision,
              observationFingerprintSHA256 == request.observationFingerprintSHA256,
              contentSHA256 == request.expectedSHA256,
              verifiedByteCount == request.expectedByteCount,
              (storageMode == .managedCopy
                ? catalogRevision == request.expectedCatalogRevision + 1
                : catalogRevision == request.expectedCatalogRevision) else {
            throw ReferencedImagePreparationContractError.invalid(
                "The referenced-image preparation result is not bound to its request."
            )
        }
        switch status {
        case .ready, .actionRequired, .unsupported:
            break
        case .importing, .failed:
            throw ReferencedImagePreparationContractError.invalid(
                "A successful referenced-image preparation result has an invalid image status."
            )
        }
        switch storageMode {
        case .managedCopy:
            guard managedLocationID != Self.referenceOnlyManagedLocationID,
                  managedLocationID != request.referencedLocationID else {
                throw ReferencedImagePreparationContractError.invalid(
                    "A managed preparation result is missing its managed location identity."
                )
            }
            try validateReferencedImagePreparationFilename(storedFilename)
        case .referenceInPlace:
            guard managedLocationID == Self.referenceOnlyManagedLocationID,
                  storedFilename.isEmpty,
                  profileID == nil else {
                throw ReferencedImagePreparationContractError.invalid(
                    "A reference-in-place result must not claim managed storage or a new profile."
                )
            }
        }
        if let profileID, profileID == referencedImagePreparationNilUUID {
            throw ReferencedImagePreparationContractError.invalid(
                "The prepared image profile identifier is invalid."
            )
        }
        guard storageMode == .referenceInPlace || status == .ready || profileID == nil else {
            throw ReferencedImagePreparationContractError.invalid(
                "Only a Ready prepared image may identify a boot profile."
            )
        }
        guard request.createInitialProfile || profileID == nil else {
            throw ReferencedImagePreparationContractError.invalid(
                "A preparation result cannot identify an unrequested boot profile."
            )
        }
        guard storageMode == .referenceInPlace
            || !request.createInitialProfile
            || status != .ready
            || profileID != nil else {
            throw ReferencedImagePreparationContractError.invalid(
                "A Ready prepared image is missing its requested initial boot profile."
            )
        }
    }
}

private func validateReferencedImagePreparationDigest(
    _ value: String,
    field: String
) throws {
    guard value.utf8.count == 64,
          value.utf8.allSatisfy({ byte in
              (byte >= 48 && byte <= 57) || (byte >= 97 && byte <= 102)
          }) else {
        throw ReferencedImagePreparationContractError.invalid(
            "The referenced-image \(field) is not a lowercase SHA-256 digest."
        )
    }
}

private func validateReferencedImagePreparationFilename(_ filename: String) throws {
    guard !filename.isEmpty,
          filename.utf8.count <= 255,
          !filename.contains("\0"),
          !filename.contains("\r"),
          !filename.contains("\n"),
          URL(fileURLWithPath: filename).lastPathComponent == filename,
          filename != ".",
          filename != "..",
          filename.lowercased().hasSuffix(".iso") else {
        throw ReferencedImagePreparationContractError.invalid(
            "The prepared managed copy requires a safe .iso filename."
        )
    }
}

private let referencedImagePreparationNilUUID = ReferencedImagePreparationResult.referenceOnlyManagedLocationID
