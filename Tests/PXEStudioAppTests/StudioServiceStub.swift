import Foundation
import PXECore
import PXEServiceKit
@testable import PXEStudioApp

@MainActor
final class StudioServiceStub: StudioServiceFacade {
    enum StubError: Error {
        case unimplemented
    }

    var modeDescription = "Test service"
    var initialSnapshot = StudioSnapshot.empty
    var requiresEnabledHelper = true
    var requiresEnabledRunner = false
    var supportsProfileEditing = false
    var supportsManagedWindowsReinspection = false
    var gemmaAssistancePolicyStatusResults: [Result<GemmaAssistanceStatus, any Error>] = []
    var gemmaAssistancePolicyStatusHandler: ((Int) async throws -> GemmaAssistanceStatus)?
    var gemmaAssistanceRestoreResults: [Result<GemmaAssistanceStatus, any Error>] = []
    var gemmaAssistanceRestoreRequests: [GemmaAssistancePolicyRequest] = []
    var gemmaAssistancePolicyStatusCalls = 0
    var gemmaAssistanceStatusCalls = 0
    var gemmaAssistanceStatusResults: [Result<GemmaAssistanceStatus, any Error>] = []
    var gemmaAssistancePolicyResults: [Result<GemmaAssistanceStatus, any Error>] = []
    var gemmaAssistancePolicyRequests: [GemmaAssistancePolicyRequest] = []
    var gemmaImageIdentificationRequests: [(imageID: UUID, sha256: String, byteCount: Int64)] = []
    var gemmaImageIdentificationHandler: ((UUID, String, Int64) async throws -> GemmaImageIdentificationResult)?
    var librarySourceListingResults: [Result<StudioLibrarySourceListing, any Error>] = []
    var librarySourceUpsertResults: [Result<StudioLibrarySourceListing, any Error>] = []
    var librarySourceUpsertHandler: ((StudioLibrarySource) async throws -> StudioLibrarySourceListing)?
    var librarySourceRemovalResults: [Result<StudioLibrarySourceListing, any Error>] = []
    var librarySourceScanCommitResults: [Result<StudioLibrarySourceListing, any Error>] = []
    var librarySourceCachePruneResults: [Result<PXECore.LibrarySourceDerivedCachePruneResult, any Error>] = []
    var librarySourceReconciliationResults: [Result<LibrarySourceObservationReconciliationResult, any Error>] = []
    var librarySourceReferenceAdmissionResults: [Result<LibrarySourceObservationReconciliationResult, any Error>] = []
    var referencedImagePreparationResults: [Result<ReferencedImagePreparationResult, any Error>] = []
    var referencedImagePreparationHandler: ((
        StudioLibrarySource,
        StudioDiscoveredLibraryImage,
        UUID,
        UUID,
        UInt64
    ) async throws -> ReferencedImagePreparationResult)?
    var upsertedLibrarySources: [StudioLibrarySource] = []
    var listLibrarySourcesCalls = 0
    var bootPayloadStorageStatusCalls = 0
    var bootPayloadStorageStatusHandler: (() async throws -> BootPayloadStorageStatus)?
    var removedLibrarySources: [StudioLibrarySource] = []
    var committedLibrarySourceScans: [LibrarySourceScanResult] = []
    var prunedLibrarySourceCaches: [StudioLibrarySource] = []
    var reconciledLibrarySourceObservations: [(source: StudioLibrarySource, observation: StudioDiscoveredLibraryImage)] = []
    var admittedLibrarySourceObservations: [(
        source: StudioLibrarySource,
        observation: StudioDiscoveredLibraryImage,
        preferMetadataVerification: Bool
    )] = []
    var referencedImagePreparationCalls: [(
        source: StudioLibrarySource,
        observation: StudioDiscoveredLibraryImage,
        imageID: UUID,
        referencedLocationID: UUID,
        expectedCatalogRevision: UInt64
    )] = []
    var recipePackListingResults: [Result<RecipePackListing, any Error>] = []
    var qualificationAuthoritySnapshot = QualificationAuthoritySnapshot(records: [], campaigns: [])
    var windowsDriverSourceResults: [Result<[WindowsDriverSourceRecord], any Error>] = []
    var listWindowsDriverSourcesCalls = 0
    var windowsDriverSourceListingHandler: (() async throws -> [WindowsDriverSourceRecord])?
    var windowsDriverSourceUpsertHandler: ((WindowsDriverSourceRecord) async throws -> Void)?
    var upsertedWindowsDriverSources: [WindowsDriverSourceRecord] = []
    var removedWindowsDriverSources: [WindowsDriverSourceDeletion] = []
    var windowsDriverSourceRemovalHandler: ((WindowsDriverSourceDeletion) async throws -> Void)?
    var recipePackMutationResults: [Result<RecipePackMutationResult, any Error>] = []
    var recipePackInstallCalls: [RecipePackInstallRequest] = []
    var recipePackActivationCalls: [RecipePackActivationRequest] = []
    var recipePackRollbackCalls: [RecipePackRollbackRequest] = []
    var recipePackRemovalCalls: [RecipePackRemovalRequest] = []
    var hostedDownloadActivity: (() async -> Bool)?
    var downloadListingResults: [Result<DownloadListing, any Error>] = []
    var downloadMutationResults: [Result<DownloadJobMutationResult, any Error>] = []
    var downloadSourceMutationResults: [Result<DownloadSourceMutationResult, any Error>] = []
    var downloadSourceInstallCalls: [UserTrustedDownloadSourceInstallRequest] = []
    var downloadSourceRemovalCalls: [UserTrustedDownloadSourceRemovalRequest] = []
    var downloadCreationCalls: [DownloadJobCreationRequest] = []
    var downloadControlCalls: [DownloadJobControlRequest] = []
    var completedDownloadFileURLCalls: [UUID] = []
    var completedDownloadFileURLHandler: ((UUID) async throws -> URL)?
    var imageLocationListingResults: [Result<ImageLocationDisclosureListing, any Error>] = []
    var imageLocationMutationResults: [Result<ImageLocationDisclosureListing, any Error>] = []
    var imageLocationListingCalls: [UUID] = []
    var imageLocationAttachmentCalls: [(url: URL, imageID: UUID, expectedRevision: UInt64)] = []
    var imageLocationDetachmentCalls: [(locationID: UUID, imageID: UUID, expectedRevision: UInt64)] = []
    var imageLocationPrimaryCalls: [(locationID: UUID, imageID: UUID, expectedRevision: UInt64)] = []
    var managedCopyRemovalPreflightResults: [Result<StudioImageRemovalPreflight, any Error>] = []
    var managedCopyRemovalPreflightCalls: [(imageID: UUID, locationID: UUID)] = []
    var imageRemovalPreflightHandler: (@MainActor (UUID) async throws -> StudioImageRemovalPreflight)?
    var imageRemovalExecutionResults: [Result<StudioSnapshot, any Error>] = []
    var imageRemovalExecutionCalls: [StudioImageRemovalPreflight] = []
    var libraryTaxonomyResults: [Result<StudioLibraryTaxonomy, any Error>] = []
    var listLibraryTaxonomyCalls = 0
    var catalogOperationsResults: [Result<[CatalogOperation], any Error>] = []
    var listCatalogOperationsCalls = 0
    var catalogOperationsHandler: (() async throws -> [CatalogOperation])?
    var bulkMetadataResults: [Result<PXECore.ImageMetadataBulkResult, any Error>] = []
    var profileEnabledResults: [Result<StudioSnapshot, any Error>] = []
    var defaultProfileResults: [Result<StudioSnapshot, any Error>] = []
    var upsertProfileResults: [Result<StudioSnapshot, any Error>] = []
    var upsertProfileHandler: ((PXECore.BootProfile) async throws -> StudioSnapshot)?
    var removeProfileResults: [Result<StudioSnapshot, any Error>] = []
    var reorderProfileResults: [Result<StudioSnapshot, any Error>] = []
    var profileEnabledCalls: [(UUID, Bool)] = []
    var defaultProfileCalls: [UUID] = []
    var upsertProfileCalls: [PXECore.BootProfile] = []
    var removeProfileCalls: [PXECore.BootProfileDeletion] = []
    var reorderProfileCalls: [PXECore.BootProfileOrder] = []
    var bulkMetadataCalls: [PXECore.ImageMetadataBulkRequest] = []
    var importImageHandler: ((URL) async throws -> StudioSnapshot)?
    var importedURLs: [URL] = []
    var refreshSnapshotCalls = 0
    var managementOwnerProofs: [Data] = []
    var refreshSnapshotResults: [Result<StudioSnapshot, any Error>] = []
    var refreshSnapshotHandler: (() async throws -> StudioSnapshot)?
    var stopResults: [Result<StudioSnapshot, any Error>] = []
    var stopCalls = 0
    var startCalls = 0
    var startHandler: (() async throws -> StudioSnapshot)?
    var startQualificationCaptureCalls = 0
    var qualificationEvidenceModes: [StudioQualificationEvidence] = []
    var qualificationCaptureRequests: [(
        configuration: StudioServerConfiguration,
        imageID: UUID,
        profileID: UUID?,
        firmware: PXECore.FirmwareMode,
        windowsSMBMode: PXECore.WindowsSMBProfileMode?,
        clientBinding: String?
    )] = []
    var testBootCapabilitiesHandler: (@MainActor () async -> LocalTestBootCapabilities)?
    var testClientLaunchCalls = 0
    var testClientStopCalls = 0
    var testClientStatusCalls = 0
    var testClientStatusResult = PXECore.TestClientStatus(running: false)
    var testClientLaunchHandler: ((String, PXECore.FirmwareMode, Int, Bool) async throws -> PXECore.TestClientStatus)?
    var testClientStopHandler: (() async throws -> PXECore.TestClientStatus)?
    var helperMaintenanceResults: [Result<StudioSnapshot, any Error>] = []
    var helperMaintenanceCalls = 0
    var helperMaintenanceHandler: (() async throws -> StudioSnapshot)?
    var diagnosticResults: [Result<StudioSnapshot, any Error>] = []
    var diagnosticHandler: (() async throws -> StudioSnapshot)?
    var diagnosticCalls = 0
    var heartbeatResults: [Result<StudioSnapshot, any Error>] = []
    var heartbeatCalls = 0
    var prepareForTerminationCalls = 0

    func completedDownloadFileURL(for jobID: UUID) async throws -> URL {
        completedDownloadFileURLCalls.append(jobID)
        guard let completedDownloadFileURLHandler else {
            throw StudioServiceError.completedDownloadAccessUnavailable
        }
        return try await completedDownloadFileURLHandler(jobID)
    }

    func start(
        configuration _: StudioServerConfiguration,
        hostsProxyDHCPForUserAccount _: DaemonUserAccount?
    ) async throws -> StudioSnapshot {
        startCalls += 1
        if let startHandler { return try await startHandler() }
        return initialSnapshot
    }

    func startQualificationCapture(
        configuration: StudioServerConfiguration,
        imageID: UUID,
        profileID: UUID?,
        firmware: PXECore.FirmwareMode,
        durationSeconds _: Int,
        windowsSMBMode: PXECore.WindowsSMBProfileMode?,
        clientBinding: String?
    ) async throws -> StudioSnapshot {
        startQualificationCaptureCalls += 1
        qualificationEvidenceModes.append(StudioQualificationEvidence.current)
        qualificationCaptureRequests.append((
            configuration, imageID, profileID, firmware, windowsSMBMode, clientBinding
        ))
        return initialSnapshot
    }
    func localTestBootCapabilities() async throws -> LocalTestBootCapabilities {
        guard let testBootCapabilitiesHandler else {
            return .unavailable("This service composition does not support Local Test Boot.")
        }
        return await testBootCapabilitiesHandler()
    }
    func launchTestClient(
        interfaceName: String,
        firmware: PXECore.FirmwareMode,
        diskMegabytes: Int,
        displayCocoa: Bool
    ) async throws -> PXECore.TestClientStatus {
        testClientLaunchCalls += 1
        if let testClientLaunchHandler {
            return try await testClientLaunchHandler(
                interfaceName,
                firmware,
                diskMegabytes,
                displayCocoa
            )
        }
        return testClientStatusResult
    }
    func stopTestClient() async throws -> PXECore.TestClientStatus {
        testClientStopCalls += 1
        if let testClientStopHandler {
            return try await testClientStopHandler()
        }
        return PXECore.TestClientStatus(running: false)
    }
    func testClientStatus() async throws -> PXECore.TestClientStatus {
        testClientStatusCalls += 1
        return testClientStatusResult
    }
    func stop() async throws -> StudioSnapshot {
        stopCalls += 1
        guard !stopResults.isEmpty else { return initialSnapshot }
        return try stopResults.removeFirst().get()
    }
    func prepareForHelperMaintenance() async throws -> StudioSnapshot {
        helperMaintenanceCalls += 1
        if let helperMaintenanceHandler { return try await helperMaintenanceHandler() }
        guard !helperMaintenanceResults.isEmpty else { return initialSnapshot }
        return try helperMaintenanceResults.removeFirst().get()
    }
    func hasUnsettledHostedDownloads() async -> Bool {
        await hostedDownloadActivity?() ?? false
    }

    func refreshSnapshot() async throws -> StudioSnapshot {
        refreshSnapshotCalls += 1
        if let refreshSnapshotHandler {
            return try await refreshSnapshotHandler()
        }
        if !refreshSnapshotResults.isEmpty {
            return try refreshSnapshotResults.removeFirst().get()
        }
        return initialSnapshot
    }
    func importImage(from url: URL) async throws -> StudioSnapshot {
        importedURLs.append(url)
        guard let importImageHandler else { throw StubError.unimplemented }
        return try await importImageHandler(url)
    }

    var managedWindowsReinspectionRequests: [(imageID: UUID, revision: UInt64)] = []
    var managedWindowsReinspectionHandler: ((UUID, UInt64, ManagedLibrary.ProgressHandler?) async throws -> StudioSnapshot)?

    func reinspectManagedWindowsImage(
        imageID: UUID,
        expectedCatalogRevision: UInt64,
        progress: ManagedLibrary.ProgressHandler?
    ) async throws -> StudioSnapshot {
        managedWindowsReinspectionRequests.append((imageID, expectedCatalogRevision))
        guard let managedWindowsReinspectionHandler else { throw StubError.unimplemented }
        return try await managedWindowsReinspectionHandler(imageID, expectedCatalogRevision, progress)
    }
    func identifyImageWithGemma(
        imageID: UUID, expectedSHA256: String, expectedByteCount: Int64
    ) async throws -> GemmaImageIdentificationResult {
        gemmaImageIdentificationRequests.append((imageID, expectedSHA256, expectedByteCount))
        guard let gemmaImageIdentificationHandler else { throw StubError.unimplemented }
        return try await gemmaImageIdentificationHandler(imageID, expectedSHA256, expectedByteCount)
    }
    func removeImage(id _: UUID) async throws -> StudioSnapshot { throw StubError.unimplemented }
    func claimManagementOwner(proof: Data) async throws {
        managementOwnerProofs.append(proof)
    }

    func bootPayloadStorageStatus() async throws -> BootPayloadStorageStatus {
        bootPayloadStorageStatusCalls += 1
        guard let bootPayloadStorageStatusHandler else { throw StubError.unimplemented }
        return try await bootPayloadStorageStatusHandler()
    }

    func listLibrarySources() async throws -> StudioLibrarySourceListing {
        listLibrarySourcesCalls += 1
        guard !librarySourceListingResults.isEmpty else {
            return StudioLibrarySourceListing(sources: [], discoveredImages: [])
        }
        return try librarySourceListingResults.removeFirst().get()
    }

    func listRecipePacks() async throws -> RecipePackListing {
        guard !recipePackListingResults.isEmpty else { return .init() }
        return try recipePackListingResults.removeFirst().get()
    }

    func listQualificationAuthority() async throws -> QualificationAuthoritySnapshot {
        qualificationAuthoritySnapshot
    }

    func acceptQualificationEvidence(
        _ record: QualificationEvidenceRecord
    ) async throws -> QualificationEvidenceRecord {
        record
    }

    func revokeQualificationEvidence(
        id _: UUID,
        reason _: String
    ) async throws -> QualificationEvidenceRecord {
        throw StubError.unimplemented
    }

    func acceptQualificationCampaign(
        _ campaign: QualificationCampaignRecord
    ) async throws -> QualificationCampaignRecord {
        campaign
    }

    func revokeQualificationCampaign(
        id _: UUID,
        reason _: String
    ) async throws -> QualificationCampaignRecord {
        throw StubError.unimplemented
    }

    func listDownloads() async throws -> DownloadListing {
        guard !downloadListingResults.isEmpty else { return .init() }
        return try downloadListingResults.removeFirst().get()
    }

    func listWindowsDriverSources() async throws -> [WindowsDriverSourceRecord] {
        listWindowsDriverSourcesCalls += 1
        if let windowsDriverSourceListingHandler {
            return try await windowsDriverSourceListingHandler()
        }
        guard !windowsDriverSourceResults.isEmpty else { return [] }
        return try windowsDriverSourceResults.removeFirst().get()
    }

    func upsertWindowsDriverSource(_ record: WindowsDriverSourceRecord) async throws {
        upsertedWindowsDriverSources.append(record)
        if let windowsDriverSourceUpsertHandler {
            try await windowsDriverSourceUpsertHandler(record)
        }
    }

    func removeWindowsDriverSource(_ deletion: WindowsDriverSourceDeletion) async throws {
        removedWindowsDriverSources.append(deletion)
        if let windowsDriverSourceRemovalHandler {
            try await windowsDriverSourceRemovalHandler(deletion)
        }
    }

    func listImageLocations(for imageID: UUID) async throws -> ImageLocationDisclosureListing {
        imageLocationListingCalls.append(imageID)
        guard !imageLocationListingResults.isEmpty else { throw StubError.unimplemented }
        return try imageLocationListingResults.removeFirst().get()
    }

    func attachReferencedImageLocation(
        from url: URL,
        to imageID: UUID,
        expectedRevision: UInt64
    ) async throws -> ImageLocationDisclosureListing {
        imageLocationAttachmentCalls.append((url, imageID, expectedRevision))
        guard !imageLocationMutationResults.isEmpty else { throw StubError.unimplemented }
        return try imageLocationMutationResults.removeFirst().get()
    }

    func detachImageLocation(
        id locationID: UUID,
        from imageID: UUID,
        expectedRevision: UInt64
    ) async throws -> ImageLocationDisclosureListing {
        imageLocationDetachmentCalls.append((locationID, imageID, expectedRevision))
        guard !imageLocationMutationResults.isEmpty else { throw StubError.unimplemented }
        return try imageLocationMutationResults.removeFirst().get()
    }

    func setPrimaryImageLocation(
        id locationID: UUID,
        for imageID: UUID,
        expectedRevision: UInt64
    ) async throws -> ImageLocationDisclosureListing {
        imageLocationPrimaryCalls.append((locationID, imageID, expectedRevision))
        guard !imageLocationMutationResults.isEmpty else { throw StubError.unimplemented }
        return try imageLocationMutationResults.removeFirst().get()
    }

    func preflightManagedCopyRemoval(
        imageID: UUID,
        locationID: UUID
    ) async throws -> StudioImageRemovalPreflight {
        managedCopyRemovalPreflightCalls.append((imageID, locationID))
        guard !managedCopyRemovalPreflightResults.isEmpty else { throw StubError.unimplemented }
        return try managedCopyRemovalPreflightResults.removeFirst().get()
    }

    func createDownloadJob(_ request: DownloadJobCreationRequest) async throws -> DownloadJobMutationResult {
        downloadCreationCalls.append(request)
        guard !downloadMutationResults.isEmpty else { throw StubError.unimplemented }
        return try downloadMutationResults.removeFirst().get()
    }

    func installUserTrustedDownloadSource(
        _ request: UserTrustedDownloadSourceInstallRequest
    ) async throws -> DownloadSourceMutationResult {
        downloadSourceInstallCalls.append(request)
        guard !downloadSourceMutationResults.isEmpty else { throw StubError.unimplemented }
        return try downloadSourceMutationResults.removeFirst().get()
    }

    func removeUserTrustedDownloadSource(
        _ request: UserTrustedDownloadSourceRemovalRequest
    ) async throws -> DownloadSourceMutationResult {
        downloadSourceRemovalCalls.append(request)
        guard !downloadSourceMutationResults.isEmpty else { throw StubError.unimplemented }
        return try downloadSourceMutationResults.removeFirst().get()
    }

    func controlDownloadJob(_ request: DownloadJobControlRequest) async throws -> DownloadJobMutationResult {
        downloadControlCalls.append(request)
        guard !downloadMutationResults.isEmpty else { throw StubError.unimplemented }
        return try downloadMutationResults.removeFirst().get()
    }

    func installRecipePack(_ request: RecipePackInstallRequest) async throws -> RecipePackMutationResult {
        recipePackInstallCalls.append(request)
        guard !recipePackMutationResults.isEmpty else { throw StubError.unimplemented }
        return try recipePackMutationResults.removeFirst().get()
    }

    func activateRecipePack(_ request: RecipePackActivationRequest) async throws -> RecipePackMutationResult {
        recipePackActivationCalls.append(request)
        guard !recipePackMutationResults.isEmpty else { throw StubError.unimplemented }
        return try recipePackMutationResults.removeFirst().get()
    }

    func rollbackRecipePack(_ request: RecipePackRollbackRequest) async throws -> RecipePackMutationResult {
        recipePackRollbackCalls.append(request)
        guard !recipePackMutationResults.isEmpty else { throw StubError.unimplemented }
        return try recipePackMutationResults.removeFirst().get()
    }

    func removeRecipePack(_ request: RecipePackRemovalRequest) async throws -> RecipePackMutationResult {
        recipePackRemovalCalls.append(request)
        guard !recipePackMutationResults.isEmpty else { throw StubError.unimplemented }
        return try recipePackMutationResults.removeFirst().get()
    }

    func listLibraryTaxonomy() async throws -> StudioLibraryTaxonomy {
        listLibraryTaxonomyCalls += 1
        guard !libraryTaxonomyResults.isEmpty else { return .empty }
        return try libraryTaxonomyResults.removeFirst().get()
    }

    func listCatalogOperations() async throws -> [CatalogOperation] {
        listCatalogOperationsCalls += 1
        if let catalogOperationsHandler { return try await catalogOperationsHandler() }
        guard !catalogOperationsResults.isEmpty else { return [] }
        return try catalogOperationsResults.removeFirst().get()
    }

    func preflightImageRemoval(imageID: UUID) async throws -> StudioImageRemovalPreflight {
        guard let imageRemovalPreflightHandler else { throw StubError.unimplemented }
        return try await imageRemovalPreflightHandler(imageID)
    }

    func executeImageRemoval(_ preflight: StudioImageRemovalPreflight) async throws -> StudioSnapshot {
        imageRemovalExecutionCalls.append(preflight)
        guard !imageRemovalExecutionResults.isEmpty else { throw StubError.unimplemented }
        return try imageRemovalExecutionResults.removeFirst().get()
    }

    func upsertLibrarySource(_ source: StudioLibrarySource) async throws -> StudioLibrarySourceListing {
        upsertedLibrarySources.append(source)
        if let librarySourceUpsertHandler {
            return try await librarySourceUpsertHandler(source)
        }
        guard !librarySourceUpsertResults.isEmpty else { throw StubError.unimplemented }
        return try librarySourceUpsertResults.removeFirst().get()
    }

    func removeLibrarySource(_ source: StudioLibrarySource) async throws -> StudioLibrarySourceListing {
        removedLibrarySources.append(source)
        guard !librarySourceRemovalResults.isEmpty else { throw StubError.unimplemented }
        return try librarySourceRemovalResults.removeFirst().get()
    }

    func commitLibrarySourceScan(_ result: LibrarySourceScanResult) async throws -> StudioLibrarySourceListing {
        committedLibrarySourceScans.append(result)
        guard !librarySourceScanCommitResults.isEmpty else { throw StubError.unimplemented }
        return try librarySourceScanCommitResults.removeFirst().get()
    }

    func pruneLibrarySourceDerivedCache(
        _ source: StudioLibrarySource
    ) async throws -> PXECore.LibrarySourceDerivedCachePruneResult {
        prunedLibrarySourceCaches.append(source)
        guard !librarySourceCachePruneResults.isEmpty else { throw StubError.unimplemented }
        return try librarySourceCachePruneResults.removeFirst().get()
    }

    func reconcileLibrarySourceObservation(
        source: StudioLibrarySource,
        observation: StudioDiscoveredLibraryImage
    ) async throws -> LibrarySourceObservationReconciliationResult {
        reconciledLibrarySourceObservations.append((source, observation))
        guard !librarySourceReconciliationResults.isEmpty else { throw StubError.unimplemented }
        return try librarySourceReconciliationResults.removeFirst().get()
    }

    func addLibrarySourceObservationAsReference(
        source: StudioLibrarySource,
        observation: StudioDiscoveredLibraryImage,
        preferMetadataVerification: Bool = false
    ) async throws -> LibrarySourceObservationReconciliationResult {
        admittedLibrarySourceObservations.append((
            source,
            observation,
            preferMetadataVerification
        ))
        guard !librarySourceReferenceAdmissionResults.isEmpty else { throw StubError.unimplemented }
        return try librarySourceReferenceAdmissionResults.removeFirst().get()
    }

    func prepareReferencedImage(
        source: StudioLibrarySource,
        observation: StudioDiscoveredLibraryImage,
        imageID: UUID,
        referencedLocationID: UUID,
        expectedCatalogRevision: UInt64
    ) async throws -> ReferencedImagePreparationResult {
        referencedImagePreparationCalls.append((
            source,
            observation,
            imageID,
            referencedLocationID,
            expectedCatalogRevision
        ))
        if let referencedImagePreparationHandler {
            return try await referencedImagePreparationHandler(
                source,
                observation,
                imageID,
                referencedLocationID,
                expectedCatalogRevision
            )
        }
        guard !referencedImagePreparationResults.isEmpty else { throw StubError.unimplemented }
        return try referencedImagePreparationResults.removeFirst().get()
    }

    func upsertImageCategory(_: PXECore.ImageCategory) async throws -> StudioLibraryTaxonomy {
        guard !libraryTaxonomyResults.isEmpty else { return .empty }
        return try libraryTaxonomyResults.removeFirst().get()
    }

    func removeImageCategory(_: UUID) async throws -> StudioLibraryTaxonomy {
        guard !libraryTaxonomyResults.isEmpty else { return .empty }
        return try libraryTaxonomyResults.removeFirst().get()
    }

    func upsertImageTag(_: PXECore.ImageTag) async throws -> StudioLibraryTaxonomy {
        guard !libraryTaxonomyResults.isEmpty else { return .empty }
        return try libraryTaxonomyResults.removeFirst().get()
    }

    func removeImageTag(_: UUID) async throws -> StudioLibraryTaxonomy {
        guard !libraryTaxonomyResults.isEmpty else { return .empty }
        return try libraryTaxonomyResults.removeFirst().get()
    }

    func applyImageMetadataBulk(
        _ request: PXECore.ImageMetadataBulkRequest
    ) async throws -> PXECore.ImageMetadataBulkResult {
        bulkMetadataCalls.append(request)
        guard !bulkMetadataResults.isEmpty else { throw StubError.unimplemented }
        return try bulkMetadataResults.removeFirst().get()
    }

    func setProfileEnabled(_ id: UUID, enabled: Bool) async throws -> StudioSnapshot {
        profileEnabledCalls.append((id, enabled))
        guard !profileEnabledResults.isEmpty else { return initialSnapshot }
        return try profileEnabledResults.removeFirst().get()
    }

    func makeDefaultProfile(_ id: UUID) async throws -> StudioSnapshot {
        defaultProfileCalls.append(id)
        guard !defaultProfileResults.isEmpty else { return initialSnapshot }
        return try defaultProfileResults.removeFirst().get()
    }

    func upsertProfile(_ profile: PXECore.BootProfile) async throws -> StudioSnapshot {
        upsertProfileCalls.append(profile)
        if let upsertProfileHandler { return try await upsertProfileHandler(profile) }
        guard !upsertProfileResults.isEmpty else { return initialSnapshot }
        return try upsertProfileResults.removeFirst().get()
    }

    func removeProfile(id: UUID, expectedRevision: UInt64) async throws -> StudioSnapshot {
        removeProfileCalls.append(.init(id: id, expectedRevision: expectedRevision))
        guard !removeProfileResults.isEmpty else { return initialSnapshot }
        return try removeProfileResults.removeFirst().get()
    }

    func reorderProfiles(_ order: PXECore.BootProfileOrder) async throws -> StudioSnapshot {
        reorderProfileCalls.append(order)
        guard !reorderProfileResults.isEmpty else { return initialSnapshot }
        return try reorderProfileResults.removeFirst().get()
    }

    func runDiagnostics(configuration _: StudioServerConfiguration) async throws -> StudioSnapshot {
        diagnosticCalls += 1
        if let diagnosticHandler {
            return try await diagnosticHandler()
        }
        guard !diagnosticResults.isEmpty else { return initialSnapshot }
        return try diagnosticResults.removeFirst().get()
    }
    func gemmaAssistancePolicyStatus() async throws -> GemmaAssistanceStatus {
        gemmaAssistancePolicyStatusCalls += 1
        if let gemmaAssistancePolicyStatusHandler {
            return try await gemmaAssistancePolicyStatusHandler(gemmaAssistancePolicyStatusCalls)
        }
        guard !gemmaAssistancePolicyStatusResults.isEmpty else {
            return try await gemmaAssistanceStatus()
        }
        return try gemmaAssistancePolicyStatusResults.removeFirst().get()
    }
    func gemmaAssistanceStatus() async throws -> GemmaAssistanceStatus {
        gemmaAssistanceStatusCalls += 1
        guard !gemmaAssistanceStatusResults.isEmpty else { throw StubError.unimplemented }
        return try gemmaAssistanceStatusResults.removeFirst().get()
    }
    func restoreGemmaAssistancePolicy(
        _ request: GemmaAssistancePolicyRequest
    ) async throws -> GemmaAssistanceStatus {
        gemmaAssistanceRestoreRequests.append(request)
        guard !gemmaAssistanceRestoreResults.isEmpty else {
            return try await setGemmaAssistancePolicy(request)
        }
        return try gemmaAssistanceRestoreResults.removeFirst().get()
    }
    func setGemmaAssistancePolicy(
        _ request: GemmaAssistancePolicyRequest
    ) async throws -> GemmaAssistanceStatus {
        gemmaAssistancePolicyRequests.append(request)
        guard !gemmaAssistancePolicyResults.isEmpty else { throw StubError.unimplemented }
        return try gemmaAssistancePolicyResults.removeFirst().get()
    }
    func heartbeat() async throws -> StudioSnapshot {
        heartbeatCalls += 1
        guard !heartbeatResults.isEmpty else { return initialSnapshot }
        return try heartbeatResults.removeFirst().get()
    }
    func prepareForApplicationTermination() {
        prepareForTerminationCalls += 1
    }
}
