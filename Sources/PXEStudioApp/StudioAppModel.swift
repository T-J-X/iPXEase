import AppKit
import Darwin
import Foundation
import Observation
import PXECore
import PXEServiceKit
import ServiceManagement
import UniformTypeIdentifiers

enum StudioDestination: String, CaseIterable, Identifiable {
    case overview
    case images
    case drivers
    case downloads
    case profiles
    case devices
    case network
    case activity
    case diagnostics

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: "Overview"
        case .images: "Image Library"
        case .drivers: "Drivers"
        case .downloads: "Downloads"
        case .profiles: "Boot Profiles"
        case .devices: "Deployments & Clients"
        case .network: "Network & Services"
        case .activity: "Activity"
        case .diagnostics: "Diagnostics"
        }
    }

    var symbol: String {
        switch self {
        case .overview: "circle.grid.cross"
        case .images: "square.stack.3d.up"
        case .drivers: "cpu"
        case .downloads: "arrow.down.circle"
        case .profiles: "list.bullet.rectangle.portrait"
        case .devices: "laptopcomputer.and.arrow.down"
        case .network: "point.3.connected.trianglepath.dotted"
        case .activity: "waveform.path.ecg.rectangle"
        case .diagnostics: "stethoscope"
        }
    }
}

enum StudioHelperOperationState: Equatable {
    case idle
    case registering
    case awaitingApproval
    case repairing
    case removing
    case failed(String)
}

struct QualificationCaptureLaunchRequest: Equatable, Sendable {
    /// V13 bounds an unattended qualification transaction to four hours.
    /// Keep the parser and the canonical launcher on the same bound so a
    /// declared 14,400-second transaction is not silently discarded before
    /// the app reaches preflight.
    static let maximumDurationSeconds = 4 * 60 * 60
    static let maximumStartupStabilizationSeconds = 120
    static let outerPreflightApprovalFilename = "phase0-preflight.ready"

    let imageID: UUID
    let profileID: UUID?
    let firmware: PXECore.FirmwareMode
    let configuration: StudioServerConfiguration
    let durationSeconds: Int
    let windowsSMBMode: PXECore.WindowsSMBProfileMode?
    let clientBinding: String?
    let startupStabilizationSeconds: Int
    let outerPreflightApprovalFile: URL?
    let windowsServicingDerivative: WindowsServicingQualificationCandidateReference?

    init(
        imageID: UUID,
        profileID: UUID?,
        firmware: PXECore.FirmwareMode,
        configuration: StudioServerConfiguration,
        durationSeconds: Int,
        windowsSMBMode: PXECore.WindowsSMBProfileMode?,
        clientBinding: String?,
        startupStabilizationSeconds: Int,
        outerPreflightApprovalFile: URL?,
        windowsServicingDerivative: WindowsServicingQualificationCandidateReference? = nil
    ) {
        self.imageID = imageID
        self.profileID = profileID
        self.firmware = firmware
        self.configuration = configuration
        self.durationSeconds = durationSeconds
        self.windowsSMBMode = windowsSMBMode
        self.clientBinding = clientBinding
        self.startupStabilizationSeconds = startupStabilizationSeconds
        self.outerPreflightApprovalFile = outerPreflightApprovalFile
        self.windowsServicingDerivative = windowsServicingDerivative
    }

    static func parse(arguments: [String]) -> Self? {
        guard let marker = arguments.firstIndex(of: "-PXEaseQualificationCapture"),
              arguments.count > marker + 6,
              let imageID = UUID(uuidString: arguments[marker + 1]),
              let firmware = parseFirmware(arguments[marker + 2]),
              let httpPort = Int(arguments[marker + 5]),
              let durationSeconds = Int(arguments[marker + 6]),
              (5...Self.maximumDurationSeconds).contains(durationSeconds),
              (1...65_535).contains(httpPort) else {
            return nil
        }
        let trailingArguments = Array(arguments[(marker + 7)...])
        let positionalArguments = trailingArguments.filter {
            !$0.hasPrefix("client=")
                && !$0.hasPrefix("stabilization=")
                && !$0.hasPrefix("phase0-ready-file=")
        }
        guard positionalArguments.count <= 2 else { return nil }
        let profileID: UUID?
        if let profileArgument = positionalArguments.first {
            guard let parsedProfileID = UUID(uuidString: profileArgument) else {
                return nil
            }
            profileID = parsedProfileID
        } else {
            profileID = nil
        }
        let windowsSMBMode: PXECore.WindowsSMBProfileMode?
        if positionalArguments.count == 2 {
            switch positionalArguments[1].lowercased() {
            case "local", "notrequired":
                windowsSMBMode = .notRequired
            case "smb", "authenticated", "authenticatedsession":
                windowsSMBMode = .authenticatedSession
            default:
                return nil
            }
        } else {
            windowsSMBMode = nil
        }
        let clientArguments = trailingArguments.filter { $0.hasPrefix("client=") }
        guard clientArguments.count <= 1 else { return nil }
        let clientBinding = clientArguments
            .first(where: { $0.hasPrefix("client=") })
            .map { String($0.dropFirst("client=".count)).lowercased() }
        if let clientBinding,
           !(clientBinding.utf8.count == 12
                && clientBinding.allSatisfy { $0.isHexDigit && !$0.isUppercase }) {
            return nil
        }
        let stabilizationArguments = trailingArguments.filter {
            $0.hasPrefix("stabilization=")
        }
        guard stabilizationArguments.count <= 1 else { return nil }
        let stabilizationArgument = stabilizationArguments.first
        let startupStabilizationSeconds: Int
        if let stabilizationArgument {
            guard let parsed = Int(stabilizationArgument.dropFirst("stabilization=".count)),
                  (0...Self.maximumStartupStabilizationSeconds).contains(parsed) else {
                return nil
            }
            startupStabilizationSeconds = parsed
        } else {
            startupStabilizationSeconds = 0
        }
        let outerPreflightArguments = trailingArguments.filter {
            $0.hasPrefix("phase0-ready-file=")
        }
        guard outerPreflightArguments.count <= 1 else { return nil }
        let outerPreflightApprovalFile: URL?
        if let argument = outerPreflightArguments.first {
            let rawPath = String(argument.dropFirst("phase0-ready-file=".count))
            let candidate = URL(fileURLWithPath: rawPath).standardizedFileURL
            guard rawPath.hasPrefix("/"),
                  rawPath.utf8.count <= 1_024,
                  !rawPath.contains("\0"),
                  candidate.path == rawPath,
                  candidate.lastPathComponent == Self.outerPreflightApprovalFilename else {
                return nil
            }
            outerPreflightApprovalFile = candidate
        } else {
            outerPreflightApprovalFile = nil
        }
        let configuration = StudioServerConfiguration(
            interfaceName: arguments[marker + 3],
            address: arguments[marker + 4],
            httpPort: httpPort,
            proxyModeOnly: true
        )
        guard !configuration.interfaceName.isEmpty,
              !configuration.address.isEmpty else { return nil }
        return Self(
            imageID: imageID,
            profileID: profileID,
            firmware: firmware,
            configuration: configuration,
            durationSeconds: durationSeconds,
            windowsSMBMode: windowsSMBMode,
            clientBinding: clientBinding,
            startupStabilizationSeconds: startupStabilizationSeconds,
            outerPreflightApprovalFile: outerPreflightApprovalFile
        )
    }

    private static func parseFirmware(_ value: String) -> PXECore.FirmwareMode? {
        switch value.lowercased() {
        case "bios", "seabios", "legacybios": .legacyBIOS
        case "uefi", "uefix64": .uefiX64
        default: nil
        }
    }
}

enum QualificationCaptureLaunchPolicy {
    static func shouldOpenMainWindow(arguments: [String]) -> Bool {
        QualificationCaptureLaunchRequest.parse(arguments: arguments) != nil
    }
}

enum StudioPhysicalPCBootPolicy {
    static func canonicalMAC(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let canonical: String
        if value.utf8.count == 12 {
            canonical = value
        } else {
            let separator: Character = value.contains(":") ? ":" : "-"
            let octets = value.split(separator: separator, omittingEmptySubsequences: false)
            guard octets.count == 6, octets.allSatisfy({ $0.utf8.count == 2 }) else { return nil }
            canonical = octets.joined()
        }
        guard canonical.utf8.count == 12,
              canonical.unicodeScalars.allSatisfy({ (48...57).contains($0.value) || (97...102).contains($0.value) }),
              let firstByte = UInt8(canonical.prefix(2), radix: 16),
              firstByte & 1 == 0,
              canonical != "000000000000" else { return nil }
        return canonical
    }
}

enum StudioPhysicalPCBootAction: Equatable {
    case prepareMedia, enableProfile, editProfile, selectNetwork, refreshHelper, regenerateToken, wait, stopServer, tryOnPC
}

struct StudioPhysicalPCBootPresentation: Equatable {
    let title: String
    let detail: String
    let action: StudioPhysicalPCBootAction
}

enum StudioInspectorTab: String, CaseIterable, Identifiable, Sendable {
    case details = "Details"
    case bootMenu = "Boot Menu"

    var id: String { rawValue }
}

enum StudioInspectorContent: Equatable, Sendable {
    case server
    /// Hosted inspector identity is selection-only. The inspector resolves
    /// current objects from the model so heartbeat and mutation updates cannot
    /// leave truthful-looking actions bound to stale captured values.
    case image(UUID)
    case imageSelection([UUID])
    case profile(UUID)
    case session(UUID)
}

private enum StudioHelperMaintenanceError: LocalizedError {
    case activeWork
    case activeDownloads
    case unconfirmedStatus

    var errorDescription: String? {
        switch self {
        case .activeWork:
            "The privileged helper still owns active PXE services or work. Stop them before changing its registration."
        case .activeDownloads:
            "Wait for download work to finish, or pause or cancel the active download, then check again."
        case .unconfirmedStatus:
            "Could not confirm current service status. Refresh status and try again."
        }
    }
}

private struct StudioStopConfirmationError: LocalizedError {
    let failures: [String]

    var errorDescription: String? {
        "IPXease could not confirm complete shutdown: \(failures.joined(separator: "; "))"
    }
}

private enum QualificationCapturePreflightError: LocalizedError {
    case unavailable
    case failedChecks([String])
    case routerDHCPMissing
    case catalogReadinessTimedOut(String)
    case outerPreflightApprovalInvalid
    case outerPreflightApprovalTimedOut
    case serviceReadinessTimedOut

    var errorDescription: String? {
        switch self {
        case .unavailable:
            "Qualification capture preflight could not establish a current helper observation."
        case .failedChecks(let checks):
            "Qualification capture preflight failed: \(checks.joined(separator: "; "))."
        case .routerDHCPMissing:
            "Qualification capture preflight did not produce a current Router DHCP check."
        case .catalogReadinessTimedOut(let detail):
            "IPXease did not finish loading the requested image and profile before qualification capture: \(detail)"
        case .outerPreflightApprovalInvalid:
            "The qualification outer-preflight approval marker was invalid or unsafe."
        case .outerPreflightApprovalTimedOut:
            "The qualification outer preflight did not approve server preparation within 120 seconds."
        case .serviceReadinessTimedOut:
            "Qualification capture started the service, but it did not become fully Online within 30 seconds."
        }
    }
}

private enum QualificationCaptureSMBTokenAdmissionError: LocalizedError {
    case profileRequired
    case profileMissing
    case tokenUnavailable

    var errorDescription: String? {
        switch self {
        case .profileRequired:
            "Authenticated SMB qualification requires an exact Windows profile UUID."
        case .profileMissing:
            "The authenticated SMB qualification profile is not present in the current catalog snapshot."
        case .tokenUnavailable:
            "The authenticated SMB profile has no unused app-lifetime install token. Open that profile and regenerate its token before retrying."
        }
    }
}

extension UTType {
    static var pxeISOImage: UTType { UTType(filenameExtension: "iso") ?? .diskImage }
    static var pxeRecipePack: UTType { UTType(filenameExtension: "pxerecipepack") ?? .json }
}

@MainActor
@Observable
final class StudioAppModel {
    private let service: any StudioServiceFacade
    private let folderObservationService: (any StudioFolderReconciliationServicing)?
    private let helperRegistration: any HelperServiceManaging
    private let updater: any StudioUpdating
    private let preferencesStore: any StudioPreferencesStoring
    @ObservationIgnored private var heartbeatTask: Task<Void, Never>?
    @ObservationIgnored private var gemmaAssistanceSyncTask: Task<Void, Never>?
    @ObservationIgnored private var gemmaAssistanceSyncGeneration = 0
    @ObservationIgnored private var gemmaIdentificationTask: Task<Void, Never>?
    @ObservationIgnored private var gemmaIdentificationGeneration = UUID()
    @ObservationIgnored private var gemmaIdentificationActiveGeneration: UUID?
    private(set) var gemmaIdentificationImageID: UUID?
    private(set) var isIdentifyingImageWithGemma = false
    private(set) var isCancellingImageWithGemma = false
    private(set) var gemmaIdentificationWasCancelled = false
    private var gemmaIdentificationImageFacts: StudioBootImage?
    private var gemmaIdentificationStoredResult: PXECore.GemmaImageIdentificationResult?
    private var gemmaIdentificationStoredFailure: String?
    @ObservationIgnored private var importTask: Task<Void, Never>?
    @ObservationIgnored private var imagePreparationTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private let interfaceDiscovery: @Sendable () -> [StudioNetworkInterface]
    @ObservationIgnored private let heartbeatInterval: Duration
    @ObservationIgnored private let currentDate: @Sendable () -> Date
    @ObservationIgnored private let launchArguments: [String]
    @ObservationIgnored private let catalogPresentationCache: StudioCatalogPresentationCache?
    private(set) var isPresentingCachedCatalog = false
    private var requestedCachedCatalogRefresh = false
    @ObservationIgnored private let revealDownloadInFinder: @MainActor (URL) -> Void
    @ObservationIgnored private let clientOnlyTestBootLauncherAvailable: Bool
    @ObservationIgnored private let uiTestAllowsOnboardingInLocalAdHocLane: Bool
    @ObservationIgnored private var diagnosticsConfigurationFingerprint: String?
    @ObservationIgnored private var diagnosticsContextID = UUID()
    @ObservationIgnored private var heartbeatFailureCount = 0
    @ObservationIgnored private var heartbeatConnectionEstablishedOnce = false
    @ObservationIgnored private var heartbeatLoopStartedAt: Date?
    private enum ServiceObservationState: Equatable {
        case active(UUID), sleeping, terminating
    }
    private var serviceObservationState = ServiceObservationState.active(UUID())
    private var isReconcilingSnapshot = false
    @ObservationIgnored private var needsFollowUpSnapshotReconciliation = false
    @ObservationIgnored private var updateAdmission: StudioUpdateAdmission?
    @ObservationIgnored private var downloadAccessGeneration = UUID()
    @ObservationIgnored private var legacyOperationID: UUID?
    @ObservationIgnored private var retiredServiceInstanceIDs: [UUID] = []
    @ObservationIgnored private var didProcessQualificationCaptureArguments = false
    @ObservationIgnored private var didProcessImportArguments = false
    @ObservationIgnored private var qualificationCaptureActive = false
    @ObservationIgnored private var runningCaptureEvidence: StudioQualificationEvidence?
    private static let maximumRetiredServiceInstances = 16
    private static let heartbeatWarmupGrace: TimeInterval = 15
    private static let helperDiagnosticID = "helper"
    private static let routerDHCPDiagnosticID = "router-dhcp"
    private static let diagnosticRunFailureID = "preflight-run"
    private static let fullPreflightDiagnosticPrefix = "fullPreflight-"

    private enum PrivilegedServiceFailureKind: Equatable {
        case authorization
        case unavailable
        case interrupted
        case operation
    }

    let bootStorage: StudioBootStorageMonitor
    var snapshot: StudioSnapshot
    var operations = StudioOperationTracker()
    private var imagePreparationResults: [UUID: StudioImagePreparationState] = [:]
    private var managedWindowsReinspectionProgress: [UUID: ImportProgress] = [:]
    @ObservationIgnored private var pendingWindowsSetupRefreshes: [UUID: (checksum: String, size: Int64)] = [:]
    var destination: StudioDestination = .overview {
        didSet {
            if destination != oldValue { inspectorTab = .details }
        }
    }
    var selectedImageIDs: Set<UUID> = [] {
        didSet {
            if selectedImageIDs != oldValue { cancelGemmaImageIdentification(clearResult: true) }
        }
    }
    var selectedSessionID: UUID?
    var selectedProfileID: UUID? {
        didSet {
            if selectedProfileID != oldValue { inspectorTab = .details }
        }
    }
    let windowsSMBProfileTokens = StudioWindowsSMBProfileTokenStore()
    var pendingWindowsSMBTokenRegenerationProfileID: UUID?
    // Fail closed until the workspace reports its actual restored geometry. This
    // prevents a compact window from briefly presenting an overlapping inspector.
    var inspectorFitsCurrentWindow = false
    // Selection changes also happen while no inspector view is mounted.
    var inspectorTab: StudioInspectorTab = .details
    var isNetworkDetailsPresented = true
    var isInspectorPresented: Bool {
        didSet {
            persistPreferences()
        }
    }
    // Compact inspection is an explicit, session-only request. Persisted
    // sidebar intent must not open a modal sheet merely because a window shrank.
    var isCompactInspectorPresented = false
    var isShowingCommandPalette = false
    var isShowingSetupAssistant = false
    var pendingImageRevealID: UUID?
    var pendingProfileRevealID: UUID?
    private enum CompactInspectorFollowUp {
        case organizeSelection
        case imageLocations(UUID)
        case importImage
        case operations
        case commandPalette
        case setupAssistant
    }
    private var compactInspectorFollowUp: CompactInspectorFollowUp?
    var isPerformingCommand: Bool {
        get { !operations.active.isEmpty }
        set {
            if newValue, legacyOperationID == nil {
                legacyOperationID = beginOperation(.legacy, label: lastCommandLabel ?? "Working…")
            } else if !newValue, let legacyOperationID {
                finishOperation(.legacy, id: legacyOperationID, outcome: .succeeded)
                self.legacyOperationID = nil
            }
        }
    }
    var isImporting: Bool { operations.isActive(.imageImport) }
    /// UI-only batch progress for a multi-selection import. The daemon still
    /// owns per-file durable progress; these values make the app's batch
    /// boundary visible without pretending the files are imported atomically.
    var importBatchTotal = 0
    var importBatchCompleted = 0
    var importBatchCurrentFilename: String?
    private(set) var importCurrentFileStartedAt: Date?
    private(set) var isCancellingImport = false
    var currentImportJob: PXECore.ImportJob? {
        guard isImporting, hasCurrentConnectionEvidence else { return nil }
        return StudioISOImportPresentation.activeJob(
            in: snapshot.importJobs,
            filename: importBatchCurrentFilename,
            startedAfter: importCurrentFileStartedAt
        )
    }
    var isPreparingReferencedImage: Bool {
        operations.hasActiveOperation(in: .imagePreparation)
    }
    var isShowingImporter = false
    var isShowingOnboarding = false

    /// The local ad-hoc development lane has no Developer ID team. Onboarding
    /// and its permission gates are suppressed there and for qualification
    /// capture launches; signed distribution builds keep the full flow.
    static let isLocalAdHocLane: Bool = ServiceXPCClient.usesLocalPairLane

    var suppressesOnboarding: Bool {
        qualificationCaptureActive
            || (Self.isLocalAdHocLane && !uiTestAllowsOnboardingInLocalAdHocLane)
    }
    /// A capture remains bounded by the hosted runtime. The operator can
    /// interrupt it through the same composite Stop used by ordinary runs;
    /// stopping the capture does not establish a successful client outcome.
    var isQualificationCaptureRunning: Bool {
        runningCaptureEvidence != nil && snapshot.phase != .offline
    }
    var isShowingOperations = false
    var isScanningLibrarySource: Bool {
        operations.hasActiveOperation(in: .librarySource)
    }
    var presentedError: String?
    var serviceObservationNotice: String?
    var testClientStatus: PXECore.TestClientStatus?
    @ObservationIgnored private var testClientPollTask: Task<Void, Never>?
    @ObservationIgnored private var testClientLaunchTask: Task<PXECore.TestClientStatus, Error>?
    @ObservationIgnored private var localTestProviderWorkflow: StudioLocalTestProviderWorkflow?
    private(set) var localTestBootCapabilities: LocalTestBootCapabilities?
    private(set) var isRefreshingLocalTestBootCapabilities = false
    private(set) var isStoppingTestClient = false
    var librarySourceCacheNotice: String?
    private(set) var folderObservationStatuses: [UUID: PXECore.FolderSourceReconciliationStatus] = [:]
    private(set) var folderObservationNotice: String?
    private(set) var folderPageWindow = StudioFolderPageWindow()
    private(set) var folderBrowserSourceID: UUID?
    @ObservationIgnored private var folderPageTask: Task<Void, Never>?
    @ObservationIgnored private var folderObservationPollTask: Task<Void, Never>?
    @ObservationIgnored private var folderObservationLifecycleTask: Task<Void, Never>?
    @ObservationIgnored private var folderObservationLifecycleID = UUID()
    @ObservationIgnored private var folderObservationIsTerminating = false
    @ObservationIgnored private var folderObservationDesiredSuspended = false
    var lastCommandLabel: String? { operations.mostRecentActiveLabel }
    var helperStatus: HelperRegistrationStatus = .notFound
    var helperOperationState: StudioHelperOperationState = .idle {
        didSet {
            if isMaintainingHelper { invalidateUpdateAdmission() }
        }
    }
    var updateState: StudioUpdateState
    var isAuthorizingUpdateCheck: Bool { operations.isActive(.updateAuthorization) }
    private var librarySourceState = StudioLoadableState(
        value: StudioLibrarySourceListing(sources: [], discoveredImages: [])
    )
    var librarySources: [StudioLibrarySource] {
        get { librarySourceState.value.sources }
        set { librarySourceState.value.sources = newValue }
    }
    var discoveredLibraryImages: [StudioDiscoveredLibraryImage] {
        get { librarySourceState.value.discoveredImages }
        set { librarySourceState.value.discoveredImages = newValue }
    }
    var librarySourceFailure: StudioLibrarySourceFailure?
    var librarySourcesAreStale: Bool { librarySourceState.failure != nil }
    private var libraryTaxonomyState = StudioLoadableState(value: StudioLibraryTaxonomy.empty)
    var libraryTaxonomy: StudioLibraryTaxonomy { libraryTaxonomyState.value }
    var isRefreshingLibraryTaxonomy: Bool { libraryTaxonomyState.phase.isLoading }
    var libraryTaxonomyFailure: String? { libraryTaxonomyState.failure?.message }
    var libraryTaxonomyIsStale: Bool { libraryTaxonomyState.freshness == .stale }
    var libraryTaxonomyHasUsableSnapshot: Bool {
        libraryTaxonomyState.freshness != .unavailable
    }
    private var catalogOperationsState = StudioLoadableState(value: [PXECore.CatalogOperation]())
    var catalogOperations: [PXECore.CatalogOperation] { catalogOperationsState.value }
    var isRefreshingCatalogOperations: Bool { catalogOperationsState.phase.isLoading }
    var catalogOperationsFailure: String? { catalogOperationsState.failure?.message }
    var catalogOperationsAreStale: Bool { catalogOperationsState.freshness == .stale }
    var catalogOperationsHaveUsableSnapshot: Bool {
        catalogOperationsState.freshness != .unavailable
    }
    var isShowingBulkOrganizer = false
    var bulkImageMetadataResult: PXECore.ImageMetadataBulkResult?
    // Independent image operations share one presentation per removal type.
    // A late preparation must not replace or dismiss a later review.
    @ObservationIgnored private var imageRemovalPreparation: (imageID: UUID, operationID: UUID)?
    @ObservationIgnored private var managedCopyRemovalPreparation: (imageID: UUID, operationID: UUID)?
    var imageRemovalPreflight: StudioImageRemovalPreflight?
    var managedCopyRemovalConfirmation: StudioImageRemovalPreflight?
    private var imageLocationStates: [UUID: StudioLoadableState<PXECore.ImageLocationDisclosureListing?>] = [:]
    var imageLocationManagerImageID: UUID?
    var isRefreshingLibrarySources: Bool { librarySourceState.phase.isLoading }
    private var recipePackState = StudioLoadableState(value: PXECore.RecipePackListing())
    var recipePackListing: PXECore.RecipePackListing {
        get { recipePackState.value }
        set { recipePackState.value = newValue }
    }
    var isRefreshingRecipePacks: Bool { recipePackState.phase.isLoading }
    var recipePackFailure: String?
    private var windowsDriverSourceState = StudioLoadableState(value: [PXECore.WindowsDriverSourceRecord]())
    var windowsDriverSources: [PXECore.WindowsDriverSourceRecord] {
        windowsDriverSourceState.value
    }
    var isRefreshingWindowsDriverSources: Bool { windowsDriverSourceState.phase.isLoading }
    var isAddingWindowsDriverSource: Bool {
        operations.hasActiveOperation(in: .windowsDriverSource)
    }
    var windowsDriverSourceFailure: String? { windowsDriverSourceState.failure?.message }
    private(set) var removingWindowsDriverSourceID: UUID?
    var windowsDriverSourcesAreStale: Bool {
        windowsDriverSourceState.freshness == .stale
    }

    var canManageWindowsDriverSources: Bool {
        canBeginPrivilegedOperation && hasPrivilegedServiceAuthority
            && !isAddingWindowsDriverSource && !isRefreshingWindowsDriverSources
    }
    var windowsDriverSourceManagementHelp: String {
        if removingWindowsDriverSourceID != nil { return "Wait for the driver inventory removal to finish." }
        if isAddingWindowsDriverSource { return "Wait for the current driver source inspection to finish." }
        if isRefreshingWindowsDriverSources { return "Wait for the driver inventory to finish loading." }
        if isPreparingReferencedImage { return "Wait for the current image preparation to finish." }
        if isMaintainingHelper { return "Wait for privileged-helper maintenance to finish." }
        if updateState.holdsLifecycleMaintenance { return "Finish or dismiss the current software update first." }
        if !usesPrivilegedService { return "Inspect and add a read-only driver source reference." }
        if helperStatus != .enabled { return "Register and approve the privileged helper before adding a driver source." }
        if !hasCurrentConnectionEvidence { return "Reconnect the privileged helper before adding a driver source." }
        if !hasManagementOwner { return "Claim the management owner in Security settings before adding a driver source." }
        return "Inspect and add a read-only driver source reference. No driver is selected or injected automatically."
    }
    private var downloadState = StudioLoadableState(value: PXECore.DownloadListing())
    var downloadListing: PXECore.DownloadListing {
        get { downloadState.value }
        set { downloadState.value = newValue }
    }
    var isRefreshingDownloads: Bool { downloadState.phase.isLoading }
    var downloadsHaveUsableSnapshot: Bool { downloadState.freshness != .unavailable }
    var downloadFailure: String?
    private(set) var revealingDownloadIDs: Set<UUID> = []
    var isClaimingManagementOwner: Bool { operations.isActive(.managementOwner) }
    var hasManagementOwner = false

    var availableInterfaces: [StudioNetworkInterface]
    var interfaceName: String {
        didSet {
            if interfaceName != oldValue {
                invalidateConfigurationDiagnostics()
                persistPreferences()
            }
        }
    }
    var serverAddress: String {
        didSet { if serverAddress != oldValue { invalidateConfigurationDiagnostics() } }
    }
    var httpPort: Int {
        didSet {
            if httpPort != oldValue {
                invalidateConfigurationDiagnostics()
                persistPreferences()
            }
        }
    }
    var proxyModeOnly = true
    var showMenuBarItem: Bool {
        didSet {
            if showMenuBarItem != oldValue { persistPreferences() }
        }
    }
    var appearancePreference: StudioAppearancePreference {
        didSet {
            if appearancePreference != oldValue { persistPreferences() }
        }
    }
    var appIconPreference: StudioAppIconVariant {
        didSet {
            if appIconPreference != oldValue { persistPreferences() }
        }
    }
    var gemmaAssistanceRequestedPolicy: GemmaAssistancePolicy {
        didSet {
            if gemmaAssistanceRequestedPolicy != oldValue {
                cancelGemmaImageIdentification(clearResult: true)
                persistPreferences()
            }
        }
    }
    private(set) var gemmaAssistanceStatus: GemmaAssistanceStatus?
    private(set) var isUpdatingGemmaAssistance = false
    private(set) var gemmaAssistanceFailure: String?
    var isGemmaAssistanceRequested: Bool {
        gemmaAssistanceRequestedPolicy == .enabled
    }
    var isAdvancedModeEnabled: Bool {
        didSet {
            if isAdvancedModeEnabled != oldValue {
                UserDefaults.standard.set(isAdvancedModeEnabled, forKey: "PXEaseAdvancedMode")
            }
        }
    }
    var libraryLocation: String

    init(
        service: any StudioServiceFacade = StudioServiceEnvironment.makeDefault(),
        folderObservationService: (any StudioFolderReconciliationServicing)? = nil,
        helperRegistration: any HelperServiceManaging = HelperServiceRegistration(),
        updater: any StudioUpdating = StudioUpdateController(),
        preferencesStore: any StudioPreferencesStoring = UserDefaultsStudioPreferencesStore(),
        clientOnlyTestBootLauncherAvailable: Bool = false,
        uiTestAllowsOnboardingInLocalAdHocLane: Bool = false,
        interfaceDiscovery: @escaping @Sendable () -> [StudioNetworkInterface] = StudioNetworkInterfaceDiscovery.activeWiredInterfaces,
        heartbeatInterval: Duration = .seconds(10),
        currentDate: @escaping @Sendable () -> Date = Date.init,
        launchArguments: [String] = ProcessInfo.processInfo.arguments,
        catalogPresentationCache: StudioCatalogPresentationCache? = nil,
        revealDownloadInFinder: @escaping @MainActor (URL) -> Void = {
            NSWorkspace.shared.activateFileViewerSelecting([$0])
        }
    ) {
        let preferences = preferencesStore.load()
        // The local development lane completes onboarding and enables its
        // permission gates at model construction, before any view can present
        // the setup assistant.
        if Self.isLocalAdHocLane && !uiTestAllowsOnboardingInLocalAdHocLane {
            UserDefaults.standard.set(true, forKey: PXEasePreferenceKeys.hasCompletedOnboarding)
            UserDefaults.standard.set(true, forKey: PXEaseLegacyIdentity.hasCompletedOnboarding)
        }
        self.interfaceDiscovery = interfaceDiscovery
        self.heartbeatInterval = heartbeatInterval
        self.currentDate = currentDate
        self.launchArguments = launchArguments
        self.catalogPresentationCache = catalogPresentationCache
        self.revealDownloadInFinder = revealDownloadInFinder
        self.clientOnlyTestBootLauncherAvailable = clientOnlyTestBootLauncherAvailable
        self.uiTestAllowsOnboardingInLocalAdHocLane = uiTestAllowsOnboardingInLocalAdHocLane
        let interfaces = interfaceDiscovery()
        let selectedInterface = interfaces.first {
            $0.name == preferences.preferredInterfaceName
        } ?? interfaces.first
        var initialSnapshot = service.initialSnapshot
        if initialSnapshot.images.isEmpty,
           initialSnapshot.profiles.isEmpty,
           let cachedCatalog = catalogPresentationCache?.load() {
            isPresentingCachedCatalog = true
            initialSnapshot.images = cachedCatalog.images
            initialSnapshot.profiles = cachedCatalog.profiles
            initialSnapshot.connectionState = .stale
            initialSnapshot.interfaceLabel = "Cached catalog visible · verifying with the helper…"
            initialSnapshot.serviceInstanceID = nil
            initialSnapshot.revision = 0
            initialSnapshot.generatedAt = .distantPast
            initialSnapshot.connectionChangedAt = cachedCatalog.savedAt
        }
        let initialInterfaceName = selectedInterface?.name ?? ""
        let initialServerAddress = selectedInterface?.address ?? ""
        availableInterfaces = interfaces
        interfaceName = initialInterfaceName
        serverAddress = initialServerAddress
        httpPort = preferences.httpPort
        showMenuBarItem = preferences.showMenuBarItem
        appearancePreference = preferences.appearance
        appIconPreference = preferences.appIcon
        gemmaAssistanceRequestedPolicy = preferences.gemmaAssistancePolicy
        self.service = service
        libraryLocation = service.managedLibraryURL?.path ?? "Unknown"
        bootStorage = StudioBootStorageMonitor { try await service.bootPayloadStorageStatus() }
        self.folderObservationService = folderObservationService ?? (service as? any StudioFolderReconciliationServicing)
        self.helperRegistration = helperRegistration
        self.updater = updater
        self.preferencesStore = preferencesStore
        updateState = updater.state
        snapshot = initialSnapshot
        isAdvancedModeEnabled = UserDefaults.standard.bool(forKey: "PXEaseAdvancedMode")
        isInspectorPresented = preferences.inspectorVisible
        selectedImageIDs = Set(initialSnapshot.images.first.map { [$0.id] } ?? [])
        selectedSessionID = initialSnapshot.sessions.first?.id
        selectedProfileID = initialSnapshot.profiles.first?.id
        windowsSMBProfileTokens.reconcile(
            profiles: initialSnapshot.profiles,
            images: initialSnapshot.images
        )
        helperStatus = helperRegistration.status
        updater.stateDidChange = { [weak self] state in
            guard let self else { return }
            updateState = state
            if !state.holdsLifecycleMaintenance {
                invalidateUpdateAdmission()
            }
        }
        updater.admissionProvider = { [weak self] in
            self?.hasValidUpdateAdmission == true
        }
        updater.installationPreparation = { [weak self] in
            guard let self else { throw StudioHelperMaintenanceError.activeWork }
            try await self.preparePrivilegedServiceForMaintenance()
        }
        startQualificationCaptureIfRequested()
        startImportedISOIfRequested()
    }

    var serviceModeDescription: String { service.modeDescription }
    /// The legacy control-plane privilege requirement. In the Phase A
    /// composition this is false, so catalog/profile/source work stays local.
    var usesPrivilegedService: Bool { service.requiresEnabledHelper }
    /// The still-required data-plane runner registration.
    var usesPrivilegedRunner: Bool { service.requiresEnabledRunner }
    var isRefreshingCachedCatalog: Bool {
        isPresentingCachedCatalog && isReconcilingSnapshot
    }

    var cachedCatalogHelp: String {
        if usesPrivilegedService, helperStatus != .enabled {
            return "Showing saved names. Approve the helper in Settings to refresh the catalog."
        }
        if isRefreshingCachedCatalog { return "Checking the saved catalog against the current service…" }
        if requestedCachedCatalogRefresh {
            return "The current catalog is still unavailable. Check the service and try again."
        }
        return "Showing saved names. Refresh the catalog to verify readiness and load the current settings."
    }

    // Cached rows contain display labels and intent, but no settings to validate.
    var bootProfilePlan: StudioBootMenuProjection? {
        guard !isPresentingCachedCatalog else { return nil }
        return StudioBootMenuPresentation.projection(profiles: snapshot.profiles, images: snapshot.images)
    }
    var canEditProfiles: Bool {
        !isPresentingCachedCatalog && service.supportsProfileEditing
            && canBeginPrivilegedOperation && hasPrivilegedServiceAuthority
    }
    var profileEditingHelp: String {
        if isPresentingCachedCatalog { return cachedCatalogHelp }
        if !service.supportsProfileEditing { return "This service connection exposes profiles as read-only." }
        if isPreparingReferencedImage { return "Wait for the current image preparation to finish." }
        if isMaintainingHelper { return "Wait for privileged-helper maintenance to finish." }
        if updateState.holdsLifecycleMaintenance { return "Finish or dismiss the current software update first." }
        if !usesPrivilegedService { return "Create or update a boot profile." }
        if helperStatus != .enabled { return "Register and approve the privileged helper before editing profiles." }
        if !hasCurrentConnectionEvidence { return "Reconnect the privileged helper before editing profiles." }
        if !hasManagementOwner { return "Claim the management owner in Security settings before editing profiles." }
        return "Create or update a boot profile. Publication remains a separate daemon-authoritative step."
    }
    var canReorderProfiles: Bool { canEditProfiles }
    var activeOperations: [StudioOperationRecord] { operations.activeRecords }
    var isServerCommandRunning: Bool { operations.isActive(.server) }
    var isDiagnosticsRunning: Bool { operations.isActive(.diagnostics) }
    var isTestClientOperationRunning: Bool { operations.isActive(.testClient) }
    var isImageMetadataOperationRunning: Bool { operations.isActive(.imageMetadata) }
    var isProfileOrderRunning: Bool { operations.isActive(.profileOrder) }
    var isAnyProfileOperationRunning: Bool { operations.hasActiveOperation(in: .profile) }
    var isTaxonomyOperationRunning: Bool { operations.hasActiveOperation(in: .taxonomy) }
    var isLibraryMetadataOperationRunning: Bool {
        isRefreshingLibraryTaxonomy
            || isTaxonomyOperationRunning
            || isImageMetadataOperationRunning
    }
    var isDownloadDomainBusy: Bool {
        isRefreshingDownloads || operations.hasActiveOperation(in: .download)
    }
    var isRecipePackDomainBusy: Bool {
        isRefreshingRecipePacks || operations.hasActiveOperation(in: .recipePack)
    }
    var isLibrarySourceDomainBusy: Bool {
        isRefreshingLibrarySources || operations.hasActiveOperation(in: .librarySource)
    }
    var isOnline: Bool { snapshot.phase == .online }
    var isConfirmedOnline: Bool {
        isOnline && hasCurrentConnectionEvidence
    }
    var shellStatus: StudioShellStatus {
        .resolve(
            connectionState: snapshot.connectionState,
            phase: snapshot.phase,
            hasCurrentEvidence: hasCurrentConnectionEvidence
        )
    }
    var serviceEvidencePresentation: StudioServiceEvidencePresentation {
        StudioServiceEvidencePresentation(shellStatus: shellStatus)
    }
    var presentedBootMenu: StudioActiveBootMenuPresentation {
        .observe(
            snapshot.activeBootMenu,
            connection: snapshot.connectionState,
            generatedAt: snapshot.generatedAt,
            at: currentDate(),
            lifetime: snapshot.staleAfter
        )
    }
    var presentedSessionTelemetryAvailability: StudioObservationAvailability {
        serviceEvidencePresentation.availability(for: snapshot.sessionTelemetryAvailability)
    }
    var presentedThroughputTelemetryAvailability: StudioObservationAvailability {
        serviceEvidencePresentation.availability(for: snapshot.throughputTelemetryAvailability)
    }
    var presentedActiveTransferTelemetryAvailability: StudioObservationAvailability {
        serviceEvidencePresentation.availability(for: snapshot.activeTransferTelemetryAvailability)
    }
    func presentedServiceAvailability(
        for service: StudioServiceState?
    ) -> StudioObservationAvailability {
        serviceEvidencePresentation.availability(
            for: service?.observationAvailability ?? .unavailable
        )
    }
    var presentedActiveSessionCountText: String {
        serviceEvidencePresentation.value(
            for: snapshot.sessionTelemetryAvailability,
            current: snapshot.activeSessionCountText
        )
    }
    var presentedCurrentThroughputText: String {
        serviceEvidencePresentation.value(
            for: snapshot.throughputTelemetryAvailability,
            current: snapshot.currentThroughputText
        )
    }
    var protectedWindowsSMBIsReady: Bool {
        serviceEvidencePresentation.confirmsProtectedWindowsSMB(
            services: snapshot.services, menu: snapshot.activeBootMenu,
            address: snapshot.serverAddress, interfaceName: snapshot.selectedInterface,
            at: currentDate(), lifetime: snapshot.staleAfter
        )
    }
    func presentedServiceHealth(for service: StudioServiceState) -> StudioServiceHealthPresentation {
        .resolve(
            service: service,
            availability: presentedServiceAvailability(for: service),
            protectedSMBReady: service.kind == .smb && protectedWindowsSMBIsReady
        )
    }
    var presentedTransferMetricTitle: String {
        if protectedWindowsSMBIsReady { return "Windows source" }
        return presentedThroughputTelemetryAvailability == .available
            ? "Current throughput"
            : "Throughput"
    }
    var presentedTransferMetricValue: String {
        protectedWindowsSMBIsReady ? "SMB ready" : presentedCurrentThroughputText
    }
    var presentedTransferMetricDetail: String {
        if protectedWindowsSMBIsReady {
            return "Protected SMB 445 · outside HTTP telemetry"
        }
        switch presentedActiveTransferTelemetryAvailability {
        case .stale:
            return "Last active-work observation is stale"
        case .unavailable:
            return snapshot.activeTransferTelemetryMessage ?? "Active operations unavailable"
        case .available:
            guard let activeWorkCount = presentedActiveWorkCount else {
                return snapshot.activeTransferTelemetryMessage ?? "Active operations unavailable"
            }
            return activeWorkCount == 1 ? "1 active operation" : "\(activeWorkCount) active operations"
        }
    }
    var presentedThroughputChartSubtitle: String {
        if protectedWindowsSMBIsReady {
            return "HTTP boot history · SMB install traffic is not metered"
        }
        switch presentedThroughputTelemetryAvailability {
        case .available: return "Last three minutes · HTTP boot assets"
        case .stale: return "Retained HTTP boot-asset history"
        case .unavailable: return "Current transfer-rate evidence unavailable"
        }
    }
    var presentedThroughputChartStatusMessage: String? {
        guard protectedWindowsSMBIsReady else { return nil }
        return "Protected Windows SMB is ready. This chart measures HTTP boot assets only and does not include SMB 445 traffic."
    }
    var presentedActiveWorkCount: Int? {
        guard presentedActiveTransferTelemetryAvailability == .available else { return nil }
        return activeWorkCount
    }
    var shouldOfferServerStop: Bool { snapshot.phase != .offline }
    var serverToggleTitle: String { shouldOfferServerStop ? "Stop Server" : "Start Server" }
    var serverToggleHelp: String {
        if isImporting { return "Wait for the current image import to finish" }
        if isPreparingReferencedImage { return "Wait for the current image preparation to finish" }
        if isServerCommandRunning { return lastCommandLabel ?? "IPXease is completing a server command" }
        if isDiagnosticsRunning { return "Wait for the current preflight diagnostics to finish" }
        if shouldOfferServerStop { return "Stop PXE services and request cleanup of temporary shares" }
        if isMaintainingHelper { return "Wait for privileged-helper maintenance to finish" }
        if updateState.holdsLifecycleMaintenance { return "Finish or dismiss the current software update first" }
        if usesPrivilegedRunner && helperStatus != .enabled {
            return "Register and approve the privileged data-plane runner before starting services"
        }
        if snapshot.connectionState == .unavailable {
            return usesPrivilegedService
                ? "Reconnect the privileged helper before starting services"
                : "Refresh the in-process control plane before starting services"
        }
        if !hasCurrentConnectionEvidence { return "Refresh current service state before starting services" }
        if !hasPrivilegedRunnerAuthority {
            return "Reconnect the privileged data-plane runner and refresh its service evidence before starting services"
        }
        if interfaceName.isEmpty || serverAddress.isEmpty { return "Connect and select an active wired IPv4 interface" }
        if preflightState != .passed { return "Run and pass current preflight diagnostics before starting services" }
        if service.requiresEnabledHelper && helperStatus != .enabled {
            return "Register and approve the privileged helper before starting services"
        }
        return "Run preflight checks and start PXE services"
    }
    private var diagnosticsLifecycleBlockReason: String? {
        switch serviceObservationState {
        case .sleeping: return "Run diagnostics after this Mac wakes"
        case .terminating: return "IPXease is closing"
        case .active: break
        }
        return isServerCommandRunning ? "Wait for the current server command to finish" : nil
    }
    var diagnosticsActionHelp: String {
        if let reason = diagnosticsLifecycleBlockReason { return reason }
        if isDiagnosticsRunning { return "IPXease is running read-only preflight checks" }
        if isMaintainingHelper { return "Wait for privileged-helper maintenance to finish" }
        if updateState.holdsLifecycleMaintenance { return "Finish or dismiss the current software update first" }
        if !hasPrivilegedServiceAuthority { return "Reconnect and approve the privileged helper before running checks" }
        return "Run read-only preflight checks for the selected network configuration"
    }
    var canToggleServer: Bool {
        guard !isServerCommandRunning else { return false }
        if shouldOfferServerStop {
            return !isImporting && !isPreparingReferencedImage && !isDiagnosticsRunning
        }
        return canStartServer
    }

    private var canStartServer: Bool {
        guard case .active = serviceObservationState, snapshot.phase == .offline,
              !isImporting, !isDiagnosticsRunning, canBeginPrivilegedOperation else { return false }
        return hasPrivilegedServiceAuthority
            && hasPrivilegedRunnerAuthority
            && !interfaceName.isEmpty
            && !serverAddress.isEmpty
            && preflightState == .passed
    }
    var selectedImageID: UUID? {
        get { selectedImageIDs.first }
        set { selectedImageIDs = Set(newValue.map { [$0] } ?? []) }
    }
    var selectedImages: [StudioBootImage] { snapshot.images.filter { selectedImageIDs.contains($0.id) } }
    var selectedImage: StudioBootImage? { selectedImages.count == 1 ? selectedImages.first : nil }
    var imageLocationManagerImage: StudioBootImage? {
        guard let imageLocationManagerImageID else { return nil }
        return snapshot.images.first { $0.id == imageLocationManagerImageID }
    }
    var pendingRemovalImage: StudioBootImage? {
        guard let preflightImageID = imageRemovalPreflight?.imageID else { return nil }
        return snapshot.images.first { $0.id == preflightImageID }
    }
    var selectedSession: StudioClientSession? { snapshot.sessions.first { $0.id == selectedSessionID } }
    var selectedProfile: StudioBootProfile? { snapshot.profiles.first { $0.id == selectedProfileID } }

    func windowsSMBTokenPresentation(
        for profileID: UUID
    ) -> StudioWindowsSMBProfileTokenPresentation? {
        windowsSMBProfileTokens.presentation(for: profileID)
    }

    func regenerateWindowsSMBToken(for profileID: UUID) {
        do {
            _ = try windowsSMBProfileTokens.regenerate(profileID: profileID)
            pendingWindowsSMBTokenRegenerationProfileID = nil
            destination = .profiles
            selectedProfileID = profileID
        } catch {
            presentedError = error.localizedDescription
        }
    }

    func dismissWindowsSMBTokenRegeneration() {
        pendingWindowsSMBTokenRegenerationProfileID = nil
    }
    var inspectorContent: StudioInspectorContent? {
        switch destination {
        case .images:
            let images = selectedImages
            if images.count > 1 { return .imageSelection(images.map(\.id)) }
            if let imageID = images.first?.id { return .image(imageID) }
            return nil
        case .profiles:
            return selectedProfileID.map(StudioInspectorContent.profile)
        case .devices:
            return selectedSessionID.map(StudioInspectorContent.session)
        case .overview, .drivers, .downloads, .activity, .diagnostics:
            return .server
        case .network:
            return nil
        }
    }
    var inspectorContentAvailable: Bool { inspectorContent != nil }
    var canPresentInspector: Bool {
        inspectorFitsCurrentWindow && inspectorContentAvailable
    }
    var isInspectorVisibleInWorkspace: Bool { isInspectorPresented && canPresentInspector }
    var canPresentRightPanel: Bool {
        destination == .network ? inspectorFitsCurrentWindow : inspectorContentAvailable
    }
    var isRightPanelVisibleInWorkspace: Bool {
        destination == .network
            ? isNetworkDetailsPresented && inspectorFitsCurrentWindow
            : isInspectorVisibleInWorkspace
    }

    func presentInspector() {
        guard inspectorContentAvailable else { return }
        // Details can target the same profile already showing its Boot Menu.
        inspectorTab = .details
        if inspectorFitsCurrentWindow {
            isInspectorPresented = true
        } else {
            isCompactInspectorPresented = true
        }
    }

    func dismissCompactInspector() {
        compactInspectorFollowUp = nil
        isCompactInspectorPresented = false
    }

    func completeCompactInspectorDismissal() {
        let followUp = compactInspectorFollowUp
        compactInspectorFollowUp = nil
        switch followUp {
        case .organizeSelection:
            guard destination == .images else { return }
            presentBulkOrganizer()
        case .imageLocations(let imageID):
            guard destination == .images else { return }
            openImageLocationManager(for: imageID)
        case .importImage:
            presentImporter()
        case .operations:
            presentOperations()
        case .commandPalette:
            presentCommandPalette()
        case .setupAssistant:
            presentSetupAssistant()
        case nil:
            break
        }
    }

    var canPresentCommandPalette: Bool {
        !isShowingCommandPalette && !isShowingOnboarding && !isShowingOperations
            && !isShowingImporter && !isShowingBulkOrganizer && !isShowingSetupAssistant
    }

    func presentCommandPalette() {
        guard canPresentCommandPalette else { return }
        if isCompactInspectorPresented {
            compactInspectorFollowUp = .commandPalette
            isCompactInspectorPresented = false
            return
        }
        // Native file panels and local editors own keyboard focus while open.
        guard NSApp?.mainWindow?.attachedSheet == nil,
              NSApp?.keyWindow?.sheetParent == nil else { return }
        isShowingCommandPalette = true
    }

    func presentSetupAssistant() {
        guard canPresentCommandPalette else { return }
        if isCompactInspectorPresented {
            compactInspectorFollowUp = .setupAssistant
            isCompactInspectorPresented = false
            return
        }
        guard NSApp?.mainWindow?.attachedSheet == nil,
              NSApp?.keyWindow?.sheetParent == nil else { return }
        navigate(to: .profiles)
        isShowingSetupAssistant = true
    }

    func revealImage(_ imageID: UUID) {
        guard snapshot.images.contains(where: { $0.id == imageID }) else { return }
        navigate(to: .images)
        pendingImageRevealID = imageID
    }

    func revealProfile(_ profileID: UUID) {
        guard snapshot.profiles.contains(where: { $0.id == profileID }) else { return }
        navigate(to: .profiles)
        pendingProfileRevealID = profileID
    }

    func presentImporter() {
        guard importImageControlAvailability.isEnabled else {
            presentedError = importImageControlAvailability.help
            return
        }
        if isCompactInspectorPresented {
            compactInspectorFollowUp = .importImage
            isCompactInspectorPresented = false
            return
        }
        isShowingImporter = true
    }

    func presentOperations() {
        if isCompactInspectorPresented {
            compactInspectorFollowUp = .operations
            isCompactInspectorPresented = false
            return
        }
        isShowingOperations = true
    }

    func presentBulkOrganizer() {
        guard !selectedImageIDs.isEmpty else { return }
        if isCompactInspectorPresented {
            compactInspectorFollowUp = .organizeSelection
            isCompactInspectorPresented = false
            return
        }
        bulkImageMetadataResult = nil
        isShowingBulkOrganizer = true
    }

    func toggleRightPanel() {
        if destination == .network {
            guard inspectorFitsCurrentWindow else { return }
            isNetworkDetailsPresented.toggle()
        } else {
            guard inspectorContentAvailable else { return }
            if isCompactInspectorPresented {
                isCompactInspectorPresented = false
            } else if inspectorFitsCurrentWindow {
                isInspectorPresented.toggle()
            } else {
                presentInspector()
            }
        }
    }
    var readyImageCount: Int { snapshot.images.filter { $0.readiness == .ready }.count }

    func imagePreparationState(for imageID: UUID) -> StudioImagePreparationState {
        if operations.isActive(.imagePreparation(imageID)) { return .running }
        let result = imagePreparationResults[imageID] ?? .idle
        return result == .ready && !hasCurrentPreparationStatus ? .awaitingRefresh : result
    }

    private var hasCurrentPreparationStatus: Bool {
        guard case .active = serviceObservationState else { return false }
        return hasCurrentConnectionEvidence
    }

    func imagePreparationOperationLabel(for imageID: UUID) -> String? {
        operations.active[.imagePreparation(imageID)]?.label
    }

    func managedWindowsRecheckProgress(for imageID: UUID) -> ImportProgress? {
        managedWindowsReinspectionProgress[imageID]
    }

    func isCancellingManagedWindowsRecheck(_ imageID: UUID) -> Bool {
        managedWindowsReinspectionProgress[imageID] != nil
            && imagePreparationTasks[imageID]?.isCancelled == true
    }

    func managedWindowsRecheckAvailability(for imageID: UUID) -> StudioControlAvailability {
        guard !isPresentingCachedCatalog else { return .disabled(cachedCatalogHelp) }
        guard service.supportsManagedWindowsReinspection else {
            return .disabled("Open the current installed IPXease application to recheck this ISO.")
        }
        guard let image = snapshot.images.first(where: { $0.id == imageID }),
              StudioImagePreparationPresentation.offersWindowsRecheck(for: image) else {
            return .disabled("Choose a managed Windows ISO that needs preparation or updated Setup information.")
        }
        guard snapshot.phase == .offline else {
            return .disabled("Stop the server before rechecking its Windows ISO.")
        }
        guard activeOperations.isEmpty, canBeginPrivilegedOperation else {
            return .disabled("Wait for the current operation to finish before rechecking this ISO.")
        }
        guard hasPrivilegedServiceAuthority else {
            return .disabled("Reconnect the helper before rechecking this ISO.")
        }
        return .enabled(image.readiness == .ready
            ? "Refresh the existing ISO's Windows Setup information. Its prepared boot files and saved profile links are retained."
            : "Verify the existing ISO and prepare its Windows boot files. The ISO and saved profile links are retained.")
    }

    func reinspectManagedWindowsImage(_ imageID: UUID) {
        let availability = managedWindowsRecheckAvailability(for: imageID)
        guard availability.isEnabled,
              let image = snapshot.images.first(where: { $0.id == imageID }) else {
            presentedError = availability.help
            return
        }
        let key = StudioOperationKey.imagePreparation(imageID)
        let label = image.readiness == .ready
            ? "Refreshing Windows Setup information…"
            : "Rechecking Windows ISO and preparing boot files…"
        guard let operationID = beginOperation(key, label: label) else { return }
        imagePreparationResults[imageID] = nil
        pendingWindowsSetupRefreshes[imageID] = image.readiness == .ready ? (image.checksum, image.sizeBytes) : nil
        managedWindowsReinspectionProgress[imageID] = .init(phase: .validating, totalBytes: image.sizeBytes)
        imagePreparationTasks[imageID] = Task { @MainActor [self] in
            var outcome: StudioOperationOutcome = .succeeded
            defer {
                imagePreparationTasks[imageID] = nil
                managedWindowsReinspectionProgress[imageID] = nil
                finishOperation(key, id: operationID, outcome: outcome)
            }
            do {
                try Task.checkCancellation()
                try await refreshPrivilegedAuthorityBeforeMutation(action: "recheck this Windows ISO")
                let locations = try await service.listImageLocations(for: imageID)
                try Task.checkCancellation()
                guard locations.canonicalImageID == imageID,
                      locations.locations.contains(where: { $0.isPrimary && $0.hasManagedCopy }),
                      snapshot.images.contains(where: {
                          $0.id == imageID && $0.checksum == image.checksum && $0.sizeBytes == image.sizeBytes
                      }) else {
                    throw ServiceError.invalidConfiguration("The ISO's managed location or identity changed. Refresh Image Library before rechecking it.")
                }
                let response = try await service.reinspectManagedWindowsImage(
                    imageID: imageID,
                    expectedCatalogRevision: locations.revision,
                    progress: { [weak self] progress in
                        await self?.recordManagedWindowsReinspectionProgress(progress, imageID: imageID, operationID: operationID)
                    }
                )
                _ = applySnapshot(response)
                guard let refreshed = snapshot.images.first(where: { $0.id == imageID }),
                      refreshed.checksum == image.checksum, refreshed.sizeBytes == image.sizeBytes else {
                    throw ServiceError.invalidConfiguration("The service did not confirm this ISO's original identity after rechecking it.")
                }
                if image.readiness == .ready, refreshed.readiness == .ready {
                    guard hasCurrentWindowsSetupVersion(for: refreshed) else {
                        throw ServiceError.invalidConfiguration(
                            "The current image record does not confirm the updated Windows Setup version. Refresh Image Library before retrying."
                        )
                    }
                    pendingWindowsSetupRefreshes[imageID] = nil
                }
                imagePreparationResults[imageID] = preparationResultState(for: refreshed)
            } catch is CancellationError {
                outcome = .cancelled
                imagePreparationResults[imageID] = .cancelled
            } catch {
                if Task.isCancelled {
                    outcome = .cancelled
                    imagePreparationResults[imageID] = .cancelled
                } else {
                    let detail = mapServiceError(error, action: "recheck this Windows ISO")
                    outcome = .failed(detail)
                    imagePreparationResults[imageID] = .failed(detail)
                    presentedError = detail
                }
            }
        }
    }

    func windowsSetupSource(for imageID: UUID) -> StudioWindowsSetupSelection.Source? {
        guard hasCurrentConnectionEvidence,
              let image = snapshot.images.first(where: { $0.id == imageID }),
              image.family == .windows, !image.isReferencedOnly, image.readiness == .ready else { return nil }
        return .init(
            imageID: image.id, checksum: image.checksum, byteCount: image.sizeBytes, metadata: image.metadata
        )
    }

    private func hasCurrentWindowsSetupVersion(for image: StudioBootImage) -> Bool {
        // Refresh confirms the inspected version, even when Setup predates driver delivery.
        guard hasCurrentConnectionEvidence, image.family == .windows, !image.isReferencedOnly,
              let version = image.metadata["windows.bootBuild"], let build = UInt32(version) else { return false }
        return build >= 10_240
    }

    private func recordManagedWindowsReinspectionProgress(
        _ progress: ImportProgress, imageID: UUID, operationID: UUID
    ) {
        guard operations.active[.imagePreparation(imageID)]?.id == operationID else { return }
        managedWindowsReinspectionProgress[imageID] = progress
    }

    func imagePreparationCandidate(for imageID: UUID) -> StudioImagePreparationCandidate? {
        guard imagePreparationResults[imageID] != .awaitingRefresh,
              let image = snapshot.images.first(where: { $0.id == imageID }),
              image.readiness == .actionRequired,
              !librarySourcesAreStale else { return nil }

        let locationState = imageLocationState(for: imageID)
        guard locationState.freshness == .current,
              locationState.failure == nil,
              let listing = locationState.value,
              listing.canonicalImageID == imageID,
              (1..<UInt64(Int64.max)).contains(listing.revision),
              let primary = listing.locations.first(where: \.isPrimary),
              primary.ownership == .referenced,
              primary.availability == .available,
              !listing.locations.contains(where: \.hasManagedCopy) else { return nil }

        var eligibleSourcesByID: [UUID: StudioLibrarySource] = [:]
        for source in librarySources where source.isEnabled
            && source.isHealthy
            && !source.bookmarkIsStale
            && (1..<UInt64(Int64.max)).contains(source.revision) {
            eligibleSourcesByID[source.id] = source
        }
        let normalizedImageDigest = image.checksum.lowercased()
        var matchingObservation: StudioDiscoveredLibraryImage?
        for observation in discoveredLibraryImages {
            guard eligibleSourcesByID[observation.sourceID] != nil,
                  observation.availability == .available,
                  observation.filename.lowercased().hasSuffix(".iso"),
                  observation.byteCount == image.sizeBytes,
                  let identity = observation.identity,
                  identity.state == .attached,
                  identity.canonicalImageID == imageID,
                  identity.imageLocationID == primary.id,
                  identity.verifiedByteCount == observation.byteCount,
                  let contentSHA256 = identity.contentSHA256,
                  contentSHA256.lowercased() == normalizedImageDigest,
                  identity.observationFingerprintSHA256.count == 64,
                  identity.observationFingerprintSHA256 == observation.observationFingerprintSHA256,
                  contentSHA256.count == 64,
                  (try? identity.validateForPersistence()) != nil else { continue }
            if let current = matchingObservation {
                let currentVerifiedAt = current.identity?.verifiedAt ?? .distantPast
                let candidateVerifiedAt = identity.verifiedAt
                guard candidateVerifiedAt > currentVerifiedAt
                    || (candidateVerifiedAt == currentVerifiedAt
                        && observation.id.uuidString > current.id.uuidString) else { continue }
            }
            matchingObservation = observation
        }
        guard let matchingObservation,
              let source = eligibleSourcesByID[matchingObservation.sourceID] else { return nil }

        return StudioImagePreparationCandidate(
            imageID: imageID,
            referencedLocationID: primary.id,
            sourceID: source.id,
            observationID: matchingObservation.id,
            filename: matchingObservation.filename,
            sourceName: source.name,
            sourceRevision: source.revision,
            sourceBookmarkSHA256: source.bookmarkSHA256,
            observationFingerprintSHA256: matchingObservation.observationFingerprintSHA256,
            contentSHA256: normalizedImageDigest,
            byteCount: matchingObservation.byteCount,
            expectedCatalogRevision: listing.revision
        )
    }

    func canPrepareReferencedImage(_ imageID: UUID) -> Bool {
        imagePreparationCandidate(for: imageID) != nil
            && canStartReferencedImagePreparation
    }

    var canStartReferencedImagePreparation: Bool {
        hasCurrentPreparationStatus
            && canBeginPrivilegedOperation
            && hasPrivilegedServiceAuthority
            && !isImporting
            && !isLibrarySourceDomainBusy
    }

    func imagePreparationHelp(candidateIsAvailable: Bool) -> String {
        guard hasCurrentPreparationStatus else {
            return "Refresh service status before preparing this image."
        }
        guard candidateIsAvailable else {
            return "Refresh Image Locations and ISO Folders to confirm an available exact referenced ISO."
        }
        if isPreparingReferencedImage {
            return "Wait for the current referenced-source verification to finish."
        }
        if isImporting {
            return "Wait for the current image import to finish."
        }
        if isLibrarySourceDomainBusy {
            return "Wait for the current ISO Folder operation to finish."
        }
        if !canBeginPrivilegedOperation || !hasPrivilegedServiceAuthority {
            return imageLocationManagementHelp
        }
        return "Verify the ISO in place. IPXease leaves the original untouched and creates only temporary PXE files."
    }

    func imagePreparationHelp(for imageID: UUID) -> String {
        imagePreparationHelp(candidateIsAvailable: imagePreparationCandidate(for: imageID) != nil)
    }

    func isImageRemovalRunning(_ imageID: UUID) -> Bool {
        operations.isActive(.imageRemoval(imageID))
    }

    func isImageLocationOperationRunning(_ imageID: UUID) -> Bool {
        operations.isActive(.imageLocation(imageID))
    }

    func imageLocationOperationLabel(for imageID: UUID) -> String? {
        operations.active[.imageLocation(imageID)]?.label
    }

    func canDeleteManagedCopy(_ location: PXECore.ImageLocationDisclosure) -> Bool {
        location.ownership == .managed
            && location.availability == .available
            && !location.isPrimary
    }

    func imageLocationState(
        for imageID: UUID
    ) -> StudioLoadableState<PXECore.ImageLocationDisclosureListing?> {
        imageLocationStates[imageID] ?? StudioLoadableState(value: nil)
    }

    func isDownloadOperationRunning(_ targetID: String) -> Bool {
        operations.isActive(.download(targetID)) || isDownloadDomainBusy
    }

    func isRecipePackOperationRunning(_ targetID: String) -> Bool {
        operations.isActive(.recipePack(targetID)) || isRecipePackDomainBusy
    }

    func isLibrarySourceOperationRunning(_ sourceID: UUID) -> Bool {
        operations.isActive(.librarySource(sourceID)) || isLibrarySourceDomainBusy
    }

    func isLibrarySourceTargetRunning(_ sourceID: UUID) -> Bool {
        operations.isActive(.librarySource(sourceID))
    }

    func librarySourceOperationLabel(for sourceID: UUID) -> String? {
        operations.active[.librarySource(sourceID)]?.label
    }

    func isProfileOperationRunning(_ profileID: UUID) -> Bool {
        operations.isActive(.profile(profileID))
    }

    @discardableResult
    func applySnapshot(_ candidate: StudioSnapshot) -> Bool {
        applySnapshot(candidate, completingPreflight: false)
    }

    private func applySnapshot(_ candidate: StudioSnapshot, completingPreflight: Bool) -> Bool {
        guard snapshotIsNewer(candidate) else {
            return false
        }

        // A new service can return valid current rows, but it cannot
        // inherit preflight approval from a different known instance.
        if let previous = snapshot.serviceInstanceID, previous != candidate.serviceInstanceID {
            invalidateConfigurationDiagnostics()
            runningCaptureEvidence = nil
        }
        rememberRetiredServiceInstanceIfNeeded(replacedBy: candidate)
        let hadImageSelection = !selectedImageIDs.isEmpty
        let hadSessionSelection = selectedSessionID != nil
        let hadProfileSelection = selectedProfileID != nil
        // Ordinary refreshes can replay a previously passed router report.
        // Only an accepted preflight or a configuration change retires our failure.
        let failure = snapshot.diagnostics.first { $0.id == Self.diagnosticRunFailureID }
        snapshot = candidate
        let currentCatalog = hasCurrentConnectionEvidence
        if currentCatalog {
            if candidate.phase == .offline { runningCaptureEvidence = nil }
            // First-frame rows intentionally omit settings. Wait for a
            // current replacement before saving, editing or validating them.
            if isPresentingCachedCatalog { isPresentingCachedCatalog = false }
        }
        if !completingPreflight, var failure {
            failure.status = .failed
            snapshot.diagnostics.removeAll { $0.id == Self.diagnosticRunFailureID }
            snapshot.diagnostics.append(failure)
        }
        if candidate.connectionState == .available {
            serviceObservationNotice = nil
        }
        var imagesByID: [UUID: StudioBootImage] = [:]
        for image in candidate.images { imagesByID[image.id] = image }
        reconcileImagePreparationResults(imagesByID: imagesByID, refreshedStatus: true)

        let visibleImageIDs = Set(imagesByID.keys)
        selectedImageIDs.formIntersection(visibleImageIDs)
        imageLocationStates = imageLocationStates.filter { visibleImageIDs.contains($0.key) }
        if let imageLocationManagerImageID,
           !visibleImageIDs.contains(imageLocationManagerImageID) {
            self.imageLocationManagerImageID = nil
        }
        if hadImageSelection, selectedImageIDs.isEmpty, let firstImageID = candidate.images.first?.id {
            selectedImageIDs = [firstImageID]
        }

        if let selectedSessionID,
           !candidate.sessions.contains(where: { $0.id == selectedSessionID }) {
            self.selectedSessionID = hadSessionSelection ? candidate.sessions.first?.id : nil
        }
        if let selectedProfileID,
           !candidate.profiles.contains(where: { $0.id == selectedProfileID }) {
            self.selectedProfileID = hadProfileSelection ? candidate.profiles.first?.id : nil
        }
        if let pending = imageRemovalPreparation, !visibleImageIDs.contains(pending.imageID) {
            imageRemovalPreparation = nil
        }
        if let pending = managedCopyRemovalPreparation, !visibleImageIDs.contains(pending.imageID) {
            managedCopyRemovalPreparation = nil
        }
        if let imageID = imageRemovalPreflight?.imageID, !visibleImageIDs.contains(imageID) {
            imageRemovalPreflight = nil
        }
        if let imageID = managedCopyRemovalConfirmation?.imageID,
           !visibleImageIDs.contains(imageID) {
            managedCopyRemovalConfirmation = nil
        }
        windowsSMBProfileTokens.reconcile(
            profiles: candidate.profiles,
            images: candidate.images
        )
        if currentCatalog, let catalogPresentationCache {
            let images = candidate.images
            let profiles = candidate.profiles
            let generatedAt = candidate.generatedAt
            Task {
                await catalogPresentationCache.save(
                    images: images,
                    profiles: profiles,
                    at: generatedAt
                )
            }
        }
        return true
    }

    private func reconcileImagePreparationResults(
        imagesByID: [UUID: StudioBootImage],
        refreshedStatus: Bool = false
    ) {
        guard hasCurrentPreparationStatus else { return }
        for imageID in Array(imagePreparationResults.keys) {
            guard let priorState = imagePreparationResults[imageID] else { continue }
            // A location listing alone cannot settle a pending check. A
            // current heartbeat can confirm it while the command is active.
            if priorState == .awaitingRefresh {
                guard refreshedStatus else { continue }
            } else if operations.isActive(.imagePreparation(imageID)) {
                continue
            }
            guard let image = imagesByID[imageID] else {
                imagePreparationResults[imageID] = nil
                pendingWindowsSetupRefreshes[imageID] = nil
                continue
            }
            if priorState == .awaitingRefresh {
                imagePreparationResults[imageID] = preparationResultState(for: image)
                continue
            }
            let managedCopyIsVisible = imageLocationState(for: imageID).value?
                .locations.contains(where: \.hasManagedCopy) == true
            if image.readiness == .ready {
                // A pre-existing Ready row can reappear on an unrelated refresh.
                if let expected = pendingWindowsSetupRefreshes[imageID] {
                    guard image.checksum == expected.checksum, image.sizeBytes == expected.size,
                          hasCurrentWindowsSetupVersion(for: image) else { continue }
                    pendingWindowsSetupRefreshes[imageID] = nil
                }
                imagePreparationResults[imageID] = .ready
            } else if priorState == .ready || managedCopyIsVisible {
                imagePreparationResults[imageID] = preparationResultState(for: image)
            }
        }
    }

    private func snapshotIsNewer(_ candidate: StudioSnapshot) -> Bool {
        switch (snapshot.serviceInstanceID, candidate.serviceInstanceID) {
        case (let current?, let incoming?) where current != incoming:
            guard !retiredServiceInstanceIDs.contains(incoming) else { return false }
        case (_?, nil):
            return false
        case (nil, let incoming?) where retiredServiceInstanceIDs.contains(incoming):
            return false
        default:
            if candidate.revision != snapshot.revision {
                return candidate.revision > snapshot.revision
            }
        }
        return StudioEvidenceTime.canReplace(
            snapshot.generatedAt, with: candidate.generatedAt,
            at: currentDate(), lifetime: candidate.staleAfter
        )
    }

    private func rememberRetiredServiceInstanceIfNeeded(replacedBy candidate: StudioSnapshot) {
        guard let current = snapshot.serviceInstanceID,
              current != candidate.serviceInstanceID else { return }
        retiredServiceInstanceIDs.removeAll { $0 == current }
        retiredServiceInstanceIDs.append(current)
        if retiredServiceInstanceIDs.count > Self.maximumRetiredServiceInstances {
            retiredServiceInstanceIDs.removeFirst(
                retiredServiceInstanceIDs.count - Self.maximumRetiredServiceInstances
            )
        }
    }

    var sortedDiscoveredLibraryImages: [StudioDiscoveredLibraryImage] {
        discoveredLibraryImages.sorted { lhs, rhs in
            lhs.sourceName.localizedCaseInsensitiveCompare(rhs.sourceName) == .orderedAscending
                || (lhs.sourceName == rhs.sourceName && lhs.discoveredAt > rhs.discoveredAt)
        }
    }

    /// Missing observations remain persisted as audit/reverification metadata,
    /// but a successful scan should make removed files disappear from the
    /// folder's working list. A later scan that sees the file restores it.
    var visibleDiscoveredLibraryImages: [StudioDiscoveredLibraryImage] {
        sortedDiscoveredLibraryImages.filter { $0.availability != .missing }
    }
    var canRunManualScan: Bool {
        canManageLibrarySources && folderObservationService != nil
    }
    var canManageLibrarySources: Bool {
        canBeginPrivilegedOperation
            && !isLibrarySourceDomainBusy
            && hasPrivilegedServiceAuthority
    }
    var librarySourceManagementHelp: String {
        if isMaintainingHelper { return "Wait for privileged-helper maintenance to finish." }
        if updateState.holdsLifecycleMaintenance { return "Finish or dismiss the current software update first." }
        if isLibrarySourceDomainBusy { return "Wait for the current source-folder operation to finish." }
        if !usesPrivilegedService { return "Add a folder to discover ISO files without serving them." }
        if helperStatus != .enabled { return "Register and approve the privileged helper to manage source folders." }
        if !hasCurrentConnectionEvidence { return "Reconnect the privileged helper to manage source folders." }
        if !hasManagementOwner { return "Claim the management owner in Security settings to manage source folders." }
        return "Add a folder to discover ISO files; verify an exact file before linking it to matching canonical media."
    }
    var canManageImageLocations: Bool {
        !isPresentingCachedCatalog && canBeginPrivilegedOperation
            && hasPrivilegedServiceAuthority
    }
    var imageLocationManagementHelp: String {
        if isPresentingCachedCatalog { return cachedCatalogHelp }
        if isMaintainingHelper { return "Wait for privileged-helper maintenance to finish." }
        if updateState.holdsLifecycleMaintenance { return "Finish or dismiss the current software update first." }
        if !usesPrivilegedService { return "Review and manage the selected image's recorded storage locations." }
        if helperStatus != .enabled { return "Register and approve the privileged helper to manage image locations." }
        if !hasCurrentConnectionEvidence { return "Reconnect the privileged helper to manage image locations." }
        if !hasManagementOwner { return "Claim the management owner in Security settings to manage image locations." }
        return "Review managed copies and verified user-owned ISO references."
    }
    var canSelectPrimaryImageLocation: Bool {
        canManageImageLocations && snapshot.phase == .offline && activeWorkCount == 0
    }
    var primaryImageLocationHelp: String {
        if !canManageImageLocations { return imageLocationManagementHelp }
        if snapshot.phase != .offline || activeWorkCount != 0 {
            return "Stop PXE services and wait for active work before changing the managed primary copy."
        }
        return "Use this managed ISO copy as the compatibility primary."
    }
    var canManageDownloads: Bool {
        canBeginPrivilegedOperation && !isDownloadDomainBusy && hasPrivilegedServiceAuthority
    }
    var canManageRecipePacks: Bool {
        canBeginPrivilegedOperation && !isRecipePackDomainBusy && hasPrivilegedServiceAuthority
    }
    var recipePackManagementHelp: String {
        if isRecipePackDomainBusy { return "Wait for the current recipe-pack operation to finish." }
        if isPreparingReferencedImage { return "Wait for the current image preparation to finish." }
        if isMaintainingHelper { return "Wait for privileged-helper maintenance to finish." }
        if updateState.holdsLifecycleMaintenance { return "Finish or dismiss the current software update first." }
        if !usesPrivilegedService { return "Verify and mutate the installed recipe-pack catalog." }
        if helperStatus != .enabled { return "Register and approve the privileged helper before changing recipe packs." }
        if !hasCurrentConnectionEvidence { return "Reconnect the privileged helper before changing recipe packs." }
        if !hasManagementOwner { return "Claim the management owner in Security settings before changing recipe packs." }
        return "Verify and mutate the installed recipe-pack catalog through the privileged helper."
    }
    var downloadManagementHelp: String {
        if isDownloadDomainBusy { return "Wait for the current download operation to finish." }
        if isPreparingReferencedImage { return "Wait for the current image preparation to finish." }
        if isMaintainingHelper { return "Wait for privileged-helper maintenance to finish." }
        if updateState.holdsLifecycleMaintenance { return "Finish or dismiss the current software update first." }
        if !usesPrivilegedService { return "Queue a verified download." }
        if helperStatus != .enabled { return "Register and approve the privileged helper to manage downloads." }
        if !hasCurrentConnectionEvidence { return "Reconnect the privileged helper to manage downloads." }
        if !hasManagementOwner { return "Claim the management owner in Security settings to manage downloads." }
        return "Queue a verified download from a configured provider."
    }
    private var hasCurrentConnectionEvidence: Bool {
        guard snapshot.connectionState == .available else { return false }
        return StudioEvidenceTime.isCurrent(snapshot.generatedAt, at: currentDate(), lifetime: snapshot.staleAfter)
    }
    /// Silent warmup window for the launch race: while the connection has
    /// never been evidenced — no successful heartbeat/refresh yet and no
    /// availability evidence at loop start — observation failures within
    /// ~15 s of `startHeartbeatLoop()` are tolerated without counting them,
    /// marking the connection stale/unavailable, or surfacing the
    /// interruption banner. The daemon connection/lease settles seconds
    /// after launch; the first successful observation ends the grace.
    private var isWithinHeartbeatWarmupGrace: Bool {
        guard !heartbeatConnectionEstablishedOnce else { return false }
        guard let startedAt = heartbeatLoopStartedAt else { return false }
        return StudioEvidenceTime.isCurrent(startedAt, at: currentDate(), lifetime: Self.heartbeatWarmupGrace)
    }
    private var hasPrivilegedServiceAuthority: Bool {
        !usesPrivilegedService || (
            helperStatus == .enabled
                && hasCurrentConnectionEvidence
                && hasManagementOwner
        )
    }
    private var hasPrivilegedRunnerAuthority: Bool {
        guard usesPrivilegedRunner else { return true }
        guard helperStatus == .enabled, hasCurrentConnectionEvidence else { return false }
        let requiredKinds: Set<StudioServiceKind> = [.proxyDHCP, .tftp]
        let runnerServices = snapshot.services.filter { requiredKinds.contains($0.kind) }
        guard runnerServices.count == requiredKinds.count,
              Set(runnerServices.map(\.kind)) == requiredKinds else { return false }
        // The local snapshot can outlive either component observation.
        let now = currentDate()
        return runnerServices.allSatisfy { component in
            guard component.observationAvailability == .available,
                  let observedAt = component.observedAt,
                  StudioEvidenceTime.isCurrent(observedAt, at: now, lifetime: snapshot.staleAfter) else {
                return false
            }
            return snapshot.phase != .offline || (
                component.lifecycle == .stopped && component.processIdentifier == nil
                    && component.bindEndpoints.isEmpty
            )
        }
    }
    var canImportImage: Bool {
        canBeginPrivilegedOperation
            && !isImporting
            && hasPrivilegedServiceAuthority
    }
    // Definitions use their own taxonomy snapshot. Assigning them to
    // selected images also requires the current image catalog.
    var canManageLibraryTaxonomy: Bool {
        canBeginPrivilegedOperation && hasPrivilegedServiceAuthority
    }
    var canManageImages: Bool {
        !isPresentingCachedCatalog && canManageLibraryTaxonomy
    }
    var imageManagementHelp: String {
        isPresentingCachedCatalog ? cachedCatalogHelp : libraryTaxonomyManagementHelp
    }
    var libraryTaxonomyManagementHelp: String {
        if isPreparingReferencedImage { return "Wait for the current image preparation to finish." }
        if isMaintainingHelper { return "Wait for privileged-helper maintenance to finish." }
        if updateState.holdsLifecycleMaintenance { return "Finish or dismiss the current software update first." }
        if !usesPrivilegedService { return "Review and mutate the selected image catalog record." }
        if helperStatus != .enabled { return "Register and approve the privileged helper before changing images." }
        if !hasCurrentConnectionEvidence { return "Reconnect the privileged helper before changing images." }
        if !hasManagementOwner { return "Claim the management owner in Security settings before changing images." }
        return "Review and mutate the selected image catalog record through the privileged helper."
    }
    var canRunDiagnostics: Bool {
        diagnosticsLifecycleBlockReason == nil
            && canBeginPrivilegedOperation
            && !isDiagnosticsRunning
            && hasPrivilegedServiceAuthority
    }
    var testBootLaunchAvailability: StudioControlAvailability {
        testBootReadiness(for: nil)
    }
    func testBootLaunchAvailability(for firmware: PXECore.FirmwareMode) -> StudioControlAvailability {
        testBootReadiness(for: firmware)
    }
    private func testBootReadiness(
        for firmware: PXECore.FirmwareMode?,
        admittedOperationID: UUID? = nil
    ) -> StudioControlAvailability {
        // A queued launch can finish before its separate Stop request returns.
        if isStoppingTestClient { return testBootStopAvailability }
        if !clientOnlyTestBootLauncherAvailable && isRefreshingLocalTestBootCapabilities {
            return .disabled("Checking the local Test Boot provider…")
        }
        let availableFirmware = clientOnlyTestBootLauncherAvailable
            ? Set(PXECore.FirmwareMode.allCases)
            : (localTestBootCapabilities?.availableFirmware ?? [])
        if availableFirmware.isEmpty {
            return .disabled("Set up and review installed QEMU and firmware with Set Up Provider, then refresh availability.")
        }
        if testClientStatus?.cleanupDetail != nil { return .disabled("Finish the retained local-client cleanup before launching another. Use Stop Test Client to retry.") }
        if testClientStatus?.running == true { return .disabled("Stop the current local test client before launching another.") }
        if let operation = operations.active[.testClient], operation.id != admittedOperationID {
            return .disabled(operation.label)
        }
        if let operation = activeOperations.first(where: { $0.id != admittedOperationID }) {
            return .disabled("Wait for \(operation.label.lowercased()) to finish before launching a test client.")
        }
        if !canBeginPrivilegedOperation {
            return .disabled("Wait for privileged maintenance or image preparation to finish.")
        }
        if !hasPrivilegedRunnerAuthority {
            return .disabled("Register or reconnect the privileged data-plane runner before launching a test client.")
        }
        if !hasPrivilegedServiceAuthority {
            return .disabled("Reconnect the privileged helper and refresh management-owner authority before launching a test client.")
        }
        if interfaceName.isEmpty || serverAddress.isEmpty {
            return .disabled("Select an active switch-facing wired IPv4 interface before launching a test client.")
        }
        if preflightState != .passed {
            return .disabled("Run and pass current preflight diagnostics before launching a test client.")
        }
        if !isConfirmedOnline {
            return .disabled("Start PXE services explicitly before configuring Test Boot. Test Boot never starts or republishes services.")
        }
        guard snapshot.selectedInterface == interfaceName, snapshot.serverAddress == serverAddress else {
            return .disabled("The selected interface or address differs from the running service. Refresh service status and review the network selection.")
        }
        let menu = presentedBootMenu
        if menu.currentPublication == nil, snapshot.activeBootMenu != nil {
            return .disabled("Refresh service status to confirm the current menu before launching a test client.")
        }
        guard let publication = menu.currentPublication,
              publication.state == .active,
              let generationID = publication.generationID else {
            return .disabled("Publish an immutable Active boot generation before launching a test client.")
        }
        // HTTP reports the generation served by the coordinator. The
        // privileged runner's DHCP and TFTP rows do not carry a generation.
        let httpRows = snapshot.services.filter { $0.kind == .http }
        guard publication.catalogRevision != nil,
              httpRows.count == 1, let http = httpRows.first, http.isHealthy,
              http.lastError?.isEmpty != false, let observedAt = http.observedAt,
              StudioEvidenceTime.isCurrent(observedAt, at: currentDate(), lifetime: snapshot.staleAfter),
              http.activeGeneration?.lowercased() == generationID.uuidString.lowercased() else {
            return .disabled("Refresh service status to confirm the HTTP service and catalog revision for this Active generation.")
        }
        switch publication.desiredMatchesActive {
        case .some(true):
            break
        case .some(false):
            return .disabled("The desired catalog differs from Active. Republish explicitly before launching a test client.")
        case .none:
            return .disabled("The helper did not report whether the desired catalog matches Active. Refresh helper state or republish explicitly before launching a test client.")
        }
        if publication.entries.isEmpty {
            return .disabled("The immutable Active generation has no boot entries for a test client.")
        }
        if let firmware {
            guard availableFirmware.contains(firmware) else {
                return .disabled(localTestBootCapabilities?.reasonsByFirmware[firmware] ?? "Register a reviewed provider for this firmware.")
            }
            guard publication.entries.contains(where: { $0.allowedFirmware.contains(firmware) }) else {
                let firmwareName = firmware == .uefiX64 ? "UEFI" : "Legacy BIOS"
                return .disabled("The immutable Active generation has no \(firmwareName) entry.")
            }
        } else if publication.entries.allSatisfy({ availableFirmware.isDisjoint(with: $0.allowedFirmware) }) {
            return .disabled("No Active entry supports the available local firmware. Review the provider or publish a compatible entry.")
        }
        return .enabled("Configure a local QEMU client against the already-running immutable Active generation. This does not start services and is not physical-client or Secure Boot proof.")
    }
    var testBootStopAvailability: StudioControlAvailability {
        if isStoppingTestClient { return .disabled("Stopping the local test client and confirming cleanup…") }
        if testClientLaunchTask != nil { return .enabled("Cancel launch and wait for the owned client and network cleanup.") }
        if isTestClientOperationRunning {
            return .disabled(operations.active[.testClient]?.label
                ?? "Wait for the current test-client operation to finish.")
        }
        guard testClientStatus?.running == true || testClientStatus?.cleanupDetail != nil else {
            return .disabled("No owned local test client is running.")
        }
        return .enabled("Stop the app-owned QEMU client and its network bridge, retaining bounded evidence.")
    }
    var activeWorkCount: Int? {
        guard let authoritative = snapshot.authoritativeActiveWorkCount else { return nil }
        return max(authoritative, snapshot.activeSessionCount ?? 0)
            + (isImporting ? 1 : 0)
            + (isPreparingReferencedImage ? 1 : 0)
    }
    var activeWorkMayExist: Bool {
        if let activeWorkCount { return activeWorkCount > 0 }
        return snapshot.phase != .offline || isImporting || isPreparingReferencedImage
    }
    func serverStopConfirmation(quitting: Bool) -> String {
        let impact = activeWorkMayExist
            ? "Stopping the server can interrupt active clients and Windows installations."
            : "A client may still be booting. Stopping the server can interrupt it."
        let cleanup = quitting
            ? "IPXease requests cleanup before quitting. If you quit without confirmation, reopen IPXease and check services and temporary shares."
            : "Wait for confirmation that services have stopped and temporary shares are closed."
        return "\(impact) \(cleanup)"
    }
    var canCompleteNetworkOnboarding: Bool {
        guard !interfaceName.isEmpty, !serverAddress.isEmpty else { return false }
        guard usesPrivilegedService else { return true }
        guard helperStatus == .enabled,
              diagnosticsConfigurationFingerprint == currentConfiguration.fingerprint,
              !snapshot.diagnostics.contains(where: { $0.status == .failed }) else { return false }
        return snapshot.diagnostics.contains {
            Self.normalizedDiagnosticID($0.id) == Self.routerDHCPDiagnosticID && $0.status == .passed
        }
    }

    var preflightState: StudioPreflightState {
        if snapshot.connectionState == .available, !hasCurrentConnectionEvidence {
            return .stale
        }
        switch snapshot.connectionState {
        case .unavailable:
            return .unavailable
        case .stale:
            return .stale
        case .available:
            break
        }
        if isDiagnosticsRunning || snapshot.diagnostics.contains(where: { $0.status == .running }) {
            return .running
        }
        guard let diagnosticsConfigurationFingerprint else {
            return .notRun
        }
        guard diagnosticsConfigurationFingerprint == currentConfiguration.fingerprint else {
            return .stale
        }
        // Only blocking findings gate Start. Advisory findings (the engine's
        // own non-blocking tier - e.g. a router that omits its DHCP server
        // identifier, or a firewall state that needs admin rights to read in
        // the in-process lane) stay visible in Diagnostics but never block
        // the data plane.
        if snapshot.diagnostics.contains(where: { $0.status == .failed }) {
            return .needsAttention
        }
        guard snapshot.diagnostics.contains(where: {
            Self.normalizedDiagnosticID($0.id) == Self.routerDHCPDiagnosticID
                && ($0.status == .passed || $0.status == .warning)
        }) else {
            return .notRun
        }
        return snapshot.diagnostics.isEmpty ? .notRun : .passed
    }

    func supportSummary(build: StudioBuildInfo) -> String {
        StudioSupportSummary.text(
            build: build, server: shellStatus, preflight: preflightState,
            diagnostics: snapshot.diagnostics.map(\.status),
            activity: snapshot.activity.map(\.level)
        )
    }

    var helperStatusTitle: String {
        switch helperStatus {
        case .enabled: "Enabled"
        case .requiresApproval: "Approval required"
        case .notRegistered: "Not registered"
        case .notFound: "Unavailable"
        }
    }

    var helperLifecycleDescription: String {
        helperRegistration.supportsAppManagedLifecycle
            ? "Managed by IPXease"
            : "Managed by local installer"
    }

    var helperRegistrationIsInstallerManaged: Bool {
        !helperRegistration.supportsAppManagedLifecycle
    }

    var canRegisterHelper: Bool {
        helperRegistration.supportsAppManagedLifecycle
            && helperStatus == .notRegistered
            && !isMaintainingHelper
            && !updateState.holdsLifecycleMaintenance
    }
    var isMaintainingHelper: Bool {
        switch helperOperationState {
        case .registering, .repairing, .removing:
            true
        case .idle, .awaitingApproval, .failed:
            false
        }
    }
    var helperOperationTitle: String? {
        switch helperOperationState {
        case .idle:
            nil
        case .registering:
            "Registering helper…"
        case .awaitingApproval:
            "Approval required in System Settings"
        case .repairing:
            "Repairing helper registration…"
        case .removing:
            "Removing helper…"
        case .failed(let message):
            message
        }
    }
    private var canChangeHelperRegistration: Bool {
        helperRegistration.supportsAppManagedLifecycle
            && helperStatus == .enabled
            && canPerformIdleMaintenance
    }
    var canRepairHelper: Bool { canChangeHelperRegistration }
    var canUnregisterHelper: Bool { canChangeHelperRegistration }
    var updateConfiguration: StudioUpdateConfiguration { updater.configuration }
    private var canPerformIdleMaintenance: Bool {
        snapshot.phase == .offline
            && activeWorkCount == 0
            && !isImporting
            && !isPerformingCommand
            && !isMaintainingHelper
            && !updateState.holdsLifecycleMaintenance
    }
    var canBeginPrivilegedOperation: Bool {
        !isMaintainingHelper
            && !updateState.holdsLifecycleMaintenance
            && !isPreparingReferencedImage
    }
    var canPrepareForUpdate: Bool { canPerformIdleMaintenance }
    var canCheckForUpdates: Bool {
        updateConfiguration.isConfigured
            && canPrepareForUpdate
            && updater.canCheckForUpdates
            && !isAuthorizingUpdateCheck
    }
    var canRetryUpdateInstallation: Bool { updater.canRetryDeferredInstallation }
    var updateCheckHelp: String {
        if let issue = updateConfiguration.issue { return issue }
        if isAuthorizingUpdateCheck { return "IPXease is confirming that the privileged service is idle." }
        if updateState == .checking { return "IPXease is checking the configured appcast." }
        if !canPrepareForUpdate {
            return "Stop PXE services and wait for all active work before checking for updates."
        }
        return "Check the configured HTTPS appcast for a newer release with an Ed25519-signed archive."
    }

    func checkForUpdates() {
        let observation = serviceObservationState
        guard case .active = observation else { return }
        guard canCheckForUpdates else {
            presentedError = updateCheckHelp
            return
        }
        guard let operationID = beginOperation(
            .updateAuthorization,
            label: "Authorizing software update check…"
        ) else { return }
        let downloadGeneration = downloadAccessGeneration
        Task {
            do {
                guard observation == serviceObservationState else { throw CancellationError() }
                let authoritative = try await service.refreshSnapshot()
                guard observation == serviceObservationState else { throw CancellationError() }
                guard downloadsHaveUsableSnapshot || (!isRefreshingDownloads && revealingDownloadIDs.isEmpty) else {
                    throw StudioHelperMaintenanceError.activeDownloads
                }
                let downloadsBusy = await service.hasUnsettledHostedDownloads()
                guard observation == serviceObservationState,
                      applySnapshot(authoritative), hasCurrentConnectionEvidence else {
                    throw StudioHelperMaintenanceError.unconfirmedStatus
                }
                // A queue or control command can start and finish while either
                // read is suspended, leaving the transfer running in the host.
                guard !downloadsBusy, downloadGeneration == downloadAccessGeneration else {
                    throw StudioHelperMaintenanceError.activeDownloads
                }
                guard authoritative.phase == .offline,
                      activeWorkCount == 0,
                      !isImporting,
                      operations.active.keys.allSatisfy({ $0 == .updateAuthorization }),
                      !isMaintainingHelper else {
                    throw StudioHelperMaintenanceError.activeWork
                }
            } catch {
                guard observation == serviceObservationState else {
                    finishOperation(.updateAuthorization, id: operationID, outcome: .cancelled)
                    return
                }
                finishOperation(.updateAuthorization, id: operationID, outcome: .failed(error.localizedDescription))
                invalidateUpdateAdmission()
                presentedError = "IPXease could not safely begin an update check: \(error.localizedDescription)"
                return
            }
            // The updater may ask for admission synchronously. Complete our
            // own operation first so the idle check still rejects any other work.
            finishOperation(.updateAuthorization, id: operationID, outcome: .succeeded)
            updateAdmission = StudioUpdateAdmission(issuedAt: .now)
            updater.checkForUpdates()
        }
    }

    func retryUpdateInstallation() {
        guard updater.canRetryDeferredInstallation else { return }
        updater.retryDeferredInstallation()
    }

    func toggleServer() {
        let shouldStop = shouldOfferServerStop
        if !shouldStop { refreshNetworkInterfaces() }
        guard canToggleServer else { return }
        if shouldStop {
            let alert = NSAlert()
            alert.messageText = activeWorkMayExist ? "Stop active or unobserved PXE work?" : "Stop the PXE server?"
            alert.informativeText = serverStopConfirmation(quitting: false)
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Stop Server")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        let operationLabel = shouldStop ? "Stopping services…" : "Starting services…"
        guard let operationID = beginOperation(.server, label: operationLabel) else { return }
        let configuration = currentConfiguration
        let contextID = diagnosticsContextID
        let instanceID = snapshot.serviceInstanceID

        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(.server, id: operationID, outcome: outcome) }
            let observation = serviceObservationState
            let reply: Result<StudioSnapshot, any Error>
            do {
                if shouldStop {
                    if isQualificationCaptureRunning, let runningCaptureEvidence {
                        qualificationCaptureLog("operator-stop-requested", evidence: runningCaptureEvidence)
                    }
                    if case .active = observation { snapshot.phase = .stopping }
                    reply = .success(try await service.stop())
                } else {
                    // The main actor can accept an edit, sleep, or a new
                    // observation between the user's click and this task.
                    guard !Task.isCancelled, operations.active[.server]?.id == operationID,
                          contextID == diagnosticsContextID,
                          instanceID == nil || instanceID == snapshot.serviceInstanceID,
                          configuration == currentConfiguration, canStartServer else {
                        outcome = .cancelled
                        return
                    }
                    heartbeatFailureCount = 0
                    snapshot.phase = .starting
                    runningCaptureEvidence = nil
                    reply = .success(try await service.start(
                        configuration: configuration,
                        hostsProxyDHCPForUserAccount: nil
                    ))
                }
            } catch {
                reply = .failure(error)
            }

            // A dispatched command can finish after sleep or shutdown. Neither
            // its old snapshot nor its error describes the new observation.
            guard case .active = observation, observation == serviceObservationState else {
                outcome = .unconfirmed
                // Keep a current or pending wake observation. Only retry the read.
                if !hasCurrentConnectionEvidence && !isReconcilingSnapshot {
                    reconcileServiceState()
                }
                return
            }
            switch reply {
            case .success(let observed):
                applySnapshot(observed)
            case .failure(let error):
                outcome = .failed(error.localizedDescription)
                snapshot.markConnectionStale(at: Date())
                presentedError = error.localizedDescription
            }
        }
    }

    /// Handles the explicitly opt-in operator capture mode used by the
    /// bounded Q0/Q1 transaction launcher. Ordinary launches never enter this
    /// path, and the helper still performs owner authorization and exact
    /// Ready-image validation.
    func startQualificationCaptureIfRequested() {
        guard !didProcessQualificationCaptureArguments else { return }
        didProcessQualificationCaptureArguments = true
        guard let request = QualificationCaptureLaunchRequest.parse(
            arguments: launchArguments
        ) else { return }
        StudioQualificationEvidence.$current.withValue(.record) {
            _ = beginQualificationCapture(request, operatorInitiated: false)
        }
    }

    func physicalPCBootAvailability(profileID: UUID) -> StudioControlAvailability {
        guard snapshot.phase == .offline else {
            return .disabled("Stop the current server before starting one PC installation.")
        }
        guard activeOperations.isEmpty, canBeginPrivilegedOperation else {
            return .disabled("Wait for the current operation to finish before starting a PC installation.")
        }
        return currentPCProfileAvailability(profileID: profileID)
    }

    private func currentPCProfileAvailability(profileID: UUID) -> StudioControlAvailability {
        guard hasPrivilegedServiceAuthority, hasPrivilegedRunnerAuthority else {
            return .disabled("Reconnect the privileged helper and refresh its status before starting PXE.")
        }
        guard availableInterfaces.contains(where: { $0.name == interfaceName && $0.address == serverAddress }),
              (try? PXECore.IPv4Address(serverAddress)) != nil else {
            return .disabled("Select an active wired IPv4 interface in Network & Services.")
        }
        guard let profile = snapshot.profiles.first(where: { $0.id == profileID }),
              let image = snapshot.images.first(where: { $0.id == profile.imageID }),
              image.family.coreFamily == .windows else {
            return .disabled("Choose a Windows installation profile with its imported ISO.")
        }
        guard profile.isEnabled else { return .disabled("Enable this profile before trying it on a PC.") }
        guard profile.installMode == .manual else {
            return .disabled("Choose Manual installation so Windows Setup asks you to select the target disk.")
        }
        guard profile.windowsSMBMode == .authenticatedSession else {
            return .disabled("Choose Provider-managed authenticated SMB in this profile for its network installation source.")
        }
        if let reason = StudioProfileWorkflowPresentation.driverDeliveryBlockReason(
            image: image, sourceMode: profile.windowsSMBMode, customization: profile.customization
        ) { return .disabled(reason) }
        if let reason = StudioBootMenuPresentation.configurationUnavailableReason(
            for: profile, images: snapshot.images
        ) {
            return .disabled(reason)
        }
        guard image.readiness == .ready else { return .disabled(image.readinessDetail) }
        guard profile.allowedFirmware.contains(.uefiX64), image.supportedFirmware.contains(.uefiX64) else {
            return .disabled("This PC installation requires a prepared UEFI x64 image and profile.")
        }
        guard windowsSMBProfileTokens.isReady(for: profileID) else {
            return .disabled("Regenerate this profile's one-time SMB install token before starting another PC installation.")
        }
        return .enabled("Run preflight and offer only this attended profile to the selected PC for up to four hours.")
    }

    func physicalPCBootPresentation(profileID: UUID) -> StudioPhysicalPCBootPresentation {
        guard let profile = snapshot.profiles.first(where: { $0.id == profileID }),
              let image = snapshot.images.first(where: { $0.id == profile.imageID }),
              image.readiness == .ready else {
            return .init(title: "Prepare the installation ISO", detail: "Open Image Library and prepare this profile's ISO for PXE before starting a PC.", action: .prepareMedia)
        }
        if !profile.isEnabled {
            return .init(title: "Enable this profile", detail: "Your profile is saved. Enable it, then use Try on a PC to start its first network installation.", action: .enableProfile)
        }
        if profile.installMode != .manual || profile.windowsSMBMode != .authenticatedSession
            || !profile.allowedFirmware.contains(.uefiX64) || profile.customScript != nil {
            return .init(title: "Choose network installation settings", detail: "Select Manual installation, Provider-managed authenticated SMB and UEFI x64. Windows Setup will ask you to choose the target disk.", action: .editProfile)
        }
        if !availableInterfaces.contains(where: { $0.name == interfaceName && $0.address == serverAddress }) {
            return .init(title: "Select wired Ethernet", detail: "Choose the active wired interface in Network & Services. Connect the PC to the same network.", action: .selectNetwork)
        }
        if snapshot.phase != .offline {
            let status = shellStatus
            guard status == .online else {
                return .init(
                    title: status.title,
                    detail: "Check server status in Overview. Wait for Online before booting the PC.",
                    action: .stopServer
                )
            }
            return .init(
                title: "Server is running",
                detail: "Check the Published menu for this profile before using the PC's IPv4 network boot option. Stop the current server before starting a different profile.",
                action: .stopServer
            )
        }
        if !windowsSMBProfileTokens.isReady(for: profileID) {
            return .init(title: "Refresh installation access", detail: "Generate this profile's next one-time source access token before starting another PC.", action: .regenerateToken)
        }
        if !hasPrivilegedServiceAuthority || !hasPrivilegedRunnerAuthority {
            return .init(title: "Reconnect the helper", detail: "Refresh helper status or repair its installation in Settings before starting PXE.", action: .refreshHelper)
        }
        let availability = physicalPCBootAvailability(profileID: profileID)
        if !availability.isEnabled {
            return .init(title: "Finish the current step", detail: availability.help, action: .wait)
        }
        return .init(title: "Ready to try on a PC", detail: "Start this profile, then choose IPv4 network boot on your PC. Driver packages are optional and can be selected in Edit Profile.", action: .tryOnPC)
    }

    @discardableResult
    func startPhysicalPCBoot(profileID: UUID, clientMAC: String? = nil) -> Bool {
        let availability = physicalPCBootAvailability(profileID: profileID)
        guard availability.isEnabled else {
            presentedError = availability.help
            return false
        }
        let binding: String?
        if let clientMAC {
            guard let canonical = StudioPhysicalPCBootPolicy.canonicalMAC(clientMAC) else {
                presentedError = "Enter the PC's built-in Ethernet MAC address, for example 00:11:22:33:44:55."
                return false
            }
            binding = canonical
        } else {
            // The scoped catalogue binds the protected source only after a
            // live PXE client chooses this profile. The runtime independently
            // resolves its remote IPv4 address to current IP/MAC telemetry.
            binding = nil
        }
        guard let profile = snapshot.profiles.first(where: { $0.id == profileID }),
              let imageID = profile.imageID else {
            presentedError = "This profile no longer resolves to its Windows image. Refresh the profile before starting."
            return false
        }
        return beginQualificationCapture(QualificationCaptureLaunchRequest(
            imageID: imageID,
            profileID: profileID,
            firmware: .uefiX64,
            configuration: currentConfiguration,
            durationSeconds: QualificationCaptureLaunchRequest.maximumDurationSeconds,
            windowsSMBMode: .authenticatedSession,
            clientBinding: binding,
            startupStabilizationSeconds: 0,
            outerPreflightApprovalFile: nil
        ), operatorInitiated: true)
    }

    func windowsServicingCandidateQualificationAvailability(
        _ candidate: WindowsServicingCandidateReview
    ) -> StudioControlAvailability {
        do {
            let facts = try windowsServicingCandidateCaptureFacts(candidate)
            return physicalPCBootAvailability(profileID: facts.binding.profileID)
        } catch {
            return .disabled(error.localizedDescription)
        }
    }

    @discardableResult
    func startWindowsServicingCandidateQualification(
        _ candidate: WindowsServicingCandidateReview
    ) -> Bool {
        do {
            let facts = try windowsServicingCandidateCaptureFacts(candidate)
            let availability = physicalPCBootAvailability(profileID: facts.binding.profileID)
            guard availability.isEnabled else {
                presentedError = availability.help
                return false
            }
            let reference = WindowsServicingQualificationCandidateReference(
                id: facts.binding.candidateID,
                expectedOutputSHA256: facts.binding.outputWIMSHA256,
                expectedReceiptSHA256: facts.binding.receiptSHA256
            )
            return beginQualificationCapture(QualificationCaptureLaunchRequest(
                imageID: facts.binding.imageID,
                profileID: facts.binding.profileID,
                firmware: .uefiX64,
                configuration: currentConfiguration,
                durationSeconds: facts.remainingSeconds,
                windowsSMBMode: .authenticatedSession,
                clientBinding: nil,
                startupStabilizationSeconds: 0,
                outerPreflightApprovalFile: nil,
                windowsServicingDerivative: reference
            ), operatorInitiated: true)
        } catch {
            presentedError = error.localizedDescription
            return false
        }
    }

    /// Local immutable facts only. Receipt signatures and source descriptors
    /// are independently authenticated by the runtime before capture starts.
    func windowsServicingCandidateCaptureFacts(
        _ candidate: WindowsServicingCandidateReview,
        reference: WindowsServicingQualificationCandidateReference? = nil
    ) throws -> (binding: WindowsServicingQualificationDerivativeBinding, remainingSeconds: Int) {
        let binding = try WindowsServicingQualificationDerivativeBinding(candidate: candidate)
        if let reference { try binding.validate(reference: reference) }
        guard candidate.manifest.scope.target.architecture == .x86_64,
              candidate.manifest.target.architecture == .x86_64,
              let image = snapshot.images.first(where: { $0.id == binding.imageID }),
              let profile = snapshot.profiles.first(where: { $0.id == binding.profileID }),
              image.family == .windows, profile.imageID == image.id,
              image.checksum == binding.sourceImageSHA256,
              image.sizeBytes == binding.sourceImageByteCount,
              profile.revision == binding.profileRevision else {
            throw ServiceError.invalidConfiguration("The candidate's original image or profile changed. Prepare and review a new Windows driver candidate before testing it.")
        }
        let scope = candidate.manifest.scope
        let observedAt = Date().timeIntervalSince1970
        let now = Int64(observedAt)
        // Whole-second capture durations must fit the actual remaining time,
        // including the current fractional second, without rounding upward.
        let durationStart = Int64(ceil(observedAt))
        let (remaining, remainingOverflow) = scope.hardwareEvidenceExpiresAt.subtractingReportingOverflow(durationStart)
        let (reviewLifetime, lifetimeOverflow) = scope.hardwareEvidenceExpiresAt.subtractingReportingOverflow(scope.hardwareEvidenceReviewedAt)
        guard !remainingOverflow, !lifetimeOverflow, remaining >= 5,
              scope.hardwareEvidenceReviewedAt > 0,
              scope.hardwareEvidenceReviewedAt >= now - 3_600,
              scope.hardwareEvidenceReviewedAt <= now + 60,
              (1...3_600).contains(reviewLifetime) else {
            throw ServiceError.invalidConfiguration("The reviewed hardware evidence has expired or has too little test time left. Prepare a fresh driver plan before testing this candidate.")
        }
        return (binding, Int(min(Int64(QualificationCaptureLaunchRequest.maximumDurationSeconds), remaining)))
    }

    // A fresh heartbeat can replace idle observations during candidate review.
    // The original report, instance, revision and deadline still bind the check.
    static func retainsQualificationChecks(
        from accepted: StudioSnapshot, in current: StudioSnapshot, at now: Date
    ) -> Bool {
        (accepted.serviceInstanceID == nil || accepted.serviceInstanceID == current.serviceInstanceID)
            && accepted.revision == current.revision
            && accepted.generatedAt <= current.generatedAt
            && accepted.diagnostics == current.diagnostics
            && StudioEvidenceTime.isCurrent(accepted.generatedAt, at: now, lifetime: accepted.staleAfter)
    }

    private func beginQualificationCapture(
        _ request: QualificationCaptureLaunchRequest,
        operatorInitiated: Bool
    ) -> Bool {
        guard case .active = serviceObservationState else { return false }
        let contextID = diagnosticsContextID
        qualificationCaptureActive = true
        qualificationCaptureLog(
            "launch-request image=\(request.imageID.uuidString) profile=\(request.profileID?.uuidString ?? "none") firmware=\(request.firmware.rawValue) " +
            "source=\(request.windowsSMBMode?.rawValue ?? "profile") " +
            "interface=\(request.configuration.interfaceName) address=\(request.configuration.address) " +
            "port=\(request.configuration.httpPort) duration=\(request.durationSeconds)"
        )
        qualificationCaptureLog("initial-phase=\(String(describing: snapshot.phase))")
        if let reference = request.windowsServicingDerivative {
            qualificationCaptureLog("windows-servicing-candidate=\(reference.id.uuidString) output-sha256=\(reference.expectedOutputSHA256) receipt-sha256=\(reference.expectedReceiptSHA256)")
        }
        let priorApproval = preflightState == .passed ? diagnosticsConfigurationFingerprint : nil
        guard let diagnosticsOperationID = beginOperation(
            .diagnostics,
            label: operatorInitiated ? "Checking PC installation…" : "Loading qualification profile…"
        ) else { return false }
        Task {
            var diagnosticsOutcome: StudioOperationOutcome = .succeeded
            defer {
                finishOperation(
                    .diagnostics,
                    id: diagnosticsOperationID,
                    outcome: diagnosticsOutcome
                )
            }
            do {
                try await waitForQualificationCaptureCatalog(for: request)
            } catch {
                diagnosticsOutcome = .failed(error.localizedDescription)
                qualificationCaptureLog("catalog-load-failed=\(error.localizedDescription)")
                presentedError = error.localizedDescription
                return
            }
            if request.startupStabilizationSeconds > 0 {
                qualificationCaptureLog(
                    "startup-stabilization-begin seconds=\(request.startupStabilizationSeconds)"
                )
                do {
                    try await Task.sleep(
                        for: .seconds(request.startupStabilizationSeconds)
                    )
                } catch {
                    diagnosticsOutcome = .failed(error.localizedDescription)
                    qualificationCaptureLog(
                        "startup-stabilization-failed=\(error.localizedDescription)"
                    )
                    return
                }
                qualificationCaptureLog(
                    "startup-stabilization-complete seconds=\(request.startupStabilizationSeconds)"
                )
            }
            if let approvalFile = request.outerPreflightApprovalFile {
                qualificationCaptureLog("outer-preflight-wait-begin")
                do {
                    try await waitForQualificationOuterPreflightApproval(at: approvalFile)
                } catch {
                    diagnosticsOutcome = .failed(error.localizedDescription)
                    qualificationCaptureLog(
                        "outer-preflight-wait-failed=\(error.localizedDescription)"
                    )
                    presentedError = error.localizedDescription
                    return
                }
                qualificationCaptureLog("outer-preflight-approved")
            }
            qualificationCaptureLog(
                "request image=\(request.imageID.uuidString) profile=\(request.profileID?.uuidString ?? "none") firmware=\(request.firmware.rawValue) " +
                "source=\(request.windowsSMBMode?.rawValue ?? "profile")"
            )
            guard snapshot.phase == .offline else {
                diagnosticsOutcome = .failed(
                    "Qualification capture requires the existing IPXease server to be stopped first."
                )
                qualificationCaptureLog("refused-existing-phase=\(String(describing: snapshot.phase))")
                presentedError = "Qualification capture requires the existing IPXease server to be stopped first."
                return
            }
            guard contextID == diagnosticsContextID, !Task.isCancelled else {
                diagnosticsOutcome = .cancelled
                return
            }
            let smbTokenProfileID: UUID?
            do {
                smbTokenProfileID = try authenticatedSMBTokenProfileID(for: request)
            } catch {
                diagnosticsOutcome = .failed(error.localizedDescription)
                qualificationCaptureLog("smb-profile-token-refused=\(error.localizedDescription)")
                presentedError = error.localizedDescription
                return
            }
            var durationSeconds = request.durationSeconds
            // A failed qualification or a check of another configuration cannot
            // leave an older ordinary Start authorized by replayed router rows.
            diagnosticsConfigurationFingerprint = nil
            do {
                qualificationCaptureLog("preflight-begin phase=offline")
                let diagnosticSnapshot = try await service.runDiagnostics(
                    configuration: request.configuration
                )
                guard contextID == diagnosticsContextID, !Task.isCancelled else {
                    diagnosticsOutcome = .cancelled
                    return
                }
                guard applySnapshot(diagnosticSnapshot), contextID == diagnosticsContextID,
                      hasCurrentConnectionEvidence else {
                    throw QualificationCapturePreflightError.unavailable
                }
                let acceptedSnapshot = snapshot
                let failedChecks = diagnosticSnapshot.diagnostics
                    .filter { $0.status == .failed }
                    .map { "\($0.id): \($0.detail)" }
                guard failedChecks.isEmpty else {
                    throw QualificationCapturePreflightError.failedChecks(failedChecks)
                }
                guard diagnosticSnapshot.diagnostics.contains(where: {
                    Self.normalizedDiagnosticID($0.id) == Self.routerDHCPDiagnosticID
                        && ($0.status == .passed || $0.status == .warning)
                }) else {
                    throw QualificationCapturePreflightError.routerDHCPMissing
                }
                guard snapshot.phase == .offline else {
                    throw ServiceError.invalidConfiguration(
                        "Qualification capture requires the existing IPXease server to be stopped first."
                    )
                }
                if let reference = request.windowsServicingDerivative {
                    guard let profileID = request.profileID else { throw WindowsServicingError.invalidSelection }
                    // Preflight may consume part of the review lifetime. Refresh
                    // the retained record and cap this start against its fresh
                    // remaining time instead of silently extending the expiry.
                    let status = try await service.windowsServicingStatus()
                    guard !status.isBusy,
                          let candidate = status.candidates.first(where: { $0.id == reference.id }) else {
                        throw WindowsServicingError.invalidSelection
                    }
                    let facts = try windowsServicingCandidateCaptureFacts(candidate, reference: reference)
                    guard facts.binding.imageID == request.imageID,
                          facts.binding.profileID == profileID else { throw WindowsServicingError.invalidSelection }
                    durationSeconds = min(request.durationSeconds, facts.remainingSeconds)
                }
                // Recheck the request and live runner after the candidate read.
                guard contextID == diagnosticsContextID, !Task.isCancelled else {
                    diagnosticsOutcome = .cancelled
                    return
                }
                guard Self.retainsQualificationChecks(from: acceptedSnapshot, in: snapshot, at: currentDate()),
                      snapshot.phase == .offline, hasCurrentConnectionEvidence,
                      hasPrivilegedServiceAuthority, canBeginPrivilegedOperation,
                      operations.active[.diagnostics]?.id == diagnosticsOperationID,
                      snapshot.images.contains(where: { $0.id == request.imageID }),
                      request.profileID.map({ id in
                          snapshot.profiles.contains { $0.id == id && $0.imageID == request.imageID }
                      }) ?? true,
                      try authenticatedSMBTokenProfileID(for: request) == smbTokenProfileID else {
                    throw QualificationCapturePreflightError.unavailable
                }
                if operatorInitiated {
                    guard operations.active.count == 1, request.configuration == currentConfiguration,
                          let profileID = request.profileID else {
                        throw QualificationCapturePreflightError.unavailable
                    }
                    let availability = currentPCProfileAvailability(profileID: profileID)
                    guard availability.isEnabled else {
                        throw ServiceError.invalidConfiguration(availability.help)
                    }
                }
                qualificationCaptureLog(
                    "preflight-complete state=passed checks=\(diagnosticSnapshot.diagnostics.count)"
                )
            } catch {
                guard contextID == diagnosticsContextID, !Task.isCancelled else {
                    diagnosticsOutcome = .cancelled
                    return
                }
                diagnosticsOutcome = .failed(error.localizedDescription)
                qualificationCaptureLog("preflight-failed=\(error.localizedDescription)")
                presentedError = error.localizedDescription
                return
            }

            guard hasPrivilegedRunnerAuthority else {
                let message = "Qualification Capture requires current evidence from an enabled privileged data-plane runner."
                diagnosticsOutcome = .failed(message)
                qualificationCaptureLog("runner-admission-failed")
                presentedError = message
                return
            }

            if request.configuration == currentConfiguration {
                // A successful retry retires the local failure for these settings.
                // Qualification alone does not grant ordinary Start approval.
                snapshot.diagnostics.removeAll { $0.id == Self.diagnosticRunFailureID }
                diagnosticsConfigurationFingerprint = priorApproval
            }

            guard let serverOperationID = beginOperation(
                .server,
                label: operatorInitiated ? "Starting PC installation…" : "Starting qualification capture…"
            ) else {
                diagnosticsOutcome = .failed("The server operation could not be admitted after preflight.")
                qualificationCaptureLog("server-start-refused=operation-admission")
                return
            }
            var serverOutcome: StudioOperationOutcome = .succeeded
            defer {
                finishOperation(.server, id: serverOperationID, outcome: serverOutcome)
            }
            if let smbTokenProfileID {
                do {
                    let consumedToken = try windowsSMBProfileTokens.consume(
                        profileID: smbTokenProfileID,
                        at: currentDate()
                    )
                    qualificationCaptureLog(
                        "smb-profile-token-consumed profile=\(smbTokenProfileID.uuidString) " +
                        "fingerprint=\(consumedToken.fingerprint)"
                    )
                    destination = .profiles
                    selectedProfileID = smbTokenProfileID
                    pendingWindowsSMBTokenRegenerationProfileID = smbTokenProfileID
                } catch {
                    diagnosticsOutcome = .failed(error.localizedDescription)
                    serverOutcome = .failed(error.localizedDescription)
                    qualificationCaptureLog("smb-profile-token-consume-failed=\(error.localizedDescription)")
                    presentedError = error.localizedDescription
                    return
                }
            }

            do {
                qualificationCaptureLog("preflight-approved server-start-begin")
                snapshot.phase = .starting
                runningCaptureEvidence = nil
                let started: StudioSnapshot
                if let reference = request.windowsServicingDerivative {
                    guard let profileID = request.profileID else { throw WindowsServicingError.invalidSelection }
                    started = try await service.startWindowsServicingQualificationCapture(
                        configuration: request.configuration,
                        imageID: request.imageID,
                        profileID: profileID,
                        reference: reference,
                        durationSeconds: durationSeconds
                    )
                } else {
                    started = try await service.startQualificationCapture(
                        configuration: request.configuration,
                        imageID: request.imageID,
                        profileID: request.profileID,
                        firmware: request.firmware,
                        durationSeconds: request.durationSeconds,
                        windowsSMBMode: request.windowsSMBMode,
                        clientBinding: request.clientBinding
                    )
                }
                applySnapshot(started)
                // A transient Offline can arrive during the initial readiness
                // poll. Retain Stop evidence only for the resulting live run,
                // including one needing cleanup after a failed poll.
                defer {
                    if snapshot.phase != .offline,
                       started.serviceInstanceID == nil || started.serviceInstanceID == snapshot.serviceInstanceID {
                        runningCaptureEvidence = StudioQualificationEvidence.current
                    }
                }
                qualificationCaptureLog(
                    "server-start-complete phase=\(String(describing: snapshot.phase)) " +
                    "status=\(snapshot.statusMessage ?? "none")"
                )
                for _ in 0..<30 {
                    if snapshot.phase == .online { break }
                    try await Task.sleep(for: .seconds(1))
                    applySnapshot(try await service.refreshSnapshot())
                }
                guard snapshot.phase == .online else {
                    throw QualificationCapturePreflightError.serviceReadinessTimedOut
                }
                guard started.serviceInstanceID == nil || started.serviceInstanceID == snapshot.serviceInstanceID else {
                    throw QualificationCapturePreflightError.unavailable
                }
                qualificationCaptureLog(
                    "service-started phase=\(String(describing: snapshot.phase)) " +
                    "status=\(snapshot.statusMessage ?? "none")"
                )
            } catch {
                serverOutcome = .failed(error.localizedDescription)
                snapshot.markConnectionStale(at: Date())
                qualificationCaptureLog("service-start-failed=\(error.localizedDescription)")
                presentedError = error.localizedDescription
            }
        }
        return true
    }

    /// A capture-mode launch starts before the first authoritative helper
    /// snapshot can arrive. Refresh until the exact requested image/profile
    /// are visible, then admit diagnostics and consume the one-time SMB token.
    /// This prevents a slow app launch from being misclassified as a missing
    /// profile while retaining a bounded, fail-closed startup path.
    private func waitForQualificationCaptureCatalog(
        for request: QualificationCaptureLaunchRequest
    ) async throws {
        let maximumAttempts = 30
        var lastObservation = "no authoritative snapshot was received"
        for attempt in 1...maximumAttempts {
            do {
                let authoritative = try await service.refreshSnapshot()
                _ = applySnapshot(authoritative)
                let hasImage = snapshot.images.contains { $0.id == request.imageID }
                let hasProfile = request.profileID.map { requestedID in
                    snapshot.profiles.contains { $0.id == requestedID }
                } ?? true
                if snapshot.connectionState == .available, hasImage, hasProfile {
                    qualificationCaptureLog(
                        "catalog-ready attempt=\(attempt) revision=\(snapshot.revision) " +
                        "images=\(snapshot.images.count) profiles=\(snapshot.profiles.count)"
                    )
                    return
                }
                lastObservation =
                    "connection=\(snapshot.connectionState.rawValue) image=\(hasImage) profile=\(hasProfile)"
            } catch {
                lastObservation = error.localizedDescription
            }
            if attempt < maximumAttempts {
                try await Task.sleep(for: .seconds(1))
            }
        }
        throw QualificationCapturePreflightError.catalogReadinessTimedOut(lastObservation)
    }

    /// The root transaction runner creates a fresh, non-writable evidence
    /// directory before launch and publishes this exact marker only after its
    /// offline phase-0 preflight passes. Waiting here prevents the app from
    /// racing into in-app diagnostics or server preparation while that outer
    /// preflight is still running.
    private func waitForQualificationOuterPreflightApproval(at file: URL) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(120))
        while clock.now < deadline {
            if try qualificationOuterPreflightApprovalIsPresent(at: file) {
                return
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw QualificationCapturePreflightError.outerPreflightApprovalTimedOut
    }

    private func qualificationOuterPreflightApprovalIsPresent(at file: URL) throws -> Bool {
        let expected = Data("phase0-preflight-complete\n".utf8)
        var pathMetadata = stat()
        guard lstat(file.path, &pathMetadata) == 0 else {
            if errno == ENOENT { return false }
            throw QualificationCapturePreflightError.outerPreflightApprovalInvalid
        }
        guard pathMetadata.st_mode & S_IFMT == S_IFREG,
              pathMetadata.st_uid == 0,
              pathMetadata.st_mode & (S_IWGRP | S_IWOTH) == 0,
              pathMetadata.st_size == expected.count else {
            throw QualificationCapturePreflightError.outerPreflightApprovalInvalid
        }

        let descriptor = open(file.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            throw QualificationCapturePreflightError.outerPreflightApprovalInvalid
        }
        var descriptorMetadata = stat()
        var bytes = [UInt8](repeating: 0, count: expected.count + 1)
        let count = bytes.withUnsafeMutableBytes { buffer in
            read(descriptor, buffer.baseAddress, buffer.count)
        }
        let readErrno = count < 0 ? errno : 0
        let metadataStatus = fstat(descriptor, &descriptorMetadata)
        let metadataErrno = metadataStatus == 0 ? 0 : errno
        let closeStatus = close(descriptor)
        guard metadataStatus == 0,
              metadataErrno == 0,
              descriptorMetadata.st_mode & S_IFMT == S_IFREG,
              descriptorMetadata.st_dev == pathMetadata.st_dev,
              descriptorMetadata.st_ino == pathMetadata.st_ino,
              descriptorMetadata.st_size == pathMetadata.st_size,
              count == expected.count,
              readErrno == 0,
              closeStatus == 0,
              Data(bytes.prefix(expected.count)) == expected else {
            throw QualificationCapturePreflightError.outerPreflightApprovalInvalid
        }
        return true
    }

    private func qualificationCaptureLog(
        _ message: @autoclosure () -> String,
        evidence: StudioQualificationEvidence = .current
    ) {
        if let line = evidence.event(message) {
            FileHandle.standardError.write(line)
        }
    }

    private func authenticatedSMBTokenProfileID(
        for request: QualificationCaptureLaunchRequest
    ) throws -> UUID? {
        let profile = request.profileID.flatMap { requestedID in
            snapshot.profiles.first { $0.id == requestedID }
        }
        let sourceMode = request.windowsSMBMode ?? profile?.windowsSMBMode
        guard sourceMode == .authenticatedSession else { return nil }
        guard let profileID = request.profileID else {
            throw QualificationCaptureSMBTokenAdmissionError.profileRequired
        }
        guard profile != nil else {
            throw QualificationCaptureSMBTokenAdmissionError.profileMissing
        }
        guard windowsSMBProfileTokens.isReady(for: profileID) else {
            destination = .profiles
            selectedProfileID = profileID
            pendingWindowsSMBTokenRegenerationProfileID = profileID
            throw QualificationCaptureSMBTokenAdmissionError.tokenUnavailable
        }
        return profileID
    }

    /// Launch-argument import hook (-PXEaseImportISO <path>): imports the
    /// exact ISO unattended on launch. This is the deterministic entry the
    /// qualification lanes use instead of driving the file panel, so a
    /// candidate image can be admitted reproducibly without UI automation.
    private func startImportedISOIfRequested() {
        guard !didProcessImportArguments else { return }
        didProcessImportArguments = true
        let arguments = launchArguments
        guard let marker = arguments.firstIndex(of: "-PXEaseImportISO"),
              arguments.count > marker + 1 else { return }
        let url = URL(fileURLWithPath: arguments[marker + 1]).standardizedFileURL
        guard FileManager.default.fileExists(atPath: url.path),
              url.pathExtension.lowercased() == "iso" else {
            return
        }
        Task { @MainActor in
            // Let the initial snapshot settle before starting the import.
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            importImages(at: [url])
        }
    }

    func handleImportResult(_ result: Result<[URL], any Error>) {
        switch result {
        case .success(let urls):
            importImages(at: urls)
        case .failure(let error):
            presentedError = error.localizedDescription
        }
    }

    func importImage(at url: URL) {
        importImages(at: [url])
    }

    /// Imports selected media in order so each helper mutation observes the
    /// catalog revision returned by the previous one. A single failed file is
    /// reported after the remaining selections are attempted; successful
    /// imports remain committed and are never rolled back as a batch.
    func importImages(at urls: [URL]) {
        let uniqueURLs = urls.reduce(into: [URL]()) { result, url in
            let normalized = url.standardizedFileURL
            guard !result.contains(where: { $0.standardizedFileURL == normalized }) else { return }
            result.append(url)
        }
        guard !uniqueURLs.isEmpty else { return }
        guard admitPrivilegedOperation("import an image") else { return }
        guard canBeginPrivilegedOperation else { return }
        guard admitPrivilegedMutationPrerequisites("import an image") else { return }
        guard let operationID = beginOperation(.imageImport, label: "Importing image…") else { return }
        destination = .images
        importBatchTotal = uniqueURLs.count
        importBatchCompleted = 0
        importBatchCurrentFilename = nil
        importCurrentFileStartedAt = nil
        isCancellingImport = false

        importTask = Task {
            var outcome: StudioOperationOutcome = .succeeded
            var failures: [String] = []
            var importedCount = 0
            defer {
                importTask = nil
                importBatchTotal = 0
                importBatchCompleted = 0
                importBatchCurrentFilename = nil
                importCurrentFileStartedAt = nil
                isCancellingImport = false
                finishOperation(.imageImport, id: operationID, outcome: outcome)
            }
            do {
                for url in uniqueURLs {
                    try Task.checkCancellation()
                    importBatchCurrentFilename = url.lastPathComponent
                    importCurrentFileStartedAt = currentDate()
                    defer {
                        importBatchCompleted += 1
                    }
                    let hasScopedAccess = url.startAccessingSecurityScopedResource()
                    defer {
                        if hasScopedAccess { url.stopAccessingSecurityScopedResource() }
                    }
                    do {
                        try await refreshPrivilegedAuthorityBeforeMutation(action: "import an image")
                        let previousImageIDs = Set(snapshot.images.map(\.id))
                        let response = try await service.importImage(from: url)
                        _ = applySnapshot(response)
                        // A newer heartbeat may already have observed this
                        // commit. Snapshot arbitration does not undo a
                        // successful import or change its returned identity.
                        importedCount += 1
                        let addedImages = response.images.filter { !previousImageIDs.contains($0.id) }
                        let filenameMatches = addedImages.filter { $0.sourceFilename == url.lastPathComponent }
                        let importedImage = addedImages.count == 1
                            ? addedImages.first
                            : (filenameMatches.count == 1 ? filenameMatches.first : nil)
                        if let importedImage, snapshot.images.contains(where: { $0.id == importedImage.id }) {
                            selectedImageIDs = [importedImage.id]
                        }
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        // The descriptor-backed runtime returns cancellation
                        // through its typed transport error, not Swift's error.
                        if Task.isCancelled,
                           let responseError = error as? PXECore.ServiceErrorDTO,
                           responseError.code == "cancelled" {
                            throw CancellationError()
                        }
                        failures.append("\(url.lastPathComponent): \(mapServiceError(error, action: "import image"))")
                    }
                }
                if !failures.isEmpty {
                    outcome = .failed(failures.joined(separator: "\n"))
                    let summary = importedCount == 0
                        ? "No selected ISO was imported."
                        : "\(importedCount) ISO\(importedCount == 1 ? "" : "s") imported; the remaining selection\(failures.count == 1 ? "" : "s") failed."
                    presentedError = "\(summary)\n\n\(failures.joined(separator: "\n"))"
                }
            } catch is CancellationError {
                if failures.isEmpty {
                    outcome = .cancelled
                } else {
                    outcome = .failed(failures.joined(separator: "\n"))
                    presentedError = "Import stopped. Completed imports remain in your library.\n\n\(failures.joined(separator: "\n"))"
                }
            } catch {
                outcome = .failed(error.localizedDescription)
                presentedError = mapServiceError(error, action: "import image")
            }
        }
    }

    /// Native file pickers can remain open longer than the short-lived helper
    /// observation lease. Revalidate immediately before each daemon mutation
    /// rather than trusting the pre-picker UI state. This remains fail-closed:
    /// helper status, management ownership, connection state, and freshness
    /// must all be proven by the new snapshot before the ISO is read or sent.
    private func refreshPrivilegedAuthorityBeforeMutation(action: String) async throws {
        guard usesPrivilegedService else { return }
        let authoritative = try await service.refreshSnapshot()
        _ = applySnapshot(authoritative)
        guard helperStatus == .enabled,
              hasManagementOwner,
              snapshot.connectionState == .available,
              hasCurrentConnectionEvidence else {
            throw StudioServiceError.helperUnavailable
        }
        _ = action
    }

    private func admitPrivilegedMutationPrerequisites(_ action: String) -> Bool {
        guard usesPrivilegedService else { return true }
        guard helperStatus == .enabled else {
            presentedError = "Register and approve the privileged helper before you \(action)."
            return false
        }
        guard hasManagementOwner else {
            presentedError = "Claim the management owner in Security settings before you \(action)."
            return false
        }
        return true
    }

    func cancelImport() {
        guard let importTask, !isCancellingImport else { return }
        isCancellingImport = true
        importTask.cancel()
    }

    func prepareReferencedImage(_ candidate: StudioImagePreparationCandidate) {
        let imageID = candidate.imageID
        guard imagePreparationCandidate(for: imageID) == candidate,
              let source = librarySources.first(where: { $0.id == candidate.sourceID }),
              let observation = discoveredLibraryImages.first(where: {
                  $0.id == candidate.observationID && $0.sourceID == candidate.sourceID
              }) else {
            presentedError = "The image or source changed. Refresh Image Locations and ISO Folders, then review this ISO again."
            return
        }
        guard canStartReferencedImagePreparation else {
            presentedError = imagePreparationHelp(candidateIsAvailable: true)
            return
        }
        guard admitPrivilegedOperation("prepare this image for PXE"),
              admitPrivilegedServiceAuthority("prepare this image for PXE"),
              let operationID = beginOperation(
                  .imagePreparation(imageID),
                  label: "Verifying the referenced source and preparing disposable PXE artifacts…"
              ) else { return }

        imagePreparationResults[imageID] = nil
        pendingWindowsSetupRefreshes[imageID] = nil
        let admission = serviceObservationState
        imagePreparationTasks[imageID] = Task {
            var operationOutcome: StudioOperationOutcome = .succeeded
            defer {
                imagePreparationTasks[imageID] = nil
                finishOperation(.imagePreparation(imageID), id: operationID, outcome: operationOutcome)
                var imagesByID: [UUID: StudioBootImage] = [:]
                for image in snapshot.images { imagesByID[image.id] = image }
                // A second heartbeat can arrive while the locations read runs.
                if operationOutcome == .succeeded, let result = imagePreparationResults[imageID],
                   result != .awaitingRefresh, let image = imagesByID[imageID] {
                    imagePreparationResults[imageID] = hasCurrentPreparationStatus
                        ? preparationResultState(for: image) : .awaitingRefresh
                }
                reconcileImagePreparationResults(imagesByID: imagesByID)
            }

            do {
                // A queued cancellation must not open the source descriptor.
                try Task.checkCancellation()
                guard admission == serviceObservationState, hasCurrentPreparationStatus,
                      hasPrivilegedServiceAuthority,
                      imagePreparationCandidate(for: imageID) == candidate else {
                    throw CancellationError()
                }
                _ = try await service.prepareReferencedImage(
                    source: source,
                    observation: observation,
                    imageID: imageID,
                    referencedLocationID: candidate.referencedLocationID,
                    expectedCatalogRevision: candidate.expectedCatalogRevision
                )
            } catch is CancellationError {
                operationOutcome = .cancelled
                imagePreparationResults[imageID] = .cancelled
                return
            } catch {
                let message = mapServiceError(error, action: "prepare image for PXE")
                operationOutcome = .failed(message)
                imagePreparationResults[imageID] = .failed(message)
                return
            }

            // The helper committed. A superseded read cannot cancel that work
            // or replace the evidence from a later wake.
            imagePreparationResults[imageID] = .awaitingRefresh
            let statusObservation = serviceObservationState
            guard case .active = statusObservation else { return }
            do {
                let authoritative = try await service.refreshSnapshot()
                guard statusObservation == serviceObservationState else { return }
                guard authoritative.connectionState == .available else {
                    throw StudioServiceError.helperUnavailable
                }
                applySnapshot(authoritative)
                guard snapshot.connectionState == .available,
                      snapshot.images.contains(where: { $0.id == imageID }) else {
                    throw DaemonXPCContractError.kindMismatch
                }
            } catch is CancellationError {
                // The next current status read can confirm readiness.
            } catch {
                guard statusObservation == serviceObservationState else { return }
                let message = mapServiceError(error, action: "check image status after preparation")
                operationOutcome = .failed(message)
                imagePreparationResults[imageID] = .failed(message)
            }
            if statusObservation == serviceObservationState {
                await refreshImageLocations(for: imageID)
            }
        }
    }

    func cancelImagePreparation(for imageID: UUID) {
        imagePreparationTasks[imageID]?.cancel()
    }

    private func preparationResultState(
        for image: StudioBootImage
    ) -> StudioImagePreparationState {
        switch image.readiness {
        case .ready:
            return .ready
        case .actionRequired:
            return .blocked(
                image.note
                    ?? "The service reports Action Required. Review the image details before using it for PXE."
            )
        case .unsupported:
            return .blocked(
                image.note
                    ?? "The service reports that this image is unsupported."
            )
        case .importing:
            return .blocked(
                "Preparation is still in progress. Refresh status before offering this image to PXE clients."
            )
        }
    }

    func prepareImageRemoval() {
        guard selectedImageIDs.count == 1, let selectedImage else { return }
        prepareImageRemoval(for: selectedImage.id)
    }

    func prepareImageRemoval(for imageID: UUID) {
        guard !isPresentingCachedCatalog else {
            presentedError = cachedCatalogHelp
            return
        }
        guard admitPrivilegedOperation("prepare image removal"),
              admitPrivilegedServiceAuthority("prepare image removal"),
              let operationID = beginOperation(
                .imageRemoval(imageID),
                label: "Preparing image removal…"
              ) else { return }
        selectedImageIDs = [imageID]
        imageRemovalPreparation = (imageID, operationID)
        imageRemovalPreflight = nil
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer {
                finishOperation(.imageRemoval(imageID), id: operationID, outcome: outcome)
            }
            let reply: Result<StudioImageRemovalPreflight, any Error>
            do {
                reply = .success(try await service.preflightImageRemoval(imageID: imageID))
            } catch {
                reply = .failure(error)
            }
            guard imageRemovalPreparation?.operationID == operationID else {
                outcome = .cancelled
                return
            }
            imageRemovalPreparation = nil
            do {
                let preflight = try reply.get()
                guard preflight.imageID == imageID else { throw DaemonXPCContractError.kindMismatch }
                if preflight.canExecute, !preflight.canExecute(at: currentDate()) {
                    let message = "The image-removal confirmation expired before it could be presented. Review the removal scope and try again."
                    outcome = .failed(message)
                    presentedError = message
                    imageRemovalPreflight = nil
                } else {
                    imageRemovalPreflight = preflight
                }
            } catch {
                outcome = .failed(error.localizedDescription)
                presentedError = mapServiceError(error, action: "prepare image removal")
                imageRemovalPreflight = nil
            }
        }
    }

    func executeImageRemoval(_ preflight: StudioImageRemovalPreflight) {
        guard imageRemovalPreflight == preflight else {
            presentedError = "The removal request changed. Review the image and its targets again."
            return
        }
        guard preflight.canExecute else {
            presentedError = "Image removal was blocked: \(preflight.blockers.joined(separator: ", "))"
            return
        }
        guard preflight.canExecute(at: currentDate()) else {
            imageRemovalPreflight = nil
            presentedError = "The image-removal confirmation expired. Review the removal scope and confirm again."
            return
        }
        guard admitPrivilegedOperation("remove an image"),
              admitPrivilegedServiceAuthority("remove an image"),
              let operationID = beginOperation(
                .imageRemoval(preflight.imageID),
                label: "Removing image…"
              ) else { return }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer {
                if imageRemovalPreflight == preflight { imageRemovalPreflight = nil }
                finishOperation(.imageRemoval(preflight.imageID), id: operationID, outcome: outcome)
            }
            do {
                let response = try await service.executeImageRemoval(preflight)
                // Snapshot application already reconciles selection. Preserve a
                // different image selected while the helper was working.
                applySnapshot(response)
                guard !response.images.contains(where: { $0.id == preflight.imageID }),
                      !snapshot.images.contains(where: { $0.id == preflight.imageID }) else {
                    let message = "IPXease could not confirm image removal in the latest catalog. Refresh and review the library."
                    outcome = .failed(message)
                    presentedError = message
                    return
                }
                await refreshLibrarySources()
            } catch {
                outcome = .failed(error.localizedDescription)
                presentedError = mapServiceError(error, action: "remove image")
            }
        }
    }

    func cancelImageRemoval(_ preflight: StudioImageRemovalPreflight) {
        guard imageRemovalPreflight == preflight,
              !isImageRemovalRunning(preflight.imageID) else { return }
        imageRemovalPreflight = nil
    }

    func openImageLocationManager(for imageID: UUID) {
        guard snapshot.images.contains(where: { $0.id == imageID }) else {
            presentedError = "The selected image no longer exists."
            return
        }
        if isCompactInspectorPresented {
            compactInspectorFollowUp = .imageLocations(imageID)
            isCompactInspectorPresented = false
            return
        }
        managedCopyRemovalPreparation = nil
        managedCopyRemovalConfirmation = nil
        imageLocationManagerImageID = imageID
        guard canManageImageLocations else { return }
        // Yield once so the sheet's presentation transaction settles before
        // the refresh mutates shared state; mutating during the presentation
        // transaction destabilizes the window's constraint pass.
        Task { @MainActor in
            await Task.yield()
            await refreshImageLocations(for: imageID)
        }
    }

    func closeImageLocationManager() {
        managedCopyRemovalPreparation = nil
        managedCopyRemovalConfirmation = nil
        imageLocationManagerImageID = nil
    }

    func refreshImageLocations(for imageID: UUID, presentsError: Bool = false) async {
        var state = imageLocationState(for: imageID)
        guard !state.phase.isLoading,
              !isImageLocationOperationRunning(imageID) else { return }
        state.beginLoading()
        imageLocationStates[imageID] = state
        do {
            let listing = try await service.listImageLocations(for: imageID)
            try listing.validate()
            guard listing.canonicalImageID == imageID else {
                throw DaemonXPCContractError.kindMismatch
            }
            applyImageLocationListing(listing)
        } catch {
            let message = mapServiceError(error, action: "load image locations")
            var failed = imageLocationState(for: imageID)
            failed.fail(message)
            imageLocationStates[imageID] = failed
            if presentsError { presentedError = message }
        }
    }

    func refreshImageLocations(for imageID: UUID, presentsError: Bool = false) {
        Task { await refreshImageLocations(for: imageID, presentsError: presentsError) }
    }

    func attachReferencedImageLocation(from url: URL, to imageID: UUID) {
        guard admitPrivilegedOperation("attach a referenced ISO"),
              admitPrivilegedServiceAuthority("attach a referenced ISO") else { return }
        performImageLocationMutation(
            for: imageID,
            action: "attach referenced ISO",
            label: "Verifying referenced ISO…"
        ) { expectedRevision in
            try await self.service.attachReferencedImageLocation(
                from: url,
                to: imageID,
                expectedRevision: expectedRevision
            )
        }
    }

    func detachImageLocation(
        _ location: PXECore.ImageLocationDisclosure,
        from reviewed: PXECore.ImageLocationDisclosureListing
    ) {
        let imageID = reviewed.canonicalImageID
        guard admitPrivilegedOperation("detach a referenced ISO"),
              admitPrivilegedServiceAuthority("detach a referenced ISO") else { return }
        performImageLocationMutation(
            for: imageID,
            action: "detach referenced ISO",
            label: "Detaching referenced ISO…",
            admissionFailure: { current in
                guard current == reviewed, location.canonicalImageID == imageID,
                      current.locations.contains(location), location.ownership == .referenced,
                      !location.isPrimary,
                      self.imageLocationManagerImageID == nil || self.imageLocationManagerImageID == imageID else {
                    return "The image or its locations changed. Review the reference before detaching it."
                }
                return nil
            }
        ) { expectedRevision in
            try await self.service.detachImageLocation(
                id: location.id,
                from: imageID,
                expectedRevision: expectedRevision
            )
        }
    }

    func setPrimaryImageLocation(_ locationID: UUID, for imageID: UUID) {
        guard canSelectPrimaryImageLocation else {
            presentedError = primaryImageLocationHelp
            return
        }
        performImageLocationMutation(
            for: imageID,
            action: "select managed primary copy",
            label: "Selecting managed primary copy…",
            admissionFailure: { listing in
                guard let location = listing.locations.first(where: { $0.id == locationID }),
                      location.hasManagedCopy,
                      location.availability == .available,
                      !location.isPrimary else {
                    return "Only an available secondary managed copy can become the primary copy."
                }
                return nil
            },
            refreshSnapshotOnSuccess: true
        ) { expectedRevision in
            try await self.service.setPrimaryImageLocation(
                id: locationID,
                for: imageID,
                expectedRevision: expectedRevision
            )
        }
    }

    func prepareManagedCopyRemoval(_ locationID: UUID, from imageID: UUID) {
        guard admitPrivilegedOperation("prepare managed-copy deletion"),
              admitPrivilegedServiceAuthority("prepare managed-copy deletion") else { return }
        guard let listing = imageLocationState(for: imageID).value else {
            presentedError = "Refresh image locations before preparing managed-copy deletion."
            return
        }
        guard let location = listing.locations.first(where: { $0.id == locationID }),
              canDeleteManagedCopy(location) else {
            presentedError = "Only an available, nonprimary IPXease-managed copy can be deleted."
            return
        }

        let operationKey = StudioOperationKey.imageLocation(imageID)
        guard let operationID = beginOperation(
            operationKey,
            label: "Preparing managed-copy deletion…"
        ) else { return }
        managedCopyRemovalPreparation = (imageID, operationID)
        managedCopyRemovalConfirmation = nil
        Task {
            let reply: Result<StudioImageRemovalPreflight, any Error>
            do {
                reply = .success(try await service.preflightManagedCopyRemoval(
                    imageID: imageID,
                    locationID: locationID
                ))
            } catch {
                reply = .failure(error)
            }
            guard managedCopyRemovalPreparation?.operationID == operationID else {
                finishOperation(operationKey, id: operationID, outcome: .cancelled)
                return
            }
            managedCopyRemovalPreparation = nil
            var outcome: StudioOperationOutcome = .succeeded
            var shouldRefreshLocations = false
            do {
                let preflight = try reply.get()
                guard preflight.imageID == imageID else {
                    throw DaemonXPCContractError.kindMismatch
                }
                if preflight.catalogRevision != listing.revision || imageLocationState(for: imageID).value != listing {
                    let message = "Image locations changed while deletion was prepared. Review the refreshed locations and choose the copy again."
                    outcome = .failed(message)
                    var state = imageLocationState(for: imageID)
                    state.fail(message)
                    imageLocationStates[imageID] = state
                    presentedError = message
                    shouldRefreshLocations = true
                } else if !preflight.canExecute {
                    let detail = preflight.blockers.isEmpty
                        ? "The helper did not authorize this deletion."
                        : preflight.blockers.joined(separator: ", ")
                    let message = "Managed-copy deletion was blocked: \(detail)"
                    outcome = .failed(message)
                    presentedError = message
                } else if !preflight.canExecute(at: currentDate()) {
                    let message = "The managed-copy deletion confirmation expired before it could be presented. Review the image locations and choose the copy again."
                    outcome = .failed(message)
                    presentedError = message
                } else {
                    guard let consequence = preflight.managedCopyConsequence,
                          consequence.affectedLocation == location,
                          consequence.canonicalDisplayName == listing.canonicalDisplayName,
                          consequence.remainingLocations == listing.locations.filter({ $0.id != locationID }) else {
                        throw DaemonXPCContractError.kindMismatch
                    }
                    try consequence.validate()
                    managedCopyRemovalConfirmation = preflight
                }
            } catch is CancellationError {
                outcome = .cancelled
            } catch {
                outcome = .failed(error.localizedDescription)
                recordImageLocationMutationFailure(
                    error,
                    imageID: imageID,
                    action: "prepare managed-copy deletion"
                )
                managedCopyRemovalConfirmation = nil
            }
            finishOperation(operationKey, id: operationID, outcome: outcome)
            if shouldRefreshLocations {
                await refreshImageLocations(for: imageID, presentsError: false)
            }
        }
    }

    func executeManagedCopyRemoval(_ preflight: StudioImageRemovalPreflight) {
        guard managedCopyRemovalConfirmation == preflight,
              let consequence = preflight.managedCopyConsequence else {
            presentedError = "The deletion request changed. Review the managed copy again."
            return
        }
        guard preflight.canExecute else {
            presentedError = "Managed-copy deletion was blocked: \(preflight.blockers.joined(separator: ", "))"
            return
        }
        guard preflight.canExecute(at: currentDate()) else {
            managedCopyRemovalConfirmation = nil
            presentedError = "The managed-copy deletion confirmation expired. Review the image locations and choose the copy again."
            return
        }
        guard canDeleteManagedCopy(consequence.affectedLocation) else {
            presentedError = "Only an available, nonprimary IPXease-managed copy can be deleted."
            return
        }
        guard admitPrivilegedOperation("delete a managed copy"),
              admitPrivilegedServiceAuthority("delete a managed copy") else { return }

        let imageID = preflight.imageID
        let operationKey = StudioOperationKey.imageLocation(imageID)
        guard let operationID = beginOperation(
            operationKey,
            label: "Deleting managed copy…"
        ) else { return }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            var shouldRefreshLocations = false
            do {
                let authoritative = try await service.executeImageRemoval(preflight)
                guard authoritative.images.contains(where: { $0.id == imageID }) else {
                    throw DaemonXPCContractError.kindMismatch
                }
                _ = applySnapshot(authoritative)
                shouldRefreshLocations = true
            } catch is CancellationError {
                outcome = .cancelled
            } catch {
                outcome = .failed(error.localizedDescription)
                recordImageLocationMutationFailure(
                    error,
                    imageID: imageID,
                    action: "delete managed copy"
                )
            }
            if managedCopyRemovalConfirmation == preflight { managedCopyRemovalConfirmation = nil }
            finishOperation(operationKey, id: operationID, outcome: outcome)
            if shouldRefreshLocations {
                await refreshImageLocations(for: imageID, presentsError: true)
            }
        }
    }

    func cancelManagedCopyRemoval(_ preflight: StudioImageRemovalPreflight) {
        guard managedCopyRemovalConfirmation == preflight,
              !isImageLocationOperationRunning(preflight.imageID) else { return }
        managedCopyRemovalConfirmation = nil
    }

    private func performImageLocationMutation(
        for imageID: UUID,
        action: String,
        label: String,
        admissionFailure: @escaping @MainActor (
            PXECore.ImageLocationDisclosureListing
        ) -> String? = { _ in nil },
        refreshSnapshotOnSuccess: Bool = false,
        operation: @escaping @MainActor (
            UInt64
        ) async throws -> PXECore.ImageLocationDisclosureListing
    ) {
        guard let listing = imageLocationState(for: imageID).value else {
            presentedError = "Refresh image locations before attempting to \(action)."
            return
        }
        if let failure = admissionFailure(listing) {
            presentedError = failure
            return
        }
        let operationKey = StudioOperationKey.imageLocation(imageID)
        guard let operationID = beginOperation(operationKey, label: label) else { return }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(operationKey, id: operationID, outcome: outcome) }
            do {
                applyImageLocationListing(try await operation(listing.revision))
                if refreshSnapshotOnSuccess,
                   let refreshed = try? await service.refreshSnapshot() {
                    applySnapshot(refreshed)
                }
            } catch is CancellationError {
                outcome = .cancelled
            } catch {
                outcome = .failed(error.localizedDescription)
                recordImageLocationMutationFailure(
                    error,
                    imageID: imageID,
                    action: action
                )
            }
        }
    }

    private func applyImageLocationListing(
        _ listing: PXECore.ImageLocationDisclosureListing
    ) {
        var state = imageLocationState(for: listing.canonicalImageID)
        let changed = state.value != listing
        let didApply = state.succeed(with: listing, revision: listing.revision)
        imageLocationStates[listing.canonicalImageID] = state
        if didApply {
            var imagesByID: [UUID: StudioBootImage] = [:]
            for image in snapshot.images { imagesByID[image.id] = image }
            reconcileImagePreparationResults(imagesByID: imagesByID)
        }
        if didApply,
           managedCopyRemovalConfirmation?.imageID == listing.canonicalImageID,
           changed || managedCopyRemovalConfirmation?.catalogRevision != listing.revision {
            managedCopyRemovalConfirmation = nil
        }
    }

    private func recordImageLocationMutationFailure(
        _ error: any Error,
        imageID: UUID,
        action: String
    ) {
        let message = mapServiceError(error, action: action)
        var state = imageLocationState(for: imageID)
        state.fail(message)
        imageLocationStates[imageID] = state
        presentedError = message
    }

    func removeSelectedImage() {
        guard selectedImage != nil else { return }
        prepareImageRemoval()
    }

    func refreshLibrarySources(presentsError: Bool = false) async {
        guard !isRefreshingLibrarySources,
              !operations.hasActiveOperation(in: .librarySource) else { return }
        librarySourceState.beginLoading()
        do {
            let listing = try await service.listLibrarySources()
            applyLibrarySourceListing(listing)
        } catch {
            recordLibrarySourceFailure(error, phase: .listing, presentsError: presentsError)
        }
    }

    func refreshLibrarySources(presentsError: Bool = false) {
        Task { await refreshLibrarySources(presentsError: presentsError) }
    }

    func refreshRecipePacks() async {
        guard !isRefreshingRecipePacks,
              !operations.hasActiveOperation(in: .recipePack) else { return }
        recipePackState.beginLoading()
        do {
            let listing = try await service.listRecipePacks()
            if recipePackState.succeed(with: listing, revision: listing.revision) {
                recipePackFailure = nil
            }
        } catch {
            let message = mapServiceError(error, action: "load recipe packs")
            recipePackState.fail(message)
            recipePackFailure = message
        }
    }

    func refreshRecipePacks() {
        Task { await refreshRecipePacks() }
    }

    /// Private offline-servicing inputs/output never replace the original ISO,
    /// enable a profile or start PXE. The backend retains its actual worker and
    /// cleanup admission; this lease covers each owned physical frontend call.
    var windowsWorkerExportAvailability: StudioControlAvailability {
        guard canBeginPrivilegedOperation, !isPerformingCommand else {
            return .disabled("Wait for the current operation or app maintenance to finish before exporting the worker.")
        }
        return .enabled("Export the bundled worker and guides into a new folder. Remote installation, enrollment and trust remain explicit.")
    }

    /// Own-code export needs no helper or management-owner authority. Its
    /// bounded modal/file copy still owns lifecycle admission through return.
    func exportWindowsWorker(
        using export: @MainActor () throws -> StudioWindowsWorkerExportReceipt? = { try StudioWindowsWorkerExportPanel.export() }
    ) throws -> StudioWindowsWorkerExportReceipt? {
        let availability = windowsWorkerExportAvailability
        guard availability.isEnabled else { throw ServiceError.invalidConfiguration(availability.help) }
        let key = StudioOperationKey.windowsDriverSource(UUID())
        guard let id = beginOperation(key, label: "Exporting the bundled Windows worker…") else { throw WindowsServicingError.busy }
        var outcome: StudioOperationOutcome = .succeeded
        defer { finishOperation(key, id: id, outcome: outcome) }
        do { return try export() }
        catch { outcome = .failed(error.localizedDescription); throw error }
    }

    private(set) var pendingExtractedDriverPackageHandoff: StudioExtractedDriverPackageHandoff?

    func dismissExtractedDriverPackageHandoff(_ id: UUID) {
        if pendingExtractedDriverPackageHandoff?.id == id { pendingExtractedDriverPackageHandoff = nil }
    }

    /// Re-materialize the exact selected closure first, then let the existing
    /// importer own its normal physical lease. There is no suspension between
    /// releasing preparation admission and acquiring importer admission.
    func importExtractedWindowsDriverPayload(_ handoff: StudioExtractedDriverPackageHandoff) async throws -> WindowsDriverDeliveryReference {
        guard pendingExtractedDriverPackageHandoff?.id == handoff.id,
              handoff.matchesCurrentBindings(snapshot: snapshot),
              admitPrivilegedOperation("review an extracted driver package"),
              admitPrivilegedServiceAuthority("review an extracted driver package"),
              !isAddingWindowsDriverSource else { throw WindowsServicingError.sourceChanged }
        let key = StudioOperationKey.windowsDriverSource(UUID())
        guard let operationID = beginOperation(key, label: "Verifying the retained extracted driver closure…") else { throw WindowsServicingError.busy }
        let url: URL
        do {
            url = try await service.prepareExtractedWindowsDriverPackage(sourceID: handoff.selection.source.id,
                expectedReceiptSHA256: handoff.selection.source.receiptSHA256,
                infRelativePath: handoff.selection.infRelativePath)
            try Task.checkCancellation()
            guard pendingExtractedDriverPackageHandoff?.id == handoff.id,
                  handoff.matchesCurrentBindings(snapshot: snapshot) else { throw WindowsServicingError.sourceChanged }
            finishOperation(key, id: operationID, outcome: .succeeded)
        } catch {
            finishOperation(key, id: operationID, outcome: .failed(error.localizedDescription)); throw error
        }
        return try await importWindowsDriverPayload(from: url, extractedSelection: handoff.selection)
    }

    func makeWindowsServicingWorkflow() -> StudioWindowsServicingWorkflow {
        let key = StudioOperationKey.windowsDriverSource(UUID())
        var environment = StudioWindowsServicingEnvironment(
            availability: { [weak self] in
                guard let self else { return .disabled("Reopen IPXease to continue Windows preparation.") }
                if !self.canBeginPrivilegedOperation || self.isAddingWindowsDriverSource {
                    return .disabled("Wait for the current driver preparation or lifecycle maintenance to finish.")
                }
                if !self.hasPrivilegedServiceAuthority { return .disabled(self.recipePackManagementHelp) }
                return .enabled("Explicit worker preparation creates a separate candidate; current PXE and source media are preserved.")
            },
            cleanupAvailability: { [weak self] in
                guard let self else { return .disabled("Reopen IPXease to reconcile retained worker cleanup.") }
                guard self.canBeginPrivilegedOperation, !self.isAddingWindowsDriverSource else {
                    return .disabled("Wait for current driver work or lifecycle maintenance before reconciling cleanup.")
                }
                return .enabled("Confirm cleanup of this app's exact retained worker job; no result or publication authority is granted.")
            },
            beginOperation: { [weak self] label in
                guard let self, self.admitPrivilegedOperation("prepare Windows"),
                      self.admitPrivilegedServiceAuthority("prepare Windows"),
                      !self.isAddingWindowsDriverSource,
                      let id = self.beginOperation(key, label: label) else {
                    throw WindowsServicingError.busy
                }
                return id
            },
            beginCleanupOperation: { [weak self] label in
                guard let self, self.admitPrivilegedOperation("reconcile Windows worker cleanup"),
                      !self.isAddingWindowsDriverSource,
                      let id = self.beginOperation(key, label: label) else { throw WindowsServicingError.busy }
                // Runtime authenticates the exact retained-job peer. Management
                // owner changes cannot prevent cleanup of its already owned work.
                return id
            },
            finishOperation: { [weak self] id, outcome in self?.finishOperation(key, id: id, outcome: outcome) },
            choices: { [weak self] in
                guard let self else { return [] }
                return StudioWindowsServicingProfileChoice.choices(snapshot: self.snapshot)
            },
            catalogRevision: { [weak self] id in
                guard let self else { throw WindowsServicingError.sourceChanged }
                return try await self.service.listImageLocations(for: id).revision
            },
            status: { [weak self] in
                guard let self else { throw WindowsServicingError.workerUnavailable }
                return try await self.service.windowsServicingStatus()
            },
            enroll: { [weak self] request in
                guard let self else { throw WindowsServicingError.workerUnavailable }
                try await self.service.enrollWindowsServicingWorker(request)
            },
            prepare: { [weak self] request in
                guard let self else { throw WindowsServicingError.workerUnavailable }
                return try await self.service.prepareWindowsServicingPlan(request)
            },
            start: { [weak self] id, digest in
                guard let self else { throw WindowsServicingError.workerUnavailable }
                return try await self.service.startWindowsServicingPlan(planID: id, expectedManifestSHA256: digest)
            },
            cancel: { [weak self] in
                guard let self else { throw WindowsServicingError.workerUnavailable }
                try await self.service.cancelWindowsServicing()
            },
            reconcile: { [weak self] in
                guard let self else { throw WindowsServicingError.workerUnavailable }
                try await self.service.reconcileWindowsServicing()
            },
            candidateURL: { [weak self] id, digest in
                guard let self else { throw WindowsServicingError.workerUnavailable }
                return try await self.service.windowsServicingCandidateURL(id: id, expectedSHA256: digest)
            },
            discardCandidate: { [weak self] id, digest in
                guard let self else { throw WindowsServicingError.workerUnavailable }
                try await self.service.discardWindowsServicingCandidate(id: id, expectedSHA256: digest)
            },
            reveal: { url in NSWorkspace.shared.activateFileViewerSelecting([url]) },
            testCandidateAvailability: { [weak self] candidate in
                guard let self else { return .disabled("Reopen IPXease to test the retained Windows candidate.") }
                return self.windowsServicingCandidateQualificationAvailability(candidate)
            },
            testCandidate: { [weak self] candidate in
                self?.startWindowsServicingCandidateQualification(candidate) ?? false
            }
        )
        environment.prepareDriverArchive = { [weak self] request in
            guard let self else { throw WindowsServicingError.workerUnavailable }
            return try await self.service.prepareWindowsDriverArchiveExtraction(request)
        }
        environment.startDriverArchive = { [weak self] id, digest in
            guard let self else { throw WindowsServicingError.workerUnavailable }
            return try await self.service.startWindowsDriverArchiveExtraction(planID: id, expectedRequestSHA256: digest)
        }
        environment.adoptExtractedSource = { [weak self] id, digest in
            guard let self else { throw WindowsServicingError.workerUnavailable }
            let record = try await self.service.adoptExtractedWindowsDriverSource(sourceID: id, expectedReceiptSHA256: digest)
            _ = self.windowsDriverSourceState.succeed(with: try await self.service.listWindowsDriverSources())
            return record
        }
        environment.prepareExtractedPackage = { [weak self] id, digest, inf in
            guard let self else { throw WindowsServicingError.workerUnavailable }
            return try await self.service.prepareExtractedWindowsDriverPackage(sourceID: id, expectedReceiptSHA256: digest, infRelativePath: inf)
        }
        environment.discardExtractedSource = { [weak self] id, digest in
            guard let self else { throw WindowsServicingError.workerUnavailable }
            try await self.service.discardExtractedWindowsDriverSource(sourceID: id, expectedReceiptSHA256: digest)
        }
        environment.profileAttachmentChoices = { [weak self] in
            guard let self, !self.isPresentingCachedCatalog else { return [] }
            return self.snapshot.profiles.filter { profile in
                self.snapshot.images.contains { $0.id == profile.imageID && $0.family == .windows }
            }
        }
        environment.stageExtractedPackage = { [weak self] selection, profileID in
            guard let self, !self.isPresentingCachedCatalog,
                  self.canBeginPrivilegedOperation, self.hasPrivilegedServiceAuthority,
                  !self.isAddingWindowsDriverSource,
                  let profile = self.snapshot.profiles.first(where: { $0.id == profileID }),
                  let image = self.snapshot.images.first(where: { $0.id == profile.imageID && $0.family == .windows }) else { return false }
            self.pendingExtractedDriverPackageHandoff = .init(selection: selection, savedProfile: profile, image: image)
            self.selectedProfileID = profile.id; self.destination = .profiles
            return true
        }
        return StudioWindowsServicingWorkflow(environment: environment)
    }

    func refreshWindowsDriverSources() async {
        guard !isRefreshingWindowsDriverSources, !isAddingWindowsDriverSource else { return }
        windowsDriverSourceState.beginLoading()
        do {
            let records = try await service.listWindowsDriverSources()
            _ = windowsDriverSourceState.succeed(with: records)
        } catch {
            windowsDriverSourceState.fail(
                mapServiceError(error, action: "load Windows driver sources")
            )
        }
    }

    func refreshWindowsDriverSources() {
        Task { await refreshWindowsDriverSources() }
    }

    func inspectAndAddWindowsDriverSource(from url: URL) {
        // The picker may outlive the current helper evidence lease. As with
        // ISO imports, admit stable prerequisites now and refresh authority
        // immediately before committing the inspected metadata.
        guard admitPrivilegedOperation("add a driver source"),
              canBeginPrivilegedOperation,
              admitPrivilegedMutationPrerequisites("add a driver source") else { return }
        guard !isAddingWindowsDriverSource, !isRefreshingWindowsDriverSources else {
            presentedError = windowsDriverSourceManagementHelp
            return
        }
        let sourceID = UUID()
        let operationKey = StudioOperationKey.windowsDriverSource(sourceID)
        guard let operationID = beginOperation(operationKey, label: "Inspecting driver source…") else { return }
        let hasSecurityScope = url.startAccessingSecurityScopedResource()
        Task { @MainActor [weak self] in
            defer {
                if hasSecurityScope { url.stopAccessingSecurityScopedResource() }
            }
            guard let self else { return }
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(operationKey, id: operationID, outcome: outcome) }
            do {
                // Inspection can enumerate thousands of files or hash a large
                // executable. Keep that read-only work away from the UI actor
                // while retaining the picker grant until it finishes.
                let inspection = try await Task.detached(priority: .userInitiated) {
                    try WindowsDriverInventory.inspect(url: url)
                }.value
                let record = inspection.reviewRecord(
                    displayHint: url.lastPathComponent.isEmpty ? "Selected folder" : url.lastPathComponent,
                    id: sourceID
                )
                try await refreshPrivilegedAuthorityBeforeMutation(action: "add a driver source")
                try await service.upsertWindowsDriverSource(record)
                // This operation owns inventory refresh until the committed
                // source is visible. A passive refresh cannot steal its slot.
                _ = windowsDriverSourceState.succeed(
                    with: try await service.listWindowsDriverSources()
                )
            } catch {
                let message = "Could not add this driver source: \(mapServiceError(error, action: "add driver source"))"
                outcome = .failed(message)
                windowsDriverSourceState.fail(message)
                presentedError = message
            }
        }
    }

    static let driverProfileLinksPending = "Refresh the catalog to check which profiles use this driver source."

    func driverProfileLinks(for sourceID: UUID) -> [StudioWindowsDriverSourcePresentation.ProfileLink]? {
        guard !isPresentingCachedCatalog else { return nil }
        return StudioWindowsDriverSourcePresentation.linkedProfiles(sourceID: sourceID, profiles: snapshot.profiles)
    }

    func removeWindowsDriverSource(_ source: PXECore.WindowsDriverSourceRecord) async {
        guard admitPrivilegedOperation("remove a driver inventory entry"),
              canBeginPrivilegedOperation,
              admitPrivilegedMutationPrerequisites("remove a driver inventory entry") else { return }
        guard !isAddingWindowsDriverSource, !isRefreshingWindowsDriverSources else {
            presentedError = windowsDriverSourceManagementHelp
            return
        }
        guard windowsDriverSources.contains(source) else {
            presentedError = "This driver inventory entry changed. Refresh the inventory and review it again."
            return
        }
        guard let links = driverProfileLinks(for: source.id) else {
            presentedError = Self.driverProfileLinksPending
            return
        }
        guard links.isEmpty else {
            presentedError = "This driver source is linked to a boot profile. Remove its driver selection or reference from the profile first."
            return
        }
        let operationKey = StudioOperationKey.windowsDriverSource(source.id)
        guard let operationID = beginOperation(operationKey, label: "Removing driver inventory entry…") else { return }
        removingWindowsDriverSourceID = source.id
        var outcome: StudioOperationOutcome = .succeeded
        defer {
            removingWindowsDriverSourceID = nil
            finishOperation(operationKey, id: operationID, outcome: outcome)
        }
        do {
            try await refreshPrivilegedAuthorityBeforeMutation(action: "remove a driver inventory entry")
            try Task.checkCancellation()
            try await service.removeWindowsDriverSource(.init(id: source.id, expectedRevision: source.revision))
            let confirmed = try await service.listWindowsDriverSources()
            guard !confirmed.contains(where: { $0.id == source.id }) else {
                throw ServiceError.invalidConfiguration("The inventory removal has not been confirmed. Refresh the inventory before trying again.")
            }
            _ = windowsDriverSourceState.succeed(with: confirmed)
        } catch {
            let message = mapServiceError(error, action: "remove driver inventory entry")
            outcome = .failed(message)
            windowsDriverSourceState.fail(message)
            presentedError = message
        }
    }

    /// Prepares only the operator-selected package. The returned reference
    /// remains an unsaved profile choice; it grants no compatibility claim.
    func importWindowsDriverPayload(from url: URL, extractedSelection: StudioExtractedDriverPackageSelection? = nil) async throws -> PXECore.WindowsDriverDeliveryReference {
        guard canBeginPrivilegedOperation, hasPrivilegedServiceAuthority,
              !isAddingWindowsDriverSource, !isRefreshingWindowsDriverSources,
              let libraryRoot = service.managedLibraryURL else {
            throw ServiceError.invalidConfiguration("Wait for the current operation and reconnect the app's managed library before adding this driver package.")
        }
        let sourceID = UUID()
        let operationKey = StudioOperationKey.windowsDriverSource(sourceID)
        guard let operationID = beginOperation(operationKey, label: "Preparing selected Windows drivers…") else {
            throw ServiceError.invalidConfiguration("Another driver package is being prepared.")
        }
        let hasSecurityScope = url.startAccessingSecurityScopedResource()
        var outcome: StudioOperationOutcome = .succeeded
        defer {
            if hasSecurityScope { url.stopAccessingSecurityScopedResource() }
            finishOperation(operationKey, id: operationID, outcome: outcome)
        }
        do {
            try Task.checkCancellation()
            let existingRecords = try await service.listWindowsDriverSources()
            try Task.checkCancellation()
            let worker = Task.detached(priority: .userInitiated) {
                let inventory = try WindowsDriverInventory.inspect(url: url)
                let inspected = inventory.reviewRecord(displayHint: url.lastPathComponent, id: sourceID)
                let matchingRecords = existingRecords.filter {
                    $0.sourceKind == inspected.sourceKind
                        && $0.sourceSHA256 == inspected.sourceSHA256
                        && $0.sourceByteCount == inspected.sourceByteCount
                        && $0.infRecordCount == inspected.infRecordCount
                        && $0.executableRecordCount == inspected.executableRecordCount
                        && $0.architectureCount == inspected.architectureCount
                        && $0.hardwareIDCount == inspected.hardwareIDCount
                }
                let existing = matchingRecords.count == 1 ? matchingRecords.first : nil
                let record = existing ?? inspected
                let reference = try WindowsDriverPayloadImporter.importDirectory(
                    url, sourceID: record.id, libraryRoot: libraryRoot
                )
                try Task.checkCancellation()
                if let extractedSelection {
                    let manifest = try WindowsDriverPayloadImporter.resolveAndValidate(reference, libraryRoot: libraryRoot)
                    try extractedSelection.validateImportedManifest(manifest)
                    try Task.checkCancellation()
                }
                return (reference, record, existing != nil)
            }
            let (reference, record, reusesExisting) = try await withTaskCancellationHandler {
                try await worker.value
            } onCancel: {
                worker.cancel()
            }
            // Join the owned physical worker before releasing folder access;
            // late cancellation must not attach a prepared package to a draft.
            try Task.checkCancellation()
            try await refreshPrivilegedAuthorityBeforeMutation(action: "add a driver package")
            try Task.checkCancellation()
            if reusesExisting {
                guard try await service.listWindowsDriverSources().contains(record) else {
                    throw ServiceError.invalidConfiguration("The selected driver inventory changed while its package was prepared. Review the source and choose the package again.")
                }
            } else {
                try await service.upsertWindowsDriverSource(record)
            }
            try Task.checkCancellation()
            _ = windowsDriverSourceState.succeed(with: try await service.listWindowsDriverSources())
            try Task.checkCancellation()
            if let extractedSelection {
                let status = try await service.windowsServicingStatus()
                try Task.checkCancellation()
                guard status.extractedSources.contains(where: { StudioExtractedDriverPackageSelection.matches($0, extractedSelection.source) }) else {
                    throw WindowsServicingError.sourceChanged
                }
            }
            return reference
        } catch {
            outcome = .failed(error.localizedDescription)
            throw error
        }
    }

    // The first listing can restart a persisted queue. Once a listing has
    // succeeded, recovery has completed and ordinary reads can continue.
    private var canLoadDownloadsWhileUpdating: Bool {
        downloadsHaveUsableSnapshot || (!isAuthorizingUpdateCheck && !updateState.holdsLifecycleMaintenance)
    }

    var downloadSettingsListing: PXECore.DownloadListing? {
        downloadsHaveUsableSnapshot ? downloadListing : nil
    }

    var downloadSettingsRefreshAvailability: StudioControlAvailability {
        if isAuthorizingUpdateCheck { return .disabled(updateCheckHelp) }
        if updateState.holdsLifecycleMaintenance {
            return .disabled("Finish or dismiss the software update before refreshing downloads.")
        }
        if isMaintainingHelper { return .disabled("Wait for helper maintenance to finish.") }
        if isDownloadDomainBusy { return .disabled("Wait for the current download operation to finish.") }
        return .enabled("Reload the download catalog and history.")
    }

    // Settings has a single view-scoped load. Wait for eligibility without
    // polling or leaving a deferred recovery behind when the view closes.
    func refreshDownloadsForSettings() async {
        let hadSnapshot = downloadsHaveUsableSnapshot
        let readiness = Observations { self.downloadSettingsRefreshAvailability.isEnabled }
        for await ready in readiness {
            guard !Task.isCancelled else { return }
            guard ready, downloadSettingsRefreshAvailability.isEnabled else { continue }
            if hadSnapshot || !downloadsHaveUsableSnapshot {
                await loadDownloadListing(reportInterruption: true)
            }
            return
        }
    }

    func refreshDownloads() async {
        await loadDownloadListing(reportInterruption: false)
    }

    private func loadDownloadListing(reportInterruption: Bool) async {
        guard !Task.isCancelled, !isRefreshingDownloads, canLoadDownloadsWhileUpdating,
              !operations.hasActiveOperation(in: .download) else { return }
        downloadState.beginLoading()
        do {
            let listing = try await service.listDownloads()
            try Task.checkCancellation()
            downloadState.finishDownloadRefresh(listing)
            downloadFailure = downloadState.failure?.message
        } catch {
            // Leaving the pane cancels its task. A service interruption while
            // Settings is still visible needs a retry until the next good read.
            if Task.isCancelled || (!reportInterruption && error is CancellationError) {
                downloadState.cancelLoading()
                return
            }
            let message = error is CancellationError
                ? "The download catalog request was interrupted."
                : mapServiceError(error, action: "load downloads")
            downloadState.fail(message)
            downloadFailure = message
        }
    }

    func refreshDownloads() {
        Task { await refreshDownloads() }
    }

    @discardableResult
    func installUserTrustedDownloadSource(
        _ submittedRequest: PXECore.UserTrustedDownloadSourceInstallRequest
    ) async -> Bool {
        var request = submittedRequest
        request.expectedRevision = downloadListing.revision
        let operationKey = StudioOperationKey.download("source-install:\(request.sourceID.uuidString)")
        guard admitPrivilegedOperation("add a custom download source"),
              admitPrivilegedServiceAuthority("add a custom download source"),
              !isRefreshingDownloads,
              let operationID = beginOperation(operationKey, label: "Adding custom source…") else {
            return false
        }
        var outcome: StudioOperationOutcome = .succeeded
        defer { finishOperation(operationKey, id: operationID, outcome: outcome) }
        do {
            try request.validate()
            let result = try await service.installUserTrustedDownloadSource(request)
            if downloadState.succeed(with: result.listing, revision: result.listing.revision) {
                downloadFailure = nil
            }
            return true
        } catch {
            outcome = .failed(error.localizedDescription)
            let message = mapServiceError(error, action: "add the custom download source")
            downloadState.fail(message)
            downloadFailure = message
            presentedError = message
            return false
        }
    }

    @discardableResult
    func removeUserTrustedDownloadSource(providerID: String) async -> Bool {
        let operationKey = StudioOperationKey.download("source-remove:\(providerID)")
        guard admitPrivilegedOperation("remove a download source"),
              admitPrivilegedServiceAuthority("remove a download source"),
              !isRefreshingDownloads,
              let operationID = beginOperation(operationKey, label: "Removing download source…") else {
            return false
        }
        var outcome: StudioOperationOutcome = .succeeded
        defer { finishOperation(operationKey, id: operationID, outcome: outcome) }
        do {
            let prefix = PXECore.UserTrustedDownloadSourceInstallRequest.providerIDPrefix
            guard providerID.hasPrefix(prefix),
                  let sourceID = UUID(uuidString: String(providerID.dropFirst(prefix.count))) else {
                throw PXECore.DownloadProviderError.invalidManifest(
                    "The selected download source identity is invalid."
                )
            }
            let request = PXECore.UserTrustedDownloadSourceRemovalRequest(
                sourceID: sourceID,
                expectedRevision: downloadListing.revision
            )
            guard request.providerID == providerID else {
                throw PXECore.DownloadProviderError.invalidManifest(
                    "The selected download source identity is invalid."
                )
            }
            let result = try await service.removeUserTrustedDownloadSource(request)
            if downloadState.succeed(with: result.listing, revision: result.listing.revision) {
                downloadFailure = nil
            }
            return true
        } catch {
            outcome = .failed(error.localizedDescription)
            let message = mapServiceError(error, action: "remove the download source")
            downloadState.fail(message)
            downloadFailure = message
            presentedError = message
            return false
        }
    }

    func createDownload(
        provider: DownloadProviderManifest,
        artifact: DownloadProviderArtifact,
        automaticallyImport: Bool
    ) {
        let label = automaticallyImport
            ? "Queueing verified download and import…"
            : "Queueing verified download…"
        guard admitPrivilegedOperation("queue a download"),
              admitPrivilegedServiceAuthority("queue a download"),
              !isRefreshingDownloads,
              let operationID = beginOperation(.download(artifact.id), label: label) else { return }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(.download(artifact.id), id: operationID, outcome: outcome) }
            do {
                let result = try await service.createDownloadJob(.init(
                    providerID: provider.providerID,
                    providerVersion: provider.version,
                    artifactID: artifact.id,
                    destinationMode: automaticallyImport ? .managedLibrary : .downloadOnly,
                    automaticallyImport: automaticallyImport,
                    expectedRevision: downloadListing.revision
                ))
                if downloadState.succeed(with: result.listing, revision: result.listing.revision) {
                    downloadFailure = nil
                }
            } catch {
                outcome = .failed(error.localizedDescription)
                let message = mapServiceError(error, action: "queue the verified download")
                downloadState.fail(message)
                downloadFailure = message
                presentedError = message
            }
        }
    }

    func controlDownload(
        _ job: DownloadJob,
        action: DownloadJobControlAction,
        keepReusablePartial: Bool = false
    ) {
        let operationKey = StudioOperationKey.download(job.id.uuidString)
        guard admitPrivilegedOperation("change a download"),
              admitPrivilegedServiceAuthority("change a download"),
              !isRefreshingDownloads else { return }
        guard let request = downloadListing.controlRequest(
            for: job, action: action, keepReusablePartial: keepReusablePartial
        ) else {
            presentedError = "This download changed. Review its current status and retained files before removing its history."
            return
        }
        guard let operationID = beginOperation(operationKey, label: "Updating download…") else { return }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(operationKey, id: operationID, outcome: outcome) }
            do {
                let result = try await service.controlDownloadJob(request)
                if downloadState.succeed(with: result.listing, revision: result.listing.revision) {
                    downloadFailure = nil
                }
            } catch {
                outcome = .failed(error.localizedDescription)
                let message = mapServiceError(error, action: "update the download")
                downloadState.fail(message)
                downloadFailure = message
                presentedError = message
            }
        }
    }

    func showCompletedDownloadInFinder(_ jobID: UUID) async {
        guard canLoadDownloadsWhileUpdating, revealingDownloadIDs.insert(jobID).inserted else { return }
        defer { revealingDownloadIDs.remove(jobID) }
        do {
            let url = try await service.completedDownloadFileURL(for: jobID)
            try Task.checkCancellation()
            revealDownloadInFinder(url)
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            presentedError = "Could not reveal this download: \(error.localizedDescription)"
        }
    }

    func downloadedImageRevealAvailability(for jobID: UUID) -> StudioControlAvailability {
        guard let job = downloadListing.jobs.first(where: { $0.id == jobID }),
              job.state == .completed,
              let imageID = job.imageID else {
            return .disabled("This download has no imported library image.")
        }
        guard snapshot.images.contains(where: { $0.id == imageID }) else {
            return .disabled("The imported image is no longer in the library.")
        }
        return .enabled("Select this download's imported image in the Image Library.")
    }

    func showDownloadedImageInLibrary(_ jobID: UUID) {
        let availability = downloadedImageRevealAvailability(for: jobID)
        guard availability.isEnabled,
              let imageID = downloadListing.jobs.first(where: { $0.id == jobID })?.imageID else {
            presentedError = availability.help
            return
        }
        revealImage(imageID)
    }

    func installRecipePack(from url: URL, activateAfterInstall: Bool = true) {
        let operationKey = StudioOperationKey.recipePack("install:\(url.lastPathComponent)")
        guard admitPrivilegedOperation("install a recipe pack"),
              admitPrivilegedServiceAuthority("install a recipe pack"),
              !isRefreshingRecipePacks,
              let operationID = beginOperation(operationKey, label: "Verifying recipe pack…") else { return }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(operationKey, id: operationID, outcome: outcome) }
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                guard values.isRegularFile == true,
                      let byteCount = values.fileSize,
                      byteCount > 0,
                      byteCount < 2 * 1_024 * 1_024 else {
                    throw RecipePackError.archiveTooLarge
                }
                let archive = try JSONDecoder().decode(
                    RecipePackArchive.self,
                    from: Data(contentsOf: url, options: [.mappedIfSafe])
                )
                let result = try await service.installRecipePack(.init(
                    archive: archive,
                    activateAfterInstall: activateAfterInstall,
                    expectedRevision: recipePackListing.revision
                ))
                applyRecipePackMutation(result)
            } catch {
                outcome = .failed(error.localizedDescription)
                let message = mapServiceError(error, action: "install the recipe pack")
                recipePackState.fail(message)
                recipePackFailure = message
                presentedError = message
            }
        }
    }

    func activateRecipePack(_ record: RecipePackRecord) {
        performRecipePackMutation(targetID: record.id, action: "activate the recipe pack") {
            try await self.service.activateRecipePack(.init(
                packID: record.packID,
                version: record.version,
                expectedRevision: self.recipePackListing.revision
            ))
        }
    }

    func rollbackRecipePack() {
        performRecipePackMutation(targetID: "rollback", action: "roll back the recipe pack") {
            try await self.service.rollbackRecipePack(.init(
                expectedRevision: self.recipePackListing.revision
            ))
        }
    }

    func removeRecipePack(_ record: RecipePackRecord) {
        performRecipePackMutation(targetID: record.id, action: "remove the recipe pack") {
            try await self.service.removeRecipePack(.init(
                packID: record.packID,
                version: record.version,
                expectedRevision: self.recipePackListing.revision
            ))
        }
    }

    /// Creating this editor dependency is inert. Identity/key access starts only
    /// from its explicit controls, and a lease covers the whole physical call.
    func makeLocalRecipeSigningWorkflow(
        session: StudioRecipeAuthoringModel,
        repository: any LocalRecipeSigningIdentityRepository = KeychainLocalRecipeSigningIdentityRepository()
    ) -> StudioRecipeSigningWorkflow {
        let key = StudioOperationKey.recipePack("local-authoring")
        let environment = StudioRecipeSigningEnvironment(
            availability: { [weak self] requiresOffline in
                guard let self else { return .disabled("Reopen IPXease to continue authoring.") }
                if !self.canBeginPrivilegedOperation || self.isRecipePackDomainBusy {
                    return .disabled(self.recipePackManagementHelp)
                }
                if requiresOffline {
                    guard self.hasPrivilegedServiceAuthority else { return .disabled(self.recipePackManagementHelp) }
                    guard self.snapshot.phase == .offline, self.activeWorkCount == 0 else {
                        return .disabled("Stop PXE services and wait for active preparation before changing local recipe trust or installation.")
                    }
                }
                return .enabled(requiresOffline
                    ? "Review and explicitly change this exact local recipe while PXE is stopped."
                    : "Explicit local authoring; no automatic key creation, trust, installation or PXE Start.")
            },
            beginOperation: { [weak self] label, requiresOffline in
                guard let self,
                      self.admitPrivilegedOperation("continue local recipe authoring"),
                      !self.isRecipePackDomainBusy else {
                    throw ServiceError.invalidConfiguration("Wait for the current recipe operation to finish.")
                }
                if requiresOffline {
                    guard self.admitPrivilegedServiceAuthority("change local recipe trust"),
                          self.snapshot.phase == .offline, self.activeWorkCount == 0 else {
                        throw LocalRecipeTrustError.stopRequired
                    }
                }
                guard let id = self.beginOperation(key, label: label) else {
                    throw ServiceError.invalidConfiguration("Another recipe operation is already running.")
                }
                return id
            },
            finishOperation: { [weak self] id, outcome in
                self?.finishOperation(key, id: id, outcome: outcome)
            },
            listPacks: { [weak self] in
                guard let self else { throw LocalRecipeTrustError.staleReview }
                return try await self.service.listRecipePacks()
            },
            listTrust: { [weak self] in
                guard let self else { throw LocalRecipeTrustError.staleReview }
                return try await self.service.listLocalRecipeTrust()
            },
            approveTrust: { [weak self] request in
                guard let self else { throw LocalRecipeTrustError.staleReview }
                return try await self.service.approveLocalRecipeTrust(request)
            },
            revokeTrust: { [weak self] request in
                guard let self else { throw LocalRecipeTrustError.staleReview }
                let result = try await self.service.revokeLocalRecipeTrust(request)
                if let refreshed = try? await self.service.refreshSnapshot() { self.applySnapshot(refreshed) }
                return result
            },
            reapproveTrust: { [weak self] request in
                guard let self else { throw LocalRecipeTrustError.staleReview }
                let result = try await self.service.reapproveLocalRecipeTrust(request)
                if let refreshed = try? await self.service.refreshSnapshot() { self.applySnapshot(refreshed) }
                return result
            },
            install: { [weak self] request in
                guard let self else { throw LocalRecipeTrustError.staleReview }
                let result = try await self.service.installRecipePack(request)
                self.applyRecipePackMutation(result)
                return result
            },
            activate: { [weak self] request in
                guard let self else { throw LocalRecipeTrustError.staleReview }
                let result = try await self.service.activateRecipePack(request)
                self.applyRecipePackMutation(result)
                return result
            }
        )
        let version = SemanticVersion(StudioBuildInfo().version) ?? SemanticVersion("0.1.0")!
        return StudioRecipeSigningWorkflow(session: session, repository: repository,
            context: .init(appVersion: version), environment: environment)
    }

    private func performRecipePackMutation(
        targetID: String,
        action: String,
        operation: @escaping @MainActor () async throws -> RecipePackMutationResult
    ) {
        let operationKey = StudioOperationKey.recipePack(targetID)
        let label = action.prefix(1).uppercased() + action.dropFirst() + "…"
        guard admitPrivilegedOperation(action),
              admitPrivilegedServiceAuthority(action),
              !isRefreshingRecipePacks,
              let operationID = beginOperation(operationKey, label: label) else { return }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(operationKey, id: operationID, outcome: outcome) }
            do {
                applyRecipePackMutation(try await operation())
            } catch {
                outcome = .failed(error.localizedDescription)
                let message = mapServiceError(error, action: action)
                recipePackState.fail(message)
                recipePackFailure = message
                presentedError = message
            }
        }
    }

    private func applyRecipePackMutation(_ result: RecipePackMutationResult) {
        if recipePackState.succeed(with: result.listing, revision: result.listing.revision) {
            recipePackFailure = nil
        }
        if !result.demotedImageIDs.isEmpty {
            Task {
                if let refreshed = try? await service.refreshSnapshot() {
                    applySnapshot(refreshed)
                }
            }
        }
    }

    func refreshCatalogOperations() async {
        guard !Task.isCancelled, !isRefreshingCatalogOperations else { return }
        catalogOperationsState.beginLoading()
        do {
            let records = try await service.listCatalogOperations()
            try Task.checkCancellation()
            _ = catalogOperationsState.succeed(with: records)
        } catch {
            if Task.isCancelled || error is CancellationError {
                catalogOperationsState.cancelLoading()
                return
            }
            catalogOperationsState.fail(mapServiceError(error, action: "load catalog operation history"))
        }
    }

    func refreshLibraryTaxonomy(presentsError: Bool = false) async {
        guard !isRefreshingLibraryTaxonomy,
              !isTaxonomyOperationRunning,
              !isImageMetadataOperationRunning else { return }
        libraryTaxonomyState.beginLoading()
        do {
            libraryTaxonomyState.succeed(with: try await service.listLibraryTaxonomy())
        } catch {
            let message = mapServiceError(error, action: "load library categories and tags")
            libraryTaxonomyState.fail(message)
            if presentsError {
                presentedError = message
            }
        }
    }

    func refreshLibraryTaxonomy(presentsError: Bool = false) {
        Task { await refreshLibraryTaxonomy(presentsError: presentsError) }
    }

    func claimManagementOwner() {
        guard let operationID = beginOperation(.managementOwner, label: "Authorizing administrator access…") else { return }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(.managementOwner, id: operationID, outcome: outcome) }
            do {
                try await service.claimManagementOwner(proof: Data())
                hasManagementOwner = true
            } catch {
                outcome = .failed(error.localizedDescription)
                presentedError = mapServiceError(error, action: "administrator authorization")
            }
        }
    }

    private enum FolderLifecycleAction: Equatable { case start, reload, suspend }

    var supportsFolderObservation: Bool { folderObservationService != nil }
    func startFolderObservation() { _ = queueFolderLifecycle(.start) }
    func refreshFolderObservationForVolumeChange() {
        guard !folderObservationIsTerminating, !folderObservationDesiredSuspended else { return }
        _ = queueFolderLifecycle(.reload)
    }

    @discardableResult
    private func queueFolderLifecycle(_ action: FolderLifecycleAction) -> Task<Void, Never>? {
        guard let folderObservationService, !folderObservationIsTerminating,
              action == .suspend || !folderObservationDesiredSuspended else { return nil }
        let previous = folderObservationLifecycleTask
        let id = UUID()
        folderObservationLifecycleID = id
        let task = Task { @MainActor [weak self] in
            await previous?.value
            guard let self else { return }
            defer { if self.folderObservationLifecycleID == id { self.folderObservationLifecycleTask = nil } }
            guard !self.folderObservationIsTerminating,
                  action == .suspend || !self.folderObservationDesiredSuspended else { return }
            if action == .suspend {
                self.folderObservationPollTask?.cancel()
                self.folderObservationPollTask = nil
                await folderObservationService.suspendFolderObservation()
            } else {
                do {
                    if action == .start { try await folderObservationService.startFolderObservation() }
                    else { try await folderObservationService.reloadCommittedFolderSources() }
                    self.folderObservationNotice = nil
                    self.startFolderObservationPolling()
                } catch {
                    self.folderObservationNotice = "Folder observation could not resume: \(error.localizedDescription)"
                }
            }
            await self.refreshFolderObservationStatus()
        }
        folderObservationLifecycleTask = task
        return task
    }

    private func startFolderObservationPolling() {
        guard folderObservationPollTask == nil, folderObservationService != nil, !folderObservationIsTerminating else { return }
        folderObservationPollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, !self.folderObservationIsTerminating else { return }
                await self.refreshFolderObservationStatus()
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
    }

    func refreshFolderObservationStatus() async {
        guard let folderObservationService, !folderObservationIsTerminating else { return }
        let statuses = await folderObservationService.folderObservationStatuses()
        guard !Task.isCancelled, !folderObservationIsTerminating else { return }
        var observed: [UUID: PXECore.FolderSourceReconciliationStatus] = [:]
        for status in statuses { observed[status.sourceID] = status }
        folderObservationStatuses = observed
        if statuses.contains(where: { status in
            librarySources.first(where: { $0.id == status.sourceID })?.revision != status.sourceRevision
        }) { await refreshLibrarySources() }
        if let sourceID = folderBrowserSourceID, let source = librarySources.first(where: { $0.id == sourceID }) {
            let representedRevision = folderPageWindow.request?.sourceRevision ?? folderPageWindow.page?.sourceRevision
            if representedRevision != source.revision {
                browseFolderSource(sourceID, query: folderPageWindow.request?.query ?? folderPageWindow.query)
            }
        }
    }

    private func reloadFolderObservationAfterCommit() async {
        // A committed Save remains successful even if observation cannot reopen.
        await queueFolderLifecycle(.reload)?.value
    }

    func applyFolderSourceDraft(_ draft: StudioFolderSourceDraft) async throws -> StudioLibrarySource {
        guard !folderObservationIsTerminating, admitPrivilegedOperation("apply folder settings"),
              admitPrivilegedServiceAuthority("apply folder settings"), !isRefreshingLibrarySources,
              let current = librarySources.first(where: { $0.id == draft.baseline.id }) else {
            throw PXECore.LibrarySourceContractError.invalid("The saved folder is unavailable. Refresh its listing and try again.")
        }
        let submitted = try draft.materialized(current: current, at: currentDate())
        let key = StudioOperationKey.librarySource(current.id)
        guard let operationID = beginOperation(key, label: "Applying folder settings…") else {
            throw ServiceError.busy(retryAfterMilliseconds: 250)
        }
        var outcome: StudioOperationOutcome = .succeeded
        defer { finishOperation(key, id: operationID, outcome: outcome) }
        do {
            let listing = try await service.upsertLibrarySource(submitted)
            guard let saved = listing.sources.first(where: { $0.id == submitted.id }) else {
                throw PXECore.LibrarySourceContractError.invalid("The saved folder is missing from the commit receipt.")
            }
            applyLibrarySourceListing(listing)
            await reloadFolderObservationAfterCommit()
            return saved
        } catch {
            outcome = .failed(error.localizedDescription)
            recordLibrarySourceFailure(error, phase: .saving, sourceID: current.id)
            throw error
        }
    }

    func cancelFolderSourceScan(_ sourceID: UUID) {
        guard let status = folderObservationStatuses[sourceID], let generationID = status.generationID,
              let folderObservationService else { return }
        Task { @MainActor [weak self] in
            _ = await folderObservationService.cancelFolderSource(sourceID: sourceID,
                revision: status.sourceRevision, generationID: generationID)
            await self?.refreshFolderObservationStatus()
        }
    }

    func browseFolderSource(_ sourceID: UUID, query: String = "") {
        guard !folderObservationIsTerminating,
              let source = librarySources.first(where: { $0.id == sourceID }), folderObservationService != nil else { return }
        folderBrowserSourceID = sourceID
        requestFolderPage(folderPageWindow.first(sourceID: sourceID, revision: source.revision, query: query))
    }
    var folderPageMatchesCommittedSource: Bool {
        guard folderPageWindow.isCurrentContext, let sourceID = folderBrowserSourceID,
              let source = librarySources.first(where: { $0.id == sourceID }),
              let page = folderPageWindow.page else { return false }
        return page.sourceID == sourceID && page.sourceRevision == source.revision
    }
    var canGoNextFolderPage: Bool { folderPageMatchesCommittedSource && folderPageWindow.canGoNext }
    var canGoPreviousFolderPage: Bool { folderPageMatchesCommittedSource && folderPageWindow.canGoPrevious }
    func firstFolderPage() {
        guard !folderObservationIsTerminating, let sourceID = folderBrowserSourceID else { return }
        browseFolderSource(sourceID, query: folderPageWindow.request?.query ?? folderPageWindow.query)
    }
    func nextFolderPage() {
        guard !folderObservationIsTerminating, canGoNextFolderPage, let request = folderPageWindow.next() else { return }
        requestFolderPage(request)
    }
    func previousFolderPage() {
        guard !folderObservationIsTerminating, canGoPreviousFolderPage, let request = folderPageWindow.previous() else { return }
        requestFolderPage(request)
    }
    func retryFolderPage() {
        guard !folderObservationIsTerminating, let sourceID = folderBrowserSourceID,
              let source = librarySources.first(where: { $0.id == sourceID }),
              let priorRequest = folderPageWindow.request else { return }
        if priorRequest.sourceID != sourceID || priorRequest.sourceRevision != source.revision {
            // Preserve visible results, but never retry an obsolete authority.
            browseFolderSource(sourceID, query: priorRequest.query)
            return
        }
        guard let request = folderPageWindow.retry() else { return }
        requestFolderPage(request)
    }
    func closeFolderBrowser() {
        folderPageTask?.cancel()
        // Retain the physical read until it exits; a later request awaits it.
        folderPageWindow.cancelPending()
        folderBrowserSourceID = nil
    }
    private func requestFolderPage(_ request: StudioFolderPageRequest) {
        guard !folderObservationIsTerminating else { return }
        let previous = folderPageTask
        previous?.cancel()
        guard let folderObservationService else { return }
        folderPageTask = Task { @MainActor [weak self] in
            await previous?.value
            guard !Task.isCancelled, self?.folderObservationIsTerminating == false,
                  self?.folderPageWindow.request == request else { return }
            do {
                let page = try await folderObservationService.folderObservationPage(sourceID: request.sourceID,
                    revision: request.sourceRevision, cursor: request.cursor, query: request.query, limit: 256)
                guard !Task.isCancelled, let self, !self.folderObservationIsTerminating else { return }
                _ = self.folderPageWindow.accept(page, for: request)
            } catch {
                guard !Task.isCancelled, let self, !self.folderObservationIsTerminating else { return }
                _ = self.folderPageWindow.fail(error.localizedDescription, for: request)
            }
        }
    }
    func folderObservation(_ id: UUID) -> StudioDiscoveredLibraryImage? {
        if let page = folderPageWindow.page, let image = page.images.first(where: { $0.id == id }),
           let source = librarySources.first(where: { $0.id == image.sourceID }), source.revision == page.sourceRevision {
            return StudioDiscoveredLibraryImage(core: image, sourceName: source.name)
        }
        return discoveredLibraryImages.first(where: { $0.id == id })
    }

    func upsertLibrarySource(from folderURL: URL, replacing existingID: UUID? = nil) {
        let pickerGrantedAt = currentDate()
        guard !folderObservationIsTerminating, admitPrivilegedOperation("save a library source"),
              admitPrivilegedServiceAuthority("save a library source"),
              !isRefreshingLibrarySources else { return }
        guard let bookmark = try? folderURL.bookmarkData(
            options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
            includingResourceValuesForKeys: [.volumeIdentifierKey],
            relativeTo: nil
        ) else {
            presentedError = "Could not create a security-scoped folder grant."
            return
        }
        // Re-selecting an already configured folder is a normal recovery path
        // (for example after an onboarding retry). Reuse the authoritative
        // source identity when the opaque bookmark digest matches; sending a
        // fresh UUID would hit the daemon's unique bookmark index and surface
        // a misleading SQLite error instead of refreshing that folder.
        let matchingSourceID = existingID ?? librarySources.first {
            $0.bookmarkSHA256 == PXECore.LibrarySource.digest(bookmark)
        }?.id
        let source = source(from: folderURL, bookmark: bookmark, existingID: matchingSourceID)
        let operationKey = StudioOperationKey.librarySource(source.id)
        guard let operationID = beginOperation(operationKey, label: "Saving library source…") else { return }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(operationKey, id: operationID, outcome: outcome) }
            guard !folderObservationIsTerminating else { return }
            do {
                let listing = try await service.upsertLibrarySource(source)
                guard let persistedSource = listing.sources.first(where: { $0.id == source.id }) else {
                    throw PXECore.LibrarySourceContractError.invalid(
                        "The saved library source is missing from the authoritative response."
                    )
                }
                applyLibrarySourceListing(listing)
                await reloadFolderObservationAfterCommit()
                guard !folderObservationIsTerminating, persistedSource.isEnabled, !persistedSource.isAccessReleased,
                      persistedSource.accessPolicy == .askEveryTime, let folderObservationService else { return }
                do {
                    let grant = PXECore.FolderOneTimeAuthorization(source: persistedSource.asCore(), grantedAt: pickerGrantedAt)
                    _ = try await folderObservationService.refreshFolderSource(sourceID: persistedSource.id,
                        revision: persistedSource.revision, oneTime: grant)
                    await refreshFolderObservationStatus()
                } catch {
                    outcome = .failed(error.localizedDescription)
                    recordLibrarySourceFailure(error, phase: .scanning, sourceID: source.id)
                }
            } catch {
                outcome = .failed(error.localizedDescription)
                recordLibrarySourceFailure(error, phase: .saving, sourceID: source.id)
            }
        }
    }

    func librarySourceReviewFailure(_ reviewed: StudioLibrarySource) -> String? {
        // Reconnect can reuse both the saved ID and the display name.
        guard librarySources.first(where: { $0.id == reviewed.id }) == reviewed else {
            return "This ISO folder changed or was removed. Review the current folders and try again."
        }
        return nil
    }

    func removeLibrarySource(_ source: StudioLibrarySource) {
        if let reason = librarySourceReviewFailure(source) {
            presentedError = reason
            return
        }
        let sourceID = source.id
        let operationKey = StudioOperationKey.librarySource(sourceID)
        guard admitPrivilegedOperation("remove a library source"),
              admitPrivilegedServiceAuthority("remove a library source"),
              !isRefreshingLibrarySources,
              let operationID = beginOperation(operationKey, label: "Removing library source…") else { return }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(operationKey, id: operationID, outcome: outcome) }
            do {
                if let reason = librarySourceReviewFailure(source) {
                    outcome = .failed(reason)
                    presentedError = reason
                    return
                }
                let listing = try await service.removeLibrarySource(source)
                applyLibrarySourceListing(listing)
                if folderBrowserSourceID == sourceID { closeFolderBrowser() }
                await reloadFolderObservationAfterCommit()
            } catch {
                outcome = .failed(error.localizedDescription)
                recordLibrarySourceFailure(error, phase: .removing, sourceID: sourceID)
            }
        }
    }

    func releaseLibrarySource(_ reviewed: StudioLibrarySource) {
        if let reason = librarySourceReviewFailure(reviewed) {
            presentedError = reason
            return
        }
        updateLibrarySource(reviewed.id, reviewed: reviewed) { source in
            source.isAccessReleased = true
            source.isEnabled = false
            source.availability = .permissionDenied
            source.errorCode = "accessReleased"
            source.errorMessage = "Folder access released. Choose the folder again to relink this source."
            source.updatedAt = .now
        }
    }

    func setLibrarySourceAccessPolicy(
        _ sourceID: UUID,
        policy: StudioLibrarySourceAccessPolicy
    ) {
        updateLibrarySource(sourceID) { source in
            source.accessPolicy = policy
            source.isAccessReleased = false
            source.availability = .unknown
            source.errorCode = nil
            source.errorMessage = nil
            source.updatedAt = .now
        }
    }

    func pruneLibrarySourceDerivedCache(_ sourceID: UUID) {
        let operationKey = StudioOperationKey.librarySource(sourceID)
        guard admitPrivilegedOperation("prune derived source cache"),
              admitPrivilegedServiceAuthority("prune derived source cache"),
              !isRefreshingLibrarySources,
              let source = librarySources.first(where: { $0.id == sourceID }),
              let operationID = beginOperation(operationKey, label: "Pruning derived source cache…") else { return }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(operationKey, id: operationID, outcome: outcome) }
            do {
                let result = try await service.pruneLibrarySourceDerivedCache(source)
                librarySourceCacheNotice = result.cacheWasPresent
                    ? "Pruned \(result.prunedFileCount) derived-cache file\(result.prunedFileCount == 1 ? "" : "s") (\(result.prunedByteCount) bytes)."
                    : "No derived cache was present for \(source.name)."
                let storage = bootStorage
                Task { await storage.refreshAfterCachePrune() }
            } catch {
                outcome = .failed(error.localizedDescription)
                recordLibrarySourceFailure(error, phase: .saving, sourceID: sourceID)
            }
        }
    }

    func setLibrarySourceEnabled(_ sourceID: UUID, enabled: Bool) {
        updateLibrarySource(sourceID) { source in
            source.isEnabled = enabled
            source.availability = .unknown
            source.errorCode = nil
            source.errorMessage = nil
            source.updatedAt = .now
        }
    }

    func setLibrarySourceRecursive(_ sourceID: UUID, recursive: Bool) {
        updateLibrarySource(sourceID) { source in
            source.isRecursive = recursive
            source.availability = .unknown
            source.errorCode = nil
            source.errorMessage = nil
            source.updatedAt = .now
        }
    }

    func setLibrarySourcePatterns(
        _ sourceID: UUID,
        includePatterns: [String],
        excludePatterns: [String]
    ) {
        updateLibrarySource(sourceID) { source in
            source.includePatterns = includePatterns
            source.excludePatterns = excludePatterns
            source.availability = .unknown
            source.errorCode = nil
            source.errorMessage = nil
            source.updatedAt = .now
        }
    }

    func moveLibrarySource(_ sourceID: UUID, by offset: Int) {
        guard offset == -1 || offset == 1,
              let currentIndex = librarySources.firstIndex(where: { $0.id == sourceID }) else { return }
        let destinationIndex = currentIndex + offset
        guard librarySources.indices.contains(destinationIndex) else { return }
        updateLibrarySource(sourceID) { source in
            source.sortOrder = Int64(destinationIndex)
            source.updatedAt = .now
        }
    }

    private func updateLibrarySource(
        _ sourceID: UUID,
        reviewed: StudioLibrarySource? = nil,
        mutation: (inout StudioLibrarySource) -> Void
    ) {
        let operationKey = StudioOperationKey.librarySource(sourceID)
        guard admitPrivilegedOperation("update a library source"),
              admitPrivilegedServiceAuthority("update a library source"),
              !isRefreshingLibrarySources,
              var source = librarySources.first(where: { $0.id == sourceID }) else { return }
        mutation(&source)
        guard let operationID = beginOperation(operationKey, label: "Updating library source…") else { return }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(operationKey, id: operationID, outcome: outcome) }
            do {
                if let reviewed, let reason = librarySourceReviewFailure(reviewed) {
                    outcome = .failed(reason)
                    presentedError = reason
                    return
                }
                applyLibrarySourceListing(try await service.upsertLibrarySource(source))
                await reloadFolderObservationAfterCommit()
            } catch {
                outcome = .failed(error.localizedDescription)
                recordLibrarySourceFailure(error, phase: .saving, sourceID: sourceID)
            }
        }
    }

    func scanLibrarySource(_ sourceID: UUID) {
        guard !folderObservationIsTerminating, admitPrivilegedOperation("scan a library source"),
              admitPrivilegedServiceAuthority("scan a library source"), !isRefreshingLibrarySources,
              let source = librarySources.first(where: { $0.id == sourceID }), source.isEnabled else { return }
        guard source.accessPolicy == .persistedBookmark else {
            presentedError = "Choose Authorize & scan… to permit one scan of this folder."
            return
        }
        guard let folderObservationService else {
            presentedError = "Folder observation is unavailable through this service connection. Open the installed IPXease app."
            return
        }
        let key = StudioOperationKey.librarySource(sourceID)
        guard let operationID = beginOperation(key, label: "Requesting folder scan…") else { return }
        Task { @MainActor in
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(key, id: operationID, outcome: outcome) }
            guard !folderObservationIsTerminating else { return }
            do {
                _ = try await folderObservationService.refreshFolderSource(sourceID: sourceID, revision: source.revision, oneTime: nil)
                await refreshFolderObservationStatus()
            } catch {
                outcome = .failed(error.localizedDescription)
                recordLibrarySourceFailure(error, phase: .scanning, sourceID: sourceID)
            }
        }
    }

    func reconcileLibrarySourceObservation(_ observationID: UUID) {
        guard admitPrivilegedOperation("verify a discovered ISO"),
              admitPrivilegedServiceAuthority("verify a discovered ISO"),
              !isRefreshingLibrarySources,
              let observation = folderObservation(observationID),
              let source = librarySources.first(where: { $0.id == observation.sourceID }),
              source.isEnabled,
              observation.availability == .available || observation.availability == .changed else { return }
        let operationKey = StudioOperationKey.librarySource(source.id)
        guard let operationID = beginOperation(
            operationKey,
            label: "Verifying \(observation.filename)…"
        ) else { return }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(operationKey, id: operationID, outcome: outcome) }
            do {
                let result = try await service.reconcileLibrarySourceObservation(
                    source: source,
                    observation: observation
                )
                applyLibrarySourceObservationReconciliation(result)
                await refreshGemmaAssistancePolicyStatusAfterUse()
                // A verification can upgrade a metadata-fast (pending) card
                // in place; refresh the Image Library projection when the
                // disposition changed canonical images.
                if result.disposition == .upgradedVerification
                    || result.disposition == .attached {
                    do {
                        _ = applySnapshot(try await service.refreshSnapshot())
                    } catch {
                        recordLibrarySourcePostReconciliationRefreshFailure(
                            error,
                            sourceID: source.id
                        )
                    }
                }
                do {
                    applyLibrarySourceListing(try await service.listLibrarySources())
                } catch {
                    recordLibrarySourcePostReconciliationRefreshFailure(
                        error,
                        sourceID: source.id
                    )
                }
            } catch {
                outcome = .failed(error.localizedDescription)
                recordLibrarySourceFailure(
                    error,
                    phase: .reconciling,
                    sourceID: source.id
                )
            }
        }
    }

    /// The folder-source fast path: attaches the discovered ISO as a library
    /// reference immediately from the folder metadata (authority seal + byte
    /// count) with a pending-verification note; the exact content hash and
    /// the mounted-evidence classification upgrade the card later.
    func fastAddLibrarySourceObservationAsReference(_ observationID: UUID) {
        guard admitPrivilegedOperation("add a referenced ISO to the library"),
              admitPrivilegedServiceAuthority("add a referenced ISO to the library"),
              !isRefreshingLibrarySources,
              let observation = folderObservation(observationID),
              observation.identity == nil,
              let source = librarySources.first(where: { $0.id == observation.sourceID }),
              source.isEnabled,
              observation.availability == .available || observation.availability == .changed else { return }
        let operationKey = StudioOperationKey.librarySource(source.id)
        guard let operationID = beginOperation(
            operationKey,
            label: "Adding \(observation.filename) from folder metadata…"
        ) else { return }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(operationKey, id: operationID, outcome: outcome) }
            do {
                let result = try await service.addLibrarySourceObservationAsReference(
                    source: source,
                    observation: observation,
                    preferMetadataVerification: true
                )
                applyLibrarySourceObservationReconciliation(result)

                var projectionFailures: [String] = []
                do {
                    _ = applySnapshot(try await service.refreshSnapshot())
                } catch {
                    projectionFailures.append(
                        mapServiceError(error, action: "refresh the Image Library")
                    )
                }
                do {
                    applyLibrarySourceListing(try await service.listLibrarySources())
                } catch {
                    projectionFailures.append(
                        mapServiceError(error, action: "refresh ISO folders")
                    )
                }
                if !projectionFailures.isEmpty {
                    recordLibrarySourcePostAdmissionRefreshFailure(
                        projectionFailures,
                        sourceID: source.id
                    )
                }
            } catch {
                outcome = .failed(error.localizedDescription)
                recordLibrarySourceFailure(
                    error,
                    phase: .reconciling,
                    sourceID: source.id
                )
            }
        }
    }

    func addLibrarySourceObservationAsReference(_ observationID: UUID) {
        guard admitPrivilegedOperation("add a referenced ISO to the library"),
              admitPrivilegedServiceAuthority("add a referenced ISO to the library"),
              !isRefreshingLibrarySources,
              let observation = folderObservation(observationID),
              observation.identity?.state == .verifiedUnmatched,
              let source = librarySources.first(where: { $0.id == observation.sourceID }),
              source.isEnabled,
              observation.availability == .available || observation.availability == .changed else { return }
        let operationKey = StudioOperationKey.librarySource(source.id)
        guard let operationID = beginOperation(
            operationKey,
            label: "Adding \(observation.filename) as a reference…"
        ) else { return }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(operationKey, id: operationID, outcome: outcome) }
            do {
                let result = try await service.addLibrarySourceObservationAsReference(
                    source: source,
                    observation: observation,
                    preferMetadataVerification: false
                )
                applyLibrarySourceObservationReconciliation(result)
                await refreshGemmaAssistancePolicyStatusAfterUse()

                var projectionFailures: [String] = []
                do {
                    _ = applySnapshot(try await service.refreshSnapshot())
                } catch {
                    projectionFailures.append(
                        mapServiceError(error, action: "refresh the Image Library")
                    )
                }
                do {
                    applyLibrarySourceListing(try await service.listLibrarySources())
                } catch {
                    projectionFailures.append(
                        mapServiceError(error, action: "refresh ISO Folders")
                    )
                    librarySourceState.fail(
                        "The reference was added, but the latest ISO Folders state is stale."
                    )
                }
                if !projectionFailures.isEmpty {
                    recordLibrarySourcePostAdmissionRefreshFailure(
                        projectionFailures,
                        sourceID: source.id
                    )
                }
            } catch {
                outcome = .failed(error.localizedDescription)
                recordLibrarySourceFailure(
                    error,
                    phase: .addingReference,
                    sourceID: source.id
                )
            }
        }
    }

    func runDiagnostics() {
        guard diagnosticsLifecycleBlockReason == nil,
              admitPrivilegedOperation("run privileged diagnostics"),
              admitPrivilegedServiceAuthority("run privileged diagnostics") else { return }
        if !isOnline { refreshNetworkInterfaces() }
        guard
              let operationID = beginOperation(.diagnostics, label: "Running diagnostics…") else { return }
        let configuration = currentConfiguration
        let contextID = diagnosticsContextID
        let previousDiagnostics = snapshot.diagnostics
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(.diagnostics, id: operationID, outcome: outcome) }
            guard contextID == diagnosticsContextID else {
                outcome = .cancelled
                return
            }
            do {
                snapshot.diagnostics = snapshot.diagnostics.map { check in
                    if Self.isHelperDiagnostic(check.id, check.title) { return check }
                    var running = check
                    running.status = .running
                    return running
                }
                let result = try await service.runDiagnostics(configuration: configuration)
                guard contextID == diagnosticsContextID else {
                    outcome = .cancelled
                    return
                }
                guard configuration == currentConfiguration else {
                    invalidateConfigurationDiagnostics()
                    outcome = .cancelled
                    return
                }
                guard applySnapshot(result, completingPreflight: true), contextID == diagnosticsContextID,
                      hasCurrentConnectionEvidence else {
                    throw ServiceError.invalidConfiguration(
                        "Service status changed during preflight. Run checks again before starting."
                    )
                }
                diagnosticsConfigurationFingerprint = configuration.fingerprint
            } catch {
                guard contextID == diagnosticsContextID else {
                    outcome = .cancelled
                    return
                }
                outcome = .failed(error.localizedDescription)
                let message = mapServiceError(error, action: "run preflight diagnostics")
                if configuration == currentConfiguration {
                    let checks = snapshot.diagnostics.contains { $0.status == .running }
                        ? previousDiagnostics : snapshot.diagnostics
                    snapshot.diagnostics = checks.filter {
                        $0.id != Self.diagnosticRunFailureID && $0.status != .running
                    } + [
                        StudioDiagnosticCheck(
                            id: Self.diagnosticRunFailureID,
                            title: "Preflight run",
                            detail: message,
                            remediation: "Reconnect the helper and run all checks again.",
                            symbol: "stethoscope",
                            status: .failed
                        ),
                    ]
                    diagnosticsConfigurationFingerprint = configuration.fingerprint
                } else {
                    invalidateConfigurationDiagnostics()
                }
                presentedError = message
            }
        }
    }

    private func source(from folderURL: URL, bookmark: Data, existingID: UUID?) -> StudioLibrarySource {
        let values = try? folderURL.resourceValues(forKeys: [.volumeIdentifierKey])
        let sourceName = folderURL.lastPathComponent.isEmpty ? folderURL.path : folderURL.lastPathComponent
        let prior = existingID.flatMap { id in librarySources.first(where: { $0.id == id }) }
        return StudioLibrarySource(
            id: prior?.id ?? UUID(),
            name: prior?.name ?? sourceName,
            isEnabled: prior?.isEnabled ?? true,
            bookmarkData: bookmark,
            bookmarkSHA256: PXECore.LibrarySource.digest(bookmark),
            folderDisplayHint: sourceName,
            isRecursive: prior?.isRecursive ?? false,
            includePatterns: prior?.includePatterns ?? ["*.iso"],
            excludePatterns: prior?.excludePatterns ?? [],
            createdAt: prior?.createdAt ?? Date(),
            updatedAt: Date(),
            lastScanAttemptedAt: prior?.lastScanAttemptedAt,
            lastScanSucceededAt: prior?.lastScanSucceededAt,
            availability: .unknown,
            volumeIdentifierHint: values?.volumeIdentifier.map { String(describing: $0) },
            accessPolicy: prior?.accessPolicy ?? .persistedBookmark,
            isAccessReleased: false,
            sortOrder: prior?.sortOrder,
            revision: prior?.revision ?? 1
        )
    }

    private func applyLibrarySourceListing(_ listing: StudioLibrarySourceListing) {
        librarySourceState.succeed(with: listing)
        librarySourceFailure = nil
    }

    /// Scan commits intentionally return only the scanned source and its bounded
    /// observations. Merge that authoritative slice so scanning one of several
    /// folders cannot discard unrelated cached sources or observations.
    func applyLibrarySourceScanListing(
        _ listing: StudioLibrarySourceListing,
        sourceID: UUID
    ) {
        var merged = librarySourceState.value
        for source in listing.sources where source.id == sourceID {
            if let index = merged.sources.firstIndex(where: { $0.id == sourceID }) {
                merged.sources[index] = source
            } else {
                merged.sources.append(source)
            }
        }
        merged.discoveredImages.removeAll { $0.sourceID == sourceID }
        merged.discoveredImages.append(contentsOf: listing.discoveredImages.filter { $0.sourceID == sourceID })
        let mustPreserveFailure = librarySourceFailure.map { failure in
            failure.phase == .listing
                || (failure.sourceID != nil && failure.sourceID != sourceID)
        } ?? false
        if mustPreserveFailure, librarySourceState.failure != nil {
            librarySourceState.value = merged
        } else {
            librarySourceState.succeed(with: merged)
            librarySourceFailure = nil
        }
    }

    private func applyLibrarySourceObservationReconciliation(
        _ result: PXECore.LibrarySourceObservationReconciliationResult
    ) {
        var listing = librarySourceState.value
        if let sourceIndex = listing.sources.firstIndex(where: { $0.id == result.sourceID }) {
            listing.sources[sourceIndex].revision = result.sourceRevision
            listing.sources[sourceIndex].updatedAt = result.verifiedAt
        }
        if let observationIndex = listing.discoveredImages.firstIndex(where: {
            $0.id == result.observationID && $0.sourceID == result.sourceID
        }) {
            listing.discoveredImages[observationIndex].identity = result.identity
        }
        librarySourceState.succeed(with: listing, observedAt: result.verifiedAt)
        librarySourceFailure = nil
    }

    private func recordLibrarySourcePostReconciliationRefreshFailure(
        _ error: any Error,
        sourceID: UUID
    ) {
        let message = "ISO identity was verified, but the latest folder listing could not be refreshed: \(mapServiceError(error, action: "refresh ISO folders"))"
        librarySourceState.fail(message)
        librarySourceFailure = StudioLibrarySourceFailure(
            sourceID: sourceID,
            phase: .listing,
            message: message,
            isRetryable: true,
            recoverySuggestion: "The verified identity is retained. Refresh ISO Folders when the helper connection is available."
        )
    }

    private func recordLibrarySourcePostAdmissionRefreshFailure(
        _ failures: [String],
        sourceID: UUID
    ) {
        let message = "Reference was added, but the latest Image Library or ISO Folders state could not be refreshed: \(failures.joined(separator: " "))"
        librarySourceFailure = StudioLibrarySourceFailure(
            sourceID: sourceID,
            phase: .listing,
            message: message,
            isRetryable: true,
            recoverySuggestion: "The referenced library entry is retained. Refresh the Image Library and ISO Folders when the helper connection is available."
        )
        presentedError = message
    }

    func saveImageCategory(
        _ category: PXECore.ImageCategory,
        completion: ((Bool) -> Void)? = nil
    ) {
        let operationKey = StudioOperationKey.taxonomy(category.id)
        guard admitPrivilegedOperation("save an image category"),
              admitPrivilegedServiceAuthority("save an image category"),
              !isRefreshingLibraryTaxonomy,
              !isImageMetadataOperationRunning,
              !isTaxonomyOperationRunning else {
            completion?(false)
            return
        }
        guard let operationID = beginOperation(operationKey, label: "Saving image category…") else {
            presentedError = "This image category is already being updated."
            completion?(false)
            return
        }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(operationKey, id: operationID, outcome: outcome) }
            do {
                libraryTaxonomyState.succeed(with: try await service.upsertImageCategory(category))
                completion?(true)
            } catch {
                outcome = .failed(error.localizedDescription)
                let message = mapServiceError(error, action: "save the image category")
                libraryTaxonomyState.fail(message)
                presentedError = message
                completion?(false)
            }
        }
    }

    func deleteImageCategory(_ id: UUID) {
        let operationKey = StudioOperationKey.taxonomy(id)
        guard admitPrivilegedOperation("remove an image category"),
              admitPrivilegedServiceAuthority("remove an image category"),
              !isRefreshingLibraryTaxonomy,
              !isImageMetadataOperationRunning,
              let operationID = beginOperation(operationKey, label: "Removing image category…") else { return }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(operationKey, id: operationID, outcome: outcome) }
            do {
                libraryTaxonomyState.succeed(with: try await service.removeImageCategory(id))
            } catch {
                outcome = .failed(error.localizedDescription)
                let message = mapServiceError(error, action: "remove the image category")
                libraryTaxonomyState.fail(message)
                presentedError = message
            }
        }
    }

    func saveImageTag(
        _ tag: PXECore.ImageTag,
        completion: ((Bool) -> Void)? = nil
    ) {
        let operationKey = StudioOperationKey.taxonomy(tag.id)
        guard admitPrivilegedOperation("save an image tag"),
              admitPrivilegedServiceAuthority("save an image tag"),
              !isRefreshingLibraryTaxonomy,
              !isImageMetadataOperationRunning,
              !isTaxonomyOperationRunning else {
            completion?(false)
            return
        }
        guard let operationID = beginOperation(operationKey, label: "Saving image tag…") else {
            presentedError = "This image tag is already being updated."
            completion?(false)
            return
        }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(operationKey, id: operationID, outcome: outcome) }
            do {
                libraryTaxonomyState.succeed(with: try await service.upsertImageTag(tag))
                completion?(true)
            } catch {
                outcome = .failed(error.localizedDescription)
                let message = mapServiceError(error, action: "save the image tag")
                libraryTaxonomyState.fail(message)
                presentedError = message
                completion?(false)
            }
        }
    }

    func deleteImageTag(_ id: UUID) {
        let operationKey = StudioOperationKey.taxonomy(id)
        guard admitPrivilegedOperation("remove an image tag"),
              admitPrivilegedServiceAuthority("remove an image tag"),
              !isRefreshingLibraryTaxonomy,
              !isImageMetadataOperationRunning,
              let operationID = beginOperation(operationKey, label: "Removing image tag…") else { return }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(operationKey, id: operationID, outcome: outcome) }
            do {
                libraryTaxonomyState.succeed(with: try await service.removeImageTag(id))
            } catch {
                outcome = .failed(error.localizedDescription)
                let message = mapServiceError(error, action: "remove the image tag")
                libraryTaxonomyState.fail(message)
                presentedError = message
            }
        }
    }

    func applyImageMetadataBulk(_ request: PXECore.ImageMetadataBulkRequest) {
        guard !isPresentingCachedCatalog else {
            presentedError = cachedCatalogHelp
            return
        }
        guard admitPrivilegedOperation("organize image metadata"),
              admitPrivilegedServiceAuthority("organize image metadata"),
              !isRefreshingLibraryTaxonomy,
              !isTaxonomyOperationRunning,
              let operationID = beginOperation(.imageMetadata, label: "Organizing selected images…") else { return }
        bulkImageMetadataResult = nil
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(.imageMetadata, id: operationID, outcome: outcome) }
            do {
                bulkImageMetadataResult = try await service.applyImageMetadataBulk(request)
                libraryTaxonomyState.succeed(with: try await service.listLibraryTaxonomy())
                let visibleIDs = Set(snapshot.images.map(\.id))
                selectedImageIDs.formIntersection(visibleIDs)
            } catch {
                outcome = .failed(error.localizedDescription)
                let message = mapServiceError(error, action: "organize selected images")
                libraryTaxonomyState.fail(message)
                presentedError = message
            }
        }
    }

    func categoryIDs(for imageID: UUID) -> Set<UUID> {
        Set(libraryTaxonomy.categoryMemberships.lazy.filter { $0.imageID == imageID }.map(\.categoryID))
    }

    func tagIDs(for imageID: UUID) -> Set<UUID> {
        Set(libraryTaxonomy.tagMemberships.lazy.filter { $0.imageID == imageID }.map(\.tagID))
    }

    private func recordLibrarySourceFailure(
        _ error: any Error,
        phase: StudioLibrarySourceFailurePhase,
        sourceID: UUID? = nil,
        presentsError: Bool = true
    ) {
        let action = librarySourceAction(for: phase)
        let message = "Could not \(action): \(mapServiceError(error, action: action))"
        let recovery: String
        if usesPrivilegedService && helperStatus != .enabled {
            recovery = "Register and approve the privileged helper, then retry."
        } else if isManagementAuthorizationFailure(error) {
            recovery = "Open Security settings and claim or transfer the management owner, then retry."
        } else if let accessError = error as? LibrarySourceAccessError {
            recovery = librarySourceRecovery(for: accessError)
        } else {
            recovery = "Keep the current listing and retry when the helper connection is available."
        }
        librarySourceFailure = StudioLibrarySourceFailure(
            sourceID: sourceID,
            phase: phase,
            message: message,
            isRetryable: true,
            recoverySuggestion: recovery
        )
        librarySourceState.fail(message)
        if presentsError {
            presentedError = "\(message) \(recovery)"
        }
    }

    func recordLibrarySourceScanFailure(_ result: PXECore.LibrarySourceScanResult) {
        let message = result.errorMessage ?? "The library source scan did not complete."
        let recovery: String
        let retryable: Bool
        switch result.availability {
        case .staleBookmark:
            recovery = "Repair the saved folder bookmark, then scan again."
            retryable = false
        case .permissionDenied:
            recovery = "Restore read access or replace the folder grant, then scan again."
            retryable = false
        case .unavailable:
            recovery = "Reconnect the source volume, then scan again."
            retryable = true
        case .volumeMissing:
            recovery = "Reconnect the source volume, then scan again."
            retryable = true
        case .failed:
            recovery = "Review the source error and retry the scan."
            retryable = true
        case .unknown, .available:
            recovery = "Review the source and retry the scan."
            retryable = true
        }
        librarySourceFailure = StudioLibrarySourceFailure(
            sourceID: result.sourceID,
            phase: .scanning,
            message: message,
            isRetryable: retryable,
            recoverySuggestion: recovery
        )
        librarySourceState.fail(message)
        presentedError = "\(message) \(recovery)"
    }

    private func librarySourceAction(for phase: StudioLibrarySourceFailurePhase) -> String {
        switch phase {
        case .listing: "load library sources"
        case .saving: "save source"
        case .removing: "remove source"
        case .scanning: "scan source"
        case .reconciling: "verify discovered ISO identity"
        case .addingReference: "add discovered ISO as a reference"
        }
    }

    private func librarySourceRecovery(for error: LibrarySourceAccessError) -> String {
        switch error {
        case .staleBookmark:
            "Repair the saved folder bookmark, then retry."
        case .permissionDenied:
            "Restore read access or replace the folder grant, then retry."
        case .volumeMissing:
            "Reconnect the source volume, then retry."
        case .unavailable:
            "Keep the current listing and retry when the source is available."
        }
    }

    private func mapServiceError(_ error: Error, action: String) -> String {
        switch classifyPrivilegedServiceFailure(error) {
        case .authorization:
            hasManagementOwner = false
        case .unavailable:
            snapshot.markConnectionUnavailable(
                at: currentDate(),
                reason: "The privileged helper could not be reached."
            )
        case .interrupted:
            if snapshot.connectionState == .available {
                snapshot.markConnectionStale(at: currentDate())
            }
        case .operation:
            break
        }
        if let recipePackError = error as? RecipePackError {
            return recipePackError.description
        }
        if let responseError = error as? PXECore.ServiceErrorDTO {
            switch responseError.code {
            case "managementOwnerMismatch":
                return "The authenticated local account is not authorized for this operation."
            case "busy":
                if let retry = responseError.retryAfterMilliseconds {
                    return "IPXease is busy. Retry in \(max(retry, 1)) ms."
                }
                return responseError.message
            default:
                return responseError.message
            }
        }
        if let serviceError = error as? ServiceError {
            switch serviceError {
            case .managementOwnerMismatch:
                hasManagementOwner = false
                return "The authenticated local account is not authorized for this operation."
            case .catalogCorrupt(let message):
                return "The catalog database is invalid: \(message)"
            case .busy(let retryAfterMilliseconds):
                return "IPXease is busy. Retry in \(max(retryAfterMilliseconds, 1)) ms."
            default:
                return serviceError.localizedDescription
            }
        }

        let localized = error.localizedDescription
        if localized.localizedCaseInsensitiveContains("administrat") {
            hasManagementOwner = false
            return "Administrator authorization is required for \(action)."
        }
        return localized
    }

    private func classifyPrivilegedServiceFailure(_ error: Error) -> PrivilegedServiceFailureKind {
        if let responseError = error as? PXECore.ServiceErrorDTO {
            switch responseError.code {
            case "managementOwnerMismatch":
                return .authorization
            case "helperUnavailable", "connectionInvalidated", "connectionUnavailable":
                return .unavailable
            case "deadlineExceeded", "connectionInterrupted":
                return .interrupted
            default:
                return .operation
            }
        }
        if let studioError = error as? StudioServiceError {
            switch studioError {
            case .helperUnavailable, .gemmaAssistanceUnavailable, .gemmaImageIdentificationUnavailable,
                 .bootStorageStatusUnavailable:
                return .unavailable
            case .invalidImage, .profileUnavailable, .completedDownloadAccessUnavailable:
                return .operation
            }
        }
        if let serviceError = error as? ServiceError {
            switch serviceError {
            case .managementOwnerMismatch:
                return .authorization
            case .invalidConfiguration(let message)
                where message.localizedCaseInsensitiveContains("helper")
                    && (message.localizedCaseInsensitiveContains("unavailable")
                        || message.localizedCaseInsensitiveContains("no response")):
                return .unavailable
            default:
                return .operation
            }
        }
        if let contractError = error as? DaemonXPCContractError,
           contractError == .deadlineExceeded {
            return .interrupted
        }
        let nsError = error as NSError
        if nsError.domain == "dev.pxestudio.xpc" {
            return .interrupted
        }
        if nsError.domain == NSCocoaErrorDomain, [4097, 4099].contains(nsError.code) {
            return .interrupted
        }
        return .operation
    }

    private func isManagementAuthorizationFailure(_ error: Error) -> Bool {
        classifyPrivilegedServiceFailure(error) == .authorization
    }

    func setProfileEnabled(_ id: UUID, enabled: Bool) {
        let operationKey = StudioOperationKey.profile(id)
        guard canEditProfiles, !isProfileOrderRunning,
              let profile = snapshot.profiles.first(where: { $0.id == id }) else { return }
        if enabled, let reason = StudioProfileWorkflowPresentation.driverDeliveryBlockReason(
            image: snapshot.images.first { $0.id == profile.imageID },
            sourceMode: profile.windowsSMBMode, customization: profile.customization
        ) {
            presentedError = reason
            return
        }
        let label = enabled ? "Enabling boot profile…" : "Disabling boot profile…"
        guard let operationID = beginOperation(operationKey, label: label) else { return }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(operationKey, id: operationID, outcome: outcome) }
            do {
                applySnapshot(try await service.setProfileEnabled(id, enabled: enabled))
            } catch {
                outcome = .failed(error.localizedDescription)
                presentedError = mapServiceError(error, action: "update the boot profile")
            }
        }
    }

    func makeDefaultProfile(_ id: UUID) {
        let operationKey = StudioOperationKey.profile(id)
        guard canEditProfiles, !isProfileOrderRunning,
              let profile = snapshot.profiles.first(where: { $0.id == id }) else { return }
        if let reason = StudioProfileWorkflowPresentation.driverDeliveryBlockReason(
            image: snapshot.images.first { $0.id == profile.imageID },
            sourceMode: profile.windowsSMBMode, customization: profile.customization
        ) {
            presentedError = reason
            return
        }
        guard let operationID = beginOperation(
            operationKey,
            label: "Updating the default boot profile…"
        ) else { return }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(operationKey, id: operationID, outcome: outcome) }
            do {
                applySnapshot(try await service.makeDefaultProfile(id))
            } catch {
                outcome = .failed(error.localizedDescription)
                presentedError = mapServiceError(error, action: "set the default boot profile")
            }
        }
    }

    func saveProfile(
        _ profile: PXECore.BootProfile,
        completion: ((Bool) -> Void)? = nil
    ) {
        let operationKey = StudioOperationKey.profile(profile.id)
        guard canEditProfiles, !isProfileOrderRunning else {
            completion?(false)
            return
        }
        if !isProfileOperationRunning(profile.id), let reason = profileDriverSaveBlockReason(for: profile) {
            presentedError = reason
            completion?(false)
            return
        }
        guard let operationID = beginOperation(operationKey, label: "Saving boot profile…") else {
            presentedError = "This boot profile is already being updated."
            completion?(false)
            return
        }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(operationKey, id: operationID, outcome: outcome) }
            do {
                let response = try await service.upsertProfile(profile)
                applySnapshot(response)
                guard let confirmed = response.profiles.first(where: { $0.id == profile.id }),
                      snapshot.profiles.contains(where: {
                          $0.id == profile.id && $0.revision >= confirmed.revision
                      }) else {
                    let message = "IPXease could not confirm the saved profile in the latest service revision."
                    outcome = .failed(message)
                    presentedError = message
                    completion?(false)
                    return
                }
                selectedProfileID = profile.id
                completion?(true)
            } catch {
                outcome = .failed(error.localizedDescription)
                presentedError = mapServiceError(error, action: "save the boot profile")
                completion?(false)
            }
        }
    }

    func deleteProfile(_ profile: StudioBootProfile) {
        let operationKey = StudioOperationKey.profile(profile.id)
        guard canEditProfiles, !isProfileOrderRunning,
              let operationID = beginOperation(operationKey, label: "Deleting boot profile…") else { return }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(operationKey, id: operationID, outcome: outcome) }
            do {
                // A new row can reuse the reviewed UUID and revision after deletion.
                guard snapshot.profiles.first(where: { $0.id == profile.id }) == profile else {
                    let message = "This boot profile changed or was removed. Review the current profiles before deleting."
                    outcome = .failed(message)
                    presentedError = message
                    return
                }
                let response = try await service.removeProfile(id: profile.id, expectedRevision: profile.revision)
                // Snapshot application reconciles selection. The separately
                // published menu may still point at an older generation.
                applySnapshot(response)
                guard !response.profiles.contains(where: { $0.id == profile.id }),
                      !snapshot.profiles.contains(where: { $0.id == profile.id }) else {
                    let message = "IPXease could not confirm deletion in the latest catalog. Refresh and review the profiles."
                    outcome = .failed(message)
                    presentedError = message
                    return
                }
            } catch {
                outcome = .failed(error.localizedDescription)
                presentedError = mapServiceError(error, action: "delete the boot profile")
            }
        }
    }

    func moveProfile(_ id: UUID, direction: Int) {
        guard canReorderProfiles, !isAnyProfileOperationRunning else { return }
        guard let source = snapshot.profiles.firstIndex(where: { $0.id == id }) else { return }
        let destination = source + direction
        guard snapshot.profiles.indices.contains(destination) else { return }
        var ordered = snapshot.profiles
        ordered.swapAt(source, destination)
        commitProfileOrder(ordered)
    }

    func moveProfiles(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        guard canReorderProfiles,
              !isAnyProfileOperationRunning,
              !offsets.isEmpty else { return }
        var ordered = snapshot.profiles
        let moved = offsets.sorted().map { ordered[$0] }
        for index in offsets.sorted(by: >) {
            ordered.remove(at: index)
        }
        let removedBeforeDestination = offsets.filter { $0 < destination }.count
        let insertionIndex = max(0, min(ordered.count, destination - removedBeforeDestination))
        ordered.insert(contentsOf: moved, at: insertionIndex)
        commitProfileOrder(ordered)
    }

    private func commitProfileOrder(_ profiles: [StudioBootProfile]) {
        let order = PXECore.BootProfileOrder(entries: profiles.map {
            .init(id: $0.id, expectedRevision: $0.revision)
        })
        guard let operationID = beginOperation(
            .profileOrder,
            label: "Reordering boot profiles…"
        ) else { return }
        Task {
            var outcome: StudioOperationOutcome = .succeeded
            defer { finishOperation(.profileOrder, id: operationID, outcome: outcome) }
            do {
                applySnapshot(try await service.reorderProfiles(order))
            } catch {
                outcome = .failed(error.localizedDescription)
                presentedError = mapServiceError(error, action: "reorder boot profiles")
            }
        }
    }

    func refreshHelperStatus() {
        helperStatus = helperRegistration.status
        guard usesPrivilegedService || usesPrivilegedRunner else {
            snapshot.diagnostics.removeAll { $0.id == Self.helperDiagnosticID }
            return
        }
        let lifecycleName = usesPrivilegedService ? "privileged helper" : "privileged data-plane runner"
        let packageName = usesPrivilegedService ? "privileged-helper package" : "privileged-runner package"
        let diagnosticTitle = usesPrivilegedService ? "Privileged helper" : "Privileged data-plane runner"
        let detail: String
        let status: StudioDiagnosticStatus
        switch helperStatus {
        case .enabled:
            detail = usesPrivilegedService
                ? "The signed privileged helper registration is enabled. Connection and management ownership are verified separately."
                : "The privileged data-plane runner is enabled. The catalog and profiles remain in-process; runner service evidence is verified separately."
            status = .passed
        case .requiresApproval:
            detail = "macOS requires approval in Login Items before the \(lifecycleName) can run."
            status = .warning
        case .notRegistered:
            detail = "The \(lifecycleName) has not been registered."
            status = .warning
        case .notFound:
            detail = "macOS cannot find an enabled \(lifecycleName) for this app. Install or repair the supported \(packageName) before starting PXE services."
            status = .warning
        }

        let remediation: String? = switch helperStatus {
        case .requiresApproval:
            "Approve IPXease in System Settings → General → Login Items."
        case .notFound:
            "Install or repair the supported \(packageName) for this app build."
        case .enabled, .notRegistered:
            nil
        }

        if let index = snapshot.diagnostics.firstIndex(where: {
            Self.isHelperDiagnostic($0.id, $0.title)
        }) {
            snapshot.diagnostics[index].title = diagnosticTitle
            snapshot.diagnostics[index].detail = detail
            snapshot.diagnostics[index].remediation = remediation
            snapshot.diagnostics[index].status = status
        } else {
            snapshot.diagnostics.append(
                StudioDiagnosticCheck(
                    id: Self.helperDiagnosticID,
                    title: diagnosticTitle,
                    detail: detail,
                    remediation: remediation,
                    symbol: "lock.shield",
                    status: status
                )
            )
        }
        if helperStatus != .enabled {
            if usesPrivilegedService, snapshot.connectionState != .unavailable {
                snapshot.markConnectionUnavailable(
                    at: Date(),
                    reason: "The privileged helper is not connected."
                )
            } else if usesPrivilegedRunner {
                markPrivilegedRunnerUnavailable(
                    reason: "The privileged data-plane runner is not enabled."
                )
            }
        }
    }

    private func markPrivilegedRunnerUnavailable(reason: String) {
        let now = currentDate()
        for kind in [StudioServiceKind.proxyDHCP, .tftp] {
            let unavailable = StudioServiceState(
                kind: kind,
                lifecycle: .unavailable,
                processIdentifier: nil,
                bindEndpoints: [],
                observedAt: now,
                lastTransitionAt: nil,
                lastError: reason,
                activeGeneration: nil,
                healthEvidence: [PXECore.ServiceHealthEvidence(
                    kind: .notObserved,
                    summary: reason,
                    observedAt: now
                )],
                observationAvailability: .unavailable
            )
            if let index = snapshot.services.firstIndex(where: { $0.kind == kind }) {
                snapshot.services[index] = unavailable
            } else {
                snapshot.services.append(unavailable)
            }
        }
        snapshot.phase = .degraded
        snapshot.statusMessage = reason
    }

    private func suspendServiceObservation(_ state: ServiceObservationState) {
        serviceObservationState = state
        invalidateUpdateAdmission()
        invalidateConfigurationDiagnostics()
        needsFollowUpSnapshotReconciliation = false
        hasManagementOwner = false
        heartbeatTask?.cancel()
        heartbeatTask = nil
    }

    func reconcileServiceState() {
        let observation = serviceObservationState
        guard case .active = observation,
              !usesPrivilegedService || helperStatus == .enabled else { return }
        if isReconcilingSnapshot {
            needsFollowUpSnapshotReconciliation = true
            return
        }
        isReconcilingSnapshot = true
        if isPresentingCachedCatalog { requestedCachedCatalogRefresh = true }
        Task {
            defer {
                isReconcilingSnapshot = false
                if needsFollowUpSnapshotReconciliation {
                    needsFollowUpSnapshotReconciliation = false
                    reconcileServiceState()
                }
            }
            // A pre-sleep request can resume after a fresh wake observation.
            // Keep the queued wake refresh, but discard either kind of old reply.
            guard observation == serviceObservationState else { return }
            do {
                let refreshed = try await service.refreshSnapshot()
                guard observation == serviceObservationState,
                      !usesPrivilegedService || helperStatus == .enabled,
                      applySnapshot(refreshed), hasCurrentConnectionEvidence else { return }
                if snapshot.phase == .online {
                    if snapshot.selectedInterface != "—" { interfaceName = snapshot.selectedInterface }
                    if snapshot.serverAddress != "Not configured" { serverAddress = snapshot.serverAddress }
                }
                hasManagementOwner = true
                heartbeatFailureCount = 0
            } catch is CancellationError {
                return
            } catch {
                guard observation == serviceObservationState else { return }
                let failureKind = classifyPrivilegedServiceFailure(error)
                if failureKind == .authorization {
                    hasManagementOwner = false
                }
                // Registration can be enabled while launchd is still activating the
                // helper. Preserve the last observation as stale rather than
                // reporting cached services as healthy.
                if failureKind == .unavailable {
                    snapshot.markConnectionUnavailable(
                        at: currentDate(),
                        reason: "The privileged helper could not be reached."
                    )
                } else if failureKind == .interrupted || failureKind == .operation,
                          snapshot.connectionState == .available {
                    snapshot.markConnectionStale(at: currentDate())
                }
            }
        }
    }

    func refreshNetworkInterfaces() {
        let interfaces = interfaceDiscovery()
        availableInterfaces = interfaces
        if isOnline { return }
        if !usesPrivilegedService && interfaces.isEmpty { return }
        guard let selected = interfaces.first(where: { $0.name == interfaceName }) ?? interfaces.first else {
            interfaceName = ""
            serverAddress = ""
            return
        }
        interfaceName = selected.name
        serverAddress = selected.address
    }

    func selectNetworkInterface(_ name: String) {
        interfaceName = name
        if let selected = availableInterfaces.first(where: { $0.name == name }) {
            serverAddress = selected.address
        }
    }

    func requestHelperRegistration() {
        guard helperRegistration.supportsAppManagedLifecycle else {
            presentedError = "This helper is managed by the local installer. Reinstall the local package to register or repair it."
            return
        }
        guard canRegisterHelper else { return }
        helperOperationState = .registering
        do {
            try registerHelperAndResolveApproval()
        } catch {
            refreshHelperStatus()
            let message = error.localizedDescription
            helperOperationState = .failed(message)
            presentedError = message
        }
    }

    func openHelperApprovalSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    func unregisterHelper() {
        guard !isMaintainingHelper else { return }
        guard canUnregisterHelper else {
            presentedError = helperRegistration.supportsAppManagedLifecycle
                ? "Confirm the helper reports Offline and wait for all active work to finish before removing it."
                : "This helper is managed by the local installer. Use the installer lifecycle command to remove it."
            return
        }
        let observation = serviceObservationState
        helperOperationState = .removing
        Task {
            do {
                try await verifyHelperMaintenanceAdmission(observing: observation)
                try await helperRegistration.unregister()
                refreshHelperStatus()
                helperOperationState = .idle
            } catch {
                let message = error.localizedDescription
                helperOperationState = .failed(message)
                presentedError = message
            }
        }
    }

    func repairHelper() {
        guard !isMaintainingHelper else { return }
        guard canRepairHelper else {
            presentedError = helperRegistration.supportsAppManagedLifecycle
                ? "Confirm the helper reports Offline and wait for all active work to finish before repairing it."
                : "This helper is managed by the local installer. Reinstall the local package to repair it."
            return
        }
        let observation = serviceObservationState
        helperOperationState = .repairing
        Task {
            do {
                try await verifyHelperMaintenanceAdmission(observing: observation)
                try await helperRegistration.unregister()
                refreshHelperStatus()
                try registerHelperAndResolveApproval()
            } catch {
                refreshHelperStatus()
                let message = error.localizedDescription
                helperOperationState = .failed(message)
                presentedError = message
            }
        }
    }

    private func verifyHelperMaintenanceAdmission(observing observation: ServiceObservationState) async throws {
        guard case .active = observation, observation == serviceObservationState, !Task.isCancelled else {
            throw StudioHelperMaintenanceError.unconfirmedStatus
        }
        let window = HelperMaintenanceWindow()
        let authoritative = try await service.prepareForHelperMaintenance()
        guard observation == serviceObservationState, !Task.isCancelled, window.isCurrent(),
              applySnapshot(authoritative), hasCurrentConnectionEvidence else {
            throw StudioHelperMaintenanceError.unconfirmedStatus
        }
        guard authoritative.phase == .offline,
              authoritative.authoritativeActiveWorkCount == 0,
              authoritative.activeSessionCount == 0 else {
            throw StudioHelperMaintenanceError.activeWork
        }
    }

    private func registerHelperAndResolveApproval() throws {
        try helperRegistration.register()
        refreshHelperStatus()
        if helperStatus == .requiresApproval {
            helperOperationState = .awaitingApproval
            SMAppService.openSystemSettingsLoginItems()
        } else {
            helperOperationState = .idle
        }
    }

    private var hasValidUpdateAdmission: Bool {
        guard case .active = serviceObservationState,
              updateAdmission?.isCurrent(at: .now) == true,
              hasCurrentConnectionEvidence,
              snapshot.phase == .offline,
              activeWorkCount == 0,
              !isImporting,
              !isPerformingCommand,
              !isMaintainingHelper else {
            return false
        }
        return true
    }

    @discardableResult
    private func admitPrivilegedOperation(_ action: String) -> Bool {
        if isPreparingReferencedImage {
            presentedError = "Wait for the current image preparation to finish before you \(action)."
            return false
        }
        if isMaintainingHelper {
            presentedError = "Wait for privileged-helper maintenance to finish before you \(action)."
            return false
        }
        if updateState.holdsLifecycleMaintenance {
            presentedError = "Finish or dismiss the current software update before you \(action)."
            return false
        }
        return true
    }

    @discardableResult
    private func admitPrivilegedServiceAuthority(_ action: String) -> Bool {
        guard usesPrivilegedService else { return true }
        guard helperStatus == .enabled else {
            presentedError = "Register and approve the privileged helper before you \(action)."
            return false
        }
        guard hasCurrentConnectionEvidence else {
            if snapshot.connectionState == .available {
                snapshot.markConnectionStale(at: currentDate())
            }
            reconcileServiceState()
            presentedError = snapshot.connectionState == .stale
                ? "Wait for current privileged-helper evidence before you \(action)."
                : "Reconnect the privileged helper before you \(action)."
            return false
        }
        guard hasManagementOwner else {
            presentedError = "Claim the management owner in Security settings before you \(action)."
            return false
        }
        return true
    }

    private func invalidateUpdateAdmission() {
        updateAdmission = nil
    }

    private func beginOperation(_ key: StudioOperationKey, label: String) -> UUID? {
        let id = operations.begin(key, label: label)
        if id != nil {
            if key.domain == .download { downloadAccessGeneration = UUID() }
            invalidateUpdateAdmission()
        }
        return id
    }

    private func finishOperation(
        _ key: StudioOperationKey,
        id: UUID,
        outcome: StudioOperationOutcome
    ) {
        operations.finish(key, id: id, outcome: outcome)
    }

    private func confirmCompositeServiceStopped() async throws {
        var failures: [String] = []
        do {
            applySnapshot(try await service.refreshSnapshot())
        } catch {
            failures.append("refresh: \(error.localizedDescription)")
        }

        let confirmed: StudioSnapshot
        do {
            confirmed = try await service.stop()
        } catch {
            failures.append("Stop: \(error.localizedDescription)")
            throw StudioStopConfirmationError(failures: failures)
        }

        guard applySnapshot(confirmed), hasCurrentConnectionEvidence,
              confirmed.phase == .offline,
              confirmed.authoritativeActiveWorkCount == 0,
              confirmed.activeSessionCount == 0 else {
            failures.append("Stop returned without exact Offline, zero-work evidence")
            throw StudioStopConfirmationError(failures: failures)
        }
    }

    private func preparePrivilegedServiceForMaintenance() async throws {
        guard usesPrivilegedService || usesPrivilegedRunner else { return }
        try await verifyHelperMaintenanceAdmission(observing: serviceObservationState)
    }

    func startHeartbeatLoop() {
        guard case .active = serviceObservationState, heartbeatTask == nil else { return }
        restoreSavedGemmaAssistancePolicy()
        heartbeatLoopStartedAt = currentDate()
        // A snapshot that already carries availability evidence means the
        // connection was observed before supervision started (e.g. a refresh
        // landed during the launch handshake); the warmup grace then has
        // nothing to protect and stays off.
        if !heartbeatConnectionEstablishedOnce {
            heartbeatConnectionEstablishedOnce = snapshot.connectionState == .available
        }
        heartbeatTask = Task { [weak self] in
            guard let self else { return }
            // Single supervision state machine: warm the connection on the
            // first tick (the first paint uses the embedded snapshot and the
            // first refresh lands as soon as the helper answers), then keep
            // the lease renewed and the snapshot fresh with bounded backoff.
            // No separate reconcile branch: stopping and restarting the data
            // plane from the observation loop is what produced the perpetual
            // stale/restart churn; recovery is reconnect-and-refresh only.
            // Retry cadence scales with the supervision interval so tests and
            // the real 10-second cadence both converge quickly on transient
            // failures and back off only when the helper stays unreachable.
            var backoff: Duration = heartbeatInterval
            var lastAttemptFailed = false
            while !Task.isCancelled {
                // Qualification capture owns the start/stop transaction, but
                // it still needs the ordinary observation heartbeat. Skipping
                // this loop let a healthy four-hour capture lease and UI
                // snapshot age into "Status stale" while services were live.
                // Heartbeat only renews and observes the existing service; it
                // does not republish or restart the capture.
                let phase = self.snapshot.phase
                // Refresh idle evidence at the normal cadence too, before its
                // TTL expires; stopped services still use the light read below.
                if self.isOnline || phase == .starting || phase == .degraded || phase == .offline
                    || !self.hasCurrentConnectionEvidence {
                    if self.isOnline || phase == .starting || phase == .degraded {
                        do {
                            let observed = try await self.service.heartbeat()
                            guard !Task.isCancelled else { return }
                            self.applySnapshot(observed)
                            self.heartbeatConnectionEstablishedOnce = true
                            self.heartbeatFailureCount = 0
                            self.serviceObservationNotice = nil
                            lastAttemptFailed = false
                            backoff = heartbeatInterval
                        } catch is CancellationError {
                            // A newer status already owns the presentation.
                            guard !Task.isCancelled else { return }
                        } catch {
                            guard !Task.isCancelled else { return }
                            lastAttemptFailed = true
                            if self.isWithinHeartbeatWarmupGrace {
                                // Startup race: the daemon connection/lease
                                // has not settled yet. Stay silent; the backoff
                                // sleep below paces the retry.
                            } else {
                                let latest: StudioSnapshot?
                                do {
                                    latest = try await self.service.refreshSnapshot()
                                } catch is CancellationError {
                                    guard !Task.isCancelled else { return }
                                    // A newer observation superseded the fallback.
                                    try? await Task.sleep(for: self.heartbeatInterval)
                                    continue
                                } catch {
                                    latest = nil
                                }
                                guard !Task.isCancelled else { return }
                                self.heartbeatFailureCount += 1
                                if let latest, self.applySnapshot(latest), latest.phase == .offline,
                                   self.hasCurrentConnectionEvidence, self.hasPrivilegedRunnerAuthority {
                                    self.heartbeatFailureCount = 0
                                    self.serviceObservationNotice = nil
                                    lastAttemptFailed = false
                                    backoff = heartbeatInterval
                                } else if self.heartbeatFailureCount >= 3 {
                                    self.snapshot.markConnectionUnavailable(
                                        at: Date(),
                                        reason: "The privileged helper could not be reached after three consecutive observations."
                                    )
                                    self.serviceObservationNotice = "Helper observation is unavailable after three consecutive attempts. Retained values are context only; listener leases remain fail-closed."
                                } else {
                                    self.snapshot.markConnectionStale(at: Date())
                                    if self.heartbeatFailureCount == 1 {
                                        self.serviceObservationNotice = "Helper observation was interrupted. IPXease is reconnecting; retained values are not live."
                                    }
                                }
                            }
                        }
                    } else {
                        // Stopped state. The service lease exists only while
                        // the server is running, so a heartbeat would answer
                        // leaseRejected by design; treating that expected
                        // response as an interruption churned the shared XPC
                        // connection and pinned the UI to a stale state.
                        // Observe the stopped server with the light snapshot
                        // read instead: a healthy stopped server presents
                        // fresh (Offline), and only real observation failures
                        // degrade to stale/unavailable.
                        do {
                            let observed = try await self.service.refreshSnapshot()
                            guard !Task.isCancelled else { return }
                            self.applySnapshot(observed)
                            self.heartbeatConnectionEstablishedOnce = true
                            self.heartbeatFailureCount = 0
                            self.serviceObservationNotice = nil
                            lastAttemptFailed = false
                            backoff = heartbeatInterval
                        } catch is CancellationError {
                            // A newer status already owns the presentation.
                            guard !Task.isCancelled else { return }
                        } catch {
                            guard !Task.isCancelled else { return }
                            lastAttemptFailed = true
                            if self.isWithinHeartbeatWarmupGrace {
                                // Startup race: the daemon connection/lease
                                // has not settled yet. Stay silent; the backoff
                                // sleep below paces the retry.
                            } else {
                                self.heartbeatFailureCount += 1
                                if self.heartbeatFailureCount >= 3 {
                                    self.snapshot.markConnectionUnavailable(
                                        at: Date(),
                                        reason: "The privileged helper could not be reached after three consecutive observations."
                                    )
                                    self.serviceObservationNotice = "Helper observation is unavailable after three consecutive attempts. Retained values are context only; listener leases remain fail-closed."
                                } else {
                                    self.snapshot.markConnectionStale(at: Date())
                                    if self.heartbeatFailureCount == 1 {
                                        self.serviceObservationNotice = "Helper observation was interrupted. IPXease is reconnecting; retained values are not live."
                                    }
                                }
                            }
                        }
                    }
                }
                if self.isOnline {
                    let interfaces = self.interfaceDiscovery()
                    self.availableInterfaces = interfaces
                    if let selected = interfaces.first(where: { $0.name == self.interfaceName }),
                       selected.address == self.serverAddress {
                        // Link and address still match the running service.
                    } else {
                        do {
                            guard !Task.isCancelled else { return }
                            let stopped = try await self.service.stop()
                            guard !Task.isCancelled else { return }
                            self.applySnapshot(stopped)
                            self.presentedError = "The selected Ethernet link or IPv4 address changed. PXE services were stopped so they cannot advertise a stale boot server address."
                        } catch {
                            guard !Task.isCancelled else { return }
                            self.snapshot.phase = .degraded
                            self.presentedError = "The Ethernet link or IPv4 address changed, but the helper did not confirm shutdown: \(error.localizedDescription). Its lease is no longer being renewed and it must fail closed."
                        }
                    }
                }
                if lastAttemptFailed {
                    try? await Task.sleep(for: backoff)
                    backoff = min(backoff * 2, heartbeatInterval * 6)
                } else {
                    try? await Task.sleep(for: self.heartbeatInterval)
                }
            }
        }
    }

    func handleSystemSleep() {
        guard serviceObservationState != .terminating else { return }
        suspendServiceObservation(.sleeping)
        folderObservationDesiredSuspended = true
        _ = queueFolderLifecycle(.suspend)
        cancelGemmaAssistanceSynchronization()
        if snapshot.phase != .offline {
            snapshot.markConnectionUnavailable(
                at: Date(),
                reason: "The system entered sleep; helper connectivity is stale until wake."
            )
            serviceObservationNotice = "Helper observation is unavailable while this Mac sleeps. Reconnect after wake before treating retained state as live."
        }
    }

    /// App-native test boot: ask the daemon to launch QEMU against an already
    /// running immutable Active publication. Start and publication remain
    /// explicit, separate authorities and are never side effects of this call.
    func launchTestBoot(
        firmware: PXECore.FirmwareMode,
        diskMegabytes: Int = 0,
        displayCocoa: Bool = true,
        reviewedGenerationID: UUID? = nil
    ) async {
        struct CancelledBeforeDispatch: Error {}
        let availability = testBootLaunchAvailability(for: firmware)
        guard availability.isEnabled else {
            presentedError = availability.help
            return
        }
        let changed = "The Active generation or network selection changed. Review Test Boot again before launching."
        guard let generationID = snapshot.activeBootMenu?.generationID,
              reviewedGenerationID == nil || reviewedGenerationID == generationID else {
            presentedError = changed
            return
        }
        guard let operationID = beginOperation(.testClient, label: "Launching local test client…") else {
            presentedError = "A local test-client operation is already in progress."
            return
        }
        do {
            let service = self.service
            let interface = interfaceName
            let address = serverAddress
            let task = Task { @MainActor in
                // Another main-actor turn may refresh the menu or cancel this
                // operation before the queued request reaches the service.
                guard !Task.isCancelled, self.operations.active[.testClient]?.id == operationID else {
                    throw CancelledBeforeDispatch()
                }
                let latest = self.testBootReadiness(for: firmware, admittedOperationID: operationID)
                guard latest.isEnabled else { throw ServiceError.invalidConfiguration(latest.help) }
                guard self.snapshot.activeBootMenu?.generationID == generationID,
                      self.interfaceName == interface, self.serverAddress == address else {
                    throw ServiceError.invalidConfiguration(changed)
                }
                return try await service.launchTestClient(interfaceName: interface, firmware: firmware,
                    diskMegabytes: diskMegabytes, displayCocoa: displayCocoa)
            }
            testClientLaunchTask = task
            defer { testClientLaunchTask = nil }
            let status = try await task.value
            if task.isCancelled { throw CancellationError() }
            testClientStatus = status
            presentedError = nil
            startTestClientPolling()
            finishOperation(.testClient, id: operationID, outcome: .succeeded)
        } catch is CancelledBeforeDispatch {
            // No client was requested. Stop owns its own cleanup result and any retry notice.
            finishOperation(.testClient, id: operationID, outcome: .cancelled)
        } catch {
            let detail = "The test boot could not start: \(error.localizedDescription)"
            if let status = try? await service.testClientStatus() { testClientStatus = status }
            presentedError = detail
            finishOperation(.testClient, id: operationID, outcome: .failed(detail))
        }
    }

    func makeLocalTestProviderWorkflow() -> StudioLocalTestProviderWorkflow {
        if let localTestProviderWorkflow { return localTestProviderWorkflow }
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/PXEase/State/LocalTestProvider", isDirectory: true)
        let guardian = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/IPXeaseLocalTestSupervisor")
        let workflow = StudioLocalTestProviderWorkflow(registration: LocalTestClientProviderRegistration(
            configurationRoot: root, trustedGuardianURL: guardian))
        localTestProviderWorkflow = workflow
        return workflow
    }

    func refreshLocalTestBootCapabilities() async {
        guard !isRefreshingLocalTestBootCapabilities else { return }
        isRefreshingLocalTestBootCapabilities = true
        defer { isRefreshingLocalTestBootCapabilities = false }
        do { localTestBootCapabilities = try await service.localTestBootCapabilities() }
        catch { localTestBootCapabilities = .unavailable(error.localizedDescription) }
    }

    func stopTestBoot() async {
        let availability = testBootStopAvailability
        guard availability.isEnabled else {
            presentedError = availability.help
            return
        }
        if let pendingLaunch = testClientLaunchTask {
            isStoppingTestClient = true
            defer { isStoppingTestClient = false }
            pendingLaunch.cancel()
            do {
                testClientStatus = try await service.stopTestClient()
                _ = await pendingLaunch.result
            } catch {
                if let status = try? await service.testClientStatus() { testClientStatus = status }
                presentedError = "Client cleanup could not be confirmed: \(error.localizedDescription)"
            }
            return
        }
        guard let operationID = beginOperation(.testClient, label: "Stopping local test client…") else {
            presentedError = "A local test-client operation is already in progress."
            return
        }
        testClientPollTask?.cancel()
        testClientPollTask = nil
        do {
            testClientStatus = try await service.stopTestClient()
            finishOperation(.testClient, id: operationID, outcome: .succeeded)
        } catch {
            let detail = "The test boot could not be stopped: \(error.localizedDescription)"
            if let status = try? await service.testClientStatus() { testClientStatus = status }
            presentedError = detail
            finishOperation(.testClient, id: operationID, outcome: .failed(detail))
        }
    }

    private func startTestClientPolling() {
        testClientPollTask?.cancel()
        testClientPollTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                if let status = try? await self.service.testClientStatus() {
                    self.testClientStatus = status
                    if !status.running { return }
                }
            }
        }
    }

    func handleSystemWake() {
        guard serviceObservationState != .terminating else { return }
        if serviceObservationState == .sleeping { serviceObservationState = .active(UUID()) }
        folderObservationDesiredSuspended = false
        _ = queueFolderLifecycle(.reload)
        refreshNetworkInterfaces()
        startHeartbeatLoop()
        // The source catalog is independently authoritative from helper
        // connectivity. Reconcile it after wake even when the helper is
        // offline so a remounted or changed source is never presented from
        // stale pre-sleep state.
        refreshLibrarySources()
        if !usesPrivilegedService || helperStatus == .enabled {
            reconcileServiceState()
        }
    }

    func prepareForApplicationTermination() {
        testClientLaunchTask?.cancel()
        localTestProviderWorkflow?.cancel()
        bootStorage.stop()
        cancelGemmaAssistanceSynchronization()
        suspendServiceObservation(.terminating)
        service.prepareForApplicationTermination()
        if snapshot.phase != .offline {
            snapshot.markConnectionUnavailable(at: Date(), reason: "The application disconnected from the helper.")
        }
    }

    private var currentConfiguration: StudioServerConfiguration {
        StudioServerConfiguration(
            interfaceName: interfaceName,
            address: serverAddress,
            httpPort: httpPort,
            proxyModeOnly: proxyModeOnly
        )
    }

    private func invalidateConfigurationDiagnostics() {
        diagnosticsContextID = UUID()
        diagnosticsConfigurationFingerprint = nil
        snapshot.diagnostics.removeAll { $0.status == .running || !Self.isHelperDiagnostic($0.id, $0.title) }
    }

    private static func isHelperDiagnostic(_ id: String, _ title: String) -> Bool {
        normalizedDiagnosticID(id) == helperDiagnosticID
            || title.localizedCaseInsensitiveContains("privileged helper")
    }

    private static func normalizedDiagnosticID(_ id: String) -> String {
        guard id.hasPrefix(fullPreflightDiagnosticPrefix) else { return id }
        return String(id.dropFirst(fullPreflightDiagnosticPrefix.count))
    }

    private func persistPreferences() {
        preferencesStore.save(
            StudioPreferences(
                showMenuBarItem: showMenuBarItem,
                preferredInterfaceName: interfaceName,
                httpPort: httpPort,
                inspectorVisible: isInspectorPresented,
                appearance: appearancePreference,
                appIcon: appIconPreference,
                gemmaAssistancePolicy: gemmaAssistanceRequestedPolicy
            )
        )
    }

    func setGemmaAssistanceRequested(_ isEnabled: Bool) {
        let policy: GemmaAssistancePolicy = isEnabled ? .enabled : .disabled
        if gemmaAssistanceRequestedPolicy != policy {
            gemmaAssistanceRequestedPolicy = policy
        }
        synchronizeGemmaAssistancePolicy()
    }

    func synchronizeGemmaAssistancePolicy() {
        synchronizeGemmaAssistancePolicy(restoringSavedPreference: false)
    }

    func restoreSavedGemmaAssistancePolicy() {
        synchronizeGemmaAssistancePolicy(restoringSavedPreference: true)
    }

    private func synchronizeGemmaAssistancePolicy(restoringSavedPreference: Bool) {
        let requestedPolicy = gemmaAssistanceRequestedPolicy
        gemmaAssistanceSyncGeneration &+= 1
        let generation = gemmaAssistanceSyncGeneration
        gemmaAssistanceSyncTask?.cancel()
        isUpdatingGemmaAssistance = true
        gemmaAssistanceFailure = nil
        gemmaAssistanceSyncTask = Task { @MainActor [weak self] in
            guard let self else { return }
            var observedStatus: GemmaAssistanceStatus?
            defer {
                if generation == self.gemmaAssistanceSyncGeneration {
                    self.isUpdatingGemmaAssistance = false
                    self.gemmaAssistanceSyncTask = nil
                }
            }
            do {
                let current: GemmaAssistanceStatus
                if restoringSavedPreference || requestedPolicy == .disabled {
                    // On-demand verification can advance revision independently
                    // of this presentation; disabling observes its latest gate
                    // without another readiness probe.
                    current = try await self.service.gemmaAssistancePolicyStatus()
                } else {
                    current = try await self.service.gemmaAssistanceStatus()
                }
                try current.validate()
                try Task.checkCancellation()
                guard generation == self.gemmaAssistanceSyncGeneration,
                      requestedPolicy == self.gemmaAssistanceRequestedPolicy else {
                    return
                }
                observedStatus = current
                self.gemmaAssistanceStatus = current
                if current.policy == requestedPolicy {
                    return
                }

                let request = GemmaAssistancePolicyRequest(
                    policy: requestedPolicy,
                    expectedRevision: current.revision
                )
                let updated: GemmaAssistanceStatus
                if restoringSavedPreference {
                    updated = try await self.service.restoreGemmaAssistancePolicy(request)
                } else {
                    updated = try await self.service.setGemmaAssistancePolicy(request)
                }
                try updated.validate()
                try Task.checkCancellation()
                guard generation == self.gemmaAssistanceSyncGeneration,
                      requestedPolicy == self.gemmaAssistanceRequestedPolicy else {
                    return
                }
                guard updated.policy == requestedPolicy,
                      updated.revision > current.revision else {
                    throw GemmaAssistanceContractError.invalid(
                        "The service returned an inconsistent AI assistance mutation status."
                    )
                }
                self.gemmaAssistanceStatus = updated
            } catch is CancellationError {
                return
            } catch {
                guard generation == self.gemmaAssistanceSyncGeneration else { return }
                self.gemmaAssistanceStatus = observedStatus
                self.gemmaAssistanceFailure =
                    "IPXease could not confirm the on-device AI policy. "
                    + error.localizedDescription
            }
        }
    }

    /// Observes post-use availability without preparing a model or hiding a
    /// newer policy failure. Delayed results cannot reverse an operator toggle.
    func refreshGemmaAssistancePolicyStatusAfterUse() async {
        let generation = gemmaAssistanceSyncGeneration
        let requestedPolicy = gemmaAssistanceRequestedPolicy
        guard !isUpdatingGemmaAssistance else { return }
        do {
            let observed = try await service.gemmaAssistancePolicyStatus()
            try observed.validate()
            try Task.checkCancellation()
            guard generation == gemmaAssistanceSyncGeneration,
                  requestedPolicy == gemmaAssistanceRequestedPolicy,
                  observed.policy == requestedPolicy,
                  !isUpdatingGemmaAssistance else { return }
            if let previous = gemmaAssistanceStatus {
                guard observed.revision > previous.revision || observed == previous else { return }
            }
            gemmaAssistanceStatus = observed
        } catch {
            // Recognition is advisory. Preserve the last observation and any
            // current policy error if this passive refresh is unavailable.
        }
    }

    func gemmaImageIdentificationAvailability(for imageID: UUID) -> StudioControlAvailability {
        guard let image = snapshot.images.first(where: { $0.id == imageID }) else {
            return .disabled("Select a current library image.")
        }
        guard image.sizeBytes > 0, image.checksum.utf8.count == 64,
              image.checksum.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            return .disabled("Verify this image’s full identity in ISO Folders before requesting recognition.")
        }
        guard !isIdentifyingImageWithGemma else {
            return .disabled(isCancellingImageWithGemma
                ? "Identification is cancelling. Wait for it to finish before starting another request."
                : "Identification is already running. Cancel it or wait for the result.")
        }
        guard !isUpdatingGemmaAssistance else {
            return .disabled("Wait for the AI recognition setting to finish updating.")
        }
        guard gemmaAssistanceRequestedPolicy == .enabled,
              gemmaAssistanceStatus?.policy != .disabled else {
            return .disabled("AI-assisted media recognition is off. Turn it on in Settings to identify this image.")
        }
        return .enabled("Ask the local model to identify this image. Results are suggestions to review and do not change boot readiness.")
    }

    func gemmaIdentificationResult(for imageID: UUID) -> PXECore.GemmaImageIdentificationResult? {
        guard let result = gemmaIdentificationStoredResult, result.request.imageID == imageID,
              let image = snapshot.images.first(where: { $0.id == imageID }),
              image == gemmaIdentificationImageFacts,
              image.checksum == result.request.expectedSHA256,
              image.sizeBytes == result.request.expectedByteCount else { return nil }
        if result.disposition == .assessment || result.disposition == .abstained {
            guard gemmaAssistanceRequestedPolicy == .enabled,
                  gemmaAssistanceStatus?.policy == .enabled,
                  result.policyRevision == gemmaAssistanceStatus?.revision else { return nil }
        }
        return result
    }

    func gemmaIdentificationFailure(for imageID: UUID) -> String? {
        guard gemmaIdentificationImageID == imageID,
              snapshot.images.first(where: { $0.id == imageID }) == gemmaIdentificationImageFacts else { return nil }
        return gemmaIdentificationStoredFailure
    }

    func identifyImageWithGemma(id imageID: UUID) {
        let availability = gemmaImageIdentificationAvailability(for: imageID)
        guard availability.isEnabled,
              let image = snapshot.images.first(where: { $0.id == imageID }) else { return }
        cancelGemmaImageIdentification(clearResult: true)
        let generation = UUID()
        gemmaIdentificationGeneration = generation
        gemmaIdentificationActiveGeneration = generation
        let policyGeneration = gemmaAssistanceSyncGeneration
        let requestedPolicy = gemmaAssistanceRequestedPolicy
        gemmaIdentificationImageID = imageID
        gemmaIdentificationImageFacts = image
        gemmaIdentificationWasCancelled = false
        gemmaIdentificationStoredResult = nil
        gemmaIdentificationStoredFailure = nil
        isIdentifyingImageWithGemma = true
        isCancellingImageWithGemma = false
        gemmaIdentificationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.gemmaIdentificationActiveGeneration == generation {
                    self.gemmaIdentificationActiveGeneration = nil
                    self.gemmaIdentificationTask = nil
                    self.isIdentifyingImageWithGemma = false
                    self.isCancellingImageWithGemma = false
                    if self.gemmaIdentificationWasCancelled {
                        self.gemmaIdentificationStoredFailure = "Identification cancelled."
                    }
                }
            }
            do {
                try Task.checkCancellation()
                let result = try await self.service.identifyImageWithGemma(
                    imageID: imageID, expectedSHA256: image.checksum, expectedByteCount: image.sizeBytes
                )
                try result.validate()
                try Task.checkCancellation()
                await self.refreshGemmaAssistancePolicyStatusAfterUse()
                try Task.checkCancellation()
                guard self.gemmaIdentificationGeneration == generation,
                      self.gemmaAssistanceSyncGeneration == policyGeneration,
                      self.gemmaAssistanceRequestedPolicy == requestedPolicy,
                      let current = self.snapshot.images.first(where: { $0.id == imageID }),
                      current == image,
                      result.request.imageID == imageID,
                      result.request.expectedSHA256 == image.checksum,
                      result.request.expectedByteCount == image.sizeBytes else { return }
                if result.disposition == .assessment || result.disposition == .abstained {
                    guard self.gemmaAssistanceStatus?.policy == .enabled,
                          self.gemmaAssistanceStatus?.revision == result.policyRevision else { return }
                }
                self.gemmaIdentificationStoredResult = result
            } catch is CancellationError {
                return
            } catch {
                guard self.gemmaIdentificationGeneration == generation,
                      self.gemmaAssistanceSyncGeneration == policyGeneration,
                      self.gemmaAssistanceRequestedPolicy == requestedPolicy else { return }
                self.gemmaIdentificationStoredFailure = error.localizedDescription
            }
        }
    }

    func cancelGemmaImageIdentification(clearResult: Bool = false) {
        let wasRunning = isIdentifyingImageWithGemma
        gemmaIdentificationGeneration = UUID()
        gemmaIdentificationTask?.cancel()
        // Revoking result authority does not complete the owned request. Keep
        // admission closed until its service call has actually returned.
        isCancellingImageWithGemma = wasRunning
        if clearResult {
            gemmaIdentificationImageID = nil
            gemmaIdentificationImageFacts = nil
            gemmaIdentificationWasCancelled = false
            gemmaIdentificationStoredResult = nil
            gemmaIdentificationStoredFailure = nil
        } else if wasRunning {
            gemmaIdentificationWasCancelled = true
            gemmaIdentificationStoredFailure = "Cancelling identification…"
            gemmaIdentificationStoredResult = nil
        }
    }

    private func cancelGemmaAssistanceSynchronization() {
        cancelGemmaImageIdentification(clearResult: true)
        gemmaAssistanceSyncGeneration &+= 1
        gemmaAssistanceSyncTask?.cancel()
        gemmaAssistanceSyncTask = nil
        isUpdatingGemmaAssistance = false
    }

    @discardableResult
    func stopForApplicationTermination() async -> Bool {
        // A user-initiated quit supersedes a paused or in-flight preparation.
        // Sparkle's own relaunch has already taken its installation handler.
        updater.cancelPendingInstallation()
        suspendServiceObservation(.terminating)
        folderObservationIsTerminating = true
        bootStorage.stop()
        folderObservationPollTask?.cancel()
        folderObservationPollTask = nil
        folderPageTask?.cancel()
        await folderObservationLifecycleTask?.value
        // The termination fence prevents the drained lifecycle from spawning
        // another page. Join the latest retained physical read chain now.
        let pageTask = folderPageTask
        pageTask?.cancel()
        await pageTask?.value
        folderPageTask = nil
        await folderObservationService?.stopFolderObservation()
        windowsSMBProfileTokens.dropAll()
        do {
            try await confirmCompositeServiceStopped()
        } catch {
            // Log the error but allow termination so the user isn't trapped
            // forever. Retained state remains explicitly untrusted because
            // termination permission is not evidence that cleanup succeeded.
            let reason = "Shutdown cleanup is unconfirmed: \(error.localizedDescription)"
            print(reason)
            snapshot.markConnectionUnavailable(at: currentDate(), reason: reason)
            snapshot.phase = .degraded
            snapshot.statusMessage = reason
        }
        cancelGemmaAssistanceSynchronization()
        service.prepareForApplicationTermination()
        return true
    }
}

@MainActor
final class StudioAppDelegate: NSObject, NSApplicationDelegate {
    weak var model: StudioAppModel? {
        didSet {
            if model == nil {
                unregisterForPowerNotifications()
            } else {
                unregisterForPowerNotifications()
                registerForPowerNotifications()
            }
        }
    }
    private var terminationInProgress = false
    private var willSleepObservation: NSObjectProtocol?
    private var didWakeObservation: NSObjectProtocol?
    private var volumeObservations: [NSObjectProtocol] = []
    private var isObservingPowerEvents = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    private func registerForPowerNotifications() {
        guard !isObservingPowerEvents else { return }
        let center = NSWorkspace.shared.notificationCenter
        let currentModel = model
        willSleepObservation = center.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                currentModel?.handleSystemSleep()
            }
        }
        didWakeObservation = center.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                currentModel?.handleSystemWake()
            }
        }
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            volumeObservations.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in currentModel?.refreshFolderObservationForVolumeChange() }
            })
        }
        isObservingPowerEvents = true
    }

    private func unregisterForPowerNotifications() {
        let center = NSWorkspace.shared.notificationCenter
        if let willSleepObservation {
            center.removeObserver(willSleepObservation)
            self.willSleepObservation = nil
        }
        if let didWakeObservation {
            center.removeObserver(didWakeObservation)
            self.didWakeObservation = nil
        }
        for observation in volumeObservations { center.removeObserver(observation) }
        volumeObservations.removeAll()
        isObservingPowerEvents = false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        model?.refreshHelperStatus()
        model?.refreshNetworkInterfaces()
        model?.reconcileServiceState()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model else { return .terminateCancel }
        if terminationInProgress { return .terminateLater }

        if model.isImporting {
            let alert = NSAlert()
            alert.messageText = "ISO import is still running"
            alert.informativeText = "Wait for the managed copy and validation to finish before quitting IPXease."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Keep IPXease Open")
            alert.runModal()
            return .terminateCancel
        }

        if model.isPerformingCommand || model.isMaintainingHelper || model.isAuthorizingUpdateCheck {
            let alert = NSAlert()
            alert.messageText = "IPXease is completing protected work"
            alert.informativeText = "Wait for the current command, helper maintenance, or update authorization to finish before quitting."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Keep IPXease Open")
            alert.runModal()
            return .terminateCancel
        }

        if model.snapshot.phase != .offline {
            let alert = NSAlert()
            alert.messageText = model.activeWorkMayExist ? "Stop active or unobserved PXE work and quit?" : "Stop the PXE server and quit?"
            alert.informativeText = model.serverStopConfirmation(quitting: true)
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Stop & Quit")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() != .alertFirstButtonReturn {
                return .terminateCancel
            }
        }

        terminationInProgress = true
        Task { @MainActor in
            let terminationMayProceed = await model.stopForApplicationTermination()
            terminationInProgress = false
            sender.reply(toApplicationShouldTerminate: terminationMayProceed)
        }
        return .terminateLater
    }

    deinit {
        Task { @MainActor [weak self] in
            self?.unregisterForPowerNotifications()
        }
    }
}
