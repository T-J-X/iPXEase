import CryptoKit
import Darwin
import Foundation
import PXECore

public actor BootScriptPublisher {
    public let libraryRoot: URL
    public let trustedReaderGroupID: gid_t
    private let faultInjector: @Sendable (BootPublicationFaultPoint, URL) throws -> Void
    private let forceSnapshotCopyFallback: Bool
    private let availableCapacity: @Sendable (URL) throws -> Int64?
    public nonisolated let bootPayloadStorageBudget: BootPayloadStorageBudget?
    private let storageOwnerID: String
    private var storageHandlersRegistered = false
    private let recipeManifest: PXECore.BootRecipeManifest
    private let recipePackID: String?
    private let recipePackVersion: String?
    private let recipePackManifestSHA256: String?
    private let requireRecipePackBinding: Bool
    private let windowsWimbootURL: URL?
    private var windowsPublicationContexts: [UUID: WindowsBootPublicationContext]
    private let windowsMediaQualifications: [WindowsMediaQualification]
    private let publicationBlockReasonForFamily: @Sendable (PXECore.OperatingSystemFamily) -> PXECore.BootClientPublicationBlockReason?
    private var qualificationRecords: [PXECore.QualificationEvidenceRecord]
    private var qualificationCampaigns: [PXECore.QualificationCampaignRecord]
    private let qualificationGenerationID: UUID?
    private let qualificationDimensionsForImage: @Sendable (ManagedBootImage, UUID) -> [PXECore.QualificationEvidenceDimensions]
    private let qualificationRouteIdentityForProfile: @Sendable (
        ManagedBootImage,
        PXECore.BootProfile,
        PXECore.FirmwareMode,
        Bool,
        UUID
    ) throws -> PXECore.QualificationRouteIdentity?
    private let qualificationRuntimeIdentity: QualificationRuntimeCandidateIdentity?
    private let qualificationCaptureImageID: UUID?
    private let qualificationCaptureProfileID: UUID?
    private let qualificationCaptureFirmware: PXECore.FirmwareMode?
    private let qualificationCaptureSourceMode: PXECore.WindowsSMBProfileMode?
    private var qualificationDerivative: VerifiedWindowsServicingCandidate?
    private var qualificationDerivativeBinding: WindowsServicingQualificationDerivativeBinding?
    private var derivativeAdmissionInProgress = false
    private var publicationSourceURLs: [UUID: URL] = [:]
    /// Non-nil only while `publishCatalogue` performs one synchronous build.
    /// Actor isolation prevents another publication from observing the mode.
    private var catalogueBuildDiscoveries: [PXECore.DiscoveredLibraryImage]?
    private var catalogueBuildSources: [PXECore.LibrarySource]?
    private struct OnDemandBuildContext: Sendable {
        let catalogueGenerationID: UUID
        let capabilityRoute: String
    }
    private struct PreparedGenerationRecord: Sendable {
        let identitySHA256: String
        let selection: PreparedBootSelection
        let logicalByteCount: Int64
        var lastAccessedAt: Date
    }
    private var onDemandBuildContext: OnDemandBuildContext?
    private var preparedGenerations: [UUID: PreparedGenerationRecord] = [:]
    private var preparedGenerationPins: [UUID: Int] = [:]
    private var storageMutationInProgress = false
    private var preparedSelectionInProgress = false
    private static let maximumPreparedGenerationCount = 8

    public init(
        libraryRoot: URL,
        trustedReaderGroupID: UInt32? = nil,
        recipeManifest: PXECore.BootRecipeManifest = .builtIn,
        recipePackID: String? = nil,
        recipePackVersion: String? = nil,
        recipePackManifestSHA256: String? = nil,
        requireRecipePackBinding: Bool = false,
        windowsWimbootURL: URL? = nil,
        windowsPublicationContexts: [UUID: WindowsBootPublicationContext] = [:],
        windowsMediaQualifications: [WindowsMediaQualification] = WindowsMediaQualificationCatalog.builtIn,
        qualificationRecords: [PXECore.QualificationEvidenceRecord] = [],
        qualificationCampaigns: [PXECore.QualificationCampaignRecord] = [],
        qualificationGenerationID: UUID? = nil,
        qualificationDimensionsForImage: @escaping @Sendable (ManagedBootImage, UUID) -> [PXECore.QualificationEvidenceDimensions] = { _, _ in [] },
        qualificationRouteIdentityForProfile: @escaping @Sendable (
            ManagedBootImage,
            PXECore.BootProfile,
            PXECore.FirmwareMode,
            Bool,
            UUID
        ) throws -> PXECore.QualificationRouteIdentity? = { _, _, _, _, _ in nil },
        qualificationRuntimeIdentity: QualificationRuntimeCandidateIdentity? = nil,
        qualificationCaptureImageID: UUID? = nil,
        qualificationCaptureProfileID: UUID? = nil,
        qualificationCaptureFirmware: PXECore.FirmwareMode? = nil,
        qualificationCaptureSourceMode: PXECore.WindowsSMBProfileMode? = nil,
        bootPayloadStorageBudget: BootPayloadStorageBudget? = nil
    ) {
        let standardizedLibraryRoot = libraryRoot.standardizedFileURL
        let selectedStorageBudget = bootPayloadStorageBudget
            ?? (try? BootPayloadStorageBudget.shared(for: standardizedLibraryRoot))
        self.libraryRoot = standardizedLibraryRoot
        if let trustedReaderGroupID {
            self.trustedReaderGroupID = trustedReaderGroupID
        } else {
            var metadata = stat()
            self.trustedReaderGroupID = lstat(standardizedLibraryRoot.path, &metadata) == 0
                ? metadata.st_gid
                : getegid()
        }
        self.faultInjector = { _, _ in }
        self.forceSnapshotCopyFallback = false
        self.availableCapacity = Self.volumeAvailableCapacity
        self.bootPayloadStorageBudget = selectedStorageBudget
        self.storageOwnerID = "boot-publication:\(standardizedLibraryRoot.path)"
        self.recipeManifest = recipeManifest
        self.recipePackID = recipePackID
        self.recipePackVersion = recipePackVersion
        self.recipePackManifestSHA256 = recipePackManifestSHA256
        self.requireRecipePackBinding = requireRecipePackBinding
        self.windowsWimbootURL = windowsWimbootURL?.standardizedFileURL
        self.windowsPublicationContexts = windowsPublicationContexts
        self.windowsMediaQualifications = windowsMediaQualifications
        self.publicationBlockReasonForFamily = PXECore.BootClientPublicationPolicy.blockReason
        self.qualificationRecords = qualificationRecords
        self.qualificationCampaigns = qualificationCampaigns
        self.qualificationGenerationID = qualificationGenerationID
        self.qualificationDimensionsForImage = qualificationDimensionsForImage
        self.qualificationRouteIdentityForProfile = qualificationRouteIdentityForProfile
        self.qualificationRuntimeIdentity = qualificationRuntimeIdentity
        self.qualificationCaptureImageID = qualificationCaptureImageID
        self.qualificationCaptureProfileID = qualificationCaptureProfileID
        self.qualificationCaptureFirmware = qualificationCaptureFirmware
        self.qualificationCaptureSourceMode = qualificationCaptureSourceMode
    }

    init(
        libraryRoot: URL,
        faultInjector: @escaping @Sendable (BootPublicationFaultPoint, URL) throws -> Void,
        forceSnapshotCopyFallback: Bool = false,
        availableCapacity: @escaping @Sendable (URL) throws -> Int64? = BootScriptPublisher.volumeAvailableCapacity,
        trustedReaderGroupID: gid_t = getegid(),
        recipeManifest: PXECore.BootRecipeManifest = .builtIn,
        recipePackID: String? = nil,
        recipePackVersion: String? = nil,
        recipePackManifestSHA256: String? = nil,
        requireRecipePackBinding: Bool = false,
        windowsWimbootURL: URL? = nil,
        windowsPublicationContexts: [UUID: WindowsBootPublicationContext] = [:],
        windowsMediaQualifications: [WindowsMediaQualification] = WindowsMediaQualificationCatalog.builtIn,
        publicationBlockReasonForFamily: @escaping @Sendable (PXECore.OperatingSystemFamily) -> PXECore.BootClientPublicationBlockReason? = PXECore.BootClientPublicationPolicy.blockReason,
        qualificationRecords: [PXECore.QualificationEvidenceRecord] = [],
        qualificationCampaigns: [PXECore.QualificationCampaignRecord] = [],
        qualificationGenerationID: UUID? = nil,
        qualificationDimensionsForImage: @escaping @Sendable (ManagedBootImage, UUID) -> [PXECore.QualificationEvidenceDimensions] = { _, _ in [] },
        qualificationRouteIdentityForProfile: @escaping @Sendable (
            ManagedBootImage,
            PXECore.BootProfile,
            PXECore.FirmwareMode,
            Bool,
            UUID
        ) throws -> PXECore.QualificationRouteIdentity? = { _, _, _, _, _ in nil },
        qualificationRuntimeIdentity: QualificationRuntimeCandidateIdentity? = nil,
        qualificationCaptureImageID: UUID? = nil,
        qualificationCaptureProfileID: UUID? = nil,
        qualificationCaptureFirmware: PXECore.FirmwareMode? = nil,
        qualificationCaptureSourceMode: PXECore.WindowsSMBProfileMode? = nil,
        bootPayloadStorageBudget: BootPayloadStorageBudget? = nil
    ) {
        let standardizedLibraryRoot = libraryRoot.standardizedFileURL
        let selectedStorageBudget = bootPayloadStorageBudget
            ?? (try? BootPayloadStorageBudget.shared(for: standardizedLibraryRoot))
        self.libraryRoot = standardizedLibraryRoot
        self.faultInjector = faultInjector
        self.forceSnapshotCopyFallback = forceSnapshotCopyFallback
        self.availableCapacity = availableCapacity
        self.bootPayloadStorageBudget = selectedStorageBudget
        self.storageOwnerID = "boot-publication:\(standardizedLibraryRoot.path)"
        self.trustedReaderGroupID = trustedReaderGroupID
        self.recipeManifest = recipeManifest
        self.recipePackID = recipePackID
        self.recipePackVersion = recipePackVersion
        self.recipePackManifestSHA256 = recipePackManifestSHA256
        self.requireRecipePackBinding = requireRecipePackBinding
        self.windowsWimbootURL = windowsWimbootURL?.standardizedFileURL
        self.windowsPublicationContexts = windowsPublicationContexts
        self.windowsMediaQualifications = windowsMediaQualifications
        self.publicationBlockReasonForFamily = publicationBlockReasonForFamily
        self.qualificationRecords = qualificationRecords
        self.qualificationCampaigns = qualificationCampaigns
        self.qualificationGenerationID = qualificationGenerationID
        self.qualificationDimensionsForImage = qualificationDimensionsForImage
        self.qualificationRouteIdentityForProfile = qualificationRouteIdentityForProfile
        self.qualificationRuntimeIdentity = qualificationRuntimeIdentity
        self.qualificationCaptureImageID = qualificationCaptureImageID
        self.qualificationCaptureProfileID = qualificationCaptureProfileID
        self.qualificationCaptureFirmware = qualificationCaptureFirmware
        self.qualificationCaptureSourceMode = qualificationCaptureSourceMode
    }

    /// The current hosted runtime supplies a descriptor-backed factory result;
    /// a decoded binding or UI path cannot select a replacement boot asset.
    func setWindowsServicingQualificationDerivative(_ candidate: VerifiedWindowsServicingCandidate) async throws {
        guard qualificationDerivative == nil, !derivativeAdmissionInProgress else {
            throw WindowsServicingError.busy
        }
        derivativeAdmissionInProgress = true
        defer { derivativeAdmissionInProgress = false }
        let binding = try WindowsServicingQualificationDerivativeBinding(candidate: candidate.review)
        guard qualificationCaptureImageID == binding.imageID,
              qualificationCaptureProfileID == binding.profileID,
              qualificationCaptureFirmware == .uefiX64,
              qualificationCaptureSourceMode == .authenticatedSession else {
            throw WindowsServicingError.invalidSelection
        }
        try await candidate.validate()
        try Task.checkCancellation()
        qualificationDerivative = candidate
        qualificationDerivativeBinding = binding
    }

    private func requireDerivativeScope(catalog: ImageCatalog, profiles: [PXECore.BootProfile]?) throws {
        guard let binding = qualificationDerivativeBinding else { return }
        guard qualificationDerivative != nil,
              qualificationCaptureImageID == binding.imageID,
              qualificationCaptureProfileID == binding.profileID,
              qualificationCaptureFirmware == .uefiX64,
              qualificationCaptureSourceMode == .authenticatedSession,
              catalog.revision == binding.catalogRevision,
              let image = catalog.images.first(where: { $0.id == binding.imageID }),
              image.sha256 == binding.sourceImageSHA256, image.byteCount == binding.sourceImageByteCount,
              image.state == .ready, image.classification.family.coreFamily == .windows,
              let profiles, profiles.count == 1, let profile = profiles.first,
              profile.id == binding.profileID, profile.imageID == binding.imageID,
              profile.revision == binding.profileRevision, profile.isEnabled,
              profile.installMode == .manual, profile.windowsSMBMode == .authenticatedSession,
              profile.allowedFirmware.contains(.uefiX64) else {
            throw ServiceError.invalidConfiguration("The derived Windows boot image is restricted to its unchanged explicit test profile and installation source.")
        }
    }

    private func readinessValidator() -> BootReadinessValidator {
        BootReadinessValidator(
            manifest: recipeManifest,
            packID: recipePackID,
            packVersion: recipePackVersion,
            manifestSHA256: recipePackManifestSHA256,
            requirePackBinding: requireRecipePackBinding,
            windowsMediaQualifications: windowsMediaQualifications,
            sourceURLProvider: { [publicationSourceURLs] image in
                publicationSourceURLs[image.id]
            }
        )
    }

    private nonisolated func recipe(for image: ManagedBootImage) -> PXECore.BootRecipe? {
        guard let recipeID = image.classification.recipeID else { return nil }
        return recipeManifest.recipes.first { $0.id == recipeID }
    }

    private func catalogueBootImage(
        _ image: ManagedBootImage
    ) throws -> PXECore.BootImage {
        guard let sha256 = image.sha256 else {
            throw ServiceError.invalidConfiguration(
                "An unverified image cannot enter the boot catalogue."
            )
        }
        let architecture: PXECore.MachineArchitecture = switch image.classification.architecture {
        case .x86_64: .x86_64
        case .arm64: .arm64
        case .unknown: .unknown
        }
        let firmware = Set(image.classification.supportedFirmware.compactMap {
            value -> PXECore.FirmwareMode? in
            switch value {
            case .bios: .legacyBIOS
            case .uefiX64: .uefiX64
            case .secureBootX64: nil
            }
        }).sorted { $0.rawValue < $1.rawValue }
        let assets = try image.classification.requiredRelativePaths.map { path in
            let integrity = image.extractedAssetIntegrity?.first { $0.relativePath == path }
            let derivative = qualificationDerivativeBinding.flatMap {
                $0.imageID == image.id && path == "sources/boot.wim" ? $0 : nil
            }
            let lower = path.lowercased()
            let kind: PXECore.BootAssetKind
            if lower.contains("vmlinuz") { kind = .kernel }
            else if lower.contains("initrd") { kind = .initrd }
            else if lower.hasSuffix("boot.wim") { kind = .windowsBootWIM }
            else if lower.hasSuffix("boot.sdi") { kind = .windowsBootSDI }
            else if lower.hasSuffix("bcd") { kind = .windowsBCD }
            else { kind = .other }
            return PXECore.BootAsset(
                kind: kind,
                relativePath: try PXECore.ManagedRelativePath(
                    "Assets/\(image.id.uuidString)/\(path)"
                ),
                byteCount: derivative?.outputWIMByteCount ?? integrity?.byteCount,
                sha256: derivative?.outputWIMSHA256 ?? integrity?.sha256
            )
        }
        return PXECore.BootImage(
            id: image.id,
            displayName: image.classification.displayName,
            sourceFilename: image.originalFilename,
            sha256: sha256,
            byteCount: image.byteCount,
            importedAt: image.importedAt,
            updatedAt: image.importedAt,
            operatingSystem: PXECore.OperatingSystemDescriptor(
                family: image.classification.family.coreFamily,
                name: image.classification.displayName,
                release: image.classification.version,
                edition: image.classification.windowsMedia?.editions.joined(separator: ", "),
                architecture: architecture
            ),
            recipeID: image.classification.recipeID,
            status: .ready,
            statusMessage: image.statusMessage,
            relativeISOPath: try image.storedFilename.map {
                try PXECore.ManagedRelativePath("Images/\($0)")
            },
            assets: assets,
            supportedFirmware: firmware,
            kernelArguments: image.classification.kernelArguments,
            secureBootPolicy: .unsupported,
            assessment: image.classification.gemmaAssessment
        )
    }

    /// Refreshes the helper-authorized evidence projection without changing
    /// the explicit dimension provider. A revoked or replaced record therefore
    /// takes effect for the next publication attempt, while an incomplete
    /// context remains fail-closed.
    public func updateQualificationRecords(
        _ records: [PXECore.QualificationEvidenceRecord]
    ) {
        qualificationRecords = records
    }

    public func updateQualificationAuthority(
        records: [PXECore.QualificationEvidenceRecord],
        campaigns: [PXECore.QualificationCampaignRecord]
    ) {
        qualificationRecords = records
        qualificationCampaigns = campaigns
    }

    /// Installs a short-lived, lease-backed source projection for one
    /// publication operation. The map is actor-owned and is cleared by the
    /// runtime after activation or failure.
    public func setPublicationSourceURLs(_ values: [UUID: URL]) {
        publicationSourceURLs = values
    }

    public func hasPublicationSourceURL(for imageID: UUID) -> Bool {
        publicationSourceURLs[imageID] != nil
    }

    public func clearPublicationSourceURLs() {
        publicationSourceURLs.removeAll(keepingCapacity: true)
    }

    public func setWindowsPublicationContext(_ context: WindowsBootPublicationContext) {
        windowsPublicationContexts[context.imageID] = context
    }

    public func removeWindowsPublicationContext(for imageID: UUID) {
        windowsPublicationContexts.removeValue(forKey: imageID)
    }

    /// Replaces the complete Windows context projection from the session
    /// manager's authoritative active set. This prevents a failed concurrent
    /// selection from leaving either a stale entry or a missing survivor.
    public func replaceWindowsPublicationContexts(
        with contexts: [WindowsBootPublicationContext]
    ) {
        var replacements: [UUID: WindowsBootPublicationContext] = [:]
        for context in contexts {
            replacements[context.imageID] = context
        }
        windowsPublicationContexts = replacements
    }

    func windowsPublicationContextsSnapshot() -> [UUID: WindowsBootPublicationContext] {
        windowsPublicationContexts
    }

    /// Resolves only the sole active generation-bound core capability. Runtime
    /// composition must still bind the requesting IPv4 address to an
    /// authoritative client session before it starts preparation.
    public func activeCatalogueEntry(
        catalogueGenerationID: UUID,
        capabilityToken: String
    ) throws -> PXECore.BootCatalogueEntry {
        let store = try publicationStore()
        let selection = try store.activeCatalogueSelection(
            token: capabilityToken,
            verificationCache: BootPublicationVerificationCache()
        )
        let selectedGeneration = try store.snapshot(for: selection.generationID)
        try Self.validateWindowsDerivativeManifestAuthority(selectedGeneration.manifest,
            verifiedCaptureBinding: qualificationDerivativeBinding)
        guard selection.generationID == catalogueGenerationID else {
            throw ServiceError.invalidConfiguration(
                "The catalogue selection generation is no longer active."
            )
        }
        return selection.entry
    }

    /// Publishes menu metadata and opaque preparation capabilities only. No
    /// ISO, extracted boot payload, answer file, or SMB session artifact is
    /// read or copied by this operation.
    @discardableResult
    public func publishCatalogue(
        catalog: ImageCatalog,
        profiles: [PXECore.BootProfile],
        sources: [PXECore.LibrarySource] = [],
        discoveries: [PXECore.DiscoveredLibraryImage] = [],
        serverAddress: String,
        httpPort: Int,
        operationID: UUID? = nil
    ) throws -> BootPublication {
        guard qualificationCaptureImageID == nil else {
            throw ServiceError.invalidConfiguration(
                "Qualification capture cannot use metadata-only catalogue publication."
            )
        }
        guard discoveries.count <= PXECore.LibrarySourceScanResult.maximumImages else {
            throw ServiceError.invalidConfiguration("The folder catalogue exceeds its publication bound.")
        }
        catalogueBuildDiscoveries = discoveries
        catalogueBuildSources = sources
        defer {
            catalogueBuildDiscoveries = nil
            catalogueBuildSources = nil
        }
        return try publish(
            catalog: catalog,
            profiles: profiles,
            serverAddress: serverAddress,
            httpPort: httpPort,
            operationID: operationID,
            minimumFreeSpaceReserve: 0
        )
    }

    /// An explicitly requested, unqualified hardware-test catalogue. The
    /// immutable actor capture scope admits exactly one profile; the runtime
    /// retains the test lease and supplies the real remote client MAC later.
    /// Catalogue/on-demand manifest kinds alone do not establish qualification.
    @discardableResult
    public func publishQualificationCaptureCatalogue(
        catalog: ImageCatalog,
        profiles: [PXECore.BootProfile],
        sources: [PXECore.LibrarySource] = [],
        discoveries: [PXECore.DiscoveredLibraryImage] = [],
        serverAddress: String,
        httpPort: Int,
        operationID: UUID? = nil
    ) async throws -> BootPublication {
        try requireDerivativeScope(catalog: catalog, profiles: profiles)
        try await qualificationDerivative?.validate()
        try Task.checkCancellation()
        guard let imageID = qualificationCaptureImageID,
              let profileID = qualificationCaptureProfileID,
              let firmware = qualificationCaptureFirmware,
              qualificationCaptureSourceMode == .authenticatedSession,
              sources.isEmpty, discoveries.isEmpty,
              catalog.images.count == 1,
              let image = catalog.images.first,
              image.id == imageID, image.state == .ready,
              image.classification.family.coreFamily == .windows,
              profiles.count == 1,
              var profile = profiles.first,
              profile.id == profileID, profile.imageID == imageID,
              profile.isEnabled, profile.windowsSMBMode == .authenticatedSession,
              profile.allowedFirmware.contains(firmware) else {
            throw ServiceError.invalidConfiguration(
                "The hardware-test catalogue must match one explicit Windows profile, image, firmware and authenticated source."
            )
        }
        profile.allowedFirmware = [firmware]
        catalogueBuildDiscoveries = []
        catalogueBuildSources = []
        defer {
            catalogueBuildDiscoveries = nil
            catalogueBuildSources = nil
        }
        return try publish(
            catalog: catalog,
            profiles: [profile],
            serverAddress: serverAddress,
            httpPort: httpPort,
            operationID: operationID,
            minimumFreeSpaceReserve: 0
        )
    }

    /// Conservative capacity needed when APFS cloning is unavailable and all
    /// immutable payload snapshots must be copied. Callers should hold this in
    /// addition to their configured free-space reserve through publication.
    public nonisolated static func worstCaseSnapshotByteCount(
        for catalog: ImageCatalog,
        windowsServicingDerivative: WindowsServicingQualificationDerivativeBinding? = nil
    ) throws -> Int64 {
        var total: Int64 = 0
        for image in catalog.images where image.state == .ready {
            guard image.byteCount > 0 else {
                throw ServiceError.invalidConfiguration("Boot snapshot capacity contains an invalid ISO size.")
            }
            let (sourceTotal, sourceOverflow) = total.addingReportingOverflow(image.byteCount)
            guard !sourceOverflow else {
                throw ServiceError.invalidConfiguration("Boot snapshot capacity exceeds the supported range.")
            }
            total = sourceTotal
            for asset in image.extractedAssetIntegrity ?? [] {
                guard asset.byteCount > 0 else {
                    throw ServiceError.invalidConfiguration("Boot snapshot capacity contains an invalid asset size.")
                }
                let (assetTotal, assetOverflow) = total.addingReportingOverflow(asset.byteCount)
                guard !assetOverflow else {
                    throw ServiceError.invalidConfiguration("Boot snapshot capacity exceeds the supported range.")
                }
                total = assetTotal
            }
        }
        if let derivative = windowsServicingDerivative {
            try derivative.validate()
            guard catalog.revision == derivative.catalogRevision,
                  let image = catalog.images.first(where: { $0.id == derivative.imageID }),
                  image.state == .ready,
                  image.sha256 == derivative.sourceImageSHA256,
                  image.byteCount == derivative.sourceImageByteCount,
                  image.extractedAssetIntegrity?.contains(where: {
                      $0.relativePath == "sources/boot.wim" &&
                      $0.sha256 == derivative.inputWIMSHA256 &&
                      $0.byteCount == derivative.inputWIMByteCount
                  }) == true else {
                throw ServiceError.invalidConfiguration("Derived boot snapshot capacity must match the original verified source.")
            }
            // Keep the original conservative estimate when servicing shrinks
            // the WIM; reserve the full increase when it grows.
            let increase = max(0, derivative.outputWIMByteCount - derivative.inputWIMByteCount)
            let (withDerivative, overflow) = total.addingReportingOverflow(increase)
            guard !overflow else {
                throw ServiceError.invalidConfiguration("Derived boot snapshot capacity exceeds the supported range.")
            }
            total = withDerivative
        }
        return total
    }

    /// Returns the retained Active/Previous IDs only after fully proving that
    /// every retained route is backed by a sealed supported-schema generation-owned
    /// payload. Removal code must treat any thrown error as fail-closed.
    public func validatedSelfContainedRetainedGenerationIDs() throws -> [UUID] {
        let store = try publicationStore()
        try store.prepareRoots()
        let publicationLock = try store.acquireExclusivePublicationLock()
        defer { _ = publicationLock }
        try store.reclaimStaleStagingDirectories(olderThan: 60 * 60)
        let pointers = try store.pointerState()
        try store.restrictDataPlaneAccess(
            to: pointers.active,
            retaining: Set([pointers.previous].compactMap { $0 })
        )
        let identifiers = Set([pointers.active, pointers.previous].compactMap { $0 })
        for identifier in identifiers {
            let snapshot = try store.snapshot(for: identifier)
            try validateGeneration(
                at: snapshot.generationURL,
                expectedManifest: snapshot.manifest,
                catalog: nil,
                revalidateCatalog: false
            )
        }
        return identifiers.sorted { $0.uuidString < $1.uuidString }
    }

    /// Cold-start probe. Returns nil only when no Active/Previous pointers
    /// exist. Before validation it repairs the narrow root-mode capability so
    /// a prior interruption cannot leave Previous readable by the data plane.
    public func validatedActivePublication() throws -> BootPublication? {
        let store = try publicationStore()
        var pointers = try store.pointerState()
        guard let activeID = pointers.active else {
            guard pointers.previous == nil else {
                throw ServiceError.invalidConfiguration(
                    "A Previous boot generation exists without an Active generation."
                )
            }
            return nil
        }
        try store.prepareRoots()
        let publicationLock = try store.acquireExclusivePublicationLock()
        defer { _ = publicationLock }
        pointers = try store.pointerState()
        guard pointers.active == activeID else {
            throw ServiceError.invalidConfiguration("The Active boot generation changed during cold-start validation.")
        }
        try store.restrictDataPlaneAccess(
            to: activeID,
            retaining: Set([pointers.previous].compactMap { $0 })
        )
        let active = try store.snapshot(for: activeID)
        try validateGeneration(
            at: active.generationURL,
            expectedManifest: active.manifest,
            catalog: nil,
            revalidateCatalog: false
        )
        if let previousID = pointers.previous, previousID != activeID {
            let previous = try store.snapshot(for: previousID)
            try validateGeneration(
                at: previous.generationURL,
                expectedManifest: previous.manifest,
                catalog: nil,
                revalidateCatalog: false
            )
        }
        return BootPublication(
            generationID: activeID,
            previousGenerationID: pointers.previous,
            catalogRevision: active.manifest.catalogRevision,
            endpoint: active.manifest.endpoint,
            generationURL: active.generationURL
        )
    }

    /// Reads the immutable Active menu without hashing its payload assets.
    /// The publication lock pins one complete manifest while the caller
    /// compares its catalog input digest with the current desired state.
    public func activeMenuPublicationSnapshot(
        catalog: ImageCatalog,
        profiles: [PXECore.BootProfile],
        sources: [PXECore.LibrarySource]? = nil,
        discoveries: [PXECore.DiscoveredLibraryImage]? = nil,
        observedAt: Date = Date()
    ) throws -> PXECore.BootMenuPublicationSnapshot {
        let activePointerURL = libraryRoot
            .appendingPathComponent(BootPublicationStore.bootDirectoryName, isDirectory: true)
            .appendingPathComponent(BootPublicationStore.activePointerName)
        guard FileManager.default.fileExists(atPath: activePointerURL.path) else {
            return PXECore.BootMenuPublicationSnapshot(
                state: .none,
                observedAt: observedAt
            )
        }
        let store = try publicationStore()
        try store.prepareRoots()
        let publicationLock = try store.acquireExclusivePublicationLock()
        defer { _ = publicationLock }
        let pointers = try store.pointerState()
        guard let activeID = pointers.active else {
            return PXECore.BootMenuPublicationSnapshot(
                state: .none,
                observedAt: observedAt
            )
        }
        let active = try store.snapshot(for: activeID)
        do {
            try validateManifestRoutes(active.manifest)
        } catch {
            return PXECore.BootMenuPublicationSnapshot(
                state: .unavailable,
                generationID: active.manifest.generationID,
                catalogRevision: active.manifest.catalogRevision,
                observedAt: observedAt,
                reason: "The Active generation failed route validation."
            )
        }
        guard active.manifest.schemaVersion == BootGenerationManifest.currentSchemaVersion,
              let menuEntries = active.manifest.menuEntries,
              let timeoutMilliseconds = active.manifest.menuTimeoutMilliseconds else {
            return PXECore.BootMenuPublicationSnapshot(
                state: .unavailable,
                generationID: active.manifest.generationID,
                catalogRevision: active.manifest.catalogRevision,
                observedAt: observedAt,
                reason: "The Active generation predates immutable client-menu metadata."
            )
        }

        let desiredProfiles: [PXECore.BootProfile]? = active.manifest.profileIDs == nil ? nil : profiles
        let desiredDigest: String?
        if active.manifest.publicationKind == .catalogue {
            if let sources, let discoveries {
                desiredDigest = try {
                    catalogueBuildSources = sources
                    catalogueBuildDiscoveries = discoveries
                    defer {
                        catalogueBuildSources = nil
                        catalogueBuildDiscoveries = nil
                    }
                    return try publicationInputDigest(
                        catalog: catalog,
                        profiles: desiredProfiles
                    )
                }()
            } else {
                // A caller that did not supply folder truth cannot honestly
                // compare the complete desired catalogue input.
                desiredDigest = nil
            }
        } else {
            desiredDigest = try publicationInputDigest(
                catalog: catalog,
                profiles: desiredProfiles
            )
        }
        let entries = menuEntries.map {
            PXECore.BootMenuPublicationEntry(
                id: $0.id,
                profileID: $0.profileID,
                imageID: $0.imageID,
                title: $0.title,
                allowedFirmware: $0.allowedFirmware,
                scriptPath: $0.scriptPath.rawValue
            )
        }
        return PXECore.BootMenuPublicationSnapshot(
            state: .active,
            generationID: active.manifest.generationID,
            catalogRevision: active.manifest.catalogRevision,
            entries: entries,
            defaultEntryID: active.manifest.menuDefaultEntryID,
            timeoutMilliseconds: timeoutMilliseconds,
            catalogue: active.manifest.catalogueSnapshot,
            desiredMatchesActive: desiredDigest.map {
                $0 == active.manifest.catalogSHA256
            },
            observedAt: observedAt
        )
    }

    /// Builds and validates one complete immutable generation before atomically
    /// changing the only pointer used by boot and asset routes.
    @discardableResult
    public func publish(
        catalog: ImageCatalog,
        profiles: [PXECore.BootProfile]? = nil,
        serverAddress: String,
        httpPort: Int,
        operationID: UUID? = nil,
        minimumFreeSpaceReserve: Int64 = ImportOptions().minimumFreeSpaceReserve
    ) throws -> BootPublication {
        guard !preparedSelectionInProgress else { throw ServiceError.busy(retryAfterMilliseconds: 250) }
        try requireDerivativeScope(catalog: catalog, profiles: profiles)
        guard catalog.schemaVersion == ImageCatalog.currentSchemaVersion else {
            throw ServiceError.invalidConfiguration("The image catalog schema is unsupported for boot publication.")
        }
        let endpoint = try PXECore.HTTPServerEndpoint(
            address: PXECore.IPv4Address(serverAddress),
            port: httpPort
        )
        let store = try publicationStore()
        try store.prepareRoots()
        let publicationLock = try store.acquireExclusivePublicationLock()
        defer { _ = publicationLock }
        try store.reclaimStaleStagingDirectories(olderThan: 60 * 60)
        let initialPointers = try store.pointerState()
        try store.restrictDataPlaneAccess(
            to: initialPointers.active,
            retaining: Set([initialPointers.previous].compactMap { $0 })
        )
        let catalogSHA256 = try publicationInputDigest(catalog: catalog, profiles: profiles)
        let activeSnapshot = initialPointers.active.flatMap { try? store.snapshot(for: $0) }
        let compatiblePriorID: UUID?
        if let activeSnapshot,
           (try? validateGeneration(
                at: activeSnapshot.generationURL,
                expectedManifest: activeSnapshot.manifest,
                catalog: nil,
                revalidateCatalog: false
           )) != nil {
            compatiblePriorID = activeSnapshot.manifest.generationID
        } else {
            compatiblePriorID = nil
        }

        if let operationID,
           let activeSnapshot,
           activeSnapshot.manifest.operationID == operationID {
            let isLegacyProfileUpgrade = profiles != nil && activeSnapshot.manifest.profileIDs == nil
            guard isLegacyProfileUpgrade || (
                activeSnapshot.manifest.catalogSHA256 == catalogSHA256
                    && activeSnapshot.manifest.endpoint == endpoint
            ) else {
                throw ServiceError.invalidConfiguration(
                    "A boot publication operation ID was reused for different catalog content or endpoint."
                )
            }
            if !isLegacyProfileUpgrade {
                try validateGeneration(
                    at: activeSnapshot.generationURL,
                    expectedManifest: activeSnapshot.manifest,
                    catalog: nil,
                    revalidateCatalog: false
                )
                let safePreviousID: UUID?
                if let identifier = initialPointers.previous,
                   let previousSnapshot = try? store.snapshot(for: identifier),
                   (try? validateGeneration(
                        at: previousSnapshot.generationURL,
                        expectedManifest: previousSnapshot.manifest,
                        catalog: nil,
                        revalidateCatalog: false
                   )) != nil {
                    safePreviousID = identifier
                } else {
                    safePreviousID = nil
                }
                if safePreviousID != initialPointers.previous {
                    try store.replacePointer(named: BootPublicationStore.previousPointerName, with: nil)
                }
                var retained = Set([activeSnapshot.manifest.generationID])
                if let safePreviousID { retained.insert(safePreviousID) }
                // A prior attempt can durably activate this operation and then
                // terminate before its best-effort pruning pass. Replaying the
                // operation is the safe opportunity to finish that bounded
                // cleanup without rebuilding or re-reading live payload bytes.
                try? store.cleanupGenerations(keeping: retained)
                return BootPublication(
                    generationID: activeSnapshot.manifest.generationID,
                    previousGenerationID: safePreviousID,
                    catalogRevision: activeSnapshot.manifest.catalogRevision,
                    endpoint: activeSnapshot.manifest.endpoint,
                    generationURL: activeSnapshot.generationURL
                )
            }
        }
        let generationID: UUID
        if let qualificationGenerationID {
            generationID = qualificationGenerationID
        } else {
            generationID = UUID()
        }
        if catalogueBuildDiscoveries == nil {
            try ensureSnapshotCapacity(
                for: capacityCatalog(catalog, profiles: profiles, generationID: generationID),
                minimumFreeSpaceReserve: minimumFreeSpaceReserve
            )
        }
        let stagingURL = try store.createStagingDirectory(generationID: generationID)
        var stagingExists = true
        var committedGenerationURL: URL?
        var pointerUpdatesBegan = false

        do {
            let manifest = try buildGeneration(
                catalog: catalog,
                profiles: profiles,
                endpoint: endpoint,
                generationID: generationID,
                operationID: operationID,
                catalogSHA256: catalogSHA256,
                stagingURL: stagingURL
            )
            try faultInjector(.afterStaging, stagingURL)
            try sealGeneration(at: stagingURL)
            try faultInjector(.beforeValidation, stagingURL)
            try validateGeneration(
                at: stagingURL,
                expectedManifest: manifest,
                catalog: catalog,
                revalidateCatalog: true
            )
            try store.synchronizeGeneration(at: stagingURL)
            try faultInjector(.afterValidation, stagingURL)

            let generationURL = try store.commit(stagingURL: stagingURL, generationID: generationID)
            stagingExists = false
            committedGenerationURL = generationURL
            try faultInjector(.beforeActivation, generationURL)

            pointerUpdatesBegan = true
            try store.replacePointer(
                named: BootPublicationStore.previousPointerName,
                with: compatiblePriorID
            )
            try faultInjector(.afterPreviousPointer, generationURL)
            try store.grantDataPlaneAccess(to: generationID)
            try store.replacePointer(
                named: BootPublicationStore.activePointerName,
                with: generationID
            )
            try store.restrictDataPlaneAccess(
                to: generationID,
                retaining: Set([compatiblePriorID].compactMap { $0 })
            )
            try faultInjector(.afterActivation, generationURL)
            try faultInjector(.beforeCleanup, generationURL)

            var retained = Set([generationID])
            if let prior = compatiblePriorID { retained.insert(prior) }
            // Activation is already durable. Failure to prune an older,
            // unreferenced generation must not make callers believe the
            // publication failed while the new generation is live. A later
            // publication retries the same bounded cleanup.
            try? store.cleanupGenerations(keeping: retained)
            return BootPublication(
                generationID: generationID,
                previousGenerationID: compatiblePriorID,
                catalogRevision: catalog.revision,
                endpoint: endpoint,
                generationURL: generationURL
            )
        } catch {
            let originalError = error
            if pointerUpdatesBegan {
                do {
                    try store.restorePointers(initialPointers)
                    try store.restrictDataPlaneAccess(
                        to: initialPointers.active,
                        retaining: Set([initialPointers.previous].compactMap { $0 })
                    )
                } catch {
                    throw ServiceError.invalidConfiguration(
                        "Boot publication failed and the previous generation pointers could not be restored: \(error.localizedDescription)"
                    )
                }
            }
            do {
                if let committedGenerationURL {
                    try store.removeGeneration(at: committedGenerationURL)
                } else if stagingExists {
                    try store.removeStagingDirectory(at: stagingURL)
                }
            } catch {
                throw ServiceError.invalidConfiguration(
                    "Boot publication failed and its unactivated generation could not be removed: \(error.localizedDescription)"
                )
            }
            throw originalError
        }
    }

    /// Builds one immutable, generation-addressed serving snapshot without
    /// changing the Active catalogue pointer. The caller must first project an
    /// exact lease-backed source URL (and, for protected Windows, one exact
    /// client-bound SMB context) into this actor.
    public func publishPreparedSelection(
        catalog: ImageCatalog,
        profile selectedProfile: PXECore.BootProfile,
        catalogueGenerationID: UUID,
        capabilityRoute: String,
        clientBinding: String,
        serverAddress: String,
        httpPort: Int,
        minimumFreeSpaceReserve: Int64 = ImportOptions().minimumFreeSpaceReserve,
        now: Date = Date()
    ) async throws -> PreparedBootSelection {
        guard !preparedSelectionInProgress else { throw ServiceError.busy(retryAfterMilliseconds: 250) }
        preparedSelectionInProgress = true
        defer { preparedSelectionInProgress = false }
        let admittedDerivative = qualificationDerivative
        try requireDerivativeScope(catalog: catalog, profiles: [selectedProfile])
        try await qualificationDerivative?.validate()
        try Task.checkCancellation()
        var selectedProfile = selectedProfile
        if let captureImageID = qualificationCaptureImageID {
            guard qualificationCaptureProfileID == selectedProfile.id,
                  captureImageID == selectedProfile.imageID,
                  let firmware = qualificationCaptureFirmware,
                  qualificationCaptureSourceMode == .authenticatedSession,
                  selectedProfile.isEnabled,
                  selectedProfile.windowsSMBMode == .authenticatedSession,
                  selectedProfile.allowedFirmware.contains(firmware) else {
                throw ServiceError.invalidConfiguration(
                    "The selected profile is outside the explicit hardware-test scope."
                )
            }
            selectedProfile.allowedFirmware = [firmware]
        }
        guard clientBinding.count == 12,
              clientBinding.allSatisfy({
                  ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "f")
              }) else {
            throw ServiceError.invalidConfiguration(
                "On-demand preparation requires one authoritative lowercase MAC binding."
            )
        }
        let store = try publicationStore()
        try store.prepareRoots()
        var publicationLock: BootPublicationLock? = try store.acquireExclusivePublicationLock()
        defer { publicationLock = nil }
        let pointers = try store.pointerState()
        guard pointers.active == catalogueGenerationID else {
            throw ServiceError.invalidConfiguration(
                "The selected catalogue capability is no longer active. Reload the boot menu."
            )
        }
        let active = try store.snapshot(for: catalogueGenerationID)
        try Self.validateWindowsDerivativeManifestAuthority(active.manifest,
            verifiedCaptureBinding: qualificationDerivativeBinding)
        let admittedWindowsContexts = windowsPublicationContexts
        let admittedSourceURLs = publicationSourceURLs
        guard active.manifest.publicationKind == .catalogue,
              let entry = active.manifest.catalogueSnapshot?.entries.first(where: {
                  $0.selectionPath.map { "/\($0.rawValue)" } == capabilityRoute
              }),
              case .profile(let catalogueProfile) = entry.origin,
              let capability = entry.selectionCapability,
              capability.generationID == catalogueGenerationID,
              catalogueProfile.profileID == selectedProfile.id,
              catalogueProfile.media.imageID == selectedProfile.imageID,
              let image = catalog.images.first(where: {
                  $0.id == catalogueProfile.media.imageID
              }),
              image.state == .ready,
              image.sha256 == catalogueProfile.media.contentSHA256,
              image.byteCount == catalogueProfile.media.byteCount else {
            throw ServiceError.invalidConfiguration(
                "The opaque catalogue capability is not bound to a current verified profile."
            )
        }

        let identitySHA256 = try preparedSelectionIdentity(
            catalogueGenerationID: catalogueGenerationID,
            capability: capability,
            profile: selectedProfile,
            clientBinding: clientBinding,
            serverAddress: serverAddress,
            httpPort: httpPort
        )
        if var existing = preparedGenerations.values.first(where: {
            $0.identitySHA256 == identitySHA256
        }),
           let snapshot = try? store.snapshot(for: existing.selection.generationID),
           snapshot.manifest.publicationKind == .onDemandSelection,
           (try? validateGeneration(
               at: snapshot.generationURL,
               expectedManifest: snapshot.manifest,
               catalog: nil,
               revalidateCatalog: false
           )) != nil {
            try store.grantDataPlaneAccess(to: existing.selection.generationID)
            existing.lastAccessedAt = now
            preparedGenerations[existing.selection.generationID] = existing
            let retained = Set(preparedGenerations.keys)
                .union([pointers.previous].compactMap { $0 })
            try store.restrictDataPlaneAccess(
                to: pointers.active,
                retaining: retained,
                exposing: Set(preparedGenerations.keys)
            )
            return PreparedBootSelection(
                generationID: existing.selection.generationID,
                profileID: existing.selection.profileID,
                imageID: existing.selection.imageID,
                scriptRoute: existing.selection.scriptRoute,
                preparedPayloadSHA256: existing.selection.preparedPayloadSHA256,
                reusedPreparedGeneration: true
            )
        }

        let exactCatalog = ImageCatalog(
            schemaVersion: catalog.schemaVersion,
            revision: catalog.revision,
            images: [image]
        )
        let logicalByteCount = try Self.worstCaseSnapshotByteCount(
            for: exactCatalog, windowsServicingDerivative: qualificationDerivativeBinding
        )
        try evictPreparedGenerations(
            requiring: logicalByteCount,
            store: store,
            pointers: pointers,
            now: now
        )
        let generationID = UUID()
        var storageReservation: BootPayloadStorageReservation?
        defer {
            if let storageReservation {
                bootPayloadStorageBudget?.cancel(storageReservation)
            }
        }
        if let bootPayloadStorageBudget {
            try ensureStorageHandlers()
            storageMutationInProgress = true
            defer { storageMutationInProgress = false }
            try refreshStorageAccounting(
                store: store,
                pointers: pointers,
                now: now
            )
            // Never suspend this actor while holding a blocking flock: a
            // heartbeat can reenter and need the same publication lock.
            publicationLock = nil
            storageReservation = try await bootPayloadStorageBudget.reserve(
                ownerID: storageOwnerID,
                chargeID: generationID.uuidString.lowercased(),
                kind: .preparedGeneration,
                maximumPhysicalBytes: try storageReservationByteCount(
                    logicalByteCount
                ),
                now: now
            )
            try Task.checkCancellation()
            publicationLock = try store.acquireExclusivePublicationLock()
            try revalidatePreparedTransaction(store: store, pointers: pointers,
                activeManifest: active.manifest, windowsContexts: admittedWindowsContexts,
                sourceURLs: admittedSourceURLs, derivative: admittedDerivative)
        }
        try ensureSnapshotCapacity(
            for: exactCatalog,
            minimumFreeSpaceReserve: minimumFreeSpaceReserve
        )

        var profile = selectedProfile
        profile.isDefault = true
        let endpoint = try PXECore.HTTPServerEndpoint(
            address: PXECore.IPv4Address(serverAddress),
            port: httpPort
        )
        onDemandBuildContext = OnDemandBuildContext(
            catalogueGenerationID: catalogueGenerationID,
            capabilityRoute: capabilityRoute
        )
        defer { onDemandBuildContext = nil }
        let catalogSHA256 = try publicationInputDigest(catalog: catalog, profiles: [profile])
        let stagingURL = try store.createStagingDirectory(generationID: generationID)
        var stagingExists = true
        var committedURL: URL?
        do {
            let manifest = try buildGeneration(
                catalog: catalog,
                profiles: [profile],
                endpoint: endpoint,
                generationID: generationID,
                operationID: nil,
                catalogSHA256: catalogSHA256,
                stagingURL: stagingURL
            )
            let preparedPayloadSHA256 = try bootPublicationSHA256(
                of: stagingURL.appendingPathComponent(
                    BootPublicationStore.manifestFilename
                )
            )
            try sealGeneration(at: stagingURL)
            try validateGeneration(
                at: stagingURL,
                expectedManifest: manifest,
                catalog: catalog,
                revalidateCatalog: true
            )
            try store.synchronizeGeneration(at: stagingURL)
            if let admittedDerivative {
                // Current-library and signed-receipt checks may hash large
                // media. Keep the staged generation private while they run.
                onDemandBuildContext = nil
                publicationLock = nil
                try await admittedDerivative.validate()
                try Task.checkCancellation()
                publicationLock = try store.acquireExclusivePublicationLock()
                try revalidatePreparedTransaction(store: store, pointers: pointers,
                    activeManifest: active.manifest, windowsContexts: admittedWindowsContexts,
                    sourceURLs: admittedSourceURLs, derivative: admittedDerivative)
                onDemandBuildContext = OnDemandBuildContext(
                    catalogueGenerationID: catalogueGenerationID, capabilityRoute: capabilityRoute)
                try validateGeneration(at: stagingURL, expectedManifest: manifest,
                    catalog: catalog, revalidateCatalog: true)
            }
            try Task.checkCancellation()
            let generationURL = try store.commit(
                stagingURL: stagingURL,
                generationID: generationID
            )
            stagingExists = false
            committedURL = generationURL
            try store.grantDataPlaneAccess(to: generationID)
            let route = "/generation/\(generationID.uuidString.lowercased())"
                + "/boot/profile/\(profile.id.uuidString).ipxe"
            let selection = PreparedBootSelection(
                generationID: generationID,
                profileID: profile.id,
                imageID: image.id,
                scriptRoute: route,
                preparedPayloadSHA256: preparedPayloadSHA256,
                reusedPreparedGeneration: false
            )
            preparedGenerations[generationID] = PreparedGenerationRecord(
                identitySHA256: identitySHA256,
                selection: selection,
                logicalByteCount: logicalByteCount,
                lastAccessedAt: now
            )
            if let storageReservation, let bootPayloadStorageBudget {
                try bootPayloadStorageBudget.commit(
                    storageReservation,
                    actualPhysicalBytes: try BootPayloadStorageBudget.allocatedByteCount(
                        of: generationURL
                    ),
                    lastAccessedAt: now,
                    pinCount: preparedGenerationPins[generationID, default: 0],
                    isEvictable: false
                )
            }
            let retained = Set(preparedGenerations.keys)
                .union([pointers.previous].compactMap { $0 })
            try store.restrictDataPlaneAccess(
                to: pointers.active,
                retaining: retained,
                exposing: Set(preparedGenerations.keys)
            )
            return selection
        } catch {
            // Reacquire before removing only this transaction's private stage.
            // If the lock is unavailable, retain it for stale-stage recovery.
            if publicationLock == nil { publicationLock = try? store.acquireExclusivePublicationLock() }
            if let storageReservation {
                bootPayloadStorageBudget?.cancel(storageReservation)
            }
            preparedGenerations.removeValue(forKey: generationID)
            preparedGenerationPins.removeValue(forKey: generationID)
            bootPayloadStorageBudget?.releaseCharge(
                ownerID: storageOwnerID,
                chargeID: generationID.uuidString.lowercased()
            )
            if let committedURL, publicationLock != nil {
                try? store.removeGeneration(at: committedURL)
            } else if stagingExists, publicationLock != nil {
                try? store.removeStagingDirectory(at: stagingURL)
            }
            throw error
        }
    }

    private func revalidatePreparedTransaction(store: BootPublicationStore,
        pointers: BootPublicationPointerState, activeManifest: BootGenerationManifest,
        windowsContexts: [UUID: WindowsBootPublicationContext], sourceURLs: [UUID: URL],
        derivative: VerifiedWindowsServicingCandidate?) throws {
        guard try store.pointerState() == pointers,
              try store.snapshot(for: activeManifest.generationID).manifest == activeManifest,
              windowsPublicationContexts == windowsContexts, publicationSourceURLs == sourceURLs,
              qualificationDerivative === derivative else {
            throw ServiceError.invalidConfiguration("The selected catalogue or client-bound source changed while preparation was awaiting authority.")
        }
        try Self.validateWindowsDerivativeManifestAuthority(activeManifest,
            verifiedCaptureBinding: qualificationDerivativeBinding)
        try derivative?.validateDerivedFileIdentity()
    }

    private func preparedSelectionIdentity(
        catalogueGenerationID: UUID,
        capability: PXECore.BootCatalogueSelectionCapability,
        profile: PXECore.BootProfile,
        clientBinding: String,
        serverAddress: String,
        httpPort: Int
    ) throws -> String {
        struct Identity: Encodable {
            let catalogueGenerationID: UUID
            let capability: PXECore.BootCatalogueSelectionCapability
            let profile: PXECore.BootProfile
            let clientBinding: String
            let serverAddress: String
            let httpPort: Int
            let windowsServicingDerivative: WindowsServicingQualificationDerivativeBinding?
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(Identity(
            catalogueGenerationID: catalogueGenerationID,
            capability: capability,
            profile: profile,
            clientBinding: clientBinding,
            serverAddress: serverAddress,
            httpPort: httpPort,
            windowsServicingDerivative: qualificationDerivativeBinding
        ))
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public func retainPreparedGeneration(_ generationID: UUID) throws {
        guard preparedGenerations[generationID] != nil else {
            throw ServiceError.invalidConfiguration(
                "The prepared generation is no longer retained."
            )
        }
        preparedGenerationPins[generationID, default: 0] += 1
        bootPayloadStorageBudget?.updateCharge(
            ownerID: storageOwnerID,
            chargeID: generationID.uuidString.lowercased(),
            lastAccessedAt: Date(),
            pinCount: preparedGenerationPins[generationID, default: 0],
            isEvictable: false
        )
    }

    public func releasePreparedGeneration(_ generationID: UUID) {
        let current = preparedGenerationPins[generationID, default: 0]
        if current <= 1 { preparedGenerationPins.removeValue(forKey: generationID) }
        else { preparedGenerationPins[generationID] = current - 1 }
        guard let record = preparedGenerations[generationID] else { return }
        let stale = record.lastAccessedAt <= Date().addingTimeInterval(-2 * 60 * 60)
        bootPayloadStorageBudget?.updateCharge(
            ownerID: storageOwnerID,
            chargeID: generationID.uuidString.lowercased(),
            lastAccessedAt: record.lastAccessedAt,
            pinCount: preparedGenerationPins[generationID, default: 0],
            isEvictable: stale && preparedGenerationPins[generationID, default: 0] == 0
        )
    }

    @discardableResult
    public func evictPreparedGeneration(_ generationID: UUID) throws -> Bool {
        guard preparedGenerationPins[generationID, default: 0] == 0,
              preparedGenerations[generationID] != nil else { return false }
        let store = try publicationStore()
        let pointers = try store.pointerState()
        guard generationID != pointers.active, generationID != pointers.previous else {
            return false
        }
        try store.removeGeneration(at: store.generationURL(for: generationID))
        preparedGenerations.removeValue(forKey: generationID)
        preparedGenerationPins.removeValue(forKey: generationID)
        bootPayloadStorageBudget?.releaseCharge(
            ownerID: storageOwnerID,
            chargeID: generationID.uuidString.lowercased()
        )
        let retained = Set(preparedGenerations.keys)
            .union([pointers.previous].compactMap { $0 })
        try store.restrictDataPlaneAccess(
            to: pointers.active,
            retaining: retained,
            exposing: Set(preparedGenerations.keys)
        )
        return true
    }

    public func refreshBootPayloadStorageAccounting(now: Date = Date()) throws {
        let store = try publicationStore()
        try store.prepareRoots()
        try ensureStorageHandlers()
        try refreshStorageAccounting(
            store: store,
            pointers: try store.pointerState(),
            now: now
        )
    }

    private func ensureStorageHandlers() throws {
        guard !storageHandlersRegistered, let bootPayloadStorageBudget else { return }
        try bootPayloadStorageBudget.registerEvictor(
            ownerID: storageOwnerID
        ) { [weak self] chargeID in
            guard let self, let generationID = UUID(uuidString: chargeID) else {
                return false
            }
            return (try? await self.evictPreparedGeneration(generationID)) == true
        }
        try bootPayloadStorageBudget.registerCommittedValidator(
            ownerID: storageOwnerID
        ) { [weak self] chargeID, kind in
            guard let self, let generationID = UUID(uuidString: chargeID) else {
                return false
            }
            return await self.validateStorageGeneration(
                generationID,
                kind: kind
            )
        }
        storageHandlersRegistered = true
    }

    private func validateStorageGeneration(
        _ generationID: UUID,
        kind: BootPayloadStorageKind
    ) -> Bool {
        do {
            let store = try publicationStore()
            let pointers = try store.pointerState()
            switch kind {
            case .activeGeneration where pointers.active == generationID:
                break
            case .previousGeneration where pointers.previous == generationID:
                break
            case .preparedGeneration where preparedGenerations[generationID] != nil:
                break
            default:
                return false
            }
            let snapshot = try store.snapshot(for: generationID)
            try validateGeneration(
                at: snapshot.generationURL,
                expectedManifest: snapshot.manifest,
                catalog: nil,
                revalidateCatalog: false
            )
            return true
        } catch {
            return false
        }
    }

    private func refreshStorageAccounting(
        store: BootPublicationStore,
        pointers: BootPublicationPointerState,
        now: Date
    ) throws {
        guard let bootPayloadStorageBudget else { return }
        var charges: [BootPayloadStorageCharge] = []
        var included = Set<UUID>()
        if let active = pointers.active {
            charges.append(try storageCharge(
                generationID: active,
                kind: .activeGeneration,
                lastAccessedAt: now,
                pinCount: 1,
                isEvictable: false,
                store: store
            ))
            included.insert(active)
        }
        if let previous = pointers.previous, included.insert(previous).inserted {
            charges.append(try storageCharge(
                generationID: previous,
                kind: .previousGeneration,
                lastAccessedAt: now,
                pinCount: 1,
                isEvictable: false,
                store: store
            ))
        }
        let staleCutoff = now.addingTimeInterval(-2 * 60 * 60)
        for record in preparedGenerations.values
            where included.insert(record.selection.generationID).inserted {
            let pins = preparedGenerationPins[record.selection.generationID, default: 0]
            charges.append(try storageCharge(
                generationID: record.selection.generationID,
                kind: .preparedGeneration,
                lastAccessedAt: record.lastAccessedAt,
                pinCount: pins,
                isEvictable: !storageMutationInProgress
                    && pins == 0
                    && record.lastAccessedAt <= staleCutoff,
                store: store
            ))
        }
        try bootPayloadStorageBudget.replaceCharges(
            ownerID: storageOwnerID,
            with: charges
        )
    }

    private func storageCharge(
        generationID: UUID,
        kind: BootPayloadStorageKind,
        lastAccessedAt: Date,
        pinCount: Int,
        isEvictable: Bool,
        store: BootPublicationStore
    ) throws -> BootPayloadStorageCharge {
        try BootPayloadStorageCharge(
            ownerID: storageOwnerID,
            chargeID: generationID.uuidString.lowercased(),
            kind: kind,
            physicalBytes: BootPayloadStorageBudget.allocatedByteCount(
                of: store.generationURL(for: generationID)
            ),
            lastAccessedAt: lastAccessedAt,
            pinCount: pinCount,
            isEvictable: isEvictable
        )
    }

    private func storageReservationByteCount(_ logicalByteCount: Int64) throws -> Int64 {
        let overhead: Int64 = 16 * 1_024 * 1_024
        let (value, overflow) = logicalByteCount.addingReportingOverflow(overhead)
        guard !overflow,
              value <= (bootPayloadStorageBudget?.configuredCeilingBytes
                ?? BootPayloadStorageBudget.defaultConfiguredCeilingBytes) else {
            throw ServiceError.invalidConfiguration(
                "The selected serving generation exceeds the shared physical storage budget."
            )
        }
        return value
    }

    private func evictPreparedGenerations(
        requiring requiredBytes: Int64,
        store: BootPublicationStore,
        pointers: BootPublicationPointerState,
        now: Date
    ) throws {
        let maximumBytes = bootPayloadStorageBudget?.configuredCeilingBytes
            ?? BootPayloadStorageBudget.defaultConfiguredCeilingBytes
        guard requiredBytes > 0, requiredBytes <= maximumBytes else {
            throw ServiceError.invalidConfiguration(
                "The selected serving generation exceeds the on-demand publication budget."
            )
        }
        let staleCutoff = now.addingTimeInterval(-2 * 60 * 60)
        var used = preparedGenerations.values.reduce(Int64(0)) { partial, record in
            partial + record.logicalByteCount
        }
        let candidates = preparedGenerations.values.sorted {
            if $0.lastAccessedAt == $1.lastAccessedAt {
                return $0.selection.generationID.uuidString < $1.selection.generationID.uuidString
            }
            return $0.lastAccessedAt < $1.lastAccessedAt
        }
        for candidate in candidates {
            // A recently issued generation may still be fetching its kernel,
            // initrd, live root, or Windows payload in later HTTP requests.
            // Capacity pressure therefore fails busy instead of tearing down
            // a non-stale multi-request boot sequence.
            guard candidate.lastAccessedAt <= staleCutoff else { continue }
            guard candidate.selection.generationID != pointers.active,
                  candidate.selection.generationID != pointers.previous,
                  preparedGenerationPins[candidate.selection.generationID, default: 0] == 0 else {
                continue
            }
            try store.removeGeneration(
                at: store.generationURL(for: candidate.selection.generationID)
            )
            preparedGenerations.removeValue(forKey: candidate.selection.generationID)
            preparedGenerationPins.removeValue(forKey: candidate.selection.generationID)
            bootPayloadStorageBudget?.releaseCharge(
                ownerID: storageOwnerID,
                chargeID: candidate.selection.generationID.uuidString.lowercased()
            )
            used -= candidate.logicalByteCount
        }
        guard preparedGenerations.count < Self.maximumPreparedGenerationCount,
              used <= maximumBytes - requiredBytes else {
            throw ServiceError.invalidConfiguration(
                "The bounded on-demand publication cache is busy; retry after an active selection expires."
            )
        }
    }

    /// Restores the retained known-good generation after validating every file
    /// and asset recorded by its immutable manifest.
    @discardableResult
    public func rollbackToPreviousGeneration() throws -> BootPublication {
        guard !preparedSelectionInProgress else { throw ServiceError.busy(retryAfterMilliseconds: 250) }
        let store = try publicationStore()
        try store.prepareRoots()
        let publicationLock = try store.acquireExclusivePublicationLock()
        defer { _ = publicationLock }
        try store.reclaimStaleStagingDirectories(olderThan: 60 * 60)
        let initialPointers = try store.pointerState()
        try store.restrictDataPlaneAccess(
            to: initialPointers.active,
            retaining: Set([initialPointers.previous].compactMap { $0 })
        )
        guard let activeID = initialPointers.active,
              let previousID = initialPointers.previous,
              activeID != previousID else {
            throw ServiceError.invalidConfiguration("No distinct previous boot generation is available for rollback.")
        }
        let active = try store.snapshot(for: activeID)
        let previous = try store.snapshot(for: previousID)
        try validateGeneration(
            at: active.generationURL,
            expectedManifest: active.manifest,
            catalog: nil,
            revalidateCatalog: false
        )
        try validateGeneration(
            at: previous.generationURL,
            expectedManifest: previous.manifest,
            catalog: nil,
            revalidateCatalog: false
        )

        do {
            try store.grantDataPlaneAccess(to: previousID)
            try store.replacePointer(named: BootPublicationStore.previousPointerName, with: activeID)
            try store.replacePointer(named: BootPublicationStore.activePointerName, with: previousID)
            try store.restrictDataPlaneAccess(to: previousID, retaining: [activeID])
        } catch {
            do {
                try store.restorePointers(initialPointers)
                try store.restrictDataPlaneAccess(
                    to: initialPointers.active,
                    retaining: Set([initialPointers.previous].compactMap { $0 })
                )
            } catch {
                throw ServiceError.invalidConfiguration(
                    "Boot rollback failed and the original pointers could not be restored: \(error.localizedDescription)"
                )
            }
            throw error
        }
        return BootPublication(
            generationID: previousID,
            previousGenerationID: activeID,
            catalogRevision: previous.manifest.catalogRevision,
            endpoint: previous.manifest.endpoint,
            generationURL: previous.generationURL
        )
    }

    private func buildGeneration(
        catalog: ImageCatalog,
        profiles: [PXECore.BootProfile]?,
        endpoint: PXECore.HTTPServerEndpoint,
        generationID: UUID,
        operationID: UUID?,
        catalogSHA256: String,
        stagingURL: URL
    ) throws -> BootGenerationManifest {
        try requireDerivativeScope(catalog: catalog, profiles: profiles)
        let imageScriptsRoot = stagingURL.appendingPathComponent("Images", isDirectory: true)
        let payloadRoot = stagingURL.appendingPathComponent("Payloads", isDirectory: true)
        try createPrivateDirectory(at: imageScriptsRoot)
        try createPrivateDirectory(at: payloadRoot)

        var menuEntries: [PXECore.IPXEMenuEntry] = []
        var manifestMenuEntries: [BootGenerationMenuEntry] = []
        var scripts: [BootGenerationScript] = []
        var assets: [BootGenerationAsset] = []
        var qualificationAdmissions: [PXECore.QualificationPublicationAdmission] = []
        var catalogueSnapshot: PXECore.BootCatalogueSnapshot?
        var imageIDs: [UUID] = []
        var profileIDs: [UUID]?
        var defaultEntryID: String?
        var timeoutMilliseconds = 8_000

        if let discoveries = catalogueBuildDiscoveries {
            guard let profiles, let sources = catalogueBuildSources else {
                throw ServiceError.invalidConfiguration(
                    "Metadata-only catalogue publication requires explicit profiles and source authority."
                )
            }
            let profilePlan = try validatedProfilePlan(
                profiles,
                catalog: catalog,
                generationID: generationID
            )
            let imageByID = Dictionary(uniqueKeysWithValues: catalog.images.map { ($0.id, $0) })
            let sourceByID = Dictionary(uniqueKeysWithValues: sources.map { ($0.id, $0) })
            let profilesRoot = stagingURL.appendingPathComponent(
                "Profiles",
                isDirectory: true
            )
            var profilesRootCreated = false
            var entries: [PXECore.BootCatalogueEntry] = []
            var collectedImageIDs = Set<UUID>()
            var representedObservationIDs = Set<UUID>()
            var publishedProfileIDs: [UUID] = []
            for profile in profilePlan {
                guard let image = imageByID[profile.imageID],
                      image.state == .ready,
                      let contentSHA256 = image.sha256,
                      contentSHA256.count == 64,
                      contentSHA256.allSatisfy({ $0.isHexDigit && !$0.isUppercase }),
                      image.byteCount > 0,
                      recipe(for: image)?.readinessTier == .ready
                        || (recipe(for: image)?.id == WindowsMediaQualificationResolver.inspectedRecipeID
                            && image.classification.windowsMedia?.inspectedSource != nil
                            && WindowsMediaQualificationResolver.resolve(
                                image: image,
                                historicalQualifications: windowsMediaQualifications
                            ) != nil) else { continue }
                let coreImage = try catalogueBootImage(image)
                let media: PXECore.BootCatalogueVerifiedMediaIdentity
                let sourceIsCurrentlyAvailable: Bool
                if image.storedFilename != nil {
                    media = try PXECore.BootCatalogueVerifiedMediaIdentity(managedImage: coreImage)
                    sourceIsCurrentlyAvailable = true
                } else {
                    guard let observation = discoveries.first(where: { candidate in
                        guard let identity = candidate.identity else { return false }
                        return identity.state == .attached
                            && identity.canonicalImageID == image.id
                            && identity.contentSHA256 == contentSHA256
                            && identity.verifiedByteCount == image.byteCount
                    }), let source = sourceByID[observation.sourceID] else {
                        continue
                    }
                    media = try PXECore.BootCatalogueVerifiedMediaIdentity(
                        imageID: image.id,
                        authority: .attachedSource(
                            sourceID: source.id,
                            observationID: observation.id,
                            sourceRevision: source.revision
                        ),
                        contentSHA256: contentSHA256,
                        byteCount: image.byteCount
                    )
                    representedObservationIDs.insert(observation.id)
                    sourceIsCurrentlyAvailable = source.isEnabled
                        && !source.isAccessReleased
                        && source.availability == .available
                        && observation.availability == .available
                }
                let reference = try PXECore.BootCatalogueProfileReference(
                    profile: profile,
                    image: coreImage,
                    media: media
                )
                let token = SHA256.hash(data: Data(
                    "\(generationID.uuidString.lowercased()):\(profile.id.uuidString.lowercased()):\(UUID().uuidString.lowercased())".utf8
                )).map { String(format: "%02x", $0) }.joined()
                let capability = sourceIsCurrentlyAvailable
                    ? try PXECore.BootCatalogueSelectionCapability(
                        generationID: generationID,
                        token: token
                    )
                    : nil
                let cacheState: PXECore.BootCatalogueCacheState = sourceIsCurrentlyAvailable
                    ? .unloaded
                    : .unavailable(reason: "The verified source is not currently available.")
                let entry = try PXECore.BootCatalogueEntry(
                    profile: reference,
                    title: captureTitle(for: profile),
                    subtitle: captureSubtitle(for: image),
                    cacheState: cacheState,
                    selectionCapability: capability
                )
                entries.append(entry)
                publishedProfileIDs.append(profile.id)
                if collectedImageIDs.insert(image.id).inserted { imageIDs.append(image.id) }
                if let capability {
                    if !profilesRootCreated {
                        try createPrivateDirectory(at: profilesRoot)
                        profilesRootCreated = true
                    }
                    let route = "/\(capability.selectionPath.rawValue)"
                    let relativePath = "Profiles/selection-\(capability.token).ipxe"
                    let fallback = try PXECore.BootCatalogueIPXERenderer.renderSelection(
                        endpoint: endpoint,
                        entry: entry,
                        outcome: .unavailable(
                            reason: "The on-demand preparation service is unavailable."
                        )
                    )
                    scripts.append(try writeScript(
                        fallback,
                        route: route,
                        relativePath: relativePath,
                        generationRoot: stagingURL
                    ))
                    let legacyEntry = try PXECore.IPXEMenuEntry(
                        id: entry.id,
                        title: entry.title,
                        subtitle: entry.subtitle,
                        allowedFirmware: entry.allowedFirmware,
                        scriptPath: capability.selectionPath
                    )
                    menuEntries.append(legacyEntry)
                    manifestMenuEntries.append(BootGenerationMenuEntry(
                        entry: legacyEntry,
                        profileID: profile.id,
                        imageID: image.id
                    ))
                }
                if qualificationCaptureImageID == nil,
                   publicationBlockReasonForFamily(image.classification.family.coreFamily) != nil {
                    for firmware in profile.allowedFirmware {
                        guard let admission = try qualificationAdmission(
                            for: profile,
                            image: image,
                            firmware: firmware,
                            generationID: generationID
                        ) else {
                            throw ServiceError.invalidConfiguration(
                                "A catalogue profile lost its qualification admission during publication."
                            )
                        }
                        qualificationAdmissions.append(admission)
                    }
                }
                if profile.isDefault {
                    defaultEntryID = entry.id
                    timeoutMilliseconds = profile.timeoutSeconds * 1_000
                }
            }

            // Every unrepresented folder observation remains visible and
            // disabled. Only the exact fingerprint- and source-revision-bound
            // discovery inspection may place it in Windows/Linux; canonical
            // image classification and filenames are not discovery authority.
            for (index, observation) in discoveries.sorted(by: {
                let order = $0.filename.localizedCaseInsensitiveCompare($1.filename)
                return order == .orderedSame
                    ? $0.id.uuidString < $1.id.uuidString
                    : order == .orderedAscending
            }).enumerated() {
                guard !representedObservationIDs.contains(observation.id) else { continue }
                let inspection = observation.discoveryInspection
                let category: PXECore.BootCatalogueCategory
                if inspection.state == .inspected,
                   inspection.sourceRevision == sourceByID[observation.sourceID]?.revision,
                   inspection.observationFingerprintSHA256
                    == observation.observationFingerprintSHA256 {
                    category = switch inspection.family {
                    case .windows: .windows
                    case .linux: .linux
                    case .unknown, nil: .needsReview
                    }
                } else {
                    category = .needsReview
                }
                let discovery = try PXECore.BootCatalogueDiscoveryReference(
                    observation: observation,
                    category: category,
                    sortOrder: 5_000 + index
                )
                entries.append(try PXECore.BootCatalogueEntry(
                    discovery: discovery,
                    title: observation.filename,
                    subtitle: "Add/verify in IPXease"
                ))
            }
            profileIDs = publishedProfileIDs
            catalogueSnapshot = try PXECore.BootCatalogueSnapshot(
                generationID: generationID,
                revision: catalog.revision,
                entries: entries
            )
        } else if let profiles {
            var activeProfiles = try validatedProfilePlan(
                profiles,
                catalog: catalog,
                generationID: generationID
            )
            if let qualificationCaptureImageID {
                activeProfiles = activeProfiles.filter { $0.imageID == qualificationCaptureImageID }
                if let qualificationCaptureProfileID {
                    activeProfiles = activeProfiles.filter { $0.id == qualificationCaptureProfileID }
                    guard activeProfiles.count == 1,
                          qualificationCaptureFirmware.map({ activeProfiles[0].allowedFirmware.contains($0) }) ?? true else {
                        throw ServiceError.invalidConfiguration(
                            "Qualification capture profile is not exactly one enabled profile for the selected image and firmware."
                        )
                    }
                } else if qualificationCaptureFirmware == .legacyBIOS {
                    // A SeaBIOS capture has no firmware menu-selection phase:
                    // the legacy capture menu chains one generated script.
                    // Publish only that temporary capture target so every
                    // generated route is represented by the menu and the
                    // durable multi-profile catalog remains untouched.
                    let biosProfiles = activeProfiles.filter {
                        $0.allowedFirmware.contains(.legacyBIOS)
                    }
                    activeProfiles = [
                        biosProfiles.first(where: \.isDefault) ?? biosProfiles.first
                    ].compactMap { $0 }
                }
            }
            let profilePlan = activeProfiles
            profileIDs = profilePlan.map(\.id)
            if !profilePlan.isEmpty {
                try createPrivateDirectory(
                    at: stagingURL.appendingPathComponent("Profiles", isDirectory: true)
                )
            }
            let imageByID = Dictionary(uniqueKeysWithValues: catalog.images.map { ($0.id, $0) })
            var collectedImageIDs: Set<UUID> = []
            for profile in profilePlan {
                guard let image = imageByID[profile.imageID] else {
                    throw ServiceError.invalidConfiguration("A boot profile references a missing image.")
                }
                // Profile configuration and client-menu qualification are
                // separate gates. An enabled Windows profile may be retained
                // for local or qualification use while its image is still
                // excluded from the durable production menu.
                let readiness = readinessValidator().assess(
                    image: image,
                    libraryRoot: libraryRoot,
                    endpoint: endpoint,
                    requireRecordedIntegrity: true
                )
                let windowsSourceMode: PXECore.WindowsSMBProfileMode? =
                    (image.classification.family == .windows10 || image.classification.family == .windows11)
                    ? (qualificationCaptureSourceMode ?? profile.windowsSMBMode)
                    : nil
                if windowsSourceMode == .guestLabNonQualifying {
                    throw ServiceError.invalidConfiguration(
                        "Guest/no-password Windows source mode cannot be published."
                    )
                }
                let windowsContext = try windowsPublicationContext(
                    for: image,
                    endpoint: endpoint,
                    sourceMode: windowsSourceMode ?? .authenticatedSession
                )
                let resolvedSetupPayload = try resolvedSetupPayload(
                    for: profile,
                    image: image
                )
                let entryID = "profile-\(profile.id.uuidString.lowercased())"
                let unattendedAssets = try collectUnattendedAssets(
                    for: profile,
                    generationRoot: stagingURL
                )
                let driverResources = try collectWindowsDriverPublicationAssets(
                    for: image,
                    profile: profile,
                    context: windowsContext,
                    sourceMode: windowsSourceMode,
                    generationRoot: stagingURL
                )
                guard readiness.isReady,
                      let bootEntry = try BootImageScriptFactory.makeBootEntry(
                          image,
                          endpoint: endpoint,
                          libraryRoot: libraryRoot,
                          id: entryID,
                          title: captureTitle(for: profile),
                          kernelArguments: profile.kernelArguments,
                          recipe: recipe(for: image),
                          unattended: profile.installMode == .automated,
                          unattendedProfileID: profile.installMode == .automated ? profile.id : nil,
                          windowsSetupProfileID: windowsSourceMode != nil && resolvedSetupPayload != nil
                              ? profile.id
                              : nil,
                          windowsSourceMode: windowsSourceMode ?? .authenticatedSession,
                          windowsDriverFiles: driverResources.files,
                          windowsInstallScriptProfileID: driverResources.installScriptProfileID
                      ) else {
                    throw ServiceError.invalidConfiguration(
                        "Boot profile \(profile.name) does not resolve to a publishable Ready image."
                    )
                }
                assets.append(contentsOf: unattendedAssets)
                assets.append(contentsOf: driverResources.assets)
                if collectedImageIDs.insert(image.id).inserted {
                    assets.append(contentsOf: try collectAssets(
                        for: image,
                        generationRoot: stagingURL,
                        publishSourceISO: windowsSourceMode != .authenticatedSession
                    ))
                    if let windowsSourceMode {
                        switch windowsSourceMode {
                        case .notRequired:
                            assets.append(contentsOf: try collectWindowsLocalPublicationAssets(
                                for: image,
                                unattendedPayload: resolvedSetupPayload,
                                unattendedProfileID: resolvedSetupPayload == nil ? nil : profile.id,
                                installMode: profile.installMode,
                                generationRoot: stagingURL
                            ))
                        case .authenticatedSession:
                            guard let windowsContext else {
                                throw ServiceError.invalidConfiguration(
                                    "A Windows profile using authenticated SMB has no live install-session context."
                                )
                            }
                            assets.append(contentsOf: try collectWindowsPublicationAssets(
                                for: image,
                                context: windowsContext,
                                unattendedPayload: resolvedSetupPayload,
                                unattendedProfileID: resolvedSetupPayload == nil ? nil : profile.id,
                                installMode: profile.installMode,
                                generationRoot: stagingURL
                            ))
                        case .guestLabNonQualifying:
                            throw ServiceError.invalidConfiguration(
                                "Guest/no-password Windows source mode cannot be published."
                            )
                        }
                    }
                    imageIDs.append(image.id)
                } else if let setupPayload = resolvedSetupPayload,
                          let windowsSourceMode {
                    // Base image assets are shared by profiles, but the
                    // answer file is profile-bound. A manual profile can be
                    // encountered before an unattended profile for the same
                    // ISO; collect the latter's unique asset explicitly.
                    switch windowsSourceMode {
                    case .notRequired, .authenticatedSession:
                        assets.append(try collectWindowsSetupAnswerAsset(
                            for: image,
                            profileID: profile.id,
                            payload: setupPayload,
                            installMode: profile.installMode,
                            generationRoot: stagingURL
                        ))
                    case .guestLabNonQualifying:
                        throw ServiceError.invalidConfiguration(
                            "Guest/no-password Windows source mode cannot be published."
                        )
                    }
                }
                let filename = "\(profile.id.uuidString).ipxe"
                let relativePath = "Profiles/\(filename)"
                let route = "/boot/profile/\(filename)"
                scripts.append(try writeScript(
                    routedScript(
                        PXECore.IPXEScriptRenderer.renderBootScript(endpoint: endpoint, entry: bootEntry),
                        endpoint: endpoint,
                        generationID: generationID
                    ),
                    route: route,
                    relativePath: relativePath,
                    generationRoot: stagingURL
                ))
                let menuEntry = try PXECore.IPXEMenuEntry(
                    id: entryID,
                    title: captureTitle(for: profile),
                    subtitle: captureSubtitle(for: image),
                    allowedFirmware: profile.allowedFirmware,
                    scriptPath: PXECore.ManagedRelativePath("boot/profile/\(filename)")
                )
                menuEntries.append(menuEntry)
                manifestMenuEntries.append(BootGenerationMenuEntry(
                    entry: menuEntry,
                    profileID: profile.id,
                    imageID: image.id
                ))
                if qualificationCaptureImageID == nil,
                   publicationBlockReasonForFamily(image.classification.family.coreFamily) != nil {
                    for firmware in profile.allowedFirmware {
                        guard let admission = try qualificationAdmission(
                            for: profile,
                            image: image,
                            firmware: firmware,
                            generationID: generationID
                        ) else {
                            throw ServiceError.invalidConfiguration(
                                "A profile qualification admission changed while its immutable generation was built."
                            )
                        }
                        qualificationAdmissions.append(admission)
                    }
                }
                if profile.isDefault {
                    defaultEntryID = entryID
                    timeoutMilliseconds = profile.timeoutSeconds * 1_000
                }
            }
            if qualificationCaptureImageID != nil,
               defaultEntryID == nil,
               let firstCaptureEntry = menuEntries.first {
                // A capture may intentionally narrow the durable profile set to
                // an image whose profiles are not the durable default. Select a
                // temporary bounded entry so the legacy capture menu can chain
                // to the generated profile script without changing metadata.
                defaultEntryID = firstCaptureEntry.id
            }
        } else {
            for image in catalog.images.sorted(by: { $0.id.uuidString < $1.id.uuidString }) where image.state == .ready {
                if let qualificationCaptureImageID, image.id != qualificationCaptureImageID { continue }
                guard publicationBlockReason(for: image, generationID: generationID) == nil else { continue }
                let readiness = readinessValidator().assess(
                    image: image,
                    libraryRoot: libraryRoot,
                    endpoint: endpoint,
                    requireRecordedIntegrity: true
                )
                let windowsContext = try windowsPublicationContext(
                    for: image,
                    endpoint: endpoint,
                    sourceMode: .authenticatedSession
                )
                guard readiness.isReady,
                      let bootEntry = try BootImageScriptFactory.makeBootEntry(
                          image,
                          endpoint: endpoint,
                          libraryRoot: libraryRoot,
                          recipe: recipe(for: image)
                      ) else { continue }

                let imageAssets = try collectAssets(
                    for: image,
                    generationRoot: stagingURL,
                    publishSourceISO: windowsContext == nil
                )
                let script = try PXECore.IPXEScriptRenderer.renderBootScript(endpoint: endpoint, entry: bootEntry)
                let filename = "\(image.id.uuidString).ipxe"
                let relativePath = "Images/\(filename)"
                let route = "/boot/image/\(filename)"
                scripts.append(try writeScript(
                    routedScript(script, endpoint: endpoint, generationID: generationID),
                    route: route,
                    relativePath: relativePath,
                    generationRoot: stagingURL
                ))
                assets.append(contentsOf: imageAssets)
                if let windowsContext {
                    assets.append(contentsOf: try collectWindowsPublicationAssets(
                        for: image,
                        context: windowsContext,
                        generationRoot: stagingURL
                    ))
                }
                imageIDs.append(image.id)
                let menuEntry = try PXECore.IPXEMenuEntry(
                    id: "image-\(image.id.uuidString.lowercased())",
                    title: image.classification.displayName,
                    subtitle: image.classification.version,
                    allowedFirmware: (qualificationCaptureFirmware.map { [$0] } ?? image.classification.supportedFirmware.compactMap { firmware in
                        switch firmware {
                        case .bios: PXECore.FirmwareMode.legacyBIOS
                        case .uefiX64, .secureBootX64: PXECore.FirmwareMode.uefiX64
                        }
                    }).sorted { $0.rawValue < $1.rawValue },
                    scriptPath: PXECore.ManagedRelativePath("boot/image/\(filename)")
                )
                menuEntries.append(menuEntry)
                manifestMenuEntries.append(BootGenerationMenuEntry(
                    entry: menuEntry,
                    imageID: image.id
                ))
            }
            defaultEntryID = menuEntries.first?.id
        }

        let menu: String
        if let catalogueSnapshot {
            menu = try PXECore.BootCatalogueIPXERenderer.renderMenu(
                endpoint: endpoint,
                catalogue: catalogueSnapshot,
                fallbackTimeoutMilliseconds: timeoutMilliseconds
            )
        } else if qualificationCaptureImageID != nil,
           qualificationCaptureFirmware == .legacyBIOS {
            menu = try PXECore.IPXEScriptRenderer.renderLegacyCaptureMenu(
                endpoint: endpoint,
                entries: menuEntries,
                defaultEntryID: defaultEntryID
            )
        } else {
            menu = try PXECore.IPXEScriptRenderer.renderMenu(
                endpoint: endpoint,
                entries: menuEntries,
                title: "IPXease",
                defaultEntryID: defaultEntryID,
                timeoutMilliseconds: timeoutMilliseconds
            )
        }
        scripts.append(try writeScript(
            routedScript(menu, endpoint: endpoint, generationID: generationID),
            route: "/boot/menu.ipxe",
            relativePath: "menu.ipxe",
            generationRoot: stagingURL
        ))
        scripts.sort { $0.route < $1.route }
        assets.sort { $0.route < $1.route }
        qualificationAdmissions.sort { lhs, rhs in
            if lhs.profileID != rhs.profileID {
                return lhs.profileID.uuidString < rhs.profileID.uuidString
            }
            if lhs.campaignID != rhs.campaignID {
                return lhs.campaignID.uuidString < rhs.campaignID.uuidString
            }
            return lhs.routeIdentitySHA256 < rhs.routeIdentitySHA256
        }
        imageIDs.sort { $0.uuidString < $1.uuidString }
        try requireUniqueRoutes(scripts: scripts, assets: assets)

        let manifest = BootGenerationManifest(
            schemaVersion: BootGenerationManifest.currentSchemaVersion,
            generationID: generationID,
            operationID: operationID,
            createdAt: Date(),
            catalogSchemaVersion: catalog.schemaVersion,
            catalogRevision: catalog.revision,
            catalogSHA256: catalogSHA256,
            endpoint: endpoint,
            imageIDs: imageIDs,
            profileIDs: profileIDs,
            menuEntries: manifestMenuEntries,
            menuDefaultEntryID: defaultEntryID,
            menuTimeoutMilliseconds: timeoutMilliseconds,
            publicationKind: catalogueBuildDiscoveries != nil
                ? .catalogue
                : onDemandBuildContext != nil
                    ? .onDemandSelection
                    : qualificationCaptureImageID == nil ? .normal : .qualificationCapture,
            qualificationRequiredProfileIDs: Array(Set(qualificationAdmissions.map(\.profileID)))
                .sorted { $0.uuidString < $1.uuidString },
            qualificationAdmissions: qualificationAdmissions,
            catalogueSnapshot: catalogueSnapshot,
            windowsServicingDerivative: qualificationDerivativeBinding,
            scripts: scripts,
            assets: assets
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let manifestData = try encoder.encode(manifest)
        try writePrivateFile(
            manifestData,
            to: stagingURL.appendingPathComponent(BootPublicationStore.manifestFilename)
        )
        let manifestDigest = SHA256.hash(data: manifestData)
            .map { String(format: "%02x", $0) }
            .joined() + "\n"
        try writePrivateFile(
            Data(manifestDigest.utf8),
            to: stagingURL.appendingPathComponent(BootPublicationStore.manifestDigestFilename)
        )
        return manifest
    }

    private func publicationInputDigest(
        catalog: ImageCatalog,
        profiles: [PXECore.BootProfile]?
    ) throws -> String {
        struct PublicationInput: Encodable {
            var catalog: ImageCatalog
            var profiles: [PXECore.BootProfile]?
            var qualificationRecords: [PXECore.QualificationEvidenceRecord]
            var qualificationCampaigns: [PXECore.QualificationCampaignRecord]
            var catalogueOnly: Bool
            var sources: [PXECore.LibrarySource]
            var discoveries: [PXECore.DiscoveredLibraryImage]
            var catalogueGenerationID: UUID?
            var capabilityRoute: String?
            var windowsServicingDerivative: WindowsServicingQualificationDerivativeBinding?
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(PublicationInput(
            catalog: catalog,
            profiles: profiles,
            qualificationRecords: qualificationRecords.sorted { $0.id.uuidString < $1.id.uuidString },
            qualificationCampaigns: qualificationCampaigns.sorted { $0.id.uuidString < $1.id.uuidString },
            catalogueOnly: catalogueBuildDiscoveries != nil,
            sources: (catalogueBuildSources ?? []).sorted { $0.id.uuidString < $1.id.uuidString },
            discoveries: (catalogueBuildDiscoveries ?? []).sorted { lhs, rhs in
                if lhs.sourceID != rhs.sourceID { return lhs.sourceID.uuidString < rhs.sourceID.uuidString }
                return lhs.id.uuidString < rhs.id.uuidString
            },
            catalogueGenerationID: onDemandBuildContext?.catalogueGenerationID,
            capabilityRoute: onDemandBuildContext?.capabilityRoute,
            windowsServicingDerivative: qualificationDerivativeBinding
        ))
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func validatedProfilePlan(
        _ profiles: [PXECore.BootProfile],
        catalog: ImageCatalog,
        generationID: UUID
    ) throws -> [PXECore.BootProfile] {
        guard profiles.count <= 10_000,
              Set(profiles.map(\.id)).count == profiles.count else {
            throw ServiceError.invalidConfiguration("The boot profile catalog is duplicated or exceeds its bound.")
        }
        let images = Dictionary(uniqueKeysWithValues: catalog.images.map { ($0.id, $0) })
        let enabled = profiles.filter(\.isEnabled).sorted {
            if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
            let nameOrder = $0.name.localizedCaseInsensitiveCompare($1.name)
            if nameOrder != .orderedSame { return nameOrder == .orderedAscending }
            return $0.id.uuidString < $1.id.uuidString
        }
        let configuredDefaultCount = enabled.filter(\.isDefault).count
        let captureScoped = qualificationCaptureImageID != nil
        guard configuredDefaultCount <= 1,
              captureScoped || configuredDefaultCount == (enabled.isEmpty ? 0 : 1) else {
            throw ServiceError.invalidConfiguration(
                "Enabled boot profiles must contain exactly one default entry."
            )
        }
        for profile in profiles {
            try profile.validateForPersistence()
        }
        var eligible: [PXECore.BootProfile] = []
        for profile in enabled {
            guard let image = images[profile.imageID] else {
                throw ServiceError.invalidConfiguration("A boot profile references a missing image.")
            }
            if let reason = BootInstallPublicationPolicy.configurationBlockReason(for: profile) {
                throw ServiceError.invalidConfiguration(reason.serviceMessage)
            }
            guard profile.customScript == nil else {
                throw ServiceError.invalidConfiguration(
                    "Custom iPXE profile scripts are not enabled in the production publisher."
                )
            }
            // A profile can remain enabled in durable metadata after a later
            // recipe/integrity/source reconciliation demotes its image. New
            // enabled non-Ready mutations are rejected by CatalogMetadataStore,
            // but an already-active profile must be omitted here so a retry can
            // publish a reduced (or empty) generation and revoke its old route.
            guard image.state == .ready else { continue }
            let supported = Set(image.classification.supportedFirmware.compactMap { firmware -> PXECore.FirmwareMode? in
                switch firmware {
                case .bios: .legacyBIOS
                case .uefiX64, .secureBootX64: .uefiX64
                }
            })
            guard Set(profile.allowedFirmware).isSubset(of: supported) else {
                throw ServiceError.invalidConfiguration(
                    "A boot profile enables firmware that its image has not validated."
                )
            }
            if captureScoped || publicationBlockReasonForFamily(image.classification.family.coreFamily) == nil {
                eligible.append(profile)
                continue
            }
            var admittedProfile = profile
            admittedProfile.allowedFirmware = try profile.allowedFirmware.filter { firmware in
                try qualificationAdmission(
                    for: profile,
                    image: image,
                    firmware: firmware,
                    generationID: generationID
                ) != nil
            }
            guard !admittedProfile.allowedFirmware.isEmpty else { continue }
            eligible.append(admittedProfile)
        }
        if !eligible.isEmpty, !eligible.contains(where: \.isDefault) {
            eligible[0].isDefault = true
        }
        return eligible
    }

    private func capacityCatalog(
        _ catalog: ImageCatalog,
        profiles: [PXECore.BootProfile]?,
        generationID: UUID
    ) throws -> ImageCatalog {
        let imageIDs: Set<UUID>
        if let profiles {
            imageIDs = Set(try validatedProfilePlan(
                profiles,
                catalog: catalog,
                generationID: generationID
            ).map(\.imageID))
        } else {
            imageIDs = Set(catalog.images.lazy.filter {
                $0.state == .ready && self.publicationBlockReason(for: $0, generationID: generationID) == nil
            }.map(\.id))
        }
        return ImageCatalog(
            schemaVersion: catalog.schemaVersion,
            revision: catalog.revision,
            images: catalog.images.filter { imageIDs.contains($0.id) }
        )
    }

    private func publicationBlockReason(
        for image: ManagedBootImage,
        generationID: UUID
    ) -> PXECore.BootClientPublicationBlockReason? {
        let family = image.classification.family.coreFamily
        if qualificationCaptureImageID == image.id, (family == .ubuntu || family == .windows) {
            return nil
        }
        guard let staticReason = publicationBlockReasonForFamily(family) else { return nil }
        guard !qualificationRecords.isEmpty else { return staticReason }
        return PXECore.BootClientPublicationPolicy.blockReason(
            for: family,
            qualificationRecords: qualificationRecords,
            dimensions: qualificationDimensionsForImage(image, generationID),
            now: Date()
        )
    }

    private func qualificationAdmission(
        for profile: PXECore.BootProfile,
        image: ManagedBootImage,
        firmware: PXECore.FirmwareMode,
        generationID: UUID,
        now: Date = Date()
    ) throws -> PXECore.QualificationPublicationAdmission? {
        let supportedFirmware = Set(image.classification.supportedFirmware)
        let secureBoot = firmware == .uefiX64
            && supportedFirmware.contains(.secureBootX64)
            && !supportedFirmware.contains(.uefiX64)
        let explicitIdentity = try qualificationRouteIdentityForProfile(
            image,
            profile,
            firmware,
            secureBoot,
            generationID
        )
        let identity: PXECore.QualificationRouteIdentity?
        if let explicitIdentity {
            identity = explicitIdentity
        } else if let qualificationRuntimeIdentity {
            identity = try QualificationPublicationContext.acceptedRouteIdentity(
                for: image,
                profile: profile,
                firmware: firmware,
                secureBoot: secureBoot,
                activeRecipeManifestSHA256: recipePackManifestSHA256,
                runtimeIdentity: qualificationRuntimeIdentity,
                records: qualificationRecords,
                campaigns: qualificationCampaigns,
                now: now
            )
        } else {
            identity = nil
        }
        guard let identity else { return nil }
        return PXECore.QualificationCampaignAdmissionPolicy.admission(
            for: identity,
            publicationGenerationID: generationID,
            records: qualificationRecords,
            campaigns: qualificationCampaigns,
            now: now
        )
    }

    private func captureTitle(for profile: BootProfile) -> String {
        if qualificationDerivativeBinding?.profileID == profile.id { return "Test derived: \(profile.name)" }
        return qualificationCaptureProfileID == profile.id ? "Test: \(profile.name)" : profile.name
    }

    private func captureSubtitle(for image: ManagedBootImage) -> String? {
        qualificationDerivativeBinding?.imageID == image.id
            ? "Serviced boot WIM — unqualified; original installation source"
            : image.classification.version
    }

    private func ensureSnapshotCapacity(
        for catalog: ImageCatalog,
        minimumFreeSpaceReserve: Int64
    ) throws {
        let snapshotBytes = try Self.worstCaseSnapshotByteCount(
            for: catalog, windowsServicingDerivative: qualificationDerivativeBinding
        )
        let (required, overflow) = snapshotBytes.addingReportingOverflow(max(0, minimumFreeSpaceReserve))
        guard !overflow else {
            throw ServiceError.invalidConfiguration("Boot publication capacity exceeds the supported range.")
        }
        if let available = try availableCapacity(libraryRoot), available < required {
            throw ServiceError.invalidConfiguration(
                "Not enough free space to publish immutable boot payloads while preserving the configured reserve."
            )
        }
    }

    private nonisolated static func volumeAvailableCapacity(at root: URL) throws -> Int64? {
        try root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
    }

    private func collectAssets(
        for image: ManagedBootImage,
        generationRoot: URL,
        publishSourceISO: Bool = true
    ) throws -> [BootGenerationAsset] {
        var result: [BootGenerationAsset] = []
        let sourceURL: URL
        if let projected = publicationSourceURLs[image.id] {
            sourceURL = projected
        } else if let storedFilename = image.storedFilename {
            sourceURL = libraryRoot.appendingPathComponent("Images/\(storedFilename)")
        } else {
            throw ServiceError.invalidConfiguration(
                "Referenced-only media cannot be included in a boot generation before explicit preparation."
            )
        }
        try validateRegularFile(
            sourceURL,
            expectedPermissions: publicationSourceURLs[image.id] == nil ? nil : 0o600,
            expectedByteCount: image.byteCount,
            expectedOwner: geteuid()
        )
        let sourceDigest = try bootPublicationSHA256(of: sourceURL)
        guard sourceDigest == image.sha256,
              image.sourceIntegrity?.byteCount == image.byteCount,
              image.sourceIntegrity?.sha256 == sourceDigest else {
            throw ServiceError.invalidConfiguration("The source ISO changed while its boot generation was staged.")
        }
        if publishSourceISO {
            let sourceSnapshotPath = "Payloads/\(image.id.uuidString)/source.iso"
            try snapshotFile(
                sourceURL,
                relativePath: sourceSnapshotPath,
                generationRoot: generationRoot,
                expectedByteCount: image.byteCount,
                expectedSHA256: sourceDigest
            )
            result.append(BootGenerationAsset(
                route: "/assets/\(image.id.uuidString)/source.iso",
                relativePath: sourceSnapshotPath,
                byteCount: image.byteCount,
                sha256: sourceDigest
            ))
        }

        let assetRoot = libraryRoot.appendingPathComponent("Assets/\(image.id.uuidString)", isDirectory: true)
        try validateAssetDirectory(assetRoot)
        var recorded: [String: ExtractedAssetIntegrityRecord] = [:]
        for integrity in image.extractedAssetIntegrity ?? [] {
            guard recorded.updateValue(integrity, forKey: integrity.relativePath) == nil else {
                throw ServiceError.invalidConfiguration(
                    "Ready-image asset integrity contains duplicate paths."
                )
            }
        }
        let requiredPaths = Set(image.classification.requiredRelativePaths)
        guard Set(recorded.keys) == requiredPaths else {
            throw ServiceError.invalidConfiguration(
                "Ready-image asset integrity must exactly match the explicit boot-asset allowlist."
            )
        }
        var allowedDirectories = Set<String>()
        for requiredPath in requiredPaths {
            let managed = try PXECore.ManagedRelativePath(requiredPath)
            var components: [String] = []
            for component in managed.components.dropLast() {
                components.append(component)
                allowedDirectories.insert(components.joined(separator: "/"))
            }
        }
        var enumerationError: Error?
        let enumerator = FileManager.default.enumerator(
            at: assetRoot,
            includingPropertiesForKeys: nil,
            options: [],
            errorHandler: { _, error in
                enumerationError = error
                return false
            }
        )
        while let url = enumerator?.nextObject() as? URL {
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0 else {
                throw posixFailure("inspect a published asset", code: errno)
            }
            let relativePath = try relativePath(of: url, beneath: assetRoot)
            _ = try PXECore.ManagedRelativePath(relativePath)
            switch metadata.st_mode & S_IFMT {
            case S_IFDIR:
                try validateAssetDirectory(url)
                guard allowedDirectories.contains(relativePath) else {
                    throw ServiceError.invalidConfiguration(
                        "The extracted asset tree contains an unrecorded directory."
                    )
                }
            case S_IFREG:
                guard requiredPaths.contains(relativePath), let expected = recorded[relativePath] else {
                    throw ServiceError.invalidConfiguration(
                        "The extracted asset tree contains an unrecorded file."
                    )
                }
                try validateRegularFile(
                    url,
                    expectedPermissions: nil,
                    expectedByteCount: Int64(metadata.st_size),
                    expectedOwner: geteuid()
                )
                guard metadata.st_size > 0 else {
                    throw ServiceError.invalidConfiguration("Published boot assets must not be empty.")
                }
                let digest = try bootPublicationSHA256(of: url)
                guard Int64(metadata.st_size) == expected.byteCount, digest == expected.sha256 else {
                    throw ServiceError.invalidConfiguration(
                        "A recorded boot asset changed before generation snapshotting."
                    )
                }
                let snapshotPath = "Payloads/\(image.id.uuidString)/assets/\(relativePath)"
                var snapshotSource = url
                var snapshotBytes = Int64(metadata.st_size)
                var snapshotDigest = digest
                if let derivative = qualificationDerivative,
                   let binding = qualificationDerivativeBinding,
                   binding.imageID == image.id, relativePath == "sources/boot.wim" {
                    guard expected.sha256 == binding.inputWIMSHA256,
                          expected.byteCount == binding.inputWIMByteCount else {
                        throw WindowsServicingError.sourceChanged
                    }
                    try derivative.validateDerivedFileIdentity()
                    snapshotSource = derivative.derivedURL
                    snapshotBytes = binding.outputWIMByteCount
                    snapshotDigest = binding.outputWIMSHA256
                }
                try snapshotFile(
                    snapshotSource,
                    relativePath: snapshotPath,
                    generationRoot: generationRoot,
                    expectedByteCount: snapshotBytes,
                    expectedSHA256: snapshotDigest
                )
                if snapshotSource != url { try qualificationDerivative?.validateDerivedFileIdentity() }
                result.append(BootGenerationAsset(
                    route: "/assets/\(image.id.uuidString)/\(relativePath)",
                    relativePath: snapshotPath,
                    byteCount: snapshotBytes,
                    sha256: snapshotDigest
                ))
            default:
                throw ServiceError.invalidConfiguration(
                    "Published asset trees may contain only owner-controlled directories and regular files."
                )
            }
        }
        if let enumerationError { throw enumerationError }

        for requiredPath in image.classification.requiredRelativePaths {
            guard let asset = result.first(where: {
                $0.route == "/assets/\(image.id.uuidString)/\(requiredPath)"
            }), let expected = recorded[requiredPath] else {
                throw ServiceError.invalidConfiguration("A required boot asset is absent from the staged generation.")
            }
            let derivative = qualificationDerivativeBinding.flatMap {
                $0.imageID == image.id && requiredPath == "sources/boot.wim" ? $0 : nil
            }
            guard asset.byteCount == (derivative?.outputWIMByteCount ?? expected.byteCount),
                  asset.sha256 == (derivative?.outputWIMSHA256 ?? expected.sha256) else {
                throw ServiceError.invalidConfiguration(
                    "A required boot asset changed while its generation was staged."
                )
            }
        }
        return result
    }

    private func collectUnattendedAssets(
        for profile: PXECore.BootProfile,
        generationRoot: URL
    ) throws -> [BootGenerationAsset] {
        guard profile.installMode == .automated else { return [] }
        guard let reference = profile.automatedInstall,
              recipePackID == reference.recipePack.packID,
              recipePackVersion == reference.recipePack.version.description,
              recipePackManifestSHA256 == reference.recipePackManifestSHA256 else {
            throw ServiceError.invalidConfiguration(
                "The unattended profile is not bound to the active recipe-pack identity."
            )
        }

        // Windows carries its signed answer-file payload in the session
        // assets assembled for the selected profile. It does not use the
        // Ubuntu NoCloud HTTP asset pair below.
        guard reference.adapter == .ubuntuAutoinstall else {
            guard reference.adapter == .windowsUnattend else {
                throw ServiceError.invalidConfiguration(
                    "The unattended profile uses an unsupported configuration adapter."
                )
            }
            return []
        }

        let assetRoot = libraryRoot
            .appendingPathComponent("Support/Packs", isDirectory: true)
            .appendingPathComponent(reference.recipePack.packID, isDirectory: true)
            .appendingPathComponent(reference.recipePack.version.description, isDirectory: true)
            .appendingPathComponent("Assets", isDirectory: true)
        let sourceURL = reference.bundleAsset.relativePath.components.reduce(assetRoot) {
            $0.appendingPathComponent($1, isDirectory: false)
        }
        try validateRegularFile(
            sourceURL,
            expectedPermissions: nil,
            expectedByteCount: reference.bundleAsset.byteCount,
            expectedOwner: geteuid()
        )
        let sourceDigest = try bootPublicationSHA256(of: sourceURL)
        guard sourceDigest == reference.bundleAsset.sha256 else {
            throw ServiceError.invalidConfiguration(
                "The Ubuntu unattended bundle changed after its recipe-pack validation."
            )
        }

        let profilePath = profile.id.uuidString
        let userDataRelativePath = "Payloads/Unattended/\(profilePath)/user-data"
        try snapshotFile(
            sourceURL,
            relativePath: userDataRelativePath,
            generationRoot: generationRoot,
            expectedByteCount: reference.bundleAsset.byteCount,
            expectedSHA256: sourceDigest
        )
        let userDataRoute = "/unattended/\(profilePath)/user-data"
        let metaData = Data(
            "instance-id: pxease-profile-\(profile.id.uuidString.lowercased())\nlocal-hostname: ubuntu-pxe\n".utf8
        )
        let metaDataRelativePath = "Payloads/Unattended/\(profilePath)/meta-data"
        let metaDataRoute = "/unattended/\(profilePath)/meta-data"
        return [
            BootGenerationAsset(
                route: userDataRoute,
                relativePath: userDataRelativePath,
                byteCount: reference.bundleAsset.byteCount,
                sha256: sourceDigest
            ),
            try writeGeneratedAsset(
                metaData,
                route: metaDataRoute,
                relativePath: metaDataRelativePath,
                generationRoot: generationRoot
            )
        ]
    }

    private func windowsPublicationContext(
        for image: ManagedBootImage,
        endpoint: PXECore.HTTPServerEndpoint,
        sourceMode: PXECore.WindowsSMBProfileMode
    ) throws -> WindowsBootPublicationContext? {
        guard image.classification.family == .windows10 || image.classification.family == .windows11 else {
            return nil
        }
        guard sourceMode == .authenticatedSession else { return nil }
        guard windowsWimbootURL != nil,
              let context = windowsPublicationContexts[image.id],
              context.imageID == image.id,
              context.serverAddress == endpoint.address,
              context.expiresAt > Date(),
              !context.installScript.isEmpty,
              !context.winpeshlConfiguration.isEmpty else {
            throw ServiceError.invalidConfiguration(
                "A Ready Windows image requires a live read-only install session before publication."
            )
        }
        return context
    }

    private func resolvedSetupPayload(
        for profile: PXECore.BootProfile,
        image: ManagedBootImage
    ) throws -> PXECore.UnattendedInstallPayload? {
        if let payload = profile.unattendedPayload {
            switch (image.classification.family, payload) {
            case (.windows10, .windowsUnattend), (.windows11, .windowsUnattend):
                return qualificationCapturePayload(
                    payload,
                    for: profile,
                    image: image
                )
            case (.ubuntu, .ubuntuNoCloud), (.debian, .ubuntuNoCloud),
                 (.fedora, .ubuntuNoCloud), (.archLinux, .ubuntuNoCloud):
                guard profile.installMode == .automated else {
                    throw ServiceError.invalidConfiguration(
                        "A manual non-Windows profile cannot carry an automated setup payload."
                    )
                }
                return payload
            default:
                throw ServiceError.invalidConfiguration(
                    "The setup profile payload does not match its install mode or imported image family."
                )
            }
        }
        guard profile.installMode == .automated else { return nil }

        // Profiles authored before Windows answer-file payloads were persisted
        // can still carry the exact automation reference without carrying the
        // optional UI payload. Resolve that legacy shape to the same safe
        // defaults exposed by the current editor so the generated iPXE route
        // always has the profile-bound answer file it references.
        switch image.classification.family {
        case .windows10, .windows11:
            let payload = PXECore.UnattendedInstallPayload.windowsUnattend(
                PXECore.WindowsUnattendConfiguration(
                    imageName: image.classification.displayName,
                    localAccountUsername: "Admin",
                    localAccountFullName: "Administrator",
                    localAccountPassword: "",
                    hideEULAPage: true,
                    hideLocalAccountScreen: true,
                    hideOnlineAccountScreens: true,
                    hideWirelessSetupInOOBE: true,
                    autoLogon: false,
                    compatibilityOverrides: PXECore.WindowsCompatibilityOverrides(),
                    firstLogonCommands: []
                )
            )
            return qualificationCapturePayload(
                payload,
                for: profile,
                image: image
            )
        default:
            return nil
        }
    }

    /// A qualification transaction is bounded infrastructure, so its guest
    /// must terminate after the exact unattended path reaches first logon.
    /// Keep this out of durable user-authored profiles: only an exact image +
    /// profile capture receives the graceful shutdown command.
    private func qualificationCapturePayload(
        _ payload: PXECore.UnattendedInstallPayload,
        for profile: PXECore.BootProfile,
        image: ManagedBootImage
    ) -> PXECore.UnattendedInstallPayload {
        guard profile.installMode == .automated,
              qualificationCaptureImageID == image.id,
              qualificationCaptureProfileID == profile.id,
              case .windowsUnattend(var configuration) = payload else {
            return payload
        }
        let shutdownCommand = Self.qualificationGuestShutdownCommand
        if !configuration.firstLogonCommands.contains(shutdownCommand) {
            configuration.firstLogonCommands.append(shutdownCommand)
        }
        return .windowsUnattend(configuration)
    }

    private static let qualificationGuestShutdownCommand =
        #"shutdown.exe /s /t 600 /d p:0:0 /c "PXEase unattended qualification complete""#

    private struct WindowsDriverPublicationResources {
        var files: [PXECore.WIMBootFile] = []
        var assets: [BootGenerationAsset] = []
        var installScriptProfileID: UUID?
    }

    private func collectWindowsDriverPublicationAssets(
        for image: ManagedBootImage,
        profile: PXECore.BootProfile,
        context: WindowsBootPublicationContext?,
        sourceMode: PXECore.WindowsSMBProfileMode?,
        generationRoot: URL
    ) throws -> WindowsDriverPublicationResources {
        guard let reference = profile.customization?.windowsDriverPayload else {
            return WindowsDriverPublicationResources()
        }
        // /InstallDrivers is supported when Setup starts from WinPE beginning
        // with Windows 11 24H2. The script executes X:\setup.exe from boot.wim,
        // whose version is independent of the install.wim being applied.
        guard image.classification.family == .windows11,
              image.classification.windowsMedia?.supportsSetupDriverDelivery == true,
              sourceMode == .authenticatedSession,
              let context, context.imageID == image.id,
              profile.customization?.driverSourceID == nil
                || profile.customization?.driverSourceID == reference.sourceID else {
            throw ServiceError.invalidConfiguration(
                "The selected Windows driver package requires a matching authenticated Windows 11 install profile and inspected Windows PE 24H2 or later boot media. Recheck older media metadata before attaching drivers."
            )
        }
        let manifest = try WindowsDriverPayloadImporter.resolveAndValidate(
            reference,
            libraryRoot: libraryRoot
        )
        var resources = WindowsDriverPublicationResources(
            files: try WindowsDriverBootPreparation.wimBootFiles(
                imageID: image.id,
                profileID: profile.id,
                manifest: manifest
            ),
            installScriptProfileID: profile.id
        )
        for file in manifest.files {
            let source = try WindowsDriverPayloadImporter.validatedURL(
                file: file,
                reference: reference,
                libraryRoot: libraryRoot
            )
            let path = "Payloads/\(image.id.uuidString)/assets/drivers/\(profile.id.uuidString)/\(file.filename)"
            try snapshotFile(
                source,
                relativePath: path,
                generationRoot: generationRoot,
                expectedByteCount: file.byteCount,
                expectedSHA256: file.sha256
            )
            resources.assets.append(BootGenerationAsset(
                route: "/assets/\(image.id.uuidString)/drivers/\(profile.id.uuidString)/\(file.filename)",
                relativePath: path,
                byteCount: file.byteCount,
                sha256: file.sha256
            ))
        }
        let script = try WindowsDriverBootPreparation.installScript(
            base: context.installScript,
            profileID: profile.id,
            manifest: manifest
        )
        resources.assets.append(try writeGeneratedAsset(
            script,
            route: "/assets/\(image.id.uuidString)/session/install-\(profile.id.uuidString).bat",
            relativePath: "Payloads/\(image.id.uuidString)/assets/session/install-\(profile.id.uuidString).bat",
            generationRoot: generationRoot
        ))
        return resources
    }

    func collectWindowsPublicationAssets(
        for image: ManagedBootImage,
        context: WindowsBootPublicationContext,
        unattendedPayload: PXECore.UnattendedInstallPayload? = nil,
        unattendedProfileID: UUID? = nil,
        installMode: PXECore.BootInstallMode = .automated,
        generationRoot: URL
    ) throws -> [BootGenerationAsset] {
        guard let wimboot = windowsWimbootURL,
              context.imageID == image.id,
              let mediaBinding = context.mediaBinding else {
            throw ServiceError.invalidConfiguration("The Windows publication resources do not match the image.")
        }
        var metadata = stat()
        guard lstat(wimboot.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_nlink == 1,
              metadata.st_size > 0,
              metadata.st_size <= 16 * 1_024 * 1_024 else {
            throw ServiceError.invalidConfiguration("The verified wimboot runtime is missing or invalid.")
        }
        let wimbootDigest = try bootPublicationSHA256(of: wimboot)
        let prefix = "Payloads/\(image.id.uuidString)/assets"
        let wimbootPath = "\(prefix)/runtime/wimboot"
        try snapshotFile(
            wimboot,
            relativePath: wimbootPath,
            generationRoot: generationRoot,
            expectedByteCount: Int64(metadata.st_size),
            expectedSHA256: wimbootDigest
        )
        var assets = [BootGenerationAsset(
            route: "/assets/\(image.id.uuidString)/runtime/wimboot",
            relativePath: wimbootPath,
            byteCount: Int64(metadata.st_size),
            sha256: wimbootDigest
        )]
        try validateRegularFile(
            mediaBinding.containerURL,
            expectedPermissions: 0o400,
            expectedByteCount: mediaBinding.byteCount,
            expectedOwner: geteuid()
        )
        guard mediaBinding.byteCount >= 34 * 1_024,
              mediaBinding.byteCount <= SystemWindowsSetupMediaBindingBuilder.maximumContainerByteCount,
              mediaBinding.byteCount % 2_048 == 0,
              mediaBinding.sha256.count == 64,
              try bootPublicationSHA256(of: mediaBinding.containerURL) == mediaBinding.sha256,
              mediaBinding.markerByteCount == Int64(SystemWindowsSetupMediaBindingBuilder.markerData.count),
              mediaBinding.markerSHA256 == SystemWindowsSetupMediaBindingBuilder.markerSHA256 else {
            throw ServiceError.invalidConfiguration("The Windows media binding changed before publication.")
        }
        let mediaBindingRelativePath = "\(prefix)/session/\(SystemWindowsSetupMediaBindingBuilder.virtualFilename)"
        try snapshotFile(
            mediaBinding.containerURL,
            relativePath: mediaBindingRelativePath,
            generationRoot: generationRoot,
            expectedByteCount: mediaBinding.byteCount,
            expectedSHA256: mediaBinding.sha256
        )
        assets.append(BootGenerationAsset(
            route: "/assets/\(image.id.uuidString)/session/\(SystemWindowsSetupMediaBindingBuilder.virtualFilename)",
            relativePath: mediaBindingRelativePath,
            byteCount: mediaBinding.byteCount,
            sha256: mediaBinding.sha256
        ))
        assets.append(try writeGeneratedAsset(
            context.installScript,
            route: "/assets/\(image.id.uuidString)/session/install.bat",
            relativePath: "\(prefix)/session/install.bat",
            generationRoot: generationRoot
        ))
        assets.append(try writeGeneratedAsset(
            context.winpeshlConfiguration,
            route: "/assets/\(image.id.uuidString)/session/winpeshl.ini",
            relativePath: "\(prefix)/session/winpeshl.ini",
            generationRoot: generationRoot
        ))
        try context.credentialHandoff.validate()
        assets.append(try writeGeneratedAsset(
            context.credentialHandoff.bootstrapExecutable,
            route: "/assets/\(image.id.uuidString)/session/pxease-winpe-bootstrap.exe",
            relativePath: "\(prefix)/session/pxease-winpe-bootstrap.exe",
            generationRoot: generationRoot,
            maximumByteCount: 4 * 1_024 * 1_024
        ))
        let unattend = unattendedPayload.flatMap {
            installMode == .manual
                ? UnattendedPayloadSerializer.serializeAttendedWindowsSetup(payload: $0, file: "unattend.xml")
                : UnattendedPayloadSerializer.serialize(payload: $0, file: "unattend.xml")
        } ?? context.unattendConfiguration
        if let unattend, !unattend.isEmpty {
            let filename = unattendedProfileID.map {
                "unattend-\($0.uuidString).xml"
            } ?? "unattend.xml"
            assets.append(try writeGeneratedAsset(
                unattend,
                route: "/assets/\(image.id.uuidString)/session/\(filename)",
                relativePath: "\(prefix)/session/\(filename)",
                generationRoot: generationRoot
            ))
        }
        return assets
    }

    /// Builds the same deterministic wimboot/WinPE envelope for the local
    /// Rufus-style source lane. The guest receives the exact ISO as a read-only
    /// virtual CD from the transaction launcher; no SMB share or credential is
    /// created. iPXE remains the first boot transport.
    func collectWindowsLocalPublicationAssets(
        for image: ManagedBootImage,
        unattendedPayload: PXECore.UnattendedInstallPayload? = nil,
        unattendedProfileID: UUID? = nil,
        installMode: PXECore.BootInstallMode = .automated,
        generationRoot: URL
    ) throws -> [BootGenerationAsset] {
        guard image.classification.family == .windows10 || image.classification.family == .windows11,
              let wimboot = windowsWimbootURL else {
            throw ServiceError.invalidConfiguration("The local Windows publication resources do not match the image.")
        }
        var wimbootMetadata = stat()
        guard lstat(wimboot.path, &wimbootMetadata) == 0,
              wimbootMetadata.st_mode & S_IFMT == S_IFREG,
              wimbootMetadata.st_nlink == 1,
              wimbootMetadata.st_size > 0,
              wimbootMetadata.st_size <= 16 * 1_024 * 1_024 else {
            throw ServiceError.invalidConfiguration("The verified wimboot runtime is missing or invalid.")
        }
        let prefix = "Payloads/\(image.id.uuidString)/assets"
        let wimbootPath = "\(prefix)/runtime/wimboot"
        var assets = [BootGenerationAsset(
            route: "/assets/\(image.id.uuidString)/runtime/wimboot",
            relativePath: wimbootPath,
            byteCount: Int64(wimbootMetadata.st_size),
            sha256: try bootPublicationSHA256(of: wimboot)
        )]
        try snapshotFile(
            wimboot,
            relativePath: wimbootPath,
            generationRoot: generationRoot,
            expectedByteCount: Int64(wimbootMetadata.st_size),
            expectedSHA256: assets[0].sha256
        )

        var batch = [
            "@echo off",
            "setlocal EnableExtensions",
            "wpeinit",
            "set \"PXE_SOURCE=\"",
            "for %%D in (C D E F G H I J K L M N O P Q R S T U V W Y Z) do if exist \"%%D:\\setup.exe\" if exist \"%%D:\\sources\\install.wim\" set \"PXE_SOURCE=%%D:\"",
            "for %%D in (C D E F G H I J K L M N O P Q R S T U V W Y Z) do if exist \"%%D:\\setup.exe\" if exist \"%%D:\\sources\\install.esd\" set \"PXE_SOURCE=%%D:\"",
            "for %%D in (C D E F G H I J K L M N O P Q R S T U V W Y Z) do if exist \"%%D:\\setup.exe\" if exist \"%%D:\\sources\\install.swm\" set \"PXE_SOURCE=%%D:\"",
            "if not defined PXE_SOURCE (",
            "  echo IPXease could not find the local Windows ISO source.",
            "  pause",
            "  wpeutil reboot",
            "  exit /b 1",
            ")",
            "echo IPXease local Windows source: %PXE_SOURCE%",
        ]
        batch.append(contentsOf: WindowsSetupDiagnosticsBatch.preparationLines)
        if unattendedPayload != nil {
            batch.append(contentsOf: [
                "set \"PXE_UNATTEND=\"",
                "for %%F in (X:\\unattend.xml X:\\Windows\\System32\\unattend.xml) do if exist \"%%F\" set \"PXE_UNATTEND=%%F\"",
                "if not defined PXE_UNATTEND (",
                "  echo IPXease could not find the profile-bound Windows answer file.",
                "  pause",
                "  exit /b 2",
                ")",
                "start \"\" /wait \"%PXE_SOURCE%\\setup.exe\" /unattend:%PXE_UNATTEND% \(WindowsSetupDiagnosticsBatch.copyLogsArgument)",
            ])
        } else {
            batch.append("start \"\" /wait \"%PXE_SOURCE%\\setup.exe\" \(WindowsSetupDiagnosticsBatch.copyLogsArgument)")
        }
        batch.append(contentsOf: WindowsSetupDiagnosticsBatch.completionLines)
        let batchScript = batch.joined(separator: "\r\n")
        let winpeshl = "[LaunchApps]\r\ninstall.bat\r\n"
        assets.append(try writeGeneratedAsset(
            Data(batchScript.utf8),
            route: "/assets/\(image.id.uuidString)/session/install.bat",
            relativePath: "\(prefix)/session/install.bat",
            generationRoot: generationRoot
        ))
        assets.append(try writeGeneratedAsset(
            Data(winpeshl.utf8),
            route: "/assets/\(image.id.uuidString)/session/winpeshl.ini",
            relativePath: "\(prefix)/session/winpeshl.ini",
            generationRoot: generationRoot
        ))
        if let unattend = unattendedPayload.flatMap({
            installMode == .manual
                ? UnattendedPayloadSerializer.serializeAttendedWindowsSetup(payload: $0, file: "unattend.xml")
                : UnattendedPayloadSerializer.serialize(payload: $0, file: "unattend.xml")
        }) {
            let filename = unattendedProfileID.map {
                "unattend-\($0.uuidString).xml"
            } ?? "unattend.xml"
            assets.append(try writeGeneratedAsset(
                unattend,
                route: "/assets/\(image.id.uuidString)/session/\(filename)",
                relativePath: "\(prefix)/session/\(filename)",
                generationRoot: generationRoot
            ))
        }
        return assets
    }

    private func collectWindowsSetupAnswerAsset(
        for image: ManagedBootImage,
        profileID: UUID,
        payload: PXECore.UnattendedInstallPayload,
        installMode: PXECore.BootInstallMode,
        generationRoot: URL
    ) throws -> BootGenerationAsset {
        guard image.classification.family == .windows10 || image.classification.family == .windows11,
              case .windowsUnattend = payload,
              let data = installMode == .manual
                ? UnattendedPayloadSerializer.serializeAttendedWindowsSetup(payload: payload, file: "unattend.xml")
                : UnattendedPayloadSerializer.serialize(payload: payload, file: "unattend.xml"),
              !data.isEmpty else {
            throw ServiceError.invalidConfiguration(
                "A Windows setup profile has no serializable answer-file payload."
            )
        }
        let filename = "unattend-\(profileID.uuidString).xml"
        let prefix = "Payloads/\(image.id.uuidString)/assets/session"
        return try writeGeneratedAsset(
            data,
            route: "/assets/\(image.id.uuidString)/session/\(filename)",
            relativePath: "\(prefix)/\(filename)",
            generationRoot: generationRoot
        )
    }

    private func writeGeneratedAsset(
        _ data: Data,
        route: String,
        relativePath: String,
        generationRoot: URL,
        maximumByteCount: Int = 64 * 1_024
    ) throws -> BootGenerationAsset {
        guard !data.isEmpty, data.count <= maximumByteCount else {
            throw ServiceError.invalidConfiguration("A generated Windows startup asset exceeds its bounded size.")
        }
        let managed = try PXECore.ManagedRelativePath(relativePath)
        let destination = managed.components.reduce(generationRoot) {
            $0.appendingPathComponent($1, isDirectory: false)
        }
        try ensurePrivateParentDirectories(for: managed, beneath: generationRoot)
        try writePrivateFile(data, to: destination)
        return BootGenerationAsset(
            route: route,
            relativePath: relativePath,
            byteCount: Int64(data.count),
            sha256: try bootPublicationSHA256(of: destination)
        )
    }

    private func snapshotFile(
        _ source: URL,
        relativePath: String,
        generationRoot: URL,
        expectedByteCount: Int64,
        expectedSHA256: String
    ) throws {
        let managedPath = try PXECore.ManagedRelativePath(relativePath)
        let destination = managedPath.components.reduce(generationRoot) {
            $0.appendingPathComponent($1, isDirectory: false)
        }
        try ensurePrivateParentDirectories(for: managedPath, beneath: generationRoot)

        var sourceMetadata = stat()
        guard lstat(source.path, &sourceMetadata) == 0,
              sourceMetadata.st_mode & S_IFMT == S_IFREG,
              sourceMetadata.st_nlink == 1,
              sourceMetadata.st_size == expectedByteCount else {
            throw ServiceError.invalidConfiguration("A live boot asset changed before snapshotting.")
        }

        // Final-component no-follow is paired with prior lstat validation of
        // every source tree entry. CLONE_NOFOLLOW_ANY would reject otherwise
        // safe macOS temporary roots because /var itself is a system symlink.
        let cloneFlags = UInt32(CLONE_NOFOLLOW | CLONE_NOOWNERCOPY)
        if forceSnapshotCopyFallback || clonefile(source.path, destination.path, cloneFlags) != 0 {
            let cloneError = errno
            guard forceSnapshotCopyFallback || [ENOTSUP, EXDEV, EINVAL, ENOSYS].contains(cloneError) else {
                throw posixFailure("clone a boot payload into its generation", code: cloneError)
            }
            try copyFileSafely(
                source,
                to: destination,
                expectedMetadata: sourceMetadata
            )
        }

        guard chmod(destination.path, 0o600) == 0 else {
            throw posixFailure("set private snapshot permissions", code: errno)
        }
        var snapshotMetadata = stat()
        var finalSourceMetadata = stat()
        guard lstat(destination.path, &snapshotMetadata) == 0,
              lstat(source.path, &finalSourceMetadata) == 0,
              snapshotMetadata.st_mode & S_IFMT == S_IFREG,
              snapshotMetadata.st_uid == geteuid(),
              snapshotMetadata.st_nlink == 1,
              snapshotMetadata.st_size == expectedByteCount,
              !(snapshotMetadata.st_dev == finalSourceMetadata.st_dev &&
                snapshotMetadata.st_ino == finalSourceMetadata.st_ino),
              finalSourceMetadata.st_dev == sourceMetadata.st_dev,
              finalSourceMetadata.st_ino == sourceMetadata.st_ino,
              finalSourceMetadata.st_size == sourceMetadata.st_size,
              try bootPublicationSHA256(of: destination) == expectedSHA256 else {
            throw ServiceError.invalidConfiguration(
                "A boot payload snapshot failed identity, size, or digest validation."
            )
        }
    }

    private func copyFileSafely(
        _ source: URL,
        to destination: URL,
        expectedMetadata: stat
    ) throws {
        let sourceDescriptor = open(source.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard sourceDescriptor >= 0 else {
            throw posixFailure("open a boot payload for copying", code: errno)
        }
        defer { close(sourceDescriptor) }
        var openedMetadata = stat()
        guard fstat(sourceDescriptor, &openedMetadata) == 0,
              openedMetadata.st_mode & S_IFMT == S_IFREG,
              openedMetadata.st_dev == expectedMetadata.st_dev,
              openedMetadata.st_ino == expectedMetadata.st_ino,
              openedMetadata.st_size == expectedMetadata.st_size else {
            throw ServiceError.invalidConfiguration("A boot payload changed before its safe-copy fallback.")
        }

        let destinationDescriptor = open(
            destination.path,
            O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW,
            mode_t(0o600)
        )
        guard destinationDescriptor >= 0 else {
            throw posixFailure("create a boot payload snapshot", code: errno)
        }
        var destinationOpen = true
        defer { if destinationOpen { close(destinationDescriptor) } }
        var buffer = [UInt8](repeating: 0, count: 4 * 1_024 * 1_024)
        while true {
            let count = buffer.withUnsafeMutableBytes { rawBuffer in
                read(sourceDescriptor, rawBuffer.baseAddress, rawBuffer.count)
            }
            if count == 0 { break }
            guard count > 0 else {
                if errno == EINTR { continue }
                throw posixFailure("read a boot payload snapshot source", code: errno)
            }
            var written = 0
            while written < count {
                let result = buffer.withUnsafeBytes { rawBuffer in
                    write(
                        destinationDescriptor,
                        rawBuffer.baseAddress?.advanced(by: written),
                        count - written
                    )
                }
                guard result > 0 else {
                    if result < 0, errno == EINTR { continue }
                    throw posixFailure("write a boot payload snapshot", code: errno)
                }
                written += result
            }
        }
        try synchronizeDescriptor(destinationDescriptor, full: true)
        guard close(destinationDescriptor) == 0 else {
            throw posixFailure("close a boot payload snapshot", code: errno)
        }
        destinationOpen = false
    }

    private func ensurePrivateParentDirectories(
        for path: PXECore.ManagedRelativePath,
        beneath root: URL
    ) throws {
        var current = root
        for component in path.components.dropLast() {
            current.appendPathComponent(component, isDirectory: true)
            var metadata = stat()
            if lstat(current.path, &metadata) != 0 {
                guard errno == ENOENT, mkdir(current.path, 0o700) == 0 else {
                    throw posixFailure("create a boot payload snapshot directory", code: errno)
                }
                guard lstat(current.path, &metadata) == 0 else {
                    throw posixFailure("inspect a boot payload snapshot directory", code: errno)
                }
            }
            guard metadata.st_mode & S_IFMT == S_IFDIR,
                  metadata.st_uid == geteuid(),
                  metadata.st_mode & mode_t(0o7777) == 0o700 else {
                throw ServiceError.invalidConfiguration("A boot payload snapshot directory is unsafe.")
            }
        }
    }

    private func createPrivateDirectory(at url: URL) throws {
        guard mkdir(url.path, 0o700) == 0 else {
            throw posixFailure("create a private boot-generation directory", code: errno)
        }
    }

    private func writeScript(
        _ script: String,
        route: String,
        relativePath: String,
        generationRoot: URL
    ) throws -> BootGenerationScript {
        let data = Data(script.utf8)
        guard data.count <= 1 * 1_024 * 1_024 else {
            throw ServiceError.invalidConfiguration("A generated iPXE script is unexpectedly large.")
        }
        let destination = generationRoot.appendingPathComponent(relativePath)
        try writePrivateFile(data, to: destination)
        return BootGenerationScript(
            route: route,
            relativePath: relativePath,
            byteCount: data.count,
            sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        )
    }

    private func routedScript(
        _ script: String,
        endpoint: PXECore.HTTPServerEndpoint,
        generationID: UUID
    ) -> String {
        guard onDemandBuildContext != nil else { return script }
        let origin = endpoint.origin + "/"
        let generationOrigin = endpoint.origin
            + "/generation/\(generationID.uuidString.lowercased())/"
        return script.replacingOccurrences(of: origin, with: generationOrigin)
    }

    private func writePrivateFile(_ data: Data, to destination: URL) throws {
        try data.write(to: destination, options: [.withoutOverwriting])
        guard chmod(destination.path, 0o600) == 0 else {
            throw posixFailure("set private boot-generation staging permissions", code: errno)
        }
    }

    private func sealGeneration(at generationURL: URL) throws {
        let enumerator = FileManager.default.enumerator(
            at: generationURL,
            includingPropertiesForKeys: nil,
            options: []
        )
        var directories = [generationURL]
        try rejectExtendedAccessControlList(at: generationURL)
        while let url = enumerator?.nextObject() as? URL {
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0 else {
                throw posixFailure("inspect a staged boot-generation entry", code: errno)
            }
            switch metadata.st_mode & S_IFMT {
            case S_IFDIR:
                try rejectExtendedAccessControlList(at: url)
                directories.append(url)
            case S_IFREG:
                try rejectExtendedAccessControlList(at: url)
                guard chown(url.path, geteuid(), trustedReaderGroupID) == 0,
                      chmod(url.path, 0o440) == 0 else {
                    throw posixFailure("seal a boot-generation file", code: errno)
                }
            default:
                throw ServiceError.invalidConfiguration("A boot generation contains an unsupported filesystem entry.")
            }
        }
        for directory in directories.sorted(by: { $0.pathComponents.count > $1.pathComponents.count }) {
            guard chown(directory.path, geteuid(), trustedReaderGroupID) == 0,
                  chmod(directory.path, 0o550) == 0 else {
                throw posixFailure("seal a boot-generation directory", code: errno)
            }
        }
        // A committed candidate is owner-only until the atomic Active swap.
        guard chmod(generationURL.path, 0o500) == 0 else {
            throw posixFailure("restrict an inactive boot-generation root", code: errno)
        }
    }

    private func validateGeneration(
        at generationURL: URL,
        expectedManifest: BootGenerationManifest,
        catalog: ImageCatalog?,
        revalidateCatalog: Bool
    ) throws {
        let store = try publicationStore()
        let decodedManifest = try store.loadManifest(from: generationURL)
        guard decodedManifest == expectedManifest,
              BootGenerationManifest.supportedSchemaVersions.contains(decodedManifest.schemaVersion) else {
            throw ServiceError.invalidConfiguration("The staged boot-generation manifest changed before activation.")
        }
        try Self.validateWindowsDerivativeManifestAuthority(decodedManifest,
            verifiedCaptureBinding: qualificationDerivativeBinding)
        if let catalog, decodedManifest.catalogSchemaVersion != catalog.schemaVersion {
            throw ServiceError.invalidConfiguration("The boot generation has the wrong catalog schema version.")
        }
        _ = try PXECore.HTTPServerEndpoint(
            address: decodedManifest.endpoint.address,
            port: decodedManifest.endpoint.port
        )
        try requireUniqueRoutes(scripts: decodedManifest.scripts, assets: decodedManifest.assets)
        try validateManifestRoutes(decodedManifest)
        try validateGenerationTree(at: generationURL, manifest: decodedManifest)
        try validateScripts(at: generationURL, manifest: decodedManifest)
        try validateAssets(decodedManifest.assets, at: generationURL)

        if revalidateCatalog, let catalog {
            var catalogImages: [UUID: ManagedBootImage] = [:]
            for image in catalog.images {
                guard catalogImages.updateValue(image, forKey: image.id) == nil else {
                    throw ServiceError.invalidConfiguration(
                        "The image catalog contains duplicate image identifiers."
                    )
                }
            }
            for imageID in decodedManifest.imageIDs {
                guard let image = catalogImages[imageID], image.state == .ready,
                      image.sha256 != nil else {
                    throw ServiceError.invalidConfiguration("A staged image is no longer Ready in the catalog.")
                }
                if decodedManifest.publicationKind == .catalogue {
                    guard decodedManifest.catalogueSnapshot?.entries.contains(where: { entry in
                        guard case .profile(let profile) = entry.origin else { return false }
                        return profile.media.imageID == imageID
                            && profile.media.contentSHA256 == image.sha256
                            && profile.media.byteCount == image.byteCount
                    }) == true else {
                        throw ServiceError.invalidConfiguration(
                            "A metadata-only catalogue capability is not bound to the current verified image."
                        )
                    }
                    continue
                }
                let readiness = readinessValidator().assess(
                    image: image,
                    libraryRoot: libraryRoot,
                    endpoint: decodedManifest.endpoint,
                    requireRecordedIntegrity: true
                )
                guard readiness.isReady else {
                    throw ServiceError.invalidConfiguration(
                        readiness.message ?? "A staged image failed final boot-readiness validation."
                    )
                }
            }
        }
    }

    /// A facts-only manifest cannot grant capture authority. Ordinary publishers
    /// and rollback therefore reject derivative-bearing generations even if
    /// their files and digest are intact.
    static func validateWindowsDerivativeManifestAuthority(_ manifest: BootGenerationManifest,
        verifiedCaptureBinding: WindowsServicingQualificationDerivativeBinding?) throws {
        guard let binding = manifest.windowsServicingDerivative else { return }
        try binding.validate()
        guard manifest.schemaVersion >= 6, verifiedCaptureBinding == binding,
              manifest.publicationKind == .catalogue || manifest.publicationKind == .onDemandSelection
                  || manifest.publicationKind == .qualificationCapture,
              manifest.imageIDs == [binding.imageID], manifest.profileIDs == [binding.profileID],
              manifest.catalogRevision == binding.catalogRevision,
              manifest.qualificationAdmissions?.isEmpty == true,
              manifest.qualificationRequiredProfileIDs?.isEmpty == true else {
            throw ServiceError.invalidConfiguration("An unqualified derived Windows generation needs its exact active verified capture authority.")
        }
        if manifest.publicationKind != .catalogue {
            guard manifest.assets.contains(where: {
                $0.route == "/assets/\(binding.imageID.uuidString)/sources/boot.wim"
                    && $0.sha256 == binding.outputWIMSHA256 && $0.byteCount == binding.outputWIMByteCount
            }) else { throw WindowsServicingError.invalidOutput }
        }
    }

    private func validateGenerationTree(at root: URL, manifest: BootGenerationManifest) throws {
        try validateSealedDirectory(root, permitsRetainedRoot: true)
        let expectedFiles = Set(
            manifest.scripts.map(\.relativePath)
                + manifest.assets.map(\.relativePath)
                + [
                    BootPublicationStore.manifestFilename,
                    BootPublicationStore.manifestDigestFilename,
                ]
        )
        var expectedDirectories: Set<String> = ["Images", "Payloads"]
        for relativePath in expectedFiles {
            let managedPath = try PXECore.ManagedRelativePath(relativePath)
            var components: [String] = []
            for component in managedPath.components.dropLast() {
                components.append(component)
                expectedDirectories.insert(components.joined(separator: "/"))
            }
        }
        var observedFiles = Set<String>()
        var observedDirectories = Set<String>()
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [])
        while let url = enumerator?.nextObject() as? URL {
            let relativePath = try relativePath(of: url, beneath: root)
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0 else {
                throw posixFailure("inspect the sealed boot generation", code: errno)
            }
            switch metadata.st_mode & S_IFMT {
            case S_IFDIR:
                try validateSealedDirectory(url)
                observedDirectories.insert(relativePath)
            case S_IFREG:
                try validateRegularFile(
                    url,
                    expectedPermissions: 0o440,
                    expectedByteCount: nil,
                    expectedOwner: geteuid(),
                    expectedGroup: trustedReaderGroupID
                )
                observedFiles.insert(relativePath)
            default:
                throw ServiceError.invalidConfiguration("The sealed boot generation contains an unsupported entry.")
            }
        }
        guard observedFiles == expectedFiles, observedDirectories == expectedDirectories else {
            throw ServiceError.invalidConfiguration("The sealed boot generation contains unmanifested content.")
        }
    }

    private func validateScripts(at root: URL, manifest: BootGenerationManifest) throws {
        let allowedRoutes = Set(manifest.scripts.map(\.route) + manifest.assets.map(\.route))
        guard let menuRecord = manifest.scripts.first(where: { $0.route == "/boot/menu.ipxe" }) else {
            throw ServiceError.invalidConfiguration("The boot generation does not contain a menu route.")
        }
        let menuURL = root.appendingPathComponent(menuRecord.relativePath)
        let menu = try String(contentsOf: menuURL, encoding: .utf8)
        for scriptRecord in manifest.scripts {
            let url = root.appendingPathComponent(scriptRecord.relativePath)
            try validateRegularFile(
                url,
                expectedPermissions: 0o440,
                expectedByteCount: Int64(scriptRecord.byteCount),
                expectedOwner: geteuid(),
                expectedGroup: trustedReaderGroupID
            )
            guard try bootPublicationSHA256(of: url) == scriptRecord.sha256,
                  let script = String(data: try Data(contentsOf: url), encoding: .utf8),
                  script.hasPrefix("#!ipxe\n"),
                  !script.contains("\0"),
                  !script.contains("\r") else {
                throw ServiceError.invalidConfiguration("A generated iPXE script failed immutable digest or syntax validation.")
            }
            for route in try referencedRoutes(in: script, endpoint: manifest.endpoint) {
                let normalizedRoute = normalizedGenerationRoute(route, manifest: manifest)
                guard allowedRoutes.contains(normalizedRoute) || isUnattendedRoute(normalizedRoute) else {
                    throw ServiceError.invalidConfiguration(
                        "A generated iPXE script references a route outside its generation manifest."
                    )
                }
            }
            if scriptRecord.route != "/boot/menu.ipxe" {
                let expectedMenuRoute = manifest.publicationKind == .onDemandSelection
                    ? manifest.endpoint.origin
                        + "/generation/\(manifest.generationID.uuidString.lowercased())"
                        + scriptRecord.route
                    : manifest.endpoint.origin + scriptRecord.route
                guard menu.contains(expectedMenuRoute) else {
                    throw ServiceError.invalidConfiguration("The boot menu omits a generated image script.")
                }
            }
        }
    }

    private func normalizedGenerationRoute(
        _ route: String,
        manifest: BootGenerationManifest
    ) -> String {
        guard manifest.publicationKind == .onDemandSelection else { return route }
        let prefix = "/generation/\(manifest.generationID.uuidString.lowercased())"
        guard route.hasPrefix(prefix) else { return route }
        let normalized = String(route.dropFirst(prefix.count))
        return normalized.isEmpty ? "/" : normalized
    }

    private func validateManifestRoutes(_ manifest: BootGenerationManifest) throws {
        let imageIDs = Set(manifest.imageIDs)
        let profileIDs = manifest.profileIDs.map { Set($0) }
        let hasUniqueProfileIDs = manifest.profileIDs.map { Set($0).count == $0.count } ?? true
        guard imageIDs.count == manifest.imageIDs.count,
              hasUniqueProfileIDs,
              manifest.catalogSHA256.count == 64,
              manifest.catalogSHA256.allSatisfy({ $0.isHexDigit && !$0.isUppercase }) else {
            throw ServiceError.invalidConfiguration("A boot generation contains duplicate image identifiers.")
        }

        if manifest.publicationKind == .catalogue {
            try validateCatalogueManifestRoutes(
                manifest,
                profileIDs: profileIDs,
                imageIDs: imageIDs
            )
            return
        }

        let expectedScriptRoutes: Set<String>
        if let profileIDs {
            expectedScriptRoutes = Set(
                ["/boot/menu.ipxe"] + profileIDs.map { "/boot/profile/\($0.uuidString).ipxe" }
            )
        } else {
            expectedScriptRoutes = Set(
                ["/boot/menu.ipxe"] + imageIDs.map { "/boot/image/\($0.uuidString).ipxe" }
            )
        }
        guard Set(manifest.scripts.map(\.route)) == expectedScriptRoutes else {
            throw ServiceError.invalidConfiguration("The boot-generation script routes do not match its image set.")
        }
        for script in manifest.scripts {
            let expectedPath: String
            if script.route == "/boot/menu.ipxe" {
                expectedPath = "menu.ipxe"
            } else if script.route.hasPrefix("/boot/profile/") {
                let filename = String(script.route.dropFirst("/boot/profile/".count))
                guard profileIDs != nil else {
                    throw ServiceError.invalidConfiguration("A legacy generation contains a profile route.")
                }
                expectedPath = "Profiles/\(filename)"
            } else {
                let filename = String(script.route.dropFirst("/boot/image/".count))
                expectedPath = "Images/\(filename)"
            }
            guard script.relativePath == expectedPath else {
                throw ServiceError.invalidConfiguration("A boot-generation script has a mismatched route and path.")
            }
        }

        var sourceRoutes = Set<String>()
        var unattendedFilenamesByProfile: [UUID: Set<String>] = [:]
        for asset in manifest.assets {
            if asset.route.hasPrefix("/assets/") {
                let routeRemainder = String(asset.route.dropFirst("/assets/".count))
                let parts = routeRemainder.split(separator: "/", maxSplits: 1).map(String.init)
                guard parts.count == 2,
                      let imageID = UUID(uuidString: parts[0]),
                      imageID.uuidString == parts[0],
                      imageIDs.contains(imageID) else {
                    throw ServiceError.invalidConfiguration("A boot-generation asset route has an invalid image identity.")
                }
                let routedPath = try PXECore.ManagedRelativePath(parts[1])
                _ = try PXECore.ManagedRelativePath(asset.relativePath)
                if routedPath.rawValue == "source.iso" {
                    let storedPath = try PXECore.ManagedRelativePath(asset.relativePath)
                    guard storedPath.components == ["Payloads", imageID.uuidString, "source.iso"] else {
                        throw ServiceError.invalidConfiguration("A source ISO route has an invalid generation path.")
                    }
                    sourceRoutes.insert(asset.route)
                } else {
                    guard asset.relativePath == "Payloads/\(imageID.uuidString)/assets/\(routedPath.rawValue)" else {
                        throw ServiceError.invalidConfiguration("An extracted-asset route has a mismatched generation path.")
                    }
                }
            } else if let unattended = unattendedAssetRouteComponents(asset.route) {
                guard let profileIDs,
                      profileIDs.contains(unattended.profileID),
                      asset.relativePath == "Payloads/Unattended/\(unattended.profileID.uuidString)/\(unattended.filename)" else {
                    throw ServiceError.invalidConfiguration(
                        "An unattended asset route has a mismatched profile or generation path."
                    )
                }
                unattendedFilenamesByProfile[unattended.profileID, default: []]
                    .insert(unattended.filename)
            } else {
                throw ServiceError.invalidConfiguration("A boot-generation asset has an invalid route prefix.")
            }
        }
        let expectedSourceRoutes = Set(imageIDs.map { "/assets/\($0.uuidString)/source.iso" })
        guard sourceRoutes.isSubset(of: expectedSourceRoutes) else {
            throw ServiceError.invalidConfiguration("A published source ISO route does not belong to this generation.")
        }
        let requiredUnattendedFilenames: Set<String> = ["user-data", "meta-data"]
        guard unattendedFilenamesByProfile.values.allSatisfy({
            $0 == requiredUnattendedFilenames
        }) else {
            throw ServiceError.invalidConfiguration(
                "An unattended profile must publish exactly one user-data and meta-data route."
            )
        }

        try validateMenuMetadata(manifest, profileIDs: profileIDs, imageIDs: imageIDs)
        try validateQualificationAdmissions(manifest, profileIDs: profileIDs)
    }

    private func validateCatalogueManifestRoutes(
        _ manifest: BootGenerationManifest,
        profileIDs: Set<UUID>?,
        imageIDs: Set<UUID>
    ) throws {
        guard manifest.schemaVersion >= 5,
              let profileIDs,
              let catalogue = manifest.catalogueSnapshot,
              catalogue.generationID == manifest.generationID,
              catalogue.revision == manifest.catalogRevision,
              manifest.assets.isEmpty else {
            throw ServiceError.invalidConfiguration(
                "A metadata-only catalogue has invalid generation or revision authority."
            )
        }
        let profileEntries = catalogue.entries.compactMap { entry -> PXECore.BootCatalogueProfileReference? in
            guard case .profile(let profile) = entry.origin else { return nil }
            return profile
        }
        guard Set(profileEntries.map(\.profileID)) == profileIDs,
              Set(profileEntries.map { $0.media.imageID }) == imageIDs else {
            throw ServiceError.invalidConfiguration(
                "The catalogue snapshot does not match its admitted profile and image sets."
            )
        }
        let selectableEntries = catalogue.entries.filter(\.isSelectable)
        let capabilityRoutes = Set(selectableEntries.compactMap {
            $0.selectionPath.map { "/\($0.rawValue)" }
        })
        guard capabilityRoutes.count == selectableEntries.count,
              Set(manifest.scripts.map(\.route)) == capabilityRoutes.union(["/boot/menu.ipxe"]) else {
            throw ServiceError.invalidConfiguration(
                "The catalogue scripts do not exactly match PXECore selection capabilities."
            )
        }

        guard let entries = manifest.menuEntries,
              entries.count == selectableEntries.count,
              Set(entries.map(\.id)).count == entries.count,
              Set(entries.map(\.scriptPath)).count == entries.count,
              (0...300_000).contains(manifest.menuTimeoutMilliseconds ?? -1) else {
            throw ServiceError.invalidConfiguration("A catalogue menu is duplicated or out of bounds.")
        }
        let catalogueEntryByID = Dictionary(uniqueKeysWithValues: selectableEntries.map { ($0.id, $0) })
        for entry in entries {
            let route = "/\(entry.scriptPath.rawValue)"
            guard let catalogueEntry = catalogueEntryByID[entry.id],
                  catalogueEntry.selectionPath == entry.scriptPath,
                  case .profile(let profile) = catalogueEntry.origin,
                  entry.profileID == profile.profileID,
                  entry.imageID == profile.media.imageID,
                  capabilityRoutes.contains(route),
                  (try? PXECore.IPXEMenuEntry(
                id: entry.id,
                title: entry.title,
                allowedFirmware: entry.allowedFirmware,
                scriptPath: entry.scriptPath
            )) != nil else {
                throw ServiceError.invalidConfiguration(
                    "A catalogue capability is not bound to its exact PXECore profile entry."
                )
            }
        }
        guard manifest.menuDefaultEntryID.map({ defaultID in
            catalogue.entries.contains(where: { $0.id == defaultID })
        }) ?? catalogue.entries.allSatisfy({ !$0.isDefault }) else {
            throw ServiceError.invalidConfiguration("The catalogue default entry is absent.")
        }
        try validateQualificationAdmissions(manifest, profileIDs: profileIDs)
    }

    private func validateMenuMetadata(
        _ manifest: BootGenerationManifest,
        profileIDs: Set<UUID>?,
        imageIDs: Set<UUID>
    ) throws {
        guard BootGenerationManifest.supportedSchemaVersions.contains(manifest.schemaVersion) else {
            throw ServiceError.invalidConfiguration("A boot-generation manifest has an unsupported schema.")
        }
        guard manifest.schemaVersion == 2 || manifest.menuEntries != nil else {
            throw ServiceError.invalidConfiguration("A schema-v3 boot generation is missing immutable menu metadata.")
        }
        guard let entries = manifest.menuEntries else { return }
        guard entries.count <= 10_000,
              Set(entries.map(\.id)).count == entries.count,
              Set(entries.map(\.scriptPath)).count == entries.count,
              (0...300_000).contains(manifest.menuTimeoutMilliseconds ?? -1) else {
            throw ServiceError.invalidConfiguration("Immutable boot-menu metadata is duplicated or out of bounds.")
        }

        let expectedScriptRoutes = Set(
            manifest.scripts.filter { $0.route != "/boot/menu.ipxe" }.map(\.route)
        )
        var observedRoutes = Set<String>()
        for entry in entries {
            guard !entry.allowedFirmware.isEmpty,
                  Set(entry.allowedFirmware).count == entry.allowedFirmware.count,
                  entry.scriptPath.rawValue.hasPrefix("boot/profile/") || entry.scriptPath.rawValue.hasPrefix("boot/image/") else {
                throw ServiceError.invalidConfiguration("Immutable boot-menu metadata contains an invalid entry.")
            }
            let route = "/\(entry.scriptPath.rawValue)"
            let filenameID = String(entry.scriptPath.lastComponent.dropLast(".ipxe".count))
            guard let pathID = UUID(uuidString: filenameID) else {
                throw ServiceError.invalidConfiguration("Immutable boot-menu metadata contains a non-UUID script path.")
            }
            guard observedRoutes.insert(route).inserted,
                  expectedScriptRoutes.contains(route),
                  entry.scriptPath.lastComponent.hasSuffix(".ipxe") else {
                throw ServiceError.invalidConfiguration("Immutable boot-menu metadata does not match its script routes.")
            }
            guard (try? PXECore.IPXEMenuEntry(
                id: entry.id,
                title: entry.title,
                allowedFirmware: entry.allowedFirmware,
                scriptPath: entry.scriptPath
            )) != nil else {
                throw ServiceError.invalidConfiguration("Immutable boot-menu metadata contains an unsafe entry.")
            }
            if let profileIDs {
                guard entry.scriptPath.rawValue.hasPrefix("boot/profile/"),
                      let profileID = entry.profileID,
                      profileIDs.contains(profileID),
                      profileID == pathID,
                      let imageID = entry.imageID,
                      imageIDs.contains(imageID) else {
                    throw ServiceError.invalidConfiguration("A profile menu entry has an invalid immutable binding.")
                }
            } else {
                guard entry.scriptPath.rawValue.hasPrefix("boot/image/"),
                      entry.profileID == nil,
                      let imageID = entry.imageID,
                      imageID == pathID,
                      imageIDs.contains(imageID) else {
                    throw ServiceError.invalidConfiguration("An image menu entry has an invalid immutable binding.")
                }
            }
        }
        guard observedRoutes == expectedScriptRoutes else {
            throw ServiceError.invalidConfiguration("Immutable boot-menu metadata omits a generated entry.")
        }
        if let defaultID = manifest.menuDefaultEntryID {
            guard entries.contains(where: { $0.id == defaultID }) else {
                throw ServiceError.invalidConfiguration("The immutable boot-menu default is not present.")
            }
        } else if !entries.isEmpty {
            throw ServiceError.invalidConfiguration("A non-empty immutable boot menu must identify its default entry.")
        }
    }

    private func validateQualificationAdmissions(
        _ manifest: BootGenerationManifest,
        profileIDs: Set<UUID>?
    ) throws {
        guard manifest.schemaVersion >= 4 else {
            guard manifest.publicationKind == nil,
                  manifest.qualificationRequiredProfileIDs == nil,
                  manifest.qualificationAdmissions == nil else {
                throw ServiceError.invalidConfiguration(
                    "A legacy schema-\(manifest.schemaVersion) boot generation unexpectedly carries campaign admission metadata (current schema \(BootGenerationManifest.currentSchemaVersion))."
                )
            }
            return
        }
        guard let kind = manifest.publicationKind,
              let requiredProfileIDs = manifest.qualificationRequiredProfileIDs,
              let admissions = manifest.qualificationAdmissions,
              requiredProfileIDs.count <= 10_000,
              Set(requiredProfileIDs).count == requiredProfileIDs.count else {
            throw ServiceError.invalidConfiguration(
                "A schema-v4 boot generation is missing bounded qualification metadata."
            )
        }
        switch kind {
        case .qualificationCapture:
            guard requiredProfileIDs.isEmpty, admissions.isEmpty else {
                throw ServiceError.invalidConfiguration(
                    "A qualification-capture generation cannot carry normal publication admissions."
                )
            }
        case .normal, .catalogue, .onDemandSelection:
            if requiredProfileIDs.isEmpty {
                guard admissions.isEmpty else {
                    throw ServiceError.invalidConfiguration(
                        "A normal generation has admissions without qualification-required profiles."
                    )
                }
                return
            }
            guard let profileIDs,
                  Set(requiredProfileIDs).isSubset(of: profileIDs) else {
                throw ServiceError.invalidConfiguration(
                    "A normal generation has qualification authority for an absent profile."
                )
            }
            let menuEntries = manifest.menuEntries ?? []
            let menuByProfile = Dictionary(uniqueKeysWithValues: menuEntries.compactMap { entry in
                entry.profileID.map { ($0, entry) }
            })
            var admissionKeys = Set<String>()
            let admissionsByProfile = Dictionary(grouping: admissions, by: \.profileID)
            for admission in admissions {
                try admission.validate()
                guard admission.publicationGenerationID == manifest.generationID,
                      requiredProfileIDs.contains(admission.profileID),
                      menuByProfile[admission.profileID] != nil,
                      admissionKeys.insert(
                          "\(admission.profileID.uuidString):\(admission.routeIdentitySHA256)"
                      ).inserted else {
                    throw ServiceError.invalidConfiguration(
                        "A boot-generation campaign admission is orphaned, duplicated, or bound to another generation."
                    )
                }
            }
            for profileID in requiredProfileIDs {
                guard let entry = menuByProfile[profileID],
                      admissionsByProfile[profileID]?.count == entry.allowedFirmware.count else {
                    throw ServiceError.invalidConfiguration(
                        "A qualified profile does not have exactly one admission per published firmware branch."
                    )
                }
            }
        }
    }

    private func validateAssets(_ assets: [BootGenerationAsset], at generationRoot: URL) throws {
        let resolver = try SafeAssetResolver(root: generationRoot)
        for asset in assets {
            guard (asset.route.hasPrefix("/assets/") || unattendedAssetRouteComponents(asset.route) != nil),
                  asset.sha256.count == 64,
                  asset.byteCount > 0 else {
                throw ServiceError.invalidConfiguration("The boot-generation asset manifest contains an invalid route.")
            }
            let url = try resolver.resolve(relativePath: asset.relativePath)
            try validateRegularFile(
                url,
                expectedPermissions: 0o440,
                expectedByteCount: asset.byteCount,
                expectedOwner: geteuid(),
                expectedGroup: trustedReaderGroupID
            )
            guard try bootPublicationSHA256(of: url) == asset.sha256 else {
                throw ServiceError.invalidConfiguration("A published asset changed before generation activation.")
            }
        }
    }

    private func referencedRoutes(
        in script: String,
        endpoint: PXECore.HTTPServerEndpoint
    ) throws -> Set<String> {
        var routes = Set<String>()
        for tokenSlice in script.split(whereSeparator: { $0.isWhitespace }) {
            let token = String(tokenSlice)
            guard let schemeRange = token.range(of: "http://") else { continue }
            var urlText = String(token[schemeRange.lowerBound...])
            while let last = urlText.last, "\"'()[]{}".contains(last) { urlText.removeLast() }
            guard urlText.hasPrefix(endpoint.origin + "/") else {
                throw ServiceError.invalidConfiguration("A generated iPXE script references an unexpected server origin.")
            }
            let encodedPath = String(urlText.dropFirst(endpoint.origin.count))
            guard let decodedPath = encodedPath.removingPercentEncoding,
                  decodedPath.hasPrefix("/") else {
                throw ServiceError.invalidConfiguration("A generated iPXE script contains a malformed route.")
            }
            routes.insert(decodedPath)
        }
        return routes
    }

    private func isUnattendedRoute(_ route: String) -> Bool {
        guard route.hasPrefix("/unattended/") else { return false }
        let trimmed = route.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let parts = trimmed.split(separator: "/")
        guard parts.count >= 1, parts[0] == "unattended" else { return false }
        guard parts.count >= 2, UUID(uuidString: String(parts[1])) != nil else { return false }
        return true
    }

    private func unattendedAssetRouteComponents(
        _ route: String
    ) -> (profileID: UUID, filename: String)? {
        guard route.hasPrefix("/unattended/") else { return nil }
        let remainder = String(route.dropFirst("/unattended/".count))
        let parts = remainder.split(
            separator: "/",
            maxSplits: 1,
            omittingEmptySubsequences: false
        ).map(String.init)
        guard parts.count == 2,
              let profileID = UUID(uuidString: parts[0]),
              profileID.uuidString == parts[0],
              parts[1] == "user-data" || parts[1] == "meta-data" else {
            return nil
        }
        return (profileID, parts[1])
    }

    private func requireUniqueRoutes(
        scripts: [BootGenerationScript],
        assets: [BootGenerationAsset]
    ) throws {
        let routes = scripts.map(\.route) + assets.map(\.route)
        guard Set(routes).count == routes.count else {
            throw ServiceError.invalidConfiguration("A boot generation contains duplicate routes.")
        }
    }

    private func validateAssetDirectory(_ url: URL) throws {
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == geteuid(),
              metadata.st_mode & mode_t(0o022) == 0 else {
            throw ServiceError.invalidConfiguration(
                "Published asset directories must be owner-controlled and not group- or world-writable."
            )
        }
    }

    private func validateSealedDirectory(_ url: URL, permitsRetainedRoot: Bool = false) throws {
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              metadata.st_uid == geteuid(),
              metadata.st_gid == trustedReaderGroupID,
              (metadata.st_mode & mode_t(0o7777) == 0o550
                  || permitsRetainedRoot && metadata.st_mode & mode_t(0o7777) == 0o500) else {
            throw ServiceError.invalidConfiguration(
                "Boot-generation directories must use the sealed Active or retained permission policy."
            )
        }
        try rejectExtendedAccessControlList(at: url)
    }

    private func publicationStore() throws -> BootPublicationStore {
        try BootPublicationStore(
            libraryRoot: libraryRoot,
            trustedReaderGroupID: trustedReaderGroupID
        )
    }

    private func relativePath(of url: URL, beneath root: URL) throws -> String {
        let rootPath = root.standardizedFileURL.path.hasSuffix("/")
            ? root.standardizedFileURL.path
            : root.standardizedFileURL.path + "/"
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(rootPath) else {
            throw ServiceError.unsafePath("A publication path escaped its managed root.")
        }
        return String(path.dropFirst(rootPath.count))
    }
}
