import CryptoKit
import Darwin
import Foundation
import PXECore

public enum ManagedLibraryFaultPoint: String, CaseIterable, Sendable {
    case requestedPersisted
    case importCopySynchronized
    case importISOMoved
    case importAssetsMoved
    case validatedPersisted
    case catalogSaved
    case catalogCommittedPersisted
    case publicationPendingPersisted
    case removalTargetsPrepared
    case removalTargetsStaged
    case cleanupPendingPersisted
    case cleanupCompleted
    case recipePackFilesCommitted
}

private struct ImportCapacityReservationError: Error {
    var message: String
}

struct VerifiedLibrarySourceObservation: Equatable, Sendable {
    let request: PXECore.LibrarySourceObservationReconciliationRequest
    let source: PXECore.LibrarySource
    let observation: PXECore.DiscoveredLibraryImage
    let authoritySeal: ReadOnlyISODescriptorVerifier.Seal
    let observationFingerprintSHA256: String
    let contentSHA256: String?
    let verifiedByteCount: Int64
    let verifiedAt: Date
    /// Admission-time classification from the folder metadata (filename).
    /// Family-aware readiness and the initial boot profile derive from it.
    let classification: ISOClassification
}

private struct LibrarySourceDerivedCacheManifest: Codable, Sendable {
    static let currentVersion = 1

    var version: Int
    var sourceID: UUID
    var sourceRevision: UInt64
    var generatedAt: Date
    var images: [PXECore.DiscoveredLibraryImage]
}

enum LibrarySourceObservationReconciliationPreparation: Equatable, Sendable {
    case replay(LibrarySourceObservationReconciliationReplay)
    case verified(VerifiedLibrarySourceObservation)
}

public struct PreparedAttachedPublicationSource: Sendable {
    public let fileURL: URL
    public let cacheKey: OnDemandMediaCacheKey
    public let sourceLease: PXECore.LibrarySourceLease?
    public let cacheRetention: OnDemandMediaCacheRetention
    public let reusedExactIdentity: Bool

    fileprivate init(
        fileURL: URL,
        cacheKey: OnDemandMediaCacheKey,
        sourceLease: PXECore.LibrarySourceLease?,
        cacheRetention: OnDemandMediaCacheRetention,
        reusedExactIdentity: Bool
    ) {
        self.fileURL = fileURL
        self.cacheKey = cacheKey
        self.sourceLease = sourceLease
        self.cacheRetention = cacheRetention
        self.reusedExactIdentity = reusedExactIdentity
    }
}

public actor ManagedLibrary {
    public typealias ProgressHandler = @Sendable (ImportProgress) async -> Void
    public typealias PublicationHandler = @Sendable (
        ImageCatalog,
        LibraryOperationRecord
    ) async throws -> LibraryOperationPublicationReceipt

    public let root: URL
    public let imagesDirectory: URL
    public let assetsDirectory: URL
    public nonisolated let sourceCacheDirectory: URL
    public let supportDirectory: URL
    public let recipePacksDirectory: URL
    public let operationJournalURL: URL
    public nonisolated let bootPayloadStorageBudget: BootPayloadStorageBudget
    /// The account that owns this library's directories. The in-process lane
    /// and the daemon's operator-adopted roots (Phase-C ownership) validate
    /// against the operator account rather than the calling process's euid.
    private let expectedOwnerUID: uid_t
    /// A second legitimate owner for the daemon lane: roots the daemon itself
    /// re-secures (geteuid()) remain valid alongside operator-adopted roots.
    private let alternateOwnerUID: uid_t?
    private let catalogStore: CatalogStore
    private let operationJournal: LibraryOperationJournal
    private let onDemandMediaCache: OnDemandMediaCache
    private let configuredClassifier: (any ISOClassifying)?
    /// On-device evidence classifier (design 13d). Absent payload or any
    /// enrichment failure leaves the deterministic classification untouched;
    /// the model can never fail admission.
    private let gemmaClassifier: (any GemmaEvidenceClassifying)?
    /// Durable history sink for service-confirmed advisory outcomes. A missing
    /// or failing sink disables advisory application: deterministic evidence
    /// remains authoritative and admission itself is never failed by Gemma.
    private let gemmaAuditRecorder: (any GemmaAdvisoryAuditRecording)?
    /// Bounded verdict cache keyed by evidence fingerprint + model identity;
    /// advisory, degrades to re-running the classifier.
    private let gemmaCache: GemmaEnrichmentCache
    private let recipePackTrustStore: RecipePackTrustStore
    private let recipePackVerificationContext: RecipePackVerificationContext
    private let mounter: (any DiskImageMounting)?
    private let mountLedger: DiskImageMountLedger
    private let sourceInspectionMountLedger: DiskImageMountLedger
    private let faultInjector: @Sendable (ManagedLibraryFaultPoint) throws -> Void
    private let availableCapacity: @Sendable (URL) throws -> Int64?
    private var cachedCatalog: ImageCatalog?
    private struct LocalRecipeConfigurationFailure {
        let pack: RecipePackVersionReference
        let manifestSHA256: String
        let message: String
    }
    private var localRecipeConfigurationFailure: LocalRecipeConfigurationFailure?
    private var startupReconciled = false
    private var catalogMutationInProgress = false
    private struct ManagedRemovalLocationSnapshot: Hashable {
        var id: UUID
        var ownership: PXECore.ImageLocationOwnership
        var storedFilename: String?
        var availability: PXECore.ImageLocationAvailability
        var isPrimary: Bool

        init(_ location: PXECore.ImageLocation) {
            id = location.id
            ownership = location.ownership
            storedFilename = location.storedFilename
            availability = location.availability
            isPrimary = location.isPrimary
        }
    }
    private typealias DescriptorSeal = ReadOnlyISODescriptorVerifier.Seal
    private struct RetainedManagedPrimarySnapshot: Equatable, Sendable {
        var id: UUID
        var storedFilename: String
        var seal: DescriptorSeal
    }
    private struct PendingRemoval {
        var preflight: PXECore.ImageRemovalPreflight
        var targets: Set<PXECore.ImageRemovalTarget>
        var managedLocations: [ManagedRemovalLocationSnapshot]
        var preparedTargets: [LibraryOperationTarget]
        var retainedPrimary: RetainedManagedPrimarySnapshot?
    }

    private struct PendingGemmaEnrichment {
        let deterministicClassification: ISOClassification
        let enrichedClassification: ISOClassification?
        let verdict: GemmaEvidenceVerdict?
        let cacheKey: String?
        let auditRequest: GemmaAdvisoryAuditConditionalCommitRequest
        let executionController: any GemmaAdvisoryExecutionControlling

        var modelWasInvoked: Bool {
            auditRequest.candidate.modelWasInvoked
        }
    }

    private enum GemmaEnrichmentPreparation {
        case deterministic(ISOClassification)
        case pending(PendingGemmaEnrichment)
    }

    private struct FinalizedGemmaEnrichment {
        let classification: ISOClassification
        let terminalAuditWasCommitted: Bool
    }

    private var pendingRemovals: [UUID: PendingRemoval] = [:]

    public init(
        root: URL,
        classifier: (any ISOClassifying)? = nil,
        mounter: (any DiskImageMounting)? = SystemDiskImageMounter(),
        gemmaClassifier: (any GemmaEvidenceClassifying)? = CoreMLGemmaEvidenceClassifier(),
        gemmaAuditRecorder: (any GemmaAdvisoryAuditRecording)? = nil,
        faultInjector: @escaping @Sendable (ManagedLibraryFaultPoint) throws -> Void = { _ in },
        recipePackTrustStore: RecipePackTrustStore = .init(),
        appVersion: SemanticVersion = SemanticVersion("0.1.0")!,
        expectedOwnerUID: uid_t? = nil,
        alternateOwnerUID: uid_t? = nil
    ) throws {
        try self.init(
            root: root,
            classifier: classifier,
            mounter: mounter,
            gemmaClassifier: gemmaClassifier,
            gemmaAuditRecorder: gemmaAuditRecorder,
            faultInjector: faultInjector,
            availableCapacity: Self.volumeAvailableCapacity,
            recipePackTrustStore: recipePackTrustStore,
            appVersion: appVersion,
            expectedOwnerUID: expectedOwnerUID,
            alternateOwnerUID: alternateOwnerUID
        )
    }

    init(
        root: URL,
        classifier: (any ISOClassifying)? = nil,
        mounter: (any DiskImageMounting)? = SystemDiskImageMounter(),
        gemmaClassifier: (any GemmaEvidenceClassifying)? = CoreMLGemmaEvidenceClassifier(),
        gemmaAuditRecorder: (any GemmaAdvisoryAuditRecording)? = nil,
        faultInjector: @escaping @Sendable (ManagedLibraryFaultPoint) throws -> Void = { _ in },
        availableCapacity: @escaping @Sendable (URL) throws -> Int64?,
        storageBudget: BootPayloadStorageBudget? = nil,
        recipePackTrustStore: RecipePackTrustStore = .init(),
        appVersion: SemanticVersion = SemanticVersion("0.1.0")!,
        expectedOwnerUID: uid_t? = nil,
        alternateOwnerUID: uid_t? = nil
    ) throws {
        guard root.isFileURL, root.path.hasPrefix("/") else {
            throw ServiceError.invalidConfiguration("The managed library requires an absolute local path.")
        }
        let expectedOwner = expectedOwnerUID ?? geteuid()
        let alternateOwner = alternateOwnerUID
        let canonicalRoot = root.standardizedFileURL
        if let storageBudget, storageBudget.capacityRoot.path != canonicalRoot.path {
            throw ServiceError.invalidConfiguration(
                "The boot payload storage budget must belong to the exact managed library root."
            )
        }
        let canonicalImages = canonicalRoot.appendingPathComponent("Images", isDirectory: true)
        let canonicalAssets = canonicalRoot.appendingPathComponent("Assets", isDirectory: true)
        let canonicalSourceCache = canonicalRoot.appendingPathComponent("SourceCache", isDirectory: true)
        let canonicalSupport = canonicalRoot.appendingPathComponent("Support", isDirectory: true)
        let canonicalRecipePacks = canonicalSupport.appendingPathComponent("Packs", isDirectory: true)
        let canonicalState = canonicalRoot.deletingLastPathComponent().appendingPathComponent("State", isDirectory: true)
        try Self.createOrValidateManagedDirectory(canonicalRoot, expectedOwner: expectedOwner, alternateOwner: alternateOwner)
        try Self.createOrValidateManagedDirectory(canonicalImages, expectedOwner: expectedOwner, alternateOwner: alternateOwner)
        try Self.createOrValidateManagedDirectory(canonicalAssets, expectedOwner: expectedOwner, alternateOwner: alternateOwner)
        try Self.createOrValidateManagedDirectory(canonicalSourceCache, expectedOwner: expectedOwner, alternateOwner: alternateOwner)
        try Self.createOrValidateManagedDirectory(canonicalSupport, expectedOwner: expectedOwner, alternateOwner: alternateOwner)
        try Self.createOrValidateManagedDirectory(canonicalRecipePacks, expectedOwner: expectedOwner, alternateOwner: alternateOwner)
        try Self.createOrValidateManagedDirectory(canonicalState, expectedOwner: expectedOwner, alternateOwner: alternateOwner)
        self.expectedOwnerUID = expectedOwner
        self.alternateOwnerUID = alternateOwner
        self.root = canonicalRoot
        self.imagesDirectory = canonicalImages
        self.assetsDirectory = canonicalAssets
        self.sourceCacheDirectory = canonicalSourceCache
        self.supportDirectory = canonicalSupport
        self.recipePacksDirectory = canonicalRecipePacks
        self.operationJournalURL = canonicalState.appendingPathComponent("library-operations.json")
        self.catalogStore = CatalogStore(catalogURL: canonicalRoot.appendingPathComponent("catalog.sqlite3"))
        self.operationJournal = try LibraryOperationJournal(journalURL: self.operationJournalURL)
        let bootPayloadStorageBudget = try storageBudget ?? BootPayloadStorageBudget.shared(
            for: canonicalRoot
        )
        self.bootPayloadStorageBudget = bootPayloadStorageBudget
        self.onDemandMediaCache = try OnDemandMediaCache(
            root: canonicalSourceCache.appendingPathComponent("OnDemand", isDirectory: true),
            // Large Linux live-root media must fit one exact selected ISO;
            // quota remains logical and LRU-governed rather than preallocated.
            quotaBytes: bootPayloadStorageBudget.configuredCeilingBytes,
            minimumFreeSpaceReserveBytes: 0,
            availableCapacity: availableCapacity,
            storageBudget: bootPayloadStorageBudget
        )
        self.configuredClassifier = classifier
        self.gemmaClassifier = gemmaClassifier
        self.gemmaAuditRecorder = gemmaAuditRecorder
        self.gemmaCache = GemmaEnrichmentCache(
            url: canonicalState.appendingPathComponent("gemma-enrichment-cache.json")
        )
        self.recipePackTrustStore = recipePackTrustStore
        self.recipePackVerificationContext = RecipePackVerificationContext(appVersion: appVersion)
        self.mounter = mounter
        self.faultInjector = faultInjector
        self.availableCapacity = availableCapacity
        self.mountLedger = try DiskImageMountLedger(
            ledgerURL: canonicalState.appendingPathComponent("iso-mount.json"),
            allowedImagesRoot: canonicalImages
        )
        self.sourceInspectionMountLedger = try DiskImageMountLedger(
            ledgerURL: canonicalState.appendingPathComponent("source-iso-mount.json"),
            allowedImagesRoot: canonicalImages,
            allowExternalSourceISOs: true
        )
    }

    private nonisolated static func volumeAvailableCapacity(at url: URL) throws -> Int64? {
        try url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
    }

    public func catalogSnapshot() async throws -> ImageCatalog {
        // A long-running import/preparation owns the catalog mutation lane. A
        // re-entrant snapshot (heartbeat, progress, or UI refresh) must not
        // run readiness/recipe-pack reconciliation and write a newer revision
        // underneath that operation. Return the last cached/authoritative
        // projection without any side effects until the mutation completes.
        if catalogMutationInProgress {
            if let cachedCatalog { return cachedCatalog }
            return try await catalogStore.load()
        }
        try await ensureBuiltInRecipePack()
        if cachedCatalog == nil,
           let active = try await catalogStore.activeRecipePackManifest(),
           LocalRecipePackScope.isLocal(active.manifest.packID),
           try await localRecipeTrustBlocker(includeLastFileFailure: false) == nil {
            do { _ = try await requireActiveRecipePack() }
            catch {
                guard Self.scopedLocalRecipeFailure(error) != nil else { throw error }
                return try await catalogStore.load()
            }
        }
        if try await localRecipeTrustBlocker() != nil {
            // Trust revocation is a configuration blocker, not corruption of
            // source media. Keep read-only recovery/navigation available and
            // do not run readiness repair or publication while it is blocked.
            return try await catalogStore.load()
        }
        try await reconcileLocalOperationsIfNeeded()
        if let cachedCatalog { return cachedCatalog }
        var catalog = try await catalogStore.load()
        var changed = false
        // Normalized catalog rows intentionally do not persist presentation
        // hints that can be deterministically re-derived from the immutable
        // source filename. Repair explicit derivative hints for older imports,
        // and move only previously unverified rows from Unsupported to Action
        // Required. No recipe, firmware mode, asset path, or Ready state is
        // inferred by this reconciliation.
        for index in catalog.images.indices {
            guard let hint = BundledISOClassifier.derivativeFilenameHint(
                for: catalog.images[index].originalFilename
            ) else { continue }
            let classification = catalog.images[index].classification
            let hasBootEvidence = classification.recipeID != nil
                || !classification.supportedFirmware.isEmpty
                || !classification.requiredRelativePaths.isEmpty
                || classification.kernelArguments != nil
                || classification.recipePackID != nil
                || classification.recipePackVersion != nil
                || classification.recipePackManifestSHA256 != nil
            guard !hasBootEvidence else { continue }

            if classification.family == .unknown {
                catalog.images[index].classification.family = hint.family
                catalog.images[index].classification.displayName = hint.displayName
                catalog.images[index].classification.recommendation = hint.recommendation
                if catalog.images[index].state == .unsupported {
                    catalog.images[index].state = .actionRequired
                    catalog.images[index].statusMessage = hint.recommendation
                }
                changed = true
            }
            if catalog.images[index].classification.family == .custom,
               catalog.images[index].classification.detectedBaseFamily == nil {
                catalog.images[index].classification.detectedBaseFamily = hint.detectedBaseFamily
                changed = true
            }
        }
        // Older managed rows predate the bounded partition-layout metadata.
        // Repair that presentation fact from the exact managed ISO without
        // hashing or mounting the payload. The managed-root resolver keeps a
        // malformed or replaced filename out of this read-only repair path.
        let managedRoot = try ManagedContentRoot(url: root)
        for index in catalog.images.indices where catalog.images[index].classification.partitionLayout == nil {
            guard let storedFilename = catalog.images[index].storedFilename,
                  let relativePath = try? ManagedRelativePath(
                      rawValue: "Images/\(storedFilename)",
                      allowHiddenComponents: true
                  ),
                  let isoURL = try? managedRoot.resolve(relativePath),
                  let layout = try? ISOPartitionLayoutInspector.inspect(fileURL: isoURL) else {
                continue
            }
            catalog.images[index].classification.partitionLayout = layout
            changed = true
        }
        let activePack = try await requireActiveRecipePack()
        let recipeManifest = BootRecipeManifest(recipes: activePack.manifest.recipes)
        let legacyValidator = BootReadinessValidator(manifest: recipeManifest)
        let activeValidator = BootReadinessValidator(
            manifest: recipeManifest,
            packID: activePack.manifest.packID,
            packVersion: activePack.manifest.version.description,
            manifestSHA256: activePack.manifestSHA256,
            requirePackBinding: true
        )
        let endpoint = try PXECore.HTTPServerEndpoint(address: PXECore.IPv4Address("192.0.2.1"), port: 8080)
        for index in catalog.images.indices where catalog.images[index].state == .ready {
            let assessment: BootReadinessAssessment
            if catalog.images[index].classification.recipePackID == nil {
                let legacyAssessment = legacyValidator.assess(
                    image: catalog.images[index],
                    libraryRoot: root,
                    endpoint: endpoint,
                    requireRecordedIntegrity: true
                )
                if legacyAssessment.isReady {
                    catalog.images[index].classification.recipePackID = activePack.manifest.packID
                    catalog.images[index].classification.recipePackVersion = activePack.manifest.version.description
                    catalog.images[index].classification.recipePackManifestSHA256 = activePack.manifestSHA256
                    changed = true
                    assessment = activeValidator.assess(
                        image: catalog.images[index],
                        libraryRoot: root,
                        endpoint: endpoint,
                        requireRecordedIntegrity: true
                    )
                } else {
                    assessment = legacyAssessment
                }
            } else {
                assessment = activeValidator.assess(
                    image: catalog.images[index],
                    libraryRoot: root,
                    endpoint: endpoint,
                    requireRecordedIntegrity: true
                )
            }
            guard !assessment.isReady else { continue }
            catalog.images[index].state = .actionRequired
            catalog.images[index].statusMessage = assessment.message
            if assessment.message?.contains("ISO") == true {
                catalog.images[index].sourceIntegrityState = .failed
            } else {
                catalog.images[index].extractedAssetIntegrityState = .failed
            }
            changed = true
        }
        if changed {
            catalog.revision &+= 1
            try await catalogStore.save(catalog)
        }
        cachedCatalog = catalog
        return catalog
    }

    public func recipePacks() async throws -> RecipePackListing {
        try await ensureBuiltInRecipePack()
        return try await catalogStore.listRecipePacks()
    }

    public func activeRecipePack() async throws -> (manifest: RecipePackManifest, manifestSHA256: String) {
        try await ensureBuiltInRecipePack()
        return try await requireActiveRecipePack()
    }

    /// Passive durable approval status only. This does not hash files, infer
    /// readiness or approve use; activeRecipePack performs full verification.
    public func localRecipeTrustBlocker(includeLastFileFailure: Bool = true) async throws -> String? {
        let packs = try await catalogStore.listRecipePacks()
        guard let active = packs.active, LocalRecipePackScope.isLocal(active.packID) else { return nil }
        let trust = try await catalogStore.listLocalRecipeTrust()
        let exact = trust.approvals.filter {
            $0.packID == active.packID && $0.version == active.version
                && $0.manifestSHA256 == active.manifestSHA256 && $0.keyID == active.keyID
                && $0.publisherID == active.publisherID
        }
        if exact.contains(where: { !$0.isRevoked }) {
            if includeLastFileFailure, let failure = localRecipeConfigurationFailure,
               failure.pack == RecipePackVersionReference(packID: active.packID, version: active.version),
               failure.manifestSHA256 == active.manifestSHA256 { return failure.message }
            return nil
        }
        return (exact.isEmpty ? LocalRecipeTrustError.approvalRequired : LocalRecipeTrustError.revoked).localizedDescription
    }

    public func listLocalRecipeTrust() async throws -> LocalRecipeTrustListing {
        try await ensureBuiltInRecipePack()
        return try await catalogStore.listLocalRecipeTrust()
    }

    public func approveLocalRecipeTrust(_ request: LocalRecipeTrustApprovalRequest,
                                       commandID: UUID) async throws -> LocalRecipeTrustMutationResult {
        try request.validate()
        try await ensureBuiltInRecipePack()
        try Task.checkCancellation()
        return try await catalogStore.approveLocalRecipeTrust(request,
            context: recipePackVerificationContext, commandID: commandID)
    }

    public func revokeLocalRecipeTrust(_ request: LocalRecipeTrustRevocationRequest,
                                      commandID: UUID) async throws -> LocalRecipeTrustMutationResult {
        try request.validate()
        try await ensureBuiltInRecipePack()
        try Task.checkCancellation()
        return try await catalogStore.revokeLocalRecipeTrust(request, commandID: commandID)
    }

    public func reapproveLocalRecipeTrust(_ request: LocalRecipeTrustReapprovalRequest,
                                         commandID: UUID) async throws -> LocalRecipeTrustMutationResult {
        try request.validate()
        try await ensureBuiltInRecipePack()
        let trust = try await catalogStore.listLocalRecipeTrust()
        let packs = try await catalogStore.listRecipePacks()
        guard trust.revision == request.expectedTrustRevision,
              packs.revision == request.expectedRecipePackRevision else { throw LocalRecipeTrustError.staleReview }
        guard let old = trust.approvals.first(where: { $0.id == request.approvalID }), old.isRevoked,
              let record = packs.records.first(where: { $0.packID == old.packID && $0.version == old.version }) else {
            throw LocalRecipeTrustError.invalidApproval
        }
        let authority = try localRecipeArchiveAuthority(record: record, trustRevision: trust.revision)
        _ = try LocalRecipeTrustValidation.verify(authority.archive, approval: old,
            context: recipePackVerificationContext, allowRevoked: true)
        try Task.checkCancellation()
        let result = try await catalogStore.reapproveLocalRecipeTrust(request, authority: authority, commandID: commandID)
        localRecipeConfigurationFailure = nil
        return result
    }

    @discardableResult
    public func installRecipePack(
        _ request: RecipePackInstallRequest,
        commandID: UUID
    ) async throws -> RecipePackMutationResult {
        try request.validate()
        let manifest = try RecipePackCanonicalizer.decode(request.archive.canonicalManifest)
        let localTrust: LocalRecipeTrustListing?
        let verified: VerifiedRecipePack
        if LocalRecipePackScope.isLocal(manifest.packID) {
            try await ensureBuiltInRecipePack()
            let trust = try await catalogStore.listLocalRecipeTrust()
            verified = try LocalRecipeTrustValidation.approved(request.archive,
                currentTrust: trust, context: recipePackVerificationContext)
            localTrust = trust
        } else {
            verified = try RecipePackVerifier.verify(request.archive,
                trustStore: recipePackTrustStore, context: recipePackVerificationContext)
            localTrust = nil
        }
        let result = try await persistRecipePack(
            verified,
            activateAfterInstall: request.activateAfterInstall,
            expectedRevision: request.expectedRevision,
            commandID: commandID,
            localTrust: localTrust
        )
        if !result.demotedImageIDs.isEmpty { cachedCatalog = nil }
        return result
    }

    @discardableResult
    public func activateRecipePack(
        _ request: RecipePackActivationRequest,
        commandID: UUID
    ) async throws -> RecipePackMutationResult {
        try await ensureBuiltInRecipePack()
        let authority = try await localRecipeAuthorityForInstalled(packID: request.packID, version: request.version)
        let result = try await catalogStore.activateRecipePack(request, commandID: commandID,
            localTrustAuthority: authority)
        if !result.demotedImageIDs.isEmpty { cachedCatalog = nil }
        return result
    }

    @discardableResult
    public func rollbackRecipePack(
        _ request: RecipePackRollbackRequest,
        commandID: UUID
    ) async throws -> RecipePackMutationResult {
        try await ensureBuiltInRecipePack()
        let listing = try await catalogStore.listRecipePacks()
        guard let previous = listing.previous else {
            throw ServiceError.invalidConfiguration("No previous recipe pack is available for rollback.")
        }
        let authority = try await localRecipeAuthorityForInstalled(packID: previous.packID, version: previous.version)
        let result = try await catalogStore.rollbackRecipePack(request, commandID: commandID,
            localTrustAuthority: authority)
        if !result.demotedImageIDs.isEmpty { cachedCatalog = nil }
        return result
    }

    @discardableResult
    public func removeRecipePack(
        _ request: RecipePackRemovalRequest,
        commandID: UUID
    ) async throws -> RecipePackMutationResult {
        try await ensureBuiltInRecipePack()
        let listing = try await catalogStore.listRecipePacks()
        guard let record = listing.records.first(where: {
            $0.packID == request.packID && $0.version == request.version
        }) else {
            throw ServiceError.invalidConfiguration("The recipe-pack version does not exist.")
        }
        let result = try await catalogStore.removeRecipePack(request, commandID: commandID)
        try removeRecipePackFiles(for: record)
        return result
    }

    private func ensureBuiltInRecipePack() async throws {
        var listing = try await catalogStore.listRecipePacks()
        if let active = listing.active {
            guard active.packID == RecipePackManifest.builtInCore.packID else { return }
            if active.version >= RecipePackManifest.builtInCore.version {
                if active.version == RecipePackManifest.builtInCore.version {
                    // Resume a verified upgrade that reached activation before
                    // its image revalidation finished, without touching images
                    // blocked for another reason.
                    let pending = try await pendingBuiltInUpgradeDemotions()
                    if !pending.isEmpty {
                        cachedCatalog = nil
                        try await revalidateImagesAfterBuiltInRecipePackUpgrade(pending)
                    }
                }
                return
            }
        }
        var stages = [RecipePackManifest.builtInCore]
        if let active = listing.active, active.version == SemanticVersion("1.2.0") {
            // The catalog requires the declared immediate predecessor. Retain
            // that policy while moving an older installation through its exact
            // 1.3 record before the new bundled pack.
            stages.insert(.builtInCoreV13, at: 0)
        }
        var demotedImageIDs: Set<UUID> = []
        for (index, manifest) in stages.enumerated() {
            if index > 0 {
                guard listing.active?.packID == manifest.packID,
                      listing.active?.version == stages[index - 1].version else {
                    throw ServiceError.invalidConfiguration("The active recipe pack changed during its bundled upgrade.")
                }
            }
            let archive = try RecipePackArchive.bundled(manifest)
            if manifest.version == RecipePackManifest.builtInCoreV13.version {
                guard archive.manifestSHA256 == RecipePackManifest.builtInCoreV13ManifestSHA256 else {
                    throw ServiceError.invalidConfiguration("The retained recipe-pack upgrade bridge changed its exact identity.")
                }
            }
            var context = recipePackVerificationContext
            context.bundledManifestDigests[manifest.packID] = archive.manifestSHA256
            let verified = try RecipePackVerifier.verify(
                archive, trustStore: recipePackTrustStore, context: context
            )
            let result = try await persistRecipePack(
                verified, activateAfterInstall: true, expectedRevision: listing.revision, commandID: UUID()
            )
            if !result.demotedImageIDs.isEmpty {
                demotedImageIDs.formUnion(result.demotedImageIDs)
                cachedCatalog = nil
            }
            listing = try await catalogStore.listRecipePacks()
        }
        demotedImageIDs.formUnion(try await pendingBuiltInUpgradeDemotions())
        if !demotedImageIDs.isEmpty {
            try await revalidateImagesAfterBuiltInRecipePackUpgrade(
                demotedImageIDs.sorted { $0.uuidString < $1.uuidString }
            )
        }
    }

    private func pendingBuiltInUpgradeDemotions() async throws -> [UUID] {
        let catalog = try await catalogStore.load()
        return catalog.images.compactMap { image in
            guard image.state == .actionRequired,
                  image.statusMessage == "The active recipe pack no longer validates this image.",
                  image.classification.recipePackID == RecipePackManifest.builtInCore.packID,
                  let text = image.classification.recipePackVersion,
                  let oldVersion = SemanticVersion(text),
                  oldVersion < RecipePackManifest.builtInCore.version else { return nil }
            return image.id
        }
    }

    /// A bundled core-pack upgrade changes the signed manifest digest even when
    /// an existing recipe remains compatible. Catalog activation deliberately
    /// demotes every image bound to the old digest. For the app-owned automatic
    /// upgrade only, recompute the complete ISO and extracted-asset evidence
    /// before binding compatible images to the new immutable manifest.
    private func revalidateImagesAfterBuiltInRecipePackUpgrade(_ imageIDs: [UUID]) async throws {
        guard !imageIDs.isEmpty else { return }
        let active = try await requireActiveRecipePack()
        guard active.manifest.packID == RecipePackManifest.builtInCore.packID,
              active.manifest.version == RecipePackManifest.builtInCore.version else { return }
        let validator = BootReadinessValidator(
            manifest: BootRecipeManifest(recipes: active.manifest.recipes),
            packID: active.manifest.packID,
            packVersion: active.manifest.version.description,
            manifestSHA256: active.manifestSHA256,
            requirePackBinding: true
        )
        let endpoint = try PXECore.HTTPServerEndpoint(
            address: PXECore.IPv4Address("192.0.2.1"),
            port: 8080
        )
        let targets = Set(imageIDs)
        var catalog = try await catalogStore.load()
        var changed = false
        for index in catalog.images.indices where targets.contains(catalog.images[index].id) {
            let current = catalog.images[index]
            guard current.state == .actionRequired,
                  current.statusMessage == "The active recipe pack no longer validates this image.",
                  current.classification.recipePackID == active.manifest.packID,
                  let oldVersionText = current.classification.recipePackVersion,
                  let oldVersion = SemanticVersion(oldVersionText),
                  oldVersion < active.manifest.version else { continue }
            var candidate = current
            candidate.classification.recipePackVersion = active.manifest.version.description
            candidate.classification.recipePackManifestSHA256 = active.manifestSHA256
            candidate.classification.recommendation = nil
            candidate.statusMessage = nil
            let assessment = validator.assess(
                image: candidate,
                libraryRoot: root,
                endpoint: endpoint,
                requireRecordedIntegrity: true
            )
            guard assessment.isReady else { continue }
            candidate.state = .ready
            candidate.sourceIntegrityState = .verified
            candidate.sourceIntegrity = assessment.sourceIntegrity
            candidate.extractedAssetIntegrityState = .verified
            candidate.extractedAssetIntegrity = assessment.assetIntegrity
            catalog.images[index] = candidate
            changed = true
        }
        guard changed else { return }
        catalog.revision &+= 1
        try await catalogStore.save(catalog)
        cachedCatalog = nil
    }

    private func requireActiveRecipePack() async throws -> (manifest: RecipePackManifest, manifestSHA256: String) {
        guard let active = try await catalogStore.activeRecipePackManifest() else {
            throw ServiceError.invalidConfiguration("No verified recipe pack is active.")
        }
        if LocalRecipePackScope.isLocal(active.manifest.packID) {
            do {
                let listing = try await catalogStore.listRecipePacks()
                guard let record = listing.active, record.packID == active.manifest.packID,
                      record.version == active.manifest.version,
                      record.manifestSHA256 == active.manifestSHA256 else { throw LocalRecipeTrustError.staleReview }
                let trust = try await catalogStore.listLocalRecipeTrust()
                let authority = try localRecipeArchiveAuthority(record: record, trustRevision: trust.revision)
                _ = try LocalRecipeTrustValidation.approved(authority.archive,
                    currentTrust: trust, context: recipePackVerificationContext)
                try await catalogStore.validateActiveLocalRecipeUse(authority, expectedRecipePackRevision: listing.revision)
                localRecipeConfigurationFailure = nil
            } catch {
                if let message = Self.scopedLocalRecipeFailure(error) {
                    localRecipeConfigurationFailure = LocalRecipeConfigurationFailure(
                        pack: .init(packID: active.manifest.packID, version: active.manifest.version),
                        manifestSHA256: active.manifestSHA256, message: message)
                }
                throw error
            }
        }
        return active
    }

    private nonisolated static func scopedLocalRecipeFailure(_ error: Error) -> String? {
        if let failure = error as? LocalRecipeTrustError { return failure.localizedDescription }
        if let failure = error as? RecipePackError { return failure.localizedDescription }
        if error is DecodingError { return "The installed local recipe metadata changed. Restore the reviewed archive or roll back to another trusted recipe pack." }
        return nil
    }

    private func classifyISO(sourceFilename: String, mountedAt root: URL?) async throws -> ISOClassification {
        if let configuredClassifier {
            return try await configuredClassifier.classify(sourceFilename: sourceFilename, mountedAt: root)
        }
        try await ensureBuiltInRecipePack()
        let active = try await requireActiveRecipePack()
        return try await BundledISOClassifier(
            manifest: BootRecipeManifest(recipes: active.manifest.recipes),
            packID: active.manifest.packID,
            packVersion: active.manifest.version.description,
            manifestSHA256: active.manifestSHA256
        ).classify(sourceFilename: sourceFilename, mountedAt: root)
    }

    /// The mounted classifier recognizes a family; actual Windows installation
    /// facts come from the WIM records and setup files. AI advice and filenames
    /// cannot grant this preparation path or supply its source binding.
    private func applyWindowsMediaInspection(
        to original: ISOClassification,
        mountedAt mountedRoot: URL,
        sourceSHA256: String,
        sourceByteCount: Int64,
        deadline: Date = .distantFuture,
        forceSourceInspection: Bool = false
    ) async throws -> ISOClassification {
        try Self.checkCancellationAndDeadline(deadline)
        if !forceSourceInspection, let historical = WindowsMediaQualificationCatalog.match(
            sha256: sourceSHA256, byteCount: sourceByteCount
        ) {
            // Preserve the byte-exact historical record and its old recipe.
            try historical.validateMountedLayout(at: mountedRoot)
            try Self.checkCancellationAndDeadline(deadline)
            if configuredClassifier == nil {
                let active = try await requireActiveRecipePack()
                return historical.classification(
                    recipePackID: active.manifest.packID,
                    recipePackVersion: active.manifest.version.description,
                    recipePackManifestSHA256: active.manifestSHA256
                )
            }
            return historical.classification()
        }
        // A conflicting mounted Linux/Windows identity remains unsupported.
        // Do not override the classifier's veto merely because a WIM exists.
        guard original.family == .windows10 || original.family == .windows11 else { return original }

        let inspection: WindowsMediaInspection
        do {
            inspection = try WindowsMediaInspector.inspect(
                mountedAt: mountedRoot,
                isoSHA256: sourceSHA256,
                isoByteCount: sourceByteCount,
                interruptionCheck: { try Self.checkCancellationAndDeadline(deadline) }
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch DaemonXPCContractError.deadlineExceeded {
            throw DaemonXPCContractError.deadlineExceeded
        } catch {
            // Keep the verified source ISO available for remediation, but do
            // not extract or advertise an incompletely inspected Windows image.
            var blocked = original
            blocked.architecture = .unknown
            blocked.supportedFirmware = []
            blocked.requiredRelativePaths = []
            blocked.recipeID = nil
            blocked.kernelArguments = nil
            blocked.recipePackID = nil
            blocked.recipePackVersion = nil
            blocked.recipePackManifestSHA256 = nil
            blocked.windowsMedia = nil
            blocked.recommendation = "Windows preparation needs attention: \(error.localizedDescription)"
            return blocked
        }
        try Self.checkCancellationAndDeadline(deadline)
        let descriptor = inspection.descriptor
        let family: OperatingSystemFamily = descriptor.metadata.build >= 22_000 ? .windows11 : .windows10
        if configuredClassifier == nil {
            let active = try await requireActiveRecipePack()
            try Self.checkCancellationAndDeadline(deadline)
            return descriptor.classification(
                recipePackID: active.manifest.packID,
                recipePackVersion: active.manifest.version.description,
                recipePackManifestSHA256: active.manifestSHA256,
                recipeID: "org.pxestudio.windows.x64",
                family: family,
                supportedFirmware: inspection.supportedFirmware
            )
        }
        return descriptor.classification(
            recipeID: "org.pxestudio.windows.x64", family: family,
            supportedFirmware: inspection.supportedFirmware
        )
    }

    /// Explicit recognition of a current catalog image. The source descriptor
    /// stays open across inference; only a transient advisory result is returned.
    /// No mount, extraction, catalog update or publication is performed.
    public func identifyImageWithGemma(
        _ request: PXECore.GemmaImageIdentificationRequest,
        attemptID: UUID = UUID(),
        validateReadAuthorization: @Sendable () async throws -> Void = {}
    ) async throws -> PXECore.GemmaImageIdentificationResult {
        try request.validate()
        try Task.checkCancellation()
        let image = try await gemmaIdentificationImage(request)
        guard let controller = gemmaClassifier as? any GemmaAdvisoryExecutionControlling else {
            try await validateReadAuthorization()
            _ = try await gemmaIdentificationImage(request)
            try Task.checkCancellation()
            return .init(request: request, disposition: .unavailable)
        }
        if let policyController = controller as? GemmaAssistanceController {
            let status = try await policyController.policyStatus()
            if status.policy == .disabled {
                try await validateReadAuthorization()
                _ = try await gemmaIdentificationImage(request)
                try Task.checkCancellation()
                guard controller.advisoryExecutionBinding.assistanceStatusRevision == status.revision else {
                    throw ServiceError.invalidConfiguration("AI recognition permission changed. Try identification again.")
                }
                return .init(request: request, disposition: .off, policyRevision: status.revision)
            }
        }
        let admittedBinding = controller.advisoryExecutionBinding
        guard let binding = try await controller.prepareAdvisoryExecutionBinding() else {
            let disposition: PXECore.GemmaImageIdentificationDisposition
            var resultRevision = controller.advisoryExecutionBinding.assistanceStatusRevision
            if let policyController = controller as? GemmaAssistanceController {
                let status = try await policyController.policyStatus()
                resultRevision = status.revision
                disposition = status.policy == .disabled ? .off
                    : status.availability == .incompatible ? .incompatible
                    : status.availability == .unavailable ? .unavailable : .failed
            } else {
                disposition = .unavailable
            }
            try await validateReadAuthorization()
            _ = try await gemmaIdentificationImage(request)
            try Task.checkCancellation()
            guard controller.advisoryExecutionBinding.assistanceStatusRevision == resultRevision else {
                throw ServiceError.invalidConfiguration("AI recognition permission changed. Try identification again.")
            }
            return .init(request: request, disposition: disposition, policyRevision: resultRevision)
        }
        // A first-use payload check may advance an unknown status exactly once.
        // A disable/re-enable cycle must never admit this older request anew.
        let preparationKeptPermission = binding == admittedBinding
            || (!admittedBinding.permitsModelInvocation
                && admittedBinding.assistanceStatusRevision.map { $0 < UInt64(Int64.max)
                    && binding.assistanceStatusRevision == $0 + 1 } == true)
        guard preparationKeptPermission,
              let modelIdentity = validatedGemmaAdvisoryModelIdentity(binding.modelIdentitySHA256),
              let policyRevision = binding.assistanceStatusRevision,
              gemmaExecutionBindingIsCurrent(binding, for: controller) else {
            throw ServiceError.invalidConfiguration("AI recognition permission changed. Try identification again.")
        }
        let locations = try await catalogStore.listImageLocations(for: request.imageID)
        guard locations.revision == request.expectedCatalogRevision,
              let location = locations.locations.first(where: { $0.availability == .available && $0.hasManagedCopy })
                ?? locations.locations.first(where: { $0.availability == .available && $0.ownership == .referenced }) else {
            throw ServiceError.invalidConfiguration("No readable copy of this image is available. Reconnect its ISO folder or choose the source again.")
        }
        let sourceURL: URL
        var scopedSource: URL?
        if location.hasManagedCopy, let filename = location.storedFilename {
            sourceURL = imagesDirectory.appendingPathComponent(filename)
            try validateManagedRemovalTarget(sourceURL, root: imagesDirectory, expectedType: S_IFREG)
        } else if let bookmark = location.bookmarkData {
            sourceURL = try Self.resolveSourceObservationBookmark(bookmark)
            guard sourceURL.startAccessingSecurityScopedResource() else {
                throw ServiceError.invalidConfiguration("The image bookmark no longer grants read access. Choose the source again.")
            }
            scopedSource = sourceURL
        } else {
            throw ServiceError.invalidConfiguration("The image has no retained source access. Choose the source again.")
        }
        defer { scopedSource?.stopAccessingSecurityScopedResource() }
        let descriptor = open(sourceURL.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            throw ServiceError.invalidConfiguration("The image could not be opened safely. Reconnect or choose its source again.")
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        let verification: ReadOnlyISODescriptorVerifier.Verification
        if let bookmark = location.bookmarkData, !location.hasManagedCopy {
            verification = try await ReadOnlyISODescriptorVerifier.verifySecurityScopedFileBookmark(
                descriptor: descriptor, bookmarkData: bookmark,
                expectedByteCount: request.expectedByteCount, expectedSHA256: request.expectedSHA256,
                label: "selected ISO", bookmarkLabel: "selected ISO",
                staleRecoveryInstruction: "Choose the source again."
            )
        } else {
            verification = try await ReadOnlyISODescriptorVerifier.verify(
                descriptor: descriptor, expectedByteCount: request.expectedByteCount,
                expectedSHA256: request.expectedSHA256, label: "selected managed ISO"
            )
        }
        try Task.checkCancellation()
        let bundle = try VerifiedWindowsRecognitionEvidence.extract(
            from: handle, filename: image.originalFilename, image: image, verification: verification
        )
        try await validateGemmaIdentificationSource(request, location: location, sourceURL: sourceURL,
                                                  descriptor: descriptor, seal: verification.seal)
        let cacheKey = GemmaEnrichmentCache.key(for: bundle, modelIdentity: modelIdentity)
        let cached = cacheKey.flatMap { gemmaCache.entry(forKey: $0) }
        var modelWasInvoked = false
        var terminalAuditCommitted = false
        var verdict: GemmaEvidenceVerdict?
        var candidate: GemmaAdvisoryAuditBindingCandidate
        do {
            if let cached {
                verdict = cached
                candidate = .cacheApplied
            } else {
                // Hashing and payload preparation can outlive read authorization.
                // Recheck it immediately before entering the physical model gate.
                try await validateReadAuthorization()
                try Task.checkCancellation()
                guard gemmaExecutionBindingIsCurrent(binding, for: controller) else {
                    throw ServiceError.invalidConfiguration("AI recognition permission changed. Try identification again.")
                }
                let execution = await controller.classify(bundle, boundTo: binding)
                modelWasInvoked = execution.modelWasInvoked
                switch execution {
                case .invokedSuccess(let value):
                    verdict = value
                    candidate = .modelApplied
                case .invokedAbstained:
                    candidate = .modelAbstained
                case .notAdmitted, .notInvoked, .capacityBeforeInvocation,
                     .invokedResultInvalidated, .invokedFailure:
                    terminalAuditCommitted = await recordGemmaAdvisoryAudit(
                        attemptID: attemptID, subject: .image(imageID: request.imageID),
                        result: .failedClosed(modelWasInvoked: modelWasInvoked), modelIdentity: modelIdentity
                    )
                    try Task.checkCancellation()
                    try await validateReadAuthorization()
                    try await validateGemmaIdentificationSource(request, location: location, sourceURL: sourceURL,
                                                              descriptor: descriptor, seal: verification.seal)
                    guard gemmaExecutionBindingIsCurrent(binding, for: controller) else {
                        throw ServiceError.invalidConfiguration("AI recognition permission changed. Try identification again.")
                    }
                    return .init(request: request,
                                 disposition: execution == .capacityBeforeInvocation ? .busy : .failed,
                                 modelWasInvoked: modelWasInvoked, policyRevision: policyRevision)
                }
            }
            try Task.checkCancellation()
            var assessment = verdict.flatMap {
                GemmaVerdictEnrichment.apply(verdict: $0, to: image.classification,
                                            bundle: bundle, modelIdentity: modelIdentity).gemmaAssessment
            }
            assessment?.requiresUserReview = true
            assessment?.filledFields = []
            if assessment == nil {
                // A persisted cache entry can become unusable after host validation.
                // Do not mislabel cache validation as a newly invoked abstention.
                if cached != nil {
                    terminalAuditCommitted = await recordGemmaAdvisoryAudit(
                        attemptID: attemptID, subject: .image(imageID: request.imageID),
                        result: .failedClosed(modelWasInvoked: false), modelIdentity: modelIdentity
                    )
                    try Task.checkCancellation()
                    try await validateReadAuthorization()
                    try await validateGemmaIdentificationSource(request, location: location, sourceURL: sourceURL,
                                                              descriptor: descriptor, seal: verification.seal)
                    guard gemmaExecutionBindingIsCurrent(binding, for: controller) else {
                        throw ServiceError.invalidConfiguration("AI recognition permission changed. Try identification again.")
                    }
                    return .init(request: request, disposition: .failed, policyRevision: policyRevision)
                }
                candidate = .modelAbstained
            }
            try await validateReadAuthorization()
            try await validateGemmaIdentificationSource(request, location: location, sourceURL: sourceURL,
                                                      descriptor: descriptor, seal: verification.seal)
            guard gemmaExecutionBindingIsCurrent(binding, for: controller) else {
                throw ServiceError.invalidConfiguration("AI recognition permission changed. Try identification again.")
            }
            let selection = await commitGemmaAdvisoryAuditCandidate(
                .init(attemptID: attemptID, subject: .image(imageID: request.imageID),
                      operation: .evidenceClassification, candidate: candidate, executionBinding: binding),
                classifier: controller
            )
            // A validated nonnil receipt owns this attempt's single terminal
            // event, including a failed-closed selection. Never append again later.
            terminalAuditCommitted = selection != nil
            try Task.checkCancellation()
            try await validateReadAuthorization()
            try await validateGemmaIdentificationSource(request, location: location, sourceURL: sourceURL,
                                                      descriptor: descriptor, seal: verification.seal)
            guard gemmaExecutionBindingIsCurrent(binding, for: controller) else {
                throw ServiceError.invalidConfiguration("AI recognition permission changed. Try identification again.")
            }
            guard selection == .bindingCurrent else {
                return .init(request: request, disposition: .failed,
                             modelWasInvoked: modelWasInvoked, policyRevision: policyRevision)
            }
            if assessment != nil, cached == nil, let cacheKey, let verdict {
                gemmaCache.store(verdict, forKey: cacheKey)
            }
            let result = PXECore.GemmaImageIdentificationResult(
                request: request, disposition: assessment == nil ? .abstained : .assessment,
                assessment: assessment, modelWasInvoked: modelWasInvoked,
                usedValidatedCache: cached != nil, policyRevision: policyRevision
            )
            try result.validate()
            return result
        } catch {
            // Physical execution or validated cache use must not disappear
            // from history when later media, permission or cancellation fails.
            if !terminalAuditCommitted, modelWasInvoked || cached != nil {
                _ = await recordGemmaAdvisoryAudit(
                    attemptID: attemptID, subject: .image(imageID: request.imageID),
                    result: .failedClosed(modelWasInvoked: modelWasInvoked), modelIdentity: modelIdentity
                )
            }
            throw error
        }
    }

    private func gemmaIdentificationImage(
        _ request: PXECore.GemmaImageIdentificationRequest
    ) async throws -> ManagedBootImage {
        try Task.checkCancellation()
        let catalog = try await catalogStore.load()
        guard catalog.revision == request.expectedCatalogRevision,
              let image = catalog.images.first(where: { $0.id == request.imageID }),
              image.sha256 == request.expectedSHA256,
              image.byteCount == request.expectedByteCount else {
            throw ServiceError.invalidConfiguration("The selected image changed. Refresh and try again.")
        }
        return image
    }

    private func validateGemmaIdentificationSource(
        _ request: PXECore.GemmaImageIdentificationRequest,
        location: PXECore.ImageLocation, sourceURL: URL,
        descriptor: Int32, seal: DescriptorSeal
    ) async throws {
        try Task.checkCancellation()
        _ = try await gemmaIdentificationImage(request)
        let locations = try await catalogStore.listImageLocations(for: request.imageID)
        guard locations.revision == request.expectedCatalogRevision,
              locations.locations.contains(location) else {
            throw ServiceError.invalidConfiguration("The selected image or source changed during identification. Refresh and try again.")
        }
        if location.hasManagedCopy {
            try validateManagedRemovalTarget(sourceURL, root: imagesDirectory, expectedType: S_IFREG)
        }
        var pathMetadata = stat()
        guard try Self.descriptorSeal(descriptor, failureMessage: "The selected ISO is no longer readable.") == seal,
              lstat(sourceURL.path, &pathMetadata) == 0,
              pathMetadata.st_mode & S_IFMT == S_IFREG,
              Self.descriptorSeal(pathMetadata) == seal else {
            throw ServiceError.invalidConfiguration("The selected ISO changed during identification. Verify it and try again.")
        }
        try Task.checkCancellation()
    }

    /// Mounted-evidence classification for the full content-verification path
    /// (design 13c): the deterministic classifier needs mounted volume
    /// evidence for a family verdict, and filename-only classification stays
    /// actionRequired. The source ISO is mounted read-only, cross-checked
    /// against the verified descriptor seal, classified, and detached before
    /// the commit revalidation runs. Inspection failure is advisory: the
    /// admission falls back to the filename-only classification.
    private func classifySourceObservationWithMountedEvidence(
        bookmarkData: Data,
        sourceFilename: String,
        expectedSeal: DescriptorSeal,
        auditAttemptID: UUID,
        auditSubject: GemmaAdvisoryAuditSubject
    ) async throws -> ISOClassification {
        guard let mounter else {
            return try await classifyISO(sourceFilename: sourceFilename, mountedAt: nil)
        }
        var mountedImage: MountedDiskImage?
        var pendingGemmaEnrichment: PendingGemmaEnrichment?
        do {
            let imageURL = try Self.resolveSourceObservationBookmark(bookmarkData)
            var metadata = stat()
            guard lstat(imageURL.path, &metadata) == 0,
                  Self.descriptorSeal(metadata) == expectedSeal else {
                return try await classifyISO(sourceFilename: sourceFilename, mountedAt: nil)
            }
            try sourceInspectionMountLedger.recordProvisional(imageURL: imageURL)
            let mounted = try await mounter.mountReadOnly(imageURL: imageURL)
            mountedImage = mounted
            do {
                try sourceInspectionMountLedger.recordAttached(imageURL: imageURL, mounted: mounted)
            } catch {
                if (try? await mounter.unmount(mounted)) != nil {
                    try? sourceInspectionMountLedger.clear()
                }
                throw error
            }
            let classification = try await classifyISO(
                sourceFilename: sourceFilename,
                mountedAt: mounted.mountPoint
            )
            let gemmaPreparation = await prepareGemmaEnrichment(
                classification,
                sourceFileURL: imageURL,
                sourceFilename: sourceFilename,
                auditAttemptID: auditAttemptID,
                auditSubject: auditSubject
            )
            if case .pending(let pending) = gemmaPreparation {
                pendingGemmaEnrichment = pending
            }
            try await mounter.unmount(mounted)
            try sourceInspectionMountLedger.clear()
            mountedImage = nil
            try Task.checkCancellation()
            let finalization = await finalizeGemmaEnrichment(gemmaPreparation)
            if finalization.terminalAuditWasCommitted {
                // The conditional append owns this attempt's one terminal
                // event. A cancellation observed after finalization must not
                // submit a second failed-closed row from the outer catch.
                pendingGemmaEnrichment = nil
            }
            try Task.checkCancellation()
            return finalization.classification
        } catch is CancellationError {
            if let mountedImage {
                if (try? await mounter.unmount(mountedImage)) != nil {
                    try? sourceInspectionMountLedger.clear()
                }
            } else {
                try? await sourceInspectionMountLedger.cleanOrphan(awaitProvisionalAttachment: false)
            }
            if let pendingGemmaEnrichment {
                await recordFailedClosedGemmaEnrichment(pendingGemmaEnrichment)
            }
            throw CancellationError()
        } catch {
            if let mountedImage {
                if (try? await mounter.unmount(mountedImage)) != nil {
                    try? sourceInspectionMountLedger.clear()
                }
            } else {
                try? await sourceInspectionMountLedger.cleanOrphan(awaitProvisionalAttachment: false)
            }
            if let pendingGemmaEnrichment {
                await recordFailedClosedGemmaEnrichment(pendingGemmaEnrichment)
            }
            return try await classifyISO(sourceFilename: sourceFilename, mountedAt: nil)
        }
    }

    /// Prepares a bounded advisory candidate without exposing it, caching it,
    /// or recording a positive terminal outcome. Final authority is deferred
    /// until mounted-source cleanup succeeds.
    private func prepareGemmaEnrichment(
        _ classification: ISOClassification,
        sourceFileURL: URL,
        sourceFilename: String,
        auditAttemptID: UUID,
        auditSubject: GemmaAdvisoryAuditSubject
    ) async -> GemmaEnrichmentPreparation {
        guard let gemmaClassifier else { return .deterministic(classification) }
        guard let executionController = gemmaClassifier as? any GemmaAdvisoryExecutionControlling else {
            _ = await recordGemmaAdvisoryAudit(
                attemptID: auditAttemptID,
                subject: auditSubject,
                result: .failedClosed(modelWasInvoked: false),
                modelIdentity: nil
            )
            return .deterministic(classification)
        }
        var modelIdentity = validatedGemmaAdvisoryModelIdentity(
            executionController.advisoryExecutionBinding.modelIdentitySHA256
        )
        var metadata = stat()
        guard lstat(sourceFileURL.path, &metadata) == 0 else {
            _ = await recordGemmaAdvisoryAudit(
                attemptID: auditAttemptID,
                subject: auditSubject,
                result: .failedClosed(modelWasInvoked: false),
                modelIdentity: modelIdentity
            )
            return .deterministic(classification)
        }
        do {
            let handle = try FileHandle(forReadingFrom: sourceFileURL)
            defer { try? handle.close() }
            let bundle = try ISOEvidenceBundleExtractor.extract(
                from: handle,
                filename: sourceFilename,
                byteCount: metadata.st_size
            )
            guard let executionBinding = try await executionController.prepareAdvisoryExecutionBinding() else {
                _ = await recordGemmaAdvisoryAudit(
                    attemptID: auditAttemptID,
                    subject: auditSubject,
                    result: .failedClosed(modelWasInvoked: false),
                    modelIdentity: nil
                )
                return .deterministic(classification)
            }
            modelIdentity = validatedGemmaAdvisoryModelIdentity(
                executionBinding.modelIdentitySHA256
            )
            let key = GemmaEnrichmentCache.key(
                for: bundle,
                modelIdentity: modelIdentity
            )
            if let key,
               gemmaExecutionBindingIsCurrent(
                   executionBinding,
                   for: executionController
               ),
               let cached = gemmaCache.entry(forKey: key) {
                guard gemmaExecutionBindingIsCurrent(
                    executionBinding,
                    for: executionController
                ) else {
                    _ = await recordGemmaAdvisoryAudit(
                        attemptID: auditAttemptID,
                        subject: auditSubject,
                        result: .failedClosed(modelWasInvoked: false),
                        modelIdentity: modelIdentity
                    )
                    return .deterministic(classification)
                }
                let enriched = GemmaVerdictEnrichment.apply(
                    verdict: cached,
                    to: classification,
                    bundle: bundle,
                    modelIdentity: modelIdentity
                )
                guard enriched.gemmaAssessment != nil else {
                    _ = await recordGemmaAdvisoryAudit(
                        attemptID: auditAttemptID,
                        subject: auditSubject,
                        result: .failedClosed(modelWasInvoked: false),
                        modelIdentity: modelIdentity
                    )
                    return .deterministic(classification)
                }
                guard gemmaExecutionBindingIsCurrent(
                    executionBinding,
                    for: executionController
                ) else {
                    _ = await recordGemmaAdvisoryAudit(
                        attemptID: auditAttemptID,
                        subject: auditSubject,
                        result: .failedClosed(modelWasInvoked: false),
                        modelIdentity: modelIdentity
                    )
                    return .deterministic(classification)
                }
                return .pending(PendingGemmaEnrichment(
                    deterministicClassification: classification,
                    enrichedClassification: enriched,
                    verdict: cached,
                    cacheKey: nil,
                    auditRequest: GemmaAdvisoryAuditConditionalCommitRequest(
                        attemptID: auditAttemptID,
                        subject: auditSubject,
                        operation: .evidenceClassification,
                        candidate: .cacheApplied,
                        executionBinding: executionBinding
                    ),
                    executionController: executionController
                ))
            }

            let execution = await executionController.classify(
                bundle,
                boundTo: executionBinding
            )
            switch execution {
            case .notAdmitted, .notInvoked, .capacityBeforeInvocation,
                 .invokedResultInvalidated, .invokedFailure:
                _ = await recordGemmaAdvisoryAudit(
                    attemptID: auditAttemptID,
                    subject: auditSubject,
                    result: .failedClosed(
                        modelWasInvoked: execution.modelWasInvoked
                    ),
                    modelIdentity: modelIdentity
                )
                return .deterministic(classification)
            case .invokedAbstained:
                guard modelIdentity != nil else {
                    _ = await recordGemmaAdvisoryAudit(
                        attemptID: auditAttemptID,
                        subject: auditSubject,
                        result: .failedClosed(modelWasInvoked: true),
                        modelIdentity: nil
                    )
                    return .deterministic(classification)
                }
                return .pending(PendingGemmaEnrichment(
                    deterministicClassification: classification,
                    enrichedClassification: nil,
                    verdict: nil,
                    cacheKey: nil,
                    auditRequest: GemmaAdvisoryAuditConditionalCommitRequest(
                        attemptID: auditAttemptID,
                        subject: auditSubject,
                        operation: .evidenceClassification,
                        candidate: .modelAbstained,
                        executionBinding: executionBinding
                    ),
                    executionController: executionController
                ))
            case .invokedSuccess(let verdict):
                guard modelIdentity != nil else {
                    _ = await recordGemmaAdvisoryAudit(
                        attemptID: auditAttemptID,
                        subject: auditSubject,
                        result: .failedClosed(modelWasInvoked: true),
                        modelIdentity: nil
                    )
                    return .deterministic(classification)
                }
                let enriched = GemmaVerdictEnrichment.apply(
                    verdict: verdict,
                    to: classification,
                    bundle: bundle,
                    modelIdentity: modelIdentity
                )
                guard enriched.gemmaAssessment != nil else {
                    return .pending(PendingGemmaEnrichment(
                        deterministicClassification: classification,
                        enrichedClassification: nil,
                        verdict: nil,
                        cacheKey: nil,
                        auditRequest: GemmaAdvisoryAuditConditionalCommitRequest(
                            attemptID: auditAttemptID,
                            subject: auditSubject,
                            operation: .evidenceClassification,
                            candidate: .modelAbstained,
                            executionBinding: executionBinding
                        ),
                        executionController: executionController
                    ))
                }
                guard gemmaExecutionBindingIsCurrent(
                    executionBinding,
                    for: executionController
                ) else {
                    _ = await recordGemmaAdvisoryAudit(
                        attemptID: auditAttemptID,
                        subject: auditSubject,
                        result: .failedClosed(modelWasInvoked: true),
                        modelIdentity: modelIdentity
                    )
                    return .deterministic(classification)
                }
                return .pending(PendingGemmaEnrichment(
                    deterministicClassification: classification,
                    enrichedClassification: enriched,
                    verdict: verdict,
                    cacheKey: key,
                    auditRequest: GemmaAdvisoryAuditConditionalCommitRequest(
                        attemptID: auditAttemptID,
                        subject: auditSubject,
                        operation: .evidenceClassification,
                        candidate: .modelApplied,
                        executionBinding: executionBinding
                    ),
                    executionController: executionController
                ))
            }
        } catch {
            _ = await recordGemmaAdvisoryAudit(
                attemptID: auditAttemptID,
                subject: auditSubject,
                result: .failedClosed(modelWasInvoked: false),
                modelIdentity: modelIdentity
            )
            return .deterministic(classification)
        }
    }

    private func finalizeGemmaEnrichment(
        _ preparation: GemmaEnrichmentPreparation
    ) async -> FinalizedGemmaEnrichment {
        let pending: PendingGemmaEnrichment
        switch preparation {
        case .deterministic(let classification):
            return FinalizedGemmaEnrichment(
                classification: classification,
                terminalAuditWasCommitted: false
            )
        case .pending(let candidate):
            pending = candidate
        }
        // This is the final suspension before returning the classification.
        // The receipt accepts this service-level advisory attempt only;
        // catalog persistence remains governed by the later commit saga.
        guard let selection = await commitGemmaAdvisoryAuditCandidate(
            pending.auditRequest,
            classifier: pending.executionController
        ) else {
            return FinalizedGemmaEnrichment(
                classification: pending.deterministicClassification,
                terminalAuditWasCommitted: false
            )
        }
        guard selection == .bindingCurrent else {
            return FinalizedGemmaEnrichment(
                classification: pending.deterministicClassification,
                terminalAuditWasCommitted: true
            )
        }
        if let cacheKey = pending.cacheKey,
           let verdict = pending.verdict {
            gemmaCache.store(verdict, forKey: cacheKey)
        }
        return FinalizedGemmaEnrichment(
            classification: pending.enrichedClassification
                ?? pending.deterministicClassification,
            terminalAuditWasCommitted: true
        )
    }

    private func gemmaExecutionBindingIsCurrent(
        _ executionBinding: GemmaAdvisoryExecutionBinding,
        for classifier: any GemmaAdvisoryExecutionControlling
    ) -> Bool {
        executionBinding.permitsModelInvocation
            && classifier.advisoryExecutionBinding == executionBinding
    }

    private func commitGemmaAdvisoryAuditCandidate(
        _ request: GemmaAdvisoryAuditConditionalCommitRequest,
        classifier: any GemmaAdvisoryExecutionControlling
    ) async -> GemmaAdvisoryAuditCommitSelection? {
        guard let gemmaAuditRecorder else { return nil }
        do {
            let acknowledgement = try await gemmaAuditRecorder
                .commitGemmaAdvisoryAuditIfSupported(
                    request,
                    currentExecutionBinding: {
                        classifier.advisoryExecutionBinding
                    }
                )
            guard case .committed(let receipt) = acknowledgement,
                  receipt.isValid(for: request) else {
                return nil
            }
            return receipt.selection
        } catch {
            return nil
        }
    }

    private func recordFailedClosedGemmaEnrichment(
        _ pending: PendingGemmaEnrichment
    ) async {
        _ = await recordGemmaAdvisoryAudit(
            attemptID: pending.auditRequest.attemptID,
            subject: pending.auditRequest.subject,
            result: .failedClosed(modelWasInvoked: pending.modelWasInvoked),
            modelIdentity: pending.auditRequest.executionBinding.modelIdentitySHA256
        )
    }

    private func recordGemmaAdvisoryAudit(
        attemptID: UUID,
        subject: GemmaAdvisoryAuditSubject,
        result: GemmaAdvisoryAuditTerminalResult,
        modelIdentity: String?
    ) async -> Bool {
        guard let gemmaAuditRecorder else { return false }
        do {
            _ = try await gemmaAuditRecorder.recordGemmaAdvisoryAudit(
                attemptID: attemptID,
                subject: subject,
                operation: .evidenceClassification,
                result: result,
                modelIdentitySHA256: modelIdentity
            )
            return true
        } catch {
            return false
        }
    }

    private static func resolveSourceObservationBookmark(_ bookmarkData: Data) throws -> URL {
        var bookmarkIsStale = false
        let url: URL
        do {
            url = try URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withSecurityScope, .withoutUI],
                relativeTo: nil,
                bookmarkDataIsStale: &bookmarkIsStale
            )
        } catch {
            throw ServiceError.importFailed(
                "The source-observation bookmark could not be resolved safely."
            )
        }
        guard !bookmarkIsStale else {
            throw ServiceError.importFailed(
                "The source-observation bookmark is stale. Re-scan the ISO folder and try again."
            )
        }
        return url
    }

    private func activeReadinessValidator(
        interruptionCheck: @escaping @Sendable () throws -> Void = {}
    ) async throws -> BootReadinessValidator {
        if configuredClassifier != nil {
            return BootReadinessValidator(interruptionCheck: interruptionCheck)
        }
        let active = try await requireActiveRecipePack()
        return BootReadinessValidator(
            manifest: BootRecipeManifest(recipes: active.manifest.recipes),
            packID: active.manifest.packID,
            packVersion: active.manifest.version.description,
            manifestSHA256: active.manifestSHA256,
            requirePackBinding: true,
            interruptionCheck: interruptionCheck
        )
    }

    private func localRecipeAuthorityForInstalled(packID: String, version: SemanticVersion) async throws -> LocalRecipeArchiveAuthority? {
        guard LocalRecipePackScope.isLocal(packID) else { return nil }
        let listing = try await catalogStore.listRecipePacks()
        guard let record = listing.records.first(where: { $0.packID == packID && $0.version == version }) else {
            throw LocalRecipeTrustError.invalidApproval
        }
        let trust = try await catalogStore.listLocalRecipeTrust()
        let authority = try localRecipeArchiveAuthority(record: record, trustRevision: trust.revision)
        _ = try LocalRecipeTrustValidation.approved(authority.archive, currentTrust: trust,
            context: recipePackVerificationContext)
        return authority
    }

    private func localRecipeArchiveAuthority(record: RecipePackRecord, trustRevision: UInt64) throws -> LocalRecipeArchiveAuthority {
        let reader = LocalRecipeArchiveReader(root: recipePacksDirectory,
            expectedOwner: expectedOwnerUID, alternateOwner: alternateOwnerUID)
        let archive = try reader.load(record)
        let digest = try LocalRecipeTrustArchiveIdentity.sha256(archive)
        return LocalRecipeArchiveAuthority(archive: archive, trustRevision: trustRevision,
            context: recipePackVerificationContext) {
            try Task.checkCancellation()
            guard try LocalRecipeTrustArchiveIdentity.sha256(reader.load(record)) == digest else {
                throw LocalRecipeTrustError.staleReview
            }
        }
    }

    private func localRecipeRecord(_ pack: VerifiedRecipePack) -> RecipePackRecord {
        RecipePackRecord(packID: pack.manifest.packID, version: pack.manifest.version,
            manifestSHA256: pack.manifestSHA256, publisherID: pack.manifest.publisherID,
            provenance: pack.manifest.provenance, trustPolicy: pack.manifest.trustPolicy,
            signatureAlgorithm: pack.signatureAlgorithm, keyID: pack.keyID, state: .installed,
            recipeCount: pack.manifest.recipes.count, supportAssetCount: pack.assets.count,
            supportAssetBytes: pack.assets.reduce(Int64(0)) { $0 + Int64($1.data.count) },
            releaseNotes: pack.manifest.releaseNotes, installedAt: Date())
    }

    private struct RecipePackFileTrust: Codable {
        var publisherID: String
        var trustPolicy: RecipePackTrustPolicy
        var signatureAlgorithm: RecipePackSignatureAlgorithm
        var keyID: String
        var manifestSHA256: String
    }

    private func persistRecipePack(
        _ pack: VerifiedRecipePack,
        activateAfterInstall: Bool,
        expectedRevision: UInt64,
        commandID: UUID,
        localTrust: LocalRecipeTrustListing? = nil
    ) async throws -> RecipePackMutationResult {
        let packRoot = recipePacksDirectory.appendingPathComponent(pack.manifest.packID, isDirectory: true)
        let destination = packRoot.appendingPathComponent(pack.manifest.version.description, isDirectory: true)
        let staging = recipePacksDirectory.appendingPathComponent(
            ".staging-\(commandID.uuidString.lowercased())-\(UUID().uuidString.lowercased())",
            isDirectory: true
        )
        try Self.createOrValidateManagedDirectory(packRoot, expectedOwner: expectedOwnerUID, alternateOwner: alternateOwnerUID)
        var committedNewFiles = false
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try validateRecipePackFiles(pack, at: destination)
            } else {
                try writeRecipePackFiles(pack, to: staging)
                guard rename(staging.path, destination.path) == 0 else {
                    throw ServiceError.importFailed(
                        "Could not commit immutable recipe-pack files: \(String(cString: strerror(errno)))."
                    )
                }
                committedNewFiles = true
                try synchronizeDirectory(at: packRoot)
                try faultInjector(.recipePackFilesCommitted)
            }
            let authority: LocalRecipeArchiveAuthority?
            if LocalRecipePackScope.isLocal(pack.manifest.packID) {
                guard let localTrust else { throw LocalRecipeTrustError.approvalRequired }
                authority = try localRecipeArchiveAuthority(record: localRecipeRecord(pack), trustRevision: localTrust.revision)
            } else {
                authority = nil
            }
            let result = try await catalogStore.installRecipePack(
                pack,
                activateAfterInstall: activateAfterInstall,
                expectedRevision: expectedRevision,
                commandID: commandID,
                localTrustAuthority: authority
            )
            return result
        } catch {
            if FileManager.default.fileExists(atPath: staging.path) {
                try? FileManager.default.removeItem(at: staging)
                try? synchronizeDirectory(at: recipePacksDirectory)
            }
            if committedNewFiles, FileManager.default.fileExists(atPath: destination.path) {
                try? FileManager.default.removeItem(at: destination)
                try? synchronizeDirectory(at: packRoot)
            }
            throw error
        }
    }

    private func writeRecipePackFiles(_ pack: VerifiedRecipePack, to staging: URL) throws {
        guard mkdir(staging.path, 0o700) == 0 else {
            throw ServiceError.importFailed(
                "Could not create recipe-pack staging: \(String(cString: strerror(errno)))."
            )
        }
        let assetsRoot = staging.appendingPathComponent("Assets", isDirectory: true)
        try Self.createOrValidateManagedDirectory(assetsRoot, expectedOwner: expectedOwnerUID, alternateOwner: alternateOwnerUID)
        let manifestURL = staging.appendingPathComponent("manifest.json")
        let digestURL = staging.appendingPathComponent("manifest.sha256")
        let signatureURL = staging.appendingPathComponent("signature.bin")
        let trustURL = staging.appendingPathComponent("trust.json")
        try pack.canonicalManifest.write(to: manifestURL, options: .withoutOverwriting)
        try Data((pack.manifestSHA256 + "\n").utf8).write(to: digestURL, options: .withoutOverwriting)
        try pack.signature.write(to: signatureURL, options: .withoutOverwriting)
        let trustEncoder = JSONEncoder()
        trustEncoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try trustEncoder.encode(RecipePackFileTrust(
            publisherID: pack.manifest.publisherID,
            trustPolicy: pack.manifest.trustPolicy,
            signatureAlgorithm: pack.signatureAlgorithm,
            keyID: pack.keyID,
            manifestSHA256: pack.manifestSHA256
        )).write(to: trustURL, options: .withoutOverwriting)

        for asset in pack.assets {
            let target = assetsRoot.appendingPathComponent(asset.relativePath.rawValue)
            try FileManager.default.createDirectory(
                at: target.deletingLastPathComponent(),
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            try asset.data.write(to: target, options: .withoutOverwriting)
        }
        try Self.makeTreePrivate(staging)
        for url in try recipePackRegularFiles(at: staging) { try synchronizeFile(at: url) }
        for directory in try recipePackDirectories(at: staging) { try synchronizeDirectory(at: directory) }
        try validateRecipePackFiles(pack, at: staging)
    }

    private func validateRecipePackFiles(_ pack: VerifiedRecipePack, at root: URL) throws {
        try Self.validateExistingManagedDirectory(root)
        let manifestURL = root.appendingPathComponent("manifest.json")
        let bytes = try Data(contentsOf: manifestURL, options: [.mappedIfSafe])
        guard bytes == pack.canonicalManifest,
              RecipePackVerifier.sha256(bytes) == pack.manifestSHA256,
              try String(contentsOf: root.appendingPathComponent("manifest.sha256"), encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines) == pack.manifestSHA256,
              try Data(contentsOf: root.appendingPathComponent("signature.bin")) == pack.signature else {
            throw ServiceError.invalidConfiguration(
                "The immutable recipe-pack directory does not match its verified manifest and signature."
            )
        }
        let assetsRoot = root.appendingPathComponent("Assets", isDirectory: true)
        try Self.validateExistingManagedDirectory(assetsRoot)
        let descriptors = Dictionary(uniqueKeysWithValues: pack.manifest.supportAssets.map {
            ($0.relativePath, $0)
        })
        guard descriptors.count == pack.assets.count else {
            throw ServiceError.invalidConfiguration("Recipe-pack support-asset metadata is inconsistent.")
        }
        for asset in pack.assets {
            guard let descriptor = descriptors[asset.relativePath] else {
                throw ServiceError.invalidConfiguration("A recipe-pack support asset is undeclared.")
            }
            let url = assetsRoot.appendingPathComponent(asset.relativePath.rawValue)
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0,
                  metadata.st_mode & S_IFMT == S_IFREG,
                  metadata.st_uid == geteuid(),
                  metadata.st_nlink == 1,
                  Int64(metadata.st_size) == descriptor.byteCount,
                  RecipePackVerifier.sha256(try Data(contentsOf: url, options: [.mappedIfSafe])) == descriptor.sha256 else {
                throw ServiceError.invalidConfiguration(
                    "Recipe-pack support asset \(asset.relativePath.rawValue) changed after verification."
                )
            }
        }
    }

    private func removeRecipePackFiles(for record: RecipePackRecord) throws {
        let packRoot = recipePacksDirectory.appendingPathComponent(record.packID, isDirectory: true)
        let destination = packRoot.appendingPathComponent(record.version.description, isDirectory: true)
        guard destination.deletingLastPathComponent().standardizedFileURL == packRoot.standardizedFileURL else {
            throw ServiceError.unsafePath("The recipe-pack removal target escaped its managed root.")
        }
        if FileManager.default.fileExists(atPath: destination.path) {
            let manifest = try Data(contentsOf: destination.appendingPathComponent("manifest.json"))
            guard RecipePackVerifier.sha256(manifest) == record.manifestSHA256 else {
                throw ServiceError.invalidConfiguration(
                    "Recipe-pack file cleanup stopped because the immutable manifest no longer matches the catalog."
                )
            }
            try Self.validateExistingManagedDirectory(destination)
            try FileManager.default.removeItem(at: destination)
            try synchronizeDirectory(at: packRoot)
        }
        if FileManager.default.fileExists(atPath: packRoot.path),
           try FileManager.default.contentsOfDirectory(atPath: packRoot.path).isEmpty {
            try FileManager.default.removeItem(at: packRoot)
            try synchronizeDirectory(at: recipePacksDirectory)
        }
    }

    private func recipePackRegularFiles(at root: URL) throws -> [URL] {
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [])
        var result: [URL] = []
        while let url = enumerator?.nextObject() as? URL {
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0, metadata.st_mode & S_IFMT != S_IFLNK else {
                throw ServiceError.invalidConfiguration("A staged recipe-pack path is unsafe.")
            }
            if metadata.st_mode & S_IFMT == S_IFREG { result.append(url) }
        }
        return result.sorted { $0.path < $1.path }
    }

    private func recipePackDirectories(at root: URL) throws -> [URL] {
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [])
        var result = [root]
        while let url = enumerator?.nextObject() as? URL {
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0 else {
                throw ServiceError.invalidConfiguration("A staged recipe-pack directory disappeared.")
            }
            if metadata.st_mode & S_IFMT == S_IFDIR { result.append(url) }
        }
        return result.sorted { $0.pathComponents.count > $1.pathComponents.count }
    }

    private func synchronizeFile(at url: URL) throws {
        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            throw ServiceError.importFailed("Could not open a recipe-pack file for synchronization.")
        }
        defer { close(descriptor) }
        guard fsync(descriptor) == 0 else {
            throw ServiceError.importFailed("Could not synchronize a recipe-pack file.")
        }
    }

    // MARK: - Image locations

    public func imageLocations(
        for imageID: UUID
    ) async throws -> PXECore.ImageLocationDisclosureListing {
        let listing = try await catalogStore.listImageLocationDisclosures(for: imageID)
        try listing.validate()
        return listing
    }

    /// Attaches a user-owned ISO as a referenced secondary location only after
    /// the helper proves that the supplied read-only descriptor contains the
    /// canonical image's exact byte count and SHA-256. The bookmark remains an
    /// opaque access grant in the root-owned catalog and is never returned by
    /// the disclosure API.
    public func attachReferencedImageLocation(
        fromReadOnlyFileHandle input: FileHandle,
        request: PXECore.ImageLocationAttachmentRequest,
        locationID: UUID,
        verifiedAt: Date = Date()
    ) async throws -> PXECore.ImageLocationDisclosureListing {
        try request.validate()
        let preflight = try await catalogStore.imageLocationAttachmentPreflight(
            for: request.imageID,
            bookmarkSHA256: request.bookmarkSHA256
        )
        guard preflight.revision == request.expectedRevision else {
            throw ServiceError.invalidConfiguration(
                "The image catalog changed before the referenced location was verified. Refresh and try again."
            )
        }
        guard preflight.locationCount < PXECore.ImageLocationDisclosureListing.maximumLocations else {
            throw ServiceError.invalidConfiguration(
                "This canonical image already has the maximum number of manageable locations."
            )
        }
        guard !preflight.bookmarkAlreadyAttached else {
            throw ServiceError.invalidConfiguration(
                "This security-scoped ISO location is already attached to the canonical image."
            )
        }
        try await Self.verifyReferencedDescriptor(
            input,
            bookmarkData: request.bookmarkData,
            matches: preflight.canonicalImage
        )
        try Task.checkCancellation()

        // Hashing may take minutes for large ISOs. Reserve the short mutation
        // lane only for the revision-checked transactional insert.
        guard !catalogMutationInProgress else {
            throw ServiceError.busy(retryAfterMilliseconds: 500)
        }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }

        let location = PXECore.ImageLocation(
            id: locationID,
            canonicalImageID: request.imageID,
            ownership: .referenced,
            bookmarkData: request.bookmarkData,
            bookmarkSHA256: request.bookmarkSHA256,
            volumeIdentifierHint: request.volumeIdentifierHint,
            availability: .available,
            isPrimary: false,
            verifiedAt: verifiedAt,
            createdAt: verifiedAt
        )
        let attached = try await catalogStore.attachImageLocation(
            location,
            expectedRevision: request.expectedRevision
        )
        cachedCatalog?.revision = attached.revision
        let disclosure = attached.disclosure()
        try disclosure.validate()
        return disclosure
    }

    public func detachReferencedImageLocation(
        _ request: PXECore.ImageLocationDetachmentRequest
    ) async throws -> PXECore.ImageLocationDisclosureListing {
        try request.validate()
        guard !catalogMutationInProgress else {
            throw ServiceError.busy(retryAfterMilliseconds: 500)
        }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }
        let detached = try await catalogStore.detachImageLocation(
            id: request.locationID,
            from: request.imageID,
            expectedRevision: request.expectedRevision
        )
        cachedCatalog?.revision = detached.revision
        let disclosure = detached.disclosure()
        try disclosure.validate()
        return disclosure
    }

    public func setPrimaryImageLocation(
        _ request: PXECore.ImageLocationPrimarySelectionRequest
    ) async throws -> PXECore.ImageLocationDisclosureListing {
        try request.validate()
        let candidate = try await catalogStore.imageLocationPrimaryCandidate(
            id: request.locationID,
            imageID: request.imageID
        )
        guard candidate.revision == request.expectedRevision else {
            throw ServiceError.invalidConfiguration(
                "The image catalog changed before the managed primary was verified. Refresh and try again."
            )
        }
        guard candidate.location.hasManagedCopy,
              let storedFilename = candidate.location.storedFilename,
              candidate.location.availability == .available,
              !candidate.location.isPrimary else {
            throw ServiceError.invalidConfiguration(
                "Select an available secondary managed copy as the compatibility primary."
            )
        }
        _ = try await verifyManagedPrimaryCandidate(
            storedFilename,
            matches: candidate.canonicalImage
        )
        try Task.checkCancellation()

        guard !catalogMutationInProgress else {
            throw ServiceError.busy(retryAfterMilliseconds: 500)
        }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }

        let updated = try await catalogStore.setPrimaryImageLocation(
            id: request.locationID,
            for: request.imageID,
            expectedRevision: request.expectedRevision
        )
        // The legacy image projection stores the selected managed filename, so
        // every cached projection must be rebuilt after primary selection.
        cachedCatalog = nil
        let disclosure = updated.disclosure()
        try disclosure.validate()
        return disclosure
    }

    /// Copies an explicitly admitted referenced ISO into managed storage, then
    /// classifies, extracts, validates, and atomically promotes that copy while
    /// retaining the user-owned source as a secondary referenced location.
    ///
    /// This remains the explicit compatibility/import path. The current GUI
    /// publication command uses `prepareReferencedImageInPlace` and does not
    /// call this method implicitly.
    @discardableResult
    public func prepareReferencedISO(
        fromReadOnlyFileHandle input: FileHandle,
        request: PXECore.ReferencedImagePreparationRequest,
        operationID: UUID,
        options: ImportOptions = ImportOptions(),
        publicationRequired: Bool = false,
        deadline: Date = .distantFuture,
        progress: ProgressHandler? = nil
    ) async throws -> PXECore.ReferencedImagePreparationResult {
        try request.validate()
        try await reconcileLocalOperationsIfNeeded()
        if let replayed = try await replayedReferencedImagePreparationResult(
            operationID: operationID,
            request: request
        ) {
            await progress?(ImportProgress(
                phase: .complete,
                bytesCopied: request.expectedByteCount,
                totalBytes: request.expectedByteCount
            ))
            return replayed
        }
        guard !catalogMutationInProgress else {
            throw ServiceError.importFailed("Another library change is already in progress.")
        }
        try await requireNoPendingOperation()

        let preflight = try await catalogStore.referencedImagePreparationPreflight(request)
        guard preflight.catalogRevision == request.expectedCatalogRevision,
              let bookmarkData = preflight.referencedLocation.bookmarkData,
              let bookmarkSHA256 = preflight.referencedLocation.bookmarkSHA256 else {
            throw ServiceError.invalidConfiguration(
                "The referenced ISO authority changed before preparation began. Refresh and try again."
            )
        }
        if let sourceLease = request.sourceLease {
            try sourceLease.validate()
            guard sourceLease.sourceID == request.sourceID,
                  sourceLease.sourceRevision == request.expectedSourceRevision,
                  sourceLease.observationID == request.observationID,
                  sourceLease.observationFingerprintSHA256 == request.observationFingerprintSHA256,
                  sourceLease.contentSHA256 == nil || sourceLease.contentSHA256 == request.expectedSHA256,
                  sourceLease.verifiedByteCount == request.expectedByteCount else {
                throw ServiceError.importFailed(
                    "The referenced-image source lease is not bound to the selected observation."
                )
            }
        }
        let safeFilename = URL(fileURLWithPath: preflight.observation.filename).lastPathComponent
        guard safeFilename == preflight.observation.filename,
              safeFilename.utf8.count <= 255,
              safeFilename.lowercased().hasSuffix(".iso") else {
            throw ServiceError.importFailed("The referenced ISO does not have a safe .iso filename.")
        }
        let descriptor = input.fileDescriptor
        guard descriptor >= 0,
              fcntl(descriptor, F_GETFL) & O_ACCMODE == O_RDONLY else {
            throw ServiceError.importFailed("The referenced ISO must use a read-only file handle.")
        }
        let authoritySeal = try ReadOnlyISODescriptorVerifier.verifySourceObservationAuthority(
            descriptor: descriptor,
            source: preflight.source,
            observation: preflight.observation,
            fileBookmarkData: bookmarkData
        )
        guard authoritySeal.byteCount == request.expectedByteCount else {
            throw ServiceError.importFailed(
                "The referenced ISO size no longer matches its canonical identity."
            )
        }

        try ensureCapacity(
            for: request.expectedByteCount,
            reserve: options.minimumFreeSpaceReserve
        )
        let managedLocationID = UUID()
        let temporaryURL = imagesDirectory.appendingPathComponent(
            ".import-\(request.imageID.uuidString).tmp"
        )
        let destinationURL = imagesDirectory.appendingPathComponent(
            "\(request.imageID.uuidString).iso"
        )
        let importStagingRoot = root.appendingPathComponent(
            ".ImportStaging/\(operationID.uuidString)",
            isDirectory: true
        )
        let assetStagingRoot = importStagingRoot.appendingPathComponent("assets", isDirectory: true)
        let assetDestination = assetsDirectory.appendingPathComponent(
            request.imageID.uuidString,
            isDirectory: true
        )
        let initialReservation = try capacityReservation(
            isoBytes: request.expectedByteCount,
            extractedBytes: 0,
            reserve: options.minimumFreeSpaceReserve
        )
        let requestFingerprint = try LibraryOperationRecord.preparationRequestFingerprint(request)

        // Preflight and bookmark authority resolution deliberately happen
        // outside the long mutation lane. Reacquire it after those actor hops:
        // another operation may have started while this actor was reentrant.
        try await requireNoPendingOperation()
        guard !catalogMutationInProgress else {
            throw ServiceError.busy(retryAfterMilliseconds: 500)
        }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }
        guard !FileManager.default.fileExists(atPath: temporaryURL.path),
              !FileManager.default.fileExists(atPath: destinationURL.path),
              !FileManager.default.fileExists(atPath: importStagingRoot.path),
              !FileManager.default.fileExists(atPath: assetDestination.path) else {
            throw ServiceError.importFailed(
                "Managed preparation stopped because an unjournaled destination already exists."
            )
        }
        await progress?(ImportProgress(phase: .validating))
        try Task.checkCancellation()
        try await operationJournal.begin(LibraryOperationRecord(
            id: operationID,
            kind: .prepareReferencedImage,
            imageID: request.imageID,
            sourceFilename: safeFilename,
            referencedLocationID: request.referencedLocationID,
            requestFingerprintSHA256: requestFingerprint,
            referencedImagePreparationRequest: request,
            workingPaths: [temporaryURL.path, importStagingRoot.path],
            publicationRequired: publicationRequired,
            reservedCapacityBytes: initialReservation
        ))
        try faultInjector(.requestedPersisted)
        var catalogCommitAttempted = false
        do {
            let digest = try await copyAndHash(
                input: input,
                destination: temporaryURL,
                totalBytes: request.expectedByteCount,
                deadline: deadline,
                progress: progress
            )
            guard digest == request.expectedSHA256 else {
                throw ServiceError.importFailed(
                    "The copied ISO SHA-256 no longer matches its canonical identity."
                )
            }
            try synchronizeDirectory(at: imagesDirectory)
            try faultInjector(.importCopySynchronized)
            try Task.checkCancellation()
            var exactTargets = [try LibraryOperationTarget.capturePrehashedRegularFile(
                role: .managedISO,
                originalURL: temporaryURL,
                stagedURL: destinationURL,
                byteCount: request.expectedByteCount,
                sha256: digest,
                imageLocationID: managedLocationID
            )]
            _ = try await operationJournal.setPreparedTargets(
                operationID,
                targets: exactTargets,
                reservedCapacityBytes: initialReservation,
                expectedCatalogRevision: request.expectedCatalogRevision + 1
            )
            try FileManager.default.moveItem(at: temporaryURL, to: destinationURL)
            try synchronizeMove(from: imagesDirectory, to: imagesDirectory)
            try exactTargets[0].verifyCurrentTargetMetadata(at: destinationURL)
            try faultInjector(.importISOMoved)
            _ = try await operationJournal.transition(operationID, to: .staged)
            try Self.checkCancellationAndDeadline(deadline)

            await progress?(ImportProgress(
                phase: .inspecting,
                bytesCopied: request.expectedByteCount,
                totalBytes: request.expectedByteCount
            ))
            var classification: ISOClassification
            var inspectionMessage: String?
            var mountedImage: MountedDiskImage?
            var extractedByteCount: Int64 = 0
            if options.inspectMountedContents, let mounter {
                do {
                    try mountLedger.recordProvisional(imageURL: destinationURL)
                    let mounted = try await mounter.mountReadOnly(imageURL: destinationURL)
                    mountedImage = mounted
                    try Self.checkCancellationAndDeadline(deadline)
                    do {
                        try mountLedger.recordAttached(imageURL: destinationURL, mounted: mounted)
                    } catch {
                        do {
                            try await mounter.unmount(mounted)
                            try mountLedger.clear()
                        } catch let cleanupError {
                            throw ServiceError.commandFailed(
                                executable: "disk-image mount",
                                status: -1,
                                message: "Mount ledger failed: \(error.localizedDescription). Detach failed: \(cleanupError.localizedDescription)"
                            )
                        }
                        throw error
                    }
                    classification = try await classifyISO(
                        sourceFilename: safeFilename,
                        mountedAt: mounted.mountPoint
                    )
                    try Self.checkCancellationAndDeadline(deadline)
                    classification = try await applyWindowsMediaInspection(
                        to: classification,
                        mountedAt: mounted.mountPoint,
                        sourceSHA256: digest,
                        sourceByteCount: request.expectedByteCount,
                        deadline: deadline
                    )
                    if classification.family != .unknown {
                        extractedByteCount = try await extractRequiredAssets(
                            classification.requiredRelativePaths,
                            mountedAt: mounted.mountPoint,
                            destinationRoot: assetStagingRoot,
                            reserve: options.minimumFreeSpaceReserve,
                            deadline: deadline
                        )
                        try Self.checkCancellationAndDeadline(deadline)
                    }
                } catch is CancellationError {
                    if let mountedImage {
                        if (try? await mounter.unmount(mountedImage)) != nil {
                            try? mountLedger.clear()
                        }
                    } else {
                        try? await mountLedger.cleanOrphan(awaitProvisionalAttachment: false)
                    }
                    throw CancellationError()
                } catch DaemonXPCContractError.deadlineExceeded {
                    if let mountedImage {
                        if (try? await mounter.unmount(mountedImage)) != nil {
                            try? mountLedger.clear()
                        }
                    } else {
                        try? await mountLedger.cleanOrphan(awaitProvisionalAttachment: false)
                    }
                    throw DaemonXPCContractError.deadlineExceeded
                } catch let capacityError as ImportCapacityReservationError {
                    if let mountedImage {
                        if (try? await mounter.unmount(mountedImage)) != nil {
                            try? mountLedger.clear()
                        }
                    }
                    throw ServiceError.importFailed(capacityError.message)
                } catch {
                    if mountedImage == nil {
                        try? await mountLedger.cleanOrphan(awaitProvisionalAttachment: false)
                    }
                    classification = try await classifyISO(sourceFilename: safeFilename, mountedAt: nil)
                    inspectionMessage = "Read-only ISO inspection failed: \(error.localizedDescription)"
                }
            } else {
                classification = try await classifyISO(sourceFilename: safeFilename, mountedAt: nil)
                inspectionMessage = "Read-only mount inspection was skipped."
            }

            if let mountedImage, let mounter {
                do {
                    try await mounter.unmount(mountedImage)
                    try mountLedger.clear()
                } catch {
                    inspectionMessage = [
                        inspectionMessage,
                        "The ISO could not be detached: \(error.localizedDescription)",
                    ].compactMap { $0 }.joined(separator: " ")
                }
            }

            if FileManager.default.fileExists(atPath: assetStagingRoot.path) {
                let assetTarget = try LibraryOperationTarget.capture(
                    role: .extractedAssets,
                    originalURL: assetStagingRoot,
                    stagedURL: assetDestination
                )
                exactTargets.append(assetTarget)
                let fullReservation = try capacityReservation(
                    isoBytes: request.expectedByteCount,
                    extractedBytes: extractedByteCount,
                    reserve: options.minimumFreeSpaceReserve
                )
                _ = try await operationJournal.setPreparedTargets(
                    operationID,
                    targets: exactTargets,
                    reservedCapacityBytes: fullReservation,
                    expectedCatalogRevision: request.expectedCatalogRevision + 1
                )
                guard !FileManager.default.fileExists(atPath: assetDestination.path) else {
                    throw ServiceError.importFailed("The managed extraction destination already exists.")
                }
                try FileManager.default.moveItem(at: assetStagingRoot, to: assetDestination)
                try synchronizeMove(
                    from: assetStagingRoot.deletingLastPathComponent(),
                    to: assetDestination.deletingLastPathComponent()
                )
                try assetTarget.verifyCurrentTarget(at: assetDestination)
                try faultInjector(.importAssetsMoved)
            }
            _ = try await operationJournal.transition(operationID, to: .validated, targets: exactTargets)
            try faultInjector(.validatedPersisted)
            try Task.checkCancellation()

            classification.applyImportDisplayName(request.preferredDisplayName)
            // The ISO bytes were already copied and hashed above. Read only
            // the bounded header region for a truthful GPT/MBR fact; this
            // never changes readiness or publication policy.
            classification.partitionLayout = try? ISOPartitionLayoutInspector.inspect(
                fileURL: destinationURL
            )
            if classification.family != .unknown,
               classification.recipeID == nil,
               classification.recommendation == nil {
                classification.recommendation =
                    "No validated bundled recipe and release match was recorded for this image."
            }
            var image = ManagedBootImage(
                id: request.imageID,
                originalFilename: preflight.canonicalImage.originalFilename,
                storedFilename: destinationURL.lastPathComponent,
                byteCount: request.expectedByteCount,
                sha256: digest,
                importedAt: preflight.canonicalImage.importedAt,
                classification: classification,
                state: classification.family == .unknown ? .unsupported : .actionRequired,
                statusMessage: inspectionMessage ?? classification.recommendation,
                sourceIntegrityState: .verified,
                sourceIntegrity: SourceIntegrityRecord(
                    byteCount: request.expectedByteCount,
                    sha256: digest
                ),
                extractedAssetIntegrityState: classification.requiredRelativePaths.isEmpty
                    ? .unverified
                    : .failed
            )
            if inspectionMessage == nil, classification.family != .unknown {
                let endpoint = try PXECore.HTTPServerEndpoint(
                    address: PXECore.IPv4Address("192.0.2.1"),
                    port: 8080
                )
                let validator = try await activeReadinessValidator {
                    try Self.checkCancellationAndDeadline(deadline)
                }
                let readiness = await Self.assessReadiness(
                    validator: validator,
                    image: image,
                    libraryRoot: root,
                    endpoint: endpoint,
                    requireRecordedIntegrity: false
                )
                try Self.checkCancellationAndDeadline(deadline)
                if readiness.isReady {
                    image.state = .ready
                    image.statusMessage = nil
                    image.sourceIntegrity = readiness.sourceIntegrity
                    image.sourceIntegrityState = .verified
                    image.extractedAssetIntegrity = readiness.assetIntegrity
                    image.extractedAssetIntegrityState = .verified
                } else {
                    image.state = .actionRequired
                    image.statusMessage = classification.recommendation ?? readiness.message
                    image.extractedAssetIntegrityState = .failed
                }
            }
            if var sourceIntegrity = image.sourceIntegrity {
                sourceIntegrity.verifiedAt = Self.durableMillisecondDate(
                    sourceIntegrity.verifiedAt
                )
                image.sourceIntegrity = sourceIntegrity
            }

            await progress?(ImportProgress(
                phase: .cataloging,
                bytesCopied: request.expectedByteCount,
                totalBytes: request.expectedByteCount
            ))
            try Self.checkCancellationAndDeadline(deadline)
            if publicationRequired {
                var candidateCatalog = try await catalogStore.load()
                guard candidateCatalog.revision == request.expectedCatalogRevision,
                      let index = candidateCatalog.images.firstIndex(where: { $0.id == request.imageID }) else {
                    throw ServiceError.invalidConfiguration(
                        "The image catalog changed before publication capacity was reserved."
                    )
                }
                candidateCatalog.revision += 1
                candidateCatalog.images[index] = image
                let publicationBytes = try BootScriptPublisher.worstCaseSnapshotByteCount(
                    for: candidateCatalog
                )
                try ensureAdditionalCapacity(
                    for: publicationBytes,
                    reserve: options.minimumFreeSpaceReserve,
                    purpose: "publish the immutable boot generation"
                )
                let libraryReservation = try capacityReservation(
                    isoBytes: request.expectedByteCount,
                    extractedBytes: extractedByteCount,
                    reserve: options.minimumFreeSpaceReserve
                )
                let (fullReservation, overflow) = libraryReservation.addingReportingOverflow(
                    publicationBytes
                )
                guard !overflow else {
                    throw ServiceError.importFailed(
                        "The preparation and publication capacity exceeds the supported range."
                    )
                }
                _ = try await operationJournal.updateCapacityReservation(
                    operationID,
                    reservedCapacityBytes: fullReservation
                )
            }

            catalogCommitAttempted = true
            let commit = try await catalogStore.commitReferencedImagePreparation(
                ReferencedImagePreparationCatalogMutation(
                    request: request,
                    expectedBookmarkSHA256: bookmarkSHA256,
                    preparedImage: image,
                    managedLocationID: managedLocationID,
                    managedCopyCreatedAt: Date()
                ),
                deadline: deadline,
                precommitValidation: {
                    try Task.checkCancellation()
                    try ReadOnlyISODescriptorVerifier.revalidateSourceObservation(
                        descriptor: descriptor,
                        source: preflight.source,
                        observation: preflight.observation,
                        fileBookmarkData: bookmarkData,
                        expectedSeal: authoritySeal
                    )
                }
            )
            try faultInjector(.catalogSaved)
            cachedCatalog = commit.catalog
            let result = try Self.referencedImagePreparationResult(
                operationID: operationID,
                request: request,
                managedLocationID: managedLocationID,
                image: image,
                catalogRevision: commit.catalog.revision,
                profileID: commit.profileID
            )
            _ = try await operationJournal.transition(
                operationID,
                to: .catalogCommitted,
                catalogRevision: commit.catalog.revision,
                referencedImagePreparationResult: result
            )
            try faultInjector(.catalogCommittedPersisted)
            _ = try await operationJournal.transition(operationID, to: .publicationPending)
            try faultInjector(.publicationPendingPersisted)
            if !publicationRequired {
                _ = try await operationJournal.transition(
                    operationID,
                    to: .published,
                    message: "No retained boot generation required publication."
                )
                let cleanup = try await operationJournal.transition(
                    operationID,
                    to: .cleanupPending,
                    message: "Preparation working-path cleanup was durably staged."
                )
                try faultInjector(.cleanupPendingPersisted)
                try removeImportWorkingPaths(cleanup)
                try faultInjector(.cleanupCompleted)
                _ = try await operationJournal.transition(operationID, to: .complete)
            }
            await progress?(ImportProgress(
                phase: .complete,
                bytesCopied: request.expectedByteCount,
                totalBytes: request.expectedByteCount
            ))
            return result
        } catch {
            if catalogCommitAttempted {
                let authoritativeCatalog: ImageCatalog
                do {
                    authoritativeCatalog = try await catalogStore.load()
                } catch let reloadError {
                    _ = try? await operationJournal.noteRetry(
                        operationID,
                        message: "Preparation commit outcome is unknown; cleanup is fail-stopped: \(reloadError.localizedDescription)"
                    )
                    throw ServiceError.importFailed(
                        "The catalog commit outcome could not be established. Preparation cleanup is paused for startup reconciliation."
                    )
                }
                let record = try requireOperationRecord(
                    operationID,
                    await operationJournal.record(operationID)
                )
                if try await queryOperationCommitVisibility(record, in: authoritativeCatalog),
                   let authoritativeImage = authoritativeCatalog.images.first(where: {
                       $0.id == request.imageID
                   }) {
                    let metadata = try await catalogStore.catalogMetadataSnapshot()
                    let profileID = metadata.profiles
                        .first(where: { $0.imageID == request.imageID })?.id
                    let result: PXECore.ReferencedImagePreparationResult
                    if let recorded = record.referencedImagePreparationResult {
                        result = recorded
                    } else {
                        result = try Self.referencedImagePreparationResult(
                            operationID: operationID,
                            request: request,
                            managedLocationID: managedLocationID,
                            image: authoritativeImage,
                            catalogRevision: request.expectedCatalogRevision + 1,
                            profileID: profileID
                        )
                    }
                    cachedCatalog = authoritativeCatalog
                    do {
                        _ = try await ensurePostCommitJournalState(
                            operationID: operationID,
                            catalogRevision: request.expectedCatalogRevision + 1,
                            error: error,
                            referencedImagePreparationResult: result
                        )
                    } catch let journalError {
                        _ = try? await operationJournal.noteRetry(
                            operationID,
                            message: "Preparation is committed; journal reconciliation remains pending: \(journalError.localizedDescription)"
                        )
                    }
                    await progress?(ImportProgress(
                        phase: .complete,
                        bytesCopied: request.expectedByteCount,
                        totalBytes: request.expectedByteCount
                    ))
                    return result
                }
            }
            do {
                var record = try requireOperationRecord(
                    operationID,
                    await operationJournal.record(operationID)
                )
                if record.stage != .cleanupPending {
                    record = try await operationJournal.transition(
                        operationID,
                        to: .cleanupPending,
                        message: "Preparation cleanup was durably staged before rollback."
                    )
                    try faultInjector(.cleanupPendingPersisted)
                }
                try removeImportedTargets(record.targets)
                try removeImportWorkingPaths(record)
                try faultInjector(.cleanupCompleted)
                if error is CancellationError {
                    _ = try await operationJournal.recordCancellation(operationID)
                } else {
                    _ = try await operationJournal.recordFailure(
                        operationID,
                        message: error.localizedDescription
                    )
                }
            } catch let cleanupError {
                _ = try? await operationJournal.noteRetry(
                    operationID,
                    message: "Preparation failed and cleanup remains pending: \(cleanupError.localizedDescription)"
                )
            }
            throw error
        }
    }

    /// Verifies an admitted referenced source in place. No catalog row is
    /// promoted, no `Library/Images` file is created, and no source path is
    /// accepted. The descriptor, bookmark identity, observation, digest, and
    /// short-lived lease are all checked before returning a reference-only
    /// receipt. Disposable publication bytes are created separately by
    /// `prepareReferencedPublicationSource` when a serving session requires
    /// them.
    public func prepareReferencedImageInPlace(
        fromReadOnlyFileHandle input: FileHandle,
        request: PXECore.ReferencedImagePreparationRequest,
        operationID: UUID,
        progress: ProgressHandler? = nil
    ) async throws -> PXECore.ReferencedImagePreparationResult {
        try request.validateForCurrentMutation()
        try await reconcileLocalOperationsIfNeeded()
        try await requireNoPendingOperation()

        let preflight = try await catalogStore.referencedImagePreparationPreflight(request)
        guard preflight.catalogRevision == request.expectedCatalogRevision,
              let bookmarkData = preflight.referencedLocation.bookmarkData,
              let bookmarkSHA256 = preflight.referencedLocation.bookmarkSHA256,
              let lease = request.sourceLease else {
            throw ServiceError.invalidConfiguration(
                "The referenced source authority changed before the reference-in-place session began. Refresh and try again."
            )
        }
        try lease.validate()
        guard lease.sourceID == request.sourceID,
              lease.sourceRevision == request.expectedSourceRevision,
              lease.observationID == request.observationID,
              lease.observationFingerprintSHA256 == request.observationFingerprintSHA256,
              lease.bookmarkSHA256 == bookmarkSHA256,
              lease.contentSHA256 == nil || lease.contentSHA256 == request.expectedSHA256,
              lease.verifiedByteCount == request.expectedByteCount else {
            throw ServiceError.invalidConfiguration(
                "The reference-in-place lease is not bound to the current source authority."
            )
        }

        let descriptor = input.fileDescriptor
        guard descriptor >= 0,
              fcntl(descriptor, F_GETFL) & O_ACCMODE == O_RDONLY else {
            throw ServiceError.invalidConfiguration(
                "The referenced source must be opened through a read-only file descriptor."
            )
        }
        let authoritySeal = try ReadOnlyISODescriptorVerifier.verifySourceObservationAuthority(
            descriptor: descriptor,
            source: preflight.source,
            observation: preflight.observation,
            fileBookmarkData: bookmarkData,
            label: "reference-in-place source"
        )
        guard authoritySeal.byteCount == request.expectedByteCount else {
            throw ServiceError.invalidConfiguration(
                "The referenced source no longer matches its admitted content identity."
            )
        }
        let verification = try await ReadOnlyISODescriptorVerifier.verify(
            descriptor: descriptor,
            expectedByteCount: request.expectedByteCount,
            expectedSHA256: request.expectedSHA256,
            label: "reference-in-place source"
        )
        guard verification.byteCount == request.expectedByteCount else {
            throw ServiceError.invalidConfiguration(
                "The referenced source no longer matches its admitted byte count."
            )
        }
        try ReadOnlyISODescriptorVerifier.revalidateSourceObservation(
            descriptor: descriptor,
            source: preflight.source,
            observation: preflight.observation,
            fileBookmarkData: bookmarkData,
            expectedSeal: authoritySeal
        )

        let status: PXECore.BootImageStatus = switch preflight.canonicalImage.state {
        case .importing: .importing
        case .ready: .ready
        case .actionRequired: .actionRequired
        case .unsupported: .unsupported
        case .failed: .failed
        }
        let result = PXECore.ReferencedImagePreparationResult(
            commandID: operationID,
            imageID: request.imageID,
            referencedLocationID: request.referencedLocationID,
            managedLocationID: PXECore.ReferencedImagePreparationResult.referenceOnlyManagedLocationID,
            sourceID: request.sourceID,
            observationID: request.observationID,
            sourceRevision: request.expectedSourceRevision,
            observationFingerprintSHA256: request.observationFingerprintSHA256,
            contentSHA256: request.expectedSHA256,
            verifiedByteCount: request.expectedByteCount,
            storedFilename: "",
            catalogRevision: preflight.catalogRevision,
            status: status,
            profileID: nil,
            storageMode: .referenceInPlace
        )
        try result.validate(commandID: operationID, for: request)
        await progress?(ImportProgress(
            phase: .complete,
            bytesCopied: request.expectedByteCount,
            totalBytes: request.expectedByteCount
        ))
        return result
    }

    private nonisolated static func verifyReferencedDescriptor(
        _ input: FileHandle,
        bookmarkData: Data,
        matches image: CanonicalImageContentIdentity
    ) async throws {
        _ = try await ReadOnlyISODescriptorVerifier.verifySecurityScopedFileBookmark(
            descriptor: input.fileDescriptor,
            bookmarkData: bookmarkData,
            expectedByteCount: image.byteCount,
            expectedSHA256: image.sha256,
            label: "referenced ISO",
            bookmarkLabel: "referenced ISO",
            staleRecoveryInstruction: "Choose the ISO again."
        )
    }

    /// A catalog digest alone cannot show that a managed copy still exists.
    /// Keep the verified download if the primary file or its identity changed.
    func requireDownloadDuplicate(_ image: ManagedBootImage) async throws {
        let unavailable = ServiceError.importFailed(
            "The matching ISO could not be verified in Image Library. Review its managed copy before retrying."
        )
        guard !catalogMutationInProgress, let digest = image.sha256,
              image.sourceIntegrityState != .failed, let filename = image.storedFilename,
              let path = try? ManagedRelativePath(filename, allowHiddenComponents: true),
              path.components.count == 1 else { throw unavailable }
        let url = imagesDirectory.appendingPathComponent(filename)
        do {
            try validateManagedRemovalTarget(url, root: imagesDirectory, expectedType: S_IFREG)
            let seal = try await verifyManagedPrimaryCandidate(
                filename,
                matches: CanonicalImageContentIdentity(id: image.id, byteCount: image.byteCount, sha256: digest)
            )
            let current = try await catalogStore.load()
            try Task.checkCancellation()
            guard !catalogMutationInProgress,
                  seal.linkCount == 1, seal.mode & 0o022 == 0,
                  seal.ownerUserID == expectedOwnerUID || seal.ownerUserID == alternateOwnerUID,
                  let retained = current.images.first(where: { $0.id == image.id }),
                  retained.storedFilename == filename, retained.byteCount == image.byteCount,
                  retained.sha256 == digest, retained.sourceIntegrityState != .failed else { throw unavailable }
            try verifyRetainedManagedPrimary(.init(id: image.id, storedFilename: filename, seal: seal))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw unavailable
        }
    }

    private func verifyManagedPrimaryCandidate(
        _ storedFilename: String,
        matches image: CanonicalImageContentIdentity
    ) async throws -> DescriptorSeal {
        let candidateURL = imagesDirectory.appendingPathComponent(storedFilename)
        let descriptor = open(candidateURL.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else {
            throw ServiceError.invalidConfiguration(
                "The selected managed copy is missing or cannot be opened safely."
            )
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        let seal = try await Self.verifyCanonicalDescriptor(
            handle,
            matches: image,
            label: "managed primary copy"
        )
        var pathMetadata = stat()
        guard lstat(candidateURL.path, &pathMetadata) == 0,
              pathMetadata.st_mode & S_IFMT == S_IFREG,
              Self.descriptorSeal(pathMetadata) == seal else {
            throw ServiceError.invalidConfiguration(
                "The selected managed copy changed before it could become primary."
            )
        }
        return seal
    }

    private func verifyRetainedManagedPrimary(
        _ retained: RetainedManagedPrimarySnapshot
    ) throws {
        let candidateURL = imagesDirectory
            .appendingPathComponent(retained.storedFilename)
            .standardizedFileURL
        try validateManagedRemovalTarget(candidateURL, root: imagesDirectory, expectedType: S_IFREG)
        let descriptor = open(candidateURL.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else {
            throw ServiceError.invalidConfiguration(
                "The retained managed primary disappeared after removal preflight."
            )
        }
        defer { close(descriptor) }
        let descriptorIdentity = try Self.descriptorSeal(
            descriptor,
            failureMessage: "The retained managed primary is no longer a regular file."
        )
        var pathMetadata = stat()
        guard descriptorIdentity == retained.seal,
              lstat(candidateURL.path, &pathMetadata) == 0,
              pathMetadata.st_mode & S_IFMT == S_IFREG,
              Self.descriptorSeal(pathMetadata) == retained.seal else {
            throw ServiceError.invalidConfiguration(
                "The retained managed primary changed after removal preflight; run it again."
            )
        }
    }

    private nonisolated static func verifyCanonicalDescriptor(
        _ input: FileHandle,
        matches image: CanonicalImageContentIdentity,
        label: String
    ) async throws -> DescriptorSeal {
        try await ReadOnlyISODescriptorVerifier.verify(
            descriptor: input.fileDescriptor,
            expectedByteCount: image.byteCount,
            expectedSHA256: image.sha256,
            label: label
        ).seal
    }

    private nonisolated static func descriptorSeal(
        _ descriptor: Int32,
        failureMessage: String
    ) throws -> DescriptorSeal {
        try ReadOnlyISODescriptorVerifier.seal(
            descriptor: descriptor,
            failureMessage: failureMessage
        )
    }

    private nonisolated static func descriptorSeal(_ metadata: stat) -> DescriptorSeal {
        ReadOnlyISODescriptorVerifier.seal(metadata: metadata)
    }

    func prepareLibrarySourceObservationReconciliation(
        fromReadOnlyFileHandle input: FileHandle,
        request: PXECore.LibrarySourceObservationReconciliationRequest,
        commandID: UUID
    ) async throws -> LibrarySourceObservationReconciliationPreparation {
        try request.validate()
        let preflight = try await catalogStore
            .librarySourceObservationReconciliationPreflight(request, commandID: commandID)
        guard case .verify(
            let source,
            let observation,
            let observationFingerprintSHA256
        ) = preflight else {
            guard case .replay(let replay) = preflight else {
                throw ServiceError.catalogCorrupt(
                    "The source-observation reconciliation preflight is invalid."
                )
            }
            return .replay(replay)
        }
        if let sourceLease = request.sourceLease {
            try sourceLease.validateBinding(
                sourceID: source.id,
                sourceRevision: source.revision,
                observationID: observation.id,
                bookmarkSHA256: request.bookmarkSHA256,
                observationFingerprintSHA256: observationFingerprintSHA256,
                byteCount: observation.byteCount,
                contentSHA256: observation.identity?.contentSHA256
            )
        }
        if request.preferMetadataVerification,
           request.admissionEvidence?.contentSHA256 == nil {
            // Folder-source fast path: attach the reference from the folder
            // metadata (authority seal + byte count). The full content hash
            // upgrades the observation later; nothing here hashes the ISO.
            let metadataVerification = try ReadOnlyISODescriptorVerifier
                .verifySourceObservationMetadata(
                    descriptor: input.fileDescriptor,
                    source: source,
                    observation: observation,
                    fileBookmarkData: request.bookmarkData,
                    label: "source-observed ISO"
                )
            let classification = try await classifyISO(
                sourceFilename: observation.filename,
                mountedAt: nil
            )
            return .verified(VerifiedLibrarySourceObservation(
                request: request,
                source: source,
                observation: observation,
                authoritySeal: metadataVerification.seal,
                observationFingerprintSHA256: observationFingerprintSHA256,
                contentSHA256: nil,
                verifiedByteCount: metadataVerification.byteCount,
                verifiedAt: Self.durableMillisecondDate(Date()),
                classification: classification
            ))
        }
        let verification = try await ReadOnlyISODescriptorVerifier.verifySourceObservation(
            descriptor: input.fileDescriptor,
            source: source,
            observation: observation,
            fileBookmarkData: request.bookmarkData,
            expectedSHA256: request.admissionEvidence?.contentSHA256,
            label: "source-observed ISO"
        )
        let classification = try await classifySourceObservationWithMountedEvidence(
            bookmarkData: request.bookmarkData,
            sourceFilename: observation.filename,
            expectedSeal: verification.seal,
            auditAttemptID: commandID,
            auditSubject: .sourceObservation(
                sourceID: source.id,
                observationID: observation.id
            )
        )
        return .verified(VerifiedLibrarySourceObservation(
            request: request,
            source: source,
            observation: observation,
            authoritySeal: verification.seal,
            observationFingerprintSHA256: observationFingerprintSHA256,
            contentSHA256: verification.sha256,
            verifiedByteCount: verification.byteCount,
            verifiedAt: Self.durableMillisecondDate(Date()),
            classification: classification
        ))
    }

    func commitLibrarySourceObservationReconciliation(
        _ verification: VerifiedLibrarySourceObservation,
        revalidatingReadOnlyFileHandle input: FileHandle,
        commandID: UUID,
        deadline: Date
    ) async throws -> LibrarySourceObservationReconciliationReplay {
        guard !catalogMutationInProgress else {
            throw ServiceError.busy(retryAfterMilliseconds: 500)
        }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }

        let descriptor = input.fileDescriptor
        let result = try await catalogStore.commitLibrarySourceObservationReconciliation(
            verification.request,
            commandID: commandID,
            observationFingerprintSHA256: verification.observationFingerprintSHA256,
            contentSHA256: verification.contentSHA256,
            verifiedByteCount: verification.verifiedByteCount,
            verifiedAt: verification.verifiedAt,
            classification: verification.classification,
            deadline: deadline,
            precommitValidation: {
                try ReadOnlyISODescriptorVerifier.revalidateSourceObservation(
                    descriptor: descriptor,
                    source: verification.source,
                    observation: verification.observation,
                    fileBookmarkData: verification.request.bookmarkData,
                    expectedSeal: verification.authoritySeal
                )
            }
        )
        if result.result.disposition == .admittedReferenced
            || result.result.disposition == .upgradedVerification {
            // Admission or in-place verification upgrade adds or mutates a
            // canonical image outside the legacy whole-catalog save path.
            // Force the next snapshot to rebuild the projection.
            cachedCatalog = nil
        } else {
            cachedCatalog?.revision = result.result.catalogRevision
        }
        return result
    }

    public func librarySources() async throws -> [PXECore.LibrarySource] {
        try await catalogStore.listLibrarySources()
    }

    public func discoveredLibraryImages(
        sourceID: UUID? = nil,
        limit: Int = 512
    ) async throws -> [PXECore.DiscoveredLibraryImage] {
        try await catalogStore.listDiscoveredLibraryImages(sourceID: sourceID, limit: limit)
    }

    public func folderCheckpoint(sourceID: UUID) async throws -> PXECore.FolderReconciliationCheckpoint? {
        try await catalogStore.sourceReconciliationCheckpoint(sourceID: sourceID)
    }

    public func folderRunningGeneration(sourceID: UUID) async throws -> PXECore.FolderScanGeneration? {
        try await catalogStore.runningSourceGeneration(sourceID: sourceID)
    }

    public func folderGeneration(id: UUID) async throws -> PXECore.FolderScanGeneration? {
        try await catalogStore.sourceGeneration(id)
    }

    public func folderObservationPage(sourceID: UUID, revision: UInt64, cursor: PXECore.FolderObservationPageCursor?,
                                      query: String, limit: Int) async throws -> PXECore.FolderObservationPage {
        try await catalogStore.sourceObservationPage(sourceID: sourceID, expectedSourceRevision: revision,
                                                     cursor: cursor, query: query, limit: limit)
    }

    public func beginFolderGeneration(_ generation: PXECore.FolderScanGeneration, oneTime: Bool) async throws -> PXECore.FolderScanGeneration {
        guard !catalogMutationInProgress else { throw ServiceError.busy(retryAfterMilliseconds: 500) }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }
        return try await catalogStore.beginSourceGeneration(generation, permitOneTimeAuthorization: oneTime)
    }

    public func appendFolderPage(_ page: PXECore.FolderScanPage) async throws -> PXECore.FolderScanGeneration {
        guard !catalogMutationInProgress else { throw ServiceError.busy(retryAfterMilliseconds: 500) }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }
        return try await catalogStore.appendSourcePage(page)
    }

    /// The database is authoritative. Large generations use bounded database
    /// pages and their durable receipt instead of materializing the legacy
    /// 2,048-image JSON cache. Existing cache files retain their old revision and
    /// remain disposable metadata; source media is never a cleanup target.
    public func finishFolderGeneration(_ id: UUID, authority: PXECore.FolderSourceAuthority,
                                       at: Date) async throws -> (receipt: PXECore.FolderScanCompletionReceipt, didCommit: Bool) {
        guard !catalogMutationInProgress else { throw ServiceError.busy(retryAfterMilliseconds: 500) }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }
        let wasRunning = try await catalogStore.runningSourceGeneration(sourceID: authority.sourceID)?.id == id
        let receipt = try await catalogStore.finishSourceGeneration(id, currentAuthority: authority, completedAt: at)
        if wasRunning { cachedCatalog = nil }
        return (receipt, wasRunning)
    }

    public func abortFolderGeneration(_ id: UUID, reason: PXECore.FolderScanTerminalReason) async throws {
        guard !catalogMutationInProgress else { throw ServiceError.busy(retryAfterMilliseconds: 500) }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }
        try await catalogStore.abortSourceGeneration(id, reason: reason)
    }

    public func upsertLibrarySource(_ source: PXECore.LibrarySource) async throws {
        guard !catalogMutationInProgress else {
            throw ServiceError.busy(retryAfterMilliseconds: 500)
        }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }
        try await catalogStore.upsertLibrarySource(source)
        cachedCatalog = nil
    }

    @discardableResult
    public func removeLibrarySource(id: UUID, expectedRevision: UInt64) async throws -> Bool {
        guard !catalogMutationInProgress else {
            throw ServiceError.busy(retryAfterMilliseconds: 500)
        }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }
        let removed = try await catalogStore.removeLibrarySource(id: id, expectedRevision: expectedRevision)
        cachedCatalog = nil
        return removed
    }

    public func commitLibrarySourceScan(_ result: PXECore.LibrarySourceScanResult) async throws {
        guard !catalogMutationInProgress else {
            throw ServiceError.busy(retryAfterMilliseconds: 500)
        }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }
        try await catalogStore.commitLibrarySourceScan(result)
        if result.outcome == .completed {
            try materializeLibrarySourceDerivedCache(result)
        }
        cachedCatalog = nil
    }

    /// Writes only rebuildable metadata under the helper-owned SourceCache
    /// root. It never opens, copies, or mutates the user-selected source.
    public func materializeLibrarySourceDerivedCache(
        _ result: PXECore.LibrarySourceScanResult,
        generatedAt: Date = Date()
    ) throws {
        try result.validateForPersistence()
        guard result.outcome == .completed else { return }
        let sourceRoot = sourceCacheDirectory
            .appendingPathComponent(result.sourceID.uuidString, isDirectory: true)
            .standardizedFileURL
        guard sourceRoot.deletingLastPathComponent() == sourceCacheDirectory.standardizedFileURL else {
            throw ServiceError.unsafePath("The derived-cache source namespace escaped its managed root.")
        }
        try Self.createOrValidateManagedDirectory(sourceRoot, expectedOwner: expectedOwnerUID, alternateOwner: alternateOwnerUID)
        let manifest = LibrarySourceDerivedCacheManifest(
            version: LibrarySourceDerivedCacheManifest.currentVersion,
            sourceID: result.sourceID,
            sourceRevision: result.expectedSourceRevision,
            generatedAt: generatedAt,
            images: result.images
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(manifest)
        let temporary = sourceRoot.appendingPathComponent(".manifest-\(UUID().uuidString).tmp")
        let destination = sourceRoot.appendingPathComponent("manifest.json")
        try data.write(to: temporary, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
        if FileManager.default.fileExists(atPath: destination.path) {
            var info = stat()
            guard lstat(destination.path, &info) == 0,
                  info.st_mode & S_IFMT == S_IFREG,
                  info.st_uid == geteuid(),
                  info.st_mode & mode_t(0o022) == 0 else {
                try? FileManager.default.removeItem(at: temporary)
                throw ServiceError.unsafePath("The derived-cache manifest changed type or ownership.")
            }
            try FileManager.default.removeItem(at: destination)
        }
        do {
            try FileManager.default.moveItem(at: temporary, to: destination)
            try synchronizeDirectory(at: sourceRoot)
            try synchronizeDirectory(at: sourceCacheDirectory)
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }

    public func pruneLibrarySourceDerivedCache(
        _ request: PXECore.LibrarySourceDerivedCachePruneRequest,
        commandID: UUID
    ) async throws -> PXECore.LibrarySourceDerivedCachePruneResult {
        try request.validate()
        let onDemandPrune = try await onDemandMediaCache.prune(sourceID: request.sourceID)
        let sourceRoot = sourceCacheDirectory
            .appendingPathComponent(request.sourceID.uuidString, isDirectory: true)
            .standardizedFileURL
        guard sourceRoot.deletingLastPathComponent() == sourceCacheDirectory.standardizedFileURL else {
            throw ServiceError.unsafePath("The derived-cache source namespace escaped its managed root.")
        }
        guard FileManager.default.fileExists(atPath: sourceRoot.path) else {
            return .init(
                commandID: commandID,
                sourceID: request.sourceID,
                expectedSourceRevision: request.expectedSourceRevision,
                prunedFileCount: onDemandPrune.removedEntryCount,
                prunedByteCount: onDemandPrune.removedByteCount,
                cacheWasPresent: onDemandPrune.removedEntryCount > 0
            )
        }
        try Self.validateExistingManagedDirectory(sourceRoot)
        var fileCount = 0
        var byteCount: Int64 = 0
        let enumerator = FileManager.default.enumerator(
            at: sourceRoot,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: []
        )
        while let item = enumerator?.nextObject() as? URL {
            var info = stat()
            guard lstat(item.path, &info) == 0,
                  info.st_uid == geteuid(),
                  info.st_mode & mode_t(0o022) == 0 else {
                throw ServiceError.unsafePath("A derived-cache entry changed ownership, mode, or type.")
            }
            switch info.st_mode & S_IFMT {
            case S_IFREG:
                fileCount += 1
                byteCount += Int64(info.st_size)
            case S_IFDIR:
                break
            default:
                throw ServiceError.unsafePath("A derived-cache entry is not a regular file or directory.")
            }
        }
        try FileManager.default.removeItem(at: sourceRoot)
        try synchronizeDirectory(at: sourceCacheDirectory)
        return .init(
            commandID: commandID,
            sourceID: request.sourceID,
            expectedSourceRevision: request.expectedSourceRevision,
            prunedFileCount: fileCount + onDemandPrune.removedEntryCount,
            prunedByteCount: byteCount + onDemandPrune.removedByteCount,
            cacheWasPresent: true
        )
    }

    /// Reserves and commits only helper-owned derived bytes. The caller must
    /// supply a descriptor-bound lease; this API never accepts a source path.
    public func reserveSourceDerivedMedia(
        key: OnDemandMediaCacheKey,
        lease: PXECore.LibrarySourceLease,
        byteCount: Int64
    ) async throws -> OnDemandMediaCacheReservation {
        try await onDemandMediaCache.reserve(key: key, lease: lease, byteCount: byteCount)
    }

    @discardableResult
    public func commitSourceDerivedMedia(
        _ reservation: OnDemandMediaCacheReservation,
        data: Data,
        lease: PXECore.LibrarySourceLease
    ) async throws -> OnDemandMediaCacheEntry {
        try await onDemandMediaCache.commit(reservation, data: data, lease: lease)
    }

    /// Opens no user path and performs no catalog mutation. It revalidates the
    /// persisted source/observation/bookmark authority against the supplied
    /// descriptor, then streams the exact source into the helper-owned,
    /// disposable publication cache. This is the reference-in-place session
    /// lane; callers must release or revoke the lease after publication.
    public func prepareReferencedPublicationSource(
        fromReadOnlyFileHandle input: FileHandle,
        request: PXECore.ReferencedImagePreparationRequest
    ) async throws -> URL {
        try request.validateForCurrentMutation()
        guard let lease = request.sourceLease else {
            throw ServiceError.invalidConfiguration(
                "A referenced publication session requires a source lease."
            )
        }
        try lease.validate()
        let preflight = try await catalogStore.referencedImagePreparationPreflight(request)
        guard let bookmarkData = preflight.referencedLocation.bookmarkData,
              let bookmarkSHA256 = preflight.referencedLocation.bookmarkSHA256,
              lease.sourceID == request.sourceID,
              lease.sourceRevision == request.expectedSourceRevision,
              lease.observationID == request.observationID,
              lease.observationFingerprintSHA256 == request.observationFingerprintSHA256,
              lease.bookmarkSHA256 == bookmarkSHA256,
              lease.contentSHA256 == nil || lease.contentSHA256 == request.expectedSHA256,
              lease.verifiedByteCount == request.expectedByteCount else {
            throw ServiceError.invalidConfiguration(
                "The referenced publication lease is not bound to the current source authority."
            )
        }
        let descriptor = input.fileDescriptor
        guard descriptor >= 0,
              fcntl(descriptor, F_GETFL) & O_ACCMODE == O_RDONLY else {
            throw ServiceError.invalidConfiguration(
                "The referenced publication source must use a read-only file handle."
            )
        }
        let authoritySeal = try ReadOnlyISODescriptorVerifier.verifySourceObservationAuthority(
            descriptor: descriptor,
            source: preflight.source,
            observation: preflight.observation,
            fileBookmarkData: bookmarkData,
            label: "referenced publication source"
        )
        guard authoritySeal.byteCount == request.expectedByteCount else {
            throw ServiceError.invalidConfiguration(
                "The referenced publication source size no longer matches its lease."
            )
        }
        guard let expectedSHA256 = request.expectedSHA256 else {
            throw ServiceError.invalidConfiguration(
                "A pending-verification image cannot be published to the boot menu."
            )
        }
        let key = try OnDemandMediaCacheKey(
            sourceID: lease.sourceID,
            generation: lease.generation,
            relativePath: "publication/\(request.imageID.uuidString.lowercased()).iso",
            contentSHA256: expectedSHA256
        )
        let materialization = try await onDemandMediaCache.materialize(
            key: key,
            sourceFile: input,
            lease: lease,
            byteCount: request.expectedByteCount
        )
        do {
            try ReadOnlyISODescriptorVerifier.revalidateSourceObservation(
                descriptor: descriptor,
                source: preflight.source,
                observation: preflight.observation,
                fileBookmarkData: bookmarkData,
                expectedSeal: authoritySeal
            )
        } catch {
            try? await onDemandMediaCache.revoke(leaseID: lease.leaseID)
            throw error
        }
        return sourceCacheDirectory
            .appendingPathComponent("OnDemand", isDirectory: true)
            .appendingPathComponent(materialization.entry.fileName)
    }

    /// Reopens one exact attached source from helper-held bookmark authority
    /// after a client selects its opaque catalogue capability. Cached bytes do
    /// not bypass this source check: missing, stale, changed, or detached media
    /// always fails before a cache entry can be reused.
    public func prepareAttachedPublicationSource(
        imageID: UUID,
        sourceID: UUID,
        observationID: UUID,
        expectedSourceRevision: UInt64,
        expectedContentSHA256: String,
        expectedByteCount: Int64,
        sessionID: UUID
    ) async throws -> PreparedAttachedPublicationSource {
        guard imageID != PXECoreContractIdentifiers.zeroUUID,
              sourceID != PXECoreContractIdentifiers.zeroUUID,
              observationID != PXECoreContractIdentifiers.zeroUUID,
              sessionID != PXECoreContractIdentifiers.zeroUUID,
              expectedContentSHA256.count == 64,
              expectedContentSHA256.allSatisfy({
                  ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "f")
              }),
              expectedByteCount > 0 else {
            throw ServiceError.invalidConfiguration(
                "The selected attached-source identity is invalid."
            )
        }
        let key = try OnDemandMediaCacheKey(
            sourceID: sourceID,
            generation: expectedSourceRevision,
            relativePath: "publication/\(imageID.uuidString.lowercased()).iso",
            contentSHA256: expectedContentSHA256
        )
        if let cached = try await onDemandMediaCache.retainIfPresent(
            key: key,
            byteCount: expectedByteCount,
            sessionID: sessionID
        ) {
            return PreparedAttachedPublicationSource(
                fileURL: cached.fileURL,
                cacheKey: key,
                sourceLease: nil,
                cacheRetention: cached.retention,
                reusedExactIdentity: true
            )
        }

        // Shared physical capacity is admitted before resolving a bookmark or
        // opening any cold source descriptor.
        let storageAdmission = try await onDemandMediaCache.preflightMaterialization(
            key: key,
            byteCount: expectedByteCount
        )
        var storageAdmissionConsumed = false
        defer {
            if !storageAdmissionConsumed {
                onDemandMediaCache.cancelStorageAdmission(storageAdmission)
            }
        }
        let catalog = try await catalogStore.load()
        guard let image = catalog.images.first(where: { $0.id == imageID }),
              image.state == .ready,
              image.sha256 == expectedContentSHA256,
              image.byteCount == expectedByteCount else {
            throw ServiceError.invalidConfiguration(
                "The selected attached image is no longer Ready and verified."
            )
        }
        let sources = try await catalogStore.listLibrarySources()
        guard let source = sources.first(where: { $0.id == sourceID }),
              source.revision == expectedSourceRevision,
              source.isEnabled,
              !source.isAccessReleased,
              source.availability == .available else {
            throw ServiceError.invalidConfiguration(
                "The selected source folder is unavailable or changed."
            )
        }
        let observations = try await catalogStore.listDiscoveredLibraryImages(
            sourceID: sourceID,
            limit: PXECore.LibrarySourceScanResult.maximumImages
        )
        guard let observation = observations.first(where: { $0.id == observationID }),
              observation.availability == .available,
              let identity = observation.identity,
              identity.state == .attached,
              identity.canonicalImageID == imageID,
              identity.contentSHA256 == expectedContentSHA256,
              identity.verifiedByteCount == expectedByteCount,
              observation.byteCount == expectedByteCount,
              let locationID = identity.imageLocationID else {
            throw ServiceError.invalidConfiguration(
                "The selected source observation is no longer attached to the verified image."
            )
        }
        let locations = try await catalogStore.listImageLocations(for: imageID)
        guard let location = locations.locations.first(where: { $0.id == locationID }),
              location.ownership == .referenced,
              location.availability == .available,
              let bookmarkData = location.bookmarkData,
              let bookmarkSHA256 = location.bookmarkSHA256 else {
            throw ServiceError.invalidConfiguration(
                "The selected image no longer has an available referenced location."
            )
        }

        var bookmarkIsStale = false
        let fileURL: URL
        do {
            fileURL = try URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withSecurityScope, .withoutUI],
                relativeTo: nil,
                bookmarkDataIsStale: &bookmarkIsStale
            )
        } catch {
            throw ServiceError.invalidConfiguration(
                "The selected source ISO bookmark no longer resolves safely."
            )
        }
        guard !bookmarkIsStale, fileURL.startAccessingSecurityScopedResource() else {
            throw ServiceError.invalidConfiguration(
                "The selected source ISO bookmark is stale or no longer grants access."
            )
        }
        defer { fileURL.stopAccessingSecurityScopedResource() }
        let descriptor = open(fileURL.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            throw ServiceError.invalidConfiguration(
                "The selected source ISO is missing or cannot be opened read-only."
            )
        }
        let sourceFile = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? sourceFile.close() }
        let authoritySeal = try ReadOnlyISODescriptorVerifier.verifySourceObservationAuthority(
            descriptor: descriptor,
            source: source,
            observation: observation,
            fileBookmarkData: bookmarkData,
            label: "on-demand attached publication source"
        )
        guard authoritySeal.byteCount == expectedByteCount else {
            throw ServiceError.invalidConfiguration(
                "The selected source ISO changed size after catalogue publication."
            )
        }
        let lease = try PXECore.LibrarySourceLease.issue(
            source: source,
            observation: observation,
            bookmarkSHA256: bookmarkSHA256,
            sessionID: sessionID,
            generation: source.revision,
            lifetime: PXECore.LibrarySourceLease.maximumLifetime
        )
        do {
            let materialization = try await onDemandMediaCache.materialize(
                key: key,
                sourceFile: sourceFile,
                lease: lease,
                byteCount: expectedByteCount,
                storageAdmission: storageAdmission
            )
            storageAdmissionConsumed = true
            try ReadOnlyISODescriptorVerifier.revalidateSourceObservation(
                descriptor: descriptor,
                source: source,
                observation: observation,
                fileBookmarkData: bookmarkData,
                expectedSeal: authoritySeal,
                label: "on-demand attached publication source"
            )
            guard let cached = try await onDemandMediaCache.retainIfPresent(
                key: key,
                byteCount: expectedByteCount,
                sessionID: sessionID
            ) else {
                throw ServiceError.invalidConfiguration(
                    "The committed on-demand cache entry disappeared before retention."
                )
            }
            return PreparedAttachedPublicationSource(
                fileURL: cached.fileURL,
                cacheKey: key,
                sourceLease: lease,
                cacheRetention: cached.retention,
                reusedExactIdentity: materialization.reusedExactIdentity
            )
        } catch {
            try? await onDemandMediaCache.revoke(leaseID: lease.leaseID)
            throw error
        }
    }

    public func releasePreparedAttachedPublicationSource(
        _ prepared: PreparedAttachedPublicationSource,
        revokingSourceLease: Bool = false
    ) async throws {
        try await onDemandMediaCache.releaseRetention(
            prepared.cacheRetention.id
        )
        guard let sourceLease = prepared.sourceLease else { return }
        if revokingSourceLease {
            try await onDemandMediaCache.revoke(leaseID: sourceLease.leaseID)
        } else {
            try await onDemandMediaCache.release(leaseID: sourceLease.leaseID)
        }
    }

    /// Materializes a publication source only after an authenticated,
    /// descriptor-bound lease has been admitted. The cache entry is the
    /// publisher's source of truth for this operation; the original source
    /// remains outside this method and is never a cleanup target.
    public func preparePublicationSourceFile(
        image: ManagedBootImage,
        lease: PXECore.LibrarySourceLease
    ) async throws -> URL {
        try lease.validate()
        guard lease.contentSHA256 == nil || lease.contentSHA256 == image.sha256,
              lease.verifiedByteCount == image.byteCount,
              let storedFilename = image.storedFilename else {
            throw ServiceError.invalidConfiguration(
                "The publication source lease is not bound to the selected image."
            )
        }
        let sourceURL = imagesDirectory.appendingPathComponent(storedFilename)
        var sourceMetadata = stat()
        let descriptor = open(sourceURL.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            throw ServiceError.invalidConfiguration("The managed publication source is unavailable.")
        }
        let sourceFile = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? sourceFile.close() }
        guard fstat(descriptor, &sourceMetadata) == 0,
              sourceMetadata.st_mode & S_IFMT == S_IFREG,
              sourceMetadata.st_nlink == 1,
              sourceMetadata.st_size == image.byteCount else {
            throw ServiceError.invalidConfiguration("The managed publication source changed size or type.")
        }
        guard let contentSHA256 = image.sha256 else {
            throw ServiceError.invalidConfiguration(
                "A pending-verification image cannot be published to the boot menu."
            )
        }
        let key = try OnDemandMediaCacheKey(
            sourceID: lease.sourceID,
            generation: lease.generation,
            relativePath: "publication/\(image.id.uuidString.lowercased()).iso",
            contentSHA256: contentSHA256
        )
        let materialization = try await onDemandMediaCache.materialize(
            key: key,
            sourceFile: sourceFile,
            lease: lease,
            byteCount: image.byteCount
        )
        return sourceCacheDirectory
            .appendingPathComponent("OnDemand", isDirectory: true)
            .appendingPathComponent(materialization.entry.fileName)
    }

    public func readSourceDerivedMedia(
        key: OnDemandMediaCacheKey,
        lease: PXECore.LibrarySourceLease
    ) async throws -> Data {
        try await onDemandMediaCache.read(key: key, lease: lease)
    }

    public func releaseSourceLease(_ leaseID: UUID) async throws {
        try await onDemandMediaCache.release(leaseID: leaseID)
    }

    public func revokeSourceLease(_ leaseID: UUID) async throws {
        try await onDemandMediaCache.revoke(leaseID: leaseID)
    }

    public func applyImageMetadataBulk(
        _ request: PXECore.ImageMetadataBulkRequest,
        commandID: UUID
    ) async throws -> PXECore.ImageMetadataBulkResult {
        guard !catalogMutationInProgress else {
            throw ServiceError.busy(retryAfterMilliseconds: 500)
        }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }
        let result = try await catalogStore.applyImageMetadataBulk(request, commandID: commandID)
        cachedCatalog = nil
        return result
    }

    public func catalogMetadataSnapshot() async throws -> PXECore.CatalogMetadataSnapshot {
        try await reconcileCatalogOperationSummaries()
        return try await catalogStore.catalogMetadataSnapshot()
    }

    public func catalogMetadataPage(
        _ request: PXECore.CatalogMetadataListingRequest
    ) async throws -> PXECore.CatalogMetadataPage {
        try await reconcileCatalogOperationSummaries()
        return try await catalogStore.catalogMetadataPage(request)
    }

    private func reconcileCatalogOperationSummaries() async throws {
        guard !catalogMutationInProgress else { return }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }
        let catalog = try await catalogStore.load()
        let retainedImageIDs = Set(catalog.images.map(\.id))
        let summaries = await operationJournal.records().map {
            catalogOperationSummary($0, retainedImageIDs: retainedImageIDs)
        }
        let existingSummaries = try await catalogStore.catalogOperations(ids: summaries.map(\.id))
        var changed = false
        for summary in summaries where existingSummaries[summary.id] != summary {
            _ = try await catalogStore.applyCatalogMetadataMutation(.upsertOperation(summary))
            changed = true
        }
        if changed { cachedCatalog = nil }
    }

    @discardableResult
    public func applyCatalogMetadataMutation(
        _ mutation: PXECore.CatalogMetadataMutation
    ) async throws -> PXECore.CatalogMetadataMutationReceipt {
        guard !catalogMutationInProgress else {
            throw ServiceError.busy(retryAfterMilliseconds: 500)
        }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }
        let receipt = try await catalogStore.applyCatalogMetadataMutation(mutation)
        cachedCatalog = nil
        return receipt
    }

    public func catalogOperation(id: UUID) async throws -> PXECore.CatalogOperation? {
        try await reconcileCatalogOperationSummaries()
        return try await catalogStore.catalogOperation(id: id)
    }

    func hasUnendedClientSessions() async throws -> Bool {
        try await catalogStore.hasUnendedClientSessions()
    }

    public func recentClientSessions(limit: Int = 256) async throws -> [PXECore.ClientSession] {
        try await catalogStore.recentClientSessions(limit: limit)
    }

    private func catalogOperationSummary(
        _ record: LibraryOperationRecord,
        retainedImageIDs: Set<UUID>
    ) -> PXECore.CatalogOperation {
        let kind: PXECore.CatalogOperationKind = switch record.kind {
        case .importImage: .importImage
        case .prepareReferencedImage: .prepareReferencedImage
        case .reinspectManagedWindowsImage: .reinspectManagedWindowsImage
        case .removeImage: .removeImage
        }
        let hasRetryFailure = record.lastFailure?.isRetriable == true
        let wasCancelled = record.terminalDisposition == .cancelled
        let phase: PXECore.CatalogOperationPhase
        if hasRetryFailure, !record.stage.isTerminal {
            // A stopped inspection or ambiguous commit can require review
            // before publication/cleanup. All such receipts use a retry phase.
            phase = .awaitingAction
        } else {
            phase = switch record.stage {
            case .requested: .queued
            case .staged, .validated, .catalogCommitted, .publicationPending, .published, .cleanupPending: .running
            case .complete: .complete
            case .failed: wasCancelled ? .cancelled : .failed
            }
        }
        let stageProgress: [LibraryOperationStage: Int64] = [
            .requested: 0,
            .staged: 1,
            .validated: 2,
            .catalogCommitted: 3,
            .publicationPending: 4,
            .published: 5,
            .cleanupPending: 6,
            .complete: 7,
            .failed: 7,
        ]
        let failureCode: String? = switch phase {
        case .failed: "libraryOperationFailed"
        case .awaitingAction: "retryPending"
        case .queued, .running, .complete, .cancelled: nil
        }
        return PXECore.CatalogOperation(
            id: record.id,
            kind: kind,
            phase: phase,
            imageID: retainedImageIDs.contains(record.imageID) ? record.imageID : nil,
            requestedAt: Self.durableMillisecondDate(record.requestedAt),
            updatedAt: Self.durableMillisecondDate(record.updatedAt),
            completedAt: phase.isTerminal ? Self.durableMillisecondDate(record.updatedAt) : nil,
            progressCompleted: stageProgress[record.stage] ?? 0,
            progressTotal: 7,
            message: record.lastFailure?.message ?? record.history.last?.message,
            failureCode: failureCode,
            isRetryable: phase == .awaitingAction
                || (phase == .failed && record.lastFailure?.isRetriable == true)
        )
    }

    /// Normalizes a live Date before it enters both SQLite and a returned
    /// result. The operation journal uses the same millisecond wire precision.
    private nonisolated static func durableMillisecondDate(_ date: Date) -> Date {
        let milliseconds = (date.timeIntervalSince1970 * 1_000).rounded()
        return Date(timeIntervalSince1970: milliseconds / 1_000)
    }

    private nonisolated static func isCatalogRevisionConflict(_ error: Error) -> Bool {
        guard case let ServiceError.invalidConfiguration(message) = error else { return false }
        return message == "The image catalog changed before this save was committed. Refresh and try again."
    }

    public func operationRecord(_ operationID: UUID) async -> LibraryOperationRecord? {
        await operationJournal.record(operationID)
    }

    public func operationRecords(includeTerminal: Bool = true) async -> [LibraryOperationRecord] {
        await operationJournal.records(includeTerminal: includeTerminal)
    }

    @discardableResult
    public func reconcileOperations(
        publish: PublicationHandler? = nil
    ) async throws -> [LibraryOperationRecord] {
        guard !catalogMutationInProgress else {
            return await operationJournal.records(includeTerminal: false)
        }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }

        for record in await operationJournal.records(includeTerminal: false) {
            do {
                try await reconcileOperation(record, publish: publish)
            } catch {
                _ = try? await operationJournal.noteRetry(
                    record.id,
                    message: "Startup reconciliation remains pending: \(error.localizedDescription)"
                )
            }
        }
        return await operationJournal.records(includeTerminal: false)
    }

    private func reconcileLocalOperationsIfNeeded() async throws {
        guard !startupReconciled else { return }
        startupReconciled = true
        do {
            _ = try await reconcileOperations()
        } catch {
            startupReconciled = false
            throw error
        }
    }

    private func requireNoPendingOperation() async throws {
        guard await operationJournal.records(includeTerminal: false).isEmpty else {
            throw ServiceError.busy(retryAfterMilliseconds: 500)
        }
    }

    @discardableResult
    public func importISO(
        from sourceURL: URL,
        options: ImportOptions = ImportOptions(),
        operationID: UUID = UUID(),
        publicationRequired: Bool = false,
        progress: ProgressHandler? = nil
    ) async throws -> ManagedBootImage {
        let source = sourceURL.standardizedFileURL.resolvingSymlinksInPath()
        guard source.isFileURL else { throw ServiceError.importFailed("Only local ISO files can be imported.") }
        let values = try source.resourceValues(forKeys: [.isRegularFileKey])
        guard values.isRegularFile == true else { throw ServiceError.importFailed("The selected item is not a regular file.") }
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        return try await importISO(
            fromReadOnlyFileHandle: input,
            originalFilename: source.lastPathComponent,
            options: options,
            operationID: operationID,
            publicationRequired: publicationRequired,
            progress: progress
        )
    }

    /// Prepares an uninspected Windows source, or refreshes missing boot-version
    /// facts on a Ready source while retaining its existing prepared files.
    @discardableResult
    public func reinspectManagedWindowsImage(
        imageID: UUID,
        expectedCatalogRevision: UInt64,
        operationID: UUID = UUID(),
        options: ImportOptions = ImportOptions(),
        publicationRequired: Bool = false,
        deadline: Date = .distantFuture,
        progress: ProgressHandler? = nil
    ) async throws -> ManagedBootImage {
        try Self.checkCancellationAndDeadline(deadline)
        guard !publicationRequired, options.inspectMountedContents, let mounter else {
            throw ServiceError.invalidConfiguration("Windows reinspection requires read-only media inspection while PXE is stopped.")
        }
        try await reconcileLocalOperationsIfNeeded()
        guard !catalogMutationInProgress else { throw ServiceError.busy(retryAfterMilliseconds: 500) }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }
        if let replay = await operationJournal.record(operationID) {
            guard replay.kind == .reinspectManagedWindowsImage, replay.imageID == imageID,
                  replay.managedWindowsReinspection?.requestedCatalogRevision == expectedCatalogRevision else {
                throw ServiceError.invalidConfiguration("The command ID belongs to a different library operation.")
            }
            let catalog = try await catalogStore.load()
            let committed = try await queryOperationCommitVisibility(replay, in: catalog)
            if replay.stage == .failed {
                guard !committed else { throw ServiceError.catalogCorrupt("A failed reinspection conflicts with its committed result.") }
                throw ServiceError.importFailed("The previous reinspection ended before commit; start a new operation to retry.")
            }
            if committed, let image = catalog.images.first(where: { $0.id == imageID }) {
                cachedCatalog = catalog
                await progress?(ImportProgress(phase: .complete, bytesCopied: image.byteCount, totalBytes: image.byteCount))
                return image
            }
            guard !replay.stage.isTerminal else { throw ServiceError.catalogCorrupt("The reinspection receipt has no matching catalog result.") }
            throw ServiceError.busy(retryAfterMilliseconds: 500)
        }
        try await requireNoPendingOperation()
        var catalog = try await catalogStore.load()
        guard expectedCatalogRevision > 0, expectedCatalogRevision < UInt64.max,
              catalog.revision == expectedCatalogRevision,
              let imageIndex = catalog.images.firstIndex(where: { $0.id == imageID }) else {
            throw ServiceError.invalidConfiguration("The image library changed. Refresh it before reinspecting this ISO.")
        }
        let original = catalog.images[imageIndex]
        let metadataRefresh = original.state == .ready
        guard original.classification.family == .windows10 || original.classification.family == .windows11,
              original.sourceIntegrityState == .verified,
              let digest = original.sha256, original.byteCount > 0,
              original.sourceIntegrity?.sha256 == digest,
              original.sourceIntegrity?.byteCount == original.byteCount,
              original.storedFilename == imageID.uuidString + ".iso" else {
            throw ServiceError.invalidConfiguration("Reinspection needs a verified managed Windows ISO; damaged or referenced media needs its own repair workflow.")
        }
        let originalInspectionSHA256: String?
        let originalAssetIntegritySHA256: String?
        if metadataRefresh {
            guard let qualification = WindowsMediaQualificationResolver.resolve(image: original),
                  original.classification.windowsMedia?.bootBuild == nil,
                  original.extractedAssetIntegrityState == .verified,
                  let assets = original.extractedAssetIntegrity, !assets.isEmpty else {
                throw ServiceError.invalidConfiguration("This Ready image already has boot-version facts, or its preparation evidence needs repair before metadata can be refreshed.")
            }
            originalInspectionSHA256 = try Self.managedWindowsInspectionSHA256(image: original, qualification: qualification)
            originalAssetIntegritySHA256 = try Self.managedWindowsAssetIntegritySHA256(assets)
        } else {
            guard original.state == .actionRequired,
                  original.classification.recipeID == nil, original.classification.windowsMedia == nil,
                  original.extractedAssetIntegrity?.isEmpty != false else {
                throw ServiceError.invalidConfiguration("Preparation supports an unprepared managed Windows ISO. Existing partial or damaged boot files need their own repair workflow.")
            }
            originalInspectionSHA256 = nil
            originalAssetIntegritySHA256 = nil
        }
        let contentRoot = try ManagedContentRoot(url: root)
        try Self.validateExistingManagedDirectory(root)
        try Self.validateExistingManagedDirectory(imagesDirectory)
        try Self.validateExistingManagedDirectory(assetsDirectory)
        let sourceURL = try contentRoot.resolve(ManagedRelativePath(rawValue: "Images/\(imageID.uuidString).iso"))
        guard sourceURL.path == imagesDirectory.appendingPathComponent(imageID.uuidString + ".iso").path else {
            throw ServiceError.unsafePath("The managed ISO path changed or became a symbolic link.")
        }
        let assetDestination = assetsDirectory.appendingPathComponent(imageID.uuidString, isDirectory: true)
        var assetMetadata = stat()
        let preservedAssets: LibraryOperationTarget?
        if metadataRefresh {
            try Self.validateExistingManagedDirectory(assetDestination)
            preservedAssets = try LibraryOperationTarget.capture(
                role: .extractedAssets, originalURL: assetDestination, stagedURL: assetDestination
            )
        } else {
            guard lstat(assetDestination.path, &assetMetadata) != 0, errno == ENOENT else {
                throw ServiceError.invalidConfiguration("This image already has an extraction destination; reinspection will not overwrite it.")
            }
            preservedAssets = nil
        }
        let descriptor = open(sourceURL.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw ServiceError.importFailed("The managed Windows ISO could not be opened read-only.") }
        let input = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? input.close() }
        await progress?(ImportProgress(phase: .validating, totalBytes: original.byteCount))
        let verification = try await ReadOnlyISODescriptorVerifier.verify(
            descriptor: descriptor, expectedByteCount: original.byteCount,
            expectedSHA256: digest, label: "managed Windows ISO"
        )
        try Self.checkCancellationAndDeadline(deadline)
        try Self.revalidateManagedWindowsSource(input, at: sourceURL, seal: verification.seal)
        let sourceBinding = try LibraryOperationTarget.capturePrehashedRegularFile(
            role: .managedISO, originalURL: sourceURL, stagedURL: sourceURL,
            byteCount: original.byteCount, sha256: digest
        )
        let endpoint = try PXECore.HTTPServerEndpoint(address: PXECore.IPv4Address("192.0.2.1"), port: 8080)
        let validator = try await activeReadinessValidator { try Self.checkCancellationAndDeadline(deadline) }
        if metadataRefresh {
            let baseline = await Self.assessReadiness(
                validator: validator, image: original, libraryRoot: root,
                endpoint: endpoint, requireRecordedIntegrity: true
            )
            try Self.checkCancellationAndDeadline(deadline)
            guard baseline.isReady else {
                throw ServiceError.importFailed(baseline.message ?? "Existing Windows boot files need repair; metadata refresh preserves them.")
            }
            try preservedAssets?.verifyCurrentTarget(at: assetDestination)
        }
        let reserve = max(options.minimumFreeSpaceReserve, 10 * 1_024 * 1_024 * 1_024)
        try ensureAdditionalCapacity(for: 0, reserve: reserve, purpose: "prepare Windows boot files")
        let stagingRoot = root.appendingPathComponent(".ImportStaging/\(operationID.uuidString)", isDirectory: true)
        let assetStaging = stagingRoot.appendingPathComponent("assets", isDirectory: true)
        try await operationJournal.begin(LibraryOperationRecord(
            id: operationID, kind: .reinspectManagedWindowsImage, imageID: imageID,
            sourceFilename: original.originalFilename,
            managedWindowsReinspection: ManagedWindowsReinspectionJournalBinding(
                source: sourceBinding, requestedCatalogRevision: expectedCatalogRevision,
                metadataRefresh: metadataRefresh ? true : nil,
                originalInspectionSHA256: originalInspectionSHA256,
                originalAssetIntegritySHA256: originalAssetIntegritySHA256,
                preservedAssets: preservedAssets
            ),
            workingPaths: metadataRefresh ? [] : [stagingRoot.path], publicationRequired: false,
            expectedCatalogRevision: expectedCatalogRevision + 1, reservedCapacityBytes: reserve
        ))
        var mounted: MountedDiskImage?
        var catalogCommitAttempted = false
        do {
            try faultInjector(.requestedPersisted)
            try Self.checkCancellationAndDeadline(deadline)
            try mountLedger.recordProvisional(imageURL: sourceURL)
            let attached = try await mounter.mountReadOnly(imageURL: sourceURL)
            mounted = attached
            try mountLedger.recordAttached(imageURL: sourceURL, mounted: attached)
            _ = try await operationJournal.transition(operationID, to: .staged)
            try Self.checkCancellationAndDeadline(deadline)
            try Self.revalidateManagedWindowsSource(input, at: sourceURL, seal: verification.seal)
            await progress?(ImportProgress(phase: .inspecting, totalBytes: original.byteCount))
            var classification = try await classifyISO(sourceFilename: original.originalFilename, mountedAt: attached.mountPoint)
            classification = try await applyWindowsMediaInspection(
                to: classification, mountedAt: attached.mountPoint,
                sourceSHA256: digest, sourceByteCount: original.byteCount, deadline: deadline,
                forceSourceInspection: metadataRefresh
            )
            guard classification.family == .windows10 || classification.family == .windows11,
                  classification.recipeID != nil,
                  let inspectionSHA256 = classification.windowsMedia?.inspectedSource?.inspectionSHA256,
                  !classification.requiredRelativePaths.isEmpty else {
                throw ServiceError.importFailed(classification.recommendation ?? "This Windows ISO does not contain a supported installation layout.")
            }
            classification.partitionLayout = original.classification.partitionLayout
                ?? (try? ISOPartitionLayoutInspector.inspect(fileURL: sourceURL))
            if metadataRefresh {
                guard let freshMetadata = classification.windowsMedia,
                      freshMetadata.bootBuild != nil,
                      let priorMetadata = original.classification.windowsMedia,
                      freshMetadata.build == priorMetadata.build,
                      freshMetadata.servicingBuild == priorMetadata.servicingBuild,
                      freshMetadata.bootIndex == priorMetadata.bootIndex,
                      freshMetadata.language == priorMetadata.language,
                      freshMetadata.editions == priorMetadata.editions,
                      classification.requiredRelativePaths == original.classification.requiredRelativePaths,
                      classification.supportedFirmware == original.classification.supportedFirmware,
                      inspectionSHA256 != originalInspectionSHA256 else {
                    throw ServiceError.importFailed("Fresh Windows inspection conflicts with the existing preparation facts; the original source and boot files are preserved.")
                }
                if let priorEvidence = priorMetadata.inspectedSource {
                    guard freshMetadata.inspectedSource?.requiredFiles == priorEvidence.requiredFiles else {
                        throw ServiceError.importFailed("Windows source files differ from the existing inspection evidence; metadata refresh will not replace prepared files.")
                    }
                }
                guard let preservedRecords = original.extractedAssetIntegrity else {
                    throw ServiceError.importFailed("Existing boot files do not match the freshly inspected source; metadata refresh preserves them for repair.")
                }
                for asset in preservedRecords {
                    guard let inspected = freshMetadata.inspectedSource?.requiredFiles.first(where: {
                        $0.relativePath == asset.relativePath && $0.byteCount == asset.byteCount
                    }), inspected.sha256 == nil || inspected.sha256 == asset.sha256 else {
                        throw ServiceError.importFailed("Existing boot files do not match the freshly inspected source; metadata refresh preserves them for repair.")
                    }
                    // WIM metadata inspection intentionally avoids hashing the
                    // large streams. Refresh independently proves that the
                    // retained boot WIM is the same stream in this exact ISO.
                    if inspected.sha256 == nil {
                        try await Self.verifyMountedWindowsBootAsset(asset, mountedAt: attached.mountPoint, deadline: deadline)
                    }
                }
                classification.displayName = original.classification.displayName
            } else {
                let extractedBytes = try await extractRequiredAssets(
                    classification.requiredRelativePaths, mountedAt: attached.mountPoint,
                    destinationRoot: assetStaging, reserve: reserve, deadline: deadline
                )
                _ = try await operationJournal.updateCapacityReservation(
                    operationID, reservedCapacityBytes: capacityReservation(isoBytes: 0, extractedBytes: extractedBytes, reserve: reserve)
                )
            }
            // A Ready commit must not leave its inspection mount attached.
            try await mounter.unmount(attached)
            mounted = nil
            try mountLedger.clear()
            try Self.checkCancellationAndDeadline(deadline)
            try Self.revalidateManagedWindowsSource(input, at: sourceURL, seal: verification.seal)
            if !metadataRefresh {
                let target = try LibraryOperationTarget.capture(
                    role: .extractedAssets, originalURL: assetStaging, stagedURL: assetDestination
                )
                _ = try await operationJournal.setPreparedTargets(operationID, targets: [target])
                try validateManagedWindowsReinspectionPaths(
                    requireOperationRecord(operationID, await operationJournal.record(operationID))
                )
                guard lstat(assetDestination.path, &assetMetadata) != 0, errno == ENOENT else {
                    throw ServiceError.invalidConfiguration("The Windows extraction destination changed during inspection.")
                }
                try FileManager.default.moveItem(at: assetStaging, to: assetDestination)
                try synchronizeMove(from: assetStaging.deletingLastPathComponent(), to: assetDestination.deletingLastPathComponent())
                try target.verifyCurrentTarget(at: assetDestination)
                try faultInjector(.importAssetsMoved)
            }
            var prepared = original
            prepared.classification = classification
            if !metadataRefresh { prepared.extractedAssetIntegrityState = .failed }
            let assessment = await Self.assessReadiness(
                validator: validator, image: prepared, libraryRoot: root,
                endpoint: endpoint, requireRecordedIntegrity: metadataRefresh
            )
            try Self.checkCancellationAndDeadline(deadline)
            let integrity = assessment.assetIntegrity
            guard assessment.isReady, !integrity.isEmpty,
                  assessment.sourceIntegrity?.sha256 == digest,
                  assessment.sourceIntegrity?.byteCount == original.byteCount else {
                throw ServiceError.importFailed(assessment.message ?? "Windows boot preparation did not pass its integrity checks.")
            }
            prepared.state = .ready
            prepared.statusMessage = nil
            prepared.sourceIntegrity = metadataRefresh ? original.sourceIntegrity : assessment.sourceIntegrity
            prepared.sourceIntegrityState = .verified
            prepared.extractedAssetIntegrity = metadataRefresh ? original.extractedAssetIntegrity : integrity
            prepared.extractedAssetIntegrityState = .verified
            _ = try await operationJournal.recordManagedWindowsReinspectionEvidence(
                operationID, inspectionSHA256: inspectionSHA256,
                assetIntegritySHA256: Self.managedWindowsAssetIntegritySHA256(integrity)
            )
            _ = try await operationJournal.transition(operationID, to: .validated)
            try faultInjector(.validatedPersisted)
            try Self.checkCancellationAndDeadline(deadline)
            try Self.revalidateManagedWindowsSource(input, at: sourceURL, seal: verification.seal)
            try preservedAssets?.verifyCurrentTarget(at: assetDestination)
            try validateManagedWindowsReinspectionPaths(
                requireOperationRecord(operationID, await operationJournal.record(operationID))
            )
            let latest = try await catalogStore.load()
            guard latest.revision == expectedCatalogRevision,
                  latest.images.first(where: { $0.id == imageID }) == original else {
                throw ServiceError.invalidConfiguration("The image library changed during reinspection. Refresh and try again.")
            }
            catalog = latest
            catalog.images[imageIndex] = prepared
            catalog.revision = expectedCatalogRevision + 1
            await progress?(ImportProgress(phase: .cataloging, bytesCopied: original.byteCount, totalBytes: original.byteCount))
            try Self.checkCancellationAndDeadline(deadline)
            try Self.revalidateManagedWindowsSource(input, at: sourceURL, seal: verification.seal)
            try preservedAssets?.verifyCurrentTarget(at: assetDestination)
            catalogCommitAttempted = true
            try await catalogStore.save(catalog)
            try faultInjector(.catalogSaved)
            cachedCatalog = catalog
            _ = try await operationJournal.transition(operationID, to: .catalogCommitted, catalogRevision: catalog.revision)
            try faultInjector(.catalogCommittedPersisted)
            _ = try await operationJournal.transition(operationID, to: .publicationPending)
            _ = try await operationJournal.transition(operationID, to: .published, message: "Offline preparation; the next explicit Start publishes it.")
            let cleanup = try await operationJournal.transition(operationID, to: .cleanupPending)
            try faultInjector(.cleanupPendingPersisted)
            try removeImportWorkingPaths(cleanup)
            try faultInjector(.cleanupCompleted)
            _ = try await operationJournal.transition(operationID, to: .complete)
            await progress?(ImportProgress(phase: .complete, bytesCopied: original.byteCount, totalBytes: original.byteCount))
            return prepared
        } catch {
            if catalogCommitAttempted {
                do {
                    let authoritative = try await catalogStore.load()
                    let record = try requireOperationRecord(operationID, await operationJournal.record(operationID))
                    if try await queryOperationCommitVisibility(record, in: authoritative),
                       let prepared = authoritative.images.first(where: { $0.id == imageID }) {
                        cachedCatalog = authoritative
                        _ = try? await ensurePostCommitJournalState(operationID: operationID, catalogRevision: expectedCatalogRevision + 1, error: error)
                        await progress?(ImportProgress(phase: .complete, bytesCopied: original.byteCount, totalBytes: original.byteCount))
                        return prepared
                    }
                } catch let outcomeError {
                    _ = try? await operationJournal.noteRetry(operationID, message: "Reinspection commit outcome is unknown; cleanup is paused: \(outcomeError.localizedDescription)")
                    throw ServiceError.importFailed("The reinspection commit outcome could not be established. Recovery will preserve the ISO and prepared files.")
                }
            }
            do {
                if let mounted {
                    try await mounter.unmount(mounted)
                    try mountLedger.clear()
                } else {
                    try await mountLedger.cleanOrphan(awaitProvisionalAttachment: false)
                }
                var record = try requireOperationRecord(operationID, await operationJournal.record(operationID))
                try validateManagedWindowsReinspectionPaths(record)
                if record.stage != .cleanupPending { record = try await operationJournal.transition(operationID, to: .cleanupPending) }
                try removeImportedTargets(record.targets)
                try removeImportWorkingPaths(record)
                if error is CancellationError { _ = try await operationJournal.recordCancellation(operationID) }
                else { _ = try await operationJournal.recordFailure(operationID, message: error.localizedDescription) }
            } catch let cleanupError {
                _ = try? await operationJournal.noteRetry(operationID, message: "Reinspection recovery remains pending: \(cleanupError.localizedDescription)")
            }
            throw error
        }
    }

    private nonisolated static func revalidateManagedWindowsSource(
        _ input: FileHandle, at sourceURL: URL, seal: DescriptorSeal
    ) throws {
        var metadata = stat()
        guard try descriptorSeal(input.fileDescriptor, failureMessage: "The managed ISO changed type.") == seal,
              lstat(sourceURL.path, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFREG,
              descriptorSeal(metadata) == seal else {
            throw ServiceError.invalidConfiguration("The managed Windows ISO changed during reinspection.")
        }
    }

    private nonisolated static func managedWindowsAssetIntegritySHA256(
        _ records: [ExtractedAssetIntegrityRecord]
    ) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(records.sorted { $0.relativePath < $1.relativePath })
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private nonisolated static func verifyMountedWindowsBootAsset(
        _ asset: ExtractedAssetIntegrityRecord, mountedAt root: URL, deadline: Date
    ) async throws {
        try checkCancellationAndDeadline(deadline)
        let descriptor = try openMountedWindowsBootAsset(asset.relativePath, beneath: root)
        defer { close(descriptor) }
        let verification = try await ReadOnlyISODescriptorVerifier.verify(
            descriptor: descriptor, expectedByteCount: asset.byteCount,
            expectedSHA256: asset.sha256, label: "Windows source boot file"
        )
        try checkCancellationAndDeadline(deadline)
        let current = try openMountedWindowsBootAsset(asset.relativePath, beneath: root)
        defer { close(current) }
        guard try descriptorSeal(current, failureMessage: "The Windows source boot file changed.") == verification.seal,
              try descriptorSeal(descriptor, failureMessage: "The Windows source boot file changed.") == verification.seal else {
            throw ServiceError.importFailed("The Windows source boot file changed during metadata refresh.")
        }
    }

    private nonisolated static func openMountedWindowsBootAsset(_ path: String, beneath root: URL) throws -> Int32 {
        _ = try PXECore.ManagedRelativePath(path)
        let components = path.split(separator: "/").map(String.init)
        guard let filename = components.last else { throw ServiceError.unsafePath("A Windows boot path is empty.") }
        var directories: [Int32] = []
        defer { directories.forEach { _ = close($0) } }
        let rootDescriptor = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard rootDescriptor >= 0 else { throw ServiceError.unsafePath("The Windows inspection mount is unavailable.") }
        directories.append(rootDescriptor)
        var directory = rootDescriptor
        for component in components.dropLast() {
            let child = openat(directory, component, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard child >= 0 else { throw ServiceError.unsafePath("A Windows boot path contains an unavailable directory or link.") }
            directories.append(child)
            directory = child
        }
        let descriptor = openat(directory, filename, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw ServiceError.unsafePath("The Windows source boot file could not be opened read-only.") }
        return descriptor
    }

    private nonisolated static func managedWindowsInspectionSHA256(
        image: ManagedBootImage, qualification: WindowsMediaQualification
    ) throws -> String {
        try WindowsMediaQualificationResolver.recordInspection(
            metadata: qualification.metadata, isoSHA256: qualification.isoSHA256,
            isoByteCount: qualification.isoByteCount, requiredFiles: qualification.requiredFiles,
            supportedFirmware: image.classification.supportedFirmware
        ).inspectionSHA256
    }

    private func validateManagedWindowsReinspectionPaths(_ record: LibraryOperationRecord) throws {
        guard record.kind == .reinspectManagedWindowsImage,
              let binding = record.managedWindowsReinspection,
              binding.source.originalPath == imagesDirectory.appendingPathComponent(record.imageID.uuidString + ".iso").path,
              binding.source.stagedPath == binding.source.originalPath else {
            throw LibraryOperationJournalError.unsafeTarget("Reinspection source does not match its owned image.")
        }
        if binding.metadataRefresh == true {
            guard record.targets.isEmpty, record.workingPaths.isEmpty,
                  let assets = binding.preservedAssets,
                  assets.role == .extractedAssets, assets.identity.type == .directory,
                  assets.originalPath == assetsDirectory.appendingPathComponent(record.imageID.uuidString, isDirectory: true).path,
                  assets.stagedPath == assets.originalPath else {
                throw LibraryOperationJournalError.unsafeTarget("Metadata refresh must preserve existing boot files without owning cleanup targets.")
            }
        } else {
            guard record.workingPaths == [root.appendingPathComponent(".ImportStaging/\(record.id.uuidString)", isDirectory: true).path],
                  record.targets.allSatisfy({ target in
                      target.role == .extractedAssets && target.identity.type == .directory
                        && target.originalPath == root.appendingPathComponent(".ImportStaging/\(record.id.uuidString)/assets", isDirectory: true).path
                        && target.stagedPath == assetsDirectory.appendingPathComponent(record.imageID.uuidString, isDirectory: true).path
                  }) else {
                throw LibraryOperationJournalError.unsafeTarget("Reinspection recovery paths do not match their owned image and operation.")
            }
        }
        try Self.validateExistingManagedDirectory(root)
        _ = try ManagedContentRoot(url: root)
        try Self.validateExistingManagedDirectory(imagesDirectory)
        try Self.validateExistingManagedDirectory(assetsDirectory)
    }

    /// Imports from an already-authorized descriptor. The helper never resolves a client-supplied source path.
    @discardableResult
    public func importISO(
        fromReadOnlyFileHandle input: FileHandle,
        originalFilename: String,
        options: ImportOptions = ImportOptions(),
        operationID: UUID = UUID(),
        publicationRequired: Bool = false,
        progress: ProgressHandler? = nil
    ) async throws -> ManagedBootImage {
        try await importISO(
            fromReadOnlyFileHandle: input, originalFilename: originalFilename, options: options,
            operationID: operationID, publicationRequired: publicationRequired, progress: progress,
            expectedDownload: nil
        )
    }

    func importISO(
        fromReadOnlyFileHandle input: FileHandle,
        originalFilename: String,
        options: ImportOptions,
        operationID: UUID,
        publicationRequired: Bool = false,
        progress: ProgressHandler? = nil,
        expectedDownload: DownloadProviderArtifact?
    ) async throws -> ManagedBootImage {
        try await reconcileLocalOperationsIfNeeded()
        guard !catalogMutationInProgress else {
            throw ServiceError.importFailed("Another library change is already in progress.")
        }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }
        await progress?(ImportProgress(phase: .validating))
        let safeFilename = URL(fileURLWithPath: originalFilename).lastPathComponent
        guard safeFilename == originalFilename,
              safeFilename.utf8.count <= 255,
              safeFilename.lowercased().hasSuffix(".iso") else {
            throw ServiceError.importFailed("The selected file does not have a safe .iso filename.")
        }
        let descriptor = input.fileDescriptor
        guard descriptor >= 0, fcntl(descriptor, F_GETFL) & O_ACCMODE == O_RDONLY else {
            throw ServiceError.importFailed("The ISO must be supplied through a read-only file handle.")
        }
        var sourceStat = stat()
        guard fstat(descriptor, &sourceStat) == 0,
              sourceStat.st_mode & S_IFMT == S_IFREG else {
            throw ServiceError.importFailed("The selected file handle is not a regular file.")
        }
        let totalBytes = Int64(sourceStat.st_size)
        guard totalBytes > 0 else { throw ServiceError.importFailed("The selected ISO is empty.") }
        if let expectedDownload, totalBytes != expectedDownload.byteCount {
            throw ServiceError.importFailed("The download size changed before import.")
        }
        if let replayed = try await replayedImportResult(
            operationID: operationID,
            sourceFilename: safeFilename
        ) {
            if let expectedDownload,
               replayed.sha256 != expectedDownload.sha256 || replayed.byteCount != expectedDownload.byteCount {
                throw ServiceError.importFailed("The prior import does not match the verified download.")
            }
            await progress?(ImportProgress(phase: .complete, bytesCopied: totalBytes, totalBytes: totalBytes))
            return replayed
        }
        try await requireNoPendingOperation()
        try ensureCapacity(for: totalBytes, reserve: options.minimumFreeSpaceReserve)

        let imageID = UUID()
        let temporaryURL = imagesDirectory.appendingPathComponent(".import-\(imageID.uuidString).tmp")
        let destinationURL = imagesDirectory.appendingPathComponent("\(imageID.uuidString).iso")
        let importStagingRoot = root.appendingPathComponent(".ImportStaging/\(operationID.uuidString)", isDirectory: true)
        let assetStagingRoot = importStagingRoot.appendingPathComponent("assets", isDirectory: true)
        let assetDestination = assetsDirectory.appendingPathComponent(imageID.uuidString, isDirectory: true)
        let initialReservation = try capacityReservation(
            isoBytes: totalBytes,
            extractedBytes: 0,
            reserve: options.minimumFreeSpaceReserve
        )
        try Task.checkCancellation()
        try await operationJournal.begin(LibraryOperationRecord(
            id: operationID,
            kind: .importImage,
            imageID: imageID,
            sourceFilename: safeFilename,
            workingPaths: [temporaryURL.path, importStagingRoot.path],
            publicationRequired: publicationRequired,
            reservedCapacityBytes: initialReservation
        ))
        try faultInjector(.requestedPersisted)
        var catalogCommitAttempted = false
        do {
            try Task.checkCancellation()
            let digest = try await copyAndHash(
                input: input,
                destination: temporaryURL,
                totalBytes: totalBytes,
                progress: progress
            )
            // Reject changed bytes before preparing a target, mounting,
            // publishing or committing anything to the catalog.
            if let expectedDownload, digest != expectedDownload.sha256 {
                throw ServiceError.importFailed("The copied ISO no longer matches the verified download.")
            }
            try synchronizeDirectory(at: imagesDirectory)
            try faultInjector(.importCopySynchronized)
            try Task.checkCancellation()
            // Bind the synchronized copy's digest, then independently verify
            // the actual destination bytes with the full post-move check below.
            var exactTargets = [try LibraryOperationTarget.capturePrehashedRegularFile(
                role: .managedISO,
                originalURL: temporaryURL,
                stagedURL: destinationURL,
                byteCount: totalBytes,
                sha256: digest
            )]
            _ = try await operationJournal.setPreparedTargets(
                operationID,
                targets: exactTargets,
                reservedCapacityBytes: initialReservation
            )
            try FileManager.default.moveItem(at: temporaryURL, to: destinationURL)
            try synchronizeMove(from: imagesDirectory, to: imagesDirectory)
            try exactTargets[0].verifyCurrentTarget(at: destinationURL)
            try faultInjector(.importISOMoved)
            _ = try await operationJournal.transition(operationID, to: .staged)
            try Task.checkCancellation()

            var catalog = try await catalogSnapshot()
            if let duplicate = catalog.images.first(where: { $0.sha256 == digest && $0.byteCount == totalBytes }) {
                throw ServiceError.importFailed("This ISO is already in the library as \(duplicate.classification.displayName).")
            }
            _ = try await operationJournal.setPreparedTargets(
                operationID,
                targets: exactTargets,
                expectedCatalogRevision: catalog.revision &+ 1
            )

        await progress?(ImportProgress(phase: .inspecting, bytesCopied: totalBytes, totalBytes: totalBytes))
        var classification: ISOClassification
        var inspectionMessage: String?
        var mountedImage: MountedDiskImage?
        var extractedByteCount: Int64 = 0
        if options.inspectMountedContents, let mounter {
            do {
                try mountLedger.recordProvisional(imageURL: destinationURL)
                let mounted = try await mounter.mountReadOnly(imageURL: destinationURL)
                mountedImage = mounted
                do {
                    try mountLedger.recordAttached(imageURL: destinationURL, mounted: mounted)
                } catch {
                    do {
                        try await mounter.unmount(mounted)
                        try mountLedger.clear()
                    } catch let cleanupError {
                        throw ServiceError.commandFailed(
                            executable: "disk-image mount",
                            status: -1,
                            message: "Mount ledger failed: \(error.localizedDescription). Detach failed: \(cleanupError.localizedDescription)"
                        )
                    }
                    throw error
                }
                classification = try await classifyISO(sourceFilename: safeFilename, mountedAt: mounted.mountPoint)
                classification = try await applyWindowsMediaInspection(
                    to: classification,
                    mountedAt: mounted.mountPoint,
                    sourceSHA256: digest,
                    sourceByteCount: totalBytes
                )
                if classification.family != .unknown {
                    extractedByteCount = try await extractRequiredAssets(
                        classification.requiredRelativePaths,
                        mountedAt: mounted.mountPoint,
                        destinationRoot: assetStagingRoot,
                        reserve: options.minimumFreeSpaceReserve
                    )
                }
            } catch is CancellationError {
                if let mountedImage {
                    if (try? await mounter.unmount(mountedImage)) != nil { try? mountLedger.clear() }
                } else {
                    try? await mountLedger.cleanOrphan(awaitProvisionalAttachment: false)
                }
                throw CancellationError()
            } catch DaemonXPCContractError.deadlineExceeded {
                if let mountedImage {
                    if (try? await mounter.unmount(mountedImage)) != nil { try? mountLedger.clear() }
                } else {
                    try? await mountLedger.cleanOrphan(awaitProvisionalAttachment: false)
                }
                throw DaemonXPCContractError.deadlineExceeded
            } catch let capacityError as ImportCapacityReservationError {
                if let mountedImage {
                    if (try? await mounter.unmount(mountedImage)) != nil { try? mountLedger.clear() }
                }
                throw ServiceError.importFailed(capacityError.message)
            } catch {
                if mountedImage == nil {
                    try? await mountLedger.cleanOrphan(awaitProvisionalAttachment: false)
                }
                classification = try await classifyISO(sourceFilename: safeFilename, mountedAt: nil)
                inspectionMessage = "Read-only ISO inspection failed: \(error.localizedDescription)"
            }
        } else {
            classification = try await classifyISO(sourceFilename: safeFilename, mountedAt: nil)
            inspectionMessage = "Read-only mount inspection was skipped."
        }

        if let mountedImage, let mounter {
            do {
                try await mounter.unmount(mountedImage)
                try mountLedger.clear()
            }
            catch {
                inspectionMessage = [inspectionMessage, "The ISO could not be detached: \(error.localizedDescription)"]
                    .compactMap { $0 }.joined(separator: " ")
            }
        }

        if FileManager.default.fileExists(atPath: assetStagingRoot.path) {
            let assetTarget = try LibraryOperationTarget.capture(
                role: .extractedAssets,
                originalURL: assetStagingRoot,
                stagedURL: assetDestination
            )
            exactTargets.append(assetTarget)
            let fullReservation = try capacityReservation(
                isoBytes: totalBytes,
                extractedBytes: extractedByteCount,
                reserve: options.minimumFreeSpaceReserve
            )
            _ = try await operationJournal.setPreparedTargets(
                operationID,
                targets: exactTargets,
                reservedCapacityBytes: fullReservation
            )
            guard !FileManager.default.fileExists(atPath: assetDestination.path) else {
                throw ServiceError.importFailed("The managed extraction destination already exists.")
            }
            try FileManager.default.moveItem(at: assetStagingRoot, to: assetDestination)
            try synchronizeMove(
                from: assetStagingRoot.deletingLastPathComponent(),
                to: assetDestination.deletingLastPathComponent()
            )
            try assetTarget.verifyCurrentTarget(at: assetDestination)
            try faultInjector(.importAssetsMoved)
        }
        _ = try await operationJournal.transition(operationID, to: .validated, targets: exactTargets)
        try faultInjector(.validatedPersisted)
        try Task.checkCancellation()

        classification.applyImportDisplayName(options.preferredDisplayName)
        // Keep layout metadata bounded and advisory. The exact ISO digest and
        // readiness result remain the only publication authorities.
        classification.partitionLayout = try? ISOPartitionLayoutInspector.inspect(
            fileURL: destinationURL
        )
        if classification.family != .unknown,
           classification.recipeID == nil,
           classification.recommendation == nil {
            classification.recommendation = "No validated bundled recipe and release match was recorded for this image."
        }
        var image = ManagedBootImage(
            id: imageID,
            originalFilename: safeFilename,
            storedFilename: destinationURL.lastPathComponent,
            byteCount: totalBytes,
            sha256: digest,
            importedAt: Date(),
            classification: classification,
            state: classification.family == .unknown ? .unsupported : .actionRequired,
            statusMessage: inspectionMessage ?? classification.recommendation,
            sourceIntegrityState: .verified,
            sourceIntegrity: SourceIntegrityRecord(byteCount: totalBytes, sha256: digest),
            extractedAssetIntegrityState: classification.requiredRelativePaths.isEmpty ? .unverified : .failed
        )
        if inspectionMessage == nil, classification.family != .unknown {
            let endpoint = try PXECore.HTTPServerEndpoint(address: PXECore.IPv4Address("192.0.2.1"), port: 8080)
            let validator = try await activeReadinessValidator {
                try Task.checkCancellation()
            }
            let readiness = await Self.assessReadiness(
                validator: validator,
                image: image,
                libraryRoot: root,
                endpoint: endpoint,
                requireRecordedIntegrity: false
            )
            try Task.checkCancellation()
            if readiness.isReady {
                image.state = .ready
                image.statusMessage = nil
                image.sourceIntegrity = readiness.sourceIntegrity
                image.sourceIntegrityState = .verified
                image.extractedAssetIntegrity = readiness.assetIntegrity
                image.extractedAssetIntegrityState = .verified
            } else {
                image.state = .actionRequired
                image.statusMessage = classification.recommendation ?? readiness.message
                image.extractedAssetIntegrityState = .failed
            }
        }

        await progress?(ImportProgress(phase: .cataloging, bytesCopied: totalBytes, totalBytes: totalBytes))
        try Task.checkCancellation()
        catalog.revision &+= 1
        catalog.images.append(image)

        // The ISO copy and inspection can take minutes. Another mutation may
        // legitimately advance the catalog while that work is in flight. A
        // single bounded rebase preserves that concurrent change and retries
        // this append against the authoritative revision; repeated conflicts
        // still fail closed rather than overwriting newer catalog state.
        var saveAttempts = 0
        while true {
            if publicationRequired {
                let publicationBytes = try BootScriptPublisher.worstCaseSnapshotByteCount(for: catalog)
                try ensureAdditionalCapacity(
                    for: publicationBytes,
                    reserve: options.minimumFreeSpaceReserve,
                    purpose: "publish the immutable boot generation"
                )
                let libraryReservation = try capacityReservation(
                    isoBytes: totalBytes,
                    extractedBytes: extractedByteCount,
                    reserve: options.minimumFreeSpaceReserve
                )
                let (fullReservation, overflow) = libraryReservation.addingReportingOverflow(publicationBytes)
                guard !overflow else {
                    throw ServiceError.importFailed("The import and publication capacity exceeds the supported range.")
                }
                _ = try await operationJournal.updateCapacityReservation(
                    operationID,
                    reservedCapacityBytes: fullReservation
                )
            }
            if saveAttempts > 0 {
                _ = try await operationJournal.updateExpectedCatalogRevision(
                    operationID,
                    expectedCatalogRevision: catalog.revision
                )
            }
            catalogCommitAttempted = true
            do {
                try await catalogStore.save(catalog)
                break
            } catch let conflict where saveAttempts == 0 && Self.isCatalogRevisionConflict(conflict) {
                let latest = try await catalogStore.load()
                guard !latest.images.contains(where: { $0.sha256 == digest && $0.byteCount == totalBytes }) else {
                    throw ServiceError.importFailed("This ISO was imported concurrently and is already in the library.")
                }
                var rebased = latest
                rebased.revision &+= 1
                rebased.images.append(image)
                catalog = rebased
                saveAttempts += 1
            }
        }
        try faultInjector(.catalogSaved)
        cachedCatalog = catalog
        _ = try await operationJournal.transition(
            operationID,
            to: .catalogCommitted,
            catalogRevision: catalog.revision
        )
        try faultInjector(.catalogCommittedPersisted)
        _ = try await operationJournal.transition(operationID, to: .publicationPending)
        try faultInjector(.publicationPendingPersisted)
        if !publicationRequired {
            _ = try await operationJournal.transition(
                operationID,
                to: .published,
                message: "No retained boot generation required publication."
            )
            let cleanup = try await operationJournal.transition(
                operationID,
                to: .cleanupPending,
                message: "Import working-path cleanup was durably staged."
            )
            try faultInjector(.cleanupPendingPersisted)
            try removeImportWorkingPaths(cleanup)
            try faultInjector(.cleanupCompleted)
            _ = try await operationJournal.transition(operationID, to: .complete)
        }
        await progress?(ImportProgress(phase: .complete, bytesCopied: totalBytes, totalBytes: totalBytes))
        return image
        } catch {
            if catalogCommitAttempted {
                let authoritativeCatalog: ImageCatalog
                do {
                    authoritativeCatalog = try await catalogStore.load()
                } catch let reloadError {
                    _ = try? await operationJournal.noteRetry(
                        operationID,
                        message: "Catalog commit outcome is unknown; rollback is fail-stopped: \(reloadError.localizedDescription)"
                    )
                    throw ServiceError.importFailed(
                        "The catalog commit outcome could not be established. Import cleanup is paused for startup reconciliation."
                    )
                }
                let record = try requireOperationRecord(operationID, await operationJournal.record(operationID))
                if try await queryOperationCommitVisibility(record, in: authoritativeCatalog),
                   let authoritativeImage = authoritativeCatalog.images.first(where: { $0.id == record.imageID }) {
                    cachedCatalog = authoritativeCatalog
                    do {
                        _ = try await ensurePostCommitJournalState(
                            operationID: operationID,
                            catalogRevision: authoritativeCatalog.revision,
                            error: error
                        )
                    } catch let journalError {
                        _ = try? await operationJournal.noteRetry(
                            operationID,
                            message: "Catalog commit is durable; journal reconciliation remains pending: \(journalError.localizedDescription)"
                        )
                    }
                    await progress?(ImportProgress(phase: .complete, bytesCopied: totalBytes, totalBytes: totalBytes))
                    return authoritativeImage
                }
            }
            do {
                var record = try requireOperationRecord(operationID, await operationJournal.record(operationID))
                if record.stage != .cleanupPending {
                    record = try await operationJournal.transition(
                        operationID,
                        to: .cleanupPending,
                        message: "Import cleanup was durably staged before rollback."
                    )
                    try faultInjector(.cleanupPendingPersisted)
                }
                try removeImportedTargets(record.targets)
                try removeImportWorkingPaths(record)
                try faultInjector(.cleanupCompleted)
                if error is CancellationError {
                    _ = try await operationJournal.recordCancellation(operationID)
                } else {
                    _ = try await operationJournal.recordFailure(
                        operationID,
                        message: error.localizedDescription
                    )
                }
            } catch let cleanupError {
                _ = try? await operationJournal.noteRetry(
                    operationID,
                    message: "Import failed and cleanup remains pending: \(cleanupError.localizedDescription)"
                )
            }
            throw error
        }
    }

    public func removeImage(id _: UUID) async throws -> Bool {
        throw ServiceError.invalidConfiguration(
            "Image removal requires an exact-target preflight and confirmation token."
        )
    }

    public func preflightRemoval(
        _ request: PXECore.ImageRemovalPreflightRequest,
        activeWorkCount: Int,
        now: Date = Date()
    ) async throws -> PXECore.ImageRemovalPreflight {
        try await reconcileLocalOperationsIfNeeded()
        purgeExpiredRemovals(at: now)
        let targets = Set(request.targets)
        var blockers: [String] = []
        if targets.isEmpty { blockers.append("Select at least one exact removal target.") }
        if catalogMutationInProgress { blockers.append("Another library mutation is in progress.") }
        if !(await operationJournal.records(includeTerminal: false)).isEmpty {
            blockers.append("A durable library operation must finish reconciliation before another removal can begin.")
        }
        if activeWorkCount > 0 {
            blockers.append("Active imports, transfers, sessions, or shares must finish before removal.")
        }

        let catalog = try await catalogSnapshot()
        guard let image = catalog.images.first(where: { $0.id == request.imageID }) else {
            return PXECore.ImageRemovalPreflight(
                imageID: request.imageID,
                catalogRevision: catalog.revision,
                resolvedTargets: [],
                blockers: blockers + ["The catalog image no longer exists."]
            )
        }

        var locationListing = try await catalogStore.listImageLocations(for: image.id)
        if locationListing.revision != catalog.revision {
            blockers.append("The image catalog changed while removal targets were being resolved. Refresh and try again.")
        }
        let assetsURL = assetsDirectory.appendingPathComponent(image.id.uuidString, isDirectory: true).standardizedFileURL
        let assetsExist = FileManager.default.fileExists(atPath: assetsURL.path)

        let aggregateManagedRemoval = targets.contains(.managedISOCopy)
        let requestedExactManagedLocationIDs = request.targets.compactMap(\.managedImageLocationID)
        let exactManagedLocationID = requestedExactManagedLocationIDs.count == 1
            ? requestedExactManagedLocationIDs[0]
            : nil
        if requestedExactManagedLocationIDs.count > 1
            || (!requestedExactManagedLocationIDs.isEmpty
                && (aggregateManagedRemoval || targets.count != 1)) {
            blockers.append(
                "Selective managed-copy deletion requires one exact managed location and no other removal scope."
            )
        }

        var managedLocations = locationListing.locations.filter(\.hasManagedCopy)
        if aggregateManagedRemoval,
           managedLocations.contains(where: { $0.ownership == .legacyHybrid }) {
            blockers.append(
                "A legacy combined hybrid location must be normalized into separate managed and referenced "
                + "locations before its managed bytes can be removed."
            )
        }
        if let exactID = exactManagedLocationID {
            guard let exactLocation = locationListing.locations.first(where: { $0.id == exactID }) else {
                blockers.append("The selected managed image location does not belong to this canonical image.")
                return PXECore.ImageRemovalPreflight(
                    imageID: request.imageID,
                    catalogRevision: catalog.revision,
                    resolvedTargets: [],
                    blockers: Array(Set(blockers)).sorted()
                )
            }
            if exactLocation.ownership != .managed {
                blockers.append("Only a normalized IPXease-managed copy can be deleted selectively.")
            }
            if exactLocation.isPrimary {
                blockers.append("Select another available managed copy as primary before deleting this copy.")
            }
            if exactLocation.availability != .available {
                blockers.append("Only an available managed copy can be deleted selectively.")
            }
        }
        let selectedManagedIDs = aggregateManagedRemoval
            ? Set(managedLocations.map(\.id))
            : exactManagedLocationID.map { Set([$0]) } ?? []
        var resolvedManaged: [PXECore.ResolvedImageRemovalTarget] = []
        for location in managedLocations where selectedManagedIDs.contains(location.id) {
            guard let filename = location.storedFilename else {
                blockers.append("Managed image location \(location.id.uuidString) has no safe filename.")
                continue
            }
            let url = imagesDirectory.appendingPathComponent(filename).standardizedFileURL
            resolvedManaged.append(.init(
                target: .managedImageLocation(location.id),
                ownership: .pxeStudioManaged,
                exactPath: url.path,
                exists: FileManager.default.fileExists(atPath: url.path)
            ))
        }
        if exactManagedLocationID != nil,
           resolvedManaged.first?.exists != true {
            blockers.append("The selected managed copy is missing or cannot be opened safely.")
        }

        var retainedPrimary: RetainedManagedPrimarySnapshot?
        if exactManagedLocationID != nil, blockers.isEmpty {
            guard let primary = managedLocations.first(where: \.isPrimary),
                  primary.ownership == .managed,
                  primary.availability == .available,
                  !selectedManagedIDs.contains(primary.id),
                  let filename = primary.storedFilename else {
                blockers.append(
                    "A verified available managed primary must remain after selective deletion."
                )
                return PXECore.ImageRemovalPreflight(
                    imageID: request.imageID,
                    catalogRevision: catalog.revision,
                    resolvedTargets: resolvedManaged,
                    blockers: Array(Set(blockers)).sorted()
                )
            }
            do {
                guard let imageSHA256 = image.sha256 else {
                    throw ServiceError.invalidConfiguration(
                        "A pending-verification image cannot be selectively verified."
                    )
                }
                let seal = try await verifyManagedPrimaryCandidate(
                    filename,
                    matches: CanonicalImageContentIdentity(
                        id: image.id,
                        byteCount: image.byteCount,
                        sha256: imageSHA256
                    )
                )
                retainedPrimary = RetainedManagedPrimarySnapshot(
                    id: primary.id,
                    storedFilename: filename,
                    seal: seal
                )
            } catch {
                blockers.append(
                    "The retained managed primary could not be verified: \(error.localizedDescription)"
                )
            }
        }

        if blockers.isEmpty,
           resolvedManaged.contains(where: { $0.ownership == .pxeStudioManaged && $0.exists })
            || (targets.contains(.extractedAssets) && assetsExist) {
            do {
                _ = try await BootScriptPublisher(libraryRoot: root)
                    .validatedSelfContainedRetainedGenerationIDs()
            } catch {
                blockers.append(
                    "Managed-byte removal is disabled because every retained generation could not be proven self-contained."
                )
            }
        }
        var resolved: [PXECore.ResolvedImageRemovalTarget] = []
        for target in targets.sorted(by: removalTargetOrder) {
            switch target {
            case .catalogRecord:
                resolved.append(.init(target: .catalogRecord, ownership: .metadata, exists: true))
            case .managedISOCopy, .managedImageLocation:
                break
            case .extractedAssets:
                resolved.append(.init(
                    target: .extractedAssets,
                    ownership: .pxeStudioManaged,
                    exactPath: assetsURL.path,
                    exists: assetsExist
                ))
            case .sourceLocation(let id):
                let exists = locationListing.locations.contains {
                    $0.id == id && $0.hasReferencedFile
                }
                blockers.append(
                    exists
                        ? "Source-location detachment is not yet connected to the authorized removal workflow."
                        : "The selected source location does not belong to this canonical image."
                )
                resolved.append(.init(target: .sourceLocation(id), ownership: .metadata, exists: exists))
            case .userOwnedReferencedFile(let id):
                blockers.append("A user-owned referenced source file is never deleted by catalog removal.")
                resolved.append(.init(target: .userOwnedReferencedFile(id), ownership: .userOwned, exists: false))
            }
        }
        resolved.append(contentsOf: resolvedManaged.sorted {
            ($0.exactPath ?? "", $0.managedImageLocationID?.uuidString ?? "")
                < ($1.exactPath ?? "", $1.managedImageLocationID?.uuidString ?? "")
        })
        if targets.contains(.catalogRecord) {
            let unselectedExistingManaged = managedLocations.filter { location in
                guard !selectedManagedIDs.contains(location.id), let filename = location.storedFilename else {
                    return false
                }
                return FileManager.default.fileExists(
                    atPath: imagesDirectory.appendingPathComponent(filename).standardizedFileURL.path
                )
            }
            if !unselectedExistingManaged.isEmpty {
                blockers.append(
                    "Removing \(locationListing.canonicalDisplayName) also requires an explicit decision for all "
                    + "\(unselectedExistingManaged.count) remaining managed ISO copies."
                )
            }
            if assetsExist, !targets.contains(.extractedAssets) {
                blockers.append("Removing the catalog record also requires an explicit decision for extracted assets.")
            }
        }

        if blockers.isEmpty {
            let refreshedListing = try await catalogStore.listImageLocations(for: image.id)
            let refreshedManaged = refreshedListing.locations
                .filter(\.hasManagedCopy)
                .map(ManagedRemovalLocationSnapshot.init)
            guard refreshedListing.revision == locationListing.revision,
                  refreshedManaged == managedLocations.map(ManagedRemovalLocationSnapshot.init) else {
                blockers.append(
                    "The image locations changed while managed-copy deletion was being verified. Refresh and try again."
                )
                return PXECore.ImageRemovalPreflight(
                    imageID: request.imageID,
                    catalogRevision: catalog.revision,
                    resolvedTargets: resolved,
                    blockers: Array(Set(blockers)).sorted()
                )
            }
            locationListing = refreshedListing
            managedLocations = refreshedListing.locations.filter(\.hasManagedCopy)
        }

        var preflight = PXECore.ImageRemovalPreflight(
            imageID: request.imageID,
            catalogRevision: catalog.revision,
            resolvedTargets: resolved,
            blockers: Array(Set(blockers)).sorted()
        )
        if preflight.blockers.isEmpty {
            let token = UUID()
            let identityStagingRoot = root.appendingPathComponent(
                ".RemovalStaging/\(token.uuidString)",
                isDirectory: true
            )
            do {
                let preparedTargets = try prepareRemovalTargets(
                    preflight.resolvedTargets,
                    image: image,
                    stagingRoot: identityStagingRoot
                )
                if let exactID = exactManagedLocationID {
                    guard let affected = locationListing.locations.first(where: { $0.id == exactID }),
                          let prepared = preparedTargets.first(where: { $0.imageLocationID == exactID }) else {
                        throw ServiceError.invalidConfiguration(
                            "The exact managed-copy consequence could not be bound to its filesystem identity."
                        )
                    }
                    let consequence = PXECore.ManagedCopyRemovalConsequence(
                        canonicalDisplayName: locationListing.canonicalDisplayName,
                        affectedLocation: PXECore.ImageLocationDisclosure(affected),
                        remainingLocations: locationListing.locations
                            .filter { $0.id != exactID }
                            .map(PXECore.ImageLocationDisclosure.init),
                        reclaimedByteCount: prepared.identity.byteCount
                    )
                    try consequence.validate()
                    preflight.managedCopyConsequence = consequence
                }
                preflight.confirmationToken = token
                preflight.expiresAt = now.addingTimeInterval(60)
                if pendingRemovals.count >= 32, let oldest = pendingRemovals.keys.first {
                    pendingRemovals.removeValue(forKey: oldest)
                }
                pendingRemovals[token] = PendingRemoval(
                    preflight: preflight,
                    targets: targets,
                    managedLocations: managedLocations.map(ManagedRemovalLocationSnapshot.init),
                    preparedTargets: preparedTargets,
                    retainedPrimary: retainedPrimary
                )
            } catch {
                preflight.blockers = [
                    "A managed removal target could not be bound to an immutable file identity: "
                    + error.localizedDescription
                ]
            }
        }
        return preflight
    }

    public func executeRemoval(
        confirmationToken: UUID,
        operationID: UUID,
        activeWorkCount: Int,
        publicationRequired: Bool = false,
        now: Date = Date()
    ) async throws -> PXECore.ImageRemovalAuditResult {
        try await reconcileLocalOperationsIfNeeded()
        if let replayed = try await replayedRemovalResult(operationID: operationID) {
            return replayed
        }
        try await requireNoPendingOperation()
        guard !catalogMutationInProgress else {
            throw ServiceError.importFailed("Another library change is already in progress.")
        }
        guard activeWorkCount == 0 else {
            throw ServiceError.invalidConfiguration("Active work appeared after removal preflight; run preflight again.")
        }
        guard let pending = pendingRemovals.removeValue(forKey: confirmationToken),
              let expiresAt = pending.preflight.expiresAt,
              expiresAt >= now else {
            throw ServiceError.invalidConfiguration("The removal confirmation is missing or expired; run preflight again.")
        }
        catalogMutationInProgress = true
        defer { catalogMutationInProgress = false }
        var catalog = try await catalogSnapshot()
        guard catalog.revision == pending.preflight.catalogRevision else {
            throw ServiceError.invalidConfiguration("The catalog changed after removal preflight; run it again.")
        }
        guard let index = catalog.images.firstIndex(where: { $0.id == pending.preflight.imageID }) else {
            throw ServiceError.invalidConfiguration("The catalog image no longer exists.")
        }
        let image = catalog.images[index]
        let currentLocationListing = try await catalogStore.listImageLocations(for: image.id)
        let currentManagedLocations = currentLocationListing.locations
            .filter(\.hasManagedCopy)
            .map(ManagedRemovalLocationSnapshot.init)
        guard currentLocationListing.revision == pending.preflight.catalogRevision,
              currentManagedLocations == pending.managedLocations else {
            throw ServiceError.invalidConfiguration(
                "The image locations changed after removal preflight; run preflight again."
            )
        }
        if let retainedPrimary = pending.retainedPrimary {
            guard currentLocationListing.locations.first(where: \.isPrimary)?.id
                    == retainedPrimary.id else {
                throw ServiceError.invalidConfiguration(
                    "The retained managed primary identity changed after removal preflight; run it again."
                )
            }
            try verifyRetainedManagedPrimary(retainedPrimary)
        }
        let stagingRoot = root.appendingPathComponent(".RemovalStaging/\(operationID.uuidString)", isDirectory: true)
        let exactTargets = try prepareConfirmedRemovalTargets(
            pending.preparedTargets,
            stagingRoot: stagingRoot
        )
        try Task.checkCancellation()
        try await operationJournal.begin(LibraryOperationRecord(
            id: operationID,
            kind: .removeImage,
            imageID: image.id,
            sourceFilename: image.originalFilename,
            targets: exactTargets,
            publicationRequired: publicationRequired,
            catalogRecordRemovalRequested: pending.targets.contains(.catalogRecord),
            expectedCatalogRevision: catalog.revision &+ 1,
            requestedAt: now
        ))
        try faultInjector(.requestedPersisted)
        var catalogCommitAttempted = false
        do {
            try Task.checkCancellation()
            try faultInjector(.removalTargetsPrepared)
            try Task.checkCancellation()
            try stageRemovalTargets(exactTargets)
            _ = try await operationJournal.transition(operationID, to: .staged)
            try exactTargets.forEach { try $0.verifyCurrentTarget(at: URL(fileURLWithPath: $0.stagedPath)) }
            try faultInjector(.removalTargetsStaged)
            try Task.checkCancellation()
            _ = try await operationJournal.transition(operationID, to: .validated)
            try faultInjector(.validatedPersisted)
            try Task.checkCancellation()

            let removedManagedLocationIDs = Set(pending.preflight.resolvedTargets.compactMap { target in
                target.ownership == .pxeStudioManaged ? target.managedImageLocationID : nil
            })
            let exactRequestedManagedLocationIDs = Set(
                pending.targets.compactMap(\.managedImageLocationID)
            )
            let aggregateManagedRemoval = pending.targets.contains(.managedISOCopy)
            guard removedManagedLocationIDs.isEmpty
                    || aggregateManagedRemoval
                    || removedManagedLocationIDs == exactRequestedManagedLocationIDs else {
                throw ServiceError.invalidConfiguration(
                    "The confirmed managed image locations do not match the requested exact deletion scope."
                )
            }
            if pending.targets.contains(.catalogRecord) {
                catalog.images.remove(at: index)
            } else {
                if pending.targets.contains(.managedISOCopy), !removedManagedLocationIDs.isEmpty {
                    catalog.images[index].sourceIntegrityState = .failed
                    catalog.images[index].state = .actionRequired
                    catalog.images[index].statusMessage = "The managed ISO copy was explicitly deleted."
                }
                if pending.targets.contains(.extractedAssets) {
                    catalog.images[index].extractedAssetIntegrityState = .failed
                    catalog.images[index].state = .actionRequired
                    catalog.images[index].statusMessage = "Extracted boot assets were explicitly deleted."
                }
            }
            catalog.revision &+= 1
            let catalogMutation: ImageRemovalCatalogMutation
            if pending.targets.contains(.catalogRecord) {
                catalogMutation = .none
            } else if aggregateManagedRemoval {
                catalogMutation = .aggregateManagedCopy(
                    imageID: image.id,
                    locationIDs: removedManagedLocationIDs
                )
            } else if exactRequestedManagedLocationIDs.count == 1,
                      let exactLocationID = exactRequestedManagedLocationIDs.first {
                catalogMutation = .selectiveManagedCopy(
                    imageID: image.id,
                    locationID: exactLocationID
                )
            } else {
                catalogMutation = .none
            }
            catalogCommitAttempted = true
            try await catalogStore.saveAfterImageRemoval(
                catalog,
                mutation: catalogMutation
            )
            try faultInjector(.catalogSaved)
            cachedCatalog = catalog
            _ = try await operationJournal.transition(
                operationID,
                to: .catalogCommitted,
                catalogRevision: catalog.revision
            )
            try faultInjector(.catalogCommittedPersisted)
            _ = try await operationJournal.transition(operationID, to: .publicationPending)
            try faultInjector(.publicationPendingPersisted)
        } catch {
            if catalogCommitAttempted {
                let authoritativeCatalog: ImageCatalog
                do {
                    authoritativeCatalog = try await catalogStore.load()
                } catch let reloadError {
                    _ = try? await operationJournal.noteRetry(
                        operationID,
                        message: "Catalog removal outcome is unknown; rollback is fail-stopped: \(reloadError.localizedDescription)"
                    )
                    throw ServiceError.invalidConfiguration(
                        "The catalog removal outcome could not be established. Cleanup is paused for startup reconciliation."
                    )
                }
                let record = try requireOperationRecord(operationID, await operationJournal.record(operationID))
                if try await queryOperationCommitVisibility(record, in: authoritativeCatalog) {
                    cachedCatalog = authoritativeCatalog
                    do {
                        _ = try await ensurePostCommitJournalState(
                            operationID: operationID,
                            catalogRevision: authoritativeCatalog.revision,
                            error: error
                        )
                    } catch let journalError {
                        _ = try? await operationJournal.noteRetry(
                            operationID,
                            message: "Catalog removal is durable; journal reconciliation remains pending: \(journalError.localizedDescription)"
                        )
                    }
                    return removalAuditResult(
                        operationID: operationID,
                        imageID: image.id,
                        removedTargets: pending.preflight.resolvedTargets,
                        catalogRevision: authoritativeCatalog.revision,
                        cleanupPending: true,
                        message: "Catalog removal committed; publication remains pending: \(error.localizedDescription)"
                    )
                }
            }
            let record = await operationJournal.record(operationID)
            do {
                if let record, record.stage != .cleanupPending {
                    _ = try await operationJournal.transition(operationID, to: .cleanupPending)
                }
                if let record { try restoreRemovalTargets(record.targets) }
                if error is CancellationError {
                    _ = try await operationJournal.recordCancellation(operationID)
                } else {
                    _ = try await operationJournal.recordFailure(
                        operationID,
                        message: error.localizedDescription
                    )
                }
            } catch let recoveryError {
                _ = try? await operationJournal.noteRetry(
                    operationID,
                    message: "\(error.localizedDescription) Recovery remains pending: \(recoveryError.localizedDescription)"
                )
            }
            throw error
        }

        if !publicationRequired {
            do {
                _ = try await operationJournal.transition(
                    operationID,
                    to: .published,
                    message: "No active boot generation required publication."
                )
                _ = try await operationJournal.transition(operationID, to: .cleanupPending)
                try faultInjector(.cleanupPendingPersisted)
                let record = try requireOperationRecord(operationID, await operationJournal.record(operationID))
                try removeCommittedTargets(record.targets)
                try faultInjector(.cleanupCompleted)
                _ = try await operationJournal.transition(operationID, to: .complete)
            } catch {
                _ = try? await operationJournal.noteRetry(operationID, message: error.localizedDescription)
            }
        }
        let operation = try requireOperationRecord(operationID, await operationJournal.record(operationID))
        return removalAuditResult(
            operationID: operationID,
            imageID: image.id,
            removedTargets: pending.preflight.resolvedTargets,
            catalogRevision: catalog.revision,
            cleanupPending: operation.stage != .complete,
            message: operation.stage == .complete
                ? "The exact confirmed removal targets were committed."
                : "Catalog removal committed; publication and retained-generation cleanup remain pending."
        )
    }

    private func reconcileOperation(
        _ original: LibraryOperationRecord,
        publish: PublicationHandler?
    ) async throws {
        var record = try requireOperationRecord(original.id, await operationJournal.record(original.id))
        if record.kind == .reinspectManagedWindowsImage {
            try validateManagedWindowsReinspectionPaths(record)
            try await mountLedger.cleanOrphan()
        }
        // Read catalog truth only after this operation has entered the shared
        // mutation lane. A snapshot captured before an in-flight commit must
        // never authorize destructive rollback of that commit's files.
        let catalog = try await catalogStore.load()
        if record.kind == .reinspectManagedWindowsImage,
           record.stage == .cleanupPending, record.catalogRevision == nil,
           try await queryOperationCommitVisibility(record, in: catalog) {
            throw ServiceError.catalogCorrupt("Pre-commit cleanup conflicts with committed Windows evidence; recovery will preserve the prepared files.")
        }
        if record.stage == .requested || record.stage == .staged || record.stage == .validated {
            if try await queryOperationCommitVisibility(record, in: catalog) {
                if record.stage == .requested {
                    record = try await operationJournal.transition(
                        record.id,
                        to: .staged,
                        message: "Startup found durable filesystem effects."
                    )
                }
                if record.stage == .staged {
                    record = try await operationJournal.transition(
                        record.id,
                        to: .validated,
                        message: "Startup verified the catalog commit evidence."
                    )
                }
                if record.stage == .validated {
                    let preparationResult: PXECore.ReferencedImagePreparationResult?
                    if record.kind == .prepareReferencedImage {
                        guard let request = record.referencedImagePreparationRequest,
                              let managedTarget = record.targets.first(where: { $0.role == .managedISO }),
                              let managedLocationID = managedTarget.imageLocationID,
                              let image = catalog.images.first(where: { $0.id == record.imageID }),
                              let commitRevision = record.expectedCatalogRevision else {
                            throw ServiceError.catalogCorrupt(
                                "A committed preparation is missing its durable request, target, image, or revision."
                            )
                        }
                        let metadata = try await catalogStore.catalogMetadataSnapshot()
                        preparationResult = try Self.referencedImagePreparationResult(
                            operationID: record.id,
                            request: request,
                            managedLocationID: managedLocationID,
                            image: image,
                            catalogRevision: commitRevision,
                            profileID: metadata.profiles.first(where: { $0.imageID == image.id })?.id
                        )
                    } else {
                        preparationResult = nil
                    }
                    record = try await operationJournal.transition(
                        record.id,
                        to: .catalogCommitted,
                        catalogRevision: record.expectedCatalogRevision ?? catalog.revision,
                        referencedImagePreparationResult: preparationResult,
                        message: "Startup reconciled the durable catalog commit."
                    )
                }
            } else {
                if record.stage != .cleanupPending {
                    record = try await operationJournal.transition(
                        record.id,
                        to: .cleanupPending,
                        message: "Startup is rolling back pre-commit filesystem effects."
                    )
                }
                switch record.kind {
                case .removeImage:
                    try restoreRemovalTargets(record.targets)
                case .importImage, .prepareReferencedImage, .reinspectManagedWindowsImage:
                    try removeImportedTargets(record.targets)
                    try removeImportWorkingPaths(record)
                }
                _ = try await operationJournal.recordFailure(
                    record.id,
                    message: "The process stopped before the catalog commit; staged effects were recovered."
                )
                return
            }
        }

        record = try requireOperationRecord(record.id, await operationJournal.record(record.id))
        if record.stage == .catalogCommitted {
            record = try await operationJournal.transition(record.id, to: .publicationPending)
        }
        if record.stage == .publicationPending {
            if record.publicationRequired {
                guard let publish else { return }
                do {
                    let receipt = try await publish(catalog, record)
                    guard record.kind != .removeImage || record.targets.isEmpty
                            || receipt.payloadsAreSelfContained else {
                        _ = try await operationJournal.noteRetry(
                            record.id,
                            message: "Publication did not prove self-contained retained payloads; destructive cleanup remains pending."
                        )
                        return
                    }
                    record = try await operationJournal.recordPublication(record.id, receipt: receipt)
                } catch {
                    _ = try await operationJournal.noteRetry(
                        record.id,
                        message: "Catalog commit is durable; publication retry failed: \(error.localizedDescription)"
                    )
                    return
                }
            } else {
                record = try await operationJournal.transition(
                    record.id,
                    to: .published,
                    message: "No retained boot generation required publication."
                )
            }
        }
        if record.stage == .published {
            let message = record.kind == .removeImage
                ? "Destructive cleanup is staged before deletion."
                : "Managed-media working-path cleanup is durably staged."
            record = try await operationJournal.transition(
                record.id,
                to: .cleanupPending,
                message: message
            )
            try faultInjector(.cleanupPendingPersisted)
        }
        if record.stage == .cleanupPending {
            if record.catalogRevision == nil {
                switch record.kind {
                case .removeImage:
                    try restoreRemovalTargets(record.targets)
                case .importImage, .prepareReferencedImage, .reinspectManagedWindowsImage:
                    try removeImportedTargets(record.targets)
                    try removeImportWorkingPaths(record)
                }
                _ = try await operationJournal.recordFailure(
                    record.id,
                    message: "Pre-commit cleanup completed during startup reconciliation."
                )
                return
            }
            switch record.kind {
            case .importImage, .prepareReferencedImage, .reinspectManagedWindowsImage:
                try removeImportWorkingPaths(record)
            case .removeImage:
                if record.publicationRequired, !record.targets.isEmpty,
                   record.publicationReceipt?.payloadsAreSelfContained != true {
                    _ = try await operationJournal.noteRetry(
                        record.id,
                        message: "Cleanup is fail-closed: retained generations have no authoritative self-contained-payload proof."
                    )
                    return
                }
                try removeCommittedTargets(record.targets)
            }
            try faultInjector(.cleanupCompleted)
            _ = try await operationJournal.transition(record.id, to: .complete)
        }
    }

    private func queryOperationCommitVisibility(
        _ operation: LibraryOperationRecord,
        in catalog: ImageCatalog
    ) async throws -> Bool {
        if let expected = operation.expectedCatalogRevision, catalog.revision < expected { return false }
        switch operation.kind {
        case .importImage:
            guard let image = catalog.images.first(where: { $0.id == operation.imageID }) else { return false }
            guard let iso = operation.targets.first(where: { $0.role == .managedISO }) else { return true }
            return image.sha256 == iso.identity.sha256 && image.byteCount == iso.identity.byteCount
        case .prepareReferencedImage:
            guard let iso = operation.targets.first(where: { $0.role == .managedISO }),
                  let referencedLocationID = operation.referencedLocationID,
                  let managedLocationID = iso.imageLocationID,
                  let minimumCatalogRevision = operation.expectedCatalogRevision else { return false }
            return try await catalogStore.referencedImagePreparationCommitIsVisible(
                imageID: operation.imageID,
                referencedLocationID: referencedLocationID,
                managedLocationID: managedLocationID,
                storedFilename: URL(fileURLWithPath: iso.stagedPath).lastPathComponent,
                sha256: iso.identity.sha256,
                byteCount: iso.identity.byteCount,
                minimumCatalogRevision: minimumCatalogRevision
            )
        case .reinspectManagedWindowsImage:
            try validateManagedWindowsReinspectionPaths(operation)
            guard let binding = operation.managedWindowsReinspection,
                  let image = catalog.images.first(where: { $0.id == operation.imageID }),
                  image.storedFilename == operation.imageID.uuidString + ".iso",
                  image.sha256 == binding.source.identity.sha256,
                  image.byteCount == binding.source.identity.byteCount else {
                throw ServiceError.catalogCorrupt("The reinspection source binding no longer matches its catalog image; recovery is paused.")
            }
            // The image existed before this operation. Only its newly bound
            // inspection and extracted-file evidence prove an in-place commit.
            if let inspection = binding.inspectionSHA256,
               let assetDigest = binding.assetIntegritySHA256,
               let metadata = image.classification.windowsMedia,
               let evidence = metadata.inspectedSource,
               evidence.inspectionSHA256 == inspection,
               try WindowsMediaQualificationResolver.recordInspection(
                   metadata: metadata, isoSHA256: binding.source.identity.sha256,
                   isoByteCount: binding.source.identity.byteCount, requiredFiles: evidence.requiredFiles,
                   supportedFirmware: evidence.supportedFirmware
               ) == evidence,
               let assets = image.extractedAssetIntegrity,
               try Self.managedWindowsAssetIntegritySHA256(assets) == assetDigest {
                return true
            }
            if binding.metadataRefresh == true {
                guard let qualification = WindowsMediaQualificationResolver.resolve(image: image),
                      try Self.managedWindowsInspectionSHA256(image: image, qualification: qualification) == binding.originalInspectionSHA256,
                      let assets = image.extractedAssetIntegrity,
                      try Self.managedWindowsAssetIntegritySHA256(assets) == binding.originalAssetIntegritySHA256 else {
                    throw ServiceError.catalogCorrupt("Metadata refresh found different source or preparation facts; recovery will preserve existing boot files.")
                }
                return false
            }
            guard image.classification.recipeID == nil,
                  image.classification.windowsMedia == nil,
                  image.extractedAssetIntegrity?.isEmpty != false else {
                throw ServiceError.catalogCorrupt("Reinspection recovery found different preparation evidence; it will preserve the source and assets.")
            }
            return false
        case .removeImage:
            if operation.catalogRecordRemovalRequested {
                return !catalog.images.contains(where: { $0.id == operation.imageID })
            }
            guard let image = catalog.images.first(where: { $0.id == operation.imageID }) else { return false }
            let managedTargets = operation.targets.filter { $0.role == .managedISO }
            let managedLocationIDs = Set(managedTargets.compactMap(\.imageLocationID))
            let sourceMatches: Bool
            if !managedTargets.isEmpty, managedLocationIDs.count == managedTargets.count {
                sourceMatches = try await catalogStore.managedRemovalCommitIsVisible(
                    imageID: operation.imageID,
                    expectedCatalogRevision: operation.expectedCatalogRevision,
                    locationIDs: managedLocationIDs,
                    requireAvailableManagedPrimary: image.sourceIntegrityState != .failed
                )
            } else {
                sourceMatches = managedTargets.isEmpty || image.sourceIntegrityState == .failed
            }
            let assetsMatch = !operation.targets.contains(where: { $0.role == .extractedAssets })
                || image.extractedAssetIntegrityState == .failed
            return sourceMatches && assetsMatch
        }
    }

    /// A daemon command can be retried after process restart, after its in-memory
    /// response cache has disappeared. The durable operation ID is therefore the
    /// idempotency key: adopt a committed import instead of beginning another
    /// copy with a different image identity.
    private func replayedImportResult(
        operationID: UUID,
        sourceFilename: String
    ) async throws -> ManagedBootImage? {
        guard let record = await operationJournal.record(operationID) else { return nil }
        guard record.kind == .importImage, record.sourceFilename == sourceFilename else {
            throw ServiceError.invalidConfiguration(
                "The command ID is already journaled for a different library operation."
            )
        }
        let catalog = try await catalogStore.load()
        let commitVisible = try await queryOperationCommitVisibility(record, in: catalog)
        if record.stage == .failed {
            guard !commitVisible else {
                throw ServiceError.catalogCorrupt(
                    "A terminal pre-commit import journal record conflicts with a committed catalog image."
                )
            }
            throw ServiceError.importFailed(
                record.terminalDisposition == .cancelled
                    ? "The previous import with this command ID was cancelled before commit; submit a new command ID to retry."
                    : "The previous import attempt with this command ID failed before commit; submit a new command ID to retry."
            )
        }
        if commitVisible,
           let image = catalog.images.first(where: { $0.id == record.imageID }) {
            cachedCatalog = catalog
            return image
        }
        if record.stage.isTerminal {
            throw ServiceError.catalogCorrupt(
                "A completed import journal record has no matching committed catalog image."
            )
        }
        throw ServiceError.busy(retryAfterMilliseconds: 500)
    }

    private func replayedReferencedImagePreparationResult(
        operationID: UUID,
        request: PXECore.ReferencedImagePreparationRequest
    ) async throws -> PXECore.ReferencedImagePreparationResult? {
        guard let record = await operationJournal.record(operationID) else { return nil }
        let fingerprint = try LibraryOperationRecord.preparationRequestFingerprint(request)
        guard record.kind == .prepareReferencedImage,
              record.imageID == request.imageID,
              record.referencedLocationID == request.referencedLocationID,
              record.requestFingerprintSHA256 == fingerprint,
              record.referencedImagePreparationRequest == request else {
            throw ServiceError.invalidConfiguration(
                "The command ID is already journaled for a different library operation."
            )
        }
        let catalog = try await catalogStore.load()
        let commitVisible = try await queryOperationCommitVisibility(record, in: catalog)
        if record.stage == .failed {
            guard !commitVisible else {
                throw ServiceError.catalogCorrupt(
                    "A terminal pre-commit preparation journal record conflicts with a committed managed copy."
                )
            }
            throw ServiceError.importFailed(
                record.terminalDisposition == .cancelled
                    ? "The previous preparation with this command ID was cancelled before commit; submit a new command ID to retry."
                    : "The previous preparation attempt with this command ID failed before commit; submit a new command ID to retry."
            )
        }
        if commitVisible {
            guard let result = record.referencedImagePreparationResult else {
                throw ServiceError.catalogCorrupt(
                    "The committed preparation journal is missing its durable result receipt."
                )
            }
            try result.validate(commandID: operationID, for: request)
            cachedCatalog = catalog
            return result
        }
        if record.stage.isTerminal {
            throw ServiceError.catalogCorrupt(
                "A completed preparation journal record has no matching managed catalog location."
            )
        }
        throw ServiceError.busy(retryAfterMilliseconds: 500)
    }

    private nonisolated static func referencedImagePreparationResult(
        operationID: UUID,
        request: PXECore.ReferencedImagePreparationRequest,
        managedLocationID: UUID,
        image: ManagedBootImage,
        catalogRevision: UInt64,
        profileID: UUID?
    ) throws -> PXECore.ReferencedImagePreparationResult {
        let status: PXECore.BootImageStatus = switch image.state {
        case .importing: .importing
        case .ready: .ready
        case .actionRequired: .actionRequired
        case .unsupported: .unsupported
        case .failed: .failed
        }
        guard let storedFilename = image.storedFilename else {
            throw ServiceError.catalogCorrupt(
                "A prepared canonical image is missing its managed ISO filename."
            )
        }
        guard let imageSHA256 = image.sha256 else {
            throw ServiceError.invalidConfiguration(
                "A pending-verification image cannot produce a preparation result."
            )
        }
        let result = PXECore.ReferencedImagePreparationResult(
            commandID: operationID,
            imageID: request.imageID,
            referencedLocationID: request.referencedLocationID,
            managedLocationID: managedLocationID,
            sourceID: request.sourceID,
            observationID: request.observationID,
            sourceRevision: request.expectedSourceRevision,
            observationFingerprintSHA256: request.observationFingerprintSHA256,
            contentSHA256: imageSHA256,
            verifiedByteCount: image.byteCount,
            storedFilename: storedFilename,
            catalogRevision: catalogRevision,
            status: status,
            profileID: profileID
        )
        try result.validate(commandID: operationID, for: request)
        return result
    }

    private func replayedRemovalResult(
        operationID: UUID
    ) async throws -> PXECore.ImageRemovalAuditResult? {
        guard let record = await operationJournal.record(operationID) else { return nil }
        guard record.kind == .removeImage else {
            throw ServiceError.invalidConfiguration(
                "The command ID is already journaled for a different library operation."
            )
        }
        if record.stage == .failed {
            throw ServiceError.invalidConfiguration(
                "The previous removal with this command ID was recovered before commit; run preflight again with a new command ID."
            )
        }
        let catalog = try await catalogStore.load()
        let commitVisible = try await queryOperationCommitVisibility(record, in: catalog)
        guard commitVisible, let catalogRevision = record.catalogRevision else {
            if record.stage.isTerminal {
                throw ServiceError.catalogCorrupt(
                    "A completed removal journal record has no matching committed catalog state."
                )
            }
            throw ServiceError.busy(retryAfterMilliseconds: 500)
        }
        var resolvedTargets: [PXECore.ResolvedImageRemovalTarget] = []
        if record.catalogRecordRemovalRequested {
            resolvedTargets.append(.init(target: .catalogRecord, ownership: .metadata, exists: true))
        }
        for target in record.targets {
            let removalTarget: PXECore.ResolvedImageRemovalTargetKind
            if target.role == .managedISO,
               let locationID = target.imageLocationID
                    ?? managedLocationID(fromStagedPath: target.stagedPath) {
                removalTarget = .managedImageLocation(locationID)
            } else {
                removalTarget = target.role == .managedISO ? .managedISOCopy : .extractedAssets
            }
            resolvedTargets.append(.init(
                target: removalTarget,
                ownership: .pxeStudioManaged,
                exactPath: target.originalPath,
                exists: true
            ))
        }
        let cleanupPending = record.stage != .complete
        return removalAuditResult(
            operationID: record.id,
            imageID: record.imageID,
            removedTargets: resolvedTargets,
            catalogRevision: catalogRevision,
            cleanupPending: cleanupPending,
            message: cleanupPending
                ? "The prior catalog removal is durable; publication or cleanup remains pending."
                : "The prior exact-target removal completed successfully."
        )
    }

    private func managedLocationID(fromStagedPath path: String) -> UUID? {
        let name = URL(fileURLWithPath: path).lastPathComponent
        let prefix = "managed-"
        let suffix = ".iso"
        guard name.hasPrefix(prefix), name.hasSuffix(suffix) else { return nil }
        let start = name.index(name.startIndex, offsetBy: prefix.count)
        let end = name.index(name.endIndex, offsetBy: -suffix.count)
        return UUID(uuidString: String(name[start..<end]))
    }

    private func prepareRemovalTargets(
        _ resolved: [PXECore.ResolvedImageRemovalTarget],
        image: ManagedBootImage,
        stagingRoot: URL
    ) throws -> [LibraryOperationTarget] {
        var targets: [LibraryOperationTarget] = []
        var originalPaths = Set<String>()
        var stagedPaths = Set<String>()
        for (index, disclosed) in resolved.enumerated() where disclosed.ownership == .pxeStudioManaged {
            guard let exactPath = disclosed.exactPath else {
                throw ServiceError.invalidConfiguration("A managed removal target has no disclosed exact path.")
            }
            let original = URL(fileURLWithPath: exactPath).standardizedFileURL
            let currentlyExists = FileManager.default.fileExists(atPath: original.path)
            guard currentlyExists == disclosed.exists else {
                throw ServiceError.invalidConfiguration(
                    "A managed removal target changed after preflight; run preflight again."
                )
            }
            guard disclosed.exists else { continue }
            guard originalPaths.insert(original.path).inserted else {
                throw ServiceError.invalidConfiguration("A managed removal target was disclosed more than once.")
            }

            switch disclosed.target {
            case .managedImageLocation(let locationID):
                try validateManagedRemovalTarget(original, root: imagesDirectory, expectedType: S_IFREG)
                let staged = stagingRoot.appendingPathComponent("managed-\(locationID.uuidString).iso")
                guard stagedPaths.insert(staged.path).inserted else {
                    throw ServiceError.invalidConfiguration("Managed removal staging identities are not unique.")
                }
                targets.append(try LibraryOperationTarget.capture(
                    role: .managedISO,
                    originalURL: original,
                    stagedURL: staged,
                    imageLocationID: locationID
                ))
            case .managedISOCopy:
                try validateManagedRemovalTarget(original, root: imagesDirectory, expectedType: S_IFREG)
                let staged = stagingRoot.appendingPathComponent("managed-legacy-\(index).iso")
                guard stagedPaths.insert(staged.path).inserted else {
                    throw ServiceError.invalidConfiguration("Managed removal staging identities are not unique.")
                }
                targets.append(try LibraryOperationTarget.capture(
                    role: .managedISO,
                    originalURL: original,
                    stagedURL: staged
                ))
            case .extractedAssets:
                let expected = assetsDirectory
                    .appendingPathComponent(image.id.uuidString, isDirectory: true)
                    .standardizedFileURL
                guard original == expected else {
                    throw ServiceError.unsafePath("The disclosed extracted-assets target changed identity.")
                }
                try validateManagedRemovalTarget(original, root: assetsDirectory, expectedType: S_IFDIR)
                let staged = stagingRoot.appendingPathComponent("assets", isDirectory: true)
                guard stagedPaths.insert(staged.path).inserted else {
                    throw ServiceError.invalidConfiguration("Managed removal staging identities are not unique.")
                }
                targets.append(try LibraryOperationTarget.capture(
                    role: .extractedAssets,
                    originalURL: original,
                    stagedURL: staged
                ))
            case .catalogRecord, .sourceLocation, .userOwnedReferencedFile:
                throw ServiceError.invalidConfiguration(
                    "A non-managed removal target was incorrectly authorized for filesystem deletion."
                )
            }
        }
        return targets.sorted { $0.role.rawValue < $1.role.rawValue }
    }

    private func prepareConfirmedRemovalTargets(
        _ preparedTargets: [LibraryOperationTarget],
        stagingRoot: URL
    ) throws -> [LibraryOperationTarget] {
        var stagedPaths = Set<String>()
        return try preparedTargets.map { prepared in
            let original = URL(fileURLWithPath: prepared.originalPath).standardizedFileURL
            switch prepared.role {
            case .managedISO:
                try validateManagedRemovalTarget(original, root: imagesDirectory, expectedType: S_IFREG)
            case .extractedAssets:
                try validateManagedRemovalTarget(original, root: assetsDirectory, expectedType: S_IFDIR)
            }
            try prepared.verifyCurrentTarget(at: original)

            let component = URL(fileURLWithPath: prepared.stagedPath).lastPathComponent
            let staged = stagingRoot
                .appendingPathComponent(component, isDirectory: prepared.role == .extractedAssets)
                .standardizedFileURL
            guard stagedPaths.insert(staged.path).inserted else {
                throw ServiceError.invalidConfiguration("Managed removal staging identities are not unique.")
            }
            return LibraryOperationTarget(
                role: prepared.role,
                originalPath: prepared.originalPath,
                stagedPath: staged.path,
                identity: prepared.identity,
                imageLocationID: prepared.imageLocationID
            )
        }
    }

    private func stageRemovalTargets(_ targets: [LibraryOperationTarget]) throws {
        guard !targets.isEmpty else { return }
        let stagingRoot = URL(fileURLWithPath: targets[0].stagedPath).deletingLastPathComponent()
        let stagingParent = stagingRoot.deletingLastPathComponent().standardizedFileURL
        guard stagingParent == root.appendingPathComponent(".RemovalStaging", isDirectory: true).standardizedFileURL else {
            throw LibraryOperationJournalError.unsafeTarget(
                "A removal staging target escaped the managed staging root."
            )
        }
        try Self.createOrValidateManagedDirectory(stagingParent, expectedOwner: expectedOwnerUID, alternateOwner: alternateOwnerUID)
        try Self.createOrValidateManagedDirectory(stagingRoot, expectedOwner: expectedOwnerUID, alternateOwner: alternateOwnerUID)
        try synchronizeDirectory(at: stagingRoot.deletingLastPathComponent())
        for target in targets {
            let original = URL(fileURLWithPath: target.originalPath)
            let staged = URL(fileURLWithPath: target.stagedPath)
            try target.verifyCurrentTarget(at: original)
            guard !FileManager.default.fileExists(atPath: staged.path) else {
                throw LibraryOperationJournalError.targetChanged(
                    "The removal staging target already exists: \(staged.path)."
                )
            }
            try FileManager.default.moveItem(at: original, to: staged)
            try synchronizeMove(from: original.deletingLastPathComponent(), to: staged.deletingLastPathComponent())
            try target.verifyCurrentTarget(at: staged)
        }
    }

    private func restoreRemovalTargets(_ targets: [LibraryOperationTarget]) throws {
        for target in targets.reversed() {
            let original = URL(fileURLWithPath: target.originalPath)
            let staged = URL(fileURLWithPath: target.stagedPath)
            let originalExists = FileManager.default.fileExists(atPath: original.path)
            let stagedExists = FileManager.default.fileExists(atPath: staged.path)
            if stagedExists {
                guard !originalExists else {
                    throw LibraryOperationJournalError.targetChanged(
                        "Both the original and staged removal targets exist; automatic recovery stopped."
                    )
                }
                try target.verifyCurrentTarget(at: staged)
                try FileManager.default.createDirectory(
                    at: original.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try FileManager.default.moveItem(at: staged, to: original)
                try synchronizeMove(from: staged.deletingLastPathComponent(), to: original.deletingLastPathComponent())
                try target.verifyCurrentTarget(at: original)
            } else if originalExists {
                try target.verifyCurrentTarget(at: original)
            } else {
                throw LibraryOperationJournalError.targetChanged(
                    "Neither the original nor staged removal target exists; automatic recovery stopped."
                )
            }
        }
        try removeEmptyRemovalStagingParents(for: targets)
    }

    private func removeCommittedTargets(_ targets: [LibraryOperationTarget]) throws {
        for target in targets {
            let original = URL(fileURLWithPath: target.originalPath)
            let staged = URL(fileURLWithPath: target.stagedPath)
            guard !FileManager.default.fileExists(atPath: original.path) else {
                throw LibraryOperationJournalError.targetChanged(
                    "A committed removal target unexpectedly reappeared at its original path."
                )
            }
            guard FileManager.default.fileExists(atPath: staged.path) else { continue }
            try target.verifyCurrentTarget(at: staged)
            try FileManager.default.removeItem(at: staged)
            try synchronizeDirectory(at: staged.deletingLastPathComponent())
        }
        try removeEmptyRemovalStagingParents(for: targets)
    }

    private func removeImportedTargets(_ targets: [LibraryOperationTarget]) throws {
        for target in targets {
            let candidates = Set([target.originalPath, target.stagedPath])
            for path in candidates where FileManager.default.fileExists(atPath: path) {
                let url = URL(fileURLWithPath: path)
                try target.verifyCurrentTarget(at: url)
                try FileManager.default.removeItem(at: url)
                try synchronizeDirectory(at: url.deletingLastPathComponent())
            }
        }
    }

    private func removeImportWorkingPaths(_ operation: LibraryOperationRecord) throws {
        let expectedTemporary = imagesDirectory
            .appendingPathComponent(".import-\(operation.imageID.uuidString).tmp")
            .standardizedFileURL
        let expectedStaging = root
            .appendingPathComponent(".ImportStaging/\(operation.id.uuidString)", isDirectory: true)
            .standardizedFileURL
        for path in operation.workingPaths {
            let url = URL(fileURLWithPath: path).standardizedFileURL
            let expectedType: mode_t
            if url.path == expectedTemporary.path {
                expectedType = S_IFREG
            } else if url.path == expectedStaging.path {
                expectedType = S_IFDIR
                let stagingParent = expectedStaging.deletingLastPathComponent()
                if FileManager.default.fileExists(atPath: stagingParent.path) {
                    try Self.validateExistingManagedDirectory(stagingParent)
                }
            } else {
                throw LibraryOperationJournalError.unsafeTarget(
                    "A managed-media working path does not match its journal identity."
                )
            }
            var info = stat()
            if lstat(url.path, &info) != 0 {
                if errno == ENOENT { continue }
                throw LibraryOperationJournalError.persistenceFailed(
                    "Could not inspect a managed-media working path: \(String(cString: strerror(errno)))."
                )
            }
            guard info.st_mode & S_IFMT == expectedType,
                  info.st_uid == geteuid(),
                  info.st_mode & mode_t(0o022) == 0 else {
                throw LibraryOperationJournalError.targetChanged(
                    "A managed-media working path changed owner or filesystem type; cleanup stopped."
                )
            }
            try FileManager.default.removeItem(at: url)
            try synchronizeDirectory(at: url.deletingLastPathComponent())
        }
    }

    private func removeEmptyRemovalStagingParents(for targets: [LibraryOperationTarget]) throws {
        guard let first = targets.first else { return }
        let operationRoot = URL(fileURLWithPath: first.stagedPath).deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: operationRoot.path),
           try FileManager.default.contentsOfDirectory(atPath: operationRoot.path).isEmpty {
            try FileManager.default.removeItem(at: operationRoot)
            try synchronizeDirectory(at: operationRoot.deletingLastPathComponent())
        }
    }

    private func synchronizeMove(from sourceDirectory: URL, to destinationDirectory: URL) throws {
        try synchronizeDirectory(at: sourceDirectory)
        if sourceDirectory.standardizedFileURL != destinationDirectory.standardizedFileURL {
            try synchronizeDirectory(at: destinationDirectory)
        }
    }

    private func synchronizeDirectory(at directory: URL) throws {
        let descriptor = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            throw LibraryOperationJournalError.persistenceFailed(
                "Could not open a mutation directory for synchronization: \(String(cString: strerror(errno)))."
            )
        }
        defer { close(descriptor) }
        guard fsync(descriptor) == 0 else {
            throw LibraryOperationJournalError.persistenceFailed(
                "Could not synchronize a mutation directory: \(String(cString: strerror(errno)))."
            )
        }
    }

    private func ensurePostCommitJournalState(
        operationID: UUID,
        catalogRevision: UInt64,
        error: Error,
        referencedImagePreparationResult: PXECore.ReferencedImagePreparationResult? = nil
    ) async throws -> LibraryOperationRecord {
        var record = try requireOperationRecord(operationID, await operationJournal.record(operationID))
        if record.stage == .requested {
            record = try await operationJournal.transition(operationID, to: .staged)
        }
        if record.stage == .staged {
            record = try await operationJournal.transition(operationID, to: .validated)
        }
        if record.stage == .validated {
            record = try await operationJournal.transition(
                operationID,
                to: .catalogCommitted,
                catalogRevision: catalogRevision,
                referencedImagePreparationResult: referencedImagePreparationResult
            )
        }
        if record.stage == .catalogCommitted {
            record = try await operationJournal.transition(operationID, to: .publicationPending)
        }
        return try await operationJournal.noteRetry(
            operationID,
            message: "Catalog commit is durable; later work remains pending: \(error.localizedDescription)"
        )
    }

    private func requireOperationRecord(
        _ operationID: UUID,
        _ record: LibraryOperationRecord?
    ) throws -> LibraryOperationRecord {
        guard let record else { throw LibraryOperationJournalError.missingOperation(operationID) }
        return record
    }

    private func removalAuditResult(
        operationID: UUID,
        imageID: UUID,
        removedTargets: [PXECore.ResolvedImageRemovalTarget],
        catalogRevision: UInt64,
        cleanupPending: Bool,
        message: String
    ) -> PXECore.ImageRemovalAuditResult {
        PXECore.ImageRemovalAuditResult(
            operationID: operationID,
            imageID: imageID,
            removedTargets: removedTargets,
            catalogRevision: catalogRevision,
            cleanupPending: cleanupPending,
            message: message
        )
    }

    public func assetResolver() throws -> SafeAssetResolver {
        try SafeAssetResolver(root: root)
    }

    private func ensureCapacity(for byteCount: Int64, reserve: Int64) throws {
        let required = try capacityReservation(isoBytes: byteCount, extractedBytes: 0, reserve: reserve)
        if let available = try availableCapacity(root),
           available < required {
            throw ServiceError.importFailed("Not enough free space to copy this ISO while preserving the configured reserve.")
        }
    }

    private func ensureAdditionalCapacity(
        for byteCount: Int64,
        reserve: Int64,
        purpose: String
    ) throws {
        let required = try capacityReservation(isoBytes: byteCount, extractedBytes: 0, reserve: reserve)
        if let available = try availableCapacity(root),
           available < required {
            throw ServiceError.importFailed(
                "Not enough free space to \(purpose) while preserving the configured reserve."
            )
        }
    }

    private func capacityReservation(
        isoBytes: Int64,
        extractedBytes: Int64,
        reserve: Int64
    ) throws -> Int64 {
        var total: Int64 = 0
        for value in [max(0, isoBytes), max(0, extractedBytes), max(0, reserve)] {
            let (sum, overflow) = total.addingReportingOverflow(value)
            guard !overflow else {
                throw ServiceError.importFailed("The requested managed-media capacity exceeds the supported range.")
            }
            total = sum
        }
        return total
    }

    @concurrent
    private nonisolated func copyAndHash(
        input: FileHandle,
        destination: URL,
        totalBytes: Int64,
        deadline: Date = .distantFuture,
        progress: ProgressHandler?
    ) async throws -> String {
        try Self.checkCancellationAndDeadline(deadline)
        guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
            throw ServiceError.importFailed("Could not create the managed ISO copy.")
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
        let output = try FileHandle(forWritingTo: destination)
        defer {
            try? output.close()
        }

        try input.seek(toOffset: 0)
        var hasher = SHA256()
        var copied: Int64 = 0
        let chunkSize: Int64 = 4 * 1_024 * 1_024
        while copied < totalBytes {
            try Self.checkCancellationAndDeadline(deadline)
            let requested = Int(min(chunkSize, totalBytes - copied))
            guard let data = try input.read(upToCount: requested), !data.isEmpty else {
                throw ServiceError.importFailed("The ISO became shorter while it was being imported.")
            }
            hasher.update(data: data)
            try output.write(contentsOf: data)
            copied += Int64(data.count)
            await progress?(ImportProgress(phase: .copying, bytesCopied: copied, totalBytes: totalBytes))
        }
        try Self.checkCancellationAndDeadline(deadline)
        if let trailing = try input.read(upToCount: 1), !trailing.isEmpty {
            throw ServiceError.importFailed("The ISO grew while it was being imported.")
        }
        var finalStat = stat()
        guard fstat(input.fileDescriptor, &finalStat) == 0,
              Int64(finalStat.st_size) == totalBytes else {
            throw ServiceError.importFailed("The ISO size changed while it was being imported.")
        }
        try output.synchronize()
        try Self.checkCancellationAndDeadline(deadline)
        guard copied == totalBytes else {
            throw ServiceError.importFailed("The ISO changed while it was being imported.")
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private nonisolated static func checkCancellationAndDeadline(
        _ deadline: Date
    ) throws {
        try Task.checkCancellation()
        guard Date() <= deadline else {
            throw DaemonXPCContractError.deadlineExceeded
        }
    }

    @concurrent
    private nonisolated static func assessReadiness(
        validator: BootReadinessValidator,
        image: ManagedBootImage,
        libraryRoot: URL,
        endpoint: PXECore.HTTPServerEndpoint,
        requireRecordedIntegrity: Bool
    ) async -> BootReadinessAssessment {
        validator.assess(
            image: image,
            libraryRoot: libraryRoot,
            endpoint: endpoint,
            requireRecordedIntegrity: requireRecordedIntegrity
        )
    }

    private func extractRequiredAssets(
        _ paths: [String],
        mountedAt mountRoot: URL,
        destinationRoot: URL,
        reserve: Int64,
        deadline: Date = .distantFuture
    ) async throws -> Int64 {
        guard !paths.isEmpty else { return 0 }
        try Self.checkCancellationAndDeadline(deadline)
        let sourceResolver = try SafeAssetResolver(root: mountRoot)
        let operationStagingRoot = destinationRoot.deletingLastPathComponent().standardizedFileURL
        let importStagingRoot = operationStagingRoot.deletingLastPathComponent().standardizedFileURL
        guard importStagingRoot == root.appendingPathComponent(".ImportStaging", isDirectory: true).standardizedFileURL else {
            throw ServiceError.unsafePath("The import extraction staging path escaped its managed root.")
        }
        try Self.createOrValidateManagedDirectory(importStagingRoot, expectedOwner: expectedOwnerUID, alternateOwner: alternateOwnerUID)
        try Self.createOrValidateManagedDirectory(operationStagingRoot, expectedOwner: expectedOwnerUID, alternateOwner: alternateOwnerUID)
        try Self.createOrValidateManagedDirectory(destinationRoot, expectedOwner: expectedOwnerUID, alternateOwner: alternateOwnerUID)
        do {
            var totalAssetBytes: Int64 = 0
            var sources: [(path: String, url: URL)] = []
            for path in paths {
                try Self.checkCancellationAndDeadline(deadline)
                let source = try sourceResolver.resolve(relativePath: path)
                let sourceBytes = try regularNonEmptyFileSize(source, relativePath: path, root: mountRoot)
                let (newTotal, overflow) = totalAssetBytes.addingReportingOverflow(sourceBytes)
                guard !overflow else {
                    throw ServiceError.importFailed("Required ISO asset sizes exceed the supported range.")
                }
                totalAssetBytes = newTotal
                sources.append((path, source))
            }
            do {
                try ensureCapacity(for: totalAssetBytes, reserve: reserve)
            } catch {
                throw ImportCapacityReservationError(message: error.localizedDescription)
            }
            for (path, source) in sources {
                try Self.checkCancellationAndDeadline(deadline)
                let destination = destinationRoot.appendingPathComponent(path)
                try FileManager.default.createDirectory(
                    at: destination.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                let expectedByteCount = try regularNonEmptyFileSize(
                    source,
                    relativePath: path,
                    root: mountRoot
                )
                try await Self.copyRegularFile(
                    from: source,
                    to: destination,
                    expectedByteCount: expectedByteCount,
                    deadline: deadline
                )
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
                try synchronizeRegularFile(at: destination)
                try synchronizeDirectory(at: destination.deletingLastPathComponent())
            }
            try Self.checkCancellationAndDeadline(deadline)
            try Self.makeTreePrivate(destinationRoot)
            try synchronizeDirectory(at: destinationRoot)
            return totalAssetBytes
        } catch {
            try? FileManager.default.removeItem(at: destinationRoot)
            throw error
        }
    }

    @concurrent
    private nonisolated static func copyRegularFile(
        from source: URL,
        to destination: URL,
        expectedByteCount: Int64,
        deadline: Date
    ) async throws {
        try checkCancellationAndDeadline(deadline)
        guard expectedByteCount > 0 else {
            throw ServiceError.importFailed("A required ISO asset has an invalid size.")
        }
        let sourceDescriptor = open(source.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard sourceDescriptor >= 0 else {
            throw ServiceError.importFailed(
                "A required ISO asset could not be opened safely: \(String(cString: strerror(errno)))."
            )
        }
        defer { close(sourceDescriptor) }
        var initialSource = stat()
        guard fstat(sourceDescriptor, &initialSource) == 0,
              initialSource.st_mode & S_IFMT == S_IFREG,
              Int64(initialSource.st_size) == expectedByteCount else {
            throw ServiceError.importFailed("A required ISO asset changed before it could be copied.")
        }

        let destinationDescriptor = open(
            destination.path,
            O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW,
            mode_t(0o600)
        )
        guard destinationDescriptor >= 0 else {
            throw ServiceError.importFailed(
                "A required ISO asset destination could not be created safely: \(String(cString: strerror(errno)))."
            )
        }
        var completed = false
        defer {
            close(destinationDescriptor)
            if !completed { _ = unlink(destination.path) }
        }

        var buffer = [UInt8](repeating: 0, count: 4 * 1_024 * 1_024)
        var copied: Int64 = 0
        while copied < expectedByteCount {
            try checkCancellationAndDeadline(deadline)
            let requested = min(buffer.count, Int(expectedByteCount - copied))
            let readCount = buffer.withUnsafeMutableBytes { bytes in
                Darwin.read(sourceDescriptor, bytes.baseAddress, requested)
            }
            if readCount < 0, errno == EINTR { continue }
            guard readCount > 0 else {
                throw ServiceError.importFailed("A required ISO asset became shorter while it was copied.")
            }
            var written = 0
            while written < readCount {
                try checkCancellationAndDeadline(deadline)
                let writeCount = buffer.withUnsafeBytes { bytes in
                    Darwin.write(
                        destinationDescriptor,
                        bytes.baseAddress!.advanced(by: written),
                        readCount - written
                    )
                }
                if writeCount < 0, errno == EINTR { continue }
                guard writeCount > 0 else {
                    throw ServiceError.importFailed("A required ISO asset could not be copied completely.")
                }
                written += writeCount
            }
            copied += Int64(readCount)
        }
        var trailingByte: UInt8 = 0
        let trailingCount = Darwin.read(sourceDescriptor, &trailingByte, 1)
        guard trailingCount == 0 else {
            throw ServiceError.importFailed("A required ISO asset grew while it was copied.")
        }
        var finalSource = stat()
        var finalDestination = stat()
        guard fstat(sourceDescriptor, &finalSource) == 0,
              fstat(destinationDescriptor, &finalDestination) == 0,
              initialSource.st_dev == finalSource.st_dev,
              initialSource.st_ino == finalSource.st_ino,
              initialSource.st_mode == finalSource.st_mode,
              initialSource.st_size == finalSource.st_size,
              initialSource.st_mtimespec.tv_sec == finalSource.st_mtimespec.tv_sec,
              initialSource.st_mtimespec.tv_nsec == finalSource.st_mtimespec.tv_nsec,
              finalDestination.st_mode & S_IFMT == S_IFREG,
              Int64(finalDestination.st_size) == expectedByteCount,
              copied == expectedByteCount else {
            throw ServiceError.importFailed("A required ISO asset changed while it was copied.")
        }
        try checkCancellationAndDeadline(deadline)
        completed = true
    }

    private func synchronizeRegularFile(at url: URL) throws {
        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            throw LibraryOperationJournalError.persistenceFailed(
                "Could not open an imported file for synchronization: \(String(cString: strerror(errno)))."
            )
        }
        defer { close(descriptor) }
        if fcntl(descriptor, F_FULLFSYNC) == 0 { return }
        let fullSyncError = errno
        guard fullSyncError == EINVAL || fullSyncError == ENOTSUP || fullSyncError == ENOTTY,
              fsync(descriptor) == 0 else {
            throw LibraryOperationJournalError.persistenceFailed(
                "Could not synchronize an imported file: \(String(cString: strerror(errno)))."
            )
        }
    }

    private func regularNonEmptyFileSize(_ url: URL, relativePath: String, root: URL) throws -> Int64 {
        _ = try PXECore.ManagedRelativePath(relativePath)
        var current = root.standardizedFileURL
        let components = relativePath.split(separator: "/").map(String.init)
        for (index, component) in components.enumerated() {
            current.appendPathComponent(component)
            var info = stat()
            guard lstat(current.path, &info) == 0,
                  info.st_mode & S_IFMT != S_IFLNK else {
                throw ServiceError.importFailed("A required ISO asset is missing or is a symbolic link.")
            }
            if index < components.count - 1 {
                guard info.st_mode & S_IFMT == S_IFDIR else {
                    throw ServiceError.importFailed("A required ISO asset path is not a directory.")
                }
            } else {
                guard info.st_mode & S_IFMT == S_IFREG, info.st_size > 0,
                      current.standardizedFileURL == url.standardizedFileURL else {
                    throw ServiceError.importFailed("A required ISO asset is not a regular non-empty file.")
                }
                return Int64(info.st_size)
            }
        }
        throw ServiceError.importFailed("A required ISO asset path is invalid.")
    }

    private func purgeExpiredRemovals(at now: Date) {
        pendingRemovals = pendingRemovals.filter { _, pending in
            guard let expiresAt = pending.preflight.expiresAt else { return false }
            return expiresAt >= now
        }
    }

    private func removalTargetOrder(_ lhs: PXECore.ImageRemovalTarget, _ rhs: PXECore.ImageRemovalTarget) -> Bool {
        removalTargetRank(lhs) < removalTargetRank(rhs)
    }

    private func removalTargetRank(_ target: PXECore.ImageRemovalTarget) -> Int {
        switch target {
        case .catalogRecord: 0
        case .sourceLocation: 1
        case .managedISOCopy: 2
        case .managedImageLocation: 3
        case .extractedAssets: 4
        case .userOwnedReferencedFile: 5
        }
    }

    private func validateManagedRemovalTarget(_ url: URL, root: URL, expectedType: mode_t) throws {
        let canonicalRoot = root.standardizedFileURL
        let candidate = url.standardizedFileURL
        let prefix = canonicalRoot.path.hasSuffix("/") ? canonicalRoot.path : canonicalRoot.path + "/"
        guard candidate.path.hasPrefix(prefix) else {
            throw ServiceError.unsafePath("A managed removal target escaped its owned root.")
        }
        var rootInfo = stat()
        guard lstat(canonicalRoot.path, &rootInfo) == 0,
              rootInfo.st_mode & S_IFMT == S_IFDIR else {
            throw ServiceError.unsafePath("A managed removal root changed type or became a symbolic link.")
        }
        var info = stat()
        guard lstat(candidate.path, &info) == 0,
              info.st_mode & S_IFMT == expectedType else {
            throw ServiceError.unsafePath("A managed removal target changed type or became a symbolic link.")
        }
    }

    nonisolated private static func createOrValidateManagedDirectory(
        _ url: URL,
        expectedOwner: uid_t,
        alternateOwner: uid_t? = nil
    ) throws {
        var before = stat()
        if lstat(url.path, &before) != 0 {
            guard errno == ENOENT else {
                throw ServiceError.invalidConfiguration(
                    "The managed library directory could not be inspected: \(String(cString: strerror(errno)))."
                )
            }
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        }
        var metadata = stat()
        let owns = { candidate in metadata.st_uid == candidate }
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              owns(expectedOwner) || alternateOwner.map(owns) == true,
              metadata.st_mode & mode_t(0o022) == 0 else {
            throw ServiceError.invalidConfiguration(
                "The managed library requires owner-controlled, non-symlink directories that are not group/world writable: " +
                "\(url.path) (owner \(metadata.st_uid), mode \(String(metadata.st_mode, radix: 8)), expected \(expectedOwner)" +
                (alternateOwner.map { " or \($0)" } ?? "") + ")"
            )
        }
    }

    private static func makeTreePrivate(_ root: URL) throws {
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [])
        var directories = [root]
        try rejectExtendedAccessControlList(at: root)
        while let url = enumerator?.nextObject() as? URL {
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0, metadata.st_uid == geteuid() else {
                throw ServiceError.invalidConfiguration("An imported managed asset has unsafe ownership.")
            }
            try rejectExtendedAccessControlList(at: url)
            switch metadata.st_mode & S_IFMT {
            case S_IFDIR:
                directories.append(url)
            case S_IFREG:
                guard metadata.st_nlink == 1, chmod(url.path, 0o600) == 0 else {
                    throw ServiceError.invalidConfiguration("An imported managed asset could not be made private.")
                }
            default:
                throw ServiceError.invalidConfiguration("An imported managed asset has an unsupported filesystem type.")
            }
        }
        for directory in directories.sorted(by: { $0.pathComponents.count > $1.pathComponents.count }) {
            guard chmod(directory.path, 0o700) == 0 else {
                throw ServiceError.invalidConfiguration("An imported managed asset directory could not be made private.")
            }
        }
    }

    private static func validateExistingManagedDirectory(_ url: URL) throws {
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == geteuid(),
              metadata.st_mode & mode_t(0o022) == 0 else {
            throw LibraryOperationJournalError.unsafeTarget(
                "A managed staging ancestor changed owner, mode, or filesystem type."
            )
        }
    }
}
