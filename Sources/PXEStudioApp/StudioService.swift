import Darwin
import Foundation
import PXECore
import PXEServiceKit

private actor AsyncRequestGate {
    private var isRunning = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func run<Result: Sendable>(
        _ body: @MainActor () async throws -> Result
    ) async throws -> Result {
        while isRunning {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                waiters.append(continuation)
            }
        }
        isRunning = true
        defer {
            isRunning = false
            if !waiters.isEmpty {
                waiters.removeFirst().resume()
            }
        }
        return try await body()
    }
}

@MainActor
protocol PrivilegedRunnerServicing: AnyObject {
    func start(
        configuration: StudioServerConfiguration,
        hostsProxyDHCPForUserAccount: DaemonUserAccount?
    ) async throws -> StudioSnapshot
    func stop() async throws -> StudioSnapshot
    func installMiniTFTPPayload(
        manifest: MiniTFTPPayloadManifest,
        payloadRoot: URL
    ) async throws -> MiniTFTPPayloadInstallResult
    func refreshSnapshot() async throws -> StudioSnapshot
    func refreshAfterCommand() async throws -> StudioSnapshot
    func prepareDataRoot(
        at targetRoot: URL
    ) async throws -> PXECore.DataRootMigrationDisposition
    func launchTestClient(
        interfaceName: String,
        firmware: PXECore.FirmwareMode,
        diskMegabytes: Int,
        displayCocoa: Bool
    ) async throws -> PXECore.TestClientStatus
    func stopTestClient() async throws -> PXECore.TestClientStatus
    func testClientStatus() async throws -> PXECore.TestClientStatus
    func localTestClientBridgeCapabilities(_ request: LocalTestClientBridgeCapabilitiesRequest) async throws -> LocalTestClientBridgeCapabilities
    func prepareLocalTestClientBridge(_ request: LocalTestClientBridgePrepareRequest) async throws -> LocalTestClientBridgeGrant
    func registerLocalTestClientBridge(_ request: LocalTestClientBridgeRegisterRequest) async throws -> LocalTestClientBridgeStatus
    func revokeLocalTestClientBridge(_ reference: LocalTestClientBridgeReference) async throws -> LocalTestClientBridgeStatus
    func localTestClientBridgeStatus(_ reference: LocalTestClientBridgeReference) async throws -> LocalTestClientBridgeStatus
    func heartbeat() async throws -> StudioSnapshot
    func prepareForApplicationTermination()
}

extension PrivilegedRunnerServicing {
    func refreshAfterCommand() async throws -> StudioSnapshot {
        try await refreshSnapshot()
    }
}

@MainActor
protocol StudioServiceFacade: AnyObject {
    var modeDescription: String { get }
    var initialSnapshot: StudioSnapshot { get }
    /// Whether catalog/control-plane mutations require the privileged service.
    var requiresEnabledHelper: Bool { get }
    /// Whether data-plane Start and runner-owned operations require registration.
    var requiresEnabledRunner: Bool { get }
    var supportsProfileEditing: Bool { get }
    var supportsManagedWindowsReinspection: Bool { get }
    /// Configured root for presentation only; it grants no path authority.
    var managedLibraryURL: URL? { get }
    /// Reads policy and last confirmed availability. The current in-process
    /// service performs no payload preparation for this observation.
    func gemmaAssistancePolicyStatus() async throws -> PXECore.GemmaAssistanceStatus
    func gemmaAssistanceStatus() async throws -> PXECore.GemmaAssistanceStatus
    func restoreGemmaAssistancePolicy(
        _ request: PXECore.GemmaAssistancePolicyRequest
    ) async throws -> PXECore.GemmaAssistanceStatus
    func setGemmaAssistancePolicy(
        _ request: PXECore.GemmaAssistancePolicyRequest
    ) async throws -> PXECore.GemmaAssistanceStatus
    func start(
        configuration: StudioServerConfiguration,
        hostsProxyDHCPForUserAccount: DaemonUserAccount?
    ) async throws -> StudioSnapshot
    func startQualificationCapture(
        configuration: StudioServerConfiguration,
        imageID: UUID,
        profileID: UUID?,
        firmware: PXECore.FirmwareMode,
        durationSeconds: Int,
        windowsSMBMode: PXECore.WindowsSMBProfileMode?,
        clientBinding: String?
    ) async throws -> StudioSnapshot
    func startWindowsServicingQualificationCapture(
        configuration: StudioServerConfiguration,
        imageID: UUID,
        profileID: UUID,
        reference: WindowsServicingQualificationCandidateReference,
        durationSeconds: Int
    ) async throws -> StudioSnapshot
    func stop() async throws -> StudioSnapshot
    func prepareForHelperMaintenance() async throws -> StudioSnapshot
    func refreshSnapshot() async throws -> StudioSnapshot
    func hasUnsettledHostedDownloads() async -> Bool
    func importImage(from url: URL) async throws -> StudioSnapshot
    func reinspectManagedWindowsImage(
        imageID: UUID,
        expectedCatalogRevision: UInt64,
        progress: ManagedLibrary.ProgressHandler?
    ) async throws -> StudioSnapshot
    func identifyImageWithGemma(
        imageID: UUID, expectedSHA256: String, expectedByteCount: Int64
    ) async throws -> PXECore.GemmaImageIdentificationResult
    func removeImage(id: UUID) async throws -> StudioSnapshot
    func launchTestClient(
        interfaceName: String,
        firmware: PXECore.FirmwareMode,
        diskMegabytes: Int,
        displayCocoa: Bool
    ) async throws -> PXECore.TestClientStatus
    func stopTestClient() async throws -> PXECore.TestClientStatus
    func testClientStatus() async throws -> PXECore.TestClientStatus
    func localTestBootCapabilities() async throws -> LocalTestBootCapabilities
    func claimManagementOwner(proof: Data) async throws
    func listLibrarySources() async throws -> StudioLibrarySourceListing
    /// Reads the app-owned payload ledger and its actual storage volume.
    /// This does not require the PXE runner or perform a catalog mutation.
    func bootPayloadStorageStatus() async throws -> BootPayloadStorageStatus
    func listRecipePacks() async throws -> PXECore.RecipePackListing
    /// Explicit native local-authoring approval history. Reading never grants trust.
    func listLocalRecipeTrust() async throws -> PXECore.LocalRecipeTrustListing
    func approveLocalRecipeTrust(
        _ request: PXECore.LocalRecipeTrustApprovalRequest
    ) async throws -> PXECore.LocalRecipeTrustMutationResult
    func revokeLocalRecipeTrust(
        _ request: PXECore.LocalRecipeTrustRevocationRequest
    ) async throws -> PXECore.LocalRecipeTrustMutationResult
    func reapproveLocalRecipeTrust(
        _ request: PXECore.LocalRecipeTrustReapprovalRequest
    ) async throws -> PXECore.LocalRecipeTrustMutationResult
    func listQualificationAuthority() async throws -> PXECore.QualificationAuthoritySnapshot
    func acceptQualificationEvidence(
        _ record: PXECore.QualificationEvidenceRecord
    ) async throws -> PXECore.QualificationEvidenceRecord
    func revokeQualificationEvidence(
        id: UUID,
        reason: String
    ) async throws -> PXECore.QualificationEvidenceRecord
    func acceptQualificationCampaign(
        _ campaign: PXECore.QualificationCampaignRecord
    ) async throws -> PXECore.QualificationCampaignRecord
    func revokeQualificationCampaign(
        id: UUID,
        reason: String
    ) async throws -> PXECore.QualificationCampaignRecord
    func listDownloads() async throws -> PXECore.DownloadListing
    /// Resolves a retained file by authoritative job identity in the app-owned
    /// control plane. Callers never supply a path or gain boot publication rights.
    func completedDownloadFileURL(for jobID: UUID) async throws -> URL
    func prepareWindowsDriverArchiveExtraction(_ request: WindowsDriverArchivePreparationRequest) async throws -> WindowsDriverArchivePlanReview
    func startWindowsDriverArchiveExtraction(planID: UUID, expectedRequestSHA256: String) async throws -> WindowsDriverExtractedSourceReview
    func adoptExtractedWindowsDriverSource(sourceID: UUID, expectedReceiptSHA256: String) async throws -> WindowsDriverSourceRecord
    func prepareExtractedWindowsDriverPackage(sourceID: UUID, expectedReceiptSHA256: String, infRelativePath: String) async throws -> URL
    func discardExtractedWindowsDriverSource(sourceID: UUID, expectedReceiptSHA256: String) async throws
    func windowsServicingStatus() async throws -> WindowsServicingWorkflowStatus
    func enrollWindowsServicingWorker(_ request: WindowsServicingEnrollmentRequest) async throws
    func prepareWindowsServicingPlan(_ request: WindowsServicingPreparationRequest) async throws -> WindowsServicingPlanReview
    func startWindowsServicingPlan(planID: UUID, expectedManifestSHA256: String) async throws -> WindowsServicingCandidateReview
    func cancelWindowsServicing() async throws
    func reconcileWindowsServicing() async throws
    func windowsServicingCandidateURL(id: UUID, expectedSHA256: String) async throws -> URL
    func discardWindowsServicingCandidate(id: UUID, expectedSHA256: String) async throws
    func listWindowsDriverSources() async throws -> [PXECore.WindowsDriverSourceRecord]
    func upsertWindowsDriverSource(_ record: PXECore.WindowsDriverSourceRecord) async throws
    /// Removes inventory metadata only; source and prepared package bytes stay intact.
    func removeWindowsDriverSource(_ deletion: PXECore.WindowsDriverSourceDeletion) async throws
    func listImageLocations(
        for imageID: UUID
    ) async throws -> PXECore.ImageLocationDisclosureListing
    func attachReferencedImageLocation(
        from url: URL,
        to imageID: UUID,
        expectedRevision: UInt64
    ) async throws -> PXECore.ImageLocationDisclosureListing
    func detachImageLocation(
        id locationID: UUID,
        from imageID: UUID,
        expectedRevision: UInt64
    ) async throws -> PXECore.ImageLocationDisclosureListing
    func setPrimaryImageLocation(
        id locationID: UUID,
        for imageID: UUID,
        expectedRevision: UInt64
    ) async throws -> PXECore.ImageLocationDisclosureListing
    func preflightManagedCopyRemoval(
        imageID: UUID,
        locationID: UUID
    ) async throws -> StudioImageRemovalPreflight
    func installUserTrustedDownloadSource(
        _ request: PXECore.UserTrustedDownloadSourceInstallRequest
    ) async throws -> PXECore.DownloadSourceMutationResult
    func removeUserTrustedDownloadSource(
        _ request: PXECore.UserTrustedDownloadSourceRemovalRequest
    ) async throws -> PXECore.DownloadSourceMutationResult
    func createDownloadJob(_ request: PXECore.DownloadJobCreationRequest) async throws -> PXECore.DownloadJobMutationResult
    func controlDownloadJob(_ request: PXECore.DownloadJobControlRequest) async throws -> PXECore.DownloadJobMutationResult
    func installRecipePack(_ request: PXECore.RecipePackInstallRequest) async throws -> PXECore.RecipePackMutationResult
    func activateRecipePack(_ request: PXECore.RecipePackActivationRequest) async throws -> PXECore.RecipePackMutationResult
    func rollbackRecipePack(_ request: PXECore.RecipePackRollbackRequest) async throws -> PXECore.RecipePackMutationResult
    func removeRecipePack(_ request: PXECore.RecipePackRemovalRequest) async throws -> PXECore.RecipePackMutationResult
    func listLibraryTaxonomy() async throws -> StudioLibraryTaxonomy
    func listCatalogOperations() async throws -> [PXECore.CatalogOperation]
    func preflightImageRemoval(imageID: UUID) async throws -> StudioImageRemovalPreflight
    func executeImageRemoval(_ preflight: StudioImageRemovalPreflight) async throws -> StudioSnapshot
    func upsertLibrarySource(_ source: StudioLibrarySource) async throws -> StudioLibrarySourceListing
    func removeLibrarySource(_ source: StudioLibrarySource) async throws -> StudioLibrarySourceListing
    func commitLibrarySourceScan(_ result: PXECore.LibrarySourceScanResult) async throws -> StudioLibrarySourceListing
    func pruneLibrarySourceDerivedCache(
        _ source: StudioLibrarySource
    ) async throws -> PXECore.LibrarySourceDerivedCachePruneResult
    func reconcileLibrarySourceObservation(
        source: StudioLibrarySource,
        observation: StudioDiscoveredLibraryImage
    ) async throws -> PXECore.LibrarySourceObservationReconciliationResult
    func addLibrarySourceObservationAsReference(
        source: StudioLibrarySource,
        observation: StudioDiscoveredLibraryImage,
        preferMetadataVerification: Bool
    ) async throws -> PXECore.LibrarySourceObservationReconciliationResult
    func prepareReferencedImage(
        source: StudioLibrarySource,
        observation: StudioDiscoveredLibraryImage,
        imageID: UUID,
        referencedLocationID: UUID,
        expectedCatalogRevision: UInt64
    ) async throws -> PXECore.ReferencedImagePreparationResult
    func upsertImageCategory(_ category: PXECore.ImageCategory) async throws -> StudioLibraryTaxonomy
    func removeImageCategory(_ id: UUID) async throws -> StudioLibraryTaxonomy
    func upsertImageTag(_ tag: PXECore.ImageTag) async throws -> StudioLibraryTaxonomy
    func removeImageTag(_ id: UUID) async throws -> StudioLibraryTaxonomy
    func applyImageMetadataBulk(_ request: PXECore.ImageMetadataBulkRequest) async throws -> PXECore.ImageMetadataBulkResult
    func setProfileEnabled(_ id: UUID, enabled: Bool) async throws -> StudioSnapshot
    func makeDefaultProfile(_ id: UUID) async throws -> StudioSnapshot
    func upsertProfile(_ profile: PXECore.BootProfile) async throws -> StudioSnapshot
    func removeProfile(id: UUID, expectedRevision: UInt64) async throws -> StudioSnapshot
    func reorderProfiles(_ order: PXECore.BootProfileOrder) async throws -> StudioSnapshot
    func runDiagnostics(configuration: StudioServerConfiguration) async throws -> StudioSnapshot
    func heartbeat() async throws -> StudioSnapshot
    func prepareForApplicationTermination()
}

extension StudioServiceFacade {
    func prepareWindowsDriverArchiveExtraction(_ request: WindowsDriverArchivePreparationRequest) async throws -> WindowsDriverArchivePlanReview { throw WindowsServicingError.workerUnavailable }
    func startWindowsDriverArchiveExtraction(planID: UUID, expectedRequestSHA256: String) async throws -> WindowsDriverExtractedSourceReview { throw WindowsServicingError.workerUnavailable }
    func adoptExtractedWindowsDriverSource(sourceID: UUID, expectedReceiptSHA256: String) async throws -> WindowsDriverSourceRecord { throw WindowsServicingError.workerUnavailable }
    func prepareExtractedWindowsDriverPackage(sourceID: UUID, expectedReceiptSHA256: String, infRelativePath: String) async throws -> URL { throw WindowsServicingError.workerUnavailable }
    func discardExtractedWindowsDriverSource(sourceID: UUID, expectedReceiptSHA256: String) async throws { throw WindowsServicingError.workerUnavailable }
    func windowsServicingStatus() async throws -> WindowsServicingWorkflowStatus { throw WindowsServicingError.workerUnavailable }
    func enrollWindowsServicingWorker(_ request: WindowsServicingEnrollmentRequest) async throws { throw WindowsServicingError.workerUnavailable }
    func prepareWindowsServicingPlan(_ request: WindowsServicingPreparationRequest) async throws -> WindowsServicingPlanReview { throw WindowsServicingError.workerUnavailable }
    func startWindowsServicingPlan(planID: UUID, expectedManifestSHA256: String) async throws -> WindowsServicingCandidateReview { throw WindowsServicingError.workerUnavailable }
    func cancelWindowsServicing() async throws { throw WindowsServicingError.workerUnavailable }
    func reconcileWindowsServicing() async throws { throw WindowsServicingError.workerUnavailable }
    func windowsServicingCandidateURL(id: UUID, expectedSHA256: String) async throws -> URL { throw WindowsServicingError.workerUnavailable }
    func discardWindowsServicingCandidate(id: UUID, expectedSHA256: String) async throws { throw WindowsServicingError.workerUnavailable }

    // The current hosted control plane implements these native-only actions.
    // Retained facades/stubs do not fabricate an empty approval authority.
    func listLocalRecipeTrust() async throws -> PXECore.LocalRecipeTrustListing {
        throw ServiceError.invalidConfiguration("Local recipe trust requires the current installed IPXease application.")
    }

    func approveLocalRecipeTrust(
        _ request: PXECore.LocalRecipeTrustApprovalRequest
    ) async throws -> PXECore.LocalRecipeTrustMutationResult {
        throw ServiceError.invalidConfiguration("Local recipe trust requires the current installed IPXease application.")
    }

    func revokeLocalRecipeTrust(
        _ request: PXECore.LocalRecipeTrustRevocationRequest
    ) async throws -> PXECore.LocalRecipeTrustMutationResult {
        throw ServiceError.invalidConfiguration("Local recipe trust requires the current installed IPXease application.")
    }

    func reapproveLocalRecipeTrust(
        _ request: PXECore.LocalRecipeTrustReapprovalRequest
    ) async throws -> PXECore.LocalRecipeTrustMutationResult {
        throw ServiceError.invalidConfiguration("Local recipe trust requires the current installed IPXease application.")
    }

    var managedLibraryURL: URL? { nil }
    var supportsManagedWindowsReinspection: Bool { false }

    func startWindowsServicingQualificationCapture(
        configuration: StudioServerConfiguration,
        imageID: UUID,
        profileID: UUID,
        reference: WindowsServicingQualificationCandidateReference,
        durationSeconds: Int
    ) async throws -> StudioSnapshot {
        throw ServiceError.invalidConfiguration("Testing a derived Windows candidate requires the current IPXease application and its authenticated candidate capture route.")
    }

    func reinspectManagedWindowsImage(
        imageID: UUID,
        expectedCatalogRevision: UInt64,
        progress: ManagedLibrary.ProgressHandler?
    ) async throws -> StudioSnapshot {
        throw ServiceError.invalidConfiguration("This service cannot recheck a managed Windows ISO. Open the current installed IPXease application.")
    }

    func bootPayloadStorageStatus() async throws -> BootPayloadStorageStatus {
        throw StudioServiceError.bootStorageStatusUnavailable
    }

    func identifyImageWithGemma(
        imageID: UUID, expectedSHA256: String, expectedByteCount: Int64
    ) async throws -> PXECore.GemmaImageIdentificationResult {
        throw StudioServiceError.gemmaImageIdentificationUnavailable
    }

    func completedDownloadFileURL(for jobID: UUID) async throws -> URL {
        _ = jobID
        throw StudioServiceError.completedDownloadAccessUnavailable
    }

    func gemmaAssistancePolicyStatus() async throws -> PXECore.GemmaAssistanceStatus {
        // Preserve retained facade implementations' existing status semantics.
        try await gemmaAssistanceStatus()
    }

    func gemmaAssistanceStatus() async throws -> PXECore.GemmaAssistanceStatus {
        throw StudioServiceError.gemmaAssistanceUnavailable
    }

    func restoreGemmaAssistancePolicy(
        _ request: PXECore.GemmaAssistancePolicyRequest
    ) async throws -> PXECore.GemmaAssistanceStatus {
        // Retained implementations keep their existing active setter semantics.
        try await setGemmaAssistancePolicy(request)
    }

    func setGemmaAssistancePolicy(
        _ request: PXECore.GemmaAssistancePolicyRequest
    ) async throws -> PXECore.GemmaAssistanceStatus {
        _ = request
        throw StudioServiceError.gemmaAssistanceUnavailable
    }
}

enum StudioServiceError: LocalizedError {
    case invalidImage
    case helperUnavailable
    case profileUnavailable
    case gemmaAssistanceUnavailable
    case gemmaImageIdentificationUnavailable
    case completedDownloadAccessUnavailable
    case bootStorageStatusUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidImage: "The selected file is not a readable ISO image."
        case .helperUnavailable: "IPXease could not reach its privileged helper."
        case .profileUnavailable: "The selected boot profile no longer exists."
        case .gemmaAssistanceUnavailable:
            "IPXease could not confirm the on-device AI assistance policy."
        case .gemmaImageIdentificationUnavailable:
            "Image identification is unavailable in this service connection. Use the local IPXease workspace."
        case .bootStorageStatusUnavailable:
            "Storage measurement is unavailable in this service connection. Use the local IPXease workspace."
        case .completedDownloadAccessUnavailable:
            "This service cannot reveal retained downloads. Use the installed IPXease local workspace to access them."
        }
    }
}

@MainActor
enum StudioServiceEnvironment {
    /// The application is the sole control-plane composition. Environment
    /// values cannot reactivate the retired privileged control-plane lane.
    static func makeDefault(environment: [String: String] = ProcessInfo.processInfo.environment) -> any StudioServiceFacade {
        _ = environment
        return InProcessStudioService()
    }
}

private protocol StudioCommandMutationResult {
    func validateStudioCommand(_ commandID: UUID) throws
}

extension PXECore.DownloadJobMutationResult: StudioCommandMutationResult {
    fileprivate func validateStudioCommand(_ commandID: UUID) throws {
        try validate(commandID: commandID)
    }
}

extension PXECore.RecipePackMutationResult: StudioCommandMutationResult {
    fileprivate func validateStudioCommand(_ commandID: UUID) throws {
        try validate(commandID: commandID)
    }
}

extension PXECore.ImageLocationMutationResult: StudioCommandMutationResult {
    fileprivate func validateStudioCommand(_ commandID: UUID) throws {
        guard self.commandID == commandID else {
            throw DaemonXPCContractError.embeddedCommandMismatch
        }
    }
}

/// Production composition root for the signed launch daemon. Constructing this
/// adapter only creates inert registration/connection objects; it never installs
/// the helper or starts a listener. Privileged work begins only after an explicit
/// user action and an enabled SMAppService registration.
@MainActor
final class ProductionStudioService: StudioServiceFacade, PrivilegedRunnerServicing {
    enum SnapshotEnrichmentMode: Sendable {
        case controlPlane
        case runnerSurface
    }

    private struct ReadOnlyISOAccess {
        let fileHandle: FileHandle
        let bookmarkData: Data?
        let volumeName: String?
    }

    private struct ReadOnlySourceObservationAccess {
        let fileHandle: FileHandle
        let bookmarkData: Data
        let sourceLease: PXECore.LibrarySourceLease
    }

    private struct SessionRateObservation {
        var bytesPerSecond: Double
        var observedAt: Date
    }

    private static let maximumProjectedEvents = 4_096
    private static let maximumActivityEvents = 512
    private static let maximumSessionEvents = 128
    private let snapshotEnrichmentMode: SnapshotEnrichmentMode
    private let registration = HelperServiceRegistration()
    private var client = ServiceXPCClient()
    private var isConnected = false
    private let statusReads = StudioStatusReadOrder()
    private var snapshot = StudioSnapshot.empty
    private var imageRemovalCommandIDs: [UUID: UUID] = [:]
    private let serviceEventReplay = StudioEventReplay()
    private var serviceEventSequences: Set<UInt64> = []
    private var projectedServiceEvents: [PXECore.ServiceEvent] = []
    private var projectedActivityEvents: [StudioActivityEvent] = []
    private var removalHistory = StudioRemovalWarningHistory()
    private var sessionEventsBySessionID: [UUID: [PXECore.ClientSessionEvent]] = [:]
    private var sessionRatesBySessionID: [UUID: SessionRateObservation] = [:]
    private var diagnosticReportsByKind: [PXECore.DiagnosticKind: PXECore.DiagnosticReport] = [:]

    init(snapshotEnrichmentMode: SnapshotEnrichmentMode = .controlPlane) {
        self.snapshotEnrichmentMode = snapshotEnrichmentMode
    }

    var includesControlPlaneSnapshotEnrichment: Bool {
        snapshotEnrichmentMode == .controlPlane
    }

    var modeDescription: String {
        switch registration.status {
        case .enabled: "Signed privileged helper"
        case .requiresApproval: "Helper approval required"
        case .notRegistered: "Helper not registered"
        case .notFound: "Helper unavailable"
        }
    }

    var initialSnapshot: StudioSnapshot { snapshot }
    let requiresEnabledHelper = true
    let requiresEnabledRunner = true
    let supportsProfileEditing = true

    func start(
        configuration: StudioServerConfiguration,
        hostsProxyDHCPForUserAccount: DaemonUserAccount? = nil
    ) async throws -> StudioSnapshot {
        try await connect()
        let response = try await client.send(payload: .start(DaemonStartPayload(
            interfaceName: configuration.interfaceName,
            address: configuration.address,
            httpPort: configuration.httpPort,
            proxyModeOnly: configuration.proxyModeOnly,
            hostsProxyDHCPForUserAccount: hostsProxyDHCPForUserAccount
        )))
        snapshot = try await decodeSnapshot(response)
        return snapshot
    }

    func startQualificationCapture(
        configuration: StudioServerConfiguration,
        imageID: UUID,
        profileID: UUID?,
        firmware: PXECore.FirmwareMode,
        durationSeconds: Int,
        windowsSMBMode: PXECore.WindowsSMBProfileMode?,
        clientBinding: String?
    ) async throws -> StudioSnapshot {
        try await connect()
        let response = try await client.send(payload: .start(DaemonStartPayload(
            interfaceName: configuration.interfaceName,
            address: configuration.address,
            httpPort: configuration.httpPort,
            proxyModeOnly: configuration.proxyModeOnly,
            qualificationCapture: DaemonQualificationCapturePayload(
                imageID: imageID,
                firmware: firmware,
                durationSeconds: durationSeconds,
                profileID: profileID,
                windowsSMBMode: windowsSMBMode,
                clientBinding: clientBinding
            )
        )))
        snapshot = try await decodeSnapshot(response)
        return snapshot
    }

    func stop() async throws -> StudioSnapshot {
        try await connect()
        let response = try await client.send(payload: .stop(DaemonStopPayload(
            reason: "applicationQuit",
            gracePeriod: 10
        )))
        snapshot = try await decodeSnapshot(response)
        return snapshot
    }

    /// Installs the sealed mini-TFTP payload on the privileged runner
    /// (design Phase C): the daemon verifies the staged directory against
    /// the manifest and serves it read-only on UDP 69.
    func installMiniTFTPPayload(
        manifest: MiniTFTPPayloadManifest,
        payloadRoot: URL
    ) async throws -> MiniTFTPPayloadInstallResult {
        try await connect()
        let response = try await client.send(payload: .installMiniTFTPPayload(
            DaemonMiniTFTPPayloadInstall(manifest: manifest, payloadRoot: payloadRoot)
        ))
        guard case .miniTFTPPayloadInstalled(let result) = response else {
            throw DaemonXPCContractError.kindMismatch
        }
        return result
    }

    func clearMiniTFTPPayload() async throws {
        try await connect()
        _ = try await client.send(payload: .clearMiniTFTPPayload)
    }

    func prepareForHelperMaintenance() async throws -> StudioSnapshot {
        try await connect()
        let response = try await client.send(payload: .stop(DaemonStopPayload(
            reason: "helperMaintenance",
            gracePeriod: 10,
            holdForMaintenance: true
        )))
        snapshot = try await decodeSnapshot(response)
        return snapshot
    }

    // This retained XPC client hosts no download manager. The remote service
    // must still admit a maintenance Stop before installation.
    func hasUnsettledHostedDownloads() async -> Bool { false }

    private enum SnapshotRead {
        case passive(ticket: Int)
        case afterCommand(checkpoint: Int)
    }

    func refreshSnapshot() async throws -> StudioSnapshot {
        try await statusReads.perform { ticket in
            try await readSnapshot(.passive(ticket: ticket))
        }
    }

    func refreshAfterCommand() async throws -> StudioSnapshot {
        try await readSnapshot(.afterCommand(checkpoint: statusReads.settled))
    }

    private func readSnapshot(_ purpose: SnapshotRead) async throws -> StudioSnapshot {
        try await connectForStatus()
        let read = try await StudioStatusReadOrder.readCurrentStatus(current: { client }) {
            try await $0.send(payload: .snapshot(PXECore.SnapshotRequest()))
        }
        return try await decodeSnapshot(read.response, observing: read.source, purpose: purpose)
    }

    func importImage(from url: URL) async throws -> StudioSnapshot {
        try await connect()
        return try await withSecurityScopedReadOnlyISO(at: url) { access in
            let payload = DaemonImportPayload(originalFilename: url.lastPathComponent)
            let response = try await self.client.importImage(
                readOnlyFileHandle: access.fileHandle,
                payload: payload
            )
            self.snapshot = try await self.decodeSnapshot(response)
            return self.snapshot
        }
    }

    func removeImage(id: UUID) async throws -> StudioSnapshot {
        try await connect()
        let preflight = try await preflightImageRemoval(imageID: id)
        return try await executeImageRemoval(preflight)
    }

    func claimManagementOwner(proof: Data) async throws {
        try await connect()
        _ = try await client.send(payload: .claimManagementOwner(
            PXECore.ManagementOwnerClaim(
                authorizationExternalForm: proof,
                requestsInteractiveAuthorization: proof.isEmpty
            )
        ))
    }

    /// One-shot Phase B migration through the runner: the daemon copies the
    /// legacy root-owned data root into the user-owned target.
    func prepareDataRoot(
        at targetRoot: URL
    ) async throws -> PXECore.DataRootMigrationDisposition {
        try await connect()
        let response = try await client.send(payload: .migrateDataRoot(
            DaemonDataRootMigrationPayload(
                targetRoot: targetRoot,
                targetUserIdentifier: geteuid()
            )
        ))
        guard case .dataRootMigrated(let result) = response else {
            throw DaemonXPCContractError.kindMismatch
        }
        try result.validate()
        return result.disposition
    }

    func launchTestClient(
        interfaceName: String,
        firmware: PXECore.FirmwareMode,
        diskMegabytes: Int,
        displayCocoa: Bool
    ) async throws -> PXECore.TestClientStatus {
        try await connect()
        let response = try await client.send(payload: .launchTestClient(
            DaemonTestClientLaunchPayload(
                interfaceName: interfaceName,
                firmware: firmware,
                captureImageID: nil,
                diskMegabytes: diskMegabytes,
                displayCocoa: displayCocoa
            )
        ))
        guard case .testClientLaunched(let status) = response else {
            throw ServiceError.invalidConfiguration("The helper returned an unexpected test-client response.")
        }
        return status
    }

    func stopTestClient() async throws -> PXECore.TestClientStatus {
        try await connect()
        let response = try await client.send(payload: .stopTestClient(DaemonTestClientStopPayload()))
        guard case .testClientStopped(let status) = response else {
            throw ServiceError.invalidConfiguration("The helper returned an unexpected test-client stop response.")
        }
        return status
    }

    func testClientStatus() async throws -> PXECore.TestClientStatus {
        try await connect()
        let response = try await client.send(payload: .testClientStatus(DaemonTestClientStatusRequest()))
        guard case .testClientStatus(let status) = response else {
            throw ServiceError.invalidConfiguration("The helper returned an unexpected test-client status response.")
        }
        return status
    }

    func listLibrarySources() async throws -> StudioLibrarySourceListing {
        try await connect()
        let response = try await client.send(payload: .listLibrarySources(
            PXECore.LibrarySourceListingRequest()
        ))
        return adapt(try decodeLibrarySourceListing(response))
    }

    func listRecipePacks() async throws -> PXECore.RecipePackListing {
        try await connect()
        let response = try await client.send(payload: .listRecipePacks(.init()))
        guard case .recipePacksListed(let listing) = response else {
            throw DaemonXPCContractError.kindMismatch
        }
        try listing.validate()
        return listing
    }

    func listQualificationAuthority() async throws -> PXECore.QualificationAuthoritySnapshot {
        try await connect()
        let response = try await client.send(payload: .listQualificationAuthority(.init()))
        guard case .qualificationAuthorityListed(let snapshot) = response else {
            throw DaemonXPCContractError.kindMismatch
        }
        try snapshot.validate()
        return snapshot
    }

    func acceptQualificationEvidence(
        _ record: PXECore.QualificationEvidenceRecord
    ) async throws -> PXECore.QualificationEvidenceRecord {
        try await connect()
        let response = try await client.send(payload: .acceptQualificationEvidence(.init(record: record)))
        guard case .qualificationEvidenceAccepted(let accepted) = response else {
            throw DaemonXPCContractError.kindMismatch
        }
        try accepted.validate()
        return accepted
    }

    func revokeQualificationEvidence(
        id: UUID,
        reason: String
    ) async throws -> PXECore.QualificationEvidenceRecord {
        try await connect()
        let response = try await client.send(payload: .revokeQualificationEvidence(.init(
            id: id,
            reason: reason
        )))
        guard case .qualificationEvidenceRevoked(let revoked) = response else {
            throw DaemonXPCContractError.kindMismatch
        }
        try revoked.validate()
        return revoked
    }

    func acceptQualificationCampaign(
        _ campaign: PXECore.QualificationCampaignRecord
    ) async throws -> PXECore.QualificationCampaignRecord {
        try await connect()
        let response = try await client.send(payload: .acceptQualificationCampaign(.init(
            campaign: campaign
        )))
        guard case .qualificationCampaignAccepted(let accepted) = response else {
            throw DaemonXPCContractError.kindMismatch
        }
        try accepted.validate()
        return accepted
    }

    func revokeQualificationCampaign(
        id: UUID,
        reason: String
    ) async throws -> PXECore.QualificationCampaignRecord {
        try await connect()
        let response = try await client.send(payload: .revokeQualificationCampaign(.init(
            id: id,
            reason: reason
        )))
        guard case .qualificationCampaignRevoked(let revoked) = response else {
            throw DaemonXPCContractError.kindMismatch
        }
        try revoked.validate()
        return revoked
    }

    func listDownloads() async throws -> PXECore.DownloadListing {
        try await connect()
        let response = try await client.send(payload: .listDownloads(.init()))
        guard case .downloadsListed(let listing) = response else {
            throw DaemonXPCContractError.kindMismatch
        }
        try listing.validate()
        return listing
    }

    func listImageLocations(
        for imageID: UUID
    ) async throws -> PXECore.ImageLocationDisclosureListing {
        try await connect()
        let response = try await client.send(payload: .listImageLocations(
            PXECore.ImageLocationListingRequest(imageID: imageID)
        ))
        guard case .imageLocationsListed(let listing) = response else {
            throw DaemonXPCContractError.kindMismatch
        }
        try listing.validate()
        guard listing.canonicalImageID == imageID else {
            throw DaemonXPCContractError.kindMismatch
        }
        return listing
    }

    func attachReferencedImageLocation(
        from url: URL,
        to imageID: UUID,
        expectedRevision: UInt64
    ) async throws -> PXECore.ImageLocationDisclosureListing {
        try await connect()
        return try await withSecurityScopedReadOnlyISO(at: url, createsBookmark: true) { access in
            guard let bookmark = access.bookmarkData else {
                throw StudioServiceError.invalidImage
            }
            let hintParts = [url.lastPathComponent, access.volumeName]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let displayHint = String(
                hintParts.joined(separator: " — ")
                    .replacingOccurrences(of: "\0", with: "")
                    .replacingOccurrences(of: "\r", with: " ")
                    .replacingOccurrences(of: "\n", with: " ")
                    .prefix(512)
            )
            let attachment = PXECore.ImageLocationAttachmentRequest(
                imageID: imageID,
                expectedRevision: expectedRevision,
                originalFilename: url.lastPathComponent,
                bookmarkData: bookmark,
                volumeIdentifierHint: displayHint.isEmpty ? nil : displayHint
            )
            try attachment.validate()
            let response = try await self.client.attachImageLocation(
                readOnlyFileHandle: access.fileHandle,
                request: attachment
            )
            guard case .imageLocationAttached(let result) = response else {
                throw DaemonXPCContractError.kindMismatch
            }
            return result.listing
        }
    }

    /// Keeps the security-scoped grant and descriptor alive until the helper has
    /// consumed the request. The helper receives no client-controlled path.
    private func withSecurityScopedReadOnlyISO<Result>(
        at url: URL,
        createsBookmark: Bool = false,
        operation: @MainActor (ReadOnlyISOAccess) async throws -> Result
    ) async throws -> Result {
        guard url.pathExtension.lowercased() == "iso" else {
            throw StudioServiceError.invalidImage
        }
        let didAccessSecurityScope = url.startAccessingSecurityScopedResource()
        defer {
            if didAccessSecurityScope {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let access: ReadOnlyISOAccess
        do {
            let bookmark = try createsBookmark
                ? url.bookmarkData(
                    options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                    includingResourceValuesForKeys: [.volumeNameKey],
                    relativeTo: nil
                )
                : nil
            access = ReadOnlyISOAccess(
                fileHandle: try FileHandle(forReadingFrom: url),
                bookmarkData: bookmark,
                volumeName: try? url.resourceValues(forKeys: [.volumeNameKey]).volumeName
            )
        } catch {
            throw StudioServiceError.invalidImage
        }
        defer { try? access.fileHandle.close() }
        return try await operation(access)
    }

    func detachImageLocation(
        id locationID: UUID,
        from imageID: UUID,
        expectedRevision: UInt64
    ) async throws -> PXECore.ImageLocationDisclosureListing {
        let request = PXECore.ImageLocationDetachmentRequest(
            imageID: imageID,
            locationID: locationID,
            expectedRevision: expectedRevision
        )
        try request.validate()
        let result: PXECore.ImageLocationMutationResult = try await typedMutation(
            .detachImageLocation(request)
        ) { payload in
            guard case .imageLocationDetached(let result) = payload else { return nil }
            return result
        }
        return result.listing
    }

    func setPrimaryImageLocation(
        id locationID: UUID,
        for imageID: UUID,
        expectedRevision: UInt64
    ) async throws -> PXECore.ImageLocationDisclosureListing {
        let request = PXECore.ImageLocationPrimarySelectionRequest(
            imageID: imageID,
            locationID: locationID,
            expectedRevision: expectedRevision
        )
        try request.validate()
        let result: PXECore.ImageLocationMutationResult = try await typedMutation(
            .setPrimaryImageLocation(request)
        ) { payload in
            guard case .primaryImageLocationSet(let result) = payload else { return nil }
            return result
        }
        return result.listing
    }

    func createDownloadJob(
        _ request: PXECore.DownloadJobCreationRequest
    ) async throws -> PXECore.DownloadJobMutationResult {
        try request.validate()
        return try await typedMutation(.createDownloadJob(request)) { payload in
            guard case .downloadJobCreated(let result) = payload else { return nil }
            return result
        }
    }

    func installUserTrustedDownloadSource(
        _ request: PXECore.UserTrustedDownloadSourceInstallRequest
    ) async throws -> PXECore.DownloadSourceMutationResult {
        try request.validate()
        return try await typedMutation(.installUserTrustedDownloadSource(request)) { payload in
            guard case .userTrustedDownloadSourceInstalled(let result) = payload else { return nil }
            return result
        }
    }

    func removeUserTrustedDownloadSource(
        _ request: PXECore.UserTrustedDownloadSourceRemovalRequest
    ) async throws -> PXECore.DownloadSourceMutationResult {
        try request.validate()
        return try await typedMutation(.removeUserTrustedDownloadSource(request)) { payload in
            guard case .userTrustedDownloadSourceRemoved(let result) = payload else { return nil }
            return result
        }
    }

    func controlDownloadJob(
        _ request: PXECore.DownloadJobControlRequest
    ) async throws -> PXECore.DownloadJobMutationResult {
        try request.validate()
        return try await typedMutation(.controlDownloadJob(request)) { payload in
            guard case .downloadJobControlled(let result) = payload else { return nil }
            return result
        }
    }

    private func typedMutation<Result: StudioCommandMutationResult>(
        _ payload: DaemonXPCRequestPayload,
        decode: (DaemonXPCResponsePayload) -> Result?
    ) async throws -> Result {
        try await connect()
        let request = DaemonXPCRequest(payload: payload)
        let response = try await sendWithReconnectRetry(request)
        let responsePayload = try response.successPayload(for: request)
        guard let result = decode(responsePayload) else {
            throw DaemonXPCContractError.kindMismatch
        }
        try result.validateStudioCommand(request.commandID)
        return result
    }

    func installRecipePack(
        _ request: PXECore.RecipePackInstallRequest
    ) async throws -> PXECore.RecipePackMutationResult {
        try request.validate()
        return try await typedMutation(.installRecipePack(request)) { payload in
            guard case .recipePackInstalled(let result) = payload else { return nil }
            return result
        }
    }

    func activateRecipePack(
        _ request: PXECore.RecipePackActivationRequest
    ) async throws -> PXECore.RecipePackMutationResult {
        try request.validate()
        return try await typedMutation(.activateRecipePack(request)) { payload in
            guard case .recipePackActivated(let result) = payload else { return nil }
            return result
        }
    }

    func rollbackRecipePack(
        _ request: PXECore.RecipePackRollbackRequest
    ) async throws -> PXECore.RecipePackMutationResult {
        try request.validate()
        return try await typedMutation(.rollbackRecipePack(request)) { payload in
            guard case .recipePackRolledBack(let result) = payload else { return nil }
            return result
        }
    }

    func removeRecipePack(
        _ request: PXECore.RecipePackRemovalRequest
    ) async throws -> PXECore.RecipePackMutationResult {
        try request.validate()
        return try await typedMutation(.removeRecipePack(request)) { payload in
            guard case .recipePackRemoved(let result) = payload else { return nil }
            return result
        }
    }

    func listLibraryTaxonomy() async throws -> StudioLibraryTaxonomy {
        try await listLibraryMetadata(kinds: [
            PXECore.CatalogMetadataKind.operations,
            PXECore.CatalogMetadataKind.categories,
            .tags,
            .categoryMemberships,
            .tagMemberships,
        ])
    }

    func listCatalogOperations() async throws -> [PXECore.CatalogOperation] {
        try await listLibraryMetadata(kinds: [.operations]).operations
    }

    private func listLibraryMetadata(
        kinds: [PXECore.CatalogMetadataKind]
    ) async throws -> StudioLibraryTaxonomy {
        try await connect()
        var taxonomy = StudioLibraryTaxonomy.empty
        for kind in kinds {
            var cursor: PXECore.CatalogMetadataCursor?
            var pageCount = 0
            repeat {
                guard pageCount < 4_096 else {
                    throw PXECore.CatalogMetadataContractError.invalid(
                        "The bounded library taxonomy listing did not terminate."
                    )
                }
                pageCount += 1
                let request = PXECore.CatalogMetadataListingRequest(kind: kind, cursor: cursor)
                let response = try await client.send(payload: .listCatalogMetadata(request))
                guard case .catalogMetadataListed(let page) = response else {
                    throw DaemonXPCContractError.kindMismatch
                }
                try page.validate(for: request)
                switch page.values {
                case .operations(let values): taxonomy.operations.append(contentsOf: values)
                case .categories(let values): taxonomy.categories.append(contentsOf: values)
                case .tags(let values): taxonomy.tags.append(contentsOf: values)
                case .categoryMemberships(let values): taxonomy.categoryMemberships.append(contentsOf: values)
                case .tagMemberships(let values): taxonomy.tagMemberships.append(contentsOf: values)
                default: throw DaemonXPCContractError.kindMismatch
                }
                cursor = page.nextCursor
            } while cursor != nil
        }
        return taxonomy
    }

    func listWindowsDriverSources() async throws -> [PXECore.WindowsDriverSourceRecord] {
        try await connect()
        var cursor: PXECore.CatalogMetadataCursor?
        var records: [PXECore.WindowsDriverSourceRecord] = []
        var pageCount = 0
        repeat {
            guard pageCount < 4_096 else {
                throw PXECore.CatalogMetadataContractError.invalid(
                    "The bounded Windows driver-source listing did not terminate."
                )
            }
            pageCount += 1
            let request = PXECore.CatalogMetadataListingRequest(
                kind: .windowsDriverSources,
                cursor: cursor
            )
            let response = try await client.send(payload: .listCatalogMetadata(request))
            guard case .catalogMetadataListed(let page) = response else {
                throw DaemonXPCContractError.kindMismatch
            }
            try page.validate(for: request)
            guard case .windowsDriverSources(let values) = page.values else {
                throw DaemonXPCContractError.kindMismatch
            }
            records.append(contentsOf: values)
            cursor = page.nextCursor
        } while cursor != nil
        return records
    }

    func upsertWindowsDriverSource(
        _ record: PXECore.WindowsDriverSourceRecord
    ) async throws {
        _ = try await mutateCatalogMetadata(.upsertWindowsDriverSource(record))
    }

    func removeWindowsDriverSource(_ deletion: PXECore.WindowsDriverSourceDeletion) async throws {
        _ = try await mutateCatalogMetadata(.removeWindowsDriverSource(deletion))
    }

    func preflightImageRemoval(imageID: UUID) async throws -> StudioImageRemovalPreflight {
        try await imageRemovalPreflight(for: PXECore.ImageRemovalPreflightRequest(
            imageID: imageID,
            targets: [.catalogRecord, .managedISOCopy, .extractedAssets]
        ))
    }

    func preflightManagedCopyRemoval(
        imageID: UUID,
        locationID: UUID
    ) async throws -> StudioImageRemovalPreflight {
        try await imageRemovalPreflight(for: PXECore.ImageRemovalPreflightRequest(
            imageID: imageID,
            targets: [.managedImageLocation(locationID)]
        ))
    }

    private func imageRemovalPreflight(
        for payload: PXECore.ImageRemovalPreflightRequest
    ) async throws -> StudioImageRemovalPreflight {
        try await connect()
        let request = DaemonXPCRequest(
            payload: .preflightImageRemoval(payload)
        )
        let response = try await sendWithReconnectRetry(request)
        guard case .imageRemovalPrepared(let typed) = try response.successPayload(for: request) else {
            throw DaemonXPCContractError.kindMismatch
        }
        return StudioImageRemovalPreflight(core: typed.preflight)
    }

    func executeImageRemoval(_ preflight: StudioImageRemovalPreflight) async throws -> StudioSnapshot {
        guard let confirmationToken = preflight.confirmationToken else {
            throw StudioServiceError.invalidImage
        }
        try await connect()
        let commandID = imageRemovalCommandIDs[confirmationToken] ?? UUID()
        imageRemovalCommandIDs[confirmationToken] = commandID
        let request = DaemonXPCRequest(
            commandID: commandID,
            payload: .removeImage(PXECore.ImageRemovalExecutionRequest(
                confirmationToken: confirmationToken
            ))
        )
        let response = try await sendWithReconnectRetry(request)
        guard case .imageRemoved(let typed) = try response.successPayload(for: request),
              typed.auditResult.imageID == preflight.imageID else {
            throw DaemonXPCContractError.kindMismatch
        }
        imageRemovalCommandIDs.removeValue(forKey: confirmationToken)
        return try await applyImageRemovalResponse(typed, loadProfiles: { [self] in
            try await catalogProfiles()
        }) {
            let refreshRequest = DaemonXPCRequest(payload: .snapshot(PXECore.SnapshotRequest()))
            let refreshResponse = try await sendWithReconnectRetry(refreshRequest)
            return try decodeCoreSnapshot(try refreshResponse.successPayload(for: refreshRequest))
        }
    }

    /// Applies the authoritative removal result to app state. Kept internal so
    /// the adapter's optional-snapshot refresh and cleanup-pending behavior can
    /// be verified without constructing a privileged XPC connection in tests.
    func applyImageRemovalResponse(
        _ response: PXECore.ImageRemovalResponse,
        loadProfiles: (@MainActor () async throws -> [PXECore.BootProfile])? = nil,
        fetchSnapshot: @MainActor () async throws -> PXECore.ServiceSnapshot
    ) async throws -> StudioSnapshot {
        // The catalog commit and its audit remain authoritative even when
        // generating the convenience snapshot failed. Fetch it separately
        // instead of replaying the already committed deletion.
        if removalHistory.record(response) {
            snapshot.activity = removalHistory.merging(snapshot.activity, limit: Self.maximumActivityEvents)
        }
        let authoritativeSnapshot: PXECore.ServiceSnapshot
        if let freshSnapshot = response.snapshot {
            authoritativeSnapshot = freshSnapshot
        } else {
            authoritativeSnapshot = try await fetchSnapshot()
        }
        var hydratedSnapshot = authoritativeSnapshot
        if let loadProfiles {
            hydratedSnapshot.profiles = try await loadProfiles()
        }
        snapshot = presentAndStore(hydratedSnapshot)
        return snapshot
    }

    func upsertLibrarySource(_ source: StudioLibrarySource) async throws -> StudioLibrarySourceListing {
        try await connect()
        let response = try await client.send(payload: .upsertLibrarySource(
            PXECore.LibrarySourceUpsertRequest(source: source.asCore())
        ))
        return adapt(try decodeLibrarySourceListing(response))
    }

    func removeLibrarySource(_ source: StudioLibrarySource) async throws -> StudioLibrarySourceListing {
        try await connect()
        let response = try await client.send(payload: .removeLibrarySource(
            PXECore.LibrarySourceRemovalRequest(
                sourceID: source.id,
                expectedRevision: source.revision
            )
        ))
        return adapt(try decodeLibrarySourceListing(response))
    }

    func commitLibrarySourceScan(_ result: PXECore.LibrarySourceScanResult) async throws -> StudioLibrarySourceListing {
        try await connect()
        let response = try await client.send(payload: .commitLibrarySourceScan(
            PXECore.LibrarySourceScanCommitRequest(result: result)
        ))
        return adapt(try decodeLibrarySourceListing(response))
    }

    func pruneLibrarySourceDerivedCache(
        _ source: StudioLibrarySource
    ) async throws -> PXECore.LibrarySourceDerivedCachePruneResult {
        try await connect()
        let request = PXECore.LibrarySourceDerivedCachePruneRequest(
            sourceID: source.id,
            expectedSourceRevision: source.revision
        )
        let response = try await client.send(payload: .pruneLibrarySourceDerivedCache(request))
        guard case .librarySourceDerivedCachePruned(let result) = response else {
            throw DaemonXPCContractError.kindMismatch
        }
        try result.validate(for: request)
        return result
    }

    func reconcileLibrarySourceObservation(
        source: StudioLibrarySource,
        observation: StudioDiscoveredLibraryImage
    ) async throws -> PXECore.LibrarySourceObservationReconciliationResult {
        try await performLibrarySourceObservationReconciliation(
            source: source,
            observation: observation,
            intent: .verifyOnly,
            admissionEvidence: nil
        )
    }

    func addLibrarySourceObservationAsReference(
        source: StudioLibrarySource,
        observation: StudioDiscoveredLibraryImage,
        preferMetadataVerification: Bool = false
    ) async throws -> PXECore.LibrarySourceObservationReconciliationResult {
        if preferMetadataVerification {
            // Metadata-fast admission: attach from the folder metadata
            // (authority seal + byte count); the full hash and the
            // mounted-evidence classification upgrade the card later.
            guard observation.identity == nil else {
                throw StudioServiceError.invalidImage
            }
            return try await performLibrarySourceObservationReconciliation(
                source: source,
                observation: observation,
                intent: .addReference,
                admissionEvidence: .init(
                    observationFingerprintSHA256: observation.observationFingerprintSHA256,
                    contentSHA256: nil,
                    verifiedByteCount: observation.byteCount
                ),
                preferMetadataVerification: true
            )
        }
        guard let identity = observation.identity,
              identity.state == .verifiedUnmatched else {
            throw StudioServiceError.invalidImage
        }
        return try await performLibrarySourceObservationReconciliation(
            source: source,
            observation: observation,
            intent: .addReference,
            admissionEvidence: .init(identity: identity)
        )
    }

    func prepareReferencedImage(
        source: StudioLibrarySource,
        observation: StudioDiscoveredLibraryImage,
        imageID: UUID,
        referencedLocationID: UUID,
        expectedCatalogRevision: UInt64
    ) async throws -> PXECore.ReferencedImagePreparationResult {
        try await connect()
        guard source.id == observation.sourceID,
              source.isEnabled,
              source.isHealthy,
              !source.bookmarkIsStale,
              observation.availability == .available,
              let identity = observation.identity,
              identity.state == .attached,
              identity.canonicalImageID == imageID,
              identity.imageLocationID == referencedLocationID,
              identity.verifiedByteCount == observation.byteCount else {
            throw StudioServiceError.invalidImage
        }

        return try await withReadOnlySourceObservation(source: source, observation: observation) { access in
            let request = PXECore.ReferencedImagePreparationRequest(
                imageID: imageID,
                referencedLocationID: referencedLocationID,
                expectedCatalogRevision: expectedCatalogRevision,
                sourceID: source.id,
                observationID: observation.id,
                expectedSourceRevision: source.revision,
                observationFingerprintSHA256: identity.observationFingerprintSHA256,
                expectedSHA256: identity.contentSHA256,
                expectedByteCount: identity.verifiedByteCount,
                createInitialProfile: true,
                preferredDisplayName: nil,
                sourceLease: access.sourceLease
            )
            try request.validate()
            let commandID = UUID()
            let response = try await performWithReconnectRetry(
                shouldRetry: Self.isIndeterminateDescriptorOutcome
            ) {
                // A retry deliberately keeps the command identity while the
                // XPC client creates a fresh correlation/deadline envelope.
                try await self.client.prepareReferencedImage(
                    readOnlyFileHandle: access.fileHandle,
                    request: request,
                    commandID: commandID
                )
            }
            guard case .referencedImagePrepared(let result) = response else {
                throw DaemonXPCContractError.kindMismatch
            }
            try result.validate(commandID: commandID, for: request)
            return result
        }
    }

    private func performLibrarySourceObservationReconciliation(
        source: StudioLibrarySource,
        observation: StudioDiscoveredLibraryImage,
        intent: PXECore.LibrarySourceObservationReconciliationIntent,
        admissionEvidence: PXECore.LibrarySourceObservationAdmissionEvidence?,
        preferMetadataVerification: Bool = false
    ) async throws -> PXECore.LibrarySourceObservationReconciliationResult {
        try await connect()
        guard source.id == observation.sourceID,
              source.isEnabled,
              observation.availability == .available || observation.availability == .changed else {
            throw StudioServiceError.invalidImage
        }
        return try await withReadOnlySourceObservation(source: source, observation: observation) { access in
            let request = PXECore.LibrarySourceObservationReconciliationRequest(
                sourceID: source.id,
                observationID: observation.id,
                expectedSourceRevision: source.revision,
                bookmarkData: access.bookmarkData,
                intent: intent,
                admissionEvidence: admissionEvidence,
                sourceLease: access.sourceLease,
                preferMetadataVerification: preferMetadataVerification
            )
            try request.validate()
            let commandID = UUID()
            let response = try await performWithReconnectRetry(
                shouldRetry: Self.isIndeterminateDescriptorOutcome
            ) {
                // A retry deliberately keeps the command identity while the
                // XPC client creates a fresh correlation/deadline envelope.
                try await self.client.reconcileLibrarySourceObservation(
                    readOnlyFileHandle: access.fileHandle,
                    request: request,
                    commandID: commandID
                )
            }
            guard case .librarySourceObservationReconciled(let result) = response else {
                throw DaemonXPCContractError.kindMismatch
            }
            return result
        }
    }

    /// Resolves the app-owned folder grant and opens the persisted relative path
    /// component-by-component. The XPC request carries only IDs, revision,
    /// bookmark authority, and the already-open read-only descriptor.
    private func withReadOnlySourceObservation<Result>(
        source: StudioLibrarySource,
        observation: StudioDiscoveredLibraryImage,
        operation: @MainActor (ReadOnlySourceObservationAccess) async throws -> Result
    ) async throws -> Result {
        let coreSource = source.asCore()
        let scopedAccess = try FoundationLibrarySourceAccessResolver().resolve(coreSource)
        defer { scopedAccess.close() }
        let relativePath = try ManagedRelativePath(observation.relativePath)
        guard relativePath.lastComponent == observation.filename,
              observation.filename.lowercased().hasSuffix(".iso") else {
            throw StudioServiceError.invalidImage
        }

        var candidateURL = scopedAccess.rootURL
        for component in relativePath.components {
            candidateURL.appendPathComponent(component, isDirectory: false)
        }
        let bookmark = try candidateURL.bookmarkData(
            options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
            includingResourceValuesForKeys: [
                .fileResourceIdentifierKey,
                .volumeIdentifierKey,
                .contentModificationDateKey,
                .fileSizeKey,
            ],
            relativeTo: nil
        )
        let handle = try Self.openReadOnlyObservation(
            relativePath,
            beneath: scopedAccess.rootURL,
            expectedByteCount: observation.byteCount
        )
        defer { try? handle.close() }
        let lease = try PXECore.LibrarySourceLease.issue(
            source: coreSource,
            observationID: observation.id,
            observationFingerprintSHA256: observation.observationFingerprintSHA256,
            contentSHA256: observation.identity?.contentSHA256,
            verifiedByteCount: observation.byteCount,
            bookmarkSHA256: PXECore.OpaqueBookmarkGrant.digest(bookmark),
            generation: source.revision
        )
        return try await operation(ReadOnlySourceObservationAccess(
            fileHandle: handle,
            bookmarkData: bookmark,
            sourceLease: lease
        ))
    }

    private nonisolated static func openReadOnlyObservation(
        _ relativePath: ManagedRelativePath,
        beneath rootURL: URL,
        expectedByteCount: Int64
    ) throws -> FileHandle {
        var currentDescriptor = Darwin.open(
            rootURL.path,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        guard currentDescriptor >= 0 else { throw StudioServiceError.invalidImage }
        defer {
            if currentDescriptor >= 0 { _ = Darwin.close(currentDescriptor) }
        }

        for component in relativePath.components.dropLast() {
            let nextDescriptor = component.withCString {
                Darwin.openat(
                    currentDescriptor,
                    $0,
                    O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
                )
            }
            guard nextDescriptor >= 0 else { throw StudioServiceError.invalidImage }
            _ = Darwin.close(currentDescriptor)
            currentDescriptor = nextDescriptor
        }

        guard let filename = relativePath.components.last else {
            throw StudioServiceError.invalidImage
        }
        let fileDescriptor = filename.withCString {
            Darwin.openat(currentDescriptor, $0, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        }
        guard fileDescriptor >= 0 else { throw StudioServiceError.invalidImage }
        var metadata = stat()
        guard fstat(fileDescriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              fcntl(fileDescriptor, F_GETFL) & O_ACCMODE == O_RDONLY,
              Int64(metadata.st_size) == expectedByteCount else {
            _ = Darwin.close(fileDescriptor)
            throw StudioServiceError.invalidImage
        }
        return FileHandle(fileDescriptor: fileDescriptor, closeOnDealloc: true)
    }

    func upsertImageCategory(_ category: PXECore.ImageCategory) async throws -> StudioLibraryTaxonomy {
        _ = try await mutateCatalogMetadata(.upsertCategory(category))
        return try await listLibraryTaxonomy()
    }

    func removeImageCategory(_ id: UUID) async throws -> StudioLibraryTaxonomy {
        _ = try await mutateCatalogMetadata(.removeCategory(id))
        return try await listLibraryTaxonomy()
    }

    func upsertImageTag(_ tag: PXECore.ImageTag) async throws -> StudioLibraryTaxonomy {
        _ = try await mutateCatalogMetadata(.upsertTag(tag))
        return try await listLibraryTaxonomy()
    }

    func removeImageTag(_ id: UUID) async throws -> StudioLibraryTaxonomy {
        _ = try await mutateCatalogMetadata(.removeTag(id))
        return try await listLibraryTaxonomy()
    }

    func applyImageMetadataBulk(
        _ request: PXECore.ImageMetadataBulkRequest
    ) async throws -> PXECore.ImageMetadataBulkResult {
        try await connect()
        let response = try await client.send(payload: .bulkMutateImageMetadata(request))
        guard case .imageMetadataBulkMutated(let result) = response else {
            throw DaemonXPCContractError.kindMismatch
        }
        try result.validate(for: request)
        return result
    }

    func setProfileEnabled(_ id: UUID, enabled: Bool) async throws -> StudioSnapshot {
        var profile = try await catalogProfile(id: id)
        profile.isEnabled = enabled
        if !enabled { profile.isDefault = false }
        profile.updatedAt = Date()
        _ = try await mutateCatalogMetadata(.upsertProfile(profile))
        return try await refreshAfterCommand()
    }

    func makeDefaultProfile(_ id: UUID) async throws -> StudioSnapshot {
        var profile = try await catalogProfile(id: id)
        profile.isEnabled = true
        profile.isDefault = true
        profile.updatedAt = Date()
        _ = try await mutateCatalogMetadata(.upsertProfile(profile))
        return try await refreshAfterCommand()
    }

    func upsertProfile(_ profile: PXECore.BootProfile) async throws -> StudioSnapshot {
        _ = try await mutateCatalogMetadata(.upsertProfile(profile))
        return try await refreshAfterCommand()
    }

    func removeProfile(id: UUID, expectedRevision: UInt64) async throws -> StudioSnapshot {
        _ = try await mutateCatalogMetadata(.removeProfile(.init(
            id: id,
            expectedRevision: expectedRevision
        )))
        return try await refreshAfterCommand()
    }

    func reorderProfiles(_ order: PXECore.BootProfileOrder) async throws -> StudioSnapshot {
        _ = try await mutateCatalogMetadata(.reorderProfiles(order))
        return try await refreshAfterCommand()
    }

    private func catalogProfile(id: UUID) async throws -> PXECore.BootProfile {
        if let profile = try await catalogProfiles().first(where: { $0.id == id }) {
            return profile
        }
        throw StudioServiceError.profileUnavailable
    }

    private func catalogProfiles(observing source: ServiceXPCClient? = nil) async throws -> [PXECore.BootProfile] {
        try await connect()
        return try await collectCatalogProfiles { [self] request in
            let response = try await sendObservation(.listCatalogMetadata(request), observing: source)
            guard case .catalogMetadataListed(let page) = response else {
                throw DaemonXPCContractError.kindMismatch
            }
            return page
        }
    }

    func collectCatalogProfiles(
        fetchPage: @MainActor (PXECore.CatalogMetadataListingRequest) async throws -> PXECore.CatalogMetadataPage
    ) async throws -> [PXECore.BootProfile] {
        var cursor: PXECore.CatalogMetadataCursor?
        var result: [PXECore.BootProfile] = []
        repeat {
            let request = PXECore.CatalogMetadataListingRequest(
                kind: .profiles,
                cursor: cursor
            )
            let page = try await fetchPage(request)
            try page.validate(for: request)
            guard case .profiles(let profiles) = page.values else {
                throw DaemonXPCContractError.kindMismatch
            }
            result.append(contentsOf: profiles)
            cursor = page.nextCursor
        } while cursor != nil
        return result
    }

    private func mutateCatalogMetadata(
        _ mutation: PXECore.CatalogMetadataMutation
    ) async throws -> PXECore.CatalogMetadataMutationReceipt {
        try await connect()
        let response = try await client.send(payload: .mutateCatalogMetadata(
            .init(mutation: mutation)
        ))
        guard case .catalogMetadataMutated(let receipt) = response else {
            throw DaemonXPCContractError.kindMismatch
        }
        return receipt
    }

    func runDiagnostics(configuration: StudioServerConfiguration) async throws -> StudioSnapshot {
        try await connect()
        let response = try await client.send(
            payload: .diagnostics(DaemonDiagnosticPayload(
                selectedInterface: configuration.interfaceName,
                address: configuration.address,
                httpPort: configuration.httpPort
            ))
        )
        snapshot = try await decodeSnapshot(response)
        return snapshot
    }

    func heartbeat() async throws -> StudioSnapshot {
        try await statusReads.perform { ticket in
            try await connectForStatus()
            let read = try await StudioStatusReadOrder.readCurrentStatus(current: { client }, reconnect: { [self] in
                try statusReads.check(ticket)
                resetConnection()
                try await connectForStatus()
            }) {
                try await $0.send(payload: .heartbeat(DaemonHeartbeatPayload(
                    processIdentifier: ProcessInfo.processInfo.processIdentifier
                )))
            }
            return try await decodeSnapshot(
                read.response, observing: read.source, purpose: .passive(ticket: ticket)
            )
        }
    }

    func prepareForApplicationTermination() {
        resetConnection()
    }

    private func connectForStatus() async throws {
        let source = client
        do {
            try await connect()
        } catch {
            try checkObservation(source)
            throw error
        }
    }

    private func connect() async throws {
        guard registration.status == .enabled else {
            throw StudioServiceError.helperUnavailable
        }
        if !isConnected {
            let source = client
            source.resume()
            _ = try await source.negotiateVersion()
            guard source === client else { throw CancellationError() }
            isConnected = true
        }
    }

    private func resetConnection() {
        client.invalidate()
        client = ServiceXPCClient()
        isConnected = false
    }

    private func refreshServiceEvents(observing source: ServiceXPCClient?) async throws {
        try await synchronizeServiceEvents { [self] request in
            let response = try await sendObservation(.listServiceEvents(request), observing: source)
            guard case .serviceEventsListed(let page) = response else {
                throw DaemonXPCContractError.kindMismatch
            }
            return page
        }
    }

    func synchronizeServiceEvents(
        fetchPage: @MainActor (PXECore.ServiceEventListingRequest) async throws -> PXECore.ServiceEventPage
    ) async throws {
        try await serviceEventReplay.synchronize(fetchPage: fetchPage) { page, _ in
            if page.discontinuity != .none {
                resetServiceEventProjection()
            }
            for event in page.events where serviceEventSequences.insert(event.sequence).inserted {
                ingestServiceEvent(event)
            }
        }
    }

    private func resetServiceEventProjection() {
        serviceEventSequences.removeAll(keepingCapacity: true)
        projectedServiceEvents.removeAll(keepingCapacity: true)
        projectedActivityEvents.removeAll(keepingCapacity: true)
        sessionEventsBySessionID.removeAll(keepingCapacity: true)
        sessionRatesBySessionID.removeAll(keepingCapacity: true)
        diagnosticReportsByKind.removeAll(keepingCapacity: true)
        snapshot.activity = removalHistory.warnings
    }

    private func ingestServiceEvent(_ event: PXECore.ServiceEvent) {
        projectedServiceEvents.append(event)
        if projectedServiceEvents.count > Self.maximumProjectedEvents {
            let removalCount = projectedServiceEvents.count - Self.maximumProjectedEvents
            let removedEvents = Array(projectedServiceEvents.prefix(removalCount))
            let removedSequences = removedEvents.map(\.sequence)
            projectedServiceEvents.removeFirst(removalCount)
            serviceEventSequences.subtract(removedSequences)
            rebuildSessionProjection(affectedBy: removedEvents)
        }

        if let activity = adaptActivityEvent(event) {
            projectedActivityEvents.insert(activity, at: 0)
            if projectedActivityEvents.count > Self.maximumActivityEvents {
                projectedActivityEvents.removeLast(
                    projectedActivityEvents.count - Self.maximumActivityEvents
                )
            }
        }

        switch event.payload {
        case .sessionEvent(let sessionID, let sessionEvent):
            var events = sessionEventsBySessionID[sessionID] ?? []
            if !events.contains(where: { $0.id == sessionEvent.id || $0.sequence == sessionEvent.sequence }) {
                events.append(sessionEvent)
                events.sort { $0.sequence < $1.sequence }
                if events.count > Self.maximumSessionEvents {
                    events.removeFirst(events.count - Self.maximumSessionEvents)
                }
                sessionEventsBySessionID[sessionID] = events
            }
        case .transferObserved(let transfer):
            guard transfer.transport == .http,
                  let sessionID = transfer.sessionID,
                  let elapsedNanoseconds = transfer.elapsedNanoseconds,
                  elapsedNanoseconds > 0 else { break }
            sessionRatesBySessionID[sessionID] = SessionRateObservation(
                bytesPerSecond: (Double(transfer.bytesTransferred) * 1_000_000_000)
                    / Double(elapsedNanoseconds),
                observedAt: event.timestamp
            )
        case .diagnosticCompleted(let report):
            if diagnosticReportsByKind[report.kind].map({ $0.generatedAt <= report.generatedAt }) ?? true {
                diagnosticReportsByKind[report.kind] = report
            }
        default:
            break
        }
    }

    private func rebuildSessionProjection(affectedBy removedEvents: [PXECore.ServiceEvent]) {
        let affectedSessionIDs = Set(removedEvents.compactMap { event -> UUID? in
            switch event.payload {
            case .sessionEvent(let sessionID, _): sessionID
            case .transferObserved(let transfer): transfer.sessionID
            default: nil
            }
        })
        guard !affectedSessionIDs.isEmpty else { return }

        for sessionID in affectedSessionIDs {
            let events = projectedServiceEvents.compactMap { event -> PXECore.ClientSessionEvent? in
                guard case .sessionEvent(let candidateID, let sessionEvent) = event.payload,
                      candidateID == sessionID else { return nil }
                return sessionEvent
            }.suffix(Self.maximumSessionEvents)
            if events.isEmpty {
                sessionEventsBySessionID.removeValue(forKey: sessionID)
            } else {
                sessionEventsBySessionID[sessionID] = Array(events)
            }

            let rate = projectedServiceEvents.reversed().compactMap { event -> SessionRateObservation? in
                guard case .transferObserved(let transfer) = event.payload,
                      transfer.transport == .http,
                      transfer.sessionID == sessionID,
                      let elapsedNanoseconds = transfer.elapsedNanoseconds,
                      elapsedNanoseconds > 0 else { return nil }
                return SessionRateObservation(
                    bytesPerSecond: (Double(transfer.bytesTransferred) * 1_000_000_000)
                        / Double(elapsedNanoseconds),
                    observedAt: event.timestamp
                )
            }.first
            if let rate {
                sessionRatesBySessionID[sessionID] = rate
            } else {
                sessionRatesBySessionID.removeValue(forKey: sessionID)
            }
        }
    }

    var serviceEventProjectionIndexCountsForTesting: (sessionEvents: Int, sessionRates: Int) {
        (sessionEventsBySessionID.count, sessionRatesBySessionID.count)
    }

    func ingestServiceEventForTesting(_ event: PXECore.ServiceEvent) {
        ingestServiceEvent(event)
    }

    private func adaptActivityEvent(_ event: PXECore.ServiceEvent) -> StudioActivityEvent? {
        let level: StudioActivityLevel
        let title: String
        let detail: String
        let symbol: String
        switch event.payload {
        case .snapshotChanged, .sessionChanged:
            return nil
        case .gemmaAdvisoryAudit:
            // The installed daemon is a runner-only surface and is not an
            // authority for Gemma execution history. In-process replay owns
            // this projection.
            return nil
        case .stateChanged(let state):
            switch state {
            case .stopped:
                (level, title, detail, symbol) = (.success, "PXE server stopped", "All managed listeners are stopped.", "stop.circle.fill")
            case .starting:
                (level, title, detail, symbol) = (.info, "PXE server starting", "The daemon is starting managed network services.", "play.circle")
            case .running:
                (level, title, detail, symbol) = (.success, "PXE server online", "Managed network services are running.", "checkmark.circle.fill")
            case .stopping:
                (level, title, detail, symbol) = (.info, "PXE server stopping", "The daemon is closing managed network services.", "stop.circle")
            case .degraded:
                (level, title, detail, symbol) = (.warning, "PXE server degraded", "One or more authoritative service observations are degraded.", "exclamationmark.triangle.fill")
            case .failed:
                (level, title, detail, symbol) = (.error, "PXE server failed", "The daemon reported a failed service state.", "xmark.octagon.fill")
            }
        case .importJobChanged(let job):
            switch job.state {
            case .queued, .running:
                level = .info
                title = "Image import in progress"
                symbol = "arrow.down.doc"
            case .succeeded:
                level = .success
                title = "Image import completed"
                symbol = "checkmark.circle.fill"
            case .failed:
                level = .error
                title = "Image import failed"
                symbol = "xmark.octagon.fill"
            case .cancelled:
                level = .warning
                title = "Image import cancelled"
                symbol = "nosign"
            }
            detail = job.errorDescription ?? job.message
                ?? "Import phase: \(job.phase.rawValue)."
        case .operationChanged(let operation):
            let operationName: String = switch operation.kind {
            case .importImage: "Image import"
            case .prepareReferencedImage: "Referenced image preparation"
            case .reinspectManagedWindowsImage: "Windows image preparation"
            case .removeImage: "Image removal"
            case .scanSource: "Library scan"
            case .downloadMedia: "Media download"
            case .verifyCompatibility: "Compatibility verification"
            case .publishCatalog: "Boot-menu publication"
            }
            switch operation.phase {
            case .complete:
                level = .success
                symbol = "checkmark.circle.fill"
            case .failed:
                level = .error
                symbol = "xmark.octagon.fill"
            case .cancelled, .awaitingAction:
                level = .warning
                symbol = "exclamationmark.triangle.fill"
            case .queued, .running:
                level = .info
                symbol = "clock.fill"
            }
            title = "\(operationName): \(operation.phase.rawValue)"
            detail = operation.kind == .removeImage
                ? "Check Operations for removal status."
                : operation.message ?? "The durable operation phase changed."
        case .sessionEvent(_, let sessionEvent):
            level = sessionEvent.stage == .failed ? .error
                : sessionEvent.stage == .completed ? .success : .info
            title = "Client session: \(sessionEvent.stage.rawValue)"
            detail = sessionEvent.message
            symbol = sessionEvent.stage == .failed ? "xmark.octagon.fill"
                : sessionEvent.stage == .completed ? "checkmark.circle.fill" : "laptopcomputer"
        case .serviceChanged(let service):
            level = service.lifecycle == .failed ? .error
                : service.lifecycle == .running ? .success : .info
            title = "\(service.kind.rawValue): \(service.lifecycle.rawValue)"
            detail = service.lastError
                ?? service.healthEvidence.last?.summary
                ?? "The authoritative service observation changed."
            symbol = service.lifecycle == .failed ? "xmark.octagon.fill" : "gearshape.2.fill"
        case .transferObserved(let transfer):
            level = .info
            title = "\(transfer.transport == .http ? "HTTP" : "TFTP") transfer observed"
            let byteCount = ByteCountFormatter.string(
                fromByteCount: transfer.bytesTransferred,
                countStyle: .file
            )
            if let elapsedNanoseconds = transfer.elapsedNanoseconds {
                let boundedRate = PXECore.ServiceTransferObservation.wholeBytesPerSecond(
                    byteCount: transfer.bytesTransferred,
                    elapsedNanoseconds: elapsedNanoseconds
                )
                detail = "\(byteCount) measured at \(ByteCountFormatter.string(fromByteCount: boundedRate, countStyle: .file))/s."
            } else {
                detail = "\(byteCount) completed; this transport did not expose an elapsed duration."
            }
            symbol = "arrow.down.circle.fill"
        case .diagnosticCompleted(let report):
            switch report.status {
            case .passed:
                level = .success
                symbol = "checkmark.circle.fill"
            case .warning, .unavailable:
                level = .warning
                symbol = "exclamationmark.triangle.fill"
            case .failed:
                level = .error
                symbol = "xmark.octagon.fill"
            }
            title = "Diagnostics: \(report.status.rawValue)"
            detail = report.summary
        case .log(let diagnosticLevel, let message):
            switch diagnosticLevel {
            case .information:
                level = .info
                symbol = "info.circle.fill"
            case .warning:
                level = .warning
                symbol = "exclamationmark.triangle.fill"
            case .error, .critical:
                level = .error
                symbol = "xmark.octagon.fill"
            }
            title = "Service \(diagnosticLevel.rawValue)"
            detail = message
        }
        return StudioActivityEvent(
            id: UUID(),
            date: event.timestamp,
            level: level,
            title: title,
            detail: detail,
            symbol: symbol
        )
    }

    private func sendWithReconnectRetry(_ request: DaemonXPCRequest) async throws -> DaemonXPCResponse {
        try await performWithReconnectRetry(
            shouldRetry: StudioStatusReadOrder.isRetryableXPCTransportError
        ) {
            try await self.client.send(request)
        }
    }

    /// Serialize requests that share this retry path. Passive status
    /// reads can overlap and check their connection and read order separately.
    private let requestGate = AsyncRequestGate()

    private func performWithReconnectRetry<Result: Sendable>(
        shouldRetry: @escaping @Sendable (Error) -> Bool,
        operation: @MainActor () async throws -> Result
    ) async throws -> Result {
        try await requestGate.run {
            do {
                return try await operation()
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                guard shouldRetry(error) else { throw error }
                resetConnection()
                try await connect()
                return try await operation()
            }
        }
    }

    nonisolated static func isIndeterminateDescriptorOutcome(_ error: Error) -> Bool {
        if let contractError = error as? DaemonXPCContractError,
           contractError == .deadlineExceeded {
            return true
        }
        return StudioStatusReadOrder.isRetryableXPCTransportError(error)
    }

    private func sendObservation(
        _ payload: DaemonXPCRequestPayload, observing source: ServiceXPCClient?
    ) async throws -> DaemonXPCResponsePayload {
        guard let source else { return try await client.send(payload: payload) }
        // An enrichment failure from a retired client cannot settle this
        // status read or trigger another heartbeat on its replacement.
        try checkObservation(source)
        let read = try await StudioStatusReadOrder.readCurrentStatus(current: { client }) {
            try await $0.send(payload: payload)
        }
        return read.response
    }

    private func checkObservation(_ source: ServiceXPCClient?) throws {
        guard let source else { return }
        try Task.checkCancellation()
        guard source === client else { throw CancellationError() }
    }

    private func decodeSnapshot(
        _ response: DaemonXPCResponsePayload,
        observing source: ServiceXPCClient? = nil,
        purpose: SnapshotRead? = nil
    ) async throws -> StudioSnapshot {
        try checkObservation(source)
        var backend = try decodeCoreSnapshot(response)
        // A foreground operation (for example Start) can also request a
        // runner snapshot. Return its reply without regressing the cache.
        func present(_ value: PXECore.ServiceSnapshot) throws -> StudioSnapshot {
            switch purpose {
            case .passive(let ticket):
                try statusReads.check(ticket)
            case .afterCommand(let checkpoint) where checkpoint != statusReads.settled:
                return adapt(value)
            default:
                statusReads.retirePending()
            }
            return presentAndStore(value)
        }
        guard includesControlPlaneSnapshotEnrichment else { return try present(backend) }
        // The privileged runner lane does not serve catalog metadata or
        // service events (in-app carve-out); enrichment is best-effort there.
        do {
            backend.profiles = try await catalogProfiles(observing: source)
        } catch let error as PXECore.ServiceErrorDTO where error.code == "runnerOnly" {
            // Profiles are supplied by the in-process lane in the split design.
        }
        try checkObservation(source)
        do {
            try await refreshServiceEvents(observing: source)
        } catch let error as PXECore.ServiceErrorDTO where error.code == "runnerOnly" {
            // Service events are supplied by the in-process lane in the split design.
        }
        try checkObservation(source)
        backend = applyServiceEventProjection(to: backend)
        return try present(backend)
    }

    func applyServiceEventProjection(
        to backend: PXECore.ServiceSnapshot
    ) -> PXECore.ServiceSnapshot {
        var backend = backend
        backend.sessions = hydrateSessionEvents(in: backend.sessions)
        if !diagnosticReportsByKind.isEmpty {
            backend.diagnostics = diagnosticReportsByKind.values.sorted {
                $0.generatedAt > $1.generatedAt
            }
        }
        return backend
    }

    private func hydrateSessionEvents(
        in telemetry: PXECore.TelemetryValue<[PXECore.ClientSession]>
    ) -> PXECore.TelemetryValue<[PXECore.ClientSession]> {
        func hydrate(_ sessions: [PXECore.ClientSession]) -> [PXECore.ClientSession] {
            sessions.map { session in
                var session = session
                let replayed = sessionEventsBySessionID[session.id] ?? []
                var mergedByID: [UUID: PXECore.ClientSessionEvent] = [:]
                for event in session.events + replayed { mergedByID[event.id] = event }
                let merged = mergedByID.values.sorted { $0.sequence < $1.sequence }
                session.events = Array(merged.suffix(Self.maximumSessionEvents))
                return session
            }
        }
        switch telemetry {
        case .available(let sessions, let observedAt):
            return .available(value: hydrate(sessions), observedAt: observedAt)
        case .stale(let sessions, let observedAt):
            return .stale(value: hydrate(sessions), observedAt: observedAt)
        case .unavailable(let observedAt, let reason):
            return .unavailable(observedAt: observedAt, reason: reason)
        }
    }

    private func decodeCoreSnapshot(_ response: DaemonXPCResponsePayload) throws -> PXECore.ServiceSnapshot {
        switch response {
        case .snapshot(let snapshot),
             .managementOwnerClaimed(let snapshot),
             .serverStarted(let snapshot),
             .serverStopped(let snapshot),
             .heartbeatAccepted(let snapshot),
             .imageImported(let snapshot),
             .diagnosticsCompleted(let snapshot):
            return snapshot
        default:
            throw DaemonXPCContractError.kindMismatch
        }
    }

    private func decodeLibrarySourceListing(
        _ response: DaemonXPCResponsePayload
    ) throws -> PXECore.LibrarySourceListing {
        switch response {
        case .librarySourcesListed(let listing),
             .librarySourceUpserted(let listing),
             .librarySourceRemoved(let listing),
             .librarySourceScanCommitted(let listing):
            return listing
        default:
            throw DaemonXPCContractError.kindMismatch
        }
    }

    func presentAndStore(
        _ backend: PXECore.ServiceSnapshot,
        now: Date = Date()
    ) -> StudioSnapshot {
        let presented = adapt(backend, now: now)
        snapshot = presented
        return presented
    }

    func adapt(_ backend: PXECore.ServiceSnapshot, now: Date = Date()) -> StudioSnapshot {
        let images = backend.images.map(adaptImage)
        let imageNames = Dictionary(uniqueKeysWithValues: images.map { ($0.id, $0.name) })
        let profileNames = Dictionary(uniqueKeysWithValues: backend.profiles.map { ($0.id, $0.name) })
        let sessions = (backend.sessions.value ?? []).map {
            adaptSession(
                $0,
                imageNames: imageNames,
                profileNames: profileNames,
                now: now,
                staleAfter: backend.staleAfter
            )
        }
        let throughput: [StudioThroughputPoint]
        switch backend.throughput {
        case .available(let value, let observedAt):
            var points = snapshot.throughput.suffix(29).map { $0 }
            points.append(StudioThroughputPoint(
                date: observedAt,
                megabytesPerSecond: Double(value.bytesPerSecond) / 1_000_000
            ))
            throughput = points
        case .stale(let value, let observedAt):
            if snapshot.throughput.isEmpty {
                throughput = [StudioThroughputPoint(
                    date: observedAt,
                    megabytesPerSecond: Double(value.bytesPerSecond) / 1_000_000
                )]
            } else {
                throughput = snapshot.throughput
            }
        case .unavailable:
            throughput = []
        }
        let componentByKind = StudioServiceRows.components(backend.services)
        let activity = removalHistory.merging(
            projectedActivityEvents + snapshot.activity, limit: Self.maximumActivityEvents
        )

        let presentation: (serverAddress: String, selectedInterface: String, interfaceLabel: String)
        if let configuration = backend.configuration {
            presentation = (
                configuration.serverAddress.rawValue,
                configuration.interfaceName,
                configuration.interfaceName
            )
        } else {
            // A successful helper response with no saved server configuration
            // is connected-but-unconfigured. Reset all related presentation
            // fields together so a prior configured snapshot cannot leak a
            // stale address or interface beside the neutral label.
            presentation = ("Not configured", "—", "—")
        }

        var adapted = StudioSnapshot(
            connectionState: .available,
            serviceInstanceID: backend.instanceID,
            phase: adaptPhase(backend.state),
            statusMessage: backend.statusMessage,
            serverAddress: presentation.serverAddress,
            selectedInterface: presentation.selectedInterface,
            interfaceLabel: presentation.interfaceLabel,
            images: images,
            profiles: backend.profiles.map { profile in
                StudioBootProfile(
                    id: profile.id,
                    name: profile.name,
                    subtitle: imageNames[profile.imageID] ?? "Validated boot profile",
                    imageID: profile.imageID,
                    isEnabled: profile.isEnabled,
                    isDefault: profile.isDefault,
                    timeoutSeconds: profile.timeoutSeconds,
                    firmware: profile.allowedFirmware.map(\.rawValue).joined(separator: " + "),
                    sortOrder: profile.sortOrder,
                    allowedFirmware: profile.allowedFirmware,
                    kernelArguments: profile.kernelArguments,
                    customScript: profile.customScript,
                    installMode: profile.installMode,
                    windowsSMBMode: profile.windowsSMBMode,
                    automatedInstall: profile.automatedInstall,
                    unattendedPayload: profile.unattendedPayload,
                    customization: profile.customization,
                    revision: profile.revision,
                    createdAt: profile.createdAt,
                    updatedAt: profile.updatedAt
                )
            },
            activeBootMenu: backend.activeBootMenu,
            sessions: sessions,
            services: StudioServiceKind.allCases.map { kind in
                guard let component = componentByKind[coreKind(kind)] else {
                    return unavailableService(kind: kind, observedAt: backend.updatedAt)
                }
                return adaptService(component, kind: kind)
            },
            throughput: throughput,
            sessionTelemetryAvailability: adaptAvailability(backend.sessions.availability),
            throughputTelemetryAvailability: adaptAvailability(backend.throughput.availability),
            activeTransferTelemetryAvailability: adaptAvailability(backend.activeTransferCount.availability),
            sessionTelemetryMessage: backend.sessions.unavailableReason,
            sessionTelemetryObservedAt: backend.sessions.observedAt,
            throughputTelemetryMessage: backend.throughput.unavailableReason,
            activeTransferTelemetryMessage: backend.activeTransferCount.unavailableReason,
            activity: activity,
            diagnostics: adaptDiagnostics(backend.diagnostics),
            importJobs: backend.importJobs,
            authoritativeActiveWorkCount: backend.activeTransferCount.value,
            libraryBytes: images.reduce(0) { $0 + $1.sizeBytes },
            revision: Int(clamping: backend.revision),
            generatedAt: backend.updatedAt,
            staleAfter: backend.staleAfter,
            connectionChangedAt: now
        )
        if !StudioEvidenceTime.isCurrent(backend.updatedAt, at: now, lifetime: backend.staleAfter) {
            adapted.markConnectionStale(at: now)
        }
        return adapted
    }

    private func adaptService(
        _ service: PXECore.ServiceComponentSnapshot,
        kind: StudioServiceKind
    ) -> StudioServiceState {
        StudioServiceState(
            kind: kind,
            lifecycle: service.lifecycle,
            processIdentifier: service.processIdentifier,
            bindEndpoints: service.bindEndpoints,
            observedAt: service.observedAt,
            lastTransitionAt: service.lastTransitionAt,
            lastError: service.lastError,
            activeGeneration: service.activeGeneration,
            healthEvidence: service.healthEvidence,
            observationAvailability: .available
        )
    }

    private func unavailableService(kind: StudioServiceKind, observedAt: Date) -> StudioServiceState {
        StudioServiceState(
            kind: kind,
            lifecycle: .unavailable,
            processIdentifier: nil,
            bindEndpoints: [],
            observedAt: observedAt,
            lastTransitionAt: nil,
            lastError: "The helper did not report this service exactly once. Refresh status.",
            activeGeneration: nil,
            healthEvidence: [],
            observationAvailability: .unavailable
        )
    }

    private func coreKind(_ kind: StudioServiceKind) -> PXECore.ServiceComponentKind {
        switch kind {
        case .proxyDHCP: .proxyDHCP
        case .tftp: .tftp
        case .http: .http
        case .smb: .smb
        }
    }

    private func adaptAvailability(_ availability: PXECore.TelemetryAvailability) -> StudioObservationAvailability {
        switch availability {
        case .available: .available
        case .stale: .stale
        case .unavailable: .unavailable
        }
    }

    private func adaptImage(_ image: PXECore.BootImage) -> StudioBootImage {
        let unqualifiedSecureBoot = image.secureBootPolicy != .unsupported
        let clientPublicationBlock = PXECore.BootClientPublicationPolicy.blockReason(
            for: image.operatingSystem.family
        )
        let backendReadiness = adaptReadiness(image.status)
        // Keep source/recipe readiness separate from client publication
        // qualification. A recipe-backed image can be locally Ready while
        // the boot menu remains blocked pending Q0/Q1/Q2 evidence.
        let readiness = backendReadiness
        let notes = image.statusMessage.map { [$0] } ?? []
        var qualificationNotes: [String] = []
        if let clientPublicationBlock {
            qualificationNotes.append(clientPublicationBlock.serviceMessage)
        }
        if unqualifiedSecureBoot {
            qualificationNotes.append("Secure Boot is not qualified; the bundled iPXE 2.0.0 first stage still depends on Microsoft UEFI CA 2011, so any Ready state applies only to the non-Secure-Boot path.")
        }
        return StudioBootImage(
            id: image.id,
            name: image.displayName,
            release: image.operatingSystem.release ?? "Unknown release",
            family: adaptFamily(image.operatingSystem.family),
            recipeID: image.recipeID,
            architecture: image.operatingSystem.architecture.rawValue.replacingOccurrences(of: "_", with: "-"),
            sizeBytes: image.byteCount,
            readiness: readiness,
            secureBoot: false,
            firmwareModes: image.supportedFirmware.map { mode in
                switch mode {
                case .legacyBIOS: "BIOS"
                case .uefiX64: "UEFI"
                }
            },
            supportedFirmware: image.supportedFirmware,
            kernelArguments: image.kernelArguments ?? [],
            checksum: image.sha256,
            importedAt: image.importedAt,
            note: notes.isEmpty ? nil : notes.joined(separator: " "),
            qualificationNote: qualificationNotes.isEmpty ? nil : qualificationNotes.joined(separator: " "),
            sourceFilename: image.sourceFilename,
            edition: image.operatingSystem.edition,
            metadata: image.metadata,
            isReferencedOnly: image.relativeISOPath == nil,
            assessment: image.assessment
        )
    }

    private func adaptSession(
        _ session: PXECore.ClientSession,
        imageNames: [UUID: String],
        profileNames: [UUID: String],
        now: Date,
        staleAfter: TimeInterval
    ) -> StudioClientSession {
        let rateObservation = sessionRatesBySessionID[session.id]
        let bytesPerSecond: Double? = if session.endedAt == nil,
                                         let rateObservation,
                                         now.timeIntervalSince(rateObservation.observedAt) >= 0,
                                         now.timeIntervalSince(rateObservation.observedAt) <= staleAfter {
            rateObservation.bytesPerSecond
        } else {
            nil
        }
        let lastSeen = session.events.max(by: { $0.sequence < $1.sequence })?.timestamp
            ?? session.endedAt
            ?? session.startedAt
        return StudioClientSession(
            id: session.id,
            deviceName: session.client.hostName ?? session.client.vendor ?? "PXE client",
            manufacturer: session.client.vendor ?? "Unknown vendor",
            macAddress: session.client.macAddress.rawValue,
            ipAddress: session.client.ipAddress?.rawValue ?? "Awaiting address",
            firmware: session.client.firmware?.rawValue ?? "Unknown firmware",
            architecture: session.client.architecture.rawValue,
            imageName: session.imageID.flatMap { imageNames[$0] } ?? "Boot menu",
            imageID: session.imageID,
            profileName: session.profileID.flatMap { profileNames[$0] } ?? "No profile reported",
            profileID: session.profileID,
            deploymentRun: session.deploymentRun,
            stage: adaptStage(session.stage),
            bytesPerSecond: bytesPerSecond,
            bytesTransferred: session.bytesTransferred,
            startedAt: session.startedAt,
            endedAt: session.endedAt,
            lastSeen: lastSeen,
            events: session.events.sorted { $0.sequence < $1.sequence }.map {
                StudioSessionEvent(
                    id: $0.id,
                    date: $0.timestamp,
                    stage: adaptStage($0.stage),
                    message: $0.message
                )
            },
            failureInsight: session.failureInsight
        )
    }

    private func adaptDiagnostics(_ reports: [PXECore.DiagnosticReport]) -> [StudioDiagnosticCheck] {
        reports.flatMap { report in
            if report.findings.isEmpty {
                let id = report.kind == .fullPreflight ? report.kind.rawValue : "report-\(report.kind.rawValue)"
                return [StudioDiagnosticCheck(
                    id: id,
                    title: report.kind.rawValue,
                    detail: report.summary,
                    remediation: nil,
                    symbol: "stethoscope",
                    status: adaptDiagnosticStatus(report.status)
                )]
            }
            let findingIDPrefix = report.kind == .fullPreflight ? "" : "\(report.kind.rawValue)-"
            return report.findings.map { finding in
                StudioDiagnosticCheck(
                    id: "\(findingIDPrefix)\(finding.id)",
                    title: finding.title,
                    detail: finding.detail,
                    remediation: finding.remediation,
                    symbol: "stethoscope",
                    status: finding.severity == .error || finding.severity == .critical ? .failed : finding.severity == .warning ? .warning : .passed
                )
            }
        }
    }

    private func adaptPhase(_ state: PXECore.ServiceState) -> StudioServerPhase {
        switch state {
        case .stopped: .offline
        case .starting: .starting
        case .running: .online
        case .stopping: .stopping
        case .degraded, .failed: .degraded
        }
    }

    private func adaptFamily(_ family: PXECore.OperatingSystemFamily) -> StudioImageFamily {
        switch family {
        case .ubuntu: .ubuntu
        case .debian: .debian
        case .fedora: .fedora
        case .archLinux: .arch
        case .windows: .windows
        case .custom, .unknown: .custom
        }
    }

    private func adaptReadiness(_ readiness: PXECore.BootImageStatus) -> StudioImageReadiness {
        switch readiness {
        case .ready: .ready
        case .actionRequired: .actionRequired
        case .importing: .importing
        case .unsupported, .failed: .unsupported
        }
    }

    private func adaptStage(_ stage: PXECore.ClientSessionStage) -> StudioSessionStage {
        switch stage {
        case .discovered, .proxyDHCPOffered: .discovering
        case .tftpBootstrap: .chainloading
        case .ipxeMenu: .menu
        case .transferringAssets: .transferring
        case .installerStarted: .installer
        case .completed: .complete
        case .failed: .failed
        }
    }

    private func adaptDiagnosticStatus(_ status: PXECore.DiagnosticStatus) -> StudioDiagnosticStatus {
        switch status {
        case .passed: .passed
        case .warning, .unavailable: .warning
        case .failed: .failed
        }
    }

    private func adapt(_ backend: PXECore.LibrarySourceListing) -> StudioLibrarySourceListing {
        let sourceNames = Dictionary(uniqueKeysWithValues: backend.sources.map { ($0.id, $0.name) })
        let sources = backend.sources.map(StudioLibrarySource.init(core:))
        let images = backend.images.map { StudioDiscoveredLibraryImage(core: $0, sourceName: sourceNames[$0.sourceID] ?? "Unknown source") }
        return StudioLibrarySourceListing(sources: sources, discoveredImages: images)
    }
}

// Retained/test facades must explicitly opt into the new authenticated bridge.
// No default implementation starts a process or falls back to legacy launch.
@MainActor
extension PrivilegedRunnerServicing {
    func localTestClientBridgeCapabilities(_ request: LocalTestClientBridgeCapabilitiesRequest) async throws -> LocalTestClientBridgeCapabilities { throw ServiceError.invalidConfiguration("This runner does not support Local Test Boot.") }
    func prepareLocalTestClientBridge(_ request: LocalTestClientBridgePrepareRequest) async throws -> LocalTestClientBridgeGrant { throw ServiceError.invalidConfiguration("This runner does not support Local Test Boot.") }
    func registerLocalTestClientBridge(_ request: LocalTestClientBridgeRegisterRequest) async throws -> LocalTestClientBridgeStatus { throw ServiceError.invalidConfiguration("This runner does not support Local Test Boot.") }
    func revokeLocalTestClientBridge(_ reference: LocalTestClientBridgeReference) async throws -> LocalTestClientBridgeStatus { throw ServiceError.invalidConfiguration("This runner does not support Local Test Boot cleanup.") }
    func localTestClientBridgeStatus(_ reference: LocalTestClientBridgeReference) async throws -> LocalTestClientBridgeStatus { throw ServiceError.invalidConfiguration("This runner does not support Local Test Boot.") }
}

@MainActor
extension StudioServiceFacade {
    func localTestBootCapabilities() async throws -> LocalTestBootCapabilities {
        .unavailable("This service composition does not support Local Test Boot.")
    }
}

@MainActor
extension ProductionStudioService {
    func localTestClientBridgeCapabilities(_ request: LocalTestClientBridgeCapabilitiesRequest) async throws -> LocalTestClientBridgeCapabilities {
        try request.validate(); try await connect()
        let response = try await client.send(payload: .localTestClientBridgeCapabilities(request))
        guard case .localTestClientBridgeCapabilities(let value) = response else { throw DaemonXPCContractError.kindMismatch }
        try value.validate(); return value
    }
    func prepareLocalTestClientBridge(_ request: LocalTestClientBridgePrepareRequest) async throws -> LocalTestClientBridgeGrant {
        try request.validate(); try await connect()
        let response = try await client.send(payload: .prepareLocalTestClientBridge(request))
        guard case .localTestClientBridgePrepared(let value) = response else { throw DaemonXPCContractError.kindMismatch }
        try value.validate(); return value
    }
    func registerLocalTestClientBridge(_ request: LocalTestClientBridgeRegisterRequest) async throws -> LocalTestClientBridgeStatus {
        try request.validate(); try await connect()
        let response = try await client.send(payload: .registerLocalTestClientBridge(request))
        guard case .localTestClientBridgeRegistered(let value) = response else { throw DaemonXPCContractError.kindMismatch }
        try value.validate(); return value
    }
    func revokeLocalTestClientBridge(_ reference: LocalTestClientBridgeReference) async throws -> LocalTestClientBridgeStatus {
        try reference.validate(); try await connect()
        let response = try await client.send(payload: .revokeLocalTestClientBridge(reference))
        guard case .localTestClientBridgeRevoked(let value) = response else { throw DaemonXPCContractError.kindMismatch }
        try value.validate(); return value
    }
    func localTestClientBridgeStatus(_ reference: LocalTestClientBridgeReference) async throws -> LocalTestClientBridgeStatus {
        try reference.validate(); try await connect()
        let response = try await client.send(payload: .localTestClientBridgeStatus(reference))
        guard case .localTestClientBridgeStatus(let value) = response else { throw DaemonXPCContractError.kindMismatch }
        try value.validate(); return value
    }
}
