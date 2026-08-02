import Foundation

public enum ImageLocationOwnership: String, Codable, CaseIterable, Hashable, Sendable {
    case managed
    case referenced
    case legacyHybrid = "hybrid"
}

public enum ImageLocationContractError: Error, LocalizedError, Sendable, Equatable {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): message
        }
    }
}

public enum ImageLocationAvailability: String, Codable, CaseIterable, Hashable, Sendable {
    case available
    case offline
    case missing
    case changed
    case permissionBlocked
}

public enum ImageStorageMode: String, Codable, CaseIterable, Hashable, Sendable {
    case managed
    case referenced
    case hybrid
}

private extension ImageLocationOwnership {
    var includesManagedCopy: Bool {
        self == .managed || self == .legacyHybrid
    }

    var includesReferencedFile: Bool {
        self == .referenced || self == .legacyHybrid
    }
}

private func imageStorageMode(for ownerships: [ImageLocationOwnership]) -> ImageStorageMode {
    let hasManaged = ownerships.contains(where: \.includesManagedCopy)
    let hasReferenced = ownerships.contains(where: \.includesReferencedFile)
    return switch (hasManaged, hasReferenced) {
    case (true, true): .hybrid
    case (false, true): .referenced
    case (true, false), (false, false): .managed
    }
}

private func validateImageLocationFilename(
    _ filename: String,
    requiresISOExtension: Bool = false,
    failureMessage: String
) throws {
    guard !filename.isEmpty,
          filename.utf8.count <= 255,
          !filename.contains("\0"),
          !filename.contains("\r"),
          !filename.contains("\n"),
          URL(fileURLWithPath: filename).lastPathComponent == filename,
          filename != ".",
          filename != "..",
          !requiresISOExtension || filename.lowercased().hasSuffix(".iso") else {
        throw ImageLocationContractError.invalid(failureMessage)
    }
}

private func validateImageLocationVolumeHint(
    _ hint: String?,
    failureMessage: String
) throws {
    guard let hint else { return }
    guard hint.utf8.count <= 512,
          !hint.contains("\0"),
          !hint.contains("\r"),
          !hint.contains("\n") else {
        throw ImageLocationContractError.invalid(failureMessage)
    }
}

private func validateImageLocationTimestamps(
    createdAt: Date,
    verifiedAt: Date?,
    failureMessage: String
) throws {
    guard createdAt.timeIntervalSinceReferenceDate.isFinite,
          verifiedAt?.timeIntervalSinceReferenceDate.isFinite ?? true else {
        throw ImageLocationContractError.invalid(failureMessage)
    }
}

private func validateImageLocationRevision(_ revision: UInt64) throws {
    guard (1..<UInt64(Int64.max)).contains(revision) else {
        throw ImageLocationContractError.invalid(
            "The expected image-location revision is invalid."
        )
    }
}

private func validateImageLocationBookmark(
    data: Data,
    sha256: String,
    failureMessage: String
) throws {
    guard !data.isEmpty,
          data.count <= OpaqueBookmarkGrant.maximumBytes,
          sha256 == OpaqueBookmarkGrant.digest(data) else {
        throw ImageLocationContractError.invalid(failureMessage)
    }
}

public struct ImageLocation: Codable, Identifiable, Hashable, Sendable {
    public static let maximumBookmarkBytes = OpaqueBookmarkGrant.maximumBytes

    public var id: UUID
    public var canonicalImageID: UUID
    public var ownership: ImageLocationOwnership
    public var storedFilename: String?
    public var bookmarkData: Data?
    public var bookmarkSHA256: String?
    public var volumeIdentifierHint: String?
    public var availability: ImageLocationAvailability
    public var isPrimary: Bool
    public var verifiedAt: Date?
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        canonicalImageID: UUID,
        ownership: ImageLocationOwnership,
        storedFilename: String? = nil,
        bookmarkData: Data? = nil,
        bookmarkSHA256: String? = nil,
        volumeIdentifierHint: String? = nil,
        availability: ImageLocationAvailability = .available,
        isPrimary: Bool = false,
        verifiedAt: Date? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.canonicalImageID = canonicalImageID
        self.ownership = ownership
        self.storedFilename = storedFilename
        self.bookmarkData = bookmarkData
        self.bookmarkSHA256 = bookmarkSHA256
            ?? bookmarkData.map(OpaqueBookmarkGrant.digest)
        self.volumeIdentifierHint = volumeIdentifierHint
        self.availability = availability
        self.isPrimary = isPrimary
        self.verifiedAt = verifiedAt
        self.createdAt = createdAt
    }

    public var hasManagedCopy: Bool {
        ownership.includesManagedCopy
    }

    public var hasReferencedFile: Bool {
        ownership.includesReferencedFile
    }

    public func validateForPersistence() throws {
        let hasFilename = storedFilename != nil
        let hasBookmark = bookmarkData != nil || bookmarkSHA256 != nil
        switch ownership {
        case .managed:
            guard hasFilename, !hasBookmark else {
                throw ImageLocationContractError.invalid(
                    "A managed image location requires one managed filename and no referenced bookmark."
                )
            }
        case .referenced:
            guard !hasFilename, bookmarkData != nil, bookmarkSHA256 != nil else {
                throw ImageLocationContractError.invalid(
                    "A referenced image location requires one bookmark and no managed filename."
                )
            }
        case .legacyHybrid:
            guard hasFilename, bookmarkData != nil, bookmarkSHA256 != nil else {
                throw ImageLocationContractError.invalid(
                    "A legacy hybrid image location requires both a managed filename and a referenced bookmark."
                )
            }
        }

        if let storedFilename {
            try validateImageLocationFilename(
                storedFilename,
                failureMessage: "The managed image filename is unsafe or invalid."
            )
        }
        if let bookmarkData {
            try validateImageLocationBookmark(
                data: bookmarkData,
                sha256: bookmarkSHA256 ?? "",
                failureMessage: "The image-location bookmark is empty, oversized, or does not match its digest."
            )
        } else if bookmarkSHA256 != nil {
            throw ImageLocationContractError.invalid("The image-location bookmark digest has no bookmark bytes.")
        }
        try validateImageLocationVolumeHint(
            volumeIdentifierHint,
            failureMessage: "The image-location volume hint is invalid or too long."
        )
        try validateImageLocationTimestamps(
            createdAt: createdAt,
            verifiedAt: verifiedAt,
            failureMessage: "The image-location timestamp is invalid."
        )
        guard !isPrimary || storedFilename != nil else {
            throw ImageLocationContractError.invalid(
                "The compatibility primary location must retain a managed filename."
            )
        }
    }
}

public struct ImageLocationListing: Codable, Hashable, Sendable {
    public var revision: UInt64
    public var canonicalImageID: UUID
    public var canonicalDisplayName: String
    public var locations: [ImageLocation]

    public init(
        revision: UInt64,
        canonicalImageID: UUID,
        canonicalDisplayName: String,
        locations: [ImageLocation]
    ) {
        self.revision = revision
        self.canonicalImageID = canonicalImageID
        self.canonicalDisplayName = canonicalDisplayName
        self.locations = locations
    }

    public var storageMode: ImageStorageMode {
        imageStorageMode(for: locations.map(\.ownership))
    }

    public func disclosure() -> ImageLocationDisclosureListing {
        ImageLocationDisclosureListing(
            revision: revision,
            canonicalImageID: canonicalImageID,
            canonicalDisplayName: canonicalDisplayName,
            locations: locations.map(ImageLocationDisclosure.init)
        )
    }
}

/// A least-privilege image-location projection for transport and presentation.
/// Security-scoped bookmark bytes and their digest remain inside the helper's
/// catalog and are never returned over XPC.
public struct ImageLocationDisclosure: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var canonicalImageID: UUID
    public var ownership: ImageLocationOwnership
    public var storedFilename: String?
    public var volumeIdentifierHint: String?
    public var availability: ImageLocationAvailability
    public var isPrimary: Bool
    public var verifiedAt: Date?
    public var createdAt: Date

    public init(
        id: UUID,
        canonicalImageID: UUID,
        ownership: ImageLocationOwnership,
        storedFilename: String? = nil,
        volumeIdentifierHint: String? = nil,
        availability: ImageLocationAvailability,
        isPrimary: Bool,
        verifiedAt: Date? = nil,
        createdAt: Date
    ) {
        self.id = id
        self.canonicalImageID = canonicalImageID
        self.ownership = ownership
        self.storedFilename = storedFilename
        self.volumeIdentifierHint = volumeIdentifierHint
        self.availability = availability
        self.isPrimary = isPrimary
        self.verifiedAt = verifiedAt
        self.createdAt = createdAt
    }

    public init(_ location: ImageLocation) {
        self.init(
            id: location.id,
            canonicalImageID: location.canonicalImageID,
            ownership: location.ownership,
            storedFilename: location.storedFilename,
            volumeIdentifierHint: location.volumeIdentifierHint,
            availability: location.availability,
            isPrimary: location.isPrimary,
            verifiedAt: location.verifiedAt,
            createdAt: location.createdAt
        )
    }

    public var hasManagedCopy: Bool {
        ownership.includesManagedCopy
    }

    public var hasReferencedFile: Bool {
        ownership.includesReferencedFile
    }

    public func validateForTransport() throws {
        let hasFilename = storedFilename != nil
        switch ownership {
        case .managed:
            guard hasFilename else {
                throw ImageLocationContractError.invalid(
                    "A disclosed managed image location requires a managed filename."
                )
            }
        case .referenced:
            guard !hasFilename else {
                throw ImageLocationContractError.invalid(
                    "A disclosed referenced image location cannot expose a managed filename."
                )
            }
        case .legacyHybrid:
            guard hasFilename else {
                throw ImageLocationContractError.invalid(
                    "A disclosed legacy hybrid image location requires a managed filename."
                )
            }
        }
        if let storedFilename {
            try validateImageLocationFilename(
                storedFilename,
                failureMessage: "The disclosed managed image filename is unsafe or invalid."
            )
        }
        try validateImageLocationVolumeHint(
            volumeIdentifierHint,
            failureMessage: "The disclosed image-location volume hint is invalid or too long."
        )
        try validateImageLocationTimestamps(
            createdAt: createdAt,
            verifiedAt: verifiedAt,
            failureMessage: "The disclosed image-location timestamp is invalid."
        )
        guard !isPrimary || hasManagedCopy else {
            throw ImageLocationContractError.invalid(
                "The disclosed compatibility primary must contain a managed copy."
            )
        }
    }
}

public struct ImageLocationDisclosureListing: Codable, Hashable, Sendable {
    /// Keeps the redacted JSON response comfortably below the XPC envelope
    /// bound. The helper fails closed instead of silently truncating locations.
    public static let maximumLocations = 256

    public var revision: UInt64
    public var canonicalImageID: UUID
    public var canonicalDisplayName: String
    public var locations: [ImageLocationDisclosure]

    public init(
        revision: UInt64,
        canonicalImageID: UUID,
        canonicalDisplayName: String,
        locations: [ImageLocationDisclosure]
    ) {
        self.revision = revision
        self.canonicalImageID = canonicalImageID
        self.canonicalDisplayName = canonicalDisplayName
        self.locations = locations
    }

    public var storageMode: ImageStorageMode {
        imageStorageMode(for: locations.map(\.ownership))
    }

    public func validate() throws {
        guard revision <= UInt64(Int64.max) else {
            throw ImageLocationContractError.invalid(
                "The disclosed image-location catalog revision is invalid."
            )
        }
        guard !canonicalDisplayName.isEmpty,
              canonicalDisplayName.utf8.count <= 512,
              !canonicalDisplayName.contains("\0"),
              !canonicalDisplayName.contains("\r"),
              !canonicalDisplayName.contains("\n") else {
            throw ImageLocationContractError.invalid(
                "The disclosed canonical image name is invalid."
            )
        }
        guard !locations.isEmpty, locations.count <= Self.maximumLocations else {
            throw ImageLocationContractError.invalid(
                "The disclosed image-location count is invalid."
            )
        }
        guard Set(locations.map(\.id)).count == locations.count,
              locations.allSatisfy({ $0.canonicalImageID == canonicalImageID }) else {
            throw ImageLocationContractError.invalid(
                "The disclosed image locations contain duplicated or mismatched identities."
            )
        }
        for location in locations {
            try location.validateForTransport()
        }
        guard locations.filter(\.isPrimary).count == 1,
              locations.first?.isPrimary == true else {
            throw ImageLocationContractError.invalid(
                "The disclosed image locations require one ordered compatibility primary."
            )
        }
    }
}

public struct ImageLocationListingRequest: Codable, Hashable, Sendable {
    public var imageID: UUID

    public init(imageID: UUID) {
        self.imageID = imageID
    }
}

public struct ImageLocationAttachmentRequest: Codable, Hashable, Sendable {
    public var imageID: UUID
    public var expectedRevision: UInt64
    public var originalFilename: String
    public var bookmarkData: Data
    public var bookmarkSHA256: String
    public var volumeIdentifierHint: String?

    public init(
        imageID: UUID,
        expectedRevision: UInt64,
        originalFilename: String,
        bookmarkData: Data,
        bookmarkSHA256: String? = nil,
        volumeIdentifierHint: String? = nil
    ) {
        self.imageID = imageID
        self.expectedRevision = expectedRevision
        self.originalFilename = originalFilename
        self.bookmarkData = bookmarkData
        self.bookmarkSHA256 = bookmarkSHA256 ?? OpaqueBookmarkGrant.digest(bookmarkData)
        self.volumeIdentifierHint = volumeIdentifierHint
    }

    public func validate() throws {
        try validateImageLocationRevision(expectedRevision)
        try validateImageLocationFilename(
            originalFilename,
            requiresISOExtension: true,
            failureMessage: "The referenced image location requires a safe .iso filename."
        )
        try validateImageLocationBookmark(
            data: bookmarkData,
            sha256: bookmarkSHA256,
            failureMessage: "The image-location bookmark is empty, oversized, or does not match its digest."
        )
        try validateImageLocationVolumeHint(
            volumeIdentifierHint,
            failureMessage: "The image-location volume hint is invalid or too long."
        )
    }
}

public struct ImageLocationDetachmentRequest: Codable, Hashable, Sendable {
    public var imageID: UUID
    public var locationID: UUID
    public var expectedRevision: UInt64

    public init(imageID: UUID, locationID: UUID, expectedRevision: UInt64) {
        self.imageID = imageID
        self.locationID = locationID
        self.expectedRevision = expectedRevision
    }

    public func validate() throws {
        try validateImageLocationRevision(expectedRevision)
    }
}

public struct ImageLocationPrimarySelectionRequest: Codable, Hashable, Sendable {
    public var imageID: UUID
    public var locationID: UUID
    public var expectedRevision: UInt64

    public init(imageID: UUID, locationID: UUID, expectedRevision: UInt64) {
        self.imageID = imageID
        self.locationID = locationID
        self.expectedRevision = expectedRevision
    }

    public func validate() throws {
        try validateImageLocationRevision(expectedRevision)
    }
}

public struct ImageLocationMutationResult: Codable, Hashable, Sendable {
    public var commandID: UUID
    public var affectedLocationID: UUID
    public var listing: ImageLocationDisclosureListing

    public init(
        commandID: UUID,
        affectedLocationID: UUID,
        listing: ImageLocationDisclosureListing
    ) {
        self.commandID = commandID
        self.affectedLocationID = affectedLocationID
        self.listing = listing
    }

    public func validate(commandID expectedCommandID: UUID, imageID: UUID) throws {
        guard commandID == expectedCommandID,
              listing.canonicalImageID == imageID else {
            throw ImageLocationContractError.invalid(
                "The image-location mutation result is not bound to its command and canonical image."
            )
        }
        try listing.validate()
    }

    public func validate(
        commandID expectedCommandID: UUID,
        for request: ImageLocationAttachmentRequest
    ) throws {
        try request.validate()
        try validate(commandID: expectedCommandID, imageID: request.imageID)
        guard affectedLocationID == expectedCommandID,
              listing.revision == request.expectedRevision + 1,
              let attached = listing.locations.first(where: { $0.id == affectedLocationID }),
              attached.ownership == .referenced,
              !attached.isPrimary else {
            throw ImageLocationContractError.invalid(
                "The referenced image-location result does not prove the requested attachment."
            )
        }
    }

    public func validate(
        commandID expectedCommandID: UUID,
        for request: ImageLocationDetachmentRequest
    ) throws {
        try request.validate()
        try validate(commandID: expectedCommandID, imageID: request.imageID)
        guard affectedLocationID == request.locationID,
              listing.revision == request.expectedRevision + 1,
              !listing.locations.contains(where: { $0.id == request.locationID }) else {
            throw ImageLocationContractError.invalid(
                "The image-location result does not prove the requested detachment."
            )
        }
    }

    public func validate(
        commandID expectedCommandID: UUID,
        for request: ImageLocationPrimarySelectionRequest
    ) throws {
        try request.validate()
        try validate(commandID: expectedCommandID, imageID: request.imageID)
        guard affectedLocationID == request.locationID,
              listing.revision == request.expectedRevision + 1,
              let selected = listing.locations.first(where: { $0.id == request.locationID }),
              selected.isPrimary,
              selected.hasManagedCopy else {
            throw ImageLocationContractError.invalid(
                "The image-location result does not prove the requested primary selection."
            )
        }
    }
}
