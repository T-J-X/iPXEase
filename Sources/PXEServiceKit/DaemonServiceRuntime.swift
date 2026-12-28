import Darwin
import Foundation
import CommonCrypto
import os
import PXECore
import SQLite3

/// Runtime-created callback identity, not a decoded start/stop authority.
/// Rechecked after authorization so an old timer cannot stop a successor run.
struct DaemonQualificationCaptureExpiryScope: Sendable {
    let owner: DaemonXPCClientIdentity
    let leaseID: UUID
    let stopGeneration: UInt64

    func matches(owner: DaemonXPCClientIdentity?, captureOwner: DaemonXPCClientIdentity?,
                 leaseID: UUID?, stopGeneration: UInt64, isCancelled: Bool) -> Bool {
        !isCancelled && owner == self.owner && captureOwner == self.owner &&
            leaseID == self.leaseID && stopGeneration == self.stopGeneration
    }
}

public struct DaemonQualificationCapturePayload: Codable, Sendable, Equatable {
    public var imageID: UUID
    /// Optional exact profile binding for current-product Q0/Q1 capture.
    /// When supplied, the transient publication must contain only this
    /// enabled profile and must retain its UUID through the HTTP boundary.
    public var profileID: UUID?
    public var firmware: PXECore.FirmwareMode
    public var durationSeconds: Int
    /// Explicit source policy for a Windows capture. Local Rufus-style
    /// captures deliberately bypass SMB admission; authenticated captures
    /// retain the provider-managed SMB gate. Nil preserves the profile's
    /// stored policy for older callers.
    public var windowsSMBMode: PXECore.WindowsSMBProfileMode?
    /// Canonical lowercase client MAC (12 hexadecimal characters) for an
    /// already bound protected SMB handoff. An exact Windows profile with no
    /// binding discovers its client from the current PXE run when selected.
    public var clientBinding: String?
    /// An explicit private derivative selection; decoded facts confer no
    /// source access, normal readiness or publication authority.
    public var windowsServicingDerivative: WindowsServicingQualificationCandidateReference?

    public init(
        imageID: UUID,
        firmware: PXECore.FirmwareMode,
        durationSeconds: Int = 120,
        profileID: UUID? = nil,
        windowsSMBMode: PXECore.WindowsSMBProfileMode? = nil,
        clientBinding: String? = nil,
        windowsServicingDerivative: WindowsServicingQualificationCandidateReference? = nil
    ) {
        self.imageID = imageID
        self.profileID = profileID
        self.firmware = firmware
        self.durationSeconds = durationSeconds
        self.windowsSMBMode = windowsSMBMode
        self.clientBinding = clientBinding
        self.windowsServicingDerivative = windowsServicingDerivative
    }
}

/// Transient operator authority for one on-demand hardware test. It neither
/// grants normal publication admission nor survives a profile/media change.
struct DaemonAutomaticWindowsCaptureScope: Sendable, Equatable {
    let imageID: UUID
    let profileID: UUID
    let profileRevision: UInt64
    let contentSHA256: String
    let byteCount: Int64
    let firmware: PXECore.FirmwareMode

    init?(
        capture: DaemonQualificationCapturePayload?,
        sourceMode: PXECore.WindowsSMBProfileMode?,
        catalog: ImageCatalog,
        profiles: [PXECore.BootProfile]
    ) throws {
        guard let capture,
              capture.clientBinding == nil,
              sourceMode == .authenticatedSession,
              let image = catalog.images.first(where: { $0.id == capture.imageID }),
              image.classification.family == .windows10 || image.classification.family == .windows11 else {
            return nil
        }
        guard let profileID = capture.profileID,
              let profile = profiles.first(where: { $0.id == profileID }),
              profile.imageID == image.id,
              profile.isEnabled,
              profile.windowsSMBMode == .authenticatedSession,
              profile.allowedFirmware.contains(capture.firmware),
              image.state == .ready,
              let contentSHA256 = image.sha256,
              contentSHA256.count == 64,
              contentSHA256.allSatisfy({ $0.isHexDigit && !$0.isUppercase }),
              image.byteCount > 0 else {
            throw ServiceError.invalidConfiguration(
                "Automatic Windows testing requires one unchanged enabled profile and verified image."
            )
        }
        self.imageID = image.id
        self.profileID = profile.id
        self.profileRevision = profile.revision
        self.contentSHA256 = contentSHA256
        self.byteCount = image.byteCount
        self.firmware = capture.firmware
    }

    func matches(profile: PXECore.BootProfile, image: ManagedBootImage) -> Bool {
        profile.id == profileID
            && profile.revision == profileRevision
            && profile.imageID == imageID
            && profile.isEnabled
            && profile.windowsSMBMode == .authenticatedSession
            && profile.allowedFirmware.contains(firmware)
            && image.id == imageID
            && image.state == .ready
            && image.sha256 == contentSHA256
            && image.byteCount == byteCount
            && (image.classification.family == .windows10 || image.classification.family == .windows11)
    }

    func matches(reference: PXECore.BootCatalogueProfileReference) -> Bool {
        reference.profileID == profileID
            && reference.revision == profileRevision
            && reference.media.imageID == imageID
            && reference.media.contentSHA256 == contentSHA256
            && reference.media.byteCount == byteCount
            && reference.allowedFirmware.count == 1
            && reference.allowedFirmware.contains(firmware)
    }
}

/// Immutable authority checked around each observed-neighbor lookup. It is
/// limited to the explicit capture and never admits an ordinary catalogue.
private struct DaemonAutomaticWindowsNeighborScope: Sendable, Equatable {
    let capture: DaemonAutomaticWindowsCaptureScope
    let deploymentRun: PXECore.DeploymentRunIdentity
    let owner: DaemonXPCClientIdentity
    let interfaceBinding: IPv4InterfaceBinding
    let stopGeneration: UInt64
}

public struct DaemonStartPayload: Codable, Sendable, Equatable {
    public var interfaceName: String
    public var address: String
    public var httpPort: Int
    public var proxyModeOnly: Bool
    /// Temporary owner-authorized Q0/Q1 capture. This never accepts evidence
    /// or changes durable profiles; it permits one exact image and firmware
    /// for a bounded server lifetime.
    public var qualificationCapture: DaemonQualificationCapturePayload?
    /// The in-process lane hosts HTTP itself and delegates proxyDHCP to the
    /// privileged runner (dnsmasq needs a BPF socket the sandbox denies).
    /// When set, this start skips the dnsmasq supervisor entirely.
    public var proxyDHCPHostedByRunner: Bool
    /// The privileged-spawn user lane: dnsmasq runs on the runner as root and
    /// drops to the operator's account. When set, this start serves ONLY
    /// proxyDHCP (no HTTP, no TFTP) with the user-drop configuration.
    public var hostsProxyDHCPForUserAccount: DaemonUserAccount?

    public init(
        interfaceName: String,
        address: String,
        httpPort: Int = 8080,
        proxyModeOnly: Bool = true,
        qualificationCapture: DaemonQualificationCapturePayload? = nil,
        proxyDHCPHostedByRunner: Bool = false,
        hostsProxyDHCPForUserAccount: DaemonUserAccount? = nil
    ) {
        self.interfaceName = interfaceName
        self.address = address
        self.httpPort = httpPort
        self.proxyModeOnly = proxyModeOnly
        self.qualificationCapture = qualificationCapture
        self.proxyDHCPHostedByRunner = proxyDHCPHostedByRunner
        self.hostsProxyDHCPForUserAccount = hostsProxyDHCPForUserAccount
    }
}

/// A local account for the privileged-spawn user lane (design Phase B/C).
public struct DaemonUserAccount: Codable, Sendable, Equatable {
    public var userName: String
    public var groupName: String

    public init(userName: String, groupName: String) {
        self.userName = userName
        self.groupName = groupName
    }
}

public struct DaemonImportPayload: Codable, Sendable, Equatable {
    public var originalFilename: String
    public var preferredDisplayName: String?

    public init(originalFilename: String, preferredDisplayName: String? = nil) {
        self.originalFilename = originalFilename
        self.preferredDisplayName = preferredDisplayName
    }
}

public struct DaemonDiagnosticPayload: Codable, Sendable, Equatable {
    public var selectedInterface: String?
    public var address: String?
    public var httpPort: Int

    public init(selectedInterface: String?, address: String?, httpPort: Int = 8080) {
        self.selectedInterface = selectedInterface
        self.address = address
        self.httpPort = httpPort
    }
}

/// One-shot data-root migration request (Phase B): the runner copies the
/// legacy root-owned data root into the user-owned target and chowns the
/// copied files to the target user. The target user identifier is the
/// requesting app's UID.
public struct DaemonDataRootMigrationPayload: Codable, Sendable, Equatable {
    public var targetRoot: URL
    public var targetUserIdentifier: UInt32

    public init(targetRoot: URL, targetUserIdentifier: UInt32) {
        self.targetRoot = targetRoot.standardizedFileURL
        self.targetUserIdentifier = targetUserIdentifier
    }
}

/// Sealed mini-TFTP payload installation (design Phase C): the app stages the
/// hash-bound payload directory and the runner (privileged) verifies it and
/// serves it read-only on UDP 69. The manifest is the complete serve
/// boundary; the payload directory must already exist with the exact bytes.
public struct DaemonMiniTFTPPayloadInstall: Codable, Sendable, Equatable {
    public var manifest: MiniTFTPPayloadManifest
    public var payloadRoot: URL

    public init(manifest: MiniTFTPPayloadManifest, payloadRoot: URL) {
        self.manifest = manifest
        self.payloadRoot = payloadRoot.standardizedFileURL
    }

    public func validateForPersistence() throws {
        guard payloadRoot.isFileURL, payloadRoot.path.hasPrefix("/") else {
            throw ServiceError.invalidConfiguration(
                "The mini-TFTP payload root must be an absolute local path."
            )
        }
        guard manifest.schemaVersion == 1, manifest.totalPayloadBytes <= 64 * 1_048_576 else {
            throw ServiceError.invalidConfiguration(
                "The mini-TFTP payload manifest exceeds the sealed-payload safety limit."
            )
        }
        try manifest.validate()
        let paths = Set(manifest.entries.map { $0.relativePath.lowercased() })
        let allowedPaths = Set(
            BundledComponentLocator.stagedBootstrapNames.map { $0.lowercased() }
        )
        let requiredPaths: Set<String> = [
            "undionly.kpxe",
            "snponly-unsigned.efi",
        ]
        guard !paths.isEmpty,
              requiredPaths.isSubset(of: paths),
              paths.isSubset(of: allowedPaths),
              manifest.entries.allSatisfy({ $0.byteCount > 0 }) else {
            throw ServiceError.invalidConfiguration(
                "The mini-TFTP payload must contain only the non-empty bundled bootstrap set, including BIOS and unsigned UEFI entry points."
            )
        }
    }
}

private enum DaemonInterfaceConstraints {
    static let maximumDiagnosticInterfaceLength = 32

    private static func isInterfaceASCII(_ byte: UInt8) -> Bool {
        (byte >= 48 && byte <= 57) ||
            (byte >= 65 && byte <= 90) ||
            (byte >= 97 && byte <= 122) ||
            byte == 46 || byte == 95 || byte == 45
    }

    static func validate(_ value: String, maximumLength: Int, field: String) throws {
        let utf8 = Array(value.utf8)
        guard !utf8.isEmpty, utf8.count <= maximumLength else {
            throw ServiceError.invalidConfiguration("The proposed \(field) is invalid.")
        }
        guard (utf8[0] >= 48 && utf8[0] <= 57) ||
              (utf8[0] >= 65 && utf8[0] <= 90) ||
              (utf8[0] >= 97 && utf8[0] <= 122) else {
            throw ServiceError.invalidConfiguration("The proposed \(field) must begin with an alphanumeric character.")
        }
        guard utf8.allSatisfy(isInterfaceASCII(_:)) else {
            throw ServiceError.invalidConfiguration("The proposed \(field) contains invalid interface characters.")
        }
    }
}

extension DaemonDiagnosticPayload {
    fileprivate func validate() throws {
        if let interface = selectedInterface {
            try DaemonInterfaceConstraints.validate(interface, maximumLength: DaemonInterfaceConstraints.maximumDiagnosticInterfaceLength, field: "diagnostic interface")
        }
        if let address {
            _ = try PXECore.IPv4Address(address)
        }
        guard (1...65_535).contains(httpPort) else {
            throw ServiceError.invalidConfiguration("The proposed diagnostic HTTP port is invalid.")
        }
    }
}

private struct DataRootMigrationObjectIdentity: Codable, Equatable, Sendable {
    let device: Int64
    let inode: UInt64
    let fileType: UInt32
    let userIdentifier: UInt32
    let groupIdentifier: UInt32
    let permissions: UInt32
    let linkCount: UInt64
    let byteCount: Int64
    let modifiedSeconds: Int64
    let modifiedNanoseconds: Int64
    let changedSeconds: Int64
    let changedNanoseconds: Int64

    init(_ metadata: stat) {
        device = Int64(metadata.st_dev)
        inode = UInt64(metadata.st_ino)
        fileType = UInt32(metadata.st_mode & S_IFMT)
        userIdentifier = UInt32(metadata.st_uid)
        groupIdentifier = UInt32(metadata.st_gid)
        permissions = UInt32(metadata.st_mode & mode_t(0o7777))
        linkCount = UInt64(metadata.st_nlink)
        byteCount = Int64(metadata.st_size)
        modifiedSeconds = Int64(metadata.st_mtimespec.tv_sec)
        modifiedNanoseconds = Int64(metadata.st_mtimespec.tv_nsec)
        changedSeconds = Int64(metadata.st_ctimespec.tv_sec)
        changedNanoseconds = Int64(metadata.st_ctimespec.tv_nsec)
    }

    var binding: DataRootMigrationEntryBinding {
        .init(device: device, inode: inode)
    }
}

private struct DataRootMigrationEntryBinding: Codable, Equatable, Sendable {
    let device: Int64
    let inode: UInt64
}

private struct DataRootMigrationExtendedAttribute: Codable, Equatable, Sendable {
    let name: String
    let byteCount: Int
    let sha256: String
}

private struct DataRootMigrationSourceObject: Codable, Equatable, Sendable {
    let relativePath: String
    let identity: DataRootMigrationObjectIdentity
    let extendedACLSHA256: String?
    let extendedAttributes: [DataRootMigrationExtendedAttribute]
}

private struct DataRootMigrationSourceFileReceipt: Codable, Equatable, Sendable {
    let source: DataRootMigrationSourceObject
    let sha256: String
}

private struct DataRootMigrationDatabaseReceipt: Codable, Equatable, Sendable {
    let sourceDatabase: String
    let destinationDatabase: String
    let sourceFiles: [DataRootMigrationSourceFileReceipt]
    let logicalSHA256: String
    let sqliteUserVersion: Int32
}

private struct DataRootMigrationReceipt: Codable, Equatable, Sendable {
    let version: Int
    let migratedAt: Date
    let sourceRootPath: String
    let sourceRoot: DataRootMigrationSourceObject
    let sourceStateDirectory: DataRootMigrationSourceObject?
    let copiedFiles: [String]
    let sourceSHA256: String
    let databases: [DataRootMigrationDatabaseReceipt]
}

private struct DataRootMigrationSourceFile: Sendable {
    let descriptor: Int32
    let suffix: String
    let source: DataRootMigrationSourceObject
}

private struct DataRootMigrationDatabasePlan: Sendable {
    let sourceDatabase: String
    let destinationDatabase: String
    let files: [DataRootMigrationSourceFile]
}

private struct DataRootMigrationCreatedEntry: Sendable {
    let parentDescriptor: Int32
    var name: String
    let binding: DataRootMigrationEntryBinding
}

private struct DataRootMigrationDirectoryEntry: Sendable {
    let parentDescriptor: Int32
    let name: String
    let descriptor: Int32
    let binding: DataRootMigrationEntryBinding
}

private struct DataRootMigrationSQLiteResult: Sendable {
    let userVersion: Int32
}

private struct DataRootMigrationSimulatedPublishedCrash: Error {}

struct DataRootMigrationPreExposureAuthority: Sendable, Equatable {
    let helperUserIdentifier: UInt32
    let helperGroupIdentifier: UInt32
    let clientUserIdentifier: UInt32
    let clientGroupIdentifier: UInt32
    let permissions: UInt32
    let clientCanTraverse: Bool
    let clientCanMutate: Bool
}

/// Stateful production request dispatcher. Construction is read-only; managed directories and listeners
/// are created only by explicit start/import requests from an authenticated XPC client.
public actor DaemonServiceRuntime {
    public typealias LibrarySourceRefresh = @Sendable (
        PXECore.LibrarySource
    ) async throws -> PXECore.LibrarySourceScanResult

    private enum MutationPhase {
        case starting, stopping, importing, removing, configuringLibrary, launchingTestClient
    }
    struct ImageLocationPrimarySelectionState: Sendable {
        let backendState: ServiceRunState?
        let backendHasLease: Bool
        let backendShareCount: Int
        let runtimeHasLease: Bool
        let runtimeHasOwner: Bool
        let cleanupBlocked: Bool
        let activeWorkCount: Int

        var isAllowed: Bool {
            guard !cleanupBlocked,
                  !backendHasLease,
                  backendShareCount == 0,
                  !runtimeHasLease,
                  !runtimeHasOwner,
                  activeWorkCount == 0 else { return false }
            return backendState == nil || backendState == .idle
        }
    }
    private static let maximumPendingCommands = 24
    private static let maximumPendingCommandsWithControl = 32
    private static let maximumPendingPerClient = 8
    private static let maximumPendingGeneralPerClient = 6
    private static let maximumDuplicateWaiters = 4
    private static let maximumMutationWaiters = 8
    private static let maximumRecentSessions = 256
    private static let maximumSessionEvents = 128
    private static let sessionInactivityInterval: TimeInterval = 30 * 60
    private static let maximumPendingFailureInsightAudits = maximumRecentSessions

    private struct FailureInsightAuditToken: Sendable {
        let attemptID: UUID
        let sessionID: UUID
        let observedAt: Date
    }

    private struct PendingFailureInsightAudit: Sendable {
        let attemptID: UUID
        let sessionID: UUID
        let result: GemmaAdvisoryAuditTerminalResult
        let observedAt: Date
        /// Disabled-inference records coalesce by deterministic session until
        /// their one terminal audit attempt has completed.
        let coalescingSessionID: UUID?
    }
    private struct CommandKey: Hashable {
        let processIdentifier: Int32
        let effectiveUserIdentifier: UInt32
        let connectionGeneration: UUID
        let commandID: UUID
    }
    private struct CommandFingerprint: Equatable {
        let protocolVersion: Int
        let kind: String
        let payload: DaemonXPCRequestPayload
    }
    private struct CachedCommandResponse {
        let fingerprint: CommandFingerprint
        let response: DaemonXPCResponse
    }
    private struct PendingCommand {
        let fingerprint: CommandFingerprint
        var waiters: [(request: DaemonXPCRequest, continuation: CheckedContinuation<DaemonXPCResponse, Never>)]
    }
    private enum CommandAdmission {
        case execute(CommandKey, CommandFingerprint)
        case respond(DaemonXPCResponse)
    }
    private struct PublicationContext: Sendable {
        let publisher: BootScriptPublisher
        let serverAddress: String
        let httpPort: Int
    }
    private struct CataloguePublicationInput: Sendable {
        let sources: [PXECore.LibrarySource]
        let discoveries: [PXECore.DiscoveredLibraryImage]
    }
    private struct AuthoritativeLazyClient: Sendable {
        let sessionID: UUID
        let binding: String
    }
    private struct LazySelectionOverlayKey: Hashable, Sendable {
        let catalogueGenerationID: UUID
        let capabilityToken: String
        let clientBinding: String
    }

    private static let runtimeLog = Logger(
        subsystem: "dev.pxestudio.daemon",
        category: "runtime"
    )

    public let baseRoot: URL
    private let thirdPartyRoot: URL?
    private let httpExecutableOverride: URL?
    private let interfaceResolver: IPv4InterfaceResolver
    private let diagnosticEngine: DiagnosticEngine
    private let serviceIdentityResolver: any ServiceIdentityResolving
    private let downloadTransport: any DownloadTransport
    private let librarySourceRefresh: LibrarySourceRefresh
    private let qualificationPublicationContext: QualificationPublicationContext?
    private let initializedAt: Date

    private var managementPolicy: ManagementOwnerPolicy?
    private var enforceSensitiveReadAuthorization = true
    private var serviceEventJournal: ServiceEventJournal?
    /// Test seam for proving that an unavailable advisory-history sink cannot
    /// expose model output. Production always uses `serviceEventJournal`.
    private var gemmaAuditRecorderOverride: (any GemmaAdvisoryAuditRecording)?
    /// Qualification records are helper-owned state. Loading the authority on
    /// every authoritative snapshot makes a corrupt store fail closed before
    /// UI or publication code can project a qualification claim.
    private var qualificationEvidenceAuthority: QualificationEvidenceAuthority?
    private var eventPipelineFailure: String?
    private var deterministicEventHistoryFailure: String?
    private var advisoryAuditDiscontinuity:
        ServiceEventJournal.AdvisoryAuditDiscontinuity?
    private var advisoryAuditDiscontinuityAuthorityEpoch: UInt64 = 0
    private var advisoryAuditDiscontinuityHydrated = false
    private var advisoryAuditDiscontinuityHydrationInProgress = false
    private var advisoryAuditDiscontinuityHydrationWaiters: [
        CheckedContinuation<Void, Never>
    ] = []
#if DEBUG
    private var advisoryAuditDiscontinuityHydrationAttemptCount = 0
    private var advisoryAuditDiscontinuityHydrationReadOverride: (
        @Sendable () async throws -> ServiceEventJournal.AdvisoryAuditDiscontinuity?
    )?
#endif
    /// Runtime-sticky fallback used only when the durable marker itself could
    /// not be confirmed. It deliberately does not claim durable persistence.
    private var advisoryAuditDiscontinuityPersistenceFailure: String?
    private var lastPublishedServiceState: PXECore.ServiceState?
    private var lastPublishedServiceComponents: [PXECore.ServiceComponentKind: PXECore.ServiceComponentSnapshot] = [:]
    private var telemetryIngress: BoundedDataPlaneObservationIngress?
    private var telemetryDrainTask: Task<Void, Never>?
    private var telemetryMonitoringStartedAt: Date?
    private var telemetryLastObservedAt: Date?
    private var telemetryDiscontinuity: String?
    private var telemetrySessionsHydrated = false
    private var telemetrySessions: [UUID: PXECore.ClientSession] = [:]
    private var telemetrySessionOrder: [UUID] = []
    private var telemetrySessionByMAC: [PXECore.MACAddress: UUID] = [:]
    private var telemetrySessionByIP: [PXECore.IPv4Address: UUID] = [:]
    private var telemetrySessionLastActivity: [UUID: Date] = [:]
    /// Model-advice admission has its own authority lifetime. It deliberately
    /// does not derive from telemetry monitoring: Stop closes this epoch before
    /// the deterministic ingress is finished and drained.
    private var failureInsightAdmissionEpoch: UInt64 = 0
    private var openFailureInsightAdmissionEpoch: UInt64?
    /// Disabled session-inference and lifecycle terminal audits share one
    /// tracked bounded dispatcher. No observation creates an untracked task.
    private var pendingFailureInsightAudits: [PendingFailureInsightAudit] = []
    private var pendingFailureInsightAuditAttemptIDs: Set<UUID> = []
    private var pendingFailureInsightAuditSessionIDs: Set<UUID> = []
    private var failureInsightAuditDrainTask: Task<Void, Never>?
    private var maximumObservedPendingFailureInsightAuditCount = 0
#if DEBUG
    private var shouldFailNextDeterministicTelemetrySessionPersistenceForTesting = false
    private var shouldFailNextHTTPTransferEventPersistenceForTesting = false
#endif
    /// Runtime actor methods can re-enter while the library actor commits. A
    /// tiny FIFO gate keeps deterministic session upserts in admitted order.
    private var telemetrySessionPersistenceInFlight = false
    private var telemetrySessionPersistenceWaiters: [CheckedContinuation<Void, Never>] = []
    /// Complete helper-authoritative identity for sessions admitted by the
    /// currently active immutable publication. This changes only when the
    /// local service starts or the coordinator activates a new generation.
    private var activeDeploymentRunIdentity: PXECore.DeploymentRunIdentity?
    private var throughputSnapshotValue = PXECore.ThroughputSnapshot()
    private var throughputLastObservedAt: Date?
    private var throughputRateObservedAt: Date?
    private var activeHTTPTransferCount = 0
    private var telemetryTFTPRoot: URL?
    private var coordinator: PXEServiceCoordinator?
    private var library: ManagedLibrary?
    private var windowsServicingWorkflow: WindowsServicingWorkflow?
    // Servicing releases the shared mutation lane before its operation runs.
    // Keep maintenance fenced until every hosted call has actually returned.
    private var hostedMutationCount = 0
    /// Phase-C ownership: the start client's account owns the daemon-created
    /// data root. The daemon's library directories validate against this
    /// operator account instead of the daemon process's euid.
    private var dataRootOperatorUserID: uid_t?
    private var downloadManager: DownloadManager?
    private var publisher: BootScriptPublisher?
    private var qualificationCaptureTask: Task<Void, Never>?
    private var qualificationCaptureOwner: DaemonXPCClientIdentity?
    /// Lease IDs held by reference-in-place publication projections. These
    /// stay pinned only while the authenticated runtime owns the session.
    private var activePublicationLeaseIDs: Set<UUID> = []
    private var windowsInstallSessions: WindowsInstallSessionManager?
    private var pendingWindowsRecovery: WindowsAdmissionRecoveryEvidence?
    private var windowsRecoveryUnverifiable = false
    private var windowsRecoveryInFlight = false
    private var lazyPublicationControlServer: LazyPublicationControlServer?
    private var lazyPublicationSelectionCoordinator: LazyPublicationSelectionCoordinator?
    private var automaticWindowsCaptureScope: DaemonAutomaticWindowsCaptureScope?
    private var qualificationWindowsDerivative: VerifiedWindowsServicingCandidate?
    private var automaticWindowsCaptureInterfaceBinding: IPv4InterfaceBinding?
    private var windowsCaptureNeighborResolver = WindowsCaptureNeighborResolver()
    private var windowsCaptureNeighborAdmissions: [String: UUID] = [:]
    private var windowsCaptureNeighborAdmissionWaiters: [String: [CheckedContinuation<Void, Never>]] = [:]
    private var lazyCatalogueGenerationID: UUID?
    private var lazySelectionOverlay: [LazySelectionOverlayKey: PXECore.BootCatalogueCacheState] = [:]
    private var lazyPublicationStopping = true
    private var bootPayloadStorageBudget: BootPayloadStorageBudget?
    private var activePreparedGenerations = LazyPublicationPreparedGenerationOwnership()
    private var serviceConfiguration: PXECore.ServerConfiguration?
    private var lease: ServiceLease?
    private var owner: DaemonXPCClientIdentity?
    private var cleanupBlocked = false
    private var diagnosticReports: [PXECore.DiagnosticReport] = []
    private var importJobs: [UUID: PXECore.ImportJob] = [:]
    private var importJobOrder: [UUID] = []
    private let instanceID = UUID()
    private var revision: UInt64 = 0
    private var responseCache: [CommandKey: CachedCommandResponse] = [:]
    private var responseOrder: [CommandKey] = []
    private var pendingCommands: [CommandKey: PendingCommand] = [:]
    /// POSIX record locks are process-scoped. Keep migration admission actor-
    /// isolated so a reentrant call cannot open and close duplicate source
    /// descriptors while the first transaction relies on those locks.
    private var dataRootMigrationInFlight = false
    private var mutationPhase: MutationPhase?
    private var pendingDisconnectedOwnerIdentity: DaemonXPCClientIdentity?
    private var mutationWaiters: [CheckedContinuation<Void, Never>] = []
    /// A bounded daemon-side barrier used while the app unregisters or replaces
    /// the helper. It is established by the same authoritative Stop request
    /// that proves the data plane is idle, so no new mutation can enter in the
    /// gap before ServiceManagement removes the launch daemon.
    private var maintenanceBarrier = HelperMaintenanceBarrier()
    /// Invalidates an in-flight start without making stop wait behind the
    /// ordinary mutation queue.
    private var stopGeneration: UInt64 = 0
    /// Legacy composition signal for a typed model-not-invoked session audit.
    /// The classifier object is not retained or queried; model execution is
    /// reserved for separately scoped ISO evidence.
    private let recordsSessionFailureModelNotInvokedAudit: Bool
    /// Optional shared evidence classifier used only by ManagedLibrary ISO
    /// enrichment. Composition roots may pass the same controller through the
    /// legacy session parameter, but only this ISO-scoped reference is retained.
    private let gemmaClassifier: (any GemmaEvidenceClassifying)?
    private let windowsSMBAdmissionProviderOverride: (any WindowsSMBSessionAdmissionProviding)?
    private let localTestClientLauncher: (any LocalTestClientLaunching)?
    /// Only the app's in-process snapshot carries editor metadata. Preserve the XPC envelope budget.
    private let includesWindowsEditionBoundaries: Bool
    private var localTestClientScope: OwnedLocalTestClientScope?
    private var localTestTelemetryOwners: [UUID: UUID] = [:]
    private var localTestProcessIdentityResolver: @Sendable (Int32) throws -> LocalTestClientProcessIdentity = {
        try LocalTestProcessObservation.identity(pid: $0)
    }

    public init(
        baseRoot: URL = URL(fileURLWithPath: "/Library/Application Support/PXE Studio", isDirectory: true),
        thirdPartyRoot: URL? = nil,
        httpExecutableURL: URL? = nil,
        interfaceResolver: IPv4InterfaceResolver = IPv4InterfaceResolver(),
        diagnosticEngine: DiagnosticEngine = DiagnosticEngine(),
        serviceIdentityResolver: any ServiceIdentityResolving = SystemServiceIdentityResolver(),
        downloadTransport: any DownloadTransport = URLSessionDownloadTransport(),
        librarySourceRefresh: @escaping LibrarySourceRefresh = { source in
            try await LibrarySourceScanner().scan(source)
        },
        managementPolicy: ManagementOwnerPolicy? = nil,
        qualificationPublicationContext: QualificationPublicationContext? = nil,
        failureInsightSource: (any GemmaEvidenceClassifying)? = nil,
        gemmaClassifier: (any GemmaEvidenceClassifying)? = nil,
        windowsSMBAdmissionProvider: (any WindowsSMBSessionAdmissionProviding)? = nil,
        localTestClientLauncher: (any LocalTestClientLaunching)? = nil,
        includesWindowsEditionBoundaries: Bool = false
    ) {
        self.baseRoot = baseRoot.standardizedFileURL
        self.thirdPartyRoot = thirdPartyRoot
        self.httpExecutableOverride = httpExecutableURL
        self.interfaceResolver = interfaceResolver
        self.diagnosticEngine = diagnosticEngine
        self.serviceIdentityResolver = serviceIdentityResolver
        self.downloadTransport = downloadTransport
        self.librarySourceRefresh = librarySourceRefresh
        self.qualificationPublicationContext = qualificationPublicationContext
        self.managementPolicy = managementPolicy
        self.recordsSessionFailureModelNotInvokedAudit = failureInsightSource != nil
        self.gemmaClassifier = gemmaClassifier
        self.windowsSMBAdmissionProviderOverride = windowsSMBAdmissionProvider
        self.localTestClientLauncher = localTestClientLauncher
        self.includesWindowsEditionBoundaries = includesWindowsEditionBoundaries
        self.initializedAt = Date()
    }

    public func handle(_ request: DaemonXPCRequest, client: DaemonXPCClientIdentity) async -> DaemonXPCResponse {
        let requestStartedAt = Date()
        do {
            try request.validate()
        } catch {
            return .failure(for: request, error: Self.transportError(error))
        }
        let admission = await admit(request, client: client)
        let commandKey: CommandKey
        let fingerprint: CommandFingerprint
        switch admission {
        case .respond(let response): return response
        case .execute(let key, let admittedFingerprint):
            commandKey = key
            fingerprint = admittedFingerprint
        }
        // Stop owns a dedicated bounded lane. Do not put it behind a health
        // snapshot on the coordinator actor, which may itself be wedged.
        if request.kind != .stop && request.kind != .stopTestClient {
            await refreshExpiredSession()
        }
        let response: DaemonXPCResponse
        do {
            try Task.checkCancellation()
            try request.validate()
            switch request.payload {
            case .snapshot:
                try await authorizeSensitiveRead(client: client)
                let snapshotStartedAt = Date()
                do {
                    let snap = try await snapshot()
                    Self.runtimeLog.info(
                        "snapshot ok in \(Date().timeIntervalSince(snapshotStartedAt), privacy: .public)s"
                    )
                    response = .success(for: request, payload: .snapshot(snap))
                } catch {
                    Self.runtimeLog.error(
                        "snapshot failed in \(Date().timeIntervalSince(snapshotStartedAt), privacy: .public)s: \(String(describing: error), privacy: .public)"
                    )
                    throw error
                }
            case .listServiceEvents(let listingRequest):
                try await authorizeSensitiveRead(client: client)
                response = .success(
                    for: request,
                    payload: .serviceEventsListed(try await serviceEventPage(listingRequest))
                )
            case .listLibrarySources(let listingRequest):
                try await ensureManagementPolicy().authorize(
                    operationID: request.commandID,
                    operation: .changeLibraryConfiguration,
                    target: "library-source-listing",
                    client: client
                )
                response = .success(
                    for: request,
                    payload: .librarySourcesListed(try await librarySourceListing(listingRequest))
                )
            case .listRecipePacks:
                response = .success(
                    for: request,
                    payload: .recipePacksListed(try await recipePackListing(
                        operationID: request.commandID,
                        client: client
                    ))
                )
            case .listDownloads:
                try await authorizeSensitiveRead(client: client)
                response = .success(
                    for: request,
                    payload: .downloadsListed(try await ensureDownloadManager().listing())
                )
            case .listImageLocations(let listingRequest):
                response = .success(
                    for: request,
                    payload: .imageLocationsListed(try await imageLocationListing(
                        listingRequest,
                        client: client
                    ))
                )
            case .listCatalogMetadata(let listingRequest):
                if listingRequest.kind == .sessions || listingRequest.kind == .sessionEvents {
                    try await authorizeSensitiveRead(client: client)
                }
                response = .success(
                    for: request,
                    payload: .catalogMetadataListed(try await catalogMetadataListing(listingRequest))
                )
            case .mutateCatalogMetadata(let payload):
                let listing = try await mutateCatalogMetadata(
                    payload.mutation,
                    operationID: request.commandID,
                    client: client
                )
                response = .success(for: request, payload: .catalogMetadataMutated(listing))
            case .bulkMutateImageMetadata(let payload):
                let result = try await bulkMutateImageMetadata(
                    payload,
                    operationID: request.commandID,
                    client: client
                )
                response = .success(for: request, payload: .imageMetadataBulkMutated(result))
            case .claimManagementOwner(let claim):
                if claim.requestsInteractiveAuthorization {
                    let authorizationKind = try AuthorizationServicesManagementVerifier
                        .requestInteractiveAuthorizationKind()
                    _ = try await ensureManagementPolicy().claimInitialOwner(
                        operationID: request.commandID,
                        proof: Data(),
                        client: client,
                        interactiveAuthorizationKind: authorizationKind
                    )
                } else {
                    _ = try await ensureManagementPolicy().claimInitialOwner(
                        operationID: request.commandID,
                        proof: claim.authorizationExternalForm,
                        client: client
                    )
                }
                response = .success(for: request, payload: .managementOwnerClaimed(try await snapshot()))
            case .start(let payload):
                try await start(payload, operationID: request.commandID, client: client)
                response = .success(for: request, payload: .serverStarted(try await snapshot()))
            case .stop(let payload):
                let completion = try await stop(
                    operationID: request.commandID,
                    gracePeriod: payload.gracePeriod,
                    holdForMaintenance: payload.holdForMaintenance,
                    client: client
                )
                let stopped = try await stoppedSnapshot(for: completion)
                response = .success(for: request, payload: .serverStopped(stopped))
            case .heartbeat(let payload):
                try await heartbeat(claimedPID: payload.processIdentifier, client: client)
                response = .success(for: request, payload: .heartbeatAccepted(try await snapshot()))
            case .installMiniTFTPPayload, .clearMiniTFTPPayload:
                throw ServiceError.invalidConfiguration(
                    "Sealed mini-TFTP is available only through the authenticated privileged-runner lifecycle."
                )
            case .preflightImageRemoval(let payload):
                let result = try await preflightImageRemoval(
                    payload,
                    operationID: request.commandID,
                    client: client
                )
                response = .success(
                    for: request,
                    payload: .imageRemovalPrepared(PXECore.ImageRemovalPreflightResponse(
                        commandID: request.commandID,
                        preflight: result
                    ))
                )
            case .removeImage(let payload):
                let result = try await executeImageRemoval(
                    payload,
                    operationID: request.commandID,
                    client: client
                )
                response = .success(
                    for: request,
                    payload: .imageRemoved(PXECore.ImageRemovalResponse(
                        commandID: request.commandID,
                        auditResult: result,
                        snapshot: try? await snapshot()
                    ))
                )
            case .detachImageLocation(let payload):
                response = .success(
                    for: request,
                    payload: .imageLocationDetached(try await detachImageLocation(
                        payload,
                        operationID: request.commandID,
                        client: client
                    ))
                )
            case .setPrimaryImageLocation(let payload):
                response = .success(
                    for: request,
                    payload: .primaryImageLocationSet(try await setPrimaryImageLocation(
                        payload,
                        operationID: request.commandID,
                        client: client
                    ))
                )
            case .upsertLibrarySource(let payload):
                try await upsertLibrarySource(payload.source, operationID: request.commandID, client: client)
                response = .success(
                    for: request,
                    payload: .librarySourceUpserted(try await librarySourceListing(.init()))
                )
            case .removeLibrarySource(let payload):
                try await removeLibrarySource(
                    payload.sourceID,
                    expectedRevision: payload.expectedRevision,
                    operationID: request.commandID,
                    client: client
                )
                response = .success(
                    for: request,
                    payload: .librarySourceRemoved(try await librarySourceListing(.init()))
                )
            case .commitLibrarySourceScan(let payload):
                try await commitLibrarySourceScan(payload.result, operationID: request.commandID, client: client)
                response = .success(
                    for: request,
                    payload: .librarySourceScanCommitted(try await librarySourceListing(
                        .init(sourceID: payload.result.sourceID)
                    ))
                )
            case .pruneLibrarySourceDerivedCache(let payload):
                response = .success(
                    for: request,
                    payload: .librarySourceDerivedCachePruned(try await pruneLibrarySourceDerivedCache(
                        payload,
                        operationID: request.commandID,
                        client: client
                    ))
                )
            case .installRecipePack(let payload):
                response = .success(
                    for: request,
                    payload: .recipePackInstalled(try await installRecipePack(
                        payload,
                        operationID: request.commandID,
                        client: client
                    ))
                )
            case .activateRecipePack(let payload):
                response = .success(
                    for: request,
                    payload: .recipePackActivated(try await activateRecipePack(
                        payload,
                        operationID: request.commandID,
                        client: client
                    ))
                )
            case .rollbackRecipePack(let payload):
                response = .success(
                    for: request,
                    payload: .recipePackRolledBack(try await rollbackRecipePack(
                        payload,
                        operationID: request.commandID,
                        client: client
                    ))
                )
            case .removeRecipePack(let payload):
                response = .success(
                    for: request,
                    payload: .recipePackRemoved(try await removeRecipePack(
                        payload,
                        operationID: request.commandID,
                        client: client
                    ))
                )
            case .installUserTrustedDownloadSource(let payload):
                response = .success(
                    for: request,
                    payload: .userTrustedDownloadSourceInstalled(try await installUserTrustedDownloadSource(
                        payload,
                        operationID: request.commandID,
                        client: client
                    ))
                )
            case .removeUserTrustedDownloadSource(let payload):
                response = .success(
                    for: request,
                    payload: .userTrustedDownloadSourceRemoved(try await removeUserTrustedDownloadSource(
                        payload,
                        operationID: request.commandID,
                        client: client
                    ))
                )
            case .createDownloadJob(let payload):
                response = .success(
                    for: request,
                    payload: .downloadJobCreated(try await createDownloadJob(
                        payload,
                        operationID: request.commandID,
                        client: client
                    ))
                )
            case .controlDownloadJob(let payload):
                response = .success(
                    for: request,
                    payload: .downloadJobControlled(try await controlDownloadJob(
                        payload,
                        operationID: request.commandID,
                        client: client
                    ))
                )
            case .listQualificationAuthority:
                _ = try await ensureManagementPolicy().authorize(
                    operationID: request.commandID,
                    operation: .manageQualificationEvidence,
                    target: "qualification-authority-listing",
                    client: client
                )
                let authority = try ensureQualificationEvidenceAuthority()
                response = .success(
                    for: request,
                    payload: .qualificationAuthorityListed(.init(
                        records: await authority.list(),
                        campaigns: await authority.listCampaigns()
                    ))
                )
            case .acceptQualificationEvidence(let payload):
                let accepted = try await acceptQualificationEvidence(
                    payload.record,
                    operationID: request.commandID,
                    client: client
                )
                response = .success(
                    for: request,
                    payload: .qualificationEvidenceAccepted(accepted)
                )
            case .revokeQualificationEvidence(let payload):
                let revoked = try await revokeQualificationEvidence(
                    id: payload.id,
                    reason: payload.reason,
                    operationID: request.commandID,
                    client: client
                )
                response = .success(
                    for: request,
                    payload: .qualificationEvidenceRevoked(revoked)
                )
            case .acceptQualificationCampaign(let payload):
                let accepted = try await acceptQualificationCampaign(
                    payload.campaign,
                    operationID: request.commandID,
                    client: client
                )
                response = .success(
                    for: request,
                    payload: .qualificationCampaignAccepted(accepted)
                )
            case .revokeQualificationCampaign(let payload):
                let revoked = try await revokeQualificationCampaign(
                    id: payload.id,
                    reason: payload.reason,
                    operationID: request.commandID,
                    client: client
                )
                response = .success(
                    for: request,
                    payload: .qualificationCampaignRevoked(revoked)
                )
            case .localTestClientBridgeCapabilities, .prepareLocalTestClientBridge,
                 .registerLocalTestClientBridge, .revokeLocalTestClientBridge,
                 .localTestClientBridgeStatus:
                throw ServiceError.invalidConfiguration("Local Test Boot networking belongs to the authenticated privileged runner.")
            case .launchTestClient(let payload):
                let status = try await launchTestClient(
                    payload,
                    operationID: request.commandID,
                    client: client
                )
                response = .success(
                    for: request,
                    payload: .testClientLaunched(status)
                )
            case .stopTestClient(let payload):
                let status = try await stopTestClient(payload, client: client)
                response = .success(
                    for: request,
                    payload: .testClientStopped(status)
                )
            case .testClientStatus(let payload):
                response = .success(
                    for: request,
                    payload: .testClientStatus(try await testClientStatus(payload, client: client))
                )
            case .diagnostics(let payload):
                try await authorizeSensitiveRead(client: client)
                try await runDiagnostics(payload)
                response = .success(for: request, payload: .diagnosticsCompleted(try await snapshot()))
            case .migrateDataRoot(let payload):
                let result = try await migrateDataRoot(payload, client: client)
                response = .success(for: request, payload: .dataRootMigrated(result))
            case .importImage:
                throw ServiceError.invalidConfiguration("ISO import requires the dedicated read-only file-handle path in the in-process control plane.")
            case .prepareReferencedImage:
                throw ServiceError.invalidConfiguration(
                    "Referenced-image preparation requires the dedicated read-only file-handle path in the in-process control plane."
                )
            case .attachImageLocation:
                throw ServiceError.invalidConfiguration(
                    "Referenced image-location attachment requires the dedicated read-only file-handle path in the in-process control plane."
                )
            case .reconcileLibrarySourceObservation:
                throw ServiceError.invalidConfiguration(
                    "Source-observation reconciliation requires the dedicated read-only file-handle path in the in-process control plane."
                )
            case .prepareWindowsSMBSession, .completeWindowsSMBSession,
                 .revokeWindowsSMBSession:
                throw ServiceError.invalidConfiguration(
                    "Authenticated Windows SMB sessions must be prepared by the privileged helper."
                )
            }
        } catch {
            Self.runtimeLog.error(
                "request \(String(describing: request.kind), privacy: .public) failed in \(Date().timeIntervalSince(requestStartedAt), privacy: .public)s: \(String(describing: error), privacy: .public)"
            )
            var failure = Self.transportError(error)
            if request.kind == .start || request.kind == .stop,
               failure.code == "windowsSessionCleanupIncomplete", let guidance = unconfirmedWindowsCleanup {
                failure.message = guidance
            }
            response = .failure(for: request, error: failure)
        }
        finishCommand(response, key: commandKey, fingerprint: fingerprint)
        return response
    }

    /// Composition roots call this after dynamic Gemma policy/status mutation.
    /// Session-failure inference is disabled, so there is no model work or
    /// session token to invalidate here.
    public func notifyGemmaAssistanceAuthorityChanged() {
        // Intentionally empty. ISO evidence enrichment owns its separate gate.
    }

    /// Transport-agnostic entry point for the app-hosted control plane. Routes
    /// through the same request
    /// handling as the XPC listener, with a synthetic identity for the hosting
    /// app process; business failures are thrown as the decoded DTO instead of
    /// a transport error.
    public nonisolated var inProcessClientIdentity: DaemonXPCClientIdentity {
        DaemonXPCClientIdentity(
            processIdentifier: ProcessInfo.processInfo.processIdentifier,
            effectiveUserIdentifier: geteuid(),
            connectionGeneration: instanceID
        )
    }

    public func executeInProcess(
        _ request: DaemonXPCRequest
    ) async throws -> DaemonXPCResponse {
        // No pre-validation here: handle() validates and maps failures to the
        // transport DTO, so the caller observes a consistent error type.
        let response = await handle(
            request,
            client: inProcessClientIdentity
        )
        _ = try response.successPayload(for: request)
        return response
    }

    /// App-hosted read of the shared boot-payload storage ledger. It retains
    /// sensitive-read and live-lease authority without a privileged XPC route,
    /// a mutation lane, service startup or a catalog revision change.
    public func bootPayloadStorageStatus(
        client: DaemonXPCClientIdentity
    ) async throws -> BootPayloadStorageStatus {
        try await authorizeImageLocationRead(client)
        try Task.checkCancellation()
        guard let library = try existingManagedLibrary() else {
            throw BootPayloadStorageStatusError.libraryUnavailable
        }
        let status = try BootPayloadStorageStatus.read(from: library.bootPayloadStorageBudget)
        try await authorizeImageLocationRead(client)
        try Task.checkCancellation()
        return status
    }

    /// Rechecks an existing managed Windows ISO through the app-hosted control
    /// plane. The original media and image identity remain authoritative; a
    /// subsequent explicit Start publishes any newly prepared boot assets.
    public func reinspectManagedWindowsImage(
        imageID: UUID,
        expectedCatalogRevision: UInt64,
        client: DaemonXPCClientIdentity,
        progress: ManagedLibrary.ProgressHandler? = nil
    ) async throws -> ManagedBootImage {
        guard client == inProcessClientIdentity else { throw ServiceError.leaseRejected }
        let operationID = UUID()
        let deadline = Date().addingTimeInterval(10 * 60)
        let authorization = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .importImage,
            target: "reinspect-windows:\(imageID.uuidString)",
            client: client
        )
        try await acquireMutation(.importing, authorization: authorization, client: client)
        // Keep admission until hashing, inspection, extraction and their owned
        // cleanup have physically returned, including on cancellation.
        defer { releaseMutation() }
        try Task.checkCancellation()
        guard Date() < deadline else {
            throw ServiceError.invalidConfiguration("The Windows media recheck expired. Try again.")
        }
        try authorizeLibraryMutation(client)
        try requireMaintenanceAccess()
        let windowsContexts = await windowsInstallSessions?.activeContexts() ?? []
        let backend = await coordinator?.snapshot()
        let offlineState = ImageLocationPrimarySelectionState(
            backendState: backend?.state,
            backendHasLease: backend?.lease != nil,
            backendShareCount: backend?.activeSMBShares.count ?? 0,
            runtimeHasLease: lease != nil,
            runtimeHasOwner: owner != nil,
            cleanupBlocked: cleanupBlocked,
            activeWorkCount: await authoritativeActiveWorkCount()
        )
        guard offlineState.isAllowed,
              lazyPublicationSelectionCoordinator == nil,
              qualificationCaptureOwner == nil,
              activePublicationLeaseIDs.isEmpty,
              windowsContexts.isEmpty else {
            throw ServiceError.busy(retryAfterMilliseconds: 500)
        }
        guard let library = try existingManagedLibrary() else {
            throw ServiceError.invalidConfiguration("The managed library does not exist.")
        }
        do {
            try await ensureManagementPolicy().revalidate(authorization, client: client)
            try Task.checkCancellation()
            let image = try await library.reinspectManagedWindowsImage(
                imageID: imageID,
                expectedCatalogRevision: expectedCatalogRevision,
                operationID: operationID,
                publicationRequired: false,
                deadline: deadline,
                progress: progress
            )
            await recordCatalogOperation(library: library, id: operationID)
            revision &+= 1
            await recordRevisionChange()
            return image
        } catch {
            // A durable operation may have recorded a failed preparation or a
            // committed result with pending cleanup. Report its actual state.
            await recordCatalogOperation(library: library, id: operationID)
            revision &+= 1
            await recordRevisionChange()
            throw error
        }
    }

    /// App-hosted exact local archive trust. Signing is separate and grants
    /// no trust; these explicit actions do not publish a menu or start PXE.
    public func listLocalRecipeTrust(client: DaemonXPCClientIdentity) async throws -> PXECore.LocalRecipeTrustListing {
        try requireLocalRecipeHost(client)
        try await authorizeImageLocationRead(client)
        let result = try await ensureManagedLibrary().listLocalRecipeTrust()
        try await authorizeImageLocationRead(client)
        try Task.checkCancellation()
        return result
    }

    public func approveLocalRecipeTrust(_ request: PXECore.LocalRecipeTrustApprovalRequest,
                                       operationID: UUID = UUID(),
                                       client: DaemonXPCClientIdentity) async throws -> PXECore.LocalRecipeTrustMutationResult {
        try requireLocalRecipeHost(client)
        try request.validate()
        let authorization = try await ensureManagementPolicy().authorize(operationID: operationID,
            operation: .changeLibraryConfiguration, target: "local-recipe-trust-approve", client: client)
        try await acquireMutation(.configuringLibrary, authorization: authorization, client: client)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        try requireMaintenanceAccess()
        try await requireLocalRecipeOffline()
        let library = try ensureManagedLibrary()
        try await ensureManagementPolicy().revalidate(authorization, client: client)
        try await requireLocalRecipeOffline()
        try Task.checkCancellation()
        let result = try await library.approveLocalRecipeTrust(request, commandID: operationID)
        revision &+= 1
        await recordRevisionChange()
        return result
    }

    public func revokeLocalRecipeTrust(_ request: PXECore.LocalRecipeTrustRevocationRequest,
                                      operationID: UUID = UUID(),
                                      client: DaemonXPCClientIdentity) async throws -> PXECore.LocalRecipeTrustMutationResult {
        try requireLocalRecipeHost(client)
        try request.validate()
        let authorization = try await ensureManagementPolicy().authorize(operationID: operationID,
            operation: .changeLibraryConfiguration, target: "local-recipe-trust-revoke", client: client)
        try await acquireMutation(.configuringLibrary, authorization: authorization, client: client)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        try requireMaintenanceAccess()
        try await requireLocalRecipeOffline()
        let library = try ensureManagedLibrary()
        try await ensureManagementPolicy().revalidate(authorization, client: client)
        try await requireLocalRecipeOffline()
        try Task.checkCancellation()
        let result = try await library.revokeLocalRecipeTrust(request, commandID: operationID)
        revision &+= 1
        await recordRevisionChange()
        return result
    }

    public func reapproveLocalRecipeTrust(_ request: PXECore.LocalRecipeTrustReapprovalRequest,
                                        operationID: UUID = UUID(),
                                        client: DaemonXPCClientIdentity) async throws -> PXECore.LocalRecipeTrustMutationResult {
        try requireLocalRecipeHost(client)
        try request.validate()
        let authorization = try await ensureManagementPolicy().authorize(operationID: operationID,
            operation: .changeLibraryConfiguration, target: "local-recipe-trust-reapprove-stored", client: client)
        try await acquireMutation(.configuringLibrary, authorization: authorization, client: client)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        try requireMaintenanceAccess()
        try await requireLocalRecipeOffline()
        let library = try ensureManagedLibrary()
        try await ensureManagementPolicy().revalidate(authorization, client: client)
        try await requireLocalRecipeOffline()
        try Task.checkCancellation()
        let result = try await library.reapproveLocalRecipeTrust(request, commandID: operationID)
        revision &+= 1
        await recordRevisionChange()
        return result
    }

    private func requireLocalRecipeHost(_ client: DaemonXPCClientIdentity) throws {
        guard client == inProcessClientIdentity, client.effectiveUserIdentifier > 0 else {
            throw ServiceError.leaseRejected
        }
    }

    private func requireLocalRecipeOffline() async throws {
        let windowsContexts = await windowsInstallSessions?.activeContexts() ?? []
        let backend = await coordinator?.snapshot()
        let workCount = await authoritativeActiveWorkCount()
        let state = ImageLocationPrimarySelectionState(backendState: backend?.state,
            backendHasLease: backend?.lease != nil, backendShareCount: backend?.activeSMBShares.count ?? 0,
            runtimeHasLease: lease != nil, runtimeHasOwner: owner != nil,
            cleanupBlocked: cleanupBlocked, activeWorkCount: workCount)
        guard state.isAllowed, lazyPublicationSelectionCoordinator == nil,
              qualificationCaptureOwner == nil, activePublicationLeaseIDs.isEmpty,
              windowsContexts.isEmpty, !dataRootMigrationInFlight else { throw PXECore.LocalRecipeTrustError.stopRequired }
    }

    /// App-hosted advisory read. It does not add a privileged XPC route or
    /// acquire a catalog mutation/publication lane.
    public func identifyImageWithGemma(
        _ request: PXECore.GemmaImageIdentificationRequest,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.GemmaImageIdentificationResult {
        try request.validate()
        try await authorizeImageLocationRead(client)
        guard let library = try existingManagedLibrary() else {
            throw ServiceError.invalidConfiguration("The image library does not exist.")
        }
        let result = try await library.identifyImageWithGemma(request) { [weak self] in
            guard let self else { throw CancellationError() }
            try await self.authorizeImageLocationRead(client)
        }
        try await authorizeImageLocationRead(client)
        try Task.checkCancellation()
        if let owner, owner != client { throw ServiceError.leaseRejected }
        if let resultRevision = result.policyRevision,
           resultRevision != gemmaClassifier?.advisoryExecutionBinding.assistanceStatusRevision {
            throw ServiceError.invalidConfiguration("AI recognition permission changed. Try identification again.")
        }
        try result.validate()
        guard result.request == request else {
            throw ServiceError.invalidConfiguration("Image recognition returned a different selected image.")
        }
        return result
    }

    /// One-shot Phase B migration. Every present legacy SQLite base/WAL/SHM set
    /// is pinned by descriptor and a nonblocking whole-file write lock. A raw
    /// copy is made only while those locks are held, then normalized through
    /// SQLite's backup API into one independently readable base database. The
    /// complete user-owned root is published with an exclusive atomic rename;
    /// its durable receipt is written only after all database files and parent
    /// directories have been synchronized.
    public func migrateDataRoot(
        _ payload: DaemonDataRootMigrationPayload,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.DataRootMigrationResult {
        guard let context = RunnerSurface.resolveClientContext(
            userIdentifier: client.effectiveUserIdentifier
        ) else {
            throw ServiceError.invalidConfiguration(
                "The data-root migration client account could not be resolved canonically."
            )
        }
        return try await migrateDataRoot(
            payload,
            client: client,
            resolvedClientContext: context
        )
    }

    /// Internal deterministic seam: production always supplies the context
    /// resolved by the root helper from the authenticated XPC client's UID.
    /// Tests may bind an isolated synthetic home while exercising the same
    /// descriptor-safe transaction.
    func migrateDataRoot(
        _ payload: DaemonDataRootMigrationPayload,
        client: DaemonXPCClientIdentity,
        resolvedClientContext context: RunnerClientContext,
        privateMigrationRoot: URL? = nil,
        copyChunkHook: (@Sendable (Int64) async throws -> Void)? = nil,
        normalizedDatabaseHook: (@Sendable (URL, String) async throws -> Void)? = nil,
        afterSQLiteAuthorityHook: (@Sendable () async throws -> Void)? = nil,
        beforeMarkerHook: (@Sendable () async throws -> Void)? = nil,
        afterPublicationParentRebindHook: (@Sendable () async throws -> Void)? = nil,
        beforeFinalExposureHook: (@Sendable (
            URL,
            DataRootMigrationPreExposureAuthority
        ) async throws -> Void)? = nil,
        accessOracleClientIdentity: (userIdentifier: UInt32, groupIdentifier: UInt32)? = nil,
        simulatePublishedCrashBeforeExposure: Bool = false,
        recoverSameIdentityPublishedRoot: Bool = false
    ) async throws -> PXECore.DataRootMigrationResult {
        guard !dataRootMigrationInFlight else {
            throw ServiceError.busy(retryAfterMilliseconds: 500)
        }
        dataRootMigrationInFlight = true
        defer { dataRootMigrationInFlight = false }

        let targetRoot = context.dataRoot
        guard client.effectiveUserIdentifier > 0,
              context.userIdentifier == client.effectiveUserIdentifier,
              payload.targetUserIdentifier == client.effectiveUserIdentifier,
              payload.targetRoot.standardizedFileURL == targetRoot else {
            throw ServiceError.invalidConfiguration(
                "The data-root migration is not bound to the authenticated client's canonical root."
            )
        }
        let parentURL = targetRoot.deletingLastPathComponent()
        let targetName = targetRoot.lastPathComponent
        guard targetName == "PXEase" else {
            throw ServiceError.invalidConfiguration(
                "The canonical data-root migration target has an invalid leaf."
            )
        }
        let parentDescriptor = try RunnerSecureFilesystem.openTrustedDirectory(
            at: parentURL,
            userIdentifier: context.userIdentifier
        )
        defer { Darwin.close(parentDescriptor) }
        if let recovered = try Self.recoverHelperOwnedPublishedMigrationIfPresent(
            named: targetName,
            in: parentDescriptor,
            parentURL: parentURL,
            sourceRootPath: baseRoot.path,
            context: context,
            permitSameIdentity: recoverSameIdentityPublishedRoot
        ) {
            return recovered
        }
        try Self.requireMigrationDestinationAbsent(
            named: targetName,
            in: parentDescriptor
        )
        try Task.checkCancellation()

        guard let sourceRootDescriptor = try RunnerSecureFilesystem
            .openProcessOwnedDirectoryIfPresent(at: baseRoot) else {
            return .legacyRootAbsent()
        }
        defer { Darwin.close(sourceRootDescriptor) }
        let sourceOwnerIdentifier = UInt32(geteuid())
        let sourceStateDescriptor = try Self.openMigrationSourceDirectoryIfPresent(
            named: "State",
            in: sourceRootDescriptor,
            expectedOwnerIdentifier: sourceOwnerIdentifier
        )
        defer {
            if let sourceStateDescriptor { Darwin.close(sourceStateDescriptor) }
        }

        let fixedDatabases: [(source: String, destination: String)] = [
            ("catalog.sqlite3", "Library/catalog.sqlite3"),
            ("State/management.sqlite3", "State/management.sqlite3"),
            ("State/service-events.sqlite3", "State/service-events.sqlite3"),
        ]
        var openedSourceFiles: [(
            sourceDatabase: String,
            destinationDatabase: String,
            suffix: String,
            descriptor: Int32
        )] = []
        defer {
            for file in openedSourceFiles {
                Darwin.close(file.descriptor)
            }
        }

        for database in fixedDatabases {
            let parent = database.source.hasPrefix("State/")
                ? sourceStateDescriptor
                : sourceRootDescriptor
            let filename = database.source.split(separator: "/").last.map(String.init) ?? ""
            var openedForDatabase: [(suffix: String, descriptor: Int32)] = []
            do {
                if let parent {
                    for suffix in ["", "-wal", "-shm", "-journal"] {
                        if let descriptor = try Self.openMigrationSourceFileIfPresent(
                            named: filename + suffix,
                            in: parent,
                            expectedOwnerIdentifier: sourceOwnerIdentifier
                        ) {
                            openedForDatabase.append((suffix, descriptor))
                        }
                    }
                }
                guard openedForDatabase.contains(where: { $0.suffix.isEmpty }) else {
                    guard openedForDatabase.isEmpty else {
                        throw ServiceError.catalogCorrupt(
                            "A legacy SQLite transaction peer exists without its fixed base database."
                        )
                    }
                    continue
                }
                guard !openedForDatabase.contains(where: { $0.suffix == "-journal" }) else {
                    throw ServiceError.catalogCorrupt(
                        "A legacy SQLite rollback journal requires recovery before migration."
                    )
                }
                openedSourceFiles.append(contentsOf: openedForDatabase.map {
                    (
                        sourceDatabase: database.source,
                        destinationDatabase: database.destination,
                        suffix: $0.suffix,
                        descriptor: $0.descriptor
                    )
                })
                openedForDatabase.removeAll(keepingCapacity: false)
            } catch {
                for file in openedForDatabase { Darwin.close(file.descriptor) }
                throw error
            }
        }

        guard !openedSourceFiles.isEmpty else {
            try Self.requireTrustedEmptyMigrationSource(
                rootDescriptor: sourceRootDescriptor,
                stateDescriptor: sourceStateDescriptor
            )
            return .legacyRootAbsent()
        }
        for file in openedSourceFiles.sorted(by: {
            ($0.sourceDatabase + $0.suffix) < ($1.sourceDatabase + $1.suffix)
        }) {
            try Self.acquireMigrationSQLiteBarrier(
                file.descriptor,
                sourcePath: file.sourceDatabase + file.suffix
            )
        }
        try Task.checkCancellation()

        let privateMigrationRoot = try Self.openMigrationPrivateRoot(
            testOverride: privateMigrationRoot
        )
        defer { Darwin.close(privateMigrationRoot.descriptor) }
        try Self.removeStalePrivateMigrationWorkspaces(
            in: privateMigrationRoot.descriptor
        )

        let sourceRoot = try Self.migrationSourceObject(
            relativePath: ".",
            descriptor: sourceRootDescriptor
        )
        let sourceState = try sourceStateDescriptor.map {
            try Self.migrationSourceObject(
                relativePath: "State",
                descriptor: $0
            )
        }
        var databasePlans: [DataRootMigrationDatabasePlan] = []
        for database in fixedDatabases {
            let matching = openedSourceFiles.filter {
                $0.sourceDatabase == database.source
            }
            guard !matching.isEmpty else { continue }
            databasePlans.append(.init(
                sourceDatabase: database.source,
                destinationDatabase: database.destination,
                files: try matching.sorted(by: { $0.suffix < $1.suffix }).map {
                    .init(
                        descriptor: $0.descriptor,
                        suffix: $0.suffix,
                        source: try Self.migrationSourceObject(
                            relativePath: database.source + $0.suffix,
                            descriptor: $0.descriptor
                        )
                    )
                }
            ))
        }
        try Self.validateMigrationSourceSnapshot(
            rootDescriptor: sourceRootDescriptor,
            stateDescriptor: sourceStateDescriptor,
            root: sourceRoot,
            state: sourceState,
            plans: databasePlans,
            fixedDatabases: fixedDatabases,
            expectedOwnerIdentifier: sourceOwnerIdentifier
        )

        let stagingName = ".PXEase.migration-\(UUID().uuidString.lowercased())"
        let privateWorkspaceName = ".migration-\(UUID().uuidString.lowercased())"
        var rootDirectory: DataRootMigrationDirectoryEntry?
        var stateDirectory: DataRootMigrationDirectoryEntry?
        var libraryDirectory: DataRootMigrationDirectoryEntry?
        var privateWorkspace: DataRootMigrationDirectoryEntry?
        var privateWorkspaceExists = false
        var createdFiles: [DataRootMigrationCreatedEntry] = []
        var privateCreatedFiles: [DataRootMigrationCreatedEntry] = []
        var knownPrivateNames: Set<String> = []
        var publishedName = stagingName
        defer {
            if let privateWorkspace { Darwin.close(privateWorkspace.descriptor) }
            if let libraryDirectory { Darwin.close(libraryDirectory.descriptor) }
            if let stateDirectory { Darwin.close(stateDirectory.descriptor) }
            if let rootDirectory { Darwin.close(rootDirectory.descriptor) }
        }

        do {
            rootDirectory = try Self.createMigrationOwnedDirectory(
                named: stagingName,
                in: parentDescriptor,
                userIdentifier: UInt32(geteuid()),
                groupIdentifier: UInt32(getegid())
            )
            guard let rootDirectory else {
                throw ServiceError.invalidConfiguration(
                    "The data-root migration staging root could not be established."
                )
            }
            stateDirectory = try Self.createMigrationOwnedDirectory(
                named: "State",
                in: rootDirectory.descriptor,
                userIdentifier: UInt32(geteuid()),
                groupIdentifier: UInt32(getegid())
            )
            libraryDirectory = try Self.createMigrationOwnedDirectory(
                named: "Library",
                in: rootDirectory.descriptor,
                userIdentifier: UInt32(geteuid()),
                groupIdentifier: UInt32(getegid())
            )
            privateWorkspace = try Self.createMigrationOwnedDirectory(
                named: privateWorkspaceName,
                in: privateMigrationRoot.descriptor,
                userIdentifier: UInt32(geteuid()),
                groupIdentifier: UInt32(getegid())
            )
            privateWorkspaceExists = true
            guard let stateDirectory, let libraryDirectory, let privateWorkspace else {
                throw ServiceError.invalidConfiguration(
                    "The data-root migration staging layout could not be established."
                )
            }
            let privateWorkspaceURL = privateMigrationRoot.url
                .appendingPathComponent(privateWorkspaceName, isDirectory: true)
            try Self.validateMigrationPrivateWorkspacePath(
                privateWorkspaceURL,
                descriptor: privateWorkspace.descriptor
            )

            var databaseReceipts: [DataRootMigrationDatabaseReceipt] = []
            var copiedFiles: [String] = []
            for (index, plan) in databasePlans.enumerated() {
                try Task.checkCancellation()
                let rawBaseName = "database-\(index).sqlite3"
                let normalizedName = "database-\(index).normalized.sqlite3"
                for name in [
                    rawBaseName,
                    rawBaseName + "-wal",
                    rawBaseName + "-shm",
                    rawBaseName + "-journal",
                    normalizedName,
                    normalizedName + "-wal",
                    normalizedName + "-shm",
                    normalizedName + "-journal",
                ] {
                    knownPrivateNames.insert(name)
                }

                var sourceFileReceipts: [DataRootMigrationSourceFileReceipt] = []
                for sourceFile in plan.files {
                    let rawName = rawBaseName + sourceFile.suffix
                    let created = try Self.createMigrationFile(
                        named: rawName,
                        in: privateWorkspace.descriptor,
                        userIdentifier: UInt32(geteuid()),
                        groupIdentifier: UInt32(getegid())
                    )
                    privateCreatedFiles.append(created.entry)
                    defer { Darwin.close(created.descriptor) }
                    let digest = try await Self.copyMigrationSourceFile(
                        sourceFile,
                        toDescriptor: created.descriptor,
                        copyChunkHook: copyChunkHook
                    )
                    sourceFileReceipts.append(.init(
                        source: sourceFile.source,
                        sha256: digest
                    ))
                }

                let normalized = try Self.createMigrationFile(
                    named: normalizedName,
                    in: privateWorkspace.descriptor,
                    userIdentifier: UInt32(geteuid()),
                    groupIdentifier: UInt32(getegid())
                )
                privateCreatedFiles.append(normalized.entry)
                guard Darwin.close(normalized.descriptor) == 0 else {
                    throw ServiceError.invalidConfiguration(
                        "The normalized migration database could not be closed before SQLite opened it."
                    )
                }

                try Self.validateMigrationPrivateWorkspacePath(
                    privateWorkspaceURL,
                    descriptor: privateWorkspace.descriptor
                )
                let normalizedURL = privateWorkspaceURL.appendingPathComponent(normalizedName)
                let sqliteResult = try Self.normalizeMigrationSQLiteDatabase(
                    sourcePath: privateWorkspaceURL.appendingPathComponent(rawBaseName).path,
                    destinationPath: normalizedURL.path
                )
                try Self.validateMigrationPrivateWorkspacePath(
                    privateWorkspaceURL,
                    descriptor: privateWorkspace.descriptor
                )
                try Self.refreshTrackedMigrationFiles(
                    names: knownPrivateNames,
                    in: privateWorkspace.descriptor,
                    entries: &privateCreatedFiles
                )
                if let normalizedDatabaseHook {
                    try await normalizedDatabaseHook(
                        normalizedURL,
                        plan.sourceDatabase
                    )
                }
                try Task.checkCancellation()
                try Self.validateMigrationPrivateWorkspacePath(
                    privateWorkspaceURL,
                    descriptor: privateWorkspace.descriptor
                )
                try Self.refreshTrackedMigrationFiles(
                    names: [normalizedName],
                    in: privateWorkspace.descriptor,
                    entries: &privateCreatedFiles
                )

                let authorityName = "database-\(index).authority.sqlite3"
                for name in [
                    authorityName,
                    authorityName + "-wal",
                    authorityName + "-shm",
                    authorityName + "-journal",
                ] {
                    knownPrivateNames.insert(name)
                }
                let normalizedBinding = try Self.requireTrackedMigrationFile(
                    named: normalizedName,
                    in: privateWorkspace.descriptor,
                    entries: privateCreatedFiles
                )
                let normalizedDescriptor = try Self.openTrackedMigrationFile(
                    named: normalizedName,
                    in: privateWorkspace.descriptor,
                    binding: normalizedBinding
                )
                defer { Darwin.close(normalizedDescriptor) }
                let normalizedAuthoritySHA256 = try Self.sha256Digest(
                    ofDescriptor: normalizedDescriptor
                )
                let authority = try Self.createMigrationFile(
                    named: authorityName,
                    in: privateWorkspace.descriptor,
                    userIdentifier: UInt32(geteuid()),
                    groupIdentifier: UInt32(getegid())
                )
                privateCreatedFiles.append(authority.entry)
                var authorityDescriptorIsOpen = true
                defer {
                    if authorityDescriptorIsOpen { Darwin.close(authority.descriptor) }
                }
                try Self.copyPrivateMigrationFile(
                    from: normalizedDescriptor,
                    to: authority.descriptor
                )
                guard try Self.sha256Digest(ofDescriptor: authority.descriptor)
                        == normalizedAuthoritySHA256 else {
                    throw ServiceError.catalogCorrupt(
                        "The normalized migration schema-authority copy changed bytes."
                    )
                }
                guard Darwin.close(authority.descriptor) == 0 else {
                    throw ServiceError.invalidConfiguration(
                        "The private migration schema-authority copy could not be closed."
                    )
                }
                authorityDescriptorIsOpen = false
                knownPrivateNames.formUnion(
                    Self.migrationSQLiteAuthorityAuxiliaryNames(
                        sourceDatabase: plan.sourceDatabase,
                        authorityBaseName: authorityName,
                        userVersion: sqliteResult.userVersion
                    )
                )
                try Self.validateMigrationPrivateWorkspacePath(
                    privateWorkspaceURL,
                    descriptor: privateWorkspace.descriptor
                )
                try await Self.validateMigrationSQLiteAuthority(
                    sourceDatabase: plan.sourceDatabase,
                    databaseURL: privateWorkspaceURL.appendingPathComponent(authorityName),
                    expectedUserVersion: sqliteResult.userVersion
                )
                if let afterSQLiteAuthorityHook {
                    try await afterSQLiteAuthorityHook()
                }
                try Task.checkCancellation()
                try Self.validateMigrationPrivateWorkspacePath(
                    privateWorkspaceURL,
                    descriptor: privateWorkspace.descriptor
                )
                guard try Self.sha256Digest(ofDescriptor: normalizedDescriptor)
                        == normalizedAuthoritySHA256 else {
                    throw ServiceError.catalogCorrupt(
                        "The normalized migration candidate changed after schema validation."
                    )
                }
                try Self.refreshTrackedMigrationFiles(
                    names: knownPrivateNames,
                    in: privateWorkspace.descriptor,
                    entries: &privateCreatedFiles
                )

                let destinationComponents = plan.destinationDatabase.split(
                    separator: "/",
                    omittingEmptySubsequences: false
                )
                guard destinationComponents.count == 2,
                      let destinationFilename = destinationComponents.last,
                      !destinationFilename.isEmpty else {
                    throw ServiceError.invalidConfiguration(
                        "A data-root migration destination is outside the fixed managed layout."
                    )
                }
                let destinationDirectory = destinationComponents[0] == "Library"
                    ? libraryDirectory.descriptor
                    : stateDirectory.descriptor
                guard destinationComponents[0] == "Library"
                        || destinationComponents[0] == "State" else {
                    throw ServiceError.invalidConfiguration(
                        "A data-root migration destination is outside the fixed managed layout."
                    )
                }

                let installed = try Self.createMigrationFile(
                    named: String(destinationFilename),
                    in: destinationDirectory,
                    userIdentifier: UInt32(geteuid()),
                    groupIdentifier: UInt32(getegid())
                )
                createdFiles.append(installed.entry)
                defer { Darwin.close(installed.descriptor) }
                try Self.copyPrivateMigrationFile(
                    from: normalizedDescriptor,
                    to: installed.descriptor
                )
                guard try Self.sha256Digest(ofDescriptor: normalizedDescriptor)
                        == normalizedAuthoritySHA256,
                      fsync(destinationDirectory) == 0 else {
                    throw ServiceError.invalidConfiguration(
                        "The normalized migration database copy was not synchronized durably."
                    )
                }
                let logicalSHA256 = try Self.sha256Digest(
                    ofDescriptor: installed.descriptor
                )
                guard logicalSHA256 == normalizedAuthoritySHA256 else {
                    throw ServiceError.catalogCorrupt(
                        "The normalized migration database changed during installation."
                    )
                }
                databaseReceipts.append(.init(
                    sourceDatabase: plan.sourceDatabase,
                    destinationDatabase: plan.destinationDatabase,
                    sourceFiles: sourceFileReceipts,
                    logicalSHA256: logicalSHA256,
                    sqliteUserVersion: sqliteResult.userVersion
                ))
                copiedFiles.append(plan.destinationDatabase)
            }

            try Self.removePrivateMigrationWorkspace(
                privateWorkspace,
                from: privateMigrationRoot.descriptor
            )
            privateWorkspaceExists = false
            privateCreatedFiles.removeAll(keepingCapacity: false)

            for entry in createdFiles {
                let descriptor = try Self.openTrackedMigrationFile(
                    named: entry.name,
                    in: entry.parentDescriptor,
                    binding: entry.binding
                )
                defer { Darwin.close(descriptor) }
                try Self.adoptMigrationFile(
                    descriptor,
                    context: context
                )
            }
            for directory in [libraryDirectory, stateDirectory] {
                try Self.adoptMigrationDirectory(
                    directory.descriptor,
                    context: context
                )
            }
            try Self.validateHelperOwnedMigrationRoot(rootDirectory.descriptor)

            guard fsync(libraryDirectory.descriptor) == 0,
                  fsync(stateDirectory.descriptor) == 0,
                  fsync(rootDirectory.descriptor) == 0,
                  fsync(parentDescriptor) == 0 else {
                throw ServiceError.invalidConfiguration(
                    "The migration databases and staging directories were not synchronized before the receipt."
                )
            }
            try Self.validateMigrationSourceSnapshot(
                rootDescriptor: sourceRootDescriptor,
                stateDescriptor: sourceStateDescriptor,
                root: sourceRoot,
                state: sourceState,
                plans: databasePlans,
                fixedDatabases: fixedDatabases,
                expectedOwnerIdentifier: sourceOwnerIdentifier
            )
            try Task.checkCancellation()

            guard let firstLogicalDigest = databaseReceipts.first?.logicalSHA256 else {
                throw ServiceError.catalogCorrupt(
                    "The legacy root produced no normalized SQLite database."
                )
            }
            let sourceSHA256 = databaseReceipts.first {
                $0.destinationDatabase == "Library/catalog.sqlite3"
            }?.logicalSHA256 ?? firstLogicalDigest
            let migratedAt = Date()
            let result = PXECore.DataRootMigrationResult(
                copiedFiles: copiedFiles,
                sourceSHA256: sourceSHA256,
                migratedAt: migratedAt
            )
            try result.validate()
            let receipt = DataRootMigrationReceipt(
                version: 3,
                migratedAt: migratedAt,
                sourceRootPath: baseRoot.path,
                sourceRoot: sourceRoot,
                sourceStateDirectory: sourceState,
                copiedFiles: copiedFiles,
                sourceSHA256: sourceSHA256,
                databases: databaseReceipts
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let markerData = try encoder.encode(receipt)
            if let beforeMarkerHook { try await beforeMarkerHook() }
            let markerParentDescriptor = try Self.openCanonicalMigrationDestinationParent(
                at: parentURL,
                expectedDescriptor: parentDescriptor,
                targetName: targetName,
                context: context
            )
            guard Darwin.close(markerParentDescriptor) == 0 else {
                throw ServiceError.invalidConfiguration(
                    "The canonical migration parent could not be closed after marker rebinding."
                )
            }
            let marker = try Self.createMigrationFile(
                named: "data-root-migration.json",
                in: stateDirectory.descriptor,
                userIdentifier: context.userIdentifier,
                groupIdentifier: context.primaryGroupIdentifier
            )
            createdFiles.append(marker.entry)
            defer { Darwin.close(marker.descriptor) }
            try Self.writeMigrationBytes(
                markerData,
                toDescriptor: marker.descriptor
            )
            try Self.adoptMigrationFile(marker.descriptor, context: context)
            guard fsync(marker.descriptor) == 0,
                  fsync(stateDirectory.descriptor) == 0,
                  fsync(rootDirectory.descriptor) == 0,
                  fsync(parentDescriptor) == 0 else {
                throw ServiceError.invalidConfiguration(
                    "The data-root migration receipt was not synchronized durably."
                )
            }
            try Self.validateMigrationSourceSnapshot(
                rootDescriptor: sourceRootDescriptor,
                stateDescriptor: sourceStateDescriptor,
                root: sourceRoot,
                state: sourceState,
                plans: databasePlans,
                fixedDatabases: fixedDatabases,
                expectedOwnerIdentifier: sourceOwnerIdentifier
            )
            try Self.validateMigrationDirectoryBinding(
                childDescriptor: stateDirectory.descriptor,
                named: "State",
                in: rootDirectory.descriptor
            )
            try Self.validateMigrationDirectoryBinding(
                childDescriptor: libraryDirectory.descriptor,
                named: "Library",
                in: rootDirectory.descriptor
            )
            try Self.validateMigrationDirectoryBinding(
                childDescriptor: rootDirectory.descriptor,
                named: stagingName,
                in: parentDescriptor
            )
            try Task.checkCancellation()
            let publicationParentDescriptor = try Self.openCanonicalMigrationDestinationParent(
                at: parentURL,
                expectedDescriptor: parentDescriptor,
                targetName: targetName,
                context: context
            )
            defer { Darwin.close(publicationParentDescriptor) }
            if let afterPublicationParentRebindHook {
                try await afterPublicationParentRebindHook()
            }
            try Task.checkCancellation()

            guard renameatx_np(
                parentDescriptor,
                stagingName,
                publicationParentDescriptor,
                targetName,
                UInt32(RENAME_EXCL)
            ) == 0 else {
                throw ServiceError.invalidConfiguration(
                    errno == EEXIST
                        ? "The canonical data-root migration destination appeared before publication."
                        : "The complete data-root migration could not be published atomically."
                )
            }
            publishedName = targetName
            guard fsync(publicationParentDescriptor) == 0 else {
                throw ServiceError.invalidConfiguration(
                    "The published data-root migration was not synchronized durably."
                )
            }
            let publishedURL = parentURL.appendingPathComponent(
                targetName,
                isDirectory: true
            )
            if let beforeFinalExposureHook {
                try await beforeFinalExposureHook(
                    publishedURL,
                    try Self.migrationPreExposureAuthority(
                        rootDirectory.descriptor,
                        clientUserIdentifier: accessOracleClientIdentity?.userIdentifier
                            ?? context.userIdentifier,
                        clientGroupIdentifier: accessOracleClientIdentity?.groupIdentifier
                            ?? context.primaryGroupIdentifier
                    )
                )
            }
            if simulatePublishedCrashBeforeExposure {
                throw DataRootMigrationSimulatedPublishedCrash()
            }
            try Task.checkCancellation()
            try Self.validateMigrationDirectoryBinding(
                childDescriptor: rootDirectory.descriptor,
                named: targetName,
                in: publicationParentDescriptor
            )
            try Self.validateCanonicalPublishedMigrationDestination(
                at: parentURL,
                publicationParentDescriptor: publicationParentDescriptor,
                rootDescriptor: rootDirectory.descriptor,
                targetName: targetName,
                context: context
            )
            try Self.validatePublishedMigrationContents(
                rootDirectory: rootDirectory,
                stateDirectory: stateDirectory,
                libraryDirectory: libraryDirectory,
                createdFiles: createdFiles,
                databaseReceipts: databaseReceipts,
                markerData: markerData,
                context: context
            )
            // This descriptor-only ownership transfer is the final operation
            // that exposes the already-published tree to the authenticated
            // client. No await or pathname-based mutation follows it.
            try Self.exposeMigrationRoot(
                rootDirectory.descriptor,
                context: context
            )
            return result
        } catch {
            if error is DataRootMigrationSimulatedPublishedCrash {
                throw error
            }
            var rollbackFailures: [String] = []
            if privateWorkspaceExists, let privateWorkspace {
                do {
                    try Self.removePrivateMigrationWorkspace(
                        privateWorkspace,
                        from: privateMigrationRoot.descriptor
                    )
                    privateCreatedFiles.removeAll(keepingCapacity: false)
                } catch {
                    rollbackFailures.append(
                        "the helper-private SQLite workspace could not be removed"
                    )
                }
            }
            rollbackFailures.append(contentsOf: Self.rollbackMigrationStaging(
                parentDescriptor: parentDescriptor,
                rootDirectory: rootDirectory,
                stateDirectory: stateDirectory,
                libraryDirectory: libraryDirectory,
                publishedName: publishedName,
                createdFiles: &createdFiles
            ))
            guard rollbackFailures.isEmpty else {
                throw ServiceError.invalidConfiguration(
                    "The data-root migration failed and rollback was incomplete: "
                        + rollbackFailures.joined(separator: "; ")
                )
            }
            throw error
        }
    }

    nonisolated static func createMigrationDirectory(
        named name: String,
        in parentDescriptor: Int32,
        context: RunnerClientContext
    ) throws -> Int32 {
        try createMigrationOwnedDirectory(
            named: name,
            in: parentDescriptor,
            userIdentifier: context.userIdentifier,
            groupIdentifier: context.primaryGroupIdentifier
        ).descriptor
    }

    private nonisolated static func createMigrationOwnedDirectory(
        named name: String,
        in parentDescriptor: Int32,
        userIdentifier: UInt32,
        groupIdentifier: UInt32
    ) throws -> DataRootMigrationDirectoryEntry {
        guard !name.isEmpty, !name.contains("/"), name != ".", name != ".." else {
            throw ServiceError.invalidConfiguration(
                "The data-root migration directory name is invalid."
            )
        }
        guard Darwin.mkdirat(parentDescriptor, name, mode_t(0o700)) == 0 else {
            throw ServiceError.invalidConfiguration(
                errno == EEXIST
                    ? "The canonical data-root migration destination already exists."
                    : "The data-root migration could not create its destination directory."
            )
        }
        let descriptor = Darwin.openat(
            parentDescriptor,
            name,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard descriptor >= 0 else {
            let openCode = errno
            guard Darwin.unlinkat(parentDescriptor, name, AT_REMOVEDIR) == 0 else {
                throw ServiceError.invalidConfiguration(
                    "The migration directory could not be opened and its rollback was incomplete."
                )
            }
            throw ServiceError.invalidConfiguration(
                "The data-root migration could not open its new destination directory safely: "
                    + String(cString: strerror(openCode))
            )
        }
        do {
            guard fchown(
                descriptor,
                uid_t(userIdentifier),
                gid_t(groupIdentifier)
            ) == 0,
            fchmod(descriptor, mode_t(0o700)) == 0 else {
                throw ServiceError.invalidConfiguration(
                    "The data-root migration could not adopt its destination directory."
                )
            }
            try stripMigrationExtendedAttributes(descriptor)
            try RunnerSecureFilesystem.stripExtendedACL(
                descriptor,
                role: "migration directory"
            )
            try RunnerSecureFilesystem.validateOwnedDirectoryDescriptor(
                descriptor,
                userIdentifier: userIdentifier,
                groupIdentifier: groupIdentifier
            )
            try validateNoMigrationExtendedAttributes(descriptor)
            var metadata = stat()
            guard fstat(descriptor, &metadata) == 0,
                  fsync(descriptor) == 0,
                  fsync(parentDescriptor) == 0 else {
                throw ServiceError.invalidConfiguration(
                    "The data-root migration directory was not synchronized durably."
                )
            }
            return .init(
                parentDescriptor: parentDescriptor,
                name: name,
                descriptor: descriptor,
                binding: DataRootMigrationObjectIdentity(metadata).binding
            )
        } catch {
            Darwin.close(descriptor)
            guard Darwin.unlinkat(parentDescriptor, name, AT_REMOVEDIR) == 0,
                  fsync(parentDescriptor) == 0 else {
                throw ServiceError.invalidConfiguration(
                    "The migration directory setup failed and rollback was incomplete."
                )
            }
            throw error
        }
    }

    private nonisolated static func createMigrationFile(
        named name: String,
        in parentDescriptor: Int32,
        userIdentifier: UInt32,
        groupIdentifier: UInt32
    ) throws -> (descriptor: Int32, entry: DataRootMigrationCreatedEntry) {
        guard !name.isEmpty, !name.contains("/"), name != ".", name != ".." else {
            throw ServiceError.invalidConfiguration(
                "The data-root migration filename is invalid."
            )
        }
        let descriptor = Darwin.openat(
            parentDescriptor,
            name,
            O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW,
            mode_t(0o600)
        )
        guard descriptor >= 0 else {
            throw ServiceError.invalidConfiguration(
                "A data-root migration file already exists or could not be created safely."
            )
        }
        do {
            guard fchown(
                descriptor,
                uid_t(userIdentifier),
                gid_t(groupIdentifier)
            ) == 0,
            fchmod(descriptor, mode_t(0o600)) == 0 else {
                throw ServiceError.invalidConfiguration(
                    "A data-root migration file could not adopt its fixed ownership."
                )
            }
            try stripMigrationExtendedAttributes(descriptor)
            try RunnerSecureFilesystem.stripExtendedACL(
                descriptor,
                role: "migration file"
            )
            var metadata = stat()
            guard fstat(descriptor, &metadata) == 0,
                  metadata.st_mode & S_IFMT == S_IFREG,
                  metadata.st_uid == uid_t(userIdentifier),
                  metadata.st_gid == gid_t(groupIdentifier),
                  metadata.st_nlink == 1,
                  metadata.st_mode & mode_t(0o7777) == mode_t(0o600) else {
                throw ServiceError.invalidConfiguration(
                    "A data-root migration file failed descriptor validation."
                )
            }
            try RunnerSecureFilesystem.validateNoExtendedACL(
                descriptor,
                role: "migration file"
            )
            try validateNoMigrationExtendedAttributes(descriptor)
            return (
                descriptor,
                .init(
                    parentDescriptor: parentDescriptor,
                    name: name,
                    binding: DataRootMigrationObjectIdentity(metadata).binding
                )
            )
        } catch {
            Darwin.close(descriptor)
            guard Darwin.unlinkat(parentDescriptor, name, 0) == 0 else {
                throw ServiceError.invalidConfiguration(
                    "Migration file setup failed and rollback was incomplete."
                )
            }
            throw error
        }
    }

    private nonisolated static func requireMigrationDestinationAbsent(
        named name: String,
        in parentDescriptor: Int32
    ) throws {
        var metadata = stat()
        errno = 0
        guard fstatat(parentDescriptor, name, &metadata, AT_SYMLINK_NOFOLLOW) != 0 else {
            throw ServiceError.invalidConfiguration(
                "The canonical data-root migration destination already exists."
            )
        }
        guard errno == ENOENT else {
            throw ServiceError.invalidConfiguration(
                "The canonical data-root migration destination could not be inspected safely."
            )
        }
    }

    /// A process death can occur after the atomic rename but before the final
    /// descriptor-only ownership handoff. Such a tree is still helper-owned
    /// 0700 and therefore inaccessible to the client. A later request may
    /// finish that handoff only after re-opening every fixed entry with
    /// O_NOFOLLOW and revalidating the receipt and all database digests.
    private nonisolated static func recoverHelperOwnedPublishedMigrationIfPresent(
        named targetName: String,
        in parentDescriptor: Int32,
        parentURL: URL,
        sourceRootPath: String,
        context: RunnerClientContext,
        permitSameIdentity: Bool
    ) throws -> PXECore.DataRootMigrationResult? {
        var rootMetadata = stat()
        errno = 0
        guard fstatat(
            parentDescriptor,
            targetName,
            &rootMetadata,
            AT_SYMLINK_NOFOLLOW
        ) == 0 else {
            guard errno == ENOENT else {
                throw ServiceError.invalidConfiguration(
                    "The canonical data-root migration destination could not be inspected for recovery."
                )
            }
            return nil
        }
        let ownedByHelper = rootMetadata.st_uid == geteuid()
        let alreadyExposedToClient = rootMetadata.st_uid
            == uid_t(context.userIdentifier)
        guard rootMetadata.st_mode & S_IFMT == S_IFDIR,
              rootMetadata.st_mode & mode_t(0o7777) == mode_t(0o700),
              ownedByHelper,
              !alreadyExposedToClient || permitSameIdentity else {
            return nil
        }

        let rootDescriptor = Darwin.openat(
            parentDescriptor,
            targetName,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard rootDescriptor >= 0 else {
            throw ServiceError.invalidConfiguration(
                "The helper-owned published migration could not be opened for recovery."
            )
        }
        defer { Darwin.close(rootDescriptor) }
        try validateHelperOwnedMigrationRoot(rootDescriptor)
        let rootDirectory = DataRootMigrationDirectoryEntry(
            parentDescriptor: parentDescriptor,
            name: targetName,
            descriptor: rootDescriptor,
            binding: DataRootMigrationObjectIdentity(rootMetadata).binding
        )
        try validateMigrationDirectoryBinding(
            childDescriptor: rootDescriptor,
            named: targetName,
            in: parentDescriptor
        )

        let stateDirectory = try openPublishedMigrationDirectory(
            named: "State",
            in: rootDescriptor,
            context: context
        )
        defer { Darwin.close(stateDirectory.descriptor) }
        let libraryDirectory = try openPublishedMigrationDirectory(
            named: "Library",
            in: rootDescriptor,
            context: context
        )
        defer { Darwin.close(libraryDirectory.descriptor) }

        let markerName = "data-root-migration.json"
        let markerDescriptor = Darwin.openat(
            stateDirectory.descriptor,
            markerName,
            O_RDONLY | O_CLOEXEC | O_NOFOLLOW
        )
        guard markerDescriptor >= 0 else {
            throw ServiceError.catalogCorrupt(
                "The helper-owned published migration has no recovery receipt."
            )
        }
        defer { Darwin.close(markerDescriptor) }
        try validatePublishedMigrationFile(markerDescriptor, context: context)
        let markerData = try readMigrationBytes(
            from: markerDescriptor,
            maximumByteCount: 1 << 20
        )
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let receipt: DataRootMigrationReceipt
        do {
            receipt = try decoder.decode(DataRootMigrationReceipt.self, from: markerData)
        } catch {
            throw ServiceError.catalogCorrupt(
                "The helper-owned published migration receipt cannot be decoded."
            )
        }
        let expectedSourceSHA256 = receipt.databases.first {
            $0.destinationDatabase == "Library/catalog.sqlite3"
        }?.logicalSHA256 ?? receipt.databases.first?.logicalSHA256
        guard receipt.version == 3,
              receipt.sourceRootPath == sourceRootPath,
              !receipt.databases.isEmpty,
              receipt.copiedFiles == receipt.databases.map(\.destinationDatabase),
              receipt.sourceSHA256 == expectedSourceSHA256 else {
            throw ServiceError.catalogCorrupt(
                "The helper-owned published migration receipt has invalid authority."
            )
        }

        var createdFiles: [DataRootMigrationCreatedEntry] = []
        for database in receipt.databases {
            let components = database.destinationDatabase.split(separator: "/")
            guard components.count == 2 else {
                throw ServiceError.catalogCorrupt(
                    "The recovery receipt has an invalid database destination."
                )
            }
            let parent = components[0] == "Library"
                ? libraryDirectory.descriptor
                : stateDirectory.descriptor
            let filename = String(components[1])
            createdFiles.append(try trackedPublishedMigrationFile(
                named: filename,
                in: parent,
                context: context
            ))
        }
        createdFiles.append(try trackedPublishedMigrationFile(
            named: markerName,
            in: stateDirectory.descriptor,
            context: context
        ))
        try validatePublishedMigrationContents(
            rootDirectory: rootDirectory,
            stateDirectory: stateDirectory,
            libraryDirectory: libraryDirectory,
            createdFiles: createdFiles,
            databaseReceipts: receipt.databases,
            markerData: markerData,
            context: context
        )
        let canonicalDescriptor = try RunnerSecureFilesystem.openTrustedDirectory(
            at: parentURL,
            userIdentifier: context.userIdentifier
        )
        defer { Darwin.close(canonicalDescriptor) }
        try requireMatchingMigrationDirectoryDescriptors(
            parentDescriptor,
            canonicalDescriptor,
            failure: "The canonical migration parent changed during recovery."
        )
        try validateMigrationDirectoryBinding(
            childDescriptor: rootDescriptor,
            named: targetName,
            in: canonicalDescriptor
        )

        let result = PXECore.DataRootMigrationResult(
            copiedFiles: receipt.copiedFiles,
            sourceSHA256: receipt.sourceSHA256,
            migratedAt: receipt.migratedAt
        )
        try result.validate()
        try exposeMigrationRoot(rootDescriptor, context: context)
        return result
    }

    private nonisolated static func openPublishedMigrationDirectory(
        named name: String,
        in parentDescriptor: Int32,
        context: RunnerClientContext
    ) throws -> DataRootMigrationDirectoryEntry {
        let descriptor = Darwin.openat(
            parentDescriptor,
            name,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard descriptor >= 0 else {
            throw ServiceError.catalogCorrupt(
                "A helper-owned published migration directory is missing."
            )
        }
        do {
            try RunnerSecureFilesystem.validateOwnedDirectoryDescriptor(
                descriptor,
                userIdentifier: context.userIdentifier,
                groupIdentifier: context.primaryGroupIdentifier
            )
            try validateNoMigrationExtendedAttributes(descriptor)
            var metadata = stat()
            guard fstat(descriptor, &metadata) == 0 else {
                throw ServiceError.catalogCorrupt(
                    "A helper-owned published migration directory could not be inspected."
                )
            }
            let entry = DataRootMigrationDirectoryEntry(
                parentDescriptor: parentDescriptor,
                name: name,
                descriptor: descriptor,
                binding: DataRootMigrationObjectIdentity(metadata).binding
            )
            try validateMigrationDirectoryBinding(
                childDescriptor: descriptor,
                named: name,
                in: parentDescriptor
            )
            return entry
        } catch {
            Darwin.close(descriptor)
            throw error
        }
    }

    private nonisolated static func trackedPublishedMigrationFile(
        named name: String,
        in parentDescriptor: Int32,
        context: RunnerClientContext
    ) throws -> DataRootMigrationCreatedEntry {
        let descriptor = Darwin.openat(
            parentDescriptor,
            name,
            O_RDONLY | O_CLOEXEC | O_NOFOLLOW
        )
        guard descriptor >= 0 else {
            throw ServiceError.catalogCorrupt(
                "A helper-owned published migration file is missing."
            )
        }
        defer { Darwin.close(descriptor) }
        try validatePublishedMigrationFile(descriptor, context: context)
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0 else {
            throw ServiceError.catalogCorrupt(
                "A helper-owned published migration file could not be inspected."
            )
        }
        return .init(
            parentDescriptor: parentDescriptor,
            name: name,
            binding: DataRootMigrationObjectIdentity(metadata).binding
        )
    }

    private nonisolated static func openCanonicalMigrationDestinationParent(
        at parentURL: URL,
        expectedDescriptor: Int32,
        targetName: String,
        context: RunnerClientContext
    ) throws -> Int32 {
        let canonicalDescriptor = try RunnerSecureFilesystem.openTrustedDirectory(
            at: parentURL,
            userIdentifier: context.userIdentifier
        )
        do {
            try requireMatchingMigrationDirectoryDescriptors(
                expectedDescriptor,
                canonicalDescriptor,
                failure: "The canonical data-root migration parent changed before publication."
            )
            try requireMigrationDestinationAbsent(
                named: targetName,
                in: canonicalDescriptor
            )
            return canonicalDescriptor
        } catch {
            Darwin.close(canonicalDescriptor)
            throw error
        }
    }

    private nonisolated static func validateCanonicalPublishedMigrationDestination(
        at parentURL: URL,
        publicationParentDescriptor: Int32,
        rootDescriptor: Int32,
        targetName: String,
        context: RunnerClientContext
    ) throws {
        let canonicalDescriptor = try RunnerSecureFilesystem.openTrustedDirectory(
            at: parentURL,
            userIdentifier: context.userIdentifier
        )
        defer { Darwin.close(canonicalDescriptor) }
        try requireMatchingMigrationDirectoryDescriptors(
            publicationParentDescriptor,
            canonicalDescriptor,
            failure: "The canonical data-root migration parent changed during publication."
        )
        try validateMigrationDirectoryBinding(
            childDescriptor: rootDescriptor,
            named: targetName,
            in: canonicalDescriptor
        )
    }

    private nonisolated static func requireMatchingMigrationDirectoryDescriptors(
        _ firstDescriptor: Int32,
        _ secondDescriptor: Int32,
        failure: String
    ) throws {
        var firstMetadata = stat()
        var secondMetadata = stat()
        guard fstat(firstDescriptor, &firstMetadata) == 0,
              fstat(secondDescriptor, &secondMetadata) == 0,
              firstMetadata.st_mode & S_IFMT == S_IFDIR,
              secondMetadata.st_mode & S_IFMT == S_IFDIR,
              firstMetadata.st_dev == secondMetadata.st_dev,
              firstMetadata.st_ino == secondMetadata.st_ino else {
            throw ServiceError.invalidConfiguration(failure)
        }
    }

    private nonisolated static func validateMigrationDirectoryBinding(
        childDescriptor: Int32,
        named name: String,
        in parentDescriptor: Int32
    ) throws {
        var descriptorMetadata = stat()
        var entryMetadata = stat()
        guard fstat(childDescriptor, &descriptorMetadata) == 0,
              fstatat(
                  parentDescriptor,
                  name,
                  &entryMetadata,
                  AT_SYMLINK_NOFOLLOW
              ) == 0,
              descriptorMetadata.st_mode & S_IFMT == S_IFDIR,
              entryMetadata.st_mode & S_IFMT == S_IFDIR,
              descriptorMetadata.st_dev == entryMetadata.st_dev,
              descriptorMetadata.st_ino == entryMetadata.st_ino else {
            throw ServiceError.invalidConfiguration(
                "A data-root migration directory changed before the transaction completed."
            )
        }
    }

    private nonisolated static func openMigrationSourceDirectoryIfPresent(
        named name: String,
        in parentDescriptor: Int32,
        expectedOwnerIdentifier: UInt32
    ) throws -> Int32? {
        guard name == "State" else {
            throw ServiceError.invalidConfiguration(
                "A legacy migration directory is outside the fixed managed set."
            )
        }
        let descriptor = Darwin.openat(
            parentDescriptor,
            name,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard descriptor >= 0 else {
            if errno == ENOENT { return nil }
            throw ServiceError.invalidConfiguration(
                "The legacy migration State directory could not be opened safely."
            )
        }
        do {
            var metadata = stat()
            guard fstat(descriptor, &metadata) == 0,
                  metadata.st_mode & S_IFMT == S_IFDIR,
                  metadata.st_uid == uid_t(expectedOwnerIdentifier),
                  metadata.st_nlink >= 1,
                  metadata.st_mode & mode_t(0o022) == 0 else {
                throw ServiceError.invalidConfiguration(
                    "The legacy migration State directory failed descriptor validation."
                )
            }
            try RunnerSecureFilesystem.validateRestrictiveExtendedACL(
                descriptor,
                role: "legacy migration State directory"
            )
            return descriptor
        } catch {
            Darwin.close(descriptor)
            throw error
        }
    }

    private nonisolated static func requireTrustedEmptyMigrationSource(
        rootDescriptor: Int32,
        stateDescriptor: Int32?
    ) throws {
        let rootEntries = try migrationDirectoryEntryNames(rootDescriptor)
        let expectedRootEntries: Set<String> = stateDescriptor == nil ? [] : ["State"]
        guard rootEntries == expectedRootEntries else {
            throw ServiceError.catalogCorrupt(
                "The legacy migration root contains residue but no fixed SQLite database."
            )
        }
        if let stateDescriptor {
            guard try migrationDirectoryEntryNames(stateDescriptor).isEmpty else {
                throw ServiceError.catalogCorrupt(
                    "The legacy migration State directory contains residue but no fixed SQLite database."
                )
            }
        }
    }

    private nonisolated static func migrationDirectoryEntryNames(
        _ descriptor: Int32
    ) throws -> Set<String> {
        let scanDescriptor = Darwin.openat(
            descriptor,
            ".",
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard scanDescriptor >= 0 else {
            throw ServiceError.invalidConfiguration(
                "A legacy migration directory could not be scanned safely."
            )
        }
        guard let stream = fdopendir(scanDescriptor) else {
            Darwin.close(scanDescriptor)
            throw ServiceError.invalidConfiguration(
                "A legacy migration directory stream could not be established."
            )
        }
        defer { closedir(stream) }

        var names: Set<String> = []
        while true {
            errno = 0
            guard let entry = readdir(stream) else {
                guard errno == 0 else {
                    throw ServiceError.invalidConfiguration(
                        "A legacy migration directory could not be scanned completely."
                    )
                }
                break
            }
            var nameBuffer = entry.pointee.d_name
            let capacity = MemoryLayout.size(ofValue: nameBuffer)
            let name = withUnsafePointer(to: &nameBuffer) { pointer in
                pointer.withMemoryRebound(to: CChar.self, capacity: capacity) {
                    String(cString: $0)
                }
            }
            guard !name.isEmpty, !name.contains("/"), !name.contains("\0") else {
                throw ServiceError.invalidConfiguration(
                    "A legacy migration directory contains an invalid entry name."
                )
            }
            if name == "." || name == ".." { continue }
            guard names.insert(name).inserted, names.count <= 64 else {
                throw ServiceError.catalogCorrupt(
                    "The legacy migration root contains unbounded or duplicate residue."
                )
            }
        }
        return names
    }

    private nonisolated static func openMigrationSourceFileIfPresent(
        named filename: String,
        in parentDescriptor: Int32,
        expectedOwnerIdentifier: UInt32
    ) throws -> Int32? {
        let allowedFilenames: Set<String> = [
            "catalog.sqlite3",
            "catalog.sqlite3-wal",
            "catalog.sqlite3-shm",
            "catalog.sqlite3-journal",
            "management.sqlite3",
            "management.sqlite3-wal",
            "management.sqlite3-shm",
            "management.sqlite3-journal",
            "service-events.sqlite3",
            "service-events.sqlite3-wal",
            "service-events.sqlite3-shm",
            "service-events.sqlite3-journal",
        ]
        guard allowedFilenames.contains(filename) else {
            throw ServiceError.invalidConfiguration(
                "A legacy migration source is outside the fixed managed set."
            )
        }
        let descriptor = Darwin.openat(
            parentDescriptor,
            filename,
            O_RDWR | O_CLOEXEC | O_NOFOLLOW
        )
        guard descriptor >= 0 else {
            if errno == ENOENT { return nil }
            throw ServiceError.invalidConfiguration(
                "A legacy migration source could not be opened safely."
            )
        }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == uid_t(expectedOwnerIdentifier),
              metadata.st_nlink == 1,
              metadata.st_size >= 0,
              metadata.st_mode & mode_t(0o022) == 0 else {
            Darwin.close(descriptor)
            throw ServiceError.invalidConfiguration(
                "A legacy migration source failed descriptor validation."
            )
        }
        do {
            try RunnerSecureFilesystem.validateRestrictiveExtendedACL(
                descriptor,
                role: "legacy migration SQLite file"
            )
        } catch {
            Darwin.close(descriptor)
            throw error
        }
        return descriptor
    }

    private nonisolated static func acquireMigrationSQLiteBarrier(
        _ descriptor: Int32,
        sourcePath: String
    ) throws {
        var lock = flock()
        lock.l_type = Int16(F_WRLCK)
        lock.l_whence = Int16(SEEK_SET)
        lock.l_start = 0
        lock.l_len = 0
        lock.l_pid = 0
        guard fcntl(descriptor, F_SETLK, &lock) == 0 else {
            if errno == EACCES || errno == EAGAIN {
                throw ServiceError.busy(retryAfterMilliseconds: 500)
            }
            throw ServiceError.invalidConfiguration(
                "The legacy SQLite snapshot barrier could not be acquired for \(sourcePath)."
            )
        }
    }

    private nonisolated static func migrationSourceObject(
        relativePath: String,
        descriptor: Int32
    ) throws -> DataRootMigrationSourceObject {
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0 else {
            throw ServiceError.invalidConfiguration(
                "A legacy migration source could not be inspected."
            )
        }
        try RunnerSecureFilesystem.validateRestrictiveExtendedACL(
            descriptor,
            role: "legacy migration source"
        )
        return .init(
            relativePath: relativePath,
            identity: .init(metadata),
            extendedACLSHA256: try migrationExtendedACLSHA256(descriptor),
            extendedAttributes: try migrationExtendedAttributes(descriptor)
        )
    }

    private nonisolated static func validateMigrationSourceSnapshot(
        rootDescriptor: Int32,
        stateDescriptor: Int32?,
        root: DataRootMigrationSourceObject,
        state: DataRootMigrationSourceObject?,
        plans: [DataRootMigrationDatabasePlan],
        fixedDatabases: [(source: String, destination: String)],
        expectedOwnerIdentifier: UInt32
    ) throws {
        guard try migrationSourceDirectoryStillMatches(
            relativePath: ".",
            descriptor: rootDescriptor,
            expected: root
        ) else {
            throw ServiceError.invalidConfiguration(
                "The legacy migration root changed during the stable snapshot."
            )
        }
        switch (stateDescriptor, state) {
        case (.none, .none):
            var metadata = stat()
            errno = 0
            guard fstatat(
                rootDescriptor,
                "State",
                &metadata,
                AT_SYMLINK_NOFOLLOW
            ) != 0,
            errno == ENOENT else {
                throw ServiceError.invalidConfiguration(
                    "The legacy migration State directory appeared during the stable snapshot."
                )
            }
        case (.some(let descriptor), .some(let expected)):
            try validateMigrationDirectoryBinding(
                childDescriptor: descriptor,
                named: "State",
                in: rootDescriptor
            )
            guard try migrationSourceDirectoryStillMatches(
                relativePath: "State",
                descriptor: descriptor,
                expected: expected
            ) else {
                throw ServiceError.invalidConfiguration(
                    "The legacy migration State directory changed during the stable snapshot."
                )
            }
        default:
            throw ServiceError.invalidConfiguration(
                "The legacy migration State directory binding is inconsistent."
            )
        }

        let expectedFiles = Dictionary(uniqueKeysWithValues: plans.flatMap { plan in
            plan.files.map { (plan.sourceDatabase + $0.suffix, $0) }
        })
        for database in fixedDatabases {
            for suffix in ["", "-wal", "-shm", "-journal"] {
                let relativePath = database.source + suffix
                let parent = database.source.hasPrefix("State/")
                    ? stateDescriptor
                    : rootDescriptor
                let filename = database.source.split(separator: "/").last.map(String.init) ?? ""
                guard let parent else {
                    guard expectedFiles[relativePath] == nil else {
                        throw ServiceError.invalidConfiguration(
                            "A planned legacy State database has no pinned parent."
                        )
                    }
                    continue
                }
                var metadata = stat()
                errno = 0
                let status = fstatat(
                    parent,
                    filename + suffix,
                    &metadata,
                    AT_SYMLINK_NOFOLLOW
                )
                if let expected = expectedFiles[relativePath] {
                    guard status == 0,
                          metadata.st_mode & S_IFMT == S_IFREG,
                          metadata.st_uid == uid_t(expectedOwnerIdentifier),
                          metadata.st_mode & mode_t(0o022) == 0,
                          DataRootMigrationObjectIdentity(metadata).binding
                            == expected.source.identity.binding,
                          try migrationSourceObject(
                              relativePath: relativePath,
                              descriptor: expected.descriptor
                          ) == expected.source else {
                        throw ServiceError.invalidConfiguration(
                            "A legacy SQLite source changed during the stable snapshot."
                        )
                    }
                } else {
                    guard status != 0, errno == ENOENT else {
                        throw ServiceError.invalidConfiguration(
                            "A legacy SQLite peer appeared during the stable snapshot."
                        )
                    }
                }
            }
        }
    }

    private nonisolated static func migrationSourceDirectoryStillMatches(
        relativePath: String,
        descriptor: Int32,
        expected: DataRootMigrationSourceObject
    ) throws -> Bool {
        let current = try migrationSourceObject(
            relativePath: relativePath,
            descriptor: descriptor
        )
        return current.relativePath == expected.relativePath
            && current.identity.binding == expected.identity.binding
            && current.identity.fileType == expected.identity.fileType
            && current.identity.userIdentifier == expected.identity.userIdentifier
            && current.identity.groupIdentifier == expected.identity.groupIdentifier
            && current.identity.permissions == expected.identity.permissions
            && current.identity.linkCount == expected.identity.linkCount
            && current.extendedACLSHA256 == expected.extendedACLSHA256
            && current.extendedAttributes == expected.extendedAttributes
    }

    private nonisolated static func copyMigrationSourceFile(
        _ sourceFile: DataRootMigrationSourceFile,
        toDescriptor destinationDescriptor: Int32,
        copyChunkHook: (@Sendable (Int64) async throws -> Void)?
    ) async throws -> String {
        guard lseek(sourceFile.descriptor, 0, SEEK_SET) == 0,
              lseek(destinationDescriptor, 0, SEEK_SET) == 0,
              ftruncate(destinationDescriptor, 0) == 0 else {
            throw ServiceError.invalidConfiguration(
                "A migration snapshot file could not be positioned for copying."
            )
        }
        guard try migrationSourceObject(
            relativePath: sourceFile.source.relativePath,
            descriptor: sourceFile.descriptor
        ) == sourceFile.source else {
            throw ServiceError.invalidConfiguration(
                "A legacy migration source changed before it was copied."
            )
        }

        var contextSHA = CC_SHA256_CTX()
        CC_SHA256_Init(&contextSHA)
        var copiedBytes: Int64 = 0
        var buffer = [UInt8](repeating: 0, count: 1 << 20)
        while true {
            if Task<Never, Never>.isCancelled { throw CancellationError() }
            let count = buffer.withUnsafeMutableBytes { rawBuffer in
                Darwin.read(sourceFile.descriptor, rawBuffer.baseAddress, rawBuffer.count)
            }
            if count == 0 { break }
            guard count > 0 else {
                if errno == EINTR { continue }
                throw ServiceError.invalidConfiguration(
                    "A legacy migration source could not be read completely."
                )
            }
            buffer.withUnsafeBytes { rawBuffer in
                _ = CC_SHA256_Update(&contextSHA, rawBuffer.baseAddress, CC_LONG(count))
            }
            var written = 0
            while written < count {
                let result = buffer.withUnsafeBytes { rawBuffer in
                    Darwin.write(
                        destinationDescriptor,
                        rawBuffer.baseAddress?.advanced(by: written),
                        count - written
                    )
                }
                guard result > 0 else {
                    if result < 0, errno == EINTR { continue }
                    throw ServiceError.invalidConfiguration(
                        "A data-root migration destination could not be written completely."
                    )
                }
                written += result
            }
            copiedBytes += Int64(count)
            if let copyChunkHook {
                try await copyChunkHook(copiedBytes)
            }
            try Task.checkCancellation()
        }
        guard try migrationSourceObject(
            relativePath: sourceFile.source.relativePath,
            descriptor: sourceFile.descriptor
        ) == sourceFile.source,
        copiedBytes == sourceFile.source.identity.byteCount,
        fsync(destinationDescriptor) == 0 else {
            throw ServiceError.invalidConfiguration(
                "A legacy migration source changed or its snapshot was not durable."
            )
        }
        var destinationMetadata = stat()
        guard fstat(destinationDescriptor, &destinationMetadata) == 0,
              destinationMetadata.st_mode & S_IFMT == S_IFREG,
              destinationMetadata.st_nlink == 1,
              destinationMetadata.st_size == off_t(sourceFile.source.identity.byteCount),
              destinationMetadata.st_mode & mode_t(0o7777) == mode_t(0o600) else {
            throw ServiceError.invalidConfiguration(
                "A data-root migration copy failed final descriptor validation."
            )
        }
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        CC_SHA256_Final(&digest, &contextSHA)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private nonisolated static func writeMigrationBytes(
        _ data: Data,
        toDescriptor descriptor: Int32
    ) throws {
        guard lseek(descriptor, 0, SEEK_SET) == 0,
              ftruncate(descriptor, 0) == 0 else {
            throw ServiceError.invalidConfiguration(
                "The data-root migration receipt could not be positioned safely."
            )
        }
        var written = 0
        while written < data.count {
            let result = data.withUnsafeBytes { rawBuffer in
                Darwin.write(
                    descriptor,
                    rawBuffer.baseAddress?.advanced(by: written),
                    data.count - written
                )
            }
            guard result > 0 else {
                if result < 0, errno == EINTR { continue }
                throw ServiceError.invalidConfiguration(
                    "The data-root migration marker could not be written completely."
                )
            }
            written += result
        }
    }

    private nonisolated static func adoptMigrationFile(
        _ descriptor: Int32,
        context: RunnerClientContext
    ) throws {
        guard fchown(
            descriptor,
            uid_t(context.userIdentifier),
            gid_t(context.primaryGroupIdentifier)
        ) == 0,
        fchmod(descriptor, mode_t(0o600)) == 0 else {
            throw ServiceError.invalidConfiguration(
                "A normalized migration database could not adopt target ownership."
            )
        }
        try stripMigrationExtendedAttributes(descriptor)
        try RunnerSecureFilesystem.stripExtendedACL(
            descriptor,
            role: "normalized migration file"
        )
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == uid_t(context.userIdentifier),
              metadata.st_gid == gid_t(context.primaryGroupIdentifier),
              metadata.st_nlink == 1,
              metadata.st_mode & mode_t(0o7777) == mode_t(0o600),
              fsync(descriptor) == 0 else {
            throw ServiceError.invalidConfiguration(
                "A normalized migration file failed final ownership validation."
            )
        }
        try RunnerSecureFilesystem.validateNoExtendedACL(
            descriptor,
            role: "normalized migration file"
        )
        try validateNoMigrationExtendedAttributes(descriptor)
    }

    private nonisolated static func adoptMigrationDirectory(
        _ descriptor: Int32,
        context: RunnerClientContext
    ) throws {
        guard fchown(
            descriptor,
            uid_t(context.userIdentifier),
            gid_t(context.primaryGroupIdentifier)
        ) == 0,
        fchmod(descriptor, mode_t(0o700)) == 0 else {
            throw ServiceError.invalidConfiguration(
                "A migration directory could not adopt target ownership."
            )
        }
        try stripMigrationExtendedAttributes(descriptor)
        try RunnerSecureFilesystem.stripExtendedACL(
            descriptor,
            role: "published migration directory"
        )
        try RunnerSecureFilesystem.validateOwnedDirectoryDescriptor(
            descriptor,
            userIdentifier: context.userIdentifier,
            groupIdentifier: context.primaryGroupIdentifier
        )
        try validateNoMigrationExtendedAttributes(descriptor)
        guard fsync(descriptor) == 0 else {
            throw ServiceError.invalidConfiguration(
                "A migration directory was not synchronized after ownership adoption."
            )
        }
    }

    /// The root is already canonical, sealed, mode 0700, ACL-free, and fully
    /// synchronized. Changing its owner is therefore the sole exposure step.
    /// A successful `fchown` must be followed immediately by return: once the
    /// client can traverse the root, no fallible validation or mutation may
    /// pretend the tree is still helper-private.
    private nonisolated static func exposeMigrationRoot(
        _ descriptor: Int32,
        context: RunnerClientContext
    ) throws {
        guard fchown(
            descriptor,
            uid_t(context.userIdentifier),
            gid_t(context.primaryGroupIdentifier)
        ) == 0 else {
            throw ServiceError.invalidConfiguration(
                "The sealed migration root could not be exposed to the target account."
            )
        }
    }

    private nonisolated static func validateHelperOwnedMigrationRoot(
        _ descriptor: Int32
    ) throws {
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == geteuid(),
              metadata.st_gid == getegid(),
              metadata.st_nlink >= 1,
              metadata.st_mode & mode_t(0o7777) == mode_t(0o700) else {
            throw ServiceError.invalidConfiguration(
                "The unpublished migration root lost helper-only authority."
            )
        }
        try RunnerSecureFilesystem.validateNoExtendedACL(
            descriptor,
            role: "helper-owned unpublished migration root"
        )
        try validateNoMigrationExtendedAttributes(descriptor)
    }

    private nonisolated static func migrationPreExposureAuthority(
        _ descriptor: Int32,
        clientUserIdentifier: UInt32,
        clientGroupIdentifier: UInt32
    ) throws -> DataRootMigrationPreExposureAuthority {
        try validateHelperOwnedMigrationRoot(descriptor)
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0 else {
            throw ServiceError.invalidConfiguration(
                "The unpublished migration root authority could not be inspected."
            )
        }
        let permissions = UInt32(metadata.st_mode & mode_t(0o777))
        let effectiveBits: UInt32
        if uid_t(clientUserIdentifier) == metadata.st_uid {
            effectiveBits = (permissions >> 6) & 0o7
        } else if gid_t(clientGroupIdentifier) == metadata.st_gid {
            effectiveBits = (permissions >> 3) & 0o7
        } else {
            effectiveBits = permissions & 0o7
        }
        let canTraverse = effectiveBits & 0o1 != 0
        return .init(
            helperUserIdentifier: UInt32(metadata.st_uid),
            helperGroupIdentifier: UInt32(metadata.st_gid),
            clientUserIdentifier: clientUserIdentifier,
            clientGroupIdentifier: clientGroupIdentifier,
            permissions: permissions,
            clientCanTraverse: canTraverse,
            clientCanMutate: canTraverse && effectiveBits & 0o2 != 0
        )
    }

    private nonisolated static func validatePublishedMigrationContents(
        rootDirectory: DataRootMigrationDirectoryEntry,
        stateDirectory: DataRootMigrationDirectoryEntry,
        libraryDirectory: DataRootMigrationDirectoryEntry,
        createdFiles: [DataRootMigrationCreatedEntry],
        databaseReceipts: [DataRootMigrationDatabaseReceipt],
        markerData: Data,
        context: RunnerClientContext
    ) throws {
        try validateHelperOwnedMigrationRoot(rootDirectory.descriptor)
        try validateMigrationDirectoryBinding(
            childDescriptor: stateDirectory.descriptor,
            named: "State",
            in: rootDirectory.descriptor
        )
        try validateMigrationDirectoryBinding(
            childDescriptor: libraryDirectory.descriptor,
            named: "Library",
            in: rootDirectory.descriptor
        )
        try RunnerSecureFilesystem.validateOwnedDirectoryDescriptor(
            stateDirectory.descriptor,
            userIdentifier: context.userIdentifier,
            groupIdentifier: context.primaryGroupIdentifier
        )
        try RunnerSecureFilesystem.validateOwnedDirectoryDescriptor(
            libraryDirectory.descriptor,
            userIdentifier: context.userIdentifier,
            groupIdentifier: context.primaryGroupIdentifier
        )
        try validateNoMigrationExtendedAttributes(stateDirectory.descriptor)
        try validateNoMigrationExtendedAttributes(libraryDirectory.descriptor)

        guard try migrationDirectoryEntryNames(rootDirectory.descriptor)
                == ["Library", "State"] else {
            throw ServiceError.catalogCorrupt(
                "The published migration root contains unexpected residue."
            )
        }
        var expectedStateNames: Set<String> = ["data-root-migration.json"]
        var expectedLibraryNames: Set<String> = []
        let allowedDestinations: [String: String] = [
            "Library/catalog.sqlite3": "catalog.sqlite3",
            "State/management.sqlite3": "State/management.sqlite3",
            "State/service-events.sqlite3": "State/service-events.sqlite3",
        ]
        guard !databaseReceipts.isEmpty,
              Set(databaseReceipts.map(\.destinationDatabase)).count
                == databaseReceipts.count else {
            throw ServiceError.catalogCorrupt(
                "The published migration receipt has duplicate database authority."
            )
        }
        for receipt in databaseReceipts {
            guard allowedDestinations[receipt.destinationDatabase]
                    == receipt.sourceDatabase,
                  receipt.logicalSHA256.count == 64 else {
                throw ServiceError.catalogCorrupt(
                    "The published migration receipt names an unsupported database."
                )
            }
            let components = receipt.destinationDatabase.split(separator: "/")
            guard components.count == 2 else {
                throw ServiceError.catalogCorrupt(
                    "The published migration receipt has an invalid destination."
                )
            }
            let filename = String(components[1])
            let parentDescriptor: Int32
            if components[0] == "State" {
                expectedStateNames.insert(filename)
                parentDescriptor = stateDirectory.descriptor
            } else {
                expectedLibraryNames.insert(filename)
                parentDescriptor = libraryDirectory.descriptor
            }
            let binding = try requireTrackedMigrationFile(
                named: filename,
                in: parentDescriptor,
                entries: createdFiles
            )
            let descriptor = try openTrackedMigrationFile(
                named: filename,
                in: parentDescriptor,
                binding: binding
            )
            defer { Darwin.close(descriptor) }
            try validatePublishedMigrationFile(
                descriptor,
                context: context
            )
            guard try sha256Digest(ofDescriptor: descriptor)
                    == receipt.logicalSHA256 else {
                throw ServiceError.catalogCorrupt(
                    "A published migration database no longer matches its receipt."
                )
            }
        }
        guard try migrationDirectoryEntryNames(stateDirectory.descriptor)
                == expectedStateNames,
              try migrationDirectoryEntryNames(libraryDirectory.descriptor)
                == expectedLibraryNames,
              createdFiles.count == databaseReceipts.count + 1 else {
            throw ServiceError.catalogCorrupt(
                "The published migration tree contains unreceipted files."
            )
        }

        let markerName = "data-root-migration.json"
        let markerBinding = try requireTrackedMigrationFile(
            named: markerName,
            in: stateDirectory.descriptor,
            entries: createdFiles
        )
        let markerDescriptor = try openTrackedMigrationFile(
            named: markerName,
            in: stateDirectory.descriptor,
            binding: markerBinding
        )
        defer { Darwin.close(markerDescriptor) }
        try validatePublishedMigrationFile(markerDescriptor, context: context)
        guard try readMigrationBytes(
            from: markerDescriptor,
            maximumByteCount: 1 << 20
        ) == markerData else {
            throw ServiceError.catalogCorrupt(
                "The published migration receipt changed before final exposure."
            )
        }
    }

    private nonisolated static func validatePublishedMigrationFile(
        _ descriptor: Int32,
        context: RunnerClientContext
    ) throws {
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == uid_t(context.userIdentifier),
              metadata.st_gid == gid_t(context.primaryGroupIdentifier),
              metadata.st_nlink == 1,
              metadata.st_mode & mode_t(0o7777) == mode_t(0o600) else {
            throw ServiceError.catalogCorrupt(
                "A published migration file lost its ownership authority."
            )
        }
        try RunnerSecureFilesystem.validateNoExtendedACL(
            descriptor,
            role: "published migration file"
        )
        try validateNoMigrationExtendedAttributes(descriptor)
    }

    private nonisolated static func readMigrationBytes(
        from descriptor: Int32,
        maximumByteCount: Int
    ) throws -> Data {
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_size >= 0,
              metadata.st_size <= off_t(maximumByteCount),
              lseek(descriptor, 0, SEEK_SET) == 0 else {
            throw ServiceError.catalogCorrupt(
                "The migration receipt exceeds its trusted size bound."
            )
        }
        var result = Data()
        result.reserveCapacity(Int(metadata.st_size))
        var buffer = [UInt8](repeating: 0, count: 16 * 1_024)
        while true {
            let count = buffer.withUnsafeMutableBytes {
                Darwin.read(descriptor, $0.baseAddress, $0.count)
            }
            if count == 0 { break }
            guard count > 0 else {
                if errno == EINTR { continue }
                throw ServiceError.catalogCorrupt(
                    "The migration receipt could not be read completely."
                )
            }
            result.append(contentsOf: buffer.prefix(count))
        }
        guard result.count == Int(metadata.st_size) else {
            throw ServiceError.catalogCorrupt(
                "The migration receipt changed while it was read."
            )
        }
        return result
    }

    /// Pathname-based SQLite APIs are confined to the fixed root-helper state
    /// tree. Production callers cannot choose this path: prepareStateRoot()
    /// descriptor-walks every absolute ancestor with O_NOFOLLOW, requires root
    /// ownership and non-writable modes, and seals the final Runner leaf 0700.
    /// The override is internal test authority only and must satisfy the same
    /// process-owned, no-follow, exact-0700 contract.
    private nonisolated static func openMigrationPrivateRoot(
        testOverride: URL?
    ) throws -> (url: URL, descriptor: Int32) {
        let rootURL: URL
        if let testOverride {
            rootURL = testOverride.standardizedFileURL
        } else {
            guard geteuid() == 0 else {
                throw ServiceError.invalidConfiguration(
                    "The production migration workspace requires the root helper."
                )
            }
            rootURL = try RunnerPrivilegedFilesystem.prepareStateRoot()
        }
        guard rootURL.isFileURL,
              rootURL.path.hasPrefix("/"),
              testOverride != nil
                || rootURL == RunnerPrivilegedFilesystem.stateRoot else {
            throw ServiceError.invalidConfiguration(
                "The helper-private migration root is not the fixed absolute authority."
            )
        }
        let descriptor = try RunnerSecureFilesystem.openProcessOwnedDirectory(
            at: rootURL
        )
        do {
            try RunnerSecureFilesystem.validateOwnedDirectoryDescriptor(
                descriptor,
                userIdentifier: UInt32(geteuid()),
                groupIdentifier: UInt32(getegid()),
                permissions: mode_t(0o700)
            )
            try validateNoMigrationExtendedAttributes(descriptor)
            return (rootURL, descriptor)
        } catch {
            Darwin.close(descriptor)
            throw error
        }
    }

    private nonisolated static func validateMigrationPrivateWorkspacePath(
        _ workspaceURL: URL,
        descriptor expectedDescriptor: Int32
    ) throws {
        let rebound = try RunnerSecureFilesystem.openProcessOwnedDirectory(
            at: workspaceURL
        )
        defer { Darwin.close(rebound) }
        try requireMatchingMigrationDirectoryDescriptors(
            expectedDescriptor,
            rebound,
            failure: "The helper-private migration workspace path changed during SQLite processing."
        )
        try RunnerSecureFilesystem.validateOwnedDirectoryDescriptor(
            rebound,
            userIdentifier: UInt32(geteuid()),
            groupIdentifier: UInt32(getegid()),
            permissions: mode_t(0o700)
        )
        try validateNoMigrationExtendedAttributes(rebound)
    }

    /// A terminated helper may leave only a sealed `.migration-<UUID>`
    /// directory beneath its fixed state root. The next migration validates
    /// and removes those root-private workspaces before creating a new one;
    /// unrelated Runner state is never inspected or deleted.
    private nonisolated static func removeStalePrivateMigrationWorkspaces(
        in rootDescriptor: Int32
    ) throws {
        let prefix = ".migration-"
        for name in try migrationDirectoryEntryNames(rootDescriptor)
            where name.hasPrefix(prefix) {
            let identifier = String(name.dropFirst(prefix.count))
            guard UUID(uuidString: identifier) != nil else {
                throw ServiceError.invalidConfiguration(
                    "The helper-private migration root contains an invalid workspace name."
                )
            }
            let descriptor = Darwin.openat(
                rootDescriptor,
                name,
                O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
            )
            guard descriptor >= 0 else {
                throw ServiceError.invalidConfiguration(
                    "A stale helper-private migration workspace could not be opened safely."
                )
            }
            var metadata = stat()
            do {
                try RunnerSecureFilesystem.validateOwnedDirectoryDescriptor(
                    descriptor,
                    userIdentifier: UInt32(geteuid()),
                    groupIdentifier: UInt32(getegid()),
                    permissions: mode_t(0o700)
                )
                try validateNoMigrationExtendedAttributes(descriptor)
                guard fstat(descriptor, &metadata) == 0 else {
                    throw ServiceError.invalidConfiguration(
                        "A stale helper-private migration workspace could not be inspected."
                    )
                }
                try removePrivateMigrationWorkspace(
                    .init(
                        parentDescriptor: rootDescriptor,
                        name: name,
                        descriptor: descriptor,
                        binding: DataRootMigrationObjectIdentity(metadata).binding
                    ),
                    from: rootDescriptor
                )
            } catch {
                Darwin.close(descriptor)
                throw error
            }
            Darwin.close(descriptor)
        }
    }

    private nonisolated static func removePrivateMigrationWorkspace(
        _ workspace: DataRootMigrationDirectoryEntry,
        from rootDescriptor: Int32
    ) throws {
        guard workspace.parentDescriptor == rootDescriptor else {
            throw ServiceError.invalidConfiguration(
                "The helper-private migration workspace has an invalid parent authority."
            )
        }
        try validateMigrationDirectoryBinding(
            childDescriptor: workspace.descriptor,
            named: workspace.name,
            in: rootDescriptor
        )
        for name in try migrationDirectoryEntryNames(workspace.descriptor) {
            var pathMetadata = stat()
            guard fstatat(
                workspace.descriptor,
                name,
                &pathMetadata,
                AT_SYMLINK_NOFOLLOW
            ) == 0,
            pathMetadata.st_mode & S_IFMT == S_IFREG,
            pathMetadata.st_uid == geteuid(),
            pathMetadata.st_gid == getegid(),
            pathMetadata.st_nlink == 1,
            pathMetadata.st_mode & mode_t(0o7777) == mode_t(0o600) else {
                throw ServiceError.invalidConfiguration(
                    "A helper-private migration workspace contains an unsafe crash artifact."
                )
            }
            let descriptor = Darwin.openat(
                workspace.descriptor,
                name,
                O_RDONLY | O_CLOEXEC | O_NOFOLLOW
            )
            guard descriptor >= 0 else {
                throw ServiceError.invalidConfiguration(
                    "A helper-private migration crash artifact could not be opened safely."
                )
            }
            do {
                var descriptorMetadata = stat()
                guard fstat(descriptor, &descriptorMetadata) == 0,
                      DataRootMigrationObjectIdentity(descriptorMetadata).binding
                        == DataRootMigrationObjectIdentity(pathMetadata).binding else {
                    throw ServiceError.invalidConfiguration(
                        "A helper-private migration crash artifact changed during cleanup."
                    )
                }
                try RunnerSecureFilesystem.validateNoExtendedACL(
                    descriptor,
                    role: "helper-private migration crash artifact"
                )
                try validateNoMigrationExtendedAttributes(descriptor)
            } catch {
                Darwin.close(descriptor)
                throw error
            }
            Darwin.close(descriptor)
            guard Darwin.unlinkat(workspace.descriptor, name, 0) == 0 else {
                throw ServiceError.invalidConfiguration(
                    "A helper-private migration crash artifact could not be removed."
                )
            }
        }
        guard fsync(workspace.descriptor) == 0 else {
            throw ServiceError.invalidConfiguration(
                "The helper-private migration workspace cleanup was not synchronized."
            )
        }
        try validateMigrationDirectoryBinding(
            childDescriptor: workspace.descriptor,
            named: workspace.name,
            in: rootDescriptor
        )
        guard Darwin.unlinkat(rootDescriptor, workspace.name, AT_REMOVEDIR) == 0,
              fsync(rootDescriptor) == 0 else {
            throw ServiceError.invalidConfiguration(
                "The helper-private migration workspace could not be removed durably."
            )
        }
    }

    private nonisolated static func refreshTrackedMigrationFiles(
        names: Set<String>,
        in parentDescriptor: Int32,
        entries: inout [DataRootMigrationCreatedEntry]
    ) throws {
        for name in names.sorted() {
            var metadata = stat()
            errno = 0
            let status = fstatat(
                parentDescriptor,
                name,
                &metadata,
                AT_SYMLINK_NOFOLLOW
            )
            if status != 0 {
                guard errno == ENOENT else {
                    throw ServiceError.invalidConfiguration(
                        "A private SQLite staging entry could not be inspected."
                    )
                }
                entries.removeAll {
                    $0.parentDescriptor == parentDescriptor && $0.name == name
                }
                continue
            }
            guard metadata.st_mode & S_IFMT == S_IFREG,
                  metadata.st_uid == geteuid(),
                  metadata.st_nlink == 1,
                  metadata.st_mode & mode_t(0o022) == 0 else {
                throw ServiceError.invalidConfiguration(
                    "A private SQLite staging entry changed to an unsafe object."
                )
            }
            entries.removeAll {
                $0.parentDescriptor == parentDescriptor && $0.name == name
            }
            entries.append(.init(
                parentDescriptor: parentDescriptor,
                name: name,
                binding: DataRootMigrationObjectIdentity(metadata).binding
            ))
        }
    }

    private nonisolated static func requireTrackedMigrationFile(
        named name: String,
        in parentDescriptor: Int32,
        entries: [DataRootMigrationCreatedEntry]
    ) throws -> DataRootMigrationEntryBinding {
        guard let expected = entries.first(where: {
            $0.parentDescriptor == parentDescriptor && $0.name == name
        }) else {
            throw ServiceError.invalidConfiguration(
                "A required private migration file is no longer tracked."
            )
        }
        var metadata = stat()
        guard fstatat(
            parentDescriptor,
            name,
            &metadata,
            AT_SYMLINK_NOFOLLOW
        ) == 0,
        metadata.st_mode & S_IFMT == S_IFREG,
        DataRootMigrationObjectIdentity(metadata).binding == expected.binding else {
            throw ServiceError.invalidConfiguration(
                "A required private migration file changed before publication."
            )
        }
        return expected.binding
    }

    private nonisolated static func openTrackedMigrationFile(
        named name: String,
        in parentDescriptor: Int32,
        binding: DataRootMigrationEntryBinding
    ) throws -> Int32 {
        let descriptor = Darwin.openat(
            parentDescriptor,
            name,
            O_RDWR | O_CLOEXEC | O_NOFOLLOW
        )
        guard descriptor >= 0 else {
            throw ServiceError.invalidConfiguration(
                "A tracked migration file could not be reopened safely."
            )
        }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_nlink == 1,
              DataRootMigrationObjectIdentity(metadata).binding == binding else {
            Darwin.close(descriptor)
            throw ServiceError.invalidConfiguration(
                "A tracked migration file changed before it was reopened."
            )
        }
        return descriptor
    }

    private nonisolated static func removeTrackedMigrationFileIfPresent(
        named name: String,
        in parentDescriptor: Int32,
        entries: inout [DataRootMigrationCreatedEntry]
    ) throws {
        var metadata = stat()
        errno = 0
        guard fstatat(
            parentDescriptor,
            name,
            &metadata,
            AT_SYMLINK_NOFOLLOW
        ) == 0 else {
            guard errno == ENOENT else {
                throw ServiceError.invalidConfiguration(
                    "A tracked migration file could not be inspected for removal."
                )
            }
            entries.removeAll {
                $0.parentDescriptor == parentDescriptor && $0.name == name
            }
            return
        }
        guard let expected = entries.first(where: {
            $0.parentDescriptor == parentDescriptor && $0.name == name
        }),
        metadata.st_mode & S_IFMT == S_IFREG,
        DataRootMigrationObjectIdentity(metadata).binding == expected.binding else {
            throw ServiceError.invalidConfiguration(
                "A migration rollback refused to remove an untracked or replaced entry."
            )
        }
        guard Darwin.unlinkat(parentDescriptor, name, 0) == 0 else {
            throw ServiceError.invalidConfiguration(
                "A tracked migration file could not be removed."
            )
        }
        entries.removeAll {
            $0.parentDescriptor == parentDescriptor && $0.name == name
        }
    }

    private nonisolated static func removeMigrationDirectoryEntry(
        _ directory: DataRootMigrationDirectoryEntry,
        entries: inout [DataRootMigrationCreatedEntry]
    ) throws {
        guard !entries.contains(where: {
            $0.parentDescriptor == directory.descriptor
        }) else {
            throw ServiceError.invalidConfiguration(
                "A migration staging directory still contains tracked files."
            )
        }
        try validateMigrationDirectoryBinding(
            childDescriptor: directory.descriptor,
            named: directory.name,
            in: directory.parentDescriptor
        )
        guard Darwin.unlinkat(
            directory.parentDescriptor,
            directory.name,
            AT_REMOVEDIR
        ) == 0,
        fsync(directory.parentDescriptor) == 0 else {
            throw ServiceError.invalidConfiguration(
                "An empty migration staging directory could not be removed durably."
            )
        }
    }

    private nonisolated static func rollbackMigrationStaging(
        parentDescriptor: Int32,
        rootDirectory: DataRootMigrationDirectoryEntry?,
        stateDirectory: DataRootMigrationDirectoryEntry?,
        libraryDirectory: DataRootMigrationDirectoryEntry?,
        publishedName: String,
        createdFiles: inout [DataRootMigrationCreatedEntry]
    ) -> [String] {
        guard let rootDirectory else { return [] }
        var failures: [String] = []
        do {
            try validateMigrationDirectoryBinding(
                childDescriptor: rootDirectory.descriptor,
                named: publishedName,
                in: parentDescriptor
            )
        } catch {
            return ["the exact staging-root binding could not be proven"]
        }

        let rollbackEntries = Array(createdFiles.reversed())
        for entry in rollbackEntries {
            do {
                try removeTrackedMigrationFileIfPresent(
                    named: entry.name,
                    in: entry.parentDescriptor,
                    entries: &createdFiles
                )
            } catch {
                failures.append("tracked file \(entry.name) could not be removed")
            }
        }
        for directory in [libraryDirectory, stateDirectory].compactMap({ $0 }) {
            do {
                try removeMigrationDirectoryDuringRollback(directory)
            } catch {
                failures.append("directory \(directory.name) could not be removed")
            }
        }
        do {
            try removeMigrationDirectoryDuringRollback(.init(
                parentDescriptor: parentDescriptor,
                name: publishedName,
                descriptor: rootDirectory.descriptor,
                binding: rootDirectory.binding
            ))
        } catch {
            failures.append("the migration staging root could not be removed")
        }
        if fsync(parentDescriptor) != 0 {
            failures.append("the rollback parent directory could not be synchronized")
        }
        return failures
    }

    private nonisolated static func removeMigrationDirectoryDuringRollback(
        _ directory: DataRootMigrationDirectoryEntry
    ) throws {
        var metadata = stat()
        errno = 0
        guard fstatat(
            directory.parentDescriptor,
            directory.name,
            &metadata,
            AT_SYMLINK_NOFOLLOW
        ) == 0 else {
            guard errno == ENOENT else {
                throw ServiceError.invalidConfiguration(
                    "A migration rollback directory could not be inspected."
                )
            }
            return
        }
        guard metadata.st_mode & S_IFMT == S_IFDIR,
              DataRootMigrationObjectIdentity(metadata).binding == directory.binding,
              Darwin.unlinkat(
                  directory.parentDescriptor,
                  directory.name,
                  AT_REMOVEDIR
              ) == 0 else {
            throw ServiceError.invalidConfiguration(
                "A migration rollback directory was replaced or was not empty."
            )
        }
    }

    private nonisolated static func sha256Digest(
        ofDescriptor descriptor: Int32
    ) throws -> String {
        guard lseek(descriptor, 0, SEEK_SET) == 0 else {
            throw ServiceError.invalidConfiguration(
                "A normalized migration database could not be positioned for hashing."
            )
        }
        var context = CC_SHA256_CTX()
        CC_SHA256_Init(&context)
        var buffer = [UInt8](repeating: 0, count: 1 << 20)
        while true {
            let count = buffer.withUnsafeMutableBytes {
                Darwin.read(descriptor, $0.baseAddress, $0.count)
            }
            if count == 0 { break }
            guard count > 0 else {
                if errno == EINTR { continue }
                throw ServiceError.invalidConfiguration(
                    "A normalized migration database could not be hashed completely."
                )
            }
            buffer.withUnsafeBytes {
                _ = CC_SHA256_Update(&context, $0.baseAddress, CC_LONG(count))
            }
        }
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        CC_SHA256_Final(&digest, &context)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private nonisolated static func migrationSQLiteAuthorityAuxiliaryNames(
        sourceDatabase: String,
        authorityBaseName: String,
        userVersion: Int32
    ) -> Set<String> {
        guard sourceDatabase == "catalog.sqlite3",
              userVersion > 0,
              userVersion < CatalogStore.databaseSchemaVersion else {
            return []
        }
        let backupName = "\(authorityBaseName).pre-migration-v\(userVersion)-to-v\(CatalogStore.databaseSchemaVersion)"
        return [
            backupName,
            backupName + "-wal",
            backupName + "-shm",
            backupName + "-journal",
        ]
    }

    private nonisolated static func validateMigrationSQLiteAuthority(
        sourceDatabase: String,
        databaseURL: URL,
        expectedUserVersion: Int32
    ) async throws {
        switch sourceDatabase {
        case "catalog.sqlite3":
            try await CatalogStore(catalogURL: databaseURL)
                .validateDataRootMigrationAuthority(
                    expectedUserVersion: expectedUserVersion
                )
        case "State/management.sqlite3":
            try await ManagementPolicyStore(databaseURL: databaseURL)
                .validateDataRootMigrationAuthority(
                    expectedUserVersion: expectedUserVersion
                )
        case "State/service-events.sqlite3":
            try await ServiceEventJournal(databaseURL: databaseURL)
                .validateDataRootMigrationAuthority(
                    expectedUserVersion: expectedUserVersion
                )
        default:
            throw ServiceError.invalidConfiguration(
                "A data-root migration database has no fixed schema authority."
            )
        }
    }

    private nonisolated static func copyPrivateMigrationFile(
        from sourceDescriptor: Int32,
        to destinationDescriptor: Int32
    ) throws {
        guard lseek(sourceDescriptor, 0, SEEK_SET) == 0,
              lseek(destinationDescriptor, 0, SEEK_SET) == 0,
              ftruncate(destinationDescriptor, 0) == 0 else {
            throw ServiceError.invalidConfiguration(
                "The private migration schema-authority copy could not be positioned."
            )
        }
        var buffer = [UInt8](repeating: 0, count: 1 << 20)
        while true {
            let count = buffer.withUnsafeMutableBytes { bytes in
                Darwin.read(sourceDescriptor, bytes.baseAddress, bytes.count)
            }
            if count == 0 { break }
            guard count > 0 else {
                if errno == EINTR { continue }
                throw ServiceError.invalidConfiguration(
                    "The normalized migration candidate could not be cloned for schema authority."
                )
            }
            var written = 0
            while written < count {
                let result = buffer.withUnsafeBytes { bytes in
                    Darwin.write(
                        destinationDescriptor,
                        bytes.baseAddress!.advanced(by: written),
                        count - written
                    )
                }
                guard result > 0 else {
                    if result < 0, errno == EINTR { continue }
                    throw ServiceError.invalidConfiguration(
                        "The private migration schema-authority copy could not be completed."
                    )
                }
                written += result
            }
        }
        guard fsync(destinationDescriptor) == 0 else {
            throw ServiceError.invalidConfiguration(
                "The private migration schema-authority copy was not synchronized."
            )
        }
    }

    private nonisolated static func normalizeMigrationSQLiteDatabase(
        sourcePath: String,
        destinationPath: String
    ) throws -> DataRootMigrationSQLiteResult {
        var sourceDatabase: OpaquePointer?
        let sourceStatus = sqlite3_open_v2(
            sourcePath,
            &sourceDatabase,
            SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX,
            nil
        )
        guard sourceStatus == SQLITE_OK, let sourceDatabase else {
            let message = sourceDatabase.map {
                String(cString: sqlite3_errmsg($0))
            } ?? "SQLite could not open the quiescent snapshot."
            if let sourceDatabase { sqlite3_close_v2(sourceDatabase) }
            throw ServiceError.catalogCorrupt(
                "The legacy SQLite snapshot could not be opened: \(message)"
            )
        }
        var sourceNeedsClose = true
        defer {
            if sourceNeedsClose { sqlite3_close_v2(sourceDatabase) }
        }
        sqlite3_extended_result_codes(sourceDatabase, 1)
        sqlite3_busy_timeout(sourceDatabase, 0)
        try verifyMigrationSQLiteIntegrity(sourceDatabase, role: "legacy snapshot")
        let sourceUserVersion = try migrationSQLiteUserVersion(sourceDatabase)

        var destinationDatabase: OpaquePointer?
        let destinationStatus = sqlite3_open_v2(
            destinationPath,
            &destinationDatabase,
            SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX,
            nil
        )
        guard destinationStatus == SQLITE_OK, let destinationDatabase else {
            let message = destinationDatabase.map {
                String(cString: sqlite3_errmsg($0))
            } ?? "SQLite could not open the normalized destination."
            if let destinationDatabase { sqlite3_close_v2(destinationDatabase) }
            throw ServiceError.catalogCorrupt(
                "The normalized migration database could not be opened: \(message)"
            )
        }
        var destinationNeedsClose = true
        defer {
            if destinationNeedsClose { sqlite3_close_v2(destinationDatabase) }
        }
        sqlite3_extended_result_codes(destinationDatabase, 1)
        sqlite3_busy_timeout(destinationDatabase, 0)

        guard let backup = sqlite3_backup_init(
            destinationDatabase,
            "main",
            sourceDatabase,
            "main"
        ) else {
            throw ServiceError.catalogCorrupt(
                "SQLite could not initialize the stable migration backup: "
                    + String(cString: sqlite3_errmsg(destinationDatabase))
            )
        }
        var backupStatus = SQLITE_OK
        while backupStatus == SQLITE_OK {
            if Task<Never, Never>.isCancelled {
                _ = sqlite3_backup_finish(backup)
                throw CancellationError()
            }
            backupStatus = sqlite3_backup_step(backup, 256)
        }
        let backupMessage = String(cString: sqlite3_errmsg(destinationDatabase))
        let finishStatus = sqlite3_backup_finish(backup)
        guard backupStatus == SQLITE_DONE, finishStatus == SQLITE_OK else {
            throw ServiceError.catalogCorrupt(
                "SQLite could not complete the stable migration backup: \(backupMessage)"
            )
        }
        try setMigrationSQLiteDeleteJournalMode(destinationDatabase)
        guard sqlite3_db_cacheflush(destinationDatabase) == SQLITE_OK else {
            throw ServiceError.catalogCorrupt(
                "SQLite could not flush the normalized migration database."
            )
        }
        try verifyMigrationSQLiteIntegrity(
            destinationDatabase,
            role: "normalized destination"
        )
        guard try migrationSQLiteUserVersion(destinationDatabase) == sourceUserVersion else {
            throw ServiceError.catalogCorrupt(
                "The normalized migration database changed SQLite user_version."
            )
        }

        let destinationCloseStatus = sqlite3_close_v2(destinationDatabase)
        destinationNeedsClose = false
        let sourceCloseStatus = sqlite3_close_v2(sourceDatabase)
        sourceNeedsClose = false
        guard destinationCloseStatus == SQLITE_OK,
              sourceCloseStatus == SQLITE_OK else {
            throw ServiceError.catalogCorrupt(
                "SQLite could not close the normalized migration snapshot cleanly."
            )
        }
        return .init(userVersion: sourceUserVersion)
    }

    private nonisolated static func verifyMigrationSQLiteIntegrity(
        _ database: OpaquePointer,
        role: String
    ) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "PRAGMA integrity_check",
            -1,
            &statement,
            nil
        ) == SQLITE_OK,
        let statement else {
            throw ServiceError.catalogCorrupt(
                "SQLite could not prepare integrity_check for the \(role)."
            )
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW,
              let text = sqlite3_column_text(statement, 0),
              String(cString: text) == "ok",
              sqlite3_step(statement) == SQLITE_DONE else {
            throw ServiceError.catalogCorrupt(
                "The \(role) failed SQLite integrity_check."
            )
        }
    }

    private nonisolated static func migrationSQLiteUserVersion(
        _ database: OpaquePointer
    ) throws -> Int32 {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "PRAGMA user_version",
            -1,
            &statement,
            nil
        ) == SQLITE_OK,
        let statement else {
            throw ServiceError.catalogCorrupt(
                "SQLite could not inspect migration user_version."
            )
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else {
            throw ServiceError.catalogCorrupt(
                "The migration database has no SQLite user_version."
            )
        }
        let version = sqlite3_column_int(statement, 0)
        guard version >= 0, sqlite3_step(statement) == SQLITE_DONE else {
            throw ServiceError.catalogCorrupt(
                "The migration database has an invalid SQLite user_version."
            )
        }
        return version
    }

    private nonisolated static func setMigrationSQLiteDeleteJournalMode(
        _ database: OpaquePointer
    ) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database,
            "PRAGMA journal_mode = DELETE",
            -1,
            &statement,
            nil
        ) == SQLITE_OK,
        let statement else {
            throw ServiceError.catalogCorrupt(
                "SQLite could not prepare normalized journal mode."
            )
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW,
              let text = sqlite3_column_text(statement, 0),
              String(cString: text).lowercased() == "delete",
              sqlite3_step(statement) == SQLITE_DONE else {
            throw ServiceError.catalogCorrupt(
                "The normalized migration database retained WAL journal mode."
            )
        }
    }

    private nonisolated static func migrationExtendedACLSHA256(
        _ descriptor: Int32
    ) throws -> String? {
        errno = 0
        guard let accessControlList = acl_get_fd_np(
            descriptor,
            ACL_TYPE_EXTENDED
        ) else {
            guard errno == ENOENT || errno == ENOTSUP else {
                throw ServiceError.invalidConfiguration(
                    "A legacy source ACL could not be read for provenance."
                )
            }
            return nil
        }
        defer { _ = acl_free(UnsafeMutableRawPointer(accessControlList)) }
        var length: ssize_t = 0
        guard let text = acl_to_text(accessControlList, &length), length >= 0 else {
            throw ServiceError.invalidConfiguration(
                "A legacy source ACL could not be serialized for provenance."
            )
        }
        defer { _ = acl_free(UnsafeMutableRawPointer(text)) }
        return sha256Digest(of: Data(bytes: text, count: Int(length)))
    }

    private nonisolated static func migrationExtendedAttributes(
        _ descriptor: Int32
    ) throws -> [DataRootMigrationExtendedAttribute] {
        let names = try migrationExtendedAttributeNames(descriptor)
        var receipts: [DataRootMigrationExtendedAttribute] = []
        var totalBytes = 0
        for name in names {
            errno = 0
            let byteCount = fgetxattr(descriptor, name, nil, 0, 0, 0)
            guard byteCount >= 0 else {
                throw ServiceError.invalidConfiguration(
                    "A legacy source extended attribute could not be sized."
                )
            }
            guard byteCount <= 1_048_576,
                  totalBytes + Int(byteCount) <= 4_194_304 else {
                throw ServiceError.invalidConfiguration(
                    "Legacy source extended-attribute provenance exceeds the bounded migration limit."
                )
            }
            var value = [UInt8](repeating: 0, count: Int(byteCount))
            let readCount = value.withUnsafeMutableBytes { bytes in
                fgetxattr(
                    descriptor,
                    name,
                    bytes.baseAddress,
                    bytes.count,
                    0,
                    0
                )
            }
            guard readCount == byteCount else {
                throw ServiceError.invalidConfiguration(
                    "A legacy source extended attribute changed during provenance capture."
                )
            }
            totalBytes += value.count
            receipts.append(.init(
                name: name,
                byteCount: value.count,
                sha256: sha256Digest(of: Data(value))
            ))
        }
        return receipts
    }

    private nonisolated static func migrationExtendedAttributeNames(
        _ descriptor: Int32
    ) throws -> [String] {
        errno = 0
        let byteCount = flistxattr(descriptor, nil, 0, 0)
        guard byteCount >= 0 else {
            if errno == ENOTSUP { return [] }
            throw ServiceError.invalidConfiguration(
                "Extended attributes could not be enumerated for migration."
            )
        }
        guard byteCount <= 65_536 else {
            throw ServiceError.invalidConfiguration(
                "The migration extended-attribute name list exceeds its bounded limit."
            )
        }
        if byteCount == 0 { return [] }
        var bytes = [CChar](repeating: 0, count: Int(byteCount))
        let loaded = bytes.withUnsafeMutableBufferPointer { buffer in
            flistxattr(descriptor, buffer.baseAddress, buffer.count, 0)
        }
        guard loaded == byteCount else {
            throw ServiceError.invalidConfiguration(
                "Extended attributes changed during migration enumeration."
            )
        }
        var names: [String] = []
        var start = 0
        for index in bytes.indices where bytes[index] == 0 {
            let rawName = bytes[start..<index].map { UInt8(bitPattern: $0) }
            guard !rawName.isEmpty,
                  let name = String(data: Data(rawName), encoding: .utf8) else {
                throw ServiceError.invalidConfiguration(
                    "A migration extended-attribute name is malformed."
                )
            }
            names.append(name)
            start = index + 1
        }
        guard start == bytes.endIndex,
              names.count == Set(names).count else {
            throw ServiceError.invalidConfiguration(
                "The migration extended-attribute name list is malformed."
            )
        }
        return names.sorted()
    }

    private nonisolated static func stripMigrationExtendedAttributes(
        _ descriptor: Int32
    ) throws {
        for name in try migrationExtendedAttributeNames(descriptor)
            where name != "com.apple.provenance" {
            guard fremovexattr(descriptor, name, 0) == 0 else {
                throw ServiceError.invalidConfiguration(
                    "A migration target extended attribute could not be stripped."
                )
            }
        }
        try validateNoMigrationExtendedAttributes(descriptor)
    }

    private nonisolated static func validateNoMigrationExtendedAttributes(
        _ descriptor: Int32
    ) throws {
        let names = try migrationExtendedAttributeNames(descriptor)
        guard names.allSatisfy({ $0 == "com.apple.provenance" }) else {
            throw ServiceError.invalidConfiguration(
                "A migration target retained non-system extended attributes: "
                    + names.joined(separator: ", ")
            )
        }
    }

    private nonisolated static func sha256Digest(of data: Data) -> String {
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        data.withUnsafeBytes { bytes in
            _ = CC_SHA256(
                bytes.baseAddress,
                CC_LONG(bytes.count),
                &digest
            )
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private nonisolated static func sha256Digest(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var context = CC_SHA256_CTX()
        CC_SHA256_Init(&context)
        while true {
            let chunk = (try? handle.read(upToCount: 1 << 20)) ?? nil
            guard let chunk, !chunk.isEmpty else { break }
            chunk.withUnsafeBytes { buffer in
                _ = CC_SHA256_Update(&context, buffer.baseAddress, CC_LONG(buffer.count))
            }
        }
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        CC_SHA256_Final(&digest, &context)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public func importImage(
        _ request: DaemonXPCRequest,
        readOnlyFileHandle: FileHandle,
        client: DaemonXPCClientIdentity
    ) async -> DaemonXPCResponse {
        do {
            try request.validate()
        } catch {
            return .failure(for: request, error: Self.transportError(error))
        }
        let admission = await admit(request, client: client)
        let commandKey: CommandKey
        let fingerprint: CommandFingerprint
        switch admission {
        case .respond(let response): return response
        case .execute(let key, let admittedFingerprint):
            commandKey = key
            fingerprint = admittedFingerprint
        }
        await refreshExpiredSession()
        let response: DaemonXPCResponse
        var trackedJobID: UUID?
        do {
            try request.validate()
            guard case .importImage(let payload) = request.payload else {
                throw ServiceError.invalidConfiguration("The file-handle method requires an import-image payload.")
            }
            let authorization = try await ensureManagementPolicy().authorize(
                operationID: request.commandID,
                operation: .importImage,
                target: "import:\(payload.originalFilename)",
                client: client
            )
            try await acquireMutation(.importing, authorization: authorization, client: client)
            defer { releaseMutation() }
            try authorizeLibraryMutation(client)
            let jobID = request.commandID
            trackedJobID = jobID
            let initialJob = PXECore.ImportJob(
                id: jobID,
                sourceFilename: payload.originalFilename,
                startedAt: Date(),
                state: .running,
                phase: .validating
            )
            importJobs[jobID] = initialJob
            importJobOrder.append(jobID)
            trimImportJobs()
            revision &+= 1
            _ = await recordServiceEvent(.importJobChanged(initialJob), timestamp: initialJob.startedAt ?? Date())
            await recordRevisionChange()
            let library = try ensureManagedLibrary()
            let publicationRequired = try await publicationContext(for: library) != nil
            if publicationRequired {
                _ = try await reconcileLibraryOperationsIfRequired(library)
            }
            let image = try await library.importISO(
                fromReadOnlyFileHandle: readOnlyFileHandle,
                originalFilename: payload.originalFilename,
                options: ImportOptions(preferredDisplayName: payload.preferredDisplayName),
                operationID: jobID,
                publicationRequired: publicationRequired,
                progress: { [weak self] progress in
                    await self?.updateImportJob(jobID, progress: progress)
                }
            )
            if publicationRequired {
                _ = try await reconcileLibraryOperationsIfRequired(library)
            }
            let operation = await library.operationRecord(jobID)
            if var job = importJobs[jobID] {
                job.state = .succeeded
                job.phase = .complete
                job.progress = 1
                job.completedAt = Date()
                job.imageID = image.id
                job.message = operation?.stage == .complete
                    ? "Import complete"
                    : "Import committed; boot publication or cleanup remains pending and will be retried."
                importJobs[jobID] = job
                _ = await recordServiceEvent(.importJobChanged(job), timestamp: job.completedAt ?? Date())
            }
            await recordCatalogOperation(library: library, id: jobID)
            revision &+= 1
            await recordRevisionChange()
            response = .success(for: request, payload: .imageImported(try await snapshot()))
        } catch {
            if let trackedJobID, var job = importJobs[trackedJobID] {
                job.state = error is CancellationError ? .cancelled : .failed
                job.completedAt = Date()
                job.errorDescription = error.localizedDescription
                importJobs[trackedJobID] = job
                revision &+= 1
                _ = await recordServiceEvent(.importJobChanged(job), timestamp: job.completedAt ?? Date())
                if let library { await recordCatalogOperation(library: library, id: trackedJobID) }
                await recordRevisionChange()
            }
            response = .failure(for: request, error: Self.transportError(error))
        }
        finishCommand(response, key: commandKey, fingerprint: fingerprint)
        return response
    }

    public func prepareReferencedImage(
        _ request: DaemonXPCRequest,
        readOnlyFileHandle: FileHandle,
        client: DaemonXPCClientIdentity
    ) async -> DaemonXPCResponse {
        do {
            try request.validateCurrentSourceLeaseMutation()
        } catch {
            return .failure(for: request, error: Self.transportError(error))
        }
        let admission = await admit(request, client: client)
        let commandKey: CommandKey
        let fingerprint: CommandFingerprint
        switch admission {
        case .respond(let response): return response
        case .execute(let key, let admittedFingerprint):
            commandKey = key
            fingerprint = admittedFingerprint
        }
        await refreshExpiredSession()
        let response: DaemonXPCResponse
        var trackedJobID: UUID?
        var publicationLibrary: ManagedLibrary?
        var preloadedPublicationLeaseID: UUID?
        var publicationSessionHandedOff = false
        do {
            try request.validateCurrentSourceLeaseMutation()
            guard case .prepareReferencedImage(let payload) = request.payload else {
                throw ServiceError.invalidConfiguration(
                    "The file-handle method requires a referenced-image preparation payload."
                )
            }
            let authorization = try await ensureManagementPolicy().authorize(
                operationID: request.commandID,
                operation: .importImage,
                target: "prepare-referenced:\(payload.imageID.uuidString):\(payload.referencedLocationID.uuidString)",
                client: client
            )
            try await acquireMutation(.importing, authorization: authorization, client: client)
            defer { releaseMutation() }
            try authorizeLibraryMutation(client)
            guard let library = try existingManagedLibrary() else {
                throw ServiceError.invalidConfiguration("The managed library does not exist.")
            }
            publicationLibrary = library

            let jobID = request.commandID
            trackedJobID = jobID
            let initialJob = PXECore.ImportJob(
                id: jobID,
                sourceFilename: "Referenced ISO \(payload.imageID.uuidString.prefix(8))",
                startedAt: Date(),
                state: .running,
                phase: .validating
            )
            importJobs[jobID] = initialJob
            importJobOrder.append(jobID)
            trimImportJobs()
            revision &+= 1
            _ = await recordServiceEvent(
                .importJobChanged(initialJob),
                timestamp: initialJob.startedAt ?? Date()
            )
            await recordRevisionChange()

            let initialPublicationContext = try await publicationContext(for: library)
            let publicationRequired = initialPublicationContext != nil
            var projectedPublicationSource: URL?
            if publicationRequired {
                _ = try await reconcileLibraryOperationsIfRequired(library)
                projectedPublicationSource = try await library.prepareReferencedPublicationSource(
                    fromReadOnlyFileHandle: readOnlyFileHandle,
                    request: payload
                )
                preloadedPublicationLeaseID = payload.sourceLease?.leaseID
            }
            let result = try await library.prepareReferencedImageInPlace(
                fromReadOnlyFileHandle: readOnlyFileHandle,
                request: payload,
                operationID: jobID,
                progress: { [weak self] progress in
                    await self?.updateImportJob(jobID, progress: progress)
                }
            )
            let catalog = try await library.catalogSnapshot()
            if publicationRequired,
               let image = catalog.images.first(where: { $0.id == result.imageID }) {
                if let projectedPublicationSource,
                   let currentPublicationContext = try await self.publicationContext(for: library) {
                    await currentPublicationContext.publisher.setPublicationSourceURLs([
                        image.id: projectedPublicationSource
                    ])
                }
                if let publicationLeaseID = payload.sourceLease?.leaseID {
                    activePublicationLeaseIDs.insert(publicationLeaseID)
                }
                publicationSessionHandedOff = true
                _ = try await reconcileLibraryOperationsIfRequired(library)
            }
            let operation = await library.operationRecord(jobID)
            if var job = importJobs[jobID] {
                job.state = .succeeded
                job.phase = .complete
                job.progress = 1
                job.completedAt = Date()
                job.imageID = result.imageID
                job.message = result.storageMode == .referenceInPlace
                    ? "Reference retained in place; disposable PXE artifacts are session-scoped."
                    : operation?.stage == .complete
                        ? "Preparation complete"
                        : "Preparation committed; boot publication or cleanup remains pending and will be retried."
                importJobs[jobID] = job
                _ = await recordServiceEvent(
                    .importJobChanged(job),
                    timestamp: job.completedAt ?? Date()
                )
            }
            await recordCatalogOperation(library: library, id: jobID)
            revision &+= 1
            await recordRevisionChange()
            response = .success(for: request, payload: .referencedImagePrepared(result))
        } catch {
            if let preloadedPublicationLeaseID, !publicationSessionHandedOff {
                try? await publicationLibrary?.revokeSourceLease(preloadedPublicationLeaseID)
            }
            if let trackedJobID, var job = importJobs[trackedJobID] {
                job.state = error is CancellationError ? .cancelled : .failed
                job.completedAt = Date()
                job.errorDescription = error.localizedDescription
                importJobs[trackedJobID] = job
                revision &+= 1
                _ = await recordServiceEvent(
                    .importJobChanged(job),
                    timestamp: job.completedAt ?? Date()
                )
                if let library { await recordCatalogOperation(library: library, id: trackedJobID) }
                await recordRevisionChange()
            }
            response = .failure(for: request, error: Self.transportError(error))
        }
        finishCommand(response, key: commandKey, fingerprint: fingerprint)
        return response
    }

    public func attachImageLocation(
        _ request: DaemonXPCRequest,
        readOnlyFileHandle: FileHandle,
        client: DaemonXPCClientIdentity
    ) async -> DaemonXPCResponse {
        do {
            try request.validate()
        } catch {
            return .failure(for: request, error: Self.transportError(error))
        }
        let admission = await admit(request, client: client)
        let commandKey: CommandKey
        let fingerprint: CommandFingerprint
        switch admission {
        case .respond(let response): return response
        case .execute(let key, let admittedFingerprint):
            commandKey = key
            fingerprint = admittedFingerprint
        }
        await refreshExpiredSession()
        let response: DaemonXPCResponse
        do {
            try request.validate()
            guard case .attachImageLocation(let payload) = request.payload else {
                throw ServiceError.invalidConfiguration(
                    "The file-handle method requires an image-location attachment payload."
                )
            }
            let locationID = request.commandID
            let authorization = try await ensureManagementPolicy().authorize(
                operationID: request.commandID,
                operation: .changeLibraryConfiguration,
                target: "image-location-attach:\(payload.imageID.uuidString):\(locationID.uuidString)",
                client: client
            )
            try await acquireMutation(
                .configuringLibrary,
                authorization: authorization,
                client: client
            )
            defer { releaseMutation() }
            try authorizeLibraryMutation(client)
            guard let library = try existingManagedLibrary() else {
                throw ServiceError.invalidConfiguration("The managed library does not exist.")
            }
            let listing = try await library.attachReferencedImageLocation(
                fromReadOnlyFileHandle: readOnlyFileHandle,
                request: payload,
                locationID: locationID
            )
            revision &+= 1
            await recordRevisionChange()
            response = .success(
                for: request,
                payload: .imageLocationAttached(PXECore.ImageLocationMutationResult(
                    commandID: request.commandID,
                    affectedLocationID: locationID,
                    listing: listing
                ))
            )
        } catch {
            response = .failure(for: request, error: Self.transportError(error))
        }
        finishCommand(response, key: commandKey, fingerprint: fingerprint)
        return response
    }

    public func reconcileLibrarySourceObservation(
        _ request: DaemonXPCRequest,
        readOnlyFileHandle: FileHandle,
        client: DaemonXPCClientIdentity
    ) async -> DaemonXPCResponse {
        do {
            try request.validateCurrentSourceLeaseMutation()
        } catch {
            return .failure(for: request, error: Self.transportError(error))
        }
        let admission = await admit(request, client: client)
        let commandKey: CommandKey
        let fingerprint: CommandFingerprint
        switch admission {
        case .respond(let response): return response
        case .execute(let key, let admittedFingerprint):
            commandKey = key
            fingerprint = admittedFingerprint
        }
        await refreshExpiredSession()
        let response: DaemonXPCResponse
        var shouldRecordRevisionChange = false
        do {
            try request.validateCurrentSourceLeaseMutation()
            guard case .reconcileLibrarySourceObservation(let payload) = request.payload else {
                throw ServiceError.invalidConfiguration(
                    "The file-handle method requires a source-observation reconciliation payload."
                )
            }
            let authorization = try await ensureManagementPolicy().authorize(
                operationID: request.commandID,
                operation: .changeLibraryConfiguration,
                target: "library-source-observation:\(payload.sourceID.uuidString):\(payload.observationID.uuidString)",
                client: client
            )
            // Preflight and multi-gigabyte hashing deliberately happen before
            // the runtime mutation lane. The helper and app remain responsive;
            // only the revision/fingerprint-checked commit is serialized.
            try authorizeLibraryMutation(client)
            guard let library = try existingManagedLibrary() else {
                throw ServiceError.invalidConfiguration("The managed library does not exist.")
            }
            let preparation = try await library.prepareLibrarySourceObservationReconciliation(
                fromReadOnlyFileHandle: readOnlyFileHandle,
                request: payload,
                commandID: request.commandID
            )
            if case .replay(let replay) = preparation {
                response = .success(
                    for: request,
                    payload: .librarySourceObservationReconciled(replay.result),
                    completedAt: replay.commitDecidedAt
                )
                finishCommand(response, key: commandKey, fingerprint: fingerprint)
                return response
            }
            guard case .verified(let verification) = preparation else {
                throw ServiceError.catalogCorrupt(
                    "The source-observation reconciliation preparation is invalid."
                )
            }
            try Task.checkCancellation()

            try await acquireMutation(
                .configuringLibrary,
                authorization: authorization,
                client: client
            )
            defer { releaseMutation() }
            // Hashing and mutation admission can both outlive the original
            // request window. Fail closed before the durable transaction so a
            // client never receives an expired response for a hidden commit.
            try request.validateCurrentSourceLeaseMutation()
            try Task.checkCancellation()
            try authorizeLibraryMutation(client)
            let committed = try await library.commitLibrarySourceObservationReconciliation(
                verification,
                revalidatingReadOnlyFileHandle: readOnlyFileHandle,
                commandID: request.commandID,
                deadline: request.deadline
            )
            revision &+= 1
            shouldRecordRevisionChange = true
            response = .success(
                for: request,
                payload: .librarySourceObservationReconciled(committed.result),
                completedAt: committed.commitDecidedAt
            )
        } catch {
            response = .failure(for: request, error: Self.transportError(error))
        }
        finishCommand(response, key: commandKey, fingerprint: fingerprint)
        if shouldRecordRevisionChange {
            Task { await self.recordRevisionChange() }
        }
        return response
    }

    /// Removes only previously-ledgered PXEase shares. It does not create managed roots.
    public func cleanUpOrphanedShares() async throws {
        let mountLedgerURL = baseRoot.appendingPathComponent("State/iso-mount.json")
        if FileManager.default.fileExists(atPath: mountLedgerURL.path) {
            let mountLedger = try DiskImageMountLedger(
                ledgerURL: mountLedgerURL,
                allowedImagesRoot: baseRoot.appendingPathComponent("Library/Images", isDirectory: true)
            )
            try await mountLedger.cleanOrphan()
        }
        try await cleanUpOrphanedProcesses()
        let libraryRoot = baseRoot.appendingPathComponent("Library", isDirectory: true)
        let stateRoot = baseRoot.appendingPathComponent("State", isDirectory: true)
        let shareLedger = stateRoot.appendingPathComponent("smb-shares.json")
        if FileManager.default.fileExists(atPath: shareLedger.path) {
            let manager = try TemporarySMBShareManager(
                allowedRoot: libraryRoot,
                ledgerURL: shareLedger
            )
            // Shares must be removed before their read-only ISO mount points are detached.
            try await manager.cleanUpOrphans()
        }
        try await WindowsInstallSessionManager.cleanUpOrphanedMounts(
            libraryRoot: libraryRoot,
            stateRoot: stateRoot
        )
    }

    /// Stops every child process and temporary share before the launch daemon exits.
    /// This is intentionally bounded but retries cleanup before returning an error.
    public func shutdown() async throws {
        stopGeneration &+= 1
        let generation = stopGeneration
        var retainedWindows: WindowsInstallSessionManager?
        localTestClientScope = nil
        closeFailureInsightAdmission()
        var localTestClientCleanupFailure: Error?
        if let localTestClientLauncher {
            do { _ = try await localTestClientLauncher.stop(reason: "PXE service stopped") }
            catch { localTestClientCleanupFailure = error }
        }
        await stopLazyPublicationControl()
        if let coordinator {
            await recordStateTransition(.stopping)
            do {
                try await Self.runBounded(
                    timeout: 15,
                    label: "IPXease daemon shutdown"
                ) {
                    try await coordinator.shutdown(maximumAttempts: 3)
                }
            } catch {
                cleanupBlocked = true
                await recordBackendObservations(await coordinator.snapshot())
                throw error
            }
            await finishDataPlaneObservationCapture(
                endingSessions: true,
                reason: "PXE service observation ended during daemon shutdown."
            )
            await releaseLazyPreparedGenerations()
            await recordBackendObservations(await coordinator.snapshot())
            self.coordinator = nil
            self.windowsInstallSessions = nil
            lease = nil
            owner = nil
            serviceConfiguration = nil
            activeDeploymentRunIdentity = nil
            cleanupBlocked = false
            revision &+= 1
            await recordRevisionChange()
        } else {
            if windowsInstallSessions == nil, unconfirmedWindowsCleanup != nil {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            retainedWindows = try await stopRetainedWindowsPreparation(generation: generation, timeout: 15)
        }
        await releaseLazyPreparedGenerations()
        do {
            try await cleanupPublicationSessions(revoking: true)
        } catch {
            cleanupBlocked = true
            throw error
        }
        do {
            try await Self.runBounded(timeout: 10, label: "IPXease orphan cleanup") {
                try await self.cleanUpOrphanedShares()
            }
        } catch {
            cleanupBlocked = true
            _ = await recordServiceEvent(.log(
                level: .error,
                message: "Orphan cleanup failed: \(Self.sanitizedEventText(error.localizedDescription))"
            ))
            throw error
        }
        if let retainedWindows {
            if let localTestClientCleanupFailure { throw localTestClientCleanupFailure }
            try releaseWindowsPreparation(retainedWindows, generation: generation)
        } else {
            closeQualificationWindowsDerivative()
            if let localTestClientCleanupFailure { cleanupBlocked = true; throw localTestClientCleanupFailure }
        }
    }

    private func start(
        _ payload: DaemonStartPayload,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws {
        guard payload.proxyModeOnly else {
            throw ServiceError.invalidConfiguration("Full DHCP mode is not supported; proxy mode is mandatory.")
        }
        print("[pxedaemon] startServer begin capture=\(payload.qualificationCapture != nil ? payload.qualificationCapture!.durationSeconds : 0)s uid=\(client.effectiveUserIdentifier) pid=\(client.processIdentifier)")
        let authorization = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .startServer,
            target: "server:\(payload.interfaceName)",
            client: client
        )
        print("[pxedaemon] startServer authorize ok uid=\(client.effectiveUserIdentifier)")
        if payload.qualificationCapture != nil, owner != nil, let coordinator {
            // A capture may take over a service whose owner is already gone
            // (the launcher closes prior app instances; their connection-bound
            // lifetime stop may still be in flight). A live owner always fails
            // closed with serviceAlreadyRunning.
            let snapshot = await coordinator.snapshot()
            if snapshot.state == .running {
                let ownerProcessAlive = owner!.processIdentifier > 0
                    && (kill(owner!.processIdentifier, 0) == 0 || errno == EPERM)
                guard ownerProcessAlive else {
                    print("[pxedaemon] capture takeover: previous owner pid=\(owner!.processIdentifier) is gone")
                    await stopLazyPublicationControl()
                    try? await coordinator.stop(force: true)
                    await recordStateTransition(.stopped)
                    self.owner = nil
                    self.lease = nil
                    qualificationCaptureOwner = nil
                    return try await start(payload, operationID: operationID, client: client)
                }
            }
            throw ServiceError.serviceAlreadyRunning
        }
        if owner != nil, let coordinator {
            let snapshot = await coordinator.snapshot()
            if snapshot.state == .running, let currentLease = lease ?? snapshot.lease {
                // Reclaiming an already-running service does not wait behind
                // unrelated import/configuration mutation work.
                self.lease = try await coordinator.reclaimLease(
                    leaseID: currentLease.id,
                    ownerPID: client.processIdentifier
                )
                self.owner = client
                revision &+= 1
                await recordBackendObservations(snapshot)
                await recordRevisionChange()
                return
            }
            if snapshot.lease != nil { throw ServiceError.serviceAlreadyRunning }
        }
        try await acquireMutation(.starting, authorization: authorization, client: client)
        defer { releaseMutation() }
        let admittedStopGeneration = stopGeneration
        if unconfirmedWindowsCleanup != nil {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        guard !cleanupBlocked, qualificationWindowsDerivative == nil else {
            throw ServiceError.serviceAlreadyRunning
        }
        let previousOwner = owner
        var startupCatalogueGenerationID: UUID?
        var startupCataloguePreviousGenerationID: UUID?
        // Reserve ownership before the first launch-related await. Concurrent XPC
        // starts wait on the mutation token and can never overwrite this session.
        owner = client
        dataRootOperatorUserID = client.effectiveUserIdentifier
        do {
        guard client.effectiveUserIdentifier > 0 else {
            throw ServiceError.invalidConfiguration("A non-root client account is required to own the service lease.")
        }
        let binding = try interfaceResolver.resolve(interfaceName: payload.interfaceName, address: payload.address)
        let serviceIdentity = try serviceIdentityResolver.resolve()
        let filesystem = ServiceFilesystemPolicy(baseRoot: baseRoot, identity: serviceIdentity)
        // Phase-C ownership: a data root created by the daemon on the
        // operator's behalf belongs to the operator account, not the daemon
        // process (a root-created root breaks the user-privilege write lane).
        try filesystem.prepareRoots(operatorUserID: client.effectiveUserIdentifier)
        let libraryRoot = filesystem.layout.libraryRoot
        let tftpRoot = filesystem.layout.tftpRoot
        let stateRoot = filesystem.layout.stateRoot

        let componentLocator = try BundledComponentLocator(thirdPartyRoot: thirdPartyRoot)
        let components = try await componentLocator.locateAndValidate()
        try await componentLocator.stageBootstraps(
            in: tftpRoot,
            ownerUserID: geteuid(),
            ownerGroupID: serviceIdentity.groupID
        )
        try filesystem.sealTFTPRoot(allowedFilenames: BundledComponentLocator.stagedBootstrapNames)

        let qualificationCapture = payload.qualificationCapture
        let library = try ensureManagedLibrary()
        bootPayloadStorageBudget = library.bootPayloadStorageBudget
        let activeRecipePack = try await library.activeRecipePack()
        let catalogueInput: CataloguePublicationInput?
        if qualificationCapture == nil {
            catalogueInput = try await refreshCataloguePublicationInput(
                library: library,
                admittedStopGeneration: admittedStopGeneration
            )
        } else {
            catalogueInput = nil
        }
        let catalog = try await library.catalogSnapshot()
        if let qualificationCapture {
            _ = try await ensureManagementPolicy().authorize(
                operationID: operationID,
                operation: .manageQualificationEvidence,
                target: "qualification-capture:\(qualificationCapture.imageID.uuidString):\(qualificationCapture.profileID?.uuidString ?? "none"):\(qualificationCapture.firmware.rawValue)",
                client: client
            )
            guard let image = catalog.images.first(where: { $0.id == qualificationCapture.imageID }),
                  image.state == .ready,
                  [.ubuntu, .windows10, .windows11].contains(image.classification.family),
                  image.classification.architecture == .x86_64,
                  image.classification.supportedFirmware.contains(where: {
                      switch ($0, qualificationCapture.firmware) {
                      case (.bios, .legacyBIOS), (.uefiX64, .uefiX64): true
                      default: false
                      }
                  }) else {
                throw ServiceError.invalidConfiguration(
                    "Qualification capture requires one Ready Ubuntu or Windows x86_64 image and a matching BIOS or UEFI path."
                )
            }
        }
        if let capture = qualificationCapture, let reference = capture.windowsServicingDerivative {
            try reference.validate()
            guard client == inProcessClientIdentity, capture.profileID != nil,
                  capture.firmware == .uefiX64, capture.windowsSMBMode == .authenticatedSession,
                  capture.clientBinding == nil else {
                throw ServiceError.invalidConfiguration("A derived Windows boot image requires its explicit attended UEFI test and authenticated installation source.")
            }
            let captureGrant = try await ensureManagementPolicy().authorize(
                operationID: UUID(), operation: .manageQualificationEvidence,
                target: "windows-derivative:\(reference.id.uuidString)", client: client)
            let workflow = try ensureWindowsServicingWorkflow()
            let candidate = try await workflow.prepareCandidateForQualification(id: reference.id,
                expectedOutputSHA256: reference.expectedOutputSHA256,
                expectedReceiptSHA256: reference.expectedReceiptSHA256,
                validateAuthority: { [weak self] in
                    guard let self else { throw ServiceError.serviceNotRunning }
                    try await self.validateWindowsDerivativeCaptureGrant(captureGrant,
                        client: client, admittedStopGeneration: admittedStopGeneration)
                })
            do {
                let binding = try candidate.binding
                try binding.validate(reference: reference)
                guard binding.imageID == capture.imageID, binding.profileID == capture.profileID,
                      candidate.profile.isEnabled, candidate.profile.installMode == .manual,
                      candidate.profile.windowsSMBMode == .authenticatedSession,
                      candidate.profile.allowedFirmware.contains(.uefiX64),
                      stopGeneration == admittedStopGeneration, owner == client,
                      qualificationWindowsDerivative == nil else { throw WindowsServicingError.invalidSelection }
                qualificationWindowsDerivative = candidate
                _ = await recordServiceEvent(.log(level: .information,
                    message: "Unqualified Windows derivative selected: candidate=\(binding.candidateID.uuidString) image=\(binding.imageID.uuidString) profile=\(binding.profileID.uuidString) receipt=\(binding.receiptSHA256) bootWIM=\(binding.outputWIMSHA256) binding=\(try binding.identitySHA256). Original installation source remains \(binding.sourceImageSHA256)."))
            } catch { candidate.close(); throw error }
        }
        let smb = try TemporarySMBShareManager(
            allowedRoot: libraryRoot,
            ledgerURL: stateRoot.appendingPathComponent("smb-shares.json")
        )
        try await smb.cleanUpOrphans()
        try await WindowsInstallSessionManager.cleanUpOrphanedMounts(
            libraryRoot: libraryRoot,
            stateRoot: stateRoot
        )
        let windowsAdmissionProvider: any WindowsSMBSessionAdmissionProviding
        if let windowsSMBAdmissionProviderOverride {
            windowsAdmissionProvider = windowsSMBAdmissionProviderOverride
        } else if qualificationCapture != nil {
            windowsAdmissionProvider = MacOSLocalWindowsSMBSessionAdmissionProvider()
        } else {
            // Ordinary Start is never authority to create a local SMB session.
            // A later exact client selection must use an explicitly injected
            // privileged provider or fail closed.
            windowsAdmissionProvider = UnavailableWindowsSMBSessionAdmissionProvider()
        }
        let windowsSessions = try WindowsInstallSessionManager(
            libraryRoot: libraryRoot,
            stateRoot: stateRoot,
            smb: smb,
            admissionProvider: windowsAdmissionProvider
        )
        try await windowsSessions.reconcileOrphanedAdmissions()
        self.windowsInstallSessions = windowsSessions
        let metadataProfiles = try await library.catalogMetadataSnapshot().profiles
        let qualificationCaptureSourceMode: PXECore.WindowsSMBProfileMode?
        if let qualificationCapture,
           let image = catalog.images.first(where: { $0.id == qualificationCapture.imageID }),
           image.classification.family == .windows10 || image.classification.family == .windows11 {
            guard let profileID = qualificationCapture.profileID,
                  let profile = metadataProfiles.first(where: { $0.id == profileID }),
                  profile.imageID == image.id else {
                throw ServiceError.invalidConfiguration(
                    "A Windows qualification capture requires an exact profile so its local or authenticated source policy is unambiguous."
                )
            }
            let sourceMode = qualificationCapture.windowsSMBMode ?? profile.windowsSMBMode
            guard sourceMode == .notRequired || sourceMode == .authenticatedSession else {
                throw ServiceError.invalidConfiguration(
                    "Guest/no-password Windows source mode cannot be used by a qualification capture."
                )
            }
            qualificationCaptureSourceMode = sourceMode
        } else {
            qualificationCaptureSourceMode = qualificationCapture?.windowsSMBMode
        }
        let automaticCaptureScope = try DaemonAutomaticWindowsCaptureScope(
            capture: qualificationCapture,
            sourceMode: qualificationCaptureSourceMode,
            catalog: catalog,
            profiles: metadataProfiles
        )
        let windowsPublicationContexts: [UUID: WindowsBootPublicationContext]
        if let qualificationCapture,
           let image = catalog.images.first(where: { $0.id == qualificationCapture.imageID }),
           image.classification.family == .windows11 || image.classification.family == .windows10 {
            if qualificationCaptureSourceMode == .notRequired || automaticCaptureScope != nil {
                windowsPublicationContexts = [:]
            } else {
                windowsPublicationContexts = try await windowsSessions.prepare(
                    images: [image],
                    serverAddress: payload.address,
                    clientBinding: qualificationCapture.clientBinding
                        ?? "qualification-capture"
                )
            }
        } else {
            windowsPublicationContexts = [:]
        }
        let qualificationRecords = try await ensureQualificationEvidenceAuthority().list()
        let qualificationCampaigns = try await ensureQualificationEvidenceAuthority().listCampaigns()
        let publisher = BootScriptPublisher(
            libraryRoot: libraryRoot,
            trustedReaderGroupID: serviceIdentity.groupID,
            recipeManifest: BootRecipeManifest(recipes: activeRecipePack.manifest.recipes),
            recipePackID: activeRecipePack.manifest.packID,
            recipePackVersion: activeRecipePack.manifest.version.description,
            recipePackManifestSHA256: activeRecipePack.manifestSHA256,
            requireRecipePackBinding: true,
            windowsWimbootURL: tftpRoot.appendingPathComponent("wimboot"),
            windowsPublicationContexts: windowsPublicationContexts,
            qualificationRecords: qualificationRecords,
            qualificationCampaigns: qualificationCampaigns,
            qualificationDimensionsForImage: qualificationDimensionsProvider(),
            qualificationRouteIdentityForProfile: qualificationRouteIdentityProvider(),
            qualificationRuntimeIdentity: try qualificationRuntimeCandidateIdentity(),
            qualificationCaptureImageID: qualificationCapture?.imageID,
            qualificationCaptureProfileID: qualificationCapture?.profileID,
            qualificationCaptureFirmware: qualificationCapture?.firmware,
            qualificationCaptureSourceMode: qualificationCaptureSourceMode,
            bootPayloadStorageBudget: library.bootPayloadStorageBudget
        )
        self.publisher = publisher
        if let derivative = qualificationWindowsDerivative {
            try await publisher.setWindowsServicingQualificationDerivative(derivative)
            guard stopGeneration == admittedStopGeneration,
                  qualificationWindowsDerivative === derivative else { throw CancellationError() }
        }
        if qualificationCapture != nil {
            _ = try await library.reconcileOperations(publish: { catalog, record in
                let profiles = try await library.catalogMetadataSnapshot().profiles
                return try await self.publishOperation(
                    library: library,
                    publisher: publisher,
                    catalog: catalog,
                    profiles: profiles,
                    operationID: record.id,
                    serverAddress: payload.address,
                    httpPort: payload.httpPort,
                    libraryRoot: libraryRoot,
                    record: record
                )
            })
            if let publicationContext = try await publicationContext(for: library) {
                try await reconcileCatalogPublicationOperations(
                    library: library,
                    context: publicationContext
                )
            }
            guard (await library.operationRecords(includeTerminal: false)).isEmpty else {
                throw ServiceError.invalidConfiguration(
                    "A durable library operation could not finish publication or cleanup; service startup is fail-closed."
                )
            }
        }
        let initialCaptureProfiles: [PXECore.BootProfile]?
        if let qualificationCapture {
            let enabledProfiles = (try? await library.catalogMetadataSnapshot().profiles.filter {
                $0.isEnabled && $0.imageID == qualificationCapture.imageID
            }) ?? []
            if let profileID = qualificationCapture.profileID {
                guard let exactProfile = enabledProfiles.first(where: {
                    $0.id == profileID && $0.allowedFirmware.contains(qualificationCapture.firmware)
                }) else {
                    throw ServiceError.invalidConfiguration(
                        "Qualification capture profile is not enabled for the selected image and firmware."
                    )
                }
                initialCaptureProfiles = [exactProfile]
            } else {
                initialCaptureProfiles = enabledProfiles
            }
        } else {
            initialCaptureProfiles = nil
        }

        let initialPublication: LibraryOperationPublicationReceipt
        if catalogueInput != nil || automaticCaptureScope != nil {
            let publication: BootPublication
            if let automaticCaptureScope {
                guard let image = catalog.images.first(where: { $0.id == automaticCaptureScope.imageID }),
                      let profile = initialCaptureProfiles?.first,
                      automaticCaptureScope.matches(profile: profile, image: image) else {
                    throw ServiceError.invalidConfiguration(
                        "The exact automatic Windows test profile changed before publication."
                    )
                }
                let exactCatalog = ImageCatalog(
                    schemaVersion: catalog.schemaVersion,
                    revision: catalog.revision,
                    images: [image]
                )
                publication = try await publisher.publishQualificationCaptureCatalogue(
                    catalog: exactCatalog,
                    profiles: [profile],
                    serverAddress: payload.address,
                    httpPort: payload.httpPort,
                    operationID: operationID
                )
            } else if let catalogueInput {
                publication = try await publisher.publishCatalogue(
                    catalog: catalog,
                    profiles: metadataProfiles,
                    sources: catalogueInput.sources,
                    discoveries: catalogueInput.discoveries,
                    serverAddress: payload.address,
                    httpPort: payload.httpPort,
                    operationID: operationID
                )
            } else {
                throw ServiceError.invalidConfiguration("The catalogue source is unavailable.")
            }
            guard publication.payloadsAreSelfContained else {
                throw ServiceError.invalidConfiguration(
                    "The metadata catalogue publication is not generation-local."
                )
            }
            try enforceReadOnlyHTTPContent(at: libraryRoot)
            initialPublication = LibraryOperationPublicationReceipt(
                generationID: publication.generationID,
                previousGenerationID: publication.previousGenerationID,
                catalogRevision: publication.catalogRevision,
                payloadsAreSelfContained: true
            )
            startupCatalogueGenerationID = publication.generationID
            startupCataloguePreviousGenerationID = publication.previousGenerationID
        } else {
            initialPublication = try await Self.publishOperation(
                publisher: publisher,
                catalog: catalog,
                profiles: initialCaptureProfiles?.isEmpty == false ? initialCaptureProfiles : nil,
                operationID: operationID,
                serverAddress: payload.address,
                httpPort: payload.httpPort,
                libraryRoot: libraryRoot
            )
        }
        try enforceReadOnlyHTTPContent(at: libraryRoot)

        let coreConfiguration = try PXECore.ServerConfiguration(
            interfaceName: payload.interfaceName,
            subnet: PXECore.IPv4Subnet(cidr: "\(binding.network)/\(binding.prefixLength)"),
            serverAddress: PXECore.IPv4Address(payload.address),
            httpPort: payload.httpPort,
            libraryRootPath: libraryRoot.path,
            tftpRootPath: tftpRoot.path,
            secureBootEnabled: false
        )
        let proxyConfiguration = ProxyDHCPConfiguration(
            interfaceName: payload.interfaceName,
            subnetNetwork: binding.network,
            subnetMask: binding.netmask,
            serverAddress: payload.address,
            httpPort: payload.httpPort,
            tftpRoot: tftpRoot,
            biosBootstrap: "undionly.kpxe",
            uefiBootstrap: "snponly-unsigned.efi",
            secureBootEnabled: false,
            serviceUserName: serviceIdentity.userName,
            serviceGroupName: serviceIdentity.groupName,
            runsWithoutPrivileges: payload.hostsProxyDHCPForUserAccount == nil
                && serviceIdentity.userID == geteuid(),
            dropsToUserAccount: payload.hostsProxyDHCPForUserAccount.map {
                ($0.userName, $0.groupName)
            }
        )
        let dnsmasqLogSink = try PrivateBoundedLogSink(
            fileURL: filesystem.layout.logsRoot.appendingPathComponent("dnsmasq.log")
        )
        let observationIngress = try await beginDataPlaneObservationCapture(
            library: library,
            tftpRoot: tftpRoot
        )
        guard let initialCatalogRevision = initialPublication.catalogRevision else {
            throw ServiceError.invalidConfiguration(
                "The immutable boot publication did not report its catalog revision."
            )
        }
        activeDeploymentRunIdentity = PXECore.DeploymentRunIdentity(
            serviceInstanceID: instanceID,
            publicationGenerationID: initialPublication.generationID,
            catalogRevision: initialCatalogRevision
        )
        let lazyControlSocketURL: URL?
        if catalogueInput != nil || automaticCaptureScope != nil {
            let selectionCoordinator = try LazyPublicationSelectionCoordinator(
                maximumConcurrentPreparations: 1,
                preparation: { [weak self] request, clientBinding in
                    guard let self else {
                        return .unavailable(
                            reason: "The on-demand publication runtime is unavailable."
                        )
                    }
                    return try await self.prepareLazyPublicationSelection(
                        request,
                        clientBinding: clientBinding
                    )
                },
                retirement: { [weak self] retirement in
                    await self?.retireLazyPublicationSelection(retirement)
                }
            )
            let socketURL = filesystem.layout.runtimeRoot
                .appendingPathComponent("lazy-publication-control.sock")
            let controlServer = try LazyPublicationControlServer(
                socketURL: socketURL,
                allowedPeerUserID: serviceIdentity.userID,
                readerGroupID: serviceIdentity.groupID,
                handler: { [weak self] request in
                    guard let self else {
                        return LazyPublicationControlResponse(outcome: .unavailable(
                            reason: "The on-demand publication runtime is unavailable."
                        ))
                    }
                    return await self.handleLazyPublicationControl(request)
                }
            )
            lazyPublicationStopping = false
            automaticWindowsCaptureScope = automaticCaptureScope
            automaticWindowsCaptureInterfaceBinding = automaticCaptureScope != nil && payload.proxyDHCPHostedByRunner
                ? binding : nil
            lazyCatalogueGenerationID = initialPublication.generationID
            lazySelectionOverlay.removeAll(keepingCapacity: true)
            lazyPublicationSelectionCoordinator = selectionCoordinator
            lazyPublicationControlServer = controlServer
            try controlServer.start()
            lazyControlSocketURL = socketURL
        } else {
            lazyControlSocketURL = nil
        }
        let dnsmasq = DNSMasqSupervisor(
            executableURL: components.dnsmasq,
            configurationURL: stateRoot.appendingPathComponent("dnsmasq.conf"),
            leaseFileURL: filesystem.layout.runtimeRoot.appendingPathComponent("dnsmasq.leases"),
            ownershipLedgerURL: stateRoot.appendingPathComponent("dnsmasq-process.json"),
            logSink: dnsmasqLogSink,
            observationHandler: { observationIngress.yield(.dnsmasq($0)) }
        )
        let coordinator = PXEServiceCoordinator(
            dnsmasq: payload.proxyDHCPHostedByRunner ? nil : dnsmasq,
            http: payload.hostsProxyDHCPForUserAccount == nil
                ? ChildProcessSupervisor(
                    telemetryHandler: { observationIngress.yield(.http($0)) }
                )
                : nil,
            smb: smb,
            windowsSessions: windowsSessions,
            leaseTimeToLive: payload.qualificationCapture.map {
                Double($0.durationSeconds) + 60
            } ?? 86_400
        )
        await coordinator.updateHelperOwnedSMBContexts(
            Array(windowsPublicationContexts.values)
        )
        guard stopGeneration == admittedStopGeneration else {
            throw CancellationError()
        }
        self.coordinator = coordinator
        let httpExecutable = try locateHTTPExecutable()
        let startConfiguration = BackendStartConfiguration(
            proxyDHCP: proxyConfiguration,
            httpProcess: ChildProcessConfiguration(
                executableURL: httpExecutable,
                arguments: [
                    "--serve", "--root", libraryRoot.path,
                    "--host", payload.address,
                    "--port", "\(payload.httpPort)",
                    "--max-connections", "64"
                ] + (lazyControlSocketURL.map {
                    ["--lazy-publication-control-socket", $0.path]
                } ?? []) + serviceIdentity.httpPrivilegeDropArguments,
                ownershipLedgerURL: stateRoot.appendingPathComponent("http-process.json")
            ),
            ownerPID: client.processIdentifier,
            activeGeneration: initialPublication.generationID.uuidString.lowercased()
        )
        let derivativeCaptureDuration: TimeInterval?
        if let derivative = qualificationWindowsDerivative, let capture = qualificationCapture {
            derivativeCaptureDuration = try WindowsServicingQualificationLifetime.remainingSeconds(
                requestedSeconds: capture.durationSeconds,
                expiresAt: derivative.review.manifest.scope.hardwareEvidenceExpiresAt)
        } else { derivativeCaptureDuration = nil }
        await recordStateTransition(.starting)
        print("[pxedaemon] coordinator.start begin")
        let lease = try await coordinator.start(startConfiguration)
        print("[pxedaemon] coordinator.start ok lease=\(lease.id.uuidString)")
        guard stopGeneration == admittedStopGeneration else {
            try? await coordinator.stop(force: true)
            throw CancellationError()
        }
        if let derivative = qualificationWindowsDerivative, let capture = qualificationCapture {
            try Task.checkCancellation()
            _ = try WindowsServicingQualificationLifetime.remainingSeconds(
                requestedSeconds: capture.durationSeconds,
                expiresAt: derivative.review.manifest.scope.hardwareEvidenceExpiresAt)
        }
        self.coordinator = coordinator
        self.serviceConfiguration = coreConfiguration
        self.lease = lease
        self.owner = client
        if let qualificationCapture {
            qualificationCaptureOwner = client
            let derivativeCaptureExpiresAt = qualificationWindowsDerivative?.review.manifest.scope.hardwareEvidenceExpiresAt
            let expiryScope = DaemonQualificationCaptureExpiryScope(owner: client,
                leaseID: lease.id, stopGeneration: admittedStopGeneration)
            qualificationCaptureTask = Task { [weak self] in
                do {
                    let remaining = derivativeCaptureExpiresAt.map { expiry in
                        min(derivativeCaptureDuration ?? TimeInterval(qualificationCapture.durationSeconds),
                            max(0, TimeInterval(expiry) - Date().timeIntervalSince1970))
                    } ?? TimeInterval(qualificationCapture.durationSeconds)
                    try await Task.sleep(for: .seconds(remaining))
                    guard !Task.isCancelled else { return }
                    await self?.expireQualificationCapture(scope: expiryScope)
                } catch {
                    // Cancellation is the expected path for an explicit Stop.
                }
            }
        }
        revision &+= 1
        await recordBackendObservations(await coordinator.snapshot())
        await recordRevisionChange()
        } catch {
            let startupError = error
            print("[pxedaemon] startServer failed: \(startupError)")
            await recordStateTransition(.failed)
            if lease == nil {
                await stopLazyPublicationControl()
                if startupCatalogueGenerationID != nil,
                   startupCataloguePreviousGenerationID != nil {
                    _ = try? await self.publisher?.rollbackToPreviousGeneration()
                }
                if let failedCoordinator = coordinator {
                    do {
                        try await failedCoordinator.shutdown(maximumAttempts: 3)
                    } catch let cleanupError {
                        owner = client
                        cleanupBlocked = true
                        await recordBackendObservations(await failedCoordinator.snapshot())
                        throw ServiceError.commandFailed(
                            executable: "IPXease service startup",
                            status: -1,
                            message: "Startup failed: \(startupError.localizedDescription). Cleanup failed: \(cleanupError.localizedDescription)"
                        )
                    }
                } else if let windowsInstallSessions {
                    do {
                        try await windowsInstallSessions.stopAll()
                    } catch let cleanupError {
                        owner = client
                        cleanupBlocked = true
                        throw ServiceError.commandFailed(
                            executable: "IPXease service startup",
                            status: -1,
                            message: "Startup failed: \(startupError.localizedDescription). Windows cleanup failed: \(cleanupError.localizedDescription)"
                        )
                    }
                }
                await finishDataPlaneObservationCapture(
                    endingSessions: true,
                    reason: "PXE service observation ended after startup failed."
                )
                await releaseLazyPreparedGenerations()
                owner = previousOwner
                coordinator = nil
                windowsInstallSessions = nil
                serviceConfiguration = nil
                activeDeploymentRunIdentity = nil
                closeQualificationWindowsDerivative()
                cleanupBlocked = false
                await recordStateTransition(.stopped)
                await recordServiceComponents(unsupervisedServiceComponents(observedAt: Date()))
            }
            throw startupError
        }
    }

    // An authenticated Windows capture can fail after obtaining a provider
    // admission but before installing a coordinator. Retain this exact manager
    // through every cleanup await so Start cannot replace its recovery proof.
    private func stopRetainedWindowsPreparation(
        generation: UInt64,
        timeout: TimeInterval
    ) async throws -> WindowsInstallSessionManager? {
        guard let retained = windowsInstallSessions else { return nil }
        guard coordinator == nil, stopGeneration == generation else {
            throw ServiceError.busy(retryAfterMilliseconds: 250)
        }
        cleanupBlocked = true
        do {
            try await Self.runBounded(timeout: timeout, label: "Windows preparation cleanup") {
                try await retained.stopAll()
            }
            try requireCurrentWindowsCleanup(retained, generation: generation)
            return retained
        } catch {
            if coordinator == nil, windowsInstallSessions === retained, stopGeneration == generation {
                await recordStateTransition(.failed)
                await recordServiceComponents(unsupervisedServiceComponents(
                    observedAt: Date(), windowsFailure: unconfirmedWindowsCleanup
                ))
            }
            throw error
        }
    }

    private func requireCurrentWindowsCleanup(
        _ retained: WindowsInstallSessionManager, generation: UInt64
    ) throws {
        try Task.checkCancellation()
        guard coordinator == nil, windowsInstallSessions === retained,
              stopGeneration == generation, mutationPhase != .starting else {
            throw ServiceError.busy(retryAfterMilliseconds: 250)
        }
    }

    private func releaseWindowsPreparation(
        _ retained: WindowsInstallSessionManager, generation: UInt64
    ) throws {
        try requireCurrentWindowsCleanup(retained, generation: generation)
        windowsInstallSessions = nil
        cleanupBlocked = false
        owner = nil
        lease = nil
        serviceConfiguration = nil
        activeDeploymentRunIdentity = nil
        closeQualificationWindowsDerivative()
    }

    private var windowsRecoveryRoot: URL {
        baseRoot.appendingPathComponent("State", isDirectory: true)
    }

    // Either status or Stop may be the first reader after relaunch. If
    // that read fails, disappearance or replacement cannot prove cleanup.
    // Only an already pinned original can be recognized again on retry.
    private func observeWindowsRecovery() throws -> WindowsAdmissionRecoveryEvidence? {
        guard !windowsRecoveryUnverifiable else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        do {
            let evidence = try WindowsAdmissionRecoveryEvidence.read(in: windowsRecoveryRoot)
            if pendingWindowsRecovery == nil { pendingWindowsRecovery = evidence }
            return evidence
        } catch {
            if pendingWindowsRecovery == nil { windowsRecoveryUnverifiable = true }
            throw error
        }
    }

    private var unconfirmedWindowsCleanup: String? {
        guard coordinator == nil else { return nil }
        if windowsInstallSessions != nil {
            return cleanupBlocked ? WindowsSMBSessionAdmissionFailure.cleanupIncomplete.localizedDescription : nil
        }
        do {
            let evidence = try observeWindowsRecovery()
            guard evidence != nil || pendingWindowsRecovery != nil else { return nil }
            if let pendingWindowsRecovery, evidence != pendingWindowsRecovery {
                return "Saved Windows cleanup evidence changed. Keep PXE stopped and contact support before continuing."
            }
            guard windowsSMBAdmissionProviderOverride != nil else {
                return "A previous Windows session needs its protected cleanup provider. Keep PXE stopped and review helper recovery instructions."
            }
            return "A previous Windows session still needs cleanup confirmation. Choose Stop Server to retry. If the helper cannot confirm cleanup, review its recovery instructions."
        } catch {
            return "Saved Windows cleanup evidence could not be verified. Keep PXE stopped and contact support before continuing."
        }
    }

    private func requireCurrentRecovery(_ evidence: WindowsAdmissionRecoveryEvidence, generation: UInt64) throws {
        try Task.checkCancellation()
        guard stopGeneration == generation, mutationPhase != .starting, coordinator == nil,
              owner == nil, lease == nil, windowsInstallSessions == nil, pendingWindowsRecovery == evidence else {
            throw ServiceError.busy(retryAfterMilliseconds: 250)
        }
        try evidence.requireCurrent()
    }

    /// No caller can claim a previous connection's ownership. Only an
    /// authorized Stop may submit the exact records for provider reconciliation.
    private func retryWindowsRecovery(
        generation: UInt64, timeout: TimeInterval,
        authorization: ManagementAuthorizationGrant, client: DaemonXPCClientIdentity
    ) async throws -> WindowsAdmissionRecoveryEvidence? {
        guard !windowsRecoveryInFlight else { throw ServiceError.busy(retryAfterMilliseconds: 250) }
        guard let evidence = try observeWindowsRecovery() else {
            guard pendingWindowsRecovery == nil else { throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete }
            return nil
        }
        guard let provider = windowsSMBAdmissionProviderOverride, pendingWindowsRecovery == evidence else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        try requireCurrentRecovery(evidence, generation: generation)
        windowsRecoveryInFlight = true
        let attempt = Task {
            defer { windowsRecoveryInFlight = false }
            for admission in evidence.admissions {
                try await ensureManagementPolicy().revalidate(authorization, client: client)
                try requireCurrentRecovery(evidence, generation: generation)
                do { try await provider.reconcileAndRevoke(admission) }
                catch { throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete }
            }
        }
        // A provider can return after the caller's deadline. The task never
        // writes the ledger and keeps retries serialized until it drains.
        defer { attempt.cancel() }
        try await withTaskCancellationHandler {
            try await Self.runBounded(timeout: timeout, label: "Windows session recovery") {
                try await attempt.value
            }
        } onCancel: {
            attempt.cancel()
        }
        try requireCurrentRecovery(evidence, generation: generation)
        return evidence
    }

    private struct CompletedStop {
        let generation: UInt64
        let reservation: HelperMaintenanceBarrier.Reservation?
    }

    private var hasPendingMaintenanceWork: Bool {
        mutationPhase != nil || !mutationWaiters.isEmpty || hostedMutationCount != 0
            || dataRootMigrationInFlight
    }

    // Download workers can outlive the command that queued them. Keep the
    // maintenance decision separate from network boot transfer telemetry.
    private func canReserveMaintenance() async -> Bool {
        if let downloadManager, await downloadManager.hasUnsettledWork { return false }
        return await authoritativeActiveWorkCount() == 0
    }

    private func requireMaintenanceAccess() throws {
        guard !maintenanceBarrier.isReserved() else {
            throw ServiceError.busy(retryAfterMilliseconds: 250)
        }
    }

    @discardableResult
    private func stop(
        operationID: UUID,
        gracePeriod: TimeInterval,
        holdForMaintenance: Bool,
        client: DaemonXPCClientIdentity,
        expectedCaptureExpiry: DaemonQualificationCaptureExpiryScope? = nil
    ) async throws -> CompletedStop? {
        let authorization = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .stopServer,
            target: "server",
            client: client
        )
        if let expectedCaptureExpiry {
            guard expectedCaptureExpiry.matches(owner: owner, captureOwner: qualificationCaptureOwner,
                leaseID: lease?.id, stopGeneration: stopGeneration, isCancelled: Task.isCancelled) else { return nil }
        }
        var reservation: HelperMaintenanceBarrier.Reservation?
        var completed = false
        defer {
            if !completed, let reservation { maintenanceBarrier.rollback(reservation) }
        }
        if holdForMaintenance {
            guard !hasPendingMaintenanceWork, pendingCommands.count == 1 else {
                throw ServiceError.busy(retryAfterMilliseconds: 250)
            }
            let admittedGeneration = stopGeneration
            let claim = maintenanceBarrier.reserve()
            reservation = claim
            guard await canReserveMaintenance(),
                  stopGeneration == admittedGeneration, maintenanceBarrier.owns(claim),
                  !hasPendingMaintenanceWork else {
                throw ServiceError.busy(retryAfterMilliseconds: 250)
            }
        }
        // A refused maintenance request must leave the capture timer
        // armed. Expiry itself must not cancel its own cleanup commands.
        if expectedCaptureExpiry == nil { qualificationCaptureTask?.cancel() }
        qualificationCaptureTask = nil
        qualificationCaptureOwner = nil
        stopGeneration &+= 1
        let completion = CompletedStop(generation: stopGeneration, reservation: reservation)
        localTestClientScope = nil
        closeFailureInsightAdmission()
        var localTestClientCleanupFailure: Error?
        if let localTestClientLauncher {
            do { _ = try await localTestClientLauncher.stop(reason: "PXE service stopped") }
            catch { localTestClientCleanupFailure = error }
        }
        await stopLazyPublicationControl()
        guard let coordinator else {
            let timeout = max(0.25, min(gracePeriod, 30))
            let retainedWindows = try await stopRetainedWindowsPreparation(
                generation: completion.generation, timeout: timeout
            )
            let recovery = retainedWindows == nil ? try await retryWindowsRecovery(
                generation: completion.generation, timeout: timeout,
                authorization: authorization, client: client
            ) : nil
            await finishDataPlaneObservationCapture(
                endingSessions: true,
                reason: "PXE service observation stopped."
            )
            try await cleanupPublicationSessions(revoking: false)
            await releaseLazyPreparedGenerations()
            if let retainedWindows {
                if let localTestClientCleanupFailure { throw localTestClientCleanupFailure }
                try releaseWindowsPreparation(retainedWindows, generation: completion.generation)
            } else {
                if let recovery {
                    if let localTestClientCleanupFailure { throw localTestClientCleanupFailure }
                    try await ensureManagementPolicy().revalidate(authorization, client: client)
                    try requireCurrentRecovery(recovery, generation: completion.generation)
                    try recovery.retireAfterConfirmation()
                    pendingWindowsRecovery = nil
                }
                self.lease = nil
                self.owner = nil
                activeDeploymentRunIdentity = nil
            }
            revision &+= 1
            await recordStateTransition(.stopped)
            await recordServiceComponents(unsupervisedServiceComponents(observedAt: Date()))
            await recordRevisionChange()
            if retainedWindows == nil {
                closeQualificationWindowsDerivative()
                if let localTestClientCleanupFailure { cleanupBlocked = true; throw localTestClientCleanupFailure }
            }
            completed = true
            return completion
        }
        await recordStateTransition(.stopping)
        do {
            try await Self.runBounded(
                timeout: max(0.25, min(gracePeriod, 30)),
                label: "IPXease emergency stop"
            ) {
                // The stable management-owner policy authorizes this path. A
                // stale lease PID must not prevent cleanup by a relaunched app.
                try await coordinator.stop(force: true)
            }
        } catch {
            cleanupBlocked = true
            await recordBackendObservations(await coordinator.snapshot())
            throw error
        }
        self.coordinator = nil
        self.lease = nil
        self.owner = nil
        self.windowsInstallSessions = nil
        cleanupBlocked = false
        await finishDataPlaneObservationCapture(
            endingSessions: true,
            reason: "PXE service observation stopped."
        )
        activeDeploymentRunIdentity = nil
        await releaseLazyPreparedGenerations()
        do {
            try await cleanupPublicationSessions(revoking: false)
        } catch {
            cleanupBlocked = true
            throw error
        }
        revision &+= 1
        await recordBackendObservations(await coordinator.snapshot())
        await recordRevisionChange()
        if holdForMaintenance {
            guard await canReserveMaintenance() else {
                throw ServiceError.busy(retryAfterMilliseconds: 250)
            }
        }
        closeQualificationWindowsDerivative()
        if let localTestClientCleanupFailure { cleanupBlocked = true; throw localTestClientCleanupFailure }
        completed = true
        return completion
    }

    private func stoppedSnapshot(for completion: CompletedStop?) async throws -> PXECore.ServiceSnapshot {
        var confirmedStop = false
        defer {
            if !confirmedStop, let reservation = completion?.reservation {
                maintenanceBarrier.rollback(reservation)
            }
        }
        var stopped = try await snapshot()
        // The in-memory registry is bounded. An older unfinished session
        // can sit beyond the hydration limit, even when all recent rows ended.
        let hasUnendedSessions = try await existingManagedLibrary()?.hasUnendedClientSessions() ?? false
        if completion?.reservation != nil, let downloadManager, await downloadManager.hasUnsettledWork {
            throw ServiceError.busy(retryAfterMilliseconds: 250)
        }
        if unconfirmedWindowsCleanup != nil {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        // No suspension between rechecking ownership and returning evidence.
        guard let completion, completion.generation == stopGeneration, !Task.isCancelled,
              coordinator == nil, owner == nil, lease == nil, !cleanupBlocked,
              windowsInstallSessions == nil, qualificationWindowsDerivative == nil,
              activePublicationLeaseIDs.isEmpty, qualificationCaptureOwner == nil,
              activeDeploymentRunIdentity == nil, localTestClientScope == nil,
              !hasPendingMaintenanceWork,
              !importJobs.values.contains(where: { $0.state == .queued || $0.state == .running }),
              telemetryIngress == nil, telemetryDrainTask == nil,
              !telemetrySessionPersistenceInFlight, activeHTTPTransferCount == 0 else {
            if completion?.reservation != nil { throw ServiceError.busy(retryAfterMilliseconds: 250) }
            return stopped
        }
        if let reservation = completion.reservation, !maintenanceBarrier.owns(reservation) {
            throw ServiceError.busy(retryAfterMilliseconds: 250)
        }
        do {
            stopped.sessions = try sessionInventory.confirmedAfterStop(
                in: stopped, hasUnendedSessions: hasUnendedSessions
            )
        } catch {
            // A normal Stop still returns its real status and the original
            // unavailable or stale observations. Maintenance needs proof.
            if completion.reservation != nil { throw error }
            return stopped
        }
        confirmedStop = true
        return stopped
    }

    private func heartbeat(claimedPID: Int32, client: DaemonXPCClientIdentity) async throws {
        guard claimedPID == client.processIdentifier,
              owner == client,
              let coordinator,
              let lease else { throw ServiceError.leaseRejected }
        self.lease = try await coordinator.heartbeat(leaseID: lease.id, ownerPID: client.processIdentifier)
    }

    private func authorizeLibraryMutation(_ client: DaemonXPCClientIdentity) throws {
        if let owner, owner != client { throw ServiceError.leaseRejected }
    }

    private func validateWindowsDerivativeCaptureGrant(_ grant: ManagementAuthorizationGrant,
        client: DaemonXPCClientIdentity, admittedStopGeneration: UInt64) async throws {
        guard client == inProcessClientIdentity, owner == client,
              stopGeneration == admittedStopGeneration else { throw ServiceError.leaseRejected }
        try await ensureManagementPolicy().revalidate(grant, client: client)
        guard owner == client, stopGeneration == admittedStopGeneration else { throw ServiceError.leaseRejected }
    }

    private func validateCurrentWindowsDerivative(_ expected: VerifiedWindowsServicingCandidate?,
        admittedStopGeneration: UInt64) async throws {
        guard stopGeneration == admittedStopGeneration, !lazyPublicationStopping,
              qualificationWindowsDerivative === expected else { throw CancellationError() }
        if let expected {
            guard let owner, qualificationCaptureOwner == owner else { throw ServiceError.leaseRejected }
            try await expected.validate()
            guard stopGeneration == admittedStopGeneration, !lazyPublicationStopping,
                  qualificationWindowsDerivative === expected,
                  qualificationCaptureOwner == owner else { throw CancellationError() }
        }
    }

    /// Called only after owned preparation, HTTP, mounts/shares and generation
    /// retirement have joined. Failed cleanup retains the descriptor authority.
    private func closeQualificationWindowsDerivative() {
        qualificationWindowsDerivative?.close()
        qualificationWindowsDerivative = nil
    }

    private func expireQualificationCapture(scope: DaemonQualificationCaptureExpiryScope) async {
        guard coordinator != nil,
              scope.matches(owner: owner, captureOwner: qualificationCaptureOwner,
                  leaseID: lease?.id, stopGeneration: stopGeneration, isCancelled: Task.isCancelled) else { return }
        do {
            try await stop(
                operationID: UUID(),
                gracePeriod: 10,
                holdForMaintenance: false,
                client: scope.owner,
                expectedCaptureExpiry: scope
            )
        } catch {
            // The existing cleanup/stop retry paths remain authoritative. The
            // capture must never extend its bounded lifetime on this error.
        }
    }

    /// The owning app's XPC connection is the service lifetime authority. When
    /// that connection dies, the daemon fails closed and stops the data plane
    /// instead of leaving a healthy service orphaned or waiting for a lease.
    /// A stop must never interleave an admitted start mutation (the stop
    /// generation guard would cancel it), so it defers until the mutation
    /// drains. The listener suppresses invalidation while another connection
    /// from this PID remains; process liveness is not a substitute for the
    /// process liveness is not a substitute for the exact daemon-issued
    /// connection generation because a replacement connection may reuse both
    /// PID and UID.
    public func stopServiceIfOwnerDisconnected(client: DaemonXPCClientIdentity) async {
        guard Self.requiresStopAfterLastOwnerConnectionInvalidates(
            owner: owner,
            disconnectedClient: client,
            serviceIsActive: coordinator != nil || windowsInstallSessions != nil
        ) else { return }
        guard mutationPhase == nil else {
            pendingDisconnectedOwnerIdentity = client
            return
        }
        print("[pxedaemon] owner connection died pid=\(client.processIdentifier); stopping service")
        qualificationCaptureTask?.cancel()
        qualificationCaptureOwner = nil
        do {
            try await stop(
                operationID: UUID(),
                gracePeriod: 10,
                holdForMaintenance: false,
                client: client
            )
        } catch {
            // The cleanup-retry monitor remains authoritative for partial stops.
        }
    }

    nonisolated static func requiresStopAfterLastOwnerConnectionInvalidates(
        owner: DaemonXPCClientIdentity?,
        disconnectedClient: DaemonXPCClientIdentity,
        serviceIsActive: Bool
    ) -> Bool {
        guard serviceIsActive, let owner else { return false }
        return owner == disconnectedClient
    }

    private func preflightImageRemoval(
        _ request: PXECore.ImageRemovalPreflightRequest,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.ImageRemovalPreflight {
        try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .removeImage,
            target: "image-preflight:\(request.imageID.uuidString)",
            client: client
        )
        guard let library = try existingManagedLibrary() else {
            throw ServiceError.invalidConfiguration("The managed library does not exist.")
        }
        // Removal preflight must report an invalid durable publication state
        // instead of issuing a confirmation token that execution will reject.
        _ = try await reconcileLibraryOperationsIfRequired(library)
        return try await library.preflightRemoval(
            request,
            activeWorkCount: await authoritativeActiveWorkCount()
        )
    }

    private func executeImageRemoval(
        _ request: PXECore.ImageRemovalExecutionRequest,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.ImageRemovalAuditResult {
        let authorization = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .removeImage,
            target: "image-removal-confirmation:\(request.confirmationToken.uuidString)",
            client: client
        )
        try await acquireMutation(.removing, authorization: authorization, client: client)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        guard let library = try existingManagedLibrary() else {
            throw ServiceError.invalidConfiguration("The managed library does not exist.")
        }
        let publicationRequired = try await publicationContext(for: library) != nil
        if publicationRequired {
            _ = try await reconcileLibraryOperationsIfRequired(library)
        }
        let result = try await library.executeRemoval(
            confirmationToken: request.confirmationToken,
            operationID: operationID,
            activeWorkCount: await authoritativeActiveWorkCount(),
            publicationRequired: publicationRequired
        )
        if publicationRequired {
            _ = try? await reconcileLibraryOperationsIfRequired(library)
        }
        let operation = await library.operationRecord(operationID)
        revision &+= 1
        await recordCatalogOperation(library: library, id: operationID)
        await recordRevisionChange()
        return PXECore.ImageRemovalAuditResult(
            operationID: result.operationID,
            imageID: result.imageID,
            removedTargets: result.removedTargets,
            catalogRevision: operation?.catalogRevision ?? result.catalogRevision,
            cleanupPending: operation?.stage != .complete,
            message: operation?.stage == .complete
                ? "The exact confirmed removal targets were committed and cleanup completed."
                : "Catalog removal committed; publication or exact-target cleanup remains pending and will be retried."
        )
    }

    private func imageLocationListing(
        _ request: PXECore.ImageLocationListingRequest,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.ImageLocationDisclosureListing {
        try await authorizeImageLocationRead(client)
        guard let library = try existingManagedLibrary() else {
            throw ServiceError.invalidConfiguration("The managed library does not exist.")
        }
        return try await library.imageLocations(for: request.imageID)
    }

    private func detachImageLocation(
        _ request: PXECore.ImageLocationDetachmentRequest,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.ImageLocationMutationResult {
        try request.validate()
        let authorization = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .changeLibraryConfiguration,
            target: "image-location-detach:\(request.imageID.uuidString):\(request.locationID.uuidString)",
            client: client
        )
        try await acquireMutation(.configuringLibrary, authorization: authorization, client: client)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        guard let library = try existingManagedLibrary() else {
            throw ServiceError.invalidConfiguration("The managed library does not exist.")
        }
        let listing = try await library.detachReferencedImageLocation(request)
        revision &+= 1
        await recordRevisionChange()
        return PXECore.ImageLocationMutationResult(
            commandID: operationID,
            affectedLocationID: request.locationID,
            listing: listing
        )
    }

    private func setPrimaryImageLocation(
        _ request: PXECore.ImageLocationPrimarySelectionRequest,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.ImageLocationMutationResult {
        try request.validate()
        let authorization = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .changeLibraryConfiguration,
            target: "image-location-primary:\(request.imageID.uuidString):\(request.locationID.uuidString)",
            client: client
        )
        try await acquireMutation(.configuringLibrary, authorization: authorization, client: client)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        if let coordinator {
            let helperContexts = await windowsInstallSessions?.activeContexts() ?? []
            await coordinator.updateHelperOwnedSMBContexts(helperContexts)
        }
        let backend = await coordinator?.snapshot()
        let selectionState = ImageLocationPrimarySelectionState(
            backendState: backend?.state,
            backendHasLease: backend?.lease != nil,
            backendShareCount: backend?.activeSMBShares.count ?? 0,
            runtimeHasLease: lease != nil,
            runtimeHasOwner: owner != nil,
            cleanupBlocked: cleanupBlocked,
            activeWorkCount: await authoritativeActiveWorkCount()
        )
        guard Self.imageLocationPrimarySelectionIsAllowed(selectionState) else {
            throw ServiceError.busy(retryAfterMilliseconds: 500)
        }
        guard let library = try existingManagedLibrary() else {
            throw ServiceError.invalidConfiguration("The managed library does not exist.")
        }
        let listing = try await library.setPrimaryImageLocation(request)
        revision &+= 1
        await recordRevisionChange()
        return PXECore.ImageLocationMutationResult(
            commandID: operationID,
            affectedLocationID: request.locationID,
            listing: listing
        )
    }

    nonisolated static func imageLocationPrimarySelectionIsAllowed(
        _ state: ImageLocationPrimarySelectionState
    ) -> Bool {
        state.isAllowed
    }

    private func librarySourceListing(
        _ request: PXECore.LibrarySourceListingRequest
    ) async throws -> PXECore.LibrarySourceListing {
        guard let library = try existingManagedLibrary() else {
            return PXECore.LibrarySourceListing(sources: [], images: [])
        }
        let sources = try await library.librarySources()
        let filteredSources = request.sourceID.map { id in sources.filter { $0.id == id } } ?? sources
        let images = try await library.discoveredLibraryImages(
            sourceID: request.sourceID,
            limit: max(1, min(request.imageLimit, PXECore.LibrarySourceScanResult.maximumImages))
        )
        return PXECore.LibrarySourceListing(sources: filteredSources, images: images)
    }

    private func catalogMetadataListing(
        _ request: PXECore.CatalogMetadataListingRequest
    ) async throws -> PXECore.CatalogMetadataPage {
        try request.validate()
        guard let library = try existingManagedLibrary() else {
            if let cursor = request.cursor, cursor.revision != 0 {
                throw ServiceError.invalidConfiguration("The catalog changed while metadata pages were being read.")
            }
            let values: PXECore.CatalogMetadataPageValues = switch request.kind {
            case .operations: .operations([])
            case .profiles: .profiles([])
            case .sessions: .sessions([])
            case .sessionEvents: .sessionEvents([])
            case .recipes: .recipes([])
            case .providers: .providers([])
            case .evidence: .evidence([])
            case .categories: .categories([])
            case .tags: .tags([])
            case .categoryMemberships: .categoryMemberships([])
            case .tagMemberships: .tagMemberships([])
            case .windowsDriverSources: .windowsDriverSources([])
            }
            return PXECore.CatalogMetadataPage(revision: 0, values: values)
        }
        return try await library.catalogMetadataPage(request)
    }

    private func mutateCatalogMetadata(
        _ mutation: PXECore.CatalogMetadataMutation,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.CatalogMetadataMutationReceipt {
        try mutation.validateForPersistence()
        guard Self.isClientWritableCatalogMutation(mutation) else {
            throw ServiceError.invalidConfiguration(
                "Operation, session, and compatibility evidence records are daemon-owned observations."
            )
        }
        let authorization = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .changeLibraryConfiguration,
            target: Self.catalogMutationTarget(mutation),
            client: client
        )
        try await acquireMutation(.configuringLibrary, authorization: authorization, client: client)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        let library = try ensureManagedLibrary()
        let publicationContextValue: PublicationContext?
        if Self.catalogMutationRequiresPublication(mutation) {
            publicationContextValue = try await publicationContext(for: library)
        } else {
            publicationContextValue = nil
        }
        if publicationContextValue != nil {
            try await updateCatalogPublicationOperation(
                library: library,
                operationID: operationID,
                phase: .running,
                progressCompleted: 0,
                message: "Boot-menu publication is queued behind the catalog commit."
            )
        }
        let receipt: PXECore.CatalogMetadataMutationReceipt
        do {
            receipt = try await library.applyCatalogMetadataMutation(mutation)
        } catch {
            if publicationContextValue != nil {
                try? await updateCatalogPublicationOperation(
                    library: library,
                    operationID: operationID,
                    phase: .failed,
                    progressCompleted: 0,
                    message: "The catalog mutation was rejected before publication.",
                    failureCode: "catalogMutationFailed"
                )
            }
            throw error
        }
        _ = await recordServiceEvent(.snapshotChanged(revision: revision &+ receipt.revision))
        guard let context = publicationContextValue else { return receipt }
        do {
            let publication = try await Self.publishOperation(
                publisher: context.publisher,
                catalog: try await library.catalogSnapshot(),
                profiles: try await library.catalogMetadataSnapshot().profiles,
                operationID: operationID,
                serverAddress: context.serverAddress,
                httpPort: context.httpPort,
                libraryRoot: library.root
            )
            await coordinator?.updateActiveGeneration(publication.generationID)
            recordActiveDeploymentPublication(publication)
            try await updateCatalogPublicationOperation(
                library: library,
                operationID: operationID,
                phase: .complete,
                progressCompleted: 2,
                message: "The immutable boot menu was published."
            )
        } catch {
            // The metadata commit is authoritative and must not be rolled
            // back. Keep an explicit retry receipt so the old Active menu is
            // never mistaken for the new desired state.
            try? await updateCatalogPublicationOperation(
                library: library,
                operationID: operationID,
                phase: .awaitingAction,
                progressCompleted: 1,
                message: "Catalog committed; boot-menu publication will be retried: \(error.localizedDescription)",
                failureCode: "publicationRetryPending",
                isRetryable: true
            )
            throw error
        }
        return receipt
    }

    private func updateCatalogPublicationOperation(
        library: ManagedLibrary,
        operationID: UUID,
        phase: PXECore.CatalogOperationPhase,
        progressCompleted: Int64,
        message: String,
        failureCode: String? = nil,
        isRetryable: Bool = false
    ) async throws {
        let existing = try await library.catalogOperation(id: operationID)
        let requestedAt = existing?.requestedAt ?? Date()
        let updatedAt = Date()
        let operation = PXECore.CatalogOperation(
            id: operationID,
            kind: .publishCatalog,
            phase: phase,
            requestedAt: requestedAt,
            updatedAt: updatedAt,
            completedAt: phase.isTerminal ? updatedAt : nil,
            progressCompleted: max(0, min(progressCompleted, 2)),
            progressTotal: 2,
            message: String(message.prefix(4_096)),
            failureCode: failureCode,
            isRetryable: isRetryable
        )
        _ = try await library.applyCatalogMetadataMutation(.upsertOperation(operation))
        await recordCatalogOperation(library: library, id: operationID)
    }

    private func reconcileCatalogPublicationOperations(
        library: ManagedLibrary,
        context: PublicationContext
    ) async throws {
        let metadata = try await library.catalogMetadataSnapshot()
        let pending = metadata.operations.filter {
            $0.kind == .publishCatalog && !$0.phase.isTerminal
        }
        guard !pending.isEmpty else { return }
        let catalog = try await library.catalogSnapshot()
        for operation in pending {
            do {
                let publication = try await Self.publishOperation(
                    publisher: context.publisher,
                    catalog: catalog,
                    profiles: metadata.profiles,
                    operationID: operation.id,
                    serverAddress: context.serverAddress,
                    httpPort: context.httpPort,
                    libraryRoot: library.root
                )
                await coordinator?.updateActiveGeneration(publication.generationID)
                recordActiveDeploymentPublication(publication)
                try await updateCatalogPublicationOperation(
                    library: library,
                    operationID: operation.id,
                    phase: .complete,
                    progressCompleted: 2,
                    message: "The pending immutable boot-menu publication was recovered."
                )
            } catch {
                try? await updateCatalogPublicationOperation(
                    library: library,
                    operationID: operation.id,
                    phase: .awaitingAction,
                    progressCompleted: 1,
                    message: "Boot-menu publication retry failed: \(error.localizedDescription)",
                    failureCode: "publicationRetryPending",
                    isRetryable: true
                )
            }
        }
    }

    private nonisolated static func catalogMutationTarget(
        _ mutation: PXECore.CatalogMetadataMutation
    ) -> String {
        switch mutation {
        case .upsertOperation(let value): "catalog-operation:\(value.id.uuidString)"
        case .removeOperation(let id): "catalog-operation:\(id.uuidString)"
        case .upsertProfile(let value): "boot-profile:\(value.id.uuidString)"
        case .removeProfile(let deletion): "boot-profile:\(deletion.id.uuidString)"
        case .reorderProfiles: "boot-profile-order"
        case .upsertSession(let value): "client-session:\(value.id.uuidString)"
        case .removeSession(let id): "client-session:\(id.uuidString)"
        case .upsertRecipe(let value): "boot-recipe:\(value.id)"
        case .removeRecipe(let id): "boot-recipe:\(id)"
        case .upsertProvider(let value): "media-provider:\(value.id)"
        case .removeProvider(let id): "media-provider:\(id)"
        case .upsertEvidence(let value): "compatibility-evidence:\(value.id.uuidString)"
        case .removeEvidence(let id): "compatibility-evidence:\(id.uuidString)"
        case .upsertCategory(let value): "image-category:\(value.id.uuidString)"
        case .removeCategory(let id): "image-category:\(id.uuidString)"
        case .setImageCategories(let imageID, _): "image-categories:\(imageID.uuidString)"
        case .upsertTag(let value): "image-tag:\(value.id.uuidString)"
        case .removeTag(let id): "image-tag:\(id.uuidString)"
        case .setImageTags(let imageID, _): "image-tags:\(imageID.uuidString)"
        case .upsertWindowsDriverSource(let value): "windows-driver-source:\(value.id.uuidString)"
        case .removeWindowsDriverSource(let value): "windows-driver-source:\(value.id.uuidString)"
        }
    }

    private func bulkMutateImageMetadata(
        _ request: PXECore.ImageMetadataBulkRequest,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.ImageMetadataBulkResult {
        try request.validate()
        let authorization = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .changeLibraryConfiguration,
            target: "image-metadata-bulk:\(request.imageIDs.count)",
            client: client
        )
        try await acquireMutation(.configuringLibrary, authorization: authorization, client: client)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        let result = try await ensureManagedLibrary().applyImageMetadataBulk(
            request,
            commandID: operationID
        )
        _ = await recordServiceEvent(.snapshotChanged(revision: result.catalogRevision))
        return result
    }

    private func recipePackListing(
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.RecipePackListing {
        try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .changeLibraryConfiguration,
            target: "recipe-pack-listing",
            client: client
        )
        try authorizeLibraryMutation(client)
        return try await ensureManagedLibrary().recipePacks()
    }

    private func installRecipePack(
        _ request: PXECore.RecipePackInstallRequest,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.RecipePackMutationResult {
        try request.validate()
        let authorization = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .changeLibraryConfiguration,
            target: "recipe-pack-install",
            client: client
        )
        try await acquireMutation(.configuringLibrary, authorization: authorization, client: client)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        let localTarget = PXECore.LocalRecipePackScope.isLocal(
            try PXECore.RecipePackCanonicalizer.decode(request.archive.canonicalManifest).packID)
        if localTarget { try await requireLocalRecipeOffline() }
        let library = try ensureManagedLibrary()
        let packs = try await library.recipePacks()
        let localChange = localTarget || (request.activateAfterInstall
            && packs.active.map { PXECore.LocalRecipePackScope.isLocal($0.packID) } == true)
        if localChange { try await requireLocalRecipeOffline() }
        try await ensureManagementPolicy().revalidate(authorization, client: client)
        if localChange { try await requireLocalRecipeOffline() }
        try Task.checkCancellation()
        let result = try await library.installRecipePack(request, commandID: operationID)
        if !localChange, request.activateAfterInstall, result.listing.revision != request.expectedRevision {
            try await republishAfterRecipePackChange(library: library, operationID: operationID)
        }
        revision &+= 1
        await recordRevisionChange()
        return result
    }

    private func activateRecipePack(
        _ request: PXECore.RecipePackActivationRequest,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.RecipePackMutationResult {
        try request.validate()
        let authorization = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .changeLibraryConfiguration,
            target: "recipe-pack-activation:\(request.packID)@\(request.version)",
            client: client
        )
        try await acquireMutation(.configuringLibrary, authorization: authorization, client: client)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        let localTarget = PXECore.LocalRecipePackScope.isLocal(request.packID)
        if localTarget { try await requireLocalRecipeOffline() }
        let library = try ensureManagedLibrary()
        let packs = try await library.recipePacks()
        let localChange = localTarget || packs.active.map { PXECore.LocalRecipePackScope.isLocal($0.packID) } == true
        if localChange { try await requireLocalRecipeOffline() }
        try await ensureManagementPolicy().revalidate(authorization, client: client)
        if localChange { try await requireLocalRecipeOffline() }
        try Task.checkCancellation()
        let result = try await library.activateRecipePack(request, commandID: operationID)
        if !localChange, result.listing.revision != request.expectedRevision {
            try await republishAfterRecipePackChange(library: library, operationID: operationID)
        }
        revision &+= 1
        await recordRevisionChange()
        return result
    }

    private func rollbackRecipePack(
        _ request: PXECore.RecipePackRollbackRequest,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.RecipePackMutationResult {
        try request.validate()
        let authorization = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .changeLibraryConfiguration,
            target: "recipe-pack-rollback",
            client: client
        )
        try await acquireMutation(.configuringLibrary, authorization: authorization, client: client)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        let library = try ensureManagedLibrary()
        let packs = try await library.recipePacks()
        let localChange = [packs.active, packs.previous].compactMap { $0 }.contains {
            PXECore.LocalRecipePackScope.isLocal($0.packID)
        }
        if localChange { try await requireLocalRecipeOffline() }
        try await ensureManagementPolicy().revalidate(authorization, client: client)
        if localChange { try await requireLocalRecipeOffline() }
        try Task.checkCancellation()
        let result = try await library.rollbackRecipePack(request, commandID: operationID)
        if !localChange { try await republishAfterRecipePackChange(library: library, operationID: operationID) }
        revision &+= 1
        await recordRevisionChange()
        return result
    }

    private func removeRecipePack(
        _ request: PXECore.RecipePackRemovalRequest,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.RecipePackMutationResult {
        try request.validate()
        let authorization = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .changeLibraryConfiguration,
            target: "recipe-pack-removal:\(request.packID)@\(request.version)",
            client: client
        )
        try await acquireMutation(.configuringLibrary, authorization: authorization, client: client)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        let result = try await ensureManagedLibrary().removeRecipePack(request, commandID: operationID)
        revision &+= 1
        await recordRevisionChange()
        return result
    }

    private func createDownloadJob(
        _ request: PXECore.DownloadJobCreationRequest,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.DownloadJobMutationResult {
        try request.validate()
        let authorization = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .manageDownloads,
            target: "download-create:\(request.providerID):\(request.artifactID)",
            client: client
        )
        try await acquireMutation(.configuringLibrary, authorization: authorization, client: client)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        let listing = try await ensureDownloadManager().createJob(request, commandID: operationID)
        return .init(commandID: operationID, listing: listing)
    }

    private func installUserTrustedDownloadSource(
        _ request: PXECore.UserTrustedDownloadSourceInstallRequest,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.DownloadSourceMutationResult {
        do { try request.validate() }
        catch { throw ServiceError.invalidConfiguration(error.localizedDescription) }
        let authorization = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .manageDownloads,
            target: "download-source-install:\(request.sourceID.uuidString)",
            client: client
        )
        try await acquireMutation(.configuringLibrary, authorization: authorization, client: client)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        let listing = try await ensureDownloadManager().installUserTrustedSource(request)
        return .init(commandID: operationID, listing: listing)
    }

    private func removeUserTrustedDownloadSource(
        _ request: PXECore.UserTrustedDownloadSourceRemovalRequest,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.DownloadSourceMutationResult {
        do { try request.validate() }
        catch { throw ServiceError.invalidConfiguration(error.localizedDescription) }
        let authorization = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .manageDownloads,
            target: "download-source-remove:\(request.sourceID.uuidString)",
            client: client
        )
        try await acquireMutation(.configuringLibrary, authorization: authorization, client: client)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        let listing = try await ensureDownloadManager().removeUserTrustedSource(request)
        return .init(commandID: operationID, listing: listing)
    }

    private func controlDownloadJob(
        _ request: PXECore.DownloadJobControlRequest,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.DownloadJobMutationResult {
        try request.validate()
        let authorization = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .manageDownloads,
            target: "download-control:\(request.jobID.uuidString):\(request.action.rawValue)",
            client: client
        )
        try await acquireMutation(.configuringLibrary, authorization: authorization, client: client)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        let listing = try await ensureDownloadManager().controlJob(request)
        return .init(commandID: operationID, listing: listing)
    }

    private func republishAfterRecipePackChange(
        library: ManagedLibrary,
        operationID: UUID
    ) async throws {
        guard let configuration = serviceConfiguration, let currentPublisher = publisher else { return }
        let active = try await library.activeRecipePack()
        let contexts = await windowsInstallSessions?.activeContexts() ?? []
        let qualificationRecords = try await ensureQualificationEvidenceAuthority().list()
        let qualificationCampaigns = try await ensureQualificationEvidenceAuthority().listCampaigns()
        let replacement = BootScriptPublisher(
            libraryRoot: library.root,
            trustedReaderGroupID: currentPublisher.trustedReaderGroupID,
            recipeManifest: BootRecipeManifest(recipes: active.manifest.recipes),
            recipePackID: active.manifest.packID,
            recipePackVersion: active.manifest.version.description,
            recipePackManifestSHA256: active.manifestSHA256,
            requireRecipePackBinding: true,
            windowsWimbootURL: URL(fileURLWithPath: configuration.tftpRootPath)
                .appendingPathComponent("wimboot"),
            windowsPublicationContexts: Dictionary(uniqueKeysWithValues: contexts.map { ($0.imageID, $0) }),
            qualificationRecords: qualificationRecords,
            qualificationCampaigns: qualificationCampaigns,
            qualificationDimensionsForImage: qualificationDimensionsProvider(),
            qualificationRouteIdentityForProfile: qualificationRouteIdentityProvider(),
            qualificationRuntimeIdentity: try qualificationRuntimeCandidateIdentity(),
            bootPayloadStorageBudget: library.bootPayloadStorageBudget
        )
        let publication = try await Self.publishOperation(
            publisher: replacement,
            catalog: try await library.catalogSnapshot(),
            profiles: try await library.catalogMetadataSnapshot().profiles,
            operationID: operationID,
            serverAddress: configuration.serverAddress.rawValue,
            httpPort: configuration.httpPort,
            libraryRoot: library.root
        )
        publisher = replacement
        await coordinator?.updateActiveGeneration(publication.generationID)
        recordActiveDeploymentPublication(publication)
    }

    private nonisolated static func isClientWritableCatalogMutation(
        _ mutation: PXECore.CatalogMetadataMutation
    ) -> Bool {
        switch mutation {
        case .upsertOperation, .removeOperation,
             .upsertSession, .removeSession,
             .upsertEvidence, .removeEvidence:
            false
        default:
            true
        }
    }

    private nonisolated static func catalogMutationRequiresPublication(
        _ mutation: PXECore.CatalogMetadataMutation
    ) -> Bool {
        switch mutation {
        case .upsertProfile, .removeProfile, .reorderProfiles:
            true
        default:
            false
        }
    }

    // Discovery observation is app-hosted only. It does not add a privileged
    // XPC command, start the data plane, prepare media, publish, or invoke AI.
    private func requireHostedFolderClient(_ client: DaemonXPCClientIdentity) async throws {
        guard client == inProcessClientIdentity else { throw ServiceError.leaseRejected }
        try await authorizeImageLocationRead(client)
    }

    public func hostedFolderSources(client: DaemonXPCClientIdentity) async throws -> [PXECore.LibrarySource] {
        try await requireHostedFolderClient(client)
        guard let library = try existingManagedLibrary() else { return [] }
        return try await library.librarySources()
    }

    public func hostedFolderCheckpoint(sourceID: UUID, client: DaemonXPCClientIdentity) async throws -> PXECore.FolderReconciliationCheckpoint? {
        try await requireHostedFolderClient(client)
        return try await existingManagedLibrary()?.folderCheckpoint(sourceID: sourceID)
    }

    public func hostedFolderRunningGeneration(sourceID: UUID, client: DaemonXPCClientIdentity) async throws -> PXECore.FolderScanGeneration? {
        try await requireHostedFolderClient(client)
        return try await existingManagedLibrary()?.folderRunningGeneration(sourceID: sourceID)
    }

    public func hostedFolderPage(sourceID: UUID, revision: UInt64, cursor: PXECore.FolderObservationPageCursor?,
                                 query: String, limit: Int, client: DaemonXPCClientIdentity) async throws -> PXECore.FolderObservationPage {
        try await requireHostedFolderClient(client)
        guard let library = try existingManagedLibrary() else { throw ServiceError.invalidConfiguration("The managed library does not exist.") }
        return try await library.folderObservationPage(sourceID: sourceID, revision: revision, cursor: cursor, query: query, limit: limit)
    }

    private func hostedFolderMutation<T: Sendable>(target: String, client: DaemonXPCClientIdentity,
        abortingGeneration: Bool = false,
        operation: @Sendable (ManagedLibrary) async throws -> T) async throws -> T {
        guard client == inProcessClientIdentity else { throw ServiceError.leaseRejected }
        let authorization = try await ensureManagementPolicy().authorize(operationID: UUID(),
            operation: .changeLibraryConfiguration, target: target, client: client)
        try await acquireMutation(.configuringLibrary, authorization: authorization, client: client)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        // A cancelled scan must still retire its own unfinished generation.
        if !abortingGeneration { try requireMaintenanceAccess() }
        guard let library = try existingManagedLibrary() else { throw ServiceError.invalidConfiguration("The managed library does not exist.") }
        return try await operation(library)
    }

    public func hostedFolderBegin(_ generation: PXECore.FolderScanGeneration, oneTime: Bool,
                                  client: DaemonXPCClientIdentity) async throws -> PXECore.FolderScanGeneration {
        try generation.validate()
        return try await hostedFolderMutation(target: "folder-generation:\(generation.id.uuidString)", client: client) { library in
            try await library.beginFolderGeneration(generation, oneTime: oneTime)
        }
    }

    public func hostedFolderAppend(_ page: PXECore.FolderScanPage, client: DaemonXPCClientIdentity) async throws -> PXECore.FolderScanGeneration {
        try await hostedFolderMutation(target: "folder-page:\(page.generationID.uuidString)", client: client) { library in
            try await library.appendFolderPage(page)
        }
    }

    public func hostedFolderFinish(_ id: UUID, authority: PXECore.FolderSourceAuthority, at: Date,
                                   client: DaemonXPCClientIdentity) async throws -> PXECore.FolderScanCompletionReceipt {
        let result = try await hostedFolderMutation(target: "folder-completion:\(id.uuidString)", client: client) { library in
            try await library.finishFolderGeneration(id, authority: authority, at: at)
        }
        if result.didCommit { revision &+= 1; await recordRevisionChange() }
        return result.receipt
    }

    public func hostedFolderAbort(_ id: UUID, reason: PXECore.FolderScanTerminalReason,
                                  client: DaemonXPCClientIdentity) async throws {
        try await hostedFolderMutation(target: "folder-abort:\(id.uuidString)", client: client, abortingGeneration: true) { library in
            try await library.abortFolderGeneration(id, reason: reason)
        }
    }

    public func hostedFolderFailure(_ result: PXECore.LibrarySourceScanResult, client: DaemonXPCClientIdentity) async throws {
        try result.validateForPersistence()
        guard result.outcome == .failed, result.images.isEmpty else {
            throw ServiceError.invalidConfiguration("Folder observation may record only an empty failed scan through this adapter.")
        }
        try await hostedFolderMutation(target: "folder-failure:\(result.sourceID.uuidString)", client: client) { library in
            try await library.commitLibrarySourceScan(result)
        }
        revision &+= 1
        await recordRevisionChange()
    }

    private func upsertLibrarySource(
        _ source: PXECore.LibrarySource,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws {
        try source.validateForPersistence()
        let authorization = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .changeLibraryConfiguration,
            target: "library-source:\(source.id.uuidString)",
            client: client
        )
        try await acquireMutation(.configuringLibrary, authorization: authorization, client: client)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        try await ensureManagedLibrary().upsertLibrarySource(source)
        revision &+= 1
        await recordRevisionChange()
    }

    private func removeLibrarySource(
        _ sourceID: UUID,
        expectedRevision: UInt64,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws {
        let authorization = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .changeLibraryConfiguration,
            target: "library-source-removal:\(sourceID.uuidString)",
            client: client
        )
        try await acquireMutation(.configuringLibrary, authorization: authorization, client: client)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        guard let library = try existingManagedLibrary() else { return }
        _ = try await library.removeLibrarySource(id: sourceID, expectedRevision: expectedRevision)
        revision &+= 1
        await recordRevisionChange()
    }

    private func commitLibrarySourceScan(
        _ result: PXECore.LibrarySourceScanResult,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws {
        try result.validateForPersistence()
        let authorization = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .changeLibraryConfiguration,
            target: "library-source-scan:\(result.sourceID.uuidString)",
            client: client
        )
        try await acquireMutation(.configuringLibrary, authorization: authorization, client: client)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        guard let library = try existingManagedLibrary() else {
            throw ServiceError.invalidConfiguration("The managed library does not exist.")
        }
        try await library.commitLibrarySourceScan(result)
        revision &+= 1
        await recordRevisionChange()
    }

    private func pruneLibrarySourceDerivedCache(
        _ request: PXECore.LibrarySourceDerivedCachePruneRequest,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.LibrarySourceDerivedCachePruneResult {
        try request.validate()
        let authorization = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .changeLibraryConfiguration,
            target: "library-source-cache-prune:\(request.sourceID.uuidString)",
            client: client
        )
        try await acquireMutation(.configuringLibrary, authorization: authorization, client: client)
        defer { releaseMutation() }
        try authorizeLibraryMutation(client)
        guard let library = try existingManagedLibrary() else {
            throw ServiceError.invalidConfiguration("The managed library does not exist.")
        }
        guard let source = try await library.librarySources().first(where: { $0.id == request.sourceID }) else {
            throw ServiceError.invalidConfiguration("The selected source no longer exists.")
        }
        guard source.revision == request.expectedSourceRevision else {
            throw ServiceError.busy(retryAfterMilliseconds: 250)
        }
        let result = try await library.pruneLibrarySourceDerivedCache(request, commandID: operationID)
        revision &+= 1
        await recordRevisionChange()
        return result
    }

    private func authoritativeActiveWorkCount() async -> Int {
        let imports = importJobs.values.filter { $0.state == .running || $0.state == .queued }.count
        guard let backend = await coordinator?.snapshot() else { return imports }
        // A running data plane remains a conservative blocker even when current
        // telemetry has not observed a transfer yet; firmware traffic can begin
        // between observations.
        let unknownOnlineTransfers = backend.state == .running ? 1 : 0
        return imports + backend.activeSMBShares.count + unknownOnlineTransfers
    }

    private func runDiagnostics(_ proposed: DaemonDiagnosticPayload) async throws {
        try proposed.validate()
        let dnsmasqURL: URL
        var runtimeManifestFailure: String?
        do {
            dnsmasqURL = try await BundledComponentLocator(thirdPartyRoot: thirdPartyRoot).locateAndValidate().dnsmasq
        } catch {
            // Keep diagnostics useful when a different bundled component is
            // stale. The old Unavailable/dnsmasq sentinel hid the real
            // manifest failure behind a second, unrelated-looking error.
            runtimeManifestFailure = error.localizedDescription
            dnsmasqURL = thirdPartyRoot?.appendingPathComponent("dnsmasq")
                ?? baseRoot.appendingPathComponent("Unavailable/dnsmasq")
        }
        let ownedPorts = await ownedDiagnosticPorts()
        var reports = await diagnosticEngine.run(DiagnosticConfiguration(
            selectedInterface: proposed.selectedInterface,
            requiredPorts: [.udp(67), .udp(69), .udp(4011), .tcp(proposed.httpPort)],
            ownedPorts: ownedPorts,
            dnsmasqExecutable: dnsmasqURL,
            libraryRoot: library?.root
        ))
        if let runtimeManifestFailure {
            reports.append(BackendDiagnostic(
                id: "runtime-manifest",
                title: "Bundled runtime manifest",
                detail: runtimeManifestFailure,
                severity: .error,
                remediation: "Rebuild the app so every declared third-party payload hash matches its bytes."
            ))
        }
        let report = mapDiagnostics(reports)
        diagnosticReports = [report]
        revision &+= 1
        _ = await recordServiceEvent(.diagnosticCompleted(report), timestamp: report.generatedAt)
        await recordRevisionChange()
    }

    private func ownedDiagnosticPorts() async -> Set<PortProbe> {
        guard let coordinator else { return [] }
        let backend = await coordinator.snapshot()
        return Set(backend.services
            .filter { $0.lifecycle == .running }
            .flatMap(\.bindEndpoints)
            .compactMap { endpoint in
                switch endpoint.transport {
                case .tcp: PortProbe.tcp(endpoint.port)
                case .udp: PortProbe.udp(endpoint.port)
                case .system: nil
                }
            })
    }

    private func refreshExpiredSession() async {
        guard let coordinator else { return }
        let snapshot = await coordinator.snapshot()
        await recordBackendObservations(snapshot)
        if (snapshot.state == .idle || (snapshot.state == .failed && snapshot.lease == nil)), lease != nil {
            lease = nil
            owner = nil
            revision &+= 1
            await recordRevisionChange()
        }
        if snapshot.state == .idle, cleanupBlocked {
            cleanupBlocked = false
            lease = nil
            owner = nil
            revision &+= 1
            await recordRevisionChange()
        }
    }

    /// Hosted servicing remains unprivileged. These methods have no runner RPC
    /// or deployment side effect and preserve the current single library actor.
    public func windowsServicingStatus(client: DaemonXPCClientIdentity) async throws -> WindowsServicingWorkflowStatus {
        try await requireHostedFolderClient(client)
        let result = try await ensureWindowsServicingWorkflow().status()
        try await requireHostedFolderClient(client)
        return result
    }

    public func enrollWindowsServicingWorker(_ request: WindowsServicingEnrollmentRequest,
                                            client: DaemonXPCClientIdentity) async throws {
        try await hostedServicingMutation(target: "windows-worker-enroll", client: client) { workflow, validator in
            try await workflow.enroll(request, validateAuthority: validator)
        }
    }

    public func prepareWindowsServicingPlan(_ request: WindowsServicingPreparationRequest,
                                           client: DaemonXPCClientIdentity) async throws -> WindowsServicingPlanReview {
        try await hostedServicingMutation(target: "windows-servicing-review", client: client) { workflow, validator in
            try await workflow.prepare(request, validateAuthority: validator)
        }
    }

    public func startWindowsServicingPlan(planID: UUID, expectedManifestSHA256: String,
                                         client: DaemonXPCClientIdentity) async throws -> WindowsServicingCandidateReview {
        try await hostedServicingMutation(target: "windows-servicing:\(planID.uuidString)", client: client) { workflow, validator in
            try await workflow.start(planID: planID, expectedManifestSHA256: expectedManifestSHA256, validateAuthority: validator)
        }
    }

    public func cancelWindowsServicing(client: DaemonXPCClientIdentity) async throws {
        // Cancellation is cleanup of this app's already admitted physical job.
        // Owner changes cannot prevent that cleanup; another peer cannot request it.
        guard client == inProcessClientIdentity else { throw ServiceError.leaseRejected }
        try await ensureWindowsServicingWorkflow().cancel()
    }

    public func reconcileWindowsServicing(client: DaemonXPCClientIdentity) async throws {
        guard client == inProcessClientIdentity else { throw ServiceError.leaseRejected }
        // Reconciliation has no result/publication authority. It can only
        // confirm the exact retained worker's physical completion.
        try await ensureWindowsServicingWorkflow().reconcile()
    }

    public func windowsServicingCandidateURL(id: UUID, expectedSHA256: String,
                                            client: DaemonXPCClientIdentity) async throws -> URL {
        try await requireHostedFolderClient(client)
        let result = try await ensureWindowsServicingWorkflow().candidateURL(id: id, expectedSHA256: expectedSHA256)
        try await requireHostedFolderClient(client)
        return result
    }

    func prepareCandidateForQualification(id: UUID, expectedOutputSHA256: String, expectedReceiptSHA256: String,
                                         client: DaemonXPCClientIdentity) async throws -> VerifiedWindowsServicingCandidate {
        try await hostedServicingMutation(target: "windows-derivative-qualification:\(id.uuidString)", client: client) { workflow, validator in
            try await workflow.prepareCandidateForQualification(id: id, expectedOutputSHA256: expectedOutputSHA256,
                expectedReceiptSHA256: expectedReceiptSHA256, validateAuthority: validator)
        }
    }

    public func discardWindowsServicingCandidate(id: UUID, expectedSHA256: String,
                                                client: DaemonXPCClientIdentity) async throws {
        try await hostedServicingMutation(target: "windows-candidate-discard:\(id.uuidString)", client: client) { workflow, validator in
            try await workflow.discardCandidate(id: id, expectedSHA256: expectedSHA256, validateAuthority: validator)
        }
    }

    private func hostedServicingMutation<T: Sendable>(
        target: String, client: DaemonXPCClientIdentity,
        operation: @Sendable (WindowsServicingWorkflow, @escaping @Sendable () async throws -> Void) async throws -> T
    ) async throws -> T {
        guard client == inProcessClientIdentity, client.effectiveUserIdentifier > 0 else { throw ServiceError.leaseRejected }
        let grant = try await ensureManagementPolicy().authorize(operationID: UUID(),
            operation: .changeLibraryConfiguration, target: target, client: client)
        try await acquireMutation(.configuringLibrary, authorization: grant, client: client)
        let workflow: WindowsServicingWorkflow
        do {
            try authorizeLibraryMutation(client)
            try requireMaintenanceAccess()
            workflow = try ensureWindowsServicingWorkflow()
            hostedMutationCount += 1
            releaseMutation()
        } catch { releaseMutation(); throw error }
        defer { hostedMutationCount -= 1 }
        // Private remote servicing owns its own journal/admission. Holding the
        // shared PXE mutation queue for DISM would prevent timely listener Stop.
        // Current namespace and grant fences replace that unnecessary lock.
        let validator: @Sendable () async throws -> Void = {
            try await self.validateHostedServicingGrant(grant, client: client)
        }
        try await validator()
        let result = try await operation(workflow, validator)
        try await validator()
        revision &+= 1; await recordRevisionChange()
        return result
    }
    public func prepareWindowsDriverArchiveExtraction(_ request: WindowsDriverArchivePreparationRequest,
        client: DaemonXPCClientIdentity) async throws -> WindowsDriverArchivePlanReview {
        try await hostedServicingMutation(target: "windows-driver-archive-review", client: client) { workflow, validator in
            try await workflow.prepareWindowsDriverArchiveExtraction(request, validateAuthority: validator)
        }
    }
    public func startWindowsDriverArchiveExtraction(planID: UUID, expectedRequestSHA256: String,
        client: DaemonXPCClientIdentity) async throws -> WindowsDriverExtractedSourceReview {
        try await hostedServicingMutation(target: "windows-driver-archive:\(planID.uuidString)", client: client) { workflow, validator in
            try await workflow.startWindowsDriverArchiveExtraction(planID: planID, expectedRequestSHA256: expectedRequestSHA256,
                validateAuthority: validator)
        }
    }
    public func adoptExtractedWindowsDriverSource(sourceID: UUID, expectedReceiptSHA256: String,
        client: DaemonXPCClientIdentity) async throws -> PXECore.WindowsDriverSourceRecord {
        try await hostedServicingMutation(target: "windows-extracted-source-adopt:\(sourceID.uuidString)", client: client) { workflow, validator in
            try await workflow.adoptExtractedWindowsDriverSource(sourceID: sourceID, expectedReceiptSHA256: expectedReceiptSHA256,
                validateAuthority: validator)
        }
    }
    public func prepareExtractedWindowsDriverPackage(sourceID: UUID, expectedReceiptSHA256: String, infRelativePath: String,
        client: DaemonXPCClientIdentity) async throws -> URL {
        try await hostedServicingMutation(target: "windows-extracted-package:\(sourceID.uuidString)", client: client) { workflow, validator in
            try await workflow.prepareExtractedWindowsDriverPackage(sourceID: sourceID, expectedReceiptSHA256: expectedReceiptSHA256,
                infRelativePath: infRelativePath, validateAuthority: validator)
        }
    }
    public func discardExtractedWindowsDriverSource(sourceID: UUID, expectedReceiptSHA256: String,
        client: DaemonXPCClientIdentity) async throws {
        try await hostedServicingMutation(target: "windows-extracted-source-discard:\(sourceID.uuidString)", client: client) { workflow, validator in
            try await workflow.discardExtractedWindowsDriverSource(sourceID: sourceID, expectedReceiptSHA256: expectedReceiptSHA256,
                validateAuthority: validator)
        }
    }
    private func validateHostedServicingGrant(_ grant: ManagementAuthorizationGrant,
                                            client: DaemonXPCClientIdentity) async throws {
        guard client == inProcessClientIdentity else { throw ServiceError.leaseRejected }
        try await ensureManagementPolicy().revalidate(grant, client: client)
        try authorizeLibraryMutation(client)
    }
    private func ensureWindowsServicingWorkflow() throws -> WindowsServicingWorkflow {
        guard geteuid() > 0 else { throw ServiceError.leaseRejected }
        if let windowsServicingWorkflow { return windowsServicingWorkflow }
        let library = try ensureManagedLibrary()
        let workflow = try WindowsServicingWorkflow(library: library,
            root: baseRoot.appendingPathComponent("WindowsServicing", isDirectory: true))
        windowsServicingWorkflow = workflow
        return workflow
    }

    private func ensureManagedLibrary() throws -> ManagedLibrary {
        if let library { return library }
        let libraryRoot = baseRoot.appendingPathComponent("Library", isDirectory: true)
        // The base root and Library are the shared traversal boundary for
        // privilege-dropped data-plane children (HTTP server, dnsmasq). They
        // must keep the group-execute mode established by prepareRoots();
        // downgrading them to daemon-private 0700 makes the asset root
        // invisible to those children.
        try createManagedDirectory(baseRoot, mode: 0o710)
        try createManagedDirectory(libraryRoot, mode: 0o710)
        let library = try ManagedLibrary(
            root: libraryRoot,
            gemmaClassifier: gemmaClassifier,
            gemmaAuditRecorder: ensureServiceEventJournal(),
            expectedOwnerUID: resolvedLibraryOwnerUID(libraryRoot: libraryRoot),
            alternateOwnerUID: geteuid()
        )
        self.library = library
        return library
    }

    /// Phase-C ownership: the library root belongs to the operator once a
    /// start client has been admitted. Before the first start the root may
    /// already carry an operator-adopted owner, so requests that touch the
    /// library outside a start (snapshots, listings) resolve the expected
    /// owner from the root itself instead of assuming the daemon's euid.
    private func resolvedLibraryOwnerUID(libraryRoot: URL) -> uid_t? {
        if let dataRootOperatorUserID { return dataRootOperatorUserID }
        var metadata = stat()
        guard lstat(libraryRoot.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR else {
            return nil
        }
        return metadata.st_uid
    }

    /// Read-only hint for the hosting app before a manual update check.
    /// Never create a manager or recover queued jobs here. Installation still
    /// requires an authoritative maintenance Stop.
    public func hasUnsettledHostedDownloads() async -> Bool {
        guard let downloadManager else { return false }
        return await downloadManager.hasUnsettledWork
    }

    private func ensureDownloadManager() throws -> DownloadManager {
        if let downloadManager { return downloadManager }
        let library = try ensureManagedLibrary()
        let manager = try DownloadManager(
            libraryRoot: library.root,
            library: library,
            transport: downloadTransport,
            descriptorImporter: { [weak self] input, _, artifact, operationID in
                guard let self else {
                    throw ServiceError.invalidConfiguration("The download import runtime is unavailable.")
                }
                return try await self.importVerifiedDownload(
                    from: input,
                    artifact: artifact,
                    operationID: operationID
                )
            }
        )
        downloadManager = manager
        return manager
    }

    private func importVerifiedDownload(
        from input: FileHandle,
        artifact: PXECore.DownloadProviderArtifact,
        operationID: UUID
    ) async throws -> ManagedBootImage {
        let library = try ensureManagedLibrary()
        let publicationRequired = try await publicationContext(for: library) != nil
        if publicationRequired {
            _ = try await reconcileLibraryOperationsIfRequired(library)
        }
        let image = try await library.importISO(
            fromReadOnlyFileHandle: input,
            originalFilename: artifact.filename,
            options: ImportOptions(preferredDisplayName: artifact.displayName),
            operationID: operationID,
            publicationRequired: publicationRequired,
            expectedDownload: artifact
        )
        if publicationRequired {
            _ = try await reconcileLibraryOperationsIfRequired(library)
        }
        await recordCatalogOperation(library: library, id: operationID)
        revision &+= 1
        await recordRevisionChange()
        return image
    }

    @discardableResult
    private func reconcileLibraryOperationsIfRequired(
        _ library: ManagedLibrary
    ) async throws -> [LibraryOperationRecord] {
        guard let context = try await publicationContext(for: library) else {
            return await library.operationRecords(includeTerminal: false)
        }
        let libraryRoot = library.root
        let remaining = try await library.reconcileOperations(publish: { catalog, record in
            let profiles = try await library.catalogMetadataSnapshot().profiles
            let publication = try await self.publishOperation(
                library: library,
                publisher: context.publisher,
                catalog: catalog,
                profiles: profiles,
                operationID: record.id,
                serverAddress: context.serverAddress,
                httpPort: context.httpPort,
                libraryRoot: libraryRoot,
                record: record
            )
            await self.coordinator?.updateActiveGeneration(publication.generationID)
            await self.recordActiveDeploymentPublication(publication)
            return publication
        })
        return remaining
    }

    /// Publishes a durable operation through the authenticated source lease
    /// when one is present. The cache projection is pinned only for the
    /// publication transaction; successful activation releases the lease and
    /// a failed transaction revokes it, while the generation remains the only
    /// data-plane authority after publication.
    private func publishOperation(
        library: ManagedLibrary,
        publisher: BootScriptPublisher,
        catalog: ImageCatalog,
        profiles: [PXECore.BootProfile],
        operationID: UUID,
        serverAddress: String,
        httpPort: Int,
        libraryRoot: URL,
        record: LibraryOperationRecord
    ) async throws -> LibraryOperationPublicationReceipt {
        var leaseID: UUID?
        do {
            if let lease = record.referencedImagePreparationRequest?.sourceLease,
               let image = catalog.images.first(where: { $0.id == record.imageID }),
               !(await publisher.hasPublicationSourceURL(for: image.id)) {
                let sourceURL = try await library.preparePublicationSourceFile(
                    image: image,
                    lease: lease
                )
                await publisher.setPublicationSourceURLs([image.id: sourceURL])
                leaseID = lease.leaseID
            }
            let receipt = try await Self.publishOperation(
                publisher: publisher,
                catalog: catalog,
                profiles: profiles,
                operationID: operationID,
                serverAddress: serverAddress,
                httpPort: httpPort,
                libraryRoot: libraryRoot
            )
            await publisher.clearPublicationSourceURLs()
            if let leaseID {
                try await library.releaseSourceLease(leaseID)
            }
            return receipt
        } catch {
            await publisher.clearPublicationSourceURLs()
            if let leaseID {
                try? await library.revokeSourceLease(leaseID)
            }
            throw error
        }
    }

    /// Refreshes every enabled watched folder through the injected bounded
    /// scanner, commits in deterministic source order, then re-reads the exact
    /// persisted source/observation authority used by catalogue publication.
    private func refreshCataloguePublicationInput(
        library: ManagedLibrary,
        admittedStopGeneration: UInt64
    ) async throws -> CataloguePublicationInput {
        let refresh = librarySourceRefresh
        let sources = Self.orderedLibrarySources(try await library.librarySources())
        for source in sources where source.isEnabled {
            try Task.checkCancellation()
            guard stopGeneration == admittedStopGeneration else {
                throw CancellationError()
            }
            let result = try await refresh(source)
            guard result.sourceID == source.id,
                  result.expectedSourceRevision == source.revision else {
                throw ServiceError.invalidConfiguration(
                    "A watched-folder refresh did not return its exact source revision."
                )
            }
            try result.validateForPersistence()
            guard stopGeneration == admittedStopGeneration else {
                throw CancellationError()
            }
            try await library.commitLibrarySourceScan(result)
        }
        guard stopGeneration == admittedStopGeneration else {
            throw CancellationError()
        }
        return try await persistedCataloguePublicationInput(library: library)
    }

    /// Reads only persisted, path-free watched-folder metadata. An inspection
    /// whose source revision or observation fingerprint no longer matches is
    /// downgraded to unavailable before it reaches the menu publisher.
    private func persistedCataloguePublicationInput(
        library: ManagedLibrary
    ) async throws -> CataloguePublicationInput {
        let sources = Self.orderedLibrarySources(try await library.librarySources())
            .filter(\.isEnabled)
        var discoveries: [PXECore.DiscoveredLibraryImage] = []
        discoveries.reserveCapacity(min(
            PXECore.LibrarySourceScanResult.maximumImages,
            sources.count * 8
        ))
        for source in sources {
            var observed = try await library.discoveredLibraryImages(
                sourceID: source.id,
                limit: PXECore.LibrarySourceScanResult.maximumImages
            )
            guard discoveries.count <= PXECore.LibrarySourceScanResult.maximumImages - observed.count else {
                throw ServiceError.invalidConfiguration(
                    "The enabled watched folders exceed the bounded boot catalogue size."
                )
            }
            for index in observed.indices {
                guard observed[index].sourceID == source.id else {
                    throw ServiceError.invalidConfiguration(
                        "A persisted watched-folder observation has mismatched source authority."
                    )
                }
                try observed[index].validateForPersistence()
                let inspection = observed[index].discoveryInspection
                if inspection.state == .inspected,
                   (inspection.sourceRevision != source.revision
                    || (try? inspection.validate(for: observed[index])) == nil) {
                    observed[index].discoveryInspection = .unavailable
                }
            }
            discoveries.append(contentsOf: observed)
        }
        discoveries.sort { lhs, rhs in
            if lhs.sourceID != rhs.sourceID {
                return lhs.sourceID.uuidString < rhs.sourceID.uuidString
            }
            let comparison = lhs.relativePath.localizedCaseInsensitiveCompare(rhs.relativePath)
            return comparison == .orderedSame
                ? lhs.id.uuidString < rhs.id.uuidString
                : comparison == .orderedAscending
        }
        return CataloguePublicationInput(sources: sources, discoveries: discoveries)
    }

    private nonisolated static func orderedLibrarySources(
        _ sources: [PXECore.LibrarySource]
    ) -> [PXECore.LibrarySource] {
        sources.sorted { lhs, rhs in
            let leftOrder = lhs.sortOrder ?? Int64.max
            let rightOrder = rhs.sortOrder ?? Int64.max
            if leftOrder != rightOrder { return leftOrder < rightOrder }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    private func publicationContext(for library: ManagedLibrary) async throws -> PublicationContext? {
        let libraryRoot = library.root
        let configuredContext: PublicationContext? = {
            guard let publisher, let configuration = serviceConfiguration else { return nil }
            return PublicationContext(
                publisher: publisher,
                serverAddress: configuration.serverAddress.rawValue,
                httpPort: configuration.httpPort
            )
        }()
        let probePublisher = configuredContext?.publisher ?? BootScriptPublisher(libraryRoot: libraryRoot)
        guard let active = try await probePublisher.validatedActivePublication() else {
            return configuredContext
        }
        if let configuredContext {
            let configuredEndpoint = try PXECore.HTTPServerEndpoint(
                address: PXECore.IPv4Address(configuredContext.serverAddress),
                port: configuredContext.httpPort
            )
            guard active.endpoint == configuredEndpoint else {
                throw ServiceError.invalidConfiguration(
                    "The durable Active boot endpoint does not match the running service configuration."
                )
            }
            return configuredContext
        }
        let identity = try serviceIdentityResolver.resolve()
        guard probePublisher.trustedReaderGroupID == identity.groupID else {
            throw ServiceError.invalidConfiguration(
                "The retained boot generation is not assigned to the dedicated _pxestudio group."
            )
        }
        return PublicationContext(
            publisher: probePublisher,
            serverAddress: active.endpoint.address.rawValue,
            httpPort: active.endpoint.port
        )
    }

    /// Clears the publisher's short-lived source map and releases the cache
    /// lease that kept a reference-in-place projection pinned. Process exit
    /// uses revocation so a future runtime cannot replay an abandoned session.
    private func cleanupPublicationSessions(revoking: Bool) async throws {
        await publisher?.clearPublicationSourceURLs()
        guard let library, !activePublicationLeaseIDs.isEmpty else {
            activePublicationLeaseIDs.removeAll(keepingCapacity: true)
            return
        }
        let leaseIDs = activePublicationLeaseIDs
        for leaseID in leaseIDs {
            if revoking {
                try await library.revokeSourceLease(leaseID)
            } else {
                try await library.releaseSourceLease(leaseID)
            }
        }
        activePublicationLeaseIDs.subtract(leaseIDs)
    }

    private func stopLazyPublicationControl() async {
        lazyPublicationStopping = true
        automaticWindowsCaptureScope = nil
        automaticWindowsCaptureInterfaceBinding = nil
        let neighborWaiters = windowsCaptureNeighborAdmissionWaiters.values.flatMap { $0 }
        windowsCaptureNeighborAdmissionWaiters.removeAll()
        for waiter in neighborWaiters { waiter.resume() }
        if let selectionCoordinator = lazyPublicationSelectionCoordinator {
            await selectionCoordinator.invalidateSelections()
        }
        lazyPublicationControlServer?.stop()
        lazyPublicationControlServer = nil
        lazyPublicationSelectionCoordinator = nil
        lazyCatalogueGenerationID = nil
        lazySelectionOverlay.removeAll(keepingCapacity: true)
    }

    private func releaseLazyPreparedGenerations() async {
        let ownership = activePreparedGenerations.drain()
        guard let publisher else { return }
        for entry in ownership {
            for _ in 0..<entry.count {
                await publisher.releasePreparedGeneration(entry.generationID)
            }
        }
    }

    private func handleLazyPublicationControl(
        _ request: LazyPublicationControlRequest
    ) async -> LazyPublicationControlResponse {
        let unavailable: (String) -> LazyPublicationControlResponse = { reason in
            LazyPublicationControlResponse(outcome: .unavailable(reason: reason))
        }
        guard !lazyPublicationStopping,
              let selectionCoordinator = lazyPublicationSelectionCoordinator,
              let publisher,
              lazyCatalogueGenerationID == request.catalogueGenerationID,
              activeDeploymentRunIdentity?.publicationGenerationID == request.catalogueGenerationID else {
            return unavailable("The active catalogue changed. Reload the IPXease menu.")
        }
        do {
            let entry = try await publisher.activeCatalogueEntry(
                catalogueGenerationID: request.catalogueGenerationID,
                capabilityToken: request.capabilityToken
            )
            guard entry.isSelectable,
                  entry.selectionCapability?.token == request.capabilityToken,
                  let client = await resolveCurrentLazyClient(address: request.clientAddress),
                  automaticWindowsCaptureScope.map({ scope in
                      entry.profile.map { scope.matches(reference: $0) } == true
                  }) ?? true else {
                return unavailable(
                    "An authoritative current PXE client session is required for preparation."
                )
            }
            guard !lazyPublicationStopping,
                  lazyPublicationSelectionCoordinator === selectionCoordinator,
                  lazyCatalogueGenerationID == request.catalogueGenerationID,
                  activeDeploymentRunIdentity?.publicationGenerationID == request.catalogueGenerationID else {
                return unavailable("The active catalogue changed. Reload the IPXease menu.")
            }
            let outcome = await selectionCoordinator.outcome(
                for: request,
                clientBinding: client.binding
            )
            guard !lazyPublicationStopping,
                  lazyPublicationSelectionCoordinator === selectionCoordinator,
                  lazyCatalogueGenerationID == request.catalogueGenerationID,
                  activeDeploymentRunIdentity?.publicationGenerationID == request.catalogueGenerationID else {
                return unavailable("The active catalogue changed. Reload the IPXease menu.")
            }
            updateLazySelectionOverlay(
                request: request,
                clientBinding: client.binding,
                outcome: outcome
            )
            return LazyPublicationControlResponse(outcome: outcome)
        } catch {
            return unavailable("The catalogue selection is no longer active.")
        }
    }

    private func currentAutomaticWindowsNeighborScope() -> DaemonAutomaticWindowsNeighborScope? {
        guard !lazyPublicationStopping,
              let capture = automaticWindowsCaptureScope,
              let binding = automaticWindowsCaptureInterfaceBinding,
              let configuration = serviceConfiguration,
              configuration.interfaceName == binding.interfaceName,
              configuration.serverAddress.rawValue == binding.address,
              configuration.subnet.description == "\(binding.network)/\(binding.prefixLength)",
              let owner, qualificationCaptureOwner == owner,
              coordinator != nil,
              let lease, lease.ownerPID == owner.processIdentifier,
              lease.expiresAt > Date(),
              telemetryMonitoringStartedAt != nil,
              telemetryDiscontinuity == nil,
              let generationID = lazyCatalogueGenerationID,
              let deploymentRun = activeDeploymentRunIdentity,
              deploymentRun.publicationGenerationID == generationID else { return nil }
        return DaemonAutomaticWindowsNeighborScope(
            capture: capture, deploymentRun: deploymentRun, owner: owner,
            interfaceBinding: binding, stopGeneration: stopGeneration
        )
    }

    /// The split runner lane has no local DHCP telemetry. For its one explicit
    /// hardware test, the actual HTTP peer can instead be observed in the OS
    /// Ethernet-neighbor table. The privileged credential broker independently
    /// verifies the same MAC before handing credentials to WinPE.
    private func resolveCurrentLazyClient(address: String) async -> AuthoritativeLazyClient? {
        if currentOwnedLocalTestNeighborScope() != nil {
            if let client = await resolveOwnedLocalTestNeighbor(address: address) { return client }
            if let existing = authoritativeLazyClient(address: address), localTestTelemetryOwners[existing.sessionID] == nil {
                return existing
            }
            return nil
        }
        guard automaticWindowsCaptureInterfaceBinding != nil else {
            return authoritativeLazyClient(address: address)
        }
        guard let scope = currentAutomaticWindowsNeighborScope(),
              let addressValue = try? PXECore.IPv4Address(address) else { return nil }
        do {
            // Re-resolve the selected wired interface before and after the
            // bounded kernel lookup; a removed or changed interface fails shut.
            guard try interfaceResolver.resolve(
                interfaceName: scope.interfaceBinding.interfaceName,
                address: scope.interfaceBinding.address
            ) == scope.interfaceBinding,
                  let binding = try await windowsCaptureNeighborResolver.resolve(
                    address: address, binding: scope.interfaceBinding
                  ),
                  scope == currentAutomaticWindowsNeighborScope(),
                  try interfaceResolver.resolve(
                    interfaceName: scope.interfaceBinding.interfaceName,
                    address: scope.interfaceBinding.address
                  ) == scope.interfaceBinding else { return nil }
            try Task.checkCancellation()
            let octets = stride(from: 0, to: binding.count, by: 2).map { offset in
                let start = binding.index(binding.startIndex, offsetBy: offset)
                let end = binding.index(start, offsetBy: 2)
                return String(binding[start..<end])
            }
            let mac = try PXECore.MACAddress(octets.joined(separator: ":"))
            // Several HTTP polls may observe the same new MAC before the
            // first session write finishes. Reserve its identity before that
            // await so one real peer cannot create duplicate active sessions.
            let admissionKeys = ["ip:\(address)", "mac:\(binding)"]
            while let blockedKey = admissionKeys.first(where: { windowsCaptureNeighborAdmissions[$0] != nil }) {
                guard (windowsCaptureNeighborAdmissionWaiters[blockedKey]?.count ?? 0) < 64 else { return nil }
                await withCheckedContinuation { continuation in
                    windowsCaptureNeighborAdmissionWaiters[blockedKey, default: []].append(continuation)
                }
                try Task.checkCancellation()
                guard scope == currentAutomaticWindowsNeighborScope() else { return nil }
            }
            let admissionID = UUID()
            for key in admissionKeys { windowsCaptureNeighborAdmissions[key] = admissionID }
            defer {
                for key in admissionKeys where windowsCaptureNeighborAdmissions[key] == admissionID {
                    windowsCaptureNeighborAdmissions.removeValue(forKey: key)
                    let waiters = windowsCaptureNeighborAdmissionWaiters.removeValue(forKey: key) ?? []
                    for waiter in waiters { waiter.resume() }
                }
            }
            guard scope == currentAutomaticWindowsNeighborScope() else { return nil }
            let currentSessions = telemetrySessions.values.filter {
                $0.endedAt == nil && $0.deploymentRun == scope.deploymentRun
            }
            guard !currentSessions.contains(where: {
                ($0.client.ipAddress == addressValue && $0.client.macAddress != mac)
                    || ($0.client.macAddress == mac
                        && $0.client.ipAddress != nil && $0.client.ipAddress != addressValue)
            }) else { return nil }
            let observedAt = Date()
            guard let sessionID = await ensureTelemetrySession(
                macAddress: mac, observedAt: observedAt,
                discoveryStage: .ipxeMenu,
                discoveryMessage: "HTTP menu peer observed in the selected Ethernet interface's kernel neighbor table."
            ),
                  scope == currentAutomaticWindowsNeighborScope(),
                  await updateTelemetrySession(
                    id: sessionID, observedAt: observedAt, proposedStage: .ipxeMenu,
                    ipAddress: addressValue,
                    message: "HTTP menu selection matched the current Ethernet neighbor."
                  ),
                  scope == currentAutomaticWindowsNeighborScope(),
                  try interfaceResolver.resolve(
                    interfaceName: scope.interfaceBinding.interfaceName,
                    address: scope.interfaceBinding.address
                  ) == scope.interfaceBinding,
                  let client = authoritativeLazyClient(address: address),
                  client.binding == binding else { return nil }
            return client
        } catch { return nil }
    }

    private func currentOwnedLocalTestNeighborScope() -> OwnedLocalTestClientScope? {
        guard let scope = localTestClientScope, !lazyPublicationStopping,
              owner == scope.authority.owner, stopGeneration == scope.authority.stopGeneration,
              lease?.id == scope.authority.localLeaseID,
              lease.map({ $0.expiresAt > Date() }) == true,
              activeDeploymentRunIdentity == scope.authority.deploymentRun,
              lazyCatalogueGenerationID == scope.authority.deploymentRun.publicationGenerationID,
              scope.hardDeadline > Date(),
              (try? localTestProcessIdentityResolver(scope.physicalClientIdentity.processIdentifier)) == scope.physicalClientIdentity,
              serviceConfiguration?.interfaceName == scope.authority.interfaceBinding.interfaceName,
              serviceConfiguration?.serverAddress.rawValue == scope.authority.interfaceBinding.address,
              serviceConfiguration?.httpPort == scope.authority.httpPort,
              telemetryMonitoringStartedAt != nil, telemetryDiscontinuity == nil else { return nil }
        return scope
    }

    /// The actual menu TCP peer must resolve to the unique MAC granted to the
    /// registered virtual client. This is kernel-neighbor evidence, not DHCPACK.
    private func resolveOwnedLocalTestNeighbor(address: String) async -> AuthoritativeLazyClient? {
        guard let scope = currentOwnedLocalTestNeighborScope(),
              let ip = try? PXECore.IPv4Address(address) else { return nil }
        let canonical = scope.canonicalMAC.replacingOccurrences(of: ":", with: "")
        do {
            let binding = scope.authority.interfaceBinding
            guard try interfaceResolver.resolve(interfaceName: binding.interfaceName, address: binding.address) == binding,
                  let observed = try await windowsCaptureNeighborResolver.resolve(address: address, binding: binding),
                  observed == canonical, scope == currentOwnedLocalTestNeighborScope(),
                  try interfaceResolver.resolve(interfaceName: binding.interfaceName, address: binding.address) == binding else { return nil }
            let keys = ["ip:\(address)", "mac:\(canonical)"]
            while let blocked = keys.first(where: { windowsCaptureNeighborAdmissions[$0] != nil }) {
                guard (windowsCaptureNeighborAdmissionWaiters[blocked]?.count ?? 0) < 64 else { return nil }
                await withCheckedContinuation { windowsCaptureNeighborAdmissionWaiters[blocked, default: []].append($0) }
                try Task.checkCancellation()
                guard scope == currentOwnedLocalTestNeighborScope() else { return nil }
            }
            let admission = UUID()
            for key in keys { windowsCaptureNeighborAdmissions[key] = admission }
            defer {
                for key in keys where windowsCaptureNeighborAdmissions[key] == admission {
                    windowsCaptureNeighborAdmissions.removeValue(forKey: key)
                    for waiter in windowsCaptureNeighborAdmissionWaiters.removeValue(forKey: key) ?? [] { waiter.resume() }
                }
            }
            let mac = try PXECore.MACAddress(scope.canonicalMAC)
            guard !telemetrySessions.values.contains(where: {
                $0.endedAt == nil && $0.deploymentRun == scope.authority.deploymentRun
                && (($0.client.ipAddress == ip && $0.client.macAddress != mac)
                    || ($0.client.macAddress == mac && $0.client.ipAddress != nil && $0.client.ipAddress != ip))
            }), scope == currentOwnedLocalTestNeighborScope() else { return nil }
            let observedAt = Date()
            guard let id = await ensureTelemetrySession(macAddress: mac, observedAt: observedAt,
                discoveryStage: .ipxeMenu,
                discoveryMessage: "Owned local Test Boot HTTP peer matched the helper-granted MAC in the kernel neighbor table."),
                  scope == currentOwnedLocalTestNeighborScope() else { return nil }
            localTestTelemetryOwners[id] = scope.authority.sessionID
            guard await updateTelemetrySession(id: id, observedAt: observedAt, proposedStage: .ipxeMenu,
                ipAddress: ip, message: "Current local Test Boot menu selection matched its registered bridge and kernel neighbor."),
                  scope == currentOwnedLocalTestNeighborScope(),
                  try interfaceResolver.resolve(interfaceName: binding.interfaceName, address: binding.address) == binding,
                  let client = authoritativeLazyClient(address: address), client.binding == canonical else { return nil }
            return client
        } catch { return nil }
    }

    /// Resolves network identity only from the live helper-owned deployment
    /// run. Dictionary indexes are checked after a complete scan so duplicate
    /// IP or MAC evidence fails closed instead of silently choosing one row.
    private func authoritativeLazyClient(
        address: String,
        observedAt: Date = Date()
    ) -> AuthoritativeLazyClient? {
        guard telemetryMonitoringStartedAt != nil,
              telemetryDiscontinuity == nil,
              let deploymentRun = activeDeploymentRunIdentity,
              let ipAddress = try? PXECore.IPv4Address(address) else { return nil }
        let candidates = telemetrySessions.values.filter { session in
            session.endedAt == nil
                && session.deploymentRun == deploymentRun
                && session.client.ipAddress == ipAddress
        }
        guard candidates.count == 1,
              let session = candidates.first,
              let lastActivity = telemetrySessionLastActivity[session.id],
              lastActivity <= observedAt,
              observedAt.timeIntervalSince(lastActivity) <= Self.sessionInactivityInterval,
              telemetrySessionByIP[ipAddress] == session.id,
              telemetrySessionByMAC[session.client.macAddress] == session.id else {
            return nil
        }
        if localTestTelemetryOwners[session.id] != nil {
            guard let scope = currentOwnedLocalTestNeighborScope(),
                  localTestTelemetryOwners[session.id] == scope.authority.sessionID,
                  session.client.macAddress.rawValue.lowercased() == scope.canonicalMAC else { return nil }
        }
        let matchingMAC = telemetrySessions.values.filter { candidate in
            candidate.endedAt == nil
                && candidate.deploymentRun == deploymentRun
                && candidate.client.macAddress == session.client.macAddress
        }
        guard matchingMAC.count == 1 else { return nil }
        let binding = session.client.macAddress.rawValue
            .lowercased()
            .replacingOccurrences(of: ":", with: "")
        guard binding.count == 12,
              binding.allSatisfy({
                  ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "f")
              }) else { return nil }
        return AuthoritativeLazyClient(sessionID: session.id, binding: binding)
    }

    private func updateLazySelectionOverlay(
        request: LazyPublicationControlRequest,
        clientBinding: String,
        outcome: PXECore.BootCatalogueSelectionOutcome
    ) {
        let key = LazySelectionOverlayKey(
            catalogueGenerationID: request.catalogueGenerationID,
            capabilityToken: request.capabilityToken,
            clientBinding: clientBinding
        )
        lazySelectionOverlay[key] = switch outcome {
        case .preparing:
            .preparing
        case .loaded(let identity, _):
            .loaded(identity)
        case .unavailable(let reason):
            .unavailable(reason: Self.safeLazyUnavailableReason(reason))
        }
        revision &+= 1
    }

    private func retireLazyPublicationSelection(
        _ retirement: LazyPublicationSelectionRetirement
    ) async {
        if retirement.removesSelectionState {
            let key = LazySelectionOverlayKey(
                catalogueGenerationID: retirement.catalogueGenerationID,
                capabilityToken: retirement.capabilityToken,
                clientBinding: retirement.clientBinding
            )
            if lazySelectionOverlay.removeValue(forKey: key) != nil {
                revision &+= 1
            }
        }
        guard let generationID = retirement.preparedGenerationID,
              activePreparedGenerations.consumeRetirement(generationID) else {
            return
        }
        await publisher?.releasePreparedGeneration(generationID)
    }

    private func prepareLazyPublicationSelection(
        _ request: LazyPublicationControlRequest,
        clientBinding: String
    ) async throws -> LazyPublicationPreparationResult {
        let admittedStopGeneration = stopGeneration
        let captureScope = automaticWindowsCaptureScope
        let derivative = qualificationWindowsDerivative
        var attachedSource: PreparedAttachedPublicationSource?
        var windowsPreparation: (
            manager: WindowsInstallSessionManager,
            publisher: BootScriptPublisher,
            coordinator: PXEServiceCoordinator?,
            receipt: WindowsInstallSessionPreparationReceipt
        )?
        var windowsRollbackFailure: Error?
        var capacityReservation: BootPayloadStorageReservation?
        var retainedPreparedGenerationID: UUID?
        do {
            guard !lazyPublicationStopping,
                  lazyCatalogueGenerationID == request.catalogueGenerationID,
                  activeDeploymentRunIdentity?.publicationGenerationID
                    == request.catalogueGenerationID,
                  let publisher,
                  let library,
                  let configuration = serviceConfiguration,
                  let windowsInstallSessions,
                  let client = await resolveCurrentLazyClient(address: request.clientAddress),
                  client.binding == clientBinding else {
                throw ServiceError.invalidConfiguration(
                    "The authoritative client or catalogue generation changed."
                )
            }
            let entry = try await publisher.activeCatalogueEntry(
                catalogueGenerationID: request.catalogueGenerationID,
                capabilityToken: request.capabilityToken
            )
            guard let reference = entry.profile,
                  let capability = entry.selectionCapability,
                  capability.token == request.capabilityToken,
                  capability.generationID == request.catalogueGenerationID else {
                throw ServiceError.invalidConfiguration(
                    "The selected capability is not bound to a boot profile."
                )
            }
            guard captureScope == automaticWindowsCaptureScope,
                  captureScope.map({ $0.matches(reference: reference) }) ?? true else {
                throw ServiceError.invalidConfiguration("The selected client or profile is outside this hardware test.")
            }
            try await validateCurrentWindowsDerivative(derivative, admittedStopGeneration: admittedStopGeneration)
            let catalog = try await library.catalogSnapshot()
            let metadata = try await library.catalogMetadataSnapshot()
            guard let profile = metadata.profiles.first(where: { $0.id == reference.profileID }),
                  profile.revision == reference.revision,
                  profile.isEnabled,
                  profile.imageID == reference.media.imageID,
                  let image = catalog.images.first(where: { $0.id == reference.media.imageID }),
                  image.state == .ready,
                  image.sha256 == reference.media.contentSHA256,
                  image.byteCount == reference.media.byteCount,
                  captureScope.map({ $0.matches(profile: profile, image: image) }) ?? true else {
                throw ServiceError.invalidConfiguration(
                    "The selected profile or verified media changed."
                )
            }
            if case .unattended = reference.mode {
                guard profile.installMode == .automated,
                      profile.automatedInstall != nil,
                      profile.unattendedPayload != nil else {
                    throw ServiceError.invalidConfiguration(
                        "The unattended profile no longer has its exact typed recipe and answer payload."
                    )
                }
            }

            let exactCatalog = ImageCatalog(
                schemaVersion: catalog.schemaVersion,
                revision: catalog.revision,
                images: [image]
            )
            if let budget = bootPayloadStorageBudget {
                let logicalBytes = try BootScriptPublisher.worstCaseSnapshotByteCount(
                    for: exactCatalog, windowsServicingDerivative: try derivative?.binding
                )
                let (reservationBytes, overflow) = logicalBytes.addingReportingOverflow(
                    16 * 1_024 * 1_024
                )
                guard !overflow else {
                    throw BootPayloadStorageBudgetError.capacityExceeded
                }
                capacityReservation = try await budget.reserve(
                    ownerID: "runtime-selection-admission",
                    chargeID: UUID().uuidString.lowercased(),
                    kind: .preparedGeneration,
                    maximumPhysicalBytes: reservationBytes
                )
            }

            switch reference.media.authority {
            case .managedLibrary:
                break
            case .attachedSource(let sourceID, let observationID, let sourceRevision):
                attachedSource = try await library.prepareAttachedPublicationSource(
                    imageID: image.id,
                    sourceID: sourceID,
                    observationID: observationID,
                    expectedSourceRevision: sourceRevision,
                    expectedContentSHA256: reference.media.contentSHA256,
                    expectedByteCount: reference.media.byteCount,
                    sessionID: client.sessionID
                )
                await publisher.setPublicationSourceURLs([image.id: attachedSource!.fileURL])
            }

            if reference.mediaFamily == .windows {
                guard windowsSMBAdmissionProviderOverride != nil,
                      profile.windowsSMBMode == .authenticatedSession,
                      image.storedFilename != nil else {
                    throw ServiceError.invalidConfiguration(
                        "The required privileged client-bound Windows source provider is unavailable for this media."
                    )
                }
                let receipt = try await windowsInstallSessions.prepareAdditional(
                    image: image,
                    serverAddress: configuration.serverAddress.rawValue,
                    clientBinding: clientBinding
                )
                windowsPreparation = (
                    manager: windowsInstallSessions,
                    publisher: publisher,
                    coordinator: coordinator,
                    receipt: receipt
                )
                try await Self.reconcileWindowsPublicationContexts(
                    manager: windowsInstallSessions,
                    publisher: publisher,
                    coordinator: coordinator
                )
            }

            try Task.checkCancellation()
            let confirmedClient = await resolveCurrentLazyClient(address: request.clientAddress)
            guard stopGeneration == admittedStopGeneration,
                  !lazyPublicationStopping,
                  captureScope == automaticWindowsCaptureScope,
                  confirmedClient?.binding == clientBinding else {
                throw CancellationError()
            }
            if let captureScope {
                let currentCatalog = try await library.catalogSnapshot()
                let currentMetadata = try await library.catalogMetadataSnapshot()
                let currentClient = await resolveCurrentLazyClient(address: request.clientAddress)
                guard let currentImage = currentCatalog.images.first(where: { $0.id == captureScope.imageID }),
                      let currentProfile = currentMetadata.profiles.first(where: { $0.id == captureScope.profileID }),
                      captureScope.matches(profile: currentProfile, image: currentImage),
                      captureScope == automaticWindowsCaptureScope,
                      stopGeneration == admittedStopGeneration,
                      !lazyPublicationStopping,
                      currentClient?.binding == clientBinding else {
                    throw ServiceError.invalidConfiguration("The exact hardware-test source or profile changed during preparation.")
                }
            }

            try await validateCurrentWindowsDerivative(derivative, admittedStopGeneration: admittedStopGeneration)
            guard lazyCatalogueGenerationID == request.catalogueGenerationID,
                  activeDeploymentRunIdentity?.publicationGenerationID == request.catalogueGenerationID else {
                throw CancellationError()
            }

            // The publisher owns and commits the authoritative prepared-
            // generation charge. Release this pre-source admission token just
            // before entering that atomic publisher transaction.
            if let reservation = capacityReservation,
               let budget = bootPayloadStorageBudget {
                budget.cancel(reservation)
                capacityReservation = nil
            }
            let selection = try await publisher.publishPreparedSelection(
                catalog: catalog,
                profile: profile,
                catalogueGenerationID: request.catalogueGenerationID,
                capabilityRoute: "/\(capability.selectionPath.rawValue)",
                clientBinding: clientBinding,
                serverAddress: configuration.serverAddress.rawValue,
                httpPort: configuration.httpPort,
                minimumFreeSpaceReserve: 0
            )
            try await validateCurrentWindowsDerivative(derivative, admittedStopGeneration: admittedStopGeneration)
            try await publisher.retainPreparedGeneration(selection.generationID)
            activePreparedGenerations.recordRetain(selection.generationID)
            retainedPreparedGenerationID = selection.generationID
            await publisher.clearPublicationSourceURLs()
            if let preparedSource = attachedSource {
                try await library.releasePreparedAttachedPublicationSource(preparedSource)
                attachedSource = nil
            }
            let identity = try PXECore.BootCataloguePayloadIdentity(
                profile: reference,
                preparedPayloadSHA256: selection.preparedPayloadSHA256
            )
            let scriptPath = try PXECore.ManagedRelativePath(
                String(selection.scriptRoute.drop(while: { $0 == "/" }))
            )
            let result = LazyPublicationPreparationResult.loaded(
                generationID: selection.generationID,
                identity: identity,
                bootScriptPath: scriptPath
            )
            // The coordinator now owns the receipt and will retire it on TTL,
            // capacity eviction, invalidation, or a stale completion.
            retainedPreparedGenerationID = nil
            return result
        } catch {
            if let capacityReservation {
                bootPayloadStorageBudget?.cancel(capacityReservation)
            }
            if let generationID = retainedPreparedGenerationID,
               activePreparedGenerations.consumeRetirement(generationID) {
                await publisher?.releasePreparedGeneration(generationID)
            }
            await publisher?.clearPublicationSourceURLs()
            if let attachedSource, let library {
                try? await library.releasePreparedAttachedPublicationSource(
                    attachedSource,
                    revokingSourceLease: true
                )
            }
            if let windowsPreparation {
                do {
                    try await windowsPreparation.manager.rollback(windowsPreparation.receipt)
                } catch {
                    windowsRollbackFailure = error
                }
                do {
                    try await Self.reconcileWindowsPublicationContexts(
                        manager: windowsPreparation.manager,
                        publisher: windowsPreparation.publisher,
                        coordinator: windowsPreparation.coordinator
                    )
                } catch {
                    if windowsRollbackFailure == nil {
                        windowsRollbackFailure = error
                    }
                }
            }
            let reason: String
            if windowsRollbackFailure != nil {
                reason = "The failed Windows source session could not be cleaned up completely."
            } else if error is CancellationError {
                reason = "Preparation was cancelled because the service stopped."
            } else if error is BootPayloadStorageBudgetError {
                reason = "Protected storage capacity is unavailable for this selection."
            } else if error is WindowsSMBSessionAdmissionFailure {
                reason = "The required client-bound Windows source session could not be established safely."
            } else {
                reason = "The selected source or profile changed and could not be prepared safely."
            }
            updateLazySelectionOverlay(
                request: request,
                clientBinding: clientBinding,
                outcome: .unavailable(reason: reason)
            )
            return .unavailable(reason: reason)
        }
    }

    @discardableResult
    nonisolated static func reconcileWindowsPublicationContexts(
        manager: WindowsInstallSessionManager,
        publisher: BootScriptPublisher,
        coordinator: PXEServiceCoordinator?
    ) async throws -> [UUID: WindowsBootPublicationContext] {
        for _ in 0..<8 {
            let contexts = await manager.activeContexts()
            await publisher.replaceWindowsPublicationContexts(with: contexts)
            await coordinator?.updateHelperOwnedSMBContexts(contexts)
            guard await manager.activeContexts() == contexts else { continue }
            var authoritative: [UUID: WindowsBootPublicationContext] = [:]
            for context in contexts {
                authoritative[context.imageID] = context
            }
            return authoritative
        }
        throw ServiceError.busy(retryAfterMilliseconds: 250)
    }

    private nonisolated static func safeLazyUnavailableReason(_ value: String) -> String {
        let normalized = value.unicodeScalars.map { scalar -> Character in
            scalar.value >= 32 && scalar.value != 127 ? Character(scalar) : " "
        }
        let trimmed = String(normalized).trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty
            ? "The selected media could not be prepared safely."
            : String(trimmed.prefix(512))
    }

    private func applyingLazySelectionOverlay(
        to snapshot: PXECore.BootMenuPublicationSnapshot,
        observedAt: Date
    ) throws -> PXECore.BootMenuPublicationSnapshot {
        guard let catalogue = snapshot.catalogue else { return snapshot }
        let entries = try catalogue.entries.map { entry -> PXECore.BootCatalogueEntry in
            guard let profile = entry.profile,
                  let capability = entry.selectionCapability else { return entry }
            let states = lazySelectionOverlay
                .filter { key, _ in
                    key.catalogueGenerationID == catalogue.generationID
                        && key.capabilityToken == capability.token
                }
                .sorted { $0.key.clientBinding < $1.key.clientBinding }
                .map { $0.value }
            let state: PXECore.BootCatalogueCacheState
            if let loaded = states.first(where: {
                if case .loaded = $0 { return true }
                return false
            }) {
                state = loaded
            } else if states.contains(where: {
                if case .preparing = $0 { return true }
                return false
            }) {
                state = .preparing
            } else if let unavailable = states.first(where: {
                if case .unavailable = $0 { return true }
                return false
            }) {
                state = unavailable
            } else {
                state = entry.cacheState
            }
            return try PXECore.BootCatalogueEntry(
                profile: profile,
                title: entry.title,
                subtitle: entry.subtitle,
                cacheState: state,
                selectionCapability: state.isSelectable ? capability : nil
            )
        }
        var result = snapshot
        result.catalogue = try PXECore.BootCatalogueSnapshot(
            generationID: catalogue.generationID,
            revision: catalogue.revision,
            entries: entries,
            observedAt: observedAt
        )
        result.observedAt = observedAt
        return result
    }

    private nonisolated static func publishOperation(
        publisher: BootScriptPublisher,
        catalog: ImageCatalog,
        profiles: [PXECore.BootProfile]?,
        operationID: UUID,
        serverAddress: String,
        httpPort: Int,
        libraryRoot: URL
    ) async throws -> LibraryOperationPublicationReceipt {
        let publication = try await publisher.publish(
            catalog: catalog,
            profiles: profiles,
            serverAddress: serverAddress,
            httpPort: httpPort,
            operationID: operationID
        )
        guard publication.payloadsAreSelfContained else {
            throw ServiceError.invalidConfiguration(
                "The publisher did not prove that retained boot payloads are generation-local."
            )
        }
        try HTTPContentPermissionEnforcer.enforce(at: libraryRoot)
        return LibraryOperationPublicationReceipt(
            generationID: publication.generationID,
            previousGenerationID: publication.previousGenerationID,
            catalogRevision: publication.catalogRevision,
            payloadsAreSelfContained: true
        )
    }

    /// Records a run only for a live local coordinator. Durable publication may
    /// also occur while the service is offline; that must not manufacture a
    /// deployment lifetime in retained telemetry.
    private func recordActiveDeploymentPublication(
        _ publication: LibraryOperationPublicationReceipt
    ) {
        guard coordinator != nil,
              serviceConfiguration != nil,
              let catalogRevision = publication.catalogRevision else { return }
        activeDeploymentRunIdentity = PXECore.DeploymentRunIdentity(
            serviceInstanceID: instanceID,
            publicationGenerationID: publication.generationID,
            catalogRevision: catalogRevision
        )
    }

    private func beginDataPlaneObservationCapture(
        library: ManagedLibrary,
        tftpRoot: URL
    ) async throws -> BoundedDataPlaneObservationIngress {
        if telemetryIngress != nil || telemetryDrainTask != nil {
            await finishDataPlaneObservationCapture(
                endingSessions: true,
                reason: "PXE service observation restarted."
            )
        }
        closeFailureInsightAdmission()
        try await hydrateTelemetrySessionsIfNeeded(library: library)
        telemetryDiscontinuity = nil
        let priorSessionsClosed = await endActiveTelemetrySessions(
            reason: "The previous PXE service observation ended before this daemon started."
        )

        // A new failure-audit authority opens only after all prior deterministic
        // sessions have been durably closed. Telemetry may continue in an
        // unavailable state when closure failed, but the audit stays shut.
        if priorSessionsClosed, telemetryDiscontinuity == nil {
            openFailureInsightAdmission()
        }

        let startedAt = Date()
        telemetryMonitoringStartedAt = startedAt
        telemetryLastObservedAt = startedAt
        telemetryTFTPRoot = tftpRoot.standardizedFileURL
        throughputSnapshotValue = PXECore.ThroughputSnapshot()
        throughputLastObservedAt = nil
        throughputRateObservedAt = nil
        activeHTTPTransferCount = 0

        let streamPair = AsyncStream.makeStream(
            of: DataPlaneRuntimeObservation.self,
            bufferingPolicy: .bufferingNewest(BoundedDataPlaneObservationIngress.maximumBufferedObservations)
        )
        let ingress = BoundedDataPlaneObservationIngress(continuation: streamPair.continuation)
        let runtime = self
        let drainTask = Task.detached {
            for await observation in streamPair.stream {
                if ingress.takeDroppedObservationCount() > 0 {
                    await runtime.noteTelemetryDiscontinuity(
                        "Data-plane observations were dropped; live session and transfer telemetry is incomplete."
                    )
                }
                await runtime.consumeDataPlaneObservation(observation)
            }
            if ingress.takeDroppedObservationCount() > 0 {
                await runtime.noteTelemetryDiscontinuity(
                    "Data-plane observations were dropped; live session and transfer telemetry is incomplete."
                )
            }
        }
        telemetryIngress = ingress
        telemetryDrainTask = drainTask
        return ingress
    }

    private func finishDataPlaneObservationCapture(
        endingSessions: Bool,
        reason: String
    ) async {
        // Close session-failure audit admission before finishing ingress.
        // Observations already accepted by the bounded stream still drain
        // deterministically, but cannot schedule a failure audit after Stop.
        closeFailureInsightAdmission()
        let ingress = telemetryIngress
        let drainTask = telemetryDrainTask
        telemetryIngress = nil
        telemetryDrainTask = nil
        ingress?.finish()
        await drainTask?.value
        if ingress?.takeDroppedObservationCount() ?? 0 > 0 {
            await noteTelemetryDiscontinuity(
                "Data-plane observations were dropped; live session and transfer telemetry is incomplete."
            )
        }
        if endingSessions {
            _ = await endActiveTelemetrySessions(reason: reason)
        }
        if telemetryMonitoringStartedAt != nil {
            telemetryLastObservedAt = Date()
        }
        telemetryMonitoringStartedAt = nil
        telemetryTFTPRoot = nil
        activeHTTPTransferCount = 0
        throughputSnapshotValue.activeHTTPConnections = 0
    }

    private func hydrateTelemetrySessionsIfNeeded(library: ManagedLibrary) async throws {
        guard !telemetrySessionsHydrated else { return }
        // An initial read can suspend while another refresh closes a
        // session. Serialize hydration and legacy advice scrubbing with
        // persistence so a late read cannot reopen an ended row.
        await acquireTelemetrySessionPersistence()
        defer { releaseTelemetrySessionPersistence() }
        guard !telemetrySessionsHydrated else { return }
        let persistedSessions = try await library.recentClientSessions(
            limit: Self.maximumRecentSessions
        )
        var sessions: [PXECore.ClientSession] = []
        sessions.reserveCapacity(persistedSessions.count)
        for var session in persistedSessions {
            if session.failureInsight != nil {
                // Earlier candidates may have persisted advisory output. Scrub
                // it with an exact session upsert before any runtime projection;
                // deterministic events and all other session fields stay field-
                // for-field equivalent under the typed contract. A failed scrub
                // aborts hydration, so stale advice is never exposed.
                session.failureInsight = nil
                try session.validateForPersistence()
                let mutation = PXECore.CatalogMetadataMutation.upsertSession(session)
                let receipt = try await library.applyCatalogMetadataMutation(mutation)
                try receipt.validate(for: mutation)
            }
            sessions.append(session)
        }
        telemetrySessions.removeAll(keepingCapacity: true)
        telemetrySessionOrder.removeAll(keepingCapacity: true)
        telemetrySessionByMAC.removeAll(keepingCapacity: true)
        telemetrySessionByIP.removeAll(keepingCapacity: true)
        telemetrySessionLastActivity.removeAll(keepingCapacity: true)

        for var session in sessions {
            if session.events.count > Self.maximumSessionEvents {
                session.events = Array(session.events.suffix(Self.maximumSessionEvents))
            }
            telemetrySessions[session.id] = session
            telemetrySessionOrder.append(session.id)
            let lastActivity = session.endedAt
                ?? session.events.max(by: { $0.sequence < $1.sequence })?.timestamp
                ?? session.startedAt
            telemetrySessionLastActivity[session.id] = lastActivity
            if session.endedAt == nil {
                if telemetrySessionByMAC[session.client.macAddress] == nil {
                    telemetrySessionByMAC[session.client.macAddress] = session.id
                }
                if let ipAddress = session.client.ipAddress,
                   telemetrySessionByIP[ipAddress] == nil {
                    telemetrySessionByIP[ipAddress] = session.id
                }
            }
        }
        telemetrySessionsHydrated = true
    }

    private func consumeDataPlaneObservation(_ observation: DataPlaneRuntimeObservation) async {
        guard telemetryMonitoringStartedAt != nil else { return }
        let observedAt = Date()
        telemetryLastObservedAt = observedAt
        await expireInactiveTelemetrySessions(at: observedAt)

        switch observation {
        case .dnsmasq(let observation):
            await consumeDNSMasqObservation(observation, observedAt: observedAt)
        case .http(let record):
            do {
                try record.validate()
            } catch {
                await noteTelemetryDiscontinuity(
                    "The HTTP worker emitted an invalid telemetry record; live telemetry is incomplete."
                )
                return
            }
            await consumeHTTPObservation(record, observedAt: observedAt)
        }
    }

    private func consumeDNSMasqObservation(
        _ observation: DNSMasqRuntimeObservation,
        observedAt: Date
    ) async {
        switch observation {
        case .gap:
            await noteTelemetryDiscontinuity(
                "dnsmasq output was dropped before it could be normalized; live telemetry is incomplete."
            )
        case .discovered(let macAddress):
            _ = await ensureTelemetrySession(macAddress: macAddress, observedAt: observedAt)
        case .offered(let macAddress, let ipAddress):
            guard let sessionID = await ensureTelemetrySession(
                macAddress: macAddress,
                observedAt: observedAt
            ) else { return }
            _ = await updateTelemetrySession(
                id: sessionID,
                observedAt: observedAt,
                proposedStage: .proxyDHCPOffered,
                ipAddress: ipAddress,
                message: "Proxy DHCP offered a boot endpoint."
            )
        case .acknowledged(let macAddress, let ipAddress, let hostName):
            guard let sessionID = await ensureTelemetrySession(
                macAddress: macAddress,
                observedAt: observedAt
            ) else { return }
            _ = await updateTelemetrySession(
                id: sessionID,
                observedAt: observedAt,
                proposedStage: .proxyDHCPOffered,
                ipAddress: ipAddress,
                hostName: hostName,
                message: "Proxy DHCP acknowledged the client."
            )
        case .tftpCompleted(let ipAddress, let absolutePath):
            guard let tftpRoot = telemetryTFTPRoot,
                  let byteCount = Self.verifiedTFTPByteCount(
                    absolutePath: absolutePath,
                    root: tftpRoot
                  ) else {
                await noteTelemetryDiscontinuity(
                    "A TFTP completion could not be verified inside the managed bootstrap root."
                )
                return
            }
            let sessionID = telemetrySessionByIP[ipAddress]
            if let sessionID {
                _ = await updateTelemetrySession(
                    id: sessionID,
                    observedAt: observedAt,
                    proposedStage: .tftpBootstrap,
                    addedBytes: byteCount,
                    message: "TFTP bootstrap transfer completed."
                )
            }
            throughputSnapshotValue.totalBytesServed = Self.addingWithoutOverflow(
                throughputSnapshotValue.totalBytesServed,
                byteCount
            )
            throughputLastObservedAt = observedAt
            revision &+= 1
            _ = await recordServiceEvent(
                .transferObserved(.init(
                    transport: .tftp,
                    sessionID: sessionID,
                    bytesTransferred: byteCount,
                    elapsedNanoseconds: nil,
                    activeTransferCount: nil
                )),
                timestamp: observedAt
            )
            await recordRevisionChange()
        }
    }

    private func consumeHTTPObservation(
        _ record: HTTPTransferTelemetryRecord,
        observedAt: Date
    ) async {
        if record.phase == .gap {
            await noteTelemetryDiscontinuity(
                "The HTTP worker dropped transfer records; live telemetry is incomplete."
            )
            return
        }

        activeHTTPTransferCount = record.activeTransferCount
        throughputSnapshotValue.activeHTTPConnections = record.activeTransferCount
        throughputLastObservedAt = observedAt
        let ipAddress = record.remoteAddress.flatMap { try? PXECore.IPv4Address($0) }
        let sessionID = ipAddress.flatMap { telemetrySessionByIP[$0] }
        let sessionStage: PXECore.ClientSessionStage? = switch record.resource?.kind {
        case .menu, .imageScript: .ipxeMenu
        case .asset: .transferringAssets
        case .unattended: .installerStarted
        case nil: nil
        }
        let message: String = switch record.phase {
        case .started: "HTTP boot-resource transfer started."
        case .completed: "HTTP boot-resource transfer completed."
        case .failed: "HTTP boot-resource transfer failed."
        case .gap: "HTTP transfer telemetry is incomplete."
        }

        var observedImageID = record.resource?.imageID
        var observedProfileID: UUID?
        if record.phase == .completed,
           let profileID = record.resource?.profileID {
            do {
                guard let library,
                      let profile = try await library.catalogMetadataSnapshot().profiles.first(where: {
                          $0.id == profileID
                      }) else {
                    throw ServiceError.invalidConfiguration(
                        "The observed boot profile is absent from the durable catalog."
                    )
                }
                observedImageID = profile.imageID
                observedProfileID = profileID
            } catch {
                await noteTelemetryDiscontinuity(
                    "A completed profile-script transfer could not be correlated with the durable catalog."
                )
            }
        }

        var deterministicSessionPersisted = false
        if let sessionID {
            deterministicSessionPersisted = await updateTelemetrySession(
                id: sessionID,
                observedAt: observedAt,
                proposedStage: sessionStage,
                imageID: observedImageID,
                profileID: observedProfileID,
                addedBytes: record.phase == .completed ? record.bytesTransferred : 0,
                message: message,
                alwaysAppendEvent: record.phase == .failed
            )
        }

        switch record.phase {
        case .started:
            revision &+= 1
            await recordRevisionChange()
        case .completed:
            throughputSnapshotValue.totalBytesServed = Self.addingWithoutOverflow(
                throughputSnapshotValue.totalBytesServed,
                record.bytesTransferred
            )
            if let rate = record.completedRate(receivedAt: observedAt, replacing: throughputRateObservedAt) {
                throughputSnapshotValue.bytesPerSecond = rate.bytesPerSecond
                throughputRateObservedAt = rate.observedAt
            }
            revision &+= 1
            _ = await recordServiceEvent(
                .transferObserved(.init(
                    transport: .http,
                    sessionID: sessionID,
                    bytesTransferred: record.bytesTransferred,
                    elapsedNanoseconds: record.elapsedNanoseconds,
                    activeTransferCount: record.activeTransferCount
                )),
                timestamp: observedAt
            )
            await recordRevisionChange()
        case .failed:
            revision &+= 1
            let transferEventPersisted = await recordServiceEvent(
                .transferObserved(.init(
                    transport: .http,
                    sessionID: sessionID,
                    bytesTransferred: 0,
                    elapsedNanoseconds: record.elapsedNanoseconds,
                    activeTransferCount: record.activeTransferCount
                )),
                timestamp: observedAt
            )
            if !transferEventPersisted {
                deterministicEventHistoryFailure =
                    "Deterministic event history is incomplete: an HTTP transfer failure event could not be durably confirmed."
            }
            await recordRevisionChange()
            // Both the deterministic session row and typed transfer event are
            // durable before the model-not-invoked audit is admitted.
            if let sessionID,
               deterministicSessionPersisted,
               transferEventPersisted {
                await scheduleFailureInsightIfNeeded(
                    for: sessionID,
                    observedAt: observedAt
                )
            }
        case .gap:
            break
        }
    }

    private func ensureTelemetrySession(
        macAddress: PXECore.MACAddress,
        observedAt: Date,
        discoveryStage: PXECore.ClientSessionStage = .discovered,
        discoveryMessage: String = "Client discovered by proxy DHCP."
    ) async -> UUID? {
        if let sessionID = telemetrySessionByMAC[macAddress],
           telemetrySessions[sessionID]?.endedAt == nil {
            if telemetrySessions[sessionID]?.deploymentRun == activeDeploymentRunIdentity {
                telemetrySessionLastActivity[sessionID] = observedAt
                return sessionID
            }
            guard await endTelemetrySessionForDeploymentRunChange(
                id: sessionID,
                observedAt: observedAt
            ) else { return nil }
        }

        if telemetrySessions.count >= Self.maximumRecentSessions {
            let removableID: UUID
            if let endedID = telemetrySessionOrder.reversed().first(where: {
                telemetrySessions[$0]?.endedAt != nil
            }) {
                removableID = endedID
            } else {
                guard let oldestID = telemetrySessionOrder.last,
                      var oldest = telemetrySessions[oldestID] else { return nil }
                let endedAt = max(
                    observedAt,
                    oldest.events.max(by: { $0.sequence < $1.sequence })?.timestamp ?? oldest.startedAt
                )
                let sequence = (oldest.events.map(\.sequence).max() ?? 0) &+ 1
                oldest.endedAt = endedAt
                let event = PXECore.ClientSessionEvent(
                    sequence: sequence,
                    timestamp: endedAt,
                    stage: oldest.stage,
                    message: "Client-session tracking rotated the oldest active record at capacity."
                )
                if oldest.events.count >= Self.maximumSessionEvents {
                    oldest.events.removeFirst(oldest.events.count - Self.maximumSessionEvents + 1)
                }
                oldest.events.append(event)
                guard await persistTelemetrySession(
                    oldest,
                    newEvent: event,
                    observedAt: endedAt
                ) else {
                    return nil
                }
                removableID = oldestID
            }
            telemetrySessions.removeValue(forKey: removableID)
            telemetrySessionLastActivity.removeValue(forKey: removableID)
            telemetrySessionOrder.removeAll { $0 == removableID }
        }

        let event = PXECore.ClientSessionEvent(
            sequence: 1,
            timestamp: observedAt,
            stage: discoveryStage,
            message: discoveryMessage
        )
        let session = PXECore.ClientSession(
            client: PXECore.ClientIdentity(macAddress: macAddress),
            startedAt: observedAt,
            stage: discoveryStage,
            events: [event],
            deploymentRun: activeDeploymentRunIdentity
        )
        guard await persistTelemetrySession(session, newEvent: event, observedAt: observedAt) else {
            return nil
        }
        return session.id
    }

    /// A client observed after an Active-generation change belongs to a new
    /// deployment run even when its MAC address is unchanged. Close the prior
    /// record without inventing success or failure, then let the caller create
    /// a new immutable session identity.
    private func endTelemetrySessionForDeploymentRunChange(
        id: UUID,
        observedAt: Date
    ) async -> Bool {
        guard var session = telemetrySessions[id], session.endedAt == nil else { return false }
        let timestamp = max(
            observedAt,
            session.events.max(by: { $0.sequence < $1.sequence })?.timestamp ?? session.startedAt
        )
        let nextSequence = (session.events.map(\.sequence).max() ?? 0).addingReportingOverflow(1)
        guard !nextSequence.overflow else {
            await noteTelemetryDiscontinuity("A client-session event sequence exhausted its bounded range.")
            return false
        }
        session.endedAt = timestamp
        let event = PXECore.ClientSessionEvent(
            sequence: nextSequence.partialValue,
            timestamp: timestamp,
            stage: session.stage,
            message: "Session observation closed because the daemon activated a different immutable boot publication."
        )
        if session.events.count >= Self.maximumSessionEvents {
            session.events.removeFirst(session.events.count - Self.maximumSessionEvents + 1)
        }
        session.events.append(event)
        return await persistTelemetrySession(session, newEvent: event, observedAt: timestamp)
    }

    @discardableResult
    private func updateTelemetrySession(
        id: UUID,
        observedAt: Date,
        proposedStage: PXECore.ClientSessionStage? = nil,
        ipAddress: PXECore.IPv4Address? = nil,
        hostName: String? = nil,
        imageID: UUID? = nil,
        profileID: UUID? = nil,
        addedBytes: Int64 = 0,
        message: String,
        alwaysAppendEvent: Bool = false
    ) async -> Bool {
        guard var next = telemetrySessions[id], next.endedAt == nil else { return false }
        var changed = false
        if let proposedStage,
           Self.sessionStageRank(proposedStage) > Self.sessionStageRank(next.stage) {
            next.stage = proposedStage
            changed = true
        }
        if let ipAddress, next.client.ipAddress != ipAddress {
            next.client.ipAddress = ipAddress
            changed = true
        }
        if let hostName, next.client.hostName != hostName {
            next.client.hostName = hostName
            changed = true
        }
        if let imageID, next.imageID != imageID {
            next.imageID = imageID
            changed = true
        }
        if let profileID, next.profileID != profileID {
            next.profileID = profileID
            changed = true
        }
        if addedBytes > 0 {
            next.bytesTransferred = Self.addingWithoutOverflow(next.bytesTransferred, addedBytes)
            changed = true
        }
        guard changed || alwaysAppendEvent else {
            telemetrySessionLastActivity[id] = observedAt
            return true
        }
        let nextSequence = (next.events.map(\.sequence).max() ?? 0).addingReportingOverflow(1)
        guard !nextSequence.overflow else {
            await noteTelemetryDiscontinuity("A client-session event sequence exhausted its bounded range.")
            return false
        }
        let timestamp = max(
            observedAt,
            next.events.max(by: { $0.sequence < $1.sequence })?.timestamp ?? next.startedAt
        )
        let event = PXECore.ClientSessionEvent(
            sequence: nextSequence.partialValue,
            timestamp: timestamp,
            stage: next.stage,
            message: message
        )
        if next.events.count >= Self.maximumSessionEvents {
            next.events.removeFirst(next.events.count - Self.maximumSessionEvents + 1)
        }
        next.events.append(event)
        return await persistTelemetrySession(next, newEvent: event, observedAt: timestamp)
    }

    /// Session-failure inference is disabled in this release. No configured
    /// classifier object or dynamic assistance binding is consulted, and no
    /// session stage, error text, profile name, or other client evidence leaves
    /// deterministic session authority. The optional terminal audit is
    /// explicitly model-not-invoked and coalesced while its append is pending.
    private func scheduleFailureInsightIfNeeded(
        for sessionID: UUID,
        observedAt: Date
    ) async {
        guard telemetryDiscontinuity == nil,
              openFailureInsightAdmissionEpoch != nil,
              recordsSessionFailureModelNotInvokedAudit,
              let session = telemetrySessions[sessionID],
              session.failureInsight == nil,
              Self.sessionStageRank(session.stage) >= Self.sessionStageRank(.tftpBootstrap),
              !pendingFailureInsightAuditSessionIDs.contains(sessionID) else { return }

        let token = FailureInsightAuditToken(
            attemptID: UUID(),
            sessionID: sessionID,
            observedAt: observedAt
        )
        await enqueueFailureInsightAudit(
            token: token,
            result: .failedClosed(modelWasInvoked: false),
            coalescingSessionID: sessionID
        )
    }

    private func openFailureInsightAdmission() {
        guard telemetryDiscontinuity == nil,
              openFailureInsightAdmissionEpoch == nil else { return }
        failureInsightAdmissionEpoch &+= 1
        openFailureInsightAdmissionEpoch = failureInsightAdmissionEpoch
    }

    private func closeFailureInsightAdmission() {
        failureInsightAdmissionEpoch &+= 1
        openFailureInsightAdmissionEpoch = nil
    }

    private func enqueueFailureInsightAudit(
        token: FailureInsightAuditToken,
        result: GemmaAdvisoryAuditTerminalResult,
        coalescingSessionID: UUID? = nil
    ) async {
        guard !pendingFailureInsightAuditAttemptIDs.contains(token.attemptID) else { return }
        if let coalescingSessionID,
           pendingFailureInsightAuditSessionIDs.contains(coalescingSessionID) {
            return
        }
        guard pendingFailureInsightAudits.count < Self.maximumPendingFailureInsightAudits else {
            // Audit saturation must never poison deterministic telemetry. The
            // fixed queue is sized to retained session authority; exhaustion is
            // surfaced as a sticky advisory-only discontinuity.
            await noteAdvisoryAuditDiscontinuity(
                cause: .queueCapacityExceeded,
                observedAt: token.observedAt
            )
            return
        }

        pendingFailureInsightAudits.append(PendingFailureInsightAudit(
            attemptID: token.attemptID,
            sessionID: token.sessionID,
            result: result,
            observedAt: token.observedAt,
            coalescingSessionID: coalescingSessionID
        ))
        pendingFailureInsightAuditAttemptIDs.insert(token.attemptID)
        if let coalescingSessionID {
            pendingFailureInsightAuditSessionIDs.insert(coalescingSessionID)
        }
        maximumObservedPendingFailureInsightAuditCount = max(
            maximumObservedPendingFailureInsightAuditCount,
            pendingFailureInsightAudits.count
        )
        startFailureInsightAuditDrainIfNeeded()
    }

    private func startFailureInsightAuditDrainIfNeeded() {
        guard failureInsightAuditDrainTask == nil,
              !pendingFailureInsightAudits.isEmpty else { return }
        let runtime = self
        failureInsightAuditDrainTask = Task {
            await runtime.drainPendingFailureInsightAudits()
        }
    }

    private func drainPendingFailureInsightAudits() async {
        while let request = pendingFailureInsightAudits.first {
            let recorded = await recordGemmaAdvisoryAudit(
                attemptID: request.attemptID,
                subject: .clientSession(sessionID: request.sessionID),
                operation: .sessionFailureSuggestion,
                result: request.result,
                modelIdentity: nil,
                timestamp: request.observedAt
            )
            if !recorded {
                await noteAdvisoryAuditDiscontinuity(
                    cause: .terminalAppendUnconfirmed,
                    observedAt: request.observedAt
                )
            }
            guard pendingFailureInsightAudits.first?.attemptID == request.attemptID else {
                continue
            }
            pendingFailureInsightAudits.removeFirst()
            pendingFailureInsightAuditAttemptIDs.remove(request.attemptID)
            if let coalescingSessionID = request.coalescingSessionID {
                pendingFailureInsightAuditSessionIDs.remove(coalescingSessionID)
            }
        }
        failureInsightAuditDrainTask = nil
    }

    private func noteAdvisoryAuditDiscontinuity(
        cause: ServiceEventJournal.AdvisoryAuditDiscontinuityCause,
        observedAt: Date
    ) async {
        guard advisoryAuditDiscontinuity == nil else { return }
        do {
            let marker = try await ensureServiceEventJournal()
                .markAdvisoryAuditDiscontinuity(
                    cause: cause,
                    observedAt: observedAt
                )
            advisoryAuditDiscontinuityAuthorityEpoch &+= 1
            advisoryAuditDiscontinuity = marker
            advisoryAuditDiscontinuityHydrated = true
            advisoryAuditDiscontinuityPersistenceFailure = nil
            revision &+= 1
        } catch {
            advisoryAuditDiscontinuityAuthorityEpoch &+= 1
            advisoryAuditDiscontinuityPersistenceFailure =
                "Advisory history is incomplete, but its durable discontinuity marker could not be confirmed."
            noteEventPipelineFailure(error)
        }
    }

    private func hydrateAdvisoryAuditDiscontinuityIfNeeded() async {
        guard !advisoryAuditDiscontinuityHydrated else { return }
        if advisoryAuditDiscontinuityHydrationInProgress {
            await withCheckedContinuation { continuation in
                advisoryAuditDiscontinuityHydrationWaiters.append(continuation)
            }
            return
        }
        advisoryAuditDiscontinuityHydrationInProgress = true
        let hydrationAuthorityEpoch = advisoryAuditDiscontinuityAuthorityEpoch
#if DEBUG
        advisoryAuditDiscontinuityHydrationAttemptCount += 1
#endif
        defer {
            advisoryAuditDiscontinuityHydrated = true
            advisoryAuditDiscontinuityHydrationInProgress = false
            let waiters = advisoryAuditDiscontinuityHydrationWaiters
            advisoryAuditDiscontinuityHydrationWaiters.removeAll(keepingCapacity: false)
            waiters.forEach { $0.resume() }
        }
        do {
            let hydratedMarker: ServiceEventJournal.AdvisoryAuditDiscontinuity?
#if DEBUG
            if let advisoryAuditDiscontinuityHydrationReadOverride {
                hydratedMarker = try await advisoryAuditDiscontinuityHydrationReadOverride()
            } else {
                hydratedMarker = try await ensureServiceEventJournal()
                    .advisoryAuditDiscontinuityIfPresent()
            }
#else
            hydratedMarker = try await ensureServiceEventJournal()
                .advisoryAuditDiscontinuityIfPresent()
#endif
            guard advisoryAuditDiscontinuityAuthorityEpoch == hydrationAuthorityEpoch else {
                return
            }
            advisoryAuditDiscontinuityAuthorityEpoch &+= 1
            advisoryAuditDiscontinuity = hydratedMarker
        } catch {
            guard advisoryAuditDiscontinuityAuthorityEpoch == hydrationAuthorityEpoch else {
                return
            }
            advisoryAuditDiscontinuityAuthorityEpoch &+= 1
            advisoryAuditDiscontinuityPersistenceFailure =
                "Advisory history trust is unavailable: its durable discontinuity marker could not be read."
        }
    }

    private func endActiveTelemetrySessions(reason: String) async -> Bool {
        let activeIDs = telemetrySessionOrder.filter { telemetrySessions[$0]?.endedAt == nil }
        var allSessionsEnded = true
        for id in activeIDs {
            let sessionEnded = await endTelemetrySession(
                id: id,
                reason: reason,
                endedAt: Date()
            )
            if !sessionEnded {
                allSessionsEnded = false
            }
        }
        return allSessionsEnded
    }

    @discardableResult
    private func endTelemetrySession(
        id: UUID,
        reason: String,
        endedAt proposedEndedAt: Date,
        eventID: UUID = UUID()
    ) async -> Bool {
        guard var next = telemetrySessions[id], next.endedAt == nil else { return false }
        let endedAt = max(
            proposedEndedAt,
            next.events.max(by: { $0.sequence < $1.sequence })?.timestamp ?? next.startedAt
        )
        let nextSequence = (next.events.map(\.sequence).max() ?? 0).addingReportingOverflow(1)
        guard !nextSequence.overflow else {
            await noteTelemetryDiscontinuity("A client-session event sequence exhausted its bounded range.")
            return false
        }
        next.endedAt = endedAt
        let event = PXECore.ClientSessionEvent(
            id: eventID,
            sequence: nextSequence.partialValue,
            timestamp: endedAt,
            stage: next.stage,
            message: reason
        )
        if next.events.count >= Self.maximumSessionEvents {
            next.events.removeFirst(next.events.count - Self.maximumSessionEvents + 1)
        }
        next.events.append(event)
        return await persistTelemetrySession(
            next,
            newEvent: event,
            observedAt: endedAt
        )
    }

    private func expireInactiveTelemetrySessions(at observedAt: Date) async {
        let expiredIDs = telemetrySessionOrder.filter { id in
            guard telemetrySessions[id]?.endedAt == nil,
                  let lastActivity = telemetrySessionLastActivity[id] else { return false }
            return observedAt.timeIntervalSince(lastActivity) >= Self.sessionInactivityInterval
        }
        for id in expiredIDs {
            guard var next = telemetrySessions[id], next.endedAt == nil else { continue }
            let endedAt = max(
                observedAt,
                next.events.max(by: { $0.sequence < $1.sequence })?.timestamp ?? next.startedAt
            )
            let nextSequence = (next.events.map(\.sequence).max() ?? 0).addingReportingOverflow(1)
            guard !nextSequence.overflow else {
                await noteTelemetryDiscontinuity("A client-session event sequence exhausted its bounded range.")
                continue
            }
            next.endedAt = endedAt
            let event = PXECore.ClientSessionEvent(
                sequence: nextSequence.partialValue,
                timestamp: endedAt,
                stage: next.stage,
                message: "Client-session observation expired after inactivity."
            )
            if next.events.count >= Self.maximumSessionEvents {
                next.events.removeFirst(next.events.count - Self.maximumSessionEvents + 1)
            }
            next.events.append(event)
            let persisted = await persistTelemetrySession(
                next,
                newEvent: event,
                observedAt: endedAt
            )
            if persisted {
                await scheduleFailureInsightIfNeeded(
                    for: id,
                    observedAt: endedAt
                )
            }
        }
    }

    private func persistTelemetrySession(
        _ session: PXECore.ClientSession,
        newEvent: PXECore.ClientSessionEvent?,
        observedAt: Date
    ) async -> Bool {
        await acquireTelemetrySessionPersistence()
        var candidate = session
        // Session-failure output is shadow-only. Every deterministic write also
        // acts as a fail-closed scrub, so advice cannot survive in live state or
        // durable session metadata.
        candidate.failureInsight = nil
        let persisted = await persistTelemetrySessionWhileHoldingGate(
            candidate,
            newEvent: newEvent,
            observedAt: observedAt
        )
        releaseTelemetrySessionPersistence()
        return persisted
    }

    private func acquireTelemetrySessionPersistence() async {
        if !telemetrySessionPersistenceInFlight {
            telemetrySessionPersistenceInFlight = true
            return
        }
        await withCheckedContinuation { continuation in
            telemetrySessionPersistenceWaiters.append(continuation)
        }
    }

    private func releaseTelemetrySessionPersistence() {
        guard !telemetrySessionPersistenceWaiters.isEmpty else {
            telemetrySessionPersistenceInFlight = false
            return
        }
        let next = telemetrySessionPersistenceWaiters.removeFirst()
        next.resume()
    }

    private func persistTelemetrySessionWhileHoldingGate(
        _ session: PXECore.ClientSession,
        newEvent: PXECore.ClientSessionEvent?,
        observedAt: Date
    ) async -> Bool {
        guard let library else {
            await noteTelemetryDiscontinuity("The durable client-session catalog is unavailable.")
            return false
        }
#if DEBUG
        if shouldFailNextDeterministicTelemetrySessionPersistenceForTesting {
            shouldFailNextDeterministicTelemetrySessionPersistenceForTesting = false
            await noteTelemetryDiscontinuity(
                "The durable client-session catalog rejected an observation; live telemetry is incomplete."
            )
            return false
        }
#endif
        do {
            try session.validateForPersistence()
            let receipt = try await library.applyCatalogMetadataMutation(.upsertSession(session))
            try receipt.validate(for: .upsertSession(session))

            let previous = telemetrySessions[session.id]
            telemetrySessions[session.id] = session
            telemetrySessionLastActivity[session.id] = observedAt
            telemetrySessionOrder.removeAll { $0 == session.id }
            telemetrySessionOrder.insert(session.id, at: 0)
            if let previousIP = previous?.client.ipAddress,
               previousIP != session.client.ipAddress,
               telemetrySessionByIP[previousIP] == session.id {
                telemetrySessionByIP.removeValue(forKey: previousIP)
            }
            if session.endedAt == nil {
                telemetrySessionByMAC[session.client.macAddress] = session.id
                if let ipAddress = session.client.ipAddress {
                    telemetrySessionByIP[ipAddress] = session.id
                }
            } else {
                if telemetrySessionByMAC[session.client.macAddress] == session.id {
                    telemetrySessionByMAC.removeValue(forKey: session.client.macAddress)
                }
                if let ipAddress = session.client.ipAddress,
                   telemetrySessionByIP[ipAddress] == session.id {
                    telemetrySessionByIP.removeValue(forKey: ipAddress)
                }
            }

            _ = await recordServiceEvent(
                .sessionChanged(PXECore.ClientSessionSummary(session: session)),
                timestamp: observedAt
            )
            if let newEvent {
                _ = await recordServiceEvent(
                    .sessionEvent(sessionID: session.id, event: newEvent),
                    timestamp: newEvent.timestamp
                )
            }
            _ = await recordServiceEvent(.snapshotChanged(revision: revision &+ receipt.revision))
            return true
        } catch {
            await noteTelemetryDiscontinuity(
                "The durable client-session catalog rejected an observation; live telemetry is incomplete."
            )
            return false
        }
    }

    private func noteTelemetryDiscontinuity(_ reason: String) async {
        let firstObservation = telemetryDiscontinuity == nil
        telemetryDiscontinuity = reason
        if firstObservation {
            // Deterministic evidence is incomplete, so this capture can no
            // longer admit a session-failure audit.
            closeFailureInsightAdmission()
        }
        telemetryLastObservedAt = Date()
        activeHTTPTransferCount = 0
        throughputSnapshotValue.activeHTTPConnections = 0
        guard firstObservation else { return }
        revision &+= 1
        _ = await recordServiceEvent(.log(level: .warning, message: reason))
        await recordRevisionChange()
    }

    private var sessionInventory: ServiceSessionInventory {
        ServiceSessionInventory(
            sessions: telemetrySessions,
            order: telemetrySessionOrder,
            monitoringStartedAt: telemetryMonitoringStartedAt,
            lastObservedAt: telemetryLastObservedAt,
            discontinuity: telemetryDiscontinuity
        )
    }

    private func throughputTelemetry(reportedAt: Date) -> PXECore.TelemetryValue<PXECore.ThroughputSnapshot> {
        let lastObservedAt = throughputRateObservedAt ?? throughputLastObservedAt ?? reportedAt
        if let telemetryDiscontinuity {
            return .unavailable(observedAt: lastObservedAt, reason: telemetryDiscontinuity)
        }
        guard let throughputRateObservedAt else {
            return .unavailable(
                observedAt: lastObservedAt,
                reason: "No completed transfer with an authoritative elapsed time has been observed."
            )
        }
        return throughputSnapshotValue.rateObservation(
            observedAt: throughputRateObservedAt,
            reportedAt: reportedAt,
            monitoring: telemetryMonitoringStartedAt != nil
        )
    }

    private nonisolated static func sessionStageRank(_ stage: PXECore.ClientSessionStage) -> Int {
        switch stage {
        case .discovered: 0
        case .proxyDHCPOffered: 1
        case .tftpBootstrap: 2
        case .ipxeMenu: 3
        case .transferringAssets: 4
        case .installerStarted: 5
        case .completed: 6
        case .failed: 7
        }
    }

    private nonisolated static func addingWithoutOverflow(_ lhs: Int64, _ rhs: Int64) -> Int64 {
        let result = lhs.addingReportingOverflow(rhs)
        return result.overflow ? Int64.max : result.partialValue
    }

    private nonisolated static func verifiedTFTPByteCount(
        absolutePath: String,
        root: URL
    ) -> Int64? {
        guard absolutePath.hasPrefix("/"), !absolutePath.contains("\0") else { return nil }
        let standardizedRoot = root.standardizedFileURL
        let proposedURL = URL(fileURLWithPath: absolutePath).standardizedFileURL
        guard proposedURL.deletingLastPathComponent().path == standardizedRoot.path else { return nil }
        let filename = proposedURL.lastPathComponent
        guard !filename.isEmpty, filename != ".", filename != "..", !filename.contains("/") else {
            return nil
        }
        let rootDescriptor = Darwin.open(
            standardizedRoot.path,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard rootDescriptor >= 0 else { return nil }
        defer { Darwin.close(rootDescriptor) }
        let descriptor = Darwin.openat(
            rootDescriptor,
            filename,
            O_RDONLY | O_CLOEXEC | O_NOFOLLOW
        )
        guard descriptor >= 0 else { return nil }
        defer { Darwin.close(descriptor) }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              (metadata.st_mode & S_IFMT) == S_IFREG,
              metadata.st_nlink == 1,
              metadata.st_size >= 0 else { return nil }
        return Int64(metadata.st_size)
    }

    private func snapshot() async throws -> PXECore.ServiceSnapshot {
        let snapshotStartedAt = Date()
        await hydrateAdvisoryAuditDiscontinuityIfNeeded()
        _ = try ensureQualificationEvidenceAuthority()
        Self.runtimeLog.info("snapshot step authority \(Date().timeIntervalSince(snapshotStartedAt), privacy: .public)s")
        let observedAt = Date()
        let catalog: ImageCatalog
        var localRecipeBlocker: String?
        let profiles: [PXECore.BootProfile]
        let catalogueInput: CataloguePublicationInput
        if let library = try existingManagedLibrary() {
            if coordinator != nil, lazyCatalogueGenerationID == nil {
                // Publication reconciliation (which can rebuild a boot
                // generation) belongs to the running service and to the
                // mutation/start/preflight paths that already invoke it.
                // A stopped server must not pay that cost on every status
                // poll: the open-time snapshot stays a light state read and
                // the retained menu remains visible as-is until start.
                _ = try await reconcileLibraryOperationsIfRequired(library)
                if let context = try? await publicationContext(for: library) {
                    try? await reconcileCatalogPublicationOperations(
                        library: library,
                        context: context
                    )
                }
            } else {
                Self.runtimeLog.info("snapshot step reconcile skipped (service stopped)")
            }
            Self.runtimeLog.info("snapshot step reconcile-ops \(Date().timeIntervalSince(snapshotStartedAt), privacy: .public)s")
            try await hydrateTelemetrySessionsIfNeeded(library: library)
            await expireInactiveTelemetrySessions(at: observedAt)
            Self.runtimeLog.info("snapshot step telemetry \(Date().timeIntervalSince(snapshotStartedAt), privacy: .public)s")
            profiles = try await library.catalogMetadataSnapshot().profiles
            catalog = try await library.catalogSnapshot()
            localRecipeBlocker = try await library.localRecipeTrustBlocker()
            catalogueInput = try await persistedCataloguePublicationInput(library: library)
            Self.runtimeLog.info("snapshot step catalog \(Date().timeIntervalSince(snapshotStartedAt), privacy: .public)s")
        } else {
            catalog = ImageCatalog()
            profiles = []
            catalogueInput = CataloguePublicationInput(sources: [], discoveries: [])
        }
        let images = try catalog.images.map(mapImage)
        var activeBootMenu: PXECore.BootMenuPublicationSnapshot
        let menuPublisher = publisher ?? BootScriptPublisher(
            libraryRoot: baseRoot.appendingPathComponent("Library", isDirectory: true)
        )
        do {
            if let localRecipeBlocker {
                activeBootMenu = PXECore.BootMenuPublicationSnapshot(state: .unavailable,
                    observedAt: observedAt, reason: localRecipeBlocker)
            } else {
                activeBootMenu = try await menuPublisher.activeMenuPublicationSnapshot(
                    catalog: catalog,
                    profiles: profiles,
                    sources: catalogueInput.sources,
                    discoveries: catalogueInput.discoveries,
                    observedAt: observedAt
                )
            }
        } catch {
            activeBootMenu = PXECore.BootMenuPublicationSnapshot(
                state: .unavailable,
                observedAt: observedAt,
                reason: String(error.localizedDescription.prefix(512))
            )
        }
        activeBootMenu = try applyingLazySelectionOverlay(to: activeBootMenu, observedAt: observedAt)
        Self.runtimeLog.info("snapshot step menu \(Date().timeIntervalSince(snapshotStartedAt), privacy: .public)s")
        // Catalog/publication reconciliation can be materially slower than a
        // service-health observation. Re-observe the data plane at the response
        // boundary and timestamp the completed response there; otherwise a
        // valid snapshot can arrive already beyond its staleAfter interval.
        let backend = await coordinator?.snapshot()
        let windowsFailure = unconfirmedWindowsCleanup
        let snapshotUpdatedAt = Date()
        return PXECore.ServiceSnapshot(
            instanceID: instanceID,
            revision: revision &+ catalog.revision,
            state: windowsFailure == nil ? mapState(backend) : .failed,
            configuration: serviceConfiguration,
            images: images,
            profiles: profiles,
            services: backend?.services ?? unsupervisedServiceComponents(
                observedAt: observedAt, windowsFailure: windowsFailure
            ),
            sessions: sessionInventory.observation(at: observedAt),
            importJobs: importJobOrder.compactMap { importJobs[$0] },
            diagnostics: diagnosticReports,
            throughput: throughputTelemetry(reportedAt: snapshotUpdatedAt),
            activeTransferCount: activeTransferTelemetry(
                backend: backend, observedAt: observedAt, windowsFailure: windowsFailure
            ),
            activeBootMenu: activeBootMenu,
            statusMessage: combinedStatusMessage(backendError: backend?.lastError ?? windowsFailure),
            updatedAt: snapshotUpdatedAt
        )
    }

    private func combinedStatusMessage(backendError: String?) -> String? {
        let durableAdvisoryDiscontinuity = advisoryAuditDiscontinuity.map {
            Self.advisoryAuditDiscontinuityMessage($0)
        }
        let messages = [
            durableAdvisoryDiscontinuity,
            advisoryAuditDiscontinuityPersistenceFailure,
            deterministicEventHistoryFailure,
            telemetryDiscontinuity,
            backendError,
            eventPipelineFailure,
        ].compactMap { value -> String? in
            guard let value, !value.isEmpty else { return nil }
            return value
        }
        guard !messages.isEmpty else { return nil }
        return String(messages.joined(separator: " ").prefix(4_096))
    }

    private static func advisoryAuditDiscontinuityMessage(
        _ marker: ServiceEventJournal.AdvisoryAuditDiscontinuity
    ) -> String {
        switch marker.cause {
        case .queueCapacityExceeded:
            "Advisory history is incomplete: one or more model-not-invoked "
                + "session-failure audits were dropped at bounded queue capacity."
        case .terminalAppendUnconfirmed:
            "Advisory history is incomplete: a model-not-invoked session-failure "
                + "audit could not be durably confirmed."
        }
    }

    private func activeTransferTelemetry(
        backend: BackendServiceSnapshot?,
        observedAt: Date,
        windowsFailure: String?
    ) -> PXECore.TelemetryValue<Int> {
        if let failure = windowsFailure {
            return .unavailable(observedAt: observedAt, reason: failure)
        }
        if telemetryMonitoringStartedAt == nil,
           (backend == nil || backend?.state == .idle),
           backend?.activeSMBShares.isEmpty != false {
            return .available(value: 0, observedAt: observedAt)
        }
        return .unavailable(
            observedAt: observedAt,
            reason: "dnsmasq does not expose an authoritative in-flight TFTP transfer count."
        )
    }

    private func unsupervisedServiceComponents(
        observedAt: Date, windowsFailure: String? = nil
    ) -> [PXECore.ServiceComponentSnapshot] {
        PXECore.ServiceComponentKind.allCases.map { kind in
            let failure = kind == .smb ? windowsFailure : nil
            return PXECore.ServiceComponentSnapshot(
                kind: kind,
                lifecycle: failure == nil ? .stopped : .failed,
                observedAt: observedAt,
                lastTransitionAt: failure == nil ? initializedAt : observedAt,
                lastError: failure,
                healthEvidence: [PXECore.ServiceHealthEvidence(
                    kind: .notObserved,
                    summary: failure ?? "The daemon owns no supervisor for this service in the current stopped state.",
                    observedAt: observedAt
                )]
            )
        }
    }

    private func mapImage(_ image: ManagedBootImage) throws -> PXECore.BootImage {
        let family = image.classification.family.coreFamily
        let architecture: PXECore.MachineArchitecture = switch image.classification.architecture {
        case .x86_64: .x86_64
        case .arm64: .arm64
        case .unknown: .unknown
        }
        let status: PXECore.BootImageStatus = switch image.state {
        case .importing: .importing
        case .ready: .ready
        case .actionRequired: .actionRequired
        case .unsupported: .unsupported
        case .failed: .failed
        }
        let firmware = Set(image.classification.supportedFirmware.compactMap { value -> PXECore.FirmwareMode? in
            switch value {
            case .bios: .legacyBIOS
            case .uefiX64: .uefiX64
            case .secureBootX64: nil
            }
        }).sorted { $0.rawValue < $1.rawValue }
        let assets = try image.classification.requiredRelativePaths.map { path in
            let integrity = image.extractedAssetIntegrity?.first(where: { $0.relativePath == path })
            return PXECore.BootAsset(
                kind: assetKind(path),
                relativePath: try PXECore.ManagedRelativePath("Assets/\(image.id.uuidString)/\(path)"),
                byteCount: integrity?.byteCount,
                sha256: integrity?.sha256
            )
        }
        var metadata: [String: String] = image.classification.windowsMedia.map { media in
            var values: [String: String] = [
                "windows.build": String(media.build),
                "windows.servicingBuild": String(media.servicingBuild),
                "windows.language": media.language,
                "windows.bootIndex": String(media.bootIndex)
            ]
            if let bootBuild = media.bootBuild {
                values["windows.bootBuild"] = String(bootBuild)
            }
            if let bootServicingBuild = media.bootServicingBuild {
                values["windows.bootServicingBuild"] = String(bootServicingBuild)
            }
            if includesWindowsEditionBoundaries {
                PXECore.WindowsSetupEditions.record(media.editions, in: &values)
            } else if !media.editions.isEmpty {
                values["windows.editions"] = media.editions.joined(separator: ", ")
            }
            return values
        } ?? [:]
        if let layout = image.classification.partitionLayout {
            metadata["partition.layout"] = layout.displayName
        }
        if let observedFirmware = image.classification.observedFirmware,
           !observedFirmware.isEmpty {
            metadata["firmware.observed"] = observedFirmware
                .sorted { $0.rawValue < $1.rawValue }
                .map {
                    switch $0 {
                    case .bios: "Legacy BIOS"
                    case .uefiX64: "UEFI x86-64"
                    case .secureBootX64: "Secure Boot loader"
                    }
                }
                .joined(separator: ", ")
        }
        if let detectedBaseFamily = image.classification.detectedBaseFamily {
            // Derivative relationships are bounded presentation metadata only.
            // They do not grant a recipe, firmware support, readiness, or
            // client-publication qualification.
            metadata["os.baseFamily"] = switch detectedBaseFamily {
            case .ubuntu: "Ubuntu"
            case .debian: "Debian"
            case .fedora: "Fedora"
            case .archLinux: "Arch Linux"
            case .custom: "Custom"
            case .windows10, .windows11: "Windows"
            case .unknown: "Unknown"
            }
            metadata["os.derivative"] = image.classification.displayName
        } else if image.classification.recipeID == "org.pxestudio.cachyos" {
            // Preserve metadata for legacy CachyOS rows written before the
            // explicit detectedBaseFamily field was introduced.
            metadata["os.baseFamily"] = "Arch Linux"
            metadata["os.derivative"] = "CachyOS"
        }
        let windowsEdition = includesWindowsEditionBoundaries
            ? metadata["windows.editions"]
            : image.classification.windowsMedia?.editions
                .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                .joined(separator: ", ")
        return PXECore.BootImage(
            id: image.id,
            displayName: image.classification.displayName,
            sourceFilename: image.originalFilename,
            sha256: image.sha256 ?? "",
            byteCount: image.byteCount,
            importedAt: image.importedAt,
            updatedAt: image.importedAt,
            operatingSystem: PXECore.OperatingSystemDescriptor(
                family: family,
                name: image.classification.displayName,
                release: image.classification.version,
                edition: windowsEdition
                    ?? (image.classification.family == .windows11 ? "Windows 11" : image.classification.family == .windows10 ? "Windows 10" : nil),
                architecture: architecture
            ),
            recipeID: image.classification.recipeID,
            status: status,
            statusMessage: image.statusMessage,
            relativeISOPath: try image.storedFilename.map {
                try PXECore.ManagedRelativePath("Images/\($0)")
            },
            assets: assets,
            supportedFirmware: firmware,
            kernelArguments: image.classification.kernelArguments,
            secureBootPolicy: .unsupported,
            metadata: metadata,
            assessment: image.classification.gemmaAssessment
        )
    }

    private func assetKind(_ path: String) -> PXECore.BootAssetKind {
        let lower = path.lowercased()
        if lower.contains("vmlinuz") { return .kernel }
        if lower.contains("initrd") { return .initrd }
        if lower.hasSuffix("boot.wim") { return .windowsBootWIM }
        if lower.hasSuffix("boot.sdi") { return .windowsBootSDI }
        if lower.hasSuffix("bcd") { return .windowsBCD }
        return .other
    }

    private func mapDiagnostics(_ reports: [BackendDiagnostic]) -> PXECore.DiagnosticReport {
        let findings = reports.map { report in
            let severity: PXECore.DiagnosticSeverity = switch report.severity {
            case .information: .information
            case .warning: .warning
            case .error: .error
            }
            return PXECore.DiagnosticFinding(
                id: report.id,
                severity: severity,
                title: report.title,
                detail: report.detail,
                remediation: report.remediation
            )
        }
        let status: PXECore.DiagnosticStatus = reports.contains(where: { $0.severity == .error })
            ? .failed
            : reports.contains(where: { $0.severity == .warning }) ? .warning : .passed
        return PXECore.DiagnosticReport(
            kind: .fullPreflight,
            status: status,
            summary: "\(reports.count) preflight checks completed.",
            findings: findings
        )
    }

    private func mapState(_ backend: BackendServiceSnapshot?) -> PXECore.ServiceState {
        backend?.reportedState ?? .stopped
    }

    private func locateHTTPExecutable() throws -> URL {
        if let httpExecutableOverride { return httpExecutableOverride }
        let sibling = URL(fileURLWithPath: CommandLine.arguments[0])
            .deletingLastPathComponent().appendingPathComponent("PXEHTTPServer")
        guard FileManager.default.isExecutableFile(atPath: sibling.path) else {
            throw ServiceError.invalidConfiguration("The bundled HTTP helper is missing.")
        }
        return sibling
    }

    private func cleanUpOrphanedProcesses() async throws {
        let stateRoot = baseRoot.appendingPathComponent("State", isDirectory: true)
        let dnsmasqLedger = stateRoot.appendingPathComponent("dnsmasq-process.json")
        if FileManager.default.fileExists(atPath: dnsmasqLedger.path) {
            let components = try await BundledComponentLocator(thirdPartyRoot: thirdPartyRoot).locateAndValidate()
            try await OwnedProcessLedger.cleanOrphan(
                at: dnsmasqLedger,
                expectedRole: "dnsmasq",
                expectedExecutable: components.dnsmasq
            )
        }
        let httpLedger = stateRoot.appendingPathComponent("http-process.json")
        if FileManager.default.fileExists(atPath: httpLedger.path) {
            try await OwnedProcessLedger.cleanOrphan(
                at: httpLedger,
                expectedRole: "http",
                expectedExecutable: try locateHTTPExecutable()
            )
        }
    }

    private func createManagedDirectory(_ url: URL, mode: mode_t = 0o700) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: mode)], ofItemAtPath: url.path)
    }

    private func enforceReadOnlyHTTPContent(at root: URL) throws {
        try HTTPContentPermissionEnforcer.enforce(at: root)
    }

    private func admit(_ request: DaemonXPCRequest, client: DaemonXPCClientIdentity) async -> CommandAdmission {
        if maintenanceBarrier.isReserved(),
           request.kind != .snapshot, request.kind != .stop, request.kind != .stopTestClient {
            return .respond(.failure(
                for: request,
                error: PXECore.ServiceErrorDTO(
                    code: "maintenanceInProgress",
                    message: "The privileged helper is reserved for maintenance."
                )
            ))
        }
        let key = CommandKey(
            processIdentifier: client.processIdentifier,
            effectiveUserIdentifier: client.effectiveUserIdentifier,
            connectionGeneration: client.connectionGeneration,
            commandID: request.commandID
        )
        let fingerprint = CommandFingerprint(
            protocolVersion: request.protocolVersion,
            kind: request.kind.rawValue,
            payload: request.payload
        )
        if let cached = responseCache[key] {
            guard cached.fingerprint == fingerprint else {
                return .respond(.failure(
                    for: request,
                    error: PXECore.ServiceErrorDTO(
                        code: "duplicateCommand",
                        message: "The command ID was already used for a different request."
                    )
                ))
            }
            return .respond(recorrelate(cached.response, to: request))
        }
        if var pending = pendingCommands[key] {
            guard pending.fingerprint == fingerprint else {
                return .respond(.failure(
                    for: request,
                    error: PXECore.ServiceErrorDTO(
                        code: "duplicateCommand",
                        message: "The command ID is already in flight for a different request."
                    )
                ))
            }
            guard pending.waiters.count < Self.maximumDuplicateWaiters else {
                return .respond(busyResponse(for: request))
            }
            let response = await withCheckedContinuation { continuation in
                pending.waiters.append((request, continuation))
                pendingCommands[key] = pending
            }
            return .respond(response)
        }
        let isControl = request.kind == .snapshot || request.kind == .listLibrarySources ||
            request.kind == .listRecipePacks ||
            request.kind == .listDownloads ||
            request.kind == .listImageLocations ||
            request.kind == .listCatalogMetadata ||
            request.kind == .stop || request.kind == .heartbeat
        let clientPending = pendingCommands.keys.filter {
            $0.processIdentifier == client.processIdentifier &&
            $0.effectiveUserIdentifier == client.effectiveUserIdentifier &&
            $0.connectionGeneration == client.connectionGeneration
        }.count
        let globalLimit = isControl
            ? Self.maximumPendingCommandsWithControl
            : Self.maximumPendingCommands
        let clientLimit = isControl
            ? Self.maximumPendingPerClient
            : Self.maximumPendingGeneralPerClient
        if request.kind == .stopTestClient {
            // Cancellation must reach owned cleanup even when a launch and
            // ordinary mutations fill their admission slots. Keep this lane
            // separately bounded; duplicate command waiters remain bounded above.
            let cleanupPending = pendingCommands.filter { $0.value.fingerprint.kind == request.kind.rawValue }
            let cleanupForClient = cleanupPending.keys.filter {
                $0.processIdentifier == client.processIdentifier &&
                $0.effectiveUserIdentifier == client.effectiveUserIdentifier &&
                $0.connectionGeneration == client.connectionGeneration
            }.count
            guard cleanupPending.count < 4, cleanupForClient < 2 else {
                return .respond(busyResponse(for: request))
            }
        } else {
            guard request.kind == .stop ||
                    (pendingCommands.count < globalLimit && clientPending < clientLimit) else {
                return .respond(busyResponse(for: request))
            }
        }
        pendingCommands[key] = PendingCommand(fingerprint: fingerprint, waiters: [])
        return .execute(key, fingerprint)
    }

    private func finishCommand(
        _ response: DaemonXPCResponse,
        key: CommandKey,
        fingerprint: CommandFingerprint
    ) {
        let waiters = pendingCommands.removeValue(forKey: key)?.waiters ?? []
        responseCache[key] = CachedCommandResponse(fingerprint: fingerprint, response: response)
        responseOrder.append(key)
        if responseOrder.count > 256 {
            for expired in responseOrder.prefix(responseOrder.count - 256) { responseCache.removeValue(forKey: expired) }
            responseOrder.removeFirst(responseOrder.count - 256)
        }
        for waiter in waiters {
            waiter.continuation.resume(returning: recorrelate(response, to: waiter.request))
        }
    }

    private func existingManagedLibrary() throws -> ManagedLibrary? {
        if let library { return library }
        let libraryRoot = baseRoot.appendingPathComponent("Library", isDirectory: true)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: libraryRoot.path, isDirectory: &isDirectory),
              isDirectory.boolValue else { return nil }
        let library = try ManagedLibrary(
            root: libraryRoot,
            gemmaClassifier: gemmaClassifier,
            gemmaAuditRecorder: ensureServiceEventJournal(),
            expectedOwnerUID: resolvedLibraryOwnerUID(libraryRoot: libraryRoot),
            alternateOwnerUID: geteuid()
        )
        self.library = library
        return library
    }

    private func ensureManagementPolicy() -> ManagementOwnerPolicy {
        if let managementPolicy { return managementPolicy }
        let policy = ManagementOwnerPolicy(store: ManagementPolicyStore(
            databaseURL: baseRoot.appendingPathComponent("State/management.sqlite3")
        ))
        managementPolicy = policy
        return policy
    }

    private func authorizeSensitiveRead(client: DaemonXPCClientIdentity) async throws {
        guard enforceSensitiveReadAuthorization else { return }
        try await ensureManagementPolicy().authorizeSensitiveRead(client: client)
    }

    private func authorizeImageLocationRead(_ client: DaemonXPCClientIdentity) async throws {
        try await authorizeSensitiveRead(client: client)
        // Preserve the live-service lease boundary without recording a read as
        // a privileged library mutation.
        if let owner, owner != client {
            throw ServiceError.leaseRejected
        }
    }

    func disableSensitiveReadAuthorizationForTesting() {
        enforceSensitiveReadAuthorization = false
    }

    private func ensureServiceEventJournal() -> ServiceEventJournal {
        if let serviceEventJournal { return serviceEventJournal }
        let journal = ServiceEventJournal(
            databaseURL: baseRoot.appendingPathComponent("State/service-events.sqlite3")
        )
        serviceEventJournal = journal
        return journal
    }

    private func ensureQualificationEvidenceAuthority() throws -> QualificationEvidenceAuthority {
        if let qualificationEvidenceAuthority { return qualificationEvidenceAuthority }
        let authority = try QualificationEvidenceAuthority(
            databaseURL: baseRoot.appendingPathComponent("State/qualification-evidence.json")
        )
        qualificationEvidenceAuthority = authority
        return authority
    }

    private func refreshPublisherQualificationRecords() async throws {
        guard let publisher else { return }
        let records = try await ensureQualificationEvidenceAuthority().list()
        let campaigns = try await ensureQualificationEvidenceAuthority().listCampaigns()
        await publisher.updateQualificationAuthority(records: records, campaigns: campaigns)
    }

    private func qualificationDimensionsProvider()
        -> @Sendable (ManagedBootImage, UUID) -> [PXECore.QualificationEvidenceDimensions]
    {
        { _, _ in [] }
    }

    private func qualificationRouteIdentityProvider()
        -> @Sendable (
            ManagedBootImage,
            PXECore.BootProfile,
            PXECore.FirmwareMode,
            Bool,
            UUID
        ) throws -> PXECore.QualificationRouteIdentity?
    {
        let context = qualificationPublicationContext
        return { image, profile, firmware, secureBoot, generationID in
            try context?.routeIdentity(
                for: image,
                profile: profile,
                firmware: firmware,
                secureBoot: secureBoot,
                publicationGenerationID: generationID
            )
        }
    }

    /// Production publication re-measures the enclosing app/helper executable
    /// pair. Test and standalone runtimes without an application bundle retain
    /// the deliberate nil/fail-closed behavior unless they inject an explicit
    /// qualification context.
    private func qualificationRuntimeCandidateIdentity()
        throws -> QualificationRuntimeCandidateIdentity?
    {
        guard qualificationPublicationContext == nil else { return nil }
        let candidateRoot = thirdPartyRoot ?? Bundle.main.resourceURL?
            .appendingPathComponent("ThirdParty", isDirectory: true)
        return try QualificationRuntimeCandidateIdentity.resolve(
            thirdPartyRoot: candidateRoot
        )
    }

    private func acceptQualificationEvidence(
        _ record: PXECore.QualificationEvidenceRecord,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.QualificationEvidenceRecord {
        _ = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .manageQualificationEvidence,
            target: "qualification-accept:\(record.id.uuidString)",
            client: client
        )
        try requireOfflineQualificationAuthorityMutation()
        let accepted = try await ensureQualificationEvidenceAuthority().accept(record)
        try await refreshPublisherQualificationRecords()
        revision &+= 1
        await recordRevisionChange()
        return accepted
    }

    private func revokeQualificationEvidence(
        id: UUID,
        reason: String,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.QualificationEvidenceRecord {
        _ = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .manageQualificationEvidence,
            target: "qualification-revoke:\(id.uuidString)",
            client: client
        )
        try requireOfflineQualificationAuthorityMutation()
        let revoked = try await ensureQualificationEvidenceAuthority().revoke(
            id: id,
            reason: reason
        )
        try await refreshPublisherQualificationRecords()
        revision &+= 1
        await recordRevisionChange()
        return revoked
    }

    private func acceptQualificationCampaign(
        _ campaign: PXECore.QualificationCampaignRecord,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.QualificationCampaignRecord {
        _ = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .manageQualificationEvidence,
            target: "qualification-campaign-accept:\(campaign.id.uuidString)",
            client: client
        )
        try requireOfflineQualificationAuthorityMutation()
        let accepted = try await ensureQualificationEvidenceAuthority().acceptCampaign(campaign)
        try await refreshPublisherQualificationRecords()
        revision &+= 1
        await recordRevisionChange()
        return accepted
    }

    private func revokeQualificationCampaign(
        id: UUID,
        reason: String,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.QualificationCampaignRecord {
        _ = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .manageQualificationEvidence,
            target: "qualification-campaign-revoke:\(id.uuidString)",
            client: client
        )
        try requireOfflineQualificationAuthorityMutation()
        let revoked = try await ensureQualificationEvidenceAuthority().revokeCampaign(
            id: id,
            reason: reason
        )
        try await refreshPublisherQualificationRecords()
        revision &+= 1
        await recordRevisionChange()
        return revoked
    }

    private func requireOfflineQualificationAuthorityMutation() throws {
        guard serviceConfiguration == nil, publisher == nil else {
            throw ServiceError.invalidConfiguration(
                "Stop the server before accepting or revoking qualification authority so no stale admitted menu can remain externally reachable."
            )
        }
    }

    // MARK: - App-driven test client

    struct TestClientLaunchAuthority: Sendable {
        let serviceInstanceID: UUID
        let configuration: PXECore.ServerConfiguration?
        let owner: DaemonXPCClientIdentity?
        let runtimeLease: ServiceLease?
        let backend: BackendServiceSnapshot?
        let deploymentRun: PXECore.DeploymentRunIdentity?
        let activePublication: PXECore.BootMenuPublicationSnapshot?
    }

    static let clientOnlyTestLauncherAvailable = false
    static let clientOnlyTestLauncherUnavailableReason =
        "A reviewed client-only QEMU launcher is unavailable. Qualification Capture is a separate workflow and cannot be used by Test Boot."
    static let fullUbuntuTestClientMemoryMiB = 20_480

    private func launchTestClient(
        _ payload: DaemonTestClientLaunchPayload,
        operationID: UUID,
        client: DaemonXPCClientIdentity
    ) async throws -> PXECore.TestClientStatus {
        let authorization = try await ensureManagementPolicy().authorize(
            operationID: operationID,
            operation: .startServer,
            target: "test-client:\(payload.firmware.rawValue)",
            client: client
        )
        try await acquireMutation(
            .launchingTestClient,
            authorization: authorization,
            client: client
        )
        defer { releaseMutation() }
        guard let launcher = localTestClientLauncher else {
            throw ServiceError.invalidConfiguration(Self.clientOnlyTestLauncherUnavailableReason)
        }
        guard payload.captureImageID == nil else {
            throw ServiceError.invalidConfiguration("Local Test Boot is separate from Qualification Capture.")
        }
        guard payload.firmware == .legacyBIOS || payload.firmware == .uefiX64 else {
            throw ServiceError.invalidConfiguration("The test-client firmware must be BIOS or UEFI.")
        }
        guard (5...14400).contains(payload.captureDurationSeconds),
              (5...14400).contains(payload.timeoutSeconds),
              (0...262_144).contains(payload.diskMegabytes) else {
            throw ServiceError.invalidConfiguration("The test-client bounds are invalid.")
        }
        let admittedStopGeneration = stopGeneration
        let authority = try await currentTestClientLaunchAuthority()
        let configuration = try Self.validateTestClientLaunchAuthority(
            authority, payload: payload, client: client
        )
        guard stopGeneration == admittedStopGeneration else {
            throw ServiceError.serviceNotRunning
        }

        guard let run = authority.deploymentRun, let lease = authority.runtimeLease else {
            throw ServiceError.leaseRejected
        }
        let binding = try interfaceResolver.resolve(interfaceName: configuration.interfaceName,
            address: configuration.serverAddress.rawValue)
        let admitted = ValidatedLocalTestClientAuthority(sessionID: UUID(), owner: client,
            deploymentRun: run, localLeaseID: lease.id, interfaceBinding: binding,
            httpPort: configuration.httpPort, firmware: payload.firmware,
            stopGeneration: admittedStopGeneration,
            maximumRuntimeSeconds: min(payload.captureDurationSeconds, payload.timeoutSeconds))
        let checks = LocalTestClientAuthorityChecks(
            validate: { [weak self] in
                guard let self else { throw ServiceError.serviceNotRunning }
                try await self.revalidateLocalTestClientAuthority(admitted, payload: payload)
            },
            activateScope: { [weak self] grant, status in
                guard let self else { throw ServiceError.serviceNotRunning }
                try await self.activateLocalTestClientScope(admitted, payload: payload, grant: grant, status: status)
            },
            revokeScope: { [weak self] id in await self?.revokeLocalTestClientScope(id) }
        )
        let result = try await launcher.launch(payload: payload, authority: admitted, checks: checks)
        do { try await revalidateLocalTestClientAuthority(admitted, payload: payload) }
        catch {
            _ = try await launcher.stop(reason: "Local service authority changed during launch")
            throw error
        }
        return result
    }

    public func localTestBootCapabilities() async -> LocalTestBootCapabilities {
        guard let localTestClientLauncher else {
            return .unavailable(Self.clientOnlyTestLauncherUnavailableReason)
        }
        return await localTestClientLauncher.capabilities()
    }

    private func revalidateLocalTestClientAuthority(_ admitted: ValidatedLocalTestClientAuthority,
        payload: DaemonTestClientLaunchPayload) async throws {
        guard stopGeneration == admitted.stopGeneration, owner == admitted.owner,
              lease?.id == admitted.localLeaseID, !lazyPublicationStopping else {
            throw ServiceError.leaseRejected
        }
        let current = try await currentTestClientLaunchAuthority()
        let configuration = try Self.validateTestClientLaunchAuthority(current, payload: payload, client: admitted.owner)
        guard stopGeneration == admitted.stopGeneration, owner == admitted.owner,
              lease?.id == admitted.localLeaseID, current.deploymentRun == admitted.deploymentRun,
              configuration.httpPort == admitted.httpPort,
              try interfaceResolver.resolve(interfaceName: configuration.interfaceName,
                address: configuration.serverAddress.rawValue) == admitted.interfaceBinding else {
            throw ServiceError.leaseRejected
        }
    }

    private func activateLocalTestClientScope(_ admitted: ValidatedLocalTestClientAuthority,
        payload: DaemonTestClientLaunchPayload, grant: LocalTestClientBridgeGrant,
        status: LocalTestClientBridgeStatus) async throws {
        try await revalidateLocalTestClientAuthority(admitted, payload: payload)
        try grant.validate(); try status.validate()
        guard grant.sessionID == admitted.sessionID, status.sessionID == admitted.sessionID,
              status.bridgeID == grant.bridgeID, status.launchNonce == grant.launchNonce,
              status.state == .active, grant.deploymentRun == admitted.deploymentRun,
              grant.network == LocalTestClientNetworkBinding(binding: admitted.interfaceBinding, httpPort: admitted.httpPort),
              grant.expiresAt > Date(), status.runnerLeaseExpiresAt.map({ $0 > Date() }) == true,
              status.originalGUIIdentity?.processIdentifier == admitted.owner.processIdentifier,
              status.originalGUIIdentity?.effectiveUserIdentifier == admitted.owner.effectiveUserIdentifier,
              let physical = status.physicalClientIdentity,
              localTestClientScope == nil else { throw ServiceError.leaseRejected }
        localTestClientScope = OwnedLocalTestClientScope(authority: LocalTestClientScopeIdentity(admitted),
            bridgeID: grant.bridgeID, runnerLeaseID: grant.runnerLeaseID,
            helperLifecycleGeneration: grant.lifecycleGeneration, canonicalMAC: grant.canonicalMAC,
            physicalClientIdentity: physical, hardDeadline: grant.expiresAt)
    }

    private func revokeLocalTestClientScope(_ id: UUID) async {
        if localTestClientScope?.authority.sessionID == id { localTestClientScope = nil }
        for (sessionID, ownerID) in localTestTelemetryOwners where ownerID == id {
            if await endTelemetrySession(id: sessionID, reason: "Owned local Test Boot client ended.", endedAt: Date()) {
                localTestTelemetryOwners.removeValue(forKey: sessionID)
            }
        }
    }

    private func currentTestClientLaunchAuthority() async throws -> TestClientLaunchAuthority {
        let backend: BackendServiceSnapshot?
        if let coordinator {
            backend = await coordinator.snapshot()
        } else {
            backend = nil
        }

        let activePublication: PXECore.BootMenuPublicationSnapshot?
        if let publisher, let library = try existingManagedLibrary() {
            activePublication = try await publisher.activeMenuPublicationSnapshot(
                catalog: try await library.catalogSnapshot(),
                profiles: try await library.catalogMetadataSnapshot().profiles,
                observedAt: Date()
            )
        } else {
            activePublication = nil
        }

        return TestClientLaunchAuthority(
            serviceInstanceID: instanceID,
            configuration: serviceConfiguration,
            owner: owner,
            runtimeLease: lease,
            backend: backend,
            deploymentRun: activeDeploymentRunIdentity,
            activePublication: activePublication
        )
    }

    @discardableResult
    static func validateTestClientLaunchAuthority(
        _ authority: TestClientLaunchAuthority,
        payload: DaemonTestClientLaunchPayload,
        client: DaemonXPCClientIdentity,
        now: Date = Date()
    ) throws -> PXECore.ServerConfiguration {
        guard let configuration = authority.configuration,
              let backend = authority.backend,
              backend.state == .running else {
            throw ServiceError.serviceNotRunning
        }
        guard authority.owner == client,
              let runtimeLease = authority.runtimeLease,
              let backendLease = backend.lease,
              runtimeLease.id == backendLease.id,
              runtimeLease.ownerPID == client.processIdentifier,
              backendLease.ownerPID == client.processIdentifier,
              runtimeLease.expiresAt > now,
              backendLease.expiresAt > now else {
            throw ServiceError.leaseRejected
        }
        guard configuration.interfaceName == payload.interfaceName else {
            throw ServiceError.invalidConfiguration(
                "Test Boot must use the interface owned by the running PXE service."
            )
        }
        guard let publication = authority.activePublication,
              publication.state == .active,
              let generationID = publication.generationID,
              let catalogRevision = publication.catalogRevision else {
            throw ServiceError.invalidConfiguration(
                "Test Boot requires a daemon-observed immutable Active generation."
            )
        }
        guard publication.desiredMatchesActive == true else {
            let detail = publication.desiredMatchesActive == false
                ? "The desired catalog differs from Active."
                : "The desired-to-Active match was not reported."
            throw ServiceError.invalidConfiguration(
                "\(detail) Refresh helper state or republish explicitly before Test Boot."
            )
        }
        guard !publication.entries.isEmpty else {
            throw ServiceError.invalidConfiguration(
                "The immutable Active generation has no boot entries."
            )
        }
        guard publication.entries.contains(where: {
            $0.allowedFirmware.contains(payload.firmware)
        }) else {
            throw ServiceError.invalidConfiguration(
                "The immutable Active generation has no entry for the requested firmware."
            )
        }
        let generationText = generationID.uuidString.lowercased()
        guard backend.activeGeneration?.lowercased() == generationText else {
            throw ServiceError.invalidConfiguration(
                "The running data plane is not bound to the observed Active generation."
            )
        }
        guard let deploymentRun = authority.deploymentRun,
              deploymentRun.serviceInstanceID == authority.serviceInstanceID,
              deploymentRun.publicationGenerationID == generationID,
              deploymentRun.catalogRevision == catalogRevision else {
            throw ServiceError.invalidConfiguration(
                "The daemon did not report a complete deployment-run identity for Active."
            )
        }
        return configuration
    }

    private func stopTestClient(_ payload: DaemonTestClientStopPayload,
        client: DaemonXPCClientIdentity) async throws -> PXECore.TestClientStatus {
        guard payload.evidenceRoot == nil else {
            throw ServiceError.invalidConfiguration("Test Boot evidence is owned by the local session.")
        }
        try await ensureManagementPolicy().authorize(operationID: UUID(), operation: .stopServer,
            target: "local-test-client", client: client)
        if let owner, owner != client { throw ServiceError.leaseRejected }
        localTestClientScope = nil
        guard let localTestClientLauncher else {
            return PXECore.TestClientStatus(evidenceRoot: nil, running: false, qemuPID: nil, serialTail: "", startedAt: nil)
        }
        return try await localTestClientLauncher.stop(reason: "Operator stopped local test client")
    }

    private func testClientStatus(_ payload: DaemonTestClientStatusRequest,
        client: DaemonXPCClientIdentity) async throws -> PXECore.TestClientStatus {
        try await authorizeSensitiveRead(client: client)
        guard payload.evidenceRoot == nil else {
            throw ServiceError.invalidConfiguration("Test Boot evidence is owned by the local session.")
        }
        guard let localTestClientLauncher else {
            return PXECore.TestClientStatus(evidenceRoot: nil, running: false, qemuPID: nil, serialTail: "", startedAt: nil)
        }
        return await localTestClientLauncher.status()
    }

    private static func processIsAlive(_ pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        return kill(pid, 0) == 0 || errno == EPERM
    }

    private func serviceEventPage(
        _ request: PXECore.ServiceEventListingRequest
    ) async throws -> PXECore.ServiceEventPage {
        do {
            let page = try await ensureServiceEventJournal().page(request)
            eventPipelineFailure = nil
            return page
        } catch let contractError as PXECore.ServiceEventContractError {
            throw contractError
        } catch {
            noteEventPipelineFailure(error)
            throw error
        }
    }

    @discardableResult
    private func recordServiceEvent(
        _ payload: PXECore.ServiceEventPayload,
        timestamp: Date = Date()
    ) async -> Bool {
#if DEBUG
        if shouldFailNextHTTPTransferEventPersistenceForTesting,
           case .transferObserved(let transfer) = payload,
           transfer.transport == .http,
           transfer.bytesTransferred == 0 {
            shouldFailNextHTTPTransferEventPersistenceForTesting = false
            noteEventPipelineFailure(ServiceError.catalogCorrupt(
                "Injected HTTP transfer-event append failure."
            ))
            return false
        }
#endif
        do {
            _ = try await ensureServiceEventJournal().append(payload, timestamp: timestamp)
            eventPipelineFailure = nil
            return true
        } catch {
            noteEventPipelineFailure(error)
            return false
        }
    }

    @discardableResult
    private func recordGemmaAdvisoryAudit(
        attemptID: UUID,
        subject: PXECore.GemmaAdvisoryAuditSubject,
        operation: PXECore.GemmaAdvisoryAuditOperation,
        result: GemmaAdvisoryAuditTerminalResult,
        modelIdentity: String?,
        timestamp: Date
    ) async -> Bool {
        do {
            let recorder = gemmaAuditRecorderOverride ?? ensureServiceEventJournal()
            _ = try await recorder.recordGemmaAdvisoryAudit(
                attemptID: attemptID,
                subject: subject,
                operation: operation,
                result: result,
                modelIdentitySHA256: modelIdentity,
                timestamp: timestamp
            )
            eventPipelineFailure = nil
            return true
        } catch {
            noteEventPipelineFailure(error)
            return false
        }
    }

    private func noteEventPipelineFailure(_ error: any Error) {
        eventPipelineFailure = "Event history unavailable: \(Self.sanitizedEventText(error.localizedDescription))"
    }

    private nonisolated static func sanitizedEventText(_ text: String) -> String {
        let flattened = text
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let printable = flattened.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        let sanitized = String(String.UnicodeScalarView(printable))
        return String((sanitized.isEmpty ? "Unknown service-event failure." : sanitized).prefix(512))
    }

    private func recordStateTransition(_ state: PXECore.ServiceState, at timestamp: Date = Date()) async {
        guard state != lastPublishedServiceState else { return }
        if await recordServiceEvent(.stateChanged(state), timestamp: timestamp) {
            lastPublishedServiceState = state
        }
    }

    private func recordServiceComponents(_ components: [PXECore.ServiceComponentSnapshot]) async {
        for component in components {
            guard !Self.sameServiceComponentObservation(
                component,
                lastPublishedServiceComponents[component.kind]
            ) else { continue }
            if await recordServiceEvent(.serviceChanged(component), timestamp: component.observedAt) {
                lastPublishedServiceComponents[component.kind] = component
            }
        }
    }

    private func recordBackendObservations(_ backend: BackendServiceSnapshot) async {
        await recordStateTransition(mapState(backend))
        await recordServiceComponents(backend.services)
    }

    private nonisolated static func sameServiceComponentObservation(
        _ lhs: PXECore.ServiceComponentSnapshot,
        _ rhs: PXECore.ServiceComponentSnapshot?
    ) -> Bool {
        guard let rhs else { return false }
        return lhs.kind == rhs.kind
            && lhs.lifecycle == rhs.lifecycle
            && lhs.processIdentifier == rhs.processIdentifier
            && lhs.bindEndpoints == rhs.bindEndpoints
            && lhs.lastError == rhs.lastError
            && lhs.activeGeneration == rhs.activeGeneration
            && lhs.healthEvidence.map { ($0.kind.rawValue, $0.summary) }
                .elementsEqual(rhs.healthEvidence.map { ($0.kind.rawValue, $0.summary) }, by: ==)
    }

    private func recordRevisionChange() async {
        _ = await recordServiceEvent(.snapshotChanged(revision: revision))
    }

    private func recordCatalogOperation(library: ManagedLibrary, id: UUID) async {
        do {
            guard let summary = try await library.catalogOperation(id: id) else { return }
            _ = await recordServiceEvent(.operationChanged(summary), timestamp: summary.updatedAt)
        } catch {
            noteEventPipelineFailure(error)
        }
    }

    private func acquireMutation(_ phase: MutationPhase, control: Bool = false) async throws {
        try Task.checkCancellation()
        while mutationPhase != nil {
            guard control || mutationWaiters.count < Self.maximumMutationWaiters else {
                throw ServiceError.busy(retryAfterMilliseconds: 250)
            }
            await withCheckedContinuation { continuation in
                mutationWaiters.append(continuation)
            }
            try Task.checkCancellation()
        }
        mutationPhase = phase
    }

    private func acquireMutation(
        _ phase: MutationPhase,
        authorization: ManagementAuthorizationGrant,
        client: DaemonXPCClientIdentity
    ) async throws {
        try await acquireMutation(phase)
        do {
            try await ensureManagementPolicy().revalidate(authorization, client: client)
        } catch {
            releaseMutation()
            throw error
        }
    }

#if DEBUG
    /// Model the precise state after Windows preparation and rollback both
    /// failed before a coordinator was installed. No listener is started.
    func retainFailedWindowsStartForTesting(
        _ manager: WindowsInstallSessionManager, client: DaemonXPCClientIdentity
    ) throws {
        guard coordinator == nil, windowsInstallSessions == nil, owner == nil,
              lease == nil, !cleanupBlocked, mutationPhase == nil, pendingCommands.isEmpty else {
            throw ServiceError.busy(retryAfterMilliseconds: 250)
        }
        windowsInstallSessions = manager
        owner = client
        cleanupBlocked = true
    }

    func matchesWindowsPreparationForTesting(
        _ manager: WindowsInstallSessionManager?, owner expectedOwner: DaemonXPCClientIdentity?
    ) -> Bool {
        coordinator == nil && lease == nil && windowsInstallSessions === manager
            && cleanupBlocked == (manager != nil) && owner == expectedOwner
    }

    /// Local-only seam for exercising the authenticated publication handoff
    /// without starting listeners, child processes, or ServiceManagement.
    func configurePublicationContextForTesting(
        publisher: BootScriptPublisher,
        serverAddress: String,
        httpPort: Int,
        managedLibrary: ManagedLibrary? = nil
    ) throws {
        if let managedLibrary {
            guard managedLibrary.root.path == baseRoot.appendingPathComponent("Library").path else {
                throw ServiceError.invalidConfiguration(
                    "The injected test library must belong to the runtime's exact managed root."
                )
            }
            guard coordinator == nil, lease == nil, owner == nil,
                  mutationPhase == nil, pendingCommands.isEmpty,
                  activePublicationLeaseIDs.isEmpty, !cleanupBlocked,
                  !dataRootMigrationInFlight else {
                throw ServiceError.busy(retryAfterMilliseconds: 250)
            }
        }
        let configuration = try PXECore.ServerConfiguration(
            interfaceName: "en0",
            subnet: PXECore.IPv4Subnet(cidr: "192.0.2.0/24"),
            serverAddress: PXECore.IPv4Address(serverAddress),
            httpPort: httpPort,
            libraryRootPath: baseRoot.appendingPathComponent("Library", isDirectory: true).path,
            tftpRootPath: baseRoot.appendingPathComponent("TFTP", isDirectory: true).path,
            secureBootEnabled: false
        )
        if let managedLibrary {
            self.library = managedLibrary
            self.bootPayloadStorageBudget = managedLibrary.bootPayloadStorageBudget
        }
        self.publisher = publisher
        self.serviceConfiguration = configuration
    }

    /// Deterministic test seam for exercising real requests suspended in the
    /// production mutation queue. It is excluded from release builds.
    func beginHeldMutationForTesting() async throws {
        try await acquireMutation(.configuringLibrary)
    }

    func mutationWaiterCountForTesting() -> Int {
        mutationWaiters.count
    }

    func endHeldMutationForTesting() {
        releaseMutation()
    }

    func beginDataPlaneObservationCaptureForTesting(
        tftpRoot: URL
    ) async throws -> BoundedDataPlaneObservationIngress {
        let library = try ensureManagedLibrary()
        return try await beginDataPlaneObservationCapture(library: library, tftpRoot: tftpRoot)
    }

    func consumeDataPlaneObservationForTesting(_ observation: DataPlaneRuntimeObservation) async {
        await consumeDataPlaneObservation(observation)
    }

    func setActiveDeploymentRunIdentityForTesting(
        _ identity: PXECore.DeploymentRunIdentity?
    ) {
        activeDeploymentRunIdentity = identity
    }

    func setGemmaAdvisoryAuditRecorderForTesting(
        _ recorder: (any GemmaAdvisoryAuditRecording)?
    ) {
        gemmaAuditRecorderOverride = recorder
    }

    func installTelemetrySessionForTesting(_ session: PXECore.ClientSession) async -> Bool {
        await persistTelemetrySession(
            session,
            newEvent: nil,
            observedAt: session.events.last?.timestamp ?? session.startedAt
        )
    }

    func scheduleFailureInsightForTesting(
        sessionID: UUID,
        observedAt: Date
    ) async {
        await scheduleFailureInsightIfNeeded(
            for: sessionID,
            observedAt: observedAt
        )
    }

    func enqueueModelNotInvokedSessionFailureAuditForTesting(
        sessionID: UUID,
        observedAt: Date
    ) async {
        await enqueueFailureInsightAudit(
            token: FailureInsightAuditToken(
                attemptID: UUID(),
                sessionID: sessionID,
                observedAt: observedAt
            ),
            result: .failedClosed(modelWasInvoked: false),
            coalescingSessionID: sessionID
        )
    }

    func combinedStatusMessageForTesting(backendError: String?) -> String? {
        combinedStatusMessage(backendError: backendError)
    }

    func advisoryAuditDiscontinuityHydrationAttemptCountForTesting() -> Int {
        advisoryAuditDiscontinuityHydrationAttemptCount
    }

    func setAdvisoryAuditDiscontinuityHydrationReadForTesting(
        _ read: (
            @Sendable () async throws -> ServiceEventJournal.AdvisoryAuditDiscontinuity?
        )?
    ) {
        advisoryAuditDiscontinuityHydrationReadOverride = read
    }

    func persistAdvisoryAuditDiscontinuityForTesting(
        cause: ServiceEventJournal.AdvisoryAuditDiscontinuityCause,
        observedAt: Date
    ) async {
        await noteAdvisoryAuditDiscontinuity(
            cause: cause,
            observedAt: observedAt
        )
    }

    func failureInsightAdmissionIsOpenForTesting() -> Bool {
        openFailureInsightAdmissionEpoch != nil
    }

    func failureInsightPendingAuditCountForTesting() -> Int {
        pendingFailureInsightAudits.count
    }

    func failureInsightMaximumObservedPendingAuditCountForTesting() -> Int {
        maximumObservedPendingFailureInsightAuditCount
    }

    func failureInsightPendingAuditCapacityForTesting() -> Int {
        Self.maximumPendingFailureInsightAudits
    }

    func telemetrySessionEventCountForTesting() -> Int {
        telemetrySessions.values.reduce(into: 0) { count, session in
            count += session.events.count
        }
    }

    func beginHeldTelemetrySessionPersistenceForTesting() async {
        await acquireTelemetrySessionPersistence()
    }

    func telemetrySessionPersistenceWaiterCountForTesting() -> Int {
        telemetrySessionPersistenceWaiters.count
    }

    func endHeldTelemetrySessionPersistenceForTesting() {
        releaseTelemetrySessionPersistence()
    }

    func failNextDeterministicTelemetrySessionPersistenceForTesting() {
        shouldFailNextDeterministicTelemetrySessionPersistenceForTesting = true
    }

    func failNextHTTPTransferEventPersistenceForTesting() {
        shouldFailNextHTTPTransferEventPersistenceForTesting = true
    }

    func expireInactiveTelemetrySessionsForTesting(at observedAt: Date) async {
        await expireInactiveTelemetrySessions(at: observedAt)
    }

    func endTelemetrySessionForTesting(
        id: UUID,
        reason: String,
        endedAt: Date,
        eventID: UUID
    ) async -> Bool {
        await endTelemetrySession(
            id: id,
            reason: reason,
            endedAt: endedAt,
            eventID: eventID
        )
    }

    func hasAuthoritativeLazyClientForTesting(address: String) -> Bool {
        authoritativeLazyClient(address: address) != nil
    }

    /// Sets up an inert split-lane capture authority. No listener, mount,
    /// external share or privileged runner is started by this fixture seam.
    func configureAutomaticWindowsNeighborForTesting(
        scope: DaemonAutomaticWindowsCaptureScope?,
        binding: IPv4InterfaceBinding,
        deploymentRun: PXECore.DeploymentRunIdentity,
        runner: any CommandRunning
    ) throws {
        automaticWindowsCaptureScope = scope
        automaticWindowsCaptureInterfaceBinding = scope == nil ? nil : binding
        windowsCaptureNeighborResolver = WindowsCaptureNeighborResolver(runner: runner)
        activeDeploymentRunIdentity = deploymentRun
        lazyCatalogueGenerationID = deploymentRun.publicationGenerationID
        lazyPublicationStopping = false
        owner = inProcessClientIdentity
        qualificationCaptureOwner = owner
        lease = ServiceLease(
            ownerPID: inProcessClientIdentity.processIdentifier,
            expiresAt: Date().addingTimeInterval(120)
        )
        serviceConfiguration = try PXECore.ServerConfiguration(
            interfaceName: binding.interfaceName,
            subnet: PXECore.IPv4Subnet(cidr: "\(binding.network)/\(binding.prefixLength)"),
            serverAddress: PXECore.IPv4Address(binding.address),
            libraryRootPath: baseRoot.appendingPathComponent("Library").path,
            tftpRootPath: baseRoot.appendingPathComponent("TFTP").path
        )
        let smb = try TemporarySMBShareManager(
            allowedRoot: baseRoot.appendingPathComponent("Library"),
            ledgerURL: baseRoot.appendingPathComponent("State/test-neighbor-shares.json"),
            canMutateExternalShares: false
        )
        coordinator = PXEServiceCoordinator(dnsmasq: nil, http: nil, smb: smb)
    }

    func configureOwnedLocalTestNeighborForTesting(binding: IPv4InterfaceBinding,
        deploymentRun: PXECore.DeploymentRunIdentity, runner: any CommandRunning,
        mac: String = "02:00:00:00:00:37") throws -> UUID {
        try configureAutomaticWindowsNeighborForTesting(scope: nil, binding: binding,
            deploymentRun: deploymentRun, runner: runner)
        let sessionID = UUID()
        let authority = ValidatedLocalTestClientAuthority(sessionID: sessionID, owner: inProcessClientIdentity,
            deploymentRun: deploymentRun, localLeaseID: lease!.id, interfaceBinding: binding,
            httpPort: serviceConfiguration!.httpPort, firmware: .uefiX64,
            stopGeneration: stopGeneration, maximumRuntimeSeconds: 120)
        localTestClientScope = OwnedLocalTestClientScope(authority: LocalTestClientScopeIdentity(authority),
            bridgeID: UUID(), runnerLeaseID: UUID(), helperLifecycleGeneration: 1, canonicalMAC: mac,
            physicalClientIdentity: LocalTestClientProcessIdentity(processIdentifier: 90001,
                parentProcessIdentifier: 90000, effectiveUserIdentifier: inProcessClientIdentity.effectiveUserIdentifier,
                startTimeSeconds: 1, startTimeMicroseconds: 2, executablePath: "/fixture/qemu-system-x86_64"),
            hardDeadline: Date().addingTimeInterval(120))
        let physical = localTestClientScope!.physicalClientIdentity
        localTestProcessIdentityResolver = { pid in
            guard pid == physical.processIdentifier else { throw ServiceError.leaseRejected }
            return physical
        }
        return sessionID
    }

    func revokeOwnedLocalTestNeighborForTesting(_ id: UUID) async { await revokeLocalTestClientScope(id) }

    func resolvedCurrentLazyClientBindingForTesting(address: String) async -> String? {
        await resolveCurrentLazyClient(address: address)?.binding
    }

    func invalidateAutomaticWindowsNeighborForTesting() async {
        stopGeneration &+= 1
        await stopLazyPublicationControl()
    }

    func replaceAutomaticWindowsNeighborOwnerForTesting() {
        owner = DaemonXPCClientIdentity(
            processIdentifier: inProcessClientIdentity.processIdentifier,
            effectiveUserIdentifier: inProcessClientIdentity.effectiveUserIdentifier
        )
    }

    func finishDataPlaneObservationCaptureForTesting() async {
        await finishDataPlaneObservationCapture(
            endingSessions: true,
            reason: "PXE service observation stopped in a deterministic test."
        )
    }

    func telemetrySnapshotForTesting() async throws -> PXECore.ServiceSnapshot {
        try await snapshot()
    }
#endif

    private func busyResponse(for request: DaemonXPCRequest) -> DaemonXPCResponse {
        .failure(
            for: request,
            error: PXECore.ServiceErrorDTO(
                code: "busy",
                message: ServiceError.busy(retryAfterMilliseconds: 250).localizedDescription,
                retryAfterMilliseconds: 250
            )
        )
    }

    private func recorrelate(
        _ response: DaemonXPCResponse,
        to request: DaemonXPCRequest
    ) -> DaemonXPCResponse {
        var response = response
        response.protocolVersion = request.protocolVersion
        response.commandID = request.commandID
        response.correlationID = request.correlationID
        response.kind = request.kind
        return response
    }

    private nonisolated static func transportError(_ error: Error) -> PXECore.ServiceErrorDTO {
        if error is CancellationError {
            return PXECore.ServiceErrorDTO(code: "cancelled", message: "The operation was cancelled.")
        }
        if let windows = error as? WindowsSMBPreparationFailure {
            return PXECore.ServiceErrorDTO(
                code: windows.serviceErrorCode,
                message: windows.localizedDescription,
                details: ["stage": windows.stage.rawValue]
            )
        }
        if let windows = error as? WindowsSMBSessionAdmissionFailure {
            let code = switch windows {
            case .providerUnavailable: "windowsSessionUnavailable"
            case .clientConflict: "windowsSessionConflict"
            case .requirementsRejected: "windowsSessionPolicyRejected"
            case .cleanupIncomplete: "windowsSessionCleanupIncomplete"
            }
            return PXECore.ServiceErrorDTO(code: code, message: windows.localizedDescription)
        }
        if let contract = error as? DaemonXPCContractError {
            let code = switch contract {
            case .unsupportedVersion: "unsupportedVersion"
            case .invalidDeadline: "invalidDeadline"
            case .deadlineExceeded: "deadlineExceeded"
            case .correlationMismatch: "correlationMismatch"
            case .commandMismatch: "commandMismatch"
            case .kindMismatch: "kindMismatch"
            case .embeddedCommandMismatch: "embeddedCommandMismatch"
            case .sourceLeaseRequired: "sourceLeaseRequired"
            }
            return PXECore.ServiceErrorDTO(code: code, message: contract.localizedDescription)
        }
        if error is LibrarySourceObservationReconciliationError {
            return PXECore.ServiceErrorDTO(
                code: "duplicateCommand",
                message: error.localizedDescription
            )
        }
        if error is LibrarySourceContractError
            || error is ReferencedImagePreparationContractError {
            return PXECore.ServiceErrorDTO(
                code: "invalidRequest",
                message: error.localizedDescription
            )
        }
        if let service = error as? ServiceError {
            switch service {
            case .busy(let retryAfterMilliseconds):
                return PXECore.ServiceErrorDTO(
                    code: "busy",
                    message: service.localizedDescription,
                    retryAfterMilliseconds: retryAfterMilliseconds
                )
            case .managementOwnerMismatch:
                return PXECore.ServiceErrorDTO(code: "managementOwnerMismatch", message: service.localizedDescription)
            case .leaseRejected:
                return PXECore.ServiceErrorDTO(code: "leaseRejected", message: service.localizedDescription)
            case .serviceAlreadyRunning:
                return PXECore.ServiceErrorDTO(code: "alreadyRunning", message: service.localizedDescription)
            case .serviceNotRunning:
                return PXECore.ServiceErrorDTO(code: "notRunning", message: service.localizedDescription)
            case .commandTimedOut:
                return PXECore.ServiceErrorDTO(code: "deadlineExceeded", message: service.localizedDescription)
            case .invalidConfiguration:
                return PXECore.ServiceErrorDTO(code: "invalidRequest", message: service.localizedDescription)
            case .unsafePath:
                return PXECore.ServiceErrorDTO(code: "unsafePath", message: service.localizedDescription)
            case .importFailed:
                return PXECore.ServiceErrorDTO(code: "importFailed", message: service.localizedDescription)
            case .catalogCorrupt:
                return PXECore.ServiceErrorDTO(code: "catalogCorrupt", message: service.localizedDescription)
            case .commandFailed:
                return PXECore.ServiceErrorDTO(code: "commandFailed", message: service.localizedDescription)
            }
        }
        return PXECore.ServiceErrorDTO(
            code: "internalError",
            message: error.localizedDescription,
            details: ["errorType": String(reflecting: type(of: error))]
        )
    }

    /// Uses unstructured work so the caller is not held hostage by an actor or
    /// process supervisor that ignores cancellation. On timeout, the underlying
    /// cleanup remains isolated and runtime state stays fail-closed.
    private nonisolated static func runBounded(
        timeout: TimeInterval,
        label: String,
        operation: @escaping @Sendable () async throws -> Void
    ) async throws {
        let outcome = await withCheckedContinuation { continuation in
            let completion = BoundedOperationCompletion(continuation)
            Task {
                do {
                    try await operation()
                    completion.resolve(.success)
                } catch {
                    completion.resolve(.failure(error))
                }
            }
            Task {
                let nanoseconds = UInt64(max(0.001, timeout) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanoseconds)
                completion.resolve(.failure(ServiceError.commandTimedOut(executable: label)))
            }
        }
        switch outcome {
        case .success: return
        case .failure(let error): throw error
        }
    }

    private func releaseMutation() {
        mutationPhase = nil
        let waiters = mutationWaiters
        mutationWaiters.removeAll(keepingCapacity: true)
        for waiter in waiters { waiter.resume() }
        if let pending = pendingDisconnectedOwnerIdentity {
            pendingDisconnectedOwnerIdentity = nil
            Task { await self.stopServiceIfOwnerDisconnected(client: pending) }
        }
    }

    private func updateImportJob(_ id: UUID, progress: ImportProgress) async {
        guard var job = importJobs[id], job.state == .running else { return }
        let previousPhase = job.phase
        let previousProgressBucket = Int((job.progress * 20).rounded(.down))
        job.phase = switch progress.phase {
        case .validating: .validating
        case .copying: .copying
        case .inspecting: .inspecting
        case .cataloging: .generatingScripts
        case .complete: .complete
        }
        job.bytesCopied = progress.bytesCopied
        job.totalBytes = progress.totalBytes > 0 ? progress.totalBytes : job.totalBytes
        if progress.totalBytes > 0 {
            job.progress = min(max(Double(progress.bytesCopied) / Double(progress.totalBytes), 0), 1)
        }
        importJobs[id] = job
        revision &+= 1
        let progressBucket = Int((job.progress * 20).rounded(.down))
        let shouldRecord = previousPhase != job.phase
            || progressBucket != previousProgressBucket
            || job.phase == .complete
        if shouldRecord {
            _ = await recordServiceEvent(.importJobChanged(job))
            await recordRevisionChange()
        }
    }

    private func trimImportJobs() {
        guard importJobOrder.count > 64 else { return }
        let removable = importJobOrder.filter {
            guard let job = importJobs[$0] else { return true }
            return job.state != .running && job.state != .queued
        }
        for id in removable.prefix(importJobOrder.count - 64) {
            importJobs.removeValue(forKey: id)
            importJobOrder.removeAll { $0 == id }
        }
    }
}

private enum BoundedOperationOutcome: @unchecked Sendable {
    case success
    case failure(any Error)
}

private final class BoundedOperationCompletion: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<BoundedOperationOutcome, Never>?

    init(_ continuation: CheckedContinuation<BoundedOperationOutcome, Never>) {
        self.continuation = continuation
    }

    func resolve(_ outcome: BoundedOperationOutcome) {
        let continuation = lock.withLock { () -> CheckedContinuation<BoundedOperationOutcome, Never>? in
            defer { self.continuation = nil }
            return self.continuation
        }
        continuation?.resume(returning: outcome)
    }
}

/// Keeps source media daemon-private. The HTTP worker receives read-only access
/// only through the separately sealed Boot/Active generation capability.
enum HTTPContentPermissionEnforcer {
    static func enforce(at root: URL) throws {
        for name in ["Images", "Assets"] {
            let url = root.appendingPathComponent(name, isDirectory: true)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            try rejectExtendedAccessControlList(at: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        }

        // BootScriptPublisher owns everything beneath Boot. Its Active-only
        // 0440/0550 capability, retained-root 0500 gate, and atomic pointers
        // are invariants this broad content pass must not normalize.
        let bootRoot = root.appendingPathComponent(BootPublicationStore.bootDirectoryName, isDirectory: true)
        guard FileManager.default.fileExists(atPath: bootRoot.path) else { return }
        try FileManager.default.setAttributes([.posixPermissions: 0o710], ofItemAtPath: bootRoot.path)
    }
}
