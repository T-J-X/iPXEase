import Foundation
import PXECore

public enum OperatingSystemFamily: String, Codable, Sendable, CaseIterable {
    case ubuntu
    case debian
    case fedora
    case archLinux
    case custom
    case windows10
    case windows11
    case unknown
}

extension OperatingSystemFamily {
    var coreFamily: PXECore.OperatingSystemFamily {
        switch self {
        case .ubuntu: .ubuntu
        case .debian: .debian
        case .fedora: .fedora
        case .archLinux: .archLinux
        case .custom: .custom
        case .windows10, .windows11: .windows
        case .unknown: .unknown
        }
    }
}

public enum ImageArchitecture: String, Codable, Sendable, CaseIterable {
    case x86_64
    case arm64
    case unknown
}

public enum FirmwareKind: String, Codable, Sendable, CaseIterable {
    case bios
    case uefiX64
    case secureBootX64
}

public enum ManagedImageState: String, Codable, Sendable {
    case importing
    case ready
    case actionRequired
    case unsupported
    case failed
}

public enum IntegrityVerificationState: String, Codable, Sendable, Equatable {
    case unverified
    case verified
    case failed
}

public struct SourceIntegrityRecord: Codable, Sendable, Equatable {
    public var byteCount: Int64
    public var sha256: String
    public var verifiedAt: Date

    public init(byteCount: Int64, sha256: String, verifiedAt: Date = Date()) {
        self.byteCount = byteCount
        self.sha256 = sha256
        self.verifiedAt = verifiedAt
    }
}

public struct ExtractedAssetIntegrityRecord: Codable, Sendable, Equatable {
    public var relativePath: String
    public var byteCount: Int64
    public var sha256: String

    public init(relativePath: String, byteCount: Int64, sha256: String) {
        self.relativePath = relativePath
        self.byteCount = byteCount
        self.sha256 = sha256
    }
}

public struct WindowsMediaQualification: Sendable, Equatable {
    public struct RequiredFile: Codable, Sendable, Equatable {
        public var relativePath: String
        public var byteCount: Int64
        public var sha256: String?

        public init(relativePath: String, byteCount: Int64, sha256: String? = nil) {
            self.relativePath = relativePath
            self.byteCount = byteCount
            self.sha256 = sha256
        }
    }

    public var isoSHA256: String
    public var isoByteCount: Int64
    public var displayName: String
    public var metadata: WindowsMediaMetadata
    public var requiredFiles: [RequiredFile]

    public init(
        isoSHA256: String,
        isoByteCount: Int64,
        displayName: String,
        metadata: WindowsMediaMetadata,
        requiredFiles: [RequiredFile]
    ) {
        self.isoSHA256 = isoSHA256
        self.isoByteCount = isoByteCount
        self.displayName = displayName
        self.metadata = metadata
        self.requiredFiles = requiredFiles
    }

    public var bootAssetPaths: [String] {
        ["boot/bcd", "boot/boot.sdi", "sources/boot.wim"]
    }

    /// Presence distinguishes inspected-source records from historical records.
    /// Call the resolver before using a catalog record as preparation authority.
    public var isInspectedSource: Bool { metadata.inspectedSource != nil }

    public func classification(
        recipePackID: String? = nil,
        recipePackVersion: String? = nil,
        recipePackManifestSHA256: String? = nil,
        recipeID: String? = nil,
        family: OperatingSystemFamily? = nil,
        supportedFirmware: Set<FirmwareKind>? = nil
    ) -> ISOClassification {
        ISOClassification(
            family: family ?? .windows11,
            displayName: displayName,
            version: "\(metadata.build).\(metadata.servicingBuild)",
            architecture: .x86_64,
            supportedFirmware: supportedFirmware ?? [.bios, .uefiX64],
            requiredRelativePaths: bootAssetPaths,
            recommendation: nil,
            recipeID: recipeID ?? "org.pxestudio.windows11.ltsc2024",
            kernelArguments: [],
            recipePackID: recipePackID,
            recipePackVersion: recipePackVersion,
            recipePackManifestSHA256: recipePackManifestSHA256,
            windowsMedia: metadata
        )
    }
}

/// Source identities retained after deterministic Windows media inspection.
/// The fingerprint detects changes to the bound metadata and file records; it
/// is not a publisher signature or evidence of a physical boot or install.
public struct WindowsInspectedSourceEvidence: Codable, Sendable, Equatable {
    public var version: Int
    public var isoSHA256: String
    public var isoByteCount: Int64
    public var inspectionSHA256: String
    public var requiredFiles: [WindowsMediaQualification.RequiredFile]
    public var supportedFirmware: Set<FirmwareKind>

    public init(
        version: Int = 1,
        isoSHA256: String,
        isoByteCount: Int64,
        inspectionSHA256: String,
        requiredFiles: [WindowsMediaQualification.RequiredFile],
        supportedFirmware: Set<FirmwareKind>
    ) {
        self.version = version
        self.isoSHA256 = isoSHA256
        self.isoByteCount = isoByteCount
        self.inspectionSHA256 = inspectionSHA256
        self.requiredFiles = requiredFiles
        self.supportedFirmware = supportedFirmware
    }
}

/// Actual Windows edition, language and build records. Historical bundled
/// qualification records retain their original identity. New generic sources
/// additionally carry inspectedSource evidence and remain distinct from those
/// historical boot/install qualification results.
public struct WindowsMediaMetadata: Codable, Sendable, Equatable {
    public var qualificationID: String
    public var build: Int
    public var servicingBuild: Int
    public var language: String
    public var bootIndex: Int
    public var editions: [String]
    public var inspectedSource: WindowsInspectedSourceEvidence?
    /// Version facts from the selected WindowsPE image in boot.wim. These are
    /// independent of install.wim and absent in older saved metadata.
    public var bootBuild: Int?
    public var bootServicingBuild: Int?

    /// A capability fact, not source validation or boot qualification. The
    /// caller must still verify the bound source and selected profile.
    public var supportsSetupDriverDelivery: Bool {
        guard let bootBuild else { return false }
        return (26_100...Int(UInt32.max)).contains(bootBuild)
    }

    public init(
        qualificationID: String,
        build: Int,
        servicingBuild: Int,
        language: String,
        bootIndex: Int,
        editions: [String],
        inspectedSource: WindowsInspectedSourceEvidence? = nil,
        bootBuild: Int? = nil,
        bootServicingBuild: Int? = nil
    ) {
        self.qualificationID = qualificationID
        self.build = build
        self.servicingBuild = servicingBuild
        self.language = language
        self.bootIndex = bootIndex
        self.editions = editions
        self.inspectedSource = inspectedSource
        self.bootBuild = bootBuild
        self.bootServicingBuild = bootServicingBuild
    }
}

public enum ISOPartitionLayout: String, Codable, CaseIterable, Hashable, Sendable {
    case gpt
    case mbr
    case hybrid
    case unknown

    public var displayName: String {
        switch self {
        case .gpt: "GPT"
        case .mbr: "MBR"
        case .hybrid: "Hybrid GPT/MBR"
        case .unknown: "Not detected"
        }
    }
}

public struct ISOClassification: Codable, Sendable, Equatable {
    public var family: OperatingSystemFamily
    public var displayName: String
    public var version: String?
    public var architecture: ImageArchitecture
    public var supportedFirmware: Set<FirmwareKind>
    /// Firmware loaders observed in the mounted media layout. This is a
    /// bounded presentation fact only; it never grants validated firmware
    /// support or client-publication eligibility.
    public var observedFirmware: Set<FirmwareKind>?
    public var requiredRelativePaths: [String]
    public var recommendation: String?
    /// Present only after a bundled PXECore recipe, release range, and asset
    /// layout all match. Older catalog records decode this as nil.
    public var recipeID: String?
    public var kernelArguments: [String]?
    /// Exact verified recipe-pack identity used to classify this image. Optional
    /// fields preserve decoding of pre-pack catalog rows, which must be rebound
    /// by fresh validation before publication.
    public var recipePackID: String?
    public var recipePackVersion: String?
    public var recipePackManifestSHA256: String?
    /// Nil for Linux, unknown Windows media, and legacy catalog records.
    public var windowsMedia: WindowsMediaMetadata?
    /// A bounded fact read from the verified ISO header. This is presentation
    /// metadata only; it never asserts firmware support or publication
    /// readiness. Nil means the bytes were not inspected (legacy records or a
    /// referenced-only observation before preparation).
    public var partitionLayout: ISOPartitionLayout?
    /// A bounded derivative relationship detected from mounted layout or an
    /// explicit derivative filename hint. This is presentation metadata only;
    /// it never supplies a recipe, firmware evidence, or client qualification.
    public var detectedBaseFamily: OperatingSystemFamily?
    /// Present only when the on-device tier produced an applied verdict at or
    /// above the merge floor. Built by the host merge engine; presentation
    /// only, and never policy. Older catalog records decode this as nil.
    public var gemmaAssessment: GemmaAssessmentSummary?

    public init(
        family: OperatingSystemFamily,
        displayName: String,
        version: String? = nil,
        architecture: ImageArchitecture = .unknown,
        supportedFirmware: Set<FirmwareKind> = [],
        observedFirmware: Set<FirmwareKind>? = nil,
        requiredRelativePaths: [String] = [],
        recommendation: String? = nil,
        recipeID: String? = nil,
        kernelArguments: [String]? = nil,
        recipePackID: String? = nil,
        recipePackVersion: String? = nil,
        recipePackManifestSHA256: String? = nil,
        windowsMedia: WindowsMediaMetadata? = nil,
        partitionLayout: ISOPartitionLayout? = nil,
        detectedBaseFamily: OperatingSystemFamily? = nil,
        gemmaAssessment: GemmaAssessmentSummary? = nil
    ) {
        self.family = family
        self.displayName = displayName
        self.version = version
        self.architecture = architecture
        self.supportedFirmware = supportedFirmware
        self.observedFirmware = observedFirmware
        self.requiredRelativePaths = requiredRelativePaths
        self.recommendation = recommendation
        self.recipeID = recipeID
        self.kernelArguments = kernelArguments
        self.recipePackID = recipePackID
        self.recipePackVersion = recipePackVersion
        self.recipePackManifestSHA256 = recipePackManifestSHA256
        self.windowsMedia = windowsMedia
        self.partitionLayout = partitionLayout
        self.detectedBaseFamily = detectedBaseFamily
        self.gemmaAssessment = gemmaAssessment
    }

    public static let unknown = ISOClassification(
        family: .unknown,
        displayName: "Unrecognised ISO",
        recommendation: "No bundled boot recipe matched this image. Add an expert profile before advertising it."
    )
}

extension ISOClassification {
    /// Provider labels are presentation hints only. Once mounted inspection
    /// has established a Windows family, never let a stale artifact label
    /// change Windows 10 into Windows 11 (or the reverse). A consistent
    /// provider label may still add edition/channel detail to the title.
    mutating func applyImportDisplayName(_ preferredName: String?) {
        guard let preferredName = preferredName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !preferredName.isEmpty else { return }
        let boundedName = String(preferredName.prefix(120))
        switch family {
        case .windows10, .windows11:
            let normalized = boundedName.lowercased()
            let expectedToken = family == .windows11 ? "windows 11" : "windows 10"
            let oppositeToken = family == .windows11 ? "windows 10" : "windows 11"
            guard normalized.contains(expectedToken), !normalized.contains(oppositeToken) else {
                return
            }
            displayName = boundedName
        default:
            displayName = boundedName
        }
    }

    /// Repairs legacy Windows presentation metadata only when the catalog
    /// retains an explicit mounted-media build. A provider filename or a
    /// generic display hint is never sufficient evidence for this change.
    /// The readiness and client-publication gates remain independent.
    mutating func normalizeMountedWindowsIdentity() {
        guard family == .windows10 || family == .windows11,
              let build = windowsMedia?.build ?? Self.windowsBuildNumber(from: version),
              build > 0 else { return }

        let evidenceFamily: OperatingSystemFamily = build >= 22_000 ? .windows11 : .windows10
        let expectedToken = evidenceFamily == .windows11 ? "Windows 11" : "Windows 10"
        let oppositeToken = evidenceFamily == .windows11 ? "Windows 10" : "Windows 11"
        family = evidenceFamily

        let normalizedName = displayName.lowercased()
        guard normalizedName.contains("windows") else { return }
        if normalizedName.contains(oppositeToken.lowercased()) {
            displayName = displayName.replacingOccurrences(
                of: oppositeToken,
                with: expectedToken,
                options: [.caseInsensitive]
            )
        } else if normalizedName == "windows" {
            displayName = expectedToken
        }
    }

    private static func windowsBuildNumber(from version: String?) -> Int? {
        guard let version else { return nil }
        let candidates = version.split(whereSeparator: { !$0.isNumber })
        return candidates
            .compactMap { Int($0) }
            .first(where: { $0 >= 10_000 })
    }
}

public struct ManagedBootImage: Codable, Identifiable, Sendable, Equatable {
    public let id: UUID
    public var originalFilename: String
    /// The filename of PXEase's managed ISO copy. Referenced-only images
    /// deliberately leave this nil so no caller can mistake user-owned media
    /// for bytes beneath Library/Images.
    public var storedFilename: String?
    public var byteCount: Int64
    /// Nil only for the metadata-fast referenced admission (pendingVerification);
    /// the full content hash upgrades it later.
    public var sha256: String?
    public var importedAt: Date
    public var classification: ISOClassification
    public var state: ManagedImageState
    public var statusMessage: String?
    /// Missing on legacy records and therefore interpreted as unverified.
    public var sourceIntegrityState: IntegrityVerificationState?
    public var sourceIntegrity: SourceIntegrityRecord?
    /// Missing on legacy records and therefore interpreted as unverified.
    public var extractedAssetIntegrityState: IntegrityVerificationState?
    public var extractedAssetIntegrity: [ExtractedAssetIntegrityRecord]?

    public init(
        id: UUID,
        originalFilename: String,
        storedFilename: String?,
        byteCount: Int64,
        sha256: String?,
        importedAt: Date,
        classification: ISOClassification,
        state: ManagedImageState,
        statusMessage: String? = nil,
        sourceIntegrityState: IntegrityVerificationState? = nil,
        sourceIntegrity: SourceIntegrityRecord? = nil,
        extractedAssetIntegrityState: IntegrityVerificationState? = nil,
        extractedAssetIntegrity: [ExtractedAssetIntegrityRecord]? = nil
    ) {
        self.id = id
        self.originalFilename = originalFilename
        self.storedFilename = storedFilename
        self.byteCount = byteCount
        self.sha256 = sha256
        self.importedAt = importedAt
        self.classification = classification
        self.state = state
        self.statusMessage = statusMessage
        self.sourceIntegrityState = sourceIntegrityState
        self.sourceIntegrity = sourceIntegrity
        self.extractedAssetIntegrityState = extractedAssetIntegrityState
        self.extractedAssetIntegrity = extractedAssetIntegrity
    }
}

extension ManagedBootImage {
    var clientPublicationBlockReason: PXECore.BootClientPublicationBlockReason? {
        PXECore.BootClientPublicationPolicy.blockReason(for: classification.family.coreFamily)
    }
}

public struct ImageCatalog: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var revision: UInt64
    public var images: [ManagedBootImage]

    public init(schemaVersion: Int = Self.currentSchemaVersion, revision: UInt64 = 0, images: [ManagedBootImage] = []) {
        self.schemaVersion = schemaVersion
        self.revision = revision
        self.images = images
    }
}

public struct ImportProgress: Sendable, Equatable {
    public enum Phase: String, Sendable {
        case validating
        case copying
        case inspecting
        case cataloging
        case complete
    }

    public var phase: Phase
    public var bytesCopied: Int64
    public var totalBytes: Int64

    public init(phase: Phase, bytesCopied: Int64 = 0, totalBytes: Int64 = 0) {
        self.phase = phase
        self.bytesCopied = bytesCopied
        self.totalBytes = totalBytes
    }
}

public struct ImportOptions: Sendable, Equatable {
    public var preferredDisplayName: String?
    public var inspectMountedContents: Bool
    public var minimumFreeSpaceReserve: Int64

    public init(
        preferredDisplayName: String? = nil,
        inspectMountedContents: Bool = true,
        minimumFreeSpaceReserve: Int64 = 512 * 1_024 * 1_024
    ) {
        self.preferredDisplayName = preferredDisplayName
        self.inspectMountedContents = inspectMountedContents
        self.minimumFreeSpaceReserve = minimumFreeSpaceReserve
    }
}

public enum ServiceRunState: String, Codable, Sendable, Equatable {
    case idle
    case starting
    case running
    case stopping
    case failed
}

public struct ServiceLease: Codable, Sendable, Equatable {
    public let id: UUID
    public let ownerPID: Int32
    public var expiresAt: Date

    public init(id: UUID = UUID(), ownerPID: Int32, expiresAt: Date) {
        self.id = id
        self.ownerPID = ownerPID
        self.expiresAt = expiresAt
    }
}

public struct BackendServiceSnapshot: Codable, Sendable, Equatable {
    public var state: ServiceRunState
    public var lease: ServiceLease?
    public var startedAt: Date?
    public var lastError: String?
    public var activeSMBShares: [String]
    public var services: [PXECore.ServiceComponentSnapshot]
    public var activeGeneration: String?

    /// Preserve ownership of a running supervisor while reporting uncertain
    /// SMB health. Only an explicit cleanup failure warrants cleanup advice.
    var reportedState: PXECore.ServiceState {
        switch state {
        case .idle: .stopped
        case .starting: .starting
        case .running:
            services.contains {
                $0.kind == .smb && ($0.lifecycle == .failed || $0.lifecycle == .unavailable)
            } ? .degraded : .running
        case .stopping: .stopping
        case .failed: .failed
        }
    }

    public init(
        state: ServiceRunState = .idle,
        lease: ServiceLease? = nil,
        startedAt: Date? = nil,
        lastError: String? = nil,
        activeSMBShares: [String] = [],
        services: [PXECore.ServiceComponentSnapshot] = [],
        activeGeneration: String? = nil
    ) {
        self.state = state
        self.lease = lease
        self.startedAt = startedAt
        self.lastError = lastError
        self.activeSMBShares = activeSMBShares
        self.services = services
        self.activeGeneration = activeGeneration
    }
}

public struct SupervisedProcessObservation: Sendable, Equatable {
    public var processIdentifier: Int32?
    public var isRunning: Bool
    public var terminationStatus: Int32?
    public var capturedOutput: String
    public var observedAt: Date

    public init(
        processIdentifier: Int32?,
        isRunning: Bool,
        terminationStatus: Int32?,
        capturedOutput: String,
        observedAt: Date
    ) {
        self.processIdentifier = processIdentifier
        self.isRunning = isRunning
        self.terminationStatus = terminationStatus
        self.capturedOutput = capturedOutput
        self.observedAt = observedAt
    }
}
