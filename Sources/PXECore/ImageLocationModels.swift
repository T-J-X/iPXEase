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
        ownership == .managed || ownership == .legacyHybrid
    }

    public var hasReferencedFile: Bool {
        ownership == .referenced || ownership == .legacyHybrid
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
            guard !storedFilename.isEmpty,
                  storedFilename.utf8.count <= 255,
                  !storedFilename.contains("\0"),
                  URL(fileURLWithPath: storedFilename).lastPathComponent == storedFilename,
                  storedFilename != ".",
                  storedFilename != ".." else {
                throw ImageLocationContractError.invalid("The managed image filename is unsafe or invalid.")
            }
        }
        if let bookmarkData {
            guard !bookmarkData.isEmpty,
                  bookmarkData.count <= Self.maximumBookmarkBytes,
                  bookmarkSHA256 == OpaqueBookmarkGrant.digest(bookmarkData) else {
                throw ImageLocationContractError.invalid(
                    "The image-location bookmark is empty, oversized, or does not match its digest."
                )
            }
        } else if bookmarkSHA256 != nil {
            throw ImageLocationContractError.invalid("The image-location bookmark digest has no bookmark bytes.")
        }
        if let volumeIdentifierHint {
            guard volumeIdentifierHint.utf8.count <= 512,
                  !volumeIdentifierHint.contains("\0"),
                  !volumeIdentifierHint.contains("\r"),
                  !volumeIdentifierHint.contains("\n") else {
                throw ImageLocationContractError.invalid("The image-location volume hint is invalid or too long.")
            }
        }
        guard createdAt.timeIntervalSinceReferenceDate.isFinite,
              verifiedAt?.timeIntervalSinceReferenceDate.isFinite ?? true else {
            throw ImageLocationContractError.invalid("The image-location timestamp is invalid.")
        }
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
        let hasManaged = locations.contains(where: \.hasManagedCopy)
        let hasReferenced = locations.contains(where: \.hasReferencedFile)
        return switch (hasManaged, hasReferenced) {
        case (true, true): .hybrid
        case (false, true): .referenced
        case (true, false), (false, false): .managed
        }
    }
}
