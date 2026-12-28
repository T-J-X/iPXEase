import CryptoKit
import Foundation

public enum QualificationEvidenceContractError: Error, LocalizedError, Equatable, Sendable {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): message
        }
    }
}

public enum QualificationEvidenceStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case notTested
    case inProgress
    case passed
    case failed
    case inconclusive
    case revoked
    case unsupported
}

public enum QualificationGate: String, Codable, CaseIterable, Hashable, Sendable {
    case q0
    case q1
    case q2
    case q2SecureBoot
    case physical
}

public enum EvidenceArtifactClassification: String, Codable, CaseIterable, Hashable, Sendable {
    case redactedDerivative
    case headerOnlyCapture
    case restrictedRawCapture
    case serialLog
    case screenshot
    case resultBundle
    case manifest
}

public struct QualificationEvidenceArtifact: Codable, Hashable, Sendable {
    public var relativePath: String
    public var sha256: String
    public var byteCount: Int64
    public var classification: EvidenceArtifactClassification

    public init(
        relativePath: String,
        sha256: String,
        byteCount: Int64,
        classification: EvidenceArtifactClassification
    ) {
        self.relativePath = relativePath
        self.sha256 = sha256
        self.byteCount = byteCount
        self.classification = classification
    }

    public func validate() throws {
        do {
            _ = try ManagedRelativePath(relativePath)
        } catch {
            throw QualificationEvidenceContractError.invalid(
                "A retained evidence artifact must use a safe relative path."
            )
        }
        guard Self.isSHA256(sha256), byteCount >= 0 else {
            throw QualificationEvidenceContractError.invalid(
                "A retained evidence artifact has an invalid digest or byte count."
            )
        }
    }

    fileprivate static func isSHA256(_ value: String) -> Bool {
        value.utf8.count == 64 && isLowercaseHex(value)
    }

    fileprivate static func isLowercaseHex(_ value: String) -> Bool {
        value.allSatisfy { $0.isASCII && $0.isHexDigit && !$0.isUppercase }
    }
}

/// Exact data-plane dimensions shared by a qualification record and an
/// admission request. Equality is intentional: broader or changed paths do
/// not inherit a narrower accepted record.
public struct QualificationEvidenceDimensions: Codable, Hashable, Sendable {
    /// Schema-2 route binding. Legacy schema-1 records decode these values as
    /// nil and remain exact-generation-only authority.
    public var campaignID: UUID?
    public var imageFamily: OperatingSystemFamily?
    public var imageSHA256: String
    public var imageByteCount: Int64
    public var providerID: String?
    public var providerManifestSHA256: String?
    public var recipeID: String?
    public var recipeManifestSHA256: String?
    public var appBuild: String
    public var helperBuild: String
    public var sourceCommit: String?
    public var packageSHA256: String?
    public var appSHA256: String?
    public var helperSHA256: String?
    public var toolchainSHA256: String
    public var profileID: UUID?
    public var profileRevision: UInt64?
    public var profileSHA256: String?
    public var generationID: UUID
    public var captureGenerationManifestSHA256: String?
    public var firmware: FirmwareMode
    public var secureBoot: Bool
    public var machineIdentifier: String
    public var topologySHA256: String
    public var clientArchitecture: MachineArchitecture
    public var installMode: BootInstallMode
    public var driverSetSHA256: String?
    public var unattendedBundleSHA256: String?
    public var customRecipeSHA256: String?

    public init(
        campaignID: UUID? = nil,
        imageFamily: OperatingSystemFamily? = nil,
        imageSHA256: String,
        imageByteCount: Int64,
        providerID: String? = nil,
        providerManifestSHA256: String? = nil,
        recipeID: String? = nil,
        recipeManifestSHA256: String? = nil,
        appBuild: String,
        helperBuild: String,
        sourceCommit: String? = nil,
        packageSHA256: String? = nil,
        appSHA256: String? = nil,
        helperSHA256: String? = nil,
        toolchainSHA256: String,
        profileID: UUID? = nil,
        profileRevision: UInt64? = nil,
        profileSHA256: String? = nil,
        generationID: UUID,
        captureGenerationManifestSHA256: String? = nil,
        firmware: FirmwareMode,
        secureBoot: Bool,
        machineIdentifier: String,
        topologySHA256: String,
        clientArchitecture: MachineArchitecture,
        installMode: BootInstallMode,
        driverSetSHA256: String? = nil,
        unattendedBundleSHA256: String? = nil,
        customRecipeSHA256: String? = nil
    ) {
        self.campaignID = campaignID
        self.imageFamily = imageFamily
        self.imageSHA256 = imageSHA256
        self.imageByteCount = imageByteCount
        self.providerID = providerID
        self.providerManifestSHA256 = providerManifestSHA256
        self.recipeID = recipeID
        self.recipeManifestSHA256 = recipeManifestSHA256
        self.appBuild = appBuild
        self.helperBuild = helperBuild
        self.sourceCommit = sourceCommit
        self.packageSHA256 = packageSHA256
        self.appSHA256 = appSHA256
        self.helperSHA256 = helperSHA256
        self.toolchainSHA256 = toolchainSHA256
        self.profileID = profileID
        self.profileRevision = profileRevision
        self.profileSHA256 = profileSHA256
        self.generationID = generationID
        self.captureGenerationManifestSHA256 = captureGenerationManifestSHA256
        self.firmware = firmware
        self.secureBoot = secureBoot
        self.machineIdentifier = machineIdentifier
        self.topologySHA256 = topologySHA256
        self.clientArchitecture = clientArchitecture
        self.installMode = installMode
        self.driverSetSHA256 = driverSetSHA256
        self.unattendedBundleSHA256 = unattendedBundleSHA256
        self.customRecipeSHA256 = customRecipeSHA256
    }

    public func validate(requireCampaignBinding: Bool = false) throws {
        guard QualificationEvidenceArtifact.isSHA256(imageSHA256), imageByteCount > 0 else {
            throw QualificationEvidenceContractError.invalid(
                "Qualification media identity must contain a positive byte count and SHA-256."
            )
        }
        for (value, field) in [
            (providerManifestSHA256, "provider manifest"),
            (recipeManifestSHA256, "recipe manifest"),
            (packageSHA256, "package"),
            (appSHA256, "application"),
            (helperSHA256, "helper"),
            (toolchainSHA256, "toolchain"),
            (profileSHA256, "profile"),
            (captureGenerationManifestSHA256, "capture generation manifest"),
            (topologySHA256, "topology"),
            (driverSetSHA256, "driver set"),
            (unattendedBundleSHA256, "unattended bundle"),
            (customRecipeSHA256, "custom recipe")
        ] {
            guard value.map(QualificationEvidenceArtifact.isSHA256) ?? true else {
                throw QualificationEvidenceContractError.invalid(
                    "The \(field) qualification digest is invalid."
                )
            }
        }
        guard imageByteCount > 0,
              !appBuild.isEmpty, appBuild.utf8.count <= 255,
              !helperBuild.isEmpty, helperBuild.utf8.count <= 255,
              !machineIdentifier.isEmpty, machineIdentifier.utf8.count <= 255 else {
            throw QualificationEvidenceContractError.invalid(
                "Qualification app, helper, or machine identity is missing or oversized."
            )
        }
        for (value, field) in [(providerID, "provider"), (recipeID, "recipe")] {
            guard value.map({ !$0.isEmpty && $0.utf8.count <= 255 }) ?? true else {
                throw QualificationEvidenceContractError.invalid(
                    "The \(field) qualification identity is invalid."
                )
            }
        }
        if let sourceCommit {
            guard (sourceCommit.utf8.count == 40 || sourceCommit.utf8.count == 64),
                  QualificationEvidenceArtifact.isLowercaseHex(sourceCommit) else {
                throw QualificationEvidenceContractError.invalid(
                    "The qualification source commit is invalid."
                )
            }
        }
        if requireCampaignBinding {
            guard campaignID != nil,
                  imageFamily != nil,
                  recipeID != nil,
                  recipeManifestSHA256 != nil,
                  sourceCommit != nil,
                  packageSHA256 != nil,
                  appSHA256 != nil,
                  helperSHA256 != nil,
                  profileID != nil,
                  profileRevision != nil,
                  profileSHA256 != nil,
                  captureGenerationManifestSHA256 != nil else {
                throw QualificationEvidenceContractError.invalid(
                    "Schema-2 qualification evidence requires exact campaign, family, candidate, profile, and capture-generation bindings."
                )
            }
            guard (providerID == nil) == (providerManifestSHA256 == nil),
                  (recipeID == nil) == (recipeManifestSHA256 == nil) else {
                throw QualificationEvidenceContractError.invalid(
                    "Schema-2 qualification provider and recipe identities require their exact manifest digests."
                )
            }
            guard !secureBoot || firmware == .uefiX64,
                  firmware != .uefiX64 || clientArchitecture == .x86_64 else {
                throw QualificationEvidenceContractError.invalid(
                    "The qualification firmware, Secure Boot, and client architecture dimensions are inconsistent."
                )
            }
            switch installMode {
            case .manual:
                guard unattendedBundleSHA256 == nil else {
                    throw QualificationEvidenceContractError.invalid(
                        "A Manual qualification route cannot carry an unattended bundle."
                    )
                }
            case .automated:
                guard unattendedBundleSHA256 != nil else {
                    throw QualificationEvidenceContractError.invalid(
                        "An Automated qualification route requires an exact unattended bundle."
                    )
                }
            }
        }
    }

    /// Keep historical evidence readable for audit. Admission requires a
    /// known client CPU that can actually use the recorded firmware path.
    public var hasCompatibleClientFirmware: Bool {
        switch firmware {
        case .legacyBIOS:
            !secureBoot && (clientArchitecture == .x86_64 || clientArchitecture == .i386)
        case .uefiX64:
            clientArchitecture == .x86_64
        }
    }

    /// All publication-affecting dimensions. Capture campaign/generation
    /// provenance is intentionally excluded and remains separately retained on
    /// each evidence record.
    public var routeIdentity: QualificationRouteIdentity {
        QualificationRouteIdentity(dimensions: self)
    }
}

public struct QualificationRouteIdentity: Codable, Hashable, Sendable {
    public var imageFamily: OperatingSystemFamily?
    public var imageSHA256: String
    public var imageByteCount: Int64
    public var providerID: String?
    public var providerManifestSHA256: String?
    public var recipeID: String?
    public var recipeManifestSHA256: String?
    public var appBuild: String
    public var helperBuild: String
    public var sourceCommit: String?
    public var packageSHA256: String?
    public var appSHA256: String?
    public var helperSHA256: String?
    public var toolchainSHA256: String
    public var profileID: UUID?
    public var profileRevision: UInt64?
    public var profileSHA256: String?
    public var firmware: FirmwareMode
    public var secureBoot: Bool
    public var machineIdentifier: String
    public var topologySHA256: String
    public var clientArchitecture: MachineArchitecture
    public var installMode: BootInstallMode
    public var driverSetSHA256: String?
    public var unattendedBundleSHA256: String?
    public var customRecipeSHA256: String?

    public init(dimensions: QualificationEvidenceDimensions) {
        imageFamily = dimensions.imageFamily
        imageSHA256 = dimensions.imageSHA256
        imageByteCount = dimensions.imageByteCount
        providerID = dimensions.providerID
        providerManifestSHA256 = dimensions.providerManifestSHA256
        recipeID = dimensions.recipeID
        recipeManifestSHA256 = dimensions.recipeManifestSHA256
        appBuild = dimensions.appBuild
        helperBuild = dimensions.helperBuild
        sourceCommit = dimensions.sourceCommit
        packageSHA256 = dimensions.packageSHA256
        appSHA256 = dimensions.appSHA256
        helperSHA256 = dimensions.helperSHA256
        toolchainSHA256 = dimensions.toolchainSHA256
        profileID = dimensions.profileID
        profileRevision = dimensions.profileRevision
        profileSHA256 = dimensions.profileSHA256
        firmware = dimensions.firmware
        secureBoot = dimensions.secureBoot
        machineIdentifier = dimensions.machineIdentifier
        topologySHA256 = dimensions.topologySHA256
        clientArchitecture = dimensions.clientArchitecture
        installMode = dimensions.installMode
        driverSetSHA256 = dimensions.driverSetSHA256
        unattendedBundleSHA256 = dimensions.unattendedBundleSHA256
        customRecipeSHA256 = dimensions.customRecipeSHA256
    }

    public var sha256: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = (try? encoder.encode(self)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

public struct BootEvidenceManifest: Codable, Hashable, Sendable {
    public static let currentSchema = 1

    public var schemaVersion: Int
    public var id: UUID
    public var captureFilter: String
    public var clientMAC: String?
    public var terminalOutcome: String
    public var artifacts: [QualificationEvidenceArtifact]
    public var capturedAt: Date

    public init(
        schemaVersion: Int = Self.currentSchema,
        id: UUID = UUID(),
        captureFilter: String,
        clientMAC: String? = nil,
        terminalOutcome: String,
        artifacts: [QualificationEvidenceArtifact],
        capturedAt: Date = Date()
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.captureFilter = captureFilter
        self.clientMAC = clientMAC
        self.terminalOutcome = terminalOutcome
        self.artifacts = artifacts
        self.capturedAt = capturedAt
    }

    public func validate() throws {
        guard schemaVersion == Self.currentSchema,
              !captureFilter.isEmpty, captureFilter.utf8.count <= 4_096,
              !terminalOutcome.isEmpty, terminalOutcome.utf8.count <= 4_096,
              artifacts.count <= 128,
              capturedAt.timeIntervalSinceReferenceDate.isFinite else {
            throw QualificationEvidenceContractError.invalid(
                "The boot evidence manifest has an invalid schema, text, time, or artifact bound."
            )
        }
        if let clientMAC {
            guard clientMAC.utf8.count == 17,
                  clientMAC.enumerated().allSatisfy({ index, character in
                      (index + 1).isMultiple(of: 3) ? character == ":" : character.isASCII && character.isHexDigit
                  }) else {
                throw QualificationEvidenceContractError.invalid("The boot evidence client MAC is invalid.")
            }
        }
        var paths = Set<String>()
        for artifact in artifacts {
            try artifact.validate()
            guard paths.insert(artifact.relativePath).inserted else {
                throw QualificationEvidenceContractError.invalid(
                    "The boot evidence manifest contains a duplicate artifact path."
                )
            }
        }
    }
}

public struct QualificationEvidenceRecord: Codable, Identifiable, Hashable, Sendable {
    public static let currentSchema = 2
    public static let supportedSchemas: Set<Int> = [1, 2]

    public var schemaVersion: Int
    public var id: UUID
    public var gate: QualificationGate
    public var status: QualificationEvidenceStatus
    public var dimensions: QualificationEvidenceDimensions
    public var bootEvidence: BootEvidenceManifest?
    public var retainedArtifacts: [QualificationEvidenceArtifact]
    public var authorityID: String
    public var capturedAt: Date
    public var expiresAt: Date?
    public var revokedAt: Date?
    public var revocationReason: String?

    public init(
        schemaVersion: Int = Self.currentSchema,
        id: UUID = UUID(),
        gate: QualificationGate,
        status: QualificationEvidenceStatus,
        dimensions: QualificationEvidenceDimensions,
        bootEvidence: BootEvidenceManifest? = nil,
        retainedArtifacts: [QualificationEvidenceArtifact] = [],
        authorityID: String,
        capturedAt: Date = Date(),
        expiresAt: Date? = nil,
        revokedAt: Date? = nil,
        revocationReason: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.gate = gate
        self.status = status
        self.dimensions = dimensions
        self.bootEvidence = bootEvidence
        self.retainedArtifacts = retainedArtifacts
        self.authorityID = authorityID
        self.capturedAt = capturedAt
        self.expiresAt = expiresAt
        self.revokedAt = revokedAt
        self.revocationReason = revocationReason
    }

    public func validate(now: Date = Date()) throws {
        guard Self.supportedSchemas.contains(schemaVersion),
              !authorityID.isEmpty, authorityID.utf8.count <= 255,
              capturedAt.timeIntervalSinceReferenceDate.isFinite,
              capturedAt <= now,
              now.timeIntervalSinceReferenceDate.isFinite else {
            throw QualificationEvidenceContractError.invalid(
                "The qualification evidence authority, schema, or capture time is invalid."
            )
        }
        try dimensions.validate(requireCampaignBinding: schemaVersion == Self.currentSchema)
        if let bootEvidence { try bootEvidence.validate() }
        guard retainedArtifacts.count <= 128 else {
            throw QualificationEvidenceContractError.invalid("The qualification artifact set is too large.")
        }
        var artifactDigests = Set<String>()
        var retainedByPath: [String: QualificationEvidenceArtifact] = [:]
        for artifact in retainedArtifacts {
            try artifact.validate()
            guard artifactDigests.insert(artifact.sha256).inserted,
                  retainedByPath.updateValue(artifact, forKey: artifact.relativePath) == nil else {
                throw QualificationEvidenceContractError.invalid(
                    "The qualification evidence contains duplicate artifact paths or digests."
                )
            }
        }
        if let bootEvidence {
            guard bootEvidence.artifacts.allSatisfy({ retainedByPath[$0.relativePath] == $0 }),
                  bootEvidence.capturedAt <= capturedAt else {
                throw QualificationEvidenceContractError.invalid(
                    "The boot manifest must be captured by the record and bind only retained artifacts."
                )
            }
        }
        if let expiresAt {
            guard expiresAt >= capturedAt,
                  expiresAt.timeIntervalSinceReferenceDate.isFinite else {
                throw QualificationEvidenceContractError.invalid(
                    "Qualification evidence cannot expire before capture."
                )
            }
        }
        switch status {
        case .passed:
            guard let bootEvidence, !bootEvidence.artifacts.isEmpty else {
                throw QualificationEvidenceContractError.invalid(
                    "Passed qualification evidence requires a boot manifest linked to a retained artifact."
                )
            }
            guard revokedAt == nil, revocationReason == nil,
                  expiresAt.map({ $0 > now }) ?? true else {
                throw QualificationEvidenceContractError.invalid(
                    "Passed qualification evidence is expired or already revoked."
                )
            }
        case .revoked:
            guard let revokedAt, revokedAt >= capturedAt,
                  let revocationReason,
                  !revocationReason.isEmpty, revocationReason.utf8.count <= 4_096 else {
                throw QualificationEvidenceContractError.invalid(
                    "Revoked qualification evidence requires a timestamped reason."
                )
            }
        default:
            guard revokedAt == nil, revocationReason == nil else {
                throw QualificationEvidenceContractError.invalid(
                    "Only revoked qualification evidence may carry revocation metadata."
                )
            }
        }
    }

    public func admits(
        _ requestedDimensions: QualificationEvidenceDimensions,
        now: Date = Date()
    ) -> Bool {
        guard status == .passed,
              dimensions.hasCompatibleClientFirmware,
              revokedAt == nil,
              expiresAt.map({ $0 > now }) ?? true,
              (try? validate(now: now)) != nil,
              dimensions == requestedDimensions else {
            return false
        }
        return true
    }

    /// Campaign publication compares the complete route identity while
    /// retaining (rather than rewriting) the capture campaign/generation on
    /// this record. Only schema-2 records can cross into a fresh publication
    /// generation, and only inside their exact accepted campaign.
    public func admitsRoute(
        _ requestedIdentity: QualificationRouteIdentity,
        campaignID: UUID,
        now: Date = Date()
    ) -> Bool {
        guard schemaVersion == Self.currentSchema,
              status == .passed,
              dimensions.campaignID == campaignID,
              dimensions.hasCompatibleClientFirmware,
              dimensions.routeIdentity == requestedIdentity,
              revokedAt == nil,
              expiresAt.map({ $0 > now }) ?? true,
              (try? validate(now: now)) != nil else {
            return false
        }
        return true
    }

    public func revoked(
        at date: Date = Date(),
        reason: String
    ) throws -> Self {
        var copy = self
        copy.status = .revoked
        copy.revokedAt = date
        copy.revocationReason = reason
        try copy.validate(now: date)
        return copy
    }
}

public enum QualificationCampaignStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case accepted
    case revoked
}

/// A helper-owned review decision over exact, already accepted schema-2
/// evidence records. Campaign acceptance is intentionally separate from
/// evidence capture and record acceptance.
public struct QualificationCampaignRecord: Codable, Identifiable, Hashable, Sendable {
    public static let currentSchema = 1

    public var schemaVersion: Int
    public var id: UUID
    public var status: QualificationCampaignStatus
    public var displayName: String
    public var evidenceRecordIDs: [UUID]
    public var authorityID: String
    public var acceptedAt: Date
    public var expiresAt: Date?
    public var revokedAt: Date?
    public var revocationReason: String?

    public init(
        schemaVersion: Int = Self.currentSchema,
        id: UUID = UUID(),
        status: QualificationCampaignStatus = .accepted,
        displayName: String,
        evidenceRecordIDs: [UUID],
        authorityID: String,
        acceptedAt: Date = Date(),
        expiresAt: Date? = nil,
        revokedAt: Date? = nil,
        revocationReason: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.status = status
        self.displayName = displayName
        self.evidenceRecordIDs = evidenceRecordIDs
        self.authorityID = authorityID
        self.acceptedAt = acceptedAt
        self.expiresAt = expiresAt
        self.revokedAt = revokedAt
        self.revocationReason = revocationReason
    }

    public func validate(now: Date = Date()) throws {
        guard schemaVersion == Self.currentSchema,
              !displayName.isEmpty, displayName.utf8.count <= 255,
              !authorityID.isEmpty, authorityID.utf8.count <= 255,
              !evidenceRecordIDs.isEmpty, evidenceRecordIDs.count <= 256,
              Set(evidenceRecordIDs).count == evidenceRecordIDs.count,
              acceptedAt.timeIntervalSinceReferenceDate.isFinite,
              acceptedAt <= now,
              now.timeIntervalSinceReferenceDate.isFinite else {
            throw QualificationEvidenceContractError.invalid(
                "The qualification campaign has an invalid schema, identity, authority, time, or evidence-record set."
            )
        }
        if let expiresAt {
            guard expiresAt >= acceptedAt,
                  expiresAt.timeIntervalSinceReferenceDate.isFinite else {
                throw QualificationEvidenceContractError.invalid(
                    "A qualification campaign cannot expire before acceptance."
                )
            }
        }
        switch status {
        case .accepted:
            guard revokedAt == nil, revocationReason == nil,
                  expiresAt.map({ $0 > now }) ?? true else {
                throw QualificationEvidenceContractError.invalid(
                    "An accepted qualification campaign is expired or already revoked."
                )
            }
        case .revoked:
            guard let revokedAt, revokedAt >= acceptedAt,
                  let revocationReason,
                  !revocationReason.isEmpty, revocationReason.utf8.count <= 4_096 else {
                throw QualificationEvidenceContractError.invalid(
                    "A revoked qualification campaign requires a timestamped reason."
                )
            }
        }
    }

    public func revoked(at date: Date = Date(), reason: String) throws -> Self {
        var copy = self
        copy.status = .revoked
        copy.revokedAt = date
        copy.revocationReason = reason
        try copy.validate(now: date)
        return copy
    }
}

/// Sealed proof that one normal route in a fresh publication generation was
/// admitted by one exact helper-owned campaign. Capture generations remain
/// visible and are never replaced by `publicationGenerationID`.
public struct QualificationPublicationAdmission: Codable, Hashable, Sendable {
    public static let currentSchema = 1

    public var schemaVersion: Int
    public var campaignID: UUID
    public var publicationGenerationID: UUID
    public var profileID: UUID
    public var routeIdentitySHA256: String
    public var evidenceRecordIDs: [UUID]
    public var captureGenerationIDs: [UUID]
    public var expiresAt: Date?

    public init(
        schemaVersion: Int = Self.currentSchema,
        campaignID: UUID,
        publicationGenerationID: UUID,
        profileID: UUID,
        routeIdentitySHA256: String,
        evidenceRecordIDs: [UUID],
        captureGenerationIDs: [UUID],
        expiresAt: Date? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.campaignID = campaignID
        self.publicationGenerationID = publicationGenerationID
        self.profileID = profileID
        self.routeIdentitySHA256 = routeIdentitySHA256
        self.evidenceRecordIDs = evidenceRecordIDs
        self.captureGenerationIDs = captureGenerationIDs
        self.expiresAt = expiresAt
    }

    public func validate(now: Date = Date()) throws {
        guard schemaVersion == Self.currentSchema,
              QualificationEvidenceArtifact.isSHA256(routeIdentitySHA256),
              !evidenceRecordIDs.isEmpty,
              evidenceRecordIDs.count <= QualificationGate.allCases.count,
              Set(evidenceRecordIDs).count == evidenceRecordIDs.count,
              !captureGenerationIDs.isEmpty,
              captureGenerationIDs.count <= QualificationGate.allCases.count,
              Set(captureGenerationIDs).count == captureGenerationIDs.count,
              expiresAt.map({ $0 > now && $0.timeIntervalSinceReferenceDate.isFinite }) ?? true else {
            throw QualificationEvidenceContractError.invalid(
                "The qualification publication admission is invalid, duplicated, oversized, or expired."
            )
        }
    }
}

public enum QualificationCampaignAdmissionPolicy {
    public static func requiredGates(
        for identity: QualificationRouteIdentity
    ) -> Set<QualificationGate>? {
        guard let family = identity.imageFamily else { return nil }
        switch (family, identity.secureBoot) {
        case (.ubuntu, false): return [.q0, .q1]
        case (.windows, false): return [.q0, .q2]
        case (.ubuntu, true), (.windows, true): return [.q0, .q2SecureBoot]
        case (.debian, _), (.fedora, _), (.archLinux, _), (.custom, _), (.unknown, _): return nil
        }
    }

    public static func admission(
        for identity: QualificationRouteIdentity,
        publicationGenerationID: UUID,
        records: [QualificationEvidenceRecord],
        campaigns: [QualificationCampaignRecord],
        now: Date = Date()
    ) -> QualificationPublicationAdmission? {
        guard let profileID = identity.profileID,
              let requiredGates = requiredGates(for: identity),
              !requiredGates.isEmpty else { return nil }
        var recordsByID: [UUID: QualificationEvidenceRecord] = [:]
        for record in records {
            guard recordsByID.updateValue(record, forKey: record.id) == nil else {
                return nil
            }
        }
        guard Set(campaigns.map(\.id)).count == campaigns.count else { return nil }
        var matches: [QualificationPublicationAdmission] = []
        for campaign in campaigns {
            guard campaign.status == .accepted,
                  campaign.expiresAt.map({ $0 > now }) ?? true,
                  (try? campaign.validate(now: now)) != nil else { continue }
            let campaignRecords = campaign.evidenceRecordIDs.compactMap { recordsByID[$0] }
            guard campaignRecords.count == campaign.evidenceRecordIDs.count,
                  campaignRecords.allSatisfy({
                      $0.schemaVersion == QualificationEvidenceRecord.currentSchema
                          && $0.dimensions.campaignID == campaign.id
                          && $0.authorityID == campaign.authorityID
                          && $0.capturedAt <= campaign.acceptedAt
                  }) else { continue }
            let routeRecords = campaignRecords.filter {
                $0.admitsRoute(identity, campaignID: campaign.id, now: now)
            }
            let byGate = Dictionary(grouping: routeRecords, by: \.gate)
            guard Set(byGate.keys) == requiredGates,
                  requiredGates.allSatisfy({ byGate[$0]?.count == 1 }) else { continue }
            let selected = requiredGates.sorted { $0.rawValue < $1.rawValue }.compactMap {
                byGate[$0]?.first
            }
            let expiries = [campaign.expiresAt] + selected.map(\.expiresAt)
            let admission = QualificationPublicationAdmission(
                campaignID: campaign.id,
                publicationGenerationID: publicationGenerationID,
                profileID: profileID,
                routeIdentitySHA256: identity.sha256,
                evidenceRecordIDs: selected.map(\.id),
                captureGenerationIDs: Array(Set(selected.map(\.dimensions.generationID)))
                    .sorted { $0.uuidString < $1.uuidString },
                expiresAt: expiries.compactMap { $0 }.min()
            )
            guard (try? admission.validate(now: now)) != nil else { continue }
            matches.append(admission)
        }
        return matches.count == 1 ? matches[0] : nil
    }
}

public struct QualificationAuthoritySnapshot: Codable, Hashable, Sendable {
    public var records: [QualificationEvidenceRecord]
    public var campaigns: [QualificationCampaignRecord]
    public var observedAt: Date

    public init(
        records: [QualificationEvidenceRecord],
        campaigns: [QualificationCampaignRecord],
        observedAt: Date = Date()
    ) {
        self.records = records
        self.campaigns = campaigns
        self.observedAt = observedAt
    }

    public func validate() throws {
        guard records.count <= 256,
              campaigns.count <= 64,
              Set(records.map(\.id)).count == records.count,
              Set(campaigns.map(\.id)).count == campaigns.count,
              observedAt.timeIntervalSinceReferenceDate.isFinite else {
            throw QualificationEvidenceContractError.invalid(
                "The qualification authority snapshot is duplicated, oversized, or has an invalid observation time."
            )
        }
        for record in records {
            try record.validate(now: record.capturedAt)
        }
        for campaign in campaigns {
            try campaign.validate(now: campaign.acceptedAt)
        }
    }
}
