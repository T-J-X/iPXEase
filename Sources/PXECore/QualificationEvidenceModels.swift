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
        value.count == 64 && value.allSatisfy { $0.isHexDigit && !$0.isUppercase }
    }
}

/// Exact data-plane dimensions shared by a qualification record and an
/// admission request. Equality is intentional: broader or changed paths do
/// not inherit a narrower accepted record.
public struct QualificationEvidenceDimensions: Codable, Hashable, Sendable {
    public var imageSHA256: String
    public var imageByteCount: Int64
    public var providerID: String?
    public var providerManifestSHA256: String?
    public var recipeID: String?
    public var recipeManifestSHA256: String?
    public var appBuild: String
    public var helperBuild: String
    public var toolchainSHA256: String
    public var generationID: UUID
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
        imageSHA256: String,
        imageByteCount: Int64,
        providerID: String? = nil,
        providerManifestSHA256: String? = nil,
        recipeID: String? = nil,
        recipeManifestSHA256: String? = nil,
        appBuild: String,
        helperBuild: String,
        toolchainSHA256: String,
        generationID: UUID,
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
        self.imageSHA256 = imageSHA256
        self.imageByteCount = imageByteCount
        self.providerID = providerID
        self.providerManifestSHA256 = providerManifestSHA256
        self.recipeID = recipeID
        self.recipeManifestSHA256 = recipeManifestSHA256
        self.appBuild = appBuild
        self.helperBuild = helperBuild
        self.toolchainSHA256 = toolchainSHA256
        self.generationID = generationID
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

    public func validate() throws {
        guard QualificationEvidenceArtifact.isSHA256(imageSHA256), imageByteCount > 0 else {
            throw QualificationEvidenceContractError.invalid(
                "Qualification media identity must contain a positive byte count and SHA-256."
            )
        }
        for (value, field) in [
            (providerManifestSHA256, "provider manifest"),
            (recipeManifestSHA256, "recipe manifest"),
            (toolchainSHA256, "toolchain"),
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
            guard clientMAC.count == 17,
                  clientMAC.enumerated().allSatisfy({ index, character in
                      (index + 1).isMultiple(of: 3) ? character == ":" : character.isHexDigit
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
    public static let currentSchema = 1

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
        guard schemaVersion == Self.currentSchema,
              !authorityID.isEmpty, authorityID.utf8.count <= 255,
              capturedAt.timeIntervalSinceReferenceDate.isFinite,
              now.timeIntervalSinceReferenceDate.isFinite else {
            throw QualificationEvidenceContractError.invalid(
                "The qualification evidence authority, schema, or capture time is invalid."
            )
        }
        try dimensions.validate()
        if let bootEvidence { try bootEvidence.validate() }
        guard retainedArtifacts.count <= 128 else {
            throw QualificationEvidenceContractError.invalid("The qualification artifact set is too large.")
        }
        var artifactDigests = Set<String>()
        for artifact in retainedArtifacts {
            try artifact.validate()
            guard artifactDigests.insert(artifact.sha256).inserted else {
                throw QualificationEvidenceContractError.invalid(
                    "The qualification evidence contains duplicate artifact digests."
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
            guard bootEvidence != nil, !retainedArtifacts.isEmpty else {
                throw QualificationEvidenceContractError.invalid(
                    "Passed qualification evidence requires a boot manifest and retained artifacts."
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
              revokedAt == nil,
              expiresAt.map({ $0 > now }) ?? true,
              (try? validate(now: now)) != nil,
              dimensions == requestedDimensions else {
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
