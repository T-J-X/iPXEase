import Foundation

public enum OperatingSystemFamily: String, Codable, CaseIterable, Hashable, Sendable {
    case ubuntu
    case debian
    case fedora
    case archLinux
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
    public var kernelArguments: [String]?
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
        kernelArguments: [String]? = nil,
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
        self.kernelArguments = kernelArguments
        self.secureBootPolicy = secureBootPolicy
    }
}

public struct BootProfile: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var imageID: UUID
    public var isEnabled: Bool
    public var isDefault: Bool
    public var sortOrder: Int
    public var timeoutSeconds: Int
    public var allowedFirmware: [FirmwareMode]
    public var kernelArguments: [String]
    public var customScript: String?
    public var revision: UInt64
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        imageID: UUID,
        isEnabled: Bool = true,
        isDefault: Bool = false,
        sortOrder: Int = 0,
        timeoutSeconds: Int = 8,
        allowedFirmware: [FirmwareMode] = FirmwareMode.allCases,
        kernelArguments: [String] = [],
        customScript: String? = nil,
        revision: UInt64 = 1,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.imageID = imageID
        self.isEnabled = isEnabled
        self.isDefault = isDefault
        self.sortOrder = sortOrder
        self.timeoutSeconds = timeoutSeconds
        self.allowedFirmware = allowedFirmware
        self.kernelArguments = kernelArguments
        self.customScript = customScript
        self.revision = revision
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, imageID, isEnabled, isDefault, sortOrder, timeoutSeconds
        case allowedFirmware, kernelArguments, customScript, revision, createdAt, updatedAt
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        imageID = try values.decode(UUID.self, forKey: .imageID)
        isEnabled = try values.decode(Bool.self, forKey: .isEnabled)
        isDefault = try values.decode(Bool.self, forKey: .isDefault)
        sortOrder = try values.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0
        timeoutSeconds = try values.decodeIfPresent(Int.self, forKey: .timeoutSeconds) ?? 8
        allowedFirmware = try values.decode([FirmwareMode].self, forKey: .allowedFirmware)
        kernelArguments = try values.decode([String].self, forKey: .kernelArguments)
        customScript = try values.decodeIfPresent(String.self, forKey: .customScript)
        revision = try values.decodeIfPresent(UInt64.self, forKey: .revision) ?? 1
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        updatedAt = try values.decode(Date.self, forKey: .updatedAt)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(name, forKey: .name)
        try values.encode(imageID, forKey: .imageID)
        try values.encode(isEnabled, forKey: .isEnabled)
        try values.encode(isDefault, forKey: .isDefault)
        try values.encode(sortOrder, forKey: .sortOrder)
        try values.encode(timeoutSeconds, forKey: .timeoutSeconds)
        try values.encode(allowedFirmware, forKey: .allowedFirmware)
        try values.encode(kernelArguments, forKey: .kernelArguments)
        try values.encodeIfPresent(customScript, forKey: .customScript)
        try values.encode(revision, forKey: .revision)
        try values.encode(createdAt, forKey: .createdAt)
        try values.encode(updatedAt, forKey: .updatedAt)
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
