import Foundation

public enum CatalogMetadataContractError: Error, LocalizedError, Sendable, Equatable {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): message
        }
    }
}

public enum CatalogOperationKind: String, Codable, CaseIterable, Hashable, Sendable {
    case importImage
    case prepareReferencedImage
    /// Explicit read-only reinspection of an already managed Windows image.
    /// SQLite schema 26 binds this reader capability; earlier readers must
    /// refuse the catalog before decoding the new durable operation kind.
    case reinspectManagedWindowsImage
    case removeImage
    case scanSource
    case downloadMedia
    case verifyCompatibility
    /// Durable retry receipt for a metadata change whose immutable boot menu
    /// publication is still pending. This is distinct from image import or
    /// removal because the catalog commit has already completed.
    case publishCatalog
}

public enum CatalogOperationPhase: String, Codable, CaseIterable, Hashable, Sendable {
    case queued
    case running
    case awaitingAction
    case complete
    case failed
    case cancelled

    public var isTerminal: Bool {
        switch self {
        case .complete, .failed, .cancelled: true
        case .queued, .running, .awaitingAction: false
        }
    }
}

public struct CatalogOperation: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var kind: CatalogOperationKind
    public var phase: CatalogOperationPhase
    public var imageID: UUID?
    public var requestedAt: Date
    public var updatedAt: Date
    public var completedAt: Date?
    public var progressCompleted: Int64
    public var progressTotal: Int64?
    public var message: String?
    public var failureCode: String?
    public var isRetryable: Bool

    public init(
        id: UUID = UUID(),
        kind: CatalogOperationKind,
        phase: CatalogOperationPhase = .queued,
        imageID: UUID? = nil,
        requestedAt: Date = Date(),
        updatedAt: Date = Date(),
        completedAt: Date? = nil,
        progressCompleted: Int64 = 0,
        progressTotal: Int64? = nil,
        message: String? = nil,
        failureCode: String? = nil,
        isRetryable: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.phase = phase
        self.imageID = imageID
        self.requestedAt = requestedAt
        self.updatedAt = updatedAt
        self.completedAt = completedAt
        self.progressCompleted = progressCompleted
        self.progressTotal = progressTotal
        self.message = message
        self.failureCode = failureCode
        self.isRetryable = isRetryable
    }

    public func validateForPersistence() throws {
        try CatalogMetadataValidation.date(requestedAt, field: "operation request time")
        try CatalogMetadataValidation.date(updatedAt, field: "operation update time")
        guard updatedAt >= requestedAt, progressCompleted >= 0,
              progressTotal.map({ $0 >= progressCompleted }) ?? true else {
            throw CatalogMetadataContractError.invalid("The catalog operation has invalid time or progress metadata.")
        }
        if let completedAt {
            try CatalogMetadataValidation.date(completedAt, field: "operation completion time")
            guard phase.isTerminal, completedAt >= requestedAt, completedAt <= updatedAt else {
                throw CatalogMetadataContractError.invalid("Only a terminal operation may have a valid completion time.")
            }
        } else if phase.isTerminal {
            throw CatalogMetadataContractError.invalid("A terminal operation requires a completion time.")
        }
        try CatalogMetadataValidation.optionalText(message, field: "operation message", maximumBytes: 4_096)
        try CatalogMetadataValidation.optionalText(failureCode, field: "operation failure code", maximumBytes: 128)
        guard (phase != .failed || failureCode != nil),
              (failureCode == nil || phase == .failed || phase == .awaitingAction),
              (!isRetryable || phase == .failed || phase == .awaitingAction) else {
            throw CatalogMetadataContractError.invalid("Operation failure and retry metadata is inconsistent.")
        }
    }
}

public enum CatalogTrustState: String, Codable, CaseIterable, Hashable, Sendable {
    case bundled
    case verified
    case unverified
    case revoked
    case failed
}

public enum CatalogProviderKind: String, Codable, CaseIterable, Hashable, Sendable {
    case builtIn
    case recipeManifest
    case downloadCatalog
    case custom
}

public struct CatalogProvider: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var kind: CatalogProviderKind
    public var manifestURL: URL?
    public var manifestSHA256: String?
    public var trustState: CatalogTrustState
    public var isEnabled: Bool
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String,
        name: String,
        kind: CatalogProviderKind,
        manifestURL: URL? = nil,
        manifestSHA256: String? = nil,
        trustState: CatalogTrustState,
        isEnabled: Bool = true,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.manifestURL = manifestURL
        self.manifestSHA256 = manifestSHA256
        self.trustState = trustState
        self.isEnabled = isEnabled
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public func validateForPersistence() throws {
        try CatalogMetadataValidation.text(id, field: "provider identifier", maximumBytes: 255)
        try CatalogMetadataValidation.text(name, field: "provider name", maximumBytes: 255)
        try CatalogMetadataValidation.remoteURL(manifestURL, field: "provider manifest URL")
        try CatalogMetadataValidation.optionalDigest(manifestSHA256, field: "provider manifest digest")
        guard (manifestURL == nil) == (manifestSHA256 == nil) else {
            throw CatalogMetadataContractError.invalid("A provider manifest URL and digest must be supplied together.")
        }
        try CatalogMetadataValidation.timestampPair(createdAt: createdAt, updatedAt: updatedAt, field: "provider")
    }
}

public struct CatalogRecipe: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var version: String
    public var displayName: String
    public var providerID: String?
    public var family: OperatingSystemFamily
    public var releaseConstraint: String?
    public var architecture: MachineArchitecture
    public var strategy: RecipeBootStrategy
    public var secureBootPolicy: SecureBootPolicy
    public var provenanceURL: URL?
    public var manifestSHA256: String
    public var trustState: CatalogTrustState
    public var isEnabled: Bool
    public var installedAt: Date
    public var updatedAt: Date

    public init(
        id: String,
        version: String,
        displayName: String,
        providerID: String? = nil,
        family: OperatingSystemFamily,
        releaseConstraint: String? = nil,
        architecture: MachineArchitecture,
        strategy: RecipeBootStrategy,
        secureBootPolicy: SecureBootPolicy,
        provenanceURL: URL? = nil,
        manifestSHA256: String,
        trustState: CatalogTrustState,
        isEnabled: Bool = true,
        installedAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.version = version
        self.displayName = displayName
        self.providerID = providerID
        self.family = family
        self.releaseConstraint = releaseConstraint
        self.architecture = architecture
        self.strategy = strategy
        self.secureBootPolicy = secureBootPolicy
        self.provenanceURL = provenanceURL
        self.manifestSHA256 = manifestSHA256
        self.trustState = trustState
        self.isEnabled = isEnabled
        self.installedAt = installedAt
        self.updatedAt = updatedAt
    }

    public func validateForPersistence() throws {
        try CatalogMetadataValidation.text(id, field: "recipe identifier", maximumBytes: 255)
        try CatalogMetadataValidation.text(version, field: "recipe version", maximumBytes: 64)
        try CatalogMetadataValidation.text(displayName, field: "recipe display name", maximumBytes: 255)
        try CatalogMetadataValidation.optionalText(providerID, field: "recipe provider identifier", maximumBytes: 255)
        try CatalogMetadataValidation.optionalText(releaseConstraint, field: "recipe release constraint", maximumBytes: 255)
        try CatalogMetadataValidation.remoteURL(provenanceURL, field: "recipe provenance URL")
        try CatalogMetadataValidation.digest(manifestSHA256, field: "recipe manifest digest")
        try CatalogMetadataValidation.timestampPair(createdAt: installedAt, updatedAt: updatedAt, field: "recipe")
    }
}

public enum CompatibilityEvidenceKind: String, Codable, CaseIterable, Hashable, Sendable {
    case signatureValidation
    case staticAnalysis
    case virtualBoot
    case physicalBoot
    case manualReview
}

public enum CompatibilityEvidenceState: String, Codable, CaseIterable, Hashable, Sendable {
    case pending
    case passed
    case warning
    case failed
    case expired
}

public struct CompatibilityEvidence: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var imageID: UUID?
    public var recipeID: String?
    public var providerID: String?
    public var kind: CompatibilityEvidenceKind
    public var state: CompatibilityEvidenceState
    public var artifactRelativePath: String?
    public var artifactSHA256: String?
    public var capturedAt: Date
    public var expiresAt: Date?
    public var notes: String?

    public init(
        id: UUID = UUID(),
        imageID: UUID? = nil,
        recipeID: String? = nil,
        providerID: String? = nil,
        kind: CompatibilityEvidenceKind,
        state: CompatibilityEvidenceState,
        artifactRelativePath: String? = nil,
        artifactSHA256: String? = nil,
        capturedAt: Date = Date(),
        expiresAt: Date? = nil,
        notes: String? = nil
    ) {
        self.id = id
        self.imageID = imageID
        self.recipeID = recipeID
        self.providerID = providerID
        self.kind = kind
        self.state = state
        self.artifactRelativePath = artifactRelativePath
        self.artifactSHA256 = artifactSHA256
        self.capturedAt = capturedAt
        self.expiresAt = expiresAt
        self.notes = notes
    }

    public func validateForPersistence() throws {
        try CatalogMetadataValidation.optionalText(recipeID, field: "evidence recipe identifier", maximumBytes: 255)
        try CatalogMetadataValidation.optionalText(providerID, field: "evidence provider identifier", maximumBytes: 255)
        if let artifactRelativePath {
            _ = try ManagedRelativePath(artifactRelativePath)
        }
        try CatalogMetadataValidation.optionalDigest(artifactSHA256, field: "evidence artifact digest")
        guard (artifactRelativePath == nil) == (artifactSHA256 == nil) else {
            throw CatalogMetadataContractError.invalid("An evidence artifact path and digest must be supplied together.")
        }
        try CatalogMetadataValidation.date(capturedAt, field: "evidence capture time")
        if let expiresAt {
            try CatalogMetadataValidation.date(expiresAt, field: "evidence expiry time")
            guard expiresAt >= capturedAt else {
                throw CatalogMetadataContractError.invalid("Evidence cannot expire before it was captured.")
            }
        }
        try CatalogMetadataValidation.optionalText(notes, field: "evidence notes", maximumBytes: 4_096)
    }
}

/// A durable, owner-gated summary of a user-selected Windows driver source.
/// It records only bounded inventory facts and a presentation hint. The helper
/// never treats this record as permission to extract, inject, or publish a
/// driver; a future qualified WinPE pipeline must re-open the source and bind
/// every selected payload to fresh evidence.
public enum WindowsDriverSourceKind: String, Codable, CaseIterable, Hashable, Sendable {
    case extractedDirectory
    case selfExtractingExecutable
}

public enum WindowsDriverSourceDisposition: String, Codable, CaseIterable, Hashable, Sendable {
    case inventoryReady
    case requiresExtraction
    case noDriverINF
}

public struct WindowsDriverSourceRecord: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var sourceKind: WindowsDriverSourceKind
    public var sourceName: String
    public var displayHint: String
    public var sourceSHA256: String
    public var sourceByteCount: Int64
    public var disposition: WindowsDriverSourceDisposition
    public var infRecordCount: Int
    public var executableRecordCount: Int
    public var architectureCount: Int
    public var hardwareIDCount: Int
    public var inspectedAt: Date
    public var createdAt: Date
    public var updatedAt: Date
    public var revision: UInt64

    public init(
        id: UUID = UUID(),
        sourceKind: WindowsDriverSourceKind,
        sourceName: String,
        displayHint: String,
        sourceSHA256: String,
        sourceByteCount: Int64,
        disposition: WindowsDriverSourceDisposition,
        infRecordCount: Int,
        executableRecordCount: Int = 0,
        architectureCount: Int,
        hardwareIDCount: Int,
        inspectedAt: Date? = nil,
        createdAt: Date? = nil,
        updatedAt: Date? = nil,
        revision: UInt64 = 1
    ) {
        self.id = id
        self.sourceKind = sourceKind
        self.sourceName = sourceName
        self.displayHint = displayHint
        self.sourceSHA256 = sourceSHA256
        self.sourceByteCount = sourceByteCount
        self.disposition = disposition
        self.infRecordCount = infRecordCount
        self.executableRecordCount = executableRecordCount
        self.architectureCount = architectureCount
        self.hardwareIDCount = hardwareIDCount
        // A newly reviewed source starts at its inspection time. Independently
        // evaluated Date defaults could otherwise create it after inspection.
        let inspectionTime = inspectedAt ?? Date()
        self.inspectedAt = inspectionTime
        self.createdAt = createdAt ?? inspectionTime
        self.updatedAt = updatedAt ?? inspectionTime
        self.revision = revision
    }

    public func validateForPersistence() throws {
        try CatalogMetadataValidation.text(sourceName, field: "driver source name", maximumBytes: 255)
        try CatalogMetadataValidation.text(displayHint, field: "driver source display hint", maximumBytes: 512)
        try CatalogMetadataValidation.digest(sourceSHA256, field: "driver source digest")
        guard sourceByteCount > 0,
              infRecordCount >= 0, infRecordCount <= 1_024,
              executableRecordCount >= 0, executableRecordCount <= 1_024,
              architectureCount >= 0, architectureCount <= 64,
              hardwareIDCount >= 0, hardwareIDCount <= 16_384,
              (1...UInt64(Int64.max)).contains(revision) else {
            throw CatalogMetadataContractError.invalid("The Windows driver source record exceeds its safety bounds.")
        }
        try CatalogMetadataValidation.date(inspectedAt, field: "driver source inspection time")
        try CatalogMetadataValidation.timestampPair(createdAt: createdAt, updatedAt: updatedAt, field: "driver source")
        guard createdAt <= inspectedAt, inspectedAt <= updatedAt else {
            throw CatalogMetadataContractError.invalid("The driver source inspection time must fall between record creation and update.")
        }
        if sourceKind == .selfExtractingExecutable {
            guard disposition == .requiresExtraction else {
                throw CatalogMetadataContractError.invalid("A self-extracting driver source must remain extraction-gated.")
            }
        }
        if disposition == .noDriverINF {
            guard infRecordCount == 0 else {
                throw CatalogMetadataContractError.invalid("A no-INF driver source cannot report INF records.")
            }
        }
    }
}

/// The only package-level unit that an attended or unattended Windows flow may
/// select.  A source summary is not sufficient: the selected INF, catalog,
/// payload closure, exact hardware IDs, and worker-produced trust result must
/// travel together as one reviewable record.
public enum WindowsDriverTrustStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case notEvaluated
    case verified
    case unsigned
    case tampered
    case revoked
    case expired
    case unsupported
}

public enum WindowsDriverDeliveryMode: String, Codable, CaseIterable, Hashable, Sendable {
    case attendedLoadDriver
    case unattendedAutomatic
}

public enum WindowsDriverInstallPhase: String, Codable, CaseIterable, Hashable, Sendable {
    case winPEBootstrap
    case windowsPEShare
    case offlineServicing
    case installedOSFirstBoot
}

public struct WindowsDriverPackageRecord: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var sourceID: UUID
    public var infRelativePath: String
    public var catalogRelativePath: String?
    public var payloadRelativePaths: [String]
    public var infSHA256: String
    public var catalogSHA256: String?
    public var payloadSHA256: [String: String]
    public var provider: String
    public var className: String
    public var driverDate: String?
    public var driverVersion: String?
    public var architecture: MachineArchitecture
    public var decoratedOSConstraints: [String]
    public var hardwareIDs: [String]
    public var trust: WindowsDriverTrustStatus
    public var deliveryModes: Set<WindowsDriverDeliveryMode>
    public var installPhases: Set<WindowsDriverInstallPhase>
    public var provenance: String
    public var license: String

    public init(
        id: UUID = UUID(),
        sourceID: UUID,
        infRelativePath: String,
        catalogRelativePath: String? = nil,
        payloadRelativePaths: [String],
        infSHA256: String,
        catalogSHA256: String? = nil,
        payloadSHA256: [String: String],
        provider: String,
        className: String,
        driverDate: String? = nil,
        driverVersion: String? = nil,
        architecture: MachineArchitecture,
        decoratedOSConstraints: [String],
        hardwareIDs: [String],
        trust: WindowsDriverTrustStatus = .notEvaluated,
        deliveryModes: Set<WindowsDriverDeliveryMode> = [.attendedLoadDriver],
        installPhases: Set<WindowsDriverInstallPhase> = [.windowsPEShare],
        provenance: String,
        license: String
    ) {
        self.id = id
        self.sourceID = sourceID
        self.infRelativePath = infRelativePath
        self.catalogRelativePath = catalogRelativePath
        self.payloadRelativePaths = payloadRelativePaths
        self.infSHA256 = infSHA256
        self.catalogSHA256 = catalogSHA256
        self.payloadSHA256 = payloadSHA256
        self.provider = provider
        self.className = className
        self.driverDate = driverDate
        self.driverVersion = driverVersion
        self.architecture = architecture
        self.decoratedOSConstraints = decoratedOSConstraints
        self.hardwareIDs = hardwareIDs
        self.trust = trust
        self.deliveryModes = deliveryModes
        self.installPhases = installPhases
        self.provenance = provenance
        self.license = license
    }

    public func validateForQualification() throws {
        guard id != PXECoreContractIdentifiers.zeroUUID,
              sourceID != PXECoreContractIdentifiers.zeroUUID else {
            throw CatalogMetadataContractError.invalid("A driver package must have non-zero identity.")
        }
        guard !infRelativePath.isEmpty else {
            throw CatalogMetadataContractError.invalid("The driver INF path is empty.")
        }
        _ = try ManagedRelativePath(infRelativePath)
        if let catalogRelativePath {
            guard !catalogRelativePath.isEmpty else {
                throw CatalogMetadataContractError.invalid("The driver catalog path is empty.")
            }
            _ = try ManagedRelativePath(catalogRelativePath)
        }
        guard !payloadRelativePaths.isEmpty,
              Set(payloadRelativePaths).count == payloadRelativePaths.count,
              Set(payloadSHA256.keys) == Set(payloadRelativePaths),
              !provider.isEmpty,
              !className.isEmpty,
              architecture != .unknown,
              !decoratedOSConstraints.isEmpty,
              !hardwareIDs.isEmpty,
              !deliveryModes.isEmpty,
              !installPhases.isEmpty,
              !provenance.isEmpty,
              !license.isEmpty else {
            throw CatalogMetadataContractError.invalid("The driver package is incomplete or ambiguous.")
        }
        try CatalogMetadataValidation.digest(infSHA256, field: "driver INF digest")
        try CatalogMetadataValidation.optionalDigest(catalogSHA256, field: "driver catalog digest")
        for path in payloadRelativePaths { _ = try ManagedRelativePath(path) }
        for (path, digest) in payloadSHA256 {
            _ = try ManagedRelativePath(path)
            try CatalogMetadataValidation.digest(digest, field: "driver payload digest")
        }
        for id in hardwareIDs {
            guard !id.isEmpty, id.count <= 160, !id.contains(where: { $0.isWhitespace }) else {
                throw CatalogMetadataContractError.invalid("A driver hardware ID is invalid.")
            }
        }
        guard trust == .verified else {
            throw CatalogMetadataContractError.invalid("The driver package is not verified by the supported Windows worker.")
        }
    }
}

public struct WindowsDriverTargetInventory: Codable, Hashable, Sendable {
    public var architecture: MachineArchitecture
    public var operatingSystem: String
    public var hardwareIDs: [String]

    public init(architecture: MachineArchitecture, operatingSystem: String, hardwareIDs: [String]) {
        self.architecture = architecture
        self.operatingSystem = operatingSystem
        self.hardwareIDs = hardwareIDs
    }
}

public struct WindowsDriverPackageSelection: Codable, Hashable, Sendable {
    public var target: WindowsDriverTargetInventory
    public var packages: [WindowsDriverPackageRecord]
    public var missingHardwareIDs: [String]
    public var blockReason: String?

    public var isReady: Bool {
        blockReason == nil && missingHardwareIDs.isEmpty
            && (!packages.isEmpty || target.hardwareIDs.isEmpty)
    }

    public init(
        target: WindowsDriverTargetInventory,
        packages: [WindowsDriverPackageRecord],
        missingHardwareIDs: [String],
        blockReason: String? = nil
    ) {
        self.target = target
        self.packages = packages
        self.missingHardwareIDs = missingHardwareIDs
        self.blockReason = blockReason
    }
}

public struct WindowsDriverSourceDeletion: Codable, Hashable, Sendable {
    public var id: UUID
    public var expectedRevision: UInt64

    public init(id: UUID, expectedRevision: UInt64) {
        self.id = id
        self.expectedRevision = expectedRevision
    }

    public func validateForPersistence() throws {
        guard (1...UInt64(Int64.max)).contains(expectedRevision) else {
            throw CatalogMetadataContractError.invalid("The driver source deletion revision is invalid.")
        }
    }
}

public struct ImageCategory: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var parentID: UUID?
    public var name: String
    public var sortOrder: Int
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        parentID: UUID? = nil,
        name: String,
        sortOrder: Int = 0,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.parentID = parentID
        self.name = name
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public func validateForPersistence() throws {
        guard parentID != id, sortOrder >= 0 else {
            throw CatalogMetadataContractError.invalid("A category cannot parent itself or have a negative sort order.")
        }
        try CatalogMetadataValidation.text(name, field: "category name", maximumBytes: 120)
        try CatalogMetadataValidation.timestampPair(createdAt: createdAt, updatedAt: updatedAt, field: "category")
    }
}

public struct ImageTag: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(id: UUID = UUID(), name: String, createdAt: Date = Date(), updatedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public func validateForPersistence() throws {
        try CatalogMetadataValidation.text(name, field: "tag name", maximumBytes: 64)
        try CatalogMetadataValidation.timestampPair(createdAt: createdAt, updatedAt: updatedAt, field: "tag")
    }
}

public struct ImageCategoryMembership: Codable, Hashable, Sendable {
    public var imageID: UUID
    public var categoryID: UUID
    public var createdAt: Date

    public init(imageID: UUID, categoryID: UUID, createdAt: Date = Date()) {
        self.imageID = imageID
        self.categoryID = categoryID
        self.createdAt = createdAt
    }
}

public struct ImageTagMembership: Codable, Hashable, Sendable {
    public var imageID: UUID
    public var tagID: UUID
    public var createdAt: Date

    public init(imageID: UUID, tagID: UUID, createdAt: Date = Date()) {
        self.imageID = imageID
        self.tagID = tagID
        self.createdAt = createdAt
    }
}

public struct CatalogMetadataSnapshot: Codable, Hashable, Sendable {
    public var operations: [CatalogOperation]
    public var profiles: [BootProfile]
    public var sessions: [ClientSession]
    public var recipes: [CatalogRecipe]
    public var providers: [CatalogProvider]
    public var evidence: [CompatibilityEvidence]
    public var categories: [ImageCategory]
    public var tags: [ImageTag]
    public var categoryMemberships: [ImageCategoryMembership]
    public var tagMemberships: [ImageTagMembership]
    public var windowsDriverSources: [WindowsDriverSourceRecord]

    public init(
        operations: [CatalogOperation] = [],
        profiles: [BootProfile] = [],
        sessions: [ClientSession] = [],
        recipes: [CatalogRecipe] = [],
        providers: [CatalogProvider] = [],
        evidence: [CompatibilityEvidence] = [],
        categories: [ImageCategory] = [],
        tags: [ImageTag] = [],
        categoryMemberships: [ImageCategoryMembership] = [],
        tagMemberships: [ImageTagMembership] = [],
        windowsDriverSources: [WindowsDriverSourceRecord] = []
    ) {
        self.operations = operations
        self.profiles = profiles
        self.sessions = sessions
        self.recipes = recipes
        self.providers = providers
        self.evidence = evidence
        self.categories = categories
        self.tags = tags
        self.categoryMemberships = categoryMemberships
        self.tagMemberships = tagMemberships
        self.windowsDriverSources = windowsDriverSources
    }
}

public enum CatalogMetadataKind: String, Codable, CaseIterable, Hashable, Sendable {
    case operations
    case profiles
    case sessions
    case sessionEvents
    case recipes
    case providers
    case evidence
    case categories
    case tags
    case categoryMemberships
    case tagMemberships
    case windowsDriverSources
}

public struct CatalogMetadataCursor: Codable, Hashable, Sendable {
    public var kind: CatalogMetadataKind
    public var revision: UInt64
    public var offset: Int
    public var scopeID: UUID?

    public init(kind: CatalogMetadataKind, revision: UInt64, offset: Int, scopeID: UUID? = nil) {
        self.kind = kind
        self.revision = revision
        self.offset = offset
        self.scopeID = scopeID
    }
}

public struct ClientSessionSummary: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var client: ClientIdentity
    public var startedAt: Date
    public var endedAt: Date?
    public var stage: ClientSessionStage
    public var imageID: UUID?
    public var profileID: UUID?
    public var bytesTransferred: Int64
    public var errorDescription: String?
    public var deploymentRun: DeploymentRunIdentity?

    public init(session: ClientSession) {
        id = session.id
        client = session.client
        startedAt = session.startedAt
        endedAt = session.endedAt
        stage = session.stage
        imageID = session.imageID
        profileID = session.profileID
        bytesTransferred = session.bytesTransferred
        errorDescription = session.errorDescription
        deploymentRun = session.deploymentRun
    }
}

public enum CatalogMetadataPageValues: Codable, Hashable, Sendable {
    case operations([CatalogOperation])
    case profiles([BootProfile])
    case sessions([ClientSessionSummary])
    case sessionEvents([ClientSessionEvent])
    case recipes([CatalogRecipe])
    case providers([CatalogProvider])
    case evidence([CompatibilityEvidence])
    case categories([ImageCategory])
    case tags([ImageTag])
    case categoryMemberships([ImageCategoryMembership])
    case tagMemberships([ImageTagMembership])
    case windowsDriverSources([WindowsDriverSourceRecord])

    public var kind: CatalogMetadataKind {
        switch self {
        case .operations: .operations
        case .profiles: .profiles
        case .sessions: .sessions
        case .sessionEvents: .sessionEvents
        case .recipes: .recipes
        case .providers: .providers
        case .evidence: .evidence
        case .categories: .categories
        case .tags: .tags
        case .categoryMemberships: .categoryMemberships
        case .tagMemberships: .tagMemberships
        case .windowsDriverSources: .windowsDriverSources
        }
    }

    public var count: Int {
        switch self {
        case .operations(let values): values.count
        case .profiles(let values): values.count
        case .sessions(let values): values.count
        case .sessionEvents(let values): values.count
        case .recipes(let values): values.count
        case .providers(let values): values.count
        case .evidence(let values): values.count
        case .categories(let values): values.count
        case .tags(let values): values.count
        case .categoryMemberships(let values): values.count
        case .tagMemberships(let values): values.count
        case .windowsDriverSources(let values): values.count
        }
    }

    public func prefix(_ maximumCount: Int) -> Self {
        switch self {
        case .operations(let values): .operations(Array(values.prefix(maximumCount)))
        case .profiles(let values): .profiles(Array(values.prefix(maximumCount)))
        case .sessions(let values): .sessions(Array(values.prefix(maximumCount)))
        case .sessionEvents(let values): .sessionEvents(Array(values.prefix(maximumCount)))
        case .recipes(let values): .recipes(Array(values.prefix(maximumCount)))
        case .providers(let values): .providers(Array(values.prefix(maximumCount)))
        case .evidence(let values): .evidence(Array(values.prefix(maximumCount)))
        case .categories(let values): .categories(Array(values.prefix(maximumCount)))
        case .tags(let values): .tags(Array(values.prefix(maximumCount)))
        case .categoryMemberships(let values): .categoryMemberships(Array(values.prefix(maximumCount)))
        case .tagMemberships(let values): .tagMemberships(Array(values.prefix(maximumCount)))
        case .windowsDriverSources(let values): .windowsDriverSources(Array(values.prefix(maximumCount)))
        }
    }
}

public struct CatalogMetadataPage: Codable, Hashable, Sendable {
    public var revision: UInt64
    public var values: CatalogMetadataPageValues
    public var nextCursor: CatalogMetadataCursor?

    public init(revision: UInt64, values: CatalogMetadataPageValues, nextCursor: CatalogMetadataCursor? = nil) {
        self.revision = revision
        self.values = values
        self.nextCursor = nextCursor
    }

    public func validate(for request: CatalogMetadataListingRequest) throws {
        try request.validate()
        let startingOffset = request.cursor?.offset ?? 0
        guard values.kind == request.kind,
              values.count <= request.limit,
              request.cursor?.revision == revision || request.cursor == nil,
              nextCursor?.kind == request.kind || nextCursor == nil,
              nextCursor?.revision == revision || nextCursor == nil,
              nextCursor?.scopeID == request.scopeID || nextCursor == nil,
              nextCursor?.offset == startingOffset + values.count || nextCursor == nil,
              nextCursor == nil || values.count == request.limit else {
            throw CatalogMetadataContractError.invalid("The catalog metadata page response is invalid.")
        }
    }
}

public enum CatalogMetadataMutationAction: String, Codable, Hashable, Sendable {
    case upsert
    case remove
    case replace
}

public struct CatalogMetadataMutationReceipt: Codable, Hashable, Sendable {
    public var revision: UInt64
    public var kind: CatalogMetadataKind
    public var recordIdentifier: String
    public var action: CatalogMetadataMutationAction

    public init(
        revision: UInt64,
        kind: CatalogMetadataKind,
        recordIdentifier: String,
        action: CatalogMetadataMutationAction
    ) {
        self.revision = revision
        self.kind = kind
        self.recordIdentifier = recordIdentifier
        self.action = action
    }

    public func validate(for mutation: CatalogMetadataMutation) throws {
        let identity = mutation.receiptIdentity
        guard revision > 0,
              kind == identity.kind,
              recordIdentifier == identity.identifier,
              action == identity.action else {
            throw CatalogMetadataContractError.invalid("The catalog metadata mutation receipt is invalid.")
        }
    }
}

public struct BootProfileDeletion: Codable, Hashable, Sendable {
    public var id: UUID
    public var expectedRevision: UInt64

    public init(id: UUID, expectedRevision: UInt64) {
        self.id = id
        self.expectedRevision = expectedRevision
    }

    public func validateForPersistence() throws {
        guard (1...CatalogMetadataValidation.maximumSQLiteRevision).contains(expectedRevision) else {
            throw CatalogMetadataContractError.invalid("The boot profile deletion revision is invalid.")
        }
    }
}

public struct BootProfileOrderEntry: Codable, Hashable, Sendable {
    public var id: UUID
    public var expectedRevision: UInt64

    public init(id: UUID, expectedRevision: UInt64) {
        self.id = id
        self.expectedRevision = expectedRevision
    }
}

public struct BootProfileOrder: Codable, Hashable, Sendable {
    public var entries: [BootProfileOrderEntry]

    public init(entries: [BootProfileOrderEntry]) {
        self.entries = entries
    }

    public func validateForPersistence() throws {
        guard entries.count <= 10_000,
              Set(entries.map(\.id)).count == entries.count,
              entries.allSatisfy({
                  (1...CatalogMetadataValidation.maximumSQLiteRevision).contains($0.expectedRevision)
              }) else {
            throw CatalogMetadataContractError.invalid("The boot profile order is invalid.")
        }
    }
}

public enum CatalogMetadataMutation: Codable, Hashable, Sendable {
    case upsertOperation(CatalogOperation)
    case removeOperation(UUID)
    case upsertProfile(BootProfile)
    case removeProfile(BootProfileDeletion)
    case reorderProfiles(BootProfileOrder)
    case upsertSession(ClientSession)
    case removeSession(UUID)
    case upsertRecipe(CatalogRecipe)
    case removeRecipe(String)
    case upsertProvider(CatalogProvider)
    case removeProvider(String)
    case upsertEvidence(CompatibilityEvidence)
    case removeEvidence(UUID)
    case upsertCategory(ImageCategory)
    case removeCategory(UUID)
    case setImageCategories(imageID: UUID, categoryIDs: [UUID])
    case upsertTag(ImageTag)
    case removeTag(UUID)
    case setImageTags(imageID: UUID, tagIDs: [UUID])
    case upsertWindowsDriverSource(WindowsDriverSourceRecord)
    case removeWindowsDriverSource(WindowsDriverSourceDeletion)

    public func validateForPersistence() throws {
        switch self {
        case .upsertOperation(let record): try record.validateForPersistence()
        case .upsertProfile(let profile): try profile.validateForPersistence()
        case .removeProfile(let deletion): try deletion.validateForPersistence()
        case .reorderProfiles(let order): try order.validateForPersistence()
        case .upsertSession(let session): try session.validateForPersistence()
        case .upsertRecipe(let recipe): try recipe.validateForPersistence()
        case .upsertProvider(let provider): try provider.validateForPersistence()
        case .upsertEvidence(let evidence): try evidence.validateForPersistence()
        case .upsertCategory(let category): try category.validateForPersistence()
        case .upsertTag(let tag): try tag.validateForPersistence()
        case .setImageCategories(_, let ids), .setImageTags(_, let ids):
            guard ids.count <= 4_096, Set(ids).count == ids.count else {
                throw CatalogMetadataContractError.invalid(
                    "Image metadata membership is duplicated or exceeds its bound."
                )
            }
        case .upsertWindowsDriverSource(let record): try record.validateForPersistence()
        case .removeWindowsDriverSource(let deletion): try deletion.validateForPersistence()
        case .removeRecipe(let id), .removeProvider(let id):
            try CatalogMetadataValidation.text(id, field: "catalog record identifier", maximumBytes: 255)
        case .removeOperation, .removeSession,
             .removeEvidence, .removeCategory, .removeTag:
            break
        }
    }

    public var receiptIdentity: (kind: CatalogMetadataKind, identifier: String, action: CatalogMetadataMutationAction) {
        switch self {
        case .upsertOperation(let value): (.operations, value.id.uuidString, .upsert)
        case .removeOperation(let id): (.operations, id.uuidString, .remove)
        case .upsertProfile(let value): (.profiles, value.id.uuidString, .upsert)
        case .removeProfile(let deletion): (.profiles, deletion.id.uuidString, .remove)
        case .reorderProfiles: (.profiles, "profile-order", .replace)
        case .upsertSession(let value): (.sessions, value.id.uuidString, .upsert)
        case .removeSession(let id): (.sessions, id.uuidString, .remove)
        case .upsertRecipe(let value): (.recipes, value.id, .upsert)
        case .removeRecipe(let id): (.recipes, id, .remove)
        case .upsertProvider(let value): (.providers, value.id, .upsert)
        case .removeProvider(let id): (.providers, id, .remove)
        case .upsertEvidence(let value): (.evidence, value.id.uuidString, .upsert)
        case .removeEvidence(let id): (.evidence, id.uuidString, .remove)
        case .upsertCategory(let value): (.categories, value.id.uuidString, .upsert)
        case .removeCategory(let id): (.categories, id.uuidString, .remove)
        case .setImageCategories(let imageID, _): (.categoryMemberships, imageID.uuidString, .replace)
        case .upsertTag(let value): (.tags, value.id.uuidString, .upsert)
        case .removeTag(let id): (.tags, id.uuidString, .remove)
        case .setImageTags(let imageID, _): (.tagMemberships, imageID.uuidString, .replace)
        case .upsertWindowsDriverSource(let value): (.windowsDriverSources, value.id.uuidString, .upsert)
        case .removeWindowsDriverSource(let value): (.windowsDriverSources, value.id.uuidString, .remove)
        }
    }
}

public struct CatalogMetadataListingRequest: Codable, Hashable, Sendable {
    public static let maximumLimit = 4

    public var kind: CatalogMetadataKind
    public var limit: Int
    public var cursor: CatalogMetadataCursor?
    public var scopeID: UUID?

    public init(
        kind: CatalogMetadataKind = .profiles,
        limit: Int = CatalogMetadataListingRequest.maximumLimit,
        cursor: CatalogMetadataCursor? = nil,
        scopeID: UUID? = nil
    ) {
        self.kind = kind
        self.limit = limit
        self.cursor = cursor
        self.scopeID = scopeID
    }

    public func validate() throws {
        guard (1...Self.maximumLimit).contains(limit),
              (kind == .sessionEvents) == (scopeID != nil),
              cursor?.kind == kind || cursor == nil,
              cursor?.scopeID == scopeID || cursor == nil,
              cursor.map({ $0.offset >= 0 }) ?? true else {
            throw CatalogMetadataContractError.invalid("The catalog metadata page request is invalid.")
        }
    }
}

public struct CatalogMetadataMutationRequest: Codable, Hashable, Sendable {
    public var mutation: CatalogMetadataMutation
    public init(mutation: CatalogMetadataMutation) { self.mutation = mutation }
}

public extension BootProfile {
    func validateForPersistence() throws {
        try CatalogMetadataValidation.text(name, field: "boot profile name", maximumBytes: 120)
        guard !allowedFirmware.isEmpty,
              Set(allowedFirmware).count == allowedFirmware.count,
              sortOrder >= 0,
              sortOrder < 10_000,
              (0...300).contains(timeoutSeconds),
              kernelArguments.count <= 64,
              (1...CatalogMetadataValidation.maximumSQLiteRevision).contains(revision),
              !isDefault || isEnabled else {
            throw CatalogMetadataContractError.invalid("The boot profile has invalid firmware, arguments, or default state.")
        }
        for argument in kernelArguments {
            try CatalogMetadataValidation.text(argument, field: "boot profile kernel argument", maximumBytes: 1_024)
            guard IPXEScriptRenderer.isSafeKernelArgument(argument) else {
                throw CatalogMetadataContractError.invalid(
                    "A boot profile kernel argument must be one printable iPXE token."
                )
            }
        }
        try CatalogMetadataValidation.optionalText(customScript, field: "boot profile custom script", maximumBytes: 65_536, multiline: true)
        switch installMode {
        case .manual:
            guard automatedInstall == nil else {
                throw CatalogMetadataContractError.invalid(
                    "A manual boot profile cannot retain an automated-install configuration reference."
                )
            }
        case .automated:
            guard let automatedInstall else {
                throw CatalogMetadataContractError.invalid(
                    "An automated boot profile requires a hash-bound configuration bundle."
                )
            }
            try automatedInstall.validateForPersistence()
        }
        let localWindowsSource = windowsSMBMode == .notRequired
        guard windowsSMBMode == .authenticatedSession || localWindowsSource || (!isEnabled && !isDefault) else {
            throw CatalogMetadataContractError.invalid(
                "A Windows profile without provider-managed SMB must use an explicit local source, or remain disabled and not be the default."
            )
        }
        if let customization {
            try customization.validateForPersistence()
        }
        try CatalogMetadataValidation.timestampPair(createdAt: createdAt, updatedAt: updatedAt, field: "boot profile")
    }
}

public extension BootInstallCustomizationProfile {
    func validateForPersistence() throws {
        try windowsDriverPayload?.validateForPersistence()
        try CatalogMetadataValidation.optionalText(
            displayName.isEmpty ? nil : displayName,
            field: "customization display name",
            maximumBytes: 120
        )
        try CatalogMetadataValidation.optionalText(
            notes.isEmpty ? nil : notes,
            field: "customization notes",
            maximumBytes: 8_192,
            multiline: true
        )
        for (value, field) in [
            (release, "customization release"),
            (edition, "customization edition"),
            (language, "customization language"),
            (partitionLayout, "customization partition layout")
        ] {
            try CatalogMetadataValidation.optionalText(value, field: field, maximumBytes: 255)
        }
        guard Set(firmwareIntent).count == firmwareIntent.count,
              Set(firmwareBranches.map(\.firmware)).count == firmwareBranches.count,
              assets.count <= 256,
              firmwareBranches.count <= FirmwareMode.allCases.count,
              observedFacts.count <= 256,
              suggestions.count <= 256,
              overrides.count <= 256,
              blockedReasons.count <= 64,
              warnings.count <= 128 else {
            throw CatalogMetadataContractError.invalid("The customization draft contains duplicate or excessive metadata.")
        }
        try validateFacts(observedFacts, field: "observed customization fact")
        try validateFacts(suggestions, field: "suggested customization fact")
        try validateFacts(overrides, field: "customization override")
        for reason in blockedReasons {
            try CatalogMetadataValidation.text(reason, field: "customization blocked reason", maximumBytes: 1_024, multiline: true)
        }
        for warning in warnings {
            try CatalogMetadataValidation.text(warning, field: "customization warning", maximumBytes: 1_024, multiline: true)
        }
        for branch in firmwareBranches {
            guard branch.kernelArguments.count <= 64,
                  branch.assetPaths.count <= 256 else {
                throw CatalogMetadataContractError.invalid("A customization firmware branch exceeds its bounds.")
            }
            for argument in branch.kernelArguments {
                try CatalogMetadataValidation.text(argument, field: "customization firmware argument", maximumBytes: 1_024)
                guard IPXEScriptRenderer.isSafeKernelArgument(argument) else {
                    throw CatalogMetadataContractError.invalid("A customization firmware argument is not a safe iPXE token.")
                }
            }
        }
        if let recipeDraft {
            try CatalogMetadataValidation.optionalText(recipeDraft.identifier, field: "customization recipe draft identifier", maximumBytes: 255)
            try CatalogMetadataValidation.optionalText(recipeDraft.notes.isEmpty ? nil : recipeDraft.notes, field: "customization recipe draft notes", maximumBytes: 8_192, multiline: true)
        }
    }

    private func validateFacts(_ facts: [BootMetadataFact], field: String) throws {
        guard Set(facts.map(\.key)).count == facts.count else {
            throw CatalogMetadataContractError.invalid("The \(field) list contains duplicate keys.")
        }
        for fact in facts {
            try CatalogMetadataValidation.text(fact.key, field: "\(field) key", maximumBytes: 128)
            try CatalogMetadataValidation.text(fact.value, field: "\(field) value", maximumBytes: 4_096, multiline: true)
            try CatalogMetadataValidation.text(fact.source, field: "\(field) source", maximumBytes: 255)
            try CatalogMetadataValidation.text(fact.parserVersion, field: "\(field) parser version", maximumBytes: 128)
            try CatalogMetadataValidation.date(fact.observedAt, field: "\(field) time")
        }
    }
}

public extension AutomatedInstallConfigurationReference {
    func validateForPersistence() throws {
        try CatalogMetadataValidation.text(
            recipePack.packID,
            field: "automated-install recipe-pack identifier",
            maximumBytes: 255
        )
        guard recipePack.packID.utf8.allSatisfy({ byte in
            (48...57).contains(byte) ||
            (65...90).contains(byte) ||
            (97...122).contains(byte) ||
            byte == 45 || byte == 46 || byte == 95
        }) else {
            throw CatalogMetadataContractError.invalid(
                "The automated-install recipe-pack identifier is not a safe identifier."
            )
        }
        try CatalogMetadataValidation.digest(
            recipePackManifestSHA256,
            field: "automated-install recipe-pack manifest digest"
        )
        guard bundleAsset.byteCount > 0,
              bundleAsset.byteCount <= RecipePackVerifier.maximumAssetBytes else {
            throw CatalogMetadataContractError.invalid(
                "The automated-install configuration bundle has an invalid bounded size."
            )
        }
        try CatalogMetadataValidation.digest(
            bundleAsset.sha256,
            field: "automated-install configuration bundle digest"
        )
    }
}

public extension ClientSession {
    func validateForPersistence() throws {
        try CatalogMetadataValidation.date(startedAt, field: "client session start time")
        if let endedAt {
            try CatalogMetadataValidation.date(endedAt, field: "client session end time")
            guard endedAt >= startedAt else {
                throw CatalogMetadataContractError.invalid("A client session cannot end before it starts.")
            }
        }
        try CatalogMetadataValidation.optionalText(client.hostName, field: "client host name", maximumBytes: 255)
        try CatalogMetadataValidation.optionalText(client.vendor, field: "client vendor", maximumBytes: 255)
        try CatalogMetadataValidation.optionalText(errorDescription, field: "client session error", maximumBytes: 4_096, multiline: true)
        if let deploymentRun {
            guard deploymentRun.schemaVersion == DeploymentRunIdentity.currentSchemaVersion,
                  deploymentRun.serviceInstanceID != CatalogMetadataValidation.nilUUID,
                  deploymentRun.publicationGenerationID != CatalogMetadataValidation.nilUUID else {
                throw CatalogMetadataContractError.invalid(
                    "The client session deployment-run identity is invalid or unsupported."
                )
            }
        }
        guard bytesTransferred >= 0, events.count <= 4_096,
              Set(events.map(\.id)).count == events.count,
              Set(events.map(\.sequence)).count == events.count else {
            throw CatalogMetadataContractError.invalid("The client session has invalid transfer or event metadata.")
        }
        var previousSequence: UInt64?
        var previousTimestamp: Date?
        for event in events.sorted(by: { $0.sequence < $1.sequence }) {
            try CatalogMetadataValidation.date(event.timestamp, field: "client session event time")
            try CatalogMetadataValidation.text(event.message, field: "client session event message", maximumBytes: 4_096, multiline: true)
            guard event.timestamp >= startedAt,
                  endedAt.map({ event.timestamp <= $0 }) ?? true,
                  previousSequence.map({ event.sequence > $0 }) ?? true,
                  previousTimestamp.map({ event.timestamp >= $0 }) ?? true else {
                throw CatalogMetadataContractError.invalid("Client session events are not in valid sequence or time order.")
            }
            previousSequence = event.sequence
            previousTimestamp = event.timestamp
        }
    }
}

private enum CatalogMetadataValidation {
    static let maximumSQLiteRevision = UInt64(Int64.max)
    static let nilUUID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    static func text(
        _ value: String,
        field: String,
        maximumBytes: Int,
        multiline: Bool = false
    ) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasUnsafeControl = value.unicodeScalars.contains { scalar in
            guard CharacterSet.controlCharacters.contains(scalar) else { return false }
            return !multiline || (scalar.value != 9 && scalar.value != 10 && scalar.value != 13)
        }
        guard !trimmed.isEmpty, value.utf8.count <= maximumBytes, !hasUnsafeControl,
              multiline || (!value.contains("\r") && !value.contains("\n")) else {
            throw CatalogMetadataContractError.invalid("The \(field) is empty, unsafe, or too long.")
        }
    }

    static func optionalText(
        _ value: String?,
        field: String,
        maximumBytes: Int,
        multiline: Bool = false
    ) throws {
        guard let value else { return }
        try text(value, field: field, maximumBytes: maximumBytes, multiline: multiline)
    }

    static func digest(_ value: String, field: String) throws {
        guard value.count == 64, value.allSatisfy({ $0.isHexDigit }), value == value.lowercased() else {
            throw CatalogMetadataContractError.invalid("The \(field) is not a lowercase SHA-256 digest.")
        }
    }

    static func optionalDigest(_ value: String?, field: String) throws {
        guard let value else { return }
        try digest(value, field: field)
    }

    static func remoteURL(_ value: URL?, field: String) throws {
        guard let value else { return }
        guard value.absoluteString.utf8.count <= 2_048,
              value.scheme == "https", value.host != nil,
              value.user == nil, value.password == nil, value.fragment == nil else {
            throw CatalogMetadataContractError.invalid("The \(field) must be a bounded HTTPS URL without credentials or a fragment.")
        }
    }

    static func date(_ value: Date, field: String) throws {
        guard value.timeIntervalSince1970.isFinite else {
            throw CatalogMetadataContractError.invalid("The \(field) is not finite.")
        }
    }

    static func timestampPair(createdAt: Date, updatedAt: Date, field: String) throws {
        try date(createdAt, field: "\(field) creation time")
        try date(updatedAt, field: "\(field) update time")
        guard updatedAt >= createdAt else {
            throw CatalogMetadataContractError.invalid("The \(field) update time precedes its creation time.")
        }
    }
}
