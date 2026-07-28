import Foundation

public enum OperatingSystemFamily: String, Codable, CaseIterable, Hashable, Sendable {
    case ubuntu
    case debian
    case fedora
    case archLinux
    case rhel
    case suse
    case windows
    case custom
    case unknown
}

public enum MachineArchitecture: String, Codable, CaseIterable, Hashable, Sendable {
    case x86_64
    case arm64
    case i386
    case unknown
}

public enum FirmwareMode: String, Codable, CaseIterable, Hashable, Sendable {
    case legacyBIOS
    case uefiX64
}

public enum SecureBootPolicy: String, Codable, CaseIterable, Hashable, Sendable {
    case required
    case supported
    case unsupported
}

public struct OperatingSystemDescriptor: Codable, Hashable, Sendable {
    public var family: OperatingSystemFamily
    public var name: String
    public var release: String?
    public var edition: String?
    public var architecture: MachineArchitecture

    public init(
        family: OperatingSystemFamily,
        name: String,
        release: String? = nil,
        edition: String? = nil,
        architecture: MachineArchitecture = .x86_64
    ) {
        self.family = family
        self.name = name
        self.release = release
        self.edition = edition
        self.architecture = architecture
    }
}

public enum BootAssetKind: String, Codable, CaseIterable, Hashable, Sendable {
    case installationMedia
    case kernel
    case initrd
    case shim
    case wimboot
    case windowsBootManager
    case windowsBCD
    case windowsBootSDI
    case windowsBootWIM
    case metadata
    case other
}

public struct BootAsset: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var kind: BootAssetKind
    public var relativePath: ManagedRelativePath
    public var byteCount: Int64?
    public var sha256: String?

    public init(
        id: UUID = UUID(),
        kind: BootAssetKind,
        relativePath: ManagedRelativePath,
        byteCount: Int64? = nil,
        sha256: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.relativePath = relativePath
        self.byteCount = byteCount
        self.sha256 = sha256
    }
}

public enum BootImageStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case importing
    case ready
    case actionRequired
    case unsupported
    case failed
}

// MARK: - Canonical image identity (Phase 2)

/// How PXE Studio obtained and owns the image file.
///
/// - `managed`: the daemon copied the ISO into the managed library. Removal
///   deletes the file.
/// - `referenced`: the file lives at an external user-controlled location.
///   Removal deletes only the catalog entry.
/// - `hybrid`: originally referenced, then copied to managed storage. Both
///   the managed copy and the external bookmark are tracked.
public enum ImageOwnership: String, Codable, CaseIterable, Hashable, Sendable {
    case managed
    case referenced
    case hybrid
}

/// One physical location of a canonical image.
public struct ImageLocation: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var canonicalImageID: UUID
    public var ownership: ImageOwnership
    /// Path relative to the managed library root (managed/hybrid only).
    public var relativePath: String?
    /// Security-scoped bookmark (referenced/hybrid only).
    public var bookmarkData: Data?
    /// SHA-256 of `bookmarkData` for stable volume identity.
    public var bookmarkSHA256: String?
    /// Opaque volume identifier for detecting volume replacement.
    public var volumeIdentifierHint: String?
    public var isAvailable: Bool
    public var verifiedAt: Date?
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        canonicalImageID: UUID,
        ownership: ImageOwnership,
        relativePath: String? = nil,
        bookmarkData: Data? = nil,
        bookmarkSHA256: String? = nil,
        volumeIdentifierHint: String? = nil,
        isAvailable: Bool = true,
        verifiedAt: Date? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.canonicalImageID = canonicalImageID
        self.ownership = ownership
        self.relativePath = relativePath
        self.bookmarkData = bookmarkData
        self.bookmarkSHA256 = bookmarkSHA256
        self.volumeIdentifierHint = volumeIdentifierHint
        self.isAvailable = isAvailable
        self.verifiedAt = verifiedAt
        self.createdAt = createdAt
    }
}

/// A content-addressed image. The canonical identity is `contentSHA256`.
///
/// Multiple `ImageLocation`s may reference the same canonical image when the
/// same ISO exists at different filesystem paths or volumes.
public struct CanonicalImage: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    /// SHA-256 of the ISO content — the canonical identity.
    public var contentSHA256: String
    public var byteCount: Int64
    public var displayName: String
    public var classification: OperatingSystemDescriptor
    public var state: BootImageStatus
    public var statusMessage: String?
    public var recipeID: String?
    public var supportedFirmware: [FirmwareMode]
    public var secureBootPolicy: SecureBootPolicy
    public var importedAt: Date
    public var updatedAt: Date
    public var locations: [ImageLocation]

    public init(
        id: UUID = UUID(),
        contentSHA256: String,
        byteCount: Int64,
        displayName: String,
        classification: OperatingSystemDescriptor = OperatingSystemDescriptor(family: .unknown, name: "Unknown"),
        state: BootImageStatus = .importing,
        statusMessage: String? = nil,
        recipeID: String? = nil,
        supportedFirmware: [FirmwareMode] = [],
        secureBootPolicy: SecureBootPolicy = .unsupported,
        importedAt: Date = Date(),
        updatedAt: Date = Date(),
        locations: [ImageLocation] = []
    ) {
        self.id = id
        self.contentSHA256 = contentSHA256
        self.byteCount = byteCount
        self.displayName = displayName
        self.classification = classification
        self.state = state
        self.statusMessage = statusMessage
        self.recipeID = recipeID
        self.supportedFirmware = supportedFirmware
        self.secureBootPolicy = secureBootPolicy
        self.importedAt = importedAt
        self.updatedAt = updatedAt
        self.locations = locations
    }

    /// The best available managed location for this canonical image.
    public var managedLocation: ImageLocation? {
        locations.first { $0.ownership != .referenced && $0.relativePath != nil && $0.isAvailable }
    }
}

/// Cursor for paginating canonical images with stable ordering.
public struct CanonicalImageCursor: Codable, Hashable, Sendable {
    public var displayName: String
    public var id: UUID

    public init(displayName: String, id: UUID) {
        self.displayName = displayName
        self.id = id
    }
}

public struct BootImage: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var displayName: String
    public var sourceFilename: String
    public var sha256: String
    public var byteCount: Int64
    public var importedAt: Date
    public var updatedAt: Date
    public var operatingSystem: OperatingSystemDescriptor
    public var recipeID: String?
    public var status: BootImageStatus
    public var statusMessage: String?
    public var relativeISOPath: ManagedRelativePath
    public var assets: [BootAsset]
    public var supportedFirmware: [FirmwareMode]
    public var secureBootPolicy: SecureBootPolicy

    public init(
        id: UUID = UUID(),
        displayName: String,
        sourceFilename: String,
        sha256: String,
        byteCount: Int64,
        importedAt: Date = Date(),
        updatedAt: Date = Date(),
        operatingSystem: OperatingSystemDescriptor,
        recipeID: String? = nil,
        status: BootImageStatus,
        statusMessage: String? = nil,
        relativeISOPath: ManagedRelativePath,
        assets: [BootAsset] = [],
        supportedFirmware: [FirmwareMode] = [],
        secureBootPolicy: SecureBootPolicy = .unsupported
    ) {
        self.id = id
        self.displayName = displayName
        self.sourceFilename = sourceFilename
        self.sha256 = sha256
        self.byteCount = byteCount
        self.importedAt = importedAt
        self.updatedAt = updatedAt
        self.operatingSystem = operatingSystem
        self.recipeID = recipeID
        self.status = status
        self.statusMessage = statusMessage
        self.relativeISOPath = relativeISOPath
        self.assets = assets
        self.supportedFirmware = supportedFirmware
        self.secureBootPolicy = secureBootPolicy
    }
}

public struct BootProfile: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var imageID: UUID
    public var isEnabled: Bool
    public var isDefault: Bool
    public var allowedFirmware: [FirmwareMode]
    public var kernelArguments: [String]
    public var customScript: String?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        imageID: UUID,
        isEnabled: Bool = true,
        isDefault: Bool = false,
        allowedFirmware: [FirmwareMode] = FirmwareMode.allCases,
        kernelArguments: [String] = [],
        customScript: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.imageID = imageID
        self.isEnabled = isEnabled
        self.isDefault = isDefault
        self.allowedFirmware = allowedFirmware
        self.kernelArguments = kernelArguments
        self.customScript = customScript
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct ClientIdentity: Codable, Hashable, Sendable {
    public var macAddress: MACAddress
    public var ipAddress: IPv4Address?
    public var hostName: String?
    public var architecture: MachineArchitecture
    public var firmware: FirmwareMode?
    public var vendor: String?

    public init(
        macAddress: MACAddress,
        ipAddress: IPv4Address? = nil,
        hostName: String? = nil,
        architecture: MachineArchitecture = .unknown,
        firmware: FirmwareMode? = nil,
        vendor: String? = nil
    ) {
        self.macAddress = macAddress
        self.ipAddress = ipAddress
        self.hostName = hostName
        self.architecture = architecture
        self.firmware = firmware
        self.vendor = vendor
    }
}

public enum ClientSessionStage: String, Codable, CaseIterable, Hashable, Sendable {
    case discovered
    case proxyDHCPOffered
    case tftpBootstrap
    case ipxeMenu
    case transferringAssets
    case installerStarted
    case completed
    case failed
}

public struct ClientSessionEvent: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var sequence: UInt64
    public var timestamp: Date
    public var stage: ClientSessionStage
    public var message: String

    public init(
        id: UUID = UUID(),
        sequence: UInt64,
        timestamp: Date = Date(),
        stage: ClientSessionStage,
        message: String
    ) {
        self.id = id
        self.sequence = sequence
        self.timestamp = timestamp
        self.stage = stage
        self.message = message
    }
}

public struct ClientSession: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var client: ClientIdentity
    public var startedAt: Date
    public var endedAt: Date?
    public var stage: ClientSessionStage
    public var imageID: UUID?
    public var profileID: UUID?
    public var bytesTransferred: Int64
    public var errorDescription: String?
    public var events: [ClientSessionEvent]

    public init(
        id: UUID = UUID(),
        client: ClientIdentity,
        startedAt: Date = Date(),
        endedAt: Date? = nil,
        stage: ClientSessionStage = .discovered,
        imageID: UUID? = nil,
        profileID: UUID? = nil,
        bytesTransferred: Int64 = 0,
        errorDescription: String? = nil,
        events: [ClientSessionEvent] = []
    ) {
        self.id = id
        self.client = client
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.stage = stage
        self.imageID = imageID
        self.profileID = profileID
        self.bytesTransferred = bytesTransferred
        self.errorDescription = errorDescription
        self.events = events
    }
}

public enum ImportPhase: String, Codable, CaseIterable, Hashable, Sendable {
    case queued
    case copying
    case inspecting
    case matchingRecipe
    case extracting
    case generatingScripts
    case validating
    case complete
}

public enum ImportJobState: String, Codable, CaseIterable, Hashable, Sendable {
    case queued
    case running
    case succeeded
    case failed
    case cancelled
}

public struct ImportJob: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var sourceFilename: String
    public var startedAt: Date?
    public var completedAt: Date?
    public var state: ImportJobState
    public var phase: ImportPhase
    public var progress: Double
    public var bytesCopied: Int64
    public var totalBytes: Int64?
    public var imageID: UUID?
    public var message: String?
    public var errorDescription: String?

    public init(
        id: UUID = UUID(),
        sourceFilename: String,
        startedAt: Date? = nil,
        completedAt: Date? = nil,
        state: ImportJobState = .queued,
        phase: ImportPhase = .queued,
        progress: Double = 0,
        bytesCopied: Int64 = 0,
        totalBytes: Int64? = nil,
        imageID: UUID? = nil,
        message: String? = nil,
        errorDescription: String? = nil
    ) {
        self.id = id
        self.sourceFilename = sourceFilename
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.state = state
        self.phase = phase
        self.progress = min(max(progress, 0), 1)
        self.bytesCopied = max(bytesCopied, 0)
        self.totalBytes = totalBytes
        self.imageID = imageID
        self.message = message
        self.errorDescription = errorDescription
    }
}
